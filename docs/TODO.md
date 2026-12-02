# 남은 일

남은 일의 목록은 이 파일 하나에서 찾아 들어갑니다. 결정과 완료 기준은 [DESIGN §17](DESIGN.md#17-결정-기록과-todo), 회차별 남은 일은 아래 연구 문서에 있습니다. 2026-11-07까지 이 파일에 있던 목록은 `docs/research/recount-2026-11-11.md`의 실측으로 대체되었고 git 기록에 남아 있습니다.

## 데이터

- **남은 지적**: [audit8-open.csv](research/audit8-open.csv)(1~8회차를 모은 목록 하나). 정리는 [audit8-wrapup-2026-11-30.md](research/audit8-wrapup-2026-11-30.md)에 있고, 그 앞 회차 문서는 기록입니다.
- **근거 부족**: 공개 자료로 풀지 못한 사실은 README의 Help wanted에 모읍니다.
- **나무위키 본수집**: 현행 역부터 실제 문서 제목 확인, 읽기 충돌 5건은 사람 확인 (DESIGN §9.2).
- **생성기 정리**: 재생성으로 원본에 생긴 보정 행(`data/overrides/source_patch`, `events_fix.json`)을 지운다. 보정 행의 `why`가 「재생성으로 원본에 생기면 지움」이라고 적은 행이 대상이다(6회차: 원본과 출처까지 같아진 km 한 행을 지움, 위키 판 번호를 가진 행은 출처를 위해 남김).
- **동결**: DESIGN §17 「동결」.

## 앱

- Android 에뮬레이터 smoke 시험(`apps/noriori/integration_test/app_smoke_test.dart`), 실기기 성능 실측(DESIGN §12).
- 환승역 지도: 실기기에서 줌·크기 확인 (DESIGN §7.5).
- 1.0.0 동결 때: 판 사이 기록·ID 보존 시험, redirect 표 (DESIGN §2.10).
- CSV 가져오기: 수동 선택 화면, 중복 후보 표시, 일괄로 승하차로 바꾸기 (DESIGN §10.2).
- manifest의 최소 앱 버전 (DESIGN §13).

## 공개 판

- 저장소는 공개다(2026-11-26). 모든 커밋이 CI를 돈다.
- 공개 판(태그)을 낼 때 데이터 팩 매니페스트 서명은 `tools/release_pack.sh <태그> --upload`(ARCHITECTURE §4.4·§4.5).
