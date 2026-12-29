# -*- coding: utf-8 -*-
# 표와 표 사이의 기간이 서로 맞는지 보는 감사 (K330~K335). 한 표 안의 순서와 겹침은 audit_db.py가 보고, 여기서는 자식 표의 기간이 부모가 있던 때를 벗어나는 꼴을 본다.
# DB만 읽는 순수 함수라 test_audit_time.py가 값을 하나씩 망가뜨려 시험한다. 앱은 1950-01-01 앞의 날을 받지 않으므로 그 뒤만 본다
import collections
FLOOR='1950-01-01';FAR='9999-12-31'
TITLES={
 'K330a':'선로 연결(route_link·route_link_reverse)의 기간에 제 역이 서지도 않고 지나는 자리(route_stop_select)도 아님',
 'K330b':'선로 연결이 가리키는 상대 역이 연결 기간에 서지도 않고 지나는 자리도 아님',
 'K330c':'그날 계통의 끝인 역에 정차도 지나는 자리도 없음',
 'K331':'색·기호·한 방향 칸의 기간이 그 계통이나 칸이 있던 때를 벗어남',
 'K332':'분모 단위의 길이가 0 이하이거나 나뉜 역의 0 km 칸이 단위로 듦',
 'K333':'노선 이름 기간의 회사가 그때 그 노선의 칸을 운영한 회사(edge_attr)에 없음',
 'K334a':'역 이전의 옛 역과 새 역이 다른 역 묶음인데 판정(invariant_exceptions.json move_group)이 없거나, 쓰지 않는 판정',
 'K334b':'열람 전용 역의 기간에 같은 계통의 같은 노드가 공개 정차로도 있음',
 'K335':'나뉜 역의 계통별 대응(route_node_alias)이 그날 그 계통의 역을 가리키지 않거나 옛 역도 그날 그 계통에 있음',
}
def sub(iv,cov):
    """[f, t)에서 cov의 구간들을 뺀 나머지"""
    out=[iv]
    for a,b in cov:out=[p for f,t in out for p in((f,min(t,a)),(max(f,b),t)) if p[0]<p[1]]
    return out
