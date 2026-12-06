# -*- coding: utf-8 -*-
# compile 구획 2: 같은 역 묶음 나누기, 환승 쌍 판정(hub_rule), hub 다시 만들기
import sys,os,json,sqlite3,collections,heapq,re,math
from lib import *
from rules import FLOOR,ovr,dist_m,plane,NEAR,SYSCLS,turn_limit,Traced,trace_dump,line_display,STOP_TAIL
import schema
# 구획 1(c1_overrides)에서 받는 이름 23개
from compile.c1_overrides import (
    SPLIT_OF,WARN,_GRP_PRE,_MVPAIRS,_SPLITP,_d2,_dt0,_mvto,_nopatch,_pos,_sp_hi,_sp_lo,attr,err,groups,hubs,lines,names,nodes,positions,routes,
    stop_gaps,stops,
)
# 앞 구획이 고리·조건 안에서만 묶는 이름: 묶였으면 받고, 아니면 이 구획에도 없다(한 이름 공간이던 때와 같다)
from compile import take_bound as _take_bound
import compile.c1_overrides as _from_c1_overrides
_take_bound(_from_c1_overrides,globals(),('a_', 'b_', 'i_', 'm', 'n', 'p_', 'prev_', 's_', 'x_'))

# 같은 역 묶음(group) = 같은 역 (DESIGN §2.8 B, S2 판정). 생성기·이전 쌍·이름이 묶었어도 아래 쌍은 서로 다른 역이라 묶음을 가른다 (3회차 전수 점검 kanto_3-03·kanto_3-04·kyushu_2-04·kyushu_1-016·tohoku_1-008, 8회차 W1b):
#  ① 같은 계통에서 같은 날 둘 다 정차(京浜逗子–逗子海岸, 北馬場–南馬場, 初代 桜町–小川町→桜町). 두 옛 역이 한 새 역으로 합쳐진 이전 쌍이 옛 두 역을 잇던 꼴
#  ② 서로 다른 이전 쌍의 옛 자리 둘이 같은 날 함께 영업했는데 이전 전 묶음이 달랐음(모노레일 羽田（旧）–京急 羽田空港（旧）)
#  ③ 환승 아님 표(hub_not)의 쌍(秋田市電 土崎–JR 土崎, 大阪市電 今里–近鉄 今里)
#  ④ 묶음 안에서 함께 영업·이전·하루 안 인계로 이어지지 않는 노드(熊本電鉄 広町·京町口 ~1953 → 市電 1954~, 15개월 공백·사업자 다름)
# 가를 때는 남길 쪽을 정하고 나머지를 새 묶음(g_+노드)으로 뗀다. 남는 쪽: 묶음 이름의 노드 > 새 자리와 가까운 옛 자리 > 먼저 연 역
def _grp_split():
    _sp=collections.defaultdict(list)
    for s_ in stops:
        if s_['is_stop']:_sp[s_['node_id']].append((s_['route_id'],lohi(s_['valid_from'])[1] or '0000',lohi(s_['valid_to'])[0] or '9999-12-31',lohi(s_['valid_from'])[0] or '0000',lohi(s_['valid_to'])[1] or '9999-12-31'))
    def must(p,q):return p[1]<q[2] and q[1]<p[2]
    def may(p,q):return p[3]<q[4] and q[3]<p[4]
    def first(x):return min((p[3] for p in _sp[x]),default='9999')
    _mvp={frozenset(p_) for p_ in _MVPAIRS}
    def dkm(a,b):return _d2(a,b)/1000 if a in _pos and b in _pos else 9e9
    _hn={k_ for k_ in HUBNOT_ID}
    byg=collections.defaultdict(list)
    for k_,v_ in nodes.items():
        if v_.get('group'):byg[v_['group']].append(k_)
    out=[]
    for g_,ns_ in sorted(byg.items()):
        if len(ns_)<2:continue
        cut=set()
        def pick(a,b,why):
            # 남길 쪽
            if 'g_'+a[2:]==g_:keep,drop=a,b
            elif 'g_'+b[2:]==g_:keep,drop=b,a
            elif a in _mvto and b in _mvto:keep,drop=(a,b) if dkm(a,_mvto[a])<=dkm(b,_mvto[b]) else (b,a)
            elif a in _mvto and b not in _mvto:keep,drop=b,a
            elif b in _mvto and a not in _mvto:keep,drop=a,b
            else:keep,drop=(a,b) if (first(a),a)<=(first(b),b) else (b,a)
            if keep in cut:keep,drop=drop,keep
            if drop not in cut:cut.add(drop);out.append((g_,keep,drop,why))
        for i_,a in enumerate(sorted(ns_)):
            for b in sorted(ns_)[i_+1:]:
                f_=frozenset((a,b))
                if f_ in _mvp:continue
                if any(p[0]==q[0] and must(p,q) for p in _sp[a] for q in _sp[b]):pick(a,b,'same_route');continue
                if a in _mvto and b in _mvto and _mvto[a]!=_mvto[b] and _GRP_PRE.get(a)!=_GRP_PRE.get(b) and any(must(p,q) for p in _sp[a] for q in _sp[b]):pick(a,b,'move_olds');continue
                if f_ in _hn:pick(a,b,'hub_not')
        # ④ 이어짐 그래프의 덩어리
        live=[x for x in ns_ if _sp[x] and x not in cut]
        par={x:x for x in live}
        def fd(x):
            while par[x]!=x:par[x]=par[par[x]];x=par[x]
            return x
        def near_day(e,s):
            try:return abs((_dt0.date.fromisoformat(s[:10])-_dt0.date.fromisoformat(e[:10])).days)<=1
            except ValueError:return False
        for i_,a in enumerate(live):
            for b in live[i_+1:]:
                if frozenset((a,b)) in _mvp or any(may(p,q) or near_day(p[4],q[3]) or near_day(q[4],p[3]) for p in _sp[a] for q in _sp[b]):par[fd(a)]=fd(b)
        cs_=collections.defaultdict(list)
        for x in live:cs_[fd(x)].append(x)
        if len(cs_)>1:
            main=min(cs_.values(),key=lambda c:(not any('g_'+x[2:]==g_ for x in c),min(first(x) for x in c)))
            for c in cs_.values():
                if c is main:continue
                for x in c:
                    if x not in cut:cut.add(x);out.append((g_,main[0],x,'no_cowork'))
        # 뗀 노드와 이전 쌍으로 이어진 노드(뗀 노드의 옛 자리)는 함께 간다
        for x in sorted(cut):
            ng='g_'+x[2:]
            while any(v_.get('group')==ng for v_ in nodes.values()) and ng!=nodes[x].get('group'):ng+='_2'
            if ng==g_:ng=g_+'_2'
            mates=[y for y in ns_ if y not in cut and frozenset((x,y)) in _mvp and _mvto.get(y)==x]
            for y in [x]+mates:nodes[y]['group']=ng
            if not any(gg['id']==ng for gg in groups):groups.append(dict(id=ng))
    return out
