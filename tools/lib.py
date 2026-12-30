# -*- coding: utf-8 -*-
# noriori 데이터 파이프라인 공용 함수
import collections,functools,json,math,os,re,unicodedata,hashlib
from decimal import Decimal as _Dec,ROUND_HALF_UP as _HUP
ROOT=os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC=os.path.join(ROOT,'data','source')
IMP=os.path.join(ROOT,'data','imports')
CAND=os.path.join(ROOT,'data','candidates')
BUILD=os.path.join(ROOT,'build')
# 이 판의 기준일. 실행한 날에 따라 값이 달라지지 않게 입력으로 둔다. 새 판을 낼 때 손으로 올린다
AS_OF=json.load(open(os.path.join(ROOT,'data','overrides','as_of.json'),encoding='utf-8'))['as_of']
# 출처 스위치 (data/sources.json). 뼈대 출처를 끄면 멈춘다
SOURCES=json.load(open(os.path.join(ROOT,'data','sources.json'),encoding='utf-8'))['sources']
for _k,_v in SOURCES.items():
    if _v.get('required') and not _v['on']:raise SystemExit(f'뼈대 출처 {_k}는 끌 수 없습니다. 대체 출처를 마련한 뒤 data/sources.json에서 required를 고치세요')
# 사람이 읽은 좌표(hand)는 켜고 끄는 출처가 아니다. 목록에 없는 다른 이름은 오기이므로 그대로 멈춘다
def source_on(k):return k=='hand' or SOURCES[k]['on']
# 손으로 적은 보정 표. 표마다 설명과 값이 있다
HT={k:v['값'] for k,v in json.load(open(os.path.join(ROOT,'data','overrides','hand_tables.json'),encoding='utf-8'))['tables'].items()}
# 판 번호. 앱은 같은 판이면 받아 둔 팩을 그대로 쓰므로, 값이 바뀌면 반드시 올린다
EDITION=json.load(open(os.path.join(ROOT,'data','overrides','as_of.json'),encoding='utf-8'))['edition']

# 이름 대조용 글자 대응 한 벌: 이체자·구자체·작은 가나. 이름을 견주는 정규화(znorm, rules.variants, 생성기·감사의 대조 함수)는 이 표로 글자를 맞춘다(후보만 내는 n05_history.norm은 따로).
# 방향에는 뜻이 없다(두 이름이 같은 표를 지나면 같은 글자가 된다). 표가 여러 벌이면 한쪽만 맞추는 글자가 생긴다(gen_n05 sn의 ヵ → カ, 10회차 G3-09)
VARIANTS=(('ヶ','ケ'),('ヵ','ケ'),('ｹ','ケ'),('之','ノ'),('﨑','崎'),('髙','高'),('塚','塚'),('槇','槙'),('渕','淵'),('澤','沢'),('濱','浜'),('瀧','滝'),('條','条'),('龍','竜'),('驛','駅'),('國','国'),('會','会'),('櫻','桜'),('廣','広'),('德','徳'),('諌','諫'),('萠','萌'))
# 한 노선·한 사업자 안에서 견줄 때만(no=True) 같게 보는 글자. 서로 다른 곳의 역 이름을 견주는 znorm에 넣으면 다른 역이 묶이거나(丸の内·丸ノ内, 日の出·日ノ出)
# 역 자료 이름이 위키 역 목록을 이겨 구간 이력 이름이 어긋나고(耶馬渓線의 耶馬溪), 역 자료와 새로 맞는 역(田口線 田峯 ↔ 위키 田峰)은 노드 열쇠가 바뀌고, 같은 역의 옛 제목 별칭(阿波川島의 川嶋·川島)이 하나로 줄어든다.
# 위키·N05(gen_n05)와 감사가 이 표를 함께 쓴다
LOOSE=(('の','ノ'),('祗','祇'),('嶋','島'),('溪','渓'),('嶌','島'),('薮','藪'),('趾','址'),('峯','峰'),('舘','館'),('邊','辺'),('邉','辺'),('冨','富'),('曾','曽'))
# 찾기 별칭으로만 쓰는 이체자 짝. 이름 대조 정규화(VARIANTS·LOOSE)에는 넣지 않는다(다른 역이 묶일 수 있어서). 국토수치정보(N02) 역 이름·공식 표기가 이 짝만 다르면
# 그 표기로도 찾게 한다(gen_source): 文挾 ↔ 文挟, 小籠通 ↔ 小篭通, 鶯の森 ↔ 鴬の森, 遙堪 ↔ 遥堪 (11회차 1차 전수 점검 D6)
SEARCH_VARIANTS=(('挾','挟'),('籠','篭'),('鶯','鴬'),('遙','遥'))
def variants(s,no=False):
    """표기 차이만 있는 글자를 하나로(NFKC 뒤 VARIANTS). no=True면 LOOSE(「の」·「ノ」 등)도 같게 본다: 한 노선·한 사업자 안에서 견줄 때만 쓴다
    (N05·위키 역 목록 대조, 감사). 서로 다른 곳의 역 이름을 견주는 znorm은 가르지 않으면 다른 역이 묶인다(丸の内·丸ノ内, 日の出·日ノ出)"""
    s=unicodedata.normalize('NFKC',s or '')
    for a,b in VARIANTS:s=s.replace(a,b)
    if no:
        for a,b in LOOSE:s=s.replace(a,b)
    return s
