# -*- coding: utf-8 -*-
# compile 구획 3: 선로 연결·노선 단위 보기·시기별 끝 역·연결 행(route_link) 만들기
import sys,os,json,sqlite3,collections,heapq,re,math
from lib import *
from rules import FLOOR,ovr,dist_m,plane,NEAR,SYSCLS,turn_limit,Traced,trace_dump,line_display,STOP_TAIL
import schema
# 구획 1(c1_overrides)에서 받는 이름 32개
from compile.c1_overrides import (
    SPLIT,SPLIT_OF,TODAY,WARN,_LEAD_BY,_LEAD_EIV,_LEAD_TAKE,_RA,_lo,_n,_nopatch,_pos,_reindex,adj,aliases,attr,cur,edges,err,junctions,life,lines,load_geo,
    names,nodes,other,route_edges,route_rank,routes,services,stop_gaps,stops,
)
# 구획 2(c2_hubs)에서 받는 이름 15개
from compile.c2_hubs import (
    HTAB,HUBNOT,HUBPAIR,HUBX_ID,MOVEPART,_HID_R,_far,_ops_of,by_route,hub_not,hubmem,hubn,node_stops,ppos,same_station_name,
)
# 앞 구획이 고리·조건 안에서만 묶는 이름: 묶였으면 받고, 아니면 이 구획에도 없다(한 이름 공간이던 때와 같다)
from compile import take_bound as _take_bound
import compile.c1_overrides as _from_c1_overrides
_take_bound(_from_c1_overrides,globals(),('L_', '_b', '_c', '_f', '_g', '_h', '_hit', '_k', '_m', '_rv', '_t', '_x', 'a_', 'b_', 'base', 'c_', 'cov_', 'd0_', 'd_', 'e', 'e_', 'ends_', 'f_', 'g_', 'h', 'h_', 'hi_', 'i_', 'j', 'k_', 'l_', 'lo_', 'm', 'mn', 'n', 'n_', 'nx_', 'nxt_', 'o', 'o_', 'ok_', 'ord_', 'p0_', 'p_', 'q', 'q_', 'r', 'rid2_', 's_', 'same_', 'sd_', 'side_', 'sp_', 'st_', 't_', 'u_', 'v_', 'w_', 'x', 'x_', 'y_', 'ys_'))
import compile.c2_hubs as _from_c2_hubs
_take_bound(_from_c2_hubs,globals(),('L_', '_a', '_b', '_g', 'a_', 'b_', 'f_', 'gx_', 'h', 'i_', 'm', 'n', 'n_', 'p_', 's_', 'v_', 'w_', 'x', 'x_'))

# (노드 나누기·합치기를 마친 뒤에 붙인다: 나눈 노드(都電 赤羽橋 등)를 가리키는 행이 있다)
# 노면전차 운행 계통표(data/overrides/tram_systems.json, 3회차 kanto_1-007·tohoku_1-007): 계통이 노선 경계를 넘는 곳은 선로가 이어져 있다.
# 그 쌍의 연결 행을 손 확인 행으로 두고(없으면 만든다), 계통이 향하는 역(*_toward)을 방면으로 적는다. 쓰이지 않는 행(노선·노드 없음)은 오류
# y_at: 같은 역에서 y 노선이 서는 노드가 at과 다를 때 그 노드(すすきの). from·to: 근거 표가 그 직통을 말하는 기간. 만드는 행에만 쓴다(있던 연결 행의 기간은 그대로)
for _x in ovr('tram_systems.json')['rows']:
    _yat=_x.get('y_at') or _x['at']
    if _x['at'] not in nodes or _yat not in nodes or _x['x'] not in lines or _x['y'] not in lines:
        # 보정 행(source_patch)으로 더한 노드·노선은 생성 중 컴파일에 없다
        if not _nopatch:err('tram_systems_unknown',(_x['at'],_x['x'],_x['y']))
        continue
    for _a,_b,_n,_m,_tw,_ow in ((_x['x'],_x['y'],_x['at'],_yat,_x.get('y_toward'),_x.get('x_toward')),(_x['y'],_x['x'],_yat,_x['at'],_x.get('x_toward'),_x.get('y_toward'))):
        _hit=[j for j in junctions if (j['line'],j['other'],j.get('at'))==(_a,_b,_n)]
        if not _hit:
            _hit=[dict(line=_a,other=_b,at=_n,source=_x['src'],verified=True,valid=[_x.get('from'),_x.get('to') or 'ongoing'],**{'continue':True})]
            if _m!=_n:_hit[0]['_other_at']=_m
            _hit[0]['_tw_made']=bool(_tw and _ow)
            junctions.append(_hit[0])
        for j in _hit:
            j['verified']=True;j['_ts']=True
            if _tw:j.setdefault('_toward',set()).add(_tw)
            # 이 노선 쪽 방면 역: 계통이 이 노선의 그 역 쪽에서 와서 상대 노선으로 곧장 들어간다. 분기 방향(side)은 그 역이 위쪽이면 down (10회차 G1 kanto_1-011 赤羽橋·芝園橋)
            if _ow:j.setdefault('_own_toward',set()).add(_ow)
            if _tw and _ow:j.setdefault('_tw_own',set()).add((_tw,_ow))
# 근거 표 THROUGH의 상대 쪽 노드(at[1])와 방면(a_toward·b_toward: 그 쪽 열차가 상대 노선에서 향하는 역). 상대 노드가 다르면 그 노드에서만 잇는다(京王 新宿–都営 新宿(新線新宿))
# 여객 직통 기간만 적은 행(passenger_only)·스위치백 직통 행(reverse)은 그 기간의 근거 행에만 방면을 건다. 기간 밖 같은 쌍의 자동 행(선로 연결)은 선형 방면 그대로다.
# reverse 행이면 그 기간 끝 역 이어짐이 진행 방향을 바꿔 상대 노선으로 들어가는 것이라 표식(route_link.reverse)을 건다 (11회차 S3)
_THR=ovr('hand_tables.json')['tables']['THROUGH']['값']
# 같은 역·같은 노선 쌍에 근거 행이 여럿이면(金谷 1969– 静岡 쪽만, 1973– 静岡·浜松 쪽) 방면은 그 근거 행 기간의 연결 행에만 건다 (4회차 chubu_2-001)
_THRP={(_x['a'],_x['b'],_x['at'][0],_x.get('from'),_x.get('to') or 'ongoing') for _x in _THR}|{(_x['b'],_x['a'],_x['at'][1],_x.get('from'),_x.get('to') or 'ongoing') for _x in _THR}
for _x in _THR:
    _po=bool(_x.get('passenger_only'));_pv=[_x.get('from'),_x.get('to') or 'ongoing'];_rv=_x.get('reverse')
    for _a,_b,_n,_m,_tw,_sd in ((_x['a'],_x['b'],_x['at'][0],_x['at'][1],_x.get('a_toward'),'a'),(_x['b'],_x['a'],_x['at'][1],_x['at'][0],_x.get('b_toward'),'b')):
        for j in junctions:
            if (j['line'],j['other'],j.get('at'))!=(_a,_b,_n):continue
            _jv=list(j.get('valid') or [None,'ongoing'])
            if _jv!=_pv and (_a,_b,_n,_jv[0],_jv[1]) in _THRP:continue
            _own=bool(j.get('verified')) and _jv==_pv
            if _po and not _own:continue
            # reverse: true면 두 쪽, "a"·"b"면 그 쪽 노선 끝 역 이어짐만(塩尻: 篠ノ井線→中央西線만, 中央東線→篠ノ井線은 곧게 이어짐)
            if _own and (_rv is True or _rv==_sd):j['_reverse']=True
            # reverse: false는 그 쌍이 곧게 이어진다는 근거(배선 서술·선로 그래프). 노드 사이 선형이 거칠어 각이 날카롭게 나와도 자동 표식을 달지 않는다(新松田 松田連絡線, 5회차)
            if _own and _rv is False:j['_noreverse']=True
            if _m!=_n:j['_other_at']=_m
            for t_ in ([_tw] if isinstance(_tw,str) else (_tw or [])):j.setdefault('_toward',set()).add(t_)
# 선로 연결 판정은 (역, 노선 쌍)마다 하나다: 근거 행이 한쪽(A→B)에만 있으면 상대 쪽(B→A) 행을 같은 기간으로 만든다. 상대 노선이 그 노드에 설 때만이다(다른 노드는 THROUGH가 양쪽을 다 갖는다).
# 방향은 생성기가 선형으로 정한다 (拝島·春日部·市ケ谷·鴫野 X자 교차 분기를 한쪽만 그리던 것, 9회차 L / X K122)
_JNP=[x_ for x_ in ovr('hand_tables.json')['tables']['JUNCTION_NOT']['값'] if not x_.get('route') and x_.get('line') and x_.get('other')]
def _jnot_pair(a,b,at):return any({x_['line'],x_['other']}=={a,b} and x_.get('at') in (None,at) for x_ in _JNP)
_jkey={(j['line'],j['other'],j.get('at')) for j in junctions}
_lstop=collections.defaultdict(set)
for s_ in stops:
    if s_['is_stop']:_lstop[routes[s_['route_id']]['line']].add(s_['node_id'])
_jm=[]
for j in junctions:
    a_=j.get('at')
    if not a_ or j['line']==j['other'] or (j['other'],j['line'],a_) in _jkey or a_ not in _lstop.get(j['other'],()) or a_ not in _lstop.get(j['line'],()):continue
    if j.get('other_route') or _jnot_pair(j['other'],j['line'],a_):continue
    # 방향 칸은 두지 않고(이쪽 노선에서의 side와 뜻이 다르다) 선형으로 가장 곧은 방면을 고르게 한다(_geo)
    k_=dict(line=j['other'],other=j['line'],at=a_,source='mirror',verified=bool(j.get('verified')),valid=j.get('valid') or [None,'ongoing'],_geo=True)
    _jm.append(k_);_jkey.add((k_['line'],k_['other'],a_))
junctions+=_jm
print('선로 연결 근거 행 대칭으로 더함',len(_jm))
jx=collections.defaultdict(list)
for j in junctions:
    if j.get('at'):jx[(j['line'],j['at'])].append(j)
def vec(a,b):
    p,q=ppos.get(a),ppos.get(b)
    if not p or not q:return None
    return (q['lat']-p['lat'],(q['lon']-p['lon'])*math.cos(math.radians(p['lat'])))
def is_cur(s):return s['valid_to']=='ongoing'
# 그날 선로: 노선별 (칸 양 끝, 시작, 끝). 끝난 연결의 다음 역·끝 역은 그날 열린 칸과 그날 서는 역으로 찾는다 (2회차 종합 K03)
_lspan=collections.defaultdict(list)
# 계통을 주면, 그 계통 안에서 막다른 노드(계통 끝 아님)로 가는 자기 칸의 두 노드 쌍은 자기 칸이 그날 열렸는지로만 본다.
# 塩尻 옛 자리: 본선 계통의 옛–새 칸(막다른 칸)은 1982 이전일에 닫히고 같은 두 노드 사이 辰野 경유 계통 칸은 그날 열린다. 노드 쌍만으로 보면 본선이
# 닫힌 막다른 칸으로 들어가 みどり湖 쪽 다음 역을 잃는다. 막다른 칸이 아닌 쌍(碓氷 横川–軽井沢처럼 다른 계통 칸을 빌려 지나는 곳)은 노선 단위 그대로다 (11회차)
for a_ in attr:_lspan[a_['line_id']].append((frozenset((edges[a_['edge_id']]['a'],edges[a_['edge_id']]['b'])),lohi(a_['valid_from'])[0] or '0000',(lohi(a_['valid_to'])[0] or '9999-12-31') if a_['valid_to'] not in (None,'ongoing') else '9999-12-31',a_['edge_id']))
_opc={};_spur_={}
def _spur_pairs(rid):
    """계통 안 막다른 노드(계통 끝 아님)로 가는 자기 칸: 노드 쌍 → 칸 ID"""
    if rid not in _spur_:
        deg_=collections.Counter(x for e_ in route_edges.get(rid,()) for x in (e_['a'],e_['b']))
        ends_={routes[rid].get('from'),routes[rid].get('to')}
        d_=collections.defaultdict(set)
        for e_ in route_edges.get(rid,()):
            if any(deg_[x]==1 and x not in ends_ for x in (e_['a'],e_['b'])):d_[frozenset((e_['a'],e_['b']))].add(e_['id'])
        _spur_[rid]=d_
    return _spur_[rid]
def open_on(line,day,rid=None):
    k_=(line,day,rid)
    if k_ not in _opc:
        if rid is None:_opc[k_]={p for p,f,u,_ in _lspan[line] if f<=day<u}
        else:
            op_=open_on(line,day);sp_=_spur_pairs(rid)
            if sp_:
                op_=set(op_)
                for p_ in [p_ for p_ in op_ if p_ in sp_]:
                    if not any(p==p_ and e in sp_[p_] and f<=day<u for p,f,u,e in _lspan[line]):op_.discard(p_)
            _opc[k_]=op_
    return _opc[k_]
# 정차 기간 사이 서지 않은 때(route_stop_gap, 高松 1959~2001 옛 자리로 나간 동안)에는 서지 않는다 (2회차 종합 K03)
_GAPS=collections.defaultdict(list)
for s_,a_,b_ in stop_gaps:_GAPS[id(s_)].append(((lohi(a_)[0] or '0000') if a_ else '0000',(lohi(b_)[0] or '9999-12-31') if b_ else '9999-12-31'))
def on_day(s,day):
    return (lohi(s['valid_from'])[0] or '0000')<=day<((lohi(s['valid_to'])[0] or '9999-12-31') if s['valid_to'] not in (None,'ongoing') else '9999-12-31') and not any(f_<=day<u_ for f_,u_ in _GAPS.get(id(s),()))
_END=collections.defaultdict(list)
def walk(rid,seq,step,cur,day=None,ext=False):
    """seq에서 한 방향으로 다음 정차역과 끝 역을 찾는다. cur이면 오늘, day면 그날 영업 구간 안에서만 본다. 둘 다 없으면 모든 시기.
    ext면 그 방향에 정차역이 없을 때 계통 끝 노드를 다음 역·끝 역으로 돌려준다"""
    L=VR.get(rid) or by_route[rid];i=VIDX.get((rid,seq))
    if i is None:return None,None
    if day is None and cur:day=TODAY
    op=open_on(routes[rid]['line'],day,rid) if day else None;nxt=last=None;k=i+step;at=L[i]['node_id'];off=True
    while 0<=k<len(L):
        if day:
            # 그날 영업하지 않는 옛 경로·옛 자리 역(藤曲·仙人峠)이 km 순으로 사이에 끼어 있으면 건너뛰고, 마지막으로 지난 역과 이어지는지 본다
            if frozenset((L[k]['node_id'],at)) not in op:
                if not on_day(L[k],day):k+=step;continue
                off=False;break
            at=L[k]['node_id']
        if L[k]['is_stop'] and (not day or on_day(L[k],day)):
            if not nxt:nxt=L[k]['node_id']
            last=L[k]['node_id']
        k+=step
    # 그 방향에 정차역이 없고 계통 끝까지 그날 선로가 이어지면 다음 역·끝 역은 계통 끝 노드다(정차역이 없는 연락선, 서지 않는 끝 노드. 5번 결정)
    if ext and off and not nxt:
        # 그 방향에서 그날 끝인 가장 가까운 행
        e_=None
        for y_,inw_,iv_ in _END.get(rid,()):
            if inw_!=-step or (y_['seq']-L[i]['seq'])*step<=0:continue
            if day and not any(_lo(a_)<=day<_lo(b_,True) for a_,b_ in iv_):continue
            if e_ is None or abs(y_['seq']-L[i]['seq'])<abs(e_['seq']-L[i]['seq']):e_=y_
        if e_ is not None and (not day or _sel_on(e_,day)):nxt=last=e_['node_id']
    return nxt,last
def _sel_on(s,day):
    """행 s를 그날 고를 수 있는가: 그날 서거나, 끝 노드로 고를 수 있는 기간(sel_iv)이다"""
    if on_day(s,day):return True
    return any((lohi(a_)[0] or '0000')<=day<((lohi(b_)[0] or '9999-12-31') if b_ not in (None,'ongoing') else '9999-12-31') for a_,b_ in s.get('sel_iv',()))
def neighbors(rid,seq,cur=False,day=None,ext=False):
    return walk(rid,seq,-1,cur,day,ext),walk(rid,seq,1,cur,day,ext)
# 끝 역 판정은 아래 넷이다. 같은 뜻은 한 함수로 묶고, 뜻이 다른 것은 이름과 차이를 여기 적는다 (B09, 10-2회차)
# ① 정차 이웃 기준 `_thru(앞, 뒤)`: neighbors·hop이 돌려준 두 방면에 모두 다음 역이 있으면 지나감, 아니면 끝(`isend`).
#    언제로 보느냐(오늘·그날·모든 시기)는 neighbors에 넘기는 인자가 정하고 판정은 하나다. `isend0`은 정차 토막으로 나누기 전 행 전체의 값이다
# ② 그날 정차만 `_term_on(날)`(연결 고리 안): 그날 이 역 앞뒤 순번에 서는 역이 있는가. walk와 달리 그날 선로가 이어지는지는 보지 않는다.
#    정차 토막을 나누는 데만 쓴다(옛 경로로 바로 옆 정차가 비는 날도 끝이 아니다, 室蘭本線 豊浦)
# ③ 칸 소속 기준 `_END`·`_oend`: 그날 한쪽 칸만 계통 노선 소속인 행이 끝. 노선 단위 보기(VR·VE)·옛 선형 얹기·앞 역 빌림·계통 기간 자르기·기록 하한까지 본
#    날마다의 끝이다. 끝 노드 행·끝 이어짐·확장 다음 역이 읽는다
# ④ 칸 소속 한 날 `era_end(계통, 순번, 기간)`: 기간 시작 날 이 역 양쪽 칸(계통 칸, 노선 소속 행)이 이 노선 것이었나. ③과 같은 물음이지만 보기·얹기·자르기 없이
#    route_edges만 보고 이웃 행에 닿는 칸만 센다. 합치면 기간 한정 직통 판정이 바뀌어(③은 옛 선형·빌린 칸을 이 계통 칸으로 봄) 따로 둔다
#    `thru_then`은 새 판정이 아니라 ④의 'through'와 ①의 끝을 함께 쓰는 조건이다
def _thru(a,b):
    """정차 이웃 기준 지나감: 두 방면(neighbors·hop 결과) 모두 다음 역이 있다. 끝 역(isend)은 그 반대 (B09, 10-2회차)"""
    return bool(a[0] and b[0])
def first_hop(rid,seq,step,day):
    """seq에서 그 방향으로 그날 선로로 처음 닿는 노드 (정차역이 아니어도)"""
    L=VR.get(rid) or by_route[rid];i=VIDX.get((rid,seq))
    if i is None:return None
    op=open_on(routes[rid]['line'],day,rid);at=L[i]['node_id'];k=i+step
    while 0<=k<len(L):
        if frozenset((L[k]['node_id'],at)) in op:return L[k]['node_id']
        if on_day(L[k],day):return None
        k+=step
    return None
import datetime as _dtm
def _rep_day(pd):
    """연결 기간을 대표하는 날. 끝나지 않았으면 기준일, 끝났으면 끝 전날(시작보다 앞서지 않게)"""
    if pd[1] in (None,'ongoing'):return max(TODAY,lohi(pd[0])[1] or '0000') if pd[0] else TODAY
    e_=lohi(pd[1])[0] or '9999-12-31'
    try:d_=(_dtm.date.fromisoformat(e_)-_dtm.timedelta(days=1)).isoformat()
    except ValueError:d_=e_
    return max(d_,lohi(pd[0])[0] or '0000') if pd[0] else d_
def _change_days(rid,pd):
    """기간 pd 안에서 그 계통의 정차역·선로가 바뀌는 날들(시작 포함, 정렬)"""
    # 끝이 범위([A..B]·해·달)면 범위 상한까지의 바뀌는 날도 본다. 범위 안에서 다음 역이 바뀌면(筑波線 土浦 환승 1918~[1950..1979]: 1959-07-01 真鍋 → 新土浦) 거기서 나눈다 (12회차 B4)
    lo_=lohi(pd[0])[0] or '0000';hi_=(lohi(pd[1])[1] or '9999-12-31') if pd[1] not in (None,'ongoing') else '9999-12-31'
    ds={lo_}
    for x in VR.get(rid) or by_route[rid]:
        for v in (x['valid_from'],x['valid_to']):
            if v not in (None,'ongoing'):
                d_=lohi(v)[0]
                if d_ and lo_<d_<hi_ and d_>FLOOR:ds.add(d_)
        # 정차 공백(route_stop_gap)의 시작·끝도 다음 역이 바뀌는 날이다 (名鉄常滑線 新日鉄前 1944–1964 공백: 河和線 太田川 이어짐 다음 역, 9회차 L K57)
        for g_ in _GAPS.get(id(x),()):
            for d_ in g_:
                if d_ and lo_<d_<hi_ and d_>FLOOR:ds.add(d_)
    for p,f,u,_ in _lspan[routes[rid]['line']]:
        for d_ in (f,u):
            if lo_<d_<hi_ and d_>FLOOR:ds.add(d_)
    return sorted(ds)
def _split_days(ds,pd,fn):
    """기간 pd를 바뀌는 날 ds(정렬)로 나눠 토막마다 fn(그 토막 대표 날)을 부르고, 결과가 같은 이웃 토막은 합친다. [(토막, 결과)]"""
    out=[]
    elo_,ehi_=lohi(pd[1]) if pd[1] not in (None,'ongoing') else (None,None)
    for i,d in enumerate(ds):
        f_=pd[0] if i==0 else d;u_=pd[1] if i==len(ds)-1 else ds[i+1]
        # 끝이 범위인 기간을 범위 안의 날에서 나누면, 범위 하한 뒤 토막의 끝은 「그 토막 끝까지 이어졌거나 그 전에 끝남」이라 범위다.
        # 마지막 토막은 그 날부터 범위 상한 사이에 끝난다 (시작 범위 토막을 범위 상한에서 자르는 c4 규칙과 짝, 12회차 B4)
        if elo_ and elo_!=ehi_:
            if i==len(ds)-1:
                if i>0 and d>elo_:u_=f'[{d}..{ehi_}]'
            elif ds[i+1]>elo_:u_=f'[{max(elo_,d if i>0 else (lohi(pd[0])[0] or elo_))}..{ds[i+1]}]'
        if i==len(ds)-1:rd=_rep_day((f_,u_))
        elif i==0:
            rd=max(lohi(pd[0])[1] or d if pd[0] else d,FLOOR)
            # 범위 상한이 다음 변화보다 늦으면 첫 토막의 시작 날로 보되 기준일보다 앞서지 않게 한다(折尾 [1893-06-30..1988-03-13]의 中間 쪽 앞 토막이 빠졌다)
            if rd>=ds[1]:rd=max(d,FLOOR) if max(d,FLOOR)<ds[1] else d
        else:rd=d
        v=fn(rd)
        if out and out[-1][1]==v:out[-1]=((out[-1][0][0],u_),v)
        else:out.append(((f_,u_),v))
    return out
def split_by_day(rid,pd,fn):
    """pd를 그 계통의 바뀌는 날로 나눠 _split_days로 판정한다"""
    return _split_days(_change_days(rid,pd),pd,fn)
def era_end(rid,seq,valid):
    """기간 한정 직통의 시작 날에 이 역이 그 계통의 끝이었으면 끊긴 쪽('up'·'down'), 아니면 None.
    이관·연장으로 끝 역이 시기마다 다르면 지금은 지나가는 역도 그때는 끝이다 (金沢 2015–2024, 八戸 2002–2010). 끝 역 판정 ④(neighbors 아래 목록)"""
    t=_lo(valid[0]);L=VR.get(rid) or by_route[rid];i=VIDX.get((rid,seq))
    if i is None or t=='0000':return None
    ln=routes[rid]['line'];n=L[i]['node_id']
    def cut(step):
        # 그 방향으로 이 노드에서 나가는 계통 구간이 그날 이 노선 것이었는지 본다. 사이에 낀 폐역·옛 자리·나중 역은 상관없다.
        # 노선이 끊겨 먼 곳에 살아 있는 역이 있어도 끝이다 (八戸 2002: 盛岡 남쪽)
        # 그 방향 이웃이 여럿이면(옛 선로와 새 선로, 関屋 1951: 白山(旧)·白山) 하나라도 그날 이 노선 칸이면 지나간다
        ks=[L[k]['node_id'] for k in (range(i-1,-1,-1) if step<0 else range(i+1,len(L)))]
        es=[e for e in route_edges[rid] if n in (e['a'],e['b']) and other(e,n) in ks]
        return not any(_lo(a_['valid_from'])<=t<_lo(a_['valid_to'],True) for e in es for a_ in _RA[(ln,e['id'])])
    gone=[step for step in (-1,1) if cut(step)]
    if len(gone)==1:return 'up' if gone[0]<0 else 'down'
    # 그날 두 방면 모두 이 노선 칸이 있었으면 지나가는 역이었다(오늘은 끝이어도, 新開地 1968–1998 阪急神戸高速線)
    return 'through' if not gone else None
