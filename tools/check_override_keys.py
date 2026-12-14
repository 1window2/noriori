# -*- coding: utf-8 -*-
# 보정 파일(data/overrides/*.json)에 같은 열쇠가 두 번 있으면 멈춘다. JSON은 뒤의 값만 읽어 앞의 보정(위치·날짜·읽기)이 소리 없이 사라진다
# (5회차 2026-11-24: archive_fix 「片野本町@l_kitagata_line」 위치 행이 같은 열쇠의 읽기 행에 덮여 회귀 5건)
import json,os,re,sys,collections,glob
ROOT=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..')
bad=[]
for f in sorted(glob.glob(os.path.join(ROOT,'data','overrides','**','*.json'),recursive=True)):
    def hook(p,f=f):
        d=[k for k,v in collections.Counter(k for k,_ in p).items() if v>1]
        if d:bad.append((os.path.relpath(f,ROOT),d[:5]))
        return dict(p)
    json.load(open(f,encoding='utf-8'),object_pairs_hook=hook)
# 같은 노드의 좌표가 positions(뒤에 얹힘)와 source_patch/positions의 replace에 함께 있으면 replace가 소리 없이 사라진다 (8회차 2026-12-01: 浦町·津島口)
_pos=collections.defaultdict(set)
for f in sorted(glob.glob(os.path.join(ROOT,'data','overrides','positions','*.yaml'))+glob.glob(os.path.join(ROOT,'data','overrides','source_patch','positions','*.yaml'))):
    for l in open(f,encoding='utf-8'):
        if l.startswith('- {'):
            x=json.loads(l[2:]);_pos[x['node']].add('patch' if 'source_patch' in f else 'positions')
_dup=sorted(k for k,v in _pos.items() if len(v)>1)
if _dup:sys.exit(f'좌표 보정이 두 곳에 있는 노드: {_dup}')
if bad:sys.exit(f'보정 파일에 같은 열쇠가 두 번 있습니다: {bad}')
# data/README.md의 보정 파일 목록에 없는 파일은 알린다(읽는 곳과 뜻이 적히지 않은 파일)
_doc=set(re.findall(r'[A-Za-z0-9_]+\.json',open(os.path.join(ROOT,'data','README.md'),encoding='utf-8').read()))
_miss=sorted(os.path.basename(f) for f in glob.glob(os.path.join(ROOT,'data','overrides','*.json')) if os.path.basename(f) not in _doc)
if _miss:print('경고: data/README.md 보정 파일 목록에 없는 파일',_miss)
# 한 사실을 두 파일이 주면 앞 값이 소리 없이 죽는다. 파일마다 이기는 쪽이 달라 값이 어긋난 채 남았다 (8회차 2026-12-01 규칙 점검)
def _ov(f):return json.load(open(os.path.join(ROOT,'data','overrides',f),encoding='utf-8'))
def _yl(p):
    for f in sorted(glob.glob(os.path.join(ROOT,'data','overrides',*p))):
        for l in open(f,encoding='utf-8'):
            if l.startswith('- {'):yield os.path.basename(f),json.loads(l[2:])
_two=[]
_pf=collections.defaultdict(list)
for f,x in _yl(('positions','*.yaml')):_pf[x['node']].append('positions/'+f)
for f,x in _yl(('source_patch','positions','*.yaml')):_pf[x['node']].append('source_patch/'+f)
for k,v in _ov('node_fix.json').items():
    if v.get('lat') is not None:_pf[k].append('node_fix')
_two+=[('좌표',k,v) for k,v in sorted(_pf.items()) if len(v)>1]
_new={x['new_id']:x for x in _ov('node_split.json')}
for f,x in _yl(('source_patch','positions','*.yaml')):
    # 나눈 노드는 좌표를 읽은 뒤에 생겨 replace가 닿지 않는다. 좌표는 node_split의 position(또는 add 행) 하나로 둔다
    if x['node'] in _new and (x['patch']=='replace' or _new[x['node']].get('position')):_two.append(('나눈 노드 좌표',x['node'],f))
