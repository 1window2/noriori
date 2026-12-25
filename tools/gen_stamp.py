# -*- coding: utf-8 -*-
# 생성물 지문 (data/source/.generated.json). CI는 원천 스냅샷(data/imports)이 없어 생성 단계(약 10,000줄)를 돌리지 못하고 저장소의 data/source를
# 그대로 컴파일한다. 생성 단계 끝에 「무엇으로 무엇을 만들었는지」를 적어 두고, 생성 없이 도는 빌드(CI·로컬 CI·NORIORI_SKIP_GEN)가 대조한다 (10회차 A03)
#   source  data/source 전 파일의 지문. 다르면 생성 뒤에 data/source를 손으로 고쳤거나 일부만 커밋한 것이다 → 실패
#   inputs  생성 단계가 돌리는 도구와 그 도구가 불러오는 tools 모듈, data/sources.lock, data/sources.json, data/overrides(근거 글 provenance 제외)의 지문.
#           다르면 생성 뒤에 생성기나 보정이 바뀐 것이다. 컴파일만 읽는 보정을 고친 빌드(NORIORI_SKIP_GEN)도 여기에 걸리므로 알리기만 하고,
#           --strict-inputs일 때만 실패한다. 동결한 시드에는 입력 지문을 견줄 것이 없어 이 값도 뜻이 없다
#   python3 -I tools/gen_stamp.py --write            생성 단계 끝에서 (tools/all.sh)
#   python3 -I tools/gen_stamp.py --check [--strict-inputs]
# 지문 파일이 아직 없으면(처음 생성을 돌리기 전) --check는 알리기만 한다. 추적하는 파일이라 한 번 커밋된 뒤 사라지면 diff에 보인다
# 시드 동결 (ARCHITECTURE §4.2 2~4단계): python3 -I tools/gen_stamp.py --freeze 가 마지막 생성 지문을 last_generation으로 남기고 frozen을 적는다.
#   동결 뒤 data/source는 사람이 고치는 원본이라 생성물 지문과 견주지 않는다. --check는 흡수한 보정 층(data/overrides/source_patch, events_fix.json,
#   id_rename.json)이 되살아나지 않았는지와 ID 잠금(data/ids.lock)이 있는지만 본다. 시드를 다시 만들면(NORIORI_SEED_FORCE=1 → --write) 동결 표시가 지워진다
#   생성기만 읽는 보정 표(GENONLY)는 고쳐도 결과가 바뀌지 않는다. --check가 .generated.json의 generator_only 지문과 견주어 다르면 멈춘다:
#   바뀌어야 할 값은 data/source에 적고, 표도 함께 맞췄으면 python3 -I tools/gen_stamp.py --seal 로 지문을 새로 적는다
import ast,hashlib,json,os,sys
ROOT=os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0,os.path.join(ROOT,'tools'))
from common import file_sha256 as sha
SRC=os.path.join(ROOT,'data','source');OUT=os.path.join(SRC,'.generated.json');T=os.path.join(ROOT,'tools')
# 생성 단계가 돌리는 도구 (tools/all.sh의 생성 구획과 같아야 한다: --check가 all.sh를 읽어 대조한다)
GEN=('n02_stations.py','gen_renames.py','gen_old.py','gen_n05.py','gen_source.py','gen_wiki.py','gen_extra.py','remap_edges.py','lock_sources.py','compile.py','gen_en_names.py','gen_geometry.py')
# 생성기만 읽는 보정 표. 컴파일이 읽기 시작하면 여기서 뺀다(--check가 tools/compile/을 보고 멈춘다)
GENONLY=('archive_fix.json','closed_geometry.json','km_fix.json','line_fix.json','n05_fix.json','old_hand.json','old_history.json','osm_manual.json','wiki_insert.json','wiki_insert_moves.json','wiki_insert_stations.json','wikidata_labels.json')
def genonly():return {f:sha(os.path.join(ROOT,'data','overrides',f)) for f in GENONLY}
def tree(base,skip=()):
    """폴더의 (상대 경로 → 지문). 점으로 시작하는 파일과 skip 폴더는 뺀다"""
    out={}
    for d,dn,fn in os.walk(base):
        dn[:]=sorted(x for x in dn if not x.startswith('.') and os.path.relpath(os.path.join(d,x),base).replace(os.sep,'/') not in skip and x!='__pycache__')
        for f in sorted(fn):
            if not f.startswith('.'):out[os.path.relpath(os.path.join(d,f),base).replace(os.sep,'/')]=sha(os.path.join(d,f))
    return out
