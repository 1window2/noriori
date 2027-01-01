# -*- coding: utf-8 -*-
# 환승역의 노선별 역 점(타일 층 linestop, tools/linestop.py)의 단위 시험과, 이 빌드의 타일을 통째로 읽는 전국 검사
#   python3 -I tools/test_linestop.py
import collections,math,os,sqlite3,sys,unittest
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
import linestop,mvt,pmtiles
from lib import BUILD,load
RAIL,OSM='rail.pmtiles','rail-osm.pmtiles'
PROPS={'k','sh','node','nodes','ja','ko','en','closed','fy','ty'}
# 평소 지도의 층이 싣는 속성. linestop을 더하면서 바뀌지 않아야 한다
FIELDS=dict(edge={'n','closed','fy','ty','br'},station={'g','hub','node','sh','ja','ko','en','closed','fy','ty'},hubnode={'sh','node','nodes','kind','sc','one','ja','ko','en','closed','fy','ty'},
    platform={'sh','c','g','nodes','lines','sc','closed','fy','ty'},platformmark={'node','sc','closed'},spoke={'sh','nodes','sc','closed','fy','ty'},walk={'a','b','sc','closed','fy','ty'})
def gap(q,lines,unit):
    """점 q에서 선들까지의 거리 (m). 좌표는 타일의 정수 좌표, unit은 한 칸의 길이"""
    best=math.inf
    for l in lines:
        for (ax,ay),(bx,by) in zip(l,l[1:]):
            dx,dy=bx-ax,by-ay;ll=dx*dx+dy*dy;t=max(0,min(1,((q[0]-ax)*dx+(q[1]-ay)*dy)/ll)) if ll else 0
            best=min(best,math.hypot(ax+t*dx-q[0],ay+t*dy-q[1]))
    return best*unit
