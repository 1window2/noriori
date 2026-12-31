# -*- coding: utf-8 -*-
# compile 구획 4: 검사, master.sqlite에 표 쓰기(t·check_dates·_finish_db), 배치·정차·연결·병주·열람 전용·분모 표
import os,json,sqlite3,collections,heapq,itertools,re,math
from lib import *
from rules import FLOOR,ovr
from map_points import nearest
from line_audit import end_turn,DOT_GROUP,DOT_OFF_SHARED
import schema
# 구획 1(c1_overrides)에서 받는 이름
from compile.c1_overrides import (
    EI_EST,_EI_GEO,ERA,NOOP,SPLIT,SPLITP_EDGE,TODAY,WARN,_IDENT,_SPLITP,_SPLITP_GEO,_edge,_eln,_lo,_n,_nopatch,_rows_plat,_sign_days,_sp_hi,_svc_split_extra,
    _temp_windows,adj,aliases,archive,attr,denom,dround,edges,err,groups,is_jr,kms,life,lines,load_geo,names,nodes,ops,other,positions,route_edges,
    route_rank,routes,services,stop_gaps,stops,unit_rows,
)
# 구획 2(c2_hubs)에서 받는 이름
from compile.c2_hubs import (
    HTAB,HUBLIM,HUBNOT,HUBPAIR,MOVEDPAIR,_HID_R,_HN,_hn_used,_together,hub_not_hit,hubs,node_stops,ppos,
)
# 구획 3(c3_links)에서 받는 이름
from compile.c3_links import (
    _END,_ENDIV,_attach_end,_ENDROW,_RBL,_SIDX,_THR,_clip_iv,_dtm,_edge_iv,_hull,_iv_sub,_ivu,_ivx,_maybe_period,_minus,_nat,_rep_day,_rev_ang,_rspan,junctions,
    links,neighbors,rdir,sharp_c,track_ok,ucos,
)
import compile.c1_overrides as _wt_c1_overrides
import compile.c3_links as _wt_c3_links

# 검사
_haveattr={a['edge_id'] for a in attr}
for x,e in edges.items():
    if x not in _haveattr:err('edge_no_attr',x)
sim=collections.defaultdict(list)
for a in attr:sim[(a['line_id'],a['edge_id'])].append(a)
for k,v in sim.items():
    v=sorted(v,key=lambda a:lohi(a['valid_from'])[0] or '0000')
    for p,q in zip(v,v[1:]):
        if (lohi(p['valid_to'])[0] or '9999')>(lohi(q['valid_from'])[0] or '0000'):err('overlap_attr',k)
for n in nodes:
    if not adj[n]:err('node_unused',n)
pub=set()
for s in stops:
    if s['is_stop']:pub.add(s['node_id'])
sname={x['id'] for x in names if x['entity_type']=='node' and x['lang']=='ko' and not x.get('line')}
# 읽기 근거가 끝내 없는 역은 뒤에서 일본어 표기를 그대로 한국어·영어로 쓴다 (사용자 결정 2026-11-08, docs/research/decisions/names-readings.md 「확정 기준」). 일본어 이름도 없을 때만 오류다
jname={x['id'] for x in names if x['entity_type']=='node' and x['lang']=='ja' and not x.get('line') and not x.get('valid_from') and not x.get('valid_to')}
for n in pub:
    if n not in sname and n not in jname:err('node_no_ko',n)
lname={x['id'] for x in names if x['entity_type']=='line' and x['lang']=='ko'}
# 숨은 화물 노선(「모선 ID_freight」, 이름 「모선 이름（貨物）」, tools/dev/freight_hidden.py)의 한국어·영어는 모선의 지금 이름에 (화물)·(Freight)를 붙인다.
# 전에는 일본어 표기 그대로(ja_as_is)였다 (10회차 조사 4차, 사용자 지시 2026-12-07: 한국어·영어 칸에 일본어를 두지 않음)
_FRT={'ko':' (화물)','en':' (Freight)'}
for l in lines:
    if l in lname or not l.endswith('_freight') or l[:-len('_freight')] not in lines:continue
    ja_=next((x for x in names if x['entity_type']=='line' and x['id']==l and x['lang']=='ja' and not x.get('valid_from') and not x.get('valid_to')),None)
    pj_=next((x for x in names if x['entity_type']=='line' and x['id']==l[:-len('_freight')] and x['lang']=='ja' and not x.get('valid_from') and not x.get('valid_to')),None)
    # 숨은 노선 이름은 모선 이름(사업자 머리 없는 꼴일 수 있음: 志摩線（貨物） ↔ 近鉄志摩線)+（貨物）
    if not ja_ or not pj_ or not ja_['text'].endswith('（貨物）') or not pj_['text'].endswith(ja_['text'][:-len('（貨物）')]):continue
    for lang_ in ('ko','en'):
        p_=next((x for x in names if x['entity_type']=='line' and x['id']==l[:-len('_freight')] and x['lang']==lang_ and not x.get('valid_from') and not x.get('valid_to') and x.get('source')!='ja_as_is'),None)
        if p_ and not any(x['entity_type']=='line' and x['id']==l and x['lang']==lang_ for x in names):names.append(dict(entity_type='line',id=l,lang=lang_,text=p_['text']+_FRT[lang_],source='rule'))
lname={x['id'] for x in names if x['entity_type']=='line' and x['lang']=='ko'}
# 노선도 읽기 근거가 없으면 일본어 표기를 그대로 한국어·영어로 쓴다 (같은 규칙, 琴参 琴平線 등)
for l in lines:
    if l in lname:continue
    ja_=next((x for x in names if x['entity_type']=='line' and x['id']==l and x['lang']=='ja' and not x.get('valid_from') and not x.get('valid_to')),None)
    if not ja_:err('line_no_ko',l);continue
    have_en=any(x['entity_type']=='line' and x['id']==l and x['lang']=='en' for x in names)
    for lang_ in ('ko',)+(() if have_en else ('en',)):names.append(dict(entity_type='line',id=l,lang=lang_,text=ja_['text'],source='ja_as_is'))
kana=re.compile('[぀-ヿ一-鿿]')
# 읽기 근거가 없는 분기점 이름은 고유한 부분만 한자 그대로 두고 종류만 옮긴다(宮古 분기점, 사용자 결정 2026-11-19). 사람이 정한 노드 한국어 이름(hand)의
# 한자 토막과, 그 이름으로 만든 계통 이름의 같은 토막은 예외다
# 계통 이름은 끝 역 이름에서 나온다. 끝 역 한국어·영어가 일본어 표기 그대로(ja_as_is)면 그 이름으로 만든 계통 이름도 같은 출처다.
# 출처를 물려받지 않으면 한국어·영어 검사(여기와 감사 audit_db)가 따로따로 예외를 둬야 한다 (王子軽便鉄道 「分岐点~湖畔」, 5회차 2026-11-24)
_asis_n={(x['id'],x['lang']) for x in names if x['entity_type']=='node' and x['lang'] in ('ko','en') and x.get('source')=='ja_as_is' and not x.get('line') and not x.get('valid_from') and not x.get('valid_to')}
for x in names:
    if x['entity_type']=='route' and x['lang'] in ('ko','en') and x.get('source')=='rule' and x['id'] in routes:
        r_=routes[x['id']]
        if (r_.get('from'),x['lang']) in _asis_n or (r_.get('to'),x['lang']) in _asis_n:x['source']='ja_as_is'
_KANJI_OK={t_ for x in names if x['entity_type']=='node' and x['lang']=='ko' and x.get('source')=='hand' for t_ in re.findall('[一-鿿]+',x['text'])}
for x in names:
    # 일본어 표기 그대로(ja_as_is)는 읽기 근거가 없는 마지막 수단이라 예외다 (명세 결정 6)
    if x['lang']=='ko' and x.get('source')!='ja_as_is' and kana.search(x['text']) and not (not re.search('[぀-ヿ]',x['text']) and set(re.findall('[一-鿿]+',x['text']))<=_KANJI_OK):err('ko_has_japanese',x['text'])

# 쓰기
os.makedirs(BUILD,exist_ok=True)
# 노드가 정차역이 되기 전에 끝난 옛 이름은 동명 역 문서에서 온 것이다. 화면에 나올 날도 없다
first_stop={}
for s in stops:
    if s['is_stop']:
        lo=lohi(s['valid_from'])[0] or '0000-00-00'
        first_stop[s['node_id']]=min(first_stop.get(s['node_id'],lo),lo)
# 계통 끝 노드는 정차역이 되기 전에도 승하차 불가 끝 노드로 보이므로 그때 이름이 필요하다 (北鹿島 ~1994 → 鹿島サッカースタジアム, 佃信号場 1929–1950, 5번 결정)
# 다만 그 옛 이름 기간에 계통 끝으로 지나가던 때(그 계통 끝 행이 있던 때)가 있어야 한다. 아니면 동명 역 문서에서 온 이름이다(多摩湖 「狭山公園前」)
_endfrom={}
for s in stops:
    r_=routes.get(s['route_id'])
    if r_ and id(s) in _ENDROW:
        # 끝 노드로 고를 수 있는 기간의 시작(정차 전 늘린 기간 포함)
        lo=lohi(_hull(s)[0])[0] or '0000-00-00'
        _endfrom[s['node_id']]=min(_endfrom.get(s['node_id'],lo),lo)
# 정차역이 되기 전의 신호장·신호소·분기점 이름(일본어가 信号場 등으로 끝남, 세 언어 같은 기간)은 동명 역 문서에서 온 이름이 아니라 그 노드의 그때 정체다.
# 신호장 기간에 고를 수 있는 노드(初野 1968–2004, 高屋 1920–1952)가 지금 역 이름으로 보이지 않게 남긴다 (10회차 K229: 보정 행 27이 여기서 빠졌다)
_signame={(x['id'],x.get('valid_from'),x['valid_to']) for x in names if x['entity_type']=='node' and x['lang']=='ja' and x.get('valid_to') and re.search(r'(信号場|信号所|分岐点)$',x['text'])}
names=[x for x in names if not(x['entity_type']=='node' and x.get('valid_to') and x['id'] in first_stop and (lohi(x['valid_to'])[1] or '9999')<=first_stop[x['id']] and not (x['id'] in _endfrom and _endfrom[x['id']]<(lohi(x['valid_to'])[0] or '0000')) and (x['id'],x.get('valid_from'),x['valid_to']) not in _signame)]
_wt_c1_overrides.names=names  # 구획 1(c1_overrides)의 함수가 이 이름을 나중에 읽는다
# 결과 DB는 임시 파일에 쓰고 검사 오류가 없을 때만 제 이름으로 바꾼다. 오류로 멈추면 앞 빌드의 DB가 그대로 남고 실패한 판은 *.tmp로 남는다 (9회차 B2-05)
_mp_final=os.path.join(BUILD,'master.sqlite');_np_final=os.path.join(BUILD,'names.sqlite')
mp=_mp_final+'.tmp';np_=_np_final+'.tmp'
for p in (mp,np_):
    if os.path.exists(p):os.remove(p)
db=sqlite3.connect(mp)
# 표는 모두 스키마 선언(tools/schema.py)대로 만든다 (10회차 A05·A06·DB-20, DESIGN §14).
# t(표, 열, 행)의 열은 선언의 원문 열과 차례까지 같아야 하고, 선언에 없는 표·열을 쓰면 멈춘다. 타입·NOT NULL·기본 키는 선언에서 온다.
# 기간 표의 4열(valid_from_lo·_hi, valid_to_lo·_hi)과 하루짜리 날짜 열의 _lo·_hi는 여기서만 만든다(lib.per4·lohi). 쓰는 쪽은 원문만 넘긴다.
# 날짜 원칙 (DESIGN §14): 있었던 기간을 뜻하는 칸은 NULL이 아니고, 모르면 근거 범위 [A..B]로 쓴다. NULL이 뜻을 갖는 칸(마지막 운행일·법적 폐지일 없음,
# 날짜 없는 기본 이름, 열람 전용 개업일, 운행 계통 시작)은 선언에서 NOT NULL을 뺀 칸이다
_DB='master';_WROTE=set()
_PYT={'TEXT':(str,),'INTEGER':(int,),'REAL':(int,float)}
def _date_ok(name,c_,v_):
    """날짜 원문을 읽을 수 있는가. 해 모름(XXXX)·빈 범위는 출력에 두지 않는다"""
    if str(v_).startswith('XXXX') or v_=='[..]':err('date_bad',(name,c_,v_,'해 모름은 근거 범위로 쓴다'));return False
    try:lohi(v_)
    except ValueError as e_:err('date_bad',(name,c_,v_,str(e_)));return False
    return True
def check_dates(name,cols,rows):
    """기간 원문과 하루짜리 날짜 열의 꼴만 본다(표에 넣지 않는 행까지 볼 때)"""
    tb_=schema.table(_DB,name)
    for i_,c_ in enumerate(cols):
        if not ((tb_.period and c_ in ('valid_from','valid_to')) or c_ in tb_.dates):continue
        for r_ in rows:
            if r_[i_] is not None:_date_ok(name,c_,r_[i_])
def t(name,cols,rows):
    tb_=schema.table(_DB,name);rows=[tuple(r_) for r_ in rows]
    if list(cols)!=tb_.given:raise SystemExit(f'{name}: 쓰는 열이 선언(tools/schema.py)과 다릅니다. 쓴 열 {list(cols)}, 선언 {tb_.given}')
    if name in _WROTE:raise SystemExit(f'{name}: 표를 두 번 씁니다')
    _WROTE.add(name);ix_={c_:i_ for i_,c_ in enumerate(cols)};bad_=False
    memo_={}
    def _ok(c_,v_):
        if v_ is None:return True
        if (c_,v_) not in memo_:memo_[(c_,v_)]=_date_ok(name,c_,v_)
        return memo_[(c_,v_)]
    # 기간 없는 기본 이름 행(원문 둘 다 NULL)의 4열은 같은 대상(base 열이 같은 행들)의 기간 행에서 정한다 (lib.base4)
    base_=collections.defaultdict(list)
    if tb_.base:
        for r_ in rows:
            f_,u_=r_[ix_['valid_from']],r_[ix_['valid_to']]
            if (f_ is None and u_ is None) or not (_ok('valid_from',f_)&_ok('valid_to',u_)):continue
            base_[tuple(r_[ix_[x_]] for x_ in tb_.base)].append(per4(f_,u_))
    out_=[]
    for r_ in rows:
        o_=[];p_=None
        if tb_.period:
            f_,u_=r_[ix_['valid_from']],r_[ix_['valid_to']]
            if not (_ok('valid_from',f_)&_ok('valid_to',u_)):p_=(None,)*4
            elif tb_.base and f_ is None and u_ is None:
                p_=base4(base_.get(tuple(r_[ix_[x_]] for x_ in tb_.base),()))
                if p_ is None:err('base_period_empty',(name,)+r_[:4]);bad_=True;p_=(None,)*4
            else:p_=per4(f_,u_)
            # 길이 0이거나 거꾸로인 기간은 어느 날에도 맞지 않는 행이다
            if p_[0] is not None and p_[0]>=p_[3]:err('period_empty',(name,f_,u_)+r_[:4]);bad_=True
        for c_ in tb_.cols:
            if c_.derived is None:o_.append(r_[ix_[c_.name]])
            elif p_ is not None and c_.derived in ('valid_from','valid_to'):o_.append(p_[('valid_from_lo','valid_from_hi','valid_to_lo','valid_to_hi').index(c_.name)])
            else:
                v_=r_[ix_[c_.derived]]
                o_.append(lohi(v_)[c_.name.endswith('_hi')] if v_ is not None and _ok(c_.derived,v_) else None)
        for c_,v_ in zip(tb_.cols,o_):
            if v_ is None:
                if c_.notnull:err('schema_null',(name,c_.name,r_[:3]));bad_=True
            elif not isinstance(v_,_PYT[c_.type]) or isinstance(v_,bool) and c_.type!='INTEGER':err('schema_type',(name,c_.name,v_,r_[:3]));bad_=True
        out_.append(tuple(o_))
    if tb_.pk:
        k_=[tb_.names.index(x_) for x_ in tb_.pk];seen_=set()
        for o_ in out_:
            v_=tuple(o_[i_] for i_ in k_)
            if v_ in seen_:err('schema_key',(name,v_));bad_=True
            seen_.add(v_)
    # 선언을 어긴 행이 있으면(오류로 적힘) 제약 없이 만들어 끝까지 가서 오류를 한 번에 모은다. 생성 도중의 컴파일은 보정 행을 얹기 전이라 제약을 걸지 않는다
    db.execute(tb_.ddl(strict=not bad_ and not _nopatch))
    db.executemany(f'insert into {name} values ({",".join("?"*len(tb_.cols))})',out_)
def _finish_db():
    """팩 계약 표를 쓰고 색인·뷰를 만든 뒤, 선언한 표를 모두 썼는지와 파일의 표·열이 선언과 같은지 본다"""
    t('pack_contract',['table_name','column_name','type','required'],schema.contract_rows(_DB))
    for tb_ in schema.tables(_DB):
        if tb_.name not in _WROTE:raise SystemExit(f'{tb_.name}: 선언한 표를 쓰지 않았습니다 (tools/schema.py)')
        for d_ in tb_.index_ddl():db.execute(d_)
    for v_,(_,q_) in schema.VIEWS.get(_DB,{}).items():db.execute(f'create view {v_} as {q_}')
    for b_ in schema.check_db(db,_DB):err('schema_db',(_DB,)+tuple(b_))
t('operator',['id','category'],[(o['id'],o.get('category')) for o in ops.values()])
t('line',['id','type','rule_class'],[(l['id'],l.get('type'),l.get('rule_class')) for l in lines.values()])
# 숨은 화물선에만 닿는 노드의 묶음은 번호를 맨 뒤에 둔다. 묶음 번호(n)는 앱이 정수 열쇠로 쓰므로 화물역을 더해도 다른 묶음 번호가 밀리지 않게 한다 (9회차 F)
_ecls=collections.defaultdict(set)
for a_ in attr:_ecls[a_['edge_id']].add(a_['denominator_class'])
_hidg={n_.get('group') for k_,n_ in nodes.items() if adj.get(k_) and all(_ecls.get(e_['id'])=={'hidden'} for e_ in adj[k_])}
_hidg-={n_.get('group') for k_,n_ in nodes.items() if not (adj.get(k_) and all(_ecls.get(e_['id'])=={'hidden'} for e_ in adj[k_]))}
_usedg={n['group'] for n in nodes.values() if n.get('group')}
_gl=[x for x in groups if x['id'] in _usedg]
t('station_group',['id','n'],[(g['id'],i+1) for i,g in enumerate([x for x in _gl if x['id'] not in _hidg]+[x for x in _gl if x['id'] in _hidg])])
# 지도 자리(site)는 배치와 선형을 다 쓴 뒤 compile/c5_site.py가 채운다
t('node',['id','kind','group_id','pref','export_name','site'],[(n['id'],n['kind'],n.get('group'),n.get('pref'),n.get('export_name'),None) for n in nodes.values()])
t('hub',['id','source','verified'],[(h['id'],json.dumps(h.get('source'),ensure_ascii=False),int(bool(h.get('verified')))) for h in hubs])
t('hub_member',['hub_id','node_id'],[(h['id'],n) for h in hubs for n in h['nodes']])
_ATTR_OF=collections.defaultdict(list)
for a in attr:_ATTR_OF[a['edge_id']].append(a)
def _jvalid(j):
    """분기·이어짐 기간. 적힌 값이 없으면 두 노선이 그 역에 함께 있던 기간(늦은 시작 ~ 이른 끝)이다 (날짜 원칙).
    끝도 두 노선 칸 수명의 교집합이다: 한쪽 노선의 그 역 칸이 모두 끝났으면 그날이 끝이다(폐지 노선에 ongoing으로 남던 꼴, 9회차 DB-11).
    그 역(없으면 같은 역 묶음)에서 한 노선의 칸만 찾으면 그 노선 칸의 수명이고, 둘 다 못 찾을 때만 시작 모름([..기준일])이다"""
    f_,u_=(j.get('valid') or [None,'ongoing'])[:2]
    def _at(ns_):
        ab_=collections.defaultdict(list)
        for n_ in ns_:
            for e in adj.get(n_,[]):
                for a in _ATTR_OF[e['id']]:
                    if a['line_id'] in (j['line'],j['other']):ab_[a['line_id']].append(a)
        return ab_
    ab_=_at([j.get('at')])
    g_=nodes.get(j.get('at'),{}).get('group')
    # 같은 노선의 두 계통 사이 행(line == other)은 찾을 노선이 하나다. 그 역에서 찾았으면 묶음으로 넓히지 않는다(옮긴 역의 옛 자리 御代志: 옛 자리 칸이 끝난 날이 끝)
    if len(ab_)<len({j['line'],j['other']}) and g_:ab_=_at(sorted(m for m,x in nodes.items() if x.get('group')==g_))
    unk_=f"[..{AS_OF if u_ in (None,'ongoing') else _edge(u_,1)}]"
    if not ab_:return (unk_ if f_ is None else f_,u_)
    lo_=lambda a:lohi(a['valid_from'])[0] or '0000-01-01'
    hi_=lambda a:_sp_hi(a['valid_to'])
    # 끝을 적지 않은 행은 시작을 적었어도 칸 수명에서 끝난다. 적은 끝이 칸 수명보다 늦어도(법적 폐지일로 적은 행: 起線 一宮 1953-06-01, 칸은 결과 기준으로 1952-12-24에 끝남) 칸 수명이 끝이다
    en_=min((hi_(max(v,key=hi_)),max(v,key=hi_)['valid_to']) for v in ab_.values())
    if en_[0]!='9999-12-31' and en_[0]<_sp_hi(u_):u_=en_[1]
    if f_ is not None:return f_,u_
    st_=max((lo_(min(v,key=lo_)),min(v,key=lo_)['valid_from']) for v in ab_.values())[1]
    return (st_ if st_ is not None else unk_),u_
# 연결 표(junction)는 계통 이음(route_link)을 만든 판정대로 낸다 (2회차 종합 K01).
# ① 끝 역이 아닌 역에서 분기로만 쓴 이어짐 행은 분기 행이다(DESIGN §2.9 표시 결정표, 綾瀬·中目黒). 시기별 끝 역(era)으로 쓴 행은 이어짐 그대로다
# ② 두 노선이 그 역(같은 묶음)에 함께 선 날이 행 기간 안에 하루도 없으면(이관 앞뒤의 다른 시기 노선, 이름이 같은 다른 노선) 낼 연결이 없어 뺀다
# ③ 두 노선이 같은 칸으로 같은 끝 역에 들어와 환승으로 그린 행(高松（旧）)은 선로 연결이 아니라 뺀다. 뺀 행은 build/report.json warnings에 남긴다
def _jrows():
    out=[]
    for j in junctions:
        # 숨은 분기점·신호장의 행은 계통 이음 없이도 선로 연결 사실이라 그대로 둔다
        if j.get('at') and not j.get('_kinds') and nodes.get(j['at'],{}).get('kind')=='station':
            if j.get('_same_end'):WARN['junction_same_end'].append((j['line'],j['other'],j['at']));continue
            f_,u_=_jvalid(j)
            gs_={j['at']}|{m for m,x in nodes.items() if nodes[j['at']].get('group') and x.get('group')==nodes[j['at']].get('group')}
            A_=[s for m in gs_ for s in node_stops.get(m,()) if routes[s['route_id']]['line']==j['line']]
            B_=[s for m in gs_ for s in node_stops.get(m,()) if routes[s['route_id']]['line']==j['other'] and (not j.get('other_route') or s['route_id']==j['other_route'])]
            # 함께 섰을 수 있는 날(시작·끝이 범위라 겹침이 확실하지 않은 날 포함)이 있으면 근거 행을 남긴다. 계통 이음은 끝 이어짐이 그 창을 잇는다 (秋田市電 表鉄砲町, 5회차 2026-11-25)
            if not any(pd and _lo(pd[0])<_lo(u_,True) and _lo(f_)<_lo(pd[1],True) for a in A_ for b in B_ if a is not b for pd in [_maybe_period(a,b)]):
                WARN['junction_never_together'].append((j['line'],j['other'],j.get('other_route'),j['at']));continue
        # 그날 궤간이 맞지 않아 계통 이음을 하나도 내지 않은 행(3회차 W1a: 大曲 田沢湖線 1997~)은 선로 연결로 내지 않는다
        if j.get('_sharp') and not j.get('_kinds'):WARN['junction_sharp'].append((j['line'],j['other'],j.get('at')));continue
        cont=bool(j.get('continue')) and ('continue' in (j.get('_kinds') or j.get('_tried') or {'continue'}))
        # 계통 이음을 하나도 내지 못한 행(지나가는 노선의 정차하지 않는 분기 노드: 布引線 三宮分岐点)은 그 노선 선로가 그 노드에 둘 이상 닿으면
        # 지나가는 노선이라 끝 이어짐이 아니라 분기다 (감사 K01, 5회차 옛 평면 교차 2차 2026-11-25)
        if cont and not j.get('_kinds') and not j.get('_tried') and j.get('at') and sum(1 for e in adj.get(j['at'],()) if j['line'] in (_eln[e['id']] or {e.get('seed_line')}))>=2:cont=False
        v_=_jvalid(j)
        # 두 노선이 함께 있던 날이 없는 행(八木 연락선 1967-12-20 바뀜: 앞 노선 끝날이 뒤 노선 시작날)은 낼 기간이 없다 (K18)
        if v_[1] not in (None,'ongoing') and not str(v_[0]).startswith('[') and _lo(v_[0])>=_lo(v_[1],True):WARN['junction_empty'].append((j['line'],j['other'],j.get('at'),v_));continue
        # 선로 연결은 그날 두 노선 궤간·방식이 맞는 토막만이다(西鉄 千鳥橋 循環線↔貝塚線: 1954-03-05 貝塚線 1067 改軌 뒤로는 없음). 계통 이음과 같은 track_ok
        ps_=track_ok(j['line'],j['other'],j['at'],v_) if j.get('at') and j['line'] in lines and j['other'] in lines else [v_]
        if not ps_:WARN['junction_gauge'].append((j['line'],j['other'],j.get('at'),v_));continue
        for p_ in ps_:
            out.append((j['line'],j['other'],j.get('other_route'),j.get('at'),j.get('edge'),j.get('side'),int(cont))+tuple(p_)+(j.get('source'),int(bool(j.get('verified')))))
    print('연결 표에서 뺀 행(같은 칸 끝, 함께 서지 않음)',len(WARN['junction_same_end']),len(WARN['junction_never_together']))
    # 원본 행 둘이 같은 연결을 적어 모든 값이 같은 행은 하나만 둔다 (9회차 DB-17)
    return list(dict.fromkeys(out))
t('junction',['line_id','other_line_id','other_route_id','node_id','edge_id','side','is_continue','valid_from','valid_to','source','verified'],_jrows())
t('node_position',['node_id','lat','lon','quality','checked','source'],[(p['node'],p.get('lat'),p.get('lon'),p.get('quality'),p.get('checked'),p.get('source')) for p in positions])
# 환승역의 노선별 승강장과 통합 노드 (DESIGN §7.5). 시각 표시일 뿐 기록·km·분모와 무관하다
PLAT={x['node']:x for x in _rows_plat() if x['node'] in nodes and (x.get('source')!='n05' or source_on('n05'))}
# 옮긴 역의 새 노드와 옛 노드가 같은 N05 점을 승강장으로 갖는데 두 노드 자리가 30 m 넘게 떨어져 있으면 그 점은 가까운 쪽 하나의 자리다.
# 둘 다 두면 옮기기 앞뒤의 역이 한 점으로 그려진다(新橋 ゆりかもめ 87 m). 먼 쪽 행을 빼면 그 노드는 제 좌표를 쓴다
MOVED_M=30.0
_npos={p_['node']:(p_['lat'],p_['lon']) for p_ in positions if p_.get('lat') is not None}
def metres_between(p,q):return math.hypot((p[1]-q[1])*math.cos(math.radians(p[0]))*111320,(p[0]-q[0])*110570)
def _moved_plat():
    out=set()
    for mv_ in ovr('moved.json'):
        a_,b_=mv_['old'],mv_['new'];x_,y_=PLAT.get(a_),PLAT.get(b_)
        if not x_ or not y_ or x_.get('source')!='n05' or y_.get('source')!='n05' or a_ not in _npos or b_ not in _npos:continue
        at_=(x_['lat'],x_['lon'])
        if metres_between(at_,(y_['lat'],y_['lon']))<1 and metres_between(_npos[a_],_npos[b_])>=MOVED_M:out.add(max((a_,b_),key=lambda n_:(metres_between(at_,_npos[n_]),n_)))
    return out
