# -*- coding: utf-8 -*-
# 저장소·팩 관문의 시험: 커밋 신원(check_identity), 개인 정보(check_pii), 판 번호와 팩 파일(check_edition), 코드에 적힌 공개 ID(check_no_hardcoded_ids), 문서(check_docs).
# 임시 저장소를 만들어 관문이 정말 걸리는지 본다. 걸려야 하는 글은 이 파일이 check_pii에 걸리지 않게 이어 붙여 만든다
#   python3 -I tools/test_checks.py
import hashlib,json,os,subprocess,sys,tempfile,unittest
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
import check_docs,check_edition,check_identity,check_no_hardcoded_ids as hard,check_pii
GOOD=(check_identity.NAME,check_identity.MAIL)
class Repo(unittest.TestCase):
    def setUp(self):
        t=tempfile.TemporaryDirectory();self.addCleanup(t.cleanup);self.d=t.name
        self.git('init','-q');self.write('a.txt','a');self.commit()
    def git(self,*a,env=None):
        return subprocess.run(('git','-C',self.d,'-c','commit.gpgsign=false','-c','tag.gpgsign=false')+a,check=True,stdout=subprocess.PIPE,stderr=subprocess.PIPE,env=dict(os.environ,GIT_CONFIG_GLOBAL=os.devnull,**(env or {})))
    def write(self,f,text):
        p=os.path.join(self.d,f);os.makedirs(os.path.dirname(p),exist_ok=True)
        with open(p,'w',encoding='utf-8') as o:o.write(text)
    def who(self,author,committer):
        return dict(GIT_AUTHOR_NAME=author[0],GIT_AUTHOR_EMAIL=author[1],GIT_COMMITTER_NAME=committer[0],GIT_COMMITTER_EMAIL=committer[1])
    def commit(self,msg='x',author=GOOD,committer=GOOD):
        self.git('add','-A');self.git('commit','-q','--allow-empty','-m',msg,env=self.who(author,committer))
class Identity(Repo):
    def bad(self):return [x[2] for x in check_identity.problems(self.d)]
    def test_good(self):self.assertEqual(self.bad(),[])
    def test_mail(self):self.commit(author=(GOOD[0],'a@corp.example'));self.assertEqual(self.bad(),[['작성자 주소']])
    def test_real_name_with_good_mail(self):self.commit(committer=('Real Person',GOOD[1]));self.assertEqual(self.bad(),[['커미터 이름']])
    def test_web_merge_is_left_out(self):self.commit(author=('Real Person','a@corp.example'),committer=('GitHub',check_identity.WEB));self.assertEqual(self.bad(),[])
    def test_local_merge_commit(self):
        self.git('checkout','-q','-b','b');self.commit('b');self.git('checkout','-q','-')
        self.git('merge','-q','--no-ff','-m','m','b',env=self.who(('Real Person','a@corp.example'),GOOD))
        self.assertEqual(self.bad(),[['작성자 이름','작성자 주소']])
    def test_tagger(self):self.git('tag','-a','v1','-m','t',env=self.who(GOOD,('Real Person',GOOD[1])));self.assertEqual(len(self.bad()),1)
class Pii(Repo):
    def test_patterns(self):
        at='@'
        for t in ('/Use'+'rs/kim/x','근거:/Use'+'rs/kim','디스크/Volu'+'mes/disk/x','(/ho'+'me/kim/a','file:'+'///home/kim/a','/private'+'/tmp/a','a'+at+'Gmail.com','a'+at+'hanmail.net','a'+at+'yahoo.co.jp','a'+at+'privaterelay.appleid.com','BEGIN RSA '+'PRIVATE KEY'):
            self.assertTrue(check_pii.hits('앞 글 '+t),t)
        for t in ('https://example.jp/home/index.html','a/Volumes/x','a'+at+'users.noreply.github.com','https://example.com/@me','data/private/x','BEGIN PUBLIC KEY','a'+at+'mac.community.example'):
            self.assertFalse(check_pii.hits(t),t)
    def test_file_line_and_merge_message(self):
        p='/Use'+'rs/kim/x';self.write('b.md','하나\n둘 '+p+'\n');self.git('checkout','-q','-b','b');self.commit('b');self.git('checkout','-q','-')
        self.git('merge','-q','--no-ff','-m','see '+p,'b',env=self.who(GOOD,GOOD))
        got=check_pii.problems(self.d);self.assertEqual(got[0],('b.md',2,'개인 경로'));self.assertEqual(len(got),2);self.assertTrue(got[1][0].startswith('커밋 글 '))
