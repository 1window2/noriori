# 10회차 스키마·구조 설계 (2026-12-04)

상태: 설계. 10회차(사용자 지시 2026-12-04: 「미뤘던 스키마 및 구조 뜯어고치기, 9회차까지 미뤘던 모든 리스크·하자·결정 해결」)의 구조 변경을 한 글에 모은다. 1.0.0 전이라 팩·기록·ID의 호환은 보지 않는다. 미해결 항목 전수 목록과 묶음별 처리는 [audit10-plan.md](audit10-plan.md).

## 1. 지금 (2026-12-04.4 판에서 잰 것)

| 대상 | 지금 |
|---|---|
| 기간 표 | master 28표 + names 4표. 원문 2열 + `_lo/_hi` 4열을 다 가진 표 9, `gap_` 접두 1(`route_stop_gap`), 일부 열만 2(`edge_km_period`, `route_parallel`), `date_lo/date_hi` 1(`denominator_unit`), 원문만 15, `opened/closed` 2(`archive_line`, `archive_stop`) |
| 열린 끝 | 원문 `ongoing`, NULL(names.name 59,925행, name_route 3, closed_section 5,060), 4열에서는 `9999-12-31` |
| 모르는 시작 | 원문 NULL(service·service_edition 27, line_period 25, archive 354, name 63,744) 또는 `[..x]`, 4열에서는 `0000-01-01` 또는 NULL(service_edition) |
| 판정 | 파이썬 `lib.lohi`, Dart `stateOn`·`stateOfPeriod`가 바탕. Dart에 따로 짠 판정이 9곳 이상(`duplicateAt`, `_spanCovers`, `openStopGap`, `stopGapOn`, `_coversAll`, `NetKmPeriod.on`, `pickNameRow`, `_mayRunIn`, `_surelyRanIn`), 리더에 `_overlapping`·`pastTempMarks`·`_span`. 잇닿음 판정은 「끝 상한 == 시작 하한」 5곳(R4B-21) |
| 표 선언 | `t(name, cols, rows)`가 타입·제약 없는 `create table`. master 58표 중 PK 선언 15, 외래 키 0 |
| 팩 | `gen_tiles.py`의 허용 목록 44표. 스키마 판 3이 `gen_tiles.py`와 Dart 상수에 따로. 앱은 표·열 탐침 27곳으로 옛 팩을 견딤. 필수 표·열 검사 없음. 기준일(`floor_date`)은 Dart 상수 |
| 시험용 팩 | 손으로 만든 작은 팩 4곳(3·17·2·3표). 탐침이 있어야 돎 |
| 불변식 | 도달성·날짜 불변식은 파이썬 시뮬레이터(`appsim.py`) 위에서만. Dart 대조는 표본, 기간 km는 대조 밖(`periodKm: false`) |
| 사용자 DB | 외래 키 선언 0, 안 쓰는 `PhotoTable`, 이관 단계 빈 맵 |
| 공개 ID | 내부 키가 이름 열쇠 읽기 표(`kana.json`·`kana_est.json`)의 값에서 나옴. 읽기 행을 빼면 ID가 달라짐 |

## 2. 기간 표현 (A05, R4B-21, 결정 3-5)

### 2.1 열

기간을 가진 표는 모두 아래 6열을 같은 이름·같은 뜻으로 가진다.

| 열 | 뜻 | 값 |
|---|---|---|
| `valid_from`, `valid_to` | 원문(EDTF). 표시와 근거용. 판정에 쓰지 않는다 | 하루·달·해·연대·범위. 열린 끝은 `ongoing` 하나. 모르는 시작은 NULL 하나(`[..x]`는 「x까지는 시작했다」는 근거가 있을 때만) |
| `valid_from_lo`, `valid_from_hi` | 시작의 가장 이른 날·가장 늦은 날 | `YYYY-MM-DD`, NOT NULL. 모르는 시작의 lo는 `0000-01-01` |
| `valid_to_lo`, `valid_to_hi` | 끝(= 처음으로 유효하지 않은 날)의 가장 이른 날·가장 늦은 날 | `YYYY-MM-DD`, NOT NULL. 열린 끝은 둘 다 `9999-12-31` |

