# -*- coding: utf-8 -*-
# 컴파일한 master DB와 색 사실(data/overrides/color_facts.json·company_colors.json)에서 노선 색 결과 표를 셈한다. 규칙은 docs/rules/line-colour.md, 판정은 tools/color_rule.py.
# 컴파일(tools/compile/c5_color.py)이 이 결과를 쓰고, 감사 K280이 같은 함수로 다시 셈해 맞춘다. 여기에도 노선 ID나 색 값은 없다
import bisect,collections
from color_rule import Place,Rule,every_stop,FAR
from lib import lohi
from service_ends import bare
START='0000-01-01'
class Called:
    """노선과 운행 계통의 일본어 이름. rows: (종류, ID, 글, 시작, 끝). 기간 없는 행은 기간 있는 행이 덮지 않는 날의 이름이다.
    종류 official은 회사 이름을 앞에 붙여 보이는 노선(名鉄犬山線)의 정식 이름(犬山線)이고, 날짜와 상관없이 그 노선의 이름이다"""
    def __init__(self,rows=()):
        self.of=collections.defaultdict(list);self.having=collections.defaultdict(set);self.official=collections.defaultdict(set)
        for kind,i,text,f,t in rows:
            if kind=='official':self.having[text].add(('line',i));self.official[i].add(text);continue
            text=bare('ja',text) if kind=='service' else text;self.having[text].add((kind,i))
            self.of[kind,i].append((bool(f or t),(lohi(f)[0] if f else None) or START,(lohi(t)[1] if t else None) or FAR,text))
    def on(self,kind,i,day):return next((x for d,a,b,x in sorted(self.of[kind,i],reverse=True) if not d or a<=day<b),None)
    def bears(self,kind,i,text,day):return self.on(kind,i,day)==text or kind=='line' and text in self.official[i]
    def days(self,kind,i):return {d for x in self.of[kind,i] for d in x[1:3]}
    def texts(self,kind,i):return {x[3] for x in self.of[kind,i]}
