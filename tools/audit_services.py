# -*- coding: utf-8 -*-
# 운행 계통·노선 기호·구간 찾는 말의 무결성 감사 (K260~K270, K272~K274, K276~K279). 완성된 DB(build/master.sqlite·names.sqlite)와 정의(services.json·line_mark.json)만 읽고 모든 계통·모든 기호 행을 본다.
# tools/audit_db.py가 부른다. 혼자 돌리면(python3 -I tools/audit_services.py [빌드 폴더]) 항목마다 건수와 표본을 찍는다.
# 예외는 data/overrides/service_audit_ok.json의 행 하나씩(check·id·key·why)이고, 걸리지 않게 된 예외 행은 K269가 알린다. 조용히 건너뛰지 않는다.
import hashlib,bisect,collections,datetime,json,os,re,sys,unicodedata
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
import colors as _colors
from lib import lohi
from rules import FLOOR   # 기록 기준일. 그 앞의 날은 기록할 수 없어 보지 않는다
from service_ends import bare as _bare
ROOT=os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
END='9999-12-31'
def day(s,k):
    if s<'0001-01-02' or s>='9999':return s
    return (datetime.date.fromisoformat(s)+datetime.timedelta(days=k)).isoformat()
LV=re.compile(r'(?<![A-Za-z])(high|medium|low)(?![A-Za-z])')   # yellow·follow 안의 low를 수준으로 읽지 않는다
def level(s):
    """근거 글의 수준. 적혀 있으면 그것, 없으면 출처의 종류로 정한다: 사업자·관청의 공식 자료 high, 위키백과 medium, 위키데이터 low (audit_db K266)"""
    s=str(s or '');m=LV.search(s)
    if m:return m[0]
    if re.search(r'공식|보도자료|プレスリリース|(?<!wiki)(?<!wikipedia)\.(co|or|go|lg|ne)\.jp|railway|subway|metro|city\.',s):return 'high'
    if re.search(r'wikidata',s,re.I):return 'low'
    if re.search(r'jawiki|wikipedia|wikimedia|oldid|나무위키|namu\.wiki|https?://|『',s,re.I):return 'medium'
    return None
def _lum(h):
    c=[int(h[i:i+2],16)/255 for i in (0,2,4)];c=[x/12.92 if x<=.04045 else ((x+.055)/1.055)**2.4 for x in c]
    return .2126*c[0]+.7152*c[1]+.0722*c[2]
def contrast(a,b):
    x,y=sorted((_lum(a),_lum(b)));return (y+.05)/(x+.05)
class Services:
    """계통 판마다 그날의 선로를 펼쳐 두는 읽기 전용 모형"""
    def __init__(s,m,n,services,marks,moved,as_of):
        s.m,s.n,s.src,s.marks,s.as_of=m,n,services,marks,as_of
        q=lambda x:[tuple(r) for r in m.execute(x)]
        s.life=collections.defaultdict(list)
        for e,a,b,c,d,st in q('select edge_id,valid_from_lo,valid_from_hi,valid_to_lo,valid_to_hi,status from edge_life'):s.life[e].append((a,b,c,d,st))
        s.ends={e:(a,b) for e,a,b in q('select id,from_node,to_node from edge')}
        s.redge=collections.defaultdict(list)
        for r,e in q('select route_id,edge_id from route_edge order by route_id,seq'):s.redge[r].append(e)
        s.line_of=dict(q('select id,line_id from route'))
        s.role=dict(q('select id,role from route'))
        s.rclosed={r for r, in q('select id from route where closed=1')}
        s.halt=collections.defaultdict(list)
        for r,n_,a,b,c,d in q('select route_id,node_id,valid_from_lo,valid_from_hi,valid_to_lo,valid_to_hi from route_stop where is_stop=1'):s.halt[r,n_].append((a,b,c,d))
        s.oneway=collections.defaultdict(list)
        for r,e,a,b,f,t in q('select route_id,edge_id,from_node,to_node,valid_from_lo,valid_to_hi from edge_one_way'):s.oneway[r,e].append((a,b,f,t))
        # 같은 역: 역 묶음이 같거나 이전 쌍
        up={}
        def root(x):
            while up.get(x,x)!=x:x=up[x]
            return x
        s.group=dict(q('select id,group_id from node'))
        for x in moved:
            a,b=root(s.group.get(x['old'],x['old'])),root(s.group.get(x['new'],x['new']))
            if a!=b:up[b]=a
        s.st=lambda n_:root(s.group.get(n_,n_))
        s.links=collections.defaultdict(set)
        for r,n_,o in q("select l.route_id,s.node_id,l.other_node from route_link l join route_stop s on s.route_id=l.route_id and s.seq=l.seq where l.kind in ('continue','branch') and l.other_node is not null"):s.links[n_].add(o)
        s.ed=collections.defaultdict(list)
        for i,k,a,b,c,d,al,way in q('select service_id,edition,valid_from_lo,valid_from_hi,valid_to_lo,valid_to_hi,all_stops,direction from service_edition order by service_id,edition'):
            s.ed[i].append(dict(k=k,fl=a,fh=b,tl=c,th=d,all=al,way=way,parts=[],stops=[]))
        for i,k,r,a,b in q('select service_id,edition,route_id,from_node,to_node from service_part order by service_id,edition,seq'):s.ed[i][k]['parts'].append((r,a,b))
        for i,k,x in q('select service_id,edition,node_id from service_stop order by service_id,edition,seq'):s.ed[i][k]['stops'].append(x)
        s.svc={i:(c,a,b,x,y) for i,c,a,b,x,y in q('select id,closed,valid_from_lo,valid_from_hi,valid_to_lo,valid_to_hi from service')}
        s.names=collections.defaultdict(list)
        for t,i,l,x,k,a,b in [tuple(r) for r in n.execute("select entity_type,entity_id,lang,text,kana,valid_from_lo,valid_to_hi from name where entity_type in ('service','line','node')")]:s.names[t,i,l].append((x,k,a,b))
        s.oper=collections.defaultdict(list)
        for e,l,o,a,b in q('select edge_id,line_id,operator_id,valid_from_lo,valid_to_hi from edge_attr'):s.oper[e].append((l,o,a,b))
        s._w={};s._cut={}
        s.opname={i:t for i,t in n.execute("select entity_id,text from name where entity_type='operator' and lang='ja'")}
    def ja(s,t,i):
        v=s.names.get((t,i,'ja'));return v[0][0] if v else i
    def life_on(s,e,d):
        """그날 그 칸: open·suspended·maybe·None"""
        got=None
        for a,b,c,t,st in s.life[e]:
            if a<=d<t:
                sure=b<=d<c
                if sure:return st
                got='maybe'
        return got
    def epoch(s,r,d):
        """그 계통의 칸 기간과 한 방향 기간이 바뀌는 날들 사이에서 그날의 차례. 같은 차례의 날은 펼친 결과가 같다"""
        if r not in s._cut:s._cut[r]=sorted({z for e in s.redge[r] for v in s.life[e] for z in v[:4]}|{z for e in s.redge[r] for v in s.oneway.get((r,e),()) for z in v[2:4]})
        return bisect.bisect_right(s._cut[r],d)
    def walk(s,part,d,strict=True,ways=False):
        """부분을 그날 살아 있는 칸으로 펼친 (칸 차례, 노드 차례). 길이 없으면 None. ways면 한 방향 칸을 지킨다"""
        r,a,b=part;key=(r,a,b,s.epoch(r,d),strict,ways)
        if key in s._w:return s._w[key]
        adj=collections.defaultdict(list)
        for e in s.redge[r]:
            st=s.life_on(e,d)
            if st is None or (strict and st!='open'):continue
            x,y=s.ends[e]
            only={(p,q_) for p,q_,f,t in s.oneway.get((r,e),()) if f<=d<t} if ways else set()
            for p,q_ in ((x,y),(y,x)):
                if not only or (p,q_) in only:adj[p].append((q_,e))
        out=None
        if a==b:
            # 고리 노선의 한 바퀴
            es=[]
            for e in s.redge[r]:
                if s.life_on(e,d) is None or (strict and s.life_on(e,d)!='open'):continue
                es.append(e)
            out=(es,[a]+[y for e in es for y in s.ends[e]]) if es and r in s.rclosed else None
        else:
            # 끝 역이 옮겨졌으면 그날의 자리(같은 역의 다른 노드)에서 시작하고 끝난다
            ga,gb=s.st(a),s.st(b)
            first=[a]+sorted(x for x in list(adj) if x!=a and s.st(x)==ga)
            prev={x:None for x in first if x in adj};dq=collections.deque(prev);hit=None
            while dq and hit is None:
                x=dq.popleft()
                if s.st(x)==gb:hit=x;break
                for y,e in adj[x]:
                    if y not in prev:prev[y]=(x,e);dq.append(y)
            if hit is not None:
                es=[];ns=[hit];x=hit
                while prev[x]:x,e=prev[x];es.append(e);ns.append(x)
                out=(es[::-1],ns[::-1])
        s._w[key]=out;return out
    def round_trip(s,path,pts,d):
        """판의 선로(계통, 칸)들 위에서 한 방향 칸을 지키며 어느 역에서든 다른 모든 역으로 갈 수 있는가. 두 끝을 오가는 판, 한쪽으로만 도는 고리, 끝에서 작은 고리를 돌아 나오는 판이 모두 이 하나로 가려진다"""
        go=collections.defaultdict(set);back=collections.defaultdict(set)
        for r,e in path:
            x,y=s.ends[e];x,y=(x,s.st(x)),(y,s.st(y));only={(p,q) for p,q,f,t in s.oneway.get((r,e),()) if f<=d<t}
            for p,q in ((x,y),(y,x)):
                if not only or (p[0],q[0]) in only:go[p[1]].add(q[1]);back[q[1]].add(p[1])
        for p,q in zip(pts,pts[1:]):   # 부분 사이가 선로 연결인 곳(西堀端–本町一丁目)
            a,b=s.st(p[2]),s.st(q[1])
            if a!=b:
                for x,y in ((a,b),(b,a)):go[x].add(y);back[y].add(x)
        every=set(go)|set(back)
        def reach(adj):
            at=next(iter(every));seen={at};todo=[at]
            while todo:
                for y in adj[todo.pop()]-seen:seen.add(y);todo.append(y)
            return seen
        return not every or reach(go)==every==reach(back)
    def sure(s,e):
        """그 판이 다닌 것이 확실한 날 범위 [처음, 끝)"""
        return max(e['fh'],FLOOR),(day(s.as_of,1) if e['tl']>=END else e['tl'])
    def days(s,e):
        """확실한 범위를 선로 변화가 없는 토막으로 나눈 첫날들"""
        a,b=s.sure(e)
        if a>=b:return []
        cut={a}
        for r,_,_ in e['parts']:
            for x in s.redge[r]:
                for p in s.life[x]:cut|={y for y in p[:4] if a<y<b}
                for p in s.oneway.get((r,x),()):cut|={y for y in p[2:4] if a<y<b}
            if hasattr(s,'_hd') and r not in s._hd:s._hd[r]={z for (rr,_),v in s.halt.items() if rr==r for w in v for z in w}
            for y in s._hd[r] if hasattr(s,'_hd') else ():
                if a<y<b:cut.add(y)
        return sorted(cut)
    def edges(s,e,d,strict=False):
        out=[]
        for p in e['parts']:
            w=s.walk(p,d,strict)
            if w is None:return None
            out+=w[0]
        return out
    def name(s,i,l='ja'):
        v=s.names.get(('service',i,l));return v[0][0] if v else None
