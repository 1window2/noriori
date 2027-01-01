// 지도 스포트라이트의 층과, 대상 하나를 층의 필터·속성·GeoJSON으로 푸는 일 (DESIGN §7.2 「지도 스포트라이트」).
// 대상의 꼴([SpotlightShape])은 core가 풀고, 지도에 보내는 일은 화면(map_home_screen.dart)이 한다.
import 'dart:math' as math;
import 'dart:ui' show Color;

import 'package:noriori_core/noriori_core.dart';

import '../../app/theme/tokens.dart';
import '../../i18n/strings.g.dart';
import 'map_base_layers.dart' show hexColor, isDarkMapTokens, widthByZoom;
import 'map_filters.dart';
import 'map_layer_ids.dart';
import 'mercator.dart';

/// 타일에 모든 역이 실리는 배율. 이 아래는 GeoJSON, 이 위는 타일이 맡고 겹치지 않는다: 환승역의 두 자리(승강장 평균과 타일의 점)가 나란히 보이지 않는다.
const spotTileMinZoom = 10.0;

/// 폐선을 파선으로 그리는 배율. 그 아래에서는 구간이 파선 한 칸보다 짧아 실선으로 보인다.
const spotDashMinZoom = 11.0;

/// 통과역 이름은 점이 보이고도 이만큼 더 확대한 뒤, 적어도 [_passNameMinZoom]부터다.
const _passNameDelay = 1.5, _passNameMinZoom = 13.5;

/// 선 굵기(배율 4·8·11·14·17)
const spotCoreWidths = [2.2, 3.0, 3.8, 5.0, 6.4];
const spotCasingWidths = [4.2, 5.0, 5.6, 6.8, 8.2];
const spotHaloWidths = [4.6, 5.4, 6.2, 7.4, 8.8];
const spotAltScale = 0.8;
const spotDash = [3.2, 1.8];

/// 역 점의 반지름. 일반 역과 환승역이 같고, z14에서 평소 지도의 탄 표시([markRadius])와 만난다
const spotPassRadius = 2.0;
const _stopRadius = [2.6, 3.0, 4.2, 5.0, 5.6];
const _endRadius = [3.6, 4.2, 5.2, 6.0, 6.4];
const spotPartialScale = 0.82;

/// 시종착 점의 테. 점의 바깥에 붙는다
const spotEndStroke = 2.2;

/// 기준역 고리의 반지름. 고리의 종이색 안쪽 끝이 어느 배율에서나 가장 큰 역 점(시종착 [_endRadius] + 테 [spotEndStroke])의 바깥이라, 시종착역이 기준역이어도
/// 점의 테를 덮지 않는다
const spotRingRadii = [8.1, 9.0, 10.3, 11.3, 11.8];

/// 고리 그림의 반지름. 작은 그림은 GeoJSON 층(z10 미만), 큰 그림은 타일 층이 쓴다. 넓은 배율에 한 그림을 늘이면 테 굵기가 달라진다
const spotRingImageRadius = (small: 10.0, large: 10.5);

/// 고리 그림의 주 고리 굵기와, 그 양쪽에 두는 종이색 분리 고리의 폭(그림의 dp)
const spotRingStroke = 2.5, spotRingGap = 1.5;

/// 이름 캡슐의 글자 크기. 그림은 가장 큰 크기로 그리고 배율마다 줄인다
const spotPillSizes = [11.0, 12.0, 12.5, 13.0, 13.5];
const spotPillFontSize = 13.5;

/// 캡슐 위 끝을 역 점에서 띄우는 길이(그림의 dp)
const _pillDrop = 15.0;

/// 과녁 점이 보이는 배율의 위 끝과 크기. 서는 역은 여기서 정차역 점이 넘겨받고, 점이 타일에만 있는 역(통과·폐역·정차 모름)은 타일이 시작할 때까지다([_targetUntil])
const spotTargetDotMaxZoom = 8.5;
const _targetDotRadius = 2.2;

int _rgb(Color color) => color.toARGB32() & 0xFFFFFF;