HUBNOT_ID={frozenset((x_['node'],x_['with'])) for x_ in ovr('hub_not.json') if isinstance(x_,dict)}
GROUP_SPLIT=_grp_split()
for x_ in GROUP_SPLIT:WARN['group_split_rule'].append(x_)
print('같은 역 묶음 규칙으로 가른 노드',len(GROUP_SPLIT))
# 여객 영업 이력이 없는 화물선(rule_class hidden)의 계통에는 정차가 없다. 기점 역이 다른 노선의 정차역이거나 손 정차 기간(stop_dates 노드 행)이 있어도
# 이 계통에서는 서지 않아 환승·이음·공개 노드가 생기지 않는다 (9회차 F, 사용자 결정 2026-11-09)
_HID_R={r_ for r_,v_ in routes.items() if lines.get(v_['line'],{}).get('rule_class')=='hidden'}
for s in stops:
    if s['route_id'] in _HID_R:s['is_stop']=0
# route_link: 표시 결정표 (§2.9)
ppos={p['node']:p for p in positions if p.get('lat') is not None}
node_stops=collections.defaultdict(list)
by_route=collections.defaultdict(list)
for s in stops:
    by_route[s['route_id']].append(s)
    if s['is_stop']:node_stops[s['node_id']].append(s)
for v in by_route.values():v.sort(key=lambda s:s['seq'])
# 환승 쌍 (재설계 통합 int_identity 규칙, redesign §2 결정 6). 후보는 환승 묶음 안의 쌍과 나눈 노드–원 노드 묶음의 쌍이다.
# ① 두 역이 함께 선 기간이 있고 ② 같은 노선(이웃 역 포함)을 함께 갖지 않고 ③ hub_not 행이 아니며 ④ 근거가 하나 있을 때만 환승이다.
# 근거: 같은 group, 손 표(hub_join·hub_pairs·위키 노선도 wikipedia.yaml), 같은 이름 500 m 안(회사 접두·駅前 꼬리를 뗀 이름 포함),
# X駅前·X駅–X 500 m 안, 역 문서 乗換 칸, 150 m 안. 300 m 근접만으로는 근거가 아니다 (spec H1).
# hub는 채택 쌍의 연결 성분으로 다시 만들고 쌍이 없는 노드는 hub에서 뺀다
import unicodedata
HTAB={k_:v_.get('값',v_) for k_,v_ in ovr('hand_tables.json')['tables'].items()}
_HUBEV=json.load(open(os.path.join(SRC,'hubs','hub_evidence.json'),encoding='utf-8'))
JA={x['id']:x['text'] for x in names if x['entity_type']=='node' and x['lang']=='ja' and not x.get('valid_to') and not x.get('valid_from') and not x.get('line')}
# 손 환승 쌍 (data/overrides/hub_pairs.json). 노드 ID 쌍이고 늘 후보다. 채택 쌍이 안 되는 행은 오류 (2회차 종합 K06)
_HPX=ovr('hub_pairs.json')
HUBX_ID={}
for i_,p_ in enumerate(_HPX):
    if not all(x_ in nodes for x_ in p_):
        if not _nopatch:err('hub_pairs_unknown',p_)
        continue
    HUBX_ID[frozenset(p_)]=i_
