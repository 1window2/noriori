# -*- coding: utf-8 -*-
# 현행 구간의 선형과 역 위치를 재고, 기준을 넘는 항목이 있으면 exit 1로 실패한다
# 예외는 data/overrides/geometry_exceptions.json에 사유와 함께 적은 것만 허용한다. 쓰이지 않는 예외도 실패다
# build/master.sqlite와 data/source만 읽으므로 data/imports가 없는 체크아웃에서도 돈다
import sys,os,re,json,math,sqlite3,collections
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from lib import *
from common import decode_polyline,open_ro
from map_points import nearest
from line_ends import side_spur,point_gap_m
from line_gaps import Seats
from line_audit import dist as dist_m
GAP_LINE=.02   # 같은 노선의 이웃 끝 간격 (km)
GAP_ANY=.3     # 다른 노선까지 포함한 이웃 끝 간격 (km)
END=.3         # 끝점과 역의 거리 (km)
PLAT=.8        # 끝을 그 노선의 N02 승강장에 맞춘 구간은 공유 노드 좌표와 이만큼 떨어질 수 있다 (km)
TRACK=.3       # 역과 자기 구간 선로의 거리 (km)
SPIKE=.05      # 되돌아가는 꺾임으로 볼 다리 길이 (km)
m=open_ro(os.path.join(BUILD,'master.sqlite'))
cur={r[0] for r in m.execute("select distinct edge_id from edge_attr where valid_to='ongoing'")}
# 나뉜 역(station_split)의 같은 km 점 칸은 컴파일이 두 노드 좌표 직선으로 만드는 0 km 칸이라 원본(data/source)에 없다 (11회차 S1)
if m.execute("select 1 from sqlite_master where type='table' and name='station_split'").fetchone():
    cur-={r[0] for r in m.execute("select edge_id from station_split where edge_id is not null")}
edges={e['id']:e for e in load('edges')}
# 컴파일이 칸에 분기점을 끼워 나눈 칸(edge_insert, 5번 결정 2026-11-20)은 원본에 없다. 나누기 전 원본 칸이 원본 선형으로 검사된다
cur&=set(edges)
km={k['edge']:k['km'] for k in load('km')}
geo={g['edge']:g for g in load('geometry')}
pos={p['node']:(p['lon'],p['lat']) for p in load('positions') if p.get('lat') is not None}
ln={l['id']:l['name_ja'] for l in load('lines')}
ja={}
for x in load('names'):
    if x['entity_type']=='node' and x['lang']=='ja' and x['id'] not in ja and not x.get('line') and not x.get('valid_to'):ja[x['id']]=x['text']
stop={r[0] for r in m.execute("select distinct node_id from route_stop where is_stop=1 and valid_to='ongoing'")}
def d(a,b):
    p=math.radians((a[1]+b[1])/2)
    return math.hypot((a[1]-b[1])*111.0,(a[0]-b[0])*111.0*math.cos(p))
def L(c):return sum(d(a,b) for a,b in zip(c,c[1:]))
def dseg(p,a,b):
    cs=math.cos(math.radians(p[1]))
    ax,ay=(a[0]-p[0])*cs,a[1]-p[1];bx,by=(b[0]-p[0])*cs,b[1]-p[1]
    ex,ey=bx-ax,by-ay;t=max(0,min(1,-(ax*ex+ay*ey)/((ex*ex+ey*ey) or 1e-18)))
    return 111.0*math.hypot(ax+t*ex,ay+t*ey)
def dline(p,c):return min(dseg(p,a,b) for a,b in zip(c,c[1:]))
def name(e):
    # 컴파일이 분기점을 끼워 나눈 칸(edge_insert)은 원본 칸 표에 없다. 타일 감사(tile_turn·tile_needle)가 그런 칸도 본다
    if e not in edges:return f"칸 {e}"
    x=edges[e];return f"{ln[x['seed_line']]} {ja.get(x['a'],x['a'])}~{ja.get(x['b'],x['b'])}"
F=collections.defaultdict(list)    # 검사 이름 → (대상, 설명)
adj=collections.defaultdict(list)
LEN={};RAT=[]
for e in sorted(cur):
    x=edges[e];k=km.get(e) or 0
    for n in (x['a'],x['b']):
        adj[n].append(e)
        if n not in pos:F['nopos'].append((n,f"{ja.get(n,n)} 좌표 없음"))
    g=geo.get(e)
    if not g:F['none'].append((e,f"{name(e)} {k}km 선형 없음"));continue
    c=g['coords'];l=L(c)
    if '新幹線' in ln[x['seed_line']]:
        A,B=pos.get(x['a']),pos.get(x['b'])
        if A and B and l>1.4*d(A,B)+1:F['ratio'].append((e,f"{name(e)} 신칸센 직선 {d(A,B):.2f} 길이 {l:.2f}"))
    else:
        LEN[e]=l
        if k and not(.8*k-.2<=l<=1.2*k+.2):RAT.append((e,f"{name(e)} 영업 {k} 길이 {l:.2f} {g['source']}"))
    pl=g.get('plat','')
    for n,p,t in ((x['a'],c[0],'a'),(x['b'],c[-1],'b')):
        if n in pos and d(pos[n],p)>(PLAT if t in pl else END):F['end'].append((e,f"{name(e)} {ja.get(n,n)} 끝점 {d(pos[n],p):.2f}km"))
    for a,b,q in zip(c,c[1:],c[2:]):
        u=(a[0]-b[0],a[1]-b[1]);v=(q[0]-b[0],q[1]-b[1])
        cs=math.cos(math.radians(b[1]))
        if d(a,b)>SPIKE and d(b,q)>SPIKE:
            dot=u[0]*v[0]*cs*cs+u[1]*v[1];nn=math.hypot(u[0]*cs,u[1])*math.hypot(v[0]*cs,v[1])
            if nn and dot/nn>.5:F['spike'].append((e,f"{name(e)} 되돌아감 ({b[1]:.5f},{b[0]:.5f}) {g['source']}"))
# 신호장·분기점·화물역은 승객이 타고 내리는 역이 아니다. 그 km는 장내 중심 같은 명목값이고, 그 노드에서 나눈 구간에는
# 이웃 역 쪽 km 어긋남(名古屋 이전 뒤에도 그대로 둔 km 등)이 한쪽에 몰린다. 그런 노드에서 같은 노선의 두 구간만 만나면
# 둘을 이은 영업km 합과 선형 길이 합으로 다시 재고, 이어서도 벗어날 때만 실패로 둔다
NK={n_['id']:n_.get('kind') for n_ in load('nodes')}
UF={}
def root(e):
    while UF.get(e,e)!=e:e=UF[e]
    return e
for n_,es_ in adj.items():
    if NK.get(n_) not in ('signal','junction','freight'):continue
    bl=collections.defaultdict(list)
    for e_ in es_:bl[edges[e_]['seed_line']].append(e_)
    for v_ in bl.values():
        if len(v_)==2 and all(x in LEN for x in v_):UF[root(v_[0])]=root(v_[1])
GRP=collections.defaultdict(list)
for e_ in LEN:GRP[root(e_)].append(e_)
for e_,s_ in RAT:
    g_=GRP[root(e_)]
    if len(g_)>1:
        K_=sum(km.get(x) or 0 for x in g_);L_=sum(LEN[x] for x in g_)
        if .8*K_-.2<=L_<=1.2*K_+.2:F['ratio_joined'].append((e_,s_));continue
    F['ratio'].append((e_,s_))
def endof(e,n):
    c=geo[e]['coords'];return c[0] if edges[e]['a']==n else c[-1]
def isplat(e,n):return ('a' if edges[e]['a']==n else 'b') in geo[e].get('plat','')
for n in sorted(adj):
    es=[e for e in adj[n] if e in geo]
    for i,e1 in enumerate(es):
        for e2 in es[i+1:]:
            if edges[e1]['a']==edges[e1]['b'] or edges[e2]['a']==edges[e2]['b']:continue
            g_=d(endof(e1,n),endof(e2,n))
            same=edges[e1]['seed_line']==edges[e2]['seed_line']
            bp=isplat(e1,n) and isplat(e2,n)
            if (same and g_>GAP_LINE) or g_>(PLAT if bp else GAP_ANY):F['gap'].append((n,f"{ja.get(n,n)} {name(e1)} / {name(e2)} 간격 {g_:.3f}km",{edges[e1]['seed_line'],edges[e2]['seed_line']},round(g_*1000)))
    if n in pos and es:
        t=min(dline(pos[n],geo[e]['coords']) for e in es)
        if t>(PLAT if any(isplat(e,n) for e in es) else TRACK):F['track'].append((n,f"{ja.get(n,n)} 자기 선로까지 {t:.2f}km"))
# 남의 노선 위로 나온 곁가지 (side_spur, 1.3.0). 원본의 역 좌표가 옆을 지나거나 엇갈리는 다른 노선 위에 있으면 두 칸이 함께 그 자리까지 갔다 돌아오고,
# 역 점은 「제 노선의 칸 위」에 있으면서도 남의 노선 위에 찍힌다(伊予鉄道 大手町駅前: 엇갈리는 高浜線 위 17 m). 두 칸이 함께 나온 곁가지의 끝이 다른 노선에서 5 m 안이고
# 그 자리를 지나는 제 노선이 달리 없으면 실패다. 여러 노선이 한 노드를 함께 쓰는 옛 전차 교차점은 제 다른 노선이 그 자리를 지나므로 걸리지 않는다.
# 다른 노선은 때를 가리지 않는다: 지도는 폐선과 지금 선을 함께 그린다(国鉄 新湊線 吉久·中伏木가 뒤에 생긴 高岡軌道線 정류장 자리에 섰다)
SPUR_ON=5.0
_life={e_:(f_,t_) for e_,f_,t_ in m.execute("select edge_id,min(valid_from_lo),max(case when valid_to='ongoing' then '9999-12-31' else valid_to_hi end) from edge_life group by 1")}
_own=collections.defaultdict(set)
for l_,e_ in m.execute("select distinct a.line_id,a.edge_id from edge_attr a join line l on l.id=a.line_id where l.rule_class is not 'hidden'"):_own[e_].add(l_)
_meet=lambda a,b:a in _life and b in _life and max(_life[a][0],_life[b][0])<min(_life[a][1],_life[b][1])
_cell=collections.defaultdict(set)
for e_,g_ in geo.items():
    if e_ in _own:
        for (x0,y0),(x1,y1) in zip(g_['coords'],g_['coords'][1:]):
            for i_ in range(math.floor(min(x0,x1)*500),math.floor(max(x0,x1)*500)+1):
                for j_ in range(math.floor(min(y0,y1)*500),math.floor(max(y0,y1)*500)+1):_cell[i_,j_].add(e_)
# 칸의 두 끝은 완성 DB에서 읽는다: 컴파일이 나눈 노드(node_split)는 원본 칸 표에 없다
_ends={e_:(a_,b_) for e_,a_,b_ in m.execute('select id,from_node,to_node from edge')}
_touch=collections.defaultdict(list)
for e_,(a_,b_) in sorted(_ends.items()):
    if e_ in geo and e_ in _own and e_ in edges and a_!=b_:_touch[a_].append(e_);_touch[b_].append(e_)
_from=lambda e_,n_:geo[e_]['coords'] if _ends[e_][0]==n_ else geo[e_]['coords'][::-1]
for n_,es_ in sorted(_touch.items()):
    for i_,a_ in enumerate(es_):
        for b_ in es_[i_+1:]:
            if not _own[a_]&_own[b_] or not _meet(a_,b_):continue
            s_=side_spur(_from(a_,n_),_from(b_,n_))
            if not s_:continue
            p_=_from(a_,n_)[0];mine=set().union(*(_own[x_] for x_ in es_))
            if any(point_gap_m(p_,geo[x_]['coords'])<=SPUR_ON for x_ in es_ if x_ not in (a_,b_)):continue
            on_=sorted({l_ for i2 in (-1,0,1) for j2 in (-1,0,1) for x_ in _cell[math.floor(p_[0]*500)+i2,math.floor(p_[1]*500)+j2]
                if not _own[x_]&mine and point_gap_m(p_,geo[x_]['coords'])<=SPUR_ON for l_ in _own[x_]})
            if on_:F['side_spur'].append((n_,f"{ja.get(n_,n_)} {name(a_)} / {name(b_)} 곁가지 {s_[0]:.0f} m가 {'·'.join(ln.get(l_,l_) for l_ in on_)} 위로 나감"))
