# -*- coding: utf-8 -*-
# 일반·지형 지도의 지명 이름표(도도부현 47, 시 이름)를 만든다. 파이썬 표준 라이브러리만 쓴다 (DESIGN §7.2 「지명과 도로 번호」).
# 온라인 배경(OpenFreeMap)의 지명은 쓰지 않는다: 나라 칸이 없어 한국·러시아·北方領土의 지명을 가를 수 없고, 한국어 표기도 앱과 다르다.
# 도도부현 자리는 data/base/pref.geojson의 가장 큰 땅에서 가장자리와 가장 먼 점이고, 이름은 앱 번역(prefNames)이다.
# 시는 data/base/places.csv다(좌표·인구·영어 이름은 Wikidata CC0, 한국어는 앱의 같은 이름 역 표기, ko_source가 hand인 행은 같은 표기법으로 손으로 적음).
#   python3 -I tools/gen_place_labels.py           apps/noriori/lib/features/map/place_labels.g.dart를 다시 쓴다
#   python3 -I tools/gen_place_labels.py --check   다시 만든 글이 파일과 다르거나, 지명 하나라도 일본 땅 밖이거나, 도로 번호 범위가 땅과 어긋나면 멈춘다
import csv,json,math,os,sys
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from base_exclude import load_polys,ring_area
ROOT=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..')
OUT=os.path.join(ROOT,'apps','noriori','lib','features','map','place_labels.g.dart')
# 도로 번호를 그리는 범위(경도, 위도). 일본 땅은 모두 안, 주변국 땅(北方領土·竹島 포함)은 모두 밖이다. 두 땅 사이 바다로만 지난다
ROAD_AREA=[(122.5,23.5),(122.5,26.5),(127.3,31.0),(128.0,32.6),(128.3,33.7),(129.0,34.3),(129.2,34.62),(129.45,34.82),(130.6,35.3),(132.8,37.0),(136.5,38.6),(138.6,41.0),
 (139.0,43.0),(140.4,45.2),(140.7,45.65),(141.9,45.66),(142.6,45.5),(144.4,44.7),(145.36,44.42),(145.42,44.1),(145.36,43.85),(145.38,43.62),(145.6,43.45),(145.838,43.42),(145.838,43.3),
 (146.2,42.4),(155.0,30.0),(155.0,23.5),(143.0,23.5),(137.5,20.0),(135.0,20.0),(131.0,23.5),(122.5,23.5)]

def inside(ring,x,y):
    hit=False;j=len(ring)-1
    for i in range(len(ring)):
        (xi,yi),(xj,yj)=ring[i][:2],ring[j][:2]
        if (yi>y)!=(yj>y) and x<(xj-xi)*(y-yi)/(yj-yi)+xi:hit=not hit
        j=i
    return hit

def edge(poly,x,y,k):
    best=1e9
    for r in poly:
        for a,b in zip(r,r[1:]):
            ax,ay,bx,by=a[0]*k,a[1],b[0]*k,b[1];dx,dy=bx-ax,by-ay;l=dx*dx+dy*dy
            t=0 if l==0 else max(0,min(1,((x*k-ax)*dx+(y-ay)*dy)/l))
            best=min(best,math.hypot(x*k-ax-t*dx,y-ay-t*dy))
    return best

def middle(poly):
    # 칸을 좁혀 가며 가장자리에서 가장 먼 점을 찾는다
    xs=[p[0] for p in poly[0]];ys=[p[1] for p in poly[0]];x0,x1,y0,y1=min(xs),max(xs),min(ys),max(ys);best=(-1,0,0)
    k=math.cos(math.radians((y0+y1)/2))
    for _ in range(4):
        n=14;sx,sy=(x1-x0)/n,(y1-y0)/n
        for i in range(n+1):
            for j in range(n+1):
                x,y=x0+i*sx,y0+j*sy
                if inside(poly[0],x,y) and not any(inside(h,x,y) for h in poly[1:]):
                    d=edge(poly,x,y,k)
                    if d>best[0]:best=(d,x,y)
        _,x,y=best;x0,x1,y0,y1=x-sx,x+sx,y-sy,y+sy
    return round(best[2],3),round(best[1],3)

