# -*- coding: utf-8 -*-
# 칸의 경계를 역 점에 맞춘다 (gen_tiles가 선 끝을 잇기 앞에 부른다). DB·파일을 읽지 않는 순수 함수라 test_line_ends.py가 바로 시험한다.
# 선로 원천(N02)은 승강장 끝에서 칸이 갈리고 역 점은 승강장 가운데다. 그대로 그리면 한 칸은 역 점을 지나치고 이웃 칸은 그만큼 못 미친다. 두 칸을 함께 타면 보이지 않지만
# 갈라지는 노선으로 이어 타면 못 미친 칸과 역 점까지 온 갈래 사이가 빈다(泉佐野 南海本線 → 空港線 53.2 m).
# 지나친 칸을 역 점의 투영점에서 자르고, 잘라 낸 토막을 경계를 함께 쓰던 칸에 붙인다. 선로의 모양은 그대로고 어느 칸의 것인가만 바뀐다
import math
from line_audit import plane,cum,at,deg,dist,off_line,kx_,KY
REACH=600.0     # 역 점의 투영점을 찾는 거리. 이보다 멀리 지나친 끝은 다른 자리에 그린 역이다
REST=20.0       # 자르고 남아야 하는 길이
TIE=3.0         # 두 칸이 닿았다고 보는 거리 (선로 원천의 이음 틈)
TURN=100.0      # 토막을 붙인 자리가 이보다 크게 꺾이면 이어지는 선로가 아니라 되돌아가는 선로다
LEAST=3.0       # 이보다 작은 어긋남은 두지 않는다 (선 끝이 이미 역 점에 있다고 보는 gen_tiles.joined의 3 m와 같음)
COVER=1.5       # 잘라 낼 토막이 다른 칸에 덮였다고 보는 거리
LINK=3.0        # 이어 타는 두 칸의 틈 한도
ONE=1.0         # 원본에서 닿아 있던 같은 노선의 두 칸은 이 안에 남긴다 (check_geometry tile_gap과 같음. 鶴見: 2.1 m 벌어짐)
LINK_MAX=5.0    # 이어 탄 두 칸 사이에 회색이 보인다고 세는 틈 (감사 ride_gap)
AHEAD=60.0      # 셋째 칸을 따라 더 가는 토막은 가던 쪽에서 이만큼까지만 벗어난다. 모퉁이를 도는 토막은 본선과 겹쳐 되돌아온 선이 된다(四条大宮)
ROUND=1.5       # 셋째 칸을 지나 이어지는 길이 두 칸의 틈의 이 배를 넘으면 돌아가는 길이다
FAR,LOSS=100.0,3.0   # 원본부터 이만큼(FAR) 안에서 떨어진 승강장은 끊긴 것이 아니지만, 맞추면서 더(LOSS) 벌리지는 않는다
def foot(c,p,reach=REACH):
    """선 c의 앞 끝에서 reach m 안에서 p에 가장 가까운 자리 (간 거리 m, 옆 거리 m)"""
    P=plane(c,p);best=(1e18,0.0);s=0.0
    for a,b in zip(P,P[1:]):
        if s>reach:break
        ex,ey=b[0]-a[0],b[1]-a[1];l=ex*ex+ey*ey;t=0 if not l else max(0.0,min(1.0,-(a[0]*ex+a[1]*ey)/l))
        h=math.hypot(a[0]+t*ex,a[1]+t*ey)
        if h<best[0]-1e-9:best=(h,s+t*math.sqrt(l))
        s+=math.sqrt(l)
    return best[1],best[0]
def part(c,a,b):
    """선 c의 a~b m 토막 (새 두 끝은 소수 6자리)"""
    s=cum(plane(c));o=[]
    def p(x):
        for i in range(1,len(c)):
            if s[i]>=x or i==len(c)-1:
                l=s[i]-s[i-1];t=0 if not l else max(0.0,min(1.0,(x-s[i-1])/l));return [round(c[i-1][0]+(c[i][0]-c[i-1][0])*t,6),round(c[i-1][1]+(c[i][1]-c[i-1][1])*t,6)]
    o=[p(a)]+[list(c[i]) for i in range(len(c)) if a+.05<s[i]<b-.05]+[p(b)]
    return o if len(o)>2 or o[0]!=o[1] else o[:1]
