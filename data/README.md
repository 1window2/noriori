# noriori 데이터

| 폴더·파일 | 내용 | 누가 쓰나 |
|---|---|---|
| `imports/` | 원천 스냅샷. 출처마다 폴더 하나 (`noritsubushi`, `stationdb`, `wiki`, `wikidata`, `namuwiki`, `n02`, `n03`, `n05`, `osm`, `gsi`, `glyphs`, `naturalearth`, `station_number`). 재배포하지 않아 저장소에 없음 | 수집 도구 |
| `ids/id_map.json` | 공개 ID 표(내부 키 → 공개 ID). 내부 키는 원천 개체의 변하지 않는 열쇠이고 읽기는 들지 않음(아래 「공개 ID」). 추적 파일 | `gen_source.py`·`gen_extra.py`가 읽고 `new_ids.py`가 더함 |
| `candidates/` | 도구가 만든 후보와 보고서. 저장소에 없음 | 기계 |
| `overrides/` | 사람이 정한 값 (읽기, 노선·사업자 한글 이름, 운전 계통, 옛 폐선 구간 이력, 끼워 넣을 옛 역 목록, 판의 기준일, 역 좌표, 선형 검사 예외). 생성기 안에 있던 손 보정 표는 `hand_tables.json`에 표마다 설명과 함께 있음 | 사람 |
| `sources.json` | 출처 목록과 켜고 끄는 스위치. 필수 출처(노리츠부시, station_database, 위키백과)를 끄면 빌드가 멈춤. 다른 출처를 끄면 그 값이 `source/`에 남아 있는 동안 `verify.py`가 실패함(ARCHITECTURE §4.0 「끄기」) | 사람 |
| `source/` | 설계 §2.1의 모듈 파일. 항목마다 JSON 한 줄인 YAML | 사람 (시드 동결 뒤) |
| `sources.lock` | `imports/`의 판 기록: 경로, 크기, sha256, 받은 날, 원천 URL, 도구 버전 | `tools/lock_sources.py` |

## 다시 만들기

```bash
bash tools/all.sh
python3 -I tools/status.py
```

`all.sh`는 네트워크를 쓰지 않습니다. 같은 입력이면 `source/`와 `build/`가 바이트까지 같습니다.

- 기본 (시드 동결, 아래 「시드 동결과 ID 잠금」): 생성을 건너뛰고 저장소의 `source/`를 컴파일 → 타일 → 검증 → 선형 검사 → ID 잠금 대조 → 감사 순으로 돌립니다. `imports/`·`candidates/`가 없어도 되고, 원천이 필요한 대조는 건너뜁니다. CI(`tools/ci_local.sh`, `.github/workflows/data.yml`)도 같은 길입니다.
- `NORIORI_SEED_FORCE=1` (`imports/` 필요): 옛 폐선(station_database, N05 교차 검증) → 시드 생성 → 위키 대조 → 시드 재생성(옛 역 삽입) → 위키 대조 → 판 기록 → 컴파일 → 선형 → 컴파일 → 타일 → 검증 → 선형 검사. `source/`를 통째로 덮어써 동결 때 흡수한 손 행이 사라지므로 `git diff`로 확인합니다. 지금 보정 표로는 끝까지 돌지 않습니다: 동결 뒤에 고친 이름·역이 생성기의 표에 없어 `gen_extra.py`·`remap_edges.py`·`gen_en_names.py`에서 멈춥니다. 다시 쓰려면 그 표부터 맞춥니다.

결과는 `build/master.sqlite`, `build/names.sqlite`, `build/rail.pmtiles`, `build/rail-osm.pmtiles`, `build/base.pmtiles`, `build/glyph-*.pbf`, `build/pack-master.sqlite`(앱이 읽는 표와 열만 넣은 배포판. 넣는 표·열은 스키마 선언 `tools/schema.py`가 정함), `build/manifest.json`, `build/report.json`, `build/verify.json`, `build/check_geometry.json`입니다. 타일·글리프·`pack-master.sqlite`·`manifest.json`은 tippecanoe가 있어야 만들어집니다. 없으면 그렇게 알리고, 선형 검사는 타일을 보는 항목을 건너뜁니다. 쓴 판은 `sources.lock`에 있습니다.

`tools/check_geometry.py`는 현행 구간의 선형 없음, 길이 비율, 끝점과 역의 거리, 이웃 끝 간격, 역과 선로의 거리, 되돌아가는 꺾임을 재고 기준을 넘으면 실패합니다. 함께 있던 날에 선로로 이어지는 두 노선(폐선 포함)의 그린 선 사이가 15m 넘게 벌어진 곳(`link_split`), 칸 끝이 역 점에 못 미치거나 지나친 곳(`end_at_dot`), 한 번에 이어 타는 두 칸만 그렸을 때 5m 넘게 비는 곳(`ride_gap`), 경계를 옮기며 사라진 선로(`seat_lost`), 칸 안쪽까지 본 되꺾임(100° 넘음)과 옆으로 5m 넘게 나갔다 같은 방향으로 되돌아오는 불룩함(`kink`. 진짜 스위치백·길모퉁이는 예외 표에 꺾인 자리 `at`까지 적습니다), 배포하는 지도 파일 셋의 머리 경계가 온 세계가 아닌 것(`bounds`)도 실패입니다. 예외는 `overrides/geometry_exceptions.json`에 사유와 함께 적은 것만 허용하고, 쓰이지 않게 된 예외도 실패로 봅니다. `km_note`는 막는 검사가 아니라 설명입니다: 영업 km와 선형 길이가 다른 까닭을 적어 두고, 두 값이 정말 0.1 km 넘게 다른지만 봅니다.

`tools/status.py`는 `docs/db-status.md`를 다시 씁니다. 다른 곳에 쓰려면 경로를 인자로 줍니다.

## 컴파일 단계 보정

`imports/`가 없는 체크아웃(CI 등)에서도 바로 빌드에 반영되는 보정 표입니다. 생성기(`gen_*`)가 읽는 표는 `source/`를 다시 만들어야 반영됩니다.

