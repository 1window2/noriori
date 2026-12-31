# -*- coding: utf-8 -*-
# 이름 있는 열차(K289~K300·K303·K304)와 직통 띠(K301), 두 원본과 DB의 대조(K302), 정차역으로 적은 노드의 수명(K336. 운행 계통도 봄) 무결성 감사 (DESIGN §2.13). 완성된 DB(build/master.sqlite·names.sqlite)의 모든 경로를 선로로 펼쳐 보고,
# 까닭이 있어야 받는 것(분모 밖 칸, 되돌이, 상하행이 갈리는 본선, 재난 운휴)은 원본(data/overrides/named_trains.json)의 까닭 칸과 맞춘다. 쓰이지 않는 까닭도 지적이다.
# tools/audit_db.py가 부른다. 혼자 돌리면(python3 -I tools/audit_named_trains.py [빌드 폴더]) 항목마다 건수와 표본을 찍는다. 규칙이 정말 걸리는지는 tools/test_audit_named_trains.py가 본다
import collections,datetime,functools,hashlib,itertools,json,os,re,sqlite3,sys,urllib.parse
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from lib import per4
ROOT=os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
END='9999-12-31'
# 시작을 모르는 판(valid_from NULL)은 지금 시각표가 시작된 날(전국 다이어 개정)부터 기준일까지 다닐 수 있어야 한다
TIMETABLE='2026-03-14'
# 상행과 하행이 다른 선로를 지나는 나란한 본선. (이름, 역 하나, 역 하나). 여기를 지나는 경로는 방향마다 어느 선로인지 까닭이 있어야 한다
DIRECTIONAL=(('大垣–関ヶ原','n_ogaki','n_sekigahara'),('七飯–大沼','n_nanae','n_onuma'),('大沼–森','n_onuma','n_mori'))
# 열차 이름이 될 수 없는 말: 등급 이름과 차량 이름
GENERIC={'特急','急行','快速','区間快速','特別快速','快速急行','準急','普通','各停','直通特急','ライナー','トロッコ列車','有料特急','寝台特急',
 'ひのとり','アーバンライナー','伊勢志摩ライナー','さくらライナー','ビスタカー','ロマンスカー','スペーシア','リバティ','ラビュー','Laview','レッドアロー','近鉄特急',
 'ブルートレイン','プレミアムカー','Q SEAT','ウィング・シート','阪伊特急','名伊特急','京伊特急','京奈特急','京橿特急','阪奈特急','吉野特急'}
# 직통 띠 원본의 칸. 사람이 읽는 칸(ja·from_basis·trains·direct)은 DB에 없다. 여기에 없는 칸이 생기면 감사도 함께 고쳐야 한다
LANE={'id','ja','tier','from','from_basis','to','trains','direct','skips_stations','parts','stops','src','confirmed_from','direction'}
# 운행일 글(condition)과 앱이 그 글을 읽는 뜻(packages/noriori_core의 TrainDays: 平日로 시작하면 weekday, 休日のみ가 들면 holiday, 나머지는 other).
# 앱은 글의 앞머리만 읽으므로 새 글은 앱이 어떻게 읽는지 보고 여기에 더한다. 철이나 제외일이 든 글은 앱이 요일만 읽는다는 것을 알고 받은 것만 있다
CONDITIONS={
 '平日のみ運転':'weekday','平日朝・夕のみ運転':'weekday','平日のみ運転（12月30日〜1月3日は運休）':'weekday',
 '土休日のみ運転':'holiday','休日のみ運転':'holiday','金曜日・土休日のみ運転':'holiday','12月1日〜4月14日の休日のみ運転':'holiday',
 '特定日のみ運転':'other','冬季のみ運転':'other','原則火曜日運休':'other','原則水曜日運休':'other','原則木曜日運休':'other','水曜日と第2・第4木曜日は運休':'other',
 '火曜日は一般車両で運転':'other','冬期運休・水曜日を中心に運休日あり':'other','水・木曜日は「きらら」時刻表の◆印の列車で運転（他の日の時刻は要問い合わせ）':'other',
 '月1回程度運転':'other','2013年2月まで月1回程度運転':'other',
}
# 첫 판 앞에도 같은 이름으로 다녔다고 말하는 글(열차의 note와 첫 판의 경로 근거). NAME은 그 열차의 이름이다. 앱은 start_known이 1인 첫 판의 앞을 「운행 시작 전」으로 막으므로,
# 이런 글이 있으면 0이어야 한다. 앞의 열차가 이 열차의 선로를 하나도 지나지 않았으면 같은 문장에 「선로가 달라」를 적는다
EARLIER=(r'같은 이름의 열차가',r'(?<![0-9A-Za-z_)])\d{4}[^.|]*다른 열차',r'이전의[^.|]*다른 열차',r'(?:급행|준급)[^.|]*넣지 않음',r'(?:준급|급행|쾌속)[^.|]*특급으로 올린',r'\d{4}-\d\d-\d\d부터 임시',r'임시 열차에 쓰',r'臨時列車時代',r'の運行を再開',
 r'(?:이름|NAME」?)[^.。|]*(?:부활|되살)',r'「NAME」[^。|「]*(?:復活|再設定|再開)',r'急行「NAME」[^。|「]*(?:格上げ|特急列車化|特急化)')
