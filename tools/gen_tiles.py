# -*- coding: utf-8 -*-
# 선형과 역 점을 rail.pmtiles로, OSM 선형과 그 선에 맞춘 역 점을 rail-osm.pmtiles로 묶고, 기본 배경 base.pmtiles·글리프·앱에 넣는 master 사본(pack-master.sqlite)·manifest.json을 만든다. tippecanoe 필요
import sys,os,json,sqlite3,subprocess,collections,math,shutil
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from lib import *
from common import file_sha256
from map_points import MapPoints,nearest,apart
from line_audit import end_turn,audit_all
from line_ends import judged_by,gap_m,cut_at_contact,moved_ends
from line_gaps import measure,owners,owned,rides,TODAY
from line_seat import seat_all,end_offsets,ride_gaps,lost,foot as foot_m
import schema,pmtiles,linestop
m=sqlite3.connect(os.path.join(BUILD,'master.sqlite'))
nm=sqlite3.connect(os.path.join(BUILD,'names.sqlite'))
# 역 이름: 기간 없는 기본 이름. 표시 이름 규칙은 앱의 NameLookup과 같다
label=collections.defaultdict(dict)
for e,l,x in nm.execute("select entity_id,lang,text from name where entity_type='node' and line_id is null and valid_from is null and (valid_to is null or valid_to='ongoing')"):label[e].setdefault(l,x)
gn=dict(m.execute('select id,n from station_group'))
# 역 점은 선 위에 그린다. 역 좌표와 선로는 다른 자료라 그대로 두면 점이 선에서 떨어지고 끝 역은 선 끝과 어긋난다.
# 그리는 위치만 옮기고 node_position은 그대로 둔다. 선의 출처와 상관없이 규칙은 하나이고, OSM 선에 맞춘 점만 OSM 파일로 간다. 셈은 tools/map_points.py에 있다
snap_moved=[]
# 지도 렌더링 전수 점검 (build/map_audit.json). 선 위에 서지 못한 점과 크게 옮긴 점을 남긴다
# edge_end_overrun: 선이 역 점을 지나쳐 더 나가 잇지 않은 칸(끊김은 아님, 길게 나간 선을 살펴보는 목록). map_join_unused: 쓰이지 않은 map_join 행
# join_osm_skipped: OSM 선 위에만 그린 역 점이라 N02·지리원 선의 끝을 잇지 않은 곳(ODbL 분리, 0이어야 정상). hook_trimmed: 선 끝이 역 점을 지나쳐 되돌아오던 갈고리를 자른 곳(참고)
# osm_drawn: OSM 선 위에 그린 역 점의 노드(rail-osm에만 있음), platform_on: 승강장 점이 N02·지리원 선 위로 옮겨졌나(line) 원래 자리인가(off) OSM 선에만 서서 rail-osm에 그렸나(osm). 회귀 대조(mapclean)가 읽는다
# overrun_trimmed: 노선별 승강장 점을 지나 되돌아 나간 선 끝 바늘을 자른 곳(참고). platform_own: 승강장 묶음 점이 아니라 제 노선 위 승강장 자리에 선 끝을 이은 노선(참고).
# walk_osm: 끝이 OSM 선 위 역 점이라 rail-osm의 walk 층에 쓴 간접환승 선(참고)
AUDIT={'station_off_line':[],'station_moved_far':[],'platform_off_line':[],'platform_moved':[],'hub_far':[],'edge_end_far':[],'edge_end_overrun':[],'map_join_unused':[],'join_osm_skipped':[],'hook_trimmed':[],'overrun_trimmed':[],'platform_own':[],'walk_osm':[],'osm_drawn':[],'end_on_line_kept':[],'end_tapered':[],'link_kept':[],'platform_on':{}}
MP=MapPoints(m,AUDIT,snap_moved)
geo,osm,life,hub,span,pos,at,ENDS,lines_of,IN_SH=MP.geo,MP.osm,MP.life,MP.hub,MP.span,MP.pos,MP.at,MP.ends,MP.lines_of,MP.in_sh
SITE=dict(m.execute('select id,site from node where site is not null'))   # 묶음 점이 아니라 제 자리에 점을 두는 폐역 -> 자리 번호 (compile/c5_site.py)
def on_line(nodes,lat,lon):
    y,x,on_osm=MP.on_line(nodes,lat,lon)
    # OSM 선 위로 옮긴 점. 그 값이 N02·지리원·N05 선의 꼭짓점이나 노드 좌표와 같으면(혼합 계열 이음점은 역 좌표) OSM에서 온 값이 아니다
    if on_osm and (x,y) not in _GEO_PTS:OSM_PTS.add((x,y))
    return y,x,on_osm
def feature(eid,num,g):
    vf,vt=life.get(eid,(None,None))
    p=dict(n=num,closed=int(vt!='ongoing'))
    if first_year(vf) is not None:p['fy']=first_year(vf)
    p['ty']=last_year(vt) or 9999
    return dict(type='Feature',tippecanoe=dict(layer='edge'),properties=p,geometry=dict(type='LineString',coordinates=joined(eid,shape(eid),g.get('source')=='osm')))
# ODbL 가드: rail.geojsonl(→ rail.pmtiles, CC BY·PDL 계열)에 OSM에서 온 좌표나 OSM 칸이 하나라도 들어가면 빌드를 멈춘다.
# OSM_PTS는 OSM 선의 꼭짓점(N02·지리원 선의 꼭짓점과 노드 좌표에도 있는 점은 뺌)과 OSM 선 위로 옮긴 역 점이다. 좌표는 소수 6자리로 견준다
OSM_PTS=set()
_GEO_PTS={(round(c[0],6),round(c[1],6)) for g_ in geo.values() for c in g_['coords']}|{(round(v_[1],6),round(v_[0],6)) for v_ in pos.values()}
# 옛 끝 틈을 없애느라 이웃 N02·지리원 선 위 투영점으로 옮긴 OSM 칸의 끝(refit_geometry close)은 그 선에서 온 점이다
# 그 끝은 osm_moved_end.json에 (칸, 끝, 점이 온 칸)으로 적힌 것뿐이다. 다른 선에 우연히 0.3 m 안으로 놓인 OSM 끝은 OSM 좌표로 본다. 적힌 끝이 그 칸의 선 위에 없으면 표가 낡은 것이라 멈춘다
_mv,_bad=moved_ends(json.load(open(os.path.join(ROOT,'data','overrides','osm_moved_end.json'),encoding='utf-8'))['rows'],osm,geo)
if _bad:raise SystemExit(f'osm_moved_end.json: 적힌 칸의 선 위에 없는 OSM 끝 {_bad[:10]}')
_GEO_PTS|=_mv
for g_ in osm.values():
    for c in g_['coords']:
        k_=(round(c[0],6),round(c[1],6))
        if k_ not in _GEO_PTS:OSM_PTS.add(k_)
LEAK=[]
def put(f,obj,eid=None):
    """rail.geojsonl에 한 줄 쓴다. OSM 칸·OSM 좌표면 LEAK에 남긴다(끝에서 멈춤)"""
    if eid is not None and eid in osm:LEAK.append(('edge',eid))
    g_=obj['geometry'];cs_=[g_['coordinates']] if g_['type']=='Point' else g_['coordinates']
    for c in cs_:
        if (round(c[0],6),round(c[1],6)) in OSM_PTS:LEAK.append((obj['tippecanoe']['layer'],eid or obj['properties'].get('node') or obj['properties'].get('sh'),c))
    f.write(json.dumps(obj,ensure_ascii=False)+'\n')
# 선 끝을 그 끝 역의 그린 점에 잇는다. 역 점은 여러 노선 가운데 한 선 위로 옮겨 그리므로, 다른 노선의 선이 그 역 앞에서 끝나면 끝이 허공에 뜬다
# (名古屋市電明道町線: N05 선이 菊井町 45m 앞에서 끝남, 기기 순회 2026-11-26). 그린 점까지 곧게 이어 붙인다. 150m를 넘으면 잇지 않고 점검에 남긴다.
# 그린 점은 역 점·승강장 점을 다 계산한 뒤에 정해지므로, 선은 그 뒤에 쓴다
DOTS=[]      # 보이는 역 점·승강장 점 [(노드들, 경도, 위도)] (dot_overlap 감사)
DRAWN={}     # 노드 -> 그 노드를 그린 점 [(노선 또는 None, (lat,lon), OSM 선 위인가)]
ALT={}       # (노드, 노선) -> (제 노선 위 승강장 자리, 승강장 묶음 점). 묶음 점에서 30 m 넘게 떨어진 노선만
JOIN_KM=0.15
# 역 좌표가 정밀(precise)하면 0.35 km까지 잇는다. 현행 선형(N02)은 긴 승강장 끝에서 끊기고(成田·池袋 副都心線 200~330 m),
# 폐선 선형(OSM)은 살아남은 역 앞에서 선로가 걷혀 끝난다(倉吉線 上井·羽幌線 幌延). 역 자리가 확실하니 곧게 이어도 역을 지나치지 않는다.
# 좌표가 대략(approx)인 역은 150 m를 넘으면 잇지 않고 점검에 남긴다 (6회차 2026-11-27)
JOIN_PRECISE_KM=0.35
# 원 선형이 짧은 것이 조사로 확인된 칸은 한도를 넘어도 잇는다 (data/overrides/map_join.json)
JOIN_ALLOW={e_:r_['node'] for e_,r_ in json.load(open(os.path.join(ROOT,'data','overrides','map_join.json'),encoding='utf-8'))['rows'].items()}
JOIN_USED=set()   # 실제로 한도를 넘어 이은 행. 쓰이지 않은 행은 점검에 남긴다
TOUCH_KM=0.02
quality=dict(m.execute('select node_id,quality from node_position'))
# (노드, 노선) -> 그 노선이 그 역에 서던 기간. 승강장(hub_layers)과 노선별 역 점(linestop_points)이 함께 쓴다
LSPAN={}
for nd,l_,f_,t_ in m.execute("select s.node_id,r.line_id,min(s.valid_from_lo),max(case when s.valid_to='ongoing' then '9999' else s.valid_to_hi end) "
                             "from route_stop s join route r on r.id=s.route_id where s.is_stop=1 group by 1,2"):LSPAN[(nd,l_)]=(f_,t_)
edges_of_line=collections.defaultdict(set)
for e_,ls_ in lines_of.items():
    for l_ in ls_:edges_of_line[l_].add(e_)
SEAT={}      # 칸 -> 경계를 역 점에 맞춘 선 (reseat). 뒤의 이음·다듬기·감사는 모두 이 선을 원본으로 본다
def shape(e):
    if e in SEAT:return SEAT[e]
    g=geo.get(e) or osm.get(e)
    return g['coords'] if g else None
def touches(lat,lon,coords):
    return coords is not None and len(coords)>1 and nearest(lat,lon,coords)[0]<=TOUCH_KM
def overlaps(a,b):
    """두 칸의 기간이 겹치나. 지도는 연도로 거르므로 연도로 본다. 모르는 끝은 열린 것으로 둔다"""
    (fa,ta),(fb,tb)=life.get(a,(None,None)),life.get(b,(None,None))
    lo=lambda v:first_year(v) if first_year(v) is not None else -1
    hi=lambda v:last_year(v) or 9999
    return lo(fa)<=hi(tb) and lo(fb)<=hi(ta)
joined_n=[0]
passed_n=[0]
def through(eid,nd,end):
    """선 끝 end에 같은 노선의 다른 칸(이 역 노드에 닿고 기간이 겹치는 칸)이 닿아 있나. 그러면 선은 역에서 끝나지 않고 이어진다.
    같은 노선 다른 칸은 이 역에 닿는 칸만 본다. 아무 칸이나 보면 평행 선로·옛 선형에 우연히 닿은 끊김까지 이어진 것으로 본다"""
    return any(touches(end[1],end[0],shape(x)) for l_ in lines_of[eid] for x in edges_of_line[l_] if x!=eid and nd in ENDS.get(x,()) and overlaps(eid,x))
