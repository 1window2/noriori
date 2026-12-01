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
_rh,_of=_ov('renames_hand.json'),_ov('old_names_fix.json')
_two+=[('옛 이름 두 파일',n,r[0]) for n,v in _rh.items() if not n.startswith('_') for r in v if n+'|'+r[0] in _of]
_two+=[('같은 개칭 두 번',n,r) for n,v in _rh.items() if not n.startswith('_') for i,r in enumerate(v) if r in v[:i]]
_eo,_ej,_ef=set(_ov('en_official.json')['rows']),set(_ov('en_jawiki.json')['rows']),set(_ov('en_fix.json')['node'])
_two+=[('공식이 있는 영어',k,'en_jawiki·en_fix') for k in sorted(_eo&(_ej|_ef))]
# 나눈 노드의 덮인 손 표기는 컴파일이 검색 별칭으로 남긴다
_two+=[('공식이 있는 영어',k,'node_fix') for k,v in _ov('node_fix.json').items() if v.get('en') and k in _eo|_ej and k not in _new]
_jp,_jj={frozenset(x) for x in _ov('hub_pairs.json')},{frozenset((x['node'],x['with'])) for x in _ov('hub_join.json')}
_jn,_js={frozenset((x['node'],x['with'])) for x in _ov('hub_not.json')},{frozenset((x['node'],x['from'])) for x in _ov('hub_split.json')}
_two+=[('환승 손 표 겹침',sorted(x),'') for x in sorted((_jp&_jj)|((_jp|_jj)&_jn)|(_jj&_js),key=sorted)]
if _two:
    for x in _two[:20]:print('두 곳에 적힘',*x)
    sys.exit(f'한 값을 두 보정 파일이 줍니다: {len(_two)}')
print('보정 파일 열쇠 겹침 0')
