# -*- coding: utf-8 -*-
# 전국 선형 규칙(line_audit, DESIGN §7.2)의 단위 시험. 지어낸 선과 역으로 규칙마다 걸릴 것과 걸리지 말 것을 본다. python3 -I tools/test_line_audit.py
import os,sys,math,unittest
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
import line_audit as A
O=(135.5,34.7);KX=A.kx_(O[1])
def ll(*p):return [(O[0]+x/KX,O[1]+y/A.KY) for x,y in p]
def pt(x,y):return ll((x,y))[0]
def dot(x,y,line=None):
    """그린 점 (노선, (위도, 경도), 묶음)"""
    p=pt(x,y);return (line,(p[1],p[0]),0)
NONE=dict(lines=[],edges=[])
class Theft(unittest.TestCase):
    NOW={'a':{'x'},'b':{'y'}}
    def test_overlap_is_caught(self):
        t,i=A.track_theft({'a':ll((0,0),(500,0)),'b':ll((100,1),(400,1))},self.NOW,NONE)
        self.assertEqual([(r['edge'],r['other']) for r in t],[('a','b')]);self.assertGreaterEqual(t[0]['m'],250);self.assertEqual(i,[])
    def test_parallel_own_track_passes(self):
        self.assertEqual(A.track_theft({'a':ll((0,0),(500,0)),'b':ll((0,5),(500,5))},self.NOW,NONE),([],[]))
    def test_crossing_and_short_overlap_pass(self):
        self.assertEqual(A.track_theft({'a':ll((0,0),(500,0)),'b':ll((200,-200),(200,200))},self.NOW,NONE)[0],[])
        self.assertEqual(A.track_theft({'a':ll((0,0),(500,0)),'b':ll((0,0),(40,0),(300,200))},self.NOW,NONE)[0],[])
    def test_same_line_is_not_theft(self):
        self.assertEqual(A.track_theft({'a':ll((0,0),(500,0)),'b':ll((0,0),(500,0))},{'a':{'x'},'b':{'x','y'}},NONE)[0],[])
    def test_table_allows_edges_and_lines(self):
        L={'a':ll((0,0),(500,0)),'b':ll((0,0),(500,0))}
        self.assertEqual(A.track_theft(L,self.NOW,dict(lines=[],edges=[dict(edges=['a','b'],max_overlap_m=520)])),([],[]))
        self.assertEqual(A.track_theft(L,self.NOW,dict(lines=[dict(lines=['y','x'],max_overlap_m=520)],edges=[])),([],[]))
    def test_allowed_overlap_may_not_grow(self):
        # 허용한 쌍도 적은 상한까지만이다. 상한을 적지 않은 행은 아무것도 허용하지 않는다
        L={'a':ll((0,0),(5000,0)),'b':ll((0,0),(5000,0))}
        for T in (dict(lines=[],edges=[dict(edges=['a','b'],max_overlap_m=520)]),dict(lines=[dict(lines=['y','x'],max_overlap_m=520)],edges=[])):
            r=A.track_theft(L,self.NOW,T)[0];self.assertEqual((len(r),r[0]['m'],r[0]['limit']),(1,5000,520))
        self.assertEqual(len(A.track_theft(L,self.NOW,dict(lines=[],edges=[dict(edges=['a','b'])]))[0]),1)
    def test_line_pair_limit_is_the_sum(self):
        L={'a':ll((0,0),(500,0)),'b':ll((0,0),(500,0)),'c':ll((600,0),(1100,0)),'d':ll((600,0),(1100,0))};N={'a':{'x'},'b':{'y'},'c':{'x'},'d':{'y'}}
        self.assertEqual(A.track_theft(L,N,dict(lines=[dict(lines=['x','y'],max_overlap_m=1020)],edges=[]))[0],[])
        self.assertEqual(A.track_theft(L,N,dict(lines=[dict(lines=['x','y'],max_overlap_m=900)],edges=[]))[0][0]['m'],1000)
    def test_row_order_does_not_matter(self):
        L={'a':ll((0,0),(500,0)),'b':ll((0,0),(500,0))};self.assertEqual(A.track_theft(L,self.NOW,dict(lines=[],edges=[dict(edges=['b','a'],max_overlap_m=520)])),([],[]))
    def test_every_line_pair_of_a_section_counts(self):
        # 칸 a를 두 노선 x·z가 쓰면 x-y와 z-y의 행에 모두 센다
        L={'a':ll((0,0),(500,0)),'b':ll((0,0),(500,0))};N={'a':{'x','z'},'b':{'y'}};T=lambda m:dict(lines=[dict(lines=['x','y'],max_overlap_m=520),dict(lines=['z','y'],max_overlap_m=m)],edges=[])
        self.assertEqual(A.track_theft(L,N,T(520)),([],[]));self.assertEqual([r['lines'] for r in A.track_theft(L,N,T(100))[0]],[['y','z']])
    def test_unused_table_row_fails(self):
        self.assertEqual(A.track_theft({'a':ll((0,0),(500,0)),'b':ll((0,30),(500,30))},self.NOW,dict(lines=[],edges=[dict(edges=['a','b'],max_overlap_m=520)]))[1],[['a','b']])
        self.assertEqual(A.track_theft({'a':ll((0,0),(500,0)),'b':ll((0,30),(500,30))},self.NOW,dict(lines=[dict(lines=['x','y'],max_overlap_m=520)],edges=[]))[1],[['x','y']])
