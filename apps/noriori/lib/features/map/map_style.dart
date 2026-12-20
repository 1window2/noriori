import 'dart:convert';
import 'dart:ui' show Color;

import 'package:noriori_core/noriori_core.dart' show MarkPaint, Network, StationMark, StationPaints, riddenEdgeTones;

import '../../app/theme/tokens.dart';
import '../../i18n/strings.g.dart';

/// 역 이름표가 보이기 시작하는 배율. 단독 보기를 맞출 때 이 배율 아래면 이름표 폭을 셈하지 않는다 (F5 2026-12-07)
const stationLabelMinZoom = 9.5;

/// 노선 단독 보기의 역 이름표가 보이기 시작하는 배율. 단독 보기는 그 노선의 역만 남아 겹칠 것이 적으므로 멀리서도 이름을 단다.
/// 전국 지도의 규칙(환승역 z9.5, 일반역 z12, 폐역 z13, DESIGN §7.2)은 그대로이고 단독 보기 전용 층만 이 배율을 쓴다.
/// 벡터 타일의 `station`은 z8(환승)/z10(일반), `hubnode`는 z8부터만 들어가므로 z5~z10 미만은 실행 시 GeoJSON([soloLabelsSource])으로 채우고
/// z10부터는 타일 단독 층([stationSoloNameLayer]·[hubSoloNameLayer])이 이어받는다 (10-2회차 A2).
const soloStationLabelMinZoom = 5.0;

/// 벡터 타일에 모든 역(일반·환승)이 실리기 시작하는 배율. 단독 보기 GeoJSON은 여기 미만에서만, 타일 단독 층은 여기 이상에서 보인다.
const soloTileMinZoom = 10.0;

String _hex(Color color) =>
    '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

/// 선 굵기. 미승은 얇게, 탄 선은 굵게 해서 탄 구간이 지도에서 먼저 보이게 한다.
/// 탄 폐선은 탄 선의 0.8배이고, 안 탄 폐선은 따로 둔다([_closedUnridden]).
List<Object> _width(List<num> widths, {double scale = 1}) => [
      'interpolate',
      ['linear'],
      ['zoom'],
      for (final (i, zoom) in const [4, 8, 11, 14, 17].indexed) ...[zoom, widths[i] * scale],
    ];

const _unridden = [0.4, 0.8, 1.4, 2.2, 3.6];
const _ridden = [1.8, 2.4, 3.2, 4.4, 6.0];

/// 「곧 탈 구간」 점선. 탄 선의 약 0.75배다 (DESIGN §5.5).
const plannedWidths = [1.2, 1.8, 2.4, 3.4, 4.6];

/// 둥근 끝의 짧은 점. 둥근 끝이 이어 붙어 실선이 되지 않을 만큼 띄우고, 폐선의 각진 `[3, 2]`·도보 환승 `[1, 2]`와 다르다.
const plannedDash = [1.0, 2.6];

/// 폐선은 현행보다 흐리지만 전국 화면에서 보일 만큼은 굵다. 켜고 끄는 차이가 보여야 한다.
const _closedUnridden = [1.0, 1.3, 1.6, 2.2, 3.2];

/// 단독 보기의 미승 현행선. 노선 하나만 남는 화면이라 도도부현 경계선보다 굵어야 보인다. 폐선 이상, 탄 선 이하다.
/// 전국 굵기(_unridden)로는 긴 노선(常磐線·上越新幹線)이 경계선과 구별되지 않았다 (기기 순회 2026-11-26)
const _soloUnridden = [1.4, 1.8, 2.0, 2.6, 3.6];

List<Object> _matchInts(String key, Set<int> values) => [
      'match',
      ['to-string', ['get', key]],
      [for (final value in values.toList()..sort()) '$value'],
      true,
      false,
    ];

/// 탄 구간만 고르는 필터. `match`의 값은 문자열로 준다. Android의 식 변환이 배열 첫 값을
/// 연산자로 읽어 문자열로 바꾸므로, 숫자 배열은 형식이 섞여 조용히 무시된다.
List<Object> riddenFilter(Set<int> edges, {required bool closed}) => [
      'all',
      ['==', ['get', 'closed'], if (closed) 1 else 0],
      if (edges.isEmpty) ['==', ['get', 'n'], -1] else _matchInts('n', edges),
    ];

const heatLayer = 'pref-heat-';

/// 이보다 확대하면 히트맵이 사라지고 선로가 보인다.
const heatMaxZoom = 9.5;

/// 히트맵 네 단계의 진하기.
const heatLevels = [0.16, 0.34, 0.56, 0.8];

/// 탄 비율의 단계. 안 탔으면 없다.
int? heatLevel(double ratio) => ratio <= 0
    ? null
    : switch (ratio) {
        < 0.1 => 0,
        < 0.25 => 1,
        < 0.5 => 2,
        _ => 3,
      };

/// 그 단계에 드는 도도부현만 고른다.
List<Object> heatFilter(Set<int> prefs) =>
    prefs.isEmpty ? ['==', ['get', 'pref'], -1] : _matchInts('pref', prefs);

/// 그해에 있던 것만 남긴다. 그해 안에 생기거나 없어진 것도 든다 (타임 슬라이더).
List<Object> yearFilter(int year) => [
      ['<=', ['coalesce', ['get', 'fy'], 0], year],
      ['>=', ['coalesce', ['get', 'ty'], 9999], year],
    ];

/// 환승역 배치(통합 노드·승강장·연결선)와 간접 환승 선의 층. 역 점과 같이 폐선을 끄면 끝난 것을 지우고,
/// 옛 철도망을 보면 그해에 있던 것만 남긴다 (사용자 지시 2026-11-16)
const transferLayers = [spokeCasingLayer, spokeLayer, walkLayer, platformLayer, hubNodeLayer, hubNameLayer];

/// 지금 승강장과 폐선 승강장이 섞인 환승역의 두 벌(타일 속성 `sc`, DESIGN §7.5). `a`는 모든 승강장의 무게중심에 선 통합 노드·연결선·간접 환승선(폐선을 켠 화면과 연도 보기),
/// `o`는 지금 승강장만으로 다시 잰 것(폐선을 끈 화면)이다. 섞이지 않은 환승역은 `sc`가 없어 어느 화면에서나 보인다.
/// 지금 승강장이 하나뿐인 환승역은 그 승강장 점과 탄 표시 점이 `a`라 폐선을 끄면 숨고, 그 자리의 `o` 통합 노드(`one` 1)가 일반 역 점 크기로 대신 선다
List<Object> scFilter({required bool showClosed, int? year}) =>
    ['!=', ['coalesce', ['get', 'sc'], ''], showClosed || year != null ? 'o' : 'a'];

/// [hubs]를 주면(승차만) 그 환승역만 남기고 간접 환승선도 끈다. 빈 땅에 역이 떠 있으면 안 된다. [names]면 폐역 이름은 z13부터다 (DESIGN §7.2).
/// [soloNodes]를 주면(노선 단독 보기) 그 노선의 노드가 든 환승역 점·승강장·연결선만 남기고, 간접 환승선(walk)은 끈다(walkLayer에서 [walk] 참).
/// 단독 보기의 이름([names]와 [soloNodes]를 함께 주면, [hubSoloNameLayer])은 폐역 이름의 z13 문턱 없이 [soloStationLabelMinZoom]부터다.
/// 단독 보기에서 다른 노선의 환승역 점과 주황 도보 연결이 남던 것 (赤羽線 지도의 王子·板橋 근처, 5회차 2026-11-26)
List<Object> transferFilter({required bool showClosed, int? year, Set<String>? soloNodes, Set<String>? hubs, bool walk = false, bool names = false}) => [
      'all',
      scFilter(showClosed: showClosed, year: year),
      if (!showClosed) ['==', ['get', 'closed'], 0],
      if (year != null) ...yearFilter(year),
      if (names && soloNodes == null) _closedNameZoom,
      if (hubs != null)
        if (walk || hubs.isEmpty)
          ['==', ['get', 'closed'], -1]
        else
          ['match', ['get', 'sh'], hubs.toList()..sort(), true, false],
      if (soloNodes != null)
        if (walk || soloNodes.isEmpty)
          ['==', ['get', 'closed'], -1]
        else
          [
            'any',
            for (final n in soloNodes) ['in', ',$n,', ['concat', ',', ['coalesce', ['get', 'nodes'], ''], ',']],
          ],
    ];

