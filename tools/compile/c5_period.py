# -*- coding: utf-8 -*-
# compile 구획 5: 재설계 표(pack_meta·기간 표·hub_pair·track_link), 사업자 시대 이름, line_period·line_gauge
import json,collections,re
from lib import *
from rules import FLOOR,ovr,join_operator
import schema
# 구획 1(c1_overrides)에서 받는 이름
from compile.c1_overrides import (
    ERA,KMPER,WARN,_nopatch,_p_hi,_p_lo,_sp_hi,_sp_lo,aliases,attr,dround,edges,err,is_jr,kms,life,lines,nodes,ops,routes,stop_gaps,stops,
)
# 구획 2(c2_hubs)에서 받는 이름
from compile.c2_hubs import (
    HUBLIM,HUBPAIR,SPLITPAIR,_sp_together,_together,hubs,
)
# 구획 3(c3_links)에서 받는 이름
from compile.c3_links import (
    junctions,
)
# 구획 4(c4_write)에서 받는 이름
from compile.c4_write import (
    BUS,_ATTR_OF,_jvalid,by_route,db,links,names,t,
)

# ---- 1회차 재설계의 표 (DESIGN §14.1) ----
# 앱은 pack_meta·line_period·edge_km_period·walk_pair·id_redirect를 읽는다. hub_pair·route_stop_period·track_link·line_gauge는 팩에 넣지 않는다
t('pack_meta',['key','value'],schema.pack_meta(EDITION,AS_OF,FLOOR))
# 동결 뒤 redirect (data/source/redirects/post_freeze.json → 팩 표 id_redirect). 규칙 검사는 다 쓴 DB로 컴파일 끝(c7_report)에서 한다
import redirects as _redirects
t('id_redirect',['old_id','kind','mode','new_id'],_redirects.table_rows(_redirects.load()))
def _span(rows,f='valid_from',u='valid_to'):
    """행들의 가장 이른 시작 원문과 가장 늦은 끝 원문"""
    a_=min(rows,key=lambda r:lohi(r[f])[0]);b_=max(rows,key=lambda r:lohi(r[u])[1])
    return a_[f],b_[u]
_life_of=collections.defaultdict(list)
for r in life:_life_of[r['edge_id']].append(r)
# 구간 km: 노선 칸이 비면 그 구간의 기본 km, 노선이 있으면 그 노선 시대의 km (3섹 전환 전 국철 km 등)
_kmp=[]
for e_,rs_ in sorted(_life_of.items()):
    if e_ not in kms:continue
    f_,u_=_span(rs_)
    # 기간 km가 있으면 지금 km 행은 마지막 바뀐 날부터다 (9회차 S)
    if KMPER.get(e_):
        # 첫 기간의 시작이 칸 시작보다 뒤면 그 앞은 지금 km다(苗穂 2018 이전 앞). 비워 두면 그때의 기간 행이 없다
        pf0_=min((z[1] or f_ for z in KMPER[e_]),key=lambda z:lohi(z)[0] or '')
        if (lohi(pf0_)[0] or '')>(lohi(f_)[0] or ''):_kmp.append((e_,None,f_,pf0_,round(kms[e_]*1000),'edge_km'))
        for l_,pf_,pu_,v_ in sorted(KMPER[e_],key=lambda z:lohi(z[2])[1]):_kmp.append((e_,l_,pf_ or f_,pu_,int(dround(v_*1000,0)),'km_era_period'))
        # 범위 날짜([1966..1976])는 글자 비교로 크기를 잴 수 없다 (8회차 2026-12-01, 花山–大池 두 시기가 겹침)
        f_=max((z[2] for z in KMPER[e_]),key=lambda z:lohi(z)[1])
        # 마지막 기간 km가 칸 수명 끝까지 가면 그 뒤의 지금 km 행은 길이 0이라 어느 날에도 쓰이지 않는다. 내지 않는다
        # (京王線 初台–幡ヶ谷–笹塚 옛 선 1978-10-31, 志摩線 白木–五知 1993-09-11: 9회차 R4A-01 감사 K222)
        if u_!='ongoing' and lohi(f_)[1]>=lohi(u_)[1]:continue
    _kmp.append((e_,None,f_,u_,int(dround(kms[e_]*1000,0)),'edge_km'))
for (l_,e_),v_ in sorted(ERA.items()):
    rs_=[a for a in _ATTR_OF[e_] if a['line_id']==l_] or _life_of[e_]
    f_,u_=_span(rs_);_kmp.append((e_,l_,f_,u_,int(dround(v_*1000,0)),'km_era'))
t('edge_km_period',['edge_id','line_id','valid_from','valid_to','m','source'],_kmp)
# 정차 기간: 정차 행의 기간에서 서지 않던 기간(route_stop_gap)을 뺀 토막들
_gaps_of=collections.defaultdict(list)
for s_,a_,b_ in stop_gaps:_gaps_of[(s_['route_id'],s_['seq'])].append((a_,b_))
_rsp=[]
for s_ in stops:
    if not s_['is_stop']:continue
    cuts=[s_['valid_from']]+[x for g in sorted(_gaps_of[(s_['route_id'],s_['seq'])],key=lambda g:lohi(g[0])[0]) for x in g]+[s_['valid_to']]
    for f_,u_ in zip(cuts[::2],cuts[1::2]):
        # 시작≥끝인 토막은 서는 날이 없다 (K18). 정차 시작에서 바로 서지 않은 때(운휴로 시작)가 이어지면 앞 토막은 길이 0이라 조용히 뺀다
        if f_==u_==s_['valid_from']:continue
        # 끝 없는 공백(재개 미정 정차 운휴, stop_suspended) 뒤 토막은 서는 날이 없다
        if f_=='ongoing':continue
        if u_ not in (None,'ongoing') and _p_lo(f_)>=_p_hi(u_):WARN['route_stop_period_empty'].append((s_['route_id'],s_['node_id'],f_,u_));continue
        _rsp.append((s_['route_id'],s_['seq'],s_['node_id'],'stop',f_,u_))
