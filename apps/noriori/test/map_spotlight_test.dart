import 'dart:async' show Completer, unawaited;
import 'dart:convert';
import 'dart:math' as math show max;
import 'dart:math' show Point;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsAction;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_gl/maplibre_gl.dart' show LatLng;
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/spotlight_provider.dart';
import 'package:noriori/app/theme/tokens.dart';
import 'package:noriori/features/map/map_filters.dart';
import 'package:noriori/features/map/map_layer_ids.dart';
import 'package:noriori/features/map/map_style.dart' show railStyle;
import 'package:noriori/features/map/mercator.dart' show screenPoint;
import 'package:noriori/features/map/spotlight_layers.dart';
import 'package:noriori/features/map/ui/map_home_screen.dart';
import 'package:noriori/features/map/ui/map_legend_sheet.dart';
import 'package:noriori/features/map/ui/spotlight_painter.dart';
import 'package:noriori/features/record/controller/journey_display.dart' show serviceNamesProvider;
import 'package:noriori/features/record/controller/spotlight_card_controller.dart';
import 'package:noriori/features/record/controller/station_detail_controller.dart' show stationPanelProvider;
import 'package:noriori/features/record/controller/train_catalog.dart' show trainCatalogProvider;
import 'package:noriori/features/record/ui/continue_sheet.dart';
import 'package:noriori/features/record/ui/map_spotlight_card.dart';
import 'package:noriori/features/record/ui/station_panel.dart';
import 'package:noriori/features/record/ui/station_panel_detent.dart';
import 'package:noriori/features/record/ui/station_screen.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';

import 'real_pack_rig.dart';
import 'shown_text.dart';
import 'station_rig.dart';
import 'train_rig.dart';
import 'whole_words.dart';

// 지도 스포트라이트 (DESIGN §7.2 「지도 스포트라이트」). 실제 판과 실제 경로로 돌고 지도 엔진만 가짜다.

const _sanyo = SpotLine('l_sanyo_main_line');
const _haruka = SpotTrain('nt_haruka');

extension on StationApp {
  /// 지도에서 바로 [target]을 비춘다.
  Future<void> spot(MapSpotlightTarget target) async {
    openSpotlight(tester.element(find.byType(MapHomeScreen)), tester.state<ConsumerState>(find.byType(MapHomeScreen)).ref, target);
    await settle(50);
  }

  MapSpotlightTarget? get target => container.read(spotlightProvider);
  SpotlightShape get shape => container.read(spotlightShapeProvider).value!;

  /// 지도의 [at]을 누른다. 그 자리의 [layer]에 [properties]의 점이 있다.
  Future<void> tapMap(Map<String, Object?>? properties, {String layer = spotStopLayer}) async {
    map.features = {if (properties != null) layer: [{'properties': properties}]};
    map.asked.clear();
    map.onMapClickPlatform({'point': const Point<double>(180, 200), 'latLng': const LatLng(35, 135)});
    await settle(10);
  }
}

/// 필터가 고르는 구간·역의 정수 열쇠.
Set<int> _numbers(Object? filter) => {for (final hit in RegExp(r'"(\d+)"').allMatches(jsonEncode(filter))) int.parse(hit.group(1)!)};

/// 이 층은 아무것도 고르지 않는다.
bool _empty(Object? filter) => filter == null || jsonEncode(filter) == jsonEncode(noneFilter);

