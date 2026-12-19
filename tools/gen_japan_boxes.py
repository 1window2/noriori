# -*- coding: utf-8 -*-
# 지도 카메라 보정(DESIGN §7.2 이동 범위)에 쓰는 일본 육지 상자를 data/base/land.geojson에서 만든다. 파이썬 표준 라이브러리만 쓴다.
# 앱은 낮은 배율(z8 미만)에서 손을 뗐을 때 화면에 일본 땅이 하나도 없으면 가장 가까운 상자 쪽으로 살짝 되돌린다.
# 육지 다각형을 그대로 넣으면 수만 꼭짓점이라, 큰 섬은 1도 칸으로 잘라 칸마다 경계 상자를 두고 작은 섬은 0.5도 칸마다 묶은 상자로 줄인다.
#   python3 -I tools/gen_japan_boxes.py           apps/noriori/lib/features/map/japan_land_boxes.g.dart를 다시 쓴다 (land.geojson을 바꾼 뒤, gen_base.sh 끝)
#   python3 -I tools/gen_japan_boxes.py --check   land.geojson 지문이 파일 머리와 다르면 멈춘다 (tools/base_exclude.py --check가 부른다)
import math,os,re,sys
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from base_exclude import load_polys,land_sha,ring_area
ROOT=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..')
OUT=os.path.join(ROOT,'apps','noriori','lib','features','map','japan_land_boxes.g.dart')
BIG=1.0     # 경계 상자의 가로나 세로가 이 도수를 넘으면 칸으로 자른다
CELL=1.0    # 큰 섬을 자르는 칸
GROUP=0.5   # 작은 섬을 묶는 칸

def clip(ring,x0,y0,x1,y1):
    pts=ring[:-1]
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
    return pts if len(pts)>=3 and ring_area(pts+[pts[0]]) else None

def bbox(pts):
    xs=[p[0] for p in pts];ys=[p[1] for p in pts]
    return [min(ys),min(xs),max(ys),max(xs)]   # 남·서·북·동

def boxes():
    out=[];groups={}
    for poly in load_polys('land.geojson'):
        s,w,n,e=bbox(poly[0])
        if e-w>BIG or n-s>BIG:
            for i in range(math.floor(w/CELL),math.floor(e/CELL)+1):
                for j in range(math.floor(s/CELL),math.floor(n/CELL)+1):
                    part=clip(poly[0],i*CELL,j*CELL,(i+1)*CELL,(j+1)*CELL)
                    if part:out.append(bbox(part))
        else:
            k=(math.floor((w+e)/2/GROUP),math.floor((s+n)/2/GROUP))
            g=groups.get(k)
            groups[k]=[s,w,n,e] if g is None else [min(g[0],s),min(g[1],w),max(g[2],n),max(g[3],e)]
    out+=groups.values()
    # 바깥으로 소수 3자리(약 100m)에 맞추고, 다른 상자 안에 든 상자는 뺀다
    out=sorted({(math.floor(s*1000)/1000,math.floor(w*1000)/1000,math.ceil(n*1000)/1000,math.ceil(e*1000)/1000) for s,w,n,e in out})
    inside=lambda a,b:a!=b and b[0]<=a[0] and b[1]<=a[1] and b[2]>=a[2] and b[3]>=a[3]
    return [a for a in out if not any(inside(a,b) for b in out)]

def render(bs):
    head=('// 만든 도구: tools/gen_japan_boxes.py (손으로 고치지 않는다). 원본: data/base/land.geojson\n'
          f'// land_sha256: {land_sha()}\n\n'
          "import 'fit_camera.dart';\n\n"
          '/// 일본 육지(실효 지배 땅)를 덮는 경계 상자. 큰 섬은 1도 칸마다, 작은 섬은 0.5도 칸마다 묶었다 (DESIGN §7.2 이동 범위)\n'
          'const japanLandBoxes = <GeoBox>[\n')
    body=''.join(f'  (south: {s}, west: {w}, north: {n}, east: {e}),\n' for s,w,n,e in bs)
    return head+body+'];\n'

if __name__=='__main__':
    if '--check' in sys.argv:
        if not os.path.exists(OUT):raise SystemExit('japan_land_boxes.g.dart가 없습니다. python3 -I tools/gen_japan_boxes.py를 돌리세요')
        m=re.search(r'land_sha256: ([0-9a-f]{64})',open(OUT,encoding='utf-8').read())
        if not m or m.group(1)!=land_sha():raise SystemExit('land.geojson이 바뀌었는데 일본 육지 상자를 다시 만들지 않았습니다. python3 -I tools/gen_japan_boxes.py를 돌리세요')
        print('일본 육지 상자 지문 일치');sys.exit(0)
    bs=boxes()
    text=render(bs)
    open(OUT,'w',encoding='utf-8').write(text)
    print(f'japan_land_boxes.g.dart: 상자 {len(bs)}개, {len(text)//1024}KB')