# 선 끝 갈고리 다듬기: 선 끝이 역 점을 조금 지나쳐(3~25 m) 끝나 역 점으로 되돌아 이으면 바늘 같은 갈고리가 생긴다. 역 점의 선 위 투영점에서 선을 끝내고 거기서 역 점으로 잇는다.
# 역 점이 선에서 30 m 안이고, 선 끝 진행 방향과 끝→역 점이 90도 넘게 벌어지고(되돌아감), 남는 길이가 20 m와 원래 길이 절반 이상일 때만. 손 이음 행(map_join)의 칸은 두지 않는다
# 지나친 길이가 25 m를 넘어도 선이 120도 넘게 꺾여 되돌아오는 바늘(끝→역 점 방향과 선 끝에서 투영점으로 가는 방향의 내적 < −0.5)이면 HOOK_FAR(250 m)까지 자른다.
# 역 점에서 투영점까지(이음 선)는 그 노드의 이음 한도(JOIN_KM, 정밀 좌표는 JOIN_PRECISE_KM)와 HOOK_OFF(30 m) 안일 때만이고, 남는 길이 보호는 같다(짧은 칸이 사라지지 않음).
# 이음이 30 m를 넘으면 자르지 않고 원래 선형을 둔다. 투영점에서 역 점까지 수직으로 이으면 그 길이만큼 90도 가짜 L자가 생겼다
# (岸里玉出 175 m·和歌山市 118 m·秋田駅前 104 m·天満橋 87 m·姫路 播但線 49 m·保土ヶ谷 45 m·上野広小路 45 m, 11회차 시각 검수). 그런 역은 그 노선 승강장을 따로 둔다(station_hub)
# 선 끝이 이미 역 점에 있는데 선이 역을 지나쳐 갔다 되돌아오는 원본 선형(岸里玉出 高野線 N02, コスモスクエア)도 같은 규칙으로 끝 점을 빼고 잰다.
# 자른 끝은 역 점 그대로라 같은 노선 이웃 칸과의 끝 틈(tile_gap)은 바뀌지 않는다 (11회차 독립 전수 점검 G1: 熱海 伊東線 140 m·京急蒲田·桂·郡元·武雄温泉·門司·宮の陣·新松田)
HOOK_MIN,HOOK_MAX,HOOK_OFF=3.0,25.0,30.0
HOOK_FAR,HOOK_BACK=250.0,-0.5
def hook(out,i,q,cut,far_off=0.0):
    """out의 끝 i(0 앞, -1 뒤)를 역 점 q(lat,lon)의 투영점에서 자른 새 선과 자른 길이(m). 자르지 않으면 None.
    far_off(m)가 있으면 25 m를 넘는 바늘도 HOOK_FAR까지, 역 점에서 투영점까지 far_off와 HOOK_OFF 안이면 자른다"""
    seq=out if i==0 else out[::-1]
    kx=math.cos(math.radians(q[0]))*111320;ky=110570
    P=[((c[0]-q[1])*kx,(c[1]-q[0])*ky) for c in seq]
    L=sum(math.hypot(b[0]-a[0],b[1]-a[1]) for a,b in zip(P,P[1:]))
    tx,ty=P[0][0]-P[1][0],P[0][1]-P[1][1]
    # 역 점이 선 끝 앞쪽이면 25 m 안 갈고리가 아니다. 먼 바늘은 끝 토막 방향이 아니라 아래 되돌아가는 각으로 본다(岸里玉出: 곡선 끝에서 역 점이 옆쪽)
    ahead=tx*(-P[0][0])+ty*(-P[0][1])>=0
    if ahead and not far_off:return None
    best=None;acc=0.0
    for j,(a,b) in enumerate(zip(P,P[1:])):
        if acc>(HOOK_FAR if far_off else HOOK_MAX):break
        ex,ey=b[0]-a[0],b[1]-a[1];ll=ex*ex+ey*ey;sl=math.sqrt(ll)
        t=0 if ll==0 else max(0,min(1,(-a[0]*ex-a[1]*ey)/ll));h=math.hypot(a[0]+t*ex,a[1]+t*ey)
        if best is None or h<best[0]:best=(h,acc+t*sl,j,t)
        acc+=sl
    if not best:return None
    h,s_,j,t=best
    if ahead or not (HOOK_MIN<s_<=HOOK_MAX and h<=HOOK_OFF):
        if not (far_off and HOOK_MAX<s_<=HOOK_FAR and h<=min(far_off,HOOK_OFF)):return None
        # 되돌아가는 각: 역 점→선 끝(P[0])과 선 끝→투영점이 120도 넘게 벌어져야 바늘이다
        a,b=P[j],P[j+1];Q=(a[0]+(b[0]-a[0])*t,a[1]+(b[1]-a[1])*t)
        u=P[0];v=(Q[0]-P[0][0],Q[1]-P[0][1]);lu,lv=math.hypot(*u),math.hypot(*v)
        if not lu or not lv or (u[0]*v[0]+u[1]*v[1])/(lu*lv)>=HOOK_BACK:return None
    L0=L+cut   # 앞 끝에서 이미 자른 길이까지 더한 원래 길이
    if L-s_<max(20.0,0.5*L0) or cut+s_>=0.5*L0:return None
    a,b=seq[j],seq[j+1]
    pt=[round(a[0]+(b[0]-a[0])*t,6),round(a[1]+(b[1]-a[1])*t,6)]
    new=[pt]+list(seq[j+1:])
    return (new if i==0 else new[::-1]),s_,h
def spike(out,i,cut,far_off):
    """끝 점 E=out[i]에서 나간 선이 25 m 넘게 갔다 120도 넘게 꺾여 E 쪽으로 되돌아오면(원본 선형의 바늘) 되돌아온 선 위 E의 투영점에서 자르고 E에서 잇는다.
    끝 점은 그대로라 이웃 칸과의 끝 틈은 바뀌지 않는다. (새 선, 자른 길이 m, E에서 투영점까지 m) 또는 None"""
    if len(out)<3:return None
    E=out[i];rest=out[1:] if i==0 else out[:-1];V=rest[i]
    s0=apart((0,E[1],E[0]),(0,V[1],V[0]))*1000
    hk=hook(rest,i,(E[1],E[0]),cut+s0,far_off)
    if not hk or hk[1]<=HOOK_MAX:return None
    new,s_,h_=hk
    return ([E]+new if i==0 else new+[E]),s0+s_,h_
# 지나친 끝 바늘: 노선별 승강장 점 q가 선 위(20 m 안)에 있는데 선 끝이 q에서 150 m 넘게 떨어져 있고, 선 끝에서 q까지 선을 따라간 길이가
# 곧은 거리의 NEEDLE_RATIO배를 넘으면(선이 승강장을 지나 다른 선로를 따라 갔다 되돌아옴) q의 선 위 투영점에서 자르고 q에 잇는다.
# 岸里玉出 高野線 N02: 高野線 승강장(역 점 동쪽 180 m 곡선 위)을 지나 北 Y자 분기까지 올라갔다 南海本線 선로를 따라 역 점으로 내려옴(약 500 m).
# 곧게 지나쳐 나간 끝(종착역 너머 인상선 등, 길이 비 1 안팎)은 그대로 두고 edge_end_overrun에 남는다 (11회차 핫픽스)
NEEDLE_RATIO=1.5
SIDE_DEG=45.0
def side_turn(out,i,q):
    """선 끝 out[i]에서 q로 잇는 이음이 선 끝 50 m의 진행 방향과 벌어진 각(도). 이음이 3 m 안이면 0"""
    seq=out if i==0 else out[::-1]
    kx=math.cos(math.radians(q[0]))*111320;ky=110570
    P=[((c[0]-seq[0][0])*kx,(c[1]-seq[0][1])*ky) for c in seq]
    v=((q[1]-seq[0][0])*kx,(q[0]-seq[0][1])*ky)
    if math.hypot(*v)<3.0:return 0.0
    acc=0.0;back=P[-1]
    for a,b in zip(P,P[1:]):
        sl=math.hypot(b[0]-a[0],b[1]-a[1])
        if acc+sl>=50.0:
            f=(50.0-acc)/sl if sl else 0;back=(a[0]+(b[0]-a[0])*f,a[1]+(b[1]-a[1])*f);break
        acc+=sl
    u=(-back[0],-back[1]);nn=math.hypot(*u)*math.hypot(*v)
    if not nn:return 0.0
    return math.degrees(math.acos(max(-1,min(1,(u[0]*v[0]+u[1]*v[1])/nn))))
def overrun_needle(out,i,q):
    """(새 선, 자른 길이 m) 또는 None"""
    seq=out if i==0 else out[::-1]
    kx=math.cos(math.radians(q[0]))*111320;ky=110570
    P=[((c[0]-q[1])*kx,(c[1]-q[0])*ky) for c in seq]
    best=None;acc=0.0
    for j,(a,b) in enumerate(zip(P,P[1:])):
        ex,ey=b[0]-a[0],b[1]-a[1];ll=ex*ex+ey*ey;sl=math.sqrt(ll)
        t=0 if ll==0 else max(0,min(1,(-a[0]*ex-a[1]*ey)/ll));h=math.hypot(a[0]+t*ex,a[1]+t*ey)
        if best is None or h<best[0]:best=(h,acc+t*sl,j,t)
        acc+=sl
    if not best or best[0]>TOUCH_KM*1000:return None
    h,s_,j,t=best;a,b=P[j],P[j+1];Q=(a[0]+(b[0]-a[0])*t,a[1]+(b[1]-a[1])*t)
    if s_<=NEEDLE_RATIO*math.hypot(P[0][0]-Q[0],P[0][1]-Q[1]) or acc-s_<20.0:return None
    a,b=seq[j],seq[j+1]
    new=[[round(a[0]+(b[0]-a[0])*t,6),round(a[1]+(b[1]-a[1])*t,6)]]+list(seq[j+1:])
    if h>3.0:new=[[round(q[1],6),round(q[0],6)]]+new
    return (new if i==0 else new[::-1]),s_
# 선로 접속 지키기 (MAP-GAP). 갈고리·바늘을 자르면 그 역에서 선로로 이어지는(track_link) 다른 노선과 닿던 끝이 떨어질 수 있다: 역 점이 자르는 선 위에 있고 상대 노선은 역 점을 옆으로 지나가면
# (교차로에서 갈라지는 노면전차 지선: 南堀端 花園線 15 m·十日市町 横川線 15 m) 역 점과 교차점 사이가 빈다. through는 같은 노선만 보고, 먼 바늘의 되돌아가는 각(HOOK_BACK)은 역 점이
# 선 위(이음 0 m)면 선이 굽었든 곧든 언제나 180도라 막지 못한다. 자른 뒤 상대 노선과의 간격이 LINK_FAR 안에서 LINK_LOSS 넘게 벌어지면 역 점이 아니라 접속점에서 자른다
# 원본부터 떨어진 승강장(20~75 m)도 다듬기·이음이 더 벌리지는 않는다: 浜川崎 49 → 65 m, 北山形 40 → 57 m (1.3.0)
LINK_FAR,LINK_LOSS=75.0,3.0
NODE_GRP=dict(m.execute('select id,group_id from node'))
GRP_EDGES=collections.defaultdict(set)
for e_,ab_ in ENDS.items():
    for n_ in ab_:GRP_EDGES[NODE_GRP[n_]].add(e_)
OWN=owners(m)
LINKS=collections.defaultdict(set)      # (역 묶음, 노선) -> {(상대 노선, 시작, 끝)}
for n_,a_,b_,f_,t_ in m.execute('select at_node,line_a,line_b,valid_from_lo,valid_to_hi from track_link'):
    y_=(f_ or '0000',t_ or '9999-12-31')
    if a_!=b_:LINKS[(NODE_GRP[n_],a_)].add((b_,*y_));LINKS[(NODE_GRP[n_],b_)].add((a_,*y_))
FAR_NODE=collections.defaultdict(set)   # (역 묶음, 노선, 상대 노선) -> 상대 노선이 선 다른 역 묶음 (이름이 갈린 한 교차로: 本町一丁目 ↔ 西堀端)
for n_,a_,b_,o_ in m.execute("select s.node_id,r.line_id,k.other_line_id,k.other_node from route_link k join route r on r.id=k.route_id join route_stop s on s.route_id=k.route_id and s.seq=k.seq where k.kind in ('continue','branch') and k.other_node is not null"):
    FAR_NODE[(NODE_GRP[n_],a_,b_)].add(NODE_GRP[o_]);FAR_NODE[(NODE_GRP[o_],b_,a_)].add(NODE_GRP[n_])
