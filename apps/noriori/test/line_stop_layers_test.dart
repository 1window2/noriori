import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_gl/maplibre_gl.dart' show LatLng;
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/spotlight_provider.dart';
import 'package:noriori/app/theme/tokens.dart';
import 'package:noriori/features/map/map_style.dart';
import 'package:noriori/features/map/ui/map_home_screen.dart';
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
    'match' => (expression[2] as List).contains(at(1)) ? at(3) : at(4),
    final other => throw UnsupportedError('$other'),
  };
}

bool _picks(Object? filter, Map<String, Object?> properties, {double zoom = 14}) => _eval(filter, properties, zoom) == true;

List<Map<String, Object?>> _layers({bool osm = true, AppTokens tokens = AppTokens.light}) => [
      for (final layer in (jsonDecode(railStyle(tiles: 'rail.pmtiles', osmTiles: osm ? 'rail-osm.pmtiles' : null, tokens: tokens)) as Map)['layers'] as List)
        layer as Map<String, Object?>,
    ];

void main() {
  late RealPack rig;
  // 열쇠마다 타일의 점. 두 선형 파일의 것을 합쳤다
  final points = <int, Map<String, Object?>>{};
  setUpAll(() async {
    if (noPack != null) return;
    rig = await RealPack.open();
    for (final file in ['rail', 'rail-osm']) {
      for (final point in tilePoints(File('assets/pack/$file.pmtiles'), 'linestop', zoom: 14)) {
        points[point.properties['k']! as int] = point.properties;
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
      expect(stops, hasLength(2 * (spotDotLayers.length + 1 + 3 + markLayers(soloHubMarkBase).length)));
      for (final layer in stops) {
        expect(stations, contains(shape(layer)), reason: '${layer['id']}');
      }
    });

    test('단독 보기의 점은 통합 노드와 같이 z8.5~9.5에, 폐역은 일반 폐역과 같이 z11.5~12에 나타나 사라지지 않는다. 끝 역의 저배율 점은 그때까지 남는다', () {
      final layers = {for (final layer in _layers()) layer['id']! as String: layer};
      double value(Object? out, {required int closed}) {
        if (out is num) return out.toDouble();
        final parts = out! as List;
        for (var i = 1; i + 1 < parts.length; i += 2) {
          if (_picks(parts[i], {'closed': closed, 'hub': 1})) return (parts[i + 1] as num).toDouble();
        }
        return (parts.last as num).toDouble();
      }

      double shown(String id, double zoom, {required int closed}) {
        final layer = layers[id]!;
        if (zoom < ((layer['minzoom'] as num?) ?? 0) || zoom >= ((layer['maxzoom'] as num?) ?? 99)) return 0;
        final fade = (layer['paint']! as Map)['circle-stroke-opacity'] as List;
        final stops = [for (var i = 3; i < fade.length; i += 2) ((fade[i] as num).toDouble(), value(fade[i + 1], closed: closed))];
        final next = stops.indexWhere((stop) => stop.$1 >= zoom);
        if (next < 0) return stops.last.$2;
        if (next == 0) return stops.first.$2;
        final (a, from) = stops[next - 1];
        final (b, to) = stops[next];
        return from + (to - from) * (zoom - a) / (b - a);
      }

      for (var zoom = 8.0; zoom <= 18; zoom += 0.125) {
        expect(shown(soloHubLayer, zoom, closed: 0), shown(hubNodeLayer, zoom, closed: 0), reason: 'z$zoom');
        expect(shown(soloHubClosedLayer, zoom, closed: 1), shown(stationClosedLayer, zoom, closed: 1), reason: 'z$zoom');
        expect(shown(selectedSoloHubLayer, zoom, closed: 0), shown(soloHubLayer, zoom, closed: 0), reason: '고리 z$zoom');
        expect(shown(selectedSoloHubLayer, zoom, closed: 1), shown(soloHubClosedLayer, zoom, closed: 1), reason: '폐역 고리 z$zoom');
        for (final (layer, closed) in const [(soloHubLayer, 0), (soloHubClosedLayer, 1)]) {
          expect(math.max(shown(layer, zoom, closed: closed), shown(soloStationDotLayer, zoom, closed: closed)), greaterThan(.4), reason: '끝 역 $closed z$zoom');
        }
      }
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
            if (on(soloHubNameLayer) == gone || on(soloHubCircleBlockerLayer) == gone) bad.add('$line $year $showClosed $dot 이름');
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
      for (final id in [hubNameLayer, hubCircleBlockerLayer]) {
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
        expect(keys(app.map.filters[selectedSoloHubLayer]), {old.stop.key});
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