# OSM 선형은 ODbL이라 master.sqlite에 들어가면 안 된다 (설계 §2.11)
leak=[g['edge'] for g in geo.values() if g['source']=='osm' and m.execute('select 1 from edge_shape where edge_id=?',(g['edge'],)).fetchone()]
F['license']=[(e,f'{name(e)} OSM 선형이 edge_shape에 있음') for e in leak]
F['license']+=[(r[0],'좌표 출처가 OSM') for r in m.execute("select node_id from node_position where source like '%osm%'")]
# 지도 타일에 현행 칸이 빠짐없이 제 길이로 들어갔나 (11회차 1차 전수 점검 D2: 컴파일이 분기점을 끼워 나눈 칸 13개가 rail.pmtiles에 없고 원래 칸이 나누기 전 길이로 그려졌다).
# 컴파일한 DB의 현행 칸(edge_attr 영업 중, 운휴 포함) 가운데 0 km 칸(나뉜 역 같은 km 점)을 뺀 모든 칸 번호 n이 rail.pmtiles나 rail-osm.pmtiles의 z14 edge 층에 있어야 한다(tile).
# 배포 선형(edge_shape, OSM 제외)이 있는 칸은 z14 타일에서 잰 길이가 그 선형 길이와 맞아야 한다(tile_len): 선 끝을 역 점까지 잇는 몫(한쪽 0.35 km)과 단순화를 넘게 다르면 다른 선형이 그려진 것이다.
# 타일이 없으면(tippecanoe 없음) 재지 않고 알린다. 그때는 타일 검사에만 쓰는 예외도 쓰이지 않은 것으로 세지 않는다
TILE_CHECKS={'tile','tile_len','tile_gap','tile_gap_old','tile_back','tile_turn','tile_needle','station_rep','walk_end','platform_closed','hub_sc','own_dot','dot_cover','link_gap','join_far','cross_gap','shared_gap','tile_seam','link_far','track_theft','branch_station','official_site','dot_off_own','end_leg','tile_back_old','source_step','dot_overlap','dot_order','bounds','link_split','kink','end_at_dot','ride_gap','seat_lost'}
TILE_EXTRA=.75    # 두 끝 이음(0.35 km씩)과 여유 (km)
TILE_RATIO=.05
TILES={}
TPC=collections.defaultdict(list)    # 칸 번호 -> z14 타일 조각(경위도)
TEND=collections.defaultdict(list)   # 칸 번호 -> 조각 끝 [(경위도, 타일 안쪽인가)]
TILE_END={}  # 현행 칸 -> z14 타일 [앞 노드 쪽 끝, 뒤 노드 쪽 끝] (경위도)
TILE_GAP_OLD={}  # 옛 칸이 낀 쌍의 같은 값(12회차 2-2, tile_gap_old)
TILE_GAP={}  # 「노드|칸|상대 칸」 -> 그 칸의 그 노드 쪽 z14 끝이 상대 칸 z14 선에서 떨어진 거리(m). 회귀 대조(tilegap)가 읽는다
TBR=set()   # 연결 가지가 그려진 칸 번호
TSEAM=collections.defaultdict(list)  # (축, 경계 번호, 가로 타일 번호, 칸 번호) -> [(경계의 어느 쪽 타일인가, 경계 위 자리(타일 폭 = 1), 경계와의 각)] (tile_seam)
TILE_KM={}   # 현행 칸 -> z14 타일에서 잰 길이(km). 회귀 대조(tilelen)가 읽는다
TILE_TURN={} # 현행 칸 -> z14 앞뒤 35 m 창에서 가장 크게 꺾인 [각, 위도, 경도] (45° 넘는 칸만). 12회차 급꺾임 감사(tile_turn)
TILE_NEEDLE={}  # 「칸|꼭짓점 번호」 또는 「노드|칸|칸」 -> z14 겹쳐 되돌아오는 바늘 [겹친 m, 되돌아간 각] (3 m 넘는 곳만). 12회차 바늘 감사(tile_needle)
TILE_BACK={} # 「노드|칸」 -> z14 타일 선 끝 바늘 [지나친 길이 m, 벌어짐 m, 꺾인 각]. 회귀 대조(tileback)가 읽는다
TILE_ST={}   # 역 점 노드 -> z14 타일 station 층 [경도, 위도, ja, ko, en] (타일 안쪽 점만, 버퍼 점 제외)
TILE_STATION={}  # 노드가 둘 이상인 역 묶음 -> z14 묶음 점 [대표 노드, 경도, 위도, ja]. 회귀 대조(tilestation)가 읽는다
TILE_CLOSED={}  # 폐역 점(closed 1, 숨기지 않음)의 대표 노드 -> z14 점 [경도, 위도]. 회귀 대조(closeddot)가 읽는다
TILE_STP={}  # 역 점 노드 -> z14 station 속성
TILE_HUB={}  # (환승역 배치, sc) -> z14 hubnode 점 (경위도, 파일). sc는 폐선 섞인 환승역의 두 벌('a' 모든 승강장, 'o' 지금 승강장만), 섞이지 않으면 ''
TILE_HUBP={} # (환승역 배치, sc) -> z14 hubnode 속성
TILE_PLAT={} # (환승역 배치, 승강장 묶음) -> z14 platform 속성
TILE_STF={}  # 역 점 노드 -> 그 점이 든 파일
TILE_WALK=collections.defaultdict(list)  # (a, b, 파일, sc) -> z14 walk 조각의 참 끝(타일 안쪽 끝) 경위도
TILE_STSH=set()  # 숨긴 역 점(sh=1, 환승역 배치가 대신 그림)의 대표 노드
OWN_DOT={}    # 「노드|노선」 -> [폐선을 끈 화면, 켠 화면에서 그 노선 z14 선에 가장 가까운 보이는 제 점의 거리 m (없으면 -1)]. 회귀 대조(owndot)가 읽는다
TILE_DOT=[]   # z14 지도 점 [(층, 경위도, 노드 목록 또는 역 묶음 대표 노드, closed, sc, sh)] (own_dot·dot_cover)
WALK_END={}  # 「a|b」 -> 두 끝 가운데 그 역 점에서 더 떨어진 거리(m). 회귀 대조가 읽을 수 있게 남긴다
_tf=[os.path.join(BUILD,x) for x in ('rail.pmtiles','rail-osm.pmtiles')]
if os.path.exists(_tf[0]):
    import pmtiles,mvt
    for p_ in _tf:
        if not os.path.exists(p_):continue
        r_=pmtiles.Reader(p_);z_=r_.maxz
        for _,x_,y_,b_ in r_.tiles(z_):
            dec_=mvt.decode(b_,want={'edge','station','walk','hubnode','platform'})
            if dec_.get('station'):
                sx_,sf_=dec_['station']
                for gt_,pr_,ps_ in sf_:
                    if gt_!=1 or 'node' not in pr_:continue
                    for q_ in ps_:
                        if 0<=q_[0]<sx_ and 0<=q_[1]<sx_:
                            TILE_ST[pr_['node']]=[*mvt.to_lonlat(z_,x_,y_,sx_,*q_),pr_.get('ja'),pr_.get('ko'),pr_.get('en')];TILE_STF[pr_['node']]=os.path.basename(p_);TILE_STP[pr_['node']]=pr_
                            if pr_.get('sh'):TILE_STSH.add(pr_['node'])
                            TILE_DOT.append(('station',mvt.to_lonlat(z_,x_,y_,sx_,*q_),pr_['node'],pr_.get('closed',0),pr_.get('sc') or '',pr_.get('sh',0)))
            if dec_.get('hubnode'):
                sx_,sf_=dec_['hubnode']
                for gt_,pr_,ps_ in sf_:
                    if gt_!=1 or 'sh' not in pr_:continue
                    for q_ in ps_:
                        if 0<=q_[0]<sx_ and 0<=q_[1]<sx_:
                            k_=(pr_['sh'],pr_.get('sc') or '');TILE_HUB[k_]=(mvt.to_lonlat(z_,x_,y_,sx_,*q_),os.path.basename(p_));TILE_HUBP[k_]=pr_
                            TILE_DOT.append(('hubnode',mvt.to_lonlat(z_,x_,y_,sx_,*q_),tuple((pr_.get('nodes') or '').split(',')),pr_.get('closed',0),pr_.get('sc') or '',0))
            if dec_.get('platform'):
                sx_,sf_=dec_['platform']
                for gt_,pr_,ps_ in sf_:
                    if gt_!=1 or 'sh' not in pr_:continue
                    for q_ in ps_:
                        if 0<=q_[0]<sx_ and 0<=q_[1]<sx_:
                            TILE_PLAT[(pr_['sh'],pr_['c'])]=pr_
                            TILE_DOT.append(('platform',mvt.to_lonlat(z_,x_,y_,sx_,*q_),tuple((pr_.get('nodes') or '').split(',')),pr_.get('closed',0),pr_.get('sc') or '',0))
            if dec_.get('walk'):
                wx_,wf_=dec_['walk']
                for gt_,pr_,ls_ in wf_:
                    if gt_!=2:continue
                    for l_ in ls_:
                        for pc_ in mvt.clip_line(l_,wx_):
                            for q_ in (pc_[0],pc_[-1]):
                                if 0<q_[0]<wx_ and 0<q_[1]<wx_:TILE_WALK[(pr_['a'],pr_['b'],os.path.basename(p_),pr_.get('sc') or '')].append(mvt.to_lonlat(z_,x_,y_,wx_,*q_))
            lay_=dec_.get('edge')
            if not lay_:continue
            ext_,fs_=lay_
            for gt_,pr_,ls_ in fs_:
                if gt_!=2:continue
                if pr_.get('br'):TBR.add(pr_['n']);continue   # 연결 가지(track_branch.json)는 칸의 길이·끝으로 세지 않는다
                TILES.setdefault(pr_['n'],0.0)
                # 타일 가장자리(버퍼까지 그린 선이 0·1을 지나는 자리)
                for l_ in ls_:
                    for (u0_,v0_),(u1_,v1_) in zip(l_,l_[1:]):
                        for ax_,(a0_,a1_,c0_,c1_) in enumerate(((u0_,u1_,v0_,v1_),(v0_,v1_,u0_,u1_))):
                            for sd_ in (0,1):
                                if (a0_-sd_*ext_)*(a1_-sd_*ext_)<0 or (a0_!=sd_*ext_ and a1_==sd_*ext_):
                                    c2_=(c0_+(sd_*ext_-a0_)/(a1_-a0_)*(c1_-c0_))/ext_
                                    if 0<=c2_<=1:TSEAM[(ax_,(x_ if ax_==0 else y_)+sd_,y_ if ax_==0 else x_,pr_['n'])].append((1-sd_,c2_,math.atan2(abs(a1_-a0_),abs(c1_-c0_))))
                for l_ in ls_:
                    for pc_ in mvt.clip_line(l_,ext_):
                        ll_=[mvt.to_lonlat(z_,x_,y_,ext_,*q_) for q_ in pc_];l0_=L(ll_);TILES[pr_['n']]+=l0_
                        # 경계에 한 점으로만 닿은 조각(길이 0)은 끝으로 세지 않는다. 경계에 놓인 참 끝이 이웃 타일 버퍼 조각과 짝지어 사라진다
                        if l0_<1e-9:continue
                        TPC[pr_['n']].append(ll_)
                        # 조각 끝이 타일 안쪽이면 선의 참 끝이다(타일 경계 끝은 이웃 타일 조각으로 이어짐)
                        for j_,q_ in ((0,pc_[0]),(-1,pc_[-1])):TEND[pr_['n']].append((ll_[j_],0<q_[0]<ext_ and 0<q_[1]<ext_))
        r_.close()
    _shape={e_:decode_polyline(s_,order='lonlat') for e_,s_ in m.execute('select edge_id,polyline from edge_shape')}
    # 타일을 만들 때 칸 경계를 역 점으로 옮긴 칸(tools/line_seat.py)은 옮긴 선과 견준다. 옮기면서 선로가 사라지지 않았는지는 seat_lost가 본다
    _ml=os.path.join(BUILD,'map_lines.json');_seat={}
    if os.path.exists(_ml):
        _seat=json.load(open(_ml,encoding='utf-8'));_seat={e_:_seat['raw'][e_] for e_ in _seat.get('source',())}
        _shape.update({e_:_seat[e_] for e_ in _seat if e_ in _shape})
    for e_,n_,k_ in m.execute("select e.id,e.n,k.m from edge e left join edge_km k on k.edge_id=e.id where e.id in (select edge_id from edge_attr where valid_to='ongoing') order by e.n"):
        if not k_:continue
        if n_ in TILES:TILE_KM[e_]=round(TILES[n_],3)
        if n_ not in TILES:F['tile'].append((e_,f"칸 {n_} ({k_/1000} km) 지도 타일에 없음"));continue
        if e_ in _shape:
            s_=L(_shape[e_]);t_=TILES[n_]
            if abs(t_-s_)>TILE_EXTRA+TILE_RATIO*s_:F['tile_len'].append((e_,f"칸 {n_} 선형 {s_:.3f} km, 타일 {t_:.3f} km"))
    # 지도 타일 끝 틈 (11회차 1차 동결 재계산 F1·F2). 현행 칸 쌍이 한 노드에서 만나면 z14 타일에서 두 칸 가운데 하나의 그 노드 쪽 끝이 상대 칸 선에서 1 m 안이어야 한다(tile_gap).
    # 본선은 역 점까지 가고 갈래는 그 앞에서 갈라지는 역(松島: 高城町 쪽)이 있어 양쪽 모두에 묻지 않는다. 이어 타는 쌍의 틈은 ride_gap이, 끝과 역 점은 end_at_dot이 따로 본다
    # 대상은 (1) 지금 노선을 함께 하는 같은 노선 칸 쌍 (2) 분기점·신호장 노드(kind junction·signal)의 모든 현행 칸 쌍이다. 0 km 칸(나뉜 역 같은 km 점)은 뺀다.
    # 칸의 두 타일 끝은 원본 선형(컴파일이 나눈 칸은 같은 함수로 나눈 선형)의 앞·뒤 끝에 짝지어 정한다. 타일 좌표 단위(z14 약 0.6 m)라 1 m를 문턱으로 둔다
    from rules import edge_insert_geo
    _MP={n_:(lo_,la_) for n_,la_,lo_ in m.execute('select node_id,lat,lon from node_position where lat is not null')}
    _ME={e_:(a_,b_) for e_,a_,b_ in m.execute('select id,from_node,to_node from edge')}
    _MN=dict(m.execute('select id,n from edge'))
    _SG={g_['edge']:g_ for g_ in load_geo()}
    _SG.update(edge_insert_geo(_SG,_MP,_ME))
    for g_ in geo.values():_SG.setdefault(g_['edge'],g_)
    _CL=collections.defaultdict(set)
    for e_,l_ in m.execute("select edge_id,line_id from edge_attr where valid_to='ongoing'"):_CL[e_].add(l_)
    _ZERO={r_[0] for r_ in m.execute("select edge_id from station_split where edge_id is not null")} if m.execute("select 1 from sqlite_master where type='table' and name='station_split'").fetchone() else set()
    _NKD=dict(m.execute('select id,kind from node'))
    def _tends(e_):
        """칸 e_의 z14 타일 (앞 노드 쪽 끝, 뒤 노드 쪽 끝). 원본 선형 앞·뒤 끝과의 거리 합이 가장 작은 짝"""
        te_=TEND.get(_MN.get(e_)) or []
        c_=[p_ for p_,ins_ in te_ if ins_]
        if len(c_)<2:
            # 참 끝이 타일 경계에 딱 놓이면 안쪽 끝으로 잡히지 않는다. 경계 끝 가운데 이웃 타일 조각 끝과 짝이 없는 것도 참 끝이다
            bd_=[p_ for p_,ins_ in te_ if not ins_]
            c_+=[p_ for i_,p_ in enumerate(bd_) if not any(j_!=i_ and d(p_,q_)<2e-4 for j_,q_ in enumerate(bd_))]
        src_=_seat.get(e_) or (_SG.get(e_) or {}).get('coords')
        if len(c_)<1 or not src_:return None
        if len(c_)==1:return (c_[0],c_[0])
        return min(((p_,q_) for i_,p_ in enumerate(c_) for j_,q_ in enumerate(c_) if i_!=j_),key=lambda x_:d(x_[0],src_[0])+d(x_[1],src_[-1]))
    def _dl(p_,e_):
        best_=1e9
        for pc_ in TPC.get(_MN.get(e_),()):
            lo0_=min(q_[0] for q_ in pc_);lo1_=max(q_[0] for q_ in pc_);la0_=min(q_[1] for q_ in pc_);la1_=max(q_[1] for q_ in pc_)
            if p_[0]<lo0_-.01 or p_[0]>lo1_+.01 or p_[1]<la0_-.01 or p_[1]>la1_+.01:continue
            for a_,b_ in zip(pc_,pc_[1:]):best_=min(best_,dseg(p_,a_,b_)*1000)
        return best_
    _ATN=collections.defaultdict(set)
    for e_ in _CL:
        if e_ in _ZERO or e_ not in _ME or _ME[e_][0]==_ME[e_][1] or _MN.get(e_) not in TPC:continue
        for n_ in _ME[e_]:_ATN[n_].add(e_)
    _TE={}
    for n_ in sorted(_ATN):
        es_=sorted(_ATN[n_]);jn_=_NKD.get(n_) in ('junction','signal')
        for e1_ in es_:
            if e1_ not in _TE:_TE[e1_]=_tends(e1_)
            if not _TE[e1_]:continue
            p_=_TE[e1_][0 if _ME[e1_][0]==n_ else 1]
            for e2_ in es_:
                if e2_==e1_ or not (jn_ or _CL[e1_]&_CL[e2_]):continue
                if e2_ not in _TE:_TE[e2_]=_tends(e2_)
                g_=min([_dl(p_,e2_)]+([_dl(_TE[e2_][0 if _ME[e2_][0]==n_ else 1],e1_)] if _TE[e2_] else []));TILE_GAP[f'{n_}|{e1_}|{e2_}']=round(g_,1)
                if g_>1.0:F['tile_gap'].append((n_,f"{ja.get(n_,n_)} 칸 {_MN[e1_]} 끝이 칸 {_MN[e2_]} 선에서 {g_:.1f} m ({'분기점·신호장' if jn_ else '같은 노선'})"))
    # 옛 칸 끝 틈 (12회차 2-2). 위 잣대를 옛 칸(폐선·옛 구간, 지금 영업하지 않는 칸)이 낀 쌍에도 건다: 한 노드에서 만나는 두 칸이
    # 어느 시기든 같은 노선을 함께 했거나 그 노드가 분기점·신호장이면, 두 칸 가운데 하나의 그 노드 쪽 z14 끝이 상대 칸 선에서 1 m 안이어야 한다(tile_gap_old).
    # 대상은 옛 칸끼리의 쌍이다. 현행 칸과 만나는 옛 칸 끝은 그 역 노드 점에서 끝나고 현행 칸은 제 승강장 끝에서 끝나 자리가 달라도 정상이라 뺀다.
    # 현행 칸끼리의 쌍은 위 tile_gap 몫이다. 결과는 check_geometry.json의 tile_gap_old에 남긴다
    _AL=collections.defaultdict(set)
    for e_,l_ in m.execute("select edge_id,line_id from edge_attr"):_AL[e_].add(l_)
    _ATO=collections.defaultdict(set)
    for e_ in _AL:
        if e_ in _ZERO or e_ not in _ME or _ME[e_][0]==_ME[e_][1] or _MN.get(e_) not in TPC:continue
        for n_ in _ME[e_]:_ATO[n_].add(e_)
    for n_ in sorted(_ATO):
        es_=sorted(_ATO[n_]);jn_=_NKD.get(n_) in ('junction','signal')
        if all(e_ in _CL for e_ in es_):continue
        for e1_ in es_:
            if e1_ not in _TE:_TE[e1_]=_tends(e1_)
            if not _TE[e1_]:continue
            p_=_TE[e1_][0 if _ME[e1_][0]==n_ else 1]
            for e2_ in es_:
                if e2_==e1_ or e1_ in _CL or e2_ in _CL or not (jn_ or _AL[e1_]&_AL[e2_]):continue
                # 상대 칸이 이 칸의 선 중간에서 갈라져 나오면 끝이 멀어도 이어져 있다(교차점에서 다른 노선으로 가는 접속 곡선)
                if e2_ not in _TE:_TE[e2_]=_tends(e2_)
                g_=min([_dl(p_,e2_)]+([_dl(_TE[e2_][0 if _ME[e2_][0]==n_ else 1],e1_)] if _TE[e2_] else []));TILE_GAP_OLD[f'{n_}|{e1_}|{e2_}']=round(g_,1)
                if g_>1.0:F['tile_gap_old'].append((n_,f"{ja.get(n_,n_)} 옛 칸 {_MN[e1_]} 끝이 칸 {_MN[e2_]} 선에서 {g_:.1f} m ({'분기점·신호장' if jn_ else '같은 노선'})"))
    # 현행 칸의 z14 타일 두 끝(앞 노드 쪽, 뒤 노드 쪽). 회귀 대조(tileend)가 제 선형 끝과 견준다(역 점까지 갔다 되돌아오는 끝)
    for e_ in sorted(_CL):
        if e_ not in _TE and _MN.get(e_) in TPC:_TE[e_]=_tends(e_)
        if _TE.get(e_):TILE_END[e_]=[[round(v_,7) for v_ in p_] for p_ in _TE[e_]]
    # 지도 타일 선 끝 바늘 (11회차 독립 전수 점검 G1). 선 끝을 역 점에 이을 때 선이 역 점을 지나쳐 더 나간 뒤 역 점으로 되돌아오면 끝에 바늘 같은 뾰족한 갈고리가 생긴다.
    # 현행 칸의 z14 타일 참 끝 E(그 노드 쪽, _tends)에서 선을 따라가며 E에 가장 가까운 선 위 점 Q를 찾는다(E 다음 꼭짓점 V부터, 이웃 타일 조각을 이어 400 m까지).
    # V에서 Q까지 선 길이(지나친 길이)가 TB_RUN(25 m)을 넘고, E가 그 선에서 TB_OFF(5 m) 넘게 떨어져 있고(바늘이 벌어져 보임),
    # E→V 방향과 V→Q 방향이 TB_ANG(120°) 넘게 꺾이면(되돌아옴) 실패다(tile_back). 3 m 넘게 지나친 끝은 결과(check_geometry.json의 tile_back)에 남아 회귀 대조가 읽는다
    TB_RUN,TB_OFF,TB_ANG,TB_REACH=25.0,5.0,120.0,400.0
    _PE=collections.defaultdict(list)   # 칸 번호 -> [(조각 번호, 0|-1, 끝 경위도)]
    for n0_,pcs_ in TPC.items():
        for i_,pc_ in enumerate(pcs_):_PE[n0_]+=[(i_,0,pc_[0]),(i_,-1,pc_[-1])]
    def _chain(n0_,e0_):
        """칸 번호 n0_의 타일 조각에서 끝 e0_부터 TB_REACH m까지 이은 선(경위도)"""
        pcs_=TPC.get(n0_) or []
        st_=[(i_,j_) for i_,j_,p_ in _PE[n0_] if d(p_,e0_)*1000<.5]
        if not st_:return None
        i_,j_=st_[0];used_={i_};pts_=list(pcs_[i_] if j_==0 else pcs_[i_][::-1])
        while L(pts_)*1000<TB_REACH:
            nx_=[(k_,jj_) for k_,jj_,p_ in _PE[n0_] if k_ not in used_ and d(p_,pts_[-1])*1000<2.0]
            if not nx_:break
            k_,jj_=nx_[0];used_.add(k_);pts_+=list(pcs_[k_] if jj_==0 else pcs_[k_][::-1])[1:]
        return pts_
    def _backrun(pts_):
        """선 pts_의 첫 점 E가 바늘 끝인가: (지나친 길이, 벌어짐, 꺾인 각) 또는 None"""
        if not pts_ or len(pts_)<3:return None
        kx_=math.cos(math.radians(pts_[0][1]))*111320;ky_=110570
        P_=[((q_[0]-pts_[0][0])*kx_,(q_[1]-pts_[0][1])*ky_) for q_ in pts_]
        best_=None;acc_=0.0
        for i_,(a_,b_) in enumerate(zip(P_[1:],P_[2:])):
            ex_,ey_=b_[0]-a_[0],b_[1]-a_[1];ll_=ex_*ex_+ey_*ey_;sl_=math.sqrt(ll_)
            t_=0 if ll_==0 else max(0,min(1,(-a_[0]*ex_-a_[1]*ey_)/ll_));q_=(a_[0]+t_*ex_,a_[1]+t_*ey_)
            h_=math.hypot(*q_)
            if best_ is None or h_<best_[0]-1e-9:best_=(h_,acc_+t_*sl_,q_,i_==len(P_)-3 and t_>=1)
            acc_+=sl_
        # 가장 가까운 점이 선의 마지막 점이면 선이 E 쪽으로 되돌아와 지나가는 것이 아니다(E→V가 칸 몸통 전체, 岡山駅前–西川緑道公園)
        if not best_ or best_[1]<=0 or best_[3]:return None
        h_,s_,q_,_=best_;V_=P_[1]
        u_=(V_[0],V_[1]);v_=(q_[0]-V_[0],q_[1]-V_[1])
        lu_,lv_=math.hypot(*u_),math.hypot(*v_)
        if not lu_ or not lv_:return None
        an_=math.degrees(math.acos(max(-1,min(1,(u_[0]*v_[0]+u_[1]*v_[1])/(lu_*lv_)))))
        return (round(s_,1),round(h_,1),round(an_,1))
    for e_ in sorted(TILE_END):
        if e_ in _ZERO or e_ not in _ME:continue
        for k_,n_ in enumerate(_ME[e_]):
            r_=_backrun(_chain(_MN[e_],tuple(TILE_END[e_][k_])))
            if not r_ or r_[2]<=TB_ANG or r_[1]<=TB_OFF or r_[0]<=3.0:continue
            TILE_BACK[f'{n_}|{e_}']=list(r_)
            if r_[0]>TB_RUN:F['tile_back'].append((n_,f"{ja.get(n_,n_)} 칸 {_MN[e_]} 끝이 {r_[0]:.1f} m 지나쳤다 {r_[1]:.1f} m 벌어져 {r_[2]:.0f}° 되돌아옴"))
    # 12회차 영구 감사 두 가지. 칸마다 z14 타일 조각을 끝끼리(2 m 안) 이어 한 선으로 보고, 경위도를 그 선 첫 점 둘레 미터 평면으로 바꿔 잰다.
    def _xy_chains(n0_):
        pcs_=[list(p_) for p_ in TPC.get(n0_) or []];out_=[]
        while pcs_:
            c_=pcs_.pop(0);grow_=True
            while grow_:
                grow_=False
                for i_,p_ in enumerate(pcs_):
                    if d(p_[0],c_[-1])*1000<2:c_+=p_[1:]
                    elif d(p_[-1],c_[-1])*1000<2:c_+=p_[::-1][1:]
                    elif d(p_[-1],c_[0])*1000<2:c_=p_+c_[1:]
                    elif d(p_[0],c_[0])*1000<2:c_=p_[::-1]+c_[1:]
                    else:continue
                    pcs_.pop(i_);grow_=True;break
            out_.append(c_)
        return out_
    def _plane(c_,o_=None):
        o_=o_ or c_[0];kx_=math.cos(math.radians(o_[1]))*111320;ky_=110570
        return [((q_[0]-o_[0])*kx_,(q_[1]-o_[1])*ky_) for q_ in c_]
    def _cum(P_):
        out_=[0.0]
        for a_,b_ in zip(P_,P_[1:]):out_.append(out_[-1]+math.hypot(b_[0]-a_[0],b_[1]-a_[1]))
        return out_
    def _at(P_,cum_,s_):
        i_=max(0,min(len(P_)-2,bisect.bisect_right(cum_,s_)-1));sl_=cum_[i_+1]-cum_[i_];t_=0 if sl_==0 else (s_-cum_[i_])/sl_
        return (P_[i_][0]+(P_[i_+1][0]-P_[i_][0])*t_,P_[i_][1]+(P_[i_+1][1]-P_[i_][1])*t_)
    def _deg(u_,v_):
        lu_,lv_=math.hypot(*u_),math.hypot(*v_)
        if not lu_ or not lv_:return 0.0
        return math.degrees(math.acos(max(-1,min(1,(u_[0]*v_[0]+u_[1]*v_[1])/(lu_*lv_)))))
    import bisect
    # (1) 급꺾임 (tile_turn). 꼭짓점 V마다 선을 따라 앞뒤 TT_WIN(35 m) 떨어진 점 B·F를 잡아 B→V와 V→F가 TT_DEG(75°) 넘게 꺾이면 실패다.
    # 앞뒤로 35 m가 다 있는 꼭짓점만 본다(선 끝 이음·갈고리는 tile_back·walk_end가 본다). 대상은 현행 칸 전부(운휴 포함, 노면전차 포함)이고,
    # 실제 스위치백·급곡선은 data/overrides/geometry_exceptions.json에 근거와 함께 적은 칸만 허용한다. 45°를 넘는 칸은 결과의 tile_turn에 [각, 위도, 경도]로 남는다
    TT_WIN,TT_DEG,TT_KEEP=35.0,75.0,45.0
    for e_ in sorted(_CL):
        if e_ in _ZERO or _MN.get(e_) not in TPC:continue
        worst_=None
        for c_ in _xy_chains(_MN[e_]):
            P_=_plane(c_);cum_=_cum(P_);T_=cum_[-1]
            for i_ in range(1,len(P_)-1):
                s_=cum_[i_]
                if s_<TT_WIN-.5 or s_>T_-TT_WIN+.5:continue
                B_=_at(P_,cum_,max(0.0,s_-TT_WIN));F_=_at(P_,cum_,min(T_,s_+TT_WIN));V_=P_[i_]
                a_=_deg((V_[0]-B_[0],V_[1]-B_[1]),(F_[0]-V_[0],F_[1]-V_[1]))
                if worst_ is None or a_>worst_[0]:worst_=(a_,c_[i_])
        if worst_ and worst_[0]>TT_KEEP:TILE_TURN[e_]=[round(worst_[0],1),round(worst_[1][1],6),round(worst_[1][0],6)]
        if worst_ and worst_[0]>TT_DEG:F['tile_turn'].append((e_,f"{name(e_)} 칸 {_MN[e_]} z14 앞뒤 {TT_WIN:.0f} m 창에서 {worst_[0]:.0f}° 꺾임 ({worst_[1][1]:.5f},{worst_[1][0]:.5f})"))
    # (2) 겹쳐 되돌아오는 바늘 (tile_needle). 선이 한 점에서 NE_DEG(150°) 넘게 되돌아 지나온 선 위를 NE_TOL(3 m) 안으로 NE_RUN(10 m) 넘게 겹쳐 지나가면 실패다.
    # tile_back은 칸 끝이 제 선을 지나쳤다 되돌아오는 것만 보고, 급꺾임 창은 두 다리가 35 m 못 되면 보지 않아 놓친다(수정 전 松島–愛宕 1215: 앞 칸 塩釜–松島 끝 덧선 위를 47 m 겹쳐 되돌아옴, 富山 9211).
    # 보는 곳: 칸 안의 꼭짓점, 그리고 지금 계통(route_edge)에서 잇달아 지나는 두 현행 칸이 만나는 노드(앞 칸의 끝과 뒤 칸의 시작이 이은 점). 노선이 갈라지는 노드의 두 갈래(669·702처럼 같은 선로를 함께 나감)는
    # 한 계통이 잇달아 지나지 않으므로 보지 않는다. 칸 이음에서 겹친 선 위 NE_ST(60 m) 안에 그 노드의 역 자리(노드 좌표·z14 역 점·환승역 승강장 점)가 있으면 계통이 그 역 승강장에서
    # 되돌아 나가는 실제 折り返し·스위치백이라 실패로 세지 않는다(柏 東武野田線·藤沢 小田急江ノ島線·一畑口·二本木·大畑·立野·出雲坂根). 수정 전 松島 바늘은 역 점에서 80 m 넘게 떨어진 이음 덧선이었다.
    # 12회차 2차 동결 독립 점검 1회차 FINDING #3(2026-12-16): 역 자리가 겹친 선 어디든 60 m 안이면 되던 예외가 통과 역의 긴 바늘을 가렸다
    # (高見馬場 鹿児島市電 第一期線: 두 칸이 역에서 第二期線 쪽으로 105 m 나갔다 되돌아옴, 역 자리는 바늘 뿌리라 끝에서 123 m). 실제 折り返し는 열차가
    # 바늘 끝(되돌아 나가는 점)의 승강장에 서므로 역 자리가 끝 쪽에 있다(판 .32 실측: 28곳 모두 끝에서 0~54 m, 遠軽 0.6·柏 10·早岐 54·塩尻 48 m/겹침 90 m).
    # 그래서 역 자리가 바늘 끝에서 NE_ST 안이어야 하고, 겹친 길이가 NE_LONG(30 m)를 넘으면 끝에서 겹친 길이의 NE_TIP(60 %) 안이어야 예외다.
    # 통과 역의 바늘은 역 자리가 뿌리(끝에서 겹친 길이만큼)에 있어 이 조건을 넘지 못한다
    # 겹친 길이가 3 m를 넘는 곳은 결과의 tile_needle에 [겹친 m, 되돌아간 각(, 'station')]으로 남는다
    NE_DEG,NE_TOL,NE_RUN,NE_REACH,NE_ST=150.0,3.0,10.0,120.0,60.0
    NE_LONG,NE_TIP=30.0,0.6
    def _leg(P_,cum_,i_,sg_):
        """P_[i_]에서 sg_(+1 앞, -1 뒤) 쪽으로 NE_REACH m까지의 선"""
        out_=[P_[i_]];j_=i_
        while 0<=j_+sg_<len(P_) and abs(cum_[j_+sg_]-cum_[i_])<=NE_REACH:j_+=sg_;out_.append(P_[j_])
        if 0<=j_+sg_<len(P_):out_.append(P_[j_+sg_])
        return out_
    def _first(L_,s_=3.0):
        """선 L_에서 s_ m 간 점(짧으면 끝)"""
        acc_=0.0
        for a_,b_ in zip(L_,L_[1:]):
            sl_=math.hypot(b_[0]-a_[0],b_[1]-a_[1])
            if acc_+sl_>=s_:t_=(s_-acc_)/sl_;return (a_[0]+(b_[0]-a_[0])*t_,a_[1]+(b_[1]-a_[1])*t_)
            acc_+=sl_
        return L_[-1]
    def _dpl(p_,L_):
        best_=1e18
        for a_,b_ in zip(L_,L_[1:]):
            ex_,ey_=b_[0]-a_[0],b_[1]-a_[1];ll_=ex_*ex_+ey_*ey_;t_=0 if ll_==0 else max(0,min(1,((p_[0]-a_[0])*ex_+(p_[1]-a_[1])*ey_)/ll_))
            best_=min(best_,math.hypot(p_[0]-a_[0]-t_*ex_,p_[1]-a_[1]-t_*ey_))
        return best_
    def _overlap(A_,B_):
        """같은 점에서 나가는 두 다리 A_·B_: (겹친 길이 m, 되돌아간 각). 되돌아간 각이 NE_DEG 아래면 겹친 길이 0"""
        if len(A_)<2 or len(B_)<2:return 0.0,0.0
        o_=A_[0];fa_=_first(A_);fb_=_first(B_)
        back_=180.0-_deg((fa_[0]-o_[0],fa_[1]-o_[1]),(fb_[0]-o_[0],fb_[1]-o_[1]))
        if back_<NE_DEG:return 0.0,back_
        LA_=sum(math.hypot(b_[0]-a_[0],b_[1]-a_[1]) for a_,b_ in zip(A_,A_[1:]));LB_=sum(math.hypot(b_[0]-a_[0],b_[1]-a_[1]) for a_,b_ in zip(B_,B_[1:]))
        if LA_>LB_:A_,B_,LA_=B_,A_,LB_
        s_=0.0;ok_=0.0;cA_=_cum(A_)
        while s_<=LA_:
            if _dpl(_at(A_,cA_,s_),B_)>NE_TOL:break
            ok_=s_;s_+=1.0
        return ok_,back_
    def _needle(key_,where_,A_,B_,st_=None):
        """st_: 이음 노드의 역 자리(평면 좌표) 목록. 겹친 선 위(NE_ST 안)에 역 자리가 있으면 계통이 그 역 승강장에서 되돌아 나가는 실제 折り返し·스위치백이다"""
        ov_,bk_=_overlap(A_,B_)
        if ov_<=3.0:return
        tip_=A_[0]
        ok_=bool(st_) and any(_dpl(q_,_sub(A_,ov_))<=NE_ST and math.hypot(q_[0]-tip_[0],q_[1]-tip_[1])<=(NE_ST if ov_<=NE_LONG else min(NE_ST,NE_TIP*ov_)) for q_ in st_)
        TILE_NEEDLE['|'.join(map(str,key_))]=[round(ov_,1),round(bk_,1)]+(['station'] if ok_ else [])
        if ov_>NE_RUN and not ok_:F['tile_needle'].append((key_[0],f"{where_} {ov_:.0f} m 겹쳐 {bk_:.0f}° 되돌아옴"))
    def _sub(L_,s_):
        """선 L_의 처음 s_ m"""
        out_=[L_[0]];acc_=0.0
        for a_,b_ in zip(L_,L_[1:]):
            sl_=math.hypot(b_[0]-a_[0],b_[1]-a_[1])
            if acc_+sl_>=s_:t_=(s_-acc_)/sl_ if sl_ else 0;out_.append((a_[0]+(b_[0]-a_[0])*t_,a_[1]+(b_[1]-a_[1])*t_));return out_
            out_.append(b_);acc_+=sl_
        return out_
    _CH={}
    for e_ in sorted(_CL):
        if e_ in _ZERO or _MN.get(e_) not in TPC:continue
        _CH[e_]=_xy_chains(_MN[e_])
        for c_ in _CH[e_]:
            P_=_plane(c_);cum_=_cum(P_)
            for i_ in range(1,len(P_)-1):
                # 바로 앞뒤 선분이 90° 안으로 꺾이고 둘 다 3 m 넘으면 되돌아감일 수 없다(빠른 거름)
                if _deg((P_[i_][0]-P_[i_-1][0],P_[i_][1]-P_[i_-1][1]),(P_[i_+1][0]-P_[i_][0],P_[i_+1][1]-P_[i_][1]))<90 and cum_[i_]-cum_[i_-1]>3 and cum_[i_+1]-cum_[i_]>3:continue
                A_=_leg(P_,cum_,i_,-1);B_=_leg(P_,cum_,i_,1)
                _needle((e_,i_),f"{name(e_)} 칸 {_MN[e_]} ({c_[i_][1]:.5f},{c_[i_][0]:.5f})",A_,B_)
    def _endleg(e_,n_):
        """칸 e_의 n_ 쪽 z14 끝에서 칸 안쪽으로 가는 선(경위도)"""
        te_=_TE.get(e_)
        if not te_:return None
        p_=te_[0 if _ME[e_][0]==n_ else 1]
        for c_ in _CH.get(e_,()):
            if d(c_[0],p_)*1000<.5:return c_
            if d(c_[-1],p_)*1000<.5:return c_[::-1]
        return None
    _RP=set()
    _SPL=collections.defaultdict(list)
    for n_,la_,lo_ in m.execute('select node_id,lat,lon from station_platform'):_SPL[n_].append((lo_,la_))
    _re=collections.defaultdict(list)
    for r_,s_,e_ in m.execute('select route_id,seq,edge_id from route_edge order by route_id,seq'):_re[r_].append(e_)
    for r_,es_ in _re.items():
        for e1_,e2_ in zip(es_,es_[1:]):
            if e1_==e2_ or e1_ not in _CH or e2_ not in _CH:continue
            sh_=set(_ME[e1_])&set(_ME[e2_])
            if len(sh_)!=1:continue
            n_=sh_.pop();k_=(n_,)+tuple(sorted((e1_,e2_)))
            if k_ in _RP:continue
            _RP.add(k_)
            A_=_endleg(e1_,n_);B_=_endleg(e2_,n_)
            if not A_ or not B_ or d(A_[0],B_[0])*1000>1.0:continue
            o_=A_[0];PA_=_plane(A_,o_);PB_=_plane(B_,o_);cA_=_cum(PA_);cB_=_cum(PB_)
            # 그 노드의 역 자리: 노드 좌표, z14 역 점(묶음 대표), 환승역 승강장 점
            sp_=[x_ for x_ in [_MP.get(n_),tuple(TILE_ST[n_][:2]) if n_ in TILE_ST else None]+_SPL.get(n_,[]) if x_]
            _needle((n_,e1_,e2_),f"{ja.get(n_,n_)} 칸 {_MN[e1_]}→{_MN[e2_]} 이음",_leg(PA_,cA_,0,1),_leg(PB_,cB_,0,1),_plane(sp_,o_))
    # 역 점 (11회차 독립 전수 점검 I1). 지도 역 점은 지도 자리마다 하나다: 역 묶음(node_public.group_id)의 점과, 그 점에서 30 m 넘게 떨어진 폐역(node.site)의 제 점.
    # 그 점의 node·ja·ko·en은 대표 노드의 것이다.
    # 대표를 환승역 먼저 고르면 옮긴 역(node_move)의 옛 노드가 옛 환승역(hub_member)에 들어 있을 때 지금 역 대신 옛 노드가 뽑혀 오늘 지도에 옛 이름표가 붙었다(宇多津 등 10묶음).
    # 지금 노드(정차 기간이 끝나지 않은 노드, 좌표 있음)가 있는 묶음은 z14 station 층(rail.pmtiles·rail-osm.pmtiles)에 점이 있어야 하고, 그 점의 대표 노드가 지금 노드여야 하며,
    # ja·ko·en이 그 노드의 오늘 이름(기간·노선 없는 이름 행, gen_tiles와 같은 행)과 같아야 한다(station_rep, 빌드 실패 등급)
    _nm=sqlite3.connect(f"file:{os.path.join(BUILD,'names.sqlite')}?mode=ro",uri=True)
    _LB=collections.defaultdict(dict)
    for e_,l_,x_ in _nm.execute("select entity_id,lang,text from name where entity_type='node' and line_id is null and valid_from is null and (valid_to is null or valid_to='ongoing')"):_LB[e_].setdefault(l_,x_)
    _nm.close()
    _GM=collections.defaultdict(list)
    for n_,g_ in m.execute('select id,group_id from node_public'):_GM[g_].append(n_)
    _NG={n_:g_ for g_,ns_ in _GM.items() for n_ in ns_}
    _SITE=dict(m.execute('select id,site from node_public where site is not null'))
    _GN=dict(m.execute('select id,n from station_group'))
    _SG2=collections.defaultdict(list)
    for n_ in TILE_ST:
        if n_ in _NG and n_ not in _SITE:_SG2[_NG[n_]].append(n_)
    for g_ in sorted(_GM):
        now_=sorted(x_ for x_ in _GM[g_] if x_ in stop and x_ in _MP)
        tn_=_SG2.get(g_) or []
        if len(_GM[g_])>1 and tn_:TILE_STATION[g_]=[tn_[0],round(TILE_ST[tn_[0]][0],7),round(TILE_ST[tn_[0]][1],7),TILE_ST[tn_[0]][2]]
        at_=[x_ for x_ in _GM[g_] if x_ in _MP and x_ not in _SITE]
        if at_ and len(tn_)!=1:F['station_rep'].append((g_,f"역 묶음 {g_} ({ja.get(at_[0],at_[0])}) z14 묶음 점이 {len(tn_)}개: {', '.join(sorted(tn_))}"))
        for t_ in tn_:
            if TILE_STP[t_].get('g')!=_GN.get(g_):F['station_rep'].append((g_,f"역 묶음 {g_} 점 {t_}의 g {TILE_STP[t_].get('g')}가 묶음 번호 {_GN.get(g_)}와 다름"))
        if not now_:continue
        for t_ in tn_:
            if t_ not in now_:F['station_rep'].append((g_,f"역 묶음 {g_} 대표 점이 지금 노드가 아닌 {t_} ({TILE_ST[t_][2]}), 지금 노드 {', '.join(now_)}"));continue
            bad_=[l_ for i_,l_ in enumerate(('ja','ko','en')) if TILE_ST[t_][2+i_]!=_LB.get(t_,{}).get(l_)]
            if bad_:F['station_rep'].append((g_,f"역 묶음 {g_} 대표 점 {t_} 이름표 {','.join(bad_)}가 오늘 이름과 다름: {[TILE_ST[t_][2+('ja','ko','en').index(l_)] for l_ in bad_]} ≠ {[_LB.get(t_,{}).get(l_) for l_ in bad_]}"))
    TILE_CLOSED.update({n_:[round(v_[0],7),round(v_[1],7)] for n_,v_ in sorted(TILE_ST.items()) if TILE_STP[n_].get('closed')==1 and n_ not in TILE_STSH})
    # 떨어진 폐역의 자리: 번호마다 점이 하나이고, g가 그 번호, closed 1이다. 번호는 묶음 번호와 겹치지 않고 한 묶음의 지금 서지 않는 노드만 가진다
    _SN=collections.defaultdict(list)
    for n_,k_ in sorted(_SITE.items()):_SN[k_].append(n_)
    for k_,ns_ in sorted(_SN.items()):
        t_=[x_ for x_ in ns_ if x_ in TILE_ST];who_=f"자리 {k_} ({', '.join(ja.get(x_,x_) for x_ in ns_)})"
        if k_ in _GN.values() or len({_NG[x_] for x_ in ns_})>1 or any(x_ in stop for x_ in ns_):F['station_rep'].append((ns_[0],f"{who_}: 번호가 묶음 번호와 겹치거나, 여러 묶음·지금 서는 노드가 듦"))
        if len(t_)!=1:F['station_rep'].append((ns_[0],f"{who_} z14 역 점이 {len(t_)}개"));continue
        if TILE_STP[t_[0]].get('g')!=k_ or TILE_STP[t_[0]].get('closed')!=1 or t_[0] in TILE_STSH:F['station_rep'].append((ns_[0],f"{who_} 점의 속성이 자리와 다름: {TILE_STP[t_[0]]}"))
    # 간접환승 선 끝 (11회차 핫픽스). walk 선(rail.pmtiles·rail-osm.pmtiles)의 두 끝은 그 역의 지도 표식 위에 있어야 한다: 환승역 배치(sh_)면 z14 hubnode 점,
    # 떨어진 폐역이면 그 노드의 z14 station 점, 아니면 그 역 묶음의 z14 station 점. 5 m 넘게 떨어지면 실패다(walk_end). OSM 선 위 역 점에 닿는 선이 rail.pmtiles에 있으면 OSM 좌표가 섞인 것이라 실패다(ODbL)
    def _mark(k_,sc_=''):
        # 폐선 섞인 환승역은 선과 같은 sc의 통합 노드에 닿아야 한다. sc 없는 선(끝난 선)은 폐선을 켠 화면의 통합 노드(sc='a')다. 섞이지 않은 끝은 sc 없는 한 벌이다
        for s_ in ((sc_,'') if sc_ else ('','a')):
            if (k_,s_) in TILE_HUB:return TILE_HUB[(k_,s_)]
        # 숨긴 역 점(sh=1)은 지도에 보이지 않으므로 간접환승 선 끝 표식이 될 수 없다 (14회차 핫픽스: 숨긴 역 점에 닿던 선 44개)
        for n_ in [k_] if k_ in _SITE else sorted(x_ for x_ in _GM.get(k_,()) if x_ not in _SITE):
            if n_ in TILE_ST and n_ not in TILE_STSH:return (tuple(TILE_ST[n_][:2]),TILE_STF[n_])
        return None
    for (a_,b_,fn_,wsc_),es_ in sorted(TILE_WALK.items()):
        worst_=0.0
        for k_ in (a_,b_):
            mk_=_mark(k_,wsc_)
            if not mk_:F['walk_end'].append((k_,f"간접환승 선 {a_}–{b_} ({fn_}) 끝 {k_}의 지도 표식이 z14 타일에 없음"));continue
            dd_=min(d(mk_[0],q_)*1000 for q_ in es_);worst_=max(worst_,dd_)
            if dd_>5.0:F['walk_end'].append((k_,f"간접환승 선 {a_}–{b_} ({fn_}) 끝이 {k_} 표식에서 {dd_:.1f} m"))
            if fn_=='rail.pmtiles' and mk_[1]!='rail.pmtiles':F['walk_end'].append((k_,f"간접환승 선 {a_}–{b_}이 rail.pmtiles에 있는데 끝 {k_} 표식은 {mk_[1]}(ODbL)"))
        WALK_END[f'{a_}|{b_}'+(f'|{wsc_}' if wsc_ else '')]=round(worst_,1)
    # 노선 기준 폐선 (13회차 핫픽스 3). 승강장 묶음의 (노드, 노선) 행이 모두 그 노선으로 끝났으면 z14 platform 점은 closed=1이어야 한다(platform_closed).
    # 노선이 빈 행은 그 노드의 「노선별 행 없는 나머지 노선」으로 본다. 노드 단위로 보면 한 노드를 함께 쓰던 노선 가운데 하나만 없어진 역(三軒茶屋 玉川線 등)의
    # 폐선 승강장이 폐선을 꺼도 남는다. 지금 승강장과 폐선 승강장이 섞인 환승역은 통합 노드가 sc='a'·'o' 두 벌, 아니면 sc 없는 한 벌이어야 한다(hub_sc)
    _LS={}
    for n_,l_,t_ in m.execute("select s.node_id,r.line_id,max(case when s.valid_to='ongoing' then '9999' else s.valid_to_hi end) from route_stop s join route r on r.id=s.route_id where s.is_stop=1 group by 1,2"):_LS[(n_,l_)]=t_
    _LA=collections.defaultdict(set);_OL=collections.defaultdict(set)
    for n_,l_ in _LS:_LA[n_].add(l_)
    for n_,l_ in m.execute('select node_id,line_id from platform_line union select node_id,line_id from station_platform where line_id is not null'):_OL[n_].add(l_)
    def _shut(n_,l_):
        ts_=[_LS[(n_,l_)]] if l_ and (n_,l_) in _LS else [_LS[(n_,x_)] for x_ in _LA[n_]-_OL[n_]] if not l_ else []
        if not ts_:ts_=[_LS[(n_,x_)] for x_ in _LA[n_]]
        return bool(ts_) and max(ts_)!='9999'
    _CL=collections.defaultdict(list)
    for h_,c_,n_,l_ in m.execute('select hub_id,cluster_id,node_id,line_id from station_platform'):_CL[(h_,c_)].append(_shut(n_,l_))
    for k_,v_ in sorted(_CL.items()):
        pr_=TILE_PLAT.get(k_)
        if pr_ is None:F['platform_closed'].append((k_[1],f"승강장 묶음 {k_[0]} {k_[1]} z14 platform 점이 없음"));continue
        if int(all(v_))!=pr_.get('closed'):F['platform_closed'].append((k_[1],f"승강장 묶음 {k_[0]} {k_[1]} 노선 기준 closed={int(all(v_))}인데 타일 closed={pr_.get('closed')}"))
    for h_ in sorted({h_ for h_,_ in _CL}):
        st_=[all(v_) for (hh_,_),v_ in _CL.items() if hh_==h_];mixed_=any(st_) and not all(st_)
        have_=sorted(s_ for hh_,s_ in TILE_HUB if hh_==h_)
        if have_!=(['a','o'] if mixed_ else ['']):F['hub_sc'].append((h_,f"환승역 {h_} 통합 노드 sc {have_} (폐선 섞임 {mixed_})"));continue
        if mixed_ and TILE_HUBP[(h_,'o')].get('closed')!=0:F['hub_sc'].append((h_,f"환승역 {h_} 폐선 끈 통합 노드(sc=o)가 closed"))
        if mixed_ and (sum(1 for s_ in st_ if not s_)==1)!=(TILE_HUBP[(h_,'o')].get('one')==1):F['hub_sc'].append((h_,f"환승역 {h_} 지금 승강장 하나인데 one 표시가 맞지 않음"))
    # 제 점 가드 (14회차 핫픽스 own_dot·dot_cover). 환승역 배치에 든 역 묶음은 일반 역 점을 숨기는데(sh) 그 묶음 노드가 배치에 빠지거나(難波 南海·市ヶ谷 都営·高島町 横浜市営),
    # 지나가는 노선 선로가 역 점·승강장 점에서 50 m 넘게 떨어지면(厚狭 山陽新幹線·池袋 有楽町線) 그 노선에 역 표시 없이 선만 지나갔다.
    # 보이는 점: 숨기지 않은 일반 역 점(그 지도 자리의 노드 모두의 점), 승강장 점·통합 노드(nodes에 그 노드). 폐선을 끈 화면(OFF)은 closed=0이고 sc!='a', 폐선을 켠 화면(ON)은 sc!='o'.
    # own_dot: 지금 서는 (노드, 노선) 가운데 그 노선이 그 노드를 지나는 것(그 노선 지금 칸 둘 이상)은 두 화면 모두에서 보이는 제 점이 그 노선 z14 선(그 노드에 닿는 칸)에서 50 m 안에 있어야 한다.
    # dot_cover: 지금 서는 노드(좌표 있음)는 OFF 화면에, 한 번이라도 선 노드(좌표 있음)는 ON 화면에 보이는 점이 하나 이상 있어야 한다.
    # 폐역은 그 점이 제 노선 가운데 하나의 선로 위 제 자리(그 노드에 닿는 칸의 z14 선에서 노드 좌표에 가장 가까운 곳)에서 50 m 안이어야 한다. 묶음의 점을 거리 없이 모든 노드의 점으로 세면
    # 옮긴 역의 옛 자리에 점이 없는 것을 놓친다(南稚内（旧） 961 m 등 302노드). 칸의 선이 없는 폐역은 견줄 자리가 없어 보지 않는다
    OWN_M=50.0
    _DOTN=collections.defaultdict(list)   # 노드 -> [(경위도, OFF에 보임, ON에 보임)]
    for ly_,pt_,ns_,cl_,sc_,sh_ in TILE_DOT:
        if ly_=='station':
            if sh_:continue
            ns_=_SN[_SITE[ns_]] if ns_ in _SITE else [x_ for x_ in _GM.get(_NG.get(ns_),[ns_]) if x_ not in _SITE]
        for n_ in ns_:
            if n_:_DOTN[n_].append((pt_,not cl_ and sc_!='a',sc_!='o'))
    _LIVE=collections.defaultdict(set)   # (노드, 노선) -> 그 노드에 닿는 그 노선 지금 칸
    for e_,l_ in m.execute("select distinct edge_id,line_id from edge_attr where valid_to='ongoing'"):
        for n_ in set(_ME.get(e_,())):_LIVE[(n_,l_)].add(e_)
    _SL=sorted({(n_,l_) for n_,l_ in m.execute("select s.node_id,r.line_id from route_stop s join route r on r.id=s.route_id where s.is_stop=1 and s.valid_to='ongoing'")})
    for n_,l_ in _SL:
        es_=sorted(_LIVE.get((n_,l_),()))
        # 그 역에서 끝나는 노선(지금 칸 하나)도 거리는 남긴다(회귀 대조 owndot이 읽음). 실패로 세는 것은 지나가는 노선만이다
        if n_ not in _MP or not es_:continue
        pcs_=[pc_ for e_ in es_ for pc_ in TPC.get(_MN.get(e_),()) if len(pc_)>1]
        if not pcs_:continue
        best_=[None,None]
        for pt_,off_,on_ in _DOTN.get(n_,()):
            dm_=min(dline(pt_,pc_) for pc_ in pcs_)*1000
            for i_,ok_ in ((0,off_),(1,on_)):
                if ok_ and (best_[i_] is None or dm_<best_[i_]):best_[i_]=dm_
        OWN_DOT[f'{n_}|{l_}']=[round(x_,1) if x_ is not None else -1 for x_ in best_]
        for i_,v_ in ((0,'폐선을 끈 화면'),(1,'폐선을 켠 화면')):
            if len(es_)<2:break
            if best_[i_] is None or best_[i_]>OWN_M:F['own_dot'].append((n_,f"{ja.get(n_,n_)} {ln.get(l_,l_)} {v_}에서 그 노선 z14 선 {OWN_M:.0f} m 안에 보이는 제 점이 없음 (가장 가까운 점 {'없음' if best_[i_] is None else f'{best_[i_]:.1f} m'})"))
    _EVER={r[0] for r in m.execute('select distinct node_id from route_stop where is_stop=1')}
    _EOF=collections.defaultdict(list)
    for e_,ab_ in _ME.items():
        for n_ in set(ab_):_EOF[n_].append(e_)
    _EL=collections.defaultdict(set)
    for e_,l_ in m.execute('select distinct edge_id,line_id from edge_attr'):_EL[e_].add(l_)
    for n_ in sorted(_EVER):
        if n_ not in _MP:continue
        ds_=_DOTN.get(n_,())
        if n_ in stop and not any(o_ for _,o_,_ in ds_):F['dot_cover'].append((n_,f"{ja.get(n_,n_)} 지금 서는 노드인데 폐선을 끈 화면에 보이는 점이 없음"))
        if not any(o_ for _,_,o_ in ds_):F['dot_cover'].append((n_,f"{ja.get(n_,n_)} 선 적이 있는 노드인데 폐선을 켠 화면에 보이는 점이 없음"));continue
        if n_ in stop:continue
        own_={}
        for e_ in _EOF.get(n_,()):
            for pc_ in TPC.get(_MN.get(e_),()):
                if len(pc_)<2:continue
                hit_=nearest(_MP[n_][1],_MP[n_][0],pc_)
                for l_ in _EL.get(e_,('',)):own_[l_]=min(hit_,own_.get(l_,hit_))
        if not own_:continue
        far_=min(d(pt_,(lo_,la_)) for _,la_,lo_ in own_.values() for pt_,_,o_ in ds_ if o_)*1000
        if far_>OWN_M:F['dot_cover'].append((n_,f"{ja.get(n_,n_)} 폐역의 점이 제 선로 위 자리에서 {far_:.0f} m"))
