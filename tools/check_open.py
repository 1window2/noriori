# -*- coding: utf-8 -*-
"""미해결 목록(docs/research/audit9-open.csv)과 빌드 DB를 맞대 본다 (12회차 2차 동결 독립 점검 1회차 FINDING #1·#2·#4, 2026-12-16).

(1) 1950년 뒤 여러 해 범위: DESIGN §5.4대로 근거로 좁힌 범위가 한 해 안이거나 1950년 전에 끝나면 확정이고, 여러 해에 걸친 범위는 근거를 더 찾을 항목이다.
    DB의 모든 기간 칸(X_lo<>X_hi, X_hi>=1950-01-01, 두 끝의 해가 다름)을 개체별로 모아, 그 개체가 목록 id 칸에 없으면 실패다.
    다른 표에서 옮겨 온 기간(파생 표: 직통·이음, 분모 단위, 칸 속성 등)은 같은 범위 값이 근원 표 어딘가에 있으면 근원 개체의 행이 덮는다.
(2) 목록 id 칸의 개체 ID(n_·e_·l_·r_·a_·s_·hub_·nt_·tc_)는 지금 DB에 있어야 한다.
(3) id 칸에 개체가 있고 db_now에 범위([..])가 적힌 행은 그 범위가 지금도 그 개체(노드면 닿는 칸 포함)의 DB 값에 있어야 한다. 없으면 이미 풀렸거나 값이 바뀐 낡은 행이다.
    「Q 여러 해 범위」 행(id my:<개체>)은 db_now가 지금 DB에서 만든 요약과 같아야 한다.
(4) 사람이 옛 이름이 아니라고 뺀 값(data/overrides/old_names_fix.json의 null)은 DB name 표에 없어야 한다.

python3 -I tools/check_open.py          대조만(실패면 종료 코드 1, 결과 build/check_open.json)
python3 -I tools/check_open.py --write  (1)에 걸린 개체를 「Q 여러 해 범위」 행으로 더하고, Q 행의 db_now를 지금 DB에 맞추고, 여러 해 범위가 사라진 개체의 Q 행을 지운 뒤 대조한다
"""
import sys,os,io,re,csv,json,sqlite3,collections
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from lib import ROOT,BUILD
OPEN=os.path.join(ROOT,'docs','research','audit9-open.csv')
WRITE='--write' in sys.argv
m=sqlite3.connect(f"file:{os.path.join(BUILD,'master.sqlite')}?mode=ro",uri=True)
n=sqlite3.connect(f"file:{os.path.join(BUILD,'names.sqlite')}?mode=ro",uri=True)
FLOOR='1950-01-01'
# 표 → 개체 칸. 표가 새로 생기면 여기에 없어 실패한다(빠뜨리지 않게)
ENT={'line_mark':'line_id','service_mark':'service_id','name':'entity_id','name_route':'entity_id','stop_mark':'node_id','stop_mark_route':'node_id','route_stop':'node_id','route_stop_period':'node_id',
     'route_stop_select':'node_id','route_stop_gap':'node_id','route_stop_carryover':'node_id','junction':'node_id','edge_life':'edge_id','edge_km_period':'edge_id',
     'edge_attr':'edge_id','edge_one_way':'edge_id','season_off':'edge_id','line_period':'line_id','line_gauge':'line_id','line_dup':'node_id','archive_stop':'id',
     'archive_line':'id','archive_node_link':'archive_id','route_link':'route_id','route_link_reverse':'route_id','route_link_carryover':'route_id',
     'route_parallel':'route_id','route_temp_window':'route_id','track_link':'at_node','hub_pair':'hub_id','walk_pair':'node_a','station_split':'node_a','stop_direction':'node_id',
     'service':'id','service_edition':'service_id','denominator_unit':'edge_id','route':'id','closed_section':'line_id','map_marker':'id','node_move':'old_node',
     'bus_section':'line_id','line_hue':'line_id','service_hue':'service_id','line_own_hue':'line_id','station_number':'coalesce(line_id,service_id)',
     'named_train':'id','named_train_edition':'train_id','through_corridor':'id','route_node_alias':'old_node'}   # 역 번호는 노선(계통)째 붙으므로 날짜도 주인 하나로 찾는다
# 다른 표의 기간을 옮겨 적은 파생 표
DERIVED={'route_link','route_link_reverse','route_link_carryover','route_parallel','route_stop_select','route_stop_gap','route_stop_carryover','denominator_unit',
         'edge_attr','closed_section','map_marker','stop_mark','stop_mark_route','name_route','archive_node_link','hub_pair','walk_pair','line_hue','service_hue','line_own_hue','route_node_alias'}
