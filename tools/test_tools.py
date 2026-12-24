# -*- coding: utf-8 -*-
# 파이프라인 도구가 함께 쓰는 함수의 시험. 자료를 읽고 고치는 함수가 틀린 입력을 말없이 지나치지 않는지 지어낸 자료로 본다
#   python3 -I tools/test_tools.py
import os,sys,tempfile,unittest
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
import lib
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
class PairEdges(unittest.TestCase):
    """lib.pair_edges: 두 노드로 적은 열쇠로 칸 찾기"""
    def setUp(self):
        self.old=lib._SPLIT_SRC;self.addCleanup(lambda:setattr(lib,'_SPLIT_SRC',self.old));lib._SPLIT_SRC={'n_new':('n_a',{'l_moved'})}
        self.e={i:dict(id=i,a=a,b=b,seed_line=l) for i,a,b,l in (('e1','n_a','n_b','l_kept'),('e2','n_b','n_a','l_moved'),('e3','n_b','n_c','l_kept'))}
    def ids(self,key):k,v=lib.pair_edges(self.e,key);return k,[e['id'] for e in v]
    def test_plain(self):self.assertEqual(self.ids('n_a|n_b'),('n_a|n_b',['e1','e2']))
    def test_split_id_takes_only_the_moved_line(self):self.assertEqual(self.ids('n_new|n_b'),('n_a|n_b',['e2']))
    def test_unknown(self):self.assertEqual(self.ids('n_a|n_c'),('n_a|n_c',[]))
if __name__=='__main__':unittest.main(verbosity=0)
