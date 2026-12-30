# -*- coding: utf-8 -*-
# 회귀 대조: 전수 대조 지적 사례표(cases.json)를 빌드 결과와 맞춰 아직 남은 사례를 센다 (2회차 종합 K34)
# 쓰는 법: python3 -I tools/dev/regression/run.py [build 폴더]. 검사 사례는 build/audit.json·audit_ext.json을 읽으므로 감사 도구 뒤에 돌린다
# 결과: build/regression.json. 마지막 줄이 합계다. NORIORI_AUDIT_STRICT=1이면 남은 사례가 하나라도 있을 때 실패한다
import sys,os,json,re,sqlite3,collections,functools,math
HERE=os.path.dirname(os.path.abspath(__file__));ROOT=os.path.dirname(os.path.dirname(os.path.dirname(HERE)))
sys.path.insert(0,os.path.join(ROOT,'tools'))
from lib import lohi
from common import decode_polyline
from line_ends import point_gap_m
from line_audit import shared_pairs
B=sys.argv[1] if len(sys.argv)>1 else os.path.join(ROOT,'build')
C=json.load(open(os.path.join(HERE,'cases.json'),encoding='utf-8'))['cases']
m=sqlite3.connect(os.path.join(B,'master.sqlite'));n=sqlite3.connect(os.path.join(B,'names.sqlite'))
NM=collections.defaultdict(list)
for t,i,lg,x,k,li,vf,vt in n.execute('select entity_type,entity_id,lang,text,kana,line_id,valid_from,valid_to from name'):NM[t,i].append((lg,x,k,li,vf,vt))
for t,i,lg,x,k in m.execute('select entity_type,entity_id,lang,text,kana from hidden_name'):NM[t,i].append((lg,x,k,None,None,None))   # 팩에 넣지 않는 화물선·계통의 이름
def base(t,i,lg):return next((r for r in NM[t,i] if r[0]==lg and not r[3] and not r[4] and not r[5]),None)
# 이름 행의 출처 (nmrow 사례의 source 칸)
NSRC={(t,i,lg,x,li,vf,vt):s for t,i,lg,x,li,vf,vt,s in n.execute('select entity_type,entity_id,lang,text,line_id,valid_from,valid_to,source from name')}
NODES={r[0] for r in m.execute('select id from node')}
GRP=dict(m.execute('select id,group_id from node').fetchall())
SPR=collections.defaultdict(list)
for rt,x,f_,t_ in m.execute('select route_id,node_id,valid_from,valid_to from route_stop_period'):SPR[x].append((rt,f_,t_))
MOVE=[tuple(r) for r in m.execute('select old_node,new_node,moved_on from node_move')]
MARK=collections.defaultdict(list)
for x,l,k,f_,t_ in n.execute('select node_id,line_id,kind,valid_from,valid_to from stop_mark'):MARK[x].append((k,f_,t_))
# 계통 한정 표식(stop_mark_route)도 같은 표식이다 (尼崎港線 尼崎, 2026-11-14)
for x,k,f_,t_ in n.execute('select node_id,kind,valid_from,valid_to from stop_mark_route'):MARK[x].append((k,f_,t_))
WKP={frozenset(r_) for r_ in m.execute('select node_a,node_b from walk_pair')}
HPP={frozenset((a,b)):(f_,t_) for a,b,f_,t_ in m.execute('select node_a,node_b,valid_from,valid_to from hub_pair')}
# 다른 역으로 가는 환승 행: 두 역 → [(두 노선, 시작, 끝)]
HLK=collections.defaultdict(list)
def group_transfer(m,a,b,f,t):
    """한 역 묶음의 두 역 a·b: 어느 한쪽의 환승 행(상대 역 빈 칸) 가운데 상대 역에 서는 노선으로 가는 행들이 [f, t)를 덮는가"""
    lo,hi=lohi(f)[1] or '0000',lohi(t or 'ongoing')[0]
    for x,y in ((a,b),(b,a)):
        ls={l for (l,) in m.execute('select distinct r.line_id from route_stop s join route r on r.id=s.route_id where s.node_id=? and s.is_stop=1',(y,))};at=lo
        for l,p,q in sorted(m.execute("select l.other_line_id,l.valid_from_lo,l.valid_to_hi from route_link l join route_stop s on s.route_id=l.route_id and s.seq=l.seq where l.kind='transfer' and l.other_node is null and s.node_id=?",(x,)),key=lambda r:r[1:]):
            if l in ls and p<=at:at=max(at,q)
        if at>=hi:return True
    return False
for a,b,l1_,l2_,f_,t_ in m.execute("select s.node_id,l.other_node,r.line_id,l.other_line_id,l.valid_from,l.valid_to from route_link l join route_stop s on s.route_id=l.route_id and s.seq=l.seq join route r on r.id=l.route_id where l.kind='transfer' and l.other_node is not null"):HLK[frozenset((a,b))].append(({l1_,l2_},f_,t_))
ARCH=collections.defaultdict(list)
ARCHD=collections.defaultdict(list)   # 일본어 이름 → [(계통, 개업, 폐지, km)] (5회차 flag8: 열람 전용 역 날짜 판정)
for i,rt,a,b,km,op,cl in m.execute('select id,route_id,after_id,before_id,km,valid_from,valid_to from archive_stop'):
    for r in NM['archive',i]:
        if r[0]=='ja':ARCH[r[1]].append((rt,a,b,km));ARCHD[r[1]].append((rt,op,cl,km))
EK=collections.defaultdict(list)
# 칸 선형 출처: {a, b, source} 그 두 노드를 잇는 칸의 선형 출처(edge.geometry_source)가 source인 칸이 있음 (10회차 G3-18)
EGS=collections.defaultdict(set)
for a,b,gs in m.execute('select from_node,to_node,geometry_source from edge'):EGS[frozenset((a,b))].add(gs)
for a,b,km in m.execute('select e.from_node,e.to_node,k.km from edge e join edge_km k on k.edge_id=e.id'):EK[frozenset((a,b))].append(km)
LP={(l,x,f_) for l,x,f_ in m.execute("select line_id,name_ja,valid_from from line_period where kind='name'")}
POS={r[0]:(r[1],r[2],r[3]) for r in m.execute('select node_id,lat,lon,quality from node_position where lat is not null')}
# 8회차 W1b 새 판정: 계통 위 역 km(stopkm), 계통의 노선(routeline), 그날 칸의 사업자(edgeop)
SKM=collections.defaultdict(list)
for rt,x,km in m.execute('select route_id,node_id,km_cum from route_stop'):SKM[rt,x].append(km)
RLINE=dict(m.execute('select id,line_id from route').fetchall())
EOP=collections.defaultdict(list)
for a,b,l,o,f_,t_ in m.execute('select e.from_node,e.to_node,ea.line_id,ea.operator_id,ea.valid_from_lo,ea.valid_to_hi from edge e join edge_attr ea on ea.edge_id=e.id'):EOP[frozenset((a,b)),l].append((o,f_ or '0000',t_ or '9999'))
# 감사 결과(항목 열쇠 → ids·건수·단계. 사례의 checks는 이 열쇠다: 제목 글자가 아니라 K01a 같은 번호). audit.json은 늘 있어야 한다(없으면 멈춤). audit_ext.json은 원자료(data/imports)가 있는 체크아웃에서만 생긴다: 없으면 그 검사를 가리키는
# 사례는 「원자료 없음」으로 따로 센다. CHN은 검사의 건수와 단계
CH={};CHK=set();CHN={}
NOEXT=not os.path.exists(os.path.join(B,'audit_ext.json'))
# audit_ext.py가 내는 열쇠. 원자료가 없을 때 비어도 되는 것은 이것뿐이다: audit_db.py의 열쇠가 사라진 것은 원자료와 상관없이 판정 자료 없음(실패)이다
_EXTSRC=open(os.path.join(ROOT,'tools','audit_ext.py'),encoding='utf-8').read()
EXTKEY=lambda k:bool(re.search(r"['\"]"+re.escape(k)+' ',_EXTSRC))
for fn in('audit.json','audit_ext.json'):
    p=os.path.join(B,fn)
    if fn=='audit.json' or not NOEXT:
        for k,v in json.load(open(p,encoding='utf-8')).items():
            # 항목 열쇠(K01a·E12…)는 두 감사 도구를 통틀어 하나여야 한다. 겹치면 사례가 어느 검사를 가리키는지 알 수 없다 (10회차 R4A-12)
            if k in CHK:raise SystemExit(f'감사 항목 열쇠가 audit_db와 audit_ext에 겹칩니다: {k}')
            CH[k]=set(v.get('ids',[])) if v.get('n') else set();CHK.add(k);CHN[k]=(v.get('n') or 0,v.get('lvl'))
TL={frozenset((a,b,x)) for x,a,b in m.execute("select at_node,line_a,line_b from track_link where kind in ('continue','branch')")}
# 계통 이음 행 (3회차 W1a: link 종류). (계통, 역 노드) → 행들
LNK=collections.defaultdict(list)
for r_ in m.execute('select l.route_id,s.node_id,l.other_line_id,l.other_route_id,l.kind,l.side,l.next_stop_node,l.terminal_node,l.valid_from,l.valid_to,l.other_node from route_link l join route_stop s on s.route_id=l.route_id and s.seq=l.seq'):LNK[r_[0],r_[1]].append(r_[2:])
# 계통 끝 너머 역: 확장 행 장치를 걷어내고(5번 결정 2026-11-19) 그 계통 끝에서 그 역으로 가는 끝 이어짐(continue, 다음 역·끝 역)으로 바뀌었다.
# (계통, 그 역) → 이어짐 기간들. extstop은 사례 기간과 겹치는 이어짐이 있는가, extend는 그런 이어짐이 하나라도 있는가
# (5번 결정 재구성 2026-11-20) 끝 이어짐은 끝 노드에서 상대 계통으로 이어지고, 그 계통에서 끝 노드(또는 상대 노드)부터 끝 역까지 사이의 역들에 닿는다.
# 옛 확장 행의 역(Y)은 그 사이에 있으면 닿는 것이다. 상대 계통을 적지 않은 이어짐은 그 노선 계통 가운데 두 노드를 함께 둔 계통으로 본다
RROWS=collections.defaultdict(list)
for r_,n_ in m.execute('select route_id,node_id from route_stop order by route_id,seq'):RROWS[r_].append(n_)
RFT={r_:(a_,b_) for r_,a_,b_ in m.execute('select id,from_node,to_node from route')}
_RBYL=collections.defaultdict(list)
for r_,l_ in RLINE.items():_RBYL[l_].append(r_)
_SEQ2={(r_,q_):n_ for r_,q_,n_ in m.execute('select route_id,seq,node_id from route_stop')}
def _ovl(a,b):
    """두 기간(시작, 끝)이 겹치는가 (EDTF 범위는 넓게)"""
    def l_(v):return '0000' if v in (None,'ongoing') else (lohi(v)[0] or '0000')
    def h_(v):return '9999' if v in (None,'ongoing') else (lohi(v)[1] or '9999')
    return l_(a[0])<h_(b[1]) and l_(b[0])<h_(a[1])
