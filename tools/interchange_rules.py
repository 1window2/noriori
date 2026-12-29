#!/usr/bin/env python3
"""노면전차와 환승역의 상시 감사 (DESIGN §2.9·§7.5). 완성된 DB와 원본 표만 보고 지적할 행을 돌려준다. 거는 곳은 tools/audit_db.py(K305~K309), 시험은 tools/test_interchange_rules.py.

특정 도시의 예외를 코드에 두지 않는다. 사실이 다른 곳은 까닭과 함께 data/overrides/invariant_exceptions.json에 적고, 쓰이지 않는 행도 지적한다."""
import collections,math,re,unicodedata

FAR='9999-12-31'
NEAR_M=300
_FOLD=str.maketrans({'ヶ':'ケ','ヵ':'ケ','之':'ノ','濱':'浜','澤':'沢'})
_PAREN=re.compile(r'[（(].*$')


def bare(name):
    """역 이름을 견줄 꼴로: 괄호 덧이름과 표기 흔들림을 걷는다"""
    return _PAREN.sub('',unicodedata.normalize('NFKC',name or '').translate(_FOLD)).replace('ノ','')


def metres(p,q):
    return math.hypot((p[1]-q[1])*math.cos(math.radians((p[0]+q[0])/2))*111320,(p[0]-q[0])*110950)


class Net:
    """규칙들이 함께 보는 표. master·names는 완성된 DB의 연결, day는 오늘(그날 다니는 것만 현행)이다"""
    def __init__(self,master,names,day):
        self.m,self.names_db,self.day=master,names,day
        self.on=lambda lo,hi:(lo or '0000')<=day<(hi or FAR)
        self.group=dict(master.execute('select id,group_id from node'))
        self.type=dict(master.execute('select id,type from line'))
        self.line_of=dict(master.execute('select id,line_id from route'))
        self.names=collections.defaultdict(list)
        self.base={}
        for i,t,lo,hi,f,u in names.execute("select entity_id,text,valid_from_lo,valid_to_lo,valid_from,valid_to from name where entity_type='node' and lang='ja' and line_id is null"):
            if f is None and u in (None,'ongoing'):self.base[i]=t
            else:self.names[i].append((lo or '0000-01-01',hi or FAR,t))
        self.stood=collections.defaultdict(list)
        self.lines=collections.defaultdict(set)
        for r,n,lo,hi in master.execute('select route_id,node_id,valid_from_hi,valid_to_lo from route_stop where is_stop=1'):
            self.stood[n].append((lo or '0000-01-01',hi or FAR))
            if self.on(lo,hi):self.lines[n].add(self.line_of[r])
        self.spots=collections.defaultdict(list)
        for q in ('select node_id,lat,lon from node_position where lat is not null','select node_id,lat,lon from platform where lat is not null',
                'select node_id,lat,lon from platform_line where lat is not null'):
            for n,la,lo in master.execute(q):self.spots[n].append((la,lo))

    def name(self,node,day=None):
        day=day or self.day
        return next((t for a,b,t in self.names[node] if a<=day<b),self.base.get(node)) or ''

    def tram(self,node):return any(self.type[l]=='tram' for l in self.lines[node])

    def apart(self,a,b):
        return min((metres(p,q) for p in self.spots[a] for q in self.spots[b]),default=None)

    def near_pairs(self,limit=NEAR_M):
        """현행 노면전차 정류장과 다른 철도역이 limit m 안에 있는 쌍. 같은 노선이 두 곳에 다 서면 뺀다"""
        cells=collections.defaultdict(list)
        for n in self.lines:
            if not self.tram(n):
                for p in self.spots[n]:cells[int(p[0]*200),int(p[1]*200)].append(n)
        for t in sorted(self.lines):
            if not self.tram(t):continue
            seen=set()
            for p in self.spots[t]:
                for i in (-1,0,1):
                    for j in (-1,0,1):seen|=set(cells.get((int(p[0]*200)+i,int(p[1]*200)+j),()))
            for r in sorted(seen):
                gap=self.apart(t,r)
                if gap<=limit and not self.lines[t]&self.lines[r]:yield t,r,round(gap)


def ekimae_together(net,moved_old):
    """함께 영업한 마지막 날의 이름이 X와 X駅前(X前)인 두 역이 한 묶음. 옛 자리에서 옮겨 온 쌍(moved_old의 옛 노드)은 같은 역이라 뺀다"""
    by=collections.defaultdict(list)
    for n in net.stood:by[net.group[n]].append(n)
    for g,nodes in sorted(by.items()):
        nodes.sort()
        for i,a in enumerate(nodes):
            for b in nodes[i+1:]:
                days=[(max(x[0],y[0]),min(x[1],y[1])) for x in net.stood[a] for y in net.stood[b] if max(x[0],y[0])<min(x[1],y[1])]
                if not days or {a,b}&moved_old:continue
                start,end=max(days,key=lambda d:d[1])
                last=max([start]+[d for n in (a,b) for lo,hi,_ in net.names[n] for d in (lo,hi) if start<d<end])
                x,y=sorted((bare(net.name(a,last)),bare(net.name(b,last))),key=len)
                if y in (x+'駅前',x+'前'):yield g,a,b,net.name(a,last),net.name(b,last),end