| 파일 | 내용 |
|---|---|
| `overrides/edge_dates.json` | 구간 시작일 (`노드|노드` → EDTF) |
| `overrides/stop_dates.json`, `moved.json`, `extend.json`, `hub_pairs.json`, `hub_not.json`, `junction_side.json` | 역 기간, 역 이전, 끝 이어짐 방면(그 방면 첫 역, DESIGN §2.7), 환승 묶음, 분기 방향 |
| `overrides/kana.json`, `kana_est.json`, `kana_evidence.json` (생성기가 읽음) | 역 읽기(`node:이름` → 가나). `kana.json`은 근거가 있는 읽기, `kana_est.json`은 근거가 모자란 읽기(출처 `estimated`, 한자로 추정했거나 근거가 중간 하나뿐인 조사 값)다. 조사한 읽기의 근거(공식 정거장 목록 쪽, railforum 행 등)는 `kana_evidence.json`에 행마다 남기고, 확정 규칙(높음 하나, 또는 서로 독립인 중간 둘. railforum의 두 목록은 하나로, 현행 지명 읽기는 세지 않음)을 넘은 것만 `confirmed: true`로 `kana.json`에 둔다 |
| `overrides/edge_type.json` | 노선 종류와 다른 종류로 달리는 구간(노면전차 노선의 鉄道 구간). 계통, 두 끝 역, 종류, 근거. 길찾기의 어림 시간만 읽는다 (DESIGN §6.1) |
| `overrides/one_way.json`, `stop_direction.json` | 한 방향 운행 구간(운행 순서의 역 목록)과 한 방향 정차·하차전용 역(`direction`, `label`, `use`). 기간과 근거(`why`)를 행마다 적는다 (DESIGN §8) |
| `overrides/stop_status.json` | 仮乗降場·臨時駅이던 기간(`node`, `kind` kari/rinji, `from`, `to`). `line`이 있으면 그 노선에서만 표시한다(없으면 그 기간에 서는 모든 노선) |
| `overrides/invariant_exceptions.json` | 날짜별 도달성 검사 예외. `provisional: true`는 재생성이나 자료 보강으로 지울 임시 예외. `start_after_end`·`gauge_current`는 감사(K214·K217)가 사실 조사를 기다리며 남겨 둔 행으로, 값이 정해지면 지운다(쓰이지 않으면 오류). `name_return`은 이름이 바뀌었다가 지금 이름으로 돌아온 역(감사 K228c), `move_group`은 이전한 옛 역과 새 역을 일부러 다른 묶음에 둔 쌍(K334a) |
| `overrides/geometry_exceptions.json` | 선형 검사 예외. `stay: true`(또는 `track` 예외)인 역은 옛 선로의 선형이 없어 점을 지금 선으로 옮기지 않고 제자리에 둔다 |
| `overrides/seat_limits.json` | 칸 끝을 역 점에 맞추지 못한 곳(`end_at_dot`)과 한 번에 이어 타는 두 칸이 원천부터 떨어진 곳(`ride_gap`)의 상한 m(`max_m`)와 까닭. 칸 경계는 타일을 만들 때 `tools/line_seat.py`가 역 점으로 옮긴다(선 모양은 그대로, OSM 토막은 OSM이 아닌 칸에 넣지 않음). 상한을 넘은 끝, 이제 쓰이지 않는 행은 `tools/check_geometry.py`가 실패로 알리고, 원천에서 이어진 지금 쌍의 틈은 이 표로 넘기지 못한다 |
| `overrides/shared_track.json` | 다른 노선 두 칸이 한 선로에 60 m 넘게 겹쳐도 되는 곳(노선 쌍 `lines`, 칸 쌍 `edges`)과 그 까닭. 표에 없는 겹침과 이제 겹치지 않는 행은 `track_theft` 오류. `edges`는 `tools/refit_geometry.py shared --apply`가 다시 만든다 (DESIGN §7.2) |
| `overrides/track_branch.json` | 선로가 이어지지만 승강장이 떨어진 두 노선 사이의 연결 가지 선형. `edge`에 적은 칸과 같은 색·번호로 그리고 구간·영업 거리로는 세지 않는다. `tools/refit_geometry.py links --apply`가 지리원 선로 중심선에서 만들고, 사이를 메우는 셋째 노선이 없던 날에만 비는 옛 접속은 `bridge --apply`가 그 셋째 노선의 선을 따라 만든다 (DESIGN §7.2) |

생성기가 읽어 `source/`를 다시 만들어야 반영되는 표 가운데 칸 설명이 필요한 것:

| 파일 | 내용 |
|---|---|
| `overrides/edge_pref.json` | 도도부현 경계를 넘는데 컴파일이 선형으로 나누지 못하는 칸의 도도부현별 km(`edge`, `from`, `to`, `km` {도도부현: km}, `at` 경계점, `measured`, `why`). 합은 칸의 영업 거리와 같아야 하고(`edge_pref_bad`), 컴파일이 스스로 나눌 수 있게 된 칸의 행은 오류(`edge_pref_unused`). 줄인 경계가 0.05 km 넘게 어긋나는 칸은 `measured: true`로 잰 값이 이기게 한다 (DESIGN §2.8 K) |
| `overrides/line_gauge.json` | 노선(또는 `from_node`–`to_node` 구간)의 궤간·선로 방식 기간(`gauge` mm, `system`, `valid_from`, `valid_to`, `evidence`, `why`). `gen_source.py`가 노선 행의 `gauge`로 넘기고 `compile.py`가 `line_gauge` 표로 내며 선로 이음 판정에 쓴다(궤간이나 방식 묶음이 다르면 분기·끝 이어짐을 내지 않음, 그 역에 걸리는 구간 행이 노선 전체 행보다 앞섬). `system`은 rail·tram·third_rail·agt·monorail·linear·maglev·cable·rubber_guided·guideway_bus·trolley·bus. 없는 노선을 가리키면 생성이 멈춘다 |
| `overrides/renames_hand.json` | 손 개칭 `노드 → [[옛 이름, 시작, 끝(, 노선)]]`. 4번째 원소가 있으면 그 노선에서만 쓴 기간 이름(노선별 이름 행)이 된다 |

## 보정 파일 목록

`overrides/`의 모든 파일입니다. 「컴파일」은 `compile.py`만 읽는 것(바로 반영), 「생성」은 생성기가 읽어 `source/`를 다시 만들어야 반영되는 것, 「둘 다」는 양쪽이 읽는 것입니다. 파일 안에 `설명`이 있으면 그 글이 칸의 기준입니다.