_two+=[('나눈 노드 좌표',k,'positions') for k,x in sorted(_new.items()) if x.get('position') and any(v.startswith('positions/') for v in _pf.get(k,()))]
for _m,_k in (('km','edge'),('geometry','edge'),('positions','node')):
    _c=collections.defaultdict(list)
    for f,x in _yl(('source_patch',_m,'*.yaml')):_c[x[_k]].append(f)
    _two+=[('source_patch/'+_m,k,v) for k,v in sorted(_c.items()) if len(v)>1]
_ka,_ke,_kv=_ov('kana.json'),_ov('kana_est.json'),_ov('kana_evidence.json')
_two+=[('읽기 두 표',k,'kana·kana_est') for k in sorted(set(_ka)&set(_ke))]
_two+=[('확정인데 추정 표',k,'kana_evidence') for k,v in sorted(_kv.items()) if v.get('confirmed') and k in _ke]
_two+=[('미확정인데 확정 표',k,'kana_evidence') for k,v in sorted(_kv.items()) if not v.get('confirmed') and k in _ka]
# 근거 행은 읽기 행(kana.json·kana_est.json의 같은 열쇠) 곁에만 둔다. 읽기 행이 ID 열쇠 표로 옮겨 가거나 없어지면 근거 행은
# docs/research/kana-evidence-archive.json으로 옮긴다(읽기 행 없는 근거 142행이 쌓여 있었다, 9회차 규칙 정리 2026-12-04)
_two+=[('읽기 행 없는 근거 행(docs/research/kana-evidence-archive.json으로 옮길 것)',k,'kana_evidence') for k in sorted(_kv) if k not in _ka and k not in _ke]
_rh,_of=_ov('renames_hand.json'),_ov('old_names_fix.json')
_two+=[('옛 이름 두 파일',n,r[0]) for n,v in _rh.items() if not n.startswith('_') for r in v if n+'|'+r[0] in _of]
_two+=[('같은 개칭 두 번',n,r) for n,v in _rh.items() if not n.startswith('_') for i,r in enumerate(v) if r in v[:i]]
_eo,_ej,_ef=set(_ov('en_official.json')['rows']),set(_ov('en_jawiki.json')['rows']),set(_ov('en_fix.json')['node'])
_two+=[('공식이 있는 영어',k,'en_jawiki·en_fix') for k in sorted(_eo&(_ej|_ef))]
# 같은 열쇠(노드 또는 「노드|이름」)의 일본어 위키 로마자와 사람 값이 둘 다 있으면 위키가 앞서 사람 값이 소리 없이 묻힌다 (10회차 AN-4)
_two+=[('위키 로마자와 사람 영어',k,'en_jawiki·en_fix') for k in sorted(_ej&_ef)]
# 나눈 노드의 덮인 손 표기는 컴파일이 검색 별칭으로 남긴다
_two+=[('공식이 있는 영어',k,'node_fix') for k,v in _ov('node_fix.json').items() if v.get('en') and k in _eo|_ej and k not in _new]
_jp,_jj={frozenset(x) for x in _ov('hub_pairs.json')},{frozenset((x['node'],x['with'])) for x in _ov('hub_join.json')}
_jn,_js={frozenset((x['node'],x['with'])) for x in _ov('hub_not.json')},{frozenset((x['node'],x['from'])) for x in _ov('hub_split.json')}
_two+=[('환승 손 표 겹침',sorted(x),'') for x in sorted((_jp&_jj)|((_jp|_jj)&_jn)|(_jj&_js),key=sorted)]
# 역 이전 사실은 wiki_insert_moves.json(옛 자리 노드를 끼우는 행의 new_node)과 moved.json(old·new·date) 두 곳에 걸쳐 있다. 한쪽만 고치면 옛 자리 노드와 이전 쌍이 어긋난다.
# new_node가 있는 끼우기 행은 moved.json에 같은 쌍이 있어야 하고, 이전 쌍이 아니면 not_moved에 사유를 적는다 (9회차 B2-10).
# 이전일은 moved.json의 date 하나만 원천이다. 끼우기 행의 moved 칸은 읽는 코드가 없는 사본이라 185칸을 지웠고 다시 적으면 멈춘다 (9회차 규칙 정리 2026-12-04)
_mvp={(x['old'],x['new']):x['date'] for x in _ov('moved.json')}
for x in _ov('wiki_insert_moves.json'):
    if not isinstance(x,dict) or not x.get('new_node'):continue
    k=(x['id'],x['new_node'])
    if x.get('not_moved'):
        if k in _mvp:_two.append(('이전 쌍 아님(not_moved)인데 moved.json에 있음',*k))
    elif k not in _mvp:_two.append(('끼우기 행의 이전 쌍이 moved.json에 없음(이전 쌍이 아니면 not_moved 사유)',*k))
    if 'moved' in x:_two.append(('끼우기 행의 moved 칸(이전일은 moved.json의 date에만 적을 것)',*k))
