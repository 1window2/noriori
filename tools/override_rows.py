# -*- coding: utf-8 -*-
# 보정 파일(data/overrides/*.json)의 행 열거와 행 근거 자리. 검사(tools/check_override_keys.py)·전수 점검·근거 되찾기 도구가 같은 행 열쇠를 쓰게
# 한 곳에 둔다 (10회차 AP-3. 전에는 행 열쇠를 만드는 코드가 검사 도구 안에만 있어 다른 도구는 행을 다르게 셌다).
#
# 갈래 (data/README.md 「보정 행의 근거 자리」, DESIGN §2.10)
#   (가) 사실 보정: 행마다 근거가 있어야 한다. 자리는 행 안 칸(why·source·note…)·값이 곧 사유·형제 파일(kana.json ← kana_evidence.json)·
#        곁 파일 data/overrides/provenance/<파일 이름>(행 열쇠 → 근거 글. 값이 글자열·목록이라 칸을 둘 수 없는 파일)
#   (나) 규칙·추정·번역으로 만든 표: 파일 머리(`설명`·`_`)나 data/README.md 「머리 설명」 표에 만든 규칙·도구·기준 문서
#   (다) 설정·열쇠: 근거가 필요 없다
#
# 곁 근거의 값 지문 (10회차 AP-2): 곁 파일은 열쇠만으로 행에 붙어, 값이 바뀌어도 열쇠가 같으면 옛 근거 글이 남았다. provenance/_stamps.json에
# 곁 근거를 적을 때의 행 값 지문을 두고, 지금 값의 지문과 다르면 검사가 멈춘다(근거를 다시 확인하라는 뜻).
#   python3 -I tools/override_rows.py --stamp                    새 곁 행의 지문을 적고, 곁 행이 없어진 지문을 지운다. 값이 바뀐 행은 건드리지 않고 알린다
#   python3 -I tools/override_rows.py --stamp --accept <파일> [열쇠…]   값이 바뀐 행의 근거를 다시 확인했다는 뜻으로 그 지문을 새 값으로(열쇠를 안 적으면 그 파일 전부)
#   python3 -I tools/override_rows.py --unify                    파일 안 곁 사전(`_근거`·`_근거_*`)의 근거를 곁 파일로 옮긴다(근거 자리 하나로, AP-7). 값은 건드리지 않는다
#   python3 -I tools/override_rows.py --list <파일>              행 열쇠와 근거 유무를 찍는다
import json,os,re,sys,glob,hashlib,collections
ROOT=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..')
OVD=os.path.join(ROOT,'data','overrides')
PD=os.path.join(OVD,'provenance')
STAMPS=os.path.join(PD,'_stamps.json')
def ov(f):return json.load(open(os.path.join(OVD,f),encoding='utf-8'))
def names():return sorted(os.path.basename(f) for f in glob.glob(os.path.join(OVD,'*.json')))
EVK=re.compile(r'(why|src|source|note|evidence|basis|reason|^ref$|^url$|근거|^table$|^title$|^revid$|^normal$|^by$)')
HEAD=('설명','_','_doc','_comment')
# hand_tables.json에서 행 근거를 보는 표(날짜 표). 그 밖의 사실 표는 근거를 되찾은 뒤 여기에 더한다
DATE_T=('LEGAL','STOPCLOSE','LINEOPEN','BRTDAY','LAST','SVC','OPENFIX','OPHIST','ARCH_CLOSE')
def ev(x):
    """dict 행 안 근거 칸(이름에 why·source·note 등이 든 칸)의 글. 없으면 None"""
    if not isinstance(x,dict):return None
    t=[v if isinstance(v,str) else json.dumps(v,ensure_ascii=False) for k,v in x.items() if EVK.search(k) and v not in (None,'',[],{})]
    return ' '.join(t) if t else None
