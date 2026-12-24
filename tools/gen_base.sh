#!/bin/bash
# N03 행정구역에서 앱에 넣는 기본 배경을 만든다. 원본이 새 판일 때만 돌린다.
# 쓰는 법: gen_base.sh <N03 prefecture.geojson> <mapshaper-xl 경로> [간격 m]
# 결과 data/base/land.geojson, border.geojson, pref.geojson, outside.geojson, foreign.geojson은 그대로 두고 gen_tiles가 타일로 묶는다
set -eo pipefail
cd "$(dirname "$0")/.."
src=$1
ms=$2
interval=${3:-30}
"$ms" 8gb "$src" -dissolve N03_001 -simplify "interval=$interval" keep-shapes -clean \
  -o data/base/.prefs.topo.json format=topojson
"$ms" 8gb data/base/.prefs.topo.json -dissolve \
  -o data/base/land.geojson format=geojson geojson-type=FeatureCollection precision=0.00001
"$ms" 8gb data/base/.prefs.topo.json -innerlines \
  -o data/base/border.geojson format=geojson geojson-type=FeatureCollection precision=0.00001
rm data/base/.prefs.topo.json
# 히트맵용 면. 멀리서만 보이므로 훨씬 거칠게 줄인다
"$ms" 8gb "$src" -dissolve N03_001 copy-fields=N03_007 -simplify interval=500 keep-shapes -clean \
  -each 'pref=parseInt(N03_007.slice(0,2),10);delete N03_001;delete N03_007' \
  -o data/base/pref.geojson format=geojson geojson-type=FeatureCollection precision=0.0001
# 일본의 실효 지배 밖인 北方領土·竹島를 뺀다 (tools/base_exclude.py)
python3 -I tools/base_exclude.py
# 일반 지도(도로·건물)의 가림막. land.geojson이 바뀌면 다시 만든다 (tools/gen_base_outside.py)
python3 -I tools/gen_base_outside.py
# 주변국 땅(Natural Earth와 뺀 섬). land·outside가 바뀌면 다시 만든다 (tools/gen_base_foreign.py)
python3 -I tools/gen_base_foreign.py "$ms"
# 앱 카메라 보정의 일본 육지 상자 (tools/gen_japan_boxes.py)
python3 -I tools/gen_japan_boxes.py
# land의 지문과 pref에서 셈하는 나머지 앱 파일. 다시 만들지 않으면 gen_tiles가 멈춘다
python3 -I tools/gen_relief_islets.py
python3 -I tools/gen_place_labels.py