HJ={frozenset((x['node'],x['with'])) for x in ovr('hub_join.json')}
# hub_not: 노드 ID 행 {node, with, why}. 쓰이지 않는 행은 오류
_HN=ovr('hub_not.json')
HUBNOT={}
for i_,x_ in enumerate(_HN):
    if x_['node'] not in nodes or x_['with'] not in nodes:
        if not _nopatch:err('hub_not_unknown',x_)
        continue
    HUBNOT[frozenset((x_['node'],x_['with']))]=i_
_hn_used=set()
def hub_not(a,b):
    i_=HUBNOT.get(frozenset((a,b)))
    if i_ is None:return False
    _hn_used.add(i_);return True
# 같은 역 묶음 규칙(③ 환승 아님 표)으로 가른 쌍은 그 행이 쓰인 것이다
for _g,_a,_b,_w in GROUP_SPLIT:
    if _w=='hub_not':hub_not(_a,_b)
# 역 문서 乗換 칸 근거. 생성기가 문서 근거 쌍을 xf로 따로 적으면 그것을 쓴다. 지금 evid에는 「공통 노선 없이 아주 가까운」 근접 쌍이 섞여 있어,
# xf가 없으면 두 역 다 문서가 없는 evid 쌍(근접으로만 들어간 것)을 뺀다. 문서가 있는 역의 근접 쌍(150~250 m)은 남는 근사다
_EVID={frozenset(p_) for p_ in _HUBEV['evid']}
_DOCN=set(_HUBEV.get('doc',[]))
_DOC={frozenset(p_) for p_ in _HUBEV['xf']} if 'xf' in _HUBEV else {f_ for f_ in _EVID if f_&_DOCN}
def _xn(t):
    t=unicodedata.normalize('NFKC',t or '')
    for a_,b_ in (('ヶ','ケ'),('ヵ','ケ'),('之','ノ'),('﨑','崎'),('髙','高'),('澤','沢'),('濱','浜')):t=t.replace(a_,b_)
    return re.sub(r'[（(].*$','',t)