def _editions(S,src,said,R):
    """K260·K261·K262·K265e 판마다의 선로·정차역·고리와 판 사이의 기간"""
    from service_limits import limits,window
    ed=S.ed
    def why(i,e):
        v=said.get(i) or [];return str(v[e['k']].get('why') or '') if e['k']<len(v) else ''
    for i,es in ed.items():
        closed=S.svc[i][0];loops=[]
        for e in es:
            key=str(e['k'])
            pts=e['parts']
            if not pts:R['K260a'].append((i,key,'부분 없음'));continue
            loops.append(S.st(pts[0][1])==S.st(pts[-1][2]))
            for p,q in zip(pts,pts[1:]):
                if S.st(p[2])!=S.st(q[1]) and q[1] not in S.links[p[2]] and p[2] not in S.links[q[1]]:R['K260d'].append((i,key,'부분 사이 틈',p[2],q[1]))
            stops=list(dict.fromkeys(S.st(x) for x in e['stops']))
            if not e['all'] and len(stops)<2:R['K260a'].append((i,key,'정차역 2곳 미만',len(stops)))
            # 확실한 날이 없는 판(시기 불확실)은 앱이 그 판을 펼치는 날, 곧 늦어도 다니기 시작한 날에 본다
            ds=S.days(e) or [e['fh']];base=None;bad_track=[];bad_stop=collections.OrderedDict();miss=collections.OrderedDict();rep=set();order=False;way=False
            for d in ds:
                ws=[S.walk(p,d) for p in pts]
                if None in ws:
                    loose=[S.walk(p,d,False) for p in pts];gap='선로 없음'
                    if None not in loose:gap='+'.join(sorted({S.life_on(x,d) for w in loose for x in w[0]}-{'open'}))
                    bad_track.append((d,gap));continue
                base=base or d
                es_=[(p[0],x) for p,w in zip(pts,ws) for x in w[0]]
                rep|={x for x,c in collections.Counter(x for _,x in es_).items() if c>1}
                path=[(p[0],x) for p,w in zip(pts,ws) for x in w[1]]
                on={S.st(x) for r,x in path if any(a<=d<t for a,b,c,t in S.halt.get((r,x),()))}
                seq=[S.st(x) for _,x in path]
                if not e['all']:
                    for x in e['stops']:
                        g=S.st(x)
                        # 옮긴 역은 지나가는 부분의 노선에서 그날 연 자리면 된다. 지나가지 않는 부분의 노선에만 열려 있던 역(今宮: 関西本線에만)은 서지 않은 것이다
                        if g not in on and g not in bad_stop and not any(S.st(y)==g and any(a<=d<t for r in {p[0] for p,w in zip(pts,ws) if g in map(S.st,w[1])} for a,b,c,t in S.halt.get((r,y),())) for y in e['stops']):bad_stop[g]=(x,d)
                    at=-1;last=None
                    for g in stops:
                        k=next((j for j in range(at+1,len(seq)) if seq[j]==g),None)
                        if k is None:
                            if g in seq and g in on:order=True
                        else:at=k
                    for g in on-set(stops):miss.setdefault(g,d)
                f=all(S.walk(p,d,True,True) for p in pts);b=all(S.walk((r,y,x),d,True,True) for r,x,y in pts)
                if not (f or b) or not S.round_trip(es_,pts,d):way=True
            # 재난·공사 운휴는 선로 기간(edge_life)의 suspended 행이 날짜와 까닭을 갖고, 앱도 그 칸을 고르지 못하게 한다. 판을 나누지 않고 건수만 알린다
            off=[x for x in bad_track if x[1]=='suspended'];bad_track=[x for x in bad_track if x[1]!='suspended']
            # 판의 어느 날에도 모든 부분이 이어지지 않으면 잠깐의 운휴가 아니라 그 판이 한 번도 다니지 않은 것이다. 끊긴 동안 다닌 구간으로 판을 나눠 적는다.
            # 노선 묶음 이름(총칭)이라 범위를 그대로 적는 판만 까닭과 함께 예외로 둔다 (常磐線 2015-03-14~2019-04-20, 원전 사고 불통)
            if off and base is None and not bad_track:R['K260m'].append((i,key,off[0][0],off[-1][0],'판 기간 내내 운휴 구간을 지나 하루도 다닐 수 없음'))
            elif off:R['K260i'].append((i,key,off[0][0],off[-1][0]))
            if bad_track:R['K260c'].append((i,key,bad_track[0][0],bad_track[-1][0],bad_track[0][1]))
            e['_miss']=dict(miss);e['_st']=set(stops)
            for g,(x,d) in bad_stop.items():R['K260b'].append((i,key+'/'+x,S.ja('node',x),d))
            if order:R['K260a'].append((i,key,'정차역 차례가 선로 차례와 다름'))
            if rep and not (e['k']<len(said.get(i) or ()) and said[i][e['k']].get('closed')):R['K260d'].append((i,key,'같은 칸을 두 번 지남',sorted(rep)[:4]))
            if way:R['K260f'].append((i,key,'한 방향 선로를 거스름'))
            # 다른 역에는 다 서는 계통이 판 도중에 새로 생긴 역에만 서지 않는 꼴
            late={g:d for g,d in miss.items() if d>base}
            if late and len(late)==len(miss):
                for g,d in late.items():R['K260g'].append((i,key+'/'+g,d,'판 도중에 연 역이 정차역 목록에 없음'))
            if not e['all']:
                got={x for x in stops};ends=[S.st(pts[0][1]),S.st(pts[-1][2])]
                for g,x in zip(ends,(pts[0][1],pts[-1][2])):
                    if g not in got:R['K260e'].append((i,key+'/'+x,'부분의 끝 역에 서지 않음',S.ja('node',x)))
        # 고리는 판마다 적는다(정의의 closed). 적은 것과 두 끝이 맞고, 팩의 service.closed는 고리인 판이 있다는 뜻이다
        tell=[x.get('closed') for x in said.get(i) or []]
        for k,(t_,l_) in enumerate(zip(tell,loops)):
            if t_ and not l_:R['K260h'].append((i,str(k),'고리라고 적혔는데 두 끝이 다름'))
            if l_ and t_ is None:R['K260h'].append((i,str(k),'두 끝이 같은데 고리인지 되돌이인지 적지 않음'))
        if bool(closed)!=any(tell):R['K260h'].append((i,'','service.closed가 판의 고리 표시와 다름'))
        # 정차역과 처음·끝 역은 판의 확실한 기간 내내 있던 자리여야 한다. 역이 옮겨진 날에는 판을 나누고 그 전 판에는 옛 자리를 적는다
        for e in es:
            a,b=S.sure(e)
            if a>=b or not e['parts']:continue
            rs=dict.fromkeys(p[0] for p in e['parts'])
            for x in dict.fromkeys(([] if e['all'] else list(e['stops']))+[e['parts'][0][1],e['parts'][-1][2]]):
                iv=[(v[0],v[3]) for r in rs for v in S.halt.get((r,x),())]
                if not iv:R['K260l'].append((i,str(e['k'])+'/'+x,S.ja('node',x),'이 판의 계통 어디에도 없는 노드'))
                elif min(v[0] for v in iv)>a or max(v[1] for v in iv)<b:R['K260l'].append((i,str(e['k'])+'/'+x,S.ja('node',x),a,b,min(v[0] for v in iv),max(v[1] for v in iv)))
        # 이웃한 판에는 서는 역이 그날의 자리(옮긴 역의 옛 자리·새 자리)로는 목록에 없는 꼴. 판을 나누면서 놓치기 쉽다
        for x,y in zip(es,es[1:]):
            for p,q in ((x,y),(y,x)):
                if p['all'] or q['all']:continue
                for g,d in p.get('_miss',{}).items():
                    if g not in q.get('_st',()):continue
                    at={z for (r,z),v in S.halt.items() if S.st(z)==g and r in {w[0] for w in p['parts']} and any(a<=d<t for a,b,c,t in v)}
                    if at and not at&set(q['stops']):R['K260j'].append((i,str(p['k'])+'/'+g,S.ja('node',min(at)),d))
        # ---- 판 사이
        for x,y in zip(es,es[1:]):
            # 경계가 범위면 앞 판의 끝과 뒤 판의 시작이 같은 차례여야 한다. 뒤 판이 앞 판의 끝보다 먼저 확실해지면 겹친다
            if y['fl']<x['tl'] or y['fh']<x['th']:R['K261a'].append((i,str(y['k']),x['tl'],x['th'],y['fl'],y['fh']))
            elif x['th']<y['fl']:R['K261b'].append((i,str(y['k']),x['th'],y['fl']))
        if es and (S.svc[i][1:3]!=(es[0]['fl'],es[0]['fh']) or S.svc[i][3:5]!=(es[-1]['tl'],es[-1]['th'])):R['K261c'].append((i,'',S.svc[i],es[0]['fl'],es[-1]['th']))
        # 이름은 그 이름으로 다닌 날이 있어야 한다. 지금 이름이 생긴 날에 계통이 끝나 있으면 그 뒤의 판이 빠진 것이다
        nh=[(h.get('ja'),lohi(h.get('from'))[0] or '',lohi(h.get('to'))[1] or END) for h in src.get(i,{}).get('name_history') or []]
        since=max([t_ for x,_,t_ in nh if x!=src.get(i,{}).get('ja') and t_<END]+[''])
        for x,f_,t_ in nh+[(src.get(i,{}).get('ja'),since,END)]:
            if es and not (f_<es[-1]['th'] and es[0]['fl']<t_):R['K265e'].append((i,x,'이 이름이던 날에 다니는 판이 없음',f_,t_,es[0]['fl'],es[-1]['th']))
        for e in es:
            if e['tl']>=END:continue
            if e['th']<=FLOOR:continue
            a,b=S.sure(e);last=max(a,day(b,-1)) if a<b else None
            w_=why(i,e)
            # 확실한 날이 없는 판은 때를 적지 않은 자료에서 온 것이어야 하고 까닭 글이 그렇게 말해야 한다
            if not last:
                if not re.search('시점|모름|미확인|확인 못',w_):R['K261e'].append((i,str(e['k']),e['fl'],e['fh'],e['tl'],e['th']))
                continue
            # 시작을 모르는 판의 확실한 날을 끝 전날로 지어낸 꼴. 확실한 날은 그날 다닌 것을 보인 자료의 날이어야 한다
            if e['fl']<'0001' and day(b,-1)<=a:R['K261f'].append((i,str(e['k']),a,b))
            if e is not es[-1]:continue
            was=S.edges(e,last)
            if was is None:continue
            gone=[x for x in was if S.life_on(x,e['th']) is None]
            if gone and len(gone)<len(was):R['K261d'].append((i,str(e['k']),e['tl'],e['th'],f'{len(gone)}/{len(was)}칸만 폐지'))
        # 시점만 아는 판의 기간은 선로에서 셈한 값이어야 하고, 다른 판도 범위의 바깥 한계가 선로와 역이 있던 기간을 벗어나면 안 된다 (규칙은 tools/service_limits.py 머리글)
        rows=said.get(i) or []
        if len(rows)==len(es):
            try:calc=limits(S,i,rows)
            except SystemExit as x:calc={};R['K261g'].append((i,'',str(x)))
            for k,(f,t) in calc.items():
                if (rows[k].get('from'),rows[k].get('to'))!=(f,t):R['K261g'].append((i,str(k),'선로에서 셈한 기간과 다름',rows[k].get('from'),rows[k].get('to'),f,t))
            for k,e in enumerate(es):
                if k in calc or not e['parts']:continue
                rf,rt=e['fl']<e['fh'],e['tl']<e['th'];lo,hi=sorted((e['fh'],day(e['tl'],-1)))
                if rf and rt and day(e['tl'],-1)<=e['fh']:R['K261g'].append((i,str(k),'시점 하나만 아는 판인데 seen이 없음',e['fl'],e['fh'],e['tl'],e['th']))
                w=window(S,e['parts'],e['stops'],lo,hi) if rf and e['fl']>'0001' or rt else None
                if w and rf and '0001'<e['fl']<w[0]:R['K261g'].append((i,str(k),'시작의 바깥 한계가 선로보다 앞',e['fl'],w[0]))
                if w and rt and w[1]<e['th']:R['K261g'].append((i,str(k),'끝의 바깥 한계가 선로보다 뒤',e['th'],w[1]))
            # 시작을 범위로만 알고 그 앞 끝이 경로의 마지막 칸이나 끝 정류장이 열린 날뿐이면, 그 번호는 그 앞에 더 짧게 다녔을 수 있다. 모른다고 적는다
            e=es[0]
            if NUMBERED.search(src[i]['ja'] if i in src else '') and e['parts'] and FLOOR<e['fl']<e['fh']:
                # 다닌 것이 확실한 첫날에서 선로를 거슬러 본다(뒤의 운휴나 정류장 이전은 상관없다). 정류장이 열린 날과, 까닭 글이 「…까지 열린·들어간 날」이라고 적은 것도 같다
                w=window(S,e['parts'],e['stops'],e['fh'],e['fh']);born={v[0] for (r,_),vs in S.halt.items() if r in {p[0] for p in e['parts']} for v in vs}|({w[0]} if w else set())
                if (e['fl'] in born or re.search('앞 끝은 [^.,]*(까지|쪽)[^.,]*(열린|들어간|시작한)',why(i,e))) and EARLIER not in why(i,e):R['K261h'].append((i,'0','시작의 앞 끝이 선로가 열린 날뿐인데 그 앞의 경로를 모른다는 말이 없음',e['fl'],e['fh']))
        for a_,b_ in zip(es,es[1:]):
            if (a_['tl'],a_['th'])==(b_['fl'],b_['fh']) and a_['parts']==b_['parts'] and a_['stops']==b_['stops']:R['K261i'].append((i,str(b_['k']),'앞 판과 경로와 정차역이 같음(1개의 판으로 둘 것)',b_['fl']))
        # 시작이 비면 기록 기준일 앞부터 다닌 것이다. 모르는 시작은 범위([..D])로 적는다
        if es and es[0]['fl']<'0001' and es[0]['fh']<'0001' and '기록 기준일 앞부터' not in why(i,es[0]):R['K262c'].append((i,'','시작이 비었는데 기준일 앞부터 다녔다는 근거가 없음'))
        # ---- 지금
        e=es[-1] if es else None
        if e and e['tl']>=END:
            if e['fh']>S.as_of:R['K262a'].append((i,str(e['k']),e['fl'],e['fh']))
            w=S.edges(e,S.as_of,True)
            if w is None:R['K262b'].append((i,str(e['k']),'기준일에 다니지 않는 구간'))