_same_n05=_moved_plat()
for n_ in _same_n05:del PLAT[n_]
print('옮기기 앞뒤가 같은 N05 점이라 뺀 승강장 행',len(_same_n05),sorted(_same_n05))
# 노선별 승강장 자리가 없는 공용 노드(한 노드를 여러 노선이 씀)는 지나가는 노선마다 역 점을 그 노선 선형 위 가장 가까운 점으로 옮긴 자리를 승강장으로 둔다.
# 그 노선이 이 역에서 끝나면(이 노드에 닿는 지금 칸이 하나) 역 점 자리다. 종점에서 갈라지는 선형 끝을 다른 승강장으로 잘못 보지 않게 한다.
# 옮긴 자리가 역 점에서 30m 넘게 떨어진 노선이 있을 때만 만든다. 그 밖(같은 회사 50m 안, 다른 회사 승강장 공유)은 아래 배치 규칙이 한 승강장으로 묶는다.
# 木古内처럼 新幹線 선로가 역 점에서 떨어져 그려져 역 표시 없이 지나가 보이던 것 (13회차 2026-11-19 사용자 지적). 시각 표시일 뿐 기록·km와 무관하다
def _auto_plat():
    geo_={g['edge']:g['coords'] for g in load_geo()}
    NG_=dict(db.execute('select id,group_id from node order by id'))
    pos_={p_['node']:(p_['lat'],p_['lon']) for p_ in positions if p_.get('lat') is not None}
    cur_=collections.defaultdict(set)
    for a_ in attr:
        if a_.get('valid_to')=='ongoing':cur_[a_['edge_id']].add(a_['line_id'])
    nl_=collections.defaultdict(set)
    for s_ in stops:
        if s_['is_stop'] and s_['valid_to']=='ongoing':nl_[s_['node_id']].add(routes[s_['route_id']]['line'])
    out_={};term_={};pass_={}
    # 그 역에서 지금 선로로 이어지는 노선 쌍 (junction). 어느 노선과도 이어지지 않는 종착 노선은 각도와 상관없이 제 승강장을 따로 둔다(MAP-GAP 추가 A: 本町六丁目 本町線 53 m 44°)
    lk_={(NG_[n_],frozenset((a_,b_))) for n_,a_,b_ in db.execute("select node_id,line_id,other_line_id from junction where valid_to='ongoing' and node_id is not null order by 1,2,3")}
    for n_,ls_ in sorted(nl_.items()):
        if len(ls_)<2 or n_ not in pos_ or n_ not in nodes:continue
        o_=pos_[n_];cx_=math.cos(math.radians(o_[0]))
        def xy_(lon_,lat_):return ((lon_-o_[1])*111.32*cx_,(lat_-o_[0])*110.57)
        def near_(es_):
            best_=None
            for e_ in es_:
                pts_=[xy_(*c_) for c_ in geo_[e_]]
                for i_ in range(len(pts_)-1):
                    (ax_,ay_),(bx_,by_)=pts_[i_],pts_[i_+1];dx_,dy_=bx_-ax_,by_-ay_;L_=dx_*dx_+dy_*dy_
                    t_=0 if L_==0 else max(0,min(1,(-ax_*dx_-ay_*dy_)/L_));qx_,qy_=ax_+t_*dx_,ay_+t_*dy_
                    d_=math.hypot(qx_,qy_)
                    if best_ is None or d_<best_[0]:best_=(d_,qx_,qy_)
            return best_
        per_={};tm_={};ps_={}
        # 노선 순서를 정해 두어야 빌드마다 행 순서가 같다(집합 순서는 실행마다 다름, 13회차 깨끗한 CI 대조)
        for l_ in sorted(ls_):
            es_=[e_['id'] for e_ in adj[n_] if l_ in cur_[e_['id']] and e_['id'] in geo_]
            if len(es_)>=2:
                if n_ not in PLAT:per_[l_]=near_(es_)
                # 승강장 행이 있는 역을 지나는 지금 노선이 제 자리 행 없이 그 승강장 점에서 30 m 넘게 떨어져 지나가면(池袋 有楽町線·広島 山陽新幹線·長野 北陸新幹線)
                # 그 노선 선로에 역 점이 없어 보였다. 승강장 점을 그 노선 선형 위로 옮긴 자리를 그 노선 행으로 둔다 (14회차 핫픽스). 거리는 노드 좌표가 아니라 승강장 점에서 잰다
                elif l_ not in (PLAT[n_].get('lines') or {}):
                    pl_=(PLAT[n_]['lat'],PLAT[n_]['lon']);px_,py_=xy_(pl_[1],pl_[0])
                    b_=None
                    for e_ in es_:
                        pts_=[xy_(*c_) for c_ in geo_[e_]]
                        for i_ in range(len(pts_)-1):
                            (ax_,ay_),(bx_,by_)=pts_[i_],pts_[i_+1];dx_,dy_=bx_-ax_,by_-ay_;L_=dx_*dx_+dy_*dy_
                            t_=0 if L_==0 else max(0,min(1,((px_-ax_)*dx_+(py_-ay_)*dy_)/L_));qx_,qy_=ax_+t_*dx_,ay_+t_*dy_
                            d_=math.hypot(qx_-px_,qy_-py_)
                            if b_ is None or d_<b_[0]:b_=(d_,qx_,qy_)
                    if b_ and b_[0]>0.03:ps_[l_]=b_
                continue
            # 그 노선이 이 역에서 끝나는데(지금 칸 하나) 선 끝이 역 점 옆을 지나쳐 직각으로 꺾여 닿으면(선 끝 50 m의 진행 방향과 선 끝→역 점이 45도 넘게 벌어짐)
            # 역 점까지 곧게 이은 선이 선로를 가로지른다(종착 승강장이 본선 옆에 따로 있는 역). 역 점에서 30 m 넘게 떨어진 경우 그 칸 위 가장 가까운 점을 그 노선 승강장으로 둔다
            if len(es_)!=1:continue
            e_=es_[0];ed_=edges[e_]
            if ed_['a']==ed_['b'] or n_ not in (ed_['a'],ed_['b']):continue
            pts_=[xy_(*c_) for c_ in geo_[e_]]
            if ed_['a']==n_:pts_=pts_[::-1]
            if len(pts_)<2:continue
            # 선 끝에서 50 m 거슬러 간 점
            end_=pts_[-1];acc_=0.0;back_=pts_[0]
            for i_ in range(len(pts_)-1,0,-1):
                sl_=math.hypot(pts_[i_][0]-pts_[i_-1][0],pts_[i_][1]-pts_[i_-1][1])
                if acc_+sl_>=0.05:
                    f_=(0.05-acc_)/sl_ if sl_ else 0;back_=(pts_[i_][0]+(pts_[i_-1][0]-pts_[i_][0])*f_,pts_[i_][1]+(pts_[i_-1][1]-pts_[i_][1])*f_);break
                acc_+=sl_
            ux_,uy_=end_[0]-back_[0],end_[1]-back_[1];vx_,vy_=-end_[0],-end_[1]
            nn_=math.hypot(ux_,uy_)*math.hypot(vx_,vy_)
            if nn_==0:continue
            ang_=math.degrees(math.acos(max(-1,min(1,(ux_*vx_+uy_*vy_)/nn_))))
            b_=near_([e_])
            free_=not any((NG_.get(n_),frozenset((l_,o2_))) in lk_ for o2_ in ls_ if o2_!=l_)
            if b_ and b_[0]>0.03 and (ang_>45 or free_):tm_[l_]=b_
        far_={l_:v_ for l_,v_ in per_.items() if v_ and v_[0]>0.03}
        ll_=lambda v_:(round(o_[0]+v_[2]/110.57,6),round(o_[1]+v_[1]/(111.32*cx_),6))
        if n_ in PLAT:
            # 손·N02 승강장 행이 있는 역(新山口)은 그 행을 그대로 두고 자리가 없는 종착 노선만 더한다
            miss_={l_:v_ for l_,v_ in tm_.items() if l_ not in (PLAT[n_].get('lines') or {})}
            if miss_:term_[n_]={l_:ll_(v_) for l_,v_ in miss_.items()}
            if ps_:pass_[n_]={l_:ll_(v_) for l_,v_ in ps_.items()}
            continue
        if not far_ and not tm_:continue
        out_[n_]=dict(node=n_,lat=o_[0],lon=o_[1],source='auto_line_projection' if far_ else 'auto_line_terminal',lines={l_:ll_(v_) for l_,v_ in {**far_,**tm_}.items()})
        if tm_:term_[n_]={l_:ll_(v_) for l_,v_ in tm_.items()}
    return out_,term_,pass_
AUTO_PLAT,AUTO_TERM,AUTO_PASS=_auto_plat()
for n_,v_ in AUTO_TERM.items():
    if n_ in PLAT:PLAT[n_]=dict(PLAT[n_],lines={**(PLAT[n_].get('lines') or {}),**v_})
for n_,v_ in AUTO_PASS.items():
    if n_ in PLAT:PLAT[n_]=dict(PLAT[n_],lines={**(PLAT[n_].get('lines') or {}),**v_})
PLAT.update(AUTO_PLAT)
# 노드가 서는 노선(정차 행의 노선). 노선별 승강장 자리는 그 노드가 실제로 서는 노선에만 둔다 (13회차 핫픽스 3).
# N05 노선별 점이 같은 사업자 노면전차 역을 지하철 노드에 붙인 행(浅草 千住線, 六本木 霞町線 등 13행)은 그 노드가 서지 않는 노선이라
# 환승역 배치 단위·platform_line에 들면 지도에 지하철 노드 이름의 유령 승강장이 섰다. 보정 파일에서 지웠고, 다시 들어와도 여기서 빼고 보고서(warnings)에 남긴다
_NLINES=collections.defaultdict(set)
for s_ in stops:
    if s_['is_stop']:_NLINES[s_['node_id']].add(routes[s_['route_id']]['line'])
_GHOST=sorted((n_,l_) for n_,x_ in PLAT.items() for l_ in (x_.get('lines') or {}) if l_ not in _NLINES[n_])
for n_,l_ in _GHOST:
    PLAT[n_]=dict(PLAT[n_],lines={k_:v_ for k_,v_ in PLAT[n_]['lines'].items() if k_!=l_})
WARN['platform_line_not_stopping']=_GHOST
# 역 점에서 제 선로가 멀리 떨어진 노선의 자리. 위 _auto_plat는 노드 좌표에서 재므로 역 좌표가 두 선로 사이에 있는 역(田園調布 目黒線 53 m)과 폐선을 놓친다.
# 여기서는 지도에 실제로 서는 역 점(map_points.on_line과 같은 셈)에서 잰다: 현행 30 m(신칸센은 재래선과 한 점을 나눠 쓰는 것이 약속이라 뺀다), 폐선 40 m 넘으면 그 노선 선형 위로 옮긴 자리를 그 노선 행으로 둔다.
# 여러 노선이 한 노드를 나눠 쓰는 옛 전차 교차점도 같다(西五丁目 鉄北線 127 m). OSM 선형은 이 DB에 좌표를 낼 수 없어 뺀다(타일이 rail-osm 쪽에서 제 선 위로 옮긴다)
OWN_M,OWN_OLD_M=DOT_OFF_SHARED,DOT_GROUP-10   # 폐선은 점의 한도(DOT_GROUP)보다 10 m 안쪽에서 나눈다: 여기서 재는 점과 실제로 서는 점이 몇 m 다르다
def _shin(l_):return (lines[l_].get('name_ja') or '').endswith('新幹線')
def _own_plat():
    geo_={g['edge']:g['coords'] for g in load_geo()}
    aln_=collections.defaultdict(set);now_=collections.defaultdict(set)
    for a_ in attr:
        aln_[a_['edge_id']].add(a_['line_id'])
        if a_.get('valid_to')=='ongoing':now_[a_['edge_id']].add(a_['line_id'])
    cur_={(s_['node_id'],routes[s_['route_id']]['line']) for s_ in stops if s_['is_stop'] and s_['valid_to']=='ongoing'};live_={n_ for n_,_ in cur_}
    out_=collections.defaultdict(dict);BASE_={}
    # 옮긴 역의 옛 노드는 제 자리(node.site)에 점 하나로 선다. 승강장으로 나누면 새 역이 함께 서지 않는 환승역 배치에 들어 지금 역 점이 사라진다(苗穂)
    old_={mv_['old'] for mv_ in ovr('moved.json')}
    join_={(e_,x_['node']) for e_,x_ in ovr('map_join.json')['rows'].items()}   # 손으로 확인해 역 점까지 잇기로 한 칸은 따로 두지 않는다
    for n_ in sorted(_NLINES):
        if len(_NLINES[n_])<2 or n_ not in _npos or n_ in old_:continue
        # 역 점: 노선마다 역 좌표를 옮긴 자리(같은 칸은 한 표, 지금 역이면 지금 칸만) 가운데 나머지와의 거리 합이 가장 작은 자리. 노선별 승강장 행이 있으면 그 역의 승강장 자리
        v_={}
        es_=[e_['id'] for e_ in adj[n_] if e_['id'] in geo_];es_=[e_ for e_ in es_ if n_ not in live_ or now_[e_]] or es_
        for l_ in sorted({l_ for e_ in es_ for l_ in aln_[e_]}):
            h_=min((nearest(*_npos[n_],geo_[e_])+(e_,) for e_ in es_ if l_ in aln_[e_]),default=None)
            if h_ and h_[0]<=1:v_[h_[3]]=h_[1:3]
        c_=[v_[k_] for k_ in sorted(v_)]
        o_=(PLAT[n_]['lat'],PLAT[n_]['lon']) if (PLAT.get(n_) or {}).get('lines') else min(c_,key=lambda p_:(round(sum(metres_between(p_,q_) for q_ in c_),1),metres_between(p_,_npos[n_]))) if c_ else _npos[n_]
        BASE_[n_]=(round(o_[0],6),round(o_[1],6))
        for l_ in sorted(_NLINES[n_],key=lambda l_:((n_,l_) not in cur_,l_)):
            cl_=(n_,l_) in cur_;own_={**((PLAT.get(n_) or {}).get('lines') or {}),**out_.get(n_,{})}
            if l_ in ((PLAT.get(n_) or {}).get('lines') or {}) or (cl_ and _shin(l_)):continue
            es_=[e_['id'] for e_ in adj[n_] if l_ in (now_ if cl_ else aln_)[e_['id']]]
            # 지금 노선이 이어받은 폐선 칸은 그 노선의 자리를 따른다(伊万里 松浦線 = 西九州線)
            heir_=next((k_ for k_ in sorted(own_) if (n_,k_) in cur_ and es_ and own_[k_] and all(k_ in aln_[e_] for e_ in es_)),None) if not cl_ else None
            if heir_:out_[n_][l_]=tuple(own_[heir_][:2]);continue
            if not es_ or any(e_ not in geo_ for e_ in es_) or (not cl_ and any((n_,k_) in cur_ for e_ in es_ for k_ in aln_[e_])):continue
            if any((e_,n_) in join_ for e_ in es_):continue
            b_=min((nearest(*o_,geo_[e_]) for e_ in es_),key=lambda x_:x_[0])
            if len(es_)==1 and edges[es_[0]]['a']!=edges[es_[0]]['b']:
                # 그 역에서 끝나는 노선은 타일이 선 끝을 역 점까지 곧게(150 m 안, 45도 안) 또는 휘어(60 m 안) 잇는다(gen_tiles joined·tail_taper). 지금 노선은 휘게 두지 않고, 그 밖에는 선 끝이 그 노선의 자리다(茅場町 新大橋線 138 m)
                i_=0 if edges[es_[0]]['a']==n_ else -1;c_=geo_[es_[0]][i_];d_=metres_between(o_,(c_[1],c_[0]))/1000
                if b_[0]<=(OWN_M if cl_ else OWN_OLD_M)/1000 or (d_<=0.06 and not cl_) or (d_<=0.15 and end_turn(geo_[es_[0]],i_,(o_[1],o_[0]))<=45):continue
                b_=(d_,c_[1],c_[0])
            if (OWN_M if cl_ else OWN_OLD_M)/1000<b_[0]<=0.4:out_[n_][l_]=(round(b_[1],6),round(b_[2],6))
    return out_,BASE_
AUTO_OWN,_own_base=_own_plat()
for n_,v_ in AUTO_OWN.items():
    x_=PLAT.get(n_) or dict(node=n_,lat=_own_base[n_][0],lon=_own_base[n_][1],source='auto_line_projection')
    PLAT[n_]=dict(x_,lines={**(x_.get('lines') or {}),**v_})
_nowl={(s_['node_id'],routes[s_['route_id']]['line']) for s_ in stops if s_['is_stop'] and s_['valid_to']=='ongoing'}
print('역 점에서 멀리 지나는 노선의 승강장 자동: 현행',sorted((n_,l_) for n_,v_ in AUTO_OWN.items() for l_ in v_ if (n_,l_) in _nowl),'폐선',sum(1 for n_,v_ in AUTO_OWN.items() for l_ in v_ if (n_,l_) not in _nowl))
print('서지 않는 노선의 승강장 자리라 뺌',len(_GHOST),_GHOST[:20])
print('노선별 승강장 자동(공용 노드, 선형 투영)',len(AUTO_PLAT),sorted(AUTO_PLAT)[:80])
print('승강장 점에서 30 m 넘게 지나는 노선 자리(auto_line_projection)',sum(len(v_) for v_ in AUTO_PASS.values()),sorted((n_,l_) for n_,v_ in AUTO_PASS.items() for l_ in v_))
print('종착 노선 승강장 자동(auto_line_terminal)',sum(len(v_) for v_ in AUTO_TERM.values()),sorted((n_,l_) for n_,v_ in AUTO_TERM.items() for l_ in v_))
t('platform',['node_id','lat','lon','source'],[(n,x['lat'],x['lon'],x.get('source')) for n,x in sorted(PLAT.items())])
# 노선별 승강장 자리 (12회차 규칙 1). 손 행(per_line_*.yaml)·N05 노선별 점·자동 행(auto_line_projection·auto_line_terminal)의 lines를 노선마다 한 행으로 낸다.
# 환승역 배치(station_platform)에 들지 않는 역(같은 회사 50 m 안이라 한 승강장 묶음: 長崎 長崎本線·西九州新幹線)도 gen_tiles가 이 자리를 보고
# 그 노선 선 끝을 옆 노선 위 역 점으로 가로질러 잇지 않는다
_PLROWS=[]
for n,x in sorted(PLAT.items()):
    for l_,v_ in sorted((x.get('lines') or {}).items()):
        if l_ not in lines or v_ is None or len(v_)<2:continue
        src_=x.get('source') or ''
        if n in AUTO_PLAT or (n in AUTO_TERM and l_ in AUTO_TERM[n]):src_='auto_line_terminal' if n in AUTO_TERM and l_ in AUTO_TERM[n] else AUTO_PLAT[n]['source']
        elif (n in AUTO_PASS and l_ in AUTO_PASS[n]) or (n in AUTO_OWN and l_ in AUTO_OWN[n]):src_='auto_line_projection'
        _PLROWS.append((n,l_,v_[0],v_[1],src_))
t('platform_line',['node_id','line_id','lat','lon','source'],_PLROWS)
# 지도에서 한 역으로 묶는 노드의 뿌리: 같은 역 묶음과 환승 묶음(hub)을 이은 연결 성분.
# 환승 아님(hub_not) 쌍은 다른 환승으로 정당하게 이어질 때만 한 성분에 남는다: 두 역이 함께 서는 마지막 때까지 이어지는 환승 쌍과 같은 역 묶음만으로 닿아야 한다.
# 新宿 都営–丸ノ内線은 JR·京王·小田急 新宿이 지금도 둘 다와 환승이라 남고, 1968년에 없어진 市電 정류장만 사이에 두었던 阪急–阪神 春日野道 같은 쌍은 갈린다.
# 지금 서는 역끼리는 표에 행이 없어도 같은 규칙이다: 같은 역 묶음과 오늘 유효한 환승 쌍만으로 닿지 않으면 끝난 환승을 다리로 한 역이 되지 않는다(2026-12-29 전수 감사).
# 갈릴 때는 같은 역 묶음을 먼저, 늦게까지 이어진 환승 쌍을 그다음으로 이으며, 막힌 쌍을 한 성분으로 만드는 이음만 버린다
def _map_roots():
    hi={}
    for s_ in stops:
        if s_['is_stop']:hi[s_['node_id']]=max(hi.get(s_['node_id'],''),lohi(s_['valid_to'])[1] or '9999-12-31')
    def end(a_,b_):
        t_=_together(a_,b_)
        return '' if not t_ else lohi(t_[1])[1] or '9999-12-31'
    byg=collections.defaultdict(list)
    for n_ in nodes.values():
        if n_.get('group'):byg[n_['group']].append(n_['id'])
    same=[(v[0],m) for v in byg.values() for m in v[1:]]
    pairs=sorted(((end(*sorted(f_)),)+tuple(sorted(f_)) for f_ in HUBPAIR),key=lambda x:(x[1],x[2]))
    pairs.sort(key=lambda x:x[0],reverse=True)
    def union(es,block=()):
        par={}
        def f(x):
            while par.setdefault(x,x)!=x:par[x]=par[par[x]];x=par[x]
            return x
        for a_,b_ in es:
            ra,rb=f(a_),f(b_)
            if ra==rb or any({f(x_),f(y_)}=={ra,rb} for x_,y_ in block):continue
            par[ra]=rb
        return f
    whole=[(ms[0],m) for h in hubs for ms in [[m for m in h.get('nodes',[]) if m in nodes]] for m in ms[1:]]+same
    f=union(whole)
    block=[];kept=[]
    for x_ in sorted(tuple(sorted(k_)) for k_ in HUBNOT):
        if x_[0] not in hi or x_[1] not in hi or f(x_[0])!=f(x_[1]):continue
        t_=min(hi[x_[0]],hi[x_[1]])
        g=union(same+[(a_,b_) for e_,a_,b_ in pairs if e_>=t_])
        (kept if g(x_[0])==g(x_[1]) else block).append(x_)
    print('지도 묶음: 다른 환승으로 이어진 환승 아님 쌍',len(kept),kept,'가른 쌍',len(block),block)
    for x_ in block:hub_not_hit(*x_)
    now_=union(same+[(a_,b_) for e_,a_,b_ in pairs if e_>='9999-12-31']);comp_=collections.defaultdict(dict)
    for n_ in sorted(hi):
        if hi[n_]>='9999-12-31':comp_[f(n_)].setdefault(now_(n_),n_)
    past_=[x_ for v_ in comp_.values() for x_ in itertools.combinations(sorted(v_.values()),2) if x_ not in block]
    if past_:print('지도 묶음: 끝난 환승으로만 이어진 현행 역이라 가른 쌍',len(past_),past_);block+=past_
    if not block:return f
    bad={f(x_[0]) for x_ in block}
    g=union(same+[(a_,b_) for _,a_,b_ in pairs],block)
    # 막힌 쌍이 없는 성분은 뿌리까지 그대로 둔다
    return lambda x:('cut',g(x)) if f(x) in bad else f(x)
_MAPROOT=_map_roots()
# 환승 아님 행이 구획 2~4 어디에서도 막은 것이 없으면 쓰이지 않는 행이다
for f_,i_ in HUBNOT.items():
    if i_ not in _hn_used and not _nopatch:err('hub_not_unused',_HN[i_])
# N05가 두 노선에 같은 점 하나를 준 역(小倉 鹿児島·日豊本線, 大宮 東北·高崎線)은 그 점이 한쪽 노선에서만 맞는다. 행마다 제 노선 선 위로 옮긴 자리로 묶는다
_GC={g_['edge']:g_['coords'] for g_ in load_geo()}
_nowstop={(s_['node_id'],routes[s_['route_id']]['line']) for s_ in stops if s_['is_stop'] and s_['valid_to']=='ongoing'}
_aln=collections.defaultdict(set);_alnow=collections.defaultdict(set)
for a_ in attr:
    _aln[a_['edge_id']].add(a_['line_id'])
    if a_.get('valid_to')=='ongoing':_alnow[a_['edge_id']].add(a_['line_id'])
def _on_own(n_,l_,p_):
    c_=(n_,l_) in _nowstop
    if _shin(l_):return p_
    b_=min((nearest(*p_,_GC[e_['id']]) for e_ in adj[n_] if e_['id'] in _GC and l_ in (_alnow if c_ else _aln)[e_['id']]),key=lambda x_:x_[0],default=None)
    return (round(b_[1],6),round(b_[2],6)) if b_ and b_[0]<=0.4 else p_
