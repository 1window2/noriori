# -*- coding: utf-8 -*-
# 영어 이름의 공용 규칙 (DESIGN §9.1). 생성기(gen_source 역·gen_en_names 노선과 사업자)와 컴파일(c1·c6), 한국어 장음(ko.py), 감사(K230·K231)가 함께 쓴다.
# 여기를 고치면 동결한 시드로 도는 빌드의 결과도 바뀐다.
# 값의 차례는 공식(en_official.json) → 일본어 위키 정보칸(en_jawiki.json) → 사람이 정한 값(en_fix.json) → 규칙이다. en_fix에는 규칙으로 안 되는 이름만 넣고 항목마다 이유를 적는다.
# 규칙 이름의 원칙: 공식 이름이 있으면 그것이 먼저(손대지 않음), 장음 기호는 공식 이름에 있을 때만, 장음은 같은 한자 안에서만 줄임(contract),
# 「〜前」은 -mae, 駅前은 공식이 없으면 -ekimae, 옛 국명 머리는 하이픈(Rikuzen-Takata). 방위·新 머리(東·西·南·北·新)는 뒤가 그 자체로 지명·역 이름일 때만
# 하이픈으로 떼고(Higashi-Arakawa) 머리가 지명 자체의 일부(町名·대자·옛 町村, 연탁으로 굳은 이름)이거나 통째로 한 지명이면 붙인다(Shinshoin). 大·上·中 등 다른 머리는 떼지 않는다.
# 어느 쪽인지는 이름마다 판정 표 data/overrides/en_prefix_split.json이 정한다. 다른 역의 같은 이름 공식 꼴은 판정 근거가 아니다(사용자 결정 2026-12-07)
import json,os,re,unicodedata
from lib import HT,ROMA,ROOT,kata2hira,romaji
# 외래어 표는 한국어 표기와 한 표다 (ko.LOANWORDS)
from ko import LOANWORDS
import en_segment

def load_fix():
    return json.load(open(os.path.join(ROOT,'data','overrides','en_fix.json'),encoding='utf-8'))

def load_official():
    """현행 역 공식 영어 이름 {노드: {en, source, type}} (data/overrides/en_official.json, 5회차)"""
    p_=os.path.join(ROOT,'data','overrides','en_official.json')
    if not os.path.exists(p_):return {}
    rows=json.load(open(p_,encoding='utf-8'))['rows']
    # 표기가 여럿인 행의 en은 규칙으로 고른 꼴과 같아야 한다. 어긋나면 어느 쪽이 맞는지 사람이 본다
    bad=[k for k,v in rows.items() if v.get('forms') and v.get('en') and norm_official(v['en'])!=pick_official(v['forms'])]
    if bad:raise SystemExit(f'en_official.json: en이 forms에서 규칙으로 고른 꼴과 다름 {bad}')
    return {k:dict(v,en=norm_official(pick_official(v['forms']) if v.get('forms') else v['en'])) for k,v in rows.items()}

# 장음 기호(헵번식 마크론)
_MACRON=re.compile('[āīūēōĀĪŪĒŌ]')

def pick_official(forms):
    """공식 표기가 여럿이면(같은 회사 역명판끼리 엇갈림) 하나를 이름으로 고른다. 하이픈이 있는(더 많은) 꼴, 장음 기호가 있는(더 많은) 꼴,
    띄어쓰기가 없는(더 적은) 꼴 순이다. 고르지 않은 꼴은 모두 찾기 별칭이다(compile, 사용자 결정 2026-11-28)"""
    fs=[norm_official(f) for f in forms]
    return min(fs,key=lambda f:(-f.count('-'),-sum(c in 'āīūēōĀĪŪĒŌ' for c in f),f.count(' '),fs.index(f)))

def load_jawiki():
    """공식이 없는 역의 일본어 위키백과 정보칸 로마자 {노드: {en, title, revid}} (data/overrides/en_jawiki.json, 5회차 2026-11-25)"""
    p_=os.path.join(ROOT,'data','overrides','en_jawiki.json')
    if not os.path.exists(p_):return {}
    return {k:dict(v,en=norm_official(v['en'])) for k,v in json.load(open(p_,encoding='utf-8'))['rows'].items()}

def norm_official(s):
    """공식 자료에서 옮긴 글자 흔적을 고친다: 전각 글자, 굽은 따옴표(ROYCE’), 가운뎃점(Ōmori・Kinjōgakuin-mae), 빈칸 없는 쉼표(Manza,Kazawaguchi),
    낱말 가운데 대문자 장음 기호(KyŪkan). 장음 기호 자체는 공식대로 둔다"""
    s=''.join(unicodedata.normalize('NFKC',c) if c not in '・' and unicodedata.east_asian_width(c)=='F' else c for c in s)
    s=s.replace('’',"'").replace('‘',"'").replace('・','-').replace('·','-')
    # 노선도 그림(svg)에서 줄바꿈된 이름은 하이픈 뒤에 빈칸이 남는다(「Higashi- Yodogawa」, 기기 순회 2026-11-26). 하이픈 둘레·겹친 빈칸을 없앤다
    s=re.sub(r'\s*-\s*','-',re.sub(r'\s{2,}',' ',s.strip()))
    # 두 이름을 빈칸 없는 쉼표로 이은 꼴(JR東日本 시간표 「Manza,Kazawaguchi」 = 万座・鹿沢口)은 가운뎃점과 같이 하이픈으로 잇는다. 원래 꼴은 찾기 별칭 (11회차 D4).
    # 쉼표 뒤에 빈칸이 있는 번역형 구(「…Theatre, Harenowa-mae」)는 문장 부호라 그대로 둔다
    s=re.sub(r'(?<=[A-Za-zāīūēō]),(?=[A-ZĀĪŪĒŌ])','-',s)
    # 이름 전체가 한 낱말 대문자인 공식(역명판 「GOI」「EI」)은 첫 글자만 대문자로 둔다(DESIGN §9.1). 낱말이 여럿인 대문자 머리(JR·YRP·GALA)는 약칭이라 그대로 (11회차 D5)
    if re.fullmatch(r'[A-ZĀĪŪĒŌ]{2,}',s):s=s[0]+s[1:].lower()
    return re.sub('(?<=[a-zāīūēō])[ĀĪŪĒŌ]',lambda m:m.group(0).lower(),s)

# 훈독 낱말의 첫 글자. 長音처럼 보여도 앞 글자와 다른 낱말이라 줄이면 안 된다 (丸ノ内, 松浦, 箕面)
BOTH_READ=('箕面',)
WORD_START=dict(en_segment.KNOWN_START,箕面='お')
# 宇는 う 한 글자라 앞이 う 줄이면 구별되지 않는다 (陸中宇部, 由宇)
AFTER_O='おこそとのほもよろごぞどぼぽょ'
# 한 낱말로 읽는 말. 앞 표의 한자가 있어도 장음이다
# 熟字訓·옛 국명(한자를 하나씩 읽지 않는 말). 공식 표기도 한 낱말의 장음으로 줄인다 (5회차 장음 점검 2026-11-25: 近江 Ōmi, 下総 Shimōsa, 伯耆 Hōki, 国府 Kō, 洞爺 Tōya)
ONE_WORD=('青海','神海','河内','青梅','真岡','近江','下総','伯耆','国府','府中','洞爺')

