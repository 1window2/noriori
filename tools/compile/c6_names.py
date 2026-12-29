# -*- coding: utf-8 -*-
# compile 구획 6: 이름 행 정리(仮乗降場·臨時駅 기간 이름, 계통 이름 채움, 끝난 노선 이름), names.sqlite 쓰기와 검색 색인
import os,json,sqlite3,collections,re,unicodedata
from lib import *
from rules import ovr,STOP_TAIL
import schema
# 구획 1(c1_overrides)에서 받는 이름
from compile.c1_overrides import (
    PREFIX_KANA,WARN,_IDENT,_LATE_KANA,_SIGW,_al,_dt0,_edge,_lo,_nopatch,_p_hi,aliases,attr,err,lines,nodes,routes,services,stops,
)
# 구획 2(c2_hubs)에서 받는 이름
from compile.c2_hubs import (
    _nl,
)
# 구획 4(c4_write)에서 받는 이름
from compile.c4_write import (
    BUS,ENDPT,VIEWN,_NFIRST,_NLAST,_NLASTHI,_finish_db,_rl,archive,by_route,check_dates,mp,names,np_,pub,t,
)
# 구획 5(c5_period)에서 받는 이름
from compile.c5_period import (
    ERA_PARTS,
)
import compile.c1_overrides as _wt_c1_overrides
import compile.c4_write as _wt_c4_write

# 仮乗降場·臨時駅이던 기간의 이름 (사용자 결정 2026-11-06, data/overrides/stop_status.json).
# 그 노선, 그 기간에만 쓰는 이름 행이다. 기간 안에 이름이 바뀌었으면 바뀐 날마다 나눠 그때 이름에 표시를 붙인다.
# 일본어 괄호는 전각이다(（臨）〇〇: 일본어 이름의 （旧）·（〇〇）와 같은 꼴, 10-2회차 C5). 한국어·영어는 반각이다
# 바로 옆 본역과 가르려고 기본 이름에 붙인 （仮）(内野（仮）)는 표식과 같은 말이라 떼고 표식을 붙인다
_KARI_TAIL=re.compile(r'(?:（仮）|\(임시\)| \(temp\.\))$')
MARK={'kari':{'ja':'{}仮乗降場','ko':'{} 가승강장','en':'{} (temp.)'},'rinji':{'ja':'（臨）{}','ko':'(임){}','en':'{} (seasonal)'}}
# 표식 이름의 읽기는 바탕 이름 읽기에 꼬리 읽기를 붙인다(越路仮乗降場 こしじかりじょうこうじょう). 臨時駅의 「(臨)」은 표기 머리라 읽지 않는다.
# 바탕 이름 읽기가 없으면 표식 이름도 일본어 표기 그대로(ja_as_is)다 (명세 결정 6, 2회차 종합 K14)
MARK_KANA={'kari':'かりじょうこうじょう','rinji':''}
# 표식 이름 꼬리(stop_status name)의 읽기. 고정 읽기다
_MARK_FULL_KANA={'仮乗降場':'かりじょうこうじょう','臨時乗降場':'りんじじょうこうじょう','乗降場':'じょうこうじょう','仮停車場':'かりていしゃじょう','仮駅':'かりえき','臨時駅':'りんじえき'}
# 표식 행 이름(stop_status name)의 꼬리가 그때의 정식 표기다. 일본어 표기와 읽기는 꼬리를 따른다(恋路仮停車場 → 恋路臨時乗降場 → (臨)恋路, 安芸浜崎仮停車場).
# 꼬리가 없거나(〇〇駅) 臨時駅이면 표식 종류의 기본 표기(〇〇仮乗降場·(臨)〇〇)다. 한국어·영어는 출처 표기가 꼬리마다 따로 없어 표식 종류의 표기(가승강장·(임), temp.·seasonal) 그대로다
# (4회차 chugoku_shikoku_1-008·009, 11회차 S1)
_MARK_TAILS=('仮乗降場','臨時乗降場','乗降場','仮停車場','仮駅')
def _mark_tail(name_):
    m_=re.fullmatch(r'(.+?)(仮乗降場|臨時乗降場|乗降場|仮停車場|仮駅|臨時駅)',name_ or '')
    return m_.group(2) if m_ and m_.group(2) in _MARK_TAILS else None
_mark_tail_used=collections.Counter()
def _pick_name(rows,line,day):
    best=None;rank=9
    for x in rows:
        dated=bool(x.get('valid_from')) or (x.get('valid_to') not in (None,'ongoing'))
        if x.get('line') and x['line']!=line:continue
        if dated:
            f=lohi(x.get('valid_from'))[0] if x.get('valid_from') else None
            u=lohi(x['valid_to'])[1] if x.get('valid_to') not in (None,'ongoing') else None
            if f and day<f:continue
            if u and day>=u:continue
        lv=(0 if dated else 1) if x.get('line') else (2 if dated else 3)
        if lv<rank:best=x;rank=lv
    return best
_marked=[];_stop_mark=[];_own_marks=[]
# 계통 한정 표식(stop_status의 route). 같은 노선의 다른 계통이 같은 노드에 서면(福知山線 본선과 尼崎港線의 尼崎) 노선 한정 행으로는 본선에도 붙는다.
# 그런 행은 노선 한정 표(name·stop_mark)에 넣지 않고 계통 한정 표(name_route·stop_mark_route)에 따로 낸다. 앱이 그 표를 읽기 전에는 화면에 나오지 않는다
_route_marked=[];_route_stop_mark=[]
_stop_lines=collections.defaultdict(list)
# 역·노선별 정차 기간의 처음 시작 원문과 마지막 끝 원문. 표식 기간은 이 안으로 자른다 (仮乗降場·臨時駅은 서는 동안만이다, 2회차 종합 K26)
_stop_span={}
for s in stops:
    if s['is_stop']:
        l_=routes[s['route_id']]['line']
        _stop_lines[s['node_id']].append((l_,lohi(s.get('valid_from'))[0] or '0000',(lohi(s.get('valid_to'))[1] if s.get('valid_to') not in (None,'ongoing') else None) or '9999'))
        _stop_lines[(s['node_id'],s['route_id'])].append((l_,lohi(s.get('valid_from'))[0] or '0000',(lohi(s.get('valid_to'))[1] if s.get('valid_to') not in (None,'ongoing') else None) or '9999'))
        for k_ in ((s['node_id'],l_),(s['node_id'],s['route_id'])):
            a_,b_=_stop_span.get(k_,(s.get('valid_from'),s.get('valid_to') or 'ongoing'))
            if (lohi(s.get('valid_from'))[0] or '0000')<(lohi(a_)[0] or '0000'):a_=s.get('valid_from')
            if _p_hi(s.get('valid_to') or 'ongoing')>_p_hi(b_):b_=s.get('valid_to') or 'ongoing'
            _stop_span[k_]=(a_,b_)
_MARK_NONE=[]
_nmof0=rows_by((x for x in names if x['entity_type']=='node'),lambda x:x['id'])   # 노드 → 이름 행
for st_ in ovr('stop_status.json'):
    nd_,kd_,f_,u_=st_['node'],st_['kind'],st_['from'],st_.get('to')
    # 시작을 모르는 표식은 「끝 전에는 그랬다」로 둔다 (날짜 원칙)
    if f_ and f_.startswith('XXXX'):f_=f"[..{AS_OF if u_ in (None,'ongoing') else _edge(u_,1)}]"
    # source_patch로 더한 역(井川線 大加島)은 보정을 얹지 않는 생성 중 컴파일에는 없다
    if nd_ not in nodes and _nopatch:continue
    if nd_ not in nodes or kd_ not in MARK:err('stop_status_unknown',st_);continue
    # 끝 해를 모르면 끝 없는 기간이 되어 오늘 화면에도 仮·臨이 붙는다 (재평가 ST4-01). 날짜를 넣어야 한다
    if u_ and u_[:4]=='XXXX':err('stop_status_unknown_to',st_);continue
    # line이 있으면 그 노선에서만 仮·臨이었다 (尼崎港線의 尼崎, 2회차 종합 U20). 없으면 그 기간에 서는 모든 노선이다
    ol_=st_.get('line')
    if ol_ and ol_ not in lines:
        if _nopatch:continue
        err('stop_status_line',st_);continue
    # route가 있으면 그 계통에서만 仮·臨이었다(尼崎港線 尼崎: 본역과 다른 神崎乗降場→尼崎乗降場→尼崎臨時乗降場). 노선은 그 계통의 노선이다
    ro_=st_.get('route')
    if ro_:
        if ro_ not in routes:
            if _nopatch:continue
            err('stop_status_route',st_);continue
        if ol_ and ol_!=routes[ro_]['line']:err('stop_status_route',st_);continue
        ol_=routes[ro_]['line']
    sk_=(nd_,ro_) if ro_ else nd_
    out_names_,out_marks_=(_route_marked,_route_stop_mark) if ro_ else (_marked,_stop_mark)
    mine=_nmof0.get(nd_,[])
    _m=re.fullmatch(r'(.+?)(仮乗降場|臨時乗降場|乗降場|仮停車場|仮駅|臨時駅)',st_.get('name') or '')
    _nm0=len(out_marks_)
    own_=_m.group(1) if _m and not any(znorm(_m.group(1))==znorm(re.sub(r'(仮乗降場|臨時乗降場|乗降場|仮停車場|仮駅|臨時駅|駅)$','',x['text'])) for x in mine if x['lang']=='ja') else None
    if own_:_own_marks.append((nd_,st_['name']))
    lo0_=lohi(f_)[0] or '0000-01-01';hi0_=lohi(u_)[1] if u_ not in (None,'ongoing') else '9999-12-31'
    # 그 역에 서는 노선마다 둔다. 노선별 이름이 기간 이름보다 앞서므로 노선 없는 행으로는 덮이지 않는다
    # 그 기간에 이 역에 서는 노선에만 단다 (재평가 ST4-25)
    for ln_ in sorted({l for l,a,b in _stop_lines[sk_] if a<hi0_ and lo0_<b and (not ol_ or l==ol_)}):
        # 표식 기간은 그 노선(계통 한정이면 그 계통) 정차 기간 안으로 자른다. 정차 시작 전·끝 뒤의 표식은 서지 않는 때라 뜻이 없다 (2회차 종합 K26)
        sf_,su_=_stop_span[(nd_,ro_ or ln_)];f2_,u2_=f_,u_
        if f2_ is None or (lohi(f2_)[0] or '0000')<(lohi(sf_)[0] or '0000'):f2_=sf_ if sf_ else f2_
        if _p_hi(u2_ or 'ongoing')>_p_hi(su_):u2_=su_
        lo_=lohi(f2_)[0] or '0000-01-01';hi_=lohi(u2_)[1] if u2_ not in (None,'ongoing') else '9999-12-31'
        cuts=sorted({lo_,hi_}|{d for x in mine for d in ((lohi(x['valid_from'])[0] if x.get('valid_from') else None),(lohi(x['valid_to'])[1] if x.get('valid_to') not in (None,'ongoing') else None)) if d and lo_<d<hi_})
        out_marks_.append((nd_,ln_,kd_,f2_,None if u2_ in (None,'ongoing') else u2_)+((ro_,) if ro_ else ()))
        for a_,b_ in zip(cuts,cuts[1:]):
            # 일본어 이름 행을 먼저 고르고 한국어·영어는 같은 이름 행(같은 노선·기간)에서 가져온다. 언어마다 따로 고르면
            # 옛 이름 기간에 한국어·영어만 지금 이름이 된다(舟子仮乗降場 → Okawa-Dam-Koen (temp.)). 그 행이 없으면 일본어 표기 그대로 (2회차 종합 K26)
            ja_=_pick_name([x for x in mine if x['lang']=='ja'],ln_,a_)
            if not ja_:continue
            # 표식 행의 이름(stop_status name)이 그 노드 이름 이력에 없는 그때의 乗降場 이름이면(小野田港北口乗降場, 노드 지금 이름 南小野田) 그 이름이 먼저다.
            # 일본어는 적힌 이름 그대로, 한국어·영어는 바탕 이름에 표식을 붙이고 읽기가 없어 일본어 표기 그대로(ja_as_is)
            if own_:
                # 읽기는 사람이 확인한 옛 이름 읽기(old_names_kana)의 표식 이름 전체 또는 바탕 이름에서만 가져온다. 바탕 읽기 + 표식 읽기(かりじょうこうじょう)는
                # 두 쪽 모두 근거가 있는 합성이다(R 갈래 지적: 小野田港北口乗降場, 9회차 N). 없으면 일본어 표기 그대로
                _ok_=_LATE_KANA.get(nd_+'|'+st_['name']);_ob_=_LATE_KANA.get(nd_+'|'+own_)
                # 읽기 출처: 표식 이름 전체가 손 조사 표에 있으면 그 표, 바탕 이름만 있으면 그 표 + 표식 읽기 합성 (10-2회차: 읽기 근거 칸 빔)
                _ors_='hand:old_names_kana' if _ok_ else 'hand:old_names_kana+mark'
                _ok_=_ok_ or ((_ob_+_MARK_FULL_KANA.get(st_['name'][len(own_):],'')) if _ob_ and st_['name'][len(own_):] in _MARK_FULL_KANA else None)
                # 표식 이름 전체 읽기만 있으면(日赤前仮乗降場 → …かりじょうこうじょう) 끝의 표식 읽기를 떼어 바탕 읽기로 쓴다. 한국어·영어가 일본어 표기로 남지 않게 (5회차 2026-11-24)
                if _ok_ and not _ob_ and _MARK_FULL_KANA.get(st_['name'][len(own_):]) and _ok_.endswith(_MARK_FULL_KANA[st_['name'][len(own_):]]):_ob_=_ok_[:-len(_MARK_FULL_KANA[st_['name'][len(own_):]])] or None
                # 전체 이름 열쇠에 바탕 읽기만 든 경우(日赤前仮乗降場: にっせきまえ)는 바탕 읽기로 보고 표식 읽기를 붙여 합성한다
                elif _ok_ and not _ob_ and _MARK_FULL_KANA.get(st_['name'][len(own_):]):_ob_=_ok_;_ok_=_ok_+_MARK_FULL_KANA[st_['name'][len(own_):]]
                for lang_,fmt_ in MARK[kd_].items():
                    if _ok_ and _ob_ and lang_!='ja':
                        import ko as _ko2,en_rules as _en2
                        t_=fmt_.format(_ko2.station(_ob_,own_) if lang_=='ko' else (_en2.fix_station(own_,_ob_,_en2.station_reading(_ob_,own_),{}) or _en2.station_reading(_ob_,own_)))
                        out_names_.append(dict(entity_type='node',id=nd_,lang=lang_,text=t_,kana=None,source='rule',line=ln_,valid_from=a_,valid_to=None if b_=='9999-12-31' else b_,**({'route':ro_} if ro_ else {})))
                        continue
                    out_names_.append(dict(entity_type='node',id=nd_,lang=lang_,text=st_['name'] if lang_=='ja' else fmt_.format(own_),kana=_ok_ if lang_=='ja' else None,reading_source=_ors_ if _ok_ and lang_=='ja' else None,source=('rule' if _ok_ and lang_=='ja' else 'ja_as_is'),line=ln_,valid_from=a_,valid_to=None if b_=='9999-12-31' else b_,**({'route':ro_} if ro_ else {})))
                continue
            key_=(ja_.get('line'),ja_.get('valid_from'),ja_.get('valid_to'))
            tail_=_mark_tail(st_.get('name'))
            if tail_:_mark_tail_used[tail_]+=1
            _brs_=None
            for lang_,fmt_ in MARK[kd_].items():
                if lang_=='ja' and tail_:fmt_='{}'+tail_
                if lang_=='ja':base_=ja_
                else:base_=next((x for x in mine if x['lang']==lang_ and (x.get('line'),x.get('valid_from'),x.get('valid_to'))==key_),None) or (None if (ja_.get('line') or ja_.get('valid_from') or ja_.get('valid_to') not in (None,'ongoing')) else _pick_name([x for x in mine if x['lang']==lang_],ln_,a_)) or dict(text=ja_['text'],source='ja_as_is')
                if lang_=='ja':
                    # 고른 이름 행에 읽기가 없으면 같은 노드 같은 글자 행의 읽기(같은 역 같은 이름)를 쓴다. 바탕 읽기 + 표식 읽기 합성 (R 갈래 지적: 舟子仮乗降場, 9회차 N)
                    _bx_=ja_ if ja_.get('kana') else next((x for x in mine if x['lang']=='ja' and x['text']==ja_['text'] and x.get('kana')),None)
                    _bk_=_bx_.get('kana') if _bx_ else None
                    kana_=_bk_+(_MARK_FULL_KANA[tail_] if tail_ else MARK_KANA[kd_]) if _bk_ else None
                    # 읽기 출처는 바탕 이름 행의 출처 + 표식 읽기(臨·仮 등 고정 읽기) 합성이다
                    _brs_=((_bx_.get('reading_source') or 'auto:base_name')+'+mark') if kana_ else None
                    src_='rule' if kana_ else 'ja_as_is'
                else:
                    kana_=None;src_='ja_as_is' if base_.get('source')=='ja_as_is' else 'rule'
                    # 같은 글자 행의 읽기로 일본어 읽기가 생겼으면 한국어·영어도 그 읽기로 규칙 표기한다
                    if src_=='ja_as_is' and _bk_:
                        import ko as _ko2,en_rules as _en2
                        _bt_=ja_['text']
                        base_=dict(text=_ko2.station(_bk_,_bt_) if lang_=='ko' else (_en2.fix_station(_bt_,_bk_,_en2.station_reading(_bk_,_bt_),{}) or _en2.station_reading(_bk_,_bt_)));src_='rule'
                out_names_.append(dict(entity_type='node',id=nd_,lang=lang_,text=fmt_.format(_KARI_TAIL.sub('',base_['text']) if kd_=='kari' else base_['text']),kana=kana_,reading_source=_brs_ if lang_=='ja' else None,source=src_,line=ln_,valid_from=a_,valid_to=None if b_=='9999-12-31' else b_,**({'route':ro_} if ro_ else {})))
    # 어느 노선에도 표식을 달지 못한 행은 노드를 옛 자리로 나눈 뒤 새 노드에 남았거나 서지 않은 때의 것이다
    if len(out_marks_)==_nm0:_MARK_NONE.append((nd_,kd_,f_,u_))
