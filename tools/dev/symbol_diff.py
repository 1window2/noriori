# -*- coding: utf-8 -*-
# 앞 판에서 보이던 노선 기호가 새 판에서 사라졌는지 두 master DB를 맞대 본다. 계통을 빼거나 이름·범위를 바꾼 판에서 돌린다.
#   python3 -I tools/dev/symbol_diff.py <앞 master.sqlite> <새 master.sqlite>
# 선로 한 칸마다 (칸, 기호, 다는 쪽: 노선·계통)이 확실히 보이는 기간을 모아 앞 판에만 있는 몫을 적는다.
#   칸: 노선이든 계통이든 그 칸 위에서 더는 볼 수 없는 기호. 하나라도 있으면 실패(끝 코드 1)
#   계통: 두 판에 다 있는 계통이 잃은 기호. 이것도 실패
#   뺀 계통: 계통이 없어져 정식 노선의 기호로만 보이는 것. 알리기만 한다
import collections,sqlite3,sys
def cut(a,b):
    """기간 목록 a에서 b를 뺀 나머지"""
    out=[]
    for x,y in a:
        for p,q in sorted(b):
            if q<=x or p>=y:continue
            if p>x:out.append((x,p))
            x=max(x,q)
            if x>=y:break
        if x<y:out.append((x,y))
    return out
def load(p):
    m=sqlite3.connect(f'file:{p}?mode=ro',uri=True);E=collections.defaultdict(list);Q=collections.defaultdict(dict);L=collections.defaultdict(list)
    for r,e,a,b in m.execute('select r.route_id,r.edge_id,s.seq,t.seq from route_edge r join edge g on g.id=r.edge_id join route_stop s on s.route_id=r.route_id and s.node_id=g.from_node join route_stop t on t.route_id=r.route_id and t.node_id=g.to_node'):E[r].append((e,min(a,b),max(a,b)))
    for r,s,x in m.execute('select route_id,seq,node_id from route_stop'):Q[r][x]=s
    for i,l in m.execute('select id,line_id from route'):L[l].append(i)
    def edges(r,a,b):
        if a is None:return {e for e,_,_ in E[r]}
        p,q=sorted((Q[r][a],Q[r][b]));return {e for e,x,y in E[r] if p<=x and y<=q}
    out=collections.defaultdict(list)
    q='route_id,from_node,to_node,valid_from_hi,valid_to_lo,emblem from {} where emblem is not null'
    for o,r,a,b,x,y,g in m.execute('select line_id,'+q.format('line_color')):
        for r_ in ([r] if r else L[o]):
            for e in edges(r_,a,b):out[e,g,o].append((x,y))
    parts=collections.defaultdict(list)
    for i,x,y,r,a,b in m.execute('select p.service_id,e.valid_from_hi,e.valid_to_lo,p.route_id,p.from_node,p.to_node from service_part p join service_edition e on e.service_id=p.service_id and e.edition=p.edition'):parts[i].append((x,y,r,edges(r,a,b)))
    for o,r,a,b,x,y,g in m.execute('select service_id,'+q.format('service_color')):
        for p,q_,r_,es in parts[o]:
            if r and r!=r_ or max(x,p)>=min(y,q_):continue
            for e in es&edges(r_,a,b) if r else es:out[e,g,o].append((max(x,p),min(y,q_)))
    return out,set(parts)
def main(old,new):
    (A,sa),(B,sb)=load(old),load(new);bad=0
    byA,byB=collections.defaultdict(list),collections.defaultdict(list)
    for (e,g,o),v in A.items():byA[e,g]+=v
    for (e,g,o),v in B.items():byB[e,g]+=v
    lost=collections.defaultdict(set)
    for (e,g),v in byA.items():
        for x in cut(v,byB.get((e,g),[])):lost['칸',g,x].add(e)
    for (e,g,o),v in A.items():
        for x in cut(v,B.get((e,g,o),[])):lost['뺀 계통' if o in sa-sb else '계통' if o in sa else '노선',g+' '+o,x].add(e)
    for (k,g,x),es in sorted(lost.items(),key=str):bad+=k!='뺀 계통';print(k,g,'~'.join(x),len(es),'칸')
    print('기호가 붙은 (칸, 기호)',len(byA),'→',len(byB),'· 사라진 것',bad);return 1 if bad else 0
if __name__=='__main__':sys.exit(main(*sys.argv[1:3]))