- 4열은 한 함수(`lib.per4(valid_from, valid_to)`)만 만든다. 표를 쓸 때 스키마 선언에 「기간 표」라고 적힌 표는 `t()`가 4열을 스스로 붙이고 검사한다(지금의 `check_dates`).
- 이름을 맞춘다: `route_stop_gap`의 `gap_from…` → `valid_from…`, `denominator_unit`의 `date_lo/date_hi` → 4열, `archive_line`·`archive_stop`의 `opened/closed` → `valid_from/valid_to`, `edge_km_period`·`route_parallel`은 6열 전부.
- 하루짜리 날짜 열(`node_move.moved_on`, `closed_section.abolished`·`last_service`, `edge_life.last_service`·`legal_abolition`, `map_marker.abolished`, `route.closed_from`)은 `X` + `X_lo` + `X_hi` 3열로 같은 규칙을 따른다. 모르면 셋 다 NULL.
- 길이 0 기간(시작 = 끝)은 쓰지 않는다. 「선 적 없는 정차 행」(지금 `route_stop` 4행)은 `is_stop = 0`으로 적고 기간은 그 계통의 수명으로 둔다. 감사 K222가 길이 0을 오류로 본다.

### 2.2 names.sqlite의 기본 이름 행

`name`의 「기간 없는 행」(원문 NULL/NULL, 59,925행)은 「지금 이름」이다. 원문은 그대로 두고 4열을 이렇게 채운다: 같은 (개체, 언어, 노선 한정)의 옛 이름 행이 있으면 시작 = 가장 늦게 끝난 옛 이름의 끝(`to_lo`, `to_hi`), 없으면 `0000-01-01`. 끝은 `9999-12-31`. 그러면 「그날 이름」은 「그날을 덮는 행」 하나로 정해지고 `pickNameRow`의 따로 짠 차례가 필요 없다. 옛 이름 행끼리 겹치거나 지금 이름 행과 겹치면 감사 오류로 낸다(지금 몇 건인지는 구현 때 먼저 잰다).

### 2.3 판정 함수

- 파이썬: `lib.lohi`(원문 → lo, hi), `lib.per4`, `rules.ivl`·`may`·`must`(겹침). 감사·시뮬레이터가 따로 짠 비교는 이 셋으로 바꾼다.
- Dart(core `date/period.dart` 한 파일):
  - `NetPeriod`(4값 모두 non-null, `NetPeriod.fromRow`만 만든다. 원문은 표시가 필요한 자료형에만 따로 둔다)
  - `stateOfPeriod(date, period)` → 전·확실·아마·후·모름. 지금의 `stateOn`.
  - `follows(a, b)`: a의 끝과 b의 시작이 잇닿는가. 범위 경계면 「아마 잇닿음」. 지금의 「끝 상한 == 시작 하한」 5곳을 대신한다.
  - `overlap(a, b)`: 확실히·아마·안 겹침.
- 1절 표의 따로 짠 판정 12곳은 위 함수를 부르게 바꾸거나 지운다. `network.dart`·`display_rules.dart`·`line_stitch.dart`·`selector.dart`·`scorer.dart`의 날짜 `compareTo`는 `period.dart` 밖에 남기지 않는 것을 목표로 하고, 남는 곳은 경계 검사(`check_boundaries.py`)의 허용 목록에 사유와 함께 적는다.
- 읽는 차례(R4B-13): 기간 표의 행은 리더가 `ORDER BY valid_from_lo, valid_to_hi, rowid`로 읽는다. 「첫 등장 순서」에 기대던 14곳은 구현 때 뜻을 하나씩 정한다.

### 2.4 모호한 날짜 (결정 3-5b)

「頃·以前·以降·不明」 머리말은 `rules.fuzzy_date(text)` 한 함수가 범위로 바꾼다(頃 = 그 해·달 범위, 以前 = `[..x]`, 以降 = `[x..]`, 不明 = NULL). `gen_renames.py`와 `gen_wiki.py`가 함께 쓴다.

## 3. 표 선언과 팩 계약 (A06, A08, A14 ④, DB-20, A07)

### 3.1 스키마 선언 하나

새 파일 `tools/schema.py`에 master·names의 모든 표를 선언한다. 표마다 열 이름, 타입(`TEXT`·`INTEGER`·`REAL`), NOT NULL, 기본 키, 기간 표 여부, 색인, 팩에 넣는지, 앱이 읽는 열. 이 선언에서 나오는 것:

1. `create table` 문(`t()`가 선언에서 읽는다. 선언에 없는 표·열을 쓰면 컴파일 오류).
2. 팩 허용 목록(`gen_tiles.py`의 손 목록을 없앰)과 팩 복사 때 빼는 열(앱이 안 읽는 열).
3. 팩 안의 `pack_contract(table_name, column_name, type, required)` 표와 `pack_meta`(`edition`, `as_of`, `floor_date`, `schema_version`, `min_app_build`).
4. Dart 생성 파일 `packages/noriori_store/lib/src/pack/pack_contract.g.dart`(표 → 열 목록, 스키마 판). `tools/schema.py --check`가 생성 파일이 선언과 같은지 본다(로컬 CI·GitHub CI).
5. DESIGN의 표 목록(§18)을 같은 선언에서 검사한다.

