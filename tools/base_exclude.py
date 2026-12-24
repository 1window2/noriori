# -*- coding: utf-8 -*-
# 배경 지도에서 일본의 실효 지배 밖인 섬을 뺀다 (사용자 결정 2026-11-07).
# N03 행정구역은 일본 측 행정구역이라 러시아가 관할하는 北方領土(国後·択捉·色丹·歯舞群島)와 竹島(독도)를 땅으로 넣는다.
# 철도 데이터에는 이 지역의 역·선로가 없다. 배경의 땅·경계·도도부현 면만 고친다.
#   python3 -I tools/base_exclude.py           data/base의 land·border·pref.geojson에서 뺀다 (gen_base.sh 뒤)
#   python3 -I tools/base_exclude.py --check   남은 조각이 있거나 가림막(outside.geojson)·주변국 땅(foreign.geojson)이 어긋나면 멈춘다 (gen_tiles)
import json,math,os,sys
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from common import file_sha256
ROOT=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..')
BASE=os.path.join(ROOT,'data','base')
FILES=('land.geojson','border.geojson','pref.geojson')

# 조각의 경계 상자(서·남·동·북)가 이 안에 들면 뺀다.
# 根室 해협 건너편: 野付·知床 쪽 일본 관할 섬은 북위 43.6도 아래이거나 동경 145.35도 서쪽이다.
# 珸瑶瑁 수도 건너편(歯舞群島): 納沙布岬(145.817E) 동쪽. 根室 반도 남쪽의 ユルリ島·モユルリ島는 북위 43.3도 아래다
AREAS=[
    ('北方領土 国後·択捉·色丹', 145.35, 43.6, 149.5, 46.0),
    ('北方領土 歯舞群島', 145.83, 43.35, 146.5, 43.7),
    ('竹島', 131.8, 37.2, 131.95, 37.3),
]

# 일반 지도의 가림막(data/base/outside.geojson, tools/gen_base_outside.py)이 덮지 않아야 하는 일본의 점과 덮어야 하는 점.
# 다리는 바다 위라 구멍이 육지보다 넓어야 보인다
JAPAN_POINTS=[
    ('東京',139.767,35.681),('大阪',135.496,34.702),('札幌',141.351,43.068),('福岡',130.421,33.590),
    ('那覇',127.679,26.214),('納沙布岬',145.817,43.385),
    ('明石海峡大橋',135.0217,34.6167),('瀬戸大橋',133.81,34.40),('関門橋',130.958,33.962),
    ('関西国際空港連絡橋',135.2725,34.418),('レインボーブリッジ',139.763,35.636),('アクアライン 橋',139.87,35.45),
]
FOREIGN_POINTS=[
    ('ソウル',126.978,37.566),('釜山',129.075,35.180),('ユジノサハリンスク',142.738,46.959),('台北',121.565,25.033),
    ('上海',121.474,31.230),('ウラジオストク',131.886,43.115),('国後島 古釜布',145.857,43.995),
    ('択捉島',148.0,45.0),('色丹島',146.75,43.80),('歯舞群島 貝殻島',145.857,43.390),('竹島',131.866,37.241),
]

# 주변국 땅(data/base/foreign.geojson, tools/gen_base_foreign.py)의 일본 둘레 창(서·남·동·북). 일본 땅이 모두 이 안에 든다.
# 창 안 foreign 조각은 대표점이 아래 허용 구역(일본 밖 땅) 안이어야 한다. 처음 보는 조각이 생기면 일본 섬이 섞였는지 보고 구역을 더한다.
# 구역은 일본 섬(尖閣·与那国·対馬·隠岐·奥尻·礼文·宗谷)에서 0.15도 넘게 떨어지게 잡았다. AREAS도 허용 구역이다(실효 지배 밖)
FOREIGN_WINDOW=(120.0,18.0,156.0,47.0)
FOREIGN_ZONES=[
    ('중국 연안·대만 북쪽 섬', 120.0, 24.7, 123.2, 41.5),
    ('대만·澎湖·蘭嶼', 120.0, 21.8, 122.2, 24.7),
    ('바탄·바부얀 제도와 루손 북부', 120.0, 18.0, 122.4, 21.2),
    ('한반도 서·남해안', 124.0, 33.0, 129.0, 43.5),
    ('한반도 동남해안', 129.0, 34.95, 131.0, 43.5),
    ('울릉도·독도', 130.7, 37.1, 132.0, 37.7),
    ('연해주 남부', 130.0, 42.0, 135.5, 47.0),
    ('연해주 북부', 135.5, 43.5, 139.5, 47.0),
    ('사할린·모네론', 141.0, 45.75, 145.0, 47.0),
    ('쿠릴 열도 우루프 이북', 149.3, 45.6, 156.0, 47.0),
    ('북마리아나 제도', 144.5, 18.0, 146.5, 21.0),
]+AREAS