| 파일 | 단계 | 내용 |
|---|---|---|
| `edge_dates.json`, `edge_pref.json`, `stop_dates.json`, `stop_suspended.json`, `stop_direction.json`, `one_way.json`, `seasons.json` | 컴파일 | 구간 시작일, 구간의 도도부현별 km, 역 기간, 끝 없는 정차 중단, 한 방향 정차·운행, 계절 운행 |
| `hub_official.json`, `hub_join.json`, `hub_not.json`, `hub_split.json` | 컴파일 | 환승 쌍(행마다 근거, `from`·`to`·`lines`로 기간과 노선을 좁힘, `conf`가 `중간`이면 위키백과·정류장 이름·검색 발췌처럼 회사 자료가 아닌 근거 하나뿐)과 같은 역 묶음의 판정. 싣지 않은 쌍은 `docs/research/transfer-pairs-out.csv`(판정 `아님`·`모름`·`겹침`) |
| `station_number.json` | 컴파일 | 역 번호: 역·주인(`line`이나 `service` 하나)·기간마다 한 줄(`text` 회사가 적는 글자, `lead`·`symbol`·`body`·`ord`·`suffix`로 나눈 값, `platform`, `src`). 같은 파일에 번호가 없는 노선·역(`unnumbered`, 정하지 못한 노선은 `held`), 받지 않은 번호(`rejected`), 차례가 꺾이는 자리(`turns`), 비운 번호(`gaps`), 경계 역(`boundary`), 두 역이 함께 쓰는 번호(`same_code`)를 까닭과 함께 둔다. 뜻은 DESIGN §2.7 「역 번호」, 감사 K281~K288 |
| `walk_pair.json` | 컴파일 | 도보환승 쌍: 정기권이나 정해진 표만 인정하는 두 역. `ticket`(표·규칙과 쓸 수 있는 사람), `words`(적힌 문구), `why`(주소와 본 날), `minutes`·`meters`·`walk_src`(지도 서비스의 도보 경로 시간·거리와 그 주소·본 날, 없으면 컴파일이 멈춤), 있으면 `from`·`to`. 뜻은 DESIGN §6.1 「환승의 세 갈래」 |
| `junction_side.json`, `extend.json`, `tram_systems.json`, `parallel_runs.json`, `bus_through.json` | 컴파일 | 분기 방향, 끝 이어짐 방면, 노면전차 계통표, 병주 판정, 버스 구간 |
| `km_confirmed.json`, `km_era.json`, `km_era_hand.json`, `km_era_period.json` | 컴파일 | 확정 km(「?」를 뗌), 노선별 시대 km(생성 표·손 행), 기간 km |
| `kana_fix.json`, `archive_lines.json`, `archive_node.json`, `service_aliases.json`, `noritsubushi_map.json` | 컴파일 | 읽기 고침(계통 읽기는 컴파일이 끝 노드 읽기를 이어 만들고, 이름 토막이나 읽기가 그와 다른 계통만 route 행으로 둠), 열람 전용 노선, 열람 전용 역과 기존 노드 잇기, 찾기 별칭(노선·운행 계통, 노선 한 구간의 애칭은 `sections`, 같은 대상의 다른 표기는 `alias_of`), 노리츠부시 대응표 |
| `color_facts.json`, `company_colors.json` | 컴파일 | 노선 색의 사실(누가, 무엇에 대해, 언제 말한 색인지 한 줄씩. `names`는 구간을 부르는 공식 이름)과 회사 색. 칸의 뜻과 색을 고르는 규칙은 `docs/rules/line-colour.md` 하나에만 있음. 칸 검사는 `tools/colors.py`. 셈하기 전에 손으로 적혀 있던 색은 `provenance/_color_before.json`(읽는 코드 없음), 문서의 색 칸을 모은 Wikidata 사본은 `data/source/colors/wikidata_p465.json`(근거 보관용, 빌드는 읽지 않음) |
| `company_short_names.json`, `operator_lists.json` | 컴파일, 감사 | 회사 이름의 줄임말(그 회사의 모든 노선·계통 이름에 붙여 찾는 말로 넣음)과 회사마다의 노선 목록 항목(감사 K277만 읽음). 칸은 `docs/rules/service-name.md` |
| `line_mark.json`, `badge_policy.json` | 컴파일 | 노선 기호와 기호 꼴(행마다 `code`·`shape`와 근거 `*_src`, 구간 행은 `route`·`from`·`to`, 노선 전체의 기호를 쓰지 않는 구간은 `no_code: true`, 글자 없는 그림 기호는 `pictogram`(기호 ID)과 `pictogram_src`, 역 찾기 줄에도 다는 안내 구간 행은 `badge: true`, 기간 `valid_from`·`valid_to`). 색은 적지 않음(색 칸이 있으면 컴파일이 멈춤). 운영사별 노선 기호 꼴 허용(조항 근거)과 기호 그림의 가장 높은 갈래·옆 간격·둘레 흰 원·고른 꼴. 운행 계통의 같은 칸은 `services.json` 행(컴파일이 직접 읽음, DESIGN §2.7 「노선 기호」) |
| `emblems.json` | 컴파일 | 노선 기호 그림(엠블럼) 한 줄에 하나(글자 없는 그림은 `code` 대신 `textless: true`): 보이는 갈래 `show`, 운영사 파일·벡터 이름, 너비 비율, 오릴 원, 흰 바깥의 출처, 근거 `src`, 윤곽을 옮긴 사진·공개 그림의 만든이 `credit`, 쓰는 노선·계통과 기간 `uses`(기준일 뒤에 본 것은 `[..기준일]`로 적고 본 날은 `src`에). 그림은 앱 자산 `apps/noriori/assets/emblems/`에 있고 규칙·생성은 `tools/emblems.py`(고친 뒤 `--write`). 갈래·그림을 바꾸는 데 앱 코드는 필요 없음 (docs/research/v1.1.0-line-emblems.md) |
| `as_of.json`, `hand_tables.json`, `suspended.json` | 둘 다 | 기준일과 판과 기록 기준일(`floor_date`), 손 표 묶음(`THROUGH`·`JUNCTION_NOT`·`NOCONT`·`RENAME`·`LINETYPE` 등), 불통 기간 표(컴파일이 suspend·resume 사건으로 펼침. 생성기는 노선 ID만 읽음) |
| `moved.json`, `split_period.json`, `node_split.json`, `node_identity.json`, `node_fix.json`, `edge_insert.json`, `stop_status.json`, `hub_pairs.json`, `line_gauge.json` | 둘 다 | 역 이전, 나뉜 역, 같은 이름의 다른 시설, 끝 노드의 정체, 노드 값, 칸에 끼우는 노드, 仮·臨 기간, 환승 쌍, 궤간 |
| `lines_ja.json`, `lines_en.json`, `line_history.json`, `old_names_fix.json`, `old_names_kana.json`, `renames_hand.json`, `renames_n05.json`, `en_official.json`, `services.json` | 둘 다 | 노선 일본어·영어 표시 이름(머리 표 `prefix` + 노선 행 `lines`. 영어는 컴파일만 읽음), 노선 이름·사업자·소속 기간, 옛 이름과 읽기, 개칭(손·N05), 공식 영어, 운행 계통(계통 행의 `color`·`code`·`shape`·`wide`와 근거 `*_src`, 구간·기간 행 `marks`는 컴파일만 읽음. 수록과 이름의 까닭 `naming`은 감사만 읽음, `docs/rules/service-name.md`) |
| `km_fix.json`, `line_fix.json`, `official_lines.json`, `lines_kana.json`, `lines_ko.json`, `names_ko.json`, `operators_ko.json`, `kana.json`, `kana_est.json`, `old_names.json` | 생성 | 칸 거리, 노선 값, 공식 노선 구성, 이름과 읽기, 추정 읽기, 옛 이름 |
| `en_jawiki.json`, `en_fix.json`, `wikidata_labels.json`, `kanji_readings.json`, `en_prefix_split.json` | 생성·컴파일 | 영어 이름: 일본어 위키, 손 보정, Wikidata 라벨, 장음 경계용 한자별 읽기, 방위·新 머리 하이픈 판정(열쇠 「일본어|읽기」, 행마다 `split`·`why`, 근거가 모자란 행은 `unsure`로 붙인 채) |
| `old_hand.json`, `old_history.json`, `n05_fix.json`, `wiki_insert.json`, `wiki_insert_moves.json`, `wiki_insert_reviewed.json`, `wiki_insert_stations.json`, `archive_fix.json` | 생성 | 옛 폐선의 노선·구간 이력, N05 손 대조, 끼워 넣는 옛 역과 옛 자리, 열람 전용 역 |
| `closed_geometry.json`, `osm_manual.json`, `edge_keys.json` | 생성 | 폐선 경로, OSM 손 선형, 번호 옮김 열쇠 |
| `map_join.json`, `shared_track.json`, `track_branch.json`, `geometry_exceptions.json`, `invariant_exceptions.json`, `missing_reviewed.json`, `same_stop_confirmed.json`, `removed.json` | 타일·검사 | 지도 선 끝 잇기, 공용 선로 표(행마다 까닭과 겹침 상한 `max_overlap_m`), 연결 가지, 선형·도달성 검사 예외(거리를 재는 선형 검사는 `line`·`lines`와 `max_m`까지), 빠진 역 판정, 한 정류장 확인, 지운 실체의 사유 |
| `km_table_diff.json` | 현황 문서 | 사업자별 현행 km가 노리츠부시 표와 다른 까닭을 확인한 회사와 그때의 차이. `tools/status.py`가 「설명된 차이」와 「설명 못 한 차이」를 나눠 세는 데만 쓰고 DB 값은 바꾸지 않음 |
| `geometry_open.json` | 검사 | 아직 고치지 못한 선형 결함. 꼴은 `geometry_exceptions.json`과 같고 `todo`(그 이름의 항목이 `docs/TODO.md`에 있어야 함)가 더 붙는다. 정당한 모양의 예외와 섞지 않고 수를 따로 알린다 |
| `n02_alias.json` | 도구 | 국토수치정보 N02의 노선·회사 이름과 우리 이름이 달라 이름만으로 이어지지 않는 현행 노선의 짝(`n02`, 자료가 없으면 빈 목록과 까닭 `why`). 짝이 없는 현행 노선이 생기면 `tools/refit_geometry.py`가 멈춘다 |
| `n02_station.json` | 검사 | 역·노선마다의 공식 승강장 구간(N02 Station). `tools/refit_geometry.py sites --apply`가 뽑고 손으로 고치지 않는다. `tools/line_audit.py`의 `official_site`가 이것으로 선과 점을 잰다 |
| `osm_moved_end.json` | 타일 | N02·지리원·N05 선 위의 점으로 옮긴 OSM 칸의 끝(`edge`·`end`·`onto`). `gen_tiles.py`의 ODbL 분리 검사는 여기 적힌 끝만 받는다 |
| `named_trains.json` | 컴파일, 감사 | 이름 있는 열차(특급·급행·쾌속 등) 한 줄에 하나: 갈래 `kind`, 운행 꼴 `cadence`, 이름 3개 언어와 근거 `name_src`, 찾는 말 `aliases`, 판 `editions`(시각표 개정일부터의 기간, 앞 판과 빈 날이 있으면 까닭 `gap_why`)마다 경로 `paths`(계통 구간 `parts`, 정차 `stops`는 `[구간 차례, 노드, stop·partial]`, 근거 `src`). 노선·운행 계통·분모와 섞이지 않음. 칸의 뜻은 파일의 `설명`과 DESIGN §2.13, 검사는 `tools/compile/c5_train.py`와 감사 `tools/audit_named_trains.py`(K289~K300, 원본과 DB의 대조는 K302) |
| `through_corridors.json` | 컴파일, 감사 | 두 노선 이상을 갈아타지 않고 지나는 직통 운행 띠: 구간 `parts`, 열차 갈래 `trains`, 통과역이 있는지 `skips_stations`와 정차 `stops`(모르면 null), 시작을 모를 때(`from` null) 직통이 확인된 첫날 `confirmed_from`, 한 방향만 넘어가면 `direction: forward`, 근거 `src`(누리집이 아닌 자료는 `url` 대신 `doc`). 이름은 두 끝이고 운행 계통이 아님(감사 K301, 원본과 DB의 대조는 K302) |
| `service_audit_ok.json`, `source_revisions.json` | 검사 | 운행 계통 감사(`tools/audit_services.py`, K260~K270, K272~K274, K276~K278)가 걸어도 값이 맞는 행과 그 까닭, 계통·기호 근거로 쓴 위키 판(oldid)의 편집 시각. 편집 시각을 시작·끝 날짜로 쓴 행을 감사가 찾는다 |
| `freight_hidden.json`, `kana_evidence.json` | 도구·기록 | 화물 전용 구간(`tools/dev/freight_hidden.py`가 펼친 행은 시드 동결 때 `source/`에 흡수됨), 읽기의 근거 기록(읽기 행이 있는 열쇠만. 읽기 행이 없어진 근거는 `docs/research/kana-evidence-archive.json`) |
| `geometry/`, `positions/`, `platforms/` | 둘 다 | 조사한 선형, 좌표, 승강장 자리 |
| `provenance/` | 검사 | 보정 행의 근거 글(곁 파일 `<파일 이름>`: 행 열쇠 → 근거 글), 곁 근거를 적을 때의 행 값 지문 `_stamps.json`, 근거 미상 기준 목록 `_baseline.json`. 컴파일·생성은 읽지 않음 |

