# -*- coding: utf-8 -*-
# 일본어 읽기를 한글 표기로 옮기는 규칙. 나무위키 표기와 맞춘 지명·외래어 표를 함께 쓴다
import re,os,json
Y={'きゃ':'캬','きゅ':'큐','きょ':'쿄','しゃ':'샤','しゅ':'슈','しょ':'쇼','ちゃ':'차','ちゅ':'츄','ちょ':'초','にゃ':'냐','にゅ':'뉴','にょ':'뇨','ひゃ':'햐','ひゅ':'휴','ひょ':'효','みゃ':'먀','みゅ':'뮤','みょ':'묘','りゃ':'랴','りゅ':'류','りょ':'료','ぎゃ':'갸','ぎゅ':'규','ぎょ':'교','じゃ':'자','じゅ':'주','じょ':'조','ぢゃ':'자','ぢゅ':'주','ぢょ':'조','びゃ':'뱌','びゅ':'뷰','びょ':'뵤','ぴゃ':'퍄','ぴゅ':'퓨','ぴょ':'표','うぇ':'웨','うぃ':'위','うぉ':'워','ふぁ':'파','ふぃ':'피','ふぇ':'페','ふぉ':'포','てぃ':'티','でぃ':'디','しぇ':'셰','じぇ':'제','ちぇ':'체'}
T=dict(zip('あいうえおかきくけこさしすせそたちつてとなにぬねのはひふへほまみむめもやゆよらりるれろわをがぎぐげござじずぜぞだぢづでどばびぶべぼぱぴぷぺぽ',
 '아이우에오카키쿠케코사시스세소타치츠테토나니누네노하히후헤호마미무메모야유요라리루레로와오가기구게고자지즈제조다지즈데도바비부베보파피푸페포'))
V={}
for s,v in zip('あいうえお',('a','i','u','e','o')):V[s]=v
ROW={'a':'かさたなはまやらわがざだばぱゃ','i':'きしちにひみりぎじぢびぴ','u':'くすつぬふむゆるぐずづぶぷゅ','e':'けせてねへめれげぜでべぺ','o':'こそとのほもよろごぞどぼぽょを'}
vow={ch:k for k,v in ROW.items() for ch in v}
def vowel_of(ch):
    return V.get(ch) or vow.get(ch)
def jong(sy,code):
    n=ord(sy)-0xAC00
    return sy if n<0 or n>11171 or n%28 else chr(ord(sy)+code)
def hira(k):
    return ''.join(chr(ord(c)-0x60) if 'ァ'<=c<='ヶ' else c for c in k)