def eki_apart(net):
    """현행 정류장 「X駅」과 가까운 철도역 X가 다른 묶음. 「X駅」은 그 역 자체라 한 묶음이 규칙이다"""
    for t,r,gap in net.near_pairs():
        if bare(net.name(t))==bare(net.name(r))+'駅' and net.group[t]!=net.group[r]:yield t,r,net.name(t),net.name(r),gap


def unjudged(net,out):
    """가까운 현행 노면전차·철도 쌍인데 판정(한 묶음, 공식 환승, 도보환승, 살펴보고 뺀 표 out)이 없음"""
    known=set(out)
    for table in ('hub_pair','walk_pair'):
        known|={frozenset(x[:2]) for x in net.m.execute(f'select node_a,node_b,valid_from_lo,valid_to_hi from {table}') if net.on(x[2],x[3])}
    for t,r,gap in net.near_pairs():
        if net.group[t]!=net.group[r] and frozenset((t,r)) not in known:yield t,r,net.name(t),net.name(r),gap


def open_joints(net):
    """선로가 이어진 현행 노면전차 분기인데 그 두 노선을 이어 달리는 계통도 직통 띠도 없음. 묶음과 두 노선으로 센다"""
    joined=set()
    for owner,part in (('service_edition','service_part'),('through_corridor','through_corridor_part')):
        key=('service_id','edition') if owner=='service_edition' else ('id',)
        ref=('service_id','edition') if owner=='service_edition' else ('corridor_id',)
        live={x[:-2] for x in net.m.execute(f"select {','.join(key)},valid_from_lo,valid_to_hi from {owner}") if net.on(x[-2],x[-1])}
        runs=collections.defaultdict(list)
        for x in net.m.execute(f"select {','.join(ref)},seq,route_id,from_node,to_node from {part} order by {','.join(ref)},seq"):
            if x[:len(ref)] in live:runs[x[:len(ref)]].append(x[len(ref)+1:])
        for parts in runs.values():
            # 처음과 끝이 같은 역이면 도는 계통이라 마지막 부분에서 첫 부분으로도 이어 달린다
            ring=parts[:1] if net.group[parts[-1][2]]==net.group[parts[0][1]] else []
            for (r,_,at),(s,to,_) in zip(parts,parts[1:]+ring):
                for n in (at,to):joined.add((net.group[n],frozenset((net.line_of[r],net.line_of[s]))))
    rows={}
    for n,a,b,lo,hi in net.m.execute('select at_node,line_a,line_b,valid_from_lo,valid_to_hi from track_link'):
        if a==b or not net.on(lo,hi) or 'tram' not in (net.type[a],net.type[b]):continue
        here=set().union(*(net.lines[x] for x in net.lines if net.group[x]==net.group[n]))
        if {a,b}<=here and (net.group[n],frozenset((a,b))) not in joined:rows[net.group[n],frozenset((a,b))]=n
    for (g,pair),n in sorted(rows.items(),key=lambda x:(x[0][0],sorted(x[0][1]))):yield g,*sorted(pair),net.name(n)


def suffix_dropped(rows):
    """일본어 이름의 괄호 덧이름이 한국어나 영어에는 없음. rows: 이름 행의 열쇠 → {언어: (이름, 출처)}. 영어는 회사가 쓴 이름(official)과 손으로 정한
    이름(hand, en_fix.json)이면 괄호가 없어도 그대로 두고(神田（交通局前）의 Shinden), 회사가 영어에만 붙인 괄호(大阪梅田 (Hankyu))도 받는다"""
    has=lambda s:bool(re.search(r'[（(]',s or ''))
    for key,v in sorted(rows.items(),key=lambda x:str(x[0])):
        if not {'ja','ko','en'}<=set(v) or not has(v['ja'][0]):continue
        if not has(v['ko'][0]) or not (has(v['en'][0]) or v['en'][1] in ('official','hand')):yield key,*(v[l][0] for l in ('ja','ko','en'))


def grade_differs(facts):
    """색 자료의 confidence가 high인데 src 끝에 적은 등급은 그보다 낮음. 더 낮게 적은 것은 조심스러운 판정이라 받고(기호 그림의 색을 노선 색으로 읽은 줄),
    문서 색 칸의 (low)를 medium으로 적은 것은 그 색을 문서 색으로 쓰기로 읽은 판정이라 받는다(富士急行線 #0033DD)"""
    for i,x in enumerate(facts):
        said=re.search(r'\((high|medium|low)\)\s*$',str(x.get('src') or ''))
        if said and x.get('confidence')=='high' and said[1]!='high':yield i,x.get('line') or x.get('service') or x.get('route') or '',x['confidence'],said[1],str(x['src'])[:60]
