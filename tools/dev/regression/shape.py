# -*- coding: utf-8 -*-
# 선형 규칙 회귀(maprule)의 직접 재기. 그린 선과 점(build/map_lines.json)·공식 승강장(n02_station.json)을 이 파일의 셈으로 따로 잰다.
# 감사(tools/line_audit.py)와 함수를 나눠 쓰지 않는다: 감사의 문턱이나 셈이 느슨해지면 감사 결과만 읽는 사례는 함께 통과하기 때문이다
import math,collections
def _k(lat):return math.cos(math.radians(lat))*111320.0
def xy(p,o):return ((p[0]-o[0])*_k(o[1]),(p[1]-o[1])*110570.0)
def foot(p,line):
    """점 p(경도, 위도)에서 선까지 (m, 시작에서 간 m)"""
    best=(1e18,0.0);run=0.0;L=[xy(q,p) for q in line]
    for (ax,ay),(bx,by) in zip(L,L[1:]):
        dx,dy=bx-ax,by-ay;n=math.hypot(dx,dy)
        t=max(0.0,min(1.0,-(ax*dx+ay*dy)/(n*n))) if n else 0.0
        d=math.hypot(ax+t*dx,ay+t*dy)
        if d<best[0]:best=(d,run+t*n)
        run+=n
    if len(L)==1:best=(math.hypot(*L[0]),0.0)
    return best
def walk(line,step):
    """앞에서부터 step m마다의 점 [(간 m, 점)]"""
    out=[];run=0.0;want=0.0
    for a,b in zip(line,line[1:]):
        n=math.hypot(*xy(b,a))
        while n and want<=run+n:
            t=(want-run)/n;out.append((want,(a[0]+(b[0]-a[0])*t,a[1]+(b[1]-a[1])*t)));want+=step
        run+=n
    return out or [(0.0,tuple(line[0]))]
