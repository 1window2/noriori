# -*- coding: utf-8 -*-
# 공개·기록 ID 잠금 검사 (ARCHITECTURE §4.2 「검사」, §7.3 #1, DESIGN §2.10). 새 빌드(build/master.sqlite·names.sqlite)를 잠금 파일 data/ids.lock과 견준다.
#   python3 -I tools/check_ids.py                  대조. 하나라도 어기면 실패(tools/all.sh가 부른다)
#   python3 -I tools/check_ids.py --lock           잠금 갱신: 새 ID를 더하고(추가 전용), redirect·split·묘비가 걸린 사라진 ID를 은퇴 목록으로 옮긴다.
#                                                  기존 ID의 지문은 바꾸지 않는다(빈 칸만 채움). 사라졌는데 redirect가 없는 ID가 있으면 멈춘다
#   python3 -I tools/check_ids.py --accept ID …    사람이 확인한 지문 변경(좌표 1 km 이상 이동, 이름 전면 변경, 계통의 노선 변경)을 잠금에 반영
# 검사: ① 삭제 금지(잠금의 ID가 사라지면 실패. 은퇴 목록에 redirect·split·묘비로 옮겨진 ID만 통과) ② 재사용 금지(은퇴한 ID·edge가 다시 나오면 실패)
#   ③ 지문(같은 노드의 좌표가 1 km 이상 옮겨짐, 같은 ID의 일본어 이름이 완전히 바뀜, 계통이 다른 노선으로 옮겨짐) ④ redirect 순환·대상 없음(tools/redirects.py)
#   ⑤ 이름 규칙(공개·기록 ID에 해시·임시 ID·이름에 없는 숫자나 글자 꼬리) ⑥ 잠금에 없는 새 ID·edge(--lock을 돌릴 것) ⑦ 끼운 칸 번호(edge_insert.json new_edge)가 다른 행으로 옮겨짐
# 잠금에 드는 것: 노드·노선·계통·운행 계통·사업자·열람 전용·이름 있는 열차 ID(추가 전용 목록과 지문), 은퇴 목록, edge 번호(범위로 접음)와 은퇴 edge, 끼운 칸 번호.
# 역 묶음·환승 묶음·내부 ID는 사용자 기록에 저장하지 않아 잠그지 않는다(꼴·겹침만 본다)
import sys,os,re,json,math,sqlite3,collections,unicodedata
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from lib import ROOT,BUILD,variants
import redirects
def _json(p):
    with open(p,encoding='utf-8') as f:return json.load(f)
LOCK=os.path.join(ROOT,'data','ids.lock')
# 기록 ID 종류 → 그 ID가 사는 master 표
TABLES={'node':('node',),'line':('line',),'route':('route',),'service':('service',),'operator':('operator',),'archive':('archive_stop','archive_line'),'named_train':('named_train',)}
PREFIX=redirects.KINDS
# 꼴과 겹침만 보는 내부·비기록 ID
OTHER={'hub':'hub_','station_group':'g_','edge':'e_'}
MOVE_M=1000
# ---- 지문
def _dist(a,b):
    """두 (위도, 경도) 사이 m (구면 근사)"""
    la1,lo1=map(math.radians,a);la2,lo2=map(math.radians,b)
    h=math.sin((la2-la1)/2)**2+math.cos(la1)*math.cos(la2)*math.sin((lo2-lo1)/2)**2
    return 2*6371008.8*math.asin(min(1,math.sqrt(h)))
_GENERIC=re.compile(r'[（(].*?[)）]|本線|支線|線|駅前|駅|停留場|停留所|信号場|仮乗降場|乗降場|\s')
def _core(s):
    return set(_GENERIC.sub('',variants(s or '',no=True)))
def renamed(a,b):
    """일본어 이름이 완전히 바뀌었는가: 노선·역 꼬리(線·駅 등)와 괄호를 뺀 글자가 하나도 겹치지 않는다. 한쪽이 비면 판정하지 않는다"""
    ca,cb=_core(a),_core(b)
    if not ca or not cb:return False
    return not (ca&cb)