TL={'line_mark':'노선 기호','service_mark':'계통 기호','name':'이름','route_stop':'정차','route_stop_period':'정차 기간','junction':'분기','edge_life':'구간','edge_km_period':'km 기간','line_period':'노선 기간',
    'line_gauge':'궤간','archive_stop':'열람 전용 역','archive_line':'열람 전용 노선','track_link':'선로 연결','stop_direction':'편방향 정차','season_off':'계절 운휴',
    'node_move':'이설','station_split':'나뉜 역','route_node_alias':'나뉜 역의 계통별 대응','service':'계통','service_edition':'계통 판','route_temp_window':'임시 영업','edge_one_way':'한 방향','line_dup':'겹친 노선',
    'bus_section':'대행 버스','route':'계통','route_link':'직통·이음','route_link_reverse':'직통·이음(역방향)','route_link_carryover':'직통·이음(이관)',
    'route_parallel':'병주','route_stop_select':'정차 선택','route_stop_gap':'정차 틈','route_stop_carryover':'정차(이관)','denominator_unit':'분모 단위',
    'edge_attr':'칸 속성','closed_section':'폐지 구간','map_marker':'지도 표식','stop_mark':'정차 표시','stop_mark_route':'정차 표시','name_route':'계통별 이름',
    'archive_node_link':'열람 전용 이음','hub_pair':'환승 짝','walk_pair':'도보환승 짝','line_hue':'노선 색','service_hue':'계통 색','line_own_hue':'노선 전체 색','station_number':'역 번호',
    'named_train':'이름 있는 열차','named_train_edition':'이름 있는 열차 판','through_corridor':'직통 띠'}
CL={'valid_from':'시작','valid_to':'끝','last_service':'마지막 운행','legal_abolition':'법적 폐지','closed_from':'폐지','abolished':'폐지','moved_on':'이설일'}
MY=collections.defaultdict(dict)   # 개체 → {(표, 칸, 값, 이름 글자): 파생인가}
ALLV=collections.defaultdict(set)  # 개체 → 모든 기간 값(낡은 행 판정)
fails=collections.defaultdict(list)
for db in (m,n):
    for (t,) in db.execute("select name from sqlite_master where type='table' order by name"):
        cols=[r[1] for r in db.execute(f'pragma table_info({t})')]
        ps=[c[:-3] for c in cols if c.endswith('_lo') and c[:-3]+'_hi' in cols and c[:-3] in cols]
        if not ps:continue
        if t not in ENT:fails['unmapped_table'].append(t);continue
        tx='text' if t=='name' else 'null'
        lg='lang' if t=='name' else 'null'
        for p in ps:
            for e,v,lo,hi,txt,lang in db.execute(f'select {ENT[t]},{p},{p}_lo,{p}_hi,{tx},{lg} from {t} where {p} is not null'):
                if e is None:continue
                ALLV[e].add(v)
                if lo is not None and hi is not None and lo!=hi and hi>=FLOOR and lo[:4]!=hi[:4]:
                    MY[e][(t,p,v,txt if lang in (None,'ja') else None)]=t in DERIVED
# 노드의 낡은 행 판정에는 그 노드에 닿는 칸의 값도 본다(역별 거리 km 기간은 칸에 적힘)
EDGES_OF=collections.defaultdict(set)
for e,a,b in m.execute('select id,from_node,to_node from edge'):EDGES_OF[a].add(e);EDGES_OF[b].add(e)
def vals(x):
    out=set(ALLV.get(x,()))
    for e in EDGES_OF.get(x,()):out|=ALLV.get(e,set())
    return out
PRIMV=set(v for e,d in MY.items() for (t,p,v,_),der in d.items() if not der)
def needs(e):
    """목록 행이 있어야 하는 개체인가: 근원 표에 여러 해 범위가 있거나, 파생 표의 범위가 근원 표 어디에도 없음"""
    d=MY.get(e)
    if not d:return False
    return any(not der for der in d.values()) or any(v not in PRIMV for (t,p,v,_),der in d.items())
