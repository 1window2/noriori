# -*- coding: utf-8 -*-
# 그린 선의 모양을 재는 순수 함수 (DB·파일을 읽지 않는다. test_line_audit.py가 바로 시험한다)
import math
KY=110570.0
def kx_(lat):return math.cos(math.radians(lat))*111320.0
def plane(coords,o=None):
    """[[경도, 위도]…]를 o(경도, 위도) 둘레 m 좌표로"""
    o=o or coords[0];kx=kx_(o[1]);return [((c[0]-o[0])*kx,(c[1]-o[1])*KY) for c in coords]
def cum(P):
    s=[0.0]
    for a,b in zip(P,P[1:]):s.append(s[-1]+math.hypot(b[0]-a[0],b[1]-a[1]))
    return s
def at(P,s,x):
    """선 P를 따라 x m 간 점 (넘으면 끝)"""
    for i in range(1,len(P)):
        if s[i]>=x:
            l=s[i]-s[i-1];t=0 if not l else max(0.0,(x-s[i-1])/l)
            return (P[i-1][0]+(P[i][0]-P[i-1][0])*t,P[i-1][1]+(P[i][1]-P[i-1][1])*t)
    return P[-1]
def deg(u,v):
    n=math.hypot(*u)*math.hypot(*v)
    return math.degrees(math.acos(max(-1.0,min(1.0,(u[0]*v[0]+u[1]*v[1])/n)))) if n else 0.0
def seg(p,a,b):
    ex,ey=b[0]-a[0],b[1]-a[1];l=ex*ex+ey*ey
    t=0 if not l else max(0.0,min(1.0,((p[0]-a[0])*ex+(p[1]-a[1])*ey)/l))
    return math.hypot(p[0]-a[0]-t*ex,p[1]-a[1]-t*ey)
def off(p,P):return min(seg(p,a,b) for a,b in zip(P,P[1:])) if len(P)>1 else math.hypot(p[0]-P[0][0],p[1]-P[0][1])
LEG_WIN=(20.0,35.0,50.0)
def end_leg(coords,i=0):
    """선 끝 i(0 앞, -1 뒤)의 마지막 곧은 토막 (길이 m, 그 앞 진행 방향과 벌어진 각). 각은 20·35·50 m 창 가운데 가장 큰 값이다:
    창 하나로 재면 굽은 선 끝의 덧선이 문턱 바로 밑으로 비켜 간다(塚口 伊丹線)"""
    P=plane(coords if i==0 else coords[::-1]);s=cum(P);k=1
    while k<len(P)-1 and s[k]<.5:k+=1
    while k+1<len(P) and deg((P[k][0]-P[0][0],P[k][1]-P[0][1]),(P[k+1][0]-P[k][0],P[k+1][1]-P[k][1]))<8:k+=1
    if k>=len(P)-1 or s[-1]-s[k]<5:return s[k],0.0
    v=(P[0][0]-P[k][0],P[0][1]-P[k][1]);w=0.0
    for x in LEG_WIN:
        q=at(P,s,s[k]+x);w=max(w,deg(v,(P[k][0]-q[0],P[k][1]-q[1])))
    return s[k],w
def overlap(a,b,tol=3.0,reach=600.0,step=1.0):
    """한 점에서 나가는 두 선이 tol m 안으로 겹쳐 가는 길이 (m)와 겹친 끝까지의 두 선 진행 방향이 벌어진 각(180 = 완전히 되돌아감)"""
    A=plane(a);B=plane(b,a[0]);s=cum(A);t=cum(B)
    if s[-1]>t[-1]:A,B,s,t=B,A,t,s
    # 상대 선은 겹친 길이 둘레만 본다
    x=0.0;ok=0.0
    while x<=min(s[-1],reach):
        if off(at(A,s,x),B)>tol:break
        ok=x;x+=step
    if ok<=0:return 0.0,0.0
    r=max(3.0,min(ok,10.0));u=at(A,s,r);v=at(B,t,r)
    o=((A[0][0]+B[0][0])/2,(A[0][1]+B[0][1])/2)
    return ok,180.0-deg((u[0]-o[0],u[1]-o[1]),(v[0]-o[0],v[1]-o[1]))
