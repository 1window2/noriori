# -*- coding: utf-8 -*-
# 선 끝을 자를 때 선로로 이어지는 상대 노선과의 접속을 지키는 셈 (gen_tiles.joined). DB·파일을 읽지 않는 순수 함수라 test_line_ends.py가 바로 시험한다
import math
def _seg(p,a,b):
    ex,ey=b[0]-a[0],b[1]-a[1];ll=ex*ex+ey*ey
    t=0 if ll==0 else max(0,min(1,((p[0]-a[0])*ex+(p[1]-a[1])*ey)/ll))
    return math.hypot(p[0]-a[0]-t*ex,p[1]-a[1]-t*ey)
def _cross(a,b,c,d):
    o=lambda p,q,r:(q[0]-p[0])*(r[1]-p[1])-(q[1]-p[1])*(r[0]-p[0])
    return o(a,b,c)*o(a,b,d)<0 and o(c,d,a)*o(c,d,b)<0
def _near(coords,q,r):
    """q(위도, 경도) 둘레 r m 안에 드는 토막들 (q를 원점으로 한 m 좌표). 반경 밖으로 나가는 부분은 자른다"""
    kx=math.cos(math.radians(q[0]))*111320;ky=110570
    P=[((c[0]-q[1])*kx,(c[1]-q[0])*ky) for c in coords];out=[]
    for a,b in zip(P,P[1:]):
        ex,ey=b[0]-a[0],b[1]-a[1];A=ex*ex+ey*ey
        if not A:continue
        B=2*(a[0]*ex+a[1]*ey);D=B*B-4*A*(a[0]**2+a[1]**2-r*r)
        if D<0:continue
        s=math.sqrt(D);t0,t1=max(0.0,(-B-s)/(2*A)),min(1.0,(-B+s)/(2*A))
        if t0<=t1:out.append(((a[0]+t0*ex,a[1]+t0*ey),(a[0]+t1*ex,a[1]+t1*ey)))
    return out
def gap_m(a,others,q,r=400.0):
    """역 점 q(위도, 경도) 둘레 r m 안에서 선 a와 others(선들) 사이의 가장 가까운 거리(m). 한쪽이 반경 안에 없으면 inf"""
    S=_near(a,q,r);T=[t for o in others for t in _near(o,q,r)];best=math.inf
    for u,v in S:
        for c,d in T:
            if _cross(u,v,c,d):return 0.0
            best=min(best,_seg(u,c,d),_seg(v,c,d),_seg(c,u,v),_seg(d,u,v))
    return best
def point_gap_m(p,coords):
    """점 p(경도, 위도)와 선 coords([[경도, 위도]…]) 사이의 거리(m)"""
    kx=math.cos(math.radians(p[1]))*111320;ky=110570
    P=[((c[0]-p[0])*kx,(c[1]-p[1])*ky) for c in coords]
    return min(_seg((0,0),a,b) for a,b in zip(P,P[1:])) if len(P)>1 else math.hypot(*P[0])
STEP=1.0
def cut_at_contact(out,i,s_max,others,q):
    """선 out의 끝 i(0 앞, -1 뒤)에서 s_max m까지(잘라 내려던 꼬리) 가운데 others에 닿는(꼬리의 최소 간격 +0.5 m 안) 자리 중 역 점에 가장 가까운 곳에서 자른 새 선과 자른 길이(m).
    접속점 너머(상대 노선 위로 겹쳐 간 부분)만 버린다"""
    seq=[list(c) for c in (out if i==0 else out[::-1])]
    kx=math.cos(math.radians(q[0]))*111320;ky=110570
    P=[((c[0]-q[1])*kx,(c[1]-q[0])*ky) for c in seq]
    T=[t for o in others for t in _near(o,q,1e4)]
    S=[];acc=0.0
    for j,(a,b) in enumerate(zip(P,P[1:])):
        sl=math.hypot(b[0]-a[0],b[1]-a[1]);n=max(1,int(math.ceil(sl/STEP)))
        for k in range(n+1):
            t=k/n;s=acc+t*sl
            if s>s_max+1e-6:break
            p=(a[0]+t*(b[0]-a[0]),a[1]+t*(b[1]-a[1]));S.append((s,j,t,min(_seg(p,c,d) for c,d in T)))
        acc+=sl
        if acc>s_max:break
    lo=min(x[3] for x in S);s,j,t,_=max((x for x in S if x[3]<=lo+0.5),key=lambda x:x[0])
    # 접속 꼭짓점이 1 m 안이면 그 꼭짓점에서 자른다(상대 선과 같은 좌표를 나눠 쓰는 원천의 접속점을 그대로 둔다)
    sl=math.hypot(P[j+1][0]-P[j][0],P[j+1][1]-P[j][1])
    if t*sl<=STEP:new=seq[j:];s-=t*sl
    elif (1-t)*sl<=STEP and j+2<len(seq):new=seq[j+1:];s+=(1-t)*sl
    else:new=[[round(seq[j][0]+t*(seq[j+1][0]-seq[j][0]),6),round(seq[j][1]+t*(seq[j+1][1]-seq[j][1]),6)]]+seq[j+1:]
    return (new if i==0 else new[::-1]),s
