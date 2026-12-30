#!/usr/bin/env python3
"""역 묶음·환승·역 점의 상시 감사 (DESIGN §2.8·§7.5). 완성된 DB와 원본 표만 보고 지적할 행을 돌려준다. 거는 곳은 tools/audit_db.py(K310~K325), 시험은 tools/test_station_rules.py.

거리만으로 옳고 그름을 정하지 않는다. 의심스러운 꼴을 고르는 것까지가 규칙이고, 사실이 그런 곳은 까닭과 함께 data/overrides/invariant_exceptions.json에
판정 행을 둔다(쓰이지 않는 행도 지적한다). 특정 역의 예외는 코드에 두지 않는다."""
import collections,json,re

from interchange_rules import FAR,bare,metres

FAR_GROUP_M=400      # 같은 묶음이라는 까닭만으로 환승인 쌍을 다시 보는 거리
NEARER_M=200         # 같은 이름의 다른 묶음이 제 묶음보다 이만큼 가까우면 묶음을 잘못 골랐을 수 있다
NEAR_PAIR_M=250      # 환승도 판정도 없는 현행 쌍을 찾는 거리
SAME_DOT_M=5         # 두 역 점이 겹쳐 보이는 거리


def positions(master):
    return {n:(la,lo) for n,la,lo in master.execute('select node_id,lat,lon from node_position where lat is not null')}


def current(net,node):
    return bool(net.lines.get(node))


class Union:
    def __init__(self):self.up={}
    def root(self,x):
        while self.up.setdefault(x,x)!=x:self.up[x]=self.up[self.up[x]];x=self.up[x]
        return x
    def join(self,a,b):self.up[self.root(a)]=self.root(b)


def split_hubs(net):
    """환승역 배치 하나에 든 현행 역들이 같은 묶음과 오늘 유효한 환승 쌍만으로는 이어지지 않음. 끝난 환승을 다리로 다른 역이 한 역으로 그려진다(春日野道)"""
    joined=Union()
    first={}
    for n in net.lines:
        if current(net,n):joined.join(n,first.setdefault(net.group[n],n))
    for a,b,lo,hi in net.m.execute('select node_a,node_b,valid_from_lo,valid_to_hi from hub_pair'):
        if net.on(lo,hi) and current(net,a) and current(net,b):joined.join(a,b)
    hubs=collections.defaultdict(set)
    for h,n in net.m.execute('select hub_id,node_id from station_platform'):
        if current(net,n):hubs[h].add(n)
    for h,nodes in sorted(hubs.items()):
        if len({joined.root(n) for n in nodes})>1:yield h,sorted(nodes),[net.name(n) for n in sorted(nodes)]


def nearer_namesake(net,pos):
    """제 묶음의 다른 역보다 같은 이름의 다른 묶음이 훨씬 가까움. 묶음을 잘못 골랐을 수 있다"""
    names,mates=collections.defaultdict(list),collections.defaultdict(list)
    for n in net.stood:
        if n in pos:names[bare(net.base.get(n))].append(n);mates[net.group[n]].append(n)
    for name,nodes in sorted(names.items()):
        if not name or len({net.group[n] for n in nodes})<2:continue
        for n in sorted(nodes):
            own=min((metres(pos[n],pos[x]) for x in mates[net.group[n]] if x!=n),default=None)
            other=min(((metres(pos[n],pos[x]),x) for x in nodes if net.group[x]!=net.group[n]),default=None)
            if own is not None and other and other[0]+NEARER_M<=own:yield n,net.base.get(n),round(own),other[1],round(other[0])