XST=collections.defaultdict(list)
for rt_,sq_,ol_,orr_,nx_,te_,on_,f_,t_ in m.execute("select route_id,seq,other_line_id,other_route_id,next_stop_node,terminal_node,other_node,valid_from,valid_to from route_link where kind='continue'"):
    at_=on_ or _SEQ2.get((rt_,sq_))
    hit_={x_ for x_ in (nx_,te_) if x_}
    for q_ in ([orr_] if orr_ else _RBYL.get(ol_,[])):
        R_=RROWS.get(q_,[])
        a0_=on_ if on_ in R_ else next((x_ for x_ in R_ if x_==at_),None)
        if a0_ is None:
            a0_=next((x_ for x_ in R_ if x_ in RROWS.get(rt_,[])),None)
        if a0_ in R_ and te_ in R_:
            # 그 사이에서 그 이어짐 기간에 그 계통이 서던 역만(서지 않던 역까지 닿는다고 세지 않는다)
            i_,j_=R_.index(a0_),R_.index(te_)
            hit_|={x_ for x_ in R_[min(i_,j_):max(i_,j_)+1] if any(rr_==q_ and _ovl((ff_,tt_),(f_,t_)) for rr_,ff_,tt_ in SPR.get(x_,[]))}
    for n_ in hit_:XST[rt_,n_].append((f_,t_))
EXT=collections.defaultdict(set)
for (rt_,n_) in XST:EXT[rt_].add(n_)
XNEXT=collections.defaultdict(set)
for rt_,nx_ in m.execute("select route_id,next_stop_node from route_link where kind='continue'"):XNEXT[rt_].add(nx_)
# 정차 공백(route_stop_gap). 끝 없는 공백은 valid_to='ongoing'(사례의 gap_from·gap_to 칸이 이 표의 valid_from·valid_to다. 재개 미정 정차 운휴, 11회차 시뮬레이터 시험: 합치기에서 되돌려진 것을 잡는다)
SGAP=collections.defaultdict(list)
for r_ in m.execute('select route_id,node_id,valid_from,valid_to from route_stop_gap'):SGAP[r_[0],r_[1]].append((r_[2],r_[3]))
SDIR=collections.defaultdict(list)
for r_ in m.execute('select route_id,node_id,direction,label,use,valid_from,valid_to from stop_direction'):SDIR[r_[0],r_[1]].append(r_[2:])
def _on(v,day):
    """날 day가 기간 v=(시작, 끝) 안에 확실히 드는가"""
    f_,t_=v;lo_=lohi(f_)[1] if f_ else '0000';hi_='9999' if t_ in (None,'ongoing') else lohi(t_)[0]
    return (lo_ or '0000')<=day<(hi_ or '9999')
# 기대값의 자리표시(「(岸ノ里 개업일)」·「(끝)」처럼 사례표를 만들 때 값을 못 정한 쪽)는 판정하지 않는 쪽으로 읽는다
def val(v):return None if isinstance(v,str) and v.startswith('(') and v.endswith(')') else v
def _alt_nodes(c):
    """사례 노드에 연결이 없을 때 볼 그 계통의 끝 노드 행: 상대 노선(계통) 계통의 끝 노드이거나 이 계통의 끝 노드인 행"""
    qs_=[c['other_route']] if c.get('other_route') else _RBYL.get(c.get('other_line'),[])
    ends_={x_ for q_ in qs_ for x_ in RFT.get(q_,())}|set(RFT.get(c['route'],()))
    return [x_ for x_ in RROWS.get(c['route'],[]) if x_ in ends_ and x_!=c['node']]
def _link_case(c):
    def _match(rs,loose):
        out=[]
        for r_ in rs:
            if c.get('other_line') and r_[0]!=c['other_line']:continue
            if c.get('other_route') and r_[1]!=c['other_route']:continue
            if c.get('link_kind') and r_[2]!=c['link_kind']:continue
            if c.get('day') and not _on((r_[6],r_[7]),c['day']):continue
            if c.get('term') and r_[5]!=c['term']:continue
            if c.get('side') and r_[3]!=c['side']:continue
            if c.get('other_node') and r_[8]!=c['other_node']:continue
            nx_=c.get('next')
            if nx_ and r_[4]!=nx_:
                # 번역: 옛 확장 위치(사례 노드)가 새 다음 역이거나, 상대 계통의 끝 노드(서지 않는 끝 노드)가 다음 역이면 같은 방면이다
                if not loose:continue
                q_=r_[1] or next((q for q in _RBYL.get(r_[0],[]) if r_[4] in RROWS.get(q,[])),None)
                if not(r_[4]==c['node'] or (q_ and r_[4] in RFT.get(q_,()) and nx_ not in RROWS.get(q_,[]))):continue
            out.append(r_)
        return out
    hit=_match(LNK[c['route'],c['node']],False)
    if not hit and not c.get('absent'):
        hit=_match(LNK[c['route'],c['node']],True) or [r_ for x_ in _alt_nodes(c) for r_ in _match(LNK[c['route'],x_],True)]
    return not hit if c.get('absent') else bool(hit)
def de(a,x):
    """날짜 a가 기대값 x에 맞는가. x가 자리표시·없음이면 맞음. x가 해·달 정밀도(1994-XX-XX)나 범위([1957..1958])면 a가 그 안에 들면 맞음
    (DB가 더 정확한 날을 가진 경우: 名古屋球場正門前 rinji 1987-07-01~1994-10-09)"""
    x=val(x)
    if x is None or a==x:return True
    if not isinstance(a,str) or not isinstance(x,str) or not ('X' in x or x.startswith('[')):return False
    try:la,ha=lohi(a);lx,hx=lohi(x)
    except ValueError:return False
    return bool(la and lx) and lx<=la and ha<=hx
# 경고(warn) 단계 검사 가운데 사용자 결정이 허용한 꼴. 사례가 이 검사에만 걸려 있으면 규칙상 정상이다
RULE_OK={'K02c':'U02 선로가 실제로 이어진 끝 역이면 정기 직통이 없어도 끝 이어짐으로 그린다(DESIGN §2.9 끝에서 이어짐의 기간, 2026-12-02). '
         '근거 칸 없는 이어짐(derived) 경고는 확인 목록이라 그것만으로는 결함이 아니다. '
         '국지 선로가 없는 끝 이어짐·입체 교차로 생긴 가짜 연결은 이 사유가 아니라 결정 D7·D8(2026-11-24)대로 근거로 판정하거나 환승으로 둔다'}
@functools.lru_cache(None)
def _doc(name):
    """빌드 폴더의 점검 결과 JSON. 사례마다 다시 읽지 않는다. 없으면 빈 사전(판정 자료 없음)"""
    p=os.path.join(B,name)
    if not os.path.exists(p):return {}
    with open(p,encoding='utf-8') as fp:return json.load(fp)
_PAIR=collections.defaultdict(list)
for e_,a_,b_ in m.execute('select id,from_node,to_node from edge'):_PAIR[frozenset((a_,b_))].append(e_)
@functools.lru_cache(None)
def _shapes():
    """그린 선과 점의 직접 재기(shape.py). build/map_lines.json이 없으면 None"""
    M_=_doc('map_lines.json')
    if not M_:return None
    sys.path.insert(0,HERE)
    from shape import Shapes
    O_=lambda f_:json.load(open(os.path.join(ROOT,'data','overrides',f_),encoding='utf-8'))
    ends={e_:(a_,b_) for e_,a_,b_ in m.execute('select id,from_node,to_node from edge')};of=collections.defaultdict(set);now=collections.defaultdict(set)
    for e_,l_,t_ in m.execute('select edge_id,line_id,valid_to from edge_attr'):
        of[e_].add(l_)
        if t_=='ongoing':now[e_].add(l_)
    seq=collections.defaultdict(list)
    for r_,e_ in m.execute('select route_id,edge_id from route_edge order by route_id,seq'):seq[r_].append(e_)
    # 칸 짝의 상한과 노선 쌍의 상한(겹친 모든 칸의 합)은 따로 넘긴다. 노선 쌍의 합을 칸마다의 상한으로 쓰면 한 칸이 그 합만큼 늘어도 지나친다
    T_=O_('shared_track.json');share={frozenset(r_['edges']):r_['max_overlap_m'] for r_ in T_['edges']};share_line={frozenset(r_['lines']):r_['max_overlap_m'] for r_ in T_['lines']}
    allow={(k_,r_.get('node'),r_.get('line')):r_['max_m'] for r_ in O_('geometry_exceptions.json')+O_('geometry_open.json')['rows'] if r_.get('max_m') for k_ in r_['checks']}
    street={l_ for (l_,) in m.execute("select id from line where type in ('tram','trolley','bus')")}
    return Shapes(lines=M_['lines'],raw=M_['raw'],dots=M_['dots'],branch=M_.get('branch',[]),ends=ends,of=of,now=now,share=share,share_line=share_line,allow=allow,
        life={e_:(f_,t_) for e_,f_,t_ in m.execute("select edge_id,min(valid_from_lo),max(case when valid_to='ongoing' then '9999-12-31' else valid_to_hi end) from edge_life group by 1")},
        span={n_:(f_,t_) for n_,f_,t_ in m.execute("select node_id,min(valid_from_lo),max(case when valid_to='ongoing' then '9999-12-31' else valid_to_hi end) from route_stop where is_stop=1 group by 1")},
        pairs={tuple(sorted(p_)) for v_ in seq.values() for p_ in zip(v_,v_[1:]) if p_[0]!=p_[1]},group=dict(m.execute('select id,group_id from node')),
        sites={(n_,l_):c_ for l_,v_ in O_('n02_station.json')['lines'].items() for n_,c_ in v_.items()},street={e_ for e_,v_ in of.items() if v_&street},
        wide={l_ for l_,t_ in sqlite3.connect(os.path.join(B,'names.sqlite')).execute("select entity_id,text from name where entity_type='line' and lang='ja'") if t_.endswith('新幹線')})