def mark_words(kana,ja):
    """일본어 이름을 보고 읽기에 낱말 경계 |를 넣는다"""
    if not ja or any(w in ja for w in ONE_WORD):return kana
    # う 줄 뒤도 같다 (近鉄宇治山田 きんてつうじやまだ → Kintetsuujiyamada)
    if '宇' in ja:kana=re.sub(f'(?<=[{AFTER_O}うくすつぬふむゆるぐずづぶぷゅ])う(?=[じつわみべ])','|う',kana)
    for kanji,read in WORD_START.items():
        if kanji not in ja:continue
        before=ja.index(kanji);after=ja[before+len(kanji):]
        def cut(m):
            # 한자 뒤의 글자 수와 읽기 뒤의 글자 수가 맞아야 그 한자의 읽기다 (雄鎮内의 ゆうちんない는 아니다)
            # 앞도 같다. 한자 앞 글자마다 읽기가 한 글자 이상이다 (上越 じょうえつ의 うえ는 上이 아니다)
            tail=len(m.string)-m.end()
            return '|'+read if (tail>=len(after) if after else tail==0) and (len(kanji)>1 or (before and m.start()>=before)) else read
        # 같은 읽기가 여러 곳에 맞으면(中央魚市場 ちゅ|うお|う|うお…) 한자 하나짜리는 이름 속 한자 자리와 읽기 속 자리가 가장 가까운 한 곳만 그 한자의 읽기다
        # (ko.conv의 UMORPH와 같은 생각, 11회차 묶음 3 N08: 中央魚市場前이 Chuuouoichibamae로 나왔다)
        if len(kanji)==1 and before:
            ms=list(re.finditer(f'(?<=[{AFTER_O}うくすつぬふむゆるぐずづぶぷゅ])'+read,kana))
            if len(ms)>1:
                best=min(ms,key=lambda m:abs(m.start()/len(kana)-before/len(ja)))
                kana=kana[:best.start()]+cut(best)+kana[best.end():];continue
        kana=re.sub(f'(?<=[{AFTER_O}うくすつぬふむゆるぐずづぶぷゅ])'+read,cut,kana)
    return kana

def contract(kana,ja=None):
    """장음을 줄인다. 같은 한자 읽기 안에서만 줄이고 한자 경계는 넘지 않는다(豊|岡 Toyooka, 田|の|浦 Tanoura, 奥|羽 Ou).
    한자별 읽기 표로 나눌 수 있으면 en_segment.contract, 못 나누면(숫자가 든 이름 등) 아래 옛 규칙. 熟字訓(ONE_WORD)은 한 낱말이라 옛 규칙 (5회차 장음 점검 2026-11-25)"""
    h=kata2hira(unicodedata.normalize('NFKC',kana))
    # 같은 한자 자리 안이어도 두 음절을 모두 읽는 熟字訓(箕面 みの|お, Minoo)은 위 WORD_START 손 규칙으로 읽는다
    if ja and not any(w in ja for w in ONE_WORD+BOTH_READ):
        r=en_segment.contract(h,plainja(ja))
        if r is not None:return r
    return en_segment._within(mark_words(h,ja)).replace('|','')

def contract_drops(kana,ja=None):
    """contract(kana, ja)가 지우는 읽기 글자의 자리(kata2hira(NFKC(kana)) 기준). 한국어 장음 판정(ko.conv)이 영어 규칙과 같은 자리만 줄이게 한다:
    장음은 같은 한자 안에서만(横|岡 요코오카, 泉尾|梅 이즈오우메), 熟字訓(ONE_WORD 青梅 오메·神海 코미)과 알려진 읽기 표는 영어와 같음 (10회차 F2 N08, 11회차 묶음 3)"""
    h=kata2hira(unicodedata.normalize('NFKC',kana))
    if ja and not any(w in ja for w in ONE_WORD+BOTH_READ):
        r=en_segment.contract_drops(h,plainja(ja))
        if r is not None:return r
    k=mark_words(h,ja)
    # mark_words가 끼운 낱말 경계 |는 읽기 글자가 아니다. 자리를 셀 때 뺀다
    pos=[];i=0
    for c in k:
        pos.append(None if c=='|' else i)
        if c!='|':i+=1
    k1,p1,g1=en_segment._sub_drops(k,pos,en_segment.LONG1)
    _,_,g2=en_segment._sub_drops(k1,p1,en_segment.LONG2)
    return {x for x in g1|g2 if x is not None}

def hepburn(kana,ja=None):
    k=contract(kana,ja)
    o=[];i=0;sok=False
    while i<len(k):
        c=k[i]
        if c=='っ':sok=True;i+=1;continue
        if c=='ー':i+=1;continue
        pair=k[i:i+2]
        if pair in ROMA:r=ROMA[pair];i+=2
        elif c in ROMA:r=ROMA[c];i+=1
        else:i+=1;continue
        if sok and r:r=('t' if r.startswith('ch') else r[0])+r;sok=False
        # ん 뒤의 모음은 끊어 읽는다
        if o and o[-1]=='n' and r[0] in 'aiueoy':r="'"+r
        # ん은 b, p, m 앞에서 m이다
        if o and o[-1]=='n' and r[0] in 'bpm':o[-1]='m'
        o.append(r)
    return ''.join(o)

def station_reading(kana,ja=None):
    """역 이름의 규칙 표기. 낱말 하나로 붙여 쓴다. 옛 국명 접두(陸前高田)는 하이픈으로 뗀다(Rikuzen-Takata, 2회차 종합 K17).
    방위·新 머리(東荒川)는 판정 표가 「뒤가 지명」이라 한 이름만 뗀다(Higashi-Arakawa, prefix_split)"""
    from ko import province
    pv=province(ja or '',kana or '')
    if pv:return pv[2]+'-'+station_reading(pv[4],pv[3])
    # 정해진 꼴(〇〇前·駅前·丁目…)의 이름은 fix_station이 머리 낱말로 다시 판정한다. 여기서는 이름 전체를 표에서 찾지 않은 것으로 적지 않는다
    sp=prefix_split(ja,kana,record=not _patterned(plainja(ja),plainkana(kana)))
    if sp:return f"{sp[0]}-{station_reading(sp[2],sp[1])}"
    # ん은 b, p, m 앞에서 m, 모음 앞에서 n'이다 (§9.1, 감사 A2-13). 첫 글자만 대문자라 n' 뒤는 소문자다
    h=hepburn(kana,ja)
    return h[:1].upper()+h[1:]