class Branch(unittest.TestCase):
    LINE={'a':ll((-500,0),(0,0)),'b':ll((0,0),(500,0))}
    def f(self,y,now=None,at=None):return A.branch_station({'s':[pt(0,y)]},self.LINE,at or {'s':['a','b']},now or {'a':{'x'},'b':{'x'}},{'s'})
    def test_station_on_other_branch(self):self.assertEqual(self.f(95)[0]['node'],'s')
    def test_beside_track_passes(self):self.assertEqual(self.f(50),[])
    def test_shared_and_terminal_are_left_to_the_official_site(self):
        # 역 좌표 하나로는 어느 노선의 자리인지 모르는 역은 이 감사가 아니라 노선별 공식 승강장(official_site)이 본다: 아래 Site
        self.assertEqual(self.f(95,{'a':{'x'},'b':{'y'}}),[]);self.assertEqual(self.f(95,at={'s':['a']}),[])
class Site(unittest.TestCase):
    ENDS={'a':('p','s'),'b':('s','q'),'c':('s','r')}
    def f(self,line,sites,now,dots=None):
        at={};[at.setdefault(n,[]).append(e) for e in line for n in self.ENDS[e]]
        return [(r['line'],r['kind']) for r in A.official_site({(n,l):ll(*c) for (n,l),c in sites.items()},line,at,now,dots or {},self.ENDS)]
    def test_shared_station_on_the_wrong_branch(self):
        L={'a':ll((-500,0),(0,0)),'c':ll((0,0),(500,0))};N={'a':{'x'},'c':{'y'}}
        self.assertEqual(self.f(L,{('s','x'):((-40,95),(40,95)),('s','y'):((-40,0),(40,0))},N),[('x','side')])
        self.assertEqual(self.f(L,{('s','x'):((-40,50),(40,50)),('s','y'):((-40,0),(40,0))},N),[])
    def test_terminal_line_that_stops_short(self):
        L={'a':ll((-500,0),(0,0))};N={'a':{'x'}}
        self.assertEqual(self.f(L,{('s','x'):((61,0),(200,0))},N),[('x','side')]);self.assertEqual(self.f(L,{('s','x'):((59,0),(200,0))},N),[])
    def test_terminal_line_that_runs_past(self):
        self.assertEqual(self.f({'a':ll((-500,0),(0,0))},{('s','x'):((-300,0),(-100,0))},{'a':{'x'}}),[('x','end')])
    def test_dot_snapped_to_the_line_is_still_measured(self):
        # 점이 제 선 위에 있어도(dot_off_own 통과) 공식 승강장에서 멀면 걸린다
        L={'a':ll((-500,0),(0,0)),'c':ll((0,0),(500,0))};N={'a':{'x'},'c':{'y'}};S={('s','x'):((-40,0),(0,0)),('s','y'):((-40,0),(40,0))}
        self.assertEqual(self.f(L,S,N,{'s':[dot(-150,0,'x'),dot(0,0,'y')]}),[('x','dot')])
    def test_passing_station_is_counted_apart(self):
        L={'a':ll((-500,0),(0,0)),'b':ll((0,0),(500,0))};self.assertEqual(self.f(L,{('s','x'):((100,0),(200,0))},{'a':{'x'},'b':{'x'}},{'s':[dot(0,0)]}),[('x','along')])