# 「電鉄」은 같은 이름 국철 역과 구별하려고 붙인 머리다(山陽 電鉄亀山–播但線 亀山, 위키 山陽電気鉄道本線 rev111474989 1991 개칭 주 「『電鉄』を外したのは…それらの駅と区別する必要がなくなった」). 다른 회사 머리처럼 떼고 같은 이름을 본다.
# 거리(500 m)·함께 선 기간·hub_not 조건은 그대로다(電鉄飾磨–飾磨 920 m, 電鉄高砂–高砂 hub_not) (4회차 kinki_1-05, 11회차 S2)
# 회사 이름 머리는 hand_tables STATION_HEAD 하나에 적는다
_CO=re.compile('^('+'|'.join(sorted(HTAB['STATION_HEAD'],key=lambda x:(-len(x),x)))+')')
# 정류장 이름 꼬리: X駅前·X前·X駅東口, 회사 이름이 붙은 X阪神電車前·X阪急前 (野田阪神電車前–野田, 2회차 종합 K06)
_COT=re.compile('('+'|'.join(sorted(HTAB['STATION_HEAD'],key=lambda x:(-len(x),x)))+')?(電車前|駅前|前|駅[東西南北]口|駅中央口)$')
def _core(t):return _COT.sub('',_CO.sub('',_xn(t)))
def same_station_name(ja_,jb_):
    """두 이름이 같은 역을 가리키는가: 'same_name'(회사 머리·정류장 꼬리·「ノ」 표기만 다름), 'ekimae'(한쪽이 다른 쪽의 「駅前」·「駅」), 아니면 None"""
    if not ja_ or not jb_:return None
    def no_(t_):return t_.replace('ノ','').replace('の','')
    a_,b_=_xn(ja_),_xn(jb_);ca_,cb_=_core(ja_),_core(jb_)
    if a_==b_ or (ca_ and ca_==cb_) or (no_(ca_) and no_(ca_)==no_(cb_)):return 'same_name'
    if any(no_(q_) in (no_(p_)+'駅前',no_(p_)+'駅') for p_,q_ in ((a_,b_),(b_,a_))):return 'ekimae'
    return None
def _far(a,b):
    """두 노드가 정밀 좌표로 같은 묶음 문턱(rules.NEAR same_group)보다 멀리 떨어졌는가"""
    return all((ppos.get(x_) or {}).get('quality')=='precise' for x_ in (a,b)) and _dm(a,b)>NEAR['same_group']
def _dm(a,b):
    p,q=ppos.get(a),ppos.get(b)
    if not p or not q:return 9e9
    return dist_m(p['lat'],p['lon'],q['lat'],q['lon'])
_nl=collections.defaultdict(set);_adjp=set();_sspan=collections.defaultdict(list)
for rid_,L_ in by_route.items():
    prev_=None
    for s_ in L_:
        if not s_['is_stop']:continue
        _nl[s_['node_id']].add(routes[rid_]['line'])
        _sspan[s_['node_id']].append(s_)
        if prev_ and prev_!=s_['node_id']:_adjp.add(frozenset((prev_,s_['node_id'])))
        prev_=s_['node_id']
_lops=collections.defaultdict(set)
for a_ in attr:_lops[a_['line_id']].add(a_['operator_id'])
def _ops_of(n):
    """그 역에 서는 노선들의 사업자(모든 시기)"""
    return {o_ for l_ in _nl[n] for o_ in _lops[l_]}
def _sp_segs(x):
    out_=[]
    for s_ in stops:
        if s_['node_id']!=x or not s_['is_stop']:continue
        segs_=[(_sp_lo(s_['valid_from']),_sp_hi(s_['valid_to']))]
        for g_ in stop_gaps:
            if g_[0] is not s_:continue
            g0_,g1_=_sp_lo(g_[1]),('9999-12-31' if g_[2] in (None,'ongoing') else _sp_lo(g_[2]))
            segs_=[y_ for a_,b_ in segs_ for y_ in ((a_,min(b_,g0_)),(max(a_,g1_),b_)) if y_[0]<y_[1]]
        out_+=segs_
    # 여러 계통 토막을 합친다(그 역이 선 때)
    out_.sort();m_=[]
    for a_,b_ in out_:
        if m_ and a_<=m_[-1][1]:m_[-1]=(m_[-1][0],max(m_[-1][1],b_))
        else:m_.append((a_,b_))
    return m_
