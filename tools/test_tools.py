# -*- coding: utf-8 -*-
# 파이프라인 도구가 함께 쓰는 함수의 시험. 자료를 읽고 고치는 함수가 틀린 입력을 말없이 지나치지 않는지 지어낸 자료로 본다
#   python3 -I tools/test_tools.py
import json,os,shutil,subprocess,sys,tempfile,unittest
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
import common,lib,rules
class Rows(unittest.TestCase):
    """lib._rows: data/source의 행 읽기"""
    def read(self,text):
        with tempfile.TemporaryDirectory() as d:
            with open(os.path.join(d,'a.yaml'),'w',encoding='utf-8') as o:o.write(text)
            return lib._rows(d)
    def test_good(self):self.assertEqual(self.read('# 머리\n\n- {"id": "a"}\n- {"id": "b"}\n'),[{'id':'a'},{'id':'b'}])
    def test_malformed_line_stops(self):
        for bad in(' - {"id": "b"}','-{"id": "b"}','{"id": "b"}'):
            with self.assertRaises(SystemExit) as e:self.read('- {"id": "a"}\n'+bad+'\n')
            self.assertIn('a.yaml:2',str(e.exception))
class Period(unittest.TestCase):
    """lib.clip_period: 기간 자르기, rules.name_days: 계통에서 쓰는 이름의 기간"""
    def test_clip(self):
        c=lib.clip_period
        self.assertEqual(c('1950-XX-XX','ongoing','1950-01-01','1970-04-01'),('1950-XX-XX','1970-04-01'))
        self.assertEqual(c('1948-01-01','1960-01-01','1950-01-01','1970-04-01'),('1950-01-01','1960-01-01'))
        self.assertEqual(c(None,'ongoing',None,'ongoing'),(None,'ongoing'));self.assertEqual(c('1955-01-01','ongoing',None,'1955-01-01')[1],'1955-01-01')
    def test_name_days(self):
        R=[(None,None,'1','2'),('l',None,'2','3'),('l','r_a','3','4'),('m',None,'4','5')]
        self.assertEqual(rules.name_days(R,'l','r_a'),[('1','2'),('2','3'),('3','4')]);self.assertEqual(rules.name_days(R,'l','r_b'),[('1','2'),('2','3')])
class PairEdges(unittest.TestCase):
    """lib.pair_edges: 두 노드로 적은 열쇠로 칸 찾기"""
    def setUp(self):
        self.old=lib._SPLIT_SRC;self.addCleanup(lambda:setattr(lib,'_SPLIT_SRC',self.old));lib._SPLIT_SRC={'n_new':('n_a',{'l_moved'})}
        self.e={i:dict(id=i,a=a,b=b,seed_line=l) for i,a,b,l in (('e1','n_a','n_b','l_kept'),('e2','n_b','n_a','l_moved'),('e3','n_b','n_c','l_kept'))}
    def ids(self,key):k,v=lib.pair_edges(self.e,key);return k,[e['id'] for e in v]
    def test_plain(self):self.assertEqual(self.ids('n_a|n_b'),('n_a|n_b',['e1','e2']))
    def test_split_id_takes_only_the_moved_line(self):self.assertEqual(self.ids('n_new|n_b'),('n_a|n_b',['e2']))
    def test_unknown(self):self.assertEqual(self.ids('n_a|n_c'),('n_a|n_c',[]))
class LineMid(unittest.TestCase):
    """lib.line_mid: 꺾은선 길이의 가운데"""
    def near(self,got,want):
        for a,b in zip(got,want):self.assertAlmostEqual(a,b,places=6)
    def test_two_points_is_not_an_end(self):self.near(lib.line_mid([[135.0,35.0],[135.001,35.002]]),[135.0005,35.001])
    def test_by_length_not_by_vertex(self):self.near(lib.line_mid([[135.0,35.0],[135.0,35.0001],[135.0,35.0002],[135.0,35.001]]),[135.0,35.0005])
    def test_bend(self):
        # 동서 토막은 위도의 cos만큼 짧다: 60도에서 경도 2는 위도 1과 같은 길이라 꺾인 자리가 가운데다
        self.near(lib.line_mid([[10.0,60.0],[10.0,60.0001],[10.0002,60.0001]]),[10.0,60.0001])
    def test_degenerate(self):self.near(lib.line_mid([[135.0,35.0]]),[135.0,35.0]);self.near(lib.line_mid([[135.0,35.0]]*2),[135.0,35.0])
class FuzzyDate(unittest.TestCase):
    """rules.fuzzy_date: 모호한 날짜 머리말"""
    def test_decade_is_not_its_first_year(self):
        self.assertEqual(rules.fuzzy_date('1970年代'),'197X-XX-XX');self.assertEqual(rules.fuzzy_date('1970年'),'1970-XX-XX')
class MapYears(unittest.TestCase):
    """lib.first_year·last_year: 지도 연도 필터의 처음 해·마지막 해. 끝 날짜는 운행하지 않는 첫날이다"""
    def test_january_first_end_is_the_year_before(self):
        for end,want in(('1966-01-01',1965),('1966-01-02',1966),('1966-12-31',1966),('1967-01-01',1966),('1966-XX-XX',1966),('[1965-10-01..1966-01-01]',1965),('1966',1966)):self.assertEqual(lib.last_year(end),want,end)
    def test_start_keeps_its_year(self):
        for start,want in(('1966-01-01',1966),('[1965-12-01..1966-01-01]',1965),('196X-XX-XX',1960)):self.assertEqual(lib.first_year(start),want,start)
    def test_open_ends(self):
        for v in(None,'','ongoing','9999'):self.assertEqual((lib.first_year(v),lib.last_year(v)),(None,None))