class Dots(unittest.TestCase):
    LINE={'a':ll((-500,0),(500,0)),'b':ll((-500,40),(500,40))};AT={'s':['a','b']};LO={'a':{'x'},'b':{'y'}}
    def f(self,dots,now=None,live=('s',),shin=()):return [(r['line'],r['current']) for r in A.dot_off_own({'s':dots},self.LINE,self.AT,self.LO,{'a':{'x'},'b':{'y'}} if now is None else now,set(live),shin)]
    def test_dot_on_other_line(self):self.assertEqual(self.f([dot(0,0)]),[('y',1)])
    def test_own_platform_rows(self):self.assertEqual(self.f([dot(0,0,'x'),dot(0,40,'y')]),[])
    def test_single_dot_limit_is_15(self):
        self.assertEqual(self.f([dot(0,16,'x'),dot(0,40,'y')]),[('x',1)]);self.assertEqual(self.f([dot(0,14,'x'),dot(0,40,'y')]),[])
    def test_shared_dot_between_lines(self):self.assertEqual(self.f([dot(0,20)]),[])
    def test_shinkansen_shares_to_60(self):self.assertEqual(self.f([dot(0,0)],shin={'y'}),[])
    def test_closed_line_to_the_grouping_distance(self):
        # 폐선 점의 한도는 한 회사의 두 자리를 한 점으로 묶는 거리와 같은 값이다
        self.assertEqual((A.DOT_OFF_OLD,A.DOT_GROUP),(50.0,50.0))
        self.assertEqual(self.f([dot(0,-11)],now={'a':{'x'}}),[('y',0)]);self.assertEqual(self.f([dot(0,-9)],now={'a':{'x'}}),[])
    def test_tram_crossing_keeps_one_dot(self):
        # 엇갈리는 세 노선 위의 점 하나는 셋 모두의 점이다
        L={'a':ll((-200,0),(200,0)),'b':ll((0,-200),(0,200)),'c':ll((-200,-200),(200,200))}
        self.assertEqual(A.dot_off_own({'s':[dot(0,0)]},L,{'s':['a','b','c']},{'a':{'x'},'b':{'y'},'c':{'z'}},{},set()),[])
