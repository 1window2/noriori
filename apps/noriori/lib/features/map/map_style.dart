import 'dart:convert';
import 'dart:ui' show Color;

import 'package:noriori_core/noriori_core.dart' show StationMark, StationPaints;

import '../../app/settings_providers.dart' show MapStyleChoice;
import '../../app/theme/tokens.dart';
import '../../i18n/strings.g.dart';
import 'map_base_layers.dart';
import 'map_filters.dart';
import 'map_layer_ids.dart';
import 'spotlight_layers.dart';

export 'map_base_layers.dart'
    show
        cityNameMaxZoom,
        cityNameMinZoom,
        countryNameMaxZoom,
        isDarkMapTokens,
        majorCityNameMinZoom,
        mapGroundColor,
        mapLayerShown,
        minorCityNameMinZoom,
        oceanMinZoom,
        placeLabelsGeoJson,
        prefNameMaxZoom,
        prefNameMinZoom;
export 'map_filters.dart';
export 'map_layer_ids.dart';
export 'spotlight_layers.dart';

/// 역 이름표가 보이기 시작하는 배율. 단독 보기를 맞출 때 이 배율 아래면 이름표 폭을 셈하지 않는다 (F5 2026-12-07)
const stationLabelMinZoom = 9.5;

/// 폐역 이름이 보이기 시작하는 배율 (DESIGN §7.2)
const closedNameMinZoom = 13.0;

/// 승차 선을 따라 놓는 투명 아이콘의 한 변이자 간격 ([rideBlockerLayer])
const rideBlockerSize = 9.0;

/// 노선 단독 보기의 역 이름표가 보이기 시작하는 배율. 단독 보기는 그 노선의 역만 남아 겹칠 것이 적으므로 멀리서도 이름을 단다.
/// 전국 지도의 규칙(환승역 z9.5, 일반역 z12, 폐역 z13, DESIGN §7.2)은 그대로이고 단독 보기 전용 층만 이 배율을 쓴다.
/// 벡터 타일의 `station`은 z8(환승)/z10(일반), `hubnode`는 z8부터만 들어가므로 z5~z10 미만은 실행 시 GeoJSON([soloLabelsSource])으로 채우고
/// z10부터는 타일 단독 층([stationSoloNameLayer]·[soloHubNameLayer])이 이어받는다 (10-2회차 A2).
const soloStationLabelMinZoom = 5.0;

/// 벡터 타일에 모든 역(일반·환승)이 실리기 시작하는 배율. 단독 보기 GeoJSON은 여기 미만에서만, 타일 단독 층은 여기 이상에서 보인다.
const soloTileMinZoom = 10.0;

// 선 굵기. 미승은 얇게, 탄 선은 굵게 해서 탄 구간이 지도에서 먼저 보이게 한다.
// 탄 폐선은 탄 선의 0.8배이고, 안 탄 폐선은 따로 둔다([_closedUnridden]).
const _unridden = [0.4, 0.8, 1.4, 2.2, 3.6];
const _ridden = [1.8, 2.4, 3.2, 4.4, 6.0];

/// 「곧 탈 구간」 흐린 실선 (DESIGN §5.5). 모든 줌에서 미승 선(전국·단독 보기 중 굵은 쪽)보다 0.2 이상 굵고 탄 선보다는 가늘다.
const plannedWidths = [1.6, 2.0, 2.4, 3.4, 4.6];

/// 폐선은 현행보다 흐리지만 전국 화면에서 보일 만큼은 굵다. 켜고 끄는 차이가 보여야 한다.
const _closedUnridden = [1.0, 1.3, 1.6, 2.2, 3.2];

/// 단독 보기의 미승 현행선. 노선 하나만 남는 화면이라 도도부현 경계선보다 굵어야 보인다. 폐선 이상, 탄 선 이하다.
/// 전국 굵기(_unridden)로는 긴 노선(常磐線·上越新幹線)이 경계선과 구별되지 않았다 (기기 순회 2026-11-26)
const _soloUnridden = [1.4, 1.8, 2.0, 2.6, 3.6];

/// 스포트라이트 배경의 철도망. 보통 지도의 미승 선보다 얇다
const _dimRail = [0.4, 0.75, 1.2, 1.8, 2.6];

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

/// 단독 보기 끝 역 점은 타일의 점이나 탄 표시가 나타나는 만큼 사라진다: 환승역은 그 점이 다 보이는 z9.5([_hubFade]), 일반 역은 z10~11([_stationFade])이다.
/// 9.5에서 모두 끄면 일반 역은 타일의 점이 나타날 때까지 끝 역이 없었다. 타일에 폐역 점뿐이고 타지도 않은 역(`late`, [soloLabelsGeoJson])만
/// z11.5~12([_closedStationFade])까지 남는다. 폐역이면 모두 남기면 그 아래의 탄 표시를 가렸다
const _soloDotFade = [
  'interpolate',
  ['linear'],
  ['zoom'],
  9.4,
  1,
  9.5,
  ['case', _late, 1, ['==', ['coalesce', ['get', 'hub'], 0], 1], 0, 1],
  10,
  ['case', _late, 1, ['==', ['coalesce', ['get', 'hub'], 0], 1], 0, 1],
  11,
  ['case', _late, 1, 0],
  11.5,
  ['case', _late, 1, 0],
  12,
  0,
];
const _late = ['==', ['coalesce', ['get', 'late'], 0], 1];