names+=_marked
_wt_c1_overrides.names=names  # 구획 1(c1_overrides)의 함수가 이 이름을 나중에 읽는다
if _MARK_NONE and not _nopatch:
    for x in _MARK_NONE:err('stop_status_unused',x)
for b_ in BUS:
    for lang_,text_ in b_['names'].items():names.append(dict(entity_type='line',id=b_['line'],lang=lang_,text=text_,source='hand'))
print('仮乗降場·臨時駅 기간 이름',len(_marked),'계통 한정',len(_route_marked),'표식 행 이름이 먼저',_own_marks,'꼬리 표기',dict(_mark_tail_used))
# 지금 이름의 한국어·영어(아래 ja_as_is 그물이 씀). 읽기를 모르는 옛 역 이름의 「지금 이름 (당시 옛 표기)」 병기(사용자 결정 2026-11-08)는 10회차 조사 4차에 없앴다.
# 추정 읽기는 쓰지 않는다 (사용자 결정 19)
_base={(x['id'],x['lang']):x['text'] for x in names if x['entity_type']=='node' and not x.get('line') and not x.get('valid_from') and not x.get('valid_to')}
# 10회차 조사 4차(사용자 지시 2026-12-07): 앱 화면에 언어가 섞이면 안 된다. 「(당시 沼崎)」 병기를 없앴다. 읽기를 끝내 못 찾은 옛 이름은
# 이름 표를 쓰기 바로 전 그물(아래 「기간 이름 가운데 읽기가 없어」)이 이름 행에서 빼고 찾기 별칭(old_title, 일본어만)으로 남긴다.
# 그 사이 규칙(정차 시작 전에 끝난 이름 거르기 등)이 먼저 거른 이름은 별칭도 되지 않는다
# 노선 전체의 옛 이름(line_history kind=name)은 생성기(gen_source)가 data/source 이름에 넣는다
# 일본 사이트를 끝까지 뒤져도 읽기가 없는 역은 한국어·영어 화면에도 일본어 표기를 그대로 보인다 (사용자 결정 2026-11-08, docs/research/decisions/names-readings.md 「확정 기준」).
# 마지막 수단이라 출처를 ja_as_is로 남겨 읽기를 찾으면 바로 갈아 끼운다
_asis=[]
for x in names:
    if x['entity_type']!='node' or x['lang']!='ja' or x.get('line') or x.get('valid_from') or x.get('valid_to'):continue
    for lang_ in ('ko','en'):
        if (x['id'],lang_) not in _base:
            _asis.append(dict(entity_type='node',id=x['id'],lang=lang_,text=x['text'],source='ja_as_is'));_base[(x['id'],lang_)]=x['text']
names+=_asis
_wt_c1_overrides.names=names  # 구획 1(c1_overrides)의 함수가 이 이름을 나중에 읽는다
print('읽기 없어 일본어 표기',len(_asis))
# 노드 분리(node_split)로 끝 역이 컴파일에서 생긴 계통은 영어 이름 생성기(gen_en_names)가 못 본다. 끝 역의 지금 영어 이름으로 채운다.
# 한국어도 같다: 계통 이름은 gen_source가 만드는데, 그 뒤 단계(source_patch·node_fix)에서 한국어가 생긴 끝 역(近鉄 諏訪)은 빠진다.
# 읽기가 없어 일본어 표기 그대로(ja_as_is)인 끝 역(신호장·분기점·연결선 끝)은 쓰지 않는다. 섞인 이름(三岐朝明信号所~Nishi-Fujiwara)이 된다
_rfill=collections.Counter()
for lang_ in ('ko','en'):
    _rl={x['id'] for x in names if x['entity_type']=='route' and x['lang']==lang_}
    _nl={x['id']:x['text'] for x in names if x['entity_type']=='node' and x['lang']==lang_ and x.get('source')!='ja_as_is' and not x.get('line') and not x.get('valid_from') and not x.get('valid_to')}
    for r_ in routes.values():
        if r_['id'] in _rl or not any(x['entity_type']=='route' and x['id']==r_['id'] for x in names):continue
        a_,b_=_nl.get(r_.get('from')),_nl.get(r_.get('to'))
        if a_ and b_:names.append(dict(entity_type='route',id=r_['id'],lang=lang_,text=f'{a_}~{b_}',source='rule'));_rfill[lang_]+=1
# 그래도 이름이 없는 계통은 끝 역이 숨은 노드(신호소·분기점·연결선 갈래)다. 계통 읽기(kana_fix.json)로 양쪽을 규칙 표기한다.
# 같은 표기·같은 읽기의 공개 역 이름(나무위키·위키데이터)이 있으면 그 이름을 쓰고, 신호소·분기점 꼬리와 （○○方）·（通過） 주석은 번역한다
# 나무위키 표(data/imports)는 깨끗한 체크아웃에 없다. 빌드마다 같은 이름이 나오게 규칙 표기만 쓴다
import ko as _ko,en_rules as _en
_kf0=ovr('kana_fix.json')
_jk={}
for x in names:
    if x['entity_type']=='node' and x['lang']=='ja' and x.get('kana') and not x.get('line') and not x.get('valid_from') and not x.get('valid_to'):_jk.setdefault((x['text'],x['kana']),x['id'])
_bn={(x['id'],x['lang']):x['text'] for x in names if x['entity_type']=='node' and x['lang'] in ('ko','en') and x.get('source')!='ja_as_is' and not x.get('line') and not x.get('valid_from') and not x.get('valid_to')}
_TAIL={'信号所':('しんごうじょ',' 신호소',' Signal'),'信号場':('しんごうじょう',' 신호장',' Signal'),'分岐点':('ぶんきてん',' 분기점',' Junction'),'接続点':('せつぞくてん',' 접속점',' Junction')}
def _side(lang_,j,k):
    m_=re.fullmatch(r'(.+?)（(.+)）',j);mk=re.fullmatch(r'(.+?)（(.+)）',k)
    if m_ and mk:
        b=_side(lang_,m_.group(1),mk.group(1));a,ak=m_.group(2),mk.group(2)
        if b is None:return None
        if a=='通過':return b+(' (통과)' if lang_=='ko' else ' (through)')
        if a.endswith('方') and ak.endswith('がた'):
            p=_side(lang_,a[:-1],ak[:-2]);return None if p is None else b+(f' ({p} 방면)' if lang_=='ko' else f' ({p} side)')
        p=_side(lang_,a,ak);return None if p is None else b+f' ({p})'
    if re.search('[（）()]',j+k):return None
    i_=_jk.get((j,k))
    if i_ and (i_,lang_) in _bn:return _bn[(i_,lang_)]
    for t_,(tk,tko,ten) in _TAIL.items():
        if j.endswith(t_) and k.endswith(tk) and len(j)>len(t_):
            b=_side(lang_,j[:-len(t_)],k[:-len(tk)]);return None if b is None else b+(tko if lang_=='ko' else ten)
    return _ko.station(k,j) if lang_=='ko' else _en.station_reading(k,j)
for lang_ in ('ko','en'):
    _rl={x['id'] for x in names if x['entity_type']=='route' and x['lang']==lang_}
    for x in [x for x in names if x['entity_type']=='route' and x['lang']=='ja' and not x.get('valid_from') and not x.get('valid_to')]:
        f_=_kf0.get('route:'+x['id'])
        if x['id'] in _rl or not f_ or f_['text']!=x['text'] or x['text'].count('～')!=1 or f_['kana'].count('～')!=1:continue
        s_=[_side(lang_,j,k) for j,k in zip(x['text'].split('～'),f_['kana'].split('～'))]
        if None in s_:continue
        names.append(dict(entity_type='route',id=x['id'],lang=lang_,text='~'.join(s_),source='rule'));_rl.add(x['id']);_rfill[lang_+'_kana']+=1
# 마지막 수단: 끝 역이 읽기가 없어 일본어 표기 그대로(ja_as_is)인 계통(旅館 鋼索 浦島～乙姫, 境線 米子～船着場)은 끝 역의 화면 이름 그대로 잇고 출처를 ja_as_is로 남긴다
for lang_ in ('ko','en'):
    _rl={x['id'] for x in names if x['entity_type']=='route' and x['lang']==lang_}
    _al={x['id']:x['text'] for x in names if x['entity_type']=='node' and x['lang']==lang_ and not x.get('line') and not x.get('valid_from') and not x.get('valid_to')}
    _as1={x['id'] for x in names if x['entity_type']=='node' and x['lang']==lang_ and x.get('source')=='ja_as_is' and not x.get('line') and not x.get('valid_from') and not x.get('valid_to')}
    for r_ in routes.values():
        if r_['id'] in _rl or not any(x['entity_type']=='route' and x['id']==r_['id'] for x in names):continue
        a_,b_=_al.get(r_.get('from')),_al.get(r_.get('to'))
        if a_ and b_ and (r_.get('from') in _as1 or r_.get('to') in _as1):
            names.append(dict(entity_type='route',id=r_['id'],lang=lang_,text=f'{a_}~{b_}',source='ja_as_is'));_rfill[lang_+'_asis']+=1
