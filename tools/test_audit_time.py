# -*- coding: utf-8 -*-
# 표 사이의 기간 감사(audit_time.py)의 변이 시험과, 컴파일러·스키마·감사 코드의 꼴 시험
# (여러 열 키의 NULL, ORDER BY 없는 조회, 아무 오류나 삼키는 except). python3 -I tools/test_audit_time.py
import glob,json,os,re,sqlite3,sys,unittest
ROOT=os.path.dirname(os.path.dirname(os.path.abspath(__file__)));sys.path.insert(0,os.path.join(ROOT,'tools'))
import audit_time as A,schema
def lines(p):
    with open(p,encoding='utf-8') as f:return list(enumerate(f,1))
class Audit(unittest.TestCase):
    @classmethod
    def setUpClass(c):
        c.m0=sqlite3.connect('file:'+os.path.join(ROOT,'build','master.sqlite')+'?mode=ro',uri=True)
        c.moves=[(x['old'],x['new'],x['why']) for x in json.loads(''.join(l for _,l in lines(os.path.join(ROOT,'data','overrides','invariant_exceptions.json'))))['move_group']]
    @classmethod
    def tearDownClass(c):c.m0.close()
    def go(s,*sql,moves=None):
        m=sqlite3.connect(':memory:');s.m0.backup(m)
        for q in sql:s.assertGreater(m.execute(q).rowcount,0,q)
        try:return A.run(m,s.moves if moves is None else moves)
        finally:m.close()
    def hit(s,key,who,*sql,**k):s.assertIn(who,[x for r in s.go(*sql,**k)[key] for x in r],key)
    def test_clean(s):s.assertEqual({k:v for k,v in s.go().items() if v},{})
    # 鹿島サッカースタジアム(1994-03-12 개업)는 그 전에도 두 노선이 이어진 자리다: 지나는 자리 줄이 없으면 연결의 기간이 뜬다
    def test_link_before_station(s):s.hit('K330a','r_kashima_line',"delete from route_stop_select where route_id='r_kashima_line' and node_id='n_kashima_soccer_stadium'")
    def test_link_in_gap(s):s.hit('K330a','r_koizumi_line_ota_higashi_koizumi',"delete from route_stop_select where route_id='r_koizumi_line_ota_higashi_koizumi' and style='signal'")
    def test_other_not_open(s):s.hit('K330b','n_kashima_soccer_stadium_kashima_rinkai',"delete from route_stop_select where node_id='n_kashima_soccer_stadium_kashima_rinkai'")
    def test_end_without_stop(s):s.hit('K330c','n_funatsubashi',"delete from route_stop_select where node_id='n_funatsubashi'")
    def test_hue_after_close(s):s.hit('K331','s_hakodate_tram_1_old',"update service_hue set valid_to='ongoing',valid_to_lo='9999-12-31',valid_to_hi='9999-12-31' where service_id='s_hakodate_tram_1_old'")
    def test_mark_before_open(s):s.hit('K331','s_geibi_miyoshi_hiroshima',"update service_mark set valid_from='2015-03-14',valid_from_lo='2015-03-14',valid_from_hi='2015-03-14' where service_id='s_geibi_miyoshi_hiroshima'")
    def test_one_way_after_close(s):s.hit('K331','e_011348',"update edge_one_way set valid_to='ongoing',valid_to_lo='9999-12-31',valid_to_hi='9999-12-31' where edge_id='e_011348'")
    def test_hue_over_before_open(s):
        # 시작을 모르는 줄도 부모가 시작하기 전(또는 바로 그날)에 끝났으면 틀린 줄이다
        i,a=s.m0.execute("select h.service_id,min(e.valid_from_lo) from service_hue h join service_edition e on e.service_id=h.service_id group by 1 having min(e.valid_from_lo)>'1950-01-01' order by 1 limit 1").fetchone()
        for d in ('1949-12-31',a):s.hit('K331',i,f"update service_hue set valid_from=null,valid_from_lo='0000-01-01',valid_from_hi='0000-01-01',valid_to='{d}',valid_to_lo='{d}',valid_to_hi='{d}' where service_id='{i}'")
    def test_zero_unit(s):s.hit('K332','e_000001',"update denominator_unit set m=0 where edge_id='e_000001'")
    def test_operator(s):s.hit('K333','l_ryugasaki_line',"delete from edge_attr where line_id='l_ryugasaki_line' and operator_id='o_ryugasaki_railway'")
    def test_move_group(s):
        s.hit('K334a','n_hatagaoka',"update node_move set moved_on='1951-05-01' where old_node='n_hatagaoka'",moves=[x for x in s.moves if x[0]!='n_hatagaoka'])
        s.hit('K334a','n_gone',"update node_move set moved_on='1951-05-01' where old_node='n_hatagaoka'",moves=s.moves+[('n_gone','n_new','까닭')])
    def test_move_without_group(s):
        # 묶음이 빈 노드는 제 자신이 묶음이다. NULL끼리의 비교로 빠지면 안 된다
        m=sqlite3.connect(':memory:');s.m0.backup(m);m.execute('drop view if exists node_public');m.execute('create table bare as select * from node');m.execute('drop table node');m.execute('alter table bare rename to node')
        old,new=m.execute("select old_node,new_node from node_move v join node x on x.id=v.old_node join node y on y.id=v.new_node where x.group_id=y.group_id order by 1 limit 1").fetchone()
        s.assertEqual(m.execute('update node set group_id=null where id=?',(old,)).rowcount,1)
        s.assertIn((old,new),[r[:2] for r in A.run(m,s.moves)['K334a']]);m.close()
    def test_archive_overlap(s):
        i,r,n=s.m0.execute("select a.id,a.route_id,s.node_id from archive_stop a join route_stop s on s.route_id=a.route_id and s.is_stop=1 and s.valid_from_hi<a.valid_to_lo and s.valid_to_hi>a.valid_from_hi where a.valid_from_hi<a.valid_to_lo order by 1 limit 1").fetchone()
        s.hit('K334b',i,f"update archive_stop set node_id='{n}' where id='{i}'")
    def test_alias(s):
        s.hit('K335','r_sanadasoehi_line',"update route_node_alias set valid_from='1950-01-01',valid_from_lo='1950-01-01',valid_from_hi='1950-01-01' where route_id='r_sanadasoehi_line' and old_node='n_ueda_ueda'")
        s.assertEqual(s.m0.execute("select new_node,valid_from from route_node_alias where (route_id,old_node) in (values('r_odawarashinai_line','n_odawara_odakyu_hakone'),('r_sanadasoehi_line','n_ueda_ueda'),('r_kaizuka_line','n_nishitetsu_hakata')) order by 1").fetchall(),
            [('n_chidoribashi_kaizuka','1954-03-05'),('n_dentetsu_ueda','1955-08-08'),('n_odawara_shinai','1920-12-06')])