class Leg(unittest.TestCase):
    ENDS={'a':('s','t')}
    def f(self,raw,line):return A.end_legs({'a':raw},{'a':line},self.ENDS)
    def test_square_leg(self):
        r=self.f(ll((0,0),(600,0)),ll((0,20),(0,0),(600,0)));self.assertEqual((r[0]['node'],r[0]['deg']),('s',90))
    def test_back_end(self):self.assertEqual(self.f(ll((0,0),(600,0)),ll((0,0),(600,0),(600,20)))[0]['node'],'t')
    def test_folded_leg(self):
        # 120° 넘게 되꺾인 다리는 원본 선에서 옆으로 얼마 안 벗어난다
        for d in (130,150,170):
            c=math.cos(math.radians(d)),math.sin(math.radians(d));L=40
            self.assertEqual(len(self.f(ll((0,0),(600,0)),ll((-c[0]*L,c[1]*L),(0,0),(600,0)))),1,d)
        self.assertEqual(self.f(ll((30,5),(0,0),(600,0)),ll((30,5),(0,0),(600,0))),[])   # 원본에 있던 되꺾임은 덧선이 아니다
    def test_short_leg(self):
        # 3 m부터 본다. 지금 노선 10곳의 3~10 m 갈고리(青山一丁目·久屋大通)가 10 m 문턱 밑에 남아 있었다
        self.assertEqual(len(self.f(ll((0,0),(600,0)),ll((0,4),(0,0),(600,0)))),1);self.assertEqual(self.f(ll((0,0),(600,0)),ll((0,2),(0,0),(600,0))),[])
    def test_taper_passes(self):self.assertEqual(self.f(ll((0,0),(600,0)),ll((0,20),(100,0),(600,0))),[])
    def test_bend_of_the_source_passes(self):self.assertEqual(self.f(ll((0,20),(0,0),(600,0)),ll((0,20),(0,0),(600,0))),[])
    def test_shift_end_leaves_no_leg(self):
        raw=ll((0,0),(600,0));new=A.shift_end(raw,pt(0,20));self.assertLess(A.dist(new[0],pt(0,20)),.01);self.assertEqual(self.f(raw,new),[])
        self.assertEqual(tuple(new[-1]),tuple(raw[-1]));self.assertLess(A.end_leg(new)[1],20)
class Spur(unittest.TestCase):
    ENDS={'a':('p','s'),'b':('s','q')}
    def f(self,a,b,now=True):return A.back_spurs({('a','b')},{'a':a,'b':b},self.ENDS,{'a':{'x'},'b':{'x'}} if now else {})
    def test_side_spur(self):
        # 본선 y=0에서 역(0,40)까지 갔다 같은 길로 돌아 나온다
        r=self.f(ll((-300,0),(0,0),(0,40)),ll((0,40),(0,0),(300,0)));self.assertEqual(r[0]['node'],'s');self.assertAlmostEqual(r[0]['over_m'],40,delta=4)
    def test_switchback_is_kept(self):
        # 두 선이 한쪽으로 길게 나란히 나가면 실제로 방향을 바꾸는 역이다
        self.assertEqual(self.f(ll((-600,20),(-200,0),(0,0)),ll((0,0),(-200,0),(-600,-20))),[])
    def test_straight_passes(self):self.assertEqual(self.f(ll((-300,0),(0,0)),ll((0,0),(300,0))),[])
    def test_long_side_spur_is_not_excused_by_length(self):
        # 갈라지는 두 선이 서로 반대로 가면 90 m든 105 m든 168 m든 곁가지다. 진짜 스위치백은 예외 표에 적는다
        for h in (90,99,105,168):self.assertEqual(len(self.f(ll((-300,0),(0,0),(0,h)),ll((0,h),(0,0),(300,0)))),1,h)
    def test_closed_limit_is_10(self):
        a,b=ll((-300,0),(0,0),(0,6)),ll((0,6),(0,0),(300,0));self.assertEqual(len(self.f(a,b)),1);self.assertEqual(self.f(a,b,False),[])
