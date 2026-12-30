# -*- coding: utf-8 -*-
# 공개·기록 ID redirect (DESIGN §2.10 「redirect 규칙」, ARCHITECTURE §4.2·§7.3 #2).
# 동결 뒤 은퇴한 ID를 가리키는 사용자 기록은 앱이 읽을 때만 새 ID로 옮겨 읽는다(저장된 원본은 고치지 않음). 그 표의 원본이 data/source/redirects/post_freeze.json이고
# 컴파일이 팩 표 id_redirect(old_id, kind, mode, new_id)로 싣는다(tools/compile/c5_period.py). 잠금 검사(tools/check_ids.py)와 컴파일이 이 모듈로 같은 규칙을 본다.
#   mode redirect   1:1 정정. new는 ID 하나
#   mode split      1:N 분리. new는 ID 둘 이상(차례 있는 목록). 앱은 풀지 못하면 needs_input
#   mode tombstone  대상 없는 삭제(잘못 만든 역 등). new 없음. 앱은 invalid
# 사슬(a → b, b → c)은 그대로 둘 수 있다: 앱이 끝까지 따라간다(여러 판을 건너뛴 갱신). 순환과 끝이 지금 판에 없는 대상은 실패다.
# 동결 전 개명 기록(data/source/redirects/id_rename.json)은 실제 사용자 기록이 없던 v0.x 사이의 것이라 팩에 싣지 않는다(ids.lock의 은퇴 목록에만 든다)
import json,os
ROOT=os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DIR=os.path.join(ROOT,'data','source','redirects')
POST=os.path.join(DIR,'post_freeze.json')
RENAME=os.path.join(DIR,'id_rename.json')
# 기록 ID 종류 → 접두사. archive는 열람 전용 역과 노선(a_) 둘 다다 (tools/schema.py ENTITY와 같은 이름)
KINDS={'node':'n_','line':'l_','route':'r_','service':'s_','operator':'o_','archive':'a_','named_train':'nt_'}
MODES=('redirect','split','tombstone')
def load(path=POST):
    """redirect 입력 행. 파일이 없으면 빈 목록. 행: old, kind, mode, new(목록), why"""
    if not os.path.exists(path):return []
    out=[]
    with open(path,encoding='utf-8') as f:src=json.load(f)
    for x in src['rows']:
        new=x.get('new')
        out.append(dict(old=x.get('old'),kind=x.get('kind'),mode=x.get('mode'),new=[new] if isinstance(new,str) else list(new or []),why=x.get('why')))
    return out
def table_rows(rows):
    """팩 표 id_redirect의 행 (old_id, kind, mode, new_id). split은 대상마다 한 행, tombstone은 new_id NULL"""
    out=[]
    for x in rows:
        if x['mode']=='tombstone':out.append((x['old'],x['kind'],x['mode'],None))
        else:out+=[(x['old'],x['kind'],x['mode'],n) for n in x['new']]
    return out
def resolve(by,i,limit=64):
    """by: old → 행. ID 하나를 끝까지 따라간다. ('ok', 그 ID) · ('split', [대상…]) · ('tombstone', None) · ('cycle', [지나온 ID…])"""
    seen=[i]
    while i in by:
        x=by[i]
        if x['mode']=='tombstone':return ('tombstone',None)
        if x['mode']=='split':return ('split',list(x['new']))
        i=x['new'][0]
        if i in seen or len(seen)>limit:return ('cycle',seen+[i])
        seen.append(i)
    return ('ok',i)
def problems(rows,active):
    """규칙을 어긴 행: [(갈래, 내용)]. active: 종류 → 지금 판의 ID 집합"""
    bad=[];by={}
    for x in rows:
        o,k,md=x['old'],x['kind'],x['mode']
        if k not in KINDS:bad.append(('redirect 종류가 아님',(o,k)));continue
        if md not in MODES:bad.append(('redirect mode가 redirect·split·tombstone이 아님',(o,md)));continue
        if not isinstance(o,str) or not o.startswith(KINDS[k]):bad.append(('redirect 옛 ID의 접두사가 종류와 다름',(o,k)))
        if not isinstance(x.get('why'),str) or len(x['why'])<8:bad.append(('redirect 행에 근거(why)가 없음',o))
        if md=='redirect' and len(x['new'])!=1:bad.append(('1:1 redirect의 대상이 하나가 아님',(o,x['new'])))
        if md=='split' and len(x['new'])<2:bad.append(('split의 대상이 둘 미만',(o,x['new'])))
        if md=='split' and len(set(x['new']))!=len(x['new']):bad.append(('split 대상이 겹침',(o,x['new'])))
        if md=='tombstone' and x['new']:bad.append(('묘비(tombstone)에 대상이 있음',(o,x['new'])))
        for n in x['new']:
            if not isinstance(n,str) or not n.startswith(KINDS[k]):bad.append(('redirect 대상의 접두사가 종류와 다름',(o,n)))
        if o in by:bad.append(('같은 옛 ID의 redirect 행이 둘',o))
        by[o]=x
        if o in active.get(k,()):bad.append(('redirect 옛 ID가 지금 판에 살아 있음(은퇴하지 않은 ID)',o))
    for o,x in by.items():
        if x['mode']=='tombstone':continue
        for n in x['new']:
            st,v=resolve(by,n)
            if st=='cycle':bad.append(('redirect 사슬 순환',(o,v)))
            elif st=='ok' and v not in active.get(x['kind'],()):bad.append(('redirect 대상이 지금 판에 없음',(o,n,v)))
            elif st=='split' and x['mode']=='split':bad.append(('split 대상이 다시 split',(o,n)))
    return bad
