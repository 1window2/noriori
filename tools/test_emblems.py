# -*- coding: utf-8 -*-
# tools/emblems.py 단위 시험. 만든이 표기(credit)의 칸을 하나씩 빼면 점검이 그 기호를 걸고, 표기가 NOTICE와 앱 라이선스 글에 같은 말로 들어가는지 본다.
#   python3 -I tools/test_emblems.py      (tools/all.sh가 emblems.py --check 뒤에 부른다)
import copy,os,re,sys,unittest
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
    def ids(self,rows):
        of=lambda r:[r.get('vector'),r.get('numbered')]+[x['vector'] for x in r.get('variants') or []]
        return {i for i,w in E.problems(rows,self.pol,{n:self.svgs[n] for r in rows for n in of(r) if n}) if 'credit' in w}
    def test_removed_credit(self):
        """만든이 표기를 하나라도 지우면 그 기호가 걸리고, 모두 지우면 모두 걸린다"""
        have=[r['id'] for r in self.rows if r.get('credit')];self.assertGreater(len(have),50)
        for i in have:
            for gone in (True,False):
                r=copy.deepcopy(next(r for r in self.rows if r['id']==i))
                if gone:del r['credit']
                else:r['credit']=None
                self.assertEqual(self.ids([r]),{i})
        rows=copy.deepcopy(self.rows)
        for r in rows:r.pop('credit',None)
        self.assertEqual(self.ids(rows),set(have))
    def test_evidence_only(self):
        """확인에만 쓴 그림이라는 표시: 지우거나 비우면 걸리고, 남의 그림을 들지 않는 행이나 본뜬 그림에는 쓸 수 없다"""
        marked=[r for r in self.rows if 'evidence_only' in r];self.assertTrue(marked)
        for row in marked:
            self.assertEqual(self.ids([row]),set())
            for v in (None,'',' ',True):
                r=copy.deepcopy(row)
                if v is None:del r['evidence_only']
                else:r['evidence_only']=v
                self.assertEqual(self.ids([r]),{row['id']},v)
        traced=copy.deepcopy(self.one('CC BY-SA'));traced['evidence_only']='까닭';self.assertTrue(self.ids([traced]))
        del traced['credit'];self.assertTrue(self.ids([traced]))
        plain=copy.deepcopy(next(r for r in self.rows if not r.get('credit') and not E.third(r) and not r.get('variants')));plain['evidence_only']='까닭';self.assertTrue(self.ids([plain]))
    def test_unknown_licence(self):
        r=copy.deepcopy(self.one('CC BY-SA'));r['credit']['licence']='CC BY-NC 4.0';self.assertTrue(self.faults(r))
    def test_same_text(self):
        """NOTICE와 앱 글에 같은 줄이 있고, CC BY·BY-SA를 본뜬 그림은 모든 꼴이 같은 라이선스로 적힌다"""
        notice=open(E.NOTICE,encoding='utf-8').read();app=open(E.CREDITS,encoding='utf-8').read();lines=E.credit_lines(self.rows)
        self.assertGreater(len(lines),50)
        for l in lines:self.assertIn('- '+l+'\n',notice);self.assertIn(l+'\n',app)
        for r in self.rows:
            c=r.get('credit')
            if not c or not c['licence'].startswith('CC BY'):continue
            names={r.get('vector'),r.get('numbered')}|{v['vector'] for v in r.get('variants') or [] if 'credit' not in v}
            for n in names-{None}:
                own=[l for l in lines if n+'.svg' in l.split(': based on ')[0].split(', ')]
                self.assertEqual(len(own),1,n);self.assertTrue(own[0].endswith(f'This drawing: {c["licence"]}.'),n)
    def test_origin(self):
        """만든 방법의 수가 NOTICE·앱 글·문서에서 같고, 기호의 꼴에 Apache-2.0을 붙인 줄이 없다"""
        n={k:sum(E.made(r)==k for r in self.rows) for k,_ in E.MADE};self.assertEqual(sum(n.values()),len(self.rows))
        text=E.origin(self.rows)
        for p in (E.NOTICE,E.CREDITS):
            t=open(p,encoding='utf-8').read();self.assertIn(text,t);self.assertIn(E.LICENCE,t);self.assertNotIn('This drawing: Apache',t)
        doc=open(os.path.join(E.ROOT,'docs','research','v1.1.0-line-emblems.md'),encoding='utf-8').read()
        cells=[int(x) for x in re.findall(r'^\| (?:공식 벡터|공식 래스터|역명판 사진|공개 그림)[^|]*\| (\d+) \|',doc,re.M)]
        self.assertEqual(cells,[n[k] for k in ('vector','raster','photo','commons')])
        r=copy.deepcopy(self.rows[0]);r['src']='출처를 말하지 않는 글';self.assertTrue([w for i,w in E.problems([r],self.pol,self.svgs) if '윤곽의 출처' in w])
    def test_supplied_files(self):
        """운영사 파일을 실으면 그 문장과 경로 줄이 생기고, 없으면 없다"""
        base=open(E.NOTICE,encoding='utf-8').read();bare=[{k:v for k,v in r.items() if k!='official'} for r in self.rows]
        full=copy.deepcopy(bare);full[0]['official']={'file':'x/y.jpg'}
        self.assertNotIn(E.SUPPLIED,E.credits(bare));self.assertIn(E.SUPPLIED,E.credits(full))
        self.assertNotIn(E.OFFICIAL_ROW,E.notice(base,bare));self.assertEqual(E.notice(base,full).count(E.OFFICIAL_ROW),1)
        self.assertEqual(E.notice(E.notice(base,full),bare),E.notice(base,bare))