class Net:
    """색을 셈하는 데 쓰는 선로·계통·운행 계통. 숨은 화물선은 앱에 없어 뺀다"""
    def __init__(self,db):
        q=db.execute
        self.line=dict(q("select r.id,r.line_id from route r join line l on l.id=r.line_id where l.rule_class is not 'hidden'"))
        self.tram={l for l,t in q('select id,type from line') if t=='tram'}
        self.at=collections.defaultdict(lambda:collections.defaultdict(list));self.node=collections.defaultdict(dict);self.stops=collections.defaultdict(lambda:collections.defaultdict(list))
        for r,s,n,on,lo,hi in q('select route_id,seq,node_id,is_stop,valid_from_lo,valid_to_hi from route_stop'):
            if s not in self.at[r][n]:self.at[r][n].append(s)
            self.node[r][s]=n
            if on:self.stops[r][s].append((n,lo,hi))
        self.edge=collections.defaultdict(dict)
        for r,s,e,x,y in q('select r.route_id,r.seq,r.edge_id,e.from_node,e.to_node from route_edge r join edge e on e.id=r.edge_id order by 1,2'):
            # 자리 i는 정차 i와 i+1 사이다. 칸의 순번은 정차 순번과 어긋날 수 있어(옮기기 전 선로·끼워진 옛 역) 양 끝 역으로 자리를 찾고, 여러 역을 건너뛴 칸은 그 사이 모든 자리에 든다.
            # 그래서 한 자리에 때가 다른 칸이 여럿일 수 있다
            if r not in self.line:continue
            p=(s,s+1) if {self.node[r].get(s),self.node[r].get(s+1)}=={x,y} else self.span(r,x,y)
            for i in range(*(p or (0,0))):self.edge[r].setdefault(i,[]).append(e)
        self.life=collections.defaultdict(list)
        for e,lo,hi,st in q('select edge_id,valid_from_lo,valid_to_hi,status from edge_life'):
            if st not in('closed','abolished'):self.life[e].append((lo,hi))
        self.ops=collections.defaultdict(list)
        for e,l,o,lo,hi in q('select edge_id,line_id,operator_id,valid_from_lo,valid_to_hi from edge_attr where operator_id is not null'):self.ops[e,l].append((lo,hi,o))
        self.editions=collections.defaultdict(list);parts=collections.defaultdict(list);self.halts=collections.defaultdict(set)
        for s,e,r,a,b in q('select service_id,edition,route_id,from_node,to_node from service_part order by 1,2,seq'):parts[s,e].append((r,a,b))
        for s,e,n in q('select service_id,edition,node_id from service_stop'):self.halts[s,e].add(n)
        self.over=collections.defaultdict(list)   # 계통 → (시작, 끝, 운행 계통, 판, 첫 칸, 끝 칸+1)
        self.every={}
        for s,e,lo,hi,every in q('select service_id,edition,valid_from_lo,valid_to_hi,all_stops from service_edition'):
            self.editions[s].append((lo,hi,e));self.every[s,e]=every
            for r,a,b in parts[s,e]:
                p=(min(self.edge[r]),max(self.edge[r])+1) if a==b and self.edge.get(r) else self.span(r,a,b)
                if p:self.over[r].append((lo,hi,s,e)+p)
    def within(self,s,f,t):
        """운행 계통 s의 색이나 기호의 기간 글 (f, t)를 계통이 다닌 때(첫 판의 시작 ~ 마지막 판의 끝)로 자른 것. 겹치지 않으면 None.
        시작을 모르는 줄(None)은 그대로 둔다: 계통이 시작한 때부터라는 뜻이다"""
        v=self.editions.get(s)
        if not v:return None
        first,last=min(x[0] for x in v),max(x[1] for x in v)
        if f is not None and lohi(f)[0]>=last or ends(t)<=first:return None
        return (first if f is not None and lohi(f)[0]<first else f),(last if (lohi(t)[1] or FAR)>last else t)
    def span(self,r,a,b):
        """두 노드 사이의 칸 (첫 칸, 끝 칸+1). 한 노드가 여러 번 서는 고리는 가장 짧은 쪽"""
        best=None
        for x in self.at[r].get(a,()) if r in self.at else ():
            for y in self.at[r].get(b,()):
                lo,hi=min(x,y),max(x,y)
                if best is None or hi-lo<best[1]-best[0]:best=(lo,hi)
        return best if best and best[0]<best[1] else None
    def owned(self,r,i):
        """그 칸이 살아 있고 이 노선에 속한 때와 그때의 회사 [(시작, 끝, 회사)]"""
        out=[]
        for e in self.edge[r][i]:
            for lo,hi in self.life[e]:
                for a,b,o in self.ops.get((e,self.line[r]),()):
                    if max(lo,a)<min(hi,b):out.append((max(lo,a),min(hi,b),o))
        return sorted(out)
    def last_operator(self,r,i):
        v=[x for e in self.edge[r][i] for x in self.ops.get((e,self.line[r]),())]
        return max(v,key=lambda z:z[1])[2] if v else None
    def stations(self,r,a,b,day):return [n for q in range(a,b+1) for n,lo,hi in self.stops[r].get(q,()) if lo<=day<hi]
    def stops_at(self,s,e,nodes):
        """그 판이 nodes 모두에 서는가. 정차 자료가 없는 판은 모름(None)"""
        if self.every[s,e]:return True
        h=self.halts.get((s,e));return None if not h else all(n in h for n in nodes)
def _merge(parts):
    """시간 순 (시작, 끝, 값) → 같은 값이 이어지는 것을 합친 것"""
    out=[]
    for a,b,v in parts:
        if out and out[-1][2]==v:out[-1][1]=b
        else:out.append([a,b,v])
    return out
def _full(parts):
    """빈 때를 메운다: 앞은 처음부터, 뒤는 끝까지, 사이는 앞의 값이 이어진 것으로. 노선이 없던 날을 물어도 가장 가까운 색이 나온다"""
    return [(START if k==0 else p[0],FAR if k+1==len(parts) else parts[k+1][0],p[2]) for k,p in enumerate(parts)]
