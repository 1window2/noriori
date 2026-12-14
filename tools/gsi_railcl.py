# -*- coding: utf-8 -*-
# 국토지리원 최적화 벡터 타일(optimal_bvmap-v1) z16 타일 묶음에서 철도 중심선(RailCL)만 뽑아 data/imports/gsi/optimal_bvmap-v1/railcl.geojsonl로 쓴다.
# 타일 묶음은 수집 도구로 따로 받아 둔 SQLite(표 tiles(z,x,y,status,body,...))와 그 목록(manifest.jsonl, 타일마다 sha256)이다. 둘 다 저장소 밖에 두고 경로를 인자로 준다:
#   python3 -I tools/gsi_railcl.py <tiles.sqlite> <manifest.jsonl>
# 목록은 data/imports/gsi/optimal_bvmap-v1/manifest.jsonl로 복사한다(원자료 잠금 data/sources.lock이 이 파일의 sha256을 적는다).
# 목록 sha256과 타일 수가 지난번과 같으면 다시 만들지 않는다. 결과가 없는 체크아웃에서는 선형 생성(gen_geometry)이 지리원 단계를 건너뛴다
# 타일 버퍼는 타일 경계에서 정확히 자르고, 경계에서 끊긴 같은 속성의 조각은 끝이 0.3 m 안이면 하나로 잇는다
import sys,os,json,sqlite3,hashlib,shutil,math,collections
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from lib import IMP
import mvt
OUT=os.path.join(IMP,'gsi','optimal_bvmap-v1')
URL='https://cyberjapandata.gsi.go.jp/xyz/optimal_bvmap-v1/{z}/{x}/{y}.pbf'
JOIN_M=0.3
KEEP=('vt_code','vt_rtcode','vt_sngldbl','vt_railstate','vt_lvorder','vt_flag17')
def sha(p):
    h=hashlib.sha256()
    with open(p,'rb') as f:
        for b in iter(lambda:f.read(1<<20),b''):h.update(b)
    return h.hexdigest()
def main(db,man):
    os.makedirs(OUT,exist_ok=True)
    msha=sha(man);rows=[json.loads(l) for l in open(man,encoding='utf-8') if l.strip()]
    tiles={(r['z'],r['x'],r['y']):r['sha256'] for r in rows if r.get('status')==200}
    head=dict(manifest_sha256=msha,tiles=len(tiles),url=URL,layer='RailCL')
    gj=os.path.join(OUT,'railcl.geojsonl')
    if os.path.exists(gj):
        with open(gj,encoding='utf-8') as f:
            if json.loads(f.readline()).get('head')==head and os.path.exists(os.path.join(OUT,'manifest.jsonl')) and sha(os.path.join(OUT,'manifest.jsonl'))==msha:
                print('그대로',gj);return
    con=sqlite3.connect(f'file:{db}?mode=ro',uri=True)
    pieces=[]   # (속성 열쇠, [(lon, lat)], 끝이 경계인가 (앞, 뒤))
    bad=0
    for z,x,y,body in con.execute('select z,x,y,body from tiles where status=200 order by x,y'):
        if (z,x,y) not in tiles:continue
        # 받은 몸체가 목록과 같은지 본다
        if hashlib.sha256(body).hexdigest()!=tiles[(z,x,y)]:bad+=1;continue
        L=mvt.decode(body,want={'RailCL'}).get('RailCL')
        if not L:continue
        ext,feats=L
        for gt,p,lines in feats:
            if gt!=2 or not lines:continue
            key=tuple((k,p.get(k)) for k in KEEP)
            for ln in lines:
                for c in mvt.clip_line(ln,ext):
                    ll=[mvt.to_lonlat(z,x,y,ext,a,b) for a,b in c]
                    eb=lambda q:q[0] in (0,ext) or q[1] in (0,ext)
                    pieces.append([key,ll,(eb(c[0]),eb(c[-1]))])
    if bad:raise SystemExit(f'목록과 sha256이 다른 타일 {bad}개')
    # 타일 경계에서 끊긴 끝끼리 잇는다
    def m_(a,b):return math.hypot((a[0]-b[0])*111320*math.cos(math.radians(a[1])),(a[1]-b[1])*110570)
    cell=collections.defaultdict(list);S=1e5   # 약 1 m 칸
    for i,(k,ll,eb) in enumerate(pieces):
        for j,end in ((0,0),(1,-1)):
            if eb[j]:cell[(int(ll[end][0]*S),int(ll[end][1]*S))].append((i,j))
    link={}
    for (i,j),q in [((i,j),pieces[i][1][0 if j==0 else -1]) for i in range(len(pieces)) for j in (0,1) if pieces[i][2][j]]:
        if (i,j) in link:continue
        best=None
        for a in (-1,0,1):
            for b in (-1,0,1):
                for (i2,j2) in cell.get((int(q[0]*S)+a,int(q[1]*S)+b),()):
                    if i2==i or (i2,j2) in link or pieces[i2][0]!=pieces[i][0]:continue
                    d=m_(q,pieces[i2][1][0 if j2==0 else -1])
                    if d<=JOIN_M and (best is None or d<best[0]):best=(d,i2,j2)
        if best:link[(i,j)]=(best[1],best[2]);link[(best[1],best[2])]=(i,j)
    seen=set();out=[]
    for i in range(len(pieces)):
        if i in seen:continue
        # 사슬의 한쪽 끝까지 거슬러 간다(고리면 제자리)
        s,j=i,0
        while (s,j) in link:
            s2,j2=link[(s,j)]
            if s2==i:break
            s,j=s2,1-j2
        # s에서 j 반대쪽으로 나아가며 잇는다
        ll=[];cur,start=s,j
        while True:
            seen.add(cur);c=pieces[cur][1]
            c=c if start==0 else c[::-1]
            ll+=c if not ll else c[1:]
            nx=link.get((cur,1-start))
            if not nx or nx[0] in seen:break
            cur,start=nx
        out.append((pieces[s][0],ll))
    tmp=gj+'.tmp'
    with open(tmp,'w',encoding='utf-8') as f:
        f.write(json.dumps(dict(head=head),ensure_ascii=False)+'\n')
        for k,ll in sorted(out,key=lambda x:(x[1][0],x[1][-1])):
            cc=[[round(a,7),round(b,7)] for a,b in ll];cc=[q for i_,q in enumerate(cc) if i_==0 or q!=cc[i_-1]]
            if len(cc)>1:f.write(json.dumps(dict(p={a:b for a,b in k if b is not None},c=cc),ensure_ascii=False,separators=(",",":"))+"\n")
    os.replace(tmp,gj)
    shutil.copyfile(man,os.path.join(OUT,'manifest.jsonl'))
    print('RailCL 선',len(out),'조각',len(pieces),'타일',len(tiles))
if __name__=='__main__':
    if len(sys.argv)!=3:raise SystemExit('쓰는 법: python3 -I tools/gsi_railcl.py <tiles.sqlite> <manifest.jsonl>')
    main(sys.argv[1],sys.argv[2])
