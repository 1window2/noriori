# 보정 행과 근거 기록

규칙 문장: DESIGN §2.10(`data/overrides` 흡수), `data/README.md`.

| 항목 | 지금 결정 | 결정 | 처음 | 근거 |
|---|---|---|---|---|
| 근거 칸 | 보정 행은 행마다 근거 칸을 가진 1차 기록. 근거 없는 새 행은 빌드 첫 단계에서 멈춤(근거를 되찾지 못한 321행은 기준 목록) | 2026-12-04 | 9회차 | 근거 1,829행 되찾음. 조사 과정은 [../evidence-2026-11/README.md](../evidence-2026-11/README.md) |
| 손 행과 생성 표 | 손 행이 생성 표를 이김. 결과를 바꾸지 않는 보정 행은 뺌 | 2026-12-02 | 8회차 규칙 전수 점검 | [../audit8-removed-override-rows-2026-12-02.json](../audit8-removed-override-rows-2026-12-02.json) |
| 사례 행의 규칙화 | 같은 꼴로 쌓인 사례 행은 규칙으로 바꿈: 계통 읽기(D1), 개업 사업자(D2), 불통 기간 표(D3), 노선 표시 이름 머리(D4) | 2026-12-04 | 9회차 | [../audit9-override-rules-design.md](../audit9-override-rules-design.md), 접은 행 [../audit9-folded-override-rows-2026-12-04.json](../audit9-folded-override-rows-2026-12-04.json) |
| 다시 쌓이지 않게 | 규칙 값과 같은 행, 읽히지 않는 열쇠, 값을 바꾸지 않는 고침, 겹치거나 30일이 안 되는 불통 기간, 수명 밖 기간, 원본과 같은 원본 보정이 들어오면 엄격 빌드가 멈춤(예외 목록 없음) | 2026-12-04 | 9회차 | — |
| 경고 기준선 | audit_db 경고 항목별 건수를 `tools/dev/audit_warn_baseline.json`에 두고 늘면 엄격 빌드가 멈춤 | 2026-12-04 | 9-2회차(결정 3-10) | — |
| 손 표에 남기는 것 | 공식 영어가 규칙 값과 같은 행, 궤간 기본값 행은 줄이지 않음(행마다 근거가 달라 「행마다 근거」를 잃음) | 2026-12-04 | 9-2회차(결정 3-7) | 대신함: 9회차 권고 「궤간 기본값 661행은 규칙으로」 |
| 옮긴 근거 | 읽기 행이 없는 근거 행은 [../kana-evidence-archive.json](../kana-evidence-archive.json), 곁 파일로 못 옮긴 근거는 [../override-evidence-archive.json](../override-evidence-archive.json), 규칙상 정상으로 닫은 회귀 사례는 [../regression-cases-archive.json](../regression-cases-archive.json) | 2026-12-04 | 9회차 | 도구가 읽거나 쓰는 파일(이름 고정) |
| 지운 보정 행 | 묶음마다 규칙 한 줄·커밋·건수만 색인에 두고 원문은 git 기록으로 | 2026-12-08 | 10-2회차 | [../removed-override-rows.md](../removed-override-rows.md) |
| 생성기 정리 | 재생성으로 원본에 생긴 보정 행은 지움(행의 why가 「재생성으로 원본에 생기면 지움」인 것). 위키 판 번호를 가진 행은 출처를 위해 남김 | 2026-11-28 | 6회차 | [docs/TODO.md](../../TODO.md) |
| 저장소 정리 | 중복·낡은 파일은 지우고, 파일·줄끼리 어긋나면 논리적으로 더 타당한 최신 결정만 남김. 회차 기록도 항목마다 가장 근거가 센 사항과 최신 결정만 둠. 원본은 git 기록과 연구 원자료에 있음. 연구 원자료 자체는 출시 직전에 정리 | 2026-12-07 | 10-2회차 | 이 폴더와 [../README.md](../README.md). 대신함: 「연구 원자료는 docs/research에도 영구 보관」 |
