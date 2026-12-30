# -*- coding: utf-8 -*-
# compile 구획 5-2: 노선 색 결과(line_hue·service_hue·line_own_hue), master 커밋.
# 색을 고르는 규칙은 docs/rules/line-colour.md, 셈은 tools/color_table.py. 여기서는 사실의 대상이 있는지 보고 표로 쓴다
import collections
from lib import source_on
from rules import FLOOR,ovr
import color_table as _ct
from compile.c1_overrides import aliases,err,lines,ops
from compile.c4_write import _finish_db,db,names,t
from compile.c5_period import _service_marks
_facts=ovr('color_facts.json');_company=ovr('company_colors.json')
_services={r_[0] for r_ in db.execute('select id from service order by id')}
for x_ in _facts['rows']+_facts['names']:
    if x_.get('line') and x_['line'] not in lines:err('color_fact_line',(x_['line'],x_.get('color')))
    # 계통을 나누거나 지우면 그 계통의 색 줄도 옮기거나 지운다. 새 계통에는 색을 적지 않아도 된다(달리는 구간의 노선 색)
    if x_.get('service') and x_['service'] not in _services:err('color_fact_service',(x_['service'],x_.get('line'),x_.get('color')))
for x_ in _company['rows']+_company['not_found']:
    if x_['operator'] not in ops:err('color_company_operator',x_['operator'])
_net=_ct.Net(db)
_table=_ct.Table(_net,_facts,_company,FLOOR,lambda src_:'wikidata' in src_.lower() and not source_on('wikidata'),
    [(x_['entity_type'],x_['id'],x_['text'],x_.get('valid_from'),x_.get('valid_to')) for x_ in names if x_['lang']=='ja' and x_['entity_type'] in('line','service') and not x_.get('line')]
    +[('official',x_['id'],x_['text'],None,None) for x_ in aliases if x_['entity_type']=='line' and x_['lang']=='ja' and x_.get('kind')=='official'])
for k_,x_ in _table.missing:err('color_fact_place',(k_,x_.get('line'),x_.get('route'),x_.get('from'),x_.get('to')))
t('line_hue',['line_id','route_id','from_node','to_node','valid_from','valid_to','hex','kind','start_known','src'],_table.hues)
t('service_hue',['service_id','valid_from','valid_to','hex','start_known','src'],_table.services)
t('line_own_hue',['line_id','valid_from','valid_to','hex'],_table.own)
for x_ in _table.unruled():err('color_cell',x_)
# 계통의 기호: 제 줄, 없으면 제 이름의 기호 (docs/rules/line-colour.md 「제 이름의 제 색」과 같은 규칙)
_lmarks=db.execute('select line_id,route_id,from_node,to_node,valid_from,valid_to,code,shape,emblem,src from line_mark order by line_id,route_id,from_node,to_node,valid_from_lo').fetchall()
# 손으로 적은 계통 기호의 기간도 계통이 다닌 때로 자른다(기호를 먼저 쓴 노선의 날짜를 적은 줄)
_service_marks=[x_[:4]+p_+x_[6:] for x_ in _service_marks if (p_:=_net.within(x_[0],x_[4],x_[5]))]
_borrowed=_table.marks_by_name(_lmarks,[x_[:9]+(x_[10],) for x_ in _service_marks])
t('service_mark',['service_id','route_id','from_node','to_node','valid_from','valid_to','code','shape','emblem','wide','src'],
  _service_marks+[(s_,None,None,None,f_,u_,c_,h_,e_,0,f'이름 「{n_}」의 기호: '+x_[9]) for s_,f_,u_,c_,h_,e_,n_,x_ in _borrowed])
print('이름에서 기호를 받은 계통',len({x_[0] for x_ in _borrowed}))
print('노선 색 결과:',len(_table.hues),'줄',dict(collections.Counter(x_[7] for x_ in _table.hues)),'계통',len(_table.services),'노선 전체 색',len(_table.own))
t('hidden_name',['entity_type','entity_id','lang','text','kana','source'],[])   # 값은 c6_names가 이름을 정한 뒤 넣는다
_finish_db()
db.commit();db.close()