class Edition(Repo):
    def test_since(self):
        as_of='data/overrides/as_of.json';self.write(as_of,json.dumps({'edition':'2026-01-01'}));self.commit();self.git('tag','v1')
        self.write('docs/a.md','x');self.write('data/overrides/provenance/a.json','{}');self.commit();self.assertIsNone(check_edition.since(self.d,'v1'))
        # 손으로 적은 목록에 없던 모듈: 팩의 표·열을 정하는 선언
        self.write('tools/schema.py','#');self.commit();self.assertIn('그대로입니다',check_edition.since(self.d,'v1'))
        self.write(as_of,json.dumps({'edition':'2026-01-02'}));self.commit();self.assertIsNone(check_edition.since(self.d,'v1'))
    def test_since_sees_the_tiler(self):
        # 잠금의 원자료 해시는 팩에 닿지 않고, tippecanoe의 판은 타일의 바이트를 바꾼다
        as_of='data/overrides/as_of.json';lock=lambda v,f=():self.write('data/sources.lock',json.dumps(dict(tools=dict(python='3',tippecanoe=v),files=list(f))))
        self.write(as_of,json.dumps({'edition':'2026-01-01'}));lock('v1');self.commit();self.git('tag','v1')
        lock('v1',['x']);self.commit();self.assertIsNone(check_edition.since(self.d,'v1'))
        lock('v2');self.commit();self.assertIn('tippecanoe v1 → v2',check_edition.since(self.d,'v1'))
        self.write(as_of,json.dumps({'edition':'2026-01-02'}));self.commit();self.assertIsNone(check_edition.since(self.d,'v1'))
    def test_pack_tools(self):
        t=check_edition.pack_tools()
        for f in ('compile/c4_write.py','schema.py','color_rule.py','emblems.py','common.py','gen_glyphs.py'):self.assertIn('tools/'+f,t)
        self.assertNotIn('tools/audit_db.py',t)
    def test_files_against_manifest(self):
        def man(**k):return dict(edition='2026-01-01',files={f:dict(size=len(b),sha256=hashlib.sha256(b.encode()).hexdigest()) for f,b in k.items()})
        files={'master.sqlite':'m','names.sqlite':'n'}
        self.write('build/pack-master.sqlite','m');self.write('build/names.sqlite','n');self.write('build/manifest.json',json.dumps(man(**files)))
        self.assertIsNone(check_edition.before_sync(self.d))
        self.write('build/names.sqlite','N');self.assertIn('names.sqlite',check_edition.before_sync(self.d))
        self.write('build/names.sqlite','n');self.write('apps/noriori/assets/pack/manifest.json',json.dumps(man(**dict(files,**{'names.sqlite':'old'}))))
        self.assertIn('edition을 올리세요',check_edition.before_sync(self.d))
class HardcodedIds(unittest.TestCase):
    KNOWN={'n_tokyo','l_old_line','o_jr_east'}
    def py(self,text):return [x for _,x in hard.in_python(text,self.KNOWN)]
    def test_python(self):
        self.assertEqual(self.py("a='n_tokyo';b=f'{x}|l_old_line';c={'o_jr_east':1}"),['l_old_line','n_tokyo','o_jr_east'])
        self.assertEqual(self.py("q='e_000123';t=('nt_new','tc_new')"),['e_000123','nt_new','tc_new'])
    def test_python_leaves_out(self):
        # 주석, 설명 글, 변수 이름, ID가 아닌 글자
        self.assertEqual(self.py("# n_tokyo\n'n_tokyo'\ndef f(n_tokyo):\n    'l_old_line'\n    return n_tokyo\nx='n_totals.json';y='e_096'"),[])
    def test_dart(self):
        self.assertEqual(hard.in_dart("const a = 'real/o_x/NH'; // 'n_tokyo'\n/// 'n_tokyo'\nfinal b = \"n_any\";\nfinal on_time = x;"),[(1,'o_x'),(3,'n_any')])
    def test_allow_must_match(self):
        allow={'a.py':({'n_a'},'까닭')}
        self.assertEqual(hard.judge({'a.py':[(1,'n_a'),(9,'n_a')]},allow),[])
        self.assertEqual(len(hard.judge({'a.py':[(1,'n_a'),(2,'n_b')],'b.dart':[(3,'n_a')]},allow)),2)
        self.assertIn('허용 목록에만',hard.judge({},allow)[0])