class Shape(unittest.TestCase):
    def test_null_key(s):
        # 비울 수 있는 열이 든 키는 NULL끼리도 같은 값으로 막는다
        for t in schema.TABLES.values():
            null={c.name for c in t.cols if not c.notnull}&set(t.pk)
            if len(t.pk)>1 and null:s.assertTrue(any(d.startswith('CREATE UNIQUE INDEX') for d in t.index_ddl()),t.name)
        for n in('line_mark','service_mark','station_number'):
            t=schema.table('master',n);m=sqlite3.connect(':memory:');m.execute(t.ddl());[m.execute(d) for d in t.index_ddl()]
            row={c.name:None if not c.notnull else 0 if c.type=='INTEGER' else 'x' for c in t.cols};q=f"insert into {n}({','.join(row)}) values({','.join('?'*len(row))})"
            m.execute(q,list(row.values()))
            with s.assertRaises(sqlite3.IntegrityError):m.execute(q,list(row.values()))
    def test_ordered_reads(s):
        # 컴파일의 조회는 차례를 적는다. 적지 않으면 표를 넣은 차례에 기대고, 색인이 바뀌면 결과가 달라진다. 한 줄만 나오는 셈(max·count)은 뺀다
        bad=[]
        for p in sorted(glob.glob(os.path.join(ROOT,'tools','compile','*.py'))):
            for i,l in lines(p):
                for q in re.findall(r"execute\(f?(\"[^\"]*\"|'[^']*')",l):
                    if re.match(r'.select ',q,re.I) and not re.search(r'order by|group by|select (max|min|count)\(',q,re.I):bad.append((os.path.basename(p),i,q[:80]))
        s.assertEqual(bad,[])
    def test_no_blanket_except(s):
        bad=[(os.path.basename(p),i) for p in sorted(glob.glob(os.path.join(ROOT,'tools','audit*.py'))) for i,l in lines(p) if re.search(r'^\s*except( Exception| BaseException)?\s*:',l)]
        s.assertEqual(bad,[])
if __name__=='__main__':unittest.main(verbosity=0)
