import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_gl/maplibre_gl.dart' show CameraPosition, LatLng;
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/spotlight_provider.dart';
import 'package:noriori/app/theme/tokens.dart';
import 'package:noriori/features/map/fit_camera.dart';
import 'package:noriori/features/map/controller/map_places.dart';
import 'package:noriori/features/map/map_base_layers.dart' show hexColor;
import 'package:noriori/features/map/map_style.dart';
import 'package:noriori/features/map/mercator.dart';
import 'package:noriori/features/map/ui/map_home_screen.dart';
import 'package:noriori/features/record/controller/record_list_controller.dart';
import 'package:noriori/features/record/controller/station_detail_controller.dart' show StationTarget, stationPanelProvider;
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../packages/noriori_store/test/rail_tiles.dart';
import 'real_pack_rig.dart';
import 'station_rig.dart';

// 환승역의 노선별 역 점(타일 `linestop`, DESIGN §7.2·§7.5)의 층: 스포트라이트와 노선 단독 보기만 쓰고, 일반 역과 크기가 같으며, 통합 노드와 함께 보이지 않는다.

/// 지도 엔진의 필터 식을 점 하나([properties])에 푼다. 앱이 쓰는 꼴만 안다.
Object? _eval(Object? expression, Map<String, Object?> properties, double zoom) {
  if (expression is! List) return expression;
  Object? at(int i) => _eval(expression[i], properties, zoom);
  Iterable<Object?> rest() => [for (var i = 1; i < expression.length; i++) at(i)];
  return switch (expression.first) {
    'get' => properties[expression[1]],
    'has' => properties.containsKey(expression[1]),
    'zoom' => zoom,
    'to-string' => '${at(1)}',
    'coalesce' => rest().nonNulls.firstOrNull,
    'all' => rest().every((value) => value == true),
    'any' => rest().any((value) => value == true),
    '!' => at(1) != true,
    '==' => at(1) == at(2),
    '!=' => at(1) != at(2),
    '>=' => (at(1)! as num) >= (at(2)! as num),
    '<=' => (at(1)! as num) <= (at(2)! as num),
    '<' => (at(1)! as num) < (at(2)! as num),
    'step' => () {
        var i = 2;
        while (i + 1 < expression.length && (at(1)! as num) >= (expression[i + 1] as num)) {
          i += 2;
        }
        return at(i);
      }(),
    'match' => (expression[2] as List).contains(at(1)) ? at(3) : at(4),
    'case' => () {
        for (var i = 1; i + 1 < expression.length; i += 2) {
          if (at(i) == true) return at(i + 1);
        }
        return at(expression.length - 1);
      }(),
    'interpolate' => () {
        final stops = [for (var i = 3; i < expression.length; i += 2) ((expression[i] as num).toDouble(), (at(i + 1)! as num).toDouble())];
        final next = stops.indexWhere((stop) => stop.$1 >= zoom);
        if (next < 0) return stops.last.$2;
        if (next == 0) return stops.first.$2;
        final (a, from) = stops[next - 1];
        final (b, to) = stops[next];
        return from + (to - from) * (zoom - a) / (b - a);
      }(),
    final other => throw UnsupportedError('$other'),
  };
}

bool _picks(Object? filter, Map<String, Object?> properties, {double zoom = 14}) => _eval(filter, properties, zoom) == true;

List<Map<String, Object?>> _layers({bool osm = true, AppTokens tokens = AppTokens.light}) => [
      for (final layer in (jsonDecode(railStyle(tiles: 'rail.pmtiles', osmTiles: osm ? 'rail-osm.pmtiles' : null, tokens: tokens)) as Map)['layers'] as List)
        layer as Map<String, Object?>,
    ];

final _style = {for (final layer in _layers()) layer['id']! as String: layer};

/// [properties]의 점이 [zoom]에서 층 [id]에 보이는 진하기
double _shown(String id, double zoom, [Map<String, Object?> properties = const {}]) {
  final layer = _style[id]!;
  if (zoom < ((layer['minzoom'] as num?) ?? 0) || zoom >= ((layer['maxzoom'] as num?) ?? 99)) return 0;
  final paint = layer['paint']! as Map;
  return (_eval(paint['circle-stroke-opacity'] ?? paint['icon-opacity'] ?? 1, properties, zoom)! as num).toDouble();
}