class Step(unittest.TestCase):
    ENDS={'a':('p','s'),'b':('s','q')};SEQ={'r':['a','b']}
    def f(self,a,b,street=()):return A.source_steps(self.SEQ,{'a':a,'b':b},self.ENDS,street)
    def test_step_inside(self):self.assertAlmostEqual(self.f(ll((-300,0),(-100,0),(-100,20),(0,20)),ll((0,20),(300,20)))[0]['step_m'],20,delta=.5)
    def test_step_at_the_seam(self):self.assertEqual(len(self.f(ll((-300,0),(0,0),(0,20)),ll((0,20),(300,20)))),1)
    def test_taper_passes(self):self.assertEqual(self.f(ll((-300,0),(-100,0),(0,20)),ll((0,20),(300,20))),[])
    def test_slanted_step(self):
        # 45~59°로 비스듬히 튀는 짧은 단도 단이다. 40 m를 넘는 토막은 산악 노선의 굽이와 구별되지 않아 60°부터 본다
        for d in (46,55):
            t=math.radians(d);x,y=25*math.cos(t),25*math.sin(t);self.assertEqual(len(self.f(ll((-300,0),(0,0),(x,y)),ll((x,y),(300+x,y)))),1,d)
        t=math.radians(44);self.assertEqual(self.f(ll((-300,0),(0,0),(25*math.cos(t),25*math.sin(t))),ll((25*math.cos(t),25*math.sin(t)),(300,25*math.sin(t)))),[])
        t=math.radians(55);x,y=60*math.cos(t),60*math.sin(t);self.assertEqual(self.f(ll((-300,0),(0,0),(x,y)),ll((x,y),(300+x,y))),[])
    def test_corner_passes(self):self.assertEqual(self.f(ll((-300,0),(0,0)),ll((0,0),(0,300))),[])
    def test_small_step_passes(self):self.assertEqual(self.f(ll((-300,0),(0,0),(0,4)),ll((0,4),(300,4))),[])
    def test_street_is_left_out(self):self.assertEqual(self.f(ll((-300,0),(0,0),(0,20)),ll((0,20),(300,20)),{'a'}),[])
class OldGap(unittest.TestCase):
    ENDS={'a':('p','s'),'b':('s','q'),'c':('s','q')};LO={'a':{'x'},'b':{'x'},'c':{'x'}}
    def f(self,life,x=30):return [(r['node'],r['edge']) for r in A.old_ends({'a':ll((-300,0),(0,0)),'b':ll((x,0),(300,0)),'c':ll((0,0),(300,0))},self.ENDS,self.LO,{'c':{'x'}},life)]
    def test_only_edges_of_the_day_count(self):
        # c는 a·b가 없어진 뒤의 새 선이라 틈을 가려 주지 못한다
        self.assertEqual(self.f({'a':('1950','1980'),'b':('1950','1980'),'c':('1980','ongoing')}),[('s','a'),('s','b')])
    def test_joined_passes(self):self.assertEqual(self.f({'a':('1950','1980'),'b':('1950','1980'),'c':('1980','ongoing')},2),[])
    def test_end_without_neighbour_passes(self):self.assertEqual(self.f({'a':('1950','1960'),'b':('1970','1980'),'c':('1980','ongoing')}),[])
class Between(unittest.TestCase):
    def test_dot_overlap(self):
        D=[(['s'],*pt(0,0)),(['t'],*pt(3,0))];S={'s':('1950','1980'),'t':('1970','ongoing')}
        self.assertEqual([(r['node'],r['other']) for r in A.dot_overlap(D,{'s':'g','t':'h'},S)],[('s','t')])
        self.assertEqual(A.dot_overlap(D,{'s':'g','t':'g'},S),[])                       # 한 역 묶음
        self.assertEqual(A.dot_overlap(D,{'s':'g','t':'h'},{'s':('1950','1960'),'t':('1970','ongoing')}),[])   # 함께 있던 때가 없음
        self.assertEqual(A.dot_overlap([D[0],(['t'],*pt(8,0))],{'s':'g','t':'h'},S),[])
    def test_dot_order(self):
        L={'a':ll((0,0),(500,0))};E={'a':('s','t')};LO={'a':{'x'}}
        self.assertEqual(A.dot_order({'s':[dot(60,0)],'t':[dot(20,0)]},L,E,LO),[dict(edge='a',back_m=40.0)])
        self.assertEqual(A.dot_order({'s':[dot(0,0)],'t':[dot(500,0)]},L,E,LO),[])
        self.assertEqual(A.dot_order({'s':[dot(25,0)],'t':[dot(20,0)]},L,E,LO),[])