print('계통 한국어·영어 이름 채움',dict(_rfill))
# 노선 한정 이름은 그 노선에 서는 노드에만 뜻이 있다. 그 노선 어느 계통에도 서지 않는 노드에 붙은 노선 한정 이름(노리츠부시 표 대응이 다른 역을 묶어 생긴
# インテック本社前의 JR 富山港線 「富山口」)은 쓰이지 않고 검색에서 엉뚱한 역을 찾게 하므로 뺀다 (3회차 chubu_3-17, 감사 K90, 9회차 N)
_LSTOP={(s_['node_id'],routes[s_['route_id']]['line']) for s_ in stops if s_['is_stop'] and s_['route_id'] in routes}
_LUN=sorted({(x['id'],x['line'],x['text']) for x in names if x['entity_type']=='node' and x.get('line') and x['lang']=='ja' and (x['id'],x['line']) not in _LSTOP})
names=[x for x in names if not (x['entity_type']=='node' and x.get('line') and (x['id'],x['line']) not in _LSTOP)]
_wt_c1_overrides.names=names  # 구획 1(c1_overrides)의 함수가 이 이름을 나중에 읽는다
print('노선에 서지 않는 노드의 노선 한정 이름 뺌',len(_LUN),_LUN[:20])
# 끝난 노선(폐지·이관으로 노선 영업이 모두 끝남)의 역 이름은 그 노선의 마지막 날 이름이다 (DESIGN §8 입력 화면 「날짜 모름이면 지금 또는 종료 직전」, §14.2 조회 순서).
# 날짜 모름·오늘 화면은 기간 없는 노선 한정 이름 > 지금 이름 순이라, 한 계통 안에 노선 한정 옛 이름과 지금 이름이 섞이지 않게
# 그 역의 마지막 정차 날(노선 끝·정차 끝 가운데 이른 날의 전날)에 쓰던 옛 이름이 지금 이름과 다르면 기간 없는 노선 한정 이름으로 둔다(越美南線 美濃立花·美濃関, 神岡線 神岡口, 能登線 真脇, 会津線 会津高原).
# 노선 한정 이름은 기본 기간 이름보다 앞서므로(§14.2) 그대로 두면 그 노선 영업 중의 다른 옛 이름(美濃立花 전의 板取口)을 가린다. 그래서 그 노선 정차 기간에 걸친
# 다른 기간 이름은 같은 기간의 노선 한정 기간 행으로 함께 둔다(노선 고유 + 날짜가 가장 앞섬). 기간 이름이 없는 틈은 지금 이름이 그때 이름이라 그 틈도 노선 한정 기간 행으로 둔다.
# 한국어·영어는 그 기간의 기본 행(나무위키·규칙) 그대로 옮긴다. 읽기가 없는 옛 이름은 일본어 행을 일본어 표기 그대로(ja_as_is)로 둔다
# (3회차 chubu_1-018·chubu_2-20·tohoku_1-018, 9회차 N 설계 판단: 감사 K14는 노선 한정 기간 행으로 덮인 옛 이름을 가림으로 보지 않는다)
def _p_rng(x):
    return (lohi(x.get('valid_from'))[0] or '0000-01-01') if x.get('valid_from') else '0000-01-01',(lohi(x['valid_to'])[0] or '9999-12-31') if x.get('valid_to') not in (None,'ongoing') else '9999-12-31'
def _last_line_names():
    _lend=collections.defaultdict(list)
    for a_ in attr:_lend[a_['line_id']].append(a_['valid_to'])
    ended={l_:max(lohi(v_)[0] or '0000' for v_ in vs) for l_,vs in _lend.items() if all(v_ not in (None,'ongoing') for v_ in vs)}
    span={}
    for s_ in stops:
        if not s_['is_stop'] or s_['route_id'] not in routes:continue
        l_=routes[s_['route_id']]['line']
        if l_ not in ended:continue
        f_=lohi(s_['valid_from'])[0] or '0000-01-01' if s_.get('valid_from') else '0000-01-01'
        t_=(lohi(s_['valid_to'])[0] or '9999-12-31') if s_['valid_to'] not in (None,'ongoing') else '9999-12-31'
        k_=(s_['node_id'],l_);o_=span.get(k_)
        span[k_]=(min(o_[0],f_),max(o_[1],t_)) if o_ else (f_,t_)
    have=set();cur={};per=collections.defaultdict(list)
    for x in names:
        if x['entity_type']!='node':continue
        if x.get('line'):
            if not x.get('valid_from') and not x.get('valid_to'):have.add((x['id'],x['line']))
            continue
        if not x.get('valid_from') and not x.get('valid_to'):cur.setdefault((x['id'],x['lang']),x)
        elif x.get('valid_to'):per[x['id']].append(x)
    out=[];miss=[];cp=0
    # 그 노선 계통 위에 있는 공개 노드(서는 역과 이관 뒤 새 역처럼 이 노선은 서지 않고 이어받은 노선만 서는 숨은 노드). 날짜 모름 화면에 함께 나온다
    _pub=set();_on=collections.defaultdict(set)
    for s_ in stops:
        if s_['is_stop']:_pub.add(s_['node_id'])
        if s_['route_id'] in routes:_on[routes[s_['route_id']]['line']].add(s_['node_id'])
    for (n_,l_),(f0,t0) in sorted(span.items()):
        if (n_,l_) in have or (n_,'ja') not in cur:continue
        end_=min(ended[l_],t0)
        if not re.fullmatch(r'\d{4}-\d\d-\d\d',end_):continue
        day=(_dt0.date.fromisoformat(end_)-_dt0.timedelta(days=1)).isoformat()
        pj=[x for x in per[n_] if x['lang']=='ja']
        hit=[x for x in pj if _p_rng(x)[0]<=day<_p_rng(x)[1]]
        if len(hit)!=1 or hit[0]['text']==cur[(n_,'ja')]['text']:continue
        h=hit[0];hk_=(h.get('valid_from'),h.get('valid_to'))
        # 마지막 날 이름이 같은 노선 계통의 다른 공개 노드의 지금 이름과 같으면(越美南線: JR 木尾 = 지금 母野, 이관 뒤 새 역 木尾) 날짜 모름 화면에 같은 이름 두 줄이 된다.
        # 같은 이름 두 노드는 기록 저장 노드를 이름으로 가를 수 없으므로 이 노드는 지금 이름으로 둔다. 날짜가 있으면 기간 이름(木尾 1956–1986)이 그대로 나온다 (4회차 chubu_1-007, 11회차 S1)
        col_=sorted(m_ for m_ in _on[l_] if m_!=n_ and m_ in _pub and (cur.get((m_,'ja')) or {}).get('text')==h['text'])
        if col_:_LLN_COL.append((l_,n_,h['text'],col_[0]));continue
        rows=[]
        for lg in ('ja','ko','en'):
            y=h if lg=='ja' else next((x for x in per[n_] if x['lang']==lg and (x.get('valid_from'),x.get('valid_to'))==hk_),None)
            if not y:break
            rows.append(dict(entity_type='node',id=n_,lang=lg,text=y['text'],kana=y.get('kana') if lg=='ja' else None,reading_source=y.get('reading_source') if lg=='ja' and y.get('kana') else None,source=('rule:line_last_name' if lg!='ja' or y.get('kana') else 'ja_as_is'),line=l_))
        if len(rows)<3:miss.append((l_,n_,h['text']));continue
        out+=rows
        # 그 노선 정차 기간에 걸친 다른 기간 이름은 노선 한정 기간 행으로
        cov=[]
        for x in per[n_]:
            a_,b_=_p_rng(x)
            if x['lang']=='ja':cov.append((a_,b_))
            if (x.get('valid_from'),x.get('valid_to'))==hk_ or not (a_<end_ and f0<b_):continue
            out.append(dict(x,line=l_,source=(x.get('source') if x['lang']!='ja' or x.get('kana') else 'ja_as_is')));cp+=1
        # 기간 이름이 덮지 않는 틈은 지금 이름의 때다
        cov=sorted(cov);gaps=[];c_=f0
        for a_,b_ in cov:
            if a_>c_ and c_<end_:gaps.append((c_,min(a_,end_)))
            c_=max(c_,b_)
        if c_<end_:gaps.append((c_,end_))
        for a_,b_ in gaps:
            if a_<='0000-01-01' and b_<=f0:continue
            for lg in ('ja','ko','en'):
                y=cur.get((n_,lg))
                if not y:continue
                out.append(dict(entity_type='node',id=n_,lang=lg,text=y['text'],kana=y.get('kana') if lg=='ja' else None,reading_source=y.get('reading_source') if lg=='ja' and y.get('kana') else None,source=(y.get('source') if lg!='ja' or y.get('kana') else 'ja_as_is'),line=l_,valid_from=None if a_<='0000-01-01' else a_,valid_to=b_));cp+=1
    return out,miss,cp
_LLN_COL=[]
_LLN,_LLN_MISS,_LLN_CP=_last_line_names()
names.extend(_LLN)
# 끝난 노선 계통의 이름(양 끝 역 이름)도 그 노선 마지막 날 이름으로 다시 잇는다 (丸岡線 本丸岡～西長田, 지금 이름 西長田ゆりの里가 아님)
# 계통 이름은 노선 전용 지금 이름으로 잇는다
_lln={(x['id'],x['line'],x['lang']):x['text'] for x in names if x['entity_type']=='node' and x.get('line') and not x.get('valid_from') and not x.get('valid_to')}
_llk={(x['id'],x['line']):x.get('kana') for x in names if x['entity_type']=='node' and x.get('line') and x['lang']=='ja' and not x.get('valid_from') and not x.get('valid_to')}
_cur_n={(x['id'],x['lang']):x['text'] for x in names if x['entity_type']=='node' and not x.get('line') and not x.get('valid_from') and not x.get('valid_to')}
_cur_k={x['id']:x.get('kana') for x in names if x['entity_type']=='node' and x['lang']=='ja' and not x.get('line') and not x.get('valid_from') and not x.get('valid_to')}
_rn=0;_RRN=set()
for x in names:
    if x['entity_type']!='route' or x.get('valid_from') or x.get('valid_to') or x['id'] not in routes:continue
    r_=routes[x['id']];l_=r_['line'];sep='～' if x['lang']=='ja' else '~'
    a_,b_=r_.get('from'),r_.get('to')
    if (a_,l_,x['lang']) not in _lln and (b_,l_,x['lang']) not in _lln:continue
    ca,cb=_cur_n.get((a_,x['lang'])),_cur_n.get((b_,x['lang']))
    if not ca or not cb or x['text']!=f'{ca}{sep}{cb}':continue
    x['text']=f"{_lln.get((a_,l_,x['lang']),ca)}{sep}{_lln.get((b_,l_,x['lang']),cb)}";_rn+=1;_RRN.add(x['id'])
    if x['lang']=='ja':
        ka=_llk.get((a_,l_)) if (a_,l_,'ja') in _lln else _cur_k.get(a_);kb=_llk.get((b_,l_)) if (b_,l_,'ja') in _lln else _cur_k.get(b_)
        x['kana']=f'{ka}～{kb}' if ka and kb else None
print('끝난 노선 계통 이름을 마지막 날 이름으로',_rn)
# 노선·회사·계통의 읽기 (data/overrides/kana_fix.json, 위키 첫 문장의 읽기). 표시 이름이 바뀌면 읽기도 다시 봐야 하므로 멈춘다
_kf=ovr('kana_fix.json')
_kh=set()
# 계통 이름의 읽기 규칙 (data/README.md 「사례 행 대신 규칙이 내는 값」): 계통의 일본어 이름이 「시작 노드 이름～끝 노드 이름」이면 읽기는 「시작 노드 읽기～끝 노드 읽기」다.
# kana_fix.json의 route 행이 있으면 그 값이 이긴다(이름 토막이 끝 노드 이름과 다른 계통, 계통 읽기와 노드 읽기가 다른 계통). 규칙 값과 같은 route 행은 멈춘다
_rkn=0
# 이름 토막이 지금 끝 노드 이름과 다른 계통(끝 역 옛 자리·옛 이름, 끝 역이 바뀐 계통: 神土～沢入·塩尻～篠ノ井·西鉄福岡（天神）～大牟田)은 토막마다
# 그 계통 노드(정차 행과 두 끝)의 이름 행(옛 이름·옛 자리 포함)에서 같은 글자의 읽기를 찾는다. 토막 하나에 읽기가 하나로 정해질 때만 쓴다(11회차 1차 전수 점검 보완 1: 읽기 빈 15건)
_RN=collections.defaultdict(set)
for s_ in stops:_RN[s_['route_id']].add(s_['node_id'])
for r_,v_ in routes.items():_RN[r_]|={v_.get('from'),v_.get('to')}
_OLDJA=re.compile(r'（旧(?: \d{4})?）$')
_NK=collections.defaultdict(set)
for x in names:
    if x['entity_type']=='node' and x['lang']=='ja' and x.get('kana') and x.get('text'):_NK[(x['id'],_OLDJA.sub('',x['text']))].add(x['kana'])
_LNOD=collections.defaultdict(set)
for r_,v_ in _RN.items():
    if r_ in routes:_LNOD[routes[r_].get('line')]|=v_
_NKT=collections.defaultdict(set)
for (n_,t_),k_ in _NK.items():_NKT[t_]|=k_
def _part_k(rid_,t_):
    # 넓혀 찾는다: 그 계통 노드 → 같은 노선 노드 → 모든 노드. 그 글자가 처음 나오는 범위에서 읽기가 하나일 때만 쓴다
    # (天満町～広電西広島·北初富～西白井·京成成田～東成田는 끝이 바뀌어 토막 역이 계통 밖, 富山～岩瀬浜은 노선 밖 富山)
    for sc_ in (_RN.get(rid_,()),_LNOD.get((routes.get(rid_) or {}).get('line'),())):
        k_={k for n_ in sc_ for k in _NK.get((n_,t_),())}
        if k_:return next(iter(k_)) if len(k_)==1 else None
    k_=_NKT.get(t_,set())
    return next(iter(k_)) if len(k_)==1 else None
