import 'dart:convert';
import 'dart:ui' show Color;

import 'package:noriori_core/noriori_core.dart' show StationMark, StationPaints;

import '../../app/settings_providers.dart' show MapStyleChoice;
import '../../app/theme/tokens.dart';
import '../../i18n/strings.g.dart';
import 'foreign_borders.g.dart';
import 'map_filters.dart';
import 'map_layer_ids.dart';
import 'place_labels.g.dart';
import 'relief_islets.g.dart';

export 'map_filters.dart';
export 'map_layer_ids.dart';

/// 역 이름표가 보이기 시작하는 배율. 단독 보기를 맞출 때 이 배율 아래면 이름표 폭을 셈하지 않는다 (F5 2026-12-07)
const stationLabelMinZoom = 9.5;

/// 폐역 이름이 보이기 시작하는 배율 (DESIGN §7.2)
const closedNameMinZoom = 13.0;

/// 승차 선을 따라 놓는 투명 아이콘의 한 변이자 간격 ([rideBlockerLayer])
const rideBlockerSize = 9.0;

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

/// 「곧 탈 구간」 흐린 실선 (DESIGN §5.5). 모든 줌에서 미승 선(전국·단독 보기 중 굵은 쪽)보다 0.2 이상 굵고 탄 선보다는 가늘다.
const plannedWidths = [1.6, 2.0, 2.4, 3.4, 4.6];

/// 폐선은 현행보다 흐리지만 전국 화면에서 보일 만큼은 굵다. 켜고 끄는 차이가 보여야 한다.
const _closedUnridden = [1.0, 1.3, 1.6, 2.2, 3.2];

/// 단독 보기의 미승 현행선. 노선 하나만 남는 화면이라 도도부현 경계선보다 굵어야 보인다. 폐선 이상, 탄 선 이하다.
/// 전국 굵기(_unridden)로는 긴 노선(常磐線·上越新幹線)이 경계선과 구별되지 않았다 (기기 순회 2026-11-26)
const _soloUnridden = [1.4, 1.8, 2.0, 2.6, 3.6];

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

const platformMinZoom = 13.0;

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

/// 아무것도 칠하지 않은 탄 점 필터. 스타일의 처음 값이다
final _emptyMarks = markFilters(const StationPaints(), showClosed: true);

/// 선로 층. 선로가 두 파일(rail·rail-osm)로 나뉘어도 쌓는 차례는 파일이 아니라 뜻을 따른다: 안 탄 폐선 < 미승 현행 < 곧 탈 구간 < 탄 폐선 <
/// 탄 선. 파일마다 한 벌씩 통째로 쌓으면 rail-osm의 폐선 점선이 rail의 곧 탈 선과 탄 선을 덮는다(高島町–桜木町, 2026-12-22)
List<Map<String, Object>> _railStack(List<(String, String)> files, AppTokens tokens) {
  final stacks = [for (final (source, suffix) in files) _railLayers(source, suffix, tokens)];
  return [
    for (var level = 0; level < stacks.first.length; level++)
      for (final stack in stacks) stack[level],
  ];
}

/// 파일 하나의 선로 층. 아래에서 위로이고, 두 파일이 같은 차례라야 한다([_railStack])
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
      // 곧 탈 구간 흐린 실선. 그 밖(파랑) 위에 JR(녹색)이고 탄 선(폐선 포함)보다 아래다
      for (final (id, color) in [(plannedOtherLayer, tokens.mapLinePlanned), (plannedJrLayer, tokens.mapLinePlannedJr)])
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
        _stationNameLayer(source, '$stationNameLayer$suffix', stationLabelMinZoom, stationNameFilter(showClosed: true, closed: false), tokens),
        // 단독 보기의 타일 이름 층. z10 미만은 GeoJSON([soloStationLabelLayer])이 맡고 z10부터 여기서 이어받는다 (10-2회차 A2)
        _stationNameLayer(source, '$stationSoloNameLayer$suffix', soloTileMinZoom, noneFilter, tokens),
    ];

