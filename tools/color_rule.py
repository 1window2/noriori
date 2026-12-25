# -*- coding: utf-8 -*-
# 노선 색을 셈하는 규칙 하나. 뜻과 까닭은 docs/rules/line-colour.md에만 적는다. 이 파일은 표를 읽거나 쓰지 않는 순수 함수이고,
# 노선 이름, ID, 색 값이 하나도 없다(감사 K280e가 본다). 부르는 곳: tools/color_table.py(컴파일 c5_color와 감사 K280이 그 함수를 쓴다)
#   칸: 한 계통(route)의 이웃한 두 순번 i–i+1. 색은 칸과 날짜마다 정한다
import collections
from colors import CONFIDENCE
RANK={'operator':0,'list':1}                     # 말한 이의 차례. 그 밖(문서, 사진)은 맨 뒤
SCOPE={'stretch':0,'stretch_name':1,'line_name':1,'line':2}
OWN=('line','pinned')                            # 다른 노선 위까지 가져갈 수 있는 제 색(1·2단계). 문서의 색 칸은 그 노선 안에서만 쓴다
NONE='none'                                      # 회사가 이 자리에 색을 주지 않음
FAR='9999-12-31'
Fact=collections.namedtuple('Fact','id about who rank confidence color line route lo hi first last service name doc edge op alone')
def silent(x):
    """아무것도 말하지 않는 줄: 지도 구역 밖이거나, 다른 노선에도 색을 주지 않는 지도의 회색"""
    return x['about']=='not_found' or x.get('inside_map') is False or x['about']=='uncoloured' and not x.get('map_colors_others')
def shown(v):
    """노선 하나만 그린 그림의 색(alone)은, 같은 자리에 다른 노선까지 칠한 자료나 기호, 역 안내의 색이 있으면 쓰지 않는다"""
    return [q for q in v if not q.alone] or v
class Place:
    """규칙이 묻는 것만 모은 자리 정보. span(계통, 노드, 노드) → (첫 칸, 끝 칸+1) 또는 None, cells(계통) → 칸의 목록, last_operator(계통, 칸)"""
    def __init__(self,span,cells,last_operator):self.span=span;self.cells=cells;self.last_operator=last_operator
