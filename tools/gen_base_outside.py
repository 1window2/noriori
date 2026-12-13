# -*- coding: utf-8 -*-
# 일반 지도(도로·건물)의 가림막 data/base/outside.geojson을 만든다. 파이썬 표준 라이브러리만 쓴다.
# 온라인 배경의 도로·건물은 온 세계 것이다. 내장 배경은 일본의 실효 지배 육지만 있고 그 밖은 바다 색이라,
# 그대로 그리면 한국·사할린·대만과 뺀 섬(tools/base_exclude.py AREAS)의 도로가 바다 위에 뜬다.
# 그래서 일본 육지를 약 5km 넓힌 구멍만 남기고 온 세계를 바다 색으로 덮는 면을 만든다 (DESIGN §7.2).
#   python3 -I tools/gen_base_outside.py    data/base/land.geojson과 AREAS에서 다시 만든다 (land를 바꾼 뒤)
# 방법: 0.01도 격자에 육지를 칸 단위로 칠하고(선이 지나는 칸도 육지) 원판으로 넓힌다. AREAS 상자(여유 0.005도)의 칸은
# 일본 육지 칸만 빼고 비운다(知床岬 끝은 상자 1 안에 있다). 바깥과 닿지 않는 안쪽 바다는 구멍에 넣고, 대각선으로만 닿는 칸을 풀어
# 칸 경계를 따라 고리를 딴 뒤 줄인다(Douglas-Peucker, 반 칸 미만). 육지와 AREAS에 닿은 꼭짓점은 줄이지 않는다.
# 만든 면은 tools/base_exclude.py의 점(도시·다리·AREAS 모서리)으로 스스로 점검하고, land.geojson의 지문을 적어 둔다(--check가 대조)
import json,math,os,sys
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from base_exclude import AREAS,JAPAN_POINTS,FOREIGN_POINTS,area_points,land_sha
ROOT=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..')
BASE=os.path.join(ROOT,'data','base')
OUT=os.path.join(BASE,'outside.geojson')

STEP=0.01           # 격자 한 칸(도)
LON0,LAT0=122.0,23.5 # 격자 원점. 일본 육지(122.93~153.99E, 24.04~45.53N)와 넓힌 폭이 다 든다
W,H=3300,2300       # 155.0E, 46.5N까지
BUFFER_KM=5.0       # 육지에서 넓히는 거리. 明石海峡·瀬戸大橋·関門·関西空港·レインボーブリッジ·アクアライン 다리가 든다
AREA_MARGIN=0.005   # AREAS 상자를 이만큼 넓혀 비운다
TOL=0.45            # 줄이기 허용 오차(칸). 반 칸 미만이라 떨어진 고리끼리 겹치지 않는다
FULL=(1<<W)-1

def col(x):return (x-LON0)/STEP
def row(y):return (y-LAT0)/STEP

def to_int(cells):
    """칸 바이트(0/1) 한 줄을 비트 정수로. 비트 i가 칸 i다"""
    return int(bytes(cells).translate(BITS)[::-1],2)
BITS=bytes.maketrans(b'\x00\x01',b'01')

def rings_of(path):
    geo=json.load(open(path,encoding='utf-8'))
    for ft in geo['features']:
        g=ft['geometry']
        for poly in (g['coordinates'] if g['type']=='MultiPolygon' else [g['coordinates']]):
            for ring in poly:yield ring

def rasterize(rings):
    """육지 칸. 칸 가운데가 안에 든 칸(짝홀 규칙)과 선이 지나는 칸을 모두 육지로 본다"""
    grid=[bytearray(W) for _ in range(H)]
    cross=[[] for _ in range(H)]
    for ring in rings:
        for (x1,y1),(x2,y2) in zip(ring,ring[1:]):
            # 칸 가운데 높이(j+0.5)를 지나는 교점
            r1,r2=row(y1),row(y2)
            if r1!=r2:
                lo,hi=min(r1,r2),max(r1,r2)
                for j in range(max(0,math.ceil(lo-0.5)),min(H-1,math.ceil(hi-0.5)-1)+1):
                    yc=j+0.5
                    if lo<=yc<hi:cross[j].append(col(x1)+(yc-r1)*(col(x2)-col(x1))/(r2-r1))
            touch(grid,col(x1),r1,col(x2),r2)
    for j,xs in enumerate(cross):
        xs.sort()
        for a,b in zip(xs[::2],xs[1::2]):
            i0,i1=max(0,math.ceil(a-0.5)),min(W-1,math.floor(b-0.5))
            if i0<=i1:grid[j][i0:i1+1]=b'\x01'*(i1-i0+1)
    return [to_int(r) for r in grid]

