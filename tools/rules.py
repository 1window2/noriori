# -*- coding: utf-8 -*-
# 생성기·컴파일·감사·점검 도구가 함께 쓰는 규칙 값(기준일, 보정 파일 읽기, 거리 식, 문턱, 선로 방식 묶음). 같은 뜻이어야 하는 값은 여기 하나에만 둔다
# (9회차 A12: compile·gen_wiki·gen_source·gen_n05도 여기 것을 쓴다. 도구마다 따로 식·리터럴을 두지 않는다)
import json,os,re,math,unicodedata
from lib import ROOT,lohi,per4,MAXD
_AS=json.load(open(os.path.join(ROOT,'data','overrides','as_of.json'),encoding='utf-8'))
# 기록 기준일 (DESIGN §4.6). 판 정보(as_of.json)의 floor_date
FLOOR=_AS.get('floor_date') or '1950-01-01'

# ---- 보정 파일
_OVR={}
def ovr(f):
    """data/overrides의 JSON 하나. 한 번만 읽는다"""
    if f not in _OVR:_OVR[f]=json.load(open(os.path.join(ROOT,'data','overrides',f),encoding='utf-8'))
    return _OVR[f]

# ---- 읽기 추적 (9회차 규칙 정리 2026-12-04). 이름·읽기 손 표는 열쇠가 맞는 대상이 없어도 조용히 넘어가 쓰이지 않는 행이 쌓였다
# (kana·kana_est·old_names·old_names_kana에 「이름이 DB에 없음」「읽기가 안 붙음」 행). 생성기·컴파일이 이 표들을 Traced로 감싸 값을 찾은 열쇠를 적고,
# 끝에서 trace_dump로 data/candidates/override_read_<도구>.json에 낸다. audit_db가 생성을 돌린 빌드에서 모아 「한 번도 읽지 않은 열쇠」를 오류로 센다
class Traced(dict):
    """읽은 열쇠를 적는 사전. get·[]로 값을 찾은 열쇠만 적는다(돌며 읽기·통째 복사·in은 적지 않는다)"""
    def __init__(self,*a,**k):
        super().__init__(*a,**k);self.read=set()
    def __getitem__(self,k):
        v=super().__getitem__(k);self.read.add(k);return v
    def get(self,k,d=None):
        if dict.__contains__(self,k):
            self.read.add(k);return dict.__getitem__(self,k)
        return d
def trace_dump(tool,read):
    """read: {보정 파일 이름: 읽은 열쇠들}. 그 파일의 열쇠 꼴 그대로(글자열) 적는다"""
    d=os.path.join(ROOT,'data','candidates');os.makedirs(d,exist_ok=True)
    json.dump({f:sorted(v) for f,v in read.items()},open(os.path.join(d,f'override_read_{tool}.json'),'w',encoding='utf-8'),ensure_ascii=False,indent=0)
# 읽기 추적으로 쓰임을 보는 표(파일 → 열쇠를 읽는 도구). 여기 있는 파일은 모든 열쇠가 적어도 한 도구에서 읽혀야 한다
TRACED_FILES={'kana.json':('gen_source','gen_extra'),'kana_est.json':('gen_source','gen_extra'),'old_names.json':('gen_source',),'old_names_kana.json':('gen_source','compile'),
              'lines_kana.json':('gen_source',),'lines_ko.json':('gen_source',),'operators_ko.json':('gen_source',),'names_ko.json':('gen_source',)}

