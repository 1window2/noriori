# -*- coding: utf-8 -*-
# 현행 구간의 N02 선형을 국토지리원 최적화 벡터 타일의 철도 중심선(RailCL)으로 바꿔 그리는 대응기. gen_geometry가 쓴다.
# N02는 1/25000 축척 자료라 큰 역과 곡선에서 실제 선로와 수십 m 어긋난다. RailCL은 같은 축척 이상의 지리원 선로 중심선이다.
# 규칙: N02 칸에서 60 m 띠 안의 RailCL만으로 그래프를 만들고, N02 두 끝을 RailCL에 투영해 최단 경로를 찾는다. 평행 선로는 N02까지의 평균 거리로 가른다.
# 경로가 N02와 60 m(하우스도르프) 안, RailCL 덮음 90 % 이상, 영업 km 엄격 맞음(fit 0)일 때만 받는다. 하나라도 어긋나면 그 칸 전체를 N02로 둔다(한 칸 안에서 섞지 않음)
import os,json,math,heapq,collections
URL='https://cyberjapandata.gsi.go.jp/xyz/optimal_bvmap-v1/{z}/{x}/{y}.pbf'
Z=16
BAND=.06        # N02에서 RailCL까지 띠 (km)
HAUS=.06        # 하우스도르프 한도 (km)
COVER=.9        # 경로 가운데 RailCL 선분의 비율 하한
GAP=.4          # 끊긴 RailCL 끝을 잇는 최대 길이 (km, 역 구간 駅部分 앞뒤)
GAP_DEG=20      # 이을 때 두 끝 방향 차이 한도 (도)
TOUCH=.003      # 끊긴 끝이 다른 선 위에 닿았다고 볼 거리 (km)
# 쓰지 않는 RailCL: 측선·특수 철도·삭도·종류 없음, 측선·숨김 표시
NO_RT={'側線','特殊鉄道','索道',None,''}
NO_SD={'側線','非表示'}
def kxy(lat):return 111.32*math.cos(math.radians(lat)),110.57
def tile_of(lon,lat):
    n=2**Z;x=int((lon+180)/360*n)
    y=int((1-math.asinh(math.tan(math.radians(lat)))/math.pi)/2*n)
    return x,y
class RailCL:
    def __init__(self,base):
        self.ok=False
        gj=os.path.join(base,'railcl.geojsonl');man=os.path.join(base,'manifest.jsonl')
        if not os.path.exists(gj) or not os.path.exists(man):return
        self.tiles={(r['x'],r['y']) for r in map(json.loads,open(man,encoding='utf-8')) if r.get('status')==200 and r.get('z')==Z}
        self.lines=[]
        with open(gj,encoding='utf-8') as f:
            self.head=json.loads(f.readline())['head']
            for l in f:
                x=json.loads(l);p=x['p']
                if p.get('vt_code')!=8201 or p.get('vt_rtcode') in NO_RT or p.get('vt_sngldbl') in NO_SD:continue
                self.lines.append((p['vt_rtcode'],p.get('vt_sngldbl'),[tuple(c) for c in x['c']]))
        # 선분 격자 (0.005도 칸)
        self.G=collections.defaultdict(list);S=200
        for i,(_,_,c) in enumerate(self.lines):
            for j,(a,b) in enumerate(zip(c,c[1:])):
                for gx in range(int(min(a[0],b[0])*S),int(max(a[0],b[0])*S)+1):
                    for gy in range(int(min(a[1],b[1])*S),int(max(a[1],b[1])*S)+1):self.G[(gx,gy)].append((i,j))
        self.S=S;self.ok=True
    def covered(self,path):
        """N02 경로와 그 둘레 띠가 받은 타일 안에 다 드는가. 50 m마다 띠 네 귀퉁이의 타일을 본다"""
        kx,ky=kxy(path[0][1]);dx,dy=BAND/kx,BAND/ky
        for p in densify(path,.05):
            for ox in (-dx,0,dx):
                for oy in (-dy,0,dy):
                    if tile_of(p[0]+ox,p[1]+oy) not in self.tiles:return False
        return True
def seglen(a,b):
    kx,ky=kxy((a[1]+b[1])/2)
    return math.hypot((a[0]-b[0])*kx,(a[1]-b[1])*ky)