APART='선로가 달라'
KINDS={'shinkansen','ltd_exp','express','rapid','local','liner','airport','sightseeing','night','route_group'}
TITLES={
 'K289':'열차 경로의 부분이 이어지지 않음(같은 역이 아니거나 선로 연결이 없음, 또는 그때 없던 자리로 건너뜀)',
 'K290':'열차 경로의 칸이 판의 기간에 없거나 다니지 않음',
 'K291':'열차 정차역이 경로에 없거나 차례가 다르거나 그때 서는 역이 아니거나, 끝 역의 타기·내리기 전용이 거꾸로임',
 'K292':'분모 밖 칸이나 본선 곁 지선을 지나는데 까닭이 없음',
 'K293':'같은 칸을 두 번 지나는데 까닭이 없음',
 'K294':'선로가 갈리는 승하차 쌍을 사람이 고를 수 없음(기본 경로가 둘이거나 경로 이름이 없음)',
 'K295':'상하행이 갈리는 나란한 본선에서 어느 선로인지 확인한 기록이 없음',
 'K296':'열차 판의 기간이 겹치거나 까닭 없이 비었거나 길이가 0이거나, 운행 꼴(historical)과 끝난 날이 맞지 않음',
 'K297':'열차 이름이나 경로의 근거(주소·열람일·글)가 없음',
 'K298':'열차 이름의 세 언어·읽기·출처가 빠짐',
 'K299':'열차의 ID나 이름이 노선·운행 계통이나 다른 열차와 겹침',
 'K300':'등급 이름·차량 이름이 열차로 실렸거나, 별칭의 대상이 없거나 다른 열차의 이름이거나, 운행일 글이 확인한 목록에 없음',
 'K301':'직통 띠가 이어지지 않거나 다니지 않거나 정차역이 맞지 않거나, 시작을 모르는데 확인된 첫날이 없음',
 'K302':'열차·직통 띠의 원본(JSON) 칸이 DB와 다름',
 'K303':'첫 판의 시작을 안다고 적었는데(start_known 1) 그 앞에도 다녔다는 글이 있음',
 'K304a':'백과 단독 판의 정차역 목록이 빠지거나 베껴진 것으로 보이는데 까닭(stops_why)이 없거나, 근거 등급이 없거나, 쓰이지 않는 까닭이 있음',
 'K304b':'전사·개인 자료에만 기댄 판의 정차역 목록이 빠진 것으로 보임(확인 목록)',
 'K336':'직통 띠·운행 계통·열차의 정차역으로 적은 노드가 그 기간에 하루도 서지 않음(옮기기 전후의 다른 노드를 적음)',
}
# 오류가 아닌 항목. 확인 목록이라 기준선(tools/dev/audit_warn_baseline.json)보다 늘 때만 멈춘다
LEVEL={'K304b':'warn'}
# 정차역 목록의 근거 등급(원본의 stops_evidence_tier). 공식 자료·당시 시각표 지면, 전 편을 옮겨 적은 표, 그 밖의 개인 정리물, 백과 단독
TIERS=('verified_primary','verified_transcription','personal_supported','wiki_only')
# K304의 문턱. 이웃 정차역 사이가 FAR_KM보다 멀거나 역을 FAR_STOPS개 이상 지나치면 정차 간격, 이웃 판의 LESS 이하면 정차역 급감, 같은 목록이 COPIES판 이상이거나 COPY_YEARS년 이상이면 베낀 목록
FAR_KM,FAR_STOPS,LESS,COPIES,COPY_YEARS=80,15,.7,3,10
def day(s,k):return s if s>=END else (datetime.date.fromisoformat(s)+datetime.timedelta(days=k)).isoformat()
class Rails:
    """칸·계통·정차의 읽기 전용 모형"""
    def __init__(s,m,as_of):
        s.as_of=as_of;q=lambda x:[tuple(r) for r in m.execute(x)]
        s.life=collections.defaultdict(list)
        for e,a,b,st in q('select edge_id,valid_from_hi,valid_to_lo,status from edge_life'):s.life[e].append((a,b,st))
        s.ends={e:(a,b) for e,a,b in q('select id,from_node,to_node from edge')}
        s.redge=collections.defaultdict(list)
        for r,e in q('select route_id,edge_id from route_edge order by route_id,seq'):s.redge[r].append(e)
        s.route={r:(l,o,a,b) for r,l,o,a,b in q('select id,line_id,role,from_node,to_node from route')}
        s.group=dict(q('select id,group_id from node'))
        s.kin=collections.defaultdict(set)
        for n,g in s.group.items():
            if g:s.kin[g].add(n)
        # 정차 행은 처음 선 날부터 마지막 날까지 하나이고, 그 사이 서지 않은 때(route_stop_gap: 高松의 1959~2001년 옛 자리)는 따로 있다. 앱은 공백을 빼고 보므로 여기서도 뺀다
        gap=collections.defaultdict(list);s.halt=collections.defaultdict(list)
        for r,k,n,a,b in q('select route_id,seq,node_id,valid_from_lo,valid_to_hi from route_stop_gap'):gap[r,k,n].append((a,b))
        for r,k,n,a,b in q('select route_id,seq,node_id,valid_from_hi,valid_to_lo from route_stop where is_stop=1'):
            for x,y in sorted(gap[r,k,n]):
                if a<x:s.halt[r,n].append((a,min(x,b)))
                a=max(a,y)
            if a<b:s.halt[r,n].append((a,b))
        s.paused={(r,n) for (r,_,n),z in gap.items() if z}
        s.pause=collections.defaultdict(list)
        for (r,_,n),z in gap.items():s.pause[r,n]+=z
        s.extra=collections.defaultdict(list)
        for e,a,b in q("select edge_id,valid_from_lo,valid_to_hi from edge_attr where denominator_class='extra'"):s.extra[e].append((a,b))
        s.link=collections.defaultdict(list)
        for n,x,y,a,b in q('select at_node,line_a,line_b,valid_from_lo,valid_to_hi from track_link'):s.link[n,frozenset((x,y))].append((a,b))
        # 지선과 나란한 본선: 같은 노선의 다른 계통이 두 끝을 다른 칸으로 잇는 곳
        on={r:{n for e in es for n in s.ends[e]} for r,es in s.redge.items()};by=collections.defaultdict(list)
        for r,v in s.route.items():by[v[0]].append(r)
        s.km=dict(q('select edge_id,km from edge_km'));s.rides={}
        s.beside=collections.defaultdict(list)
        for r,(l,o,a,b) in s.route.items():
            if o!='main':s.beside[r]=[x for x in by[l] if x!=r and {a,b}<=on.get(x,set()) and set(s.redge[r])-set(s.redge[x])]
    def status(s,e,d):return next((st for a,b,st in s.life[e] if a<=d<b),None)
    def walk(s,part,d,strict=True):
        """부분을 그날의 칸으로 펼친 (칸 차례, 노드 차례). 적은 두 노드에서만 시작하고 끝난다. 길이 없으면 None"""
        r,a,b=part;adj=collections.defaultdict(list)
        for e in s.redge[r]:
            st=s.status(e,d)
            if st is None or strict and st!='open':continue
            x,y=s.ends[e];adj[x].append((y,e));adj[y].append((x,e))
        prev={a:None};todo=collections.deque([a])
        while todo and b not in prev:
            x=todo.popleft()
            for y,e in adj[x]:
                if y not in prev:prev[y]=(x,e);todo.append(y)
        if a==b or b not in prev:return None
        es=[];ns=[b];x=b
        while prev[x]:x,e=prev[x];es.append(e);ns.append(x)
        return es[::-1],ns[::-1]
    def apart(s,p,q,a,b):
        """앞 부분의 끝과 뒤 부분의 처음이 [a, b) 안에서 처음으로 이어지지 않는 날. 내내 이어지면 None. 같은 노드거나, 같은 역 묶음이고 두 노선의
        선로 연결이 그날 있어야 이어진다. 마지막 날 하루만 보면 연결이 생기기 전부터 있던 것으로 적힌 판·띠를 놓친다"""
        x,y=p[2],q[1]
        if x==y:return None
        if s.group[x]!=s.group[y]:return a
        k=frozenset((s.route[p[0]][0],s.route[q[0]][0]));cur=a
        for f,t in sorted(z for n in(x,y) for z in s.link[n,k]):
            if f<=cur<t:cur=t
        return cur if cur<b else None
    def holes(s,e,a,b):
        """[a, b)에서 그 칸이 다니지 않는 토막 [(처음, 끝, 상태)]"""
        out=[];cur=a
        for x,y,st in sorted(s.life[e]):
            x,y=max(x,a),min(y,b)
            if x>=y:continue
            if x>cur:out.append((cur,x,'없음'))
            if st!='open':out.append((x,y,st))
            cur=max(cur,y)
        if cur<b:out.append((cur,b,'없음'))
        return out
    def stoppable(s,r,n,a,b):
        """[a, b) 내내 그 계통에서 서는 역인가. 한 역의 정차 기간이 여러 줄이면 이어 붙여 본다"""
        cur=a
        for x,y in sorted(s.halt.get((r,n),())):
            if x<=cur<y:cur=y
        return cur>=b
    def served(s,r,n,a,b):
        """[a, b)의 마지막 날까지 그 역(묶음)에 서는가. 직통 띠의 정차역은 앱이 역 묶음으로 본다: 阪神 西宮는 2001년에 노드가 바뀌었어도 한 역이다.
        띠가 생긴 뒤에 연 역(2009년 西大宮)은 연 날부터 서면 된다: 그 앞에는 고를 수 없는 역이다.
        정차 틈으로 적힌 동안(近鉄 丹波橋는 1945~1968년에 京阪 역을 함께 씀)도 고를 수 없는 역이라 흠이 아니다"""
        rows=sorted(z for o in {n,*s.kin.get(s.group.get(n),())} for z in (*s.halt.get((r,o),()),*s.pause.get((r,o),())) if z[1]>a)
        cur=max(a,rows[0][0]) if rows else a
        for x,y in rows:
            if x<=cur<y:cur=y
        return cur>=b
    def unroll(s,parts,d):
        """부분들 → (펼친 결과 목록, 막힌 부분). 운휴 칸으로만 이어지면 그 칸을 지난다"""
        out=[]
        for p in parts:
            w=s.walk(p,d) or s.walk(p,d,False)
            if w is None:return None,p
            out.append(w)
        return out,None
    def place(s,parts,ws,stops):
        """정차역(부분 차례, 노드)을 경로 위 자리에 차례로 놓는다. → (자리 목록, 놓지 못한 것)"""
        at=[];last=(-1,-1)
        for k,n in stops:
            j=next((j for j,x in enumerate(ws[k][1]) if x==n and (k,j)>last),None) if 0<=k<len(ws) else None
            if j is None:return at,(k,n)
            last=(k,j);at.append(last)
        return at,None