# 가타카나 외래어. 읽기대로 옮기면 Keburu, Monoreru가 된다. 긴 낱말이 먼저다
KATAKANA={k:v[1] for k,v in LOANWORDS.items() if v[1]}
KATA_WORDS=sorted(KATAKANA,key=len,reverse=True)
# 외래어 뒤에 붙는 말
TAILS=(('入口','いりぐち','-iriguchi'),('前','まえ','-mae'),('下','した','-shita'),('口','ぐち','-guchi'),('通り','どおり','-dori'),('通','どおり','-dori'))
# 방위·新 머리. 머리 뒤가 그 자체로 지명·역 이름일 때만 하이픈으로 뗀다(東荒川 Higashi-Arakawa, 新土岐津 Shin-Tokitsu: 공식 東浦和 Higashi-Urawa·新白河 Shin-Shirakawa와 같은 꼴).
# 통째로 한 지명이면 붙인다(新照院 Shinshoin, 東六番丁 Higashirokubancho). 어느 쪽인지는 기계 조건이 아니라 이름마다 자료로 가린 판정 표
# data/overrides/en_prefix_split.json(열쇠 「일본어|읽기」, 행마다 판정·근거)가 정한다. 표에 없는 이름은 붙인다. 감사가 DB의 규칙 이름마다 이 규칙을 다시 돌려
# 표에 없는 이름(K230 경고)과 어느 규칙 이름도 쓰지 않는 표 행(K231)을 센다
# (사용자 결정 2026-12-06 N06. 전에는 〇〇前·丁目 같은 꼴 안에서만 기계로 떼어 붙인 것 296·뗀 것 55로 들쭉날쭉했다)
PREFIX=(('東','ひがし','Higashi'),('西','にし','Nishi'),('南','みなみ','Minami'),('北','きた','Kita'),('新','しん','Shin'))
_PS=None
# 판정 표에 없어 붙여 둔 머리 이름(「일본어|읽기」). 감사(audit_db K230)가 규칙 이름마다 다시 돌려 모은다
PREFIX_MISS=set()
def prefix_table():
    """판정 표 {「일본어|읽기」: {split, why, unsure}}. 찾은 열쇠를 적는다(rules.Traced: 감사 K231이 쓰이지 않는 행을 센다)"""
    global _PS
    if _PS is None:
        from rules import Traced
        p_=os.path.join(ROOT,'data','overrides','en_prefix_split.json')
        rows={k:v for k,v in json.load(open(p_,encoding='utf-8')).items() if k not in ('설명','_')} if os.path.exists(p_) else {}
        bad=[k for k,v in rows.items() if not isinstance(v.get('split'),bool) or not v.get('why') or (v['split'] and v.get('unsure'))]
        if bad:raise SystemExit(f'en_prefix_split.json: split(참·거짓)과 why가 있어야 하고 애매(unsure)한 행은 떼지 않는다 {bad[:5]}')
        _PS=Traced(rows)
    return _PS
def _prefix_head(ja,kana):
    for mark,read,en in PREFIX:
        if ja.startswith(mark) and kana.startswith(read) and len(ja)>len(mark) and len(kana)>len(read):return mark,read,en
    return None
def prefix_split(ja,kana,record=True):
    """방위·新 머리를 떼는 이름이면 (영어 머리, 뒤 일본어, 뒤 읽기), 아니면 None. 판정 표에 있는 이름만 뗀다.
    표에 없는 이름은 붙인다. 머리 바로 뒤가 「ヶ·ノ·の」이거나 회사 머리(西鉄本社前 → Nishitetsuhonsha-mae)가 아닌데 표에 없으면 PREFIX_MISS에 적는다"""
    ja=plainja(ja);kana=plainkana(kana)
    h=_prefix_head(ja,kana)
    if not h:return None
    row=prefix_table().get(ja+'|'+kana)
    if row is None:
        if record and ja[1] not in 'ヶケノの' and not ja.startswith(tuple(HT['STATION_HEAD'])):PREFIX_MISS.add(ja+'|'+kana)
        return None
    return (h[2],ja[1:],kana[len(h[1]):]) if row['split'] else None

def plainkana(kana):
    return re.sub(r'[（(].*?[)）]','',kata2hira(unicodedata.normalize('NFKC',kana or ''))).replace(' ','')

def plainja(ja):
    return re.sub(r'[（(].*?[)）]','',unicodedata.normalize('NFKC',ja or '')).strip()

def place(ja,kana,known):
    """지명 부분의 영어. 같은 한자·같은 읽기의 역이 있으면 그 이름을 쓴다. 방위·新 머리는 판정 표대로 떼고 뒤 부분도 같은 역 이름을 쓴다"""
    if not ja:return ''
    if (ja,kana) in known:return _head_join(ja,kana,known[(ja,kana)])
    sp=prefix_split(ja,kana)
    if sp:return f"{sp[0]}-{known.get((sp[1],sp[2])) or station_reading(sp[2],sp[1])}"
    r=station_reading(kana,ja)
    # 붙이는 머리 이름도 뒤 낱말이 다른 역 이름의 줄기면 그 철자의 장음 기호를 살린다(北公園前 Kitakōen-mae, 北五条 Kitagojō: 빌린 줄기는 공식 철자,
    # 사용자 결정 2026-12-07). 장음 기호만 빌린다: 장음 기호를 뺀 꼴이 규칙 꼴과 같을 때만
    pj_,pk_=plainja(ja),plainkana(kana);h=_prefix_head(pj_,pk_)
    stem=known.get((pj_[1:],pk_[len(h[1]):])) if h else None
    if stem and _MACRON.search(stem):
        s=stem[:1].lower()+stem[1:]
        c=h[2]+("'" if h[2]=='Shin' and s[:1] in 'aiueoyāīūēō' else '')+s
        if h[2]=='Shin' and s[:1] in 'bpm':c='Shim'+s
        if unicodedata.normalize('NFKD',c).encode('ascii','ignore').decode().lower()==r.lower():return c
    return r

def _head_join(ja,kana,base):
    """다른 역 공식 이름을 바탕으로 빌릴 때 방위·新 머리의 하이픈은 판정 표(en_prefix_split)대로 한다. 낱말 경계 빌리기(사용자 결정 2026-11-24)보다
    머리 하이픈 결정(N06, 사용자 결정 2026-12-06·07 ①: 다른 역의 공식 꼴은 머리 판정 근거가 아님)이 앞선다. 글자·장음 기호는 공식 그대로다
    (南砂町三丁目: 공식 南砂町 Minami-sunamachi를 빌려 Minami-sunamachi 3-chome이던 것 → Minamisunamachi 3-chome, 이웃 北砂町 Kitasunamachi와 같은 꼴, 10-2회차 F6)"""
    pj_,pk_=plainja(ja),plainkana(kana);h=_prefix_head(pj_,pk_)
    if not h:return base
    m=re.match(re.escape(h[2])+r"([-\s]?)(.+)$",base,re.I)
    if not m:return base
    sp=prefix_split(pj_,pk_) is not None;rest=m.group(2)
    if sp:return f"{h[2]}-{rest[:1].upper()+rest[1:]}"
    j=h[2]+("'" if h[2]=='Shin' and rest[:1].lower() in 'aiueoyāīūēō' else '')+rest[:1].lower()+rest[1:]
    if h[2]=='Shin' and rest[:1].lower() in 'bpm':j='Shim'+rest[:1].lower()+rest[1:]
    return j