def znorm(n):
    """이름 대조용 정규화. 역·노선 이름의 표기 차이만 지운다"""
    n=unicodedata.normalize('NFKC',n or '').strip()
    n=re.sub(r'[（(]旧.*?[)）]','',n)
    n=re.sub(r'[〈<(（].*?[〉>)）]','',n)
    n=variants(n.split('/')[0].split('／')[0])
    n=n.replace('【旧】','')
    n=re.sub(r'([一二三四五六七八九])丁目',lambda m:str('一二三四五六七八九'.index(m.group(1))+1)+'丁目',n)
    n=re.sub(r'\s+','',n)
    if len(n)>1 and n.endswith('駅'):n=n[:-1]
    return n
def opcore(t):
    """사업자 이름 대조용: 株式会社·괄호 부기·위키 틀·링크 표시·빈칸을 뺀다 (gen_source·gen_extra가 함께 쓴다)"""
    return re.sub(r'株式会社|[（(].*?[)）]|\{\{.*?\}\}|\[\[|\]\]|\s','',unicodedata.normalize('NFKC',t or ''))

ROMA={}
def _r():
    t='''あa いi うu えe おo かka きki くku けke こko さsa しshi すsu せse そso たta ちchi つtsu てte とto なna にni ぬnu ねne のno はha ひhi ふfu へhe ほho まma みmi むmu めme もmo やya ゆyu よyo らra りri るru れre ろro わwa をo んn がga ぎgi ぐgu げge ごgo ざza じji ずzu ぜze ぞzo だda ぢji づzu でde どdo ばba びbi ぶbu べbe ぼbo ぱpa ぴpi ぷpu ぺpe ぽpo ぁa ぃi ぅu ぇe ぉo ゃya ゅyu ょyo ゎwa'''
    for x in t.split():ROMA[x[0]]=x[1:]
    for a,b in (('きゃ','kya'),('きゅ','kyu'),('きょ','kyo'),('しゃ','sha'),('しゅ','shu'),('しょ','sho'),('ちゃ','cha'),('ちゅ','chu'),('ちょ','cho'),('にゃ','nya'),('にゅ','nyu'),('にょ','nyo'),('ひゃ','hya'),('ひゅ','hyu'),('ひょ','hyo'),('みゃ','mya'),('みゅ','myu'),('みょ','myo'),('りゃ','rya'),('りゅ','ryu'),('りょ','ryo'),('ぎゃ','gya'),('ぎゅ','gyu'),('ぎょ','gyo'),('じゃ','ja'),('じゅ','ju'),('じょ','jo'),('ぢゃ','ja'),('ぢゅ','ju'),('ぢょ','jo'),('びゃ','bya'),('びゅ','byu'),('びょ','byo'),('ぴゃ','pya'),('ぴゅ','pyu'),('ぴょ','pyo'),('ふぁ','fa'),('ふぃ','fi'),('ふぇ','fe'),('ふぉ','fo'),('てぃ','ti'),('でぃ','di'),('うぃ','wi'),('うぇ','we'),('うぉ','wo'),('しぇ','she'),('じぇ','je'),('ちぇ','che')):ROMA[a]=b