def run(m,moves=()):
    """{열쇠: [행]}. moves: 묶음이 다른 이설 쌍의 판정 [(옛 역, 새 역, 까닭)]"""
    q=lambda c,*a:[tuple(r) for r in m.execute(c,a)]
    R={k:[] for k in TITLES}
    E={e:(a,b) for e,a,b in q('select id,from_node,to_node from edge')};line=dict(q('select id,line_id from route'))
    at={};gap=collections.defaultdict(list);here=collections.defaultdict(list);node=collections.defaultdict(list);cov=collections.defaultdict(list);life=collections.defaultdict(list);stops=collections.defaultdict(list)
    for r,s,f,t in q('select route_id,seq,valid_from_hi,valid_to_lo from route_stop_gap'):gap[r,s].append((f,t))
    for r,s,n,i,f,t in q('select route_id,seq,node_id,is_stop,valid_from_lo,valid_to_hi from route_stop'):
        at[r,s]=n;v=[(f,t)]
        for g in gap[r,s]:v=[p for x in v for p in sub(x,[g])]
        here[r,s]+=v;node[n]+=v;cov[r,n]+=v;stops[r,n]+=[p+(i,) for p in v]
    # 서지 않는 때의 정체. none·moved는 화면에 없는 자리라 연결도 있을 수 없다. 끝 역 검사에서는 그 자리가 없다고 적은 것도 답이다
    for r,s,n,f,t,style in q('select route_id,seq,node_id,valid_from_lo,valid_to_hi,style from route_stop_select'):
        cov[r,n].append((f,t))
        if style.split('_')[0] in('none','moved'):continue
        here[r,s].append((f,t));node[n].append((f,t))
    for tb,kind,o in(('route_link','kind','other_node'),('route_link_reverse',"'reverse'",'next_stop_node')):
        for r,s,l,k,n,f,t in q(f'select route_id,seq,other_line_id,{kind},{o},valid_from_hi,valid_to_lo from {tb} order by 1,2,3'):
            f=max(f,FLOOR)
            if f>=t:continue
            if x:=sub((f,t),here.get((r,s),())):R['K330a'].append((r,s,at.get((r,s)),k,l,*x[0]))
            if n and (x:=sub((f,t),node.get(n,()))):R['K330b'].append((r,s,k,l,n,*x[0]))
    # ---- 끝 역
    own=collections.defaultdict(list);cells=collections.defaultdict(list);near=collections.defaultdict(list)
    for e,f,t in q("select edge_id,valid_from_hi,valid_to_lo from edge_life where status='open'"):life[e].append((f,t))
    for e,l,f,t in q("select edge_id,line_id,valid_from_hi,valid_to_lo from edge_attr where denominator_class<>'hidden'"):own[e,l].append((f,t))
    for r,e in q('select route_id,edge_id from route_edge order by route_id,seq'):
        for f,t in life[e]:
            for a,b in own[e,line[r]]:
                x=(max(f,a,FLOOR),min(t,b))
                if x[0]<x[1]:
                    cells[r].append(x+(e,))
                    for n in E[e]:near[line[r],n].append(x+(e,r))
    for r,v in cells.items():
        by=collections.defaultdict(list)
        for f,t,e in v:
            for n in E[e]:by[n].append((f,t,e))
        for n,w in by.items():
            for d in sorted({x for p in w for x in p[:2]}|{x for p in cov.get((r,n),()) for x in p if x>FLOOR}):
                es={e for f,t,e in w if f<=d<t}
                if len(es)!=1 or any(a<=d<b for a,b in cov.get((r,n),())):continue
                # 같은 노선의 다른 계통이 그날 이어 받거나(뒤에 연 역에서 옛 선로 계통이 갈라진 자리), 같은 칸을 그 역이 있는 계통도 가지면(빌려 준 끝 칸) 끝이 아니다
                if any(a<=d<b and (g not in es or z!=r and any(p<=d<u for p,u in cov.get((z,n),()))) for a,b,g,z in near[line[r],n]):continue
                R['K330c'].append((r,n,d,*sorted(es)));break
    # ---- 부모가 있던 때
    ed={i:(f,t) for i,f,t in q('select service_id,min(valid_from_lo),max(valid_to_hi) from service_edition group by 1')};el={i:(f,t) for i,f,t in q('select edge_id,min(valid_from_lo),max(valid_to_hi) from edge_life group by 1')}
    for tb,k,par in(('service_hue','service_id',ed),('service_mark','service_id',ed),('edge_one_way','edge_id',el)):
        for i,vf,f,t in q(f'select {k},valid_from,valid_from_lo,valid_to_hi from {tb} order by 1,3'):
            a,b=par.get(i,(FAR,''))
            # 시작을 모르는 줄(NULL)은 처음부터라는 뜻이라 끝만 본다
            if vf is not None and f<a or t>b or f>=b:R['K331'].append((i,tb,f,t,a,b))
    R['K332']+=q("select unit_key,edge_id,m,class from denominator_unit where m<=0 or km<=0 or edge_id in (select edge_id from station_split where edge_id is not null) order by 1")
    ops=collections.defaultdict(list)
    for e,l,o,f,t in q('select edge_id,line_id,operator_id,valid_from_lo,valid_to_hi from edge_attr'):ops[l,o].append((f,t))
    for l,name,o,f,t in q("select line_id,name_ja,operator_id,valid_from_lo,valid_to_hi from line_period where operator_id is not null order by 1,4"):
        if not any(a<t and f<b for a,b in ops.get((l,o),())):R['K333'].append((l,name,o,f,t))
    # ---- 이전 쌍의 묶음, 열람 전용 역
    said={(a,b):w for a,b,w in moves};used=set()
    for a,b,d,g,h in q('select v.old_node,v.new_node,v.moved_on,x.group_id,y.group_id from node_move v join node x on x.id=v.old_node join node y on y.id=v.new_node where x.group_id<>y.group_id order by 1'):
        used.add((a,b))
        if not str(said.get((a,b)) or '').strip():R['K334a'].append((a,b,d,g,h))
    R['K334a']+=[k+('쓰지 않는 판정',) for k in sorted(set(said)-used)]
    for i,r,n,f,t in q('select id,route_id,node_id,valid_from_hi,valid_to_lo from archive_stop where node_id is not null and route_id is not null order by 1'):
        for a,b,s in stops.get((r,n),()):
            if s and max(f or '',a)<min(t or FAR,b):R['K334b'].append((i,r,n,f,t,a,b))
    for r,o,n,f,t in q('select route_id,old_node,new_node,valid_from_hi,valid_to_lo from route_node_alias order by 1,2,3'):
        if f>=t:continue
        if x:=sub((f,t),[p[:2] for p in stops.get((r,n),())]):R['K335'].append((r,o,n,'새 역이 그때 없음',*x[0]))
        if any(max(f,a)<min(t,b) for a,b,_ in stops.get((r,o),()) if b>a):R['K335'].append((r,o,n,'옛 역도 그때 있음',f,t))
    return R
if __name__=='__main__':
    import json,os,sys
    sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
    from common import open_ro
    ROOT=os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    B=sys.argv[1] if len(sys.argv)>1 else os.path.join(ROOT,'build')
    ex=json.load(open(os.path.join(ROOT,'data','overrides','invariant_exceptions.json'),encoding='utf-8'))
    for k,v in run(open_ro(os.path.join(B,'master.sqlite')),[(x['old'],x['new'],x['why']) for x in ex.get('move_group',())]).items():
        print(k,len(v),TITLES[k])
        for r in v[:8]:print('   ',r)