/// 고른 역 고리는 두르는 점과 함께 나타난다. 점이 없는 배율에 고리만 뜨지 않는다. 폐역은 환승역(`hub`)이었어도 [_closedStationFade]를 따른다.
const _selectedFade = [
  'interpolate',
  ['linear'],
  ['zoom'],
  8.5,
  0,
  9.5,
  ['case', ['==', ['get', 'closed'], 1], 0, ['==', ['get', 'hub'], 1], 1, 0],
  10,
  ['case', ['==', ['get', 'closed'], 1], 0, ['==', ['get', 'hub'], 1], 1, 0],
  11,
  ['case', ['==', ['get', 'closed'], 1], 0, 1],
  11.5,
  ['case', ['==', ['get', 'closed'], 1], 0, 1],
  12,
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

/// 환승역의 점(통합 노드와 단독 보기의 노선별 역 점)과 그 탄 표시. 타일 `hubnode`·`linestop`의 점에는 `hub` 속성이 없어 [_stationFade]를 쓰면 z9.5~10에
/// 보이지 않는다.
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

/// 온 세계를 덮는 면([stencilGuardLayer])
const _wholeWorld = {
  'type': 'Feature',
  'properties': <String, Object>{},
  'geometry': {
    'type': 'Polygon',
    'coordinates': [
      [[-180, -85], [180, -85], [180, 85], [-180, 85], [-180, -85]],
    ],
  },
};

/// 단독 보기 저배율 GeoJSON을 만든다.
/// [hubNodes]는 환승역에 든 노드다: 끝 역 점을 통합 노드가 이어받는 배율이 일반 역보다 낮다.
/// [lateNodes]는 끝 역 점을 z12까지 남길 역이다([lateSoloEnds], 속성 `late`).
/// 겹침 우선순위(`rank`, 작을수록 먼저 표시): 양 끝 역 0 → 주요 역(가중치 합이 클수록 낮음: 1..99, 신칸센 3점·일반 1점) → 일반 현행 역 100 → 폐역 200.
Map<String, Object> soloLabelsGeoJson(
  Iterable<({String node, double lat, double lon, String name})> labels, {
  Set<String> closedNodes = const {},
  Set<String> endNodes = const {},
  Map<String, int> hubWeights = const {},
  Set<String> hubNodes = const {},
  Set<String> lateNodes = const {},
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
              'node': label.node,
              if (hubNodes.contains(label.node)) 'hub': 1,
              if (lateNodes.contains(label.node)) 'late': 1,
            },
          },
    ],
  };
}

/// 통합 노드 원 자리 차단 그림의 반지름(테 [markStroke]는 뺌). 가장 큰 탄 표시와 같다
const hubBlockerRadius = 5.0;

/// 그 그림의 한 변. 테는 반지름의 바깥이라 두 번 더한다
const hubBlockerSide = 2 * (hubBlockerRadius + markStroke);

/// 역 점의 반지름(z9, z14)과 테. 일반 역과 환승역의 통합 노드가 함께 쓴다. 환승역은 크기가 아니라 이름 차례와 연결선이 알린다 (DESIGN §7.5)
const stationRadius = (1.5, 4.0);
const stationStroke = 1.0;

/// 탄 표시의 반지름(z9, z14)과 테. 역 점보다 한 겹 크다
const markRadius = (2.0, 5.0);
const markStroke = 1.5;

/// 배율을 따라 늘어나는 반지름. z9 아래와 z14 위는 양 끝 값이다. [grow]만큼 바깥으로 넓힌다
List<Object> _radiusByZoom((double, double) radius, {(double, double) grow = (0, 0)}) =>
    ['interpolate', ['linear'], ['zoom'], 9, radius.$1 + grow.$1, 14, radius.$2 + grow.$2];

const platformMinZoom = 13.0;

/// 반반 표식 그림의 크기 하나(dp). 그림은 화면이 띄울 때마다 토큰 색으로 그린다(map_home_screen의 _addMarkerImages).
typedef SplitTier = ({double radius, double stroke});

/// 크기는 둘이다. 한 그림을 넓은 배율에 걸쳐 늘이면 테 굵기가 함께 늘어 원과 어긋난다.
/// 일반 역과 환승역이 같은 그림을 쓴다
const splitTiers = (small: (radius: 3.0, stroke: markStroke), large: (radius: 5.0, stroke: markStroke));

/// 큰 그림으로 바꾸는 배율. 그림 고르기(`icon-image`)는 타일 배율(정수)에서 정해지므로 정수에 둔다.
const splitTierZoom = 12.0;

/// 반반 표식 그림의 이름. 테마마다 이름을 갈라 스타일 전환 시 스프라이트 캐시 충돌을 막는다
String splitImage(String code, {required bool large, bool dark = false}) =>
    'split-${large ? 'l' : 's'}-$code-${dark ? 'd' : 'l'}';

/// 지도에 띄울 반반 표식 그림 전부: 이름, 크기, 반쪽마다 꽉 찼는가(왼쪽 JR, 오른쪽 그 밖).
Iterable<({String name, SplitTier tier, bool leftSolid, bool rightSolid})> splitImages({bool dark = false}) sync* {
  for (final (large, tier) in [(false, splitTiers.small), (true, splitTiers.large)]) {
    for (final code in splitCodes) {
      yield (
        name: splitImage(code, large: large, dark: dark),
        tier: tier,
        leftSolid: code[0] == 'd',
        rightSolid: code[1] == 'd',
      );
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
          'line-color': hexColor(tokens.lineClosedUnridden),
          'line-width': widthByZoom(_closedUnridden),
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
          'line-color': hexColor(tokens.lineUnridden),
          'line-width': widthByZoom(_unridden),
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
          'line-color': hexColor(tokens.lineUnridden),
          'line-width': widthByZoom(_soloUnridden),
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
            'line-color': hexColor(color),
            'line-width': widthByZoom(plannedWidths),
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
          'line-color': hexColor(tokens.lineClosedRidden),
          'line-width': widthByZoom(_ridden, scale: 0.8),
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
            'line-color': hexColor(color),
            'line-width': widthByZoom(_ridden),
          },
        },
    ];

