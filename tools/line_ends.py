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
SPUR_SAME,SPUR_MIN,SPUR_MAX,SPUR_DEG,SPUR_FLAT=2.0,12.0,500.0,45.0,140.0
def side_spur(a,b):
    """한 역에서 만나는 같은 노선의 두 칸 a·b([[경도, 위도]…], 둘 다 역에서 시작)가 함께 옆으로 나온 곁가지 (길이 m, 곁가지가 갈라지는 자리). 없으면 None.
    두 칸이 역에서 같은 길(SPUR_SAME m 안)로 나가다가 거의 곧은 본선(SPUR_FLAT° 넘게 벌어짐)에 옆(SPUR_DEG° 넘게)으로 닿으면, 그 길은 본선에 없는 선이고 역 점만 본선 밖에 있다.
    갈림역(두 칸이 한쪽으로 가다 갈라짐)과 스위치백(한 칸이 곁가지를 곧게 이어 감)은 아니다"""
    kx=math.cos(math.radians(a[0][1]))*111320;ky=110570
    P=[[((c[0]-a[0][0])*kx,(c[1]-a[0][1])*ky) for c in v] for v in (a,b)]
    def walk(p):
        s=0.0
        for u,v in zip(p,p[1:]):
            l=math.hypot(v[0]-u[0],v[1]-u[1]);n=max(1,int(math.ceil(l)))
            for k in range(1,n+1):yield s+l*k/n,(u[0]+(v[0]-u[0])*k/n,u[1]+(v[1]-u[1])*k/n)
            s+=l
    s_=0.0;at=(0.0,0.0);back=[(0.0,at)]
    for s,q in walk(P[0]):
        if s>SPUR_MAX or min(_seg(q,u,v) for u,v in zip(P[1],P[1][1:]))>SPUR_SAME:break
        s_,at=s,q;back.append((s,q))
    if not SPUR_MIN<=s_<SPUR_MAX:return None
    def ahead(p):return next((q for s,q in walk(p) if s>=s_+20),p[-1])
    def deg(p,q):
        u=(p[0]-at[0],p[1]-at[1]);v=(q[0]-at[0],q[1]-at[1]);n=math.hypot(*u)*math.hypot(*v)
        return math.degrees(math.acos(max(-1,min(1,(u[0]*v[0]+u[1]*v[1])/n)))) if n else 0
    x,y=ahead(P[0]),ahead(P[1]);z=next(q for s,q in back if s>=s_-20)
    if deg(x,y)<=SPUR_FLAT or min(deg(z,x),deg(z,y))<=SPUR_DEG:return None
    return s_,[a[0][0]+at[0]/kx,a[0][1]+at[1]/ky]
def judged_by(eid,others,geo):
    """칸 eid의 접속을 볼 때 견줄 상대 칸. eid가 OSM 아닌 선(geo)으로 그려지면 상대도 OSM 아닌 선이 있는 칸만이다: OSM에만 있는 선을 보고 자르면
    rail.pmtiles의 모양이 OSM 좌표에서 나온 것이 된다(ODbL, DESIGN §2.11)"""
    return {x for x in others if x in geo} if eid in geo else set(others)
def moved_ends(rows,osm,geo):
    """옛 끝 틈을 없애느라 이웃 칸의 선 위로 옮긴 OSM 칸의 끝(osm_moved_end.json) → (그 끝의 점들, 어긋난 행들). 이 점들만 OSM에서 온 값이 아니다.
    적힌 끝이 그 칸(onto)의 선 0.3 m 안에 없거나, 칸이 없거나 OSM이 아니게 되었으면 표가 낡은 것이다"""
    pts,bad=set(),[]
    for r in rows:
        c=osm[r['edge']]['coords'][{'a':0,'b':-1}[r['end']]] if r['edge'] in osm and r['end'] in ('a','b') else None
        if c and r['onto'] in geo and point_gap_m(c,geo[r['onto']]['coords'])<=.3:pts.add((round(c[0],6),round(c[1],6)))
        else:bad.append(r)
    return pts,bad