def _between(a,b):
    """두 노드를 잇는 칸"""
    return _PAIR.get(frozenset((a,b)),[])
def judge(c):
    """True=고쳐짐, False=남음, None=판정할 자료 없음, 문자열=규칙상 정상 사유"""
    k=c['kind']
    if k=='name':
        # 폐역 뒤에도 마지막 이름 규칙(2026-11-21): 기대한 끝이 그 역의 마지막 정차 끝이면, 끝이 비어 폐역 뒤로 이어지는 같은 이름 행도 같은 사례다
        last_=[r[2] for r in SPR[c['node']] if r[2]!='ongoing']
        closed_=bool(last_) and not any(r[2]=='ongoing' for r in SPR[c['node']]) and bool(c.get('valid_to')) and any(de(t_,c['valid_to']) for t_ in last_)
        return any(r[0]=='ja' and r[1]==c['text'] and (de(r[5],c.get('valid_to')) or (closed_ and r[5] in (None,'ongoing'))) and de(r[4],c.get('valid_from')) and (not c.get('line') or r[3]==c['line']) for r in NM['node',c['node']])
    if k=='kana':return any(r[0]=='ja' and r[1]==c['text'] and r[2]==c['kana'] for r in NM['node',c['node']])
    # 9회차 3차 점검 새 판정. nmrow: 이름 표의 행 하나 {etype(node·line·route·archive·operator), node(그 개체 ID), lang, text, line?, valid_to?, source?}.
    # 옛 이름·노선 한정 이름의 한국어·영어 글자와 출처를 본다(nodename은 지금 이름 행만). absent면 그 글자 행이 없어야 한다
    if k=='nmrow':
        hit=any(r[0]==c['lang'] and r[1]==c['text'] and ('line' not in c or r[3]==c['line']) and ('kana' not in c or r[2]==c['kana']) and ('valid_to' not in c or r[5]==c['valid_to']) and ('source' not in c or NSRC.get((c['etype'],c['node'],r[0],r[1],r[3],r[4],r[5]))==c['source']) for r in NM[c['etype'],c['node']])
        return not hit if c.get('absent') else hit
    if k=='nodename':
        b=base('node',c['node'],'ja' if c['lang']=='kana' else c['lang'])
        return bool(b) and (b[2] if c['lang']=='kana' else b[1])==c['text']
    # 옛 확장 행(그 계통 행에 없는 역)의 정차 기대값은 끝 이어짐으로 그 역에 닿는가로 본다(5번 결정 재구성)
    if k=='stop' and c.get('route') and c['node'] not in RROWS.get(c['route'],()):
        return bool(XST.get((c['route'],c['node'])))
    if k=='stop':
        v=[r for r in SPR[c['node']] if not c.get('route') or r[0]==c['route']]
        # 정차 기간이 둘 이상인 기대값(periods: [[시작, 끝], ...])은 기간마다 같은 정차 토막(route_stop_period)이 있어야 한다. 끝 null은 지금도 선다
        if c.get('periods'):
            return bool(v) and all(any(de(r[1],a) and (r[2]=='ongoing' if b is None else de(r[2],b)) for r in v) for a,b in c['periods'])
        # 시작과 끝은 같은 정차 토막에서 맞아야 한다(전에는 서로 다른 행에서 하나씩 맞아도 통과했다, 9회차 A06)
        # exact면 시작이 글자 그대로 같아야 한다. 범위 기대값([1928-12-15..1961-12-31])은 안에 드는 확정 날(물려받은 구간 개업일 1928-12-15)도 맞음으로 쳐서
        # 범위를 확정값으로 되돌리는 회귀를 못 잡는다 (12회차 2차 동결 독립 감사 1회차 F1 中鹿追, 2026-12-17)
        return any((r[1]==c['valid_from'] if c.get('exact') else de(r[1],c.get('valid_from'))) and de(r[2],c.get('valid_to')) for r in v)
    if k=='moved':return any(w==c['new'] and de(d,c['date']) and (not c.get('old') or o==c['old']) for o,w,d in MOVE)
    if k=='mark':return any(kd==c['mark'] and de(f_,c.get('valid_from')) and de(t_,c.get('valid_to')) for kd,f_,t_ in MARK[c['node']])
    # 거짓 연결 지적: 그 역에서 두 노선 사이 분기·끝 이어짐(track_link)이 없어야 한다 (pairs: [[노선, 상대 노선], ...])
    if k=='nolink':return not any(frozenset((a,b,c['node'])) in TL for a,b in c['pairs'])
    # 계통 이음 행: {route, node, other_line|other_route, link_kind?, day?, next?, term?, side?, absent?}. day가 있으면 그날 유효한 행만 본다.
    # absent면 조건에 맞는 행이 없어야 고쳐짐이다 (3회차 W1a). link_raw의 from은 시작 값 그대로(범위 창처럼 확실한 날이 없는 행, 5회차)
    if k=='link':
        return _link_case(c)
    # 연결 표 행: {line, other, at, day?, side?, source?, absent?}. 그 노선·상대 노선·노드의 junction 행 가운데 그날 유효하고 분기 방향(side)·출처 머리(source)가 같은 행이 있음.
    # 계통 이음(route_link)에 방향이 실리지 않는 이어짐 쪽 분기 행(相模原線 調布)도 잡는다 (10회차 W5-1 회귀)
    if k=='junction':
        hit=[r_ for r_ in m.execute('select side,valid_from,valid_to,source from junction where line_id=? and other_line_id=? and node_id=?',(c['line'],c['other'],c['at']))
             if (not c.get('day') or _on((r_[1],r_[2]),c['day'])) and (not c.get('side') or r_[0]==c['side']) and (not c.get('source') or r_[3].startswith(c['source']))]
        return not hit if c.get('absent') else bool(hit)
    if k=='link_raw':
        rs=[r_ for r_ in LNK[c['route'],c['node']] if (not c.get('other_line') or r_[0]==c['other_line']) and (not c.get('other_route') or r_[1]==c['other_route'])
            and (not c.get('link_kind') or r_[2]==c['link_kind']) and (not c.get('day') or _on((r_[6],r_[7]),c['day'])) and (not c.get('from') or r_[6]==c['from'])]
        hit=[r_ for r_ in rs if (not c.get('next') or r_[4]==c['next']) and (not c.get('term') or r_[5]==c['term']) and (not c.get('side') or r_[3]==c['side']) and (not c.get('other_node') or r_[8]==c['other_node'])]
        return not hit if c.get('absent') else bool(hit)
    # 선로 연결 있음(nolink의 반대): pairs의 모든 쌍이 그 역에서 분기·끝 이어짐(track_link)
    # 계통 끝 확장 행의 정차 기간 (3회차 kyushu_1-013)
    if k=='extstop':
        lo_=lohi(c.get('valid_from'))[0] or '0000';hi_=(lohi(c['valid_to'])[1] if c.get('valid_to') else None) or '9999'
        return any((lohi(f_)[0] or '0000')<hi_ and lo_<(('9999' if t_ in (None,'ongoing') else lohi(t_)[1]) or '9999') for f_,t_ in XST[c['route'],c['node']])
    if k=='track':return all(frozenset((a,b,c['node'])) in TL for a,b in c['pairs'])
    # 계통 끝 확장 역: absent면 extend_to에 없어야 한다
    # 옛 확장 목록은 「끝 너머 바로 다음 역」이었다. 새 모델에서 「없어야 함」은 끝 이어짐의 다음 역이 그 역이 아님, 「있어야 함」은 끝 이어짐으로 그 역에 닿음이다(5번 결정 재구성)
    if k=='extend':return (c['node'] not in XNEXT.get(c['route'],set())) if c.get('absent') else (c['node'] in EXT.get(c['route'],set()))
    if k=='hub':return frozenset((c['a'],c['b'])) in HPP
    if k=='nohub':return frozenset((c['a'],c['b'])) not in HPP
    # 도보환승 쌍이고 환승 쌍이 아님
    if k=='walkpair':return frozenset((c['a'],c['b'])) in WKP and frozenset((c['a'],c['b'])) not in HPP
    # 환승 쌍의 기간, 그리고 두 역 사이 환승 행이 모두 그 기간 안
    if k=='hubperiod':
        f_=frozenset((c['a'],c['b']));L_=HLK.get(f_,[])
        # 한 묶음의 두 역은 환승 행에 상대 역을 비워 두므로(역 묶음이 상대), 한쪽 역에서 상대 역을 지나는 노선으로 가는 빈 상대 행이 쌍의 기간을 빈틈없이 덮는지 본다. 행이 사라지면 떨어진다
        if not L_ and not(GRP.get(c['a']) and GRP.get(c['a'])==GRP.get(c['b']) and group_transfer(m,c['a'],c['b'],c['from'],c['to'])):return False
        return HPP.get(f_)==(c['from'],c['to']) and all(lohi(a_)[0]>=c['from'] and lohi(u_ or 'ongoing')[1]<=lohi(c['to'])[1] for _,a_,u_ in L_)
    # 두 역 사이 환승 행이 모두 정한 노선을 한쪽에 둠
    if k=='hublines':
        L_=HLK.get(frozenset((c['a'],c['b'])),[]);return bool(L_) and all(set(c['lines'])&ls_ for ls_,_,_ in L_)
    # 운행 계통이 그날(day) 달리는 구간 위에 쓰는 제 색(service_hue). hex가 null이면 줄이 없음(달리는 구간의 노선 색)
    if k=='svhue':return [h for h,a_,b_ in m.execute('select hex,valid_from_lo,valid_to_hi from service_hue where service_id=?',(c['service'],)) if a_<=c['day']<b_]==([c['hex']] if c['hex'] else [])
    # 운행 계통이 그날(day) 전 구간에 다는 기호(service_mark). code가 null이면 줄이 없음
    if k=='svmark':return [h for h,a_,b_ in m.execute('select code,valid_from_lo,valid_to_hi from service_mark where service_id=? and route_id is null',(c['service'],)) if a_<=c['day']<b_]==([c['code']] if c['code'] else [])
    # svpict: 글자 없는 기호(그림만)를 계통이 그날 가짐. 구간 행도 센다 (1.3.0 上越·北陸新幹線)
    if k=='svpict':return any(a_<=c['day']<b_ for a_,b_ in m.execute('select valid_from_lo,valid_to_hi from service_mark where service_id=? and code is null and emblem is not null',(c['service'],)))
    # lnmark: 노선(line)의 기호(code) 행 가운데 시작이 적은 글(valid_from) 그대로인 행이 있다. 회사 자료로 좁힌 시작이 넓은 범위로 되돌아가는 것을 잡는다
    if k=='lnmark':return bool(m.execute('select 1 from line_mark where line_id=? and code=? and valid_from=?',(c['line'],c['code'],c['valid_from'])).fetchone())
    # 계통의 이웃한 두 노드 사이가 그날(day) 받는 노선 색(line_hue)
    if k=='celhue':
        q_=dict(m.execute('select node_id,seq from route_stop where route_id=?',(c['route'],)));i_=sorted((q_[c['from']],q_[c['to']]))
        return {h for a_,b_,f_,u_,h in m.execute('select from_node,to_node,valid_from_lo,valid_to_hi,hex from line_hue where route_id=?',(c['route'],)) if f_<=c['day']<u_ and min(q_[a_],q_[b_])<=i_[0] and i_[1]<=max(q_[a_],q_[b_])}=={c['hex']}
    if k=='nogroup':return not(GRP.get(c['a']) and GRP.get(c['a'])==GRP.get(c['b']))
    # 12회차(2026-11-18): archname 열람 전용 행(역·노선)의 그 언어 이름 {aid, lang, text}, closeby 그 계통 정차 기간의 폐지 늦은 끝이 그날 이전 {route, node, by}
    if k=='archname':return any(r[0]==c['lang'] and r[1]==c['text'] for r in NM['archive',c['aid']])
    # 그 계통의 정차 토막이 하나도 없으면 판정할 것이 없어 남음이다(all([])로 통과하지 않게, 9회차 R4A-13)
    if k=='closeby':
        v=[t_ for rt,f_,t_ in SPR[c['node']] if rt==c['route']]
        return bool(v) and all(t_!='ongoing' and (lohi(t_)[1] or '9999')<=c['by'] for t_ in v)
    # archdates: 그 계통(route)의 그 이름(name) 열람 전용 역의 개업(opened?)·폐지(closed?)가 그 값이고, km가 비어야 하면 km_null
    if k=='archdates':
        return any(rt==c['route'] and ('opened' not in c or op==c['opened']) and ('closed' not in c or cl==c['closed']) and (not c.get('km_null') or km is None) for rt,op,cl,km in ARCHD[c['name']])
    if k=='archive':
        return any(rt==c['route'] and (not c.get('after') or a==c['after']) and (not c.get('before') or b==c['before']) and (c.get('km') is None or (km is not None and abs(km-c['km'])<.05)) for rt,a,b,km in ARCH[c['name']])
    if k=='edgekm':return any(abs(x-c['km'])<.05 for x in EK[frozenset((c['a'],c['b']))])
    # 칸의 도도부현별 km {a, b, km: {도도부현: km}}: 그 두 노드를 잇는 칸 모두가 반씩 나눈 값(approx)이 아니고 적힌 값과 같아야 함 (1.3.0 edge_pref.json)
    if k=='edgepref':
        es_=_between(c['a'],c['b']);w_={(p_,round(x_,2),0) for p_,x_ in c['km'].items()}
        return bool(es_) and all({(p_,round(x_,2),q_) for p_,x_,q_ in m.execute('select pref,km,approx from edge_pref where edge_id=?',(e_,))}==w_ for e_ in es_)
    if k=='geomsrc':return c['source'] in EGS[frozenset((c['a'],c['b']))]
    if k=='linename':
        b=base('line',c['line'],c['lang']);return bool(b) and b[1]==c['text']
    if k=='lineperiod':return (c['line'],c['name'],c['valid_from']) in LP
    if k=='pos':
        # quality가 적혀 있으면 좌표 등급도 같아야 한다 (1.3.0: 갈림점·옛 역 자리를 확인해 precise로 올린 노드)
        p=POS.get(c['node']);return bool(p) and math.hypot((p[0]-c['lat'])*111,(p[1]-c['lon'])*91)<.03 and ('quality' not in c or p[2]==c['quality'])
    # 역 좌표가 제 노선 위에 있고 엇갈리는 다른 노선에서는 떨어져 있음 (1.3.0 大手町駅前: 엇갈리는 高浜線 위에 점이 섰다)
    if k=='online':
        def far_(l_):
            p=POS.get(c['node']);kx=111320*math.cos(math.radians(p[0]));best=math.inf
            for (g_,) in m.execute('select distinct s.polyline from edge_shape s join edge_attr a on a.edge_id=s.edge_id where a.line_id=?',(l_,)):best=min(best,point_gap_m((p[1],p[0]),decode_polyline(g_,order='lonlat')))
            return best
        return c['node'] in POS and far_(c['line'])<=2 and far_(c['other'])>=c['m']
    if k=='absent':return c['node'] not in NODES
    # 계통 위 역의 누적 km (공식 기점 한 줄 축: 三河線·頸城鉄道·横荘線, 시대 km: 大畑線)
    if k=='stopkm':return any(x is not None and abs(x-c['km'])<.05 for x in SKM[c['route'],c['node']])
    # 계통이 그 노선에 속함 (노선 합침: 循環線 토막·旧線, 新金線 → 総武本線)
    if k=='routeline':return RLINE.get(c['route'])==c['line']
    # 그날(date) 그 칸(a–b, 노선 line)의 사업자
    if k=='edgeop':return any(o==c['operator'] and f_<=c['date']<t_ for o,f_,t_ in EOP[frozenset((c['a'],c['b'])),c['line']])
    if k=='check':
        miss_=[h for h in c['checks'] if h not in CHK]
        if miss_:return 'NOEXT' if NOEXT and all(map(EXTKEY,miss_)) else None
        # ids가 빈 사례는 「그 꼴을 잡는 검사가 생겼다」는 감시 사례다. 전에는 건수와 상관없이 늘 고쳐짐이었다 (9회차 A02).
        # 그때 걸리던 대상(data_hits)이 적혀 있으면 그것으로 판정하고, 없으면 검사 건수가 0일 때만 고쳐짐이다.
        # 아직 걸리면: 오류 단계 검사는 남음, 경고·보고 단계(확인 목록)는 「감시 중」으로 따로 센다(기준 목록 WATCHED에 없으면 실패)
        if not c['ids']:
            ids_=set(c.get('data_hits') or ())
            hit=[h for h in c['checks'] if (ids_&CH[h] if ids_ else CHN[h][0])]
            if not hit:return True
            return False if any(CHN[h][1]=='err' for h in hit) else 'WATCH'
        hit=[h for h in c['checks'] if set(c['ids'])&CH[h]]
        if hit and all(h in RULE_OK for h in hit):return RULE_OK[hit[0]]+(f" ({c['basis']})" if c.get('basis') else '')
        return not hit
    # 9회차 L 새 판정. nostop: 그날(day) 그 계통(route)에서 그 역(node)이 서지 않음(정차 토막 route_stop_period가 그날을 덮지 않음, 경계 통과 역 北鹿島 1978–1983)
    if k=='nostop':return not any(_on((f_,t_),c['day']) for rt,f_,t_ in SPR[c['node']] if rt==c['route'])
    # stopdir: 한 방향 정차(stop_direction) 행. {route, node, direction?(seq_up|seq_down), label?, use?, day?} (8회차 W3 요청)
    if k=='stopdir':
        return any((not c.get('direction') or d_==c['direction']) and (not c.get('label') or lb_==c['label']) and (not c.get('use') or (u_ or '')==c['use']) and (not c.get('day') or _on((f_,t_),c['day']))
                   for d_,lb_,u_,f_,t_ in SDIR[c['route'],c['node']])
    # 9회차 S 새 판정. 칸은 노드 쌍(a, b)으로 찾는다(edge 번호는 빌드마다 바뀐다)
    # 칸 수명: {a, b, valid_from?, valid_to?, close_reason?, legal?, status?} 조건에 맞는 edge_life 행이 있는가 (八栗·阪和貨物線·西大寺)
    if k=='edgelife':
        return any((c.get('valid_from') is None or de(f_,c['valid_from'])) and (c.get('valid_to') is None or de(t_,c['valid_to'])) and (not c.get('close_reason') or r_==c['close_reason'])
                   and (c.get('legal') is None or de(lg_,c['legal'])) and (not c.get('status') or st_==c['status']) for f_,t_,st_,lg_,r_ in ELIFE[frozenset((c['a'],c['b']))])
    # 노선 시대 km: {a, b, line, km} 그 칸의 그 노선 시대 km(edge_km_era). km이 null이면 시대 km 행이 없어야 한다 (西出水·弘南·大畑)
    if k=='erakm':
        v=EERA[frozenset((c['a'],c['b'])),c['line']]
        return (not v) if c.get('km') is None else any(abs(x-c['km'])<.05 for x in v)
    # 칸 개업일: {a, b, date} 그 칸의 첫 영업 행 시작
    if k=='edge_open':
        v=sorted(ELIFE[frozenset((c['a'],c['b']))],key=lambda r_:lohi(r_[0])[0] or '0000')
        return bool(v) and de(v[0][0],c['date'])
    # 계통 첫 역: {route, node} 확장 행을 뺀 순번 0 정차 노드
    # gap_to가 없는 사례는 끝 없는 공백(ongoing)만 맞다(전에는 de(t_, None)이 늘 참이라 기본값이 듣지 않았다, 9회차 R4A-13)
    if k=='stopgap':return any(de(f_,c['gap_from']) and (t_=='ongoing' if c.get('gap_to') is None else de(t_,c['gap_to'])) for f_,t_ in SGAP[c['route'],c['node']])
    if k=='route_first':return RFIRST.get(c['route'])==c['node']
    # 열람 전용 중복 없음: {route?, name?} 같은 계통·같은 이름·같은 km 열람 전용 역이 둘 이상이면 남음
    if k=='archive_unique':
        cnt_=collections.Counter((rt,nm_,km) for nm_,v in ARCH.items() for rt,a,b,km in v if (not c.get('route') or rt==c['route']) and (not c.get('name') or nm_==c['name']))
        return all(x<2 for x in cnt_.values())
    # 같은 노선 기간 km: {a, b, line, km, until} 그 칸에 그 날까지의 기간 km 행(edge_km_period, source km_era_period)
    if k=='kmperiod':return any(abs(x-c['km'])<.05 and de(u_,c['until']) for x,u_ in EKP[frozenset((c['a'],c['b'])),c['line']])
    # 9회차 N 새 판정: 읽기 없음(nokana: 그 노드의 일본어 이름 행 가운데 text가 맞는 행(없으면 지금 이름)에 읽기가 없음, 唐浜),
    # 노선 한정 이름(lname: 기간 없는 노선 한정 일본어 이름이 text. absent면 그 노선 한정 행이 하나도 없어야 함)
    if k=='nokana':
        v=[r for r in NM['node',c['node']] if r[0]=='ja' and (r[1]==c['text'] if c.get('text') else (not r[3] and not r[4] and not r[5]))]
        return bool(v) and all(not r[2] for r in v)
    if k=='lname':
        v=[r for r in NM['node',c['node']] if r[0]=='ja' and r[3]==c['line']]
        if c.get('absent'):return not v
        return any(r[1]==c['text'] and not r[4] and not r[5] for r in v)
    # 9회차 M: 열람 전용 노선(archive_line)이 이름·다는 역(at)으로 있는가 (archline)
    # 5회차: 열람 전용 노선이 그 계통 화면에서 갈라지는가(archive_branch). absent면 붙지 않아야 함(西武大宮線 ↔ 東北新幹線)
    if k=='archbranch':
        hit=m.execute('select 1 from archive_branch where archive_line_id=? and route_id=?',(c['archive_line'],c['route'])).fetchone() is not None
        return not hit if c.get('absent') else hit
    if k=='archline':return any(r[0]=='ja' and r[1]==c['name'] for i_,at_ in m.execute('select id,at_node from archive_line') if not c.get('at') or at_==c['at'] for r in NM['archive',i_])
    # 9회차 F: 여객 이력이 없는 화물 구간(숨은 노선). {line, a?, b?, km?, freight?}: 노선이 rule_class hidden이고 그 칸들에 분모 단위가 없으며,
    # a–b 칸이 그 노선에 속하고(km가 있으면 그 값), freight 노드는 kind freight이고 공개 노드가 아니다
    if k=='hidden':
        rc=m.execute('select rule_class from line where id=?',(c['line'],)).fetchone()
        if not rc or rc[0]!='hidden':return False
        es={r_[0] for r_ in m.execute('select distinct edge_id from edge_attr where line_id=?',(c['line'],))}
        if not es or m.execute(f"select 1 from denominator_unit where edge_id in ({','.join('?'*len(es))}) limit 1",tuple(es)).fetchone():return False
        if c.get('a'):
            hit=[e_ for e_,a_,b_ in m.execute('select id,from_node,to_node from edge where id in (%s)'%','.join('?'*len(es)),tuple(es)) if {a_,b_}=={c['a'],c['b']}]
            if not hit or (c.get('km') is not None and not any(abs(x-c['km'])<.05 for x in EK[frozenset((c['a'],c['b']))])):return False
        if c.get('freight'):
            kd=m.execute('select kind from node where id=?',(c['freight'],)).fetchone()
            if not kd or kd[0]!='freight' or m.execute('select 1 from node_public where id=?',(c['freight'],)).fetchone():return False
        return True
    # 11회차 ODbL 분리(mapclean): 지도 점검 build/map_audit.json으로 본다. {a, b}: 그 칸의 두 끝 역 점이 OSM 선 위에 그려지지 않았거나, 그려졌으면 그 끝을 잇지 않았다
    # (N02·지리원·N05 선 끝에 OSM 좌표가 붙지 않음). {node, line?}: 그 승강장 점이 N02·지리원 선 위로 옮겨졌거나(line) 원래 자리다(off). OSM 선 위로는 옮기지 않는다.
    # rail.pmtiles에 OSM 좌표가 들어가면 gen_tiles가 빌드를 멈추고, 이 사례는 그 규칙이 되돌아가지 않았는지 본다. 지도 점검이 없으면(tippecanoe 없음) 판정 자료 없음
    # 찾기(11회차 D1·D4·D6): {node, text}. 그 글자로 찾으면 그 노드가 나오는가(names.sqlite search, 앱 searchQuery와 같은 접기: 소문자·가타카나→히라가나·빈칸·가운뎃점 뺌, 한 글자 토큰)
    # 운행 계통(11회차 F3): {service, text}. 그 글자로 찾으면 그 운행 계통이 나오는가(さいきょう → 埼京線)
    if k=='search':
        f_=' '.join(ch for ch in ''.join(chr(ord(x)-0x60) if 0x30A1<=ord(x)<=0x30F6 else chr(ord(x)-0xFEE0) if 0xFF10<=ord(x)<=0xFF19 or 0xFF41<=ord(x)<=0xFF5A else x for x in c['text'].lower()) if not ch.isspace() and ch not in '・·')
        t_,i_=('service',c['service']) if c.get('service') else ('line',c['line']) if c.get('line') else ('node',c['node'])
        return any(r_[0]==i_ for r_ in n.execute("select entity_id from search where search match ? and entity_type=?",('"'+f_.replace('"','""')+'"',t_)))
    # 같은 노선 칸 끝 틈(11회차 D7): {node, e1: [a, b], e2: [a, b], m?}. 두 끝 노드로 고른 두 칸의 배포 선형(edge_shape) 끝 가운데 그 노드 쪽 끝 사이가 m(기본 1.5) m 안인가.
    # edge_shape는 소수 5자리(약 1 m) 부호라 1.5 m를 문턱으로 둔다
    if k=='endgap':
        def _sh(ab_):
            r_=m.execute('select s.polyline,e.from_node from edge e join edge_shape s on s.edge_id=e.id where (e.from_node=? and e.to_node=?) or (e.from_node=? and e.to_node=?)',(ab_[0],ab_[1],ab_[1],ab_[0])).fetchone()
            if not r_:return None
            out_=decode_polyline(r_[0])
            return out_[0] if r_[1]==c['node'] else out_[-1]
        p1_,p2_=_sh(c['e1']),_sh(c['e2'])
        if not p1_ or not p2_:return False
        return math.hypot((p1_[0]-p2_[0])*110570,(p1_[1]-p2_[1])*111320*math.cos(math.radians(p1_[0])))<=c.get('m',1.5)
    # 계통 이름 읽기(11회차 보완 1): {route, kana}. 그 계통의 기본 일본어 이름 행 읽기
    # 운행 계통 이름 읽기(11회차 F3): {service, kana}. 그 운행 계통의 기본 일본어 이름 행 읽기
    if k=='rkana':
        b_=base('service',c['service'],'ja') if c.get('service') else base('route',c['route'],'ja')
        return bool(b_) and b_[2]==c['kana']
    # 지도 타일 끝 틈(11회차 1차 동결 재계산 F1·F2): {node, e1: [a, b], e2: [a, b], m?}. 두 끝 노드로 고른 현행 칸 e1의 그 노드 쪽 z14 타일 끝이
    # 현행 칸 e2의 z14 타일 선에서 m(기본 1) m 안인가. 선형 검사 결과(check_geometry.json의 tile_gap)를 읽는다. 결과가 없으면 판정 자료 없음
    # 지도 타일 선 끝(11회차 1차 동결 재계산 F1): {node, a, b, m?}. 그 두 노드 사이 현행 칸의 그 노드 쪽 z14 끝이 제 배포 선형(edge_shape) 끝에서 m(기본 2) m 안인가.
    # 타일을 만들 때 경계를 역 점으로 옮긴 칸(판 2026-12-31.3)은 옮긴 선의 끝과 견준다. 옮긴 끝이 역 점에 오는지는 enddot이 본다.
    # 옛 자리 노드가 지금 역 점으로 묶여 그 노드 쪽이 아닌 끝을 잇던 칸은 선 끝이 역 점까지 갔다 되돌아왔다(岡田 87 m). 결과(check_geometry.json의 tile_end)가 없으면 판정 자료 없음
    if k=='tileend':
        TE_=_doc('check_geometry.json').get('tile_end')
        if not TE_:return None
        ok_=[];ML_=_doc('map_lines.json') or {};mv_=ML_.get('source') or {}
        for e_,a_,b_,s_ in m.execute('select e.id,e.from_node,e.to_node,s.polyline from edge e join edge_shape s on s.edge_id=e.id'):
            if {a_,b_}!={c['a'],c['b']} or e_ not in TE_:continue
            out_=ML_['raw'][e_] if e_ in mv_ else decode_polyline(s_,order='lonlat')
            j_=0 if a_==c['node'] else 1;p1_=TE_[e_][j_];p2_=out_[0 if j_==0 else -1]
            ok_.append(math.hypot((p1_[0]-p2_[0])*111320*math.cos(math.radians(p1_[1])),(p1_[1]-p2_[1])*110570)<=c.get('m',2.0))
        return bool(ok_) and any(ok_)
    # 지도 타일 선 끝 바늘(11회차 독립 전수 점검 G1): {node, a, b, m?}. 그 두 노드 사이 현행 칸의 그 노드 쪽 z14 끝에서 선이 m(기본 25) m 넘게 지나쳤다
    # 120도 넘게 꺾여 되돌아오는 바늘이 없는가. 선형 검사 결과(check_geometry.json의 tile_back·tile_end)를 읽는다. 결과가 없으면 판정 자료 없음
    if k=='tileback':
        CG_=_doc('check_geometry.json')
        if not CG_.get('tile_end') or 'tile_back' not in CG_:return None
        es_=[e_ for e_ in _between(c['a'],c['b']) if e_ in CG_['tile_end']]
        return bool(es_) and all((CG_['tile_back'].get(f"{c['node']}|{e_}") or [0])[0]<=c.get('m',25.0) for e_ in es_)
    # 지도 역 묶음 대표 점(11회차 독립 전수 점검 I1): {group, node, ja, m?}. z14 station 층에서 그 묶음 점의 대표 노드가 node이고 일본어 이름표가 ja이며,
    # 점이 그 노드 좌표에서 m(기본 50) m 안인가. 선형 검사 결과(check_geometry.json의 tile_station)를 읽는다. 결과가 없으면 판정 자료 없음
    if k=='tilestation':
        TS_=_doc('check_geometry.json').get('tile_station')
        if not TS_:return None
        r_=TS_.get(c['group']);q_=POS.get(c['node'])
        if not r_ or not q_ or r_[0]!=c['node'] or r_[3]!=c['ja']:return False
        return math.hypot((r_[1]-q_[1])*111320*math.cos(math.radians(q_[0])),(r_[2]-q_[0])*110570)<=c.get('m',50.0)
    # 폐역 점(옮긴 역의 옛 자리): {node, lat, lon, m?}. z14 station 층에 node가 대표인 폐역 점이 있고 그 자리에서 m(기본 50) m 안인가.
    # 선형 검사 결과(check_geometry.json의 tile_closed)를 읽는다. 결과가 없으면 판정 자료 없음
    if k=='closeddot':
        TC_=_doc('check_geometry.json').get('tile_closed')
        if not TC_:return None
        r_=TC_.get(c['node'])
        return bool(r_) and math.hypot((r_[0]-c['lon'])*111320*math.cos(math.radians(c['lat'])),(r_[1]-c['lat'])*110570)<=c.get('m',50.0)
    # 간접환승 선 끝(11회차 핫픽스): {a, b, m?}. z14 walk 선(rail.pmtiles·rail-osm.pmtiles) a–b의 두 끝이 그 역 지도 표식(hubnode 또는 역 묶음 점)에서 m(기본 5) m 안인가.
    # 선형 검사 결과(check_geometry.json의 walk_end)를 읽는다. 결과가 없으면 판정 자료 없음
    if k=='walkend':
        WE_=_doc('check_geometry.json').get('walk_end')
        if not WE_:return None
        v_=WE_.get(f"{c['a']}|{c['b']}")
        return v_ is not None and v_<=c.get('m',5.0)
    # 선 끝 L자 이음(11회차 핫픽스): {node, a, b, m?}. 그 두 노드 사이 칸의 그 노드 쪽 끝을 갈고리 다듬기로 자른 뒤 역 점까지 이은 길이가 m(기본 30) m 안인가(다듬지 않았으면 통과).
    # 지도 점검(build/map_audit.json의 hook_trimmed)을 읽는다. 지도 점검이 없으면 판정 자료 없음
    if k=='hookoff':
        MA_=_doc('map_audit.json')
        if not MA_:return None
        es_=set(_between(c['a'],c['b']))
        if not es_:return False
        return all(x_['offset_m']<=c.get('m',30.0) for x_ in MA_['hook_trimmed'] if x_['edge'] in es_ and x_['node']==c['node'])
    # 선로 접속 지키기(v1.3.0): {pair: 「역 묶음|노선|노선」, m}. 선로로 이어지는 두 노선의 그린 선이 그 역에서 m m 안인가. 지도 점검(map_audit.json의 link_gap)을 읽는다
    if k=='linkgap':
        MA_=_doc('map_audit.json')
        if not MA_:return None
        v_=MA_.get('link_gap',{}).get(c['pair'])
        return v_ is not None and v_[1]<=c['m']
    # 없는 합류(v1.3.0): {node, a, b}. a–b 칸의 node 쪽 끝을 선로로 이어지지 않는 노선 위로 15 m 넘게 덧긋지 않았는가 (map_audit.json의 join_far)
    if k=='falsejoin':
        MA_=_doc('map_audit.json')
        if not MA_:return None
        es_=set(_between(c['a'],c['b']))
        return bool(es_) and not any(x_['edge'] in es_ and x_['node']==c['node'] and x_['kind']=='false' for x_ in MA_.get('join_far',[]))
    # 전국 선형 규칙(DESIGN §7.2): {rule, node?, line?, a?, b?}. 지도 점검(map_audit.json)의 그 규칙에 그 역(·그 두 노드 사이 칸)이 걸리지 않았는가. 역이나 칸이 없어졌으면 남음이다
    if k=='maprule':
        MA_=_doc('map_audit.json')
        if c['rule'] not in MA_:return None
        es_=set(_between(c['a'],c['b'])) if c.get('a') else None
        if es_ is not None and not es_ or c.get('node') and c['node'] not in NODES:return False
        # 감사 결과만 읽으면 감사가 놓친 결함은 함께 통과한다. 그린 선과 점을 따로 잰 값(shape.py)도 본다
        sh_=_shapes()
        if sh_ is None:return None
        if getattr(sh_,c['rule'])(node=c.get('node'),edges=sorted(es_ or ())):return False
        return not any((es_ is None or es_&({x_.get('edge'),x_.get('other')}|set(x_.get('edges',())))) and (not c.get('node') or c['node'] in (x_.get('node'),x_.get('other')) or 'node' not in x_) and c.get('line') in (None,x_.get('line')) for x_ in MA_[c['rule']])
    # 함께 있던 날의 노선 이음(v1.4.0): {node, lines: [노선, 노선], m}. 두 노선이 그 역에 함께 있던 모든 날에 그린 선끼리 m m 안에서(그날의 다른 선을 거쳐서라도) 이어지는가. shape.py가 따로 잰다
    if k=='linkday':
        sh_=_shapes()
        return None if sh_ is None else sh_.link_days(c['node'],*c['lines'],c['m'])==[]
    # 본선의 꺾임(v1.4.0): {node, a, b, deg}. a–node 칸과 node–b 칸을 이어 달릴 때 만나는 자리의 꺾임이 deg° 안인가(접속 곡선 쪽으로 튀지 않는다)
    if k=='linebend':
        sh_=_shapes()
        if sh_ is None:return None
        x_,y_=_between(c['a'],c['node']),_between(c['node'],c['b'])
        return bool(x_ and y_) and min(sh_.bend(c['node'],p_,q_) for p_ in x_ for q_ in y_)<=c['deg']
    # 이웃 칸의 끝(v1.4.0): {node, a, b, m}. a–node 칸과 node–b 칸의 끝점이 m m 안에서 만나는가. 두 선이 옆으로 나란히 겹쳐 있으면 linkday는 이어진 것으로 보므로 끝점을 따로 잰다
    if k=='edgejoin':
        sh_=_shapes()
        if sh_ is None:return None
        x_,y_=_between(c['a'],c['node']),_between(c['node'],c['b'])
        return bool(x_ and y_) and min(sh_.ends_apart(c['node'],p_,q_) for p_ in x_ for q_ in y_)<=c['m']
    # 이어 탄 두 칸(v1.4.0): {node, a, b, m}. a–node 칸과 node–b 칸만 그렸을 때 두 선이 m m 안에 닿는가. linkday와 달리 셋째 칸이 메운 틈도 끊긴 것으로 센다(泉佐野). node는 역 하나나 [a 쪽, b 쪽] 두 노드
    if k=='ridejoin':
        sh_=_shapes();n1_,n2_=c['node'] if isinstance(c['node'],list) else (c['node'],)*2
        if sh_ is None:return None
        x_,y_=_between(c['a'],n1_),_between(n2_,c['b'])
        return bool(x_ and y_) and any(sh_.apart(p_,q_,c['m']) for p_ in x_ for q_ in y_)
    # 칸의 끝과 역 점(v1.4.0): {node, a, m}. node–a 칸의 끝이 그 역의 점에서 m m 안인가
    if k=='enddot':
        sh_=_shapes();es_=_between(c['node'],c['a'])
        return None if sh_ is None else bool(es_) and all(sh_.end_dot(e_,c['node'])<=c['m'] for e_ in es_)
    # 선 끝의 갈고리(v1.4.0): {node, a, deg}. node–a 칸이 node에서 40 m 안에 deg° 넘게 꺾이지 않는가
    if k=='endhook':
        sh_=_shapes();es_=_between(c['node'],c['a'])
        return None if sh_ is None else bool(es_) and all(sh_.hook(e_,c['node'])<=c['deg'] for e_ in es_)
    # 되꺾임·불룩함(v1.4.0): {nodes: [역, 역, …]}. 그 역들을 차례로 잇는 칸을 한 선으로 보아 100° 넘는 되꺾임도, 옆으로 나갔다 되돌아오는 불룩함도 없는가
    if k=='nokink':
        sh_=_shapes();ch_=[(_between(a_,b_),a_) for a_,b_ in zip(c['nodes'],c['nodes'][1:])]
        return None if sh_ is None else all(e_ for e_,_ in ch_) and not sh_.kink([(e_[0],n_) for e_,n_ in ch_])
    # 남의 선로(DESIGN §7.2 ①): {a, b, other, m?}. a–b 칸의 배포 선형이 노선 other의 현행 칸과 m(기본 60) m 넘게 겹치지 않는가
    if k=='notshared':
        es_=_between(c['a'],c['b']);ot_={e_ for (e_,) in m.execute("select edge_id from edge_attr where line_id=? and valid_to='ongoing'",(c['other'],))}
        sh_={e_:[tuple(q_) for q_ in decode_polyline(g_,order='lonlat')] for e_,g_ in m.execute('select edge_id,polyline from edge_shape') if e_ in ot_ or e_ in es_}
        own_={e_:{'own'} for e_ in es_ if e_ in sh_ and e_ not in ot_}
        return bool(own_) and not any(v_>=c.get('m',60) for v_ in shared_pairs(sh_,{**{e_:{'other'} for e_ in ot_ if e_ in sh_},**own_}).values())
    if k=='tilegap':
        TG_=_doc('check_geometry.json').get('tile_gap')
        if not TG_:return None
        def _es(ab_):return _between(*ab_)
        g_=[TG_[f"{c['node']}|{x_}|{y_}"] for x_ in _es(c['e1']) for y_ in _es(c['e2']) if f"{c['node']}|{x_}|{y_}" in TG_]
        return bool(g_) and min(g_)<=c.get('m',1.0)
    # 지도 타일 길이(11회차 D2): {a, b, km}. 그 두 노드 사이 현행 칸 하나가 z14 타일(rail.pmtiles·rail-osm.pmtiles)에 있고 잰 길이가 km ±0.15 안인가.
    # 컴파일이 분기점을 끼워 나눈 칸이 타일에서 빠지거나 원래 칸이 나누기 전 길이로 그려지면 어긋난다. 선형 검사 결과(check_geometry.json의 tile_km)가 없으면 판정 자료 없음
    if k=='tilelen':
        TK_=_doc('check_geometry.json').get('tile_km')
        if not TK_:return None
        es_=_between(c['a'],c['b'])
        # 같은 두 끝의 칸이 여럿일 수 있다(옛 선로 칸, 연락선을 합친 칸). 현행 칸 하나가 그 길이로 있으면 된다
        return any(e_ in TK_ and abs(TK_[e_]-c['km'])<=.15 for e_ in es_)
    if k=='mapclean':
        MA_=_doc('map_audit.json')
        if not MA_:return None
        if c.get('a'):
            es_=_between(c['a'],c['b'])
            sk_={(x['edge'],x['node']) for x in MA_.get('join_osm_skipped',[])};od_=set(MA_.get('osm_drawn',[]))
            return bool(es_) and all(n_ not in od_ or (e_,n_) in sk_ for e_ in es_ for n_ in (c['a'],c['b']))
        # osm: OSM 선에만 서는 승강장. 점과 연결선 모두 rail-osm에 있어 rail.pmtiles에는 OSM 좌표가 없다 (판 2026-12-29.9)
        return MA_.get('platform_on',{}).get(f"{c['node']}|{c.get('line') or ''}") in ('line','off','osm')
    # 화면 전수 검사(tools/dev/screen_check.py, 9회차 X): {checks: [S.. 제목], ids}. 렌더 JSON을 읽은 결과가 이 판(master.sqlite)보다 새로울 때만 판정한다.
    # 렌더는 빌드에 들지 않아 결과가 없거나 옛 판의 것이면 판정 자료 없음이다
    if k=='screen':
        p_=os.path.join(B,'screen_check.json')
        if not os.path.exists(p_) or os.path.getmtime(p_)<os.path.getmtime(os.path.join(B,'master.sqlite')):return 'SCREEN'
        S_=json.load(open(p_,encoding='utf-8'))
        # 일부 계통만 그렸으면(RENDER_ONLY) 그리지 않은 계통의 사례는 판정하지 않는다. 검사 제목이 바뀐 사례는 판정 자료 없음이다
        if not {i for i in c['ids'] if i.startswith('r_')}<=set(S_.get('_routes',())):return 'SCREEN'
        if any(f"put('{h}'" not in _SCRSRC for h in c['checks']):return None
        hit=[h for h in c['checks'] if set(c['ids'])&set(S_.get(h,{}).get('ids',[]))]
        return not hit
    # 열람 전용 역 읽기(10회차 D3): 그 계통(·열람 전용 ID aid)의 열람 전용 역 일본어 행이 그 이름·읽기인가
    if k=='archkana':
        q_='select id from archive_stop where route_id=?'+(' and id=?' if c.get('aid') else '')
        return any(r[0]=='ja' and r[1]==c['name'] and r[2]==c['kana'] for (i_,) in m.execute(q_,(c['route'],)+((c['aid'],) if c.get('aid') else ())) for r in NM['archive',i_])
    # 10회차 G2 새 판정. linkstart: 계통 이음 행의 시작 {route, node, other_line, link_kind?, valid_from} (시작이 범위면 그 범위와 같아야 함, 宮福線 福知山),
    # noarchive: 그 계통(route)에 그 이름(name)의 열람 전용 역이 없음(다른 노선 정류장이 번진 중복, 北九州線 折尾 뒤), pref: 노드의 도도부현 {node, pref}
    if k=='linkstart':
        return any(r_[2]==c.get('link_kind',r_[2]) and r_[0]==c['other_line'] and r_[6]==c['valid_from'] for r_ in LNK[c['route'],c['node']])
    if k=='noarchive':return not any(rt==c['route'] for rt,a,b,km in ARCH[c['name']])
    if k=='pref':return str((m.execute('select pref from node where id=?',(c['node'],)).fetchone() or [None])[0])==str(c['pref'])
    # 11회차 S3 새 판정. linkrow: 그 계통 그 역에 상대 노선(other_line)·계통(other_route?)·종류(link_kind?)의 이음 행이 기간 그대로(valid_from, valid_to) 하나 있음.
    # 근거 표 행이 선로 연결 행을 자르거나 다른 계통이 끝 역 판정을 바꿔 시작·끝이 옮겨진 것을 잡는다(王寺 和歌山線 1972-03-15, 伊勢中川 1959-11-19~)
    if k=='linkrow':
        if any((not c.get('other_line') or r_[0]==c['other_line']) and (not c.get('other_route') or r_[1]==c['other_route']) and (not c.get('link_kind') or r_[2]==c['link_kind'])
               and r_[6]==c['valid_from'] and r_[7]==c['valid_to'] for r_ in LNK[c['route'],c['node']]):return True
        # 옛 확장 노드의 연결은 상대 노선 계통의 끝 노드 행으로 옮겨 갔다(5번 결정 재구성)
        # 다음 역이 바뀌는 날 나뉜 행(같은 상대·종류)은 이어 붙여 기간을 견준다 (白新線 大形 1957·東新潟 1958 개업)
        for x_ in _alt_nodes(c):
            iv_=sorted((r_[6],r_[7]) for r_ in LNK[c['route'],x_] if (not c.get('other_line') or r_[0]==c['other_line']) and (not c.get('other_route') or r_[1]==c['other_route']) and (not c.get('link_kind') or r_[2]==c['link_kind']))
            mg_=[]
            for a_,b_ in iv_:
                if mg_ and mg_[-1][1]==a_:mg_[-1]=(mg_[-1][0],b_)
                else:mg_.append((a_,b_))
            if (c['valid_from'],c['valid_to']) in mg_:return True
        return False
    # 11회차 S3 새 판정. reverse: 그날(day) 그 계통 그 역의 끝 역 이어짐(continue, 상대 노선 other_line, 다음 역 next?)에 스위치백 표식 기간(route_link_reverse)이 걸림(reverse true) 또는 이어짐은 있고 표식이 없음(false)
    if k=='reverse':
        rs=[r_ for r_ in m.execute("select l.seq,l.next_stop_node,l.valid_from,l.valid_to from route_link l join route_stop s on s.route_id=l.route_id and s.seq=l.seq where l.route_id=? and s.node_id=? and l.other_line_id=? and l.kind='continue'",(c['route'],c['node'],c['other_line']))
            if _on((r_[2],r_[3]),c['day']) and (not c.get('next') or r_[1]==c['next'])]
        hit=[r_ for r_ in rs if any(_on((f_,t_),c['day']) for f_,t_ in m.execute('select valid_from,valid_to from route_link_reverse where route_id=? and seq=? and other_line_id=? and next_stop_node is ?',(c['route'],r_[0],c['other_line'],r_[1])))]
        return bool(hit) if c['reverse'] else bool(rs) and not hit
    # 11회차 F1 새 판정. parstart: 그 계통의 상대 노선(other_line) 병주 토막 가운데 가장 이른 시작이 valid_from (날짜 모름 화면의 병주 시작,
    # 1950 전에 끝나 뺀 앞 토막의 시작을 첫 토막이 이어받음. 阪神なんば線 大物 1928, 日豊本線 小倉 1902)
    if k=='parstart':
        v_=[f_ for (f_,) in m.execute('select valid_from from route_parallel where route_id=? and other_line_id=?',(c['route'],c['other_line']))]
        return bool(v_) and min(f_ or '0000' for f_ in v_)==(c['valid_from'] or '0000')
    # parend: 그날(day) 그 계통의 상대 노선(other_line) 병주 토막에서 들거나 나는 줄의 다음 역(next)과 끝 역(end)이 이 값이다
    # (상대 계통을 이어 붙여 만든 경로가 이미 있던 끝 역을 바꾼 것을 잡는다, 2026-11-30)
    if k=='parend':
        rs=[r_ for r_ in m.execute('select in_next_stop,in_terminal,out_next_stop,out_terminal,valid_from_lo,valid_to_hi from route_parallel where route_id=? and other_line_id=?',(c['route'],c['other_line'])) if r_[4]<=c['day']<r_[5]]
        return any((c['next'],c['end']) in ((r_[0],r_[1]),(r_[2],r_[3])) for r_ in rs)
    # archorder: 그 계통(route)의 열람 전용 역을 앱처럼 계통 순번(seq) 순으로 읽었을 때 이름(names)이 그 차례로 나온다 (같은 자리 순서, 2026-11-17 志度線 瓦町 앞)
    # 9회차 DB-02 새 판정. svcstop: 운행 계통(service)의 판(edition) 정차 목록에 그 노드(node)가 있음. 같은 역의 옛 자리·새 자리가 함께 들어야 이전 전 날짜에 통과로 그리지 않는다
    if k=='svcstop':return (c['service'],edition_on(c['service'],c['day']),c['node']) in SVST
    # svcpass: 그 판의 열차가 지나치는 역. 정차 목록에 있으면 안 되고, 판 자체는 있어야 한다
    if k=='svcpass':
        ed=edition_on(c['service'],c['day'])
        return (c['service'],ed,c['node']) not in SVST and any(x[0]==c['service'] and x[1]==ed for x in SVST)
    # svcend: 그 판의 경로 토막이 이 역에서 시작하거나 끝남(정차 행이 없는 전 역 정차 계통의 끝 역·되돌이 역)
    if k=='svcend':return (c['service'],edition_on(c['service'],c['day']),c['node']) in SVEND
    # svcspan: 그날(day)의 판의 시작·끝이 적은 글(valid_from, valid_to) 그대로다. 선로가 열린 날이나 자신 없는 날이 정확한 날로 되돌아가는 것을 잡는다. none이면 그날 다니는 판이 없어야 한다
    if k=='svcspan':
        ed=edition_on(c['service'],c['day'])
        if c.get('none'):return ed is None and bool(SVED.get(c['service']))
        r_=m.execute('select valid_from,valid_to from service_edition where service_id=? and edition=?',(c['service'],ed)).fetchone() if ed is not None else None
        return bool(r_) and all(c.get(f_,v_)==v_ for f_,v_ in zip(('valid_from','valid_to'),r_))
    # svcgone: 뺀 운행 계통. 표에 없고, 공개됐던 ID라 묘비 행이 있다
    if k=='svcgone':return not m.execute('select 1 from service where id=?',(c['service'],)).fetchone() and bool(m.execute("select 1 from id_redirect where old_id=? and mode='tombstone'",(c['service'],)).fetchone())
    if k=='archorder':
        got=[r[1] for (i_,) in m.execute('select id from archive_stop where route_id=? order by seq is null,seq,rowid',(c['route'],)) for r in NM['archive',i_] if r[0]=='ja' and not r[3] and not r[4] and not r[5] and r[1] in c['names']]
        return got==c['names']
    # 12회차 3차 새 판정. seasonoff: 그 칸(a–b, 노선 line)의 계절 운휴(season_off) 행 가운데 시작·끝이 그대로(valid_from, valid_to)인 행이 있음.
    # 해마다 운휴 공지로 좁힌 연도별 값이 규칙 값(여러 해 범위)으로 되돌아가는 것을 잡는다(叡山ケーブル 2006~2015 12월 운휴, 2026-12-16)
    if k=='seasonoff':
        return any(f_==c['valid_from'] and t_==c['valid_to'] for f_,t_ in m.execute('select s.valid_from,s.valid_to from season_off s join edge e on e.id=s.edge_id where s.line_id=? and ((e.from_node=? and e.to_node=?) or (e.from_node=? and e.to_node=?))',(c['line'],c['a'],c['b'],c['b'],c['a'])))
    # 12회차 2차 동결 독립 감사 1회차 새 판정. gauge: 그 노선(line)·구간(from_node·to_node, 둘 다 null이면 노선 전체)의 궤간 행(line_gauge) 가운데
    # 궤간(gauge)·시작(valid_from)·끝(valid_to)이 그대로인 행이 있음. absent면 그 행이 없어야 한다(飯坂東線 노선 전체 두 궤간 겹침, 2026-12-17)
    if k=='gauge':
        hit=any(g_==c['gauge'] and f_==c.get('valid_from') and t_==c['valid_to'] for g_,f_,t_ in m.execute('select gauge,valid_from,valid_to from line_gauge where line_id=? and from_node is ? and to_node is ?',(c['line'],c.get('from_node'),c.get('to_node'))))
        return not hit if c.get('absent') else hit
    # 14회차 핫픽스 새 판정. owndot: {node, line, m?} 그 노드에 서는 그 노선의 z14 선에서 m(기본 50) m 안에 폐선을 끈 화면·켠 화면 모두 보이는 제 점(숨기지 않은 역 점·승강장 점·통합 노드)이
    # 있는가. 선형 검사 결과(check_geometry.json의 own_dot)를 읽는다. 결과가 없으면 판정 자료 없음.
    # shsplit: {a, b} 두 노드가 모두 환승역 배치(station_platform)에 들고 서로 다른 배치다(神戸三宮–三宮처럼 이름이 다른 역 묶음은 따로).
    # nosh: {node} 그 노드는 환승역 배치에 들지 않는다(松田: extra 노선만 서는 노드는 보완하지 않음)
    if k=='owndot':
        OD_=_doc('check_geometry.json').get('own_dot')
        if not OD_:return None
        v_=OD_.get(f"{c['node']}|{c['line']}")
        return v_ is not None and all(0<=x_<=c.get('m',50.0) for x_ in v_)
    if k=='shsplit':
        ha_={h_ for h_,n_ in m.execute('select hub_id,node_id from station_platform') if n_==c['a']};hb_={h_ for h_,n_ in m.execute('select hub_id,node_id from station_platform') if n_==c['b']}
        return bool(ha_) and bool(hb_) and not ha_&hb_
    if k=='nosh':return m.execute('select 1 from station_platform where node_id=?',(c['node'],)).fetchone() is None
    # nopos: 그 노드가 있고 좌표가 비어 있음(node_position lat null). 25 m 근거가 없어 수록을 보류한 노드(12회차 2차 동결 독립 감사 1회차 F1: 濁池·御所橋·宝沢乗降場, 2026-12-17)
    if k=='nopos':return c['node'] in NODES and c['node'] not in POS
    return None