/// 색이 정해지기 전에도 층이 비지 않게 넣는 값. 필터가 비어 있어 보이지 않는다
String _blank(AppTokens tokens) => hexColor(tokens.routeNeutral);

Map<String, Object> _line(List<num> widths, Object color, {double scale = 1, bool dash = false}) => {
      'line-cap': dash ? 'butt' : 'round',
      'line-join': 'round',
      'line-color': color,
      'line-width': widthByZoom(widths, scale: scale),
      if (dash) 'line-dasharray': spotDash,
    };

/// 선 층 하나의 속성 전부. 지도에 보낼 때도 통째로 보낸다: 빠진 속성은 지도 엔진이 기본값으로 되돌린다.
Map<String, Object> spotLineProperties(String layer, AppTokens tokens, {Object? color}) {
  final ink = color ?? _blank(tokens);
  return switch (layer) {
    spotAltLayer => _line(spotCoreWidths, ink, scale: spotAltScale),
    spotAltClosedLayer => _line(spotCoreWidths, ink, scale: spotAltScale, dash: true),
    spotHaloLayer => _line(spotHaloWidths, hexColor(tokens.land)),
    spotCasingLayer => _line(spotCasingWidths, ink),
    spotCoreLayer => _line(spotCoreWidths, ink),
    spotCoreClosedFarLayer => _line(spotCoreWidths, ink, scale: 0.8),
    spotCoreClosedLayer => _line(spotCoreWidths, ink, dash: true),
    _ => throw ArgumentError.value(layer),
  };
}

/// 통과역 점의 속성. [minZoom]부터 보인다. 층의 시작 배율은 바꿀 수 없어 불투명도로 켠다. [anchor]가 고르는 점(기준역)은 층이 시작하는 배율부터
/// 보인다: 점이 켜지기 전에도 고리 안이 비지 않는다.
Map<String, Object> spotPassProperties(AppTokens tokens, {double minZoom = passingZoomFloor, List<Object>? anchor}) => {
      'circle-radius': spotPassRadius,
      'circle-color': hexColor(tokens.textPassing),
      'circle-opacity': ['step', ['zoom'], anchor == null ? 0 : ['case', anchor, 1, 0], minZoom, 1],
    };

/// 정차역 점. [layer]는 일부 정차·정차·시종착이다.
Map<String, Object> _stopPaint(String layer, AppTokens tokens) => switch (layer) {
      spotPartialLayer => {
          'circle-radius': widthByZoom(_stopRadius, scale: spotPartialScale),
          'circle-color': hexColor(tokens.paper),
          'circle-stroke-color': hexColor(tokens.textMuted),
          'circle-stroke-width': 1.5,
        },
      spotEndLayer => {
          'circle-radius': widthByZoom(_endRadius),
          'circle-color': hexColor(tokens.paper),
          'circle-stroke-color': hexColor(tokens.text),
          'circle-stroke-width': spotEndStroke,
        },
      _ => {
          'circle-radius': widthByZoom(_stopRadius),
          'circle-color': hexColor(tokens.paper),
          'circle-stroke-color': hexColor(tokens.text),
          'circle-stroke-width': 2,
        },
    };

/// 기준역 고리의 속성. [image]는 [spotRingImage]다.
Map<String, Object> spotRingProperties(Object image, {required bool large}) => {
      'icon-image': image,
      'icon-size': widthByZoom(spotRingRadii, scale: 1 / (large ? spotRingImageRadius.large : spotRingImageRadius.small)),
      'icon-allow-overlap': true,
      'icon-ignore-placement': false,
      'icon-padding': 0,
    };

/// 기준역 이름 캡슐의 속성.
Map<String, Object> spotPillProperties(Object image) => {
      'icon-image': image,
      'icon-size': widthByZoom(spotPillSizes, scale: 1 / spotPillFontSize),
      'icon-anchor': 'top',
      'icon-offset': [0, _pillDrop],
      'icon-allow-overlap': true,
      'icon-ignore-placement': false,
      'icon-padding': 1,
    };