/// 「곧 탈 구간」 점선의 필터. 폐선 여부(`closed`)를 묻지 않는다: 예정 구간은 그날 다니는 선로다.
List<Object> plannedFilter(Set<int> edges) => edges.isEmpty ? ['==', ['get', 'n'], -1] : _matchInts('n', edges);

/// 지도에 그릴 예정 구간과 그 갈래 (DESIGN §5.5).
///
/// 탄 구간이 늘 이긴다: 예정 구간에서 탄 구간을 뺀다(`rail`·`rail-osm` 두 파일을 가로질러도 같은 정수 키다).
/// 갈래는 예정 기록의 노선으로 가리고, 오늘 폐선으로 가려진 것은 JR 외(파랑)로 둔다.
/// 해 보기·「승차만 보기」에서는 그리지 않고, 단독 보기에서는 그 노선의 구간만 남긴다.
({Set<int> jr, Set<int> other}) plannedPaint(
  Network network, {
  required Set<int> planned,
  required Set<int> ridden,
  required Map<int, Set<String>> plannedLines,
  required String today,
  Set<int>? soloEdges,
  bool hidden = false,
}) {
  if (hidden || planned.isEmpty) return (jr: const {}, other: const {});
  var only = planned.difference(ridden);
  if (soloEdges != null) only = only.intersection(soloEdges);
  if (only.isEmpty) return (jr: const {}, other: const {});
  final tones = riddenEdgeTones(network, only, day: today, riddenLines: plannedLines);
  return (jr: tones.jr, other: {...tones.other, ...tones.closed});
}

/// 안 탄 선까지 그리는 층의 필터. [only]를 주면 그 구간만 남긴다 (노선 단독 보기).
List<Object> railFilter({required bool closed, Set<int>? only, int? year}) => [
      'all',
      ['==', ['get', 'closed'], if (closed) 1 else 0],
      if (year != null) ...yearFilter(year),
      if (only != null)
        if (only.isEmpty) ['==', ['get', 'n'], -1] else _matchInts('n', only),
    ];

/// 역 점. [ridden]을 주면 그 역 묶음만 남긴다. 승차만 볼 때 빈 땅에 역이 떠 있으면 안 된다.
List<Object> stationFilter({required bool closed, Set<int>? ridden, int? year}) => [
      'all',
      // 환승역 배치에 들어간 역은 통합 노드·승강장 노드가 대신 그린다 (§7.5)
      ['!', ['has', 'sh']],
      ['==', ['get', 'closed'], if (closed) 1 else 0],
      if (year != null) ...yearFilter(year),
      if (ridden != null)
        if (ridden.isEmpty) ['==', ['get', 'g'], -1] else _matchInts('g', ridden),
    ];

/// 위치 미확인 표식. 비면 아무것도 고르지 않는다.
List<Object> markerFilter(Set<int> ids) =>
    ids.isEmpty ? ['==', ['get', 'm'], -1] : _matchInts('m', ids);

/// 폐역 이름은 z13부터다 (DESIGN §7.2). 환승역 이름도 같다.
const _closedNameZoom = ['any', ['!=', ['get', 'closed'], 1], ['>=', ['zoom'], 13]];

/// 역 이름. 폐선을 끄면 폐역 이름도 함께 지운다.
/// [solo]면(노선 단독 보기의 [stationSoloNameLayer]) 일반역 z12·폐역 z13 문턱 없이 층의 [soloStationLabelMinZoom]부터 단다 (10-2회차 A2)
List<Object> stationNameFilter({required bool showClosed, Set<int>? ridden, int? year, bool solo = false}) => [
      'all',
      ['!', ['has', 'sh']],
      if (year != null) ...yearFilter(year),
      if (!solo) _closedNameZoom,
      if (!solo) ['any', ['==', ['get', 'closed'], 1], ['==', ['get', 'hub'], 1], ['>=', ['zoom'], 12]],
      if (!showClosed) ['==', ['get', 'closed'], 0],
      if (ridden != null)
        if (ridden.isEmpty) ['==', ['get', 'g'], -1] else _matchInts('g', ridden),
    ];

/// 환승역은 z8.5~9.5, 일반역은 z10~11에 서서히 나타난다 (DESIGN §7.2).
const _stationFade = [
  'interpolate',
  ['linear'],
  ['zoom'],
  8.5,
  0,
  9.5,
  ['case', ['==', ['get', 'hub'], 1], 1, 0],
  10,
  ['case', ['==', ['get', 'hub'], 1], 1, 0],
  11,
  1,
];

/// 폐역은 z11.5~12에 서서히 나타난다.
const _closedStationFade = [
  'interpolate',
  ['linear'],
  ['zoom'],
  11.5,
  0,
  12,
  1,
];

/// 환승역의 탄 표시는 통합 노드와 함께 나타난다. 타일의 표시 점에는 환승역 표시가 없어 따로 적는다.
const _hubFade = [
  'interpolate',
  ['linear'],
  ['zoom'],
  8.5,
  0,
  9.5,
  1,
];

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

/// 「곧 탈 구간」 점선. 미승 선 위, 탄 선 아래다: 탄 선이 덮으면 탄 것이 보인다 (DESIGN §5.5)
const plannedOtherLayer = 'rail-planned-other';
const plannedJrLayer = 'rail-planned-jr';

/// 아래에서 위로.
const plannedLayers = [plannedOtherLayer, plannedJrLayer];

/// OSM 파일의 같은 층. 선로가 두 파일로 나뉘어도 칠하기와 표시는 한 벌이다.
const osmSuffix = '-osm';
const markerLayer = 'marker';
const markerRiddenLayer = 'marker-ridden';
const markerImage = 'tail';
const markerRiddenImage = 'tail-ridden';
const stationLayer = 'station';
const stationNameLayer = 'station-name';

/// 노선 단독 보기의 저배율(z5~z10 미만) 역 점·이름 GeoJSON 출처와 층.
/// 벡터 타일에 역 점이 없는 z5~z9 구간에서도 긴 노선(東海道本線 등)의 양 끝 역과 주요 역 이름을 보여 준다 (10-2회차 A2).
const soloLabelsSource = 'solo-labels';
const soloStationDotLayer = 'station-solo-dot';
const soloStationLabelLayer = 'station-solo-label';

/// 빈 GeoJSON FeatureCollection.
const emptyGeoJson = <String, Object>{
  'type': 'FeatureCollection',
  'features': <Object>[],
};