_rkn2=[]
for x in names:
    k_=x['entity_type']+':'+x['id']
    if x['lang']!='ja':continue
    # 위 넓힌 규칙: 끝난 노선 계통(_RRN)도 이름 행에 읽기가 없으면 여기서 채운다(足尾線 옛 선로 神土～沢入은 보정 행 이름이라 마지막 날 이름 읽기가 붙지 않았다)
    if x['entity_type']=='route' and not x.get('valid_from') and not x.get('valid_to') and x['id'] in routes and k_ not in _kf and not x.get('kana') and x['text'].count('～')==1 \
       and not (x['id'] not in _RRN and f"{_cur_n.get((routes[x['id']].get('from'),'ja'))}～{_cur_n.get((routes[x['id']].get('to'),'ja'))}"==x['text']):
        p_=x['text'].split('～');k1_,k2_=_part_k(x['id'],p_[0]),_part_k(x['id'],p_[1])
        if k1_ and k2_:x['kana']=f'{k1_}～{k2_}';_rkn2.append(x['id']);continue
    if x['entity_type']=='route' and not x.get('valid_from') and not x.get('valid_to') and x['id'] in routes and x['id'] not in _RRN:
        a_,b_=routes[x['id']].get('from'),routes[x['id']].get('to')
        rule_=f'{_cur_k[a_]}～{_cur_k[b_]}' if _cur_k.get(a_) and _cur_k.get(b_) and x['text']==f"{_cur_n.get((a_,'ja'))}～{_cur_n.get((b_,'ja'))}" else None
        if k_ in _kf:
            # 규칙이 낼 수 있는 이름(양 끝 역 이름을 이은 꼴)에는 행을 두지 않는다. 같은 값이면 군더더기, 다른 값이면 역 읽기와 맞서는 사본이다 (9-2회차 사용자 결정 2-1: 역 읽기를 고치면 계통 읽기도 따라간다)
            if not _nopatch and rule_ and _kf[k_]['text']==x['text']:err('kana_fix_rule_same' if _kf[k_]['kana']==rule_ else 'kana_fix_rule_conflict',k_)
        elif rule_:
            if x.get('kana')!=rule_:_rkn+=1
            x['kana']=rule_;continue
    if k_ not in _kf:continue
    # 끝난 노선 계통 이름을 마지막 날 이름으로 다시 이은 것은 그 옛 이름들의 읽기로 이미 읽기를 정했다
    if x['entity_type']=='route' and x['id'] in _RRN:_kh.add(k_);continue
    if _kf[k_]['text']==x['text']:x['kana']=_kf[k_]['kana'];_kh.add(k_);continue
    # 사업자 머리를 붙인 노선 이름(위 머리 맞춤)은 읽기 앞에도 머리 읽기(hand_tables PREFIX_KANA)를 붙인다
    _p=x['text'][:-len(_kf[k_]['text'])] if x['entity_type']=='line' and x['text'].endswith(_kf[k_]['text']) else None
    if _p and _p in PREFIX_KANA:x['kana']=PREFIX_KANA[_p]+_kf[k_]['kana'];_kh.add(k_)
for k_ in sorted(set(_kf)-_kh):
    if not _nopatch:err('kana_fix_unused',(k_,_kf[k_]['text']))
# 사업자 시대 노선 이름(c5_period _era_names)과 숨은 화물 노선 이름(c4_write)은 지금 이름에서 만든 것이라 읽기도 같은 토막으로 만든다:
# 시대 이름 = 그때 사업자 머리 읽기 + (지금 노선 읽기 − 지금 사업자 머리 읽기), 화물 노선 = 모선 읽기 + かもつ.
# 머리 읽기는 hand_tables PREFIX_KANA(상표 머리)나 사업자 이름의 읽기다. 토막 하나라도 읽기가 없으면 비워 둔다(井華鉱業·別子鉱業). 짐작해 채우지 않는다
_co=lambda s:re.sub(r'^株式会社|株式会社$','',s or '')
_opk={x['id']:(_co(x['text']),x.get('kana')) for x in names if x['entity_type']=='operator' and x['lang']=='ja' and not x.get('valid_from') and not x.get('valid_to')}
_lnk={x['id']:x for x in names if x['entity_type']=='line' and x['lang']=='ja' and not x.get('line') and not x.get('valid_from') and not x.get('valid_to')}
def _headk(h_,o_):
    if not h_:return ''
    return PREFIX_KANA.get(h_) or (_opk[o_][1] if _opk.get(o_,('',))[0]==h_ else None)
_erk=[];_erx=[]
for x in names:
    if x['entity_type']!='line' or x['lang']!='ja' or x.get('kana'):continue
    k_=None;c_=_lnk.get(x['id'])
    if x.get('source')=='rule:operator_era':
        h0_,o0_,h1_,o1_,only_=ERA_PARTS[(x['id'],x.get('valid_from') or '0000')];k0_,k1_=_headk(h0_,o0_),_headk(h1_,o1_)
        if only_:k_=k1_ if x['text']==h1_ else None
        elif c_ and c_.get('kana') and k0_ is not None and k1_ is not None and c_['text'].startswith(h0_) and c_['kana'].startswith(k0_):
            r_,rk_=c_['text'][len(h0_):],c_['kana'][len(k0_):]
            k_=k1_+rk_ if x['text']==h1_+r_ else rk_ if x['text']==r_ else None
    elif x['id'].endswith('_freight') and x['text'].endswith('（貨物）') and not x.get('valid_from') and not x.get('valid_to'):
        # 숨은 노선 이름은 모선 이름의 사업자 머리를 뗀 꼴일 수 있다(志摩線（貨物） ↔ 近鉄志摩線)
        c_=_lnk.get(x['id'][:-len('_freight')]);b_=x['text'][:-len('（貨物）')]
        if c_ and c_.get('kana') and c_['text'].endswith(b_):
            h_=c_['text'][:-len(b_)];hk_=PREFIX_KANA.get(h_) if h_ else ''
            if hk_ is not None and c_['kana'].startswith(hk_):k_=c_['kana'][len(hk_):]+'（かもつ）'
    else:continue
    if k_:x['kana']=k_;_erk.append(x)
    else:_erx.append((x['id'],x['text']))
_lpdb=sqlite3.connect(mp)
_lpdb.executemany("update line_period set kana=? where line_id=? and name_ja=? and kana is null and source like 'rule:operator_era%'",[(x['kana'],x['id'],x['text']) for x in _erk]);_lpdb.commit();_lpdb.close()
print('지금 이름에서 만든 노선 이름의 읽기',len(_erk),'토막 읽기가 없어 비움',len(_erx),_erx)
print('계통 이름 읽기를 끝 노드 읽기로',_rkn,'토막을 계통 노드의 옛 이름·옛 자리 읽기로',len(_rkn2),_rkn2)
db=sqlite3.connect(np_);_DB='names';_WROTE=set()
_wt_c4_write._DB=_DB  # 구획 4(c4_write)의 함수가 이 이름을 나중에 읽는다
_wt_c4_write._WROTE=_WROTE  # 구획 4(c4_write)의 함수가 이 이름을 나중에 읽는다
_wt_c4_write.db=db  # 구획 4(c4_write)의 함수가 이 이름을 나중에 읽는다
WARN['line_last_name_no_kana']=_LLN_MISS
WARN['line_last_name_collide']=_LLN_COL
print('끝난 노선 마지막 날 이름이 같은 계통 다른 역 지금 이름과 같아 지금 이름으로 둠',len(_LLN_COL),_LLN_COL[:10])
print('끝난 노선의 마지막 날 이름(노선 전용)',sum(1 for x in _LLN if x['lang']=='ja' and not x.get('valid_from') and not x.get('valid_to')),'노선 한정 기간 행',_LLN_CP,'못 만듦',len(_LLN_MISS))
WARN['line_unused_name']=_LUN
# 옛 이름 기간 행의 글자가 지금 이름과 같고 읽기도 같으면(읽기가 없으면 같은 것으로 봄) 그 기간은 이름이 바뀐 것이 아니다. 기간 행과 그 기간의 한국어·영어 병기 행을 만들지 않는다.
# 같은 글자에 읽기만 바뀐 역(苅田 かりた→かんだ, 2회차 결정 U13)은 남는다 (3회차 kyushu_1-010, 8회차 W1b)
_cur_ja={}
for x in names:
    if x['lang']=='ja' and not x.get('line') and not x.get('valid_from') and not x.get('valid_to'):_cur_ja.setdefault((x['entity_type'],x['id']),x)
_svc_all=collections.defaultdict(dict)
for x in names:
    if x['entity_type']=='service' and x['lang'] in ('ko','en') and not x.get('line'):_svc_all[x['id'],x['lang']][x.get('valid_from'),x.get('valid_to')]=x['text']
def _svc_dif(x):
    return any(v_.get((x.get('valid_from'),x.get('valid_to')),v_.get((None,None)))!=v_.get((None,None)) for v_ in (_svc_all[x['id'],l_] for l_ in ('ko','en')))
_same_per=set();_kmove=[]
for x in names:
    if x['lang']!='ja' or x.get('line') or not (x.get('valid_from') or x.get('valid_to')):continue
    c_=_cur_ja.get((x['entity_type'],x['id']))
    if c_ and c_['text']==x['text'] and (not x.get('kana') or not c_.get('kana') or x['kana']==c_['kana']):
        # 운행 계통은 한국어 이름 앞에 회사가 붙어, 일본어가 같아도 그 기간 한국어·영어가 지금과 다를 수 있다(京福電気鉄道 → えちぜん鉄道 三国芦原線 2003). 그때는 세 언어를 같은 기간으로 둔다 (2026-12-27)
        if x['entity_type']=='service' and _svc_dif(x):continue
        _same_per.add((x['entity_type'],x['id'],x.get('valid_from'),x.get('valid_to')))
        # 빼는 기간 행에만 읽기가 있으면 같은 글자 지금 이름의 읽기다(같은 노드의 자기 이름). 지금 이름에 옮기고, 읽기가 없어 일본어 표기 그대로(ja_as_is)이던
        # 한국어·영어도 그 기간 행의 것으로 바꾼다 (京阪 別所 옛 자리: 1940–1967 「別所 べっしょ」 행을 빼며 지금 이름 別所가 읽기 없이 남던 것, 10회차 G1 kinki_1-08)
        if x.get('kana') and not c_.get('kana'):c_['kana']=x['kana'];c_['reading_source']=x.get('reading_source');_kmove.append((x['entity_type'],x['id'],x.get('valid_from'),x.get('valid_to')))
_kmv_set=set(_kmove);_kmv_alt={}
for x in names:
    if x['lang'] in ('ko','en') and not x.get('line') and (x['entity_type'],x['id'],x.get('valid_from'),x.get('valid_to')) in _kmv_set:_kmv_alt[(x['entity_type'],x['id'],x['lang'])]=x
for x in names:
    if x['lang'] in ('ko','en') and not x.get('line') and not x.get('valid_from') and not x.get('valid_to') and x.get('source')=='ja_as_is':
        y_=_kmv_alt.get((x['entity_type'],x['id'],x['lang']))
        if y_:x['text']=y_['text'];x['source']=y_.get('source') or 'rule'
print('뺀 같은 이름 기간 행의 읽기를 지금 이름으로',len(_kmove),_kmove[:10])
_n0=len(names)
names=[x for x in names if x.get('line') or (x['entity_type'],x['id'],x.get('valid_from'),x.get('valid_to')) not in _same_per]
_wt_c1_overrides.names=names  # 구획 1(c1_overrides)의 함수가 이 이름을 나중에 읽는다
print('지금 이름과 같은 옛 이름 기간 행 뺌',len(_same_per),'행',_n0-len(names))
# 지금 이름으로 바뀐 옛 이름은 마지막 영업일 전에 끝난다 (사용자 결정 2026-12-04 5, 10회차 W5).
# 폐역의 기간 이름 가운데 끝을 범위로만 알고 그 범위가 마지막 정차일까지 닿는 것은, 그 글자가 역의 기본 이름(지금 이름)과 다르면 기본 이름으로 바뀐 날이
# 폐역 전이다: 영업이 끝난 역의 이름은 바뀌지 않는다. 그 범위의 끝(가장 늦은 날)을 마지막 영업일로 줄인다. 그러면 아래 「마지막 날 이름」으로 늘이지 않고,
# 앱의 그날 이름 규칙(period.dart nameEndDay: 정해지지 않은 넓은 범위면 가장 이른 날부터 뒤 이름)에 따라 기본 이름이 된다.
# 끝이 하루로 정해진 이름(그 날짜가 근거), 정차 끝의 범위를 그대로 물려받은 이름(범위의 가장 이른 날이 정차 끝보다 이르지 않음: 폐역 때문에 끝난 이름),
# 표식 이름(기본 이름 + 仮乗降場 등 꼬리), 폐역 뒤에도 다른 것으로 남는 노드(아래 규칙과 같은 조건)는 그대로다
_CLIPNM=[]
_bja0={x['id']:x['text'] for x in names if x['entity_type']=='node' and x['lang']=='ja' and not x.get('line') and not x.get('valid_from') and not x.get('valid_to')}
_clipk={}
for x in names:
    if x['entity_type']!='node' or x['lang']!='ja':continue
    x_=x['id'];b_=_NLAST.get(x_);v_=x.get('valid_to')
    if not b_ or b_>='9999' or v_ in (None,'ongoing') or x_ not in _bja0:continue
    lo_,hi_=lohi(v_)
    if not lo_ or not hi_ or lo_==hi_:continue
    lasthi_=_NLASTHI.get(x_) or b_
    if hi_<max(b_,lasthi_) or lo_>=b_:continue
    if (nodes.get(x_) or {}).get('kind') in ('signal','junction','pref_boundary') or _SIGW.search(_bja0[x_]):continue
    if any(a_>=b_ and k_!='none' for a_,_,k_ in _IDENT.get(x_,())):continue
    if x['text']==_bja0[x_] or (x['text'].startswith(_bja0[x_]) and STOP_TAIL.fullmatch(x['text'][len(_bja0[x_]):])):continue
    # 마지막 영업일 = 정차 끝(첫 무효일)의 가장 늦은 날의 전날
    last_=(_dt0.date.fromisoformat(lasthi_)-_dt0.timedelta(days=1)).isoformat()
    left_=v_[1:v_.index('..')] if v_.startswith('[') and '..' in v_ else v_
    _clipk[(x_,x.get('line'),x.get('valid_from'),v_)]=f'[{left_}..{last_}]'
for x in names:
    k_=(x['id'],x.get('line'),x.get('valid_from'),x.get('valid_to'))
    if x['entity_type']=='node' and k_ in _clipk:
        if x['lang']=='ja':_CLIPNM.append((x['id'],x['text'],x.get('line'),x.get('valid_from'),x['valid_to'],_clipk[k_],_bja0[x['id']]))
        x['valid_to']=_clipk[k_]