# ---- 이름 규칙 (DESIGN §2.10 ID 형식)
_HASH=re.compile(r'_\d{3,}(_|$)|_[0-9a-f]{7,8}$|_x[0-9a-f]{8}|^[nlr]_n\d+|^[a-z]+_k[0-9a-f]{8}$')
_TAIL=re.compile(r'_([0-9]+|[a-z])$')
_KANJI_DIGIT=str.maketrans('〇一二三四五六七八九','0123456789')
def name_rule(kind,i,name_ja):
    """어긴 이름 규칙(글자열) 또는 None. 꼬리 숫자·한 글자 꼬리(_2·_b)는 이름에 그 글자가 있을 때만 받는다(羽田空港第1ターミナル, 1号線, B系統,
    공식 영어 Narita Airport Terminal 1). name_ja에는 그 개체의 모든 언어 이름(계통은 소속 노선 이름까지)을 이어 준다"""
    p=PREFIX.get(kind) or OTHER.get(kind)
    if not re.fullmatch(re.escape(p)+r'[0-9a-z]+(_[0-9a-z]+)*',i or ''):return '꼴이 맞지 않는 ID'
    if kind=='edge':return None
    if _HASH.search(i):return '번호나 해시가 든 ID'
    m=_TAIL.search(i)
    if m and kind in PREFIX:
        nm=unicodedata.normalize('NFKC',name_ja or '').upper().translate(_KANJI_DIGIT)
        if not all(c.upper() in nm for c in m.group(1)):return '이름에 없는 숫자·글자 꼬리'
    return None
# ---- 지금 빌드
def current(master=None,names=None):
    """빌드 DB의 ID와 지문. {'ids': 종류 → 집합, 'fp': 종류 → ID → 지문, 'edges': 집합, 'other': 종류 → 집합}"""
    m=sqlite3.connect(master or os.path.join(BUILD,'master.sqlite'));n=sqlite3.connect(names or os.path.join(BUILD,'names.sqlite'))
    ids={k:{r[0] for t in ts for r in m.execute(f'select id from {t}')} for k,ts in TABLES.items()}
    # 일본어 이름: 기간·노선 한정 없는 지금 이름. 없으면(분기점 등) 노선 한정 없는 행 중 가장 늦게 끝난 것, 그것도 없으면 아무 일본어 행
    ja={}
    for t,i,txt,li,vf,vt,hi in n.execute("select entity_type,entity_id,text,line_id,valid_from,valid_to,valid_to_hi from name where lang='ja'"):
        rank=(0 if li is None and vf is None and vt is None else 1 if li is None else 2,'' if hi is None else ''.join(chr(0x10ffff-ord(c)) for c in hi),txt)
        if (t,i) not in ja or rank<ja[(t,i)][0]:ja[(t,i)]=(rank,txt)
    pos={r[0]:(r[1],r[2]) for r in m.execute('select node_id,lat,lon from node_position')}
    rl={r[0]:r[1] for r in m.execute('select id,line_id from route')}
    # 이름 규칙(꼬리 숫자·글자)을 볼 이름: 그 개체의 모든 언어 이름. 계통은 소속 노선의 이름도 본다(r_blue_line_line_1 ← 横浜市営地下鉄1号線)
    txt=collections.defaultdict(list)
    for t,i,x in n.execute('select entity_type,entity_id,text from name'):txt[(t,i)].append(x)
    texts={k:{i:' '.join(txt.get((k,i),[])+(txt.get(('line',rl.get(i)),[]) if k=='route' else [])) for i in v} for k,v in ids.items()}
    fp={}
    for k,v in ids.items():
        fp[k]={}
        for i in v:
            d={'name_ja':(ja.get((k,i)) or (None,None))[1]}
            if k=='node':
                la,lo=pos.get(i,(None,None))
                d['lat']=None if la is None else round(la,6);d['lon']=None if lo is None else round(lo,6)
            if k=='route':d['line_id']=rl.get(i)
            fp[k][i]=d
    other={k:{r[0] for r in m.execute(f'select id from {k}')} for k in OTHER}
    return dict(ids=ids,fp=fp,edges=set(other['edge']),other=other,texts=texts)