_r()
def line_mid(pl):
    """꺾은선 [[경도, 위도]…]의 길이(호길이) 50% 지점 [경도, 위도]. 가운데 꼭짓점(pl[len//2])은 두 점짜리 선분에서 끝점이 된다: N02 역의 선분은 열에 여덟이 두 점이라
    그 셈은 승강장 길이의 절반만큼 한쪽으로 치우쳤다. 경도는 가운데 위도의 cos로 줄여 잰다"""
    if len(pl)==1:return pl[0]
    k=math.cos(math.radians(sum(q[1] for q in pl)/len(pl)))
    L=[math.hypot((b[0]-a[0])*k,b[1]-a[1]) for a,b in zip(pl,pl[1:])];h=sum(L)/2
    for a,b,l in zip(pl,pl[1:],L):
        if l and h<=l:return [a[0]+(b[0]-a[0])*h/l,a[1]+(b[1]-a[1])*h/l]
        h-=l
    return pl[-1]
def dround(x,n=1):
    """km 반올림은 사사오입이다. float round()는 15.85를 15.8로 내린다(이진 표현·은행가 반올림). 6자리에서 float 잡음을 먼저 지운다"""
    return None if x is None else float(_Dec(repr(round(x,6))).quantize(_Dec(1).scaleb(-n),rounding=_HUP))
def kata2hira(k):
    return ''.join(chr(ord(c)-0x60) if 'ァ'<=c<='ヶ' else c for c in k)
# 역 문서·Wikidata 읽기에 붙어 오는 역 꼬리 읽기(〇〇えき, 〇〇ていりゅうじょう). 이름 열쇠 읽기는 꼬리 없는 이름의 읽기다
KANA_TAIL=re.compile(r'(えき|かりじょうこうじょう|しんごうじょう|ていりゅうじょう|ていりゅうしょ|じょうこうじょう|でんてい)$')
def kana_core(k):
    """원천 읽기에서 역 꼬리 읽기를 뗀 꼴(히라가나, 빈칸 없음). 생성기의 다섯 자리가 이 함수 하나를 쓴다 (10회차 G3-14).
    꼬리가 없는 원천 읽기에서 이름 자체의 끝 「えき」(植木 うえき·家城 いえき)를 떼는 위험은 그대로다: 그런 역은 지금 모두 역 자료 읽기라 이 길을 타지 않는다"""
    return KANA_TAIL.sub('',kata2hira(k or '').replace(' ',''))
def romaji(k):
    k=kata2hira(unicodedata.normalize('NFKC',k or ''))
    k=re.sub(r'[（(].*?[)）]','',k)
    o=[];i=0;sok=False
    while i<len(k):
        c=k[i]
        if c=='っ':sok=True;i+=1;continue
        if c=='ー':i+=1;continue
        s=k[i:i+2]
        if s in ROMA:r=ROMA[s];i+=2
        elif c in ROMA:r=ROMA[c];i+=1
        else:
            i+=1
            if c.isascii() and c.isalnum():r=c.lower()
            else:continue
        if sok and r:r=('t' if r.startswith('ch') else r[0])+r;sok=False
        o.append(r)
    return ''.join(o)

def edtf(d):
    """노리츠부시·위키 날짜 표기를 EDTF로. 모르면 None"""
    if not d:return None
    d=unicodedata.normalize('NFKC',str(d)).strip()
    if d in('','NULL','null','0000-00-00','?'):return None
    if re.match(r'^\d{4}-(\d\d|XX)-(\d\d|XX)$',d) and 'X' in d:return d
    # 손 대조 표의 범위 날짜(士別軌道 여객 끝 1955年度 [1955-04-01..1956-03-31])는 그대로 둔다
    if re.match(r'^\[\d{4}-\d\d-\d\d\.\.\d{4}-\d\d-\d\d\]$',d):return d
    m=re.match(r'^(\d{4})-(\d{2})-(\d{2})',d)
    if m:
        y,mo,da=m.groups()
        if mo=='00':return f'{y}-XX-XX'
        if da=='00':return f'{y}-{mo}-XX'
        return f'{y}-{mo}-{da}'
    m=re.match(r'^(\d{4})-(\d{2})$',d)
    if m:return f'{m.group(1)}-{m.group(2)}-XX'
    m=re.match(r'^(\d{4})$',d)
    if m:return f'{d}-XX-XX'
    return None