def inline(d):
    """파일 안 곁 사전(_근거, _근거_*)을 하나로. 같은 열쇠가 여러 사전에 있으면 뒤 사전의 글"""
    s={}
    if isinstance(d,dict):
        for k,v in d.items():
            if k.startswith('_근거') and isinstance(v,dict):s.update(v)
    return s
def _self(v,n):return v if isinstance(v,str) and len(v)>=n else None
def _lkey(x,ks):return '|'.join(str(x.get(a)) for a in ks if x.get(a) is not None) if isinstance(x,dict) else json.dumps(x,ensure_ascii=False)[:80]
# ---- 행 열거: (행 열쇠, 행 값, 근거 글 또는 None). 근거는 행 안 칸·파일 안 곁 사전·값이 곧 사유·형제 파일까지만 본다(곁 파일은 rows()가 얹는다)
def _r_dict(d,self_n=0,sib=None):
    s=inline(d)
    for k,v in d.items():
        if k in HEAD or k.startswith('_근거'):continue
        yield k,v,ev(v) or s.get(k) or (_self(v,self_n) if self_n else None) or ((sib.get(k) or {}).get('source') if sib else None)
def _r_sections(d,selfsec=(),only=None):
    for s,v in d.items():
        if s in HEAD or (only and s not in only):continue
        if isinstance(v,dict):
            for k,x in v.items():
                e=ev(x) or (_self(x,6) if s in selfsec else None)
                if not e and isinstance(x,list):e=' '.join(filter(None,(ev(y) for y in x))) or None
                yield s+'/'+k,x,e
        elif isinstance(v,list):
            for x in v:yield s+'/'+_lkey(x,('line','route','a','b','node')),x,ev(x)
        else:yield s,v,None
def _r_archive_fix(d):
    for k,v in d.items():
        if k=='_add':
            for x in v:yield '_add/'+x.get('name','?')+'|'+str(x.get('line')),x,ev(x)
        elif k=='_noyear':
            for kk,x in v.items():yield '_noyear/'+kk,x,ev(x) or _self(x,9)
        else:yield k,v,ev(v)
def _r_hand_tables(d):
    for t,v in d['tables'].items():
        if t not in DATE_T:continue
        vals=v.get('값')
        for k,x in (vals.items() if isinstance(vals,dict) else [(_lkey(x,('line','a','b','other','other_route','route','at','node','from','to')),x) for x in vals]):
            e=ev(x)
            if not e and isinstance(x,list):e=' '.join(y for y in x if isinstance(y,str) and len(y)>=12 and re.search(r'[가-힣]|http|rev\d|oldid',y)) or None
            yield t+'/'+k,x,e
def _r_renames_hand(d):
    s=inline(d)
    for n,v in d.items():
        if n.startswith('_'):continue
        for r in v:
            k=n+'|'+r[0];k2=k+('|'+r[3] if len(r)>3 else '')
            yield k2,r,s.get(k2) or s.get(k) or s.get(n)
def _r_stop_dates(d):
    s=inline(d)
    for k,v in d.items():
        if not k.startswith('_'):yield k,v,s.get(k) or ev(v)
def _r_extend(d):
    for k,v in d.items():
        for i,x in enumerate(v if isinstance(v,list) else [v]):yield k+('#%d'%i if isinstance(v,list) else ''),x,ev(x)
def _kana(d):
    ke=ov('kana_evidence.json')
    return _r_dict(d,sib={k:v for k,v in ke.items() if v.get('kana')==d.get(k)})
def _src(s):
    return ' '.join(str(s[k]) for k in ('url','doc','quote','finding') if s.get(k)) or None if s else None