_FOLD=lambda t:unicodedata.normalize('NFKD',t).encode('ascii','ignore').decode().lower()
def stem_macron(ja,kana,text,known):
    """규칙 영어 이름이 공식 역 이름(같은 한자·같은 읽기)으로 시작하면 그 줄기의 장음 기호를 따른다(桑園駅通 Sōen'ekidori: 공식 桑園 Sōen).
    영어 줄기 철자는 공식 철자를 따른다(사용자 결정 2026-12-06). 장음 기호만 옮기고 글자·띄어쓰기는 그대로다. 줄기가 긴 것부터 본다 (10-2회차 F7)"""
    if not text or _MACRON.search(text):return text
    pj_,pk_=plainja(ja),plainkana(kana)
    for n in range(len(pj_)-1,1,-1):
        for m in range(len(pk_)-1,0,-1):
            st=known.get((pj_[:n],pk_[:m]))
            # 한 낱말짜리 공식 줄기만 빌린다(낱말 경계가 있는 꼴 Nishiki-chō는 낱말마다 다른 이름이라 붙인 규칙 이름의 줄기가 아니다)
            if not st or not _MACRON.search(st) or ' ' in st or '-' in st:continue
            letters=[c for c in st if c.isalpha()]
            out=[];i=0
            for c in text:
                if i<len(letters) and c.isalpha():
                    if _FOLD(c)!=_FOLD(letters[i]):break
                    out.append(letters[i] if _MACRON.search(letters[i]) else c);i+=1
                else:out.append(c)
            else:
                if i==len(letters):return ''.join(out)
                continue
            if i==len(letters):return ''.join(out)+text[len(out):]
    return text

NUM={'一':1,'二':2,'三':3,'四':4,'五':5,'六':6,'七':7,'八':8,'九':9}
def number(text):
    if text.isdigit():return int(text)
    if '十' in text:
        a,b=text.split('十');return (NUM.get(a,1))*10+NUM.get(b,0)
    return NUM[text]

CHOME=re.compile(r'^(.*?)(\d+|[一二三四五六七八九十]+)丁目$')
# 二十·三十丁目은 「にじっ·にじゅっ·さんじゅっ」이다. 십의 자리(に·さん) 뒤 じっ·じゅっ을 받지 않아 西二十丁目이 Nishini 20-chome였다 (5회차 2026-11-24)
CHOME_READ=re.compile('(?:(?:に|さん)?(?:じっ|じゅっ)|(?:(?:に|さん)?じゅう)?(?:いっ|に|さん|よん|ご|ろく|なな|はっ|きゅう)?)ちょうめ$')
CHOME_ALT={4:'し',7:'しち',9:'く'}
EKIMAE=re.compile(r'^(JR)?(.*?)駅前(大通|通)?$')
TERMINAL=re.compile(r'^(.*)空港第(\d)(?:・第(\d))?ターミナル$')

def chome(ja,kana,known):
    m=CHOME.match(ja)
    # 지명 없이 丁目만인 정류장은 앞에 띄어 쓰지 않는다 (旭川電気軌道 一丁目)
    if not m:return m
    # 四·七·九를 し·しち·く로 읽는 이름은 위 꼴이 숫자를 떼지 못한다(松島四丁目 まつしま|し|ちょうめ가 Matsushimashi 4-chome이던 것). 그 숫자일 때만 뗀다
    r=CHOME_READ.sub('',kana);n=number(m.group(2));alt=CHOME_ALT.get(n%10)
    if alt and r+'ちょうめ'==kana and len(r)>len(alt) and r.endswith(alt):r=r[:-len(alt)]
    return f"{place(m.group(1),r,known)} {n}-chome".lstrip()

def ekimae(ja,kana,known):
    m=EKIMAE.match(ja)
    if not m:return None
    jr,base,tail=m.groups()
    read=re.sub('(じぇいあーる)|(えきまえ(おお)?(どおり)?$)','',kana)
    head=place(base,read,known)
    # 駅前는 공식이 없으면 「-ekimae」 소문자다(-mae와 같은 꼴, 사용자 결정 2026-11-24). 공식 영어 이름은 en_official.json이 앞선다
    name=f"{head}-ekimae" if head else 'Ekimae'
    if jr:name='JR '+name
    return name+{'大通':'-Odori','通':'-dori',None:''}[tail]

EKIGUCHI=re.compile(r'^(.+?)駅(東|西|南|北|中央|前|新)?口$')
def ekiguchi(ja,kana,known):
    """駅〇口 정류장(秋葉原駅東口 → Akihabara-eki-higashiguchi). 공식 근거가 없어 「〇口」는 한 낱말로 붙인다 (5회차 규칙 설계, 공식 이름 다수 꼴)"""
    m=EKIGUCHI.match(ja)
    if not m or 'えき' not in kana:return None
    i=kana.rfind('えき');base,rest=kana[:i],kana[i+2:]
    if not base or not rest:return None
    return f"{place(m.group(1),base,known)}-eki-{hepburn(rest)}"

# 前 앞의 시설 낱말은 하이픈 소문자로 나눈다(Akado-shogakko-mae). 공식 이름 다수 꼴 (5회차 규칙 설계 2026-11-24)
INST=sorted((('病院','びょういん','byoin'),('市役所','しやくしょ','shiyakusho'),('区役所','くやくしょ','kuyakusho'),('役所','やくしょ','yakusho'),
             ('小学校','しょうがっこう','shogakko'),('中学校','ちゅうがっこう','chugakko'),('学校','がっこう','gakko'),('高校','こうこう','koko'),
             ('大学','だいがく','daigaku'),('車庫','しゃこ','shako'),('交差点','こうさてん','kosaten'),('神社','じんじゃ','jinja'),('郵便局','ゆうびんきょく','yubinkyoku'),('競技場','きょうぎじょう','kyogijo'),
             # 12회차 B1 일반화: 관공서 시설 낱말. 庁舎(射水市新湊庁舎前, 옛 이름 新湊市役所前의 市役所와 같은 꼴), 「局」 시설 낱말 9종과 検察庁(仙台市電 정류장들이
             # 東一番丁仙台郵便局前만 -yubinkyoku-로 나뉘고 나머지는 붙던 것), 女学校(実践女学校前가 学校로 잘려 Jissenjo-gakko-mae가 되던 것).
             # 「局」 한 글자 일반 규칙은 넣지 않는다(瀬上局前·朝日新聞支局前이 잘못 나뉨). 이름 전체가 시설 낱말이면(交通局前·郵政局前) 아래 같음 분기로 붙인다
             ('庁舎','ちょうしゃ','chosha'),('検察庁','けんさつちょう','kensatsucho'),('女学校','じょがっこう','jogakko'),
             ('電波監理局','でんぱかんりきょく','dempakanrikyoku'),('鉄道管理局','てつどうかんりきょく','tetsudokanrikyoku'),('逓信局','ていしんきょく','teishinkyoku'),
             ('郵政局','ゆうせいきょく','yuseikyoku'),('交通局','こうつうきょく','kotsukyoku'),('電通局','でんつうきょく','dentsukyoku'),('電報局','でんぽうきょく','dempokyoku'),
             ('消防局','しょうぼうきょく','shobokyoku'),('通産局','つうさんきょく','tsusankyoku')),
            key=lambda t:len(t[0]),reverse=True)