def _dim(y,m):
    """그달의 날 수. 평년 2월은 28일"""
    if m==2:return 29 if (y%4==0 and (y%100!=0 or y%400==0)) else 28
    return [31,28,31,30,31,30,31,31,30,31,30,31][m-1]
_RANGE=re.compile(r'^\[(.*)\.\.(.*)\]$')
@functools.lru_cache(maxsize=None)
def lohi(e):
    """EDTF를 (가장 이른 날, 가장 늦은 날)로. None은 (None,None), ongoing은 ('9999-12-31',)*2.
    하루·달·해·10년·100년(1955-04-01, 1955-04-XX, 1955-XX-XX, 195X-XX-XX, 19XX-XX-XX)과
    그 사이 어느 날인지 모르는 범위 [A..B]·[..B]·[A..]를 받는다 (EDTF 「하나의 값」 표기)"""
    if e is None:return (None,None)
    if e=='ongoing':return ('9999-12-31','9999-12-31')
    m=_RANGE.match(e)
    if m:
        a,b=m.groups()
        lo=lohi(a)[0] if a else '0000-01-01'
        hi=lohi(b)[1] if b else '9999-12-31'
        if lo>hi:raise ValueError(f'날짜 범위가 거꾸로: {e}')
        return (lo,hi)
    # 원 자료의 해 모름(XXXX)은 생성기가 받아 쓰도록 「아무 때나」로 읽는다. 출력 DB에는 남지 않는다 (compile check_dates)
    if e.startswith('XXXX'):return ('0000-01-01','9999-12-31')
    if not re.match(r'^(\d{4}|\d{3}X|\d{2}XX)-(\d\d|XX)-(\d\d|XX)$',e):raise ValueError(f'EDTF 해석 불가: {e}')
    y,m,d=e.split('-')
    if 'X' in y:
        if m!='XX' or d!='XX':raise ValueError(f'EDTF 해석 불가: {e}')
        a=y.replace('X','0');b=y.replace('X','9');return (f'{a}-01-01',f'{b}-12-31')
    if m=='XX':
        if d!='XX':raise ValueError(f'EDTF 해석 불가: {e}')
        return (f'{y}-01-01',f'{y}-12-31')
    if not 1<=int(m)<=12:raise ValueError(f'달이 아님: {e}')
    if d=='XX':return (f'{y}-{m}-01',f'{y}-{m}-{_dim(int(y),int(m)):02d}')
    if not 1<=int(d)<=_dim(int(y),int(m)):raise ValueError(f'날이 아님: {e}')
    return (e,e)

MIND='0000-01-01';MAXD='9999-12-31'
def first_year(v):
    """시작 날짜 원문의 해. 범위면 가장 이른 해, 모르면 None"""
    if not v or v in ('ongoing','9999'):return None
    return int((v if len(v)==4 else lohi(v)[0])[:4])
def last_year(v):
    """끝 날짜(운행하지 않는 첫날) 원문으로 마지막으로 다닌 해. 1월 1일자로 끝나면 앞 해다. 범위면 가장 늦은 해, 끝나지 않았으면 None"""
    if not v or v in ('ongoing','9999'):return None
    if len(v)==4:return int(v)
    hi=lohi(v)[1]
    return int(hi[:4])-(hi[5:]=='01-01')
def rows_by(rows,key,into=None):
    """행을 열쇠별 목록으로 모은다(차례 유지). 같은 표를 열쇠 하나로 거듭 훑지 않게 한다. into가 있으면 거기에 더한다.
    만든 뒤 names·attr·stops 같은 원래 목록에 행을 더하면 이 색인은 따라오지 않으므로 색인에도 함께 더해야 한다"""
    into=collections.defaultdict(list) if into is None else into
    for r in rows:into[key(r)].append(r)
    return into