def days_of(text):
    """앱의 TrainDays.of와 같은 셈"""
    return 'any' if not text else 'weekday' if text.startswith('平日') else 'holiday' if '休日のみ' in text else 'other'
def _src_ok(x):return bool(isinstance(x,dict) and re.match('https?://',str(x.get('url') or '')) and re.fullmatch(r'\d{4}-\d\d-\d\d',str(x.get('read_on') or '')) and str(x.get('quote') or '').strip())
def _trains(S,m,said,R,only=None):
    """K289~K296: 판마다 경로를 펼친다. only는 볼 열차(단위 시험이 한 열차만 펴서 빨리 돈다)"""
    q=lambda x:[tuple(r) for r in m.execute(x)]
    parts=collections.defaultdict(list);stops=collections.defaultdict(list)
    for i,k,p,r,a,b in q('select train_id,edition,path,route_id,from_node,to_node from named_train_part order by train_id,edition,path,seq'):parts[i,k,p].append((r,a,b))
    for i,k,p,z,n,u in q('select train_id,edition,path,part_seq,node_id,use from named_train_stop order by train_id,edition,path,pos'):stops[i,k,p].append((z,n,u))
    paths=collections.defaultdict(list)
    for i,k,p,*v in q('select train_id,edition,path,direction,is_default,label_ja,label_ko,label_en from named_train_path order by train_id,edition,path'):paths[i,k].append((p,*v))
    eds=collections.defaultdict(list)
    for i,k,f,fl,fh,tl,th,sk,st in q('select train_id,edition,valid_from,valid_from_lo,valid_from_hi,valid_to_lo,valid_to_hi,start_known,stops_known from named_train_edition order by train_id,edition'):eds[i].append((k,f,fl,fh,tl,th,sk,st))
    head={i:(a,b,c,d) for i,a,b,c,d in q('select id,valid_from_lo,valid_from_hi,valid_to_lo,valid_to_hi from named_train')}
    for i,c,t in q('select id,cadence,valid_to from named_train'):
        if (c=='historical')==(t=='ongoing'):R['K296'].append((i,'다니는 열차인데 운행 꼴이 historical' if t=='ongoing' else '끝난 열차인데 운행 꼴이 historical이 아님',c,t))
    for i in sorted(set(head)-set(eds)):R['K296'].append((i,'판이 없음'))
    for k in sorted(set(parts)-{(i,k,p[0]) for (i,k),v in paths.items() for p in v}):R['K289'].append((*k,'경로 줄이 없는 부분'))
    for i,es in eds.items():
        if only and i not in only:continue
        # ---- K296 판의 기간
        # 판은 차례대로이고 겹치지 않는다. 재난 운휴나 이름의 부활로 쉰 공백은 다음 판에 까닭(gap_why)이 있을 때만 받는다
        whys=[str(e.get('gap_why') or '').strip() for e in (said.get(i) or {}).get('editions') or []]
        if whys and whys[0]:R['K296'].append((i,0,'첫 판에 공백의 까닭이 있음'))
        for x,y in zip(es,es[1:]):
            why=y[0]<len(whys) and whys[y[0]]
            if y[2]<x[5]:R['K296'].append((i,y[0],'앞 판과 겹침',x[5],y[2]))
            elif x[4]<y[3]:
                if not why:R['K296'].append((i,y[0],'앞 판과 까닭 없이 사이가 빔',x[4],y[3]))
            elif why:R['K296'].append((i,y[0],'공백이 없는데 까닭이 있음',x[4]))
        if i in head and head[i]!=(es[0][2],es[0][3],es[-1][4],es[-1][5]):R['K296'].append((i,'열차의 기간이 판의 처음·끝과 다름',head[i]))
        for k,f,fl,fh,tl,th,sk,known in es:
            key=(i,k);ev=((said.get(i) or {}).get('editions') or [])[k:k+1];ev=ev[0] if ev else {}
            if fh>=tl:R['K296'].append((*key,'길이가 0이거나 끝이 시작보다 앞',fh,tl));continue
            if fh>S.as_of:R['K296'].append((*key,'시작이 기준일 뒤',fh));continue
            if sk and not f:R['K296'].append((*key,'시작을 안다고 했는데 날짜가 없음'))
            a=fh if f else TIMETABLE;b=min(tl,day(S.as_of,1));d=day(b,-1)
            if a>d:R['K296'].append((*key,'확인할 날이 없음',a,d));continue
            ps=paths.get(key) or []
            if not ps:R['K289'].append((*key,'경로가 없음'));continue
            off=[(z['from'],z['to'],e) for z in ev.get('suspended',()) if str(z.get('why') or '').strip() for e in z['edges']];used=set();rides=[]
            if bool(known)!=all(stops.get((*key,p[0])) for p in ps):R['K291'].append((*key,'stops_known이 정차역 줄과 다름'))
            for p,direction,default,*label in ps:
                w=(*key,p);pt=parts.get(w) or [];sp=stops.get(w) or []
                pv=(ev.get('paths') or [])[p:p+1];pv=pv[0] if pv else {}
                if not pt:R['K289'].append((*w,'부분이 없음'));continue
                for x,y in zip(pt,pt[1:]):
                    if z:=S.apart(x,y,a,b):R['K289'].append((*w,'부분 사이가 이어지지 않음',x[2],y[1],z))
                    # 한 역의 두 자리가 같은 노선에 나란히 있을 때(苗穂는 2018-11-17에 옮김) 아직 없던 자리로 건너뛰면 그 사이 칸을 타지 않은 것이 되고 그 역에서 내릴 수 없다
                    elif x[2]!=y[1] and any(S.stoppable(q,n,a,b) and not S.stoppable(q,o,a,b) for q,n,o in ((y[0],x[2],y[1]),(x[0],y[1],x[2]))):R['K289'].append((*w,'그때의 자리가 이어지는데 다른 자리로 건너뜀',x[2],y[1]))
                ws,bad=S.unroll(pt,d)
                if ws is None:R['K290'].append((*w,'그날 갈 수 있는 선로가 없음',*bad,d));continue
                es_=[e for x in ws for e in x[0]]
                # ---- K290 판의 기간 내내 다닐 수 있는 칸인가
                gap=[]
                for e in dict.fromkeys(es_):
                    for x,y,st in S.holes(e,a,b):
                        hit=[z for z in off if z[2]==e and z[0]<=x and y<=z[1] and st=='suspended']
                        used.update(hit)
                        if not hit:gap.append((e,x,y,st))
                if gap:R['K290'].append((*w,f'{len(gap)}칸',*gap[0]))
                # ---- K291 정차역
                at,miss=S.place(pt,ws,[z[:2] for z in sp])
                if miss:R['K291'].append((*w,'경로에 없거나 차례가 다름',*miss));continue
                for (z,n,u) in sp:
                    if not S.stoppable(pt[z][0],n,a,b):R['K291'].append((*w,'그때 서는 역이 아님',pt[z][0],n))
                if sp and (sp[0][1]!=pt[0][1] or sp[-1][1]!=pt[-1][2]):R['K291'].append((*w,'경로의 두 끝이 정차역이 아님',sp[0][1],sp[-1][1]))
                # 부분의 경계는 방향을 바꾸거나 노선을 갈아타는 역이다. 자리를 옮긴 역의 다른 자리(高松의 옛 자리와 지금 자리)를 적으면 그 역에서 타고 내릴 수 없다
                for r,n in dict.fromkeys((r,n) for r,*z in pt for n in z):
                    if (r,n) in S.paused and not S.stoppable(r,n,a,b) and n not in {pt[0][1],pt[-1][2],*(z[1] for z in sp)}:R['K291'].append((*w,'부분의 경계가 그때 서지 않던 자리',r,n))
                # 정차역을 모르는 경로는 앱이 그날 서는 역을 모두 고르게 한다. 두 끝이 그 계통의 역이 아니면(이관 앞의 옛 계통을 적음) 고를 역이 없다
                if not sp:
                    for r,n in ((pt[0][0],pt[0][1]),(pt[-1][0],pt[-1][2])):
                        if not S.stoppable(r,n,a,b):R['K291'].append((*w,'정차역을 모르는 경로의 끝이 그때 서는 역이 아님',r,n))
                # 타고 내리기의 전용은 적은 차례의 말이다. 첫 역은 내릴 수 없고 끝 역은 탈 수 없으므로 거꾸로 적은 것이다
                if sp and sp[0][2]=='alight_only':R['K291'].append((*w,'첫 역이 내리기 전용',sp[0][1]))
                if sp and sp[-1][2]=='board_only':R['K291'].append((*w,'끝 역이 타기 전용',sp[-1][1]))
                if len(sp)==1:R['K291'].append((*w,'정차역이 하나뿐'))
                # ---- K292 분모 밖 칸과 본선 곁 지선
                ex={e for e in es_ if any(x<b and a<y for x,y in S.extra.get(e,()))};told={e for z in pv.get('extra',()) if str(z.get('why') or '').strip() for e in z['edges']}
                if ex-told:R['K292'].append((*w,'까닭 없는 분모 밖 칸',sorted(ex-told)))
                if told-ex:R['K292'].append((*w,'지나지 않는 칸의 까닭',sorted(told-ex)))
                halts={n for _,n,_ in sp};side=set();sect={frozenset(x[1:]) for x in DIRECTIONAL}
                for r in dict.fromkeys(x[0] for x in pt):
                    if S.route[r][1]=='main' or not set(S.redge[r])<=set(es_) or frozenset(S.route[r][2:]) in sect:continue
                    for o in S.beside[r]:
                        main=S.walk((o,*S.route[r][2:]),d)
                        # 지선에만 있는 역에 서면 정차역이 까닭이다
                        if main and not (({n for e in S.redge[r] for n in S.ends[e]}-set(main[1]))&halts):side.add(r)
                side-={r for r in side if set(S.redge[r])<=ex};tb={z['route'] for z in pv.get('branch',()) if str(z.get('why') or '').strip()}
                if side-tb:R['K292'].append((*w,'까닭 없는 지선',sorted(side-tb)))
                if tb-side:R['K292'].append((*w,'까닭이 필요 없는 지선',sorted(tb-side)))
                # ---- K293 되돌이
                twice=[e for e,c in collections.Counter(es_).items() if c>1];why=str(pv.get('reverse') or '').strip()
                if twice and not why:R['K293'].append((*w,'까닭 없는 되돌이',twice[:4]))
                if why and not twice:R['K293'].append((*w,'되돌이가 없는데 까닭이 있음'))
                # ---- K295 상하행이 갈리는 본선
                ns=[n for x in ws for n in x[1]];got={z['between']:z for z in pv.get('parallel',()) if str(z.get('why') or '').strip() and z.get('track')}
                need=set()
                for t,x,y in DIRECTIONAL:
                    if x not in ns or y not in ns:continue
                    i_,j_=sorted((ns.index(x),ns.index(y)))
                    if not (set(ns[i_+1:j_])-{x,y})&halts:need.add(t)
                for t in sorted(need-set(got)):R['K295'].append((*w,'어느 선로인지 확인한 기록이 없음',t))
                for t in sorted(set(got)-need):R['K295'].append((*w,'기록이 필요 없는 구간',t))
                rides.append((p,direction,default,pt,ws,at,sp))
            for z in sorted(set(off)-used):R['K290'].append((*key,'운휴 까닭에 맞는 운휴가 없음',z))
            _choices(S,key,ps,rides,d,R);S.rides[key]=(a,b,d,bool(known),rides)
