"""컴파일 스크립트의 맨 바깥 함수 이름을 뒤에서 다시 대입하거나 두 번 정의하지 않았는지 본다.
한 파일이 한 이름 공간이라 이름을 덮으면 앞에서 정의한 함수를 쓰는 코드가 조용히 깨진다."""
import ast,collections,os,sys
ROOT=os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# 앞 정의를 감싸 다시 정의한 것과, 정의보다 앞에서만 쓰는 지역 이름
ALLOW={('compile.py','load_geo'),('compile.py','t')}
bad=[]
for f in ('compile.py','gen_source.py','gen_wiki.py','audit_db.py','audit_ext.py'):
    tree=ast.parse(open(os.path.join(ROOT,'tools',f),encoding='utf-8').read())
    defs=collections.Counter(n.name for n in tree.body if isinstance(n,ast.FunctionDef))
    store=collections.defaultdict(list)
    def walk(n):
        for c in ast.iter_child_nodes(n):
            if isinstance(c,(ast.FunctionDef,ast.Lambda,ast.ListComp,ast.SetComp,ast.DictComp,ast.GeneratorExp)):continue
            if isinstance(c,ast.Name) and isinstance(c.ctx,ast.Store):store[c.id].append(c.lineno)
            walk(c)
    walk(tree)
    for d,k in defs.items():
        if (f,d) not in ALLOW and (k>1 or d in store):bad.append(f'{f} {d} 정의 {k} 대입 {store.get(d)}')
for b in bad:print('이름 겹침',b)
sys.exit(1 if bad else 0)