def _layout(SUP=None,FORCE=None):
    # SUP: 보완 배치 단위 -> 자리. 승강장 행이 없어 배치 단위가 없던 노드를 아래 보완 단계가 넣는다 (14회차 핫픽스)
    # FORCE: 보완 단위 -> 묶일 원래 단위. 옮긴 역(node_move)의 옛 노드는 새 노드의 승강장 묶음에 그대로 들어간다(묶음 자리·ID는 원래 단위 그대로)
    SUP=SUP or {};FORCE=FORCE or {}
    # 역 단위: hub와 같은 역 묶음을 이은 연결 성분 (환승 아님 쌍은 위 _map_roots 규칙으로 가름)
    f=_MAPROOT
    # 같은 역 이름끼리만 한 역이다. 이름이 다른 역(東京–大手町 같은 간접 환승)은 따로 그린다 (§7.5)
    jan={}
    for x in names:
        if x['entity_type']=='node' and x['lang']=='ja' and not x.get('line') and not x.get('valid_from') and x['id'] not in jan:jan[x['id']]=x['text']
    def base(n_):return re.sub(r'（.*?）|\(.*?\)|駅$','',jan.get(n_,n_)).strip()
    # 역 이름은 역 묶음(node.group)의 대표 이름으로 본다 (14회차 핫픽스 Option D). 노드 이름으로 나누면 한 역 묶음이 여러 배치 단위로 갈려
    # (難波–なんば, 市ヶ谷–市ケ谷, 三国ヶ丘–三国ケ丘) 한쪽만 환승역 배치에 들고 나머지 노드는 역 점도 승강장 점도 없이 지도에서 사라졌다.
    # 대표 이름: 묶음 노드 이름 가운데 가장 많은 것, 같으면 지금 서는 노드가 많은 것, 그다음 글자 차례. 이름이 다른 역 묶음끼리(神戸三宮–三宮)는 그대로 따로다
    ncur_=collections.Counter(s_['node_id'] for s_ in stops if s_['is_stop'] and s_['valid_to']=='ongoing')
    def grp(n_):return (nodes.get(n_) or {}).get('group') or n_
    _gn=collections.defaultdict(lambda:[0,0])
    for n_ in nodes:
        c_=_gn[(grp(n_),base(n_))];c_[0]+=1;c_[1]+=int(ncur_[n_]>0)
    GREP={}
    for (g_,b_),(k_,o_) in sorted(_gn.items()):
        if g_ not in GREP or (k_,o_)>GREP[g_][1] or ((k_,o_)==GREP[g_][1] and b_<GREP[g_][0]):GREP[g_]=(b_,(k_,o_))
    def rname(n_):return GREP[grp(n_)][0] if grp(n_) in GREP else base(n_)
    # 배치 단위: (노드, 노선). 노선별 자리가 없으면 노드 자리를 그 노드의 나머지 노선이 함께 쓴다
    # 서지 않는 노선의 자리는 위(_GHOST)에서 이미 뺐다. 여기서도 다시 걸러 배치 단위에 들지 않게 한다
    nlines=_NLINES
    U={}
    for n_,x in PLAT.items():
        per={l_:v for l_,v in (x.get('lines') or {}).items() if l_ in nlines[n_]}
        rest=sorted(nlines[n_]-set(per))
        for l_,v in per.items():U[(n_,l_)]=_on_own(n_,l_,(v[0],v[1]))
        if rest or not per:U[(n_,None)]=(x['lat'],x['lon'])
    ORIG=set(U)
    # 옛 노드를 새 노드의 묶음에 넣을 때 그 옛 노드의 원래 단위는 빼고 보완 단위 하나만 둔다
    _fn={u_[0] for u_ in FORCE}
    U={k_:v_ for k_,v_ in U.items() if k_[0] not in _fn}
    U.update({k_:v_ for k_,v_ in SUP.items() if k_ not in FORCE})
    comp=collections.defaultdict(list)
    for u_ in U:
        if u_ not in SUP:comp[(f(u_[0]),rname(u_[0]))].append(u_)
    # 보완 단위는 성분 앞에 둔다: 묶일 때 원래 단위의 승강장 묶음 뿌리(cluster_id)가 바뀌지 않게 한다. 성분 차례(station_hub 행 차례)는 원래 단위대로다
    for u_ in sorted((k_ for k_ in U if k_ in SUP),reverse=True):comp[(f(u_[0]),rname(u_[0]))].insert(0,u_)
    opof={}
    for a_ in attr:
        for n_ in (edges[a_['edge_id']]['a'],edges[a_['edge_id']]['b']):
            k=(lohi(a_['valid_to'])[1] or '9999')
            for key in ((n_,None),(n_,a_['line_id'])):
                if k>=opof.get(key,('',None))[0]:opof[key]=(k,a_['operator_id'])
    nroutes=collections.Counter(s_['node_id'] for s_ in stops if s_['is_stop'])
    ncur=ncur_
    SPAN={}
    for s_ in stops:
        if not s_['is_stop']:continue
        lo_=lohi(s_['valid_from'])[0] or '0000';hi_=lohi(s_['valid_to'])[1] or '9999'
        o_=SPAN.get(s_['node_id']);SPAN[s_['node_id']]=(min(lo_,o_[0]),max(hi_,o_[1])) if o_ else (lo_,hi_)
    _sh=json.load(open(os.path.join(ROOT,'data','overrides','platforms','shared.json'),encoding='utf-8'))
    SHARED=set(_sh['stations'])
    # 역 안에서 그 두 회사끼리만 승강장을 함께 쓰는 곳 (福島: 阿武隈急行·福島交通, JR은 따로)
    SHARED_PAIRS={(x['station'],frozenset(x['operators'])) for x in _sh.get('pairs',[])}
    # 승강장 묶기 문턱(50 m·1 m·250 m)은 이 식 그대로 둔다: rules.dist_m로 바꾸면 西長堀 千日前線·長堀鶴見緑地線 승강장(50.0 m)이 문턱을 넘어 갈린다 (9회차 A12, 판정 대기).
    # 선형을 1.5 m 허용 오차로 촘촘히 남긴 뒤로는(gen_geometry SIMPLIFY_M) 선형 투영 자리가 50.2 m라 이 식으로도 두 승강장으로 갈린다
    def dkm(p,q):return math.hypot((p[1]-q[1])*math.cos(math.radians(p[0]))*111.32,(p[0]-q[0])*110.57)
    _on={(s_['node_id'],routes[s_['route_id']]['line']) for s_ in stops if s_['is_stop'] and s_['valid_to']=='ongoing'};_nw={n_ for n_,_ in _on}
    def own_m(a_,b_):
        if any(u_[1] and _shin(u_[1]) for u_ in (a_,b_)):return 1
        return (OWN_M if a_[0] in _nw and all(u_[1] is None or u_ in _on for u_ in (a_,b_)) else OWN_OLD_M)/1000
    # 보완으로 옮겨 넣을 옛 노드: 묶일 원래 단위의 성분 -> [보완 단위]
    fin=collections.defaultdict(list)
    for s_,t_ in sorted(FORCE.items()):fin[(f(t_[0]),rname(t_[0]))].append(s_)
    hubs_out=[];plat_out=[]
    for root,ms in comp.items():
        # 승객이 서는 행이 없는 노드(끝 너머 옛 소속 구간의 서지 않는 노드 등)는 승강장 묶기에 넣지 않는다
        ms=[m for m in ms if m[0] in SPAN]
        fs_=[s_ for s_ in fin.get(root,()) if s_[0] in SPAN and FORCE[s_] in ms]
        if len(ms)+len(fs_)<2:continue
        P={m:U[m] for m in ms}
        for s_ in fs_:P[s_]=P[FORCE[s_]]
        # 승강장 노드 묶기: 같은 회사 50m 안, 다른 회사는 승강장을 함께 쓸 때(15m 안)만
        cp={m:m for m in ms+fs_}
        def cf(x):
            while cp[x]!=x:x=cp[x]
            return x
        for i_,a_ in enumerate(ms):
            for b_ in ms[i_+1:]:
                d=dkm(P[a_],P[b_]);same=opof.get(a_,(0,1))[1]==opof.get(b_,(0,2))[1]
                # 같은 회사는 50m 안이면 하나. 다른 회사는 승강장을 함께 쓰는 역(shared.json)에서 N05 점이 같을 때만 (N05는 이웃한 별개 승강장에도 같은 점을 줌)
                # 함께 쓰는 역 목록은 두 단위 노드 이름 어느 쪽으로든 찾는다(배치 단위 이름이 역 묶음 대표 이름이라서)
                pair=frozenset((opof.get(a_,(0,None))[1],opof.get(b_,(0,None))[1]))
                nm_={base(a_[0]),base(b_[0]),root[1]}
                # 한 노드의 노선별 자리는 위 _own_plat과 같은 문턱에서 나눈다: 50 m로 묶으면 점이 두 선로 사이에 서서 30~50 m 떨어진 노선에 점이 없어 보인다
                if same and a_[0]==b_[0] and d>own_m(a_,b_):continue
                if (same and d<=DOT_GROUP/1000) or (not same and d<=0.001 and (nm_&SHARED or any((x_,pair) in SHARED_PAIRS for x_ in nm_))):cp[cf(a_)]=cf(b_)
        for s_ in fs_:cp[s_]=cf(FORCE[s_])
        ms=ms+fs_
        # 행 차례(첫 행이 통합 노드 이름)는 원래 단위 먼저다
        cl=collections.defaultdict(list)
        for m in [m for m in ms if m not in SUP]+[m for m in ms if m in SUP]:cl[cf(m)].append(m)
        # 같은 시기에 함께 있지 않은 승강장(이설 전후의 옛·새 노드)은 환승역이 아니다
        sp={k:(min(SPAN[m[0]][0] for m in v),max(SPAN[m[0]][1] for m in v)) for k,v in cl.items()}
        keep={k for k in cl if any(j!=k and sp[k][0]<sp[j][1] and sp[j][0]<sp[k][1] for j in cl)}
        cl={k:v for k,v in cl.items() if k in keep}
        if len(cl)<2:continue
        cen={k:(sum(P[m][0] for m in v)/len(v),sum(P[m][1] for m in v)/len(v)) for k,v in cl.items()}
        g=(sum(c[0] for c in cen.values())/len(cen),sum(c[1] for c in cen.values())/len(cen))
        near=min(dkm(g,c) for c in cen.values())
        # 무게중심이 모든 승강장에서 250m 넘게 떨어지면 대표 역(노선·계통이 가장 많은 승강장)을 통합 노드로
        kind='centroid'
        if near>0.25:
            # 대표 역: 지금 영업하는 승강장, 그다음 지금 정차하는 계통 수, 전체 계통 수, 짧은 노드 이름(본역)
            rep_=max(cl,key=lambda k:(any(SPAN[m[0]][1]>='9999' for m in cl[k]),sum(ncur[m[0]] for m in cl[k]),sum(nroutes[m[0]] for m in cl[k]),-min(len(m[0]) for m in cl[k])));g=cen[rep_];kind='representative'
        # 환승역 배치 ID는 원래 단위(보완 전)의 가장 작은 노드로 정해 보완이 ID를 바꾸지 않게 한다
        org_=[m[0] for m in ms if m in ORIG and m not in SUP]
        hid='sh_'+min(org_ or [m[0] for m in ms])
        hubs_out.append((hid,round(g[0],6),round(g[1],6),kind,len(cl)))
        for k,v in cl.items():
            cid='c_'+k[0]+('|'+k[1] if k[1] else '')
            for m in v:plat_out.append((hid,cid,m[0],m[1],round(cen[k][0],6),round(cen[k][1],6)))
    return hubs_out,plat_out
# 환승역 배치 보완 (14회차 핫픽스). 환승역 배치에 든 역 묶음은 지도에서 일반 역 점을 숨기고(sh) 승강장 점이 대신 그린다.
# 그 묶음의 서는 노드(좌표 있음)가 배치에 빠지면 그 노드는 지도 어디에도 점이 없다(難波 南海·市ヶ谷 都営·高島町 등). 빠진 노드를 보완 단위로 넣고 다시 배치한다.
# 옛 노드(node_move의 old, 잇단 이설은 마지막 새 노드까지 따라감)는 새 노드의 승강장 묶음(같은 노선 > 노선 없는 묶음 > 첫 묶음)에 넣고,
# 그 밖의 노드는 제 노선 선형 위로 400 m 안에서 옮긴 자리(없으면 노드 자리)를 승강장으로 둔다.
# 지금 서는 노드가 분모(normal) 노선에 서는데 승강장 행이 없고 같은 역 묶음의 다른 노드에는 있으면(なかもず) 함께 넣는다. extra 노선(松田)은 넣지 않는다
def _sup_pass(po_):
    pos_={p_['node']:(p_['lat'],p_['lon']) for p_ in positions if p_.get('lat') is not None}
    SPN={s_['node_id'] for s_ in stops if s_['is_stop']}
    def grp(n_):return (nodes.get(n_) or {}).get('group') or n_
    gm=collections.defaultdict(list)
    for n_ in sorted(nodes):gm[grp(n_)].append(n_)
    inp={r_[2] for r_ in po_}
    hubg={grp(n_) for n_ in inp}
    miss=[n_ for g_ in sorted(hubg) for n_ in gm[g_] if n_ in SPN and n_ in pos_ and n_ not in inp]
    curl=collections.defaultdict(set)
    for s_ in stops:
        if s_['is_stop'] and s_['valid_to']=='ongoing':curl[s_['node_id']].add(routes[s_['route_id']]['line'])
    norm=set()
    for a_ in attr:
        if a_['valid_to']=='ongoing' and a_.get('denominator_class')=='normal':
            for n_ in (edges[a_['edge_id']]['a'],edges[a_['edge_id']]['b']):norm.add((n_,a_['line_id']))
    for g_,ns_ in sorted(gm.items()):
        if not any(n_ in PLAT for n_ in ns_):continue
        for n_ in ns_:
            if n_ in PLAT or n_ in inp or n_ not in pos_ or n_ in miss:continue
            if any((n_,l_) in norm for l_ in curl[n_]):miss.append(n_)
    return sorted(set(miss)),pos_
def _sup_units(miss,po_,pos_):
    mvn={}
    for mv_ in ovr('moved.json'):mvn.setdefault(mv_['old'],mv_['new'])
    def final(n_):
        seen_=set()
        while n_ in mvn and n_ not in seen_:seen_.add(n_);n_=mvn[n_]
        return n_
    geo_={g_['edge']:g_['coords'] for g_ in load_geo()}
    curE=collections.defaultdict(set);allE=collections.defaultdict(set)
    for a_ in attr:
        allE[a_['edge_id']].add(a_['line_id'])
        if a_.get('valid_to')=='ongoing':curE[a_['edge_id']].add(a_['line_id'])
    byn=collections.defaultdict(list)
    for h_,c_,n_,l_,_,_ in po_:byn[n_].append((c_,l_))
    SUP={};FORCE={}
    for n_ in miss:
        t_=final(n_)
        if t_!=n_ and byn.get(t_):
            cs_=byn[t_];ls_=_NLINES[n_]
            pick=next((x_ for x_ in cs_ if x_[1] in ls_),None) or next((x_ for x_ in cs_ if x_[1] is None),None) or sorted(cs_,key=lambda x_:(x_[0],x_[1] or ''))[0]
            SUP[(n_,None)]=None;FORCE[(n_,None)]=(t_,pick[1]);continue
        # 승강장 행이 있는 노드는 이미 배치 단위가 있다. 자리를 바꾸지 않는다(다른 보완으로 함께 있던 기간이 겹치면 다시 배치에 든다: 恵美須町 市電)
        if n_ in PLAT:continue
        o_=pos_[n_];cx_=math.cos(math.radians(o_[0]))
        es_=[e_['id'] for e_ in adj[n_] if e_['id'] in geo_ and allE[e_['id']]&_NLINES[n_]]
        es_=[e_ for e_ in es_ if curE[e_]&_NLINES[n_]] or es_
        best_=None
        for e_ in sorted(es_):
            pts_=[((c_[0]-o_[1])*111.32*cx_,(c_[1]-o_[0])*110.57) for c_ in geo_[e_]]
            for i_ in range(len(pts_)-1):
                (ax_,ay_),(bx_,by_)=pts_[i_],pts_[i_+1];dx_,dy_=bx_-ax_,by_-ay_;L_=dx_*dx_+dy_*dy_
                q_=0 if L_==0 else max(0,min(1,(-ax_*dx_-ay_*dy_)/L_));qx_,qy_=ax_+q_*dx_,ay_+q_*dy_
                d_=math.hypot(qx_,qy_)
                if best_ is None or d_<best_[0]:best_=(d_,qx_,qy_)
        SUP[(n_,None)]=(round(o_[0]+best_[2]/110.57,6),round(o_[1]+best_[1]/(111.32*cx_),6)) if best_ and best_[0]<=0.4 else (o_[0],o_[1])
    return SUP,FORCE
_ho,_po=_layout()
_SUP={};_FORCE={};_SUPN=[]
for _i in range(6):
    _miss,_pos=_sup_pass(_po)
    _miss=[n_ for n_ in _miss if (n_,None) not in _SUP]
    _s,_f=_sup_units(_miss,_po,_pos)
    if not _s:break
    _SUPN+=sorted(n_ for n_,_ in _s);_SUP.update(_s);_FORCE.update(_f)
    _ho,_po=_layout(_SUP,_FORCE)
_left,_=_sup_pass(_po)
if _left:raise SystemExit(f'환승역 배치 보완 뒤에도 배치에 빠진 노드가 있습니다: {_left}')
# 새 노드의 묶음에 넣은 옛 노드 가운데 제 좌표가 그 승강장에서 30 m 넘게 떨어진 것은 배치에서 뺀다. 거리와 상관없이 넣으면 새 역만 탄 기록이 옛 자리까지 칠하고 옛 선로 끝에는 점이 없다.
# 뺀 노드는 제 자리(node.site)에 점을 찍는다(compile/c5_site.py). 새 노드가 남으므로 승강장 묶음과 통합 노드는 그대로다
# 두 노드의 좌표끼리 30 m 넘게 떨어진 것도 같다: 새 노드의 승강장 행이 옛 자리 쪽으로 치우쳐 있으면 승강장에서만 재서는 갈리지 않는다(今津 阪急 33 m)
SITE_M=30.0
_AWAY={n_ for _,_,n_,_,la_,lo_ in _po if (n_,None) in _FORCE and (metres_between((la_,lo_),_pos[n_])>SITE_M or (_FORCE[(n_,None)][0] in _pos and metres_between(_pos[_FORCE[(n_,None)][0]],_pos[n_])>SITE_M))}
_po=[r_ for r_ in _po if r_[2] not in _AWAY]
WARN['station_platform_supplement']=sorted(set(_SUPN)-_AWAY)
print('환승역 배치 보완',len(_SUPN),'옛 노드를 새 노드 묶음에',len(_FORCE),'떨어져 있어 뺀 옛 노드',len(_AWAY),sorted(_AWAY))
t('station_hub',['id','lat','lon','kind','clusters'],_ho)
t('station_platform',['hub_id','cluster_id','node_id','line_id','lat','lon'],_po)
print('환승역 배치',len(_ho),'승강장 묶음',len({(h,c) for h,c,_,_,_,_ in _po}),'대표 역을 쓴 곳',sum(1 for x in _ho if x[3]=='representative'))
def coverage_of(rid):
    S=route_edges.get(rid,[])
    if not S:return 'none'
    h=sum(1 for e in S if e['id'] in DRAWN)
    return 'full' if h==len(S) else ('none' if h==0 else 'partial')
# 선 유무와 노선 등급은 출처와 무관하게 본다 (DESIGN §2.11). 배포하는 선형 모양(edge_shape)만 OSM을 뺀다
GEO_ALL={g['edge']:g for g in _SPLITP_GEO+load('geometry')}
# 분기점을 끼워 나눈 칸(edge_insert)은 원본에 없다. 나눈 선형으로 센다: 빠지면 선형 없음(none)으로 적혀 계통 지도 등급이 부분이 되고 폐선 칸에 위치 미확인 표식이 섰다 (11회차 D2)
GEO_ALL.update(_EI_GEO)
DRAWN=set(GEO_ALL)
_TEMPW=_temp_windows()
print('임시 운행만 계통',sorted({r_ for r_,_,_ in _TEMPW}),'토막',len(_TEMPW))
t('route_temp_window',['route_id','valid_from','valid_to'],sorted(_TEMPW))
# 계통 표의 두 끝(from_node·to_node)은 계통 정의의 끝 그대로다. 계통 위 역 행의 가장 바깥 행에서 내면 안 된다(9회차 DB-10에서 해 보고 되돌림):
# 영어 계통 이름 생성기(gen_en_names)·감사(지금 끝 역 END_CUR)·앱 시뮬이 이 열을 「정의의 끝」으로 읽는다. 옛 자리·옛 끝 역이 정의 바깥에 붙은 계통
# (京津線 옛 浜大津, 桜島線 첫 桜島)은 가장 바깥 행이 지금 끝 역이 아니고, 생성 중 컴파일에서는 순번 끝 행이 시작 역과 같은 묶음인 계통(都営新宿線)도 있어 이름이 「Shinjuku~Shinjuku」가 됐다.
# 앱은 이 열을 읽기만 하고 쓰지 않는다. 가장 바깥 행과 다른 계통은 감사 K215가 확인 목록으로 보인다
t('route',['id','line_id','role','from_node','to_node','via_nodes','closed','closed_from','map_coverage'],[(r['id'],r['line'],r.get('role'),r['from'],r['to'],json.dumps(r.get('via',[])),int(bool(r.get('closed'))),r.get('closed_from'),coverage_of(r['id'])) for r in routes.values()])
t('route_edge',['route_id','seq','edge_id'],[(rid,i,e['id']) for rid,S in route_edges.items() for i,e in enumerate(S)])
# km를 N05 선 위 위치로 추정한 정차역 (DESIGN §4.5 `? km`). 화면은 km 대신 `?`
EST={(x['route'],SPLIT.get((routes.get(x['route'],{}).get('line'),x['node']),x['node'])) for x in load('stops')}
# 칸에 끼운 분기점(edge_insert)의 km는 선형 투영 비율이라 추정이다
EST|={(s_['route_id'],s_['node_id']) for s_ in stops if s_['node_id'] in EI_EST}
# 근거 조사로 km를 확정한 역은 추정 표시를 뗀다. 그 km에 맞춘 구간 길이는 data/source/km에 있다
_KMC=os.path.join(ROOT,'data','overrides','km_confirmed.json')
if ovr('km_confirmed.json') is not None:   # 추적하는 보정 파일: 없으면 여기서 멈춘다 (9회차 B2-06)
    _KMCR=json.load(open(_KMC,encoding='utf-8'));_skm=collections.defaultdict(list)
    for s_ in stops:_skm[(s_['route_id'],s_['node_id'])].append(s_['km_cum'])
    for x in _KMCR:
        v_=_skm.get((x['route'],x['node']))
        # 확정한 km가 이 판의 km와 다르면 어느 쪽이 맞는지 다시 본다. 기점 너머 옛 자리는 부호가 바뀐다
        if not v_:
            if not _nopatch:err('km_confirmed_unknown',(x['route'],x['node']))
        elif not any(k_ is not None and abs(abs(k_)-abs(x['km']))<.051 for k_ in v_) and not _nopatch:err('km_confirmed_value',(x['route'],x['node'],x['km'],v_))
    EST-={(x['route'],x['node']) for x in _KMCR}
# 승하차 불가 끝 노드 (junction-nodes-rule, 5번 결정 2026-11-19): 승객 정차가 있는 계통의 양 끝인데 어느 계통에서도 승객이 서지 않는 노드(분기점·신호장·정류장이 없어진 경계점).
# 계통 끝인데 그 계통에서는 서지 않는 역(西武 連絡線 끝 御花畑)도 그 계통 일람의 끝 노드다.
# 노선 일람에 가운데가 회색인 노드로 보이고 고를 수 있다(km 계산). 그 노드를 지나는 다른 계통 일람에도 보인다(연락선을 따로 기록하려면 양쪽 노선에서 골라야 한다). 지도에는 그리지 않는다
# 여객 계통 = 화물 전용(숨은) 노선이 아닌 계통. 자기 역이 없는 연락선(中川短絡線·西武 連絡線)도 여객 계통이다
_stopped_routes={r_ for r_ in routes if r_ not in _HID_R}
# 끝 노드: 어느 계통이든 그날의 끝이 된 적 있는 노드(_END) 가운데 승객 역이 아닌 것. 계통 정의의 시작·끝 노드도 넣는다
ENDPT=({n for r in routes.values() if r['id'] in _stopped_routes for n in (r['from'],r['to'])}|{y_['node_id'] for r_,E_ in _END.items() if r_ in _stopped_routes for y_,_,_ in E_})-pub
# 끝 노드 이름은 세 언어 모두 있어야 한다. 고유한 부분은 한자 그대로, 종류(分岐点·信号場 등)만 각 언어로 옮긴다 (사용자 결정 2026-11-19)
_endnm={(x['id'],x['lang']) for x in names if x['entity_type']=='node' and not x.get('line') and not x.get('valid_from') and not x.get('valid_to')}
for n in sorted(ENDPT):
    for lg_ in ('ja','ko','en'):
        if (n,lg_) not in _endnm:err('endpoint_no_name',(n,lg_))
# 「분기점(역명)」 꼴 끝 노드 이름의 읽기는 종류 읽기 + 괄호 안 역의 읽기다: 分岐点（御花畑）= ぶんきてん（おはなばたけ）. 계통 이름 읽기(kana_fix)와 같은 규칙.
# 괄호 안 이름의 읽기는 같은 일본어 이름을 가진 노드의 기본 읽기가 하나로 정해질 때만 쓴다. 정해지지 않으면 비운다(종류 읽기만 남기지 않는다, 5회차 2026-11-26)
_KTAIL={'分岐点':'ぶんきてん','信号場':'しんごうじょう','信号所':'しんごうじょ','接続点':'せつぞくてん'}
_jkana=collections.defaultdict(set)
for x_ in names:
    if x_['entity_type']=='node' and x_['lang']=='ja' and x_.get('kana') and not x_.get('line') and not x_.get('valid_from') and not x_.get('valid_to') and '（' not in x_['text']:_jkana[x_['text']].add(x_['kana'])
_jkfix=[]
for x_ in names:
    if x_['entity_type']!='node' or x_['lang']!='ja':continue
    m_=re.fullmatch(r'(分岐点|信号場|信号所|接続点)（(.+)）',x_['text'])
    if not m_:continue
    ks_=_jkana.get(m_.group(2),set())
    k_=f"{_KTAIL[m_.group(1)]}（{next(iter(ks_))}）" if len(ks_)==1 else None
    if x_.get('kana')!=k_:_jkfix.append((x_['id'],x_['text'],x_.get('kana'),k_));x_['kana']=k_
print('분기점(역명) 이름 읽기 맞춤',len(_jkfix),_jkfix[:10])
# 길이 0 기간(시작 = 끝)은 쓰지 않는다 (10회차 결정 3-5a). 계통이 끝난 뒤 생긴 노드의 서지 않는 행(위 DBA-023: 시작을 끝에 맞춘 행)은 그 계통의 수명(계통 칸 기간 _rspan)으로 적는다.
# 서지 않는 행이라 정차·환승·연도 표시는 달라지지 않고, 고를 수 있는지는 route_stop_select가 따로 정한다
def _stop_row_span(s):
    if s['is_stop'] or s['valid_from'] is None or s['valid_from']!=s['valid_to']:return (s['valid_from'],s['valid_to'])
    if s['route_id'] not in _rspan:err('stop_zero_no_span',(s['route_id'],s['node_id'],s['valid_from']));return (s['valid_from'],s['valid_to'])
    WARN['stop_zero_span'].append((s['route_id'],s['node_id'],s['valid_from'])+tuple(_rspan[s['route_id']]))
    return tuple(_rspan[s['route_id']])
t('route_stop',['route_id','seq','node_id','km_cum','is_stop','is_end_point','valid_from','valid_to','km_estimated'],[(s['route_id'],s['seq'],s['node_id'],s['km_cum'],s['is_stop'],1 if s['node_id'] in ENDPT or (not s['is_stop'] and id(s) in _ENDROW and s['route_id'] in _stopped_routes) else 0)+_stop_row_span(s)+(1 if (s['route_id'],s['node_id']) in EST else 0,) for s in stops])
print('길이 0이라 계통 수명으로 적은 서지 않는 행',len(WARN['stop_zero_span']),WARN['stop_zero_span'])
# ── 고를 수 있는 서지 않는 기간과 그날 노드의 정체 (5번 결정 재구성 2026-11-21) ──
# route_stop의 기간은 행 기간(정차)이다. 끝 노드로 고를 수 있는데 정차가 아닌 기간은 이 표에 따로 내고, 그 기간 노드의 정체(style)를 함께 적는다.
# 정차·환승·연도 표시는 route_stop·route_stop_period만 읽고, 고를 수 있는지·노드 모양만 이 표를 읽는다 (뜻을 섞지 않는다).
# style: signal·junction = 가운데가 회색인 노드(신호장·분기점만, 사용자 결정) / nostop = 역은 있으나 이 계통이 그날 서지 않음
# (보통 역 모양에 「승하차 불가」, 결정 A 추천안) / none = 그날 아무것도 없던 경계점(계통을 나중 갈림으로 나눈 자리: 숨김, 결정 B 추천안)
# 정체는 이 차례로 정한다: ① 근거 표(data/overrides/node_identity.json) ② 그날 이름이 신호장·신호소·분기점 ③ 노드 종류가 신호장·분기점
# ④ 그날 어느 계통이든 서는 역 ⑤ 화물역 ⑥ 승객 역이었던 노드: 첫 정차 전 none, 마지막 정차 뒤 junction(남은 선로 지점), 정차 사이 nostop
_gp3=collections.defaultdict(list)
for g_ in stop_gaps:_gp3[id(g_[0])].append((g_[1],g_[2]))
def _stop_pieces3(s_):
    if not s_['is_stop']:return []
    iv=[(s_['valid_from'],s_['valid_to'] or 'ongoing')]
    for c_ in _gp3.get(id(s_),()):iv=_iv_sub(iv,c_)
    return [(f_,t_) for f_,t_ in iv if _lo(f_)<_lo(t_,True)]
_NSTOP=collections.defaultdict(list)
for s_ in stops:
    for f_,t_ in _stop_pieces3(s_):_NSTOP[s_['node_id']].append((_lo(f_),_lo(t_,True)))