else:print('rail.pmtiles가 없어 타일 검사(tile·tile_len·tile_gap·tile_gap_old·tile_back·tile_turn·tile_needle·station_rep·walk_end·platform_closed·hub_sc·own_dot·dot_cover)를 건너뜁니다')
# 예외
exc=json.load(open(os.path.join(ROOT,'data','overrides','geometry_exceptions.json'),encoding='utf-8'))
# 아직 못 고친 결함은 예외가 아니다: geometry_open.json에 따로 두고 docs/TODO.md의 그 항목 이름(todo)을 적는다. 막지는 않되 수를 따로 알린다
OPEN_=json.load(open(os.path.join(ROOT,'data','overrides','geometry_open.json'),encoding='utf-8'))['rows'];N_EXC=len(exc);exc=exc+OPEN_
# 구간 예외의 키는 노선|앞 노드|뒤 노드다. edge 번호는 노선이 늘면 밀린다
EKEY={f"{e['seed_line']}|{e['a']}|{e['b']}":e['id'] for e in load('edges')}
for x in exc:
    if x.get('edge_key'):
        if x['edge_key'] not in EKEY:raise SystemExit(f"geometry_exceptions.json의 구간이 없습니다: {x['edge_key']}")
        x['edge']=EKEY[x['edge_key']]