print('지금 이름으로 바뀐 옛 이름의 끝을 마지막 영업일로',len(_CLIPNM),_CLIPNM[:12])
os.makedirs(os.path.join(ROOT,'data','candidates'),exist_ok=True)  # 깨끗한 복제본(CI)에는 추적 밖 폴더가 없다
json.dump([dict(node=a,text=b,line=c,valid_from=d,valid_to_old=e,valid_to_new=f,current=g) for a,b,c,d,e,f,g in sorted(_CLIPNM,key=str)],open(os.path.join(ROOT,'data','candidates','renamed_before_close.json'),'w',encoding='utf-8'),ensure_ascii=False,indent=1)
# 폐역의 이름은 마지막 영업일의 이름이다. 마지막 정차일까지 이어지던 기간 이름(仮乗降場 표식·옛 이름)은 폐역 뒤 날짜에도 그 이름으로 둔다.
# 기간이 폐역 날에 끝나 폐역 뒤 화면(오늘)에서 기본 이름으로 돌아가던 것 (函館本線 越路仮乗降場 1951–1962가 「越路」로 보임, 사용자 지적 2026-11-21).
# 폐역 뒤에도 그 노드가 다른 것으로 남으면(신호장·분기점: 기본 이름이 信号場 등, 노드 종류, 근거 표에서 폐역 뒤 정체가 있음, 폐역 뒤 시작하는 다른 이름) 기본 이름이 지금 이름이라 늘이지 않는다
_LASTNM=[];_lastk=set()
_bja={x['id']:x['text'] for x in names if x['entity_type']=='node' and x['lang']=='ja' and not x.get('line') and not x.get('valid_from') and not x.get('valid_to')}
_nmof=rows_by((x for x in names+_route_marked if x['entity_type']=='node'),lambda x:x['id'])   # 노드 → 이름 행
for x_,b_ in _NLAST.items():
    if b_>='9999':continue
    if (nodes.get(x_) or {}).get('kind') in ('signal','junction','pref_boundary') or _SIGW.search(_bja.get(x_) or ''):continue
    if any(a_>=b_ and k_!='none' for a_,_,k_ in _IDENT.get(x_,())):continue
    mine_=_nmof.get(x_,[])
    if any(x.get('valid_from') and _lo(x['valid_from'])>=b_ for x in mine_):continue
    for x in mine_:
        v_=x.get('valid_to')
        if v_ in (None,'ongoing'):continue
        if (lohi(v_)[1] or lohi(v_)[0] or '0000')>=max(b_,_NLASTHI.get(x_) or b_) and (not x.get('valid_from') or _lo(x['valid_from'])<b_):
            # 한 이름은 한 행으로 둔다: 끝을 비워 폐역 뒤로 잇는다. 시작이 없던 행(옛 이름 「~까지」)은 그 역 첫 정차일을 시작으로 적어
            # 기간 없는 행(기본 이름과 겹침)이 되지 않게 한다 (같은 글자 행이 이어 붙는 K40도 생기지 않음)
            _LASTNM.append((x_,x['lang'],x['text'],x.get('line'),v_))
            if not x.get('valid_from'):x['valid_from']=_NFIRST[x_]
            x['valid_to']=None
            _lastk.add((x_,x['lang'],x.get('line')))
# 마지막 이름을 늘인 대상의 시작 없는 이름(옛 이름 「~까지」)도 첫 정차일을 시작으로 적는다. 안 그러면 기간 행이 모든 날을 덮어 기본 이름의 기간이 비는데,
# 역이 없던 때의 이름은 옛 이름이 아니라 기본 이름이다 (広島港（旧）: 宇品終点 1951-04-01~1960-03-30)
for x in names:
    if x['entity_type']=='node' and x.get('valid_to') and not x.get('valid_from') and (x['id'],x['lang'],x.get('line')) in _lastk and _NFIRST[x['id']]<_lo(x['valid_to']):x['valid_from']=_NFIRST[x['id']]
print('폐역 뒤에도 마지막 이름으로 늘인 이름 행',len(_LASTNM),[r for r in _LASTNM if r[1]=='ja'][:12])
# 마지막 그물(이름 표를 쓰기 바로 전, 모든 읽기 채움 뒤): 읽기 없는 이름 행(역·열람 전용 역, 기간·노선 한정 포함)은 같은 (노선, 기간)의 한국어·영어 행을 반드시 갖는다. 위 규칙들(지금 이름 ja_as_is, 옛 이름 병기)이
# 걸러 낸 꼴(같은 끝 날 다른 이름이 병기를 가져간 옛 이름 護国神社前 玉里道, 이름 행이 아예 없던 열람 전용 역 旭町·大町·武田)도 일본어 표기 그대로 둔다 (5회차 2026-11-24)
# 기간 이름(옛 이름·표식 기간 이름·노선 한정 기간 행) 가운데 읽기가 없어 한국어·영어가 일본어 표기 그대로(ja_as_is)이거나 없는 것은 싣지 않는다.
# 그 기간은 지금 이름이 보이고 일본어 표기는 찾기 별칭(old_title)으로 남는다 (10회차 조사 4차, 사용자 지시 2026-12-07: 앱 화면에 언어가 섞이면 안 됨).
# 기간 없는 지금 이름은 읽기가 없어도 빼지 않는다(사용자 결정 2026-11-16, 아래 그물의 ja_as_is)
_lvk=lambda x:(x['entity_type'],x['id'],x.get('line'),x.get('valid_from'),x.get('valid_to'))
_okl=collections.defaultdict(set)
for x in names:
    if x['entity_type']=='node' and x['lang'] in ('ko','en') and x.get('source')!='ja_as_is':_okl[_lvk(x)].add(x['lang'])
_dropk={_lvk(x) for x in names if x['entity_type']=='node' and x['lang']=='ja' and not x.get('kana') and (x.get('valid_from') or x.get('valid_to')) and _okl[_lvk(x)]!={'ko','en'}}
_dropped=[x for x in names if _lvk(x) in _dropk]
names[:]=[x for x in names if _lvk(x) not in _dropk]
for x in _dropped:
    if x['lang']=='ja':aliases.append(dict(entity_type='node',id=x['id'],lang='ja',text=re.sub(r'（旧(?: \d{4})?）','',x['text']),kind='old_title'))
print('읽기 없는 기간 이름을 찾기 별칭으로',len(_dropk),sorted({(k_[1],x['text']) for x in _dropped if x['lang']=='ja' for k_ in [_lvk(x)]})[:30])
_have_lv={(x['entity_type'],x['id'],x['lang'],x.get('line'),x.get('valid_from'),x.get('valid_to')) for x in names}
_asis2=[]
for x in list(names):
    if x['entity_type'] not in ('node','archive') or x['lang']!='ja' or x.get('kana'):continue
    for lang_ in ('ko','en'):
        k_=(x['entity_type'],x['id'],lang_,x.get('line'),x.get('valid_from'),x.get('valid_to'))
        if k_ in _have_lv:continue
        _have_lv.add(k_);_asis2.append(dict(entity_type=x['entity_type'],id=x['id'],lang=lang_,text=x['text'],source='ja_as_is',**({'line':x['line']} if x.get('line') else {}),**({'valid_from':x['valid_from']} if x.get('valid_from') else {}),**({'valid_to':x['valid_to']} if x.get('valid_to') else {})))
names+=_asis2
_wt_c1_overrides.names=names  # 구획 1(c1_overrides)의 함수가 이 이름을 나중에 읽는다
print('읽기 없는 이름의 빠진 한국어·영어를 일본어 표기로',len(_asis2),_asis2[:4])
# 「노드|그 일본어 이름」 공식 영어는 컴파일 때 붙는 보정 행(source_patch)에도 앞선다. 생성 단계(en_rules.fix_nodes)는 보정 행을 못 보아
# 蛍茶屋支線 浜町アーケード(2018~, 노선 한정 기간 행)가 규칙 꼴 「Hamanomachiakedo」로 남았다 (10-2회차 D1)
import en_rules as _enrO
_OFF6=_enrO.load_official();_JAW6=_enrO.load_jawiki()
_jx6={(x['id'],x.get('line'),x.get('valid_from'),x.get('valid_to')):x['text'] for x in names if x['entity_type']=='node' and x['lang']=='ja'}
for x in names:
    if x['entity_type']!='node' or x['lang']!='en' or x.get('source')=='official':continue
    j_=_jx6.get((x['id'],x.get('line'),x.get('valid_from'),x.get('valid_to')))
    if not j_:continue
    # 꼬리 표식 이름(〇〇仮停車場·〇〇乗降場 등 _MARK_TAILS)은 공식 키가 이름만일 수 있어 꼬리를 뗀 이름으로도 찾는다. 앞의 두 찾기가 먼저다
    tl_=_mark_tail(j_)
    # 보정 열쇠의 (臨)은 반각 괄호다. DB의 표식은 전각이라 맞춰 찾는다(玄武洞 1912~1918 공식 Gembudo가 걸리지 않던 것)
    jh_=j_.replace('（臨）','(臨)');s6_='official'
    v_=next((_OFF6[k_] for k_ in (x['id']+'|'+j_,x['id']+'|'+jh_,x['id']+'|'+_enrO.plainja(j_)) if k_ in _OFF6),None) or (tl_ and _OFF6.get(x['id']+'|'+j_[:-len(tl_)]))
    # 공식이 없으면 일본어 위키 정보칸 로마자가 규칙보다 앞선다(DESIGN §9.1 ②). 표식 붙은 이름은 그 이름 열쇠가 있을 때만
    if not v_ and jh_!=j_ and x.get('source')=='rule' and x['id']+'|'+jh_ in _JAW6:v_=_JAW6[x['id']+'|'+jh_];s6_='wikipedia'
    if not v_:continue
    # 표식 붙은 이름((臨)玄武洞·〇〇仮乗降場·〇〇仮停車場)의 공식 값은 이름만이다. 영어 표식(seasonal·temp.)은 MARK 규칙대로 붙인다
    mk_='rinji' if j_.startswith(('（臨）','(臨)')) else 'kari' if tl_ is not None else None
    t_=v_['en']
    if mk_ and not t_.endswith(MARK[mk_]['en'].format('').strip()):t_=MARK[mk_]['en'].format(t_)
    x['text']=t_;x['source']=s6_
# 노드 열쇠(지금 이름) 공식 영어도 기본 이름 행(노선 한정·기간 없음)에 컴파일 때 건다. 생성 단계(en_rules.fix_nodes)는 시드 동결 뒤 돌지 않아,
# 동결 때 흡수한 손 행(zz_hand.yaml의 新宿 京王新線)이나 동결 뒤 더한 공식 행(温泉前（旧）)이 규칙 출처로 남았다 (12회차 2차 동결 독립 감사 F2).
# 옛 표식 （旧）은 아래 표식 규칙이 다시 단다. 공식 행에 ja가 있으면 지금 일본어 이름(표식 뗀 꼴)과 같을 때만 건다
_bja6={x['id']:x['text'] for x in names if x['entity_type']=='node' and x['lang']=='ja' and not x.get('line') and not x.get('valid_from') and not x.get('valid_to')}
_EN_BASE_OFF=[]
for x in names:
    if x['entity_type']!='node' or x['lang']!='en' or x.get('source')=='official' or x.get('line') or x.get('valid_from') or x.get('valid_to'):continue
    v_=_OFF6.get(x['id'])
    if not v_ or x['id'] not in _bja6:continue
    if v_.get('ja') and _enrO.plainja(re.sub(r'（旧(?: \d{4})?）$','',_bja6[x['id']]))!=_enrO.plainja(v_['ja']):continue
    m_=re.search(r' \(old(?: \d{4})?\)$',x['text'])
    _EN_BASE_OFF.append((x['id'],x['text'],v_['en']))
    x['text']=v_['en']+(m_.group(0) if m_ else '');x['source']='official'
print('노드 열쇠 공식 영어를 컴파일에서 건 기본 이름 행',len(_EN_BASE_OFF),_EN_BASE_OFF[:6])
# 옛 역 표식 （旧）·(구)·(old)를 세 언어에 맞춘다 (10-2회차 C6). 앱은 열람 중인 날·노선의 이름 하나만 보이므로 한 언어만 표식이 있으면
# 같은 역이 언어마다 다른 역처럼 보이거나, 한 노선 일람에 같은 이름 두 줄이 된다.
#  ① 한 노선에 서던 두 공개 노드의 기본 이름이 어느 언어로든 같고 한쪽이 다른 쪽이 서기 전에 닫혔으면(安芸亀山 → あき亀山: 한국어·영어는 같은 아키카메야마),
#     먼저 닫힌 쪽 기본 이름 세 언어에 표식을 단다. 두 역이 한때 함께 섰어도 한쪽이 먼저 서고 먼저 닫혔으면 그쪽이 옛 역이다(①b)
#  ② 표식이 붙은 기본 이름끼리 같으면(夕張（旧） 2대째·3대째, 桜島（旧）) 표식에 마지막 영업 해를 넣어 가른다(（旧 1985）·(구 1985)·(old 1985))
#  ③ 같은 노드(열람 전용 역·계통 포함)·노선·기간의 이름 행 가운데 한 언어라도 표식이 있으면 나머지 언어에도 단다(東塩竈 기간 행: 한국어 (구)·영어 (old)뿐이던 것)
_OLDRE={'ja':re.compile(r'（旧(?: (\d{4}))?）$'),'ko':re.compile(r'\(구(?: (\d{4}))?\)$'),'en':re.compile(r' \(old(?: (\d{4}))?\)$')}
def _old_mark(lang_,text_,year_=None):
    t_=_OLDRE[lang_].sub('',text_)
    y_=f' {year_}' if year_ else ''
    return t_+{'ja':f'（旧{y_}）','ko':f'(구{y_})','en':f' (old{y_})'}[lang_]
_dflt={}
for x in names:
    if x['entity_type']=='node' and x['lang'] in _OLDRE and not x.get('line') and not x.get('valid_from') and not x.get('valid_to') and x['id'] in pub:_dflt.setdefault((x['id'],x['lang']),x)
