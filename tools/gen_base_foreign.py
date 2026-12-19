# -*- coding: utf-8 -*-
# 주변국 땅 data/base/foreign.geojson을 만든다 (DESIGN §7.2·§13). 파이썬 표준 라이브러리와 mapshaper만 쓴다.
# 앱 지도는 일본 육지(land)만 땅 색이고 그 밖은 바다 색이라, 일본 둘레 나라가 없는 섬처럼 보였다.
# 그래서 일본 밖 땅을 이름·국경선 없이 흐린 땅 색 한 층(foreign)으로 깐다. 실효 지배 원칙에 따라 北方領土·竹島도 이 층에 든다.
#   python3 -I tools/gen_base_foreign.py [mapshaper-xl 경로]   land.geojson·outside.geojson이나 원본이 바뀐 뒤 (tools/gen_base.sh 끝)
# 원본 (data/imports, 저장소에 넣지 않음. 판은 data/sources.lock)
#   naturalearth/ne_10m_land.zip, ne_10m_minor_islands.zip   Natural Earth 10m 물리 (Public Domain)
#   n03/N03-20250101_GML.zip                                 国土数値情報 行政区域. 뺀 섬(tools/base_exclude.py AREAS)을 고해상도로 되살린다
# 방법
#   1. Natural Earth land·minor_islands를 동경 80~180도, 북위 -15~70도로 자른다(Sutherland-Hodgman).
#   2. 일본 섬을 섬 단위로 통째로 뺀다: 대표점이 가림막(outside.geojson)의 구멍(일본 육지 약 5km 넓힘) 안이거나 AREAS 상자 안인 다각형.
#      해안선을 깎지 않고 섬째 빼므로 일본 해안에 얇은 조각이 남지 않는다.
#   3. N03에서 AREAS의 섬(남쿠릴 6개 촌, 根室市 중 서단 145.83E 동쪽 = 歯舞群島, 隠岐の島町 중 竹島 상자)을 골라
#      gen_base.sh와 같은 30m 간격으로 줄여 넣는다. 고른 건수는 원본 판과 맞춰 둔다(판이 바뀌면 멈춘다).
#   4. 속성은 지문(land_sha256과 원본 sha256)만 둔다. 타일에는 넣지 않는다 (gen_tiles -x). 점검은 tools/base_exclude.py --check
import hashlib,io,json,math,os,shutil,subprocess,sys,tempfile,zipfile,struct
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from base_exclude import AREAS,BASE,land_sha,outside_holes,ring_area,interior_point,in_rings,foreign_zone
ROOT=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..')
IMP=os.path.join(ROOT,'data','imports')
OUT=os.path.join(BASE,'foreign.geojson')
NE=('naturalearth/ne_10m_land.zip','naturalearth/ne_10m_minor_islands.zip')
N03='n03/N03-20250101_GML.zip'
N03_MEMBER='N03-20250101.geojson'
CLIP=(80.0,-15.0,180.0,70.0)   # 서·남·동·북
NE_PREC=4                      # Natural Earth 10m은 1:1000만 축척이라 소수 4자리(약 10m)면 넘친다
N03_PREC=5                     # land.geojson과 같다
# N03에서 되살리는 섬: 시군구 코드 → (경계 상자 조건, 원본 건수). 건수가 다르면 N03 판이 바뀐 것이라 멈춘다
SOUTH_KURIL=('01695','01696','01697','01698','01699','01700')
PICK={
    '01223':(lambda b:b[0]>=145.83,712),                                          # 根室市 중 歯舞群島
    '32528':(lambda b:b[0]>=131.8 and b[2]<=131.95 and b[1]>=37.2 and b[3]<=37.3,54),  # 隠岐の島町 중 竹島
}

def sha(p):
    h=hashlib.sha256()
    with open(p,'rb') as f:
        for b in iter(lambda:f.read(1<<20),b''):h.update(b)
    return h.hexdigest()

def read_shp(data):
    """다각형 shapefile(.shp 바이트)의 고리 목록을 모양마다 돌려준다"""
    out=[];pos=100
    while pos<len(data):
        _,words=struct.unpack('>2i',data[pos:pos+8]);pos+=8
        body=data[pos:pos+words*2];pos+=words*2
        if struct.unpack('<i',body[:4])[0]!=5:continue
        nparts,npts=struct.unpack('<2i',body[36:44])
        parts=list(struct.unpack(f'<{nparts}i',body[44:44+4*nparts]))+[npts]
        xy=struct.unpack(f'<{npts*2}d',body[44+4*nparts:44+4*nparts+16*npts])
        out.append([[(xy[2*k],xy[2*k+1]) for k in range(parts[i],parts[i+1])] for i in range(nparts)])
    return out

