# -*- coding: utf-8 -*-
# 동결된 선형(data/source/geometry)에서 규칙을 어긴 칸만 찾아 다시 맞춘다. 칸 번호를 받지 않고 규칙이 스스로 고른다.
#   theft  선로 독점: 다른 노선이 이미 쓰는 선로를 골랐는데 공식 선형(N02)에서는 두 노선이 다른 선로인 칸을, 비어 있는 제 선로로 옮긴다
#   apart  겹침 벌리기: 지리원 선로가 한 줄뿐이라 theft가 못 옮긴 겹침을, 공식 선형에서 두 노선이 떨어진 만큼 한쪽을 비껴 그린다
#   branch 가지 고르기: 선이 두 끝 역의 공식 역 구간(N02 Station)이 있는 가지를 벗어난 칸을 그 가지로 옮긴다
#   spur   되돌아감: 같은 노선의 이웃 두 칸이 역까지 갔다 되돌아오면 갈라지는 자리에서 자른다(실제 스위치백·折返은 빼고).
#          자르면 그때 선로로 이어지던(track_link) 다른 노선과 떨어지는 역은 한 칸을 역까지 남기고, 지나가는 칸만 본선의 분기점에서 시작하게 한다
#   reach  접속 토막: 옛 노선의 끝 칸이 역 점에서 잘려 그때 이어지던 노선에 15 m 넘게 못 미치면, 그 칸의 원자료(N05) 선로가 상대 노선에 닿는 데까지 되살린다
#   hook   끝 갈고리: 선 끝이 역까지 간 뒤 120° 넘게 되돌아 시작하면 끝을 나머지 선 위로 옮긴다
#   leg    짧은 L자 끝: 원본 선 끝 2.5~25 m 토막이 45° 넘게 꺾여 있으면 토막을 버리고 같은 끝점까지 테이퍼로 휜다
#   retake 되꺾임·불룩함: 칸 안이든 이음매든 100° 넘게 되꺾이거나 곧은 선이 옆으로 나갔다 되돌아오면 그 토막을 그 노선의 원자료(N05) 선로로 다시 잇는다
#   step   원천 이음: 다른 원천을 이은 자리의 90° 단을 어긋남의 2.5배(100 m 이상) 테이퍼로 바꾼다
#   close  끝 이음: 같은 노선에서 같은 역에 닿는 칸 끝들이 벌어졌으면 한 점으로 모은다
#   split  칸 경계: 이웃 두 칸의 경계를 역 점의 투영 자리로 옮긴다(공식 거리에 가까워질 때, 또는 그 노선에 역 점 가까운 칸이 없을 때)
#   sites  공식 승강장 구간 표(data/overrides/n02_station.json)를 원자료에서 다시 뽑는다
#   shared 공용 선로 표(data/overrides/shared_track.json)를 지금 선형과 견준다. 이미 있는 행만 다시 재고 새 겹침은 후보로만 적는다
#   bridge 옛날 접속: 두 노선의 N05 선로가 맞닿는데 사이를 메우는 셋째 칸이 없던 날에만 비는 접속을, 그 칸의 선을 따라간 연결 가지로 잇는다(track_branch.json)
#   links  연결 가지 표(data/overrides/track_branch.json)를 지리원 선로 중심선에서 다시 만든다
# 쓰는 법: python3 -I tools/refit_geometry.py <규칙…> [--apply]. --apply가 없으면 무엇이 바뀌는지만 적는다.
# theft·branch는 원자료(data/imports의 N02-24·RailCL)가 있어야 돈다. 결과가 지켜지는지는 원자료 없이 도는 check_geometry가 늘 본다
import os,sys,json,math,re,zipfile,heapq,itertools,sqlite3,collections
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from lib import *
import gsi_match
from map_points import MapPoints
from line_gaps import Links,Seats,LINK_SPLIT,END
from line_audit import KY,kx_,plane,cum,at,deg,seg,off,end_leg,overlap,side_steps,Grid,samples,simplify,dense,shift_end,split_dir,spur_of,leave,through_start,shared_pairs,strung,runs,kinks_of,turn_backs,bulges,BULGE_LEN,chains as chains_,SPUR_NOW,SPUR_OLD
SRC=os.path.join(ROOT,'data/source/geometry');TODAY='2026-12-31'
OVER_TOL,OVER_DEG,OVER_MIN=2.5,10,60     # 겹침: 2.5 m·10° 안, 60 m 이상
SHARE_TOL=6.0                            # 공식 선형에서 이만큼 안이면 진짜 공용 선로
def con(f):return sqlite3.connect(os.path.join(BUILD,f))
# ---- 지금 선형과 이름 ----
class Net:
    def __init__(s):
        m=con('master.sqlite');s.lines={l['id']:dict(l) for l in load('lines')};ops={o['id']:o['name_ja'] for o in load('operators')}
        s.geo={g['edge']:dict(g) for g in load('geometry')};s.ends={e:(a,b) for e,a,b in m.execute('select id,from_node,to_node from edge')}
        s.now=collections.defaultdict(set);s.ever=collections.defaultdict(set);s.op=collections.defaultdict(set);s.life={}
        for e,l,o,f,t in m.execute('select edge_id,line_id,operator_id,valid_from,valid_to from edge_attr'):
            s.ever[e].add(l);s.op[l].add(ops[o])
            if t=='ongoing':s.now[e].add(l)
        s.name={}
        for e,t in con('names.sqlite').execute("select entity_id,text from name where lang='ja' and line_id is null and valid_from is null and (valid_to is null or valid_to='ongoing')"):s.name[e]=t
        for e,t in con('names.sqlite').execute("select entity_id,text from name where lang='ja' and entity_type='line'"):
            if e in s.lines:s.lines[e].setdefault('alt',set()).add(t)
        s.pos={n:(b,a) for n,a,b in m.execute('select node_id,lat,lon from node_position where lat is not null')}
        s.route=collections.defaultdict(list);s.moved=[]   # 이번에 다른 칸의 선 위로 옮긴 OSM 칸의 끝
        s.at=collections.defaultdict(list)
        for e,(a,b) in s.ends.items():
            if e in s.geo and a!=b:s.at[a].append((e,0));s.at[b].append((e,-1))
    def title(s,e):return '/'.join(s.name.get(l,l) for l in sorted(s.now.get(e) or s.ever.get(e,())))+' '+'–'.join(s.name.get(n,n) for n in s.ends[e])
def _names(l):
    o=set()
    for n in [l['name_ja'],re.sub(r'^JR','',re.sub(r'[（(].*?[)）]','',l.get('sd') or ''))]+sorted(l.get('alt',())):
        if n:o.add(znorm(n))
    return o|{k.replace('本線','線') for k in o}|{k.replace('線','本線') for k in o if not k.endswith('本線')}
def _n02names(t):
    o={znorm(t)};q=re.search(r'[（(](.+?)[)）]',t) or re.match(r'^\d+号線(.+)$',t)
    if q:o.add(znorm(q.group(1)))
    return o
