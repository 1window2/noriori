# -*- coding: utf-8 -*-
# 선 끝 접속 지키기(line_ends)의 단위 시험. python3 -I tools/test_line_ends.py
import os,sys,math,unittest
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from line_ends import gap_m,cut_at_contact,judged_by,side_spur,moved_ends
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
class Judged(unittest.TestCase):
    # OSM 아닌 선은 OSM에만 있는 상대 칸을 보고 모양을 정하지 않는다. OSM 선은 둘 다 본다
    GEO={'e_a':1,'e_b':1}
    def test_clean_ignores_osm_only(self):self.assertEqual(judged_by('e_a',{'e_b','e_osm'},self.GEO),{'e_b'})
    def test_osm_sees_all(self):self.assertEqual(judged_by('e_osm',{'e_b','e_osm2'},self.GEO),{'e_b','e_osm2'})
class Spur(unittest.TestCase):
    # 동서로 곧은 본선. 역 점은 북쪽 17 m의 엇갈리는 노선 위에 있고 두 칸이 거기까지 갔다 돌아온다 (伊予鉄道 大手町駅前)
    def test_both_edges_leave_the_line(self):
        s,(lon,lat)=side_spur(ll((-3,17),(0,0),(-300,2)),ll((-3,17),(0,0),(300,-2)))
        self.assertAlmostEqual(s,17.3,delta=2.1);self.assertAlmostEqual(xy((lon,lat))[1],0,delta=2.1)   # 두 칸이 2 m 넘게 벌어지는 자리까지라 조금 지나친다
    def test_station_on_the_line(self):
        self.assertIsNone(side_spur(ll((0,0),(-300,2)),ll((0,0),(300,-2))))
    def test_branching_station(self):
        # 두 칸이 한쪽으로 나가 200 m 뒤에 갈라지는 역 (大沼·鶴見)
        self.assertIsNone(side_spur(ll((0,0),(200,0),(500,60)),ll((0,0),(200,0),(500,-60))))
    def test_switchback(self):
        # 스위치백: 한 칸은 역에서 곧게 나가고 다른 칸이 중간에서 갈라진다 (二本木)
        self.assertIsNone(side_spur(ll((0,0),(200,0),(500,0)),ll((0,0),(200,0),(190,300))))
    def test_short_step_is_not_a_spur(self):
        self.assertIsNone(side_spur(ll((0,6),(0,0),(-300,0)),ll((0,6),(0,0),(300,0))))
class MovedEnds(unittest.TestCase):
    OSM={'o':{'coords':ll((0,0),(50,40))},'u':{'coords':ll((100,0),(150,40))}};GEO={'g':{'coords':ll((-300,0),(300,0))}}
    def test_only_listed_ends(self):
        # u의 앞 끝도 g 위에 있지만 옮긴 끝으로 적히지 않았으면 OSM 좌표다
        p,b=moved_ends([dict(edge='o',end='a',onto='g')],self.OSM,self.GEO);c=self.OSM['o']['coords'][0];self.assertEqual((p,b),({(round(c[0],6),round(c[1],6))},[]))
    def test_stale_rows(self):
        R=[dict(edge='o',end='b',onto='g'),dict(edge='x',end='a',onto='g'),dict(edge='o',end='a',onto='x'),dict(edge='o',end='c',onto='g')]
        self.assertEqual(moved_ends(R,self.OSM,self.GEO),(set(),R))
