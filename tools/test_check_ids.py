# -*- coding: utf-8 -*-
# tools/check_ids.py·tools/redirects.py 단위 시험 (ARCHITECTURE §7.3 #1). 작은 가짜 잠금·빌드로 실패 조건마다 걸리는지 본다.
#   python3 -I tools/test_check_ids.py      (tools/all.sh가 check_ids 뒤에 부른다)
import os,sys,unittest
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
import check_ids as C
import redirects as R
def build():
    """작은 빌드 하나: 노드 셋, 노선 둘, 계통 둘, 운행 계통·사업자·열람 전용 하나씩, edge 셋"""
    fp={'node':{'n_alpha':{'lat':35.0,'lon':139.0,'name_ja':'甲駅'},'n_beta':{'lat':35.01,'lon':139.01,'name_ja':'乙'},'n_gamma':{'lat':35.02,'lon':139.02,'name_ja':'丙町'}},
        'line':{'l_one_line':{'name_ja':'一線'},'l_two_line':{'name_ja':'二線'}},
        'route':{'r_one_line':{'line_id':'l_one_line','name_ja':'甲～乙'},'r_two_line':{'line_id':'l_two_line','name_ja':'乙～丙町'}},
        'service':{'s_rapid':{'name_ja':'快速'}},'operator':{'o_test_railway':{'name_ja':'試験鉄道'}},'archive':{'a_old_stop':{'name_ja':'旧停留場'}}}
    return dict(ids={k:set(v) for k,v in fp.items()},fp=fp,edges={'e_000001','e_000002','e_096601'},
                other={'hub':{'hub_alpha'},'station_group':{'g_alpha'},'edge':{'e_000001','e_000002','e_096601'}},texts={})
INS=[{'node':'n_beta','edge':'e_000001','new_edge':'e_096601'}]
def first():
    return C.make_lock(None,build(),[],'test',INS,seed_retired=[('n_old_name','id_rename:rename',['n_alpha']),('n_beta','id_map',[])],seed_edges={'e_000099','e_000001'})