t('route_stop_period',['route_id','seq','node_id','kind','valid_from','valid_to'],_rsp)
# 환승 쌍: 위 규칙으로 채택한 쌍(HUBPAIR)과 두 역이 함께 서던 기간. 채택 쌍은 함께 선 기간이 있으므로 overlap=1.
# basis는 채택 근거(same_group, split, moved, official, hand) 뒤에 원 묶음 출처
_hof={m:h['id'] for h in hubs for m in h['nodes']}
_hp=[]
for f_,(why_,src_) in sorted(HUBPAIR.items(),key=lambda kv:sorted(kv[0])):
    a_,b_=sorted(f_);f2_,u2_=_sp_together(a_,b_) if f_ in SPLITPAIR else _together(a_,b_)
    # 기간을 좁힌 쌍(HUBLIM)은 그 기간만
    if f_ in HUBLIM:
        lf_,lu_=HUBLIM[f_]['period']
        if lohi(lf_)[0]>lohi(f2_)[0]:f2_=lf_
        if lohi(lu_)[1]<lohi(u2_)[1]:u2_=lu_
    _hp.append((_hof[a_],a_,b_,f2_,u2_,1,json.dumps([why_]+sorted(src_),ensure_ascii=False)))
t('hub_pair',['hub_id','node_a','node_b','valid_from','valid_to','overlap','basis'],_hp)
# 도보환승 쌍(data/overrides/walk_pair.json): 정기권·특별한 표만 인정하는 두 역 (DESIGN §6.1 「환승의 세 갈래」). 두 역이 함께 서던 기간에서 행의 from·to로 자른다.
# 환승 쌍이거나 같은 역이면 멈춘다: ① 같은 쌍이 겹치는 때에 hub_pair에도 있음 ② 같은 역 묶음이거나 지도가 한 역으로 그림(station_platform의 같은 hub_id).
# hub_pair의 hub_id로 재지 않는다. 그것은 이어진 쌍을 모두 묶은 덩어리라 大江橋와 京阪 淀屋橋가 Osaka Metro 淀屋橋를 거쳐 하나다
_mapst=collections.defaultdict(set)
for h_,n_ in db.execute('select hub_id,node_id from station_platform order by 1,2'):_mapst[n_].add(h_)
_hpd=collections.defaultdict(list)
for _,a_,b_,f_,u_,_,_ in _hp:_hpd[frozenset((a_,b_))].append((f_,u_))
_wp=[]
for x in ovr('walk_pair.json'):
    a_,b_=sorted((x['node'],x['with']));k_=(a_,b_)
    if a_ not in nodes or b_ not in nodes:
        if not _nopatch:err('walk_pair_unknown',k_)
        continue
    if not all((x.get(c_) or '').strip() for c_ in ('ticket','words','why')) or 'http' not in x['why']:err('walk_pair_no_source',k_);continue
    # 걷는 시간은 지도 서비스의 도보 경로에서 옮긴 값이다. 없으면 멈추고 어림하지 않는다
    if not all(type(x.get(c_)) is int and x[c_]>0 for c_ in ('minutes','meters')) or 'http' not in (x.get('walk_src') or ''):err('walk_pair_no_minutes',k_);continue
    tg_=_together(a_,b_)
    if not tg_:err('walk_pair_never_together',k_);continue
    f_,u_=tg_
    if x.get('from') and lohi(x['from'])[0]>lohi(f_)[0]:f_=x['from']
    if x.get('to') and lohi(x['to'])[1]<lohi(u_)[1]:u_=x['to']
    if lohi(f_)[0]>=lohi(u_)[1]:err('walk_pair_empty',k_);continue
    if nodes[a_].get('group')==nodes[b_].get('group') or _mapst[a_]&_mapst[b_]:err('walk_pair_same_station',k_)
    if any(lohi(p_)[0]<lohi(u_)[1] and lohi(f_)[0]<lohi(q_)[1] for p_,q_ in _hpd[frozenset(k_)]):err('walk_pair_is_transfer',k_)
    if any(a_==p_[0] and b_==p_[1] and lohi(p_[4])[0]<lohi(u_)[1] and lohi(f_)[0]<lohi(p_[5])[1] for p_ in _wp):err('walk_pair_twice',k_)
    _wp.append((a_,b_,x['minutes'],x['meters'],f_,u_,x['ticket']+' 「'+x['words']+'」 ('+x['why']+') 걷는 시간: '+x['walk_src']))
t('walk_pair',['node_a','node_b','minutes','m','valid_from','valid_to','source'],sorted(_wp))
# 물리 선로 연결: 계통 이음(route_link)의 분기·이어짐 행을 역·노선 쌍으로 모은다. 4단계에서 선형 끝점·운행 계통 근거로 바꾼다
_node_at={(s_['route_id'],s_['seq']):s_['node_id'] for s_ in stops}
_tl={}
for l_ in links:
    if l_['kind'] not in ('continue','branch'):continue
    k_=(_node_at.get((l_['route_id'],l_['seq'])),routes[l_['route_id']]['line'],l_['other_line_id'],l_['kind'])
    if None in k_:continue
    # 같은 역·노선 쌍은 가장 이른 시작과 가장 늦은 끝으로 합친다
    f_,u_,src_=_tl.get(k_,(l_['valid_from'],l_['valid_to'],l_.get('flow_source')))
    if lohi(l_['valid_from'])[0]<lohi(f_)[0]:f_=l_['valid_from']
    if lohi(l_['valid_to'])[1]>lohi(u_)[1]:u_=l_['valid_to']
    _tl[k_]=(f_,u_,src_)