def _own_marks(S):
    """(계통의 기호 행, 이름에서 기호를 받은 계통, 제 색의 기간). 겹침과 기호를 보는 두 검사가 함께 쓴다"""
    own=collections.defaultdict(list)
    for r in S.m.execute('select service_id,route_id,from_node,to_node,valid_from_lo,valid_from_hi,valid_to_lo,valid_to_hi,code,shape,wide from service_mark'):own[r[0]].append(tuple(r)[1:])
    lent={r[0] for r in S.m.execute("select service_id from service_mark where src like '이름 「%'")}      # 제 이름에서 받은 기호는 따로 가진 기호가 아니다
    # 제 색: 계통은 service_hue, 노선은 구간마다의 line_hue(시작, 끝, 색)
    hue=collections.defaultdict(set)
    for q in('select service_id,valid_from_lo,valid_to_hi,hex from service_hue','select line_id,valid_from_lo,valid_to_hi,hex from line_hue where hex is not null'):
        for i,a,b,h in S.m.execute(q):hue[i].add((a,b,h))
    return own,lent,hue
def _overlaps(S,own,lent,hue,R):
    """K263 같은 때 같은 선로를 다니는 두 계통, 노선과 똑같은 계통"""
    ed=S.ed
    flat=[]
    for i,es in ed.items():
        for e in es:
            a,b=S.sure(e)
            if a>=b:continue
            w=S.edges(e,a)
            if w:flat.append((i,e,a,b,frozenset(w),frozenset(S.st(x) for x in e['stops']) if not e['all'] else None))
    by=collections.defaultdict(list)
    for x in flat:by[x[4]].append(x)
    for g in by.values():
        for k,x in enumerate(g):
            for y in g[k+1:]:
                if x[0]!=y[0] and x[2]<y[3] and y[2]<x[3] and x[5]==y[5]:R['K263a'].append((x[0],y[0],max(x[2],y[2]),min(x[3],y[3])))
    ops=lambda es_,d:frozenset(o for x in es_ for l,o,a,b in S.oper[x] if a<=d<b)
    nm=collections.defaultdict(list)
    for x in flat:nm[S.name(x[0])].append(x)
    for t,g in nm.items():
        for k,x in enumerate(g):
            for y in g[k+1:]:
                if x[0]!=y[0] and x[2]<y[3] and y[2]<x[3] and ops(x[4],x[2])&ops(y[4],y[2]):R['K263b'].append((x[0],y[0],t))
    whole=collections.defaultdict(set)
    for r,l in S.line_of.items():
        for e in S.redge[r]:whole[l].add(e)
    bare=lambda t:_bare('ja',t)
    for x in flat:
        lines={l for e_ in x[4] for l,o,a,b in S.oper[e_] if a<=x[2]<b}
        for l in lines:
            live={e_ for e_ in whole[l] if S.life_on(e_,x[2])=='open' and any(l2==l and a<=x[2]<b for l2,o,a,b in S.oper[e_])}
            if live and live==set(x[4]) and bare(S.name(x[0]))==bare(S.ja('line',l)) and not (x[0] not in lent and any(c[7] for c in own[x[0]])) and x[0] not in hue:R['K263c'].append((x[0],l,x[2]))
def _marks(S,own,hue,R):
    """K264·K276 노선 기호"""
    lc=collections.defaultdict(list)
    for r in S.m.execute('select line_id,route_id,from_node,to_node,valid_from_lo,valid_from_hi,valid_to_lo,valid_to_hi,code,shape from line_mark'):lc[r[0]].append(tuple(r)[1:])
    for t_,rows in (('계통',own),('노선',lc)):
        for i,cs in rows.items():
            wh=[c for c in cs if c[0] is None and c[7]]
            for k,x in enumerate(wh):
                for y in wh[k+1:]:
                    if x[7]!=y[7] and x[4]<y[5] and y[4]<x[5]:R['K264a'].append((i,x[7]+'/'+y[7],max(x[3],y[3])))
            for c in cs:
                if c[7] and c[3]>S.as_of:R['K264b'].append((i,c[7],'기준일 뒤 시작',c[3]))
                if c[7] and c[6]>=END and c[4]>S.as_of:R['K264b'].append((i,c[7],'시작의 늦은 쪽이 기준일 뒤',c[4]))
                if t_=='계통' and (c[6]<=S.svc[i][1] or S.svc[i][4]<=c[3]):R['K264b'].append((i,c[7] or '','계통 기간 밖의 기호 행',c[3],c[6]))
                if c[7] and c[8]:
                    sh=json.loads(c[8]);style=sh.get('style');fill=sh.get('fill')
                    for h in [fill.upper()] if fill else sorted({h for a,b,h in hue[i] if a<c[6] and c[3]<b}):
                        ink=h if sh.get('ink')=='line' else sh.get('ink');paper=h if style=='fill' else 'FFFFFF'
                        if ink and re.fullmatch('[0-9A-Fa-f]{6}',str(ink)) and contrast(str(ink),paper)<1.5:R['K264d'].append((i,c[7],ink,paper,round(contrast(str(ink),paper),2)))
    # 시작을 모르는 계통(판의 시작이 빈 것)이 아니면 기호의 시작도 적는다. 비우면 처음부터 그 기호였다는 뜻이 된다
    for i,c in S.m.execute('select service_id,code from service_mark where code is not null and valid_from is null order by 1,2'):
        if (S.svc[i][1] or '0000')[:4]>'0001':R['K264e'].append((i,c))
    # 노선 전체의 기호 행은 같은 때 그 노선의 가지(본선과 다른 선로)까지 덮는다. 운영사 노선도는 가지를 기호 없이 그리기도 하므로(阪和線 東羽衣), 가지마다 제 구간 행이 있거나 같은 기호라는 근거(예외 행)가 있어야 한다
    kin=collections.defaultdict(list)
    for r,l in S.line_of.items():kin[l].append(r)
    for l,cs in lc.items():
        for r in sorted(kin[l]):
            if S.role[r]=='main':continue
            alone=set(S.redge[r])-{e for q in kin[l] if q!=r for e in S.redge[q]}
            for c in cs:
                if c[0] is not None or not c[7]:continue
                live=[(max(a,c[4]),min(b,c[5])) for e in alone for l2,o,a,b in S.oper[e] if l2==l and max(a,c[4])<min(b,c[5])]
                if not live or any(d[0]==r and d[3]<=min(a for a,_ in live) and d[6]>=max(b for _,b in live) for d in cs):continue
                R['K276'].append((l,r,c[7],min(a for a,_ in live),max(b for _,b in live)))