# 'う'로 시작하는 고유어 형태소. 이름에 그 한자가 있으면 앞 음절의 장음이 아니다
UMORPH=(('うら','浦'),('うみ','海'),('うし','牛'),('うち','内'),('うえ','上'),('うわ','上'),('うた','歌'),('うね','畝'),('うさ','鵜'),('うさ','宇'),('うじ','宇'),('うと','宇'),('うつ','宇'),('うわ','宇'),('う','由宇'),('うお','魚'),('うさ','兎'),('うち','有知'),('うら','裏'))
# 이름의 가타카나는 소리가 아니라 원어로 옮긴다. 외래어 표 하나: {가타카나: (한국어, 영어)}. 한 언어만 정한 낱말은 다른 칸이 None이고,
# 그 언어는 읽기 규칙으로 옮긴다 (10회차 F2 N07: 전에는 ko.LOAN·en_rules.KATAKANA 두 표)
LOANWORDS={
'センター':('센터','Center'),'ターミナル':('터미널','Terminal'),'トロッコ':('토롯코',None),'ビル':('빌','Building'),'ダム':('댐','Dam'),'ドーム':('돔','Dome'),
'キャンパス':('캠퍼스','Campus'),'アイランド':('아일랜드','Island'),'スキー':('스키','Ski'),'シーサイド':('시사이드','Seaside'),'ランド':('랜드',None),'ケーブル':('케이블','Cable'),'ゴルフ':('골프','Golf'),
'ポートタウン':('포트타운',None),'ウッディタウン':('우디타운',None),'ニセコ':('니세코',None),'サッポロビール':('삿포로비루',None),'アイル':('아일',None),'エクスプレス':('익스프레스',None),
'レール':('레일',None),'トマム':('토마무',None),'ロイズタウン':('로이즈타운',None),'ラベンダー':('라벤더','Lavender'),'ウェスパ':('웨스파',None),'ゲートウェイ':('게이트웨이',None),'レイクタウン':('레이크타운',None),
'ヴィレッジ':('빌리지','Village'),'サッカースタジアム':('사커스타디움','Soccer Stadium'),'フラワーパーク':('플라워파크',None),'ヤナバスキー':('야나바스키',None),'エスタ':('에스타','Esta'),'ハーバーランド':('하버랜드',None),
'マキノ':('마키노',None),'ユニバーサルシティ':('유니버설시티',None),'タウン':('타운',None),'ビーチ':('비치','Beach'),'ポートピア':('포트피아',None),'オレンジタウン':('오렌지타운',None),
'スペースワールド':('스페이스월드',None),'バルーン':('벌룬','Balloon'),'ハウステンボス':('하우스텐보스',None),'スカイツリー':('스카이트리',None),'ワールドスクウェア':('월드스퀘어',None),'ユーカリ':('유카리',None),
'ニュータウン':('뉴타운',None),'プラーザ':('플라자',None),'グランベリーパーク':('그랜베리파크',None),'ヒルズ':('힐스',None),'ライン':('라인',None),'ファミリー':('패밀리','Family'),'ライブ':('라이브',None),
'センタープール':('센터풀',None),'マリア':('마리아',None),'バスセンター':('버스센터',None),'ロープウェイ':('로프웨이','Ropeway'),'アリーナ':('아레나','Arena'),'アート':('아트','Art'),
'プール':('풀','Pool'),'マタギ':('마타기',None),'ソシオ':('소시오',None),'セントラルパーク':('센트럴파크',None),'クルーズターミナル':('크루즈터미널','Cruise Terminal'),'テレコムセンター':('텔레콤센터',None),
'ビッグサイト':('빅사이트',None),'テニス':('테니스',None),'フイルム':('필름',None),'スポーツセンター':('스포츠센터','Sports Center'),'テレポート':('텔레포트',None),'ハイランド':('하이랜드','Highland'),
'テクノ':('테크노',None),'モール':('몰','Mall'),'グランドプラザ':('그랜드플라자','Grand Plaza'),'トヨタモビリティ':('토요타모빌리티',None),'スクエア':('스퀘어',None),
'クロスベイ':('크로스베이','Cross Bay'),'オークスカナルパークホテル':('오크스카날파크호텔','Oaks Canal Park Hotel'),'インテック':('인텍','Intec'),'エンゼルランド':('엔젤랜드',None),
'ハートピア':('하트피아',None),'スポーツ':('스포츠',None),'サンドーム':('선돔',None),'ハーモニーホール':('하모니홀',None),'ベル':('벨','Bell'),'ジヤトコ':('자트코',None),'フルーツパーク':('프루츠파크',None),
'アスモ':('아스모','Asmo'),'アプト':('아프트',None),'ナゴヤドーム':('나고야돔',None),'リハビリセンター':('리하비리센터',None),'モレラ':('모레라',None),'サーキット':('서킷',None),'フジテック':('후지텍',None),
'セラ':('세라',None),'スクリーン':('스크린',None),'コウノトリ':('코우노토리',None),'コスモスクエア':('코스모스퀘어',None),'ビジネスパーク':('비즈니스파크',None),'トレードセンター':('트레이드센터',None),
'フェリーターミナル':('페리터미널',None),'フラワータウン':('플라워타운',None),'ポートターミナル':('포트터미널',None),'アイランドセンター':('아일랜드센터',None),'マリンパーク':('마린파크',None),
'パークタウン':('파크타운','Park Town'),'フォーゲルパーク':('포겔파크',None),'イングリッシュガーデン':('잉글리시가든','English Garden'),'ハレノワ':('하레노와',None),'ミュージアム':('뮤지엄',None),
'ボートレース':('보트레이스','Boat Race'),'デンテツターミナルビル':('덴테츠터미널빌','Dentetsu Terminal Building'),'グランド':('그랜드','Ground'),'コスタ':('코스타',None),
'スタジアムシティノース':('스타디움시티노스','Stadium City North'),'スタジアムシティサウス':('스타디움시티사우스','Stadium City South'),'アーケード':('아케이드','Arcade'),
'メディカルセンター':('메디컬센터','Medical Center'),'ノーフォーク':('노퍽',None),'ガーラ':('갈라',None),'リゾートゲートウェイ':('리조트게이트웨이',None),'ディズニーランド':('디즈니랜드',None),
'ベイサイド':('베이사이드',None),'ディズニーシー':('디즈니시',None),'ステーション':('스테이션',None),'グリーンスタジアム':('그린스타디움','Green Stadium'),'アパート':('아파트','Apartment'),
'シューパロ':('슈파로',None),'マインパーク':('마인파크','Mine Park'),'トヨタ':('토요타','Toyota'),'バス':('버스','Bus'),'ライナー':('라이너',None),'ディズニーリゾートライン':('디즈니리조트라인',None),
'モノレール':('모노레일','Monorail'),'ブルーライン':('블루라인',None),'グリーンライン':('그린라인',None),'シーサイドライン':('시사이드라인',None),'グランドホテル':('그랜드호텔','Grand Hotel'),'シオン':('시온',None),
'トンネル':(None,'Tunnel'),
# 영어 외래어(규칙 영어가 읽기 그대로 이어 Gurandohoteru·Puru Center가 됨, 10-2회차 C-1). 한국어도 일본어 읽기(호테루·보토·라구비·돗쿠)가 아니라
# 원어 표기로 옮긴다(DESIGN §9.2 외래어, 12회차 2차 동결 독립 감사 1회차 F2). ドック는 나무위키 하코다테도크마에의 「도크」.
# 비(非)영어 낱말·약어(ビール 네덜란드어, アルミ 약어)와 읽기 규칙이 이미 원어와 같은 낱말(ガス 가스, バザー 바자)은 한국어를 읽기 규칙에 둔다
'ホテル':('호텔','Hotel'),'パーク':('파크','Park'),'ラグビー':('럭비','Rugby'),'フェア':('페어','Fair'),'ボート':('보트','Boat'),'ドック':('도크','Dock'),'ガス':(None,'Gas'),'ビール':(None,'Beer'),'サッカー':('사커','Soccer'),'レジャー':('레저','Leisure'),'バザー':(None,'Bazaar'),'フォトデッキ':('포토덱','Photo Deck'),'スカイロード':('스카이로드','Sky Road'),'ポートアイランド':('포트아일랜드','Port Island'),'コンピュータ':('컴퓨터','Computer'),'ロープウェー':('로프웨이','Ropeway'),'アルミ':(None,'Aluminum'),
# 가타카나 한 덩어리로 붙은 겹낱말은 한국어에서 그 덩어리째 찾으므로 덩어리 그대로 둔다(영어는 낱말마다 옮겨 이어 영어 칸 없음).
# グラウンド(ground)는 グランド(grand, 그랜드)와 다른 낱말이다
'プールセンター':('풀센터',None),'レジャーセンター':('레저센터',None),'グラウンド':('그라운드',None),'キャンプ':('캠프',None),'キャンプカー':('캠프카',None),'チェーン':('체인',None),
'ドリーム':('드림',None),'ドリームランド':('드림랜드',None),'ランドモノレール':('랜드모노레일',None),'プレイピア':('플레이피아',None),
# 외래어 낱말 여럿이 붙은 이름(スペースワールド, レジャーセンター)은 낱말마다 옮겨 잇는다(en_rules.katakana). 낱말로 다 옮겨지는 겹낱말은 영어 칸을 두지 않는다.
# 회사 이름의 가타카나(トヨペット·チエン·テーオー)도 한 낱말로 뗀다 (10-2회차 C1)
'スペース':(None,'Space'),'ワールド':(None,'World'),'トヨペット':(None,'Toyopet'),'チエン':('체인','Chain'),'テーオー':(None,'Teo'),
'ヤングランド':(None,'Young Land'),'フラワー':(None,'Flower'),'セントラル':(None,'Central'),'ビジネス':(None,'Business'),
}
LOAN={k:v[0] for k,v in LOANWORDS.items() if v[0]}
def _en_drops(k,name):
    """영어 규칙(en_rules.contract: 한자별 읽기 표로 나눈 같은 한자 안에서만 장음을 줄임, 熟字訓 ONE_WORD·알려진 읽기 표 포함)이 읽기 k에서 지우는
    글자 자리. 한국어 장음 판정이 같은 자리를 줄이게 한다(10회차 F2 N08, 11회차 묶음 3 사용자 결정: 장음은 같은 한자 안에서만 — 横岡 요코오카, 青梅橋 오메바시).
    이름이 없으면 None(아래 옛 규칙)"""
    if not name or not k:return None
    import en_rules
    return en_rules.contract_drops(k,name)