def base4(rows):
    """기간 없는 기본 이름 행의 4열. rows는 같은 대상의 기간 행 (시작 이른 날, 시작 늦은 날, 끝 이른 날, 끝 늦은 날)이다 (DESIGN §14).
    기본 이름은 기간 행이 덮지 않는 날의 이름이다: 가장 늦게 끝난 기간 행의 끝부터 앞으로 쭉이고, 끝나지 않은 기간 행이 있으면(폐역의 마지막 이름)
    첫 기간 행이 시작하기 전까지다. 기간 행이 처음부터 끝까지 덮어 남는 날이 없으면 None"""
    if not rows:return (MIND,MIND,MAXD,MAXD)
    e=max((r[3],r[2]) for r in rows)
    if e[1]<MAXD:return (e[1],e[0],MAXD,MAXD)
    s=min((r[0],r[1]) for r in rows)
    return (MIND,MIND)+s if s[0]>MIND else None
def per4(valid_from,valid_to):
    """기간 원문 → (시작의 가장 이른 날, 시작의 가장 늦은 날, 끝의 가장 이른 날, 끝의 가장 늦은 날). 넷 다 빈 값이 없다 (DESIGN §14).
    끝은 처음으로 유효하지 않은 날이다. 모르는 시작(None)은 0000-01-01, 열린 끝(ongoing, 이름 DB의 None)은 9999-12-31. 기간 없는 기본 이름 행은 base4다.
    DB의 기간 4열은 이 함수만 만든다(compile t()). 하루짜리 날짜 열의 _lo·_hi는 lohi 그대로다"""
    a=lohi(valid_from) if valid_from is not None else (MIND,MIND)
    b=lohi(valid_to) if valid_to is not None else (MAXD,MAXD)
    return (a[0],a[1],b[0],b[1])

def clip_period(f,t,lo,hi):
    """기간 원문 [f, t)를 [lo, hi)로 자른 것. 넷 다 EDTF이고, 자르지 않은 끝은 원문 그대로 둔다. 겹치지 않으면 앞뒤가 뒤집힌 기간이 나오므로 부르는 쪽이 본다"""
    return (lo if (lohi(lo)[0] or '')>(lohi(f)[0] or '') else f,hi if (lohi(hi)[1] or MAXD)<(lohi(t)[1] or MAXD) else t)

def year_status(valid_from,valid_to,y):
    """Y년 분모 판정 (DESIGN §5.4). 'yes' 확실히 영업, 'unknown' 판정 불가, None 영업 안 함.
    애매한 단위는 분모·분자 모두에서 빼고 판정 불가로 센다. 폐지 연도만 아는 구간은 그해에 영업한 것으로 친다"""
    f_lo,f_hi=lohi(valid_from);t_lo,t_hi=lohi(valid_to)
    a,b=f'{y}-01-01',f'{y+1}-01-01'
    if not((f_lo or '0000-01-01')<b and (t_hi or '9999-12-31')>a):return None
    if f_hi is not None and f_hi<b and t_lo is not None and t_hi>a and t_lo>=a:return 'yes'
    return 'unknown'

# 시드 동결 (ARCHITECTURE §4.1·§4.2 2~4단계). data/source는 사람이 고치는 원본이고 ID는 data/ids.lock에 잠겨 있다.
# 생성기는 기본으로 data/source를 다시 쓰지 않는다: gen_source.py는 data/candidates/seed에 써서 차이만 제안하고(data/candidates/seed_diff.json),
# 나머지 생성기(gen_wiki·gen_extra·gen_en_names·gen_geometry·remap_edges)는 멈춘다. NORIORI_SEED_FORCE=1이면 동결 전처럼 data/source를 다시 쓴다.
# 다시 쓴 시드에는 동결 때 흡수한 손 보정 행(각 모듈의 zz_hand.yaml·제자리 고침, 근거 data/source/provenance/hand_rows.json)이 없다.
# 그 결과는 사람이 git diff로 보고 필요한 행만 옮긴다
SEED_FORCE=os.environ.get('NORIORI_SEED_FORCE')=='1'
_SRC0=SRC
def seed_guard(tool):
    """data/source를 다시 쓰는 생성기 앞에서 부른다. 시드 동결 뒤에는 NORIORI_SEED_FORCE=1일 때만 지난다"""
    if not SEED_FORCE:raise SystemExit(f'{tool}: 시드 동결 뒤에는 data/source를 다시 쓰지 않습니다. 후보 차이는 python3 -I tools/gen_source.py(→ data/candidates/seed_diff.json), '
                                       '시드를 통째로 다시 만들 때만 NORIORI_SEED_FORCE=1 (손 보정 행이 사라지므로 git diff로 확인)')