**보정 행의 열쇠와 우선순위**
- 나눈 노드(`node_split` new_id): `km_fix`·`stop_status`는 나누기 전 ID, `stop_dates`·`edge_dates`·`renames_hand`·`old_names_*`·`node_fix`·`km_confirmed`는 나눈 뒤 ID로 적습니다. 좌표는 `node_split`의 `position`(또는 `source/positions/zz_hand.yaml` 행) 하나입니다.
- 위 목록에서 「생성」인 표와 「둘 다」인 표의 생성기 몫은 시드 동결 뒤 빌드에 닿지 않습니다. 그 값을 고칠 때는 `source/`의 행도 같이 고칩니다. 「생성」 표만 고치면 빌드 결과가 바뀌지 않고, 그 사실을 알리는 검사는 아직 없습니다.
- km: 노리츠부시 표 < `km_fix`(노드 쌍) < `edge_insert` 나눔. 옛 `source_patch/km`(칸) 값은 시드 동결 때 `source/km/`에 흡수됐습니다. 시대는 `km_era`(노선 시대, 손 행 `km_era_hand`가 이김) → `km_era_period`(날짜). `km_confirmed`는 추정 표시 「?」만 뗍니다.
- 재생성·규칙으로 맞아져 결과를 바꾸지 않는 행은 지웁니다. 지운 행의 묶음과 원문이 있는 커밋은 `docs/research/removed-override-rows.md`에 있습니다.