_lspan={}
for s_ in stops:
    if not s_['is_stop'] or s_['route_id'] not in routes or s_['node_id'] not in pub:continue
    k_=(routes[s_['route_id']]['line'],s_['node_id']);f_=_lo(s_['valid_from']) if s_.get('valid_from') else '0000-01-01';u_=_lo(s_['valid_to'] or 'ongoing',True)
    a_,b_=_lspan.get(k_,(f_,u_));_lspan[k_]=(min(a_,f_),max(b_,u_))
_byl=collections.defaultdict(list)
for (l_,n_),v_ in _lspan.items():_byl[l_].append(n_)
_OLDMARKED=[];_OLDYEAR=[]
for l_ in sorted(_byl):
    for lang_ in ('ja','ko','en'):
        grp_=collections.defaultdict(list)
        for n_ in _byl[l_]:
            x_=_dflt.get((n_,lang_))
            if x_:grp_[x_['text']].append(n_)
        for t_,ns_ in grp_.items():
            for a_ in ns_:
                if _OLDRE['ja'].search((_dflt.get((a_,'ja')) or {}).get('text','')):continue
                # 겹쳐 선 적이 있어도 먼저 서고 먼저 닫힌 쪽이 옛 역이다(①b). 島原鉄道線 秩父ヶ浦(1930~1964, 43.9 km)와 秩父が浦(1932~1952 秩父ヶ浦公園前·1964~2008, 44.5 km)는
                # 일본어는 ヶ/が로 다르지만 한국어·영어가 같은 치치부가우라·Chichibugaura라 한 노선 일람에 같은 이름 두 줄이었다 (12회차 2차 동결 독립 감사 1회차 F2, 영구 감사 K245)
                if any(b_!=a_ and (_lspan[(l_,a_)][1]<=_lspan[(l_,b_)][0] or (_lspan[(l_,a_)][0]<_lspan[(l_,b_)][0] and _lspan[(l_,a_)][1]<_lspan[(l_,b_)][1])) for b_ in ns_):
                    for lg_ in ('ja','ko','en'):
                        y_=_dflt.get((a_,lg_))
                        if y_ and not _OLDRE[lg_].search(y_['text']):y_['text']=_old_mark(lg_,y_['text'])
                    _OLDMARKED.append((l_,a_,t_))
_last_year={n_:str(_dt0.date.fromisoformat(d_)-_dt0.timedelta(days=1))[:4] for n_,d_ in _NLAST.items() if d_<'9999' and re.fullmatch(r'\d{4}-\d\d-\d\d',d_)}
for l_ in sorted(_byl):
    for lang_ in ('ja','ko','en'):
        grp_=collections.defaultdict(list)
        for n_ in _byl[l_]:
            x_=_dflt.get((n_,lang_))
            if x_ and _OLDRE[lang_].search(x_['text']):grp_[x_['text']].append(n_)
        for t_,ns_ in grp_.items():
            if len(set(ns_))<2:continue
            for a_ in sorted(set(ns_)):
                if a_ not in _last_year:continue
                for lg_ in ('ja','ko','en'):
                    y_=_dflt.get((a_,lg_))
                    if y_ and _OLDRE[lg_].search(y_['text']):y_['text']=_old_mark(lg_,y_['text'],_last_year[a_])
                _OLDYEAR.append((l_,a_,_last_year[a_]))
# ③은 노드만이 아니라 열람 전용 역(archive)·계통(route)에도 같다. 열람 전용 옛 역 9곳(武蔵小杉（旧）·東府中（旧）…)이 일본어만 （旧）이라
# 한국어·영어 화면에서 지금 역과 같은 이름으로 보였다 (12회차 2차 동결 독립 감사 1회차 F1, 영구 감사 K244). 계통 이름 가운데 표식(新浜松（旧）～八幡)은
# 꼬리 규칙이 보지 않으므로 그대로 둔다(K244가 세 언어 짝을 따로 본다)
_grp3=collections.defaultdict(dict)
for x in names:
    if x['entity_type'] in ('node','archive','route') and x['lang'] in _OLDRE:_grp3[(x['entity_type'],x['id'],x.get('line'),x.get('valid_from'),x.get('valid_to'))][x['lang']]=x
_OLDPAR=[]
for k_,g_ in _grp3.items():
    if len(g_)<3:continue
    hit_=[lg_ for lg_,x_ in g_.items() if _OLDRE[lg_].search(x_['text'])]
    if not hit_ or len(hit_)==3:continue
    yr_=next((m_.group(1) for lg_ in hit_ for m_ in [_OLDRE[lg_].search(g_[lg_]['text'])] if m_ and m_.group(1)),None)
    for lg_,x_ in g_.items():
        # 표식 행(（臨）〇〇·〇〇 (seasonal))은 꼬리가 다른 꼴이라 맞추지 않는다
        if not _OLDRE[lg_].search(x_['text']) and not re.search(r'\((seasonal|temp\.)\)$|^[(（](臨|임)[)）]|仮乗降場$|가승강장$',x_['text']):x_['text']=_old_mark(lg_,x_['text'],yr_);_OLDPAR.append(k_+(lg_,x_['text']))
print('옛 역 표식: 같은 노선 같은 이름에 표식',len(_OLDMARKED),_OLDMARKED[:6],'해로 가름',len(_OLDYEAR),_OLDYEAR[:6],'세 언어 맞춤',len(_OLDPAR),_OLDPAR[:9])
# 일본어 이름의 괄호는 전각이다(粟島（大阪屋ショップ前）, 雲泉寺（ラクテンチ下）～乙原（ラクテンチ上）). 노리츠부시 라벨이 반각 괄호라 그대로 들어와
# 한 화면에 （旧）·（臨）와 섞였다. 한국어·영어는 반각이다 (10-2회차 C5). 가져오기 대응(별칭 noritsubushi)은 원문 그대로 둔다
_FWP=[]
for x in names:
    if x['lang']=='ja' and x.get('text') and re.search(r'[()]',x['text']):
        t_=re.sub(r'\s*\(([^()]*)\)',r'（\1）',x['text'])
        if t_!=x['text']:_FWP.append((x['entity_type'],x['id'],x['text']));x['text']=t_
    elif x['lang'] in ('ko','en') and x.get('text') and re.search(r'[（）]',x['text']):
        t_=re.sub(r'\s*（([^（）]*)）',r' (\1)',x['text']).strip()
        if x['lang']=='ko':t_=re.sub(r' \((구|임)',r'(\1',t_)
        if t_!=x['text']:_FWP.append((x['entity_type'],x['id'],x['text']));x['text']=t_
print('이름 괄호를 언어 꼴로',len(_FWP),_FWP[:8])
check_dates('name',['entity_type','entity_id','lang','text','kana','source','reading_source','source_title','checked','line_id','valid_from','valid_to'],[(x['entity_type'],x['id'],x['lang'],x['text'],x.get('kana'),x.get('source'),x.get('reading_source'),x.get('source_title'),x.get('checked'),x.get('line'),x.get('valid_from'),x.get('valid_to')) for x in names])
# 열람 전용 이름은 남은 열람 전용 행(drop·drop_stop·exclude로 뺀 것 제외)의 것만 싣는다. 뺀 ID의 이름만 남은 고아 109건(a_yomiurirando_monorail 등, 12회차 M R6)
_arch_ids={a_['id'] for a_ in archive}
# 승객 미취급 정식 역(근거 표 staff_only)은 공개 노드·끝 노드가 아니어도 노선 일람에 보이므로 이름을 싣는다 (2026-11-24).
# 보이기만 하는 노드(route_stop_select *_view, VIEWN)도 같다 (12회차 F1)
_STAFFN={x_ for x_,v_ in _IDENT.items() if any(k_=='staff' for _,_,k_ in v_)}
# 원문은 그대로 둔다(기간 없는 행 = 지금 이름, 끝 NULL = 끝 모름). 4열만 t()가 채운다: 기간 없는 행의 시작은 같은 (개체, 언어, 노선 한정)에서 가장 늦게 끝난 기간 행의 끝 (DESIGN §14)
# 팩에 넣지 않는 화물선·계통의 이름은 이름 DB에 싣지 않는다: names.sqlite는 통째로 팩에 들어가는데 가리키는 대상이 팩에 없다. DB에만 두는 표(hidden_name)로 옮긴다
_hdb=sqlite3.connect(mp);_hid=schema.hidden_ids(_hdb);_ishid=lambda x:x['entity_type'] in ('line','route') and x['id'] in _hid[x['entity_type']]
_hdb.executemany('insert into hidden_name values (?,?,?,?,?,?)',sorted((x['entity_type'],x['id'],x['lang'],x['text'],x.get('kana'),x['source']) for x in names if _ishid(x) and not x.get('valid_from') and not x.get('valid_to')))
_hdb.commit();_hdb.close();_nh=len(names);names[:]=[x for x in names if not _ishid(x)];aliases[:]=[x for x in aliases if not _ishid(x)]
print('팩에 없는 화물선·계통의 이름을 hidden_name으로',_nh-len(names))
t('name',['entity_type','entity_id','lang','text','kana','source','reading_source','source_title','checked','line_id','valid_from','valid_to'],[(x['entity_type'],x['id'],x['lang'],x['text'],x.get('kana'),x.get('source'),x.get('reading_source'),x.get('source_title'),x.get('checked'),x.get('line'),x.get('valid_from'),x.get('valid_to')) for x in names if (x['entity_type']!='node' or x['id'] in pub or x['id'] in ENDPT or x['id'] in VIEWN or x['id'] in _STAFFN) and (x['entity_type']!='archive' or x['id'] in _arch_ids)])
# 역·노선별 仮乗降場·臨時駅 기간. 날짜 모름 화면의 표식에 쓴다 (사용자 결정 2026-11-07). valid_to NULL이면 지금도 仮·臨
# 끝 없는 표식은 지금도 仮·臨이라는 뜻이다 (날짜 원칙: ongoing)
_stop_mark=sorted({(a,b,c,d,e or 'ongoing') for a,b,c,d,e in _stop_mark})
t('stop_mark',['node_id','line_id','kind','valid_from','valid_to'],_stop_mark)
# 계통 한정 표식과 그 이름 (stop_status의 route). 노선 한정 표와 같은 꼴에 route_id만 더한다. 앱은 계통 화면에서 이 표를 노선 한정 행보다 먼저 본다
_route_stop_mark=sorted({(a,b,r,c,d,e or 'ongoing') for a,b,c,d,e,r in _route_stop_mark})
t('stop_mark_route',['node_id','line_id','route_id','kind','valid_from','valid_to'],_route_stop_mark)
_nr=[(x['entity_type'],x['id'],x['lang'],x['text'],x.get('kana'),x.get('source'),x.get('line'),x['route'],x.get('valid_from'),x.get('valid_to')) for x in _route_marked if x['id'] in pub]
t('name_route',['entity_type','entity_id','lang','text','kana','source','line_id','route_id','valid_from','valid_to'],_nr)
# 노리츠부시 대응표(data/overrides/noritsubushi_map.json). 공식 노선 구성과 다르게 나뉜 노리츠부시 노선명을 계통·운행 계통 별칭으로 둔다 (DESIGN §10.2)
_nm=ovr('noritsubushi_map.json')['rows']
_svid={s_['id'] for s_ in services}
for text_,v_ in _nm.items():
    if v_.get('service'):
        if v_['service'] not in _svid:err('noritsubushi_map_target',(text_,v_['service']));continue
        aliases.append(dict(entity_type='service',id=v_['service'],lang='ja',text=text_,kind='noritsubushi'))
    elif v_.get('route'):
        if v_['route'] not in routes:err('noritsubushi_map_target',(text_,v_['route']));continue
        aliases.append(dict(entity_type='route',id=v_['route'],lang='ja',text=text_,kind='noritsubushi'))
    else:err('noritsubushi_map_target',(text_,None))
# 계통 한정 역 대응(대응표 행의 stations: {노리츠부시 역 이름: 노드 ID}). 노리츠부시 구간 끝 역이 우리 계통에 없을 때만 그 계통 안에서 바꿔 읽는다.
# 전역 역 이름·검색에는 넣지 않는다(上中里를 찾아 王子가 나오면 안 된다). 내보내기는 거꾸로 쓴다 (田端信号場 실제 합류점, 5회차 2026-11-24)
_ist=[]
for text_,v_ in _nm.items():
    for st_,nd_ in (v_.get('stations') or {}).items():
        if not v_.get('route') or nd_ not in nodes:err('noritsubushi_map_station',(text_,st_,nd_));continue
        if not any(s_['node_id']==nd_ for s_ in by_route.get(v_['route'],[])):err('noritsubushi_map_station_off_route',(text_,st_,nd_));continue
        _ist.append((v_['route'],st_,nd_))
t('import_station',['route_id','text','node_id'],sorted(set(_ist)))
# 검색 색인: 한 글자 토큰. trigram은 두 글자 역명을 못 찾는다. 앱의 searchQuery와 같은 정규화를 쓴다
KOFOLD={ord('쵸'):ord('초'),ord('죠'):ord('조'),ord('쥬'):ord('주'),ord('츄'):ord('추'),ord('챠'):ord('차'),ord('쟈'):ord('자'),ord('쓰'):ord('츠')}
# 장음 기호를 뗀다(ō → o, 훈령식 ô → o). 괄호는 모두 ( )로 모은다(〈原宿〉·（原宿）·(原宿))
_LATFOLD={ord(a_):ord(b_) for a_,b_ in zip('āīūēōâîûêô','aiueoaiueo')}
_BRFOLD={**{ord(c_):ord('(') for c_ in '〈《「『【〔'},**{ord(c_):ord(')') for c_ in '〉》」』】〕'}}
def fold(t):
    out=[]
    for c in t.lower():
        o=ord(c)
        if o<0x20 or o==0x7F:continue  # 앱 foldSearchText와 같게 제어 문자는 뺀다
        if 0x300<=o<=0x36F:continue  # 따로 붙은 장음·곡절 기호 (앱과 같음)
        if 0xFF01<=o<=0xFF5E:o-=0xFEE0  # 전각 숫자·로마자·부호 → 반각 (앱과 같음)
        if 0x30A1<=o<=0x30F6:o-=0x60
        if o==0x3095:o=0x304B    # ゕ → か
        elif o==0x3096:o=0x3051  # ゖ → け
        o=KOFOLD.get(o) or _LATFOLD.get(o) or _BRFOLD.get(o,o)  # 쵸→초, 죠→조, 쥬→주, 츄→추, 챠→차, 쟈→자, 쓰→츠, 장음 기호, 괄호 (앱 foldSearchText와 같음)
        c=chr(o)
        if c.isspace() or c in '・·':continue
        out.append(c)
    return ' '.join(out)