def ends(t):return FAR if t in(None,'ongoing') else lohi(t)[0]
class Hues:
    """이름에서 색을 받을 때 보는 것: 칸의 노선 색과 다른 계통의 제 색. 값은 (색, 갈래, 시작을 아는가, 자료 열쇠)"""
    def __init__(self,table):self.rule=table.rule;self.of=table.cells;self.own=set(self.rule.services);self.full={}
    def cell(self,k,day):
        if k not in self.full:self.full[k]=_full(self.of[k])
        return next(p[2] for p in self.full[k] if p[0]<=day<p[1])
    def cells(self,v):return v
    def cuts(self,cells):return set()
    def days(self,service):return {d for q in self.rule.services[service] for d in(q.lo,q.hi) if d}
    def service(self,service,day):
        v=self.rule.of_service(service,day)
        return [] if not v else [(v[0],'tied',1,('fact',-1))] if v[0]=='tied' else [(v[0],'line',int(v[1].lo is not None),('fact',v[1].id))]
    def needed(self,v,here,day):return any(self.cell(q,day)[0]!=v[0] for q in here)      # 달리는 구간의 색이 이미 모두 그 색이면 줄이 없다
class Marks:
    """이름에서 기호를 받을 때 보는 것: 노선의 기호 줄과 다른 계통의 기호 줄. 값은 ((기호, 꼴, 그림), 갈래, 1, 줄 번호). 기호가 없는 칸의 갈래는 none이다"""
    def __init__(self,net,lines,services):
        self.net=net;self.rows=list(lines)+list(services);self.line=collections.defaultdict(list);self.svc=collections.defaultdict(list)
        for i,x in enumerate(self.rows):
            span=net.span(x[1],x[2],x[3]) if x[1] else None
            (self.line if i<len(lines) else self.svc)[x[0]].append((lohi(x[4])[0] if x[4] else START,ends(x[5]),x[1],span,i))
        self.own=set(self.svc)
    # 글자 없는 그림 기호(신칸센)도 기호다. 글자만 보면 그림만 있는 노선의 이름이 기호를 말하지 않는다
    def _value(self,i):x=self.rows[i];return (tuple(x[6:9]),'line' if x[6] or x[8] else 'none',1,i)
    def cell(self,k,day):
        v=[(q[2] is not None,q[4]) for q in self.line[self.net.line[k[0]]] if q[0]<=day<q[1] and (q[2] is None or q[2]==k[0] and q[3] and q[3][0]<=k[1]<q[3][1])]
        return self._value(max(v)[1]) if v else ((None,)*3,'none',1,-1)
    def cells(self,v):return [] if all(x[1]=='none' for x in v) else v      # 기호가 한 칸에도 없으면 이 노선은 그 이름의 기호를 말하지 않는다
    def cuts(self,cells):return {d for l in {self.net.line[r] for r,_ in cells} for q in self.line[l] for d in q[:2]}
    def days(self,service):return {d for q in self.svc[service] for d in q[:2]}
    def service(self,service,day):
        v=[q for q in self.svc[service] if q[0]<=day<q[1]]
        return [self._value(q[4]) for q in v]+([((None,)*3,'none',1,-1)] if v and all(q[2] for q in v) else [])
    def needed(self,v,here,day):return True
def unsearched(net,grey,facts,company,day):
    """색을 아직 찾아보지 않은 곳: (day에 다니는 노선, 끝난 노선, 회색 구간을 운영했는데 회사 색을 찾아보지 않은 회사).
    찾아본 노선은 사실 표에 줄이 있다(못 찾았으면 not_found). grey: 회색 결과 줄 (계통, 첫 노드, 끝 노드, 시작, 끝)"""
    live=collections.defaultdict(bool)
    for r,cells in net.edge.items():
        for i in cells:
            for a,b,_ in net.owned(r,i):live[net.line[r]]|=a<=day<b
    said={x.get('line') for x in facts['rows']};known={x['operator'] for k in('rows','not_found') for x in company[k]};ops=set()
    for r,a,b,lo,hi in grey:
        for i in range(*net.span(r,a,b)):
            if i in net.edge[r]:ops|={o for f,t,o in net.owned(r,i) if max(f,lo)<min(t,hi)}
    return sorted(l for l,v in live.items() if v and l not in said),sorted(l for l,v in live.items() if not v and l not in said),sorted(ops-known)