ROWS={
 'stop_dates.json':_r_stop_dates,'renames_hand.json':_r_renames_hand,'old_names_fix.json':_r_stop_dates,
 'edge_dates.json':_r_dict,'lines_kana.json':_r_dict,'old_names.json':_r_dict,'node_fix.json':_r_dict,
 'kana.json':_kana,
 'removed.json':lambda d:_r_dict(d,self_n=8),
 'suspended.json':lambda d:((x['line']+'|'+x['edges'][0]+'|'+x['from'],x,x.get('why')) for x in d['rows']),
 'hub_pairs.json':lambda d:(('|'.join(x[:2]),x,x[2] if len(x)>2 and isinstance(x[2],str) else None) for x in d),
 'extend.json':_r_extend,
 'en_official.json':lambda d:[('rows/'+k,v,ev(v)) for k,v in d['rows'].items()]+[('aliases/'+k,v,None) for k,v in d['aliases'].items()],
 'km_era.json':lambda d:(('|'.join((x['route'],x['a'],x['b'])),x,None) for x in d),
 'km_era_hand.json':lambda d:(('|'.join((x['route'],x['a'],x['b'])),x,_self(x.get('table'),61)) for x in d),
 'wiki_insert.json':lambda d:((x['family']+'|'+x['line']+'|'+x['name'],x,ev(x)) for x in d),
 'archive_fix.json':_r_archive_fix,
 'archive_lines.json':lambda d:_r_sections(d,selfsec=('exclude','drop_stop')),
 'missing_reviewed.json':_r_sections,'en_fix.json':_r_sections,'invariant_exceptions.json':_r_sections,
 'hand_tables.json':_r_hand_tables,
 'archive_node.json':lambda d:((k,v,ev(v)) for k,v in d['rows'].items()),
 'same_stop_confirmed.json':lambda d:((k,v,_self(v,21)) for k,v in d['rows'].items()),
 'n05_fix.json':lambda d:(('lines/'+k,v,ev(v)) for k,v in d['lines'].items()),
 'split_period.json':lambda d:((x['a']+'|'+x['b'],x,ev(x)) for x in d),
 'services.json':lambda d:((s['id']+'/'+str(e.get('from')),e,ev(e)) for s in d for e in s['editions']),
 # 노선 기호 행: 근거는 값 있는 칸의 *_src(code_src·no_code_src·shape_src·badge_src). 칸별 근거 검사는 tools/colors.py(컴파일·감사 K251)
 'line_mark.json':lambda d:(('|'.join(str(x.get(k) or '') for k in ('line','route','from','to','valid_from')),x,' '.join(x[k] for k in ('code_src','no_code_src','pictogram_src','shape_src','badge_src') if x.get(k)) or None) for x in d['rows']),
 # 역 번호: 근거는 행의 src. 번호 없음·받지 않은 번호의 표는 까닭과 src, 차례·빈 번호·경계·같은 번호의 표는 까닭(감사 K281~K287이 다시 셈함)
 'station_number.json':lambda d:[('|'.join(str(x.get(k) or '') for k in ('node','line','service','text','platform','valid_from')),x,x.get('src')) for x in d['rows']]
   +[(k_+'/'+'|'.join(str(x.get(k) or '') for k in ('line','service','operator','symbol','node','text','ords'))+'|'+','.join(x.get('nodes') or x.get('codes') or x.get('at') or x.get('texts') or ()),x,' '.join(x[k] for k in ('why','src') if x.get(k)) or None) for k_ in ('unnumbered','rejected','turns','gaps','boundary','same_code') for x in d[k_]],
 # 색 사실·구간 이름·회사 색: 근거는 행의 src. 칸 검사는 tools/colors.py color_problems
 'color_facts.json':lambda d:(('|'.join(str(x.get(k) or '') for k in ('line','service','name','route','from','to','about','who','color','valid_from','valid_to')),x,x.get('src')) for k_ in ('rows','names') for x in d[k_]),
 'company_colors.json':lambda d:(('|'.join(str(x.get(k) or '') for k in ('operator','valid_from')),x,x.get('src') or x.get('why')) for k_ in ('rows','not_found') for x in d[k_]),
 # 회사의 노선 목록: 근거는 목록의 주소이고, 읽지 못했으면 그 까닭(docs/rules/service-name.md)
 'operator_lists.json':lambda d:((x['operator'],x,' '.join([z['src'] for z in x['lists']]+list(x.get('unprinted') or ()))or x.get('unread')) for x in d['rows']),
 # 노선 기호 그림: 근거는 행의 src(규칙 tools/emblems.py)
 'emblems.json':lambda d:((x['id'],x,x.get('src')) for x in d['rows']),
 # 이름 있는 열차·직통 운행 띠: 이름 줄은 name_src, 경로 줄은 판의 시작일과 판 안 차례의 src. 띠는 src 목록(칸 검사는 tools/compile/c5_train.py)
 'named_trains.json':lambda d:[(t['id'],{k:v for k,v in t.items() if k!='editions'},_src(t['name_src'])) for t in d['rows']]
   +[(f"{t['id']}/{e.get('from')}/{i}",p,_src(p.get('src'))) for t in d['rows'] for e in t['editions'] for i,p in enumerate(e['paths'])],
 'through_corridors.json':lambda d:((x['id'],x,' '.join(filter(None,map(_src,x['src']))) or None) for x in d['rows']),
 # 공용 선로 표: 노선 쌍과 칸 쌍, 근거는 행의 why
 # 지도 선형: 공식 자료에서 뽑은 자리는 파일 머리의 출처가 근거, 옮긴 OSM 끝은 옮겨 간 칸, 남은 결함은 까닭과 할 일 이름이 근거
 'n02_station.json':lambda d:((l,x,d['설명']) for l,x in d['lines'].items()),
 'osm_moved_end.json':lambda d:((x['edge']+'|'+x['end'],x,x.get('onto')) for x in d['rows']),
 'geometry_open.json':lambda d:(('|'.join(str(x.get(k) or '') for k in ('node','edge_key','line'))+'|'+'+'.join(x['checks']),x,(x.get('reason') or '')+' '+x['todo'] if x.get('reason') else None) for x in d['rows']),
 # 역 점에 맞추지 못한 칸 끝과 떨어진 채 이어 타는 두 칸: 근거는 행의 reason
 'seat_limits.json':lambda d:((k_+'/'+'|'.join((x['node'],*(x.get('edges') or [x['edge']]))),x,x.get('reason')) for k_ in ('end_at_dot','ride_gap') for x in d[k_]),
 # 사업자 km가 대조표와 다른 까닭: 근거는 행의 why
 'km_table_diff.json':lambda d:((x['operator'],x,x.get('why')) for x in d['rows']),
 'n02_alias.json':lambda d:((x['line'],x,x.get('why')) for x in d['rows']),
 'shared_track.json':lambda d:((k_+'/'+'|'.join(x[k_]),x,x.get('why')) for k_ in ('lines','edges') for x in d[k_]),
 'renames_n05.json':lambda d:((n+'|'+r[0],r,str(r[3]) if len(r)>3 and str(r[3]).startswith('E') else None) for n,v in d.items() if not n.startswith('_') for r in v),
}
# 그 밖의 (가): 행이 사전·목록 꼴이고 근거 칸이 다 차 있는 파일. 일반 규칙(사전 행은 근거 칸, 목록 행은 근거 글)으로 본다
_EV2=('why','source','src','note','evidence','reason','basis','sources','ref','설명','근거','url','title','from_source','km_source','name_source','date_source')
def _r_generic(d):
    def rows(d):
        if isinstance(d,list):
            for i,x in enumerate(d):yield str(i),x
        elif isinstance(d,dict):
            if isinstance(d.get('rows'),(list,dict)):
                yield from rows(d['rows'])
                for k,v in d.items():
                    if k not in('rows','설명','_') and isinstance(v,(list,dict)):
                        for kk,x in rows(v):yield k+'/'+kk,x
            else:
                for k,v in d.items():
                    if k not in HEAD:yield k,v
    for k,x in rows(d):
        if isinstance(x,dict):yield k,x,' '.join(str(x[c]) for c in _EV2 if x.get(c) not in (None,'',[],{})) or None
        elif isinstance(x,list):
            s=json.dumps(x,ensure_ascii=False);yield k,x,s if re.search(r'http|wikipedia|위키|官報|근거|결정|확인|조사|N05|NDL|공식|rev\d|oldid|회차|사용자|\d{4}-\d\d-\d\d\)',s) else None
        else:yield k,x,None
