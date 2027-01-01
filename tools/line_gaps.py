# -*- coding: utf-8 -*-
# 그린 선의 상시 감사 셈 (gen_tiles.py가 선을 다 그린 뒤 부르고 결과를 build/map_audit.json에 남긴다. 실패 판정은 check_geometry.py)
#   link_gap   선로로 이어지는(track_link) 두 노선이 그 역에서 떨어진 거리 [원본 선형, 그린 선]. 다듬기·이음이 원본보다 벌리면 안 된다 (G1)
#   join_far   원본 선 끝에서 그린 끝까지 덧그은 길이가 15 m를 넘는 끝과, 그 끝이 닿은 다른 노선이 선로로 이어지는가 (G2)
#   cross_gap  이름이 갈린 한 교차로(직통 상대 역이 다른 역 묶음)를 지나는 지금 직통의 간격 (G3)
#   shared_gap 한 점으로 그린 역에서 선로로 이어지는(또는 같은 노선의) 지금 칸들이 5 m 넘게 떨어진 곳 (G3)
#   link_split 선로로 이어지는 두 노선이 함께 있던 날 가운데 가장 크게 벌어진 날의 그린 선과 선 사이 간격. 끝점끼리가 아니라 선끼리 재므로 상대 칸이 중간에서 갈라져 나와도 이어진 것이다. 폐선도 본다. link_gap은 다른 때의 셋째 선이 틈을 메우면 못 본다(門前仲町 1923–1930)
# 간격은 그 역의 다른 선을 거쳐서라도 이어지는 길에서 가장 큰 빈틈(병목)이다. 두 선이 바로 닿지 않아도 셋째 선이 이으면 화면에서는 이어져 보인다
import collections,math
from line_ends import gap_m,point_gap_m
JOIN_FAR,SHARED_GAP,REACH=15.0,5.0,400.0
TOUCH=3.0
LINK_SPLIT=15.0
def bottleneck(lines,one,two,q):
    """선 묶음 one과 two가 lines(칸 -> 선)의 칸을 거쳐 이어지는 길의 가장 큰 빈틈(m). q(위도, 경도) 둘레 REACH m 안만 본다. 길이 없으면 None"""
    if set(one)&set(two):return 0.0
    par={e:e for e in lines}
    def root(e):
        while par[e]!=e:par[e]=par[par[e]];e=par[e]
        return e
    for es in (one,two):
        for e in es:par[root(e)]=root(es[0])
    es=sorted(lines);D=[]
    for i,a in enumerate(es):
        for b in es[i+1:]:
            if root(a)==root(b):continue
            g=gap_m(lines[a],[lines[b]],q,REACH)
            if g<math.inf:D.append((g,a,b))
    for g,a,b in sorted(D):
        par[root(a)]=root(b)
        if root(one[0])==root(two[0]):return g
    return None
END='9999-12-31';TODAY='9999-12-30'   # 끝나지 않은 행의 끝, 그 행만 드는 날
def owners(m):
    """칸 -> [(노선, 시작, 끝)]. 칸의 노선은 때에 따라 바뀐다(東北本線 盛岡–青山 → IGR 2002). 지난 소속까지 한데 모으면 회사가 갈린 두 칸이 「한 노선」으로 보여 그 사이의 틈이 0 m로 셈해진다"""
    o=collections.defaultdict(list)
    for e,l,f,t,c in m.execute('select edge_id,line_id,valid_from_lo,valid_to_hi,valid_to from edge_attr order by edge_id,valid_from_lo,line_id'):o[e].append((l,f or '0000',END if c=='ongoing' or not t else t))
    return o
def owned(own,f,t=None):
    """한 칸의 소속 줄에서 [f, t) 동안(t가 없으면 f 그날) 그 칸을 가진 노선들"""
    return {l for l,a,b in own if (a<=f<b if t is None else a<t and f<b)}