STEP_WIDE=40.0
def side_steps(coords,lo=5.0,hi=100.0,turn=45.0,wide=60.0,arm=15.0):
    """옆으로 튀는 단: 짧은 토막(lo~hi m) 하나를 사이에 두고 서로 반대로 꺾여(양쪽 모두 turn도 넘게) 앞뒤가 다시 나란한 곳 [(어긋남 m, 앞 각, 뒤 각, 자리)].
    40 m를 넘는 토막은 산악 노선의 진짜 굽이가 45~59°로 잡히므로 wide도를 넘을 때만 단으로 본다"""
    P=plane(coords);s=cum(P);out=[];n=len(P)
    def head(i,j,sg):
        """i에서 sg 쪽으로 arm m 간 점까지의 방향"""
        q=at(P,s,max(0.0,s[i]-arm)) if sg<0 else at(P,s,min(s[-1],s[i]+arm))
        return (P[i][0]-q[0],P[i][1]-q[1]) if sg<0 else (q[0]-P[i][0],q[1]-P[i][1])
    i=1
    while i<n-1:
        if s[i]<5:i+=1;continue
        hit=None
        for j in range(i+1,n-1):
            l=math.hypot(P[j][0]-P[i][0],P[j][1]-P[i][1])
            if s[j]-s[i]>hi*1.3:break
            if l<lo or s[-1]-s[j]<5 or s[j]-s[i]>l*1.15:continue
            v=(P[j][0]-P[i][0],P[j][1]-P[i][1]);a=head(i,j,-1);b=head(j,i,1)
            sg=lambda u,w:math.copysign(deg(u,w),u[0]*w[1]-u[1]*w[0])
            x,y=sg(a,v),sg(v,b)
            if x*y<0 and min(abs(x),abs(y))>=(turn if l<=STEP_WIDE else wide) and deg(a,b)<75:hit=(round(l,1),round(x),round(y),tuple(coords[i]),j)
        if hit:out.append(hit[:4]);i=hit[4]
        i+=1
    return out
class Grid:
    """선분 격자(경위도 1/400도 칸). near(p, r): p에서 r m 안에 드는 선의 {열쇠: 거리}. b를 주면 b와 tol도 안으로 나란한 선분만"""
    S=400
    def __init__(self):self.G={}
    def add(self,k,c):
        for a,b in zip(c,c[1:]):
            if a[0]==b[0] and a[1]==b[1]:continue
            for x in range(math.floor(min(a[0],b[0])*self.S),math.floor(max(a[0],b[0])*self.S)+1):
                for y in range(math.floor(min(a[1],b[1])*self.S),math.floor(max(a[1],b[1])*self.S)+1):self.G.setdefault((x,y),[]).append((k,a,b))
    def near(self,p,r,b=None,tol=15):
        kx=kx_(p[1]);X,Y=p[0]*self.S,p[1]*self.S;w=r/kx*self.S;h=r/KY*self.S;out={}
        for x in range(math.floor(X-w),math.floor(X+w)+1):
            for y in range(math.floor(Y-h),math.floor(Y+h)+1):
                for k,u,v in self.G.get((x,y),()):
                    A=((u[0]-p[0])*kx,(u[1]-p[1])*KY);B=((v[0]-p[0])*kx,(v[1]-p[1])*KY)
                    if b is not None:
                        d=deg((B[0]-A[0],B[1]-A[1]),b)
                        if min(d,180-d)>tol:continue
                    d=seg((0,0),A,B)
                    if d<=r and d<out.get(k,1e9):out[k]=d
        return out
def samples(c,step=10.0):
    """선을 따라 step m마다 (간 거리, [경도, 위도], 진행 방향)"""
    P=plane(c);s=cum(P);kx=kx_(c[0][1]);x=step/2;o=[];i=1
    def f(z):
        z=max(0.0,min(s[-1],z));j=i
        while j>1 and s[j-1]>z:j-=1
        while j<len(P)-1 and s[j]<z:j+=1
        l=s[j]-s[j-1];t=0 if not l else (z-s[j-1])/l
        return j,(P[j-1][0]+(P[j][0]-P[j-1][0])*t,P[j-1][1]+(P[j][1]-P[j-1][1])*t)
    while x<s[-1]:
        i,p=f(x);q=f(x+3)[1];r=f(x-3)[1]
        yield x,(c[0][0]+p[0]/kx,c[0][1]+p[1]/KY),(q[0]-r[0],q[1]-r[1]);x+=step
def simplify(c,tol=.4):
    """tol m 안에서 꼭짓점을 줄인다 (더글러스-포이커)"""
    if len(c)<3:return list(c)
    P=plane(c);keep={0,len(P)-1};st=[(0,len(P)-1)]
    while st:
        a,b=st.pop()
        if b-a<2:continue
        m,j=max((seg(P[i],P[a],P[b]),i) for i in range(a+1,b))
        if m>tol:keep.add(j);st+=[(a,j),(j,b)]
    return [c[i] for i in sorted(keep)]