const _paintKeys = {'text-color', 'text-opacity', 'text-halo-color', 'text-halo-width'};

bool _isLayout(String key) =>
    key == 'line-cap' || key == 'line-join' || (key.startsWith('icon-') || key.startsWith('text-') || key.startsWith('symbol-')) && !_paintKeys.contains(key);

/// 속성 맵을 스타일 JSON의 layout과 paint로 나눠 [layer]에 덮는다.
Map<String, Object> withProperties(Map<String, Object> layer, Map<String, Object> properties) => {
      ...layer,
      'layout': {...?(layer['layout'] as Map<String, Object>?), for (final MapEntry(:key, :value) in properties.entries) if (_isLayout(key)) key: value},
      'paint': {...?(layer['paint'] as Map<String, Object>?), for (final MapEntry(:key, :value) in properties.entries) if (!_isLayout(key)) key: value},
    };

const _lineZooms = {spotCoreClosedFarLayer: (null, spotDashMinZoom), spotCoreClosedLayer: (spotDashMinZoom, null)};

/// 선과 역 점의 층. 모두 빈 필터로 시작한다. [files]는 선형 파일(출처, 층 이름의 꼬리)이다.
List<Map<String, Object>> spotGroundLayers(List<(String, String)> files, AppTokens tokens) => [
      for (final layer in spotLineLayers)
        for (final (source, suffix) in files)
          withProperties({
            'id': '$layer$suffix',
            'type': 'line',
            'source': source,
            'source-layer': 'edge',
            'minzoom': ?_lineZooms[layer]?.$1,
            'maxzoom': ?_lineZooms[layer]?.$2,
            'filter': noneFilter,
          }, spotLineProperties(layer, tokens)),
      for (final layer in spotDotLayers)
        for (final (id, source, sourceLayer) in _stationTwins(layer, files))
          {
            'id': id,
            'type': 'circle',
            'source': source,
            'source-layer': sourceLayer,
            'minzoom': spotTileMinZoom,
            'filter': noneFilter,
            'paint': layer == spotPassLayer ? spotPassProperties(tokens) : _stopPaint(layer, tokens),
          },
      {
        'id': spotFarDotLayer,
        'type': 'circle',
        'source': spotFarSource,
        'maxzoom': spotTileMinZoom,
        'filter': _farShown,
        'layout': {
          'circle-sort-key': ['-', 0, ['get', 'rank']],
        },
        'paint': {
          'circle-radius': [
            'interpolate',
            ['linear'],
            ['zoom'],
            for (final (i, zoom) in const [4, 8, 11].indexed) ...[
              zoom,
              ['match', ['get', 'kind'], 'end', _endRadius[i], 'partial', _stopRadius[i] * spotPartialScale, _stopRadius[i]],
            ],
          ],
          'circle-color': hexColor(tokens.paper),
          'circle-stroke-color': ['match', ['get', 'kind'], 'partial', hexColor(tokens.textMuted), hexColor(tokens.text)],
          'circle-stroke-width': ['match', ['get', 'kind'], 'end', spotEndStroke, 'partial', 1.5, 2],
        },
      },
    ];

/// 일반 역과 환승역의 짝(둘 다 두 파일): 층 이름, 출처, 출처 안의 층. 환승역은 대상의 선 위에 선 점이고, 모양은 일반 역과 하나하나 같다.
List<(String, String, String)> _stationTwins(String layer, List<(String, String)> files) => [
      for (final (source, suffix) in files) ('$layer$suffix', source, 'station'),
      for (final (source, suffix) in files) ('${spotHubLayer(layer)}$suffix', source, 'linestop'),
    ];

/// 기준역의 고리와 캡슐은 경로 밖이면 통합 노드에도 선다.
List<(String, String, String)> _anchorTwins(String layer, List<(String, String)> files) => [
      ..._stationTwins(layer, files),
      (spotOutsideLayer(layer), 'rail', 'hubnode'),
    ];

/// 저배율 점과 이름: 그 배율부터 보이기로 한 역만
const _farShown = ['>=', ['zoom'], ['get', 'from']];