def _bounded(s):
    """정차 기간. 모르는 시작·끝(NULL)은 그 계통 노선이 그 역에 닿는 구간의 기간으로 묶는다 (감사 T2-03: 끝 NULL을 무한으로 봐 계통이 끝난 뒤의 환승이 생겼음)"""
    f,t=s['valid_from'],s['valid_to']
    if f is not None and t is not None:return f,t
    r_=routes[s['route_id']]
    vals=[a_ for e in route_edges[s['route_id']] if s['node_id'] in (e['a'],e['b']) for a_ in _RA[(r_['line'],e['id'])]]
    if not vals:return f,t
    if f is None:f=min(vals,key=lambda a_:lohi(a_['valid_from'])[0] or '0000')['valid_from']
    if t is None:t=max(vals,key=lambda a_:lohi(a_['valid_to'])[1] or '9999-12-31')['valid_to']
    return f,t
def _maybe_period(s,o):
    """두 정차 기간이 겹칠 수 있는 기간(이른 시작의 이른 끝 < 늦은 끝의 늦은 끝). 겹침이 확실하지 않아도 낸다. 없으면 None"""
    (sf,st),(of,ot)=_bounded(s),_bounded(o)
    f=max((sf,of),key=lambda x:lohi(x)[0] or '0000')
    t=min((st,ot),key=lambda x:(lohi(x)[1] or '9999-12-31') if x not in (None,'ongoing') else '9999-12-31')
    if (lohi(f)[0] or '0000')>=((lohi(t)[1] or '9999-12-31') if t not in (None,'ongoing') else '9999-12-31'):return None
    return f,t
def period(s,o):
    """두 정차 기간의 겹침. 겹치지 않으면 None"""
    (sf,st),(of,ot)=_bounded(s),_bounded(o)
    f=max((sf,of),key=lambda x:lohi(x)[0] or '0000')
    t=min((st,ot),key=lambda x:(lohi(x)[1] or '9999-12-31') if x else '9999-12-30')
    if (lohi(f)[1] or '0000')>=((lohi(t)[0] or '9999-12-31') if t else '9999-12-30'):return None
    return f,t
def flow_of(s,o,day=None):
    """환승 흐름. 상대 노선이 그날 그 역을 지나가면 ①, 끝나면 들어오는 쪽이 내 위쪽인지 아래쪽인지 (2회차 종합 K05).
    상대는 계통 하나가 아니라 같은 노선의 그날 모든 계통으로 본다(姪浜: 筑肥線이 계통만 나뉘고 이어짐)"""
    cur=is_cur(o)
    pr,nx=neighbors(o['route_id'],o['seq'],cur,day)
    if _thru(pr,nx):return 'through','route',None,None
    ol_=routes[o['route_id']]['line'];dirs={}
    for o2 in node_stops.get(o['node_id'],()):
        if routes[o2['route_id']]['line']!=ol_ or o2 is o or (day and not on_day(o2,day)) or (not day and not period(o,o2)):continue
        for x in neighbors(o2['route_id'],o2['seq'],is_cur(o2),day):
            if x[0]:dirs.setdefault(x[0],x)
    for x in (pr,nx):
        if x[0]:dirs.setdefault(x[0],x)
    if len(dirs)>=2:
        # 두 방면 다음 역이 서로 반대쪽이면 지나감이다
        ks=list(dirs);vs=[vec(o['node_id'],k_) for k_ in ks]
        if any(vs[i] and vs[j] and vs[i][0]*vs[j][0]+vs[i][1]*vs[j][1]<0 for i in range(len(vs)) for j in range(i+1,len(vs))):return 'through','route',None,None
    other=pr if pr[0] else nx
    # 계통 안에 다음 역이 없는 끝(숨은 끝 너머 확장 행만 있는 옛 경로 계통, 長尾線 瓦町)은 확장 역을 다음 역으로 본다
    if not other[0]:
        pr2,nx2=neighbors(o['route_id'],o['seq'],cur,day,ext=True)
        other=pr2 if pr2[0] else nx2
    if not other[0]:return 'unknown',None,None,None
    v=vec(s['node_id'],other[0])
    # 다음 역이 25 m 근거가 없어 좌표를 비운 노드면(12회차 2차 동결 독립 감사 1회차 F1: 濁池·御所橋) 상대 계통을 같은 쪽으로 더 가서 좌표 있는 첫 역으로 방향을 잰다.
    # 비워 두면 흐름이 unknown이라 환승 번호 원이 붙지 않는다
    if not v:
        L_=by_route.get(o['route_id']) or []
        i_=next((k_ for k_,x_ in enumerate(L_) if x_['seq']==o['seq']),None)
        j_=next((k_ for k_,x_ in enumerate(L_) if x_['node_id']==other[0]),None)
        if i_ is not None and j_ is not None and j_!=i_:
            st_=1 if j_>i_ else -1;k_=j_+st_
            while v is None and 0<=k_<len(L_):
                if L_[k_]['node_id']!=s['node_id']:v=vec(s['node_id'],L_[k_]['node_id'])
                k_+=st_
    mp,mn=neighbors(s['route_id'],s['seq'],is_cur(s),day)
    # 지금 끝 역이라도 화면에는 그 너머 옛·이관 구간 역이 이어 나온다(B안). 비는 쪽은 모든 시기의 이웃으로 채워 방향을 잰다 (디자인 감사 T02, 敦賀 北陸新幹線)
    if not _thru(mp,mn):
        ap,an=neighbors(s['route_id'],s['seq'],False)
        mp=mp if mp[0] else ap;mn=mn if mn[0] else an
    # 모든 시기에도 서는 이웃이 없는 계통(정차역 하나와 분기점·신호장만인 연결선: 富山 南北接続線의 富山駅)은 계통 순서의 바로 옆 노드(서지 않는 노드)로
    # 방향을 잰다. 비워 두면 흐름이 unknown이라 환승 번호 원이 화면 위아래 어디에도 붙지 않았다 (10-2회차 D5)
    if not mp[0] and not mn[0]:
        L_=by_route.get(s['route_id']) or []
        i_=next((k_ for k_,x_ in enumerate(L_) if x_['seq']==s['seq']),None)
        if i_ is not None:
            def _adj(step):
                k_=i_+step
                while 0<=k_<len(L_):
                    if L_[k_]['node_id']!=s['node_id'] and vec(s['node_id'],L_[k_]['node_id']):return L_[k_]['node_id']
                    k_+=step
                return None
            mp=(_adj(-1),);mn=(_adj(1),)
    best=None
    if v:
        du=dd=None
        if mp[0]:
            w=vec(s['node_id'],mp[0])
            if w:du=v[0]*w[0]+v[1]*w[1]
        if mn[0]:
            w=vec(s['node_id'],mn[0])
            if w:dd=v[0]*w[0]+v[1]*w[1]
        # 한쪽 이웃만 있으면(계통 맨 끝 역) 그 이웃과 같은 쪽인지 반대쪽인지로 정한다. 없는 쪽을 늘 진 것으로 두면 맨 위 끝에서 늘 ③이 된다
        if du is not None and dd is not None:best='up' if du>dd else 'down'
        elif du is not None:best='up' if du>0 else 'down'
        elif dd is not None:best='down' if dd>0 else 'up'
    return best or 'unknown','coord' if best else None,other[0],other[1]
def hav_km(a,b):
    p,q=ppos.get(a),ppos.get(b)
    if not p or not q:return 9.0
    return dist_m(p['lat'],p['lon'],q['lat'],q['lon'])/1000
# 선로가 이어질 수 있는가 (2회차 종합 U06·K01·K04). 철도·지하철·노면전차는 같은 바퀴·레일 방식이라 궤간이 같으면 들어간다(宮島線↔本線, 京津線↔東西線).
# AGT·모노레일·리니어·강삭·가이드웨이 버스·무궤조 전차는 같은 방식끼리만이다. 궤간·방식은 그날 그 역에 걸리는 line_gauge 행(노선 행의 gauge)이 먼저이고,
# 행이 없으면 노선 종류에서 방식만 읽는다(궤간 모름은 막지 않음). 單線並列·三線軌条처럼 행이 둘이면 하나라도 맞으면 된다
# 第三軌条는 架空 집전 노선과 직통할 수 없어 다른 묶음이다(丸ノ内線↔有楽町線, 名城線↔上飯田線, 千日前線↔今里筋線). 磁気浮上(リニモ·HSST)은 鉄輪式リニア와 다르다
_SYSCLS=SYSCLS
_seg_cache={}
def _on_seg(line,f,t,n):
    """노드 n이 그 노선의 f–t 구간 위(끝 포함)에 있는가. 그 노선 계통 순서로 본다"""
    n=SPLIT_OF.get(n,n);k=(line,f,t,n)
    if k not in _seg_cache:
        hit=False
        for rid_,d_ in route_rank.items():
            if routes[rid_]['line']!=line or f not in d_ or t not in d_ or n not in d_:continue
            lo_,hi_=sorted((d_[f],d_[t]))
            if lo_-1e-6<=d_[n]<=hi_+1e-6:hit=True;break
        _seg_cache[k]=hit or n in (f,t)
    return _seg_cache[k]
def _gstate(line,n,day,att=True):
    """그날 그 역에서 노선의 (방식 묶음, 궤간) 집합. 궤간 모름은 None"""
    seg=set();whole=set()
    for g in lines[line].get('gauge') or []:
        if not(_lo(g.get('valid_from'))<=day<_lo(g.get('valid_to'),True)):continue
        if g.get('from_node') and g.get('to_node'):
            if not _on_seg(line,g['from_node'],g['to_node'],n):continue
            seg.add((_SYSCLS.get(g['system'],g['system']),g.get('gauge')))
        else:whole.add((_SYSCLS.get(g['system'],g['system']),g.get('gauge')))
    # 옛 선형 계통(따로 계통, 2번안 2026-11-23)의 가운데 역은 구간 행이 본선 계통 순서로 적혀 닿지 않는다. 그 계통이 붙는 두 끝의 구간 행을 따른다
    # (近鉄名古屋線 옛 諏訪 1938–1956 1067: 四日市 앞뒤 구간 행)
    if not seg and att:
        for rid_,d_ in route_rank.items():
            if routes[rid_]['line']!=line or not routes[rid_].get('old') or n not in d_:continue
            e0_,e1_=min(d_,key=d_.get),max(d_,key=d_.get)
            if n in (e0_,e1_):continue
            for x_ in (e0_,e1_):
                seg|={y_ for y_ in _gstate(line,x_,day,False) if y_[1] is not None}
    # 그 역에 걸리는 구간 행이 있으면 노선 전체(그 밖 구간) 행보다 앞선다 (近鉄名古屋線 江戸橋–中川 1938~1959 1067)
    return seg or whole or {(_SYSCLS.get(lines[line].get('type'),lines[line].get('type')),None)}
def _fits(a,b):
    return any(x[0]==y[0] and (x[1] is None or y[1] is None or x[1]==y[1]) for x in a for y in b)
def _gstate_e(line,a,b,day):
    """그날 노선 line의 칸 a–b의 (방식 묶음, 궤간) 집합. 두 끝이 다 든 구간 행이 먼저다(越後湯沢: 越後湯沢–ガーラ湯沢 1435, 高崎–宮内 1067)"""
    seg=set();whole=set()
    for g in lines[line].get('gauge') or []:
        if not(_lo(g.get('valid_from'))<=day<_lo(g.get('valid_to'),True)):continue
        if g.get('from_node') and g.get('to_node'):
            if _on_seg(line,g['from_node'],g['to_node'],a) and _on_seg(line,g['from_node'],g['to_node'],b):seg.add((_SYSCLS.get(g['system'],g['system']),g.get('gauge')))
        else:whole.add((_SYSCLS.get(g['system'],g['system']),g.get('gauge')))
    # 칸 두 끝이 다 든 구간 행이 없으면(옛 경로 칸: 名古屋線 諏訪 1938–1956) 그 역에 걸린 행으로 본다.
    # 그 역(또는 옛 선형 계통이 붙는 곳)에 걸린 구간 행이 있으면 노선 전체 행보다 앞선다 (釜石線 옛 足ヶ瀬–仙人峠 762)
    if seg:return seg
    g_=_gstate(line,a,day)
    if g_!=whole and any(x[1] is not None for x in g_):return g_
    return whole or g_
def _gstate_n(line,n,ys,day):
    """그날 노선 line이 n에서 이웃 ys 쪽 칸들로 가진 (방식, 궤간) 집합. 이웃이 없으면 역 단위"""
    ys=[y for y in (ys or ()) if y]
    if not ys:return _gstate(line,n,day)
    return set().union(*[_gstate_e(line,n,y,day) for y in ys])
def _gfit(l1,n,ys1,l2,m,ys2,day):
    """그날 l1(n에서 ys1 쪽)과 l2(m에서 ys2 쪽) 선로의 궤간·방식이 맞는가 (3회차 W1a: 칸 단위. 大曲·新庄·越後湯沢)"""
    return _fits(_gstate_n(l1,n,ys1,day),_gstate_n(l2,m,ys2,day))
def _gsplit(l1,l2,pd):
    """기간 pd를 두 노선 궤간 행의 시작·끝 날로 나눈 토막들"""
    ds=sorted({_lo(v) for l_ in (l1,l2) for g in lines[l_].get('gauge') or [] for v in (g.get('valid_from'),g.get('valid_to')) if v not in (None,'ongoing') and _lo(pd[0])<_lo(v)<_lo(pd[1],True)})
    out=[];cur=pd[0]
    for d in ds:out.append((cur,d));cur=d
    out.append((cur,pd[1]))
    return out
def track_ok(l1,l2,n,pd,ys1=None,m=None,ys2=None):
    """기간 pd 가운데 두 노선 선로가 그 역에서 이어질 수 있는 토막들. 이웃(ys1·ys2)을 주면 그 칸의 궤간으로 본다"""
    ds={_lo(pd[0])}
    for l_ in (l1,l2):
        for g in lines[l_].get('gauge') or []:
            for v in (g.get('valid_from'),g.get('valid_to')):
                if v not in (None,'ongoing') and _lo(pd[0])<_lo(v)<_lo(pd[1],True):ds.add(_lo(v))
    ds=sorted(ds);out=[]
    for i,d in enumerate(ds):
        f_=pd[0] if i==0 else d;u_=pd[1] if i==len(ds)-1 else ds[i+1]
        if not _gfit(l1,n,ys1,l2,m or n,ys2,d):continue
        if out and out[-1][1]==f_:out[-1]=(out[-1][0],u_)
        else:out.append((f_,u_))
    return out
def _clip(pd,j):
    """근거 표 junction에 적힌 기간으로 자른다. 적힌 기간이 없으면 그대로"""
    v_=j.get('valid') or [None,'ongoing']
    if v_[0] is None and v_[1] in (None,'ongoing'):return pd
    # 이른 날이 같으면 범위 쪽을 고른다. 근거 표 시작이 범위([1988-07-16..1996-03-16])인데 정차 시작(1988-07-16)과 이른 날이 같다고
    # 확정 날로 바뀌면 근거가 없는 날을 확정으로 적는다 (宮福線 福知山, 10회차 G1 kinki_2-013 감사 K177). 끝도 같다(늦은 날이 같으면 범위)
    def _hi_(x):return '9999-12-31' if x in (None,'ongoing') else (lohi(x)[1] or '9999-12-31')
    f_=max((pd[0],v_[0]),key=lambda x:(_lo(x),_hi_(x)));u_=min((pd[1],v_[1]),key=lambda x:(_lo(x,True),_lo(x)))
    return (f_,u_) if _lo(f_)<_lo(u_,True) else None
def cover(cand,s,per_route=False):
    """후보마다 이 역과 겹치는 기간을 고르는 순서대로 채운다. 앞 후보가 덮은 기간은 빼고 남은 토막만 둔다.
    상대 노선을 한 후보로만 고르면 다른 계통·옛 노드가 맡던 기간의 연결이 빠진다 (감사 TOP-01)"""
    out=[];done=[]
    for c in sorted(cand,key=lambda c:pick_key(c,s)):
        pd0_=period(s,c[0])
        if not pd0_:continue
        # 앞 후보와 그 역에서 칸을 함께 쓰지 않는 다른 계통(다른 방면의 갈래)은 그 기간을 빼지 않고 따로 잇는다
        # (唐津線 山本: 筑肥線 伊万里 방면과 虹ノ松原 방면, 西武新宿線 東村山: 西武園線 두 계통, 3회차 kyushu_1-007·kanto_3-10)
        es_={f_ for f_ in _RPE.get(c[0]['route_id'],{}) if c[1] in f_} if per_route else set()
        # 후보가 서지 않던 때(정차 공백)는 덮지 않고 다음 후보에 남긴다(高松 予讃線 1959–2001 공백 동안은 高松（旧）: 琴平線 高松築港 쪽 환승이 빠져 비대칭이던 것, 9회차 L / X K123)
        pcs_=[pd0_]
        for g0,h0 in _GAPS.get(id(c[0]),()):
            g_=None if g0=='0000' else g0;h_=None if h0=='9999-12-31' else h0;nx_=[]
            for f_,u_ in pcs_:
                if (h_ is not None and h_<=_lo(f_)) or (g_ is not None and g_>=_lo(u_,True)):nx_.append((f_,u_));continue
                if g_ is not None and _lo(f_)<g_:nx_.append((f_,g_))
                if h_ is not None and h_<_lo(u_,True):nx_.append((h_,u_))
            pcs_=nx_
        for pd in pcs_:
            f,t=pd;cur=f
            for g,h in sorted([d_ for d_,e_ in done if not es_ or not e_ or e_&es_],key=lambda x:_lo(x[0])):
                if _lo(h,True)<=_lo(cur):continue
                if _lo(g)>=_lo(t,True):break
                if _lo(g)>_lo(cur):out.append((c[0],c[1],(cur,g)))
                if h in (None,'ongoing'):cur=None;break
                if _lo(h,True)>_lo(cur):cur=h
            if cur is not None and _lo(cur)<_lo(t,True):out.append((c[0],c[1],(cur,t)))
            done.append((pd,es_))
    return out
_BRANK={'same_group':1,'moved':2,'doc':2,'official':2,'near_150':2,'hand':3}
def _brank(n,m):
    if m==n:return 0
    w_=HUBPAIR.get(frozenset((n,m)))
    if w_:return _BRANK.get(w_[0],3)
    return 1 if nodes[n].get('group') and nodes[n].get('group')==nodes[m].get('group') else 4
def pick_key(c,s):
    n=s['node_id'];o,m=c
    pr,nx=neighbors(o['route_id'],o['seq'],is_cur(o))
    # 묶음 안 다른 노드끼리는 상대가 지나가는 노드를 먼저 고른다 (東西線 仙台: 仙石線은 あおば通에서 끝나지만 仙台를 지나감, 2회차 종합 K05)
    # 묶음 안 다른 노드끼리는 환승 근거가 센 쪽(같은 노드 > 같은 group > 문서·공식 환승 표·150 m > 손 표 간접 환승)을 먼저, 그다음 상대가 지나가는 노드, 가까운 노드 순
    # (阪神 野田: 千日前線은 野田阪神(문서·같은 건물)이고 玉川(손 표 537 m)가 아니다, 3회차 kinki_2-012)
    # 같은 근거 등급이면 이름이 같은 노드나 그 역의 「駅前」 정류장을 먼저 고른다(阪神 本線 野田의 北大阪線 상대는 같은 이름 野田 정류장이지 지나가는 海老江가 아니다.
    # JR 伊野의 とさでん 상대는 역 앞 伊野駅前이다, 6회차 2026-11-28).
    # 仙台(K05)은 지나가는 노드가 같은 이름 역이라 그대로다
    return (is_cur(o)!=is_cur(s),m!=n,_brank(n,m),m!=n and not _same_or_ekimae(n,m),m!=n and not _thru(pr,nx),round(hav_km(n,m),3),not _thru(pr,nx),o['route_id'],o['seq'])
def _same_or_ekimae(n,m):
    """두 노드가 같은 이름이거나 한쪽이 다른 쪽의 「駅前」 정류장인가. 이름이 없으면 아니다"""
    return same_station_name(_ja_base(n),_ja_base(m)) is not None
_JAB={}
def _ja_base(x):
    """노드의 기간 없는 일본어 이름 (환승 상대 고르기용)"""
    if not _JAB:
        for y_ in names:
            if y_['entity_type']=='node' and y_['lang']=='ja' and not y_.get('line') and not y_.get('valid_from') and not y_.get('valid_to'):_JAB.setdefault(y_['id'],y_['text'])
    return _JAB.get(x)
def pick(cand,s):
    """같은 노선의 후보 정차 행 중 표시할 하나. 오늘 상태가 같은 것, 가까운 것, 지나가는 것 순"""
    n=s['node_id']
    def key(c):
        o,m=c
        pr,nx=neighbors(o['route_id'],o['seq'],is_cur(o))
        return (is_cur(o)!=is_cur(s),m!=n,round(hav_km(n,m),3),not _thru(pr,nx),o['route_id'],o['seq'])
    return min(cand,key=key)
# 상대 노선의 끝 역이면 그쪽 화면에서는 이어짐이다. 위키에 한쪽만 그려져 있어도 양쪽을 만든다
for j in list(junctions):
    if j.get('at') and j['other']!=j['line'] and not any(x['other']==j['line'] for x in jx.get((j['other'],j['at']),[])):
        jx[(j['other'],j['at'])].append(dict(line=j['other'],other=j['line'],at=j['at'],implied=True))
# ── 선형 방향 (3회차 전수 점검 W1a, 판 2026-11-15.1). 갈래·이어짐의 방향은 이웃 역 좌표의 각도가 아니라 그 역에서 나가는 칸 선형(geometry)의
# 시작 방향(역에서 300 m, 짧은 칸은 칸 길이의 45%까지)으로 잰다. 이웃 역이 멀거나 노선이 역을 나가 크게 굽으면 좌표 각도가 반대로 나온다
# (日生線 山下, 鈴鹿線 伊勢若松, 鳴門線 池谷, 吉都線 都城, 和歌山線 王寺, 信楽線 貴生川). 배포 선형(OSM 뺌)이 없는 칸은 이웃 노드 좌표로 잰다
# 근거 표 THROUGH가 방향(*_side)을 적은 행
_THSIDE={(x_['a'],x_['b'],x_['at'][0]) for x_ in HTAB.get('THROUGH',[]) if x_.get('a_side')}|{(x_['b'],x_['a'],x_['at'][1]) for x_ in HTAB.get('THROUGH',[]) if x_.get('b_side')}
_GEOC={g['edge']:g['coords'] for g in load_geo()}
_EPAIR=collections.defaultdict(list)
for _eid,_e in edges.items():_EPAIR[frozenset((_e['a'],_e['b']))].append(_eid)
_ELINES=collections.defaultdict(set)
for _a in attr:_ELINES[_a['edge_id']].add(_a['line_id'])
GEO_D=300.0
_gdc={}
def _unit(v):
    if not v:return None
    l_=math.hypot(*v)
    return (v[0]/l_,v[1]/l_) if l_ else None
def _orient(eid,x):
    """칸 eid 선형을 노드 x에서 나가는 차례로. 선형은 앞 노드(a)에서 뒤 노드(b)로 그려져 있으므로 그 차례로 정한다(gen_tiles joined·audit_ext _gdir와 같은 규칙).
    전에는 노드 좌표에 가까운 끝을 x 쪽으로 봐서, 칸 끝이 분기점 합류로 옮겨져 역 좌표가 칸 가운데쯤 오면(電鉄富山駅・エスタ前 支線) 방향을 거꾸로 재어
    곧게 지나가는 179° 이어짐에 1° 스위치백 표식이 붙었다 (11회차 독립 전수 점검 G2). x가 두 끝이 아닐 때만 가까운 끝으로 정한다"""
    cs=_GEOC.get(eid)
    if not cs or len(cs)<2:return None
    e_=edges[eid]
    if x==e_['a'] and x!=e_['b']:rev=False
    elif x==e_['b'] and x!=e_['a']:rev=True
    else:
        px=ppos.get(x)
        rev=(cs[-1][0]-px['lon'])**2+(cs[-1][1]-px['lat'])**2<(cs[0][0]-px['lon'])**2+(cs[0][1]-px['lat'])**2 if px else e_['a']!=x
    return cs[::-1] if rev else cs