def linked(eid,nd):
    """이 칸의 이 역에서 선로로 이어지는 다른 노선마다 [(상대 노선, 기간이 겹치는 칸들)]. 지금도 이어지는 노선은 지금 칸만으로 한 번 더 본다
    (개업·이설 해에 끝난 옛 칸이 아직 닿아 있어 지금 칸의 끊김을 가리지 않게: 西代 1968)"""
    g_=NODE_GRP[nd];r=collections.defaultdict(set)
    # 칸의 노선은 접속이 있던 동안의 것만 본다. 지난 소속까지 보면 회사가 갈린 두 칸(盛岡 東北本線 × IGR)이 한 노선이라 접속이 없는 것으로 넘어간다
    had=lambda x,f_,t_:owned(OWN[x],f_,t_)
    for l_ in lines_of[eid]:
        for o_,f_,t_ in LINKS.get((g_,l_),()):
            if l_ not in had(eid,f_,t_) or o_ in had(eid,f_,t_):continue
            es=[x for h_ in {g_}|FAR_NODE.get((g_,l_,o_),set()) for x in GRP_EDGES[h_] if o_ in had(x,f_,t_)]
            es={x for x in judged_by(eid,es,geo) if x!=eid and shape(x) and overlaps(eid,x)}
            r[(o_,0)]|=es
            if t_>TODAY and l_ in had(eid,TODAY,None):r[(o_,1)]|={x for x in es if o_ in had(x,TODAY,None)}
    return [(o_,sorted(es)) for (o_,_),es in sorted(r.items()) if es]
# 한 번에 이어 타는 두 칸. 노선끼리만 보면 상대 노선의 다른 칸이 닿아 있어 정작 이어 타는 칸이 떨어진 것을 놓친다(泉佐野: 空港線은 羽倉崎 쪽 칸에 닿고 井原里 쪽 칸에서 53 m 떨어짐)
RIDES=rides(m);MATES=collections.defaultdict(set)
for a_,b_ in RIDES:MATES[a_].add(b_);MATES[b_].add(a_)
def mates(eid,nd):
    """이 역에서 칸 eid와 이어 타는 칸들 (기간이 겹치고, OSM 아닌 칸은 OSM 아닌 칸만)"""
    g_=NODE_GRP[nd];return sorted(x for x in judged_by(eid,MATES[eid],geo) if x!=eid and shape(x) and overlaps(eid,x) and any(NODE_GRP[n_]==g_ for n_ in ENDS[x]))
DRAFT={}
def draft(x):
    """상대 칸 x를 접속 지키기 없이 그린 선 (이음·다듬기만). 두 칸이 서로를 부르며 돌지 않게 접속 판정은 이 선으로 한다"""
    if x not in DRAFT:DRAFT[x]=joined(x,shape(x),x in osm,draft_=True)
    return DRAFT[x]
def lost_links(eid,nd,old,new,q):
    """old를 new로 바꾸면 선로로 이어지는 상대 노선에서 떨어지는가. [(상대 노선, 칸들, 원래 간격, 바뀐 간격)]"""
    lost=[]
    for o_,es in linked(eid,nd):
        was=gap_m(old,[shape(x) for x in es],q)
        if was>LINK_FAR:continue
        now=gap_m(new,[draft(x) for x in es],q)
        if now>was+LINK_LOSS:lost.append((o_,es,was,now))
    for x in mates(eid,nd):
        was=gap_m(old,[shape(x)],q)
        if was>LINK_FAR:continue
        now=gap_m(new,[draft(x)],q)
        if now>was+LINK_LOSS:lost.append((min(lines_of[x]),[x],was,now))
    return lost
def keep_links(eid,nd,i,old,new,s_,q):
    """old의 끝 i를 s_ m 자른 new가 선로로 이어지는 상대 노선에서 떨어지면 접속점에서 자른 (선, 자른 길이), 아니면 None"""
    lost=lost_links(eid,nd,old,new,q)
    if not lost:return None
    # 여러 노선이 떨어지면 가장 바깥 접속점까지 남긴다
    kept=[(cut_at_contact(old,i,s_,[shape(x) for x in es],q),o_,was,now) for o_,es,was,now in lost]
    (line,c_),o_,was,now=min(kept,key=lambda x:x[0][1])
    if abs(c_-s_)<1.0:return None   # 접속점이 자르려던 자리 그대로(상대 칸 쪽이 접속을 지킨다)
    return line,c_,o_,was,now
def joined(eid,coords,is_osm=False,draft_=False):
    if eid not in ENDS or not DRAWN:return coords
    AUDIT,joined_n,passed_n,JOIN_USED=(collections.defaultdict(list),[0],[0],set()) if draft_ else _SINK
    def held(old,new,s_,nd,q):
        """자르기 하나를 받아 (선, 접속을 지켜 다르게 잘랐나)"""
        k_=None if draft_ else keep_links(eid,nd,i,old,new,s_,q)
        if not k_:return None
        AUDIT['link_kept'].append(dict(edge=eid,node=nd,line=k_[2],trim_m=round(k_[1],1),was_trim_m=round(s_,1),gap_raw_m=round(k_[3],1),gap_cut_m=round(k_[4],1)))
        return k_[:2]
    out=list(coords);cut=0.0
    # 선형은 앞 노드(from)에서 뒤 노드(to)로 그려져 있다. 노드에 해당하는 끝은 그 차례로 정한다(앞 노드면 0, 뒤 노드면 -1).
    # 역 점에 가까운 끝을 고르면 옛 자리 노드(*_old)가 지금 역 점으로 묶여 그려질 때 엉뚱한 끝(지금 역 쪽)을 잘라
    # 같은 노선 이웃 칸과 끊기거나(海岸通 24 m) 역 점까지 갔다 되돌아왔다(岡田 88 m) (11회차 1차 동결 재계산 F1)
    for k_,nd in enumerate(ENDS[eid]):
        i=0 if k_==0 else -1
        cs=DRAWN.get(nd)
        if not cs:continue
        # N02·지리원 선은 OSM 선 위에 그린 점에 잇지 않는다. 이으면 OSM 좌표가 rail.pmtiles에 들어간다 (ODbL, 11회차)
        if not is_osm:
            cs=[x for x in cs if not x[2]]
            if not cs:AUDIT['join_osm_skipped'].append(dict(edge=eid,node=nd));continue
        mine=[q for l_,q,_ in cs if l_ in lines_of[eid]]
        own=mine or [q for l_,q,_ in cs if l_ is None] or [q for _,q,_ in cs]
        # 이 노드 쪽 끝(i)에 가장 가까운 그린 점
        d,q=min((apart((0,out[i][1],out[i][0]),(0,*q_)),q_) for q_ in own)
        # 승강장 묶음 점까지의 이음이 선 끝 진행 방향에서 45도 넘게 옆으로 꺾이면(옆 노선 승강장으로 가로지르는 L자) 제 노선 위 승강장 자리에 잇는다.
        # 大阪梅田 阪急 神戸本線: 묶음 점(宝塚本線 선 위)까지 47 m 92°로 가로질렀다(11회차 시각 검수). 곧게 이어지는 이음(横浜 根岸線 등)은 그대로 묶음 점이다
        alt_=next((ALT[(nd,l_)] for l_ in sorted(lines_of[eid]) if (nd,l_) in ALT and ALT[(nd,l_)][1]==q),None)
        # 이 역에서 다른 노선과 선로로 이어지지 않는 종착 노선은 각도와 상관없이 제 승강장 자리에서 끝난다. 다른 노선 위의 역 점까지 그은 덧선은 없는 합류로 보인다(本町六丁目)
        if alt_ and (max(side_turn(out,i,q),end_turn(out,i,(q[1],q[0])))>SIDE_DEG or not linked(eid,nd)):
            q=alt_[0];d=apart((0,out[i][1],out[i][0]),(0,*q))
            AUDIT['platform_own'].append(dict(edge=eid,node=nd,apart_m=round(apart((0,*alt_[0]),(0,*alt_[1]))*1000,1)))
        lim_=JOIN_PRECISE_KM if quality.get(nd)=='precise' else JOIN_KM
        if d<0.003:
            # 끝이 이미 역 점에 있어도 원본 선형이 역을 지나쳐 갔다 되돌아오면 끝 점에서 자른다
            if eid not in JOIN_ALLOW:
                sp_=spike(out,i,cut,lim_*1000)
                if sp_ and held(out,sp_[0],sp_[1],nd,q):sp_=None   # 되돌아온 토막이 접속이면 원본 그대로
                if sp_:out,c_,h_=sp_;cut+=c_;AUDIT['hook_trimmed'].append(dict(edge=eid,node=nd,trim_m=round(c_,1),offset_m=round(h_,1)))
            continue
        # 그 노선 승강장 점(노선별 승강장)이 선 위에 있는데 선 끝이 그 점을 지나 되돌아 나간 바늘이면 승강장 점에서 자른다(overrun_needle).
        # 승강장 점이 노드 좌표에서 멀어 아래 「다른 자리에 그려진 노드」 규칙에 걸리기 전에 본다
        if mine and d>JOIN_KM and eid not in JOIN_ALLOW and touches(*q,out):
            ov_=overrun_needle(out,i,q)
            if ov_:
                ov_=held(out,ov_[0],ov_[1],nd,q) or ov_
                out,c_=ov_;cut+=c_;AUDIT['overrun_trimmed'].append(dict(edge=eid,node=nd,trim_m=round(c_,1)));joined_n[0]+=1;continue
        # 두 끝 노드가 같은 점에 그려지는 칸(지금 역과 옛 자리 노드 사이 X—X（旧）, 한 승강장 묶음에 든 두 노드)은 두 끝을 모두 그 점에 이으면
        # 선이 그 점에서 나갔다 되돌아온다. 노드 좌표가 그 점에 더 가까운 끝만 잇고, 먼 끝(다른 묶음 구성원의 점에 묶인 노드)은 원래 선 끝에 둔다
        ot_=ENDS[eid][1-k_]
        if ot_!=nd and nd in pos and ot_ in pos and any(apart((0,*q),(0,*q2_))<0.003 for _,q2_,_ in DRAWN.get(ot_,())) \
           and (apart((0,*pos[nd]),(0,*q)),k_)>(apart((0,*pos[ot_]),(0,*q)),1-k_):continue
        # 그 노드가 다른 자리에 그려진 경우(옮긴 역의 옛 노드가 지금 역 점으로 묶임: 川原湯温泉(旧))는 옛 선이 옛 자리에서 끝나는 것이 맞다. 잇지 않는다
        if nd in pos and apart((0,*pos[nd]),(0,*q))>JOIN_KM:continue
        if d>JOIN_KM:
            # 끝만 재면 선이 역 점을 지나쳐 더 나간 칸(역 점이 선 위에 있음)과 끝이 같은 노선의 다른 칸에 닿은 칸도 떨어진 것으로 센다.
            # 둘 다 화면에서는 끊기지 않으므로 잇지도 남기지도 않는다 (기기 순회 2026-11-26의 180건 가운데 154건)
            end=out[0] if i==0 else out[-1]
            # 같은 노선 다른 칸은 이 역에 닿는 칸만 본다. 아무 칸이나 보면 평행 선로·옛 선형에 우연히 닿은 끊김이 점검에서 사라진다
            if touches(*q,out):AUDIT['edge_end_overrun'].append(dict(edge=eid,node=nd,gap_km=round(d,3)));continue
            if through(eid,nd,end):continue
            # 손 이음 행은 한도를 넘어 실제로 쓰일 때만 쓰인 것으로 센다(한도 안이면 행 없이도 이어져 지울 대상, 6회차 리뷰)
            if JOIN_ALLOW.get(eid)==nd and d>lim_:JOIN_USED.add(eid)
            if JOIN_ALLOW.get(eid)!=nd and d>lim_:
                AUDIT['edge_end_far'].append(dict(edge=eid,node=nd,gap_km=round(d,3),quality=quality.get(nd)));continue
        # 한도 안이라도 선이 같은 노선의 다른 칸으로 이어져 역을 지나가면 역 점으로 꺾지 않는다(한도를 넘는 끝과 같은 규칙).
        # 큰 역에서는 역 점이 여러 노선 가운데 한 선 위에 그려져, 지나가는 다른 선을 거기까지 이으면 갔다가 되돌아오는 뾰족한 꺾임이 생겼다
        # (池袋 東京メトロ 131 m, 東青山 134 m, 赤坂見附 118 m). 끝나는 선(종착·끊긴 선)은 그대로 역 점까지 잇는다
        elif through(eid,nd,out[0] if i==0 else out[-1]):
            passed_n[0]+=1
            # 이웃 칸으로 이어지는 끝도 원본 선형이 그 끝을 지나쳐 갔다 되돌아오면 끝 점에서 자른다(岸里玉出 高野線 N02: 역에서 北 234 m 南海本線 선로를 거슬러 갔다 곡선으로 되돌아옴)
            if eid not in JOIN_ALLOW:
                sp_=spike(out,i,cut,lim_*1000)
                if sp_ and held(out,sp_[0],sp_[1],nd,q):sp_=None   # 되돌아온 토막이 접속이면 원본 그대로
                if sp_:out,c_,h_=sp_;cut+=c_;AUDIT['hook_trimmed'].append(dict(edge=eid,node=nd,trim_m=round(c_,1),offset_m=round(h_,1)))
            continue
        pt=[round(q[1],6),round(q[0],6)]
        if eid not in JOIN_ALLOW:
            hk=hook(out,i,q,cut,far_off=lim_*1000)
            if hk:
                k_=held(out,([pt]+hk[0] if i==0 else hk[0]+[pt]),hk[1],nd,q)   # 자른 뒤 역 점까지 이은 선으로 잰다
                # 접속점에서 자른 선은 역 점을 지나 접속점까지 간다. 역 점은 선 위(이음 3 m 안)거나 옆이라 덧선을 긋지 않는다
                if k_:out,s_=k_;cut+=s_;joined_n[0]+=1;continue
                out,s_,h_=hk;cut+=s_;AUDIT['hook_trimmed'].append(dict(edge=eid,node=nd,trim_m=round(s_,1),offset_m=round(h_,1)))
                # 투영점과 역 점이 3 m 안이면 역 점을 더하지 않는다(그 투영점이 끝)
                end_=out[0] if i==0 else out[-1]
                if apart((0,end_[1],end_[0]),(0,*q))<0.003:joined_n[0]+=1;continue
            # 12회차 규칙 1·2 (선 끝 덧선 제한). 갈고리 다듬기가 칸을 반 넘게 잘라야 해 자르지 못한 끝(電鉄富山駅・エスタ前 9211: 선이 역 점을 지나 77 m 더 나가 끝남)에
            # 역 점까지 덧선을 그으면 지나온 선 위를 거슬러 겹치는 바늘(180°)이 된다. 역 점이 선 위(20 m 안)에 있고 덧선이 선 끝 진행 방향에서 120° 넘게 되돌아가면 잇지 않는다(선이 역 점을 지나간다)
            e2_=out[0] if i==0 else out[-1];d2_=apart((0,e2_[1],e2_[0]),(0,*q))
            if touches(*q,out) and side_turn(out,i,q)>RETRACE_DEG:
                AUDIT['end_on_line_kept'].append(dict(edge=eid,node=nd,gap_m=round(d2_*1000,1)));continue
            # 덧선이 3 m(LEG_MIN) 이상이고 선 끝 진행 방향에서 45° 넘게 옆으로 꺾이면(제 노선 승강장 자리 ALT도 없음) 직각 덧선 대신 선 끝 쪽을 역 점으로 휘게 한다(羽沢横浜国大 689: 화물 측선 끝에서 85° 덧선).
            # 각은 20·35·50 m 창 가운데 가장 큰 값이다. 50 m 창 하나로 재면 굽은 선 끝의 덧선이 문턱 밑으로 비켜 가고(塚口 伊丹線 48.5 m), 30 m 문턱은 10~30 m 덧선을 모두 놓친다(현행 16곳, 1.3.0)
            # 끝에서 T(덧선 길이의 2.5배, 100 m 이상, 칸 길이의 45 % 이하) 안의 꼭짓점을 거리에 따라 덜 옮긴다. gen_geometry 규칙 2의 긴 테이퍼와 같다. T가 덧선의 1.2배보다 짧으면 예전처럼 덧선을 긋는다
            if d2_*1000>=LEG_MIN and end_turn(out,i,(q[1],q[0]))>SIDE_DEG:
                tp_=tail_taper(out,i,pt) or (tail_taper(out,i,pt,TAPER_SHORT) if d2_*1000<=TAPER_SHORT_OFF else None)
                lo_=lost_links(eid,nd,out,tp_,q) if tp_ and not draft_ else None
                # 휘면 접속이 풀리는 끝은 그대로 둔다(飯田橋 お茶の水線 × 牛込線)
                if lo_:AUDIT['link_kept'].append(dict(edge=eid,node=nd,line=lo_[0][0],trim_m=0.0,was_trim_m=0.0,gap_raw_m=round(lo_[0][2],1),gap_cut_m=round(lo_[0][3],1)));continue
                if tp_:out=tp_;AUDIT['end_tapered'].append(dict(edge=eid,node=nd,gap_m=round(d2_*1000,1)));joined_n[0]+=1;continue
        out=[pt]+out if i==0 else out+[pt]
        joined_n[0]+=1
    return out
