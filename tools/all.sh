#!/bin/bash
# 데이터 빌드: data/source → 컴파일 → 타일 → 검증 → ID 잠금 → 앱 시뮬·불변식 → 감사·회귀 대조
# 네트워크를 쓰지 않는다. 원천을 새로 받는 일은 data/README.md의 수집 도구로 따로 한다
# 시드 동결 (ARCHITECTURE §4.1·§4.2): data/source와 data/ids.lock이 원본이다. 기본은 생성 단계를 건너뛰고 저장소의 data/source를 그대로 컴파일하고 검증한다.
# 시드를 통째로 다시 만들 때만 NORIORI_SEED_FORCE=1 (data/imports 필요, 동결 때 흡수한 손 보정 행이 사라지므로 git diff로 확인).
# 생성기가 보는 차이만 알고 싶으면 python3 -I tools/gen_source.py (→ data/candidates/seed_diff.json, data/source는 그대로)
set -eo pipefail
cd "$(dirname "$0")/.."
# 보정 파일 열쇠 겹침(뒤 값이 앞 값을 소리 없이 덮음)을 먼저 막는다
python3 -I tools/check_override_keys.py
python3 -I tools/check_names.py
# 노선 기호 그림: 없는 파일, 모르는 이름, 운영사 파일의 해시, 벡터 묶음·만든이 표기가 원본과 같은가 (docs/research/v1.1.0-line-emblems.md)
python3 -I tools/emblems.py --check
python3 -I tools/test_emblems.py 2>&1 | tail -1
# 스키마 선언(tools/schema.py)에서 만드는 Dart 파일과 DESIGN의 표 목록이 선언과 같은지 본다. 다르면 여기서 멈춘다 (10회차 A06)
python3 -I tools/schema.py --check
if [ "$NORIORI_SEED_FORCE" = 1 ] && [ -z "$NORIORI_SKIP_GEN" ]; then
  [ -f data/imports/noritsubushi/lines.json ] || { echo 'NORIORI_SEED_FORCE=1: data/imports가 없어 시드를 다시 만들 수 없습니다'; exit 1; }
  echo 'NORIORI_SEED_FORCE=1: 시드를 data/imports에서 다시 만들어 data/source를 덮어씁니다(동결 해제)'
  export NORIORI_GEN=1
  # 이 빌드가 생성을 돌렸다는 표시. audit_db가 생성기의 읽기 기록(data/candidates/override_read_*.json)을 이 빌드 것으로 믿고 읽는다 (K226)
  export NORIORI_GEN_RAN=1
  # 원자료 스냅샷이 잠금(data/sources.lock)과 같은지 생성 앞에서 본다. 바뀌었거나 사라졌거나 새로 생긴 파일이 있으면 멈춘다.
  # 일부러 새로 받은 것이면 python3 -I tools/lock_sources.py로 잠금을 먼저 고쳐 적는다 (10회차 S11)
  python3 -I tools/lock_sources.py --check
  python3 -I tools/n02_stations.py
  python3 -I tools/gen_renames.py
  python3 -I tools/gen_old.py | cut -c1-200
  python3 -I tools/gen_n05.py | cut -c1-300
  python3 -I tools/gen_source.py all | tail -2 | cut -c1-240
  python3 -I tools/gen_wiki.py | tail -2 | cut -c1-240
  # gen_source ↔ gen_wiki는 서로의 결과(data/candidates/wiki_years.json)를 읽어 2번 돌리면 수렴한다고 본다. 2번째 gen_source가 읽은 값과 2번째 gen_wiki가 다시 낸 값이
  # 다르면 수렴하지 않은 것이라 끝에서 실패로 센다 (9회차 B2-11)
  _wy1=$(shasum -a 256 data/candidates/wiki_years.json 2>/dev/null | cut -d' ' -f1)
  python3 -I tools/gen_source.py all | tail -2 | cut -c1-240
  python3 -I tools/gen_wiki.py | tail -1 | cut -c1-240
  _wy2=$(shasum -a 256 data/candidates/wiki_years.json 2>/dev/null | cut -d' ' -f1)
  if [ "$_wy1" != "$_wy2" ]; then GEN_NOT_CONVERGED=1; echo '[실패] 생성 반복이 수렴하지 않았습니다: 2번째 gen_wiki의 wiki_years.json이 2번째 gen_source가 읽은 것과 다릅니다'; fi
  python3 -I tools/gen_extra.py | cut -c1-300
  # 오버라이드가 번호로 가리키는 edge를 새 번호로 옮긴다. 새 ID 모드에서도 표에 있는 노드는 공개 ID라 그대로 옮긴다(새 노드가 끼어 키가 사라진 edge는 멈춰 알린다) (10회차 F1)
  python3 -I tools/remap_edges.py
  python3 -I tools/lock_sources.py
  # 선형은 구간의 현행 여부와 폐지 연도가 필요해 한 번 컴파일한 뒤에 찾는다
  python3 -I tools/compile.py >/dev/null
  # gen_source가 data/source를 비우므로 영어 이름은 여기서 다시 만든다
  python3 -I tools/gen_en_names.py | tail -1 | cut -c1-200
  python3 -I tools/gen_geometry.py | tail -1 | cut -c1-400
  # 무엇으로 data/source를 만들었는지 적는다. 생성 없이 도는 빌드(CI·NORIORI_SKIP_GEN)가 아래에서 대조한다 (10회차 A03)
  python3 -I tools/gen_stamp.py --write
  unset NORIORI_GEN