/// 폐역 이름과 승차 선 자리 차단 층. 지금 역 이름([_stationMarks])보다 아래에 두어 지도 엔진이 자리를 잡는 차례가
/// 지금 역 이름 > 승차 선 > 폐역 이름이 되게 한다. 폐역 이름은 곧 탈 선·탄 선에 겹치면 역 점의 다른 쪽으로 비키고, 네 쪽이 다 막히면 숨는다
List<Map<String, Object>> _closedNames(List<(String, String)> files, AppTokens tokens) => [
      for (final (source, suffix) in files)
        _stationNameLayer(source, '$stationClosedNameLayer$suffix', closedNameMinZoom,
            stationNameFilter(showClosed: true, closed: true), tokens, dodge: true),
      for (final (source, suffix) in files)
        for (final line in rideLineLayers) _rideBlocker(source, '${rideBlockerLayer(line)}$suffix'),
    ];

/// 승차 선 하나를 따라 투명 아이콘을 촘촘히 놓는다. 아이콘은 가장 굵은 승차 선보다 조금 넓다
Map<String, Object> _rideBlocker(String source, String id) => {
      'id': id,
      'type': 'symbol',
      'source': source,
      'source-layer': 'edge',
      'minzoom': closedNameMinZoom,
      'filter': plannedFilter(const {}),
      'layout': const {
        'symbol-placement': 'line',
        'symbol-spacing': rideBlockerSize,
        'icon-image': hubBlockerImage,
        'icon-size': rideBlockerSize / (2 * (hubNodeMaxRadius + hubNodeStroke)),
        'icon-allow-overlap': true,
        'icon-ignore-placement': false,
        'icon-padding': 0,
      },
    };

/// 역 이름 층 하나. 일반 층과 단독 보기 층이 배율·필터만 다르고 같은 꼴이다. [dodge]면 아래가 막혔을 때 오른쪽·왼쪽·위로 비킨다
Map<String, Object> _stationNameLayer(String source, String id, double minzoom, List<Object> filter, AppTokens tokens, {bool dodge = false}) =>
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
            if (dodge) ...{
              'text-variable-anchor': ['top', 'right', 'left', 'bottom'],
              'text-radial-offset': 0.9,
              // 비킬 자리가 늘어난 만큼 폐역 이름이 빽빽해지지 않게 서로 더 띄운다
              'text-padding': 4,
            } else ...{
              'text-offset': [0, 0.9],
              'text-anchor': 'top',
            },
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

/// 온라인 배경(OpenMapTiles `water`)의 바다 면을 긋기 시작하는 배율. 그 아래 바다 면은 일반화되어 魚釣島(4.3km²) 같은 작은 섬을 덮는다.
/// 바탕(`land` 배경)이 이미 바다 색이라, 그 아래는 호수·강만 긋는 [inlandWaterLayer]가 대신한다 (DESIGN §7.2)
const oceanMinZoom = 8.0;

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

/// 그 지도 스타일에서 보이는 층인가. 플레인 ⊂ 일반 ⊂ 지형으로 쌓인다. 늘 보이는 층은 여기 묻지 않는다
bool mapLayerShown(String id, MapStyleChoice style) => switch (style) {
      MapStyleChoice.plain => false,
      MapStyleChoice.standard => standardMapLayers.contains(id),
      MapStyleChoice.terrain => standardMapLayers.contains(id) || terrainMapLayers.contains(id),
    };

/// 산 음영의 세기. 넓게 볼 때(히트맵 z9.5 미만)는 약하게 두어 히트맵과 도도부현 경계가 먼저 보이고, 중간 배율에서 가장 또렷하다가
/// 도심 배율(z12~15)에서 사라져 건물·도로·선로를 어지럽히지 않는다. 매립지의 고도 잡음도 이 배율에서 드러난다
const _reliefStrength = ['interpolate', ['linear'], ['zoom'], 4, 0.32, 7, 0.45, 9.5, 0.55, 11, 0.5, 12.5, 0.24, 14, 0.06, 15, 0];