class Rule:
    def __init__(self,facts,names,company,place,bounds):
        """facts·names·company: 보정 파일의 행. bounds(글) → (시작 하한, 끝 상한) 날짜. 자리를 찾지 못한 줄은 missing에 남는다"""
        self.missing=[];self.place=place;self.named_from={}
        self.facts=collections.defaultdict(list);self.services=collections.defaultdict(list);self.names=collections.defaultdict(list)
        at=lambda t,k:bounds(t)[k] if t else None
        for i,x in enumerate(facts):
            if silent(x) or x['about']=='shared':continue
            first=last=None
            if x.get('route'):
                s=place.span(x['route'],x['from'],x['to']) if x.get('from') else (0,10**9)
                if not s:self.missing.append(('fact',i));continue
                first,last=s
            f=Fact(i,x['about'],x['who'],RANK.get(x['who'],2),x.get('confidence'),(x.get('color') or '').lstrip('#').upper() or None,x.get('line'),x.get('route'),
                   at(x.get('valid_from'),0),at(x.get('valid_to'),1),first,last,x.get('service'),x.get('name'),x.get('doc_date') or '',bool(x.get('past_map_edge')),None,x.get('map_colors_others') is False)
            if f.line:self.facts[f.line].append(f)
            if f.service and f.color and f.about!='pinned':self.services[f.service].append(f)
        for i,x in enumerate(names):
            if x.get('use') is False:continue
            s=place.span(x['route'],x['from'],x['to'])
            if not s:self.missing.append(('name',i));continue
            n=(x['route'],s[0],s[1],at(x.get('valid_from'),0) or '',at(x.get('valid_to'),1) or FAR);self.names[x['line'],x['name']].append(n)
            # 이 이름이 어디서든 처음 쓰인 날. 표의 구간보다 먼저 다른 구간에 있었으면 name_from에 적는다
            self.named_from[x['name']]=min(self.named_from.get(x['name'],FAR),n[3],x.get('name_from') or FAR)
        for v in self.facts.values():self._past_edge(v)
        # 회사 색: 노선이 다니던 때 쓰이지 않았다고 확인된 색은 쓰지 않는다
        self.company=collections.defaultdict(list)
        for i,x in enumerate(company):
            if x.get('in_use')!='not_shown':self.company[x['operator']].append((at(x.get('valid_from'),0) or '',at(x.get('valid_to'),1) or FAR,x['color'].lstrip('#').upper(),i))
    def _past_edge(self,v):
        """지도 끝은 색이 바뀌는 곳이 아니다. 끝을 넘어 이어진다고 그린 색은, 한 색이라고 적은 다른 자료의 범위까지 같은 회사 구간 안에서 이어진다"""
        for q in list(v):
            if q.about!='stretch' or q.rank or q.confidence!='high' or not q.edge:continue
            for w in v:
                if w is q or w.about not in('stretch','line') or w.confidence=='low' or w.op is not None or w.route and w.route!=q.route:continue
                a,b=(w.first,w.last) if w.route else (0,max(self.place.cells(q.route))+1)
                if a<=q.first and q.last<=b and (a<q.first or q.last<b):v.append(q._replace(first=a,last=b,op=self.place.last_operator(q.route,q.first)));break
    def dates(self,line):
        """이 노선의 사실과 구간 이름 때문에 색이 바뀔 수 있는 날"""
        d={x for q in self.facts.get(line,()) for x in(q.lo,q.hi) if x}
        for (l,name),v in self.names.items():
            if l==line:d|={x for n in v for x in n[3:] if x and x!=FAR}|{self.named_from[name]}
        return d-{''}
    def _here(self,q,route,i):
        if q.route and not(q.route==route and q.first<=i<q.last):return False
        return q.op is None or self.place.last_operator(route,i)==q.op
    def _named(self,q,route,i,day):
        """구간의 공식 이름에 준 색. 이름을 쓰는 날은 그날 그 이름의 구간이다. 이름이 어디에도 없던 때는 뒤에 그 이름이 된 구간이고(이름의 시작은 색의 시작이 아님),
        다른 구간에만 있던 때와 없어진 뒤는 아니다"""
        v=[n for n in self.names.get((q.line,q.name),()) if n[0]==route and n[1]<=i<n[2]]
        return any(n[3]<=day<n[4] for n in v) or bool(q.route and v) and day<self.named_from[q.name]
    def own(self,line,route,i,day):
        """그 칸의 제 색(1~3단계) → (색 또는 None, 갈래, 사실 줄 또는 None). 갈래: pinned·line·article, 없으면 uncoloured(회사가 색을 주지 않음)·tied(색이 둘 남음, 세 번째가 그 색들)·None"""
        groups=collections.defaultdict(dict);better=False;cells=[];facts=self.facts.get(line,())
        on=lambda q:(q.hi is None or day<q.hi) and (q.lo is None or q.lo<=day)
        # 그 자리의 옛 색이 언제까지였는지 적혀 있으면, 시작을 모르는 다른 색은 그 뒤의 색이다
        older=any(q.hi and q.about in('stretch','line') and on(q) and self._here(q,route,i) for q in facts)
        for q in facts:
            cell=q.about in('stretch','line') and (q.rank>1 or q.about=='line' and q.confidence=='low')   # 3단계: 문서의 색 칸
            if q.about in('stretch','stretch_name','line_name','line','uncoloured') and not cell:better=True
            if q.about=='service' or not self._here(q,route,i) or not on(q) or older and q.lo is None and q.hi is None:continue
            if q.about=='pinned':return q.color,'pinned',q
            if q.about=='uncoloured':groups[q.rank,0 if q.route else 2].setdefault(NONE,q);continue
            if cell:cells.append(q);continue
            if q.about in('stretch_name','line_name') and q.confidence=='low' or q.about=='stretch_name' and not self._named(q,route,i,day):continue
            if q.color:groups[q.rank,SCOPE[q.about]].setdefault(q.color,q)
        # 회사가 색을 주지 않았다는 말: 같은 자리에 같은 회사가 준 색이 있으면 색이 이긴다. 노선 전체의 색은 구간에 관한 이 말을 이기지 못한다
        for k in [k for k in groups if NONE in groups[k]]:
            if len(groups[k])>1 or k[1]==0 and any(j[0]==k[0] and j[1]==1 and any(c!=NONE and q.confidence=='high' for c,q in groups[j].items()) for j in groups):
                del groups[k][NONE]
                if not groups[k]:del groups[k]
        tied=None
        for k in sorted(groups):
            v=groups[k]
            if len(v)>1:v={c:q for c,q in v.items() if q in shown(list(v.values()))}
            if len(v)>1:
                v={c:q for c,q in v.items() if q.confidence=='high'} or v
                # 서로 다른 이름 둘은 새 문서와 옛 문서의 사이가 아니라서 날짜로 고르지 않는다
                if len({q.name or q.service for q in v.values()})==1:late=max(q.doc for q in v.values());v={c:q for c,q in v.items() if q.doc==late}
                if len(v)>1:tied=tuple(sorted(v));continue
            (c,q),=v.items()
            return (None,'uncoloured',q) if c==NONE else (c,'article' if q.rank>1 else 'line',q)
        if better or not cells:return None,'tied' if tied else None,tied
        q=min(cells,key=lambda q:(SCOPE[q.about],CONFIDENCE.index(q.confidence)));return q.color,'article',q
    def of_service(self,service,day):
        """운행 계통의 제 색 → (색, 사실 줄) 또는 None. 없으면 달리는 구간의 노선 색이다"""
        v=[q for q in self.services.get(service,()) if (q.hi is None or day<q.hi) and (q.lo is None or q.lo<=day)]
        v=shown(v);v=[q for q in v if q.hi] or v
        v=[q for q in v if q.rank==min(z.rank for z in v)]
        if len({q.color for q in v})>1:v=[q for q in v if q.confidence=='high'] or v
        if len({q.color for q in v})>1:return 'tied',tuple(sorted({q.color for q in v}))
        return (v[0].color,v[0]) if v else None
    def of_name(self,shown):
        """제 줄이 없는 운행 계통이 제 이름에서 받는 색(기호도 같다). shown: 그 이름을 쓰는 노선·구간·다른 계통에 그날 나오는 것 전부 [(색 또는 기호, 갈래, 시작을 아는가, 자료 열쇠)].
        모두 제 색(OWN)이고 정확히 하나일 때만 그 색이다. 한 구간이라도 색이 다르거나 문서의 색 칸·회사 색·회색이면 None(달리는 구간의 노선 색)"""
        if not shown or len({x[0] for x in shown})>1 or any(x[1] not in OWN for x in shown):return None
        return shown[0][0],'line',min(x[2] for x in shown),min(x[3] for x in shown)
    def whole(self,line,day):
        """노선 전체에 준 제 색(1·2단계). 없거나 둘이 남으면 None"""
        v=[q for q in self.facts.get(line,()) if q.about=='line' and q.color and q.rank<2 and q.confidence!='low' and (q.hi is None or day<q.hi) and (q.lo is None or q.lo<=day)]
        v=[q for q in v if q.rank==min(z.rank for z in v)]
        if len({q.color for q in v})>1:v=[q for q in v if q.confidence=='high'] or v
        if len({q.color for q in v})>1:v=[q for q in v if q.doc==max(z.doc for z in v)]
        return v[0].color if len({q.color for q in v})==1 else None
    def on_line(self,service,line,route,i,day):
        """4단계에서 쓰는 계통의 색: 이 노선 이 자리에 관해 적힌 것만"""
        v=[q for q in self.services.get(service,()) if q.line==line and q.confidence!='low' and self._here(q,route,i) and (q.hi is None or day<q.hi) and (q.lo is None or q.lo<=day)]
        return min(v,key=lambda q:(q.rank,q.color)) if v else None
    def of_company(self,operator,day):
        """그날의 회사 색 → (색, 회사 색 줄 번호, 시작) 또는 None"""
        v=[x for x in self.company.get(operator,()) if x[0]<=day<x[1]]
        return max(v)[2:]+(max(v)[0],) if v else None
def every_stop(gaps,services,colour,stations,stops_at):
    """4단계. gaps: 제 색이 없는 칸들(한 계통, 한 날짜). services(칸) → 지나는 계통들, colour(계통, 칸) → 사실 줄 또는 None, stations(첫 칸, 끝 칸+1) → 역들,
    stops_at(계통, 역들) → 모두 서는가(정차 자료가 없으면 None). 같은 계통들이 지나는 이어진 토막마다, 모든 역에 서는 계통이 하나뿐이면 그 색 → {칸: 사실 줄}"""
    out={};run=[];key=None
    def close():
        if not run:return
        names=stations(run[0],run[-1]+1);full=[s for s in key[0] if stops_at(s,names)]
        if len(names)>2 and len(full)==1 and (q:=colour(full[0],run[0])):out.update({i:q for i in run})
    for i in sorted(gaps):
        s=tuple(sorted(services(i)));k=(s,tuple((q:=colour(x,i)) and q.color for x in s))
        if not run or i!=run[-1]+1 or k!=key:close();run=[];key=k
        run.append(i)
    close();return out