def conv(k,name=''):
    k=hira(k)
    k=re.sub(r'[（(].*?[)）]','',k)
    k=re.sub(r'[^ぁ-ゖ]','',k)
    # 노선 이름(line)은 읽기에서 꼬리(せん·ほんせん…)를 떼고 들어온다. 표기에도 같은 꼬리를 떼야 장음 판정이 읽기와 한자를 바르게 맞춘다
    # (남겨 두면 広|尾·ノ|内·ノ|浦처럼 한자 경계를 넘어 줄였다: 都電広尾線 히로선, 11회차 N08 점검)
    nm_=re.sub(r'[（(].*?[)）]','',name)
    if not k.endswith('せん'):nm_=re.sub(r'(新幹線|本線|支線|線)$','',nm_)
    drops=_en_drops(k,nm_)
    def _cut(p):
        # 읽기에서 p 자리 한 글자를 지우면 영어 판정 자리도 한 칸씩 당긴다
        return None if drops is None else {x-(x>p) for x in drops if x!=p}
    if '飯' in name:
        m=re.search('いい(?=.)',k)
        if m:k=k[:m.start()+1]+k[m.start()+2:];drops=_cut(m.start()+1)
    if 'にい' in k and '新' in name and not re.search('新[居井町]',name):
        p=k.index('にい');k=k[:p+1]+k[p+2:];drops=_cut(p+1)
    keep=set()
    for m,c in UMORPH+(('うら','のうら'),('うし','うしく')):
        if c in name and '河内' not in name:
            # 그 한자의 읽기로 볼 자리만 지킨다. 이름 속 한자 위치와 읽기 속 위치가 가까운 것 하나씩이다
            # (上野公園 うえのこうえん의 こうえん 속 うえ는 上이 아니다)
            cand=[x.start() for x in re.finditer(m,k)]
            for p in (y.start() for y in re.finditer(re.escape(c),name)):
                best=min(cand,key=lambda s:abs(s/len(k)-p/len(name)),default=None)
                if best is not None and abs(best/len(k)-p/len(name))<=.3:keep.add(best)
    o=[];i=0;last=None;dropped=False
    while i<len(k):
        two=k[i:i+2]
        if two in Y:
            o.append(Y[two]);last=two[1];i+=2;dropped=False;continue
        c=k[i]
        if c=='ん':
            if o:o[-1]=jong(o[-1],4)
            i+=1;last='ん';dropped=False;continue
        if c=='っ':
            if o:o[-1]=jong(o[-1],19)
            i+=1;last='っ';dropped=False;continue
        v=vowel_of(last) if last else None
        nxt=k[i+1:i+2]
        if drops is not None:lng=i in drops
        else:lng=(c=='う' and v in('o','u') and i not in keep and nxt!='ん') or (c=='お' and nxt!='ん' and '尾' not in name and (last in('お','と','こ','ほ','ょ') or (last=='ど' and nxt in('り','し')) or (last=='ご' and nxt=='り')))
        if lng and not dropped:
            i+=1;dropped=True;continue
        dropped=False
        if c in T:
            o.append(T[c]);last=c
        i+=1
    return ''.join(o)