void main() {
  late RealPack rig;
  setUpAll(() async {
    await loadAppFont();
    if (noPack == null) rig = await RealPack.open();
  });
  tearDownAll(() async {
    if (noPack == null) await rig.close();
  });

  final t = AppLocale.ko.buildSync();

  Future<void> onMap(WidgetTester tester, Future<void> Function(StationApp app) body,
      {Size size = const Size(390, 844), AppLocale locale = AppLocale.ko, double scale = 1, List<Override> overrides = const []}) async {
    final app = await pumpStationApp(tester, rig, size: size, locale: locale, scale: scale, overrides: [osmTilesProvider.overrideWithValue('rail-osm.pmtiles'), ...overrides]);
    try {
      await body(app);
    } finally {
      await app.close();
    }
  }

  testWidgets('비추면 배경을 흐린 철도망으로 바꾸고 역·이름·승차를 숨기며, 끝내면 모두 되돌린다', skip: noPack != null, (tester) async {
    // 山陽本線의 앞 한 구간을 탄 기록이 있다
    final route = rig.network.routes.values.firstWhere((route) => route.lineId == 'l_sanyo_main_line');
    final stops = [for (final stop in rig.network.stops(route.id)) if (rig.network.isShown(stop.node)) stop.node];
    final ride = Ride(
      rideId: const RideId('spot-1'),
      legs: [
        RideLeg(
          seq: 0,
          lineId: LineId(route.lineId),
          routeId: RouteId(route.id),
          fromNode: NodeId(stops[0]),
          toNode: NodeId(stops[1]),
          direction: null,
          lineLabel: 'x',
          fromLabel: 'a',
          toLabel: 'b',
        ),
      ],
      dateInput: '2024-05-01',
      datasetVersion: rig.session.pack.edition,
      createdAt: 1,
      updatedAt: 1,
      deviceId: 'd',
    );
    await tester.runAsync(() => rig.session.records.apply(Change(before: const [], after: [ride])));
    await onMap(tester, (app) async {
      // 단독 보기를 켠 채 들어온다. 값은 그대로이고 지도에서만 걷는다
      app.container.read(soloLineIdProvider.notifier).set('l_yamanote_line');
      await app.settle(30);
      final painted = _numbers([for (final layer in rideLineLayers) app.map.filters[layer]]);
      expect(_empty(app.map.filters[railSoloLayer]), isFalse);

      await app.spot(const MapSpotlightTarget(ref: _sanyo, anchorNodeId: 'n_hiroshima'));
      expect(app.container.read(soloLineIdProvider), 'l_yamanote_line');
      expect(_empty(app.map.filters[railSoloLayer]), isTrue);
      expect(_numbers([for (final layer in rideLineLayers) app.map.filters[layer]]), isEmpty, reason: '내 기록은 숨긴다');
      expect(app.map.visible[railDimLayer], isTrue);
      for (final (layer, _) in spotHiddenLayers) {
        expect(app.map.visible[layer], isFalse, reason: layer);
      }
      expect(_numbers(app.map.filters[spotCoreLayer]), app.shape.active.edges.keys.toSet().difference(app.shape.active.closedEdges));
      expect(_empty(app.map.filters[spotStopLayer]), isFalse);

      await tester.tap(keyed('spotlight-close'));
      await app.settle(50);
      expect(app.target, isNull);
      expect(app.map.visible[railDimLayer], isFalse);
      expect(app.map.visible[stationLayer], isTrue);
      expect(_empty(app.map.filters[spotCoreLayer]), isTrue);
      expect(_empty(app.map.filters[railSoloLayer]), isFalse, reason: '단독 보기가 돌아온다');
      expect(_numbers([for (final layer in rideLineLayers) app.map.filters[layer]]), painted);
      app.container.read(soloLineIdProvider.notifier).set(null);
      await app.settle(30);
      expect(_numbers([for (final layer in rideLineLayers) app.map.filters[layer]]), isNotEmpty);
    });
  });

  testWidgets('기준역 그림을 다 올린 뒤에 그 이름을 쓰는 출처를 채운다. 스타일을 다시 실으면 그림도 다시 올린다', skip: noPack != null, (tester) async {
    await onMap(tester, (app) async {
      app.map.fed.clear();
      await app.spot(const MapSpotlightTarget(ref: _haruka, anchorNodeId: 'n_kyoto'));
      void ordered() {
        final source = app.map.fed.lastIndexOf(spotAnchorSource);
        final feature = (app.map.sources[spotAnchorSource]!['features'] as List).single as Map;
        final properties = feature['properties'] as Map;
        for (final name in [properties['ring'], properties['pill']]) {
          expect(app.map.fed.indexOf(name as String), inInclusiveRange(0, source - 1), reason: name);
        }
      }

      ordered();
      app.map.fed.clear();
      app.map.styleLoaded();
      await app.settle(50);
      ordered();
      // 일반 역과 환승역의 필터는 겹쳐 그리지 않는 조건을 지키고, 환승역은 두 선형 파일에 같은 점을 묻는다
      for (final layer in spotStationLayers) {
        final hub = app.map.filters[spotHubLayer(layer)], own = app.map.filters[layer];
        if (!_empty(hub)) expect(jsonEncode(hub), contains('"k"'), reason: layer);
        expect(jsonEncode(app.map.filters['${spotHubLayer(layer)}$osmSuffix']), jsonEncode(hub), reason: layer);
        if (!_empty(own)) expect(jsonEncode(own), contains(jsonEncode(['!', ['has', 'sh']])), reason: layer);
      }
    });
  });

  testWidgets('뒤로는 세 걸음이다: 고른 역을 놓고, 노선 목록을 접고, 끝낸다', skip: noPack != null, (tester) async {
    await onMap(tester, (app) async {
      await app.spot(const MapSpotlightTarget(ref: _haruka, anchorNodeId: 'n_kyoto'));
      expect(find.byType(MapSpotlightCard), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing, reason: '아래 탭을 숨긴다');
      await tester.tap(keyed('spotlight-lines'));
      await app.settle(4);
      expect(keyed('spotlight-line-list'), findsOneWidget);

      final stop = app.shape.active.stops.firstWhere((node) => node != 'n_kyoto' && !app.shape.active.ends.contains(node));
      final hub = app.shape.active.hubStops.of(stop);
      await app.tapMap(hub == null ? {'g': rig.network.siteOf(stop)} : {'k': hub.key, 'sh': hub.hub}, layer: hub == null ? spotStopLayer : spotHubLayer(spotStopLayer));
      expect(app.container.read(spotlightPickProvider), stop);
      expect(keyed('spotlight-station'), findsOneWidget);
      expect(keyed('spotlight-anchor'), findsNothing);
      // 스포트라이트의 역 층만 묻는다
      expect(app.map.asked.expand((layers) => layers).every((layer) => layer.startsWith('spot-')), isTrue);

      expect(await app.back(), isTrue);
      expect(app.container.read(spotlightPickProvider), isNull);
      expect(keyed('spotlight-anchor'), findsOneWidget);
      expect(keyed('spotlight-line-list'), findsOneWidget);
      expect(await app.back(), isTrue);
      expect(keyed('spotlight-line-list'), findsNothing);
      expect(app.target, isNotNull);
      expect(await app.back(), isTrue);
      expect(app.target, isNull);
      expect(find.byType(MapSpotlightCard), findsNothing);
      expect(app.path, '/map');
    });
  });

  testWidgets('빈 곳이나 대상 밖을 누르면 고른 역을 놓는다. 노선·역 시트는 열리지 않는다', skip: noPack != null, (tester) async {
    await onMap(tester, (app) async {
      await app.spot(const MapSpotlightTarget(ref: _haruka, anchorNodeId: 'n_kyoto'));
      final stop = app.shape.active.ends.firstWhere((node) => node != 'n_kyoto');
      await app.tapMap({'node': stop}, layer: spotFarDotLayer);
      expect(app.container.read(spotlightPickProvider), stop);
      await app.tapMap(null);
      expect(app.container.read(spotlightPickProvider), isNull);
      app.map.features = {railLayer: [{'properties': {'n': 1}}]};
      app.map.onMapClickPlatform({'point': const Point<double>(100, 100), 'latLng': const LatLng(35, 135)});
      await app.settle(10);
      expect(app.container.read(stationPanelProvider), isNull);
      expect(find.byType(BottomSheet), findsNothing);
    });
  });

  testWidgets('밑에 있던 역 상세 패널은 스포트라이트 동안 숨고 뒤로에 끼어들지 않으며, 끝나면 그대로 있다', skip: noPack != null, (tester) async {
    await onMap(tester, (app) async {
      tester.widget<MapHomeScreen>(find.byType(MapHomeScreen)).onFeature!(const MapFeature.platform(['n_hamada'], at: Offset(100, 100)));
      await app.settle(30);
      expect(find.byType(StationPanel), findsOneWidget);
      await app.spot(const MapSpotlightTarget(ref: _sanyo));
      expect(find.byType(MapSpotlightCard), findsOneWidget);
      expect(find.byType(StationPanel).hitTestable(), findsNothing);
      expect(find.byType(ContinueSheet).hitTestable(), findsNothing);
      expect(await app.back(), isTrue);
      expect(app.target, isNull);
      expect(app.container.read(stationPanelProvider), isNotNull, reason: '패널은 닫히지 않았다');
      expect(find.byType(StationPanel), findsOneWidget);
    });
  });

  for (final detent in StationPanelDetent.values) {
    testWidgets('역 상세에서 연 화면으로 스포트라이트에 다녀오면 패널이 있던 자리로 바로 돌아온다 (${detent.name})', skip: noPack != null, (tester) async {
      await onMap(tester, (app) async {
        final panel = find.byType(StationPanel);
        double top() => tester.getTopLeft(find.descendant(of: panel, matching: find.byType(CustomScrollView))).dy;
        tester.widget<MapHomeScreen>(find.byType(MapHomeScreen)).onFeature!(const MapFeature.platform(['n_shinjuku'], at: Offset(100, 100)));
        await app.settle(30);
        final half = top();
        final name = find.descendant(of: panel, matching: findShown('신주쿠')).first;
        if (detent != StationPanelDetent.half) await tester.fling(name, Offset(0, detent == StationPanelDetent.peek ? 80 : -80), 900);
        await app.settle(30);
        final before = top();
        detent == StationPanelDetent.half ? expect(before, half) : expect((before - half).abs(), greaterThan(48));
        unawaited(app.router.push<void>('/station/n_shinjuku'));
        await app.settle();
        openSpotlight(tester.element(find.byType(StationScreen)), tester.state<ConsumerState>(find.byType(StationScreen)).ref, const MapSpotlightTarget(ref: _sanyo));
        await app.settle(30);
        expect(app.path, '/map');
        expect(await app.back(), isTrue);
        await app.settle();
        expect(app.path, '/station/n_shinjuku');
        expect(await app.back(), isTrue);
        await app.settle(30);
        expect(app.path, '/map');
        expect(top(), closeTo(before, 1));
      });
    });
  }

  for (final (width, scale) in const [(390.0, 1.0), (320.0, 1.2)]) {
    testWidgets('카드의 오른쪽 끝: 「기록하기」가 구분선·경로 띠와 같은 선에 선다 ($width × $scale)', skip: noPack != null, (tester) async {
      final app = await pumpStationApp(tester, rig, size: Size(width, 844), scale: scale);
      await app.spot(const MapSpotlightTarget(ref: _haruka, anchorNodeId: 'n_kyoto'));
      final card = tester.getRect(find.byType(MapSpotlightCard)), strip = tester.getRect(keyed('spotlight-strip'));
      // 단추의 판을 잰다. 누르는 자리의 여백은 뺀다
      final button = tester.getRect(find.descendant(of: keyed('spotlight-record'), matching: find.byType(Material)).first);
      expect(button.right, closeTo(strip.right, 0.5));
      expect(card.right - button.right, closeTo(strip.left - card.left, 0.5));
      expect(tester.takeException(), isNull);
      await app.close();
    });
  }

  testWidgets('카드: 노선은 기호와 역 수, 열차는 기호 없이 정차·통과 수. 좌표 없는 기준역은 다시 맞추지 않는다', skip: noPack != null, (tester) async {
    await onMap(tester, (app) async {
      await app.spot(const MapSpotlightTarget(ref: _sanyo, anchorNodeId: 'n_hiroshima'));
      final card = find.byType(MapSpotlightCard);
      Finder within(String text) => find.descendant(of: card, matching: shown(text));
      expect(within(t.spotlight.mode), findsOneWidget);
      expect(within('산요 본선'), findsWidgets);
      expect(within(t.spotlight.stations(n: app.shape.active.stops.length)), findsOneWidget);
      expect(within('○'), findsNothing, reason: '노선은 모든 역에 선다');
      expect(within('히로시마 · ${t.spotlight.anchor}'), findsOneWidget);
      expect(keyed('spotlight-record'), findsOneWidget);
      expect(find.descendant(of: card, matching: find.byTooltip(t.mapSheet.lineInfo(line: '산요 본선'))), findsOneWidget);

      final before = app.map.moves.length;
      await tester.tap(keyed('spotlight-anchor'));
      await app.settle(10);
      expect(app.map.moves.length, greaterThan(before));

      await app.spot(const MapSpotlightTarget(ref: _haruka, anchorNodeId: 'n_kyoto', recordable: false));
      expect(within('하루카'), findsWidgets);
      final stops = t.spotlight.stops(n: app.shape.active.stops.length + app.shape.active.partialStops.length);
      final passes = t.spotlight.passes(n: app.shape.active.passes.length);
      expect(within('○ $stops\u2003• $passes · '), findsOneWidget, reason: '두 수 사이는 빈칸만 둔다');
      expect(within('· •'), findsNothing);
      expect(keyed('spotlight-record'), findsNothing);
      expect(find.descendant(of: card, matching: find.byIcon(Icons.info_outline)), findsNothing);
      expect(keyed('spotlight-strip'), findsOneWidget);

      // 하루카가 서지 않고 지나는 역
      await app.spot(MapSpotlightTarget(ref: _haruka, anchorNodeId: app.shape.active.passes.first));
      expect(within('${t.spotlight.anchor} · ${t.spotlight.pass}'), findsOneWidget);
      // 경로 밖의 역
      await app.spot(const MapSpotlightTarget(ref: _haruka, anchorNodeId: 'n_hamada'));
      expect(within('${t.spotlight.anchor} · ${t.spotlight.outside}'), findsOneWidget);
      expect(app.shape.anchorHasPosition, isTrue);
      // 좌표를 모르는 역
      await app.spot(const MapSpotlightTarget(ref: _sanyo, anchorNodeId: 'n_louvre_ten'));
      expect(app.shape.anchorHasPosition, isFalse);
      expect(within(t.spotlight.noPosition), findsOneWidget);
      expect(keyed('spotlight-anchor'), findsNothing);
      expect(app.map.sources[spotAnchorSource]!['features'], isEmpty);
    });
  });

  for (final platform in const [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('출처(i)·범례·오른쪽 단추는 노선 목록을 펼친 카드 위로도 비켜서고 지도는 움직이지 않는다 (${platform.name})',
        skip: noPack != null, variant: TargetPlatformVariant.only(platform), (tester) async {
      const homeBar = 34.0;
      final app = await pumpStationApp(tester, rig, statusBar: 59, homeBar: homeBar);
      try {
        // 지도 엔진이 그리는 (i). iOS의 엔진은 지도가 홈 막대에 걸친 만큼 스스로 올려 그린다
        Rect info() {
          final map = tester.getRect(find.byType(MapHomeScreen));
          final options = [app.map.created['options'] ?? app.map.created, ...app.map.updates].cast<Map<Object?, Object?>>();
          final margins = options.lastWhere((options) => options.containsKey('attributionButtonMargins'))['attributionButtonMargins']! as List;
          final inset = platform == TargetPlatform.iOS ? (map.bottom - (844 - homeBar)).clamp(0.0, homeBar) : 0.0;
          final mark = MapInfoMark.of(platform);
          return Rect.fromCircle(center: Offset(mark.center.dx, map.bottom - inset - (margins[1] as num) + 10 - mark.center.dy), radius: mark.size / 2);
        }

        void apart(String when, {double? cardTop}) {
          final legend = tester.getRect(find.byType(MapLegendButton)), at = info();
          expect(tester.widget<MapLegendButton>(find.byType(MapLegendButton)).visible, isTrue, reason: when);
          expect(at.top - legend.bottom, closeTo(1, .01), reason: '$when: 누름 자리는 (i) 바로 위에서 끝난다');
          if (cardTop == null) return;
          expect(at.bottom, lessThan(cardTop), reason: when);
          for (final tip in [t.map.wholeJapan, t.map.mapStyle, t.spotlight.fit]) {
            final button = find.byTooltip(tip);
            if (button.evaluate().isNotEmpty) expect(tester.getRect(button).bottom, lessThan(cardTop), reason: '$when $tip');
          }
        }

        double cardTop() => tester.getRect(find.descendant(of: find.byType(MapSpotlightCard), matching: find.byType(DecoratedBox)).first).top;
        apart('보통 지도');
        await app.spot(const MapSpotlightTarget(ref: SpotTrain('nt_odoriko'), anchorNodeId: 'n_atami'));
        final folded = cardTop(), moves = app.map.moves.length;
        apart('스포트라이트', cardTop: folded);
        await tester.tap(keyed('spotlight-lines'));
        await app.settle(20);
        expect(cardTop(), lessThan(folded - 20));
        apart('펼침', cardTop: cardTop());
        await tester.tap(keyed('spotlight-lines'));
        await app.settle(20);
        expect(cardTop(), folded);
        apart('다시 접음', cardTop: folded);
        expect(app.map.moves.length, moves, reason: '펼치고 접어도 카메라는 그대로다');
        await tester.tap(keyed('spotlight-close'));
        await app.settle(20);
        apart('끝낸 뒤');
      } finally {
        await app.close();
      }
    });
  }

  testWidgets('카드: 이제 서지 않는 역은 수에 들지 않고, 폐역과 폐선 구간의 지금 역을 다르게 적는다', skip: noPack != null, (tester) async {
    await onMap(tester, (app) async {
      final card = find.byType(MapSpotlightCard);
      Finder within(String text) => find.descendant(of: card, matching: shown(text));
      // 치쿠히선의 하카타: 이 노선은 떠났지만 지금도 영업하는 역이다
      await app.spot(const MapSpotlightTarget(ref: SpotLine('l_chikuhi_line'), anchorNodeId: 'n_hakata'));
      final branch = app.shape.active;
      expect(branch.stops.length, greaterThan(31));
      expect(within(t.spotlight.stations(n: 31)), findsOneWidget);
      expect(within('${t.spotlight.anchor} · ${t.spotlight.legendClosed}'), findsOneWidget);
      // 기준역을 둘러싼 고리는 통과와 같은 점선이다
      final ring = ((app.map.sources[spotAnchorSource]!['features'] as List).single as Map)['properties'] as Map;
      expect(ring['ring'], spotRingImage(SpotRing.pass, large: false, dark: false));
      // 정말 없어진 역
      final gone = branch.closedStops.firstWhere(rig.network.isClosedStation);
      await app.spot(MapSpotlightTarget(ref: const SpotLine('l_chikuhi_line'), anchorNodeId: gone));
      expect(within('${t.spotlight.anchor} · ${t.station.closed}'), findsOneWidget);
      // 눌러 고른 역도 같은 말이다
      app.container.read(spotlightPickProvider.notifier).pick('n_hakata');
      await app.settle(20);
      expect(within(t.spotlight.legendClosed), findsOneWidget);
    });
  });

  testWidgets('카드: 처음과 끝이 같은 노선에는 「A–A」가 없고, 경유 노선마다 거리와 기호의 값이 있다', skip: noPack != null, (tester) async {
    await onMap(tester, (app) async {
      Future<SpotlightCard> cardOf(SpotlightRef ref) async {
        await app.spot(MapSpotlightTarget(ref: ref));
        return app.container.read(spotlightCardProvider).value!;
      }

      for (final line in const ['l_disney_resort_line', 'l_kintetsu_connecting_line']) {
        expect((await cardOf(SpotLine(line))).span, isEmpty, reason: line);
      }
      for (final ref in const <SpotlightRef>[SpotService('s_tokushima_tokushima_awa_ikeda'), SpotTrain('nt_noto_kagaribi'), SpotTrain('nt_karuizawa_resort')]) {
        final card = await cardOf(ref);
        expect([for (final line in card.lines) line.lineId], card.branch.lineIds);
        expect([for (final line in card.lines) line.meters], everyElement(isNotNull), reason: '${card.title} ${card.lines}');
        expect([for (final line in card.lines) line.mark ?? line.hue], contains(isNotNull), reason: card.title);
      }
    });
  });

  testWidgets('펼친 역 상세를 바닥까지 굴리고 스포트라이트에 다녀와도 굴린 자리가 그대로다', skip: noPack != null, (tester) async {
    final app = await pumpStationApp(tester, rig, statusBar: 59, homeBar: 34);
    try {
      tester.widget<MapHomeScreen>(find.byType(MapHomeScreen)).onFeature!(const MapFeature.platform(['n_atami'], at: Offset(100, 100)));
      await app.settle(30);
      final panel = find.byType(StationPanel);
      await tester.fling(find.descendant(of: panel, matching: findShown('아타미')).first, const Offset(0, -80), 900);
      await app.settle(30);
      ScrollPosition list() => tester.state<ScrollableState>(find.descendant(of: panel, matching: find.byType(Scrollable, skipOffstage: false), skipOffstage: false).first).position;
      list().jumpTo(list().maxScrollExtent);
      await app.settle(10);
      final at = list().pixels, tall = tester.getSize(find.byType(MapHomeScreen)).height;
      expect(at, greaterThan(100));
      for (var i = 0; i < 2; i++) {
        await app.spot(const MapSpotlightTarget(ref: SpotTrain('nt_odoriko'), anchorNodeId: 'n_atami'));
        expect(tester.getSize(find.byType(MapHomeScreen)).height, greaterThan(tall + 50), reason: '아래 탭이 사라졌다');
        await tester.tap(keyed('spotlight-close'));
        // 돌아온 첫 프레임부터 제자리다
        await tester.pump();
        expect(list().pixels, at);
        await app.settle(30);
        expect(list().pixels, at);
        expect(list().maxScrollExtent, at);
      }
    } finally {
      await app.close();
    }
  });

  testWidgets('카드의 회사는 비춘 구간을 맡은 회사만이다: 다른 갈래나 노선의 다른 구간만 맡은 회사는 없다', skip: noPack != null, (tester) async {
    await onMap(tester, (app) async {
      final card = find.byType(MapSpotlightCard);
      Finder sub(String text) => find.descendant(of: card, matching: shown(text, exact: true));
      await app.spot(const MapSpotlightTarget(ref: SpotTrain('nt_odoriko'), anchorNodeId: 'n_atami'));
      expect(sub('JR 동일본 · 이즈큐 · 도쿄–이즈큐시모다'), findsOneWidget);
      final shuzenji = app.shape.branches.indexWhere((branch) => branch.ends.contains('n_shuzenji'));
      app.container.read(spotlightProvider.notifier).showBranch(shuzenji);
      await app.settle(40);
      expect(find.descendant(of: card, matching: shown('이즈하코네 철도')), findsOneWidget);
      expect(find.descendant(of: card, matching: shown('이즈큐 ·')), findsNothing);
      // 비와코선은 도카이도 본선의 JR 서일본 구간이다
      await app.spot(const MapSpotlightTarget(ref: SpotService('s_biwako')));
      expect(find.descendant(of: card, matching: shown('JR 서일본')), findsOneWidget);
      expect(find.descendant(of: card, matching: shown('JR 도카이')), findsNothing);
      expect(find.descendant(of: card, matching: shown('JR 동일본')), findsNothing);
    });
  });

  testWidgets('노선 목록을 펼친 채 「대상 맞춤」이나 기준역을 누르면 펼친 카드 위에 맞춘다. 접고 누르면 접은 카드에 맞춘 자리로 돌아온다', skip: noPack != null, (tester) async {
    // 낮은 화면이다. 높은 화면에서는 하루카가 폭에 먼저 막혀 아래에 여유가 남는다
    await onMap(tester, size: const Size(390, 700), (app) async {
      await app.spot(const MapSpotlightTarget(ref: _haruka, anchorNodeId: 'n_kansai_airport'));
      Rect card() => tester.getRect(find.descendant(of: find.byType(MapSpotlightCard), matching: find.byType(DecoratedBox)).first);
      MapHomeScreen home() => tester.widget<MapHomeScreen>(find.byType(MapHomeScreen));
      final map = tester.getRect(find.byType(MapHomeScreen));
      final places = await tester.runAsync(() => app.container.read(spotPlacesProvider.future));
      final network = app.container.read(networkProvider);

      // 가짜 지도의 보이는 범위는 늘 같아 뒤따르는 배율 바로잡기는 뜻이 없다. 비운 뒤 처음 옮긴 자리가 앱이 맞추려던 카메라다
      Object camera() => (app.map.moves.first! as List)[1] as Object;

      /// 그 카메라에서 [nodes]가 놓인 화면의 점
      List<Offset> points(Iterable<String> nodes) {
        final at = camera() as Map;
        final [lat as double, lon as double] = at['target'] as List;
        final view = (lat: lat, lon: lon, zoom: at['zoom'] as double);
        return [
          for (final node in nodes)
            if (spotPositionOf(app.shape, node, network: network, places: places!) case (final lat, final lon))
              map.topLeft + screenPoint(lat, lon, view, map.size),
        ];
      }

      /// 가장 아래의 역이 카드 위 끝에서 떨어진 거리. 맞춘 자리에서는 이름표까지 들어가도록 24dp가 넘는다
      double gap(Rect card, Iterable<String> nodes) => card.top - points(nodes).map((point) => point.dy).reduce(math.max);

      final stops = {...app.shape.active.stops, ...app.shape.active.ends};
      Future<double> anchorY() async {
        await tester.ensureVisible(keyed('spotlight-anchor'));
        app.map.moves.clear();
        await tester.tap(keyed('spotlight-anchor'));
        await app.settle(10);
        return points(['n_kansai_airport']).single.dy;
      }

      final foldedAnchor = await anchorY();
      app.map.moves.clear();
      await tester.tap(find.byTooltip(t.spotlight.fit));
      await app.settle(10);
      final folded = card(), first = camera(), moves = app.map.moves.length;
      expect(home().marksHeight, map.bottom - folded.top);
      expect(gap(folded, stops), greaterThan(24));

      await tester.tap(keyed('spotlight-lines'));
      await app.settle(5);
      final open = card();
      expect(open.top, lessThan(folded.top - 60));
      expect(home().marksHeight, map.bottom - open.top, reason: '펼친 높이를 바로 알린다');
      expect(home().sheetHeight, map.bottom - folded.top);
      expect(app.map.moves, hasLength(moves), reason: '펼치는 것만으로는 지도가 움직이지 않는다');
      expect(gap(open, stops), lessThan(24), reason: '접은 카드에 맞춘 자리에서는 남쪽 끝이 펼친 카드 뒤다');

      app.map.moves.clear();
      await tester.tap(find.byTooltip(t.spotlight.fit));
      await app.settle(10);
      expect(gap(open, stops), greaterThan(24));
      expect(points(stops).map((point) => point.dy), everyElement(greaterThan(map.top)));

      expect(await anchorY(), lessThan(foldedAnchor - 20), reason: '기준역도 카드가 높아진 만큼 위로 비켜선다');
      expect(gap(open, ['n_kansai_airport']), greaterThan(24));

      await tester.ensureVisible(keyed('spotlight-lines'));
      await tester.tap(keyed('spotlight-lines'));
      await app.settle(5);
      expect(home().marksHeight, map.bottom - folded.top, reason: '접은 높이도 바로 알린다');
      app.map.moves.clear();
      await tester.tap(find.byTooltip(t.spotlight.fit));
      await app.settle(10);
      expect(camera(), first);
    });
  });

  testWidgets('범례는 지금 대상에 나오는 기호만 적고, 대상 맞춤 단추는 스포트라이트에만 있다', skip: noPack != null, (tester) async {
    await onMap(tester, (app) async {
      expect(find.byTooltip(t.spotlight.fit), findsNothing);
      await app.spot(const MapSpotlightTarget(ref: _sanyo));
      final button = find.byTooltip(t.spotlight.fit);
      expect(tester.getSize(find.ancestor(of: button, matching: find.byType(IconButton))), const Size(48, 48));
      expect(tester.getRect(button).bottom, lessThanOrEqualTo(tester.getRect(find.byTooltip(t.map.wholeJapan)).top));
      final moves = app.map.moves.length;
      await tester.tap(button);
      await app.settle(10);
      expect(app.map.moves.length, greaterThan(moves));

      SpotlightMarks marks() => tester.widget<MapLegendAnchor>(find.byType(MapLegendAnchor)).spot!;
      expect((marks().pass, marks().anchor, marks().alt), (false, false, false));
      await app.spot(const MapSpotlightTarget(ref: _haruka, anchorNodeId: 'n_kyoto'));
      expect((marks().stop, marks().pass, marks().anchor), (true, true, true));
      await tester.tap(keyed('spotlight-close'));
      await app.settle(30);
      expect(tester.widget<MapLegendAnchor>(find.byType(MapLegendAnchor)).spot, isNull);
    });
  });

  testWidgets('역 상세의 지도 단추: 돌아오면 역 상세이고, 스포트라이트 위에 연 역 상세에서는 대상만 바꾸며 처음 화면으로 돌아간다', skip: noPack != null, (tester) async {
    await openAt(tester, rig, '/station/n_kyoto', (app) async {
      Finder mapOf(String key) => find.descendant(of: keyed(key), matching: find.byIcon(Icons.map_outlined));
      await tester.tap(mapOf('station-line-l_nara_line'));
      await app.settle(50);
      expect(app.path, '/map');
      expect(app.target!.ref, const SpotLine('l_nara_line'));
      expect(app.target!.anchorNodeId, isNotNull);
      final stop = app.shape.active.ends.firstWhere((node) => node != app.shape.matchedAnchorNodeId);
      await app.tapMap({'node': stop}, layer: spotFarDotLayer);
      await tester.tap(keyed('spotlight-station'));
      await app.settle(50);
      expect(app.path, '/station/$stop');
      final other = find.byIcon(Icons.map_outlined).at(1);
      await tester.ensureVisible(other);
      await app.settle(4);
      await tester.tap(other);
      await app.settle(50);
      expect(app.path, '/map');
      expect(app.target!.anchorNodeId, stop);
      await tester.tap(keyed('spotlight-close'));
      await app.settle(50);
      expect(app.path, '/station/n_kyoto', reason: '처음 돌아갈 화면이 남아 있다');

      // 머리글의 지도 단추는 역으로 옮기는 것이라 스포트라이트를 끝내고 돌아갈 화면도 버린다
      await tester.tap(mapOf('station-line-l_nara_line'));
      await app.settle(50);
      await app.tapMap({'node': stop}, layer: spotFarDotLayer);
      await tester.tap(keyed('spotlight-station'));
      await app.settle(50);
      await tester.tap(find.byTooltip(t.search.showOnMap).first);
      await app.settle(50);
      expect(app.path, '/map');
      expect(app.target, isNull);
      expect(app.container.read(spotlightReturnProvider).hasRoute, isFalse);
      expect(app.container.read(stationPanelProvider), isNotNull);
    });
  });

  testWidgets('찾기의 노선·계통·열차 줄에 지도 단추가 있고, 돌아오면 찾기다. 고르기만 하는 찾기에는 없다', skip: noPack != null, (tester) async {
    await openAt(tester, rig, '/search', (app) async {
      for (final (text, kind) in [('산요 본선', SpotLine), ('사이쿄선', SpotService), ('하루카', SpotTrain)]) {
        await tester.enterText(find.byType(TextField), text);
        await app.settle(40);
        await tester.tap(find.byIcon(Icons.map_outlined).first);
        await app.settle(50);
        expect(app.path, '/map', reason: text);
        expect(app.target?.ref.runtimeType, kind, reason: text);
        expect(app.target?.recordable, isTrue, reason: text);
        await tester.tap(keyed('spotlight-close'));
        await app.settle(40);
        expect(app.path, '/search', reason: text);
      }
    });
  });

  for (final (size, scale) in const [(Size(320, 568), 1.2), (Size(844, 390), 1.0)]) {
    testWidgets('카드는 지도의 60%를 넘지 않고 넘치지 않는다. 단추 셋은 카드 위에 있다 (${size.width.toInt()}×${size.height.toInt()})', skip: noPack != null, (tester) async {
      for (final locale in AppLocale.values) {
        await onMap(tester, size: size, scale: scale, locale: locale, (app) async {
          for (final target in const [
            MapSpotlightTarget(ref: _haruka, anchorNodeId: 'n_kyoto'),
            MapSpotlightTarget(ref: SpotTrain('nt_shonan'), anchorNodeId: 'n_hamada'),
            MapSpotlightTarget(ref: _sanyo, anchorNodeId: 'n_louvre_ten'),
            MapSpotlightTarget(ref: SpotService('s_saikyo')),
          ]) {
            await app.spot(target);
            expect(tester.takeException(), isNull, reason: '$locale ${target.ref}');
            if (keyed('spotlight-lines').evaluate().isNotEmpty) {
              await tester.ensureVisible(keyed('spotlight-lines'));
              await app.settle(2);
              await tester.tap(keyed('spotlight-lines'));
              await app.settle(6);
            }
            expect(tester.takeException(), isNull, reason: '$locale ${target.ref} 펼침');
            final card = tester.getRect(find.descendant(of: find.byType(MapSpotlightCard), matching: find.byType(DecoratedBox)).first);
            expect(card.height, lessThanOrEqualTo(size.height * MapSpotlightCard.maxShare + .5), reason: '$locale');
            expect(tester.getSize(keyed('spotlight-close')), const Size(48, 48));
            await tester.tap(keyed('spotlight-close'));
            await app.settle(20);
          }
        });
      }
    });
  }

  testWidgets('화면 읽기: 카드의 역 줄과 노선 수는 누를 수 있는 이름을 갖는다', skip: noPack != null, (tester) async {
    await onMap(tester, (app) async {
      final handle = tester.ensureSemantics();
      await app.spot(const MapSpotlightTarget(ref: _haruka, anchorNodeId: 'n_kyoto'));
      final anchor = find.bySemanticsLabel(RegExp('^교토, ${t.spotlight.anchor}, .*'));
      expect(anchor, findsOneWidget);
      expect(tester.getSemantics(anchor).getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      expect(find.bySemanticsLabel(RegExp(RegExp.escape(t.spotlight.linesOpen))), findsOneWidget);
      handle.dispose();
    });
  });

  group('층 하나와 그림의 실패', () {
    testWidgets('필터 하나가 실패해도 나머지 층은 갱신된다', skip: noPack != null, (tester) async {
      await onMap(tester, (app) async {
        app.map.broken.add(stationLayer);
        app.map.filters.clear();
        app.container.read(soloLineIdProvider.notifier).set('l_yamanote_line');
        await app.settle(40);
        expect(app.map.filters, isNot(contains(stationLayer)));
        expect(_empty(app.map.filters[railSoloLayer]), isFalse);
        expect(_empty(app.map.filters[soloHubLayer]), isFalse);
        // 고쳐지면 다음 갱신이 못 보낸 것을 다시 보낸다
        app.map.broken.clear();
        app.container.read(soloLineIdProvider.notifier).set('l_nara_line');
        await app.settle(40);
        expect(app.map.filters, contains(stationLayer));
      });
    });

    testWidgets('끝낼 때 층 몇 개가 받지 않으면 다음 갱신이 다시 되돌리고, 다 되돌린 뒤에는 보내지 않는다', skip: noPack != null, (tester) async {
      await onMap(tester, (app) async {
        final solo = app.container.read(soloLineIdProvider.notifier);
        await app.spot(const MapSpotlightTarget(ref: _haruka, anchorNodeId: 'n_kyoto'));
        app.map.broken.add(spotCoreLayer);
        app.map.refused.addAll([stationLayer, spotAnchorSource]);
        await tester.tap(keyed('spotlight-close'));
        await app.settle(50);
        expect(app.map.visible[stationLayer], isFalse);
        expect(_empty(app.map.filters[spotCoreLayer]), isFalse);
        expect(app.map.sources[spotAnchorSource]!['features'], isNotEmpty);
        expect(app.map.visible[railDimLayer], isFalse, reason: '받은 층은 바로 되돌아온다');

        app.map.broken.clear();
        app.map.refused.clear();
        solo.set('l_nara_line');
        await app.settle(40);
        expect(app.map.visible[stationLayer], isTrue);
        expect(_empty(app.map.filters[spotCoreLayer]), isTrue);
        expect(app.map.sources[spotAnchorSource]!['features'], isEmpty);

        app.map.sent.clear();
        app.map.fed.clear();
        solo.set(null);
        await app.settle(40);
        expect([for (final (layer, _) in app.map.sent) if (layer.startsWith('spot-')) layer], isEmpty);
        expect(app.map.fed, isNot(contains(spotAnchorSource)));
      });
    });

    for (final lost in const ['캡슐', '고리']) {
      testWidgets('기준역의 $lost 그림을 올리지 못하면 그 그림을 쓰는 층을 비워 두고, 다음 갱신이 그림부터 다시 올려 채운다', skip: noPack != null, (tester) async {
        await onMap(tester, (app) async {
          final image = lost == '캡슐'
              ? spotPillImage('n_kyoto', AnchorRole.stop, dark: false, language: 'ko', ratio: 1)
              : spotRingImage(spotRingOf(AnchorRole.stop), large: true, dark: false);
          bool drawn(String layer) => !_empty(app.map.filters[layer]) || !_empty(app.map.filters[spotHubLayer(layer)]);
          app.map.refused.add(image);
          await app.spot(const MapSpotlightTarget(ref: _haruka, anchorNodeId: 'n_kyoto'));
          expect(app.map.images, isNot(contains(image)));
          expect(_empty(app.map.filters[spotCoreLayer]), isFalse, reason: '선은 그린다');
          expect(drawn(spotAnchorPillLayer), isFalse);
          expect(drawn(spotAnchorRingLayer), isFalse);

          app.map.refused.clear();
          app.map.fed.clear();
          await app.tapMap({'node': app.shape.active.ends.firstWhere((node) => node != 'n_kyoto')}, layer: spotFarDotLayer);
          await app.settle(30);
          expect(app.map.fed.where((name) => name == image), hasLength(1), reason: '못 올린 그림만 다시 올린다');
          expect(app.map.fed.lastIndexOf(spotAnchorSource), greaterThan(app.map.fed.indexOf(image)), reason: '그림 뒤에 출처를 다시 채운다');
          expect(drawn(spotAnchorPillLayer), isTrue);
          expect(drawn(spotAnchorRingLayer), isTrue);
        });
      });
    }

    testWidgets('기준역 그림이 상한을 넘게 쌓이면 스포트라이트를 끝낸 뒤에 스타일을 다시 실어 비운다', skip: noPack != null, (tester) async {
      await onMap(tester, (app) async {
        List<String> styles() => [for (final update in app.map.updates) if (update['styleString'] case final String style) style];
        await app.spot(const MapSpotlightTarget(ref: _sanyo));
        final stops = app.shape.active.stops.toList();
        expect(stops.length, greaterThan(SpotlightPainter.imageLimit));
        final spot = app.container.read(spotlightProvider.notifier);
        for (final node in stops) {
          spot.show(MapSpotlightTarget(ref: _sanyo, anchorNodeId: node));
          await app.settle(4);
        }
        await app.settle(40);
        expect(app.map.images.where((name) => name.startsWith('spot-')).toSet().length, greaterThan(SpotlightPainter.imageLimit));
        expect(styles(), isEmpty, reason: '보고 있는 동안에는 다시 싣지 않는다');

        await tester.tap(keyed('spotlight-close'));
        await app.settle(50);
        expect(styles(), hasLength(1));
        expect(styles().single, contains('"noriori:revision":1'));
        app.map.styleLoaded();
        await app.settle(50);

        // 새 스타일에는 그림이 없다. 다시 올리고, 끝내도 또 싣지 않는다
        app.map.fed.clear();
        await app.spot(MapSpotlightTarget(ref: _sanyo, anchorNodeId: stops.first));
        expect(app.map.fed.where((name) => name.startsWith('spot-pill')), isNotEmpty);
        await tester.tap(keyed('spotlight-close'));
        await app.settle(50);
        expect(styles(), hasLength(1));
      });
    });

    testWidgets('대상을 읽지 못하면 읽지 못했다고 적는다. 그릴 선로가 없는 대상은 「위치 미상」이다', skip: noPack != null, (tester) async {
      Finder within(String text) => find.descendant(of: find.byType(MapSpotlightCard), matching: shown(text));
      await onMap(tester, (app) async {
        await app.spot(const MapSpotlightTarget(ref: SpotLine('l_none')));
        expect(within(t.spotlight.noPosition), findsOneWidget);
        expect(within(t.app.loadFailed), findsNothing);
      });
      await onMap(tester, overrides: [spotlightResolverProvider.overrideWith((ref) => throw StateError('읽지 못했다'))], (app) async {
        await app.spot(const MapSpotlightTarget(ref: _sanyo));
        expect(within(t.app.loadFailed), findsOneWidget);
        expect(within(t.spotlight.noPosition), findsNothing);
      });
    });

    testWidgets('읽는 동안은 가운데에 24dp 표시가 돌고, 읽지 못하면 「다시 시도」가 다시 읽어 카드를 채운다', skip: noPack != null, (tester) async {
      final loading = find.byKey(const ValueKey('spotlight-loading')), retry = find.byKey(const ValueKey('spotlight-retry'));
      var reads = 0;
      final late = Completer<void>();
      await onMap(tester, overrides: [
        spotlightResolverProvider.overrideWith((ref) async {
          if (++reads == 1) throw StateError('읽지 못했다');
          await late.future;
          final marks = await ref.watch(routeMarksProvider.future);
          return SpotlightResolver(ref.watch(networkProvider), marks.hues, places: await ref.watch(spotPlacesProvider.future));
        }),
      ], (app) async {
        await app.spot(const MapSpotlightTarget(ref: _sanyo));
        expect(tester.getSize(retry).height, greaterThanOrEqualTo(48));
        await tester.tap(retry);
        await app.settle(4);
        expect(retry, findsNothing);
        final ring = find.descendant(of: loading, matching: find.byType(CircularProgressIndicator));
        expect(tester.getSize(ring), const Size.square(24));
        expect(tester.getSize(loading).height, 96);
        expect(tester.getCenter(ring).dx, closeTo(195, 1));
        late.complete();
        await app.settle(50);
        expect((reads, loading.evaluate().length), (2, 0));
        expect(find.byKey(const ValueKey('spotlight-title')), findsOneWidget);
      });
    });

    // Exception이면 riverpod이 38초까지 스스로 다시 한다. 그동안 돌림 표시만 두지 않고 바로 알린다
    for (final (name, target, override) in <(String, SpotlightRef, Override Function(Future<void> Function() read))>[
      ('카드', _sanyo, (read) => spotlightCardProvider.overrideWith((ref) => read().then((_) => null))),
      ('꼴', _sanyo, (read) => spotlightResolverProvider.overrideWith((ref) async {
            await read();
            final marks = await ref.watch(routeMarksProvider.future);
            return SpotlightResolver(ref.watch(networkProvider), marks.hues, places: await ref.watch(spotPlacesProvider.future));
          })),
      ('역 좌표', _sanyo, (read) => spotPlacesProvider.overrideWith((ref) async {
            await read();
            return SpotPlaces(nodes: const {}, platforms: const []);
          })),
      ('기호와 색', _sanyo, (read) => routeMarksProvider.overrideWith((ref) async {
            await read();
            return ref.watch(packReaderProvider).routeMarks();
          })),
      ('계통 이름', const SpotService('s_biwako'), (read) => serviceNamesProvider.overrideWith((ref) async {
            await read();
            return const {'s_biwako': '비와코선'};
          })),
      ('열차 표', _haruka, (read) => trainCatalogProvider.overrideWith((ref) async {
            await read();
            return const {};
          })),
    ]) {
      testWidgets('읽다가 Exception이 나도 「다시 시도」가 바로 보이고, 누르면 돌림 표시를 거쳐 채운다 ($name)', skip: noPack != null, (tester) async {
        final loading = find.byKey(const ValueKey('spotlight-loading')), retry = find.byKey(const ValueKey('spotlight-retry'));
        final late = Completer<void>();
        var broken = true;
        await onMap(tester, overrides: [
          override(() async {
            if (broken) throw Exception('읽지 못했다');
            await late.future;
          }),
        ], (app) async {
          openSpotlight(tester.element(find.byType(MapHomeScreen)), tester.state<ConsumerState>(find.byType(MapHomeScreen)).ref, MapSpotlightTarget(ref: target));
          await app.settle(4);
          expect(retry, findsOneWidget, reason: '200ms가 안 되어 알린다');
          expect(loading, findsNothing);
          // 스스로 다시 읽는 동안에도 깜빡이지 않는다
          for (var i = 0; i < 20; i++) {
            await app.settle(1);
            expect(retry, findsOneWidget);
          }
          broken = false;
          await tester.tap(retry);
          await app.settle(4);
          expect((retry.evaluate().length, loading.evaluate().length), (0, 1));
          late.complete();
          await app.settle(50);
          expect((retry.evaluate().length, loading.evaluate().length), (0, 0));
          expect(find.byKey(const ValueKey('spotlight-title')), name == '카드' ? findsNothing : findsOneWidget);
          expect(tester.takeException(), isNull);
        });
      });
    }

    for (final (failures, tries) in const [(2, true), (50, false)]) {
      testWidgets('표식 그림이 $failures번 실패하면 ${tries ? '다시 올려 채운다' : '세 번만 해 보고 지도는 그대로 그린다'}', skip: noPack != null, (tester) async {
        await onMap(tester, (app) async {
          app.map
            ..images.clear()
            ..filters.clear()
            ..imageFailures = failures;
          app.map.styleLoaded();
          await app.settle(60);
          expect(app.map.images, tries ? isNotEmpty : isEmpty);
          if (!tries) expect(app.map.imageFailures, failures - 3);
          expect(app.map.filters, contains(stationLayer));
        });
      });
    }
  });

  testWidgets('단독 보기와 「승차만」을 함께 켜면 그 노선의 탄 역만 남는다', skip: noPack != null, (tester) async {
    await onMap(tester, (app) async {
      // 앞 시험이 저장한 山陽本線 두 역이 탄 역의 전부다
      await tester.tap(find.text(t.map.chip.ridden));
      await app.settle(40);
      final ridden = _numbers(app.map.filters[stationLayer]);
      expect(ridden, isNotEmpty);
      app.container.read(soloLineIdProvider.notifier).set('l_sanyo_main_line');
      await app.settle(40);
      expect(_numbers(app.map.filters[stationLayer]), ridden, reason: '탄 역이 모두 이 노선에 있다');
      expect((app.map.sources[soloLabelsSource]!['features'] as List).length, lessThanOrEqualTo(2));
      app.container.read(soloLineIdProvider.notifier).set('l_yamanote_line');
      await app.settle(40);
      expect(_numbers(app.map.filters[stationLayer]), isEmpty, reason: '이 노선에는 탄 역이 없다');
      expect(app.map.sources[soloLabelsSource]!['features'], isEmpty);
    });
  });

  testWidgets('단독 보기에 연도를 켜면 저배율에도 그해에 있던 역만 남고, 역 이름을 꺼도 점은 남는다', skip: noPack != null, (tester) async {
    await onMap(tester, (app) async {
      Set<String> dots() => {
            for (final feature in app.map.sources[soloLabelsSource]!['features'] as List) ((feature as Map)['properties'] as Map)['name'] as String,
          };
      // 留萌本線의 留萌–増毛는 2016년에 없어졌다
      app.container.read(soloLineIdProvider.notifier).set('l_rumoi_main_line');
      await app.settle(40);
      expect(dots(), contains('마시케'));
      await tester.tap(find.text(t.map.chip.year));
      await app.settle(40);
      void slide(int year) => tester.widget<Slider>(find.byType(Slider)).onChanged!(year.toDouble());
      slide(2010);
      await app.settle(40);
      expect(dots(), contains('마시케'));
      slide(2020);
      await app.settle(40);
      expect(dots(), isNot(contains('마시케')));
      expect(dots(), isNotEmpty);
      expect(app.map.visible[soloStationDotLayer], isTrue);
    });
  });

  /// 노선 [line]을 [anchor]에서 비춘 것.
  Future<(SpotlightShape, SpotlightPlan)> planOf(String line, String anchor, {String? day}) async {
    final container = rig.container();
    addTearDown(container.dispose);
    final resolver = await container.read(spotlightResolverProvider.future);
    final shape = resolver.resolve(SpotLine(line), day: day == null ? null : DateSpan.parse(day), anchorNodeId: anchor)!;
    return (shape, SpotlightPlan.of(shape, network: rig.network, tokens: AppTokens.light));
  }

  test('환승역이 기준역이면 고리·캡슐과 역 점이 대상의 선 위 한 점이다. 통합 노드와 승강장에는 아무것도 두르지 않는다', skip: noPack, () async {
    for (final (line, node) in const [
      ('l_yamanote_line', 'n_shinjuku'),
      ('l_green_line', 'n_center_kita'),
      ('l_yokohama_subway_line_3', 'n_center_kita'),
      ('l_uetsu_main_line', 'n_akita'),
      ('l_ou_main_line', 'n_akita'),
    ]) {
      final (shape, plan) = await planOf(line, node);
      final key = shape.active.hubStops.of(node)!.key;
      expect(shape.active.edges, contains(key ~/ 2), reason: line);
      for (final layer in spotOutsideLayers) {
        for (final suffix in ['', osmSuffix]) {
          expect(plan.filters['${spotHubLayer(layer)}$suffix'], matchInts('k', {key}), reason: line);
          expect(plan.filters['$layer$suffix'], noneFilter, reason: line);
        }
        expect(plan.filters[spotOutsideLayer(layer)], noneFilter, reason: line);
      }
      final dots = _numbers([for (final layer in const [spotEndLayer, spotStopLayer, spotPartialLayer, spotPassLayer]) plan.filters[spotHubLayer(layer)]]);
      expect(dots, contains(key), reason: line);
      expect(plan.hitNodes[('k', key)], node, reason: line);
    }
  });

  test('경로 밖의 환승역이 기준역이면 고리와 캡슐만 통합 노드에 선다', skip: noPack, () async {
    final (shape, plan) = await planOf('l_yamanote_line', 'n_kyoto');
    expect(shape.anchorRole, AnchorRole.outside);
    for (final layer in spotOutsideLayers) {
      expect(plan.filters[spotOutsideLayer(layer)], ['all', ['!=', ['coalesce', ['get', 'sc'], ''], shape.excludedSc], matchStrings('sh', {'sh_n_kyoto'})]);
      expect(plan.properties, contains(spotOutsideLayer(layer)));
      expect(plan.filters[spotHubLayer(layer)], noneFilter);
      expect(plan.filters[layer], noneFilter);
    }
  });

  test('폐선이 없는 노선의 경로 밖 기준역이 폐역이어도 타일의 고리와 캡슐은 남는다', skip: noPack, () async {
    // 南大阪線의 屯鶴峰: 마지막 날이 기준일 전이라 지금 모습에 경로 밖으로 보인다
    final (shape, plan) = await planOf('l_minami_osaka_line', 'n_donzurubo', day: '1945-05-31');
    expect((shape.anchorRole, shape.anchorHasPosition, shape.hasClosedContent), (AnchorRole.outside, true, false));
    const open = '["==",["get","closed"],0]';
    for (final layer in const [spotAnchorRingLayer, spotAnchorPillLayer]) {
      final filter = plan.filters[layer];
      expect(_numbers(filter), {rig.network.siteOf('n_donzurubo')}, reason: layer);
      expect(jsonEncode(filter), isNot(contains(open)), reason: layer);
    }
    expect(jsonEncode(plan.filters[spotStopLayer]), contains(open), reason: '정차역 점은 그대로 지금 역만이다');
  });

  testWidgets('옛 모습을 비추면 기준역 캡슐과 저배율 이름표도 그날의 역 이름이다', skip: noPack != null, (tester) async {
    await onMap(tester, (app) async {
      String? far(String node) => [
            for (final feature in app.map.sources[spotFarSource]!['features'] as List)
              if (((feature as Map)['properties'] as Map)['node'] == node) (feature['properties'] as Map)['name'] as String,
          ].firstOrNull;
      String pill() => ((((app.map.sources[spotAnchorSource]!['features'] as List).single as Map)['properties'] as Map)['pill']) as String;
      const line = SpotLine('l_sanin_main_line');
      final names = <String?>[];
      final pills = <String>[];
      for (final day in [DateSpan.parse('1955-01-01'), null]) {
        await app.spot(MapSpotlightTarget(ref: line, day: day, anchorNodeId: 'n_matsue'));
        names.add(far('n_izumoshi'));
        await app.spot(MapSpotlightTarget(ref: line, day: day, anchorNodeId: 'n_izumoshi'));
        expect(app.shape.anchorRole, AnchorRole.stop);
        pills.add(pill());
        expect(app.map.images, contains(pill()));
      }
      expect(names, ['이즈모이마이치', '이즈모시']);
      // 이름이 다르므로 그림의 이름도 다르다. 같으면 지도 엔진이 앞 그림을 다시 쓴다
      expect(pills.first, contains('1955-01-01'));
      expect(pills.toSet(), hasLength(2));
    });
  });

  for (final (what, date) in const [('지난 날', '2026-05-02'), ('앞날', '2026-12-28')]) {
    testWidgets('스포트라이트에서 연 한 번에 기록을 저장하면($what) 기록 탭으로 가며 스포트라이트를 끝낸다', skip: noPack != null, (tester) async {
      RealPack.now += 60000;
      await openAt(tester, rig, '/station/n_kyoto', size: const Size(390, 2400), (app) async {
        await tester.tap(find.descendant(of: keyed('station-line-l_nara_line'), matching: find.byIcon(Icons.map_outlined)));
        await app.settle(50);
        expect(app.container.read(spotlightReturnProvider).hasRoute, isTrue);
        unawaited(app.router.push<void>('/journey?from=n_kyoto&to=n_osaka&date=$date'));
        for (var i = 0; i < 40 && keyed('journey-save').evaluate().isEmpty; i++) {
          await app.settle(10);
        }
        await app.settle(10);
        await tester.tap(keyed('journey-save'));
        await app.settle(50);
        expect(app.path, '/record');
        expect(app.target, isNull);
        expect(app.container.read(spotlightReturnProvider).hasRoute, isFalse);
        // 지도 탭은 보통 지도이고 아래 탭이 있다
        await tester.tap(find.text(t.tabs.map));
        await app.settle(50);
        expect(app.path, '/map');
        expect(find.byType(MapSpotlightCard), findsNothing);
        expect(_empty(app.map.filters[spotCoreLayer]), isTrue);
      });
    });
  }

  testWidgets('기록 탭에서 비추고 곧바로 끝내기를 되풀이해도 「+」 단추의 표식이 겹치지 않는다', skip: noPack != null, (tester) async {
    await onMap(tester, (app) async {
      app.router.go('/record');
      await app.settle();
      expect(tester.widget<FloatingActionButton>(find.byType(FloatingActionButton)).heroTag, isNull);
      final screen = tester.state<ConsumerState>(find.byType(MapHomeScreen, skipOffstage: false));
      for (final wait in const [1, 3, 6]) {
        openSpotlight(screen.context, screen.ref, const MapSpotlightTarget(ref: _sanyo));
        await tester.pump(Duration(milliseconds: 16 * wait));
        leaveSpotlight(screen.context, screen.ref);
        await tester.pump(Duration(milliseconds: 16 * wait));
        expect(tester.takeException(), isNull, reason: '$wait');
      }
      await app.settle(20);
      expect(app.path, '/record');
    });
  });

  test('기준역 고리는 어느 배율에서나 시종착 점의 테까지 드러낸다', () {
    double at(List<double> values, double zoom) {
      const stops = [4.0, 8.0, 11.0, 14.0, 17.0];
      final i = stops.lastIndexWhere((stop) => stop <= zoom).clamp(0, stops.length - 2);
      return values[i] + (values[i + 1] - values[i]) * (zoom - stops[i]) / (stops[i + 1] - stops[i]);
    }

    final layers = (jsonDecode(railStyle(tiles: 'rail.pmtiles', tokens: AppTokens.light)) as Map)['layers'] as List;
    final paint = layers.cast<Map<String, Object?>>().firstWhere((layer) => layer['id'] == spotEndLayer)['paint']! as Map;
    final end = [for (final (i, value) in (paint['circle-radius']! as List).indexed) if (i > 3 && i.isEven) (value as num).toDouble()];
    expect(end, hasLength(5));
    for (var zoom = 4.0; zoom <= 17; zoom += 0.25) {
      final image = zoom < spotTileMinZoom ? spotRingImageRadius.small : spotRingImageRadius.large;
      final radius = at(spotRingRadii, zoom);
      final inner = radius - (spotRingStroke / 2 + spotRingGap) * radius / image;
      expect(inner, greaterThanOrEqualTo(at(end, zoom) + spotEndStroke - .001), reason: 'z$zoom');
    }
  });

  test('스포트라이트의 색: 정차역은 글자색 테, 통과역은 흐린 점이고 테가 없다', () {
    for (final tokens in [AppTokens.light, AppTokens.dark]) {
      final pass = spotPassProperties(tokens);
      expect(pass['circle-radius'], 2);
      expect(pass.keys, isNot(contains('circle-stroke-width')));
      expect(pass['circle-color'], isNot(spotLineProperties(spotCoreLayer, tokens)['line-color']));
    }
  });
}