class LinkDays(unittest.TestCase):
    """날짜별 선로 접속 간격(line_gaps.Links). 역 s에서 본선 x(칸 w·e)와 지선 y(칸 b)가 이어지고, 셋째 노선 z(칸 c)는 1920년까지 그 사이를 메운다"""
    def links(self,branch=(),own={}):
        import sqlite3
        from line_gaps import Links
        m=sqlite3.connect(':memory:')
        m.executescript("""create table node(id,group_id);create table node_position(node_id,lat,lon);create table edge(id,from_node,to_node);create table edge_attr(edge_id,line_id,valid_from_lo,valid_to_hi,valid_to);
        create table edge_life(edge_id,valid_from_lo,valid_to,valid_to_hi);create table track_link(at_node,line_a,line_b,valid_from_lo,valid_to_hi);
        create table route(id,line_id);create table route_stop(route_id,node_id,seq);create table route_link(route_id,seq,kind,other_line_id,other_node);""")
        m.executemany('insert into node values(?,?)',[(n,n) for n in 'spqrt']);m.executemany('insert into node_position values(?,?,?)',[(n,*Q) for n in 'spqrt'])
        for e,l,o,f,t in (('w','x','p','1900-01-01','1950-01-01'),('e','x','q','1900-01-01','ongoing'),('b','y','r','1910-01-01','1950-01-01'),('c','z','t','1900-01-01','1920-01-01')):
            m.execute('insert into edge values(?,?,?)',(e,'s',o));m.executemany('insert into edge_attr values(?,?,?,?,?)',[(e,l_,f_,t_,t_) for l_,f_,t_ in own.get(e,[(l,f,t)])]);m.execute('insert into edge_life values(?,?,?,?)',(e,f,t,t))
        m.execute("insert into track_link values('s','y','x','1910-01-01','1950-01-01')");return Links(m,branch)
    MAIN=dict(w=ll((0,0),(-300,0)),e=ll((0,0),(300,0)))
    def test_worst_day_is_not_hidden_by_another_era(self):
        g={**self.MAIN,'b':ll((0,40),(0,300)),'c':ll((0,-50),(0,60))};r=self.links().worst('s',g)
        (k,(v,day,one,two)),=r.items();self.assertEqual((k,day,one,two),(('s','x','y'),'1920-01-01',['e','w'],['b']));self.assertAlmostEqual(v,40,delta=.1)
    def test_line_to_line_not_end_to_end(self):
        # 지선이 본선 칸의 중간(끝에서 60 m)에서 갈라져 나와도 이어진 것이다
        g={**self.MAIN,'b':ll((60,0),(60,300)),'c':ll((0,-50),(0,-60))};self.assertAlmostEqual(self.links().worst('s',g)['s','x','y'][0],0,delta=.01)
    def test_severed(self):
        K=self.links();old={**self.MAIN,'b':ll((0,0),(0,300)),'c':ll((0,-50),(0,-60))}
        self.assertEqual(K.severed('s',old,{**old,'b':ll((0,41),(0,300))}),[('s','x','y')]);self.assertEqual(K.severed('s',old,{**old,'b':ll((0,2),(0,300))}),[])
        far={**old,'b':ll((0,90),(0,300))};self.assertEqual(K.severed('s',far,{**far,'b':ll((0,120),(0,300))}),[])
    def test_line_of_the_day(self):
        # 칸 b는 1930년에 노선 x에서 y로 갈렸다(盛岡 東北本線 → IGR). 지난 소속까지 한데 모으면 「한 노선」이라 0 m로 셈해져 틈이 숨는다
        K=self.links(own={'b':[('x','1910-01-01','1930-01-01'),('y','1930-01-01','1950-01-01')]});r=K.worst('s',{**self.MAIN,'b':ll((0,17),(0,300)),'c':ll((0,-50),(0,-60))})
        v,day,one,two=r['s','x','y'];self.assertAlmostEqual(v,17,delta=.1);self.assertEqual((day,one,two),('1930-01-01',['e','w'],['b']))
    def test_branch_counts_while_its_edge_lives(self):
        g={**self.MAIN,'b':ll((0,40),(0,300)),'c':ll((0,-50),(0,-60))};B=lambda e:[dict(edge=e,node='s',coords=ll((0,40),(0,0)))]
        self.assertAlmostEqual(self.links(B('b')).worst('s',g)['s','x','y'][0],0,delta=.01);self.assertAlmostEqual(self.links(B('c')).worst('s',g)['s','x','y'][0],40,delta=.1)