_NFIRST={x_:min(a_ for a_,_ in v_) for x_,v_ in _NSTOP.items()}
_NLAST={x_:max(b_ for _,b_ in v_) for x_,v_ in _NSTOP.items()}
# 마지막 정차일의 상한. 정차 끝이 범위면(玉川遊園 [1950-01-02..1969-05-11]) 이름이 그 범위 끝까지 이어졌을 때만 「마지막 날 이름」이다 (4회차 kanto_3-006 재발)
_NLASTHI=collections.defaultdict(str)
for s_ in stops:
    for f_,t_ in _stop_pieces3(s_):
        h_=lohi(t_)[1] if t_ not in (None,'ongoing') else '9999-12-31'
        _NLASTHI[s_['node_id']]=max(_NLASTHI[s_['node_id']],h_ or _lo(t_,True))
_SIGN=_sign_days()
def _style(x_,d_):
    for a_,b_,k_ in _IDENT.get(x_,()):
        if a_<=d_<b_:return k_
    if any(a_<=d_<b_ for a_,b_ in _SIGN.get(x_,())):return 'signal'
    k_=(nodes.get(x_) or {}).get('kind')
    if k_ in ('signal','junction','pref_boundary'):return 'junction'
    if any(a_<=d_<b_ for a_,b_ in _NSTOP.get(x_,())):return 'nostop'
    if k_=='freight':return 'nostop'
    # 승객 역이었던 노드: 첫 정차 전과 마지막 정차 뒤에는 그 자리에 아무것도 없다(none). 정차 사이(운휴·임시 폐지)는 역이 있다(nostop).
    # 그날 이 계통이나 이어진 계통의 끝인 행은 아래에서 분기점 모양으로 남는다. 승계 표시용 자리 행(肥薩おれんじ鉄道의 唐浜 1951–1955)에
    # 「지금도 있음」 기간이 붙던 것을 막는다 (조사 2026-11-21)
    if x_ not in _NFIRST:return 'none'
    if d_<_NFIRST[x_] or d_>=_NLAST[x_]:return 'none'
    return 'nostop'
def _cuts(x_):
    c_={a_ for a_,_,_ in _IDENT.get(x_,())}|{b_ for _,b_,_ in _IDENT.get(x_,())}
    c_|={a_ for a_,_ in _SIGN.get(x_,())}|{b_ for _,b_ in _SIGN.get(x_,())}
    c_|={a_ for a_,_ in _NSTOP.get(x_,())}|{b_ for _,b_ in _NSTOP.get(x_,())}
    return sorted(v_ for v_ in c_ if v_ and v_ not in ('0000','9999-12-31'))
# 그 노드에 갈림·이어짐(branch·continue)이 걸린 기간. 서기 전·폐역 뒤 역 노드가 분기점 모양으로 남는 것은 이 기간뿐이다.
# 승객 열차가 그 자리를 지나 다른 계통으로 가야 갈리는 지점이다. 선로 소속만 있고 영업이 없던 날(富山港線 2006-03-01..04-29 奥田中学校前,
# 狭山線 1951 前 西武球場前, 新港東口 1966)은 계통 끝이라도 고를 자리가 아니다 (감사 10-2회차 F1 규칙 1)
_LKN=collections.defaultdict(list)
for l_ in links:
    if l_['kind'] not in ('branch','continue'):continue
    for x_ in {_nat.get((l_['route_id'],l_['seq'])),l_.get('other_node')}-{None}:_LKN[x_].append((_lo(l_['valid_from']),_lo(l_['valid_to'],True)))
def _lk_at(x_,d_):return any(a_<=d_<b_ for a_,b_ in _LKN.get(x_,()))
_SELROWS=[];_jdrop=0
for s_ in stops:
    iv_=list(s_.get('sel_iv') or [])
    # 서지 않는 행(분기점·신호장·서지 않는 끝 역)은 행 기간 내내 고를 수 있는 서지 않는 기간이다
    if not s_['is_stop']:iv_.append((s_['valid_from'],s_['valid_to'] or 'ongoing'))
    # 그날 없던 끝 역 대신 붙인 앞 역 행은 그 기간 뒤로 이 계통에 없다(숨김)
    if s_.get('lead_until'):_SELROWS.append((s_,[s_['lead_until'],'ongoing','none']))
    # 승객 미취급 정식 역(근거 표 staff_only, 黒部峡谷鉄道 関電関係者専用駅): 정차 행이어도 정차 기간 밖(한시 개방 사이·앞뒤)은 개업 전·폐역이 아니라
    # 승객을 받지 않는 역으로 보인다. 근거 표에 적은 노드만이고, 아래에서 그날 정체가 staff인 토막만 남긴다 (사용자 결정 2026-11-24)
    if s_['is_stop'] and any(k_=='staff' for _,_,k_ in _IDENT.get(s_['node_id'],())):
        # 정차 행은 첫 정차부터 시작하므로(앞 공백은 행 시작으로 접힘) 근거 표 staff 기간 시작부터 본다. 계통 칸 기간(_rspan) 안으로 자른다
        a0_=min(a_ for a_,_,k_ in _IDENT[s_['node_id']] if k_=='staff')
        iv_.append((a0_,s_['valid_to'] or 'ongoing') if s_['route_id'] not in _rspan else next(iter(_clip_iv([(a0_,s_['valid_to'] or 'ongoing')],*_rspan[s_['route_id']])),(s_['valid_from'],s_['valid_to'] or 'ongoing')))
    # 역 행의 정차 기간 밖이라도 그 노드가 그날 신호장(근거 표·그날 이름)이고 이 계통 칸이 이 노드에 닿아 있으면 신호장 노드로 고를 수 있다.
    # 역이 신호장으로 격하된 뒤(三岐朝明 1989~, 上越 1983~)와 신호장이 역으로 승격되기 전(逢隈 1960–1988). 신호장이 폐지되면(이름·근거 표 끝) 거기서 끝난다
    if s_['is_stop'] and s_['route_id'] in _rspan:
        for f0_,t0_ in _clip_iv(_edge_iv(s_['route_id'],s_['node_id']),*_rspan[s_['route_id']]):
            for a_,b_ in _minus([(f0_,t0_)],[(s_['valid_from'],s_['valid_to'] or 'ongoing')]):
                pts_=[a_]+[c_ for c_ in _cuts(s_['node_id']) if _lo(a_)<c_<_lo(b_,True)]+[b_]
                iv_+=[(x_,y_) for x_,y_ in zip(pts_,pts_[1:]) if _lo(x_)<_lo(y_,True) and _style(s_['node_id'],_lo(x_))=='signal']
    if not iv_:continue
    iv_=_ivu([(f_,t_ or 'ongoing') for f_,t_ in iv_ if _lo(f_)<_lo(t_,True)])
    for c_ in _stop_pieces3(s_):iv_=_iv_sub(iv_,c_)
    cuts_=sorted(set(_cuts(s_['node_id']))|{v_ for e0_,e1_ in _ENDIV.get(id(s_),()) for v_ in (_lo(e0_),_lo(e1_,True)) if v_ not in ('0000','9999-12-31')}
                 |{v_ for a_,b_ in _LKN.get(s_['node_id'],()) for v_ in (a_,b_) if v_ not in ('0000','9999-12-31')})
    # 정차 행의 정차 시작(날짜 범위면 그 하한) 뒤로는 그 행이 역으로 보인다. 분기점 모양은 그 앞에서 끝난다 (淡路町·雷門 [1949-02-20..1951-01-05], 규칙 2)
    s0_=_lo(s_['valid_from']) if s_['is_stop'] else None
    s1_=(lohi(s_['valid_from'])[1] or s0_) if s0_ else None
    for f_,t_ in iv_:
        pts_=[f_]+[c_ for c_ in cuts_ if _lo(f_)<c_<_lo(t_,True)]+[t_]
        prev_=None
        for a_,b_ in zip(pts_,pts_[1:]):
            st_=_style(s_['node_id'],_lo(a_))
            # 승객 미취급 역 행에 더한 기간은 그날 정체가 staff인 토막만 쓴다(다른 정체 토막이 새로 생기지 않게)
            if s_['is_stop'] and st_!='staff' and any(k_=='staff' for _,_,k_ in _IDENT.get(s_['node_id'],())) and not s_.get('sel_iv'):prev_=None;continue
            in_end_=any(_lo(e0_)<=_lo(a_)<_lo(e1_,True) for e0_,e1_ in _ENDIV.get(id(s_),()))
            # 옛 선형 계통이 본 계통(host, 노선 단위 보기)에 붙는 끝은 노선 안 이음이라 계통 끝이 아니다(끝 범위 집계 _ecov와 같은 기준).
            # 그 자리가 그날 역이 아니면 분기점이 아니라 흐린 미래 역이다(土讃線 1952 土佐穴内: 1954 개업 전 옛 선형이 붙는 자리, 菊池線 熊本高専前과 같음, 10-2회차 F1)
            if in_end_ and _attach_end(s_['route_id'],s_):in_end_=False
            # 그날 이 계통이나 이어진 다른 계통의 끝인 행은 숨기지 않는다. 숨기면 그 끝까지를 기록할 수 없고(三岐線 富田西口–三岐朝明 1950) 갈림 연결이 숨은 행에 달린다(新今宮 1961–1964). 그 자리는 계통이 갈리는 지점이라 분기점 모양이다
            # 그 자리에 갈림·이어짐이 없는 날(규칙 1)은 분기점이 아니라 그날 없는 자리(none)다. 정차 시작 하한 뒤 날짜 범위 안(규칙 2)은
            # 앱이 그 역을 「섰을 수도 있음」으로 보여 표시 행을 읽지 않으므로 행을 두지 않는다
            if st_=='none' and in_end_:
                if s0_ and s0_<=_lo(a_)<s1_:_jdrop+=1;prev_=None;continue
                if _lk_at(s_['node_id'],_lo(a_)):
                    st_='junction'
                    # 끝이 날짜 범위(정차 시작 그대로)면 그 하한 날짜로 끝낸다: 범위 상한까지 분기점이 이어 보이지 않게
                    if s0_ and _lo(a_)<s0_<=_lo(b_,True) and b_!=s0_:b_=s0_;_jdrop+=1
                else:_jdrop+=1
            # 그날 이 계통이나 이어진 다른 계통의 끝이 아니면 보이기만 하고 고를 수 없다(_view). 그 자리에서 갈라지거나 이어지는 노선이 없으면 거기서 기록을 끊을 까닭이 없다
            # (하코다테 본선 니야마 신호장 2026~, 사용자 결정 2026-11-21). 끝인 날만 승하차 불가 끝 노드로 고를 수 있다
            if st_!='none' and not in_end_:st_+='_view'
            if prev_ and prev_[2]==st_:prev_[1]=b_;continue
            prev_=[a_,b_,st_];_SELROWS.append((s_,prev_))
# 역을 옮긴 옛 자리·새 자리(data/overrides/moved.json): 날짜를 고른 화면에서는 그날의 자리만 보인다(moved, 앱이 날짜 모름에서는 무시한다).
# 옛 자리는 옮긴 뒤 숨기고, 새 자리는 옮기기 전에 숨긴다. 옛 자리가 어느 계통의 끝이었거나 분기·이어짐이 달렸던 자리(기점 등 특수한 역할,
# 苗穂 옛 역사)면 옮긴 뒤에도 폐역처럼 보인다 (사용자 결정 2026-11-21)
_MV=ovr('moved.json')
_role_n={y_['node_id'] for E_ in _END.values() for y_,_,_ in E_}|{_nat.get((l_['route_id'],l_['seq'])) for l_ in links if l_['kind'] in ('branch','continue')}
_mvn=0
# 숨기는 것은 같은 계통에 옛 자리와 새 자리가 함께 있어 한 역이 두 번 보일 때만이다. 짝이 없는 계통(菊池線 본선의 새 御代志, 2022 개업 괄호 안)은
# 그 자리가 그 계통의 유일한 그 역이라 숨기면 개업 예정 구간에서 역이 빠졌다 (사용자 지적 2026-11-22, 筑肥線 1955 博多·千葉モノレール 1990 千葉도 같음)
_rnodes=collections.defaultdict(set)
for s_ in stops:_rnodes[s_['route_id']].add(s_['node_id'])
for mv_ in _MV:
    d_=mv_.get('date')
    if not d_:continue
    for s_ in stops:
        if not {mv_['old'],mv_['new']}<=_rnodes[s_['route_id']]:continue
        if s_['node_id']==mv_['old'] and mv_['old'] not in _role_n and s_['valid_to'] not in (None,'ongoing') and _lo(s_['valid_to'],True)<='9999':
            _SELROWS.append((s_,[s_['valid_to'],'ongoing','moved']));_mvn+=1
        elif s_['node_id']==mv_['new'] and s_['valid_from'] and _rspan.get(s_['route_id']) and _lo(_rspan[s_['route_id']][0])<_lo(s_['valid_from']):
            _SELROWS.append((s_,[_rspan[s_['route_id']][0],s_['valid_from'],'moved']));_mvn+=1
print('옮긴 역 자리 날짜별 숨김',_mvn)
# 옛 자리 둘이 새 자리 하나로 합친 역(北馬場·南馬場 → 新馬場, 京浜逗子·逗子海岸 → 新逗子)은 새 자리의 숨김 행이 이전 쌍마다 한 번씩 생겨 같은 행이 둘이 된다. 같은 행은 하나만 둔다 (9회차 DB-17)
_selseen=set();_selu=[]
for s_,v_ in _SELROWS:
    k_=(s_['route_id'],s_['seq'],s_['node_id'],v_[0],v_[1],v_[2])
    if k_ in _selseen:continue
    _selseen.add(k_);_selu.append((s_,v_))
_SELROWS=_selu
# 옮기기 전·뒤 숨김(moved) 기간에는 앱이 그 행을 숨긴다(selector: 그날 서지 않고 moved면 숨김이 먼저). 같은 행의 다른 표시(nostop·signal 등)가 그 기간과 겹치면
# 쓰이지 않는 행이라 겹친 만큼 뺀다. 그날 계통 끝이던 행(junction)은 숨기면 끝까지 기록할 수 없는 자리라 빼지 않고 감사 K219 확인 목록에 남긴다 (9회차 K219)
_mvsp=collections.defaultdict(list)
for s_,v_ in _SELROWS:
    if v_[2]=='moved':_mvsp[id(s_)].append((v_[0],v_[1]))
_selu=[];_seltrim=0
for s_,v_ in _SELROWS:
    if v_[2] in ('moved','junction') or id(s_) not in _mvsp:_selu.append((s_,v_));continue
    iv_=[(v_[0],v_[1])]
    for c_ in _mvsp[id(s_)]:iv_=_iv_sub(iv_,c_)
    if iv_!=[(v_[0],v_[1])]:_seltrim+=1
    _selu+=[(s_,[a_,b_,v_[2]]) for a_,b_ in iv_]
_SELROWS=_selu
print('옮긴 역 숨김 기간과 겹쳐 뺀 표시 행',_seltrim)
t('route_stop_select',['route_id','seq','node_id','valid_from','valid_to','style'],
  [(s_['route_id'],s_['seq'],s_['node_id'],v_[0],v_[1] if v_[1]!='9999-12-31' else 'ongoing',v_[2]) for s_,v_ in _SELROWS])
print('갈림·이어짐 없는 날·정차 시작 하한 뒤라 분기점에서 뺀 토막',_jdrop)
print('고를 수 있는 서지 않는 기간',len(_SELROWS),collections.Counter(v_[2] for _,v_ in _SELROWS))
# 보이기만 하고 고를 수 없는 노드(route_stop_select style *_view, 여객 계통): 노선 일람에 그 이름이 보이므로 공개 노드·끝 노드가 아니어도 세 언어 이름을 싣는다.
# 전에는 이름 출력 대상(pub·ENDPT·staff)에 빠져 高島線 東高島·横浜臨港線 東横浜·新金線 新小岩信号場·漆生線 上山田線 嘉穂信号場가 이름 없이 보였다 (12회차 2차 동결 독립 감사 1회차 F1, 감사 K243)
VIEWN={s_['node_id'] for s_,v_ in _SELROWS if v_[2].endswith('_view') and s_['route_id'] in _stopped_routes}-pub-ENDPT
for n in sorted(VIEWN):
    for lg_ in ('ja','ko','en'):
        if (n,lg_) not in _endnm:err('view_node_no_name',(n,lg_))
# 빈 분기 방향은 역 좌표로 채운다. 앞 역에서 곧장 가는 쪽이 분기 쪽이다 (설계 §8.1)
# 값이 있는 296행에 대보면 각도 차 0.6rad 이상에서 95% 맞는다. 그보다 애매하면 비워 둔다
def bearing(a,c):return math.atan2((c[1]-a[1])*math.cos(math.radians(a[0])),c[0]-a[0])
def turn(x,y):
    d=abs(x-y)%(2*math.pi);return min(d,2*math.pi-d)
by_route=collections.defaultdict(list)
_wt_c3_links.by_route=by_route  # 구획 3(c3_links)의 함수가 이 이름을 나중에 읽는다
for x in sorted(stops,key=lambda x:x['seq']):by_route[x['route_id']].append(x)
def where_node(n):
    p=ppos.get(n)
    return (p['lat'],p['lon']) if p else None
def side_of(k):
    # 상대 계통 정차가 있으면 선형 시작 방향으로 잰다 (3회차 W1a)
    if k.get('_o') and k.get('next_stop_node'):
        rd_=_rep_day((k['valid_from'],k['valid_to']));o_=k['_o'];L2=by_route[o_[0]];i2=_SIDX[o_]
        ix_=[j for j,x in enumerate(L2) if x['node_id']==k['next_stop_node']]
        if ix_ and ix_[0]!=i2:
            va=rdir(o_[0],o_[1],1 if ix_[0]>i2 else -1,rd_);cu,cd=ucos(va,rdir(k['route_id'],k['seq'],-1,rd_)),ucos(va,rdir(k['route_id'],k['seq'],1,rd_))
            if cu is not None and cd is not None and abs(cu-cd)>=0.5:return 'up' if cu>cd else 'down'
    L=by_route[k['route_id']]
    at=[i for i,x in enumerate(L) if x['seq']==k['seq']]
    if not at or at[0]==0 or at[0]==len(L)-1:return None
    # 앞뒤 이웃은 좌표가 있는 가장 가까운 행이다. 좌표 없는 임시역(ぷらっとモール, nopos)이 이웃이면 그 너머 역으로 잰다 (10회차 W6: 福井城址大名町 분기 방향이 비었음)
    i=at[0];S=where_node(L[i]['node_id']);C=where_node(k.get('next_stop_node'))
    A=next((p_ for p_ in (where_node(L[j]['node_id']) for j in range(i-1,-1,-1)) if p_),None)
    B=next((p_ for p_ in (where_node(L[j]['node_id']) for j in range(i+1,len(L))) if p_),None)
    if not (A and S and B and C):return None
    go=bearing(S,C);up=turn(bearing(A,S),go);dn=turn(bearing(B,S),go)
    return None if abs(up-dn)<.6 else ('down' if up<dn else 'up')
filled=0
for k in links:
    if k['kind']=='branch' and not k.get('side') and not k.get('at_edge'):
        k['side']=side_of(k);filled+=bool(k['side'])
# 선형·기간·역 좌표로도 방향이 비는 분기는 근거 표 THROUGH의 방면으로 채운다. A→B 행의 a_toward(A 열차가 B에서 향하는 역)는
# 지나가는 노선 B 쪽에서 보면 방면 역이고, 그 역이 위쪽이면 그쪽에서 내려와 곧장 들어가므로 down이다(운행 계통표 방면과 같은 규칙).
# 기존 값은 바꾸지 않는다. 新栄町 公園線→栄町線 車道 쪽 곡선: 노선별 정류장 점으로 그린 십자 교차가 직각이라 방향이 비었음 (6회차 2026-11-28, 회귀 r5-xing2-45)
_thtw_fill=0
for k in list(links):
    ts_=k.pop('_thtw_sides',None)
    if not ts_ or k.get('side'):continue
    k['side']=ts_[0];_thtw_fill+=1
    for sd_ in ts_[1:]:
        k2_=dict(k);k2_['side']=sd_;links.append(k2_);_thtw_fill+=1
print('근거 표 방면으로 채운 빈 분기 방향',_thtw_fill)
for _k,_v in NOOP.items():
    for _x in _v:err(_k+'_noop',_x)
print('분기 방향 채움',filled)
# 끝 역 이어짐이 선형상 되돌아가면(각이 기준 미만) 근거 표와 상관없이 스위치백 표식을 단다. 끝 이어짐 선은 선로 연결이라, 그 연결로 가려면
# 그 역에서 방향을 바꿔야 한다는 사실을 늘 같은 규칙으로 보인다(身延線 富士, 日光線 宇都宮 上野 방면 등. 사용자 결정 2026-11-23, 감사 K197)
for k in links:
    if k['kind']!='continue' or not k.get('_o') or k.get('reverse') or k.get('_norev'):continue
    s_=k['_s'];r_=routes[s_['route_id']]
    # 이웃은 오늘이 아니라 그 행 기간의 대표일로 본다(오늘 이웃을 쓰면 나중에 생긴 南千歳 쪽을 안쪽으로 잡아 追分 1892–1981 夕張線이 되돌아감으로 보임, 5회차)
    mp_,_=neighbors(r_['id'],s_['seq'],False,_rep_day((k['valid_from'],k['valid_to'])))
    a_=_rev_ang(k,r_,s_,mp_)
    if a_ is not None and a_<sharp_c(r_['line'],k['other_line_id']):k['reverse']=1
# 스위치백 직통 행의 이어짐이 하나도 날카롭지 않으면(塩尻 1982 전 옛 역 배선) 그 행의 이어짐을 모두 표식으로 둔다. 감사 K196이 확인 목록으로 본다 (11회차 S3)
_rjg=collections.defaultdict(list)
for k in links:
    if k.get('_rj'):_rjg[k['_rj']].append(k)
for _v in _rjg.values():
    if not any(k.get('reverse') for k in _v):
        for k in _v:k['reverse']=1
        WARN['reverse_not_sharp'].append((_v[0]['route_id'],_v[0]['seq'],_v[0]['other_line_id']))
# 근거 표 직통(THROUGH)의 다음 역 지정(a_next·b_next). 상대 계통이 같은 노선의 따로인 선로 둘을 한 줄로 묶은 곳에서는 계통 순서의 다음 역이
# 직통 열차가 서지 않는 역이 된다(総武快速→横須賀線 선로는 東京 다음 新橋, 계통 순서로는 山手·京浜東北만 서는 有楽町). 행이 적은 역으로 다음 역을 바꾼다.
# 그 역은 상대 계통의 정차역이어야 하고, 행 기간 안의 이어짐에만 건다 (5회차 OSM 선로 도달 감사 2026-11-24)
_SN={(s_['route_id'],s_['seq']):s_['node_id'] for s_ in stops}
_RSTOP=collections.defaultdict(set)
for s_ in stops:_RSTOP[s_['route_id']].add(s_['node_id'])
_nx_rest=[]
for x_ in _THR:
    for p_,q_,n_,rr_,nx_ in ((x_['a'],x_['b'],x_['at'][0],x_.get('b_route'),x_.get('b_next')),(x_['b'],x_['a'],x_['at'][1],x_.get('a_route'),x_.get('a_next'))):
        if not nx_:continue
        f_=_lo(x_.get('from')) or '0000';t_=_lo(x_.get('to'),True) or '9999'
        hit_=0
        for k in links:
            if k['kind']!='continue' or routes[k['route_id']]['line']!=p_ or k['other_line_id']!=q_ or _SN.get((k['route_id'],k['seq']))!=n_:continue
            if rr_ and k['other_route_id']!=rr_:continue
            if (_lo(k['valid_from']) or '0000')>=t_ or (_lo(k['valid_to'],True) or '9999')<=f_:continue
            if nx_ not in _RSTOP.get(k['other_route_id'],()):err('through_next_not_on_route',(p_,q_,n_,nx_,k['other_route_id']));continue
            # 행 기간과 겹치는 토막만 바꾸고 나머지는 원래 다음 역으로 남긴다
            for a_,b_ in _iv_sub([(k['valid_from'],k['valid_to'] or 'ongoing')],(x_.get('from') or '0000-01-01',x_.get('to') or 'ongoing')):_nx_rest.append(dict(k,valid_from=a_,valid_to=b_))
            for a_,b_ in _ivx([(k['valid_from'],k['valid_to'] or 'ongoing')],[(x_.get('from') or '0000-01-01',x_.get('to') or 'ongoing')]):k['valid_from'],k['valid_to']=a_,b_
            k['next_stop_node']=nx_;hit_+=1
        if not hit_:err('through_next_unused',(p_,q_,n_,nx_))
links+=_nx_rest
# 계통 한정 환승 아님(hand_tables TRANSFER_NOT {route, node, other_line, why[, from, to]}). 같은 노드를 두 계통이 함께 쓰는데 한쪽만 인정 환승이 아닌 곳
# (新線新宿: 京王新線↔丸ノ内線은 京王 旅客営業規則 乗継가 있으나 都営新宿線↔丸ノ内線은 連絡運輸 대상 밖). 노드 쌍(hub_not)으로 막으면 다른 계통 환승까지 사라진다 (5회차 2026-11-24)
_TNOT=HTAB.get('TRANSFER_NOT',[])
_tn_used=set()
_tn_out=[]
for k in links:
    parts_=[(k['valid_from'],k['valid_to'] or 'ongoing')]
    for n_,x_ in enumerate(_TNOT):
        if k['kind']!='transfer' or k['route_id']!=x_['route'] or k['other_line_id']!=x_['other_line'] or _SN.get((k['route_id'],k['seq']))!=x_['node']:continue
        f_,t_=x_.get('from') or '0000-01-01',x_.get('to') or 'ongoing'
        if (_lo(k['valid_from']) or '0000')>=(_lo(t_,True) or '9999') or (_lo(k['valid_to'],True) or '9999')<=(_lo(f_) or '0000'):continue
        _tn_used.add(n_);parts_=_iv_sub(parts_,(f_,t_))
    if parts_==[(k['valid_from'],k['valid_to'] or 'ongoing')]:_tn_out.append(k)
    else:_tn_out+=[dict(k,valid_from=a_,valid_to=b_) for a_,b_ in parts_]
links=_tn_out
# 생성 도중 컴파일(소스 보정을 얹지 않음)에는 보정으로 더한 노드·계통(新線新宿)이 없어 쓰이지 않을 수 있다. 마지막 컴파일에서만 센다
for n_,x_ in enumerate(_TNOT):
    if n_ not in _tn_used and not _nopatch:err('transfer_not_unused',(x_['route'],x_['node'],x_['other_line']))
# 기간이나 노선을 좁힌 환승 쌍(c2 HUBLIM): 두 역 사이의 환승 행을 그 기간으로 자르고, 정한 노선이 끼지 않은 행은 뺀다. 자른 뒤 남는 행이 없으면 오류
_lim_left={f_:0 for f_ in HUBLIM};_lim_out=[]
for k in links:
    f_=frozenset((_SN.get((k['route_id'],k['seq'])),k.get('other_node')))
    x_=HUBLIM.get(f_) if k['kind']=='transfer' else None
    if not x_:_lim_out.append(k);continue
    if x_['lines'] and not x_['lines']&{routes[k['route_id']]['line'],k['other_line_id']}:continue
    for a_,b_ in _ivx([(k['valid_from'],k['valid_to'] or 'ongoing')],[x_['period']]):_lim_out.append(dict(k,valid_from=a_,valid_to=b_));_lim_left[f_]+=1
links=_lim_out
for f_,n_ in _lim_left.items():
    if not n_ and not _nopatch:err('hub_limit_no_link',sorted(f_))