# ---- 노선 표시 이름 표 (data/overrides/lines_ja.json·lines_en.json, 9회차 규칙 정리 2026-12-04, data/README.md 「사례 행 대신 규칙이 내는 값」)
# 표는 「가족|종류」 묶음의 머리(prefix)와 노선마다 통째로 적은 이름(lines) 둘이다. 같은 가족·종류 노선은 사업자 머리가 같고 뒤는 원래 이름 그대로라
# (山陽電気鉄道 + 網干線), 전에는 노선마다 「머리 + 원래 이름」을 통째로 적던 행(일본어 468, 영어 233)을 머리 195·126개로 줄였다. 새 노선이 그 묶음에 들어오면 같은 머리가 붙는다.
# 맞춰 본 자료: 접기 전 표의 값과 펼친 값이 노선마다 글자까지 같았다
# (접은 행의 원문: docs/research/removed-override-rows.md).
# 컴파일(이름 바꾸기·머리 맞춤)과 생성기(노선 옛 이름이 지금 표시 이름과 같은지)가 같은 사전을 보도록 펼치기는 여기 하나에만 둔다
# 사업자 이름과 노선 이름의 겹침을 가리는 일반 낱말. 이 낱말만 겹치는 것은 겹말이 아니다(四国ケーブル八栗ケーブル, 会津鉄道会津線: §9.3 「사업자 짧은 이름 + 노선 이름」)
OP_GENERIC=re.compile(r'^(?:鉄道|電鉄|電気鉄道|電気軌道|軌道|電車|鋼索線|鋼索鉄道|ケーブル|ケーブルカー|ロープウェイ|モノレール|ライン|レール|交通|新交通|高速鉄道|高速|鉄道線|線|本線|支線|バス|登山鉄道|観光鉄道)$')
# 사업자 종류 낱말. 사업자·노선 이름이 이것으로 끝나는 토막을 함께 가지면 같은 이름을 두 번 적은 것이다 (감사 K235와 같은 기준)
OP_KIND=re.compile(r'(?:鉄道|電鉄|軌道|ケーブル|ライン|レール|バス|新交通|モノレール|ロープウェイ)$')
def _op_lcs(a,b):
    """두 글의 가장 긴 공통 토막"""
    best=''
    for i in range(len(a)):
        for j in range(i+len(best)+1,len(a)+1):
            if a[i:j] in b:best=a[i:j]
            else:break
    return best
def join_operator(op,line,lang):
    """사업자 짧은 이름 + 노선 이름 (DESIGN §9.3). 노선 이름에 사업자 이름이 이미 들어 있으면 겹쳐 적지 않는다(10-2회차 C4):
    ① 노선 이름이 사업자 이름으로 시작하면 노선 이름만(岳南鉄道 + 岳南鉄道線 → 岳南鉄道線, 東京臨海新交通 + 東京臨海新交通臨海線)
    ② 사업자 이름 끝과 노선 이름 앞이 겹치면 한 번만(名古屋ガイドウェイバス + ガイドウェイバス志段味線 → 名古屋ガイドウェイバス志段味線, IGRいわて銀河鉄道線)
    ③ (일본어) 사업자 종류 낱말(OP_KIND)로 끝나는 네 글자 이상 토막을 함께 가지면 노선 이름만(舞浜リゾートライン + ディズニーリゾートライン, 宇都宮芳賀ライトレール線).
       지명만 겹치는 관례 이름(秋田内陸縦貫鉄道秋田内陸線·東葉高速鉄道東葉高速線)은 그대로
    한국어·영어는 낱말 단위로 ①·②만 본다"""
    sep='' if lang=='ja' else ' '
    o,l=(op or '').strip(),(line or '').strip()
    if not o:return l
    if not l:return o
    if lang=='ja':
        if l.startswith(o):return l
        for k in range(min(len(o),len(l)),2,-1):
            if o.endswith(l[:k]) and not OP_GENERIC.match(l[:k]):return o+l[k:]
        c=_op_lcs(o,l)
        if len(c)>=4 and OP_KIND.search(c) and OP_KIND.sub('',c):return l
        return o+l
    ow,lw=o.split(),l.split()
    if l==o or l.startswith(o+' ') or (lw[:len(ow)]==ow) or (l.startswith(o) and len(lw)>=len(ow) and ' '.join(lw[:len(ow)-1])==' '.join(ow[:-1]) and lw[len(ow)-1].startswith(ow[-1])):return l
    for k in range(min(len(ow),len(lw)),0,-1):
        if ow[-k:]==lw[:k] and not OP_GENERIC.match(' '.join(lw[:k])) and len(' '.join(lw[:k]))>=4:return ' '.join(ow+lw[k:])
    return o+sep+l
