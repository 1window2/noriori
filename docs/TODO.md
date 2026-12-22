# 남은 일

남은 일의 목록은 이 파일 하나에서 찾아 들어갑니다. 결정과 완료 기준은 [DESIGN §17](DESIGN.md#17-결정-기록과-todo), 회차 색인은 [research/README.md](research/README.md), 주제별 결정 경위는 [research/decisions/](research/decisions/)에 있습니다. (2026-12-21 갱신)

## 현황

- **`v1.1.0`** (브랜치 `v1.1.0`, 머지 전, 앱 `1.1.0+13`, 판 `2026-12-22.2`(팩 스키마 6), 기준일 `2026-11-20`): 환승 쌍을 사업자 공식 환승 안내 기준으로 바꿈(같은 이름·역앞 이름 500 m 자동 규칙 폐지, `hub_official.json` 118행·`hub_not.json` 결정 행, 中津·関目 등 잘못 묶인 쌍 제거). 곧 탈 구간 흐린 실선, 환승역·승강장 팝업의 「이 역을 지난 기록」, 한 번에 기록의 경계별 「내려서 환승」 토글(7갈래 판정, 기본 켜짐·「직통 가능」 표시)·같은 노선 계통 합치기·편집 이웃 짝·구조상 비정차 끝 해석 규칙, 목록 묶음 괄호(`journey_id`·`journey_seq`, user 스키마 4·백업 3, 옛 기록 채움), 기록 기본 날짜 04:00 경계. 설계는 [research/v1.1.0-design.md](research/v1.1.0-design.md).
- **`v1.0.4`** 출시 (#25, 앱 `1.0.4+12`, 판 `2026-12-21`, 기준일 `2026-11-20`): 기록 수정에서 출발·도착 역 바꾸기와 ⇄ 맞바꾸기(기록 화면에도), 직통 운행 계통 다시 고르기, 기록 나누기(경로 위 아무 역에서 여러 조각으로), 예정 기록(1년 앞까지, 지도 점선 층·예정 승차권, 분모 밖, 탑승일 0시 JST부터 탄 것으로·지난 예정은 유지·수정·삭제를 물음), 주변국 땅 대비 조정, 영어 AltStore·SideStore 소스(설명·스크린샷 5장·판마다 노트, `tools/altstore_source.py`). 데이터는 옛 노선·역 조사 Wave 1~3으로 남은 지적 45행 닫힘(지운 46행, 묶음 행 1 더함)·37행 `db_now` 좁힘, 선형은 현행 칸 RailCL 9,978→9,983(현행 10,029칸 중 99.5%), N05 선형 105.4 km를 RailCL·N02·OSM으로 바꿈. 공개 ID는 `ids.lock` 규칙대로. 머지 전 코드 정리로 core/store/app 대형 파일 분리(`display_lines.dart`, `record_summaries.dart`, `import_duplicates.dart`, `settings_providers.dart`, `record_session_types.dart`, `session_text.dart`/`session_line_tiles.dart`, `map_layer_ids.dart`/`map_filters.dart`, `edit_route_rules.dart`)·`line_stitch` 캐시 키 수정·CMP 허용치 축소·`tools/common.py` 공통화까지 반영.
- **`v1.0.1`~`v1.0.3`** 출시 (#22~#24): SideStore 재실행 가드·오류 화면(1.0.1), 환승역 점·연결선 고침과 14회차 UI 다듬기(1.0.2, 판 `2026-12-19`), 기록 목록 검색·필터·정렬·휴지통, 환승역 JR·JR 외 방문 토글, 새 아이콘, 주변국 땅·이동 범위(1.0.3, 판 `2026-12-20`).
- **`v1.0.0`** 정식 출시 (13회차 #20·핫픽스 #21, 판 `2026-12-18`).
- **13회차** 완료 (`audit13`): iOS 시뮬레이터·Android 에뮬레이터 전수 시험, 환승역 탭 우선순위·3단 라벨 배치(원 자리 차단 + `symbol-sort-key` + 4방향 앵커)·팝업 헤더/접근성, 폐선 승차권 역대 기준·닫기·자동 닫힘, 남은 구간 `normal` 분모 정합성·지연 분리, 통계 연도 기준 일관성(`yearRiddenNodes`)·숨은 탭 재빌드 방지(`ActiveTabBuilder`), 스낵바–FAB 비겹침, 기록 수정 AppBar 저장·키보드 UX, 검색 쿼리 통합·한국어 어두 청음/탁음 검색(Android profile 36~45 ms 달성), 시작 언어 미러·초기 깜빡임 제거, `NoWidowText` 접근성 정비. 「선로망 변환 격리 이동」은 실측 결과(<0.5 s, 최대 단일 작업 <130 ms) 불필요로 종결.
- **13회차 핫픽스** (판 `2026-12-18`, `min_app_build` 8, 앱 `1.0.0+8`): 환승역 노선 단위 폐선 판정, 폐선 섞인 환승역 155곳의 두 벌 통합 노드(`sc`)·연결선을 선로 위로, 서지 않는 노선의 유령 승강장 13행 제거. 공개 ID 변경 없음.
- **2차 동결(완전 동결) 달성** (2026-12-17, `audit12` 머지 `28b6ad5c`(#16)·핫픽스 `d3bf8814`(#19), 판 `2026-12-16`, 기준일 `2026-11-20`, 현행 분모 27,319.7 km): 폐선·옛 구간·옛 역까지 독립 전수 감사 2회 연속 0건 PASS(시드 `2026121721`·`2026121722`), 회귀 3,236사례 남음 0, 기계 감사 오류 0. 시드 동결·`data/ids.lock` 잠금·`id_redirect`(팩 schema 5)·판 사이 재해석 시험까지 끝남. 기록은 [research/audit12-plan.md](research/audit12-plan.md).
- **12회차** 완료 (Track 1~4): 현행 선형 잔여 마감, 옛 구간 원자료 대조·폐선 선형·2차 동결, 앱 기능(CSV 중복 후보·수동 맞춤·일괄 하차, S9 시작 복구 내보내기, P1 서명 팩 온라인 갱신), 보안 마감(`SECURITY.md`·Dependabot·S12 공개 키 지문·S10). 영구 감사 `K240`~`K250`·`X43c`·`K11h`, 선형 감사 `tile_turn`·`tile_needle`·`ratio_old`·`interp`, 미해결 목록 검사 `tools/check_open.py`가 더해짐.
- **1차 동결(현행)** 은 11회차에 달성(판 `2026-12-04.29`~`.30`, `v0.1.0`): [research/audit11-plan.md](research/audit11-plan.md).

## 데이터

- **남은 지적**: [audit9-open.csv](research/audit9-open.csv) 894행(현행 65·옛 829, 그 가운데 「Q 여러 해 범위」 403: 현행 29·옛 374). 공개 자료로 풀지 못해 범위·추정으로 둔 사실이며 동결을 막지 않는다. 영구 검사 `tools/check_open.py`(빌드 단계 `open_list`)가 미등재·없는 ID·풀린 낡은 행을 막는다.
- (선택) 「Q 여러 해 범위」 잔여 조사: 근거가 나오면 하루로 좁히고 행을 지운다. README의 Help wanted로 외부 제보를 받는다.
- 동결 뒤 데이터를 고치면 `ids.lock`·redirect 규칙(data/README.md 「시드 동결과 ID 잠금」)과 판 올리기를 지킨다.

## 앱 (출시 뒤 마이너 업데이트, `1.0.x`)

- 실기기 최종 확인: 에뮬레이터 환경 한계로 실측하지 못한 항목(실기기 콜드 스타트·네이티브 지도 60fps·VoiceOver/TalkBack 비활성 역 두 번 탭 안내). 고칠 것이 나오면 `1.0.x`로 낸다.
- P1 팩 내려받기를 실제 공개 릴리스로 받아 보는 시험 1회(`releases/latest/download/manifest.json`).
- 후속 구조 리팩터링(Tier 2): `SaveOutcome`/`DraftOutcome` 통합, `RecordEditScreen` 계산의 Notifier 이동, `DisplayRules` 본체 분할·가변 상태 정리, 연결·방향 문자열 enum화, `tools/` 판 관문 공용화(`dround`/`hira` 정리 — 다음 데이터 판과 함께).

## 보안 (사용자만 정할 수 있는 것)

- GitHub Private Vulnerability Reporting 활성화 완료(12회차). Dependabot의 pub 워크스페이스 갱신이 실제로 PR을 내는지 확인.
- 서명 열쇠 보관(S01): 암호화된 디스크 이미지로 옮길지. 사용자 결정 「미룸」(2026-12-04). 옮기면 서명 스크립트 경로와 ARCHITECTURE §4.5를 고친다.
- 옛 커밋 하나(0026ef9b)에 남은 로컬 볼륨 이름(S03): 재작성하면 모든 커밋 해시와 태그가 바뀐다(권고: 하지 않음).
- CI가 쓰는 액션은 커밋 해시로 고정했다. 판을 올릴 때는 해시와 주석의 판을 함께 바꾼다.

## 공개 판마다

- 출시 직전에 연구 원자료의 중복·잘못된 자료를 정리한다(서로 대립하는 「중간」 이상 근거는 참고로 남겨도 됨).
- 공개 판(태그)마다 `Release` 워크플로가 정식 서명 APK·매니페스트 서명(`manifest.json.sig`)까지 올린다(GitHub Environment `release` 비밀값, 2026-12-21). 실행 로그에 서명 건너뜀 알림이 있으면 그때만 `tools/release_pack.sh <태그> --upload`(매니페스트)와 `--into-app`(정식 APK)으로 로컬에서 만들어 같은 릴리스에 올린다(ARCHITECTURE §4.4·§4.5). 저장소는 공개라 모든 커밋이 CI를 돈다.
- 데이터를 고친 판은 `edition`을 올리고 `ids.lock`·redirect 규칙을 지킨다(위 「데이터」).
- 동결 뒤에만 꺼내는 UI 아이디어(지도의 도로 레이어 겹치기 등).
