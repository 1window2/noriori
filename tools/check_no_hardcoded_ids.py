# -*- coding: utf-8 -*-
# 공개 ID를 코드에 적지 않는다 (DESIGN §2.10). 역·노선·계통·회사·열차 하나를 이름으로 불러 다르게 다루는 코드는 그 개체만의 땜질이다:
# 같은 처지의 다른 개체를 놓치고, 자료를 고쳐도 따라 바뀌지 않고, ID가 은퇴해도 아무도 모른다. 예외는 자료(data/overrides·data/source)의 칸으로 적고 코드는 그 칸을 읽는다.
#   Dart(core·store·앱의 lib): ID 꼴의 글자가 하나도 없어야 한다. 허용 목록이 없다
#   Python(tools, 시험·tools/dev·appsim 제외): data/ids.lock에 있는 ID(은퇴한 것까지)와 칸 번호·열차·직통 띠의 ID를 글자로 적으면 걸린다. 아직 자료로 옮기지 못한 것만 ALLOW에 까닭과 함께 있다
# ALLOW의 행이 코드에 없으면 그것도 실패다(풀린 예외가 남아 새 땜질을 가리지 않게)
#   python3 -I tools/check_no_hardcoded_ids.py      (tools/ci_local.sh의 hardcoded_ids 단계)
import ast,json,os,re,sys
ROOT=os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# 노드·노선·계통·운행 계통·회사·역 묶음·칸·열차·직통 띠의 ID 꼴
ID=re.compile(r'(?<![A-Za-z0-9_])(?:nt|tc|n|l|r|s|o|g|e)_[a-z0-9][a-z0-9_]*')
# 잠금 파일에 낱낱이 적히지 않는 것(칸 번호는 범위로 접혀 있고 열차·띠는 없다)은 꼴만으로 건다
LOOSE=re.compile(r'e_\d{6}|(?:nt|tc)_.+')
JR={'o_jr_hokkaido','o_jr_east','o_jr_central','o_jr_west','o_jr_shikoku','o_jr_kyushu'}
JNR='o_japanese_national_railways'
ALLOW={
 'tools/audit_named_trains.py':({'n_ogaki','n_sekigahara','n_nanae','n_onuma','n_mori'},'DIRECTIONAL: 상하행이 갈리는 나란한 본선 3곳. 1.3.1에서 선로망에서 구하거나 자료로 옮긴다'),
 'tools/n05_history.py':({JNR,'n_harimayabashi','n_kenchomae_tosaden_kotsu','n_nakanohashidori'},'국철은 1987-04-01 분할이라는 사실, N05_REJECT(받지 않은 개칭 3건)는 1.3.1에서 자료로 옮긴다'),
 'tools/gen_source.py':(JR|{JNR},'국철이 1987-04-01에 여섯 회사로 나뉜 사실(회사 번호 → 회사). 1.3.1에서 한 곳으로 모은다'),
 'tools/status.py':({'o_jr_hokkaido'},'현황 표의 줄 나누기. 1.3.1에서 위와 함께 모은다'),
}
def in_dart(text):
    """Dart 코드의 글자 속 ID 꼴 [(줄, ID)]. 주석은 보지 않는다"""
    out=[]
    for i,line in enumerate(text.split('\n'),1):
        line=re.sub(r'(^|\s)//.*','',line)
        for q in re.findall(r"'(?:\\.|[^'\\])*'|\"(?:\\.|[^\"\\])*\"",line):out+=[(i,x) for x in ID.findall(q)]
    return out
def in_python(text,known):
    """Python 코드의 글자 속 공개 ID [(줄, ID)]. 주석과 설명 글(docstring)은 보지 않는다"""
    tree=ast.parse(text);docs=set()
    for node in ast.walk(tree):
        if isinstance(node,ast.Expr) and isinstance(node.value,ast.Constant):docs.add(id(node.value))
    return sorted((node.lineno,x) for node in ast.walk(tree) if isinstance(node,ast.Constant) and isinstance(node.value,str) and id(node) not in docs for x in ID.findall(node.value) if x in known or LOOSE.fullmatch(x))
def known_ids():
    """data/ids.lock의 모든 ID"""
    return set(ID.findall(open(os.path.join(ROOT,'data','ids.lock'),encoding='utf-8').read()))
def files(base,ext):
    for d,_,fs in os.walk(os.path.join(ROOT,base)):
        for f in sorted(fs):
            if f.endswith(ext):yield os.path.join(d,f)
def judge(found,allow):
    """{파일: [(줄, ID)]}와 허용 목록의 어긋남 [글]"""
    bad=[]
    for rel,rows in sorted(found.items()):
        ok=allow.get(rel,(set(),''))[0]
        bad+=[f'{rel}:{line}: {x}를 코드에 적음. 자료의 칸으로 옮기고 코드는 그 칸을 읽을 것' for line,x in rows if x not in ok]
    for rel,(ids,_) in sorted(allow.items()):
        left=ids-{x for _,x in found.get(rel,())}
        if left:bad.append(f'{rel}: 허용 목록에만 있는 ID {sorted(left)}. 허용 목록에서 지울 것')
    return bad
def main():
    found={}
    for base in('packages/noriori_core/lib','packages/noriori_store/lib','apps/noriori/lib'):
        for f in files(base,'.dart'):
            if f.endswith('.g.dart'):continue
            rows=in_dart(open(f,encoding='utf-8').read())
            if rows:found[os.path.relpath(f,ROOT).replace(os.sep,'/')]=rows
    dart=sum(map(len,found.values()));known=known_ids()
    for f in files('tools','.py'):
        rel=os.path.relpath(f,ROOT).replace(os.sep,'/')
        if rel.startswith('tools/dev/') or os.path.basename(rel).startswith('test_') or rel in('tools/appsim.py','tools/check_no_hardcoded_ids.py'):continue
        rows=in_python(open(f,encoding='utf-8').read(),known)
        if rows:found[rel]=rows
    bad=judge(found,ALLOW)
    for b in bad:print(b)
    print(f'코드에 적힌 공개 ID: 어긋남 {len(bad)}, Dart {dart}, Python 허용 {sum(len(v[0]) for v in ALLOW.values())}개({len(ALLOW)}개 파일)')
    return 1 if bad else 0
if __name__=='__main__':sys.exit(main())