def line_display(lang,fam,raw):
    """표시 이름 표를 {노선 ID: 표시 이름}으로 편다. fam: {노선 ID: (가족, 종류)}, raw: {노선 ID: [기간 없는 지금 이름 행의 글자들]}.
    돌려주는 것: (펼친 사전, 머리로 나오는 값과 같은 노선 행, 맞는 노선이 없는 머리, 원래 이름이 여럿이라 못 편 노선). 노선 행이 머리보다 앞선다"""
    d=ovr(f'lines_{lang}.json');sep='' if lang=='ja' else ' '
    out=dict(d['lines']);same=[];amb=[];hit=set()
    for l,(f,t) in fam.items():
        p=d['prefix'].get(f'{f}|{t}')
        if p is None:continue
        hit.add(f'{f}|{t}')
        r=raw.get(l) or []
        if len(r)!=1:
            if len(r)>1 and l not in out:amb.append(l)
            continue
        v=join_operator(p,r[0],lang)
        # 사업자 이름이 이미 노선 이름에 들어 있어 원래 이름 그대로면 펴지 않는다(ディズニーリゾートライン)
        if v==r[0] and l not in out:continue
        if l not in out:out[l]=v
        elif out[l]==v:same.append(l)
    return out,same,sorted(set(d['prefix'])-hit),amb

# ---- 날짜. 범위([A..B])·달·해 날짜는 글자로 크기를 잴 수 없다. 반드시 lohi로 읽는다
def dlo(v,empty='0000-01-01'):
    """가장 이른 날. 빈 값은 열린 시작"""
    return empty if v is None else lohi(v)[0]
def dhi(v):
    """가장 늦은 날. 빈 값과 ongoing은 열린 끝"""
    return MAXD if v in (None,'ongoing') else lohi(v)[1]
def ivl(f,t):
    """EDTF 기간 (시작 가장 이른 날, 시작 가장 늦은 날, 끝 가장 이른 날, 끝 가장 늦은 날). 빈 쪽은 열린 끝. 읽을 수 없으면 None"""
    try:return per4(f or None,t or None)
    except ValueError:return None
def may(p,q):
    """두 기간이 겹칠 수 있는가"""
    return bool(p and q) and p[0]<q[3] and q[0]<p[3]
def must(p,q):
    """두 기간이 확실히 겹치는가"""
    return bool(p and q) and p[1]<q[2] and q[1]<p[2]
def ended_before_floor(to):
    """기록 기준일 전에 끝났는가 (끝날은 그날부터 없음)"""
    return dhi(to)<=FLOOR