def mae(ja,kana,known):
    """〇〇前 정류장 → 「〇〇-mae」(앞에 하이픈이 있어도 붙인다, 공식 이름 16/28). 駅前는 ekimae가 먼저 다룬다"""
    # 두 글자 이름(松前·苫前·宮前)은 「X의 앞」이 아니라 지명이라 나누지 않는다. 공식 두 글자 이름도 붙여 쓴다(Omae·Yamamae·Kuramae) (9회차 N05)
    if len(ja)<3 or not ja.endswith('前') or not kana.endswith('まえ') or ja.endswith('駅前'):return None
    bj,bk=ja[:-1],kana[:-2]
    # 이름 전체가 시설 낱말이면 나누지 않는다(市役所前 → Shiyakusho-mae, 大学前 → Daigaku-mae)
    if any(bj==wj and bk==wk for wj,wk,_ in INST):return f"{place(bj,bk,known)}-mae"
    for wj,wk,we in INST:
        if bj.endswith(wj) and bk.endswith(wk) and len(bj)>len(wj):
            return f"{place(bj[:-len(wj)],bk[:-len(wk)],known)}-{we}-mae"
    return f"{place(bj,bk,known)}-mae"

def terminal(ja,kana,known):
    m=TERMINAL.match(ja)
    if not m:return None
    head=place(m.group(1),kana[:kana.index('くうこう')],known)
    return f"{head} Airport Terminal {m.group(2)}"+(f"·{m.group(3)}" if m.group(3) else '')

# 외래어 뒤에 붙는 시설 낱말. 외래어 뒤에서는 〇〇前의 시설 낱말(Akado-shogakko-mae)처럼 하이픈 소문자로 붙인다
# (サッカー場前 Soccer-jo-mae, ガス会社前 Gas-gaisha-mae, ボートレース場 Boat Race-jo. 10-2회차 C1). 긴 것이 먼저다
LOAN_SUFFIX=(('会場','かいじょう','kaijo'),('会社','がいしゃ','gaisha'),('会社','かいしゃ','kaisha'),('場','じょう','jo'))
KATA_RUN=re.compile('[ァ-ヺー]+')
def _loan_seq(s):
    """가타카나 토막 s를 외래어 낱말 차례로 빈틈없이 덮는다(긴 낱말 먼저, 막히면 되돌아감). 못 덮으면 None"""
    if not s:return []
    for w in KATA_WORDS:
        if s.startswith(w):
            r=_loan_seq(s[len(w):])
            if r is not None:return [w]+r
    return None
def _loan_cover(run):
    """가타카나 덩이에서 외래어로 옮길 부분. 덩이 전체를 외래어 낱말로 덮거나(レジャー+センター), 앞의 고유어 토막 하나 뒤를 덮을 때만이다
    (ヤナバ|スキー, デンテツ|ターミナル+ビル). 덩이 가운데 낱말(トヨタモ|ビル|ティ)은 다른 낱말의 일부라 옮기지 않는다. (앞 토막, [낱말…]) 또는 None"""
    for i in range(len(run)):
        w=_loan_seq(run[i:])
        if w:return run[:i],w
    return None
def _loan_tail(tj,tk,known):
    """마지막 외래어 뒤 토막의 영어. 짧은 꼬리(前 -mae·入口 -iriguchi 등)와 시설 낱말(場 -jo)은 붙이고, 나머지는 역 이름 규칙(〇〇前의 시설 낱말 나눔 등)에 맡긴다.
    (붙일 글자, 띄어 쓸 글자) 가운데 하나만 쓴다"""
    tail=next((en for t,r,en in TAILS if tj==t and tk==r),None)
    if tail:return tail,''
    for sj,sk,se in LOAN_SUFFIX:
        if tj.startswith(sj) and tk.startswith(sk):
            rj,rk=tj[len(sj):],tk[len(sk):]
            if not rj:return '-'+se,''
            t2=next((en for t,r,en in TAILS if rj==t and rk==r),None)
            if t2:return '-'+se+t2,''
    made=fix_station(tj,tk,'',known) if len(tj)>=2 else None
    return '',made or place(tj,tk,known)
def katakana(ja,kana,known):
    """외래어 낱말을 영어로 바꾸고 나머지는 읽기대로 적는다. 이름 속 외래어 덩이마다 낱말 여럿을 함께 옮긴다(レジャーセンター Leisure Center,
    総合グランド宮城野中学校前 Sogo Ground Miyagino-chugakko-mae). 마지막 외래어 뒤 토막은 역 이름 규칙에 맡긴다 (10-2회차 C1: 전에는 가장 긴 낱말 하나만,
    그리고 라벨에 읽기 로마자가 없으면 넘겨 뒤 규칙(-mae)이 읽기 로마자로 덮었다: 古賀ゴルフ場前 Kogagorufujo-mae)"""
    hits=[]
    for m in KATA_RUN.finditer(ja):
        c=_loan_cover(m.group())
        if c:hits.append((m.start(),c[0],c[1]))
    if not hits:return None
    parts=[];jp=kp=0
    for st,pre,words in hits:
        lj=ja[jp:st];pk=kata2hira(pre);read=pk+''.join(kata2hira(w) for w in words)
        # 앞 토막이 있으면 그 읽기가 한 글자 이상 앞에 있어야 한다. 없으면 바로 그 자리여야 한다
        i=kana.find(read,kp+(1 if lj.strip('・ ') else 0))
        if i<0 or (not lj.strip('・ ') and kana[kp:i].strip('・ ')):return None
        lj_,lk_=lj.strip('・ '),kana[kp:i].strip('・ ')
        if lj_:parts.append(place(lj_,lk_,known))
        # 외래어 앞 고유어 가타카나 토막은 따로 한 낱말이다(総合リハビリセンター Sogo Rihabiri Center)
        if pre:parts.append(station_reading(pk,pre))
        parts.append(' '.join(KATAKANA[w] for w in words))
        jp=st+len(pre)+sum(map(len,words));kp=i+len(read)
    tj,tk=ja[jp:].strip('・ '),kana[kp:].strip('・ ')
    name=' '.join(p for p in parts if p)
    if tj:
        glue,word=_loan_tail(tj,tk,known)
        name+=glue+(' '+word if word else '')
    return name

