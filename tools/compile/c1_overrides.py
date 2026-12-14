# -*- coding: utf-8 -*-
# compile 구획 1: data/source와 보정 표를 읽고, 사건을 재생해 영업 행(attr)·정차(stops)·노드 나누기와 분모 단위까지 만든다
# 모듈은 tools/compile.py가 차례로 import해 실행한다. 다음 구획이 받는 이름은 그 구획 머리의 from … import 목록이다 (docs/research/audit10-plan.md W8)
import sys,os,json,sqlite3,collections,heapq,re,math
from lib import *
from rules import FLOOR,ovr,dist_m,plane,NEAR,SYSCLS,turn_limit,Traced,trace_dump,line_display,STOP_TAIL
import schema


TODAY=AS_OF
ERR=collections.defaultdict(list)
WARN=collections.defaultdict(list)
def err(k,v):ERR[k].append(v)
from decimal import Decimal,ROUND_HALF_UP
def dround(x,n=1):
    """km 반올림은 사사오입이다. float round()는 15.85를 15.8로 내린다(이진 표현·은행가 반올림). 6자리에서 float 잡음을 먼저 지운다"""
    return None if x is None else float(Decimal(repr(round(x,6))).quantize(Decimal(1).scaleb(-n),rounding=ROUND_HALF_UP))

ops={o['id']:o for o in load('operators')}
lines={l['id']:l for l in load('lines')}
routes={r['id']:r for r in load('routes')}
nodes={n['id']:n for n in load('nodes')}
groups=load('groups')
edges={e['id']:e for e in load('edges')}
kms={k['edge']:k['km'] for k in load('km')}
events=load('events')
# 생성기가 빠뜨린 사건을 재생성 전까지 컴파일에서 고친다. 원본(data/source)은 생성 결과라 손대지 않는다.
# 재생성으로 원본이 맞아지면 이 행은 쓰이지 않게 되고, 쓰이지 않는 행은 오류다 (data/README.md)
def _fix_lines(x):
    v=x.get('add') or x.get('set') or {}
    return {v.get('line'),(v.get('from') or {}).get('line'),(v.get('to') or {}).get('line')}-{None}
def _fix_ops(x):
    v=x.get('add') or x.get('set') or {}
    return {v.get('operator'),(v.get('from') or {}).get('operator'),(v.get('to') or {}).get('operator')}-{None}
_nopatch=bool(os.environ.get('NORIORI_GEN') or os.environ.get('NORIORI_NEW_IDS'))
_EF=ovr('events_fix.json')
# source_patch로 더한 노선·사업자를 가리키는 행은 보정을 얹지 않는 생성 중 컴파일에서 건너뛴다.
# 이관은 사슬이라 한 행만 빠지면 다음 행의 출발 사업자가 없다. 그런 노선의 행은 모두 건너뛴다 (北勢線 三重交通→三重電鉄→近鉄→三岐)
def _ef_lines(x):return _fix_lines(x)|{(x.get('match') or {}).get('line')}-{None}
_skipl={l_ for x in _EF if _fix_lines(x)-set(lines) or _fix_ops(x)-set(ops) for l_ in _ef_lines(x)} if _nopatch else set()
_EFM={}
# 보정 행이 더하거나 고친 사건(객체 → 그 행의 근거 글). 한 사건을 두 행이 고치면(match 글이 달라도, 앞 add 행을 뒤 match 행이 고쳐도) 사슬이라
# 앞 행에 합친다. set이 찾은 사건의 값을 하나도 바꾸지 않으면 쓰이지 않는 행이다 (9회차 규칙 정리 2026-12-04: 사슬 11개를 합침)
_EFOBJ={}
# 개업 사건의 사업자 (아래 「개업 사건의 사업자 규칙」). _EFOP: 손 행이 사업자를 정한 개업 사건 → (손 행이 닿기 전 사업자, 그 행, 다른 칸도 바꿨는가).
# _EFNEW: 손 행이 사업자와 함께 새로 만든 개업 사건(add 행, 다른 종류의 사건을 개업으로 바꾼 행). 규칙은 이 둘을 건드리지 않는다
_EFOP={};_EFNEW=set()
for _x in _EF:
    if 'match' in _x:
        # 같은 사건을 두 행이 고치면 앞 값이 소리 없이 덮인다. 한 행으로 합친다
        _mk=json.dumps(_x['match'],sort_keys=True,ensure_ascii=False)
        if _mk in _EFM:err('events_fix_twice',(_EFM[_mk][:60],_x['why'][:60]))
        _EFM[_mk]=_x['why']
    if _nopatch and (_fix_lines(_x)-set(lines) or _fix_ops(_x)-set(ops) or _ef_lines(_x)&_skipl):continue
    if 'add' in _x:
        _ev=_x['add']
        # 불통·재개는 사건 두 행이 아니라 불통 기간 표(suspended.json)의 기간 행 하나로 적는다 (아래 「불통 기간 표」)
        if _ev.get('type') in ('suspend','resume'):err('events_fix_suspension',_x['why'][:80])
        elif any(all(e.get(k)==v for k,v in _ev.items() if k!='source') for e in events):err('events_fix_unused',_x['why'])
        else:
            _evn=dict(_ev);events.append(_evn);_EFOBJ[id(_evn)]=_x['why']
            if _evn.get('type')=='open':_EFNEW.add(id(_evn))
    else:
        _hit=[e for e in events if all(e.get(k)==v for k,v in _x['match'].items())]
        if len(_hit)!=1:err('events_fix_unused' if not _hit else 'events_fix_ambiguous',_x['why'])
        else:
            # 개업 사건의 사업자 칸은 규칙이 낸 값과 견주어야 쓰이는지 알 수 있다(원본 값으로 되돌려 고정하는 행이 있다). 판정을 규칙 자리로 미룬다
            _opset=_hit[0].get('type')=='open' and 'operator' in _x['set']
            if id(_hit[0]) in _EFOBJ:err('events_fix_twice',(_EFOBJ[id(_hit[0])][:60],_x['why'][:60]))
            elif not _opset and all(_hit[0].get(k)==v for k,v in _x['set'].items()):err('events_fix_unused',_x['why'])
            if _opset:_EFOP[id(_hit[0])]=(_hit[0].get('operator'),_x,any(_hit[0].get(k)!=v for k,v in _x['set'].items() if k!='operator'))
            elif _x['set'].get('type')=='open' and 'operator' in _x['set']:_EFNEW.add(id(_hit[0]))
            _EFOBJ[id(_hit[0])]=_x['why']
            # 노선 소속만 바꾸는 보정(徳島線 佃–阿波池田 1914 개통을 徳島本線으로)은 범위를 원래 노선의 선로(seed)로 찾는다. 선로 위치는 그대로다
            if 'line' in _x['set'] and _x['set']['line']!=_hit[0].get('line') and '_scope_line' not in _hit[0]:_hit[0]['_scope_line']=_hit[0].get('line')
            _hit[0].update(_x['set'])
# ---- 불통 기간 표 (data/overrides/suspended.json, 9회차 규칙 정리 2026-12-04, docs/research/audit9-override-rules-design.md D3)
# 행 하나가 불통 한 기간(line, edges, from, to)이고 여기서 suspend 사건과 (to가 있으면) resume 사건으로 펼친다. 전에는 같은 사실을 events_fix.json의
# suspend 행 + 「위와 같은 구간의 재개」 행 두 줄(464쌍)과, 원천 표의 이름으로 적어 생성기가 펼치던 옛 suspended.json 두 곳에 적었다.
# 재개가 다른 노선 이름으로 일어나면(운휴 중 이관: 山田線 → リアス線, 牟岐線 → 阿佐東線, 広電 循環線) resume_line. 원천 표(노리츠부시)의 노선 행에 딸린 불통만
# 생성기가 그 노선 행과 함께 사건으로 낸다. 보정 파일의 노선 행에 딸려 있던 불통(official_lines.json susp 33, n05_fix.json suspend 36)도 이 표로 옮겼다(결정 3-8b, 10회차).
# 생성 중 컴파일에서는 사건 보정과 같은 범위(없는 노선, _skipl)를 건너뛴다. 이미 있는 사건을 다시 내는 행은 멈춘다(원본이 그 불통을 갖게 됐으니 행을 지움)
for _x in ovr('suspended.json')['rows']:
    _ls={_x['line'],_x.get('resume_line')}-{None}
    if _nopatch and (_ls-set(lines) or _ls&_skipl):continue
    _b=dict(edges=list(_x['edges']),source=_x.get('source','hand'),**({'route':_x['route']} if _x.get('route') else {}))
    _evs=[dict(date=_x['from'],type='suspend',line=_x['line'],**_b)]+([dict(date=_x['to'],type='resume',line=_x.get('resume_line') or _x['line'],**_b)] if _x.get('to') else [])
    if _x.get('short_ok'):_evs[0]['short_ok']=_x['short_ok']
    if any(all(e.get(k)==v for k,v in _ev.items() if k!='source') for _ev in _evs for e in events):err('suspended_dup',(_x['line'],_x['edges'][0],_x['from']));continue
    # 30일 안에 재개해 규칙이 지우는 운휴(아래 「운휴 수록 기준」)가 표의 행에서 온 것인지 알 수 있게 표시한다
    _evs[0]['_ef']=f"{_x['line']} {_x['edges'][0]} {_x['from']}"
    events.extend(_evs)
# ---- 개업 사건의 사업자 규칙 (9회차 규칙 정리 2026-12-04, docs/research/audit9-override-rules-design.md D2)
# 노선 L의 개업 사건은, 그 날짜보다 뒤에 있는 L의 이관(from.line = L) 가운데 가장 이른 것의 from 사업자가 그 사건의 사업자다. 뒤에 이관이 없으면 원본 값 그대로다.
# 왜: 원천 표(노리츠부시)는 노선마다 지금 회사만 알아 생성기가 모든 개업 사건에 지금 사업자를 적는다. 사명 변경·합병·양도는 이관 사건으로 따로 들어오고,
# 이관은 「그날 from 사업자가 영업하던 칸」을 넘기므로 그 앞 개업의 사업자는 from이어야 한다(아니면 아래 transfer_no_from). 전에는 이관을 넣을 때마다
# 앞 개업 사건을 한 행씩 from으로 고쳤다(「○○線: 1955-04-21 개업 구간의 당시 사업자는 新京成電鉄」 431행 + 다른 칸과 함께 22행). 값이 이관 행에 이미 있어 규칙으로 바꿨다.
# 맞춰 본 자료: 그 453행의 값(행마다 위키 노선·회사 문서 revid가 근거)과 규칙 값이 사건 단위로 모두 같았다(접은 행의 원문: docs/research/audit9-folded-override-rows-2026-12-04.json).
# 노선 단위 값은 첫 어림이다. 노선의 한 구간만 넘긴 이관(大阪メトロ中央線 2005 コスモスクエア–大阪港, 北総線 1988 小室–千葉ニュータウン中央)은
# 노선 단위로는 그 구간과 상관없는 앞 개업에까지 걸린다. 그래서 아래 사건 재생에서 개업 사건이 연 칸을 처음 넘기는 이관을 만나면, 그 이관의 from 사업자를
# 그 개업 사건의 사업자로 소급한다(결정 3-8a, 10회차 W5. 칸 범위는 재생 중의 member 범위라 컴파일과 같다). 끝내 어떤 이관도 넘기지 않은 개업(이관 전에 닫힌 칸)은 노선 단위 값 그대로다.
# 예외는 events_fix.json의 사업자 행이다(손 행이 닿은 사건은 손 값이 이긴다): 뒤에 이관이 없는 노선, 이관 전에 닫혀 노선 단위 값이 틀리는 칸.
# 손 행의 사업자가 규칙이 낸 값(소급 값, 없으면 노선 단위 값, 그것도 없으면 원본 값)과 같으면 쓰이지 않는 행이라 재생 뒤에 멈춘다(쌓임 방지, 예외 목록 없음).
# 생성 중 컴파일에서는 사건 보정과 같은 범위(_skipl, 사업자가 아직 없는 경우)를 건너뛰고 쓰임 판정은 마지막 컴파일에서만 한다
def _day0(d_):
    """사건 날짜의 가장 이른 날(없으면 맨 앞)"""
    return lohi(d_)[0] or '0000-00-00'
_TRF=collections.defaultdict(list)
for _e in events:
    if _e['type']=='transfer' and (_e.get('from') or {}).get('line') and _e['from'].get('operator'):_TRF[_e['from']['line']].append((_day0(_e.get('date')),_e['from']['operator']))
_opr=0
_EFOPRULE={}  # 손 행이 사업자를 정한 개업 사건 → 노선 단위 규칙 값(재생 뒤 쓰임 판정에 씀)
for _e in events:
    if _e['type']!='open' or id(_e) in _EFNEW:continue
    _c=[t_ for t_ in _TRF.get(_e.get('line'),()) if t_[0]>_day0(_e.get('date'))]
    _p=None
    if _c:
        _m=min(t_[0] for t_ in _c);_o={t_[1] for t_ in _c if t_[0]==_m}
        if len(_o)==1:_p=next(iter(_o))
        else:WARN['open_operator_ambiguous'].append((_e.get('line'),_e.get('date'),sorted(_o)))
    if _nopatch and (_e.get('line') in _skipl or _p not in ops):_p=None
    if id(_e) in _EFOP:
        _EFOPRULE[id(_e)]=_p
        continue
    if _p and _p!=_e.get('operator'):_e['operator']=_p;_opr+=1
print('개업 사건의 사업자를 다음 이관의 from으로',_opr)
positions=load('positions')
hubs=load('hubs')
# 이름만 같은 다른 역(根室 국철–根室拓殖)이나 옛 위치는 환승 묶음에서 뗀다 (data/overrides/hub_split.json).
# 생성기는 이름과 초기 좌표로 묶어서, 확인한 쌍만 사람이 떼어 낸다. 묶음에 역이 더 있으면 좌표가 가까운 쪽으로 나눈다
# (野田: JR 野田·玉川 / 阪神 野田·野田阪神·海老江). 옛 위치(moved.json 짝)는 같은 역이라 같은 역 묶음은 그대로 둔다 ("group": false)
_pos={p_['node']:(p_['lat'],p_['lon']) for p_ in positions}
def _d2(x,y):
    """두 노드 사이 거리(m). 좌표가 없으면 아주 멂"""
    if x not in _pos or y not in _pos:return 9e9
    return dist_m(*_pos[x],*_pos[y])
_hid={h['id'] for h in hubs}
for _x in ovr('hub_split.json'):
    _n,_f=_x['node'],_x['from']
    if _n not in nodes or _f not in nodes:err('hub_split_unknown',_x);continue
    _h=[h for h in hubs if _n in h['nodes'] and _f in h['nodes']]
    _g=_x.get('group',True) and nodes[_n].get('group')==nodes[_f].get('group')
    if not _h and not _g:err('hub_split_unused',_x);continue
    for h in _h:
        side=[m for m in h['nodes'] if m!=_f and (m==_n or (m!=_f and _d2(m,_n)<_d2(m,_f)))]
        # 남는 쪽 노드와 같은 group(같은 역)인 노드는 좌표가 가까워도 데려가지 않는다 (新杉田: 杉田(市電)을 떼면서 シーサイドライン 新杉田까지 떨어졌음, 2회차 종합 K06)
        _rg={nodes[m].get('group') for m in h['nodes'] if m not in side}-{None}
        side=[m for m in side if m==_n or nodes[m].get('group') not in _rg]
        h['nodes']=[m for m in h['nodes'] if m not in side]
        if len(side)>1:
            i_='hub_'+sorted(side)[0][2:]
            while i_ in _hid:i_+='_2'
            _hid.add(i_);hubs.append(dict(h,id=i_,nodes=sorted(side)))
    if _g:
        _go=nodes[_n]['group'];_gn='g_'+_n[2:]
        if _gn==_go:
            # 묶음 이름이 떼어 낼 노드에서 왔으면(社尺別) 남는 쪽에 새 이름을 준다. 그대로 두면 아무것도 갈라지지 않는다
            _gn='g_'+_f[2:]
            if any(m.get('group')==_gn for m in nodes.values()):err('hub_split_group_taken',_x);continue
            for m in nodes.values():
                if m.get('group')==_go and m is not nodes[_n]:m['group']=_gn
        else:nodes[_n]['group']=_gn
        if not any(g['id']==_gn for g in groups):groups.append(dict(id=_gn))
hubs=[h for h in hubs if len(h['nodes'])>1]
# 생성기가 놓친 같은 역·연락역을 묶는다 (data/overrides/hub_join.json). group이 참이면 같은 역 묶음까지 (같은 사업자의 같은 역)
# 역 쪼개기(node_split)로 뒤에 생기는 노드는 여기서 묶지 않는다. 그 쌍은 뒤의 환승 쌍 규칙이 원 노드 묶음 후보와 손 표 근거로 다시 본다
_SPLITNEW=set(node_split_src())
for _x in ovr('hub_join.json'):
    _n,_w=_x['node'],_x['with']
    if (_n in _SPLITNEW or _w in _SPLITNEW) and not _x.get('group'):continue
    if _n not in nodes or _w not in nodes:
        # source_patch로 더한 역(京津三条)은 보정을 얹지 않는 생성 중 컴파일에는 없다
        if not _nopatch:err('hub_join_unknown',_x)
        continue
    _hn=next((h for h in hubs if _n in h['nodes']),None);_hw=next((h for h in hubs if _w in h['nodes']),None)
    if _hn is not None and _hn is _hw:
        # 생성기 hub에 이미 함께 있어도 손 표는 뒤의 hub_pair 규칙에서 환승 근거(hand)로 쓰인다. group을 합치라는 행만 이미 같으면 쓰이지 않은 것이다
        if not _x.get('group'):continue
        if nodes[_n].get('group')==nodes[_w].get('group'):err('hub_join_unused',_x);continue
    elif _hn and _hw:_hw['nodes']=sorted(set(_hw['nodes'])|set(_hn['nodes']));hubs.remove(_hn)
    elif _hw:_hw['nodes']=sorted(set(_hw['nodes'])|{_n})
    elif _hn:_hn['nodes']=sorted(set(_hn['nodes'])|{_w})
    else:
        i_='hub_'+sorted((_n,_w))[0][2:]
        while i_ in _hid:i_+='_2'
        _hid.add(i_);hubs.append(dict(id=i_,nodes=sorted((_n,_w)),source=['hand'],verified=True))
    if _x.get('group'):nodes[_n]['group']=nodes[_w]['group']
junctions=load('junctions')
# 위키 노선도에서 방향을 잘못 읽은 분기를 사람이 확인해 고친다. 같은 역에 폐지된 옛 선로가 함께 그려진 곳에서 생긴다
# 선로가 이어지지 않는다는 근거 행(hand_tables JUNCTION_NOT, 기간 없는 행)이 있는 (역, 노선 쌍)은 방향 손 행이 연결을 새로 만들지 않는다.
# 방향 손 행은 연결이 있을 때의 그림 방향만 고친다 (勝田線·香椎線 宇美: 따로 떨어진 두 역 시설, 4회차 kyushu_1-004, 11회차 S2)
# 손 표는 최종 DB의 ID로 적는다. 이 자리는 노드를 나누기(node_split) 전이라 방향 손 행(junction_side)의 역은 원 노드 ID다. 나눈 새 ID로 적힌 JUNCTION_NOT 행은
# 원 노드로도 읽어 같은 (역, 노선 쌍)으로 맞춘다 (9회차: 新橋 都電 n_shimbashi_toden 金杉線↔蓬莱橋線 행이 방향 손 행을 못 막아 연결이 남음)
_JNOT0={(x_['line'],x_['other'],a_) for x_ in ovr('hand_tables.json')['tables']['JUNCTION_NOT']['값'] if x_.get('line') and x_.get('other') and not x_.get('route') and not x_.get('from') and not x_.get('to') for a_ in {x_.get('at'),node_canon(x_.get('at'))}}
for _x in ovr('junction_side.json'):
    # 없는 역·노선을 가리키는 행은 연결을 헛되이 만든다. 생성 중 컴파일이 아니면 오류 (10회차 DB-13: 행마다 적용 확인)
    if not _nopatch and (_x['at'] not in nodes or _x['line'] not in lines or _x['other'] not in lines):err('junction_side_dead',(_x['line'],_x['other'],_x['at']));continue
    if any(k_ in _JNOT0 for k_ in ((_x['line'],_x['other'],_x['at']),(_x['other'],_x['line'],_x['at']),(_x['line'],_x['other'],None),(_x['other'],_x['line'],None))):
        # JUNCTION_NOT이 이미 끊은 쌍의 방향 행은 쓰이지 않는 손 행이다 (10회차 B2-07: 경고에서 오류로)
        err('junction_side_not',(_x['line'],_x['other'],_x['at']));continue
    # valid가 있으면 기간이 똑같은 연결 행에만 건다(같은 역·노선 쌍이 시기마다 다른 쪽으로 이어진 곳: 十字街). 맞는 행이 없으면 새로 만들지 않고 오류로 남긴다
    _hit=[j for j in junctions if (j['line'],j['other'],j.get('at'))==(_x['line'],_x['other'],_x['at']) and ('valid' not in _x or list(j.get('valid') or [None,'ongoing'])==_x['valid'])]
    if 'valid' in _x and not _hit:
        # 생성 도중 컴파일(NORIORI_GEN)에는 근거 표 행이 아직 없을 수 있다
        if not (os.environ.get('NORIORI_GEN') or os.environ.get('NORIORI_NEW_IDS')):raise SystemExit(f"junction_side: 기간이 맞는 연결 행이 없습니다 {_x['line']} {_x['other']} {_x['at']} {_x['valid']}")
        continue
    # 위키에 분기 기록이 없는 연결은 사람이 확인한 값으로 만든다
    if not _hit:
        _hit=[dict(line=_x['line'],other=_x['other'],at=_x['at'],source='hand',verified=True,valid=[None,'ongoing'])]
        junctions.append(_hit[0])
    # other_route가 있는 손 행은 그 상대 계통에만 건다. 같은 노선의 다른 계통(옛 선형)은 원래 행(위키·선형 방향)을 그대로 쓴다
    # (唐津線 山本: 지금 筑肥線은 위쪽, 1983 폐지 옛 筑肥線 東区間은 아래쪽. 5회차 R3)
    if _x.get('other_route'):
        _h2=[]
        for j in _hit:
            if j.get('other_route'):
                if j['other_route']==_x['other_route']:_h2.append(j)
                continue
            j.setdefault('_not_routes',set()).add(_x['other_route'])
            j2=dict(j,other_route=_x['other_route'],source='hand',verified=j.get('verified'));j2.pop('_not_routes',None)
            if 'side' in j2:del j2['side']
            junctions.append(j2);_h2.append(j2)
        _hit=_h2
    for j in _hit:
        j['side']=_x['side'];j['_hand_side']=True
        # 방면 역(선택): toward는 상대 노선에서 곧장 가는 쪽 역, own_toward는 이 노선에서 그 열차가 오는 쪽 역. 역 둘레 선형이 실제 배선과 다를 때 쓴다 (西武 所沢, 10회차 G1 kanto_1-007)
        if _x.get('toward'):j.setdefault('_toward',set()).update(_x['toward'])
        if _x.get('own_toward'):j.setdefault('_own_toward',set()).update(_x['own_toward'])
services=load('services')
# 운행 계통은 판(editions)마다 기간·경로·정차역을 둔다. 판 없는 옛 꼴(parts·valid)은 정차역 없는(모든 역) 판 하나로 읽는다
for _s in services:
    if 'editions' not in _s:_s['editions']=[dict(valid=_s.pop('valid',None) or [None,'ongoing'],parts=_s.pop('parts',[]))]
# 노드를 나눌 때 옮긴 부분과 옮기지 않은 부분에 함께 걸려 둘 다 남긴 정차역. 경로에 없는 쪽은 조용히 뺀다
_svc_split_extra=set()
def _rows_plat():
    from lib import _rows
    return _rows(os.path.join(ROOT,'data','overrides','platforms'))
archive=load('archive')
# 열람 전용 노선 보정: 이미 기록 노선이 있는 중복을 빼고 틀린 폐지일을 고친다. 쓰이지 않는 행은 오류
_af=ovr('archive_lines.json')
_al={a['id']:a for a in archive if a.get('kind')=='line'}
for _k,_l in _af['drop'].items():
    # source_patch로 더한 기록 노선(東武日光鋼索鉄道線 등)은 보정을 얹지 않는 생성 중 컴파일에 없다
    if _l not in lines and _nopatch:continue
    if _k not in _al or _l not in lines:err('archive_lines_unused',_k)
