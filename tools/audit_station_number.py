# -*- coding: utf-8 -*-
# 역 번호(팩 station_number)의 무결성 감사 (K281~K288). 완성된 DB와 정의(data/overrides/station_number.json)를 맞대어 모든 현행 역·모든 번호 행을 본다.
# tools/audit_db.py가 부른다. 혼자 돌리면(python3 -I tools/audit_station_number.py [빌드 폴더]) 항목마다 건수와 표본을 찍는다.
# 규칙에서 벗어나는 자리는 정의의 표(unnumbered·rejected·turns·gaps·boundary·same_code)에 까닭과 함께 적는다. 적힌 자리가 사실이 아니게 되면 그것도 오류다.
import collections,json,os,re,sys
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from lib import lohi
ROOT=os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# 번호를 쓰는 노선이 하나도 없는 현: 岩手·秋田·山形·福島·新潟·鳥取·大分·宮崎
EMPTY_PREF=(3,5,6,7,15,31,44,45)
ON='ongoing'
CANDIDATES=os.path.join(ROOT,'data','imports','station_number','candidates.json')   # 로컬에만 있는 대조 자료(위키·station_database의 번호). 없으면 그 대조만 건너뛴다
def suffix_key(s):
    s=(s or '').lstrip('-');return int(s) if s.isdigit() else sum((ord(c)-64)*27**i for i,c in enumerate(reversed(s.upper()))) if s else 0
def split_ranges(v):
    """「31-40,60」 → 번호 집합"""
    out=set()
    for p in filter(None,v.split(',')):
        a,_,b=p.partition('-');out|=set(range(int(a),int(b or a)+1))
    return out
def ranges(v):
    o=[]
    for x in sorted(v):
        if o and x==o[-1][1]+1:o[-1][1]=x
        else:o.append([x,x])
    return ','.join(str(a) if a==b else f'{a}-{b}' for a,b in o)