class WikiPages(unittest.TestCase):
    """common.wiki_pages: 넘겨주기와 그 대상을 한 묶음에 물은 답"""
    def test_title_and_its_redirect_in_one_batch(self):
        q={'normalized':[{'from':'a駅 ','to':'a駅'}],'redirects':[{'from':'옛駅','to':'지금駅'},{'from':'더 옛駅','to':'지금駅'}],'pages':[{'title':'지금駅','n':1},{'title':'a駅','n':2}]}
        got={t:p['n'] for t,p in common.wiki_pages(q,['지금駅','옛駅','더 옛駅','a駅 ','없음駅'])}
        self.assertEqual(got,{'지금駅':1,'옛駅':1,'더 옛駅':1,'a駅 ':2})
    def test_redirect_loop_ends(self):
        self.assertEqual(common.wiki_pages({'redirects':[{'from':'a','to':'b'},{'from':'b','to':'a'}]},['a']),[])
class PmtilesBounds(unittest.TestCase):
    """배포하는 지도 파일의 머리 경계(pmtiles.set_bounds·bad_bounds)"""
    def file(self,d,name,box):
        import pmtiles,struct
        p=os.path.join(d,name);h=bytearray(b'PMTiles\x03'+bytes(range(8,127)));struct.pack_into('<4i',h,102,*(round(v*1e7) for v in box))
        with open(p,'wb') as f:f.write(bytes(h)+b'tail')
        return p
    def read(self,p):
        with open(p,'rb') as f:return f.read()
    def test_only_bounds_bytes_change(self):
        import pmtiles
        with tempfile.TemporaryDirectory() as d:
            p=self.file(d,'rail.pmtiles',(127.65,26.19,145.75,45.42));old=self.read(p);pmtiles.set_bounds(p);new=self.read(p)
            self.assertEqual(pmtiles.bounds(p),(-180,-85,180,85));self.assertEqual(new[102:118].hex(),'002eb694'+'800756cd'+'00d2496b'+'80f8a932')
            self.assertEqual((old[:102],old[118:]),(new[:102],new[118:]))
    def test_missing_and_narrow_files_are_named(self):
        import pmtiles
        with tempfile.TemporaryDirectory() as d:
            self.file(d,'base.pmtiles',pmtiles.WORLD);p=self.file(d,'rail.pmtiles',(127.65,26.19,145.75,45.42))
            self.assertEqual([x for x,_ in pmtiles.bad_bounds(d)],['rail.pmtiles','rail-osm.pmtiles'])
            pmtiles.set_bounds(p);self.file(d,'rail-osm.pmtiles',pmtiles.WORLD);self.assertEqual(pmtiles.bad_bounds(d),[])
    def test_other_files_are_refused(self):
        import pmtiles
        with tempfile.TemporaryDirectory() as d:
            p=os.path.join(d,'x')
            with open(p,'wb') as f:f.write(b'x'*200)
            self.assertRaises(ValueError,pmtiles.set_bounds,p);self.assertEqual(self.read(p),b'x'*200)
class RemapEdges(unittest.TestCase):
    """remap_edges.py: 둘로 나눈 새 번호가 다른 칸의 옛 번호와 같아도 한 번만 옮긴다"""
    def test_split_number_is_not_remapped_again(self):
        with tempfile.TemporaryDirectory() as d:
            def put(f,x):
                p=os.path.join(d,f);os.makedirs(os.path.dirname(p),exist_ok=True)
                with open(p,'w',encoding='utf-8') as o:o.write(x if isinstance(x,str) else json.dumps(x,ensure_ascii=False))
            ov='data/overrides/'
            shutil.copytree(lib.ROOT+'/tools',d+'/tools',ignore=lambda p,n:[x for x in n if not x.endswith('.py')])
            with open(os.path.join(lib.ROOT,'data','sources.json'),encoding='utf-8') as f:put('data/sources.json',f.read())
            put(ov+'as_of.json',{'as_of':'2026-01-01','edition':'t'});put(ov+'hand_tables.json',{'tables':{}});put(ov+'edge_insert.json',{'rows':[]})
            put('data/source/provenance/hand_rows.json',{'rows':[]})
            put(ov+'km.json',{'list':['e_000100','e_000101']});put(ov+'edge_keys.json',{'e_000100':'l_x|n_a|n_c','e_000101':'l_x|n_c|n_d'})
            put('data/source/edges/a.yaml',''.join('- '+json.dumps(dict(id=i,seed_line='l_x',a=a,b=b))+'\n' for i,a,b in(('e_000101','n_a','n_b'),('e_000102','n_b','n_c'),('e_000103','n_c','n_d'))))
            subprocess.run([sys.executable,'-I',os.path.join(d,'tools','remap_edges.py')],check=True,stdout=subprocess.PIPE,env=dict(os.environ,NORIORI_SEED_FORCE='1'))
            with open(os.path.join(d,ov,'km.json'),encoding='utf-8') as f:self.assertEqual(json.load(f)['list'],['e_000101','e_000102','e_000103'])
if __name__=='__main__':unittest.main(verbosity=0)
