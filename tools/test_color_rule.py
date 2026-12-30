# -*- coding: utf-8 -*-
# 노선 색 규칙(docs/rules/line-colour.md, tools/color_rule.py·color_table.py)의 시험. 지어낸 노선 하나로 단계마다 본다. DB는 읽지 않는다
import sqlite3,sys,os
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
import color_table as ct,colors
DAY='2020-01-01';FAILED=[]
def eq(got,want,what):
    if got!=want:FAILED.append((what,got,want))
def fact(about,color=None,who='operator',conf='high',**k):
    x=dict(about=about,who=who,confidence=conf,src='자료',read_on='2026-12-23',**{('from' if a=='from_' else a):b for a,b in k.items()})
    if about!='service':x.setdefault('line','L')
    if color:x['color']='#'+color
    return x
part=lambda a,b:dict(route='R',from_='n%d'%a,to='n%d'%b)
# 노선 L, 계통 R: 역 n0..n6, 칸 0..5. 회사 A(1987-04-01까지)와 B. 운행 계통 s_all은 모든 역, s_fast는 n0·n3·n6에 선다
def net(tram=False,more=()):
    d=sqlite3.connect(':memory:');E='9999-12-31';q=d.execute
    for s in ('line(id,type,rule_class)','route(id,line_id)','route_stop(route_id,seq,node_id,is_stop,valid_from_lo,valid_to_hi)','route_edge(route_id,seq,edge_id)','edge(id,from_node,to_node)','edge_life(edge_id,valid_from_lo,valid_to_hi,status)',
              'edge_attr(edge_id,line_id,operator_id,valid_from_lo,valid_to_hi)','service_part(service_id,edition,seq,route_id,from_node,to_node)','service_stop(service_id,edition,node_id)','service_edition(service_id,edition,valid_from_lo,valid_to_hi,all_stops)'):q('create table '+s)
    q('insert into line values (?,?,?)',('L','tram' if tram else 'rail','normal'));q('insert into route values (?,?)',('R','L'))
    for i in range(7):q('insert into route_stop values (?,?,?,1,?,?)',('R',i,'n%d'%i,'1900-01-01',E))
    for i in range(6):
        q('insert into route_edge values (?,?,?)',('R',i,'e%d'%i));q('insert into edge values (?,?,?)',('e%d'%i,'n%d'%i,'n%d'%(i+1)));q('insert into edge_life values (?,?,?,?)',('e%d'%i,'1900-01-01',E,'open'))
        q('insert into edge_attr values (?,?,?,?,?)',('e%d'%i,'L','A','1900-01-01','1987-04-01'));q('insert into edge_attr values (?,?,?,?,?)',('e%d'%i,'L','B','1987-04-01',E))
    for s,every in (('s_all',1),('s_fast',0)):
        q('insert into service_edition values (?,0,?,?,?)',(s,'2000-01-01',E,every));q('insert into service_part values (?,0,0,?,?,?)',(s,'R','n0','n6'))
    for n in ('n0','n3','n6'):q('insert into service_stop values (?,0,?)',('s_fast',n))
    for s in more:q(s)
    return ct.Net(d)
def table(rows,names=(),company=(),tram=False,called=()):return ct.Table(net(tram),dict(rows=rows,names=list(names)),dict(rows=list(company)),'1950-01-01',called=called)
def at(t,i,day=DAY):
    got=[(h,k) for _,r,a,b,f,u,h,k,*_ in t.hues if t.net.span(r,a,b)[0]<=i<t.net.span(r,a,b)[1] and (f or '0000')<=day<('9999-12-31' if u=='ongoing' else u)]
    return got[0] if len(got)==1 else got