def fold(d):return hashlib.sha256(json.dumps(sorted(d.items())).encode()).hexdigest()
def closure(tools=GEN):
    """도구들과 그 도구가 불러오는 tools 안 모듈(다시 그 모듈이 불러오는 것까지)"""
    seen=set();todo=list(tools)
    while todo:
        f=todo.pop()
        if f in seen or not os.path.exists(os.path.join(T,f)):continue
        seen.add(f)
        for nd in ast.walk(ast.parse(open(os.path.join(T,f),encoding='utf-8').read())):
            ms=[a.name for a in nd.names] if isinstance(nd,ast.Import) else [nd.module] if isinstance(nd,ast.ImportFrom) and nd.module else []
            # 패키지 모듈(compile.c1_overrides)은 그 경로의 .py와 __init__.py까지 따라간다 (10회차 W8: compile.py가 tools/compile/ 구획 모듈을 부른다)
            for m in ms:
                p_=m.split('.')
                for i in range(1,len(p_)+1):todo+=['/'.join(p_[:i])+'.py','/'.join(p_[:i])+'/__init__.py']
    return sorted(seen)
def now():
    tools={f:sha(os.path.join(T,f)) for f in closure()}
    ov=tree(os.path.join(ROOT,'data','overrides'),skip=('provenance',))
    inputs={'tools':fold(tools),'overrides':fold(ov),'sources.lock':sha(os.path.join(ROOT,'data','sources.lock')),'sources.json':sha(os.path.join(ROOT,'data','sources.json'))}
    src=tree(SRC)
    return dict(source=fold(src),source_files=len(src),inputs=inputs,tools=tools)