STEP_K,STEP_MIN=2.5,100.0
def dense(c,step=10.0):
    o=[c[0]]
    for a,b in zip(c,c[1:]):
        n=max(1,int(math.hypot((a[0]-b[0])*kx_(a[1]),(a[1]-b[1])*KY)//step))
        o+=[(a[0]+(b[0]-a[0])*k/n,a[1]+(b[1]-a[1])*k/n) for k in range(1,n)]+[tuple(b)]
    return o
def shift_end(c,to,least=STEP_MIN):
    """선 c의 앞 끝을 to로 옮기고, 어긋남의 2.5배(least m 이상, 선 길이의 90 %까지) 안의 꼭짓점을 끝에서 먼 만큼 덜 옮긴다"""
    kx=kx_(to[1]);d=math.hypot((c[0][0]-to[0])*kx,(c[0][1]-to[1])*KY);s=cum(plane(c));T=min(max(least,STEP_K*d),.9*s[-1])
    k=next((i for i,x in enumerate(s) if x>=T),len(c)-1);D=dense(c[:k+1]);s=cum(plane(D));vx,vy=to[0]-c[0][0],to[1]-c[0][1]
    return simplify([(p[0]+vx*max(0,1-x/T),p[1]+vy*max(0,1-x/T)) for p,x in zip(D,s)],.2)+[tuple(q) for q in c[k+1:]]
def end_turn(out,i,q):
    """선 끝 out[i]에서 q(경도, 위도)로 잇는 이음이 선 끝 진행 방향과 벌어진 각. 20·35·50 m 창 가운데 가장 큰 값, 이음이 3 m 안이면 0"""
    P=plane(out if i==0 else out[::-1]);s=cum(P);v=plane([q],out[i])[0]
    if math.hypot(*v)<3.0 or s[-1]<5:return 0.0
    w=0.0
    for x in LEG_WIN:u=at(P,s,x);w=max(w,deg((-u[0],-u[1]),v))
    return w
# ---- 전국 상시 감사 (DESIGN §7.2 「선형 규칙 9개」). gen_tiles가 그린 선으로 재어 build/map_audit.json에 남기고 check_geometry가 실패로 본다 ----
def dist(a,b):return math.hypot((a[0]-b[0])*kx_(a[1]),(a[1]-b[1])*KY)
def off_line(p,c):return off((0.0,0.0),plane(c,p))
def along(c,p):
    """선 c 위 p의 투영점까지 간 거리와 옆 거리 (m)"""
    P=plane(c,p);s=cum(P);best=(1e18,0.0)
    for i,(a,b) in enumerate(zip(P,P[1:])):
        ex,ey=b[0]-a[0],b[1]-a[1];l=ex*ex+ey*ey;t=0 if not l else max(0.0,min(1.0,-(a[0]*ex+a[1]*ey)/l))
        best=min(best,(math.hypot(a[0]+t*ex,a[1]+t*ey),s[i]+t*math.sqrt(l)))
    return best[1],best[0]
def meet(a,b):return max(a[0] or '',b[0] or '')<min('9999-12-31' if x[1] in ('ongoing',None) else x[1] for x in (a,b))
# ① 선로 독점
SHARE_TOL,SHARE_DEG,SHARE_MIN=2.5,10,60
def shared_pairs(line,now,step=10.0):
    """함께 하는 노선이 없는 현행 두 칸이 2.5 m·10° 안에 겹쳐 놓인 길이 {(칸, 칸): m}. 60 m 이상만"""
    G=Grid();es=sorted(e for e in now if e in line)
    for e in es:G.add(e,line[e])
    out={}
    for e in es:
        n={}
        for _,p,b in samples(line[e],step):
            for x in G.near(p,SHARE_TOL,b,SHARE_DEG):
                if x!=e and not now[x]&now[e]:n[x]=n.get(x,0)+int(step)
        for x,v in n.items():
            if v>=SHARE_MIN:k=(min(e,x),max(e,x));out[k]=max(v,out.get(k,0))
    return out
def track_theft(line,now,table):
    """공용 선로 표(shared_track.json)에 없는 겹침·행의 상한(max_overlap_m)보다 길어진 겹침과, 표에 있으나 이제 겹치지 않는 행. 노선 쌍(lines) 행의 길이는 그 두 노선이 겹친 모든 칸의 합이다.
    표의 칸 차례는 따지지 않는다. 한 칸이 여러 노선의 것이면 맞는 노선 쌍마다 센다"""
    P=shared_pairs(line,now);L={frozenset(r['lines']):r.get('max_overlap_m',0) for r in table['lines']};T={tuple(sorted(r['edges'])):r.get('max_overlap_m',0) for r in table['edges']}
    pairs=lambda a,b:[k for k in dict.fromkeys(frozenset((x,y)) for x in sorted(now[a]) for y in sorted(now[b])) if k in L]
    out=[];sums={k:[0,None] for k in L}
    for (a,b),v in sorted(P.items()):
        ks=pairs(a,b)
        for k in ks:sums[k][0]+=v;sums[k][1]=sums[k][1] or (a,b)
        if not ks and v>T.get((a,b),0):out.append(dict(edge=a,other=b,m=v,**({'limit':T[(a,b)]} if (a,b) in T else {})))
    out+=[dict(edge=e[0],other=e[1],m=v,limit=L[k],lines=sorted(k)) for k,(v,e) in sorted(sums.items(),key=lambda x:sorted(x[0])) if v>L[k]]
    return out,[list(k) for k in sorted(T) if k not in P or pairs(*k)]+[sorted(k) for k,(v,_) in sorted(sums.items(),key=lambda x:sorted(x[0])) if not v]
# ② 가지 고르기
BRANCH_OFF=60.0
def branch_station(pos,line,at,now,live):
    """한 노선만 지나가는(칸 둘 이상) 지금 역의 공식 자리(역 좌표·승강장 점, 가까운 쪽)에서 그 노선 선까지 60 m를 넘는 곳. 여러 노선이 쓰는 역과 종착역은 승강장 자리가 따로라 dot_off_own이 본다"""
    out=[]
    for n in sorted(live):
        es=[e for e in at.get(n,()) if now.get(e)]
        if n not in pos or len(es)<2 or len({l for e in es for l in now[e]})!=1:continue
        v=min(off_line(p,line[e]) for p in pos[n] for e in es)
        if v>BRANCH_OFF:out.append(dict(node=n,line=min(now[es[0]]),off_m=round(v,1)))
    return out
# ②-2 점에 붙이기 전의 공식 자리. 여러 노선이 쓰는 역과 종착역까지 노선마다 본다
SITE_OFF=60.0
def official_site(sites,line,at,now,drawn,ends):
    """(역, 노선)의 공식 승강장 구간(n02_station.json, 우리 점·선과 따로 온 자리)에서 그 노선의 그린 선까지(side), 그 노선이 끝나는 역이면 그린 선 끝까지(end), 그 노선의 역 점까지(dot) 60 m를 넘는 곳.
    점은 이미 선에 붙인 것이라 dot_off_own만으로는 남의 가지를 탄 선, 역 앞에서 끝난 선을 못 본다. 한 노선이 지나가는 역의 dot은 선로를 따라 어긋난 역 좌표라(along) 따로 센다"""
    out=[]
    for (n,l),c in sorted(sites.items()):
        es=[e for e in at.get(n,()) if l in now.get(e,())]
        if not es:continue
        c=[tuple(p) for p in c];D=dense(c)
        v=dict(side=min(off_line(p,line[e]) for p in D for e in es))
        if len(es)==1 and ends[es[0]][0]!=ends[es[0]][1]:v['end']=off_line(line[es[0]][0 if ends[es[0]][0]==n else -1],c)
        ps=[p for k,p,_ in drawn.get(n,()) if k==l] or [p for k,p,_ in drawn.get(n,()) if k is None] or [p for _,p,_ in drawn.get(n,())]
        if ps:v['dot']=min(off_line((p[1],p[0]),c) for p in ps)
        # 선이 벗어난 것과 점이 어긋난 것이 함께면 선을 적는다: 점의 어긋남(along)은 막지 않으므로 그 이름으로 숨는다(初台·幡ヶ谷)
        k=max([x for x in ('side','end') if v.get(x,0)>SITE_OFF] or v,key=v.get)
        if k=='dot' and 'end' not in v and len({x for e in at[n] for x in now.get(e,())})==1:k='along'
        v['along']=v.get('dot',0)
        if v[k]>SITE_OFF:out.append(dict(node=n,line=l,off_m=round(v[k],1),kind=k))
    return out
# ③ 역 점이 제 선 위에 있나
DOT_GROUP=50.0   # 한 회사의 두 자리를 한 승강장 점으로 묶는 거리 (DESIGN §7.5). 컴파일(c4_write)의 묶기와 폐선 점의 한도가 이 값 하나를 쓴다: 묶어도 되는 거리면 그 점에서 제 선까지도 그만큼 떨어질 수 있다
DOT_OFF,DOT_OFF_SHARED,DOT_OFF_SHIN,DOT_OFF_OLD=15.0,30.0,60.0,DOT_GROUP
def dot_off_own(drawn,line,at,lines_of,now,live,shin=()):
    """역 점(노선별 승강장, 없으면 그 역의 점)에서 제 노선 선까지. 현행 15 m, 여러 노선이 한 점을 나눠 쓰는 역 30 m, 신칸센과 한 점을 나눠 쓰는 역 60 m, 폐선은 묶는 거리(50 m)"""
    out=[]
    for n in sorted(drawn):
        own={l for e in at.get(n,()) for l in lines_of[e]};spot={}
        for l in own:
            es=[e for e in at[n] if l in lines_of[e]];cur=[e for e in es if l in now.get(e,())] if n in live else []
            ps=[p for k,p,_ in drawn[n] if k==l] or [p for k,p,_ in drawn[n] if k is None] or [p for _,p,_ in drawn[n]]
            v,p=min((off_line((p[1],p[0]),line[e]),tuple(p)) for p in ps for e in cur or es);spot[l]=(v,p,bool(cur))
        for l in sorted(own):
            v,p,cur=spot[l];mates=[k for k in own if spot[k][1]==p and spot[k][2] and k!=l]
            lim=DOT_OFF_OLD if not cur else DOT_OFF_SHIN if mates and any(k in shin for k in mates+[l]) else DOT_OFF_SHARED if mates else DOT_OFF
            if v>lim:out.append(dict(node=n,line=l,off_m=round(v,1),current=int(cur)))
    return out
# ⑤ 칸 끝 덧선
LEG_LEAST,LEG_DEG,LEG_BACK=3.0,45.0,120.0
def end_legs(raw,line,ends):
    """원본에 없던 덧선이 45° 넘게 꺾여 닿는 끝. 120°까지는 원본 선에서 3 m 넘게 나간 끝이고 마지막 곧은 토막이 나간 거리와 같을 때만 덧선이다(더 길면 원래 선의 굽이, 짧으면 휘게 이은 끝).
    120°를 넘으면 제 선 위로 되돌아온 다리라 옆 거리는 짧다. 원본 끝에서 3 m 넘게 옮겨 간 끝이 원본에 없던 되꺾임으로 닿으면 덧선이다"""
    out=[]
    for e in sorted(line):
        if ends[e][0]==ends[e][1] or len(line[e])<2:continue
        for i in (0,-1):
            v=off_line(line[e][i],raw[e])
            l,a=end_leg(line[e],i)
            if a>LEG_BACK:
                if l>=LEG_LEAST and dist(line[e][i],raw[e][i])>=LEG_LEAST and end_leg(raw[e],i)[1]<=LEG_BACK:out.append(dict(edge=e,node=ends[e][i],leg_m=round(l,1),deg=round(a),off_m=round(v,1)))
                continue
            if v<LEG_LEAST:continue
            if l>=LEG_LEAST and a>=LEG_DEG and v*.95-1<=l<=v*1.15+3:out.append(dict(edge=e,node=ends[e][i],leg_m=round(l,1),deg=round(a),off_m=round(v,1)))
    return out
# ⑥ 되돌아가는 곁가지
SPUR_NOW,SPUR_OLD=3.0,10.0
def split_dir(a,b,x,arm=60.0):
    """한 점에서 나가는 두 선이 x m 겹친 뒤 갈라져 arm m 더 간 방향 사이의 각. 크면(90° 이상) 역이 곁가지 끝에 있고, 작으면 진짜 스위치백·折返이다"""
    A=plane(a);B=plane(b,a[0]);s,t=cum(A),cum(B);u,v=at(A,s,x),at(B,t,x)
    p,q=at(A,s,min(s[-1],x+arm)),at(B,t,min(t[-1],x+arm));o=((u[0]+v[0])/2,(u[1]+v[1])/2)
    return deg((p[0]-o[0],p[1]-o[1]),(q[0]-o[0],q[1]-o[1]))
def spur_of(a,b,least):
    """한 역에서 나가는 두 선이 least m 넘게 겹쳐 되돌아가면 (겹친 m, 각). 갈라진 뒤에도 나란하면(80° 안) 실제 스위치백·折返이라 None. 길이로는 봐주지 않는다:
    갈라지는 각이 큰 진짜 스위치백(二本木)은 예외 표에 역·노선·m로 적는다"""
    if dist(a[0],b[0])>3:return None
    o,g=overlap(a,b)
    if o<least or g<120 or (o>=10 and split_dir(a,b,o)<80):return None
    return o,g
def leave(c,x,arm=15.0):
    """역에서 나가는 선 c가 x m 자리에서 꺾이는 각. 0이면 곧게 지나간다"""
    P=plane(c);s=cum(P);o=at(P,s,x);u,v=at(P,s,max(0.0,x-arm)),at(P,s,min(s[-1],x+arm));return deg((o[0]-u[0],o[1]-u[1]),(v[0]-o[0],v[1]-o[1]))
JOIN_REACH=80.0
def through_start(a,b,x,reach=JOIN_REACH,arm=10.0):
    """곁가지(역에서 x m)를 a만 역까지 가고 b는 본선으로 지나갈 때, b가 a에서 갈라져 나올 두 꼭짓점의 자리 (a 위 m, b 위 m).
    접속 곡선은 본선에 접하므로, 두 선의 꼭짓점 가운데 이은 토막이 양쪽 진행 방향과 가장 적게 꺾이는 짝이 실제 분기점이다. 새 자리를 지어내지 않게 꼭짓점에서만 고른다"""
    A,B=plane(a),plane(b,a[0]);s,t=cum(A),cum(B)
    V=lambda z:[v for v in z if x<v<=min(x+reach,z[-1]-1)] or [min(x+.01,z[-1])]
    best=None
    for u in V(s):
        p,q=at(A,s,u),at(A,s,min(s[-1],u+arm))
        for v in V(t):
            r,w=at(B,t,v),at(B,t,min(t[-1],v+arm));c=(r[0]-p[0],r[1]-p[1])
            if math.hypot(*c)<1:continue
            k=deg((p[0]-q[0],p[1]-q[1]),c)+deg(c,(w[0]-r[0],w[1]-r[1]))+.2*(u+v)   # 꺾임이 비슷하면(5 m에 1°) 가까운 꼭짓점
            if best is None or k<best[0]:best=(k,u,v)
    return best and best[1:]
def back_spurs(pairs,line,ends,now):
    """계통 경로에서 잇달아 지나는 두 칸이 역까지 갔다 되돌아오는 곳 (현행 3 m, 폐선 10 m)"""
    out=[]
    for a,b in sorted(pairs):
        if a not in line or b not in line:continue
        for n in sorted(set(ends[a])&set(ends[b])):
            A,B=(line[e] if ends[e][0]==n else line[e][::-1] for e in (a,b));cur=bool(now.get(a) and now.get(b))
            r=spur_of(A,B,SPUR_NOW if cur else SPUR_OLD)
            if r:out.append(dict(node=n,edges=[a,b],over_m=round(r[0],1),deg=round(r[1]),current=int(cur)))
    return out
# ⑦ 원천이 다른 선의 이음
STEP_LEAST=5.0
def chains(seq,line,ends,apart=3.0):
    """계통 경로마다 잇닿은 칸을 한 선으로 [(칸, 방향 1·-1)…]. 두 칸 끝이 apart m 넘게 떨어지면 끊는다"""
    seen=set();H=lambda e,i:line[e][i]
    for r in sorted(seq):
        es=[e for e in seq[r] if e in line];cur=[]
        def flush():
            k=frozenset(e for e,_ in cur)
            if cur and k not in seen:seen.add(k);return True
        for n,a in enumerate(es):
            u,v=ends[a]
            if cur:
                w,k=cur[-1];last=ends[w][1 if k==1 else 0]
                if last in (u,v) and dist(H(a,0 if u==last else -1),H(w,-1 if k==1 else 0))<apart:cur.append((a,1 if u==last else -1));continue
                if flush():yield cur
                cur=[]
            nx=ends[es[n+1]] if n+1<len(es) else ()
            cur=[(a,-1 if u in nx and v not in nx else 1)]
        if flush():yield cur
def source_steps(seq,line,ends,street=()):
    """잇닿은 선에서 옆으로 튀는 90° 단 (5 m 이상). 길모퉁이를 정말 90°로 도는 노면전차 칸(street)은 보지 않는다"""
    out={}
    for ch in chains(seq,line,ends):
        if ch[0][0] in street:continue
        c=[];own=[]
        for e,d in ch:c+=[tuple(p) for p in line[e][::d]];own+=[e]*len(line[e])
        for m,a,b,p in side_steps(c,STEP_LEAST):out.setdefault(p,dict(edge=own[c.index(p)],step_m=m,deg=[a,b],at=[round(p[0],6),round(p[1],6)]))
    return [out[k] for k in sorted(out)]
# ⑦-2 되꺾임과 불룩함. 이음매뿐 아니라 칸 안쪽도 본다
TURN_DEG,TURN_ARM=100.0,12.0
def turn_backs(coords,least=TURN_DEG,arm=TURN_ARM):
    """선이 한 자리에서 least° 넘게 꺾여 되돌아가는 곳 [(각, 자리, 간 m)]. 앞뒤 arm m의 방향으로 재므로 짧은 토막 둘로 나눠 꺾은 것도 잡고, 반지름이 있는 회차선·급곡선은 잡지 않는다. 가까운(2 arm 안) 것은 가장 큰 하나로 센다"""
    P=plane(coords);s=cum(P);out=[]
    for i in range(1,len(P)-1):
        if s[i]<2 or s[-1]-s[i]<2:continue
        u,v=at(P,s,max(0.0,s[i]-arm)),at(P,s,min(s[-1],s[i]+arm));a=deg((P[i][0]-u[0],P[i][1]-u[1]),(v[0]-P[i][0],v[1]-P[i][1]))
        if a<least:continue
        if out and s[i]-out[-1][2]<2*arm:
            if a>out[-1][0]:out[-1]=(a,tuple(coords[i]),s[i])
        else:out.append((a,tuple(coords[i]),s[i]))
    return out
BULGE_OFF,BULGE_LEN,BULGE_DEG,BULGE_TURN=5.0,200.0,15.0,40.0
def bulges(coords,least=BULGE_OFF,far=BULGE_LEN,par=BULGE_DEG,turn=BULGE_TURN,arm=20.0):
    """곧은 선이 far m 안에서 옆으로 least m 넘게 나갔다 같은 선 위로 되돌아오는 곳 [(옆 m, 가장 크게 꺾인 각, 자리, 시작 m, 끝 m)]. 나가기 앞과 돌아온 뒤의 방향이 두 자리를 이은 곧은 줄과 par° 안으로 나란하다.
    섬식 승강장·교행역에서 선로가 몇 m 부풀었다 돌아오는 것은 진짜라 한 자리에서 turn° 안으로 부드럽게 휜다. turn°를 넘게 꺾이는 것만 지어낸 불룩함이다"""
    P=plane(coords);s=cum(P);n=len(P);out=[];i=1
    bend=[0.0]*n
    for k in range(1,n-1):
        u,v=at(P,s,max(0.0,s[k]-arm/2)),at(P,s,min(s[-1],s[k]+arm/2));bend[k]=deg((P[k][0]-u[0],P[k][1]-u[1]),(v[0]-P[k][0],v[1]-P[k][1]))
    while i<n-2:
        hit=None
        if s[i]>=5:
            a=at(P,s,max(0.0,s[i]-arm));a=(P[i][0]-a[0],P[i][1]-a[1])
            for j in range(i+2,n-1):
                if s[j]-s[i]>far:break
                if s[-1]-s[j]<5:continue
                c=(P[j][0]-P[i][0],P[j][1]-P[i][1])
                if deg(a,c)>par:continue
                b=at(P,s,min(s[-1],s[j]+arm));b=(b[0]-P[j][0],b[1]-P[j][1])
                if deg(c,b)>par or deg(a,b)>par:continue
                o,k=max((seg(P[k],P[i],P[j]),k) for k in range(i+1,j))
                w=max(bend[i:j+1])
                if o>least and w>=turn and (hit is None or o>hit[0]):hit=(o,w,tuple(coords[k]),s[i],s[j],j)
        if hit:out.append(hit[:5]);i=hit[5]
        i+=1
    return out
def strung(ch,line):
    """잇닿은 칸 [(칸, 방향)…]을 한 선으로: (점들, 점마다의 칸, 이음매 자리들)"""
    c=[];own=[];cut=[]
    for e,d in ch:
        q=[tuple(p) for p in line[e][::d]]
        if c:
            cut.append(len(c)-1)
            if dist(c[-1],q[0])<.05:q=q[1:]
        c+=q;own+=[e]*len(q)
    return c,own,cut
def kinks_of(ch,line):
    """한 줄로 이은 칸들의 되꺾임과 불룩함 [(kind, 각, 옆 m, 점 번호, 시작 m, 끝 m)]. 칸의 이음매에서 두 칸이 같은 선로로 10 m 넘게 나가 80° 안으로 나란히 가면 열차가 정말 되돌아 나가는 역(折返·스위치백)이라 세지 않는다"""
    c,own,cut=strung(ch,line);S=cum(plane(c));out=[]
    for a,p,s in turn_backs(c):
        i=min(range(len(c)),key=lambda k:abs(S[k]-s));k=min(cut,key=lambda x:abs(S[x]-s),default=None)
        if k is not None and abs(S[k]-s)<=2:
            A,B=c[max(0,k-400):k+1][::-1],c[k:k+400];o,_=overlap(A,B)
            if o>=10 and split_dir(A,B,o)<80:continue
        out.append(('turn',a,0.0,i,s,s))
    return out+[('bulge',w,o,c.index(p),x,y) for o,w,p,x,y in bulges(c)]
def runs(seq,line,ends,apart=3.0):
    """계통이 달리는 차례로 이은 칸들과, 계통이 없는 칸 하나씩"""
    done=set()
    for ch in chains(seq,line,ends,apart):done.update(e for e,_ in ch);yield ch
    for e in sorted(line):
        if e not in done:yield [(e,1)]
def kinks(seq,line,ends):
    """되꺾임(turn)과 불룩함(bulge)을 [{edge, kind, deg, off_m, at}]. 이음매뿐 아니라 칸 안쪽도 본다. 진짜 스위치백·길모퉁이는 예외 표에 근거와 함께 적는다"""
    out={}
    for ch in runs(seq,line,ends):
        c,own,_=strung(ch,line)
        for kind,a,o,i,_,_ in kinks_of(ch,line):
            p=[round(v,6) for v in c[i]];out.setdefault((kind,*p),dict(edge=own[i],kind=kind,deg=round(a),off_m=round(o,1),at=p))
    return [out[k] for k in sorted(out)]
# ⑧ 틈: 옛 끝. 두 노선 사이의 틈은 line_gaps.py가 잰다
OLD_GAP=3.0
def old_ends(line,ends,lines_of,now,life):
    """폐선 칸의 끝이 그때 같은 역·같은 노선이던 칸들의 선에서 3 m 넘게 떨어진 곳. 지금 선에 기대지 않고 그 날짜에 있던 칸끼리만 본다(新得 76 m처럼 지금 선이 틈을 가리던 끝).
    상대 칸이 이 칸의 선 중간에서 갈라져 나오면 끝이 멀어도 두 선은 이어져 있다(교차점에서 다른 노선으로 가는 접속 곡선: ガス会社前)"""
    at={};out=[]
    for e in sorted(line):
        if ends[e][0]!=ends[e][1]:
            for i in (0,-1):at.setdefault(ends[e][i],[]).append((e,i))
    for n in sorted(at):
        for e,i in at[n]:
            if now.get(e):continue
            v=min((min(off_line(line[e][i],line[x]),off_line(line[x][j],line[e])) for x,j in at[n] if x!=e and lines_of[x]&lines_of[e] and meet(life[x],life[e])),default=0.0)
            if v>OLD_GAP:out.append(dict(node=n,edge=e,gap_m=round(v,1)))
    return out
# ⑨ 역 점끼리
DOT_NEAR,DOT_BACK=5.0,10.0
def dot_overlap(dots,grp,span):
    """이름표가 다른 역(묶음이 다른 두 역)의 점이 5 m 안에 겹치고 두 역이 함께 있던 때가 있는 곳. dots는 [(노드들, 경도, 위도)]"""
    G={};out={}
    for i,(ns,x,y) in enumerate(dots):G.setdefault((math.floor(x*2000),math.floor(y*2000)),[]).append(i)
    for i,(ns,x,y) in enumerate(dots):
        for u in (-1,0,1):
            for v in (-1,0,1):
                for j in G.get((math.floor(x*2000)+u,math.floor(y*2000)+v),()):
                    if j<=i or {grp[n] for n in ns}&{grp[n] for n in dots[j][0]} or dist((x,y),dots[j][1:])>DOT_NEAR:continue
                    k=next(((a,b) for a in ns for b in dots[j][0] if a in span and b in span and meet(span[a],span[b])),None)
                    if k:out[tuple(sorted(k))]=round(dist((x,y),dots[j][1:]),1)
    return [dict(node=a,other=b,m=v) for (a,b),v in sorted(out.items())]
def dot_order(drawn,line,ends,lines_of):
    """칸의 두 역 점이 그 칸의 선 위에서 거꾸로 선 곳 (10 m 넘게)"""
    out=[]
    for e in sorted(line):
        a,b=ends[e]
        if a==b:continue
        def spot(n):
            ps=[p for k,p,_ in drawn.get(n,()) if k in lines_of[e]] or [p for k,p,_ in drawn.get(n,()) if k is None] or [p for _,p,_ in drawn.get(n,())]
            return min((along(line[e],(p[1],p[0])) for p in ps),key=lambda x:x[1],default=None)
        x,y=spot(a),spot(b)
        if x and y and x[1]<=DOT_OFF_OLD and y[1]<=DOT_OFF_OLD and x[0]-y[0]>DOT_BACK:out.append(dict(edge=e,back_m=round(x[0]-y[0],1)))
    return out
def audit_all(raw,line,ends,lines_of,now,life,drawn,dots,pos,seq,live,span,grp,street,shin,table,sites,source=None):
    """source는 칸 경계를 역 점에 맞추기 전의 선이다. 남의 선로를 탔는지는 원천의 칸으로 본다. 그린 선·점으로 재는 감사 가운데 두 노선 사이의 틈(line_gaps)을 뺀 것. 이름은 check_geometry의 감사 이름이다"""
    at={}
    for e in sorted(line):
        for n in set(ends[e]):at.setdefault(n,[]).append(e)
    pairs={tuple(sorted(p)) for v in seq.values() for p in zip(v,v[1:]) if p[0]!=p[1]};theft,idle=track_theft(source or raw,now,table)
    return dict(track_theft=theft,track_theft_idle=idle,branch_station=branch_station(pos,line,at,now,live),official_site=official_site(sites,line,at,now,drawn,ends),dot_off_own=dot_off_own(drawn,line,at,lines_of,now,live,shin),end_leg=end_legs(raw,line,ends),
        back_spur=back_spurs(pairs,line,ends,now),source_step=source_steps(seq,line,ends,street),old_gap=old_ends(line,ends,lines_of,now,life),dot_overlap=dot_overlap(dots,grp,span),dot_order=dot_order(drawn,line,ends,lines_of),kink=kinks(seq,line,ends))