@functools.lru_cache(None)
def _mark(e):return int.from_bytes(hashlib.sha256(e.encode()).digest()[:16],'big')
def _choices(S,key,ps,rides,d,R):
    """K294 기본 경로와, 두 역 사이의 선로가 경로마다 다른 승하차 쌍"""
    names=[tuple(p[3:]) for p in ps]
    if len(ps)==1 and not ps[0][2]:R['K294'].append((*key,'경로가 하나인데 기본이 아님'))
    if len(ps)>1:
        for p,l in zip(ps,names):
            if any(l) and not all(l) or not any(l) and not p[2]:R['K294'].append((*key,p[0],'경로 이름이 세 언어로 있지 않음'))
        if len(set(names))<len(names):R['K294'].append((*key,'경로 이름이 같음'))
    way=collections.defaultdict(lambda:collections.defaultdict(set));tied={}
    for p,direction,default,pt,ws,at,sp in rides:
        # 경로가 하나이고 같은 역에 두 번 서지 않으면 두 역 사이의 선로는 늘 하나다. 정차역을 모르는 경로 하나도 견줄 다른 경로가 없다(판이 1,000개라 모든 쌍을 펴면 오래 걸린다)
        if len(rides)==1 and len({S.group[n] for _,n,_ in sp})==len(sp):continue
        if sp:pts=[(S.group[n],z,u) for (_,n,u),z in zip(sp,at)]
        else:pts=[(S.group[n],(i,j),'stop') for i,w in enumerate(ws) for j,n in enumerate(w[1]) if S.stoppable(pt[i][0],n,d,day(d,1))]   # 정차역을 모르면 그날 서는 역 모두
        # 두 자리 사이의 칸 묶음은 칸마다 정한 큰 수의 합으로 견준다: 앞에서부터 더한 값의 차라 쌍마다 칸을 늘어놓지 않는다. 같은 칸을 두 번 지나는 길만 묶음을 펴서 더한다
        flat_=[e for w in ws for e in w[0]];sums=list(itertools.accumulate(map(_mark,flat_),initial=0));base=list(itertools.accumulate((len(w[0]) for w in ws),initial=0))
        once=len(set(flat_))==len(flat_)
        # 되돌아 나오는 경로(札幌에서 방향을 바꾸는 苗穂–札幌)는 같은 역을 두 번 지난다. 앱(NamedTrains._spanOf)은 두 역이 놓인 자리의 짝 가운데 칸 수가 가장 적은 것을 고르므로 여기서도 경로마다 그것만 본다.
        # 칸 수가 같은데 선로가 다르면 앱이 고른 것이 사람의 뜻인지 알 수 없다
        spot=list(dict.fromkeys((g,base[i]+j,u!='alight_only',u!='board_only') for g,(i,j),u in pts));near={}
        for x,(gx,i,on,_) in enumerate(spot):
            if not on:continue
            for gy,j,_,off in spot[x+1:]:
                if gx==gy or not off or j==i:continue
                e=sums[j]-sums[i] if once else sum(map(_mark,set(flat_[i:j])))
                for pair in ((gx,gy),(gy,gx)) if direction=='both' else ((gx,gy),):
                    old=near.get(pair)
                    if old is None or j-i<old[0]:near[pair]=(j-i,{e})
                    elif j-i==old[0]:old[1].add(e)
        for pair,(_,v) in near.items():
            # 정차역을 모르는 판은 그날의 역을 모두 늘어놓은 것이라, 小倉에서 되돌아 나오는 열차의 西小倉처럼 실제로는 서지 않을 역까지 걸린다
            if sp and len(v)>1:tied.setdefault(p,pair)
            for e in v:way[pair][e].add((p,default))
    bad={}
    for pair,v in way.items():
        if len(v)<2:continue
        first={p for x in v.values() for p,z in x if z}
        if len(first)>1:bad.setdefault(tuple(sorted(first)),pair)
    for k,pair in sorted(bad.items(),key=str):R['K294'].append((*key,'기본 경로가 둘 이상',k,pair))
    for p,pair in sorted(tied.items()):R['K294'].append((*key,'한 경로에 칸 수가 같은 다른 선로가 둘',p,pair))