# 값: {date, legal_abolition?, suspended?}. 휴지 뒤 폐지는 아래 「휴지로 끝난 열람 전용」 규칙이 closed를 휴지 시작으로, 법적 폐지일을 따로 둔다 (결정 128)
def _arch_set(a_,v_):
    a_['closed']=v_['date']
    for k_ in ('legal_abolition','suspended'):
        if v_.get(k_):a_[k_]=v_[k_]
for _k,_v in _af['closed'].items():
    if _k not in _al or _k in _af['drop'] or _k in _af.get('exclude',{}) or (_al[_k].get('closed')==_v['date'] and not _v.get('legal_abolition') and not _v.get('suspended')):err('archive_lines_unused',_k)
    else:_arch_set(_al[_k],_v)
for _k in _af.get('exclude',{}):
    if _k not in _al:err('archive_lines_unused',_k)
# 열람 전용 노선이 붙는 노드. null은 접속 역 없음 (line_at)
for _k,_v in _af.get('line_at',{}).items():
    if _v['node'] is not None and _v['node'] not in nodes:
        if not _nopatch:err('archive_lines_unknown',_k)
        continue
    if _k not in _al or _al[_k].get('at')==_v['node']:err('archive_lines_unused',_k)
    else:_al[_k]['at']=_v['node']
# 열람 전용 역: 이름으로 다른 노선에 복사된 중복을 빼고(drop_stop), 휴지 해가 들어간 폐지일을 고친다(stop_closed)
_as={a['id']:a for a in archive if a.get('kind')=='stop'}
for _k in _af.get('drop_stop',{}):
    if _k not in _as:err('archive_lines_unused',_k)
for _k,_v in _af.get('stop_closed',{}).items():
    if _k not in _as or (_as[_k].get('closed')==_v['date'] and not _v.get('legal_abolition') and not _v.get('suspended')) or _k in _af.get('drop_stop',{}):err('archive_lines_unused',_k)
    else:_arch_set(_as[_k],_v)
# 원천에 개업일이 빈 열람 전용 역의 개업일(stop_opened. 鬼怒大瀞 1930-07-06)
for _k,_v in _af.get('stop_opened',{}).items():
    if _k not in _as or _as[_k].get('opened')==_v['date'] or _k in _af.get('drop_stop',{}):err('archive_lines_unused',_k)
    else:_as[_k]['opened']=_v['date']
# 원천에 개업일이 빈 열람 전용 노선의 개업일(line_opened. 蹴上線 1895-04-01·南海 大浜支線 1912-04-01, 12회차 M R6)
for _k,_v in _af.get('line_opened',{}).items():
    if _k not in _al or _al[_k].get('opened')==_v['date']:err('archive_lines_unused',_k)
    else:_al[_k]['opened']=_v['date']
archive=[a for a in archive if not(a.get('kind')=='line' and (a['id'] in _af['drop'] or a['id'] in _af.get('exclude',{})))
    and not(a.get('kind')=='stop' and a['id'] in _af.get('drop_stop',{}))]
# 휴지로 끝난 열람 전용 역·노선 (DESIGN §2.2 「운행을 다시 시작하지 않고 끝난 휴지」, 사용자 결정 128). 휴지 기록(suspended: 휴지 시작)이 있으면
# closed는 휴지 시작(마지막 운행 다음 날)이고 원래 폐지일은 법적 폐지일(legal_abolition)로 따로 둔다. 법적 폐지일만 따로 준 행은 closed 그대로
for a_ in archive:
    sp_=a_.pop('suspended',None)
    if not sp_:continue
    if a_.get('closed') and not a_.get('legal_abolition') and a_['closed']!=sp_:a_['legal_abolition']=a_['closed']
    a_['closed']=sp_
names=load('names')
aliases=load('aliases')
# 노선 표시 이름 표는 「가족|종류」 머리와 노선 행을 한 사전으로 펴서 쓴다 (tools/rules.py line_display). 펼친 사전은 이름을 바꾸기 전의 원래 이름으로 만든다.
# 머리로 나오는 값과 같은 노선 행은 쓰이지 않는 행이라 멈춘다(쌓임 방지). 맞는 노선이 없는 머리, 원래 이름이 여럿이라 못 펴는 노선도 멈춘다
def _line_table(lang_):
    raw_=collections.defaultdict(list)
    for x in names:
        if x['entity_type']=='line' and x['lang']==lang_ and not x.get('line') and not x.get('valid_to'):raw_[x['id']].append(x['text'])
    t_,same_,dead_,amb_=line_display(lang_,{l_:(v_.get('family'),v_.get('type')) for l_,v_ in lines.items()},raw_)
    if not _nopatch:
        for l_ in same_:err(f'lines_{lang_}_rule_same',l_)
        for k_ in dead_:err('line_prefix_unused',(lang_,k_))
        for l_ in amb_:err('line_prefix_ambiguous',(lang_,l_))
    return t_
LINES_JA=_line_table('ja')
LINES_EN=_line_table('en')
# 일본어 표시 이름은 일본어 위키 문서 제목을 따른다 (広島電鉄本線, 都電荒川線, 札幌市電苗穂線. 사용자 결정 2026-11-07).
# 공식 노선명은 official 별칭으로 남겨 찾기·가져오기·내보내기가 쓴다 (data/overrides/lines_ja.json, docs/research/ja-display-2026-11-07.md)
for _x in names:
    if _x['entity_type']=='line' and _x['lang']=='ja' and not _x.get('line') and not _x.get('valid_to') and _x['id'] in LINES_JA:
        # 표 값이 원래 이름과 같으면 표시 이름은 그대로이고 같은 글자의 official 별칭만 는다: 행을 지운다 (9회차 규칙 정리 2026-12-04: ja 8·en 7행)
        if not _nopatch and LINES_JA[_x['id']]==_x['text']:err('lines_ja_same',_x['id'])
        aliases.append(dict(entity_type='line',id=_x['id'],lang='ja',text=_x['text'],kind='official'));_x['text']=LINES_JA[_x['id']]
if not _nopatch:
    for _k in set(ovr('lines_ja.json')['lines'])-{x['id'] for x in names if x['entity_type']=='line'}:err('lines_ja_unknown',_k)
# 영어 표시 이름은 공식 영문 사명 + 노선 (Sanyo Electric Railway Aboshi Line, Tokyo Metro Tozai Line). JR과 공식 영문에 회사가 없는 노선은 그대로
# (사용자 결정 2026-11-07, data/overrides/lines_en.json, docs/research/reaudit-2026-11-07.md D09·D10)
for _x in names:
    if _x['entity_type']=='line' and _x['lang']=='en' and not _x.get('line') and not _x.get('valid_to') and _x['id'] in LINES_EN:
        if not _nopatch and LINES_EN[_x['id']]==_x['text']:err('lines_en_same',_x['id'])
        aliases.append(dict(entity_type='line',id=_x['id'],lang='en',text=_x['text'],kind='official'));_x['text']=LINES_EN[_x['id']]
if not _nopatch:
    for _k in set(ovr('lines_en.json')['lines'])-{x['id'] for x in names if x['entity_type']=='line' and x['lang']=='en'}:err('lines_en_unknown',_k)
# 같은 사업자(가족)·같은 종류(노면전차·지하철 등) 노선의 이름 머리를 하나로 맞춘다(2회차 결정 U08). 손 표(lines_ja·lines_en)가 「머리 + 생성 이름」 꼴로 바꾼 노선들의
# 공통 머리(名古屋市電·横浜市電·都電·仙台市電·熊本市電·山陽電気軌道·阪神·東急·西鉄)를, 손 표가 없어 머리 없이 남은 같은 가족·종류 노선(笹島線·赤羽線·北仙台線·戸畑線)에도 붙인다.
# 한국어는 생성기가 이미 사업자 머리를 붙인다 (3회차 chubu_3-19·kanto_1-016·tohoku_1-015·kyushu_2-14, 8회차 W1b)
def _unify_prefix(lang_,table_):
    raw_={x['id']:x['text'] for x in aliases if x['entity_type']=='line' and x['lang']==lang_ and x.get('kind')=='official'}
    cur_={x['id']:x for x in names if x['entity_type']=='line' and x['lang']==lang_ and not x.get('line') and not x.get('valid_from') and not x.get('valid_to')}
    grp_=collections.defaultdict(list)
    for l_,v_ in lines.items():grp_[(v_.get('family'),v_.get('type'))].append(l_)
    added=[]
    for (f_,t_),ls_ in sorted(grp_.items(),key=str):
        if t_ not in ('tram','trolley','subway','monorail','agt') or len(ls_)<2:continue
        ps_=[table_[l_][:-len(raw_[l_])] for l_ in ls_ if l_ in table_ and l_ in raw_ and table_[l_].endswith(raw_[l_]) and len(table_[l_])>len(raw_[l_])]
        if not ps_:
            # 손 표가 없는 가족·종류(福島交通 保原線·掛田線·梁川線·飯坂東線): 한국어 이름이 모두 사업자 머리로 시작하면 일본어·영어도 사업자 이름 머리
            op_='o_'+(f_ or '')[1:]
            oj_=next((x['text'] for x in names if x['entity_type']=='operator' and x['id']==op_ and x['lang']==lang_ and not x.get('valid_from')),None)
            ok_=next((x['text'] for x in names if x['entity_type']=='operator' and x['id']==op_ and x['lang']=='ko' and not x.get('valid_from')),None)
            kos_=[next((x['text'] for x in names if x['entity_type']=='line' and x['id']==l_ and x['lang']=='ko' and not x.get('line') and not x.get('valid_from') and not x.get('valid_to')),'') for l_ in ls_]
            if not oj_ or not ok_ or not all(k_.startswith(ok_+' ') for k_ in kos_):continue
            ps_=[re.sub(r'^株式会社|株式会社$','',oj_)+('' if lang_=='ja' else ' ')]
        p_=os.path.commonprefix(ps_)
        if lang_=='en':p_=p_[:p_.rfind(' ')+1] if ' ' in p_ else ''
        if len(p_)<2:continue
        for l_ in ls_:
            x=cur_.get(l_)
            if not x or l_ in table_ or x['text'].startswith(p_.strip()):continue
            if any(y['text']==p_+x['text'] for k2,y in cur_.items() if k2!=l_):continue
            # 영어는 일본어에도 사업자 머리가 있는 노선만 (세 언어 같은 꼴, tohoku_1-031(7))
            if lang_=='en' and l_ not in LINES_JA and not any(a_['entity_type']=='line' and a_['id']==l_ and a_['lang']=='ja' and a_.get('kind')=='official' for a_ in aliases):continue
            aliases.append(dict(entity_type='line',id=l_,lang=lang_,text=x['text'],kind='official'));x['text']=p_+x['text'];added.append((l_,x['text']))
            if lang_=='ja' and x.get('kana') and p_ in PREFIX_KANA:x['kana']=PREFIX_KANA[p_]+x['kana']
    return added
PREFIX_KANA=dict(HT.get('PREFIX_KANA',[]))
_UP={lg:_unify_prefix(lg,tb) for lg,tb in (('ja',LINES_JA),('en',LINES_EN))}
WARN['line_prefix_unified']=[(k,)+tuple(x) for k,v in _UP.items() for x in v]
print('사업자 머리를 맞춘 노선 이름',{k:len(v) for k,v in _UP.items()})
# 노리츠부시 표의 계통 km. 사이트 내부 값이라 공개 데이터에 없고 로컬 후보 폴더에 있을 때만 대조한다
_n=os.path.join(CAND,'n_routes.json')
NROUTE=json.load(open(_n,encoding='utf-8')) if os.path.exists(_n) else {}
for e in edges.values():
    if e['a'] not in nodes or e['b'] not in nodes:err('edge_node',e['id'])
    if e['id'] not in kms:err('edge_no_km',e['id'])
# 칸 사이에 끼우는 노드·합치는 노드 (data/overrides/edge_insert.json, 5번 결정 junction-nodes-rule 2026-11-20).
# insert: 본선 칸(edge) 위의 분기점을 그 칸에 끼운다. 칸을 a–node, node–b 둘로 나누고 노선(seed_line)·전용 계통(route_only)은 그대로,
# km는 선형 위 투영 비율로 나눈다(공식 km가 아니므로 km 추정 표시. 행에 km가 있으면 그 값). 사건(개업·폐지)은 역 사이 경로로 걸리므로 나눈 칸에도 그대로 걸린다.
# merge: 연락선 끝이 역 승강장에서 끝나면(西武 連絡線 御花畑, 近鉄 八木連絡線 八木西口=大和八木) 끝 노드를 그 역 노드로 합친다
EDGE_INSERT=ovr('edge_insert.json')['rows']
_EI_GEO={};EI_EST=set();_MERGE_PT=[]
_geo0={g_['edge']:g_ for g_ in load_geo()}
def _proj_frac(coords,pt):
    """선형 위에서 점에 가장 가까운 자리까지의 길이 비율과 그 자리(좌표 목록을 둘로 나눔)"""
    seg=[];tot=0.0;kx,ky=plane(pt[1])
    for (x1,y1),(x2,y2) in zip(coords,coords[1:]):
        L=math.hypot((x2-x1)*kx,(y2-y1)*ky);seg.append(L);tot+=L
    best=(1e18,0.0,0,(coords[0][0],coords[0][1]))
    acc=0.0
    for i,((x1,y1),(x2,y2)) in enumerate(zip(coords,coords[1:])):
        dx,dy=(x2-x1)*kx,(y2-y1)*ky;L2=dx*dx+dy*dy
        t=0.0 if L2==0 else max(0.0,min(1.0,((pt[0]-x1)*kx*dx+(pt[1]-y1)*ky*dy)/L2))
        px,py=x1+(x2-x1)*t,y1+(y2-y1)*t
        d=math.hypot((pt[0]-px)*kx,(pt[1]-py)*ky)
        if d<best[0]:best=(d,(acc+seg[i]*t)/tot if tot else 0.0,i,(px,py))
        acc+=seg[i]
    return best
