// 지도 스타일의 층·출처·그림 이름. 화면(층 보임·필터 바꾸기)과 스타일 JSON이 같은 이름을 쓴다. map_style.dart가 다시 내보낸다.
import 'package:noriori_core/noriori_core.dart' show MarkPaint, StationMark;

const heatLayer = 'pref-heat-';

/// 환승역 배치(통합 노드·승강장·연결선)와 간접 환승 선의 층. 역 점과 같이 폐선을 끄면 끝난 것을 지우고,
/// 옛 철도망을 보면 그해에 있던 것만 남긴다 (사용자 지시 2026-11-16)
const transferLayers = [spokeCasingLayer, spokeLayer, walkLayer, platformClosedLayer, hubNodeClosedLayer, platformLayer, hubNodeLayer, hubClosedNameLayer, hubNameLayer];

/// [transferLayers] 가운데 OSM 파일에도 있는 층. 승강장이 OSM 선 위인 옛 노선(後免町 安芸線 등)의 승강장·연결선과 끝이 그런 역 점인 간접 환승선이다 (ODbL 분리).
/// 통합 노드는 늘 rail에 있다
const osmTransferLayers = [spokeCasingLayer, spokeLayer, walkLayer, platformClosedLayer, platformLayer];

const railLayer = 'rail';

/// 단독 보기의 미승 현행선을 굵게 덧그리는 층. 단독 보기가 아니면 아무것도 고르지 않는다
const railSoloLayer = 'rail-solo';
const railClosedLayer = 'rail-closed';

/// 지금 달리는 탄 선. JR·国鉄은 녹색 층, 그 밖의 회사는 파랑 층이고 녹색이 늘 위다 (DESIGN §7.2)
const riddenOtherLayer = 'rail-ridden-other';
const riddenJrLayer = 'rail-ridden-jr';

/// 아래에서 위로.
const riddenCurrentLayers = [riddenOtherLayer, riddenJrLayer];
const riddenClosedLayer = 'rail-closed-ridden';

/// 「곧 탈 구간」 흐린 실선. 미승 선 위, 탄 선 아래다: 탄 선이 덮으면 탄 것이 보인다 (DESIGN §5.5)
const plannedOtherLayer = 'rail-planned-other';
const plannedJrLayer = 'rail-planned-jr';

/// 아래에서 위로.
const plannedLayers = [plannedOtherLayer, plannedJrLayer];

/// 사용자의 승차(곧 탈·탄 선)를 그리는 층.
const rideLineLayers = [...plannedLayers, riddenClosedLayer, ...riddenCurrentLayers];

/// 승차 선 [line]의 자리를 폐역 이름에서 지키는 투명 아이콘 층. 그 선과 늘 같은 필터를 받는다
String rideBlockerLayer(String line) => '$line-blocker';

/// OSM 파일의 같은 층. 선로가 두 파일로 나뉘어도 칠하기와 표시는 한 벌이다.
const osmSuffix = '-osm';
const markerLayer = 'marker';
const markerRiddenLayer = 'marker-ridden';

/// 위치 미확인 표식의 그림 이름. 테마마다 이름이 다르다: 테마를 거듭 바꿀 때 앞 테마의 그림이 늦게 올라와도 지금 테마의 그림을 덮지 않는다
String markerImage({required bool dark, bool ridden = false}) => 'tail${ridden ? '-ridden' : ''}${dark ? '-dark' : '-light'}';
const stationLayer = 'station';
const stationNameLayer = 'station-name';

/// 폐역 이름 층. 탄 선·곧 탈 선을 비켜야 하므로 [rideBlockerLayer]보다 나중에 자리를 잡게 지금 역 이름과 나눈다
const stationClosedNameLayer = 'station-closed-name';

/// 노선 단독 보기의 저배율(z5~z10 미만) 역 점·이름 GeoJSON 출처와 층.
/// 벡터 타일에 역 점이 없는 z5~z9 구간에서도 긴 노선(東海道本線 등)의 양 끝 역과 주요 역 이름을 보여 준다 (10-2회차 A2).
const soloLabelsSource = 'solo-labels';
const soloStationDotLayer = 'station-solo-dot';
const soloStationLabelLayer = 'station-solo-label';

/// 노선 단독 보기의 역 이름 층. 단독 보기가 아니면 아무것도 고르지 않고 꺼 둔다 (10-2회차 A2)
const stationSoloNameLayer = 'station-name-solo';