def _names(S,m,n,said,R):
    """K297~K300"""
    q=lambda c,x:[tuple(r) for r in c.execute(x)]
    ids={i for i, in q(m,'select id from named_train')}
    for i in sorted(ids^set(said)):R['K297'].append((i,'DB와 원본의 열차가 다름'))
    for i,x in said.items():
        if not _src_ok(x.get('name_src')):R['K297'].append((i,'이름의 근거'))
        for k,e in enumerate(x.get('editions') or ()):
            for j,p in enumerate(e.get('paths') or ()):
                if not _src_ok(p.get('src')):R['K297'].append((i,k,j,'경로의 근거'))
    name=collections.defaultdict(dict)
    for i,l,t,k,s in q(n,"select entity_id,lang,text,kana,source from name where entity_type='named_train'"):
        if l in name[i]:R['K298'].append((i,l,'이름이 둘'))
        name[i][l]=(t,k,s)
    for i in sorted(ids):
        for l in('ja','ko','en'):
            t,k,s=name[i].get(l) or (None,)*3
            if not t or not s:R['K298'].append((i,l,'이름이나 출처가 없음'));continue
            if l=='ja' and not re.fullmatch('[ぁ-ゖー・]+',k or ''):R['K298'].append((i,l,'읽기가 없거나 히라가나가 아님',k))
            if l=='ko' and re.search('[ぁ-ゖァ-ヺ一-鿿]',t) or l=='en' and re.search('[ぁ-ゖァ-ヺ一-鿿가-힣・]',t):R['K298'].append((i,l,'다른 언어의 글자',t))
    flat=lambda t:re.sub(r'\s','',t or '').lower()
    other=collections.defaultdict(set)
    for t,i,l,x in q(n,"select entity_type,entity_id,lang,text from name where entity_type in('line','service')"):other[l,flat(x)].add(i)
    taken={i for t in('node','line','route','service','operator') for i, in q(m,f'select id from {t}')}
    for i in sorted(ids&taken):R['K299'].append((i,'다른 개체와 같은 ID'))
    span={i:(a,b) for i,a,b in q(m,'select id,valid_from_lo,valid_to_hi from named_train')};start=dict(q(m,'select id,valid_from from named_train'))
    same=collections.defaultdict(set)
    for i,v in name.items():
        for l,(t,_,_) in v.items():
            if other.get((l,flat(t))):R['K299'].append((i,l,t,'노선·운행 계통과 같은 이름',sorted(other[l,flat(t)])[:3]))
            same[l,flat(t)].add(i)
    for (l,t),v in same.items():
        v=sorted(v)
        for x in range(len(v)):
            for y in range(x+1,len(v)):
                a,b=span.get(v[x]),span.get(v[y])
                if a and b and a[0]<b[1] and b[0]<a[1]:R['K299'].append((v[x],l,t,'같은 때 다니는 다른 열차와 같은 이름',v[y]))
    kind=dict(q(m,'select id,kind from named_train'))
    for i,v in name.items():
        if (v.get('ja') or ('',))[0] in GENERIC:R['K300'].append((i,v['ja'][0],'등급이나 차량의 이름'))
    for i,k in kind.items():
        if k not in KINDS:R['K300'].append((i,k,'모르는 종별'))
    # 다른 열차의 이름을 별칭으로 써도 되는 짝은 원본의 shared_alias_with가 정한다. 쓰이지 않는 짝도 지적이다
    allowed={(i,o) for i,x in said.items() for o in x.get('shared_alias_with') or ()};used=set()
    for i,l,t,k in q(n,"select entity_id,lang,text,kind from alias where entity_type='named_train'"):
        if i not in ids:R['K300'].append((i,t,'별칭의 대상이 없음'))
        if k not in('alias','brand') or not (t or '').strip():R['K300'].append((i,t,'별칭의 갈래가 틀림',k))
        for o in sorted(same.get((l,flat(t)),set())-{i}):
            if (i,o) in allowed:used.add((i,o))
            else:R['K300'].append((i,t,'다른 열차의 이름과 같은 별칭',o))
        if flat(t) in {flat(z[0]) for z in name.get(i,{}).values()}:R['K300'].append((i,t,'제 이름과 같은 별칭'))
    for i,o in sorted(allowed-used):R['K300'].append((i,'shared_alias_with가 가리키는 열차의 이름을 별칭으로 쓰지 않음',o))
    found={i for i, in q(n,"select distinct entity_id from search where entity_type='named_train'")}
    for i in sorted(ids^found):R['K300'].append((i,'찾기 색인과 다름'))
    for i,k,p,c in q(m,"select train_id,edition,path,condition from named_train_path where condition is not null"):
        if CONDITIONS.get(c)!=days_of(c):R['K300'].append((i,k,p,'확인한 목록에 없는 운행일 글이거나 앱이 다르게 읽음',c))