# 표식은 계통 이음 행에 두지 않고 따로 낸다(route_link_reverse). 이음 행은 표식 없는 판과 같게 합쳐진다 (11회차 S3)
LREV=[]
for k in links:
    if k.pop('reverse',None):LREV.append(dict(route_id=k['route_id'],seq=k['seq'],other_line_id=k['other_line_id'],next_stop_node=k['next_stop_node'],valid_from=k['valid_from'],valid_to=k['valid_to']))
for k in links:k.pop('_o',None);k.pop('_s',None);k.pop('_rj',None);k.pop('_norev',None)
# 방향을 아는 행이 있으면 같은 곳으로 가는 방향 없는 행은 뺀다. 앱은 방향이 없으면 아래쪽에 그려서
# 위키에 분기로, 끝 역 규칙으로 이어짐으로 두 번 들어온 노선이 양쪽에 나온다 (南千歳의 石勝線)
# 기간이 겹칠 때만이다. 기간마다 끝 역 판정이 달라 앞 기간은 분기(방향 있음), 뒤 기간은 끝 이어짐(방향 없음)인 곳(北陸本線 敦賀→小浜線 2024-03-16~)은 둘 다 남긴다
_sided=collections.defaultdict(list)
for l in links:
    if l['side']:_sided[(l['route_id'],l['seq'],l['other_line_id'],l['other_route_id'],l['next_stop_node'])].append((l['valid_from'],l['valid_to']))
def _ovl(a,b):return _lo(a[0])<_lo(b[1],True) and _lo(b[0])<_lo(a[1],True)
_before=len(links)
links=[l for l in links if l['side'] or not any(_ovl((l['valid_from'],l['valid_to']),p_) for p_ in _sided.get((l['route_id'],l['seq'],l['other_line_id'],l['other_route_id'],l['next_stop_node']),()))]
print('방향 없는 중복 환승 행 뺌',_before-len(links))
# 그날 선로로 나눈 행 가운데 기간만 이어지고 내용이 같은 행은 하나로 합친다 (K03)
_mk=lambda l:tuple((k,l[k]) for k in sorted(l) if k not in ('valid_from','valid_to'))
# 좌표로 정한 환승 흐름(①②③)은 같은 역에서 같은 다음 역으로 들어오는 상대면 기간마다 뒤집히지 않는다. 이 계통의 이웃 역이 바뀌는 날
# 내적 부호가 넘어가 같은 방면이 시기마다 위·아래로 갈리면 화면이 한 노선을 두 흐름 묶음에 나눠 옛 토막의 「끝남」을 보인다
# (養老線 大垣 → 樽見線 東大垣: 1956–1960 up, 1960~ down. 10회차 G1 chubu_3-012). 가장 늦게 끝나는 행의 흐름으로 맞춘다
_fk=collections.defaultdict(list)
for l in links:
    if l['kind']=='transfer' and l.get('flow_source')=='coord' and l.get('next_stop_node') and l.get('flow') in ('up','down'):_fk[(l['route_id'],l['seq'],l['next_stop_node'])].append(l)
_flowfix=0
for v in _fk.values():
    if len({l['flow'] for l in v})<2:continue
    ref_=max(v,key=lambda l:_lo(l['valid_to'],True))['flow']
    for l in v:
        if l['flow']!=ref_:l['flow']=ref_;_flowfix+=1
# 상대 노선이 이 역에서 끝나면 방면이 하나라, 그 계통의 첫 역이 바뀌어도(津軽鉄道 五所川原: 津軽飯詰 → 一野坪 → 十川) 같은 선로다. 같은 상대 계통·같은 끝 역이면 흐름도 하나다
_fk2=collections.defaultdict(list)
for l in links:
    if l['kind']=='transfer' and l.get('flow_source')=='coord' and l.get('other_route_id') and l.get('terminal_node') and l.get('flow') in ('up','down'):_fk2[(l['route_id'],l['seq'],l['other_route_id'],l['terminal_node'],l.get('other_node'))].append(l)
for v in _fk2.values():
    if len({l['flow'] for l in v})<2:continue
    ref_=max(v,key=lambda l:_lo(l['valid_to'],True))['flow']
    for l in v:
        if l['flow']!=ref_:l['flow']=ref_;_flowfix+=1
print('같은 다음 역 환승 흐름 맞춤',_flowfix)
# 같은 역·같은 상대 노선 분기의 방향(side)이 어떤 기간에만 비어 있으면 다른 기간의 방향으로 채운다. 운행 계통표 방면(own_toward)이 계통이 있던 기간에만
# 방향을 정해(都電 室町三丁目·万世橋 1969–1971), 빈 쪽이 아래로 그려져 위·아래 두 줄이 되던 것 (감사 K125, 10회차 G1)
_sk=collections.defaultdict(list)
for l in links:
    if l['kind']=='branch':_sk[(l['route_id'],l['seq'],l['other_line_id'])].append(l)
_sidefill=0
for v in _sk.values():
    ss_={l['side'] for l in v if l.get('side')}
    if len(ss_)!=1:continue
    sd0_=next(iter(ss_))
    for l in v:
        if not l.get('side'):l['side']=sd0_;_sidefill+=1
print('같은 상대 분기의 빈 방향 채움',_sidefill)
_byk=collections.defaultdict(list)
for l in links:_byk[_mk(l)].append(l)
_merged=0
for v in _byk.values():
    if len(v)<2:continue
    v.sort(key=lambda l:_lo(l['valid_from']))
    for a_,b_ in zip(v,v[1:]):
        if a_.get('_gone'):continue
        # 시작 범위 안의 바뀌는 날로 나뉜 두 토막(앞 [lo..hi]~d, 뒤 [d..hi]~)도 값이 같으면 하나다(桜川二丁目 西道頓堀天王寺線 쪽 1950-05-15, r8f-D-033)
        _rj_=str(a_['valid_from']).startswith('[') and str(b_['valid_from']).startswith('[%s..'%a_['valid_to']) and lohi(a_['valid_from'])[1]==lohi(b_['valid_from'])[1]
        if a_['valid_to']==b_['valid_from'] or _rj_:b_['valid_from']=a_['valid_from'];a_['_gone']=True;_merged+=1
links=[l for l in links if not l.pop('_gone',False)]
print('이어진 같은 연결 행 합침',_merged)
# 위키와 끝 역 규칙에서 똑같은 행이 두 번 나오면 하나만 둔다
# 연결 행의 시작이 범위인데 행이 그 범위 안에서 끝나면(정차 변화로 나뉜 토막) 범위 상한을 행 끝으로 자른다. 끝이 범위 하한보다 이르면 행을 뺀다
# (10회차 D1: 직통 끝을 범위로 둔 근거 행 뒤의 환승 토막, 大館 小坂線↔花岡線. 감사 K62)
_rclip=0;_rdrop=0;_k2=[]
for l in links:
    f_,t_=str(l.get('valid_from') or ''),l.get('valid_to')
    # 해·달까지만 아는 시작(1989-XX-XX)도 범위와 같다(武蔵野線 大宮支線 1989년 재개 ↔ 府中本町–鶴見 1989-07-02 개업으로 나뉜 토막, 2026-12-31)
    a_,b_=lohi(f_) if re.match(r'^(\[\d{4}-\d\d-\d\d\.\.\d{4}-\d\d-\d\d\]|\d{4}-(XX|\d\d)-XX)$',f_) else (None,None)
    if a_ and t_ not in (None,'ongoing') and re.match(r'^\d{4}-\d\d-\d\d$',str(t_)) and b_>t_:
        if a_>=t_:_rdrop+=1;continue
        l=dict(l,valid_from=f'[{a_}..{t_}]');_rclip+=1
    _k2.append(l)
links=_k2
print('연결 시작 범위 상한을 행 끝으로 자름',_rclip,'뺌',_rdrop)
_seen=set();_dup=0;_kept=[]
for l in links:
    k=tuple(sorted((x,str(y)) for x,y in l.items()))
    if k in _seen:_dup+=1;continue
    _seen.add(k);_kept.append(l)
links=_kept
print('같은 환승 행 합침',_dup)
# 상대 계통이 비어 있는 분기·이어짐은 다음 역(없으면 상대 노드)이 있는 상대 노선 계통이 하나뿐이면 그 계통을 적는다.
# 비어 있으면 앱이 상대 노선 본선 계통을 열어 다른 계통으로 넘어갔다 (肥薩おれんじ鉄道 川内 → 鹿児島本線 隈之城, 검토 M4 2026-11-21)
_rn_=collections.defaultdict(set)
for rid_,L_ in by_route.items():
    for y_ in L_:_rn_[rid_].add(y_['node_id'])
_orf=0
for l_ in links:
    if l_.get('other_route_id') or l_['kind'] not in ('branch','continue') or l_['other_line_id'] not in lines:continue
    t_=l_.get('next_stop_node') or l_.get('other_node')
    if not t_:continue
    c_=[r_ for r_ in _RBL.get(l_['other_line_id'],()) if r_ not in _HID_R and t_ in _rn_[r_]]
    if len(c_)==1:l_['other_route_id']=c_[0];_orf+=1
print('상대 계통 채움',_orf)
# 근거 표 THROUGH가 어느 계통의 이어짐인지 적은 방면(a_route·b_route)은 같은 노선의 다른 계통에 붙이지 않는다
# (山本: 虹ノ松原 쪽 筑肥線은 相知·岸嶽 쪽, 伊万里 쪽 筑肥線은 鬼塚 쪽만 곧게 이어진다. 세 방면이 두 계통에 모두 붙던 것, 8회차 2026-12-01)
# 행의 기간 안에서만 본다(和歌山線→阪和線 紀伊中ノ島 1972~에 1962–1972 短絡線 행이 걸리지 않게)
_OWNR=collections.defaultdict(list)
for _x in _THR:
    for _a,_b,_n,_rt,_tw in ((_x['a'],_x['b'],_x['at'][0],_x.get('a_route'),_x.get('a_toward')),(_x['b'],_x['a'],_x['at'][1],_x.get('b_route'),_x.get('b_toward'))):
        for t_ in ([_tw] if isinstance(_tw,str) else (_tw or [])):_OWNR[(_a,_b,_n,t_)].append((_rt,_lo(_x.get('from')),_lo(_x.get('to'),True)))
_ownd=0;_kp=[]
for l_ in links:
    w_=[r_ for r_,f_,u_ in _OWNR.get((routes[l_['route_id']]['line'],l_['other_line_id'],_SN.get((l_['route_id'],l_['seq'])),l_.get('next_stop_node')),()) if _lo(l_['valid_from'])<u_ and f_<_lo(l_['valid_to'],True)] if l_['kind']=='continue' else []
    if w_ and None not in w_ and l_['route_id'] not in w_:
        _ownd+=1;WARN['through_own_route'].append((l_['route_id'],l_['other_line_id'],l_.get('next_stop_node'),l_['valid_from']));continue
    _kp.append(l_)
links[:]=_kp
print('근거 표의 다른 계통 방면이라 뺀 이어짐',_ownd)
# 같은 계통·자리·방면의 분기·이어짐 행이 기간이 겹치면 하나로 합친다(塩尻, 広島電鉄 十日市町). 정확한 날짜끼리만 (8회차)
# 다음 역은 그날 실제로 서는 첫 역이다 (r8f-B-28, 11회차 묶음 2). 상대 계통의 끝 노드가 그 기간에 아직 역이 아니면(名古屋 → 広井町線 那古野町, 정류장은 1951-06-10부터)
# 그 끝에서 이어지는 행(같은 계통·같은 끝 노드의 continue 행, 広井町線 → 押切線 菊井町)의 다음 역·끝 역을 그 기간 몫으로 쓴다. 이어지는 행이 덮지 않는 날은 그대로 둔다
_DX=re.compile(r'\d{4}-\d\d-\d\d')
def _dhi(v_):return '9999-12-31' if v_ in (None,'ongoing') else v_
_rs_end={}
for s_ in stops:
    _rs_end.setdefault(s_['route_id'],[]).append(s_)
_rs_end={k_:(min(v_,key=lambda x:x['seq'])['seq'],max(v_,key=lambda x:x['seq'])['seq'],v_) for k_,v_ in _rs_end.items()}
_cont=collections.defaultdict(list)
for l_ in links:
    if l_['kind']=='continue' and l_['next_stop_node'] and _DX.fullmatch(l_['valid_from'] or '') and (l_['valid_to'] in (None,'ongoing') or _DX.fullmatch(l_['valid_to'] or '')):
        _cont[(l_['route_id'],l_['seq'])].append(l_)
_nx_new=[];_nx_n=0
for l_ in links:
    rr_=l_.get('other_route_id');x_=l_.get('next_stop_node')
    if not rr_ or not x_ or rr_ not in _rs_end or l_['kind'] not in ('transfer','branch','continue') or not _DX.fullmatch(l_['valid_from'] or '') or not (l_['valid_to'] in (None,'ongoing') or _DX.fullmatch(l_['valid_to'] or '')):
        _nx_new.append(l_);continue
    a0_,a1_,rows_=_rs_end[rr_]
    ends_=[y_ for y_ in rows_ if y_['node_id']==x_ and y_['seq'] in (a0_,a1_)]
    if len(ends_)!=1:_nx_new.append(l_);continue
    e_=ends_[0]
    # 나중에 서는 역만 본다. 서지 않는 끝 노드(田端信号場 등 신호장·분기점)는 5번 결정대로 그 노드가 다음 역이다
    if not e_['is_stop']:_nx_new.append(l_);continue
    ef_=_lo(e_['valid_from']);f_,t_=l_['valid_from'],_dhi(l_['valid_to'])
    # 끝 노드가 서기 전 토막 [f_, min(t_, ef_))만 본다(정차 끝 뒤는 계통 끝 판정의 몫)
    if ef_<=f_:_nx_new.append(l_);continue
    cut_=[]
    for c_ in sorted(_cont.get((rr_,e_['seq']),()),key=lambda z:z['valid_from']):
        a_=max(f_,c_['valid_from']);b_=min(t_,ef_,_dhi(c_['valid_to']))
        if a_<b_:cut_.append((a_,b_,c_))
    if not cut_:_nx_new.append(l_);continue
    pts_=sorted({f_,t_}|{a_ for a_,_,_ in cut_}|{b_ for _,b_,_ in cut_})
    for i_ in range(len(pts_)-1):
        a_,b_=pts_[i_],pts_[i_+1]
        hit_=[c_ for ca_,cb_,c_ in cut_ if ca_<=a_ and b_<=cb_]
        y_=dict(l_);y_['valid_from']=a_;y_['valid_to']=l_['valid_to'] if b_==t_ else b_
        # 기록 하한(1950-01-01) 전에 끝나는 토막은 기록할 날이 없다(c3 ②와 같은 규칙, 名古屋 1943-03-18~03-20)
        if b_!=t_ and b_<=FLOOR:continue
        if hit_:y_['next_stop_node']=hit_[0]['next_stop_node'];y_['terminal_node']=hit_[0]['terminal_node'];_nx_n+=1
        _nx_new.append(y_)
links[:]=_nx_new
print('서기 전 끝 노드 다음 역을 이어지는 행으로',_nx_n)
_lg=collections.defaultdict(list)
for l_ in links:
    if l_['kind'] in ('branch','continue'):_lg[tuple(l_[k_] for k_ in ('route_id','seq','other_line_id','other_route_id','kind','side','at_edge','other_node','next_stop_node','terminal_node','flow','flow_source'))].append(l_)
_lgn=0;_lgd=set();_xd=lambda v_:'9999-12-31' if v_=='ongoing' else v_
for v_ in _lg.values():
    v_=[l_ for l_ in v_ if re.fullmatch(r'\d{4}-\d\d-\d\d',l_['valid_from'] or '') and re.fullmatch(r'\d{4}-\d\d-\d\d',_xd(l_['valid_to']) or '')]
    v_.sort(key=lambda l_:(l_['valid_from'],_xd(l_['valid_to'])))
    cur_=None
    for l_ in v_:
        if cur_ is not None and l_['valid_from']<_xd(cur_['valid_to']):
            if _xd(l_['valid_to'])>_xd(cur_['valid_to']):cur_['valid_to']=l_['valid_to']
            _lgd.add(id(l_));_lgn+=1
        else:cur_=l_
# 날짜를 범위로 아는 행이 정확한 날짜의 같은 행 안에 통째로 들어가면 하나로 본다. 근거 표가 방면마다 시작을 달리 적으면(太宰府線 西鉄二日市: 福岡 쪽은 범위, 大牟田 쪽은 하루)
# 지나가는 노선 쪽에서는 같은 분기가 두 행이 되었다
for v_ in _lg.values():
    ex_=[l_ for l_ in v_ if id(l_) not in _lgd and _DX.fullmatch(l_['valid_from'] or '') and _DX.fullmatch(_xd(l_['valid_to']) or '')]
    for l_ in v_:
        if id(l_) in _lgd or any(l_ is x_ for x_ in ex_):continue
        if any(x_['valid_from']<=(lohi(l_['valid_from'])[0] or '0000') and (_xd(l_['valid_to']) if l_['valid_to']=='ongoing' else lohi(l_['valid_to'])[1])<=_xd(x_['valid_to']) for x_ in ex_):_lgd.add(id(l_));_lgn+=1
links[:]=[l_ for l_ in links if id(l_) not in _lgd]
print('겹친 이음 행 합침',_lgn)
# 기록하지 않는 버스 구간을 직통처럼 늘 보이는 끝 이어짐으로 둔다 (data/overrides/bus_through.json). 계통이 없는 표시용 노선이라 앱은 넘어가지 않는다
BUS=ovr('bus_through.json')
for b_ in BUS:
    st_=[s for s in stops if s['route_id']==b_['route'] and s['node_id']==b_['node']]
    if len(st_)!=1 or b_['line'] in lines:err('bus_through_bad',b_['line']);continue
    links.append(dict(route_id=b_['route'],seq=st_[0]['seq'],other_line_id=b_['line'],other_route_id=None,kind='continue',side=None,at_edge=0,other_node=None,next_stop_node=None,terminal_node=None,flow='through',flow_source='hand',valid_from=b_['valid_from'],valid_to='ongoing'))
t('route_link',['route_id','seq','other_line_id','other_route_id','kind','side','at_edge','other_node','next_stop_node','terminal_node','flow','flow_source','valid_from','valid_to'],[(l['route_id'],l['seq'],l['other_line_id'],l['other_route_id'],l['kind'],l['side'],l['at_edge'],l['other_node'],l['next_stop_node'],l['terminal_node'],l['flow'],l['flow_source'],l['valid_from'],l['valid_to']) for l in links])
# 끝 역 스위치백 직통 표식 기간 (근거 표 THROUGH reverse 행, DESIGN §14). 같은 이음의 이어진 기간은 하나로 합친다 (11회차 S3)
_lrk=collections.defaultdict(list)
for x_ in LREV:_lrk[(x_['route_id'],x_['seq'],x_['other_line_id'],x_['next_stop_node'])].append(x_)
_lrv=[]
for k_,v_ in sorted(_lrk.items(),key=lambda z:str(z[0])):
    v_.sort(key=lambda x:_lo(x['valid_from']))
    for x_ in v_:
        # 시작 범위 안 바뀌는 날로 나뉜 토막(앞 [lo..hi]~d, 뒤 [d..hi]~)도 이어진 기간이다(이음 행 합침과 같은 규칙, 新地中華街 r8f-D-033)
        _cj_=_lrv and _lrv[-1][:4]==k_ and str(_lrv[-1][4]).startswith('[') and str(x_['valid_from']).startswith('[%s..'%_lrv[-1][5]) and lohi(_lrv[-1][4])[1]==lohi(x_['valid_from'])[1]
        if _lrv and _lrv[-1][:4]==k_ and (_lrv[-1][5]==x_['valid_from'] or _cj_):_lrv[-1]=_lrv[-1][:5]+(x_['valid_to'],)
        elif not(_lrv and _lrv[-1][:4]==k_ and _lrv[-1][4]==x_['valid_from'] and _lrv[-1][5]==x_['valid_to']):_lrv.append(k_+(x_['valid_from'],x_['valid_to']))
t('route_link_reverse',['route_id','seq','other_line_id','next_stop_node','valid_from','valid_to'],_lrv)
# 병주 (DESIGN §8.1). 같은 두 역을 서로 다른 노선이 같은 기간에 함께 잇는 칸은 모두 판정 표(parallel_runs.json)에 있어야 한다.
# 판정 단위는 정차역 사이 한 칸이다. 그 칸의 선로 조각이 모두 같은 상대와 병주일 때만 병주이고, 이어진 칸을 한 구간으로 묶는다
PR=ovr('parallel_runs.json')['rows']
# 판정 행의 nodes는 한 칸 [A, B]이거나 칸 여럿 [[A, B], [B, C]]이다
def _pr_pairs(r):return [frozenset(r['nodes'])] if isinstance(r['nodes'][0],str) else [frozenset(x) for x in r['nodes']]
def _grp(n):return (nodes.get(n) or {}).get('group') or n
JUDGED={(frozenset(r['lines']),k_) for r in PR for k_ in _pr_pairs(r)}
JUDGED_G={(frozenset(r['lines']),frozenset(_grp(x) for x in k_)) for r in PR for k_ in _pr_pairs(r)}
_pair_span=collections.defaultdict(list)
for a in attr:
    e=edges[a['edge_id']];_pair_span[frozenset((e['a'],e['b']))].append((a['line_id'],lohi(a['valid_from'])[0] or '',lohi(a['valid_to'])[1] or '9999'))
# 함께 잇는 기간은 집계 행 전체에서 잰다 (국철→JR처럼 행이 나뉘어도 한 기간)
_both=collections.defaultdict(list)
for k_,v in _pair_span.items():
    for i,x in enumerate(v):
        for y in v[i+1:]:
            if x[0]!=y[0] and x[1]<y[2] and y[1]<x[2]:
                if (frozenset((x[0],y[0])),k_) not in JUDGED:err('parallel_unjudged',(x[0],y[0],sorted(k_)))
                _both[(frozenset((x[0],y[0])),k_)].append((max(x[1],y[1]),min(x[2],y[2])))
# 사업자별로 노드·칸이 나뉜 공용 선로(のと鉄道 七尾–和倉温泉, 井原線 総社–清音, 関空連絡橋)는 같은 역 묶음(group) 쌍을 잇는 칸끼리 병주 후보다 (2회차 종합 K09).
# 판정이 없는 후보는 알린다(판정 표를 채우는 동안 빌드를 멈추지 않는다)
_gs=collections.defaultdict(list)
for k_,v in _pair_span.items():
    gk_=frozenset(_grp(x) for x in k_)
    if len(gk_)==2:
        for x in v:_gs[gk_].append(x+(k_,))
_gboth=collections.defaultdict(list)
for gk_,v in _gs.items():
    for i,x in enumerate(v):
        for y in v[i+1:]:
            if x[0]!=y[0] and x[3]!=y[3] and x[1]<y[2] and y[1]<x[2]:
                L_=frozenset((x[0],y[0]))
                _gboth[(L_,gk_)].append((max(x[1],y[1]),min(x[2],y[2]),x[0],x[3],y[0],y[3]))
                if (L_,gk_) not in JUDGED_G and (L_,x[3]) not in JUDGED and (L_,y[3]) not in JUDGED:WARN['parallel_group_unjudged'].append((x[0],sorted(x[3]),y[0],sorted(y[3])))
PAR=collections.defaultdict(dict)
# 면허가 한 회사뿐이라 같은 노선인 기간 (one_license, 神戸高速鉄道 東西線 1968~88). 노선 쌍마다 하나다
ONELIC={frozenset(r['lines']):tuple(r['one_license']) for r in PR if r.get('one_license')}
for r in PR:
    if not r['parallel']:continue
    a_,b_=r['lines']
    for k_ in _pr_pairs(r):
        w=_both.get((frozenset((a_,b_)),k_))
        if w:
            per_=(min(x[0] for x in w),max(x[1] for x in w))
            PAR[(a_,k_)][b_]=per_;PAR[(b_,k_)][a_]=per_
            continue
        wg=_gboth.get((frozenset((a_,b_)),frozenset(_grp(x) for x in k_)))
        if not wg:
            # 생성 도중 컴파일에는 보정으로 더한 옛 구간(目蒲線 田園調布–多摩川園)이 아직 없다
            if not _nopatch:err('parallel_unused',(a_,b_,sorted(k_)))
            continue
        per_=(min(x[0] for x in wg),max(x[1] for x in wg))
        for _,_,l1,k1,l2,k2 in wg:PAR[(l1,k1)][l2]=per_;PAR[(l2,k2)][l1]=per_
_rs=collections.defaultdict(dict)
for s in stops:
    q=_rs[s['route_id']].setdefault(s['seq'],[s['node_id'],0])
    q[1]|=s['is_stop']
STOPSEQ={rid:[(seq,v[0]) for seq,v in sorted(d.items()) if v[1]] for rid,d in _rs.items()}
par_rows=[];_par1950=[];_par1950c=[]
# 상대 노선이 정차역을 지나는 순서: 계통마다 하나, 그리고 같은 노선 계통이 이어진 곳(own route_link)을 이어 붙인 것 (계통, 정차역들, 순환, 이어 붙임?, 이어 붙인 계통들)
_PST=collections.defaultdict(list)
for x in stops:
    if x['is_stop']:_PST[(x['route_id'],x['node_id'])].append((lohi(x['valid_from'])[0] or '0000','9999-12-31' if x['valid_to'] in (None,'ongoing') else (lohi(x['valid_to'])[0] or '9999-12-31')))
_RL_=collections.defaultdict(list)
for rid_,r_ in routes.items():_RL_[r_['line']].append(rid_)
_OWNL=collections.defaultdict(list)
for l_ in links:
    if l_['kind'] in ('continue','branch') and l_.get('other_route_id') and routes[l_['route_id']]['line']==l_['other_line_id'] and l_.get('next_stop_node'):
        _OWNL[l_['route_id'],l_['other_route_id']].append(l_)
def _ppaths(p,lo,hi):
    out=[]
    for r_ in sorted(_RL_[p]):
        ps=[n_ for _,n_ in STOPSEQ.get(r_,[])]
        if len(ps)<2:continue
        out.append((r_,ps,bool(routes[r_].get('closed')),False,(r_,)))
        if routes[r_].get('closed'):continue
        for m_ in sorted(_RL_[p]):
            qs=[n_ for _,n_ in STOPSEQ.get(m_,[])]
            if m_==r_ or len(qs)<2 or routes[m_].get('closed'):continue
            for end_,body_ in ((ps[-1],ps),(ps[0],ps[::-1])):
                k_=next((i_ for i_,n_ in enumerate(qs) if _grp(n_)==_grp(end_)),None)
                if k_ is None:continue
                for step_ in (1,-1):
                    if not 0<=k_+step_<len(qs):continue
                    tail_=qs[k_+step_:] if step_>0 else qs[:k_][::-1]
                    if {_grp(n_) for n_ in tail_}&{_grp(n_) for n_ in body_}:continue
                    if any(l_['next_stop_node'] in tail_ and (lohi(l_['valid_from'])[0] or '0000')<hi and lo<('9999' if l_['valid_to'] in (None,'ongoing') else (lohi(l_['valid_to'])[1] or '9999')) for l_ in _OWNL[r_,m_]):
                        out.append((r_,body_+tail_,False,True,(r_,m_)))
    return out