def _names(S,src,R):
    """K265 이름·읽기·회사"""
    from service_ends import differs as end_diff
    ed=S.ed
    tri=collections.defaultdict(set)
    for i in ed:
        t={l:S.name(i,l) for l in('ja','ko','en')};s_=src.get(i,{})
        for l in t:
            if not t[l]:R['K265a'].append((i,l,'이름 없음'))
        if not s_.get('kana') or not s_.get('kana_source'):R['K265a'].append((i,'kana','읽기 또는 그 근거 없음'))
        # JR 노선을 지나지 않는 계통은 회사를 적는다
        ops_=[S.opname.get(o,o) for e in ed[i] for x in S.edges(e,S.sure(e)[0]) or () for l,o,a_,b_ in S.oper[x] if a_<=S.sure(e)[0]<b_]
        if s_ and not s_.get('operator') and ops_ and not any(re.match('JR|日本国有鉄道|.*旅客鉄道$',o) for o in ops_):R['K265a'].append((i,'operator','회사가 비었음',ops_[0]))
        R['K265d']+=[(i,k_,u_[:60]) for k_,u_ in open_notes(s_.get('_unverified'))]
        for l in('ko','en'):tri[l,t[l]].add(t['ja'])
        tri['ja',t['ja']].add((t['ko'],t['en']))
        # 괄호 안의 양 끝은 판의 끝 역과 역 이름에서 셈한 글이어야 한다(규칙은 tools/service_ends.py 머리글). 팩의 이름과 정의의 이름이 같은지도 본다
        # 지금 이름에 괄호가 없는 계통(고리가 된 名城線)도 옛 이름의 양 끝은 본다
        if s_:
            for f,x,y in end_diff(S,i,s_):R['K265b'].append((i,f,x,y))
        for l in t:
            if s_ and s_.get(l) and (t[l] or '').replace('~','–')!=s_[l]:R['K265b'].append((i,l+'/pack',t[l],s_[l]))
        for w in [s_]+(s_.get('name_history') or []):
            for l,x in tram_form(w):R['K265g'].append((i,l,w['ja'],x))
    for (l,t),v in tri.items():
        if len(v)>1:
            ids=sorted(i for i in ed if S.name(i,l)==t);R['K265c'].append((ids[0],l,t,ids[1:4]))
def _evidence(S,revs,R):
    """K266 정의의 근거와 까닭 글, K272 색의 근거"""
    ed=S.ed
    URL=re.compile(r'https?://|『[^』]+』')
    memo={}
    def struct(i):
        if i not in memo:
            rs={p[0] for e in ed[i] for p in e['parts']};memo[i]={z for r in rs for q in S.redge[r] for v in S.life[q] for z in v[:4]}|{z for (r,_),v in S.halt.items() if r in rs for w in v for z in w}
        return memo[i]
    for x in S.src:
        i=x['id']
        if not LV.search(str(x.get('_level') or '')):R['K266a'].append((i,'_level','근거 수준 없음'))
        for f in('code','no_code','shape'):
            for c in [x]+list(x.get('marks') or []):
                if c.get(f) is None:continue
                s_=str(c.get(f+'_src') or '')
                if not s_:R['K266a'].append((i,f+'_src','근거 없음'))
                elif not level(s_):R['K266a'].append((i,f+'_src','근거 수준 없음',s_[:60]))
        have={str(e.get(f)) for e in x['editions'] for f in('from','to')}|{str(c.get(f)) for c in [x]+list(x.get('marks') or []) for f in('valid_from','valid_to')}
        for u in x.get('_unverified') or []:
            if '넣지 않은 판' in u:continue
            for v in re.findall(r'\[[\dX.\-]*\.\.[\dX.\-]*\]',u):
                if v not in have:R['K266h'].append((i,v,'모른다고 적은 범위가 판이나 기호의 기간에 없음(고친 뒤 옛 글이 남음)',u[:60]))
        for e in x['editions']:
            k=str(e.get('from'))
            if not (e.get('why') or '').strip():R['K266a'].append((i,k+'/why','판의 까닭 없음'))
            if not e.get('src'):R['K266a'].append((i,k+'/src','판의 근거 없음'))
            for s_ in e.get('src') or []:
                if not URL.search(s_):R['K266b'].append((i,k,'찾아갈 수 없는 근거',s_[:80]))
            w=e.get('why') or ''
            for k_,m_ in said_days(e):R['K266g'].append((i,k+'/'+k_,m_))
            if re.search(r'=null\b',w):R['K266c'].append((i,k,'까닭 글이 시작이 비었다는데 값이 있음',w[:60]))
            if re.search(r'순환 계통\(|고리 계통|한 바퀴를 도는',w) and not e.get('closed'):R['K266c'].append((i,k,'까닭 글은 고리라는데 고리가 아님',w[:60]))
            for f in('from','to'):
                v=str(e.get(f) or '')
                if not re.fullmatch(r'\d{4}-\d\d-\d\d',v):continue
                y,mo,dd=v.split('-');txt=w+' '.join(e.get('src') or [])
                if v in txt or f'{y}年{int(mo)}月{int(dd)}日' in txt or y+mo+dd in txt:continue
                o_=re.findall(r'(?:oldid|revid)[=: ]*(\d{6,})',' '.join(e.get('src') or [])+' '+w)
                if any(v in (revs or {}).get(q,{}).get('dates',()) for q in o_):continue
                if v in struct(i):continue
                R['K266d'].append((i,k+'/'+f,'정확한 날의 근거가 없음(까닭 글·인용한 문서 판·선로와 역의 날)',v))
    # ---- 운행 계통 색: 근거가 색을 말로만 적어(「赤」) CSS 색 이름의 값으로 옮긴 색은 쓰지 않는다. 회사가 낸 값이나 값마다 근거가 달린 표의 값이면 색 이름과 같아도 그 값이다
    for i,h,s_ in S.m.execute('select service_id,hex,src from service_hue'):
        if h in _colors.NAMED and _colors.unpublished(s_):R['K272'].append((i,h,s_[:80]))
    for x in S.marks:
        for f in('code','no_code','pictogram','shape'):
            if x.get(f) is None:continue
            s_=str(x.get(f+'_src') or '');k='|'.join(str(x.get(q) or '') for q in('route','from','valid_from'))+'/'+f
            if not level(s_):R['K266e'].append((x['line'],k,'노선 행 근거에 수준 없음',s_[:60]))
            if f=='code' and not URL.search(s_) and not re.search(r'wikidata|oldid|revid',s_):R['K266f'].append((x['line'],k,'찾아갈 수 없는 근거',s_[:80]))
def _edit_days(S,revs,R):
    """K268 문서가 고쳐진 날·읽은 날을 확실한 날로 쓴 행"""
    def bounds(v):
        v=str(v or '');z=re.findall(r'\d{4}-\d\d-\d\d',v);return z
    rows=[(x['id'],str(e.get('from')),e.get('from'),e.get('to'),' '.join(e.get('src') or [])+' '+str(e.get('why') or '')) for x in S.src for e in x['editions']]
    rows+=[(x['id'],'기호',c.get('valid_from'),c.get('valid_to'),str(c.get('code_src'))) for x in S.src for c in [x]+list(x.get('marks') or [])]
    rows+=[(x['line'],'|'.join(str(x.get(q) or '') for q in('code','route','from')),x.get('valid_from'),x.get('valid_to'),str(x.get('code_src'))) for x in S.marks]
    for i,k,f,t,s_ in rows:
        ids=set(re.findall(r'(?:oldid|revid)[=: ]*(\d{6,})',s_))
        for o in ids:
            if revs is not None and o not in revs:R['K268a'].append((i,k,'고친 날을 적지 않은 문서 판(source_revisions.json)',o))
        ds={revs[o]['at'] for o in ids if revs and o in revs}
        for v in bounds(f)+bounds(t):
            # 범위의 뒤 끝이고 까닭이 「…판의 표」라고 적었으면 그날까지는 그렇게 적혀 있었다는 뜻이라 맞다
            if (v in ds or day(v,1) in ds) and not (f'{v}판' in s_ and any(re.fullmatch(r'\[.*\.\.'+v+r'\]',str(z)) for z in(f,t))):R['K268b'].append((i,k,'문서를 고친 날을 근거로 삼음',v))
            if v>S.as_of:R['K268c'].append((i,k,'기준일 뒤의 날',v))
def _locked(S,src,said,lock,R):
    """K267 정의·DB·ids.lock의 계통이 같은가"""
    ed=S.ed
    if lock is not None:
        for i in sorted(set(ed)^set(lock)):R['K267'].append((i,'','ids.lock과 다름'))
    for i in ed:
        for x in {y for e in ed[i] for p in e['parts'] for y in p[1:]}:
            en=(S.names.get(('node',x,'en')) or [('',)])[0][0];b_=re.sub(r'[^a-z0-9]+','_',''.join(c for c in unicodedata.normalize('NFD',en) if not unicodedata.combining(c)).lower().replace("'",'')).strip('_')
            if b_ and x[2:].startswith(b_+'_') and '_'+x[2:]+'_' in i+'_':R['K267'].append((i,x,'계통 ID에 역 ID의 구분 접미사가 들어감'))
    if set(src)!=set(ed):
        for i in sorted(set(src)^set(ed)):R['K267'].append((i,'','정의와 DB의 계통이 다름'))
    # 정의를 고치고 원본(services.yaml)을 다시 만들지 않으면 판이 어긋난다
    for i in sorted(set(src)&set(ed)):
        if len(said[i])!=len(ed[i]):R['K267'].append((i,'','정의와 DB의 판 수가 다름',len(said[i]),len(ed[i])))
def checks(S,revs=None,lock=None):
    """(열쇠·제목, 행 목록, 단계)들. 행은 (계통 ID, 열쇠 글, 설명…)"""
    S._hd={};src={x['id']:x for x in S.src}
    said={i:sorted(x['editions'],key=lambda e:lohi(e.get('from'))[0] or '') for i,x in src.items()}
    R=collections.defaultdict(list);own,lent,hue=_own_marks(S)
    _editions(S,src,said,R)
    _overlaps(S,own,lent,hue,R)
    _marks(S,own,hue,R)
    _names(S,src,R)
    _evidence(S,revs,R)
    _edit_days(S,revs,R)
    _locked(S,src,said,lock,R)
    return R