def _starts(said,R):
    """K303 첫 판의 start_known과 글의 모순"""
    for i,x in said.items():
        e=(x.get('editions') or [{}])[0]
        if not e.get('start_known'):continue
        name=re.escape(x.get('ja') or '');text=[x.get('note') or '',*dict.fromkeys((p.get('src') or {}).get('quote') or '' for p in e.get('paths') or ())]
        # 문장마다 본다: 주소와 날짜에는 마침표 뒤의 빈칸이 없다
        for t in (z for y in text for z in re.split(r'(?<=[.。]) ?(?![0-9a-z])|\[설명\]',y)):
            hit=next((k for k in EARLIER if re.search(k.replace('NAME',name),t)),None)
            if hit and APART not in t:R['K303'].append((i,'앞선 운행을 말하는 글',t.strip()[:120]));break
def _lists(S,m,said,R):
    """K304 정차역 목록의 근거 등급과 의심스러운 꼴. A 정차 간격, B 정차역 급감, C 정차 구멍, D 베낀 목록. 공식 자료나 당시 시각표로 확인한 판(verified_primary)은 보지 않는다.
    백과 단독 판은 까닭(stops_why)이 있어야 받고, 사람이 옮겨 적은 자료에 기댄 판은 옮기다 빠뜨린 것일 수 있어 확인 목록으로만 알린다"""
    kind=dict(tuple(r) for r in m.execute('select id,kind from named_train'));own={}
    for (i,k),(a,b,d,known,rides) in S.rides.items():
        ev=((said.get(i) or {}).get('editions') or [])[k:k+1];ev=ev[0] if ev else {};tier=ev.get('stops_evidence_tier')
        if known and tier not in TIERS:R['K304a'].append((i,k,'정차역을 아는 판인데 근거 등급이 없거나 모르는 값',tier))
        if not known and (tier or ev.get('stops_why')):R['K304a'].append((i,k,'정차역을 모르는 판에 근거 등급이나 까닭이 있음',tier))
        if not known:continue
        gaps=[];passed=set();stops=set()
        for p,_,_,pt,ws,at,sp in rides:
            stops|={S.group[n] for _,n,_ in sp}
            # 그날 서던 역의 차례(부분의 경계는 한 번만)와 자리마다의 거리
            line=[];far=0
            for q,(es,ns) in zip(pt,ws):
                for j,n in enumerate(ns):
                    if j:far+=S.km.get(es[j-1],0)
                    if S.stoppable(q[0],n,a,b) and not (line and line[-1][0]==S.group[n]):line.append((S.group[n],far))
            passed|={g for g,_ in line};here={S.group[n] for _,n,_ in sp};mark=[x for x,(g,_) in enumerate(line) if g in here]
            for x,y in zip(mark,mark[1:]):gaps.append((p,line[x][0],line[y][0],round(line[y][1]-line[x][1],1),y-x-1,frozenset(g for g,_ in line[x:y+1])))
        own[i,k]=(tier,gaps,passed,stops,a,b,ev)
    name=lambda g:sorted(S.kin.get(g,{g}))[0]
    sure=collections.defaultdict(set)      # 확인한 판이 그대로 지나친 구간: 역 → 구간의 역 묶음들
    for tier,gaps,*_ in own.values():
        if tier=='verified_primary':
            for *_,mid in gaps:
                for g in mid:sure[g].add(mid)
    hit=collections.defaultdict(list)
    for (i,k),(tier,gaps,passed,stops,a,b,ev) in own.items():
        if tier=='verified_primary':continue
        if kind.get(i) not in('shinkansen','night'):
            for p,x,y,km,n,_ in gaps:
                if (km>FAR_KM or n>=FAR_STOPS) and not sure[x]&sure[y]:hit[i,k].append(f'A 정차 간격 {name(x)}~{name(y)} {km}km, 통과 {n}역')
        near=[own.get((i,z)) for z in(k-1,k+1)]
        for z in near:
            if not z:continue
            both=passed&z[2];n,o=len(stops&both),len(z[3]&both)
            if o>=5 and o-n>=2 and n<=LESS*o:hit[i,k].append(f'B 정차역 급감 {o}→{n}');break
        if all(near):
            lost=sorted(name(g) for g in (near[0][3]&near[1][3]&passed)-stops)
            if lost:hit[i,k].append('C 정차 구멍 '+' '.join(lost))
    for i in {i for i,_ in own}:
        ks=sorted(k for x,k in own if x==i)
        for _,run_ in itertools.groupby(ks,key=lambda k:(k-ks.index(k),frozenset(own[i,k][3]))):
            run_=list(run_);years=(datetime.date.fromisoformat(min(own[i,run_[-1]][5],day(S.as_of,1)))-datetime.date.fromisoformat(own[i,run_[0]][4])).days/365.25
            if (len(run_)>=COPIES or years>=COPY_YEARS) and all(own[i,k][0]=='wiki_only' for k in run_):
                for k in run_:hit[i,k].append(f'D 베낀 목록 {len(run_)}판 {years:.1f}년')
    for (i,k),(tier,*_,ev) in own.items():
        why=str(ev.get('stops_why') or '').strip();rows=hit.get((i,k))
        if why and not rows:R['K304a'].append((i,k,'걸리는 것이 없는데 까닭이 있음'))
        if rows and not why:R['K304a' if tier not in('verified_transcription','personal_supported') else 'K304b'].append((i,k,tier,*rows))
