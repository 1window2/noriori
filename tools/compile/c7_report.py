# -*- coding: utf-8 -*-
# compile 구획 7: 두 DB의 참조 검사, build/report.json, 읽기 추적, 오류면 멈춤, 임시 DB를 제 이름으로
import sys,os,json,sqlite3,collections,heapq,re,math
from lib import *
from rules import FLOOR,ovr,dist_m,plane,NEAR,SYSCLS,turn_limit,Traced,trace_dump,line_display,STOP_TAIL
import schema
# 구획 1(c1_overrides)에서 받는 이름 18개
from compile.c1_overrides import (
    ERR,TODAY,WARN,_LATE_KANA,_nopatch,attr,curop,denom,dround,edges,err,events,life,lines,nodes,ops,routes,stops,
)
# 구획 2(c2_hubs)에서 받는 이름 1개
from compile.c2_hubs import (
    hubs,
)
# 구획 3(c3_links)에서 받는 이름 1개
from compile.c3_links import (
    junctions,
)
# 구획 4(c4_write)에서 받는 이름 8개
from compile.c4_write import (
    _mp_final,_np_final,archive,links,mp,np_,pref_split,pub,
)
# 구획 5(c5_period)에서 받는 이름 1개
from compile.c5_period import (
    _op_unused,
)
# 앞 구획이 고리·조건 안에서만 묶는 이름: 묶였으면 받고, 아니면 이 구획에도 없다(한 이름 공간이던 때와 같다)
from compile import take_bound as _take_bound
import compile.c1_overrides as _from_c1_overrides
_take_bound(_from_c1_overrides,globals(),('k', 'k_'))
import compile.c2_hubs as _from_c2_hubs
_take_bound(_from_c2_hubs,globals(),('v',))
import compile.c3_links as _from_c3_links
_take_bound(_from_c3_links,globals(),('k_', 'v'))
import compile.c4_write as _from_c4_write
_take_bound(_from_c4_write,globals(),('k', 'k_', 'v'))
import compile.c5_period as _from_c5_period
_take_bound(_from_c5_period,globals(),('k_',))
import compile.c6_names as _from_c6_names
_take_bound(_from_c6_names,globals(),('k_',))

# 선언한 참조 열(tools/schema.py의 >표)이 가리키는 대상이 두 DB에 모두 있는지 한 번에 본다
_m=sqlite3.connect(mp);_n=sqlite3.connect(np_)
for b_ in schema.check_refs(_m,_n):err('schema_ref',b_)
# redirect 표(id_redirect)의 규칙: 옛 ID는 은퇴(지금 판에 없음), 대상은 사슬 끝까지 지금 판에 있음, 순환 없음 (tools/redirects.py, DESIGN §2.10)
import redirects as _redirects
_act={k_:{r_[0] for t_ in v_ for r_ in _m.execute(f'select id from {t_}')} for k_,v_ in schema.ENTITY.items()}
for c_,x_ in _redirects.problems(_redirects.load(),_act):err('id_redirect',(c_,x_))
_m.close();_n.close()

rep=dict(today=TODAY,operators=len(ops)-len(_op_unused),lines=len(lines),routes=len(routes),nodes=len(nodes),public_nodes=len(pub),edges=len(edges),events=len(events),attr=len(attr),route_stop=len(stops),route_link=len(links),hubs=len(hubs),junctions=len(junctions),archive=len(archive),
 denominators={f"{d['basis']}:{d['carryover']}":d['km'] for d in denom if d['scope']=='all' and d['basis'] in('current','alltime')},
 relocation_overlap=[dict(edge=r_['edge_id'],close=r_['valid_to'],**r_['overlap']) for r_ in life if r_.get('overlap')],
 ok=not ERR,pref_split=dict(pref_split),operator_km={k:dround(v) for k,v in curop.items()},errors={k:len(v) for k,v in ERR.items()},error_samples={k:v[:12] for k,v in ERR.items()},warnings=dict(WARN),warning_counts={k:len(v) for k,v in WARN.items()})
json.dump(rep,open(os.path.join(BUILD,'report.json'),'w',encoding='utf-8'),ensure_ascii=False,indent=1)
# 읽기 추적: 「노드|이름」 읽기 표에서 값을 찾은 열쇠 (rules.Traced). 마지막 컴파일 것이 남는다
trace_dump('compile',{'old_names_kana.json':_LATE_KANA.read})
print({k:v for k,v in rep.items() if k not in('error_samples','operator_km')})
# 검사 오류는 실패다 (DESIGN §2.6). 보고서를 쓴 뒤 멈춘다
# 생성 중 컴파일(보정 행을 얹지 않음, 새 ID 모드는 노드가 내부 키)에서는 보정 행과 번호로 가리키는 사건 행이 맞지 않는다.
# 이 종류는 마지막 컴파일에서 검사하므로 여기서는 알리기만 한다
if _nopatch:
    for k_ in ('transfer_no_from','route_no_path','edge_no_attr','parallel_unjudged','range_unresolved','service_stop_off_path','service_name_missing','service_name_ambiguous','service_route_missing','service_part_gap','service_loop_open','service_loop_unsaid','service_loop_mixed','hub_pairs_unused','line_period_dead','ext_hint_dead','suspended_short','schema_null','schema_key','schema_ref'):
        if k_ in ERR:print('생성 중 컴파일: 마지막 컴파일에서 검사',k_,len(ERR.pop(k_)))
if ERR:
    # 어느 행인지 바로 보이게 종류마다 앞의 몇 개를 적는다
    for k,v in ERR.items():print('오류',k,json.dumps(v[:int(os.environ.get('NORIORI_ERRN','5'))],ensure_ascii=False,default=str)[:int(os.environ.get('NORIORI_ERRW','600'))],file=sys.stderr)
    raise SystemExit(f'컴파일 검사 오류: {dict((k,len(v)) for k,v in ERR.items())}')
os.replace(mp,_mp_final);os.replace(np_,_np_final)