def miss(c,q):
    """선 c의 앞 끝이 역 점 q에 못 미친(음수)·지나친(양수) 길이 m과 역 점이 선에서 옆으로 떨어진 거리 m"""
    s,h=foot(c,q)
    if s>.05:return s,h
    P=plane(c);u=at(P,cum(P),20.0);n=math.hypot(*u)
    if not n:return 0.0,h
    v=plane([q],c[0])[0];x=-(v[0]*u[0]+v[1]*u[1])/n
    return (-max(0.0,x),math.sqrt(max(0.0,h*h-max(0.0,x)**2)))
def near_m(a,b,reach=REACH):
    """두 선(둘 다 역에서 시작)의 역 둘레 가장 가까운 거리"""
    A,B=part(a,0,min(reach,cum(plane(a))[-1])),part(b,0,min(reach,cum(plane(b))[-1]))
    return min([off_line(p,b) for p in A]+[off_line(p,a) for p in B])
def along_m(c,s,step=1.0):
    """선 c의 앞에서 s m까지 step m마다 (간 m, [경도, 위도])"""
    P=plane(c);z=cum(P);n=max(1,int(math.ceil(s/step)));kx=kx_(c[0][1]);o=[]
    for k in range(n+1):x=s*k/n;p=at(P,z,x);o.append((x,(c[0][0]+p[0]/kx,c[0][1]+p[1]/KY)))
    return o
def bent(u,a,t):
    """칸 u의 끝에서 칸 a의 t m 자리로 이어 갈 때 꺾이는 각"""
    P,Q=plane(u),plane(a);s=cum(Q);p=at(P,cum(P),15.0);x,y=at(Q,s,t),at(Q,s,min(s[-1],t+15.0))
    return deg((-p[0],-p[1]),(y[0]-x[0],y[1]-x[1]))
def done(c,op):
    """seat가 정한 것 (앞에서 자를 m, 앞에 붙일 점들)을 선 c의 앞 끝에 적용한다"""
    s,x=op;return [list(p) for p in x]+([list(p) for p in c] if not s else part(c,s,cum(plane(c))[-1]))