def gde(eid,x):
    """칸 eid를 노드 x에서 나갈 때의 시작 방향(북, 동 단위 벡터)"""
    k_=(eid,x)
    if k_ in _gdc:return _gdc[k_]
    e_=edges[eid];v_=None;c_=_orient(eid,x)
    if c_:
        cl=math.cos(math.radians(c_[0][1]))
        def _mv(p,q):return ((q[1]-p[1])*111320.0,(q[0]-p[0])*111320.0*cl)
        tot=sum(math.hypot(*_mv(p,q)) for p,q in zip(c_,c_[1:]))
        lim=min(GEO_D,0.45*tot);acc=0.0;tg=c_[-1]
        for p,q in zip(c_,c_[1:]):
            l_=math.hypot(*_mv(p,q))
            if l_>0 and acc+l_>=lim:
                f_=(lim-acc)/l_;tg=(p[0]+(q[0]-p[0])*f_,p[1]+(q[1]-p[1])*f_);break
            acc+=l_
        v_=_unit(_mv(c_[0],tg))
    if v_ is None:
        w_=vec(x,other(e_,x));v_=_unit(w_)
    _gdc[k_]=v_
    return v_
def gd(x,y,line=None):
    """x에서 이웃 y로 나가는 칸의 시작 방향. 노선이 주어지면 그 노선 칸을 먼저 본다"""
    es_=_EPAIR.get(frozenset((x,y)),[])
    if line:es_=sorted(es_,key=lambda e_:line not in _ELINES[e_])
    return gde(es_[0],x) if es_ else _unit(vec(x,y))
def ucos(u,v):return u[0]*v[0]+u[1]*v[1] if u and v else None
def tdeg(u,v):
    """두 방향 사이 각(도). 제 계통 안쪽 방향과 상대 방향 사이 각이면 180°가 곧게 이어짐, 0°가 되돌아감"""
    c_=ucos(u,v)
    return None if c_ is None else math.degrees(math.acos(max(-1.0,min(1.0,c_))))
_RPE={rid_:{frozenset((e_['a'],e_['b'])):e_['id'] for e_ in es_} for rid_,es_ in route_edges.items()}
_SIDX={}
for _rid,_L in by_route.items():
    for _k,_x in enumerate(_L):_SIDX[(_rid,_x['seq'])]=_k
# ── 노선 단위 보기 (2번안 2026-11-23): 걷기 계산(다음 역·끝 역·그날의 계통 끝·줄기)은 옛 선형 계통(route old)을 그것이 붙는 본 계통(host)에
# 다시 얹은 행·칸으로 한다. 2번안 전에는 본 계통 안 옛 선로(alt)라 본 계통 행·칸에 함께 있던 것이다. 저장하는 계통·정차·칸은 그대로다.
# VR[계통] 걷는 행, VE 칸, VPE (양 끝 → 칸), VIDX[(계통, seq)] 행 위치. 옛 선형 가운데 행은 host 행 복사본으로 두 붙는 역 사이(막다른 옛 선형은
# 좌표로 가까운 쪽)에 사이 seq로 끼우고, 붙는 역 행은 host 행과 옛 선형 붙는 역 행 기간을 합친 복사본이다(2번안 전 한 행)
VR={};VE={};VPE={};VIDX={};VORIG={};HOSTED=collections.defaultdict(set);_VINS=set()
def _vcopy(x,**kw):
    y=dict(x,**kw);VORIG[id(y)]=x
    if id(x) in _GAPS:_GAPS[id(y)]=_GAPS[id(x)]
    return y
_vins=collections.defaultdict(list)
for _q,_v in routes.items():
    if not _v.get('old'):continue
    _Lq=by_route.get(_q) or []
    for _h in sorted((h for h,w in routes.items() if h!=_q and w['line']==_v['line'] and not w.get('old') and by_route.get(h)),key=lambda h:(routes[h].get('role')!='main',h)):
        _L=by_route[_h];_pos={x['node_id']:k for k,x in enumerate(_L)}
        _off=[k for k,x in enumerate(_Lq) if x['node_id'] not in _pos]
        if not _off or _off[-1]-_off[0]+1!=len(_off):continue
        _ha=_off[0]>0;_hb=_off[-1]<len(_Lq)-1
        if not(_ha or _hb):continue
        _mid=_Lq[_off[0]:_off[-1]+1];_att=[]
        if _ha:_att.append((_pos[_Lq[_off[0]-1]['node_id']],_Lq[_off[0]-1]))
        if _hb:_att.append((_pos[_Lq[_off[-1]+1]['node_id']],_Lq[_off[-1]+1]))
        if _ha and _hb:
            _ia=_att[0][0]
            if _ia>_att[1][0]:_mid=_mid[::-1];_ia=_att[1][0]
        else:
            _ia=_att[0][0];_mid=_mid if _ha else _mid[::-1];_f=ppos.get(_mid[0]['node_id'])
            # 붙는 역이 본 계통 맨 끝이면 바깥쪽(끝 너머)은 붙는 역 자신과의 거리로 잰다. 안쪽 이웃이 붙는 역보다 옛 선형에 가까울 때만 안쪽에 끼운다.
            # 전에는 바깥쪽을 늘 먼 것으로 봐 끝 너머로 뻗던 옛 선형(目蒲線 田園調布–多摩川園 ~2000)이 안쪽(奥沢–田園調布 사이)에 끼어
            # 田園調布에서 目黒 쪽 다음 역이 多摩川이 되었다 (10회차 F1, AF-B9)
            def _vd(k,_L=_L,_f=_f,_ia=_ia):
                if not _f:return 1e9
                if not(0<=k<len(_L)):k=_ia
                g_=ppos.get(_L[k]['node_id'])
                return (g_['lat']-_f['lat'])**2+(g_['lon']-_f['lon'])**2 if g_ else 1e9
            if _vd(_ia+1)>_vd(_ia-1):_mid=_mid[::-1];_ia-=1
        _vins[_h].append((_ia,_mid,_q,_att));HOSTED[_h].add(_q);break
for _h,_L in by_route.items():
    if not _vins.get(_h):VR[_h]=_L;VE[_h]=route_edges.get(_h,[]);VPE[_h]=_RPE.get(_h,{});continue
    _aiv=collections.defaultdict(list)
    for _ia,_mid,_q,_att in _vins[_h]:
        for _k,_x in _att:_aiv[_k].append(_x)
    _rows=[]
    for _k,_x in enumerate(_L):
        if _k in _aiv:
            _ws=[_x]+_aiv[_k]
            # 합친 행은 한 기간에 한 정차 여부라, 하나라도 서는 행이 있으면 기간은 서는 행들로만 잰다. 서지 않는 옛 선형 붙는 노드 행(옛 선로가 본선에 다시 붙는
            # 분기 노드)의 기간까지 넣으면 그 노드가 서지 않던 때도 정차로 보여 다음 역이 된다(土讃線 大杉 1934–1954: 옛 土佐穴内 대신 새 土佐穴内) (10회차 F1, AF-B9)
            if any(w['is_stop'] for w in _ws):_ws=[w for w in _ws if w['is_stop']]
            _rows.append(_vcopy(_x,valid_from=min((w['valid_from'] for w in _ws),key=lambda v:_lo(v)),valid_to=max((w['valid_to'] for w in _ws),key=lambda v:_lo(v,True)),is_stop=int(any(w['is_stop'] for w in _ws))))
        else:_rows.append(_x)
    for _ia,_mid,_q,_att in sorted(_vins[_h],key=lambda t:-t[0]):
        _s0=_L[_ia]['seq'] if _ia>=0 else _L[0]['seq']-1;_s1=_L[_ia+1]['seq'] if _ia+1<len(_L) else _s0+1
        _cp=[_vcopy(x,route_id=_h,seq=_s0+(_s1-_s0)*(i+1)/(len(_mid)+1)) for i,x in enumerate(_mid)];_VINS.update(id(x) for x in _cp)
        _rows=_rows[:_ia+1]+_cp+_rows[_ia+1:]
    VR[_h]=_rows
    VE[_h]=list(route_edges.get(_h,[]))+[e for _,_,_q,_ in _vins[_h] for e in route_edges.get(_q,[])]
    VPE[_h]=dict(_RPE.get(_h,{}))
    for _,_,_q,_ in _vins[_h]:VPE[_h].update(_RPE.get(_q,{}))
for _h,_L in VR.items():
    for _k,_x in enumerate(_L):VIDX[(_h,_x['seq'])]=_k
def _vrow(y,h):
    """보기 행을 연결 계산이 쓰는 원래 행으로(host 행 복사본만, 옛 선형 가운데 행은 보기 행 그대로)"""
    o=VORIG.get(id(y))
    return o if o is not None and o['route_id']==h else y
print('노선 단위 보기: 옛 선형 계통을 얹은 계통',len(_vins),'얹은 옛 선형',sum(len(v) for v in _vins.values()))
def hop(rid,seq,step,day=None,strict=False):
    """계통 rid의 seq 역에서 step 방향으로 계통 칸으로 처음 닿는 (노드, 칸). day면 그날 그 노선 칸이 열린 것 먼저.
    strict면 그날 열린 칸이 없을 때 날짜 없이 되돌아가지 않는다(스위치백 표식 판단은 그 행 기간의 선로로만, 5회차 追分 1892–1981)"""
    L=VR.get(rid) or by_route[rid];i=VIDX.get((rid,seq))
    if i is None:return None,None
    at=L[i]['node_id'];P=VPE.get(rid,{});op=open_on(routes[rid]['line'],day,rid) if day else None
    k=i+step
    while 0<=k<len(L):
        f_=frozenset((at,L[k]['node_id']))
        if f_ in P and (op is None or f_ in op):return L[k]['node_id'],P[f_]
        k+=step
    return hop(rid,seq,step,None) if day and not strict else (None,None)
def rdir(rid,seq,step,day=None,strict=False):
    """계통 rid의 seq 역에서 step 방향으로 나가는 칸의 시작 방향"""
    y_,eid_=hop(rid,seq,step,day,strict)
    if not y_:return None
    return gde(eid_,VR[rid][VIDX[(rid,seq)]]['node_id'])
_RBL=collections.defaultdict(list)
for _rid in routes:_RBL[routes[_rid]['line']].append(_rid)
def _thru_e(B,x):
    """노선 B가 x를 지나는 계통의 (계통, 위쪽 칸, 아래쪽 칸). 본선 계통 먼저. 없으면 None"""
    for rid_ in sorted(_RBL.get(B,()),key=lambda r_:(routes[r_].get('role')!='main',r_)):
        for x_ in by_route.get(rid_,()):
            if x_['node_id']!=x:continue
            u_,d_=hop(rid_,x_['seq'],-1),hop(rid_,x_['seq'],1)
            if _thru(u_,d_):return rid_,u_[1],d_[1]
    return None
def side_geo(B,x,A,arid=None):
    """노선 B가 x를 지날 때 노선 A(계통 arid)의 선로가 갈라지는 방향. A의 칸이 시작하는 방향이 B의 위쪽(up)·아래쪽(down) 칸 중 어느 쪽과 나란한가.
    A가 x를 지나거나(X자) 칸을 B와 함께 쓰거나 두 방향의 차이가 작으면(직각 교차) None"""
    t_=_thru_e(B,x)
    if not t_:return None
    rid_,eu,ed=t_
    if arid:es_={e_ for f_,e_ in _RPE.get(arid,{}).items() if x in f_}-{eu,ed}
    else:es_={e_['id'] for e_ in adj[x] if A in _ELINES[e_['id']] and B not in _ELINES[e_['id']]}
    if len(es_)!=1:return None
    va=gde(next(iter(es_)),x);cu,cd=ucos(va,gde(eu,x)),ucos(va,gde(ed,x))
    if cu is None or cd is None or abs(cu-cd)<0.5:return None
    return 'up' if cu>cd else 'down'
# 위키 노선도·좌표로 정한 분기 방향을 선형으로 고친다. 사람이 확인한 행(junction_side.json, 근거 표 THROUGH의 *_side)은 고치지 않고
# 선형과 다르면 경고로 남겨 감사(K53)가 본다. 반대 화면 행(implied)에도 방향을 채운다
for _j in list(junctions)+[x_ for v_ in list(jx.values()) for x_ in v_ if x_.get('implied')]:
    if not _j.get('at') or _j['line'] not in lines or _j['other'] not in lines:continue
    _sg=side_geo(_j['line'],_j['at'],_j['other'],_j.get('other_route'))
    if not _sg or _j.get('side')==_sg:continue
    if _j.get('_hand_side') or (_j['line'],_j['other'],_j['at']) in _THSIDE:
        # 방향 없는 손 행이 그 역에서 끝나는 지선(唐津線 岸嶽 지선 山本)의 이음이면 본선 선형과 견주지 않는다
        if not _j.get('side') and any(L_ and _j['at'] in (L_[0]['node_id'],L_[-1]['node_id']) for r_,L_ in by_route.items() if routes[r_]['line']==_j['line']):continue
        WARN['side_geo_hand'].append((_j['line'],_j['other'],_j['at'],_j.get('side'),_sg));continue
    if _j.get('side'):WARN['side_geo_fix'].append((_j['line'],_j['other'],_j['at'],_j.get('side'),_sg))
    _j['side']=_sg
print('선형으로 고친 분기 방향',len(WARN['side_geo_fix']),'손 행과 선형이 다름',len(WARN['side_geo_hand']))
# 직각 교차처럼 선형으로 방향이 안 갈리고(side_geo None) 방향 칸도 빈 행은 근거 표 THROUGH의 방면을 쓴다.
# A→B 행의 a_toward(A 열차가 B에서 향하는 역)는 B→A 행 쪽에서 보면 지나가는 노선 B 위의 방면 역(_own_toward)이다.
# 新栄町 公園線→栄町線 車道 쪽 곡선: 선형을 노선별 정류장 점으로 바로 그리자 십자 교차가 직각이 되어 방향이 비었음 (6회차 2026-11-28, 회귀 r5-xing2-45)
_THTW=collections.defaultdict(set)
for _x in _THR:
    # 스위치백 직통이라고 밝힌 행은 쓰지 않는다: 되돌아 나가므로 갈래 선로가 방면 역과 같은 쪽에 있다
    if _x.get('reverse') and _x.get('reverse') is not False:continue
    for _a,_b,_m,_tw,_pv in ((_x['a'],_x['b'],_x['at'][1],_x.get('a_toward'),(_x.get('from'),_x.get('to') or 'ongoing')),(_x['b'],_x['a'],_x['at'][0],_x.get('b_toward'),(_x.get('from'),_x.get('to') or 'ongoing'))):
        for t_ in ([_tw] if isinstance(_tw,str) else (_tw or [])):_THTW[(_b,_a,_m)].add((t_,_pv,_x.get('reverse') is False))
_n_tw=0;_n_nr=0
for _j in junctions:
    if _j.get('side') or _j.get('_own_toward') or not _j.get('at'):continue
    _jv=list(_j.get('valid') or [None,'ongoing'])
    # 선형(side_geo)으로 방향이 안 갈린 행에서, 근거 행이 진행 방향을 바꾸지 않는다고 밝힌 직통(reverse: false)은 방면 역이 뒤의 기간·역 좌표 각도보다 앞선다. 기간이 이 행과 똑같을 때만이다
    # (西宮北口 今津線→神戸本線. 생성기가 좌표로 이미 방향을 적은 행(十字街)에는 걸리지 않아 junction_side로 둔다. 6회차 2026-11-29)
    _nr=sorted({t_ for t_,pv_,nr_ in _THTW.get((_j['line'],_j['other'],_j['at']),()) if nr_ and list(pv_)==_jv})
    if _nr:_j['_own_toward']=set(_nr);_n_nr+=1;continue
    # 기간이 이 행과 똑같은 근거 행의 방면이 먼저다(十字街: 1913–1992 末広町 쪽, –현재 魚市場通 쪽). 없으면 기간이 겹치는 행
    _c=_THTW.get((_j['line'],_j['other'],_j['at']),())
    _t=sorted({t_ for t_,pv_,_ in _c if list(pv_)==_jv}) or sorted({t_ for t_,pv_,_ in _c if _lo(pv_[0])<_lo(_jv[1],True) and _lo(_jv[0])<_lo(pv_[1],True)})
    if _t:_j['_thtw']=set(_t);_n_tw+=1
print('방향 빈 행에 쓸 근거 표 방면이 있는 분기',_n_tw,'되돌아가지 않는 근거로 정한 분기',_n_nr)
def _tag_thtw(ls_,r,s,j):
    """방금 낸 분기 행에 근거 표 방면으로 정한 방향 후보를 붙인다(역 좌표 보충 뒤에도 비면 그때 쓴다)"""
    L0_=by_route[r['id']];i0_=_SIDX.get((r['id'],s['seq']))
    ts_=sorted({'down' if k<i0_ else 'up' for k,x in enumerate(L0_) if x['node_id'] in j['_thtw'] and k!=i0_}) if i0_ is not None else []
    for l_ in ls_:
        if ts_:l_['_thtw_sides']=ts_
def _heads(rid,at,ts):
    """계통이 역 at에서 방면 역 ts 가운데 하나로 가는가(그 계통의 at 아닌 자리에 있는가)"""
    return any(x['node_id'] in ts and x['node_id']!=at for x in by_route[rid])
def _tw_pick(o,pr,nx,j):
    """방면 역(j['_toward'])이 상대 계통에서 이 역의 위쪽이면 pr, 아래쪽이면 nx. 상대 계통에 없는 역은 그 노선 다른 계통 순서로도 찾지 않는다"""
    L_=by_route[o['route_id']];i_=_SIDX[(o['route_id'],o['seq'])];out=[]
    for t_ in sorted(j['_toward']):
        k_=next((k for k,x in enumerate(L_) if x['node_id']==t_),None)
        if k_ is None or k_==i_:WARN['toward_miss'].append((o['route_id'],t_));continue
        x_=pr if k_<i_ else nx
        if x_[0] and x_ not in out:out.append(x_)
    return out
def _inside(rid,seq,mp,day,strict=False):
    """끝 역에서 이 계통이 들어오는 쪽(-1 위쪽·1 아래쪽). 바로 옆 정차역이 아니라 그날 계통 칸으로 본다: 옆 노드가 숨은 노드(신호장·분기점)이고 그 너머가 확장 행뿐이면
    정차역 이웃이 없어도 칸은 그쪽에 있다 (田端信号場–上中里 東北貨物線·田端信号場–三河島 田端貨物線·吹田貨物ターミナル–尼崎 北方貨物線, 9회차 L K68)"""
    u_,d_=hop(rid,seq,-1,day,strict)[0],hop(rid,seq,1,day,strict)[0]
    if u_ and not d_:return -1
    if d_ and not u_:return 1
    return -1 if mp[0] else 1
def _alt_cont(s,r,mp,oid,m,o,pd,ys_own,xs,own_fn,rr,group_near):
    """방면별 계통 후보: 끝 역 이어짐이 상대 계통 o에서 되돌아가는 방면(선형 각이 기준 미만)만 고를 수 있을 때, 그날 같은 노드에 선 상대 노선의 다른 계통에서
    곧게 나가는 방면(기준 이상, 가장 곧은 것)이 있으면 그 계통의 다음 역·끝 역으로 이음 행을 내고 True. 없으면 아무것도 하지 않고 False
    (内房線 蘇我 1958 전: 外房線 본선 계통은 蘇我에서 誉田 쪽뿐, 千葉 쪽 곧은 방면은 옛 경로 계통 蘇我–本千葉(旧)–千葉(旧), 3회차 W1a 확인 목록 → 9회차 L K68)"""
    rd_=_rep_day(pd);w_=rdir(r['id'],s['seq'],_inside(r['id'],s['seq'],mp,rd_),rd_)
    if w_ is None:return False
    th_=sharp_c(r['line'],oid)
    if xs is not None:
        a0_=tdeg(w_,rdir(o['route_id'],o['seq'],xs,rd_))
        if a0_ is None or a0_>=th_:return False
    best=None
    for o2 in node_stops.get(m,()):
        if routes[o2['route_id']]['line']!=oid or o2['route_id']==o['route_id'] or not on_day(o2,rd_):continue
        if rr and o2['route_id']!=rr:continue
        for st2 in (-1,1):
            h2_=hop(o2['route_id'],o2['seq'],st2,rd_)[0]
            if not h2_ or frozenset((m,h2_)) not in open_on(oid,rd_):continue
            a_=tdeg(w_,rdir(o2['route_id'],o2['seq'],st2,rd_))
            if a_ is None or a_<th_:continue
            if not _gfit(r['line'],s['node_id'],ys_own,oid,m,{h2_},rd_):continue
            x_=walk(o2['route_id'],o2['seq'],st2,False,rd_)
            if not x_[0] or own_fn(x_[0],pd):continue
            if best is None or a_>best[0]:best=(a_,o2,st2)
    if not best:return False
    _,o2,st2=best;n0_=len(links)
    for pd2,(nxt2,term2) in split_by_day(o2['route_id'],pd,lambda d,o2=o2,st2=st2:walk(o2['route_id'],o2['seq'],st2,False,d)):
        if nxt2:add_link(s,oid,rr,'continue',None,group_near(m),nxt2,term2,None,None,pd2,o2)
    if len(links)>n0_:WARN['cont_alt_route'].append((r['id'],s['node_id'],oid,o['route_id'],o2['route_id'],pd));return True
    return False
def sharp_c(a,b):
    """이어짐으로 보는 가장 작은 선형 각 (rules.turn_limit: 노면전차끼리 30°, 그 밖 75°)"""
    return turn_limit(lines[a].get('type'),lines[b].get('type'))
# JUNCTION_NOT의 계통 한정 행(route): 그 계통에서만 그 노선(other)·계통(other_route)과 선로가 이어지지 않는다(尾久 경유 계통 赤羽→埼京線). 노선 단위 행은 gen_wiki가 건다
_JNR=[x_ for x_ in HTAB.get('JUNCTION_NOT',[]) if x_.get('route')]
_JNR_USED=set()
def _jnot_route(rid,n,oid,orr):
    for i_,x_ in enumerate(_JNR):
        if x_['route']==rid and x_['at']==n and ((x_.get('other_route') and x_['other_route']==orr) or (not x_.get('other_route') and x_.get('other')==oid)):
            _JNR_USED.add(i_);return True
    return False
# 노선별 칸(edge ID)의 소속 기간. 같은 두 역 사이를 다른 선로로 잇는 옛 선형·새 선형은 다른 칸이다
_lspanE=collections.defaultdict(lambda:collections.defaultdict(list))
for a_ in attr:_lspanE[a_['line_id']][a_['edge_id']].append((lohi(a_['valid_from'])[0] or '0000',(lohi(a_['valid_to'])[0] or '9999-12-31') if a_['valid_to'] not in (None,'ongoing') else '9999-12-31'))
def _all_own(orid,own_ids,day,own_pairs=frozenset()):
    """상대 계통의 그날 열린 칸이 모두 이 계통 칸인가. 칸은 선로(edge ID)로 본다.
    두 역 쌍으로 보면 같은 두 역 사이의 옛 선형과 새 선형이 한 칸으로 겹쳐, 옛 경로 계통이 본선으로 돌아오는 분기가 사라졌다
    (信越本線 軽井沢 ← 横川–軽井沢 옛 선로, 篠ノ井線 西条·明科, 鹿児島本線 戸畑, 和歌山線 田井ノ瀬. 사용자 지적 2026-11-19)"""
    # 여객 이력 계통(extra)은 같은 두 역 사이의 별선이어도 같은 노선 다른 계통과 잇지 않는다(和歌山線 短絡線 1962–1972, 정한 규칙 4회차 kinki_3-004). 그래서 역 쌍으로 본다
    if routes[orid].get('extra'):
        op_=open_on(routes[orid]['line'],day)
        remp_={f_ for f_ in _RPE.get(orid,{}) if f_ in op_}
        return bool(remp_) and remp_<=own_pairs
    sp_=_lspanE[routes[orid]['line']]
    rem_={e_['id'] for e_ in route_edges[orid] if any(f_<=day<u_ for f_,u_ in sp_.get(e_['id'],()))}
    return bool(rem_) and rem_<=own_ids