/// 숲의 진하기. 산 음영과 같이 도심 배율에서 옅어진다
const _woodOpacity = ['interpolate', ['linear'], ['zoom'], 7, 0, 8.5, 0.9, 12, 0.9, 14, 0.5, 15.5, 0.25];

/// 고도 색의 진하기. 산 음영과 같이 도심 배율에서 사라진다
const _heightOpacity = ['interpolate', ['linear'], ['zoom'], 9.5, 0.85, 12, 0.6, 14, 0.15, 15, 0];

/// 해발(m)마다의 고도 색. 평야(60m 아래)와 바다 밑은 비워 땅 색이 그대로 보인다
List<Object> _heightColor(AppTokens tokens) => [
      'interpolate',
      ['linear'],
      ['elevation'],
      60,
      _clear(tokens.mapHeightLow),
      250,
      _hex(tokens.mapHeightLow),
      900,
      _hex(tokens.mapHeightMid),
      1700,
      _hex(tokens.mapHeightHigh),
      2600,
      _hex(tokens.mapHeightPeak),
    ];

/// 같은 색의 투명한 끝. 검은 투명색과 섞이면 산기슭이 탁해진다
String _clear(Color c) => 'rgba(${(c.r * 255).round()}, ${(c.g * 255).round()}, ${(c.b * 255).round()}, 0)';

/// 지형 지도의 물 색 한 층. 덧칠하는 층과 출처·배율·고르는 조건이 같다
Map<String, Object> _terrainWater(String id, Map<String, Object> under, AppTokens tokens) => {
      ...under,
      'id': id,
      'layout': {'visibility': 'none'},
      'paint': {'fill-color': _hex(tokens.mapTerrainWater)},
    };

/// [layers]의 물 층마다 바로 위에 지형 지도의 물 색을 끼운다
List<Map<String, Object>> _withTerrainWater(List<Map<String, Object>> layers, AppTokens tokens) => [
      for (final layer in layers) ...[
        layer,
        if (_terrainWaterOver[layer['id']] case final id?) _terrainWater(id, layer, tokens),
      ],
    ];

const _terrainWaterOver = {
  inlandWaterLayer: terrainInlandWaterLayer,
  'water': terrainWaterLayer,
  outsideMaskLayer: terrainMaskLayer,
};