외래 키는 선언에 「이 열은 저 표의 키」로 적고, sqlite 제약이 아니라 컴파일 끝의 검사 하나(`schema.check_refs`)로 본다(빌드 중간에 순서 없이 표를 쓰기 때문). 감사에 흩어진 「없는 ID」 검사는 이것으로 모은다.

### 3.2 앱

- 스키마 판을 4로 올린다. `supportedPackSchema`는 생성 파일에서 온다.
- 팩을 고른 뒤 한 번 `pack_contract`를 읽어 앱이 읽는 표·열이 모두 있는지 본다. 어긋나면 `PackUnavailable`. 탐침(`_hasTable`·`_hasColumn`·`_hasNames`·`sqlite_master`·`pragma_table_info`) 27곳과 그 분기를 지운다.
- 기준일·기준 시점은 `pack_meta`에서 읽는다. Dart 상수는 시험 기본값으로만 남긴다.
- `master.node`를 직접 읽는 3곳(A07): `groupPrefs`는 `node_public`으로, 내보내기 이름 2곳은 `pack_export_names.dart`로 옮기고 경계 검사에 「`master.node`는 그 파일에만」을 넣는다.
- 매니페스트의 `min_app_build`를 읽어 앱 빌드 번호가 낮으면 그 팩을 고르지 않는다(S04, A23의 한 조각). 판 번호가 같을 때의 선택 규칙(A22)은 「내용 해시가 다르면 묶음 쪽」으로 정한다.

### 3.3 시험용 팩

`packages/noriori_store/test/support.dart`에 `emptyPack()`을 둔다: 생성 파일의 계약대로 모든 표를 빈 채 만든다. 손으로 표를 만들던 시험 4곳은 이것 위에 필요한 행만 넣는다. 탐침이 없어지므로 표가 모자란 팩은 계약 검사에서 걸린다(그 시험도 하나 둔다).

## 4. 불변식을 Dart로 (A04, R4A-03, B03)

- store 시험 `invariants_real_test.dart`: 실제 팩을 읽어 (가) 도달성: 모든 계통·날짜 표본에서 고를 수 있는 역 쌍이 펼쳐지고 거리 합이 맞음 (나) 날짜: 그날 정차·수명·이름이 서로 어긋나지 않음 (다) 기간 km를 켠 거리 합. 파이썬 `invariants.py`의 reach·on_date와 같은 뜻이고, 옮긴 뒤 파이썬 쪽은 빌드 자료 검사(sums·phantoms·km_collapse·cuts)만 남긴다.
- `core_parity_test.dart`의 `periodKm: false`를 없애고 `appsim.py`에 기간 km를 넣는다. 표본(`core_fixture.py`)에 끝 없는 정차 공백·승계 정차·범위 날짜·닫힌 계통·구간 끄기·계통을 넘는 펼치기를 넣는다.
- 팩이 없으면 조용히 건너뛰던 실제 팩 시험은 `REQUIRE_PACK=1`(CI)에서 실패한다(A02).

## 5. 사용자 DB (A16, 결정 4-5, B16, A01)

- 외래 키: `ride_leg.ride_id → ride.id`(ON DELETE CASCADE), `ride.trip_id → trip.id`(SET NULL). `PRAGMA foreign_keys = ON`. 병합·되돌리기·정리의 쓰는 차례를 여정 → 기록 → 구간으로 맞춘다.
- `PhotoTable`을 뺀다. 스키마 판을 올리고 이관 단계(`schemaSteps`)와 백업 올림 단계(`backupSteps`)를 한 쌍으로 넣는다(이관 시험 포함).
- 캐시 `ride_cache.effective_lo/hi`를 실제로 쓴다: 연도 쿼리 2곳의 원문 `substr`을 없앤다(A01 잔여, B16).

## 6. 공개 ID 내부 키 (결정 3-1)

- 지금: 새 노드의 ID는 이름 읽기에서 만들고, 그 읽기는 이름 열쇠 표에서 온다(`gen_source.py` `KANA_ID`). `data/imports/id_map.json`이 (내부 키 → 공개 ID)를 붙든다.
- 바꿈: 내부 키를 읽기에서 떼어 낸다. 원천 개체의 변하지 않는 열쇠(원천 종류 + 원천 ID, 손 개체는 보정 행의 `id`)를 내부 키로 삼고 `id_map`을 그 열쇠로 다시 적는다(한 번의 옮김 도구, 공개 ID는 그대로). 읽기가 바뀌어도 ID는 안 바뀐다.
- `id_map`은 `data/imports`(추적 밖)에 있어 동결의 근거가 못 된다. `data/ids/id_map.json`으로 옮겨 추적한다(A23의 `ids.lock`은 이 파일의 동결 판). 열람 전용 ID가 `git show HEAD:`에 기대는 것(G3-01)도 같은 파일로 옮긴다.
- 그 뒤에 겹친 읽기 약 1,700행(이름 열쇠 ↔ ID 열쇠)과 죽은 후보 102행을 정리한다.