ELIFE=collections.defaultdict(list)
for a,b,f_,t_,st_,lg_,r_ in m.execute('select e.from_node,e.to_node,l.valid_from,l.valid_to,l.status,l.legal_abolition,l.close_reason from edge e join edge_life l on l.edge_id=e.id'):ELIFE[frozenset((a,b))].append((f_,t_,st_,lg_,r_))
EERA=collections.defaultdict(list)
for a,b,l,km in m.execute('select e.from_node,e.to_node,k.line_id,k.km from edge e join edge_km_era k on k.edge_id=e.id'):EERA[frozenset((a,b)),l].append(km)
EKP=collections.defaultdict(list)
for a,b,l,mm,u_ in m.execute("select e.from_node,e.to_node,p.line_id,p.m,p.valid_to from edge e join edge_km_period p on p.edge_id=e.id where p.source='km_era_period'"):EKP[frozenset((a,b)),l].append((mm/1000,u_))
RFIRST={rt:x for rt,x in m.execute('select route_id,node_id from route_stop where seq=0')}
SVED={}
for r_ in m.execute('select service_id,edition,valid_from_lo,valid_from_hi,valid_to_lo,valid_to_hi from service_edition'):SVED.setdefault(r_[0],[]).append(tuple(r_[1:]))
def edition_on(service,day):
    """그날의 판 번호. 확실한 판이 먼저, 없으면 시기 불확실 판. 차례 번호로 가리키면 앞 판을 더하거나 뺄 때 사례가 딴 판을 본다"""
    rows=SVED.get(service,[])
    return next((e for e,_,b,c_,_ in rows if b<=day<c_),next((e for e,a,_,_,d_ in rows if a<=day<d_),None))