/// 땅 바로 위에 까는 지형: 숲, 고도 색, 산 음영, 바다 가림.
///
/// 고도 타일에는 바다 밑 지형도 들어 있다. [oceanMinZoom]부터는 온라인 배경의 바다(`water`)가 덮지만 그 아래에서는 바다를 긋지 않으므로
/// 지형 지도만 저배율 바다 면을 음영 위에 깐다. 이 면은 일반화되어 5px쯤보다 작은 섬(魚釣島 등)을 덮고 해안을 2px쯤 넘으므로,
/// 그 크기의 섬([reliefIslets])은 땅 색 면으로, 해안은 내장 배경의 땅 가장자리를 따라 그은 가는 땅 색 선으로 되살린다.
/// 선을 땅 안쪽으로 밀거나(line-offset) 굵게 하면 들쭉날쭉한 해안에서 바다 쪽으로 번져 섬이 부푼다(iOS 실화면에서 플레인과 화소 비교, 2026-12-23)
List<Map<String, Object>> _terrainGround(AppTokens tokens) => [
      {
        'id': woodLayer,
        'type': 'fill',
        'source': 'base',
        'source-layer': 'landcover',
        'minzoom': 7,
        'filter': ['==', ['get', 'class'], 'wood'],
        'layout': {'visibility': 'none'},
        'paint': {'fill-color': _hex(tokens.mapWood), 'fill-opacity': _woodOpacity, 'fill-antialias': false},
      },
      {
        'id': heightLayer,
        'type': 'color-relief',
        'source': 'dem',
        'maxzoom': 15,
        'layout': {'visibility': 'none'},
        'paint': {'color-relief-color': _heightColor(tokens), 'color-relief-opacity': _heightOpacity},
      },
      {
        'id': reliefLayer,
        'type': 'hillshade',
        'source': 'dem',
        'maxzoom': 15,
        'layout': {'visibility': 'none'},
        'paint': {
          'hillshade-illumination-direction': 315,
          'hillshade-illumination-anchor': 'map',
          'hillshade-exaggeration': _reliefStrength,
          'hillshade-shadow-color': _hex(tokens.mapReliefShadow),
          'hillshade-highlight-color': _hex(tokens.mapReliefHighlight),
          'hillshade-accent-color': _hex(tokens.mapReliefAccent),
        },
      },
      {
        'id': reliefSeaLayer,
        'type': 'fill',
        'source': 'base',
        'source-layer': 'water',
        'maxzoom': oceanMinZoom,
        'filter': ['==', ['get', 'class'], 'ocean'],
        'layout': {'visibility': 'none'},
        'paint': {'fill-color': _hex(tokens.mapTerrainWater)},
      },
      {
        'id': reliefIsletLayer,
        'type': 'fill',
        'source': _isletSource,
        'maxzoom': oceanMinZoom,
        'filter': ['<', ['zoom'], ['get', 'to']],
        'layout': {'visibility': 'none'},
        'paint': {'fill-color': _hex(tokens.land)},
      },
      {
        'id': reliefCoastLayer,
        'type': 'line',
        'source': 'japan',
        'source-layer': 'land',
        'maxzoom': oceanMinZoom,
        'layout': {'visibility': 'none', 'line-join': 'round'},
        'paint': {'line-color': _hex(tokens.land), 'line-width': 1.2},
      },
    ];

const _isletSource = 'relief-islets';

/// 바다 면이 덮은 작은 섬의 GeoJSON
final Map<String, Object> _isletGeoJson = {
  'type': 'FeatureCollection',
  'features': [
    for (final islet in reliefIslets)
      {
        'type': 'Feature',
        'geometry': {
          'type': 'Polygon',
          'coordinates': [
            [for (var i = 0; i < islet.ring.length; i += 2) [islet.ring[i], islet.ring[i + 1]]],
          ],
        },
        'properties': {'to': islet.to},
      },
  ],
};

/// 강줄기. 호수·강 면과 바다 아래에 깔아, 면이 있는 넓은 강과 하구에서는 면만 보인다. 땅속 물길은 긋지 않는다
Map<String, Object> _waterways(AppTokens tokens) => {
      'id': waterwayLayer,
      'type': 'line',
      'source': 'base',
      'source-layer': 'waterway',
      'minzoom': 8,
      'filter': [
        'all',
        ['in', ['get', 'class'], ['literal', ['river', 'canal']]],
        ['!=', ['get', 'brunnel'], 'tunnel'],
      ],
      'layout': {'visibility': 'none', 'line-cap': 'round', 'line-join': 'round'},
      'paint': {
        'line-color': _hex(tokens.mapWaterway),
        'line-width': _roadWidth(const [(8, 0.6), (10, 1.0), (13, 1.6), (17, 3.0)]),
      },
    };

/// 지명 GeoJSON. 도도부현과 주변 6개국 국명은 앱 번역을, 시는 표의 이름을 지금 언어로 싣는다. 일본 밖 지명은 국명뿐이다
Map<String, Object> placeLabelsGeoJson() {
  Map<String, Object> point(double lat, double lon, String name, String kind, int rank) => {
        'type': 'Feature',
        'geometry': {
          'type': 'Point',
          'coordinates': [lon, lat],
        },
        'properties': {'name': name, 'kind': kind, 'rank': rank},
      };
  final names = t.prefNames;
  return {
    'type': 'FeatureCollection',
    'features': [
      for (final (i, (lat, lon)) in prefLabelSpots.indexed) point(lat, lon, names[i], 'pref', i),
      for (final (i, city) in cityLabels.indexed)
        point(
          city.lat,
          city.lon,
          switch (LocaleSettings.currentLocale) {
            AppLocale.ko => city.ko,
            AppLocale.ja => city.ja,
            AppLocale.en => city.en,
          },
          city.major ? 'major' : 'city',
          i,
        ),
      for (final (i, (lat, lon)) in countryLabelSpots.indexed) point(lat, lon, t.countryNames[i], 'country', i),
    ],
  };
}