/// 역 이름·고른 역·기준역의 층. 지도의 맨 위에 둔다. 지도 엔진은 위 층의 기호부터 자리를 잡으므로 기준역 캡슐 > 시종착 > 정차역 > 통과역 차례로 남는다.
List<Map<String, Object>> spotTopLayers(List<(String, String)> files, AppTokens tokens) {
  final dark = isDarkMapTokens(tokens);
  Map<String, Object> ring(num stroke) => {
        'circle-radius': widthByZoom(spotRingRadii, scale: 0.9),
        'circle-color': hexColor(tokens.text),
        'circle-opacity': 0,
        'circle-stroke-color': hexColor(tokens.text),
        'circle-stroke-width': stroke,
      };
  return [
    for (final layer in spotNameLayers)
      for (final (id, source, sourceLayer) in _stationTwins(layer, files))
        {
          'id': id,
          'type': 'symbol',
          'source': source,
          'source-layer': sourceLayer,
          'minzoom': layer == spotPassNameLayer ? _passNameMinZoom : spotTileMinZoom,
          'filter': noneFilter,
          'layout': {
            'text-field': [
              'coalesce',
              ['get', LocaleSettings.currentLocale.languageCode],
              ['get', 'ja'],
            ],
            'text-font': ['Noto Sans Regular'],
            'text-size': layer == spotPassNameLayer ? 9.5 : 11,
            'text-variable-anchor': ['top', 'bottom', 'right', 'left'],
            'text-radial-offset': layer == spotPassNameLayer ? 0.7 : 1.0,
            // 큰 환승역의 이름이 먼저 자리를 잡는다
            'symbol-sort-key': ['-', 0, ['length', ['coalesce', ['get', 'nodes'], '']]],
          },
          'paint': {
            'text-color': hexColor(layer == spotPassNameLayer ? tokens.textPassing : tokens.text),
            'text-halo-color': hexColor(tokens.land),
            'text-halo-width': 1.4,
          },
        },
    {
      'id': spotFarLabelLayer,
      'type': 'symbol',
      'source': spotFarSource,
      'maxzoom': spotTileMinZoom,
      'filter': ['all', _farShown, ['!=', ['get', 'name'], '']],
      'layout': {
        'text-field': ['get', 'name'],
        'text-font': ['Noto Sans Regular'],
        'text-size': 11,
        'text-variable-anchor': ['top', 'bottom', 'right', 'left'],
        'text-radial-offset': 0.9,
        'symbol-sort-key': ['get', 'rank'],
      },
      'paint': {
        'text-color': hexColor(tokens.text),
        'text-halo-color': hexColor(tokens.land),
        'text-halo-width': 1.4,
      },
    },
    {
      'id': spotPickedFarLayer,
      'type': 'circle',
      'source': spotFarSource,
      'maxzoom': spotTileMinZoom,
      'filter': _nodeFilter(null),
      'paint': ring(1.5),
    },
    for (final (id, source, sourceLayer) in _stationTwins(spotPickedLayer, files))
      {
        'id': id,
        'type': 'circle',
        'source': source,
        'source-layer': sourceLayer,
        'minzoom': spotTileMinZoom,
        'filter': noneFilter,
        'paint': ring(1.5),
      },
    // 기준역. GeoJSON(z10 미만)과 타일(z10부터)이 배율을 나눠 맡아 두 자리에 함께 보이지 않는다
    {
      'id': spotAnchorDotLayer,
      'type': 'circle',
      'source': spotAnchorSource,
      'maxzoom': spotTileMinZoom,
      'filter': ['<', ['zoom'], ['get', 'until']],
      'paint': {'circle-radius': _targetDotRadius, 'circle-color': hexColor(tokens.text)},
    },
    withProperties({
      'id': spotAnchorFarRingLayer,
      'type': 'symbol',
      'source': spotAnchorSource,
      'maxzoom': spotTileMinZoom,
    }, spotRingProperties(const ['get', 'ring'], large: false)),
    for (final (id, source, sourceLayer) in _anchorTwins(spotAnchorRingLayer, files))
      withProperties({
        'id': id,
        'type': 'symbol',
        'source': source,
        'source-layer': sourceLayer,
        'minzoom': spotTileMinZoom,
        'filter': noneFilter,
      }, spotRingProperties(spotRingImage(SpotRing.stop, large: true, dark: dark), large: true)),
    withProperties({
      'id': spotAnchorFarPillLayer,
      'type': 'symbol',
      'source': spotAnchorSource,
      'maxzoom': spotTileMinZoom,
    }, spotPillProperties(const ['get', 'pill'])),
    for (final (id, source, sourceLayer) in _anchorTwins(spotAnchorPillLayer, files))
      withProperties({
        'id': id,
        'type': 'symbol',
        'source': source,
        'source-layer': sourceLayer,
        'minzoom': spotTileMinZoom,
        'filter': noneFilter,
      }, spotPillProperties('')),
  ];
}