def seat_dot(e,nd,c):
    """칸 e(역 nd에서 시작하는 선 c)의 경계를 맞출 역 점 (경도, 위도). 고르는 차례는 joined와 같다. 다른 자리에 그려진 옛 노드면 제 끝 그대로다"""
    cs=[x for x in DRAWN.get(nd,()) if e in osm or not x[2]]
    if not cs:return None
    mine=[q for l_,q,_ in cs if l_ in lines_of[e]];own=mine or [q for l_,q,_ in cs if l_ is None] or [q for _,q,_ in cs]
    q=min(own,key=lambda q_:apart((0,c[0][1],c[0][0]),(0,*q_)))
    alt_=next((ALT[(nd,l_)][0] for l_ in sorted(lines_of[e]) if (nd,l_) in ALT and ALT[(nd,l_)][1]==q),None)
    if alt_ and foot_m(c,alt_[::-1])[1]+3<foot_m(c,q[::-1])[1]:q=alt_
    if not mine and not MP.live(nd) and nd in pos and apart((0,*pos[nd]),(0,*q))>JOIN_KM:return tuple(c[0])
    return q[1],q[0]
def reseat():
    """칸의 경계를 역 점에 맞춘다 (tools/line_seat.py). 역 점을 다 그린 뒤, 선 끝을 잇기 앞에 한 번 부른다"""
    now=set(m_ for (m_,) in m.execute("select distinct edge_id from edge_attr where valid_to='ongoing'"))
    # 원문끼리 견주면 1955-XX-XX가 1955-12-31보다 뒤다. overlaps처럼 시작은 가장 이른 날, 끝은 가장 늦은 날로 본다
    since,until=lambda e:lohi(life[e][0])[0] or MIND,lambda e:lohi(life[e][1])[1] or MAXD
    src={e:shape(e) for e in sorted(ENDS) if shape(e) and len(shape(e))>1}
    new,log,stay=seat_all(src,ENDS,NODE_GRP,RIDES,seat_dot,overlaps,lambda a,b:bool(lines_of[a]&lines_of[b]),lambda a,b:a not in osm or b in osm,now,
        lambda a,b,g:any(o_ in lines_of[b] for l_ in lines_of[a] for o_,_,_ in LINKS.get((g,l_),())),
        lambda y,a,b:since(y)<=max(since(a),since(b)) and until(y)>=min(until(a),until(b)))
    SEAT.update({e:c for e,c in new.items() if c!=src[e]});AUDIT['seat_cut'],AUDIT['seat_stay']=log,stay
    print('역 점에 맞춘 칸 경계',len(log),'다 맞추지 못한 끝',dict(collections.Counter(x['why'] for x in stay)))
TAPER_K,TAPER_FRAC,TAPER_MIN=2.5,.45,1.2
RETRACE_DEG=120.0
LEG_MIN=3.0   # 1.4.0: 10 m이던 문턱 밑으로 3~10 m 직각 갈고리가 빠져나갔다(新松田·高岡·信貴山口)
TAPER_SHORT,TAPER_SHORT_OFF=.9,60.0   # 짧은 칸(藤崎宮前–広町 120 m)은 덧선이 60 m 안이면 칸 거의 전체에 걸쳐 휜다
def tail_taper(out,i,m,frac=TAPER_FRAC):
    """out의 끝 i(0 앞, -1 뒤)를 m([경도, 위도])으로 옮기고 끝에서 선을 따라 d만큼 들어간 꼭짓점은 (m-끝)×(1-d/T)만큼 옮긴 새 선. T가 모자라면 None"""
    seq=list(out if i==0 else out[::-1]);kx=math.cos(math.radians(m[1]))*111320;ky=110570
    L=sum(math.hypot((b[0]-a[0])*kx,(b[1]-a[1])*ky) for a,b in zip(seq,seq[1:]))
    off=math.hypot((m[0]-seq[0][0])*kx,(m[1]-seq[0][1])*ky);T=min(max(100.0,TAPER_K*off),frac*L)
    if T<TAPER_MIN*off:return None
    dx,dy=m[0]-seq[0][0],m[1]-seq[0][1];acc=0.0;new=[]
    for j,c in enumerate(seq):
        if j:acc+=math.hypot((c[0]-seq[j-1][0])*kx,(c[1]-seq[j-1][1])*ky)
        f=max(0.0,1-acc/T);new.append([round(c[0]+dx*f,6),round(c[1]+dy*f,6)] if f>0 else c)
    new[0]=list(m)
    return new if i==0 else new[::-1]
_SINK=(AUDIT,joined_n,passed_n,JOIN_USED)
gj=os.path.join(BUILD,'rail.geojsonl')
def station_points(f):
    """역 점. (일반 역 점을 숨긴 역 묶음, 역 묶음마다 그린 점, 제 자리에 그린 폐역의 점, OSM 선 위에 그린 묶음·자리, rail-osm에 쓸 역 점 줄들)"""
    osm_points=[]
    # 지도 점은 지도 자리마다 하나다 (ARCHITECTURE §2.6): 역 묶음의 점 하나와, 그 점에서 30 m 넘게 떨어진 폐역(node.site)의 제 점.
    # 묶음의 대표는 MapPoints.groups의 차례가 정한다
    HIDG=set();HIDE_MISS=[]   # 일반 역 점을 숨긴(sh) 역 묶음, 그 묶음에서 환승역 배치에 빠진 노드
    GPT={}   # 역 묶음마다 지도에 그린 역 점 (간접환승 선의 끝)
    SPT={}   # 제 자리에 그린 폐역 노드 -> (그 점의 대표 노드, 점) (간접환승 선의 끝)
    GOSM=set()   # 점을 OSM 선 위에 그린 역 묶음('g')·떨어진 폐역('site') (rail-osm에만 있음)
    def dot(nodes,key,lat,lon,on_osm,number,h,**more):
        """nodes(대표 먼저)의 역 점 하나를 쓴다. 기간과 폐선은 그 노드들만 본다"""
        top=nodes[0];ends=[span[x][1] for x in nodes if x in span]
        p=dict(g=number,hub=h,closed=int(bool(ends) and max(ends)!='9999'),node=top,**more)
        if ends:p['ty']=9999 if max(ends)=='9999' else last_year(max(ends))
        starts=[first_year(span[x][0]) for x in nodes if x in span and span[x][0]]
        if starts:p['fy']=min(starts)
        for l in ('ja','ko','en'):
            if l in label[top]:p[l]=label[top][l]
        if on_osm:GOSM.add(key)
        if not more.get('sh'):DOTS.append((nodes,lon,lat))
        for x in nodes:
            if x not in IN_SH:DRAWN.setdefault(x,[]).append((None,(lat,lon),on_osm))
            if on_osm:AUDIT['osm_drawn'].append(x)
        point=dict(type='Feature',tippecanoe=dict(layer='station',minzoom=8 if h else 10),properties=p,geometry=dict(type='Point',coordinates=[lon,lat]))
        (osm_points.append(json.dumps(point,ensure_ascii=False)+'\n') if on_osm else put(f,point))
    sites=collections.defaultdict(list)
    for grp,members in MP.groups.items():
        if not members:continue
        # 묶음 점의 자리는 묶음 전체로 고르고(자리 번호를 정한 컴파일과 같은 셈), 이름·기간·폐선은 이 점에 그리는 노드만 본다
        lat,lon,on_osm=on_line(members,*pos[members[0]])
        here=[x for x in members if x not in SITE]
        for x in members:
            if x in SITE:sites[SITE[x]].append(x)
        if not here:raise SystemExit(f'역 묶음 {grp}의 노드가 모두 제 자리(node.site)입니다. 묶음의 점이 없습니다')
        # 간접환승 선 끝은 언제나 그린 역 점 그대로다. 끝이 OSM 선 위 점이면 그 선은 rail-osm에 쓴다(아래 walk).
        # 전에는 rail.pmtiles에 쓰려고 OSM 선 위 점 대신 노드 좌표를 써 선 끝이 역 점에서 최대 150 m 떨어졌다(品川駅前–品川 등 13곳, 11회차 시각 검수)
        GPT[grp]=(lat,lon)
        sh=any(x in IN_SH for x in here)   # 환승역 배치가 대신 그린다 (§7.5)
        if sh:HIDG.add(grp);HIDE_MISS.extend(x for x in here if x not in IN_SH)
        dot(here,('g',grp),lat,lon,on_osm,gn.get(grp,0),int(any(x in hub for x in members)),**({'sh':1} if sh else {}))
    for n_,nodes in sorted(sites.items()):
        lat,lon,on_osm=on_line(nodes[:1],*pos[nodes[0]])
        for x in nodes:SPT[x]=(nodes[0],(lat,lon))
        dot(nodes,('site',nodes[0]),lat,lon,on_osm,n_,0)
    print('역 점',len(GPT),'떨어진 옛 자리',len(sites),'노드',len(SPT))
    # 숨긴 역 점 가드 (14회차 핫픽스 hidden_cover). 환승역 배치에 든 역 묶음은 일반 역 점을 숨기고(sh) 승강장 점이 대신 그린다.
    # 그 묶음의 서는 노드(좌표 있음)가 하나라도 승강장 행(station_platform)에 없으면 그 노드는 지도에 점이 없다(難波 南海·市ヶ谷 都営 등 53노드). 하나라도 있으면 멈춘다
    if HIDE_MISS:raise SystemExit(f'숨긴 역 점(sh)의 역 묶음에 환승역 배치에 들지 않은 노드가 {len(HIDE_MISS)}개 있습니다(hidden_cover): {sorted(HIDE_MISS)[:20]}')
    return HIDG,GPT,SPT,GOSM,osm_points