/// 도도부현 이름은 z8.3~8.6에서 사라지고 그 사이에 시 이름이 나타난다. 전국이 보이는 배율([prefNameMinZoom] 미만)에서는 지명을 달지 않는다 (DESIGN §7.2)
const prefNameMinZoom = 5.4;
const prefNameMaxZoom = 8.6;
const cityNameMinZoom = 8.3;
const minorCityNameMinZoom = 9.6;

/// 거리 배율에서는 시 이름을 뺀다. 한 점에만 달린 이름이라 그 둘레를 가리키지 못한다
const cityNameMaxZoom = 13.5;

Map<String, Object> _placeNames(String id, String kind, (double, double) zooms, double size, AppTokens tokens, {double spacing = 0, double offset = 0.7, double padding = 6}) {
  final (from, to) = zooms;
  return {
    'id': id,
    'type': 'symbol',
    'source': placeLabelsSource,
    'minzoom': from,
    'maxzoom': to,
    'filter': ['==', ['get', 'kind'], kind],
    'layout': {
      'visibility': 'none',
      'text-field': ['get', 'name'],
      'text-font': ['Noto Sans Regular'],
      'text-size': size,
      'text-letter-spacing': spacing,
      'text-variable-anchor': ['center', 'bottom', 'top', if (offset > 0) ...['left', 'right']],
      'text-radial-offset': offset,
      'text-padding': padding,
      'symbol-sort-key': ['get', 'rank'],
    },
    'paint': {
      'text-color': _hex(tokens.textMuted),
      'text-halo-color': _hex(tokens.land),
      'text-halo-width': 1.4,
      'text-opacity': ['interpolate', ['linear'], ['zoom'], from, 0, from + 0.3, 0.95, to - 0.3, 0.95, to, 0],
    },
  };
}

/// 국명은 전국이 보이는 배율에서만 보이고 z5.2~6에서 사라진다. 그 사이(z5.4)에 도도부현 이름이 나타난다 (DESIGN §7.2)
const countryNameMaxZoom = 6.0;

/// 주변국 국명. 영어의 두 낱말은 한반도 폭에 들도록 두 줄로 쓴다
Map<String, Object> _countryNames(AppTokens tokens) => {
      'id': countryNameLayer,
      'type': 'symbol',
      'source': placeLabelsSource,
      'maxzoom': countryNameMaxZoom,
      'filter': ['==', ['get', 'kind'], 'country'],
      'layout': {
        'text-field': ['get', 'name'],
        'text-font': ['Noto Sans Regular'],
        'text-size': 11,
        'text-letter-spacing': 0.02,
        'text-max-width': 5,
        'text-line-height': 1.1,
        'text-padding': 2,
      },
      'paint': {
        'text-color': _hex(tokens.mapForeignName),
        'text-opacity': ['interpolate', ['linear'], ['zoom'], countryNameMaxZoom - 0.8, 1, countryNameMaxZoom, 0],
      },
    };

const _foreignBorderSource = 'foreign-borders';

final Map<String, Object> _foreignBorderGeoJson = {
  'type': 'Feature',
  'properties': <String, Object>{},
  'geometry': {
    'type': 'MultiLineString',
    'coordinates': [
      for (final line in foreignBorders) [for (var i = 0; i < line.length; i += 2) [line[i], line[i + 1]]],
    ],
  },
};