GEN=('badge_policy.json','bus_through.json','company_short_names.json','closed_geometry.json','edge_insert.json','edge_pref.json','edge_type.json','en_jawiki.json','en_prefix_split.json','freight_hidden.json','geometry_exceptions.json','hub_join.json','hub_not.json','hub_official.json','hub_split.json','junction_side.json','kana_evidence.json','kana_fix.json','km_confirmed.json','km_era_period.json','km_fix.json','line_gauge.json','line_history.json','map_join.json','moved.json','node_identity.json','node_split.json','noritsubushi_map.json','official_lines.json','old_hand.json','old_history.json','old_names_kana.json','one_way.json','osm_manual.json','parallel_runs.json','seasons.json','service_aliases.json','service_audit_ok.json','stop_direction.json','stop_status.json','stop_suspended.json','track_branch.json','tram_systems.json','walk_pair.json','wiki_insert_moves.json','wiki_insert_reviewed.json','wiki_insert_stations.json')
# (나) 규칙·추정·번역 표, (다) 설정·열쇠
NA=('kana_est.json','lines_ja.json','lines_en.json','lines_ko.json','operators_ko.json','names_ko.json','line_fix.json','kanji_readings.json','source_revisions.json','wikidata_labels.json')
DA=('as_of.json','edge_keys.json')
def kind(name):
    """'fact'(가)·'table'(나)·'config'(다)·None(갈래가 정해지지 않음)"""
    return 'config' if name in DA else 'table' if name in NA else 'fact' if name in ROWS or name in GEN else None