FIX={'토쿄':'도쿄','쿄토':'교토','코베':'고베'}
# 옛 국명 접두(能登·陸前 등). 역 이름 앞에 붙은 국명은 따로 읽는다: 접두와 뒤 지명 사이의 장음을 합치지 않고(能登小木 노토오기), 영어는 하이픈으로 뗀다(Rikuzen-Takata).
# en_rules.py가 같은 표를 쓴다 (2회차 종합 K17)
# 下野의 옛 읽기 しもずけ(しもづけ의 현대 가나, 1990-12-01 전 JR 烏山線·日光線 역 이름 읽기)도 같은 국명 접두다. 『停車場一覧』 1966(NDL PID 1873236)이 「SHIMOZUKE- HANAOKA」로 뗀다
# (12회차 2차 동결 독립 감사 1회차 F1 2026-12-17)
PROVINCE=(('陸前','りくぜん','Rikuzen'),('陸中','りくちゅう','Rikuchu'),('陸奥','むつ','Mutsu'),('羽前','うぜん','Uzen'),('羽後','うご','Ugo'),('岩代','いわしろ','Iwashiro'),
    ('磐城','いわき','Iwaki'),('常陸','ひたち','Hitachi'),('下野','しもつけ','Shimotsuke'),('下野','しもずけ','Shimozuke'),('上総','かずさ','Kazusa'),('下総','しもうさ','Shimosa'),('武蔵','むさし','Musashi'),
    ('相模','さがみ','Sagami'),('越後','えちご','Echigo'),('越中','えっちゅう','Etchu'),('越前','えちぜん','Echizen'),('能登','のと','Noto'),('加賀','かが','Kaga'),
    ('若狭','わかさ','Wakasa'),('信濃','しなの','Shinano'),('美濃','みの','Mino'),('飛騨','ひだ','Hida'),('三河','みかわ','Mikawa'),('尾張','おわり','Owari'),
    ('伊勢','いせ','Ise'),('近江','おうみ','Omi'),('丹波','たんば','Tamba'),('丹後','たんご','Tango'),('但馬','たじま','Tajima'),('播磨','はりま','Harima'),
    ('紀伊','きい','Kii'),('備前','びぜん','Bizen'),('備中','びっちゅう','Bitchu'),('備後','びんご','Bingo'),('美作','みまさか','Mimasaka'),('安芸','あき','Aki'),
    ('周防','すおう','Suo'),('長門','ながと','Nagato'),('石見','いわみ','Iwami'),('出雲','いずも','Izumo'),('因幡','いなば','Inaba'),('伯耆','ほうき','Hoki'),
    ('阿波','あわ','Awa'),('讃岐','さぬき','Sanuki'),('伊予','いよ','Iyo'),('土佐','とさ','Tosa'),('筑前','ちくぜん','Chikuzen'),('筑後','ちくご','Chikugo'),
    ('豊前','ぶぜん','Buzen'),('豊後','ぶんご','Bungo'),('肥前','ひぜん','Hizen'),('肥後','ひご','Higo'),('日向','ひゅうが','Hyuga'),('大隅','おおすみ','Osumi'),('薩摩','さつま','Satsuma'))
