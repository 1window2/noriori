# 선형의 이용 조건

이 폴더의 선형은 원 자료의 조건을 따르고 다시 허락하지 않습니다. 파일마다 조건이 달라 나눴습니다.

| 파일 | 원 자료 | 조건 |
|---|---|---|
| `n02.yaml` | 国土数値情報 鉄道データ (N02) 2020·2024·2025판 | CC BY 4.0 |
| `n02_legacy.yaml` | 国土数値情報 鉄道データ (N02) 2005·2008·2015판 | 国土数値情報 이용 조건 (商用可). CC BY 4.0 아님 |
| `n05.yaml` | 国土数値情報 鉄道時系列データ (N05) 2024판. 폐선 구간 중 N02·OSM·RailCL에 없는 것만 | 国土数値情報 이용 조건 (非商用). CC BY 4.0 아님 |
| `gsi.yaml` | 国土地理院最適化ベクトルタイル (optimal_bvmap-v1, z16) 鉄道中心線(RailCL), 2026-12-14 수집(2026-12-21 보충 타일 449장 추가). 전국 현행 구간 가운데 대응이 맞은 것과, 선로가 지금도 남아 RailCL에 그려진 폐선 구간 가운데 대응이 맞은 것 | 国土地理院コンテンツ利用規約 (公共データ利用規約 第1.0版, PDL1.0), 출처 표시 |
| `osm.yaml` | OpenStreetMap | Open Database License (ODbL) 1.0 |
| `gsi_experimental.yaml` | 国土地理院 ベクトルタイル 鉄道中心線 (experimental_railcl, 2026-11 수집)에서 손으로 뽑은 행(출처 `gsi`) | 国土地理院コンテンツ利用規約 (CC BY 4.0 호환, 출처 표시) |
| `hand.yaml` | 사람이 지도·사진·문헌으로 확인해 그린 선형(출처 `hand`). 행마다 근거는 `data/source/provenance/hand_rows.json` | 사실 정보로 CC BY-SA 4.0. 판독에 쓴 자료의 조건은 그 근거 글 |

N02 표시: 「国土数値情報（鉄道データ）」（国土交通省）を加工して作成。このデータは国土交通省が作成したものではありません。

지리원 표시: 出典：国土地理院ベクトルタイル（鉄道中心線）を加工して作成。田端信号場 일대 3칸(5회차 2026-11-24)에만 쓴다.

지리원 최적화 벡터 타일 표시(`gsi.yaml`): 出典：国土地理院最適化ベクトルタイル（https://github.com/gsi-cyberjapan/optimal_bvmap）。「国土地理院最適化ベクトルタイル（鉄道中心線）」を加工して作成。타일 주소는 `https://cyberjapandata.gsi.go.jp/xyz/optimal_bvmap-v1/{z}/{x}/{y}.pbf`이고, 받은 타일 목록의 sha256은 `data/sources.lock`에 있다. 가공한 선형을 국토지리원이 만든 것처럼 공표하지 않는다(이 선형은 국토지리원이 만든 것이 아니다).

N05 표시: 「国土数値情報（鉄道時系列データ）」（国土交通省）（https://nlftp.mlit.go.jp/ksj/gml/datalist/KsjTmplt-N05-2024.html）を加工して作成。このデータは国土交通省が作成したものではありません。비상업 목적으로만 씁니다. 공간 오차는 수백 m, 시간 오차는 1~5년일 수 있습니다.

## OpenStreetMap

`osm.yaml`과 여기서 만든 `rail-osm.pmtiles`는 © OpenStreetMap contributors 자료에서 뽑은 데이터베이스이고 Open Database License 1.0으로 제공합니다. 조문은 <https://opendatacommons.org/licenses/odbl/1-0/>, 안내는 <https://www.openstreetmap.org/copyright>에 있습니다.

- 지도나 앱에 쓸 때는 `© OpenStreetMap contributors`를 표시합니다.
- 이 데이터베이스를 고쳐 공개하면 고친 내용도 ODbL로 공개합니다.
- `osm.yaml`의 선형은 `master.sqlite`, `names.sqlite`, `rail.pmtiles`에 넣지 않습니다. 역의 원래 좌표에도 쓰지 않습니다. 이 선에 맞춘 역 점은 `rail-osm.pmtiles`에만 있습니다 (설계 §2.11).

받은 원본은 `data/imports/osm/`에 있고 공개하지 않습니다. 판과 받은 날은 `data/sources.lock`에 있습니다.