for rid,d in _rs.items():
    line_=routes[rid]['line'];seq=sorted(d);node=[d[x][0] for x in seq]
    st=[i for i,x in enumerate(seq) if d[x][1]]
    runs=[]
    # 칸마다 함께 달린 기간이 다르면 기간을 잘라 그때 이어진 칸끼리 묶는다. 이어진 칸의 기간을 한데 좁히면 남은 기간이 사라졌다
    # (阪急神戸高速線–阪神 高速神戸–新開地은 지금도 함께 쓰는데 新開地–西代와 묶여 2010년에 끝났다, 2026-11-30)
    cells_=collections.defaultdict(list)
    for c_,(i,j) in enumerate(zip(st,st[1:])):
        sub=[PAR.get((line_,frozenset((node[x],node[x+1]))),{}) for x in range(i,j)]
        for p in (set.intersection(*[set(s_) for s_ in sub]) if sub else ()):
            lo=max(s_[p][0] for s_ in sub);hi=min(s_[p][1] for s_ in sub)
            if lo<hi:cells_[p].append((c_,i,j,lo,hi))
    for p,v_ in cells_.items():
        ol_=ONELIC.get(frozenset((line_,p)))
        cut_p=sorted({x_ for z_ in v_ for x_ in z_[3:]}|{x_ for x_ in (ol_ or ()) if any(z_[3]<x_<z_[4] for z_ in v_)})
        spans_=[]
        for d0_,d1_ in zip(cut_p,cut_p[1:]):
            on_=sorted(z_ for z_ in v_ if z_[3]<=d0_ and d1_<=z_[4]);same_=bool(ol_ and ol_[0]<=d0_ and d1_<=ol_[1])
            grp_=[]
            for z_ in on_:
                if grp_ and grp_[-1][0]==z_[0]-1:grp_[-1][0]=z_[0];grp_[-1][2]=z_[2]
                else:grp_.append([z_[0],z_[1],z_[2]])
            for _,a0_,b0_ in grp_:
                prev_=next((u for u in spans_ if (u['a'],u['b'],u['hi'],u['same'])==(a0_,b0_,d0_,same_)),None)
                if prev_:prev_['hi']=d1_
                else:spans_.append(dict(p=p,a=a0_,b=b0_,lo=d0_,hi=d1_,same=same_))
        runs+=spans_
    for u in runs:
        NA_,NB_=node[u['a']],node[u['b']]
        lo_u=u['lo'] or '0000-01-01';hi_u=u['hi'] or '9999-12-31'
        paths_=_ppaths(u['p'],lo_u,hi_u)
        def _has(ps_,x_,y_):return {x_,y_}<=set(ps_) or {_grp(x_),_grp(y_)}<={_grp(n_) for n_ in ps_}
        def _seg_rows(prow,ps,loop,a0_,b0_,own_):
            """경로 ps가 이 계통 a0_~b0_를 함께 달릴 때 기간별 (시작, 끝, (들어오는 다음 역·끝 역), (나가는 다음 역·끝 역))"""
            na,nb=node[a0_],node[b0_]
            # 사업자별로 노드가 나뉜 공용 선로는 상대 계통에서 같은 역 묶음(group)의 노드로 찾는다 (K09)
            if not {na,nb}<=set(ps):
                na=next(n_ for n_ in ps if _grp(n_)==_grp(na));nb=next(n_ for n_ in ps if _grp(n_)==_grp(nb))
            if loop and ps and ps[0]==ps[-1]:ps=ps[:-1]
            # 다음 역·끝 역은 그 기간 상대 계통에 서는 역으로 고른다. 상대 계통 정차가 바뀌는 날마다 토막을 나눈다
            # (井原線 清音 → 伯備線 다음 酒津(1962 폐지) → 倉敷, のと鉄道七尾線 끝 輪島(2001 폐지) → 穴水. 10회차 G1 chubu_2-009·chugoku_shikoku_1-012)
            def _seg(ps_):
                ia,ib=ps_.index(na),ps_.index(nb)
                # 순환 계통은 끝을 지나 반대쪽으로 이어지고, 방면 끝 역은 없다
                dd=(1 if (ib-ia)%len(ps_)==1 else -1) if loop else (1 if ib>ia else -1)
                def nb_(at,step):
                    k2=at+step
                    if loop:return (ps_[k2%len(ps_)],None)
                    return (ps_[k2],ps_[-1] if step>0 else ps_[0]) if 0<=k2<len(ps_) else (None,None)
                return nb_(ia,-dd),nb_(ib,dd)
            cut_=sorted({d_ for n_ in ps for q_ in own_ for f_,u_ in _PST[(q_,n_)] for d_ in (f_,u_) if lo_u<d_<hi_u})
            segs_=[]
            for d0_,d1_ in zip([lo_u]+cut_,cut_+[hi_u]):
                ps_d=[n_ for n_ in ps if n_ in (na,nb) or any(f_<=d0_<u_ for q_ in own_ for f_,u_ in _PST[(q_,n_)])]
                v_=_seg(ps_d)
                if segs_ and segs_[-1][2]==v_:segs_[-1][1]=d1_
                else:segs_.append([d0_,d1_,v_])
            return segs_
        # 상대 노선에서 두 끝 역을 정차역으로 지나는 계통. 바깥으로 이웃한 정차역과 그 방향 끝 역이 들고 나는 줄이 된다
        cand=[x_ for x_ in paths_ if _has(x_[1],NA_,NB_)]
        cand.sort(key=lambda x_:(x_[3],routes[x_[0]].get('role')!='main',not {NA_,NB_}<=set(x_[1]),x_[0]))
        out_=[]
        if cand:
            prow,ps,loop,_,own_=cand[0]
            segs_=_seg_rows(prow,ps,loop,u['a'],u['b'],own_)
            # 상대 계통이 그 역에서 끝나도 같은 노선의 다른 계통으로 이어지면 거기서 합류하거나 끝나는 것이 아니다(目蒲線 田園調布 → 奥沢, 2000년까지)
            for x_ in cand[1:]:
                if not x_[3] or prow not in x_[4]:continue
                more_=_seg_rows(x_[0],x_[1],x_[2],u['a'],u['b'],x_[4])
                if len(segs_)==1 and (segs_[0][2][0][0] is None or segs_[0][2][1][0] is None):
                    segs_=[[d0_,d1_,tuple(segs_[0][2][k_] if segs_[0][2][k_][0] else v_[k_] for k_ in (0,1))] for d0_,d1_,v_ in more_]
            out_.append((prow,u['a'],u['b'],segs_,ps))
        else:out_.append((None,u['a'],u['b'],[[lo_u,hi_u,((None,None),(None,None))]],[]))
        # 병주 칸 안에서 상대의 다른 계통이 갈라져 나가는 곳(神戸高速線 高速神戸의 山陽 元町·三宮). 그 계통이 함께 달리는 칸까지를 토막 하나로 둔다
        known_={_grp(v_[k_][0]) for _,_,_,sg_,_ in out_ for _,_,v_ in sg_ for k_ in (0,1) if v_[k_][0]}
        inrun_={_grp(node[x]) for x in st if u['a']<=x<=u['b']}
        for x_ in paths_:
            idx_=[x for x in st if u['a']<=x<=u['b'] and _grp(node[x]) in {_grp(n_) for n_ in x_[1]}]
            if len(idx_)<2 or x_[2]:continue
            a2_,b2_=idx_[0],idx_[-1]
            if (a2_,b2_)==(u['a'],u['b']) and (not x_[3] or out_[0][0]):continue
            if idx_!=[x for x in st if a2_<=x<=b2_]:continue
            sg_=_seg_rows(x_[0],x_[1],x_[2],a2_,b2_,x_[4])
            nx_={_grp(v_[k_][0]) for _,_,v_ in sg_ for k_ in (0,1) if v_[k_][0] and _grp(v_[k_][0]) not in inrun_}
            if not nx_-known_:continue
            # 토막의 안쪽 끝에서 나가는 것만 그 줄이다. 병주 토막의 바깥 끝은 이미 첫 토막이 그린다
            known_|=nx_
            if out_[0][0] is None and (a2_,b2_)==(u['a'],u['b']):out_[0]=(x_[0],a2_,b2_,sg_,x_[1])
            else:out_.append((x_[0],a2_,b2_,sg_,x_[1]))
        for prow,a3_,b3_,segs_,ps in out_:
            pstop={_grp(n_) for n_ in ps}
            # 뺀 1950 전 토막에 끊김 없이 이어진 첫 토막은 그 병주가 시작한 날부터다. 날짜 모름 화면이 이 시작을 적는다
            # (阪神なんば線 大物 → 阪神本線 1928~, 1936 梅田 지하화로 나뉜 앞 토막을 빼면 「1936~」이 병주 시작처럼 읽혔다. 11회차 F1)
            _c0=None
            for d0_,d1_,(inn,out) in segs_:
                # 1950 전에 끝난 병주 토막은 기록 범위 밖이라 두지 않는다(1950 전에 끝난 연결 행과 같다. 西野田線 1918–1932, 10회차 G1 kinki_3-007)
                # 끝이 기준일과 같은 토막도 기록 범위에 하루도 없다(다른 1950 거르기와 같이 ≤, 9회차 B35)
                if d1_<=FLOOR:
                    _par1950.append((rid,u['p'],d0_,d1_))
                    if _c0 is None:_c0=d0_
                    continue
                if _c0 is not None:_par1950c.append((rid,u['p'],_c0,d0_));d0_=_c0;_c0=None
                par_rows.append((rid,u['p'],prow,seq[a3_],seq[b3_],json.dumps([seq[x] for x in st if a3_<=x<=b3_ and _grp(node[x]) in pstop]),inn[0],inn[1],out[0],out[1],d0_ if d0_!='0000-01-01' else None,d1_ if d1_<'9999' else 'ongoing',int(u['same'])))
# 행 순서를 고정한다. 상대 노선을 모은 집합의 순서가 빌드마다 달라 같은 칸 병주 줄의 바깥·안쪽 자리가 바뀌었다(京成本線 成田 成田線·成田空港線, 2026-11-17)
# 같은 칸이면 먼저 시작한 병주가 앞(안쪽)이다
par_rows.sort(key=lambda r_:(r_[0],r_[3],r_[4],r_[10] or '',r_[1],'' if r_[11]=='ongoing' else r_[11]))
t('route_parallel',['route_id','other_line_id','other_route_id','from_seq','to_seq','stop_seqs','in_next_stop','in_terminal','out_next_stop','out_terminal','valid_from','valid_to','same_licence'],par_rows)
# 면허가 한 회사뿐이던 때, 그 역에서 분모 밖(extra)인 겹친 칸만 있는 노선. 그때 환승·분기에는 분모에 드는 노선만 적는다 (앱 Network.duplicateAt)
_dup=collections.defaultdict(list)
for a_ in attr:
    for pair_,(f_,u_) in ONELIC.items():
        if a_['line_id'] in pair_ and (lohi(a_['valid_from'])[0] or '0000')<u_ and f_<((lohi(a_['valid_to'])[0] or '9999') if a_['valid_to'] not in (None,'ongoing') else '9999'):
            for n_ in (edges[a_['edge_id']]['a'],edges[a_['edge_id']]['b']):_dup[(a_['line_id'],n_,f_,u_)].append(a_['denominator_class'])
_dupr=sorted(k_ for k_,v_ in _dup.items() if set(v_)=={'extra'})
t('line_dup',['line_id','node_id','valid_from','valid_to'],_dupr)
print('같은 면허 겹친 역',len(_dupr))
print('병주 구간',len(par_rows),'1950 전에 끝나 뺀 토막',len(_par1950),'뺀 토막의 시작을 이어받은 첫 토막',len(_par1950c))
# 옛 선로 칸: 계통 안 옛 선로(alt=old)와 옛 선형 계통(route old, 2번안 2026-11-23)의 칸. 계보(옛 칸 → 지금 칸)는 둘 다 같게 잇는다
_isold=lambda e:e.get('alt')=='old' or bool(routes.get(e.get('route_only'),{}).get('old'))
succ={frozenset((e['a'],e['b'])):e['id'] for e in edges.values() if not _isold(e)}
# 이설로 옮긴 역은 옛 노드와 새 노드가 따로다 (moved.json). 옛 선로의 끝을 새 노드로 바꿔 짝을 찾는다
NEWOF={mv['old']:mv['new'] for mv in ovr('moved.json')}
_el=[]
_noold=[e for e in edges.values() if not _isold(e)]
_g=collections.defaultdict(list)
for e in _noold:_g[e['a']].append(e);_g[e['b']].append(e)
def _sp(x,y,line):
    """같은 seed_line의 지금 칸으로 x→y 최단 길 (edge 목록, x 쪽부터)"""
    pq=[(0.0,x)];dist={x:0.0};prev={}
    while pq:
        d_,n_=heapq.heappop(pq)
        if n_==y:break
        if d_>dist[n_]:continue
        for e in _g[n_]:
            if e.get('seed_line')!=line:continue
            m_=other(e,n_);nd=d_+kms.get(e['id'],0)
            if nd<dist.get(m_,1e12):dist[m_]=nd;prev[m_]=(n_,e);heapq.heappush(pq,(nd,m_))
    if y not in prev:return None
    out=[];n_=y
    while n_!=x:n_,e=prev[n_];out.append(e)
    return out[::-1]
_olds=[e for e in edges.values() if _isold(e)]
_oadj=collections.defaultdict(list)
for e in _olds:_oadj[e['a']].append(e);_oadj[e['b']].append(e)
_on=lambda n,l:any(c.get('seed_line')==l for c in _g.get(n,()))   # 그 노선(seed_line)의 지금 선로에 닿는 노드
for e in _olds:
    s_=succ.get(frozenset((NEWOF.get(e['a'],e['a']),NEWOF.get(e['b'],e['b']))))
    if s_:_el.append((e['id'],s_,'relocate'));continue
    # 1:1 짝이 없으면(옛 경로가 다른 역을 지남) 옛 칸 사슬을 지금 선로에 닿는 두 끝(옮긴 역은 새 노드)까지 늘이고, 그 두 끝을 잇는 지금 길에서 km 위치가 같은 칸을 짝으로 둔다.
    # 막다른 옛 칸(仙人峠·立山仮)은 갈라진 역에서 그 계통의 다음 역 쪽 지금 칸이 짝이다
    chain=[e];ends=[]
    for k_ in ('a','b'):
        n_=e[k_];prev_e=e;side=[]
        while not _on(NEWOF.get(n_,n_),e['seed_line']):
            nx=[x for x in _oadj[n_] if x is not prev_e and x.get('route_only')==e.get('route_only')]
            if len(nx)!=1:break
            prev_e=nx[0];side.append(prev_e);n_=other(prev_e,n_)
        ends.append(NEWOF.get(n_,n_));chain=(side[::-1]+chain) if k_=='a' else (chain+side)
    X,Y=ends
    way_=_sp(X,Y,e['seed_line']) if _on(X,e['seed_line']) and _on(Y,e['seed_line']) else None
    if way_:
        tot_o=sum(kms.get(c['id'],0) for c in chain);tot_p=sum(kms.get(c['id'],0) for c in way_)
        pos=0.0
        for c in chain:
            if c is e:break
            pos+=kms.get(c['id'],0)
        mid=(pos+kms.get(e['id'],0)/2)/(tot_o or 1)*tot_p;acc=0.0;hit_e=way_[-1]
        for c in way_:
            acc+=kms.get(c['id'],0)
            if acc>=mid:hit_e=c;break
        _el.append((e['id'],hit_e['id'],'reroute'));continue
    # 막다른 칸: 지금 선로에 닿은 끝에서 계통 순서상 다음 지금 칸
    at=X if _on(X,e['seed_line']) else Y
    # 옛 선형 계통 칸이면 그 계통에는 다음 지금 역이 없다. 같은 노선의 다른 계통(본 계통 먼저)에서 찾는다 (2번안 2026-11-23)
    rid_=e.get('route_only');nx=[]
    _ln=routes.get(rid_,{}).get('line') or e['seed_line']
    for r_ in [rid_]+sorted((q for q,v in routes.items() if v['line']==_ln and q!=rid_),key=lambda q:(routes[q].get('role')!='main',q)):
        rk=route_rank.get(r_,{})
        if at not in rk:continue
        nx=[c for c in _g[at] if c.get('seed_line')==e['seed_line'] and rk.get(other(c,at),-1)>rk.get(at,0)]
        if nx:break
    _el.append((e['id'],nx[0]['id'] if nx else None,'reroute' if nx else 'relocate'))
t('edge_link',['edge_id','successor_edge_id','kind'],_el)
def geo_source(eid):
    g=GEO_ALL.get(eid)
    if not g:return None
    s=g.get('source') or ''
    # 나뉜 역 같은 km 점 칸(split_period)은 두 노드 좌표를 잇는 규칙 직선이다
    return 'osm' if s=='osm' else 'hand' if s=='hand' else 'rule' if s=='split_period' else ('n05' if s.startswith('N05') else 'n02')
# seed_line은 그 칸이 속한 노선이어야 한다. 원본에서는 옛 노선 묶음에 적혔지만 그 노선 소속이던 날이 없는 칸(富山港線 富山駅–奥田中学校前: 2006년 노면 구간으로 새로 놓여
# JR 富山港線이던 적이 없다)은 소속 행(edge_attr)의 노선이 하나면 그 노선으로 낸다 (9회차 DB-17)
def _seed_out(e):
    ls_={a_['line_id'] for a_ in _ATTR_OF[e['id']]}
    return next(iter(ls_)) if e.get('seed_line') not in ls_ and len(ls_)==1 else e.get('seed_line')
t('edge',['id','n','from_node','to_node','seed_line','route_only','geometry_quality','geometry_source'],[(e['id'],int(e['id'][2:]),e['a'],e['b'],_seed_out(e),e.get('route_only'),'precise' if e['id'] in GEO_ALL else 'none',geo_source(e['id'])) for e in edges.values()])
def _life_rows():
    # 기간 경계가 불확실한 날(1953-XX-XX)이면 그 하한을 앞 기간의 시작보다 이르게 두지 않는다. 휴지 1953-06-26 뒤의 재개는 1953-06-26 이후다.
    # 좁힌 경계는 원문도 범위로 다시 써서 원문과 하한·상한이 늘 맞게 한다
    by=collections.defaultdict(list)
    for r in life:
        by[r['edge_id']].append([r['edge_id'],r['valid_from']]+list(lohi(r['valid_from']))+[r['valid_to']]+list(lohi(r['valid_to']))+[r['status'],r['last_service'],r['legal_abolition'],r['close_reason']])
    def narrow(x,i,lo):
        x[i+1]=lo;x[i]=lo if lo==x[i+2] else f'[{lo}..{x[i+2]}]'
    out=[]
    for v in by.values():
        # 사건을 적용한 순서가 시간 순서다 (하한으로 정렬하면 불확실한 경계가 앞뒤를 바꾼다). 이어짐은 좁히기 전 원문으로 본다
        orig=[(x[1],x[4]) for x in v]
        for x in v:
            if x[2] and x[5] and x[5]<x[2]:narrow(x,4,x[2])
        for (a_,b_),(oa,ob) in zip(zip(v,v[1:]),zip(orig,orig[1:])):
            if oa[1]==ob[0] and b_[2] and a_[2] and b_[2]<a_[2]:
                lo_=a_[2];narrow(b_,1,lo_);narrow(a_,4,lo_)
        # 하한·상한은 좁힌 원문에서 t()가 다시 만든다(같은 값)
        out+=[(x[0],x[1],x[4],x[7],x[8],x[9],x[10]) for x in v]
    return out
t('edge_life',['edge_id','valid_from','valid_to','status','last_service','legal_abolition','close_reason'],_life_rows())
# 계절 운행(data/overrides/seasons.json, 5회차 사용자 결정 2026-11-24): 해마다 운행 기간 밖(비시즌)은 그 노선·계통의 칸을 탈 수 없다.
# 운휴와 다른 분류라 edge_life에 섞지 않는다(운휴 뒤 폐지 소급·운휴 괄호가 걸리지 않게). 날짜는 근거가 범위만 주면 EDTF 범위로 낸다(앱은 범위 안의 날을 「아마」로 본다)
_SEA=ovr('seasons.json')['rows']
def _sea_d(y_,v_,lo_=None):
    """월-일(또는 [월-일..월-일]) 또는 YYYY-MM-DD를 y_해 날짜로. 범위면 (lo, hi)"""
    if re.fullmatch(r'\d{4}-\d\d-\d\d',v_):return (v_,v_)
    m_=re.fullmatch(r'\[(\d\d-\d\d)\.\.(\d\d-\d\d)\]',v_)
    a_,b_=(m_.group(1),m_.group(2)) if m_ else (v_,v_)
    return (f'{y_}-{a_}',f'{y_+(1 if b_<a_ else 0)}-{b_}')
def _sea_next(d_):
    return (_dtm.date.fromisoformat(d_)+_dtm.timedelta(days=1)).isoformat()
def _sea_edtf(lo_,hi_):
    return lo_ if lo_==hi_ else f'[{lo_}..{hi_}]'
_SEAOFF=[];_SEARULE=[];_seaskip=0
for x_ in _SEA:
    f0_=x_['from'];t0_=x_.get('to') or f'{int(AS_OF[:4])+2}-01-01'
    on_=[]
    for y_ in range(int(f0_[:4])-1,int(t0_[:4])+1):
        ws_=x_['years'].get(str(y_),x_['on']) if str(y_) in x_['years'] else x_['on']
        if ws_ is None:on_.append(((f'{y_}-01-01',f'{y_}-01-01'),(f'{y_}-12-31',f'{y_}-12-31')));continue
        for s_,e_ in ws_:
            sl_,sh_=_sea_d(y_,s_)
            # 끝(마지막 운행일)은 시작과 같은 해, 월-일이 시작보다 이르면 다음 해다
            if re.fullmatch(r'\d{4}-\d\d-\d\d',e_):el_,eh_=e_,e_
            else:
                m_=re.fullmatch(r'\[(\d\d-\d\d)\.\.(\d\d-\d\d)\]',e_);a_,b_=(m_.group(1),m_.group(2)) if m_ else (e_,e_)
                ya_=y_+(1 if a_<sl_[5:] else 0);yb_=y_+(1 if b_<sl_[5:] else 0)
                el_,eh_=f'{ya_}-{a_}',f'{yb_}-{b_}'
            on_.append(((sl_,sh_),(el_,eh_)))
    on_.sort(key=lambda w_:w_[0][0])
    # 비시즌 = 앞 운행 기간 마지막 날 다음 날부터 다음 운행 기간 시작 전까지. 계절 운행 기간(from~to) 안으로 자른다
    offs_=[]
    for (s1_,e1_),(s2_,e2_) in zip(on_,on_[1:]):
        a_=(_sea_next(e1_[0]),_sea_next(e1_[1]));b_=s2_
        if a_[1]>=b_[0] and a_[0]>=b_[0]:continue
        # 마지막 운행일이 범위라 비시즌 시작의 가장 늦은 날이 다음 운행 시작을 넘으면 그날로 자른다(叡山ケーブル 연말연시 운행, 9회차 DB-09). 시작 상한이 끝보다 늦은 기간은 넓게 읽으면 뒤집힌다
        if a_[1]>b_[0]:a_=(a_[0],b_[0])
        if a_[0]<f0_:a_=(max(a_[0],f0_),max(a_[1],f0_))
        if b_[1]>t0_:b_=(min(b_[0],t0_),min(b_[1],t0_))
        if a_[0]>=b_[1] or b_[0]<=f0_ or a_[1]>=t0_:continue
        offs_.append((_sea_edtf(*a_),_sea_edtf(*b_)))
    rid_=x_.get('route')
    es_=sorted({e['id'] for r_ in ([rid_] if rid_ else [r['id'] for r in routes.values() if r['line']==x_['line']]) for e in route_edges.get(r_) or []})
    # 계통의 한 구간만 계절 운행이면 edges(「노드..노드」)로 그 구간 칸만 고른다(浅野川線 内灘–粟ヶ崎海岸 해수욕철 臨時 구간). 계통 칸 그래프에서 두 노드 사이 길이다 (5회차 2026-11-24)
    if x_.get('edges'):
        g_=collections.defaultdict(list)
        for r_ in ([rid_] if rid_ else [r['id'] for r in routes.values() if r['line']==x_['line']]):
            for e in route_edges.get(r_) or []:g_[e['a']].append((e['b'],e['id']));g_[e['b']].append((e['a'],e['id']))
        sel_=set()
        for sp_ in x_['edges']:
            a_,b_=sp_.split('..');prev_={a_:None};q_=[a_]
            while q_ and b_ not in prev_:
                u_=q_.pop(0)
                for v_,eid_ in g_[u_]:
                    if v_ not in prev_:prev_[v_]=(u_,eid_);q_.append(v_)
            if b_ not in prev_:err('season_edges_no_path',(x_['id'],sp_));continue
            v_=b_
            while prev_[v_]:u_,eid_=prev_[v_];sel_.add(eid_);v_=u_
        es_=sorted(sel_)
    if not es_:err('season_no_edges',x_['id']);continue
    # 그 칸이 영업(open) 중인 기간과 겹치는 비시즌만 낸다. 재해 운휴 중의 겨울 운휴는 운휴 행이 이미 막고 있다 (黒部峡谷鉄道 2024~, 9-2회차 사용자 결정 3-12, 2026-12-04)
    for e_ in es_:
        open_=[(lohi(r_['valid_from'])[0] or '0000',lohi(r_['valid_to'])[1] or '9999-12-31') for r_ in life if r_['edge_id']==e_ and r_.get('status')=='open']
        for a_,b_ in offs_:
            if not any(f_<lohi(b_)[1] and lohi(a_)[0]<t_ for f_,t_ in open_):_seaskip+=1;continue
            _SEAOFF.append((x_['line'],rid_,e_,a_,b_))
    _SEARULE.append((x_['line'],rid_,x_['typical'][0],x_['typical'][1],x_.get('source')))
t('season_off',['line_id','route_id','edge_id','valid_from','valid_to'],_SEAOFF)
# 한 노선에 계절 운행 행이 여럿이면(시기별 행) 같은 대표 기간 행이 겹친다. 같은 행은 하나만 둔다 (9회차 DB-17)
t('season_rule',['line_id','route_id','from_month','to_month','source'],list(dict.fromkeys(_SEARULE)))
print('계절 운행 비시즌 행',len(_SEAOFF),'노선',len(_SEARULE),'운휴 중이라 내지 않음',_seaskip)
t('edge_km',['edge_id','km','m'],[(k,v,int(dround(v*1000,0))) for k,v in kms.items()])
t('edge_km_era',['edge_id','line_id','km','m'],[(e_,l_,int(dround(v*1000,0))/1000,int(dround(v*1000,0))) for (l_,e_),v in sorted(ERA.items())])
t('edge_attr',['edge_id','line_id','operator_id','lineage_id','carryover_group','denominator_class','valid_from','valid_to'],[(a['edge_id'],a['line_id'],a['operator_id'],a['lineage_id'],a['carryover_group'],a['denominator_class'],a['valid_from'],a['valid_to']) for a in attr])
# 승계 켬일 때만 보이는 국철 시대 폐역과 구선로 (DESIGN §2.8 E, 사용자 결정 2026-11-06).
# 국철·JR에서 다른 사업자로 넘어간 구간의 뒤 계통에, 이관 전에 끝난 앞 계통의 같은 노선 구선로 분기와 정차를 옮겨 둔다. 고를 수 있는지는 날짜가 정한다
_jr={o for (o,) in db.execute("select id from operator order by id") if is_jr(o)}
_rl=dict(db.execute("select id,line_id from route order by id"))
_re=collections.defaultdict(set)
for _r,_e in db.execute("select route_id,edge_id from route_edge order by route_id,seq"):_re[_e].add(_r)
_ea=collections.defaultdict(list)
for _x in db.execute("select edge_id,line_id,operator_id,lineage_id,valid_from_lo,valid_to_lo from edge_attr order by edge_id,valid_from_lo,line_id,operator_id,valid_to_lo"):_ea[_x[0]].append(_x)
_pairs={}
for _e,_xs in _ea.items():
    for _x in _xs:
        if _x[2] in _jr:continue
        for _y in _xs:
            if _y[2] not in _jr or _y[3]!=_x[3] or (_y[5] or '')>(_x[4] or ''):continue
            for _r2 in _re[_e]:
                if _rl[_r2]!=_x[1]:continue
                for _r1 in _re[_e]:
                    if _rl[_r1]==_y[1]:_pairs[(_r2,_r1)]=min(_pairs.get((_r2,_r1),'9999'),_x[4] or '9999')
