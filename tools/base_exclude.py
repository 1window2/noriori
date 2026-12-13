# -*- coding: utf-8 -*-
# 배경 지도에서 일본의 실효 지배 밖인 섬을 뺀다 (사용자 결정 2026-11-07).
# N03 행정구역은 일본 측 행정구역이라 러시아가 관할하는 北方領土(国後·択捉·色丹·歯舞群島)와 竹島(독도)를 땅으로 넣는다.
# 철도 데이터에는 이 지역의 역·선로가 없다. 배경의 땅·경계·도도부현 면만 고친다.
#   python3 -I tools/base_exclude.py           data/base의 land·border·pref.geojson에서 뺀다 (gen_base.sh 뒤)
#   python3 -I tools/base_exclude.py --check   남은 조각이 있거나 가림막(outside.geojson)이 어긋나면 멈춘다 (gen_tiles)
import hashlib,json,os,sys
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

def area_points():
    """AREAS 상자마다 네 모서리와 가운데"""
    for name,a,b,c,d in AREAS:
        for x,y in ((a,b),(c,b),(a,d),(c,d),((a+c)/2,(b+d)/2)):yield name,x,y

def land_sha():
    return hashlib.sha256(open(os.path.join(BASE,'land.geojson'),'rb').read()).hexdigest()

def _in_ring(ring,x,y):
    hit=False
    for (x1,y1),(x2,y2) in zip(ring,ring[1:]):
        if (y1>y)!=(y2>y) and x<x1+(y-y1)*(x2-x1)/(y2-y1):hit=not hit
    return hit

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
        print(f'배경 제외 영역 비어 있음, 가림막 점검 통과 (일본 {len(JAPAN_POINTS)}점 열림, 덮을 점 {len(FOREIGN_POINTS)+len(list(area_points()))}개 덮임)');sys.exit(0)
    for f in FILES:
        p=os.path.join(BASE,f);geo=json.load(open(p,encoding='utf-8'))
        n=clean(geo)
        # mapshaper처럼 한 줄에 한 feature로 쓴다
        if n:open(p,'w',encoding='utf-8').write('{"type":"FeatureCollection", "features": [\n'+',\n'.join(json.dumps(ft,ensure_ascii=False,separators=(',',':')) for ft in geo['features'])+']}\n')
        print(f,'뺀 조각',n)