class N02:
    """공식 선형(국토수치정보 N02-24)의 노선 구간과 역 구간"""
    def __init__(s,net):
        s.net=net;z=zipfile.ZipFile(os.path.join(ROOT,'data/imports/n02/N02-24_GML.zip'))
        rd=lambda f:[(x['properties'],[tuple(c[:2]) for c in x['geometry']['coordinates']]) for x in json.loads(z.read(f'UTF-8/N02-24_{f}.geojson'))['features']]
        s.sec=[(p['N02_003'],p['N02_004'],c) for p,c in rd('RailroadSection')];s.stn=[(p['N02_003'],p['N02_004'],c,p['N02_005']) for p,c in rd('Station')]
        s.bs=collections.defaultdict(list);s.bt=collections.defaultdict(list);s._o={};s._g={}
        s.alias={r['line']:{tuple(x) for x in r['n02']} for r in json.load(open(os.path.join(ROOT,'data/overrides/n02_alias.json'),encoding='utf-8'))['rows']}
        for by,rows in ((s.bs,s.sec),(s.bt,s.stn)):
            for i,x in enumerate(rows):
                for k in _n02names(x[0]):by[k].append(i)
    def own(s,l):
        if l not in s._o:
            L=s.net.lines[l];cs=s.net.op[l]
            if l in s.alias:
                s._o[l]=tuple([i for i,x in enumerate(rows) if (x[0],x[1]) in s.alias[l]] for rows in (s.sec,s.stn));return s._o[l]
            def f(by,rows):
                out=set()
                for k in _names(L):
                    for i in by.get(k,()):
                        co=HT['OPAL'].get(rows[i][1],rows[i][1])
                        if ('旅客鉄道' in co and L.get('family')=='jr') or any(co in c or c in co or co[:4]==c[:4] for c in cs):out.add(i)
                return sorted(out)
            s._o[l]=(f(s.bs,s.sec),f(s.bt,s.stn))
        return s._o[l]
    def grid(s,l):
        if l not in s._g:
            g=Grid();adj=collections.defaultdict(list)
            for i in s.own(l)[0]:
                c=s.sec[i][2];g.add(i,c)
                for a,b in zip(c,c[1:]):
                    a,b=_q(a),_q(b);w=gap(a,b);adj[a].append((b,w));adj[b].append((a,w))
            s._g[l]=(g,adj)
        return s._g[l]
    def near(s,ls,p,b,r=80,tol=25):
        """ls 노선의 공식 선형에서 p에 가장 가까운(b와 나란한) 점들"""
        return [q[1] for l in ls for i in s.grid(l)[0].near(p,r,b,tol) for q in [project(s.sec[i][2],p,b,tol)] if q]
    def shared(s,A,B,p,b):
        """두 노선 묶음이 p 둘레의 공식 선형에서 한 선로를 쓰는가. 한쪽 자료가 없으면 None"""
        P,Q=s.near(A,p,b),s.near(B,p,b)
        return None if not P or not Q else any(gap(o,q)<=SHARE_TOL for o in P for q in Q)
    def stations(s,l,name):
        z=znorm(re.sub(r'[（(].*?[)）]','',name));return [s.stn[i][2] for i in s.own(l)[1] if znorm(s.stn[i][3])==z]
    def path(s,l,src,dst,maxm=60000):
        """역 구간 가운데에서 역 구간 가운데까지 그 노선 선형 위 가장 짧은 길"""
        adj=s.grid(l)[1];A=[_q(c) for c in src if _q(c) in adj];B=[_q(c) for c in dst if _q(c) in adj]
        if not A or not B:return None
        a,t=A[len(A)//2],B[len(B)//2];D={a:0};pv={};h=[(0,a)]
        while h:
            d,u=heapq.heappop(h)
            if u==t:break
            if d>D[u]:continue
            if d>maxm:return None
            for v,w in adj[u]:
                if d+w<D.get(v,1e18):D[v]=d+w;pv[v]=u;heapq.heappush(h,(d+w,v))
        if t not in D:return None
        p=[t]
        while p[-1] in pv:p.append(pv[p[-1]])
        return p[::-1]
def _q(c):return (round(c[0],5),round(c[1],5))
def gap(a,b):return math.hypot((a[0]-b[0])*kx_(a[1]),(a[1]-b[1])*KY)
def project(c,p,b=None,tol=20):
    """선 c에서 p에 가장 가까운(b와 나란한) 점: (부호 있는 옆 거리, 점, b 방향으로 어긋난 거리)"""
    kx=kx_(p[1]);best=None
    for u,v in zip(c,c[1:]):
        A=((u[0]-p[0])*kx,(u[1]-p[1])*KY);ex,ey=(v[0]-u[0])*kx,(v[1]-u[1])*KY;L=ex*ex+ey*ey
        if not L:continue
        if b is not None:
            d=deg((ex,ey),b)
            if min(d,180-d)>tol:continue
        t=max(0,min(1,-(A[0]*ex+A[1]*ey)/L));q=(A[0]+t*ex,A[1]+t*ey);h=math.hypot(*q)
        if best is None or h<abs(best[0]):
            w=b or (1,0);best=(h if w[0]*q[1]-w[1]*q[0]>0 else -h,(p[0]+q[0]/kx,p[1]+q[1]/KY),abs(q[0]*w[0]+q[1]*w[1])/math.hypot(*w))
    return best
def between(p,a,b):
    """길 p에서 a·b의 투영점 사이 토막 (a가 앞이 아니면 None)"""
    P=plane(p);s=cum(P);kx=kx_(p[0][1])
    def pr(c):
        q=((c[0]-p[0][0])*kx,(c[1]-p[0][1])*KY);best=None
        for i,(u,v) in enumerate(zip(P,P[1:])):
            ex,ey=v[0]-u[0],v[1]-u[1];l=ex*ex+ey*ey;t=max(0,min(1,((q[0]-u[0])*ex+(q[1]-u[1])*ey)/l)) if l else 0
            d=math.hypot(q[0]-u[0]-t*ex,q[1]-u[1]-t*ey)
            if best is None or d<best[0]:best=(d,s[i]+t*math.sqrt(l))
        return best[1]
    x,y=pr(a),pr(b)
    if y-x<20:return None
    f=lambda z:(lambda q:(p[0][0]+q[0]/kx,p[0][1]+q[1]/KY))(at(P,s,z))
    return [f(x)]+[c for c,z in zip(p,s) if x+.5<z<y-.5]+[f(y)]
# ---- 선로 걷기: 안내 선을 따라 10 m마다 옆 단면의 선로 조각을 보고, 조각을 바꾸는 값과 남의 선로를 쓰는 값을 합해 가장 싼 길을 고른다(비터비) ----
# 선로 끝끼리 이은 그래프(gsi_match)는 지리원이 숨김 표시로 끊어 둔 고가 밑·역 앞 조각에서 길을 잃고 옆 노선 선로로 넘어간다
STEP=10.0;LOOK=45
GAP_COST,BUSY_COST,HIDE_COST,OFF_COST,JUMP_COST=4.0,6.0,.5,.03,.35
class Walker:
    def __init__(s,net,n02,R):
        s.net,s.n02,s.R=net,n02,R;s.G=Grid();s.E=Grid()
        for i,l in enumerate(R.lines):
            if l.rt!='側線':s.G.add(i,l.c)
        for e in net.now:
            if e in net.geo:s.E.add(e,net.geo[e]['coords'])
    def others(s,e,p,b,tol=OVER_DEG):
        """p에서 e와 겹쳐 놓인 다른 노선 칸"""
        return [x for x in s.E.near(p,OVER_TOL,b,tol) if x!=e and not s.net.now[x]&s.net.now[e]]
    def overlaps(s,e,c):
        """공식 선형에서는 다른 선로인데 한 선로에 겹친 길이를 상대 칸마다"""
        o=collections.Counter()
        for _,p,b in samples(c,STEP):
            for x in s.others(e,p,b):
                if s.n02.shared(s.net.now[e],s.net.now[x],p,b) is False:o[x]+=int(STEP)
        return {k:v for k,v in o.items() if v>=OVER_MIN}
    def busy(s,e,p,b):return any(s.n02.shared(s.net.now[e],s.net.now[x],p,b) is False for x in s.others(e,p,b,12))
    def walk(s,e,guide,S,T,r=60):
        sm=list(samples(guide,STEP));C=[];n=len(sm)
        for _,p,b in sm:
            o={}
            for i in s.G.near(p,r,b,20):
                q=project(s.R.lines[i].c,p,b)
                if q and q[2]<6:o[i]=(q[0],q[1],1+OFF_COST*abs(q[0])+(BUSY_COST if s.busy(e,q[1],b) else 0)+(HIDE_COST if s.R.lines[i].aux else 0))
            C.append(o)
        D=[{} for _ in range(n)]
        for i in range(n):
            for k,(o,z,w) in C[i].items():
                best=(i*GAP_COST+(JUMP_COST*max(0,gap(S,z)-STEP*(i+.5)*.2) if S else 0),None)
                for g in range(1,min(LOOK,i)+1):
                    for k2,(c2,_) in D[i-g].items():
                        c=c2+(g-1)*GAP_COST+(0 if k2==k else .5+JUMP_COST*max(0,abs(o-C[i-g][k2][0])-1))
                        if c<best[0]:best=(c,(i-g,k2))
                D[i][k]=(best[0]+w,best[1])
        best=None
        for i in range(n):
            for k,(c,_) in D[i].items():
                t=c+(n-1-i)*GAP_COST+(JUMP_COST*max(0,gap(T,C[i][k][1])-STEP*(n-i-.5)*.2) if T else 0)
                if best is None or t<best[0]:best=(t,(i,k))
        if best is None:return None
        z=best[1];P=[]
        while z:P.append((z[0],z[1],C[z[0]][z[1]][1]));z=D[z[0]][z[1]][1]
        P=P[::-1]
        # 끝이 정해지지 않은 쪽에서 제 선로 조각이 안내 선보다 늦게 시작하면, 모자란 토막은 안내 선을 옆으로 옮겨 채운다
        def ext(j,z):
            a,b=P[j][2],sm[P[j][0]][1];return (P[j][0],-1,(z[0]+a[0]-b[0],z[1]+a[1]-b[1]))
        if S is None and P[0][0]*STEP>15:P=[(0,)+ext(0,guide[0])[1:]]+P
        if T is None and (n-1-P[-1][0])*STEP>15:P=P+[(n-1,)+ext(-1,guide[-1])[1:]]
        return best[0]/n,P
    def draw(s,P,S,T):
        """고른 조각을 한 선으로. 조각이 바뀌며 옆으로 벌어진 곳과 두 끝은 벌어짐의 4배(60 m·40 m 이상) 길이로 비스듬히 잇는다"""
        keep=[True]*len(P)
        for a,b in zip(P,P[1:]):
            g=(b[0]-a[0])*STEP;d=math.sqrt(max(0,gap(a[2],b[2])**2-g*g))
            if a[1]!=b[1] and d>1.5:
                w=max(0,(max(60,4*d)-g)/2)
                for k in range(1,len(P)-1):
                    if a[0]*STEP-w<P[k][0]*STEP<b[0]*STEP+w:keep[k]=False
        for z,front in ((S,True),(T,False)):
            if z is None:continue
            j=min(range(len(P)),key=lambda k:gap(z,P[k][2]));d=gap(z,P[j][2]);w=min(max(4*d,0 if d<2 else 40),.45*len(P)*STEP)
            for k,q in enumerate(P):
                if abs(q[0]-P[j][0])*STEP<w or (k<j if front else k>j):keep[k]=False
        o=[q[2] for q,k in zip(P,keep) if k]
        return simplify(([tuple(S)] if S else [])+o+([tuple(T)] if T else []),.4)
    def guides(s,e,A=None,B=None):
        """안내 선: 공식 선형에서 두 끝 역 구간을 잇는 길(노선마다). 역 구간 가운데가 지금 선 끝보다 안쪽이면 지금 선의 그 끝 토막을 나란히 옮겨 덧댄다"""
        def pad(t,c):
            """t의 앞 끝에 c의 앞 끝 토막을 나란히 옮겨 붙인 선"""
            q=project(c,t[0])[1];h=between(c,c[0],q)
            if not h or len(h)<2:return t
            dx,dy=t[0][0]-h[-1][0],t[0][1]-h[-1][1];return [(x+dx,y+dy) for x,y in h[:-1]]+t
        g=s.net.geo[e]['coords'];L=sum(gap(a,b) for a,b in zip(g,g[1:]));a,b=s.net.ends[e];out=[]
        for l in sorted(s.net.now[e]):
            for x in s.n02.stations(l,s.net.name.get(a,'')):
                for y in s.n02.stations(l,s.net.name.get(b,'')):
                    p=s.n02.path(l,x,y)
                    if p and len(p)>1 and sum(gap(u,v) for u,v in zip(p,p[1:]))<1.6*L+1000:
                        t=between(p,A or g[0],B or g[-1])
                        if t:
                            c=[tuple(q) for q in g];t=pad(t,c);t=pad(t[::-1],c[::-1])[::-1]
                            if t not in out:out.append(t)
        return out[:6]
    def fit(s,e,S,T,own_only=False):
        """(겹침 합, 비용, 조각, 선). S·T가 None이면 그 끝은 제 선로 위에서 끝낸다"""
        g=[tuple(c) for c in s.net.geo[e]['coords']];out=[]
        for t in s.guides(e,S,T)+([] if own_only else [g]):
            w=s.walk(e,t,S,T)
            if w:
                r=s.draw(w[1],S,T)
                # 비슷하면 지금 선을 따라간 길을 고른다(겹치지 않은 토막까지 바꾸지 않게)
                if len(r)>1:out.append((sum(s.overlaps(e,r).values()),w[0]-(.15 if t is g else 0),w[1],r))
        return min(out,key=lambda x:(x[0]//OVER_MIN,x[1])) if out else None
def rounded(c):
    o=[]
    for p in c:
        q=[round(p[0],6),round(p[1],6)]
        if not o or q!=o[-1]:o.append(q)
    return o
SHARED=os.path.join(ROOT,'data/overrides/shared_track.json')
def known():
    return {frozenset(r['lines']) for r in json.load(open(SHARED,encoding='utf-8'))['lines']}
SHARE_SLACK=20   # 표의 상한은 잰 길이에 이만큼 더한 값이다(m). 다듬기로 끝이 조금 움직여도 통과하고, 겹침이 새로 늘면 걸린다
def shared(net,W,log):
    """지금 60 m 넘게 겹친 다른 노선 두 칸을 표(shared_track.json)와 견준다. --apply는 표에 이미 있는 행의 근거와 상한을 다시 재고(줄어든 만큼 조인다) 겹치지 않게 된 행을 지울 뿐,
    표에 없는 겹침과 상한보다 길어진 겹침은 후보로 적기만 한다. 공식 선형에서 다른 선로인 겹침은 허용할 것이 아니라 고칠 것이다(theft·apart)"""
    geo={**MapPoints(con('master.sqlite')).geo,**{e:g for e,g in net.geo.items() if g['source']=='osm'}}   # 컴파일이 나눈 칸까지 감사와 같은 선으로 잰다
    line={e:g['coords'] for e,g in geo.items()};d=json.load(open(SHARED,encoding='utf-8'));K={frozenset(r['lines']):[r,0] for r in d['lines']};old={tuple(r['edges']):r for r in d['edges']};E=[];new=[]
    up=lambda v:v+SHARE_SLACK
    for (a,b),v in sorted(shared_pairs(line,net.now).items()):
        k=next((k for k in (frozenset((x,y)) for x in sorted(net.now[a]) for y in sorted(net.now[b])) if k in K),None)
        if k:K[k][1]+=v;continue
        G=Grid();G.add(b,line[b]);w=collections.Counter()
        for _,p,q in samples(line[a],STEP):
            if G.near(p,OVER_TOL,q,OVER_DEG):
                P,Q=W.n02.near(net.now[a],p,q),W.n02.near(net.now[b],p,q);w['없음 '+('·'.join(sorted(net.name.get(l,l) for l in (net.now[a] if not P else net.now[b]))))  if not P or not Q else any(gap(x,y)<=SHARE_TOL for x in P for y in Q)]+=1
        t=w.most_common(1)[0][0] if w else None
        why='공식 선형에서도 한 선로' if t is True else f'공식 선형에 {t[3:]}의 이 구간이 없어 두 선로의 간격을 잴 수 없고, 지리원 선로 중심선도 한 줄임' if isinstance(t,str) else '비스듬한 입체 교차: 지리원 선로 중심선이 두 줄이고 두 선이 저마다 제 줄 위에서 엇갈림' if crossing(line[a],line[b]) else '미해결: 공식 선형에서는 다른 선로'
        o=old.get((a,b));r=dict(edges=[a,b],_what=f'{net.title(a)} × {net.title(b)}',max_overlap_m=up(v),why=o['why'] if o and o.get('hand') else why,**({'hand':True} if o and o.get('hand') else {}))
        if o and not why.startswith('미해결') and v<=o.get('max_overlap_m',1e9):E.append(r)
        else:new.append(r);E+=[o] if o and not why.startswith('미해결') else []
    for k,(r,v) in K.items():
        if v>r.get('max_overlap_m',1e9):new.append(dict(r,max_overlap_m=up(v)))
        elif v:r['max_overlap_m']=up(v)
        why=r.pop('why');r['why']=why   # 까닭을 맨 뒤에
    log(f'함께 쓰는 선로 {len(E)}쌍 '+str(collections.Counter(r['why'][:20] for r in E))+f', 지운 행 {len(old)-len(E)}, 겹치지 않는 노선 쌍 {sum(not v for _,v in K.values())}')
    for r in new:log('  후보(표에 넣지 않음): '+json.dumps(r,ensure_ascii=False))
    if '--apply' in sys.argv:
        with open(SHARED,'w',encoding='utf-8') as f:
            f.write('{\n"설명": '+json.dumps(d['설명'],ensure_ascii=False)+',\n"lines": [\n'+',\n'.join(json.dumps(r,ensure_ascii=False) for r,v in K.values() if v)+'\n],\n"edges": [\n'+',\n'.join(json.dumps(r,ensure_ascii=False) for r in E)+'\n]\n}\n')
    return {}
def theft(net,W,log):
    """겹친 칸 가운데 제 공식 선형에 더 가까운 빈 선로가 있는 칸을 옮긴다. 한 노선의 잇닿은 칸은 함께 옮겨 이음점도 새 선로 위에 둔다"""
    hit={};K=known()
    for e in sorted(net.now):
        if e not in net.geo or net.geo[e]['source']=='osm':continue
        o={x:v for x,v in W.overlaps(e,net.geo[e]['coords']).items() if not any(frozenset((l,k)) in K for l in net.now[e] for k in net.now[x])}
        if o:hit[e]=o
    out={};free={};why={}
    for e,o in hit.items():
        g=net.geo[e]['coords'];r=W.fit(e,g[0],g[-1])
        if r and r[0]<max(OVER_MIN,.2*sum(o.values())):free[e]=r   # 비스듬한 입체 교차로 조금 남는 것은 받는다
        else:why[e]=f'빈 선로 못 찾음 {r and (r[0],round(r[1],2),W.overlaps(e,r[3]))}'
    # 한 쌍에서 두 칸이 모두 옮길 수 있으면: 거의 온통 겹친 칸(30 % 이상, 상대는 10 % 아래)이 옮기고, 아니면 겹친 구간에서 제 공식 선형과 더 먼 쪽이 옮긴다
    size={e:sum(gap(a,b) for a,b in zip(net.geo[e]['coords'],net.geo[e]['coords'][1:])) for e in hit}
    def drift(e,x):
        v=[min((gap(p,q) for q in W.n02.near(net.now[e],p,b)),default=0) for _,p,b in samples(net.geo[e]['coords'],STEP) if x in W.others(e,p,b)]
        return sum(v)/len(v) if v else 0
    def thief(e,x):
        if x not in free:return e
        if e not in free:return x
        a,b=hit[e][x]/size[e],hit[x].get(e,0)/size[x]
        if (a>=.3)!=(b>=.3) and min(a,b)<.1:return e if a>b else x
        return max((round(drift(e,x),1),e),(round(drift(x,e),1),x))[1]
    move={thief(e,x) for e in hit for x in hit[e] if x in hit and (e in free or x in free)}|{e for e in free if any(x not in hit for x in hit[e])}
    log(f'겹침 {len(hit)}칸, 빈 제 선로가 있는 칸 {len(free)}, 옮길 칸 {len(move)}')
    # 이음점: 두 칸을 모두 옮기는 노드는 새 선로 위, 아니면 지금 끝. 이웃은 지금 같은 노선인 칸만이 아니다. 예전에 한 노선이었거나(盛岡 東北本線 × IGR, 회사 경계)
    # 지금 선로로 이어지는(track_link) 노선의 칸이 닿아 있으면 그 끝은 종착이 아니라 이음이다
    raw={e:free[e] for e in move};J={};L_=Links(con('master.sqlite'));S_=seats();geo={e:g['coords'] for e,g in net.geo.items()}
    tied={(g,frozenset((l,k))) for g,v in L_.links.items() for _,l,k,_,t,_ in v if t==END}
    def beside(e,n,old):
        for x,_ in net.at[n]:
            if x!=e and (net.ever[x]&net.ever[e] or any((L_.grp[n],frozenset((l,k))) in tied for l in net.now[e] for k in net.now.get(x,()))) and abs(project(geo[x],old)[0])<=LINK_SPLIT:yield x
    for e in sorted(move):
        for i,n in enumerate(net.ends[e]):
            old=net.geo[e]['coords'][0 if i==0 else -1]
            mates=[x for x,_ in net.at[n] if x!=e and net.now.get(x) and net.now[x]&net.now[e]];by=set(beside(e,n,old))-set(mates)
            if by:continue   # 지금 끝에 못 박는다
            if mates and all(x in move for x in mates):
                if (n,min(net.now[e])) not in J:
                    f=W.fit(e,None,None);J[(n,min(net.now[e]))]=project(f[3],old)[1] if f else old
            elif not mates:J[(n,min(net.now[e]))]=None
    for e in sorted(move):
        a,b=net.ends[e];g=net.geo[e]['coords'];l=min(net.now[e]);S=J.get((a,l),g[0]);T=J.get((b,l),g[-1])
        r=W.fit(e,S,T)
        if r:
            # 그래도 접속이 끊기는 끝은 지금 자리에 못 박고 다시 고른다
            cut=[bool(severed(net,L_,S_,L_.grp[n],geo,{**geo,e:rounded(r[3])})) for n in (a,b)]
            if any(cut):r=W.fit(e,g[0] if cut[0] else S,g[-1] if cut[1] else T);log(f'  {e} {net.title(e)}: 접속이 끊겨 끝을 지금 자리에 둠 {[net.name.get(n,n) for n,k in zip((a,b),cut) if k]}')
        if not r or r[0]>raw[e][0]:r=raw[e]
        out[e]=rounded(r[3]);L=lambda c:sum(gap(x,y) for x,y in zip(c,c[1:]))
        log(f'  {e} {net.title(e)}: 겹침 {sum(hit[e].values())} → {r[0]} m, 길이 {L(g):.0f} → {L(out[e]):.0f} m')
    for e in sorted(set(hit)-move):log(f'  그대로 {e} {net.title(e)} {why.get(e,"")}: '+', '.join(f'{x} {net.title(x)} {v} m'+(' (상대가 옮김)' if x in move else '') for x,v in hit[e].items()))
    return {e:(c,f'{net.title(e)}: 다른 노선이 쓰는 선로에 겹쳐 있던 것을 지리원 선로 중심선의 비어 있는 제 선로로 옮김. 고르는 기준은 국토수치정보 N02-24의 제 노선 선형') for e,c in out.items()}
APART=.2                                 # 겹친 길이의 이만큼은 공식 선형에서 갈라져 있어야 벌린다
def crossing(a,b):
    """겹친 토막의 두 끝에서 옆 거리의 부호가 반대인가(1.5 m 이상씩): 비스듬히 가로지르는 입체 교차. 두 선이 저마다 제 선로 중심선 위에 있다"""
    v=[q[0] for _,p,d in samples(a,STEP) for q in [project(b,p,d,OVER_DEG)] if q and abs(q[0])<=OVER_TOL]
    return len(v)>1 and v[0]*v[-1]<0 and min(abs(v[0]),abs(v[-1]))>=1.5
def apart(net,W,log):
    """공식 선형에서는 다른 선로인데 지리원 중심선이 한 줄뿐이라 60 m 넘게 겹친 두 칸: 제 공식 선형과 더 먼 쪽을 두 공식 선형의 간격만큼 옆으로 옮긴다. 칸 끝은 그대로 두고 간격의 5배(60 m 이상) 길이로 비스듬히 벌린다"""
    K=known();out={};done=set()
    for (a,b),v in sorted(shared_pairs({e:net.geo[e]['coords'] for e in net.now if e in net.geo},net.now).items()):
        if any(frozenset((l,k)) in K for l in net.now[a] for k in net.now[b]) or 'osm' in (net.geo[a]['source'],net.geo[b]['source']):continue
        o=W.overlaps(a,net.geo[a]['coords']).get(b,0)
        if o<max(OVER_MIN,APART*v) or crossing(net.geo[a]['coords'],net.geo[b]['coords']):continue
        def side(ls,p,d):
            q=[z for l in ls for i in W.n02.grid(l)[0].near(p,80,d,25) for z in [project(W.n02.sec[i][2],p,d,25)] if z]
            return min((z[0] for z in q),key=abs) if q else None
        R=[]
        for e,x in ((a,b),(b,a)):
            c=net.geo[e]['coords'];G=Grid();G.add(x,net.geo[x]['coords']);S=[]
            for z,p,d in samples(c,STEP):
                if G.near(p,OVER_TOL,d,OVER_DEG):
                    s,t=side(net.now[e],p,d),side(net.now[x],p,d)
                    if s is not None and t is not None:S.append((z,s,s-t))
            if S:R.append((sum(abs(s) for _,s,_ in S)/len(S),e,x,S))
        if not R:continue
        _,e,x,S=max(R,key=lambda r:(round(r[0],1),r[1]))
        if e in done or x in done:log(f'  그대로 {e} {net.title(e)}: 이웃 짝을 먼저 옮김, 다시 돌릴 것');continue
        done|={e,x};c=[tuple(q) for q in net.geo[e]['coords']];P=plane(c);L=cum(P)[-1];Z=[z for z,_,_ in S]
        w=[sum(t for z2,_,t in S if abs(z2-z)<=25)/sum(1 for z2,_,_ in S if abs(z2-z)<=25) for z in Z]
        def shift(z):
            if z<=Z[0]:v,g=w[0],Z[0]-z
            elif z>=Z[-1]:v,g=w[-1],z-Z[-1]
            else:
                i=next(i for i in range(1,len(Z)) if Z[i]>=z);t=(z-Z[i-1])/(Z[i]-Z[i-1]);v,g=w[i-1]+(w[i]-w[i-1])*t,0
            T=min(max(60,5*abs(v)),L/3);return v*max(0,1-g/T)*min(1,z/T,(L-z)/T)
        D=dense(c);s=cum(plane(D));kx=kx_(c[0][1]);r=[]
        for i,(p,z) in enumerate(zip(D,s)):
            u,q=D[max(0,i-1)],D[min(len(D)-1,i+1)];ex,ey=(q[0]-u[0])*kx,(q[1]-u[1])*KY;h=math.hypot(ex,ey) or 1;m=shift(z)
            r.append((p[0]-ey/h*m/kx,p[1]+ex/h*m/KY))
        r=[c[0]]+r[1:-1]+[c[-1]];out[e]=rounded(simplify(r,.2))
        ov=lambda y:shared_pairs({e:y,x:net.geo[x]['coords']},net.now).get((min(e,x),max(e,x)),0)
        log(f'  {e} {net.title(e)} × {x} {net.title(x)}: 겹침 {v} → {ov(out[e])} m, 비껴 그린 거리 최대 {max(map(abs,w)):.0f} m')
    return {e:(c,f'{net.title(e)}: 지리원 선로 중심선이 한 줄뿐이라 다른 노선과 겹쳐 있던 토막을, 국토수치정보 N02-24에서 두 노선이 떨어진 만큼 옆으로 비껴 그림') for e,c in out.items()}
def official(W,e,A,B):
    """두 끝 역의 공식 역 구간을 지나는 길 가운데 지금 선과 가장 가까운 것: (가장 크게 벗어난 거리, 40 m 넘게 벗어난 길이, 길)"""
    G=Grid();G.add(0,W.net.geo[e]['coords']);out=[]
    for t in W.guides(e,A,B):
        v=[G.near(p,300).get(0,300.0) for _,p,_ in samples(t)]
        if v:out.append((max(v),10*sum(d>40 for d in v),t))
    return min(out,key=lambda x:x[1],default=None)
def branch(net,W,log):
    for e in sorted(net.now):
        if e not in net.geo or net.geo[e]['source']=='osm':continue
        a,b=net.ends[e]
        r=official(W,e,net.pos.get(a),net.pos.get(b))
        if r and r[1]>=100:log(f'  {e} {net.title(e)} 최대 {r[0]:.0f} m, 40 m 넘게 {r[1]} m, {net.geo[e]["source"]}')
    return {}
SITES=os.path.join(ROOT,'data/overrides/n02_station.json')
def sites(net,W,log):
    """지금 서는 (역, 노선)마다 공식 승강장 구간 자리(n02_station.json)를 원자료에서 다시 뽑는다. 원자료 없이 도는 official_site 감사가 읽는다"""
    stop={(a,b) for a,b in con('master.sqlite').execute("select s.node_id,r.line_id from route_stop s join route r on r.id=s.route_id where s.is_stop=1 and s.valid_to='ongoing'")};by=collections.defaultdict(dict);none=[]
    dot={(n,l):(lo,la) for n,l,la,lo in con('master.sqlite').execute('select node_id,line_id,lat,lon from station_platform where line_id is not null')}
    for n,l in sorted(stop):
        es=[e for e,_ in net.at.get(n,()) if l in net.now.get(e,())]
        if not es or n not in net.pos:continue
        C=[c for c in W.n02.stations(l,net.name.get(n,n)) if min(gap(p,net.pos[n]) for p in c)<1500]
        if not C:none.append(f'{net.name.get(n,n)}({l})');continue
        # 같은 이름의 승강장이 여럿이면(新宿 京王線·京王新線, 折尾 옛 선로) 제 선 60 m 안의 것 가운데 그 노선의 승강장 점(없으면 역 자리)에 가까운 쪽. 한 노선이 승강장을 여럿 쓰면(新宿·大宮·上野) 그 가운데 어느 것도 공식 자리다
        near=lambda c:min(off((0.0,0.0),plane(net.geo[e]['coords'],p)) for p in c for e in es);c=min(C,key=lambda c:(max(0,round(near(c)-60)),off((0.0,0.0),plane(c,dot.get((n,l),net.pos[n])))));by[l][n]=[[round(v,5) for v in p] for p in simplify(c,3)]
    log(f'공식 승강장 구간 {sum(map(len,by.values()))}곳, 공식 자료에 없는 곳 {len(none)}: {", ".join(none)}')
    if '--apply' in sys.argv:
        with open(SITES,'w',encoding='utf-8') as f:
            f.write('{\n"설명": '+json.dumps('지금 서는 역의 노선별 공식 승강장 구간 [[경도, 위도]…]. 국토수치정보 N02-24 Station(CC BY 4.0)에서 tools/refit_geometry.py sites --apply가 뽑음. 손으로 고치지 않는다. 우리 역 점·선형과 따로 온 자리라 line_audit의 official_site가 이것으로 선과 점을 잰다',ensure_ascii=False)+',\n"lines": {\n'+',\n'.join(json.dumps(l)+': '+json.dumps(v,separators=(',',':')) for l,v in sorted(by.items()))+'\n}\n}\n')
    return {}
def _cut(c,x):
    """선 c의 앞 x m를 자른 나머지"""
    P=plane(c);s=cum(P);q=at(P,s,x);return [(c[0][0]+q[0]/kx_(c[0][1]),c[0][1]+q[1]/KY)]+[p for p,z in zip(c,s) if z>x+.5]
def head(net,e,i):
    c=[tuple(q) for q in net.geo[e]['coords']];return c if i==0 else c[::-1]
def excepted(net,kind):
    """geometry_exceptions.json에 그대로 두기로 적은 칸"""
    K={r['edge_key'] for r in json.load(open(os.path.join(ROOT,'data/overrides/geometry_exceptions.json'),encoding='utf-8')) if kind in r['checks'] and 'edge_key' in r}
    return {e for e,(a,b) in net.ends.items() for l in net.ever[e] if f'{l}|{a}|{b}' in K or f'{l}|{b}|{a}' in K}
def excepted_nodes(kind):return {r['node'] for r in json.load(open(os.path.join(ROOT,'data/overrides/geometry_exceptions.json'),encoding='utf-8')) if kind in r['checks'] and 'node' in r}
def hook(net,W,log,least=3.0,far=40.0):
    """선 끝이 역까지 간 뒤 120° 넘게 되돌아 시작하는 갈고리: 끝을 나머지 선 위 투영점으로 옮기고, 그 점에 닿던 같은 노선 이웃 칸도 따라 옮긴다"""
    out={};geo={e:[tuple(q) for q in g['coords']] for e,g in net.geo.items()};skip=excepted(net,'tile_back')
    for e in sorted(set(geo)&set(net.ends)):
        for i in (0,-1):
            if len(geo[e])<3 or e in skip or net.ends[e][0]==net.ends[e][1]:continue
            c=geo[e] if i==0 else geo[e][::-1];l,a=end_leg(c)
            if l<least or a<120 or l>far:continue
            P=plane(c);s=cum(P);k=next(k for k in range(1,len(c)) if s[k]>=l-.01);q=project(c[k:],c[0])
            if not q or abs(q[0])>far or abs(q[0])<1:continue
            n=net.ends[e][0 if i==0 else 1];r=c[k:];d=[gap(u,q[1]) for u in r];X=(round(q[1][0],6),round(q[1][1],6))
            t=between(r,X,r[-1])
            if not t:continue
            mates=[(x,j) for x,j in net.at[n] if x!=e and x in geo and net.ever[x]&net.ever[e] and gap(geo[x][0 if j==0 else -1],c[0])<1]
            geo[e]=t if i==0 else t[::-1];out[e]=1
            for x,j in mates:geo[x]=shift_end(geo[x] if j==0 else geo[x][::-1],X)[::1 if j==0 else -1];out[x]=1
            log(f'  {net.name.get(n,n)} {e} {net.title(e)} 갈고리 {l:.0f} m {a:.0f}° 옮김 {abs(q[0]):.0f} m 이웃 {[x for x,_ in mates]} {net.geo[e]["source"]} {"현행" if net.now.get(e) else "폐선"}')
    return {e:(rounded(geo[e]),f'{net.title(e)}: 역까지 갔다 되돌아 시작하던 선 끝 갈고리를 폄') for e in out}
LEG_NEAR,LEG_FAR=2.5,25.0
def leg(net,W,log):
    """원본 선 끝에 박힌 짧은 L자(2.5~25 m, 45° 넘게 꺾임): 선을 역 점까지 직각으로 이어 두었던 자리다(青山一丁目 3 m 88°, ユーカリが丘 20 m 55°). 토막을 버리고 그 앞의 선을 같은 끝점까지 테이퍼로 휜다.
    끝점은 그대로라 이웃 칸과의 이음은 바뀌지 않는다. 길모퉁이를 정말 그렇게 도는 노면전차는 보지 않는다"""
    typ=dict(con('master.sqlite').execute('select id,type from line'));out={};geo={e:[tuple(q) for q in g['coords']] for e,g in net.geo.items()};skip=excepted(net,'end_leg')
    for e in sorted(set(geo)&set(net.ends)):
        if e in skip or net.ends[e][0]==net.ends[e][1] or any(typ.get(l) in STREET for l in net.ever[e]):continue
        for i in (0,-1):
            c=geo[e] if i==0 else geo[e][::-1]
            if len(c)<3:continue
            l,a=end_leg(c)
            if not LEG_NEAR<=l<=LEG_FAR or a<45:continue
            s=cum(plane(c));k=next(k for k in range(1,len(c)) if s[k]>=l-.01);t=shift_end(c[k:],c[0])
            n=net.ends[e][0 if i==0 else 1];l2,a2=end_leg(t)
            if l2<=LEG_FAR and a2>=45:log(f'  못 폄 {net.name.get(n,n)} {e} {net.title(e)} {l:.0f} m {a:.0f}° → {l2:.0f} m {a2:.0f}°');continue
            geo[e]=t if i==0 else t[::-1];out[e]=n;log(f'  {net.name.get(n,n)} {e} {net.title(e)} {l:.1f} m {a:.0f}° → {a2 if l2<=LEG_FAR else 0:.0f}° {"현행" if net.now.get(e) else "폐선"} {net.geo[e]["source"]}')
    return {e:(rounded(geo[e]),f'{net.title(e)}: {net.name.get(n,n)} 쪽 끝이 역 점까지 직각으로 꺾여 있던 짧은 토막을 테이퍼로 폄(끝점은 그대로)') for e,n in out.items()}
def spur(net,W,log):
    m=con('master.sqlite');seq=collections.defaultdict(list)
    for r,k,e in m.execute('select route_id,seq,edge_id from route_edge order by route_id,seq'):seq[r].append(e)
    pairs={tuple(sorted(p)) for v in seq.values() for p in zip(v,v[1:]) if p[0]!=p[1]};out={};turns=excepted_nodes('tile_back_old')   # 진짜 스위치백(二本木)은 자르지 않는다
    K=Links(m);geo={e:g['coords'] for e,g in net.geo.items()}
    for a,b in sorted(pairs):
        for n in set(net.ends.get(a,()))&set(net.ends.get(b,())):
            if a not in net.geo or b not in net.geo:continue
            i,j=(0 if net.ends[a][0]==n else -1),(0 if net.ends[b][0]==n else -1);A,B=([tuple(q) for q in (geo[e] if k==0 else geo[e][::-1])] for e,k in ((a,i),(b,j)))
            r=spur_of(A,B,SPUR_NOW if net.now.get(a) and net.now.get(b) else SPUR_OLD)
            if not r or n in turns:continue
            o,g=r;w=split_dir(A,B,o)
            x,y=_cut(A,o)[0],_cut(B,o)[0];oa,ob=(net.geo[e]['source']=='osm' for e in (a,b))
            # OSM 선과 다른 선이 만나면 다른 선 쪽 점을 쓴다(OSM 좌표가 rail.pmtiles로 넘어가지 않게)
            X=[round(v,6) for v in (y if oa and not ob else x if ob and not oa else ((x[0]+y[0])/2,(x[1]+y[1])/2))]
            cur={e:(geo[e] if k==0 else geo[e][::-1]) for e,k in ((a,i),(b,j))}   # 양 끝이 모두 걸린 칸은 앞서 자른 선에서 잇는다
            turn=lambda t,k:rounded(t if k==0 else t[::-1])
            cut={e:turn([X]+[q for q in _cut(cur[e],o)[1:] if gap(X,q)>.5],k) for e,k in ((a,i),(b,j))};why='두 칸이 갈라지는 자리에서 자름';lost=K.severed(K.grp[n],geo,{**geo,**cut})
            if lost:
                # 곁가지 끝에서 다른 노선으로 이어진다: 덜 꺾이는 칸이 접속 곡선이고, 다른 칸은 본선을 곧게 지나 그 칸에서 갈라져 나온다.
                # 그 칸이 먼저 폐지돼 접속이 끊기는 때가 있으면 다른 칸을 남긴다(大橋九丁目 1970–1971)
                cut=None
                for (keep,_),(go,k) in sorted((((a,i),(b,j)),((b,j),(a,i))),key=lambda z:leave(cur[z[0][0]],o)):
                    st=through_start(cur[keep],cur[go],o) if oa==ob else None
                    if not st:continue
                    c={go:turn([_cut(cur[keep],st[0])[0]]+_cut(cur[go],st[1]),k)}
                    if not K.severed(K.grp[n],geo,{**geo,**c}):cut=c;break
                if not cut:log(f'  건너뜀(접속이 끊김) {net.name.get(n,n)} {a} {b} {lost}');continue
                why=f'{keep}만 이어지는 노선까지 두고 본선 분기점에서 시작함';out[keep]=(rounded(geo[keep]),f'{net.title(keep)}: {net.name.get(n,n)}에서 {"·".join(sorted({net.name.get(l,l) for _,*ls in lost for l in ls}-{net.name.get(l,l) for l in net.ever[keep]}))}으로 이어지는 접속 곡선이라 역까지 둠')
            for e,t in cut.items():geo[e]=t;out[e]=(t,f'{net.title(e)}: {net.name.get(n,n)}까지 갔다 {o:.0f} m 되돌아오던 토막을 {why}')
            third=[e for e,_ in net.at[n] if e not in (a,b) and net.ever[e]&(net.ever[a]|net.ever[b])]
            log(f'  {net.name.get(n,n)} {o:.0f} m {g:.0f}° 갈라진 각 {w:.0f}° {a} {b} {net.title(a)} {"현행" if net.now.get(a) and net.now.get(b) else "폐선"} 다른 칸 {third}')
    return out
N05_NEAR,N05_START,N05_LONG=10.0,30.0,2.5   # 닿았다고 보는 거리 m, 우리 끝점과 N05 선로의 어긋남 m, 틈에 견준 토막 길이(더 길면 접속 토막이 아니라 나란히 가는 다른 선로다)
N05_STICK=2.5   # 우리 칸(5자리로 줄인 꼭짓점)이 그 N05 구간에서 나왔다고 보는 거리
class N05:
    """옛 노선의 원자료(국토수치정보 N05-24) 선로. 이름은 (노선, 사업자)이고 때(판)마다 선이 따로 있다"""
    def __init__(s):
        z=zipfile.ZipFile(os.path.join(ROOT,'data/imports/n05/N05-24_GML.zip'));s.sec=[];s.G=Grid()
        for f in json.loads(z.read('UTF-8/N05-24_RailroadSection2.geojson'))['features']:
            g=f['geometry']
            for c in (g['coordinates'] if g['type']=='MultiLineString' else [g['coordinates']]):s.G.add(len(s.sec),c);s.sec.append(((f['properties']['N05_002'],f['properties']['N05_003']),[tuple(q[:2]) for q in c]))
    def names(s,c,near=15.0,least=.3):
        """선 c가 따라가는 N05 노선. 20 m마다 나란한 선로를 세어 30 % 넘게 따라간 것이다"""
        n=collections.Counter();k=0
        for _,p,b in samples(c,20.0):
            k+=1
            for x in {s.sec[j][0] for j in s.G.near(p,near,b,25)}:n[x]+=1
        return {x for x,v in n.items() if v>=max(2,least*k)}
    def graph(s,names,p,r):
        """p 둘레 r m의 그 노선 선로 그래프. 5 m마다 나눠 선이 엇갈리는 자리와 꼭짓점 사이에서도 갈아타지 않고 이어 간다"""
        A=collections.defaultdict(set)
        for j in s.G.near(p,r):
            if s.sec[j][0] in names:
                c=[tuple(round(v,6) for v in q) for q in dense(s.sec[j][1],5.0)]
                for u,w in zip(c,c[1:]):
                    if u!=w:A[u].add(w);A[w].add(u)
        return A
def tree(A,a,far):
    """그래프 A에서 a에서 far m 안의 모든 자리까지 가장 짧은 길의 (앞 자리, 거리)"""
    D={a:0.0};pv={};h=[(0.0,a)]
    while h:
        d,u=heapq.heappop(h)
        if d>D[u]:continue
        for w in A[u]:
            n=d+gap(u,w)
            if n<=far and n<D.get(w,1e18):D[w]=n;pv[w]=u;heapq.heappush(h,(n,w))
    return pv,D
SMALL_BULGE=15.0;RETAKE_NEAR,RETAKE_FAR,CALM=(6.0,15.0),500.0,75.0   # 우리 선이 N05 선로 위에 있다고 보는 거리(좁은 쪽부터), 꺾인 자리에서 되짚는 거리, 다시 이은 길에 남아도 되는 꺾임(°)
def retake(net,W,log):
    """되꺾임·불룩함(line_audit.kinks)을 그 노선의 원자료로 다시 잇는다: 꺾인 자리 앞뒤로 우리 선이 N05 선로 위에 있는 두 자리를 찾고, 그 사이를 N05 선로를 따라간 길로 바꾼다.
    정류장 점이 선로 옆이나 엇갈리는 다른 노선 위에 있어 두 칸이 거기까지 갔다 오던 곳(神明·長者町五丁目)과 OSM 조각이 딴 길로 샌 곳(志賀町–堀松)이다. 역 이음은 역 점을 그 길에 투영한 자리다.
    N05도 똑같이 꺾여 있으면 진짜 길모퉁이라 건드리지 않는다. 그 노선의 N05가 옆으로 떨어져 있으면(岩下: 信越本線 선로에 붙여 둔 丸子線) 방향이 나란한지만 보고 앞뒤 자리를 곧게 잇는다.
    지금 다니는 칸은 고치지 않는다. 폐선 칸만 그 칸의 선 위에서 갈라져 나오게 한다(西15丁目)"""
    m=con('master.sqlite');seq=collections.defaultdict(list)
    for r,_,e in m.execute('select route_id,seq,edge_id from route_edge order by route_id,seq'):seq[r].append(e)
    geo={e:[tuple(q) for q in g['coords']] for e,g in net.geo.items()};dot=dots(net);R=None;LK=Links(m);ST=seats();out={};skip=excepted(net,'kink');lost=set()
    bent=set()
    for ch in runs(seq,geo,net.ends):
        if any(not net.now.get(e) for e,_ in ch):
            for k in kinks_of(ch,geo):bent.add(strung(ch,geo)[1][k[3]])
    # 모퉁이에서 갈라져 나온 칸은 끝이 이웃 칸의 선 위에 있어 끝점끼리는 떨어져 있다(西15丁目). 30 m까지 한 줄로 본다
    todo=[ch for ch in runs(seq,geo,net.ends,30.0) if bent&{e for e,_ in ch} and any(not net.now.get(e) for e,_ in ch)]
    for ch0 in todo:
        for _ in range(8):
            ch=ch0;c,own,cut=strung(ch,geo);S=cum(plane(c));K=[k for k in kinks_of(ch,geo) if own[k[3]] in bent and own[k[3]] not in skip and (own[k[3]],round(k[1])) not in lost]
            if not K:break
            kind,a,o,i,s0,s1=max(K,key=lambda k:k[1]);tag=(own[i],round(a));R=R or N05()
            lo,hi=max(0.0,s0-RETAKE_FAR),min(S[-1],s1+RETAKE_FAR);P=plane(c);kx=kx_(c[0][1]);at_=lambda z:(lambda q:(c[0][0]+q[0]/kx,c[0][1]+q[1]/KY))(at(P,S,z))
            calm=lambda t:not turn_backs(t,CALM) and not bulges(t)
            part=lambda x,y:[at_(x)]+[q for q,z in zip(c,S) if x+.5<z<y-.5]+[at_(y)]
            far0,far1=max(0.0,s0-1500),min(S[-1],s1+1500);names=R.names(part(far0,max(far0+1,s0-20)))|R.names(part(min(far1-1,s1+20),far1));mine_={z for l in net.ever[own[i]] for z in _names(net.lines[l])};names={x for x in names if _n02names(x[0])&mine_} or names
            new=None
            A=R.graph(names,c[i],2*RETAKE_FAR) if names else {}
            def straight():
                """앞뒤 자리를 곧게. 그 노선의 N05가 옆에 나란히 가야 한다"""
                if kind!='bulge' and not any(abs(S[k]-s0)<=2 for k in cut):return None
                Q=[(x,y) for x in [z for z in S if lo<=z<=s0-5][::-1][:4] for y in [z for z in S if s1+5<=z<=hi][:4] if y-x<=BULGE_LEN] if kind!='bulge' else [(s0,s1)]
                for x,y in sorted(Q,key=lambda t:t[1]-t[0]):
                    p,q=at_(x),at_(y);b=((q[0]-p[0])*kx,(q[1]-p[1])*KY);mid=((p[0]+q[0])/2,(p[1]+q[1])/2)
                    if not any(R.sec[j][0] in names or set(_n02names(R.sec[j][0][0]))&{z for l in net.ever[own[i]] for z in _names(net.lines[l])} for j in R.G.near(mid,150 if kind=='bulge' and o<=SMALL_BULGE else 80,b,12)):continue
                    if calm(part(max(0.0,x-60),x)[:-1]+[p,q]+part(y,min(S[-1],y+60))[1:]):return x,y,[p,q],'나란한 N05'
            new=straight() if kind=='bulge' and o<=SMALL_BULGE else None   # 작은 불룩함은 그 자리만 편다(馬堀（旧）: 사진으로 읽은 옛 선로를 N05로 덮지 않는다)
            same=False;cell=collections.defaultdict(list)
            for v in A:cell[math.floor(v[0]*4000),math.floor(v[1]*4000)].append(v)   # 약 23~28 m
            term={}   # 줄의 처음·끝 칸이 통째로 딴 길이면(門司–東本町: 화물선 자리) 그 역 점에서 원자료 선로를 시작한다
            for z,(e,d),j in ((0.0,ch[0],0),(S[-1],ch[-1],1)):
                n=net.ends[e][j if d==1 else 1-j];D=net.pos.get(n)   # 그린 점은 틀린 선 위로 옮겨져 있으므로 역 좌표를 쓴다
                if D and not net.now.get(e) and not any(x!=e and net.ever[x]&net.ever[e] for x,_ in net.at[n]):term[z]=D
            def spot(zs,near):
                for z in zs:
                    if z in term:
                        v=min(A,key=lambda v:gap(v,term[z]))
                        if gap(v,at_(z))>40 and gap(v,term[z])<=RETAKE_NEAR[1]:term[z]=v;yield z,v,0.0;continue
                    p=at_(z);X,Y=math.floor(p[0]*4000),math.floor(p[1]*4000);v=min((v for i in (-1,0,1) for j in (-1,0,1) for v in cell.get((X+i,Y+j),())),key=lambda v:gap(v,p),default=None)
                    if v and gap(v,p)<=near:yield z,v,gap(v,p)
            grid=lambda n:[*range(5,min(n,100),5),*range(100,n,20)]
            for near in RETAKE_NEAR if A and not new and not (kind=='bulge' and o<=SMALL_BULGE) else ():
                back=sorted({s0-z for z in grid(int(s0-lo))}|{lo},reverse=True);fore=sorted({s1+z for z in grid(int(hi-s1))}|{hi})
                B,F=[*spot(back,near)],[*spot(fore,near)];trees={}
                def path(u,v):
                    if u not in trees:trees[u]=tree(A,u,3*RETAKE_FAR)
                    pv,D=trees[u];w=[v]
                    if v not in D or u==v:return None
                    while w[-1]!=u:w.append(pv[w[-1]])
                    return simplify(w[::-1],.3)
                # 원자료도 같은 자리에서 똑같이 꺾이면 진짜다. 원자료가 두 번 넘게 되꺾이는데 우리 선이 질러가면 진짜 스위치백을 잃은 것이라 되살린다(東三原)
                x,y=(next(((z,v) for z,v,_ in Z if abs(z-s)>=40),None) for Z,s in ((B,s0),(F,s1)))
                w=x and y and path(x[1],y[1])
                if w:
                    mine=part(x[0],y[0]);l,k=sum(map(gap,w,w[1:])),sum(map(gap,mine,mine[1:]))
                    # 갈림에서 140° 넘게 되돌아가는 길은 때가 다른 두 선을 이은 것이라 진짜가 아니다(西15丁目: 1973년 뒤의 모퉁이와 그 앞의 곧은 선)
                    fake=any(any(len(A[v])>2 for v in A if gap(v,q)<4) for _,q,_ in turn_backs(w,140))
                    if not fake and l>=.85*k and max(abs(project(w,q)[0]) for q in dense(mine,5.0))<=RETAKE_NEAR[0]+2:same=True;break
                    if l>1.3*k and len(turn_backs(w,140))>=2:new=(x[0],y[0],blend(w,at_(x[0]),at_(y[0])),'N05');break
                # 가까운 짝부터. 다시 이은 길이 얌전해야 한다
                for x,u,y,v in sorted(((x,u,y,v) for x,u,g in B for y,v,h in F if y-x>=5*(g+h)),key=lambda t:t[2]-t[0]):   # 어긋남이 토막에 견주어 크면 모퉁이를 깎는 셈이다
                    if (w:=path(u,v)) is None or sum(map(gap,w,w[1:]))>1.5*(y-x):continue
                    w=blend(w,u if x in term and gap(u,at_(x))>near else at_(x),v if y in term and gap(v,at_(y))>near else at_(y))
                    if calm((part(max(0.0,x-60),x)[:-1] if x>1 else [])+w+(part(y,min(S[-1],y+60))[1:] if y<S[-1]-1 else [])):new=(x,y,w,'N05');break
                if new:break
            if same:lost.add(tag);log(f'  그대로(원자료도 같음) {kind} {a:.0f}° {o:.0f} m {own[i]} {net.title(own[i])}');continue
            new=new or straight()
            if not new:lost.add(tag);log(f'  그대로 {kind} {a:.0f}° {o:.0f} m {own[i]} {net.title(own[i])} N05 {sorted(n for n,_ in names)}');continue
            x,y,w,how=new
            # 바뀌는 토막에 걸친 칸들과 그 이음 역
            head_,tail_=[0.0]+[S[k] for k in cut],[S[k] for k in cut]+[S[-1]];ks=[k for k in range(len(ch)) if head_[k]<y-.5 and tail_[k]>x+.5]
            es=[ch[k][0] for k in ks];J=[]
            for k in ks[:-1]:
                e,d=ch[k];n=net.ends[e][1 if d==1 else 0];D=dot(n,sorted(net.ever[e])[0]);q=project(w,D or c[i])[1]
                # 그 역에서 선로로 이어지는 다른 노선이 새 길에 닿는 자리도 이음 후보다. 이웃 칸이 없던 때에도 접속이 남아야 한다(万世橋 1907–1958, 外神田二丁目 本郷線)
                own_=net.ever[e]|net.ever[ch[k+1][0]];far_={o for x in LK.links.get(LK.grp[n],()) if own_&{x[1],x[2]} for o in x[1:3]}-own_;opt=[q]
                for l in sorted(far_):
                    hs=[h for h in LK.at[LK.grp[n]] if h in geo and l in net.ever[h]]
                    z=min(((max(3.0,abs(project(geo[h],p)[0])),gap(p,q),p) for h in hs for p in dense(w,2.0)),default=None)
                    if z and z[0]<=3 and 3<z[1]<=120:opt.append(z[2])
                J.append((n,opt))
            now=[k for k in ks if net.now.get(ch[k][0])]
            if now and (len(ks)!=2 or len(now)!=1):lost.add(tag);log(f'  그대로(지금 칸이 낌) {kind} {a:.0f}° {own[i]} {net.title(own[i])}');continue
            made={}
            if now:
                k=now[0];g=k==ks[0];cur=geo[ch[k][0]];W_=dense(w,5.0) if g else dense(w,5.0)[::-1]   # 지금 칸 쪽에서 나가는 차례
                z=max((z for z,q in enumerate(W_) if abs(project(cur,q)[0])<=RETAKE_NEAR[1]),default=None)
                if z is None:lost.add(tag);log(f'  그대로(지금 칸에서 멂) {own[i]}');continue
                X=project(cur,W_[z])[1];e,d=ch[ks[1] if g else ks[0]];rest=part(y,S[-1])[1:] if g else part(0,x)[:-1][::-1]
                stop=[q for q,h in zip(c,own) if h==e];t=W_[z:]+rest;t=between(t,t[0],stop[-1] if g else stop[0]) or t;t=shift_end(simplify(t,.3),X);t=t if g else t[::-1];made[e]=rounded(t[::d])
            else:
                def lay(J):
                    """이음 자리 J로 나눈 칸들. 이음이 서로 겹치면 None"""
                    z0,z1=head_[ks[0]],tail_[ks[-1]];made={}
                    seg_=(part(z0,x)[:-1] if x>z0+.5 else [])+w+(part(y,z1)[1:] if y<z1-.5 else []);marks=[seg_[0]]+[q for _,q in J]+[seg_[-1]];P_=plane(seg_);T=cum(P_)
                    pos=[0.0]+[_along(P_,plane([q],seg_[0])[0]) for q in marks[1:-1]]+[T[-1]]
                    if any(b-a<5 for a,b in zip(pos,pos[1:])):return None
                    kx2=kx_(seg_[0][1]);g_=lambda z:(lambda q:(round(seg_[0][0]+q[0]/kx2,6),round(seg_[0][1]+q[1]/KY,6)))(at(P_,T,z))
                    for k,u,v in zip(ks,pos,pos[1:]):e,d=ch[k];made[e]=rounded(([g_(u)]+[q for q,z in zip(seg_,T) if u+.5<z<v-.5]+[g_(v)])[::d])
                    # 그 역 이음에 함께 모여 있던 같은 노선의 다른 폐선 끝도 따라 옮긴다
                    for (n,_),u in zip(J,pos[1:-1]):
                        old=[geo[e][0 if net.ends[e][0]==n else -1] for e in es if n in net.ends[e]]
                        for h,j in net.at[n]:
                            if h not in made and h in geo and not net.now.get(h) and any(net.ever[h]&net.ever[e] for e in es) and any(gap(geo[h][j],q)<1 for q in old):made[h]=rounded(shift_end(geo[h][::1 if j==0 else -1],g_(u))[::1 if j==0 else -1])
                    return made
                best=None
                for pick in itertools.islice(itertools.product(*(o for _,o in J)),32):
                    v=lay([(n,q) for (n,_),q in zip(J,pick)])
                    if v is None:continue
                    # 끊기는 접속이 없는 것이 먼저고, 그 다음은 이어지는 노선들과 벌어진 틈의 합이 작은 자리다(外神田二丁目: 두 후보 다 전보다 낫지만 本郷線의 끝에 닿는 쪽은 하나다)
                    gs={LK.grp[n] for e in v for n in net.ends[e]};X={**geo,**v};b=(sum(len(severed(net,LK,ST,g,geo,X)) for g in gs),round(sum(max(0.0,z[0]-3) for g in gs for z in LK.worst(g,X).values())))
                    if best is None or b<best[0]:best=(b,v)
                    if b==(0,0):break
                if not best:lost.add(tag);log(f'  그대로(이음이 겹침) {own[i]} {net.title(own[i])}');continue
                made=best[1]
            for e,t in made.items():geo[e]=[tuple(q) for q in t];out[e]=(t,f'{net.title(e)}: '+('·'.join(net.name.get(n,n) for n,_ in J) or '칸 안쪽')+(f'에서 꺾여 나갔다 오던 토막({a:.0f}°)을 원자료 N05-24의 같은 노선 선로로 다시 이음' if how=='N05' else f'에서 옆으로 나갔다 오던 토막({a:.0f}°)을 앞뒤 선로대로 곧게 이음(원자료 N05-24의 이 노선도 나란히 곧음)'))
            if now:bent-={own[i]}   # 지금 칸의 선 중간에서 갈라져 나오므로 끝점을 이은 줄에는 꺾임이 남는다
            log(f'  {kind} {a:.0f}° {o:.0f} m {[net.name.get(n,n) for n,_ in J]} {how} {y-x:.0f} → {sum(map(gap,w,w[1:])):.0f} m {sorted(made)} {net.title(own[i])}')
    return out
def blend(w,p,q):
    """길 w의 두 끝을 p·q로 옮긴다. 어긋난 만큼 테이퍼를 둔다"""
    w=shift_end(w,p,20.0) if gap(w[0],p)>.3 else w;w=w[::-1];w=shift_end(w,q,20.0) if gap(w[0],q)>.3 else w;return w[::-1]
def reach(net,W,log,far=150.0):
    """N05는 노면전차 교차점의 접속 곡선을 노선 끝에 붙여 두는데, 처음 선형을 만들 때 역 점에서 잘렸다(金杉橋 古川線 → 金杉線 62 m). 같은 N05 노선의 선로만 따라가고, 상대 노선에 닿으면 멈춘다.
    N05 선로가 상대에 닿지 않으면 건드리지 않는다. 새 자리를 지어내지 않는다"""
    z=zipfile.ZipFile(os.path.join(ROOT,'data/imports/n05/N05-24_GML.zip'));sec=[];G=Grid()
    for f in json.loads(z.read('UTF-8/N05-24_RailroadSection2.geojson'))['features']:
        g=f['geometry']
        for c in (g['coordinates'] if g['type']=='MultiLineString' else [g['coordinates']]):G.add(len(sec),c);sec.append(((f['properties']['N05_002'],f['properties']['N05_003']),[tuple(q[:2]) for q in c]))
    K=Links(con('master.sqlite'));geo={e:g['coords'] for e,g in net.geo.items()};out={}
    for grp in sorted(K.links):
        tried=set()
        while True:
            hit=sorted((k,v) for k,v in K.worst(grp,geo).items() if v[0]>LINK_SPLIT and (k,v[1]) not in tried)
            if not hit:break
            (n,a,b),(v,day,one,two)=hit[0];tried.add(((n,a,b),day));best=None
            for mine,his in ((one,two),(two,one)):
                # 그날 그 역에서 끝나는 노선만(지나가는 노선의 선은 본선이다). 때에 따라 지금도 다니는 칸은 다른 규칙이 본다
                if len(mine)!=1 or net.now.get(mine[0]) or net.geo[mine[0]]['source']!='N05-24':continue   # 상대가 OSM이어도 적는 좌표는 N05 꼭짓점뿐이다
                e=mine[0];i=0 if K.grp[net.ends[e][0]]==grp else -1;c=[tuple(q) for q in (geo[e] if i==0 else geo[e][::-1])];s=cum(plane(c));back=lambda x:(lambda q:(c[0][0]+q[0]/kx_(c[0][1]),c[0][1]+q[1]/KY))(at(plane(c),s,min(x,s[-1])))
                names={sec[j][0] for j in G.near(c[0],N05_STICK)}&{sec[j][0] for j in G.near(back(60),6)};adj=collections.defaultdict(set)
                near={j for x in range(0,int(min(s[-1],60))+1,20) for j in G.near(back(x),far)}
                for j in near:
                    if sec[j][0] in names:
                        c_=dense(sec[j][1],2.5)   # 두 선이 꼭짓점 사이에서 엇갈리는 교차점도 찾는다
                        for u,w in zip(c_,c_[1:]):
                            u,w=((round(q[0],6),round(q[1],6)) for q in (u,w));adj[u].add(w);adj[w].add(u)
                Y=[[tuple(q) for q in geo[x]] for x in his];touch=lambda p:min(abs(project(y,p)[0]) for y in Y);D={};pv={}
                u=min(adj,key=lambda u:gap(u,c[0]),default=None)
                if u is None or gap(u,c[0])>N05_START:continue
                H=[(gap(u,c[0]),u,())]
                end=None
                while H:
                    d,u,p=heapq.heappop(H)
                    if u in D or d>N05_LONG*v:continue
                    D[u]=d;pv[u]=p;y=touch(u)
                    # 두 노선의 N05 꼭짓점이 우리 선에서는 줄어 몇 m 어긋날 수 있다. 정확히 닿는 점이 없으면 10 m 안의 가장 가까운 점까지다
                    if y<=N05_NEAR and (end is None or y<end[0]-1):end=(y,d,u)
                    if y<=1.5:break
                    for w in adj[u]:
                        # 제 칸 위로 되돌아가지 않는다
                        if w not in D and not (abs(project(c,w)[0])<=1.5 and gap(w,c[0])>N05_STICK):heapq.heappush(H,(d+gap(u,w),w,u))
                if end and (best is None or end[1]<best[0]):
                    t=[end[2]]
                    while pv[t[-1]]:t.append(pv[t[-1]])
                    # N05 꼭짓점이 우리 끝점보다 제 칸 안쪽이면 끝점은 버린다(3~5 m 되꺾임이 남지 않게)
                    x=_along(plane(c),plane([t[-1]],c[0])[0]);t=simplify(t,.2);best=(end[1],e,i,rounded(t+(_cut(c,x)[1:] if x>.5 else [q for q in c if gap(q,t[-1])>1])))
            if not best:log(f'  원자료도 닿지 않음 {net.name.get(n,n)} {net.name.get(a)} × {net.name.get(b)} {v:.0f} m {day}');continue
            d,e,i,t=best;t=t if i==0 else t[::-1];g2={**geo,e:t};w=K.worst(grp,g2).get((n,a,b),(0,))[0]
            if K.severed(grp,geo,g2):log(f'  건너뜀(다른 접속이 끊김) {net.name.get(n,n)} {e}');continue
            geo[e]=t;out[e]=(t,f'{net.title(e)}: {net.name.get(n,n)}의 역 점에서 잘렸던 접속 토막 {d:.0f} m를 N05 선로 그대로 되살려 {"·".join(sorted({net.name.get(x,x) for x in (a,b)}-{net.name.get(x,x) for x in net.ever[e]}))}에 닿게 함')
            log(f'  {net.name.get(n,n)} {net.name.get(a)} × {net.name.get(b)} {v:.0f} → {w:.1f} m {e} 토막 {d:.0f} m')
    return out
def close(net,W,log,least=1.0,far=90.0,far_moved=150.0):
    """옛 끝 틈: 폐선 칸의 끝이 같은 역·같은 노선·함께 있던 칸의 선에서 떨어져 있으면(그때 날짜로 보면 끊김) 그 선 위 가장 가까운 자리로 테이퍼를 두어 옮긴다.
    상대가 OSM 칸이면 OSM 칸 쪽을 옮긴다(OSM 좌표가 rail.pmtiles로 넘어가지 않게).
    옮긴 역의 옛 자리와 새 자리를 잇는 칸은 150 m까지 본다(高松（旧）–高松 135 m). 때가 달라 함께 있지 않던 같은 노선의 옛 칸끼리도 끝이 20 m 안이면 한 자리로 모은다(前原)"""
    moved={frozenset((r['old'],r['new'])) for r in json.load(open(os.path.join(ROOT,'data/overrides/moved.json'),encoding='utf-8')) if 'old' in r}
    geo={e:[tuple(q) for q in g['coords']] for e,g in net.geo.items()};out={};ends=[];osm=lambda e:net.geo[e]['source']=='osm';skip=excepted(net,'tile_gap_old')
    life={e:(f,t) for e,f,t in con('master.sqlite').execute("select edge_id,min(valid_from_lo),max(case when valid_to='ongoing' then '9999-12-31' else valid_to_hi end) from edge_life group by 1")}
    for n in sorted(net.at):
        for e,i in net.at[n]:
            if net.now.get(e) or e in skip:continue
            o=[(x,j) for x,j in net.at[n] if x!=e and net.ever[x]&net.ever[e] and life[x][0]<life[e][1] and life[e][0]<life[x][1]]
            q=min(((abs(project(geo[x],geo[e][i])[0]),x,j) for x,j in o),default=None)
            # 상대 칸이 이 칸의 선 중간에서 갈라져 나오면 이어진 것이다(spur가 남긴 접속 곡선)
            if not q or q[0]<least or any(abs(project(geo[e],geo[x][j])[0])<least for x,j in o):continue
            g,x,j=q
            if g>(far_moved if frozenset(net.ends[e]) in moved else far):log(f'  멂 {net.name.get(n,n)} {e} {net.title(e)} {g:.0f} m');continue
            # 옮길 칸과 그 끝, 기준 칸
            v,k,w=(e,i,x) if osm(e) or not osm(x) else (x,j,e)
            c=geo[v] if k==0 else geo[v][::-1];X=project(geo[w],c[0])[1];X=(round(X[0],6),round(X[1],6));t=shift_end(c,X)
            geo[v]=t if k==0 else t[::-1];out[v]=n
            if osm(v):ends.append(dict(edge=v,end='a' if k==0 else 'b',onto=w))
            log(f'  {net.name.get(n,n)} {v} {net.title(v)} {g:.0f} m → {w}')
    for n in sorted(net.at):
        P=[x for x in net.at[n] if not net.now.get(x[0]) and x[0] not in skip and not osm(x[0])];P.sort(key=lambda x:(x[0] not in out,x[0]))
        for k,(e,i) in enumerate(P):
            for x,j in P[:k]:
                g=gap(geo[e][i],geo[x][j])
                if net.ever[e]&net.ever[x] and least<=min(abs(project(geo[x],geo[e][i])[0]),abs(project(geo[e],geo[x][j])[0])) and g<=20:
                    c=geo[e] if i==0 else geo[e][::-1];t=shift_end(c,geo[x][j]);geo[e]=t if i==0 else t[::-1];out[e]=n;log(f'  {net.name.get(n,n)} {e} 끝을 {x} 끝으로 {g:.0f} m');break
    net.moved+=ends
    return {e:(rounded(geo[e]),f'{net.title(e)}: {net.name.get(n,n)} 쪽 끝을 그때 이어지던 같은 노선 칸의 선 위로 옮겨 틈을 없앰') for e,n in out.items()}
def moved_table(net,out):
    """ODbL 가드가 읽는 표(osm_moved_end.json): 옮긴 끝은 OSM이 아니라 상대 칸의 점이다. 관문이 되돌린 칸은 적지 않는다"""
    ends=[r for r in net.moved if r['edge'] in out]
    if not ends:return
    p=os.path.join(ROOT,'data/overrides/osm_moved_end.json');d=json.load(open(p,encoding='utf-8'));R={(r['edge'],r['end']):r for r in d['rows']};R.update({(r['edge'],r['end']):r for r in ends})
    with open(p,'w',encoding='utf-8') as f:f.write('{\n"설명": '+json.dumps(d['설명'],ensure_ascii=False)+',\n"rows": [\n'+',\n'.join(json.dumps(R[k]) for k in sorted(R))+'\n]\n}\n')
def dots(net):
    """(역, 노선) -> 지도에 서는 자리. 노선별 승강장, 없으면 승강장 묶음, 없으면 역 점(옮긴 역의 옛 노드는 제 점)"""
    m=con('master.sqlite');MP=MapPoints(m);own={(n,l):(x,y) for n,l,y,x in m.execute('select node_id,line_id,lat,lon from platform_line')}
    for n,l,y,x in m.execute('select node_id,line_id,lat,lon from station_platform'):own.setdefault((n,l),(x,y))
    site={n for (n,) in m.execute('select id from node where site is not null')};memo={}
    def dot(n,l):
        for k in ((n,l),(n,None)):
            if k in own:return own[k]
        if n not in memo:
            ns=[n] if n in site or n not in MP.grp else MP.groups[MP.grp[n]];y,x,_=MP.on_line(ns,*MP.pos[ns[0]]) if n in MP.pos else (None,None,0);memo[n]=(x,y) if x else None
        return memo[n]
    return dot
def split(net,W,log,least=100.0,side=40.0,near_=30.0):
    """칸 경계: 같은 자리에서 만나는 칸들의 경계가 역 점에서 선을 따라 least m 넘게 어긋나면 경계를 역 점의 투영점으로 옮긴다.
    역 점을 지나는 칸을 그 자리에서 자르고, 잘라 낸 토막을 반대쪽 칸들에 붙인다. 선 모양은 그대로이고 나누는 자리만 바뀐다.
    두 칸의 공식 거리(edge_km)가 옮긴 뒤에 더 잘 맞을 때만 옮긴다. 지금 경계가 공식 거리에 더 맞으면 어긋난 것은 경계가 아니라 역 좌표 쪽이다"""
    km=dict(con('master.sqlite').execute('select edge_id,m from edge_km where m is not null'));size=lambda c:sum(map(gap,c,c[1:]))
    dot=dots(net);out={};geo={e:[tuple(q) for q in g['coords']] for e,g in net.geo.items()};osm=lambda e:net.geo[e]['source']=='osm';skip=excepted(net,'split');K=Links(con('master.sqlite'))
    H=lambda e,i:geo[e] if i==0 else geo[e][::-1]
    for n in sorted(net.at):
        todo=[x for x in net.at[n] if x[0] not in skip]
        while todo:
            P=H(*todo[0])[0];near=[x for x in todo if gap(H(*x)[0],P)<1];todo=[x for x in todo if x not in near]
            if len(near)<2:continue
            L=[]
            for e,i in near:
                D=dot(n,sorted(net.now.get(e) or net.ever[e])[0])
                q=D and project(H(e,i),D)
                if not q:continue
                T=plane(H(e,i));z=plane([q[1]],H(e,i)[0])[0];x=_along(T,z)
                if x>=near_ and abs(q[0])<=side:L.append((not net.now.get(e),abs(q[0]),e,i,x,q[1]))
            if not L:continue
            _,o,e0,i0,x0,Q=min(L);c0=H(e0,i0);A=plane(c0);Q=(round(Q[0],6),round(Q[1],6))
            if x0>cum(A)[-1]-least/2:log(f'  건너뜀(칸 끝) {net.name.get(n,n)} {e0} {x0:.0f}');continue
            head_=between(c0,c0[0],Q);new={};bad=None
            for e,i in near:
                c=H(e,i);w=overlap(c0,c)[0] if e!=e0 else 1e9
                if w>=x0-1:                                      # 역 점까지 함께 가는 칸: 자른다
                    q=project(c,Q)
                    if q[0] is None or abs(q[0])>3:bad=e;break
                    X=Q if abs(q[0])<.3 or not osm(e) else (round(q[1][0],6),round(q[1][1],6));t=[X]+between(c,q[1],c[-1])[1:]
                else:                                            # 반대쪽 칸: 토막을 앞에 붙인다
                    B=plane(c,c0[0]);s=cum(B);u=at(B,s,min(s[-1],30));v=at(A,cum(A),min(x0,30));g=deg((-u[0],-u[1]),v)
                    if g>70 or osm(e0) and not osm(e):bad=(e,round(g));break
                    t=head_[::-1]+c[1:]
                new[(e,i)]=t
            if bad:log(f'  건너뜀 {net.name.get(n,n)} {e0} {x0:.0f} m {bad}');continue
            Q_=[(abs(size(t)-km[e]),abs(size(H(e,i))-km[e])) for (e,i),t in new.items() if e in km];d=(sum(b-a for a,b in Q_)/len(Q_)) if Q_ else 0
            # 그 역에 닿는 칸이 모두 경계 바깥에만 있어 역 점에서 40 m(지금 노선 30 m) 넘게 떨어진 노선이 있으면 공식 거리와 상관없이 옮긴다(塩尻（旧） 篠ノ井線 178 m)
            far=[l for l in sorted({l for x,_ in near for l in net.ever[x]}) for D in [dot(n,l)] if D for now in [any(l in net.now.get(x,()) for x,_ in net.at[n])]
                 if min(abs(project(H(x,j),D)[0]) for x,j in net.at[n] if l in (net.now if now else net.ever).get(x,()))>(30 if now else side)]
            if x0<least and (not far or o>15):continue
            if d<=5 and not far:log(f'  건너뜀(지금 경계가 공식 거리에 더 맞음) {net.name.get(n,n)} {e0} {x0:.0f} m {d:.0f}');continue
            # 잘리는 칸이 옛 경계에서 다른 노선에 닿아 있었으면, 토막을 넘겨받은 칸이 없던 때에는 접속이 끊긴다(門前仲町 月島線 1923–1930). 그 칸은 자르지 않는다
            for (e,i),t in sorted(new.items()):
                if size(t)<size(H(e,i)) and K.severed(K.grp[n],geo,{**geo,e:t if i==0 else t[::-1]}):new.pop((e,i));log(f'  자르지 않음(접속이 끊김) {net.name.get(n,n)} {e}')
            for (e,i),t in new.items():geo[e]=t if i==0 else t[::-1];out[e]=n
            log(f'  {net.name.get(n,n)} {x0:.0f} m 옆 {o:.0f} m {[(e,round(sum(map(gap,t,t[1:])))) for (e,_),t in new.items()]} {"현행" if net.now.get(e0) else "폐선"}')
    return {e:(rounded(geo[e]),f'{net.title(e)}: 칸 경계를 {net.name.get(n,n)}의 역 점 자리로 옮김(선 모양은 그대로)') for e,n in out.items()}
def _along(P,z):
    s=cum(P);b=min(((math.hypot(z[0]-a[0]-t*(c[0]-a[0]),z[1]-a[1]-t*(c[1]-a[1])),u+t*math.hypot(c[0]-a[0],c[1]-a[1])) for a,c,u in zip(P,P[1:],s) for t in [max(0,min(1,((z[0]-a[0])*(c[0]-a[0])+(z[1]-a[1])*(c[1]-a[1]))/(((c[0]-a[0])**2+(c[1]-a[1])**2) or 1)))]),default=(0,0));return b[1]
def chains(net):
    seq=collections.defaultdict(list)
    for r,k,e in con('master.sqlite').execute('select route_id,seq,edge_id from route_edge order by route_id,seq'):seq[r].append(e)
    return chains_(seq,{e:g['coords'] for e,g in net.geo.items()},net.ends)
STREET={'tram','trolley','bus'}   # 길모퉁이를 정말 90°로 도는 노선은 보지 않는다
def step(net,W,log,least=5.0):
    """90° 단의 두 모퉁이 가운데 하나를 없앤다: 단 한쪽 선을 어긋난 만큼 나란히 옮기고 멀어질수록 덜 옮긴다. 고칠 쪽은 더 긴 칸이고, OSM 선과 다른 선이 만나면 OSM 쪽이다"""
    typ=dict(con('master.sqlite').execute('select id,type from line'));out={};bad=set();geo={e:[tuple(q) for q in g['coords']] for e,g in net.geo.items()};skip=excepted(net,'source_step')
    for ch in chains(net):
        if any(e in skip for e,_ in ch):ch=[x for x in ch if x[0] not in skip]
        if not ch or any(typ.get(l) in STREET for l in net.ever[ch[0][0]]):continue
        for _ in range(12):
            c=[];own=[]
            for k,(e,d) in enumerate(ch):c+=geo[e][::d];own+=[k]*len(geo[e])
            h=next((h for h in side_steps(c,least) if h[3] not in bad),None)
            if not h:break
            i=c.index(h[3]);j=min(range(i+1,min(len(c),i+12)),key=lambda k:abs(gap(c[i],c[k])-h[0]));a,b=own[i],own[j]
            F=[c[k] for k in range(i+1) if own[k]==a];B=[c[k] for k in range(j,len(c)) if own[k]==b]
            la,lb=(sum(gap(u,v) for u,v in zip(K,K[1:])) for K in (F,B));osm=lambda k:net.geo[ch[k][0]]['source']=='osm'
            back=lb>=la if osm(a)==osm(b) else osm(b)
            if (lb if back else la)<30:bad.add(h[3]);log(f'  못 고침 {ch[a][0]} {net.title(ch[a][0])} {h} 앞 {la:.0f} 뒤 {lb:.0f} m');continue
            if back:B=shift_end(B,F[-1])
            else:F=shift_end(F[::-1],B[0])[::-1]
            new={a:F+B[1:]} if a==b else {a:F,b:B}
            for k,q in new.items():e,d=ch[k];geo[e]=q[::d];out[e]=1
            log(f'  {ch[b if back else a][0]} {net.title(ch[b if back else a][0])}: {h[0]} m 단({h[1]}°·{h[2]}°)을 비스듬히')
    out={e for e in out if rounded(geo[e])!=rounded(net.geo[e]['coords'])}
    return {e:(rounded(geo[e]),f'{net.title(e)}: 다른 원천을 이은 자리의 90° 단을 어긋남의 2.5배(100 m 이상) 길이로 비스듬히 이음') for e in out}
LINKS=os.path.join(ROOT,'data/overrides/track_branch.json')
class Rails:
    """지리원 선로 중심선의 그래프. 끝이 다른 조각의 안쪽에 닿은 곳(3 m)도 잇는다"""
    def __init__(s,R,p,r):
        kx=kx_(p[1]);s.adj=collections.defaultdict(set);L=[l for l in R.lines if any(abs((c[0]-p[0])*kx)<r and abs((c[1]-p[1])*KY)<r for c in l.c)];C=[[q for i,q in enumerate(l.c) if i in (0,len(l.c)-1) or gap(q,l.c[i-1])>1 and gap(q,l.c[-1])>1] for l in L]   # 타일 경계의 0.1 m 토막은 방향을 흐린다
        g=Grid()
        for i,c in enumerate(C):g.add(i,c)
        ins=collections.defaultdict(list)
        for i,c in enumerate(C):
            for e,o in ((c[0],c[1]),(c[-1],c[-2])):
                b=((o[0]-e[0])*kx,(o[1]-e[1])*KY)
                for k in g.near(e,3.0,b,30):
                    if k!=i and L[k].lv==L[i].lv and min(gap(e,x) for x in C[k])>.3:   # 층이 다르면 입체 교차다
                        q=project(C[k],e,b,30)
                        if q:ins[k].append((q[1],e))
        for i,c in enumerate(C):
            P=plane(c,p);v=[(z,q) for z,q in zip(cum(P),c)]
            for q,e in ins[i]:
                t=min(range(len(c)-1),key=lambda j:seg(plane([q],p)[0],P[j],P[j+1]));v.append((v[t][0]+gap(c[t],q),e))
            v=[q for _,q in sorted(v)]
            for a,b in zip(v,v[1:]):
                a,b=_q6(a),_q6(b)
                if a!=b:s.adj[a].add(b);s.adj[b].add(a)
    def path(s,A,B,far=2500.0,start=12.0,turn=40.0):
        """선 A의 앞 끝에서 떠나 선 B(들) 위로 매끄럽게(꺾임 turn도 안) 올라타는 가장 짧은 길"""
        S=[v for v in s.adj if gap(v,A[0])<=start or gap(v,A[0])<=900 and abs(project(A,v)[0])<=.5];h=[(gap(v,A[0]),v,()) for v in S];D={(v,()):d for d,v,_ in h};pv={};heapq.heapify(h)
        while h:
            d,v,u=heapq.heappop(h)
            if d>D[(v,u)] or d>far:continue
            if u:
                b=((v[0]-u[0])*kx_(v[1]),(v[1]-u[1])*KY)
                for c in B:
                    q=project(c,v,b,20)
                    if q and abs(q[0])<=3:
                        o=[v];k=(v,u)
                        while k in pv:k=pv[k];o.append(k[0])
                        return d,o[::-1]+[q[1]]
            for w in s.adj[v]:
                if w==u:continue
                if u and deg(((v[0]-u[0])*kx_(v[1]),(v[1]-u[1])*KY),((w[0]-v[0])*kx_(v[1]),(w[1]-v[1])*KY))>turn:continue
                n=d+gap(v,w)
                if n<D.get((w,v),1e18):D[(w,v)]=n;pv[(w,v)]=(v,u);heapq.heappush(h,(n,w,v))
        return None
def _q6(c):return (round(c[0],7),round(c[1],7))
def links(net,W,log,least=40.0,far=2500.0):
    """선로가 이어지는 두 노선의 승강장이 떨어진 역에서, 지리원 선로를 따라 두 선을 잇는 연결 가지를 찾아 track_branch.json에 적는다.
    40 m 안쪽의 틈은 접속 토막이 틈의 2.5배 안일 때만 잇는다(姫路 播但線 × 姫新線 21 m: 두 승강장 선로가 한 줄로 마주 본다). 더 길면 승강장이 나란한 역이라 떨어져 보이는 것이 맞다"""
    m=con('master.sqlite');A=json.load(open(os.path.join(BUILD,'map_audit.json'),encoding='utf-8'))['link_gap'];grp=dict(m.execute('select id,group_id from node'));mem=collections.defaultdict(set);rows=[]
    for n,g in grp.items():mem[g].add(n)
    for k,(r,d,c) in sorted(A.items(),key=lambda x:-x[1][0]):
        if not c or r<=LINK_SPLIT:continue
        g,l1,l2=k.split('|');best=None;ns=mem[g]
        side=lambda l:[(e,i,n) for n in ns for e,i in net.at[n] if l in net.now.get(e,()) and net.geo[e]['source']!='osm']
        for x,y in ((l1,l2),(l2,l1)):
            B=[[tuple(q) for q in net.geo[e]['coords']] for e,_,_ in side(y)]
            if not B:continue
            for e,i,n in side(x):
                H=head(net,e,i);q=Rails(W.R,H[0],2500 if r>=least else 400).path(H,B)
                # 되돌아 제 선을 타고 가는 길은 연결 가지가 아니다: 제 선 위 토막을 뺀 길이로 고른다
                if q and (best is None or q[0]<best[0]):best=(q[0],e,n,q[1],x,y)
        log(f'  {net.name.get(sorted(ns)[0])} {net.name.get(l1)} × {net.name.get(l2)} 원본 {r} m → '+(f'{best[1]} 끝에서 {best[0]:.0f} m' if best else '없음'))
        if best and best[0]<far and (r>=least or sum(map(gap,c:=tail(net,best,[[tuple(q) for q in net.geo[e]['coords']] for e,_,_ in side(best[5])]),c[1:]))<=N05_LONG*r):rows.append((r,best,tail(net,best) if r>=least else c))
    d=json.load(open(LINKS,encoding='utf-8'));d['rows']=[r for r in d['rows'] if r.get('hand') or r.get('rule')=='bridge']
    for r,(_,e,n,_,x,y),c in rows:
        d['rows'].append(dict(edge=e,node=n,lines=[x,y],_what=f'{net.name.get(n)} {net.name.get(x)} → {net.name.get(y)}',source='GSI-RailCL-2026-12-14',coords=rounded(simplify(c,.2)),why=('선로가 이어지는 두 노선의 승강장이 40 m 넘게 떨어진 역.' if r>=least else f'선로가 이어지는 두 노선의 끝이 {r:.0f} m 떨어진 역.')+' 지리원 선로 중심선에서 두 선을 잇는 선로를 그대로 옮김'))
    if '--apply' in sys.argv:
        save_links(d)
    return {}
def tail(net,b,to=()):
    """links가 찾은 길에서 이미 제 선 위인 앞 토막을 뺀 것. 첫 점은 제 선 위, 끝 점은 상대 선 위다. to를 주면 상대 선(들)에 처음 닿는 데서 멈춘다(길은 지리원 조각의 끝점에서만 상대를 알아본다)"""
    own=[tuple(q) for q in net.geo[b[1]]['coords']];c=b[3];c=c[max([i for i,q in enumerate(c) if abs(project(own,q)[0])<=1.5] or [0]):]
    if to:
        D=dense(c,1.0);k=next((i for i,q in enumerate(D) if i and min(abs(project(y,q)[0]) for y in to)<=1.0),None)
        if k:c=D[:k]+[min((project(y,D[k]) for y in to),key=lambda x:abs(x[0]))[1]]
    return c
def save_links(d):
    with open(LINKS,'w',encoding='utf-8') as f:f.write('{\n"설명": '+json.dumps(d['설명'],ensure_ascii=False)+',\n"rows": [\n'+',\n'.join(json.dumps(r,ensure_ascii=False) for r in d['rows'])+'\n]\n}\n')
def bridge(net,W,log,far=150.0,meet=1.5):
    """선로로 이어지던 두 노선 사이를 지금은(또는 다른 때에는) 셋째 칸이 메우는데 그 칸이 없던 날에는 비는 접속(はりまや橋 桟橋線 × 後免線 1908–1928, 住吉 2016–)을 연결 가지로 잇는다.
    원자료로도, 이미 그린 선(build/map_lines.json. 가까운 끝은 그릴 때 이어 붙인다)으로도 벌어진 곳만 본다. N05에서 두 노선의 선로가 맞닿는(1.5 m 안) 곳만이고, 가지의 자리는 그 셋째 칸의 선을 그대로 쓴다. 그래서 셋째 칸이 있는 날에는 가지가 그 선 위에 겹쳐 새 선으로 보이지 않는다.
    닿는 점과 두 노선의 선 사이는 10 m 안일 때만 잇는다. 새 자리를 지어내지 않는다"""
    m=con('master.sqlite');d=json.load(open(LINKS,encoding='utf-8'));d['rows']=[r for r in d['rows'] if r.get('rule')!='bridge'];geo={e:[tuple(q) for q in g['coords']] for e,g in net.geo.items()};S=seats();R=N05();osm=lambda e:net.geo[e]['source']=='osm'
    size=lambda c:sum(map(gap,c,c[1:]));K=Links(m,d['rows']);tried=set();memo={};EG=Grid();drawn={e:[tuple(q) for q in c] for e,c in json.load(open(os.path.join(BUILD,'map_lines.json'),encoding='utf-8'))['lines'].items()}
    for e,c in geo.items():EG.add(e,c)
    def name_(e):
        if e not in memo:memo[e]=R.names(geo[e],20.0,.5)
        return memo[e]
    def official(one,two,p):
        """두 노선의 N05 선로가 p 둘레에서 맞닿는 거리"""
        A,B=({x for e in es for x in name_(e)} for es in (one,two));near=R.G.near(p,far);a,b=([R.sec[j][1] for j in near if R.sec[j][0] in N] for N in (A-B,B-A))
        return min((min(abs(project(y,q)[0]) for y in b) for x in a for q in dense(x,3.0) if gap(q,p)<=far),default=None) if a and b else None
    for g in sorted(K.links):
        far_={k for k,v in K.worst(g,drawn).items() if v[0]>LINK_SPLIT}
        while far_:
            hit=[(k,v) for k,v in sorted(K.worst(g,geo).items()) if k in far_ and v[0]>LINK_SPLIT and (k,v[1]) not in tried and not S.apart(g,*k[1:],v[0])]
            if not hit:break
            (n,a,b),(v,day,one,two)=hit[0];tried.add(((n,a,b),day));p0=net.pos[n];o=official(one,two,p0)
            what=f'{net.name.get(n,n)} {net.name.get(a,a)} × {net.name.get(b,b)} {v:.0f} m {day}'
            if o is None or o>meet:log(f'  N05에서도 맞닿지 않음 {what} {"자료 없음" if o is None else f"{o:.0f} m"}');continue
            best=None
            for f in sorted({f for f in EG.near(p0,far) if not osm(f)}):   # 그 자리를 지나는 칸이면 어느 역의 칸이든(はりまや橋는 紺屋町通에서 끝나는 駅前線 칸이 메운다)
                for X,Y in ((one,two),(two,one)):
                    for e in X:
                        if osm(e) or f==e:continue
                        # e의 끝에서 f로 갈아타 상대 노선에 닿는 데까지
                        z=min((0,-1),key=lambda i:gap(geo[e][i],p0));E_=geo[e][z];u=project(geo[f],E_)
                        if abs(u[0])>N05_NEAR or gap(E_,p0)>far:continue
                        D=[q for q in dense(geo[f],2.0) if gap(q,p0)<=far];w=min(((max(1.5,abs(project(geo[y],q)[0])),gap(q,E_),q,y) for q in D for y in Y),default=None)
                        if not w or w[0]>N05_NEAR:continue
                        t=between(geo[f],u[1],w[2]) or between(geo[f][::-1],u[1],w[2])
                        if not t:continue
                        t=[E_]+t[1 if gap(E_,t[0])<1 else 0:]+([project(geo[w[3]],w[2])[1]] if w[0]>1.5 else []);L=size(t)
                        if L<=min(far,N05_LONG*v+20) and (best is None or L<best[0]):best=(L,e,f,a if e in one else b,b if e in one else a,t)
            if not best:log(f'  이을 칸이 없음 {what} (N05 {o:.1f} m)');continue
            L,e,f,x,y,t=best
            row=dict(edge=e,node=n,lines=[x,y],_what=f'{net.name.get(n,n)} {net.name.get(x,x)} → {net.name.get(y,y)}',source=net.geo[f]['source'],coords=rounded(simplify(t,.2)),why=f'{day}에 {v:.0f} m 비던 접속. N05-24에서 두 노선의 선로가 맞닿고({o:.1f} m), 그 사이는 {net.title(f)} 칸의 선 그대로다',rule='bridge')
            K2=Links(m,d['rows']+[row]);w=K2.worst(g,geo).get((n,a,b),(0,))[0]
            if w>=v-1:log(f'  이어도 줄지 않음 {what} → {w:.0f} m {e} {f}')
            else:d['rows'].append(row);K=K2;log(f'  {what} → {w:.1f} m: {e} 끝에서 {f} 위로 {L:.0f} m')
    if '--apply' in sys.argv:save_links(d)
    return {}
def write(net,out,rule):
    """바뀐 칸을 그 칸이 든 파일에 되쓰고 까닭을 hand_rows.json에 남긴다"""
    where={}
    for d in (os.path.join(ROOT,'data/overrides/geometry'),SRC):   # 원본에 있는 칸은 원본이 앞선다 (lib.load)
        for f in sorted(os.listdir(d)):
            if f.endswith('.yaml'):
                for l in open(os.path.join(d,f),encoding='utf-8'):
                    if l.startswith('- {'):where[json.loads(l[2:])['edge']]=os.path.join(d,f)
    own=[];N5=os.path.join(SRC,'n05.yaml')
    for f in sorted({where[e] for e in out}):
        p=f;L=open(p,encoding='utf-8').read().split('\n')
        for i,l in enumerate(L):
            if l.startswith('- {'):
                r=json.loads(l[2:])
                if r['edge'] not in out:continue
                was={tuple(q) for q in r['coords']};r['coords']=out[r['edge']][0]
                # retake가 통째로 N05 선로로 바꾼 OSM 칸은 이제 OSM 자료가 아니다: 원천과 파일을 N05로 옮긴다(OSM 점이 하나라도 남으면 그대로 OSM이다)
                if rule=='retake' and r['source']=='osm' and p.startswith(SRC) and not any(tuple(q) in was for q in r['coords']):r['source']='N05-24';r.pop('match',None);own.append('- '+json.dumps(r,ensure_ascii=False));where[r['edge']]=N5;L[i]=None
                else:L[i]='- '+json.dumps(r,ensure_ascii=False)
        open(p,'w',encoding='utf-8').write('\n'.join(l for l in L if l is not None))
    if own:
        s=open(N5,encoding='utf-8').read();open(N5,'w',encoding='utf-8').write(s.rstrip('\n')+'\n'+'\n'.join(own)+'\n')
    p=os.path.join(ROOT,'data/source/provenance/hand_rows.json');t=open(p,encoding='utf-8').read()
    rows=[json.dumps(dict(module='geometry',op='replace',file=os.path.basename(where[e]),key=e,origin=f'선형 다시 맞춤({rule}) {TODAY}',why=out[e][1]),ensure_ascii=False) for e in sorted(out) if where[e].startswith(SRC)]
    # 같은 규칙으로 다시 고친 칸의 앞 근거는 지금 선형을 설명하지 않으므로 뺀다
    drop=set(out)
    def stale(l):
        if f'선형 다시 맞춤({rule})' not in l or '"module": "geometry"' not in l:return False
        r=json.loads(l.rstrip().rstrip(','));return r['key'] in drop and r['origin'].startswith(f'선형 다시 맞춤({rule})')
    t='\n'.join(l for l in t.split('\n') if not stale(l));k=t.rindex('\n]') if '\n]' in t else t.rindex(']')
    if rows:open(p,'w',encoding='utf-8').write(t[:k].rstrip(',')+',\n'+',\n'.join(rows)+t[k:])
def severed(net,K,S,g,old,new):
    """new가 끊는 접속. 두 노선의 승강장이 떨어진 만큼 벌어진 것은 뺀다: 남의 선로에 겹쳐 있던 칸을 옮기면 없던 접속이 풀린다"""
    lost=K.severed(g,old,new)
    if not lost:return lost
    w=K.worst(g,new);return [k for k in lost if not S.apart(g,*k[1:],w[k][0])]
def seats():return Seats(con('master.sqlite'),json.load(open(SITES,encoding='utf-8'))['lines'])
FOLLOW=30.0   # 폐선의 끝이 따라 옮길 수 있는 거리 m
def guard(net,out,log):
    """모든 규칙의 마지막 관문: 바뀐 선이 그날 이어지던(track_link) 두 노선을 3 m 넘게 더 벌리지 못하게 한다. 규칙마다 제 방식으로 접속을 지키지만 어느 규칙이든 놓친 끝이 여기를 지나가지 못한다.
    먼저 바뀐 선에 닿아 있던 폐선의 끝을 그 선 위로 테이퍼를 두어 따라 옮긴다(長野原草津口 長野原線, 敦賀 柳ヶ瀬線). 그래도 끊기면 그 역에 닿는 칸을 되돌리고, 한 칸만 되돌려 풀리면 그 칸만이다"""
    K=Links(con('master.sqlite'));S=seats();old={e:g['coords'] for e,g in net.geo.items()};out=dict(out);near=collections.defaultdict(set)
    for g,v in K.links.items():
        for x in v:
            for h in x[5]:near[h].add(g)
    osm=lambda e:net.geo[e]['source']=='osm';look=sorted({g for e in out for n in net.ends.get(e,()) for g in near.get(K.grp[n],())});again=True
    new=lambda skip=(),more={}:{**old,**{e:c for e,(c,_) in out.items() if e not in skip},**more}
    def follow(g,es,hs):
        for x in sorted({e for h in hs for e in K.at[h]}-set(out)):
            if net.now.get(x) or x not in net.geo:continue
            for i,n in zip((0,-1),net.ends[x]):
                if K.grp[n] not in hs:continue
                p=old[x][i];y=min((e for e in es if K.span[e][0]<K.span[x][1] and K.span[x][0]<K.span[e][1]),key=lambda e:abs(project(out[e][0],p)[0]),default=None)
                q=y and project(out[y][0],p)
                if not q or not 1<=abs(q[0])<=FOLLOW:continue
                # 같은 노선의 이웃 끝이 한 점에 모여 있으면 함께 옮긴다. 그 가운데 지금 칸이 있으면 옮기지 않는다
                mates=[(z,j) for z,j in net.at[n] if z!=x and net.ever[z]&net.ever[x] and gap(old[z][j],p)<1]
                if any(net.now.get(z) or z in out for z,_ in mates) or osm(y):continue   # 상대가 OSM이면 그 점을 다른 파일로 옮기는 셈이라(ODbL) 두지 않는다
                X=(round(q[1][0],6),round(q[1][1],6));turn=lambda z,j:rounded(shift_end([tuple(c) for c in old[z][::1 if j==0 else -1]],X)[::1 if j==0 else -1])
                more={z:turn(z,j) for z,j in [(x,i),*mates]}
                if len(severed(net,K,S,g,old,new(more=more)))<len(severed(net,K,S,g,old,new())):net.moved+=[dict(edge=z,end='a' if j==0 else 'b',onto=y) for z,j in [(x,i),*mates] if osm(z)];return more,y,n,abs(q[0])
    while again:
        again=False
        for g in look:
            lost=severed(net,K,S,g,old,new())
            if not lost:continue
            again=True;hs={h for x in K.links[g] for h in x[5]};es=sorted(e for e in out if hs&{K.grp[n] for n in net.ends[e]});f=follow(g,es,hs)
            if f:
                more,y,n,v=f;log(f'  따라 옮김 {net.name.get(n,n)} {sorted(more)} {v:.0f} m → {y}')
                for z,c in more.items():out[z]=(c,f'{net.title(z)}: {net.name.get(n,n)} 쪽 끝을 이어지던 {net.title(y)}의 고친 선 위로 따라 옮김')
                continue
            drop=next(([e] for e in es if not severed(net,K,S,g,old,new((e,)))),es)
            for e in drop:out.pop(e)
            log(f'  되돌림(접속이 끊김) {sorted({(net.name.get(n,n),net.name.get(a,a),net.name.get(b,b)) for n,a,b in lost})} {drop}')
    return out
def unmatched(net,n02):
    """지금 다니는데 공식 선형을 이름으로도 별칭 표(n02_alias.json)로도 못 찾은 노선. 남은 채로 재면 그 노선의 겹침이 「자료 없음」으로 조용히 통과한다"""
    return sorted(l for l in {l for e in net.now if e in net.geo for l in net.now[e]} if not n02.own(l)[0] and l not in n02.alias)
def main():
    a=[x for x in sys.argv[1:] if not x.startswith('-')]
    for r in a:
        net=Net();W=Walker(net,N02(net),gsi_match.RailCL(os.path.join(ROOT,'data/imports/gsi/optimal_bvmap-v1'))) if r in ('theft','apart','branch','shared','sites','links') else None
        if W and (u:=unmatched(net,W.n02)):raise SystemExit(f'공식 선형을 못 찾은 현행 노선(n02_alias.json에 짝이나 까닭을 적을 것): {u}')
        print('==',r,flush=True);out=guard(net,globals()[r](net,W,print),print);print(f'바뀔 칸 {len(out)}')
        if '--apply' in sys.argv:write(net,out,r);moved_table(net,out)
if __name__=='__main__':main()