# 역 점에 맞추지 못한 칸 끝과 이어 타는 두 칸의 틈 (seat_limits.json)
SEATS_=json.load(open(os.path.join(ROOT,'data','overrides','seat_limits.json'),encoding='utf-8'));_EALL={e_ for e_, in m.execute('select id from edge')}
for k_ in ('end_at_dot','ride_gap'):
    for x in SEATS_[k_]:
        v_=x['edges'] if k_=='ride_gap' else [x['edge']];lost_=[y for y in v_ if y not in _EALL]
        if lost_:raise SystemExit(f'seat_limits.json의 구간이 없습니다: {lost_}')
        exc.append(dict(node='|'.join((x['node'],*sorted(v_))),checks=[k_],max_m=x['max_m'],reason=x['reason']))
used=set();allow=collections.defaultdict(set)
# 폐선 구간이 다른 선로로 돌아간 고리(영업km와 두 역 직선을 모두 크게 넘음). 생성기는 이런 선을 두 역 점 직선으로 바꾸므로 남으면 보정 행이 고리다 (6회차 2026-11-28)
# 끝점·좌표는 컴파일한 최종 값(build/master.sqlite: 나뉜 역·사람이 고친 좌표 반영)으로 잰다. 생성기가 곧게 이은 기준과 같아야 거짓 실패가 없다(6회차 리뷰)
_FE,_FP={},{}
_mdb=os.path.join(ROOT,'build','master.sqlite')
if os.path.exists(_mdb):
    import sqlite3 as _sq
    _c=_sq.connect(f'file:{_mdb}?mode=ro',uri=True)
    _FE={i:(a_,b_) for i,a_,b_ in _c.execute('select id,from_node,to_node from edge')}
    _FP={n_:(lo_,la_) for n_,la_,lo_ in _c.execute('select node_id,lat,lon from node_position') if la_ is not None}
    _c.close()