class Kink(unittest.TestCase):
    ENDS={'a':('p','s'),'b':('s','q')};SEQ={'r':['a','b']}
    def f(self,a,b=None):
        L={'a':a,**({'b':b} if b else {})};return [(r['edge'],r['kind']) for r in A.kinks({'r':sorted(L)},L,self.ENDS)]
    def test_fold_inside_an_edge(self):
        # 칸 안쪽에서 갔다가 되돌아온 토막(神明–大手橋). 이음매만 보는 감사는 못 본다
        self.assertIn(('a','turn'),self.f(ll((-300,0),(0,0),(-40,3),(-40,30),(300,30))))
    def test_fold_in_two_short_steps(self):
        # 짧은 토막 둘로 나눠 꺾어도 앞뒤 12 m의 방향으로 잰다
        self.assertEqual(len(A.turn_backs(ll((-300,0),(0,0),(2,2),(0,4),(-300,4)))),1)
    def test_corner_and_loop_pass(self):
        self.assertEqual(self.f(ll((-300,0),(0,0),(0,300))),[])
        R=[(30*math.sin(math.radians(d)),30-30*math.cos(math.radians(d))) for d in range(0,181,10)]
        self.assertEqual(A.turn_backs(ll((-300,0),*R,(-300,60))),[])                     # 반지름 30 m의 회차선
    def test_bulge(self):
        B=ll((-300,0),(0,0),(40,20),(80,0),(300,0));self.assertEqual(len(A.bulges(B)),1);self.assertAlmostEqual(A.bulges(B)[0][0],20,delta=.5)
        self.assertEqual(A.bulges(ll((-300,0),(0,0),(40,4),(80,0),(300,0))),[])              # 5 m 안
        self.assertEqual(A.bulges(ll((-300,0),(0,0),(80,12),(160,0),(300,0))),[])            # 섬식 승강장에서 부드럽게 부푼 선로
        self.assertEqual(A.bulges(ll((-300,0),(0,0),(40,20),(300,20))),[])                   # 돌아오지 않음
    def test_bulge_over_the_seam(self):
        # 이음매에서 나갔다 되돌아온 것(岩下)은 두 칸을 이어 보아야 보인다
        self.assertEqual(self.f(ll((-300,0),(-40,0),(0,24)),ll((0,24),(40,0),(300,0))),[('a','bulge')])
    def test_real_reversal_at_a_station_passes(self):
        self.assertEqual(self.f(ll((-600,20),(-200,0),(0,0)),ll((0,0),(-200,0),(-600,-20))),[])