# 모호한 날짜 머리말 (10회차 결정 3-5b, DESIGN §5.4). 위키 연혁·年表의 「1960年頃」「1970年以前」「1985年以降」「時期不詳」을
# 적힌 해·달로 확정해 읽지 않고 범위로 바꾼다. 개칭 날짜(gen_renames)와 年表의 폐지·휴지 날짜(gen_wiki)가 이 함수 하나를 쓴다
_FZD=re.compile(r'(\d{4})年(?:\s*[（(][^）)]*[）)])?\s*(?:(\d{1,2})月(?:\s*(\d{1,2})日)?)?')
# 날짜 바로 뒤에 붙는 꼬리말
FUZZY_TAIL=re.compile(r'^\s*(?:頃|ごろ|以前|以降|以後|までに|まで)')
# 날짜를 모른다는 말(해까지 모름)과 달·날만 모른다는 말
_FZU=re.compile(r'(?:時期|年月日|年代|日付|期日|年)は?(?:不明|不詳)|^\s*(?:不明|不詳)')
_FZMD=re.compile(r'月日は?(?:不明|不詳)')
# 날짜 없는 줄의 머리말이 날짜를 달리 말하는가(꼬리말이나 날짜 모름). 맞으면 그 머리말을 fuzzy_date로 읽는다
FUZZY_WORD=re.compile(r'頃|ごろ|以前|以降|以後|まで|(?:時期|年月日|年代|日付|期日|年|月日)は?(?:不明|不詳)|^\s*(?:不明|不詳)')
def fuzzy_date(text,y=None,mo=None,d=None):
    """날짜 머리말 글 → EDTF. y(·mo·d)를 주면 날짜는 그 값이고 글에서는 꼬리말만 읽는다(날짜를 이미 읽었거나 앞 줄의 해를 물려받은 머리말).
    以前·まで = [..x](x는 적힌 해·달·날의 마지막 날), 以降·以後 = [x..](x는 첫날), 「A年 - B年頃」 = [A..B], 頃·ごろ = 그 해·달(날까지 적힌 頃은 그 달),
    月日不明 = 그 해, 날짜가 없거나 해까지 모른다는 글(時期不詳·年月日不明) = None. 꼬리말이 없으면 적힌 날짜 그대로다"""
    text=text or '';norm=unicodedata.normalize('NFKC',text)
    if y is None:
        # 「1970年代」는 그 10년 어느 해다. 1970년으로 읽지 않는다
        m=re.search(r'(\d{3})0年代',norm)
        if m:return m.group(1)+'X-XX-XX'
        m=_FZD.search(norm)
        if not m:return None
        y,mo,d=m.groups()
    elif _FZU.search(text) and not re.search(r'\d{4}年|\d{1,2}月',norm):return None
    if _FZMD.search(text):mo=d=None
    v=y+'-'+(f'{int(mo):02d}' if mo else 'XX')+'-'+(f'{int(d):02d}' if d else 'XX')
    if re.search(r'以前|まで',text):return f'[..{lohi(v)[1]}]'
    if re.search(r'以降|以後',text):return f'[{lohi(v)[0]}..]'
    m=re.search(r'(\d{4})年\s*[-–~～]\s*(\d{4})年(?:頃|ごろ)',text)
    if m:return f'[{m.group(1)}-01-01..{m.group(2)}-12-31]'
    if d and re.search(r'頃|ごろ',text):return v[:8]+'XX'
    return v
def date_key(d):
    """개칭 사슬에서 날짜를 줄 세우는 열쇠. 범위는 적힌 날([A..B]·[A..]는 A, [..B]는 B), 그 밖은 모르는 자리를 0으로 둔 글자(달·해만 아는 날짜가 그달·그해의 어느 날보다 앞선다)"""
    if not d:return ''
    if not d.startswith('['):return d.replace('X','0')
    return lohi(d)[1] if d.startswith('[..') else lohi(d)[0]

# ---- 선로 방식 묶음 (compile·감사가 함께 읽는다, DESIGN §2.9). 철도·지하철·노면전차는 같은 바퀴·레일 방식이라 궤간이 같으면 이어질 수 있다
SYSCLS={'rail':'rail','subway':'rail','tram':'rail','third_rail':'third_rail','agt':'agt','monorail':'monorail','maglev':'maglev','linear':'linear','cable':'cable','rubber_guided':'rubber_guided','guideway_bus':'guideway_bus','trolley':'trolley','bus':'bus'}
def turn_limit(type_a,type_b):
    """이어짐으로 보는 가장 작은 선형 각(도). 노면전차끼리는 길모퉁이에서 꺾여 이어지므로 되돌아가는 각만 뺀다. 75와 30의 측정 근거는 기록에 없다 (compile sharp_c·gen_wiki sharp가 이 함수를 부른다)"""
    return 30 if type_a==type_b=='tram' else 75

# ---- 이름. 글자만 다른 같은 이름(이체자)과 역 꼬리
# 글자 대응 표와 함수는 lib의 한 벌이다 (10회차 G3-09)
def way_of(seq,a,b,closed=False):
    """역 차례 seq에서 a로부터 b가 아래쪽(1)인가 위쪽(-1)인가. 없는 역, 같은 역, 닫힌 순환은 말할 수 없다(0)"""
    if closed or a not in seq or b not in seq or a==b:return 0
    return 1 if seq.index(b)>seq.index(a) else -1