class Numbers:
    COLS=('node_id','line_id','service_id','text','lead','symbol','body','ord','suffix','platform','valid_from_lo','valid_from_hi','valid_to','valid_to_lo','valid_to_hi')
    def __init__(s,m,rows=None):
        q=lambda x,*a:[tuple(r) for r in m.execute(x,a)]
        s.q=q
        s.rows=[dict(zip(s.COLS,r)) for r in (q(f'select {",".join(s.COLS)} from station_number') if rows is None else rows)]
        for r in s.rows:
            r['owner']=r['line_id'] or r['service_id']
            for k in ('lead','symbol','suffix','platform'):r[k]=r[k] or ''
        s.cur=[r for r in s.rows if r['valid_to']==ON]
        s.route_line=dict(q('select id,line_id from route'))
        s.group=dict(q('select id,group_id from node'));s.pref={i:int(p) for i,p in q('select id,pref from node')}   # 표에는 글자('3')로 있다
        # 노선·역마다 지금 그 역에 닿는 칸의 회사. 주인(노선·계통)과 기호마다 가장 많이 나온 회사가 그 번호를 매긴 회사다
        s.at=collections.defaultdict(set)
        for l,o,a,b in q("select x.line_id,x.operator_id,e.from_node,e.to_node from edge_attr x join edge e on e.id=x.edge_id where x.valid_to='ongoing' and x.operator_id is not null"):
            s.at[l,a].add(o);s.at[l,b].add(o)
        s.parts=collections.defaultdict(list)
        for i,r,a,b in q("select p.service_id,p.route_id,p.from_node,p.to_node from service_part p join service_edition e on e.service_id=p.service_id and e.edition=p.edition where e.valid_to='ongoing' order by p.service_id,p.edition,p.seq"):s.parts[i].append((r,a,b))
        s.stops=collections.defaultdict(list)
        for r,n in q("select route_id,node_id from route_stop where is_stop=1 and valid_to='ongoing' order by route_id,seq"):
            if n not in s.stops[r]:s.stops[r].append(n)
        s.along=collections.defaultdict(list)
        for r,n in q('select route_id,node_id from route_stop order by route_id,seq'):
            if n not in s.along[r]:s.along[r].append(n)
        votes=collections.defaultdict(collections.Counter)
        for r in s.cur:
            for l in ([r['line_id']] if r['line_id'] else {s.route_line[p[0]] for p in s.parts[r['service_id']]}):votes[r['owner'],r['symbol']].update(s.at.get((l,r['node_id']),()))
        s.company={k:min(v,key=lambda o:(-v[o],o)) for k,v in votes.items() if v}
    def paths(s):
        """(주인, 역 차례): 노선은 계통마다, 운행 계통은 지금 판의 토막을 이어"""
        for r,l in sorted(s.route_line.items()):
            if s.stops.get(r):yield l,s.stops[r]
        for i,ps in sorted(s.parts.items()):
            out=[]
            for r,a,b in ps:
                v=s.stops.get(r,[])
                if a in v and b in v:
                    x,y=v.index(a),v.index(b);w=v[x:y+1] if x<=y else v[y:x+1][::-1]
                    out+=w[1:] if out and out[-1]==w[0] else w
            if out:yield i,out
    # ---- 1. 지금 다니는 역의 번호
    def missing(s,D):
        has=collections.defaultdict(set)
        for r in s.cur:has[r['node_id']].add(r['owner'])
        lines=collections.defaultdict(set)
        for r,v in s.stops.items():
            for n in v:lines[s.route_line[r]].add(n)
        whole={};part={};bad=[]
        for x in D['unnumbered']:
            if not str(x.get('why') or '').strip() or not str(x.get('src') or '').strip():bad.append((x['line'],'번호가 없다는 까닭이나 근거가 없음'))
            if x['line'] not in lines:bad.append((x['line'],'다니지 않는 노선의 번호 없음 행'))
            if x.get('held') and ('nodes' in x or any(r['line_id']==x['line'] for r in s.rows)):bad.append((x['line'],'정하지 못했다고(held) 적은 노선에 번호가 있거나 역 목록이 있음'))
            if 'nodes' not in x:whole[x['line']]=x
            else:
                for n in x['nodes']:part[x['line'],n]=x
        for l,v in sorted(lines.items()):
            for n in sorted(v):
                own=l in has[n]
                if own and (l in whole or (l,n) in part):bad.append((n,l,'번호가 있는데 번호 없음 행도 있음'))
                if not has[n] and l not in whole and (l,n) not in part:bad.append((n,l,'번호도, 번호가 없다는 근거도 없음'))
        bad+=[(n,l,'그 노선이 지금 서지 않는 역의 번호 없음 행') for l,n in part if n not in lines.get(l,())]
        return bad
    # ---- 2. 다른 자료(위키백과·station_database)의 번호와 맞댐
    def conflicts(s,D,cands=None):
        now=collections.defaultdict(set);ever=collections.defaultdict(set);bad=[];no=set()
        key=lambda y,o,x:(re.sub(r'^JR-?(?=[A-Z])','',(y or '').upper()),int(o),suffix_key(x))
        for r in s.rows:(now if r['valid_to']==ON else ever)[r['node_id']].add(key(r['symbol'],r['ord'],r['suffix']))
        for x in D['rejected']:
            if not str(x.get('why') or '').strip() or not str(x.get('src') or '').strip():bad.append((x.get('src') or 'rejected','받지 않은 번호의 까닭이나 근거가 없음'))
            for n,t in x['codes'].items():
                a=re.fullmatch(r'(?:JR-)?([A-Za-z]*)-?(\d+)-?(\w*)',t)
                if not a:bad.append((n,t,'번호 꼴을 읽을 수 없음'));continue
                k=key(*a.groups());no.add((n,k))
                if k in now[n]:bad.append((n,t,'받지 않기로 한 번호가 들어 있음'))
        for c in cands or ():
            n=c['node_id']
            for x in c['candidates'] or ():
                k=key(x['prefix'],x['num'],x['suffix'])
                if k not in now[n] and k not in ever[n] and (n,k) not in no:bad.append((n,c['line_id'],x['code'],'다른 자료의 번호가 우리 번호와도, 받지 않은 까닭과도 맞지 않음'))
        return bad
    # ---- 3·4. 노선을 따라가는 차례, 빈 번호, 첫 번호
    def turns(s):
        """주인마다 번호의 방향이 꺾이는 자리: {주인: {「앞→뒤」}}"""
        by=collections.defaultdict(dict)
        for r in s.cur:by[r['owner'],r['symbol']].setdefault(r['node_id'],r)
        out=collections.defaultdict(set)
        for o,ns in s.paths():
            for (w,y),of in by.items():
                if w!=o:continue
                a=None;up=None
                for n in ns:
                    b=of.get(n)
                    if not b or b is a:continue
                    if a:
                        x,z=((q['ord'],suffix_key(q['suffix'])) for q in (a,b))
                        if x==z or (up is not None and (z>x)!=up):out[o].add(a['text']+'→'+b['text']);up=None
                        else:up=z>x
                    a=b
        return out
    def gaps(s):
        """회사·기호마다 1부터 가장 큰 번호까지 가운데 지금도 옛적에도 쓰지 않는 번호 {(회사, 기호): 집합}"""
        use=collections.defaultdict(set);top=collections.defaultdict(int)
        for r in s.rows:
            k=s.company.get((r['owner'],r['symbol']))
            if k:
                use[k,r['symbol']].add(r['ord'])
                if r['valid_to']==ON:top[k,r['symbol']]=max(top[k,r['symbol']],r['ord'])
        return {k:v for k in use if (v:=set(range(1,top[k]))-use[k])}
    def listed(s,D):
        """turns·gaps 표와 견줌 → (차례 문제, 빈 번호 문제)"""
        a=[];b=[];say={};t=s.turns();g=s.gaps()
        for x in D['turns']:
            o=x.get('line') or x.get('service')
            if not str(x.get('why') or '').strip():a.append((o,'차례가 꺾이는 까닭이 없음'))
            for j in x['at']:
                say[o,j]=1
                if j not in t.get(o,()):a.append((o,j,'적은 자리에서 차례가 꺾이지 않음'))
        a+=[(o,j,'번호가 역 차례와 다르게 꺾임') for o,v in sorted(t.items()) for j in sorted(v) if (o,j) not in say]
        told=collections.defaultdict(set)
        for x in D['gaps']:
            k=(x['operator'],x['symbol'])
            if not str(x.get('why') or '').strip():b.append((k[0],k[1],'번호를 비운 까닭이 없음'))
            told[k]|=split_ranges(x['ords'])
        for k in sorted(set(told)|set(g)):
            x,y=g.get(k,set())-told.get(k,set()),told.get(k,set())-g.get(k,set())
            if x:b.append((*k,ranges(x),'건너뛴 번호인데 적은 까닭이 없음'))
            if y:b.append((*k,ranges(y),'비웠다고 적은 번호가 쓰이거나 끝 번호보다 큼'))
        return a,b
    # 끝: 기호마다 가장 작은 번호와 가장 큰 번호는 그 기호의 역 줄에서 끝이거나 차례가 꺾이는 자리에 있어야 한다
    def ends(s,D):
        out={(x['node'],x['service'],x['text']) for x in D['boundary'] if x.get('outside')}   # 계통의 역 줄 밖이라고 적은 번호
        by=collections.defaultdict(dict)
        for r in s.cur:
            if (r['node_id'],r['owner'],r['text']) not in out:by[r['owner'],r['symbol']].setdefault(r['node_id'],r)
        path=collections.defaultdict(list)
        for o,ns in s.paths():path[o].append(ns)
        t={(x.get('line') or x.get('service')):x['at'] for x in D['turns']};bad=[]   # 까닭을 적은 꺾임만 끝으로 친다
        for (o,y),of in sorted(by.items()):
            edge=set();seen=set()
            for ns in path.get(o,()):
                v=[of[n] for n in ns if n in of];seen|={r['node_id'] for r in v}
                if v:edge|={v[0]['node_id'],v[-1]['node_id']}
            at={x for j in t.get(o,()) for x in j.split('→')}
            for r in (min(of.values(),key=lambda r:(r['ord'],suffix_key(r['suffix']))),max(of.values(),key=lambda r:(r['ord'],suffix_key(r['suffix'])))):
                if r['node_id'] not in seen:bad.append((r['node_id'],o,r['text'],'번호가 있는 역이 그 주인의 역 줄에 없음'))
                elif r['node_id'] not in edge and r['text'] not in at:bad.append((r['node_id'],o,r['text'],'첫·끝 번호가 줄의 끝에 있지 않음'))
        return bad
    # ---- 5. 번호의 기호와 그 노선·계통의 기호
    def prefixes(s,D):
        marks=collections.defaultdict(list)
        for t,c in (('line_mark','line_id'),('service_mark','service_id')):
            for r in s.q(f'select {c},code,valid_from_lo,valid_to_hi,route_id,from_node,to_node from {t} where code is not null'):
                # 구간의 기호면 그 구간에 있는 역만(끝난 역도 있으므로 모든 때의 역 차례)
                if r[4]:v=s.along[r[4]];i,j=sorted((v.index(r[5]),v.index(r[6])));at=set(v[i:j+1])
                else:at=None
                marks[r[0]].append((*r[1:4],at))
        ok={};bad=[];used=set()
        for x in D['boundary']:
            k=(x['node'],x.get('line') or x.get('service'),x['text'])
            if not str(x.get('why') or '').strip():bad.append((k[0],k[1],k[2],'까닭이 없음'))
            ok[k]=x
        for r in s.rows:
            if not r['symbol']:continue
            k=(r['node_id'],r['owner'],r['text']);v=marks.get(r['owner'],())
            # 번호를 확실히 쓰던 동안(가장 늦은 시작부터 가장 이른 끝까지) 같은 기호의 줄이 빈틈없이 있어야 한다. 기호 그림이 바뀌면 줄이 나뉘므로 이어서 본다
            at_=r['valid_from_hi']
            for a,b in sorted((a,b) for c,a,b,at in v if c==r['symbol'] and (at is None or r['node_id'] in at)):
                if a<=at_<b:at_=b
            hit=at_>=r['valid_to_lo']
            if k in ok:
                if hit and not ok[k].get('outside'):bad.append((*k,'제 기호와 같은데 경계 역 예외로 적음'))
                used.add(k)
            elif not hit:bad.append((*k,'노선·계통의 기호와 다름',sorted({x[0] for x in v})))
        return bad+[(*k,'예외로 적은 번호가 없음') for k in ok if k not in used]
    # ---- 6. 기간
    def periods(s,D):
        out={(x['node'],x['service'],x['text']) for x in D['boundary'] if x.get('outside')}
        bad=[];by=collections.defaultdict(list)
        for r in s.rows:by[r['node_id'],r['owner'],r['text'],r['platform']].append((r['valid_from_lo'],r['valid_from_hi'],r['valid_to_lo'],r['valid_to_hi']))
        for k,v in by.items():
            v.sort();bad+=[(*k,a,b,'같은 번호의 기간이 겹침') for a,b in zip(v,v[1:]) if b[0]<a[3] and b[:2]!=a[2:]]
        # 한 승강장에서 같은 주인·같은 기호의 번호가 확실한 기간 안에 둘일 수 없다
        by=collections.defaultdict(list)
        for r in s.rows:by[r['node_id'],r['owner'],r['symbol'],r['platform']].append(r)
        for k,v in by.items():
            bad+=[(k[0],k[1],a['text'],b['text'],'같은 때 같은 기호의 번호가 둘') for i,a in enumerate(v) for b in v[i+1:] if a['text']!=b['text'] and max(a['valid_from_hi'],b['valid_from_hi'])<min(a['valid_to_lo'],b['valid_to_lo'])]
        # 그 노선(계통이면 지나는 노선)의 정차 기간 안. 운휴 중에도 역은 있으므로 route_stop의 기간을 쓴다. 시작을 「언제까지는 있었다」로만 아는 줄은 확실한 날부터 본다
        life=collections.defaultdict(list)
        for r,n,a,b in s.q('select route_id,node_id,valid_from_lo,valid_to_hi from route_stop where is_stop=1'):life[s.route_line[r],n].append((a,b));life[None,n].append((a,b))
        lines=collections.defaultdict(set)
        for i,r in s.q('select service_id,route_id from service_part'):lines[i].add(s.route_line[r])
        for r in s.rows:
            v=[x for l in ([r['line_id']] if r['line_id'] else lines[r['service_id']]) for x in life.get((l,r['node_id']),())];a,b=r['valid_from_hi'] if r['valid_from_lo']<'0000-01-02' else r['valid_from_lo'],r['valid_to_hi']
            for x,y in sorted(v):
                if x<=a<y:a=y
            k=(r['node_id'],r['owner'],r['text'])
            if k in out:
                if v:bad.append((*k,'역 줄 밖이라고 적었는데 그 계통의 노선에 있는 역'))
                v=life[None,r['node_id']];a=r['valid_from_lo']
                for x,y in sorted(v):
                    if x<=a<y:a=y
            if a<b:bad.append((r['node_id'],r['owner'],r['text'],r['valid_from_lo'],r['valid_to_hi'],'그 노선의 역이 아닌 때의 번호'))
        return bad
    # ---- 7. 한 회사에서 같은 번호를 쓰는 다른 역
    def same(s):
        by=collections.defaultdict(lambda:collections.defaultdict(set))
        for r in s.cur:
            k=s.company.get((r['owner'],r['symbol']))
            if k:by[k,r['text']][r['node_id']].add(r['owner'])
        return {k:v for k,v in by.items() if len(v)>1}
    def duplicates(s,D):
        bad=[];told=set();got=s.same()
        for x in D['same_code']:
            if not str(x.get('why') or '').strip():bad.append((x['operator'],'같은 번호를 두 역에 쓰는 까닭이 없음'))
            for t in x['texts']:
                k=(x['operator'],t);told.add(k)
                if {o for v in got.get(k,{}).values() for o in v}!=set(x['owners']):bad.append((x['operator'],t,'적은 두 노선이 함께 쓰는 번호가 아님'))
        return bad+[(k[0],k[1],*sorted(v),'한 회사의 다른 역이 같은 번호를 씀') for k,v in sorted(got.items()) if k not in told]
    # ---- 8. 번호가 하나도 없는 현
    def empty(s):return [(r['node_id'],r['text'],s.pref.get(r['node_id'])) for r in s.rows if s.pref.get(r['node_id']) in EMPTY_PREF]