/// 단독 보기 저배율 GeoJSON을 만든다.
/// 겹침 우선순위(`rank`, 작을수록 먼저 표시): 양 끝 역 0 → 주요 역(가중치 합이 클수록 낮음: 1..99, 신칸센 3점·일반 1점) → 일반 현행 역 100 → 폐역 200.
Map<String, Object> soloLabelsGeoJson(
  Iterable<({String node, double lat, double lon, String name})> labels, {
  Set<String> closedNodes = const {},
  Set<String> endNodes = const {},
  Map<String, int> hubWeights = const {},
  bool showClosed = true,
}) {
  int rankOf(String node) {
    if (endNodes.contains(node)) return 0;
    if (closedNodes.contains(node)) return 200;
    final weight = hubWeights[node];
    if (weight != null && weight >= 2) return (100 - weight).clamp(1, 99);
    return 100;
  }

  return {
    'type': 'FeatureCollection',
    'features': [
      for (final label in labels)
        if (label.name.isNotEmpty && (showClosed || !closedNodes.contains(label.node)))
          {
            'type': 'Feature',
            'geometry': {
              'type': 'Point',
              'coordinates': [label.lon, label.lat],
            },
            'properties': {
              'name': label.name,
              'closed': closedNodes.contains(label.node) ? 1 : 0,
              'rank': rankOf(label.node),
            },
          },
    ],
  };
}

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

/// 통합 노드 원의 가장 큰 반지름(z14 이상)과 테 두께. 원 자리 차단 그림이 이 크기다
const hubNodeMaxRadius = 7.0;
const hubNodeStroke = 2.0;

/// 지금 승강장이 하나뿐인 환승역의 폐선 끈 통합 노드(타일 `one` 1)는 일반 역 점과 같은 크기다: 반지름 z9 1.5 → z14 4 (DESIGN §7.5)
const oneRadius = (1.5, 4.0);

/// `one`이 1인 통합 노드면 [one], 아니면 [hub]
List<Object> _ifOne(Object one, Object hub) => ['case', ['==', ['coalesce', ['get', 'one'], 0], 1], one, hub];

/// 통합 노드 자리의 반지름(z9 [r9] → z14 [r14]). `one` 1이면 일반 역 점 크기([oneRadius])다
List<Object> _hubRadius(num r9, num r14) => [
      'interpolate',
      ['linear'],
      ['zoom'],
      9,
      _ifOne(oneRadius.$1, r9),
      14,
      _ifOne(oneRadius.$2, r14),
    ];

/// 아무것도 고르지 않는 필터. 단독 보기 전용 층을 단독 보기 밖에서 비운다
const noneFilter = ['==', ['get', 'closed'], -1];
const platformLayer = 'platform';
const spokeLayer = 'spoke';

/// 연결선 바로 아래 얇은 바탕색 테두리. 연결선과 같은 필터를 받는다 ([transferLayers])
const spokeCasingLayer = 'spoke-casing';
const walkLayer = 'walk';
const platformMinZoom = 13.0;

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

/// 반반 표식 그림의 크기 하나(dp). 그림은 화면이 띄울 때마다 토큰 색으로 그린다(map_home_screen의 _addMarkerImages).
typedef SplitTier = ({double radius, double stroke});

/// 크기는 둘이다. 한 그림을 넓은 배율에 걸쳐 늘이면 테 굵기가 함께 늘어 원과 어긋난다.
/// 통합 노드는 원 반지름 z9 2.8 → z14 7, 테 2. 일반 역은 z9 2 → z14 5, 테 1.5다
const hubSplitTiers = (small: (radius: 4.0, stroke: 2.0), large: (radius: 7.0, stroke: 2.0));
const stationSplitTiers = (small: (radius: 3.0, stroke: 1.5), large: (radius: 5.0, stroke: 1.5));

/// 큰 그림으로 바꾸는 배율. 그림 고르기(`icon-image`)는 타일 배율(정수)에서 정해지므로 정수에 둔다.
const splitTierZoom = 12.0;

/// 어두운 테마 토큰인가. 반반 표식 그림 이름에 테마 꼬리를 붙여 테마를 바꿀 때 지도 엔진이 옛 테마 그림을 다시 쓰지 않게 한다
bool isDarkMapTokens(AppTokens tokens) => tokens.land.computeLuminance() < 0.5;

/// 반반 표식 그림의 이름. [kind]는 `hub`·`station`이다. 테마마다 이름을 갈라 스타일 전환 시 스프라이트 캐시 충돌을 막는다
String splitImage(String kind, String code, {required bool large, bool dark = false}) =>
    'split-$kind-${large ? 'l' : 's'}-$code-${dark ? 'd' : 'l'}';

/// 지도에 띄울 반반 표식 그림 전부: 이름, 크기, 반쪽마다 꽉 찼는가(왼쪽 JR, 오른쪽 그 밖).
Iterable<({String name, SplitTier tier, bool leftSolid, bool rightSolid})> splitImages({bool dark = false}) sync* {
  for (final (kind, tiers) in [('hub', hubSplitTiers), ('station', stationSplitTiers)]) {
    for (final (large, tier) in [(false, tiers.small), (true, tiers.large)]) {
      for (final code in splitCodes) {
        yield (
          name: splitImage(kind, code, large: large, dark: dark),
          tier: tier,
          leftSolid: code[0] == 'd',
          rightSolid: code[1] == 'd',
        );
      }
    }
  }
}

/// 열쇠 [key]의 값이 [values]에 드는 점. 문자열 열쇠다.
List<Object> _matchStrings(String key, Set<String> values) => ['match', ['get', key], values.toList()..sort(), true, false];

/// 탄 점 층 하나의 필터. [live]는 지금 역(`closed` 0) 가운데, [closed]는 폐역(`closed` 1) 가운데 칠할 열쇠다.
/// 둘 다 비면 아무것도 고르지 않는다. 일반 역 층은 환승역 배치에 든 역(`sh`)을 뺀다 (§7.5).
/// 폐선 섞인 환승역의 두 벌(`sc`)은 그 화면의 한 벌만 칠한다. 두 자리에 겹쳐 칠하지 않는다 ([scFilter])
List<Object> _paintFilter<K>(Set<K> live, Set<K> closed, List<Object> Function(Set<K>) match, {required bool showClosed, bool station = false}) {
  final parts = [
    if (live.isNotEmpty) ['all', ['==', ['get', 'closed'], 0], match(live)],
    if (closed.isNotEmpty) ['all', ['==', ['get', 'closed'], 1], match(closed)],
  ];
  return [
    'all',
    if (station) ['!', ['has', 'sh']] else scFilter(showClosed: showClosed),
    if (parts.isEmpty) ['==', ['get', 'closed'], -1] else if (parts.length == 1) parts.single else ['any', ...parts],
  ];
}

/// 탄 점 층마다의 필터. 열쇠는 꼬리(`-osm`) 없는 층 이름이다 (DESIGN §5.3·§7.2).
///
/// - 점 자체가 폐역이면 갈래와 상관없이 폐선 층(빨강)이다. 폐선을 끄면 그리지 않는다.
/// - 지금 역은 칠의 갈래대로 JR(녹색)·그 밖(파랑) 원, 둘 다면 반반 표식이다. 승강장 노드는 반반이 없다.
/// - 지금 역인데 폐선만 탔으면 폐선을 켰을 때만 빨강이고, 끄면 칠하지 않는다.
Map<String, List<Object>> markFilters(StationPaints paints, {required bool showClosed}) {
  final out = <String, List<Object>>{};
  void place<K>(String base, String? Function(String code)? split, Map<K, MarkPaint> map, List<Object> Function(Set<K>) match, {bool station = false}) {
    final live = {for (final id in markLayers(base)) id: <K>{}};
    final shut = {for (final state in markStates) state: <K>{}};
    final halves = {for (final code in splitCodes) code: <K>{}};
    for (final MapEntry(key: key, value: paint) in map.entries) {
      shut[paint.state]!.add(key);
      if (paint.closedOnly) {
        if (showClosed) live[markLayer(base, paint.state, 'closed')]!.add(key);
      } else if (paint.split && split != null) {
        halves[splitCode(paint)]!.add(key);
      } else {
        live[markLayer(base, paint.state, paint.jr != null ? 'jr' : 'other')]!.add(key);
      }
    }
    for (final state in markStates) {
      for (final tone in markTones) {
        final id = markLayer(base, state, tone);
        out[id] = _paintFilter(live[id]!, tone == 'closed' && showClosed ? shut[state]! : <K>{}, match, showClosed: showClosed, station: station);
      }
    }
    if (split != null) {
      for (final code in splitCodes) {
        out[split(code)!] = _paintFilter(halves[code]!, <K>{}, match, showClosed: showClosed, station: station);
      }
    }
  }

  place<int>(stationMarkBase, stationSplitLayer, paints.groups, (values) => _matchInts('g', values), station: true);
  place<String>(hubMarkBase, hubSplitLayer, paints.hubs, (values) => _matchStrings('sh', values));
  place<String>(platformMarkBase, null, paints.platforms, (values) => _matchStrings('node', values));
  return out;
}