# 묶음은 사슬로 이어지므로 같은 묶음이라고 다 환승이 아니다 (日本橋~三越前~新日本橋).
# 환승은 같은 노드·같은 group·채택한 환승 쌍(위 HUBPAIR)만이다 (spec route_link transfer 근원)
def linked(a,b):
    if a==b:return True
    if hub_not(a,b):return False
    if frozenset((a,b)) in HUBPAIR:return True
    # 같은 group이어도 400 m 넘게 떨어진 다른 사업자 노드는 채택 쌍일 때만 (K07)
    return nodes[a].get('group')==nodes[b].get('group') and (not _far(a,b) or bool(_ops_of(a)&_ops_of(b)))
# ── 계통 끝 노드 행 (5번 결정 2026-11-19, 입력 단계 재구성 2026-11-20) ──
# 계통 끝 너머 다른 노선의 역을 이 계통 역처럼 붙이던 확장 행(extend.json)은 더 만들지 않는다. 대신 연결 행을 만들기 전에 행 기간을 정한다.
# ① 계통 끝 노드 행은 그 끝에 닿는 계통 칸이 그 노선으로 영업한 기간(계통 자기 행 기간 안) 내내 있다. 끝 역이 나중에 생겼거나(熊本高専前 1995,
#    三岐朝明 1950) 먼저 정차를 그친(東野田町九丁目 1944, 三岐朝明 신호장 1989) 동안도 승하차 불가 끝 노드(가운데 회색, 고를 수 있음)로 보인다.
# ② 끝 노드는 그 노드를 지나가는 다른 계통 화면에도 보인다. 그 계통 행도 끝 노드가 끝인 기간 가운데 그 계통 칸이 닿는 동안으로 늘린다(徳島線 끝 佃 → 土讃線 佃 행).
# 행 기간(valid_from·valid_to)과 서지 않은 때는 그대로 두고, 고를 수 있는 기간(sel_from·sel_to)만 따로 적는다. 그래서 행 기간을 쓰는 다른 계산
# (다음 역·끝 역, 옛 경로 건너뛰기, 환승, 환승 쌍, 임시역 표식)은 바뀌지 않는다. 고를 수 있는 기간은 끝 노드 찾기(walk)·선로 연결 기간(_alive)·끝 이어짐과
# 내보내는 route_stop(행 기간을 늘리고 늘린 동안 정차 행이면 route_stop_gap)에서만 쓴다
_EXTROWS=[]
def _iv_sub(ivs,cut):
    """기간 목록에서 [cut) 를 뺀다 (EDTF 하한 기준). 끝 칸도 하한으로 견준다: 「[..날]」의 하한은 0000-01-01이라(lohi) _lo(x)와 _lo(x,True)는
    None·ongoing 밖에서 늘 같고, 끝 없는 cut(None·ongoing)은 뒤 토막이 없다. 연결 행 다듬기에 따로 두던 _iv_cut은 모든 입력에서 이것과 같아 합쳤다 (10-2회차)"""
    out=[]
    for f_,t_ in ivs:
        a_,b_=_lo(f_),_lo(t_,True);c0,c1=_lo(cut[0]),_lo(cut[1],True)
        if c1<=a_ or c0>=b_:out.append((f_,t_));continue
        if c0>a_:out.append((f_,cut[0]))
        if c1<b_:out.append((cut[1],t_))
    return out
_reindex()
def _ivu(iv):
    """기간들의 합집합(시작 순)"""
    out=[]
    for f_,t_ in sorted(iv,key=lambda x:_lo(x[0])):
        if out and _lo(f_)<=_lo(out[-1][1],True):
            if _lo(t_,True)>_lo(out[-1][1],True):out[-1]=(out[-1][0],t_)
        else:out.append((f_,t_))
    return out
def _ivx(A,B):
    """두 기간 목록의 교집합. 같은 날이면 앞 목록(A)의 값을 쓴다"""
    out=[]
    for f1,t1 in A:
        for f2,t2 in B:
            f_=f2 if _lo(f2)>_lo(f1) else f1
            t_=t2 if _lo(t2,True)<_lo(t1,True) else t1
            if _lo(f_)<_lo(t_,True):out.append((f_,t_))
    return out
def _minus(A,B):
    for c_ in B:A=_iv_sub(A,c_)
    return A
def _selivs(s_):
    """행을 고를 수 있는 기간들: 행 기간과 끝 노드로 고를 수 있는 기간(sel_iv). 사이의 빈 날은 넣지 않는다 (검토 L1)"""
    return _ivu([(s_['valid_from'],s_['valid_to'] or 'ongoing')]+[x_ for x_ in s_.get('sel_iv',()) if _lo(x_[0])<_lo(x_[1],True)])
def _hull(s_):
    iv_=_selivs(s_)
    return (min((x[0] for x in iv_),key=lambda v:_lo(v)),max((x[1] for x in iv_),key=lambda v:_lo(v,True)))
def _ecover(s_,iv_):
    """행 s_를 iv_(기간 목록) 동안 고를 수 있게 한다(sel_iv). 늘린 동안 정차가 아니면 고를 수 있는 서지 않은 때다.
    행 기간은 바꾸지 않으므로 범위로만 아는 날(「[..1972-11-12]」)도 그대로 넣는다(都電 吾妻橋線 끝 吾妻橋一丁目 1960–1972)"""
    add_=[(f0_,t0_) for f0_,t0_ in iv_ if f0_ and t0_ and _lo(f0_)<_lo(t0_,True)]
    if not add_:return 0
    s_.setdefault('sel_iv',[]).extend(add_)
    return 1
def _lead_clip(rid_,eid_,iv_):
    """앞 역을 붙인 칸은 그 기간에만 이 계통 칸이고, 그 칸을 빌려 준 계통에서는 그 기간 칸이 아니다"""
    p_=_LEAD_EIV.get((rid_,eid_))
    if p_:iv_=_ivx(iv_,[p_])
    q_=_LEAD_TAKE.get((rid_,eid_))
    if q_:iv_=_minus(list(iv_),[q_])
    return iv_
def _edge_iv(rid_,n_):
    """계통 rid_의 칸 가운데 노드 n_에 닿는 칸들이 그 계통 노선 소속이던 기간들"""
    ln_=routes[rid_]['line']
    return [x_ for e in route_edges.get(rid_,()) if n_ in (e['a'],e['b']) and e['a']!=e['b'] for x_ in _lead_clip(rid_,e['id'],[(a_['valid_from'],a_['valid_to']) for a_ in _RA[(ln_,e['id'])]])]
def _clip_iv(iv_,f0,t0):
    iv_=[(f_ if _lo(f_)>=_lo(f0) else f0,t_ if _lo(t_,True)<=_lo(t0,True) else t0) for f_,t_ in iv_]
    return [(f_,t_) for f_,t_ in iv_ if _lo(f_)<_lo(t_,True)]
_rspan={}
for rid_,L_ in VR.items():
    if L_:_rspan[rid_]=(min((y['valid_from'] for y in L_),key=lambda v:_lo(v)),max((y['valid_to'] for y in L_),key=lambda v:_lo(v,True)))
# 계통의 끝은 날마다 정한다 (검토 M3, 2026-11-21): 그날 한쪽 칸은 계통 노선 소속인데 반대쪽 칸은 아닌(또는 칸이 없는) 행이 그날의 끝이다.
# 가장 바깥 행은 그 한 경우다. 앞쪽 구간이 폐지·이관되면(徳島線 佃 1962~, 播但線 飾磨港 폐지 뒤 姫路) 안쪽 행이 끝이 되고,
# 계통 가운데가 남의 노선 소속이면(土讃線 佃–阿波池田 1914–1962는 徳島線) 그 양쪽(佃·阿波池田)이 자기 선로의 끝이다.
# 계통 정의의 시작·끝 노드(from/to)는 가장 넓은 범위일 뿐이다. _END[계통] = [(행, 안쪽 방향, 끝인 기간들)].
# 끝 노드 행 덮개·끝 이어짐·다음 역 찾기·끝 노드 표시가 모두 이것만 읽는다 (끝 역 판정 ③, neighbors 아래 목록)
_END=collections.defaultdict(list)
def _own_iv(rid_,e_):
    iv_=[(a_['valid_from'],a_['valid_to'] or 'ongoing') for a_ in _RA[(routes[rid_]['line'],e_['id'])]]
    # 이 계통에 얹은 옛 선형 계통(노선 단위 보기)이 앞 역으로 빌려 간 칸은 보기에서 이 계통 칸이다 (中央本線 田立–坂下 1973 전)
    if _LEAD_BY.get((rid_,e_['id'])) in HOSTED.get(rid_,()):
        p_=_LEAD_EIV.get((rid_,e_['id']))
        return _ivx(iv_,[p_]) if p_ else iv_
    return _lead_clip(rid_,e_['id'],iv_)
# 노선 단위 보기(VR·VE)로 판정하고, 행은 연결 계산이 쓰는 원래 행으로 적는다
for rid_,L_ in VR.items():
    if rid_ in _HID_R or len(L_)<2:continue
    if routes[rid_].get('closed'):
        # 닫힌 계통(순환)은 행 순서로 양쪽을 나눌 수 없어 가장 바깥 행만 본다
        T_=[_ivu(_clip_iv(_edge_iv(rid_,y_['node_id']),*_rspan[rid_])) for y_ in L_]
        for inw_,ord_ in ((1,range(len(L_))),(-1,range(len(L_)-1,-1,-1))):
            acc_=[]
            for i_ in ord_:
                if not T_[i_]:continue
                e_=[x for x in _minus(list(T_[i_]),acc_) if _lo(x[0])<_lo(x[1],True) and _lo(x[1],True)>FLOOR]
                if e_ and _vrow(L_[i_],rid_)['route_id']==rid_ and id(L_[i_]) not in _VINS:_END[rid_].append((_vrow(L_[i_],rid_),inw_,e_))
                acc_=_ivu(acc_+T_[i_])
        continue
    sq_={}
    for y_ in L_:sq_.setdefault(y_['node_id'],y_['seq'])
    ga_=collections.defaultdict(list)
    for e in VE.get(rid_,()):
        if e['a']!=e['b']:ga_[e['a']].append(e);ga_[e['b']].append(e)
    def _side(y_,e0_):
        """행 y_에서 칸 e0_ 쪽으로 가면 만나는 첫 행의 순번 (행 없는 노드는 한 갈래로만 지나간다)"""
        at_,e_=y_['node_id'],e0_
        for _ in range(60):
            nx_=other(e_,at_)
            if nx_ in sq_ and nx_!=y_['node_id']:return sq_[nx_]
            c_=[x for x in ga_[nx_] if x is not e_]
            if len(c_)!=1:return None
            at_,e_=nx_,c_[0]
        return None
    for y_ in L_:
        lo_,up_=[],[]
        for e in ga_.get(y_['node_id'],()):
            k_=_side(y_,e)
            if k_ is None:continue
            (lo_ if k_<y_['seq'] else up_).extend(_own_iv(rid_,e))
        lo_=_ivu(_clip_iv(lo_,*_rspan[rid_]));up_=_ivu(_clip_iv(up_,*_rspan[rid_]))
        for inw_,a_,b_ in ((1,up_,lo_),(-1,lo_,up_)):
            # 기록 하한(1950) 전에만 끝이던 기간은 끝으로 보지 않는다 (연결과 같은 하한)
            e_=[x for x in _minus(list(a_),b_) if _lo(x[0])<_lo(x[1],True) and _lo(x[1],True)>FLOOR]
            # 얹은 옛 선형 가운데 행의 끝은 그 옛 선형 계통 자신의 끝(_END[옛 계통])이 맡는다
            if e_ and id(y_) not in _VINS:_END[rid_].append((_vrow(y_,rid_),inw_,e_))
_ENDROW={id(y_) for E_ in _END.values() for y_,_,_ in E_}
def _oend(rid2_,o_,day_=None):
    """행 o_가 그날(날짜가 없으면 어느 날이든) 계통 rid2_의 끝(날마다 정한 끝)이면 안쪽 방향(1·-1), 아니면 0. 행 위치(첫·마지막 행)로 보지 않는다"""
    for y_,inw_,iv_ in _END.get(rid2_,()):
        if y_ is o_ and (day_ is None or any(_lo(a_)<=day_<_lo(b_,True) for a_,b_ in iv_)):return inw_
    return 0
def _cut_end(rid2_,o_,base_):
    """기간들을 행 o_가 끝인 기간의 경계에서 나눈다(나눈 토막마다 끝인지가 하나다)"""
    bs_=sorted({v_ for y_,_,iv_ in _END.get(rid2_,()) if y_ is o_ for a_,b_ in iv_ for v_ in (_lo(a_),_lo(b_,True))})
    out_=[]
    for f_,t_ in base_:
        cur_=f_
        for b_ in bs_:
            if _lo(cur_)<b_<_lo(t_,True):out_.append((cur_,b_));cur_=b_
        out_.append((cur_,t_))
    return out_
_ENDIV=collections.defaultdict(list)
for E_ in _END.values():
    for y_,_,iv_ in E_:_ENDIV[id(y_)]+=iv_
# 옛 선형 계통이 host(노선 단위 보기)에 붙는 끝은 노선 안 이음이라 고를 수 있는 끝 노드가 아니다 (菊池線 옛 선형 끝 熊本高専前: 1995 개업 전에는 그 자리를
# 흐린 미래 역으로 둔다. 2번안 전에는 본 계통 안이라 끝이 아니었다)
_HOSTOF={q_:h_ for h_,qs_ in HOSTED.items() for q_ in qs_}
_HOSTN={q_:{x['node_id'] for x in by_route.get(h_,())} for q_,h_ in _HOSTOF.items()}
def _attach_end(rid_,y_):return rid_ in _HOSTN and y_['node_id'] in _HOSTN[rid_]
_ecov=_pcov=0
for rid_,E_ in _END.items():
    for y_,inw_,iv_ in E_:
        if not _attach_end(rid_,y_):_ecov+=_ecover(y_,iv_)
# 끝 노드는 그 노드를 지나는 다른 계통 화면에도 보인다. 단 두 계통이 그 자리에서 선로로 이어질 때만이다 (검토 H2: 品川 山手線 끝 ≠ 新幹線 品川).
# 이어짐 근거: 같은 노선, 또는 그 노드가 어느 계통에서도 승객이 서지 않는 노드(분기점·신호장), 또는 두 노선 사이 연결 근거 행(jx). 끝 이어짐과 같은 근거다
_pub_e={s_['node_id'] for s_ in stops if s_['is_stop']}
_EXJ=ovr('extend.json')
_EXL=collections.defaultdict(set)   # 손 방면 자료: 계통 → 끝에서 이어지는 노선(방면 첫 역에 서는 노선)
_ysl=collections.defaultdict(set)
for s_ in stops:
    if s_['is_stop']:_ysl[s_['node_id']].add(routes[s_['route_id']]['line'])
for r_,v_ in _EXJ.items():
    # 없는 계통을 가리키는 행은 쓰이지 않는다. 생성 중 컴파일이 아니면 오류 (10회차 DB-13)
    if r_ not in routes:
        if not _nopatch:err('extend_dead',r_)
        continue
    for g_ in (v_ if isinstance(v_,list) else [v_]):
        for sd_ in ('start','end'):
            for y_ in g_.get(sd_) or ():_EXL[r_]|=_ysl.get(SPLIT.get((routes[r_]['line'],y_),y_),set())
def _conn_ev(r1,r2,X):
    A_,B_=routes[r1]['line'],routes[r2]['line']
    if A_==B_:return True
    if _jnot_route(r1,X,B_,r2) or _jnot_route(r2,X,A_,r1):return False
    if X not in _pub_e or B_ in _EXL.get(r1,()):return True
    return any(j_['other']==B_ for j_ in jx.get((A_,X),())) or any(j_['other']==A_ for j_ in jx.get((B_,X),()))
_endt=collections.defaultdict(list)
for rid_,E_ in _END.items():
    for y_,inw_,iv_ in E_:
        if not _attach_end(rid_,y_):_endt[y_['node_id']].append((rid_,iv_))
for rid_,L_ in by_route.items():
    if rid_ in _HID_R:continue
    for s_ in L_:
        iv_=[]
        for rid2_,iv2_ in _endt.get(s_['node_id'],()):
            if rid2_==rid_ or not _conn_ev(rid2_,rid_,s_['node_id']):continue
            iv_+=[x for g_,h_ in iv2_ for x in _clip_iv(_edge_iv(rid_,s_['node_id']),g_,h_)]
        iv_=[x for f0,t0 in [_rspan[rid_]] for x in _clip_iv(iv_,f0,t0)]
        # 이어진 다른 계통이 여기서 끝나는 날은 이 행 자리에도 실제 갈림 지점이 있다(숨기지 않는다, 新今宮 1961–1964 環状線 끝)
        if iv_:_pcov+=_ecover(s_,iv_);_ENDIV[id(s_)]+=iv_
print('끝 노드 행을 끝 칸 영업 기간으로',_ecov,'끝 노드를 지나는 다른 계통 행',_pcov)
def _ext_segs(o,sg_):
    """(확장 행이 없어진 뒤) 정차역 이웃이 없는 토막의 다음 역은 walk가 계통 끝 노드로 돌려준다"""
    return [sg_]
def _rev_ang(l_,r,s,mp):
    """끝 역 이어짐 l_의 선형 각: 이 계통이 끝 역으로 들어오는 칸과 상대 계통 다음 역 쪽 칸의 시작 방향 사이(곧게 이어지면 180°, 되돌아가면 0°) (11회차 S3)"""
    o_rid,o_seq=l_['_o'];rd_=_rep_day((l_['valid_from'],l_['valid_to']))
    L_=by_route[o_rid];i_=_SIDX.get((o_rid,o_seq))
    k_=next((k for k,x in enumerate(L_) if x['node_id']==l_['next_stop_node']),None)
    if i_ is None or k_ is None or k_==i_:return None
    st1_=_inside(r['id'],s['seq'],mp,rd_,True);st2_=-1 if k_<i_ else 1
    w_=rdir(r['id'],s['seq'],st1_,rd_,True);u_=rdir(o_rid,o_seq,st2_,rd_,True)
    # 스위치백 표식의 각 (5회차 전수 훑기 2026-11-26, 전역 규칙):
    # (노드를 선형에 내린 자리부터 재는 규칙은 쓰지 않는다: 神明·上田은 그대로 남고 名古屋 築地口에 가짜 표식이 생겼다. 근거가 나올 때까지 선형 판정 그대로)
    # ② 두 칸이 노드에서 함께 가는 앞머리(갈림이 역보다 앞)는 건너뛰고 갈라지는 점부터 잰다(大学病院前, 表鉄砲町 1950 전)
    # (먼 현으로 거르는 규칙은 쓰지 않는다: 끝 역에서 함께 나가 멀리서 갈라지는 진짜 스위치백(青森 東北本線↔奥羽本線)까지 지운다. 곧은 직통인데 선형이 거친 곳은 근거와 함께 THROUGH reverse:false로 둔다)
    e1_=hop(r['id'],s['seq'],st1_,rd_,True)[1];e2_=hop(o_rid,o_seq,st2_,rd_,True)[1]
    x_=VR[r['id']][VIDX[(r['id'],s['seq'])]]['node_id']
    if e1_ and e2_ and e1_!=e2_:
        d_=_diverge_dirs(e1_,e2_,x_)
        if d_:return tdeg(d_[0],d_[1])
    return tdeg(w_,u_)
def _walk_pts(c_,step=5.0):
    """선형을 step m 간격 점으로(시작부터 누적 길이와 좌표)"""
    cl=math.cos(math.radians(c_[0][1]));out=[(0.0,c_[0])];acc=0.0;nxt=step
    for p,q in zip(c_,c_[1:]):
        l_=math.hypot((q[1]-p[1])*111320.0,(q[0]-p[0])*111320.0*cl)
        while l_>0 and acc+l_>=nxt:
            f_=(nxt-acc)/l_;out.append((nxt,(p[0]+(q[0]-p[0])*f_,p[1]+(q[1]-p[1])*f_)));nxt+=step
        acc+=l_
    return out,cl
def _diverge_dirs(e1,e2,x):
    """두 칸 방향(가까운 현). 3 m 안으로 함께 가는 앞머리(10 m 넘고 GEO_D 이하일 때)는 건너뛴다. 앞머리가 없거나 그보다 길면 None(gde 그대로)"""
    a_,b_=_orient(e1,x),_orient(e2,x)
    if not a_ or not b_:return None
    pa,cl=_walk_pts(a_);pb,_=_walk_pts(b_)
    sh=0.0
    for (la,qa),(lb,qb) in zip(pa,pb):
        if math.hypot((qa[1]-qb[1])*111320.0,(qa[0]-qb[0])*111320.0*cl)>3.0:break
        sh=la
    # 함께 가는 앞머리가 방향을 재는 거리(GEO_D)보다 길면 두 칸은 그 역에서 같은 선로로 나간다(갈림이 역에서 멀다): 건너뛰지 않고 gde로 잰다(되돌아감).
    # 건너뛰면 먼 갈림점의 Y자 각을 재어 곧게 이어진다고 본다. 선형을 촘촘히 남기자 与野 武蔵野線 두 지선이 4.4 km 함께 간 뒤 別所 부근에서 갈라져 149°가 나와
    # 스위치백 표식이 사라졌다(전에는 거친 선형이 1.6 km에서 3 m 넘게 벌어져 그 자리에서 0.6°로 쟀다)
    if sh<=10.0 or sh>GEO_D:return None
    def _dir(pts,reach,share):
        rest=pts[-1][0]-sh
        if rest<=5.0:return None
        lim=sh+min(reach,share*rest)
        p0=next(q for l,q in pts if l>=sh);p1=next((q for l,q in pts if l>=lim),pts[-1][1])
        return _unit(((p1[1]-p0[1])*111320.0,(p1[0]-p0[0])*111320.0*cl))
    u1,u2=_dir(pa,GEO_D,0.45),_dir(pb,GEO_D,0.45)
    return (u1,u2) if u1 and u2 else None
_MVNODES={x_ for mv_ in ovr('moved.json') for x_ in (mv_['old'],mv_['new'])}
links=[]
def add_link(s,oid,rr,kind,side,other,nxt,term,fl,src,pd,o=None):
    # 다음 역·끝 역이 이 역 자신(같은 역 묶음)뿐인 분기·이어짐은 갈 구간이 없다 (大江線→東臨港線 港東通 1944~1951 「다음=끝=港東通」)
    if kind in ('branch','continue') and nxt and nxt==term and (nxt==s['node_id'] or ((nodes.get(nxt) or {}).get('group') or nxt)==((nodes.get(s['node_id']) or {}).get('group') or s['node_id'])):
        WARN['link_no_segment'].append((s['route_id'],s['seq'],oid,nxt));return
    links.append(dict(route_id=s['route_id'],seq=s['seq'],other_line_id=oid,other_route_id=rr,kind=kind,side=side,at_edge=0,other_node=other,next_stop_node=nxt,terminal_node=term,flow=fl,flow_source=src,valid_from=pd[0],valid_to=pd[1],_o=(o['route_id'],o['seq']) if o else None,_s=s))