def split_names(net,floor):
    """한 노드에 함께 선 두 노선이 같은 날 다른 역 이름을 씀. 한 시설인지 두 시설인지 판정이 있어야 한다. floor 앞은 기록하지 않는 때라 보지 않는다. 서지 않은 때를 뺀 정차 기간으로 견준다"""
    own=collections.defaultdict(list)
    for i,t,l,lo,hi in net.names_db.execute("select entity_id,text,line_id,valid_from_lo,valid_to_lo from name where entity_type='node' and lang='ja' and line_id is not null"):
        own[i].append((lo or '0000-01-01',hi or FAR,l,t))
    spans=collections.defaultdict(list)
    for r,n,lo,hi in net.m.execute('select route_id,node_id,valid_from_hi,valid_to_lo from route_stop_period'):
        if n in own:spans[n,net.line_of[r]].append((lo or '0000-01-01',hi or FAR))
    # 임시역·임시 승강장 표시는 같은 이름의 덧말이다
    plain=lambda t:re.sub(r'(仮乗降場|仮停車場)$','',bare(re.sub(r'^[（(]臨[）)]','',t or '')))
    for n,rows in sorted(own.items()):
        found=set()
        for lo,hi,l,t in rows:
            for (x,other),days in spans.items():
                if x!=n or other==l:continue
                for p in spans[n,l]:
                    for q in days:
                        start,end=max(lo,p[0],q[0],floor),min(hi,p[1],q[1])
                        if start>=end:continue
                        t2=next((v for a,b,k,v in rows if k==other and a<=start<b),None) or net.name(n,start)
                        if plain(t)!=plain(t2):found.add((l,t,other,t2,start,end))
        if found:yield n,net.name(n),sorted(found)[0]


def far_same_group(net,pos):
    """같은 묶음이라는 까닭 하나로 환승인데 두 역이 멀리 떨어짐. 추정 좌표라도 본다"""
    for a,b,lo,hi,basis in net.m.execute('select node_a,node_b,valid_from,valid_to,basis from hub_pair order by node_a,node_b'):
        basis=set(json.loads(basis))
        if 'same_group' not in basis or basis&{'official','hand'} or a not in pos or b not in pos:continue
        gap=metres(pos[a],pos[b])
        if gap>=FAR_GROUP_M:yield a,b,net.base.get(a),net.base.get(b),round(gap),lo,hi


def ekimae_ever(net,moved_old):
    """함께 영업한 어느 날 이름이 X와 X駅前·X前·X駅인 두 역이 한 묶음. 정류장이 뒤에 역과 같은 이름이 되었어도 본다. 옛 자리에서 옮겨 온 쌍은 같은 역이라 뺀다"""
    by=collections.defaultdict(list)
    for n in net.stood:by[net.group[n]].append(n)
    for g,nodes in sorted(by.items()):
        nodes.sort()
        for i,a in enumerate(nodes):
            for b in nodes[i+1:]:
                if {a,b}&moved_old:continue
                hit=None
                for x in net.stood[a]:
                    for y in net.stood[b]:
                        start,end=max(x[0],y[0]),min(x[1],y[1])
                        for day in sorted({start}|{d for n in (a,b) for lo,hi,_ in net.names[n] for d in (lo,hi) if start<d<end}) if start<end else ():
                            p,q=sorted((bare(net.name(a,day)),bare(net.name(b,day))),key=len)
                            if p and q in (p+'駅前',p+'前',p+'駅'):hit=(day,net.name(a,day),net.name(b,day))
                if hit:yield (g,a,b)+hit[1:]+(hit[0],)


def dead_moves(net):
    """이설 쌍의 옛 역에 정차 기록이 없음. 역 상세의 연혁이 아무 데도 이어지지 않는다"""
    for o,n,d in net.m.execute('select old_node,new_node,moved_on from node_move order by 1'):
        if o not in net.stood:yield o,n,d