/// 아무것도 칠하지 않은 탄 점 필터. 스타일의 처음 값이다
final _emptyMarks = markFilters(const StationPaints(), showClosed: true);

List<Map<String, Object>> _railLayers(String source, String suffix, AppTokens tokens) => [
      {
        'id': '$railClosedLayer$suffix',
        'type': 'line',
        'source': source,
        'source-layer': 'edge',
        'filter': railFilter(closed: true),
        'layout': {'line-cap': 'butt', 'line-join': 'round'},
        'paint': {
          'line-color': _hex(tokens.lineClosedUnridden),
          'line-width': _width(_closedUnridden),
          'line-dasharray': const [3, 2],
        },
      },
      {
        'id': '$railLayer$suffix',
        'type': 'line',
        'source': source,
        'source-layer': 'edge',
        'filter': railFilter(closed: false),
        'layout': {'line-cap': 'round', 'line-join': 'round'},
        'paint': {
          'line-color': _hex(tokens.lineUnridden),
          'line-width': _width(_unridden),
        },
      },
      {
        'id': '$railSoloLayer$suffix',
        'type': 'line',
        'source': source,
        'source-layer': 'edge',
        'filter': const ['==', ['get', 'n'], -1],
        'layout': {'line-cap': 'round', 'line-join': 'round'},
        'paint': {
          'line-color': _hex(tokens.lineUnridden),
          'line-width': _width(_soloUnridden),
        },
      },
      // 예정 점선. 그 밖(파랑) 위에 JR(녹색)이고 탄 선(폐선 포함)보다 아래다
      for (final (id, color) in [(plannedOtherLayer, tokens.linePlanned), (plannedJrLayer, tokens.linePlannedJr)])
        {
          'id': '$id$suffix',
          'type': 'line',
          'source': source,
          'source-layer': 'edge',
          'filter': plannedFilter(const {}),
          'layout': {'line-cap': 'round', 'line-join': 'round'},
          'paint': {
            'line-color': _hex(color),
            'line-width': _width(plannedWidths),
            'line-dasharray': plannedDash,
          },
        },
      {
        'id': '$riddenClosedLayer$suffix',
        'type': 'line',
        'source': source,
        'source-layer': 'edge',
        'filter': riddenFilter(const {}, closed: true),
        'layout': {'line-cap': 'round', 'line-join': 'round'},
        'paint': {
          'line-color': _hex(tokens.lineClosedRidden),
          'line-width': _width(_ridden, scale: 0.8),
        },
      },
      // 그 밖(파랑) 위에 JR(녹색). 같은 선로를 함께 쓰는 구간은 한 갈래로만 칠하므로 둘이 겹치지 않는다
      for (final (id, color) in [(riddenOtherLayer, tokens.lineRidden), (riddenJrLayer, tokens.lineRiddenJr)])
        {
          'id': '$id$suffix',
          'type': 'line',
          'source': source,
          'source-layer': 'edge',
          'filter': riddenFilter(const {}, closed: false),
          'layout': {'line-cap': 'round', 'line-join': 'round'},
          'paint': {
            'line-color': _hex(color),
            'line-width': _width(_ridden),
          },
        },
    ];

/// 역 점. 파일마다 같은 층을 둔다. OSM 선에 맞춘 역은 OSM 파일에 있다.
List<Map<String, Object>> _stationDots(String source, String suffix, AppTokens tokens) => [
        {
          'id': '$stationLayer$suffix',
          'type': 'circle',
          'source': source,
          'source-layer': 'station',
          'filter': stationFilter(closed: false),
          'paint': {
            'circle-radius': [
              'interpolate',
              ['linear'],
              ['zoom'],
              9,
              1.5,
              14,
              4,
            ],
            'circle-color': _hex(tokens.surface),
            'circle-stroke-color': _hex(tokens.lineUnridden),
            'circle-stroke-width': 1,
            'circle-opacity': _stationFade,
            'circle-stroke-opacity': _stationFade,
          },
        },
        {
          'id': '$stationClosedLayer$suffix',
          'type': 'circle',
          'source': source,
          'source-layer': 'station',
          'minzoom': 11.5,
          'filter': stationFilter(closed: true),
          'paint': {
            'circle-radius': 3,
            'circle-color': _hex(tokens.surface),
            'circle-stroke-color': _hex(tokens.lineClosedUnridden),
            'circle-stroke-width': 1,
            'circle-opacity': _closedStationFade,
            'circle-stroke-opacity': _closedStationFade,
          },
        },
    ];

/// 갈래의 색. 폐선은 빨강, 그 밖은 파랑, JR은 녹색이다
Color _toneColor(String tone, AppTokens tokens) => switch (tone) {
      'jr' => tokens.lineRiddenJr,
      'closed' => tokens.lineClosedRidden,
      _ => tokens.lineRidden,
    };

/// 탄 점 원 층 여섯(상태 × 갈래). 지나감은 바탕색 가운데에 색 테, 밟음은 색으로 꽉 찬 원이다 (DESIGN §5.3).
/// 크기·테는 그 자리의 바탕 원과 같다
List<Map<String, Object>> _markCircles({
  required String base,
  required String source,
  required String sourceLayer,
  required String suffix,
  required Object radius,
  required Object stroke,
  required AppTokens tokens,
  Object? opacity,
  double? minzoom,
}) =>
    [
      for (final state in markStates)
        for (final tone in markTones)
          {
            'id': '${markLayer(base, state, tone)}$suffix',
            'type': 'circle',
            'source': source,
            'source-layer': sourceLayer,
            'minzoom': ?minzoom,
            'filter': _emptyMarks[markLayer(base, state, tone)]!,
            'paint': {
              'circle-radius': radius,
              'circle-color': _hex(state == StationMark.stepped ? _toneColor(tone, tokens) : tokens.surface),
              'circle-stroke-color': _hex(_toneColor(tone, tokens)),
              'circle-stroke-width': stroke,
              if (opacity != null) ...{'circle-opacity': opacity, 'circle-stroke-opacity': opacity},
            },
          },
    ];

