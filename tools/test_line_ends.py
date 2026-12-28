# -*- coding: utf-8 -*-
# 선 끝 접속 지키기(line_ends)의 단위 시험. python3 -I tools/test_line_ends.py
import os,sys,math,unittest
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from line_ends import gap_m,cut_at_contact
Q=(33.85,132.76);KX=math.cos(math.radians(Q[0]))*111320;KY=110570
def ll(*p):return [[Q[1]+x/KX,Q[0]+y/KY] for x,y in p]
def xy(c):return ((c[0]-Q[1])*KX,(c[1]-Q[0])*KY)
class Gap(unittest.TestCase):
    def test_cross_is_zero(self):
        self.assertEqual(gap_m(ll((-50,0),(50,0)),[ll((0,-50),(0,50))],Q),0)
    def test_parallel(self):
        self.assertAlmostEqual(gap_m(ll((-50,0),(50,0)),[ll((-50,15),(50,15))],Q),15,delta=.1)
    def test_vertex_far_segment_near(self):
        # 꼭짓점은 모두 멀지만 토막이 지나는 상대 선 (南堀端 花園線처럼 긴 직선의 가운데)
        self.assertAlmostEqual(gap_m(ll((0,0),(0,5)),[ll((-300,8),(300,8))],Q),3,delta=.1)
    def test_outside_radius_is_inf(self):
        self.assertEqual(gap_m(ll((0,0),(10,0)),[ll((900,0),(950,0))],Q),math.inf)
class Cut(unittest.TestCase):
    # 역 점 (0,0)은 선 위. 선은 역을 66 m 지나 상대 노선(y=15)을 넘어간다
    OLD=ll((0,66),(0,15),(0,-200));OTHER=[ll((-100,15),(100,15))]
    def test_keeps_contact_not_dot(self):
        new,s=cut_at_contact(self.OLD,0,66,self.OTHER,Q)
        self.assertAlmostEqual(s,51,delta=1.1);self.assertAlmostEqual(xy(new[0])[1],15,delta=1.1)
        self.assertLessEqual(gap_m(new,self.OTHER,Q),1.1)
    def test_back_end_is_mirror(self):
        new,s=cut_at_contact(self.OLD[::-1],-1,66,self.OTHER,Q)
        self.assertAlmostEqual(s,51,delta=1.1);self.assertAlmostEqual(xy(new[-1])[1],15,delta=1.1)
    def test_shared_vertex_stays_exact(self):
        # 상대 선과 같은 좌표를 나눠 쓰는 꼭짓점은 반올림하지 않고 그대로 남는다
        new,_=cut_at_contact(self.OLD,0,66,self.OTHER,Q);self.assertEqual(new[0],self.OLD[1])
    def test_contact_nearest_to_dot_wins(self):
        # 꼬리가 상대 노선에 두 번 닿으면(위로 겹쳐 감) 역 점에 가까운 접속에서 자른다
        old=ll((0,120),(0,-200));oth=[ll((-50,100),(50,100)),ll((-50,30),(50,30))]
        _,s=cut_at_contact(old,0,120,oth,Q);self.assertAlmostEqual(s,90,delta=1.5)
    def test_no_touch_uses_smallest_gap(self):
        # 원본도 8 m 떨어진 상대(立野): 원본만큼만 지키고 더 벌리지 않는다
        old=ll((0,40),(0,-200));oth=[ll((-50,48),(50,48))]
        new,s=cut_at_contact(old,0,40,oth,Q);self.assertLessEqual(s,1.1);self.assertAlmostEqual(gap_m(new,oth,Q),8,delta=1.1)
if __name__=='__main__':unittest.main(verbosity=1)