def seat(cells,together,tied,same,free,now,linked=lambda a,b:False,during=lambda y,a,b:False):
    """한 역에 닿는 칸들의 경계를 역 점에 맞춘다.
    cells: 칸 -> (역에서 시작하는 선, 그 칸의 역 점 (경도, 위도)), together(a,b): 두 칸이 함께 있던 때가 있나, tied(a,b): 이어 타는 두 칸인가, same(a,b): 노선을 함께 하나, linked(a,b): 두 노선이 이 역에서 선로로 이어지나,
    during(y,a,b): a와 b가 함께 있던 동안 y도 내내 있었나,     free(a,b): b의 모양을 a의 선에서 가져와도 되나(ODbL: OSM 선을 보고 OSM 아닌 칸을 늘이거나 자르지 않는다), now: 지금 칸들. (칸 -> (앞에서 자를 m, 앞에 붙일 점들) (done이 적용한다), 자른 기록 [{edge, cut_m, to}], 다 자르지 못한 칸 [{edge, why, m}])"""
    line={e:[list(p) for p in c] for e,(c,_) in cells.items()};dot={e:q for e,(_,q) in cells.items()};size={e:cum(plane(c))[-1] for e,c in line.items()}
    raw=dict(line);off={e:miss(line[e],dot[e])[0] for e in line};log=[];stay=[];given={};do={}
    over=sorted((e for e in line if off[e]>LEAST),key=lambda e:(-off[e],e))
    # 1. 못 미친 칸은 경계를 함께 쓰는 지나친 칸의 선로를 따라 역 점까지 간다
    for u in sorted(e for e in line if off[e]<=LEAST):
        best=None
        for a in over:
            if a==u or not together(a,u) or not free(a,u) or not (same(a,u) or tied(a,u)) or size[a]-off[a]<REST:continue
            t,d=foot(raw[a],raw[u][0],off[a]+TIE)
            if d>TIE or off[a]-t<=LEAST or bent(raw[u],raw[a],t)>TURN:continue
            # 제 역 점까지만 간다. 상대가 더 멀리서 잘리면 아래에서 상대가 접속점까지 남는다(阪東橋: 제 점에 이미 닿은 久保山線이 羽衣町線 점까지 43 m 되돌아 나가지 않게)
            z=min(off[a],foot(raw[a],dot[u],off[a]+TIE)[0])
            if z-t<=LEAST:continue
            k=(not same(a,u),not tied(a,u),(a in now)!=(u in now),round(d,2),a)
            if best is None or k<best[0]:best=(k,a,t,z)
        if best:
            _,a,t,z=best;x=part(raw[a],t,z)[::-1];do[u]=(0,x if dist(x[-1],raw[u][0])>.05 else x[:-1])
            line[u]=done(raw[u],do[u]);given[u]=(a,z-t)
    # 2. 지나친 칸은 잘라 낼 토막이 다른 칸에 덮일 때만 자른다. 덮은 칸이 지금 없으면 지금 칸은 자르지 않는다
    for a in over:
        s=off[a];hold=None
        if size[a]-s<REST:stay.append(dict(edge=a,why='rest',m=round(s,1)));continue
        pts=part(raw[a],0,s)+[p for _,p in along_m(raw[a],s,10.0)]
        by=[x for x in line if x!=a and together(a,x) and free(x,a) and (a not in now or x in now)]
        if not by or any(min(off_line(p,line[x]) for x in by)>COVER for p in pts):stay.append(dict(edge=a,why='alone',m=round(s,1)));continue
        new=part(raw[a],s,size[a])
        # 이어 타는 칸이 떨어지면 그 접속점까지 남긴다
        for x in sorted(line):
            if x==a or not together(a,x) or not free(x,a) or not (tied(a,x) or same(a,x) or linked(a,x)):continue
            g=near_m(raw[a],raw[x]);z=ONE if g<=ONE and same(a,x) else max(LINK,g+LOSS if g>LINK else 0)
            if g>FAR or near_m(new,line[x])<=z:continue
            # 이어 타는 쌍이 아니라 노선끼리만 이어지면, 같은 노선의 다른 칸이 그 동안 내내 닿아 있으면 된다
            if not (tied(a,x) or same(a,x)) and any(y not in (a,x) and same(a,y) and during(y,a,x) and near_m(line[y],line[x])<=z for y in line):continue
            # 잘라 낼 토막에서 상대 칸에 닿는 자리 가운데 역 점에 가장 가까운 곳 (line_ends.cut_at_contact와 같은 잣대)
            v=[(off_line(p,line[x]),t) for t,p in along_m(raw[a],s)];lo=min(d for d,_ in v);t=max(t for d,t in v if d<=max(lo,min(lo+.5,LINK-.2) if g<=LINK else lo+.5))
            if t<s:s=t;new=part(raw[a],s,size[a]);hold=x
        if off[a]-s>LEAST:stay.append(dict(edge=a,why='link',m=round(off[a]-s,1),by=hold))
        if s>LEAST:do[a]=(s,[]);line[a]=new;log.append(dict(edge=a,cut_m=round(s,1),to=sorted(u for u,(b,_) in given.items() if b==a)))
    # 3. 이어 타는 두 칸 사이를 같은 노선의 셋째 칸이 짧게 메우면 그 토막까지 그린다. 역 점이 네거리에서 떨어진 정류장(十日市町, 烏丸今出川)은 열차가 역 점을 지나 네거리까지 가서 꺾는다
    grown=set()   # 한 칸은 한 번만 늘이고, 늘인 칸을 따라 다른 칸을 늘이지 않는다. 서로를 따라 늘이면 선이 되돌아온다
    for a in sorted(line):
        for x in sorted(line):
            if a>=x or not tied(a,x) or not together(a,x) or dist(line[a][0],line[x][0])<=LINK_MAX or min(off_line(line[a][0],line[x]),off_line(line[x][0],line[a]))<=LINK_MAX:continue
            g=near_m(line[a],line[x])
            if g<=LINK_MAX:continue
            best=None
            for u,w in ((a,x),(x,a)):
                if u in grown:continue
                for z in sorted(line):
                    if z in (a,x) or z in grown or not same(z,u) or not free(z,u) or not free(w,u) or not during(z,a,x) or (u in now and z not in now):continue
                    t,d=foot(raw[z],line[u][0])
                    if d>TIE:continue
                    v=[s for s,p in along_m(raw[z],min(REACH,size[z])) if off_line(p,line[w])<=LINK-1]
                    if not v:continue
                    e=min(v,key=lambda s:abs(s-t));l=abs(e-t)
                    if l<=.05 or l>g*ROUND+LINK_MAX or l>FAR*2:continue
                    y=part(raw[z],min(t,e),max(t,e));y=y if e<t else y[::-1]
                    # 가던 쪽으로 이어지는 토막만. 되돌아 나가는 토막은 열차가 그렇게 달리지 않는다
                    U=plane(line[u]);p=at(U,cum(U),15.0)
                    if deg((-p[0],-p[1]),plane([y[-1],y[0]])[1])>AHEAD:continue
                    k=(round(l,1),(u in now)!=(z in now),u,z)
                    if best is None or k<best[0]:best=(k,u,w,y,z)
            if best:
                (l,*_),u,w,y,z=best;s,o=do.get(u,(0,[]));do[u]=(s,y+o);line[u]=y+line[u];grown|={u,z};stay.append(dict(edge=u,why='link',m=l,by=w))
    return do,log,stay