def marker_points(f):
    """위치 미확인 표식. rail-osm에 쓸 줄들을 돌려준다"""
    osm_points=[]
    # 위치 미확인 표식. 기준 역과 방향은 빌드가 정한다 (ARCHITECTURE §2.6)
    for mid,node,bearing in m.execute('select id,anchor_node,bearing from map_marker'):
        if node not in pos:continue
        lat,lon,on_osm=on_line([node],*pos[node])
        point=dict(type='Feature',tippecanoe=dict(layer='marker',minzoom=8),properties=dict(m=mid,bearing=bearing,closed=1),geometry=dict(type='Point',coordinates=[lon,lat]))
        (osm_points.append(json.dumps(point,ensure_ascii=False)+'\n') if on_osm else put(f,point))
    return osm_points
def hub_layers(f):
    """환승역의 승강장·탄 표시 점·연결선·통합 노드. (통합 노드 자리, 폐선을 끈 화면의 자리, 승강장 묶음)"""
    # 환승역의 통합 노드·승강장 노드·연결선 (DESIGN §7.5). 연결선은 시각 표시일 뿐이다
    SH={h:(la,lo,k) for h,la,lo,k,_ in m.execute('select id,lat,lon,kind,clusters from station_hub')}
    NG={nd:g_ for nd,g_ in m.execute('select id,group_id from node')}
    shut_of={}
    # 승강장 자리(N05 역 점 등)는 지도에 그리는 그 노선의 선과 어긋날 수 있다 (上野 東北線). 그 노선 선 위 가장 가까운 자리로 옮긴다.
    # 승강장 점은 rail.pmtiles에 쓰므로 N02·지리원 선 위로만 옮긴다 (ODbL, 11회차). OSM 선뿐인 노선의 점은 rail-osm에 쓴다 (1.3.0)
    ON_OSM={}   # OSM 선 위로 옮긴 승강장 점 -> 원래 자리
    def on_own_line(nd,ln,la,lo):
        # 노선이 빈 행은 그 노드에서 제 행이 따로 없는 노선들의 자리다. 제 행이 있는 노선의 선에 붙이면 남의 승강장 위에 겹친다(代々木 山手線이 中央本線 위 25.6 m)
        mine=lambda e:ln in lines_of[e] if ln else lines_of[e]-OWN_LINE[nd]
        es=[e for e in at[nd] if e in geo and mine(e)]
        es=[e for e in es if life.get(e,(None,None))[1]=='ongoing'] or es
        if not es:
            # OSM 선뿐인 노선의 승강장은 그 OSM 선 위로 옮기고 rail-osm에 쓴다. 환승역 중심·통합 노드는 원래 자리로 잰다(OSM 좌표가 rail.pmtiles로 넘어가지 않게)
            hit=min((nearest(la,lo,osm[e]['coords']) for e in at[nd] if e in osm and mine(e)),default=None)
            if hit and hit[0]<=0.4:
                AUDIT['platform_on'][f'{nd}|{ln or ""}']='osm';p_=(round(hit[1],6),round(hit[2],6))
                if (p_[1],p_[0]) not in _GEO_PTS:OSM_PTS.add((p_[1],p_[0]));ON_OSM[p_]=(la,lo);return p_
                return p_
        best=None
        for e in es:
            hit=nearest(la,lo,geo[e]['coords'])
            if best is None or hit<best:best=hit
        if best and best[0]<=0.4:
            if best[0]>0.03:AUDIT['platform_moved'].append(dict(node=nd,line=ln,moved_km=round(best[0],3)))
            AUDIT['platform_on'][f'{nd}|{ln or ""}']='line'
            return round(best[1],6),round(best[2],6)
        AUDIT['platform_off_line'].append(dict(node=nd,line=ln,nearest_km=round(best[0],3) if best else None))
        AUDIT['platform_on'][f'{nd}|{ln or ""}']='off'
        return la,lo
    # 노선 단위 정차 기간 (13회차 핫픽스 3). 승강장 묶음·탄 표시 점·연결선의 폐선(closed)과 해(fy·ty)는 노드가 아니라 (노드, 노선)으로 본다.
    # 한 노드를 함께 쓰던 두 노선 가운데 하나만 없어진 역(三軒茶屋 玉川線·二子玉川·出雲市·小牧·三ノ輪橋·大塚駅前·鷹匠町·水落·日出町二丁目·青森 東北本線)은
    # 노드로 보면 지금도 서는 역이라 폐선 승강장이 「폐선」을 꺼도·폐지 뒤 해에도 남았고, 그 노드를 탄 기록이 폐선 승강장 점까지 칠했다
    LINES_AT=collections.defaultdict(set)
    for nd,l_ in LSPAN:LINES_AT[nd].add(l_)
    # 제 노선 자리(노선별 승강장 행)가 있는 노선. 노선이 빈 승강장 행은 그 노드의 나머지 노선이 함께 쓴다
    OWN_LINE=collections.defaultdict(set)
    for nd,l_ in m.execute('select node_id,line_id from platform_line union select node_id,line_id from station_platform where line_id is not null'):OWN_LINE[nd].add(l_)
    def pspan(nd,ln):
        """승강장 행 (노드, 노선)의 정차 기간. 노선이 비면 그 노드의 「노선별 행 없는 나머지 노선」을 합친 기간, 그것도 없으면 노드 전체"""
        if ln and (nd,ln) in LSPAN:return LSPAN[(nd,ln)]
        rest=[LSPAN[(nd,l_)] for l_ in sorted(LINES_AT[nd]-OWN_LINE[nd])] if not ln else []
        if not rest:return span.get(nd,(None,None))
        fs_=[a for a,_ in rest if a]
        return (min(fs_) if fs_ else None,max(b for _,b in rest))
    def pair_years(prs):
        """승강장 행 (노드, 노선) 목록이 서던 기간의 처음 해·끝 해 (연도 슬라이더)"""
        sp=[pspan(*x) for x in prs];sp=[x for x in sp if x[1]]
        p_={}
        if sp:
            fs=[first_year(a) for a,_ in sp if a]
            if fs:p_['fy']=min(fs)
            p_['ty']=9999 if any(b=='9999' for _,b in sp) else max(last_year(b) for _,b in sp)
        return p_
    pts=collections.defaultdict(list)
    PAIRS=collections.defaultdict(list)   # 승강장 묶음 -> [(노드, 노선)]
    OWN={}   # (묶음, 노드, 노선) -> 그 노선 선 위로 옮긴 승강장 자리
    for h,c,nd,ln,la,lo in m.execute('select hub_id,cluster_id,node_id,line_id,lat,lon from station_platform'):
        e_=pspan(nd,ln)[1]
        shut_of.setdefault((h,c),[la,lo,[],[],[]]);shut_of[(h,c)][2].append(nd);shut_of[(h,c)][3].append(e_)
        if ln:shut_of[(h,c)][4].append(ln)
        PAIRS[(h,c)].append((nd,ln))
        pts[(h,c)].append(on_own_line(nd,ln,la,lo))
        if ln and AUDIT['platform_on'][f'{nd}|{ln}']=='line':OWN[(h,c,nd,ln)]=pts[(h,c)][-1]
    # 묶음 점은 옮긴 점 가운데 다른 점과 가장 가까운 점이다. 평균은 선 사이 빈 곳에 뜬다
    for k_,ps in pts.items():
        ps=[p for p in ps if p not in ON_OSM] or ps   # N02·지리원 선 위 자리가 하나라도 있으면 그 가운데서 고른다
        la,lo=min(ps,key=lambda p:sum(apart((0,*p),(0,*q)) for q in ps))
        shut_of[k_][0],shut_of[k_][1]=la,lo
    base_=lambda v:ON_OSM.get((v[0],v[1]),(v[0],v[1]))   # 통합 노드 자리를 재는 승강장 자리
    # 묶음 중심은 옮긴 승강장 점의 가운데 (station_hub kind=centroid)
    for h in list(SH):
        cs=[base_(v) for (hh,_),v in shut_of.items() if hh==h]
        if SH[h][2]=='centroid' and cs:SH[h]=(sum(p[0] for p in cs)/len(cs),sum(p[1] for p in cs)/len(cs),SH[h][2])
    # 묶음 폐선: 그 묶음의 (노드, 노선) 행이 모두 끝났나
    CLOSED={k_:int(all(x and x!='9999' for x in v[3])) for k_,v in shut_of.items()}
    # 폐선을 끈 화면의 환승역 (13회차 핫픽스 3). 지금 승강장과 폐선 승강장이 섞인 환승역은 통합 노드·연결선·그 점에 닿는 간접환승 선을 두 벌 낸다:
    # sc='a'는 모든 승강장의 무게중심(폐선을 켠 화면·연도 보기), sc='o'는 지금 승강장만으로 다시 잰 자리(폐선을 끈 화면). 섞이지 않은 환승역은 sc 없이 한 벌이다.
    # 지금 승강장이 하나뿐이면 sc='o' 통합 노드를 그 승강장 자리에 일반 역 점 크기(one=1)로 하나만 두고 연결선은 없다. 그 승강장 점·탄 표시 점은 sc='a'라 폐선을 끄면 숨는다
    SC_O={}      # 환승역 배치 -> (위도, 경도, 지금 승강장 묶음 목록)
    for h in SH:
        ks_=sorted(k_ for k_ in shut_of if k_[0]==h);op_=[k_ for k_ in ks_ if not CLOSED[k_]]
        if not op_ or len(op_)==len(ks_):continue
        if len(op_)==1:SC_O[h]=(*base_(shut_of[op_[0]]),op_);continue
        g_=(sum(base_(shut_of[k_])[0] for k_ in op_)/len(op_),sum(base_(shut_of[k_])[1] for k_ in op_)/len(op_))
        # 대표 역을 통합 노드로 쓴 환승역(kind=representative)은 그 자리가 지금 승강장이면 그대로 둔다. 무게중심이 지금 승강장 모두에서 250 m 넘게 떨어지면
        # 컴파일과 같이 대표 승강장(노드가 가장 많은 묶음, 같으면 전체 중심에 가까운 묶음)을 쓴다
        rep_=[k_ for k_ in op_ if apart((0,*SH[h][:2]),(0,*shut_of[k_][:2]))<1e-6]
        if SH[h][2]=='representative' and rep_:g_=tuple(SH[h][:2])
        elif min(apart((0,*g_),(0,*shut_of[k_][:2])) for k_ in op_)>0.25:
            k_=min(op_,key=lambda k_:(-len(shut_of[k_][2]),apart((0,*SH[h][:2]),(0,*shut_of[k_][:2])),k_));g_=base_(shut_of[k_])
        SC_O[h]=(g_[0],g_[1],op_)
    ONE_SC={k_ for h,(_,_,op_) in SC_O.items() if len(op_)==1 for k_ in op_}   # 폐선을 끄면 통합 노드가 대신 그리는 승강장 묶음
    print('폐선 섞인 환승역',len(SC_O),'지금 승강장 하나',sum(1 for v_ in SC_O.values() if len(v_[2])==1))
    osm_hub=[]   # 승강장이 OSM 선 위인 묶음의 승강장·탄 표시 점·연결선 줄 (rail-osm)
    def out_(k_,x_):
        if tuple(shut_of[k_][:2]) in ON_OSM:osm_hub.append(json.dumps(x_,ensure_ascii=False)+'\n')
        else:put(f,x_)
    def spoke_(h,c,hla,hlo,la,lo,closed,nds,prs,**sc_):
        if abs(hla-la)+abs(hlo-lo)>1e-6:
            out_((h,c),dict(type='Feature',tippecanoe=dict(layer='spoke',minzoom=13),properties=dict(sh=h,closed=closed,nodes=','.join(sorted(set(nds))),**pair_years(prs),**sc_),geometry=dict(type='LineString',coordinates=[[hlo,hla],[lo,la]])))
    for (h,c),(la,lo,nds,ends_,lns) in shut_of.items():
        closed=CLOSED[(h,c)];prs=PAIRS[(h,c)]
        sc_=dict(sc='a') if (h,c) in ONE_SC else {}
        # nodes: 이 승강장을 쓰는 노드, lines: 노선별로 나뉜 경우 그 노선 (비면 그 노드의 모든 노선)
        gs=sorted({gn.get(NG.get(x),0) for x in nds}-{0})
        DOTS.append((nds,lo,la))
        out_((h,c),dict(type='Feature',tippecanoe=dict(layer='platform',minzoom=13),properties=dict(sh=h,c=c,g=gs[0] if gs else 0,nodes=','.join(sorted(set(nds))),lines=','.join(sorted(set(lns))),closed=closed,**pair_years(prs),**sc_),geometry=dict(type='Point',coordinates=[lo,la])))
        # 탄 표시용: 승강장 행 (노드, 노선)마다 그 승강장 자리에 점 하나 (앱이 노드 id로 고른다). 폐선은 그 노선으로 본다
        for x,e_ in zip(nds,ends_):
            out_((h,c),dict(type='Feature',tippecanoe=dict(layer='platformmark',minzoom=13),properties=dict(node=x,closed=int(bool(e_ and e_!='9999')),**sc_),geometry=dict(type='Point',coordinates=[lo,la])))
        hla,hlo,_=SH[h]
        if h not in SC_O:spoke_(h,c,hla,hlo,la,lo,closed,nds,prs);continue
        spoke_(h,c,hla,hlo,la,lo,closed,nds,prs,sc='a')
        ola,olo,op_=SC_O[h]
        if len(op_)>1 and (h,c) in op_:spoke_(h,c,ola,olo,la,lo,0,nds,prs,sc='o')
    # 선 끝은 그 승강장 묶음의 점에 잇는다. 같은 회사 50 m 안이라 한 묶음이 된 여러 노선 가운데 제 노선 위 승강장 자리가 묶음 점에서 30 m(HOOK_OFF) 넘게 떨어진 노선은
    # 그 자리를 ALT에 둔다. 선 끝에서 묶음 점까지의 이음이 옆으로 꺾이면(joined의 side_turn) 제 자리에 잇는다 (11회차 핫픽스)
    for h,c,nd,ln in m.execute('select hub_id,cluster_id,node_id,line_id from station_platform'):
        cp_=tuple(shut_of[(h,c)][:2]);op_=OWN.get((h,c,nd,ln))
        if op_ and apart((0,*op_),(0,*cp_))*1000>HOOK_OFF:ALT[(nd,ln)]=(tuple(op_),cp_)
        DRAWN.setdefault(nd,[]).append((ln,cp_,cp_ in ON_OSM))
    # 환승역 배치에 들지 않는 역의 노선별 승강장 자리(platform_line, 12회차 규칙 1). 같은 회사 50 m 안이라 한 승강장 묶음이 된 역(長崎 長崎本線·西九州新幹線)은
    # 역 점이 한 노선 선 위에 그려져, 다른 노선 선 끝이 그 점까지 옆 선로를 가로질러 이어졌다(長崎 95°). 그 노선 선 위로 옮긴 제 자리가 역 점에서 30 m 넘게 떨어지면 ALT에 두어
    # 선 끝 이음이 옆으로 꺾일 때(side_turn) 제 자리에 잇는다. 옮기는 것은 N02·지리원 선 위로만이다(OSM 점이 rail.pmtiles에 들지 않게)
    for nd,ln,la,lo in m.execute('select node_id,line_id,lat,lon from platform_line'):
        if nd in IN_SH or (nd,ln) in ALT:continue
        es_=[e for e in at[nd] if e in geo and ln in lines_of[e] and life.get(e,(None,None))[1]=='ongoing']
        hit_=min((nearest(la,lo,geo[e]['coords']) for e in es_),default=None)
        if not hit_ or hit_[0]>0.4:continue
        op_=(round(hit_[1],6),round(hit_[2],6))
        for l_,cp_,osm_ in DRAWN.get(nd,()):
            if l_ is None and not osm_ and apart((0,*op_),(0,*cp_))*1000>HOOK_OFF:ALT[(nd,ln)]=(op_,cp_)
    hub_closed=collections.defaultdict(list)
    for (h,c),v in shut_of.items():hub_closed[h]+=v[3]
    # 통합 노드의 이름은 대표 노드(station_platform 첫 행)의 이름이다. 폐선을 끈 통합 노드(sc='o')는 지금 승강장의 첫 노드다
    sp_rows=list(m.execute('select hub_id,cluster_id,node_id from station_platform'))
    rep_node={}
    for h,c,nd in sp_rows:rep_node.setdefault(h,nd)
    def hub_(h,la,lo,top,ks,closed,kind,**more):
        p=dict(sh=h,node=top,nodes=','.join(sorted({x for k_ in ks for x in shut_of[k_][2]})),closed=closed,kind=kind,**more)
        p.update(pair_years([x for k_ in ks for x in PAIRS[k_]]))
        for l in ('ja','ko','en'):
            if l in label.get(top,{}):p[l]=label[top][l]
        put(f,dict(type='Feature',tippecanoe=dict(layer='hubnode',minzoom=8),properties=p,geometry=dict(type='Point',coordinates=[lo,la])))
    # 탄 표시는 통합 노드 층(hubnode)에 덧그린다. 통합 노드 안의 작은 원(옛 hubmark 층)은 앱이 쓰지 않아 내지 않는다 (DESIGN §7.2)
    for h,(la,lo,k) in SH.items():
        ks_=sorted(k_ for k_ in shut_of if k_[0]==h)
        if h not in SC_O:
            hub_(h,la,lo,rep_node[h],ks_,int(all(x and x!='9999' for x in hub_closed[h])),k);continue
        hub_(h,la,lo,rep_node[h],ks_,0,k,sc='a')
        ola,olo,op_=SC_O[h]
        top_=next(nd for hh,c,nd in sp_rows if hh==h and (hh,c) in op_)
        hub_(h,ola,olo,top_,op_,0,k,sc='o',**({'one':1} if len(op_)==1 else {}))
    print('OSM 선 위 승강장 묶음',len({x for x in shut_of if tuple(shut_of[x][:2]) in ON_OSM}))
    return SH,SC_O,shut_of,osm_hub