/// 스포트라이트의 배경 철도망. 땅에 미리 섞은 불투명 색이라 선이 겹치는 자리가 진해지지 않는다. 꺼진 채로 넣고 스포트라이트 동안만 켠다
List<Map<String, Object>> _dimRails(List<(String, String)> files, AppTokens tokens) => [
      for (final (id, closed, color) in [(railClosedDimLayer, true, tokens.mapRailDimClosed), (railDimLayer, false, tokens.mapRailDim)])
        for (final (source, suffix) in files)
          {
            'id': '$id$suffix',
            'type': 'line',
            'source': source,
            'source-layer': 'edge',
            'filter': railFilter(closed: closed),
            'layout': {'visibility': 'none', 'line-cap': closed ? 'butt' : 'round', 'line-join': 'round'},
            'paint': {
              'line-color': hexColor(color),
              'line-width': widthByZoom(_dimRail),
              if (closed) 'line-dasharray': const [3, 2],
            },
          },
    ];

/// 폐역 점. 파일마다 같은 층을 둔다. 두 파일의 폐역 점을 다 그린 뒤 지금 역 점([_stationDot])을 그려, 어느 파일의 폐역도 지금 역을 덮지 않는다.
/// 단독 보기의 환승역([soloHubClosedLayer])도 같은 꼴이다
Map<String, Object> _closedStationDot({required String id, required String source, required String sourceLayer, required List<Object> filter, required AppTokens tokens}) => {
      'id': id,
      'type': 'circle',
      'source': source,
      'source-layer': sourceLayer,
      'minzoom': 11.5,
      'filter': filter,
      'paint': {
        'circle-radius': 3,
        'circle-color': hexColor(tokens.surface),
        'circle-stroke-color': hexColor(tokens.lineClosedUnridden),
        'circle-stroke-width': 1,
        'circle-opacity': _closedStationFade,
        'circle-stroke-opacity': _closedStationFade,
      },
    };

/// 지금 역 점. OSM 선에 맞춘 역은 OSM 파일에 있다. 단독 보기의 환승역([soloHubLayer])은 나타나는 배율([fade])만 다르다
Map<String, Object> _stationDot({
  required String id,
  required String source,
  required String sourceLayer,
  required List<Object> filter,
  required Object fade,
  required AppTokens tokens,
}) =>
    {
      'id': id,
      'type': 'circle',
      'source': source,
      'source-layer': sourceLayer,
      'filter': filter,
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
        'circle-color': hexColor(tokens.surface),
        'circle-stroke-color': hexColor(tokens.lineUnridden),
        'circle-stroke-width': 1,
        'circle-opacity': fade,
        'circle-stroke-opacity': fade,
      },
    };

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
              'circle-color': hexColor(state == StationMark.stepped ? _toneColor(tone, tokens) : tokens.surface),
              'circle-stroke-color': hexColor(_toneColor(tone, tokens)),
              'circle-stroke-width': stroke,
              if (opacity != null) ...{'circle-opacity': opacity, 'circle-stroke-opacity': opacity},
            },
          },
    ];

/// 반반 표식 층 넷. 왼쪽 녹색·오른쪽 파랑의 그림(그림마다 크기 둘)을 바탕 원과 같은 크기로 띄운다.
/// 그림 크기는 배율 [splitTierZoom]에서 큰 그림으로 바뀌고,
/// 그 사이는 바탕 원 반지름([markRadius])에 테를 더한 바깥 반지름을 그림의 바깥 반지름으로 나눈 비율로 늘이고 줄인다.
List<Map<String, Object>> _splitLayers({
  required String Function(String code) id,
  required String source,
  required String sourceLayer,
  required String suffix,
  required Object opacity,
  required bool dark,
}) {
  double size(double zoom, SplitTier tier) {
    final (r9, r14) = markRadius;
    final outer = r9 + (r14 - r9) * ((zoom - 9) / 5).clamp(0, 1) + markStroke;
    return double.parse((outer / (tier.radius + tier.stroke)).toStringAsFixed(4));
  }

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
            splitImage(code, large: false, dark: dark),
            splitTierZoom,
            splitImage(code, large: true, dark: dark),
          ],
          'icon-size': [
            'interpolate',
            ['linear'],
            ['zoom'],
            9,
            size(9, splitTiers.small),
            splitTierZoom - 0.001,
            size(splitTierZoom, splitTiers.small),
            splitTierZoom,
            size(splitTierZoom, splitTiers.large),
            14,
            size(14, splitTiers.large),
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
          radius: _radiusByZoom(markRadius),
          stroke: markStroke,
          opacity: _stationFade,
          tokens: tokens,
        ),
        ..._splitLayers(
          id: stationSplitLayer,
          source: source,
          sourceLayer: 'station',
          suffix: suffix,
          opacity: _stationFade,
          dark: isDarkMapTokens(tokens),
        ),
        _stationNameLayer(source, '$stationNameLayer$suffix', stationLabelMinZoom, stationNameFilter(showClosed: true, closed: false), tokens),
        // 단독 보기의 타일 이름 층. z10 미만은 GeoJSON([soloStationLabelLayer])이 맡고 z10부터 여기서 이어받는다 (10-2회차 A2)
        _stationNameLayer(source, '$stationSoloNameLayer$suffix', soloTileMinZoom, noneFilter, tokens),
    ];