void main() {
  late RealPack rig;
  // 열쇠마다 타일의 점. 두 선형 파일의 것을 합쳤다
  final points = <int, Map<String, Object?>>{};
  // 지도 자리마다 일반 역의 점이 폐역인가
  final closedSites = <int, bool>{};
  setUpAll(() async {
    if (noPack != null) return;
    rig = await RealPack.open();
    for (final file in ['rail', 'rail-osm']) {
      for (final point in tilePoints(File('assets/pack/$file.pmtiles'), 'linestop', zoom: 14)) {
        points[point.properties['k']! as int] = point.properties;
      }
      for (final point in tilePoints(File('assets/pack/$file.pmtiles'), 'station', zoom: 14)) {
        closedSites[point.properties['g']! as int] = point.properties['closed'] == 1;
      }
    }
  });
  tearDownAll(() async {
    if (noPack == null) await rig.close();
  });

  group('층의 모양', () {
    for (final tokens in [AppTokens.light, AppTokens.dark]) {
      final name = tokens == AppTokens.light ? '밝은 화면' : '어두운 화면';
      test('$name: 스포트라이트의 환승역 층은 일반 역의 짝과 출처의 층만 다르다. 두 선형 파일에 모두 있다', () {
        final layers = {for (final layer in _layers(tokens: tokens)) layer['id']! as String: layer};
        for (final layer in spotStationLayers) {
          for (final suffix in ['', osmSuffix]) {
            final own = layers['$layer$suffix']!, hub = layers['${spotHubLayer(layer)}$suffix']!;
            expect([own['source-layer'], hub['source-layer']], ['station', 'linestop'], reason: layer);
            expect({...hub}..removeWhere((key, _) => key == 'id' || key == 'source-layer'), {...own}..removeWhere((key, _) => key == 'id' || key == 'source-layer'),
                reason: layer);
          }
        }
      });

      test('$name: 단독 보기의 환승역 점은 어느 배율에서나 일반 역과 크기·테·색이 같다', () {
        final layers = {for (final layer in _layers(tokens: tokens)) layer['id']! as String: layer};
        final twins = {
          soloHubLayer: stationLayer,
          soloHubClosedLayer: stationClosedLayer,
          selectedSoloHubLayer: selectedStationLayer,
          selectedSoloHubClosedLayer: selectedStationLayer,
          for (final (i, id) in markLayers(soloHubMarkBase).indexed) id: markLayers(stationMarkBase)[i],
        };
        for (final MapEntry(key: id, value: station) in twins.entries) {
          for (final suffix in ['', osmSuffix]) {
            final own = layers['$id$suffix']!, plain = layers['$station$suffix']!;
            expect([own['type'], own['source'], own['source-layer'], own['minzoom']], ['circle', plain['source'], 'linestop', plain['minzoom']], reason: id);
            final paint = own['paint']! as Map, want = plain['paint']! as Map;
            expect(paint.keys.toSet(), want.keys.toSet());
            for (final key in want.keys.where((key) => !'$key'.endsWith('opacity'))) {
              expect(paint[key], want[key], reason: '$id $key');
            }
          }
        }
        for (final (i, id) in soloHubSplitLayers.indexed) {
          expect(layers[id]!['layout'], layers[stationSplitLayers[i]]!['layout'], reason: id);
        }
      });
    }

    test('linestop의 모든 원은 크기가 같은 일반 역의 층이 있다: 승강장만 한 작은 점이 없다', () {
      final layers = _layers();
      String shape(Map<String, Object?> layer) {
        final paint = layer['paint']! as Map;
        return jsonEncode([paint['circle-radius'], paint['circle-stroke-width'], layer['minzoom']]);
      }

      final stations = {for (final layer in layers) if (layer['type'] == 'circle' && layer['source-layer'] == 'station') shape(layer)};
      final stops = [for (final layer in layers) if (layer['type'] == 'circle' && layer['source-layer'] == 'linestop') layer];
      expect(stops, hasLength(2 * (spotDotLayers.length + 1 + 4 + markLayers(soloHubMarkBase).length)));
      for (final layer in stops) {
        expect(stations, contains(shape(layer)), reason: '${layer['id']}');
      }
    });

    test('단독 보기의 점은 통합 노드와 같이 z8.5~9.5에, 폐역은 일반 폐역과 같이 z11.5~12에 나타나 사라지지 않는다. 끝 역의 저배율 점은 그때까지 남는다', () {
      for (var zoom = 8.0; zoom <= 18; zoom += 0.125) {
        expect(_shown(soloHubLayer, zoom), _shown(hubNodeLayer, zoom), reason: 'z$zoom');
        expect(_shown(soloHubClosedLayer, zoom), _shown(stationClosedLayer, zoom), reason: 'z$zoom');
        expect(_shown(selectedSoloHubLayer, zoom), _shown(soloHubLayer, zoom), reason: '고리 z$zoom');
        expect(_shown(selectedSoloHubClosedLayer, zoom), _shown(soloHubClosedLayer, zoom), reason: '폐역 고리 z$zoom');
        for (final (layer, end) in const [
          (soloHubLayer, {'closed': 0, 'hub': 1}),
          (soloHubClosedLayer, {'closed': 1, 'hub': 1, 'late': 1}),
          (stationLayer, {'closed': 0}),
          // 노선에서는 폐역이어도 다른 노선이 서면 타일의 점은 지금 역이다
          (stationLayer, {'closed': 1}),
          (stationClosedLayer, {'closed': 1, 'late': 1}),
        ]) {
          expect(math.max(_shown(layer, zoom), _shown(soloStationDotLayer, zoom, end)), greaterThan(.4), reason: '끝 역 $end z$zoom');
        }
      }
    });

    test('저배율의 끝 역 점은 타일의 지금 역 점이나 탄 표시가 다 나타난 뒤에는 없다: 환승역 z9.5, 일반 역 z11. 타지 않은 폐역만 z12까지 남는다', () {
      for (final closed in [0, 1]) {
        for (var zoom = 9.5; zoom <= 18; zoom += 0.125) {
          expect(_shown(soloStationDotLayer, zoom, {'closed': closed, 'hub': 1}), 0, reason: '환승역 $closed z$zoom');
          for (final mark in [...markLayers(soloHubMarkBase), ...soloHubSplitLayers]) {
            expect(_shown(mark, zoom), 1, reason: '$mark z$zoom');
          }
          if (zoom < 11) continue;
          expect(_shown(soloStationDotLayer, zoom, {'closed': closed}), 0, reason: '일반 역 $closed z$zoom');
          for (final mark in markLayers(stationMarkBase)) {
            expect(_shown(mark, zoom), 1, reason: '$mark z$zoom');
          }
        }
      }
      expect([for (final zoom in [9.5, 11.0, 11.5, 11.75, 12.0]) _shown(soloStationDotLayer, zoom, {'closed': 1, 'late': 1})], [1, 1, 1, .5, 0]);
    });

    test('처음 스타일의 linestop 층은 모두 비어 있다: 보통 지도에는 하나도 보이지 않는다', () {
      for (final osm in [true, false]) {
        final stops = [for (final layer in _layers(osm: osm)) if (layer['source-layer'] == 'linestop') layer];
        expect(stops.map((layer) => layer['id']).toSet(), {
          for (final layer in [...soloHubLayers, for (final layer in spotStationLayers) spotHubLayer(layer)])
            for (final suffix in ['', if (osm) osmSuffix]) '$layer$suffix',
        });
        for (final layer in stops) {
          expect([for (final closed in [0, 1]) _picks(layer['filter'], {'k': 7, 'closed': closed})], [false, false], reason: '${layer['id']}');
        }
      }
      for (final MapEntry(key: id, value: filter) in {
        ...soloHubFilters(const [], showClosed: true),
        for (final MapEntry(:key, :value) in markFilters(const StationPaints(hubs: {'sh_a': MarkPaint(StationMark.passed)}), showClosed: true).entries)
          if (key.startsWith(soloHubMarkBase)) key: value,
      }.entries) {
        expect(filter, noneFilter, reason: id);
      }
    });
  });

  group('전국', () {
    test('모든 노선·계통·열차의 스포트라이트: 환승역은 한 층에 한 번 그려지고 이름과 탭이 그 역이며, 통합 노드는 경로 밖 기준역뿐이다', skip: noPack, () async {
      final container = rig.container();
      addTearDown(container.dispose);
      final resolver = await container.read(spotlightResolverProvider.future);
      final data = rig.network.data;
      final bad = <String>[];
      var drawn = 0, plans = 0;
      for (final (id, ref) in [
        for (final line in data.lineOrder) (line, SpotLine(line)),
        for (final service in data.services) (service.id, SpotService(service.id)),
        for (final train in data.trains) (train.id, SpotTrain(train.id)),
      ]) {
        final shape = resolver.resolve(ref);
        if (shape == null) continue;
        plans++;
        final branch = shape.active;
        final plan = SpotlightPlan.of(shape, network: rig.network, tokens: AppTokens.light);
        for (final layer in spotStationLayers) {
          if (jsonEncode(plan.filters[spotHubLayer(layer)]) != jsonEncode(plan.filters['${spotHubLayer(layer)}$osmSuffix'])) bad.add('$id $layer 두 파일이 다르다');
        }
        for (final layer in spotOutsideLayers) {
          if (plan.filters[spotOutsideLayer(layer)] != noneFilter) bad.add('$id 통합 노드');
        }
        List<String> on(List<String> layers, int key) => [
              for (final layer in layers)
                if (_picks(plan.filters[spotHubLayer(layer)], points[key]!, zoom: 18)) layer,
            ];
        for (final (nodes, layers, names) in [
          (branch.stops, const [spotStopLayer, spotEndLayer], const [spotNameLayer, spotEndNameLayer]),
          (branch.partialStops, const [spotPartialLayer], const [spotNameLayer]),
          (branch.passes, const [spotPassLayer], const [spotPassNameLayer]),
        ]) {
          for (final node in nodes) {
            final stop = branch.hubStops.of(node);
            if (stop == null) continue;
            drawn++;
            final dots = on(spotDotLayers, stop.key), labels = on(spotNameLayers, stop.key);
            if (dots.length != 1 || !layers.contains(dots.single)) bad.add('$id $node 점 $dots');
            if (labels.length != 1 || !names.contains(labels.single)) bad.add('$id $node 이름 $labels');
            if (plan.hitNodes[spotHitOf(points[stop.key]!)] != node) bad.add('$id $node 탭');
          }
        }
      }
      printOnFailure('대상 $plans, 환승역 $drawn');
      expect(bad, isEmpty);
      expect([plans, drawn], [greaterThan(1800), greaterThan(4500)]);
    });

    test('기준역의 고리 안은 어느 배율에서나 점이 하나다: 저배율은 과녁 점, z8.5부터 정차역 점, 통과·폐역·정차 모름은 z10까지 과녁 점 뒤에 타일의 점이다', skip: noPack, () async {
      final container = rig.container();
      addTearDown(container.dispose);
      final resolver = await container.read(spotlightResolverProvider.future);
      final places = await container.read(spotPlacesProvider.future);
      final network = rig.network, data = network.data;
      final bad = <String>[];
      final seen = <AnchorRole, int>{};
      for (final ref in <SpotlightRef>[
        for (final line in data.lineOrder) SpotLine(line),
        for (final service in data.services) SpotService(service.id),
        for (final train in data.trains) SpotTrain(train.id),
      ]) {
        final plain = resolver.resolve(ref);
        if (plain == null) continue;
        final branch = plain.active;
        final halts = [for (final node in branch.orderedStopNodes) if (!branch.ends.contains(node)) node];
        for (final node in {
          if (halts.isNotEmpty) halts[halts.length ~/ 2],
          ?branch.ends.firstOrNull,
          ?branch.partialStops.firstOrNull,
          ?branch.passes.firstOrNull,
          ?branch.closedStops.firstOrNull,
          if (!plain.stopsKnown) ?branch.runs.expand((run) => run.stations).where((station) => !branch.stops.contains(station.node)).firstOrNull?.node,
        }) {
          final shape = resolver.resolve(ref, anchorNodeId: node)!;
          if (!shape.anchorHasPosition || shape.matchedAnchorNodeId == null) continue;
          final role = shape.anchorRole!, active = shape.active, anchor = shape.matchedAnchorNodeId!;
          final keys = spotStationKeys(network, [anchor], active.hubStops);
          final hub = keys.hubs.firstOrNull, site = keys.sites.firstOrNull;
          final point = hub != null ? points[hub] : site != null && closedSites.containsKey(site) ? {'g': site, 'closed': closedSites[site]! ? 1 : 0} : null;
          if (point == null) continue;
          seen[role] = (seen[role] ?? 0) + 1;
          final plan = SpotlightPlan.of(shape, network: network, tokens: AppTokens.light);
          final until = (((spotAnchorGeoJson(shape, network: network, places: places, pill: 'p', dark: false)['features'] as List).single as Map)['properties'] as Map).cast<String, Object?>();
          final far = [
            for (final feature in spotFarGeoJson(shape, network: network, places: places, names: {anchor: '이름'})['features'] as List)
              if (((feature as Map)['properties'] as Map).cast<String, Object?>() case final own)
                if (spotStationKeys(network, [own['node']! as String], active.hubStops) case final other when other.sites.any(keys.sites.contains) || other.hubs.any(keys.hubs.contains)) own,
          ];
          bool on(String id, double zoom, Object? filter, Map<String, Object?> own) {
            final layer = _style[id]!;
            return zoom >= ((layer['minzoom'] as num?) ?? 0) && zoom < ((layer['maxzoom'] as num?) ?? 99) && _picks(filter, own, zoom: zoom);
          }

          final end = active.ends.contains(anchor);
          for (final zoom in const [5.0, 7.0, 8.25, 8.5, 9.0, 9.75, 10.0, 10.25, 10.5, 11.0, 14.0]) {
            final dots = [
              if (on(spotAnchorDotLayer, zoom, _style[spotAnchorDotLayer]!['filter'], until)) '과녁',
              for (final own in far) if (on(spotFarDotLayer, zoom, _style[spotFarDotLayer]!['filter'], own)) '저배율',
              for (final layer in spotDotLayers)
                for (final id in [layer, spotHubLayer(layer)])
                  if (on(id, zoom, plan.filters[id], point) && (_eval((plan.properties[id] ?? _style[id]!['paint']! as Map)['circle-opacity'] ?? 1, point, zoom)! as num) > 0) id,
            ];
            // 시종착은 처음부터 점이 있어 과녁 점이 그 안에 든다
            final want = end && zoom < spotTargetDotMaxZoom ? 2 : 1;
            if (dots.length != want) bad.add('$ref $anchor ${role.name}${end ? ' 끝' : ''} z$zoom $dots');
          }
        }
      }
      printOnFailure('${bad.length}건, $seen');
      expect(bad.take(20), isEmpty);
      for (final role in [AnchorRole.stop, AnchorRole.partial, AnchorRole.pass, AnchorRole.closed, AnchorRole.unknown]) {
        expect(seen[role] ?? 0, greaterThan(0), reason: '$role');
      }
    });

    test('모든 노선의 단독 보기 × 폐선·연도·승차만: 있어야 할 환승역이 모두 한 층에 한 번 보인다. 폐선을 끄면 지금은 없는 점만 빠진다', skip: noPack, () {
      final network = rig.network, hubs = network.data.hubs;
      final bad = <String>[];
      // 모든 환승역을 지나거나 밟은 기록. 색은 셋을 돌아가며 준다
      const colours = [
        MarkPaint(StationMark.passed, jr: StationMark.passed),
        MarkPaint(StationMark.stepped, other: StationMark.stepped),
        MarkPaint(StationMark.stepped, jr: StationMark.passed, other: StationMark.stepped),
      ];
      final paints = StationPaints(
        hubs: {for (final (i, hub) in hubs.values.toSet().indexed) hub: colours[i % 3]},
        platforms: {for (final node in hubs.keys) node: colours.first},
      );
      final marks = [...markLayers(soloHubMarkBase), ...soloHubSplitLayers];
      var drawn = 0, views = 0;
      for (final line in network.data.lineOrder) {
        final solo = soloLine(network, lineDiagram(network, line, hits: const {}, today: network.data.asOf!), hits: const {});
        final half = {for (final (i, node) in solo.nodes.indexed) if (i.isEven) node};
        for (final (year, ridden, showClosed) in [
          (null, null, true),
          (null, null, false),
          (null, half, true),
          (null, half, false),
          for (final year in const [1950, 1965, 1980, 1995, 2010, 2026]) (year, null, true),
          (1980, half, true),
        ]) {
          views++;
          final dots = soloHubDots(network, line, solo, soloShownNodes(network, line, solo, riddenNodes: ridden, year: year), year: year);
          final want = {
            for (final node in solo.nodes)
              if (hubs.containsKey(node) &&
                  (ridden == null || ridden.contains(node)) &&
                  (year == null ||
                      network.routesAt(node).any((route) =>
                          network.routes[route]!.lineId == line &&
                          network.stops(route).any((stop) => stop.node == node && stop.isStop && ranInYear(stop.period, year).possible))))
                node,
          };
          if (!{for (final dot in dots) dot.node}.containsAll(want) || dots.length != want.length) bad.add('$line $year 역 ${want.length}, 점 ${dots.length}');
          final filters = soloHubFilters(dots, showClosed: showClosed);
          final painted = markFilters(paints, showClosed: showClosed, solo: dots);
          for (final dot in dots) {
            final point = points[dot.stop.key]!;
            bool on(String layer) => _picks(filters[layer], point);
            final gone = !showClosed && dot.closed;
            if (gone != (!showClosed && point['closed'] == 1)) bad.add('$line $dot 폐역');
            if ([on(soloHubLayer), on(soloHubClosedLayer)].where((on) => on).length != (gone ? 0 : 1)) bad.add('$line $year $showClosed $dot 점');
            if (on(soloHubNameLayer) != on(soloHubLayer) || on(soloHubClosedNameLayer) != on(soloHubClosedLayer) || on(soloHubCircleBlockerLayer) != on(soloHubLayer) || on(soloHubClosedCircleBlockerLayer) != on(soloHubClosedLayer)) {
              bad.add('$line $year $showClosed $dot 이름');
            }
            final rings = soloHubFilters(dots, showClosed: showClosed, ringed: dot);
            if (_picks(rings[selectedSoloHubLayer], point) != on(soloHubLayer) || _picks(rings[selectedSoloHubClosedLayer], point) != on(soloHubClosedLayer)) {
              bad.add('$line $year $showClosed $dot 고리');
            }
            // 탄 폐역의 고리는 지금 역의 층이다: 탄 표시와 함께 나타난다
            final riding = soloHubFilters(dots, showClosed: showClosed, ringed: dot, riddenRing: true);
            if (_picks(riding[selectedSoloHubLayer], point) == gone || _picks(riding[selectedSoloHubClosedLayer], point)) bad.add('$line $year $showClosed $dot 탄 고리');
            if (year == null && [for (final id in marks) if (_picks(painted[id], point)) id].length != (gone || !showClosed && !dot.hubOpen ? 0 : 1)) {
              bad.add('$line $showClosed $dot 탄 표시');
            }
            if (!gone) drawn++;
          }
          // 통합 노드와 승강장에는 탄 표시가 남지 않는다
          for (final id in [...markLayers(hubMarkBase), ...hubSplitLayers, ...markLayers(platformMarkBase)]) {
            if (!jsonEncode(painted[id]).contains(jsonEncode(noneFilter))) bad.add('$line $id');
          }
        }
      }
      printOnFailure('화면 $views, 환승역 $drawn');
      expect(bad, isEmpty);
      expect(drawn, greaterThan(10000));
    });
  });

  group('전국: 단독 보기의 끝 역', () {
    Iterable<(String, SoloLine)> solos() => [
          for (final line in rig.network.data.lineOrder)
            (line, soloLine(rig.network, lineDiagram(rig.network, line, hits: const {}, today: rig.network.data.asOf!), hits: const {})),
        ];
    List<SoloHubDot> dotsOf(String line, SoloLine solo, {int? year}) =>
        soloHubDots(rig.network, line, solo, soloShownNodes(rig.network, line, solo, year: year), year: year);

    test('일반 역의 점이 폐역인지는 타일과 같다', skip: noPack, () {
      final network = rig.network;
      final wrong = [
        for (final node in {for (final stop in network.data.stops) if (stop.isStop) stop.node})
          if (network.siteOf(node) case final site?)
            if (closedSites[site] case final closed? when closed == network.openSites.contains(site)) node,
      ];
      expect(wrong, isEmpty);
      expect(closedSites.length, greaterThan(8000));
    });

    test('타일의 점이 폐역이고 탄 표시가 없는 끝 역만 늦게까지 남는다. 지금 역의 점이 서는 끝 역과 탄 끝 역은 아니다', skip: noPack, () {
      final network = rig.network;
      const paint = MarkPaint(StationMark.passed);
      final bad = <String>[];
      var late = 0, open = 0;
      for (final (line, solo) in solos()) {
        for (final year in [null, 1950]) {
          final dots = dotsOf(line, solo, year: year);
          final hubs = {for (final dot in dots) dot.node: dot};
          final shown = soloShownNodes(network, line, solo, year: year);
          final ends = lateSoloEnds(network, solo, dots, const StationPaints());
          final ridden = lateSoloEnds(
            network,
            solo,
            dots,
            StationPaints(
              sites: {for (final node in solo.endNodes) ?network.siteOf(node): paint},
              hubs: {for (final dot in dots) dot.stop.hub: paint},
              platforms: {for (final node in solo.endNodes) if (hubs.containsKey(node)) node: paint},
            ),
          );
          if (ridden.isNotEmpty) bad.add('$line $year 탄 끝 역 $ridden');
          final features = soloLabelsGeoJson(
            [for (final node in shown) (node: node, lat: 0, lon: 0, name: node)],
            closedNodes: solo.closedNodes,
            endNodes: solo.endNodes,
            lateNodes: ends,
          )['features']! as List;
          for (final feature in features) {
            final properties = (feature as Map)['properties'] as Map;
            if (properties['rank'] != 0) continue;
            final node = properties['name'] as String;
            // 그리는 층: 환승역은 폐역 점의 층이 고르는가, 일반 역은 타일의 closed다
            final dot = hubs[node];
            final closed = dot == null ? closedSites[network.siteOf(node)] : _picks(soloHubFilters(dots, showClosed: true)[soloHubClosedLayer], points[dot.stop.key]!);
            // 좌표를 모르는 역은 타일에도 저배율의 출처에도 없다
            if (closed == null) continue;
            if ((properties['late'] == 1) != closed) bad.add('$line $year $node ${properties['late']}');
            if (year != null) continue;
            if (closed) late++;
            if (!closed && properties['closed'] == 1) open++;
          }
        }
      }
      printOnFailure('늦게까지 $late, 폐역인데 지금 역의 점 $open');
      expect(bad, isEmpty);
      expect([late, open], [greaterThan(600), greaterThan(150)]);
    });

    test('옛 철도망을 보는 해에 서던 환승역은 타일의 점이 폐역이어도 이름이 흐리지 않고 고리가 점과 함께 나타난다', skip: noPack, () {
      final then = <(String, String)>{};
      for (final (line, solo) in solos()) {
        for (final year in const [1950, 1965, 1980, 1995, 2010]) {
          final dots = dotsOf(line, solo, year: year);
          for (final dot in dots) {
            final point = points[dot.stop.key]!;
            if (dot.closed || point['closed'] != 1) continue;
            then.add((line, dot.node));
            final filters = soloHubFilters(dots, showClosed: true, ringed: dot);
            for (final (now, gone) in const [
              (soloHubLayer, soloHubClosedLayer),
              (soloHubNameLayer, soloHubClosedNameLayer),
              (selectedSoloHubLayer, selectedSoloHubClosedLayer),
            ]) {
              expect([_picks(filters[now], point), _picks(filters[gone], point)], [true, false], reason: '$line $year $dot $now');
            }
            final name = _style[soloHubNameLayer]!['paint']! as Map;
            expect([_eval(name['text-color'], point, 12), _eval(name['text-opacity'], point, 12)], [hexColor(AppTokens.light.text), 1]);
            expect([for (final zoom in [9.5, 10.5, 11.5]) _shown(selectedSoloHubLayer, zoom, point)], [1, 1, 1]);
          }
        }
      }
      expect(then, containsAll([('l_tohoku_main_line', 'n_aomori'), ('l_hokuriku_main_line', 'n_tsuruga')]));
      final gone = _style[soloHubClosedNameLayer]!['paint']! as Map;
      expect([gone['text-color'], gone['text-opacity']], [hexColor(AppTokens.light.lineClosedUnridden), .75]);
    });
  });

  group('화면', () {
    final t = AppLocale.ko.buildSync();
    const line = 'l_yokohama_line';

    Set<int> keys(Object? filter) => {for (final key in points.keys) if (_picks(filter, points[key]!)) key};
    Set<int> shownKeys(StationApp app) => {for (final suffix in ['', osmSuffix]) for (final id in [soloHubLayer, soloHubClosedLayer]) ...keys(app.map.filters['$id$suffix'])};

    Future<void> onMap(WidgetTester tester, Future<void> Function(StationApp app) body) async {
      final app = await pumpStationApp(tester, rig, overrides: [osmTilesProvider.overrideWithValue('rail-osm.pmtiles')]);
      try {
        await app.settle(40);
        await body(app);
      } finally {
        await app.close();
      }
    }

    void hubsHidden(StationApp app, bool hidden) {
      for (final (id, twin) in soloHiddenLayers) {
        for (final suffix in ['', if (twin) osmSuffix]) {
          expect(app.map.visible['$id$suffix'], !hidden, reason: '$id$suffix');
        }
      }
      for (final id in [hubNameLayer, hubClosedNameLayer, hubCircleBlockerLayer, hubClosedCircleBlockerLayer]) {
        expect(app.map.visible[id], !hidden, reason: id);
      }
    }

    testWidgets('단독 보기를 켜면 통합 노드·승강장·연결선을 끄고 그 노선의 점만 그린다. 끄면 보통 지도로 돌아온다', skip: noPack != null, (tester) async {
      await onMap(tester, (app) async {
        final hubFilters = {for (final id in transferLayers) id: jsonEncode(app.map.filters[id])};
        for (final id in soloHubLayers) {
          expect(app.map.filters[id], noneFilter, reason: id);
        }
        app.container.read(soloLineIdProvider.notifier).set(line);
        await app.settle(40);
        hubsHidden(app, true);
        final network = rig.network, solo = app.container.read(soloLineProvider)!;
        final all = {for (final dot in soloHubDots(network, line, solo, solo.nodes)) dot.stop.key};
        expect(all, isNotEmpty);
        expect(shownKeys(app), all);
        expect(app.map.visible[soloHubNameLayer], isTrue);

        // 폐선을 끄면 옛 原町田의 점만 빠진다
        await app.container.read(displayOptionsProvider.notifier).update(showClosed: false);
        await app.settle(40);
        final old = {for (final dot in soloHubDots(network, line, solo, solo.nodes)) if (dot.closed) dot.stop.key};
        expect([for (final key in old) points[key]!['node']], ['n_haramachida']);
        expect(shownKeys(app), all.difference(old));
        await app.container.read(displayOptionsProvider.notifier).update(showClosed: true);

        // 1970년에는 原町田이 있고 町田은 없다
        await tester.tap(find.text(t.map.chip.year));
        await app.settle(40);
        tester.widget<Slider>(find.byType(Slider)).onChanged!(1970);
        await app.settle(40);
        final then = {for (final key in shownKeys(app)) points[key]!['node']};
        expect(then, contains('n_haramachida'));
        expect(then, isNot(contains('n_machida_yokohama')));
        hubsHidden(app, true);
        await tester.tap(find.text(t.map.chip.year));
        await app.settle(40);

        // 탄 역이 없으면 「승차만」에는 점이 없다
        await tester.tap(find.text(t.map.chip.ridden));
        await app.settle(40);
        expect(shownKeys(app), isEmpty);
        hubsHidden(app, true);
        await tester.tap(find.text(t.map.chip.ridden));
        await app.settle(40);
        expect(shownKeys(app), all);

        app.container.read(soloLineIdProvider.notifier).set(null);
        await app.settle(40);
        hubsHidden(app, false);
        for (final id in soloHubLayers) {
          for (final suffix in ['', osmSuffix]) {
            expect(app.map.filters['$id$suffix'], noneFilter, reason: '$id$suffix');
          }
        }
        expect({for (final id in transferLayers) id: jsonEncode(app.map.filters[id])}, hubFilters);
      });
    });

    testWidgets('단독 보기에서 환승역의 점을 누르면 그 역이 열리고 고리는 그 점에 선다', skip: noPack != null, (tester) async {
      await onMap(tester, (app) async {
        app.container.read(soloLineIdProvider.notifier).set(line);
        await app.settle(40);
        final solo = app.container.read(soloLineProvider)!;
        final dot = soloHubDots(rig.network, line, solo, solo.nodes).firstWhere((dot) => dot.node == 'n_machida_yokohama');
        final features = [{'properties': points[dot.stop.key]}];
        app.map.features = {soloHubLayer: features, hubNodeLayer: const [{'properties': {'nodes': 'n_kyoto'}}]};
        app.map.asked.clear();
        app.map.onMapClickPlatform({'point': const math.Point<double>(180, 200), 'latLng': const LatLng(35, 135)});
        await app.settle(40);
        expect(app.map.asked.expand((layers) => layers), isNot(contains(hubNodeLayer)));
        final selected = tester.widget<MapHomeScreen>(find.byType(MapHomeScreen)).selected!;
        expect(selected.hub, dot.stop.hub);
        expect(keys(app.map.filters[selectedSoloHubLayer]), {dot.stop.key});

        // 환승역을 통째로 골랐으면(대표 노드는 옛 原町田) 지금 다니는 점에 선다
        app.container.read(stationPanelProvider.notifier).open(StationTarget(dot.stop.hub));
        await app.settle(40);
        expect(keys(app.map.filters[selectedSoloHubLayer]), {dot.stop.key});

        // 옛 역의 점을 눌렀으면 그 점에 선다
        final old = soloHubDots(rig.network, line, solo, solo.nodes).firstWhere((dot) => dot.node == 'n_haramachida');
        app.map.features = {soloHubClosedLayer: [{'properties': points[old.stop.key]}]};
        app.map.onMapClickPlatform({'point': const math.Point<double>(180, 200), 'latLng': const LatLng(35, 135)});
        await app.settle(40);
        expect(keys(app.map.filters[selectedSoloHubClosedLayer]), {old.stop.key});
        expect(keys(app.map.filters[selectedSoloHubLayer]), isEmpty);

        // z11.5 아래에서는 폐역의 점이 없고 탄 표시만 보인다. 그것을 눌러도 선로가 아니라 그 역이 열린다
        for (final id in [markLayer(soloHubMarkBase, StationMark.passed, 'closed'), soloHubSplitLayers.first]) {
          for (final suffix in ['', osmSuffix]) {
            app.container.read(stationPanelProvider.notifier).close();
            app.map.features = {
              '$id$suffix': [{'properties': points[old.stop.key]}],
              railLayer: const [{'properties': {'n': 1}}],
            };
            app.map.onMapClickPlatform({'point': const math.Point<double>(180, 200), 'latLng': const LatLng(35, 135)});
            await app.settle(40);
            final target = app.container.read(stationPanelProvider);
            expect([target?.id, target?.picked], [old.stop.hub, old.node], reason: '$id$suffix');
          }
        }
      });
    });

    testWidgets('단독 보기에서 연 환승역이 패널에 가리면 역의 좌표가 아니라 그 노선의 점이 드러날 만큼 지도를 민다', skip: noPack != null, (tester) async {
      await onMap(tester, (app) async {
        const oedo = 'l_oedo_line';
        app.container.read(soloLineIdProvider.notifier).set(oedo);
        await app.settle(40);
        final network = rig.network, solo = app.container.read(soloLineProvider)!;
        final dot = soloHubDots(network, oedo, solo, solo.nodes).firstWhere((dot) => dot.node == 'n_shinjuku_toei');
        final places = (await tester.runAsync(() => app.container.read(spotPlacesProvider.future)))!;
        final at = hubStopPosition(network, dot.stop, places)!, station = places.nodes[dot.node]!;
        final point = tilePoints(File('assets/pack/rail.pmtiles'), 'linestop', zoom: 14).firstWhere((point) => point.properties['k'] == dot.stop.key);
        expect((at.$1 - point.lat).abs(), lessThan(.0003), reason: '타일의 점과 같은 자리');

        app.map.features = {soloHubLayer: [{'properties': points[dot.stop.key]}]};
        Future<void> tap() async {
          app.map.onMapClickPlatform({'point': const math.Point<double>(180, 200), 'latLng': const LatLng(35, 135)});
          await app.settle(40);
        }

        // 패널의 높이를 먼저 재고, 그 노선의 점만 패널 위 끝에서 20dp 아래에 오는 자리에서 다시 연다
        await tap();
        const zoom = 15.0;
        final bottom = tester.widget<MapHomeScreen>(find.byType(MapHomeScreen)).sheetHeight + revealMargin;
        final height = tester.getSize(find.byType(MapHomeScreen)).height;
        final center = latitudeAt(mercatorY(at.$1) + (bottom - 20 - height / 2) / worldSize(zoom));
        double? reveal(double lat) => revealTarget(lat: lat, center: center, zoom: zoom, height: height, bottom: bottom);
        expect([reveal(at.$1), reveal(station.$1)], [isNotNull, isNull], reason: '역의 좌표로 보면 가리지 않았다');
        app.container.read(stationPanelProvider.notifier).close();
        await app.settle(40);
        final camera = CameraPosition(target: LatLng(center, at.$2), zoom: zoom);
        app.map
          ..onCameraMovePlatform(camera)
          ..moves.clear();
        await tap();
        final lats = [for (final move in app.map.moves) if (move case [_, {'target': [final double lat, _]}]) lat];
        expect(lats, [closeTo(reveal(at.$1)!, 1e-9)]);
      });
    });

    testWidgets('단독 보기의 저배율에서 끝 역 점을 누르면 그 역이 열린다. 타일의 역이 있으면 그 역이 먼저다', skip: noPack != null, (tester) async {
      await onMap(tester, (app) async {
        app.container.read(soloLineIdProvider.notifier).set(line);
        await app.settle(40);
        final ends = [
          for (final feature in app.map.sources[soloLabelsSource]!['features'] as List)
            if ((feature as Map)['properties'] case final Map<Object?, Object?> end when end['rank'] == 0) end,
        ];
        expect({for (final end in ends) end['node']}, app.container.read(soloLineProvider)!.endNodes);
        Future<String?> tap(Map<String, List<Map<String, Object?>>> features) async {
          app.container.read(stationPanelProvider.notifier).close();
          app.map.features = features;
          app.map.onMapClickPlatform({'point': const math.Point<double>(180, 200), 'latLng': const LatLng(35, 135)});
          await app.settle(40);
          return app.container.read(stationPanelProvider)?.id;
        }

        final dot = {soloStationDotLayer: [{'properties': ends.first.cast<String, Object?>()}], railLayer: const [{'properties': <String, Object?>{'n': 1}}]};
        expect(await tap(dot), ends.first['node']);
        expect(await tap({...dot, stationLayer: const [{'properties': <String, Object?>{'node': 'n_kyoto', 'closed': 0}}]}), 'n_kyoto');
        // 보통 지도에는 그 점이 없다
        app.container.read(soloLineIdProvider.notifier).set(null);
        await app.settle(40);
        expect(await tap({soloStationDotLayer: dot[soloStationDotLayer]!}), isNull);
      });
    });

    testWidgets('단독 보기에서 폐역인 끝 역을 기록하거나 되돌리면 저배율의 점이 바로 일찍 사라지거나 늦게까지 남는다', skip: noPack != null, (tester) async {
      await onMap(tester, (app) async {
        final network = rig.network;
        for (final onHub in [true, false]) {
          final (line, node) = [
            for (final line in network.data.lineOrder)
              if (soloLine(network, lineDiagram(network, line, hits: const {}, today: network.data.asOf!), hits: const {}) case final solo)
                for (final node in lateSoloEnds(network, solo, soloHubDots(network, line, solo, solo.nodes), const StationPaints()))
                  if (network.data.hubs.containsKey(node) == onHub) (line, node),
          ].first;
          app.container.read(soloLineIdProvider.notifier).set(line);
          await app.settle(40);
          final name = (await tester.runAsync(() => app.container.read(mapPlacesProvider).labelled({node})))!.single.name;
          Object? late() => [
                for (final feature in app.map.sources[soloLabelsSource]!['features'] as List)
                  if ((feature as Map)['properties'] case final Map<Object?, Object?> end when end['name'] == name && end['rank'] == 0) end['late'],
              ].single;
          expect(late(), 1, reason: '$line $node');
          final commands = app.container.read(recordCommandsProvider);
          final change = (await tester.runAsync(() => commands.addVisitNow(node: node, label: name, deviceId: Future.value('d'))))!;
          await app.settle(40);
          expect(late(), isNull, reason: '$line $node');
          // 탄 폐역의 고리는 탄 표시가 보이는 배율의 층에 선다. 폐역 점의 층에 두면 보이는 역을 골라도 고리가 없었다
          app.container.read(stationPanelProvider.notifier).open(StationTarget(node));
          await app.settle(40);
          bool empty(String id) => jsonEncode(app.map.filters[id]) == jsonEncode(noneFilter);
          expect(
            onHub ? [empty(selectedSoloHubLayer), empty(selectedSoloHubClosedLayer)] : [empty(selectedRiddenStationLayer), jsonEncode(app.map.filters[selectedStationLayer]).contains(jsonEncode(closedFilter(true)))],
            [false, onHub],
            reason: '$line $node',
          );
          app.container.read(stationPanelProvider.notifier).close();
          await app.settle(40);
          expect([empty(selectedSoloHubLayer), empty(selectedRiddenStationLayer)], [true, true]);
          await tester.runAsync(() => commands.deleteVisits([for (final row in change.after) (row as Visit).visitId]));
          await app.settle(40);
          expect(late(), 1, reason: '$line $node');
        }
      });
    });

    testWidgets('스포트라이트에서는 단독 보기의 층이 비고, 끝내면 단독 보기로 돌아온다', skip: noPack != null, (tester) async {
      await onMap(tester, (app) async {
        app.container.read(soloLineIdProvider.notifier).set(line);
        await app.settle(40);
        final solo = shownKeys(app);
        openSpotlight(tester.element(find.byType(MapHomeScreen)), tester.state<ConsumerState>(find.byType(MapHomeScreen)).ref,
            const MapSpotlightTarget(ref: SpotLine('l_yamanote_line'), anchorNodeId: 'n_shinjuku'));
        await app.settle(50);
        expect(shownKeys(app), isEmpty);
        expect(app.map.visible[hubNodeLayer], isFalse);
        final shape = app.container.read(spotlightShapeProvider).value!;
        expect(keys(app.map.filters[spotHubLayer(spotAnchorRingLayer)]), {shape.active.hubStops.of('n_shinjuku')!.key});
        leaveSpotlight(tester.element(find.byType(MapHomeScreen)), tester.state<ConsumerState>(find.byType(MapHomeScreen)).ref);
        await app.settle(50);
        expect(shownKeys(app), solo);
        hubsHidden(app, true);
      });
    });
  });
}