# 노면전차 운행 계통표가 경계로 적은 곳은 계통 이음 행을 달 정차가 없어도(계통 끝이 확장 행인 吾妻橋線 本所吾妻橋) 물리 선로 연결이다 (3회차 kanto_1-007·kanto_1-003)
_tlk={(a_,b_,c_) for (a_,b_,c_,d_) in _tl}|{(a_,c_,b_) for (a_,b_,c_,d_) in _tl}
for j in junctions:
    if not j.get('_ts') or (j['at'],j['line'],j['other']) in _tlk:continue
    f_,u_=_jvalid(j);_tl[(j['at'],j['line'],j['other'],'branch')]=(f_,u_,'tram_systems');_tlk|={(j['at'],j['line'],j['other']),(j['at'],j['other'],j['line'])}
    WARN['track_link_tram_systems'].append((j['at'],j['line'],j['other']))
_tlr=[(a_,b_,c_,d_,f_,u_,src_) for (a_,b_,c_,d_),(f_,u_,src_) in sorted(_tl.items())]
t('track_link',['at_node','line_a','line_b','kind','valid_from','valid_to','source'],_tlr)
# 노선 이름·소속 이력 (data/overrides/line_history.json, 재설계 결정 3·4). 노선 단위는 지금 노선 그대로이고 구간의 그 시절 이름·소속·사업자를 기간 행으로 둔다.
# kind=name: 그 구간(노드가 없으면 노선 전체)의 그때 이름. kind=member: 그때 다른 노선(member_line)에 속함
LH=ovr('line_history.json')
_lp=[]
for x in LH:
    if x['line'] not in lines:err('line_history_line',x['line']);continue
    for k_ in ('from_node','to_node'):
        if x.get(k_) and x[k_] not in nodes:err('line_history_node',(x['line'],x[k_]))
    # 그 시절 사업자가 DB에 없을 수 있다(東京急行電鉄 옛 이름 등). 원문 ID를 그대로 두고 경고만 한다
    if x.get('operator') and x['operator'] not in ops:WARN['line_history_operator'].append((x['line'],x['operator']))
    if x['kind']=='member' and x.get('member_line') not in lines:err('line_history_member',(x['line'],x.get('member_line')))
    _lp.append((x['line'],x.get('from_node'),x.get('to_node'),x['kind'],x['name_ja'],x.get('kana'),x.get('operator'),x.get('member_line'),x['valid_from'],x['valid_to'],'; '.join(x.get('evidence') or [])))
