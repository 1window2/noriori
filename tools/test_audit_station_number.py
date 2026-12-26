# -*- coding: utf-8 -*-
# tools/audit_station_number.py 단위 시험. 완성된 DB의 번호 줄과 정의의 사본을 규칙마다 하나씩 망가뜨려 그 감사가 거는지 본다.
#   python3 -I tools/test_audit_station_number.py      (tools/all.sh가 test_audit_services 뒤에 부른다)
import copy,os,sys,unittest
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
import audit_station_number as A
from common import open_ro
M=open_ro(os.path.join(A.ROOT,'build','master.sqlite'))
BASE=[tuple(r) for r in M.execute(f'select {",".join(A.Numbers.COLS)} from station_number')];D=A.definition()
class Audit(unittest.TestCase):
    def go(s,edit=None,defn=None,cands=None):
        """망가뜨린 사본에서 걸린 항목의 열쇠"""
        rows=[dict(zip(A.Numbers.COLS,r)) for r in BASE];d=copy.deepcopy(D)
        if edit:rows=edit(rows) or rows
        if defn:defn(d)
        got=A.run(M,d,cands,[tuple(r[k] for k in A.Numbers.COLS) for r in rows])
        return {k for (k,_),v in got if v}
    def one(s,rows,node,text):return next(r for r in rows if r['node_id']==node and r['text']==text and r['valid_to']=='ongoing')
    def test_now(s):s.assertEqual(s.go(),set())
    def test_missing(s):s.assertIn('K281',s.go(lambda v:[r for r in v if r['node_id']!='n_kizu']))
    def test_unnumbered_twice(s):s.assertIn('K281',s.go(defn=lambda d:d['unnumbered'].append({'line':'l_ginza_line','why':'x','src':'x'})))
    def test_held(s):s.assertIn('K281',s.go(defn=lambda d:d['unnumbered'].append({'line':'l_ginza_line','held':True,'why':'x','src':'x'})))
    def test_rejected(s):
        def f(v):r=s.one(v,'n_hatsudai','KO02');r.update(text='KO03',body='03',ord=3)
        s.assertIn('K282',s.go(f))
    def test_other_source(s):
        c={'node_id':'n_hatsudai','line_id':'l_keio_line','candidates':[{'code':'KO09','prefix':'KO','num':'09','suffix':None}]}
        s.assertIn('K282',s.go(cands=[c]));c['candidates'][0].update(code='KO02',num='02');s.assertNotIn('K282',s.go(cands=[c]))
    def test_order(s):
        def f(v):a,b=s.one(v,'n_hatsudai','KO02'),s.one(v,'n_hatagaya','KO03');a['ord'],b['ord']=b['ord'],a['ord']
        s.assertIn('K283',s.go(f))
    def test_gap(s):s.assertIn('K283',s.go(lambda v:[r for r in v if not (r['node_id']=='n_hatsudai' and r['text']=='KO02')]))
    def test_stale_gap(s):s.assertIn('K283',s.go(defn=lambda d:d['gaps'].append({'operator':'o_keio','symbol':'KO','ords':'2','why':'x'})))
    def test_end(s):
        def f(v):s.one(v,'n_hatsudai','KO02')['ord']=99
        s.assertIn('K284',s.go(f))
    def test_symbol(s):
        def f(v):s.one(v,'n_hatsudai','KO02')['symbol']='KX'
        s.assertIn('K285',s.go(f))
    def test_symbol_section(s):
        def f(v):v.append({**s.one(v,'n_mihara','JR-X20'),'node_id':'n_himeji','text':'JR-X21','ord':21})
        s.assertIn('K285',s.go(f))
    def test_symbol_period(s):
        def f(v):s.one(v,'n_hatsudai','KO02').update(valid_from_lo='1990-01-01',valid_from_hi='1990-01-01')
        s.assertIn('K285',s.go(f))
    def test_overlap(s):s.assertIn('K286',s.go(lambda v:v+[dict(s.one(v,'n_hatsudai','KO02'))]))
    def test_two_at_once(s):s.assertIn('K286',s.go(lambda v:v+[{**s.one(v,'n_hatsudai','KO02'),'text':'KO77','body':'77','ord':77}]))
    def test_before_station(s):
        def f(v):s.one(v,'n_takanawa_gateway','JY26').update(valid_from_lo='2016-10-01',valid_from_hi='2016-10-01')
        s.assertIn('K286',s.go(f))
    def test_same_code(s):
        def f(v):s.one(v,'n_hatsudai','KO02').update(text='KO04',body='04',ord=4)
        s.assertIn('K287',s.go(f))
    def test_empty_pref(s):
        n=next(r[0] for r in M.execute('select id from node_public where pref=\'3\''))
        s.assertIn('K288',s.go(lambda v:v+[{**s.one(v,'n_hatsudai','KO02'),'node_id':n}]))
    def test_no_reason(s):
        for k in ('unnumbered','rejected','turns','gaps','boundary','same_code'):
            def f(d):d[k][0]['why']=' '
            s.assertTrue(s.go(defn=f),k)
if __name__=='__main__':unittest.main()