def service_turns(parts,halts,way):
    """운행 계통의 판 하나가 이웃한 부분 사이에서 노선을 갈아타는 자리. (들어온 노선, 그 노선의 역, 들어온 쪽, 나간 노선, 그 노선의 역, 나간 쪽, 그 역에 서는가)를 두 방향 모두 낸다.
    parts: (노선 계통, 시작 역, 끝 역) 목록(못 찾은 부분은 None), halts(역): 그 판이 그 역에 서는가, way(계통, 역, 역): 쪽(way_of)"""
    for p,q in zip(parts,parts[1:]):
        if not p or not q or p[0]==q[0]:continue
        for (rx,a,x),(ry,y,b) in ((p,q),((q[0],q[2],q[1]),(p[0],p[2],p[1]))):
            i_,o_=way(rx,x,a),way(ry,y,b)
            if i_ and o_:yield rx,x,i_,ry,y,o_,halts(x)
def passed_turns(turns):
    """service_turns의 자리 가운데 그리로 간 판이 모두 서지 않고 지나가는 곳. 열차는 서지 않는 역에서 방향을 바꿀 수 없으므로 선형 각이 날카로워도
    되돌아가는 이음이 아니다(田端 湘南新宿ライン: 田端信号場에서 中里トンネル로 곧게 이어지고 역에는 닿지 않음). 스위치백 표식(compile)과 감사 K68a·K68b·K196·K197이 함께 쓴다"""
    turns=list(turns);return {t[:6] for t in turns}-{t[:6] for t in turns if t[6]}

import lib as _lib
def variants(s):
    """표기 차이만 있는 글자를 하나로. 감사의 대조는 한 노선·한 역 안이라 「の」·「ノ」도 같게 본다 (lib.variants no=True)"""
    return _lib.variants(s,no=True)
STOP_TAIL=re.compile(r'(仮乗降場|臨時乗降場|仮停車場|仮停留場|臨時駅|仮駅|乗降場|停留場|停留所|停車場|電停|信号場|信号所|駅)$')
# 임시역 표식 이름(stop_status name)의 꼬리
MARK_TAIL=re.compile(r'(.+?)(仮乗降場|臨時乗降場|乗降場|仮停車場|仮駅|臨時駅)')

# ---- 거리
def dist_m(lat1,lon1,lat2,lon2):
    """두 점 사이 거리(m)"""
    p1,l1,p2,l2=map(math.radians,(lat1,lon1,lat2,lon2))
    h=math.sin((p2-p1)/2)**2+math.cos(p1)*math.cos(p2)*math.sin((l2-l1)/2)**2
    return 6371000*2*math.asin(math.sqrt(h))
def hav(a,b):
    """두 (위도, 경도) 사이 거리(km)"""
    return dist_m(a[0],a[1],b[0],b[1])/1000
# 위도 1도의 길이(m). dist_m과 같은 지구 반지름
M_PER_DEG=6371000*math.pi/180
def plane(lat):
    """그 위도에서 (경도 1도, 위도 1도)의 길이(m). 가까운 점들을 평면에 놓고 선분 투영·수선 거리를 잴 때만 쓴다(두 점 거리는 dist_m)"""
    return (M_PER_DEG*math.cos(math.radians(lat)),M_PER_DEG)
# ---- 칸에 끼운 분기점의 선형 나누기 (data/overrides/edge_insert.json). 컴파일(c1_overrides)과 지도 타일(gen_tiles)이 같은 계산을 쓴다.
# 11회차 1차 전수 점검 D2: gen_tiles가 원본 선형을 그대로 읽어 나눈 칸(e_0966xx)은 rail.pmtiles에 없고 원래 칸이 나누기 전 길이로 통째 그려졌다
def proj_frac(coords,pt):
    """선형 위에서 점에 가장 가까운 자리: (수선 거리 m, 길이 비율, 선분 번호, 그 자리 (경도, 위도))"""
    seg=[];tot=0.0;kx,ky=plane(pt[1])
    for (x1,y1),(x2,y2) in zip(coords,coords[1:]):
        L=math.hypot((x2-x1)*kx,(y2-y1)*ky);seg.append(L);tot+=L
    best=(1e18,0.0,0,(coords[0][0],coords[0][1]))
    acc=0.0
    for i,((x1,y1),(x2,y2)) in enumerate(zip(coords,coords[1:])):
        dx,dy=(x2-x1)*kx,(y2-y1)*ky;L2=dx*dx+dy*dy
        t=0.0 if L2==0 else max(0.0,min(1.0,((pt[0]-x1)*kx*dx+(pt[1]-y1)*ky*dy)/L2))
        px,py=x1+(x2-x1)*t,y1+(y2-y1)*t
        d=math.hypot((pt[0]-px)*kx,(pt[1]-py)*ky)
        if d<best[0]:best=(d,(acc+seg[i]*t)/tot if tot else 0.0,i,(px,py))
        acc+=seg[i]
    return best