# 사업자·사명이 바뀐 노선의 시대 이름 행을 규칙으로 만든다 (2회차 결정 U10·U11·재설계 결정 3, 3회차 전수 점검 kanto_2-016·kinki_1-18·tohoku_1-014, 8회차 W1b).
# 노선 전체가 한 사업자인 기간(edge_attr)을 잇고, 지금 이름의 사업자 머리(hand_tables LINE_PREFIX의 상표 머리, 없으면 사업자 이름)를 그 시대 사업자 머리로 바꾼다.
# 국철·JR은 머리가 없다(越美南線). 바꾼 이름이 지금 이름과 같으면(阪急 상표: 京阪神急行電鉄→阪急電鉄) 행을 만들지 않는다. 손 이력 행(line_history)이 있는 기간도 만들지 않는다.
# 한국어·영어도 같은 방식(사업자 한국어·영어 머리)으로 바꾼다. 일본어 지금 이름에서 머리를 못 찾으면 만들지 않고 보고에 남긴다.
# 한국어·영어 지금 이름에 사업자 머리가 없거나(Maya Cable Line, Gakunan Railway Line) 머리만 있으면 그 언어는 지금 이름 그대로 쓴다:
# 시대 행이 없을 때 보이던 값과 같아 나빠지지 않고, 일본어·사업자 기간은 규칙대로 나온다 (10-2회차 2026-12-07, 전에는 62선을 통째로 건너뜀)
def _era_names():
    LP_=HT.get('LINE_PREFIX',[])
    PFX={o_:(a_,b_,c_) for o_,a_,b_,c_,_ in LP_}
    JRX={o_ for o_ in ops if is_jr(o_)}
    nm_=collections.defaultdict(dict)
    for x in names:
        if x['entity_type'] in ('operator','line') and not x.get('line') and not x.get('valid_from') and not x.get('valid_to'):nm_[(x['entity_type'],x['id'])].setdefault(x['lang'],x['text'])
    def pfx(o_,lg):
        if o_ in JRX:return ['']
        if o_ in PFX:
            v_=PFX[o_][('ja','ko','en').index(lg)]
            return [v_+(' ' if lg!='ja' and v_ else '')]
        t_=nm_[('operator',o_)].get(lg)
        if not t_:return []
        t_=re.sub(r'^株式会社|株式会社$','',t_) if lg=='ja' else t_
        return [t_] if lg=='ja' else [t_+' ',t_]
    hand=collections.defaultdict(list)
    for x in names:
        if x['entity_type']=='line' and not x.get('line') and (x.get('valid_from') or x.get('valid_to')) and x['lang']=='ja':hand[x['id']].append((lohi(x.get('valid_from'))[0] or '0000',lohi(x.get('valid_to'))[1] if x.get('valid_to') not in (None,'ongoing') else '9999-12-31'))
    for x in LH:
        if x.get('kind')=='name' and not x.get('from_node'):hand[x['line']].append((lohi(x.get('valid_from'))[0] or '0000',lohi(x.get('valid_to'))[1] if x.get('valid_to') not in (None,'ongoing') else '9999-12-31'))
    byl=collections.defaultdict(list)
    for a_ in attr:byl[a_['line_id']].append(a_)
    out=[];skip=[]
    for l_,rows_ in sorted(byl.items()):
        if len({a_['operator_id'] for a_ in rows_})<2:continue
        cuts=sorted({lohi(a_['valid_from'])[0] or '0000' for a_ in rows_}|{(lohi(a_['valid_to'])[0] if a_['valid_to'] not in (None,'ongoing') else '9999-12-31') for a_ in rows_})
        seg=[]
        for p_,q_ in zip(cuts,cuts[1:]):
            on_={a_['operator_id'] for a_ in rows_ if (lohi(a_['valid_from'])[0] or '0000')<=p_ and q_<=((lohi(a_['valid_to'])[0]) if a_['valid_to'] not in (None,'ongoing') else '9999-12-31')}
            if not on_:continue
            if len(on_)>1:seg=None;break
            o_=next(iter(on_))
            if seg and seg[-1][0]==o_ and seg[-1][2]==p_:seg[-1][2]=q_
            else:seg.append([o_,p_,q_])
        if not seg or len(seg)<2:
            if seg is None:skip.append((l_,'사업자가 함께 있는 기간'))
            continue
        cur=seg[-1][0];base={};asis=set()
        for lg in ('ja','ko','en'):
            t_=nm_[('line',l_)].get(lg)
            if t_ is None:break
            b_=next((t_[len(p_):] for p_ in pfx(cur,lg) if t_.startswith(p_)),None)
            if b_ is None or not b_.strip(' '):
                if lg=='ja':break
                base[lg]=t_;asis.add(lg);continue
            base[lg]=b_
        if len(base)<3:skip.append((l_,'일본어 지금 이름에서 사업자 머리를 못 찾음' if nm_[('line',l_)].get('ja') and len(base)==0 else '지금 이름 없음'));continue
        for o_,p_,q_ in seg[:-1]:
            if q_<=BASE_DAY:continue
            if any(a_<q_ and p_<b_ for a_,b_ in hand[l_]):continue
            # 그 시기에 영업한 칸이 모두 소속 행(member)으로 다른 노선에 속했으면 이 노선 이름 자체가 없던 때다(副都心線 小竹向原–池袋 1994–2008은 有楽町線) (5회차 2026-11-24)
            if _all_member(l_,p_,q_,rows_):continue
            # 그 시기에 영업한 칸이 모두 구간 이름 행(line_history kind=name, 구간 노드 있음) 안이면 노선 전체 이름이 없던 때다(구간마다 선명이 달랐음:
            # 富山地方鉄道 1948–1959의 伏木線·新湊線). 지금 선명을 붙이지 않고 사업자 이름만 낸다(단일 노선 사업자 시대의 A안과 같은 꼴, 10회차 AN-1)
            sec_=_all_member(l_,p_,q_,rows_,kind='name')
            row={}
            for lg in ('ja','ko','en'):
                if sec_:
                    t_=nm_[('operator',o_)].get(lg)
                    if not t_ or o_ in JRX:break
                    row[lg]=(re.sub(r'^株式会社|株式会社$','',t_) if lg=='ja' else t_).strip();continue
                if lg in asis:row[lg]=base[lg];continue
                ps_=pfx(o_,lg)
                if not ps_:break
                # 노선 이름에 그 사업자 이름이 이미 들어 있으면 겹쳐 적지 않는다(岳南鉄道 + 岳南鉄道線, 八栗ケーブル + 八栗ケーブル, 10-2회차 C4)
                b_=base[lg]
                # 한국어 지금 이름에서 사업자 머리를 떼면 노선 몫이 「선」만 남을 때가 있다(키슈 철도선 → 선, 오사카 모노레일선 → 선).
                # 그 「선」은 일본어 노선 몫(線·本線·支線)을 따르고(大阪高速鉄道本線 → 본선), 「선」 하나면 다른 노선처럼 사업자 이름에 붙여 쓴다
                # (고보 임항철도선, 일본 니켈선. 본선·지선은 오나하마 임항철도 본선처럼 띄움, 12회차 판 .35 독립 점검)
                if lg=='ko' and b_.strip()=='선':
                    b_=KO_LINE_TAIL.get(base['ja'],'선')
                    if b_=='선':row[lg]=ps_[0].rstrip()+'선';continue
                row[lg]=join_operator(ps_[0],b_,lg)
            if len(row)<3:skip.append((l_,o_,'사업자 이름 없음'));continue
            if row['ja']==nm_[('line',l_)]['ja']:continue
            out.append((l_,o_,p_,q_,row))
            # 읽기는 이름과 같은 토막(지금 사업자 머리, 그때 사업자 머리, 나머지)으로 만든다. 사업자·노선의 읽기가 다 정해진 뒤인 c6_names가 잇는다
            ERA_PARTS[(l_,p_)]=((pfx(cur,'ja') or [''])[0],cur,(pfx(o_,'ja') or [''])[0],o_,bool(sec_))
    return out,skip
BASE_DAY=FLOOR
ERA_PARTS={}   # (노선, 시작) → (지금 머리, 지금 사업자, 그때 머리, 그때 사업자, 사업자 이름만 쓰는 때인가)
# 사업자 시대 한국어 노선 몫: 일본어 노선 몫이 이름 없는 일반 낱말일 때의 한국어
KO_LINE_TAIL={'線':'선','本線':'본선','支線':'지선'}
def _all_member(l_,p_,q_,rows_,kind='member'):
    """[p_, q_) 동안 노선 l_의 영업 칸 끝 노드가 모두, 그 기간을 덮는 kind 행(member·구간 이름 name) 구간(계통 순서로 from_node–to_node 사이) 안에 있으면 True"""
    secs=[]
    for x in LH:
        if x.get('kind')!=kind or x['line']!=l_ or not x.get('from_node') or not x.get('to_node'):continue
        f_=lohi(x.get('valid_from'))[0] or '0000';t_=lohi(x.get('valid_to'))[1] if x.get('valid_to') not in (None,'ongoing') else '9999-12-31'
        # member 행은 그 시대 전체를 덮어야 한다(5회차 그대로). 구간 이름 행은 구간마다 시작이 다를 수 있어(新湊線 1951 개업) 칸마다 그 칸의 영업 기간을 덮으면 된다 (10회차 AN-1)
        if kind=='member' and not (f_<=p_ and q_<=t_):continue
        if not (f_<q_ and p_<t_):continue
        for rid_,r_ in routes.items():
            if r_['line']!=l_:continue
            L_=[s_['node_id'] for s_ in by_route.get(rid_,[])]
            if x['from_node'] in L_ and x['to_node'] in L_:
                i_,j_=sorted((L_.index(x['from_node']),L_.index(x['to_node'])));secs.append((set(L_[i_:j_+1]),f_,t_))
    if not secs:return False
    def _lo2(a_):return max(p_,lohi(a_['valid_from'])[0] or '0000')
    def _hi2(a_):return min(q_,(lohi(a_['valid_to'])[0]) if a_['valid_to'] not in (None,'ongoing') else '9999-12-31')
    live=[a_ for a_ in rows_ if (lohi(a_['valid_from'])[0] or '0000')<q_ and p_<((lohi(a_['valid_to'])[0]) if a_['valid_to'] not in (None,'ongoing') else '9999-12-31')]
    return bool(live) and all(any(edges[a_['edge_id']]['a'] in S_ and edges[a_['edge_id']]['b'] in S_ and f_<=_lo2(a_) and _hi2(a_)<=t_ for S_,f_,t_ in secs) for a_ in live if a_['edge_id'] in edges)
