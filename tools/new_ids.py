# -*- coding: utf-8 -*-
# 새로 들어온 항목의 공개 ID를 영어 이름으로 매겨 data/ids/id_map.json(추적 파일)에 더한다 (ARCHITECTURE §4.2)
# 시드를 통째로 다시 만들 때만 쓴다. 동결 뒤의 새 항목은 data/source에 ID와 함께 적고 check_ids.py --lock으로 잠근다
# 순서: NORIORI_SEED_FORCE=1 NORIORI_NEW_IDS=1 bash tools/all.sh (표에 없는 내부 키는 임시 ID로 냄) -> python3 -I tools/new_ids.py -> bash tools/all.sh
# 표의 열쇠는 원천 개체의 변하지 않는 열쇠(내부 키)라 읽기를 고쳐도 공개 ID는 그대로다 (10회차 결정 3-1)
# 규칙: 접두사 뒤에 영어 이름. 겹치면 회사 약칭, 그다음 노선 이름을 붙인다. 그래도 겹치면 멈추고 손으로 정한다. 숫자·해시·_b 꼬리는 쓰지 않는다
import sys,os,re,json,collections,unicodedata
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from lib import *
P=os.path.join(ROOT,'data','ids','id_map.json')
M=json.load(open(P,encoding='utf-8'))
# gen_source가 낸 임시 ID → [종류, 내부 키]. 손으로 정해 이미 표에 넣은 내부 키는 건너뛴다
KEY={t:v for t,v in json.load(open(os.path.join(CAND,'new_ids.json'),encoding='utf-8')).items() if v[1] not in M[v[0]]}
NEW=list(KEY)
# gen_extra가 규칙으로 매긴 열람 전용 ID(원천 열쇠 → 공개 ID)는 그대로 표에 옮긴다
_na=os.path.join(CAND,'new_archive_ids.json')
NEWA={k:v for k,v in (json.load(open(_na,encoding='utf-8')) if os.path.exists(_na) else {}).items() if k not in M['archive']}
if not NEW and not NEWA:print('새 ID 없음');sys.exit(0)
def slug(s):
    s=unicodedata.normalize('NFKD',s or '').encode('ascii','ignore').decode().lower().replace("'",'').replace('&',' and ')
    return re.sub(r'[^a-z0-9]+','_',s).strip('_')
EN={};JA={}
for r in load('names'):
    if r.get('line') or r.get('valid_from'):continue
    if r['lang']=='en':EN.setdefault((r['entity_type'],r['id']),r['text'])
    if r['lang']=='ja':JA.setdefault((r['entity_type'],r['id']),r['text'])
def short(s):
    for _ in range(2):s=re.sub(r'_(company|corporation|electric_railway|electric_railroad|railway|railroad|electric_tramway|tramway|kotsu|transportation|bus|smelting_and_refining|kaihatsu|denki_tetsudo)$','',s)
    return s
# 이미 쓴 ID: 공개 ID 표와 ID 잠금(동결 뒤 손으로 더한 실체와 은퇴한 ID는 잠금에만 있다)
with open(os.path.join(ROOT,'data','ids.lock'),encoding='utf-8') as f:LK=json.load(f)
taken={v for m_ in M.values() if isinstance(m_,dict) for v in m_.values()}|set(M['retired'])|{i for v in LK['ids'].values() for i in v}|set(LK['retired'])
lines={l['id']:l for l in load('lines')}
routes={r['id']:r for r in load('routes')}
# 노드가 지나는 노선
nl=collections.defaultdict(set)
for e in load('edges'):nl[e['a']].add(e['seed_line']);nl[e['b']].add(e['seed_line'])
out={};bad=[]
# 접두사 뒤가 비거나 _로 끝나는 ID는 쓰지 않는다 (DB 감사 DBA-018: 회사 약칭이 빈 n_futaba_)
IDOK=re.compile(r'[a-z]+_(?!_)(?!.*__)[a-z0-9_]*[a-z0-9]')   # 이름이 비어 생긴 n__okayama 같은 이중 밑줄도 막는다
def put(k,cands):
    for c in cands:
        if c and c not in taken and IDOK.fullmatch(c):taken.add(c);out[k]=c;return
    bad.append((k,cands))
PUBOPS=set(M['operator'].values())
def fam_op(f):
    # 노선의 family가 이미 공개 꼴(posaka_municipal_transportation_bureau)이면 그 사업자 ID를 그대로 쓴다
    o=(out.get('o_'+f[1:]) or M['operator'].get('o_'+f[1:]) or ('o_'+f[1:] if 'o_'+f[1:] in PUBOPS else None)) if f and f!='jr' else None
    return o if o and short(o[2:]) else None
def tail(i):return (out.get(i) or i or '')[2:]
# 사업자 -> 노선 -> 역 -> 계통 순서. 뒤의 것이 앞의 이름을 쓴다
for k in sorted(x for x in NEW if x.startswith('o_')):
    put(k,['o_'+slug(EN.get(('operator',k)))])
fam={}
for k,v in out.items():
    if re.fullmatch(r'o_9[0-9a-f]{6}',k) and v[2:]:fam['p'+k[2:]]='p'+v[2:]
for k in sorted(x for x in NEW if x.startswith('l_')):
    t=slug(EN.get(('line',k)));o=fam_op((lines.get(k) or {}).get('family'))
    put(k,['l_'+t,'l_'+t+'_'+short(o[2:]) if o else None])
for k in sorted(x for x in NEW if x.startswith('n_')):
    t=slug(EN.get(('node',k)))
    l0=sorted(nl.get(k) or [None])[0]
    o=fam_op((lines.get(l0) or {}).get('family'))
    lt=re.sub(r'_line$','',tail(l0)) if l0 else ''
    put(k,['n_'+t,'n_'+t+'_'+short(o[2:]) if o else None,'n_'+t+'_'+lt if lt else None,'n_'+t+'_'+short(o[2:])+'_'+lt if o and lt else None])
for k in sorted(x for x in NEW if x.startswith('r_')):
    r=routes.get(k) or {}
    lt=tail(r.get('line'))
    put(k,['r_'+lt if r.get('role')=='main' else 'r_'+lt+'_'+tail(r.get('from'))+'_'+tail(r.get('to'))])
left=[k for k in NEW if k not in out]
if bad or left:
    for k,c in bad[:40]:print('겹침',k,c)
    raise SystemExit(f'공개 ID를 정하지 못한 항목 {len(bad)}개 (남은 {len(left)}개). 이름 규칙에 맞게 손으로 정하세요')
v=list(out.values())
assert not [x for x in v if re.search(r'_9[0-9a-f]{6}|_\d{5}',x)],[x for x in v if re.search(r'_9[0-9a-f]{6}|_\d{5}',x)][:5]
for t,p_ in out.items():M[KEY[t][0]][KEY[t][1]]=p_
dupa=[v for v in NEWA.values() if v in taken]
if dupa:raise SystemExit(f'열람 전용 ID가 표의 ID와 겹칩니다: {dupa[:20]}')
M['archive'].update(NEWA);M['family'].update(fam)
json.dump(M,open(P,'w',encoding='utf-8'),ensure_ascii=False,indent=0,sort_keys=True)
print('새 ID',len(out),'열람 전용',len(NEWA),collections.Counter(x.split('_')[0] for x in out.values()),'예',v[:8])