/// 주변국 땅의 테두리(해안선·섬)와 육상 국경선. `foreign`은 땅을 하나로 합친 면이라 국경선은 따로 싣는다 (tools/gen_foreign_borders.py)
List<Map<String, Object>> _foreignLines(AppTokens tokens) {
  final paint = {
    'line-color': _hex(tokens.mapForeignLine),
    'line-width': ['interpolate', ['linear'], ['zoom'], 3, 0.4, 6, 0.6, 10, 0.8],
  };
  return [
    {'id': foreignCoastLayer, 'type': 'line', 'source': 'japan', 'source-layer': 'foreign', 'layout': {'line-join': 'round'}, 'paint': paint},
    {'id': foreignBorderLayer, 'type': 'line', 'source': _foreignBorderSource, 'layout': {'line-join': 'round', 'line-cap': 'round'}, 'paint': paint},
  ];
}

/// 도로 번호의 첫 번호. 함께 쓰는 구간은 `E19;19`처럼 세미콜론으로 잇는다
const _firstRoadNumber = [
  'let',
  'cut',
  ['index-of', ';', ['get', 'ref']],
  ['case', ['<', ['var', 'cut'], 0], ['get', 'ref'], ['slice', ['get', 'ref'], 0, ['var', 'cut']]],
];

/// 도로 번호판 한 층. 글자는 면으로 가려지지 않으므로 가림막([outsideMaskLayer])이 외국 번호를 막지 못한다.
/// 타일에 나라 칸이 없어 [roadNumberArea](일본 땅은 모두 안, 주변국 땅은 모두 밖) 안의 도로만 고른다. 나들목 번호(`junction`)는 뺀다
Map<String, Object> _roadNumbers(String id, String roadClass, double minzoom, AppTokens tokens) => {
      'id': id,
      'type': 'symbol',
      'source': 'base',
      'source-layer': 'transportation_name',
      'minzoom': minzoom,
      'filter': [
        'all',
        ['==', ['geometry-type'], 'LineString'],
        ['==', ['get', 'class'], roadClass],
        ['has', 'ref'],
        ['!=', ['get', 'subclass'], 'junction'],
        [
          'within',
          {
            'type': 'Polygon',
            'coordinates': [roadNumberArea],
          },
        ],
      ],
      'layout': {
        'visibility': 'none',
        'symbol-placement': 'line',
        'symbol-spacing': 320,
        'text-field': _firstRoadNumber,
        'text-font': ['Noto Sans Regular'],
        'text-size': 9,
        'text-rotation-alignment': 'viewport',
        'text-pitch-alignment': 'viewport',
        'text-padding': 8,
        'icon-image': [
          'match',
          ['length', _firstRoadNumber],
          for (final size in roadNumberSizes.take(roadNumberSizes.length - 1)) ...[size, roadNumberImage(size, dark: isDarkMapTokens(tokens))],
          roadNumberImage(roadNumberSizes.last, dark: isDarkMapTokens(tokens)),
        ],
        'icon-rotation-alignment': 'viewport',
        'icon-pitch-alignment': 'viewport',
        'icon-padding': 8,
      },
      'paint': {
        'text-color': _hex(tokens.textMuted),
        'text-opacity': ['interpolate', ['linear'], ['zoom'], minzoom, 0, minzoom + 0.4, 0.85],
        'icon-opacity': ['interpolate', ['linear'], ['zoom'], minzoom, 0, minzoom + 0.4, 0.85],
      },
    };

/// 일반 지도의 글자([standardLabelLayers]와 같은 차례)
List<Map<String, Object>> _standardLabels(AppTokens tokens) => [
      _roadNumbers(trunkNumberLayer, 'trunk', 11.5, tokens),
      _roadNumbers(motorwayNumberLayer, 'motorway', 10, tokens),
      _placeNames(cityNameLayer, 'city', (minorCityNameMinZoom, cityNameMaxZoom), 11, tokens),
      _placeNames(majorCityNameLayer, 'major', (cityNameMinZoom, cityNameMaxZoom), 12, tokens),
      // 도도부현 이름은 겹쳐도 글자 반만큼만 비킨다. 더 비키면 옆 현에 얹힌다(佐賀가 長崎県에 앉음, iOS 실화면 2026-12-23). 그래도 겹치면 확대할 때까지 뺀다
      _placeNames(prefNameLayer, 'pref', (prefNameMinZoom, prefNameMaxZoom), 12.5, tokens, spacing: 0.08, offset: 0, padding: 2),
    ];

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