List<Object> _nodeFilter(String? node) => ['==', ['get', 'node'], node ?? ''];

/// 과녁 점이 사라지는 배율. 통과역·폐역과 정차역을 모르는 열차의 역은 저배율 GeoJSON에 점이 없어 타일이 시작할 때까지 과녁 점이 맡는다.
double _targetUntil(AnchorRole? role) => switch (role) {
      AnchorRole.pass || AnchorRole.unknown || AnchorRole.closed => spotTileMinZoom,
      AnchorRole.stop || AnchorRole.partial || AnchorRole.outside || null => spotTargetDotMaxZoom,
    };

/// 기준역 고리의 꼴. 정차역을 모르면 선다고 말할 수 없으므로 통과와 같은 점선이다. 이 노선이 서지 않게 된 역도 같다.
SpotRing spotRingOf(AnchorRole? role) => switch (role) {
      AnchorRole.stop || AnchorRole.partial => SpotRing.stop,
      AnchorRole.pass || AnchorRole.unknown || AnchorRole.closed => SpotRing.pass,
      AnchorRole.outside || null => SpotRing.outside,
    };

/// 기준역 이름 캡슐의 그림 이름. 그림에 든 것이 하나라도 다르면 이름이 다르다: 지도 엔진은 같은 이름의 앞 그림을 다시 쓴다.
/// [day]는 역 이름을 읽은 날이다. 없으면 지금 이름이다.
String spotPillImage(String node, AnchorRole? role, {required bool dark, required String language, required double ratio, String? day}) =>
    'spot-pill-$node-${role?.name}-${dark ? 'd' : 'l'}-$language-${ratio.toStringAsFixed(2)}${day == null ? '' : '-$day'}';

/// 타일의 역 점 하나: 환승역의 점은 (`k`, 번호), 일반 역은 (`g`, 번호)다. 두 번호는 서로 겹친다.
typedef SpotHit = (String property, int value);

/// 타일에서 읽은 점의 속성 [properties]가 가리키는 점. 역의 점이 아니면 null이다.
SpotHit? spotHitOf(Map<Object?, Object?> properties) => switch (properties) {
      {'k': final num key} => ('k', key.toInt()),
      {'g': final num site} => ('g', site.toInt()),
      _ => null,
    };

/// 대상 하나를 그리는 데 지도에 보낼 것. 층 이름은 꼬리까지 붙은 것이다.
final class SpotlightPlan {
  const SpotlightPlan({required this.filters, required this.properties, required this.hitNodes});

  final Map<String, List<Object>> filters;
  final Map<String, Map<String, Object>> properties;

  /// 누른 점의 열쇠 → 대상의 노드.
  final Map<SpotHit, String> hitNodes;

  static SpotlightPlan? _none;

  /// 아무것도 그리지 않는다.
  static SpotlightPlan get none => _none ??= SpotlightPlan(filters: {
        for (final layer in [...spotLineLayers, for (final layer in spotStationLayers) ...[layer, spotHubLayer(layer)]]) ...{layer: noneFilter, '$layer$osmSuffix': noneFilter},
        for (final layer in spotOutsideLayers) spotOutsideLayer(layer): noneFilter,
        spotPickedFarLayer: _nodeFilter(null),
      }, properties: const {}, hitNodes: const {});

