# 지운 보정 행 색인

보정 행이 끝없이 쌓이지 않게 회차마다 읽는 곳이 없는 행, 빌드가 이미 내는 값과 같은 행, 규칙으로 낼 수 있는 사례 행, 사실과 맞지 않는 행을 지웠다. 묶음마다 규칙 한 줄과 건수만 적는다. 지운 행의 원문(값과 근거 글)은 「지운 커밋」의 부모 커밋에 있는 `data/overrides/<파일>`에 그대로 있다(예: `git show 2047c0a8:data/overrides/suspended.json`). 커밋으로 열 수 없는 판은 아래 표에 원문이 있는 곳을 적는다. 묶음마다 전체 빌드로 전 표를 대조했고, 아래 「DB」 칸이 그 결과다.

2026-12-08 저장소 정리(사용자 결정 2026-12-07)로 묶음별 기록 문서(audit9·audit10 removed-override-rows, audit10-w5-removed-operator-rows)와 원문 JSON 3개를 이 색인 하나로 줄였다. 그 원문은 10회차 머지 ff5c649f의 `docs/research/`에 있다.

## 지운 커밋과 원문 위치

| 회차 | 지운 커밋 | 원문이 있는 곳 | 원문 파일 |
|---|---|---|---|
| 8회차 규칙 전수 점검 | 2047c0a8 | 0026ef9b | `git show v1.0.4:docs/research/audit8-removed-override-rows-2026-12-02.json` |
| 9회차 | a1825e96 | 2047c0a8 | `git show v1.0.4:docs/research/audit9-folded-override-rows-2026-12-04.json`(규칙으로 접은 행), [kana-evidence-archive.json](kana-evidence-archive.json), [regression-cases-archive.json](regression-cases-archive.json) |
| 9-2회차 | d5c90f01 | a1825e96 | — |
| 10회차 | ff5c649f | d5c90f01 | [kana-evidence-archive.json](kana-evidence-archive.json)(옮긴 근거 행 195) |
| 읽기 근거 보정 2026-12-23 | `v1.1.0` 머지 | 태그 `v1.0.4` | — |
| 판 2026-12-25.1 | `v1.1.0` 머지 | 연구 원자료(지운 행 111개와 지우기 앞의 원문 파일) | [transfer-pairs-out.csv](transfer-pairs-out.csv)(옮긴 환승 판정 88쌍) |

## 묶음

