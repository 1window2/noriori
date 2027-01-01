# 데이터 출처와 라이선스

## 라이선스 범위

`data/`와 그 결과물인 `master.sqlite`, `names.sqlite`, `rail.pmtiles`의 `station` 레이어는 [CC BY-SA 4.0](LICENSE)입니다. 선형은 아래처럼 원 자료의 조건을 따릅니다.

이 라이선스는 noriori가 권리를 가진 부분에만 적용됩니다. 데이터의 선택과 구성, 손으로 정한 값, 도구가 만든 값입니다. 역 이름, 노선 이름, 영업거리, 개업일과 폐지일 같은 사실 정보 자체에는 권리를 주장하지 않습니다.

행마다 `source`에 값의 출처가 있습니다.

근거 칸(`source`, `why`, `note`)과 `docs/research`의 「」 인용은 값을 다시 확인하기 위한 짧은 발췌입니다. 위키백과 발췌에는 판 번호(revid·oldid)를 붙였고 CC BY-SA 4.0을 따릅니다. 다른 출처의 발췌는 날짜·이름·거리 같은 사실을 옮긴 것이며 아래 표의 출처와 자료 번호를 함께 적었습니다.

## 파일별

| 파일 | 내용 | 조건 |
|---|---|---|
| `master.sqlite` | 역, 선로, 이벤트, km, 계통, 분모 단위. 선형은 들어 있지 않음 | CC BY-SA 4.0 |
| `names.sqlite` | 표시 이름, 별칭, 검색 색인 | CC BY-SA 4.0. 표기는 사실 정보로 취급 |
| `rail.pmtiles`의 `station` 레이어 | 역 점 | CC BY-SA 4.0. 단, 출처가 N05인 점은 아래 줄 |
| `source/positions/positions.yaml`의 `source: n05` 행과 그 값이 들어간 `master.sqlite` `node_position`(`source` = `n05`), `rail.pmtiles` `station` 레이어의 그 점 (약 2,900곳, 주로 폐역) | 역 좌표 | 国土数値情報 이용 조건 (非商用). CC BY-SA 4.0에서 뺀다. 원 자료가 유료 간행물(『停車場変遷大辞典』)을 원전으로 써서 영리·상업 목적이 아닌 이용에 한해 제공된다. noriori는 판매·광고 없는 비영리 기록 도구로 이 조건 안에서 쓴다. 상업적으로 다시 쓰려면 이 행들을 빼야 한다 |
| `rail.pmtiles`의 `edge` 레이어, `source/geometry/` | 선로 모양 | [원 자료의 조건](source/geometry/LICENSE.md) |
| `source/geometry/n05.yaml`, `overrides/geometry/n05_fill.yaml`, `overrides/positions/n05_fill.yaml` (`rail.pmtiles`의 `edge` 레이어와 역 좌표에 포함) | N02와 OSM에 없는 폐선 구간의 선로 모양 | 国土数値情報 이용 조건 (非商用). CC BY 4.0 아님 |
| `overrides/platforms/n05.yaml` (`master.sqlite`의 `platform`·`station_hub`·`station_platform` 표, `rail.pmtiles`의 `hubnode`·`platform`·`spoke`·`linestop` 레이어) | 환승역의 노선별 승강장 위치와 통합 노드 (DESIGN §7.5) | 国土数値情報 이용 조건 (非商用). `tools/dev/platforms.py`가 N05 역 점에서 고름 |
| `source/geometry/n05.yaml` 가운데 흡수 기록(`source/provenance/hand_rows.json`)의 출처가 옛 `source_patch/geometry/n05_refit.yaml`·`nagao_old.yaml`인 행, `overrides/positions/research_29.yaml`(출처 n05인 행) | 좌표를 고친 옛 역에 닿는 선로 모양, 長尾線 1951 전 옛 경로의 선로 모양(N05 1950 판에서 잘라 냄), 옛 역 좌표 | 国土数値情報 이용 조건 (非商用). `research_29.yaml`의 출처 wikidata 행은 CC0 |
| `source/geometry/hand.yaml`·`source/positions/zz_hand.yaml` 가운데 흡수 기록의 출처가 옛 `source_patch/geometry/johoku_old.yaml`·`source_patch/positions/johoku_old.yaml`인 행 | 伊予鉄道 城北線 1969 전 옛 上一万 칸의 선로 모양과 정류장 위치. 국토지리원 1961~1969년 공중사진을 보고 손으로 읽은 좌표 | 사실 정보(좌표)로 CC BY-SA 4.0. 판독에 쓴 자료: 국토지리원 空中写真 (出典：国土地理院) |
| `source/geometry/gsi_experimental.yaml` (`rail.pmtiles`의 `edge` 레이어, 옛 `source_patch/geometry/tabata_2026-11-24.yaml`) | 田端信号場 일대 山手貨物線·東北貨物線 칸의 선로 모양 | 国土地理院コンテンツ利用規約 (CC BY 4.0 호환). 出典：国土地理院ベクトルタイル（鉄道中心線）を加工して作成 |
| `source/geometry/gsi.yaml` (`rail.pmtiles`의 `edge` 레이어) | 전국 현행 구간 선로 모양 (국토지리원 최적화 벡터 타일 철도 중심선을 따라 다시 그림) | 国土地理院コンテンツ利用規約 (公共データ利用規約 第1.0版, PDL1.0). 出典：国土地理院最適化ベクトルタイル（https://github.com/gsi-cyberjapan/optimal_bvmap）。「国土地理院最適化ベクトルタイル（鉄道中心線）」を加工して作成。이 선형은 국토지리원이 만든 것이 아니다 |
| `rail-osm.pmtiles`, `source/geometry/osm.yaml`, `overrides/osm_manual.json` | N02에 없는 선로 모양과 그 선에 맞춘 역 점 | [ODbL 1.0](source/geometry/LICENSE.md). © OpenStreetMap contributors. 역 이름과 연도는 사실 정보로 취급 |
| `base.pmtiles`의 `foreign` 레이어, `base/foreign.geojson` | 일본 밖 주변 땅의 모양(나라를 가르지 않은 한 면). 실효 지배 밖이라 `land`에서 뺀 섬(北方領土·竹島)도 여기 든다 (`tools/gen_base_foreign.py`) | Natural Earth 10m `land`·`minor_islands`는 Public Domain. 뺀 섬의 모양은 N03(아래 출처 줄)을 가공 |
| `base/foreign_border.geojson`, 앱의 `foreign_borders.g.dart` | 주변국 사이의 육상 국경선 (`tools/gen_foreign_borders.py`) | Natural Earth 10m `admin_0_boundary_lines_land`, Public Domain |

