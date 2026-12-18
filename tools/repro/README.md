# 재현 도구

독립 재검토(2026-11-02)에서 쓴 스크립트 가운데 지금 스키마에서도 도는 것만 남겼습니다. 판 사이 재해석 시험(ARCHITECTURE §7.3 동결 점검표 3번)은 12회차에 `packages/noriori_store/test/cross_edition_test.dart`로 만들어졌고, 이 도구는 변조 판을 손으로 만들어 볼 때 씁니다. 빌드의 관문은 `tools/appsim.py`와 Dart 시험(core·store·app)입니다. 프로젝트를 쓰지 않고 지정한 임시 폴더에만 만듭니다.

- `mkpacks.py`: `build/master.sqlite`를 복사해 변조 판을 만듭니다(표 열을 이름으로 복사).

그때의 계통 길이·역 번호를 그대로 써서 지금 판에서 돌지 않던 `r6_packs.py`(합성 기록 비교), `roundtrip.py`·`roundtrip_service.py`(저장 → 원본 → 재펼침 왕복), `store_sim.py`(저장 시뮬)는 2026-12-08에 지웠습니다. git 기록(10회차 머지 ff5c649f까지)에 있습니다.