class Seats:
    """두 노선의 승강장이 원래 떨어진 거리. 공식 승강장 구간(n02_station.json)끼리 재고, 어느 한쪽이 없으면 승강장 점끼리 잰다. 그만큼 벌어진 두 선은 끊긴 것이 아니다(盛岡 田沢湖線 × 東北本線)"""
    def __init__(s,m,sites):
        s.grp=dict(m.execute('select id,group_id from node'));s.mem=collections.defaultdict(list);s.dot=collections.defaultdict(set);s.sites=sites;s.street={l for l,t in m.execute('select id,type from line') if t in ('tram','trolley','bus')}
        for n,g in s.grp.items():s.mem[g].append(n)
        for q in ('platform_line','station_platform'):
            for n,l,la,lo in m.execute(f'select node_id,line_id,lat,lon from {q}'):s.dot[s.grp.get(n),l].add((lo,la))
    def gap(s,g,a,b):
        """역 묶음 g에서 두 노선 승강장의 거리 m. 근거가 없으면 None"""
        A,B=([s.sites[l][n] for n in s.mem[g] if n in s.sites.get(l,())] for l in (a,b))
        if A and B:return min(gap_m(p,[q],p[0][::-1],1000) for p in A for q in B)
        return min((point_gap_m(p,[q]) for p in s.dot[g,a] for q in s.dot[g,b]),default=None)
    def apart(s,g,a,b,v):
        """간격 v m가 승강장이 떨어진 만큼인가. 노면전차는 선로가 이어지는 자리에 승강장이 따로 없어 보지 않는다"""
        d=None if {a,b}&s.street else s.gap(g,a,b);return d is not None and d>=LINK_SPLIT and v<=d+LINK_SPLIT
class Links:
    """선로 접속(track_link)을 날짜별로 잰다. 선 끝을 자르는 규칙(refit_geometry의 spur·split)과 전국 감사(link_split)가 같은 셈을 쓴다"""
    def __init__(s,m,branch=()):
        """branch는 두 노선을 잇는 연결 가지(track_branch.json). 그 가지를 그리는 칸이 있던 날에는 가지도 선으로 센다"""
        s.grp=dict(m.execute('select id,group_id from node'));s.pos={n:(a,b) for n,a,b in m.execute('select node_id,lat,lon from node_position where lat is not null')}
        s.own=owners(m);s.at=collections.defaultdict(set);s.links=collections.defaultdict(list);far=collections.defaultdict(set)
        s.br=collections.defaultdict(list)
        for i,b in enumerate(branch):s.br[s.grp[b['node']]].append((f'가지{i}',b['edge'],b.get('drawn') or b['coords']))
        for e,a,b in m.execute('select id,from_node,to_node from edge'):s.at[s.grp[a]].add(e);s.at[s.grp[b]].add(e)
        s.span={e:(f or '0000',t) for e,f,t in m.execute("select edge_id,min(valid_from_lo),max(case when valid_to='ongoing' then '9999-12-31' else valid_to_hi end) from edge_life group by 1")}
        for n,a,b,o in m.execute("select distinct s.node_id,r.line_id,k.other_line_id,k.other_node from route_link k join route r on r.id=k.route_id join route_stop s on s.route_id=k.route_id and s.seq=k.seq where k.kind in ('continue','branch') and k.other_node is not null"):
            far[(s.grp[n],*sorted((a,b)))].add(s.grp[o])
        # 두 노선이 서로를 적은 행은 하나로 본다. 이름이 갈린 한 교차로는 두 역 묶음의 칸을 함께 본다
        for n,a,b,f,t in m.execute('select at_node,line_a,line_b,valid_from_lo,valid_to_hi from track_link order by at_node'):
            if a!=b and n in s.pos:s.links[s.grp[n]].append((n,*sorted((a,b)),f or '0000',t if t and t!='ongoing' else END,frozenset({s.grp[n]}|far[(s.grp[n],*sorted((a,b)))])))
    def worst(s,g,shape):
        """역 묶음 g의 접속마다 {(노드, 노선, 노선): (가장 큰 간격 m, 그날, 그날의 두 노선 칸들)}. shape는 칸 -> [[경도, 위도]…]"""
        out={};memo={}
        for n,a,b,f,t,gs in s.links.get(g,()):
            es=[e for h in gs for e in s.at[h] if e in shape and e in s.span]
            for d in sorted({f}|{x for e in es for x in (*s.span[e],*(y for o in s.own[e] for y in o[1:])) if f<=x<t}):
                live=sorted({e for e in es if s.span[e][0]<=d<s.span[e][1]});one,two=([e for e in live if l in owned(s.own[e],d)] for l in (a,b));k=(n,a,b,tuple(live),tuple(one),tuple(two))
                if k not in memo:
                    memo[k]=(bottleneck({**{e:shape[e] for e in live},**{b:c for h in gs for b,e,c in s.br.get(h,()) if e in live}},one,two,s.pos[n]) if one and two else None,one,two)
                v,one,two=memo[k]
                if v is not None and v>out.get((n,a,b),(-1,))[0]:out[(n,a,b)]=(v,d,one,two)
        return out
    def severed(s,g,old,new,loss=3.0,far=75.0):
        """선을 old에서 new로 바꾸면 벌어지는 접속 [(노드, 노선, 노선)]. 원래 far m 넘게 떨어진 것은 이 바꿈이 끊은 것이 아니다"""
        a,b=s.worst(g,old),s.worst(g,new);return sorted(k for k,v in b.items() if k in a and a[k][0]<=far and v[0]>a[k][0]+loss)
