# -*- coding: utf-8 -*-
# Dart core가 파이썬 기준과 같은지 보는 대조표를 만든다. packages/noriori_store/test/core_parity_test.dart가 읽는다
#   python3 -I tools/core_fixture.py [건수]
import collections,json,os,random,sys
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
import appsim
N=int(sys.argv[1]) if len(sys.argv)>1 else 6000
A=appsim.App()
R=random.Random(20261102)
# 여객 영업 이력이 없는 화물선(rule_class hidden)은 앱 판에 없다. 대조표에서도 뺀다 (9회차 F)
_hid={l for (l,) in A.db.execute("select id from line where rule_class='hidden'")}
rids=sorted(r for r in A.routes if A.routes[r]['line_id'] not in _hid)
def rec(rid,a,b,date):
    r=A.record(rid,a,b,date)
    return r,r['demoted']
# 거리는 구간마다 그 노선의 그날 km다(앱 Network._meters와 같음, 10회차 사용자 결정 6에서 기간 km를 대조에 넣음).
# 기간 km 행(edge_km_period)이 그날을 덮으면 그 값: 노선마다 다른 값이면 그 노선의 것(그 노선이 그 구간을 모두 내놓은 뒤면 끝난 행 가운데 가장 뒤 기간의 값),
# 노선을 가리지 않는 행은 그다음. 없으면 3섹 전환 전 노선의 국철 시대 km(edge_km_era), 그것도 없으면 지금 km (DESIGN §2.8 E)
ERA_M={(x['line_id'],x['edge_id']):x['m'] for x in A.db.execute('SELECT line_id,edge_id,m FROM edge_km_era')}
EDGE_M={x[0]:x[1] for x in A.db.execute('SELECT edge_id,m FROM edge_km')}
KP={}
for x in A.db.execute('SELECT edge_id,line_id,valid_from_lo,valid_from_hi,valid_to_lo,valid_to_hi,m FROM edge_km_period ORDER BY valid_from_lo,valid_to_hi,rowid'):
    KP.setdefault(x[0],[]).append(tuple(x)[1:])
def _owned_before(edge,line,day):
    rows=A.attrs_of(edge,line)
    return bool(rows) and all(appsim.state_on(day,r['valid_from_lo'],r['valid_from_hi'],r['valid_to_lo'],r['valid_to_hi'])=='after' for r in rows)
def edge_m(edge,line,day):
    rows=KP.get(edge) if day else None
    if rows:
        on=lambda x:appsim.state_on(day,*x[1:5]) in ('yes','maybe')
        own=[x for x in rows if x[0] is not None and x[0]==line]
        hit=next((x for x in own if on(x)),None)
        if hit is None and _owned_before(edge,line,day):
            aft=[x for x in own if appsim.state_on(day,*x[1:5])=='after']
            hit=aft[-1] if aft else None
        if hit is None:hit=next((x for x in rows if x[0] is None and on(x)),None)
        if hit is not None:return hit[5]
    return ERA_M.get((line,edge),EDGE_M[edge])
def meters(r,rid,day):
    """펼친 결과의 거리(m). day는 그날(날짜 모름으로 내렸으면 None). 앱은 날짜 범위의 가장 늦은 날로 고른다"""
    legs=r.get('legs') or {A.routes[rid]['line_id']:r.get('edges',[])}
    d=None if day is None else appsim.edtf_range(day)[1]
    return sum(edge_m(e,l,d) for l,es in legs.items() for e in es)