# foreign 점검의 점. 섬 안쪽 점이다(30m 간격으로 줄인 N03 다각형의 대표점에서 잡음)
# 실효 지배 밖이라 foreign에만 있어야 하는 땅
FOREIGN_ONLY=[
    ('国後島',146.1865,44.3445),('択捉島',148.084,45.2171),('色丹島',146.754,43.8147),
    ('歯舞群島 貝殻島',145.8926,43.3847),('歯舞群島 水晶島',145.9211,43.4302),
    ('竹島 東島',131.8698,37.2398),('竹島 西島',131.8644,37.2426),
]
# land에만 있어야 하는 일본 땅(국경 가까운 섬과 곶)
JAPAN_ONLY=[
    ('魚釣島',123.4765,25.7432),('久場島',123.6824,25.9231),('大正島',124.5589,25.9224),('南小島',123.5498,25.723),('北小島',123.5428,25.7292),
    ('与那国島',122.9878,24.4555),('波照間島',123.7822,24.0613),('対馬',129.3868,34.5832),('納沙布岬',145.81,43.383),('宗谷岬',141.935,45.515),
    ('小笠原 父島',142.2097,27.0569),('南鳥島',153.9789,24.2858),
]
# 일본의 작은 섬. 이 점 둘레 NEAR_KM 안에 foreign 조각이 하나도 없어야 한다(자리가 어긋난 Natural Earth 섬을 잡는다).
# 沖ノ鳥島·孀婦岩·肥前鳥島는 30m로 줄이면 land에서도 사라지는 바위라 점만 본다
JAPAN_ISLETS=[
    ('沖ノ鳥島',136.0819,20.4253),('南鳥島',153.9789,24.2858),('孀婦岩',140.3425,29.7942),('鳥島',140.3004,30.4844),('西之島',140.8793,27.2438),
    ('北硫黄島',141.283,25.4278),('硫黄島',141.3177,24.7868),('南硫黄島',141.4629,24.2349),
    ('北大東島',131.3083,25.9511),('南大東島',131.2444,25.8485),('沖大東島',131.1879,24.4701),
    ('肥前鳥島',128.10,32.22),('男女群島 女島',128.351,32.0044),('男女群島 男島',128.4031,32.0475),
    ('魚釣島',123.4765,25.7432),('久場島',123.6824,25.9231),('大正島',124.5589,25.9224),('南小島',123.5498,25.723),('北小島',123.5428,25.7292),
    ('与那国島',122.9878,24.4555),('波照間島',123.7822,24.0613),('対馬',129.3868,34.5832),('隠岐 島後',133.2762,36.255),
    ('礼文島',141.0293,45.426),('利尻島',141.2304,45.1782),
]
NEAR_KM=5.0
# foreign.geojson에 둘 수 있는 속성(지문). 나라 이름·국경 같은 속성은 넣지 않는다. 타일에는 하나도 넣지 않는다 (gen_tiles -x)
FOREIGN_META=('land_sha256','outside_sha256','ne_land_sha256','ne_minor_islands_sha256','n03_sha256')