for e in sorted(edges):
    if e in cur or e not in geo:continue
    ab_=_FE.get(e) or (edges[e]['a'],edges[e]['b'])
    k=km.get(e);A,B=(_FP.get(ab_[0]) or pos.get(ab_[0])),(_FP.get(ab_[1]) or pos.get(ab_[1]))
    if not k or not A or not B:continue
    l=L(geo[e]['coords']);D=d(A,B)
    if l>1.4*D+.15 and l>1.2*k+.2:F['detour'].append((e,f"{name(e)} 폐선 영업 {k} 직선 {D:.2f} 길이 {l:.2f} {geo[e]['source']}"))
# 다듬기·이음의 상시 감사 (v1.3.0). gen_tiles가 그린 선으로 잰 값(build/map_audit.json, 셈은 tools/line_gaps.py)을 판정한다. 규칙과 한도는 docs/DESIGN.md §7.5
#   link_gap   선로로 이어지는 두 노선이 원본에서 75 m 안인데 그린 선이 3 m 넘게 더 벌어짐: 갈고리·바늘을 접속점이 아니라 역 점에서 잘랐다
#   join_far   선로로 이어지지 않는 다른 노선 위로 30 m 넘게 덧그은 지금 이음: 없는 합류로 보인다
#   cross_gap  이름이 갈린 교차로(西堀端 ↔ 本町一丁目)의 지금 직통이 15 m 넘게 벌어짐
#   shared_gap 한 점으로 그린 지금 역에서 선로로 이어지는 칸들이 5 m 넘게 벌어짐. 원본 선형부터 떨어진 승강장만 예외 표에 둔다
#   link_far   지금 직통하는 두 노선이 40 m 넘게 떨어져 그려짐: 연결 가지(track_branch.json)로 잇거나, 이을 선로가 자료에 없으면 예외 표에 까닭을 적는다
#   link_split 함께 있던 날에 선로로 이어지는 두 노선(폐선 포함)의 그린 선과 선 사이가 15 m 넘게 벌어짐(v1.4.0: 곁가지 자르기가 ガス会社前 宮前線–本線을 41 m 끊음). 넘겨도 되는 것은 근거 자료가 있는 셋뿐이다:
#              연결 가지(track_branch.json)가 잇는 쌍, 공식 승강장 구간(n02_station.json, 없으면 노선마다 둔 승강장 점)도 그만큼 떨어진 철도역, 오늘도 같은 폭이라 link_near·link_far가 이미 판정하는 쌍. 나머지는 예외 표에 노선쌍·상한·까닭을 적는다
#   bounds     배포하는 pmtiles 셋(base·rail·rail-osm)이 있고 머리의 경계가 온 세계(-180,-85,180,85)인가. 한 원천이라도 좁으면 iOS 지도에서 이웃 타일의 육지가 잘린다(까닭은 tools/pmtiles.py)
# 선형 규칙 9개의 상시 감사 (v1.3.0). 셈은 tools/line_audit.py, 문턱과 까닭은 docs/DESIGN.md §7.2
#   track_theft    공용 선로 표(shared_track.json)에 없는데 다른 노선의 선로 위에 60 m 넘게 겹쳐 놓임. 이제 겹치지 않는 표의 행도 실패다
#   branch_station 지나가는 역의 공식 자리에서 제 선이 60 m 넘게 떨어짐: 다른 가지를 탔다
#   official_site  여러 노선이 쓰는 역·종착역까지, 점에 붙이기 전의 공식 승강장 구간(n02_station.json)에서 제 선·선 끝·역 점이 60 m 넘게 떨어짐
#   dot_off_own    역 점이 제 노선 선에서 벗어남(현행 15 m, 나눠 쓰는 점 30 m, 폐선은 승강장을 묶는 거리 50 m)
# 막지는 않지만 늘면 멈추는 것 (행마다 견주는 기준선, tools/dev/audit_warn_baseline.json의 geometry 갈래)
#   link_near  지금 직통하는 두 노선이 15~40 m 떨어짐: 한도(link_far 40 m) 바로 밑에 몰린 틈
#   site_along 한 노선이 지나가는 역의 점이 공식 승강장 구간에서 선로를 따라 60 m 넘게 어긋남
#   end_leg        선 끝에 3 m·45°를 넘는 덧선
#   tile_back_old  같은 노선의 잇단 두 칸이 역까지 갔다 되돌아오는 곁가지(현행 3 m, 폐선 10 m)
#   source_step    원천이 다른 선을 이은 자리의 90° 단
#   tile_gap_old   폐선 칸의 끝이 그때 이어지던 칸의 선에서 3 m 넘게 떨어짐(위 타일 끝 틈과 같은 이름)
#   dot_overlap    함께 있던 다른 두 역의 점이 5 m 안에 겹침
#   dot_order      칸의 두 역 점이 선 위에서 거꾸로 섬
#   kink           칸 안쪽까지 본 되꺾임(12 m 앞뒤 방향이 100° 넘게 바뀜)과 불룩함(200 m 안에서 옆으로 5 m 넘게 나갔다 15° 안의 같은 방향으로 돌아오며 40° 넘게 꺾임). 진짜 스위치백·길모퉁이는 예외 표에 그 자리(at)와 근거를 적는다
#   end_at_dot     칸 끝이 역 점에 3 m 넘게 못 미치거나 지나침(v1.4.0, tools/line_seat.py). 선로가 정말 더 나가는 종점, 접속을 지키려고 남긴 끝, 너무 짧은 칸만 data/overrides/seat_limits.json에 까닭과 상한을 적어 둔다
#   ride_gap       한 번에 이어 타는 두 칸을 그 두 칸만으로 재어 5 m 넘게 떨어짐. 셋째 칸이 메운 틈도 센다(泉佐野 53 m). 원천 선형부터 떨어진 승강장만 같은 표에 둔다. 원천에서 이어진 지금 쌍은 표로도 봐주지 않는다
#   seat_lost      칸 경계를 역 점에 맞추면서 원천 선로의 어느 자리가 어느 칸에도 남지 않음
# 타일 경계(tile_seam): 이웃한 두 z14 타일이 같은 칸을 경계에서 0.3 m 넘게 어긋나게 그림(gen_tiles의 --full-detail)
LINK_WARN=15.0;KINK_NEAR=30.0;NEAR=collections.defaultdict(dict)
LINK_FAR,LINK_LOSS,LINK_OPEN,FALSE_JOIN,CROSS_GAP,SEAM=75.0,3.0,40.0,30.0,15.0,.3
_ma=os.path.join(BUILD,'map_audit.json');SEAM_MAX=0.0
if TILES:
    import pmtiles
    F['bounds']=pmtiles.bad_bounds(BUILD)
    MA_=json.load(open(_ma,encoding='utf-8')) if os.path.exists(_ma) else {}
    LN_=lambda l_:ln.get(l_,l_)
    for x_ in ('link_gap','join_far','cross_gap','shared_gap','track_theft','branch_station','official_site','dot_off_own','end_leg','back_spur','source_step','old_gap','dot_overlap','dot_order','link_split','kink','end_at_dot','ride_gap','seat_lost'):
        if x_ not in MA_:F[x_].append((x_,'build/map_audit.json에 이 감사가 없음'))
    _GN={}   # 역 묶음 -> 차례가 앞선 노드 (예외 표는 노드로 적는다)
    for n_,g_ in m.execute('select id,group_id from node order by id'):_GN.setdefault(g_,n_)
    for k_,(r_,d_,_) in sorted(MA_.get('link_gap',{}).items()):
        g_=_GN.get(k_.split('|')[0],k_)
        if _ and d_>=LINK_OPEN:F['link_far'].append((g_,f"{ja.get(g_,g_)} {' × '.join(LN_(l_) for l_ in k_.split('|')[1:])} 직통 두 노선이 {d_} m 떨어짐",k_.split('|')[1:],d_))
        elif _ and d_>=LINK_WARN:NEAR['link_near'][f"{k_}"]=d_
        if r_<=LINK_FAR and d_>r_+LINK_LOSS:F['link_gap'].append((g_,f"{' × '.join(LN_(l_) for l_ in k_.split('|')[1:])} 원본 {r_} m, 그린 선 {d_} m",k_.split('|')[1:],round(d_-r_,1)))
    # link_split: 역 묶음과 노선쌍마다 가장 크게 벌어진 날 하나만 본다
    _SG=dict(m.execute('select id,group_id from node'));_SEAT=Seats(m,json.load(open(os.path.join(ROOT,'data','overrides','n02_station.json'),encoding='utf-8'))['lines'])
    _SPL={}
    for r_ in MA_.get('link_split',[]):
        k_=(_SG[r_['node']],*sorted(r_['lines']))
        if k_ not in _SPL or r_['gap_m']>_SPL[k_]['gap_m']:_SPL[k_]=r_
    for k_,r_ in sorted(_SPL.items()):
        g_,a_,b_=k_;v_=r_['gap_m'];now_=MA_.get('link_gap',{}).get('|'.join(k_))
        if now_ and now_[2] and now_[1]>=LINK_WARN and v_<=now_[1]+LINK_LOSS:continue
        if _SEAT.apart(g_,a_,b_,v_):continue
        F['link_split'].append((_GN.get(g_,r_['node']),f"{ja.get(r_['node'],r_['node'])} {LN_(a_)} × {LN_(b_)} 선로로 이어지는데 {r_['day']}에 {v_} m 벌어짐 (원본 {r_['raw_m']} m)",[a_,b_],v_))
    for r_ in MA_.get('join_far',[]):
        if r_['kind']=='false' and r_['current'] and r_['off_m']>FALSE_JOIN:F['join_far'].append((r_['edge'],f"{name(r_['edge']) if r_['edge'] in edges else r_['edge']} {ja.get(r_['node'],r_['node'])} 끝이 이어지지 않는 {'·'.join(LN_(l_) for l_ in r_['onto'])} 위로 {r_['off_m']} m 덧그어짐",None,r_['off_m']))
    for r_ in MA_.get('cross_gap',[]):
        if r_['gap_m']>CROSS_GAP:F['cross_gap'].append((r_['node'],f"{ja.get(r_['node'],r_['node'])} ↔ {ja.get(r_['other'],r_['other'])} {' × '.join(LN_(l_) for l_ in r_['lines'])} {r_['gap_m']} m",r_['lines'],r_['gap_m']))
    for r_ in MA_.get('shared_gap',[]):F['shared_gap'].append((r_['node'],f"{ja.get(r_['node'],r_['node'])} 이어지는 칸 사이 {r_['gap_m']} m",None,r_['gap_m']))
    NM_=lambda e_:name(e_) if e_ in edges else e_
    LIM_=lambda r_:f" (표의 상한 {r_['limit']} m를 넘음)" if 'limit' in r_ else ''
    for r_ in MA_.get('track_theft',[]):F['track_theft'].append((r_['edge'],f"{NM_(r_['edge'])} 이 {NM_(r_['other'])} 의 선로 위에 {r_['m']} m 겹침{LIM_(r_)} ({r_['edge']}, {r_['other']})"))
    for a_,b_ in MA_.get('track_theft_idle',[]):F['track_theft'].append((a_,f"공용 선로 표에 있으나 겹치지 않는 행: {a_} {b_}"))
    for r_ in MA_.get('branch_station',[]):F['branch_station'].append((r_['node'],f"{ja.get(r_['node'],r_['node'])} 공식 자리에서 {LN_(r_['line'])} 선까지 {r_['off_m']} m",[r_['line']],r_['off_m']))
    for r_ in MA_.get('official_site',[]):
        if r_['kind']=='along':NEAR['site_along'][f"{r_['node']}|{r_['line']}"]=r_['off_m'];continue
        F['official_site'].append((r_['node'],f"{ja.get(r_['node'],r_['node'])} {LN_(r_['line'])} 공식 승강장에서 {dict(side='선',end='선 끝',dot='역 점')[r_['kind']]}까지 {r_['off_m']} m",[r_['line']],r_['off_m']))
    for r_ in MA_.get('dot_off_own',[]):F['dot_off_own'].append((r_['node'],f"{ja.get(r_['node'],r_['node'])} 점에서 {LN_(r_['line'])} 선까지 {r_['off_m']} m ({'현행' if r_['current'] else '폐선'})",[r_['line']],r_['off_m']))
    for r_ in MA_.get('end_leg',[]):F['end_leg'].append((r_['edge'],f"{NM_(r_['edge'])} {ja.get(r_['node'],r_['node'])} 끝 덧선 {r_['leg_m']} m {r_['deg']}°"))
    for r_ in MA_.get('back_spur',[]):F['tile_back_old'].append((r_['node'],f"{ja.get(r_['node'],r_['node'])} {' / '.join(NM_(e_) for e_ in r_['edges'])} 되돌아가는 곁가지 {r_['over_m']} m {r_['deg']}°",None,r_['over_m']))
    for r_ in MA_.get('source_step',[]):F['source_step'].append((r_['edge'],f"{NM_(r_['edge'])} 옆으로 튀는 단 {r_['step_m']} m {r_['deg']} {r_['at']}"))
    for r_ in MA_.get('old_gap',[]):F['tile_gap_old'].append((r_['node'],f"{ja.get(r_['node'],r_['node'])} {NM_(r_['edge'])} 끝이 그때 이어지던 칸에서 {r_['gap_m']} m",sorted(_own.get(r_['edge'],())),r_['gap_m']))
    for r_ in MA_.get('dot_overlap',[]):F['dot_overlap'].append((r_['node'],f"{ja.get(r_['node'],r_['node'])}({r_['node']}) 점이 함께 있던 {ja.get(r_['other'],r_['other'])}({r_['other']}) 점과 {r_['m']} m"))
    for r_ in MA_.get('end_at_dot',[]):F['end_at_dot'].append((f"{r_['node']}|{r_['edge']}",f"{NM_(r_['edge'])} 끝이 {ja.get(r_['node'],r_['node'])} 역 점에 {abs(r_['off_m'])} m {'지나침' if r_['off_m']>0 else '못 미침'}",None,abs(r_['off_m'])))
    for r_ in MA_.get('ride_gap',[]):
        whole_=r_['now'] and r_['raw_m']<=5   # 원천에서 이어진 지금 쌍의 틈은 그리면서 만든 것이다
        F['ride_gap'].append((('이어진 쌍 ' if whole_ else '')+'|'.join((r_['node'],*r_['edges'])),f"{ja.get(r_['node'],r_['node'])} {' → '.join(NM_(e_) for e_ in r_['edges'])} 이어 타는데 {r_['gap_m']} m 떨어짐 (원천 {r_['raw_m']} m)",None,r_['gap_m']))
    for r_ in MA_.get('seat_lost',[]):F['seat_lost'].append((r_['edge'],f"{NM_(r_['edge'])} {ja.get(r_['node'],r_['node'])}에서 {r_['m']} m 자리의 선로가 어느 칸에도 없음 ({r_['off_m']} m)"))
    for r_ in MA_.get('kink',[]):F['kink'].append((r_['edge'],f"{NM_(r_['edge'])} {'되꺾임' if r_['kind']=='turn' else '불룩함'} {r_['deg']}° {r_['off_m']} m {r_['at']}",None,r_['at']))
    for r_ in MA_.get('dot_order',[]):F['dot_order'].append((r_['edge'],f"{NM_(r_['edge'])} 두 역 점이 {r_['back_m']} m 거꾸로 섬"))
    _NE={n_:e_ for e_,n_ in m.execute('select id,n from edge')}
    for (ax_,k_,o_,n_),v_ in sorted(TSEAM.items()):
        a_=sorted(x_[1:] for x_ in v_ if x_[0]==0);b_=sorted(x_[1:] for x_ in v_ if x_[0]==1)
        if not a_ or len(a_)!=len(b_):continue   # 경계를 스치기만 하는 선은 한쪽 타일에만 통과 자리가 있다
        # 타일 폭(m)은 그 위도에서 잰다. 어긋남은 선에 수직으로 잰 값이다
        mt_=40075016.686*math.cos(math.atan(math.sinh(math.pi*(1-2*((o_+.5) if ax_==0 else k_)/2**14))))/2**14
        w_=max(abs(p_[0]-q_[0])*mt_*math.sin(p_[1]) for p_,q_ in zip(a_,b_));SEAM_MAX=max(SEAM_MAX,w_)
        if w_>SEAM:F['tile_seam'].append((_NE.get(n_,n_),f"칸 {n_} 타일 경계에서 {w_:.2f} m 어긋남"))