def _corridors(S,m,R):
    """K301 직통 띠"""
    q=lambda x:[tuple(r) for r in m.execute(x)]
    parts=collections.defaultdict(list);stops=collections.defaultdict(list)
    for i,r,a,b in q('select corridor_id,route_id,from_node,to_node from through_corridor_part order by corridor_id,seq'):parts[i].append((r,a,b))
    for i,k,n in q('select corridor_id,part_seq,node_id from through_corridor_stop order by corridor_id,pos'):stops[i].append((k,n))
    rows=q('select id,tier,direction,valid_from,valid_from_hi,valid_to_lo,confirmed_from,stops_restricted,src from through_corridor');ids={r[0] for r in rows}
    services={i for i, in q('select id from service')}
    for i in sorted(ids&services):R['K301'].append((i,'운행 계통과 같은 ID'))
    for i in sorted((set(parts)|set(stops))-ids):R['K301'].append((i,'띠 줄이 없음'))
    for i,tier,way,f,fh,tl,sure,lim,src in rows:
        # 시작을 모르는 띠는 확인된 첫날부터 기준일까지 내내 다닐 수 있어야 하고, 그 앞의 날은 앱이 「모르는 날」로 본다. 첫날이 없으면 어느 옛날에나 갈아타지 않은 것이 된다
        if bool(f)==bool(sure):R['K301'].append((i,'시작을 모르는데 확인된 첫날이 없음' if not f else '시작을 아는데 확인된 첫날이 또 있음',f,sure))
        pt,sp=parts[i],stops[i];a=fh if f else sure or S.as_of;b=min(tl,day(S.as_of,1));d=day(b,-1)
        if tier not in('A','B') or way not in('both','forward') or 'http' not in (src or ''):R['K301'].append((i,'등급·방향·근거가 없음',tier,way))
        if bool(lim)!=bool(sp):R['K301'].append((i,'정차역이 정해진 띠의 표시와 정차역 줄이 다름',lim,len(sp)))
        if not pt:R['K301'].append((i,'부분이 없음'));continue
        if a>d:R['K301'].append((i,'기간이 비었거나 기준일 뒤',a,d));continue
        for x,y in zip(pt,pt[1:]):
            if z:=S.apart(x,y,a,b):R['K301'].append((i,'부분 사이가 이어지지 않음',x[2],y[1],z))
        ws,bad=S.unroll(pt,d)
        if ws is None:R['K301'].append((i,'그날 갈 수 있는 선로가 없음',*bad));continue
        es=[e for w in ws for e in w[0]];
        # 끝난 운휴(2005년 尼崎 사고)는 흠이 아니다: 앱은 그날 쉬는 칸을 띠가 덮지 않는 것으로 본다. 기준일에도 쉬는 칸은 흠이다.
        # 선로를 옮긴 자리는 봐주지 않는다: 앱은 적힌 계통의 칸으로만 띠를 찾고 옛 선로는 다른 계통이라(칸 이음 edge_link는 팩에 없음) 이설 날로 띠를 나눠 적어야 한다
        # (志摩線 白木–五知 1993-09-11, 2026-12-30). 경계의 날(시작, 이설, 끝 전날)은 기간 전체의 빈틈으로 함께 보인다
        gap=[(e,*z) for e in es for z in S.holes(e,a,b) if z[2]!='suspended' or z[1]>=b]
        if gap:R['K301'].append((i,f'{len(gap)}칸이 다니지 않음',*gap[0]))
        if len(set(es))<len(es):R['K301'].append((i,'같은 칸을 두 번 지남'))
        at,miss=S.place(pt,ws,sp)
        if miss:R['K301'].append((i,'정차역이 띠에 없거나 차례가 다름',*miss))
        for k,n in sp:
            if 0<=k<len(pt) and not S.served(pt[k][0],n,a,b):R['K301'].append((i,'그때 서는 역이 아님',n))
def _alive(S,m,R):
    """K336 정차역으로 적은 노드 자체가 그 기간에 섰는가. K301의 served는 앱처럼 역 묶음으로 보아(옮긴 뒤의 새 자리도 같은 역) 1990년에 끝난 옛 자리를
    2005년에 시작한 띠의 정차역으로 적어도 지나간다(名鉄 尾張横須賀, 2026-12-31). 기간의 일부만 선 노드(기간 가운데 옮긴 역)는 흠이 아니다. 어느 계통에서든 하루라도 서면 된다"""
    q=lambda x:[tuple(r) for r in m.execute(x)]
    days=collections.defaultdict(list)
    for n,a,b in q('select node_id,valid_from_lo,valid_to_hi from route_stop where is_stop=1'):days[n].append((a,b))
    last=day(S.as_of,1)
    for i,k,n,a,b in q("""select s.corridor_id,null,s.node_id,coalesce(c.valid_from_lo,c.confirmed_from),c.valid_to_hi from through_corridor_stop s join through_corridor c on c.id=s.corridor_id
          union all select s.service_id,s.edition,s.node_id,e.valid_from_lo,e.valid_to_hi from service_stop s join service_edition e on e.service_id=s.service_id and e.edition=s.edition
          union all select distinct s.train_id,s.edition,s.node_id,e.valid_from_lo,e.valid_to_hi from named_train_stop s join named_train_edition e on e.train_id=s.train_id and e.edition=s.edition"""):
        # 시작을 모르는 판은 끝(기준일)에 섰는지만 본다
        b=min(b,last);a=a if a and a>'0001-01-01' else day(b,-1)
        if a<b and not any(x<b and y>a for x,y in days[n]):R['K336'].append((i,*(() if k is None else (k,)),n,'그 기간에 선 적이 없는 노드',a,b))
