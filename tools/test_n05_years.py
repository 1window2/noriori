# -*- coding: utf-8 -*-
# tools/n05_years.py 단위 시험과, 감사 코드가 N05의 해를 숫자로 견주는 옛 꼴로 돌아가지 않았는지 보는 시험.
# N05 원본(data/imports)이 없는 빌드에서도 돈다: 원본은 저장소에 없어 GitHub CI의 audit_ext는 건너뛴다
#   python3 -I tools/test_n05_years.py      (tools/all.sh가 부른다)
import json,os,re,sys,unittest
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from n05_years import UNKNOWN,OPEN,last_year,scope
ROOT=os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
def text(*p):
    with open(os.path.join(ROOT,*p),encoding='utf-8') as f:return f.read()
CASES=[((1950,999),'in'),((1961,999),'in'),((999,999),'unknown'),((None,None),'unknown'),(('',''),'unknown'),((999,1949),'before'),((1950,1949),'before'),((999,1950),'in'),((1950,9999),'in'),((999,9999),'in'),
       (('1950','999'),'in'),(('999','999'),'unknown'),((1949,999),'unknown')]
def left(stations,settled):
    """audit_ext의 K28b·K100a와 같은 차례: 1950년 전에 끝난 것이 분명한 역만 버리고, 갈라 두지 않은 나머지는 오류로 남는다"""
    return sorted(i for i,v in stations.items() if any(scope(a,b)!='before' for a,b in v) and i not in settled)
class Years(unittest.TestCase):
    def test_cases(s):
        for (a,b),want in CASES:
            with s.subTest(yb=a,ye=b):s.assertEqual(scope(a,b),want)
    def test_unknown_end_is_never_before(s):
        """끝 해를 모르는 기록은 시작 해가 무엇이든 「1950년 전에 끝남」이 아니다"""
        for a in [None,'',UNKNOWN,*range(1872,2025)]:s.assertNotEqual(scope(a,UNKNOWN),'before',a)
    def test_last_year(s):
        s.assertIsNone(last_year(UNKNOWN));s.assertIsNone(last_year(''));s.assertEqual(last_year('1971'),1971);s.assertEqual(last_year(OPEN),OPEN)
    def test_missing_station_is_reported(s):
        """北中(1950/999)·生の松原(1961/999)가 DB에 없으면 오류로 남고, 판정하면 풀린다"""
        n={'EB03_17457016':[(1950,999)],'EB03_22211010':[(1961,999)],'EB03_11339003':[(999,999)],'OLD':[(1950,1949)]}
        s.assertEqual(left(n,set()),['EB03_11339003','EB03_17457016','EB03_22211010'])
        s.assertEqual(left(n,{'EB03_17457016','EB03_22211010','EB03_11339003'}),[])
class Wiring(unittest.TestCase):
    def test_audit_uses_scope(s):
        """audit_ext가 N05의 끝 해를 1950과 바로 견주지 않는다"""
        src=text('tools','audit_ext.py');s.assertIn('from n05_years import scope as n05_scope',src);s.assertGreaterEqual(src.count("n05_scope("),3)
        bad=[l.strip()[:80] for l in src.split('\n') if re.search(r"""(\['ye'\]|\bye)\s*(>=|>|<|<=)\s*(FY|1950)""",l)];s.assertEqual(bad,[])
    def test_reviewed_rows(s):
        """N05 역 판정 행은 갈래와 근거가 있고, 이 시험이 all.sh에 걸려 있다"""
        d=json.loads(text('data','overrides','missing_reviewed.json'))['n05']
        s.assertEqual([k for k,v in d.items() if v.get('verdict') not in ('정상','근거 부족','화물','수록 밖','열람 전용') or not v.get('why')],[])
        s.assertIn('tools/test_n05_years.py',text('tools','all.sh'))
if __name__=='__main__':unittest.main()