def rows(name,d=None):
    """(가) 파일의 행 [(행 열쇠, 행 값, 행 안·파일 안·형제 근거 또는 None)]. (나) 파일은 사전의 열쇠마다 (열쇠, 값, None). 곁 파일 근거는 side()로 따로 본다"""
    d=ov(name) if d is None else d;k=kind(name)
    if k=='fact':return list((ROWS.get(name) or _r_generic)(d))
    if k=='table':return [(a,b,None) for a,b in d.items()] if isinstance(d,dict) else []
    return []
def side(name):
    """곁 파일 provenance/<파일>의 행 열쇠 → 근거 글 (머리 `_`는 뺀다)"""
    p=os.path.join(PD,name)
    return {k:v for k,v in json.load(open(p,encoding='utf-8')).items() if k!='_'} if os.path.exists(p) else {}
# ---- 값 지문
_ENO=re.compile(r'(?<![A-Za-z0-9_])e_\d{6}(?!\d)')
def fp(values):
    """행 값(같은 열쇠의 행이 여럿이면 모두)의 지문. 글자·차례가 같으면 같다. 구간 번호(e_ + 숫자 6자리)는 생성 때마다 다시 매겨질 수 있어
    (tools/remap_edges.py가 보정 폴더 전체에서 옮겨 적는다) 지문에서는 한 글자로 본다"""
    return hashlib.sha256(_ENO.sub('e_#',json.dumps(sorted(json.dumps(v,ensure_ascii=False,sort_keys=True) for v in values),ensure_ascii=False)).encode('utf-8')).hexdigest()[:10]
def fps(name,d=None):
    """행 열쇠 → 지금 값의 지문"""
    by=collections.defaultdict(list)
    for k,v,_ in rows(name,d):by[k].append(v)
    return {k:fp(v) for k,v in by.items()}