def prefs():
    big={}
    for f in json.load(open(os.path.join(ROOT,'data','base','pref.geojson'),encoding='utf-8'))['features']:
        g=f['geometry'];c=f['properties']['pref']
        for p in g['coordinates'] if g['type']=='MultiPolygon' else [g['coordinates']]:
            if c not in big or abs(ring_area(p[0]))>abs(ring_area(big[c][0])):big[c]=p
    if sorted(big)!=list(range(1,48)):raise SystemExit('도도부현이 47개가 아닙니다')
    return [middle(big[c]) for c in range(1,48)]

def cities():
    with open(os.path.join(ROOT,'data','base','places.csv'),encoding='utf-8',newline='') as f:rows=list(csv.DictReader(f))
    return sorted(rows,key=lambda r:(int(r['tier']),-int(r['pop']),r['code']))

def render():
    q=lambda s:"'"+s.replace("'",r"\'")+"'"
    return '\n'.join(['// 만든 도구: tools/gen_place_labels.py (손으로 고치지 않는다). 원본: data/base/pref.geojson, data/base/places.csv','',
        '/// 도도부현 이름표 자리. 차례는 도도부현 번호(1~47)이고 이름은 앱 번역이다','const prefLabelSpots = <(double lat, double lon)>[',
        *[f'  ({la}, {lo}),' for la,lo in prefs()],'];','',
        '/// 시 이름표. 앞에 있을수록 먼저 자리를 잡는다. [major]는 현청 소재지·정령시·지역 거점이다',
        'const cityLabels = <({double lat, double lon, bool major, String ja, String ko, String en})>[',
        *[f"  (lat: {r['lat']}, lon: {r['lon']}, major: {'true' if r['tier']=='1' else 'false'}, ja: {q(r['ja'])}, ko: {q(r['ko'])}, en: {q(r['en'])})," for r in cities()],'];','',
        '/// 도로 번호를 그리는 범위(경도, 위도). 일본 땅은 모두 안, 주변국 땅은 모두 밖이다','const roadNumberArea = <List<double>>[',
        *[f'  [{x}, {y}],' for x,y in ROAD_AREA],'];',''])

def check():
    bad=[]
    if not os.path.exists(OUT) or open(OUT,encoding='utf-8').read()!=render():bad.append('place_labels.g.dart가 지금 원본과 다릅니다. 인자 없이 다시 돌리세요')
    land=load_polys('land.geojson');boxes=[(min(p[0] for p in q[0]),min(p[1] for p in q[0]),max(p[0] for p in q[0]),max(p[1] for p in q[0]),q) for q in land]
    for r in cities():
        x,y=float(r['lon']),float(r['lat'])
        if not any(a<=x<=c and b<=y<=d and inside(q[0],x,y) for a,b,c,d,q in boxes):bad.append(f"일본 땅 밖의 지명: {r['ja']} ({y}, {x})")
    for q in land:
        if any(not inside(ROAD_AREA,*p[:2]) for p in q[0]):bad.append(f'도로 번호 범위 밖의 일본 땅: {q[0][0]}')
    for q in load_polys('foreign.geojson'):
        if any(inside(ROAD_AREA,*p[:2]) for p in q[0]):bad.append(f'도로 번호 범위 안의 주변국 땅: {q[0][0]}')
    if bad:print('\n'.join(bad[:30]));raise SystemExit(f'지명 이름표 {len(bad)}건')
    print('지명 이름표 확인: 도도부현 47, 시',len(cities()))

if __name__=='__main__':
    if '--check' in sys.argv:check()
    else:
        with open(OUT,'w',encoding='utf-8') as f:f.write(render())
        check()