/// 반반 표식 층 넷. 왼쪽 녹색·오른쪽 파랑의 그림(그림마다 크기 둘)을 바탕 원과 같은 크기로 띄운다.
/// [radius]는 바탕 원의 z9·z14 반지름이다. 그림 크기는 배율 [splitTierZoom]에서 큰 그림으로 바뀌고,
/// 그 사이는 바탕 원 반지름에 테를 더한 바깥 반지름을 그림의 바깥 반지름으로 나눈 비율로 늘이고 줄인다.
/// [one]이면(통합 노드) 지금 승강장이 하나뿐인 환승역의 폐선 끈 통합 노드(`one` 1)는 일반 역 그림([stationSplitTiers])을 일반 역 점 크기([oneRadius])로 띄운다
List<Map<String, Object>> _splitLayers({
  required String Function(String code) id,
  required String kind,
  required String source,
  required String sourceLayer,
  required String suffix,
  required ({SplitTier small, SplitTier large}) tiers,
  required (double, double) radius,
  required Object opacity,
  required bool dark,
  bool one = false,
}) {
  double ratio(double zoom, SplitTier tier, (double, double) radius, ({SplitTier small, SplitTier large}) tiers) {
    final (r9, r14) = radius;
    final outer = r9 + (r14 - r9) * ((zoom - 9) / 5).clamp(0, 1) + tiers.small.stroke;
    return double.parse((outer / (tier.radius + tier.stroke)).toStringAsFixed(4));
  }

  Object size(double zoom, SplitTier Function(({SplitTier small, SplitTier large}) tiers) tier) => one
      ? _ifOne(ratio(zoom, tier(stationSplitTiers), oneRadius, stationSplitTiers), ratio(zoom, tier(tiers), radius, tiers))
      : ratio(zoom, tier(tiers), radius, tiers);
  Object image(String code, {required bool large}) => one
      ? _ifOne(splitImage('station', code, large: large, dark: dark), splitImage(kind, code, large: large, dark: dark))
      : splitImage(kind, code, large: large, dark: dark);
  return [
    for (final code in splitCodes)
      {
        'id': '${id(code)}$suffix',
        'type': 'symbol',
        'source': source,
        'source-layer': sourceLayer,
        'filter': _emptyMarks[id(code)]!,
        'layout': {
          'icon-image': [
            'step',
            ['zoom'],
            image(code, large: false),
            splitTierZoom,
            image(code, large: true),
          ],
          'icon-size': [
            'interpolate',
            ['linear'],
            ['zoom'],
            9,
            size(9, (t) => t.small),
            splitTierZoom - 0.001,
            size(splitTierZoom, (t) => t.small),
            splitTierZoom,
            size(splitTierZoom, (t) => t.large),
            14,
            size(14, (t) => t.large),
          ],
          // 지도를 돌려도 왼쪽이 늘 JR이다
          'icon-rotation-alignment': 'viewport',
          'icon-pitch-alignment': 'viewport',
          'icon-allow-overlap': true,
          'icon-ignore-placement': true,
        },
        'paint': {'icon-opacity': opacity},
      },
  ];
}

List<Map<String, Object>> _stationMarks(String source, String suffix, AppTokens tokens) => [
        // 통과는 뚫린 원, 승하차와 방문은 꽉 찬 원이다. 폐역은 빨강, JR은 녹색, 그 밖은 파랑, 둘 다면 반반이다 (DESIGN §5.3)
        ..._markCircles(
          base: stationMarkBase,
          source: source,
          sourceLayer: 'station',
          suffix: suffix,
          radius: const ['interpolate', ['linear'], ['zoom'], 9, 2, 14, 5],
          stroke: 1.5,
          opacity: _stationFade,
          tokens: tokens,
        ),
        ..._splitLayers(
          id: stationSplitLayer,
          kind: 'station',
          source: source,
          sourceLayer: 'station',
          suffix: suffix,
          tiers: stationSplitTiers,
          radius: (2, 5),
          opacity: _stationFade,
          dark: isDarkMapTokens(tokens),
        ),
        _stationNameLayer(source, '$stationNameLayer$suffix', stationLabelMinZoom, stationNameFilter(showClosed: true), tokens),
        // 단독 보기의 타일 이름 층. z10 미만은 GeoJSON([soloStationLabelLayer])이 맡고 z10부터 여기서 이어받는다 (10-2회차 A2)
        _stationNameLayer(source, '$stationSoloNameLayer$suffix', soloTileMinZoom, noneFilter, tokens),
    ];

/// 역 이름 층 하나. 일반 층과 단독 보기 층이 배율·필터만 다르고 같은 꼴이다
Map<String, Object> _stationNameLayer(String source, String id, double minzoom, List<Object> filter, AppTokens tokens) =>
        {
          'id': id,
          'type': 'symbol',
          'source': source,
          'source-layer': 'station',
          'minzoom': minzoom,
          'filter': filter,
          'layout': {
            'text-field': [
              'coalesce',
              ['get', LocaleSettings.currentLocale.languageCode],
              ['get', 'ja'],
            ],
            'text-font': ['Noto Sans Regular'],
            'text-size': 11,
            'text-offset': [0, 0.9],
            'text-anchor': 'top',
            // 이름이 겹치면 지금 역 이름이 먼저 자리를 잡는다. 폐역(都電 岩本町)이 현행 역(都営 岩本町)의 이름을 가리지 않게 (11회차 시뮬레이터 시험)
            'symbol-sort-key': ['get', 'closed'],
          },
          'paint': {
            // 폐역은 노드뿐 아니라 이름도 현행과 확연히 구분되게 흐리다 (사용자 지시)
            'text-color': [
              'case',
              ['==', ['get', 'closed'], 1],
              _hex(tokens.lineClosedUnridden),
              _hex(tokens.text),
            ],
            'text-opacity': [
              'case',
              ['==', ['get', 'closed'], 1],
              0.75,
              1,
            ],
            'text-halo-color': _hex(tokens.land),
            'text-halo-width': 1.2,
          },
        };

/// 연결선은 선로 위, 역 점 아래에 굵기 1의 글자색(`text`) 실선으로 그리고, 바로 아래에 굵기 2의 바탕색(`surface`) 테두리를 깐다.
/// 라이트·다크 모두 선로와 지도 바탕 어디에서나 또렷하고, 주황 점선인 간접 환승선과 갈린다. 폐선 연결선은 둘 다 불투명도 0.6이다.
/// 선로 아래에 두면 굵은 탄 선에 묻혀 통합 노드와 승강장이 끊겨 보였다. 기록과 무관한 표시다 (§7.5)
List<Map<String, Object>> _spokes(AppTokens tokens) => [
      for (final (id, color, width) in [(spokeCasingLayer, tokens.surface, 2), (spokeLayer, tokens.text, 1)])
        {
          'id': id,
          'type': 'line',
          'source': 'rail',
          'source-layer': 'spoke',
          'minzoom': platformMinZoom,
          'layout': {'line-cap': 'round'},
          'paint': {
            'line-color': _hex(color),
            'line-width': width,
            'line-opacity': ['case', ['==', ['get', 'closed'], 1], 0.6, 1],
          },
        },
    ];

/// 간접 환승(徒歩連絡) 연결선. 서로 다른 역 점 사이를 주황 점선으로 잇는다 (§7.5, 사용자 결정 2026-11-08).
/// 끝이 OSM 선 위 역 점인 선은 rail-osm에 있다(ODbL 분리). 두 파일의 층은 모양과 필터가 같다
List<Map<String, Object>> _walks(AppTokens tokens, [String source = 'rail', String suffix = '']) => [
      {
        'id': '$walkLayer$suffix',
        'type': 'line',
        'source': source,
        'source-layer': 'walk',
        'minzoom': 11,
        'layout': {'line-cap': 'round'},
        'paint': {
          'line-color': _hex(tokens.walkTransfer),
          'line-width': 1.5,
          'line-dasharray': const [1, 2],
          'line-opacity': ['case', ['==', ['get', 'closed'], 1], 0.35, 0.9],
        },
      },
    ];