/// 온라인 배경. 내장 배경 위에 호수와 강을 더하고, 일반 지도면 도로·건물·도로 번호, 지형 지도면 숲과 강줄기도 더한다. 시험 빌드는 닿지 않는 주소를 넣어 인터넷이 끊긴 지도를 확인한다.
///
/// 내장 배경이 없을 때의 대역이 아니다: 온라인 지도의 육지와 경계는 영토 표시 규칙과 어긋날 수 있어
/// 그때는 쓰지 않고 빈 바탕에 선로만 그린다 (9회차 결정 4-7).
const _onlineBase = String.fromEnvironment(
  'NORIORI_ONLINE_BASE',
  defaultValue: 'https://tiles.openfreemap.org/planet',
);

/// 지형 지도의 고도 타일(Terrarium). 다른 층이 다 꺼져 있으면 지도 엔진이 받지 않으므로 지형 지도를 고를 때만 인터넷을 쓴다.
/// 시험 빌드가 온라인 배경만 닿지 않는 주소로 바꿔도 고도 타일이 따로 나가지 않게, 그때는 같은 주소 아래를 본다
const _terrainDem = String.fromEnvironment(
  'NORIORI_TERRAIN_DEM',
  defaultValue: bool.hasEnvironment('NORIORI_ONLINE_BASE')
      ? '$_onlineBase/terrarium/{z}/{x}/{y}.png'
      : 'https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png',
);