def _together(a,b):
    """두 역이 함께 선 기간 (첫 토막 시작, 마지막 토막 끝). 서지 않은 때(정차 공백)를 뺀 토막끼리 하루도 겹치지 않으면 None(高松–高松（旧） 1959~2001)"""
    if not _sspan[a] or not _sspan[b]:return None
    ov_=[(max(x_[0],y_[0]),min(x_[1],y_[1])) for x_ in _sp_segs(a) for y_ in _sp_segs(b) if max(x_[0],y_[0])<min(x_[1],y_[1])]
    if not ov_:return None
    fa=min((s_['valid_from'] for s_ in _sspan[a]),key=lambda v:lohi(v)[0]);ua=max((s_['valid_to'] for s_ in _sspan[a]),key=lambda v:lohi(v)[1])
    fb=min((s_['valid_from'] for s_ in _sspan[b]),key=lambda v:lohi(v)[0]);ub=max((s_['valid_to'] for s_ in _sspan[b]),key=lambda v:lohi(v)[1])
    f_=max((fa,fb),key=lambda v:lohi(v)[0]);u_=min((ua,ub),key=lambda v:lohi(v)[1])
    # 원문 날짜(범위 포함)를 지키되, 토막 때문에 더 좁아졌으면 토막 끝을 쓴다
    f2_,u2_=min(x_[0] for x_ in ov_),max(x_[1] for x_ in ov_)
    if (lohi(f_)[0] or '0000')<f2_:f_=f2_
    if u2_<(lohi(u_)[1] or '9999-12-31'):u_=u2_
    return (f_,u_) if lohi(f_)[0]<lohi(u_)[1] else None
# 역 이전 쌍(moved.json). 같은 역의 옛 자리와 새 자리라 같은 노선을 함께 갖고 이웃 정차이기도 하다.
# 다른 노선이 그 시절 다른 쪽 노드에 섰으면(志布志 日南線 옛 자리–志布志線, 江戸橋 名古屋線 옛 자리–伊勢線, 浜大津 石坂線 옛 자리–京津線) 환승이다
MOVEDPAIR={frozenset((mv['old'],mv['new'])) for mv in ovr('moved.json') if mv['old'] in nodes and mv['new'] in nodes}
MOVEPART=collections.defaultdict(set)
for f_ in MOVEDPAIR:
    a_,b_=sorted(f_);MOVEPART[a_].add(b_);MOVEPART[b_].add(a_)
def _ov2(x,y):
    lo_=max(lohi(x['valid_from'])[0] or '0000',lohi(y['valid_from'])[0] or '0000')
    hi_=min('9999-12-31' if x['valid_to'] in (None,'ongoing') else (lohi(x['valid_to'])[1] or '9999-12-31'),'9999-12-31' if y['valid_to'] in (None,'ongoing') else (lohi(y['valid_to'])[1] or '9999-12-31'))
    return lo_<hi_
# 노드의 일본어 이름 이력(노선 한정이 아닌 기간 행). 기간 밖은 지금 이름이다
_NHIST=collections.defaultdict(list)
for x in names:
    if x['entity_type']=='node' and x['lang']=='ja' and not x.get('line') and x.get('valid_to') not in (None,'ongoing'):
        _NHIST[x['id']].append(((lohi(x.get('valid_from'))[0] or '0000-01-01') if x.get('valid_from') else '0000-01-01',lohi(x['valid_to'])[0] or '9999-12-31',x['text']))
def _name_on(n,day):
    for lo_,hi_,t_ in _NHIST.get(n,()):
        if lo_<=day<hi_:return t_
    return JA.get(n) or ''
def _names_together(a,b,tg):
    """두 역이 함께 선 기간 tg=(시작, 끝)의 날마다 (a 이름, b 이름). 이름이 바뀌는 날마다 한 쌍"""
    lo_=lohi(tg[0])[0] or '0000-01-01';hi_='9999-12-31' if tg[1] in (None,'ongoing') else (lohi(tg[1])[1] or '9999-12-31')
    ds_={lo_}|{d_ for n_ in (a,b) for p_,q_,_ in _NHIST.get(n_,()) for d_ in (p_,q_) if lo_<d_<hi_}
    return sorted({(_name_on(a,d_),_name_on(b,d_)) for d_ in ds_})
