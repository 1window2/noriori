# -*- coding: utf-8 -*-
# 현행 구간의 안내 선형(N02·N02 옛 판·OSM·보정 행)을 국토지리원 최적화 벡터 타일의 철도 중심선(RailCL)으로 바꿔 그리는 대응기. gen_geometry가 쓴다.
# N02는 1/25000 축척 자료라 큰 역과 곡선에서 실제 선로와 수십 m 어긋난다. RailCL은 같은 축척 이상의 지리원 선로 중심선이다.
# 안내 선형은 RailCL을 고르는 데만 쓰고, 받은 경로의 좌표는 모두 RailCL 것이다(OSM 안내 선형이어도 결과에 OSM 좌표가 들어가지 않는다).
# 규칙: 안내 선형에서 띠(band) 안의 RailCL만으로 그래프를 만들고, 안내 선형 두 끝을 RailCL에 투영해 최단 경로를 찾는다. 평행 선로는 안내 선형까지의 평균 거리로 가른다.
# 경로가 안내 선형과 하우스도르프 한도 안, RailCL 덮음 90 % 이상, 영업 km 맞음일 때만 받는다. 하나라도 어긋나면 그 칸 전체를 안내 선형으로 둔다(한 칸 안에서 섞지 않음).
# 1·2·3차 패스(띠·허용 종류·가중치)는 gen_geometry가 고른다. 이 파일은 한 번의 대응만 한다
import os,json,math,heapq,collections
URL='https://cyberjapandata.gsi.go.jp/xyz/optimal_bvmap-v1/{z}/{x}/{y}.pbf'
Z=16
BAND=.06        # 안내 선형에서 RailCL까지 띠 (km, 1·2차)
HAUS=.06        # 하우스도르프 한도 (km, 1·2차)
COVER=.9        # 경로 가운데 RailCL 선분의 비율 하한
GAP=.4          # 끊긴 RailCL 끝을 잇는 최대 길이 (km)
GAP_DEG=20      # 이을 때 두 끝 방향 차이 한도 (도)
STN_LAT=.03     # 역 구간(駅部分) 조각 끝은 옆으로 30 m 안이면 잇는다 (km)
STN_DEG=30      # 그때 방향 차이 한도 (도)
TOUCH=.003      # 끊긴 끝이 다른 선 위에 닿았다고 볼 거리 (km). 같은 층(vt_lvorder)끼리만 끼운다.
TOUCH_DEG=30    # 층이 다르면 끝 방향과 닿은 선분이 이 각 안(이어지거나 비스듬히 갈라짐)일 때만 끼운다. 크게 엇갈리면 입체 교차다
TERM=.15        # 종착역 끝에서 측선·숨김 표시 조각을 쓰는 거리 (km)
# 쓰지 않는 RailCL: 삭도·종류 없음. 측선(vt_rtcode 側線)과 측선·숨김 표시(vt_sngldbl 側線·非表示)는 종착역 끝 둘레에서만 쓴다
NO_RT={'索道',None,''}
AUX_RT={'側線'}
AUX_SD={'側線','非表示'}
# 2차 패스에서 다른 소속으로 더 허용하는 종류 (측선·삭도 제외)
ALL_RT={'JR','JR以外','地下鉄','路面','特殊鉄道'}
def kxy(lat):return 111.32*math.cos(math.radians(lat)),110.57
# z16 타일 범위: 선분에서 buf m(지역 웹 메르카토르 미터, 정확한 유클리드 거리) 안에 드는 타일. 타일 목록(tools/gsi_railcl.py tiles)과 범위 판정이 함께 쓴다
RE=6378137.0
def _mx(lon):return (lon+180)/360*2**Z
def _my(lat):
    s=math.sin(math.radians(lat));return (.5-math.log((1+s)/(1-s))/(4*math.pi))*2**Z
def _ptseg(px,py,ax,ay,bx,by):
    dx,dy=bx-ax,by-ay;L=dx*dx+dy*dy
    t=0 if L==0 else max(0,min(1,((px-ax)*dx+(py-ay)*dy)/L))
    return math.hypot(px-ax-t*dx,py-ay-t*dy)
def _cross(a,b,c,d):
    def o(p,q,r):return (q[0]-p[0])*(r[1]-p[1])-(q[1]-p[1])*(r[0]-p[0])
    return o(a,b,c)*o(a,b,d)<=0 and o(c,d,a)*o(c,d,b)<=0