_ERA,_ERA_SKIP=_era_names()
for l_,o_,p_,q_,row in _ERA:
    vf_=None if p_=='0000' else p_;vt_=None if q_=='9999-12-31' else q_
    for lg,t_ in row.items():names.append(dict(entity_type='line',id=l_,lang=lg,text=t_,kana=None,source='rule:operator_era',valid_from=vf_,valid_to=vt_))
    _lp.append((l_,None,None,'name',row['ja'],None,o_,None,vf_,vt_,'rule:operator_era (edge_attr 사업자 기간)'))
WARN['operator_era_skipped']=_ERA_SKIP
print('사업자 시대 노선 이름',len(_ERA),'못 만듦',len(_ERA_SKIP))
# 노선 수명: 그 노선 소속 칸(edge_attr)의 가장 이른 시작과 가장 늦은 끝. 끝은 원문 날짜도 함께 둔다
_LSPAN={}
for a_ in attr:
    v_=_LSPAN.get(a_['line_id']);lo_=_sp_lo(a_['valid_from']);hi_=_sp_hi(a_['valid_to'])
    if v_ is None:_LSPAN[a_['line_id']]=[lo_,hi_,a_['valid_to']]
    else:
        if lo_<v_[0]:v_[0]=lo_
        if hi_>v_[1]:v_[1]=hi_;v_[2]=a_['valid_to']
# 노선 수명 밖의 기간 행은 걸리는 날이 없는 죽은 행이라 내지 않는다(長野原線 太子 구간: 결과 기준으로 1970-11-01에 끝났는데 1971-03-07~의 吾妻線 소속 행, 9회차 DB-12).
# 손 행(line_history.json)이 그러면 쓰이지 않는 보정 행이라 오류다: 행을 지우거나 기간을 고친다 (9회차 규칙 정리 2026-12-04)
def _lp_live(r_):
    v_=_LSPAN.get(r_[0])
    if v_ is None:return True
    if (r_[8] and _sp_lo(r_[8])>=v_[1]) or (r_[9] not in (None,'ongoing') and _sp_hi(r_[9])<=v_[0]):
        err('line_period_dead',(r_[0],r_[3],r_[4],r_[8],r_[9],v_[2]));return False
    return True
_lp=[r_ for r_ in _lp if _lp_live(r_)]
t('line_period',['line_id','from_node','to_node','kind','name_ja','kana','operator_id','member_line_id','valid_from','valid_to','source'],_lp)
# 어느 칸·노선 이력에도 쓰이지 않는 사업자는 내지 않는다 (9-2회차 사용자 결정 3-3, 2026-12-04). 원천 사건이 적은 사업자를 보정이 실제 사업자로 바꾸면
# 원천 쪽 ID만 표에 남는다(筑豊鉄道 → 筑豊鉱業鉄道, ドリーム開発 → ドリーム交通, 京福電気鉄道(福井) → 京福電気鉄道, 大夕張鉄道 → 三菱鉱業). 이름·별칭도 함께 뺀다
_op_used={r_[0] for r_ in db.execute('select operator_id from edge_attr where operator_id is not null union select operator_id from line_period where operator_id is not null order by 1')}
_op_unused=sorted(set(ops)-_op_used)
db.executemany('delete from operator where id=?',[(o_,) for o_ in _op_unused])
names[:]=[x for x in names if not(x['entity_type']=='operator' and x['id'] in _op_unused)]
aliases[:]=[x for x in aliases if not(x['entity_type']=='operator' and x['id'] in _op_unused)]
print('쓰이지 않아 내지 않는 사업자',len(_op_unused),_op_unused)
# 노선(또는 구간)의 궤간·선로 방식 기간 (data/overrides/line_gauge.json을 gen_source가 노선 행의 gauge로 넘김, 2회차 종합 W0·K02·K04).
# 노드가 없으면 노선 전체다. 單線並列·三線軌条는 같은 구간에 행이 둘이다. 선로가 이어질 수 있는지(c3_links)도 이 표의 원본으로 본다
_GSYS={'rail','tram','third_rail','agt','monorail','linear','maglev','cable','rubber_guided','guideway_bus','trolley','bus'}
_lg=[]
for l in lines.values():
    for g in l.get('gauge') or []:
        if g.get('system') not in _GSYS or not (g.get('gauge') is None or isinstance(g['gauge'],int)):err('line_gauge_bad',(l['id'],g));continue
        if any(g.get(k_) and g[k_] not in nodes for k_ in ('from_node','to_node')):err('line_gauge_node',(l['id'],g.get('from_node'),g.get('to_node')));continue
        # 끝을 적지 않은 궤간 행은 노선 수명까지다. 끝난 노선에 ongoing 행이 남지 않게 노선의 마지막 칸이 끝난 날로 닫는다 (9회차 DB-12)
        v_=_LSPAN.get(l['id']);to_=g.get('valid_to') or 'ongoing'
        if to_=='ongoing' and v_ and v_[1]!='9999-12-31':to_=v_[2]
        _lg.append((l['id'],g.get('from_node'),g.get('to_node'),g.get('gauge'),g['system'],g.get('valid_from'),to_,g.get('source')))