def dump(path,items,head=None):
    """YAML의 부분집합으로 쓴다: 항목마다 JSON 흐름 표기 한 줄. 시드 동결 뒤에는 data/source에 쓰려면 NORIORI_SEED_FORCE=1이 필요하다"""
    if os.path.realpath(SRC)==os.path.realpath(_SRC0):seed_guard('dump '+path)
    p=os.path.join(SRC,path);os.makedirs(os.path.dirname(p),exist_ok=True)
    with open(p,'w',encoding='utf-8') as o:
        if head:o.write('# '+head+'\n')
        for x in items:o.write('- '+json.dumps(x,ensure_ascii=False,separators=(', ',': '))+'\n')
def _rows(d):
    r=[]
    if not os.path.isdir(d):return r
    for f in sorted(os.listdir(d)):
        if not f.endswith('.yaml'):continue
        with open(os.path.join(d,f),encoding='utf-8') as fp:
            for n,l in enumerate(fp,1):
                if l.startswith('- '):r.append(json.loads(l[2:]))
                # 시드 동결 뒤에는 사람이 이 파일을 고친다. 들여쓰기나 빈칸이 틀린 행을 말없이 건너뛰지 않는다
                elif l.strip() and not l.startswith('#'):raise SystemExit(f'{f}:{n}: 읽을 수 없는 줄: {l[:80].rstrip()!r}')
    return r
# 생성(gen_*)이 놓친 값을 원천에서 다시 찾아 둔 보정. 시드 동결 뒤로 data/source가 원본이라 새 행은 거기에 적는다.
# 선형은 원본에 없는 edge만 채우고, 좌표는 그 노드의 원본 값을 바꾼다. 출처를 끄면 여기 행만 빠지고 data/source의 값은 남아 verify.py가 멈춘다 (DESIGN §2.10)
_FILL={'geometry':('edge','source',{'N05-24':'n05'}),'positions':('node','source',{'n05':'n05'})}
# 시드 동결(ARCHITECTURE §4.2 3단계) 전에는 컴파일이 data/overrides/source_patch/<모듈>의 보정 행(add·replace·drop)을 원본에 얹었다.
# 동결 때 그 행을 모두 data/source에 흡수했다(더한 행은 모듈의 zz_hand.yaml, 고친 행은 제자리, 근거는 data/source/provenance/hand_rows.json).
# 이제 data/source가 원본이고 사람이 직접 고친다.
def load(mod):
    """모듈 폴더의 모든 .yaml을 항목 목록으로 읽는다. 선형·좌표는 overrides의 보정을 더한다"""
    r=_rows(os.path.join(SRC,mod))
    if mod in _FILL:
        key,tag,src=_FILL[mod]
        fill=[x for x in _rows(os.path.join(ROOT,'data','overrides',mod)) if source_on(src.get(x.get(tag),x.get(tag)))]
        if mod=='geometry':
            have={x[key] for x in r}
            r+=[x for x in fill if x[key] not in have]
        else:
            by={x[key]:x for x in fill}
            r=[by.pop(x[key],x) for x in r]+list(by.values())
    return r
def node_lines(edges,events,routes):
    """노드 → 그 노드에 닿는 노선: 원천 칸(seed_line)의 끝 노드와, 정차 사건(open_stop 등)이 있는 계통의 노선.
    「그 노선이 서는 노드」 표는 이것 하나로 만든다. km 추정 정차역 목록(stops 모듈)은 일부 역뿐이라 쓰지 않는다 (10회차 G3-03)"""
    import collections
    rl={r['id']:r['line'] for r in routes}
    out=collections.defaultdict(set)
    for e in edges:
        for x in (e['a'],e['b']):out[x].add(e.get('seed_line'))
    for ev in events:
        if ev.get('node') and ev.get('route') in rl:out[ev['node']].add(rl[ev['route']])
    return out