List<Map<String, Object>> _transfer(AppTokens tokens) => [
      {
        'id': platformLayer,
        'type': 'circle',
        'source': 'rail',
        'source-layer': 'platform',
        'minzoom': platformMinZoom,
        'paint': {
          // 환승역의 승강장 점은 보통 역 점보다 작고, 통합 노드는 크다 (목업 C, 사용자 결정 2026-11-07)
          'circle-radius': ['interpolate', ['linear'], ['zoom'], 13, 2.0, 16, 2.8],
          'circle-color': _hex(tokens.surface),
          'circle-stroke-color': [
            'case',
            ['==', ['get', 'closed'], 1],
            _hex(tokens.lineClosedUnridden),
            _hex(tokens.lineUnridden),
          ],
          'circle-stroke-width': 1,
          'circle-opacity': ['case', ['==', ['get', 'closed'], 1], 0.6, 1],
          'circle-stroke-opacity': ['case', ['==', ['get', 'closed'], 1], 0.6, 1],
        },
      },
      // 승강장 노드의 탄 표시는 승강장 바탕 점 바로 위·통합 노드 아래에 두어 가까운 승강장 점이 통합 노드 반반 고리를 가리지 않게 한다
      ..._markCircles(
        base: platformMarkBase,
        source: 'rail',
        sourceLayer: 'platformmark',
        suffix: '',
        radius: const ['interpolate', ['linear'], ['zoom'], 13, 2.4, 16, 3.2],
        stroke: 1.5,
        minzoom: platformMinZoom,
        tokens: tokens,
      ),
      {
        'id': hubNodeLayer,
        'type': 'circle',
        'source': 'rail',
        'source-layer': 'hubnode',
        'paint': {
          'circle-radius': _hubRadius(2.8, hubNodeMaxRadius),
          'circle-color': _hex(tokens.surface),
          'circle-stroke-color': [
            'case',
            ['==', ['get', 'closed'], 1],
            _hex(tokens.lineClosedUnridden),
            _hex(tokens.lineUnridden),
          ],
          // 일반 역 점 크기(`one` 1)면 테도 일반 역 점과 같다
          'circle-stroke-width': _ifOne(1, hubNodeStroke),
          'circle-opacity': _stationFade,
          'circle-stroke-opacity': _stationFade,
        },
      },
      // 탄 환승역은 통합 노드 자리에 같은 크기의 원(지나감은 색 테, 밟음은 꽉 찬 원)이나 반반 표식으로 덧그린다 (DESIGN §5.3·§7.5)
      ..._markCircles(
        base: hubMarkBase,
        source: 'rail',
        sourceLayer: 'hubnode',
        suffix: '',
        radius: _hubRadius(2.8, 7),
        // 일반 역 점 크기(`one` 1)면 테도 일반 역 탄 표시와 같다
        stroke: _ifOne(1.5, 2),
        opacity: _hubFade,
        tokens: tokens,
      ),
      ..._splitLayers(
        id: hubSplitLayer,
        kind: 'hub',
        source: 'rail',
        sourceLayer: 'hubnode',
        suffix: '',
        tiers: hubSplitTiers,
        radius: (2.8, 7),
        opacity: _hubFade,
        dark: isDarkMapTokens(tokens),
        one: true,
      ),
    ];

/// 환승역 이름과 원 자리 차단 층. 역 점·이름([_stationMarks], rail·rail-osm 둘 다)보다 위에 둔다.
/// 지도 엔진은 위 층의 기호부터 자리를 잡으므로 위에서부터 원 자리 차단 > 환승역 이름 > 일반 역 이름 차례가 된다.
/// 차단 층이 이름보다 아래면 이웃 환승역 이름(新宿–代々木, 단독 보기 z11 五反田–目黒)이 서로의 원 위에 먼저 앉아
/// 자리가 뒤바뀐 듯 보였다. 원 자리를 모두 먼저 막고 이름은 그 둘레에만 놓는다 (14회차)
List<Map<String, Object>> _hubNames(AppTokens tokens) => [
      _hubNameLayer(hubNameLayer, stationLabelMinZoom, transferFilter(showClosed: true, names: true), tokens),
      // 단독 보기의 환승역 이름(z10+). z10 미만은 GeoJSON([soloStationLabelLayer])이 맡는다 (10-2회차 A2)
      _hubNameLayer(hubSoloNameLayer, soloTileMinZoom, noneFilter, tokens),
      _hubCircleBlocker(hubCircleBlockerLayer, null, null),
      _hubCircleBlocker(hubSoloCircleBlockerLayer, soloTileMinZoom, noneFilter),
    ];

/// 통합 노드 원 자리만큼 투명한 그림을 놓아 다른 기호(일반 역 이름)가 그 자리에 오지 못하게 한다. 글자는 없다.
/// 필터와 배율은 원을 그리는 [hubNodeLayer]와 같다(단독 보기 짝은 [noneFilter]·[soloTileMinZoom]에서 시작해 화면이 바꾼다)
Map<String, Object> _hubCircleBlocker(String id, double? minzoom, List<Object>? filter) => {
      'id': id,
      'type': 'symbol',
      'source': 'rail',
      'source-layer': 'hubnode',
      'minzoom': ?minzoom,
      'filter': ?filter,
      'layout': {
        'icon-image': hubBlockerImage,
        // 그림은 반지름 [hubNodeMaxRadius]에 테 두께를 더한 지름이다. 원 반지름 보간(z9 2.8 → z14 7, `one` 1이면 일반 역 점 1.5 → 4)을 그대로 따른다
        'icon-size': [
          'interpolate',
          ['linear'],
          ['zoom'],
          9,
          _ifOne(oneRadius.$1 / hubNodeMaxRadius, 2.8 / hubNodeMaxRadius),
          14,
          _ifOne(oneRadius.$2 / hubNodeMaxRadius, 1),
        ],
        'icon-allow-overlap': true,
        'icon-ignore-placement': false,
        'icon-padding': 0,
      },
    };

/// 환승역 이름 층 하나. 일반 층과 단독 보기 층이 배율·필터만 다르고 같은 꼴이다
Map<String, Object> _hubNameLayer(String id, double minzoom, List<Object> filter, AppTokens tokens) =>
      {
        'id': id,
        'type': 'symbol',
        'source': 'rail',
        'source-layer': 'hubnode',
        'minzoom': minzoom,
        'filter': filter,
        'layout': {
          'text-field': [
            'coalesce',
            ['get', LocaleSettings.currentLocale.languageCode],
            ['get', 'ja'],
          ],
          'text-font': ['Noto Sans Regular'],
          'text-size': 11,
          // 커진 통합 노드(반지름 7, 테 2)와 겹치지 않게 원 둘레에서 띄운다. 아래가 막히면 위·왼쪽·오른쪽으로 비켜
          // 이웃 환승역(新宿–新宿三丁目, 東京–大手町)끼리 서로 밀어내지 않는다 (13회차 재검증)
          'text-variable-anchor': ['top', 'bottom', 'left', 'right'],
          // z14 원 반지름 9px(테 포함)+글자 여백 2px = 11px. 1.15em(12.65px)이면 제 원 차단 그림에 닿지 않는다 (14회차)
          'text-radial-offset': 1.15,
          // 폐역은 뒤로, 같은 갈래에서는 노드가 많은 큰 환승역이 먼저 자리를 잡는다(작은 값이 먼저).
          // 작은 환승역(新宿三丁目)이 큰 환승역(新宿)을 밀어내던 것 (13회차 재검증)
          'symbol-sort-key': [
            '+',
            ['*', ['coalesce', ['get', 'closed'], 0], 100000],
            ['-', ['length', ['coalesce', ['get', 'nodes'], '']]],
          ],
        },
        'paint': {
          'text-color': [
            'case',
            ['==', ['get', 'closed'], 1],
            _hex(tokens.lineClosedUnridden),
            _hex(tokens.text),
          ],
          'text-opacity': ['case', ['==', ['get', 'closed'], 1], 0.75, 1],
          'text-halo-color': _hex(tokens.land),
          'text-halo-width': 1.2,
        },
      };