def edge_insert_rows():
    p=os.path.join(ROOT,'data','overrides','edge_insert.json')
    return [x for x in _json(p)['rows'] if not x.get('merge')]
# ---- edge 번호 범위 (e_000001..e_015464). 잠금 파일을 짧게 한다
def ranges(es):
    ns=sorted(int(e[2:]) for e in es);out=[];i=0
    while i<len(ns):
        j=i
        while j+1<len(ns) and ns[j+1]==ns[j]+1:j+=1
        out.append('e_%06d'%ns[i] if i==j else 'e_%06d..e_%06d'%(ns[i],ns[j]));i=j+1
    return out
def unranges(rs):
    out=set()
    for r in rs:
        a,_,b=r.partition('..');b=b or a
        out|={'e_%06d'%k for k in range(int(a[2:]),int(b[2:])+1)}
    return out
# ---- 대조
def check(lock,cur,rows,ins=()):
    """어긴 것: 갈래 → [내용]. lock: 잠금, cur: current(), rows: redirect 입력 행(redirects.load), ins: 끼우기 행"""
    bad=collections.defaultdict(list)
    alive={i for v in cur['ids'].values() for i in v}
    retired=lock.get('retired',{})
    pending={x['old'] for x in rows}
    # ① 삭제 금지
    for k,v in lock['ids'].items():
        for i in sorted(set(v)-cur['ids'].get(k,set())):
            bad['잠금의 ID가 사라짐(삭제 금지: redirect·split·묘비를 data/source/redirects/post_freeze.json에 적고 --lock'+(')' if i in pending else '. redirect 행도 없음)')].append((k,i))
    # ② 재사용 금지
    bad['은퇴한 ID가 다시 나옴(재사용 금지)']+=[(i,retired[i].get('by')) for i in sorted(set(retired)&alive)]
    bad['은퇴한 edge 번호가 다시 나옴(재사용 금지)']+=sorted(set(lock.get('edge_retired',()))&cur['edges'])
    # ⑥ 잠금에 없는 새 ID·edge·은퇴
    locked={i for v in lock['ids'].values() for i in v}
    bad['잠금에 없는 새 ID(python3 -I tools/check_ids.py --lock)']+=[(k,i) for k,v in sorted(cur['ids'].items()) for i in sorted(v-locked-set(retired))]
    le=unranges(lock.get('edges',()))
    bad['잠금에 없는 새 edge 번호(python3 -I tools/check_ids.py --lock)']+=sorted(cur['edges']-le-set(lock.get('edge_retired',())))
    bad['잠금의 edge가 사라짐(뜻한 것이면 python3 -I tools/check_ids.py --lock이 은퇴로 옮긴다)']+=sorted(le-cur['edges']-set(lock.get('edge_retired',())))
    bad['redirect가 걸렸는데 은퇴 목록에 없는 옛 ID(python3 -I tools/check_ids.py --lock)']+=sorted(i for i in pending if i not in retired and i not in alive)
    # ③ 지문
    for k,v in lock.get('fingerprints',{}).items():
        for i,old in v.items():
            new=cur['fp'].get(k,{}).get(i)
            if new is None:continue
            if k=='node' and old.get('lat') is not None and old.get('lon') is not None:
                if new.get('lat') is None or new.get('lon') is None:bad['노드 좌표가 없어짐(지문, 확인 뒤 --accept)'].append(i)
                elif _dist((old['lat'],old['lon']),(new['lat'],new['lon']))>=MOVE_M:
                    bad['노드 좌표가 1 km 이상 옮겨짐(지문, 확인 뒤 --accept)'].append((i,round(_dist((old['lat'],old['lon']),(new['lat'],new['lon'])))))
            if renamed(old.get('name_ja'),new.get('name_ja')):bad['일본어 이름이 완전히 바뀜(지문, 확인 뒤 --accept)'].append((k,i,old.get('name_ja'),new.get('name_ja')))
            if k=='route' and old.get('line_id') and new.get('line_id')!=old.get('line_id'):bad['계통이 다른 노선으로 옮겨짐(지문, 확인 뒤 --accept)'].append((i,old['line_id'],new.get('line_id')))
    # ④ redirect
    for c,x in redirects.problems(rows,cur['ids']):bad[c].append(x)
    # ⑤ 이름 규칙과 겹침
    own=collections.defaultdict(list)
    for k,v in cur['ids'].items():
        for i in v:
            own[i].append(k)
            r=name_rule(k,i,cur.get('texts',{}).get(k,{}).get(i) or cur['fp'][k].get(i,{}).get('name_ja'))
            if r:bad[r].append((k,i))
    for k,v in cur.get('other',{}).items():
        for i in v:
            own[i].append(k)
            r=name_rule(k,i,None)
            if r:bad[r].append((k,i))
    bad['겹치는 ID']+=[(i,ks) for i,ks in sorted(own.items()) if len(ks)>1]
    # ⑦ 끼운 칸 번호
    li=lock.get('edge_insert',{})
    seen={}
    for x in ins:
        e=x.get('new_edge')
        if e in seen:bad['끼운 칸 번호가 두 행에 적힘'].append(e)
        seen[e]=x
        if e in li and (li[e]['edge'],li[e]['node'])!=(x['edge'],x['node']):bad['끼운 칸 번호가 다른 행으로 옮겨감'].append((e,li[e],x['edge'],x['node']))
        old=[k for k,v in li.items() if (v['edge'],v['node'])==(x['edge'],x['node']) and k!=e]
        if old:bad['같은 끼우기 행의 칸 번호가 바뀜'].append((x['node'],old,e))
        if e not in li:bad['잠금에 없는 끼운 칸 번호(python3 -I tools/check_ids.py --lock)'].append(e)
    return {k:v for k,v in bad.items() if v}