/// 단독 보기의 폐역 이름. 두 선형 파일의 폐역 이름이 모두 지금 역 이름보다 나중에 자리를 잡게 나눈다
const stationSoloClosedNameLayer = 'station-closed-name-solo';
const stationClosedLayer = 'station-closed';

/// 환승역 (DESIGN §7.5). 통합 노드는 늘 보이고 승강장 노드와 연결선은 많이 확대한 뒤부터다.
const hubNodeLayer = 'hubnode';

/// 노선이 모두 폐선인 환승역의 통합 노드. 지금 역 점과 승강장([stationLayer]·[platformLayer]) 아래에 그리려고 나눈다
const hubNodeClosedLayer = 'hubnode-closed';
const hubNameLayer = 'hubnode-name';

/// 폐역 환승역의 이름. 지금 역 이름보다 나중에 자리를 잡게 나눈다
const hubClosedNameLayer = 'hubnode-closed-name';

/// 통합 노드 원 자리를 다른 기호에서 지키는 투명 아이콘 층과 그 그림 (13회차)
const hubCircleBlockerLayer = 'hubnode-blocker';

/// 폐역 환승역의 원 자리. 지금 역 이름은 막지 않고 폐역 이름만 막는다
const hubClosedCircleBlockerLayer = 'hubnode-closed-blocker';
String hubBlockerImage({required bool dark}) => 'hub-blocker${dark ? '-dark' : '-light'}';

const platformLayer = 'platform';

/// 폐역의 승강장 점. 지금 승강장([platformLayer]) 아래에 그리려고 나눈다
const platformClosedLayer = 'platform-closed';

/// 역 상세 패널이 연 역에 두르는 고리. 일반 역은 선형 파일마다 하나, 환승역은 통합 노드에 하나다 (DESIGN §7.5)
const selectedStationLayer = 'station-selected';

/// 탄 폐역의 고리. 탄 표시가 폐역 점보다 먼저 보이므로 그 배율부터 두른다
const selectedRiddenStationLayer = 'station-ridden-selected';
const selectedHubLayer = 'hubnode-selected';
const spokeLayer = 'spoke';

/// 노선 단독 보기의 환승역. 통합 노드 대신 그 노선의 선 위에 선 점(타일 `linestop`, DESIGN §7.5)을 그린다: 역 점·이름·고른 역의 고리(폐역은 저마다 따로)와
/// 원 자리 차단. 폐역인지는 타일의 `closed`가 아니라 어느 층이 그리는가로 가른다: 옛 철도망을 보는 해에는 지금 없는 점이 그해의 역이다.
/// 모두 rail과 rail-osm([osmSuffix])에 짝이 있고, 단독 보기가 아니면 아무것도 고르지 않는다. 탄 표시는 [soloHubMarkBase]다
const soloHubLayer = 'linestop';
const soloHubClosedLayer = 'linestop-closed';
const soloHubNameLayer = 'linestop-name';
const soloHubClosedNameLayer = 'linestop-closed-name';
const soloHubCircleBlockerLayer = 'linestop-blocker';
const soloHubClosedCircleBlockerLayer = 'linestop-closed-blocker';
const selectedSoloHubLayer = 'linestop-selected';
const selectedSoloHubClosedLayer = 'linestop-closed-selected';

/// 연결선 바로 아래 얇은 바탕색 테두리. 연결선과 같은 필터를 받는다 ([transferLayers])
const spokeCasingLayer = 'spoke-casing';
const walkLayer = 'walk';

/// 탄 점의 갈래. 아래에서 위로 쌓는다: 폐선(빨강), 그 밖(파랑), JR(녹색) (DESIGN §5.3·§7.2)
const markTones = ['closed', 'other', 'jr'];

/// 점의 두 상태. 지나감은 뚫린 원, 밟음(승하차·방문)은 꽉 찬 원이다.
const markStates = [StationMark.passed, StationMark.stepped];

/// 탄 점 층의 바탕. 일반 역(타일 `station`, 열쇠 `g`), 환승역의 통합 노드(`hubnode`, `sh`), 승강장 노드(`platformmark`, `node`), 단독 보기의
/// 환승역(`linestop`, `k`)
const stationMarkBase = 'station';
const hubMarkBase = 'hubnode';
const platformMarkBase = 'platform';
const soloHubMarkBase = 'linestop';

