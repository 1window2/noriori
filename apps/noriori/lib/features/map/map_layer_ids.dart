// 지도 스타일의 층·출처·그림 이름. 화면(층 보임·필터 바꾸기)과 스타일 JSON이 같은 이름을 쓴다. map_style.dart가 다시 내보낸다.
import 'package:noriori_core/noriori_core.dart' show MarkPaint, StationMark;

const heatLayer = 'pref-heat-';

/// 환승역 배치(통합 노드·승강장·연결선)와 간접 환승 선의 층. 역 점과 같이 폐선을 끄면 끝난 것을 지우고,
/// 옛 철도망을 보면 그해에 있던 것만 남긴다 (사용자 지시 2026-11-16)
const transferLayers = [spokeCasingLayer, spokeLayer, walkLayer, platformLayer, hubNodeLayer, hubNameLayer];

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
const markerImage = 'tail';
const markerRiddenImage = 'tail-ridden';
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
const stationClosedLayer = 'station-closed';

/// 환승역 (DESIGN §7.5). 통합 노드는 늘 보이고 승강장 노드와 연결선은 많이 확대한 뒤부터다.
const hubNodeLayer = 'hubnode';
const hubNameLayer = 'hubnode-name';

/// 노선 단독 보기의 환승역 이름 층. 단독 보기가 아니면 아무것도 고르지 않고 꺼 둔다 (10-2회차 A2)
const hubSoloNameLayer = 'hubnode-name-solo';

/// 통합 노드 원 자리를 다른 기호에서 지키는 투명 아이콘 층과 그 단독 보기 짝, 그 그림 (13회차)
const hubCircleBlockerLayer = 'hubnode-blocker';
const hubSoloCircleBlockerLayer = 'hubnode-blocker-solo';
const hubBlockerImage = 'hub-blocker';

const platformLayer = 'platform';
const spokeLayer = 'spoke';

/// 연결선 바로 아래 얇은 바탕색 테두리. 연결선과 같은 필터를 받는다 ([transferLayers])
const spokeCasingLayer = 'spoke-casing';
const walkLayer = 'walk';

/// 탄 점의 갈래. 아래에서 위로 쌓는다: 폐선(빨강), 그 밖(파랑), JR(녹색) (DESIGN §5.3·§7.2)
const markTones = ['closed', 'other', 'jr'];

/// 점의 두 상태. 지나감은 뚫린 원, 밟음(승하차·방문)은 꽉 찬 원이다.
const markStates = [StationMark.passed, StationMark.stepped];

/// 탄 점 층의 바탕. 일반 역(타일 `station`, 열쇠 `g`), 환승역의 통합 노드(`hubnode`, `sh`), 승강장 노드(`platformmark`, `node`)
const stationMarkBase = 'station';
const hubMarkBase = 'hubnode';
const platformMarkBase = 'platform';

/// 탄 점 층 하나의 이름. `station-passed-jr`처럼 바탕·상태·갈래다
String markLayer(String base, StationMark state, String tone) => '$base-${state.name}-$tone';

/// 바탕 하나의 탄 점 층 여섯. 아래에서 위로다
List<String> markLayers(String base) => [
      for (final state in markStates)
        for (final tone in markTones) markLayer(base, state, tone),
    ];

/// 반반 표식의 네 꼴. 앞 글자가 왼쪽(JR 녹색), 뒤 글자가 오른쪽(그 밖 파랑)이고 r은 뚫린 반쪽(지나감), d는 꽉 찬 반쪽(밟음)이다
const splitCodes = ['rr', 'rd', 'dr', 'dd'];

/// 반반 표식 층. 일반 역은 `station-split-*`, 환승역은 `hub-split-*`다
String stationSplitLayer(String code) => 'station-split-$code';
String hubSplitLayer(String code) => 'hub-split-$code';
List<String> get stationSplitLayers => [for (final code in splitCodes) stationSplitLayer(code)];
List<String> get hubSplitLayers => [for (final code in splitCodes) hubSplitLayer(code)];

/// 그 칠의 반반 꼴.
String splitCode(MarkPaint paint) =>
    '${paint.jr == StationMark.stepped ? 'd' : 'r'}${paint.other == StationMark.stepped ? 'd' : 'r'}';

/// 일반 지도(도로·건물)의 가림막 층. 내장 배경의 `outside`(일본 육지를 약 5km 넓힌 구멍 밖 온 세계)를 바다 색으로 칠해
/// 온라인 배경의 외국·실효 지배 밖 섬(北方領土·竹島)의 도로와 건물을 덮는다 (DESIGN §7.2, tools/gen_base_outside.py)
const outsideMaskLayer = 'japan-outside';

/// [oceanMinZoom] 아래에서 온라인 배경의 호수·강만 긋는 층
const inlandWaterLayer = 'water-inland';

/// 주변국 땅 층. 내장 배경의 `foreign`(일본 밖 땅: Natural Earth 10m와 실효 지배 밖 섬 北方領土·竹島)을 이름·국경선 없이 흐린 땅 색으로 칠한다.
/// 플레인·일반 지도 모두 늘 보인다([standardMapLayers]에 넣지 않는다). 가림막 바로 위·도도부현 경계 바로 아래다.
/// 일본 땅이 아니라 눌러도 아무것도 열리지 않는다: 지도 탭은 철도 층만 묻는다 (DESIGN §7.2, tools/gen_base_foreign.py)
const foreignLandLayer = 'foreign-land';

/// 일반 지도에서만 켜는 층. 스타일에는 늘 꺼진 채로 들어 있고 화면이 보임만 바꾼다. 스타일을 다시 싣지 않아 깜빡이지 않는다
const standardMapLayers = [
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