/// 지도 스타일. 색은 토큰에서만 온다. 온라인 배경이 없어도 선로는 보인다 (ARCHITECTURE §2.6).
///
/// 육지와 도도부현 경계는 내장 배경([baseTiles])에서만 온다. 내장 배경이 없으면 온라인으로 넘어가지 않고
/// 빈 바탕이다. 일반·지형 지도 층([standardMapLayers]·[terrainMapLayers])도 내장 배경이 있을 때만 든다: 가림막이 내장 배경에 있다.
/// 지도 스타일 선택(플레인·일반·지형)을 바꿀 때는 이 스타일을 다시 싣지 않고 층 보임만 바꾼다. [visible]·[filters]는 어차피 새로 실을 때
/// (앱을 켬, 테마를 바꿈) 첫 그림부터 지금 상태로 보이게 하는 처음 값이다([startLayers])
String railStyle({
  required String tiles,
  String? osmTiles,
  String? baseTiles,
  String? glyphs,
  required AppTokens tokens,
  Map<String, bool> visible = const {},
  Map<String, Object?> filters = const {},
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
        if (baseTiles != null) ...{
          'japan': {'type': 'vector', 'url': 'pmtiles://file://$baseTiles'},
          'dem': {
            'type': 'raster-dem',
            'tiles': [_terrainDem],
            'encoding': 'terrarium',
            'tileSize': 256,
            'maxzoom': 15,
            'attribution': '<a href="https://github.com/tilezen/joerd/blob/master/docs/attribution.md">Terrain Tiles</a>'
                ' (Mapzen; SRTM, GMTED2010: U.S. Geological Survey; ETOPO1: NOAA)',
          },
          _isletSource: {'type': 'geojson', 'data': _isletGeoJson},
          placeLabelsSource: {'type': 'geojson', 'data': placeLabelsGeoJson()},
          _foreignBorderSource: {'type': 'geojson', 'data': _foreignBorderGeoJson},
        },
        soloLabelsSource: {'type': 'geojson', 'data': emptyGeoJson},
      },
      'layers': startLayers(visible: visible, filters: filters, [
        {
          'id': 'land',
          'type': 'background',
          'paint': {'background-color': _hex(baseTiles == null ? tokens.land : tokens.water)},
        },
        // 내장 배경이 먼저 깔리고 온라인 배경은 그 위에 호수와 강을 더한다 (DESIGN §13)
        if (baseTiles != null) ...[
          // 지형 지도의 바다 바탕. 인터넷이 없어도 가림막과 같은 하늘색이다
          {
            'id': terrainGroundLayer,
            'type': 'background',
            'layout': {'visibility': 'none'},
            'paint': {'background-color': _hex(tokens.mapTerrainWater)},
          },
          {
            'id': 'japan-land',
            'type': 'fill',
            'source': 'japan',
            'source-layer': 'land',
            'paint': {'fill-color': _hex(tokens.land)},
          },
          // 지형 지도의 숲·산 음영과 바다 가림. 히트맵과 물은 그 위다 (DESIGN §7.2)
          ..._terrainGround(tokens),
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
          _waterways(tokens),
          ..._withTerrainWater([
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
          ], tokens),
          // 주변국 땅. 불투명이라 온라인 배경의 외국 도로·건물·호수를 덮는다. 바로 위에 얇은 테두리(해안선·섬)와 육상 국경선을 긋는다
          {
            'id': foreignLandLayer,
            'type': 'fill',
            'source': 'japan',
            'source-layer': 'foreign',
            'paint': {'fill-color': _hex(tokens.mapForeignLand)},
          },
          ..._foreignLines(tokens),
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
        ..._railStack([('rail', ''), if (osmTiles != null) ('rail-osm', osmSuffix)], tokens),
        // 연결선은 선로(rail·rail-osm) 위, 역 점 아래다 (§7.5)
        ..._spokes(tokens),
        ..._stationDots('rail', '', tokens),
        ..._transfer(tokens),
        if (osmTiles != null) ..._stationDots('rail-osm', osmSuffix, tokens),
        // 국명은 어느 스타일에서나 보이고 모든 글자 가운데 맨 나중에 자리를 잡는다
        if (baseTiles != null) _countryNames(tokens),
        // 지명과 도로 번호. 지도 엔진은 위 층의 글자부터 자리를 잡으므로 역 이름보다 아래에 두면 겹칠 때 늘 역 이름이 남는다
        if (baseTiles != null) ..._standardLabels(tokens),
        // 위치 미확인 구간은 짧게 사라지는 꼬리만 남긴다 (DESIGN §7.3)
        ..._markers('rail', '', tokens),
        if (osmTiles != null) ..._markers('rail-osm', osmSuffix, tokens),
        ..._closedNames([('rail', ''), if (osmTiles != null) ('rail-osm', osmSuffix)], tokens),
        ..._stationMarks('rail', '', tokens),
        if (osmTiles != null) ..._stationMarks('rail-osm', osmSuffix, tokens),
        ..._hubNames(tokens),
        ..._soloLabelLayers(tokens),
      ]),
    });

/// [layers]의 보임과 필터를 처음부터 [visible]·[filters]대로 둔다.
///
/// 글자·그림(symbol) 층은 건드리지 않는다. 쓰는 그림(표식·도로 번호판·반반 점)은 스타일이 올라온 뒤에 넣는데, 그림 없이 먼저
/// 배치한 타일은 그림을 넣어도 다시 배치하지 않아 빠진 채 남는다. 그림을 넣은 뒤 화면이 켠다
List<Map<String, Object>> startLayers(
  List<Map<String, Object>> layers, {
  required Map<String, bool> visible,
  required Map<String, Object?> filters,
}) =>
    [
      for (final layer in layers)
        if (layer['type'] == 'symbol')
          layer
        else
          {
            ...layer,
            'filter': ?filters[layer['id']],
            if (visible[layer['id']] case final on?)
              'layout': {...?(layer['layout'] as Map<String, Object>?), 'visibility': on ? 'visible' : 'none'},
          },
    ];