def tiles_for(coords,out,buf):
    """선 coords([(lon, lat)])에서 buf m 안에 드는 z16 타일 (x, y)를 out에 더한다"""
    for (lo1,la1),(lo2,la2) in zip(coords,coords[1:]):
        mpt=2*math.pi*RE*math.cos(math.radians((la1+la2)/2))/2**Z;b=buf/mpt
        ax,ay,bx,by=_mx(lo1),_my(la1),_mx(lo2),_my(la2)
        for tx in range(int(math.floor(min(ax,bx)-b)),int(math.floor(max(ax,bx)+b))+1):
            for ty in range(int(math.floor(min(ay,by)-b)),int(math.floor(max(ay,by)+b))+1):
                if (tx,ty) in out:continue
                if (tx<=ax<=tx+1 and ty<=ay<=ty+1) or (tx<=bx<=tx+1 and ty<=by<=ty+1):out.add((tx,ty));continue
                cs=[(tx,ty),(tx+1,ty),(tx+1,ty+1),(tx,ty+1)]
                if any(_cross((ax,ay),(bx,by),cs[i],cs[(i+1)%4]) for i in range(4)):out.add((tx,ty));continue
                d=min([_ptseg(cx,cy,ax,ay,bx,by) for cx,cy in cs]+[_ptseg(px,py,*cs[i],*cs[(i+1)%4]) for px,py in ((ax,ay),(bx,by)) for i in range(4)])
                if d<=b:out.add((tx,ty))
class Line:
    __slots__=('rt','sd','lv','aux','stn','c')
    def __init__(self,rt,sd,lv,c):
        self.rt=rt;self.sd=sd;self.lv=lv or 0;self.c=c
        self.aux=rt in AUX_RT or sd in AUX_SD;self.stn=sd=='駅部分'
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
                if p.get('vt_code')!=8201 or p.get('vt_rtcode') in NO_RT:continue
                self.lines.append(Line(p['vt_rtcode'],p.get('vt_sngldbl'),p.get('vt_lvorder'),[tuple(c) for c in x['c']]))
        # 선분 격자 (0.005도 칸)
        self.G=collections.defaultdict(list);S=200
        for i,ln in enumerate(self.lines):
            c=ln.c
            for j,(a,b) in enumerate(zip(c,c[1:])):
                for gx in range(int(min(a[0],b[0])*S),int(max(a[0],b[0])*S)+1):
                    for gy in range(int(min(a[1],b[1])*S),int(max(a[1],b[1])*S)+1):self.G[(gx,gy)].append((i,j))
        self.S=S;self.ok=True
    def covered(self,path,band=BAND):
        """경로에서 띠(band km) 안에 드는 z16 타일을 다 받았는가. 타일 목록을 만든 규칙(tiles_for, 선분에서 정확한 거리)과 같다.
        띠 네 귀퉁이(대각선 85 m)로 보면 목록 규칙(60 m)보다 넓어 받은 칸도 범위 밖으로 셌다(선형 3단계 전국 적용 2026-12-14)"""
        t=set();tiles_for(path,t,band*1000)
        return t<=self.tiles
    def near(self,path,band=BAND):
        """띠 안에 RailCL(측선 제외) 꼭짓점이 하나라도 있는가. 타일 범위 안 칸의 대응률을 셀 때 분모를 가른다"""
        nr=Near(path,band+.002);kx,ky=kxy(path[0][1]);S=self.S;mx,my=band/kx,band/ky
        xs=[p[0] for p in path];ys=[p[1] for p in path]
        for gx in range(int((min(xs)-mx)*S),int((max(xs)+mx)*S)+1):
            for gy in range(int((min(ys)-my)*S),int((max(ys)+my)*S)+1):
                for i,j in self.G.get((gx,gy),()):
                    ln=self.lines[i]
                    if ln.aux:continue
                    if nr.dist(ln.c[j])<band or nr.dist(ln.c[j+1])<band:return True
        return False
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
    """폴리라인까지 거리(km). 격자 칸(기본 0.002도)으로 가까운 선분만 본다. 칸은 띠보다 넓어야 한다"""
    def __init__(self,c,band=BAND):
        self.c=c;self.kx,self.ky=kxy(c[0][1]);self.G=collections.defaultdict(list)
        S=self.S=500 if band<=.15 else int(500*.15/band)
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
def fit_range(k,L0,D=None,relax=False):
    """영업 km 맞음 범위 (km). 하한은 선형 검사(check_geometry)와 같은 0.8K-0.2(0.4K 아래로는 내리지 않음), 상한은 1.2K+0.2.
    relax면 하한을 두 역 사이 직선거리 D의 1.05배까지 내린다: 영업 km가 실제 선로보다 긴 칸(km 쪽이 틀림)에서 바른 선로를 버리지 않게.
    relax는 안내 선형도 이미 하한 밑일 때만 gen_geometry가 켠다(선형 검사 결과를 나쁘게 하지 않는다)"""
    ref=k or L0
    lo=max(.8*ref-.2,.4*ref);hi=1.2*ref+.2
    if relax and D:lo=min(lo,1.05*D)
    return lo,hi