## 출처

| 출처 | 쓴 곳 | 원 자료의 조건 |
|---|---|---|
| [国土数値情報 鉄道データ (N02)](https://nlftp.mlit.go.jp/ksj/gml/datalist/KsjTmplt-N02-2024.html), 일본 국토교통성 | 선로 모양, 현행 역 좌표 교정 | 2020년 이후 판 CC BY 4.0, 그 이전 판은 国土数値情報 이용 조건 |
| [国土地理院 ベクトルタイル 鉄道中心線](https://maps.gsi.go.jp/development/vt.html), 일본 국토지리원 | 田端信号場 일대 선로 모양 3칸 | [国土地理院コンテンツ利用規約](https://www.gsi.go.jp/kikakuchousei/kikakuchousei40182.html) (CC BY 4.0 호환) |
| [国土地理院最適化ベクトルタイル](https://github.com/gsi-cyberjapan/optimal_bvmap) (optimal_bvmap-v1, z16 `https://cyberjapandata.gsi.go.jp/xyz/optimal_bvmap-v1/{z}/{x}/{y}.pbf`), 일본 국토지리원 | 전국 현행 구간 선로 모양 (`source/geometry/gsi.yaml`, 2026-12-14 받은 타일 75,988장, 목록 sha256은 `sources.lock`) | [国土地理院コンテンツ利用規約](https://www.gsi.go.jp/kikakuchousei/kikakuchousei40182.html) (公共データ利用規約 第1.0版, PDL1.0). 出典：国土地理院最適化ベクトルタイル（https://github.com/gsi-cyberjapan/optimal_bvmap）。「国土地理院最適化ベクトルタイル（鉄道中心線）」を加工して作成 |
| [国土数値情報 行政区域データ (N03)](https://nlftp.mlit.go.jp/ksj/gml/datalist/KsjTmplt-N03-2025.html), 일본 국토교통성 | 일본 윤곽과 도도부현 경계 (`base.pmtiles`, `data/base/`), 실효 지배 밖 섬의 모양 (`base.pmtiles`의 `foreign` 레이어), 경계를 넘는 구간의 도도부현별 km (`master.sqlite`의 `edge_pref`) | 「国土数値情報（行政区域データ）」（国土交通省）を加工して作成 |
| [Natural Earth](https://www.naturalearthdata.com/) 10m Physical `land` (5.1.1)·`minor_islands` (4.1.0), Cultural `admin_0_boundary_lines_land` (5.1.0) | 일본 밖 주변 땅의 모양 (`base.pmtiles`의 `foreign` 레이어, `data/base/foreign.geojson`. 판은 `sources.lock`)과 육상 국경선 (`data/base/foreign_border.geojson`. 판은 파일 안의 sha256) | [Public Domain](https://www.naturalearthdata.com/about/terms-of-use/). Made with Natural Earth |
| Noto Sans, Noto Sans CJK | 지도 역 이름의 글리프 (`glyph-*.pbf`, 한자·가나·한글 포함) | SIL OFL 1.1 ([전문](base/LICENSE-Noto.txt)) |
| [OpenStreetMap](https://www.openstreetmap.org/copyright) | N02에 없는 선로 모양과 그 선에 맞춘 역 점 (`rail-osm.pmtiles`만) | © OpenStreetMap contributors. ODbL 1.0 |
| [国土数値情報 鉄道時系列データ (N05)](https://nlftp.mlit.go.jp/ksj/gml/datalist/KsjTmplt-N05-2024.html), 일본 국토교통성 | N02와 OSM에 없는 폐선 구간의 선로 모양 (`source/geometry/n05.yaml`), OSM 폐선 경로의 대조 (`overrides/closed_geometry.json`) | 国土数値情報 이용 조건 (非商用). 「国土数値情報（鉄道時系列データ）」（国土交通省）を加工して作成 |
| [station_database](https://github.com/Seo-4d696b75/station_database), Seo-4d696b75 | 역 목록과 좌표의 시드 | CC BY-SA 4.0 |
| [일본어 위키백과](https://ja.wikipedia.org/) | 노선도, 분기와 연결, 폐선 구간의 이력과 거리, 역명의 옛 표기와 읽기 | CC BY-SA 4.0 |
| [Wikidata](https://www.wikidata.org/) | 영어 이름, 일부 역 좌표, 지도 시 이름표의 좌표·인구·영어 이름(`base/places.csv`, 2026-12-23·27 받음. 8개 시의 좌표는 이 DB의 대표역 자리, 青森市 인구는 青森県 2025년 국세조사 확정값), 회사 자료와 노선 색 목록에 색이 없는 노선의 색(P465, 근사. 사본 `source/colors/wikidata_p465.json` → `overrides/color_facts.json`의 `who: article` 줄 → `master.sqlite`의 `line_hue`) | CC0 1.0 |
| [나무위키](https://namu.wiki/) | 한국어 표제어 표기. 문서 본문은 쓰지 않음 | 사이트 라이선스 CC BY-NC-SA 2.0 KR. 표제어 표기는 사실 정보로 취급 |
| [노리츠부시](https://www.noritsubushi.org/) (乗りつぶし) | 영업거리, 역 순서, 개업일과 폐지일의 뼈대, 일본어 표기 | 사실 정보로 취급. 사이트의 문장과 이미지는 쓰지 않음 |
| [영어 위키백과](https://en.wikipedia.org/) | 일부 영어 이름의 대조 | CC BY-SA 4.0 |
| [Wikimedia Commons](https://commons.wikimedia.org/) | 역명판·옛 사진·노선도 판독(영어 표기, 옛 이름, 정류장 자리). 사진은 저장소에 넣지 않고 읽은 표기만 근거 칸에 적음 | 파일마다 다름. 판독한 표기는 사실 정보로 취급 |
| 철도 사업자 공식 사이트·시각표·역 안내 | 영어 공식 이름, 운행 사실(직통·정차·계절 운행), 노선 기호 글자·기호 꼴의 관찰(행마다 근거 칸. 로고·서체는 쓰지 않음. 노선 기호의 그림은 앱 자산 `apps/noriori/assets/emblems/`에 있고 이 데이터의 라이선스에 들지 않음: 저장소의 NOTICE. 운영사 방침은 `overrides/badge_policy.json`) | 사실 정보로 취급. 문장과 이미지는 쓰지 않음 |
| [公共交通オープンデータセンター](https://www.odpt.org/) (東京都交通局 데이터) | 都営 역의 영어 공식 이름 대조 | 公共交通オープンデータ基本ライセンス. 역 이름은 사실 정보로 취급 |
| [国立国会図書館デジタルコレクション](https://dl.ndl.go.jp/) | 옛 역 이름·읽기·개업일과 폐지일의 근거 (인터넷 공개 자료의 검색 결과 발췌만) | 사실 정보로 취급. 근거 칸에는 짧은 발췌와 자료 번호만 둠 |
| [国立公文書館デジタルアーカイブ](https://www.digital.archives.go.jp/) | 면허·폐지 공문서의 날짜 근거 | 사실 정보로 취급 |
| [EDINET](https://disclosure2.edinet-fsa.go.jp/) (有価証券報告書) | 사업자 영업거리·노선 구성의 대조 | 사실 정보로 취급 |
| 鉄道フォーラム(railforum) 역·정류장 자료 | 정차 기간·휴지 기간·옛 이름·읽기의 근거 | 사실 정보로 취급. 근거 칸에는 짧은 발췌만 둠 |
| [日本郵便 郵便番号データ](https://www.post.japanpost.jp/zipcode/download.html) (KEN_ALL) | 지명 읽기의 둘째 근거 | 日本郵便의 이용 조건(자유 이용). 읽기는 사실 정보로 취급 |
| [Internet Archive](https://archive.org/) | 사라진 공식 페이지의 보존 판 대조 | 사실 정보로 취급 |

배경 지도는 데이터 팩에 들어가지 않습니다. 앱이 [OpenFreeMap](https://openfreemap.org/)에서 받아 그리고, 지도 위 안내 단추에 `OpenFreeMap © OpenMapTiles Data from OpenStreetMap` 표기가 나옵니다. 지형 지도의 산 음영은 [Terrain Tiles](https://registry.opendata.aws/terrain-tiles/)(Mapzen, AWS Open Data)에서 받습니다. SRTM·GMTED2010 terrain data courtesy of the U.S. Geological Survey. ETOPO1 terrain data: U.S. National Oceanic and Atmospheric Administration.

## 고지

「国土数値情報（鉄道データ）」（国土交通省）を加工して作成。

「国土数値情報（鉄道時系列データ）」（国土交通省）（https://nlftp.mlit.go.jp/ksj/gml/datalist/KsjTmplt-N05-2024.html）を加工して作成。

「国土数値情報（行政区域データ）」（国土交通省）を加工して作成。

Made with Natural Earth. Free vector and raster map data @ naturalearthdata.com.

このデータは国土交通省が作成したものではありません。

데이터의 정확성과 최신성을 보증하지 않습니다. 생명이나 안전에 관련된 용도에 쓰지 마세요.