def keep_rest(do,size):
    """한 매듭에 두 끝이 모두 든 칸의 두 자르기를 함께 본다. seat는 끝마다 REST를 남기지만 둘을 더하면 칸이 사라질 수 있다. 남는 길이가 REST보다 짧으면 더 긴 쪽을 무른다.
    do: (칸, 노드) -> (앞에서 자를 m, 앞에 붙일 점들), size: 칸 -> 길이 m. do를 고치고 무른 것 [((칸, 노드), m)]을 돌려준다"""
    by={};back=[]
    for k in sorted(do):
        if do[k][0]>0:by.setdefault(k[0],[]).append(k)
    for e,ks in sorted(by.items()):
        if len(ks)==2 and size[e]-sum(do[k][0] for k in ks)<REST:
            k=max(ks,key=lambda k:(do[k][0],k));back.append((k,do.pop(k)[0]))
    return back
def seat_all(shape,ends,grp,rides,dot,together,same,free,now,linked,during):
    """전국의 칸 경계를 역 점에 맞춘 새 선 (칸 -> 선, 역마다의 기록, 역마다 자르지 못한 칸). 역 노드마다 그 노드의 칸과, 이름이 갈린 같은 역의 다른 노드에서 이어 타는 칸을 함께 본다.
    shape: 칸 -> 선(앞 노드에서 뒤 노드로), dot(e, n, 선): 그 칸의 그 역 점 (경도, 위도) 또는 None"""
    out=dict(shape);at={};log=[];stay=[];ring=lambda e:ends[e][0]==ends[e][1]
    for e in sorted(shape):
        if not ring(e):
            for n in ends[e]:at.setdefault(n,[]).append(e)
    mate={}
    for a,b in rides:
        if a in shape and b in shape:mate.setdefault(a,set()).add(b);mate.setdefault(b,set()).add(a)
    # 이름이 갈린 같은 역의 두 노드(泉岳寺 都営·京急)는 이어 타는 칸이 있으면 한데 본다. 따로 보면 한쪽 노드에서 자른 끝이 다른 노드의 칸을 끊는다
    root={n:n for n in at}
    def top(n):
        while root[n]!=n:n=root[n]
        return n
    for a in sorted(mate):
        for b in sorted(mate[a]):
            for n in ends[a]:
                for y in ends[b]:
                    if n!=y and n not in ends[b] and y not in ends[a] and grp[n]==grp[y]:root[max(top(n),top(y))]=min(top(n),top(y))
    knot={}
    for n in sorted(at):knot.setdefault(top(n),[]).append(n)
    # 한 칸의 두 끝이 한 매듭에 들면(옛 자리와 새 자리 사이 칸) 끝마다 따로 센다: 칸 이름 대신 (칸, 노드)
    pair=lambda f:lambda a,b:a[0]!=b[0] and f(a[0],b[0])
    tied=pair(lambda a,b:b in mate.get(a,()))
    for k in sorted(knot):
        cells={}
        for n in knot[k]:
            for e in at[n]:
                c=out[e] if ends[e][0]==n else out[e][::-1];q=dot(e,n,c)
                if q:cells[e,n]=(c,q)
        if len(cells)<2:continue
        new,l,s=seat(cells,pair(together),tied,pair(same),pair(free),{x for x in cells if x[0] in now},lambda a,b:a[0]!=b[0] and linked(a[0],b[0],grp[a[1]]),lambda y,a,b:during(y[0],a[0],b[0]))
        back=keep_rest(new,{e:cum(plane(out[e]))[-1] for e,_ in new})
        if back:
            gone={k for k,_ in back};l=[x for x in l if x['edge'] not in gone];s=[x for x in s if x['edge'] not in gone]+[dict(edge=k,why='rest',m=round(v,1)) for k,v in back]
        log+=[dict(x,node=x['edge'][1],edge=x['edge'][0],to=[y for y,_ in x['to']]) for x in l];stay+=[dict(x,node=x['edge'][1],edge=x['edge'][0],**({'by':x['by'][0]} if x.get('by') else {})) for x in s]
        for e,n in sorted(new):
            c=done(out[e] if ends[e][0]==n else out[e][::-1],new[e,n]);out[e]=c if ends[e][0]==n else c[::-1]
    return out,log,stay
