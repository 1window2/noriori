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
        self.assertEqual(A.track_theft(L,self.NOW,dict(lines=[],edges=[dict(edges=['a','b'])])),([],[]))
        self.assertEqual(A.track_theft(L,self.NOW,dict(lines=[dict(lines=['y','x'])],edges=[])),([],[]))
    def test_unused_table_row_fails(self):
        self.assertEqual(A.track_theft({'a':ll((0,0),(500,0)),'b':ll((0,30),(500,30))},self.NOW,dict(lines=[],edges=[dict(edges=['a','b'])]))[1],[['a','b']])
class Branch(unittest.TestCase):
    LINE={'a':ll((-500,0),(0,0)),'b':ll((0,0),(500,0))}
    def f(self,y,now=None,at=None):return A.branch_station({'s':[pt(0,y)]},self.LINE,at or {'s':['a','b']},now or {'a':{'x'},'b':{'x'}},{'s'})
    def test_station_on_other_branch(self):self.assertEqual(self.f(95)[0]['node'],'s')
    def test_beside_track_passes(self):self.assertEqual(self.f(50),[])
    def test_shared_and_terminal_are_left_to_dots(self):
        self.assertEqual(self.f(95,{'a':{'x'},'b':{'y'}}),[]);self.assertEqual(self.f(95,at={'s':['a']}),[])
class Dots(unittest.TestCase):
    LINE={'a':ll((-500,0),(500,0)),'b':ll((-500,40),(500,40))};AT={'s':['a','b']};LO={'a':{'x'},'b':{'y'}}
    def f(self,dots,now=None,live=('s',),shin=()):return [(r['line'],r['current']) for r in A.dot_off_own({'s':dots},self.LINE,self.AT,self.LO,{'a':{'x'},'b':{'y'}} if now is None else now,set(live),shin)]
    def test_dot_on_other_line(self):self.assertEqual(self.f([dot(0,0)]),[('y',1)])
    def test_own_platform_rows(self):self.assertEqual(self.f([dot(0,0,'x'),dot(0,40,'y')]),[])
    def test_single_dot_limit_is_15(self):
        self.assertEqual(self.f([dot(0,16,'x'),dot(0,40,'y')]),[('x',1)]);self.assertEqual(self.f([dot(0,14,'x'),dot(0,40,'y')]),[])
    def test_shared_dot_between_lines(self):self.assertEqual(self.f([dot(0,20)]),[])
    def test_shinkansen_shares_to_60(self):self.assertEqual(self.f([dot(0,0)],shin={'y'}),[])
    def test_closed_line_to_40(self):
        self.assertEqual(self.f([dot(0,-1)],now={'a':{'x'}}),[('y',0)]);self.assertEqual(self.f([dot(0,1)],now={'a':{'x'}}),[])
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
    def test_short_leg_passes(self):self.assertEqual(self.f(ll((0,0),(600,0)),ll((0,8),(0,0),(600,0))),[])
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
    def test_closed_limit_is_10(self):
        a,b=ll((-300,0),(0,0),(0,6)),ll((0,6),(0,0),(300,0));self.assertEqual(len(self.f(a,b)),1);self.assertEqual(self.f(a,b,False),[])
class Step(unittest.TestCase):
    ENDS={'a':('p','s'),'b':('s','q')};SEQ={'r':['a','b']}
    def f(self,a,b,street=()):return A.source_steps(self.SEQ,{'a':a,'b':b},self.ENDS,street)
    def test_step_inside(self):self.assertAlmostEqual(self.f(ll((-300,0),(-100,0),(-100,20),(0,20)),ll((0,20),(300,20)))[0]['step_m'],20,delta=.5)
    def test_step_at_the_seam(self):self.assertEqual(len(self.f(ll((-300,0),(0,0),(0,20)),ll((0,20),(300,20)))),1)
    def test_taper_passes(self):self.assertEqual(self.f(ll((-300,0),(-100,0),(0,20)),ll((0,20),(300,20))),[])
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
if __name__=='__main__':unittest.main()