for s in stops:
    if not s['is_stop']:continue
    r=routes[s['route_id']];n=s['node_id'];seen=set();cur=is_cur(s)
    # 두 노선이 모두 이 역을 지나고 연결선도 있으면 환승 ①과 분기를 함께 둔다 (DESIGN §2.9 X자 교차)
    crossing=set()
    mp,mn=neighbors(r['id'],s['seq'],cur)
    isend=not _thru(mp,mn)
    near={n}
    for h in sorted(hubmem.get(n,())):near|={m for m in hubn[h] if linked(n,m)}
    # 역 이전 쌍의 다른 쪽 노드. 같은 노선은 아래에서 빠지고, 기간이 겹치는 다른 노선만 환승이 된다
    # 환승 아님 표(hub_not)로 푼 이전 쌍(旗ヶ岡–旗の台 1951-03~05, 交点에 연락역 없음)은 잇지 않는다
    near|={m for m in MOVEPART.get(n,()) if frozenset((n,m)) not in HUBNOT}
    near=sorted(near,key=lambda x:(x!=n,x))
    def group_near(m):return m if m!=n and nodes[m].get('group')!=nodes[n].get('group') else None
    J=list(jx.get((r['line'],n),[]))
    # 상대 노선 → 선로로 이은 기간들. 그 노선과의 환승은 이 기간을 뺀 토막만이다 (中目黒 東横線: 2013-03-16 뒤 환승, 福島 奥羽本線 1991 改軌 뒤 환승)
    # 선로로 이은 기간과 그 상대 계통·종류 (같은 노선 다른 계통으로의 분기가 지나가는 계통과의 환승을 끊지 않게, 越後湯沢 9회차 L).
    # 기간 목록과 상대 계통 목록을 따로 두면 기간만 지우고 상대 계통은 남았다. 한 목록에서 그 행을 지운다 (10회차 B2-15)
    linked_rt=collections.defaultdict(list)
    def _unlink(oid,pd,rid,kind):
        if (pd,rid,kind) in linked_rt[oid]:linked_rt[oid].remove((pd,rid,kind))
    own_pairs={frozenset((e['a'],e['b'])) for e in route_edges[r['id']]}
    own_ids={e['id'] for e in route_edges[r['id']]}
    # 제 계통 칸은 그날 이 노선 소속인 칸만이다. 다른 노선으로 넘어간 칸(和倉温泉–田鶴浜 1991 のと鉄道, 宮古–磯鶏 2019 リアス線)은 되돌아가는 방면이 아니다 (9회차 L, X K122)
    def _ownp(f_,day,own_pairs=own_pairs,ln_=r['line']):return f_ in own_pairs and f_ in open_on(ln_,day)
    ys_own={other(e,n) for e in route_edges[r['id']] if n in (e['a'],e['b'])}
    # 끝 역 이어짐의 다음 역이 그날 이 계통에서 바로 옆 정차역(들어온 쪽)이면 제 계통으로 되돌아가는 방면이라 이어짐이 아니다 (2회차 종합 K03).
    # 그날 서지 않는 옛 정차(徳島線 佃→阿波池田 1950~)와 순환을 닫는 방면(大阪環状線 新今宮→関西本線 天王寺)은 이어짐이다
    def _own(x_,pd_):
        if r.get('closed') or not x_:return False
        a_,b_=neighbors(r['id'],s['seq'],False,_rep_day(pd_))
        return x_ in (a_[0],b_[0])
    # 끝 역인지는 기간마다 다르다(北陸本線 敦賀: 2024-03-16부터 끝, 阿佐東線 海部: 2021-12-25 전까지 끝). 정차 기간을 끝·지나감이 바뀌는 날로 나눠
    # 토막마다 이어짐·분기를 판정한다. 환승 토막(linked_rt)은 모든 토막을 모은 뒤 아래에서 한 번에 낸다 (링크 조사 R5 2026-11-12)
    # 끝은 그날 그 방향으로 이 계통에 서는 역이 하나도 없을 때다. 옛 경로 계통으로 바로 옆 정차가 비는 날(室蘭本線 豊浦)은 끝이 아니다 (끝 역 판정 ②, neighbors 아래 목록)
    def _term_on(d,s=s,r=r):
        L_=VR.get(r['id']) or by_route[r['id']]
        return not(any(x['is_stop'] and x['seq']<s['seq'] and on_day(x,d) for x in L_) and any(x['is_stop'] and x['seq']>s['seq'] and on_day(x,d) for x in L_))
    isend0=isend
    pieces_=[((s['valid_from'],s['valid_to']),(mp,mn),isend)]
    sp_=split_by_day(r['id'],(s['valid_from'],s['valid_to']),_term_on)
    if len(sp_)>1:pieces_=[(pd_,neighbors(r['id'],s['seq'],False,_rep_day(pd_)),t_) for pd_,t_ in sp_]
    # 역 이전 쌍(moved.json)의 노드는 짝이 같은 계통의 바로 옆에 있어, 날짜를 보지 않는 이웃으로는 끝 역이던 때가 지나가는 역으로 보인다
    # (日豊本線 小倉（旧）: 새 자리 칸이 1958-03-01에 열림, 天北線 南稚内: 옛 자리 칸이 1952-11-06에 닫힘). 그 기간 내내 끝이었으면 끝 역이다 (8회차 2026-12-02)
    elif sp_ and sp_[0][1] and not isend and n in _MVNODES:pieces_=[((s['valid_from'],s['valid_to']),neighbors(r['id'],s['seq'],False,_rep_day((s['valid_from'],s['valid_to']))),True)]
    s_all=s
    for pd_s,(mp,mn),isend_p in pieces_:
      s=s_all if len(pieces_)==1 else dict(s_all,valid_from=pd_s[0],valid_to=pd_s[1])
      for j in J:
          oid=j['other'];rr=j.get('other_route')
          # 같은 노선 다른 계통(옛 경로)으로의 이음은 구조 판정 그대로다 (遠州鉄道 八幡: 옛 경로와 칸을 함께 씀)
          isend=isend0 if oid==r['line'] else isend_p
          if rr==r['id'] or (oid==r['line'] and not rr):continue
          if j.get('own_route') and j['own_route']!=r['id']:continue   # 근거 표 a_own·b_own
          near_j=[j['_other_at']] if j.get('_other_at') else near
          cand=[(o,m) for m in near_j for o in node_stops.get(m,()) if routes[o['route_id']]['line']==oid and o['route_id']!=r['id'] and (not rr or o['route_id']==rr)]
          # 지정 노드에 그 기간 정차가 없으면(이전한 역의 옛 자리, 鳥羽 1929–1970 志摩線은 鳥羽（旧）) 묶음 안 노드로 찾는다
          if j.get('_other_at') and not [c for c in cand if period(s,c[0]) and _clip(period(s,c[0]),j)]:
              cand=[(o,m) for m in near for o in node_stops.get(m,()) if routes[o['route_id']]['line']==oid and o['route_id']!=r['id'] and (not rr or o['route_id']==rr)]
          # 상대 계통은 근거 행 기간에 이 역에 함께 선 것만 본다. 같은 노선의 옛 선형 계통(京津線 옛 御陵, ~1997-10-12)이 근거 기간(1997-10-12~)에
          # 없는데 후보로 남아 방면을 가져가면 연결이 빠지고 환승이 된다 (2번안 2026-11-23, 감사 K122)
          cand=[c for c in cand if period(s,c[0]) and _clip(period(s,c[0]),j)]
          # 손 방향 행이 계통을 지정해 따로 떼어 간 상대 계통은 원래 행에서 뺀다(5회차 R3)
          if j.get('_not_routes'):cand=[c for c in cand if c[0]['route_id'] not in j['_not_routes']]
          # 운행 계통표 행은 두 방면 역(x_toward·y_toward)으로 어느 갈래끼리 이어지는지 말한다. 이 역에서 그 방면으로 가는 계통이 그 노선에 따로 있으면
          # 그 계통만이고, 표가 말하지 않은 갈래는 잇지 않는다(札幌 西4丁目 2系統: 西15丁目 쪽 一条線만, 一条橋 쪽 갈래는 아님). 두 방향이 같은 규칙을 쓴다
          if j.get('_tw_made'):
              if not _heads(r['id'],n,j['_own_toward']) and any(routes[o['route_id']]['line']==r['line'] and period(s,o) and _heads(o['route_id'],n,j['_own_toward']) for o in node_stops.get(n,())):continue
              hd_=[c for c in cand if _heads(c[0]['route_id'],c[1],j['_toward'])]
              cand=hd_ or cand
          # 근거 표(THROUGH·손 확인) 없이 묶음의 다른 노드(다른 역)로 선로를 잇지 않는다. 같은 사업자 이웃 역이라고 선로가 이어진 것은 아니다
          # (立久恵線 出雲市–一畑 電鉄出雲市, 3회차 chugoku_shikoku_2-017). 그 쌍은 아래에서 환승이 된다
          # 같은 group(같은 역 묶음)의 다른 노드(사업자마다 나뉜 노드)도 다른 노드다. 다른 노드끼리의 이어짐은 여객 직통 근거(THROUGH·노면전차 계통표)가 있을 때만이고,
          # 화물만 직통했거나 노선도의 선로 접속만 있으면 환승이다(사용자 확인 2026-11-16 鳥羽·美唄, 9회차 L / X K124)
          if not j.get('verified'):
              c0_=cand;cand=[c for c in cand if c[1]==n]
              # 다른 노드에만 상대 정차가 있어 환승으로 둔 근거 행(감사 K01이 판정된 것으로 센다)
              if c0_ and not cand:WARN['junction_other_node_transfer'].append((r['line'],oid,n))
          # 그 계통에만 「연결 없음」을 건 판정 행(JUNCTION_NOT route)
          if _jnot_route(r['id'],n,oid,rr):continue
          if not cand:continue
          # 두 노선이 같은 칸으로 같은 끝 역에 따로 들어오면 이어짐이 아니라 그 역의 환승이다 (高松（旧）: 予讃線·高徳線 각자 승강장)
          if isend:
              def _same_end(c,own=mp[0] or mn[0]):
                  p_,n_=neighbors(c[0]['route_id'],c[0]['seq'],is_cur(c[0]))
                  return not _thru(p_,n_) and (p_[0] or n_[0])==own
              # 묶음의 다른 노드(이전한 새 자리)에 선 상대 정차는 보지 않는다. 같은 노드에서 함께 끝나면 환승이다
              _here=[c for c in cand if c[1]==n]
              if _here and all(_same_end(c) for c in _here):j['_same_end']=True;continue
          # 기간 한정 직통이 그 기간에 이 계통의 끝 역에서 이어지면, 지금은 지나가는 역이어도 이어짐이다 (京津線 御陵 1997: 京津三条 쪽이 같은 날 폐지).
          # 화면에서 그 역이 마지막 줄이면 끝 이어짐, 뒤에 폐지·이관 구간이 보이면 그쪽으로 갈라지는 분기로 그린다 (사용자 결정 2026-11-09)
          era=None
          # 근거 표 여객 직통 기간(passenger_only)으로 자른 선로 연결 토막은 자르기 전 기간(track_valid)으로 끝 역 시기를 본다 (塩尻 中央本線→篠ノ井線, 11회차 S3)
          jv_=j.get('track_valid') or j.get('valid')
          # 끝 역 시기는 근거 행 시작 날로 잰다. 다만 이 계통의 끝 역 여부가 바뀌는 날에서 나뉜 정차 토막이 근거 행보다 늦게 시작하면 그 토막 첫날로 잰다.
          # 행 시작 날의 상태를 뒤 토막이 물려받으면 안 된다: 函館 ガス会社前(본선이 1954–1978 亀田町 쪽으로 지나간 동안도 이어짐이 됨),
          # 名古屋 鶴舞公園(公園線이 1970–1972 이 역에서 끝난 동안도 분기가 됨) (6회차 2026-11-27)
          # 토막 첫날로 잰 값은 그 토막의 끝 역 여부(isend)와 맞을 때만 쓴다. 토막 나누기(정차 기준)와 끝 역 시기(칸 기준)가 다르게 보는 곳은 행 시작 날 값을 그대로 둔다
          if j.get('continue') and not j.get('implied') and jv_:
              # 기록 기준일(FLOOR) 앞에서 시작한 행은 기준일의 선로로 잰다. 개업 때 몇 달만 끝이던 역(砂川 1891–92)이 뒤 100년의 이어짐을 한 행으로 만들었다
              era=era_end(r['id'],s['seq'],(FLOOR,jv_[1]) if '0000'<_lo(jv_[0])<FLOOR<_lo(jv_[1],True) else jv_)
              # 토막의 끝 역 여부는 이 행에 쓰는 isend다(같은 노선 다른 계통이면 isend0, 다른 노선이면 isend_p)
              if len(pieces_)>1 and _lo(s['valid_from'])>_lo(jv_[0]):
                  ep_=era_end(r['id'],s['seq'],(s['valid_from'],jv_[1]))
                  if (not isend and ep_=='through') or (isend and ep_ in ('up','down')):era=ep_
          # 끝난 기간 한정 행은 그 기간의 선로로 끝 역인지 본다. 오늘 끝 역이어도 그때 지나가는 역이었으면 분기다 (2회차 종합 K01)
          thru_then=era=='through' and isend and (jv_ or [None,'ongoing'])[1] not in (None,'ongoing')
          if isend or era=='through':era=None
          if (isend and not thru_then) or era:kind='continue'
          elif j.get('implied'):
              o_,_m=pick(cand,s);pr_,nx_=neighbors(o_['route_id'],o_['seq'],is_cur(o_))
              if _thru(pr_,nx_):continue                # 상대도 지나가는 역이면 환승으로 둔다
              kind='branch'
          # 끝 역이 아닌 역의 이어짐(continue) 행은 그 역에서 갈라지는 분기다 (綾瀬 常磐線→千代田線, 越後湯沢 上越新幹線→ガーラ湯沢, 2회차 종합 K01)
          else:kind='branch'
          n0_=len(links);j.setdefault('_tried',set()).add(kind)
          seen.add(oid)
          if rr:seen.add(rr)
          # 반대 화면 행의 방향(side): 상대 노선에서 위로 달리는 열차가 곧장 이 노선으로 들어오면, 이 노선에서 들어가는 열차는 상대 노선을 아래로 간다 (夜明)
          rside=next((x.get('side') for x in jx.get((oid,n),[]) if x['other']==r['line'] and x.get('side') and not x.get('implied')),None) if oid!=r['line'] else None
          for o,m,pd0 in cover(cand,s,per_route=(kind=='branch')):
              # 근거 표에 기간이 적힌 직통(THROUGH)은 그 기간만 잇는다
              pd0=_clip(pd0,j)
              if not pd0:continue
              # 궤간·방식이 그날 다르면 선로가 이어지지 않는다 (AGT·모노레일·리니어·강삭, 改軌. U06·K04)
              ys_o={other(e,m) for e in route_edges[o['route_id']] if m in (e['a'],e['b'])}
              # 칸별 궤간이 바뀌는 날(新庄 1999 奥羽本線 新庄–舟形 1435)에서도 나눠 방면마다 그날 궤간으로 본다
              for pd1 in [q_ for p_ in track_ok(r['line'],oid,n,pd0,ys_own,m,ys_o) for q_ in _gsplit(r['line'],oid,p_)]:
                  # 다음 역·끝 역은 그날 선로로 찾고, 기간 안에서 바뀌면 행을 나눈다 (K03)
                  # 시기별 끝 역의 직통(era)은 그 역이 끝이던 첫날부터 한 행이다. 나누면 뒤 토막은 그 역이 끝이 아닌 날에 시작한다 (盛岡 1997, 中洲川端 1982)
                  # 다만 그 기간 안에서 상대 계통의 끝 역이 바뀌면(鏡島線 1954-09-10 西鏡島 연장) 끝 역이 바뀌는 날에서만 나눈다. 안 나누면 끝 역이 그때 없던 역이 된다 (K03·K120, 5회차 2026-11-25)
                  segs_=[(p_,neighbors(o['route_id'],o['seq'],False,_rep_day(p_))) for p_,_k in split_by_day(o['route_id'],pd1,lambda d,o=o:tuple(x_[1] for x_ in neighbors(o['route_id'],o['seq'],False,d)))] if era else split_by_day(o['route_id'],pd1,lambda d,o=o:neighbors(o['route_id'],o['seq'],False,d))
                  # 정차역 이웃도, 대표 날의 확장 역도 없어 버려질 토막은 상대 계통 확장 행 기간으로 잘라 그 토막만 확장 역을 다음 역으로 본다.
                  # 이미 이어지는 토막은 건드리지 않는다 (1986 秋田港線: 秋田港이 서지 않고 秋田博前까지 확장된 38일, 11회차 S3)
                  segs_=[q_ for sg_ in segs_ for q_ in _ext_segs(o,sg_)]
                  for pd,(pr,nx) in segs_:
                      # 상대 계통이 숨은 노드와 확장 행뿐인 연결선이면(西武秩父 連絡線·北初富 1期·瓦町 長尾線 옛 경로 1945–1951) 확장 역을 다음 역으로 본다 (9회차 L, X K122)
                      if not(pr[0] or nx[0]):pr,nx=neighbors(o['route_id'],o['seq'],False,_rep_day(pd),ext=True)
                      if not(pr[0] or nx[0]):continue
                      thru=_thru(pr,nx)
                      if kind=='branch' and thru:crossing.add(oid)
                      else:linked_rt[oid].append((pd,o['route_id'],kind))
                      if thru:
                          if kind=='continue':
                              # 상대가 지나가는 역에서 끝나는 직통은 들어온 방향에서 곧게 이어지는 한쪽만이다 (中目黒의 日比谷線→東横線 横浜 방면, 점검 권장 4)
                              # 이 계통이 들어온 칸으로 되돌아가는 방면(尼崎港線 尼崎→塚口)과 제 계통 안의 역으로 가는 방면은 이어짐이 아니다
                              def _back(x_):return _ownp(frozenset((m,first_hop(o['route_id'],o['seq'],-1 if x_ is pr else 1,_rep_day(pd)))),_rep_day(pd)) or _own(x_[0],pd)
                              # 방향은 선형 시작 방향으로 잰다(川西能勢口 妙見線→宝塚本線 梅田 방면). 그날 궤간이 맞지 않는 방면(大曲 奥羽本線 横手 쪽)은 뺀다
                              rd_=_rep_day(pd);own_st=(-1 if era=='down' else 1) if era else _inside(r['id'],s['seq'],mp,rd_);w_=rdir(r['id'],s['seq'],own_st,rd_)
                              def _gok(x_):
                                  h_=hop(o['route_id'],o['seq'],-1 if x_ is pr else 1,rd_)[0]
                                  return not h_ or _gfit(r['line'],n,ys_own,oid,m,{h_},rd_)
                              def _vd(x_):return rdir(o['route_id'],o['seq'],-1 if x_ is pr else 1,rd_)
                              if j.get('_toward'):
                                  # 운행 계통표·근거 표가 적은 방면(그 역 쪽)만 (都電·仙台市電 계통, 川西能勢口 日生エクスプレス 梅田 방면)
                                  xs_=_tw_pick(o,pr,nx,j)
                              elif rside:
                                  xs_=[nx if rside=='up' else pr]
                                  # 반대 화면 행의 방향이 선형과 어긋나 되돌아가는 쪽을 가리키면(손 행 오독) 곧게 나가는 쪽을 쓰고 경고로 남긴다
                                  alt_=pr if xs_[0] is nx else nx
                                  a1_,a2_=tdeg(w_,_vd(xs_[0])),tdeg(w_,_vd(alt_))
                                  # 두 각이 기준각 둘레에서 비슷하면(瓦町 長尾線 옛 경로 1945–1951: 75°·85°, 직각에 가까운 T자) 선형으로 손 행을 뒤집지 않는다. 30° 넘게 갈릴 때만 (9회차 L K68)
                                  if not j.get('verified') and a1_ is not None and a2_ is not None and a1_<sharp_c(r['line'],oid)<=a2_ and a2_-a1_>=30 and alt_[0] and not _back(alt_):
                                      WARN['rside_geo_conflict'].append((r['id'],n,oid,rside,round(a1_),round(a2_)));xs_=[alt_]
                                  # 손 행 방향 쪽이 그날 궤간이 맞지 않거나 되돌아가는 쪽이면 다른 쪽으로 잇는다(大曲 田沢湖線 1997~·新庄 陸羽西線 1999~: 奥羽本線 남쪽은 표준궤, 북쪽 1067·1435 그대로) (9회차 L, X K122)
                                  elif (_back(xs_[0]) or not _gok(xs_[0])) and alt_[0] and not _back(alt_) and _gok(alt_):
                                      WARN['rside_fallback'].append((r['id'],n,oid,rside,pd));xs_=[alt_]
                                  elif not j.get('verified') and a1_ is not None and a2_ is not None and a1_<sharp_c(r['line'],oid)<=a2_:WARN['rside_geo_close'].append((r['id'],n,oid,rside,round(a1_),round(a2_)))
                              else:
                                  ok_=[x_ for x_ in (pr,nx) if not _back(x_) and _gok(x_)]
                                  dp_,dn_=ucos(_vd(pr),w_),ucos(_vd(nx),w_)
                                  # 근거 표 직통인데 선형으로 방면이 갈리지 않음(두 방면이 모두 곧거나 모두 되돌아감): 방면 칸(a_toward·b_toward)이 있어야 한다 (감사 K67)
                                  if j.get('verified') and not j.get('_ts') and len(ok_)==2:
                                      ap_,an_=tdeg(w_,_vd(pr)),tdeg(w_,_vd(nx));th_=sharp_c(r['line'],oid)
                                      if ap_ is None or an_ is None or (ap_>=th_)==(an_>=th_):WARN['through_dir_geo_ambiguous'].append((r['line'],oid,n,m,pd[0],pd[1],None if ap_ is None else round(ap_),None if an_ is None else round(an_)))
                                  xs_=ok_ if len(ok_)<2 else [pr if dp_<dn_ else nx] if dp_ is not None and dn_ is not None else [pr,nx]
                              n1_=len(links)
                              # 고른 방면이 모두 되돌아가는 각이고 곧게 나가는 방면이 그날 상대 노선의 다른 계통에 있으면 그쪽으로 잇는다 (방면별 계통 후보)
                              if not j.get('_toward') and not rside and not era and xs_ and all(_back(x_) or not _gok(x_) or (lambda a_:a_ is not None and a_<sharp_c(r['line'],oid))(tdeg(w_,_vd(x_))) for x_ in xs_) \
                                 and _alt_cont(s,r,mp,oid,m,o,pd,ys_own,None,_own,rr,group_near):continue
                              for x_ in xs_:
                                  if _back(x_) or not _gok(x_):continue
                                  add_link(s,oid,rr,kind,era,group_near(m),x_[0],x_[1],None,None,pd,o)
                              # 이을 방면이 없으면 그 기간은 환승이다
                              if len(links)==n1_:_unlink(oid,pd,o['route_id'],kind)
                              continue
                          sd_=j.get('side')
                          if j.get('_toward'):
                              # 방면마다 방향: 그 방면 칸이 이 계통 아래쪽 칸과 나란하면 위쪽에서 오는 열차가 곧장 들어감(down) (淡路 X자 교차 두 연결선)
                              rd_=_rep_day(pd);vu_,vd_=rdir(r['id'],s['seq'],-1,rd_),rdir(r['id'],s['seq'],1,rd_)
                              # 이 노선 쪽 방면 역이 있으면 방향은 계통 순서로 정한다(그 역이 위쪽이면 그쪽에서 내려와 곧장 들어가므로 down). 선형보다 앞선다
                              own_sd_=None
                              if j.get('_own_toward'):
                                  L0_=by_route[r['id']];i0_=_SIDX.get((r['id'],s['seq']))
                                  ks_=[k for k,x in enumerate(L0_) if x['node_id'] in j['_own_toward']]
                                  if i0_ is not None and ks_ and all(k!=i0_ for k in ks_):
                                      ups_={k<i0_ for k in ks_}
                                      if len(ups_)==1:own_sd_='down' if ups_.pop() else 'up'
                                      else:WARN['own_toward_both'].append((r['id'],n,oid))
                                  else:WARN['toward_miss'].append((r['id'],sorted(j['_own_toward'])))
                              for x_ in _tw_pick(o,pr,nx,j):
                                  va_=rdir(o['route_id'],o['seq'],-1 if x_ is pr else 1,rd_);cu_,cd_=ucos(va_,vu_),ucos(va_,vd_)
                                  # 이 노선 쪽 방면 역이 두 쪽에 다 있으면(와이) 그 상대 방면으로 가는 계통이 오는 쪽마다 한 행이다(沢上町 八熊東線→熱田線 金山橋: 31系統은 高辻 쪽, 52系統은 八熊通 쪽)
                                  if kind=='branch' and not own_sd_ and j.get('_tw_own'):
                                      two_={'down' if k<i0_ else 'up' for t_,w_ in j['_tw_own'] if x_ in _tw_pick(o,pr,nx,{'_toward':{t_}}) for k in [next((k for k,y_ in enumerate(L0_) if y_['node_id']==w_),None)] if k is not None and k!=i0_}
                                      if len(two_)==2:
                                          for sdo_ in sorted(two_):add_link(s,oid,rr,kind,sdo_,group_near(m),x_[0],x_[1],None,None,pd,o)
                                          WARN['own_toward_two_rows'].append((r['id'],n,oid,x_[0],pd[0]))
                                          continue
                                  sdx_=own_sd_ or (('up' if cu_>cd_ else 'down') if cu_ is not None and cd_ is not None and abs(cu_-cd_)>=.5 else sd_)
                                  _nl_=len(links)
                                  add_link(s,oid,rr,kind,sdx_,group_near(m),x_[0],x_[1],None,None,pd,o)
                                  # 방향이 끝내 비면 근거 표 THROUGH의 방면(_thtw)을 아래에서 쓴다(西宮北口 神戸本線→今津線, 6회차 리뷰)
                                  if kind=='branch' and not sdx_ and j.get('_thtw'):_tag_thtw(links[_nl_:],r,s,j)
                              continue
                          if not sd_ and (j.get('continue') or j.get('_geo')):
                              # 방향을 적지 않은 이어짐 행(綾瀬 常磐線→千代田線)은 이 노선 한쪽에서 들어와 상대 노선으로 가장 곧게 나가는 방면이다.
                              # 아래쪽(mn)에서 와서 위로 달리는 열차가 곧장 들어가면 up이다
                              rd_=_rep_day(pd)
                              def _cos(xs,os_):
                                  c_=ucos(rdir(o['route_id'],o['seq'],xs,rd_),rdir(r['id'],s['seq'],os_,rd_))
                                  return -c_ if c_ is not None else None
                              sc_=[(c_,x_,sd2) for x_,xs in ((pr,-1),(nx,1)) if x_[0] for own_,os_,sd2 in ((mn,1,'up'),(mp,-1,'down')) if own_[0] for c_ in [_cos(xs,os_)] if c_ is not None]
                              if sc_:
                                  _,(nxt,term),sd_=max(sc_,key=lambda z:z[0])
                                  # 두 노선이 모두 지나가는 X자 교차의 근거 표 직통은 네 방면 가운데 어느 것인지 선형으로 정할 수 없다(名鉄 知立 三河線→名古屋本線 名古屋 방면): 방면 칸이 있어야 한다 (감사 K67)
                                  if j.get('verified') and not j.get('_ts') and kind=='branch':WARN['through_dir_geo_ambiguous'].append((r['line'],oid,n,m,pd[0],pd[1],'X',None))
                                  add_link(s,oid,rr,kind,sd_,group_near(m),nxt,term,None,None,pd,o);continue
                          rd_=_rep_day(pd);w=rdir(r['id'],s['seq'],-1 if sd_=='up' else 1,rd_)
                          def dot(xs):
                              c_=ucos(rdir(o['route_id'],o['seq'],xs,rd_),w)
                              return c_ if c_ is not None else 0
                          nxt,term=(pr if dot(-1)>dot(1) else nx)
                          # 근거 표 직통의 분기 방면을 방향 칸 없이 선형으로 골랐는데 두 방면이 거의 같은 각이면 방면 칸이 있어야 한다 (감사 K67)
                          # 두 노선이 모두 지나가는 X자 교차의 직통은 네 방면 가운데 어느 것인지 선형으로 정할 수 없다(名鉄 知立 三河線→名古屋本線 名古屋 방면)
                          if j.get('verified') and not j.get('_ts') and not sd_:WARN['through_dir_geo_ambiguous'].append((r['line'],oid,n,m,pd[0],pd[1],round(dot(-1),2),round(dot(1),2)))
                      else:
                          nxt,term=pr if pr[0] else nx
                          if kind=='continue' and _own(nxt,pd):_unlink(oid,pd,o['route_id'],kind);continue
                          if kind=='continue':
                              # 그날 궤간이 맞지 않으면 잇지 않는다(新庄 陸羽西線→奥羽本線 1999~)
                              rd_=_rep_day(pd);xs=-1 if pr[0] else 1
                              h_=hop(o['route_id'],o['seq'],xs,rd_)[0]
                              if h_ and not _gfit(r['line'],n,ys_own,oid,m,{h_},rd_):WARN['cont_gauge'].append((r['id'],n,oid,h_,pd));j['_sharp']=True;_unlink(oid,pd,o['route_id'],kind);continue
                              # 스위치백형(역에서 방향만 바뀜)도 선로가 그 역에서 이어지면 끝에서 이어짐이다(사용자 결정 2026-11-12). 되돌아가는 각은 감사 확인 목록(K68)이 본다
                              # 다만 곧게 나가는 방면이 그날 상대 노선의 다른 계통(옛 경로 계통)에 있으면 그쪽으로 잇는다 (방면별 계통 후보)
                              if not j.get('_toward') and _alt_cont(s,r,mp,oid,m,o,pd,ys_own,xs,_own,rr,group_near):continue
                      # 상대 계통의 그날 남은 칸이 모두 이 계통 칸이면 갈라지는 선로가 없다(外房線 蘇我: 1963 千葉(旧) 폐지 뒤 옛 경로 계통은 蘇我–本千葉만 남음)
                      if kind=='branch' and oid==r['line'] and _all_own(o['route_id'],own_ids,_rep_day(pd),own_pairs):
                          WARN['branch_all_own'].append((r['id'],n,o['route_id'],pd))
                          _unlink(oid,pd,o['route_id'],kind)
                          continue
                      # 이 노선 쪽 방면 역(운행 계통표 x_toward·y_toward, junction_side own_toward)이 있으면 지나가는 이 노선의 분기 방향은 계통 순서로 정한다.
                      # 그 역이 위쪽이면 그쪽에서 내려와 곧장 들어가므로 down. 방면 역이 두 쪽에 다 있으면(와이: 三宅坂 9·10系統, 古川橋 4·5·7系統) 쪽마다 한 행이다.
                      # 선형 방향(side_geo)보다 앞선다(丸ノ内一丁目 28系統 永代橋 쪽 → up) (4회차 kanto_1-010·kanto_1-012, 11회차 S2)
                      if kind=='branch' and j.get('_own_toward'):
                          L0_=by_route[r['id']];i0_=_SIDX.get((r['id'],s['seq']))
                          ks_=[k for k,x in enumerate(L0_) if x['node_id'] in j['_own_toward']]
                          sds_=sorted({'down' if k<i0_ else 'up' for k in ks_ if k!=i0_}) if i0_ is not None else []
                          if sds_:
                              for sdo_ in sds_:
                                  add_link(s,oid,rr,kind,sdo_,group_near(m),nxt,term,None,None,pd,o)
                                  if sdo_!=j.get('side'):WARN['branch_side_own_toward'].append((r['id'],n,oid,j.get('side'),sdo_,pd[0]))
                              continue
                      _nl_=len(links)
                      add_link(s,oid,rr,kind,j.get('side') or era,group_near(m),nxt,term,None,None,pd,o)
                      # 근거 표 THROUGH의 방면(_thtw). 방향이 끝까지(역 좌표 보충 뒤에도) 비는 행에만 아래에서 쓴다
                      if kind=='branch' and j.get('_thtw') and not (j.get('side') or era):_tag_thtw(links[_nl_:],r,s,j)
          # 이 행으로 낸 계통 이음의 종류 (연결 표를 판정대로 낼 때 쓴다)
          if len(links)>n0_:j.setdefault('_kinds',set()).add(kind)
          # 스위치백 직통(근거 표 reverse 행): 끝 역 이어짐 가운데 이 계통 마지막 칸과 상대 방면 칸이 되돌아가는 각(기준각 미만)인 방면에 표식을 건다.
          # 그 행의 이어짐이 하나도 날카롭지 않으면(옛 역 자리 배선을 노드가 담지 못함) 아래에서 모두 켜고 경고로 남긴다 (11회차 S3)
          if j.get('_noreverse'):
              for l_ in links[n0_:]:l_['_norev']=True
          if j.get('_reverse'):
              for l_ in links[n0_:]:
                  if l_['kind']!='continue' or not l_.get('_o'):continue
                  l_['_rj']=(id(j),r['id']);a_=_rev_ang(l_,r,s,mp)
                  if a_ is not None and a_<sharp_c(r['line'],oid):l_['reverse']=1
      # 지선 끝에서 같은 노선의 다른 계통으로 이어진다. 그날 열린 방면만이고(옛 경로가 대체한 새 선로 쪽은 그때 없음), 이 계통이 들어온 칸을 함께 쓰는 방면(瀬戸線 두 계통, 西武園線)은 뺀다 (K03)
      if isend0:
          for o in node_stops.get(n,()):
              if routes[o['route_id']]['line']==r['line'] and o['route_id']!=r['id'] and o['route_id'] not in seen:
                  pd0=period(s,o)
                  if not pd0:continue
                  seen.add(o['route_id'])
                  for pd,(pr,nx) in split_by_day(o['route_id'],pd0,lambda d,o=o:neighbors(o['route_id'],o['seq'],False,d)):
                      rd_=_rep_day(pd)
                      if _jnot_route(r['id'],n,r['line'],o['route_id']):continue
                      ys_o={other(e,n) for e in route_edges[o['route_id']] if n in (e['a'],e['b'])}
                      xs_=[x for x in ([pr,nx] if _thru(pr,nx) else [pr if pr[0] else nx]) if x[0]
                           and not(_ownp(frozenset((n,first_hop(o['route_id'],o['seq'],-1 if x is pr else 1,rd_))),rd_) or _own(x[0],pd))]
                      # 궤간이 다른 갈래(上越線 越後湯沢: ガーラ湯沢 1435 계통과 본선 1067)는 잇지 않는다
                      _g=[x for x in xs_ if _gfit(r['line'],n,ys_own,r['line'],n,{hop(o['route_id'],o['seq'],-1 if x is pr else 1,rd_)[0]}-{None} or ys_o,rd_)]
                      if len(_g)<len(xs_):WARN['cont_gauge'].append((r['id'],n,o['route_id'],None,pd))
                      w0_=rdir(r['id'],s['seq'],_inside(r['id'],s['seq'],mp,rd_),rd_)
                      # 같은 쪽으로 나란히 나가는 계통(駒込 山手貨물線→山手線 田端, 西武園線 두 계통)은 이어짐이 아니다
                      xs_=[]
                      for x in _g:
                          a_=tdeg(w0_,rdir(o['route_id'],o['seq'],-1 if x is pr else 1,rd_))
                          if a_ is not None and a_<sharp_c(r['line'],r['line']):WARN['cont_sharp'].append((r['id'],n,o['route_id'],x[0],round(a_)));continue
                          xs_.append(x)
                      # 상대 계통이 이 역을 지나가면 들어온 방향에서 가장 곧게 나가는 한쪽만 잇는다. 되돌아가는 쪽(鶴見·大垣·赤羽·日暮里 갈래)은 다른 노선 이음처럼 뺀다 (스위치백 조사 R6-E 2026-11-12)
                      if len(xs_)==2:
                          d0_,d1_=ucos(rdir(o['route_id'],o['seq'],-1,rd_),w0_),ucos(rdir(o['route_id'],o['seq'],1,rd_),w0_)
                          if d0_ is not None and d1_ is not None:xs_=[xs_[0] if d0_<d1_ else xs_[1]]
                      for x in xs_:
                          add_link(s,r['line'],o['route_id'],'continue',None,None,x[0],x[1],None,None,pd,o)
    s=s_all
    by={}
    for m in near:
        for o in node_stops.get(m,()):
            ol=routes[o['route_id']]['line']
            if ol==r['line'] or not period(s,o):continue
            by.setdefault(ol,[]).append((o,m))
    for ol,cand in sorted(by.items()):
        for o,m,pd in cover(cand,s):
            # 선로로 이은 기간을 뺀 앞뒤 토막만 환승이다
            pieces=[pd]
            for g_,h_ in sorted((p_ for p_,_,_ in linked_rt.get(ol,())),key=lambda x:_lo(x[0])):
                # X자 교차의 일반화: 이 계통이 지나가는 역에서 상대 노선의 다른 계통(지선)으로만 분기하고, 환승 후보 계통은 그날 이 역을 지나가면
                # 그 계통과의 환승은 남긴다 (越後湯沢: 上越新幹線 → ガーラ湯沢 갈래 분기 1990~, 上越線 본선 환승 그대로, 3회차 kanto_1-010)
                rts_={(rt_,k_) for p_,rt_,k_ in linked_rt.get(ol,()) if p_==(g_,h_)}
                if rts_ and all(k_=='branch' and rt_!=o['route_id'] for rt_,k_ in rts_):
                    rd_=_rep_day((max((g_,pd[0]),key=lambda x:_lo(x)),min((h_,pd[1]),key=lambda x:_lo(x,True))))
                    a_,b_=neighbors(r['id'],s['seq'],False,rd_);c_,d_=neighbors(o['route_id'],o['seq'],False,rd_)
                    if _thru(a_,b_) and _thru(c_,d_):WARN['transfer_kept_crossing_branch'].append((r['id'],n,o['route_id'],g_,h_));continue
                # 끝 이어짐(continue) 행도 이 계통과 환승 후보 계통이 그날 모두 이 역을 지나가면 X자 교차다(분기 행의 crossing과 같은 규칙).
                # 시기별 끝 역 직통은 그 역이 끝이던 첫날부터 한 행이라(萩山 拝島線→多摩湖線 1958~, 拝島線은 1962 小川 연장 뒤 지나감) 지나가게 된 날부터는 환승을 남긴다.
                # 상대 화면(多摩湖線 → 拝島線 분기 + 1962~ 환승)과 대칭 (11회차 F1)
                cut_=[(g_,h_)]
                if rts_ and all(k_=='continue' for rt_,k_ in rts_):
                    def _both(d,o=o):
                        a_,b_=neighbors(r['id'],s['seq'],False,d);c_,d2_=neighbors(o['route_id'],o['seq'],False,d)
                        return _thru(a_,b_) and _thru(c_,d2_)
                    # 이 계통이 바뀌는 날로 먼저 나누고(대표 날마다 다른 값이라 합치지 않음), 토막마다 후보 계통이 바뀌는 날로 다시 나눠 둘 다 지나가는 날을 뺀다
                    cut_=[q2_ for q1_,_d in split_by_day(r['id'],(g_,h_),lambda d:d) for q2_,v_ in split_by_day(o['route_id'],q1_,_both) if not v_]
                    _cm=[]
                    for q_ in cut_:
                        if _cm and _cm[-1][1]==q_[0]:_cm[-1]=(_cm[-1][0],q_[1])
                        else:_cm.append(q_)
                    cut_=_cm
                    if cut_!=[(g_,h_)]:WARN['transfer_kept_crossing_continue'].append((r['id'],n,o['route_id'],g_,h_,cut_))
                for g2_,h2_ in cut_:
                    nxt_=[]
                    for f_,u_ in pieces:
                        if _lo(h2_,True)<=_lo(f_) or _lo(g2_)>=_lo(u_,True):nxt_.append((f_,u_));continue
                        if _lo(f_)<_lo(g2_):nxt_.append((f_,g2_))
                        if h2_ not in (None,'ongoing') and _lo(h2_)<_lo(u_,True):nxt_.append((h2_,u_))
                    pieces=nxt_
            for pc_ in pieces:
                if _lo(pc_[0])<_lo(pc_[1],True):
                    # 환승도 분기·이어짐처럼 상대 계통의 그날 정차로 나눠 그날의 다음 역·끝 역을 둔다 (3회차 hokkaido_1-006)
                    for pc2_,(fl,src,nxt,term) in split_by_day(o['route_id'],pc_,lambda d,o=o:flow_of(s,o,d)):
                        add_link(s,ol,o['route_id'],'transfer',None,group_near(m),nxt,term,fl,src,pc2_,o)