/// 탄 점 층 하나의 이름. `station-passed-jr`처럼 바탕·상태·갈래다
String markLayer(String base, StationMark state, String tone) => '$base-${state.name}-$tone';

/// 바탕 하나의 탄 점 층 여섯. 아래에서 위로다
List<String> markLayers(String base) => [
      for (final state in markStates)
        for (final tone in markTones) markLayer(base, state, tone),
    ];

/// 반반 표식의 네 꼴. 앞 글자가 왼쪽(JR 녹색), 뒤 글자가 오른쪽(그 밖 파랑)이고 r은 뚫린 반쪽(지나감), d는 꽉 찬 반쪽(밟음)이다
const splitCodes = ['rr', 'rd', 'dr', 'dd'];

/// 반반 표식 층. 일반 역은 `station-split-*`, 환승역은 `hub-split-*`, 단독 보기의 환승역은 `linestop-split-*`다
String stationSplitLayer(String code) => 'station-split-$code';
String hubSplitLayer(String code) => 'hub-split-$code';
String soloHubSplitLayer(String code) => 'linestop-split-$code';
List<String> get stationSplitLayers => [for (final code in splitCodes) stationSplitLayer(code)];
List<String> get hubSplitLayers => [for (final code in splitCodes) hubSplitLayer(code)];
List<String> get soloHubSplitLayers => [for (final code in splitCodes) soloHubSplitLayer(code)];

/// 단독 보기의 환승역 층 모두(꼬리 없는 이름).
List<String> get soloHubLayers => [
      soloHubClosedLayer,
      soloHubLayer,
      ...markLayers(soloHubMarkBase),
      ...soloHubSplitLayers,
      soloHubClosedNameLayer,
      soloHubNameLayer,
      soloHubClosedCircleBlockerLayer,
      soloHubCircleBlockerLayer,
      selectedSoloHubClosedLayer,
      selectedSoloHubLayer,
    ];

/// 그 칠의 반반 꼴.
String splitCode(MarkPaint paint) =>
    '${paint.jr == StationMark.stepped ? 'd' : 'r'}${paint.other == StationMark.stepped ? 'd' : 'r'}';

/// 일반 지도(도로·건물)의 가림막 층. 내장 배경의 `outside`(일본 육지를 약 5km 넓힌 구멍 밖 온 세계)를 바다 색으로 칠해
/// 온라인 배경의 외국·실효 지배 밖 섬(北方領土·竹島)의 도로와 건물을 덮는다 (DESIGN §7.2, tools/gen_base_outside.py)
const outsideMaskLayer = 'japan-outside';

/// [oceanMinZoom] 아래에서 온라인 배경의 호수·강만 긋는 층
const inlandWaterLayer = 'water-inland';

/// 주변국 땅 층. 내장 배경의 `foreign`(일본 밖 땅: Natural Earth 10m와 실효 지배 밖 섬 北方領土·竹島)을 이름·국경선 없이 흐린 땅 색으로 칠한다.
/// 지도 스타일과 상관없이 늘 보인다([standardMapLayers]에 넣지 않는다). 가림막 바로 위·도도부현 경계 바로 아래다.
/// 일본 땅이 아니라 눌러도 아무것도 열리지 않는다: 지도 탭은 철도 층만 묻는다 (DESIGN §7.2, tools/gen_base_foreign.py)
const foreignLandLayer = 'foreign-land';

/// 주변국의 해안선·섬 테두리와 육상 국경선, 국명. [foreignLandLayer]처럼 지도 스타일과 상관없이 보인다
const foreignCoastLayer = 'foreign-coast';
const foreignBorderLayer = 'foreign-border';
const countryNameLayer = 'country-name';

/// 일반 지도의 건물·도로와 가림막. 물 위·주변국 땅 아래다
const standardGroundLayers = [
  'base-building',
  'base-road-service',
  'base-road-minor',
  'base-road-tertiary',
  'base-road-secondary',
  'base-road-primary',
  'base-road-trunk-casing',
  'base-road-motorway-casing',
  'base-road-trunk',
  'base-road-motorway',
  outsideMaskLayer,
];

/// 지명(도도부현·시)의 출처와 층. 자리와 이름은 앱에 든 표(`place_labels.g.dart`)에서 온다
const placeLabelsSource = 'place-labels';
const prefNameLayer = 'place-pref';
const majorCityNameLayer = 'place-city-major';
const cityNameLayer = 'place-city';
const minorCityNameLayer = 'place-city-minor';