class Remeasure(unittest.TestCase):
    """회귀의 직접 재기(dev/regression/shape.py): 감사와 따로 셈해도 같은 결함을 잡는가"""
    def f(self,rule,lines,raw=None,ends=None,dots=None,now=True,edges=(),**k):
        sys.path.insert(0,os.path.join(os.path.dirname(os.path.abspath(__file__)),'dev','regression'))
        from shape import Shapes
        ends=ends or {'a':('p','s'),'b':('s','q')};of=k.pop('of',{e:{'x'} for e in lines})
        s=Shapes(lines=lines,raw=raw or lines,dots=dots or {},ends=ends,of=of,now=of if now else {},share=k.pop('share',{}),share_line=k.pop('share_line',{}),allow=k.pop('allow',{}),life={e:('1950','1980') for e in lines},span={n:('1950','1980') for v in ends.values() for n in v},pairs={('a','b')},group={n:n for v in ends.values() for n in v},sites=k.pop('sites',{}),street=set(),wide=set())
        return getattr(s,rule)(node='s',edges=edges)
    def test_dot(self):
        L={'a':ll((-500,0),(0,0)),'b':ll((0,0),(500,0))};p=pt(0,45)
        self.assertTrue(self.f('dot_off_own',L,dots={'s':[[None,*p]]}));self.assertFalse(self.f('dot_off_own',L,dots={'s':[[None,*pt(0,9)]]}))
        self.assertFalse(self.f('dot_off_own',L,dots={'s':[[None,*p]]},allow={('dot_off_own','s','x'):46}))
    def test_leg(self):
        R={'a':ll((-600,0),(0,0)),'b':ll((0,0),(600,0))}
        self.assertTrue(self.f('end_leg',{'a':R['a'],'b':ll((0,20),(0,0),(600,0))},R));self.assertFalse(self.f('end_leg',{'a':R['a'],'b':ll((0,20),(100,0),(600,0))},R))
    def test_spur(self):
        for h in (40,168):self.assertTrue(self.f('back_spur',{'a':ll((-300,0),(0,0),(0,h)),'b':ll((0,h),(0,0),(300,0))}),h)
        self.assertFalse(self.f('back_spur',{'a':ll((-300,0),(0,0)),'b':ll((0,0),(300,0))}));self.assertFalse(self.f('back_spur',{'a':ll((-600,20),(-200,0),(0,0)),'b':ll((0,0),(-200,0),(-600,-20))}))
    def test_step(self):
        self.assertTrue(self.f('source_step',{'a':ll((-300,0),(-100,0),(-100,20),(200,20)),'b':ll((200,20),(500,20))},edges=['a']));self.assertFalse(self.f('source_step',{'a':ll((-300,0),(-100,0),(0,20),(200,20)),'b':ll((200,20),(500,20))},edges=['a']))
    def test_gap_and_overlap(self):
        self.assertTrue(self.f('old_gap',{'a':ll((-300,0),(0,0)),'b':ll((30,0),(300,0))},now=False));self.assertFalse(self.f('old_gap',{'a':ll((-300,0),(0,0)),'b':ll((2,0),(300,0))},now=False))
        self.assertTrue(self.f('dot_overlap',{'a':ll((-300,0),(0,0))},dots={'s':[[None,*pt(0,0)]],'p':[[None,*pt(3,0)]]}));self.assertFalse(self.f('dot_overlap',{'a':ll((-300,0),(0,0))},dots={'s':[[None,*pt(0,0)]],'p':[[None,*pt(9,0)]]}))
    def test_theft(self):
        L={'a':ll((-300,0),(0,0)),'b':ll((-300,1),(0,1))};self.assertTrue(self.f('track_theft',L,ends={'a':('p','s'),'b':('s','q')},of={'a':{'x'},'b':{'y'}},edges=['a']));self.assertFalse(self.f('track_theft',{**L,'b':ll((-300,6),(0,6))},of={'a':{'x'},'b':{'y'}},edges=['a']))
    def test_theft_limits(self):
        # 노선 쌍의 상한은 겹친 모든 칸의 합이다. 칸 짝에 제 상한이 있으면 노선 쌍의 큰 상한이 그것을 덮지 않는다
        L={'a':ll((-300,0),(0,0)),'b':ll((-300,1),(0,1)),'c':ll((600,0),(900,0)),'d':ll((600,1),(900,1))};E={'a':('p','s'),'b':('s','q'),'c':('t','u'),'d':('u','v')};O_={'a':{'x'},'b':{'y'},'c':{'x'},'d':{'y'}};K=frozenset
        go=lambda **k:self.f('track_theft',L,ends=E,of=O_,edges=['a'],**k)
        self.assertFalse(go(share_line={K('xy'):640}));self.assertTrue(go(share_line={K('xy'):400}));self.assertFalse(go(share={K('ab'):320}));self.assertTrue(go(share={K('ab'):100},share_line={K('xy'):9000}))