_rs=collections.defaultdict(dict)
for _r,_s,_n,_st,_f,_t in db.execute("select route_id,seq,node_id,is_stop,valid_from,valid_to from route_stop order by route_id,seq"):_rs[_r][_n]=(_s,_st,_f,_t)
# 계통의 마지막 정차일. 이관일 전에 끝난 계통만 구선로다 (지금도 다니는 JR 계통은 옮기지 않는다)
_rend=collections.defaultdict(str)
for _r,_t in db.execute("select route_id,max(coalesce(valid_to_hi,'9999-12-31')) from route_stop group by 1"):_rend[_r]=_t
_cl=[];_cs=[]
for (_r2,_r1),_day in sorted(_pairs.items()):
    _seq1={v[0]:n for n,v in _rs[_r1].items()}
    for _n,(_s1,_st1,_f1,_t1) in _rs[_r1].items():
        if _st1 and _t1 not in (None,'ongoing') and (lohi(_t1)[1] or '')<=_day and _n in _rs[_r2] and not _rs[_r2][_n][1]:_cs.append((_r2,_rs[_r2][_n][0],_n,_f1,_t1))
    # 같은 노선의 구선로 계통만 옮긴다. 본선끼리의 이음은 3섹 계통에 이미 있다
    for _l in [l for l in links if l['route_id']==_r1 and l['kind'] in ('branch','continue') and l['other_line_id']==_rl[_r1] and l['other_route_id'] and routes[l['other_route_id']].get('role')!='main' and _rend[l['other_route_id']]<=_day]:
        _n=_seq1.get(_l['seq'])
        if not _n or _n not in _rs[_r2] or _l['valid_to'] in (None,'ongoing') or (lohi(_l['valid_to'])[1] or '')>_day:continue
        _cl.append((_r2,_rs[_r2][_n][0],_l['other_line_id'],_l['other_route_id'],_l['kind'],_l['side'],_l['at_edge'],_l['other_node'],_l['next_stop_node'],_l['terminal_node'],_l['flow'],_l['flow_source'],_l['valid_from'],_l['valid_to']))
# 끝 날짜는 다른 표와 같이 「그날부터 없음」(마지막 운행 다음 날)으로 낸다. 원본(bus_through.json)의 until은 마지막 운행일이다 (9회차 DB-20: 이 표만 포함 끝이었음. 앱은 이 표의 line_id만 읽는다)
def _bus_until(v_):
    return 'ongoing' if not v_ else (_sea_next(v_) if re.fullmatch(r'\d{4}-\d\d-\d\d',v_) else v_)
t('bus_section',['line_id','pattern','seq','stop_ja','valid_from','valid_to'],[(b_['line'],p_['name'],i_,n_,p_.get('since'),_bus_until(p_.get('until'))) for b_ in BUS for p_ in b_['patterns'] for i_,n_ in enumerate(p_['stops'])])
db.executemany('insert into line values (?,?,?)',[(b_['line'],'bus',None) for b_ in BUS])
t('route_link_carryover',['route_id','seq','other_line_id','other_route_id','kind','side','at_edge','other_node','next_stop_node','terminal_node','flow','flow_source','valid_from','valid_to'],_cl)
# 정차 기간 사이 서지 않은 때 (stop_dates의 여러 기간). valid_from은 앞 기간의 끝(그날부터 서지 않음), valid_to는 다음 기간의 시작
t('route_stop_gap',['route_id','seq','node_id','valid_from','valid_to'],[(s['route_id'],s['seq'],s['node_id'],a_,b_) for s,a_,b_ in stop_gaps if s['is_stop']])
t('route_stop_carryover',['route_id','seq','node_id','valid_from','valid_to'],_cs)
print('승계 켬 국철 시대 구선로',len(_cl),'폐역',len(_cs))
# 한 방향 운행 칸과 한 방향 정차 (DESIGN §8 한 방향 운행·한 방향 정차, 사용자 결정 2026-11-12)
# one_way.json의 path는 운행 순서의 역이다. 이웃한 두 역 사이의 그 계통 칸(숨은 노드를 거쳐도)을 모두 그 방향으로만 지나게 한다
def _route_between(rid,a,b,across=False):
    g_=collections.defaultdict(list)
    for e in route_edges.get(rid,[]):g_[e['a']].append((e['b'],e));g_[e['b']].append((e['a'],e))
    stops_={x['node_id'] for x in by_route.get(rid,[]) if x['is_stop']}-{a,b} if not across else ()
    prev={a:None};q=collections.deque([a])
    while q:
        n_=q.popleft()
        if n_==b:break
        for m_,e in g_[n_]:
            if m_ in prev or (m_ in stops_):continue
            prev[m_]=(n_,e);q.append(m_)
    if b not in prev:return None
    out=[];n_=b
    while prev[n_]:
        f_,e=prev[n_];out.append((f_,n_,e['id']));n_=f_
    return out[::-1]
_ow=[]
for o_ in ovr('one_way.json'):
    if o_['route'] not in route_edges:err('one_way_route',{'route':o_['route']});continue
    for a_,b_ in zip(o_['path'],o_['path'][1:]):
        hops_=_route_between(o_['route'],a_,b_)
        if not hops_:err('one_way_edge',{'route':o_['route'],'from':a_,'to':b_});continue
        for f_,t_,e_ in hops_:
            # 칸이 있던 때로 자른다. 한 바퀴가 통째로 없어진 노선(万博 모노레일 1970-09-14)은 표에 끝을 적지 않아도 된다
            v_=[r9 for r9 in life if r9['edge_id']==e_];b0_=min((r9['valid_from'] for r9 in v_),key=lambda x:lohi(x)[0] or '');b1_=max((r9['valid_to'] for r9 in v_),key=lambda x:lohi(x)[1] or '9999-12-31')
            c0_,c1_=clip_period(o_['from'],o_.get('to') or 'ongoing',b0_,b1_)
            if (lohi(c0_)[0] or '')>=(lohi(c1_)[1] or '9999-12-31'):err('one_way_never',{'route':o_['route'],'edge':e_});continue
            _ow.append((o_['route'],e_,f_,t_,c0_,c1_))
t('edge_one_way',['route_id','edge_id','from_node','to_node','valid_from','valid_to'],_ow)
# 노선 종류와 다른 종류로 달리는 칸 (data/overrides/edge_type.json). 노면전차 노선의 鉄道 구간을 15 km/h로 재면 먼 길로 돌아간다(福武線 スポーツ公園 → 福井駅)
_et={}
for o_ in ovr('edge_type.json'):
    hops_=_route_between(o_['route'],o_['from'],o_['to'],across=True) if o_['route'] in route_edges else None
    if not hops_ or o_['type'] not in ('rail','subway','tram','cable') or o_['type']==lines[routes[o_['route']]['line']]['type']:err('edge_type_row',{'route':o_['route'],'from':o_['from'],'to':o_['to'],'type':o_['type']});continue
    for _,_,e_ in hops_:_et[e_]=o_['type']
t('edge_type',['edge_id','type'],sorted(_et.items()))
_sd=[]
for s_ in ovr('stop_direction.json'):
    if not any(x['node_id']==s_['node'] and x['is_stop'] for x in by_route.get(s_['route'],[])):err('stop_direction_stop',{'route':s_['route'],'node':s_['node']});continue
    if s_['direction'] not in ('seq_up','seq_down'):err('stop_direction_dir',{'route':s_['route'],'node':s_['node']});continue
    if s_.get('use') not in (None,'alight','board'):err('stop_direction_use',{'route':s_['route'],'node':s_['node']});continue
    _sd.append((s_['route'],s_['node'],s_['direction'],s_.get('label'),s_.get('use'),s_['from'],s_.get('to') or 'ongoing'))
t('stop_direction',['route_id','node_id','direction','label','use','valid_from','valid_to'],_sd)
print('한 방향 칸',len(_ow),'한 방향 정차',len(_sd))
def arch_route(a):
    """이웃 역이 있는 계통에 건다"""
    for x in (a.get('after'),a.get('before')):
        if x and any(s['node_id']==x for s in by_route.get(a.get('route'),[])):return a.get('route')
    # 이웃 역 둘을 다 가진 계통이 먼저다. 한쪽 역만 가진 지선(伊勢崎線 押上–曳舟의 曳舟)에 걸면 앞 역이 그 계통에 없다
    want={a.get('after'),a.get('before')}-{None}
    cand=[rid for rid,L in by_route.items() if routes[rid]['line']==a.get('line') and want&{s['node_id'] for s in L}]
    if cand:return max(cand,key=lambda rid:(len(want&{s['node_id'] for s in by_route[rid]}),routes[rid].get('role')=='main'))
    return a.get('route')
# 운행 계통의 판. 역 이름을 그 판 경로의 노드로 바꾸는 규칙은 tools/compile/service_nodes.py에 있다(연결 행의 방면도 같은 규칙으로 읽는다)
from compile.service_nodes import service_nodes
_svn=service_nodes(names,aliases,nodes,routes,by_route,err,TODAY)
_sv_name,_sv_over,_sv_pick,_sv_rows,_sv_grp=_svn.name,_svn.over,_svn.pick,_svn.rows,_svn.grp
def _sv_resolve(s_,ei_,ed_):
    """이름으로 적힌 판을 노드로 바꾼다. 경로(부분별 역 순서)도 돌려준다"""
    lo_,hi_=lohi(ed_['valid'][0])[0] or '0000-01-01',lohi(ed_['valid'][1] or 'ongoing')[1]
    parts_=[];path=[]
    for p_ in ed_['parts']:
        rid=p_.get('route');extra=[]
        if rid not in routes:err('service_route_missing',(s_['id'],ed_['valid'],rid));continue
        line=routes[rid]['line'];R=_sv_rows(rid)
        if 'a' in p_:
            ends=[]
            for k_ in ('a','b'):
                got=_sv_pick(s_['id'],ed_,'parts',p_[k_],[(n_,rs_,line) for n_,rs_,_ in R],lo_,hi_)
                if len({_sv_grp(g[0]) for g in got})>1:err('service_name_ambiguous',(s_['id'],ed_['valid'],'parts',p_[k_],sorted({g[0] for g in got})))
                ends.append(got[0][0] if got else None)
            if None in ends:continue
            q_={'route':rid,'from':ends[0],'to':ends[1]}
        else:q_=dict(p_)
        # 옛 선형 계통(같은 노선, 두 끝이 이 계통 위, 가운데 역은 이 계통 밖)이 판 기간에 열려 있었으면 그날의 길은 그 계통을 지난다.
        # 부분을 그 계통 앞·옛 선형·뒤로 나눈다 (常磐線 駒ヶ嶺–浜吉田 옛 선로 시절의 운행 계통, 옛 선로 별도 계통 2번안 2026-11-23)
        seqs={n_:sq_ for n_,_,sq_ in R}
        if 'from' in q_ and q_['from'] in seqs and q_['to'] in seqs and not routes[rid].get('closed'):
            i_,j_=seqs[q_['from']],seqs[q_['to']];lo_s,hi_s=min(i_,j_),max(i_,j_)
            cut=[]
            for o_,ov_ in routes.items():
                if o_==rid or ov_['line']!=line or ov_.get('role')!='branch':continue
                Ro=_sv_rows(o_)
                # 이 계통 밖 역이 한 토막으로 이어지고, 그 앞뒤 역(붙는 곳)은 이 계통 위다. 붙는 곳 바깥의 앞머리 행(相馬)은 본 계통과 같은 역이다
                off=[k for k,(n_,_,_) in enumerate(Ro) if n_ not in seqs]
                if not off or off[-1]-off[0]+1!=len(off) or off[0]==0 or off[-1]==len(Ro)-1:continue
                Ro=Ro[off[0]-1:off[-1]+2]
                mid=[(n_,rs_) for n_,rs_,_ in Ro[1:-1]]
                fa,fb=sorted((seqs[Ro[0][0]],seqs[Ro[-1][0]]))
                if not (lo_s<=fa<fb<=hi_s):continue
                # 옛 선형 가운데 역이 판 기간에 섰어야 한다
                if not any(_sv_over(x['valid_from'],x['valid_to'],lo_,hi_,False) for _,rs_ in mid for x in rs_):continue
                fwd=seqs[Ro[0][0]]<seqs[Ro[-1][0]]
                # 판 기간 내내 본 계통 쪽 구간(가운데 역)이 없으면 그 판의 길은 옛 선형이다: 부분을 나눈다.
                # 본 계통 쪽에 가운데 역이 없거나(中央本線 田立) 판이 이설을 걸치면(嵯峨野線 1988~) 나누지 않고 이름 찾기 경로에만 옛 역을 넣는다.
                # 같은 때 함께 있는 병행 지선(東北本線 尾久 경유)은 본 계통 가운데 역이 판 기간에 서서 나누지 않고, 그 역 이름이 판에 있으면 경로에만 들어간다
                own=[rs_ for n_,rs_,sq_ in R if fa<sq_<fb]
                if own and not any(_sv_over(x['valid_from'],x['valid_to'],lo_,hi_,False) for rs_ in own for x in rs_):
                    cut.append((fa,fb,o_,Ro[0][0] if fwd else Ro[-1][0],Ro[-1][0] if fwd else Ro[0][0]))
                else:extra.append((Ro[0][0],Ro[-1][0],mid))
            if cut:
                cut.sort();rev=i_>j_;pieces=[];at=lo_s
                node_at={sq_:n_ for n_,_,sq_ in R}
                for fa,fb,o_,na,nb in cut:
                    if fa<at:continue
                    if fa>at:pieces.append((rid,node_at[at],na))
                    pieces.append((o_,na,nb));at=fb
                if at<hi_s:pieces.append((rid,node_at[at],node_at[hi_s]))
                if rev:pieces=[(r_,b_,a_) for r_,a_,b_ in pieces[::-1]]
                for r_,a_,b_ in pieces:
                    Rr=_sv_rows(r_);sq={n_:x for n_,_,x in Rr}
                    parts_.append({'route':r_,'from':a_,'to':b_})
                    seg=[(n_,rs_) for n_,rs_,x in Rr if min(sq[a_],sq[b_])<=x<=max(sq[a_],sq[b_])]
                    if sq[a_]>sq[b_]:seg=seg[::-1]
                    if path and seg and path[-1][0]==seg[0][0]:seg=seg[1:]
                    path+=[(n_,rs_,routes[r_]['line']) for n_,rs_ in seg]
                continue
        parts_.append(q_)
        if routes[rid].get('closed') or q_['from'] not in seqs or q_['to'] not in seqs:seg=[(n_,rs_) for n_,rs_,_ in R]
        else:
            i_,j_=seqs[q_['from']],seqs[q_['to']]
            seg=[(n_,rs_) for n_,rs_,sq_ in R if min(i_,j_)<=sq_<=max(i_,j_)]
            if i_>j_:seg=seg[::-1]
            # 나누지 않은 옛 선형의 가운데 역은 붙는 곳 뒤(진행 방향)에 끼운다. 판 이름 찾기 순서가 맞도록
            for na_,nb_,mid_ in extra:
                ks=[k for k,(n_,_) in enumerate(seg) if n_ in (na_,nb_)]
                if len(ks)!=2:continue
                ins=mid_ if seg[ks[0]][0]==na_ else mid_[::-1]
                seg=seg[:ks[0]+1]+list(ins)+seg[ks[0]+1:]
        path+=[(n_,rs_,line) for n_,rs_ in seg]
    stops_=ed_.get('stops')
    if ed_.get('stops_ja') is not None:
        stops_=[];cur=0
        names_=ed_['stops_ja']
        for k_,nm_ in enumerate(names_):
            got=_sv_pick(s_['id'],ed_,'stops',nm_,path,lo_,hi_)
            best={g[0] for g in got}
            if not best:continue
            # 경로 순서로 앞 정차역 뒤에서 찾는다. 다음 정차역 이름이 나오기 전에 서로 다른 노드가 둘 이상이면 못 가린 것이다
            nxt={r[0] for r in _sv_name.get(names_[k_+1],[])} if k_+1<len(names_) else set()
            end=next((i_ for i_ in range(cur,len(path)) if path[i_][0] in nxt and path[i_][0] not in best),len(path))
            win=[i_ for i_ in range(cur,end) if path[i_][0] in best]
            if len({_sv_grp(path[i_][0]) for i_ in win})>1:err('service_name_ambiguous',(s_['id'],ed_['valid'],'stops',nm_,sorted({path[i_][0] for i_ in win})))
            at=win[0] if win else next((i_ for i_ in range(cur,len(path)) if path[i_][0] in best),None)
            if at is None:at=next((i_ for i_ in range(len(path)) if path[i_][0] in best),None)
            if at is None:continue
            stops_.append(path[at][0]);cur=at+1
    on_={n_ for n_,_,_ in path}
    # 판의 정차 목록은 이름마다 노드 하나만 고른 것이다. 같은 역의 다른 노드(이전 쌍 moved.json의 옛·새 자리, 같은 역 묶음)가 판 기간에 이 판의 계통에 서면
    # 그 노드도 정차다. 앱은 판의 정차 집합에 없는 노드를 「서지 않음」으로 그리므로, 이전 전(뒤) 날짜에 그 역이 통과로 나오던 꼴이다 (9회차 DB-02: 総武緩行 千葉 1963 이전 전)
    if stops_:
        rows_=[]
        for q_ in parts_:rows_+=[(n_,rs_) for n_,rs_,_ in _sv_rows(q_['route'])]
        # path에는 이름을 찾으려고만 넣은 옛 선형 역(extra)도 있다. 그 역은 이 판의 계통에 없으니 보태지 않는다 (伯備線 댐 수몰 전의 比羽가 1970년 뒤 판에 들던 것)
        out_=[];seen_=set()
        for n_ in stops_:
            if n_ in seen_:continue
            out_.append(n_);seen_.add(n_)
            for m_,rs_ in rows_:
                if m_ in seen_ or not _sv_same(n_,m_):continue
                if any(x.get('is_stop') and _sv_over(x['valid_from'],x['valid_to'],lo_,hi_,False) for x in rs_):out_.append(m_);seen_.add(m_);on_.add(m_)
        stops_=out_
    return parts_,on_,stops_
# 같은 역의 노드: 같은 역 묶음이거나 이전 쌍으로 이어진 노드(묶음을 달리 둔 이전 쌍 포함)
_SVMV={}
def _sv_mv(n_):
    while _SVMV.get(n_,n_)!=n_:n_=_SVMV[n_]
    return n_
for p_ in MOVEDPAIR:
    a_,b_=sorted(p_);_SVMV[_sv_mv(a_)]=_sv_mv(b_)
def _sv_same(a_,b_):
    return a_!=b_ and (_sv_grp(a_)==_sv_grp(b_) or _sv_mv(a_)==_sv_mv(b_))
_sv_at={(x_['route_id'],x_['seq']):x_['node_id'] for x_ in stops}
def _sv_linked(p0_,p1_,lo_,hi_):
    """앞 부분의 끝 노드에서 뒤 부분의 첫 노드로 곧장 넘어가는 선로 연결 행이 판 기간과 겹치는가"""
    return any(l_['route_id']==p0_['route'] and l_['kind'] in ('continue','branch') and l_['other_line_id']==routes[p1_['route']]['line']
               and l_.get('other_node')==p1_['from'] and _sv_at.get((l_['route_id'],l_['seq']))==p0_['to'] and _sv_over(l_['valid_from'],l_['valid_to'],lo_,hi_,False) for l_ in links)
_sv_ed=[];_sv_part=[];_sv_stop=[]
for s_ in services:
    for e0_,e1_ in zip(s_['editions'],s_['editions'][1:]):
        if (lohi(e1_['valid'][0])[0] or '')<(lohi(e0_['valid'][1] or 'ongoing')[0] or ''):err('service_edition_overlap',(s_['id'],e0_['valid'],e1_['valid']))
    for ei_,ed_ in enumerate(s_['editions']):
        if ed_.get('direction') not in (None,'both','forward'):err('service_direction',(s_['id'],ed_.get('valid'),ed_['direction']))
        f_,to_=ed_.get('valid') or [None,'ongoing']
        ed_['valid']=[f_,to_ or 'ongoing']
        _sv_ed.append((s_['id'],ei_,f_,to_ or 'ongoing',int(ed_.get('stops') is None and ed_.get('stops_ja') is None),ed_.get('direction') or 'both'))
        parts_,on_,stops_=_sv_resolve(s_,ei_,ed_)
        for i_,p_ in enumerate(parts_):_sv_part.append((s_['id'],ei_,i_,p_.get('route'),p_.get('from'),p_.get('to')))
        # 부분이 이어지지 않으면 한 줄로 그릴 수 없다. 같은 역 묶음이거나, 판 기간에 두 노드를 잇는 선로 연결 행(이어짐·분기)이 있어야 한다
        # (伊予鉄 6号線: 城南線 西堀端에서 本町線 本町一丁目으로 곧장 들어간다)
        for p0_,p1_ in zip(parts_,parts_[1:]):
            if _sv_grp(p0_['to'])!=_sv_grp(p1_['from']) and not _sv_linked(p0_,p1_,lohi(f_)[0] or '0000-01-01',lohi(to_ or 'ongoing')[1]):err('service_part_gap',(s_['id'],ed_['valid'],p0_['route'],p0_['to'],p1_['route'],p1_['from']))
        # 고리는 판의 성질이다(名城線은 2004년까지 한 줄). 정의의 판마다 closed를 적고 두 끝과 맞춘다: 참은 고리로 도는 판, 거짓은 두 끝이 같지만
        # 갔다가 되돌아오는 판(富山 6系統). 끝나는 역이 떠난 역과 다른 고리, 두 끝이 같은데 어느 쪽인지 적지 않은 판은 빌드를 멈춘다
        if parts_:
            ring_=_sv_grp(parts_[0]['from'])==_sv_grp(parts_[-1]['to'])
            if ed_.get('closed') and not ring_:err('service_loop_open',(s_['id'],ed_['valid'],parts_[0]['from'],parts_[-1]['to']))
            if ring_ and ed_.get('closed') is None:err('service_loop_unsaid',(s_['id'],ed_['valid'],parts_[0]['from']))
            if not ring_ and ed_.get('closed') is False:err('service_loop_open',(s_['id'],ed_['valid'],'되돌아오는 판인데 두 끝이 다름'))
        q_=0
        for n_ in stops_ or []:
            if n_ not in on_:
                if (s_['id'],ei_,n_) not in _svc_split_extra:err('service_stop_off_path',(s_['id'],f_,n_))
                continue
            _sv_stop.append((s_['id'],ei_,q_,n_));q_+=1
    # 앱은 두 끝이 같은 판을 service.closed로만 고리와 되돌이로 가린다. 한 계통에 둘이 섞이면 적을 수 없다
    if len({bool(e_['closed']) for e_ in s_['editions'] if e_.get('closed') is not None})>1:err('service_loop_mixed',(s_['id'],[e_.get('closed') for e_ in s_['editions']]))
# service의 기간은 첫 판의 시작부터 마지막 판의 끝까지다. 판별 기간은 service_edition에 있다. closed는 고리로 도는 판이 하나라도 있다는 뜻(파생)
t('service',['id','closed','valid_from','valid_to'],[(s['id'],int(any(e_.get('closed') for e_ in s['editions'])),(s['editions'][0].get('valid') or [None])[0] if s['editions'] else None,((s['editions'][-1].get('valid') or [None,None])[1] or 'ongoing') if s['editions'] else 'ongoing') for s in services])
# all_stops=1이면 정차역을 적지 않은 판이라 경로의 모든 역에 선다. direction은 forward면 부분을 적은 차례로만 달리는 판(伊予鉄 1·2号線처럼 도는 쪽마다 번호가 다른 계통), 적지 않으면 두 방향(both)이다
t('service_edition',['service_id','edition','valid_from','valid_to','all_stops','direction'],_sv_ed)
t('service_part',['service_id','edition','seq','route_id','from_node','to_node'],_sv_part)
t('service_stop',['service_id','edition','seq','node_id'],_sv_stop)
# legal_abolition: 휴지로 끝난 열람 전용의 법적 폐지일(closed는 휴지 시작, 결정 128). 앱은 아직 읽지 않는다
# archive_line_id·seq: 열람 전용 노선(기록 노선이 없는 옛 노선)에 단 역. 계통이 없어 route_id는 비고, 그 열람 전용 노선의 역 순서(seq)와
# 앞뒤 역(after·before: 노드나 같은 노선의 다른 열람 전용 역)을 둔다 (宮の陣–日吉町, 결정 133). 앱은 seq로 줄을 세우고 archive_line_id는 아직 읽지 않는다
# 열람 전용 역은 그 역이 닫힌 날 그 자리를 맡던 노선(시대 노선)의 계통에 단다 (3회차 chubu_1-016, 9회차 S). 국철·JR 시대에 닫힌 역이 이관 뒤 노선
# (ハピラインふくい線 越前下関 1938–1940 → 北陸本線)에만 붙어 있으면, 앞뒤 역에 닿는 그 계통 칸의 그날 소속 노선을 보고 그 노선에서 앞뒤 역을 함께 가진 계통으로 옮긴다.
# km는 옮긴 계통의 축으로 바꾼다(앞 역 km 차를 그대로 더함). 닫힌 날을 모르거나 그날 소속이 같은 노선이면 그대로 둔다
_ERA_ARCH=[]
_skm=collections.defaultdict(dict)
for s in stops:
    if s['km_cum'] is not None:_skm[s['route_id']].setdefault(s['node_id'],s['km_cum'])
for a in archive:
    if a.get('kind')!='stop' or a.get('archive_line') or not a.get('route') or a['route'] not in routes:continue
    d_=lohi(a.get('closed') or '')[0] if a.get('closed') else None
    if not d_:continue
    # 닫히기 전날 그 자리
    nb_=[x for x in (a.get('after'),a.get('before')) if x and x in nodes]
    if not nb_:continue
    es_=[e for e in route_edges.get(a['route'],[]) if e['a'] in nb_ or e['b'] in nb_]
    ls_={b['line_id'] for e in es_ for b in _ATTR_OF.get(e['id'],[]) if (lohi(b['valid_from'])[0] or '0000')<d_<=(lohi(b['valid_to'])[1] if b['valid_to'] not in (None,'ongoing') else '9999-12-31')}
    if not ls_ or a['line'] in ls_ or len(ls_)!=1:continue
    l2_=next(iter(ls_))
    cand_=[q for q,r_ in routes.items() if r_['line']==l2_ and all(x in _skm[q] for x in nb_)]
    if not cand_:continue
    q_=max(cand_,key=lambda q:routes[q].get('role')=='main')
    km2_=a.get('km')
    if km2_ is not None:
        R0_,Q0_=_skm[a['route']],_skm[q_]
        ref_=next((x for x in nb_ if x in R0_ and x in Q0_),None)
        if ref_ is None:km2_=None
        else:
            # 두 계통의 km 방향(앞뒤 역이 둘 다 있으면 그 차의 부호로 맞춘다)
            sg_=1
            if len(nb_)==2 and all(x in R0_ and x in Q0_ for x in nb_):
                dr_=R0_[nb_[1]]-R0_[nb_[0]];dq_=Q0_[nb_[1]]-Q0_[nb_[0]]
                sg_=1 if dr_*dq_>=0 else -1
            km2_=dround(Q0_[ref_]+(km2_-R0_[ref_])*sg_)
    _ERA_ARCH.append((a['id'],a['route'],q_,a.get('km'),km2_))
    a.update(line=l2_,route=q_,km=km2_)
WARN['archive_era_route']=_ERA_ARCH
print('열람 전용 역을 시대 노선 계통으로',len(_ERA_ARCH),_ERA_ARCH[:8])
_archl={a['id'] for a in archive if a.get('kind')=='line'}
for a in archive:
    if a.get('kind')=='stop' and a.get('archive_line') and a['archive_line'] not in _archl:err('archive_stop_line_unknown',(a['id'],a['archive_line']))
