# -*- coding: utf-8 -*-
# 공개 ID 표 옮김 (10회차 W4, 결정 3-1). 한 번만 쓴다.
# 옛 표 data/imports/id_map.json(열쇠 = 읽기 로마자로 만든 내부 키)을 새 표 data/ids/id_map.json(열쇠 = 원천 개체의 변하지 않는 열쇠)으로 다시 적는다.
# 먼저 NORIORI_ID_MIGRATE=1로 생성 단계(gen_source ×2, gen_extra)를 돌려 data/candidates/id_migrate*.json을 만든다
# (옛 경로로 공개 ID를 매기면서 새 열쇠와 짝을 적음). 공개 ID는 하나도 바뀌지 않는다
import sys,os,json,collections
sys.path.insert(0,os.path.join(os.getcwd(),'tools'))
from lib import ROOT,IMP,CAND
old=json.load(open(os.path.join(IMP,'id_map.json'),encoding='utf-8'))
mig=json.load(open(os.path.join(CAND,'id_migrate.json'),encoding='utf-8'))
arc=json.load(open(os.path.join(CAND,'id_migrate_archive.json'),encoding='utf-8'))
ren=json.load(open(os.path.join(ROOT,'data','overrides','id_rename.json'),encoding='utf-8'))['rows']
PUB=dict(old['ids'])
# gen_source가 하던 개명을 그대로 얹는다(사업자 열쇠에도 걸릴 수 있음)
for r in ren:
    if r['kind']=='key':
        for k in [k for k,v in PUB.items() if v==r['new']]:del PUB[k]
        PUB[r['key']]=r['new'];continue
    if r['kind']!='rename' or r['old'].startswith('a_'):continue
    ks=[k for k,v in PUB.items() if v==r['old']]
    assert len(ks)==1 and r['new'] not in PUB.values(),r
    PUB[ks[0]]=r['new']
op={k:v for k,v in PUB.items() if k.startswith('o_')}
out={'설명':'공개 ID 표 (10회차 W4, 결정 3-1). 열쇠는 원천 개체의 변하지 않는 열쇠(내부 키)다. node: 노드 묶음의 대표 열쇠(s<station_database 번호>:<계열>, x<계열>:<원천 표 이름>, o<계열>:<옛 노선 표 이름>, 뒤에 #·@ 순번). line: <계열>|<노선 이름>. route: <노선 열쇠>|main 또는 |<첫 부품 번호>. operator: o_<회사 코드>. family: 계열 코드 → 공개 계열. archive: 열람 전용 원천 열쇠(a_+해시) → 공개 ID. retired: 지금 빌드에 나오지 않는 옛 공개 ID(새 항목에 다시 주지 않음). 읽기는 열쇠에 들지 않아 읽기를 고쳐도 공개 ID가 그대로다. 새 항목은 NORIORI_NEW_IDS=1 빌드 뒤 tools/new_ids.py가 더한다',
     'node':mig['node'],'line':mig['line'],'route':mig['route'],'operator':op,'family':old['family'],'archive':arc}
vals=collections.Counter(v for s in ('node','line','route','operator','archive') for v in out[s].values())
dup=[v for v,c in vals.items() if c>1]
assert not dup,dup[:20]
prev=set(v for k,v in PUB.items() if k.split('_')[0] in('n','l','r','o'))
out['retired']=sorted(prev-set(vals))
os.makedirs(os.path.join(ROOT,'data','ids'),exist_ok=True)
json.dump(out,open(os.path.join(ROOT,'data','ids','id_map.json'),'w',encoding='utf-8'),ensure_ascii=False,indent=0,sort_keys=True)
print({s:len(out[s]) for s in out if s!='설명'},'옛 표',collections.Counter(k.split('_')[0] for k in old['ids']))