def match(R,guide,codes,k,shin,foreign=(),band=BAND,haus=HAUS,term=(False,False),fit=None,anchor=(None,None),atol=.008):
    """안내 선형 guide([(lon,lat)])를 RailCL로. 받으면 (경로, 정보), 아니면 (None, 까닭).
    codes: 그 노선 소속의 RailCL 종류(무게 1). foreign: 다른 소속으로 더 허용하는 종류(무게 3배, 2차 패스).
    band·haus: 찾는 띠와 하우스도르프 한도(3차 패스는 300 m). term: (앞 끝, 뒤 끝)이 종착역이면 그 끝 150 m 안의 측선·숨김 표시 조각도 쓴다.
    fit: 영업 km 맞음 범위 (하한, 상한). 없으면 fit_range(k, 안내 길이).
    anchor: (앞, 뒤) 고정점. 주면 그 끝은 고정점에서 atol(8 m) 안의 RailCL에만 붙는다(2·3차 패스가 1차로 받은 이웃 칸 끝을 옮기지 않게).
    고정점이 없는 끝은 띠가 넓어도(3차) 안내 선형 끝에서 60 m 안에만 붙는다"""
    if not R.ok or len(guide)<2:return None,'nodata'
    if not R.covered(guide):return None,'tiles'
    nr=Near(guide,band);L0=pathlen(guide)
    kx,ky=kxy(guide[0][1]);S=R.S
    xs=[p[0] for p in guide];ys=[p[1] for p in guide];mx,my=band/kx,band/ky
    cand=set()
    for gx in range(int((min(xs)-mx)*S),int((max(xs)+mx)*S)+1):
        for gy in range(int((min(ys)-my)*S),int((max(ys)+my)*S)+1):cand.update(R.G.get((gx,gy),()))
    ends=[guide[0] if term[0] else None,guide[-1] if term[1] else None]
    def at_term(q):return any(e and seglen(q,e)<=TERM for e in ends)
    # 띠 안의 선분: 20 m 조각으로 나눠 띠 안의 조각만 둔다. 무게는 길이 × (1 + 평균 거리/(띠의 절반))이라 평행 선로 가운데 안내 선형에 가까운 쪽을 탄다.
    # 다른 소속 종류(foreign)는 무게를 3배로 한다. 측선·숨김 표시 조각은 종착역 끝 150 m 안에서만 둔다
    half=band/2
    g=collections.defaultdict(list);segs=[];own={}
    for i,j in sorted(cand):
        ln=R.lines[i];c=ln.c
        if ln.aux:
            if not (term[0] or term[1]):continue
        elif ln.rt in codes:mul=1
        elif ln.rt in foreign:mul=3
        else:continue
        if ln.aux:mul=1
        pts=[R7(q) for q in densify([c[j],c[j+1]],.02)]
        ds=[nr.dist(q) for q in pts]
        for a,b,da,db in zip(pts,pts[1:],ds,ds[1:]):
            if a==b or max(da,db)>band:continue
            if ln.aux and not (at_term(a) and at_term(b)):continue
            w=seglen(a,b);m=(da+db)/2
            g[a].append((b,mul*w*(1+m/half),w,0));g[b].append((a,mul*w*(1+m/half),w,0));segs.append((a,b,i))
            own.setdefault(a,i);own.setdefault(b,i)
    if not g:return None,'empty'
    # 끊긴 끝 잇기. 끝이 같은 층의 다른 선 위에 닿아 있으면(꼭짓점 없는 분기) 그 선분에 끼워 잇는다.
    # 층이 다른 선(고가 아래를 지나는 선 등)에 닿은 끝은 끝 방향이 그 선분과 30도 안일 때만 끼운다: 단선이 복선으로 바뀌며 층 번호가 바뀌는 곳(豊島線)·
    # 역 구간으로 비스듬히 들어가는 곳(空港線)은 잇고, 크게 엇갈리는 입체 교차는 잇지 않는다.
    # 앞으로 곧게 이어지는 다른 끊긴 끝은 400 m까지 잇는다(두 끝 방향 20도 안). 역 구간(駅部分) 조각 끝은 옆으로 30 m, 방향 30도 안이면 잇는다(승강장 앞뒤에서 선이 비켜 끊김)
    deg={u:len({v for v,*_ in nb}) for u,nb in g.items()}
    dends=[u for u in g if deg[u]==1]
    def fdir(u):
        v=g[u][0][0];return ((u[0]-v[0])*kx,(u[1]-v[1])*ky)
    def ang(v1,v2):
        n=math.hypot(*v1)*math.hypot(*v2)
        return 180 if n==0 else math.degrees(math.acos(max(-1,min(1,(v1[0]*v2[0]+v1[1]*v2[1])/n))))
    add=[];ins=[]
    for u in dends:
        best=None;lu=R.lines[own[u]].lv;fu=fdir(u)
        for a,b,i in segs:
            if u in (a,b):continue
            d,t=project(u,a,b)
            if d>TOUCH or (best and d>=best[0]):continue
            if R.lines[i].lv!=lu:
                ab=((b[0]-a[0])*kx,(b[1]-a[1])*ky);x_=ang(fu,ab)
                if min(x_,180-x_)>TOUCH_DEG:continue
            best=(d,a,b,t)
        if best:ins.append((u,best[1],best[2],best[3]));continue
        fu=fdir(u);su=R.lines[own[u]].stn
        for v in dends:
            if v==u:continue
            d=seglen(u,v)
            if d>GAP or d<1e-6:continue
            uv=((v[0]-u[0])*kx,(v[1]-u[1])*ky)
            fv=fdir(v);bv=(-fv[0],-fv[1])
            ok=ang(fu,uv)<=GAP_DEG and ang(bv,uv)<=GAP_DEG
            if not ok and (su or R.lines[own[v]].stn):
                # 역 구간: 앞쪽(u 진행 방향으로 0보다 멀리)에 있고, u 진행 방향 직선에서 옆으로 30 m 안, 두 끝 방향 차이 30도 안
                nf=math.hypot(*fu)
                if nf>0:
                    fw=(uv[0]*fu[0]+uv[1]*fu[1])/nf;lat=abs(uv[0]*fu[1]-uv[1]*fu[0])/nf
                    ok=fw>0 and lat<=STN_LAT and ang(fu,bv)<=STN_DEG
            if not ok:continue
            if max(nr.dist(p) for p in densify([u,v],.02))>band:continue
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
    # 두 끝을 RailCL에 투영한다. 띠 안의 선분 위 가장 가까운 점 6개와, RailCL 선마다 가장 가까운 점 하나씩(가까운 선 6개까지)을 출발·도착 후보로 넣는다.
    # 가까운 점 6개만 두면 후보가 모두 나란한 다른 선(이어지지 않는 옆 노선)에 몰려 경로가 없었다(阿仁合線 鷹巣, 선형 3단계 전국 적용)
    def attach(p,r):
        hits=[];near_={}
        for a,b,i in segs:
            d,t=project(p,a,b)
            if d<=r:
                hits.append((d,a,b,t))
                if i not in near_ or d<near_[i][0]:near_[i]=(d,a,b,t)
        hits.sort();out={}
        for d,a,b,t in sorted(set(hits[:6])|set(sorted(near_.values())[:6])):
            q=R7((a[0]+(b[0]-a[0])*t,a[1]+(b[1]-a[1])*t))
            if q not in g or q not in out:
                for x in (a,b):
                    w=seglen(q,x)
                    if w>0:g[q].append((x,w,w,0));g[x].append((q,w,w,0))
                out[q]=d
        return out
    A=attach(anchor[0],atol) if anchor[0] else attach(guide[0],min(band,BAND))
    B=attach(anchor[1],atol) if anchor[1] else attach(guide[-1],min(band,BAND))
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
    np_=Near(p,band)
    h1=max(np_.dist(q,9) for q in densify(guide,.01));h2=max(nr.dist(q,9) for q in densify(p,.01))
    H=max(h1,h2)
    info=dict(L=L,L0=L0,cover=cover,haus=H,gap=gap)
    if H>haus:return None,'haus'
    if cover<COVER:return None,'cover'
    lo,hi=fit or fit_range(k,L0)
    if not (lo<=L<=hi):return None,'fit'
    if shin and L>1.4*seglen(guide[0],guide[-1])+1.0:return None,'shin'
    # 찾은 경로가 받은 타일 밖으로 나가면(3차 패스의 넓은 띠) 끊긴 타일 너머를 모르는 것이라 받지 않는다
    if band>BAND and not R.covered(p,0):return None,'tiles_path'
    return p,info