SVST={tuple(r_) for r_ in m.execute('select service_id,edition,node_id from service_stop')}
_SCRSRC=open(os.path.join(ROOT,'tools','dev','screen_check.py'),encoding='utf-8').read()
SVEND={tuple(r_) for r_ in m.execute('select service_id,edition,from_node from service_part union select service_id,edition,to_node from service_part')}
# 사례가 가리키는 ID가 이 판에도 옛 ID(id_redirect)에도 없으면 판정이 늘 통과하거나 늘 실패한다. 노드를 나누거나 합칠 때 사례도 옮겼는지 본다.
# 지운 노드를 보는 absent와 옛 묶음에서 빠진 열람 전용 ID를 적은 normal 사례는 뺀다
_IDS=set(NODES)|{r[0] for t_ in('line','route','operator','edge','hub','archive_stop','archive_line','service') for r in m.execute(f'select id from {t_}')}
# 옛 ID(id_redirect)를 가리키는 사례는 통과시킨다
_RED={r[0] for r in m.execute('select old_id from id_redirect')}
_IDP=re.compile(r'^(?:n|l|r|o|e|a|s)_[0-9a-z_]+$')
def _strs(x):
    if isinstance(x,str):yield x
    elif isinstance(x,dict):
        for v in x.values():yield from _strs(v)
    elif isinstance(x,list):
        for v in x:yield from _strs(v)