def load_stamps():
    return json.load(open(STAMPS,encoding='utf-8')) if os.path.exists(STAMPS) else {}
def stamp_state(name,st=None):
    """곁 근거와 값 지문의 어긋남: (지문 없는 곁 행, 값이 바뀐 곁 행, 곁 행이 없는 지문)"""
    st=(load_stamps() if st is None else st).get(name,{});sd=side(name);now=fps(name) if sd else {}
    return (sorted(k for k in sd if k in now and k not in st),sorted(k for k in sd if k in now and k in st and st[k]!=now[k]),sorted(k for k in st if k not in sd))
def _dump(path,d):
    """보정 폴더의 다른 파일과 같은 꼴(indent=0: 행마다 한 줄)로 쓴다. 바뀐 행만 diff로 보인다"""
    with open(path+'.tmp','w',encoding='utf-8') as o:json.dump(d,o,ensure_ascii=False,indent=0);o.write('\n')
    os.replace(path+'.tmp',path)
_SHEAD='곁 근거(provenance/<파일>)를 적을 때의 행 값 지문(파일 → 행 열쇠 → 지문). 값이 바뀌면 검사가 멈춘다. tools/override_rows.py --stamp가 적는다. inline_ok가 false면 파일 안 _근거 사전을 받지 않는다(--unify 뒤)'
def write_stamps(st):
    st.pop('_',None);io=st.pop('inline_ok',True)
    _dump(STAMPS,dict({'_':_SHEAD,'inline_ok':io},**{k:dict(sorted(v.items())) for k,v in sorted(st.items()) if v}))
def do_stamp(accept=None,keys=()):
    st=load_stamps();st.pop('_',None);n_new=n_gone=n_acc=0;left=[]
    for name in names():
        if kind(name) not in ('fact','table'):continue
        miss,chg,stale=stamp_state(name,st)
        if not (miss or chg or stale):continue
        now=fps(name);cur=st.setdefault(name,{})
        for k in miss:cur[k]=now[k];n_new+=1
        for k in stale:del cur[k];n_gone+=1
        for k in chg:
            if accept==name and (not keys or k in keys):cur[k]=now[k];n_acc+=1
            else:left.append((name,k))
    write_stamps(st)
    print(f'값 지문: 새로 적음 {n_new}, 곁 행이 없어 지움 {n_gone}, 다시 확인해 고침 {n_acc}, 값이 바뀐 채 남음 {len(left)}')
    for x in left[:40]:print('  값이 바뀐 행(근거를 다시 확인: 맞으면 --stamp --accept <파일> [열쇠])',*x)
    return 1 if left else 0