/// 폐역 이름·폐역 환승역의 원 자리·승차 선 자리 차단 층. 모두 지금 역 이름([_stationMarks])보다 아래에 두어 지도 엔진이 자리를 잡는 차례가
/// 지금 역 이름 > 승차 선 > 폐역 환승역의 원 자리 > 폐역 환승역 이름 > 폐역 이름이 되게 한다. 폐역이 지금 역의 이름을 지우지 않는다.
/// 단독 보기의 층은 승차 선 위다: 그 노선의 폐역 이름이 제 탄 선에 막혀 사라지지 않는다. 폐역 이름은 곧 탈 선·탄 선에 겹치면 역 점의 다른 쪽으로 비키고, 네 쪽이 다 막히면 숨는다
List<Map<String, Object>> _closedNames(List<(String, String)> files, AppTokens tokens) => [
      for (final (source, suffix) in files)
        _stationNameLayer(source, '$stationClosedNameLayer$suffix', closedNameMinZoom,
            stationNameFilter(showClosed: true, closed: true), tokens, dodge: true),
      _hubNameLayer(
        id: hubClosedNameLayer,
        source: 'rail',
        sourceLayer: 'hubnode',
        minzoom: stationLabelMinZoom,
        filter: transferFilter(showClosed: true, names: true, closed: true),
        closed: true,
        tokens: tokens,
      ),
      _hubCircleBlocker(
        id: hubClosedCircleBlockerLayer,
        source: 'rail',
        sourceLayer: 'hubnode',
        minzoom: 8.5,
        filter: closedFilter(true),
        dark: isDarkMapTokens(tokens),
      ),
      for (final (source, suffix) in files)
        for (final line in rideLineLayers) _rideBlocker(source, '${rideBlockerLayer(line)}$suffix', dark: isDarkMapTokens(tokens)),
      for (final (source, suffix) in files)
        _stationNameLayer(source, '$stationSoloClosedNameLayer$suffix', soloTileMinZoom, noneFilter, tokens),
      for (final (source, suffix) in files)
        _soloHubNameLayer('$soloHubClosedNameLayer$suffix', source, tokens, closed: true),
      for (final (source, suffix) in files)
        _soloHubBlocker('$soloHubClosedCircleBlockerLayer$suffix', source, tokens),
    ];

Map<String, Object> _soloHubNameLayer(String id, String source, AppTokens tokens, {required bool closed}) => _hubNameLayer(
      id: id,
      source: source,
      sourceLayer: 'linestop',
      minzoom: soloTileMinZoom,
      filter: noneFilter,
      closed: closed,
      tokens: tokens,
    );

Map<String, Object> _soloHubBlocker(String id, String source, AppTokens tokens) => _hubCircleBlocker(
      id: id,
      source: source,
      sourceLayer: 'linestop',
      minzoom: soloTileMinZoom,
      filter: noneFilter,
      dark: isDarkMapTokens(tokens),
    );