def touch(grid,x1,y1,x2,y2):
    """선분이 지나는 칸을 모두 칠한다 (격자 순회)"""
    i,j=int(math.floor(x1)),int(math.floor(y1))
    ie,je=int(math.floor(x2)),int(math.floor(y2))
    dx,dy=x2-x1,y2-y1
    si=1 if dx>0 else -1;sj=1 if dy>0 else -1
    tx=((i+(si>0))-x1)/dx if dx else math.inf
    ty=((j+(sj>0))-y1)/dy if dy else math.inf
    ddx=abs(1/dx) if dx else math.inf
    ddy=abs(1/dy) if dy else math.inf
    for _ in range(abs(ie-i)+abs(je-j)+1):
        if 0<=i<W and 0<=j<H:grid[j][i]=1
        if tx<ty:i+=si;tx+=ddx
        else:j+=sj;ty+=ddy
    if 0<=ie<W and 0<=je<H:grid[je][ie]=1

def dilate(rows):
    """원판(BUFFER_KM)으로 넓힌다. 칸 가운데 사이 거리로 보고 위도마다 경도 폭을 다시 구한다"""
    kmy=STEP*110.574
    ky=int(BUFFER_KM//kmy)
    cache={}
    def spread(j,w):
        if (j,w) not in cache:
            r=rows[j];out=r
            for k in range(1,w+1):out|=(r<<k)|(r>>k)
            cache[j,w]=out&FULL
        return cache[j,w]
    res=[]
    for j in range(H):
        kmx=STEP*111.320*math.cos(math.radians(LAT0+(j+0.5)*STEP))
        acc=0
        for dy in range(-ky,ky+1):
            jj=j+dy
            if not 0<=jj<H or not rows[jj]:continue
            rest=BUFFER_KM**2-(dy*kmy)**2
            acc|=spread(jj,int(math.sqrt(rest)//kmx))
        res.append(acc)
    return res

def area_zone():
    """AREAS 상자(여유 포함)에 걸친 칸"""
    z=[0]*H
    for _,a,b,c,d in AREAS:
        i0=math.floor(round(col(a-AREA_MARGIN),6));i1=math.ceil(round(col(c+AREA_MARGIN),6))-1
        j0=math.floor(round(row(b-AREA_MARGIN),6));j1=math.ceil(round(row(d+AREA_MARGIN),6))-1
        bits=((1<<(i1-i0+1))-1)<<i0
        for j in range(max(0,j0),min(H-1,j1)+1):z[j]|=bits
    return z

def fill_run(seed,free):
    """free 안에서 seed를 좌우로 끝까지 번지게 한다 (Kogge-Stone)"""
    g,p=seed&free,free
    k=1
    while k<W:g|=p&(g<<k);p&=p<<k;k*=2
    g&=FULL;p=free;k=1
    while k<W:g|=p&(g>>k);p&=p>>k;k*=2
    return g

def flood(free,seeds):
    """seeds에서 free를 따라 닿는 칸 (네 방향)"""
    reach=[fill_run(s,f) for s,f in zip(seeds,free)]
    changed=True
    while changed:
        changed=False
        for order in (range(1,H),range(H-2,-1,-1)):
            for j in order:
                nb=reach[j-1] if order.step==1 else reach[j+1]
                if not nb&free[j]&~reach[j]:continue
                reach[j]=fill_run(reach[j]|(nb&free[j]),free[j]);changed=True
    return reach

def settle(jp,land,zone):
    """바깥과 이어지지 않은 안쪽 바다를 구멍에 넣고, 대각선으로만 닿는 칸을 푼다. 둘 다 없을 때까지 되풀이한다"""
    border=[FULL if j in (0,H-1) else 1|(1<<(W-1)) for j in range(H)]
    while True:
        free=[~r&FULL for r in jp]
        seeds=[(b|(z&~l))&f for b,z,l,f in zip(border,zone,land,free)]
        reach=flood(free,seeds)
        jp=[~r&FULL for r in reach]
        fixed=0
        for j in range(H-1):
            a,b=jp[j],jp[j+1]
            s1=a&(b>>1)&~(a>>1)&~b   # (i,j)와 (i+1,j+1)만 일본
            s2=(a>>1)&b&~a&~(b>>1)   # (i+1,j)와 (i,j+1)만 일본
            for s,empty,full in ((s1,((j,1),(j+1,0)),((j,0),(j+1,1))),(s2,((j,0),(j+1,1)),((j,1),(j+1,0)))):
                while s:
                    i=(s&-s).bit_length()-1;s&=s-1
                    # 빈 칸 하나를 일본으로 채운다. 둘 다 AREAS 칸이면 대신 육지가 아닌 일본 칸을 비운다
                    for (jj,di) in empty:
                        if not zone[jj]>>(i+di)&1:jp[jj]|=1<<(i+di);break
                    else:
                        for (jj,di) in full:
                            if not land[jj]>>(i+di)&1:jp[jj]&=~(1<<(i+di));break
                        else:jp[empty[0][0]]|=1<<(i+empty[0][1])
                    fixed+=1
        if not fixed:return jp

def trace(jp,land,zone):
    """일본 칸의 경계를 고리로 딴다. 일본이 왼쪽(반시계)이다. 꼭짓점은 (i,j) 격자점, 고정 여부를 같이 돌려준다"""
    nxt={};lock=set()
    def edge(a,b,fixed):
        if a in nxt:raise SystemExit(f'꼭짓점 {a}에서 경계가 갈라짐')
        nxt[a]=b
        if fixed:lock.add(a);lock.add(b)
    def bits(v):
        s=bin(v)[2:][::-1];return [i for i,c in enumerate(s) if c=='1']
    for j in range(H+1):
        up=jp[j] if j<H else 0;dn=jp[j-1] if j>0 else 0
        # 가로선 y=j. 위가 일본·아래가 바깥이면 →, 반대면 ←
        for i in bits(up&~dn):edge((i,j),(i+1,j),(zone[j-1]>>i&1 if j>0 else 0) or land[j]>>i&1)
        for i in bits(dn&~up):edge((i+1,j),(i,j),(zone[j]>>i&1 if j<H else 0) or land[j-1]>>i&1)
    for j in range(H):
        r=jp[j]
        # 세로선 x=i. 칸 i가 일본이고 칸 i-1이 바깥이면 ↓, 칸 i-1이 일본이고 칸 i가 바깥이면 ↑
        for i in bits(r&~(r<<1)):edge((i,j+1),(i,j),zone[j]>>(i-1)&1 or land[j]>>i&1)
        for i in bits((r<<1)&~r&((1<<(W+1))-1)):edge((i,j),(i,j+1),zone[j]>>i&1 or land[j]>>(i-1)&1)
    rings=[];seen=set()
    for start in sorted(nxt,key=lambda p:(p[1],p[0])):
        if start in seen:continue
        ring=[start];seen.add(start);p=nxt[start]
        while p!=start:ring.append(p);seen.add(p);p=nxt[p]
        rings.append(ring)
    return rings,lock

def corners(ring,lock):
    """방향이 꺾이는 꼭짓점만 남긴다"""
    n=len(ring);out=[]
    for k in range(n):
        a,b,c=ring[k-1],ring[k],ring[(k+1)%n]
        if (b[0]-a[0])*(c[1]-b[1])-(b[1]-a[1])*(c[0]-b[0]):out.append(b)
    return out

def dp(pts,tol):
    """Douglas-Peucker. 양 끝을 남긴다"""
    keep=[False]*len(pts);keep[0]=keep[-1]=True
    stack=[(0,len(pts)-1)]
    while stack:
        a,b=stack.pop()
        if b-a<2:continue
        (x1,y1),(x2,y2)=pts[a],pts[b]
        dx,dy=x2-x1,y2-y1;L=math.hypot(dx,dy)
        best,bi=-1,-1
        for k in range(a+1,b):
            x,y=pts[k]
            d=abs(dy*(x-x1)-dx*(y-y1))/L if L else math.hypot(x-x1,y-y1)
            if d>best:best,bi=d,k
        if best>tol:keep[bi]=True;stack.append((a,bi));stack.append((bi,b))
    return [p for p,k in zip(pts,keep) if k]

def simplify(ring,lock):
    pts=corners(ring,lock)
    fixed=[k for k,p in enumerate(pts) if p in lock]
    if not fixed:
        # 고정점이 없으면 첫 점과 가장 먼 점에서 나눈다
        far=max(range(len(pts)),key=lambda k:(pts[k][0]-pts[0][0])**2+(pts[k][1]-pts[0][1])**2)
        fixed=[0,far]
    out=[]
    for a,b in zip(fixed,fixed[1:]+[fixed[0]+len(pts)]):
        chain=[pts[k%len(pts)] for k in range(a,b+1)]
        out.extend(dp(chain,TOL)[:-1])
    # 아주 작은 고리는 줄이다 뒤집히거나 선이 될 수 있다. 그때는 꺾인 점을 그대로 둔다
    return out if len(out)>=4 and area(out)>0 else pts

def area(ring):
    return sum(a[0]*b[1]-b[0]*a[1] for a,b in zip(ring,ring[1:]+ring[:1]))/2

def crossings(rings):
    """줄인 고리의 선분끼리 엇갈리는지 본다 (같은 고리 이웃 선분은 뺀다)"""
    segs=[];bucket={}
    for r,ring in enumerate(rings):
        n=len(ring)
        for k in range(n):
            a,b=ring[k],ring[(k+1)%n];sid=len(segs);segs.append((a,b,r,k,n))
            for bx in range(min(a[0],b[0])//10,max(a[0],b[0])//10+1):
                for by in range(min(a[1],b[1])//10,max(a[1],b[1])//10+1):bucket.setdefault((bx,by),[]).append(sid)
    def orient(p,q,s):return (q[0]-p[0])*(s[1]-p[1])-(q[1]-p[1])*(s[0]-p[0])
    def on(p,q,s):return min(p[0],q[0])<=s[0]<=max(p[0],q[0]) and min(p[1],q[1])<=s[1]<=max(p[1],q[1])
    bad=0;done=set()
    for ids in bucket.values():
        for x in range(len(ids)):
            for y in range(x+1,len(ids)):
                s,t=segs[ids[x]],segs[ids[y]]
                if (ids[x],ids[y]) in done:continue
                done.add((ids[x],ids[y]))
                if s[2]==t[2] and ((s[3]-t[3])%s[4] in (1,s[4]-1)):continue
                p1,p2,q1,q2=s[0],s[1],t[0],t[1]
                d1,d2,d3,d4=orient(q1,q2,p1),orient(q1,q2,p2),orient(p1,p2,q1),orient(p1,p2,q2)
                if ((d1>0)!=(d2>0) and d1 and d2 and (d3>0)!=(d4>0) and d3 and d4) or \
                   (d1==0 and on(q1,q2,p1)) or (d2==0 and on(q1,q2,p2)) or (d3==0 and on(p1,p2,q1)) or (d4==0 and on(p1,p2,q2)):bad+=1
    return bad

def inside(rings,x,y):
    """경위도 점이 일본 고리 안(가림막 구멍)인가. 고리는 정수 격자 좌표"""
    px,py=col(x),row(y);hit=False
    for ring in rings:
        n=len(ring)
        for k in range(n):
            (x1,y1),(x2,y2)=ring[k-1],ring[k]
            if (y1>py)!=(y2>py) and px<x1+(py-y1)*(x2-x1)/(y2-y1):hit=not hit
    return hit

def lonlat(p):return [round(LON0+p[0]*STEP,2),round(LAT0+p[1]*STEP,2)]

def main():
    land=rasterize(rings_of(os.path.join(BASE,'land.geojson')))
    # 넓힌 폭(8칸)과 여유가 격자 안에 들어야 한다. 육지가 끝에 닿으면 격자를 넓힌다
    edge=((1<<10)-1)|(((1<<10)-1)<<(W-10))
    if any(land[:10]) or any(land[-10:]) or any(r&edge for r in land):raise SystemExit('육지가 격자 끝에 닿습니다. LON0·LAT0·W·H를 넓히세요')
    zone=area_zone()
    jp=[d&~(z&~l)&FULL for d,z,l in zip(dilate(land),zone,land)]
    jp=settle(jp,land,zone)
    rings,lock=trace(jp,land,zone)
    raw=sum(len(r) for r in rings)
    small=[simplify(r,lock) for r in rings]
    bad=crossings(small)
    if bad:raise SystemExit(f'줄인 고리가 엇갈립니다 ({bad}곳). TOL을 낮추세요')
    miss=[n for n,x,y in JAPAN_POINTS if not inside(small,x,y)]
    leak=[n for n,x,y in FOREIGN_POINTS if inside(small,x,y)]+[f'{n} ({x},{y})' for n,x,y in area_points() if inside(small,x,y)]
    if miss or leak:raise SystemExit(f'가림막 점검 실패: 일본인데 덮임 {miss}, 덮어야 하는데 구멍 {leak}')
    world=[[-180,-85],[180,-85],[180,85],[-180,85],[-180,-85]]
    # RFC 7946: 바깥 고리는 반시계, 구멍은 시계 방향이다. 일본 고리(반시계)를 뒤집어 구멍으로 넣는다
    holes=[[lonlat(p) for p in reversed(r+[r[0]])] for r in small]
    ft={'type':'Feature','properties':{'land_sha256':land_sha()},'geometry':{'type':'Polygon','coordinates':[world]+holes}}
    text='{"type":"FeatureCollection","features":[\n'+json.dumps(ft,separators=(',',':'))+'\n]}\n'
    open(OUT,'w',encoding='utf-8').write(text)
    cells=sum(bin(r).count('1') for r in jp);lcells=sum(bin(r).count('1') for r in land)
    print(f'outside.geojson: 구멍 {len(small)}개, 꼭짓점 {raw}→{sum(len(r) for r in small)}, 육지 칸 {lcells}, 구멍 칸 {cells}, {len(text)//1024}KB')

if __name__=='__main__':main()