class Owned(unittest.TestCase):
    OWN=[('x','1900-01-01','2002-12-01'),('y','2002-12-01','9999-12-31')]
    def test_day_and_period(self):
        from line_gaps import owned,TODAY
        self.assertEqual(owned(self.OWN,'2002-11-30'),{'x'});self.assertEqual(owned(self.OWN,'2002-12-01'),{'y'});self.assertEqual(owned(self.OWN,TODAY),{'y'})
        self.assertEqual(owned(self.OWN,'1990-01-01','2010-01-01'),{'x','y'});self.assertEqual(owned(self.OWN,'1990-01-01','2002-12-01'),{'x'})
class Apart(unittest.TestCase):
    """승강장이 원래 떨어진 두 노선은 끊긴 것이 아니다"""
    def seats(self,sites,street='rail'):
        import sqlite3
        from line_gaps import Seats
        m=sqlite3.connect(':memory:');m.executescript('create table node(id,group_id);create table line(id,type);create table platform_line(node_id,line_id,lat,lon);create table station_platform(node_id,line_id,lat,lon);')
        m.execute("insert into node values('s','g')");m.executemany('insert into line values(?,?)',[('x','rail'),('y',street)]);return Seats(m,sites)
    def test_platform_distance(self):
        T={'x':{'s':ll((0,0),(200,0))},'y':{'s':ll((0,20),(200,20))}};S=self.seats(T)
        self.assertAlmostEqual(S.gap('g','x','y'),20,delta=.1);self.assertTrue(S.apart('g','x','y',22));self.assertFalse(S.apart('g','x','y',50))
        self.assertFalse(self.seats(T,'tram').apart('g','x','y',22));self.assertFalse(self.seats({}).apart('g','x','y',22))
        near={'x':T['x'],'y':{'s':ll((0,5),(200,5))}};self.assertFalse(self.seats(near).apart('g','x','y',17))      # 盛岡 IGR: 승강장이 붙어 있으면 17 m는 끊긴 것이다
class Refit(unittest.TestCase):
    def test_blend_moves_both_ends_without_a_step(self):
        from refit_geometry import blend
        from line_audit import end_leg,dist
        P,Q_=ll((0,4),(300,-4));t=blend(ll((0,0),(100,0),(200,0),(300,0)),P,Q_);self.assertLess(dist(t[0],P),.05);self.assertLess(dist(t[-1],Q_),.05)
        self.assertLess(end_leg(t)[1],20);self.assertLess(end_leg(t[::-1])[1],20)
    def test_severed_skips_platforms_apart(self):
        from refit_geometry import severed
        class K:
            def severed(s,g,a,b):return [('n','x','y'),('n','x','z')]
            def worst(s,g,b):return {('n','x','y'):(20.0,),('n','x','z'):(20.0,)}
        class S:
            def apart(s,g,a,b,v):return b=='y'
        self.assertEqual(severed(None,K(),S(),'g',{},{}),[('n','x','z')])