**보정 행의 근거 자리** (`tools/check_override_keys.py`가 검사, 9회차 2026-12-03. 행 열쇠와 갈래는 `tools/override_rows.py` 한 곳이 정함, 10회차)
- 사실을 고치는 보정 파일은 행마다 근거가 있어야 합니다. 행이 사전 꼴이면 행 안 칸(`why`·`source`·`note`·`evidence` 등 그 파일이 쓰는 이름), 값이 글자열·목록이라 칸을 둘 수 없으면 곁 파일 `overrides/provenance/<파일 이름>`(행 열쇠 → 근거 글)에 적습니다. `kana.json`의 `kana_evidence.json`(읽기가 같을 때), 값이 곧 사유인 파일(`removed.json` 등)도 같은 자리로 봅니다.
- 곁 파일의 행 열쇠는 그 파일의 열쇠 그대로입니다. 절이 있는 파일은 `절/열쇠`(`aliases/n_…`, `drop/a_…`, `LEGAL/手宮線`), 목록 파일은 내용으로 만듭니다(`hub_pairs` `a|b`, `km_era` `계통|a|b`, `suspended` `노선|첫 칸 범위|from`, `renames_hand` `노드|옛 이름(|노선)`).
- 곁 근거는 값과 묶입니다(10회차). 곁 파일에 근거를 적으면 `python3 -I tools/override_rows.py --stamp`가 그때의 행 값 지문을 `provenance/_stamps.json`에 적습니다. 값이 바뀌었는데 지문이 그대로면 검사가 멈춥니다: 근거가 새 값도 받치면 `--stamp --accept <파일> [열쇠]`, 아니면 근거를 고치거나 지웁니다. 구간 번호(`e_` + 숫자 6자리)는 다시 매겨질 수 있어 지문에서 뺍니다.
- 파일 안 `_근거` 사전(`stop_dates`·`renames_hand`·`old_names_fix`, 1,269행)은 10회차 W6-B(2026-12-06)에 `python3 -I tools/override_rows.py --unify`로 곁 파일에 옮겼습니다(근거 자리 하나로). `renames_hand`의 성긴 열쇠(역 단위) 글은 그 역의 행마다 함께 붙고, 맞는 행이 없는 글 21은 `docs/research/override-evidence-archive.json`에 남겼습니다. 그 뒤로 파일 안 `_근거`는 검사가 받지 않습니다(`_stamps.json`의 `inline_ok`).
- 근거 글은 자료 이름·판·쪽·URL·revid를 적고, 연구 원자료는 「연구 원자료 audit9/provenance」처럼 상대 이름으로만 적습니다(절대 경로는 오류). 머리의 「(낮음)」「(자동 대조)」「(부분)」은 사람이 다시 볼 행이고 「근거 중간 하나」는 railforum 단독 읽기입니다.
- 근거를 아직 못 찾은 옛 행은 `overrides/provenance/_baseline.json`(파일 → 행 열쇠)에만 남기고 줄여 갑니다. 여기 없는 행이 근거 없이 들어오거나, 목록의 행에 근거가 생겼거나 행이 없어졌는데 목록에 남았거나, 곁 파일에 보정 파일에 없는 열쇠가 있으면 검사가 멈춥니다. `hand_tables.json`은 날짜 표 9개(`LEGAL`·`STOPCLOSE`·`LINEOPEN`·`BRTDAY`·`LAST`·`SVC`·`OPENFIX`·`OPHIST`·`ARCH_CLOSE`)만 봅니다.
- 쌓임 방지 검사(9회차 규칙 정리, 2026-12-04). 쓰이지 않는 행·겹친 행·사본 칸이 생기면 빌드가 멈춥니다. 아래 검사에는 예외 목록을 두지 않습니다. 선형·도달성 등 다른 검사의 예외는 표(`geometry_exceptions`·`invariant_exceptions`·`same_stop_confirmed`·`missing_reviewed`)에 까닭과 함께 두고, 쓰이지 않는 행은 오류입니다.
  - `tools/check_override_keys.py`: `kana_evidence.json`의 근거 행은 읽기 행(`kana.json`·`kana_est.json`의 같은 열쇠)이 있어야 합니다. 읽기 행이 옮겨 가거나 없어지면 근거 행은 `docs/research/kana-evidence-archive.json`으로 옮깁니다. `wiki_insert_moves.json`에는 `moved` 칸을 적지 않습니다(이전일의 원천은 `moved.json`의 `date`).
  - `tools/compile.py`: 개업이 아닌 사건에 붙은 `hand_op`(`hand_op_not_open`), 규칙이 낼 값과 같은 `hand_op`(`hand_op_same`), 30일 안에 재개해 「운휴 수록 기준」이 통째로 지우는 불통 기간 행(`suspended_short`: 지우거나 `short_ok`에 사유), 이음을 하나도 만들지 못한 `extend.json` 방면 행(`ext_hint_dead`), 원래 이름과 같은 `lines_ja.json`·`lines_en.json` 노선 행(`lines_ja_same`·`lines_en_same`), 노선 수명 밖의 `line_history.json` 기간 행(`line_period_dead`).
  - `tools/audit_db.py` K226: 이름·읽기 손 표(`kana.json`·`kana_est.json`·`old_names.json`·`old_names_kana.json`·`lines_kana.json`·`lines_ko.json`·`operators_ko.json`·`names_ko.json`)의 열쇠는 생성기나 컴파일이 적어도 한 번 찾아야 합니다. 생성기·컴파일이 값을 찾은 열쇠를 `data/candidates/override_read_<도구>.json`에 적고(`tools/rules.py` `Traced`), 생성을 돌린 빌드에서 한 번도 찾지 않은 열쇠를 오류로 셉니다.
  - 읽는 코드가 없는 칸(`tools/check_override_keys.py`, 9회차 O03): 보정 행의 칸 이름이 도구 코드에 따옴표 글자로 나오지 않으면 멈춥니다. 근거·메모 칸(`why`·`note`·`sources` 등)과 `_`로 시작하는 칸은 보지 않고 그 안도 내려가지 않습니다. 결과에 닿지 않는 조사 메모는 `_` 머리 칸으로 둡니다(n05_fix `_cand`·`_confidence`·`_gap_item`·`_scope_question` 등, node_identity `_quote`, en_official·en_jawiki `_printed`, kana_evidence `_was_estimate`). 이 검사 파일 앞쪽의 대조 검사가 읽는 칸(kana_evidence `confirmed`, wiki_insert_moves `not_moved`)도 읽는 곳으로 셉니다. `node_split.json`의 `keep_lines`는 컴파일이 대조합니다(원 노드에 서는 노선은 `keep_lines`나 `move_lines`에 있어야 함, `node_split_keep_lines`). 기준 목록(`_baseline.json`의 `_unread_fields`)에 남은 칸은 모두 `n05_fix.json`의 값을 담은 칸이라 읽게 할지 사실 판단이 필요합니다.
  - `old_names.json`: 행의 `ko`·`en`은 규칙 값과 다를 때만 적습니다. 없으면 생성기가 그 행 `kana`로 규칙 값을 냅니다(10회차 W6-B, 규칙과 같은 칸 743을 지움).
  - `renames_n05.json`: 같은 (노드, 옛 이름)의 손 개칭(`renames_hand.json`)이 있으면 `tools/n05_history.py`가 그 N05 행을 적지 않습니다(손 행이 이김, 10회차 W6-B).
  - `tools/dev/entity_diff.py`: `removed.json`의 만료된 사유 행(다시 생긴 실체, 기준판에 없던 것)은 실패입니다.
  - `tools/dev/regression/run.py`: 회귀 사례표에 판정 내용이 같은 사례가 둘이거나 `normal` 칸이 있으면 실패입니다(같은 판정은 `same_as`로 합치고, 규칙상 정상으로 닫은 사례는 `docs/research/regression-cases-archive.json`으로 옮김).
- 이름 열쇠 읽기 표(`kana.json`·`kana_est.json`의 `node:이름`·`line:이름`)는 표시 읽기에만 쓰입니다. 공개 ID 내부 키에는 읽기가 들지 않아(10회차 결정 3-1) 읽기 행을 고치거나 지워도 ID는 그대로입니다. 같은 노드에 ID 열쇠 읽기(`node_fix.json` kana, `old_names_kana.json`)가 있으면 그쪽이 먼저라, 이름 열쇠 행은 같은 이름의 다른 노드·열람 전용 역·옛 이름에 쓰일 때만 남깁니다.
- 옛 `source_patch/`·`events_fix.json` 행은 시드 동결(12회차) 때 `source/`에 흡수했습니다(아래 「시드 동결」). 흡수한 행마다 원래 파일·작업(add·replace·drop)·근거(`why`)를 `source/provenance/hand_rows.json`에 남겼고, `tools/check_override_keys.py`가 그 행의 `why`를 검사합니다.
- 보정 행의 칸 이름이 `tools/` 코드 어디에도 따옴표 글자로 나오지 않으면 읽는 코드가 없는 칸입니다. 지금까지의 칸은 기준 목록 `_unread_fields`(`파일:칸`)에 두었고 새 칸은 검사가 멈춥니다. 메모는 `_`로 시작하는 이름이나 `note` 칸에 적습니다.
- 컴파일과 생성은 `provenance/`를 읽지 않습니다. `remap_edges.py`만 보정 폴더 전체에서 구간 번호를 찾으므로 곁 파일에는 구간 번호(`e_` + 숫자 6자리)를 적지 않습니다.
- 규칙·추정·번역으로 만든 표는 행마다가 아니라 파일 머리(`설명`)에 만든 규칙·도구·기준 문서를 적습니다. 값 사전이라 읽는 도구가 머리 열쇠를 건너뛰지 않는 파일은 아래 표가 머리 설명입니다. 설정·열쇠 파일(`as_of.json`, `edge_keys.json`)은 근거를 두지 않습니다. 새 보정 파일은 `tools/override_rows.py`의 갈래 표에 먼저 넣습니다.

**사례 행 대신 규칙이 내는 값** (9회차 규칙 정리, 2026-12-04. 접은 행의 원문이 있는 곳: `docs/research/removed-override-rows.md`)

같은 꼴의 사례 행이 쌓이던 자리는 규칙이 값을 내고, 보정 파일에는 규칙과 다른 값(예외)만 둡니다. 규칙이 이미 내는 값과 같은 예외 행은 컴파일 오류입니다(예외 목록 없음).