# 지금 DB에 있는 개체 ID
U=set()
for t in ('node','edge','line','route','archive_stop','archive_line','operator','hub','service','named_train','through_corridor'):U|={r[0] for r in m.execute(f'select id from {t}')}
U|={r[0] for r in n.execute('select distinct entity_id from name')}
IDRE=re.compile(r'(?<![A-Za-z0-9_])(?![a-z0-9_]*\.json)(?:hub|nt|tc|[nelras])_[a-z0-9_]+')
def ids_of(s):return IDRE.findall(s or '')
# 요약(Q 행)
JA={(t,i):x for t,i,x in n.execute("select entity_type,entity_id,text from name where lang='ja' and valid_from is null and valid_to is null and line_id is null")}
LNAME={i:JA.get(('line',i),i) for (i,) in m.execute('select id from line')}
RLINE=dict(m.execute('select id,line_id from route'))
CUR_NODE={r[0] for r in m.execute("select node_id from route_stop where valid_to='ongoing'")}
CUR_EDGE={r[0] for r in m.execute("select edge_id from edge_life where valid_to='ongoing'")}
CUR_LINE={r[0] for r in m.execute("select distinct line_id from edge_attr where valid_to='ongoing'")}
CUR_ROUTE={r[0] for r in m.execute("select distinct route_id from route_stop where valid_to='ongoing'")}
CUR_SERVICE={r[0] for r in m.execute("select distinct service_id from service_edition where valid_to='ongoing'")}
CUR_TRAIN={r[0] for t in ('named_train','through_corridor') for r in m.execute(f"select id from {t} where valid_to='ongoing'")}
LANES={r_['id']:r_['ja'] for r_ in json.load(open(os.path.join(ROOT,'data','overrides','through_corridors.json'),encoding='utf-8'))['rows']}   # 직통 띠는 이름 DB에 없다
def label(e):
    if e in LANES:return LANES[e]
    for t in ('node','line','archive','hub','operator','service','named_train'):
        if (t,e) in JA:return JA[(t,e)]
    if e.startswith('e_'):
        r=m.execute('select from_node,to_node from edge where id=?',(e,)).fetchone()
        if r:return f"{JA.get(('node',r[0]),r[0])}–{JA.get(('node',r[1]),r[1])}"
    if e.startswith('r_') and e in RLINE:return LNAME.get(RLINE[e],e)+' 계통'
    if e.startswith('a_'):
        r=n.execute("select text from name where entity_id=? and lang='ja' limit 1",(e,)).fetchone()
        if r:return r[0]
    return e
def lines_of(e):
    if e.startswith('n_'):ls=[RLINE.get(r) for (r,) in m.execute('select distinct route_id from route_stop where node_id=? order by route_id',(e,))]
    elif e.startswith('e_'):ls=[r[0] for r in m.execute('select seed_line from edge where id=?',(e,))]
    elif e.startswith('l_'):ls=[e]
    elif e.startswith('r_'):ls=[RLINE.get(e)]
    elif e.startswith('s_'):ls=[RLINE.get(r) for (r,) in m.execute('select distinct route_id from service_part where service_id=? order by route_id',(e,))]
    elif e.startswith('nt_'):ls=[RLINE.get(r) for (r,) in m.execute('select route_id from named_train_part where train_id=? order by edition,path,seq',(e,))]
    elif e.startswith('tc_'):ls=[RLINE.get(r) for (r,) in m.execute('select route_id from through_corridor_part where corridor_id=? order by seq',(e,))]
    elif e.startswith('a_'):ls=[r[0] for r in m.execute('select line_id from archive_stop where id=? union all select line_id from archive_line where id=?',(e,e))]
    else:ls=[]
    out=[]
    for l in ls:
        if l and LNAME.get(l,l) not in out:out.append(LNAME.get(l,l))
    return '·'.join(out[:3])+(' 외' if len(out)>3 else '')
def scope(e):
    return '현행' if e in CUR_NODE or e in CUR_EDGE or e in CUR_LINE or e in CUR_ROUTE or e in CUR_SERVICE or e in CUR_TRAIN else '옛'
def summary(e):
    seen=[]
    for (t,p,v,txt),der in sorted(MY[e].items(),key=lambda x:(x[1],x[0][0],x[0][1],x[0][2],x[0][3] or '')):
        s=f"{TL.get(t,t)}{' 「'+txt+'」' if txt else ''} {CL.get(p,p)} {v}"
        if t=='name' and not txt:continue   # 같은 범위의 ko·en 이름 행은 ja 행과 겹친다
        if s not in seen:seen.append(s)
    if not seen:   # ja 행 없이 다른 언어 이름에만 있는 범위
        seen=sorted({f"이름 {CL.get(p,p)} {v}" for (t,p,v,_) in MY[e]})
    return '; '.join(seen)
NEED_TXT=('여러 해 범위를 한 해 안으로 좁힐 근거(DESIGN §5.4: 한 해 안이거나 1950년 전에 끝나면 확정, 여러 해 범위는 근거를 더 찾을 항목). '
          '12회차 2차 동결 독립 점검 1회차 FINDING #1(2026-12-16) 전수 대조에서 목록에 없던 개체로 더함(tools/check_open.py). 지금 근거(DB source 칸):')