# 표시용 버스 노선(bus_through.json)은 일반 도로를 달려 궤간이 없다. 방식만 적는다
_lg+=[(b_['line'],None,None,None,'bus',None,'ongoing','일반도로 버스 구간이라 궤간이 없음(data/overrides/bus_through.json)') for b_ in BUS]
t('line_gauge',['line_id','from_node','to_node','gauge','system','valid_from','valid_to','source'],_lg)
# ---- 노선 기호·기호 꼴 (팩 line_mark·service_mark, DESIGN §2.7 「노선 기호」) ----
# 노선은 data/overrides/line_mark.json의 행, 운행 계통은 data/overrides/services.json 행의 같은 이름 칸(code·no_code·shape·wide와 근거 *_src)과 marks(구간·기간 행)다.
# 색은 여기에 없다: 색 칸이 다시 생기면 오류다(노선 색은 c5_color.py가 docs/rules/line-colour.md대로 셈함).
# 칸마다 값이 있으면 근거(*_src)가 있어야 한다. 꺼진 출처(data/sources.json의 wikidata)를 근거로 한 칸은 뺀다. 운영사가 노선 기호 꼴을 막으면(badge_policy.json)
# 그 운영사 노선과 그 노선을 지나는 계통 행의 꼴을 비운다(앱은 공통 배지로 그림)
import colors as _colors,emblems as _emb
_RLINE={r_[0]:r_[1] for r_ in db.execute('select id,line_id from route order by id')}
_RNODES=collections.defaultdict(set)
for r_ in db.execute('select route_id,node_id from route_stop order by route_id,seq'):_RNODES[r_[0]].add(r_[1])
_SVROUTES=collections.defaultdict(set)
for r_ in db.execute('select service_id,route_id from service_part order by service_id,edition,seq'):_SVROUTES[r_[0]].add(r_[1])
_LOPS=collections.defaultdict(list)
for r_ in db.execute('select line_id,operator_id,valid_from_lo,valid_to_hi from edge_attr where operator_id is not null order by line_id,edge_id,valid_from_lo,operator_id'):_LOPS[r_[0]].append((r_[1],r_[2],r_[3]))
_BP={x_['operator']:x_ for x_ in ovr('badge_policy.json')['rows']}
for o_ in _BP:
    if o_ not in ops:err('badge_policy_operator',o_)
_NOSHAPE={o_ for o_,x_ in _BP.items() if x_.get('allow_shape') is False}
# 노선 기호 그림(규칙 tools/emblems.py): 행·파일의 문제는 여기서 멈춘다. 줄(대상·기호 글자. 글자 없는 기호는 그 ID, _emb.key) → (기호, 확실히 쓰이기 시작한 날, 끝나기 시작하는 날)
_EM=ovr('emblems.json')['rows']
for x_ in _emb.problems(_EM,_BP):err('emblem_bad',x_)
_EUSE=collections.defaultdict(list);_ESKIP=set()   # (대상·기호 글자·구간 또는 None(전체)) → 그림, 그림이 붙지 않는 구간
for x_ in _EM:
    if x_['operator'] not in ops:err('emblem_operator',(x_['id'],x_['operator']))
    for u_ in x_.get('uses') or []:
        _,a_,b_,_=per4(u_['from'],u_.get('to') or 'ongoing')
        for o_ in u_['of']:
            for s_ in [_emb.section(s_) for s_ in u_['only']] if u_.get('only') else [None]:_EUSE[(o_,_emb.key(x_),s_)].append((x_['id'],a_,b_))
        _ESKIP|={(o_,_emb.key(x_),_emb.section(s_)) for o_ in u_['of'] for s_ in u_.get('except') or []}
t('emblem',['id','code','show','official','vector','combine_vector','aspect','circle','rim','clear','min_dp','src'],
  [(x_['id'],x_.get('code'),v_['show'],(x_.get('official') or {}).get('file'),v_['vector'],v_['combine_vector'],float(v_['aspect']),v_['circle'],v_['rim'],float(v_['clear']),float(v_['min_dp']),_emb.source(x_,_BP))
   for x_ in _EM for v_ in [_emb.effective(x_,_BP)]])
_eused=set();_eskipped=set();_TEXTLESS={x_['id'] for x_ in _EM if x_.get('textless')}
def _with_emblem(owner_,m_):
    """줄 하나 → 기호 그림을 단 줄들. 기호 글자가 확실한 날 가운데 그 그림이 확실히 쓰이던 날에만 단다. 그림이 글자보다 늦게(일찍) 시작(끝)하면 줄을 그날로 나눈다"""
    sec_,(f_,u_),c_,s_,w_,src_=m_
    if isinstance(c_,tuple):
        # 글자 없는 기호: 그림이 없는 줄은 code·emblem이 모두 NULL이라 「이 구간에는 기호를 쓰지 않음」과 뜻이 섞인다. 그림이 붙은 줄만 두고 나머지 날은 버린다(노선 색 칩)
        if c_[1] not in _TEXTLESS:err('mark_pictogram',(owner_,sec_,c_[1]));return []
        return [r_[:2]+(None,)+r_[3:] for r_ in _with_emblem(owner_,(sec_,(f_,u_),c_[1],s_,w_,src_)) if r_[4]]
    skip_=(owner_,c_,sec_) in _ESKIP
    if skip_:_eskipped.add((owner_,c_,sec_))
    # 그 구간에만 붙는 그림(only)이 먼저, 없으면 노선·계통 전체의 그림
    k_=next((k_ for k_ in ((owner_,c_,sec_),(owner_,c_,None)) if k_ in _EUSE and not (skip_ and k_[2] is None)),None)
    if c_ is None or k_ is None:return [m_[:4]+(None,)+m_[4:]]
    _eused.add(k_);out_=[];rest_=(f_,u_)
    # 그림이 바뀐 기호는 그림마다 기간이 하나씩이다(기간은 겹치지 않는다: _emb.problems). 이른 그림부터 붙이고 남은 뒤쪽을 다음 그림에 넘긴다
    for e_,a_,b_ in sorted(_EUSE[k_],key=lambda x_:x_[1]):
        f_,u_=rest_;lo_,sure_,end_,hi_=per4(f_,u_)
        if hi_<=a_ or lo_>=b_:continue
        if sure_<a_:out_.append((sec_,(f_,a_),c_,s_,None,w_,src_));f_=a_
        rest_=(b_,u_) if end_>b_ else None
        out_.append((sec_,(f_,b_ if rest_ else u_),c_,s_,e_,w_,src_))
        if not rest_:break
    return out_+([(sec_,rest_,c_,s_,None,w_,src_)] if rest_ else [])