# ---- 잠금 만들기·고치기
def _ret(by,to=None):return {'by':by,'to':list(to or [])}
def make_lock(prev,cur,rows,edition,ins=(),seed_retired=(),seed_edges=()):
    """새 잠금. prev가 없으면 첫 잠금(seed_retired: [(ID, by, to)] 동결 전 은퇴 목록, seed_edges: 동결 전에 없어진 edge 번호). 사라진 ID는 redirect 행이 있어야 은퇴로 옮긴다"""
    by={x['old']:x for x in rows}
    alive={i for v in cur['ids'].values() for i in v}
    if prev is None:
        ids={k:set(v) for k,v in cur['ids'].items()};retired={}
        for i,b,t in seed_retired:
            if i not in alive:retired.setdefault(i,_ret(b,t))
        fps={k:{i:dict(cur['fp'][k][i]) for i in v} for k,v in ids.items()}
        edges=set(cur['edges']);eret=set(seed_edges)-edges
        ei={}
    else:
        ids={k:set(v) for k,v in prev['ids'].items()};retired=dict(prev.get('retired',{}))
        fps={k:{i:dict(d) for i,d in v.items()} for k,v in prev.get('fingerprints',{}).items()}
        gone=[(k,i) for k,v in ids.items() for i in sorted(v-cur['ids'].get(k,set()))]
        miss=[(k,i) for k,i in gone if i not in by]
        if miss:raise SystemExit(f'잠금의 ID가 사라졌는데 redirect 행이 없습니다(data/source/redirects/post_freeze.json에 redirect·split·tombstone을 적을 것): {miss[:20]}')
        for k,i in gone:
            ids[k].discard(i);fps.get(k,{}).pop(i,None)
        pe=unranges(prev.get('edges',()));eret=set(prev.get('edge_retired',()))|(pe-cur['edges'])
        edges=set(cur['edges'])
        ei=dict(prev.get('edge_insert',{}))
        for k,v in cur['ids'].items():
            for i in v:
                if i in retired:continue
                if i not in ids.setdefault(k,set()):ids[k].add(i);fps.setdefault(k,{})[i]=dict(cur['fp'][k][i])
                else:
                    # 빈 지문 칸만 채운다(좌표가 새로 생김 등). 바뀐 값은 --accept로만
                    d=fps.setdefault(k,{}).setdefault(i,{})
                    for f,val in cur['fp'][k][i].items():
                        if d.get(f) is None and val is not None:d[f]=val
    for i,x in by.items():
        if i not in alive:retired[i]=_ret('redirect:'+x['mode'],x['new'])
    for x in ins:ei.setdefault(x['new_edge'],{'edge':x['edge'],'node':x['node']})
    return {'설명':LOCK_NOTE,'edition':edition,'ids':{k:sorted(v) for k,v in sorted(ids.items())},'retired':dict(sorted(retired.items())),
            'edges':ranges(edges),'edge_retired':sorted(eret),'edge_insert':dict(sorted(ei.items())),
            'fingerprints':{k:dict(sorted(v.items())) for k,v in sorted(fps.items())}}