| 회차·묶음 | 파일 | 건수 | 규칙 | DB |
|---|---|---:|---|---|
| 9회차 G3-05 | `suspended.json` 「北リアス線」「南リアス線」 열쇠 | 8 | 맞는 노선 부품이 없는 이름 열쇠는 쓰이지 않는 행(같은 4행이 「リアス線」 열쇠에 있음). 쓰이지 않는 행이면 빌드가 멈춤 | 0 |
| 9회차 G3-05 | `archive_fix.json` 이름 행(天理市·浜大津) | 2 | 그 이름의 열람 전용 역이 없음(두 역은 노드) | 0 |
| 9회차 G3-05 | `wiki_insert_stations.json` 桟橋線 紺屋町通 | 1 | 앞 역이 표에 없어 끼워지지 않음(정류장은 edge_insert·stop_dates에 있음) | 0 |
| 9회차 규칙 정리 | `wiki_insert_moves.json` `moved` 칸 | 185칸 | 읽는 코드 없는 사본(원천은 `moved.json` `date`) | 0 |
| 9회차 규칙 정리 | `kana_evidence.json` | 142 | 읽기 행이 없는 근거 행은 `kana-evidence-archive.json`으로 옮김 | 0 |
| 9회차 규칙 정리 | `source_patch` replace | 3 | 원본 행과 글자까지 같은 replace | 0 |
| 9회차 규칙 정리 | `line_history.json` | 1 | 노선 수명 밖 소속 행(휴지 결과 기준) | 0 |
| 9회차 규칙 정리 | `extend.json` | 3행 + 1칸 | 이음을 하나도 만들지 못하는 방면 행 | 0 |
| 9회차 규칙 정리 | `events_fix.json` 운휴 쌍 | 6 | 30일 안에 재개한 suspend·resume 쌍(운휴 수록 기준이 통째로 지움) | 0 |
| 9회차 규칙 정리 | `events_fix.json` 사슬 | 14 | 한 사건을 두 행이 고치던 것을 앞 행에 합침 | 0 |
| 9회차 규칙 정리 | `lines_ja.json` 9·`lines_en.json` 7 | 16 | 표 값이 원래 이름과 같은 행 | 같은 글자 official 별칭 −16 |
| 9회차 규칙 정리 | `old_names_kana.json` | 8 | 그 노드에 그 옛 이름 행이 없어 한 번도 찾지 않은 읽기 | 0 |
| 9회차 규칙으로 접음 | `events_fix.json`·`kana_fix.json`·`lines_ja/en.json`·`suspended.json` | 1,878 → 463 등 | 개업 사업자 규칙, 불통 기간 표, 계통 읽기 = 끝 노드 읽기, (가족, 종류)별 머리. 규칙은 [data/README.md](../../data/README.md) 「사례 행 대신 규칙이 내는 값」 | 계통 읽기 90개 생김 |
| 9-2회차 결정 3-3 | `kana_fix.json` 4·`line_fix.json` 1 | 5 | 어느 칸·노선 이력에도 안 쓰이는 사업자는 내지 않음 | 사업자 4 빠짐 |
| 9-2회차 결정 2-2 | `edge_dates.json` | 1 | 東田本線 駅前–駅前大通 시작일을 개업 사건 날짜 고침으로 옮김 | 사업자 3칸 바뀜 |
| 9-2회차 결정 2-1 | `kana_fix.json` `route:` | 28 | 계통 읽기는 양 끝 역 읽기(규칙이 낼 수 있는 이름에 다른 값이면 컴파일 오류 `kana_fix_rule_conflict`) | 0 |
| 9-2회차 결정 3-12 | `invariant_exceptions.json` `on_date` | 6 | 걸리는 날이 없는 예외 | 0 |
| 10회차 W4 | `kana.json` 160·`kana_est.json` 571 | 731 | 공개 ID 내부 키가 읽기에서 떨어진 뒤 ID 열쇠 읽기와 같거나(dup) 다르거나(conflict) 이름이 없는(dead) 이름 열쇠 행. `line:`·`op:` 열쇠는 남김 | 0 |
| 10회차 W4 결정 2-12 | `kana.json` → `kana_est.json` | 210(옮김) | 근거가 중간 하나뿐인 읽기는 추정 표에 둠 | 한국어 출처 rule → estimated |
| 10회차 W4 | `id_rename.json` `kind: key` | 17 | 새 공개 ID 표 `data/ids/id_map.json`에 이미 있는 옛 키 행 | 0 |
| 10회차 W5 결정 3-8a | `events_fix.json` 개업 사업자 | 9 | 개업 사건이 연 칸을 처음 넘기는 이관의 from이 개업 사업자(소급 규칙이 같은 값을 냄) | 0 |
| 10회차 W6-B | `node_fix.json` | 칸 172 | 지금 이름 읽기로 낸 규칙 값과 같거나 다른 출처가 덮던 ko·en 칸 | 출처 칸만 |
| 10회차 W6-B | `old_names.json` | 칸 743 | 그 행 읽기로 낸 규칙 값과 같은 ko·en 칸(kana·why는 남김) | 출처 칸만 |
| 10회차 W6-B | `stop_dates.json` | 14 | 원본이 같은 날을 내거나 죽은 행(곁 근거 글도 함께) | 0 |
| 10회차 W6-B | `renames_n05.json` | 429 | 같은 (노드, 옛 이름)의 손 개칭이 이기던 N05 행 | 0 |
| 10회차 F2 | `n05_fix.json` 4·`renames_n05.json`(넓은 범위 12노드와 地鉄ビル前·下関駅前)·`old_names_kana.json` 1·`kana_est.json` 1 | — | 사실과 맞지 않는 옛 이름·개칭(長府駅前, 長田四丁目, 下関駅前 등)과 넓은 범위 N05 개칭 행(손 행이 범위를 좁힘), 쓰이지 않던 이름 열쇠 추정 읽기(天神下) | 이름 행 바뀜 |
| 읽기 근거 보정 2026-12-23 | `kana_est.json` | 4 | 한자로 추정했고 근거를 찾지 못한 읽기(柳ヶ坪·富士保前·二十二線·二十七線). 근거가 없으면 일본어 표기 그대로 둠 | 4곳 읽기·한국어·영어 이름 바뀜 |
| 판 2026-12-25.1 | `hub_not.json` | 88(옮김) | 막는 환승 후보가 없는 행. 판정은 `transfer-pairs-out.csv`에 남김. 후보가 되기만 하고 막지 않은 행도 쓰이지 않는 행으로 세게 검사를 고침 | 0 |
| 판 2026-12-25.1 | 개업 사건 `hand_op`(`data/source/events`) | 11 | 사업자 규칙이 낼 값과 같은 손 칸(컴파일 오류 `hand_op_same`) | 0 |
| 판 2026-12-25.1 | `en_jawiki.json` | 5 | 규칙 이름과 같거나 공식 표기에 밀려 이름을 바꾸지 않는 위키 표기 행(감사 I100b) | 0 |
| 판 2026-12-25.1 | `archive_fix.json` 읽기 열쇠 | 4 | 읽기를 바꾸지 않는 열쇠(刈谷新, 宮地嶽 2, 諏訪. 감사 I094) | 0 |
| 판 2026-12-25.1 | `hand_tables.json` `JUNCTION_NOT` | 3 | 한 방향 판정이 반대 방향도 막게 되어 겹친 거울 행 | 0 |

## 지우지 않은 것

- `kana.json`·`kana_est.json`의 `line:`·`op:` 열쇠: 열람 전용 노선 이름 읽기에 쓰인다(지우면 실험 빌드가 멈춤).
- `removed.json` 25행, `km_era_period.json`의 km = km_now 6행: 공개 노드 목록·기간 km 행의 꼴이 달라진다.
- 지워 본 실험 빌드에서 값이 바뀐 행(10회차 W6-B: `node_fix.json` 21노드, `old_names.json` 1행, `stop_dates.json` 17행): 손 칸이 다른 출처를 고치고 있었다.
- 공식 영어가 규칙 값과 같은 행, 궤간 기본값 행: 행마다 근거가 달라 근거 기록으로 남긴다(9-2회차 결정 3-7).
