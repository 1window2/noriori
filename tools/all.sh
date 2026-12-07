#!/bin/bash
# 전체 데이터 재생성: 시드 → data/source → 위키 → 컴파일 → 선형 → 컴파일 → 검증 → ID 잠금 → 앱 시뮬·불변식 → 감사·회귀 대조
# 네트워크를 쓰지 않는다. 원천을 새로 받는 일은 data/README.md의 수집 도구로 따로 한다
# data/imports가 없는 깨끗한 체크아웃에서는 생성을 건너뛰고 저장소의 data/source를 컴파일하고 검증한다
set -eo pipefail
cd "$(dirname "$0")/.."
# 보정 파일 열쇠 겹침(뒤 값이 앞 값을 소리 없이 덮음)을 먼저 막는다
python3 -I tools/check_override_keys.py
python3 -I tools/check_names.py
# 스키마 선언(tools/schema.py)에서 만드는 Dart 파일과 DESIGN의 표 목록이 선언과 같은지 본다. 다르면 여기서 멈춘다 (10회차 A06)
python3 -I tools/schema.py --check
# NORIORI_SKIP_GEN=1이면 생성 단계를 건너뛰고 지금 data/source로 컴파일부터 한다. 컴파일 단계에서만 읽는 보정(source_patch·stop_dates·hand_tables 등)만 바꿨을 때 쓴다.
# 생성기가 읽는 보정(이름·읽기·역 삽입 등)을 바꿨으면 생성부터 돌린다
if [ -z "$NORIORI_SKIP_GEN" ] && [ -f data/imports/noritsubushi/lines.json ]; then
  # 생성 도중에는 컴파일 단계 보정 행(data/overrides/source_patch)을 얹지 않는다 (tools/lib.py _patch)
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
  if [ -n "$NORIORI_SKIP_GEN" ]; then echo 'NORIORI_SKIP_GEN: 생성 단계를 건너뛰고 지금 data/source를 컴파일하고 검증합니다'
  else echo 'data/imports가 없어 생성 단계를 건너뜁니다. data/source를 컴파일하고 검증만 합니다'; fi
  # 생성을 돌리지 않으므로 저장소의 data/source가 마지막 생성 결과 그대로인지 지문으로 본다 (tools/gen_stamp.py)
  python3 -I tools/gen_stamp.py --check
fi
python3 -I tools/compile.py | tail -1 | cut -c1-420
if command -v tippecanoe >/dev/null; then
  python3 -I tools/gen_glyphs.py | tail -1
  python3 -I tools/gen_tiles.py | tail -1
else
  echo 'tippecanoe가 없어 rail.pmtiles와 manifest.json을 만들지 않습니다'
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
check verify python3 -I tools/verify.py
check check_geometry python3 -I tools/check_geometry.py
# 공개 ID가 사라지거나 다른 실체로 옮겨 가지 않았는지 (ARCHITECTURE §4.2)
check check_ids python3 -I tools/check_ids.py
# 앱 시뮬 시나리오와 불변식. 위반이 하나라도 있으면 실패다 (ARCHITECTURE §0.1, §4.4)
check appsim python3 -I tools/appsim.py
check invariants python3 -I tools/invariants.py
# 판이 바뀌면 Dart 시험의 기준값도 바뀐다
check core_fixture python3 -I tools/core_fixture.py
# 재설계 전 판(.9)과 비교해 사유 없이 빠진 역·노선·계통·사업자·이름이 없는가 (docs/redesign.md). 기준 파일은 로컬에만 있다
if [ -f data/imports/baseline_v9.json ]; then check entity_diff python3 -I tools/dev/entity_diff.py compare data/imports/baseline_v9.json build/master.sqlite build/names.sqlite; fi
# 설계 규칙 감사와 전수 대조 지적 회귀 대조 (2회차 종합 B5·K34).
# NORIORI_AUDIT_STRICT=1이면 audit_db·audit_ext의 오류(err) 항목이나 회귀 대조의 남은 사례가 하나라도 있을 때 실패다.
export NORIORI_AUDIT_STRICT=${NORIORI_AUDIT_STRICT:-0}
check audit_db python3 -I tools/audit_db.py
# 원자료 대조는 data/imports의 로컬 캐시(위키·N05·노리츠부시·station_database)가 있을 때만 한다
if [ -f data/imports/wiki/station.json ]; then check audit_ext python3 -I tools/audit_ext.py; fi
check regression python3 -I tools/dev/regression/run.py
# 현황 문서(docs/db-status.md)가 이 빌드와 같은지 알린다. 다르면 tools/status.py로 다시 만든다(실패로 세지 않는다: 원천 대조 값은 로컬에만 있다)
python3 -I tools/status.py --check | tail -1
if [ ${#FAILED[@]} -gt 0 ]; then echo "실패한 검사: ${FAILED[*]} (자세한 내용: build/logs/)"; exit 1; fi