# 나눈 노드(node_split new_id)는 컴파일이 나누기 전에 읽는 보정에 적으면 조용히 빗나간다(그 시점에는 그 ID의 노드가 없다). 이 파일들에는 원 노드를 적는다 (9회차 B2-03).
# 나눈 뒤에 읽거나 새 ID를 원 노드로 되돌려 읽는 파일(stop_dates·edge_dates·hand_tables JUNCTION_NOT·hub_join·extend)은 대상이 아니다
def _ids_in(x,o):
    if isinstance(x,str):o.update(y for y in re.split(r'\||\.\.',x) if y in _new)
    elif isinstance(x,dict):
        for k_,v_ in x.items():
            if k_ in ('why','note','source','evidence','basis','설명','km_change','gap','not_moved'):continue
            _ids_in(k_,o);_ids_in(v_,o)
    elif isinstance(x,list):
        for y in x:_ids_in(y,o)
for f_ in ('moved.json','stop_status.json','stop_suspended.json','node_identity.json','junction_side.json','line_gauge.json','wiki_insert_moves.json','split_period.json','edge_insert.json','km_era_period.json','events_fix.json','suspended.json','hub_split.json'):
    o_=set();_ids_in(_ov(f_),o_)
    _two+=[('나누기 전에 읽는 보정에 나눈 새 ID(원 노드를 적을 것)',f_,k) for k in sorted(o_)]
if _two:
    for x in _two[:20]:print('두 곳에 적힘',*x)
    sys.exit(f'한 값을 두 보정 파일이 줍니다: {len(_two)}')