# 나뉜 역 쌍(split_period): 나뉘기 전은 한 역이라 환승이 아니고, 나뉜 뒤(또는 합치기 전) 두 역이 함께 선 기간만 환승이다.
# 같은 노선이 두 노드를 다 지나도(넣은 같은 km 점 칸) 다른 기간의 두 역이라 이웃·같은 노선 규칙으로 버리지 않는다. 기간은 서지 않은 때를 뺀 토막으로 잰다
SPLITPAIR={frozenset((x_['a'],x_['b'])):x_ for x_ in _SPLITP if not x_.get('normal')}
def _sp_together(a,b):
    """나뉜 역 쌍이 함께 선 마지막 토막 (시작, 끝). 그 노드의 정차 원문 날짜를 돌려준다"""
    best_=None
    for a0_,a1_ in _sp_segs(a):
        for b0_,b1_ in _sp_segs(b):
            lo_,hi_=max(a0_,b0_),min(a1_,b1_)
            if lo_<hi_ and (not best_ or lo_>best_[0]):best_=(lo_,hi_)
    if not best_:return None
    return (best_[0],'ongoing' if best_[1]=='9999-12-31' else best_[1])
def hub_rule(a,b,src):
    """채택 근거. 환승이 아니면 None"""
    f_=frozenset((a,b))
    if f_ in SPLITPAIR:return None if hub_not(a,b) or not _sp_together(a,b) else 'split'
    if f_ in MOVEDPAIR:
        # 그 시절 두 노드에 서로 다른 노선이 함께 섰을 때만
        if hub_not(a,b) or not _together(a,b) or not any(_ov2(x,y) for x in _sspan[a] for y in _sspan[b] if routes[x['route_id']]['line']!=routes[y['route_id']]['line']):return None
        return 'moved'
    if not _together(a,b) or f_ in _adjp or _nl[a]&_nl[b] or hub_not(a,b):return None
    d_=_dm(a,b)
    # 같은 group은 같은 역이다. 다만 400 m 넘게 떨어진 다른 사업자 노드는 이름만 같은 다른 역일 수 있어(都電 両国–JR 両国 537 m) 다른 근거를 본다 (K07).
    # 거리는 두 좌표가 모두 정밀할 때만 근거다. 대략 좌표(노면전차 정류장의 N05 근사)의 거리로는 같은 역 묶음을 깨지 않는다 (2회차 종합 K06: 赤羽·大曽根·丹波橋)
    # 두 역이 다 다른 이전 쌍의 옛 자리이고 사업자가 다르면(京急 (初代)羽田空港–모노레일 옛 羽田, 둘 다 지금 天空橋 묶음) 옮기기 전 묶음이 같을 때만 같은 역이다
    _og=a in _mvto and b in _mvto and not _ops_of(a)&_ops_of(b) and _GRP_PRE.get(a)!=_GRP_PRE.get(b)
    if nodes[a].get('group')==nodes[b].get('group') and not _og and (not _far(a,b) or _ops_of(a)&_ops_of(b)):return 'same_group'
    if f_ in HJ or f_ in HUBX_ID or 'hand' in src or 'wikipedia' in src:return 'hand'
    # 이름 근거는 두 역이 함께 선 날의 그날 이름으로 본다. 지금 이름만 보면 山陽 電鉄高砂(~1991)가 국철 高砂(~1984)와 「高砂」로 묶인다 (8회차 W3 요청 2, 9회차 N)
    tg_=_together(a,b)
    if d_<=NEAR['name'] and tg_:
        # 「ノ」만 다른 표기(西ノ宮–西宮駅前, JR 西宮은 2007년까지 西ノ宮)는 같은 이름이다
        kinds_={same_station_name(ja_,jb_) for ja_,jb_ in _names_together(a,b,tg_)}
        if 'same_name' in kinds_:return 'same_name'
        if 'ekimae' in kinds_:return 'ekimae'
    # 역 문서 乗換 칸 근거는 500 m 안만 (사용자 판단 U01: 本川越–川越 773 m·阪急嵐山–嵐電嵯峨 680 m는 뗌. 그보다 먼 공식 환승은 손 표로)
    if f_ in _DOC and d_<=NEAR['name']:return 'doc'
    if d_<=NEAR['near']:return 'near_150'
    return None