def _patterned(ja,kana):
    """fix_station의 꼴(丁目·駅前·駅〇口·공항 터미널·외래어·〇〇前·〇〇駅)에 드는 이름. 머리 판정은 그 꼴이 떼어 낸 앞 낱말로 한다"""
    return bool(CHOME.match(ja) or EKIMAE.match(ja) or EKIGUCHI.match(ja) or TERMINAL.match(ja) or any(w in ja for w in KATA_WORDS)
                or (len(ja)>=3 and ja.endswith('前') and kana.endswith('まえ')) or (len(ja)>1 and ja.endswith('駅') and kana.endswith('えき')))

def fix_station(ja,kana,text,known,keep=()):
    """역 영어 이름 규칙. ekimae, chome, 공항 터미널, 외래어 순서다. 해당 없으면 None"""
    ja=plainja(ja);kana=plainkana(kana)
    if not kana:return None
    if chome(ja,kana,known) and text in keep:return None
    co=company_head(ja,kana,text,known,keep)
    if co:return co
    return chome(ja,kana,known) or ekimae(ja,kana,known) or ekiguchi(ja,kana,known) or terminal(ja,kana,known) or katakana(ja,kana,known) or mae(ja,kana,known) or eki(ja,kana,known)

# 회사 이름 머리 역 이름(近畿日本郡山·近畿日本丹波橋). 1946·1966 공식 역 일람이 모두 회사 머리 뒤에 하이픈을 둔다(1946 Kinki-nippon-Kōriyama, 1966 KINKI NIPPON-TOMITA·
# KINKINIP/PON-KŌRI/YAMA, 12회차 B1 추격: 1966판 근畿日本 12역 쪽 그림 확인). 규칙 이름은 1966 꼴 「Kinkinippon-」+나머지 역 이름 규칙이다. 머리 자체를 다른 역 이름
# 바탕(STATION_HEAD)으로 넣으면 같은 역 판정까지 바뀌므로 여기서만 다룬다
COMPANY_HEAD=(('近畿日本','きんきにっぽん','Kinkinippon'),)
def company_head(ja,kana,text,known,keep=()):
    for hj,hk,he in COMPANY_HEAD:
        if ja.startswith(hj) and kana.startswith(hk) and len(ja)>len(hj) and len(kana)>len(hk):
            rj,rk=ja[len(hj):],kana[len(hk):]
            r=station_reading(rk,rj)
            return f"{he}-{fix_station(rj,rk,r,known,keep) or place(rj,rk,known)}"
    return None

def eki(ja,kana,known):
    """이름이 「駅」으로 끝나는 정류장(広島駅, 須磨駅)은 -eki를 붙여 같은 이름 철도역과 가른다 (2회차 종합 K17)"""
    if len(ja)>1 and ja.endswith('駅') and kana.endswith('えき') and len(kana)>2:
        return f"{place(ja[:-1],kana[:-2],known)}-eki"
    return None

# 번역형 낱말과 그 외래어 가나. 가나가 일본어 이름에 있으면(フラワーパーク) 번역이 아니다
TRANSLATED_WORDS={'Park':'パーク','Garden':'ガーデン','Gardens':'ガーデン','Botanical':None,'Zoo':'ズー','Zoological':None,'Museum':'ミュージアム',
 'Hospital':'ホスピタル','University':'ユニバーシティ','Univ':None,'Medical':'メディカル','Municipal':None,'City':'シティ','Hall':'ホール',
 'Port':'ポート','Temple':None,'Shrine':None,'Castle':'キャッスル','Station':'ステーション','Sta':None,'Entrance':None,'Office':'オフィス',
 'Prefectural':None,'Police':None,'Elementary':None,'Depot':None,'Cathedral':None,'International':'インターナショナル','Art':'アート'}
def is_translated(text,ja):
    # 공항(空港 → Airport, 中部国際空港 → Central Japan International Airport)은 공항 규칙의 꼴이다
    if '空港' in ja:return False
    for w in re.findall(r"[A-Za-z]+",text):
        if w in TRANSLATED_WORDS and not (TRANSLATED_WORDS[w] and TRANSLATED_WORDS[w] in ja):return True
    return False

# 공식 번역형(市役所 City Hall, 運動公園前 Sports Park)은 다른 역 이름의 낱말 바탕이 아니다. 영어 시설 낱말이 있어도 일본어 이름에 가타카나가 있으면
# 외래어를 그대로 옮긴 것(国際センター Kokusai Center, スポーツセンター → Sports Center)이라 바탕으로 둔다 (5회차 2026-11-25)
_FAC_WORDS=re.compile(r'\b(Hall|Park|University|Hospital|Station|Center|Museum|Shrine|Temple|Airport|School|Office|Garden|Gardens|Port|Terminal|Bridge|Depot|Yard|Cathedral|Castle|Farm|Ground)\b')
def _translated_base(text,ja):
    if ja and is_translated(text,ja):return True
    return bool(_FAC_WORDS.search(text)) and not re.search('[ァ-ヶー]',ja or '')

_KUNREI=(('tty','tch'),('ty','ch'),('sy','sh'),('cy','ch'),('zy','j'),('jy','j'),('ou','o'),('oo','o'),('uu','u'))
def _hep_norm(t):
    t=_FOLD(t);t=re.sub('[^a-z]','',t)
    for a,b in _KUNREI:t=t.replace(a,b)
    return re.sub('m(?=[bpm])','n',t)
def non_hepburn(text,ja,kana,known=None):
    """공식이 아닌 라벨(일본어 위키 정보칸·Wikidata)이 헵번식이 아닌 꼴(훈령식 sy·ty·cy·zy, 워프로 ou: Ensyu Shinmura·Miyoshicyo·Honmyouji-doori)이면
    같은 이름의 규칙 꼴을 돌려준다. 꼬리 괄호(「 (old)」)는 그대로 둔다. 헵번식이거나 근거(훈령식 자모·ou)가 없으면 None (10-2회차 C10).
    공식 표기(Shiyakusyo-mae)는 「공식 철자 그대로」 원칙이라 여기에 넣지 않는다. 그 헵번 꼴은 검색 별칭이다(c6_names)"""
    m=re.search(r'(\s*[（(][^()（）]*[)）])+$',text or '');tail=m.group(0) if m else '';body=(text or '')[:len(text or '')-len(tail)]
    pj_,pk_=plainja(ja),plainkana(kana)
    if not body or not pk_:return None
    r=station_reading(pk_,pj_);made=fix_station(pj_,pk_,r,known or {}) or r
    fb=re.sub('[^a-z]','',_FOLD(body))
    if fb in (re.sub('[^a-z]','',_FOLD(made)),re.sub('[^a-z]','',_FOLD(r))):return None
    fr=re.sub('[^a-z]','',_FOLD(made))
    if not (re.search('(sy|ty|cy|zy|jy)[aueo]|tty',fb) or ('ou' in fb and 'ou' not in fr)):return None
    if _hep_norm(body) not in (_hep_norm(made),_hep_norm(r)):return None
    return made+tail