print('보정 파일 열쇠 겹침 0')
# ---- 보정 행의 근거 자리 (9회차 DB-05, 2026-12-03). 새 행이 근거 없이 들어오지 못하게 한다 (data/README.md 「보정 행의 근거 자리」, DESIGN §2.10)
#   갈래((가) 사실 보정·(나) 규칙·추정·번역 표·(다) 설정)와 행 열쇠·근거 자리는 tools/override_rows.py가 정한다(검사·전수 점검·근거 되찾기 도구가 같은 열쇠를 쓴다, 10회차 AP-3).
#   근거를 아직 못 찾은 옛 행은 provenance/_baseline.json(파일 → 행 열쇠)에만 남기고 줄여 간다. 새 보정 파일은 override_rows.py의 갈래 표에 먼저 넣는다
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
import override_rows as OR
_NA,_DA=OR.NA,OR.DA
_PD=os.path.join(ROOT,'data','overrides','provenance')
_base={k:set(v) for k,v in json.load(open(os.path.join(_PD,'_baseline.json'),encoding='utf-8')).items() if k!='_'}
# 기준 목록의 딸린 갈래: source_patch 행(열쇠 'source_patch/<모듈>/<파일>'), 읽는 코드가 없는 칸('_unread_fields')
_base_sp={k:_base.pop(k) for k in [k for k in _base if k.startswith('source_patch/')]}
_base_uf=_base.pop('_unread_fields',set())
# 절대 경로(URL 안의 /home/ 은 빼고)와 구간 번호. 곁 파일의 구간 번호는 remap_edges.py가 보정으로 읽어 번호를 옮기므로 본 파일에 없는 번호를 적지 않는다
_abs=re.compile(r'(?:(?<![\w.\-/:~])|(?<=file://))/(?:Users|Volumes|private|home)/')
_eno=re.compile(r'(?<![A-Za-z0-9_])e_\d{6}(?!\d)')
_m=re.search(r'\*\*머리 설명\*\*.*?\n\n(.*?)\n\n',open(os.path.join(ROOT,'data','README.md'),encoding='utf-8').read(),re.S)
_heads=dict(re.findall(r'^\| `([A-Za-z0-9_]+\.json)` \| (.+) \|$',_m.group(1) if _m else '',re.M))
_names=sorted(os.path.basename(f) for f in glob.glob(os.path.join(ROOT,'data','overrides','*.json')))
_bad=collections.defaultdict(list);_nrow=0;_ninl=0;_nstamp=0
_stamps=OR.load_stamps()
for name in _names:
    d=_ov(name);side=OR.side(name);_kd=OR.kind(name)
    if _kd=='config':keys=set()
    elif _kd=='table':
        keys=set(d) if isinstance(d,dict) else set()
        if not (isinstance(d,dict) and any(isinstance(d.get(h),str) and len(d[h])>=20 for h in ('설명','_'))) and len(_heads.get(name,''))<20:_bad['(나) 표에 머리 설명이 없음'].append(name)
    elif _kd is None:_bad['갈래가 정해지지 않은 보정 파일(tools/override_rows.py 갈래 표에 넣을 것)'].append(name);continue
    else:
        rows=[(k,e or side.get(k)) for k,_,e in OR.rows(name,d)];keys={k for k,_ in rows};_nrow+=len(rows)
        # 근거 자리는 하나다: 값이 글자열·목록인 파일의 근거는 곁 파일에 둔다. 파일 안 곁 사전(_근거)은 override_rows.py --unify로 옮긴 뒤로는 받지 않는다 (10회차 AP-7)
        _inl=[k for k,v in d.items() if k.startswith('_근거') and isinstance(v,dict)] if isinstance(d,dict) else []
        _ninl+=sum(len(d[k]) for k in _inl)
        if _inl and not _stamps.get('inline_ok',True):_bad['파일 안 _근거 사전(근거는 곁 파일 provenance/에: python3 -I tools/override_rows.py --unify)']+=[(name,k) for k in _inl]
        none={k for k,e in rows if not e}
        _bad['근거 없는 새 보정 행(근거 칸이나 곁 파일 provenance/에 근거를 적을 것)']+=[(name,k) for k in sorted(none-_base.get(name,set()))]
        _bad['기준 목록(_baseline.json)의 낡은 행(근거가 생겼거나 행이 없어짐: 목록에서 지울 것)']+=[(name,k) for k in sorted(_base.get(name,set())-none)]
        _bad['근거 글에 절대 경로']+=[(name,k) for k,e in rows if e and _abs.search(e)]
    _bad['곁 파일의 떠도는 행(보정 파일에 없는 열쇠)']+=[(name,k) for k in side if k not in keys]
    _bad['곁 파일의 근거 글이 비었거나 글이 아님']+=[(name,k) for k,t in side.items() if not isinstance(t,str) or len(t)<8]
    _bad['근거 글에 절대 경로']+=[(name,k) for k,t in side.items() if isinstance(t,str) and _abs.search(t)]
    # 곁 근거의 값 지문 (10회차 AP-2). 곁 근거는 열쇠만으로 행에 붙으므로, 값이 바뀌고 열쇠가 그대로면 옛 근거 글이 남는다. 근거를 적을 때의 값 지문과
    # 지금 값이 다르면 멈춘다: 근거가 새 값도 받치면 `override_rows.py --stamp --accept`, 아니면 근거를 고치거나 지운다
    if side:
        _ms,_cg,_sl=OR.stamp_state(name,_stamps);_nstamp+=len(side)-len(_ms)
        _bad['곁 근거의 값 지문이 없음(python3 -I tools/override_rows.py --stamp)']+=[(name,k) for k in _ms]
        _bad['값이 바뀐 행의 곁 근거(근거를 다시 확인: 새 값도 받치면 tools/override_rows.py --stamp --accept <파일> [열쇠], 아니면 근거를 고칠 것)']+=[(name,k) for k in _cg]
        _bad['곁 행이 없는 값 지문(python3 -I tools/override_rows.py --stamp)']+=[(name,k) for k in _sl]
    elif _stamps.get(name):_bad['곁 행이 없는 값 지문(python3 -I tools/override_rows.py --stamp)']+=[(name,k) for k in _stamps[name]]
    if side:
        _own=set(_eno.findall(open(os.path.join(ROOT,'data','overrides',name),encoding='utf-8').read()))
        _bad['곁 파일에 본 파일에 없는 구간 번호(remap_edges.py가 보정으로 읽음)']+=[(name,e) for e in sorted(set(_eno.findall(open(os.path.join(_PD,name),encoding='utf-8').read()))-_own)]