# 국명 글자 바로 뒤에 붙어 한 지명을 이루는 꼬리 한자. 伊勢町·信濃橋·三河島·越前堀·筑後川·伊勢山은 「국명+지명」이 아니라 그 이름 하나다
_PV_TAIL='町橋堀島台屋野川山崎座口通'
_PV_WHOLE=(('武蔵野','むさしの'),)
def province(nm,k):
    """국명 접두와 나머지 (접두, 접두 읽기, 영어, 나머지 이름, 나머지 읽기).
    나머지가 꼬리 한자 하나뿐이거나(伊勢町·信濃橋·三河島), 꼬리 한자 뒤에 또 꼬리 한자·丁目·駅이 오면(尾張屋橋·三河台町·土佐堀四丁目·美濃町駅前)
    국명 접두가 아니라 한 지명이다. 나머지가 지명으로 시작하면(陸中野田·越後堀之内·丹後山田) 접두로 뗀다 (9회차 N04: 전에는 나머지 한 글자·꼬리 한자도 떼어 지명을 쪼갰다)"""
    # 국명으로 시작하지만 그 자체가 한 지명인 이름은 떼지 않는다 (武蔵野競技場前 → Musashino-Kyogijo-mae. 9-2회차 사용자 결정 2-10, 2026-12-04)
    if any(nm.startswith(j_) and hira(k).startswith(h_) for j_,h_ in _PV_WHOLE):return None
    for j,h,e in PROVINCE:
        if nm.startswith(j) and hira(k).startswith(h) and len(nm)-len(j)>=1 and len(k)-len(h)>=2 and nm[len(j)] not in 'ノの之ケヶ':
            r=nm[len(j):]
            if len(r)==1 and r in _PV_TAIL:return None
            if len(r)>=2 and r[0] in '町橋堀島台屋' and (r[1] in _PV_TAIL or r[1]=='駅' or re.match(r'[一二三四五六七八九十]+丁目',r[1:])):return None
            return j,h,e,r,hira(k)[len(h):]
    return None