def directions(S):
    """K274 계통의 판이 이웃한 두 부분에서 한 노선(route)의 끝 역으로 들어와 그 역을 지나가는 노선으로 나가면, 나간 쪽의 이어짐이 그날 있어야 한다.
    쪽은 노선의 역 차례로 본다. 이어짐의 다음 역은 그날의 정차역이라 판이 적은 역과 이름이 다를 수 있고(天王寺 1961-1964: 今宮),
    그쪽에 그날 서는 역이 없으면 노선 끝에서 만나는 다음 노선의 역이다(菊井町 1951: 那古野町 너머 名古屋駅前). 그날 서지 않는 접점(駒ヶ嶺 1952년 앞)에는 이어짐 행이 없으므로 보지 않는다"""
    R={'K274':[]};seq=collections.defaultdict(list);lk=collections.defaultdict(list);at=collections.defaultdict(set);done=set()
    for r,q,n_ in [tuple(x) for x in S.m.execute('select route_id,seq,node_id from route_stop order by route_id,seq')]:seq[r].append((q,n_));at[n_].add(r)
    for r,n_,o,g,nx,f,t in [tuple(x) for x in S.m.execute("select l.route_id,s.node_id,l.other_line_id,l.other_route_id,l.next_stop_node,l.valid_from_lo,l.valid_to_hi from route_link l join route_stop s on s.route_id=l.route_id and s.seq=l.seq where l.kind in ('continue','branch')")]:lk[r,S.st(n_),o].append((g,nx,f,t))
    def one(r,x):return sum(any(S.st(y)==S.st(x) for y in S.ends[e]) for e in S.redge[r])==1
    def way(r,x,y):
        a=[q for q,n_ in seq[r] if S.st(n_)==S.st(x)];b=[q for q,n_ in seq[r] if n_==y]
        if a and not b:
            b=[q for q,n_ in (seq[r][0],seq[r][-1]) if at[n_]&at[y]]
        return {1 if q>p else -1 for p in a for q in b if p!=q}
    for i,es in S.ed.items():
        for e in es:
            a,b=S.sure(e);first=[a]+[x for x in S.days(e) if x>a] if a<b else [e['fh'] if e['fh']<END else e['tl']]
            for p,q in zip(e['parts'],e['parts'][1:]):
                for x,y in ((p,q),((q[0],q[2],q[1]),(p[0],p[2],p[1]))):
                    if S.st(x[2])!=S.st(y[1]) or not one(x[0],x[2]) or one(y[0],y[1]):continue
                    # 두 부분 가운데 하나가 운휴인 날에는 열차가 그 역을 지나지 않는다. 판 내내 운휴였으면 볼 날이 없다(常磐線 駒ヶ嶺–浜吉田 옛 선로 2015-03-14~2016-12-10)
                    d=next((d for d in first if not any(S.life_on(c,d)=='suspended' for z in(x,y) for c in (S.walk(z,d,False) or ((),))[0])),None)
                    if d is None:continue
                    if not any(f<=d<t for f,_,_,t in S.halt.get((x[0],x[2]),())):continue
                    w=S.walk(y,d,False)
                    if not w or len(w[1])<2:continue
                    out=set(w[1][1:]);side=way(y[0],y[1],y[2]);k=(i,x[0],x[2],y[0],y[2])
                    if k in done or any(g in (None,y[0]) and f<=d<t and (nx in out or way(y[0],y[1],nx)&side) for g,nx,f,t in lk[x[0],S.st(x[2]),S.line_of[y[0]]]):continue
                    done.add(k);R['K274'].append((i,x[0],S.ja('node',x[2]),y[0],S.ja('node',w[1][1]),d))
    return R
def one_ways(S):
    """K260n 도는 쪽마다 번호가 다른 고리(伊予鉄 1·2号線, 富山 1960년대 3·4系統)는 저마다 한 방향이다. 두 판이 같은 때 같은 선로를 서로 거꾸로 도는데 어느 한쪽이라도 두 방향(both)이면
    같은 열차를 두 계통으로 고를 수 있고, 다니지 않는 방향도 기록된다. DB의 방향이 정의(services.json)와 다른 판도 여기서 건다(시드만 또는 정의만 고친 것)"""
    R={'K260n':[]};loops=[];said={x['id']:sorted(x['editions'],key=lambda e:lohi(e.get('from'))[0] or '') for x in S.src}
    for i,es in S.ed.items():
        for e in es:
            v=said.get(i) or [];w=(v[e['k']].get('direction') or 'both') if e['k']<len(v) else None
            if w is not None and w!=e['way']:R['K260n'].append((i,str(e['k']),'정의와 DB의 방향이 다름',w,e['way']))
            if e['parts'] and S.st(e['parts'][0][1])==S.st(e['parts'][-1][2]):loops.append((i,e))
    def ring(e,d):
        """그날 판이 달리는 차례대로의 (칸, 떠난 역, 닿은 역)"""
        out=[]
        for p in e['parts']:
            w=S.walk(p,d,False)
            if w is None or len(w[1])!=len(w[0])+1:return None
            out+=[(x,S.st(a),S.st(b)) for x,a,b in zip(w[0],w[1],w[1][1:])]
        return out
    for n_,(i,a) in enumerate(loops):
        for j,b in loops[n_+1:]:
            lo,hi=max(a['fl'],b['fl'],FLOOR),min(a['th'],b['th'])
            if i==j or lo>=hi or a['way']==b['way']=='forward':continue
            # 두 판이 함께 다닌 것이 확실한 첫날. 확실한 날이 없으면 늦어도 다니기 시작한 날
            d=max(a['fh'],b['fh'],FLOOR);d=d if d<hi else lo;x,y=ring(a,d),ring(b,d)
            if not x or not y or len(x)!=len(y):continue
            z=[(e_,q,p) for e_,p,q in reversed(y)]
            if any(x==z[k:]+z[:k] for k in range(len(z))) and x!=y:R['K260n'].append((i,str(a['k']),'같은 선로를 거꾸로 도는 고리가 따로 있는데 두 방향임',j,str(b['k']),d,a['way'],b['way']))
    return R
def colourless(S):
    """K279 다니는 노면전차 계통은 화면에서 색으로 고르므로 제 색(service_hue)이 있어야 한다"""
    kind=dict(tuple(r) for r in S.m.execute('select id,type from line'));on=lambda a,b:a<=S.as_of<b
    lit={i for i,a,b in [tuple(r) for r in S.m.execute('select service_id,valid_from_lo,valid_to_hi from service_hue')] if on(a,b)}
    return {'K279':[(i,S.ja('service',i)) for i,es in sorted(S.ed.items()) if i not in lit and any(on(e['fl'],e['th']) and any(kind[S.line_of[p[0]]]=='tram' for p in e['parts']) for e in es)]}
def unverified(us):
    """확인 못 했다는 표시를 종류(이름·색·기호·날·그 밖)로 가른다. 기준선의 행 열쇠에 쓴다(open_notes)"""
    out={}
    for u in us or ():
        k='이름' if re.search(r'나무위키|\bko\b|\ben\b|영어|영문|호칭|안내 이름|이름은|표기\(|애칭',u) else '색·기호' if re.search(r'색|hex|기호|배지|code|그림',u) else '날' if re.search(r'날|시작|끝|폐지|기간|도입|첫|시대|년',u) else '그 밖'
        out.setdefault(k,[]).append(u)
    return out
def open_notes(us):
    """확인 못 했다는 글마다 (행 열쇠, 글). 열쇠는 「종류 글의 지문」이라, 같은 계통의 같은 종류에 모름을 더하거나 다른 모름으로 바꿔도 기준선에 없던 행이 된다"""
    return [(k+' '+hashlib.sha1(u.encode()).hexdigest()[:8],u) for k,v in unverified(us).items() for u in dict.fromkeys(v)]
NUMBERED=re.compile(r'([0-9A-Z甲乙]|[一二三四五六七八九])(号系統|系統|号線)(（|$)')
EARLIER='이 번호가 그 앞에 더 짧은 경로로 다녔는지는 모름'
def said_days(e):
    """판의 까닭 글이 「시작 날:」「끝 날:」로 적은 값과 그 뒤에 옮긴 글의 날이 판의 값과 맞는가. 끝난 날은 자료가 마지막 날(전날)로 적기도 한다. 거리(「5.3km」)는 날이 아니다. 어긋난 (칸, 글)을 낸다"""
    w=e.get('why') or '';day_=r'(\[[^\]]*\]|\d{4}-\d\d-\d\d)';out=[]
    for l,f in(('시작','from'),('끝','to')):
        for h in re.finditer(r'(?:^|[ .])'+l+' '+day_+':',w):
            if h[1]!=str(e.get(f)):out.append((f,f'글 {h[1]}, 값 {e.get(f)}'));continue
            if h[1][0]=='[':continue
            seg=re.split(r'(?:시작|끝) '+day_+':|근거 수준',w[h.end():])[0];ok={tuple(map(int,x.split('-')[1:])) for x in(h[1],day(h[1],-1))}
            for q in re.findall('「([^」]*)」',seg):
                got={(int(a),int(b)) for a,b in re.findall(r'(?<![\d.])(\d{1,2})\.(\d{1,2})(?![\d.]|\s*km)',q)+re.findall(r'(\d{1,2})月(\d{1,2})日',q)}
                if got and not got&ok:out.append((f,f'{h[1]}의 근거로 옮긴 글에 그 날이 없음: {q[:60]}'))
    return out
def uncovered(S):
    """K278 번호로 부르는 계통의 도시에서, 그 계통들이 지나는 노선의 선로가 열려 있었는데 어느 계통의 판도 덮지 않는 기간. 빠진 번호나 짧게 적은 판을 찾는 목록이다.
    기간은 그 노선을 지난 가장 이른 판의 확실한 첫날부터 가장 늦은 판의 끝까지만 본다. 행은 (노선, 계통|칸|처음) 하나씩이고 기준선이 행으로 견준다"""
    R={'K278':[]};use=collections.defaultdict(list);span={}
    for x in S.src:
        for e in S.ed.get(x['id'],()):
            a,b=max(e['fl'],FLOOR),min(e['th'],day(S.as_of,1))
            for p in e['parts']:
                # 덮는 것은 어느 계통이든 되고(広電 循環線), 볼 노선만 번호 계통이 정한다
                # 이름이 정식 노선의 이름인 것(2나, 千葉都市モノレール2号線)은 번호로 부르는 계통이 아니다
                if NUMBERED.search(x['ja']) and (x.get('naming') or {}).get('step')!='2나':l=S.line_of[p[0]];f=max(e['fh'],FLOOR);o=span.get(l,(END,''));span[l]=(min(o[0],f),max(o[1],b))
                for d in [a]+[z for z in S.days(e) if a<z<b]+[e['fh']]:
                    for c in (S.walk(p,d,False) or ((),))[0]:use[c].append((a,b))
    for r in sorted(S.redge):
        l=S.line_of[r]
        if l not in span:continue
        for c in S.redge[r]:
            for f,_,_,t,st in S.life[c]:
                if st!='open':continue
                f,t=max(f,span[l][0]),min(t,span[l][1]);at=f
                for a,b in sorted(set(use.get(c,())))+[(t,t)]:
                    if a>at and at<t:
                        z=min(a,t);x,y=S.ends[c]
                        if (datetime.date.fromisoformat(z)-datetime.date.fromisoformat(at)).days>1:R['K278'].append((l,f'{r}|{c}|{at}',S.ja('node',x)+'–'+S.ja('node',y),at,z))
                    at=max(at,b)
    return R