def main(a):
    # all.sh의 생성 구획이 돌리는 도구와 GEN이 같은지 본다(도구를 더하고 여기를 잊으면 그 도구는 지문 밖이 된다)
    sh=open(os.path.join(T,'all.sh'),encoding='utf-8').read();blk=sh[sh.index('export NORIORI_GEN=1'):sh.index('unset NORIORI_GEN')]
    import re
    ran=set(re.findall(r'python3 -I tools/([a-z0-9_]+\.py)',blk))-{'gen_stamp.py'}
    if ran!=set(GEN):raise SystemExit(f'tools/gen_stamp.py의 GEN이 all.sh 생성 구획과 다릅니다: all.sh에만 {sorted(ran-set(GEN))}, GEN에만 {sorted(set(GEN)-ran)}')
    if '--freeze' in a:
        old=json.load(open(OUT,encoding='utf-8')) if os.path.exists(OUT) else {}
        ed=json.load(open(os.path.join(ROOT,'data','overrides','as_of.json'),encoding='utf-8'))['edition']
        last=old.get('last_generation') or {k:old[k] for k in ('source','source_files','inputs') if k in old}
        with open(OUT,'w',encoding='utf-8') as o:json.dump(dict(frozen=dict(edition=ed,note='시드 동결: data/source와 data/ids.lock이 원본. 생성기는 후보 차이만 제안(data/candidates/seed_diff.json)'),last_generation=last),o,ensure_ascii=False,indent=1,sort_keys=True);o.write('\n')
        print('시드 동결을 적음: 판',ed);return 0
    if '--seal' in a:
        old=json.load(open(OUT,encoding='utf-8'))
        if not old.get('frozen'):raise SystemExit('--seal은 시드 동결 판에만 씁니다')
        old['generator_only']=genonly()
        with open(OUT,'w',encoding='utf-8') as o:json.dump(old,o,ensure_ascii=False,indent=1,sort_keys=True);o.write('\n')
        print('생성기만 읽는 보정 표의 지문을 적음',len(GENONLY));return 0
    if os.path.exists(OUT) and '--write' not in a:
        old=json.load(open(OUT,encoding='utf-8'))
        if old.get('frozen'):
            back=[p for p in (os.path.join('data','overrides','source_patch'),os.path.join('data','overrides','events_fix.json'),os.path.join('data','overrides','id_rename.json')) if os.path.exists(os.path.join(ROOT,p))]
            if back:raise SystemExit(f'시드 동결 뒤에 흡수한 보정 층이 다시 생겼습니다: {back}. 손 보정은 data/source를 직접 고칩니다(근거는 data/source/provenance/hand_rows.json에 행을 더함)')
            if '--strict-inputs' in a:raise SystemExit('--strict-inputs는 시드 동결 판에 쓰지 않습니다: data/source를 사람이 고치므로 「생성부터 돌린 판」이라는 뜻이 없습니다')
            if not os.path.exists(os.path.join(ROOT,'data','ids.lock')):raise SystemExit('시드 동결 판인데 data/ids.lock이 없습니다 (python3 -I tools/check_ids.py --lock)')
            code=''.join(open(os.path.join(T,'compile',f),encoding='utf-8').read() for f in sorted(os.listdir(os.path.join(T,'compile'))) if f.endswith('.py'))
            both=[f for f in GENONLY if f"'{f}'" in code]
            if both:raise SystemExit(f'생성기만 읽는 표(GENONLY)를 컴파일이 읽습니다: {both}')
            ch=[f for f,h in genonly().items() if (old.get('generator_only') or {}).get(f)!=h]
            if ch:raise SystemExit(f'생성기만 읽는 보정 표를 고쳤습니다: {ch}. 시드 동결 뒤에는 이 표를 고쳐도 결과가 바뀌지 않습니다. 값은 data/source에 적고, 표도 맞춘 것이면 python3 -I tools/gen_stamp.py --seal')
            print('시드 동결 판',old['frozen']['edition'],'이후: data/source는 사람이 고치는 원본(생성물 지문과 견주지 않음), 흡수한 보정 층 없음, 생성기만 읽는 표 그대로, data/ids.lock 있음');return 0
    n=now()
    if '--write' in a:
        with open(OUT,'w',encoding='utf-8') as o:json.dump(n,o,ensure_ascii=False,indent=1,sort_keys=True);o.write('\n')
        print('생성물 지문을 적음: data/source',n['source_files'],'파일',n['source'][:12]);return 0
    if not os.path.exists(OUT):
        print('생성물 지문(data/source/.generated.json)이 아직 없습니다. data/imports가 있는 곳에서 tools/all.sh를 생성부터 돌리면 생깁니다');return 0
    old=json.load(open(OUT,encoding='utf-8'))
    if old['source']!=n['source']:raise SystemExit(f"data/source가 생성물 지문과 다릅니다(생성 뒤에 손으로 고쳤거나 일부만 커밋함): 적힌 {old['source'][:12]} / 지금 {n['source'][:12]}. 동결 전 판의 원본은 생성기로만 바꿉니다")
    diff=[k for k in n['inputs'] if old['inputs'].get(k)!=n['inputs'][k]]
    if diff:
        tl=sorted(f for f in set(old.get('tools',{}))|set(n['tools']) if old.get('tools',{}).get(f)!=n['tools'].get(f))
        msg=f"생성 뒤에 생성 입력이 바뀌었습니다({', '.join(diff)}"+(f"; 도구 {tl[:8]}" if tl else '')+'). 생성기가 읽는 것을 바꿨으면 생성부터 다시 돌립니다'
        if '--strict-inputs' in a:raise SystemExit(msg)
        print('알림: '+msg);return 0
    print('생성물 지문 대조 통과: data/source',n['source_files'],'파일, 생성 입력 그대로');return 0
if __name__=='__main__':sys.exit(main(sys.argv[1:]))