def lost(source,seated,ends,grp,together,reach=700.0,step=25.0):
    """경계를 맞추면서 사라진 선로 [{edge, node, m, at}]. 자른 칸의 원천 선을 step m마다 짚어, 그 칸이나 두 끝 역에서 함께 있던 칸의 새 선에서 COVER+0.5 m 넘게 떨어진 곳을 센다"""
    by={};out=[]
    for e in seated:
        for n in set(ends[e]):by.setdefault(grp[n],[]).append(e)
    for e in sorted(source):
        if e not in seated:continue
        near=[seated[e]]+[seated[x] for x in sorted({x for n in ends[e] for x in by[grp[n]]}-{e}) if together(e,x)]
        for n,c in ((ends[e][0],source[e]),(ends[e][1],source[e][::-1])):
            for s,p in along_m(c,min(reach,cum(plane(c))[-1]),step):
                d=1e18
                for x in near:
                    d=min(d,off_line(p,x))
                    if d<=COVER+.5:break
                if d>COVER+.5:out.append(dict(edge=e,node=n,m=round(s,1),off_m=round(d,1)));break
    return out
def end_offsets(line,ends,dot,least=LEAST):
    """칸 끝마다 역 점까지 모자라거나(음수) 지나친(양수) 길이 [{edge, node, off_m, side_m}]. least m 안이면 두지 않는다. dot(e, n, 선)이 None인 끝은 견줄 점이 없다"""
    out=[]
    for e in sorted(line):
        if ends[e][0]==ends[e][1] or len(line[e])<2:continue
        for n,c in ((ends[e][0],line[e]),(ends[e][1],line[e][::-1])):
            q=dot(e,n,c)
            if not q:continue
            s,h=miss(c,q)
            if abs(s)>least:out.append(dict(edge=e,node=n,off_m=round(s,1),side_m=round(h,1)))
    return out
def ride_gaps(line,source,ends,grp,rides,together,branch=(),least=LINK_MAX):
    """한 번에 이어 타는 두 칸을 그 두 칸만으로 잰 틈 [{node, edges, gap_m, raw_m, now}]. 셋째 칸이 그 사이에 있어도 이어 탄 선에는 회색 구멍이 보인다. raw_m은 원천 선형에서 두 칸이 떨어진 거리.
    두 노선을 잇는 연결 가지(track_branch)를 그리는 칸이면 가지까지 그 칸의 선이다"""
    out=[]
    for (a,b),(n,now) in sorted(rides.items()):
        if a not in line or b not in line or not together(a,b):continue
        # 그 노드에 닿는 끝이 먼저고, 없으면 같은 역 묶음의 끝이다. 두 끝이 한 묶음인 칸은 묶음만 보면 반대쪽 끝에서 잰다
        f=lambda X,e:X[e] if ends[e][0]==n or n not in ends[e] and grp[ends[e][0]]==grp[n] else X[e][::-1]
        g=near_m(f(line,a),f(line,b))
        if g>least:
            for x in branch:
                for u,v in ((a,b),(b,a)):
                    if x['edge']==u and grp[x['node']]==grp[n]:c=x['drawn'];g=min(g,max(off_line(c[0],line[u]),min(off_line(p,line[v]) for p in c)))
        if g>least:out.append(dict(node=n,edges=[a,b],gap_m=round(g,1),raw_m=round(near_m(f(source,a),f(source,b)),1),now=int(now)))
    return out