class Seat(unittest.TestCase):
    """칸 경계를 역 점에 맞추기(line_seat). 역 점은 (0,0)이고 본선은 남북, 원천의 칸 경계는 (0,53)이다 (泉佐野)"""
    DOT=(Q[1],Q[0])
    def run_(s,cells,tied=(),now=None,same=None,free=None,together=None,during=None):
        import line_seat as L
        c={k:(ll(*v),s.DOT) for k,v in cells.items()};t={frozenset(x) for x in tied};same=same or (lambda a,b:a[0]==b[0])
        do,log,stay=L.seat(c,together or (lambda a,b:True),lambda a,b:frozenset((a,b)) in t,same,free or (lambda a,b:True),set(c) if now is None else set(now),during=during or (lambda y,a,b:True))
        return {k:[xy(p) for p in (L.done(c[k][0],do[k]) if k in do else c[k][0])] for k in c},log,stay
    N=((0,53),(0,900));S_=((0,53),(0,0),(0,-900));B=((0,0),(300,-300))
    def near(s,p,q,m=.2):s.assertLess(math.hypot(p[0]-q[0],p[1]-q[1]),m,(p,q))
    def test_boundary_moves_to_dot(self):
        out,log,stay=self.run_({'m1':self.N,'m2':self.S_,'k':self.B},[('m1','k'),('m1','m2')])
        self.near(out['m1'][0],(0,0));self.near(out['m2'][0],(0,0));self.near(out['m1'][-1],(0,900));self.near(out['m2'][-1],(0,-900))
        self.assertEqual((log,stay),([dict(edge='m2',cut_m=53.0,to=['m1'])],[]))
    def test_track_is_kept_when_nobody_takes_it(self):
        # 종점 너머의 선로는 다른 칸이 그리지 않는다. 자르면 선로가 사라진다
        out,log,stay=self.run_({'m2':self.S_,'k':self.B});self.near(out['m2'][0],(0,53));self.assertEqual([x['why'] for x in stay],['alone'])
    def test_osm_piece_never_enters_other_cell(self):
        # OSM 칸(m2)의 토막을 OSM이 아닌 칸(m1)에 붙이지 않는다. 그러면 m2도 자르지 않아 선로가 남는다
        out,log,_=self.run_({'m1':self.N,'m2':self.S_},free=lambda a,b:a!='m2');self.near(out['m1'][0],(0,53));self.near(out['m2'][0],(0,53));self.assertEqual(log,[])
    def test_short_rest_is_not_cut(self):
        out,_,stay=self.run_({'m1':self.N,'m2':((0,53),(0,-15))});self.near(out['m2'][0],(0,53));self.assertEqual([x['why'] for x in stay],['rest'])
    def test_other_line_gets_no_piece(self):
        # 노선이 다르고 이어 타지도 않는 칸은 토막을 받지 않는다 (伏見: 직각으로 지나는 지하철)
        out,_,_=self.run_({'x1':self.N,'m2':self.S_});self.near(out['x1'][0],(0,53))
    def test_branch_point_is_kept(self):
        # 갈래가 역 점 앞 30 m에서 갈라지면, 갈래가 그 토막을 받아 역 점까지 온다
        out,_,_=self.run_({'m1':self.N,'m2':self.S_,'k':((0,30),(300,300))},[('m2','k')]);self.near(out['k'][0],(0,0));self.near(out['m2'][0],(0,0))
        # 받으면 되돌아 꺾이는 갈래면 이어 타는 칸이 갈라지는 자리까지 남는다 (米原)
        out,_,stay=self.run_({'m1':self.N,'m2':self.S_,'k':((0,30),(300,-300))},[('m2','k')])
        self.near(out['m2'][0],(0,30),1.6);self.near(out['m1'][0],(0,0));self.assertIn(('m2','link','k'),[(x['edge'],x['why'],x.get('by')) for x in stay])
    def test_goes_past_dot_to_crossing(self):
        # 갈래가 역 점 너머 네거리에서 갈라지면 같은 노선의 셋째 칸을 따라 거기까지 간다 (十日市町·烏丸今出川)
        c={'m1':((0,0),(0,900)),'m2':((0,0),(0,-900)),'k':((0,-50),(300,-50))}
        out,_,stay=self.run_(c,[('m1','k')]);self.near(out['m1'][0],(0,-50),2.5);self.near(out['m2'][0],(0,0));self.assertEqual([x['why'] for x in stay],['link'])
        # 셋째 칸이 그동안 내내 있지 않았거나, 이어 타지 않거나, 되돌아 나가야 하면 그대로다
        for k in (dict(tied=[('m1','k')],during=lambda y,a,b:False),dict(tied=[])):self.near(self.run_(c,**k)[0]['m1'][0],(0,0))
        self.near(self.run_({'m1':((0,0),(0,900)),'m2':((0,0),(3,40),(3,900)),'k':((3,60),(300,60))},[('m1','k')])[0]['m1'][0],(0,0))
    def test_donor_is_not_grown_later(self):
        # m1이 m2를 따라 늘었으면 m2는 다시 늘지 않는다. 표시해 둘 칸은 고른 셋째 칸이고, 이름이 맨 뒤인 칸(z1)이 아니다
        c={'m1':((0,0),(0,900)),'m2':((0,0),(0,-900)),'m5':((0,0),(2,900)),'j':((0,-50),(300,-50)),'k':((0,50),(300,50)),'z1':((0,400),(300,400))}
        out,_,_=self.run_(c,[('m1','j'),('m2','k')]);self.near(out['m1'][0],(0,-50),2.5);self.near(out['m2'][0],(0,0))
        self.near(self.run_(c,[('m2','k')])[0]['m2'][0],(0,50),2.5)
    def test_live_cell_needs_live_donor(self):
        # 토막을 받을 칸이 이미 없어진 칸뿐이면 지금 칸을 자르지 않는다
        out,_,_=self.run_({'m1':self.N,'m2':self.S_},now=['m2']);self.near(out['m2'][0],(0,53))