else
  echo '시드 동결: 생성 단계를 건너뛰고 저장소의 data/source를 컴파일하고 검증합니다'
  # 동결 판이면 흡수한 보정 층(source_patch·events_fix)이 되살아나지 않았는지, 동결 전 판이면 data/source가 마지막 생성 결과 그대로인지 본다 (tools/gen_stamp.py)
  python3 -I tools/gen_stamp.py --check
fi
python3 -I tools/compile.py | tail -1 | cut -c1-420
# 타일을 못 만들면 rail.pmtiles와 manifest.json이 옛 판 그대로 남아 뒤 단계가 낡은 팩을 본다. 일부러 건너뛸 때만 NORIORI_SKIP_TILES=1
if [ "$NORIORI_SKIP_TILES" = 1 ]; then
  echo 'NORIORI_SKIP_TILES=1: rail.pmtiles와 manifest.json을 다시 만들지 않습니다'
elif command -v tippecanoe >/dev/null; then
  python3 -I tools/gen_glyphs.py | tail -1
  python3 -I tools/gen_tiles.py | tail -1
else
  echo '[실패] tippecanoe가 없어 rail.pmtiles와 manifest.json을 만들 수 없습니다. 타일 없이 데이터만 볼 때는 NORIORI_SKIP_TILES=1을 줍니다'; exit 1
