# 계통 읽기와 역 읽기가 엇갈린 28행 (9-2회차, 2026-12-04)

사용자 결정 2-1: 「지금 값·옛 값에 매이지 말고 실제 사실을 적어 대립을 없앤다」. 엇갈린 계통 28행에 걸린 역 21곳의 읽기를 역마다 다시 대조했다.

결론: 21곳 모두 역 쪽 읽기가 맞다. 계통 읽기 표(`kana_fix.json`의 `route:` 행)의 값은 예전 역 읽기의 사본이었고(행의 `source`가 「names.sqlite node kana: …」), 역 읽기를 근거로 고친 뒤에도 사본이 남아 있었다. 28행을 지워 규칙(계통 읽기 = 양 끝 역 읽기)에 맡겼다. 역 읽기는 하나도 바꾸지 않았다.

| 역(노선) | 맞는 읽기 | 틀린 사본 | 근거 | 세기 |
|---|---|---|---|---|
| 平田町(名古屋市電 葵町線 등 3계통) | へいでんちょう | ひらたちょう | ja.wikipedia 名古屋市電葵町線·東片端線 「平田町（へいでんちょう）停留場」(저장소 캐시); railforum 昭和 p1132 「平田町… へいでんちょう」 | 서로 다른 계통 2 |
| 東新町(名古屋市電 高岳線 등 2계통) | ひがししんちょう | ひがししんまち | ja.wikipedia 名古屋市電高岳線·栄町線·高岳延長線 停留場 표 「東新町（ひがししんちょう）」(캐시); railforum 昭和 p1132·p1135 | 2 |
| 本町四丁目(横浜市電 羽衣町線) | ほんちょうよんちょうめ | ほんまちよんちょうめ | railforum 昭和 p684·p695 「本町四丁目 ほんちょうよんちょうめ」(神奈川 横浜市中区); ja.wikipedia 「本町 (横浜市)」 「本町（ほんちょう）」. ほんまち는 大阪市電 靱本町線의 같은 이름 | 2 |
| 大石(三重電気鉄道 松阪線) | おいし | おおいし | ja.wikipedia 三重電気鉄道松阪線 駅 표 「大石駅 おいし」(캐시); N05 노선 자료 | 2 |
| 金津(京福 永平寺線) | かなづ | あわらおんせん | ja.wikipedia 京福電気鉄道永平寺線 駅 표 「金津駅（現芦原温泉駅） かなづ」(캐시); railforum 昭和 p823. 사본은 지금 역 이름(芦原温泉)의 읽기 | 2 |
| 野面(筑豊鉱業鉄道) | のぶ | のづら | railforum 1953·昭和; ja.wikipedia(캐시) 「野面（のぶ）駅」 | 2 |
| 平取(沙流鉄道) | ひらとり | びらとり | 『鉄道停車場一覧』昭和9年(NDL 1212697) 「平取ひらとり」; 『鉄道旅客手小荷物運賃算出表』1937(NDL 1236762); railforum 昭和. 지금 町 이름은 びらとり지만 역 이름은 ひらとり | 공식 2 |
| 丸亀通町(琴平参宮電鉄) | まるがめとおりちょう | まるがめとおりまち | 『鉄道停車場一覧』昭和12年(NDL 1207554) 「丸龜通町まるがめとほりちやう」; railforum 1953 | 공식 1 + 1 |
| 西大寺市(西大寺鉄道) | さいだいじし | さいだいじいち | railforum 1953·1955·昭和 + 둘째 근거(8회차, `node_fix.json`) | 2 |
| 旭川追分(旭川電気軌道) | あさひがわおいわけ | あさひかわおいわけ | railforum 1953·1955·1972 + 공식 역 일람(5회차 r3, `node_fix.json`) | 2 |
| 西稲永(名古屋市電 築地線 지선) | にしいなえ | にしいなえい | 『電気車の科学』 1959-12(NDL 2326081) 「西稲永（にしいなえ）」; 1960 영문 지도 「NISHI INAE」(NDL 3003392) | 독립 2 |
| 今福(大阪市電 天満今福線) | いまふく | いまぶく | railforum 昭和 p1475; ja.wikipedia 大阪市電天満今福線 머리 「てんまいまふくせん」(2026-12-04 받음) | 2 |
| 飯倉一丁目(都電 札ノ辻線) | いいくらいっちょうめ | いいぐらいっちょうめ | railforum 1953·1955·昭和 「飯倉一丁目 いいくらいっちょうめ」. 지명은 두 읽기가 다 쓰임(ja.wikipedia 「飯倉」), 首都高速 飯倉出入口는 いいくら(ja.wikipedia 「飯倉出入口」, 2026-12-04 받음) | 정류장 근거는 한 계통 |
| 中央市場通(札幌市電 北5条線 등 2계통) | ちゅうおうしじょうどおり | ちゅうおういちばどおり | railforum 昭和 행2887(札幌市) | 한 계통 |
| 大運橋通(大阪市電 2계통) | だいうんばしどおり | たいうんばしどおり | railforum 1953·1955·昭和 | 한 계통 |
| 栄町(江名鉄道·福島臨海鉄道) | さかえまち | さかえちょう | ja.wikipedia 江名鉄道 rev105334360 「栄町（停、さかえまち）」 | 한 계통 |
| 保土ヶ谷駅(横浜市電 2계통) | ほどがやえき | ほどがや | railforum 昭和 p688 「保土ヶ谷駅 ほどがやえき」; Wikidata Q844185 | 2 |
| 須磨駅(神戸市電 須磨線) | すまえき | すま | railforum 昭和 p1519 「須磨駅 すまえき」; Wikidata Q1038106 | 2 |
| 長府駅(山陽電気軌道 長関線) | ちょうふえき | ちょうふ | Wikidata Q5118987 「ちょうふえき」 | 한 계통 |
| 下関駅(山陽電気軌道 2계통) | しものせきえき | しものせき | 역 자료(station_database) 읽기. 정류장 이름에 「駅」이 든 다른 3곳과 같은 꼴 | 한 계통 |