- **개업 사건의 사업자** (`tools/compile.py`): 노선의 개업 사건은 그 날짜보다 뒤에 있는 그 노선의 이관(`from.line`이 그 노선) 가운데 가장 이른 것의 `from` 사업자가 사업자입니다. 뒤에 이관이 없으면 원본 값 그대로입니다. 근거: 원천 표는 노선마다 지금 회사만 알아 생성기가 모든 개업 사건에 지금 사업자를 적고, 사명 변경·합병·양도는 이관 사건으로 따로 들어옵니다. 이관은 그날 `from` 사업자가 영업하던 칸을 넘기므로 그 앞 개업의 사업자는 `from`이어야 합니다. 전에는 이관을 넣을 때마다 앞 개업 사건을 한 행씩 고쳤고(453행, 행마다 위키 노선·회사 문서 revid), 그 값이 사건마다 규칙 값과 같았습니다. 노선 단위 값은 첫 어림이고, 사건 재생 중 개업 사건이 연 칸을 처음 넘기는 이관을 만나면 그 이관의 `from` 사업자로 소급합니다(노선의 한 구간만 넘긴 이관이 상관없는 앞 개업에 걸리지 않게: 大阪メトロ中央線 2005, 北総線 1988. 결정 3-8a, 10회차). 예외는 `hand_op: true`가 붙은 개업 사건입니다(옛 `events_fix.json`의 사업자 행, 시드 동결 때 사건 행에 흡수. 손 값이 이김): 뒤에 이관이 없는 노선, 어떤 이관도 넘기지 않고 닫혀 노선 단위 값이 틀리는 칸.
- **불통 기간 표** (`overrides/suspended.json`, `tools/compile.py`): 불통은 기간 행 하나(`line`, `edges`, `from`, `to`, `why`)로 적고 컴파일이 suspend 사건과 (`to`가 있으면) resume 사건으로 펼칩니다. 재개가 다른 노선 이름으로 일어나면 `resume_line`, 계통 전용 칸이면 `route`, 30일이 안 돼도 남길 불통이면 `short_ok`(사유)를 적습니다. 구간마다 재개일이 다르면 재개 구간마다 행을 나눕니다. 근거: 전에는 같은 불통을 옛 `events_fix.json`의 suspend 행 + 「위와 같은 구간의 재개」 행 두 줄(464쌍)로, 또는 원천 표의 노선·역 이름으로 적어 생성기가 펼치던 옛 `suspended.json`(54행)에 적어 같은 구실의 표가 둘이었습니다. 펼친 사건으로 만든 DB가 접기 전과 같았습니다. 표의 행이 이미 있는 사건을 다시 내면 `suspended_dup`으로 멈춥니다. 원천 표(노리츠부시)의 노선 행에 딸린 불통만 생성기가 사건으로 냅니다. 보정 파일의 노선 행에 딸려 있던 불통(`official_lines.json`의 `susp` 33, `n05_fix.json`의 `suspend` 36)은 10회차에 이 표로 옮겼습니다(결정 3-8b): 생성기가 펼친 사건의 칸 범위를 ID 열쇠로 그대로 옮긴 57행(임시 운행만 계통의 운행일 사이 짧은 틈 新金線 1행 포함: 운행 토막을 가르므로 `suspended_short`로 멈추지 않음), 30일 규칙에 지워지던 3행과 생성기가 옛 선형이라 건너뛰던 9행은 옮기지 않았습니다(그 목록은 git 기록에 있습니다).
- **노선 표시 이름의 머리** (`overrides/lines_ja.json`·`lines_en.json`의 `prefix`, `tools/rules.py` `line_display`): 「가족|종류」 묶음에 머리가 있으면 그 묶음의 모든 노선은 표시 이름이 「머리 + 원래 이름」(영어는 사이에 빈칸)입니다. 노선 행(`lines`)이 있으면 그 값이 이깁니다. 근거: 같은 가족·종류 노선은 사업자 머리가 같고 뒤는 원래 이름 그대로라(山陽電気鉄道 + 網干線) 노선마다 통째로 적던 행(일본어 468, 영어 233)이 머리(195·126)에서 나옵니다. 펼친 값이 접기 전 표와 노선마다 글자까지 같았습니다. 머리로 나오는 값과 같은 노선 행(`lines_ja_rule_same`·`lines_en_rule_same`), 맞는 노선이 없는 머리(`line_prefix_unused`), 원래 이름 행이 여럿이라 머리를 붙일 이름을 못 정하는 노선(`line_prefix_ambiguous`)은 멈춥니다. 두 파일의 설명은 파일 안 `설명`에 있습니다.

**머리 설명** (값 사전이라 파일 안에 설명 열쇠를 둘 수 없는 규칙·추정·번역 표)

| 파일 | 만든 규칙·도구·기준 문서 |
|---|---|
| `kana_est.json` | 근거가 모자란 읽기(출처 `estimated`). 한자로 추정했거나 근거가 중간 하나뿐인 조사 값이고, 확정 규칙(높음 하나 또는 서로 독립인 중간 둘)을 넘으면 `kana.json`으로 옮긴다. 조사한 행의 근거는 `kana_evidence.json`과 `provenance/kana_est.json`에 있다 |
| `lines_ko.json` | 노선 한국어 이름 손 표(`사업자\|노선` → 이름). 나무위키에 노선 문서가 없거나 원자료 노선과 이름이 다를 때 사업자 짧은 이름 + 규칙 표기로 정한 값(DESIGN §9.3) |
| `operators_ko.json` | 사업자 한국어 짧은 이름. 나무위키 제목과 같게 두고, 없으면 지명 음차·한자어 한국 한자음 규칙으로 정한 값(DESIGN §9.2~§9.3) |
| `names_ko.json` | 역 한국어 표기 손 보정. 규칙 표기의 예외만 둔다(DESIGN §9.2, 출처 `hand`) |
| `line_fix.json` | 감사에서 고친 노선·사업자 한국어 이름(ID → 이름). 규칙은 DESIGN §9.3 |

## 시드 동결과 ID 잠금

12회차(판 `2026-12-04.32`)에 시드를 동결했습니다(ARCHITECTURE §4.1·§4.2). 그 뒤로는 `source/`가 원본이고 생성기는 후보만 냅니다.

- 흡수: 옛 `overrides/source_patch/<모듈>/*.yaml`(add·replace·drop)과 `overrides/events_fix.json`(사건 match·set·add)을 `source/`에 넣었습니다. 바꾼 행은 제자리에서 고쳤고, 더한 행은 모듈마다 `zz_hand.yaml`(이름 순으로 맨 뒤라 행 순서가 흡수 전과 같음)에, 선형은 출처·라이선스별 파일(`geometry/hand.yaml`·`gsi_experimental.yaml`·`n05.yaml`·`osm.yaml` 등)에 넣었습니다. 흡수 전후 `build/master.sqlite`·`names.sqlite`는 표마다 같았습니다. 행마다 원래 파일·작업·근거는 `source/provenance/hand_rows.json`에 있습니다.
- 사건 행의 손 칸: `hand_op: true`는 사람이 사업자를 정한 개업 사건(사업자 규칙·소급이 바꾸지 않음), `scope_line`은 노선 소속을 바꾼 사건의 원래 노선(범위를 그 노선의 선로로 찾음)입니다.
- `python3 -I tools/gen_source.py`는 기본으로 다시 만든 시드와 지금 `source/`의 차이만 `candidates/seed_diff.json`에 적습니다. 받을 행은 사람이 `source/`에 옮기고 근거를 `source/provenance/`에 적습니다. `NORIORI_SEED_FORCE=1`일 때만 생성기가 `source/`를 덮어씁니다(다른 생성기도 같음).
- `tools/gen_stamp.py --check`: 동결 판에 옛 보정 층(`source_patch/`·`events_fix.json`·`overrides/id_rename.json`)이 되살아나거나 `ids.lock`이 없으면 멈춥니다. 생성기만 읽는 보정 표(위 표의 「생성」 가운데 `gen_stamp.py`의 `GENONLY`)를 고쳐도 멈춥니다: 고쳐도 결과가 바뀌지 않으므로 값은 `data/source`에 적고, 표도 맞췄으면 `--seal`로 지문을 새로 적습니다.

`ids.lock`은 판 사이 공개 ID 잠금입니다(결정적 JSON, `tools/check_ids.py --lock`이 씀). 종류별 ID(node·line·route·service·operator·archive), 다시 주지 않는 `retired`(`ids/id_map.json`의 retired와 redirect된 ID), 지문(노드는 좌표·일본어 이름, 계통은 노선, 나머지는 일본어 이름), 구간 번호 범위·버린 구간 번호, `overrides/edge_insert.json`의 고정 구간 번호(`new_edge`)를 담습니다. `tools/check_ids.py`(빌드·CI 단계 `check_ids`, 시험 `tools/test_check_ids.py`)는 다음이면 멈춥니다.