/// 도로 번호판. 고속도로가 자동차 전용도로·국도보다 위다
const motorwayNumberLayer = 'road-number-motorway';
const trunkNumberLayer = 'road-number-trunk';

/// 일반 지도의 글자. 아래에서 위로. 선로 위·역 표식과 이름 아래라 자리가 겹치면 역 이름 > 도도부현·시 > 도로 번호 차례로 남는다 (DESIGN §7.2)
const standardLabelLayers = [trunkNumberLayer, motorwayNumberLayer, minorCityNameLayer, cityNameLayer, majorCityNameLayer, prefNameLayer];

/// 온 세계를 덮는 투명한 면. 일본 땅([japan-land]) 바로 앞에서 스텐실을 새로 채운다: 온라인 배경의 타일이 덜 온 화면에서 땅이 통째로 빠진 채 남지 않게 한다.
const stencilGuardLayer = 'stencil-guard';

/// 지형 지도의 숲과 산 음영. 일본 땅 바로 위, 히트맵과 물 아래다
const woodLayer = 'terrain-wood';

/// 고도 색(낮은 산 초록 → 높은 산 갈색). 온라인 배경의 숲은 z7부터라, 그보다 넓게 볼 때 산지를 초록으로 만드는 것은 이 층뿐이다
const heightLayer = 'terrain-height';
const reliefLayer = 'terrain-relief';

/// [oceanMinZoom] 아래에서 바다 밑 지형의 음영을 덮는 바다 면과, 그 면이 덮은 작은 섬·살짝 넘어온 해안을 땅 색으로 되살리는 면과 선 (DESIGN §7.2)
const reliefSeaLayer = 'terrain-sea';
const reliefIsletLayer = 'terrain-islet';
const reliefCoastLayer = 'terrain-coast';
const waterwayLayer = 'terrain-waterway';

/// 지형 지도의 물 색. 바탕·저배율 호수와 강·물·가림막의 바로 위에 같은 모양으로 하늘색을 덧칠한다. 층 보임만 바꾸므로 스타일을 다시 싣지 않는다
const terrainGroundLayer = 'terrain-ground';
const terrainInlandWaterLayer = 'terrain-water-inland';
const terrainWaterLayer = 'terrain-water';
const terrainMaskLayer = 'terrain-outside';

/// 일반 지도가 플레인에 더하는 층. 스타일에는 늘 꺼진 채로 들어 있고 화면이 보임만 바꾼다. 스타일을 다시 싣지 않아 깜빡이지 않는다
const standardMapLayers = [...standardGroundLayers, ...standardLabelLayers];

/// 지형 지도가 일반 지도에 더하는 층. 일반 지도 층과 같이 꺼진 채로 든다
const terrainMapLayers = [
  terrainGroundLayer,
  woodLayer,
  heightLayer,
  reliefLayer,
  reliefSeaLayer,
  reliefIsletLayer,
  reliefCoastLayer,
  waterwayLayer,
  terrainInlandWaterLayer,
  terrainWaterLayer,
  terrainMaskLayer,
];

/// 도로 번호판 그림. 글자 수(1~4, 넘으면 4)마다 폭이 다르고, 테마마다 이름을 갈라 옛 테마 그림을 다시 쓰지 않게 한다
const roadNumberSizes = [1, 2, 3, 4];
String roadNumberImage(int length, {required bool dark}) => 'road-number-$length-${dark ? 'd' : 'l'}';

// ── 지도 스포트라이트 (DESIGN §7.2 「지도 스포트라이트」) ──────────────────────────
// 층의 이름은 타일 출처마다 꼬리로 갈린다: 선과 역은 rail과 rail-osm([osmSuffix]) 짝이고, 역은 일반 역과 환승역([spotHubLayer])의 층이 따로다.

/// 스포트라이트의 배경 철도망. 보통 지도의 선로 층은 끄고 이 층을 켠다. 색을 바꾸는 대신 층을 갈아 끼워, 스타일을 다시 실어도 그대로다
const railDimLayer = 'rail-dim';
const railClosedDimLayer = 'rail-closed-dim';

/// 고르지 않은 갈래. 폐선은 파선이다
const spotAltLayer = 'spot-alt';
const spotAltClosedLayer = 'spot-alt-closed';
const spotHaloLayer = 'spot-halo';
const spotCasingLayer = 'spot-casing';
const spotCoreLayer = 'spot-core';