def accept(lock,cur,ids):
    """사람이 확인한 지문 변경을 잠금에 반영한다. 잠금에 없거나 지금 빌드에 없는 ID는 멈춘다"""
    for i in ids:
        k=next((k for k,v in lock['ids'].items() if i in v),None)
        if k is None or i not in cur['fp'].get(k,{}):raise SystemExit(f'--accept: {i}는 잠금이나 지금 빌드에 없습니다')
        lock['fingerprints'].setdefault(k,{})[i]=dict(cur['fp'][k][i])
    return lock
LOCK_NOTE=('공개·기록 ID 잠금 (ARCHITECTURE §4.2, §7.3 #1, DESIGN §2.10). 시드 동결 때 data/ids/id_map.json·data/source/redirects로 만들었다. '
           'ids: 종류별 추가 전용 목록(노드·노선·계통·운행 계통·사업자·열람 전용). retired: 은퇴 ID → by(id_map: 동결 전 생성기 은퇴, id_rename:rename·merge: 동결 전 개명·합침, '
           'redirect:redirect·split·tombstone: 동결 뒤 data/source/redirects/post_freeze.json), to(옮겨 간 ID). 은퇴 ID는 다시 쓰지 않는다. '
           'edges: edge 번호(범위로 접음), edge_retired: 은퇴 edge 번호(재사용 금지), edge_insert: 끼운 칸 번호 → 그 행(data/overrides/edge_insert.json new_edge). '
           'fingerprints: 노드 좌표·일본어 이름, 계통의 노선, 노선·운행 계통·사업자·열람 전용의 일본어 이름. 1 km 이동·이름 전면 변경·계통의 노선 변경은 tools/check_ids.py가 막고 사람이 확인하면 --accept. '
           '손으로 고치지 않는다: python3 -I tools/check_ids.py --lock / --accept <ID>')