# 읽기만으로 정할 수 없는 지명 형태소
MORPH=(('桟橋','さんばし','잔교'),('直方','のおがた','노가타'),('真岡','もおか','모오카'),('穴生','あのお','아노'),('穴太','あのお','아노'),('青海','おうみ','오미'),('椎名','しいな','시나'),('椎柴','しいしば','시시바'))
# 지명이 아닌 한자어는 한국 한자음으로 읽는다. 일본어 읽기를 그대로 옮기면 읽기 어렵다 (사용자 지시, 2026-11-03: 太平洋石炭販売輸送臨港線)
# 한자와 읽기가 둘 다 맞을 때만 바꾼다. 긴 말을 먼저 본다
SINO=sorted((('循環','じゅんかん','순환'),('太平洋','たいへいよう','태평양'),('石炭','せきたん','석탄'),('販売','はんばい','판매'),('輸送','ゆそう','수송'),('臨港','りんこう','임항'),
    ('臨海','りんかい','임해'),('電気','でんき','전기'),('市営','しえい','시영'),('縦貫','じゅうかん','종관'),('支線','しせん','지선'),('軌道','きどう','궤도'),
    ('鉱業','こうぎょう','광업'),('炭鉱','たんこう','탄광'),('森林','しんりん','삼림'),('専用','せんよう','전용'),('貨物','かもつ','화물'),('拓殖','たくしょく','척식'),
    ('殖産','しょくさん','식산'),('開発','かいはつ','개발'),('産業','さんぎょう','산업'),('製紙','せいし','제지'),('興業','こうぎょう','흥업'),('汽船','きせん','기선'),
    ('鋼索','こうさく','강삭'),('索道','さくどう','삭도'),('運輸','うんゆ','운수'),('連絡','れんらく','연락'),('短絡','たんらく','단락'),('鉄道','てつどう','철도'),
    ('地方','ちほう','지방'),('県営','けんえい','현영'),('軽便','けいべん','경편'),('登山','とざん','등산'),('炭礦','たんこう','탄광'),('炭砿','たんこう','탄광'),
    ('電車','でんしゃ','전차'),('埠頭','ふとう','부두'),('金属','きんぞく','금속'),('鉱山','こうざん','광산'),('公用','こうよう','공용'),('海陸','かいりく','해륙'),
    ('電灯','でんとう','전등'),('自動車','じどうしゃ','자동차'),('交通','こうつう','교통'),('無軌道','むきどう','무궤도'),('連隊','れんたい','연대'),('演習','えんしゅう','연습'),
    ('交通局','こうつうきょく','교통국'),('電鉄','でんてつ','전철')),
    key=lambda x:-len(x[0]))