COARSE=('renames_hand.json',)
def do_unify():
    """파일 안 곁 사전(_근거·_근거_*)의 근거를 곁 파일로 옮긴다. 행에 붙는 근거는 그 행 열쇠로(성긴 열쇠는 맞는 행마다 풀어서), 맞는 행이 없는 글은
    docs/research/override-evidence-archive.json에 남긴다(출처 보존). 보정 파일은 곁 사전만 빠지고 나머지 글자는 그대로다"""
    st=load_stamps();st.pop('_',None);moved=orphan=0;arch_p=os.path.join(ROOT,'docs','research','override-evidence-archive.json')
    arch=json.load(open(arch_p,encoding='utf-8')) if os.path.exists(arch_p) else {}
    for name in names():
        if kind(name)!='fact':continue
        p=os.path.join(OVD,name);raw=open(p,encoding='utf-8').read();d=json.loads(raw)
        blocks=[k for k,v in d.items() if k.startswith('_근거') and isinstance(v,dict)] if isinstance(d,dict) else []
        if not blocks:continue
        d0={k:v for k,v in d.items() if k not in blocks}
        with_in={k:e for k,_,e in rows(name,d)}
        sd=side(name);used=set();add={}
        allin=collections.defaultdict(list)
        for b in blocks:
            for k,t in d[b].items():allin[k].append(t)
        for k in with_in:
            # 그 행 열쇠의 글을 옮긴다. renames_hand는 성긴 열쇠(역|옛 이름, 역)로도 적으므로 촘촘한 것부터 맞는 열쇠의 글을 모두 모아 맞는 행마다 푼다.
            # 읽을 때(_r_renames_hand)는 가장 촘촘한 글 하나만 보아, 역 단위 글이 행 단위 글에 가려 맞는 행 없는 글로 떨어지던 것을 함께 옮긴다
            cand=[k]+(['|'.join(k.split('|')[:i]) for i in range(len(k.split('|'))-1,0,-1)] if name in COARSE else [])
            cs=[c for c in cand if c in allin]
            if not cs:continue
            txt=' / '.join(dict.fromkeys(t for c in cs for t in allin[c]))
            used.update(cs);add[k]=txt if k not in sd else sd[k]+' / '+txt
        left={k:v for k,v in allin.items() if k not in used}
        if left:arch.setdefault(name,{}).update({k:' / '.join(dict.fromkeys(v)) for k,v in left.items()});orphan+=len(left)
        hp=os.path.join(PD,name)
        head=json.load(open(hp,encoding='utf-8')).get('_') if os.path.exists(hp) else f'{name}의 행 근거(행 열쇠 → 근거 글). 컴파일·생성은 이 폴더를 읽지 않는다'
        _dump(hp,dict({'_':head},**dict(sd,**add)));moved+=len(add)
        # 보정 파일에서 곁 사전만 뺀다. 파일의 줄 꼴은 다시 적지 않고 원문에서 그 열쇠의 토막만 잘라낸다
        out=raw
        for b in blocks:
            i=out.index(json.dumps(b,ensure_ascii=False)+':');dec=json.JSONDecoder();j=out.index(':',i)+1
            while out[j] in ' \n\t':j+=1
            _,end=dec.raw_decode(out,j)
            # 앞뒤 쉼표 하나와 줄바꿈을 함께 지운다
            a=i
            while out[a-1] in ' \t':a-=1
            if out[end:end+1]==',':
                end+=1
                while out[end:end+1] in (' ','\t'):end+=1
                if out[end:end+1]=='\n':end+=1
            else:
                while out[a-1] in ' \n\t':a-=1
                if out[a-1]==',':a-=1
            out=out[:a]+out[end:]
        assert json.loads(out)==d0,name
        open(p,'w',encoding='utf-8').write(out)
    if arch:
        os.makedirs(os.path.dirname(arch_p),exist_ok=True)
        json.dump(dict({'_':'보정 파일 안 곁 사전(_근거)에 있었으나 맞는 행이 없던 근거 글(파일 → 열쇠 → 글). 행을 되살릴 때 참고한다'},**{k:v for k,v in arch.items() if k!='_'}),open(arch_p,'w',encoding='utf-8'),ensure_ascii=False,indent=1)
    st['inline_ok']=False;write_stamps(st)
    print(f'곁 파일로 옮긴 근거 {moved}행, 맞는 행이 없어 docs/research/override-evidence-archive.json에 남긴 글 {orphan}')
    return do_stamp()
if __name__=='__main__':
    a=sys.argv[1:]
    if '--unify' in a:sys.exit(do_unify())
    if '--stamp' in a:
        acc=a[a.index('--accept')+1:] if '--accept' in a else []
        sys.exit(do_stamp(acc[0] if acc else None,set(acc[1:])))
    if '--list' in a:
        name=a[a.index('--list')+1];sd=side(name)
        for k,v,e in rows(name):print(k,'\t','행·파일 안' if e else '곁 파일' if k in sd else '근거 없음')
        sys.exit(0)
    print(open(__file__,encoding='utf-8').read().split('\nimport')[0])