/// 승차 선 하나를 따라 투명 아이콘을 촘촘히 놓는다. 아이콘은 가장 굵은 승차 선보다 조금 넓다
Map<String, Object> _rideBlocker(String source, String id, {required bool dark}) => {
      'id': id,
      'type': 'symbol',
      'source': source,
      'source-layer': 'edge',
      'minzoom': closedNameMinZoom,
      'filter': plannedFilter(const {}),
      'layout': {
        'symbol-placement': 'line',
        'symbol-spacing': rideBlockerSize,
        'icon-image': hubBlockerImage(dark: dark),
        'icon-size': rideBlockerSize / hubBlockerSide,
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
          'paint': _stationNamePaint(tokens),
        };

/// 역 이름의 색. 일반 역, 환승역, 위치 확인이 안 된 역의 층이 함께 쓴다. 폐역은 노드뿐 아니라 이름도 현행과 확연히 구분되게 흐리다 (사용자 지시)
/// [closed]를 주면 타일의 `closed`를 보지 않고 층 전체가 그 색이다
Map<String, Object> _stationNamePaint(AppTokens tokens, {bool? closed}) => {
      'text-color': closed == null
          ? ['case', ['==', ['get', 'closed'], 1], hexColor(tokens.lineClosedUnridden), hexColor(tokens.text)]
          : hexColor(closed ? tokens.lineClosedUnridden : tokens.text),
      'text-opacity': closed == null ? ['case', ['==', ['get', 'closed'], 1], 0.75, 1] : closed ? 0.75 : 1,
      'text-halo-color': hexColor(tokens.land),
      'text-halo-width': 1.2,
    };

/// 연결선은 선로 위, 역 점 아래에 굵기 1의 글자색(`text`) 실선으로 그리고, 바로 아래에 굵기 2의 바탕색(`surface`) 테두리를 깐다.
/// 라이트·다크 모두 선로와 지도 바탕 어디에서나 또렷하고, 주황 점선인 간접 환승선과 갈린다. 폐선 연결선은 둘 다 불투명도 0.6이다.
/// 선로 아래에 두면 굵은 탄 선에 묻혀 통합 노드와 승강장이 끊겨 보였다. 기록과 무관한 표시다 (§7.5).
/// 승강장이 OSM 선 위인 묶음의 연결선은 rail-osm에 있다(ODbL 분리)
List<Map<String, Object>> _spokes(AppTokens tokens, [String source = 'rail', String suffix = '']) => [
      for (final (id, color, width) in [(spokeCasingLayer, tokens.surface, 2), (spokeLayer, tokens.text, 1)])
        {
          'id': '$id$suffix',
          'type': 'line',
          'source': source,
          'source-layer': 'spoke',
          'minzoom': platformMinZoom,
          'layout': {'line-cap': 'round'},
          'paint': {
            'line-color': hexColor(color),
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
          'line-color': hexColor(tokens.walkTransfer),
          'line-width': 1.5,
          'line-dasharray': const [1, 2],
          'line-opacity': ['case', ['==', ['get', 'closed'], 1], 0.35, 0.9],
        },
      },
    ];

/// 환승역의 승강장 점. 두 파일(rail·rail-osm)의 층은 모양과 필터가 같다. 역 점처럼 두 파일의 폐역 승강장([closed])을 다 그린 뒤 지금 승강장을 그린다.
/// 탭도 지금 승강장이 먼저다([firstTransferHit])
Map<String, Object> _platformDot(AppTokens tokens, String source, String suffix, {required bool closed}) => {
      'id': '${closed ? platformClosedLayer : platformLayer}$suffix',
      'type': 'circle',
      'source': source,
      'source-layer': 'platform',
      'minzoom': platformMinZoom,
      'filter': closedFilter(closed),
      'paint': {
        // 환승역의 승강장 점은 역 점보다 작고, 통합 노드는 역 점과 같은 크기다 (§7.5)
        'circle-radius': ['interpolate', ['linear'], ['zoom'], 13, 2.0, 16, 2.8],
        'circle-color': hexColor(tokens.surface),
        'circle-stroke-color': hexColor(closed ? tokens.lineClosedUnridden : tokens.lineUnridden),
        'circle-stroke-width': 1,
        'circle-opacity': closed ? 0.6 : 1,
        'circle-stroke-opacity': closed ? 0.6 : 1,
      },
    };

/// 승강장 노드의 탄 표시. 승강장 바탕 점 위·통합 노드 아래에 두어 가까운 승강장 점이 통합 노드 반반 고리를 가리지 않게 한다
List<Map<String, Object>> _platformMarks(AppTokens tokens, String source, String suffix) => _markCircles(
      base: platformMarkBase,
      source: source,
      sourceLayer: 'platformmark',
      suffix: suffix,
      radius: const ['interpolate', ['linear'], ['zoom'], 13, 2.4, 16, 3.2],
      stroke: 1.5,
      minzoom: platformMinZoom,
      tokens: tokens,
    );

/// 환승역의 통합 노드 원. 폐역 환승역([closed])은 역 점·승강장처럼 따로 나눠 지금 역 점과 승강장 아래에 그린다.
/// 통합 노드는 z8.5부터 보여, 한 층에 두면 z11에서 폐역 환승역(都電 御成門)이 바로 옆 지금 역의 점을 덮었다
Map<String, Object> _hubDot(AppTokens tokens, {required bool closed}) => {
      'id': closed ? hubNodeClosedLayer : hubNodeLayer,
      'type': 'circle',
      'source': 'rail',
      'source-layer': 'hubnode',
      'filter': closedFilter(closed),
      'paint': {
        'circle-radius': _radiusByZoom(stationRadius),
        'circle-color': hexColor(tokens.surface),
        'circle-stroke-color': hexColor(closed ? tokens.lineClosedUnridden : tokens.lineUnridden),
        'circle-stroke-width': stationStroke,
        'circle-opacity': _hubFade,
        'circle-stroke-opacity': _hubFade,
      },
    };

List<Map<String, Object>> _transfer(AppTokens tokens) => [
      _hubDot(tokens, closed: false),
      // 탄 환승역은 통합 노드 자리에 같은 크기의 원(지나감은 색 테, 밟음은 꽉 찬 원)이나 반반 표식으로 덧그린다 (DESIGN §5.3·§7.5)
      ..._markCircles(
        base: hubMarkBase,
        source: 'rail',
        sourceLayer: 'hubnode',
        suffix: '',
        radius: _radiusByZoom(markRadius),
        stroke: markStroke,
        opacity: _hubFade,
        tokens: tokens,
      ),
      ..._splitLayers(
        id: hubSplitLayer,
        source: 'rail',
        sourceLayer: 'hubnode',
        suffix: '',
        opacity: _hubFade,
        dark: isDarkMapTokens(tokens),
      ),
    ];

/// 노선 단독 보기의 환승역 점과 탄 표시. 일반 역과 크기·테·색이 하나하나 같고, 통합 노드와 같은 배율에서 나타난다.
/// 처음에는 아무것도 고르지 않는다: 보통 지도와 스포트라이트에서는 비어 있다
List<Map<String, Object>> _soloHubs(List<(String, String)> files, AppTokens tokens) => [
      for (final (source, suffix) in files)
        _stationDot(id: '$soloHubLayer$suffix', source: source, sourceLayer: 'linestop', filter: noneFilter, fade: _hubFade, tokens: tokens),
      for (final (source, suffix) in files)
        ..._markCircles(
          base: soloHubMarkBase,
          source: source,
          sourceLayer: 'linestop',
          suffix: suffix,
          radius: _radiusByZoom(markRadius),
          stroke: markStroke,
          opacity: _hubFade,
          tokens: tokens,
        ),
      for (final (source, suffix) in files)
        ..._splitLayers(
          id: soloHubSplitLayer,
          source: source,
          sourceLayer: 'linestop',
          suffix: suffix,
          opacity: _hubFade,
          dark: isDarkMapTokens(tokens),
        ),
    ];

/// 환승역 이름과 원 자리 차단 층. 역 점·이름([_stationMarks], rail·rail-osm 둘 다)보다 위에 둔다.
/// 지도 엔진은 위 층의 기호부터 자리를 잡으므로 위에서부터 원 자리 차단 > 환승역 이름 > 일반 역 이름 차례가 된다.
/// 차단 층이 이름보다 아래면 이웃 환승역 이름(新宿–代々木, 단독 보기 z11 五反田–目黒)이 서로의 원 위에 먼저 앉아
/// 자리가 뒤바뀐 듯 보였다. 원 자리를 모두 먼저 막고 이름은 그 둘레에만 놓는다 (14회차)
List<Map<String, Object>> _hubNames(List<(String, String)> files, AppTokens tokens) => [
      _hubNameLayer(
        id: hubNameLayer,
        source: 'rail',
        sourceLayer: 'hubnode',
        minzoom: stationLabelMinZoom,
        filter: transferFilter(showClosed: true, closed: false),
        closed: false,
        tokens: tokens,
      ),
      // 단독 보기의 환승역 이름(z10+). z10 미만은 GeoJSON([soloStationLabelLayer])이 맡는다 (10-2회차 A2). 폐역 이름은 [_closedNames]에 있다
      for (final (source, suffix) in files) _soloHubNameLayer('$soloHubNameLayer$suffix', source, tokens, closed: false),
      // 통합 노드가 나타나는 배율부터다. 그 아래에서 막으면 보이지 않는 원이 지명을 밀어냈다
      _hubCircleBlocker(id: hubCircleBlockerLayer, source: 'rail', sourceLayer: 'hubnode', minzoom: 8.5, filter: closedFilter(false), dark: isDarkMapTokens(tokens)),
      for (final (source, suffix) in files) _soloHubBlocker('$soloHubCircleBlockerLayer$suffix', source, tokens),
    ];

/// 통합 노드 원 자리만큼 투명한 그림을 놓아 다른 기호(일반 역 이름)가 그 자리에 오지 못하게 한다. 글자는 없다.
/// 필터와 배율은 원을 그리는 층([hubNodeClosedLayer]·[hubNodeLayer])과 하나하나 같다(단독 보기 짝은 [noneFilter]·[soloTileMinZoom]에서 시작해 화면이 바꾼다)
Map<String, Object> _hubCircleBlocker({
  required String id,
  required String source,
  required String sourceLayer,
  required double minzoom,
  required List<Object> filter,
  required bool dark,
}) =>
    {
      'id': id,
      'type': 'symbol',
      'source': source,
      'source-layer': sourceLayer,
      'minzoom': minzoom,
      'filter': filter,
      'layout': {
        'icon-image': hubBlockerImage(dark: dark),
        // 그림은 가장 큰 표시([markRadius]의 z14)에 테를 더한 지름이다. 테 굵기는 배율을 따르지 않으므로 반지름에 테를 더한 값끼리 견준다
        'icon-size': [
          'interpolate',
          ['linear'],
          ['zoom'],
          9,
          (markRadius.$1 + markStroke) / (hubBlockerRadius + markStroke),
          14,
          (markRadius.$2 + markStroke) / (hubBlockerRadius + markStroke),
        ],
        'icon-allow-overlap': true,
        'icon-ignore-placement': false,
        'icon-padding': 0,
      },
    };

/// 환승역 이름 층 하나. 일반 층과 단독 보기 층이 배율·필터만 다르고 같은 꼴이다. 폐역([closed])의 층이 따로라 색과 차례를 타일의 `closed`로
/// 가르지 않는다
Map<String, Object> _hubNameLayer({
  required String id,
  required String source,
  required String sourceLayer,
  required double minzoom,
  required List<Object> filter,
  required bool closed,
  required AppTokens tokens,
}) =>
      {
        'id': id,
        'type': 'symbol',
        'source': source,
        'source-layer': sourceLayer,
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
          // 통합 노드와 겹치지 않게 원 둘레에서 띄운다. 아래가 막히면 위·왼쪽·오른쪽으로 비켜
          // 이웃 환승역(新宿–新宿三丁目, 東京–大手町)끼리 서로 밀어내지 않는다 (13회차 재검증)
          'text-variable-anchor': ['top', 'bottom', 'left', 'right'],
          // 일반 역 이름과 같은 거리다. z14 탄 표시의 바깥 반지름 6.5px+글자 여백 2px = 8.5px이고 0.9em은 9.9px이라 제 원 차단 그림에 닿지 않는다
          'text-radial-offset': 0.9,
          // 노드가 많은 큰 환승역이 먼저 자리를 잡는다(작은 값이 먼저).
          // 작은 환승역(新宿三丁目)이 큰 환승역(新宿)을 밀어내던 것 (13회차 재검증)
          'symbol-sort-key': ['-', ['length', ['coalesce', ['get', 'nodes'], '']]],
        },
        'paint': _stationNamePaint(tokens, closed: closed),
      };

