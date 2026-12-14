# -*- coding: utf-8 -*-
# 국토지리원 최적화 벡터 타일(optimal_bvmap-v1) z16 타일 묶음에서 철도 중심선(RailCL)만 뽑아 data/imports/gsi/optimal_bvmap-v1/railcl.geojsonl로 쓴다.
# 타일 묶음은 수집 도구로 따로 받아 둔 SQLite(표 tiles(z,x,y,status,body,...))와 그 목록(manifest.jsonl, 타일마다 sha256)이다. 둘 다 저장소 밖에 두고 경로를 인자로 준다:
#   python3 -I tools/gsi_railcl.py <tiles.sqlite> <manifest.jsonl>
# 타일 목록과 목록 파일(manifest)도 이 도구로 만든다(둘 다 저장소 밖에 쓴다):
#   python3 -I tools/gsi_railcl.py tiles <기존 목록.txt>... -o <보충 목록.txt>   현행 칸 선형이 닿는 z16 타일 가운데 기존 목록에 없는 것(아래 tiles)
#   python3 -I tools/gsi_railcl.py manifest <tiles.sqlite> <목록.txt>... -o <manifest.jsonl>   받은 타일의 목록 파일. 목록에 있는데 아직 안 받은 타일이 있으면 멈춘다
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
    # 수집기가 같은 파일에 쓰는 중일 수 있어 읽기 전용으로 열고, 목록의 타일만 하나씩 짧게 읽는다(긴 읽기 잠금을 걸지 않음)
    con=sqlite3.connect(f'file:{db}?mode=ro',uri=True,timeout=30.0)
    pieces=[]   # (속성 열쇠, [(lon, lat)], 끝이 경계인가 (앞, 뒤))
    bad=0
    for z,x,y in sorted(tiles,key=lambda t:(t[1],t[2])):
        r_=con.execute('select body from tiles where z=? and x=? and y=? and status=200',(z,x,y)).fetchone()
        if not r_:bad+=1;continue
        body=r_[0]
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
    con.close()
    if bad:raise SystemExit(f'목록과 sha256이 다르거나 없는 타일 {bad}개')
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
# ---- 타일 목록 ----
# 현행 칸(build/master.sqlite의 끝 없는 소속 행)이 그려지는 모든 선형: data/source/geometry의 모든 판(N02·N02 옛 판·지리원·OSM·N05),
# 보정 행(source_patch/geometry의 add·replace, overrides/geometry 채움)과 osm_manual. 지리원 선으로 바뀐 칸도 안내 선형(보정 행 등)을 함께 본다.
# z16 타일 정사각형이 선분에서 60 m(지역 웹 메르카토르 미터, 정확한 유클리드 거리) 안이면 넣는다. 전국 목록(N02 선형으로 만든 것)과 같은 규칙이다
TZ=16;TBUF=60.0;RE=6378137.0
def _mx(lon):return (lon+180)/360*2**TZ
def _my(lat):
    s=math.sin(math.radians(lat));return (.5-math.log((1+s)/(1-s))/(4*math.pi))*2**TZ
def _ptseg(px,py,ax,ay,bx,by):
    dx,dy=bx-ax,by-ay;L=dx*dx+dy*dy
    t=0 if L==0 else max(0,min(1,((px-ax)*dx+(py-ay)*dy)/L))
    return math.hypot(px-ax-t*dx,py-ay-t*dy)
def _cross(a,b,c,d):
    def o(p,q,r):return (q[0]-p[0])*(r[1]-p[1])-(q[1]-p[1])*(r[0]-p[0])
    return o(a,b,c)*o(a,b,d)<=0 and o(c,d,a)*o(c,d,b)<=0
def tiles_for(coords,out):
    """선 coords([(lon, lat)])에서 60 m 안에 드는 z16 타일 (x, y)를 out에 더한다"""
    for (lo1,la1),(lo2,la2) in zip(coords,coords[1:]):
        mpt=2*math.pi*RE*math.cos(math.radians((la1+la2)/2))/2**TZ;b=TBUF/mpt
        ax,ay,bx,by=_mx(lo1),_my(la1),_mx(lo2),_my(la2)
        for tx in range(int(math.floor(min(ax,bx)-b)),int(math.floor(max(ax,bx)+b))+1):
            for ty in range(int(math.floor(min(ay,by)-b)),int(math.floor(max(ay,by)+b))+1):
                if (tx,ty) in out:continue
                if (tx<=ax<=tx+1 and ty<=ay<=ty+1) or (tx<=bx<=tx+1 and ty<=by<=ty+1):out.add((tx,ty));continue
                cs=[(tx,ty),(tx+1,ty),(tx+1,ty+1),(tx,ty+1)]
                if any(_cross((ax,ay),(bx,by),cs[i],cs[(i+1)%4]) for i in range(4)):out.add((tx,ty));continue
                d=min([_ptseg(cx,cy,ax,ay,bx,by) for cx,cy in cs]+[_ptseg(px,py,*cs[i],*cs[(i+1)%4]) for px,py in ((ax,ay),(bx,by)) for i in range(4)])
                if d<=b:out.add((tx,ty))