def walk_layer(f,SH,SC_O,HIDG,GPT,SPT,GOSM):
    """간접환승 선. rail-osm에 쓸 줄들을 돌려준다"""
    # 간접환승(徒歩連絡): 채택된 환승 쌍 가운데 지도에서 서로 다른 역 점으로 그려지는 쌍은 대표 점끼리 잇는다 (DESIGN §7.5, 사용자 결정 2026-11-08 주황 점선).
    # 쌍마다 손으로 고르지 않고 이 규칙 하나로 모든 쌍에 적용한다. 함께 서던 기간이 모두 끝났으면 closed
    # 끝점은 그 역의 대표 점이다: 환승역 배치(station_hub)에 든 노드는 그 묶음 중심, 아니면 그 역 묶음의 역 점 (DESIGN §7.5 「대표 노드, 없으면 그 역 노드」).
    # 떨어진 옛 자리(node.site)의 폐역은 제 점이다. 새 역 점에 이으면 苗穂–苗穂駅前의 옛 걷는 길이 옮긴 뒤의 역에 닿았다.
    # 양쪽이 같은 점이면(같은 환승역 배치·같은 역 묶음) 잇지 않는다. 자리가 갈린 같은 묶음의 두 노드도 옮긴 역이지 갈아타는 두 역이 아니라 잇지 않는다 (11회차 메인: 환승역 배치끼리만 잇던 것을 바로잡음)
    hub_at={nd:h for h,nd in m.execute('select hub_id,node_id from station_platform')}
    grp_of=dict(m.execute('select id,group_id from node_public'))
    WALK_HID=[]   # 숨긴 역 점에 닿으려던 간접환승 선 끝 (walk_hidden)
    def _wpt(nd):
        if nd in SPT:return ('site',SPT[nd][0]),SPT[nd][1]
        if nd in hub_at and hub_at[nd] in SH:return ('sh',hub_at[nd]),(SH[hub_at[nd]][0],SH[hub_at[nd]][1])
        g_=grp_of.get(nd)
        if g_ in HIDG:WALK_HID.append((nd,g_));return None,None
        if g_ in GPT:return ('g',g_),GPT[g_]
        return None,None
    # walk_y: 그 두 점 사이 환승 쌍들이 함께 서던 기간의 시작 해·끝 해 목록 (연도 슬라이더)
    # 끝이 OSM 선 위 역 점(GOSM)이면 그 선은 rail-osm의 walk 층에 쓴다(ODbL 분리). 앱은 두 파일의 walk 층을 같은 모양으로 그린다
    walks={};wpt={};walk_y={};osm_walks=[]
    for a_,b_,f_,u_ in m.execute('select node_a,node_b,valid_from,valid_to from hub_pair'):
        ka,pa=_wpt(a_);kb,pb=_wpt(b_)
        if not ka or not kb or ka==kb or grp_of[a_]==grp_of[b_]:continue
        k_=tuple(sorted((ka,kb)));walks[k_]=walks.get(k_,True) and bool(u_ and u_!='ongoing');wpt[ka]=pa;wpt[kb]=pb
        fs_,ts_=walk_y.setdefault(k_,([],[]));fs_.append(first_year(f_));ts_.append(last_year(u_) or 9999)
    # 숨긴 역 점 끝 가드 (14회차 핫픽스 walk_hidden). 간접환승 선 끝이 숨긴 역 점(sh)이면 지도에 없는 점에 선이 닿는다. 하나라도 있으면 멈춘다
    if WALK_HID:raise SystemExit(f'간접환승 선 끝이 숨긴 역 점(sh)입니다(walk_hidden) {len(WALK_HID)}건: {sorted(set(WALK_HID))[:20]}')
    # 끝이 폐선 섞인 환승역(SC_O)인 지금 선은 통합 노드처럼 두 벌이다: sc='a'는 모든 승강장의 무게중심, sc='o'는 지금 승강장 자리에 잇는다.
    # 끝난 선은 폐선을 끄면 숨으므로 sc 없이 sc='a' 점에 잇는 한 벌이다
    def wend(k_,sc_):
        """간접환승 선 끝 k_가 sc_ 화면에서 닿을 점"""
        if k_[0]=='sh' and sc_=='o' and k_[1] in SC_O:return SC_O[k_[1]][:2]
        return wpt[k_]
    WALK_OUT=[]   # (ka, kb, sc, 두 끝 점) 끝 가드가 읽는다
    for (ka,kb),shut in sorted(walks.items()):
        scs_=('a','o') if not shut and any(k_[0]=='sh' and k_[1] in SC_O for k_ in (ka,kb)) else (None,)
        for sc_ in scs_:
            (la1,lo1),(la2,lo2)=wend(ka,sc_),wend(kb,sc_)
            wf_=dict(type='Feature',tippecanoe=dict(layer='walk',minzoom=11),properties=dict(a=ka[1],b=kb[1],closed=int(shut),**({'fy':min(walk_y[(ka,kb)][0])} if all(walk_y[(ka,kb)][0]) else {}),ty=max(walk_y[(ka,kb)][1]),**({'sc':sc_} if sc_ else {})),geometry=dict(type='LineString',coordinates=[[lo1,la1],[lo2,la2]]))
            WALK_OUT.append((ka,kb,sc_,((la1,lo1),(la2,lo2))))
            if any(k_ in GOSM for k_ in (ka,kb)):
                osm_walks.append(json.dumps(wf_,ensure_ascii=False)+'\n');AUDIT['walk_osm'].append(dict(a=ka[1],b=kb[1]))
            else:put(f,wf_)
    # 간접환승 선 끝 가드: 두 끝이 그 화면(sc)에서 그 역의 그린 점(환승역 배치 통합 노드 또는 역 묶음 점)과 같아야 한다. 어긋나면 빌드를 멈춘다.
    # sc='o' 선은 폐선을 끈 통합 노드(SC_O), sc='a'·sc 없는 선은 모든 승강장의 통합 노드(SH)에 닿아야 한다
    for ka,kb,sc_,ends2_ in WALK_OUT:
        for k_,pt_ in zip((ka,kb),ends2_):
            if k_[0]=='sh':ref_=SC_O[k_[1]][:2] if sc_=='o' and k_[1] in SC_O else (SH[k_[1]][0],SH[k_[1]][1])
            else:ref_=SPT[k_[1]][1] if k_[0]=='site' else GPT[k_[1]]
            if apart((0,*pt_),(0,*ref_))>0.001:raise SystemExit(f'간접환승 선 끝이 역 점과 어긋납니다: {k_} sc={sc_} {pt_} {ref_}')
    WALK_SC=sum(1 for x in WALK_OUT if x[2]=='o')
    print('간접환승 선',len(walks),'끝난 것',sum(walks.values()),'rail-osm',len(osm_walks),'폐선 끈 화면 따로(sc=o)',WALK_SC)
    return osm_walks