firm=lambda op,c,**k:dict(operator=op,color='#'+c,basis='mark',mark_colors=1,own_file=True,confidence='high',src='자료',read_on='2026-12-23',**k)
name=lambda n,a,b,**k:dict(name=n,line='L',route='R',**{'from':'n%d'%a,'to':'n%d'%b},basis='구간 이름',src='자료',**k)
RED,BLUE,GREEN,GOLD='AA0000','0000AA','00AA00','AAAA00'
# 칸의 순번이 정차 순번과 어긋나도(목록 끝의 옛 선로 x: n2–n4, 1960-01-01에 e2·e3으로 옮김) 양 끝 역으로 자리를 찾는다
old=net(more=("insert into edge values ('x','n2','n4')","insert into route_edge values ('R',6,'x')","insert into edge_life values ('x','1900-01-01','1960-01-01','open')",
    "insert into edge_attr values ('x','L','A','1900-01-01','1960-01-01')","update edge_life set valid_from_lo='1960-01-01' where edge_id in ('e2','e3')"))
eq([old.edge['R'].get(i) for i in range(7)],[['e0'],['e1'],['e2','x'],['e3','x'],['e4'],['e5'],None],'여러 역을 건너뛴 옛 선로는 그 사이 자리 모두에')
eq(old.owned('R',2)[0],('1900-01-01','1960-01-01','A'),'옛 선로의 때도 그 자리의 때')
# 1단계: 구간 > 구간 이름 > 노선 전체
t=table([fact('line',RED),fact('stretch',BLUE,**part(0,2)),fact('stretch_name',GREEN,name='X',**part(1,4))],[name('X',1,4)])
eq([at(t,i)[0] for i in range(6)],[BLUE,BLUE,GREEN,GREEN,RED,RED],'구간, 구간 이름, 노선 전체의 차례');eq(t.unruled(),[],'모든 칸에 한 줄')
eq(t.own,[('L',None,'ongoing',RED)],'노선 전체의 색은 색이 여럿인 노선에만')
eq(table([fact('line',RED)]).own,[],'색이 하나인 노선에는 노선 전체의 색 줄이 없음')
# 회사 자료 > 목록 > 문서의 칸
eq(at(table([fact('stretch',BLUE,who='list',**part(0,6)),fact('line',RED)]),0),(RED,'line'),'회사의 노선 색이 목록의 구간 색보다 앞')
eq(at(table([fact('line',RED,who='article',conf='low')]),0),(RED,'article'),'문서의 칸만 있으면 그 색')
eq(at(table([fact('line',RED,who='article',conf='low'),fact('stretch',BLUE,**part(4,6))]),0),(None,'none'),'한 구간이라도 더 나은 자료가 있으면 문서의 칸을 쓰지 않음')
# 회사가 색을 주지 않음
no=lambda **k:fact('uncoloured',map_colors_others=True,**k)
eq(at(table([no(),fact('line',RED,who='list')],company=[firm('B',GOLD)]),0),(GOLD,'company'),'회사 지도에서 색이 없으면 목록을 건너뜀')
t=table([no(**part(4,6)),fact('line',RED)],company=[firm('B',GOLD)]);eq([at(t,3)[0],at(t,4)[0]],[RED,GOLD],'구간에 색이 없다는 말이 노선 전체의 색을 이김')
eq(at(table([dict(no(),map_colors_others=False),fact('line',RED,who='list')]),0),(RED,'line'),'아무 노선에도 색을 주지 않는 지도는 말하지 않음')
eq(at(table([dict(no(**part(0,6)),inside_map=False),fact('line',RED)]),0),(RED,'line'),'지도 구역 밖은 말하지 않음')
# 묶은 색, 지나가는 계통
eq(at(table([fact('shared',RED)]),0),(None,'none'),'여러 노선을 묶은 색은 쓰지 않음')
eq(at(table([fact('service',RED,service='s_fast',line='L',**part(0,6))]),0),(None,'none'),'빠른 계통의 색은 노선 색이 아님')
s=[fact('service',RED,service='s_fast',line='L',**part(0,6)),fact('service',BLUE,service='s_all',line='L',**part(0,6))]
eq(at(table(s),0),(BLUE,'single_service'),'모든 역에 서는 하나뿐인 계통');eq(at(table(s,tram=True),0),(None,'none'),'노면전차의 번호는 노선을 물들이지 않음')
eq(at(table(s),0,'1999-12-31'),(None,'none'),'계통이 없던 날')
eq(at(table([fact('line',RED,who='list'),fact('stretch',GREEN,**part(0,5)),no(**part(5,6)),*s]),5),(None,'none'),'중간역이 없는 구간에는 하나뿐인 계통의 색을 쓰지 않음')
# 날짜
t=table([fact('line',RED)],company=[firm('A',GREEN),firm('B',GOLD)]);eq(at(t,0,'1960-01-01'),(RED,'line'),'시작을 모르는 제 색은 회사가 바뀌어도 이어짐')
eq([x[8] for x in t.hues],[0],'시작 모름을 남김')
t=table([],company=[firm('B',GOLD)]);eq([at(t,0,'1987-03-31'),at(t,0,'1987-04-01')],[(None,'none'),(GOLD,'company')],'회사 색은 그 회사와 날짜에만')
eq(at(table([],company=[firm('B',GOLD,in_use='not_shown')]),0),(None,'none'),'그때 쓰이지 않은 회사 색')
t=table([fact('line',RED,valid_to='2000-01-01'),fact('line',BLUE)]);eq([at(t,0,'1990-01-01')[0],at(t,0)[0]],[RED,BLUE],'옛 색이 끝난 날부터 새 색')
t=table([fact('stretch_name',GREEN,name='X',**part(0,3))],[name('X',0,3,valid_from='1990-01-01',valid_to='2010-01-01')]);eq([at(t,0,d)[0] for d in ('1960-01-01','2000-01-01','2015-01-01')],[GREEN,GREEN,None],'이름이 생기기 전은 이어지고 없어진 뒤는 아님')
t=table([fact('stretch_name',GREEN,name='X',**part(0,3))],[name('X',0,3,valid_from='1990-01-01',name_from='1970-01-01')]);eq([at(t,0,d)[0] for d in ('1960-01-01','1980-01-01')],[GREEN,None],'이름이 다른 구간에만 있던 때는 아님')
# 같은 자리에 둘
eq(at(table([fact('line',RED,conf='medium'),fact('line',BLUE)]),0),(BLUE,'line'),'확실도가 높은 쪽')
eq(at(table([fact('line',RED,doc_date='2010-01-01'),fact('line',BLUE,doc_date='2020')]),0),(BLUE,'line'),'나중 문서')
t=table([fact('line',RED),fact('line',BLUE)]);eq(at(t,0),(None,'none'),'그래도 둘이면 정하지 않음');eq(bool(t.unruled()),True,'정하지 못한 두 색은 오류')
eq(at(table([fact('stretch_name',RED,name='X',doc_date='2020',**part(0,6)),fact('stretch_name',BLUE,name='Y',doc_date='2010',**part(0,6))],[name('X',0,6),name('Y',0,6)]),0),(None,'none'),'다른 이름 둘은 날짜로 고르지 않음')
xy=[fact('stretch_name',RED,name='X',**part(0,6)),fact('stretch_name',BLUE,name='Y',**part(0,6)),no(),fact('line',GREEN,who='list')]
eq(at(table(xy,[name('X',0,6),name('Y',0,6)]),0),(None,'none'),'이름 둘이 남아도 회사가 노선에 색을 주지 않았으면 목록을 쓰지 않음')
# 지도 끝, 지정, 계통
t=table([fact('stretch',BLUE,past_map_edge=True,**part(0,3)),fact('line',RED,who='list',conf='medium')]);eq([at(t,i)[0] for i in (0,5)],[BLUE,BLUE],'지도 끝을 넘어 한 색인 범위까지')
eq(at(table([dict(fact('pinned',GREEN),why='까닭',decided_on='2026-12-23'),fact('line',RED)]),0),(GREEN,'pinned'),'지정이 모든 단계보다 앞')
lone=dict(fact('service',RED,service='s_fast'),map_colors_others=False);pick=lambda *v:[(x[1],x[2],x[3]) for x in table(v).services]
eq(pick(lone),[(None,'ongoing',RED)],'노선 하나만 그린 그림이라도 다른 자료가 없으면 그 색')
eq(pick(lone,fact('service',GREEN,service='s_fast',map_colors_others=True)),[(None,'ongoing',GREEN)],'노선 하나만 그린 그림의 색은 다른 노선까지 칠한 지도의 색을 이기지 못함')
eq(pick(lone,fact('service',GREEN,service='s_fast',valid_to='2005-01-01'),fact('service',BLUE,service='s_fast')),[(None,'2005-01-01',GREEN),('2005-01-01','ongoing',BLUE)],'색이 바뀐 뒤에도 그림의 색은 끼어들지 않음')
eq(pick(fact('service',GREEN,service='s_fast',valid_to='1999-01-01'),fact('service',BLUE,service='s_fast',valid_from='1999-01-01')),[('2000-01-01','ongoing',BLUE)],'계통이 다니기 전(2000-01-01 앞)의 색은 싣지 않고 걸친 색은 다닌 때로 자름')
eq(at(table([dict(fact('line',RED),map_colors_others=False),fact('line',GREEN)]),0),(GREEN,'line'),'노선의 색에도 같은 규칙')
t=table([fact('service',RED,service='s_fast')]);eq([(x[0],x[3]) for x in t.services],[('s_fast',RED)],'색을 적지 않은 계통에는 줄이 없음(달리는 구간의 색)')
# 제 색 줄이 없는 계통은 양 끝의 괄호를 뺀 제 이름의 제 색을 전 구간에 쓴다. 이름은 노선, 구간, 다른 계통의 것이고 그 위를 실제로 달려야 한다
S,L=lambda x,*p:('service','s_fast',x)+(p or (None,None)),lambda x,*p:('line','L',x)+(p or (None,None));hue=lambda t:[(x[0],x[1],x[2],x[3]) for x in t.services if x[0]=='s_fast']
two=[fact('stretch_name',GREEN,name='甲線',**part(0,3)),fact('line',RED)];gap=[fact('stretch_name',GREEN,name='甲線',**part(0,3))]
eq(hue(table(two,[name('甲線',0,3)],called=[S('甲線（一–二）')])),[('s_fast',None,'ongoing',GREEN)],'구간의 이름을 쓰는 계통')
eq(hue(table(two,[name('甲線',0,3)],called=[S('甲線')])),[('s_fast',None,'ongoing',GREEN)],'괄호가 없는 이름도 같음')
eq([hue(table(two,[name('甲線',0,3)],called=[S(x)])) for x in ('乙線（一–二）','甲線（本町線）')],[[],[]],'이름이 다르거나 괄호가 양 끝이 아님')
eq(hue(table(two,[name('甲線',0,3),name('甲線',3,6)],called=[S('甲線（一–二）')])),[],'이름의 구간마다 색이 다르면 그대로')
eq([hue(table(gap,[name('甲線',0,4)],company=c,called=[S('甲線（一–二）')])) for c in ((),[firm('A',GOLD),firm('B',GOLD)])],[[],[]],'한 구간이라도 회색이나 회사 색이면 그대로')
eq([hue(table(r,[name('甲線',0,3)],called=[S('L線（一–二）'),L('会社L線')]+o)) for r,o in ((gap+[fact('line',GREEN)],[('official','L','L線',None,None)]),(two,[('official','L','L線',None,None)]))],[[],[]],'회사 이름을 뗀 정식 이름: 이미 그 색, 두 색')
eq(hue(table([fact('line',RED)],called=[S('L線（一–二）'),L('L線')])),[],'이미 모두 그 색이면 줄이 없음')
eq(hue(table(two+[fact('service',BLUE,service='s_fast',valid_to='2005-01-01')],[name('甲線',0,3)],called=[S('甲線（一–二）')])),[('s_fast',None,'2005-01-01',BLUE)],'제 색 줄이 있으면 옛 줄이라도 그것만')
eq(hue(table([fact('line',RED,who='article',conf='low'),fact('service',BLUE,service='s_all')],[name('乙線',0,3)],called=[S('乙線（一–二）')])),[],'문서의 색 칸은 다른 노선 위까지 가져가지 않음')
eq(hue(table(two,[name('甲線',0,3,valid_from='2005-01-01',valid_to='2010-01-01')],called=[S('甲線（一–二）')])),[('s_fast','2005-01-01','2010-01-01',GREEN)],'그 이름을 쓰는 날에만')
eq(hue(table(two,[name('甲線',0,3)],called=[S('乙線（一–二）',None,'2008-01-01'),S('甲線（一–二）')])),[('s_fast','2008-01-01','ongoing',GREEN)],'계통이 그 이름을 쓰던 날에만')
eq(hue(table([fact('line',RED),fact('service',BLUE,service='s_all')],called=[S('甲線（一–二）'),('service','s_all','甲線（一–三）',None,None)])),[('s_fast','2000-01-01','ongoing',BLUE)],'같은 이름을 쓰는 다른 계통의 색')
far=net();far.over['R']=[x for x in far.over['R'] if x[2]=='s_fast'];eq(hue(ct.Table(far,dict(rows=[fact('line',RED),fact('service',BLUE,service='s_all')],names=[]),dict(rows=[]),'1950-01-01',called=[S('甲線（一–二）'),('service','s_all','甲線',None,None)])),[],'같은 이름이라도 함께 달리지 않으면 남의 색')
# 기호도 같은 규칙이다: 제 줄이 없는 계통은 제 이름의 기호를 받는다
mk=lambda i,c,*p,**k:(i,)+(p or (None,)*3)+(k.get('f'),k.get('u','ongoing'),c,None,c and 'm_'+c,'자료');K=lambda x,*p:('service','s_all',x)+(p or (None,None))
def marks(lines,services=(),called=(),names=(),n=None):return [x[:4]+(x[5],) for x in ct.Table(n or net(),dict(rows=[],names=list(names)),dict(rows=[]),'1950-01-01',called=called).marks_by_name(lines,list(services)) if x[0]=='s_fast']
lone=[S('L線（一–二）'),L('L線')]
eq(marks([mk('L','X')],called=lone),[('s_fast',None,'ongoing','X','m_X')],'노선의 이름을 쓰는 계통의 기호')
eq(marks([mk('L','X',f='[2015-01-01..2015-02-01]',u='2018-01-01')],called=lone),[('s_fast','[2015-01-01..2015-02-01]','2018-01-01','X','m_X')],'기간은 받은 줄의 글 그대로')
eq([marks(v,called=lone) for v in ([mk('L','X'),mk('L',None,'R','n0','n2')],[mk('L','X'),mk('L','Y','R','n0','n2')],[mk('L',None)],[])],[[]]*4,'기호 없는 구간이 있거나 기호가 둘이거나 없음')
# 글자 없는 그림 기호(신칸센)도 받는다. 1.3.0 앞에는 글자만 보아 上越新幹線 계통에 그림이 없었다
pic=lambda i,e,*p:(i,)+(p or (None,)*3)+(None,'ongoing',None,None,e,'자료')
eq(marks([pic('L','train')],called=lone),[('s_fast',None,'ongoing',None,'train')],'글자 없는 그림만 있는 노선의 이름')
eq([marks(v,called=lone) for v in ([pic('L','east','R','n0','n2'),pic('L','west','R','n2','n6')],[pic('L','train'),mk('L',None,'R','n0','n2')])],[[]]*2,'그림이 둘이거나 그림 없는 구간이 있음')
eq(marks([mk('L','X')],[mk('s_fast','Z',u='1990-01-01')],lone),[],'제 줄이 있으면 옛 줄이라도 그것만')
eq(marks([mk('L','X')],called=[S('乙線（一–二）'),L('L線')]),[],'이름이 다름')
eq(marks([mk('L','X','R','n0','n3')],called=[S('甲線（一–二）')],names=[name('甲線',0,3,valid_from='2005-01-01',valid_to='2010-01-01')]),[('s_fast','2005-01-01','2010-01-01','X','m_X')],'구간의 이름, 그 이름을 쓰는 날에만')
eq(marks([],[mk('s_all','X')],[S('甲線（一–二）'),K('甲線（一–三）')])[0][3:],('X','m_X'),'같은 이름을 쓰는 다른 계통의 기호')
eq(marks([],[mk('s_all','X','R','n0','n3')],[S('甲線（一–二）'),K('甲線（一–三）')]),[],'그 계통의 구간에만 붙은 기호')
eq(marks([],[mk('s_all','X')],[S('甲線（一–二）'),K('甲線')],n=far),[],'같은 이름이라도 함께 달리지 않으면 남의 기호')
# 찾아보지 않은 노선과 회사: 다니는 노선은 기준일로 가른다. 못 찾았다는 줄이 있으면 찾아본 것이다
no_facts=dict(rows=[],names=[]);nobody=dict(rows=[],not_found=[]);grey=[('R','n0','n6','0000-01-01','9999-12-31')]
eq(ct.unsearched(net(),grey,no_facts,nobody,DAY),(['L'],[],['A','B']),'줄이 없는 현행 노선')
gone=net();gone.life={e:[('1900-01-01','1980-01-01')] for e in gone.life};eq(ct.unsearched(gone,grey,no_facts,nobody,DAY),([],['L'],['A']),'끝난 노선과 그때의 회사')
eq(ct.unsearched(net(),[],dict(rows=[fact('not_found')]),nobody,DAY),([],[],[]),'못 찾았다는 줄이 있는 노선')
eq(ct.unsearched(net(),[('R','n0','n6','0000-01-01','1987-04-01')],no_facts,dict(rows=[],not_found=[dict(operator='A')]),DAY)[2],[],'회색이던 때의 회사만')
# 칸 검사
bad=lambda x:bool(colors.fact_bad(x));eq([bad(fact('line',RED)),bad(dict(fact('line',RED),src='')),bad(fact('line',RED,valid_from='2000-01-01')),bad(fact('pinned',RED)),bad(fact('uncoloured'))],[False,True,True,True,True],'사실 줄의 칸 검사')
eq([bool(colors.company_bad(firm('B',RED))),bool(colors.company_bad(dict(firm('B',RED),mark_colors=2))),bool(colors.company_bad(dict(firm('B',RED),own_file=False)))],[False,True,True],'색이 2개인 표식이나 남의 파일은 회사 색이 아님')
# 빈 표나 칸이 빈 줄은 걸린다
_f=dict(rows=[fact('line',RED)],names=[name('X',0,1)]);_c=dict(rows=[firm('B',RED)],not_found=[dict(operator='A',why='까닭',read_on='2026-12-23')])
eq(colors.color_problems(_f,_c),[],'온전한 색 표')
# 목록 문서의 列車種別案内色 표는 노선 색의 근거가 아니다(1.3.0: 西鉄 天神大牟田線에 Nライナー의 색)
_at=lambda n:bool(colors.fact_bad(dict(fact('line',RED,who='list'),src=f'jawiki 日本の鉄道ラインカラー一覧 oldid 111206322, section X, line {n}')))
eq([_at(2682),_at(2675),_at(2674),_at(3106)],[True,True,False,False],'열차 종별 안내색 표의 줄')
for d,k in ((_f,'rows'),(_f,'names'),(_c,'rows'),(_c,'not_found')):e={**d,k:[]};eq(bool(colors.color_problems(*((e,_c) if d is _f else (_f,e)))),True,'빈 표 '+k)
for k in ('operator','why','read_on'):eq(bool(colors.color_problems(_f,{**_c,'not_found':[dict(_c['not_found'][0],**{k:''})]})),True,'찾지 못한 회사 줄의 빈 칸 '+k)
# 기호 행에는 색이 없다: 색 칸이 다시 생기면 컴파일이 멈춘다(tools/colors.py STRAY). 기호를 쓰지 않는 구간과 기호 없는 안내 구간에는 근거가 있어야 한다
eq([colors.stray({'line':'l_a',k:'#112233'}) for k in ('code','color','color_src','color_unused','own_color')],[[],['color'],['color_src'],['color_unused'],['own_color']],'기호 행의 색 칸')
sec=dict(route='r_a',to='n_b',no_code=True,no_code_src='노선도 (high)');sec['from']='n_a';mbad=lambda x:any(b for *_,b in colors.check(x,'line'))
eq([mbad(sec),mbad(dict(sec,code='A',code_src='노선도 (high)')),mbad(dict(sec,no_code_src='')),mbad(dict(no_code=True,no_code_src='노선도 (high)'))],[False,True,True,True],'기호를 쓰지 않는 구간')
eq([any(b for *_,b in colors.check(dict(x,pictogram='train',pictogram_src='안내판'),k)) for x,k in ((dict(),'line'),(dict(),'service'),(dict(route='r_a',to='n_b',**{'from':'n_a'}),'service'))],[False,True,False],'글자 없는 기호는 노선 행과 계통의 구간 행에')
guide=dict(sec,badge=True);eq([bool(colors.badge_bad(x,k)) for x,k in ((guide,'line'),(dict(guide,badge_src='애칭 줄'),'line'),(dict(guide,code='S'),'line'),(dict(guide,code='S'),'service'))],[True,False,False,True],'안내 구간')
# 회사 자료의 기호 색을 목록이나 문서의 색이 이기면 걸린다. 무채색, 회사 자료가 아닌 그림, 모든 노선이 같이 쓰는 색, shared 줄이 있는 색은 아니다
mark=lambda l='L',h=BLUE,own=True,f='2010-01-01',t_='9999-12-31':(l,None,None,None,f,t_,'B',h,own)
listed=[fact('line',RED,who='list')];hit=[('L',BLUE,RED,'list','2010-01-01','9999-12-31')];past=lambda rows,marks:table(rows).past_symbol(marks)
eq(past(listed,[mark()]),hit,'노선이 하나인 회사의 기호');eq(past(listed,[mark(),mark('M',GREEN)]),hit,'노선마다 색이 다른 기호')
eq([past(listed,[mark(),mark('M')]),past(listed,[mark(h=None)]),past(listed,[mark(own=False)]),past(listed,[mark(h=RED)])],[[],[],[],[]],'같이 쓰는 색, 무채색, 회사 자료가 아닌 그림, 같은 색')
eq([past(listed+[fact('shared',BLUE)],[mark(),mark('M'),mark('N',GREEN)]),past(listed+[fact('line',GREEN)],[mark()])],[[],[]],'shared 줄이나 회사 자료의 노선 색이 있으면 묻지 않음')
eq(past([fact('line',RED,who='list',valid_to='2016-XX-XX')],[mark(f='2016-03-26')]),[],'끝난 해만 아는 옛 색은 그해에 기호와 겹쳐도 아님')
eq([colors.neutral(x) for x in ('231F20','FFFFFF','8A8A90','2C554A')],[True,True,True,False],'무채색')
# 색을 셈하는 코드에 적힌 ID와 색 값(감사 K280e)
for x in ("'n_tokyo'",'"l_yamanote"',"'l_tokaido_main_line'",'r_a','s_x1',"o_jr_east","'#e60012'","'#E60012'","'e60012'",'"E60012"','#e60012',"'#fff'",'0xe60012','0xFFE60012'):eq(len(colors.literals(f'if q=={x}:pass')),1,'코드에 적힌 ID나 색 '+x)
for x in ("q.color.lstrip('#')","'line_name'","f'{r_[0]}'","'9999-12-31'","'operator'",'_own_days','last_operator(r,i)'):eq(colors.literals(x),[],'ID도 색도 아닌 글 '+x)
HERE=os.path.dirname(os.path.abspath(__file__))
for f in colors.CODE:eq(colors.literals(open(os.path.join(HERE,f),encoding='utf-8').read()),[],f'{f}에 적힌 ID나 색')
import emblems
svg=lambda s:'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">'+s+'</svg>';box=lambda n,c:f'<rect x="0" y="0" width="{n}" height="{n}" fill="#{c}"/>'
eq([emblems.main_color(svg(box(100,'FFFFFF')+box(80,BLUE)+box(20,RED))),emblems.main_color(svg(box(90,'231F20')))],[BLUE,None],'그림에서 가장 넓은 색')
for x in FAILED:print('[실패]',*x)
print('노선 색 규칙 시험: 실패',len(FAILED));sys.exit(1 if FAILED else 0)