fi
# 검사 단계는 하나가 실패해도 끝까지 돌려 실패를 한 번에 모은다. 단계마다 전체 출력은 build/logs/<단계>.log에 남기고 화면에는 끝 줄만 보인다.
# 빌드를 고칠 때마다 첫 실패 하나씩만 드러나 전체 빌드를 거듭하지 않게 한다 (5회차 2026-11-24)
mkdir -p build/logs
FAILED=()
if [ -n "$GEN_NOT_CONVERGED" ]; then FAILED+=("gen_converge"); fi
check() {
  local name="$1"; shift
  if "$@" > "build/logs/$name.log" 2>&1; then tail -1 "build/logs/$name.log" | cut -c1-300
  else echo "[실패] $name: $(tail -1 "build/logs/$name.log" | cut -c1-300)"; FAILED+=("$name"); fi
}
# 커밋 신원·개인 정보·판 번호 관문이 정말 걸리는가
check test_checks python3 -I tools/test_checks.py
# 도구가 함께 쓰는 함수가 틀린 입력을 말없이 지나치지 않는가
check test_tools python3 -I tools/test_tools.py
# 타일을 만든 빌드에서 타일이 없으면 아래 두 시험은 건너뛰지 않고 실패한다. 일부러 타일 없이 돌 때(NORIORI_SKIP_TILES=1)만 건너뛴다
if [ "$NORIORI_SKIP_TILES" != 1 ]; then export NORIORI_REQUIRE_TILES=1; fi
# 지도 스타일의 층이 타일에 없는 속성을 읽지 않는가. 방금 만든 타일의 층·속성 목록과 맞춰 본다
check test_map_style python3 -I tools/test_map_style.py
# 환승역의 노선별 역 점(linestop)이 칸 끝마다 하나씩 z8~z14에 모두 있고, 제 선에서 1 m 안이며, OSM 칸의 점이 rail.pmtiles에 없는가
check test_linestop python3 -I tools/test_linestop.py
# N05의 해 999(모름)를 숫자로 견주어 역을 흘리지 않는가. 원본 없이 돌아 CI에서도 본다
check test_n05_years python3 -I tools/test_n05_years.py
# 선 끝 다듬기가 접속점을 끊지 않고, 분리 승강장 규칙이 이어지는 종점을 건드리지 않는가
check test_line_ends python3 -I tools/test_line_ends.py
# 전국 선형 규칙(남의 선로·가지·역 점·덧선·곁가지·이음 단·옛 틈·점 겹침·차례)이 지어낸 선에서 걸릴 것만 거는가
check test_line_audit python3 -I tools/test_line_audit.py
# 노면전차·환승역 규칙(tools/interchange_rules.py)을 지어낸 도시로 본다
check test_interchange_rules python3 -I tools/test_interchange_rules.py
# 역 묶음·환승·역 점 규칙(tools/station_rules.py)도 같다
check test_station_rules python3 -I tools/test_station_rules.py
check verify python3 -I tools/verify.py
check check_geometry python3 -I tools/check_geometry.py
# 공개 ID가 사라지거나 다른 실체로 옮겨 가지 않았는지: data/ids.lock 대조(삭제·재사용·지문·redirect·이름 규칙) (ARCHITECTURE §4.2, §7.3 #1)
check check_ids python3 -I tools/check_ids.py
check test_check_ids python3 -I tools/test_check_ids.py
# 계통 이름의 양 끝을 만드는 도구가 돌고, 정의에 적힌 이름이 그 셈과 같은가(견주기만 함)
check service_ends python3 -I tools/service_ends.py
# 노선 색 규칙(docs/rules/line-colour.md)의 단계마다 지어낸 노선으로 본다
check test_color_rule python3 -I tools/test_color_rule.py
# 운행 계통 감사(tools/audit_services.py)가 정말 걸리는지: 완성 DB의 사본을 규칙마다 하나씩 망가뜨려 본다
check test_audit_services python3 -I tools/test_audit_services.py
# 역 번호 감사(tools/audit_station_number.py)도 같다
check test_audit_station_number python3 -I tools/test_audit_station_number.py
# 표 사이의 기간 감사(tools/audit_time.py)도 같고, 컴파일러의 조회 차례·스키마 키의 NULL·감사의 except도 본다
check test_audit_time python3 -I tools/test_audit_time.py
# 이름 있는 열차·직통 띠 감사(tools/audit_named_trains.py)도 같다
check test_audit_named_trains python3 -I tools/test_audit_named_trains.py
# AltStore·SideStore 소스(영어 노트·태그 고정 그림 주소·PNG 크기·Info.plist 권한)가 두 앱의 형식에 맞는가
check test_altstore_source python3 -I tools/test_altstore_source.py
# 앱 시뮬 시나리오와 불변식. 위반이 하나라도 있으면 실패다 (ARCHITECTURE §0.1, §4.4)
check appsim python3 -I tools/appsim.py
check invariants python3 -I tools/invariants.py
# 판이 바뀌면 Dart 시험의 기준값도 바뀐다
check core_fixture python3 -I tools/core_fixture.py
# 재설계 전 판(.9)과 비교해 사유 없이 빠진 역·노선·계통·사업자·이름이 없는가 (DESIGN §17 「DB 재설계」). 기준 파일은 로컬에만 있다
if [ -f data/imports/baseline_v9.json ]; then check entity_diff python3 -I tools/dev/entity_diff.py compare data/imports/baseline_v9.json build/master.sqlite build/names.sqlite; fi
# 설계 규칙 감사와 전수 대조 지적 회귀 대조 (2회차 종합 B5·K34).
# NORIORI_AUDIT_STRICT=1이면 audit_db·audit_ext의 오류(err) 항목이나 회귀 대조의 남은 사례가 하나라도 있을 때 실패다.
export NORIORI_AUDIT_STRICT=${NORIORI_AUDIT_STRICT:-0}
check audit_db python3 -I tools/audit_db.py
# 원자료 대조는 data/imports의 로컬 캐시(위키·N05·노리츠부시·station_database)가 있을 때만 한다
if [ -f data/imports/wiki/station.json ]; then check audit_ext python3 -I tools/audit_ext.py; fi
check regression python3 -I tools/dev/regression/run.py
# 미해결 목록(docs/research/audit9-open.csv) 대조: 1950년 뒤 여러 해 범위가 모두 목록에 있는가, 목록의 ID가 DB에 있는가, 풀린 낡은 행이 없는가,
# 사람이 뺀 옛 이름(old_names_fix null)이 DB에 되살아나지 않았는가 (12회차 2차 동결 독립 점검 1회차 FINDING #1·#2·#4). 빠진 개체는 --write로 Q 행을 더한다
check open_list python3 -I tools/check_open.py
# 현황 문서(docs/db-status.md)가 이 빌드와 같은지 알린다. 다르면 tools/status.py로 다시 만든다(실패로 세지 않는다: 원천 대조 값은 로컬에만 있다)
python3 -I tools/status.py --check | tail -1
if [ ${#FAILED[@]} -gt 0 ]; then echo "실패한 검사: ${FAILED[*]} (자세한 내용: build/logs/)"; exit 1; fi
