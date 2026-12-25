"""컴파일 스크립트의 맨 바깥 함수 이름을 뒤에서 다시 대입하거나 두 번 정의하지 않았는지 본다.
한 파일이 한 이름 공간이라 이름을 덮으면 앞에서 정의한 함수를 쓰는 코드가 조용히 깨진다.
컴파일은 tools/compile/ 아래 구획 모듈(c1~c7)이 차례로 돌며 이름을 주고받으므로 구획 모듈을 한 묶음으로 본다 (10회차 W8)."""
import ast,collections,os,re,sys
ROOT=os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# 앞 정의를 감싸 다시 정의한 것과, 정의보다 앞에서만 쓰는 지역 이름
ALLOW={('compile.py','load_geo'),('compile.py','t')}
SECTIONS=['compile/'+x for x in sorted(os.listdir(os.path.join(ROOT,'tools','compile'))) if re.fullmatch(r'c\d_\w+\.py',x)]
bad=[]
for f,parts in [('compile.py',SECTIONS)]+[(x,[x]) for x in ('gen_source.py','gen_wiki.py','gen_tiles.py','check_geometry.py','audit_db.py','audit_ext.py')]:
    defs=collections.Counter()
    store=collections.defaultdict(list)
    for part in parts:
        tree=ast.parse(open(os.path.join(ROOT,'tools',part),encoding='utf-8').read())
        at=(lambda ln:ln) if len(parts)==1 else (lambda ln,p=part:f'{os.path.basename(p)}:{ln}')
        def walk(n):
            for c in ast.iter_child_nodes(n):
                # 고리·조건 안에서 정의한 함수도 같은 이름 공간에 남는다
                if isinstance(c,ast.FunctionDef):defs[c.name]+=1
                if isinstance(c,(ast.FunctionDef,ast.Lambda,ast.ListComp,ast.SetComp,ast.DictComp,ast.GeneratorExp)):continue
                if isinstance(c,ast.Name) and isinstance(c.ctx,ast.Store):store[c.id].append(at(c.lineno))
                walk(c)
        walk(tree)
    for d,k in defs.items():
        if (f,d) not in ALLOW and (k>1 or d in store):bad.append(f'{f} {d} 정의 {k} 대입 {store.get(d)}')
for b in bad:print('이름 겹침',b)
sys.exit(1 if bad else 0)