- 잠긴 ID가 사라졌는데 redirect가 없음, `retired` ID를 다시 씀, 새 ID가 잠금에 없음(검토 뒤 `--lock`)
- 지문: 노드가 1 km 넘게 옮김, 이름이 통째로 바뀜, 계통의 노선이 바뀜. 같은 실체가 맞으면 `python3 -I tools/check_ids.py --accept <ID>`로 그 ID 지문만 새로 적습니다
- redirect: 형식, 사슬 끝이 없는 ID, 고리, 지금 있는 ID를 옛 ID로 적음, split 안의 split
- 이름 규칙: 해시 꼴, `_b` 꼬리, 이름에 없는 숫자·글자 꼬리
- `edge_insert` 행의 구간 번호가 잠금과 다름

### redirect

동결 뒤 공개 ID를 바꾸거나 합치거나 나누거나 없애면 `source/redirects/post_freeze.json`의 `rows`에 행을 적습니다(`old`, `kind`, `mode`, `new`, `why`). `mode`는 `redirect`(1:1, `new`는 ID 하나), `split`(여럿으로 나뉨, `new`는 둘 이상의 목록), `tombstone`(이을 곳 없음, `new` 없음)입니다. 팩 표는 대상마다 한 행(`old_id`, `kind`, `mode`, `new_id`)입니다. 컴파일이 팩 표 `id_redirect`로 내고, 앱은 저장된 기록을 고치지 않고 해석할 때만 따라갑니다(사슬은 끝까지, split은 다시 고르기, tombstone은 무효. DESIGN §2.10). `source/redirects/id_rename.json`은 동결 전 v0.x 개명·합침 기록이라 팩에 넣지 않습니다(`ids.lock`의 `retired`에만 들고 감사·`gen_extra.py`가 읽음).

## 스키마 선언

두 DB와 앱 팩의 표는 `tools/schema.py` 한 곳에 선언합니다(DESIGN §14). 표·열을 더하거나 바꿀 때는 여기부터 고칩니다.

| 선언에 적는 것 | 쓰이는 곳 |
|---|---|
| 열 이름·타입(TEXT/INTEGER/REAL)·NOT NULL·기본 키·색인 | `compile.py`의 `t()`가 이대로 표를 만듦. 선언에 없는 표·열, 타입이 다른 값, 빈 값, 겹친 키는 컴파일 오류 |
| 기간 표(`period=True`) | 원문 `valid_from`·`valid_to` 뒤에 `valid_from_lo`·`_hi`, `valid_to_lo`·`_hi` 4열을 `t()`가 붙임(`lib.per4`). 끝은 처음으로 유효하지 않은 날, 열린 끝 `9999-12-31`, 모르는 시작 `0000-01-01` |
| 하루짜리 날짜 열(타입 `D`) | 원문 뒤에 `_lo`·`_hi` 2열(`lib.lohi`). 모르면 셋 다 NULL |
| 참조(`>표`) | 컴파일 끝에 `schema.check_refs`가 가리키는 대상이 있는지 한 번에 봄 |
| 팩에 넣는지(`pack=True`), 앱이 읽지 않는 열(`-`) | `gen_tiles.py`가 팩에 넣는 표·열, 팩 안의 `pack_contract` 표, Dart 생성 파일 `packages/noriori_store/lib/src/pack/pack_contract.g.dart` |
| 팩 스키마 판(`PACK_SCHEMA`), 최소 앱 빌드(`MIN_APP_BUILD`) | `pack_meta`(`schema_version`, `min_app_build`), `manifest.json` |

```bash
python3 -I tools/schema.py --check   # 생성 파일과 DESIGN §14 표 목록이 선언과 같은지 (all.sh가 맨 앞에서 돌림)
python3 -I tools/schema.py --write   # 선언을 고친 뒤 생성 파일을 다시 씀
```

## 앱에 팩 넣기

```bash
bash tools/all.sh
bash tools/sync_pack.sh
```

`sync_pack.sh`는 `build/`의 `manifest.json`, `names.sqlite`, `rail.pmtiles`, `base.pmtiles`, `glyph-*.pbf`, `rail-osm.pmtiles`(있으면), `pack-master.sqlite`(앱 자산에서는 `master.sqlite`)를 `apps/noriori/assets/pack/`으로 복사합니다. `build/manifest.json.sig`가 있으면 지금 매니페스트와 맞는지 확인해 함께 넣고, 맞지 않으면 멈춥니다(서명은 공개 판에만, ARCHITECTURE §4.5). 먼저 `check_edition.py`가 내용이 바뀌었는데 판이 같은지 봅니다. 이 폴더는 빌드 산출물이라 저장소에 넣지 않습니다. 앱을 빌드하기 전에 실행합니다. `tippecanoe`가 없으면 `rail.pmtiles`와 `manifest.json`이 없어서 실패합니다.

## 기준일

`overrides/as_of.json`의 `as_of`가 기준일이고(현행 분모, 이름의 `checked`), `edition`이 판 번호입니다(`manifest.json`). 실행한 날은 팩 값에 영향을 주지 않습니다. 내용이 바뀌면 `edition`을, 기준일을 옮길 때만 `as_of`를 손으로 올립니다. 앱은 `edition`을 비교해 판을 고르므로 데이터를 바꿨으면 올려야 합니다 (ARCHITECTURE §4.5).

## 원천을 새로 받을 때

`all.sh`와 따로, 받을 때만 실행합니다.

```bash
python3 -I tools/wiki_fetch.py <제목 목록> data/imports/wiki      # 노선 문서
python3 -I tools/wiki_station.py                                 # 역 문서
python3 -I tools/wd_fetch.py data/imports/wikidata/stations.json # Wikidata
python3 -I tools/fill_kana.py                                    # 읽기가 빈 항목 목록
python3 -I tools/wiki_kana.py data/candidates/kana_want.json data/imports/wiki/kana.json
python3 -I tools/osm_fetch.py                                    # OSM 선로. Overpass를 1도 칸씩 천천히 부른다
python3 -I tools/gsi_railcl.py <tiles.sqlite> <manifest.jsonl>   # 받아 둔 지리원 타일에서 철도 중심선만 추림. 타일 목록과 manifest 만들기는 파일 첫머리
python3 -I tools/osm_fetch.py railbed                            # OSM 폐선 노반. 철도 태그 없이 길로 그려진 것 (○○線廃線跡, 자전거길)
```

받은 뒤 `python3 -I tools/lock_sources.py`로 잠금을 고쳐 적고 `bash tools/all.sh`를 돌립니다(`all.sh`는 생성 앞에서 스냅샷이 잠금과 같은지 보고, 다르면 멈춥니다. 생성 뒤에는 도구가 만든 파일의 지문까지 다시 적습니다). 같은 sha256의 받은 날은 유지합니다. 위키 노선도에서 새로 나온 옛 역 후보는 생성기를 돌릴 때마다 `candidates/wiki_insert.json`에 새로 쓰이고, 계속 쓰려면 `overrides/wiki_insert.json`으로 옮깁니다. 감사 지적이 고쳐졌는지는 `tools/audit_db.py`와 `tools/dev/regression/run.py`(회귀 사례)가 다시 확인합니다.

## 출처 표시

`source` 값은 그 값이 실제로 온 곳입니다.