GONE=sorted({(c['id'],c['kind'],x) for c in C if c['kind']!='absent' and not c.get('normal') for x in _strs(c) if _IDP.match(x) and x not in _IDS and x not in _RED})
# 사례표에는 지금 지켜야 하는 판정만 둔다 (9회차 규칙 정리 2026-12-04). 판정 내용(kind와 대상·기대 값)이 같은 사례가 둘이면 같은 것을 두 번 판정하는 것이라
# 하나로 합치고 지적 번호를 same_as에 적는다. normal 칸(규칙상 정상으로 닫은 사례)은 판정하지 않는 기록이라 docs/research/regression-cases-archive.json으로 옮긴다
_META={'id','round','cause','cat','basis','note','note_r3','was_normal','same_as','normal'}
def _ckey(c):return json.dumps({k:v for k,v in c.items() if k not in _META and not (c['kind'] in ('name','stop','moved','mark') and v is None)},ensure_ascii=False,sort_keys=True)
_seen={};DUPC=[]
for c in C:
    k_=_ckey(c)
    if k_ in _seen:DUPC.append((_seen[k_],c['id'],c['kind']))
    else:_seen[k_]=c['id']
NORMC=[c['id'] for c in C if c.get('normal')]
res=[];cnt=collections.Counter();by=collections.defaultdict(collections.Counter)
for c in C:
    j=None if c.get('normal') else judge(c)
    # 상태: fixed 고쳐짐, open 남음, normal 규칙상 정상, watch 감시 중(확인 목록 검사에 아직 걸림), screen 화면 시험 몫(렌더 결과가 이 판 것이 아님),
    # noext 원자료 없음(audit_ext를 못 돌린 체크아웃), skip 판정 자료 없음(검사 열쇠가 사라짐 등: 엄격 모드에서 실패)
    st='normal' if c.get('normal') else {'WATCH':'watch','SCREEN':'screen','NOEXT':'noext'}.get(j,'normal') if isinstance(j,str) else {True:'fixed',False:'open',None:'skip'}[j]
    cnt[c['round'],st]+=1;by[c.get('cause') or c.get('cat') or '-'][st]+=1
    res.append(dict(c,state=st,**({'normal':j} if st=='normal' and isinstance(j,str) else {})))