# 직통 두 노선의 떨어진 승강장을 잇는 연결 가지 (data/overrides/track_branch.json). 칸이 아니라 그 칸과 함께 그리는 선이라 영업 거리·칸 길이로 세지 않는다
BRANCH=json.load(open(os.path.join(ROOT,'data','overrides','track_branch.json'),encoding='utf-8'))['rows']
def linestop_points(on_osm):
    """환승역의 노선별 역 점 (tools/linestop.py). 선을 다 그린 뒤에 부른다. on_osm이면 OSM 선형 칸의 점(rail-osm), 아니면 나머지(rail). [(칸, 점)]
    점의 파일은 그 칸의 선이 든 파일이다(ODbL 분리). rail에 쓰는 점은 OSM 선 위로 옮긴 승강장 점을 쓰지 않고 원래 승강장 자리를 제 선 위로 내린다.
    선이 없는 칸(0 km)은 승강장 점 그대로라, 그 점이 OSM 선 위면 rail-osm에 쓴다. 앱 팩에 없는 화물선의 칸은 뺀다"""
    rows=collections.defaultdict(list);nodes=collections.defaultdict(set);own=collections.defaultdict(list);hid=schema.hidden_ids(m).get('edge',())
    for h,nd,ln,la,lo in m.execute('select hub_id,node_id,line_id,lat,lon from station_platform'):rows[nd].append((ln,la,lo,h));nodes[h].add(nd)
    for nd,ln,la,lo in m.execute('select node_id,line_id,lat,lon from platform_line'):own[nd].append((ln,la,lo))
    out=[];moved=0
    for e,num in m.execute('select id,n from edge'):
        if e in hid:continue
        ls=lines_of[e];line=LINE_OUT.get(e)   # OSM 칸의 선은 rail-osm을 쓸 때에야 들어간다. 파일은 선형의 출처로 고른다
        for end,nd in enumerate(ENDS[e]):
            if nd not in rows:continue
            dots=linestop.pick(DRAWN[nd],ls)
            if (e in osm if shape(e) else dots[0][2])!=on_osm:continue
            if line and not on_osm:dots=[x for x in dots if not x[2]]
            raws=[x for x in own[nd] if x[0] in ls] or linestop.pick(rows[nd],ls)
            la,lo,mv=linestop.place([x[1] for x in dots],[x[1:3] for x in raws],line);moved+=mv
            h=rows[nd][0][3]
            # nodes는 통합 노드와 같은 값이다: 이름이 겹칠 때 큰 환승역이 먼저 자리를 잡는 차례(symbol-sort-key)를 그대로 쓴다
            p=dict(k=linestop.key(num,end),sh=h,node=nd,nodes=','.join(sorted(nodes[h])),**linestop.years(life.get(e,(None,None)),[LSPAN[(nd,l)] for l in sorted(ls) if (nd,l) in LSPAN] or [span.get(nd,(None,None))]))
            for l in ('ja','ko','en'):
                if l in label[nd]:p[l]=label[nd][l]
            out.append((e,dict(type='Feature',tippecanoe=dict(layer='linestop',minzoom=linestop.MINZ),properties=p,geometry=dict(type='Point',coordinates=[round(lo,6),round(la,6)]))))
    print('노선별 역 점','rail-osm' if on_osm else 'rail',len(out),'선 위로 옮김',moved)
    return out
LINE_OUT={}   # 칸 -> 그린 선. 다 그린 뒤 간격 감사(line_gaps.measure)가 읽는다
def edge_layer(f):
    """칸의 선. 쓴 칸 수를 돌려준다"""
    n=0;prop={};reseat()
    for eid,num in m.execute('select id,n from edge'):
        g=geo.get(eid)
        if not g:continue
        x_=feature(eid,num,g);LINE_OUT[eid]=x_['geometry']['coordinates'];prop[eid]=x_['properties'];put(f,x_,eid);n+=1
    for b_ in BRANCH:
        e_=b_['edge']
        if e_ not in LINE_OUT:raise SystemExit(f'track_branch.json: 그리지 않는 칸 {e_}')
        # 가지의 첫 점은 다듬은 제 선 위로 다시 붙인다(끝을 자른 선이면 그 끝까지 잇는다)
        c_=[list(x) for x in b_['coords']];h_=nearest(c_[0][1],c_[0][0],LINE_OUT[e_])
        if h_[0]>0.001:c_=[[round(h_[2],6),round(h_[1],6)]]+c_
        # 속성은 위에서 만든 칸의 것을 쓴다. feature를 다시 부르면 joined가 그 칸의 이음·감사 기록을 한 번 더 센다
        b_['drawn']=c_;put(f,dict(type='Feature',tippecanoe=dict(layer='edge'),properties=dict(prop[e_],br=1),geometry=dict(type='LineString',coordinates=c_)),e_)
    for e_,x_ in linestop_points(False):put(f,x_,e_)
    print('선 끝 이음',joined_n[0],'지나는 선이라 안 이음',passed_n[0],'멀어서 안 이음',len(AUDIT['edge_end_far']),'갈고리 다듬음',len(AUDIT['hook_trimmed']),'OSM 점이라 안 이음',len(AUDIT['join_osm_skipped']))
    return n
with open(gj,'w',encoding='utf-8') as f:
    # 차례를 바꾸지 않는다. 앞 단계가 그린 점(DRAWN·ALT)에 뒤의 선 끝을 잇는다
    HIDG,GPT,SPT,GOSM,osm_points=station_points(f)
    osm_points+=marker_points(f)
    SH,SC_O,shut_of,osm_hub=hub_layers(f)
    osm_walks=walk_layer(f,SH,SC_O,HIDG,GPT,SPT,GOSM)
    n=edge_layer(f)
# rail.pmtiles에 OSM이 하나라도 섞이면 여기서 멈춘다 (ODbL, DESIGN §2.11)
if LEAK:raise SystemExit(f'rail.geojsonl에 OSM 칸·좌표가 {len(LEAK)}개 들어갔습니다(ODbL): {LEAK[:10]}')
print('환승역 통합 노드',len(SH),'승강장 노드',len(shut_of))
# 묶음 중심이 그 역 선에서 멀면 연결선만 허공에 뜬다 (참고)
for h,(la,lo,k) in SH.items():
    nds={x for (hh,_),v in shut_of.items() if hh==h for x in v[2]}
    ds=[nearest(la,lo,geo[e]['coords'])[0] for x in nds for e in at[x] if e in geo]
    if ds and min(ds)>0.15:AUDIT['hub_far'].append(dict(hub=h,nearest_km=round(min(ds),3)))
print('역 점 옮김',len(snap_moved),'최대 %.0fm'%(max(snap_moved)*1000),'OSM 선 위',len(osm_points))
out=os.path.join(BUILD,'rail.pmtiles')
if os.path.exists(out):os.remove(out)
# 선형 출처 표시. 지리원 최적화 벡터 타일은 그 선형을 쓴 칸이 있을 때만 적는다 (国土地理院コンテンツ利用規約, 가공 표시)
RAIL_ATTR='「国土数値情報（鉄道データ）」（国土交通省）を加工して作成'+('／「国土地理院最適化ベクトルタイル（鉄道中心線）」を加工して作成' if any(g_.get('source','').startswith('GSI-RailCL') for g_ in geo.values()) else '')
# 메타데이터에 경로가 남지 않게 build/ 안에서 상대 경로로 부른다.
# --full-detail=14: 가장 큰 줌(z14) 타일의 격자를 4096칸(약 0.5 m)에서 16384칸으로 늘린다. 이웃한 두 타일이 경계를 지나는 선을 따로 반올림해 어긋나던 것이 최대 0.98 → 0.25 m로 준다(파일 +1.8 %). 낮은 줌은 그대로다
subprocess.run(['tippecanoe','-q','-o','rail.pmtiles','-Z3','-z14','--full-detail=14','--no-feature-limit','--no-tile-size-limit','-r1','-n','noriori rail','-A',RAIL_ATTR,'rail.geojsonl'],check=True,cwd=BUILD,env=dict(os.environ,TIPPECANOE_MAX_THREADS='1'))
pmtiles.set_bounds(out)
os.remove(gj)
# OSM 선형과 그 선에 맞춘 점은 ODbL이라 다른 파일과 섞지 않는다 (설계 §2.11). 레이어와 속성은 rail.pmtiles와 같다
oj=os.path.join(BUILD,'rail-osm.geojsonl');oo=os.path.join(BUILD,'rail-osm.pmtiles');no=0
if os.path.exists(oo):os.remove(oo)
if osm:
    with open(oj,'w',encoding='utf-8') as f:
        for eid,num in m.execute('select id,n from edge'):
            g=osm.get(eid)
            if g:x_=feature(eid,num,g);LINE_OUT[eid]=x_['geometry']['coordinates'];f.write(json.dumps(x_,ensure_ascii=False)+'\n');no+=1
        f.writelines(osm_points)
        f.writelines(osm_walks)
        f.writelines(osm_hub)
        f.writelines(json.dumps(x_,ensure_ascii=False)+'\n' for _,x_ in linestop_points(True))
    subprocess.run(['tippecanoe','-q','-o','rail-osm.pmtiles','-Z3','-z14','--full-detail=14','--no-feature-limit','--no-tile-size-limit','-r1','-n','noriori rail osm','-A','© OpenStreetMap contributors','rail-osm.geojsonl'],check=True,cwd=BUILD,env=dict(os.environ,TIPPECANOE_MAX_THREADS='1'))
    pmtiles.set_bounds(oo)
    os.remove(oj)