_bad['기준 목록(_baseline.json)의 낡은 행(근거가 생겼거나 행이 없어짐: 목록에서 지울 것)']+=[(n,'파일이 없거나 (가)가 아님') for n in sorted(_base) if n not in _names or n in _NA+_DA]
# ---- source_patch 행의 근거 칸 (9회차 O01). 원본과 같은 꼴로 얹는 보정 행(data/overrides/source_patch/<모듈>/*.yaml)도 손 보정이라 행마다 why가 있어야 한다.
# 지금까지 why 없이 들어온 행은 기준 목록에 행 지문(파일#행 내용의 해시)으로 묶어 두고 새 행부터 막는다. 행을 고치면 지문이 바뀌므로 그때 why를 적어야 한다
# 지문에서 구간 번호(e_000000)는 가린다: remap_edges.py가 번호만 옮긴 행은 같은 행이다(곁 근거 값 지문과 같은 규칙, 11회차 塩尻 옛 자리로 번호 818개가 밀림)
import hashlib
_SPD=os.path.join(ROOT,'data','overrides','source_patch');_nsp=0;_seen_sp=collections.defaultdict(set)
for _mod in sorted(os.listdir(_SPD)):
    if not os.path.isdir(os.path.join(_SPD,_mod)):continue
    for _f in sorted(os.listdir(os.path.join(_SPD,_mod))):
        if not _f.endswith('.yaml'):continue
        _k=f'source_patch/{_mod}/{_f}'
        for _l in open(os.path.join(_SPD,_mod,_f),encoding='utf-8'):
            if not _l.startswith('- '):continue
            _x=json.loads(_l[2:]);_nsp+=1
            if _x.get('patch') not in ('add','replace','drop'):_bad['source_patch 행의 patch 칸이 add·replace·drop이 아님'].append((_k,_l[:60]))
            _w=_x.get('why')
            if isinstance(_w,str) and len(_w)>=8:
                if _abs.search(_w):_bad['근거 글에 절대 경로'].append((_k,_l[:60]))
                continue
            _h=hashlib.md5(_eno.sub('e_#',json.dumps({a:b for a,b in _x.items() if a!='why'},ensure_ascii=False,sort_keys=True)).encode()).hexdigest()[:10];_seen_sp[_k].add(_h)
            if _h not in _base_sp.get(_k,set()):_bad['근거(why) 없는 새 source_patch 행(why를 적을 것)'].append((_k,_l[:80]))