def tram_form(w):
    """번호나 글자로 부르는 계통 이름의 한국어·영어 꼴(docs/rules/service-name.md). 일본어의 끝말이 정한다. 어긋난 (언어, 글)을 낸다"""
    h=re.search(r'(補?)([一二三四五六七八九]|\d+|[A-Z])(号系統|系統|号線)(?:（([^（）]+)）)?$',w.get('ja') or '')
    if not h:return []
    n='一二三四五六七八九'.find(h[2])+1 or h[2];k=h[3]
    # 甲·乙은 정한 글자로 옮기고, 다른 괄호 말은 세 언어 모두에 하나씩 있는지만 본다(글자는 회사가 쓰는 이름이라 규칙으로 만들지 않음)
    free=h[4] and h[4] not in '甲乙';cut=lambda v:re.sub(r' \([^()]+\)$','',v or '')
    ko=(' 보' if h[1] else ' ')+str(n)+{'系統':'계통','号系統':'호 계통','号線':'호선'}[k]+({'甲':' (갑)','乙':' (을)'}[h[4]] if h[4] and not free else '')
    en=(' Auxiliary' if h[1] else '')+(' Line ' if k=='号線' else ' Route ')+str(n)+({'甲':' (A)','乙':' (B)'}[h[4]] if h[4] and not free else '')
    return [(l,w.get(l)) for l,e in (('ko',ko),('en',en)) if not (cut(w.get(l)) if free else w.get(l) or '').endswith(e) or free and cut(w.get(l))==(w.get(l) or '') or re.search(r'제\d',w.get(l) or '')]
def sections(m,n,aliases):
    """구간 찾는 말(service_aliases.json의 sections 행, DESIGN §2.7)의 감사 K270. 애칭은 찾기에만 쓰는 글이라 화면에 보일 수 있는 자리 어디에도 있으면 안 된다"""
    R=collections.defaultdict(list);texts=collections.defaultdict(set);main={}
    for t,v in aliases.items():
        if not isinstance(v,dict):continue
        s_=v if v.get('sections') else aliases.get(v.get('alias_of')) or {}
        if not s_.get('sections'):continue
        if s_ is v:main[t]=v
        for x in (t,v.get('ko'),v.get('en')):
            if x:texts[x].add(s_['id'])
    for t,v in main.items():
        for f in('ko','en','kana','kana_source','why','src'):
            if not v.get(f):R['K270b'].append((v['id'],f,'빈 칸'))
    # 화면에 나올 수 있는 글: 두 DB의 모든 글 열. 찾기 색인과 구간 찾는 말의 별칭 행만 뺀다(포함도 봄: 「요산선(사랑이 있는 이요나다선)」 같은 꼴)
    q=lambda x:'"'+x.replace('"','""')+'"'
    flat=lambda x:re.sub(r'\s','',x);want={flat(t):(t,sorted(i)[0]) for t,i in texts.items()}
    pat=re.compile('|'.join(re.escape(x) for x in sorted(want,key=len,reverse=True))) if want else None
    over={('service',i) for i, in m.execute("select id from service where valid_to_lo<'9999'")};past=collections.defaultdict(set)
    for k,i,x in n.execute('select entity_type,entity_id,text from name'):past[x].add((k,i))
    for db,what in((m,'master'),(n,'names')):
        for (t,) in db.execute("select name from sqlite_master where type='table' and name not like 'sqlite_%' and name not like 'search%' order by 1").fetchall():
            for c in db.execute(f'pragma table_info({q(t)})').fetchall():
                # src·source·note·why 따위 근거 글은 팩에 넣지 않는다
                if (c[2] or '').upper() not in('TEXT','') or c[1] in('src','source','note','why','basis','name_source','reading_source','source_title'):continue
                # 기록 가져오기·내보내기의 대응표(noritsubushi)는 상대 앱의 노선 이름이라 화면에 나오지 않는다
                cond=" and entity_type<>'alias_section' and kind<>'noritsubushi'" if what=='names' and t=='alias' else ''
                for (x,) in db.execute(f'select distinct {q(c[1])} from {q(t)} where typeof({q(c[1])})=\'text\'{cond}'):
                    h=pat and re.search(pat,flat(x))
                    # 그 애칭이 회사 목록에 따로 한 항목이던 때의 끝난 계통(花咲線, 近江鉄道의 線区愛称)은 그 계통의 이름이다. 다른 개체가 같은 글을 쓰면 건다
                    if h and h[0]==flat(x) and t=='name' and c[1]=='text' and past[x] and past[x]<=over:continue
                    if h:R['K270a'].append((want[h[0]][1],f'{what}.{t}.{c[1]}','애칭이 화면에 보일 수 있는 글에 남음',x))
    for i,l,x in n.execute("select entity_id,lang,text from name where entity_type='alias_section'"):R['K270a'].append((i,l,'구간 찾는 말에 이름 행이 있음',x))
    got=collections.defaultdict(set)
    for i,l in m.execute('select id,line_id from alias_section'):got[i].add(l)
    ids={v['id']:{s_['line_id'] for s_ in v['sections']} for v in main.values()}
    for i in sorted(set(got)|set(ids)):
        if got.get(i)!=ids.get(i):R['K270c'].append((i,'정의와 DB의 대상 노선이 다름',sorted(got.get(i,())),sorted(ids.get(i,()))))
    found={i for (i,) in n.execute("select distinct entity_id from search where entity_type='alias_section'")}
    for i in sorted(set(ids)-found):R['K270c'].append((i,'찾기 색인에 없음'))
    return R
def naming(S,aliases):
    """운행 계통의 수록과 이름(docs/rules/service-name.md)의 감사 K273. 지금 다니는 계통마다 정의의 naming 칸(회사 목록에 적힌 항목)이 있고 규칙과 맞아야 한다"""
    R=collections.defaultdict(list)
    norm=lambda x:re.sub(r'[（(\[［〔]','＜',re.sub(r'[）)\]］〕]','＞',re.sub(r'\s','',unicodedata.normalize('NFKC',x or '')))).replace('～','–').replace('〜','–').replace('~','–')
    bare=lambda t:_bare('ja',t)
    # 회사 이름을 떼거나 「本線」을 「線」으로 줄인 것은 같은 이름이다
    same=lambda b,legal:any(legal==w or legal.endswith(w) for w in (lambda v:(v,v[:-1]+'本線' if v.endswith('線') and not v.endswith('本線') else v))(b.replace(' ','')))
    legal={i:v[0][0] for (t,i,l),v in S.names.items() if t=='line' and l=='ja'};texts=set(legal.values())
    at=lambda e:next(((l,o) for l,o,a,b in S.oper[e] if a<=S.as_of<b),(None,None))
    held=collections.defaultdict(set)
    for e in S.life:
        if S.life_on(e,S.as_of):held[at(e)].add(e)
    now={x['id']:x for x in S.src if any(lohi(e.get('to'))[1] is None or e.get('to')=='ongoing' for e in x['editions'])}
    shown=collections.Counter(x['ja'] for x in now.values());words={t:v for t,v in aliases.items() if isinstance(v,dict) and (v.get('service') or v.get('sections') or v.get('alias_of'))}
    for i,x in now.items():
        g=x.get('naming') or {};step=g.get('step')
        for f in('step','kind','printed','src','read'):
            if not g.get(f):R['K273a'].append((i,f,'빈 칸'))
        # 근거는 누구나 열 수 있는 주소여야 한다. 내려받은 파일의 길이나 설명을 붙인 주소는 찾아갈 수 없다
        for f in('src','name_src','plain_src'):
            for u in (g.get(f) if isinstance(g.get(f),list) else [g[f]] if g.get(f) else []):
                if not re.fullmatch(r'https?://[^\s/]+\.[^\s/]+(/\S*)?',str(u)):R['K273a'].append((i,f,'공개 주소가 아님',u))
        if re.search('[가-힣]',g.get('printed') or ''):R['K273a'].append((i,'printed','회사가 적은 글자 그대로가 아님(우리 설명이 섞임)',g['printed']))
        if step not in('2가','2나','3'):R['K273a'].append((i,'step','단계가 아님',step));continue
        if any(k not in(1,2,3) for k in g.get('kind') or ()):R['K273a'].append((i,'kind','근거 종류가 아님',g['kind']))
        b=bare(x['ja']);own=b
        if g.get('prefix'):
            own=b[len(g['prefix']):]
            if not b.startswith(g['prefix']):R['K273b'].append((i,'prefix','이름이 회사 이름으로 시작하지 않음',g['prefix']))
        w=norm(g.get('printed'))
        # 이름의 근거가 공동 보도자료면(name_src) 목록의 글자와 다를 수 있다
        if not g.get('name_src') and not any(norm(v) in w for v in (own,own[:-2]+'線' if own.endswith('本線') else own)):R['K273b'].append((i,'','보이는 이름이 적힌 글자와 다름',x['ja'],g.get('printed')))
        es=[e for e in S.edges(S.ed[i][-1],S.as_of) or ()] if S.ed.get(i) and S.ed[i][-1]['tl']>=END else []
        if not es:continue
        on=collections.defaultdict(set)
        for e in es:on[at(e)].add(e)
        lines={l for l,_ in on}
        if step=='3':
            mine=[k for k in on if same(b,legal.get(k[0],''))]
            if b==x['ja'] or not mine:R['K273c'].append((i,'ja','「정식 노선 이름（A–B）」이 아님',x['ja']))
            for f in('through','other'):
                if not g.get(f):R['K273c'].append((i,f,'이어 달림을 확인한 기록이나 같은 노선의 둘째 항목이 없음'))
            for k in mine:
                if on[k]>=held[k]:R['K273c'].append((i,'whole','회사가 맡은 구간 전체라 구간 항목이 아님',legal[k[0]]))
        if step=='2나' and (len(lines)<2 or not any(same(b,legal.get(l,'')) for l in lines)):R['K273d'].append((i,'','정식 노선이 1개뿐이거나 지나는 노선의 이름이 아님',x['ja'],sorted(legal.get(l,'') for l in lines)))
        if step=='2가' and not re.search(r'[0-9A-Z]+(系統|号線)',x['ja']) and len(on)==1 and all(v>=set().union(*(h for k,h in held.items() if k[0] in lines)) for v in on.values()):R['K273h'].append((i,'','정식 노선 1개의 전 구간. 노선의 별칭으로 둘 것',x['ja']))
        if (x['ja'] in texts or shown[x['ja']]>1) and not (g.get('plain')=='순환' and S.svc[i][0] or g.get('plain')=='총칭' and g.get('plain_src') or g.get('prefix')):R['K273e'].append((i,'','같은 글자의 이름이 있는데 양 끝도 까닭(순환·총칭·회사 이름)도 없음',x['ja']))
        q=x['ja'][:-1].split('・') if x['ja'].endswith('線') else []
        if len(q)>1 and all(any(same(v+'線',t) for t in texts) for v in q) and not g.get('one_entry'):R['K273g'].append((i,'','이어 적은 이름인데 읽은 목록마다 1항목이라는 기록(one_entry)이 없음',x['ja']))
        if x['ja'] in words:R['K273f'].append((i,x['ja'],'검색어로 둔 이름이 보이는 이름으로도 쓰임'))
    # 노선의 애칭을 검색어로만 두면 그 노선은 2나를 다시 물어야 한다: 열차가 이웃 노선까지 이어 다니는 노선인데 정식 이름의 계통도, 물어본 결과(through)도 없으면 빠뜨린 것이다
    held_=collections.defaultdict(set)
    for l,o in held:held_[l].add(o)
    on_=collections.defaultdict(set)
    for r,o in S.m.execute("select l.route_id,l.other_line_id from route_link l join route_stop s on s.route_id=l.route_id and s.seq=l.seq where l.kind='continue' and l.valid_to='ongoing' and s.valid_to='ongoing'"):
        a=S.line_of[r]
        if a!=o and a in held_ and o in held_:on_[a].add(o)
    byname=collections.defaultdict(set)
    for (t,i,l),v in S.names.items():
        if t=='line' and l=='ja' and i in held_:byname[v[0][0]].add(i)
    named=[bare(x['ja']) for x in now.values()]
    for t,v in aliases.items():
        if not isinstance(v,dict) or v.get('alias_of') or v.get('service') or re.search('[가-힣]',t):continue
        ls={s_['line_id'] for s_ in v['sections']} if v.get('sections') else set(v.get('line_ids') or ()) or ({S.line_of[v['route']]} if v.get('route') in S.line_of else {v['line_id']} if v.get('line_id') else byname.get(v.get('line'),{v.get('line')}))
        for l in sorted(x for x in ls if x):
            if l in on_ and not v.get('through') and not any(same(b,legal.get(l,'')) for b in named):R['K273i'].append((l,t,'애칭을 검색어로 두었는데 2나(이어 다니고 회사가 전체를 그 이름으로 부름)를 물어본 결과가 없음',legal.get(l)))
    return R
