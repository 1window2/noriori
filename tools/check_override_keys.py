# -*- coding: utf-8 -*-
# 보정 파일(data/overrides/*.json)에 같은 열쇠가 두 번 있으면 멈춘다. JSON은 뒤의 값만 읽어 앞의 보정(위치·날짜·읽기)이 소리 없이 사라진다
# (5회차 2026-11-24: archive_fix 「片野本町@l_kitagata_line」 위치 행이 같은 열쇠의 읽기 행에 덮여 회귀 5건)
import json,os,sys,collections,glob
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
print('보정 파일 열쇠 겹침 0')