# 끝 港이 앞 한 글자와 한 낱말을 이루는 한자어. 이 꼴로 끝나는 이름은 「항」으로 떼지 않는다 (station의 港 규칙)
PORT_NOUN=('築港','臨港','軍港','漁港','商港','開港','外港','内港')
# 나무위키에서 어두를 예사소리로 굳혀 쓰는 지명
PLACE=(('東京','とうきょう','도쿄'),('京都','きょうと','교토'),('神戸','こうべ','고베'),('熊本','くまもと','구마모토'),('鹿児島','かごしま','가고시마'),('徳島','とくしま','도쿠시마'),('高知','こうち','고치'),('富山','とやま','도야마'),('栃木','とちぎ','도치기'),('東海','とうかい','도카이'),('東北','とうほく','도호쿠'),('九州','きゅうしゅう','규슈'))
# 나무위키 > 위키데이터 > 규칙 순서로 만든 역 이름 표
# 표는 재배포하지 않는 원천 스냅샷이라 data/imports에 둔다. 모듈을 불러오는 것만으로는 얹지 않는다(NW는 빈 표 = 규칙 표기만).
# 표를 쓰는 생성기(gen_source.py, gen_extra.py)만 use_namuwiki()를 한 번 부른다. 컴파일과 그 밖의 도구는 부르지 않으므로 imports가 있는 로컬과 없는 CI의
# 결과가 같다. 전에는 환경 변수 NW_OFF를 import 앞에서 정해 모듈 적재 동작을 바꿨다 (10회차 A13)
NW={}
from lib import source_on
def use_namuwiki():
    """나무위키·위키데이터로 고른 표기 표를 얹는다. 출처 스위치에서 나무위키를 끄면 규칙 표기만 쓰고, Wikidata를 끄면 Wikidata 라벨로 고른 표기를 버린다 (data/sources.json)"""
    if not source_on('namuwiki'):return
    f=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..','data','imports','namuwiki','names_ko.json')
    # 표의 'rule' 행은 예전 규칙으로 만든 값을 굳혀 둔 것이라 쓰지 않는다. 규칙을 고치면 다시 만들어진다 (地方事務所裏 치호지무쇼라, 雄鎮内 유우친나이)
    # 'rule+wikidata' 행은 「규칙 결과가 위키데이터 라벨과 같음」(DESIGN §9.2)이라 지금 규칙 결과와 같을 때만 쓴다. 예전 규칙과 같았던 라벨이 지금 규칙(「・」→「·」)을 덮었다
    # (鳴尾・武庫川女子大前 나루오무코가와조시다이마에, 11회차 1차 전수 점검 D3). 위키데이터 라벨은 대조용이다(§9.2 2순위)
    t_=json.load(open(f,encoding='utf-8'))
    def _rw(k,v):
        nm,kana=k.split('|',1);r=station(kana,nm)
        return r[:-2]+'역' if nm.endswith('駅') and r.endswith('에키') else r
    NW.update({k:v for k,v in t_.items() if (source_on('wikidata') or 'wikidata' not in v[1]) and v[1]!='rule' and (v[1]!='rule+wikidata' or _rw(k,v)==v[0])})