# 나눈 노드(data/overrides/node_split.json): 새 ID → (원 노드, 새 노드로 옮겨 갈 노선들). 손 표는 최종 DB의 ID로 적는다.
# 노드를 나누기 전에 노드 ID로 읽는 곳은 node_canon으로 새 ID를 원 노드로 되돌려 읽는다 (9회차 B2-03, 10회차 W8)
_SPLIT_SRC=None
_ANYLINE=object()
def node_split_src():
    global _SPLIT_SRC
    if _SPLIT_SRC is None:
        _SPLIT_SRC={x['new_id']:(x['node'],set(x['move_lines'])) for x in json.load(open(os.path.join(ROOT,'data','overrides','node_split.json'),encoding='utf-8'))}
    return _SPLIT_SRC
def node_canon(n,line=_ANYLINE):
    """나누기 전의 노드 ID. 나눈 새 ID면 원 노드, 아니면 그대로. line을 주면 그 노선이 새 노드로 옮겨 갈 노선일 때만 되돌린다"""
    v=node_split_src().get(n)
    if v is None or (line is not _ANYLINE and line not in v[1]):return n
    return v[0]
def pair_edges(edges,key):
    """두 노드로 적은 열쇠(A|B)가 가리키는 칸. 손 표는 최종 DB의 ID로 적으므로, 뒤에서 나뉘는 노드(node_split.json)의 새 ID로 적은 열쇠는
    원 노드로 되돌려 찾고 새 노드로 옮겨 갈 노선의 칸을 앞세운다 (9회차: 浅草 都電–吾妻橋一丁目). (찾은 열쇠, 칸 목록)을 돌려준다"""
    def at(k):
        x=set(k.split('|'))
        return [e for e in edges.values() if {e['a'],e['b']}==x]
    es=at(key);sp=node_split_src();new=[n for n in key.split('|') if n in sp]
    if es or not new:return key,es
    key='|'.join(node_canon(n) for n in key.split('|'));es=at(key)
    mv=set().union(*(sp[n][1] for n in new))
    return key,[e for e in es if e.get('seed_line') in mv] or es
def load_geo():
    """master.sqlite, rail.pmtiles에 넣는 선형. OSM 선형은 ODbL이라 빠진다 (설계 §2.11)"""
    return [g for g in load('geometry') if g.get('source')!='osm']
def stable(*a):
    return hashlib.md5('|'.join(map(str,a)).encode()).hexdigest()[:8]

def official(rows):
    """노리츠부시 표를 공식 노선 구성으로 바꾼다 (data/overrides/official_lines.json, 사용자 결정 2026-11-09).
    노리츠부시가 『鉄道要覧』과 다르게 나눈 노선(副都心線 和光市–小竹向原 등)을 법적 소속대로 다시 쓴다. 쓰이지 않는 행은 멈춘다"""
    OF=json.load(open(os.path.join(ROOT,'data','overrides','official_lines.json'),encoding='utf-8'))['rows']
    by={r['id']:i for i,r in enumerate(rows)}
    drop=set()
    for x in OF:
        if x['op']=='add':
            if x['set']['id'] in by:raise SystemExit(f"official_lines: {x['set']['id']}가 이미 있습니다")
            rows.append(dict(x['set']));continue
        if x['id'] not in by:raise SystemExit(f"official_lines: 노리츠부시 표에 {x['id']}가 없습니다")
        if x['op']=='replace':rows[by[x['id']]]=dict(rows[by[x['id']]],**x['set'])
        elif x['op']=='drop':drop.add(x['id'])
        else:raise SystemExit(f"official_lines: op는 replace·drop·add")
    return [r for r in rows if r['id'] not in drop]
def hidden_insert(rows):
    """노리츠부시 표에 정차하지 않는 분기점을 km 자리에 숨은 역([이름])으로 넣는다 (hand_tables HIDDEN_INSERT)"""
    for t,name,k,_ in HT['HIDDEN_INSERT']:
        for r in rows:
            if not r['t'].startswith(t) or any(s[0].strip('[]')==name for s in r['s']):continue
            i=next((i for i,s in enumerate(r['s']) if float(s[1])>k),len(r['s']))
            r['s'].insert(i,['['+name+']',str(k) if isinstance(r['s'][0][1],str) else k])
    return rows