json.dump(dict(count={f'{a}회차 {b}':v for (a,b),v in sorted(cnt.items())},by_cause={k:dict(v) for k,v in sorted(by.items())},
               open=[r for r in res if r['state']=='open'],normal=[r for r in res if r['state']=='normal'],watch=[r for r in res if r['state']=='watch'],
               skip=[r for r in res if r['state']=='skip']),open(os.path.join(B,'regression.json'),'w',encoding='utf-8'),ensure_ascii=False,indent=0)
for k,v in sorted(by.items()):
    if v['open']:print(k,dict(v))
op=sum(v for (a,b),v in cnt.items() if b=='open')
STRICT=os.environ.get('NORIORI_AUDIT_STRICT')=='1'
tot=lambda s_:sum(v for (a,b),v in cnt.items() if b==s_)
# 확인 목록에 걸린 채 받아들인 감시 사례(cases.json 감시_목록, 같은 번호가 두 사례면 두 번 적는다). 여기 없는 사례가 걸리면 실패다. 수가 아니라 목록으로 견줘
# 원자료가 없어 감시 사례 몇이 판정되지 않는 체크아웃에서도 새로 걸린 것이 드러난다. 풀린 사례는 목록에서 뺀다
WATCHED=collections.Counter(json.load(open(os.path.join(HERE,'cases.json'),encoding='utf-8'))['감시_목록'])
_watch=collections.Counter(r['id'] for r in res if r['state']=='watch')
WNEW=sorted((_watch-WATCHED).elements());WGONE=sorted((WATCHED-_watch).elements()) if not NOEXT else []
if GONE:print('없는 ID를 가리키는 사례',len(GONE),GONE[:8])
if DUPC:print('판정 내용이 같은 사례(하나로 합치고 same_as에 번호를 적을 것)',len(DUPC),DUPC[:8])
if NORMC:print('normal 칸이 있는 사례(docs/research/regression-cases-archive.json으로 옮길 것)',len(NORMC),NORMC[:8])
if tot('skip'):print('판정 자료 없는 사례',[r['id'] for r in res if r['state']=='skip'][:8])
if WNEW:print('감시_목록에 없는데 확인 목록에 걸린 사례',len(WNEW),WNEW)
if WGONE:print('풀린 감시 사례(감시_목록에서 뺄 것)',len(WGONE),WGONE)
print(f"회귀 대조 {len(C)}사례: 남음 {op} (1회차 {cnt[1,'open']}·2회차 {cnt[2,'open']}), 고쳐짐 {tot('fixed')}, 감시 중 {tot('watch')}(기준 {sum(WATCHED.values())}), 화면 시험 몫 {tot('screen')}, 원자료 없음 {tot('noext')}, 판정 자료 없음 {tot('skip')}, 규칙상 정상 {tot('normal')} ({'엄격' if STRICT else '보고만'})")
if STRICT and (op or GONE or DUPC or NORMC or tot('skip') or WNEW):sys.exit(1)