class PolyIndex:
    """다각형 묶음의 점 포함 판정. 큰 다각형(대륙)도 빠르게 보려고 변을 위도 띠(BAND도)마다 나눠 둔다"""
    BAND=0.1
    def __init__(self,polys):
        self.polys=[]
        for p in polys:
            xs=[q[0] for r in p for q in r];ys=[q[1] for r in p for q in r]
            bands={}
            for r in p:
                for (x1,y1),(x2,y2) in zip(r,r[1:]):
                    if y1==y2:continue
                    for k in range(int(min(y1,y2)//self.BAND),int(max(y1,y2)//self.BAND)+1):bands.setdefault(k,[]).append((x1,y1,x2,y2))
            self.polys.append(((min(xs),min(ys),max(xs),max(ys)),bands,p))
    def hits(self,x,y):
        """점을 품은 다각형 번호들"""
        out=[]
        for i,((a,b,c,d),bands,_) in enumerate(self.polys):
            if not(a<=x<=c and b<=y<=d):continue
            n=0
            for x1,y1,x2,y2 in bands.get(int(y//self.BAND),()):
                if (y1>y)!=(y2>y) and x<x1+(y-y1)*(x2-x1)/(y2-y1):n+=1
            if n%2:out.append(i)
        return out
    def near(self,x,y,km):
        """점을 품었거나 점 둘레 km 안에 꼭짓점이 있는 다각형 번호들"""
        if not hasattr(self,'cells'):
            self.cells={}
            for i,(_,_,p) in enumerate(self.polys):
                for r in p:
                    for q in r:self.cells.setdefault((int(q[0]//self.BAND),int(q[1]//self.BAND)),set()).add(i)
        kx=111.32*math.cos(math.radians(y));ky=110.57
        cx,cy=int(x//self.BAND),int(y//self.BAND);reach=int(km/ky//self.BAND)+1
        out=set(self.hits(x,y))
        for i in {i for a in range(cx-reach,cx+reach+1) for b in range(cy-reach,cy+reach+1) for i in self.cells.get((a,b),())}-out:
            if any(math.hypot((q[0]-x)*kx,(q[1]-y)*ky)<=km for r in self.polys[i][2] for q in r):out.add(i)
        return sorted(out)

def load_polys(name):
    out=[]
    for ft in json.load(open(os.path.join(BASE,name),encoding='utf-8'))['features']:
        g=ft['geometry']
        if g:out+=g['coordinates'] if g['type']=='MultiPolygon' else [g['coordinates']]
    return out

def foreign_problems():
    """주변국 땅의 문제를 모아 돌려준다. 비면 통과"""
    p=os.path.join(BASE,'foreign.geojson')
    if not os.path.exists(p):return ['data/base/foreign.geojson이 없습니다']
    fts=json.load(open(p,encoding='utf-8'))['features']
    out=[]
    if len(fts)!=1 or fts[0]['geometry']['type']!='MultiPolygon':out.append('foreign.geojson은 MultiPolygon 하나여야 합니다')
    props=fts[0]['properties']
    if set(props)!=set(FOREIGN_META):out.append(f'foreign.geojson 속성이 지문 {FOREIGN_META}과 다릅니다: {sorted(props)}')
    if props.get('land_sha256')!=land_sha():out.append('land.geojson이 바뀌었는데 foreign.geojson을 다시 만들지 않았습니다')
    if props.get('outside_sha256')!=file_sha256(os.path.join(BASE,'outside.geojson')):out.append('outside.geojson이 바뀌었는데 foreign.geojson을 다시 만들지 않았습니다')
    F=PolyIndex(fts[0]['geometry']['coordinates']);L=PolyIndex(load_polys('land.geojson'))
    out+=[f'foreign에 없음: {n}' for n,x,y in FOREIGN_ONLY if not F.hits(x,y)]
    out+=[f'land에 남음: {n}' for n,x,y in FOREIGN_ONLY if L.hits(x,y)]
    out+=[f'land에 없음: {n}' for n,x,y in JAPAN_ONLY if not L.hits(x,y)]
    out+=[f'foreign에 듦: {n}' for n,x,y in JAPAN_ONLY if F.hits(x,y)]
    out+=[f'일본 섬 {n} 둘레 {NEAR_KM:g}km에 foreign 조각' for n,x,y in JAPAN_ISLETS if F.near(x,y,NEAR_KM)]
    for _,_,poly in F.polys:
        x,y=interior_point(poly)
        if not foreign_zone(x,y):out.append(f'일본 둘레 창 안 미등록 foreign 조각 ({x:.3f},{y:.3f}). 일본 섬이면 gen_base_foreign이 빼게 하고, 타국 땅이면 FOREIGN_ZONES에 더합니다')
    # land 꼭짓점 표본(10개에 하나)이 foreign 안에 들면 두 층이 겹친다
    n=0
    for _,_,poly in L.polys:
        for x,y in poly[0][::10]:
            n+=1
            if F.hits(x,y):out.append(f'land 꼭짓점이 foreign 안 ({x},{y})');break
    foreign_problems.samples=n
    return out

def in_box(box,x,y):return box[0]<=x<=box[2] and box[1]<=y<=box[3]

def foreign_zone(x,y):
    """창 안 점이 든 허용 구역 이름. 창 밖이면 '창 밖', 어느 구역에도 없으면 None"""
    if not in_box(FOREIGN_WINDOW,x,y):return '창 밖'
    for name,a,b,c,d in FOREIGN_ZONES:
        if a<=x<=c and b<=y<=d:return name
    return None

def area_points():
    """AREAS 상자마다 네 모서리와 가운데"""
    for name,a,b,c,d in AREAS:
        for x,y in ((a,b),(c,b),(a,d),(c,d),((a+c)/2,(b+d)/2)):yield name,x,y

def land_sha():
    return file_sha256(os.path.join(BASE,'land.geojson'))

def _in_ring(ring,x,y):
    hit=False
    for (x1,y1),(x2,y2) in zip(ring,ring[1:]):
        if (y1>y)!=(y2>y) and x<x1+(y-y1)*(x2-x1)/(y2-y1):hit=not hit
    return hit

def ring_area(ring):
    """넓이(부호 있음). 반시계면 양수"""
    return sum(a[0]*b[1]-b[0]*a[1] for a,b in zip(ring,ring[1:]+ring[:1]))/2

def simplify_line(a,eps):
    """Douglas–Peucker. 두 끝을 잇는 선에서 eps보다 먼 점만 남긴다"""
    if len(a)<3:return a
    (x0,y0),(x1,y1)=a[0],a[-1];dx,dy=x1-x0,y1-y0;l=math.hypot(dx,dy);best=(0,0)
    for i,(x,y) in enumerate(a[1:-1],1):
        d=abs((x-x0)*dy-(y-y0)*dx)/l if l else math.hypot(x-x0,y-y0)
        if d>best[0]:best=(d,i)
    return simplify_line(a[:best[1]+1],eps)[:-1]+simplify_line(a[best[1]:],eps) if best[0]>eps else [a[0],a[-1]]

def in_rings(rings,x,y):
    """짝홀 규칙. 다각형 하나의 고리들(바깥과 구멍)이나 서로 겹치지 않는 고리 묶음에 쓴다"""
    return sum(_in_ring(r,x,y) for r in rings)%2==1

def interior_point(poly):
    """다각형 안의 대표점. 가로줄 몇 개를 그어 안쪽 구간 가운데 가장 넓은 것의 가운데를 고른다(오목해도 안에 든다)"""
    ys=[p[1] for p in poly[0]];y0,y1=min(ys),max(ys)
    best=None
    for f in (0.5,0.3,0.7,0.4,0.6,0.2,0.8,0.1,0.9):
        y=y0+(y1-y0)*f+1e-9
        xs=sorted(x1+(y-y1_)*(x2-x1)/(y2-y1_) for r in poly for (x1,y1_),(x2,y2) in zip(r,r[1:]) if (y1_>y)!=(y2>y))
        for a,b in zip(xs[::2],xs[1::2]):
            if best is None or b-a>best[0]:best=(b-a,(a+b)/2,y)
    if best is None:return poly[0][0][0],poly[0][0][1]
    return best[1],best[2]

def outside_holes():
    """가림막의 구멍(일본 육지를 약 5km 넓힌 고리)"""
    return json.load(open(os.path.join(BASE,'outside.geojson'),encoding='utf-8'))['features'][0]['geometry']['coordinates'][1:]

def outside_problems():
    """가림막의 문제를 모아 돌려준다. 비면 통과"""
    p=os.path.join(BASE,'outside.geojson')
    if not os.path.exists(p):return ['data/base/outside.geojson이 없습니다']
    ft=json.load(open(p,encoding='utf-8'))['features'][0]
    rings=ft['geometry']['coordinates']
    covered=lambda x,y:_in_ring(rings[0],x,y) and not any(_in_ring(h,x,y) for h in rings[1:])
    out=[]
    if ft['properties'].get('land_sha256')!=land_sha():out.append('land.geojson이 바뀌었는데 가림막을 다시 만들지 않았습니다')
    out+=[f'일본인데 덮임: {n}' for n,x,y in JAPAN_POINTS if covered(x,y)]
    out+=[f'덮이지 않음: {n} ({x},{y})' for n,x,y in FOREIGN_POINTS+list(area_points()) if not covered(x,y)]
    return out

def _bbox(coords):
    xs=[];ys=[]
    def walk(c):
        if isinstance(c[0],(int,float)):xs.append(c[0]);ys.append(c[1])
        else:
            for x in c:walk(x)
    walk(coords)
    return min(xs),min(ys),max(xs),max(ys)

def area_of(coords):
    x0,y0,x1,y1=_bbox(coords)
    for name,a,b,c,d in AREAS:
        if x0>=a and y0>=b and x1<=c and y1<=d:return name
    return None

def clean(geo):
    """뺀 조각 수를 돌려준다. 다각형은 조각(외곽 링 단위), 선은 선 단위로 본다"""
    out=[];gone=0
    for ft in geo['features']:
        g=ft['geometry']
        if g is None:out.append(ft);continue
        t=g['type']
        if t in('Polygon','LineString'):
            if area_of(g['coordinates']):gone+=1;continue
            out.append(ft);continue
        if t in('MultiPolygon','MultiLineString'):
            keep=[p for p in g['coordinates'] if not area_of(p)]
            gone+=len(g['coordinates'])-len(keep)
            if not keep:continue
            g['coordinates']=keep
            if len(keep)==1:g['type']=t[5:];g['coordinates']=keep[0]
        out.append(ft)
    geo['features']=out
    return gone

def left(path):
    geo=json.load(open(path,encoding='utf-8'))
    n=0
    for ft in geo['features']:
        g=ft['geometry']
        if not g:continue
        parts=g['coordinates'] if g['type'].startswith('Multi') else [g['coordinates']]
        n+=sum(1 for p in parts if area_of(p))
    return n

if __name__=='__main__':
    if '--check' in sys.argv:
        bad={f:left(os.path.join(BASE,f)) for f in FILES}
        if any(bad.values()):raise SystemExit(f'배경 지도에 뺄 섬이 남았습니다 {bad}. python3 -I tools/base_exclude.py를 돌리세요')
        problems=outside_problems()
        if problems:raise SystemExit('일반 지도 가림막이 어긋납니다: '+'; '.join(problems)+'. python3 -I tools/gen_base_outside.py를 돌리세요')
        # 앱의 일본 육지 상자(카메라 보정)도 land와 같은 판이어야 한다 (tools/gen_japan_boxes.py)
        import subprocess
        subprocess.run([sys.executable,'-I',os.path.join(os.path.dirname(os.path.abspath(__file__)),'gen_japan_boxes.py'),'--check'],check=True,stdout=subprocess.DEVNULL)
        # 지형 지도가 되살리는 작은 섬도 land에서 나온다 (tools/gen_relief_islets.py)
        subprocess.run([sys.executable,'-I',os.path.join(os.path.dirname(os.path.abspath(__file__)),'gen_relief_islets.py'),'--check'],check=True)
        # 지명 이름표와 도로 번호 범위도 land·foreign과 맞아야 한다 (tools/gen_place_labels.py)
        subprocess.run([sys.executable,'-I',os.path.join(os.path.dirname(os.path.abspath(__file__)),'gen_place_labels.py'),'--check'],check=True)
        # 주변국의 국경선과 국명 자리도 land·foreign과 맞아야 한다 (tools/gen_foreign_borders.py)
        subprocess.run([sys.executable,'-I',os.path.join(os.path.dirname(os.path.abspath(__file__)),'gen_foreign_borders.py'),'--check'],check=True)
        problems=foreign_problems()
        if problems:raise SystemExit('주변국 땅(foreign.geojson)이 어긋납니다: '+'; '.join(problems[:20])+'. python3 -I tools/gen_base_foreign.py를 돌리거나 점검 목록을 고칩니다')
        print(f'배경 제외 영역 비어 있음, 가림막 점검 통과 (일본 {len(JAPAN_POINTS)}점 열림, 덮을 점 {len(FOREIGN_POINTS)+len(list(area_points()))}개 덮임), '
              f'주변국 땅 점검 통과 (실효 지배 밖 {len(FOREIGN_ONLY)}점·일본 {len(JAPAN_ONLY)}점·작은 섬 {len(JAPAN_ISLETS)}곳·land 꼭짓점 {foreign_problems.samples}개)');sys.exit(0)
    for f in FILES:
        p=os.path.join(BASE,f);geo=json.load(open(p,encoding='utf-8'))
        n=clean(geo)
        # mapshaper처럼 한 줄에 한 feature로 쓴다
        if n:open(p,'w',encoding='utf-8').write('{"type":"FeatureCollection", "features": [\n'+',\n'.join(json.dumps(ft,ensure_ascii=False,separators=(',',':')) for ft in geo['features'])+']}\n')
        print(f,'뺀 조각',n)