# 옛 칸 영업 km ↔ 선형 길이 (12회차 2차 동결 독립 감사 1회차 F3). 현행 칸의 ratio 잣대(0.8k−0.2 ≤ L ≤ 1.2k+0.2)를 폐선·옛 구간 칸(비-OSM 선형)에도 걸고,
# 그 차가 0.5 km를 넘는 칸은 원인을 밝혀 두어야 한다: 명목 km(이설 차분·付替 뒤 옛 km 그대로)·선형 자체의 예외는 geometry_exceptions.json(checks ratio_old)에,
# 역 자리·km 근거가 더 필요한 칸은 미해결 목록(docs/research/audit9-open.csv의 「E 자리」·「H 옛 영업 거리」 행, id 칸에 그 칸 번호)에 둔다. 어디에도 없으면 실패다
import csv as _csv
OPEN_EDGES=set()
_op=os.path.join(ROOT,'docs','research','audit9-open.csv')
if os.path.exists(_op):
    for r_ in _csv.DictReader(open(_op,encoding='utf-8-sig')):
        if (r_.get('bundle') or '').startswith(('E 자리','H 옛 영업 거리')):OPEN_EDGES|=set(re.findall(r'\be_\d+\b',r_.get('id') or ''))
for e in sorted(edges):
    if e in cur or e not in geo or geo[e]['source']=='osm':continue
    k=km.get(e)
    if not k:continue
    l=L(geo[e]['coords'])
    if abs(l-k)>.5 and not(.8*k-.2<=l<=1.2*k+.2):
        F['ratio_old'].append((e,f"{name(e)} 옛 칸 영업 {k} 길이 {l:.2f} {geo[e]['source']}"))
        if e in OPEN_EDGES:allow[(e,'ratio_old')].add('open')