# ── 연결 행 다듬기 (3회차 전수 점검 W1a, 판 2026-11-15.1)
# ① 연결 기간은 양쪽 계통이 그 역에서 실제로 영업한 날만이다: 정차 기간에서 정차 공백을 빼고, 그 역에 닿는 계통 칸이 모두 휴지인 날도 뺀다
#   (魚沼線 来迎寺 1944–1954 전선 휴지, 京王 北野 御陵線 1945–1967 휴지, 鹿島臨港線 여객 없던 기간). 그 역에 닿는 칸의 영업 기록이 없으면 자르지 않는다
_LOPEN=collections.defaultdict(list)
for _r in life:
    if _r['status']=='open':_LOPEN[_r['edge_id']].append((_r['valid_from'],_r['valid_to']))
_alc={}
def _alive(rid,seq,sel=False):
    """행이 그 노드에서 영업한 기간. sel이면(분기·이어짐) 고를 수 있는 서지 않은 때(끝 노드)도 넣는다"""
    k_=(rid,seq,sel)
    if k_ in _alc:return _alc[k_]
    k0_=(rid,seq)
    s_=by_route[rid][_SIDX[k0_]];n_=s_['node_id']
    base=[(s_['valid_from'],s_['valid_to'])]
    for g_,h_ in sorted(_GAPS.get(id(s_),())):
        nb=[]
        for f_,t_ in base:
            if _lo(t_,True)<=g_ or _lo(f_)>=h_:nb.append((f_,t_));continue
            if _lo(f_)<g_:nb.append((f_,g_))
            if h_<_lo(t_,True):nb.append((h_,t_))
        base=nb
    # 분기·이어짐은 끝 노드로 늘린 기간(행 기간 앞·뒤)에도 산다
    if sel and s_.get('sel_iv'):base=_ivu(base+[x_ for x_ in s_['sel_iv'] if _lo(x_[0])<_lo(x_[1],True)])
    es_=[e_ for f_,e_ in _RPE.get(rid,{}).items() if n_ in f_]
    # 칸 영업 기간은 그 계통 노선 소속 기간과 겹친 것만 센다(이관된 칸은 남의 노선 영업: 山田線 宮古–磯鶏는 2019부터 リアス線)
    ln_=routes[rid]['line']
    def _mem(e_):return _ivu([(a_['valid_from'],a_['valid_to']) for a_ in _RA[(ln_,e_)]])
    if es_ and all(_LOPEN.get(e_) for e_ in es_):base=_ivx(base,_ivu([iv for e_ in es_ for iv in (_ivx(_LOPEN[e_],_mem(e_)) if any(_RA[(ln_,x_)] for x_ in es_) else _LOPEN[e_])]))
    _alc[k_]=base
    return base
_nl0=len(links);_cut=0;_out=[]
for l_ in links:
    if not l_.get('_o'):_out.append(l_);continue
    sel_=l_['kind'] in ('branch','continue')
    A_=_ivx([(l_['valid_from'],l_['valid_to'])],_alive(l_['route_id'],l_['seq'],sel_))
    A_=_ivx(A_,_alive(*l_['_o'],sel_))
    if A_!=[(l_['valid_from'],l_['valid_to'])]:_cut+=1
    for f_,t_ in A_:_out.append(dict(l_,valid_from=f_,valid_to=t_))
links=_out
# ── 끝 이어짐 (5번 결정 2026-11-19, 입력 단계 재구성 2026-11-20) ──
# 계통 A의 끝 행 h(노드 X)와, X(또는 근거 행이 적은 상대 노드)에 행이 있는 다른 노선 계통 B의 행 o를 잇는다.
# 두 행이 함께 서는 날은 위 생성기가 이미 이었으므로, 둘 가운데 하나라도 서지 않는 날(숨은 분기점·신호장, 끝 역이 정차 전·뒤, 지나가는 계통이 서지 않는 노드)만 여기서 잇는다.
# 선로 연결은 X가 어느 계통에서도 승객이 서지 않는 노드(분기점·신호장)면 그 자리에서 갈라진 것이고, 아니면 연결 근거 행(jx)이 있어야 한다.
# A→B 이어짐: B가 그 노드에서 끝나면 안쪽, 지나가면 근거 행 방면(_toward) 또는 A가 들어온 방향에서 곧게 나가는 쪽(기준각 이상, 가장 곧은 것).
# B→A: B가 지나가면 분기, 끝나면 이어짐. 다음 역·끝 역은 A 끝에서 안쪽으로 처음·마지막 정차역(정차역이 없으면 반대쪽 끝 노드).
# 기간은 두 행이 고를 수 있고 그 노드에 닿는 두 계통 칸이 영업한 날(_alive, 서지 않는 끝 행 기간 포함)이고 기록 하한(1950) 뒤만이다
def group_near_e(a,b):return b if b!=a and nodes[b].get('group')!=nodes[a].get('group') else None
_rows_at=collections.defaultdict(list)
for rid_,L_ in by_route.items():
    for y_ in L_:_rows_at[y_['node_id']].append(y_)
_pub_e={s_['node_id'] for s_ in stops if s_['is_stop']}
_gp_e=collections.defaultdict(list)
for g_ in stop_gaps:_gp_e[id(g_[0])].append((g_[1],g_[2]))
def _sure(iv):
    """기간 가운데 시작이 끝보다 확실히 앞서는 것만(period와 같은 판정: 시작의 늦은 끝 < 끝의 이른 끝)"""
    return [(f_,t_) for f_,t_ in iv if (lohi(f_)[1] or '0000')<((lohi(t_)[0] or '9999-12-31') if t_ not in (None,'ongoing') else '9999-12-30')]
def _stop_iv(y):
    """행 y가 서는 기간들(서지 않은 때를 뺀 토막). 정차 행이 아니면 없음"""
    if not y['is_stop']:return []
    iv=[(y['valid_from'],y['valid_to'] or 'ongoing')]
    for c_ in _gp_e.get(id(y),()):iv=_iv_sub(iv,c_)
    return iv
_xt=0
_grpm=collections.defaultdict(set)
for x_,v_ in nodes.items():
    if v_.get('group'):_grpm[v_['group']].add(x_)
_nat={(y_['route_id'],y_['seq']):y_['node_id'] for y_ in stops}
# 끝 이어짐 방면 자료(extend.json): 계통 끝에서 이어지는 노선과 방면을 그 방면 첫 역(Y)으로 손으로 정한 자료(山手貨物線 끝 田端信号場 → 上中里 쪽·三河島 쪽).
# 확장 행으로 쓰지 않고 끝 이어짐의 입력으로 쓴다. 손으로 정한 방면이라 아래 일반 규칙(기하로 고른 방면)보다 먼저 낸다. Y에 서는 노선(같은 노선 다른 계통 포함)의 계통 가운데 끝 노드 X(없으면 같은 묶음 다른 노드)를 지나는 계통 Q로,
# X에서 Y 쪽(Q에 Y가 있으면 그 순서, 없으면 좌표상 Y 쪽)으로 잇는다. 기간은 두 행을 고를 수 있고 두 칸이 영업하며 Y가 서는 날, 이미 그 노선으로 이은 날은 뺀다
_EXT=ovr('extend.json')
_ystop=collections.defaultdict(list)
for s_ in stops:
    if s_['is_stop']:_ystop[s_['node_id']].append(s_)
def _vec(a,b):
    p,q=ppos.get(a),ppos.get(b)
    return ((q['lat']-p['lat']),(q['lon']-p['lon'])*math.cos(math.radians(p['lat']))) if p and q else None