def near_unjudged(net,out):
    """가까운 현행 역 쌍인데 환승·도보환승·판정 표(out) 어디에도 없음. 같은 노선이 두 곳에 다 서거나 한 묶음이면 뺀다"""
    known=set(out)
    for table in ('hub_pair','walk_pair'):
        known|={frozenset(x[:2]) for x in net.m.execute(f'select node_a,node_b,valid_from_lo,valid_to_hi from {table}') if net.on(x[2],x[3])}
    cells=collections.defaultdict(set)
    for n in net.lines:
        if current(net,n):
            for p in net.spots[n]:cells[int(p[0]*250),int(p[1]*250)].add(n)
    seen=set()
    for (i,j),here in sorted(cells.items()):
        around=set().union(*(cells.get((i+x,j+y),()) for x in (-1,0,1) for y in (-1,0,1)))
        for a in here:
            for b in around:
                pair=frozenset((a,b))
                if a==b or pair in seen:continue
                seen.add(pair)
                if net.group[a]==net.group[b] or net.lines[a]&net.lines[b] or pair in known:continue
                gap=net.apart(a,b)
                if gap<=NEAR_PAIR_M:yield (*sorted(pair),net.name(min(pair)),net.name(max(pair)),round(gap))


def short_walks(net,pos,ratio=.8):
    """도보환승의 안내 거리가 두 역 점의 직선거리보다 많이 짧음(출입구 사이 거리로도 설명되지 않는 값)"""
    for a,b,d in net.m.execute('select node_a,node_b,m from walk_pair order by 1,2'):
        if a in pos and b in pos and d<metres(pos[a],pos[b])*ratio:yield a,b,d,round(metres(pos[a],pos[b]))


def no_position(net,pos):
    """현행 역인데 좌표가 없음"""
    return [(n,net.name(n)) for n in sorted(net.lines) if current(net,n) and n not in pos]


def dots(points):
    """역마다 지도에 그리는 점 (map_points.MapPoints의 셈 그대로)"""
    return {n:points.on_line([n],*points.pos[n])[:2] for n in points.pos if n in points.span}


def moved_off(dot,pos,kept):
    """제자리에 두기로 적은 역(geometry_exceptions의 track 예외)의 점이 좌표와 다른 곳에 그려짐"""
    for n in sorted(kept):
        if n in dot and n in pos and metres(dot[n],pos[n])>1:yield n,round(metres(dot[n],pos[n]))


def shadowed(net,dot,pos):
    """폐역의 점이 100 m 넘게 옮겨져 이름이 다른 현행 역의 점에 겹침"""
    live=collections.defaultdict(list)
    for n in dot:
        if current(net,n):live[round(dot[n][0],3),round(dot[n][1],3)].append(n)
    for n in sorted(dot):
        if current(net,n) or metres(dot[n],pos[n])<100:continue
        la,lo=round(dot[n][0],3),round(dot[n][1],3)
        for x in sorted({y for i in (-1,0,1) for j in (-1,0,1) for y in live.get((round(la+i/1000,3),round(lo+j/1000,3)),())}):
            if metres(dot[n],dot[x])<=SAME_DOT_M and bare(net.base.get(n))!=bare(net.name(x)):yield n,net.base.get(n),x,net.name(x),round(metres(dot[n],pos[n]))


def drawn_at_old(net,dot,pos,placed):
    """옮긴 역의 현행 점이 새 자리보다 옛 자리에 가깝게 그려짐. 환승역 배치(placed)는 제 승강장 자리에 그리므로 뺀다"""
    for o,n,_ in net.m.execute('select old_node,new_node,moved_on from node_move order by 1'):
        if n in placed or not current(net,n) or n not in dot or o not in pos:continue
        old,new=metres(dot[n],pos[o]),metres(dot[n],pos[n])
        if old+10<=new:yield n,net.name(n),o,round(old),round(new)


def same_dot(net,dot,placed):
    """다른 묶음의 현행 역 점 둘이 한 점으로 겹쳐 하나는 누를 수 없음"""
    cells=collections.defaultdict(list)
    for n in sorted(dot):
        if current(net,n) and n not in placed:cells[int(dot[n][0]*5000),int(dot[n][1]*5000)].append(n)
    for (i,j),here in sorted(cells.items()):
        for a in here:
            for x in (-1,0,1):
                for y in (-1,0,1):
                    for b in cells.get((i+x,j+y),()):
                        if a<b and net.group[a]!=net.group[b] and metres(dot[a],dot[b])<=SAME_DOT_M:yield a,b,net.name(a),net.name(b)