for x_ in EDGE_INSERT:
    if x_.get('merge'):
        o_,n_=x_['merge'],x_['into']
        if (o_ not in nodes or n_ not in nodes) and _nopatch:continue
        if o_ not in nodes or n_ not in nodes or not x_.get('why'):err('edge_insert_bad',x_);continue
        for e in edges.values():
            for k_ in ('a','b'):
                if e[k_]==o_:e[k_]=n_;_MERGE_PT.append((e['id'],k_,n_))
        _ends_=set()
        # 합친 노드가 그 계통에서 승객이 서지 않던 노드(분기점·신호장)였으면 합친 뒤에도 그 계통은 그 역에서 서지 않는다(정차는 그 역 노선의 것):
        # 西武秩父鉄道連絡線 끝 御花畑, 近鉄八木連絡線 끝 大和八木(八木西口 승강장). 합치기가 정차 여부를 바꾸면 환승 쌍(西武秩父–御花畑) 등 정차로 읽는 계산이 달라진다
        _ostop_=nodes[o_].get('kind') not in ('signal','junction','pref_boundary','freight')
        for r_ in routes.values():
            if o_ in (r_['from'],r_['to']):
                _ends_.add(r_['id'])
                if not _ostop_:r_.setdefault('nostop',{})[n_]=True
            r_['from']=n_ if r_['from']==o_ else r_['from'];r_['to']=n_ if r_['to']==o_ else r_['to']
        # 그 노드를 끝으로 삼던 계통 이름(「A～B」)의 그 끝 이름도 합친 역 이름으로 바꾼다
        _nm_=lambda i_:{y['lang']:y['text'] for y in names if y['entity_type']=='node' and y['id']==i_ and not y.get('line') and not y.get('valid_from') and not y.get('valid_to')}
        _on_,_nn_=_nm_(o_),_nm_(n_)
        for y in names:
            if y['entity_type']=='route' and y['id'] in _ends_ and y['lang'] in _on_ and y['lang'] in _nn_:y['text']=y['text'].replace(_on_[y['lang']],_nn_[y['lang']])
        del nodes[o_]
        # 사건의 구간 표기(「a..b」)·정차 노드도 합친 노드로 옮긴다
        for ev_ in events:
            if ev_.get('edges'):ev_['edges']=['..'.join(n_ if z_==o_ else z_ for z_ in sp_.split('..')) for sp_ in ev_['edges']]
            if ev_.get('node')==o_:ev_['node']=n_
        names[:]=[y for y in names if not (y['entity_type']=='node' and y['id']==o_)]
        positions[:]=[y for y in positions if y['node']!=o_]
        continue
    n_,eid_=x_['node'],x_['edge']
    if (n_ not in nodes or eid_ not in edges) and _nopatch:continue
    if n_ not in nodes or eid_ not in edges or not x_.get('why'):err('edge_insert_bad',x_);continue
    e_=edges[eid_];g_=_geo0.get(eid_);p_=next((p for p in positions if p['node']==n_ and p.get('lat') is not None),None)
    # 생성 중 첫 컴파일(NORIORI_GEN)에는 선형이 아직 없다. 마지막 컴파일에서 끼운다
    if (not g_ or not p_) and _nopatch:continue
    if not g_ or not p_:err('edge_insert_no_geo',x_);continue
    d_,fr_,i_,(px_,py_)=_proj_frac(g_['coords'],(p_['lon'],p_['lat']))
    if d_>60:err('edge_insert_far',(n_,eid_,round(d_)))
    # 행에 공식 km(a–node)가 있으면 그 값을 쓰고 추정 표시를 하지 않는다
    k_=kms[eid_];ka_=dround(k_*fr_) if x_.get('km') is None else dround(x_['km'])
    new_='e_0966%02d'%(len(_EI_GEO)//2+1)
    if new_ in edges:err('edge_insert_taken',new_);continue
    edges[new_]=dict(e_,id=new_,a=n_,b=e_['b']);e_['b']=n_
    kms[eid_]=ka_;kms[new_]=dround(k_-ka_)
    c_=g_['coords'];_EI_GEO[eid_]=dict(g_,coords=c_[:i_+1]+[[px_,py_]]);_EI_GEO[new_]=dict(g_,edge=new_,coords=[[px_,py_]]+c_[i_+1:])
    if x_.get('km') is None:EI_EST.add(n_)
print('칸에 끼운 노드',len(_EI_GEO)//2,'합친 노드',sum(1 for x_ in EDGE_INSERT if x_.get('merge')))
# 합친 노드로 끝이 옮겨 간 칸은 선형 끝을 그 역 점까지 잇는다(西武 連絡線 끝 → 御花畑 역 점)
_pos_mg={p_['node']:(p_['lon'],p_['lat']) for p_ in positions if p_.get('lat') is not None}
for e_,k_,n_ in _MERGE_PT:
    g_=_EI_GEO.get(e_) or _geo0.get(e_)
    if not g_ or n_ not in _pos_mg:continue
    pt_=list(_pos_mg[n_]);c_=g_['coords']
    _EI_GEO[e_]=dict(g_,coords=([pt_]+c_) if k_=='a' else (c_+[pt_]))
_load_geo_ei=load_geo
def load_geo():
    return [_EI_GEO.get(x['edge'],x) for x in _load_geo_ei()]+[v for k,v in _EI_GEO.items() if k not in _geo0]
# 나뉜 역 (data/overrides/split_period.json, 사용자 결정 2026-11-16, 11회차 S1): 한 역이 나중에 둘로 나뉘면 나뉘기 전 기간은 한 노드다.
# 행 {a: 그 기간의 역(같이 쓰던 노드), b: 나뉜 뒤의 역, from: 한 역이 된 날(없으면 처음부터), to: 나뉜 날}. [from, to) 동안 b에 서던 계통은 a에 선다.
# b가 서는 노선의 선로(seed) 그래프에 a가 없으면 a를 그 노선 선로에 넣는다: b가 끝이면 a–b 칸을 끝에 붙이고(계통 끝을 a로),
# b가 중간이면 a 쪽 이웃 칸의 b 끝을 a로 바꾸고 a–b 칸을 넣는다. 넣는 a–b 칸은 같은 km 점(0 km)이다: 나뉘기 전 그 노선의 공식 km는
# 하나의 역 자리였고 두 승강장 사이 거리는 営業キロ에 없다. 칸 기간·소속은 사건 처리 뒤 이웃 칸의 행을 [from, to)로 잘라 옮긴다.
# 정차는 아래(역 이전 다음)에서 b의 [from, to)를 a로 옮긴다. a가 이미 그 노선 선로에 있으면(丹波橋 옛 경로 계통) 칸은 넣지 않고 정차만 옮긴다
_SPLITP=ovr('split_period.json')
SPLITP_EDGE={}   # 넣은 a–b 칸 -> (행 번호, 이웃 칸)
SPLITP_ROUTE={}  # 계통 끝을 a로 바꾼 계통 -> 행 번호
_SPLITP_GEO=[]
_pos0={p_['node']:p_ for p_ in positions}
def _d_sp(x_,y_):
    p_,q_=_pos0.get(x_),_pos0.get(y_)
    if not p_ or not q_ or p_.get('lat') is None or q_.get('lat') is None:return 1e9
    return dist_m(p_['lat'],p_['lon'],q_['lat'],q_['lon'])
_spn=0
for i_,x_ in enumerate(_SPLITP):
    a_,b_=x_['a'],x_['b']
    # 같은 꼴 후보(감사 K190)를 보고 한 역이 나뉜 것이 아니라고 판정한 쌍(normal: 사유)은 감사 목록에서만 뺀다
    if x_.get('normal'):continue
    # 보정 행(source_patch)으로 더한 노드(京津三条)는 보정을 얹지 않는 생성 중 컴파일에 없다
    if (a_ not in nodes or b_ not in nodes) and _nopatch:continue
    if a_ not in nodes or b_ not in nodes or not x_.get('to') or not x_.get('why'):err('split_period_bad',(a_,b_));continue
    sl_={e['seed_line'] for e in edges.values() if b_ in (e['a'],e['b']) and e.get('seed_line') and not e.get('alt') and not e.get('route_only')}
    for l_ in sorted(sl_):
        se_=[e for e in edges.values() if e.get('seed_line')==l_ and not e.get('alt')]
        if any(a_ in (e['a'],e['b']) for e in se_):continue
        nb_=[e for e in se_ if b_ in (e['a'],e['b']) and not e.get('route_only')]
        if not nb_:continue
        _spn+=1;eid_='e_0963%02d'%_spn
        if eid_ in edges:err('split_period_edge_taken',eid_);continue
        if len(nb_)==1:
            src_=nb_[0]
            for r_ in routes.values():
                if r_['line']==l_ and b_ in (r_['from'],r_['to']):
                    r_['from']=a_ if r_['from']==b_ else r_['from'];r_['to']=a_ if r_['to']==b_ else r_['to'];SPLITP_ROUTE[r_['id']]=i_
        else:
            # a 쪽 이웃: 그 칸의 먼 끝이 b보다 a에 가까운 칸
            _far_=lambda e:e['b'] if e['a']==b_ else e['a']
            src_=min(nb_,key=lambda e:_d_sp(_far_(e),a_)-_d_sp(_far_(e),b_))
            for k_ in ('a','b'):
                if src_[k_]==b_:src_[k_]=a_
        edges[eid_]=dict(id=eid_,a=a_,b=b_,seed_line=l_);kms[eid_]=0.0
        SPLITP_EDGE[eid_]=(i_,src_['id'],len(nb_)>1)
        if a_ in _pos0 and b_ in _pos0:_SPLITP_GEO.append(dict(edge=eid_,source='split_period',coords=[[_pos0[a_]['lon'],_pos0[a_]['lat']],[_pos0[b_]['lon'],_pos0[b_]['lat']]]))
print('나뉜 역 기간 칸',len(SPLITP_EDGE),sorted((k_,)+v_[1:] for k_,v_ in SPLITP_EDGE.items()))
# 넣은 칸의 선형은 두 노드 좌표를 잇는 직선이다(같은 km 점, 생성 선형이 있으면 그것)
_load_geo0=load_geo
def load_geo():
    g_=_load_geo0();have_={x['edge'] for x in g_}
    return g_+[x for x in _SPLITP_GEO if x['edge'] not in have_]

adj=collections.defaultdict(list)
for e in edges.values():
    adj[e['a']].append(e);adj[e['b']].append(e)
def other(e,n):return e['b'] if e['a']==n else e['a']

def key(ev):
    lo,hi=lohi(ev.get('date'))
    # 날짜가 불확실한 재개(1953-XX-XX)는 그 범위의 끝으로 정렬한다. 하한으로 두면 같은 해의 휴지보다 먼저 와서 휴지가 폐지까지 이어진다
    if ev['type']=='resume' and lo!=hi:lo=hi
    return (lo or '0000-00-00',{'open':0,'transfer':1,'close':2}.get(ev['type'],3))
events.sort(key=key)
NOOP=collections.defaultdict(list)  # 효과 없는 휴지·재개 (DB 감사 D1)

attr=[]     # 집계 멤버십
active=collections.defaultdict(list)  # edge -> 살아 있는 attr
life=[]     # edge_life
live={}     # edge -> 현재 life row
stopev=collections.defaultdict(list)  # (route,node) -> 사건
carryseq=[0];lineseq=[0];hidseq=[0,0]
def newc():
    carryseq[0]+=1;return f'c{carryseq[0]}'
def newl():
    lineseq[0]+=1;return f'lg{lineseq[0]}'
# 국철·JR 사업자인가는 사업자 분류 하나로 본다(東海交通事業은 ID가 o_jr_로 시작해도 사철이다) (8회차 2026-12-01)
def is_jr(o):return (ops.get(o) or {}).get('category')=='jr'

def scope_edges(line,route=None,mode='seed',alt=None):
    S=[]
    owned=bool(route and routes.get(route,{}).get('owned'))
    also=set(routes.get(route,{}).get('also',[])) if route else set()
    for e in edges.values():
        if alt!=e.get('alt'):continue
        ro=e.get('route_only')
        if route:
            # also는 다른 계통 전용 칸(옛 선형 계통의 칸)도 빌려 쓸 수 있다 (信越本線 新潟(旧)–関屋가 越後線 옛 선로 칸을 지남, 2번안 2026-11-23)
            if ro!=route and not (e['id'] in also or (ro is None and not owned)):continue
        elif ro:continue
        if mode=='seed':
            if e.get('seed_line')==line:S.append(e)
        else:
            if any(a['line']==line for a in []) or any(a['line_id']==line for a in active[e['id']]):S.append(e)
    return S

def path(a,b,S):
    if a==b:return []
    g=collections.defaultdict(list)
    for e in S:g[e['a']].append(e);g[e['b']].append(e)
    pq=[(0,a)];best={a:0};prev={}
    while pq:
        d,n=heapq.heappop(pq)
        if n==b:break
        if d>best.get(n,1e12):continue
        for e in g[n]:
            m=other(e,n);nd=d+kms.get(e['id'],0)+1e-4
            if nd<best.get(m,1e12):best[m]=nd;prev[m]=(n,e);heapq.heappush(pq,(nd,m))
    if b not in prev:return None
    o=[];n=b
    while n!=a:
        p,e=prev[n];o.append(e['id']);n=p
    return o[::-1]

_cache={}
# 구간 시작일 표(edge_dates.json, 아래 「구간 시작일」)가 사건 재생 뒤에 시작을 늦추는 칸. 재생 중에는 노선 개업과 함께 이미 열린 것으로 보여,
# 그 시작일 앞의 운휴·재개 범위가 같은 두 역 사이 옛 선로 대신 아직 없던 새 선로를 골랐다(近鉄志摩線 1969-12-10 휴지가 1993 青峰トンネル 새 선 白木–五知를
# 지나 옛 선로 칸에 운휴 행이 없던 것, 10회차 조사 4차 I075). 운휴·재개 범위는 그날 이미 시작한 칸으로만 찾는다
_EDLATE={}
for k_,v_ in ovr('edge_dates.json').items():
    x_=set(k_.split('|'))
    for e_ in edges.values():
        if {e_['a'],e_['b']}==x_ and not e_.get('alt') and not e_.get('route_only'):_EDLATE[e_['id']]=v_
def resolve(ev,specs,line,mode):
    out=[]
    for sp in specs:
        if sp in edges:out.append(sp);continue
        m=re.match(r'^(n_[^.@]+)\.\.(n_[^.@]+)(?:@(\w+))?$',sp)
        if not m:err('bad_range',sp);continue
        a,b,alt=m.groups()
        sl_=ev.get('_scope_line') or line if mode=='seed' else line
        k=(sl_,ev.get('route'),mode,alt)
        S=scope_edges(sl_,ev.get('route'),mode,alt) if mode=='member' else _cache.setdefault(k,scope_edges(sl_,ev.get('route'),mode,alt))
        _late=(lambda e_:(lohi(_EDLATE[e_['id']])[0] or '0000')>(lohi(ev['date'])[1] or '9999')) if ev.get('type') in ('suspend','resume') and ev.get('date') else (lambda e_:False)
        S0=S;S=[e_ for e_ in S if not (e_['id'] in _EDLATE and _late(e_))]
        p=path(a,b,S)
        if p is None and not ev.get('route'):
            # 지선 계통 전용 선로(route_only)는 계통을 적지 않으면 빠진다. 그 노선 모든 계통의 선로를 합쳐 찾는다
            # (鶴見線 大川支線, 菊池線 옛 선로처럼 두 계통에 걸친 구간). 그날 노선에 속한 선로만 들어 있어 그날의 경로가 나온다
            U={e['id']:e for r_,v_ in routes.items() if v_['line']==line for e in scope_edges(line,r_,mode,alt) if not (e['id'] in _EDLATE and _late(e))}
            p=path(a,b,list(U.values()))
        # 그날 시작한 칸만으로 길이 없으면(운휴 중 새 선로로 이어받은 富山港線 2006: 범위 끝이 새 선로 위) 전처럼 모든 칸으로 찾는다
        if p is None and S0 is not S:
            p=path(a,b,S0)
            if p is None and not ev.get('route'):p=path(a,b,list({e['id']:e for r_,v_ in routes.items() if v_['line']==line for e in scope_edges(line,r_,mode,alt)}.values()))
        if p is None:
            err('range_unresolved',{'ev':ev.get('type'),'date':ev.get('date'),'spec':sp,'line':line});continue
        out+=p
    return out

def start(eid,line,op,date,lineage=None,carry=None,cls=None):
    l=lines[line]
    # 분모 밖 계통(화물·연결선을 모선의 지선으로 둔 것)의 전용 칸은 노선이 normal이어도 분모 밖이다
    ro=(edges.get(eid) or {}).get('route_only')
    if not cls and ro and (routes.get(ro) or {}).get('extra'):cls='extra'
    cls=cls or {'extra':'extra','hidden':'hidden'}.get(l.get('rule_class'),'normal')
    # 숨은 화물선(hidden)은 분모 단위가 없다. 계보·이관 묶음 번호를 따로 매겨 다른 칸의 번호(분모 단위 열쇠)가 밀리지 않게 한다 (9회차 F)
    if cls=='hidden':
        if not lineage:hidseq[0]+=1;lineage=f'lh{hidseq[0]}'
        if not carry:hidseq[1]+=1;carry=f'ch{hidseq[1]}'
    a=dict(edge_id=eid,line_id=line,operator_id=op,lineage_id=lineage or newl(),carryover_group=carry or newc(),denominator_class=cls,valid_from=date,valid_to='ongoing')
    attr.append(a);active[eid].append(a);return a
def stop(a,date):
    a['valid_to']=date
    if a in active[a['edge_id']]:active[a['edge_id']].remove(a)
def life_open(eid,date):
    if eid in live:return
    r=dict(edge_id=eid,valid_from=date,valid_to='ongoing',status='open',last_service=None,legal_abolition=None,close_reason=None)
    life.append(r);live[eid]=r
def life_close(eid,date,ev):
    r=live.pop(eid,None)
    if r:
        r['valid_to']=date;r['last_service']=ev.get('last_service');r['legal_abolition']=ev.get('legal_abolition') or (None if ev.get('reason')=='no_regular_service' else ev.get('date'));r['close_reason']=ev.get('reason','abolished')
        # 옛 선로를 닫는 사건에 새 선로와 함께 쓴 기간의 근거(overlap)가 있으면 남긴다: 병용(近鉄 丹波橋 1967~1968 두 경로 併用)·과도기(이설 전환 며칠).
        # {from: 새 선로 영업 시작, kind: 병용|과도기|방향별, why, evidence}. 방향별은 새 선로가 열린 뒤 한 방향만 옛 선로에 남은 기간(豊橋 東田本線 神明–市役所前 1950-07-15~1951-10-30 上り만).
        # 이설 이중 영업 검사(audit_db K19)가 이 기간을 허용한다 (2회차 종합 K19)
        if ev.get('overlap'):
            ov_=ev['overlap']
            if not isinstance(ov_,dict) or not ov_.get('from') or not ov_.get('why') or ov_.get('kind') not in ('병용','과도기','방향별'):err('overlap_bad',(eid,ov_))
            else:r['overlap']=ov_
# 개업 사업자의 소급(위 「개업 사건의 사업자 규칙」): _OEV는 개업 사건이 만든 집계 행 → 그 사건, _OEVA는 사건 → 그 사건이 만든 집계 행.
# 이관이 칸 x를 넘길 때 그 칸의 from 노선 행이 아직 어떤 이관도 만나지 않은 개업 사건의 것이면 그 사건이 정해진다(_OEVSET):
# from 사업자와 다르면 그 사건과 사건이 만든 집계 행 전부의 사업자를 from으로 바꾼다. 손 행·손으로 더한 개업은 바꾸지 않고 규칙 값만 남긴다(쓰임 판정)
_OEV={};_OEVA=collections.defaultdict(list);_OEVSET={};_RETRO=[]
def _retro_open(x,fr,d):
    for a in [a for a in active[x] if a['line_id']==fr['line']]:
        ev_=_OEV.get(id(a))
        if ev_ is None or id(ev_) in _OEVSET:continue
        _OEVSET[id(ev_)]=fr['operator']
        if ev_.get('operator')==fr['operator'] or id(ev_) in _EFOP or id(ev_) in _EFNEW:continue
        if _nopatch and fr['operator'] not in ops:continue
        if is_jr(ev_.get('operator'))!=is_jr(fr['operator']):err('open_operator_retro_jr',(ev_.get('line'),ev_.get('date'),ev_.get('operator'),fr['operator']))
        _RETRO.append((ev_.get('line'),ev_.get('date'),ev_.get('operator'),fr['operator'],d))
        ev_['operator']=fr['operator']
        for b in _OEVA[id(ev_)]:b['operator_id']=fr['operator']
for ev in events:
    t=ev['type'];d=ev.get('date')
    if t=='open':
        es=resolve(ev,ev['edges'],ev['line'],'seed')
        prev=None
        if ev.get('continues'):
            prev=ev['continues']
        for x in es:
            lin=None;car=None
            # 같은 노선이 닫혔던 칸을 다시 열면(같은 노선의 부활: 鹿島臨港線 1983 여객 폐지 → 2005 하루 臨時) continues를 적지 않아도 같은 계보다(DESIGN §2.8 E 「같은 노선의 부활은 값을 유지」).
            # 계보가 둘로 갈리면 역대 분모에 같은 칸이 두 번 들어간다 (9회차 S)
            if not prev and not active[x] and any(a['edge_id']==x and a['line_id']==ev['line'] for a in attr):prev_=ev['line']
            else:prev_=prev
            if prev_:
                old=[a for a in attr if a['edge_id']==x and a['line_id']==prev_]
                if old:
                    lin=old[-1]['lineage_id']
                    po=ops.get(old[-1]['operator_id'],{}).get('category');no=ops.get(ev['operator'],{}).get('category')
                    car=None if (po=='jr' and no!='jr') else old[-1]['carryover_group']
            a_=start(x,ev['line'],ev['operator'],d,lin,car,ev.get('class'))
            _OEV[id(a_)]=ev;_OEVA[id(ev)].append(a_)
            life_open(x,d)
    elif t=='close':
        es=resolve(ev,ev['edges'],ev['line'],'member')
        vt=ev.get('valid_to') or d
        for x in es:
            for a in [a for a in active[x] if a['line_id']==ev['line']]:stop(a,vt)
            if not active[x]:life_close(x,vt,ev)
    elif t=='transfer':
        fr=ev.get('from');to=ev.get('to')
        line=(fr or {}).get('line') or ev.get('within')
        es=resolve(ev,ev['edges'],line,'member')
        for x in es:
            old=None
            if fr:
                _retro_open(x,fr,d)
                for a in [a for a in active[x] if a['line_id']==fr['line'] and a['operator_id']==fr['operator']]:
                    old=a;stop(a,d)
                if not old:err('transfer_no_from',{'edge':x,'from':fr,'date':d})
            if to:
                if old:
                    po=ops[old['operator_id']].get('category');no=ops[to['operator']].get('category')
                    car=newc() if (po=='jr' and no!='jr') else old['carryover_group']
                    # 제2종 면허로 회사마다 분모에 드는 이관(神戸高速線 1988-04-01)은 사건이 등급을 정한다 (docs/research/licensee-era-2026-11-30.md)
                    start(x,to['line'],to['operator'],d,old['lineage_id'],car,ev.get('class') or old['denominator_class'])
                else:
                    start(x,to['line'],to['operator'],d,None,None,ev.get('class'))
                life_open(x,d)
            elif not active[x]:
                life_close(x,d,ev)
    elif t=='suspend':
        for x in resolve(ev,ev['edges'],ev['line'],'member'):
            r=live.get(x)
            # 공용 선로 칸(SHARED_TRACK)은 노선마다 같은 날 운휴 사건을 낸다. 같은 날 이미 운휴로 바뀐 칸은 같은 사건이다
            if r and r['status']=='suspended' and r['valid_from']==d:continue
            if r and r['status']=='suspended':NOOP['suspend'].append((x,d))
            # 연 날 바로 운휴면(梅田貨物線 吹田貨物ターミナル–新大阪: 여객 영업 없음) 길이 0 행을 남기지 않고 그 행을 운휴로 바꾼다
            if r and r['valid_from']==d:r['status']='suspended';r['_short_ok']=ev.get('short_ok');r['_ef']=ev.get('_ef');continue
            if r:r['valid_to']=d;live[x]=dict(r,valid_from=d,valid_to='ongoing',status='suspended',_short_ok=ev.get('short_ok'),_ef=ev.get('_ef'));life.append(live[x])
    elif t=='planned_close':
        # 확정된 미래 폐지일 (사용자 결정 2026-11-07). 오늘 상태는 그대로 두고 지금 수명 행에 법적 폐지 예정일만 적는다
        if d<=AS_OF:err('planned_close_past',ev)
        for x in resolve(ev,ev['edges'],ev['line'],'member'):
            r=live.get(x)
            if r:r['legal_abolition']=d
            else:err('planned_close_not_live',(x,d))
    elif t=='resume':
        for x in resolve(ev,ev['edges'],ev['line'],'member'):
            r=live.get(x)
            if r and r['status']=='open' and r['valid_from']==d:continue
            if r and r['status']!='suspended':NOOP['resume'].append((x,d))
            if r and r['valid_from']==d:r['status']='open';continue
            if r:r['valid_to']=d;live[x]=dict(r,valid_from=d,valid_to='ongoing',status='open');life.append(live[x])
    elif t in('open_stop','close_stop'):
        stopev[(ev['route'],ev['node'])].append(ev)
    else:err('unknown_event',t)
WARN['open_operator_retro']=_RETRO
print('개업 사건의 사업자를 칸을 처음 넘기는 이관의 from으로 소급',len(_RETRO))
# 손 행의 쓰임 판정(위 규칙): 손 행이 없었다면 낼 값(소급 값 > 노선 단위 값 > 원본 값)과 같으면 쓰이지 않는 행이다
for _e in events:
    if id(_e) not in _EFOP or _nopatch:continue
    _pre,_row,_oth=_EFOP[id(_e)];_rv=_OEVSET.get(id(_e)) or _EFOPRULE.get(id(_e))
    if _row['set']['operator']==(_rv or _pre):err('events_fix_unused' if not _rv and not _oth else 'events_fix_operator_rule',_row['why'][:80])
# 같은 노선 안에서 사업자만 바뀌는 이관(사명 변경·합병: 京阪神急行電鉄→阪急電鉄 1973, 三重交通→三重電気鉄道→近鉄)은 그날 그 노선을 옛 사업자로 영업하던 칸 전부에 미친다.
# 표의 구간 범위가 뒤에 닫힌 끝 칸(今津–今津（旧）, 西桑名（旧）–西桑名)을 빠뜨려 옛 사업자로 남은 행을 그날에서 갈라 새 사업자로 잇는다.
# 그날 그 노선의 옛 사업자 이관이 모두 한 사업자로 갈 때만 (국철→JR 여러 회사처럼 갈래가 나뉘면 손대지 않음) (3회차 kinki_1-15·kinki_1-19, 8회차 W1b)
_XT=collections.defaultdict(set)
for ev in events:
    if ev['type']=='transfer' and ev.get('from') and ev.get('to') and ev['from'].get('line')==ev['to'].get('line') and ev['from'].get('operator')!=ev['to'].get('operator'):
        _XT[(ev['from']['line'],ev['date'],ev['from']['operator'])].add(ev['to']['operator'])
        # 구간만 넘긴 양도(立山開発鉄道 小見–粟巣野)는 나머지 칸이 그대로 옛 사업자다
        if ev.get('section_only'):_XT[(ev['from']['line'],ev['date'],ev['from']['operator'])].add('section_only')
_xtn=[]
for (l_,d_,fo_),tos_ in sorted(_XT.items()):
    if len(tos_)!=1 or not re.fullmatch(r'\d{4}-\d\d-\d\d',d_ or ''):continue
    to_=next(iter(tos_))
    for a in [a for a in attr if a['line_id']==l_ and a['operator_id']==fo_]:
        lo_=lohi(a['valid_from'])[1] or '0000';hi_=(lohi(a['valid_to'])[0] or '9999-12-31') if a['valid_to'] not in (None,'ongoing') else '9999-12-31'
        if lo_<d_<hi_:
            po=ops.get(fo_,{}).get('category');no=ops.get(to_,{}).get('category')
            b=dict(a,operator_id=to_,valid_from=d_,carryover_group=newc() if (po=='jr' and no!='jr') else a['carryover_group'])
            a['valid_to']=d_;attr.append(b);_xtn.append((l_,a['edge_id'],d_,fo_,to_))
WARN['transfer_whole_line']=_xtn
print('같은 노선 사업자 바뀜을 빠진 칸에도 적용',len(_xtn))
# 운휴 수록 기준 (DESIGN §17 「운휴 수록 기준」, 2회차 종합 K35): 30일 넘게 온종일 닫힌 운휴만 넣는다. 30일이 안 돼 재개한 운휴는
# 앞뒤 영업 행과 합쳐 없애고 build/report.json warnings short_suspension_dropped에 남긴다. 재개 없이 폐지·이관으로 끝난 운휴는 영업의 끝이라 그대로 둔다.
# 짧아도 남길 운휴(규칙 밖 사실)는 suspend 사건에 short_ok(사유)를 적는다
import datetime as _dt0
def _days(f,t):
    try:return (_dt0.date.fromisoformat(t)-_dt0.date.fromisoformat(f)).days
    except (TypeError,ValueError):return None
# 임시 운행만 있는 계통(정식 여객 영업 없이 단체·임시 열차만 다님, 新金線·田端貨物線 등)의 운행 토막.
# 계통 사건(open·resume ~ suspend·close)으로 여객 토막을 만들고, 토막이 하나 이상이며 모두 7일 이하면 임시 운행만 있는 계통이다.
# 정기 운행 기간이 있던 계통(高島線 1920–1960, 北小金支線 2003–2014)은 긴 토막이 있어 들지 않는다. 끝이 열린 토막(영업 중)도 들지 않는다.
# 앱은 탭 「임시」 표시·운행일 칩·운행 없는 날의 흐린 그림에 쓴다 (사용자 결정 2026-11-19). valid_to는 다음 날(끝 제외)
def _temp_windows():
    import datetime as _dt
    by_=collections.defaultdict(list)
    for ev_ in events:
        if ev_.get('route') and ev_['type'] in ('open','close','suspend','resume'):by_[ev_['route']].append((ev_['date'],ev_['type']))
    out_=[]
    for r_,evs_ in by_.items():
        if r_ not in routes or not all(re.fullmatch(r'\d{4}-\d\d-\d\d',d_) for d_,_ in evs_):continue
        win_,cur_=[],None
        for d_,k_ in sorted(evs_,key=lambda x:(x[0],x[1] in ('suspend','close'))):
            if k_ in ('open','resume'):cur_=cur_ or d_
            elif cur_:win_.append((cur_,d_));cur_=None
        if cur_ or not win_:continue
        if all((_dt.date.fromisoformat(b_)-_dt.date.fromisoformat(a_)).days<=7 for a_,b_ in win_):
            out_+=[(r_,a_,b_) for a_,b_ in win_]
    return out_
# 임시 운행만 있는 계통의 짧은 불통 행은 운행일 사이의 틈이다. 수명 행에서는 아래 규칙대로 지워지지만 사건은 운행 토막(route_temp_window)을 가른다:
# 쓰이는 행이라 suspended_short로 멈추지 않는다 (新金線 2022-02-21~23: 団体 열차 02-20·02-23 사이, 10회차 결정 3-8b로 official_lines.json susp에서 옮김)
_TEMPR={r_ for r_,_,_ in _temp_windows()}
_EF_TEMP={ev_['_ef'] for ev_ in events if ev_.get('_ef') and ev_.get('route') in _TEMPR}
_lby=collections.defaultdict(list)
for r_ in life:_lby[r_['edge_id']].append(r_)
_drop=set()
for e_,v_ in _lby.items():
    i_=0
    while i_<len(v_)-1:
        r_,n_=v_[i_],v_[i_+1]
        d_=_days(r_['valid_from'],r_['valid_to']) if r_['status']=='suspended' and n_['status']=='open' and n_['valid_from']==r_['valid_to'] else None
        if d_ is None or d_>=30 or r_.get('_short_ok'):i_+=1;continue
        p_=v_[i_-1] if i_>0 and v_[i_-1]['status']=='open' and v_[i_-1]['valid_to']==r_['valid_from'] else None
        keep_=p_ or r_
        WARN['short_suspension_dropped'].append((e_,r_['valid_from'],r_['valid_to'],d_))
        # 불통 기간 표(suspended.json)의 행이 30일 규칙에 지워지면 그 행은 결과에 닿지 않는다: 행을 지우거나, 남길 운휴면 short_ok(사유)를 적는다
        if r_.get('_ef') and r_['_ef'] not in _EF_TEMP:err('suspended_short',(e_,r_['valid_from'],r_['valid_to'],d_,r_['_ef']))
        keep_.update(status='open',valid_to=n_['valid_to'],last_service=n_['last_service'],legal_abolition=n_['legal_abolition'],close_reason=n_['close_reason'])
        gone_=[n_]+([r_] if p_ else [])
        _drop|={id(x_) for x_ in gone_}
        for x_ in gone_:v_.remove(x_)
        if any(live.get(e_) is x_ for x_ in gone_):live[e_]=keep_
        i_=max(i_-1,0)
life=[r_ for r_ in life if id(r_) not in _drop]
for r_ in life:r_.pop('_short_ok',None);r_.pop('_ef',None)
print('30일 안에 재개해 지운 운휴',len(WARN['short_suspension_dropped']),sorted({(x[1],x[2]) for x in WARN['short_suspension_dropped']}))
# 운행을 다시 시작하지 않고 끝난 휴지 (DESIGN §2.2, 사용자 결정 122, 2026-11-12). 운휴(suspended) 뒤 재개 없이 닫힌 칸은 마지막 운행 다음 날(운휴 시작)로
# 소급해 닫는다: 영업 행 끝 = 운휴 시작, last_service = 그 전날(이미 있으면 둠), legal_abolition = 원래 닫힌 날(이미 있으면 둠).
# 폐지 사유 abolished는 no_regular_service로 바꾸고 brt·relocated는 그대로 둔다. 그 기간의 노선 소속 행(edge_attr)도 운휴 시작에서 끝낸다.
# 법적 폐지일이 닫힌 날보다 늦은 abolished도 no_regular_service다(생성기·n05_fix·old_history의 close 행 휴지 시작·법적 폐지 값이 이 길로 온다)
_lby=collections.defaultdict(list)
for r_ in life:_lby[r_['edge_id']].append(r_)
_attr_by=collections.defaultdict(list)
for a_ in attr:_attr_by[a_['edge_id']].append(a_)
_s2c=[];_drop=set();_adrop=set();_reloc_keep=[]
# 운휴 중 이설해 계승한 칸(常磐線 駒ヶ嶺–浜吉田 2011→2016): 폐지 사유가 이설이고, 칸 끝 노드의 이전처 새 역이 그 칸이 닫힌 날(법적 폐지일)에 열렸으면
# 당기지 않고 운휴로 남긴다. 옛 역은 새 역 개업 전날까지 운휴로 보이고 기록은 마지막 운행일까지만이다 (설계 audit9-relocation-during-suspension-design.md, 사용자 결정 2026-11-24)
# 일반 규칙 (9회차, 설계 audit9-relocation-during-suspension-design.md): 닫는 사건의 사유는 묻지 않는다. 이전 쌍(옛 O → 새 N, 이전일 d)에서 O에 닿는 칸이
#   ① 운휴 행으로 d에 닫혔거나(가), s에 바로 닫혔지만 법적 폐지일이 d이거나 N에 닿는 같은 노선 칸이 [s, d) 운휴였다가 d에 다시 열렸고(나: 羽田空港 1991·夕張 1990, 아래에서 운휴 행을 만들어 준다)
#   ② 칸의 다른 끝이 이전 뒤에도 살아 있으면(N, 같은 날 옮긴 다른 옛 노드, d에 영업 중인 칸이 닿는 노드) 계승된 칸이라 d까지 운휴로 남긴다(사유 relocated).
# ②를 못 채운 칸(西日野（旧）–清水橋: 폐지 구간)은 계승이 아니라 그대로 당긴다. ①이 없는 틈(楓 1981-07-01~10-01)은 moved.json 행의 gap에 사유를 적고 감사 K221이 본다
_MOVED_ON=collections.defaultdict(set);_MOVED_TO=collections.defaultdict(set)
for mv_ in ovr('moved.json'):_MOVED_ON[mv_['old']].add(mv_['date']);_MOVED_TO[(mv_['old'],mv_['date'])].add(mv_['new'])
_inc_e=collections.defaultdict(list)
for e_ in edges.values():_inc_e[e_['a']].append(e_['id']);_inc_e[e_['b']].append(e_['id'])
def _alive_on(n_,d_,skip_):
    """그 노드에 닿는 다른 칸 가운데 d_에 영업 중인 것이 있는가"""
    for x_ in _inc_e.get(n_,()):
        if x_==skip_:continue
        for r_ in _lby.get(x_,()):
            if r_['status']=='open' and (lohi(r_['valid_from'])[0] or '0000')<=d_ and (r_['valid_to'] in (None,'ongoing') or (lohi(r_['valid_to'])[1] or '9999')>d_):return True
    return False
def _reloc_other_ok(e_,o_,d_):
    ed_=edges[e_];x_=ed_['b'] if ed_['a']==o_ else ed_['a']
    return x_ in _MOVED_TO.get((o_,d_),()) or d_ in _MOVED_ON.get(x_,()) or _alive_on(x_,d_,e_)
def _reloc_successor(e_,z_):
    if z_['valid_to'] in (None,'ongoing'):return False
    c0_=lohi(z_['valid_to'])[0]
    ed_=edges.get(e_)
    return bool(ed_ and c0_) and any(c0_ in _MOVED_ON.get(n_,()) and _reloc_other_ok(e_,n_,c0_) for n_ in (ed_['a'],ed_['b']))
_reloc_made=[]
_iso=re.compile(r'\d{4}-\d\d-\d\d')
for (o_,d_),ns_ in sorted(_MOVED_TO.items()):
    if not _iso.fullmatch(d_ or '') or o_ not in nodes:continue
    for e_ in _inc_e.get(o_,()):
        v_=_lby.get(e_) or []
        z_=v_[-1] if v_ else None
        if not z_ or z_['status']!='open' or z_['valid_to'] in (None,'ongoing') or not _iso.fullmatch(z_['valid_to']) or not z_['valid_to']<d_:continue
        s_=z_['valid_to'];ln_={a_['line_id'] for a_ in _attr_by[e_]}
        if not _reloc_other_ok(e_,o_,d_):continue
        # s에 닫히면서 법적 폐지일이 d로 적힌 칸(京急 (初代)羽田空港 1991-01-16 휴지 → 1993-04-01 폐지)도 그 사이가 운휴다
        ok_=z_.get('legal_abolition')==d_
        for n_ in sorted(ns_):
            for f_ in _inc_e.get(n_,()):
                w_=_lby.get(f_) or []
                if f_==e_ or not ln_&{a_['line_id'] for a_ in _attr_by[f_]}:continue
                ok_=ok_ or any(r_['status']=='suspended' and r_['valid_from']==s_ and r_['valid_to']==d_ and q_['status']=='open' and q_['valid_from']==d_ for r_,q_ in zip(w_,w_[1:]))
        if not ok_:continue
        q_=dict(z_,valid_from=s_,valid_to=d_,status='suspended',last_service=z_.get('last_service') or (_dt0.date.fromisoformat(s_)-_dt0.timedelta(days=1)).isoformat(),legal_abolition=d_,close_reason='relocated')
        z_.update(last_service=None,legal_abolition=None,close_reason=None)
        v_.append(q_);life.append(q_)
        if live.get(e_) is z_:live[e_]=q_
        for a_ in _attr_by[e_]:
            if a_['valid_to']==s_:a_['valid_to']=d_
        _reloc_made.append((e_,s_,d_))
for e_,v_ in _lby.items():
  # 행은 사건 순서(시간 순)로 붙어 있다. 날짜를 모르는 재개 행(山鹿温泉鉄道 1953)이 있어 날짜로 다시 정렬하지 않는다.
  # 마지막 행만이 아니라 중간의 「운휴 → 닫힘」 행도 같은 규칙이다: 폐지 뒤 같은 칸이 다시 열린 꼴(八栗ケーブル: 1944 휴지 → 1960 폐지 → 1964 재개업)은
  # 닫힌 운휴 행 뒤에 새 영업 행이 있다. 그 운휴 기간 안의 소속 행만 당기고, 다시 연 뒤의 행은 그대로 둔다 (9회차 S)
  for zi_ in range(len(v_)):
    z_=v_[zi_]
    # 지금 운휴 중인데 폐지일이 정해진 칸(planned_close: 津軽線 蟹田–三厩 2022-08-04 운휴, 2027-04-01 폐지)도 공식 폐지일이 정해졌으므로 같은 규칙이다
    planned_=zi_==len(v_)-1 and z_['status']=='suspended' and z_['valid_to'] in (None,'ongoing') and z_.get('legal_abolition')
    if not planned_ and (z_['status']!='suspended' or z_['valid_to'] in (None,'ongoing') or not z_.get('close_reason')):continue
    if not planned_ and _reloc_successor(e_,z_):
        _reloc_keep.append((e_,z_['valid_from'],z_['valid_to']))
        z_['close_reason']='relocated'
        if not z_.get('legal_abolition'):z_['legal_abolition']=z_['valid_to']
        if not z_.get('last_service') and _iso.fullmatch(z_['valid_from'] or ''):z_['last_service']=(_dt0.date.fromisoformat(z_['valid_from'])-_dt0.timedelta(days=1)).isoformat()
        continue
    s_,c_=z_['valid_from'],(z_['legal_abolition'] if planned_ else z_['valid_to'])
    # 앞에 영업 행이 있어야 한다. 연 날 바로 운휴였던 칸(여객 영업 없음)은 당길 곳이 없어 그대로 둔다
    p_=v_[zi_-1] if zi_>0 and v_[zi_-1]['status']=='open' and v_[zi_-1]['valid_to']==s_ else None
    if not p_ or s_ is None:continue
    if planned_:z_['close_reason']='abolished'
    # 운휴 중에 시작한 소속 행(운휴 중 이관)만 있으면 운휴 시작 앞의 소속이 없으므로 당기지 않는다. 운휴가 닫힌 뒤(다시 연 뒤)에 시작한 행은 이 운휴와 무관하다
    hi_=(lohi(z_['valid_to'])[0] or '9999') if not planned_ else '9999'
    mine_=[a_ for a_ in _attr_by[e_] if (lohi(a_['valid_from'])[0] or '0000')<hi_]
    in_=[a_ for a_ in mine_ if (lohi(a_['valid_from'])[0] or '0000')<(lohi(s_)[0] or '9999')]
    if not in_:continue
    ls_=z_.get('last_service') or p_.get('last_service')
    if not ls_ and re.fullmatch(r'\d{4}-\d\d-\d\d',s_):ls_=(_dt0.date.fromisoformat(s_)-_dt0.timedelta(days=1)).isoformat()
    p_.update(valid_to=s_,last_service=ls_,legal_abolition=z_.get('legal_abolition') or c_,close_reason='no_regular_service' if z_['close_reason']=='abolished' else z_['close_reason'])
    _drop.add(id(z_));_s2c.append((e_,s_,c_))
    in_ids_={id(a_) for a_ in in_}
    for a_ in mine_:
        if id(a_) not in in_ids_:_adrop.add(id(a_))
        elif a_['valid_to'] in (None,'ongoing') or (lohi(a_['valid_to'])[1] or '9999')>(lohi(s_)[0] or '0000'):a_['valid_to']=s_
attr[:]=[a_ for a_ in attr if id(a_) not in _adrop]
for e_ in active:active[e_]=[a_ for a_ in active[e_] if id(a_) not in _adrop]
life=[r_ for r_ in life if id(r_) not in _drop]
for r_ in life:
    if r_.get('close_reason')=='abolished' and r_.get('legal_abolition') and r_['valid_to'] not in (None,'ongoing') and (lohi(r_['legal_abolition'])[0] or '')>(lohi(r_['valid_to'])[1] or '9999'):r_['close_reason']='no_regular_service'
print('재개 없이 닫힌 운휴를 운휴 시작으로 당김',len(_s2c),_s2c[:8])
# 남긴 칸의 옛 자리 노드 → (운휴 시작, 이전일). 운휴 시작일에 적힌 역 폐지 사건(close_stop)은 마지막 운행 다음 날일 뿐이라 정차 끝은 칸 소속 끝(이전일)을 따른다
_RELOC_SPAN={}
for e_,f_,t_ in _reloc_keep:
    for n_ in (edges[e_]['a'],edges[e_]['b']):
        if lohi(t_)[0] in _MOVED_ON.get(n_,()):_RELOC_SPAN[n_]=(lohi(f_)[0],lohi(t_)[0])
print('이설 계승이라 운휴로 남긴 칸',len(_reloc_keep),_reloc_keep[:8],'새 자리 쪽 운휴에서 만든 운휴 행',_reloc_made)
WARN['reloc_keep']=_reloc_keep

def _edge(v,i):
    """범위 안에 넣을 날짜 원문. 이미 범위면 그 하한(i=0)이나 상한(i=1) 날"""
    return lohi(v)[i] if v and v.startswith('[') else (v or '')
def _open_unknown(r):
    """개업일을 모르는 선로는 「폐지 전에는 있었다」로 둔다 (날짜 원칙). 영업 중이면 판 기준일 전"""
    if r['valid_from'] is None:r['valid_from']=f"[..{AS_OF if r['valid_to'] in (None,'ongoing') else _edge(r['valid_to'],1)}]"
# 분모·계통·표가 모두 같은 값을 보도록 사건 처리 직후에 채운다
for r_ in life+attr:_open_unknown(r_)
# 나뉜 역 기간 칸(위 split_period)의 기간·소속: 이웃 칸의 그 노선 행을 [from, to)로 잘라 옮긴다. 사건 범위(n_x..n_y)가 이 칸을 지나는지와 상관없이 같다
def _sp_lo(v):return '0000-00-00' if not v else (lohi(v)[0] or '0000-00-00')
def _sp_hi(v):return '9999-12-31' if v in (None,'ongoing') else (lohi(v)[1] or '9999-12-31')
def _sp_clip(rows_,f_,t_):
    out_=[]
    for r_ in rows_:
        if _sp_lo(r_['valid_from'])>=_sp_lo(t_) or (f_ and _sp_hi(r_['valid_to'])<=_sp_lo(f_)):continue
        r_=dict(r_)
        if f_ and _sp_lo(r_['valid_from'])<_sp_lo(f_):r_['valid_from']=f_
        if _sp_hi(r_['valid_to'])>_sp_lo(t_):r_['valid_to']=t_;r_['_split_cut']=1
        out_.append(r_)
    return out_
# 중간 역에 넣은 칸은 노선이 계속 지나가는 선로라 이웃 칸 행을 자르지 않고 그대로 옮긴다(a는 그 기간에만 선다)
for eid_,(i_,src_,mid_) in SPLITP_EDGE.items():
    x_=_SPLITP[i_];l_=edges[eid_]['seed_line'];f_,t_=(None,'9999-12-31') if mid_ else (x_.get('from'),x_['to'])
    attr[:]=[a for a in attr if a['edge_id']!=eid_];life[:]=[r_ for r_ in life if r_['edge_id']!=eid_]
    for a in _sp_clip([a for a in attr if a['edge_id']==src_ and a['line_id']==l_],f_,t_):
        a.pop('_split_cut',None);a['edge_id']=eid_;attr.append(a)
    for r_ in _sp_clip([r_ for r_ in life if r_['edge_id']==src_],f_,t_):
        # 나뉜 날에 끝나는 칸은 폐지가 아니라 역이 둘로 나뉜 것이다
        if r_.pop('_split_cut',None):r_.update(last_service=None,legal_abolition=None,close_reason='relocated')
        r_['edge_id']=eid_;life.append(r_)
    if not any(a['edge_id']==eid_ for a in attr) and not _nopatch:err('split_period_no_attr',(eid_,src_))

# 계통의 edge 묶음과 순서
own=collections.defaultdict(list)
for e in edges.values():
    if e.get('route_only'):own[e['route_only']].append(e)
line_e=collections.defaultdict(set)
for a in attr:line_e[a['line_id']].add(a['edge_id'])
route_edges={};route_rank={};ALT_SCALED={};ROUTE_KM=collections.defaultdict(dict)
def _alt_scale(rid,dist,fixed,S,kmr):
    """두 지금 역 X·Y 사이를 잇는 옛 선로(alt old) 사슬의 역은 X·Y 사이 순서(정렬 값)를 옛 선로 길이 비율로 둔다.
    옛 선로가 지금 선로보다 길거나 짧으면(北陸本線 敦賀–今庄 옛 선로) 옛 km 그대로는 Y 너머로 밀려 순서가 뒤집힌다.
    길이가 같으면(常磐線 新地·坂元·山下) 값이 그대로다. 막다른 옛 선로(女川(旧)·白山(旧))는 그대로 둔다.
    비율 값은 순서에만 쓰고, 화면 km는 실제 옛 営業キロ(갈라지는 역 km + 옛 edge 누적)다 (ROUTE_KM, 2회차 종합 K21)"""
    ga=collections.defaultdict(list)
    for e in S:
        if e.get('alt')=='old':ga[e['a']].append(e);ga[e['b']].append(e)
    rest=[n for n in dist if n not in fixed];seen=set()
    for n0 in rest:
        if n0 in seen:continue
        comp={n0};st=[n0];att=set()
        while st:
            x=st.pop()
            for e in ga[x]:
                y=other(e,x)
                if y in fixed:att.add(y)
                elif y in dist and y not in comp:comp.add(y);st.append(y)
        seen|=comp
        if len(att)!=2:continue
        X,Y=sorted(att,key=lambda v:dist[v])
        # X에서 Y까지 comp만 지나는 한 줄 사슬
        path=[X];prev=None;cur=X;acc={};run=0.0;ok=True
        while cur!=Y:
            nx=[e for e in ga[cur] if other(e,cur)!=prev and (other(e,cur) in comp or (other(e,cur)==Y and cur!=X))]
            if len(nx)!=1:ok=False;break
            e=nx[0];prev,cur=cur,other(e,cur);run+=kmr(e)
            if cur!=Y:acc[cur]=run
        if not ok or set(acc)!=comp or run<=0:continue
        span=dist[Y]-dist[X]
        if abs(run-span)<=.05:continue
        for n,a_ in acc.items():ROUTE_KM[rid][n]=round(dist[X]+a_,3);dist[n]=round(dist[X]+a_/run*span,3)
        ALT_SCALED[(rid,X,Y)]=(round(run,1),round(span,1),len(acc))
for r in routes.values():
    tagged=own.get(r['id'],[])
    if r.get('role')=='branch' or r.get('owned'):
        S=list(tagged)+[edges[x] for x in r.get('also',[])]
    else:
        U=[edges[x] for x in sorted(line_e[r['line']]) if not edges[x].get('route_only') or edges[x]['route_only']==r['id']]
        U=[e for e in U if e.get('alt')!='old']
        pts=[r['from']]+r.get('via',[])+[r['to']]
        p=[]
        for i in range(len(pts)-1):
            q=path(pts[i],pts[i+1],U)
            if q is None:
                err('route_no_path',{'route':r['id'],'from':pts[i],'to':pts[i+1]});q=[]
            p+=q
        S=[edges[x] for x in p]+[e for e in tagged if e['id'] not in p]
    route_edges[r['id']]=S
    tot=sum(kms.get(e['id'],0) for e in S if e.get('alt')!='old')
    nk=NROUTE.get(r['id'],{}).get('km')
    if nk and abs(tot-nk)>.15 and not r.get('also'):WARN['route_km'].append({'route':r['id'],'calc':round(tot,1),'n':nk})
# 3섹 전환 때 営業キロ를 다시 정한 구간의 국철·JR 시대 km (data/overrides/km_era.json, tools/dev/km_era.py).
# 정차역 둘 사이 값을 그 사이 edge에 지금 km 비율로 나눈다. 그 노선(국철·JR)의 멤버십과 그 노선 계통의 누계 km에 쓴다
ERA={}
# 손으로 확인한 구간(km_era_hand.json)은 늘 얹고 생성 표(km_era.json)의 같은 구간을 이긴다. 손 행이 생성 표에 빠져 下北交通 大畑線 시대 km가 안 쓰이던 꼴 (3회차 tohoku_2-001·tohoku_2-002, 8회차 W1b)
_KE=ovr('km_era.json')
_KEH=ovr('km_era_hand.json')
_KEHK={(x['line'],x['route'],x['a'],x['b']) for x in _KEH}
_KE=[x for x in _KE if (x['line'],x['route'],x['a'],x['b']) not in _KEHK]+_KEH
def _km_path(x,code):
    """기간 km 행의 두 역 사이 칸. 계통 칸(옛 선로 빼고, 없으면 전부)에서 칸 수가 가장 적은 길이고 지금 km 합이 행의 km_now와 맞아야 한다.
    생성 중 컴파일(보정 없음)에서는 보정 행(source_patch)이 만드는 계통·칸·km가 없을 수 있어(下北交通 大畑線, 弘南 黒石線 渡り線) 보정을 얹는 컴파일만 오류로 본다"""
    why=code+'_path'
    for old in (False,True):
        g_=collections.defaultdict(list)
        for e_ in route_edges.get(x['route'],[]) if x['route'] in routes else ():
            if old or e_.get('alt')!='old':g_[e_['a']].append(e_);g_[e_['b']].append(e_)
        prev={x['a']:None};q_=[x['a']]
        while q_ and x['b'] not in prev:
            n_=q_.pop(0)
            for e_ in g_[n_]:
                m_=other(e_,n_)
                if m_ not in prev:prev[m_]=(n_,e_);q_.append(m_)
        if x['b'] not in prev:continue
        out=[];n_=x['b']
        while prev[n_]:n_,e_=prev[n_];out.append(e_)
        now=sum(kms.get(e_['id'],0) for e_ in out)
        if out and abs(now-x['km_now'])<=.05+1e-9:return out,now
        why=code+'_now'
    if not _nopatch:err(why,x)
    return None,0
for x_ in _KE:
    path_,now=_km_path(x_,'km_era')
    if not path_:continue
    # 시대 km는 여기서 정수 m로 한 번만 정한다(9회차 DB-01). 칸마다 따로 반올림하면 km 열·m 열·단위 m가 1 m씩 어긋나고 칸 합이 구간 값과 달라진다.
    # 구간 값(m)을 지금 km 비율로 나누되 나머지는 소수 부분이 큰 칸부터 1 m씩 준다(합 = 구간 값). 뒤의 표(edge_km_era·denominator_unit·edge_km_period)는 이 값만 쓴다
    tot_=int(dround(x_['km']*1000,0));raw_=[kms.get(e_['id'],0)*x_['km']*1000/now for e_ in path_]
    m_=[int(v_+1e-9) for v_ in raw_]
    for i_ in sorted(range(len(raw_)),key=lambda i_:(-(raw_[i_]-m_[i_]),i_))[:max(0,tot_-sum(m_))]:m_[i_]+=1
    for e_,v_ in zip(path_,m_):ERA[(x_['line'],e_['id'])]=v_/1000
# 같은 노선 안에서 날짜로 바뀐 営業キロ(기간 km, data/overrides/km_era_period.json, 9회차 S·W3 요청 5): 사업자·노선은 그대로인데 역 이전·선로 付け替え로
# 공식 km가 바뀐 칸(妙見線 平野–一の鳥居 1973, 南海 難波–今宮戎 1980, 広電 広島港 2003·海岸通 2002). 행: {line, route, a, b, km(바뀌기 전), km_now, until(바뀐 날), why}.
# 정차역 둘 사이 값을 그 사이 칸에 지금 km 비율로 나눠 edge_km_period에 그 날까지의 행으로 둔다. 단위 km·계통 km는 지금(마지막) 값 그대로다(DESIGN §2.8 C).
# 탑승일 km(탑승 거리)는 앱이 edge_km_period를 읽을 때 쓴다
KMPER=collections.defaultdict(list)
for x_ in ovr('km_era_period.json'):
    path_,now=_km_path(x_,'km_period')
    if not path_:continue
    for e_ in path_:KMPER[e_['id']].append((x_['line'],x_.get('from'),x_['until'],kms.get(e_['id'],0)*x_['km']/now))
def route_km_of(line):
    """그 노선 계통의 칸 km. 노선 시대 km(ERA)가 있으면 그 값이다 (닫힌 국철 계통 丸森線·中村線, 2회차 종합 K22)"""
    return lambda e:ERA.get((line,e['id']),kms.get(e['id'],0))
_MOVED_NEW0={mv['old']:mv['new'] for mv in ovr('moved.json')}
_SPA=collections.defaultdict(list)
for a_ in attr:_SPA[a_['edge_id']].append((lohi(a_['valid_from'])[0] or '0000',(lohi(a_['valid_to'])[1] or '9999-12-31') if a_['valid_to'] not in (None,'ongoing') else '9999-12-31'))
SPUR_RANK=[]
def _spur_rank(r,dist,g,kmr):
    """계통 가운데의 막다른 역 이전 옛 자리(옛–새 칸 하나만 계통 칸)는 새 역에서 그 칸이 열려 있던 동안 이어진 쪽으로 열차가 갔다.
    그 쪽 너머 역까지의 옛 km가 새 km보다 그 칸만큼 길었으므로 계통 축에서 옛 자리는 그 반대 쪽, 새 역에서 칸 km만큼이다.
    기점에서 재면(dist) 새 역 뒤로 나오므로 그 쪽이 뒤(기점 반대)면 앞으로 옮긴다 (塩尻 中央西線 옛 자리 211.7 km: 새 역 211.8, 1983 みどり湖 쪽 칸 개업 전, 11회차)"""
    for x_,es_ in g.items():
        # 계통 끝인 옛 자리(高松（旧）·篠ノ井線 塩尻（旧）)는 기점 너머 음수 km 규칙(아래 lead)이 맡는다
        if len(es_)!=1 or x_ not in _MOVED_NEW0 or x_ not in dist or x_ in (r['from'],r['to']):continue
        e_=es_[0];n_=other(e_,x_)
        if n_!=_MOVED_NEW0[x_] or n_ in (r['from'],r['to']) or n_ not in dist:continue
        sp_=_SPA.get(e_['id'],())
        if not sp_:continue
        f_=min(a for a,_ in sp_);u_=max(b for _,b in sp_)
        side=set()
        for e2 in g[n_]:
            if e2 is e_:continue
            m_=other(e2,n_)
            if m_ not in dist:continue
            if any(a<u_ and f_<b for a,b in _SPA.get(e2['id'],())):side.add(dist[m_]>dist[n_])
        if side=={True}:
            dist[x_]=round(dist[n_]-kmr(e_),3);SPUR_RANK.append((r['id'],x_,n_,dist[x_]))
for r in routes.values():
    S=route_edges[r['id']];kmr=route_km_of(r['line'])
    g=collections.defaultdict(list)
    for e in S:g[e['a']].append(e);g[e['b']].append(e)
    hand=bool(r.get('role')=='branch' or r.get('owned')) and any(e.get('alt')=='old' for e in S)
    def relax(dist,alts):
        pq=[(v,k) for k,v in dist.items()];heapq.heapify(pq)
        while pq:
            d,n=heapq.heappop(pq)
            if d>dist.get(n,1e12):continue
            for e in g[n]:
                # edge를 손으로 고른 계통(지선·옛 경로)은 옛 선로도 같은 단계에서 잇는다. 옛 선로 너머의 본선 칸까지 순서가 이어진다
                if not hand and (e.get('alt')=='old')!=alts:continue
                m=other(e,n);nd=d+kmr(e)
                if nd<dist.get(m,1e12) and not (alts and m in fixed):dist[m]=nd;heapq.heappush(pq,(nd,m))
    dist={r['from']:0.0};fixed=set()
    relax(dist,False)
    fixed=set(dist)
    relax(dist,True)
    if not hand:_alt_scale(r['id'],dist,fixed,S,kmr)
    _spur_rank(r,dist,g,kmr)
    route_rank[r['id']]=dist
    if S and len(dist)<len(g):err('route_disconnected',{'route':r['id'],'nodes':len(g),'reach':len(dist)})

print('막다른 옛 자리 칸 새 역 앞으로',SPUR_RANK)
print('옛 선로 비율 배치',len(ALT_SCALED),sorted(ALT_SCALED.items())[:40])
def fin(x):return x if x not in (None,) else None
def _stop_bounds(fromv,tov,vals):
    """날짜 없는 개업·폐지 사건으로 정차 시작·끝을 모르면 NULL 대신 근거 범위로 둔다 (날짜 원칙).
    끝은 시작 이후, 그 역에 닿는 선로가 끝나기 전(선로가 영업 중이면 판 기준일 전)이다. 시작은 그 선로가 생긴 뒤, 끝 전이다"""
    if tov is None:
        hi_=max(((lohi(a['valid_to'])[1] or '9999-12-31'),a['valid_to']) for a in vals)[1] if vals else None
        tov=f"[{_edge(fromv,0)}..{AS_OF if hi_ in (None,'ongoing') else _edge(hi_,1)}]"
    if fromv is None:
        lo_=min(((lohi(a['valid_from'])[0] or '0000-01-01'),a['valid_from']) for a in vals)[1] if vals else None
        fromv=f"[{_edge(lo_,0)}..{AS_OF if tov=='ongoing' else _edge(tov,1)}]"
    return fromv,tov
_MOVED_NEW={mv['old']:mv['new'] for mv in ovr('moved.json')}
stops=[]
_RBL0=collections.defaultdict(list)
for _r0 in routes.values():_RBL0[_r0['line']].append(_r0['id'])
for r in routes.values():
    dist=route_rank[r['id']]
    # 순서는 정렬 값(dist)으로, km는 옛 선로 역이면 실제 옛 営業キロ로 (K21)
    rk_=ROUTE_KM.get(r['id'],{})
    order=[(n,rk_.get(n,km)) for n,km in sorted(dist.items(),key=lambda x:(round(x[1],3)))]
    if r.get('closed') and r.get('seq'):
        ek={};kmr=route_km_of(r['line'])
        for e in route_edges[r['id']]:ek.setdefault(tuple(sorted((e['a'],e['b']))),[]).append(e)
        order=[];run=0.0
        for i,n in enumerate(r['seq']):
            if i:
                L=ek.get(tuple(sorted((r['seq'][i-1],n))),[])
                if L:run+=kmr(L[0])
            order.append((n,run))
    # km는 지금 끝 역 기준이다. 기점 너머 옛 자리(高松（旧）·新豊橋（旧）)는 음수 km이고 지금 기점이 0이다 (사용자 결정 2026-11-08)
    lead=0
    while lead<len(order) and order[lead][0] in _MOVED_NEW:lead+=1
    if 0<lead<len(order) and order[lead][0] in {_MOVED_NEW[n] for n,_ in order[:lead]}:
        base=order[lead][1];order=[(n,km-base) for n,km in order]
    elist=route_edges[r['id']]
    attrs=collections.defaultdict(list)
    for a in attr:
        if a['line_id']==r['line']:attrs[a['edge_id']].append(a)
    for seq,(n,km) in enumerate(order):
        nd=nodes.get(n)
        if not nd:continue
        evs=stopev.get((r['id'],n),[])
        # 옛 선형 계통(route old, 2번안 2026-11-23)의 역 개업·폐업 사건은 2번안 전 계통(본 계통) 이름으로 적혀 있다. 자기 사건이 없으면 같은 노선의 그 역 사건을 쓴다
        # (東北本線 옛 西千曳 1910, 宇部線 宇部新川 1923, 東北本線 渋民 1950: 옛 선형 칸이 먼저 열렸어도 역은 개업일부터)
        if r.get('old'):
            _oe=[ev for q_ in _RBL0.get(r['line'],()) if q_!=r['id'] for ev in stopev.get((q_,n),[])]
            for _t in ('open_stop','close_stop'):
                if not any(e['type']==_t for e in evs):evs=evs+[e for e in _oe if e['type']==_t]
        fromv=None;tov='ongoing'
        for e in adj[n]:
            for a in attrs.get(e['id'],[]):
                pass
        ope=[e for e in evs if e['type']=='open_stop'];cle=[e for e in evs if e['type']=='close_stop']
        if cle and n in _RELOC_SPAN and cle[-1].get('date') and lohi(cle[-1]['date'])[0]==_RELOC_SPAN[n][0]:cle=[]
        vals=[a for e in adj[n] if e in elist for a in attrs.get(e['id'],[])]
        if ope:fromv=ope[0].get('date')
        elif vals:
            los=[(lohi(a['valid_from'])[0] or '0000',a['valid_from']) for a in vals];fromv=min(los)[1]
        if cle:tov=cle[-1].get('date')
        elif vals:
            his=[(lohi(a['valid_to'])[1] or '9999-12-30',a['valid_to']) for a in vals];tov=max(his)[1]
        stop_flag=0 if (nd['kind'] in('signal','junction','pref_boundary','freight') or r.get('nostop',{}).get(n)) else 1
        if n in set(r.get('hidden_stops',[])):stop_flag=0
        if cle and vals and tov is not None:
            mx=max(((lohi(a['valid_to'])[1] or '9999-12-30'),a['valid_to']) for a in vals)
            if (lohi(tov)[1] or '')>mx[0]:tov=mx[1]
        fromv,tov=_stop_bounds(fromv,tov,vals)
        stops.append(dict(route_id=r['id'],seq=seq,node_id=n,km_cum=dround(km),is_stop=stop_flag,valid_from=fromv,valid_to=tov))


# 문서에서 옮긴 역 기간. 역 문서 연결이 안 되는 곳
# 값은 [시작, 끝] 하나이거나, 정차 기간이 둘 이상인 역(印場 1905~1944·1995~)은 [[시작, 끝], [시작, 끝], ...]이다.
# 정차 행은 처음 시작부터 마지막 끝까지 하나로 두고, 기간 사이 서지 않은 때를 route_stop_gap에 적는다
stop_gaps=[]
_SDK=ovr('stop_dates.json')
# 나눈 노드(node_split)는 이 뒤에 생긴다. 새 ID로 적은 계통 행은 아직 원 노드인 그 계통 정차에 건다.
# 안 그러면 조용히 버려진다 (二条城前 1953-07-15·烏丸御池 1954-06-01, 2026-12-01 규칙 점검)
_SPNEW=node_split_src()
def _sd_route(s,rid_,nd_):
    """stop_dates 계통 행이 이 정차 행에 걸리는가. 옛 선형 계통(route old, 2번안 2026-11-23)은 자기 행이 없으면 2번안 전 계통(같은 노선) 행을 쓴다 (仙石線 東名（旧）)"""
    if not rid_ or s['route_id']==rid_:return True
    r_=routes.get(s['route_id']) or {}
    return bool(r_.get('old')) and (routes.get(rid_) or {}).get('line')==r_.get('line') and f"{s['route_id']}|{nd_}" not in _SDK
for k_,v_ in _SDK.items():
    # 「_근거」처럼 _로 시작하는 키는 행 근거를 모은 옆 사전이다 (출처 보존, renames_hand.json과 같은 형식)
    if k_.startswith('_'):continue
    rid_,nd_=k_.split('|') if '|' in k_ else (None,k_)
    if rid_:nd_=node_canon(nd_,(routes.get(rid_) or {}).get('line'))
    # 값 "pass": 그 계통 여객 열차가 서지 않고 지나기만 하는 노드(법정 끝·경계인데 그 계통 승강장이 없음). 정차가 아니지만 행 기간은 그대로 두어
    # 계통 끝(승하차 불가 끝 노드)으로 남고, 너머는 끝 이어짐으로 고른다. 기간을 지운 정차([X, X])로 두면 그 앞 정차역이 계통 끝이 되어
    # 선로가 없는 끝 이어짐이 생긴다 (梅田貨物線 福島: 위키 梅田貨物線 rev111568936 「福島駅・野田駅には梅田貨物線のホーム自体が設置されていない」, 4회차 kinki_1-07, 11회차 S2)
    if v_=='pass':
        hit_=0
        for s in stops:
            if s['node_id']==nd_ and _sd_route(s,rid_,nd_):s['is_stop']=0;hit_+=1;WARN['stop_pass'].append((s['route_id'],nd_,s['valid_from'],s['valid_to']))
        if not hit_ and not _nopatch:err('stop_dates_unknown',k_)
        continue
    # 값 {"pass": true, "stop": [[시작, 끝], ...]}: 평소에는 통과하고 적은 기간에만 선다(회사 관계자 전용역의 한시 개방, 黒部峡谷鉄道 猫又 2024·2025 시즌).
    # 행 기간은 그대로 두고 적은 기간 밖을 서지 않는 때(route_stop_gap)로 둔다. 행을 그 기간으로 줄이면 그 앞뒤에 역이 화면에서 사라진다 (5회차 2026-11-24)
    if isinstance(v_,dict):
        ps_=sorted(v_.get('stop') or [],key=lambda p_:lohi(p_[0])[0] or '')
        if not v_.get('pass') or not ps_:err('stop_dates_periods',{k_:v_});continue
        for a_,b_ in zip(ps_,ps_[1:]):
            if (lohi(a_[1])[1] or '')>(lohi(b_[0])[0] or ''):err('stop_dates_periods',{k_:v_})
        hit_=0
        for s in stops:
            if s['node_id']!=nd_ or not _sd_route(s,rid_,nd_):continue
            # 행 기간은 그대로 두고 개방 밖은 정차 공백이다. 끝 없는 마지막 공백은 그 역이 승객 미취급 정식 역(node_identity staff_only)인 때라
            # 앱이 운휴로 읽지 않는다(openStopGap의 staff 구간 규칙). 행을 마지막 개방에서 닫으면 그 뒤 날짜에 역이 일람에서 사라진다 (5회차 2026-11-24)
            hit_+=1;s['is_stop']=1;cur_=s['valid_from']
            for a_,b_ in ps_:
                if (lohi(cur_)[0] or '0000')<(lohi(a_)[0] or ''):stop_gaps.append((s,cur_,a_))
                cur_=b_
            if s['valid_to'] in (None,'ongoing') or (lohi(cur_)[0] or '')<(lohi(s['valid_to'])[0] or '9999'):stop_gaps.append((s,cur_,s['valid_to'] or 'ongoing'))
        if not hit_ and not _nopatch:err('stop_dates_unknown',k_)
        continue
    ps_=v_ if v_ and isinstance(v_[0],list) else [v_]
    for a_,b_ in zip(ps_,ps_[1:]):
        if not a_[1] or not b_[0] or (lohi(a_[1])[1] or '')>=(lohi(b_[0])[0] or ''):err('stop_dates_periods',{k_:v_})
    hit_=0
    for s in stops:
        if s['node_id']==nd_ and _sd_route(s,rid_,nd_):
            hit_+=1
            if ps_[0][0]:s['valid_from']=ps_[0][0]
            if ps_[-1][1]:s['valid_to']=ps_[-1][1]
            if s['valid_to'] and (lohi(s['valid_from'])[0] or '0000')>=(lohi(s['valid_to'])[1] or '9999-12-31'):s['is_stop']=0
            # 정차 기간을 손으로 준 역은 그 기간에 선다. 통과 역으로 표시된 역(塔のへつり, 芦峅寺)도 켠다. 신호장·분기점은 그대로
            elif (nodes.get(nd_) or {}).get('kind')=='station':s['is_stop']=1
            for a_,b_ in zip(ps_,ps_[1:]):stop_gaps.append((s,a_[1],b_[0]))
    if not hit_ and not _nopatch:err('stop_dates_unknown',k_)
# 재개·폐지가 정해지지 않은 역 정차 운휴(陸羽西線 羽前前波·高屋: 2022-05-14 운휴, 2026-01-16 노선 재개 뒤 全列車通過). 노선 운휴와 같게 「운휴」다.
# 정차 행은 끝 없이 두고 끝 없는 공백(gap_to ongoing)을 단다. 앞뒤 칸이 운행 중인지는 칸 수명이 따로 안다. 폐지가 확정되면 결정 119대로
# stop_dates로 마지막 정차 다음 날에 끝낸다 (사용자 결정 2026-11-16, data/overrides/stop_suspended.json)
# 연결·환승·표시 계산이 이 공백을 보도록 stop_dates 바로 뒤에서 넣는다 (9회차 B2-04)
_nss=0
for x_ in ovr('stop_suspended.json'):
    hit_=[s for s in stops if s['route_id']==x_['route'] and s['node_id']==x_['node'] and s['is_stop'] and s.get('valid_to') in (None,'ongoing')]
    if not hit_:err('stop_suspended',x_);continue
    for s in hit_:stop_gaps.append((s,x_['from'],'ongoing'));_nss+=1
print('재개 미정 역 정차 운휴',_nss)
# 해마다 며칠만 여는 임시역(臨時駅): 임시역 표식(stop_status rinji·kari) 기간이 여러 토막이면 토막 사이는 서지 않는 때다. 정차 행 하나를 표식 사이 공백(route_stop_gap)으로 가른다.
# 표식이 하나뿐이거나 표식 뒤에 정식 역이 된 경우(표식 밖도 서는 때)는 그대로 둔다 (一ノ堰六地蔵尊 2009~2013 해마다 8/23~8/24, 3회차 tohoku_1-002·tohoku_1-030(2), 8회차 W1b)
_TMK=collections.defaultdict(list)
for x_ in ovr('stop_status.json'):
    # 臨時駅 표식끼리만 본다. 仮乗降場 뒤 정식 역이 되었다가 다시 臨時駅이 된 역(柿ノ木·原生花園)의 사이는 서던 때다
    if x_.get('kind')=='rinji' and x_.get('from') and x_.get('to'):_TMK[(x_['node'],x_.get('route'))].append((x_['from'],x_['to']))
_season=0
for (nd_,ro_),ps_ in _TMK.items():
    ps_=sorted(ps_,key=lambda p_:lohi(p_[0])[0] or '')
    holes=[(a_[1],b_[0]) for a_,b_ in zip(ps_,ps_[1:]) if (lohi(a_[1])[1] or '9999')<(lohi(b_[0])[0] or '0000')]
    if not holes:continue
    for s in stops:
        if s['node_id']!=nd_ or (ro_ and s['route_id']!=ro_) or not s['is_stop']:continue
        for a_,b_ in holes:
            if (lohi(s['valid_from'])[1] or '0000')<=(lohi(a_)[0] or '') and (s['valid_to'] in (None,'ongoing') or (lohi(b_)[1] or '')<=(lohi(s['valid_to'])[0] or '9999')):
                if not any(g_[0] is s and g_[1]==a_ and g_[2]==b_ for g_ in stop_gaps):stop_gaps.append((s,a_,b_));_season+=1
print('임시역 표식 사이 정차 공백',_season)
# 역 이전: km가 달라 노드는 둘이지만 같은 역이다. 정차 기간을 이전일에서 가르고 묶음을 합친다
_MVPAIRS=[]
for mv in ovr('moved.json'):
    old,new,d=mv['old'],mv['new'],mv['date']
    # 보정 행(source_patch)이 만드는 옛 노드는 보정을 얹지 않는 생성 중 컴파일에 없다. 그 밖에는 쓰이지 않는 행이라 오류 (10회차 DB-13)
    if old not in nodes or new not in nodes:
        if not _nopatch:err('moved_dead',(old,new,d))
        continue
    # 이전일은 범위로 적을 수 있다([1970-XX-XX..1972-XX-XX]). 비교는 이른 끝으로 하고 잘라 둘 때는 원문을 쓴다
    dl=lohi(d)[0] or d
    # 옛 노드의 정차는 이 이전 기록이 가리키는 노선(행의 lines, 없으면 새 노드에 서는 노선)에서만 자른다.
    # 옛 자리에 남아 이름·회사만 바뀌어 계속 쓰는 노선(千曳 → 南部縦貫 西千曳)은 그대로다
    fam_=lambda rid:(lines.get((routes.get(rid) or {}).get('line')) or {}).get('family')
    line_=lambda rid:(routes.get(rid) or {}).get('line')
    new_fams={fam_(s['route_id']) for s in stops if s['node_id']==new}
    new_lines=set(mv.get('lines') or [])|({line_(s['route_id']) for s in stops if s['node_id']==new} if not mv.get('lines') else set())
    # 기간을 이전일 쪽으로 넓히지는 않는다. 새 노드에 이전 뒤에 생긴 노선(新潟 1958 이전, 上越新幹線 1982)이 있다
    for s in stops:
        if s['node_id']==old:
            by_fam=not new_fams or fam_(s['route_id']) in new_fams
            by_line=not new_lines or line_(s['route_id']) in new_lines
            if by_fam!=by_line and s['is_stop'] and (s['valid_to'] in (None,'ongoing') or (lohi(s['valid_to'])[1] or '9999')>dl):
                WARN['moved_cut_rule_diff'].append(dict(old=old,new=new,date=d,route=s['route_id'],family_rule=by_fam,line_rule=by_line))
            if not by_line:continue
            if (lohi(s['valid_from'])[0] or '0000')>=dl:s['is_stop']=0
            # 끝을 연도만 알면(1989-XX-XX) 그 상한이 이전일 뒤로 넘지 않게 자른다 (감사 TOP-08)
            elif s['valid_to'] in (None,'ongoing') or (lohi(s['valid_to'])[1] or '9999')>dl:s['valid_to']=d
        elif s['node_id']==new:
            # 손으로 여러 기간을 준 정차는 그대로 둔다 (高松: 1959 옛 자리로 나갔다가 2001 처음 자리로 돌아옴)
            if any(g_[0] is s for g_ in stop_gaps):continue
            # 옛 노드가 서지 않는 계통(새 노드에서 만나는 다른 노선·옛 경로, 志布志線·大隅線의 志布志)은 자르지 않는다
            # 옛 노드는 같은 노선의 다른 계통(옛 선형 계통, 2번안 2026-11-23: 京津線 옛 御陵)에 있어도 같다
            _ln=line_(s['route_id'])
            _rs=[x for x in stops if line_(x['route_id'])==_ln]
            if not any(x['node_id']==old and x['is_stop'] for x in _rs):continue
            # 같은 노선에 옛 노드가 서면 이전 전 그 역은 옛 노드다. 옛 경로 계통의 끝이 새 노드여도 이전 전에는 역이 아닌 갈림 지점이다
            # (京津線 옛 御陵 앞의 갈림, 近鉄名古屋線 옛 高田本山 선형의 江戸橋 갈림: 그때 역은 江戸橋（旧）)
            if (lohi(s['valid_to'])[1] or '9999-12-31')<=dl:s['is_stop']=0
            elif (lohi(s['valid_from'])[1] or '0000')<dl:s['valid_from']=d
    _MVPAIRS.append((old,new))
# 나뉜 역(split_period)의 정차: [from, to) 동안 b에 서던 계통 정차를 a로 옮긴다.
# 계통에 a가 넣은 칸으로 들어왔으면 a 정차 = b 정차와 그 기간의 겹침. a가 원래 그 계통에 있거나(知立連絡線) 같은 노선 다른 계통(丹波橋 옛 경로)에 서면 b만 자른다.
# b는 그 기간을 빼고 선다(앞·뒤면 시작·끝을 옮기고, 가운데면 서지 않은 때). b의 날짜 있는 이름 가운데 그 기간 안에 든 것(그때는 a의 이름)은 뺀다
_SPLITP_N=collections.Counter();_SPLITP_ROWS=[]
_spe_route=collections.defaultdict(set)
for r_id_,el_ in route_edges.items():
    for e in el_:
        if e['id'] in SPLITP_EDGE:_spe_route[r_id_].add(e['id'])
def _sp_gap(s_,f_,t_):
    gs_=[(g_[1],g_[2]) for g_ in stop_gaps if g_[0] is s_]+[(f_,t_)]
    gs_.sort(key=lambda g_:_sp_lo(g_[0]))
    m_=[]
    for g_ in gs_:
        if m_ and _sp_lo(g_[0])<=_sp_lo(m_[-1][1]):
            if _sp_lo(g_[1])>_sp_lo(m_[-1][1]):m_[-1]=(m_[-1][0],g_[1])
        else:m_.append(g_)
    stop_gaps[:]=[g_ for g_ in stop_gaps if g_[0] is not s_]+[(s_,a_,b_) for a_,b_ in m_]
for i_,x_ in enumerate(_SPLITP):
    a_,b_=x_['a'],x_['b']
    if x_.get('normal') or a_ not in nodes or b_ not in nodes:continue
    f_,t_=x_.get('from'),x_['to'];flo_=_sp_lo(f_);tlo_=_sp_lo(t_)
    hit_=0
    for s in [s for s in stops if s['node_id']==b_ and s['is_stop']]:
        slo_,shi_=_sp_lo(s['valid_from']),_sp_hi(s['valid_to'])
        if not (slo_<tlo_ and flo_<shi_):continue
        hit_+=1
        rs_=[y for y in stops if y['route_id']==s['route_id']]
        as_=next((y for y in rs_ if y['node_id']==a_),None)
        if as_ is not None and any(a_ in (edges[e_]['a'],edges[e_]['b']) for e_ in _spe_route.get(s['route_id'],())):
            as_['is_stop']=1;as_['valid_from']=s['valid_from'] if slo_>=flo_ else f_;as_['valid_to']=s['valid_to'] if shi_<=tlo_ else t_
            _SPLITP_N['a_stop']+=1;mode_='넣은 칸'
        elif as_ is not None:mode_='계통에 있음';_SPLITP_N['a_in_route']+=1
        else:
            ln_=routes[s['route_id']]['line']
            if not any(y['node_id']==a_ and y['is_stop'] and routes[y['route_id']]['line']==ln_ and _sp_lo(y['valid_from'])<tlo_ and max(flo_,slo_)<_sp_hi(y['valid_to']) for y in stops):
                # 옛 경로 계통(source_patch)은 생성 중 컴파일에 없다
                if not _nopatch:err('split_period_no_a',(s['route_id'],a_,b_))
                continue
            mode_='다른 계통';_SPLITP_N['a_other_route']+=1
        if slo_>=flo_ and shi_<=tlo_:s['is_stop']=0
        elif slo_>=flo_:s['valid_from']=t_
        elif shi_<=tlo_:s['valid_to']=f_
        else:_sp_gap(s,f_,t_)
        _SPLITP_ROWS.append((s['route_id'],a_,b_,f_,t_,mode_))
    if not hit_ and not _nopatch:err('split_period_unused',(a_,b_))
print('나뉜 역 기간 정차',len(_SPLITP_ROWS),dict(_SPLITP_N),_SPLITP_ROWS)
# 옛 자리 노드만 새 자리(지금 역)의 묶음으로 옮긴다. 묶음을 통째로 합치면 옛 자리가 이름으로 함께 묶여 있던 다른 역
# (京成千葉（旧）–지금 京成千葉)까지 지금 역(千葉中央)과 같은 역이 되고, 지금 역 묶음 ID도 옛 자리 것으로 바뀐다 (B6a 넘김).
# 이전이 이어지면(옛 자리 → 중간 자리 → 지금 자리) 마지막 자리의 묶음이다
_mvto=dict(_MVPAIRS)
# 옮기기 전 묶음. 옛 자리끼리(다른 이전 쌍의 옛 자리)는 지금 역 묶음을 함께 써도 같은 역이었다는 근거가 아니다 (hub_rule)
_GRP_PRE={k_:v_.get('group') for k_,v_ in nodes.items()}
for old,new in _MVPAIRS:
    seen_={old};x_=new
    while x_ in _mvto and _mvto[x_] not in seen_:seen_.add(x_);x_=_mvto[x_]
    nodes[old]['group']=nodes[x_]['group']
# 보정(stop_dates, moved)을 적용한 뒤에도 정차 끝은 그 계통 노선이 인접 구간을 가진 마지막 날을 넘지 않는다 (DB 감사 D4: 이관·폐선 뒤 옛 계통에 남던 정차)
# 소속 색인은 하나다. 소속 행이 바뀐 뒤(구간 시작일 보정·1950 전 칸)마다 다시 만든다. 만든 시점이 다른 두 색인이 서로 다른 답을 줬다 (8회차 2026-12-01)
_RA=collections.defaultdict(list)
def _reindex():
    _RA.clear()
    for a_ in attr:_RA[(a_['line_id'],a_['edge_id'])].append(a_)
_reindex()
_nclip=0
for s in stops:
    if not s['is_stop'] or s['valid_to'] in (None,'ongoing'):continue
    r_=routes[s['route_id']]
    vals=[a_ for e in route_edges[s['route_id']] if s['node_id'] in (e['a'],e['b']) for a_ in _RA[(r_['line'],e['id'])]]
    if not vals:continue
    mx=max(vals,key=lambda a_:lohi(a_['valid_to'])[1] or '9999-12-31')['valid_to']
    if mx!='ongoing' and (lohi(s['valid_to'])[0] or '')>(lohi(mx)[1] or '9999'):s['valid_to']=mx;_nclip+=1
print('노선 구간 끝으로 자른 정차',_nclip)
# 계통이 끝난 뒤에 생긴 역(池北線 岡女堂 1995, 계통은 1989까지)은 그 계통에서 지나가기만 하고 기간이 없다. 시작을 끝에 맞춰 기간이 거꾸로 되지 않게 한다 (DB 감사 DBA-023)
for s in stops:
    if s['valid_to'] not in (None,'ongoing') and (lohi(s['valid_from'])[0] or '0000')>(lohi(s['valid_to'])[1] or '9999-12-31'):
        s['is_stop']=0;s['valid_from']=s['valid_to']
# 구간 시작일. 여객 영업이 늦게 시작했거나 끝 역과 함께 열린 구간
for k_,v_ in ovr('edge_dates.json').items():
    x_=set(k_.split('|'))
    es=[e for e in edges.values() if {e['a'],e['b']}==x_]
    # 손 표는 최종 DB의 ID로 적는다. 뒤에서 나뉘는 노드(node_split.json)의 새 ID는 여기서는 나누기 전 노드다(옮길 노선의 칸만. 9회차: 浅草 都電–吾妻橋一丁目)
    if not es and any(n_ in _SPNEW for n_ in x_):
        k_='|'.join(node_canon(n_) for n_ in k_.split('|'));x_=set(k_.split('|'))
        es=[e for e in edges.values() if {e['a'],e['b']}==x_ and e.get('line') in set().union(*[_SPNEW[n_][1] for n_ in _SPNEW if _SPNEW[n_][0] in x_])] or [e for e in edges.values() if {e['a'],e['b']}==x_]
    # 옛 선로(지선 계통·alt)가 같은 두 역을 바로 이으면 본선 쪽이다
    if len(es)>1:es=[e for e in es if not e.get('alt') and not e.get('route_only')]
    # 사이에 역이 새로 끼어들었으면(옛 자리 細倉, 新地中華街–メディカルセンター의 새 정류장) 두 역 사이 세 칸까지의 길에 같은 날을 준다
    if not es:
        a0,b0=k_.split('|');_adj=collections.defaultdict(list)
        for e in edges.values():_adj[e['a']].append(e);_adj[e['b']].append(e)
        q_=[(a0,[])];seen_={a0}
        while q_ and not es:
            n0,walk_=q_.pop(0)
            if len(walk_)>=3:continue
            for e in _adj[n0]:
                m_=e['b'] if e['a']==n0 else e['a']
                if m_==b0:es=walk_+[e];break
                if m_ not in seen_:seen_.add(m_);q_.append((m_,walk_+[e]))
        if es:WARN['edge_dates_path'].append((k_,len(es)))
    # 두 노선이 같은 두 역을 따로 이으면(新潟–上沼垂의 信越·白新) 구간 시작일은 둘 다에 적용한다
    if not es:err('edge_dates_no_edge',k_);continue
    for e_ in es:
        for rows_ in (attr,life):
            # 시작일보다 먼저 끝난 기간(이설 전 국철 시절 등)은 없앤다. 남은 첫 기간이 시작일에서 시작한다
            mine=sorted((r for r in rows_ if r['edge_id']==e_['id']),key=lambda r:lohi(r['valid_from'])[0] or '')
            gone=[r for r in mine if r['valid_to']!='ongoing' and (lohi(r['valid_to'])[1] or '9')<=(lohi(v_)[0] or '0') and r is not mine[-1]]
            for r in gone:rows_.remove(r)
            # 남는 기간이 없으면 그 날짜 행은 효과가 없다 (10회차 B2-07: 출력에서 오류로)
            if not [r for r in mine if r not in gone]:err('edge_dates_empty',(k_,e_['id'],'attr' if rows_ is attr else 'life'));continue
            first=[r for r in mine if r not in gone][0]
            first['valid_from']=v_
# 구간 시작일을 고친 뒤에도 정차 시작은 그 계통 노선이 그 역에 닿는 가장 이른 날보다 앞서지 않는다 (감사 T2-05: 室蘭本線 岩見沢 1892, 城南線 上一万)
_reindex()
_clip2=0
for s in stops:
    if not s['is_stop'] or s['valid_from'] is None:continue
    r_=routes[s['route_id']]
    vals=[a_ for e in route_edges[s['route_id']] if s['node_id'] in (e['a'],e['b']) for a_ in _RA[(r_['line'],e['id'])]]
    if not vals:continue
    mn=min(vals,key=lambda a_:lohi(a_['valid_from'])[0] or '0000')['valid_from']
    if mn and (lohi(s['valid_from'])[1] or '9999')<(lohi(mn)[0] or '0000'):s['valid_from']=mn;_clip2+=1
print('노선 구간 시작으로 자른 정차',_clip2)
def _p_lo(v):return '0000-00-00' if v is None else (lohi(v)[0] or '0000-00-00')
def _p_hi(v):return '9999-12-31' if v in (None,'ongoing') else (lohi(v)[1] or '9999-12-31')
# 손으로 준 정차 기간이 여럿인 역(stop_dates)은 계통 기간으로 자른 뒤 기간마다 다시 본다. 계통이 끝난 뒤에 시작하는 기간
# (塔のへつり 1988 재개업, 국철 会津線 계통은 1987 끝)은 버리고 정차 끝을 남은 마지막 기간 끝으로 둔다. 시작≥끝인 기간 행을 남기지 않는다 (2회차 종합 K18)
_gap_of=collections.defaultdict(list)
for g_ in stop_gaps:_gap_of[id(g_[0])].append(g_)
_cut_pieces=0;_new_gaps=[]
for s in stops:
    gs_=_gap_of.get(id(s))
    if not gs_:continue
    gs_=sorted(gs_,key=lambda g_:_p_lo(g_[1]))
    cuts_=[s['valid_from']]+[x for g_ in gs_ for x in (g_[1],g_[2])]+[s['valid_to']]
    ps_=[]
    for f_,u_ in zip(cuts_[::2],cuts_[1::2]):
        # 계통 기간 [정차 시작, 정차 끝]으로 자른다. 늦은 시작, 이른 끝
        if _p_lo(f_)<_p_lo(s['valid_from']):f_=s['valid_from']
        if _p_lo(u_)>_p_lo(s['valid_to']) and s['valid_to'] not in (None,'ongoing'):u_=s['valid_to']
        if u_ not in (None,'ongoing') and _p_lo(f_)>=_p_hi(u_):_cut_pieces+=1;continue
        ps_.append((f_,u_))
    if not ps_:s['is_stop']=0;continue
    s['valid_from'],s['valid_to']=ps_[0][0],ps_[-1][1]
    for (a_,b_),(c_,d_) in zip(ps_,ps_[1:]):_new_gaps.append((s,b_,c_))
stop_gaps=[g_ for g_ in stop_gaps if id(g_[0]) not in _gap_of]+_new_gaps
print('계통 기간 밖이라 버린 정차 기간',_cut_pieces)
# 운휴로 시작한 계통(富山港線: 2006-03-01 이관, 2006-04-29 富山ライトレール 개업)은 재개일부터 선다 (온종일 운휴 기간은 영업이 아니다, DESIGN §17).
# 정차 시작 날 그 역에 닿는 그 계통 칸이 모두 운휴 중이면 정차 시작부터 가장 이른 재개일까지를 서지 않은 때(route_stop_gap)로 둔다.
# 정차 행 시작은 이관일 그대로라 앞 노선 화면이 그날 이어받은 노선을 찾는다(이관 띠·이관 뒤 역). 정차 기간(route_stop_period)은 재개일부터다
_life_by=collections.defaultdict(list)
for r_ in life:_life_by[r_['edge_id']].append(r_)
_resume=[]
for s in stops:
    if not s['is_stop'] or s['valid_from'] is None:continue
    d0_=lohi(s['valid_from'])[1] or '0000'
    es_=[e for e in route_edges[s['route_id']] if s['node_id'] in (e['a'],e['b'])]
    if not es_:continue
    nxt_=[]
    for e in es_:
        rs_=sorted(_life_by[e['id']],key=lambda r_:lohi(r_['valid_from'])[0] or '0000')
        cur_=next((r_ for r_ in rs_ if (lohi(r_['valid_from'])[0] or '0000')<=d0_<_p_hi(r_['valid_to'])),None)
        if not cur_ or cur_['status']!='suspended':nxt_=None;break
        rr_=next((r_ for r_ in rs_ if r_['status']=='open' and r_['valid_from']==cur_['valid_to']),None)
        if rr_:nxt_.append(rr_['valid_from'])
    if not nxt_:continue
    v_=min(nxt_,key=lambda x:lohi(x)[0] or '0000')
    if s['valid_to'] not in (None,'ongoing') and (lohi(v_)[0] or '0000')>=_p_hi(s['valid_to']):continue
    _resume.append((s['route_id'],s['node_id'],s['valid_from'],v_));stop_gaps.append((s,s['valid_from'],v_))
print('운휴 중 시작한 정차의 재개일까지 서지 않은 때',len(_resume),_resume[:10])
# 시작≥끝이라 서는 날이 없는 정차(길이 0, 細倉 1990-06-16~1990-06-16)는 지나가기만 한다
_zero=0
for s in stops:
    if s['is_stop'] and s['valid_to'] not in (None,'ongoing') and _p_lo(s['valid_from'])>=_p_hi(s['valid_to']):s['is_stop']=0;_zero+=1
print('서는 날이 없는 정차',_zero)
# 옛 경로·지선 계통은 같은 노선 다른 계통과 만나는 역(합류점)에서 끝난다 (2회차 종합 K03: 瀬戸線 堀川 계통이 尾張瀬戸까지, 長尾線 옛 경로가 林道까지 이어짐).
# 끝 쪽 칸을 같은 노선의 다른 계통(부모)도 지나면 그 칸을 떼어 내고, 합류점이 이 계통에서 서는 역일 때만 거기서 끝낸다. 떼어 낸 역의 정차 기간을 부모가
# 덮지 않으면 부모 정차에 합친다(사이는 서지 않은 때, 瀬戸線 印場 1905~1944는 堀川 계통 행에만 있었음). 부모에 그 역 행이 없거나 합류점이 숨은 분기점·신호장,
# 그때 없던 역이면 그대로 둔다(떼어 낸 칸을 그날 날짜로 넣을 수 없게 되므로. 확장 행 자료가 있어야 한다). 합류점에서 부모 계통 쪽 분기 행은 연결 표에 더한다
_TRIM=[];_trim_j=[]
_sb=collections.defaultdict(dict)
for s in stops:_sb[s['route_id']][s['node_id']]=s
_ppos0={p_['node']:p_ for p_ in positions if p_.get('lat') is not None}
def _absorb(q,s):
    """떼어 낼 정차 s의 기간을 부모 계통 q의 같은 역 정차에 합친다. 부모에 그 역 행이 없으면 False"""
    o=_sb[q].get(s['node_id'])
    if not o:return False
    if not s['is_stop'] or (o['is_stop'] and _p_lo(o['valid_from'])<=_p_lo(s['valid_from']) and _p_hi(o['valid_to'])>=_p_hi(s['valid_to'])):return True
    if not o['is_stop']:o.update(is_stop=1,valid_from=s['valid_from'],valid_to=s['valid_to']);return True
    if _p_hi(s['valid_to'])<=_p_lo(o['valid_from']):stop_gaps.append((o,s['valid_to'],o['valid_from']));o['valid_from']=s['valid_from']
    elif _p_hi(o['valid_to'])<=_p_lo(s['valid_from']):stop_gaps.append((o,o['valid_to'],s['valid_from']));o['valid_to']=s['valid_to']
    else:
        if _p_lo(s['valid_from'])<_p_lo(o['valid_from']):o['valid_from']=s['valid_from']
        if _p_hi(s['valid_to'])>_p_hi(o['valid_to']):o['valid_to']=s['valid_to']
    return True
for rid,r in routes.items():
    if r.get('role')!='branch' or r.get('closed'):continue
    es=list(route_edges[rid]);oth={q:{e['id'] for e in route_edges[q]} for q,x in routes.items() if q!=rid and x['line']==r['line']}
    if not oth:continue
    g=collections.defaultdict(list)
    for e in es:g[e['a']].append(e);g[e['b']].append(e)
    for x in [n for n,v in g.items() if len(v)==1]:
        cut=[];cur=x;qs=None
        while len(g[cur])==1:
            e=g[cur][0];q_=[q for q,v in oth.items() if e['id'] in v and (cur not in _sb[rid] or not _sb[rid][cur]['is_stop'] or cur in _sb[q])]
            nq_=[q for q in (q_ if qs is None else qs) if q in q_]
            if not nq_:break
            qs=nq_
            cut.append(e);y=other(e,cur)
            for k_ in (e['a'],e['b']):g[k_].remove(e)
            cur=y
            if len(g[cur])!=1:break
        if not cut:continue
        m_=_sb[rid].get(cur)
        sp_=[y for y in _sb[rid].values() if y['is_stop']]
        q0_=sorted(qs,key=lambda q:(routes[q].get('role')!='main',q))[0] if qs else None
        p0_=_sb[q0_].get(cur) if q0_ else None
        # 합류점이 이 계통에서만 서지 않게 둔 역이고 부모 계통이 이 계통의 기간 내내 거기 서면(広電 天満町 옛 경로의 観音町) 거기서 서는 끝 역으로 삼는다
        if m_ and not m_['is_stop'] and nodes[cur]['kind']=='station' and p0_ and p0_['is_stop'] and sp_:
            f0_=min((y['valid_from'] for y in sp_),key=_p_lo);u0_=max((y['valid_to'] for y in sp_),key=_p_hi)
            # 부모가 그 사이 서지 않은 때(route_stop_gap, 観音町 1942~1964)가 있으면 덮지 않는다
            gap_=any(g_[0] is p0_ and _p_lo(g_[1])<_p_hi(u0_) and _p_lo(f0_)<_p_hi(g_[2]) for g_ in stop_gaps)
            if not gap_ and _p_lo(p0_['valid_from'])<=_p_lo(f0_) and _p_hi(p0_['valid_to'])>=_p_hi(u0_):m_=dict(m_,is_stop=1,valid_from=f0_,valid_to=u0_,_merge=True)
        gone={n_ for e in cut for n_ in (e['a'],e['b'])}-{cur}
        # 떼어 낸 역과 이 계통 쪽 역 사이를 오가던 기간에는 합류점이 이 계통과 부모 계통 양쪽에서 서야 한다(갈아 넣어 같은 날 기록할 수 있게).
        # 遠州 옛 新浜松 계통은 1958년 전에 遠州病院이 없어 八幡까지 이어진 채로 둔다
        def _cov_(o_,f_,u_):
            return bool(o_) and o_['is_stop'] and _p_lo(o_['valid_from'])<=_p_lo(f_) and _p_hi(o_['valid_to'])>=_p_hi(u_) and not any(g_[0] is o_ and _p_lo(g_[1])<_p_hi(u_) and _p_lo(f_)<_p_hi(g_[2]) for g_ in stop_gaps)
        ok_=bool(m_) and m_['is_stop']
        for y_ in gone:
            ys_=_sb[rid].get(y_)
            if not ok_ or not ys_ or not ys_['is_stop']:continue
            for z_ in sp_:
                if z_['node_id'] in gone or z_['node_id']==cur:continue
                f_=max(ys_['valid_from'],z_['valid_from'],key=_p_lo);u_=min(ys_['valid_to'],z_['valid_to'],key=_p_hi)
                if _p_lo(f_)<_p_hi(u_) and not(_cov_(m_,f_,u_) and _cov_(p0_,f_,u_)):ok_=False;break
        if not ok_ or not g[cur] or len(cut)>=len(es) or not all(y_ not in _sb[rid] or not _sb[rid][y_]['is_stop'] or y_ in _sb[q0_] for y_ in gone):
            for e in cut:g[e['a']].append(e);g[e['b']].append(e)
            continue
        if m_.pop('_merge',None):_sb[rid][cur].update(m_)
        for y_ in gone:
            if y_ in _sb[rid]:_absorb(q0_,_sb[rid][y_])
        _TRIM.append((rid,x,cur,len(cut)))
        route_edges[rid]=[e for e in route_edges[rid] if e not in cut]
        stops=[s for s in stops if not(s['route_id']==rid and s['node_id'] in gone)]
        for k_ in ('from','to'):
            if r[k_]==x:r[k_]=cur
        # 합류점에서 부모 계통 화면의 분기: 이 계통이 나가는 쪽이 부모 계통의 앞 역 쪽이면 up
        b_=other(g[cur][0],cur);sd_=None
        for q in qs:
            rk_=route_rank[q];ord_=sorted((n_ for n_ in rk_ if _sb[q].get(n_,{}).get('is_stop')),key=lambda n_:rk_[n_])
            if cur not in ord_:continue
            # 앞뒤 역은 좌표가 있는 가장 가까운 정차역이다(좌표 없는 임시역 ぷらっとモール 너머로 잰다, 10회차 W6)
            i_=ord_.index(cur)
            pv_=next((n_ for n_ in reversed(ord_[:i_]) if _ppos0.get(n_)),None);nx_=next((n_ for n_ in ord_[i_+1:] if _ppos0.get(n_)),None)
            def _v(a_,c_):
                p_,q_=_ppos0.get(a_),_ppos0.get(c_)
                return ((q_['lon']-p_['lon'])*math.cos(math.radians(p_['lat'])),q_['lat']-p_['lat']) if p_ and q_ and c_ else None
            vb_,vp_,vn_=_v(cur,b_),_v(cur,pv_),_v(cur,nx_)
            if vb_ and vp_ and vn_:
                cs_=lambda u,w:(u[0]*w[0]+u[1]*w[1])/((math.hypot(*u)*math.hypot(*w)) or 1)
                sd_='up' if cs_(vb_,vp_)>cs_(vb_,vn_) else 'down'
            break
        _trim_j.append(dict(line=r['line'],other=r['line'],other_route=rid,at=cur,source='derived',verified=False,valid=[None,'ongoing'],**({'side':sd_} if sd_ else {})))
# 순번을 다시 매기고, 시작 쪽을 떼어 냈으면 km를 새 시작에서 잰다
for rid in {t_[0] for t_ in _TRIM}:
    L_=sorted((s for s in stops if s['route_id']==rid),key=lambda s:s['seq'])
    b0_=L_[0]['km_cum'] if L_ and L_[0]['km_cum'] else 0
    for i_,s in enumerate(L_):s['seq']=i_;s['km_cum']=dround(s['km_cum']-b0_) if s['km_cum'] is not None else None
_gid={id(s) for s in stops};stop_gaps=[g_ for g_ in stop_gaps if id(g_[0]) in _gid]
junctions+=_trim_j
print('합류점에서 끝낸 옛 경로·지선 계통',_TRIM)
# 계통의 정차 기간 가운데 그 계통 칸이 그날 그 역에 하나도 닿지 않는(칸 수명이 영업·운휴가 아닌) 기간은, 같은 노선의 다른 계통이 그날 그 역에 서고
# 그 계통 칸이 그날 닿으면 그쪽 정차다. 이 계통에서는 그 기간을 서지 않은 때(route_stop_gap)로 둔다 (사용자 결정 2026-12-06, 9회차 결정 2-8 (가)).
# 새 선로로 바뀐 구간(函館本線 納内–伊納 등)의 양 끝 역은 본 계통의 다른 칸이 그날도 닿아 본 계통에 남는다. 그 사이는 옛 선형 계통이 잇는다(감사 K63)
def _ivs_union(iv):
    out=[]
    for a,b in sorted(iv):
        if a>=b:continue
        if out and a<=out[-1][1]:out[-1]=(out[-1][0],max(out[-1][1],b))
        else:out.append((a,b))
    return out
def _ivs_minus(A,B):
    out=[]
    for a,b in A:
        cur=a
        for c,d in _ivs_union(B):
            if d<=cur or c>=b:continue
            if c>cur:out.append((cur,c))
            cur=max(cur,d)
        if cur<b:out.append((cur,b))
    return out
def _reach_iv(rid_,n_):
    return _ivs_union([(_p_lo(r_['valid_from']),_p_hi(r_['valid_to'])) for e in route_edges.get(rid_,[]) if n_ in (e['a'],e['b']) for r_ in _life_by[e['id']] if r_['status'] in ('open','suspended')])
_stop_rows=collections.defaultdict(list)
for s in stops:
    if s['is_stop']:_stop_rows[(routes[s['route_id']]['line'],s['node_id'])].append(s)
_moved28=[]
for s in stops:
    if not s['is_stop']:continue
    rid_=s['route_id'];n_=s['node_id']
    if not route_edges.get(rid_):continue
    off_=_ivs_minus([(_p_lo(s['valid_from']),_p_hi(s['valid_to']))],_reach_iv(rid_,n_))
    if not off_:continue
    cov_=[]
    for o_ in _stop_rows[(routes[rid_]['line'],n_)]:
        if o_ is s or o_['route_id']==rid_:continue
        on_=_ivs_minus([(_p_lo(o_['valid_from']),_p_hi(o_['valid_to']))],[(_p_lo(g_[1]),_p_hi(g_[2])) for g_ in stop_gaps if g_[0] is o_])
        cov_+=[(max(a_,c_,e_),min(b_,d_,f_)) for a_,b_ in off_ for c_,d_ in on_ for e_,f_ in _reach_iv(o_['route_id'],n_) if max(a_,c_,e_)<min(b_,d_,f_)]
    for a_,b_ in _ivs_union(cov_):
        if any(g_[0] is s and _p_lo(g_[1])<=a_ and b_<=_p_hi(g_[2]) for g_ in stop_gaps):continue
        # 정차 기간 끝에 닿은 토막은 정차 행의 날짜 값(범위·끝 없음) 그대로 적는다
        a_=s['valid_from'] if a_<=_p_lo(s['valid_from']) else a_;b_=(s['valid_to'] or 'ongoing') if b_>=_p_hi(s['valid_to']) else b_
        stop_gaps.append((s,a_,b_));_moved28.append((rid_,n_,a_,b_))
print('계통 칸이 닿지 않아 같은 노선 다른 계통 정차로 둔 기간',len(_moved28),_moved28[:10])
# ── 그날 아직 없던 역이 계통 끝이고 그 자리가 같은 노선 선로가 그냥 이어지는 점이면 그날의 기점·종점은 바로 앞 역이다 (사용자 결정 2026-11-21) ──
# 옛 경로·지선 계통을 나중에 생긴 역에서 나눈 경우(키쿠치선 구선은 1995 개업 덴파코센마에에서 나눔)에 그 역이 생기기 전에는 그 자리에 역도 신호장·분기점도 없다.
# 그날 그 점에 닿는 선로가 두 갈래뿐이고 둘 다 계통 노선이면, 그 노선 다른 계통에서 그 점 바로 옆의 역(계통에 없는 역, 쿠로이시)을 그 기간의 기점(종점)으로 붙인다.
# 붙인 행은 그 기간에만 있고(뒤로는 숨김, route_stop_select none) 그 기간 그 칸은 이 계통의 칸이다. 세 갈래 이상(실제 분기점, 신이마미야 1961–1964)이나 다른 노선끼리 만나는 점은 그대로 분기점이다
def _lo(x,end=False):
    if x in (None,'ongoing'):return '9999-12-31' if end else '0000'
    return lohi(x)[0] or ('9999-12-31' if end else '0000')
_LEAD_EIV={}
_LEAD_TAKE={}
_LEAD_BY={}
_fst0={}
for s_ in stops:
    if s_['is_stop']:
        k_=_lo(s_['valid_from'])
        if s_['node_id'] not in _fst0 or k_<_lo(_fst0[s_['node_id']]):_fst0[s_['node_id']]=s_['valid_from']
_SIGW=re.compile(r'(信号場|信号所|分岐点)')
def _sign_days(base=True):
    """그날 이름이 신호장·신호소·분기점이면 신호장이다. 그날 이름은 기간 이름, 그날 기간 이름이 없으면 기본 이름이다 (정체는 그날 이름을 따른다).
    기본 이름은 그 노드가 있던 때를 말해 주지 않으므로, 있던 때를 물을 때는 base=False로 기간 이름만 본다(三岐朝明 1950 개업)"""
    sign=collections.defaultdict(list);days=collections.defaultdict(list)
    for x_ in names:
        if x_['entity_type']=='node' and x_['lang']=='ja' and not x_.get('line'):
            if x_.get('valid_from') or x_.get('valid_to'):days[x_['id']].append((_lo(x_.get('valid_from')),_lo(x_.get('valid_to'),True),bool(_SIGW.search(x_['text']))))
            elif _SIGW.search(x_['text']):days[x_['id']].append(('0000','9999-12-31',None))
    for x_,v_ in days.items():
        dated_=[(a_,b_) for a_,b_,w_ in v_ if w_ is not None]
        for a_,b_,w_ in v_:
            if w_:sign[x_].append((a_,b_))
            elif w_ is None and base:
                # 기본 이름: 기간 이름이 덮지 않는 날만
                iv_=[(a_,b_)]
                for c_,d_ in dated_:
                    iv_=[p_ for f_,t_ in iv_ for p_ in ((f_,min(t_,c_)),(max(f_,d_),t_)) if p_[0]<p_[1]]
                sign[x_]+=iv_
    return sign
_SIGN_DATED=_sign_days(base=False)
_IDP=os.path.join(ROOT,'data','overrides','node_identity.json')
_IDENT=collections.defaultdict(list)
if ovr('node_identity.json') is not None:   # 추적하는 보정 파일: 없으면 여기서 멈춘다 (9회차 B2-06)
    for r_ in json.load(open(_IDP,encoding='utf-8'))['rows']:
        if r_['node'] not in nodes and not _nopatch:err('node_identity_dead',(r_['node'],r_.get('from'),r_.get('to')))
        if r_['node'] in nodes:_IDENT[r_['node']].append((_lo(r_.get('from')),_lo(r_.get('to'),True),{'signal':'signal','junction':'junction','station_no_passenger':'nostop','none':'none','staff_only':'staff'}[r_['kind']]))
def _open0(x_,d_):
    """그날 노드 x_에 닿는 노선 소속 칸 (칸, 노선)"""
    return [(a_['edge_id'],a_['line_id']) for a_ in _attr_at.get(x_,()) if (lohi(a_['valid_from'])[0] or '0000')<=d_<((lohi(a_['valid_to'])[0] or '9999') if a_['valid_to'] not in (None,'ongoing') else '9999')]
_attr_at=collections.defaultdict(list)
for a_ in attr:
    e_=edges.get(a_['edge_id'])
    if e_ and e_['a']!=e_['b']:_attr_at[e_['a']].append(a_);_attr_at[e_['b']].append(a_)
_byr0=collections.defaultdict(list)
for s_ in stops:
    _byr0[s_['route_id']].append(s_)
for L_ in _byr0.values():L_.sort(key=lambda y:y['seq'])
_lead_n=0
for rid_,r_ in sorted(routes.items()):
    L_=_byr0.get(rid_)
    if not L_ or len(L_)<2 or lines.get(r_['line'],{}).get('rule_class')=='hidden':continue
    for side_ in ('start','end'):
        X_=(L_[0] if side_=='start' else L_[-1])
        x_=X_['node_id']
        if x_ not in (r_['from'],r_['to']) or nodes.get(x_,{}).get('kind')!='station' or x_ not in _fst0:continue
        # 옛 선형 계통(route old, 2번안 2026-11-23)이 같은 노선 다른 계통 위에서 끝나면 그 끝은 옛 선로가 붙는 곳이다. 걷기 계산은 노선 단위 보기로
        # 붙는 계통과 함께 하므로 앞 역을 붙이지 않는다 (東北本線 옛 滝沢 선형 끝 渋民 1950 개업: 好摩를 붙이면 好摩에서 花輪線 이어짐이 생김)
        if r_.get('old') and any(y2['node_id']==x_ for q2,L2 in _byr0.items() if q2!=rid_ and routes[q2]['line']==r_['line'] and not routes[q2].get('old') for y2 in L2):continue
        f0_=min((_lo(y['valid_from']) for y in L_))
        fs_=_lo(_fst0[x_])
        d_=max(f0_,FLOOR)
        if d_>=fs_:continue
        if any(a_<fs_ and d_<b_ for a_,b_,k_ in _IDENT.get(x_,()) if k_ not in (None,'none')) or any(a_<fs_ and d_<b_ for a_,b_ in _SIGN_DATED.get(x_,())):continue
        op_=_open0(x_,d_)
        if len({e for e,_ in op_})!=2 or any(l_!=r_['line'] for _,l_ in op_):continue
        mine_={y['node_id'] for y in L_}
        best_=None
        for rid2_,L2_ in sorted(_byr0.items()):
            if rid2_==rid_ or routes[rid2_]['line']!=r_['line']:continue
            for i_,y2_ in enumerate(L2_):
                if y2_['node_id']!=x_:continue
                for j_ in (i_-1,i_+1):
                    if not 0<=j_<len(L2_):continue
                    yy_=L2_[j_]
                    if yy_['node_id'] in mine_:continue
                    ee_=[e for e in route_edges.get(rid2_,()) if {e['a'],e['b']}=={x_,yy_['node_id']} and e['id'] in {k for k,_ in op_}]
                    if not ee_ or _lo(yy_['valid_from'])>=fs_ or (yy_['valid_to'] not in (None,'ongoing') and _lo(yy_['valid_to'])<=d_):continue
                    best_=best_ or (yy_,ee_[0])
        if not best_:continue
        yy_,e_=best_
        k_=kms.get(e_['id'])
        km_=None if X_['km_cum'] is None or k_ is None else dround(X_['km_cum']-k_ if side_=='start' else X_['km_cum']+k_)
        vf_=yy_['valid_from'] if _lo(yy_['valid_from'])>f0_ else min((y['valid_from'] for y in L_),key=_lo)
        # 앞 역 행은 이 계통의 그 끝 행보다 오래가지 않는다. 끝 노드가 이 계통이 끝난 뒤에야 다른 계통에서 처음 서면(伊敷線 옛 선로 新照院: 옛 계통 끝 1952-08-10,
        # 새 선로에서 [1952-08-10..1962-12-31]부터 정차) 앞 역 행이 계통 끝을 넘어 남았다 (9회차 DB-09)
        lu_=X_['valid_to'] if X_['valid_to'] not in (None,'ongoing') and _lo(X_['valid_to'])<=_lo(_fst0[x_]) else _fst0[x_]
        row_=dict(route_id=rid_,seq=0,node_id=yy_['node_id'],km_cum=km_,is_stop=yy_['is_stop'],valid_from=vf_,valid_to=lu_,lead_until=lu_)
        if side_=='start':
            for y in L_:y['seq']+=1
            row_['seq']=0;L_.insert(0,row_)
        else:
            row_['seq']=L_[-1]['seq']+1;L_.append(row_)
        stops.append(row_)
        route_edges[rid_]=list(route_edges.get(rid_,()))+[e_]
        _LEAD_EIV[(rid_,e_['id'])]=(vf_,lu_)
        # 그 기간 그 칸은 이 계통 몫이다. 칸을 빌려 준 같은 노선 계통에서는 그 기간 빼서 그쪽 끝도 앞 역이 되게 한다(키쿠치선 본선 1995 전 끝 쿠로이시)
        for rid3_ in [q_ for q_ in _byr0 if q_!=rid_ and routes[q_]['line']==r_['line'] and any(e3['id']==e_['id'] for e3 in route_edges.get(q_,()))]:
            _LEAD_TAKE[(rid3_,e_['id'])]=(vf_,lu_);_LEAD_BY[(rid3_,e_['id'])]=rid_
        _lead_n+=1;WARN['lead_rows'].append((rid_,side_,x_,yy_['node_id'],vf_,lu_))
print('그날 없던 끝 역 대신 앞 역을 기점으로',_lead_n,WARN['lead_rows'][:10])
# 오늘 영업하는 계통의 km 원점은 공식 기점(오늘 서는 첫 공개 정차역)이다. 기점 쪽 구간이 폐지돼 원점이 폐역이면(石川線 白菊町, 京津線 京津三条,
# 播但線 飾磨港) 첫 현행 정차역을 0.0으로 옮기고 폐지 구간은 음수 km로 둔다 (2회차 종합 K20). 원점이 숨은 분기점·신호장이거나 그 역의 선로가 아직 살아 있으면 그대로다
_ROUTE_ORIGIN=[]
_SPAB={(x_['a'],x_['b']) for x_ in _SPLITP if not x_.get('normal')}
_bys=collections.defaultdict(list)
for s in stops:
    _bys[s['route_id']].append(s)
for L_ in _bys.values():L_.sort(key=lambda s:s['seq'])
# 원점 역이 「이 노선」의 현행 정차역이면 그대로 둔다. 다른 노선이 지금 서는 역이라도 이 노선이 그 역을 더 쓰지 않으면 원점을 옮긴다(徳島線 三縄·阿波池田 → 佃 0.0)
_curnode={(routes[s['route_id']]['line'],s['node_id']) for s in stops if s['is_stop'] and s['valid_to']=='ongoing'}
for rid_,L_ in _bys.items():
    r_=routes[rid_]
    # 지선·옛 경로 계통(branch)의 km는 그 계통 안의 위치라 공식 기점과 관계없다
    if r_.get('closed') or r_.get('role')!='main':continue
    h_=L_[0]
    # 나뉜 역(split_period)으로 계통 머리에 붙인 a(같은 km 점 칸, 京津線 三条 1949–1987)는 그 기간 b(京津三条)의 자리다. 기점 판정은 b로 한다.
    # a가 지금 다른 노선 정차역이어도 나뉜 역 규칙이 km 원점을 옮기지 않는다 (11회차 F1: 京津線 御陵 3.7 → 0.0)
    while len(L_)>L_.index(h_)+1 and (h_['node_id'],L_[L_.index(h_)+1]['node_id']) in _SPAB and L_[L_.index(h_)+1]['km_cum']==h_['km_cum']:h_=L_[L_.index(h_)+1]
    # 머리 행이 서지 않는 행이어도(넘겨준 옛 구간의 끝, 徳島線 三縄) 역이면 같다. 숨은 분기점·신호장은 그대로다
    if h_['valid_to'] in (None,'ongoing') or nodes[h_['node_id']]['kind']!='station' or (r_['line'],h_['node_id']) in _curnode:continue
    c_=next((s for s in L_ if s['is_stop'] and s['valid_to']=='ongoing'),None)
    if not c_ or c_['km_cum'] is None or c_['km_cum']<=.05:continue
    if any(a_['valid_to']=='ongoing' for e in route_edges[rid_] if h_['node_id'] in (e['a'],e['b']) for a_ in _RA[(r_['line'],e['id'])]):continue
    base_=c_['km_cum']
    for s in L_:s['km_cum']=dround(s['km_cum']-base_)
    _ROUTE_ORIGIN.append((rid_,h_['node_id'],c_['node_id'],base_))
print('현행 기점으로 옮긴 km 원점',len(_ROUTE_ORIGIN),_ROUTE_ORIGIN[:20])
# 한 노드에 겹쳐 있던 다른 시설(노면 정류장–철도역 등)을 노선별로 나눈다 (data/overrides/node_split.json, 재설계 통합 int_identity).
# 정차·선로·분기 기록을 원 노드로 다 만든 뒤 move_lines 노선 쪽만 새 노드로 바꾼다. 좌표가 없으면 원 노드 좌표,
# 이름이 원 노드와 같으면 원 노드의 한국어·영어 이름을 함께 쓰고, 다르면 일본어만 둔다(아래 ja_as_is가 채운다).
# 역 문서 乗換 근거(hub_evidence)는 원 노드 ID에 붙은 것이라 새 노드에 물려주지 않는다
SPLIT={}      # (노선, 원 노드) -> 새 노드
SPLIT_OF={}   # 새 노드 -> 원 노드
_eln=collections.defaultdict(set)
for a_ in attr:_eln[a_['edge_id']].add(a_['line_id'])
_nm_of=collections.defaultdict(list)
for x_ in names:
    if x_['entity_type']=='node':_nm_of[x_['id']].append(x_)
_pos_of={p_['node']:p_ for p_ in positions}
_NFIX=ovr('node_fix.json')
import en_rules as _enrE
_EN_OFF=_enrE.load_official()
_OLDFIX=ovr('old_names_fix.json')
_RNH=ovr('renames_hand.json')
_rn5_=os.path.join(ROOT,'data','overrides','renames_n05.json')
_RN05=ovr('renames_n05.json')
for x_ in ovr('node_split.json'):
    n_,new_=x_['node'],x_['new_id'];mv_=set(x_['move_lines'])
    if n_ not in nodes or mv_-set(lines):
        if not _nopatch:err('node_split_unknown',n_)
        continue
    if new_ in nodes:err('node_split_taken',new_);continue
    hit_=[s for s in stops if s['node_id']==n_ and routes[s['route_id']]['line'] in mv_]
    if not hit_:err('node_split_unused',n_);continue
    # keep_lines는 원 노드에 남는 노선이다. 원 노드에 서는 노선은 keep_lines와 move_lines로 빠짐없이 갈려야 한다(새 노선이 서면 어느 쪽인지 정하게, 10회차 W6-B).
    # 이 자리에서 아직 정차가 없는 노선(화물선·뒤에 붙는 계통)이 keep_lines에 있는 것은 괜찮다
    kp_=set(x_.get('keep_lines') or [])
    st_={routes[s['route_id']]['line'] for s in stops if s['node_id']==n_}
    if kp_&mv_ or (st_-mv_)-kp_:err('node_split_keep_lines',(n_,sorted(kp_&mv_),sorted((st_-mv_)-kp_)))
    for l_ in mv_:SPLIT[(l_,n_)]=new_
    SPLIT_OF[new_]=n_
    nd_=dict(nodes[n_],id=new_,pref=x_['pref'])
    # 같은 group으로 두지 않는 쌍(함께 영업한 적 없는 다른 시스템)은 새 group
    if x_['new_group']!=nodes[n_].get('group'):
        if any(m.get('group')==x_['new_group'] for m in nodes.values()):err('node_split_group_taken',x_['new_group'])
        nd_['group']=x_['new_group']
        if not any(g['id']==x_['new_group'] for g in groups):groups.append(dict(id=x_['new_group']))
    nodes[new_]=nd_
    for s in hit_:s['node_id']=new_
    # 선로 끝: 그 edge에 멤버십이 있는 노선(없으면 seed_line)이 모두 옮길 노선일 때만 바꾼다. 두 쪽이 함께 쓰는 edge는 원 노드에 두고 알린다
    for e in list(adj[n_]):
        ls_=_eln[e['id']] or {e.get('seed_line')}-{None}
        if not ls_&mv_:continue
        if ls_-mv_:WARN['node_split_edge_shared'].append((n_,e['id'],sorted(ls_-mv_)));continue
        for k_ in ('a','b'):
            if e[k_]==n_:e[k_]=new_
        adj[n_].remove(e);adj[new_].append(e)
    pp_=x_.get('position');p0_=_pos_of.get(n_)
    # 새 노드 ID로 이미 좌표 행(손 보정 위치의 precise 승강장 점 등)이 있으면 그것을 쓴다. 나눔 행의 대략 좌표를 한 번 더 넣지 않는다 (熊野前·富山駅 K37)
    if any(q_['node']==new_ for q_ in positions):pass
    elif pp_ and source_on(pp_.get('source','n05')):positions.append(dict(node=new_,lat=pp_['lat'],lon=pp_['lon'],quality='approx',checked=(p0_ or {}).get('checked'),source=pp_.get('source')))
    elif p0_:positions.append(dict(p0_,node=new_,quality='approx' if p0_.get('lat') is not None else p0_.get('quality')))   # 원 노드 좌표를 빌린 것이라 approx
    same_=next((y['text'] for y in _nm_of[n_] if y['lang']=='ja' and not y.get('line') and not y.get('valid_from') and not y.get('valid_to')),None)==x_['name_ja']
    # 새 노드(옮길 노선 쪽 시설)가 선 기간. 원 노드의 옛 이름은 이 기간 안에서 끝난 것만 새 노드의 옛 이름이다.
    # 새 시설이 닫힌 뒤까지 이어진 이름(都電 日本橋가 1972 끝난 뒤 1989까지 지하철 쪽 江戸橋, 名古屋城 정류장 1971 뒤 市役所 ~2023)은 원 시설의 이력이다
    nlo_=min((_p_lo(h_['valid_from']) for h_ in hit_),default='0000-00-00');nhi_=max((_p_hi(h_['valid_to']) for h_ in hit_),default='9999-12-31')
    def _mine(y):
        a_=_p_lo(y.get('valid_from'));b_=_p_hi(y.get('valid_to')) if y.get('valid_to') else '9999-12-31'
        return a_<nhi_ and b_>nlo_ and (not y.get('valid_to') or (lohi(y['valid_to'])[0] or '9999')<=nhi_)
    for y in list(_nm_of[n_]):
        # 노선별 이름(그 노선에서만 쓰는 표기)은 그 노선 쪽 노드로 옮긴다
        if y.get('line') in mv_:y['id']=new_
        elif y.get('line'):continue
        elif (y.get('valid_from') or y.get('valid_to')) and _mine(y):names.append(dict(y,id=new_))
        elif same_ and not y.get('valid_from') and not y.get('valid_to'):names.append(dict(y,id=new_))
    if not same_:
        names.append(dict(entity_type='node',id=new_,lang='ja',text=x_['name_ja'],source='node_split',**({'kana':x_['kana'],'reading_source':'hand:node_split'} if x_.get('kana') else {})))
        # 읽기가 있으면 한국어·영어도 행에 둔다. 없으면 아래 ja_as_is가 일본어 표기를 쓴다
        for lg_ in ('ko','en'):
            if x_.get(lg_):names.append(dict(entity_type='node',id=new_,lang=lg_,text=x_[lg_],source='node_split'))
    # 감사에서 고친 이름(node_fix.json)은 생성기(gen_source)가 이름에 얹는데, 나눈 노드는 여기서 생겨 그 단계를 못 거친다. 같은 규칙으로 얹는다
    # (伊予鉄 大手町線 大手町駅前: 원 노드 이름 大手町을 물려받은 뒤 node_fix의 ja로)
    f_=_NFIX.get(new_);chg_=False
    if f_:
        # 검색 별칭(공식 이름과 다른 통칭·옛 표기, 2회차 종합 U07·U19)도 생성기 단계를 못 거친 나눈 노드에 얹는다 (港区役所前·長町北町·四番町八丁目)
        for a_ in f_.get('aliases') or []:aliases.append(dict(entity_type='node',id=new_,lang='ko' if re.search(r'[가-힣]',a_) else 'ja',text=a_,kind='alias'))
        for y in names:
            if y['entity_type']!='node' or y['id']!=new_ or y.get('line') or y.get('valid_from') or y.get('valid_to'):continue
            if y['lang']=='ja':
                if 'kana' in f_:y['kana']=f_['kana'];y['reading_source']='hand:node_fix'
                if f_.get('ja') and f_['ja']!=y['text']:
                    aliases.append(dict(entity_type='node',id=new_,lang='ja',text=y['text'],kind='noritsubushi'));y['text']=f_['ja'];y['source']='hand';chg_=True
                    # 물려받은 읽기는 원 노드 이름의 읽기다. 새 표기의 읽기를 함께 주지 않았으면 비운다
                    if 'kana' not in f_:y.pop('kana',None);y.pop('reading_source',None)
            elif f_.get(y['lang']):y['text']=f_[y['lang']];y['source']='hand'
        _hv={y['lang'] for y in names if y['entity_type']=='node' and y['id']==new_ and not y.get('line') and not y.get('valid_from') and not y.get('valid_to')}
        for lg_ in ('ko','en'):
            if f_.get(lg_) and 'ja' in _hv and lg_ not in _hv:names.append(dict(entity_type='node',id=new_,lang=lg_,text=f_[lg_],source='hand'))
        # 일본어만 고쳤으면 원 노드에서 물려받은 한국어·영어(大手町의 오테마치)는 다른 이름의 것이라 지우고 일본어 표기 그대로(ja_as_is)로 둔다
        # 읽기를 지운 행(kana null, 다른 역 읽기를 빌려 온 것)도 그 읽기로 만든 한국어·영어를 지운다 (생성기 node_fix 규칙과 같음, 9회차 N)
        if (chg_ and not f_.get('kana')) or ('kana' in f_ and f_['kana'] is None):
            names[:]=[y for y in names if not (y['entity_type']=='node' and y['id']==new_ and y['lang'] in ('ko','en') and y.get('source')!='hand' and not y.get('line') and not y.get('valid_from') and not y.get('valid_to'))]
    # 공식 영어 이름(en_official)은 나눈 노드에도 가장 앞선다. 생성기 fix_nodes와 같은 순서로 node_split·node_fix의 손 영어보다 먼저다.
    # 지금 이름과 같은 표기인 노선별 행에도 건다. 덮인 손 표기는 검색 별칭으로 남긴다 (富山駅 地鉄 Toyama Station·大手町駅前 伊予鉄 Otemachi Station, 5회차 2026-11-26)
    _ov_=_EN_OFF.get(new_)
    if _ov_:
        _jl_={(y.get('line'),y.get('valid_from'),y.get('valid_to')):y['text'] for y in names if y['entity_type']=='node' and y['id']==new_ and y['lang']=='ja'}
        _jn_=_jl_.get((None,None,None))
        for y in names:
            if y['entity_type']!='node' or y['id']!=new_ or y['lang']!='en' or y.get('valid_from') or y.get('valid_to'):continue
            if y.get('line') and _jl_.get((y.get('line'),None,None),_jn_)!=_jn_:continue
            if y['text']!=_ov_['en']:aliases.append(dict(entity_type='node',id=new_,lang='en',text=y['text'],kind='alias'))
            y['text']=_ov_['en'];y['source']='official'
    # 사람이 고친 옛 이름(old_names_fix.json의 「새 노드|옛 이름」 행)도 생성기가 못 거친 나눈 노드에 같은 뜻으로 얹는다.
    # null이면 그 옛 이름 행(같은 기간의 한국어·영어 포함)을 빼고, [이름, 시작, 끝]이면 그 행을 그 값으로 두거나 없으면 더한다 (大手町駅前의 옛 이름 江戸町駅前)
    for k_,v_ in _OLDFIX.items():
        nd_,_,t_=k_.partition('|')
        if nd_!=new_ or not t_:continue
        hit2_=[y for y in names if y['entity_type']=='node' and y['id']==new_ and y['lang']=='ja' and not y.get('line') and y.get('valid_to') and y['text']==t_]
        per_={(y.get('valid_from'),y.get('valid_to')) for y in hit2_}
        names[:]=[y for y in names if not (y['entity_type']=='node' and y['id']==new_ and not y.get('line') and (y.get('valid_from'),y.get('valid_to')) in per_ and (y['lang']!='ja' or y['text']==t_))]
        if isinstance(v_,list) and v_[2]:names.append(dict(entity_type='node',id=new_,lang='ja',text=v_[0],source='hand',valid_from=v_[1],valid_to=v_[2]))
    # 손 개칭(renames_hand)·N05 연도 개칭(renames_n05)도 새 노드 ID 행은 생성기가 못 본다(都電 麻布十番의 옛 이름 一ノ橋, 月島의 月島通八丁目). 같은 글자 행이 없을 때 더한다.
    # 손 개칭의 4번째 원소는 그 노선에서만 쓴 이름이다(N05 행의 4번째 원소는 N05 역 ID라 노선이 아니다)
    _have=collections.defaultdict(list)
    for y in names:
        if y['entity_type']=='node' and y['id']==new_ and y['lang']=='ja':_have[y['text']].append(y)
    for src_,rows_ in (('hand',_RNH.get(new_) or []),('n05',_RN05.get(new_) or [])):
        for r_ in (rows_ if isinstance(rows_,list) else []):
            if not isinstance(r_,list):continue
            old_,f_,to_=r_[:3];ln_=(r_[3] if len(r_)>3 and src_=='hand' else None)
            if not old_ or not to_ or (ln_ and ln_ not in lines):continue
            if any(y.get('line')==ln_ and (src_=='n05' or y.get('valid_to')==to_) for y in _have.get(old_,[])):continue
            if old_ in _have:
                # 같은 글자 옛 이름이 다른 기간으로 있으면 손 값이 이긴다(N05 연 범위는 덮지 않음)
                if src_=='n05':continue
                # 기간이 겹치는 행만 바꾼다. 같은 이름을 두 시기에 쓴 정류장(長町北町 ~1942·1967~70)의 앞 시기를 지우지 않는다
                names[:]=[y for y in names if not (y['entity_type']=='node' and y['id']==new_ and y['lang']=='ja' and y['text']==old_ and y.get('line')==ln_ and y.get('valid_to') and _p_lo(y.get('valid_from'))<_p_hi(to_) and (_p_lo(f_) if f_ else '0000-01-01')<_p_hi(y['valid_to']))]
            y_=dict(entity_type='node',id=new_,lang='ja',text=old_,source='hand' if src_=='hand' else 'n05',valid_from=f_,valid_to=to_,**({'line':ln_} if ln_ else {}))
            names.append(y_);_have[old_]=[y for y in _have.get(old_,[]) if y.get('line')!=ln_ or not y.get('valid_to') or src_=='n05']+[y_]
    for j in junctions:
        if j.get('at')==n_ and j['line'] in mv_:j['at']=new_
    for r in routes.values():
        if r['line'] in mv_:
            r['from']=new_ if r['from']==n_ else r['from'];r['to']=new_ if r['to']==n_ else r['to']
            if r.get('via'):r['via']=[new_ if v==n_ else v for v in r['via']]
    for s_ in services:
        for ei_,ed_ in enumerate(s_['editions']):
            mvd_=[p_ for p_ in ed_['parts'] if routes.get(p_.get('route'),{}).get('line') in mv_]
            for p_ in mvd_:
                for k_ in ('from','to'):
                    if p_.get(k_)==n_:p_[k_]=new_
            # 정차역은 옮긴 노선의 부분에서는 새 노드다. 옮기지 않은 부분도 있으면 둘 다 두고 경로에 없는 쪽을 나중에 뺀다
            if mvd_ and n_ in (ed_.get('stops') or []):
                keep_=len(mvd_)<len(ed_['parts'])
                ed_['stops']=[y_ for x_ in ed_['stops'] for y_ in ((x_,new_) if x_==n_ and keep_ else (new_,) if x_==n_ else (x_,))]
                if keep_:_svc_split_extra.update({(s_['id'],ei_,n_),(s_['id'],ei_,new_)})
    for a_ in archive:
        if a_.get('kind')=='stop' and a_.get('line') in mv_:
            for k_ in ('after','before'):
                if a_.get(k_)==n_:a_[k_]=new_
print('나눈 노드',len(SPLIT_OF))
# 손 개칭의 노선 전용 행(4번째 원소) 가운데 노선이 컴파일 단계에서 생기는 것(사건 보정 이관으로 만드는 弘南 黒石線)은 생성기가 못 넣는다. 같은 글자·같은 노선 행이 없으면 여기서 더한다 (2회차 회귀 tohoku_1-015, 2026-11-13)
_late=0
_LATE_KANA=Traced({k:v['kana'] for k,v in ovr('old_names_kana.json').items() if v.get('kana')})
import en_rules as _enr0
_EN_OFF=_enr0.load_official()
for nd_,rows_ in _RNH.items():
    if nd_.startswith('_') or nd_ not in nodes or not isinstance(rows_,list):continue
    for r_ in rows_:
        if not isinstance(r_,list) or not r_[0] or not r_[2]:continue
        ln_=r_[3] if len(r_)>3 else None
        if ln_ and ln_ not in lines:continue
        # 사람이 빼기로 한 이름(old_names_fix null)은 여기서도 다시 넣지 않는다
        if not ln_ and nd_+'|'+r_[0] in _OLDFIX and _OLDFIX[nd_+'|'+r_[0]] is None:continue
        # 생성 단계 ID와 공개 ID가 다른 노드(새 ID로 잠근 京津 東山三条)의 손 개칭도 생성기가 못 본다. 같은 글자 행이 하나도 없고 지금 이름과도 다를 때만 더한다
        if any(y['entity_type']=='node' and y['id']==nd_ and y['lang']=='ja' and y['text']==r_[0] and (y.get('line')==ln_ or not ln_) for y in names):continue
        if not ln_ and any(y['entity_type']=='node' and y['id']==nd_ and y['lang']=='ja' and y['text']==r_[0] for y in names):continue
        _lk={'line':ln_} if ln_ else {}
        # 읽기는 사람이 확인한 옛 이름 읽기(old_names_kana)에서만 가져온다. 있으면 한국어·영어도 생성기와 같은 규칙으로 만든다 (K14, 2026-11-14)
        _kk=_LATE_KANA.get(nd_+'|'+r_[0])
        names.append(dict(entity_type='node',id=nd_,lang='ja',text=r_[0],source='hand',valid_from=r_[1],valid_to=r_[2],**({'kana':_kk,'reading_source':'hand:old_names_kana'} if _kk else {}),**_lk));_late+=1
        if _kk:
            # 나무위키 표(data/imports)는 깨끗한 체크아웃에 없다. 빌드마다 같은 이름이 나오게 규칙 표기만 쓴다(아래 계통 이름 채우기와 같음)
            import ko as _ko1,en_rules as _en1
            names.append(dict(entity_type='node',id=nd_,lang='ko',text=_ko1.station(_kk,r_[0]),source='rule',valid_from=r_[1],valid_to=r_[2],checked=TODAY,**_lk))
            _e1=_en1.station_reading(_kk,r_[0]);_e1=_en1.fix_station(r_[0],_kk,_e1,{}) or _e1
            # 그 이름의 공식 영어(en_official 「노드|이름」 열쇠)가 있으면 규칙보다 앞선다(浜町アーケード Hamano-machi Arcade, 10-2회차)
            _eo1=_EN_OFF.get(nd_+'|'+r_[0])
            names.append(dict(entity_type='node',id=nd_,lang='en',text=_eo1['en'] if _eo1 else _e1,source='official' if _eo1 else 'rule',valid_from=r_[1],valid_to=r_[2],**_lk))
print('생성기가 못 본 손 개칭 행',_late)
# 사람이 확인한 옛 이름 읽기(old_names_kana 「노드|옛 이름」)는 출처와 상관없이 그 노드의 같은 글자 기간 행에 붙는다. 생성기(gen_source)는 자기가 낸 행에만 붙여서,
# 보정 행(source_patch)이 더한 노드의 N05 옛 이름(浜松 旭町, 遠州鉄道 옛 新浜松)과 노드 나누기·손 개칭으로 컴파일에서 생긴 행은 읽기가 비었다(10회차 D3 보고, 11회차 S1).
# 읽기를 붙이면 한국어·영어도 생성기와 같은 규칙으로 만든다. 같은 기간의 한국어·영어 행이 이미 있으면 그대로 둔다(아래 「(당시 …)」 병기는 행이 없을 때만 생긴다)
_okfill=[]
_kokey={(y['id'],y['lang'],y.get('line'),y.get('valid_from'),y.get('valid_to')) for y in names if y['entity_type']=='node' and y['lang'] in ('ko','en')}
for y in list(names):
    if y['entity_type']!='node' or y['lang']!='ja' or y.get('kana') or not (y.get('valid_from') or y.get('valid_to') not in (None,'ongoing')):continue
    _kk=_LATE_KANA.get(y['id']+'|'+y['text'])
    if not _kk:continue
    y['kana']=_kk;y['reading_source']='hand:old_names_kana';_okfill.append((y['id'],y['text']))
    import ko as _ko1,en_rules as _en1
    _lk={'line':y['line']} if y.get('line') else {}
    if (y['id'],'ko',y.get('line'),y.get('valid_from'),y.get('valid_to')) not in _kokey:
        names.append(dict(entity_type='node',id=y['id'],lang='ko',text=_ko1.station(_kk,y['text']),source='rule',valid_from=y.get('valid_from'),valid_to=y.get('valid_to'),checked=TODAY,**_lk))
    if (y['id'],'en',y.get('line'),y.get('valid_from'),y.get('valid_to')) not in _kokey:
        _e1=_en1.station_reading(_kk,y['text']);_e1=_en1.fix_station(y['text'],_kk,_e1,{}) or _e1
        _eo1=_EN_OFF.get(y['id']+'|'+y['text'])
        names.append(dict(entity_type='node',id=y['id'],lang='en',text=_eo1['en'] if _eo1 else _e1,source='official' if _eo1 else 'rule',valid_from=y.get('valid_from'),valid_to=y.get('valid_to'),**_lk))
print('옛 이름 읽기 표를 늦게 붙인 기간 행',len(_okfill),_okfill[:10])
# 날짜 없는 폐역 표시(노리츠부시 *)가 만든 정차 끝 범위([정차 시작..선 끝]) 가운데, 계통 칸이 모두 같은 날 닫히고 그 계통의 모든 정차 끝이 같은 꼴로 범위인 선
# (박람회·유원지 선: 横浜博 3선·よみうりランド·ヨカトピア, 역 둘뿐인 鋼索·리프트)은 역마다 따로 닫힌 근거가 없고 선과 함께 끝났다. 정차 끝을 선 끝(그 값이 범위면 그 범위)으로 둔다.
# 여러 역 가운데 한 역만 범위인 노선(玉川遊園)은 노선보다 먼저 닫혔을 수 있어 두지 않는다 (W3 요청 3, 9회차 S)
# 나뉜 역(split_period): b의 날짜 있는 이름 가운데 합친 기간 안에 든 것(그때는 a의 이름)을 뺀다. 손 개칭(위)까지 얹은 뒤에 본다
_spnd=0
for x_ in _SPLITP:
    if x_.get('normal'):continue
    flo_,tlo_=_sp_lo(x_.get('from')),_sp_lo(x_['to'])
    for y in list(names):
        if y['entity_type']!='node' or y['id']!=x_['b'] or not (y.get('valid_from') or y.get('valid_to') not in (None,'ongoing')):continue
        fh_=(lohi(y['valid_from'])[1] or '0000') if y.get('valid_from') else '0000-00-00'
        tl_=(lohi(y['valid_to'])[0] or '9999') if y.get('valid_to') not in (None,'ongoing') else '9999-12-31'
        if fh_>=flo_ and tl_<=tlo_:names.remove(y);_spnd+=1
print('나뉜 역 기간 안의 b 이름 행 뺌',_spnd)
_LINEEND=[]
_lend_by=collections.defaultdict(list)
for r_ in life:_lend_by[r_['edge_id']].append(r_)
for rid_ in sorted({s['route_id'] for s in stops}):
    es_=route_edges.get(rid_) or []
    if not es_:continue
    ends_={max((r_['valid_to'] for r_ in _lend_by[e['id']]),key=lambda v:lohi(v)[1] or '9999') if _lend_by[e['id']] else None for e in es_}
    if len(ends_)!=1:continue
    end_=next(iter(ends_))
    if end_ in (None,'ongoing'):continue
    ss_=[s for s in stops if s['route_id']==rid_ and s['is_stop']]
    if not ss_ or not all(s['valid_to'] and s['valid_to'].startswith('[') and lohi(s['valid_to'])[1]==lohi(end_)[1] and lohi(s['valid_to'])[0]==lohi(s['valid_from'] or '')[0] for s in ss_):continue
    for s in ss_:
        if s['valid_to']!=end_:_LINEEND.append((rid_,s['node_id'],s['valid_to'],end_));s['valid_to']=end_
WARN['stop_end_line_end']=_LINEEND
print('범위 정차 끝을 선 끝으로',len(_LINEEND),_LINEEND[:6])
# 기록 기준일(1950-01-01) 전에 여객 영업이 끝난 정차는 기록 대상이 아니라 열람 전용이다 (DESIGN §4.5·§4.6, 3회차 chubu_3-16·kyushu_2-09, 9회차 S).
# 그 계통의 정차 행(정차 끝이 확실히 1950-01-01 이전, 서지 않은 때로 나뉜 토막도 모두 그 전)은 지나가기만 하는 행(is_stop 0)으로 두고(노드는 선로를 가르는 데 필요해 남김)
# 같은 자리에 열람 전용 역(archive stop)을 만든다: ID a_+노드 ID 꼬리, 앞뒤는 그 계통의 가장 가까운 공개 정차역, km는 계통 km, 이름은 노드의 지금 이름(일본어·읽기·한국어·영어).
# 계통 끝 정차가 이렇게 바뀌고 그 끝 칸의 영업이 모두 기준일 전에 끝났으면(西鉄 大牟田市内線 旭町–栄町駅前 1949 휴지·1954 폐지) 그 칸은 계통에서 떼고
# 판에서 뺀다(어느 계통에도 없고 기준일 뒤 영업이 없는 칸). 같은 노드가 다른 계통에서 1950 뒤에도 서면 노드는 공개로 남고, 어디서도 서지 않으면 공개 노드에서 빠져 id_redirect가 열람 전용 ID로 잇는다
_PRE50=[];_PRE50_RED=[];_PRE50_TRIM=[];_pre50_nodes=set()
_bys50=collections.defaultdict(list)
for s in stops:
    _bys50[s['route_id']].append(s)
_arch_ids={a['id'] for a in archive}
_nm50=collections.defaultdict(list)
for x in names:
    if x['entity_type']=='node' and not x.get('line') and not x.get('valid_from') and not x.get('valid_to'):_nm50[x['id']].append(x)
for rid_,L_ in sorted(_bys50.items()):
    L_.sort(key=lambda s:s['seq'])
    for i_,s in enumerate(L_):
        if not s['is_stop'] or s['valid_to'] in (None,'ongoing') or (lohi(s['valid_to'])[1] or '9999')>FLOOR:continue
        if nodes[s['node_id']]['kind']!='station':continue
        pv_=next((y['node_id'] for y in reversed(L_[:i_]) if y['is_stop'] and (y['valid_to'] in (None,'ongoing') or (lohi(y['valid_to'])[1] or '9999')>FLOOR)),None)
        nx_=next((y['node_id'] for y in L_[i_+1:] if y['is_stop'] and (y['valid_to'] in (None,'ongoing') or (lohi(y['valid_to'])[1] or '9999')>FLOOR)),None)
        aid_='a_'+s['node_id'][2:]
        if aid_ in _arch_ids:aid_=aid_+'_'+rid_[2:]
        _arch_ids.add(aid_)
        archive.append(dict(kind='stop',id=aid_,line=routes[rid_]['line'],route=rid_,after=pv_,before=nx_,opened=s['valid_from'],closed=s['valid_to'],km=s['km_cum'],source='rule:pre1950_stop',_node=s['node_id']))
        for x in _nm50[s['node_id']]:
            if x['lang'] in ('ja','ko','en'):names.append(dict({k:v for k,v in x.items() if k in ('lang','text','kana','source','checked')},entity_type='archive',id=aid_))
        s['is_stop']=0;_PRE50.append((rid_,s['node_id'],aid_,s['valid_to']))
    # 계통 끝 칸 떼기: 끝 정차가 열람 전용이 되었고 그 끝 칸의 영업 행이 모두 기준일 전에 끝났으면
    for end_ in (0,-1):
        L2_=[y for y in L_ if y in stops]
        if len(L2_)<3:break
        h_=L2_[end_]
        if h_['is_stop']:continue
        es_=[e for e in route_edges[rid_] if h_['node_id'] in (e['a'],e['b'])]
        if len(es_)!=1:continue
        e_=es_[0];ra_=[a for a in attr if a['edge_id']==e_['id']]
        if not ra_ or any(a['valid_to'] in (None,'ongoing') or (lohi(a['valid_to'])[1] or '9999')>FLOOR for a in ra_):continue
        if any(e_ in route_edges[q_] for q_ in route_edges if q_!=rid_):continue
        route_edges[rid_]=[e for e in route_edges[rid_] if e is not e_]
        # 칸 자체를 판에서 뺀다: 기준일 뒤 여객 영업이 없고 어느 계통에도 없는 칸은 기록·분모·지도 어디에도 쓰이지 않는다(열람 전용 역이 그 자리를 보인다)
        _drop50={id(a) for a in ra_}
        attr[:]=[a for a in attr if id(a) not in _drop50]
        life[:]=[r9 for r9 in life if r9['edge_id']!=e_['id']]
        edges.pop(e_['id'],None);kms.pop(e_['id'],None)
        nn_=other(e_,h_['node_id'])
        stops=[y for y in stops if y is not h_]
        r_=routes[rid_]
        for k_ in ('from','to'):
            if r_[k_]==h_['node_id']:r_[k_]=nn_
        _PRE50_TRIM.append((rid_,h_['node_id'],e_['id']))
        _pre50_nodes.add(h_['node_id'])
        L_=[y for y in L_ if y is not h_]
    if any(t_[0]==rid_ for t_ in _PRE50_TRIM):
        L3_=sorted((y for y in stops if y['route_id']==rid_),key=lambda y:y['seq'])
        b0_=L3_[0]['km_cum'] if L3_ and L3_[0]['km_cum'] else 0
        for j_,y in enumerate(L3_):y['seq']=j_;y['km_cum']=dround(y['km_cum']-b0_) if y['km_cum'] is not None else None
        for a in archive:
            if a.get('route')==rid_ and a.get('source')=='rule:pre1950_stop' and a.get('km') is not None:a['km']=dround(a['km']-b0_)
_gid={id(s) for s in stops};stop_gaps=[g_ for g_ in stop_gaps if id(g_[0]) in _gid]
_still50={s['node_id'] for s in stops if s['is_stop']}
# 다른 열람 전용 역의 앞뒤가 이번에 열람 전용이 된 노드면(그 계통에서) 그 열람 전용 ID로 잇는다(DESIGN §4.5 after는 열람 전용 ID도 된다)
_a50={(r_,n_):a_ for r_,n_,a_,_ in _PRE50}
for a in archive:
    if a.get('kind')!='stop' or a.get('source')=='rule:pre1950_stop':continue
    for k_ in ('after','before'):
        if (a.get('route'),a.get(k_)) in _a50:a[k_]=_a50[(a['route'],a[k_])]
_PRE50_RED=sorted({(n_,a_) for _,n_,a_,_ in _PRE50 if n_ not in _still50})
# 칸을 뗀 노드에 다른 칸도 정차도 없으면 노드도 없앤다(역은 열람 전용 행이 갖는다)
for n_ in sorted(_pre50_nodes):
    if not any(n_ in (e_['a'],e_['b']) for e_ in edges.values()) and not any(y['node_id']==n_ for y in stops):
        nodes.pop(n_,None);positions[:]=[p_ for p_ in positions if p_['node']!=n_];names[:]=[x_ for x_ in names if not (x_['entity_type']=='node' and x_['id']==n_)]
WARN['pre1950_stop_archived']=_PRE50
print('기준일 전에 끝난 정차를 열람 전용으로',len(_PRE50),'공개 노드에서 빠짐',len(_PRE50_RED),'계통 끝 칸 뗌',_PRE50_TRIM)
# 끝 역이 km를 모르는 仮乗降場·臨時駅이면(小松島港: 小松島駅 구내, 공식 営業キロ는 中田–小松島 1.9 km) 그 끝 칸은 분모 밖이다.
# DESIGN §4.5 「끝 역이면 이웃 역 자리」의 뜻(분모 불변)과 불변식(0.05 km 미만 칸 0개)을 함께 지킨다 (2회차 종합 U18)
_EST0={(x['route'],SPLIT.get((routes.get(x['route'],{}).get('line'),x['node']),x['node'])) for x in load('stops')}
_ssp0=os.path.join(ROOT,'data','overrides','stop_status.json')
_TEMPN={x['node'] for x in ovr('stop_status.json')}
_endx=[]
for rid_,L_ in _bys.items():
    if not L_:continue
    for h_ in (L_[0],L_[-1]):
        if not h_['is_stop'] or (rid_,h_['node_id']) not in _EST0 or h_['node_id'] not in _TEMPN:continue
        l_=routes[rid_]['line']
        # 그 노선 선로의 막다른 끝일 때만 (옛 경로 계통의 끝이 본선 역인 경우는 아니다)
        if sum(1 for e in adj[h_['node_id']] if e['id'] in line_e[l_])!=1:continue
        for e in route_edges[rid_]:
            if h_['node_id'] not in (e['a'],e['b']):continue
            for a_ in attr:
                if a_['edge_id']==e['id'] and a_['line_id']==l_ and a_['denominator_class']=='normal':a_['denominator_class']='extra';_endx.append((rid_,e['id']))
print('km 모르는 仮·臨 끝 역 칸을 분모 밖으로',_endx)
# 기록 기준일(1950-01-01) 전에 끝난 여객 영업 행은 기록할 수 없어 분모 밖이다(DESIGN §4.6 「기준일 이전 폐지」: 불가·제외).
# 날짜 모름 기록은 그 칸에도 크레딧을 주므로(불변식 2: 크레딧은 분모 단위 안) 단위가 없는 hidden이 아니라 extra로 둔다 (大阪市電 西野田線 1932 비영업선화, 2회차 종합 K35)
_pre1950=[]
for a_ in attr:
    if a_['denominator_class']=='normal' and a_['valid_to'] not in (None,'ongoing') and (lohi(a_['valid_to'])[1] or '9999')<=FLOOR:
        a_['denominator_class']='extra';_pre1950.append((a_['edge_id'],a_['line_id'],a_['valid_to']))
print('기준일 전에 끝난 영업 행을 분모 밖으로',len(_pre1950),_pre1950[:10])
# 분모
def overlap_year(a,y):
    # 그해에 확실히 영업한 행만. 날짜가 애매하면 판정 불가로 빠진다 (DESIGN §5.4)
    return year_status(a['valid_from'],a['valid_to'],y)=='yes'
def active_on(a,day):
    lo=lohi(a['valid_from'])[0] or '0000-00-00';hi=lohi(a['valid_to'])[0] or '9999-12-31'
    return lo<=day<hi
units=collections.defaultdict(list)
for a in attr:
    units[('on',a['lineage_id'],a['edge_id'])].append(a)
    units[('off',a['carryover_group'],a['edge_id'])].append(a)
unit_rows=[]
for (c,k,x),rows in units.items():
    cls='normal' if any(a['denominator_class']=='normal' for a in rows) else rows[0]['denominator_class']
    # 여객 영업 이력이 없는 화물선(hidden)은 DB에만 둔다. 분모 단위가 없어 목록·요약에 나오지 않는다 (사용자 결정 2026-11-09)
    if cls=='hidden':continue
    # 분모 안 단위의 기간은 분모 안인 행들의 기간이다. 분모 밖 행(1950 전에 끝난 영업, 임시 운행만 남은 때, 면허가 한 회사뿐이던 때의 겹친 구간)까지 이으면
    # 닫혀 있거나 세지 않는 해의 연도 분모에 든다 (湯の川線 1950년대, 鹿島臨港線 1984~2005, 神戸高速線 1968~88, 2026-11-30)
    in_=[a for a in rows if a['denominator_class']==cls]
    vf=min((lohi(a['valid_from'])[0] or '0000-00-00',a['valid_from'] or '') for a in in_)[1] or None
    vt=max((lohi(a['valid_to'])[1] or '9999-12-30',a['valid_to'] or '') for a in in_)[1] or None
    # 단위 km는 그 단위의 마지막 행(끝이 가장 늦은 행) 노선 시대의 km다(DESIGN §2.8 C 「역대 분모: 영업 중이면 지금, 끝난 단위는 종료 직전」).
    # 승계 끔의 국철·JR 단위는 그 시대 km(ERA), 국철→사철·사철 사이 이관이 한 단위에 섞이면 마지막 사업자 시기의 km다. 노선 시대 km가 없으면 칸 km(마지막 값)다.
    # 예전 규칙(끔 단위의 모든 행이 시대 km일 때만)은 한 승계 단위 안에서 사업자 시기별로 km가 다른 칸(弘南 黒石線 川部–前田屋敷)을 나타내지 못했다 (3회차 tohoku_1-001, 9회차 S)
    lr_=max(rows,key=lambda a:(lohi(a['valid_to'])[1] or '9999-12-31',lohi(a['valid_from'])[0] or ''))
    unit_rows.append(dict(unit_key=f'{k}:{x}',carryover=c,edge_id=x,km=ERA.get((lr_['line_id'],x),kms.get(x,0)),cls=cls,valid_from=vf,valid_to=vt))
cur=collections.Counter();curop=collections.Counter();curline=collections.Counter();alltime=collections.Counter()
for a in attr:
    if a['denominator_class']=='normal' and active_on(a,TODAY):
        k=kms.get(a['edge_id'],0)
        curop[a['operator_id']]+=k;curline[a['line_id']]+=k
for u in unit_rows:
    if u['cls']=='normal':alltime[u['carryover']]+=u['km']
cuniq={}
for a in attr:
    if a['denominator_class']=='normal' and active_on(a,TODAY):cuniq[(a['lineage_id'],a['edge_id'])]=kms.get(a['edge_id'],0)
denom=[dict(scope='all',basis='current',carryover='on',km=dround(sum(cuniq.values())),unit_count=len(cuniq)),
       dict(scope='all',basis='alltime',carryover='on',km=dround(alltime['on']),unit_count=sum(1 for u in unit_rows if u['carryover']=='on' and u['cls']=='normal')),
       dict(scope='all',basis='alltime',carryover='off',km=dround(alltime['off']),unit_count=sum(1 for u in unit_rows if u['carryover']=='off' and u['cls']=='normal'))]
for y in range(1950,int(TODAY[:4])+1):   # 기준일의 해부터 (§4.6)
    s={}
    for a in attr:
        if a['denominator_class']=='normal' and overlap_year(a,y):s[(a['lineage_id'],a['edge_id'])]=kms.get(a['edge_id'],0)
    denom.append(dict(scope='all',basis=str(y),carryover='on',km=dround(sum(s.values())),unit_count=len(s)))
for o,k in curop.items():denom.append(dict(scope=o,basis='current',carryover='on',km=dround(k),unit_count=None))
for l,k in curline.items():denom.append(dict(scope=l,basis='current',carryover='on',km=dround(k),unit_count=None))