TITLES=(('K281','지금 다니는 역에 역 번호도, 번호가 없다는 근거도 없음'),('K282','다른 자료의 역 번호와 어긋나는데 까닭이 없음(station_number.json rejected)'),
 ('K283','역 번호가 역 차례와 다르게 꺾이거나 번호를 건너뛴 까닭이 없음(turns·gaps)'),('K284','노선의 첫 번호·끝 번호가 줄의 끝에 있지 않음'),
 ('K285','역 번호의 기호가 그 노선·계통의 기호와 다름(boundary)'),('K286','역 번호의 기간이 겹치거나 역이 있던 기간을 벗어남'),
 ('K287','한 회사의 다른 역이 같은 번호를 씀(same_code)'),('K288','번호가 없는 현(岩手·秋田·山形·福島·新潟·鳥取·大分·宮崎)에 번호가 있음'))
def run(m,D,cands=None,rows=None):
    """[((열쇠, 제목), 행)]. rows는 시험이 망가뜨린 번호 줄"""
    N=Numbers(m,rows);a,b=N.listed(D)
    return list(zip(TITLES,(N.missing(D),N.conflicts(D,cands),a+b,N.ends(D),N.prefixes(D),N.periods(D),N.duplicates(D),N.empty())))
def candidates():
    return json.load(open(CANDIDATES,encoding='utf-8'))['rows'] if os.path.isfile(CANDIDATES) else None
def definition():return json.load(open(os.path.join(ROOT,'data','overrides','station_number.json'),encoding='utf-8'))
if __name__=='__main__':
    from common import open_ro
    B=sys.argv[1] if len(sys.argv)>1 else os.path.join(ROOT,'build');lim=int(os.environ.get('ROWS','6'))
    for (k,t),rows in run(open_ro(os.path.join(B,'master.sqlite')),definition(),candidates()):
        print(k,len(rows),t)
        for r in rows[:lim]:print('   ',r)