def station(k,name='',sino=False):
    # 이름의 가타카나 구간은 표기 사전으로, 나머지는 읽기 규칙으로 옮긴다
    nm=re.sub(r'[（(].*?[)）]','',name)
    raw=re.sub(r'[（(].*?[)）]','',k)
    if nm.strip()+'|'+raw in NW:return NW[nm.strip()+'|'+raw][0]
    # 「・」로 이은 두 이름(茶山・京都芸術大学, 芳賀・高根沢工業団地)은 따로 옮겨 「·」로 잇는다. 나무위키 제목 꼴(모토마치·츄카가이, 즈시·하야마)과 같게.
    # 가타카나 외래어 구 안의 점(ベイサイド・ステーション)은 이름 둘이 아니라 한 낱말 구라 지금처럼 붙인다 (10-2회차 2026-12-08).
    # 한쪽만 가타카나여도 외래어 구다(東京ディズニーランド・ステーション 「… Station」, 11회차 D3)
    if '・' in nm and '・' in raw and nm.count('・')==raw.count('・'):
        np_,kp_=nm.split('・'),raw.split('・')
        if not any(re.fullmatch(r'[ァ-ヶー]+',x.strip()) for x in np_):
            return '·'.join(station(b,a) for a,b in zip(np_,kp_))
    k=hira(raw)
    for j,h,r in MORPH:
        if j in nm and h in k:
            a,b=k.split(h,1);c=nm.split(j,1)
            return (station(a,c[0]) if a else '')+r+(conv(b,c[1]) if b else '')
    for j,h,r in (SINO if sino else ()):
        if j in nm and h in k:
            a,b=k.split(h,1);c=nm.split(j,1)
            left=station(a,c[0],True) if a else ''
            right=station(b,c[1],True) if b else ''
            # 지명과 한자어 사이는 띄어 쓴다 (카시마 임항선, 도야마 지방철도 사사즈선). 한자어끼리는 붙인다
            gap=' ' if left and not any(c[0].endswith(x) for x,_,_ in SINO) else ''
            gap2=' ' if right and (j=='鉄道' or not any(c[1].startswith(x) for x,_,_ in SINO)) else ''
            return left+gap+r+gap2+right
    # 空港은 港보다 먼저 본다. 港 규칙이 「空港」을 「空」+항(쿠항)으로 자른다
    if '空港' in nm and 'くうこう' in k:
        a,b=k.split('くうこう',1);c=nm.split('空港',1)
        return (station(a,c[0]) if a else '')+'공항'+(station(b,c[1]) if b else '')
    # 港이 앞 한 글자와 붙어 한 낱말(築港 칫코·臨港 린코처럼 「항구를 쌓음」「항구에 닿음」 같은 보통 명사)이면 「○○의 항구」가 아니다.
    # 낱말을 쪼개 앞 글자만 읽고 「항」을 붙이지 않고(칫항·린항·헤이사카린항) 이름 전체를 읽기대로 옮긴다 (12회차 .34 독립 전수 점검)
    if nm.endswith('港') and k.endswith('こう') and len(nm)>1 and not nm.endswith(PORT_NOUN):
        return station(k[:-2],nm[:-1])+'항'
    for j_,h_,r_ in PLACE:
        if nm.startswith(j_) and k.startswith(h_) and len(nm)>len(j_):
            return r_+station(k[len(h_):],nm[len(j_):])
    pv=province(nm,k)
    if pv:return conv(pv[1],pv[0])+station(pv[4],pv[3])
    prefix=''
    if nm.startswith('JR') and k.startswith('じぇいあーる'):
        prefix='JR ';k=k[len('じぇいあーる'):];nm=nm[2:]
    parts=[];rest=k
    for tok in sorted(re.findall('[ァ-ヺー]{2,}',nm),key=nm.find):
        h=hira(tok)
        if tok in LOAN and h in rest:
            a,rest=rest.split(h,1)
            if a:parts.append(conv(a,nm))
            parts.append(LOAN[tok])
    if parts:
        if rest:parts.append(conv(rest,nm))
        return prefix+''.join(parts)
    r=conv(rest,nm)
    if prefix:return prefix+r
    if nm in ('東京','京都','神戸') and r in FIX:r=FIX[r]
    for a,b in (('토카이도','도카이도'),('토호쿠','도호쿠'),('큐슈','규슈')):
        if r.startswith(a):r=b+r[len(a):]
    return r
def line(k,name=''):
    k=re.sub(r'[（(].*?[)）]','',k)
    k=re.sub(r'^じぇ[いえ]?あーる','',k)
    suf=''
    for a,b in (('しんかんせん',' 신칸센'),('ほんせん',' 본선'),('しせん',' 지선'),('せん','선')):
        if a=='しせん' and not re.sub(r'[（(].*?[)）]','',name).endswith('支線'):continue
        if k.endswith(a):
            k=k[:-len(a)];suf=b;break
    r=station(k,name,True)
    r=(r+suf).strip()
    return {'오사카칸조선':'오사카 순환선'}.get(r,r)
