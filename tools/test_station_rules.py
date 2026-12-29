# -*- coding: utf-8 -*-
# tools/station_rules.py 단위 시험. 지어낸 작은 도시로 규칙마다 걸리는 꼴과 걸리지 않는 꼴을 본다.
#   python3 -I tools/test_station_rules.py      (tools/all.sh가 부른다)
import os,sys,unittest
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
import station_rules as S
from test_interchange_rules import city,spot
ON='9999-12-31'
def town(stops,names,groups=(),pairs=(),hubs=(),moves=(),own=(),walks=()):
    """pairs: (역, 역, 시작, 끝, 근거). hubs: 환승역 → 역들. own: (역, 노선, 이름, 시작, 끝)"""
    net=city(stops,names,groups);m,n=net.m,net.names_db
    m.executescript('''drop table hub_pair;create table hub_pair(node_a,node_b,valid_from,valid_to,valid_from_lo,valid_to_hi,basis);drop table walk_pair;create table walk_pair(node_a,node_b,m,valid_from_lo,valid_to_hi);
        create table station_platform(hub_id,node_id);create table node_move(old_node,new_node,moved_on);create view route_stop_period as select * from route_stop;''')
    m.executemany('insert into hub_pair values(?,?,?,?,?,?,?)',[(a,b,x or '',y or '',x or '0001-01-01',y or ON,'["'+w+'"]') for a,b,x,y,w in pairs])
    m.executemany("insert into walk_pair values(?,?,?,'0001-01-01','9999-12-31')",walks)
    m.executemany('insert into station_platform values(?,?)',[(h,x) for h,v in hubs for x in v]);m.executemany('insert into node_move values(?,?,?)',moves)
    n.executemany("insert into name values('node',?,'ja',?,?,?,?,?,?)",[(x,t,a,b,a,b,l) for x,l,t,a,b in own])
    # 이름은 처음에 한 번 읽으므로 다시 만든다
    return type(net)(m,n,'2026-11-20')