db.execute(schema.table('names','search').ddl());_WROTE.add('search')
seen=set()
rows=[]
_hidden_lines={i for i,l in lines.items() if l.get('rule_class')=='hidden'}
# 열람 전용 이름은 master에 실린 열람 전용 역·노선만 싣는다. 사유를 달고 뺀 ID(archive_lines.json drop·drop_stop·exclude)의 이름이
# 검색에 남으면 없는 역이 찾아진다 (10회차 W5-1, 9회차 판까지 115개)
_m_=sqlite3.connect(mp);_ARCH_IDS={r_[0] for r_ in _m_.execute("select id from archive_stop union select id from archive_line order by 1")};_m_.close()
# 버스 구간 표시용 노선은 찾기에 넣지 않는다. 고를 계통이 없다. 이름에서 만드는 다른 꼴(영어·줄인 꼴·별칭)까지 여기 한 곳에서 막는다
_busl={b_['line'] for b_ in BUS}
def sadd(kind,eid,text):
    if kind=='line' and eid in _busl:return
    if not text or (kind=='line' and eid in _hidden_lines) or (kind=='route' and (routes.get(eid) or {}).get('line') in _hidden_lines):return
    if kind=='archive' and eid not in _ARCH_IDS:return
    f=fold(text)
    if f and (kind,eid,f) not in seen:
        seen.add((kind,eid,f));rows.append((f,kind,eid))
for x in names:
    if x['entity_type'] in('node','line','service') and not(x['entity_type']=='node' and x['id'] not in pub):
        sadd(x['entity_type'],x['id'],x['text']);sadd(x['entity_type'],x['id'],x.get('kana'))
    # 이름 있는 열차(DESIGN §2.13)도 찾기 색인에 넣는다. 앱은 열차 화면이 생기기 전까지 이 종류를 결과에서 뺀다(pack_reader)
    elif x['entity_type']=='named_train':sadd('named_train',x['id'],x['text']);sadd('named_train',x['id'],x.get('kana'))
    # 열람 전용 역·노선도 이름으로 찾는다. 고를 수는 없고 그 노선 화면의 자리로 간다 (사용자 결정 2026-11-08)
    elif x['entity_type']=='archive':
        sadd('archive',x['id'],x['text']);sadd('archive',x['id'],x.get('kana'))
# 계통 한정 역 이름(name_route: 福知山線 尼崎港 지선의 神崎乗降場)으로도 그 역을 찾는다
for x in _route_marked:
    if x['id'] in pub:sadd(x['entity_type'],x['id'],x['text']);sadd(x['entity_type'],x['id'],x.get('kana'))
for x in aliases:
    # 노리츠부시가 두 역을 한 줄로 묶은 이름(西浜町／浜町アーケード)은 파일을 읽고 쓸 때만 쓴다. 찾기에 넣으면 다른 역의 이름으로 이 역이 나온다
    if x['kind']=='noritsubushi' and x['entity_type']=='node' and '／' in x['text']:continue
    if x['entity_type'] in('node','line','service','named_train','archive') and not(x['entity_type']=='node' and x['id'] not in pub):sadd(x['entity_type'],x['id'],x['text'])
# 노선 별칭 「鋼索線 (叡山ケーブル)」「沖縄都市モノレール線 (ゆいレール)」의 괄호 속 통칭으로도 그 노선을 찾는다. 통칭이 이 괄호에만 있어 ゆいレール·アストラムライン·ニュートラム·和田岬線·坂本ケーブル가 안 찾혔다 (기기 순회 2026-11-27).
# 「・」로 나눈 조각 가운데 노선 이름 꼴(…線·ライン·レール·ケーブル·トラム)만 넣는다. 구간(滝川～富良野)·역 짝(碧南・吉良吉田)·옛 선로(…旧線)와, 다른 노선의 이름(秋田港線 (奥羽本線))은 넣지 않는다
_lja_all=collections.defaultdict(set)
for x in names:
    if x['entity_type']=='line' and x['lang']=='ja':_lja_all[x['text']].add(x['id'])
# 운행 계통의 이름·별칭(埼京線·仙石東北ライン)은 그 계통으로 찾으므로 노선으로 겹쳐 넣지 않는다
_svc_txt={x['text'] for x in names if x['entity_type']=='service'}|{x['text'] for x in aliases if x['entity_type']=='service'}
# 통칭(ゆいレール·ゆとりーとライン)은 접어 찾기 행에만 두면 원래 꼴(가나·장음)이 사라진다. 별칭 표(names.alias, kind nickname)에 쓰인 그대로 둔다 (감사 10-2회차 E2)
def _nlang(t_):return 'ko' if re.search(r'[가-힣]',t_) else ('en' if re.fullmatch(r"[\x20-\x7e‐–’]+",t_) else 'ja')
def _nick(et_,id_,t_,lang_=None):
    if t_:aliases.append(dict(entity_type=et_,id=id_,lang=lang_ or _nlang(t_),text=t_,kind='nickname'))
_svc_txt|=set(ovr('service_aliases.json'))
for x in aliases:
    if x['entity_type']!='route' or x['id'] not in routes:continue
    lid_=routes[x['id']].get('line')
    for nick_ in re.findall(r'[（(]([^()（）]+)[)）]',x['text']):
        for p_ in re.split(r'[・·]',nick_):
            p_=p_.strip()
            # 「支線」처럼 두 글자 이하 조각은 너무 흔해 넣지 않는다 (豊橋 東田本線 (支線))
            if len(p_)<3 or not re.search(r'(線|ライン|レール|ケーブル|ケーブルカー|トラム)$',p_) or re.search(r'旧線$|[～〜\-－–]',p_):continue
            if (p_ in _lja_all and lid_ not in _lja_all[p_]) or p_ in _svc_txt:continue
            sadd('line',lid_,p_);_nick('line',lid_,p_)
# 기존 노드와 이은 열람 전용 역(같은 자리·계승)의 이름으로도 그 노드를 찾는다. 결과에는 노드의 정식 이름이 뜬다 (5회차 2026-11-26)
_anode={a['id']:a['node'] for a in archive if a.get('kind')=='stop' and a.get('node') in pub}
for x in names:
    if x['entity_type']=='archive' and x['id'] in _anode and x['lang']=='ja':sadd('node',_anode[x['id']],x['text']);sadd('node',_anode[x['id']],x.get('kana'))
# 장음 기호가 든 공식 영어 이름(Ōmiya·Tōkyō)은 기호를 뺀 꼴로도 찾는다(fold가 색인과 검색어 모두에서 뗀다). 가나를 그대로 옮긴 꼴(oomiya·toukyou)은 공개 역 모두에 넣는다.
# 공식이 장음을 아예 적지 않는 사업자(JR東日本 Omiya)도 같은 말로 찾혀야 한다. ō가 おお인지 おう인지는 기호로 알 수 없어 읽기에서 만든다 (사용자 결정 2026-11-24, 넓힘 2026-11-25)
import en_rules as _enr
_kana_now={x['id']:x.get('kana') for x in names if x['entity_type']=='node' and x['lang']=='ja' and not x.get('valid_from') and not x.get('valid_to') and not x.get('line')}
for id_,k_ in _kana_now.items():
    if id_ in pub and k_:sadd('node',id_,_enr.romaji(k_))
# 애칭 열차도 읽기를 로마자로 쳐서 찾는다. 공식 영어 이름이 번역(TWO STARS 4047, Special Rapid)이거나 다른 철자(AMETUCHI)여도 Futatsuboshi·Ametsuchi로 찾혀야 한다.
# 장음을 그대로 옮긴 꼴(Oozora)과 줄인 꼴(Ozora)을 모두 넣는다
for x in names:
    if x['entity_type']=='named_train' and x['lang']=='ja' and x.get('kana'):
        k_=_enr.plainkana(x['kana']);sadd('named_train',x['id'],_enr.romaji(k_));sadd('named_train',x['id'],_enr.hepburn(k_,_enr.plainja(x['text'])))