  /// [shape]를 그린다. [pill]은 기준역 이름 캡슐의 그림([spotPillImage]), [picked]는 누른 역이다.
  factory SpotlightPlan.of(SpotlightShape shape, {required Network network, required AppTokens tokens, String? picked, String pill = ''}) {
    final branch = shape.active;
    final land = _rgb(tokens.land), text = _rgb(tokens.text), neutral = _rgb(tokens.routeNeutral);
    final hues = spotlightHues(branch.edges, neutral: neutral);
    final alt = {for (final MapEntry(:key, :value) in spotlightHues(shape.altBranchEdges, neutral: neutral).entries) key: spotlightAltBranchColor(value, text, land)};
    final cased = needsSpotlightCasingForTarget(hues: hues.values, landHex: land, hasMultipleBranches: shape.hasMultipleBranches);
    Map<int, int> pick(Map<int, int> from, bool Function(int n) test) => {for (final MapEntry(:key, :value) in from.entries) if (test(key)) key: value};
    final open = pick(hues, (n) => !branch.closedEdges.contains(n)), closed = pick(hues, branch.closedEdges.contains);
    final lines = <String, Map<int, int>>{
      spotAltLayer: pick(alt, (n) => !shape.altBranchClosedEdges.contains(n)),
      spotAltClosedLayer: pick(alt, shape.altBranchClosedEdges.contains),
      spotHaloLayer: hues,
      spotCasingLayer: cased ? {for (final MapEntry(:key, :value) in hues.entries) key: spotlightCasingColor(value, text)} : const {},
      spotCoreLayer: open,
      spotCoreClosedFarLayer: closed,
      spotCoreClosedLayer: closed,
    };

    final filters = Map.of(none.filters);
    final properties = <String, Map<String, Object>>{};
    void twin(String layer, List<Object> filter, [Map<String, Object>? props]) {
      for (final id in [layer, '$layer$osmSuffix']) {
        filters[id] = filter;
        if (props != null) properties[id] = props;
      }
    }

    for (final MapEntry(key: layer, value: colors) in lines.entries) {
      if (colors.isEmpty) continue;
      twin(layer, matchInts('n', colors.keys.toSet()),
          layer == spotHaloLayer ? null : spotLineProperties(layer, tokens, color: spotlightColorExpression(colors, fallback: neutral)));
    }

    void stations(String layer, SpotStationKeys keys, {List<Object>? also, Map<String, Object>? props, Map<String, Object>? hubProps, bool closedToo = false}) {
      if (keys.sites.isNotEmpty) {
        twin(
            layer,
            [
              'all',
              ['!', ['has', 'sh']],
              if (!shape.hasClosedContent && !closedToo) ['==', ['get', 'closed'], 0],
              ?also,
              matchInts('g', keys.sites),
            ],
            props);
      }
      if (keys.hubs.isNotEmpty) {
        twin(spotHubLayer(layer), also == null ? matchInts('k', keys.hubs) : ['all', also, matchInts('k', keys.hubs)], hubProps ?? props);
      }
    }

    final anchorNode = shape.anchorHasPosition ? shape.matchedAnchorNodeId ?? shape.anchorNodeId : null;
    final outsideHub = anchorNode != null && shape.matchedAnchorNodeId == null ? spotHubOf(network, anchorNode) : null;
    final anchor = spotStationKeys(network, [?anchorNode], branch.hubStops);
    final ends = SpotStationKeys(sites: branch.endKeys.sites.intersection(branch.stopKeys.sites), hubs: branch.endKeys.hubs.intersection(branch.stopKeys.hubs));
    final stops = branch.stopKeys.without(ends);
    // 정차역을 모르는 열차에는 통과역 점이 없다. 기준역만은 고리 안에 점을 둔다
    final passes = shape.anchorRole == AnchorRole.unknown ? branch.passKeys.and(anchor) : branch.passKeys;
    Map<String, Object> passing(List<Object>? at) => spotPassProperties(tokens, minZoom: branch.passingMinZoom, anchor: at);
    stations(
      spotPassLayer,
      passes,
      props: passing(anchor.sites.isEmpty ? null : matchInts('g', anchor.sites)),
      hubProps: passing(anchor.hubs.isEmpty ? null : matchInts('k', anchor.hubs)),
    );
    stations(spotPartialLayer, branch.partialKeys);
    stations(spotStopLayer, stops);
    stations(spotEndLayer, ends);
    // 기준역의 이름은 캡슐이 적는다
    final passFrom = branch.passingMinZoom + _passNameDelay;
    stations(spotPassNameLayer, branch.passKeys.without(anchor), also: passFrom > _passNameMinZoom ? ['>=', ['zoom'], passFrom] : null);
    stations(spotNameLayer, stops.and(branch.partialKeys).without(anchor));
    stations(spotEndNameLayer, ends.without(anchor));

    if (picked != null) {
      stations(spotPickedLayer, spotStationKeys(network, [picked], branch.hubStops));
      filters[spotPickedFarLayer] = _nodeFilter(picked);
    }
    if (anchorNode != null) {
      final dark = isDarkMapTokens(tokens);
      // 기준역은 역 하나로 정해져 있다. 폐선이 없는 대상의 경로 밖 폐역이어도 그 고리와 캡슐은 보인다
      for (final (layer, props) in [
        (spotAnchorRingLayer, spotRingProperties(spotRingImage(spotRingOf(shape.anchorRole), large: true, dark: dark), large: true)),
        (spotAnchorPillLayer, spotPillProperties(pill)),
      ]) {
        if (outsideHub == null) {
          stations(layer, anchor, closedToo: true, props: props);
          continue;
        }
        // 대상의 선에 이 환승역의 점이 없다. 폐선이 섞인 환승역의 통합 노드는 두 벌이라 대상이 정한 한 벌만 고른다
        filters[spotOutsideLayer(layer)] = ['all', ['!=', ['coalesce', ['get', 'sc'], ''], shape.excludedSc], matchStrings('sh', {outsideHub})];
        properties[spotOutsideLayer(layer)] = props;
      }
    }

    final hits = <SpotHit, String>{};
    for (final node in [...branch.stops, ...branch.partialStops, ...branch.passes]) {
      final keys = spotStationKeys(network, [node], branch.hubStops);
      for (final hit in [for (final site in keys.sites) ('g', site), for (final key in keys.hubs) ('k', key)]) {
        hits[hit] ??= node;
      }
    }
    return SpotlightPlan(filters: filters, properties: properties, hitNodes: hits);
  }
}