_xt3=0;_xmiss=[]
for rid,v in sorted(_EXT.items()):
    if rid not in routes or rid in _HID_R:continue
    L=by_route[rid];A_=routes[rid]['line']
    for g_ in (v if isinstance(v,list) else [v]):
        for h,inw,eiv_ in _END.get(rid,()):
            side_='start' if inw==1 else 'end'
            if not g_.get(side_):continue
            X=h['node_id'];gm_={X}|set(_grpm.get(nodes[X].get('group')) or ())
            for Y in g_[side_]:
                Y=SPLIT.get((A_,Y),Y)
                ly_={routes[y_['route_id']]['line'] for y_ in _ystop.get(Y,())}
                cand=[]
                for q in sorted({r_ for l_ in ly_ for r_ in _RBL.get(l_,())}):
                    if q==rid or q in _HID_R:continue
                    for o in by_route.get(q,()):
                        if o['node_id'] in gm_:cand.append((Y not in {y_['node_id'] for y_ in by_route[q]},o['node_id']!=X,q,o))
                if not cand:_xmiss.append((rid,X,Y));continue
                # 후보 계통을 차례로 본다: Y가 그 계통에 있음 → 같은 노드 → 같은 노선 → 이름. 앞 후보가 맡은 날은 빼고 남는 날을 다음 후보가 맡는다
                # (京成 東成田 계통 1978–1991: 京成成田을 지나는 계통은 京成本線·東成田線인데 東成田線은 1991~)
                cand.sort(key=lambda c:(c[0],c[1],routes[c[2]]['line']!=A_,c[2]))
                _done_y=[]
                for _,_,rid2,o in cand:
                  m=o['node_id']  ;B_=routes[rid2]['line'];L2=by_route[rid2];oend=_oend(rid2,o)
                  ys_=[(y_['valid_from'],y_['valid_to'] or 'ongoing') for y_ in _ystop.get(Y,()) if routes[y_['route_id']]['line']==B_] or [(y_['valid_from'],y_['valid_to'] or 'ongoing') for y_ in _ystop.get(Y,())]
                  base=_ivx(_ivx(_selivs(h),_selivs(o)),eiv_)
                  base=_ivx(_ivx(base,_alive(rid,h['seq'],True)),_alive(rid2,o['seq'],True))
                  if g_.get('from') or g_.get('to'):base=_ivx(base,[(g_.get('from'),g_.get('to') or 'ongoing')])
                  base=[x_ for x_ in _ivx(base,_ivu(ys_)) if not(x_[1] not in (None,'ongoing') and (lohi(x_[1])[1] or '9999')<=FLOOR)]
                  base=_minus(base,_done_y)
                  if not base:WARN['ext_hint_trace'].append((rid,X,Y,rid2,'기간 없음'));continue
                  Q_=[y_['node_id'] for y_ in L2];io_=L2.index(o)
                  if Y in Q_:st2_=1 if Q_.index(Y)>io_ else -1
                  else:
                      vy_=_vec(m,Y);sc_=[]
                      for st_ in (-1,1):
                          k_=io_+st_
                          if 0<=k_<len(L2) and vy_:
                              vv_=_vec(m,L2[k_]['node_id'])
                              if vv_:sc_.append((vv_[0]*vy_[0]+vv_[1]*vy_[1],st_))
                      st2_=max(sc_)[1] if sc_ and max(sc_)[0]>0 else None
                  if st2_ is None or (oend and st2_!=oend):WARN['ext_hint_trace'].append((rid,X,Y,rid2,'방면 없음'));continue
                  # 생성기가 이 끝 행에서 그 노선으로 낸 날(환승 포함)은 생성기 판정을 따른다. 방면 자료끼리는 같은 방면으로 이미 낸 날만 뺀다(같은 노선 양쪽 방면: 保原線 長岡分岐点 → 聖光学院前 쪽·長岡田町 쪽)
                  def _side(l_):
                      nx_=l_.get('next_stop_node')
                      return (1 if Q_.index(nx_)>io_ else -1) if nx_ in Q_ and Q_.index(nx_)!=io_ else None
                  have=[(l_['valid_from'],l_['valid_to']) for l_ in links if l_['route_id']==rid and l_['seq']==h['seq'] and l_['other_line_id']==B_ and (l_.get('flow_source')!='end_through' or (l_.get('other_route_id')==rid2 and _side(l_)==st2_))]
                  base=_minus(base,have)
                  if not base:WARN['ext_hint_trace'].append((rid,X,Y,rid2,'이미 이어짐'));continue
                  n1_=len(links);_done_y+=base;WARN['ext_hint_made'].append((rid,X,Y,rid2,base[:3]))
                  for pd0 in base:
                      for pd,(nx2,la2) in split_by_day(rid2,pd0,lambda d,st2_=st2_,o=o,rid2=rid2:walk(rid2,o['seq'],st2_,False,d,True)):
                          if not nx2 or (pd[1] not in (None,'ongoing') and (lohi(pd[1])[1] or '9999')<=FLOOR):continue
                          n0_=len(links);add_link(h,B_,rid2,'continue',None,m if m!=X else None,nx2,la2,None,'end_through',pd,o);_xt3+=len(links)-n0_
                      have2=[(l_['valid_from'],l_['valid_to']) for l_ in links if l_['route_id']==rid2 and l_['seq']==o['seq'] and l_['other_line_id']==A_ and l_.get('other_route_id') in (None,rid)]
                      for pd1 in _minus([pd0],have2):
                          for pd,(nx,la) in split_by_day(rid,pd1,lambda d,h=h,rid=rid,inw=inw:walk(rid,h['seq'],inw,False,d,True)):
                              if not nx or (pd[1] not in (None,'ongoing') and (lohi(pd[1])[1] or '9999')<=FLOOR):continue
                              n0_=len(links);add_link(o,A_,rid,'continue' if _oend(rid2,o,_rep_day(pd)) else 'branch',None,X if m!=X else None,nx,la,None,'end_through',pd,h);_xt3+=len(links)-n0_
                  if len(links)==n1_:WARN['ext_hint_trace'].append((rid,X,Y,rid2,'다음 역 없음',st2_,base[:2]))
WARN['ext_hint_unused'].extend(_xmiss)
# 방면 행(계통, 방면 역)이 이음을 하나도 만들지 못하면 쓰이지 않는 손 행이다. 후보 계통마다 남기는 trace·unused 경고는 다른 후보나 다른 끝 행이 이음을 만들어도
# 남으므로, 여기서는 (계통, 방면 역)에 ext_hint_made가 하나도 없는 것만 오류로 센다 (9회차 규칙 정리 2026-12-04: 이미 이어짐 3행·방면 없음 1칸을 지움)
_xmade={(x_[0],x_[2]) for x_ in WARN['ext_hint_made']}
for rid,v in sorted(_EXT.items()):
    if rid not in routes or rid in _HID_R:continue
    for g_ in (v if isinstance(v,list) else [v]):
        for side_ in ('start','end'):
            for Y in g_.get(side_,()):
                if (rid,SPLIT.get((routes[rid]['line'],Y),Y)) not in _xmade:
                    err('ext_hint_dead',(rid,side_,Y,sorted({x_[4] for x_ in WARN['ext_hint_trace'] if x_[0]==rid and x_[2]==Y}) or '후보 계통 없음'))
for rid,L in sorted(by_route.items()):
    if rid in _HID_R or len(L)<2:continue
    A_=routes[rid]['line']
    for h,inw,eiv_ in _END.get(rid,()):
        X=h['node_id']
        hidden=X not in _pub_e
        js_=jx.get((A_,X),[])
        # 상대 노드: 같은 노드, 근거 표가 적은 다른 노드(여객 직통 근거가 있는 행만, 생성기와 같은 규칙)
        for m in [X]+sorted({j_['_other_at'] for j_ in js_ if j_.get('_other_at') and j_.get('verified') and j_['_other_at']!=X}):
            for o in _rows_at.get(m,()):
                rid2=o['route_id']
                if rid2==rid or rid2 in _HID_R:continue
                # 같은 노선의 두 계통이 같은 날 같은 자리에서 둘 다 끝나면 한 노선이 나뉜 것이라 서로 잇는다(키쿠치선 본선·구선 1995 전 쿠로이시).
                # 같은 노선 다른 계통과의 이음은 그 밖에는 생성기가 정한다
                same_=routes[rid2]['line']==A_
                # 여객 이력 계통(extra)은 같은 노선 다른 계통과 잇지 않는다(和歌山線 短絡線 1962–1972, 정한 규칙 4회차 kinki_3-004)
                if same_ and (m!=X or not _oend(rid2,o) or routes[rid].get('extra') or routes[rid2].get('extra')):continue
                B_=routes[rid2]['line']
                jj_=[j_ for j_ in js_ if j_['other']==B_ and (m==X or j_.get('_other_at')==m)] if not same_ else []
                jr_=[j_ for j_ in jx.get((B_,m),[]) if j_['other']==A_] if not same_ else []
                if not(hidden and m==X) and not jj_ and not jr_ and not same_:continue
                if _jnot_route(rid,X,B_,rid2) or _jnot_route(rid2,m,A_,rid):continue
                base=_ivx(_ivx(_selivs(h),_selivs(o)),eiv_)
                # 두 행이 함께 서는 날은 생성기가 이었으므로 뺀다. 같은 노선 계통끼리는 생성기가 한쪽만 잇기도 해서 빼지 않고 아래에서 없는 쪽만 낸다
                # 생성기는 두 정차 기간의 겹침이 확실한 날만 판정한다(period: 늦은 시작의 늦은 끝 < 이른 끝의 이른 끝). 시작·끝이 범위라 겹침이 확실하지 않은 날은
                # 생성기가 보지 않았으니 빼지 않는다. 빼면 아무도 잇지 않는다 (秋田市電 表鉄砲町: 정차 시작 [1950-09-01..1955-12-31], 新大工町線 끝 이어짐 1950–51, 5회차 2026-11-25)
                if not same_:base=_minus(base,_sure(_ivx(_stop_iv(h),_stop_iv(o))))
                base=_ivx(_ivx(base,_alive(rid,h['seq'],True)),_alive(rid2,o['seq'],True))
                base=[(f_,t_) for f_,t_ in base if _lo(f_)<_lo(t_,True) and not(t_ not in (None,'ongoing') and (lohi(t_)[1] or '9999')<=FLOOR)]
                if not base:continue
                L2=by_route[rid2];oend=_oend(rid2,o);base=_cut_end(rid2,o,base)
                if same_:base=[pd_ for pd_ in base if _oend(rid2,o,_rep_day(pd_))]
                if not base:continue
                # A→B
                # 생성기가 이 쌍을 어느 쪽에서든 이미 판정한 날(환승 포함: 같은 묶음 옆 노드로 낸 환승 江戸橋 옛 자리, 番町線 上之町 환승)은 생성기 판정을 따른다
                gx_={X,m}|set(_grpm.get(nodes[X].get('group')) or ())
                # 상대 쪽 판정은 이 끝 노드(같은 묶음)에 닿고 이 계통(또는 계통을 적지 않은)으로 가는 연결만 센다. 그 노선의 다른 계통·다른 노드로 가는 연결(秩父本線 御花畑 → 연락선 西武秩父 쪽 갈래)은 이 쌍의 판정이 아니다
                have=[(l_['valid_from'],l_['valid_to']) for l_ in links if (l_['route_id']==rid and l_['seq']==h['seq'] and l_['other_line_id']==B_ and (not same_ or l_.get('other_route_id')==rid2)) or (l_['route_id']==rid2 and l_['other_line_id']==A_ and _nat.get((rid2,l_['seq'])) in gx_ and l_.get('other_route_id') in ((rid,) if same_ else (None,rid)) and (l_.get('other_node') or X) in gx_)]
                # 같은 노선: 한쪽 이음만 있으면 없는 쪽만 낸다(아래 A→B·B→A가 저마다 이미 있는 날을 뺀다)
                ab_=_minus(list(base),[(l_['valid_from'],l_['valid_to']) for l_ in links if l_['route_id']==rid and l_['seq']==h['seq'] and l_.get('other_route_id')==rid2]) if same_ else None
                ba_=_minus(list(base),[(l_['valid_from'],l_['valid_to']) for l_ in links if l_['route_id']==rid2 and l_['seq']==o['seq'] and l_.get('other_route_id')==rid]) if same_ else None
                base=_minus(base,have) if not same_ else base
                for pd0 in (ab_ if same_ else base):
                    rd_=_rep_day(pd0);oe_=_oend(rid2,o,rd_)
                    if oe_:sts_=[oe_]
                    else:
                        jt_=next((j_ for j_ in jj_ if j_.get('_toward')),None)
                        if jt_:
                            pr_,nx_=neighbors(rid2,o['seq'],False,rd_,True)
                            sts_=[-1 if x_ is pr_ else 1 for x_ in _tw_pick(o,pr_,nx_,jt_)]
                        else:
                            w_=rdir(rid,h['seq'],inw,rd_)
                            sc_=[(tdeg(w_,rdir(rid2,o['seq'],st2_,rd_)),st2_) for st2_ in (-1,1)]
                            sc_=[(a_,st2_) for a_,st2_ in sc_ if a_ is not None and a_>=sharp_c(A_,B_)]
                            sts_=[max(sc_)[1]] if sc_ else []
                    for st2_ in sts_:
                        for pd,(nx2,la2) in split_by_day(rid2,pd0,lambda d,st2_=st2_,o=o,rid2=rid2:walk(rid2,o['seq'],st2_,False,d,True)):
                            if not nx2 or (pd[1] not in (None,'ongoing') and (lohi(pd[1])[1] or '9999')<=FLOOR):continue
                            n0_=len(links);add_link(h,B_,rid2,'continue',None,group_near_e(X,m),nx2,la2,None,'end_through',pd,o);_xt+=len(links)-n0_
                # B→A
                # B→A: 위에서 정한 날(생성기가 판정하지 않은 날)만. 그 사이 위 A→B로 낸 행은 같은 쌍의 짝이라 빼지 않는다
                for pd0 in (ba_ if same_ else base):
                    for pd,(nx,la) in split_by_day(rid,pd0,lambda d,h=h,rid=rid,inw=inw:walk(rid,h['seq'],inw,False,d,True)):
                        if not nx or (pd[1] not in (None,'ongoing') and (lohi(pd[1])[1] or '9999')<=FLOOR):continue
                        n0_=len(links);add_link(o,A_,rid,'continue' if _oend(rid2,o,_rep_day(pd)) else 'branch',None,group_near_e(m,X),nx,la,None,'end_through',pd,h);_xt+=len(links)-n0_
# 끝 노드 한 구간 너머의 여객 직통 근거: 계통 끝 노드 X를 지나는 다른 노선 계통에서 X 바로 옆 노드 m에, 이 노선(A)과 다른 노선(C)의 직통 근거 행(검증된 행)이 있으면
# 그 직통은 그 한 구간을 지나 m에서 C로 이어진 것이다(都電 30系統 向島線–本所吾妻橋–吾妻橋線: 吾妻橋線 끝은 吾妻橋一丁目, 本所吾妻橋까지는 業平線 선로).
# A 끝 행에서 C로(상대 노드 m), C의 m 행에서 A로(상대 노드 X) 잇는다. 방면은 근거 행(_toward)을 따른다. 그 한 구간의 노선(B) 자체로의 이어짐은 위에서 X에서 낸다
_xt2=0
for rid,L in sorted(by_route.items()):
    if rid in _HID_R or len(L)<2:continue
    A_=routes[rid]['line'];own_n={y_['node_id'] for r_ in _RBL.get(A_,()) for y_ in by_route.get(r_,())}
    for h,inw,eiv_ in _END.get(rid,()):
        X=h['node_id']
        nbr_={}
        for p_ in _rows_at.get(X,()):
            if routes[p_['route_id']]['line']==A_ or p_['route_id'] in _HID_R:continue
            P_=by_route[p_['route_id']];i_=P_.index(p_)
            for k_ in (i_-1,i_+1):
                if 0<=k_<len(P_) and P_[k_]['node_id'] not in own_n:nbr_.setdefault(P_[k_]['node_id'],set()).add(routes[p_['route_id']]['line'])
        for m,bl_ in sorted(nbr_.items()):
            for j in [j_ for j_ in jx.get((A_,m),[]) if j_.get('verified') and j_['other'] not in bl_ and j_['other']!=A_]:
                C_=j['other']
                for o in _rows_at.get(m,()):
                    rid2=o['route_id']
                    if routes[rid2]['line']!=C_ or rid2 in _HID_R or (j.get('other_route') and rid2!=j['other_route']):continue
                    # 끝 노드가 그 계통에서 서는 날은 그 계통 열차가 역에서 끝나는 것이라 너머 직통을 내지 않는다(확장 행이 메우던 것은 서지 않는 끝 노드 기간뿐)
                    base=_minus(_ivx(_ivx(_selivs(h),_selivs(o)),eiv_),_stop_iv(h))
                    base=_ivx(_ivx(base,_alive(rid,h['seq'],True)),_alive(rid2,o['seq'],True))
                    base=[q_ for b_ in base for q_ in [_clip(b_,j)] if q_]
                    if not base:continue
                    L2=by_route[rid2];oend=_oend(rid2,o);base=_cut_end(rid2,o,base)
                    have=[(l_['valid_from'],l_['valid_to']) for l_ in links if l_['route_id']==rid and l_['seq']==h['seq'] and l_['other_line_id']==C_]
                    for pd0 in _minus(base,have):
                        rd_=_rep_day(pd0);oe_=_oend(rid2,o,rd_)
                        if oe_:sts_=[oe_]
                        elif j.get('_toward'):
                            pr_,nx_=neighbors(rid2,o['seq'],False,rd_,True)
                            sts_=[-1 if x_ is pr_ else 1 for x_ in _tw_pick(o,pr_,nx_,j)]
                        else:sts_=[]
                        for st2_ in sts_:
                            for pd,(nx2,la2) in split_by_day(rid2,pd0,lambda d,st2_=st2_,o=o,rid2=rid2:walk(rid2,o['seq'],st2_,False,d,True)):
                                if not nx2 or (pd[1] not in (None,'ongoing') and (lohi(pd[1])[1] or '9999')<=FLOOR):continue
                                n0_=len(links);add_link(h,C_,rid2,'continue',None,m,nx2,la2,None,'end_through',pd,o);_xt2+=len(links)-n0_
                    have=[(l_['valid_from'],l_['valid_to']) for l_ in links if l_['route_id']==rid2 and l_['seq']==o['seq'] and l_['other_line_id']==A_]
                    for pd0 in _minus(base,have):
                        for pd,(nx,la) in split_by_day(rid,pd0,lambda d,h=h,rid=rid,inw=inw:walk(rid,h['seq'],inw,False,d,True)):
                            if not nx or (pd[1] not in (None,'ongoing') and (lohi(pd[1])[1] or '9999')<=FLOOR):continue
                            n0_=len(links);add_link(o,A_,rid,'continue' if _oend(rid2,o,_rep_day(pd)) else 'branch',None,X,nx,la,None,'end_through',pd,h);_xt2+=len(links)-n0_
print('끝 이어짐 방면 자료',_xt3,'못 씀',len(_xmiss),'일반 규칙',_xt,'한 구간 너머 직통 근거',_xt2)
# 끝 이어짐이 대신한 옛 연결: 계통 P의 끝 노드·분기점 행에서 상대 계통 Q로 끝 이어짐(또는 반대쪽 갈림)이 있으면, P의 다른 행에서 같은 Q로 내던
# 갈림·이어짐(생성기가 상대 노드로 낸 연결)은 그 날들에서 뺀다. 같은 갈래가 두 번 그려지지 않게 (秩父本線 御花畑 → 연락선 갈래 계통: 分岐点（御花畑）에서 갈라짐)
_etq=collections.defaultdict(list)
for l_ in links:
    if l_.get('flow_source')=='end_through' and l_.get('other_route_id'):_etq[(l_['route_id'],l_['other_route_id'])].append((l_['seq'],l_['valid_from'],l_['valid_to']))
_rown={r_:{y_['node_id'] for y_ in L_} for r_,L_ in by_route.items()}
def _q_of(l_):
    if l_.get('other_route_id'):return l_['other_route_id']
    c_=[q_ for q_ in _RBL.get(l_['other_line_id'],()) if (l_.get('next_stop_node') in _rown.get(q_,()) or l_.get('other_node') in _rown.get(q_,()))]
    return c_[0] if len(c_)==1 else None
_out=[];_sup=0
for l_ in links:
    if l_.get('flow_source')=='end_through' or l_['kind'] not in ('branch','continue'):_out.append(l_);continue
    q_=_q_of(l_)
    # 그 행 노드에서 두 계통이 실제로 만나면(大阪環状線·関西本線 天王寺와 新今宮) 따로 있는 연결이라 두고, 상대 계통이 그 노드에 없을 때만 뺀다
    if not q_ or _nat.get((l_['route_id'],l_['seq'])) in _rown.get(q_,()):_out.append(l_);continue
    cov_=[(f_,t_) for sq_,f_,t_ in _etq.get((l_['route_id'],q_),()) if sq_!=l_['seq']]
    if not cov_:_out.append(l_);continue
    rest_=_minus([(l_['valid_from'],l_['valid_to'])],cov_)
    if rest_!=[(l_['valid_from'],l_['valid_to'])]:_sup+=1;WARN['link_superseded_by_end_through'].append((l_['route_id'],l_['seq'],q_,l_['valid_from'],l_['valid_to']))
    for f_,t_ in rest_:_out.append(dict(l_,valid_from=f_,valid_to=t_))
links=_out
print('끝 이어짐이 대신한 옛 연결',_sup)
# ── 운행 계통이 간 방면 ──
# 계통(route)이 끝나는 역을 상대 계통이 지나가면 위에서는 들어온 방향에서 가장 곧은 한쪽만 잇는다. 두 방향으로 곡선이 있던 삼각 분기(香林坊·水道町)에서는 다른 쪽으로 간 열차가 있다.
# 운행 계통의 판이 그 쪽으로 간 것을 보이면 그 방면의 이어짐도 판의 기간만큼 낸다. 이미 있는 쪽은 그대로 둔다. 근거 표가 방면을 적은 쌍(_toward)은 위에서 이미 그 방면으로 냈다.
# 기간은 판들의 합집합과 두 행을 고를 수 있고 두 칸이 영업한 날이고, 판이 시점만 아는 범위면 이어짐도 같은 범위다(계통과 같은 뜻이라 아래 ②'에서 빼지 않는다)
from compile.service_nodes import service_nodes
_svn=service_nodes(names,aliases,nodes,routes,by_route,lambda *a:None,TODAY)
_vdir=collections.defaultdict(list);_vhalt=set()
for sv_ in services:
    for e_ in sv_['editions']:
        v_=e_.get('valid') or [None,'ongoing'];pt_=_svn.ends(sv_['id'],dict(e_,valid=v_))
        for p_,q_ in zip(pt_,pt_[1:]):
            if not p_ or not q_ or p_[0]==q_[0]:continue
            for x_,y_ in ((p_,q_),((q_[0],q_[2],q_[1]),(p_[0],p_[2],p_[1]))):
                _vdir[(*x_,*y_)].append((v_[0],v_[1] or 'ongoing'))
                if e_.get('stops_ja') is None or any(r_[0]==x_[2] for w_ in e_['stops_ja'] for r_ in _svn.name.get(w_,())):_vhalt.add((*x_,*y_))
_vds=collections.defaultdict(list);_vdh=set()
def _way(rid,a,b):
    """계통 rid의 역 a에서 b 쪽이 행 순서로 아래쪽(1)인가 위쪽(-1)인가. 닫힌 순환은 말할 수 없다(0)"""
    ks_=[next((k for k,y_ in enumerate(by_route[rid]) if y_['node_id']==x_),None) for x_ in (a,b)]
    return 0 if None in ks_ or ks_[0]==ks_[1] or routes[rid].get('closed') else 1 if ks_[1]>ks_[0] else -1
for (rx_,a_,X,ry_,m,b_),iv_ in sorted(_vdir.items()):
    # 끝나는 계통에서는 들어온 쪽, 지나가는 계통에서는 나가는 쪽
    in_,st2_=_way(rx_,X,a_),_way(ry_,m,b_)
    if in_ and st2_:
        _vds[(rx_,X,in_,ry_,m,st2_)]+=iv_
        if (rx_,a_,X,ry_,m,b_) in _vhalt:_vdh.add((rx_,X,in_,ry_,m,st2_))
_xt4=0
def _to(l_):
    """이어짐 행 l_이 실제로 닿는 상대 계통. 계통을 적지 않은 행(상대 노선에 계통이 여럿)은 그 행을 만든 상대 역 행의 계통이다(新大阪: 東海道本線과 梅田貨物線)"""
    return l_.get('other_route_id') or (l_.get('_o') or (None,))[0]
def _next_side(l_,rid2,o):
    """이어짐 행 l_의 다음 역이 계통 rid2의 행 o에서 어느 쪽인가(1 아래쪽·-1 위쪽). 옛 선형을 얹은 노선 단위 보기로 찾고(好摩 → 滝沢（旧）), 없으면 None"""
    L_=VR.get(rid2) or by_route[rid2];i_=VIDX.get((rid2,o['seq']));k_=next((k for k,y_ in enumerate(L_) if y_['node_id']==l_.get('next_stop_node')),None)
    return None if k_ is None or i_ is None or k_==i_ else 1 if k_>i_ else -1