# 운행 계통의 근거는 DB가 아니라 계통 표(data/overrides/services.json)에 있다
SVC_SRC={r_['id']:[x_ for y_ in r_['editions'] for x_ in (y_.get('src') or [])] for r_ in json.load(open(os.path.join(ROOT,'data','overrides','services.json'),encoding='utf-8'))}
SVC_TXT='여러 해 범위를 한 해 안으로 좁힐 근거: 이 계통이 다니기 시작한 날과 없어진 날. 운행을 확인한 해 앞뒤로 구간 개업·폐지일까지만 좁혀져 있다. 지금 근거(data/overrides/services.json):'
# 역 번호의 근거는 정의(data/overrides/station_number.json)의 src에 있다
NUM_TXT='역 번호를 처음 붙인 날을 한 해 안으로 좁힐 근거: 번호 도입을 알린 회사 글이나 그 앞뒤 판의 노선도. 지금 근거: data/overrides/station_number.json의 이 노선(계통) 줄의 src'
def src_of(e):
    if e.startswith('s_'):
        s=list(dict.fromkeys(SVC_SRC.get(e,())))
        return ' '+' · '.join(s[:4]) if s else ' 없음'
    s=sorted({r[0] for r in n.execute("select distinct source from name where entity_id=? and lang='ja' and (valid_from like '[%' or valid_to like '[%')",(e,)) if r[0]})
    if not s:s=sorted({r[0] for r in m.execute("select source from archive_stop where id=? union select source from archive_line where id=? union select source from junction where node_id=? union select source from track_link where at_node=? union select source from edge_km_period where edge_id=? union select source from line_period where line_id=?",(e,)*6) if r[0]})
    return ' '+' · '.join(s[:4]) if s else ' 없음'
def hint(e):
    ts={t for (t,p,v,_) in MY[e]}
    out=''
    if 'season_off' in ts:out+=' / 계절 운휴 시작·끝은 해마다 정한 공지가 없어 규칙 값(data/overrides/seasons.json)의 범위다: 연도별 운휴 공지로 좁힌다'
    if ts and ts<=DERIVED:out+=' / 파생 표의 기간(다른 표에서 옮겨 온 값)인데 근원 행이 목록에 없다: 근원 행(분기·선로 연결·구간)을 찾아 좁힌다'
    return out
def qrow(e):
    return {'bundle':'Q 여러 해 범위','scope':scope(e),'id':'my:'+e,'target':f'{label(e)} 날짜 범위','line':lines_of(e),'db_now':summary(e),'candidate':'',
            'need':NUM_TXT+hint(e) if {t for (t,p,v,_),der in MY[e].items() if not der}<={'station_number','line_mark','service_mark'} and any(k_[0]=='station_number' for k_ in MY[e]) else (SVC_TXT if e.startswith('s_') else NEED_TXT)+src_of(e)+hint(e)}
# 목록 읽기
raw=open(OPEN,encoding='utf-8-sig',newline='').read()
R=list(csv.DictReader(io.StringIO(raw)))
HEAD=list(R[0].keys()) if R else ['bundle','scope','id','target','line','db_now','candidate','need']
if WRITE:
    keep=[]
    for r in R:
        if r['id'].startswith('my:'):
            e=r['id'][3:]
            if not needs(e):continue
            r['db_now']=summary(e)
        keep.append(r)
    R=keep
    reg={x for r in R for x in ids_of(r['id'])}
    add=[qrow(e) for e in sorted(MY) if needs(e) and e not in reg]
    R+=add
    o=io.StringIO();w=csv.DictWriter(o,fieldnames=HEAD,lineterminator='\n');w.writeheader();w.writerows(R)
    open(OPEN,'w',encoding='utf-8-sig',newline='').write(o.getvalue())
    print(f'Q 여러 해 범위 행: 더함 {len(add)}')
REG={x for r in R for x in ids_of(r['id'])}
# (1) 등재
for e in sorted(MY):
    if needs(e) and e not in REG:fails['multiyear_unregistered'].append(f'{e} {summary(e)[:160]}')