class Table:
    """결과. hues: (노선, 계통, 첫 노드, 끝 노드, 시작, 끝, 색, 갈래, 시작을 아는가, 자료), services: (계통, 시작, 끝, 색, 시작을 아는가, 자료), own: (노선, 시작, 끝, 색).
    missing 자리를 못 찾은 줄, tied 같은 자리에 색이 둘 남은 것, cells (계통, 칸) → [(시작, 끝, 색, 갈래, 자료 열쇠)] (살아 있는 때만)"""
    def __init__(self,net,facts,company,floor,skip=lambda src:False,called=()):
        """called: 노선과 운행 계통의 이름 행(Called). floor: 기록 기준일. 앱은 그 앞의 날을 받지 않으므로 그날부터만 셈한다. skip(자료 글): 꺼진 출처의 줄은 읽지 않는다"""
        self.floor=floor;rows=[x for x in facts['rows'] if not skip(x['src'])];self.net=net;self.rows=rows;self.called=Called(called);self.company=company['rows']
        self.rule=Rule(rows,facts['names'],self.company,Place(lambda r,a,b:net.span(r,a,b) if r in net.line else None,lambda r:list(net.edge[r]),net.last_operator),lohi)
        self.missing=[(k,(rows if k=='fact' else facts['names'])[i]) for k,i in self.rule.missing];self.tied=[];self.cells={}
        for r in sorted(net.edge):self._route(r)
        self.hues=self._rows();self.services=self._services();self.own=self._own()
    def source(self,key):
        kind,i=key
        return (self.company if kind=='company' else self.rows)[i]['src'] if i is not None else '제 색도 회사 색도 자료를 찾지 못함'
    def _route(self,r):
        net=self.net;rule=self.rule;line=net.line[r];owned={i:v for i in net.edge[r] if (v:=net.owned(r,i))}
        if not owned:return
        own_days=[START]+sorted(d for d in rule.dates(line) if d>START);cache={}
        days=set(own_days)|{d for v in owned.values() for a,b,_ in v for d in(a,b)}|{d for o in {o for v in owned.values() for *_,o in v} for a,b,*_ in rule.company.get(o,()) for d in(a or START,b)}
        over=[] if line in net.tram else net.over.get(r,[])
        days|={d for x in over for d in x[:2]}
        if over:days|={d for v in net.stops[r].values() for _,a,b in v for d in(a,b)}
        days=sorted({max(d,self.floor) for d in days if d<FAR});out={i:[] for i in owned}
        for k,day in enumerate(days):
            end=days[k+1] if k+1<len(days) else FAR;res={};gaps=[]
            for i,v in owned.items():
                op=next((o for a,b,o in v if a<=day<b),None)
                if op is None:continue
                c=(i,bisect.bisect_right(own_days,day))
                if c not in cache:
                    cache[c]=rule.own(line,r,i,day)
                    if cache[c][1]=='tied':self.tied.append((line,r,net.node[r].get(i),net.node[r].get(i+1),day)+tuple(cache[c][2]))
                h,kind,q=cache[c];res[i]=(h,kind,q,op)
                if not h:gaps.append(i)
            if gaps and over:
                live=[x for x in over if x[0]<=day<x[1]];ed={x[2]:x[3] for x in live}
                for i,q in every_stop(gaps,lambda i:{x[2] for x in live if x[4]<=i<x[5]},lambda s,i:rule.on_line(s,line,r,i,day),lambda a,b:net.stations(r,a,b,day),lambda s,n:net.stops_at(s,ed[s],n)).items():
                    res[i]=(q.color,'single_service',q,res[i][3])
            for i,(h,kind,q,op) in res.items():
                c=rule.of_company(op,day)
                if h and not(kind=='article' and c and c[0]==h):v=(h,kind,int(q.lo is not None),('fact',q.id))
                elif c:v=(c[0],'company',int(bool(c[2])),('company',c[1]))
                else:v=(None,'none',1,('none',None))
                out[i].append((day,end,v))
        for i,v in out.items():
            if v:self.cells[r,i]=_merge(v)
            else:
                # 기록 기준일 앞에 끝난 칸도 한 줄은 있어야 한다: 마지막으로 살아 있던 때의 색
                day,_,op=owned[i][-1];h,kind,q=rule.own(line,r,i,day);c=rule.of_company(op,day)
                self.cells[r,i]=[[day,FAR,(h,kind,int(q.lo is not None),('fact',q.id)) if h else (c[0],'company',int(bool(c[2])),('company',c[1])) if c else (None,'none',1,('none',None))]]
    def _rows(self):
        """이웃한 칸을 합친다. 줄마다 구간과 기간이 있고, 한 칸의 한 날에는 줄이 정확히 하나다"""
        net=self.net;out=[];by=collections.defaultdict(dict)
        for (r,i),v in self.cells.items():by[r][i]=_full(v)
        for r,cells in by.items():
            # 같은 기간·같은 값이 이웃한 칸에 이어지면 한 줄
            open_={}
            for i in sorted(cells):
                now={}
                for p in cells[i]:
                    now[p]=open_[p] if p in open_ and open_[p][1]==i else [i,i+1]
                    now[p][1]=i+1
                for p,s in open_.items():
                    if p not in now or now[p] is not s:out.append((r,s,p))
                open_=now
            out+=[(r,s,p) for p,s in open_.items()]
        o=[]
        for r,(a,b),(f,t,(h,kind,known,key)) in out:
            # 고리에서 두 노드로 이 칸들을 되찾을 수 없으면(가장 짧은 쪽이 다른 쪽) 반으로 나눈다
            for x,y in self._sayable(r,a,b):o.append((net.line[r],r,net.node[r][x],net.node[r][y],None if f==START else f,'ongoing' if t==FAR else t,h,kind,known,self.source(key)))
        return sorted(o,key=lambda x:(x[0],x[1],net.at[x[1]][x[2]][0],x[4] or ''))
    def unruled(self):
        """되읽었을 때 노선에 속한 칸의 어느 날에 줄이 없거나 둘인 곳. 색이 둘 남았는데 뒤 단계도 정하지 못한 곳"""
        net=self.net;got=collections.defaultdict(list);bad=[]
        for _,r,x,y,f,t,*_ in self.hues:
            for i in range(*net.span(r,x,y)):got[r,i].append((f or START,FAR if t=='ongoing' else t))
        for (r,i) in self.cells:
            v=sorted(got.get((r,i),()))
            if not v or v[0][0]!=START or v[-1][1]!=FAR or any(p[1]!=q[0] for p,q in zip(v,v[1:])):bad.append((net.line[r],r,net.node[r][i],net.node[r][i+1],'기간이 비거나 겹침'))
        for l,r,a,b,day,*c in self.tied:
            kind='tied' if r is None else next((v[2][1] for v in self.cells[r,net.span(r,a,b)[0]] if v[0]<=day<v[1]),None)
            if kind in('none','company','tied'):bad.append((l,r,a,b,day,'같은 자리에 색이 둘 남음',c))
        return bad
    def past_symbol(self,marks):
        """목록이나 문서의 색이 회사 자료의 기호 색을 이긴 곳. marks: (노선, 계통, 첫 노드, 끝 노드, 시작, 끝, 회사, 색 또는 None, 회사 자료인가)
        기호의 색은 회사 자료에서 왔고, 무채색이 아니고, 그 회사의 기호 있는 노선 모두가 같이 쓰는 색이 아닐 때 노선의 제 색이다.
        여러 노선이 같이 쓰는 색이라고 적은 회사 자료 줄(shared)이 있으면 그 색은 묻지 않는다"""
        by=collections.defaultdict(lambda:collections.defaultdict(set));out=collections.defaultdict(list)
        for l,_,_,_,_,_,o,h,_ in marks:by[o][h].add(l)
        cells=collections.defaultdict(list)
        for (q,i),v in self.cells.items():cells[self.net.line[q]].append((q,i,v))
        shared={(x.get('line'),x['color'][1:]) for x in self.rows if x['about']=='shared' and x.get('who')=='operator' and x.get('color')}
        for l,r,a,b,lo,hi,o,h,own in marks:
            every=set().union(*by[o].values())
            if not own or not h or len(every)>1 and by[o][h]==every or (l,h) in shared:continue
            for q,i,v in cells[l]:
                if r and q!=r or a and not((s:=self.net.span(r,a,b)) and s[0]<=i<s[1]):continue
                for f,t,(c,_,_,(kind,k)) in v:
                    if kind!='fact' or c==h or self.rows[k]['who']=='operator':continue
                    # 목록이 적은 옛 색이 끝난 때가 한 해로만 알려지면 그해 첫날까지만 본다
                    end=min(t,hi,lohi(self.rows[k]['valid_to'])[0] if self.rows[k].get('valid_to') else FAR)
                    if max(f,lo)<end:out[l,h,c,self.rows[k]['who']].append((max(f,lo),end))
        return [k+(min(v)[0],max(e for _,e in v)) for k,v in sorted(out.items())]
    def _sayable(self,r,a,b):
        if self.net.span(r,self.net.node[r][a],self.net.node[r][b])==(a,b) or b-a==1:return [(a,b)]
        m=(a+b)//2;return self._sayable(r,a,m)+self._sayable(r,m,b)
    def _periods(self,facts,pick):
        days=[START]+sorted({d for q in facts for d in(q.lo,q.hi) if d and self.floor<d<FAR})
        return _merge([(d,days[k+1] if k+1<len(days) else FAR,pick(max(d,self.floor))) for k,d in enumerate(days)])
    def _services(self):
        o=[]
        for s in sorted(self.rule.services):
            for a,b,v in self._periods(self.rule.services[s],lambda d:self.rule.of_service(s,d)):
                if v is None:continue
                if v[0]=='tied':self.tied.append((s,None,None,None,a)+tuple(v[1]));continue
                o.append((s,None if a==START else a,'ongoing' if b==FAR else b,v[0],int(v[1].lo is not None),self.rows[v[1].id]['src']))
        hues=Hues(self)
        for s in sorted(set(self.net.editions)-hues.own):
            # 자료 줄이 달라도 글이 같으면 한 줄로 잇는다
            for a,b,v in _merge([(a,b,(h,known,f'이름 「{t}」의 제 색: '+self.source(key))) for a,b,t,(h,_,known,key) in self._by_name(s,hues)]):
                o.append((s,None if a==self.floor else a,'ongoing' if b==FAR else b)+v)
        # 계통이 다니지 않은 때의 색은 적지 않는다
        return sorted((x[:1]+p+x[3:] for x in o if (p:=self.net.within(*x[:3]))),key=lambda x:(x[0],x[1] or ''))
    def marks_by_name(self,lines,services):
        """기호 줄이 없는 계통이 제 이름에서 받는 기호. 색과 같은 규칙이다. lines·services: (대상, 계통, 첫 노드, 끝 노드, 시작, 끝, 기호, 꼴, 그림) →
        [(운행 계통, 시작, 끝, 기호, 꼴, 그림, 이름, 받은 줄)]. 시작과 끝은 받은 줄에 적힌 글 그대로다"""
        look=Marks(self.net,lines,services);o=[]
        for s in sorted(set(self.net.editions)-look.own):
            for a,b,t,(v,_,_,key) in self._by_name(s,look):
                x=look.rows[key];p=self.net.within(s,None if a==self.floor else x[4] if lohi(x[4])[0]==a else a,x[5] if ends(x[5])==b else 'ongoing' if b==FAR else b)
                if p:o.append((s,)+p+v+(t,x))      # 계통이 다니기 전이나 끝난 뒤의 기호는 없다
        return o
    def _by_name(self,s,look):
        """제 줄이 없는 계통이 제 이름(양 끝의 괄호를 뺀 것)의 색이나 기호를 쓰는 때(Rule.of_name) → [(시작, 끝, 이름, 값)]. 그 이름의 노선·구간·계통은
        이 계통이 실제로 그 위를 달리는 것만 본다: 이름만 같은 다른 회사의 것이 넘어오지 않는다. look: 색(Hues) 또는 기호(Marks)"""
        net=self.net;called=self.called;eds=sorted(net.editions[s]);cells=collections.defaultdict(set)
        for r,v in net.over.items():
            for _,_,x,e,a,b in v:
                if x==s:cells[e]|={(r,i) for i in range(a,b) if (r,i) in self.cells}
        run=set().union(*cells.values());near={net.line[r] for r,_ in run};of=collections.defaultdict(set)
        for k in self.cells:
            if net.line[k[0]] in near:of[net.line[k[0]]].add(k)
        lenders=[];days={START}|{d for x in eds for d in x[:2]}|called.days('service',s)
        for t in called.texts('service',s):
            for kind,i in called.having[t]:
                if kind=='line' and i in near:lenders.append((t,kind,i));days|=called.days(kind,i)
                elif kind=='service' and i in look.own:lenders.append((t,kind,i));days|=called.days(kind,i)|look.days(i)|{d for x in net.editions[i] for d in x[:2]}
            for (l,name),v in self.rule.names.items():
                if name==t and l in near:
                    for x in v:lenders.append((t,'stretch_name',x));days|=set(x[3:])
        if not lenders:return []
        every=run.union(*(of[l] for l in near));days|={d for k in every for p in self.cells[k] for d in p[:2]}|look.cuts(every)
        def alive(v,day):return [k for k in v if any(p[0]<=day<p[1] for p in self.cells[k])] or v
        days=sorted(d for d in {max(d,self.floor) for d in days} if d<FAR);out=[]
        for k,day in enumerate(days):
            e=next((x[2] for x in eds if x[0]<=day<x[1]),None)
            if e is None:e=max((x for x in eds if x[0]<=day),default=eds[0])[2]
            here=cells[e];t=called.on('service',s,day);shown=[]
            for name,kind,x in lenders:
                if name!=t:continue
                if kind=='service':
                    if called.bears(kind,x,t,day) and any(lo<=day<hi and (r,i) in here for r,v in net.over.items() for lo,hi,o,_,a,b in v if o==x for i in range(a,b)):shown+=look.service(x,day)
                    continue
                if kind=='line':v=of[x] if called.bears(kind,x,t,day) else ()
                else:v={(x[0],i) for i in range(x[1],x[2]) if (x[0],i) in self.cells} if x[3]<=day<x[4] else ()
                if here&set(v):shown+=look.cells([look.cell(q,day) for q in alive(v,day)])
            v=self.rule.of_name(sorted(set(shown),key=str))
            out.append((day,days[k+1] if k+1<len(days) else FAR,(t,v) if v and look.needed(v,here,day) else None))
        return [(a,b)+v for a,b,v in _merge(out) if v]
    def _own(self):
        """노선 전체에 준 제 색. 색이 여럿인 노선의 작은 칩이 쓴다. 색이 하나인 노선에는 줄이 없다"""
        many=collections.defaultdict(set);o=[]
        for (r,_),v in self.cells.items():many[self.net.line[r]]|={x[2][0] for x in v}
        for l in sorted(l for l,c in many.items() if len(c)>1):
            o+=[(l,None if a==START else a,'ongoing' if b==FAR else b,c) for a,b,c in self._periods([q for q in self.rule.facts.get(l,()) if q.about=='line'],lambda d:self.rule.whole(l,d)) if c]
        return o