def rides(m):
    """한 번에 이어 타는 두 칸 {(칸, 칸): (역 노드, 지금도 이어 타나)}. 한 계통에서 잇단 칸, 노선이 이어지는 자리(route_link continue·branch)의 온 쪽 칸과 가는 쪽 칸,
    운행 계통·이름 있는 열차·직통 띠의 구간이 바뀌는 자리의 두 칸이다. 노선끼리가 아니라 칸끼리라서 셋째 칸이 메운 틈도 드러난다(泉佐野 井原里–泉佐野 × 空港線)"""
    grp=dict(m.execute('select id,group_id from node'));ends={e:(a,b) for e,a,b in m.execute('select id,from_node,to_node from edge')}
    E=collections.defaultdict(list);S=collections.defaultdict(list);out={}
    for r,e in m.execute('select route_id,edge_id from route_edge order by route_id,seq'):E[r].append(e)
    for r,q,n in m.execute('select distinct route_id,seq,node_id from route_stop order by route_id,seq'):S[r].append((q,n))
    live={e for e,in m.execute("select distinct edge_id from edge_attr where valid_to='ongoing'")}
    def add(a,b,now):
        if a is None or b is None or a==b or ends[a][0]==ends[a][1] or ends[b][0]==ends[b][1]:return
        # 두 칸이 함께 닿는 노드가 먼저다. 두 끝이 한 역 묶음인 칸(옛 자리와 새 자리 사이)을 묶음으로만 고르면 반대쪽 끝을 잡는다(東青山)
        n=next((x for x in ends[a] if x in ends[b]),None) or next((x for x in ends[a] for y in ends[b] if grp[x]==grp[y]),None)
        if n is not None:k=(min(a,b),max(a,b));out[k]=(n,out.get(k,(n,False))[1] or now and a in live and b in live)
    def cell(r,q,down):
        i=q if down else q-1;return E[r][i] if 0<=i<len(E[r]) else None
    for r in sorted(E):
        for a,b in zip(E[r],E[r][1:]):add(a,b,True)
    for r,q,o,side,on,nx,tn,t in m.execute("select route_id,seq,other_route_id,side,other_node,next_stop_node,terminal_node,valid_to from route_link where kind in ('continue','branch') and other_route_id is not null order by rowid"):
        g={grp[n] for x,n in S[r] if x==q} if on is None else {grp[on]}
        at=[x for x,n in S[o] if grp[n] in g];to=[x for x,n in S[o] if n==(nx or tn)]
        if not at or not to:continue
        for down in ((False,) if side=='down' else (True,) if side=='up' else (False,True)):add(cell(r,q,down),cell(o,at[0],to[0]>at[0]),t=='ongoing')
    def joints(rows):
        pre=None
        for k,r,a,b,now in rows:
            q={n:x for x,n in reversed(S[r])};v=(k,r,q.get(a),q.get(b))
            if pre and pre[0]==k and None not in pre+v:add(cell(pre[1],pre[3],pre[3]<pre[2]),cell(r,v[2],v[3]>v[2]),now)
            pre=v
    joints(((s,i),r,a,b,t=='ongoing') for s,i,r,a,b,t in m.execute('select p.service_id,p.edition,p.route_id,p.from_node,p.to_node,e.valid_to from service_part p join service_edition e using(service_id,edition) order by 1,2,p.seq'))
    joints(((s,i,k),r,a,b,t=='ongoing') for s,i,k,r,a,b,t in m.execute('select p.train_id,p.edition,p.path,p.route_id,p.from_node,p.to_node,e.valid_to from named_train_part p join named_train_edition e using(train_id,edition) order by 1,2,3,p.seq'))
    joints(((s,),r,a,b,t=='ongoing') for s,r,a,b,t in m.execute('select p.corridor_id,p.route_id,p.from_node,p.to_node,c.valid_to from through_corridor_part p join through_corridor c on c.id=p.corridor_id order by 1,p.seq'))
    return out