# (2) 없는 ID, (3) 낡은 행
RNG=re.compile(r'\[[0-9X-]*\.\.[0-9X-]*\]')
# target 칸의 칸 번호 범위(e_013941~e_013944)는 그 사이 번호를 모두 가리킨다
IDRANGE=re.compile(r'(?<![A-Za-z0-9_])([en])_(\d{6})~(?:[en]_)?(\d{6})')
def target_ids(s):
    out=set(ids_of(s))
    for p_,a_,b_ in IDRANGE.findall(s or ''):
        if int(b_)-int(a_)<=200:out|={f'{p_}_{k:06d}' for k in range(int(a_),int(b_)+1)}
    return out
EDGE_LABEL=re.compile(r'(?<![A-Za-z0-9_])(e_\d{6}) ([^\s–~,"\[\]]+)–([^\s–~,"\[\]]+)')
EDGE_ENDS={r[0]:(r[1],r[2]) for r in m.execute('select id,from_node,to_node from edge')}
NODE_JA=collections.defaultdict(set)
def _bare_nm(s):return re.sub(r'[（(].*$','',re.sub(r'[（(][^）)]*[）)]','',s or '')).strip()   # 닫히지 않은 괄호 꼬리(「荻窪(옛, 남쪽 출구)」의 「荻窪(옛」)도 뗀다
for i_,t_ in n.execute("select entity_id,text from name where entity_type='node' and lang='ja'"):NODE_JA[i_].add(_bare_nm(t_))
def nm_ok(s,node):return _bare_nm(s) in NODE_JA.get(node,())
for i,r in enumerate(R,2):
    ids=ids_of(r['id'])
    for x in ids:
        if x not in U:fails['open_id_missing'].append(f"{i}행 {r['id'][:60]}: {x}")
    if r['id'].startswith('my:'):
        e=r['id'][3:]
        if not needs(e):fails['open_stale'].append(f"{i}행 {r['id']}: 여러 해 범위가 없어짐(풀린 행)")
        elif r['db_now']!=summary(e):fails['open_stale'].append(f"{i}행 {r['id']}: db_now가 지금 DB와 다름 → {summary(e)[:160]}")
        continue
    # id 칸에 개체가 없는 행(DB-18-tsukiji 꼴)은 target 칸이 가리키는 개체(e_013941~e_013944 같은 번호 범위 포함)로 (2)·(3)을 본다.
    # 전에는 이런 행을 건너뛰어 이미 풀린 범위·밀린 칸 번호가 남았다 (12회차 2차 동결 독립 감사 1회차 F2, 2026-12-16)
    if not ids:
        ids=target_ids(r['target'])
        for x in ids:
            if x not in U:fails['open_id_missing'].append(f"{i}행 {r['id'][:60]}: target {x}")
    if not ids:continue
    for g in RNG.findall(r['db_now']):
        if not any(g in v for x in ids for v in vals(x)):fails['open_stale'].append(f"{i}행 {r['id'][:60]}: db_now {g}가 지금 DB에 없음(풀렸거나 값이 바뀜)")
    # target 칸의 「e_번호 앞역–뒤역」은 그 칸의 두 끝 노드 이름이어야 한다. 칸 번호는 노선이 늘면 밀려 다른 칸을 가리킨다(鏡島 e_012078, 札木 e_009422)
    for e,a_,b_ in EDGE_LABEL.findall(r['target']):
        x_=EDGE_ENDS.get(e)
        if x_ and not ((nm_ok(a_,x_[0]) and nm_ok(b_,x_[1])) or (nm_ok(a_,x_[1]) and nm_ok(b_,x_[0]))):
            fails['open_edge_label'].append(f"{i}행 {r['id'][:60]}: {e} {a_}–{b_} ≠ 지금 칸 {label(e)}")
# (4) old_names_fix null
ONF=json.load(open(os.path.join(ROOT,'data','overrides','old_names_fix.json'),encoding='utf-8'))
for k,v in ONF.items():
    if v is None and '|' in k:
        e,t=k.split('|',1)
        if n.execute('select 1 from name where entity_id=? and text=?',(e,t)).fetchone():fails['old_names_fix_revived'].append(k)
nmy=sum(1 for e in MY if needs(e))
out=dict(multiyear_entities=nmy,registered=sum(1 for e in MY if needs(e) and e in REG),rows=len(R),fails={k:v for k,v in fails.items()})
json.dump(out,open(os.path.join(BUILD,'check_open.json'),'w',encoding='utf-8'),ensure_ascii=False,indent=1)
for k,v in fails.items():
    print(k,len(v))
    for x in v[:20]:print('  ',x)
print(f"미해결 목록 대조: 여러 해 범위 개체 {nmy}(등재 {out['registered']}), 목록 {len(R)}행, 실패 {sum(len(v) for v in fails.values())}건")
sys.exit(1 if fails else 0)