List<Map<String, Object>> _markers(String source, String suffix, AppTokens tokens) => [
      for (final (id, image) in const [(markerLayer, markerImage), (markerRiddenLayer, markerRiddenImage)])
        {
          'id': '$id$suffix',
          'type': 'symbol',
          'source': source,
          'source-layer': 'marker',
          'minzoom': 9,
          'filter': markerFilter(const {}),
          'layout': {
            'icon-image': image,
            'icon-rotate': ['get', 'bearing'],
            'icon-rotation-alignment': 'map',
            'icon-anchor': 'bottom',
            'icon-allow-overlap': true,
            'icon-ignore-placement': true,
          },
        },
    ];

/// 단독 보기 저배율(z5~z10 미만) 역 점과 이름표. 타일에 역이 없는 배율에서도 긴 노선의 역을 보여 준다 (10-2회차 A2).
List<Map<String, Object>> _soloLabelLayers(AppTokens tokens) => [
      {
        'id': soloStationDotLayer,
        'type': 'circle',
        'source': soloLabelsSource,
        'minzoom': soloStationLabelMinZoom,
        'maxzoom': 9.5,
        // 저배율에서는 양 끝 역 점만 찍어 긴 노선(東海道本線 등)이 구슬처럼 뭉치지 않게 하고, 중간 역 점은 타일이 뜨는 z9.5부터 그린다
        'filter': ['==', ['get', 'rank'], 0],
        'layout': {'visibility': 'none'},
        'paint': {
          'circle-radius': 3.0,
          'circle-color': _hex(tokens.surface),
          'circle-stroke-color': [
            'case',
            ['==', ['get', 'closed'], 1],
            _hex(tokens.lineClosedUnridden),
            _hex(tokens.lineUnridden),
          ],
          'circle-stroke-width': 1.2,
        },
      },
      {
        'id': soloStationLabelLayer,
        'type': 'symbol',
        'source': soloLabelsSource,
        'minzoom': soloStationLabelMinZoom,
        'maxzoom': soloTileMinZoom,
        'layout': {
          'visibility': 'none',
          'text-field': ['get', 'name'],
          'text-font': ['Noto Sans Regular'],
          'text-size': 11,
          'text-offset': [0, 0.9],
          'text-anchor': 'top',
          'symbol-sort-key': ['get', 'rank'],
        },
        'paint': {
          'text-color': [
            'case',
            ['==', ['get', 'closed'], 1],
            _hex(tokens.lineClosedUnridden),
            _hex(tokens.text),
          ],
          'text-opacity': [
            'case',
            ['==', ['get', 'closed'], 1],
            0.75,
            1,
          ],
          'text-halo-color': _hex(tokens.land),
          'text-halo-width': 1.2,
        },
      },
    ];

/// 일반 지도(도로·건물)의 가림막 층. 내장 배경의 `outside`(일본 육지를 약 5km 넓힌 구멍 밖 온 세계)를 바다 색으로 칠해
/// 온라인 배경의 외국·실효 지배 밖 섬(北方領土·竹島)의 도로와 건물을 덮는다 (DESIGN §7.2, tools/gen_base_outside.py)
const outsideMaskLayer = 'japan-outside';

/// 온라인 배경(OpenMapTiles `water`)의 바다 면을 긋기 시작하는 배율. 그 아래 바다 면은 일반화되어 魚釣島(4.3km²) 같은 작은 섬을 덮는다.
/// 바탕(`land` 배경)이 이미 바다 색이라, 그 아래는 호수·강만 긋는 [inlandWaterLayer]가 대신한다 (DESIGN §7.2)
const oceanMinZoom = 8.0;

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

/// 도로 굵기. 철도선(미승 [_unridden], 탑승 [_ridden])보다 옅은 종이색이라 굵어도 선로를 누르지 않는다.
/// 처음 보이는 배율에서 가늘게 시작해 거리 배율(z17.5)에서 길 폭이 된다
List<Object> _roadWidth(List<(num, num)> stops) => [
      'interpolate',
      ['linear'],
      ['zoom'],
      for (final (zoom, width) in stops) ...[zoom, width],
    ];

/// 처음 보이는 배율에서 0.5만큼 서서히 나타난다. 터널은 흐리게 둔다
List<Object> _roadOpacity(num minzoom, {num normal = 0.9}) => [
      'interpolate',
      ['linear'],
      ['zoom'],
      minzoom,
      0,
      minzoom + 0.5,
      ['case', ['==', ['get', 'brunnel'], 'tunnel'], 0.45, normal],
    ];

/// 도로 한 층. 철도(rail·transit)·삭도·뱃길·경주로·길(path·track)은 고르지 않는다: class를 하나씩 적어 고른다 (DESIGN §7.2 #1)
Map<String, Object> _road(String id, String roadClass, num minzoom, Color color, List<(num, num)> widths, {num opacity = 0.9}) => {
      'id': id,
      'type': 'line',
      'source': 'base',
      'source-layer': 'transportation',
      'minzoom': minzoom,
      'filter': [
        'all',
        ['==', ['geometry-type'], 'LineString'],
        ['==', ['get', 'class'], roadClass],
      ],
      'layout': {'visibility': 'none', 'line-cap': 'round', 'line-join': 'round'},
      'paint': {
        'line-color': _hex(color),
        'line-width': _roadWidth(widths),
        'line-opacity': _roadOpacity(minzoom, normal: opacity),
      },
    };

/// 일반 지도 층: 건물, 작은 길부터 고속도로까지, 가림막. 물 위·도도부현 경계 아래에 둔다. 옛 철도망(타임 슬라이더)과 상관없이 늘 지금 모습이다
List<Map<String, Object>> _standardLayers(AppTokens tokens) => [
      {
        'id': 'base-building',
        'type': 'fill',
        'source': 'base',
        'source-layer': 'building',
        'minzoom': 13,
        'layout': {'visibility': 'none'},
        'paint': {
          'fill-color': _hex(tokens.mapBuilding),
          'fill-outline-color': _hex(tokens.mapBuildingOutline),
          'fill-opacity': const ['interpolate', ['linear'], ['zoom'], 13, 0, 14, 0.85],
        },
      },
      _road('base-road-service', 'service', 14.5, tokens.mapRoadMinor, const [(14.5, 0.3), (15, 0.6), (17.5, 2.6)]),
      _road('base-road-minor', 'minor', 13, tokens.mapRoadMinor, const [(13, 0.4), (14, 0.8), (15, 1.6), (17.5, 4.2)]),
      _road('base-road-tertiary', 'tertiary', 11.5, tokens.mapRoadMinor, const [(11.5, 0.4), (13, 1.0), (15, 2.4), (17.5, 5.2)]),
      _road('base-road-secondary', 'secondary', 10.5, tokens.mapRoadMajor, const [(10.5, 0.4), (12, 0.9), (15, 2.8), (17.5, 6.0)]),
      _road('base-road-primary', 'primary', 9.5, tokens.mapRoadMajor, const [(9.5, 0.4), (11, 0.9), (13, 1.8), (15, 3.2), (17.5, 6.6)]),
      // 테두리는 간선 위에서만 조금 보인다. 고속도로는 z9, 자동차 전용도로는 z10부터
      _road('base-road-trunk-casing', 'trunk', 10, tokens.mapRoadCasing, const [(10, 1.6), (13, 3.2), (15, 5.0), (17.5, 8.8)], opacity: 0.8),
      _road('base-road-motorway-casing', 'motorway', 9, tokens.mapRoadCasing, const [(9, 1.4), (10, 2.0), (13, 3.6), (15, 5.4), (17.5, 9.8)], opacity: 0.8),
      _road('base-road-trunk', 'trunk', 8, tokens.mapRoadExpress, const [(8, 0.4), (10, 1.0), (13, 2.2), (15, 3.6), (17.5, 7.0)]),
      _road('base-road-motorway', 'motorway', 7, tokens.mapRoadExpress, const [(7, 0.5), (10, 1.2), (13, 2.4), (15, 4.0), (17.5, 8.0)]),
      {
        'id': outsideMaskLayer,
        'type': 'fill',
        'source': 'japan',
        'source-layer': 'outside',
        'layout': {'visibility': 'none'},
        'paint': {'fill-color': _hex(tokens.water)},
      },
    ];

