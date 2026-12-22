# -*- coding: utf-8 -*-
# tools/emblems.py 단위 시험. 만든이 표기(credit)의 칸을 하나씩 빼면 점검이 그 기호를 걸고, 표기가 NOTICE와 앱 라이선스 글에 같은 말로 들어가는지 본다.
#   python3 -I tools/test_emblems.py      (tools/all.sh가 emblems.py --check 뒤에 부른다)
import copy,os,sys,unittest
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
import emblems as E
class Credit(unittest.TestCase):
    @classmethod
    def setUpClass(c):c.rows,c.pol,c.svgs=E.load(),E.policy(),E.vectors()
    def one(self,licence):return next(r for r in self.rows if (r.get('credit') or {}).get('licence','').startswith(licence))
    def faults(self,row):return [w for i,w in E.problems([row],self.pol,self.svgs) if i==row['id'] and 'credit' in w]
    def test_now(self):self.assertEqual(E.problems(self.rows,self.pol,self.svgs),[])
    def test_missing_field(self):
        for licence in ('CC BY-SA','CC BY 4.0','CC0'):
            row=self.one(licence);self.assertEqual(self.faults(row),[])
            for k in E.CREDIT:
                for v in (None,'',' '):
                    r=copy.deepcopy(row)
                    if v is None:del r['credit'][k]
                    else:r['credit'][k]=v
                    self.assertTrue(self.faults(r),(licence,k,v))
    def test_unknown_licence(self):
        r=copy.deepcopy(self.one('CC BY-SA'));r['credit']['licence']='CC BY-NC 4.0';self.assertTrue(self.faults(r))
    def test_same_text(self):
        """NOTICE와 앱 글에 같은 줄이 있고, CC BY-SA를 본뜬 그림은 모든 꼴이 같은 라이선스로 적힌다"""
        notice=open(E.NOTICE,encoding='utf-8').read();app=open(E.CREDITS,encoding='utf-8').read();lines=E.credit_lines(self.rows)
        self.assertGreater(len(lines),50)
        for l in lines:self.assertIn('- '+l+'\n',notice);self.assertIn(l+'\n',app)
        for r in self.rows:
            c=r.get('credit')
            if not c or not c['licence'].startswith('CC BY-SA'):continue
            names={r.get('vector'),r.get('numbered')}|{v['vector'] for v in r.get('variants') or [] if 'credit' not in v}
            for n in names-{None}:
                own=[l for l in lines if n+'.svg' in l.split(': based on ')[0].split(', ')]
                self.assertEqual(len(own),1,n);self.assertTrue(own[0].endswith(f'This drawing: {c["licence"]}.'),n)
    def test_supplied_files(self):
        """운영사 파일을 실으면 그 문장과 경로 줄이 생기고, 없으면 없다"""
        base=open(E.NOTICE,encoding='utf-8').read();bare=[{k:v for k,v in r.items() if k!='official'} for r in self.rows]
        full=copy.deepcopy(bare);full[0]['official']={'file':'x/y.jpg'}
        self.assertNotIn(E.SUPPLIED,E.credits(bare));self.assertIn(E.SUPPLIED,E.credits(full))
        self.assertNotIn(E.OFFICIAL_ROW,E.notice(base,bare));self.assertEqual(E.notice(base,full).count(E.OFFICIAL_ROW),1)
        self.assertEqual(E.notice(E.notice(base,full),bare),E.notice(base,bare))
if __name__=='__main__':unittest.main()