class KeepRest(unittest.TestCase):
    """한 매듭에 두 끝이 모두 든 칸(이름이 갈린 같은 역의 두 노드 사이)은 두 자르기를 더해서 본다"""
    def test_larger_cut_is_taken_back(self):
        from line_seat import keep_rest
        do={('e','a'):(40.0,[]),('e','b'):(50.0,[]),('f','a'):(5.0,[])};self.assertEqual(keep_rest(do,{'e':100.0,'f':30.0}),[(('e','b'),50.0)]);self.assertEqual(sorted(do),[('e','a'),('f','a')])
        do={('e','a'):(40.0,[]),('e','b'):(40.0,[])};self.assertEqual(keep_rest(do,{'e':100.0}),[]);self.assertEqual(len(do),2)      # 꼭 20 m 남으면 둔다
        do={('e','a'):(0,[[1,2]]),('e','b'):(90.0,[])};self.assertEqual(keep_rest(do,{'e':105.0}),[])   # 늘이기만 한 끝은 자르기가 아니다
    def test_cell_between_two_names_survives(self):
        # 100 m 칸 e가 같은 역의 두 노드 a(y=60)·b(y=45)를 잇는다. 끝마다 보면 60 m·55 m를 남기지만 둘을 자르면 15 m도 남지 않는다
        import line_seat as L
        from line_audit import cum,plane
        def run(ya,yb):
            shape={'e':ll((0,100),(0,0)),'p':ll((0,900),(0,100)),'q':ll((0,0),(0,-900)),'s':ll((0,100),(0,0),(1,-900)),'t':ll((1,900),(0,100),(0,0))};ends={'e':('a','b'),'p':('z','a'),'q':('b','y'),'s':('a','w'),'t':('v','b')}
            dots={'a':ll((0,ya))[0],'b':ll((0,yb))[0]};grp=dict(a='g',b='g',z='z',y='y',w='w',v='v')
            out,log,stay=L.seat_all(shape,ends,grp,{('p','q'):('a',1)},lambda e,n,c:tuple(dots[n]) if n in dots else None,lambda a,b:True,lambda a,b:True,lambda a,b:True,set(shape),lambda a,b,g:False,lambda y,a,b:True)
            return cum(plane(out['e']))[-1],[(x['node'],x['cut_m']) for x in log if x['edge']=='e'],[(x['node'],x['why'],x['m']) for x in stay if x['edge']=='e']
        m,log,stay=run(60,50);self.assertAlmostEqual(m,60,delta=.5);self.assertEqual((log,stay),([('a',40.0)],[('b','rest',50.0)]))
        m,log,stay=run(70,30);self.assertAlmostEqual(m,40,delta=.5);self.assertEqual((sorted(log),stay),([('a',30.0),('b',30.0)],[]))