def listed(S,data,aliases):
    """K277 회사의 노선 목록(data/overrides/operator_lists.json)의 완결. 기준일에 다니는 노선을 가진 회사마다 행이 있고(a), 목록의 항목은 모두 그 회사의 정식 노선이나 운행 계통이나 검색어로 풀리거나
    까닭이 있고(b), 노선은 모두 어느 항목으로 풀리거나 목록에 없는 까닭이 있고(c), 항목의 처음 역과 끝 역은 그 이름의 노선·계통 위에 있거나 까닭이 있어야 한다(d: 이웃 노선까지 가는 이름을 빠뜨린 것. 끝이 여럿이면 모두 보고, 역으로 읽지 못한 끝도 알림).
    웹을 다시 읽지는 않는다. 본 날과 항목은 데이터가 갖는다"""
    R=collections.defaultdict(list)
    N=lambda x:re.sub(r'\s','',unicodedata.normalize('NFKC',x or '')).replace('〜','~').replace('～','~').replace('–','~').replace('ケ','ヶ').replace('･','・')
    # 「本線」을 「線」으로 줄인 항목은 그 목록 전체가 그렇게 줄여 쓸 때만 같은 이름이다(JR東日本의 総武線은 総武本線이 아님)
    cut_=[True];main_=lambda v:{v,v[:-2]+'線'} if v.endswith('本線') and cut_[0] else {v}
    # 이름의 노선 전체(다른 회사 구간까지)와, 같은 역으로 묶인 노드들의 그날 이름
    own=collections.defaultdict(lambda:collections.defaultdict(set));whole=collections.defaultdict(set);said_=collections.defaultdict(set)
    for (k_,q,g_),v in list(S.names.items()):
        if k_=='node' and g_=='ja':said_[S.st(q)]|={N(n_) for n_,_,a,b in v if a<=S.as_of<b}
    known=set().union(*said_.values())
    hidden={l for l, in S.m.execute("select id from line where rule_class='hidden'")}
    for e in S.life:
        if S.life_on(e,S.as_of):
            for l,o,a,b in S.oper[e]:
                if a<=S.as_of<b and o and l not in hidden:own[o][l].add(e);whole[l].add(e)
    run={};ran={}
    for x in S.src:
        e=(S.ed.get(x['id']) or [None])[-1]
        if e and e['tl']>=END:run[x['id']]=N(re.sub(r'（[^（）]*）$','',x['ja']));ran[x['id']]=set(S.edges(e,S.as_of) or ())
    lname={l:N(S.ja('line',l)) for v in own.values() for l in v}
    tail=lambda w,full:len(w)>1 and any(f==w or f.endswith(w) for f in main_(full))
    words=collections.defaultdict(set);byja=collections.defaultdict(set)
    for l,v in lname.items():byja[v].add(l)
    for t,v in aliases.items():
        if not isinstance(v,dict) or v.get('alias_of'):continue
        words[N(t)]|={s_['line_id'] for s_ in v['sections']} if v.get('sections') else {v['service']} if v.get('service') else set(v.get('line_ids') or ()) or ({S.line_of[v['route']]} if v.get('route') in S.line_of else {v['line_id']} if v.get('line_id') else byja.get(N(v.get('line'))) or {v.get('line')})
    rows={x['operator']:x for x in data}
    for o in sorted(set(own)^set(rows)):R['K277a'].append((o,'','기준일에 다니는 노선이 있는 회사인데 목록 행이 없음' if o in own else '기준일에 다니는 노선이 없는 회사의 행'))
    for o,x in sorted(rows.items()):
        if o not in own:continue
        lines=own[o];mine={s for s,es in ran.items() if any(es&k for k in lines.values())};as_=x.get('as') or {};why=x.get('why') or {};off=x.get('off') or {};hit=set();used=set()
        if not re.fullmatch(r'\d{4}-\d\d-\d\d',str(x.get('read') or '')):R['K277a'].append((o,'read','목록을 본 날이 없음'))
        shut=x.get('unread') or x.get('unprinted')
        if x.get('unprinted') and not all(re.match('https?://',u) for u in x['unprinted']):R['K277a'].append((o,'unprinted','본 쪽의 주소가 아님'))
        if not x.get('lists') and not shut:R['K277a'].append((o,'lists','읽은 목록도 읽지 못한 까닭도 없음'))
        opn=N(S.opname.get(o) or '')
        def find(w):
            """글 하나가 가리키는 노선·계통"""
            w=N(w);g={l for l in lines if tail(w,lname[l])}|{s for s in mine if tail(w,run[s])}
            g|={z for z in words.get(w,()) if z in lines or z in mine}
            for z in words:
                if len(w)>3 and z.endswith(w):g|={y for y in words[z] if y in lines or y in mine}
            return g
        def bare(w):
            """꾸밈말을 뗀 이름: 묶음표 속 구간·행선지, 방면, 上り·下り, 「시각표」, 뒤에 붙은 번호, 「市営地下鉄」"""
            w=re.sub(r'「[^」]*」|【[^】]*】|\[[^\]]*\]','',N(w));w=re.sub(r'^[●〇○]|^市営地下鉄|:.*$|・駅$','',w)
            return re.sub(r'(?<=線)([^線()]*方面|の?列車時刻|[^線()]*時刻表|上り|下り|\d+)$','',re.sub(r'(上り|下り)\([^()]*\)','',w))
        def split(w):
            w=re.sub(r'\([^()]*\)','',N(w));ps=w.split('・');end_=next((z for z in('新幹線','ライン','線') if w.endswith(z)),'')
            gs=[find(p if p.endswith(('線','ライン')) else p+end_) for p in ps]
            return set().union(*gs) if len(ps)>1 and all(gs) else set()
        def solve(w):
            w=N(w)
            if bare(w)!=w:
                got=solve(bare(w))
                if got:return got
            if '/' in w:
                # 같은 노선을 두 번 적은 항목(상·하행, 기호)이라 모두 같은 곳으로 풀려야 한다
                gs=[solve(p) for p in re.sub(r'\([^()]*\)','',w).split('/') if not re.fullmatch('[A-Z]{1,2}',p)]
                if gs and all(gs) and set.intersection(*gs):return set().union(*gs)
            if len(lines)==1 and w==opn:return set(lines)
            got=find(w)
            if got:return got
            b=re.sub(r'\([^()]*[~/][^()]*\)$','',w)
            if b!=w:
                got=solve(b)
                if got:return got
            m_=re.fullmatch(r'(.+?)\(([^()]*)\)',b)
            if m_:
                got=find(m_[1])|find(m_[2])
                if got:return got
            return split(b)
        for z in x.get('lists') or ():
            if z.get('pages') is not None and (set(z['pages'])!={i if isinstance(i,str) else i[0] for i in z.get('items') or ()} or not all(re.match('https?://',str(u)) for u in z['pages'].values())):R['K277a'].append((o,'pages','항목마다의 주소가 항목과 맞지 않음',z.get('src')))
            for f in('kind','list','src','items'):
                if not z.get(f):R['K277a'].append((o,f,'목록의 빈 칸',z.get('src')))
            if not re.fullmatch(r'https?://[^\s/]+\.[^\s/]+(/\S*)?',str(z.get('src'))):R['K277a'].append((o,'src','공개 주소가 아님',z.get('src')))
            m_=re.match(r'https://web\.archive\.org/web/(\d{4})(\d\d)(\d\d)\d{6}/(.+)$',str(z.get('src')))
            if m_ and (z.get('orig'),z.get('copied'))!=(m_[4],'-'.join(m_.groups()[:3])):R['K277a'].append((o,'orig','사본의 원래 주소나 뜬 날이 사본 주소와 다름',z.get('src')))
            cut_[0]=not any('本線' in (i if isinstance(i,str) else i[0]) for i in z.get('items') or ())
            for i in z.get('items') or ():
                w,ends=(i,()) if isinstance(i,str) else (i[0],i[1:])
                span_=(re.findall(r'[\[(]([^\[\]()]*~[^\[\]()]*)[\])]',N(re.sub(r'\s+[-–－]\s+','~',i))) or [''])[-1] if isinstance(i,str) else ''
                blind=[]
                if span_:
                    # 끝이 여럿인 제목(「大阪/JR難波~加茂」, 「宇部新川~小野田・長門本山」)은 적힌 역을 모두 본다. 역 이름으로 읽히지 않는 글은 건너뛰지 않고 알린다
                    read_=[y for q in re.sub('全線|間$','',span_).split('~') for y in ([q] if q in known else re.split('[/・,、]',q))]
                    ends=[y for y in read_ if y in known];blind=[y for y in read_ if y not in known]
                g=set([as_[w]] if isinstance(as_.get(w),str) else as_.get(w) or ()) or solve(w)
                used|={('as',w)} if w in as_ else set();used|={('why',w)} if why.get(w) else set()
                if [y for y in g if y not in lines and y not in mine]:R['K277b'].append((o,w,'as가 가리키는 노선·계통이 그 회사에 없음',sorted(g)));continue
                hit|={y for y in g if y in lines}
                if not hit&g and '・' in w:hit|={y for y in split(w) if y in lines}   # 두 노선을 이은 이름의 계통이면 그 두 노선도 목록에 있는 것이다
                if not g:
                    if not why.get(w):R['K277b'].append((o,w,'노선도 계통도 검색어도 아닌 항목인데 까닭이 없음',z.get('src')))
                elif ends:
                    on={n_ for y in g for e in (whole.get(y) or ran.get(y) or ()) for q in S.ends[e] for n_ in said_[S.st(q)]}
                    lost=[n_ for n_ in ends if N(n_) not in on]
                    if lost and not why.get(w):R['K277d'].append((o,w,'항목의 끝 역이 그 이름의 노선·계통 위에 없음',lost))
                if blind and not why.get(w):R['K277d'].append((o,w,'항목의 끝을 역 이름으로 읽지 못함',blind))
        for l in sorted(lines):
            if l in hit:continue
            if off.get(l):used.add(('off',l))
            elif not shut:R['K277c'].append((o,l,'회사의 목록에 없는 노선인데 까닭이 없음',lname[l]))
        for f,v in(('as',as_),('why',why),('off',off)):
            for w in v:
                if (f,w) not in used:R['K277a'].append((o,f+' '+w,'쓰이지 않는 행'))
    return R