def measure(m,raw,final,ends,lines_of,life,pos,branch=(),source=None):
    """source는 칸 경계를 역 점에 맞추기 전의 선(두 노선의 원본 간격은 이것으로 잰다). raw·final은 칸 -> [[경도, 위도]…], ends는 칸 -> (앞 노드, 뒤 노드), lines_of는 칸 -> 노선들, life는 칸 -> (개업, 폐지), pos는 노드 -> (위도, 경도), branch는 두 노선을 잇는 연결 가지(track_branch.json)"""
    grp=dict(m.execute('select id,group_id from node'))
    at=collections.defaultdict(set)
    for e in final:
        for n in ends.get(e,()):at[grp[n]].add(e)
    now=lambda e:life.get(e,(None,None))[1]=='ongoing'
    def days(e):
        f,t=life.get(e,(None,None));return f or '0000',(t if t and t!='ongoing' else '9999-12-31')
    def meet(a,b):
        x,y=days(a),days(b);return x[0]<y[1] and y[0]<x[1]
    K=Links(m,branch);link=collections.defaultdict(list);seat={}   # (역 묶음, 노선, 노선) -> [(처음, 끝)]
    for n,a,b,f,t in m.execute("select at_node,line_a,line_b,valid_from_lo,case when valid_to='ongoing' then '9999-12-31' else valid_to_hi end from track_link order by valid_to desc,at_node"):
        if a!=b:k=(grp[n],*sorted((a,b)));link[k].append((f or '0000',t or END));seat.setdefault(k,n) if n in pos else None
    today=lambda k:any(t==END for _,t in link.get(k,()))
    far=collections.defaultdict(set);cross=set()
    for n,a,b,o in m.execute("select distinct s.node_id,r.line_id,k.other_line_id,k.other_node from route_link k join route r on r.id=k.route_id join route_stop s on s.route_id=k.route_id and s.seq=k.seq where k.kind in ('continue','branch') and k.valid_to='ongoing' and k.other_node is not null"):
        far[(grp[n],*sorted((a,b)))].add(grp[o])
        if grp[n]!=grp[o] and a!=b:cross.add((n,o,*sorted((a,b))))
    grp_near=lambda e,g:any(grp[n]==g for n in ends.get(e,()))
    out=dict(link_gap={},link_split=[],join_far=[],cross_gap=[],shared_gap=[])
    for k in sorted(link):
        g,l1,l2=k
        if k not in seat:continue
        q=pos[seat[k]]
        for cur in (True,False):
            if cur!=today(k):continue
            es={e for h in {g}|far.get(k,set()) for e in at[h] if not cur or now(e)}
            # 접속이 있던 동안(지금이면 오늘) 그 노선의 것이던 칸만 센다
            one,two=([e for e in es if any(l in owned(K.own[e],*w) for w in ([(TODAY,)] if cur else link[k]))] for l in (l1,l2))
            if not cur:
                one=[e for e in one if any(meet(e,x) for x in two)];two=[e for e in two if any(meet(e,x) for x in one)]
                es={e for e in es if any(meet(e,x) for x in one) and any(meet(e,x) for x in two)}|set(one)|set(two)
            if not one or not two:continue
            r=[bottleneck({e:s[e] for e in es},sorted(one),sorted(two),q) for s in (source or raw,final)]
            if None in r:continue
            # 연결 가지가 있는 쌍은 가지의 두 끝이 두 노선의 그린 선에 닿은 정도가 틈이다
            b_=[b for b in branch if grp[b['node']]==g and set(b['lines'])==({l1,l2})] if cur else []
            if b_:
                side=lambda l,p:min(point_gap_m(p,final[e]) for e in final if l in owned(K.own[e],TODAY) and grp_near(e,g))
                r[1]=min(r[1],max(side(b_[0]['lines'][0],b_[0]['drawn'][0]),side(b_[0]['lines'][1],b_[0]['drawn'][-1])))
            out['link_gap'][f'{g}|{l1}|{l2}']=[round(x,1) for x in r]+[int(cur)]
    for g in sorted(K.links):
        r,d=K.worst(g,source or raw),K.worst(g,final)
        for k in sorted(r):
            if k in d and d[k][0]>LINK_SPLIT:out['link_split'].append(dict(node=k[0],lines=list(k[1:]),raw_m=round(r[k][0],1),gap_m=round(d[k][0],1),day=d[k][1],edges=[d[k][2],d[k][3]]))
    done=set()
    for n,o,l1,l2 in sorted(cross):
        ks=(frozenset((grp[n],grp[o])),l1,l2)
        if ks in done:continue
        done.add(ks);v=[out['link_gap'].get(f'{g}|{l1}|{l2}') for g in (grp[n],grp[o])];v=[x for x in v if x and x[2]]
        if v:out['cross_gap'].append(dict(node=n,other=o,lines=[l1,l2],gap_m=v[0][1]))
    for e in sorted(final):
        a,b=ends[e]
        if a==b:continue
        for i,n in ((0,a),(-1,b)):
            z=final[e][i];off=point_gap_m(z,raw[e])
            if off<=JOIN_FAR:continue
            hit=[x for x in at[grp[n]] if x!=e and meet(e,x) and not lines_of[x]&lines_of[e] and point_gap_m(z,final[x])<=TOUCH]
            # 원본 끝도 이미 닿는 노선이면 덧선이 만든 합류가 아니다
            tied=any((grp[n],*sorted((l,o))) in link for x in hit for l in lines_of[e] for o in lines_of[x]) or any(point_gap_m(raw[e][i],raw[x])<=TOUCH for x in hit)
            kind='none' if not hit else 'linked' if tied else 'false'
            out['join_far'].append(dict(edge=e,node=n,off_m=round(off,1),kind=kind,current=int(now(e) and (not hit or any(now(x) for x in hit))),onto=sorted({l for x in hit for l in lines_of[x]})))
    hub={n for (n,) in m.execute('select node_id from station_platform')}
    by=collections.defaultdict(set)
    for e in final:
        if now(e) and ends[e][0]!=ends[e][1]:
            for n in ends[e]:by[n].add(e)
    for n in sorted(by):
        if n in hub or n not in pos or len(by[n])<2:continue
        es=sorted(by[n]);worst=0.0
        for i,a in enumerate(es):
            for b in es[i+1:]:
                A,B=(owned(K.own[e],TODAY) for e in (a,b))
                if not (A&B or any(today((grp[n],*sorted((x,y)))) for x in A for y in B if x!=y)):continue
                g=bottleneck({e:final[e] for e in es},[a],[b],pos[n])
                # 연결 가지로 이은 쌍은 가지까지 본 틈이다 (위 link_gap)
                if any(b_['node']==n and {b_['lines'][0]}<=lines_of[x] and {b_['lines'][1]}<=lines_of[y] for b_ in branch for x,y in ((a,b),(b,a))):continue
                if g is not None:worst=max(worst,g)
        if worst>=SHARED_GAP:out['shared_gap'].append(dict(node=n,gap_m=round(worst,1)))
    return out
