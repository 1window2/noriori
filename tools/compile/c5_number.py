# -*- coding: utf-8 -*-
# compile 구획 5-3: 역 번호(팩 station_number, DESIGN §2.7 「역 번호」). 원본은 data/overrides/station_number.json의 rows.
# 행 하나하나의 꼴은 여기서 멈춘다. 역의 차례·빈 번호·기호·겹침처럼 여러 행을 견주는 규칙은 감사 K281~K288(tools/audit_station_number.py)이 본다
import re,collections
from lib import per4
from rules import ovr
from compile.c1_overrides import err,lines
from compile.c4_write import db,t
_NKEYS={'node','line','service','text','lead','symbol','body','ord','suffix','platform','valid_from','valid_to','src'}
_nsv={r_[0] for r_ in db.execute('select id from service order by id')}
_nlife=collections.defaultdict(list)   # 한 번이라도 정차역이었던 노드(node_public)와 그 기간
for r_ in db.execute('select node_id,valid_from_lo,valid_to_hi from route_stop where is_stop=1 order by route_id,seq'):_nlife[r_[0]].append((r_[1],r_[2]))
_nrows=[];_nper=collections.defaultdict(list)
for x_ in ovr('station_number.json')['rows']:
    o_=x_.get('line') or x_.get('service');k_=(x_.get('node'),o_,x_.get('text'),x_.get('platform'),x_.get('valid_from'))
    if set(x_)-_NKEYS or _NKEYS-{'line','service'}-set(x_):err('number_keys',(k_,sorted(set(x_)^_NKEYS)));continue
    if x_['node'] not in _nlife:err('number_node',k_);continue
    if ('line' in x_)==('service' in x_) or o_ not in (lines if 'line' in x_ else _nsv):err('number_owner',k_);continue
    # 적는 글자 = 머리(JR) + 기호 + 숫자와 접미. 사이에는 하이픈이나 빈칸만 올 수 있다. 숫자 앞의 0은 회사가 적는 대로다
    b_=re.fullmatch(r'(\d{1,3})(-\d{1,2}|[A-Z])?',x_['body'])
    if not b_ or int(b_[1])!=x_['ord'] or (b_[2] or '')!=x_['suffix']:err('number_body',k_);continue
    # 기호는 글자이거나 계통 번호 한 자리(옛 鹿児島市電 1-01)
    if not re.fullmatch(r'[A-Za-z]{0,3}|\d',x_['symbol']) or x_['lead'] not in('','JR'):err('number_symbol',k_);continue
    if not re.fullmatch('[- ]?'.join(re.escape(p_) for p_ in (x_['lead'],x_['symbol'],x_['body']) if p_),x_['text']):err('number_text',k_);continue
    if not re.search('https?://|oldid=',x_['src']):err('number_no_source',k_);continue
    p4_=per4(x_['valid_from'],x_['valid_to'])
    if not x_['valid_from'] or p4_[0]>=p4_[3]:err('number_period',k_);continue
    if not any(a_<p4_[3] and p4_[1]<b2_ for a_,b2_ in _nlife[x_['node']]):err('number_period_outside_station',k_);continue
    _nper[(x_['node'],o_,x_['text'],x_['platform'])].append(p4_)
    _nrows.append((x_['node'],x_.get('line'),x_.get('service'),x_['text'],x_['lead'] or None,x_['symbol'] or None,x_['body'],x_['ord'],x_['suffix'] or None,x_['platform'] or None,x_['valid_from'],x_['valid_to'],x_['src']))
for k_,v_ in _nper.items():
    v_.sort()
    for a_,b_ in zip(v_,v_[1:]):
        if b_[0]<a_[3] and b_[:2]!=a_[2:]:err('number_overlap',(*k_,a_,b_))
t('station_number',['node_id','line_id','service_id','text','lead','symbol','body','ord','suffix','platform','valid_from','valid_to','src'],_nrows)
print('역 번호',len(_nrows),'지금',sum(r_[11]=='ongoing' for r_ in _nrows))