def has(bad,word):return any(word in k for k in bad)
class Lock(unittest.TestCase):
    def test_clean(self):
        lock=first()
        self.assertEqual(C.check(lock,build(),[],INS),{})
        # 첫 잠금: 살아 있는 ID는 은퇴 목록에 들지 않는다(동결 전 id_map 은퇴 ID가 다시 쓰인 경우), 이미 없는 edge만 은퇴
        self.assertIn('n_old_name',lock['retired']);self.assertNotIn('n_beta',lock['retired'])
        self.assertEqual(lock['edge_retired'],['e_000099'])
        self.assertEqual(C.unranges(lock['edges']),build()['edges'])
    def test_deterministic(self):
        self.assertEqual(C.dumps(first()),C.dumps(first()))
        import json
        self.assertEqual(json.loads(C.dumps(first())),json.loads(json.dumps(first())))
    def test_delete(self):
        cur=build();cur['ids']['node'].discard('n_gamma');del cur['fp']['node']['n_gamma']
        bad=C.check(first(),cur,[],INS)
        self.assertTrue(has(bad,'사라짐'),bad)
        # redirect 행만 적고 --lock을 안 돌리면 아직 실패
        rows=[dict(old='n_gamma',kind='node',mode='redirect',new=['n_beta'],why='시험: 丙町을 乙로 합침')]
        self.assertTrue(has(C.check(first(),cur,rows,INS),'사라짐'))
        # --lock이 은퇴로 옮기면 통과
        lock=C.make_lock(first(),cur,rows,'test2',INS)
        self.assertEqual(C.check(lock,cur,rows,INS),{})
        self.assertEqual(lock['retired']['n_gamma'],{'by':'redirect:redirect','to':['n_beta']})
        self.assertNotIn('n_gamma',lock['ids']['node']);self.assertNotIn('n_gamma',lock['fingerprints']['node'])
    def test_delete_without_redirect_refuses_lock(self):
        cur=build();cur['ids']['line'].discard('l_two_line')
        with self.assertRaises(SystemExit):C.make_lock(first(),cur,[],'x',INS)
    def test_tombstone_and_split_retire(self):
        cur=build();cur['ids']['node']-={'n_gamma','n_beta'}
        for i in ('n_gamma','n_beta'):del cur['fp']['node'][i]
        cur['ids']['node']|={'n_delta','n_epsilon'};cur['fp']['node'].update({'n_delta':{'lat':35.0,'lon':139.0,'name_ja':'丁'},'n_epsilon':{'lat':35.0,'lon':139.0,'name_ja':'戊'}})
        rows=[dict(old='n_gamma',kind='node',mode='tombstone',new=[],why='시험: 잘못 만든 역'),dict(old='n_beta',kind='node',mode='split',new=['n_delta','n_epsilon'],why='시험: 노선별로 나눔')]
        lock=C.make_lock(first(),cur,rows,'t',INS)
        self.assertEqual(C.check(lock,cur,rows,INS),{})
        self.assertEqual(lock['retired']['n_beta']['to'],['n_delta','n_epsilon'])
    def test_reuse(self):
        cur=build();cur['ids']['node'].add('n_old_name');cur['fp']['node']['n_old_name']={'lat':1.0,'lon':1.0,'name_ja':'旧'}
        self.assertTrue(has(C.check(first(),cur,[],INS),'재사용'))
        cur=build();cur['edges'].add('e_000099')
        self.assertTrue(has(C.check(first(),cur,[],INS),'은퇴한 edge'))
    def test_new_id_needs_lock(self):
        cur=build();cur['ids']['node'].add('n_new');cur['fp']['node']['n_new']={'lat':35.0,'lon':139.0,'name_ja':'新'}
        self.assertTrue(has(C.check(first(),cur,[],INS),'잠금에 없는 새 ID'))
        self.assertEqual(C.check(C.make_lock(first(),cur,[],'t',INS),cur,[],INS),{})
    def test_move_1km(self):
        cur=build();cur['fp']['node']['n_alpha']=dict(cur['fp']['node']['n_alpha'],lat=35.0095)   # 약 1.06 km 북쪽
        bad=C.check(first(),cur,[],INS);self.assertTrue(has(bad,'1 km'),bad)
        cur['fp']['node']['n_alpha']['lat']=35.008   # 약 0.89 km: 통과
        self.assertEqual(C.check(first(),cur,[],INS),{})
    def test_rename(self):
        cur=build();cur['fp']['node']['n_gamma']=dict(cur['fp']['node']['n_gamma'],name_ja='戊辰')
        self.assertTrue(has(C.check(first(),cur,[],INS),'이름이 완전히'))
        # 한 글자라도 겹치면(꼬리 駅·線 제외) 개칭으로 보지 않는다: 丙町 → 新丙町
        cur['fp']['node']['n_gamma']['name_ja']='新丙町'
        self.assertEqual(C.check(first(),cur,[],INS),{})
        self.assertTrue(C.renamed('浜大津駅','膳所'));self.assertFalse(C.renamed('浜大津','びわ湖浜大津'));self.assertFalse(C.renamed('一線','一本線'))
    def test_route_line_change(self):
        cur=build();cur['fp']['route']['r_two_line']=dict(cur['fp']['route']['r_two_line'],line_id='l_one_line')
        self.assertTrue(has(C.check(first(),cur,[],INS),'다른 노선'))
    def test_accept(self):
        cur=build();cur['fp']['node']['n_alpha']=dict(cur['fp']['node']['n_alpha'],lat=36.0)
        lock=first();self.assertTrue(C.check(lock,cur,[],INS))
        lock=C.accept(lock,cur,['n_alpha']);self.assertEqual(C.check(lock,cur,[],INS),{})
        with self.assertRaises(SystemExit):C.accept(lock,cur,['n_nowhere'])
    def test_lock_keeps_fingerprint(self):
        # --lock은 바뀐 지문을 덮지 않는다(받아들이는 길은 --accept 하나)
        cur=build();cur['fp']['node']['n_alpha']=dict(cur['fp']['node']['n_alpha'],lat=36.0)
        lock=C.make_lock(first(),cur,[],'t',INS)
        self.assertEqual(lock['fingerprints']['node']['n_alpha']['lat'],35.0)
        self.assertTrue(has(C.check(lock,cur,[],INS),'1 km'))
    def test_redirect_cycle(self):
        cur=build()
        rows=[dict(old='n_x',kind='node',mode='redirect',new=['n_y'],why='시험: 순환 앞'),dict(old='n_y',kind='node',mode='redirect',new=['n_x'],why='시험: 순환 뒤')]
        self.assertTrue(has(C.check(first(),cur,rows,INS),'순환'))
        self.assertTrue(any('순환' in c for c,_ in R.problems([dict(old='n_x',kind='node',mode='redirect',new=['n_x'],why='시험: 제자리 순환')],cur['ids'])))
    def test_redirect_target_missing(self):
        rows=[dict(old='n_x',kind='node',mode='redirect',new=['n_nowhere'],why='시험: 대상 없음')]
        self.assertTrue(has(C.check(first(),build(),rows,INS),'대상이 지금 판에 없음'))
        # 사슬은 끝이 살아 있으면 통과: n_x → n_y → n_alpha
        rows=[dict(old='n_x',kind='node',mode='redirect',new=['n_y'],why='시험: 사슬 앞'),dict(old='n_y',kind='node',mode='redirect',new=['n_alpha'],why='시험: 사슬 뒤')]
        self.assertEqual(R.problems(rows,build()['ids']),[])
        self.assertEqual(R.resolve({x['old']:x for x in rows},'n_x'),('ok','n_alpha'))
    def test_redirect_shape(self):
        ids=build()['ids']
        bad=R.problems([dict(old='n_x',kind='node',mode='redirect',new=['n_alpha','n_beta'],why='시험: 대상 둘'),
                        dict(old='n_z',kind='node',mode='split',new=['n_alpha'],why='시험: 대상 하나'),
                        dict(old='n_w',kind='node',mode='tombstone',new=['n_alpha'],why='시험: 묘비에 대상'),
                        dict(old='n_alpha',kind='node',mode='tombstone',new=[],why='시험: 살아 있는 ID'),
                        dict(old='l_q',kind='node',mode='tombstone',new=[],why='시험: 접두사')],ids)
        got={c for c,_ in bad}
        for w in ('대상이 하나가 아님','둘 미만','묘비','살아 있음','접두사'):self.assertTrue(any(w in c for c in got),(w,got))
        self.assertEqual(R.table_rows([dict(old='n_b',kind='node',mode='split',new=['n_c','n_d']),dict(old='n_e',kind='node',mode='tombstone',new=[])]),
                         [('n_b','node','split','n_c'),('n_b','node','split','n_d'),('n_e','node','tombstone',None)])
    def test_name_rule(self):
        self.assertIsNone(C.name_rule('node','n_haneda_airport_terminal_1','羽田空港第1ターミナル'))
        self.assertIsNone(C.name_rule('service','s_kumamoto_b','B系統'))
        self.assertIsNone(C.name_rule('node','n_nishi_11_chome','西11丁目'))
        self.assertIsNone(C.name_rule('line','l_x_line_2','二号線'))
        self.assertEqual(C.name_rule('node','n_shibuya_2','渋谷'),'이름에 없는 숫자·글자 꼬리')
        self.assertEqual(C.name_rule('node','n_shibuya_b','渋谷'),'이름에 없는 숫자·글자 꼬리')
        self.assertEqual(C.name_rule('archive','a_0033a745','入志別'),'번호나 해시가 든 ID')
        self.assertEqual(C.name_rule('node','n_k1a2b3c4d','x'),'번호나 해시가 든 ID')
        self.assertEqual(C.name_rule('node','N_Bad','x'),'꼴이 맞지 않는 ID')
        cur=build();cur['ids']['node'].add('n_shibuya_2');cur['fp']['node']['n_shibuya_2']={'lat':35.0,'lon':139.0,'name_ja':'渋谷'}
        lock=C.make_lock(first(),cur,[],'t',INS)
        self.assertTrue(has(C.check(lock,cur,[],INS),'꼬리'))
    def test_edge_insert_number(self):
        lock=first()
        moved=[{'node':'n_gamma','edge':'e_000002','new_edge':'e_096601'}]
        self.assertTrue(has(C.check(lock,build(),[],moved),'다른 행으로'))
        renum=[{'node':'n_beta','edge':'e_000001','new_edge':'e_096602'}]
        self.assertTrue(has(C.check(lock,build(),[],renum),'칸 번호가 바뀜'))
    def test_edge_retire_on_lock(self):
        cur=build();cur['edges'].discard('e_000002');cur['other']['edge'].discard('e_000002')
        self.assertTrue(has(C.check(first(),cur,[],INS),'edge가 사라짐'))   # 잠그기 전에는 조용히 지나가지 않는다
        lock=C.make_lock(first(),cur,[],'t',INS)
        self.assertIn('e_000002',lock['edge_retired']);self.assertFalse(has(C.check(lock,cur,[],INS),'edge가 사라짐'))
        cur['edges'].add('e_000002');cur['other']['edge'].add('e_000002')
        self.assertTrue(has(C.check(lock,cur,[],INS),'은퇴한 edge'))
    def test_real_lock(self):
        # 저장소의 잠금이 있으면 은퇴 목록이 동결 전 은퇴(id_map retired·id_rename old)를 빠짐없이 담는지(살아 있는 ID 제외) 본다
        if not os.path.exists(C.LOCK):self.skipTest('data/ids.lock 없음')
        import json
        L=C._json(C.LOCK);alive={i for v in L['ids'].values() for i in v}
        seed={i for i,_,_ in C.seed_retired()}
        self.assertEqual(sorted(seed-set(L['retired'])-alive),[])
        self.assertEqual(sorted(set(L['retired'])&alive),[])
        with open(C.LOCK,encoding='utf-8') as f:self.assertEqual(C.dumps(L),f.read())
if __name__=='__main__':
    r=unittest.main(exit=False,verbosity=1).result
    print('ID 잠금 단위 시험',r.testsRun,'건, 실패',len(r.failures)+len(r.errors))
    sys.exit(0 if r.wasSuccessful() else 1)