# 보간 좌표 노드와 제 선형 (12회차 F4). node_position source interpolated인 노드는 닿는 칸 선형(edge_shape, 비-OSM 배포 선형) 가운데 가장 가까운 것에서 25 m 안이어야 한다.
# 직선 보간점이 굽은 선로에서 벗어나 25~300 m 떨어졌던 것을 선 위 절단점으로 옮겼다(gen_geometry 3i).
# 닿는 칸에 배포 선형이 하나도 없으면(OSM 선형만이거나 선형 없음) 보간 좌표가 25 m 안인지 비-OSM 근거로 볼 수 없으므로 실패로 센다(12회차 2차 동결 독립 감사 1회차 F1:
# 濁池 127 m·本通乗降場 120 m 등 8곳). 고치는 길은 비-OSM 1차 근거(N05·N02·地理院) 좌표로 바꾸거나, 근거가 없으면 좌표를 비우고 audit9-open.csv E 자리에 올리는 것이다(OSM 좌표·선형 복사 금지)
INTERP=.025
_SH={e_:decode_polyline(p_,order='lonlat') for e_,p_ in m.execute('select edge_id,polyline from edge_shape')}
_ADJ=collections.defaultdict(list)
for e_,a_,b_ in m.execute('select id,from_node,to_node from edge'):_ADJ[a_].append(e_);_ADJ[b_].append(e_)
for n_,la_,lo_ in m.execute("select node_id,lat,lon from node_position where source='interpolated' and lat is not null"):
    es_=[e_ for e_ in _ADJ[n_] if e_ in _SH and len(_SH[e_])>1]
    if not es_:
        F['interp'].append((n_,f"{ja.get(n_,n_)} 보간 좌표인데 닿는 칸({', '.join(sorted(_ADJ[n_])) or '없음'})에 비-OSM 배포 선형이 없어 25 m 근거를 볼 수 없음"));continue
    dd_,e_=min((dline((lo_,la_),_SH[e_]),e_) for e_ in es_)
    if dd_>INTERP:F['interp'].append((n_,f"{ja.get(n_,n_)} 보간 좌표가 닿는 칸 {e_} 선형에서 {dd_*1000:.0f} m"))