/// 온라인 배경. 내장 배경 위에 호수와 강을 더하고, 일반 지도면 도로와 건물도 더한다. 시험 빌드는 닿지 않는 주소를 넣어 인터넷이 끊긴 지도를 확인한다.
///
/// 내장 배경이 없을 때의 대역이 아니다: 온라인 지도의 육지와 경계는 영토 표시 규칙과 어긋날 수 있어
/// 그때는 쓰지 않고 빈 바탕에 선로만 그린다 (9회차 결정 4-7).
const _onlineBase = String.fromEnvironment(
  'NORIORI_ONLINE_BASE',
  defaultValue: 'https://tiles.openfreemap.org/planet',
);

/// 지도 스타일. 색은 토큰에서만 온다. 온라인 배경이 없어도 선로는 보인다 (ARCHITECTURE §2.6).
///
/// 육지와 도도부현 경계는 내장 배경([baseTiles])에서만 온다. 내장 배경이 없으면 온라인으로 넘어가지 않고
/// 빈 바탕이다. 일반 지도 층([standardMapLayers])도 내장 배경이 있을 때만 든다: 가림막이 내장 배경에 있다.
/// 지도 스타일 선택(플레인·일반)은 여기 넘기지 않는다. 바꿀 때 스타일을 다시 싣지 않고 층 보임만 바꾼다
String railStyle({
  required String tiles,
  String? osmTiles,
  String? baseTiles,
  String? glyphs,
  required AppTokens tokens,
}) =>
    jsonEncode({
      'version': 8,
      'glyphs': glyphs == null
          ? 'https://tiles.openfreemap.org/fonts/{fontstack}/{range}.pbf'
          : 'file://$glyphs',
      'sources': {
        if (baseTiles != null) 'base': {'type': 'vector', 'url': _onlineBase},
        // 선형 출처 표시(data/source/geometry/LICENSE.md). OSM 선형은 rail-osm에만 있다
        'rail': {
          'type': 'vector',
          'url': 'pmtiles://file://$tiles',
          'attribution': '「国土数値情報（鉄道データ）」（国土交通省）を加工して作成 / 「国土地理院最適化ベクトルタイル（鉄道中心線）」を加工して作成',
        },
        if (osmTiles != null)
          'rail-osm': {
            'type': 'vector',
            'url': 'pmtiles://file://$osmTiles',
            'attribution': '© OpenStreetMap contributors',
          },
        if (baseTiles != null) 'japan': {'type': 'vector', 'url': 'pmtiles://file://$baseTiles'},
        soloLabelsSource: {'type': 'geojson', 'data': emptyGeoJson},
      },
      'layers': [
        {
          'id': 'land',
          'type': 'background',
          'paint': {'background-color': _hex(baseTiles == null ? tokens.land : tokens.water)},
        },
        // 내장 배경이 먼저 깔리고 온라인 배경은 그 위에 호수와 강을 더한다 (DESIGN §13)
        if (baseTiles != null) ...[
          {
            'id': 'japan-land',
            'type': 'fill',
            'source': 'japan',
            'source-layer': 'land',
            'paint': {'fill-color': _hex(tokens.land)},
          },
          // 히트맵은 한 색의 진하기 네 단계다. 확대하면 선로가 보이도록 사라진다 (DESIGN §7.2)
          for (final (level, opacity) in heatLevels.indexed)
            {
              'id': '$heatLayer$level',
              'type': 'fill',
              'source': 'japan',
              'source-layer': 'pref',
              'maxzoom': heatMaxZoom,
              'filter': heatFilter(const {}),
              'paint': {'fill-color': _hex(tokens.lineRidden), 'fill-opacity': opacity},
            },
          // 온라인 배경의 바다(class ocean)는 [oceanMinZoom]부터 긋는다. 그 아래 바다 면은 일반화되어 작은 섬을 덮는다
          // (z6 바다 면이 魚釣島를 덮어 센카쿠가 z8 넘어서야 보임, iOS 실화면 2026-12-20). 바탕이 이미 바다 색이라 빼도 같은 색이다
          {
            'id': inlandWaterLayer,
            'type': 'fill',
            'source': 'base',
            'source-layer': 'water',
            'maxzoom': oceanMinZoom,
            'filter': ['!=', ['get', 'class'], 'ocean'],
            'paint': {'fill-color': _hex(tokens.water)},
          },
          {
            'id': 'water',
            'type': 'fill',
            'source': 'base',
            'source-layer': 'water',
            'minzoom': oceanMinZoom,
            'paint': {'fill-color': _hex(tokens.water)},
          },
          // 일반 지도의 도로·건물과 가림막. 꺼진 채로 넣고 화면이 켠다 (DESIGN §7.2)
          ..._standardLayers(tokens),
          // 주변국 땅. 불투명이라 온라인 배경의 외국 도로·건물·호수를 덮는다. 테두리(국경선·해안선)는 긋지 않는다
          {
            'id': foreignLandLayer,
            'type': 'fill',
            'source': 'japan',
            'source-layer': 'foreign',
            'paint': {'fill-color': _hex(tokens.mapForeignLand)},
          },
          {
            'id': 'pref-border',
            'type': 'line',
            'source': 'japan',
            'source-layer': 'border',
            'paint': {
              'line-color': _hex(tokens.lineClosedUnridden),
              'line-width': 0.6,
              'line-opacity': [
                'interpolate',
                ['linear'],
                ['zoom'],
                3.5,
                0.15,
                6,
                0.7,
              ],
            },
          },
        ],
        ..._walks(tokens),
        if (osmTiles != null) ..._walks(tokens, 'rail-osm', osmSuffix),
        ..._railLayers('rail', '', tokens),
        if (osmTiles != null) ..._railLayers('rail-osm', osmSuffix, tokens),
        // 연결선은 선로(rail·rail-osm) 위, 역 점 아래다 (§7.5)
        ..._spokes(tokens),
        ..._stationDots('rail', '', tokens),
        ..._transfer(tokens),
        if (osmTiles != null) ..._stationDots('rail-osm', osmSuffix, tokens),
        // 위치 미확인 구간은 짧게 사라지는 꼬리만 남긴다 (DESIGN §7.3)
        ..._markers('rail', '', tokens),
        if (osmTiles != null) ..._markers('rail-osm', osmSuffix, tokens),
        ..._stationMarks('rail', '', tokens),
        if (osmTiles != null) ..._stationMarks('rail-osm', osmSuffix, tokens),
        ..._hubNames(tokens),
        ..._soloLabelLayers(tokens),
      ],
    });