def _blocked(lines_,lo_,hi_):
    """그 기간에 그 노선들 칸을 맡은 운영사 가운데 노선 기호 꼴을 막은 곳이 있는가"""
    return any(o_ in _NOSHAPE and f_<hi_ and lo_<u_ for l_ in lines_ for o_,f_,u_ in _LOPS.get(l_,()))
_mark_drop=collections.Counter()
def _mark(owner_,kind_,x_,base_=None):
    """보정 행(노선 행·계통 칸·marks 원소) 하나 → (구간 3열, 기간 2열, code, shape, wide, src) 또는 None.
    code가 비어 있는 구간 행은 「이 구간에는 노선 전체의 기호를 쓰지 않음」(no_code)이거나 기호 없는 안내 구간(badge)이다.
    글자 없는 기호(pictogram)는 code 자리에 (None, emblem ID)를 담아 돌려주고 _with_emblem이 code를 비운 줄로 바꾼다.
    base_는 계통 행의 머리 칸(marks 원소가 적지 않은 wide를 물려받는다)"""
    sec_=(x_.get('route') or None,x_.get('from') or None,x_.get('to') or None);bb_=_colors.badge_bad(x_,kind_)
    if _colors.stray(x_):err('mark_color_field',(kind_,owner_,sec_,_colors.stray(x_)));return None
    if bb_:err('mark_field_bad',(kind_,owner_,'badge',x_.get('badge'),bb_));return None
    if any(sec_) and not all(sec_):err('mark_section_partial',(kind_,owner_,sec_));return None
    if sec_[0]:
        if sec_[0] not in _RLINE:err('mark_section_route',(kind_,owner_,sec_[0]));return None
        if kind_=='line' and _RLINE[sec_[0]]!=owner_:err('mark_section_route',(kind_,owner_,sec_[0],'다른 노선의 계통'));return None
        if kind_=='service' and sec_[0] not in _SVROUTES.get(owner_,()):err('mark_section_route',(kind_,owner_,sec_[0],'계통이 지나지 않는 계통'));return None
        if sec_[1]==sec_[2] or not {sec_[1],sec_[2]}<=_RNODES[sec_[0]]:err('mark_section_node',(kind_,owner_,sec_));return None
    v_={}
    for f_,val_,s_,bad_ in _colors.check(x_,kind_):
        if bad_:err('mark_field_bad',(kind_,owner_,f_,val_,bad_));continue
        if 'wikidata' in s_.lower() and not source_on('wikidata'):_mark_drop[(kind_,f_)]+=1;continue
        v_[f_]=(val_,s_)
    wide_=v_.get('wide') or (base_ is not None and _colors.given(base_,'wide') and (True,base_.get('wide_src')))
    if x_.get('badge') and 'code' not in v_:v_['badge']=(True,x_['badge_src'])
    if not v_ or (set(v_)=={'wide'} and any(sec_)):
        if kind_=='line':err('mark_empty',(owner_,sec_))
        return None
    lo_,_,_,hi_=per4(x_.get('valid_from'),x_.get('valid_to') or 'ongoing')
    lines_={_RLINE[r_] for r_ in _SVROUTES.get(owner_,())} if kind_=='service' else {owner_}
    shape_=v_.get('shape')
    if shape_ and _blocked(lines_,lo_,hi_):shape_=None
    src_=' | '.join(f'{f_}: {s_}' for f_,(_,s_) in v_.items())
    if wide_ and 'wide' not in v_:src_+=f' | wide: {wide_[1]}'
    return (sec_,(x_.get('valid_from'),x_.get('valid_to') or 'ongoing'),v_['code'][0] if 'code' in v_ else (None,v_['pictogram'][0]) if 'pictogram' in v_ else None,_colors.shape_text(shape_[0]) if shape_ else None,int(bool(wide_)),src_)
def _no_overlap(kind_,rows_):
    """같은 대상·구간의 행끼리 기간이 겹치면 오류다. 그날 행이 둘이면 어느 기호인지 정할 수 없다.
    바뀐 날이 범위라 앞 행의 끝과 뒤 행의 시작이 같은 범위를 함께 쓰는 것은 겹침이 아니다(그 사이는 두 행 모두 아마)"""
    by_=collections.defaultdict(list)
    for r_ in rows_:by_[(r_[0],)+r_[1]].append(per4(*r_[2]))
    for k_,ps_ in by_.items():
        ps_.sort()
        for a_,b_ in zip(ps_,ps_[1:]):
            if b_[0]<a_[3] and b_[:2]!=a_[2:]:err('mark_period_overlap',(kind_,k_,a_,b_))
_lc=[]
for x_ in ovr('line_mark.json')['rows']:
    if x_.get('line') not in lines:err('mark_line',x_.get('line'));continue
    m_=_mark(x_['line'],'line',x_)
    if m_:_lc+=[(x_['line'],)+y_+(int(bool(x_.get('badge'))),) for y_ in _with_emblem(x_['line'],m_)]