def polygons(rings):
    """shapefile 고리(바깥 시계, 구멍 반시계)를 다각형(바깥, 구멍...)으로 묶는다"""
    outer=[r for r in rings if ring_area(r)<0];holes=[r for r in rings if ring_area(r)>0]
    polys=[[r] for r in outer]
    for h in holes:
        x,y=interior_point([h])
        for p in polys:
            if in_rings([p[0]],x,y):p.append(h);break
    return polys

def clip_ring(ring,box):
    """고리를 상자로 자른다 (Sutherland-Hodgman). 상자 가장자리를 따라 넓이 0인 선이 생길 수 있으나 칠하기에는 상관없다"""
    x0,y0,x1,y1=box
    pts=ring[:-1] if ring[0]==ring[-1] else ring
    for inside,cut in (
        (lambda p:p[0]>=x0,lambda a,b:(x0,a[1]+(b[1]-a[1])*(x0-a[0])/(b[0]-a[0]))),
        (lambda p:p[0]<=x1,lambda a,b:(x1,a[1]+(b[1]-a[1])*(x1-a[0])/(b[0]-a[0]))),
        (lambda p:p[1]>=y0,lambda a,b:(a[0]+(b[0]-a[0])*(y0-a[1])/(b[1]-a[1]),y0)),
        (lambda p:p[1]<=y1,lambda a,b:(a[0]+(b[0]-a[0])*(y1-a[1])/(b[1]-a[1]),y1)),
    ):
        if not pts:break
        res=[];prev=pts[-1]
        for cur in pts:
            if inside(cur):
                if not inside(prev):res.append(cut(prev,cur))
                res.append(cur)
            elif inside(prev):res.append(cut(prev,cur))
            prev=cur
        pts=res
    return pts+[pts[0]] if len(pts)>=3 else None

def bbox(rings):
    xs=[p[0] for r in rings for p in r];ys=[p[1] for r in rings for p in r]
    return min(xs),min(ys),max(xs),max(ys)

def tidy(ring,prec,ccw):
    """소수 자리로 반올림하고 겹친 점을 빼고 방향을 맞춘다. 넓이가 0이 되면 None"""
    out=[]
    for x,y in ring:
        p=[round(x,prec),round(y,prec)]
        if not out or out[-1]!=p:out.append(p)
    if out[0]!=out[-1]:out.append(out[0])
    if len(out)<4:return None
    a=ring_area(out)
    if a==0:return None
    return out if (a>0)==ccw else out[::-1]

def natural_earth():
    """Natural Earth 다각형을 잘라 돌려준다: [(출처, 고리들)]"""
    res=[]
    for rel in NE:
        z=zipfile.ZipFile(os.path.join(IMP,rel))
        shp=[n for n in z.namelist() if n.endswith('.shp')][0]
        for rings in read_shp(z.read(shp)):
            for poly in polygons(rings):
                b=bbox(poly[:1])
                if b[2]<CLIP[0] or b[0]>CLIP[2] or b[3]<CLIP[1] or b[1]>CLIP[3]:continue
                cut=[clip_ring(r,CLIP) for r in poly]
                if not cut[0]:continue
                res.append((os.path.basename(rel),[cut[0]]+[h for h in cut[1:] if h]))
    return res