_cand={}
for h in hubs:
    ms_=sorted(m for m in h['nodes'] if m in nodes)
    for i_,a_ in enumerate(ms_):
        for b_ in ms_[i_+1:]:_cand.setdefault(frozenset((a_,b_)),set()).update(h.get('source') or [])
for new_,n_ in SPLIT_OF.items():
    for m in {n_}|{m for h in hubs if n_ in h['nodes'] for m in h['nodes']}:
        if m!=new_ and m in nodes:_cand.setdefault(frozenset((new_,m)),set()).update(s_ for h in hubs if n_ in h['nodes'] for s_ in h.get('source') or [])
for f_ in MOVEDPAIR:_cand.setdefault(f_,set()).add('moved')
# 손 표(hub_join·hub_pairs) 쌍은 묶음 밖이어도 늘 후보다 (쪼갠 노드의 간접환승 등)
for f_ in list(HJ)+list(HUBX_ID):
    if all(x_ in nodes for x_ in f_):_cand.setdefault(f_,set()).add('hand')
# 같은 group의 모든 쌍과 500 m 안 정차역 쌍도 후보다. 묶음(hubs.yaml)에 빠진 노드(馬喰横山·天空橋–モノレール羽田)도 근거가 있으면 환승이 된다 (K06)
_byg=collections.defaultdict(list)
for n_,x_ in nodes.items():
    if x_.get('group') and _sspan.get(n_):_byg[x_['group']].append(n_)
for v_ in _byg.values():
    v_=sorted(v_)
    for i_,a_ in enumerate(v_):
        for b_ in v_[i_+1:]:_cand.setdefault(frozenset((a_,b_)),set())
_grid=collections.defaultdict(list)
for n_ in _sspan:
    p_=ppos.get(n_)
    if p_:_grid[(int(p_['lat']/.005),int(p_['lon']/.006))].append(n_)
for (gy_,gx_),v_ in _grid.items():
    for a_ in v_:
        for dy_ in (-1,0,1):
            for dx_ in (-1,0,1):
                for b_ in _grid.get((gy_+dy_,gx_+dx_),()):
                    if a_<b_ and _dm(a_,b_)<=NEAR['name']:_cand.setdefault(frozenset((a_,b_)),set())
HUBPAIR={}
for f_,src_ in sorted(_cand.items(),key=lambda kv:sorted(kv[0])):
    a_,b_=sorted(f_);why_=hub_rule(a_,b_,src_)
    # 이전일을 달까지만 아는 옛·새 자리(古市 1969-10)는 함께 선 기간의 시작과 끝이 같은 글이라 함께 선 날이 없다 (8회차 2026-12-02)
    if why_ and f_ in MOVEDPAIR:
        tg_=_together(a_,b_)
        if tg_ and tg_[0] is not None and tg_[0]==tg_[1]:continue
    if why_:HUBPAIR[f_]=(why_,src_)
# 역앞 정류장은 그 역 묶음 전체와 환승이다. 정류장 A가 그날 이름으로 X 역과 이름 근거(역앞·같은 이름) 쌍이고, X가 B와 센 근거(같은 group·150 m·문서·손 표·같은 이름) 쌍이면,
# A–B도 500 m 안·함께 선 기간이면 환승이다. 그날 이름 판정(9회차 N) 뒤 名古屋駅前 ↔ 新名古屋(名鉄)처럼 역앞 이름이 상대 사철 역의 옛 이름과 안 맞아 빠진 쌍을 되살린다
# (名古屋駅前·岐阜駅前·川崎駅前·東神奈川駅前·市電川崎 등, 10회차 G1 chubu_3-011). A의 그날 이름이 X와 이름 근거가 없는 역(電鉄高砂–高砂)은 되살리지 않는다
_viaek=[]
_hpn=collections.defaultdict(list)
for f_,(w_,_) in HUBPAIR.items():
    a_,b_=sorted(f_);_hpn[a_].append((b_,w_));_hpn[b_].append((a_,w_))