def fix_nodes(names):
    """gen_source.py가 일본어와 읽기를 확정한 뒤 부른다. en 행의 글자만 바꾼다 (행 순서는 그대로)"""
    fix=load_fix();nodefix=fix['node'];keep=set(fix['chome_official'])
    ja={};kana={}
    for x in names:
        if x['entity_type']!='node' or x['lang']!='ja' or x.get('line') or x.get('valid_to'):continue
        if x['id'] not in ja:ja[x['id']]=x['text'];kana[x['id']]=plainkana(x.get('kana'))
    # 기간 있는 옛 이름 행은 그 시절 읽기로 이미 만들었다. 지금 이름 읽기로 덮지 않는다 (재평가 ST4-12)
    # 노선 전용 행(line)은 그 노선 표기의 읽기로 이미 만들었다. 지금 이름 읽기로 덮지 않는다
    rows=[x for x in names if x['entity_type']=='node' and x['lang']=='en' and not x.get('valid_from') and not x.get('valid_to') and not x.get('line')]
    # 규칙 이름은 확정된 읽기로 다시 만든다. node_fix.json이 읽기를 고치기 전에 만든 값이 남아 있다
    for x in rows:
        if x['source']=='rule' and kana.get(x['id']):x['text']=station_reading(kana[x['id']],plainja(ja[x['id']]))
    # 현행 역의 공식 영어 이름(회사 자료·역명판 사진)이 가장 앞선다. 다른 역 이름의 낱말 경계 바탕(known)으로도 쓴다 (사용자 결정 2026-11-24)
    official=load_official()
    # 공식이 있는 노드의 손 표기·위키 로마자는 쓰이지 않는다. 남아 있으면 어느 쪽이 맞는지 사람이 본다
    dead=sorted((set(nodefix)|set(load_jawiki()))&set(official))
    if dead:raise SystemExit(f'en_official에 있는 노드가 en_fix·en_jawiki에도 있습니다: {dead}')
    # 열쇠는 노드(지금 이름) 또는 「노드|일본어 이름」(그 이름일 때만: 폐역의 마지막 이름·기간 있는 옛 이름, 옛 공식 역 일람 로마자 5회차 r3)
    def _named(tab,i,j):
        for k_ in (i+'|'+(j or ''),i+'|'+plainja(j or '')):
            if k_ in tab:return tab[k_]
        return None
    for x in rows:
        v_=official.get(x['id']) or _named(official,x['id'],ja.get(x['id']))
        if v_:x['text']=v_['en'];x['source']='official'
    # 공식을 못 찾은 역은 일본어 위키백과 역 문서 정보칸 로마자가 다음이다(위키 가운데 일본어 위키 최우선, 사용자 결정 2026-11-25). Wikidata 라벨·규칙보다 앞선다.
    # 출처 표시는 wikipedia이고, 아래 규칙 손질(fix_station·번역형 바꾸기)을 거치지 않는다
    jawiki=load_jawiki()
    for x in rows:
        v_=jawiki.get(x['id']) or _named(jawiki,x['id'],ja.get(x['id']))
        if x['source']!='official' and v_:x['text']=v_['en'];x['source']='wikipedia';x['_jawiki']=True
    # 공식이 아닌 라벨의 훈령식·워프로 꼴은 규칙 꼴로 바꾼다(Ensyu Shinmura → Enshushimmura, Miyoshicyo → Miyoshicho) (10-2회차 C10)
    for x in rows:
        if x['source'] in ('official','hand') or x['id'] not in ja or not kana.get(x['id']):continue
        h_=non_hepburn(x['text'],ja[x['id']],kana[x['id']])
        if h_:x['text']=h_;x['source']='rule';x.pop('_jawiki',None)
    # 번역형(植物園→Botanical Garden, 松山市→Matsuyama City, 八木山動物公園→Yagiyama Zoological Park)은 공식이 아닌 라벨에서도 쓰지 않는다.
    # 로마자 꼴(읽기 규칙)로 바꾸고 번역형은 검색 별칭으로 돌려준다. 공항(Airport)은 공항 터미널 규칙(terminal)이 정한 꼴이라 그대로다 (사용자 결정 2026-11-24 영어 이름 원칙 3, 일반화 2026-11-25)
    translated=[]
    def untranslate(x,known=None):
        i=x['id']
        if x['source']=='official' or x.get('_jawiki') or i not in ja or not kana.get(i) or not is_translated(x['text'],ja[i]):return
        translated.append((i,x['text']));x['text']=station_reading(kana[i],plainja(ja[i]));x['source']='rule'
        # 외래어·-mae 규칙을 읽기 꼴에 다시 씌운다(東京国際クルーズターミナル → …Cruise Terminal). 첫 차례는 아래 고리가 씌운다
        if known is not None:
            made=fix_station(ja[i],kana[i],x['text'],known,keep)
            if made:x['text']=made
    for x in rows:untranslate(x)
    # 다른 역 이름의 바탕. 어절이 나뉜 표기만 믿는다
    # 같은 일본어·읽기의 바탕이 여럿이면 행 순서가 아니라 출처 차례(공식 > 일본어 위키 > 그 밖), 같은 차례면 글자 순으로 하나를 고른다.
    # 고른 것과 다른 후보가 있던 열쇠는 data/candidates/en_known_conflicts.json에 남긴다 (10회차 N02)
    _kc={}
    for x in rows:
        # 공식 번역형(市役所 City Hall, 사용자 결정 2026-11-25)은 그 역만의 이름이라 다른 역 이름의 낱말 바탕으로 쓰지 않는다(市役所前 → City Hall-mae가 됨)
        if x['source']!='rule' and x['id'] not in nodefix and not _named(nodefix,x['id'],ja.get(x['id'])) and ('-' in x['text'] or ' ' in x['text'] or len(x['text'])<13) and not _translated_base(x['text'],ja.get(x['id'],'')):
            _kc.setdefault((plainja(ja[x['id']]),kana[x['id']]),set()).add(({'official':0,'wikipedia':1}.get(x['source'],2),x['text'],x['id']))
    # 공식 출처의 철자가 먼저다. 공식 철자에 장음 기호가 있으면 그 철자를 살리고(京都 Kyōto, 神明 Shinmei), 공식끼리 갈리면 장음 기호가 있는 공식 철자가 먼저다
    # (사용자 결정 2026-12-06: 영어 줄기 철자는 공식 철자를 따른다. 9회차 결정 3-6 「규칙 영어의 장음 기호는 공식 이름에 있을 때만」과 같은 뜻).
    # 그다음 모두 대문자가 아닌 것(GOI), 출처 차례, 글자 순. 같은 입력이면 늘 같은 하나를 고른다
    def _kkey(k,c):
        off=c[0]==0
        return (0 if off else 1,0 if off and _MACRON.search(c[1]) else 1,c[1].isupper(),c[0],c[1],c[2])
    known={k:min(v,key=lambda c:_kkey(k,c))[1] for k,v in _kc.items()}
    _kx=sorted(['|'.join(k),sorted(v)] for k,v in _kc.items() if len({t for _,t,_ in v})>1)
    os.makedirs(os.path.join(ROOT,'data','candidates'),exist_ok=True)
    json.dump(_kx,open(os.path.join(ROOT,'data','candidates','en_known_conflicts.json'),'w',encoding='utf-8'),ensure_ascii=False,indent=0)
    print('영어 낱말 바탕이 갈린 열쇠',len(_kx))
    known.update({tuple(k.split('|')):v['en'] for k,v in fix['base'].items()})
    for x in rows:
        i=x['id']
        if x['source']=='official' or x.get('_jawiki'):continue
        v_=nodefix.get(i) or _named(nodefix,i,ja.get(i))
        if v_:x['text']=v_['en'];x['source']='hand';continue
        if x['source']=='hand' or i not in ja:continue
        made=fix_station(ja[i],kana[i],x['text'],known,keep)
        if made:x['text']=made;x['source']='rule'
    for x in rows:untranslate(x,known)
    for x in rows:
        if x['source']=='rule' and x['id'] in ja and kana.get(x['id']):x['text']=stem_macron(ja[x['id']],kana[x['id']],x['text'],known)
    # 기간 있는 옛 이름의 규칙 영어도 같은 규칙(駅前 -ekimae, 丁目 -chome 등)을 그 시절 이름·읽기로 적용한다
    old_ja={(x['id'],x.get('valid_to')):(x['text'],plainkana(x.get('kana'))) for x in names if x['entity_type']=='node' and x['lang']=='ja' and not x.get('line') and x.get('valid_to')}
    for x in names:
        if x['entity_type']!='node' or x['lang']!='en' or x.get('line') or not x.get('valid_to'):continue
        j_,k_=old_ja.get((x['id'],x['valid_to']),(None,None))
        # 옛 이름의 공식(옛 역 일람)·일본어 위키 로마자는 「노드|그 이름」 열쇠로 규칙보다 앞선다
        v_=_named(official,x['id'],j_) if j_ else None
        if v_:x['text']=v_['en'];x['source']='official';continue
        v_=_named(jawiki,x['id'],j_) if j_ else None
        if v_ and x.get('source')!='official':x['text']=v_['en'];x['source']='wikipedia';continue
        # 공식도 일본어 위키 정보칸도 아닌 사람 값(영어 위키 옛 이름 + 현행 공식 꼴 등)은 en_fix node의 「노드|그 이름」 열쇠다. 출처는 hand (10회차 AN-4)
        v_=_named(nodefix,x['id'],j_) if j_ else None
        if v_ and x.get('source')!='official':x['text']=v_['en'];x['source']='hand';continue
        if x.get('source')!='rule':continue
        if j_ and k_:
            made=fix_station(j_,k_,x['text'],known,keep)
            # 이 행은 생성 때 이미 한 번 규칙을 거쳤다. 외래어 낱말이 든 이름은 그때 영어 낱말(Arena·Center)이 됐는데, 그 글자로 다시 넣으면 외래어 규칙이
            # 읽기 로마자를 못 찾아 넘기고 뒤 규칙(-mae)이 읽기 로마자로 덮는다(函館アリーナ前 → Hakodatearina-mae). 다시 만든 값에서 그 영어 낱말이 사라지면
            # 생성 때 값(Hakodate Arena-mae)을 그대로 둔다. 낱말이 남는 값(スポーツセンター前 Sports Center-mae: 공식 이름 바탕으로 나뉨)은 다시 만든 값을 쓴다 (9회차 N01)
            if made and any(KATAKANA[w].lower() in x['text'].lower() and KATAKANA[w].lower() not in made.lower() for w in KATA_WORDS if w in plainja(j_)):made=None
            if made:x['text']=made
            x['text']=stem_macron(j_,k_,x['text'],known)
    # 노선 전용 이름 행(그 노선 표기, 기간 없음)의 일본어·읽기가 그 노드 기본 이름과 같으면 영어도 기본 행의 것이다. 노선 행은 규칙으로 만들어져
    # 공식 영어가 있는 역도 그 노선 화면에서만 규칙 꼴이었다(大和八木 Yamatoyagi ↔ 공식 Yamato-Yagi, 宮島ボートレース場 Miyajima boat race-jo, 10-2회차)
    _base={x['id']:x for x in rows}
    _lja={(x['id'],x['line']):x for x in names if x['entity_type']=='node' and x['lang']=='ja' and x.get('line') and not x.get('valid_from') and not x.get('valid_to')}
    for x in names:
        if x['entity_type']!='node' or x['lang']!='en' or not x.get('line') or x.get('valid_from') or x.get('valid_to') or x.get('source')!='rule':continue
        j_=_lja.get((x['id'],x['line']));b_=_base.get(x['id'])
        if not j_ or not b_ or x['id'] not in ja:continue
        if plainja(j_['text'])==plainja(ja[x['id']]) and plainkana(j_.get('kana'))==plainkana(kana.get(x['id'])):x['text']=b_['text'];x['source']=b_['source']
    # 노선 전용 행·기간 있는 행 모두: 같은 노드·노선·기간의 일본어 이름이 「노드|이름」 공식 열쇠에 있으면 공식이 앞선다. 노선 전용 기간 행
    # (蛍茶屋支線 浜町アーケード 2018~)은 위 두 경로(기간 끝 있는 옛 이름·기간 없는 노선 행) 어디에도 들지 않아 규칙 꼴로 남았다 (10-2회차 D1).
    # 공식이 없으면 같은 노드의 노선 아닌 행 가운데 일본어·읽기가 같은 공식 행의 영어를 쓴다
    _jrow={(x['id'],x.get('line'),x.get('valid_from'),x.get('valid_to')):x for x in names if x['entity_type']=='node' and x['lang']=='ja'}
    # 빌려 오는 것은 공식뿐이다. 손 값·위키 로마자(옛 이름 행의 Ugoayukawa)는 규칙 꼴(Ugo-Ayukawa)과 근거 다툼이 있어 옮기지 않는다
    _same={}
    for x in names:
        if x['entity_type']!='node' or x['lang']!='en' or x.get('line') or x.get('source')!='official':continue
        j_=_jrow.get((x['id'],None,x.get('valid_from'),x.get('valid_to')))
        if not j_:continue
        k_=(x['id'],plainja(j_['text']),plainkana(j_.get('kana')))
        _same.setdefault(k_,x)
    for x in names:
        if x['entity_type']!='node' or x['lang']!='en' or x.get('source')=='official':continue
        if not x.get('line') and not x.get('valid_from'):continue
        j_=_jrow.get((x['id'],x.get('line'),x.get('valid_from'),x.get('valid_to')))
        if not j_:continue
        v_=_named(official,x['id'],j_['text'])
        if v_:x['text']=v_['en'];x['source']='official';continue
        if not x.get('line') or x.get('source')!='rule':continue
        b_=_same.get((x['id'],plainja(j_['text']),plainkana(j_.get('kana'))))
        if b_:x['text']=b_['text'];x['source']=b_['source']
    for x in rows:x.pop('_jawiki',None)
    return translated