extension on SpotStationKeys {
  SpotStationKeys without(SpotStationKeys other) => SpotStationKeys(sites: sites.difference(other.sites), hubs: hubs.difference(other.hubs));
  SpotStationKeys and(SpotStationKeys other) => SpotStationKeys(sites: sites.union(other.sites), hubs: hubs.union(other.hubs));
}

/// 대상에서 [node]를 그리는 자리. 경로 위의 환승역은 타일과 같은 점(대상의 선 위), 경로 밖 기준역은 통합 노드다.
(double lat, double lon)? spotPositionOf(SpotlightShape shape, String node, {required Network network, required SpotPlaces places}) => spotStationPosition(
      network,
      node,
      places,
      hasClosedContent: shape.hasClosedContent,
      stops: node == shape.anchorNodeId && shape.matchedAnchorNodeId == null ? null : shape.active.hubStops,
    );

/// 저배율에서 시종착이 아닌 역이 보이기 시작하는 배율과, 이웃한 점 사이에 두는 화면 간격(dp)
const _farFrom = 7, _farGap = 18.0;

/// z10 미만의 정차역. 시종착은 늘 보이고, 나머지는 [spotStopRank] 차례대로 자리가 나는 배율부터 보인다. 자리가 나지 않는 역은 z10부터 타일이 그린다.
/// 기준역은 이름을 캡슐이 적으므로 이름을 비우고, 시종착 다음으로 자리를 잡아 과녁 점이 끝나는 배율부터 늘 보인다: 고리 안이 비지 않고 과녁 점과 겹치지도
/// 않는다. 좌표를 모르는 역은 없다.
Map<String, Object> spotFarGeoJson(SpotlightShape shape, {required Network network, required SpotPlaces places, required Map<String, String> names}) {
  final branch = shape.active;
  final anchor = spotStationKeys(network, [?shape.matchedAnchorNodeId], branch.hubStops);
  final ranks = spotStopRank(network, branch).entries.toList()..sort((a, b) => a.value - b.value);
  final anchored = {
    for (final MapEntry(key: node) in ranks)
      if (spotStationKeys(network, [node], branch.hubStops) case final keys when keys.sites.any(anchor.sites.contains) || keys.hubs.any(anchor.hubs.contains)) node,
  };
  int turn(String node) => branch.ends.contains(node) ? 0 : anchored.contains(node) ? 1 : 2;
  final ranked = [for (final at in const [0, 1, 2]) ...ranks.where((entry) => turn(entry.key) == at)];
  final shown = <({double x, double y, int from})>[];
  final features = <Map<String, Object>>[];
  for (final MapEntry(key: node, value: rank) in ranked) {
    final at = spotPositionOf(shape, node, network: network, places: places);
    if (at == null) continue;
    final x = mercatorX(at.$2), y = mercatorY(at.$1);
    final end = branch.ends.contains(node), here = anchored.contains(node);
    var from = end || here ? 0 : _farFrom;
    if (!end && !here) {
      // 앞서 자리를 잡은 역과 모두 떨어지는 가장 낮은 배율
      while (from < spotTileMinZoom && shown.any((other) => other.from <= from && math.max((other.x - x).abs(), (other.y - y).abs()) * worldSize(from.toDouble()) < _farGap)) {
        from++;
      }
      if (from >= spotTileMinZoom) continue;
    }
    shown.add((x: x, y: y, from: from));
    features.add({
      'type': 'Feature',
      'geometry': {'type': 'Point', 'coordinates': [at.$2, at.$1]},
      'properties': {
        'node': node,
        'name': here ? '' : names[node] ?? '',
        'kind': end ? 'end' : branch.partialStops.contains(node) ? 'partial' : 'stop',
        'rank': rank,
        'from': here && !end ? _targetUntil(shape.anchorRole) : from,
      },
    });
  }
  return {'type': 'FeatureCollection', 'features': features};
}