for a_ in list(_hpn):
    for x_,w1_ in list(_hpn[a_]):
        if w1_ not in ('ekimae','same_name'):continue
        for b_,w2_ in list(_hpn[x_]):
            f2_=frozenset((a_,b_))
            if b_==a_ or w2_ not in ('same_group','near_150','doc','hand','same_name') or f2_ in HUBPAIR:continue
            if f2_ in _adjp or _nl[a_]&_nl[b_] or hub_not(a_,b_) or not _together(a_,b_) or _dm(a_,b_)>NEAR['name']:continue
            # 지금 이름으로는 같은 역(역앞·같은 이름)인 쌍만 되살린다. 새 쌍을 만들지 않는다(그날 이름 판정 전 기준판에 있던 쌍)
            if not same_station_name(JA.get(a_),JA.get(b_)):continue
            HUBPAIR[f2_]=('ekimae',_cand.get(f2_,set()));_viaek.append(tuple(sorted(f2_)))
print('역앞 정류장의 역 묶음 환승',len(_viaek),sorted(_viaek)[:30])
for f_,i_ in HUBX_ID.items():
    if f_ not in HUBPAIR:err('hub_pairs_unused',sorted(f_))
# 환승 쌍이 되지 않는 hub_join 행(함께 선 적이 없거나 정차가 없는 노드). 묶음까지 합치는 행(group)은 위에서 본다
for x in ovr('hub_join.json'):
    if x.get('group') or _nopatch or x['node'] not in nodes or x['with'] not in nodes:continue
    if frozenset((x['node'],x['with'])) not in HUBPAIR and nodes[x['node']].get('group')!=nodes[x['with']].get('group'):err('hub_join_unused',(x['node'],x['with']))
# 같은 group 쌍도 hub_not이면 환승으로 잇지 않는다 (linked). 쓰였는지 보려고 group 쌍도 한 번 본다
for f_ in list(HUBNOT):
    a_,b_=sorted(f_)
    if nodes[a_].get('group')==nodes[b_].get('group'):hub_not(a_,b_)
for i_,x_ in enumerate(_HN):
    if i_ not in _hn_used and frozenset((x_['node'],x_['with'])) in HUBNOT:err('hub_not_unused',x_)
# hub = 채택 쌍의 연결 성분. ID는 겹치는 옛 hub ID를 되도록 그대로 쓴다
_par={}
def _hf(x):
    while _par.setdefault(x,x)!=x:_par[x]=_par[_par[x]];x=_par[x]
    return x
for f_ in HUBPAIR:
    a_,b_=sorted(f_);_par[_hf(a_)]=_hf(b_)
_comp=collections.defaultdict(list)
for x_ in list(_par):_comp[_hf(x_)].append(x_)
_old=sorted(hubs,key=lambda h:h['id']);_new=[];_taken=set()
for ms_ in sorted((sorted(v) for v in _comp.values()),key=lambda v:v[0]):
    S_=set(ms_);ov_=[h for h in _old if S_&set(h['nodes'])]
    pick_=max((h for h in ov_ if h['id'] not in _taken),key=lambda h:(len(S_&set(h['nodes'])),-len(set(h['nodes'])-S_)),default=None)
    i_=pick_['id'] if pick_ else 'hub_'+ms_[0][2:]
    # 옛 hub ID의 이름 노드가 이 hub에서 빠졌으면(hub_chuohanamaki에 中央花巻 없음) 지금 멤버로 새로 짓는다. hub ID는 잠금 대상이 아니다
    if pick_ and ('n_'+i_[4:]) in nodes and ('n_'+i_[4:]) not in S_ and ('hub_'+ms_[0][2:]) not in _taken:i_='hub_'+ms_[0][2:]
    while i_ in _taken:i_+='_2'
    _taken.add(i_)
    _new.append(dict(id=i_,nodes=ms_,source=sorted({s_ for h in ov_ for s_ in h.get('source') or []}),verified=any(h.get('verified') for h in ov_)))
print('환승 쌍 후보',len(_cand),'채택',len(HUBPAIR),dict(collections.Counter(v[0] for v in HUBPAIR.values())),'hub',len(hubs),'->',len(_new))
hubs=_new
hubmem=collections.defaultdict(set)
for h in hubs:
    for n in h['nodes']:hubmem[n].add(h['id'])
hubn={h['id']:h['nodes'] for h in hubs}