def current_lines():
    """현행 칸 → 그 칸이 그려질 수 있는 선형들 [(출처, 좌표)]"""
    from lib import ROOT,BUILD,_rows
    m=sqlite3.connect(f"file:{os.path.join(BUILD,'master.sqlite')}?mode=ro",uri=True)
    cur={r[0] for r in m.execute("select distinct edge_id from edge_attr where valid_to='ongoing'")}
    ek={f"{r[1]}|{r[2]}|{r[3]}":r[0] for r in m.execute('select id,seed_line,from_node,to_node from edge')}
    m.close()
    out=collections.defaultdict(list)
    for x in _rows(os.path.join(ROOT,'data','source','geometry')):
        if x['edge'] in cur:out[x['edge']].append((x.get('source'),x['coords']))
    for x in _rows(os.path.join(ROOT,'data','overrides','geometry')):
        if x['edge'] in cur:out[x['edge']].append(('fill:'+str(x.get('source')),x['coords']))
    for x in _rows(os.path.join(ROOT,'data','overrides','source_patch','geometry')):
        if x['edge'] in cur and x.get('coords'):out[x['edge']].append(('patch:'+str(x.get('source')),x['coords']))
    for k,fx in json.load(open(os.path.join(ROOT,'data','overrides','osm_manual.json'),encoding='utf-8')).items():
        if ek.get(k) in cur:out[ek[k]].append(('osm_manual',fx['coords']))
    return cur,out
def tiles_main(lists,dst):
    have=set()
    for f in lists:have|={tuple(map(int,l.split())) for l in open(f,encoding='utf-8') if l.strip()}
    cur,geo=current_lines();need=collections.defaultdict(set);nog=sorted(cur-set(geo))
    for e,v in sorted(geo.items()):
        for src,c in v:
            t=set();tiles_for([tuple(p) for p in c],t)
            for x in t-have:need[x].add((e,src))
    with open(dst+'.tmp','w',encoding='utf-8') as f:f.write(''.join(f'{x} {y}\n' for x,y in sorted(need)))
    os.replace(dst+'.tmp',dst)
    by=collections.Counter(s.split(':')[0] if ':' in s else ('N02' if s and s.startswith('N02-') else s) for v in need.values() for _,s in v)
    print('현행 칸',len(cur),'선형 없는 칸',len(nog),'기존 목록',len(have),'보충 타일',len(need),'출처별(타일·칸 쌍)',dict(by))
    return need
def manifest_main(db,lists,dst):
    want=[]
    for f in lists:want+=[tuple(map(int,l.split())) for l in open(f,encoding='utf-8') if l.strip()]
    want=sorted(set(want))
    # 수집기가 쓰는 중일 수 있어 읽기 전용으로 열고 목록의 타일만 하나씩 짧게 읽는다(표 전체를 훑는 긴 읽기 잠금을 걸지 않음)
    con=sqlite3.connect(f'file:{db}?mode=ro',uri=True,timeout=30.0)
    got={}
    for x,y in want:
        r=con.execute('select status,bytes,sha256,etag,last_modified,fetched_at from tiles where z=? and x=? and y=?',(16,x,y)).fetchone()
        if r:got[(x,y)]=dict(z=16,x=x,y=y,status=r[0],bytes=r[1],sha256=r[2],etag=r[3],last_modified=r[4],fetched_at=r[5])
    con.close()
    miss=[t for t in want if t not in got or got[t]['status'] not in (200,404)]
    if miss:raise SystemExit(f'목록에 있는데 아직 받지 않은 타일 {len(miss)}개 (첫 타일 {miss[0]})')
    with open(dst+'.tmp','w',encoding='utf-8') as f:
        for t in want:f.write(json.dumps(got[t],ensure_ascii=False,separators=(',',':'))+'\n')
    os.replace(dst+'.tmp',dst)
    print('목록',len(want),'200',sum(got[t]['status']==200 for t in want),'404',sum(got[t]['status']==404 for t in want))
if __name__=='__main__':
    a=sys.argv[1:]
    if a and a[0] in ('tiles','manifest') and '-o' in a and a.index('-o')==len(a)-2:
        dst=a[-1];a=a[1:-2]
        if sys.argv[1]=='tiles' and a:tiles_main(a,dst)
        elif sys.argv[1]=='manifest' and len(a)>=2:manifest_main(a[0],a[1:],dst)
        else:raise SystemExit('쓰는 법: 파일 머리 주석')
    elif len(a)==2:main(a[0],a[1])
    else:raise SystemExit('쓰는 법: python3 -I tools/gsi_railcl.py <tiles.sqlite> <manifest.jsonl> | tiles <목록>... -o <보충 목록> | manifest <tiles.sqlite> <목록>... -o <manifest.jsonl>')