/// 대상의 폐선 구간. z11 미만에서는 파선이 실선으로 보여 얇은 선으로 가른다
const spotCoreClosedFarLayer = 'spot-core-closed-far';
const spotCoreClosedLayer = 'spot-core-closed';

/// 스포트라이트의 선. 아래에서 위로.
const spotLineLayers = [
  spotAltLayer,
  spotAltClosedLayer,
  spotHaloLayer,
  spotCasingLayer,
  spotCoreLayer,
  spotCoreClosedFarLayer,
  spotCoreClosedLayer,
];

const spotPassLayer = 'spot-pass';
const spotPartialLayer = 'spot-stop-partial';
const spotStopLayer = 'spot-stop';
const spotEndLayer = 'spot-end';

/// 스포트라이트의 역 점. 아래에서 위로.
const spotDotLayers = [spotPassLayer, spotPartialLayer, spotStopLayer, spotEndLayer];

/// 타일에 역이 없는 배율(z10 미만)의 정차역
const spotFarSource = 'spot-far';
const spotFarDotLayer = 'spot-far-dot';
const spotFarLabelLayer = 'spot-far-label';

/// 역 이름. 위의 층부터 자리를 잡는다
const spotPassNameLayer = 'spot-name-pass';
const spotNameLayer = 'spot-name';
const spotEndNameLayer = 'spot-name-end';
const spotNameLayers = [spotPassNameLayer, spotNameLayer, spotEndNameLayer];

/// 누른 역의 얇은 고리
const spotPickedLayer = 'spot-picked';
const spotPickedFarLayer = 'spot-picked-far';

/// 기준역의 고리·이름 캡슐·과녁 점
const spotAnchorSource = 'spot-anchor';
const spotAnchorRingLayer = 'spot-anchor-ring';
const spotAnchorPillLayer = 'spot-anchor-pill';
const spotAnchorFarRingLayer = 'spot-anchor-ring-far';
const spotAnchorFarPillLayer = 'spot-anchor-pill-far';
const spotAnchorDotLayer = 'spot-anchor-dot';

/// 일반 역과 환승역에 짝으로 있는 층
const spotStationLayers = [...spotDotLayers, ...spotNameLayers, spotPickedLayer, spotAnchorRingLayer, spotAnchorPillLayer];

/// [layer]의 환승역 짝. 대상의 선 위에 선 점(타일 `linestop`)이다
String spotHubLayer(String layer) => '$layer-hub';

/// 경로 밖 기준역이 환승역일 때의 고리와 캡슐. 대상의 선에 그 역의 점이 없어 통합 노드(타일 `hubnode`, rail에만 있음)에 선다
String spotOutsideLayer(String layer) => '$layer-hubnode';
const spotOutsideLayers = [spotAnchorRingLayer, spotAnchorPillLayer];

/// 여러 노선이 함께 쓰는 환승역 배치의 층(꼬리 없는 이름). 노선 하나만 그리는 화면(스포트라이트·단독 보기)에서는 그 노선의 점과 겹치거나 다른 노선의
/// 승강장이 남으므로 끈다. 뒤의 값은 rail-osm에도 있는가다
const _hubGroundLayers = [
  (spokeCasingLayer, true),
  (spokeLayer, true),
  (walkLayer, true),
  (platformClosedLayer, true),
  (platformLayer, true),
  (hubNodeClosedLayer, false),
  (hubNodeLayer, false),
];

/// 스포트라이트 동안 끄는 배경 층. 선로·이름·폐선처럼 보통 지도도 켜고 끄는 층은 화면이 따로 다룬다.
const spotHiddenLayers = [(stationLayer, true), ..._hubGroundLayers];

/// 노선 단독 보기 동안 끄는 층. 환승역 이름과 원 자리 차단([hubNameLayer]·[hubCircleBlockerLayer])은 화면이 따로 끈다.
final soloHiddenLayers = [
  ..._hubGroundLayers,
  for (final id in markLayers(platformMarkBase)) (id, true),
  for (final id in [...markLayers(hubMarkBase), ...hubSplitLayers, selectedHubLayer]) (id, false),
];

/// 기준역 고리 그림의 꼴
enum SpotRing { stop, pass, outside }

/// 기준역 고리의 그림 이름. 테마마다 다르다
String spotRingImage(SpotRing ring, {required bool large, required bool dark}) => 'spot-ring-${ring.name}-${large ? 'l' : 's'}-${dark ? 'd' : 'l'}';