# 같은 계통·같은 이름·같은 km의 열람 전용 역은 한 역이다(N05·위키 두 원천이 같은 역을 따로 낸 꼴: 竹鼻線 東須賀·門間, 各務原線 安良田). 먼저 나온 행을 남기고 나머지는 빼며 옛 ID는 id_redirect로 잇는다 (3회차 chubu_3-02·chubu_2-23⑤, 8회차 W1b)
_anm={x['id']:x['text'] for x in names if x['entity_type']=='archive' and x['lang']=='ja' and not x.get('line') and not x.get('valid_from') and not x.get('valid_to')}
_akeep={};_adrop={}
for a in archive:
    if a.get('kind')!='stop' or a.get('archive_line'):continue
    k_=(arch_route(a),_anm.get(a['id']),a.get('km'))
    if not k_[0] or not k_[1] or k_[2] is None:continue
    if k_ in _akeep:
        b_=_akeep[k_];_adrop[a['id']]=b_['id']
        for f_ in ('opened','closed','legal_abolition','source'):
            if not b_.get(f_) and a.get(f_):b_[f_]=a[f_]
    else:_akeep[k_]=a
archive=[a for a in archive if a['id'] not in _adrop]
names=[x for x in names if not (x['entity_type']=='archive' and x['id'] in _adrop)]
_wt_c1_overrides.names=names  # 구획 1(c1_overrides)의 함수가 이 이름을 나중에 읽는다
ARCH_REDIRECT=sorted(_adrop.items())
WARN['archive_stop_dup']=ARCH_REDIRECT
print('같은 열람 전용 역 합침',len(ARCH_REDIRECT))
# archive_stop.seq는 두 뜻이다. 둘은 route_id가 있는지로 갈려 섞이지 않는다 (DESIGN §4.5 표).
#  ① 열람 전용 노선의 역(archive_line_id 있음, route_id 없음): 그 열람 전용 노선 안의 역 순서. 손 표(archive_fix seq) 값 그대로다.
#  ② 계통 위 열람 전용 역(route_id 있음): 그 계통 진행 방향의 순번(1부터, 계통마다 따로). 앱은 같은 자리(두 정차 사이·첫 역 앞·끝 역 뒤)의 역을 이 순서로 놓는다.
#     자리는 앞 역(after)의 계통 순번 뒤, 앞 역이 계통에 없으면 뒤 역(before) 앞, 앞뒤가 다른 열람 전용 역이면 그 역 자리, 둘 다 없으면 km로 찾는다(앱 _place와 같다).
#     같은 자리 안에서는 1순위 둘 다 km가 있으면 km, 2순위 같은 노선 노선도의 행 순서(gen_extra wiki_row, 앞 역 쪽이 작다), 앞뒤가 서로를 가리키면 그 순서, 그 밖은 지금 행 순서(안정)다
#     (2026-11-17 志度線 瓦町 앞 公園前·中野町·藤塚·東田町이 위키 행·손 행 따로 쌓여 노선도와 다른 순서로 보이던 것)
def _aseq_cmp(x,y):
    if x.get('before')==y['id'] or y.get('after')==x['id']:return -1
    if y.get('before')==x['id'] or x.get('after')==y['id']:return 1
    if x.get('km') is not None and y.get('km') is not None and x['km']!=y['km']:return -1 if x['km']<y['km'] else 1
    wx,wy=x.get('wiki_row'),y.get('wiki_row')
    if wx and wy and wx[0]==wy[0] and wx[1]!=wy[1]:return -1 if wx[1]<wy[1] else 1
    return 0
_abyr=collections.defaultdict(list)
for a in archive:
    if a.get('kind')=='stop' and not a.get('archive_line') and arch_route(a):_abyr[arch_route(a)].append(a)
_ASEQ_CONFLICT=[]
for rid_,L_ in _abyr.items():
    R_=list(by_route.get(rid_,[]))
    _last={x['node_id']:i for i,x in enumerate(R_)};_first={}
    for i,x in enumerate(R_):_first.setdefault(x['node_id'],i)
    _byid={a['id']:a for a in L_};_slot={}
    # 앞뒤 역 사이에 이 계통의 다른 역이 끼어 있으면(옛 자리로 나뉜 역 古市（旧）, 뒤에 생긴 역 上八木·四十九) km로 그 역을 지난 자리다.
    # 앱은 앞 역 바로 뒤에 놓으므로, 그대로 두면 1.9 km인 西浦가 0.2 km인 古市（旧）보다 먼저 나온다 (8회차 2026-12-02)
    for a in L_:
        if a.get('km') is None or a.get('after') not in _last or a.get('before') not in _first:continue
        for x in R_[_last[a['after']]+1:_first[a['before']]]:
            if x['is_stop'] and x['km_cum'] is not None and x['km_cum']<a['km']:a['after']=x['node_id']
    def _sl(a,depth=0):
        if a['id'] in _slot:return _slot[a['id']]
        v=None
        if a.get('after') in _last:v=2*_last[a['after']]+1
        elif a.get('before') in _first:v=2*_first[a['before']]-1
        elif depth<20 and (a.get('after') in _byid or a.get('before') in _byid):v=_sl(_byid.get(a.get('after')) or _byid[a['before']],depth+1)
        elif a.get('km') is not None:
            j_=max((i for i,x in enumerate(R_) if x['km_cum'] is not None and x['km_cum']<=a['km']),default=None)
            v=2*j_+1 if j_ is not None else -1
        _slot[a['id']]=v if v is not None else 2*len(R_)+1
        return _slot[a['id']]
    G_=collections.defaultdict(list)
    for a in L_:G_[_sl(a)].append(a)
    n_=0
    for k_ in sorted(G_):
        o_=[]
        for a in G_[k_]:
            # 뒤에 와야 할 첫 역 앞에 끼운다. 순서를 정할 단서가 없는 역끼리는 지금 순서를 지킨다
            j_=next((j for j,b in enumerate(o_) if _aseq_cmp(a,b)<0),len(o_))
            if any(_aseq_cmp(a,b)>0 for b in o_[j_:]):_ASEQ_CONFLICT.append((rid_,a['id']))
            o_.insert(j_,a)
        for a in o_:n_+=1;a['seq']=n_
WARN['archive_seq_conflict']=_ASEQ_CONFLICT
print('계통 위 열람 전용 역 순번',sum(len(v) for v in _abyr.values()),'순서 단서 엇갈림',len(_ASEQ_CONFLICT),_ASEQ_CONFLICT[:6])
# 열람 전용 역이 같은 자리이거나 분명히 계승한 기존 노드(node_id, 사용자 결정 2026-11-26, DESIGN §4.5·§14.1).
# 근거(node_why)가 있어야 하고 노드가 있어야 한다. km·기록·분모는 바뀌지 않고 표시와 연결에만 쓴다
# 계통 위 열람 전용 역의 앞뒤 역은 그 계통의 노드여야 한다(앱 시뮬 S15). 위키 이름으로 고른 노드가 컴파일된 그 계통에 없으면
# (浜大津: 京津線 옛 끝 노드가 아니라 石坂線 びわ湖浜大津, 옛 이름이 같음) 같은 이름(지금·옛 이름)을 가진 그 계통 노드 하나로 바꾼다.
# 여럿이거나 없으면 그대로 두어 검사가 잡는다 (5회차 2026-11-26)
_rsn=collections.defaultdict(set)
for s in stops:_rsn[s['route_id']].add(s['node_id'])
_njs=collections.defaultdict(set)
for x in names:
    if x['entity_type']=='node' and x['lang']=='ja':_njs[x['id']].add(x['text'].replace('（旧）',''))
_aidset={a['id'] for a in archive if a.get('kind')=='stop'}
_amoved=0
for a in archive:
    r_=a.get('route') if a.get('kind')=='stop' and not a.get('archive_line') else None
    if not r_ or r_ not in _rsn:continue
    for k_ in ('after','before'):
        v_=a.get(k_)
        if not v_ or v_ in _rsn[r_] or v_ in _aidset:continue
        c_=[n_ for n_ in _rsn[r_] if _njs.get(n_,set())&_njs.get(v_,set())]
        if len(c_)==1:a[k_]=c_[0];_amoved+=1
print('열람 전용 역 앞뒤를 그 계통 같은 이름 노드로',_amoved)
# 행은 data/overrides/archive_node.json(열람 전용 역 ID → 노드, 잠긴 ID라 출처(위키·N05·손 행)와 상관없이 같은 꼴)
_AN=ovr('archive_node.json')['rows']
_asid={a['id'] for a in archive if a.get('kind')=='stop'}
for k_ in _AN:
    if k_ not in _asid:err('archive_node_unknown',k_)
for a in archive:
    if a.get('kind')=='stop' and a['id'] in _AN:a.update(node=_AN[a['id']]['node'],node_why=_AN[a['id']].get('node_why'),node_overlap=bool(_AN[a['id']].get('node_overlap')))
for a in archive:
    if a.get('kind')!='stop' or not a.get('node'):continue
    if a['node'] not in nodes or not a.get('node_why'):err('archive_node_bad',(a['id'],a.get('node')))
t('archive_stop',['id','line_id','route_id','after_id','before_id','valid_from','valid_to','km','source','legal_abolition','archive_line_id','seq','node_id'],[(a['id'],a.get('line'),None if a.get('archive_line') else arch_route(a),a.get('after'),a.get('before'),a.get('opened'),a.get('closed'),a.get('km'),a.get('source'),a.get('legal_abolition'),a.get('archive_line'),a.get('seq'),a.get('node') if a.get('node') in nodes else None) for a in archive if a.get('kind')=='stop'])
# 이은 노드와 운행 기간이 확실히 겹친 계통만 환승으로 단다(겹치지 않은 계승은 환승이 아님, 사용자 결정 2026-11-26).
# 겹침은 열람 전용 역 [opened, closed)와 그 계통 정차 행 기간의 확실한 겹침(늦은 시작의 늦은 끝 < 이른 끝의 이른 끝)
_anl=[]
for a in archive:
    if a.get('kind')!='stop' or a.get('node') not in nodes:continue
    # 겹침은 행의 판단(node_overlap)을 따른다. 노드 정차 기간이 틀린 곳(新岐阜 名古屋本線 1928~)에서 기계 대조가 가짜 환승을 만들지 않게 한다.
    # 겹침이 있는 행만 기계 대조로 환승을 달 계통을 고른다 (5회차 2026-11-26)
    if not a.get('node_overlap'):continue
    for s in stops:
        if s['node_id']!=a['node'] or not s['is_stop']:continue
        f_=max((a.get('opened'),s['valid_from']),key=lambda x:lohi(x)[0] or '0000')
        u_=min((a.get('closed') or 'ongoing',s['valid_to'] or 'ongoing'),key=lambda x:'9999-12-31' if x in (None,'ongoing') else (lohi(x)[1] or '9999-12-31'))
        if (lohi(f_)[1] or '0000')<('9999-12-31' if u_ in (None,'ongoing') else (lohi(u_)[0] or '9999-12-31')):_anl.append((a['id'],a['node'],s['route_id'],f_,u_))
t('archive_node_link',['archive_id','node_id','route_id','valid_from','valid_to'],sorted(set(_anl)))
print('열람 전용 역 ↔ 노드',sum(1 for a in archive if a.get('kind')=='stop' and a.get('node')),'환승 계통',len(set(_anl)))
t('archive_line',['id','line_id','at_node','valid_from','valid_to','source','legal_abolition'],[(a['id'],a.get('line'),a.get('at'),a.get('opened'),a.get('closed'),a.get('source'),a.get('legal_abolition')) for a in archive if a.get('kind')=='line'])
# 열람 전용 노선을 어느 계통 화면에서 갈라지게 그리나. 그 역을 지나는 재래선 계통 가운데, 그 역 정차 기간이 열람 전용 노선의 영업 기간과
# 하루라도 겹칠 수 있는 계통만이다. 신칸센은 재래선·노면전차와 선로를 나누지 않는다(§8.1). 겹치는 계통이 없으면(그 역에 지금 계통이 나중에 들어옴:
# 光明電気鉄道 豊岡 → 二俣線) 그 역의 재래선 계통 모두에 붙여 사라지지 않게 한다.
# 예전에는 그 역을 지나는 모든 계통에 붙여, 西武大宮線(~1940)이 東北·上越新幹線(1982~)에서 갈라지는 것처럼 보였다 (5회차 화면 대조 2026-11-25)
_ab_stop=collections.defaultdict(list)
for s_ in stops:_ab_stop[s_['node_id']].append(s_)
_AB=[];_AB_FALLBACK=[]
for a in archive:
    if a.get('kind')!='line' or not a.get('at'):continue
    o_lo=lohi(a.get('opened'))[0] or '0000-01-01';c_hi=lohi(a.get('closed'))[1] or '9999-12-31'
    conv=set();hit=set()
    for s_ in _ab_stop.get(a['at'],()):
        r_=s_['route_id']
        if lines[routes[r_]['line']].get('rule_class')=='shinkansen':continue
        conv.add(r_)
        f_lo=lohi(s_['valid_from'])[0] or '0000-01-01';t_hi=lohi(s_['valid_to'] or 'ongoing')[1]
        if f_lo<c_hi and t_hi>o_lo:hit.add(r_)
    if not hit and conv:_AB_FALLBACK.append(a['id'])
    _AB+=[(a['id'],r_) for r_ in sorted(hit or conv)]
print('열람 전용 노선 갈라짐 계통',len(_AB),'기간 겹침 없어 그 역 재래선 계통 모두',len(_AB_FALLBACK),_AB_FALLBACK)
t('archive_branch',['archive_line_id','route_id'],_AB)
t('denominator',['scope','basis','carryover','km','unit_count'],[(d['scope'],d['basis'],d['carryover'],d['km'],d['unit_count']) for d in denom])
t('denominator_unit',['n','unit_key','carryover','edge_id','km','m','class','valid_from','valid_to','certainty'],[(i+1,u['unit_key'],u['carryover'],u['edge_id'],int(dround(u['km']*1000,0))/1000,int(dround(u['km']*1000,0)),u['cls'],u['valid_from'],u['valid_to'],'unknown' if not u['valid_from'] or not u['valid_to'] else 'certain') for i,u in enumerate(unit_rows)])
# 파생: 폐지 구간, 도도부현별 km, 수록 등급
closed_rows=[]
closed_life=collections.defaultdict(list)
for r in life:
    if r['close_reason']:closed_life[r['edge_id']].append(r)
last={}
for a in attr:
    k=(a['lineage_id'],a['edge_id'])
    if k not in last or (lohi(a['valid_to'])[1] or '')>(lohi(last[k]['valid_to'])[1] or ''):last[k]=a
for a in last.values():
    if a['valid_to']!='ongoing':
        e=edges[a['edge_id']];lf=closed_life.get(e['id'],[])
        ab=(lf[-1]['legal_abolition'] if lf else None) or a['valid_to'];ls=lf[-1]['last_service'] if lf else None
        closed_rows.append((a['line_id'],e['a'],e['b'],kms.get(e['id'],0),ab,ls,int(e['id'] in DRAWN)))
t('closed_section',['line_id','from_node','to_node','km','abolished','last_service','map_visible'],closed_rows)
# 위치 미확인 표식 (DESIGN §7.3). 모르는 곳에 선을 긋지 않고, 마지막 확인 역에서 그쪽 방향만 알린다
def _bearing(a,b):
    la,lo=math.radians(a[0]),math.radians(a[1]);lb,lp=math.radians(b[0]),math.radians(b[1])
    y=math.sin(lp-lo)*math.cos(lb);x=math.cos(la)*math.sin(lb)-math.sin(la)*math.cos(lb)*math.cos(lp-lo)
    return round(math.degrees(math.atan2(y,x))%360,1)
_at={p['node']:(p['lat'],p['lon']) for p in positions if p.get('lat') is not None and p.get('quality')!='none'}
_runs=collections.defaultdict(list)
for a in last.values():
    if a['valid_to']=='ongoing':continue
    # 숨은 화물선은 지도 표식(위치 미확인)을 내지 않는다. 앱 어디에도 보이지 않는다 (9회차 F)
    if a.get('denominator_class') in('hidden','zero'):continue
    e=edges[a['edge_id']]
    if e['id'] in DRAWN:continue
    _runs[a['line_id']].append(e)
_touch=collections.defaultdict(list)
for g in GEO_ALL.values():
    e=edges.get(g['edge'])
    if not e or not g.get('coords'):continue
    c=g['coords']
    # 선로의 마지막 진행 방향. 좌표는 [경도, 위도]다
    _touch[e['a']].append(((c[min(3,len(c)-1)][1],c[min(3,len(c)-1)][0]),(c[0][1],c[0][0])))
    _touch[e['b']].append(((c[max(-4,-len(c))][1],c[max(-4,-len(c))][0]),(c[-1][1],c[-1][0])))
marker_rows=[]
for line,items in sorted(_runs.items()):
    # 이어진 구간끼리 묶는다
    left=list(items)
    while left:
        run=[left.pop()];nodes_in={run[0]['a'],run[0]['b']}
        grown=True
        while grown:
            grown=False
            for e in list(left):
                if e['a'] in nodes_in or e['b'] in nodes_in:
                    run.append(e);left.remove(e);nodes_in|={e['a'],e['b']};grown=True
        anchors=sorted(n for n in nodes_in if n in _touch and n in _at)
        ends=[r for r in closed_rows if r[0]==line and any(r[1]==e['a'] and r[2]==e['b'] for e in run)]
        for n in anchors:
            first=[e for e in run if n in (e['a'],e['b'])][0]
            far_n=first['b'] if first['a']==n else first['a']
            if far_n in _at:brg=_bearing(_at[n],_at[far_n])
            else:
                back,tip=_touch[n][0]
                brg=_bearing(back,tip)
            # 반대쪽 확인 역이 있으면 그 역이고, 없으면 구간의 끝 역이다
            degree=collections.Counter(x for e in run for x in (e['a'],e['b']))
            far=max(nodes_in-{n},key=lambda x:(x in anchors,degree[x]==1,x))
            km=dround(sum(kms.get(e['id'],0) for e in run))
            ab=max((r[4] or '' for r in ends),default='') or None
            marker_rows.append((len(marker_rows)+1,n,brg,line,far,km,ab,json.dumps(sorted(int(e['id'][2:]) for e in run))))
t('map_marker',['id','anchor_node','bearing','line_id','to_node','km','abolished','edges'],marker_rows)
# 도도부현 경계를 넘는 구간은 선형을 경계(N03을 줄인 data/base/pref.geojson)로 잘라 km를 나눈다 (DESIGN §2.8 K).
# 선형이 없거나 한쪽 현에만 떨어지면 온전한 경계로 재서 적은 표(data/overrides/edge_pref.json)를 쓰고, 표에도 없으면 양 끝 역의 현에 반씩 두고 approx로 둔다.
# OSM 선형은 master에 넣지 않으므로 쓰지 않는다. 표의 행은 칸의 두 끝·두 현·km 합이 맞아야 하고, 컴파일이 스스로 나눌 수 있는 칸에 있으면 오류다.
# 줄인 경계가 0.05 km 넘게 어긋나는 칸(高松海水浴場–大隅夏井 0.12 km)만 행에 measured를 적어 잰 값을 쓴다
_PREF={}
for _f in json.load(open(os.path.join(ROOT,'data','base','pref.geojson'),encoding='utf-8'))['features']:
    _polys=[];_g=_f['geometry']
    for _poly in (_g['coordinates'] if _g['type']=='MultiPolygon' else [_g['coordinates']]):
        _xs=[x for r in _poly for x,_ in r];_ys=[y for r in _poly for _,y in r]
        _polys.append(((min(_xs),min(_ys),max(_xs),max(_ys)),_poly))
    _PREF[str(_f['properties']['pref'])]=_polys
def _in_pref(pt,pref):
    x,y=pt;hit=False
    for (x0,y0,x1,y1),poly in _PREF.get(pref,()):
        if not(x0<=x<=x1 and y0<=y<=y1):continue
        for ring in poly:
            inr=False
            for (ax,ay),(bx,by) in zip(ring,ring[1:]+ring[:1]):
                if (ay>y)!=(by>y) and x<(bx-ax)*(y-ay)/(by-ay)+ax:inr=not inr
            if inr:hit=not hit
    return hit
def _split(coords,a,b):
    """선형 위 길이를 현 a·b로 나눈 비율. 어느 쪽에도 안 드는 점(바다·호수)은 앞 점의 현을 따른다"""
    la=lb=0.0;last=None
    for (x0,y0),(x1,y1) in zip(coords,coords[1:]):
        d=math.hypot((x1-x0)*math.cos(math.radians((y0+y1)/2))*111.32,(y1-y0)*110.57)
        n=max(1,int(d/0.05))
        for i in range(n):
            t_=(i+0.5)/n;pt=(x0+(x1-x0)*t_,y0+(y1-y0)*t_)
            w=a if _in_pref(pt,a) else b if _in_pref(pt,b) else last
            if w==a:la+=d/n
            elif w==b:lb+=d/n
            last=w or last
    return la,lb
_geo={g['edge']:g['coords'] for g in load_geo()}
pr=[];pref_split=collections.Counter();_PH={x_['edge']:x_ for x_ in ovr('edge_pref.json')['rows']}
for e in edges.values():
    a,b=nodes[e['a']].get('pref'),nodes[e['b']].get('pref');k=kms.get(e['id'],0)
    if a and b and a!=b:
        la,lb=_split(_geo[e['id']],a,b) if e['id'] in _geo else (0,0)
        ka=round(k*la/(la+lb),2) if la>0 and lb>0 else None;x_=_PH.get(e['id'])
        if ka is not None and not(x_ and x_.get('measured') and abs(x_['km'].get(a,ka)-ka)>0.05):
            pr+=[(e['id'],a,ka,0),(e['id'],b,round(k-ka,2),0)];pref_split['선형']+=1
        elif e['id'] in _PH:
            x_=_PH.pop(e['id']);h_=x_['km']
            if (x_['from'],x_['to'])!=(e['a'],e['b']) or set(h_)!={a,b} or abs(sum(h_.values())-k)>0.005 or min(h_.values())<=0:err('edge_pref_bad',(e['id'],k,x_));continue
            pr+=[(e['id'],a,h_[a],0),(e['id'],b,h_[b],0)];pref_split['표']+=1
        else:
            pr+=[(e['id'],a,round(k/2,2),1),(e['id'],b,round(k-round(k/2,2),2),1)];pref_split['반씩']+=1
    elif a or b:pr.append((e['id'],a or b,k,0))
for e_ in _PH:err('edge_pref_unused',e_)
t('edge_pref',['edge_id','pref','km','approx'],pr)
# 지도의 탑승 오버레이용 선형. encoded polyline, 소수 5자리
def _enc(v):
    v=~(v<<1) if v<0 else v<<1
    o=[]
    while v>=0x20:
        o.append(chr((0x20|(v&0x1f))+63));v>>=5
    o.append(chr(v+63));return ''.join(o)
def polyline(c):
    a0=b0=0;o=[]
    for lon,lat in c:
        a,b=round(lat*1e5),round(lon*1e5);o.append(_enc(a-a0)+_enc(b-b0));a0,b0=a,b
    return ''.join(o)
t('edge_shape',['edge_id','polyline'],[(g['edge'],polyline(g['coords'])) for g in load_geo()])
cov=[]
for l in lines:
    rs=[r for r in routes.values() if r['line']==l]
    cc=[coverage_of(r['id']) for r in rs]
    grade='지도 표시' if cc and all(x=='full' for x in cc) else '기록 가능'
    cov.append((l,grade,json.dumps(cc)))
t('coverage',['line_id','grade','routes'],cov)
# 역 이전: 선로 위 km가 바뀐 역의 옛·새 노드 (DESIGN §2.2, §14.1). 기준일 앞에 옮겨 옛 역이 DB에 서지 않는 쌍은 표에만 두고 싣지 않는다(역 상세의 연혁이 빈 역으로 이어짐)
_MVLIVE=[mv for mv in ovr('moved.json') if _NLINES[mv['old']]]
print('옛 역이 서지 않아 싣지 않은 이설 쌍',[(mv['old'],mv['date']) for mv in ovr('moved.json') if mv not in _MVLIVE])
t('node_move',['old_node','new_node','moved_on'],[(mv['old'],mv['new'],mv['date']) for mv in _MVLIVE])
# 나뉜 역(split_period.json): 나뉘기 전 [valid_from, valid_to) 동안 node_b의 정차는 node_a다. edge_id는 그 노선 선로에 넣은 같은 km 점(0 km) 칸.
# 감사·불변식이 이 칸의 0 km를 허용하고, 앱 재해석이 그 기간 node_b로 저장된 기록을 node_a로 읽을 때 쓴다 (11회차 S1)
_ssr=[]
for i_,x_ in enumerate(_SPLITP):
    if x_.get('normal') or x_['a'] not in nodes or x_['b'] not in nodes:continue
    es_=[k_ for k_,v_ in SPLITP_EDGE.items() if v_[0]==i_] or [None]
    for e_ in es_:_ssr.append((x_['a'],x_['b'],x_.get('from'),x_['to'],e_,x_.get('src')))
t('station_split',['node_a','node_b','valid_from','valid_to','edge_id','source'],_ssr)
# 나눈 역을 계통마다 적은 표(팩). 나누기 전 판에서 만든 기록은 그 계통의 역으로 old_node를 갖고 있다. [valid_from, valid_to) 동안 그 계통에서 그 역은 new_node다.
# node_split.json(노선째 옮긴 자리: 小田原市内線 小田原, 묶음을 달리 나눈 것 포함)과 split_period.json(날짜로 나눈 자리: 上田 1955-08-08, 두 방향 모두)에서 셈한다.
# 역을 옮긴 것(node_move)과 달리 자리가 바뀐 것이 아니라 한 노드로 묶었던 시설을 가른 것이다 (2026-12-30)
_rna=set();_byrn=collections.defaultdict(list)
for s_ in stops:_byrn[(s_['route_id'],s_['node_id'])].append(s_)
def _rna_add(r_,old_,new_):
    for s_ in _byrn.get((r_,new_),()):_rna.add((r_,old_,new_,s_['valid_from'],s_['valid_to']))
for (l_,old_),new_ in SPLIT.items():
    for r_ in routes.values():
        if r_['line']==l_:_rna_add(r_['id'],old_,new_)
for x_ in _SPLITP:
    if x_.get('normal'):continue
    for r_ in routes:
        if (r_,x_['a']) not in _byrn or (r_,x_['b']) not in _byrn:continue
        # 하나이던 때 [from, to)는 a, 그 앞과 뒤는 b다(a로 합쳤다가 다시 나뉜 곳: 岡山 上之町 1954-12-20~1968-06-01)
        for s_ in _byrn[(r_,x_['b'])]:
            for lo_,hi_ in ((None,x_.get('from')),(x_['to'],'ongoing')):
                # 합치기 전에 a도 제자리에 따로 섰으면 그때의 a는 a다
                if hi_ is None or lo_ is None and any((lohi(z_['valid_from'])[0] or '')<(lohi(hi_)[0] or '') for z_ in _byrn[(r_,x_['a'])]):continue
                p_=clip_period(s_['valid_from'],s_['valid_to'],lo_,hi_)
                if (lohi(p_[0])[0] or '')<(lohi(p_[1])[1] or '9999-12-31'):_rna.add((r_,x_['a'],x_['b'])+p_)
        for s_ in _byrn[(r_,x_['a'])]:
            p_=clip_period(s_['valid_from'],s_['valid_to'],x_.get('from'),x_['to'])
            if (lohi(p_[0])[0] or '')<(lohi(p_[1])[1] or '9999-12-31'):_rna.add((r_,x_['b'],x_['a'])+p_)
t('route_node_alias',['route_id','old_node','new_node','valid_from','valid_to'],sorted(_rna,key=lambda x_:(x_[0],x_[1],x_[2],lohi(x_[3])[0] or '')))
print('나눈 역의 계통별 대응',len(_rna))