TITLES=collections.OrderedDict([
 ('K260a','운행 계통 판의 정차역이 2곳 미만이거나 차례가 선로와 다름'),
 ('K260n','서로 거꾸로 도는 두 고리 계통이 두 방향(both)으로 적힘, 또는 정의와 DB의 방향이 다름'),
 ('K260b','운행 계통 판의 정차역이 판 기간의 어느 날 서지 않음(판을 나눌 것)'),
 ('K260c','운행 계통 판의 선로가 판 기간의 어느 날 열려 있지 않음(판을 나누거나 끝낼 것)'),
 ('K260d','운행 계통 판의 부분 사이에 틈이 있거나 같은 칸을 두 번 지남'),
 ('K260e','운행 계통 판의 처음·끝 역이 정차역 목록에 없음'),
 ('K260f','운행 계통 판이 한 방향 선로를 거스름'),
 ('K260g','모든 역에 서던 계통이 판 도중에 연 역에만 서지 않음'),
 ('K260h','고리 표시와 선로 모양이 다름'),
 ('K260j','이웃한 판에는 서는 역의 그날 자리(옮긴 역의 옛 자리·새 자리)가 판의 정차역 목록에 없음'),
 ('K260l','운행 계통 판의 역 자리가 판 기간에 없던 때가 있음(역이 옮겨진 날로 판을 나눌 것)'),
 ('K260i','운휴 구간을 지나는 판(운휴의 날과 까닭은 선로 기간이 가짐)'),
 ('K260m','판 기간 내내 하루도 전 구간을 다닐 수 없는 판'),
 ('K261a','같은 계통의 판이 겹침'),('K261b','같은 계통의 판 사이가 비었는데 까닭 없음'),('K261c','계통 기간이 판들의 기간과 다름'),
 ('K261d','선로 일부만 폐지된 날 계통이 끝남(남은 구간의 판이나 끝난 근거가 필요)'),
 ('K261e','확실한 날이 하루도 없는 끝난 판'),('K261f','확실한 날이 하루뿐인 끝난 판'),
 ('K261g','계통 판의 바깥 한계가 선로에서 셈한 값과 다름(시점만 아는 계통은 seen으로 적고 tools/service_limits.py가 채움)'),
 ('K261h','번호 계통의 시작을 선로가 열린 날로만 좁혔는데 그 앞의 경로를 모른다는 말이 없음'),('K261i','이어진 두 판의 경로와 정차역이 같음'),
 ('K262a','다니는 계통의 시작이 기준일 뒤'),('K262b','다니는 계통에 기준일에 열려 있지 않은 구간이 있음'),
 ('K262c','시작이 빈 계통이 기록 기준일 앞부터 다닌 근거가 없음(모르는 시작은 [..D]로)'),
 ('K263a','같은 때 선로와 정차역이 같은 계통이 둘'),('K263b','같은 운영사에 같은 때 이름이 같은 계통이 둘'),('K263c','이름·기호·제 색이 따로 없이 법적 노선 전체와 같은 계통'),
 ('K264a','같은 날 기호가 둘'),('K264b','기호 행의 기간이 도입 전·계통 기간 밖·기준일 뒤'),('K264d','기호 글자와 바탕이 구별되지 않음'),('K264e','계통 기호의 시작이 비어 있음'),
 ('K265a','운행 계통 이름 3개 언어·읽기 가운데 빈 것'),('K265b','운행 계통 이름의 양 끝이 판의 끝 역·역 이름에서 셈한 것과 다르거나 팩의 이름이 정의와 다름'),('K265c','세 언어 이름의 짝이 어긋남(한 언어만 같거나 다름)'),('K265d','운행 계통 이름·값에 확인 못 한 표시가 남음'),('K265e','운행 계통의 이름(지금·옛)이 쓰이던 날에 다니는 판이 없음(이름을 바꾼 뒤의 판이 빠짐)'),
 ('K265g','번호나 글자로 부르는 계통 이름의 한국어·영어 꼴이 규칙과 다름(docs/rules/service-name.md)'),
 ('K266a','운행 계통 값에 근거나 근거 수준이 없음'),('K266b','운행 계통 근거를 찾아갈 수 없음(URL도 책 이름도 없음)'),('K266c','판의 까닭 글과 값이 어긋남'),('K266d','판의 정확한 날에 근거가 없음'),
 ('K266g','판의 까닭 글에 적은 시작·끝이나 옮긴 글의 날이 판의 값과 다름'),('K266h','모른다고 적은 범위가 지금 값에 없음'),
 ('K266e','노선 기호 행의 근거 수준이 없음'),('K266f','노선 기호 근거를 찾아갈 수 없음'),
 ('K267','운행 계통 ID나 판이 잠금·정의와 다름'),
 ('K270a','구간 애칭(찾는 말)이 화면에 보일 수 있는 이름·글에 남음'),('K270b','구간 찾는 말의 이름 3개 언어·읽기·근거 가운데 빈 것'),('K270c','구간 찾는 말의 대상 노선이 정의와 다르거나 색인에 없음'),
 ('K272','운행 계통 색의 근거가 말뿐임(색 이름을 옮긴 값)'),
 ('K273a','다니는 운행 계통에 이름의 단계·근거(회사 목록의 종류·적힌 글자·본 날)가 없음(docs/rules/service-name.md)'),('K273b','운행 계통의 보이는 이름이 회사 목록에 적힌 글자와 다름'),('K273c','구간 항목(3단계)의 이름·이어 달림·둘째 항목·범위가 규칙과 다름'),('K273d','이웃 노선까지 가는 계통(2나)이 한 노선 안이거나 그 노선의 이름이 아님'),
 ('K273e','노선이나 다른 계통과 글자까지 같은 계통 이름'),('K273f','검색어로만 두는 말이 계통 이름으로도 보임'),('K273g','이어 적은 노선 이름(A・B線)이 한 항목이라는 기록이 없음'),('K273h','정식 노선 전 구간과 같은 이름 계통(노선의 별칭으로 둘 것)'),('K273i','애칭을 검색어로만 둔 노선에 2나를 물어본 결과(through)나 정식 이름의 계통이 없음'),
 ('K274','계통이 간 방면의 이어짐이 없음(노선의 끝 역에서 지나가는 노선으로 나간 쪽)'),
 ('K279','다니는 노면전차 계통에 제 색이 없음'),
 ('K277a','회사의 노선 목록 행이 없거나 비었거나 쓰이지 않음(data/overrides/operator_lists.json)'),('K277b','회사 목록의 항목이 노선·계통·검색어도 아니고 까닭도 없음'),('K277c','회사 목록에 없는 노선인데 까닭이 없음'),('K277d','회사 목록의 항목이 그 이름의 노선·계통보다 멀리 감'),
 ('K278','번호 계통의 도시에서 열린 선로를 어느 계통의 판도 덮지 않음(기준선 tools/dev/audit_warn_baseline.json이 행으로 견줌)'),
 ('K276','노선 전체의 기호 행이 근거 없이 가지까지 덮음(가지의 구간 행이나 같은 기호라는 근거가 필요)'),
 ('K268a','문서 판의 고친 날을 모름(data/overrides/source_revisions.json)'),('K268b','문서를 고친 날을 확실한 날로 씀'),('K268c','기준일 뒤의 날을 씀'),
])
WARN={'K265d','K278'};INFO={'K260i'}
def run(m,n,OVR,as_of,lock):
    """(열쇠, 제목, 단계, 남은 행) 목록. 예외를 뺀 뒤이고, 쓰이지 않은 예외는 K269다"""
    S=Services(m,n,OVR('services.json'),OVR('line_mark.json')['rows'],OVR('moved.json'),as_of)
    revs=OVR('source_revisions.json')['rows'];ok=OVR('service_audit_ok.json')['rows']
    R=checks(S,revs,lock);R.update(sections(m,n,OVR('service_aliases.json')));R.update(naming(S,OVR('service_aliases.json')));R.update(directions(S));R.update(one_ways(S));R.update(colourless(S));R.update(uncovered(S));R.update(listed(S,OVR('operator_lists.json')['rows'],OVR('service_aliases.json')));used=set();out=[]
    allow={(x['check'],x['id'],str(x.get('key',''))):k for k,x in enumerate(ok)}
    bad=[(x.get('id'),x.get('check'),'까닭 없음') for x in ok if not str(x.get('why') or '').strip()]
    for k,t in TITLES.items():
        rows=[]
        for r in R.get(k,[]):
            h=allow.get((k,r[0],str(r[1])))
            if h is None:rows.append(r)
            else:used.add(h)
        out.append((k,t,'warn' if k in WARN else 'info' if k in INFO else 'err',rows))
    # 예외의 까닭이 드는 주소는 그 계통의 자료로도 적혀 있어야 한다. 다른 계통의 쪽을 잘못 든 것을 막는다
    own={x['id']:json.dumps(x,ensure_ascii=False) for x in S.src}
    bad+=[(x['id'],x['check'],x.get('key',''),'까닭의 주소가 그 계통의 자료에 없음',u) for x in ok if x['id'] in own for u in re.findall(r'https?://[^\s,」）]+',x.get('why') or '') if u not in own[x['id']]]
    bad+=[(x['id'],x['check'],x.get('key',''),'걸리지 않는 예외') for k,x in enumerate(ok) if k not in used]
    out.append(('K269','운행 계통 감사 예외 행이 쓰이지 않거나 까닭이 없음(service_audit_ok.json)','err',bad))
    return out
if __name__=='__main__':
    from common import open_ro
    from lib import AS_OF
    B=sys.argv[1] if len(sys.argv)>1 else os.path.join(ROOT,'build')
    def OVR(f):
        p=os.path.join(ROOT,'data','overrides',f)
        return json.load(open(p,encoding='utf-8')) if os.path.exists(p) else {'rows':[]} if 'ok' in f else {'rows':{}}
    lock=json.load(open(os.path.join(ROOT,'data','ids.lock'),encoding='utf-8'))['ids']['service']
    lim=int(os.environ.get('ROWS','6'))
    for k,t,l,rows in run(open_ro(os.path.join(B,'master.sqlite')),open_ro(os.path.join(B,'names.sqlite')),OVR,AS_OF,lock):
        print(k,len(rows),l,t)
        for r in rows[:lim]:print('   ',r)