def read(path):
    """타일 파일 하나: at {배율: 열쇠마다 점의 수}, far {열쇠: 제 칸의 선까지 m}, props {열쇠: 속성}, edges {칸: 속성}, seen {층: 속성 묶음의 수}, fields {층: 속성 이름}"""
    at=collections.defaultdict(collections.Counter);far={};props={};edges={};seen=collections.defaultdict(collections.Counter);r=pmtiles.Reader(path)
    for z,x,y,b in r.tiles():
        last=z==r.maxz;d=mvt.decode(b,want={'linestop','edge','hubnode','platform','platformmark','spoke'} if last else {'linestop'})
        # 타일의 버퍼에 걸친 점은 이웃 타일의 것이다
        mine=lambda l:[(p,q) for g,p,qs in d.get(l,(0,[]))[1] for q in qs if 0<=q[0]<d[l][0] and 0<=q[1]<d[l][0]]
        for p,_ in mine('linestop'):at[z][p['k']]+=1
        if not last:continue
        by=collections.defaultdict(list)
        for g,p,ls in d.get('edge',(0,[]))[1]:
            edges[p['n']]=p
            if 'br' not in p:by[p['n']]+=ls   # 직통 연결 가지(br)는 칸의 선이 아니다
        for p,q in mine('linestop'):
            ext=d['linestop'][0];la=mvt.to_lonlat(z,x,y,ext,*q)[1]
            props[p['k']]=p;far[p['k']]=gap(q,by.get(p['k']//2,()),40075016.7*math.cos(math.radians(la))/2**z/ext)
        for l in ('hubnode','platform','platformmark'):
            for p,_ in mine(l):seen[l][tuple(sorted(p.items()))]+=1
        for g,p,_ in d.get('spoke',(0,[]))[1]:seen['spoke'][tuple(sorted(p.items()))]=1
    fields={l['id']:set(l['fields']) for l in r.metadata()['vector_layers']};r.close()
    return dict(at=at,far=far,props=props,edges=edges,seen=seen,fields=fields)
def audit(want,osm,rail,osmf):
    """전국 불변식을 어긴 것 {이름: 목록}. want는 있어야 할 열쇠 {열쇠: (환승역 배치, 노드)}, osm은 OSM 선형인 칸 번호들, rail·osmf는 두 파일을 read로 읽은 것"""
    bad=collections.defaultdict(list)
    for z in range(linestop.MINZ,linestop.MAXZ+1):
        n=rail['at'][z]+osmf['at'][z]
        for k in want.keys()|n.keys():
            if n[k]!=(k in want):bad['count'].append((z,k,n[k]))
        for f in (rail,osmf):
            if f['at'][z]!=f['at'][linestop.MAXZ]:bad['zoom'].append((z,sum(f['at'][z].values()),sum(f['at'][linestop.MAXZ].values())))
    for f in (rail,osmf):bad['zoom']+=[(z,len(c)) for z,c in f['at'].items() if c and not linestop.MINZ<=z<=linestop.MAXZ]
    for k,p in rail['props'].items():
        if k//2 in osm or k//2 in osmf['edges']:bad['osm_leak'].append(k)
    for k,p in osmf['props'].items():
        if k//2 in rail['edges']:bad['wrong_file'].append(k)
    for f in (rail,osmf):
        for k,p in f['props'].items():
            e=f['edges'].get(k//2)
            if e and not f['far'][k]<=linestop.ON_LINE_M:bad['off_line'].append((k,f['far'][k]))
            if set(p)!=PROPS:bad['props'].append((k,sorted(set(p)^PROPS)))
            elif k in want and (p['sh'],p['node'])!=want[k]:bad['props'].append((k,p['sh'],p['node']))
            # 점은 제 칸보다 오래 보이지 않는다: 폐선을 끄거나 해를 고르면 선과 함께 숨는다
            elif e and (p['closed']<e['closed'] or p['fy']<e.get('fy',0) or p['ty']>e['ty']) or p['fy']>p['ty']:bad['years'].append((k,p,e))
    return {n:v for n,v in bad.items() if v}
def made(**over):
    """점 둘(칸 5는 rail, 칸 6은 OSM)이 바르게 든 두 파일과 있어야 할 것"""
    def f(k,n):
        p=dict(k=k,sh='h',node='a',nodes='a,b',ja='あ',ko='아',en='A',closed=0,fy=1950,ty=9999)
        return dict(at=collections.defaultdict(collections.Counter,{z:collections.Counter([k]) for z in range(8,15)}),far={k:.2},props={k:p},edges={n:dict(n=n,closed=0,fy=1950,ty=9999)})
    return {10:('h','a'),13:('h','a')},{6},f(10,5),f(13,6)
class Place(unittest.TestCase):
    LINE=[[139.0,35.0],[139.0,35.01]];M=1/(math.cos(math.radians(35))*111320)
    def test_dot_on_line_stays(self):self.assertEqual(linestop.place([(35.005,139.0+.5*self.M)],[(35.005,139.001)],self.LINE),(35.005,139.0+.5*self.M,False))
    def test_far_dot_is_projected_from_own_platform(self):
        """묶음 점이 떨어져 있으면 묶음 점이 아니라 제 승강장 자리를 내린다"""
        la,lo,moved=linestop.place([(35.005,139.0+30*self.M)],[(35.006,139.0+10*self.M)],self.LINE);self.assertTrue(moved);self.assertAlmostEqual(la,35.006,6);self.assertAlmostEqual(lo,139.0,7)
    def test_dot_just_over_the_limit_moves(self):self.assertTrue(linestop.place([(35.005,139.0+.9*self.M)],[(35.005,139.0)],self.LINE)[2])
    def test_no_dot_left(self):self.assertTrue(linestop.place([],[(35.005,139.0)],self.LINE)[2])   # OSM 선 위 점을 뺀 rail 칸
    def test_no_line(self):self.assertEqual(linestop.place([(35.0,139.5)],[(1,1)],None),(35.0,139.5,False))
    def test_rows_of_own_line_first(self):
        r=[('l1',1),(None,2),('l2',3)];self.assertEqual(linestop.pick(r,{'l2'}),[('l2',3)]);self.assertEqual(linestop.pick(r,{'l9'}),[(None,2)]);self.assertEqual(linestop.pick(r[:1],{'l9'}),r[:1])
    def test_keys_do_not_meet(self):self.assertEqual([linestop.key(n,e) for n in (1,2) for e in (0,1)],[2,3,4,5])
class Contract(unittest.TestCase):
    """노선이 빈 승강장 행은 제 행이 없는 나머지 노선의 자리다. linestop.pick, gen_tiles의 on_own_line·pspan, check_geometry의 platform_closed, 앱(core spotlight.dart)이 함께 지킨다 (DESIGN §7.2 표 4·§7.5)"""
    ROWS=[(None,'rest'),('l1','one'),('l2','two')]
    def test_own_row_then_rest_row(self):
        got=lambda *l:[r[1] for r in linestop.pick(self.ROWS,set(l))]
        self.assertEqual([got('l1'),got('l2'),got('l8'),got('l9')],[['one'],['two'],['rest'],['rest']])
        self.assertEqual(got('l1','l8'),['one'])        # 때에 따라 두 노선의 것이던 칸은 제 행이 있는 노선의 자리다
        self.assertEqual(got('l1','l2'),['one','two'])
    def test_row_order_does_not_matter(self):
        for r in (self.ROWS,self.ROWS[::-1]):self.assertEqual(linestop.pick(r,{'l9'}),[(None,'rest')])
class Years(unittest.TestCase):
    def test_overlap(self):
        self.assertEqual(linestop.years(('1950-04-01','ongoing'),[('1960-01-01','9999')]),dict(closed=0,fy=1960,ty=9999))
        self.assertEqual(linestop.years(('1950-04-01','1970-06-01'),[('1940-01-01','9999')]),dict(closed=1,fy=1950,ty=1970))
    def test_old_station_on_live_edge(self):self.assertEqual(linestop.years(('1908-09-23','ongoing'),[('1908-09-23','1980-04-01')]),dict(closed=1,fy=1908,ty=1980))
    def test_two_lines_join(self):self.assertEqual(linestop.years(('1908-09-23','ongoing'),[('1908-09-23','1987-04-01'),('1987-04-01','9999')]),dict(closed=0,fy=1908,ty=9999))
    def test_unknown_start_and_new_year_end(self):
        self.assertEqual(linestop.years((None,'1970-01-01'),[]),dict(closed=1,ty=1969));self.assertEqual(linestop.years(('1950-04-01','ongoing'),[(None,None)]),dict(closed=0,fy=1950,ty=9999))
class Rules(unittest.TestCase):
    """전국 검사가 망가진 타일에서 정말 걸리는가"""
    def bad(self,f):
        w,o,r,s=made();f(w,r,s);return set(audit(w,o,r,s))
    def test_good(self):self.assertEqual(self.bad(lambda w,r,s:None),set())
    def test_missing_and_double(self):
        self.assertIn('count',self.bad(lambda w,r,s:w.update({99:('h','a')})))
        self.assertIn('count',self.bad(lambda w,r,s:[c.update([10]) for c in r['at'].values()]))
        self.assertIn('count',self.bad(lambda w,r,s:w.pop(10)))
    def test_dropped_at_one_zoom(self):self.assertEqual(self.bad(lambda w,r,s:r['at'][9].clear()),{'count','zoom'})
    def test_shown_too_early(self):self.assertEqual(self.bad(lambda w,r,s:r['at'][7].update([10])),{'zoom'})
    def test_off_line(self):self.assertEqual(self.bad(lambda w,r,s:r['far'].update({10:1.01})),{'off_line'})
    def test_osm_leak(self):
        def leak(w,r,s):
            r['props'][13]=dict(s['props'].pop(13));r['far'][13]=0
        self.assertEqual(self.bad(leak),{'osm_leak'})
    def test_rail_point_in_osm_file(self):
        def swap(w,r,s):s['props'][10]=r['props'].pop(10)
        self.assertEqual(self.bad(swap),{'wrong_file'})
    def test_property_and_years(self):
        self.assertEqual(self.bad(lambda w,r,s:r['props'][10].pop('ko')),{'props'});self.assertEqual(self.bad(lambda w,r,s:r['props'][10].update(node='b')),{'props'})
        self.assertEqual(self.bad(lambda w,r,s:r['edges'][5].update(closed=1,ty=1970)),{'years'})
    def test_gap(self):
        self.assertAlmostEqual(gap((5,3),[[(0,0),(10,0)]],.5),1.5);self.assertEqual(gap((5,3),[],1),math.inf)
class Nation(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        pmtiles.need(BUILD,(*pmtiles.FILES,'pack-master.sqlite'))
        # 앱이 아는 칸만 본다(화물 전용 노선은 팩에 없다)
        cls.m=sqlite3.connect('file:'+os.path.join(BUILD,'pack-master.sqlite')+'?mode=ro',uri=True);hub=dict(cls.m.execute('select node_id,hub_id from station_platform'))
        num={e:(n,a,b) for e,n,a,b in cls.m.execute('select id,n,from_node,to_node from edge')}
        cls.want={linestop.key(n,i):(hub[x],x) for n,a,b in num.values() for i,x in enumerate((a,b)) if x in hub}
        cls.osm={num[g['edge']][0] for g in load('geometry') if g.get('source')=='osm' and g['edge'] in num}
        cls.rail,cls.osmf=(read(os.path.join(BUILD,f)) for f in (RAIL,OSM))
    def test_every_line_stop(self):
        bad=audit(self.want,self.osm,self.rail,self.osmf);self.assertEqual({n:(len(v),v[:5]) for n,v in bad.items()},{});self.assertGreater(len(self.want),2000)
        far=[v for f in (self.rail,self.osmf) for k,v in f['far'].items() if k//2 in f['edges']]
        for name,f in ((RAIL,self.rail),(OSM,self.osmf)):print(name,'linestop',' '.join(f'z{z}:{sum(f["at"][z].values())}' for z in range(linestop.MINZ,linestop.MAXZ+1)))
        print(f'제 선까지 가장 먼 점 {max(far):.3f} m, 선 없는 칸의 점 {len(self.want)-len(far)}')
    def test_platform_without_line_is_the_rest(self):
        """모든 환승역에서: 서는 노선은 제 행이나 빈 행 가운데 하나에만 들고, 빈 행은 나머지 노선이 있을 때만 있으며, 타일의 승강장 점은 그 노선들이 다 끝났을 때만 폐선이다"""
        q=lambda s:self.m.execute(s).fetchall();rows=collections.defaultdict(list);ends=collections.defaultdict(dict)
        for h,c,n,l in q('select hub_id,cluster_id,node_id,line_id from station_platform'):rows[n].append((l,(h,c)))
        for n,l,t in q("select s.node_id,r.line_id,max(case when s.valid_to='ongoing' then '9999' else s.valid_to_hi end) from route_stop s join route r on r.id=s.route_id where s.is_stop=1 group by 1,2"):ends[n][l]=t
        stray=[];idle=[];shut=collections.defaultdict(list)
        for n,rs in rows.items():
            owned={l for l,_ in rs if l};served=collections.defaultdict(list)
            for l,t in ends[n].items():
                got=linestop.pick(rs,{l})
                if {r[0] for r in got}!={l if l in owned else None}:stray.append((n,l,got))
                for r in got:served[r].append(t)
            for r in rs:
                if r[0] is None and not served[r]:idle.append(n)
                # 그 노드에 서지 않는 노선의 행은 노드 전체로 본다
                shut[r[1]].append(max(served[r] or ends[n].values(),default='9999')!='9999')
        self.assertEqual((stray[:5],idle[:5]),([],[]));self.assertGreater(sum(l is None for rs in rows.values() for l,_ in rs),500)
        tile={(p['sh'],p['c']):p['closed'] for f in (self.rail,self.osmf) for p in map(dict,f['seen']['platform'])}
        self.assertEqual({k:v for k,v in tile.items() if v!=int(all(shut[k]))},{});self.assertEqual(set(tile),set(shut))
    def test_points_without_line_are_zero_km(self):
        for f in (self.rail,self.osmf):
            for k in f['props']:
                if k//2 not in f['edges']:self.assertEqual(self.m.execute('select coalesce(max(k.m),0) from edge e join edge_km k on k.edge_id=e.id where e.n=?',(k//2,)).fetchone()[0],0,k)
    def test_world_bounds(self):self.assertEqual(pmtiles.bad_bounds(BUILD),[])
    def test_other_layers_are_intact(self):
        """환승역의 평소 층은 그대로다: 배치마다 통합 노드 한 벌(폐선이 섞이면 a·o 두 벌), 묶음마다 승강장 점 하나, 승강장 행마다 탄 표시 점 하나, 연결선은 승강장이 있는 묶음의 것"""
        seen=lambda l:[(dict(p),n) for f in (self.rail,self.osmf) for p,n in f['seen'][l].items()];q=lambda s:self.m.execute(s).fetchall()
        sc=collections.defaultdict(list)
        for p,n in seen('hubnode'):sc[p['sh']]+=[p.get('sc','')]*n
        self.assertEqual(set(sc),{h for (h,) in q('select distinct hub_id from station_platform')});self.assertEqual({tuple(sorted(v)) for v in sc.values()},{('',),('a','o')})
        self.assertEqual(collections.Counter({(p['sh'],p['c']):n for p,n in seen('platform')}),collections.Counter(q('select distinct hub_id,cluster_id from station_platform')))
        mark=collections.Counter()
        for p,n in seen('platformmark'):mark[p['node']]+=n
        self.assertEqual(mark,collections.Counter(n for (n,) in q('select node_id from station_platform')))
        spoke={p['sh'] for p,_ in seen('spoke')};self.assertLessEqual(spoke,set(sc));self.assertGreater(len(spoke),len(sc)*.8)
        for f in (self.rail,self.osmf):
            for l,p in f['fields'].items():
                if l in FIELDS:self.assertLessEqual(p,FIELDS[l],l)
        self.assertEqual(self.osmf['seen']['hubnode'],{})
if __name__=='__main__':unittest.main()