# 선 끝 이음 점검은 OSM 선까지 쓴 뒤에 남긴다. 한도를 넘어 잇는 행이 한 번도 쓰이지 않았으면(노드가 칸 끝이 아님, 이미 가까움) 알린다
AUDIT['map_join_unused']=sorted(set(JOIN_ALLOW)-JOIN_USED)
AUDIT['osm_drawn']=sorted(set(AUDIT['osm_drawn']))
RAW={e_:shape(e_) for e_ in LINE_OUT}
SRC_={e_:(geo.get(e_) or osm[e_])['coords'] for e_ in LINE_OUT}   # 칸 경계를 맞추기 전의 원천 선
AUDIT.update(measure(m,RAW,LINE_OUT,ENDS,lines_of,life,pos,BRANCH,SRC_))
AUDIT['end_at_dot']=end_offsets(LINE_OUT,ENDS,seat_dot)
AUDIT['seat_lost']=lost({e_:SRC_[e_] for e_ in SEAT},RAW,ENDS,NODE_GRP,overlaps)
AUDIT['ride_gap']=ride_gaps(LINE_OUT,SRC_,ENDS,NODE_GRP,RIDES,overlaps,BRANCH)
# 선로 독점·가지·역 점·덧선·곁가지·원천 이음·점 겹침·순서 감사 (line_audit.py). 실패 여부는 예외 표와 함께 check_geometry가 정한다
now_=collections.defaultdict(set);seq_=collections.defaultdict(list)
for e_,l_ in m.execute("select edge_id,line_id from edge_attr where valid_to='ongoing'"):now_[e_].add(l_)
for r_,_,e_ in m.execute('select route_id,seq,edge_id from route_edge order by route_id,seq'):seq_[r_].append(e_)
span_={n_:(f_,t_) for n_,f_,t_ in m.execute("select node_id,min(valid_from_lo),max(case when valid_to='ongoing' then '9999-12-31' else valid_to_hi end) from route_stop where is_stop=1 group by 1")}
street_={l_ for (l_,) in m.execute("select id from line where type in ('tram','trolley','bus')")}
spots_={n_:[(x_,y_)] for n_,(y_,x_) in pos.items()}
for n_,y_,x_ in m.execute('select node_id,lat,lon from platform'):spots_.setdefault(n_,[]).append((x_,y_))
AUDIT.update(audit_all(RAW,LINE_OUT,ENDS,lines_of,now_,life,DRAWN,DOTS,spots_,seq_,{n_ for n_,(_,t_) in span_.items() if t_>='9999-12-31'},span_,NODE_GRP,
    {e_ for e_ in LINE_OUT if lines_of[e_]&street_},{l_ for l_,t_ in nm.execute("select entity_id,text from name where entity_type='line' and lang='ja'") if t_.endswith('新幹線')},
    json.load(open(os.path.join(ROOT,'data','overrides','shared_track.json'),encoding='utf-8')),
    {(n_,l_):c_ for l_,v_ in json.load(open(os.path.join(ROOT,'data','overrides','n02_station.json'),encoding='utf-8'))['lines'].items() for n_,c_ in v_.items()},SRC_))
json.dump(AUDIT,open(os.path.join(BUILD,'map_audit.json'),'w',encoding='utf-8'),ensure_ascii=False,indent=1)
# 그린 선과 점 그대로. 회귀(tools/dev/regression/shape.py)가 감사 결과가 아니라 이 좌표를 따로 잰다 (배포하지 않음)
json.dump(dict(lines=LINE_OUT,raw=RAW,source={e_:SRC_[e_] for e_ in sorted(SEAT)},branch=[dict(edge=b_['edge'],node=b_['node'],coords=b_['drawn']) for b_ in BRANCH],dots={n_:[[k_,p_[1],p_[0]] for k_,p_,_ in v_] for n_,v_ in sorted(DRAWN.items())}),open(os.path.join(BUILD,'map_lines.json'),'w',encoding='utf-8'),separators=(',',':'))
print('지도 점검',{k:len(v) for k,v in AUDIT.items() if k not in ('osm_drawn','platform_on')})
# 기본 배경은 앱에 넣는다. 인터넷이 없어도 일본 윤곽과 도도부현 경계가 보인다 (설계 §13). 원본은 tools/gen_base.sh
BASE=os.path.join(ROOT,'data','base')
bb=os.path.join(BUILD,'base.pmtiles')
if os.path.exists(bb):os.remove(bb)
# 北方領土·竹島가 배경에 다시 들어오면 멈춘다 (tools/base_exclude.py)
subprocess.run([sys.executable,'-I',os.path.join(os.path.dirname(os.path.abspath(__file__)),'base_exclude.py'),'--check'],check=True)
# outside는 일반 지도(도로·건물)의 가림막이다. 일본 육지를 넓힌 구멍 밖 온 세계를 바다 색으로 덮는다 (tools/gen_base_outside.py, DESIGN §7.2).
# 세계 면이라 z10까지 타일이 많아 이 단계가 2분쯤 걸린다. 같은 타일은 PMTiles가 한 번만 담아 파일은 거의 늘지 않는다
# foreign은 일본 밖 땅(Natural Earth 10m, Public Domain)과 실효 지배 밖이라 land에서 뺀 섬(N03)이다. 이름·국경 없는 흐린 땅 색 한 층 (tools/gen_base_foreign.py).
# 두 파일의 속성은 지문뿐이라 타일에 넣지 않는다(-x)
from base_exclude import FOREIGN_META
BASE_LAYERS=('land.geojson','border.geojson','pref.geojson','outside.geojson','foreign.geojson')
for x in BASE_LAYERS:shutil.copy(os.path.join(BASE,x),os.path.join(BUILD,x))
BASE_ATTR='「国土数値情報（行政区域データ）」（国土交通省）を加工／Natural Earth (Public Domain)'
subprocess.run(['tippecanoe','-q','-o','base.pmtiles','-Z3','-z10','--no-feature-limit','--no-tile-size-limit','--no-tiny-polygon-reduction','-n','noriori base','-A',BASE_ATTR,*[a for k in FOREIGN_META for a in ('-x',k)],*[a for x in BASE_LAYERS for a in ('-L',f'{x[:-8]}:{x}')]],cwd=BUILD,check=True,env=dict(os.environ,TIPPECANOE_MAX_THREADS='1'))
for x in BASE_LAYERS:os.remove(os.path.join(BUILD,x))
for x in os.listdir(BUILD):
    if x.startswith('glyph-') and x.endswith('.pbf'):os.remove(os.path.join(BUILD,x))
# 역 이름에 쓰는 글자의 글리프를 앱에 넣는다. 지도 엔진이 한글도 글리프 파일로 그린다 (tools/gen_glyphs.py)
GLYPHS=sorted(os.listdir(os.path.join(BASE,'glyphs')))
for x in GLYPHS:shutil.copy(os.path.join(BASE,'glyphs',x),os.path.join(BUILD,x))
# 팩에는 앱이 읽는 표와 열만 넣는다(9회차 A08, 10회차 A06·A08). 도구와 시험은 build/master.sqlite를 그대로 본다 (DESIGN §14.1, ARCHITECTURE §4.3)
# 허용 목록과 복사하는 열은 스키마 선언(tools/schema.py의 pack=True 표, 「-」 표시가 없는 열)에서 온다. 여기에 손 목록을 두지 않는다.
# 앱이 새 표·열을 읽기 시작하면 선언을 고치고 생성 파일(pack_contract.g.dart)을 다시 쓴다. 팩 안의 pack_contract 표가 그 팩에 든 표·열이다
def build_pack(PACK):
    """앱에 넣는 master 사본 PACK을 만든다"""
    PACK_TABLES=tuple(t_.name for t_ in schema.tables('master',pack=True))
    if os.path.exists(PACK):os.remove(PACK)
    tmp=PACK+'.tmp';shutil.copy(os.path.join(BUILD,'master.sqlite'),tmp)
    db=sqlite3.connect(tmp)
    _all=[r_[0] for r_ in db.execute("select name from sqlite_master where type='table'")]
    _miss=sorted(set(PACK_TABLES)-set(_all))
    if _miss:raise SystemExit(f'팩 허용 목록의 표가 DB에 없습니다: {_miss}')
    for t in sorted(set(_all)-set(PACK_TABLES)):db.execute(f'drop table "{t}"')
    # 기간 km는 지금 km(노선 시대 km가 있으면 그 값)와 다른 행이 하나라도 있는 칸의 행을 모두 앱에 넣는다. 다른 행만 남기면 값이 돌아온 뒤에 끝난 노선의
    # 「종료 직전 km」(Network._ownedBefore)가 그 앞 값이 된다. 앱은 탑승일 거리에 쓰고, 행이 없는 칸은 지금 값이다 (사용자 결정 2026-12-01)
    db.execute('''delete from edge_km_period where edge_id not in (select p.edge_id from edge_km_period p left join edge_km_era r on r.edge_id=p.edge_id and r.line_id=p.line_id
 left join edge_km k on k.edge_id=p.edge_id where p.m is not coalesce(r.m,k.m))''')
    # 여객 영업 이력이 없는 화물선(rule_class hidden)은 DB에만 둔다(사용자 결정 2026-11-09). 앱 판에서는 그 노선·계통·칸·전용 노드를 뺀다.
    # 분모 단위·정차·이음이 없어도 칸 수명(edge_life)이 남으면 변경 소식·위치 미확인 표식에 나오기 때문이다 (9회차 F)
    # 지울 행은 선언한 참조 열(tools/schema.py의 >표)이 숨긴 대상을 가리키는 행이다. 열 이름을 여기 적어 두면 새 표·열(other_line_id, from_node …)을 놓친다
    HID=schema.hidden_ids(db)
    if HID['line']:
        for k_,v_ in HID.items():
            db.execute(f'create temp table _h_{k_}(id primary key)');db.executemany(f'insert into _h_{k_} values (?)',[(x_,) for x_ in sorted(v_)])
        for t_ in schema.tables('master',pack=True):
            if t_.name in HID:db.execute(f'delete from {t_.name} where id in (select id from _h_{t_.name})');continue
            for c_ in t_.cols:
                if c_.ref in HID:db.execute(f'delete from {t_.name} where {c_.name} in (select id from _h_{c_.ref})')
        db.execute('delete from station_group where id not in (select group_id from node where group_id is not null)')
    db.commit();db.close()
    # 줄인 사본에서 선언대로 새 파일을 만든다: 팩에 넣는 열만, 행은 원래 차례(rowid)대로. 색인·뷰도 선언에서 온다
    tmp2=PACK+'.tmp2'
    if os.path.exists(tmp2):os.remove(tmp2)
    db=sqlite3.connect(tmp2);db.execute('attach ? as src',(tmp,))
    for t_ in schema.tables('master',pack=True):
        c_=','.join(x_.name for x_ in t_.pack_cols())
        db.execute(t_.ddl(pack=True));db.execute(f'insert into {t_.name} ({c_}) select {c_} from src.{t_.name} order by rowid')
        for d_ in t_.index_ddl():db.execute(d_)
    for v_,(_,q_) in schema.VIEWS['master'].items():db.execute(f'create view {v_} as {q_}')
    db.commit();db.execute('detach src')
    # 팩의 표·열·색인·뷰가 선언과 같고, 팩 계약 표가 그 선언과 같은지 본다
    _bad=schema.check_db(db,'master',pack=True)
    if sorted(db.execute('select table_name,column_name,type,required from pack_contract'))!=schema.contract_rows('master'):_bad.append(('pack_contract가 선언과 다름',))
    if dict(db.execute('select key,value from pack_meta')).get('schema_version')!=str(schema.PACK_SCHEMA):_bad.append(('pack_meta의 스키마 판이 선언과 다름',))
    if _bad:raise SystemExit(f'팩이 스키마 선언(tools/schema.py)과 다릅니다: {_bad}')
    # 앱이 받는 두 파일(이 사본과 names.sqlite)끼리 가리키는 대상이 모두 있는가. 컴파일 끝의 검사는 화물선을 빼기 전의 DB만 본다
    _bad=schema.check_refs(db,nm,pack=True)
    if _bad:raise SystemExit(f'팩에 없는 대상을 가리키는 값이 있습니다({len(_bad)}): {_bad[:20]}')
    db.execute('vacuum into ?',(PACK,));db.close();os.remove(tmp);os.remove(tmp2)
PACK=os.path.join(BUILD,'pack-master.sqlite')
build_pack(PACK)
# 지도 파일 셋의 경계가 온 세계인지 해시를 세기 전에 본다 (tools/pmtiles.py)
if _bad:=pmtiles.bad_bounds(BUILD):raise SystemExit(f'지도 파일의 머리 경계가 틀립니다: {_bad}')
files={x:dict(sha256=file_sha256(os.path.join(BUILD,x)),size=os.path.getsize(os.path.join(BUILD,x))) for x in ('names.sqlite','rail.pmtiles','rail-osm.pmtiles','base.pmtiles',*GLYPHS) if os.path.exists(os.path.join(BUILD,x))}
files['master.sqlite']=dict(sha256=file_sha256(PACK),size=os.path.getsize(PACK))
man=dict(edition=EDITION,schema_version=schema.PACK_SCHEMA,min_app_build=schema.MIN_APP_BUILD,files=files)
json.dump(man,open(os.path.join(BUILD,'manifest.json'),'w',encoding='utf-8'),ensure_ascii=False,indent=1)
# 매니페스트가 새로 쓰였으니 옛 서명은 맞지 않는다. 판을 낼 때 tools/sign_manifest.py로 다시 서명한다
if os.path.exists(os.path.join(BUILD,'manifest.json.sig')):os.remove(os.path.join(BUILD,'manifest.json.sig'))
print('tiles',n,os.path.getsize(out),'osm',no,os.path.getsize(oo) if no else 0)