def n03_islands(mapshaper):
    """N03에서 AREAS의 섬을 골라 gen_base.sh와 같이 줄인다"""
    z=zipfile.ZipFile(os.path.join(IMP,N03))
    tmp=tempfile.mkdtemp(prefix='foreign-n03-')
    try:
        src=os.path.join(tmp,'pick.geojson');n={c:0 for c in SOUTH_KURIL+tuple(PICK)}
        with open(src,'w',encoding='utf-8') as o,io.TextIOWrapper(z.open(N03_MEMBER),encoding='utf-8') as f:
            o.write('{"type":"FeatureCollection","features":[\n');first=True
            for line in f:
                k=line.find('"N03_007": "')
                if k<0:continue
                code=line[k+12:k+17]
                if code not in n:continue
                ft=json.loads(line.strip().rstrip(','))
                g=ft['geometry'];polys=g['coordinates'] if g['type']=='MultiPolygon' else [g['coordinates']]
                if code in PICK and not PICK[code][0](bbox([r for p in polys for r in p])):continue
                n[code]+=1
                o.write(('' if first else ',\n')+json.dumps({'type':'Feature','properties':{},'geometry':g},separators=(',',':')));first=False
            o.write('\n]}\n')
        for code,(_,want) in PICK.items():
            if n[code]!=want:raise SystemExit(f'N03 {code}에서 고른 조각이 {n[code]}개입니다(기대 {want}). N03 판이 바뀌었으면 PICK을 다시 맞추세요')
        if not all(n[c] for c in SOUTH_KURIL):raise SystemExit(f'N03에 남쿠릴 코드가 없습니다: {n}')
        out=os.path.join(tmp,'out.geojson')
        heap=['8gb'] if os.path.basename(mapshaper)=='mapshaper-xl' else []
        subprocess.run([mapshaper,*heap,src,'-dissolve','-simplify','interval=30','keep-shapes','-clean',
                        '-o',out,'format=geojson','geojson-type=FeatureCollection','precision=0.00001'],check=True,stdout=subprocess.DEVNULL)
        geo=json.load(open(out,encoding='utf-8'))
    finally:shutil.rmtree(tmp,ignore_errors=True)
    res=[]
    for ft in geo['features']:
        g=ft['geometry']
        for poly in (g['coordinates'] if g['type']=='MultiPolygon' else [g['coordinates']]):
            res.append(('N03',[[tuple(p) for p in r] for r in poly]))
    return res,n

def area_box(x,y):
    for name,a,b,c,d in AREAS:
        if a<=x<=c and b<=y<=d:return name
    return None

def main():
    ms=sys.argv[1] if len(sys.argv)>1 else (shutil.which('mapshaper-xl') or shutil.which('mapshaper'))
    if not ms:raise SystemExit('mapshaper가 없습니다. 쓰는 법: python3 -I tools/gen_base_foreign.py <mapshaper-xl 경로>')
    for rel in NE+(N03,):
        if not os.path.exists(os.path.join(IMP,rel)):raise SystemExit(f'data/imports/{rel}이 없습니다 (data/sources.lock의 url에서 받습니다)')
    holes=outside_holes()
    ne=natural_earth()
    keep=[];gone={'japan':0,'areas':0,'zone':[]}
    for src,poly in ne:
        x,y=interior_point(poly)
        if area_box(x,y):gone['areas']+=1;continue
        if in_rings(holes,x,y):gone['japan']+=1;continue
        # 일본 둘레 창 안인데 허용 구역 밖이면 자리가 어긋난 일본 섬이다 (Natural Earth의 尖閣 南小島·北小島 등은 동쪽으로 약 5km 비껴 있다)
        if not foreign_zone(x,y):gone['zone'].append((round(x,3),round(y,3)));continue
        keep.append((src,poly))
    isl,picked=n03_islands(ms)
    polys=[];seen=set()
    for src,poly in keep+isl:
        prec=N03_PREC if src=='N03' else NE_PREC
        out=[tidy(poly[0],prec,True)]
        if not out[0]:continue
        out+=[h for h in (tidy(r,prec,False) for r in poly[1:]) if h]
        # land와 minor_islands에 같은 섬이 겹쳐 든 것은 하나만 둔다
        k=json.dumps(out)
        if k in seen:continue
        seen.add(k);polys.append(out)
    props={'land_sha256':land_sha(),'outside_sha256':sha(os.path.join(BASE,'outside.geojson'))}
    for key,rel in zip(('ne_land_sha256','ne_minor_islands_sha256','n03_sha256'),NE+(N03,)):props[key]=sha(os.path.join(IMP,rel))
    # 다각형마다 한 줄이라 원본이 바뀌면 diff가 섬 단위로 보인다
    head=json.dumps({'type':'Feature','properties':props,'geometry':{'type':'MultiPolygon','coordinates':[]}},separators=(',',':'))
    k=head.rindex('[]')
    text='{"type":"FeatureCollection","features":[\n'+head[:k+1]+'\n'+',\n'.join(json.dumps(p,separators=(',',':')) for p in polys)+'\n'+head[k+1:]+'\n]}\n'
    open(OUT,'w',encoding='utf-8').write(text)
    print(f'foreign.geojson: Natural Earth {len(ne)}개 중 일본 {gone["japan"]}·제외 지역 {gone["areas"]}·창 안 허용 구역 밖 {len(gone["zone"])} {gone["zone"]} 뺌, N03 섬 {len(isl)}개 (원본 {sum(picked.values())}조각), '
          f'다각형 {len(polys)}, 꼭짓점 {sum(len(r) for p in polys for r in p)}, {len(text)//1024}KB')

if __name__=='__main__':main()
