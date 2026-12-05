#!/bin/bash
# 로컬 CI: 지금 커밋(HEAD)을 깨끗한 폴더에 꺼내 GitHub 워크플로(.github/workflows/data.yml + flutter.yml)와 같은 단계를 돌린다.
# 올리기 전에 CI가 볼 것을 이 기기에서 먼저 본다. 커밋하지 않은 변경과 추적하지 않는 파일(data/imports 등)은 들어가지 않으므로
# 생성 단계는 CI처럼 건너뛰고 저장소의 data/source를 컴파일한다(생성물 지문 대조는 tools/gen_stamp.py).
#   bash tools/ci_local.sh [작업 폴더]     작업 폴더를 안 주면 임시 폴더를 새로 만든다. 단계별 출력은 <작업 폴더>/logs/<단계>.log
#   NORIORI_CI_ONLY="identity pii"        적은 단계만 돈다(도구를 고칠 때). 부분 실행은 통과로 세지 않고 끝 줄이 「CI 부분 실행」이다
# 단계마다 「STEP <이름> ok」를 찍고, 끝에 돈 단계 수를 세어 「CI PASS (N단계)」를 찍는다. 단계 수가 아래 STEPS와 다르면 통과가 아니다
# (단계 하나가 조용히 빠진 채 PASS가 찍히지 않게: 끝 줄만 믿지 않는다). 커밋 신원과 개인 정보 무늬는 data.yml에 적힌 것을 그대로 읽어 쓴다
set -o pipefail
STEPS=12
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
W="${1:-$(mktemp -d "${TMPDIR:-/tmp}/noriori-ci.XXXXXX")}"
mkdir -p "$W/logs"; rm -rf "$W/repo"
sha=$(git -C "$ROOT" rev-parse HEAD) || exit 1
if [ -n "$(git -C "$ROOT" status --porcelain --untracked-files=no)" ]; then echo "알림: 커밋하지 않은 변경이 있습니다. 로컬 CI는 커밋 ${sha:0:8}만 봅니다"; fi
git clone -q --no-checkout "$ROOT" "$W/repo" && git -C "$W/repo" checkout -q --detach "$sha" || exit 1
cd "$W/repo" || exit 1
echo "로컬 CI: 커밋 ${sha:0:8}, 작업 폴더 $W"
N=0; T0=$(date +%s)
# step <이름> <명령…>: 출력은 logs/<이름>.log에. 실패하면 끝 줄들을 보이고 멈춘다
step() {
  local name="$1"; shift; local t=$(date +%s)
  if [ -n "$NORIORI_CI_ONLY" ] && ! echo " $NORIORI_CI_ONLY " | grep -q " $name "; then echo "STEP $name 건너뜀"; return 0; fi
  if "$@" > "$W/logs/$name.log" 2>&1; then N=$((N+1)); echo "STEP $name ok ($(( $(date +%s)-t ))초)"
  else echo "STEP $name FAIL"; tail -15 "$W/logs/$name.log" | cut -c1-400; leftovers; echo "CI FAIL ($name, 통과한 단계 $N/$STEPS, 로그 $W/logs/$name.log)"; exit 1; fi
}
# 이 작업 폴더에서 뜬 채 남은 프로세스(시험 러너·분석 서버)를 찾아 끝낸다
leftovers() {
  local p; p=$(pgrep -f "$W/repo" 2>/dev/null | grep -vx "$$" || true)
  if [ -n "$p" ]; then echo "남은 프로세스를 끝냄: $(echo "$p" | tr '\n' ' ')"; echo "$p" | xargs kill 2>/dev/null || true; fi
}
WF=.github/workflows/data.yml
# 1. 커밋 신원: data.yml이 받는 가명 주소 하나만. 웹 squash 병합 커밋(커미터 noreply@github.com)은 뺀다
identity() {
  local ok; ok=$(grep -oE "grep -vx '[^']+'" "$WF" | head -1 | sed "s/^grep -vx '//;s/'\$//")
  [ -n "$ok" ] || { echo "data.yml에서 받는 커밋 신원을 못 읽음"; return 1; }
  local bad; bad=$(git log --all --no-merges --format='%ae %ce' | awk '$2!="noreply@github.com"{print $1; print $2}' | sort -u | grep -vxF "$ok" || true)
  [ -z "$bad" ] || { echo "가명이 아닌 커밋 신원: $(echo "$bad" | wc -l)개"; return 1; }
}
# 2. 개인 정보: 개인 경로·비밀 키·개인 메일 주소가 저장소와 커밋 글에 없는가 (무늬는 data.yml의 것)
pii() {
  local pattern; pattern=$(sed -n "s/^ *pattern='\\(.*\\)'\$/\\1/p" "$WF" | head -1)
  [ -n "$pattern" ] || { echo "data.yml에서 개인 정보 무늬를 못 읽음"; return 1; }
  if git grep -nIE "$pattern" -- . ':!.github/workflows'; then return 1; fi
  if git log --all --no-merges --format=%B | grep -cE "$pattern"; then echo "커밋 글에 개인 정보 무늬"; return 1; fi
}
artifacts() { test -f build/core_fixture.json && test -f build/master.sqlite && test -f build/names.sqlite && test -f build/rail.pmtiles && test -f apps/noriori/assets/pack/manifest.json && test -f apps/noriori/assets/pack/master.sqlite; }
gen() {
  flutter pub get --enforce-lockfile || return 1
  (cd packages/noriori_store && dart run build_runner build --delete-conflicting-outputs) || return 1
  (cd apps/noriori && dart run slang) || return 1
  # 생성 코드가 커밋된 것과 같은가. slang의 생성 시각 줄은 뺀다
  test -z "$(git ls-files --others --exclude-standard -- '*.g.dart')" && git diff --exit-code -I '^/// Built on ' -- '*.g.dart'
}
step identity identity
step pii pii
step boundaries python3 -I tools/check_boundaries.py
# 변이 규칙의 원본 문자열이 지금 Dart 코드와 맞는가(변이 시험 본 실행은 오래 걸려 따로 돌린다: python3 -I tools/mutate_dart.py)
step mutate_check python3 -I tools/mutate_dart.py --check
step all env NORIORI_AUDIT_STRICT=1 bash tools/all.sh
step pack bash tools/sync_pack.sh
step artifacts artifacts
step gen gen
step analyze flutter analyze
step core bash -c 'cd packages/noriori_core && dart test'
step store bash -c 'cd packages/noriori_store && dart test'
step app bash -c 'cd apps/noriori && flutter test'
leftovers
if [ -n "$NORIORI_CI_ONLY" ]; then echo "CI 부분 실행 (통과한 단계 $N/$STEPS, 통과로 세지 않음)"; exit 2; fi
if [ "$N" -ne "$STEPS" ]; then echo "CI FAIL (돈 단계 $N, 있어야 할 단계 $STEPS)"; exit 1; fi
echo "CI PASS (${N}단계, $(( $(date +%s)-T0 ))초, 커밋 ${sha:0:8})"