DATES=[None,'1969-01-01','1970-XX-XX','1975-06-XX','1985-03-14','198X-XX-XX','1987-04-01','1990-07-01','2000-XX-XX','2005-10-01','2010-06-15','2015-03-14','2015-03-XX','2020-XX-XX','2026-11-01']
out=[]
for i in range(N):
    rid=R.choice(rids)
    st=[s for s in A._picks[rid] if s['is_stop']]
    if len(st)<2:continue
    a,b=R.sample(st,2)
    date=R.choice(DATES)
    r,dem=rec(rid,a['node_id'],b['node_id'],date)
    row=dict(route=rid,a=a['node_id'],b=b['node_id'],date=date,status=r['status'],edges=r.get('edges',[]),m=None if r.get('km') is None else meters(r,rid,None if dem else appsim.normalize_date(date)),demoted=dem,reason=r.get('reason'))
    if r.get('nodes'):row['nodes']=r['nodes']
    if r.get('direction'):row['direction']=r['direction']
    if r.get('line_km'):row['lines']=sorted(r['line_km'])
    out.append(row)
# 선택기
pick=[]
for i in range(300):
    rid=R.choice(rids);date=R.choice(DATES)
    rows=A.picker_lineage(rid,date)
    pick.append(dict(route=rid,date=date,rows=[[x['seq'],x['node'],x['state'],bool(x['selectable']),x.get('saved_as')] for x in rows]))
# 완주율: 무작위 기록 묶음
rides=[]
# 닫힌 계통은 기록에 방향이 저장되고 재해석은 방향을 묻는다. 대조표에는 방향이 없으므로 뺀다 (ARCHITECTURE §7.2)
loops={r[0] for r in A.db.execute('select id from route where closed=1')}
for row in R.sample([x for x in out if x['status']=='ok' and x['edges'] and x['route'] not in loops],400):
    rr,_=rec(row['route'],row['a'],row['b'],row['date'])
    x=A.ride_of(rr,None if row['demoted'] else appsim.normalize_date(row['date']))
    # 연장 역으로 나뉘면 펼친 결과의 끝이 고른 역과 다르다. 앱은 고른 두 역을 그대로 끝으로 본다
    x['ends']=(row['route'],row['a'],row['b'])
    x['created']='2026-11-01'
    rides.append(dict(route=row['route'],a=row['a'],b=row['b'],date=row['date'],hi=A.effective_hi(x),x=x))
pys=[{k:v for k,v in x.items() if k!='x'} for x in rides]
scores=[]
for n in (40,400):
    use=[x['x'] for x in rides[:n]]
    for b in ('current','alltime','1975','1987','2000','2020'):
        for c in ('on','off'):
            r=A.completion(use,b,c)
            scores.append(dict(n=n,basis=b,carryover=c,num_units=r['num_units'],den_units=r['den_units'],den=r['den_km'],num=r['num_km']))
# 여러 구간 기록의 구간별 생존(앱 RideInterpreter.ride): 풀지 못한 구간과 날짜가 맞지 않는 구간을 섞는다
mixed=[]
pool=collections.defaultdict(list)
for x in out:
    if x['route'] not in loops:pool[(x['date'],x['status'] in ('ok','partial'),x['demoted'])].append(x)
for i in range(600):
    date=R.choice(DATES)
    kinds=[k for k in pool if k[0]==date]
    legs=[R.choice(pool[R.choice(kinds)]) for _ in range(R.choice((2,2,3)))]
    use=[(x['route'],x['a'],x['b']) for x in legs]
    ends=(R.random()<.7,R.random()<.7)
    x=A.ride(use,date,created='2026-11-01',alighted=ends)
    mixed.append(dict(legs=use,date=date,ends=ends,status=x['status'],dated=x['date'] is not None,hi=x['hi'],
        states=[[l['status'],l['demoted']] for l in x['legs']],edges=sorted([e,p['hi']] for p in x['pieces'] for _,e in p['edges'])))
json.dump(dict(expand=out,picker=pick,rides=pys,scores=scores,mixed=mixed,today=appsim.TODAY),open(os.path.join(appsim.SCRATCH,'build','core_fixture.json'),'w',encoding='utf-8'),ensure_ascii=False)
print(len(out),collections.Counter(x['status'] for x in out),len(pick),len(scores),collections.Counter(x['status'] for x in mixed))