정류장 이름 자체가 「○○駅」인 5행(4곳)은 이름에 든 「駅」을 읽는 것이 맞다. 사본은 「駅」을 뺀 읽기였다.

한 계통 근거뿐인 5곳(飯倉一丁目·中央市場通·大運橋通·栄町·下関駅)은 반대 근거가 없어 역 읽기를 그대로 둔다. 계통 읽기는 이제 역 읽기에서 나오므로 뒤에 역 읽기가 고쳐지면 함께 바뀐다.

2026-12-04에 받은 문서(연구 원자료 audit9-2/readings): 大阪市電天満今福線, 大阪市電松島南恩加島線, 大阪市電鶴町線, 札幌市電北5条線, 札幌市電西20丁目線, 山陽電気軌道, 飯倉出入口, 本町 (横浜市), 大阪シティバス鶴町営業所. 横浜市電羽衣町線·東京都電車札ノ辻線·大運橋은 문서가 없다(404).

## 지운 28행의 원문

```
"route:r_aoicho_line": {
"text": "新栄町～平田町",
"kana": "しんさかえまち～ひらたちょう",
"source": "names.sqlite node kana: n_shinsakae_machi=しんさかえまち; n_hiratacho_aoicho=ひらたちょう"
},
"route:r_chikuhokogyo_railway_line": {
"text": "香月～野面",
"kana": "かつき～のづら",
"source": "names.sqlite node kana: n_katsuki_chikuho=かつき; n_nozura=のづら"
},
"route:r_chokan_line": {
"text": "長府駅～下関駅",
"kana": "ちょうふ～しものせき",
"source": "names.sqlite node kana: n_chofu_sanyo=ちょうふ; n_shimonoseki_sanyo=しものせき"
},
"route:r_eiheiji_line": {
"text": "金津～永平寺",
"kana": "あわらおんせん～えいへいじ",
"source": "names.sqlite node kana: n_awaraonsen_eiheiji=あわらおんせん; n_eiheiji=えいへいじ"
},
"route:r_ena_railway_line": {
"text": "栄町～江名",
"kana": "さかえちょう～えな",
"source": "names.sqlite node kana: n_sakaecho=さかえちょう; n_ena_ena=えな"
},
"route:r_fudanotsuji_line": {
"text": "飯倉一丁目～札ノ辻",
"kana": "いいぐらいっちょうめ～ふだのつじ",
"source": "names.sqlite node kana: n_iigura_1_chome=いいぐらいっちょうめ; n_fudanotsuji=ふだのつじ"
},
"route:r_fukushimarinkai_railway_line": {
"text": "泉～栄町",
"kana": "いずみ～さかえちょう",
"source": "names.sqlite node kana: n_izumi=いずみ; n_sakaecho_fukushima_rinkai=さかえちょう"
},
"route:r_hagoromocho_line": {
"text": "本町四丁目～吉野町三丁目",
"kana": "ほんまちよんちょうめ～よしのちょうさんちょうめ",
"source": "names.sqlite node kana: n_honmachi_4_chome_transportation_bureau_city_of_yokohama=ほんまちよんちょうめ; n_yoshinocho_3_chome=よしのちょうさんちょうめ"
},
"route:r_higashiasahikawa_line": {
"text": "旭川追分～旭山公園",
"kana": "あさひかわおいわけ～あさひやまこうえん",
"source": "names.sqlite node kana: n_asahikawaoiwake=あさひかわおいわけ; n_asahiyamakoen=あさひやまこうえん"
},
"route:r_higashikataha_line": {
"text": "名古屋城～平田町",
"kana": "なごやじょう～ひらたちょう",
"source": "names.sqlite node kana: n_nagoyajo=なごやじょう; n_hiratacho_aoicho=ひらたちょう"
},
"route:r_hodogaya_line": {
"text": "高島町～保土ヶ谷駅",
"kana": "たかしまちょう～ほどがや",
"source": "names.sqlite node kana: n_takashimacho_yokohama_city=たかしまちょう; n_hodogaya_idogaya=ほどがや"
},
"route:r_idogaya_line": {
"text": "保土ヶ谷駅～通町一丁目",
"kana": "ほどがや～とおりちょういっちょうめ",
"source": "names.sqlite node kana: n_hodogaya_idogaya=ほどがや; n_toricho_1_chome=とおりちょういっちょうめ"
},
"route:r_kitagojo_line": {
"text": "札幌駅前～中央市場通",
"kana": "さっぽろえきまえ～ちゅうおういちばどおり",
"source": "names.sqlite node kana: n_sapporo_ekimae=さっぽろえきまえ; n_chuoichibadori=ちゅうおういちばどおり"
},
"route:r_marugame_line": {
"text": "丸亀通町～善通寺赤門前",
"kana": "まるがめとおりまち～ぜんつうじあかもんまえ",
"source": "names.sqlite node kana: n_marugametorimachi=まるがめとおりまち; n_zentsujiakamonmae=ぜんつうじあかもんまえ"
},
"route:r_matsusaka_line": {
"text": "松阪～大石",
"kana": "まつさか～おおいし",
"source": "names.sqlite node kana: n_matsusaka_mie=まつさか; n_oishi_mie=おおいし"
},
"route:r_matsushimaminamiokajima_line": {
"text": "大正橋～大運橋通",
"kana": "たいしょうばし～たいうんばしどおり",
"source": "names.sqlite node kana: n_taishobashi=たいしょうばし; n_taiunbashidori=たいうんばしどおり"
},
"route:r_nishinijitchome_line": {
"text": "中央市場通～長生園前",
"kana": "ちゅうおういちばどおり～ちょうせいえんまえ",
"source": "names.sqlite node kana: n_chuoichibadori=ちゅうおういちばどおり; n_choseiemmae=ちょうせいえんまえ"
},
"route:r_saidaiji_railway_line": {
"text": "西大寺市～後楽園",
"kana": "さいだいじいち～こうらくえん",
"source": "names.sqlite node kana: n_saidaijiichi=さいだいじいち; n_korakuen_ryobi=こうらくえん"
},
"route:r_sakaide_line": {
"text": "坂出駅前～丸亀通町",
"kana": "さかいでえきまえ～まるがめとおりまち",
"source": "names.sqlite node kana: n_sakaide_ekimae=さかいでえきまえ; n_marugametorimachi=まるがめとおりまち"
},
"route:r_saru_railway_line": {
"text": "富川～平取",
"kana": "とみかわ～びらとり",
"source": "names.sqlite node kana: n_tomikawa_saru=とみかわ; n_biratori=びらとり"
},
"route:r_suma_line": {
"text": "東尻池二丁目～須磨駅",
"kana": "ひがししりいけにちょうめ～すま",
"source": "names.sqlite node kana: n_higashi_shiriike_2_chome=ひがししりいけにちょうめ; n_suma_kobe_city=すま"
},
"route:r_takaoka_line": {
"text": "東新町～大曽根",
"kana": "ひがししんまち～おおぞね",
"source": "names.sqlite node kana: n_higashishinmachi=ひがししんまち; n_ozone_nagoya_city=おおぞね"
},
"route:r_takaokaencho_line": {
"text": "東新町～鶴舞公園",
"kana": "ひがししんまち～つるまこうえん",
"source": "names.sqlite node kana: n_higashishinmachi=ひがししんまち; n_tsurumakoen=つるまこうえん"
},
"route:r_temmaimafuku_line": {
"text": "空心町二丁目～今福",
"kana": "くうしんちょうにちょうめ～いまぶく",
"source": "names.sqlite node kana: n_kushincho_2_chome=くうしんちょうにちょうめ; n_imafuku=いまぶく"
},
"route:r_tsukijisen_branch_line": {
"text": "稲永町～西稲永",
"kana": "いなえいちょう～にしいなえい",
"source": "names.sqlite node kana: n_inaeicho_tsukiji_line_nagoya_city=いなえいちょう; n_nishiinaei=にしいなえい"
},
"route:r_tsurumachi_line": {
"text": "鶴町車庫前～大運橋通",
"kana": "つるまちしゃこまえ～たいうんばしどおり",
"source": "names.sqlite node kana: n_tsurumachishakomae=つるまちしゃこまえ; n_taiunbashidori=たいうんばしどおり"
},
"route:r_yamaguchicho_line": {
"text": "平田町～赤塚",
"kana": "ひらたちょう～あかつか",
"source": "names.sqlite node kana: n_hiratacho_aoicho=ひらたちょう; n_akatsuka=あかつか"
},
"route:r_yamatomachi_line": {
"text": "下関駅～彦島口",
"kana": "しものせき～ひこしまぐち",
"source": "names.sqlite node kana: n_shimonoseki_sanyo=しものせき; n_hikoshimaguchi=ひこしまぐち"
},
```