def two(k=0,a=None,b=None):return [('T','tram',[spot('t',k,a,b)]),('R','rail',[spot('r')])]
class Rules(unittest.TestCase):
    def test_split_hubs(s):
        stops=[('A','rail',[spot('a')]),('B','rail',[spot('b',4)]),('T','tram',[spot('t',2,None,'1968-01-01')])];names={'a':'桜道','b':'桜道','t':'桜道'};hub=[('h','abt')]
        past=[('a','t',None,'1968-01-01','hand'),('b','t',None,'1968-01-01','hand')]
        s.assertEqual([x[:2] for x in S.split_hubs(town(stops,names,pairs=past,hubs=hub))],[('h',['a','b'])],'끝난 환승이 다리')
        s.assertEqual(list(S.split_hubs(town(stops,names,pairs=past+[('a','b',None,None,'official')],hubs=hub))),[],'오늘 유효한 환승')
        s.assertEqual(list(S.split_hubs(town(stops,names,{'a':'G','b':'G'},past,hub))),[],'같은 역 묶음')
        s.assertEqual(list(S.split_hubs(town(stops,names,pairs=past,hubs=[('h','at'),('k','b')]))),[],'따로 그림')
    def test_nearer_namesake(s):
        stops=[('A','rail',[spot('a',6)]),('B','rail',[spot('b')]),('T','tram',[spot('t',1)])];names={x:'桜道' for x in 'abt'}
        f=lambda g,n=names:[x[0] for x in (lambda net:S.nearer_namesake(net,S.positions(net.m)))(town(stops,n,g))]
        s.assertEqual(f({'t':'G','a':'G'}),['t']);s.assertEqual(f({'t':'G','b':'G'}),[]);s.assertEqual(f({}),[],'홀로 묶인 역');s.assertEqual(f({'t':'G','a':'G'},{**names,'b':'梅道'}),[],'다른 이름')
    def test_split_names(s):
        stops=[('A','rail',[spot('x')]),('B','rail',[spot('x')])];names={'x':'上原'};f=lambda own,st=stops:[x[0] for x in S.split_names(town(st,names,own=own),'1950-01-01')]
        s.assertEqual(f([('x','A','電鉄上原','1955-01-01','1972-01-01')]),['x'])
        s.assertEqual(f([('x','A','電鉄上原','1940-01-01','1949-01-01')]),[],'기록하지 않는 때')
        s.assertEqual(f([('x','A','上原仮乗降場','1955-01-01','1972-01-01')]),[],'덧말만 다름')
        s.assertEqual(f([('x','A','電鉄上原','1955-01-01','1972-01-01')],[stops[0],('B','rail',[spot('x',0,'1980-01-01')])]),[],'함께 선 날이 없음')
    def test_far_same_group(s):
        f=lambda w,k=5:list(S.far_same_group(*(lambda net:(net,S.positions(net.m)))(town(two(k),{'t':'浜','r':'浜'},{'t':'G','r':'G'},[('r','t',None,None,w)]))))
        s.assertEqual([x[:2] for x in f('same_group')],[('r','t')]);s.assertEqual(f('official'),[],'공식 환승');s.assertEqual(f('same_group',2),[],'가까움')
    def test_ekimae_ever(s):
        one={'t':'G','r':'G'};f=lambda own,g=one,old=(),n={'t':'松原','r':'松原'},st=None:[x[1:3] for x in S.ekimae_ever(town(st or two(),n,g,own=own),set(old))]
        past=[('t',None,'松原駅前',None,'1960-01-01')]
        s.assertEqual(f(past),[('r','t')],'뒤에 같은 이름이 된 정류장도 본다');s.assertEqual(f(past,{}),[],'따로 묶음');s.assertEqual(f(past,old={'t'}),[],'옮긴 역')
        s.assertEqual(f([]),[]);s.assertEqual(f([],n={'t':'松原駅','r':'松原'}),[('r','t')],'X駅도 판정 행을 둔다')
        s.assertEqual(f([('t',None,'松原駅前','1970-01-01','1980-01-01')],st=two(0,None,'1965-01-01')),[],'그 이름일 때는 서지 않음')
    def test_dead_moves(s):
        s.assertEqual([x[0] for x in S.dead_moves(town(two(),{'t':'甲','r':'乙'},moves=[('gone','r','1932-01-01'),('t','r','1960-01-01')]))],['gone'])
    def test_near_unjudged(s):
        names={'t':'甲','r':'乙'};f=lambda net,out=():[x[:2] for x in S.near_unjudged(net,out)]
        s.assertEqual(f(town(two(2),names)),[('r','t')]);s.assertEqual(f(town(two(5),names)),[],'멂');s.assertEqual(f(town(two(2),names),{frozenset('rt')}),[],'판정 행')
        s.assertEqual(f(town(two(2),names,pairs=[('r','t',None,None,'official')])),[],'환승');s.assertEqual(f(town(two(2),names,walks=[('r','t',200)])),[],'도보환승')
        s.assertEqual(f(town(two(2),names,pairs=[('r','t',None,'1980-01-01','official')])),[('r','t')],'끝난 환승은 판정이 아님')
        s.assertEqual(f(town([('T','tram',[spot('t'),spot('r',2)])],names)),[],'같은 노선의 이웃')
    def test_short_walks(s):
        f=lambda d:[x[:2] for x in (lambda net:S.short_walks(net,S.positions(net.m)))(town(two(3),{'t':'甲','r':'乙'},walks=[('r','t',d)]))]
        s.assertEqual(f(100),[('r','t')]);s.assertEqual(f(300),[])
    def test_no_position(s):
        net=town(two(0,None,'1960-01-01'),{'t':'甲','r':'乙'});pos=S.positions(net.m)
        s.assertEqual(S.no_position(net,pos),[]);pos.pop('t');s.assertEqual(S.no_position(net,pos),[],'폐역');pos.pop('r');s.assertEqual(S.no_position(net,pos),[('r','乙')])
    def test_dots(s):
        net=town(two(3,None,'1960-01-01'),{'t':'甲','r':'乙'},moves=[('t','r','1960-01-01')]);pos=S.positions(net.m);here,there=pos['r'],pos['t']
        s.assertEqual([x[0] for x in S.moved_off({'t':here},pos,{'t'})],['t']);s.assertEqual(list(S.moved_off({'t':there},pos,{'t'})),[]);s.assertEqual(list(S.moved_off({'t':here},pos,set())),[],'예외로 적지 않은 역')
        s.assertEqual([x[0] for x in S.shadowed(net,{'t':here,'r':here},pos)],['t']);s.assertEqual(list(S.shadowed(net,pos,pos)),[])
        s.assertEqual([x[0] for x in S.drawn_at_old(net,{'r':there},pos,set())],['r']);s.assertEqual(list(S.drawn_at_old(net,{'r':here},pos,set())),[]);s.assertEqual(list(S.drawn_at_old(net,{'r':there},pos,{'r'})),[],'환승역 배치')
        live=town(two(3),{'t':'甲','r':'乙'})
        s.assertEqual([x[:2] for x in S.same_dot(live,{'t':here,'r':here},set())],[('r','t')]);s.assertEqual(list(S.same_dot(live,pos,set())),[]);s.assertEqual(list(S.same_dot(live,{'t':here,'r':here},{'t'})),[])
if __name__=='__main__':unittest.main(verbosity=1)