| 값 | 뜻 |
|---|---|
| `noritsubushi` | 노리츠부시 표 |
| `wikipedia`, `wikipedia:<revid>` | 일본어 위키백과. 옛 폐선의 km, 구간 이력, 역 문서의 날짜 |
| `station_database` | station_database의 이름과 날짜 |
| `wikidata` | Wikidata |
| `namuwiki` | 나무위키 표제어. 규칙으로 나오지 않는 값만 |
| `rule` | 규칙으로 만든 값 |
| `estimated` | 한자에서 읽기를 추정한 값 |
| `hand` | 사람이 정한 값 (`overrides/`, 생성기 안의 표) |
| `a+b` | 두 출처에 걸친 값. km의 `noritsubushi+wikipedia`는 표의 km를 위키 km 비율로 나눈 끼워 넣은 역 구간 |

`geometry/gsi.yaml`은 국토지리원 최적화 벡터 타일의 철도 중심선 RailCL(PDL 1.0. 현행 구간 대부분과 선로가 남은 폐선 구간), `geometry/n02.yaml`은 N02 2020·2024·2025판(CC BY 4.0), `geometry/n02_legacy.yaml`은 2005·2008·2015판(商用可 조건), `geometry/n05.yaml`은 N05 2024판(国土数値情報 이용 조건, 비상업), `geometry/osm.yaml`은 OpenStreetMap(ODbL 1.0)입니다. 손으로 뽑거나 확인한 행은 `geometry/gsi_experimental.yaml`(국토지리원 벡터 타일)과 `geometry/hand.yaml`에 있습니다. 조건이 달라 파일을 나눴고 조건은 `geometry/LICENSE.md`에 있습니다. `osm.yaml`은 `master.sqlite`, `rail.pmtiles`에 넣지 않고 `rail-osm.pmtiles`로만 만듭니다. 역의 원래 좌표에도 쓰지 않습니다. 이 선에 맞춘 역 점은 `rail-osm.pmtiles`에만 있습니다.

폐선 구간은 OSM 폐선 조각이 경로의 절반을 넘고 끊긴 길이가 짧아야 선형을 붙입니다. 이 규칙으로 떨어진 구간 중 `overrides/closed_geometry.json`에 있는 것은 그 원천의 경로를 받아들입니다. 이 파일은 `tools/dev/n05_closed.py`가 国土数値情報 鉄道時系列(N05)과 대조해 만듭니다. 같은 노선의 N05 선형에서 경로 점의 90% 이상이 100m 안, 가장 먼 점도 150m 안이어야 합니다. 그래도 선이 없거나 끝이 역에서 300m 넘게 떨어진 폐선 구간은 N05 선형을 씁니다 (`geometry/n05.yaml`). 같은 이름 노선의 조각 중 폐지 직전 기간의 것만 씁니다. N05는 사업자가 바뀔 때도 기간을 끊어 지금 선로의 옛 기록이 폐선처럼 보이기 때문입니다.

선형 행의 `plat`은 그 끝을 노선의 N02 승강장에 맞췄다는 뜻입니다 (`a`, `b`). 한 노드를 여러 노선이 쓰면 좌표는 하나뿐이라 노선마다 승강장이 노드 좌표와 떨어져 있습니다.

## 역 좌표

`source/positions/`의 좌표는 이렇게 정합니다. 뒤의 값이 앞의 값을 덮습니다.

1. station_database. 같은 이름의 다른 사업자 역과 좌표가 같은 경우가 많습니다. 다른 지방의 같은 이름 역 좌표가 붙은 노드는 묶음 판정 전에 `overrides/hand_tables.json`의 `POSFIX`로 고칩니다. N05로 넣은 옛 폐선의 역은 station_database에 없거나 N05 역 점에서 1.5km 넘게 떨어지면 N05 역 점을 씁니다.
2. Wikidata, 또는 앞뒤 역에서 km로 보간한 값 (`interpolated`).
3. 현행 역이 자기 사업자의 N02 승강장 선분에서 300m 넘게(2km 미만) 떨어지면 승강장 가운데. 시드를 만들 때만 돕니다. 묶음과 환승 판정이 끝난 뒤에 고칩니다. 거리로 판정하는 값이 교정 때문에 흔들리면 안 되기 때문입니다.
4. `overrides/node_fix.json`의 `lat`, `lon`. 원천에 좌표가 없는 신호장, 연락선 분기, 옛 역입니다. `pos_src`에 출처, `pos_note`에 근거를 적습니다. 생성기가 만들지 않고 손으로 넣은 노드(`source/nodes/zz_hand.yaml`)는 node_fix가 닿지 않으므로 같은 노드의 `source/positions/zz_hand.yaml` 행에 좌표·`quality`·`source`를 적습니다(손 판독은 `hand`). node_fix의 `"kana": null`은 다른 이름에서 가져온 틀린 읽기를 지우라는 뜻이고, 그 읽기로 만든 한국어·영어 이름도 지워 일본어 표기 그대로(`ja_as_is`)가 됩니다. node_fix의 `ko`·`en`은 손 값이라 출처가 `hand`이고, 나무위키 문서를 직접 열어 일본어 역명·읽기를 맞춘 제목이면 `ko_source: namuwiki`로 그 출처를 적습니다(DESIGN §9.2, 11회차 묶음 4).
5. `gen_geometry.py`가 옮긴 값. 보간 좌표와 지금 서지 않는 옛 역은 N02 선로 위 km 지점으로, 역 이전(`overrides/moved.json`)의 옛 역은 이전 전 N02 판의 승강장으로 옮깁니다.

공개 ID는 영어 이름입니다 (ARCHITECTURE §4.2). 표는 추적 파일 `ids/id_map.json`이고, 열쇠(내부 키)는 원천 개체의 변하지 않는 열쇠입니다: 노드는 묶음 대표 열쇠(`s<station_database 번호>:<계열>`, `x<계열>:<원천 표 이름>` 등), 노선은 `<계열>|<노선 이름>`, 계통은 `<노선 열쇠>|main` 또는 `|<첫 부품 번호>`, 사업자는 `o_<회사 코드>`, 열람 전용(`archive`)은 생성기의 원천 열쇠(`a_`+해시). 읽기는 열쇠에 들지 않아 읽기를 고쳐도 ID가 바뀌지 않습니다. 지금 빌드에 나오지 않는 옛 공개 ID는 `retired`에 두어 다시 주지 않습니다. 새 노선을 넣어 표에 없는 항목이 생기면 `gen_source.py`(열람 전용은 `gen_extra.py`)가 멈춥니다. 그때는 `NORIORI_SEED_FORCE=1 NORIORI_NEW_IDS=1 bash tools/all.sh`로 임시 ID를 내고, `python3 -I tools/new_ids.py`로 영어 이름 ID를 `ids/id_map.json`에 더한 뒤 `bash tools/all.sh`를 다시 돌립니다. 판 사이 ID 잠금은 위 「시드 동결과 ID 잠금」과 「redirect」입니다. 계통별 표 km 대조는 `candidates/n_routes.json`이 있을 때만 `compile.py`가 합니다.

## About the data (English)

Line composition and ownership follow official sources: the MLIT railway handbook 鉄道要覧 and legal records. Current sections follow the railway centre lines of the GSI optimised vector tiles (国土地理院最適化ベクトルタイル, PDL 1.0), and a few are traced from GSI vector tiles and aerial photos. Other track shapes come from the National Land Numerical Information datasets N02 and N05 and from OpenStreetMap. Station lists, dates, distances and readings are cross-checked against company histories, official statistics, the National Diet Library's digitised collections and Wikipedia.

A fact is used only when 1 primary source or 2 independent secondary sources support it, and the source is kept with every corrected row. The one exception is readings found only in the railforum station lists: they are used and marked as resting on a single source. Dates are actual service dates. When only a range is known, the range is stored as is.

The database was frozen after 2 consecutive independent full audits found no errors. Public IDs are locked across editions in `data/ids.lock`, with redirects for merged or renamed entries. Current totals are in [docs/db-status.md](../docs/db-status.md), open questions in [docs/research/audit9-open.csv](../docs/research/audit9-open.csv), and sources and licences per file in [NOTICE.md](NOTICE.md).