for (rid,X,in_,rid2,m,st2_),iv_ in sorted(_vds.items()):
    A_,B_=routes[rid]['line'],routes[rid2]['line'];o=next(y_ for y_ in by_route[rid2] if y_['node_id']==m)
    for h,inw,eiv_ in _END.get(rid,()):
        if h['node_id']!=X or inw!=in_:continue
        base=_ivx(_ivx(_ivx(_ivu(iv_),_selivs(h)),_selivs(o)),eiv_)
        base=_ivx(_ivx(base,_alive(rid,h['seq'],True)),_alive(rid2,o['seq'],True))
        base=[(f_,t_) for f_,t_ in _cut_end(rid2,o,base) if _lo(f_)<_lo(t_,True) and not(t_ not in (None,'ongoing') and (lohi(t_)[1] or '9999')<=FLOOR)]
        # 상대 계통이 그 역에서 끝나는 날은 갈 방면이 하나뿐이다
        base=[pd_ for pd_ in base if not _oend(rid2,o,_rep_day(pd_))]
        have=[(l_['valid_from'],l_['valid_to']) for l_ in links if l_['route_id']==rid and l_['seq']==h['seq'] and l_['kind']=='continue' and l_['other_line_id']==B_ and rid2 in (_to(l_),_HOSTOF.get(_to(l_))) and _next_side(l_,rid2,o)==st2_]
        # 그 방면의 이어짐이 근거 행으로 이미 있으면, 계통의 시작을 범위로만 아는 앞 토막은 더하지 않고 확실한 날만 더한다(渡辺通一丁目)
        new_=_minus(base,have)
        if have:new_=_sure(new_)
        for pd0 in new_:
            for pd,(nx2,la2) in split_by_day(rid2,pd0,lambda d,st2_=st2_,o=o,rid2=rid2:walk(rid2,o['seq'],st2_,False,d,True)):
                if not nx2:continue
                n0_=len(links);add_link(h,B_,rid2,'continue',None,group_near_e(X,m),nx2,la2,None,'end_through',pd,o)
                for l_ in links[n0_:]:
                    l_['_svdir']=True;_xt4+=1;WARN['service_dir'].append((rid,X,rid2,nx2,pd[0],pd[1]))
                    # 그 방면으로 간 계통이 모두 서지 않고 지나간 역에서는 방향을 바꿀 수 없다. 꺾인 각이 날카로워도 스위치백 표식을 달지 않는다(田端 湘南新宿ライン)
                    if (rid,X,in_,rid2,m,st2_) not in _vdh:l_['_norev']=True
        # 지나가는 쪽 화면: 그 방면에서 와서 이 계통으로 갈라짐. 위에서 낸 날의 짝이다(이미 있던 쪽은 스위치백일 수 있어 생성기 판정 그대로 둔다. 여객이 그 역에서 끝나 이어짐으로 적힌 곳(新大阪 梅田貨物線)도 이미 있는 것이다).
        # 같은 노선 안의 갈래는 위 생성기가 지나가는 쪽에도 적은 곳(福井城址大名町)만이다. 나머지는 끝나는 쪽에만 있다
        if A_==B_ and not any(l_['route_id']==rid2 and l_['seq']==o['seq'] and l_['kind']=='branch' and _to(l_)==rid for l_ in links):continue
        sd_='up' if st2_==1 else 'down'
        have=[(l_['valid_from'],l_['valid_to']) for l_ in links if l_['route_id']==rid2 and l_['seq']==o['seq'] and l_['kind'] in ('branch','continue') and l_['other_line_id']==A_ and _to(l_)==rid and l_.get('side') in (None,sd_)]
        for pd0 in _minus(new_,have):
            for pd,(nx,la) in split_by_day(rid,pd0,lambda d,h=h,rid=rid,inw=inw:walk(rid,h['seq'],inw,False,d,True)):
                if not nx:continue
                n0_=len(links);add_link(o,A_,rid,'branch',sd_,group_near_e(m,X),nx,la,None,'end_through',pd,h)
                for l_ in links[n0_:]:l_['_svdir']=True;_xt4+=1;WARN['service_dir'].append((rid2,m,rid,sd_,pd[0],pd[1]))
# 위 생성기처럼 선로로 이은 기간을 뺀 앞뒤 토막만 환승이다(沢上町 熱田線–八熊東線 1951–1954)
_svl=collections.defaultdict(list)
for l_ in links:
    if l_.get('_svdir'):_svl[(l_['route_id'],l_['seq'],l_['other_line_id'],_to(l_))].append((l_['valid_from'],l_['valid_to']))
links=[dict(l_,valid_from=f_,valid_to=t_) if (f_,t_)!=(l_['valid_from'],l_['valid_to']) else l_ for l_ in links
       for f_,t_ in (_minus([(l_['valid_from'],l_['valid_to'])],_svl.get((l_['route_id'],l_['seq'],l_['other_line_id'],_to(l_)),())) if l_['kind']=='transfer' else [(l_['valid_from'],l_['valid_to'])])]
print('운행 계통이 간 방면',_xt4)
# ② 1950-01-01 전에 끝난 연결 행은 기록할 날이 없다 (3회차 hokkaido_1-015)
_pre=[l_ for l_ in links if l_['valid_to'] not in (None,'ongoing') and (lohi(l_['valid_to'])[1] or '9999')<=FLOOR]
links=[l_ for l_ in links if not(l_['valid_to'] not in (None,'ongoing') and (lohi(l_['valid_to'])[1] or '9999')<=FLOOR)]
print('연결 행 영업 기간 맞춤',_cut,'1950 전에 끝나 뺀 행',len(_pre),'행 수',_nl0,'->',len(links))
# ②' 시작을 범위로만 아는 연결 행이 그 범위 안에서 끝나면 있었다고 말할 수 없다(石巻 仙石線–石巻線 연결선 개통 [1990-07-21..2016-08-06], 3회차 tohoku_1-019). 같은 기간 환승 행은 그대로 둔다
# 근거 행의 시작이 범위이면 연결 행 시작이 정차 기간으로 잘려 날짜가 되었어도 같다(石巻 石巻線→仙石線 2000–2011: 仙石線 쪽만 빠져 비대칭이던 것, 9회차 L / X K122)
# 같은 (노선, 상대, 역)에 근거 행이 여럿이면(秋田内陸 鷹巣 해마다 봄 창) 연결 행 시작을 품는 근거 행의 범위로 본다. 마지막 행 하나로 모든 해를 재면
# 날짜가 확정된 해(2007~2009)까지 빠졌다 (5회차 시뮬레이터 대조 2026-11-25)
_JVR=collections.defaultdict(list)
for j_ in junctions:
    v_=(j_.get('valid') or [None])
    if j_.get('at') and isinstance(v_[0],str) and v_[0].startswith('[') and not v_[0].startswith('[..'):_JVR[(j_['line'],j_['other'],j_['at'])].append((v_[0],v_[1] if len(v_)>1 else None))
# 같은 쌍에 시작을 하루로 아는 근거 행이 있고 이 연결이 그 행의 방면이면 다른 방면의 범위 시작을 쓰지 않는다
# (西鉄二日市 朝倉街道 쪽 1937-10-01, 西舞鶴 東舞鶴 쪽, 高見馬場 天文館通 쪽이 다른 방면의 범위로 덮이던 것, 8회차 2026-12-01)
_JDF=collections.defaultdict(list)
for j_ in junctions:
    v_=(j_.get('valid') or [None])
    if j_.get('at') and j_.get('verified') and isinstance(v_[0],str) and not v_[0].startswith('['):_JDF[(j_['line'],j_['other'],j_['at'])].append(j_)
def _jdef(l_):
    f_=str(l_['valid_from'])
    for j_ in _JDF.get((routes[l_['route_id']]['line'],l_['other_line_id'],(l_.get('_s') or {}).get('node_id')),()):
        v_=j_.get('valid') or [None,'ongoing']
        if f_.startswith('[') or not ((lohi(v_[0])[0] or '0000')<=f_<(lohi(v_[1])[1] if v_[1] not in (None,'ongoing') else '9999-12-31')):continue
        if l_['kind']=='continue' and l_.get('next_stop_node') in (j_.get('_toward') or ()):return True
        if l_['kind']=='branch' and j_.get('side') and j_.get('side')==l_.get('side'):return True
    return False
def _jrow(l_):
    if _jdef(l_):return None
    f_=str(l_['valid_from'])
    for a_,b_ in _JVR.get((routes[l_['route_id']]['line'],l_['other_line_id'],(l_.get('_s') or {}).get('node_id')),()):
        if f_==a_:return a_,b_
        lo_,hi_=lohi(a_)
        if not f_.startswith('[') and (lo_ or '0000')<=f_<=(hi_ or '9999'):return a_,b_
    return None
def _vstart(l_):
    if str(l_['valid_from']).startswith('[') and not str(l_['valid_from']).startswith('[..'):return l_['valid_from']
    r_=_jrow(l_);return r_[0] if r_ else None
# 근거 행이 시작·끝을 둘 다 범위로 적은 창(그해 운행은 확인, 날짜만 모름)을 그대로 받은 연결 행은 있었다고 말할 수 있다(秋田内陸 2000·2003 봄)
def _window(l_):
    r_=_jrow(l_);return bool(r_) and str(l_['valid_from'])==r_[0] and str(l_['valid_to'])==str(r_[1]) and str(r_[1]).startswith('[')
# 다만 다음 역이 바뀌는 날로 나뉜 앞 토막(같은 계통·자리·상대 노선의 행이 그 끝 날에 바로 이어짐)은 연결 자체가 그 뒤로 이어지므로 빼지 않는다.
# 시작은 범위 그대로 두고 아래(c4) 규칙이 범위 상한을 행 끝으로 자른다. 빼면 두 화면의 시작 범위가 달라졌다(桜川二丁目 九条高津線 쪽 [1953-11-20..]·西道頓堀天王寺線 쪽 [1950-05-15..], r8f-D-033, 11회차)
_nxt_seg={(l_['route_id'],l_['seq'],l_['other_line_id'],str(l_['valid_from'])) for l_ in links if l_['kind'] in ('branch','continue')}
_unc=[l_ for l_ in links if l_['kind'] in ('branch','continue') and not l_.get('_svdir') and _vstart(l_) and not _window(l_) and l_['valid_to'] not in (None,'ongoing') and (lohi(l_['valid_to'])[0] or '9999')<=(lohi(_vstart(l_))[1] or '0000')
      and (l_['route_id'],l_['seq'],l_['other_line_id'],str(l_['valid_to'])) not in _nxt_seg]
links=[l_ for l_ in links if not any(l_ is u_ for u_ in _unc)]
WARN['link_uncertain_start'].extend((l_['route_id'],l_['seq'],l_['other_line_id'],l_['valid_from'],l_['valid_to']) for l_ in _unc)
# 근거 행 시작이 범위인데 연결 행 시작이 정차·영업으로 잘려 그 범위 안의 날짜가 되었으면, 그 날부터 범위 상한 사이 어느 날 시작했다고만 말할 수 있다.
# 양쪽 계통의 잘린 날이 달라도(石巻 仙石線 2015-03-21·石巻線 2015-05-30) 확실한 시작은 범위 상한으로 같다 (9회차 L / X K122·S01)
for l_ in links:
    if l_['kind'] not in ('branch','continue'):continue
    v_=_vstart(l_);f_=l_['valid_from']
    if not v_ or v_==f_ or not isinstance(f_,str) or f_.startswith('['):continue
    lo_,hi_=lohi(v_)
    # 잘린 날이 범위 하한과 같아도(宮福線 福知山 1988-07-16 = 개업일 = 근거 범위 앞) 그 날 시작했다고 말할 수 없다. 하한 포함 (10회차 G2, audit4 kinki_2-006)
    if lo_ and hi_ and lo_<=f_<hi_:l_['valid_from']=f'[{f_}..{hi_}]';WARN['link_range_start'].append((l_['route_id'],l_['seq'],l_['other_line_id'],l_['valid_from']))
print('시작 범위 안에서 끝나 뺀 연결 행',len(_unc))
# ③ 끝 역은 노선 줄기 끝이다: 상대 계통의 그날 끝(또는 끊긴 곳)에서 같은 노선의 다른 계통(옛 경로·갈래 계통)이 곧게 이어지면 그 계통을 따라 끝까지 간다
#   (根室本線 野花南–島ノ下·落合–新得 옛 경로, 室蘭本線, 函館本線 納内–伊納, 東北本線 野内(旧)·品井沼, 石勝線 1981 전 夕張 갈래, 3회차 hokkaido_1-002~005·tohoku_1-020)
_npl=collections.defaultdict(set)
for _r,_es in route_edges.items():
    if not routes[_r].get('extra'):_npl[routes[_r]['line']]|={frozenset((e_['a'],e_['b'])) for e_ in _es}
_DUPX={_r for _r,_es in route_edges.items() if routes[_r].get('extra') and _es and all(frozenset((e_['a'],e_['b'])) in _npl[routes[_r]['line']] for e_ in _es)}
print('같은 두 역 사이 칸이 따로 있는 여객 이력 계통',sorted(_DUPX))
def _trunk(q,t,prev,day,seen,depth=0):
    """계통 q 위 끝 t(앞 노드 prev에서 들어옴)에서 같은 노선 다른 계통으로 곧게 이어 간 마지막 정차역. 이어지는 계통이 없으면 None"""
    if depth>8:return None
    ln_=routes[q]['line'];op_=open_on(ln_,day);v0=gd(t,prev,ln_) if prev else None
    for q2 in sorted(_RBL.get(ln_,())):
        # 같은 계통으로 다시 돌아가도 된다(본선→옛 경로→본선). 같은 (계통, 역)으로 두 번 들어가지 않는다
        if (q2,t) in seen or q2==q:continue
        # 같은 두 역 사이에 같은 노선 다른 계통 칸이 따로 있는 여객 이력 계통(extra, 和歌山線 短絡線 1962–1972)은 줄기가 아니다 (11회차 S3)
        if q2 in _DUPX:continue
        # 이 계통에 얹힌 옛 선형 계통은 보기로 이미 지났다
        if q2 in HOSTED.get(q,()):continue
        for x_ in VR.get(q2) or by_route.get(q2,()):
            if x_['node_id']!=t:continue
            for st_ in (-1,1):
                h_,eid_=hop(q2,x_['seq'],st_,day)
                if not h_ or h_==prev or frozenset((t,h_)) not in op_:continue
                a_=tdeg(v0,gde(eid_,t))
                if a_ is not None and a_<sharp_c(routes[q2]['line'],routes[q2]['line']):continue
                nx_,last_=walk(q2,x_['seq'],st_,False,day)
                if not last_ or last_==t:continue
                li_=next((k for k,y in enumerate(VR.get(q2) or by_route[q2]) if y['node_id']==last_ and y['is_stop'] and on_day(y,day)),None)
                if li_ is None:return last_
                p2_=hop(q2,(VR.get(q2) or by_route[q2])[li_]['seq'],-st_,day)[0]
                return _trunk(q2,last_,p2_,day,seen|{(q2,t)},depth+1) or last_
    return None
_ntr=0;_out=[]
for l_ in links:
    q_=(l_.get('_o') or (None,))[0];t_=l_.get('terminal_node')
    if not q_ or not t_:_out.append(l_);continue
    oi_=VIDX[l_['_o']];L_=VR[q_]
    ti_=[k for k,y in enumerate(L_) if y['node_id']==t_]
    if not ti_ or ti_[0]==oi_:_out.append(l_);continue
    st_=1 if ti_[0]>oi_ else -1;tseq_=L_[ti_[0]]['seq']
    # 끝 역은 그 방향 그날의 계통 끝이다. 마지막 정차역 너머에 승하차 불가 끝 행이 있으면 계통은 거기까지 간다(梅田貨物線: 新大阪 › 福島, 사용자 지적 2026-11-21)
    ends_=[(y,iv) for y,inw,iv in _END.get(q_,()) if inw==-st_ and (y['seq']-tseq_)*st_>0]
    # 화물 지선 위 여객 이력 계통 가운데 다른 회사·다른 계통 열차가 그 계통 끝에서 멈춘 것(계통 행 stops_at_end: 江若 乗入 膳所–浜大津, 和歌山線 短絡線)은
    # 줄기 끝으로 늘이지 않는다 (11회차 메인). extra 계통 전부가 아니다: 品鶴線·武蔵野線·藤城線·押上 伊勢崎線처럼 열차가 그대로 지나가는 extra 계통은 줄기를 따라간다 (11회차 F1)
    trunk_=not routes[q_].get('stops_at_end') and len(_RBL.get(routes[q_]['line'],()))>=2
    if not trunk_ and not ends_:_out.append(l_);continue
    pd_=(l_['valid_from'],l_['valid_to'])
    p0_,p1_=_lo(pd_[0]),_lo(pd_[1],True)
    # 기록 하한(1950) 전 경계로는 나누지 않는다
    ds_={p0_}|{v_ for _,iv in ends_ for a_,b_ in iv for v_ in (_lo(a_),_lo(b_,True)) if p0_<v_<p1_ and v_>FLOOR}
    if trunk_:
        for q2 in _RBL[routes[q_]['line']]:ds_|=set(_change_days(q2,pd_))
    def _fn(d,q_=q_,t_=t_,tseq_=tseq_,st_=st_,ends_=ends_,trunk_=trunk_):
        t0_,s0_=t_,tseq_
        c_=[y for y,iv in ends_ if any(_lo(a_)<=d<_lo(b_,True) for a_,b_ in iv)]
        if c_:
            y_=min(c_,key=lambda y:abs(y['seq']-tseq_));t0_,s0_=y_['node_id'],y_['seq']
        if not trunk_:return t0_
        return _trunk(q_,t0_,hop(q_,s0_,-st_,d)[0],d,set()) or t0_
    sp_=_split_days(sorted(ds_),pd_,_fn)
    if len(sp_)==1 and sp_[0][1]==t_:_out.append(l_);continue
    for (f_,u_),tt_ in sp_:
        if tt_!=t_:_ntr+=1
        _out.append(dict(l_,valid_from=f_,valid_to=u_,terminal_node=tt_))
links=_out
print('끝 역을 노선 줄기 끝으로 이은 연결 행',_ntr)
# ④ 한 계통에서 같은 상대(노선·노드)로의 환승이 여러 역에 붙으면, 근거가 더 센 역(같은 노드 > 같은 group > 문서·공식 환승 표·150 m > 손 표 간접 환승)이
#   상대에 100 m 넘게 더 가까울 때 약한 역의 환승을 그 역이 잇는 날만큼 뺀다. 근거가 같은 등급이면 둘 다 남긴다(多摩モノレール 立川北·立川南 → JR 立川,
#   東京モノレール 羽田空港 第1·第2 → 京急, 사업자 안내가 두 역 모두에 적음). 손 환승 쌍(hub_pairs.json)으로 명시한 환승은 남긴다
#   (千日前線 玉川: 阪神本線·北大阪線·国道線 野田 환승은 바로 옆 野田阪神에 있고 玉川은 JR 野田만, 사업자 안내, 9회차 L-8)
def _ltgt(l_):return l_.get('other_node') or l_['_s']['node_id']
_lgrp=collections.defaultdict(list)
for l_ in links:
    if l_.get('_s') is None or l_.get('at_edge'):continue
    _lgrp[(l_['route_id'],l_['other_line_id'],_ltgt(l_))].append(l_)
def _lkey(l_):
    n_=l_['_s']['node_id'];t_=_ltgt(l_)
    return (_brank(n_,t_),round(hav_km(n_,t_),3))
_ndup=0;_ndrop=0;_out=[]
for l_ in links:
    if l_['kind']!='transfer' or l_.get('_s') is None or l_.get('at_edge'):_out.append(l_);continue
    n_=l_['_s']['node_id'];t_=_ltgt(l_);k_=_lkey(l_)
    if frozenset((n_,t_)) in HUBX_ID:_out.append(l_);continue
    bt_=[u_ for u_ in _lgrp[(l_['route_id'],l_['other_line_id'],t_)] if u_['_s']['node_id']!=n_ and _lkey(u_)[0]<k_[0] and _lkey(u_)[1]+.1<k_[1]]
    pcs_=[(l_['valid_from'],l_['valid_to'])]
    for u_ in bt_:pcs_=_iv_sub(pcs_,(u_['valid_from'],u_['valid_to']))
    if pcs_==[(l_['valid_from'],l_['valid_to'])]:_out.append(l_);continue
    _ndup+=1
    if not pcs_:_ndrop+=1;WARN['transfer_dup_target'].append((l_['route_id'],n_,l_['other_line_id'],t_,l_['valid_from'],l_['valid_to']))
    for f_,w_ in pcs_:
        if _lo(f_)<_lo(w_,True):_out.append(dict(l_,valid_from=f_,valid_to=w_))
links=_out
print('같은 상대 환승이 여러 역에 붙어 약한 역에서 뺀 행',_ndup,'(통째로 뺌',_ndrop,')')
# 같은 역 줄에서 같은 노선의 옛 선형 계통(route old, 2번안 2026-11-23)으로 선로가 이어진 기간에는 그 노선과의 환승을 두지 않는다.
# 옛 선형 계통은 본 계통과 한 줄(§8.3)이라, 옛 선형으로 이어진 때 본 계통과의 환승은 같은 노선의 연결과 환승이 겹친 것이다 (伊勢線 江戸橋 1917–1955, 감사 K121)
_oldlk=collections.defaultdict(list)
for l_ in links:
    if l_['kind'] in ('continue','branch') and routes.get(l_.get('other_route_id') or '',{}).get('old'):_oldlk[(l_['route_id'],l_['seq'],l_['other_line_id'])].append((l_['valid_from'],l_['valid_to']))
_out=[];_nold=0
for l_ in links:
    k_=(l_['route_id'],l_['seq'],l_['other_line_id'])
    if l_['kind']!='transfer' or k_ not in _oldlk:_out.append(l_);continue
    pcs_=[(l_['valid_from'],l_['valid_to'])]
    for g_,h_ in _oldlk[k_]:pcs_=_iv_sub(pcs_,(g_,h_))
    if pcs_!=[(l_['valid_from'],l_['valid_to'])]:_nold+=1
    for f_,w_ in pcs_:
        if _lo(f_)<_lo(w_,True):_out.append(dict(l_,valid_from=f_,valid_to=w_))
links=_out
print('옛 선형 계통으로 이어진 기간에 뺀 같은 노선 환승',_nold)
# 이어짐(continue)인데 상대 계통이 비면, 그 기간에 다음 정차역(next_stop_node)에 서는 상대 노선 계통으로 채운다.
# 이음 노드를 지나는 계통을 먼저 보고, 여럿이면 이쪽으로 이음을 낸 계통 하나, 끝 노드(terminal_node)에도 서는 것, 그래도 여럿이면 본선 계통 하나일 때만. 옛 선형으로 접힌 계통(内部線 諏訪前–赤堀 1928–1956)의
# 이어짐이 상대 계통을 모르면 앱이 어느 줄로 이어 그릴지 정하지 못한다 (감사 10-2회차 A5)
_stp=collections.defaultdict(list)
for s_ in stops:_stp[(s_['route_id'],s_['node_id'])].append((_lo(s_['valid_from']),_lo(s_['valid_to'] or 'ongoing',True)))
def _stops_in(q_,n_,f_,t_):return bool(n_) and any(a_<t_ and f_<b_ for a_,b_ in _stp.get((q_,n_),()))
# 상대 계통 가운데 그 기간에 이 노선으로 이음(갈림·이어짐)을 낸 계통이 있으면 그쪽이 먼저다(두 계통 연결이 서로 맞게, 内子線 → 予讃線 新谷–伊予大洲 계통)
_back=collections.defaultdict(list)
for l_ in links:
    if l_['kind'] in ('continue','branch'):_back[(l_['route_id'],l_['other_line_id'])].append((_lo(l_['valid_from']),_lo(l_['valid_to'],True)))
_nfill=0
for l_ in links:
    if l_['kind']!='continue' or l_.get('other_route_id'):continue
    f_,t_=_lo(l_['valid_from']),_lo(l_['valid_to'],True)
    c_=[q_ for q_ in _RBL.get(l_['other_line_id'],()) if _stops_in(q_,l_.get('next_stop_node'),f_,t_)]
    # 이음 노드(상대 노드, 없으면 이 행 노드)를 지나는 계통이 먼저다. 지나지 않는 계통은 그 자리에서 이어질 수 없다(鶴見 → 武蔵野線 본 계통은 府中本町부터)
    x_=l_.get('other_node') or _nat.get((l_['route_id'],l_['seq']))
    c_=[q_ for q_ in c_ if x_ in _rown.get(q_,())] or c_
    b_=[q_ for q_ in c_ if any(a_<t_ and f_<z_ for a_,z_ in _back.get((q_,routes[l_['route_id']]['line']),()))]
    if len(b_)==1:c_=b_
    c_=[q_ for q_ in c_ if _stops_in(q_,l_.get('terminal_node'),f_,t_)] or c_
    if len(c_)>1:c_=[q_ for q_ in c_ if routes[q_].get('role')=='main'] if sum(routes[q_].get('role')=='main' for q_ in c_)==1 else c_
    if len(c_)==1:l_['other_route_id']=c_[0];_nfill+=1
    else:WARN['continue_route_unknown'].append((l_['route_id'],l_['seq'],l_['other_line_id'],l_['valid_from'],l_['valid_to'],len(c_)))
print('상대 계통을 채운 이어짐',_nfill,'못 정함',len(WARN['continue_route_unknown']))
for i_,x_ in enumerate(_JNR):
    # 보정 행(source_patch)으로 더한 계통(和歌山線 短絡線)을 가리키는 행은 생성 중 컴파일에서 쓰이지 않는다 (11회차 S3)
    if i_ not in _JNR_USED and not(_nopatch and (x_['route'] not in routes or (x_.get('other_route') and x_['other_route'] not in routes))):err('junction_not_route_unused',x_)
