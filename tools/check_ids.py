# -*- coding: utf-8 -*-
# 공개 ID 검사 (ARCHITECTURE §4.2). 새 빌드 안에서 ID가 겹치지 않고 꼴이 맞는지 본다
# 1.0.0 전에는 판 사이 ID 호환을 보지 않는다 (사용자 결정 2026-12-01). 1.0.0 동결 때 잠금 목록(삭제·재사용·지문 검사)을 다시 만든다
import sys,os,re,sqlite3,collections
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from lib import BUILD
m=sqlite3.connect(os.path.join(BUILD,'master.sqlite'))
PREFIX={'node':'n_','line':'l_','route':'r_','service':'s_','operator':'o_','archive_stop':'a_','archive_line':'a_','hub':'hub_','station_group':'g_','edge':'e_'}
bad=collections.defaultdict(list);own=collections.defaultdict(list)
for t,p in PREFIX.items():
    for i, in m.execute(f'select id from {t}'):
        own[i].append(t)
        if not re.fullmatch(re.escape(p)+r'[0-9a-z]+(_[0-9a-z]+)*',i):bad['꼴이 맞지 않는 ID'].append((t,i))
        # 원천 사이트의 번호나 해시가 이름에 나오면 안 된다. edge는 이름이 아니라 번호다
        if t!='edge' and re.search(r'_\d{3,}(_|$)|_[0-9a-f]{7,8}$|_x[0-9a-f]{8}|^[nlr]_n\d+',i):bad['번호나 해시가 든 ID'].append((t,i))
for i,ts in own.items():
    if len(ts)>1:bad['겹치는 ID'].append((i,ts))
if bad:
    for k,v in bad.items():print(k,len(v),v[:30])
    raise SystemExit('ID 검사 실패')
print('ID',len(own),'겹침·꼴 오류 0')