class Junction(unittest.TestCase):
    """곁가지를 자를 때의 분기점(leave·through_start)과, 접속 곡선이 남은 끝(old_ends)"""
    # 본선은 x축. 역 점 (0,-40)은 본선에서 비켜난 자리이고, 두 칸 모두 (0,-5)까지 같은 곁가지를 따라 역까지 간다
    WEST=ll((0,-40),(0,-5),(-8,-4),(-20,0),(-300,0));EAST=ll((0,-40),(0,-5),(20,0),(60,0),(300,0))
    def test_leave(self):
        self.assertLess(A.leave(ll((0,0),(50,0),(100,0)),50),1);self.assertAlmostEqual(A.leave(ll((0,0),(50,0),(50,50)),50),90,delta=1)
    def test_through_start_is_a_tangent_vertex(self):
        u,v=A.through_start(self.WEST,self.EAST,35.0);p=A.at(A.plane(self.WEST),A.cum(A.plane(self.WEST)),u);q=A.at(A.plane(self.EAST),A.cum(A.plane(self.EAST)),v)
        k=lambda z:(round(z[0]),round(z[1]));self.assertEqual((k(p),k(q)),((-20,40),(20,40)))   # 역 점에서 잰 자리
    def test_curve_left_on_one_side_is_joined(self):
        L={'w':self.WEST,'e':ll((-20,0),(20,0),(300,0))};E={'w':('s','a'),'e':('s','b')};O_={'w':{'x'},'e':{'x'}};T={'w':('1900','1950'),'e':('1900','1950')}
        self.assertEqual(A.old_ends(L,E,O_,{},T),[])
        L['e']=ll((20,0),(300,0));self.assertEqual({r['edge'] for r in A.old_ends(L,E,O_,{},T)},{'w','e'})
class OfficialName(unittest.TestCase):
    """공식 선형을 못 찾은 현행 노선은 조용히 넘기지 않는다(refit_geometry.unmatched)"""
    def test_unmatched_line_is_named(self):
        from types import SimpleNamespace as N
        from refit_geometry import unmatched
        net=N(now={'e1':{'a'},'e2':{'b'},'e3':{'c'},'e4':{'d'}},geo={'e1':1,'e2':1,'e3':1});n02=N(own=lambda l:([1],[]) if l=='a' else ([],[]),alias={'c':set()})
        self.assertEqual(unmatched(net,n02),['b'])   # c는 자료 없음을 적어 둔 노선, d는 선형이 없는 칸
class RemeasureShape(unittest.TestCase):
    """회귀의 되꺾임·갈고리·연결 가지 재기"""
    def s(self,lines,**k):
        sys.path.insert(0,os.path.join(os.path.dirname(os.path.abspath(__file__)),'dev','regression'))
        from shape import Shapes
        ends={'a':('p','s'),'b':('s','q')};return Shapes(lines=lines,raw=lines,dots={},ends=ends,of={'a':{'x'},'b':{'y'}},now={},life={e:('1950-01-01','1980-01-01') for e in lines},group={n:n for n in 'psq'},**k)
    def test_kink(self):
        k=lambda *p:self.s({'a':ll(*p)}).kink([('a','p')])
        self.assertTrue(k((-300,0),(0,0),(-40,3),(-40,30),(300,30)));self.assertTrue(k((-300,0),(0,0),(40,20),(80,0),(300,0)))
        self.assertEqual(k((-300,0),(0,0),(0,300)),[]);self.assertEqual(k((-300,0),(0,0),(80,12),(160,0),(300,0)),[])
    def test_hook(self):
        self.assertGreater(self.s({'a':ll((-300,0),(0,0),(0,6))}).hook('a','s'),60);self.assertLess(self.s({'a':ll((-300,0),(-60,0),(0,6))}).hook('a','s'),10)
    def test_branch_joins_two_lines(self):
        L={'a':ll((-300,0),(0,0)),'b':ll((21,0),(300,0))}
        self.assertEqual(self.s(L).link_days('s','x','y',3),['1950-01-01']);self.assertEqual(self.s(L,branch=[dict(edge='a',node='s',coords=ll((0,0),(21,0)))]).link_days('s','x','y',3),[])
        self.assertAlmostEqual(self.s(L).ends_apart('s','a','b'),21,delta=.2)
if __name__=='__main__':unittest.main()