def _same(m,n,said,lanes,R):
    """K302 원본의 모든 칸이 DB에 그대로 있는가. compile이 줄을 빠뜨리거나 칸을 바꿔 적으면 앞의 규칙은 DB만 보아 알 수 없다"""
    q=lambda c,x:[tuple(r) for r in c.execute(x)]
    def match(what,want,got):
        for k in sorted(set(want)|set(got),key=str):
            if want.get(k)!=got.get(k):R['K302'].append((*(k if isinstance(k,tuple) else (k,)),what,want.get(k),got.get(k)))
    def by(c,x,w):
        out={}
        for r in q(c,x):out.setdefault(r[:w] if w>1 else r[0],[]).append(r[w:])
        return out
    E=[(i,k,e) for i,x in said.items() for k,e in enumerate(x['editions'])];P=[(i,k,j,p) for i,k,e in E for j,p in enumerate(e['paths'])]
    match('열차',{i:[(x['kind'],x['cadence'],x['editions'][0]['from'],x['editions'][-1]['to'])] for i,x in said.items()},by(m,'select id,kind,cadence,valid_from,valid_to from named_train',1))
    match('판',{(i,k):[(e['from'],e['to'],e['start_known'],int(all(p['stops'] for p in e['paths'])))] for i,k,e in E},by(m,'select train_id,edition,valid_from,valid_to,start_known,stops_known from named_train_edition',2))
    match('경로',{(i,k,j):[(p['label_ja'],p['label_ko'],p['label_en'],p['direction'],p['condition'],int(p['default']))] for i,k,j,p in P},by(m,'select train_id,edition,path,label_ja,label_ko,label_en,direction,condition,is_default from named_train_path',3))
    match('부분',{(i,k,j):[tuple(z) for z in p['parts']] for i,k,j,p in P if p['parts']},by(m,'select train_id,edition,path,route_id,from_node,to_node from named_train_part order by train_id,edition,path,seq',3))
    match('정차역',{(i,k,j):[tuple(z) for z in p['stops']] for i,k,j,p in P if p['stops']},by(m,'select train_id,edition,path,part_seq,node_id,use from named_train_stop order by train_id,edition,path,pos',3))
    # 근거 글은 통째로 견준다. 주소만 보면 열람일·인용과 까닭(extra·branch·parallel·reverse·suspended)이 빠져도 모른다
    said_=lambda s:s['url']+f" ({s['read_on']} 열람)"+(' '+s['quote'] if s.get('quote') else '')
    def whys(p):return [z['why'] for c in ('extra','branch','parallel') for z in p.get(c) or ()]+[z for z in (p.get('reverse'),) if z]
    match('경로의 근거',{(i,k,j):[(' | '.join([said_(p['src']),*whys(p)]),)] for i,k,j,p in P},by(m,'select train_id,edition,path,src from named_train_path',3))
    match('판의 근거',{(i,k):[(' | '.join(dict.fromkeys(p['src']['url'] for p in e['paths']))+''.join(f" | 운휴 {z['from']}~{z['to']}: {z['why']}" for z in e.get('suspended') or ())+(f" | 앞 판과의 공백: {e['gap_why']}" if e.get('gap_why') else '')
        +(f" | 정차역 근거 등급: {e['stops_evidence_tier']}" if e.get('stops_evidence_tier') else '')+(f" | 정차역 목록의 까닭: {e['stops_why']}" if e.get('stops_why') else ''),)] for i,k,e in E},by(m,'select train_id,edition,src from named_train_edition',2))
    # 날짜 칸의 _lo·_hi는 앱이 견주는 값이다. 원문이 같아도 따로 어긋날 수 있다
    span=lambda x:[tuple(per4(x['from'],x['to']))];LH='valid_from_lo,valid_from_hi,valid_to_lo,valid_to_hi'
    match('열차의 기간',{i:span({'from':x['editions'][0]['from'],'to':x['editions'][-1]['to']}) for i,x in said.items()},by(m,f'select id,{LH} from named_train',1))
    match('판의 기간',{(i,k):span(e) for i,k,e in E},by(m,f'select train_id,edition,{LH} from named_train_edition',2))
    match('띠의 기간',{i:span(x) for i,x in lanes.items()},by(m,f'select id,{LH} from through_corridor',1))
    match('이름',{(i,l):[(x[l],x['kana'] if l=='ja' else None)] for i,x in said.items() for l in('ja','ko','en')},by(n,"select entity_id,lang,text,kana from name where entity_type='named_train'",2))
    def _is_wikipedia(url):
        host=(urllib.parse.urlparse(url).hostname or '').lower()
        return host=='wikipedia.org' or host.endswith('.wikipedia.org')
    match('이름의 출처',{(i,l):[(x[l+'_source'],)] for i,x in said.items() for l in('ko','en')}|{(i,'ja'):[('wikipedia' if _is_wikipedia(x['name_src']['url']) else 'official',)] for i,x in said.items()},by(n,"select entity_id,lang,source from name where entity_type='named_train'",2))
    match('별칭',{i:sorted((a['lang'],a['text'],a['kind']) for a in x['aliases']) for i,x in said.items() if x['aliases']},{i:sorted(v) for i,v in by(n,"select entity_id,lang,text,kind from alias where entity_type='named_train'",1).items()})
    match('띠',{i:[(x['tier'],x.get('direction','both'),x['from'],x['to'],x.get('confirmed_from'),int(bool(x['stops'])))] for i,x in lanes.items()},by(m,'select id,tier,direction,valid_from,valid_to,confirmed_from,stops_restricted from through_corridor',1))
    match('띠의 부분',{i:[tuple(z) for z in x['parts']] for i,x in lanes.items()},by(m,'select corridor_id,route_id,from_node,to_node from through_corridor_part order by corridor_id,seq',1))
    match('띠의 정차역',{i:[tuple(z) for z in x['stops']] for i,x in lanes.items() if x['stops']},by(m,'select corridor_id,part_seq,node_id from through_corridor_stop order by corridor_id,pos',1))
    match('띠의 근거',{i:[(' | '.join((s.get('url') or s['doc'])+f" ({s.get('as_of') or ''})"+(' '+s['finding'] if s.get('finding') else '')+(f" 「{s['quote']}」" if s.get('quote') else '') for s in x['src']),)] for i,x in lanes.items()},by(m,'select id,src from through_corridor',1))
    # 통과역이 있는 띠에 정차역이 없으면 통과역에서도 한 번에 탄 것이 된다
    for i,x in lanes.items():
        if set(x)-LANE:R['K302'].append((i,'감사가 모르는 칸',sorted(set(x)-LANE)))
        if x['skips_stations'] and not x['stops']:R['K302'].append((i,'통과역이 있는 띠인데 정차역이 없음'))
def run(m,n,source,lanes,as_of,only=None):
    """[(K번호, 제목, 지적 줄, 단계)]. 단계는 err(엄격 빌드가 멈춤)·warn(기준선보다 늘면 멈춤)·info(알리기만). source는 named_trains.json, lanes는 through_corridors.json의 내용(까닭 칸과 원본 대조)"""
    S=Rails(m,as_of);R=collections.defaultdict(list);said={x['id']:x for x in source['rows']}
    _trains(S,m,said,R,only);_names(S,m,n,said,R);_starts(said,R);_lists(S,m,said,R);_corridors(S,m,R);_alive(S,m,R);_same(m,n,said,{x['id']:x for x in lanes['rows']},R)
    return [(k,t,R.get(k,[]),LEVEL.get(k,'err')) for k,t in TITLES.items()]
def load(name='named_trains.json'):
    with open(os.path.join(ROOT,'data','overrides',name),encoding='utf-8') as f:return json.load(f)
if __name__=='__main__':
    B=sys.argv[1] if len(sys.argv)>1 else os.path.join(ROOT,'build')
    m=sqlite3.connect(f"file:{os.path.join(B,'master.sqlite')}?mode=ro",uri=True);n=sqlite3.connect(f"file:{os.path.join(B,'names.sqlite')}?mode=ro",uri=True)
    bad=0
    for k,t,rows,lvl in run(m,n,load(),load('through_corridors.json'),m.execute("select value from pack_meta where key='as_of'").fetchone()[0]):
        bad+=len(rows) if lvl=='err' else 0;print(k,t,len(rows),'' if lvl=='err' else f'({lvl})')
        for r in rows[:12]:print('   ',*r)
    sys.exit(1 if bad else 0)