def split_coords(coords,i,p):
    """선분 i 위의 자리 p에서 좌표 목록을 앞(a–끼운 노드)·뒤(끼운 노드–b) 둘로 나눈다"""
    return coords[:i+1]+[[p[0],p[1]]],[[p[0],p[1]]]+coords[i+1:]
def insert_point(coords,node_pt,others):
    """끼우는 분기점에서 원본 칸을 나눌 자리(proj_frac 결과). 그 노드에서 끝나는 다른 칸의 선 끝(others)이 원본 선형에서 1 m 안에 있으면
    그 끝을 선형 위로 내린 자리(여럿이면 노드 투영 자리에 가장 가까운 것), 없으면 노드 좌표를 선형 위로 내린 자리.
    선형 생성(gen_geometry 3e 분기점 합류)이 갈라지는 노선의 끝을 본선 위 한 점으로 모으므로, 나누는 자리도 그 점이어야 지도에서 세 칸이 한 점에서 만난다 (11회차 F2)"""
    d0=proj_frac(coords,node_pt);best=None
    for p in others:
        r=proj_frac(coords,p)
        if r[0]<=1.0 and (best is None or abs(r[1]-d0[1])<best[0]):best=(abs(r[1]-d0[1]),r)
    return best[1] if best else d0
def frac_point(coords,fr):
    """선형 길이의 fr(0~1) 비율 자리: proj_frac과 같은 꼴 (0, 비율, 선분 번호, (경도, 위도))"""
    kx,ky=plane(coords[0][1]);seg=[math.hypot((x2-x1)*kx,(y2-y1)*ky) for (x1,y1),(x2,y2) in zip(coords,coords[1:])]
    want=sum(seg)*fr;acc=0.0
    for i,L in enumerate(seg):
        if acc+L>=want or i==len(seg)-1:
            t=0.0 if L==0 else max(0.0,min(1.0,(want-acc)/L));(x1,y1),(x2,y2)=coords[i],coords[i+1]
            return (0.0,fr,i,(x1+(x2-x1)*t,y1+(y2-y1)*t))
        acc+=L
def edge_insert_at(x,has_pos):
    """자리를 모르는 역을 끼우는 행의 at(나눌 비율, 0~1). 좌표가 있으면 None. 좌표가 있는데 at을 적거나 둘 다 없으면 멈춘다: 어느 쪽으로 나눴는지 흐려진다"""
    at=x.get('at')
    if has_pos==(at is not None) or (at is not None and not 0<at<1):raise SystemExit(f"edge_insert: 끼울 노드에 좌표나 at(0~1) 가운데 하나만 있어야 합니다: {x.get('node')} {x.get('edge')}")
    return at
def edge_insert_id(x):
    """끼우기 행 x가 만드는 뒤쪽 칸의 ID. 행의 new_edge에 적혀 있다(ID 잠금 때 행에 적음, data/ids.lock의 edge_insert).
    전에는 행 차례(k번째 → e_0966kk)로 매겨 앞에 행을 더하면 뒤 번호가 밀렸다"""
    n=x.get('new_edge')
    if not n or not re.fullmatch(r'e_\d{6}',n):raise SystemExit(f"edge_insert: 끼우기 행에 new_edge(뒤쪽 칸 ID)가 없거나 꼴이 틀립니다: {x.get('node')} {x.get('edge')}")
    return n
