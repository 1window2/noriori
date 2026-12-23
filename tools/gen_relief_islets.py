# -*- coding: utf-8 -*-
# 지형 지도의 저배율 바다 면(terrain-sea)이 덮는 작은 섬을 되살릴 모양을 data/base/land.geojson에서 만든다. 파이썬 표준 라이브러리만 쓴다 (DESIGN §7.2 「지형」).
# 온라인 배경의 z8 미만 바다 면은 화면에서 5px쯤보다 작은 섬을 빼고 그려져 있다. 2026-12-23에 타일을 풀어 land의 섬과 견주면 덮인 섬은
# z7에서 1km²(가장 큰 것 5.6), z6에서 5km²(31), z5에서 30km²(94) 안팎까지였다. 그 크기의 섬만 바다 면 위에 땅 색으로 다시 칠한다.
#   python3 -I tools/gen_relief_islets.py           apps/noriori/lib/features/map/relief_islets.g.dart를 다시 쓴다 (land.geojson을 바꾼 뒤)
#   python3 -I tools/gen_relief_islets.py --check   다시 만든 글이 파일과 다르면 멈춘다 (tools/base_exclude.py --check가 부른다)
import math,os,sys
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from base_exclude import load_polys,land_sha,ring_area
OUT=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..','apps','noriori','lib','features','map','relief_islets.g.dart')
# (넓이 km² 이하, 되살리는 배율의 끝(미만), 줄이는 간격 도)
STEPS=((6,8,.0012),(32,7,.003),(100,6,.005))
SMALLEST=.2   # 이보다 작은 섬은 z8 바로 아래에서도 2px 안팎이라 땅 가장자리 선(terrain-coast)만으로 찬다

def simplify(pts,eps):
    # Douglas–Peucker. 고리는 가장 먼 두 점에서 갈라 줄인다
    def cut(a):
        if len(a)<3:return a
        (x0,y0),(x1,y1)=a[0],a[-1];dx,dy=x1-x0,y1-y0;l=math.hypot(dx,dy);best=(0,0)
        for i,(x,y) in enumerate(a[1:-1],1):
            d=abs((x-x0)*dy-(y-y0)*dx)/l if l else math.hypot(x-x0,y-y0)
            if d>best[0]:best=(d,i)
        return cut(a[:best[1]+1])[:-1]+cut(a[best[1]:]) if best[0]>eps else [a[0],a[-1]]
    far=max(range(len(pts)),key=lambda i:math.hypot(pts[i][0]-pts[0][0],pts[i][1]-pts[0][1]))
    return cut(pts[:far+1])[:-1]+cut(pts[far:])

def islets():
    out=[]
    for poly in load_polys('land.geojson'):
        ring=[tuple(p[:2]) for p in poly[0]];km2=abs(ring_area(ring))*111.32**2*math.cos(math.radians(ring[0][1]))
        step=next(((to,eps) for limit,to,eps in STEPS if km2<=limit),None)
        if km2<SMALLEST or step is None:continue
        to,eps=step;flat=[]
        for x,y in simplify(ring,eps):
            p=(round(x,3),round(y,3))
            if not flat or flat[-1]!=p:flat.append(p)
        if len(flat)>=4:out.append((to,flat))
    return sorted(out)

def render():
    q=islets()
    return '\n'.join(['// 만든 도구: tools/gen_relief_islets.py (손으로 고치지 않는다). 원본: data/base/land.geojson',f'// land_sha256: {land_sha()}','',
        '/// 저배율 바다 면이 덮는 작은 섬. [to] 배율 미만에서 땅 색으로 되살린다. 고리는 경도·위도를 번갈아 적는다','const reliefIslets = <({int to, List<double> ring})>[',
        *[f"  (to: {to}, ring: [{', '.join(f'{x}, {y}' for x,y in r)}])," for to,r in q],'];',''])

if __name__=='__main__':
    text=render()
    if '--check' in sys.argv:
        if not os.path.exists(OUT) or open(OUT,encoding='utf-8').read()!=text:raise SystemExit('relief_islets.g.dart가 지금 land.geojson과 다릅니다. python3 -I tools/gen_relief_islets.py를 돌리세요')
    else:
        with open(OUT,'w',encoding='utf-8') as f:f.write(text)
        q=islets();print('작은 섬',len(q),'꼭짓점',sum(len(r) for _,r in q),'글자',len(text))