def pathlen(c):return sum(seglen(a,b) for a,b in zip(c,c[1:]))
def densify(c,step):
    out=[c[0]]
    for a,b in zip(c,c[1:]):
        n=max(1,int(seglen(a,b)/step))
        for i in range(1,n+1):out.append((a[0]+(b[0]-a[0])*i/n,a[1]+(b[1]-a[1])*i/n))
    return out
class Near:
    """폴리라인까지 거리(km). 0.002도 칸 격자로 가까운 선분만 본다"""
    def __init__(self,c):
        self.c=c;self.kx,self.ky=kxy(c[0][1]);self.G=collections.defaultdict(list);S=self.S=500
        for j,(a,b) in enumerate(zip(c,c[1:])):
            for gx in range(int(min(a[0],b[0])*S)-1,int(max(a[0],b[0])*S)+2):
                for gy in range(int(min(a[1],b[1])*S)-1,int(max(a[1],b[1])*S)+2):self.G[(gx,gy)].append(j)
    def dist(self,p,far=1.0):
        js=self.G.get((int(p[0]*self.S),int(p[1]*self.S)))
        if not js:return far
        best=far;c=self.c
        for j in js:
            a,b=c[j],c[j+1]
            ax,ay=(a[0]-p[0])*self.kx,(a[1]-p[1])*self.ky;ex,ey=(b[0]-a[0])*self.kx,(b[1]-a[1])*self.ky
            L=ex*ex+ey*ey;t=0 if L==0 else max(0,min(1,-(ax*ex+ay*ey)/L))
            d=math.hypot(ax+t*ex,ay+t*ey)
            if d<best:best=d
        return best
def project(p,a,b):
    kx,ky=kxy(p[1])
    ax,ay=(a[0]-p[0])*kx,(a[1]-p[1])*ky;ex,ey=(b[0]-a[0])*kx,(b[1]-a[1])*ky
    L=ex*ex+ey*ey;t=0 if L==0 else max(0,min(1,-(ax*ex+ay*ey)/L))
    return math.hypot(ax+t*ex,ay+t*ey),t