class Docs(Repo):
    def bad(self):return check_docs.problems(self.d)
    def test_links(self):
        self.write('docs/A.md','# 머리\n\n## 2. 이름 (읽기)\n\n[위](#2-이름-읽기) [밖](https://example.com/x) [도구](../tools/t.py) [글](b/c.md#가-나) [표](b/)\n\n`[코드](none.md)`\n\n```\n[코드](none.md)\n```\n')
        self.write('docs/b/c.md','### 가 나\n');self.write('tools/t.py','');self.commit()
        self.assertEqual(self.bad(),[])
        self.write('docs/A.md','[없음](none.md)\n\n[닻](b/c.md#none)\n<img src="none.png">\n[r]: gone.md\n');self.commit()
        self.assertEqual([(f,n) for f,n,_ in self.bad()],[('docs/A.md',1),('docs/A.md',3),('docs/A.md',4),('docs/A.md',5)])
    def test_untracked_target_is_broken(self):
        self.write('README.md','[그림](docs/x.png)\n');self.commit();self.write('docs/x.png','')
        self.assertEqual(len(self.bad()),1)
    def test_open_count(self):
        def todo(t):self.write('docs/TODO.md',t);self.commit();return len(self.bad())
        self.write('docs/research/audit9-open.csv','scope,id\n현행,a\n옛,b\n옛,c\n')
        self.assertEqual(todo('[audit9-open.csv](research/audit9-open.csv) 3행(현행 1·옛 2, 그 밖)\n'),0)
        self.assertEqual(todo('[audit9-open.csv](research/audit9-open.csv) 1,003행(현행 1·옛 2)\n'),1)
        self.assertEqual(todo('[audit9-open.csv](research/audit9-open.csv) 3행(현행 2·옛 1)\n'),1)
        self.assertEqual(todo('없음\n'),1)
    def test_readme_follows_the_edition_and_totals(self):
        good={'data/overrides/as_of.json':'{"edition":"2026-01-02.1"}',
            'docs/db-status.md':'| 앱에 실은 노선(README의 노선 수) / 운행 계통 | 1211 / 417 |\n| 노드 | 15406 (공개 15304) |\n| 이름 있는 열차: 열차 / 판 | 274 / 1645 |\n',
            'README.md':'417 past and present rail services\n274 named trains\nData edition 2026-01-02.1 holds 1,211 lines and 15,304 stations.\n',
            'docs/README.ko.md':'운행 계통 417개 애칭 열차 274개\n데이터 판 2026-01-02.1 기준 노선 1,211개, 역 15,304곳\n',
            'docs/README.ja.md':'運行系統417件 列車愛称274件\nデータ版2026-01-02.1で1,211路線・15,304駅\n',
            'distribution/altstore/description.txt':'417 past and present rail services\n274 named trains\n'}
        def bad(f=None,a='',b=''):
            for k,v in good.items():self.write(k,v.replace(a,b) if k==f else v)
            self.commit();return [(x,i) for x,i,_ in self.bad()]
        self.assertEqual(bad(),[])
        self.assertEqual(bad('README.md','2026-01-02.1','2026-01-01.9'),[('README.md',3)])
        self.assertEqual(bad('README.md','1,211','1,210'),[('README.md',3)]);self.assertEqual(bad('docs/README.ko.md','15,304','15,300'),[('docs/README.ko.md',2)])
        self.assertEqual(bad('docs/README.ja.md','417','416'),[('docs/README.ja.md',1)]);self.assertEqual(bad('distribution/altstore/description.txt','274','270'),[('distribution/altstore/description.txt',2)])
        # 문장이 바뀌어 수를 못 찾아도, 현황 문서의 줄이 사라져도 조용히 지나가지 않는다
        self.assertEqual(bad('docs/README.ja.md','列車愛称','列車'),[('docs/README.ja.md',0)]);self.assertEqual(bad('docs/db-status.md','| 노드','| 역'),[('docs/db-status.md',0)])
        self.assertEqual({f for f,_ in bad('docs/db-status.md','417','418')},{'README.md','docs/README.ko.md','docs/README.ja.md','distribution/altstore/description.txt'})
if __name__=='__main__':
    r=unittest.TextTestRunner(verbosity=0,stream=sys.stderr).run(unittest.defaultTestLoader.loadTestsFromModule(sys.modules['__main__']))
    print('저장소·팩 관문 시험',r.testsRun,'건, 실패',len(r.failures)+len(r.errors));sys.exit(0 if r.wasSuccessful() else 1)