bad=[]
LINED={'gap','link_split','link_far','link_gap','cross_gap','branch_station','official_site','dot_off_own'};SCOPED=LINED|{'end_at_dot','ride_gap','shared_gap','join_far','tile_back_old','tile_gap_old'}
_TODO=open(os.path.join(ROOT,'docs','TODO.md'),encoding='utf-8').read()
for i,x in enumerate(exc):
    if not str(x.get('reason','')).strip() or not x.get('checks') or not (x.get('edge') or x.get('node')):bad.append(f'예외 {i}: 사유, 검사, 대상 중 빠진 것이 있음')
    for c in x.get('checks',[]):allow[(x.get('edge') or x.get('node'),c)].add(i)
    # 역 하나에 노선이 여럿이라, 노선과 크기를 재는 규칙의 예외는 그 노선(쌍이면 lines)과 상한(max_m)까지 적는다. 다른 노선의 결함이나 더 커진 결함은 막힌다
    sc_=set(x.get('checks',()))&SCOPED
    if sc_ and not isinstance(x.get('max_m'),(int,float)):bad.append(f"예외 {i} {x.get('edge') or x.get('node')}: {sorted(sc_)}에는 max_m이 있어야 함")
    if sc_&LINED and not (x.get('line') or x.get('lines')):bad.append(f"예외 {i} {x.get('edge') or x.get('node')}: {sorted(sc_&LINED)}에는 line이나 lines가 있어야 함")
    if 'kink' in x.get('checks',()) and not (isinstance(x.get('at'),list) and len(x['at'])==2):bad.append(f"예외 {i} {x.get('edge')}: kink에는 꺾인 자리 at [경도, 위도]가 있어야 함")
    if x in OPEN_ and (not x.get('todo') or x['todo'] not in _TODO):bad.append(f"미해결 {x.get('edge') or x.get('node')}: docs/TODO.md에 「{x.get('todo')}」 항목이 없음")
def allowed(t,c,ls=None,v=None):
    """이 결함을 덮는 예외 행의 번호. 노선·크기를 재는 규칙은 노선이 같고 상한 안일 때만"""
    o=allow.get((t,c),())
    if c=='kink':return {i for i in o if i!='open' and exc[i].get('at') and dist_m(exc[i]['at'],v)<=KINK_NEAR}   # 한 칸에 새로 생긴 다른 꺾임까지 덮지 않는다
    if c not in SCOPED:return set(o)
    hit=set()
    for i in o:
        if i=='open':hit.add(i);continue
        x=exc[i];l={x['line']} if x.get('line') else set(x.get('lines') or ())
        if (ls is None or not l or l==set(ls) or c=='tile_gap_old' and l&set(ls)) and v is not None and v<=x.get('max_m',-1):hit.add(i)
    return hit
fails=[]
tot=collections.Counter()
for c in ('license','nopos','none','ratio','ratio_old','interp','end','gap','track','spike','side_spur','detour','tile','tile_len','tile_gap','tile_gap_old','tile_back','tile_turn','tile_needle','station_rep','walk_end','platform_closed','hub_sc','own_dot','dot_cover','link_gap','join_far','cross_gap','shared_gap','tile_seam','link_far','track_theft','branch_station','official_site','dot_off_own','end_leg','tile_back_old','source_step','dot_overlap','dot_order','bounds','link_split','kink','end_at_dot','ride_gap','seat_lost'):
    for t,s,*x_ in F[c]:
        tot[c]+=1;hit_=allowed(t,c,*x_)
        if hit_:used|={i_ for i_ in hit_ if i_!='open'};continue
        fails.append((c,t,s))
# km_note: 위 잣대(0.5 km)에는 걸리지 않지만 영업 km와 선형 길이가 다른 까닭을 적어 둔 칸. 막는 검사가 없으므로, 그 칸에 선형과 km가 있고 정말 0.1 km 넘게 다른지만 본다
for i,x in enumerate(exc):
    if x.get('checks')==['km_note'] and x.get('edge') in geo and km.get(x['edge']) and abs(L(geo[x['edge']]['coords'])-km[x['edge']])>.1:used.add(i)
for i,x in enumerate(exc):
    if i not in used and (os.path.exists(_tf[0]) or not set(x.get('checks') or ())<=TILE_CHECKS):bad.append(f"쓰이지 않는 예외: {x.get('edge') or x.get('node')} {x.get('checks')} {'|'.join(x.get('lines') or [x.get('line') or ''])}")
# 폐선은 재기만 한다
closed=[e for e in edges if e not in cur]
ck=sum(km.get(e) or 0 for e in closed)
gk=sum(km.get(e) or 0 for e in closed if e in geo)
src=collections.Counter(g['source'] for g in geo.values())
rep=dict(current=len(cur),tile_edges=len(TILES),tile_seam_max=round(SEAM_MAX,3),found=dict(tot),ratio_joined=[list(x) for x in F['ratio_joined']],failed=len(fails),exceptions=N_EXC,open=len(OPEN_),near={k_:v_ for k_,v_ in sorted(NEAR.items())},closed=dict(edges=len(closed),km=round(ck,1),with_geometry=sum(1 for e in closed if e in geo),km_with_geometry=round(gk,1)),source=dict(src),fails=[list(x) for x in fails],tile_km=TILE_KM,tile_gap=TILE_GAP,tile_gap_old=TILE_GAP_OLD,tile_end=TILE_END,tile_back=TILE_BACK,tile_turn=TILE_TURN,tile_needle=TILE_NEEDLE,tile_station=TILE_STATION,tile_closed=TILE_CLOSED,walk_end=WALK_END,own_dot=OWN_DOT)
json.dump(rep,open(os.path.join(BUILD,'check_geometry.json'),'w',encoding='utf-8'),ensure_ascii=False,indent=0)
print('선형 검사',{k:v for k,v in rep.items() if k not in ('fails','near','tile_km','tile_gap','tile_gap_old','tile_end','tile_back','tile_turn','tile_needle','tile_station','tile_closed','walk_end','own_dot')})
for c,t,s in fails[:int(sys.argv[1]) if len(sys.argv)>1 else 40]:print(' ',c,t,s)
for s in bad:print(' ',s)
over=0
if TILES:
    import baseline
    strict_=os.environ.get('NORIORI_AUDIT_STRICT')=='1';TT_={'link_near':'지금 직통하는 두 노선이 15~40 m 떨어짐','site_along':'한 노선이 지나가는 역의 점이 공식 승강장 구간에서 선로를 따라 60 m 넘게 어긋남'}
    over=baseline.check('geometry',{k_:(len(NEAR[k_]),t_) for k_,t_ in TT_.items()},strict_,'check_geometry',rows={k_:{r_:f'{v_:.0f} m' for r_,v_ in NEAR[k_].items()} for k_ in TT_})
    # 이미 적은 틈이 5 m 넘게 벌어져도 늘어난 것이다
    b_=baseline.load().get('geometry_rows',{});wide_=[(r_,b_[f'{k_} {r_}'],v_) for k_ in TT_ for r_,v_ in NEAR[k_].items() if f'{k_} {r_}' in b_ and v_>float(b_[f'{k_} {r_}'].split()[0])+5.5]
    if wide_:print('기준선보다 5 m 넘게 벌어진 자리',wide_[:20]);over=over or wide_
if OPEN_:print(f'미해결(geometry_open.json, docs/TODO.md) {len(OPEN_)}건: '+', '.join(ja.get(x.get('node'),x.get('node') or x.get('edge')) for x in OPEN_))
if fails or bad or over and strict_:
    print(f'실패 {len(fails)}건, 예외 문제 {len(bad)}건');sys.exit(1)
print('통과')