# 丁目·条·号 앞의 숫자는 한자로도 아라비아 숫자로도 친다(本町六丁目 ↔ 本町6丁目, 西4丁目 ↔ 西四丁目). 한국어 이름은 읽기로 적으므로 숫자로 친 꼴을 함께 넣는다
# (혼마치로쿠초메 ↔ 혼마치6초메). 한 이름의 숫자 자리가 둘이면(北二十四条西二十丁目) 둘 다 바꾼다
_KNUM='〇一二三四五六七八九'
def _knum(n_):
    return (_KNUM[n_] if n_<10 else ('' if n_<20 else _KNUM[n_//10])+'十'+(_KNUM[n_%10] if n_%10 else '')) if 0<n_<100 else str(n_)
def _kint(s_):
    a_,p_,b_=s_.partition('十')
    if not p_:return _KNUM.index(s_) if len(s_)==1 else None
    return (_KNUM.index(a_) if a_ else 1)*10+(_KNUM.index(b_) if b_ else 0) if len(a_)<2 and len(b_)<2 else None
_KOONE={1:('이치','잇'),2:('니',),3:('산',),4:('욘','시','요'),5:('고',),6:('로쿠','롯'),7:('나나','시치'),8:('하치','핫'),9:('큐','쿠')}
def _koreads(n_):
    if not 0<n_<100:return ()
    ten_=['주'] if 10<=n_<20 else ([r_+'주' for r_ in _KOONE[n_//10]] if n_>=20 else [''])
    if n_%10:return tuple(t_+r_ for t_ in ten_ for r_ in _KOONE[n_%10])
    return tuple(x_ for t_ in ten_ for x_ in (t_,t_[:-1]+'줏',t_[:-1]+'짓'))
_CHO=('丁目','条','号');_KOCHO={'丁目':'초메','条':'조','号':'고'}
def _digit_forms(ja_,ko_):
    """(ja 다른 꼴, ko 다른 꼴). 바꿀 숫자가 없으면 None"""
    nums_=[]
    def jsub(m_):
        s_=m_.group(1);u_=m_.group(2);n_=int(s_) if s_.isdigit() else _kint(s_)
        if not n_:return m_.group(0)
        nums_.append((n_,u_));return (_knum(n_) if s_.isdigit() else str(n_))+u_
    j_=re.sub(r'([0-9]+|[一二三四五六七八九十]+)('+'|'.join(_CHO)+')',jsub,unicodedata.normalize('NFKC',ja_))
    if not nums_ or not ko_:return (j_ if nums_ else None),None
    k_=ko_.translate(KOFOLD);out_=k_
    for n_,u_ in nums_:
        s_=str(n_)+_KOCHO[u_]
        if s_ in out_:out_=out_.replace(s_,_koreads(n_)[0]+_KOCHO[u_],1);continue
        for r_ in sorted(_koreads(n_),key=len,reverse=True):
            if r_+_KOCHO[u_] in out_:out_=out_.replace(r_+_KOCHO[u_],s_,1);break
    return j_,(out_ if out_!=k_ else None)
# 이름의 ヶ·ケ를 が로 읽으면 が로 친 꼴도, が로 적은 이름은 ヶ로 친 꼴도 넣는다(市ヶ谷 ↔ 市が谷, 霞が関 ↔ 霞ヶ関)
def _ga_forms(ja_,kana_):
    out_=[]
    if re.search(r'(?<=[一-鿿々])[ヶケ](?=[一-鿿])',ja_):
        # 한자 자리는 아무 글자, ヶ 자리는 が로 두고 읽기와 맞는지 본다(三ヶ所 みかしょ는 넣지 않는다)
        p_=re.sub(r'[一-鿿々]+','.+',_enr.kata2hira(re.sub(r'(?<=[一-鿿々])[ヶケ](?=[一-鿿])','が',_enr.plainja(ja_))))
        if re.fullmatch(p_,_enr.plainkana(kana_)):out_.append(re.sub(r'(?<=[一-鿿々])[ヶケ](?=[一-鿿])','が',ja_))
    if re.search(r'(?<=[一-鿿々])が(?=[一-鿿])',ja_):out_.append(re.sub(r'(?<=[一-鿿々])が(?=[一-鿿])','ヶ',ja_))
    return out_
_period_key=lambda x:(x['entity_type'],x['id'],x.get('line'),x.get('valid_from'),x.get('valid_to'))
_ko_twin={_period_key(x):x['text'] for x in names if x['lang']=='ko'}
for x in names:
    if x['lang']!='ja' or x['entity_type'] not in('node','archive') or (x['entity_type']=='node' and x['id'] not in pub):continue
    j_,k_=_digit_forms(x['text'],_ko_twin.get(_period_key(x)))
    sadd(x['entity_type'],x['id'],j_);sadd(x['entity_type'],x['id'],k_)
    for v_ in _ga_forms(x['text'],x.get('kana') or ''):sadd(x['entity_type'],x['id'],v_)
# 공식 영어 이름이 진짜 이름이고, 우리 규칙 표기가 공식과 다르면 그 꼴로도 찾는다(사용자 결정 2026-11-25):
# 헵번식 ん→m(公式 Shimin-byōin-mae ↔ Shimimbyoimmae), 공식이 숫자·로마자를 쓴 이름의 읽기(Tezukayama-3chōme ↔ Tezukayamasanchome, JR-Goidō ↔ Jeiarugoido),
# 공식이 장음을 줄인 이름의 규칙 꼴(Anō ↔ Anoo). 장음 기호 뗀 꼴과 가나를 그대로 옮긴 꼴은 위에서 넣었다
_ja_now={x['id']:x['text'] for x in names if x['entity_type']=='node' and x['lang']=='ja' and not x.get('valid_from') and not x.get('valid_to') and not x.get('line')}
_en_off={x['id'] for x in names if x['entity_type']=='node' and x['lang']=='en' and x.get('source')=='official' and not x.get('valid_from') and not x.get('valid_to') and not x.get('line')}
for id_ in sorted(_en_off&pub):
    k_=_kana_now.get(id_);j_=_ja_now.get(id_)
    if not k_ or not j_:continue
    hk_=_enr.plainkana(k_);pj_=_enr.plainja(j_)
    r_=_enr.station_reading(hk_,pj_);r_=_enr.fix_station(pj_,hk_,r_,{}) or r_
    sadd('node',id_,r_)
# ん을 b·p·m 앞에서 m으로 쓰느냐 n으로 쓰느냐는 출처마다 갈린다(공식 m 161 : n 25, Wikidata는 제각각). 어느 쪽으로 쳐도 찾게 바꾼 꼴을 넣는다 (사용자 결정 2026-11-25)
# 키보드로 ん은 n으로 친다. 옛 이름·노선 한정 이름·열람 전용 이름까지 모든 영어 이름에 건다
for x in names:
    if x['lang']=='en' and ((x['entity_type']=='node' and x['id'] in pub) or x['entity_type'] in ('archive','line','service','named_train')):
        t_=x['text']
        # 공식 번역형(Atomic Bomb Museum, St. Mary's Hospital)은 영어 낱말이라 ん 꼴을 바꾸지 않는다(Bonb·Tenple 같은 꼴이 생김, 5회차 2026-11-26)
        if x['entity_type']=='node' and _enr._translated_base(t_,_ja_now.get(x['id'],'')):continue
        for v_ in (re.sub(r'm(?=[bpm])','n',t_),re.sub(r'n(?=[bpm])','m',t_),re.sub(r'M(?=[bpm])','N',t_)):
            if v_!=t_:sadd(x['entity_type'],x['id'],v_)
# 줄여 쓴 공식 표기(Ehime Univ. Hospital, Pref. Sports Park, Mt.Fuji, Toyama Sta.)는 이름 그대로 두고 풀어 쓴 꼴로도 찾는다. 찾으면 화면에는 정식 이름이 뜬다 (사용자 결정 2026-11-26)
_ABBR=((r'\bUniv\.\s*','University '),(r'\bPref\.\s*','Prefectural '),(r'\bMt\.\s*','Mount '),(r'\bSta\.','Station'),(r'\bSt\.\s*','Saint '),(r'\s*/\s*',' / '))
for x in names:
    if x['lang']=='en' and x['entity_type']=='node' and x['id'] in pub:
        t_=x['text'];v_=t_
        for p_,r_ in _ABBR:v_=re.sub(p_,r_,v_)
        v_=re.sub(r'\s+',' ',v_).strip()
        if v_!=t_:sadd('node',x['id'],v_)
        if re.search(r'\bMt\.(?=\S)',t_):sadd('node',x['id'],re.sub(r'\bMt\.(?=\S)','Mt. ',t_))
# en_official.json aliases: 공식 이름 밖의 공식 표기(잘린 꼴 Hirao, 괄호로 번역을 덧붙인 꼴, 옛 공식 표기 Fukuoka-kuko)는 찾기 별칭이다. 공식 번역형은 이름이다(사용자 결정 2026-11-25)
_eo=os.path.join(ROOT,'data','overrides','en_official.json')
if ovr('en_official.json') is not None:   # 추적하는 보정 파일: 없으면 여기서 멈춘다 (9회차 B2-06)
    # 값은 별칭 하나 또는 여럿(공식 표기가 바뀐 역은 옛 공식 표기도 별칭, 5회차 r3)
    _eoj=json.load(open(_eo,encoding='utf-8'))
    for nd_,tx_ in _eoj.get('aliases',{}).items():
        if nd_ in pub:
            # 장음 기호를 뗀 꼴(Ōgo → Ogo, Zōsyuku → Zosyuku)은 fold가 만든다. 보정 파일에 손으로 겹쳐 적지 않는다 (11회차 묶음 2)
            for t_ in ([tx_] if isinstance(tx_,str) else tx_):sadd('node',nd_,t_)
    # 공식 표기가 여럿인 행(forms)은 이름으로 고르지 않은 꼴도 모두 별칭이다 (tools/en_rules.py pick_official, 사용자 결정 2026-11-28)
    for nd_,v_ in _eoj['rows'].items():
        if nd_ in pub:
            for t_ in v_.get("forms") or ():sadd("node",nd_,_enr.norm_official(t_))
# 노면전차 계통은 회사 이름을 뺀 도시 이름+번호로도 찾는다(長崎電気軌道1号系統 → 長崎1号系統)
def _city(t_):
    v_=re.sub(r'^(\w{2,3}?)(?:市電|電鉄|電気軌道|市内電車|市内線)(?=[^線]*(?:系統|号線)(?:（.）)?$)',r'\1',t_)
    return v_ if v_!=t_ else None
for x in names:
    if x['entity_type']=='service' and x['lang']=='ja':sadd('service',x['id'],_city(x['text']))
# 운행 계통 별칭 (data/overrides/service_aliases.json). 공식 노선 하나 전체의 애칭은 그 노선으로, 운행 계통의 애칭은 그 계통으로 찾는다.
# 노선의 한 구간에 붙은 애칭(sections)은 계통이 아니라 구간 찾는 말이다: 법적 노선을 찾아 주고 그 구간을 부제로 보인다
# 대상은 노선 ja 이름이나 ID다. 못 찾거나 여럿이면 오류다
_sa=os.path.join(ROOT,'data','overrides','service_aliases.json')
if ovr('service_aliases.json') is not None:   # 추적하는 보정 파일: 없으면 여기서 멈춘다 (9회차 B2-06)
    _lja=collections.defaultdict(set);_lja_now=collections.defaultdict(set)
    for x in names:
        if x['entity_type']=='line' and x['lang']=='ja':
            _lja[x['text']].add(x['id'])
            if not x.get('valid_to') or x.get('valid_to')=='ongoing':_lja_now[x['text']].add(x['id'])
    _sja={x['text']:x['id'] for x in names if x['entity_type']=='service' and x['lang']=='ja'}
    _sid={s['id'] for s in services}
    _saj=json.load(open(_sa,encoding='utf-8'))
    for text_,v_ in _saj.items():
        # alias_of는 같은 대상을 가리키는 다른 표기다(옛 한국어 표기 등). 글은 이 행의 것, 대상은 그 행의 것이다. 한 번만 따라간다
        tg_=v_
        if v_.get('alias_of'):
            tg_=_saj.get(v_['alias_of'])
            if tg_ is None or tg_.get('alias_of'):err('service_alias_target',(text_,'alias_of',v_['alias_of']));continue
        # 구간 찾는 말: 대상 노선과 구간은 master의 alias_section(c5)이고, 글은 찾기 색인과 별칭 표에만 넣는다. 화면에 보이는 이름이 아니다
        if tg_.get('sections'):
            for t_,g_ in ((text_,None),(v_.get('ko'),'ko'),(v_.get('en'),'en')):
                if not t_:continue
                sadd('alias_section',tg_['id'],t_);_nick('alias_section',tg_['id'],t_,g_)
                # 영어 표기의 ん(n·m) 꼴은 이름과 같은 규칙으로 넣는다
                for s_ in ((re.sub(r'm(?=[bpm])','n',t_),re.sub(r'n(?=[bpm])','m',t_)) if g_=='en' else ()):
                    if s_!=t_:sadd('alias_section',tg_['id'],s_)
            sadd('alias_section',tg_['id'],v_.get('kana'));sadd('alias_section',tg_['id'],_city(text_))
            continue
        v_=dict(tg_,**{k_:v_[k_] for k_ in ('kana','ko','en') if k_ in v_}) if tg_ is not v_ else v_
        # 가리키는 키는 line_ids(노선 여럿을 함께 부르는 말: 嵐電, 有馬・三田線), service, route(그 계통의 노선으로 감), line_id, line(이름이나 ID) 순으로 본다
        many_=1
        if v_.get('line_ids'):
            kind_='line';c_={l_ for l_ in v_['line_ids'] if l_ in lines};many_=max(2,len(v_['line_ids']))
        elif v_.get('service'):
            kind_='service';c_={v_['service']} if v_['service'] in _sid else ({_sja[v_['service']]} if v_['service'] in _sja else set())
        elif v_.get('route'):
            kind_='line';c_={routes[v_['route']]['line']} if v_['route'] in routes else set()
        elif v_.get('line_id'):
            kind_='line';c_={v_['line_id']} if v_['line_id'] in lines else set()
        else:
            kind_='line';c_={v_.get('line')} if v_.get('line') in lines else (_lja_now.get(v_.get('line')) or _lja.get(v_.get('line'),set()))
        if len(c_)!=many_:err('service_alias_target',(text_,v_.get('line_ids') or v_.get('service') or v_.get('route') or v_.get('line_id') or v_.get('line'),sorted(c_)));continue
        for x_ in sorted(c_):
            for t_ in (text_,v_.get('kana'),v_.get('ko'),v_.get('en')):sadd(kind_,x_,t_)
            for t_,g_ in ((text_,'ko' if re.search(r'[가-힣]',text_) else 'ja'),(v_.get('ko'),'ko'),(v_.get('en'),'en')):_nick(kind_,x_,t_,g_)
# 회사와 승객이 줄여 쓰는 노선 이름으로도 찾는다. 노선과 운행 계통의 이름 모두에 거는 규칙이고 화면에는 원래 이름이 뜬다
# - 本線 → 線(函館本線 → 函館線, 山陰本線（益田–下関） → 山陰線（益田–下関）). 읽기가 ほんせん인 것만이다: 石山坂本線·田原本線·千本線은 本線이 아니다
# - 「…営地下鉄」의 地下鉄을 뺀 꼴(都営地下鉄浅草線 → 都営浅草線)
_hons={(x['entity_type'],x['id']) for x in names if x['entity_type'] in('line','service') and x['lang']=='ja' and re.search(r'本線(?=$|（)',x['text']) and (x.get('kana') or '').endswith('ほんせん')}
_SHORT={'ja':((r'(?<=.)(?<!線)本線(?=$|（)','線'),),'ko':((r'(?<=\S)\s?본선(?=$| \()','선'),),'en':((r' Main Line\b',' Line'),)}
_SUB={'ja':((r'営地下鉄','営'),),'ko':((r'(영|도에이) 지하철',r'\1'),),'en':((r'\bSubway ',''),)}
_toei={(x['entity_type'],x['id']) for x in names if x['entity_type'] in('line','service') and x['lang']=='ja' and '営地下鉄' in x['text']}
for x in names:
    if x['entity_type'] not in('line','service'):continue
    k_=(x['entity_type'],x['id']);l_=x['lang']
    for ok_,rs_ in((k_ in _hons,_SHORT),(k_ in _toei,_SUB)):
        for p_,r_ in(rs_.get(l_,()) if ok_ else ()):
            v_=re.sub(p_,r_,x['text'])
            if v_!=x['text']:sadd(*k_,v_)
            if l_=='ja' and rs_ is _SHORT and (x.get('kana') or '').endswith('ほんせん'):sadd(*k_,x['kana'][:-4]+'せん')
# 운행 계통의 한국어 이름 「…시영 전차」는 줄여 부르는 「…시전」으로도 찾는다
for x in names:
    if x['entity_type']=='service' and x['lang']=='ko' and '시영 전차' in x['text']:sadd('service',x['id'],x['text'].replace('시영 전차','시전'))
# 줄여 부르는 회사 이름(広島電鉄 → 広電)으로도 찾는다. 이름이 그 회사 이름으로 시작하는 노선과 운행 계통 모두에 거는 규칙이다 (data/overrides/company_short_names.json)
for r_ in ovr('company_short_names.json')['rows']:
    hit_=False
    for x in names:
        if x['entity_type'] not in('line','service') or x['lang']!='ja' or not x['text'].startswith(r_['name']):continue
        hit_=True
        for t_,k_,*o_ in r_['short']:
            if o_ and x['entity_type'] not in o_:continue   # 노면전차만 부르는 이름(松山市内線)은 그 회사의 다른 철도 노선에 걸지 않는다
            sadd(x['entity_type'],x['id'],t_+x['text'][len(r_['name']):])
            if (x.get('kana') or '').startswith(r_['kana']):sadd(x['entity_type'],x['id'],k_+x['kana'][len(r_['kana']):])
    if not hit_:err('company_short_name',(r_['name'],'그 이름으로 시작하는 노선·계통이 없음'))
# 노선 기호의 글자(JK)로도 찾는다. 1글자는 너무 흔해 넣지 않는다
for f_,k_,et_ in(('services.json','id','service'),('line_mark.json','line','line')):
    v_=ovr(f_)
    for x in v_['rows'] if isinstance(v_,dict) else v_:
        for c_ in [x]+list(x.get('marks') or []):
            if len(str(c_.get('code') or ''))>1:sadd(et_,x[k_],c_['code'])
# 버스 구간의 통칭(ゆとりーとライン)으로 찾으면 그 버스가 이어지는 기록 노선이 나온다
for b_ in BUS:
    for t_ in b_.get('search',[]):sadd('line',routes[b_['route']]['line'],t_);_nick('line',routes[b_['route']]['line'],t_)
# 같은 별칭 행(대상·언어·글·종류가 모두 같음)은 하나만 둔다. 출처 둘이 같은 옛 이름을 내면 같은 행이 둘이 됐다 (9회차 DB-17)
_alrows=list(dict.fromkeys((x['entity_type'],x['id'],x.get('lang'),x['text'],x.get('kind')) for x in aliases))
t('alias',['entity_type','entity_id','lang','text','kind'],_alrows)
db.executemany('insert into search values (?,?,?)',rows)
db.execute("insert into search(search) values('optimize')")
_finish_db()
db.commit();db.close()