class Shapes:
    """lines: 칸 -> 그린 선, raw: 칸 -> 원본 선, dots: 역 -> [[노선 또는 None, 경도, 위도]…], ends: 칸 -> (앞, 뒤), of: 칸 -> 노선들, now: 칸 -> 지금 노선들, life: 칸 -> (처음, 끝), pairs: 계통에서 잇단 두 칸들,
    group: 역 -> 묶음, sites: (역, 노선) -> 공식 승강장 구간, allow: 규칙·역(또는 칸)·노선 -> 예외 표의 상한 m, share: 두 칸 -> 공용 선로 상한 m, share_line: 두 노선 -> 겹친 모든 칸을 더한 상한 m, street: 노면 노선의 칸, wide: 신칸센"""
    # branch: 두 노선을 잇는 연결 가지 [{edge, node, coords}]. 그 edge가 있던 날에 함께 그린다
    def __init__(s,**k):
        s.share_line={};s.sums={};s.branch=[];s.__dict__.update(k);s.at=collections.defaultdict(list)
        for e in sorted(s.lines):
            for n in dict.fromkeys(s.ends[e]):s.at[n].append(e)
    def from_(s,e,n):return s.lines[e] if s.ends[e][0]==n else s.lines[e][::-1]
    def cap(s,rule,key,line,base):return max(base,s.allow.get((rule,key,line),0),s.allow.get((rule,key,None),0))
    def spots(s,n,l):
        d=s.dots.get(n,[]);return [(x,y) for k,x,y in d if k==l] or [(x,y) for k,x,y in d if k is None] or [(x,y) for _,x,y in d]
    def dot_off_own(s,node=None,**_):
        out=[]
        for l in sorted({l for e in s.at[node] for l in s.of[e]}):
            es=[e for e in s.at[node] if l in s.of[e]];cur=[e for e in es if l in s.now.get(e,())];p=s.spots(node,l)
            if not p:continue
            v=min(foot(q,s.lines[e])[0] for q in p for e in cur or es)
            if v>s.cap('dot_off_own',node,l,60 if l in s.wide or any(x in s.wide for e in s.at[node] for x in s.of[e]) else 30 if cur else 40)+.5:out.append((l,round(v,1)))
        return out
    def branch_station(s,node=None,**_):
        out=[]
        for (n,l),c in s.sites.items():
            es=[e for e in s.at[node] if l in s.now.get(e,())] if n==node else []
            if es:
                v=min(foot(q,s.lines[e])[0] for _,q in walk(c,10) for e in es)
                if v>s.cap('official_site',node,l,60):out.append((l,round(v,1)))
        return out
    def end_leg(s,node=None,**_):
        """끝에서 원본 선까지 벌어진 거리만큼 되짚은 자리에서 이미 원본 선 위면, 비스듬히 이은 것이 아니라 꺾인 덧선이다"""
        out=[]
        for e in s.at[node]:
            if s.ends[e][0]==s.ends[e][1] or e not in s.raw:continue
            c=s.from_(e,node);v=foot(c[0],s.raw[e])[0]
            if v<3:continue
            W=walk(c,1.0);at=lambda z:min(W,key=lambda x:abs(x[0]-z))[1];q=at(v*1.2)
            if foot(q,s.raw[e])[0]>=v*.15:continue
            # 곧게 더 간 끝(역 점까지 늘인 것)은 덧선이 아니다. 끝 토막과 그 앞 30 m의 방향이 벌어진 것만
            (ax,ay),(bx,by)=xy(at(v*.8),c[0]),xy(at(v*1.2+30),q);cs=(ax*bx+ay*by)/((math.hypot(ax,ay)*math.hypot(bx,by)) or 1)
            if cs<math.cos(math.radians(40)):out.append((e,round(v,1)))
        return out
    def back_spur(s,node=None,**_):
        out=[]
        for a,b in s.pairs:
            if node not in s.ends.get(a,()) or node not in s.ends.get(b,()) or a not in s.lines or b not in s.lines:continue
            A,B=s.from_(a,node),s.from_(b,node);n=0
            for d,p in walk(A,1.0):
                if foot(p,B)[0]>1.5:break
                n=d
            if n>=min(walk(A,1.0)[-1][0],walk(B,1.0)[-1][0])-2:continue   # 짧은 쪽이 통째로 겹침: 같은 선로의 다른 칸
            if foot(A[0],B)[1]>n*.5 and foot(B[0],A)[1]>n*.5:continue   # 한 칸이 역을 지나 다음 칸 위로 곧게 더 간 것(네거리까지 남긴 끝). 되돌아온 선은 두 칸이 같은 자리에서 시작한다
            lim=s.cap('tile_back_old',node,None,5 if s.now.get(a) and s.now.get(b) else 12)
            # 갈라진 뒤에도 같은 쪽으로 나란히 가면 진짜 되돌이 운전이다
            u,v,o=(min(walk(x,1.0),key=lambda q:abs(q[0]-z))[1] for x,z in ((A,n+60),(B,n+60),(A,n)))
            (ux,uy),(vx,vy)=xy(u,o),xy(v,o);cs=(ux*vx+uy*vy)/((math.hypot(ux,uy)*math.hypot(vx,vy)) or 1)
            if n>lim and (n<10 or cs<math.cos(math.radians(80))):out.append((a,b,n))
        return out
    def source_step(s,edges=(),**_):
        """5 m마다의 진행 방향이 한쪽으로 55° 넘게 돌았다가 40 m 안에 반대로 그만큼 돌고, 그 앞뒤 선이 옆으로 4.5 m 이상 어긋난 곳"""
        def side(W,i,j):
            (ux,uy),(vx,vy)=xy(W[i],W[max(0,i-3)]),xy(W[min(len(W)-1,j)],W[i]);return abs(ux*vy-uy*vx)/(math.hypot(ux,uy) or 1)
        out=[]
        for e in edges:
            if e in s.street or e not in s.lines:continue
            W=[p for _,p in walk(s.lines[e],5.0)];H=[math.atan2(*xy(b,a)[::-1]) for a,b in zip(W,W[1:])]
            T=[(math.degrees(H[i+2]-H[i])+180)%360-180 for i in range(len(H)-2)]
            for i,t in enumerate(T):
                if abs(t)>=55 and i>2 and any(t*T[j]<0 and abs(T[j])>=55 and abs((math.degrees(H[min(len(H)-1,j+3)]-H[i-1])+180)%360-180)<40 and side(W,i,j+2)>=4.5 for j in range(i+1,min(len(T),i+9))):out.append((e,i*5));break
        return out
    def old_gap(s,node=None,**_):
        out=[]
        for e in s.at[node]:
            if s.now.get(e) or s.ends[e][0]==s.ends[e][1]:continue
            v=[min(foot(s.from_(e,node)[0],s.lines[x])[0],foot(s.from_(x,node)[0],s.lines[e])[0]) for x in s.at[node] if x!=e and s.of[x]&s.of[e] and s.life[x][0]<s.life[e][1] and s.life[e][0]<s.life[x][1]]
            if v and min(v)>s.cap('tile_gap_old',node,None,3)+.1:out.append((e,round(min(v),1)))
        return out
    def apart(s,x,y,m,lines=None):
        """두 칸의 선이 m m 안에 닿는가. 끝점이 아니라 선끼리 재므로 상대가 중간에서 갈라져 나와도 닿은 것이다"""
        L=lines or s.lines;return any(foot(p,L[b])[0]<=m for a,b in ((x,y),(y,x)) for _,p in [*walk(L[a],2.0),*((0,q) for q in L[a])])
    def link_days(s,node,a,b,m):
        """두 노선 a·b가 그 역 묶음에 함께 있던 날마다, 그날 있던 칸들만 m m 안의 이음으로 따라가 서로 닿지 않는 날들. 함께 있던 날이 없으면 None"""
        es=[e for n,g in s.group.items() if g==s.group.get(node) for e in s.at.get(n,()) if e in s.life]
        lines,life,of=dict(s.lines),dict(s.life),dict(s.of)
        for i,x in enumerate(s.branch):
            if s.group.get(x['node'])==s.group.get(node) and x['edge'] in s.life:k=f'가지{i}';lines[k]=x['coords'];life[k]=s.life[x['edge']];of[k]=set();es.append(k)
        days=sorted({d for e in es for d in life[e]});near={};out=[];met=False
        def touch(x,y):
            k=frozenset((x,y))
            if k not in near:near[k]=s.apart(x,y,m,lines)
            return near[k]
        for d in days:
            L=[e for e in es if life[e][0]<=d<life[e][1]];A={e for e in L if a in of[e]};B={e for e in L if b in of[e]}
            if not A or not B:continue
            met=True;q=list(A);seen=set(A)
            while q:
                x=q.pop();v={y for y in L if y not in seen and touch(x,y)};seen|=v;q+=v
            if not seen&B:out.append(d)
        return out if met else None
    def bend(s,node,x,y,arm=25.0):
        """역 node에서 만나는 두 칸을 이어 달릴 때 만나는 자리에서 꺾이는 각(°). 한 칸이 다른 칸의 선 중간에서 갈라져 나오면 그 갈림에서 잰다"""
        g=s.group.get(node);near=lambda e:s.lines[e] if s.group.get(s.ends[e][0])==g else s.lines[e][::-1]
        A,B=near(x),near(y);(da,sa),(db,sb)=foot(B[0],A),foot(A[0],B);u,v=(sa,0.0) if da<=db else (0.0,sb)
        at=lambda c,z:min(walk(c,1.0),key=lambda q:abs(q[0]-z))[1]
        p,q=xy(at(A,u+arm),at(A,u)),xy(at(B,v+arm),at(B,v));k=(p[0]*q[0]+p[1]*q[1])/((math.hypot(*p)*math.hypot(*q)) or 1)
        return 180-math.degrees(math.acos(max(-1.0,min(1.0,k))))
    def end_dot(s,e,node):
        """칸 e의 node 쪽 끝점에서 그 역의 점(그 칸의 노선 점이 있으면 그 점)까지 m"""
        c=s.from_(e,node);return min(math.hypot(*xy(c[0],q)) for l in s.of[e] for q in s.spots(node,l))
    def ends_apart(s,node,x,y):
        """역 node에서 두 칸의 원본 끝점 사이 m"""
        g=s.group.get(node);p,q=((s.raw[e][0] if s.group.get(s.ends[e][0])==g else s.raw[e][-1]) for e in (x,y));return math.hypot(*xy(p,q))
    def turns(s,line,arm):
        """2 m마다 앞뒤 arm m의 방향이 벌어진 각 [(간 m, °)]"""
        W=walk(line,1.0);out=[]
        for i in range(arm,len(W)-arm,2):
            (ax,ay),(bx,by)=xy(W[i][1],W[i-arm][1]),xy(W[i+arm][1],W[i][1]);k=(ax*bx+ay*by)/((math.hypot(ax,ay)*math.hypot(bx,by)) or 1)
            out.append((W[i][0],math.degrees(math.acos(max(-1.0,min(1.0,k))))))
        return out
    def hook(s,e,node,near=40.0):
        """칸 e의 node 쪽 끝에서 near m 안에 선이 가장 크게 꺾이는 각(°). 처음과 끝의 3 m는 방향을 재는 팔이다"""
        return max((a for z,a in s.turns(s.from_(e,node),3) if z<=near),default=0.0)
    def kink(s,ch):
        """역 차례대로 이은 칸들 ch에서 되꺾임(앞뒤 12 m가 100° 넘게 벌어짐)과 불룩함(200 m 안에서 5 m 넘게 나갔다 15° 안의 같은 방향으로 돌아오며 40° 넘게 꺾임) [(간 m, 값)]"""
        c=[]
        for e,n in ch:c+=[p for p in s.from_(e,n) if not c or tuple(p)!=tuple(c[-1])]
        T=s.turns(c,10);out=[(z,round(a)) for z,a in s.turns(c,12) if a>100];W=[p for _,p in walk(c,5.0)];n=len(W)
        ang=lambda u,v:math.degrees(math.acos(max(-1.0,min(1.0,(u[0]*v[0]+u[1]*v[1])/((math.hypot(*u)*math.hypot(*v)) or 1)))))
        for i in range(4,n-6):
            u=xy(W[i],W[i-4])
            for j in range(i+2,min(n-4,i+40)):
                v,w=xy(W[j],W[i]),xy(W[j+4],W[j])
                if ang(u,v)>15 or ang(v,w)>15 or ang(u,w)>15:continue
                o=max(foot(q,[W[i],W[j]])[0] for q in W[i+1:j])
                if o>5 and max((a for z,a in T if i*5<=z<=j*5),default=0)>40:out.append((i*5,round(o,1)));break
        return out
    def dot_overlap(s,node=None,**_):
        P=[(x,y) for _,x,y in s.dots.get(node,())]
        return [(n,round(math.hypot(*xy(q[1:],p)),1)) for p in P for n,v in s.dots.items() if s.group.get(n)!=s.group.get(node) and s.span.get(n) and s.span.get(node) and s.span[n][0]<s.span[node][1] and s.span[node][0]<s.span[n][1] for q in v if abs(q[2]-p[1])<1e-4 and math.hypot(*xy(q[1:],p))<=5]
    def dot_order(s,edges=(),**_):
        out=[]
        for e in edges:
            if e not in s.lines:continue
            v=[min((foot(p,s.lines[e]) for l in s.of[e] for p in s.spots(n,l)),default=(1e9,0)) for n in s.ends[e]]
            if max(v[0][0],v[1][0])<=40 and v[0][1]-v[1][1]>10:out.append((e,round(v[0][1]-v[1][1],1)))
        return out
    def over(s,e,of):
        """칸 e가 of의 칸마다 1.5 m 안에 겹쳐 놓인 길이 {칸: m}. 60 m 이상만"""
        W=walk(s.lines[e],10.0);box=lambda c:(min(p[0] for p in c)-1e-4,max(p[0] for p in c)+1e-4,min(p[1] for p in c)-1e-4,max(p[1] for p in c)+1e-4);x0,x1,y0,y1=box(s.lines[e]);out={}
        for x in of:
            a,b,c,d=box(s.lines[x])
            if b<x0 or a>x1 or d<y0 or c>y1:continue
            n=10*sum(foot(p,s.lines[x])[0]<1.5 for _,p in W)
            if n>=60:out[x]=n
        return out
    def line_over(s,k):
        """두 노선 k가 겹친 모든 칸을 더한 길이. 칸 짝마다 긴 쪽으로 센다"""
        if k not in s.sums:
            l,m=sorted(k);A,B=([e for e in sorted(s.lines) if x in s.now.get(e,()) and y not in s.now[e]] for x,y in ((l,m),(m,l)));v={}
            for X,Y in ((A,B),(B,A)):
                for e in X:
                    for x,n in s.over(e,Y).items():p=frozenset((e,x));v[p]=max(v.get(p,0),n)
            s.sums[k]=sum(v.values())
        return s.sums[k]
    def track_theft(s,edges=(),**_):
        out=[]
        for e in edges:
            if not s.now.get(e):continue
            for x,n in s.over(e,[x for x in sorted(s.lines) if x!=e and s.now.get(x) and not s.now[x]&s.now[e]]).items():
                k=frozenset((e,x));ks=[p for p in s.share_line if any(frozenset((a,b))==p for a in s.now[e] for b in s.now[x])]
                if k in s.share or not ks:
                    if n>s.share.get(k,0):out.append((e,x,n))
                else:out+=[(e,x,s.line_over(p)) for p in ks if s.line_over(p)>s.share_line[p]]
        return out