List<Map<String, Object>> _markers(String source, String suffix, AppTokens tokens) => [
      for (final (id, ridden) in const [(markerLayer, false), (markerRiddenLayer, true)])
        {
          'id': '$id$suffix',
          'type': 'symbol',
          'source': source,
          'source-layer': 'marker',
          'minzoom': 9,
          'filter': markerFilter(const {}),
          'layout': {
            'icon-image': markerImage(dark: isDarkMapTokens(tokens), ridden: ridden),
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
        // 타일의 역 점이 다 나타나는 배율까지 그린다([_soloDotFade])
        'maxzoom': 12,
        // 저배율에서는 양 끝 역 점만 찍어 긴 노선(東海道本線 등)이 구슬처럼 뭉치지 않게 하고, 중간 역 점은 타일의 것만 그린다
        'filter': ['==', ['get', 'rank'], 0],
        'layout': {'visibility': 'none'},
        'paint': {
          'circle-radius': 3.0,
          'circle-color': hexColor(tokens.surface),
          'circle-stroke-color': [
            'case',
            ['==', ['get', 'closed'], 1],
            hexColor(tokens.lineClosedUnridden),
            hexColor(tokens.lineUnridden),
          ],
          'circle-stroke-width': 1.2,
          'circle-opacity': _soloDotFade,
          'circle-stroke-opacity': _soloDotFade,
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
        'paint': _stationNamePaint(tokens),
      },
    ];

/// 지도 스타일. 색은 토큰에서만 온다. 온라인 배경이 없어도 선로는 보인다 (ARCHITECTURE §2.6).
///
/// 육지와 도도부현 경계는 내장 배경([baseTiles])에서만 온다. 내장 배경이 없으면 온라인으로 넘어가지 않고
/// 빈 바탕이다. 일반·지형 지도 층([standardMapLayers]·[terrainMapLayers])도 내장 배경이 있을 때만 든다: 가림막이 내장 배경에 있다.
/// 지도 스타일 선택(플레인·일반·지형)을 바꿀 때는 이 스타일을 다시 싣지 않고 층 보임만 바꾼다. [visible]·[filters]는 어차피 새로 실을 때
/// (앱을 켬, 테마나 앱 언어를 바꿈) 첫 그림부터 지금 상태로 보이게 하는 처음 값이다([startLayers])
String railStyle({
  required String tiles,
  String? osmTiles,
  String? baseTiles,
  String? glyphs,
  required AppTokens tokens,
  Map<String, bool> visible = const {},
  Map<String, Object?> filters = const {},
  Map<String, Map<String, Object>> properties = const {},
  int revision = 0,
}) {
  final files = [('rail', ''), if (osmTiles != null) ('rail-osm', osmSuffix)];
  return jsonEncode({
      'version': 8,
      // 나머지가 같아도 번호가 다르면 엔진이 스타일을 새로 싣는다. 올려 둔 그림을 비울 때 쓴다
      if (revision > 0) 'metadata': {'noriori:revision': revision},
      'glyphs': glyphs == null
          ? 'https://tiles.openfreemap.org/fonts/{fontstack}/{range}.pbf'
          : 'file://$glyphs',
      'sources': {
        if (baseTiles != null) 'base': {'type': 'vector', 'url': onlineBase},
        // 선형 출처 표시(data/source/geometry/LICENSE.md). OSM 선형은 rail-osm에만 있다
        'rail': {
          'type': 'vector',
          'url': 'pmtiles://file://$tiles',
          'attribution': '「国土数値情報（鉄道データ）」（国土交通省）を加工して作成 / 「国土数値情報（鉄道時系列データ）」（国土交通省）を加工して作成'
              ' / 「国土地理院最適化ベクトルタイル（鉄道中心線）」を加工して作成',
        },
        if (osmTiles != null)
          'rail-osm': {
            'type': 'vector',
            'url': 'pmtiles://file://$osmTiles',
            'attribution': '© OpenStreetMap contributors',
          },
        if (baseTiles != null) ...{
          'japan': {
            'type': 'vector',
            'url': 'pmtiles://file://$baseTiles',
            'attribution': '「国土数値情報（行政区域データ）」（国土交通省）を加工して作成 / Made with Natural Earth',
          },
          'dem': {
            'type': 'raster-dem',
            'tiles': [terrainDem],
            'encoding': 'terrarium',
            'tileSize': 256,
            'maxzoom': 15,
            'attribution': '<a href="https://github.com/tilezen/joerd/blob/master/docs/attribution.md">Terrain Tiles</a>'
                ' (Mapzen; SRTM, GMTED2010: U.S. Geological Survey; ETOPO1: NOAA)',
          },
          stencilGuardLayer: const {'type': 'geojson', 'maxzoom': 0, 'buffer': 0, 'data': _wholeWorld},
          isletSource: {'type': 'geojson', 'data': isletGeoJson},
          placeLabelsSource: {'type': 'geojson', 'data': placeLabelsGeoJson()},
          foreignBorderSource: {'type': 'geojson', 'data': foreignBorderGeoJson},
        },
        for (final source in [soloLabelsSource, spotFarSource, spotAnchorSource]) source: {'type': 'geojson', 'data': emptyGeoJson},
      },
      'layers': startLayers(visible: visible, filters: filters, properties: properties, [
        {
          'id': 'land',
          'type': 'background',
          'paint': {'background-color': hexColor(mapGroundColor(tokens, MapStyleChoice.plain, hasBase: baseTiles != null))},
        },
        // 내장 배경이 먼저 깔리고 온라인 배경은 그 위에 호수와 강을 더한다 (DESIGN §13)
        if (baseTiles != null) ...[
          // 지형 지도의 바다 바탕. 인터넷이 없어도 가림막과 같은 하늘색이다
          {
            'id': terrainGroundLayer,
            'type': 'background',
            'layout': {'visibility': 'none'},
            'paint': {'background-color': hexColor(tokens.mapTerrainWater)},
          },
          // 앞서 그린 타일의 스텐실이 남은 자리에는 뒤의 면이 그려지지 않는다. 온라인 배경이 덜 온 화면에서 땅이 빠진 채 남던 것을 온 세계 면 하나로 새로 채워 막는다
          const {
            'id': stencilGuardLayer,
            'type': 'fill',
            'source': stencilGuardLayer,
            'paint': {'fill-color': '#000000', 'fill-opacity': 0, 'fill-antialias': false},
          },
          {
            'id': 'japan-land',
            'type': 'fill',
            'source': 'japan',
            'source-layer': 'land',
            'paint': {'fill-color': hexColor(tokens.land)},
          },
          // 지형 지도의 숲·산 음영과 바다 가림. 히트맵과 물은 그 위다 (DESIGN §7.2)
          ...terrainGround(tokens),
          // 히트맵은 한 색의 진하기 네 단계다. 확대하면 선로가 보이도록 사라진다 (DESIGN §7.2)
          for (final (level, opacity) in heatLevels.indexed)
            {
              'id': '$heatLayer$level',
              'type': 'fill',
              'source': 'japan',
              'source-layer': 'pref',
              'maxzoom': heatMaxZoom,
              'filter': heatFilter(const {}),
              'paint': {'fill-color': hexColor(tokens.lineRidden), 'fill-opacity': opacity},
            },
          waterways(tokens),
          ...withTerrainWater([
            // 온라인 배경의 바다(class ocean)는 [oceanMinZoom]부터 긋는다. 그 아래 바다 면은 일반화되어 작은 섬을 덮는다
            // (z6 바다 면이 魚釣島를 덮어 센카쿠가 z8 넘어서야 보임, iOS 실화면 2026-12-20). 바탕이 이미 바다 색이라 빼도 같은 색이다
            {
              'id': inlandWaterLayer,
              'type': 'fill',
              'source': 'base',
              'source-layer': 'water',
              'maxzoom': oceanMinZoom,
              'filter': ['!=', ['get', 'class'], 'ocean'],
              'paint': {'fill-color': hexColor(tokens.water)},
            },
            {
              'id': 'water',
              'type': 'fill',
              'source': 'base',
              'source-layer': 'water',
              'minzoom': oceanMinZoom,
              'paint': {'fill-color': hexColor(tokens.water)},
            },
            // 일반 지도의 도로·건물과 가림막. 꺼진 채로 넣고 화면이 켠다 (DESIGN §7.2)
            ...standardLayers(tokens),
          ], tokens),
          // 주변국 땅. 불투명이라 온라인 배경의 외국 도로·건물·호수를 덮는다. 바로 위에 얇은 테두리(해안선·섬)와 육상 국경선을 긋는다
          {
            'id': foreignLandLayer,
            'type': 'fill',
            'source': 'japan',
            'source-layer': 'foreign',
            'paint': {'fill-color': hexColor(tokens.mapForeignLand)},
          },
          ...foreignLines(tokens),
          {
            'id': 'pref-border',
            'type': 'line',
            'source': 'japan',
            'source-layer': 'border',
            'paint': {
              'line-color': hexColor(tokens.lineClosedUnridden),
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
        ..._railStack(files, tokens),
        ..._dimRails(files, tokens),
        // 연결선은 선로(rail·rail-osm) 위, 역 점 아래다 (§7.5)
        ..._spokes(tokens),
        if (osmTiles != null) ..._spokes(tokens, 'rail-osm', osmSuffix),
        // 역 점과 승강장 점, 통합 노드는 두 파일의 폐역이 모두 먼저(아래)고 지금 역이 그 위다. 파일마다 한 벌씩 쌓으면 rail-osm의 폐역이 rail의 지금 역을 덮는다.
        // 일반 역 점은 두 파일 모두 환승역 묶음 아래다. rail-osm의 점이 통합 노드를 덮지 않는다
        for (final (source, suffix) in files)
          _closedStationDot(id: '$stationClosedLayer$suffix', source: source, sourceLayer: 'station', filter: stationFilter(closed: true), tokens: tokens),
        for (final (source, suffix) in files) _platformDot(tokens, source, suffix, closed: true),
        _hubDot(tokens, closed: true),
        for (final (source, suffix) in files)
          _closedStationDot(id: '$soloHubClosedLayer$suffix', source: source, sourceLayer: 'linestop', filter: noneFilter, tokens: tokens),
        for (final (source, suffix) in files)
          _stationDot(
            id: '$stationLayer$suffix',
            source: source,
            sourceLayer: 'station',
            filter: stationFilter(closed: false),
            fade: _stationFade,
            tokens: tokens,
          ),
        for (final (source, suffix) in files) _platformDot(tokens, source, suffix, closed: false),
        for (final (source, suffix) in files) ..._platformMarks(tokens, source, suffix),
        ..._transfer(tokens),
        ..._soloHubs(files, tokens),
        ...spotGroundLayers(files, tokens),
        // 국명은 어느 스타일에서나 보이고 모든 글자 가운데 맨 나중에 자리를 잡는다
        if (baseTiles != null) countryNames(tokens),
        // 지명과 도로 번호. 지도 엔진은 위 층의 글자부터 자리를 잡으므로 역 이름보다 아래에 두면 겹칠 때 늘 역 이름이 남는다
        if (baseTiles != null) ...standardLabels(tokens),
        // 위치 미확인 구간은 짧게 사라지는 꼬리만 남긴다 (DESIGN §7.3)
        ..._markers('rail', '', tokens),
        if (osmTiles != null) ..._markers('rail-osm', osmSuffix, tokens),
        ..._closedNames(files, tokens),
        ..._stationMarks('rail', '', tokens),
        if (osmTiles != null) ..._stationMarks('rail-osm', osmSuffix, tokens),
        ..._hubNames(files, tokens),
        ..._soloLabelLayers(tokens),
        for (final (source, suffix) in files)
          _selectedRing(id: '$selectedStationLayer$suffix', source: source, sourceLayer: 'station', fade: _selectedFade, tokens: tokens),
        for (final (source, suffix) in files)
          _selectedRing(id: '$selectedRiddenStationLayer$suffix', source: source, sourceLayer: 'station', fade: _stationFade, tokens: tokens),
        _selectedRing(id: selectedHubLayer, source: 'rail', sourceLayer: 'hubnode', fade: _hubFade, tokens: tokens),
        // 단독 보기의 고리도 두르는 점과 함께 나타난다: 지금 역은 환승역의 배율, 폐역은 폐역의 배율이다
        for (final (id, fade) in const [(selectedSoloHubClosedLayer, _closedStationFade), (selectedSoloHubLayer, _hubFade)])
          for (final (source, suffix) in files)
            _selectedRing(id: '$id$suffix', source: source, sourceLayer: 'linestop', fade: fade, tokens: tokens),
        ...spotTopLayers(files, tokens),
      ]),
    });
}

/// 역 상세 패널이 연 역의 고리: 역 점 둘레를 조금 떼어 두르는 먹색 테다. 처음에는 아무 역도 고르지 않는다.
Map<String, Object> _selectedRing({required String id, required String source, required String sourceLayer, required Object fade, required AppTokens tokens}) => {
      'id': id,
      'type': 'circle',
      'source': source,
      'source-layer': sourceLayer,
      'filter': noneFilter,
      'paint': {
        'circle-radius': _radiusByZoom(stationRadius, grow: (4, 5)),
        'circle-color': hexColor(tokens.text),
        'circle-opacity': 0,
        'circle-stroke-color': hexColor(tokens.text),
        'circle-stroke-width': 2.5,
        'circle-stroke-opacity': fade,
      },
    };

/// [layers]의 보임과 필터, 속성(스포트라이트의 선 색)을 처음부터 [visible]·[filters]·[properties]대로 둔다.
///
/// 글자·그림(symbol) 층은 건드리지 않는다. 쓰는 그림(표식·도로 번호판·반반 점)은 스타일이 올라온 뒤에 넣는데, 그림 없이 먼저
/// 배치한 타일은 그림을 넣어도 다시 배치하지 않아 빠진 채 남는다. 그림을 넣은 뒤 화면이 켠다
List<Map<String, Object>> startLayers(
  List<Map<String, Object>> layers, {
  required Map<String, bool> visible,
  required Map<String, Object?> filters,
  Map<String, Map<String, Object>> properties = const {},
}) =>
    [
      for (final layer in layers)
        if (layer['type'] == 'symbol')
          layer
        else
          {
            ...switch (properties[layer['id']]) { final own? => withProperties(layer, own), _ => layer },
            'filter': ?filters[layer['id']],
            if (visible[layer['id']] case final on?)
              'layout': {...?(layer['layout'] as Map<String, Object>?), 'visibility': on ? 'visible' : 'none'},
          },
    ];