_bad['기준 목록(_baseline.json)의 낡은 행(근거가 생겼거나 행이 없어짐: 목록에서 지울 것)']+=[(k,h) for k,v in sorted(_base_sp.items()) for h in sorted(v-_seen_sp.get(k,set()))]
# ---- 읽는 코드가 없는 칸 (9회차 O03). 보정 행의 칸 이름이 tools 코드 어디에도 따옴표 글자로 나오지 않으면 그 칸은 결과에 닿지 않는다(node_split keep_lines,
# n05_fix stop_open_range 등). 근거·메모 칸은 뺀다. 지금까지의 38종은 기준 목록(_unread_fields)에 두고 새로 생기는 칸부터 막는다.
# 열쇠의 반 이상이 ID·이름 꼴인 사전은 자료 값이 열쇠인 표라 건너뛰고 값만 본다
_code=''.join(open(p,encoding='utf-8').read() for pat in ('*.py','compile/*.py','dev/*.py','dev/regression/*.py') for p in sorted(glob.glob(os.path.join(ROOT,'tools',pat))) if os.path.basename(p) not in ('check_override_keys.py','override_rows.py'))
# 이 파일 앞쪽의 대조 검사(읽기 근거 표의 confirmed, 끼우기 행의 not_moved 등)도 칸을 읽어 결과를 막는 곳이다. 이 절(칸 이름 목록이 글자로 든 곳)은 빼고 넣는다 (10회차 W6-B)
_code+=open(os.path.abspath(__file__),encoding='utf-8').read().split('# ---- 읽는 코드가 없는 칸')[0]
_DOC={'why','note','source','src','evidence','basis','설명','쓰는 곳','_','url','ref','checked','revid','title','comment','memo','reason','hold_reason','verdict','item','sources','근거'}
def _fields(x,path,acc):
    if isinstance(x,dict):
        ks=list(x)
        if ks and sum(1 for k in ks if re.match(r'^(n|l|r|o|e|a|s|hub|g)_[0-9a-z_]+',k) or re.search(r'[^\x00-\x7f]|\|',k))>=len(ks)*0.5:
            for v in x.values():_fields(v,path,acc)
        else:
            for k,v in x.items():
                # 칸 이름은 소문자 식별자 꼴만(영어 이름·한자 같은 자료 값 열쇠는 칸이 아니다)
                if re.fullmatch(r'[a-z][a-z0-9_]*',k):acc.add((path,k))
                # 근거·메모 칸(_DOC, _로 시작하는 칸) 안은 근거 글의 부분이라 읽는 칸이 아니다(sources 안의 quote·file 등, 10회차 W6-B)
                if k in _DOC or k.startswith('_'):continue
                _fields(v,path+'.'+k if path else k,acc)
    elif isinstance(x,list):
        for v in x:_fields(v,path,acc)
_uf=set()
for name in _names:
    if name in ('kanji_readings.json','wikidata_labels.json'):continue
    d=_ov(name);acc=set()
    if name=='hand_tables.json':
        for t,v in d['tables'].items():
            a2=set();_fields(v.get('값'),'',a2);acc|={(t+('.'+pa if pa else ''),k) for pa,k in a2}
    else:_fields(d,'',acc)
    for pa,k in acc:
        if k in _DOC or k.startswith('_') or k.endswith(('_why','_note','_src','_source')) or '_why_' in k:continue
        if ("'"+k+"'") not in _code and ('"'+k+'"') not in _code:_uf.add(f'{name}:{pa+"." if pa else ""}{k}')
_bad['읽는 코드가 없는 새 칸(도구가 읽게 하거나 메모면 _로 시작하는 이름·note 칸으로)']+=sorted(_uf-_base_uf)
_bad['기준 목록(_baseline.json)의 낡은 행(근거가 생겼거나 행이 없어짐: 목록에서 지울 것)']+=[('_unread_fields',k) for k in sorted(_base_uf-_uf)]
_bad['곁 파일의 떠도는 행(보정 파일에 없는 열쇠)']+=[(os.path.basename(f),'보정 파일이 없음') for f in sorted(glob.glob(os.path.join(_PD,'*.json'))) if os.path.basename(f) not in _names+['_baseline.json','_stamps.json']]
_bad={k:list(dict.fromkeys(v)) for k,v in _bad.items() if v}
if _bad:
    for k,v in _bad.items():
        print(k,len(v))
        for x in v[:20]:print('  ',*x) if isinstance(x,tuple) else print('  ',x)
    sys.exit(f'보정 행의 근거 자리 검사에 걸렸습니다: {sum(len(v) for v in _bad.values())}')
print(f'보정 행 근거: (가) {_nrow}행 모두 근거 있음(기준 목록에 남은 근거 미상 {sum(len(v) for v in _base.values())}행), (나) 머리 설명 {len(_NA)}개 파일, source_patch {_nsp}행(기준 목록의 why 없는 행 {sum(len(v) for v in _base_sp.values())}), 읽는 코드 없는 칸 {len(_base_uf)}종(기준 목록)'+f', 곁 근거 값 지문 {_nstamp}행'+(f', 파일 안 _근거 {_ninl}행(곁 파일로 옮길 것: tools/override_rows.py --unify)' if _ninl else ''))