class SeatAudit(unittest.TestCase):
    G={'n':'n','a':'a','b':'b','c':'c'};E={'m1':('a','n'),'m2':('n','b'),'k':('n','c')}
    L={'m1':ll((0,900),(0,53)),'m2':ll((0,53),(0,0),(0,-900)),'k':ll((0,0),(300,-300))}
    def test_offsets_count_both_ways(self):
        from line_seat import end_offsets
        got={(x['edge'],x['off_m']) for x in end_offsets(self.L,self.E,lambda e,n,c:(Q[1],Q[0]) if n=='n' else None)}
        self.assertEqual(got,{('m1',-53.0),('m2',53.0)})
    def test_third_cell_does_not_hide_the_hole(self):
        from line_seat import ride_gaps
        r={('m1','k'):('n',1),('m1','m2'):('n',1)};got=ride_gaps(self.L,self.L,self.E,self.G,r,lambda a,b:True)
        self.assertEqual([(x['edges'],x['gap_m'],x['now']) for x in got],[(['m1','k'],53.0,1)])
        self.assertEqual(ride_gaps(self.L,self.L,self.E,self.G,r,lambda a,b:True,[dict(edge='m1',node='n',drawn=ll((0,53),(0,0)))]),[])
        self.assertEqual(ride_gaps(self.L,self.L,self.E,self.G,r,lambda a,b:False),[])
    def test_ride_gap_uses_the_shared_node(self):
        # 옛 자리 o와 새 자리 n은 한 역 묶음이고 칸 w가 둘을 잇는다. w와 m은 n에서 닿는데, 묶음으로만 고르면 o 쪽 끝에서 재어 60 m 빈 것으로 보인다 (東青山)
        import sqlite3
        from line_gaps import rides
        from line_seat import ride_gaps
        def gap(ends,line,order):
            m=sqlite3.connect(':memory:');m.executescript('''create table node(id,group_id);create table edge(id,from_node,to_node);create table route_edge(route_id,edge_id,seq);create table route_stop(route_id,node_id,seq);create table edge_attr(edge_id,valid_to);
            create table route_link(route_id,seq,other_route_id,side,other_node,next_stop_node,terminal_node,valid_to,kind);create table service_part(service_id,edition,route_id,from_node,to_node,seq);create table service_edition(service_id,edition,valid_to);
            create table named_train_part(train_id,edition,path,route_id,from_node,to_node,seq);create table named_train_edition(train_id,edition,valid_to);create table through_corridor_part(corridor_id,route_id,from_node,to_node,seq);create table through_corridor(id,valid_to);''')
            g={'o':'g','n':'g','z':'z'};m.executemany('insert into node values(?,?)',g.items());m.executemany('insert into edge values(?,?,?)',[(e,*v) for e,v in ends.items()])
            m.executemany('insert into route_edge values(?,?,?)',[('r',e,i) for i,e in enumerate(order)]);r=rides(m);self.assertEqual([n for n,_ in r.values()],['n'])
            return ride_gaps(line,line,ends,g,r,lambda a,b:True)
        W,M=ll((0,900),(0,0)),ll((0,0),(0,-900))
        for a,b in (('w','x'),('x','w')):
            for w,wl in ((('o','n'),W),(('n','o'),W[::-1])):
                for x,xl in ((('n','z'),M),(('z','n'),M[::-1])):self.assertEqual(gap({'w':w,'x':x},{'w':wl,'x':xl},(a,b)),[])
        # 칸의 방향도 그 노드로 정한다: w의 n 쪽 끝이 x의 토막 한가운데에 닿는다. 묶음만 보면 w를 o 쪽 끝부터 읽어 40 m로 잰다
        self.assertEqual(gap({'w':('o','n'),'x':('n','z')},{'w':W,'x':ll((-40,-3),(900,-3))},('w','x')),[])
        # 정말 빈 곳은 그대로 센다
        self.assertEqual([x['gap_m'] for x in gap({'w':('o','n'),'x':('n','z')},{'w':W,'x':ll((0,-30),(0,-900))},('w','x'))],[30.0])
    def test_lost_track_is_reported(self):
        from line_seat import lost
        cut=dict(self.L,m2=ll((0,0),(0,-900)));self.assertEqual({x['edge'] for x in lost(self.L,cut,self.E,self.G,lambda a,b:True)},{'m2'})
        self.assertEqual(lost(self.L,dict(cut,m1=ll((0,900),(0,0))),self.E,self.G,lambda a,b:True),[])
if __name__=='__main__':unittest.main(verbosity=1)