class Damage(unittest.TestCase):
    """비거나 망가진 입력이 조용히 지나가지 않는다"""
    @classmethod
    def setUpClass(c):c.rows,c.pol,c.svgs=E.load(),E.policy(),E.vectors()
    def bad(self,rows=None,pol=None,svgs=None):return E.problems(self.rows if rows is None else rows,self.pol if pol is None else pol,self.svgs if svgs is None else svgs)
    def test_empty(self):
        self.assertTrue(self.bad(rows=[]));self.assertTrue(self.bad(pol={}));self.assertTrue(self.bad(svgs={}))
    def test_lost_row(self):
        gone=next(r for r in self.rows if r.get('vector'));self.assertIn(gone['vector'],[i for i,_ in self.bad(rows=[r for r in self.rows if r is not gone])])
    def test_drawing(self):
        """비었거나 잘렸거나 한 색뿐이거나 글자가 없는 그림"""
        r=next(r for r in self.rows if r['show']=='vector' and r.get('vector') and not r.get('variants'));n=r['vector'];s=self.svgs[n]
        self.assertEqual([w for i,w in self.bad(rows=[r]) if i in (r['id'],n)],[])
        for t in ('',s[:len(s)//2],re.sub(r'<(path|rect)[^>]*/>','',s),re.sub(r'#[0-9A-Fa-f]{6}','#FFFFFF',s),re.sub(r'<g id="letter">.*?</g>','',s,flags=re.S)):
            self.assertTrue([w for i,w in self.bad(rows=[r],svgs={n:t}) if i in (r['id'],n)],t[:80])
    def test_cells(self):
        for k,v in (('operator',None),('code',None),('confidence',None),('confidence','sure')):
            r=copy.deepcopy(self.rows[0]);r.pop(k)
            if v:r[k]=v
            self.assertIn(r['id'],[i for i,_ in self.bad(rows=[r])],k)
        for k in ('from','to'):
            r=copy.deepcopy(next(r for r in self.rows if r.get('uses')));r['uses'][0][k]='언젠가';self.assertTrue([w for i,w in self.bad(rows=[r]) if i==r['id']],k)
    def test_only(self):
        """한 구간에만 붙는 그림(only)은 같은 글자의 전체 그림과 함께 있을 수 있고, 같은 구간을 둘이 쓰거나 전체를 둘이 쓰면 안 된다"""
        two=[copy.deepcopy(next(r for r in self.rows if r['id']==i)) for i in ('nankai_NK_koya','nankai_NK_gray')];both=lambda rows:[w for i,w in self.bad(rows=rows) if '도 씀' in w]
        self.assertEqual(both(two),[]);u=next(u for u in two[1]['uses'] if u.get('only'))
        third=copy.deepcopy(two[1]);third['id']='x';third['uses']=[copy.deepcopy(u)];self.assertTrue(both(two+[third]))
        u.pop('only');self.assertTrue(both(two))
class Picture(unittest.TestCase):
    """글자 기호를 글자 없는 그림으로 보이는 행: 역 번호와 이을 글자 꼴(combine)이 꼭 있고, 같은 글자의 앞 그림과 기간이 겹치지 않는다"""
    @classmethod
    def setUpClass(c):c.rows,c.pol,c.svgs=E.load(),E.policy(),E.vectors()
    def bad(self,*rows):return [w for i,w in E.problems(list(rows),self.pol,self.svgs) if i in {r['id'] for r in rows}]
    def test_pair(self):
        rows=[r for r in self.rows if r.get('code') and E.letter_height(self.svgs[E.chosen(r,self.pol)['vector']]) is None];self.assertEqual(len(rows),6)
        for r in rows:
            self.assertEqual(self.bad(r),[]);self.assertIsNotNone(E.effective(r,self.pol)['combine_vector'])
            self.assertTrue(self.bad({k:v for k,v in r.items() if k!='combine'}),r['id']);self.assertTrue(self.bad({**r,'combine':'picture'}),r['id'])
    def test_periods(self):
        a,b=(copy.deepcopy(next(r for r in self.rows if r['id']==i)) for i in ('nankai_NK','nankai_line_nankai'))
        self.assertEqual(self.bad(a,b),[]);a['uses'][0].pop('to');self.assertTrue([w for w in self.bad(a,b) if '도 씀' in w])
class Textless(unittest.TestCase):
    """글자 없는 기호(textless): code와 함께 쓸 수 없고, 그림 묶음이 있어야 하고, 글자 묶음은 없어야 한다"""
    @classmethod
    def setUpClass(c):c.rows,c.pol,c.svgs=E.load(),E.policy(),E.vectors()
    def bad(self,r,svgs=None):return [w for i,w in E.problems([r],self.pol,svgs or self.svgs) if i==r['id']]
    def test_rows(self):
        rows=[r for r in self.rows if r.get('textless')];self.assertEqual(len(rows),8)
        for r in rows:
            self.assertEqual(self.bad(r),[]);self.assertNotIn('code',r);self.assertEqual(E.key(r),r['id'])
            for x in ({'code':'S'},{'textless':False},{'textless':1}):self.assertTrue(self.bad({**r,**x}),x)
            n=E.effective(r,self.pol)['vector'];s=self.svgs[n]
            for t in (s.replace('id="picture"','id="letter"'),s.replace('id="picture"','id="frame"')):self.assertTrue(self.bad(r,{**self.svgs,n:t}),n)
            self.assertTrue(self.bad({**r,'min_dp':8}) or E.picture_height(s)*8>=E.PICTURE,n)
if __name__=='__main__':unittest.main()