def dumps(lock):
    """결정론적 JSON. 목록·사전의 항목마다 한 줄"""
    def one(v):return json.dumps(v,ensure_ascii=False,sort_keys=True,separators=(', ',': '))
    o=['{']
    items=list(lock.items())
    for n,(k,v) in enumerate(items):
        end=',' if n<len(items)-1 else ''
        if isinstance(v,dict) and v and all(isinstance(x,(dict,list)) for x in v.values()) and k in ('ids','fingerprints'):
            o.append(f'{json.dumps(k,ensure_ascii=False)}: {{')
            sub=list(v.items())
            for m,(k2,v2) in enumerate(sub):
                e2=',' if m<len(sub)-1 else ''
                if isinstance(v2,list):
                    o.append(f'{json.dumps(k2)}: ['+('' if not v2 else '\n'+',\n'.join(one(x) for x in v2)+'\n')+']'+e2)
                else:
                    o.append(f'{json.dumps(k2)}: {{'+('' if not v2 else '\n'+',\n'.join(f'{json.dumps(a,ensure_ascii=False)}: {one(b)}' for a,b in v2.items())+'\n')+'}'+e2)
            o.append('}'+end)
        elif isinstance(v,dict):
            o.append(f'{json.dumps(k,ensure_ascii=False)}: {{'+('' if not v else '\n'+',\n'.join(f'{json.dumps(a,ensure_ascii=False)}: {one(b)}' for a,b in v.items())+'\n')+'}'+end)
        elif isinstance(v,list):
            o.append(f'{json.dumps(k,ensure_ascii=False)}: ['+('' if not v else '\n'+',\n'.join(one(x) for x in v)+'\n')+']'+end)
        else:o.append(f'{json.dumps(k,ensure_ascii=False)}: {one(v)}'+end)
    o.append('}')
    return '\n'.join(o)+'\n'
def seed_retired():
    """동결 전 은퇴 목록: 생성기 ID 표의 retired와 동결 전 개명·합침의 옛 ID"""
    out=[(i,'id_map',[]) for i in _json(os.path.join(ROOT,'data','ids','id_map.json'))['retired']]
    out+=[(x['old'],'id_rename:'+x['kind'],[x['new']] if x.get('new') else []) for x in _json(redirects.RENAME)['rows']]
    return out
def seed_edges():
    """동결 전에 없어진 edge 번호: 흡수한 손 보정이 뺀 칸(옛 source_patch/edges drop)과 번호 옮김 표(edge_keys.json)에만 남은 번호"""
    hp=os.path.join(ROOT,'data','source','provenance','hand_rows.json')
    out={x['key'] for x in _json(hp)['rows'] if x['module']=='edges' and x['op']=='drop'}
    out|=set(_json(os.path.join(ROOT,'data','overrides','edge_keys.json')))
    return out
def main(a):
    from lib import EDITION
    cur=current();rows=redirects.load();ins=edge_insert_rows()
    prev=_json(LOCK) if os.path.exists(LOCK) else None
    if '--lock' in a:
        lock=make_lock(prev,cur,rows,EDITION,ins,*((seed_retired(),seed_edges()) if prev is None else ((),())))
        open(LOCK,'w',encoding='utf-8').write(dumps(lock))
        print('ID 잠금을 적음:',{k:len(v) for k,v in lock['ids'].items()},'은퇴',len(lock['retired']),'edge 범위',len(lock['edges']),'은퇴 edge',len(lock['edge_retired']),'끼운 칸',len(lock['edge_insert']))
        return 0
    if prev is None:raise SystemExit('data/ids.lock이 없습니다. 시드 동결 때 python3 -I tools/check_ids.py --lock으로 만듭니다')
    if '--accept' in a:
        ids=a[a.index('--accept')+1:]
        if not ids:raise SystemExit('--accept 뒤에 ID를 적습니다')
        open(LOCK,'w',encoding='utf-8').write(dumps(accept(prev,cur,ids)));print('지문을 받아들임:',ids);return 0
    bad=check(prev,cur,rows,ins)
    if bad:
        for k,v in bad.items():print(k,len(v),v[:30])
        raise SystemExit('ID 잠금 검사 실패')
    print('ID 잠금 대조 통과:',{k:len(v) for k,v in prev['ids'].items()},'은퇴',len(prev['retired']),'redirect',len(rows),'은퇴 edge',len(prev['edge_retired']),
          '끼운 칸',len(prev['edge_insert']),'(삭제·재사용·지문·redirect·이름 규칙 오류 0)')
    return 0
if __name__=='__main__':sys.exit(main(sys.argv[1:]))