def edge_insert_geo(geo,pos,ends):
    """끼우기 행마다 {원래 칸: 앞 조각, 새 칸: 뒤 조각}. geo: 칸 -> 원본 선형 행(load_geo), pos: 노드 -> (경도, 위도), ends: 칸 -> (앞 노드, 뒤 노드)(컴파일한 DB).
    컴파일이 행 차례대로 번호를 매기므로 같은 차례로 다시 센다. DB의 칸 끝이 행과 맞지 않으면(번호가 밀림) 멈춘다"""
    out={}
    for x in ovr('edge_insert.json')['rows']:
        if x.get('merge'):continue
        old,nd,new=x['edge'],x['node'],edge_insert_id(x)
        if ends.get(old,(None,None))[1]!=nd or ends.get(new,(None,None))[0]!=nd:raise SystemExit(f'edge_insert: {old}·{new}의 끝이 끼운 노드 {nd}와 맞지 않습니다(컴파일 번호와 어긋남)')
        g=geo.get(old)
        if not g:raise SystemExit(f'edge_insert: {old} 선형이 없습니다')
        at=edge_insert_at(x,nd in pos)
        oth=[(out.get(e_) or geo[e_])['coords'][0 if ab_[0]==nd else -1] for e_,ab_ in sorted(ends.items()) if nd in ab_ and e_ not in (old,new) and (e_ in out or e_ in geo)]
        _,_,i,p=insert_point(g['coords'],pos[nd],oth) if at is None else frac_point(g['coords'],at)
        a,b=split_coords(g['coords'],i,p)
        out[old]=dict(g,coords=a);out[new]=dict(g,edge=new,coords=b)
    return out
# 같은 역·환승 문턱(m). same_group: 다른 사업자인데 이름만 같은 묶음, name: 환승 후보로 보는 거리·노드를 확인할 거리(환승의 근거는 아님) (compile hub_rule·_far, audit K205가 이 값을 읽는다)
NEAR={'same_group':400,'name':500}

# ---- 선로 연결 없음 판정 (hand_tables JUNCTION_NOT·NOCONT)
def junction_not(tables,group=lambda x:x):
    """(묶음, 노선, 노선) → 연결 없음 기간들 [(시작, 끝)]. 노선 단위 행만이다(계통 한정 행은 그 계통의 연결에만 건다)"""
    out={}
    for x in (tables.get('JUNCTION_NOT') or {}).get('값',[]):
        if not x.get('line') or not x.get('other') or x.get('route') or x.get('other_route'):continue
        for a,b in ((x['line'],x['other']),(x['other'],x['line'])):
            out.setdefault((group(x.get('at')),a,b),[]).append((dlo(x.get('from')),dhi(x.get('to'))))
    return out
def covers(spans,f,t):
    """기간들이 [f, t)를 빈틈없이 덮는가"""
    cur=f
    for a,b in sorted(spans):
        if a>cur:break
        cur=max(cur,b)
    return cur>=t
def ivs_union(iv):
    """기간 [a, b)들의 합집합. 겹치거나 맞닿은 것은 하나로, 빈 것은 버린다"""
    out=[]
    for a,b in sorted(iv):
        if a>=b:continue
        if out and a<=out[-1][1]:out[-1]=(out[-1][0],max(out[-1][1],b))
        else:out.append((a,b))
    return out
def name_days(rows,line,route):
    """이름 행 (노선, 계통, 시작, 끝) 가운데 그 노선·계통에서 쓰는 행의 기간. 노선이나 계통이 빈 행은 어디서나 쓰고, 적힌 행은 그 노선·계통에서만 쓴다"""
    return [(a,b) for l,r,a,b in rows if l in (None,line) and r in (None,route)]
def ivs_minus(A,B):
    """A 기간들에서 B(합집합)를 뺀 토막들"""
    out=[]
    for a,b in A:
        cur=a
        for c,d in ivs_union(B):
            if d<=cur or c>=b:continue
            if c>cur:out.append((cur,c))
            cur=max(cur,d)
        if cur<b:out.append((cur,b))
    return out