## 7. compile.py (A14, B2-14, B09, B2-03)

모든 묶음이 `compile.py`를 고치므로 나누기는 **맨 뒤**에 한다. 나눈 앞뒤로 DB가 바이트까지 같은 것이 합격 조건이다.

- 7구획(보정 읽기·검증 / 환승·hub / 연결·끝 역 / DB 쓰기 / 재설계 표·line_period / names / 보고)을 `tools/compile/` 아래 모듈로. 구획 사이는 이름 붙은 dict만 주고받는다.
- 그 전에 하는 정리: 끝 역 판정 5가지(`era_end`·`_END`·`_term_on`·`isend0`·`thru_then`)를 하나로(B09), 기간 빼기 인라인 5벌을 `_iv_sub` 하나로(B2-14), `node_canon(id, line)` 하나(B2-03).

## 8. 깨지는 가정

| 가정 | 어디 | 대응 |
|---|---|---|
| 기간 열 이름이 표마다 다름(`gap_from`, `date_lo`, `opened`) | compile 쓰는 곳, 감사·시뮬레이터·회귀 판정·상태 문서의 읽는 곳, Dart 리더 | 이름을 한꺼번에 바꾸고 `grep`으로 전수 확인. 옛 이름이 남으면 스키마 선언 검사가 잡음 |
| 원문이 NULL이면 「기간 없음」 | names를 읽는 파이썬 전부(`valid_to is null`로 지금 이름을 고름) | 원문은 그대로 둠. 4열만 채움 |
| 4열이 NULL일 수 있음 | Dart `NetPeriod`(nullable 4값), `stateOn`의 null 분기 | 팩 4에서는 non-null. null 분기 삭제 |
| 표·열이 없을 수 있음 | 리더의 탐침 27곳, 손으로 만든 시험 팩 4곳 | 계약 검사 1회, `emptyPack()` |
| 스키마 판 3 | `gen_tiles.py`, Dart 상수, 문서(「스키마 2」로 적힌 곳) | 4로, 한 곳에서 생성 |
| 팩에 든 열을 앱이 다 읽지는 않음 | `gen_tiles.py` 복사 | 안 읽는 열을 뺌. 크기·서명 대상이 바뀜 |
| 행 순서 = 첫 등장 순서 | 리더 `ORDER BY rowid`, core의 「첫 행」 14곳 | 기간 순으로. 뜻이 바뀌는 곳은 시험으로 고정 |
| `floorDate`가 컴파일 시간 상수 | core 4곳 | 세션이 팩에서 읽어 넘김 |
| 기록·백업 스키마가 그대로 | 백업 형식 2, 이관 단계 없음 | 스키마 판을 올리고 단계 쌍 추가. 1.0.0 전이라 옛 백업은 올림 단계로만 받음 |
| ID가 읽기에서 나옴 | `gen_source.py`, `new_ids.py`, `id_rename.json`, 읽기 보정 표 | 옮김 도구로 `id_map` 열쇠를 바꾸고 공개 ID가 하나도 안 바뀐 것을 대조 |
| 감사 경고 기준선의 항목 이름 | `tools/dev/audit_warn_baseline.json`, 회귀 사례의 `checks` 글자 | 항목 열쇠를 제목이 아니라 번호로(R4A-12). 기준선·사례를 함께 옮김 |

## 9. 순서와 합격 조건

1. 빌드 쪽 스키마(2·3.1절): 판 4 팩. **값은 그대로**여야 한다. 직전 판 대조에서 바뀐 것은 열 이름·더해진 열·빠진 열뿐.
2. 앱 쪽(2.3·3.2·3.3·4·5절): 탐침 0, 따로 짠 판정 0, 시험 전부 통과, 화면 순회에서 직전 판과 화면이 같음(전 노선 9개 날짜 비교).
3. ID 내부 키(6절): 공개 ID 변화 0.
4. 미룬 구조 지적과 데이터 묶음(계획 문서).
5. compile.py 나누기(7절): DB 바이트 동일.

묶음마다 엄격 빌드, 직전 판 대조, 시험, 로컬 CI를 지나야 다음으로 간다.