def R7(p):return (round(p[0],7),round(p[1],7))
def match(R,n02,codes,k,shin):
    """N02 경로 n02([(lon,lat)])를 RailCL로. 받으면 (경로, 정보), 아니면 (None, 까닭)"""
    if not R.ok or len(n02)<2:return None,'nodata'
    if not R.covered(n02):return None,'tiles'
    nr=Near(n02);L0=pathlen(n02)
    kx,ky=kxy(n02[0][1]);S=R.S
    xs=[p[0] for p in n02];ys=[p[1] for p in n02];mx,my=BAND/kx,BAND/ky
    cand=set()
    for gx in range(int((min(xs)-mx)*S),int((max(xs)+mx)*S)+1):
        for gy in range(int((min(ys)-my)*S),int((max(ys)+my)*S)+1):cand.update(R.G.get((gx,gy),()))
    # 띠 안의 선분: 20 m마다 잰 점이 모두 띠 안. 무게는 길이 × (1 + 평균 거리/30 m)라 평행 선로 가운데 N02에 가까운 쪽을 탄다
    g=collections.defaultdict(list);segs=[];dirs={}
    for i,j in sorted(cand):
        rt,sd,c=R.lines[i]
        if rt not in codes:continue
        # 긴 선분은 20 m 조각으로 나눠 띠 안의 조각만 둔다. 칸 끝 너머로 이어지는 선분이 통째로 빠지지 않게 한다
        pts=[R7(q) for q in densify([c[j],c[j+1]],.02)]
        ds=[nr.dist(q) for q in pts]
        for a,b,da,db in zip(pts,pts[1:],ds,ds[1:]):
            if a==b or max(da,db)>BAND:continue
            w=seglen(a,b);m=(da+db)/2
            g[a].append((b,w*(1+m/.03),w,0));g[b].append((a,w*(1+m/.03),w,0));segs.append((a,b))
    if not g:return None,'empty'
    # 끊긴 끝 잇기. 끝이 다른 선 위에 닿아 있으면(꼭짓점 없는 분기) 그 선분에 끼워 잇고, 역 구간처럼 앞으로 곧게 이어지는 다른 끊긴 끝은 400 m까지 잇는다
    deg={u:len({v for v,*_ in nb}) for u,nb in g.items()}
    ends=[u for u in g if deg[u]==1]
    def fdir(u):
        v=g[u][0][0];return ((u[0]-v[0])*kx,(u[1]-v[1])*ky)
    def ang(v1,v2):
        n=math.hypot(*v1)*math.hypot(*v2)
        return 180 if n==0 else math.degrees(math.acos(max(-1,min(1,(v1[0]*v2[0]+v1[1]*v2[1])/n))))
    add=[];ins=[]
    for u in ends:
        best=None
        for a,b in segs:
            if u in (a,b):continue
            d,t=project(u,a,b)
            if d<=TOUCH and (best is None or d<best[0]):best=(d,a,b,t)
        if best:ins.append((u,best[1],best[2],best[3]));continue
        fu=fdir(u)
        for v in ends:
            if v==u:continue
            d=seglen(u,v)
            if d>GAP or d<1e-6:continue
            uv=((v[0]-u[0])*kx,(v[1]-u[1])*ky)
            # 앞으로 곧게: u의 진행 방향과 u→v, v 쪽의 진행 반대 방향이 모두 20도 안
            fv=fdir(v)
            if ang(fu,uv)>GAP_DEG or ang((-fv[0],-fv[1]),uv)>GAP_DEG:continue
            if max(nr.dist(p) for p in densify([u,v],.02))>BAND:continue
            add.append((u,v,d))
    for u,a,b,t in ins:
        # 선분 끝에 닿으면(지리원 원자료가 30초 격자 경계에서 선을 끊음) 그 끝과 바로 잇는다
        q=a if t<=0 else (b if t>=1 else R7((a[0]+(b[0]-a[0])*t,a[1]+(b[1]-a[1])*t)))
        for x in ((u,) if q in (a,b) else (a,b,u)):
            w=seglen(q,x)
            if w>0:g[q].append((x,w,w,0));g[x].append((q,w,w,0))
    seen=set()
    for u,v,d in add:
        if (v,u) in seen:continue
        seen.add((u,v));g[u].append((v,d*4,d,1));g[v].append((u,d*4,d,1))
    # 두 끝을 RailCL에 투영한다. 띠 안의 선분 위 가장 가까운 점 몇 개를 출발·도착 후보로 넣는다
    def attach(p):
        hits=[]
        for a,b in segs:
            d,t=project(p,a,b)
            if d<=BAND:hits.append((d,a,b,t))
        hits.sort();out={}
        for d,a,b,t in hits[:6]:
            q=R7((a[0]+(b[0]-a[0])*t,a[1]+(b[1]-a[1])*t))
            if q not in g or q not in out:
                for x in (a,b):
                    w=seglen(q,x)
                    if w>0:g[q].append((x,w,w,0));g[x].append((q,w,w,0))
                out[q]=d
        return out
    A=attach(n02[0]);B=attach(n02[-1])
    if not A or not B:return None,'ends'
    WE=3.0
    pq=[(WE*d,v) for v,d in sorted(A.items())];heapq.heapify(pq)
    dist={v:c for c,v in pq};prev={};best=None;bc=1e18
    while pq:
        c,v=heapq.heappop(pq)
        if c>=bc:break
        if c>dist.get(v,1e18):continue
        if v in B and c+WE*B[v]<bc:bc=c+WE*B[v];best=v
        for m,w,ln,kind in g.get(v,()):
            nc=c+w
            if nc<dist.get(m,1e18):dist[m]=nc;prev[m]=(v,ln,kind);heapq.heappush(pq,(nc,m))
    if best is None:return None,'nopath'
    p=[best];gap=0.0;v=best
    while v in prev:
        u,ln,kind=prev[v]
        if kind:gap+=ln
        p.append(u);v=u
    p=p[::-1]
    L=pathlen(p)
    if L<=0:return None,'zero'
    cover=1-gap/L
    # 하우스도르프: 두 방향 모두 10 m마다
    np_=Near(p)
    h1=max(np_.dist(q,9) for q in densify(n02,.01));h2=max(nr.dist(q,9) for q in densify(p,.01))
    H=max(h1,h2)
    info=dict(L=L,L0=L0,cover=cover,haus=H,gap=gap)
    if H>HAUS:return None,'haus'
    if cover<COVER:return None,'cover'
    ref=k or L0
    if not (max(.8*ref-.2,.4*ref)<=L<=1.2*ref+.2):return None,'fit'
    if shin and L>1.4*seglen(n02[0],n02[-1])+1.0:return None,'shin'
    return p,info