/// z10 미만의 기준역. 고리와 캡슐의 그림 이름을 적는다. 자리를 모르면 비어 있다.
Map<String, Object> spotAnchorGeoJson(SpotlightShape shape, {required Network network, required SpotPlaces places, required String pill, required bool dark}) {
  final node = shape.matchedAnchorNodeId ?? shape.anchorNodeId;
  final at = node == null || !shape.anchorHasPosition ? null : spotPositionOf(shape, node, network: network, places: places);
  return {
    'type': 'FeatureCollection',
    'features': [
      if (at != null)
        {
          'type': 'Feature',
          'geometry': {'type': 'Point', 'coordinates': [at.$2, at.$1]},
          'properties': {'ring': spotRingImage(spotRingOf(shape.anchorRole), large: false, dark: dark), 'pill': pill, 'until': _targetUntil(shape.anchorRole)},
        },
    ],
  };
}

/// 범례에 적을 것: 지금 대상에 실제로 나오는 기호만이다.
typedef SpotlightMarks = ({bool stop, bool partial, bool pass, bool anchor, bool closed, bool alt});

SpotlightMarks spotlightMarksOf(SpotlightShape shape) => (
      stop: shape.active.stops.isNotEmpty,
      partial: shape.active.partialStops.isNotEmpty,
      pass: shape.active.passes.isNotEmpty,
      anchor: shape.anchorHasPosition,
      closed: shape.active.closedEdges.isNotEmpty || shape.altBranchClosedEdges.isNotEmpty,
      alt: shape.altBranchEdges.isNotEmpty,
    );