_no_overlap('line',_lc)
t('line_mark',['line_id','route_id','from_node','to_node','valid_from','valid_to','code','shape','emblem','badge','src'],
  [(o_,)+sec_+per_+(c_,s_,e_,b_,src_) for o_,sec_,per_,c_,s_,e_,w_,src_,b_ in _lc])
def _named_start(s_,m_):
    """이름의 번호가 곧 기호인 계통(函館市電2系統의 2, 広島電鉄1号線의 1)은 기호의 시작이 첫 판의 시작이다: 판의 시작을 그 번호를 적은 자료로 정했다.
    시작을 적지 않은 줄에만 쓴다. 이름에 없는 기호는 시작을 적어야 한다(감사 K264e)"""
    if not m_ or m_[1][0] or not m_[2] or not re.search(r'(?<!\d)'+re.escape(m_[2])+r'(?:系統|号線|号系統)',s_['ja']):return m_
    f_=min((e_.get('from') for e_ in s_['editions']),key=lambda v_:lohi(v_)[0] or '0000' if v_ else '0000')
    return (m_[0],(f_,m_[1][1]))+m_[2:-1]+(m_[-1]+' | 시작: 이름의 번호라 계통의 첫 판부터',) if f_ else m_
_sc=[];_svid={r_[0] for r_ in db.execute('select id from service order by id')}
for s0_ in ovr('services.json'):
    # 정의에는 있는데 컴파일한 계통(data/source/services)에 없으면 기호가 소리 없이 빠진다. 계통부터 시드에 넣는다
    if s0_['id'] not in _svid:
        if any(_colors.given(x_,f_) for x_ in [s0_]+list(s0_.get('marks') or []) for f_ in _colors.FIELDS):err('mark_service_unknown',s0_['id'])
        continue
    m_=_named_start(s0_,_mark(s0_['id'],'service',s0_))
    if m_:_sc+=[(s0_['id'],)+y_ for y_ in _with_emblem(s0_['id'],m_)]
    for x_ in s0_.get('marks') or []:
        m_=_named_start(s0_,_mark(s0_['id'],'service',x_,base_=s0_))
        if m_:_sc+=[(s0_['id'],)+y_ for y_ in _with_emblem(s0_['id'],m_)]
# 기호 행이 계통이 생기기 전이나 끝난 뒤에만 걸치면 쓰일 날이 없다. 정의는 두고 DB에는 넣지 않는다(tools/audit_services.py K264b)
_svspan={i_:(a_,b_) for i_,a_,b_ in db.execute('select id,valid_from_lo,valid_to_hi from service order by id')}
def _svlive(r_):
    lo_,_,_,hi_=per4(*r_[2]);a_,b_=_svspan[r_[0]];return a_<hi_ and lo_<b_
_scout=[r_[0] for r_ in _sc if not _svlive(r_)];_sc=[r_ for r_ in _sc if _svlive(r_)]
_no_overlap('service',_sc)
# 표는 c5_color.py가 쓴다: 기호 줄이 없는 계통이 제 이름의 기호를 받는 규칙이 색과 한 곳에 있다
_service_marks=[(o_,)+sec_+per_+(c_,s_,e_,w_,src_) for o_,sec_,per_,c_,s_,e_,w_,src_ in _sc]
# ---- 구간 찾는 말 (팩 스키마 7, DESIGN §2.7 「운행 계통」) ----
# data/overrides/service_aliases.json에서 sections를 가진 행: 노선의 한 구간에 붙은 애칭. 계통이 아니라 찾는 말이라 대상 노선과 구간만 master에 두고 글은 이름 DB가 가진다
_as=[];_asid={}
_rseq={}
for r_ in db.execute('select route_id,seq,node_id from route_stop order by route_id,seq'):_rseq.setdefault(r_[0],{}).setdefault(r_[2],r_[1])
for text_,v_ in ovr('service_aliases.json').items():
    if 'sections' not in v_:continue
    i_=v_.get('id')
    if not re.fullmatch(r'sa_[a-z0-9]+(_[a-z0-9]+)*',i_ or ''):err('alias_section_id',(text_,i_));continue
    if i_ in _asid:err('alias_section_id',(text_,i_,'같은 ID',_asid[i_]));continue
    _asid[i_]=text_;ls_=[x_.get('line_id') for x_ in v_['sections']]
    if not ls_ or len(set(ls_))!=len(ls_):err('alias_section_target',(text_,'대상 노선이 없거나 겹침',ls_));continue
    for k_,x_ in enumerate(v_['sections']):
        q_=_rseq.get(x_.get('route'),{})
        if x_.get('line_id') not in lines or _RLINE.get(x_.get('route'))!=x_.get('line_id'):err('alias_section_target',(text_,x_.get('line_id'),x_.get('route')));continue
        if x_.get('from')==x_.get('to') or x_.get('from') not in q_ or x_.get('to') not in q_:err('alias_section_node',(text_,x_.get('route'),x_.get('from'),x_.get('to')));continue
        _as.append((i_,k_,x_['line_id'],x_['route'],x_['from'],x_['to']))
t('alias_section',['id','seq','line_id','route_id','from_node','to_node'],_as)
print('구간 찾는 말',len(_asid),'대상 구간',len(_as))
print('노선 기호 행: 노선',len(_lc),'계통',len(_sc),'계통 기간 밖이라 뺀 행',len(_scout),'꼴 막음 운영사',sorted(_NOSHAPE),'꺼진 출처로 뺀 칸',dict(_mark_drop))
# 기호를 쓴다고 적은 대상에 같은 기호 글자의 줄이 없으면(노선 ID 잘못 등) 그림이 소리 없이 빠진다
for k_ in sorted(set(_EUSE)-_eused,key=str):err('emblem_use_no_row',k_+(_EUSE[k_][0][0],))
for k_ in sorted(_ESKIP-_eskipped):err('emblem_except_no_row',k_)
print('노선 기호 그림:',len(_EM),'쓰는 대상',len(_eused),'그림이 붙은 행',sum(r_[6] is not None for r_ in _lc+_sc))
