# -*- coding: utf-8 -*-
# tools/interchange_rules.py 단위 시험. 지어낸 작은 도시로 규칙마다 걸리는 꼴과 걸리지 않는 꼴을 본다.
#   python3 -I tools/test_interchange_rules.py      (tools/all.sh가 부른다)
import os,sqlite3,sys,unittest
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
import interchange_rules as I
DAY='2026-11-20';ON=(None,None,'0001-01-01','9999-12-31')
def city(stops,names,groups=(),links=(),services=(),corridors=(),pairs=()):
    """stops: (노선, 종별, [(역, 위도, 경도, 시작, 끝)]). 시작·끝이 None이면 늘 다닌다"""
    m,n=sqlite3.connect(':memory:'),sqlite3.connect(':memory:');g=dict(groups)
    m.executescript('''create table node(id,group_id);create table line(id,type);create table route(id,line_id);
        create table route_stop(route_id,node_id,is_stop,valid_from_hi,valid_to_lo);create table node_position(node_id,lat,lon);create table platform(node_id,lat,lon);create table platform_line(node_id,line_id,lat,lon);
        create table hub_pair(node_a,node_b,valid_from_lo,valid_to_hi);create table walk_pair(node_a,node_b,valid_from_lo,valid_to_hi);create table track_link(at_node,line_a,line_b,valid_from_lo,valid_to_hi);
        create table service_edition(service_id,edition,valid_from_lo,valid_to_hi);create table service_part(service_id,edition,seq,route_id,from_node,to_node);
        create table through_corridor(id,valid_from_lo,valid_to_hi);create table through_corridor_part(corridor_id,seq,route_id,from_node,to_node);''')
    n.execute('create table name(entity_type,entity_id,lang,text,valid_from_lo,valid_to_lo,valid_from,valid_to,line_id)')
    seen=set()
    for l,t,v in stops:
        m.execute('insert into line values(?,?)',(l,t));m.execute('insert into route values(?,?)',('r'+l,l))
        for x,la,lo,a,b in v:
            m.execute('insert into route_stop values(?,?,1,?,?)',('r'+l,x,a or '0001-01-01',b or '9999-12-31'))
            if x not in seen:m.execute('insert into node values(?,?)',(x,g.get(x,'g'+x)));m.execute('insert into node_position values(?,?,?)',(x,la,lo));seen.add(x)
    for x,t in names.items():n.execute("insert into name values('node',?,'ja',?,null,null,null,null,null)",(x,t))
    for a,b in pairs:m.execute("insert into hub_pair values(?,?,'0001-01-01','9999-12-31')",(a,b))
    for x in links:m.execute("insert into track_link values(?,?,?,'0001-01-01','9999-12-31')",x)
    for own,part,v in (('service_edition','service_part',services),('through_corridor','through_corridor_part',corridors)):
        for i,parts in v:
            m.execute(f"insert into {own} values({'?,0' if own=='service_edition' else '?'},'0001-01-01','9999-12-31')",(i,))
            for k,p in enumerate(parts):m.execute(f"insert into {part} values({'?,0' if own=='service_edition' else '?'},?,?,?,?)",(i,k,*p))
    return I.Net(m,n,DAY)
def spot(x,k=0,a=None,b=None):return (x,35+k*.001,135,a,b)
class Rules(unittest.TestCase):
    def test_ekimae_group(s):
        stops=[('T','tram',[spot('t')]),('R','rail',[spot('r')])];one={'t':'G','r':'G'};names={'t':'松原駅前','r':'松原'}
        s.assertEqual([x[1:3] for x in I.ekimae_together(city(stops,names,one),set())],[('r','t')])
        s.assertEqual(list(I.ekimae_together(city(stops,names),set())),[],'따로 묶은 정류장')
        s.assertEqual(list(I.ekimae_together(city(stops,names,one),{'r'})),[],'옮긴 역의 옛 자리')
        s.assertEqual(list(I.ekimae_together(city(stops,{'t':'松原駅','r':'松原'},one),set())),[],'X駅은 한 묶음이 맞다')
        apart=[('T','tram',[spot('t',0,None,'1950-01-01')]),('R','rail',[spot('r',0,'1950-01-01')])]
        s.assertEqual(list(I.ekimae_together(city(apart,names,one),set())),[],'함께 선 날이 없음')
    def test_eki_apart(s):
        stops=[('T','tram',[spot('t')]),('R','rail',[spot('r')])];names={'t':'松原駅','r':'松原'}
        s.assertEqual([x[:2] for x in I.eki_apart(city(stops,names))],[('t','r')])
        s.assertEqual(list(I.eki_apart(city(stops,names,{'t':'G','r':'G'}))),[])
    def test_unjudged(s):
        stops=[('T','tram',[spot('t'),spot('far',9)]),('R','rail',[spot('r',2)])];names={'t':'本町','r':'城下','far':'港'}
        s.assertEqual([x[:2] for x in I.unjudged(city(stops,names),set())],[('t','r')])
        s.assertEqual(list(I.unjudged(city(stops,names),{frozenset(('t','r'))})),[],'살펴보고 뺀 쌍')
        s.assertEqual(list(I.unjudged(city(stops,names,pairs=[('r','t')]),set())),[],'공식 환승')
        s.assertEqual(list(I.unjudged(city(stops,names,{'t':'G','r':'G'}),set())),[],'한 묶음')
    def test_open_joints(s):
        stops=[('A','tram',[spot('a'),spot('x',1)]),('B','tram',[spot('x',1),spot('b',2)])];names={'a':'甲','x':'辻','b':'乙'};link=[('x','A','B')]
        s.assertEqual([x[:3] for x in I.open_joints(city(stops,names,links=link))],[('gx','A','B')])
        run=[('s',[('rA','a','x'),('rB','x','b')])]
        s.assertEqual(list(I.open_joints(city(stops,names,links=link,services=run))),[])
        s.assertEqual(list(I.open_joints(city(stops,names,links=link,corridors=run))),[])
        ring=[('s',[('rA','x','a'),('rB','b','x')])]
        s.assertEqual(list(I.open_joints(city(stops,names,links=link,services=ring))),[],'도는 계통은 끝과 처음도 이어 달린다')
    def test_suffix(s):
        r=lambda ja,ko,en,src='rule':{'ja':(ja,'hand'),'ko':(ko,'rule'),'en':(en,src)}
        rows={('a',):r('中町（西町北）','나카마치','Nakamachi (Nishicho-kita)'),('b',):r('土居下（仮）','도이시타(임시)','Doishita (temp.)'),('c',):r('大阪梅田','오사카우메다','Osaka-umeda (Hankyu)'),
              ('d',):r('神田（交通局前）','신덴(코츠쿄쿠마에)','Shinden','official'),('e',):r('本町（外宮前）','혼마치(게쿠마에)','Hommachi')}
        s.assertEqual([x[0] for x in I.suffix_dropped(rows)],[('a',),('e',)])
    def test_grade(s):
        rows=[{'line':'l','confidence':c,'src':f'https://example.org ({g})'} for c,g in (('high','low'),('high','high'),('medium','low'),('low','high'),('high','medium'))]+[{'line':'l','confidence':'high','src':'등급 없음'}]
        s.assertEqual([x[0] for x in I.grade_differs(rows)],[0,4])
if __name__=='__main__':unittest.main(verbosity=0)
