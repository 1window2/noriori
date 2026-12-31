import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_gl/maplibre_gl.dart' show CameraPosition, LatLng;
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/features/map/map_layer_ids.dart';
import 'package:noriori/features/map/ui/map_home_screen.dart';
import 'package:noriori/i18n/strings.g.dart';

import 'fake_map.dart';
import 'real_pack_rig.dart';
import 'wait_until.dart';

// 프로그램이 지도를 옮기는 차례: 뒤에 시작한 이동이 이기고, 손으로 옮긴 지도는 화면 크기가 바뀌어도 그대로다. 실제 판의 역 좌표를 쓴다

/// 지도가 옮겨 간 가운데의 위도·경도(소수 첫째 자리)
List<String> _targets(FakeMap map) => [
      for (final move in map.moves)
        if (move case [_, {'target': [final double lat, final double lon]}]) '${lat.toStringAsFixed(1)},${lon.toStringAsFixed(1)}',
    ];

void main() {
  late RealPack rig;
  late ProviderContainer container;

  Future<FakeMap> start(WidgetTester tester) async {
    useFakeMap();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    rig = (await tester.runAsync(RealPack.open))!;
    container = ProviderContainer(overrides: [...rig.overrides, railTilesProvider.overrideWithValue('rail.pmtiles')]);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TranslationProvider(
          child: MaterialApp(theme: appTheme(Brightness.light), home: const Scaffold(body: MapHomeScreen())),
        ),
      ),
    );
    await tester.pump();
    await waitUntil(tester, () => container.read(unitHitsProvider).hasValue);
    return fakeMaps.single;
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(rig.close);
  }

  /// 비동기 일이 더 보내지 않을 만큼 기다린다
  Future<void> rest(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  String line(String name) => rig.book.lines.entries.firstWhere((entry) => entry.value == name).key;
  void solo(String? lineId) => container.read(soloLineIdProvider.notifier).set(lineId);

  testWidgets('역을 찾아가는 중에 「전국 보기」를 누르면 그 역으로 되돌아가지 않는다', skip: noPack != null, (tester) async {
    final map = await start(tester);
    map.styleLoaded();
    await waitUntil(tester, () => map.moves.isNotEmpty);
    await rest(tester);
    final japan = _targets(map).last;
    final route = rig.network.routes.values.firstWhere((route) => route.lineId == line('야마노테선'));
    final gate = map.animateGate = Completer<void>();
    container.read(mapFocusProvider.notifier).focus(rig.network.stops(route.id).first.node);
    await waitUntil(tester, () => _targets(map).last != japan);
    await tester.tap(find.byTooltip(AppLocale.ko.buildSync().map.wholeJapan));
    await rest(tester);
    expect(_targets(map).last, japan);
    map
      ..animateGate = null
      ..camera = const CameraPosition(target: LatLng(38, 137.4), zoom: 4);
    gate.complete();
    await rest(tester);
    expect(_targets(map).last, japan);
    await close(tester);
  });

  testWidgets('좌표를 모르는 역을 찾아가면 처음 여는 지도는 전국을 맞추고, 보던 지도는 그대로 둔다', skip: noPack != null, (tester) async {
    final map = await start(tester);
    container.read(mapFocusProvider.notifier).focus('n_louvre_ten');
    await rest(tester);
    expect(map.moves, isEmpty);
    map.styleLoaded();
    await waitUntil(tester, () => map.moves.isNotEmpty);
    await rest(tester);
    final japan = _targets(map).last;
    await tester.tap(find.byTooltip(AppLocale.ko.buildSync().map.wholeJapan));
    await rest(tester);
    expect(_targets(map).last, japan);
    final moves = map.moves.length;
    container.read(mapFocusProvider.notifier).focus('n_louvre_ten');
    await rest(tester);
    expect(map.moves, hasLength(moves));
    await close(tester);
  });

  testWidgets('지금 역과 폐역이 함께 눌리면 지금 역이다', skip: noPack != null, (tester) async {
    final map = await start(tester);
    map.styleLoaded();
    await waitUntil(tester, () => map.moves.isNotEmpty);
    await rest(tester);
    Map<Object?, Object?> station(String node, int closed) => {
          'properties': {'node': node, 'closed': closed},
        };
    final tapped = <String?>[];
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TranslationProvider(
          child: MaterialApp(
            theme: appTheme(Brightness.light),
            home: Scaffold(body: MapHomeScreen(onFeature: (feature) => tapped.add(feature.node))),
          ),
        ),
      ),
    );
    await rest(tester);
    for (final (features, want) in [
      ({stationLayer: [station('n_old', 1), station('n_now', 0)]}, 'n_now'),
      ({stationClosedLayer: [station('n_old', 1)]}, 'n_old'),
    ]) {
      fakeMaps.last.features = features;
      fakeMaps.last.onMapClickPlatform({'point': const math.Point<double>(100, 300), 'latLng': const LatLng(35, 135)});
      await rest(tester);
      expect(tapped.last, want);
    }
    await close(tester);
  });

  testWidgets('환승역에서 폐역과 지금 역의 승강장·통합 노드가 함께 눌리면 지금 것이고, 폐역 것만 눌려도 열린다', skip: noPack != null, (tester) async {
    final first = await start(tester);
    first.styleLoaded();
    await waitUntil(tester, () => first.moves.isNotEmpty);
    await rest(tester);
    final tapped = <List<String>>[];
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TranslationProvider(
          child: MaterialApp(
            theme: appTheme(Brightness.light),
            home: Scaffold(body: MapHomeScreen(onFeature: (feature) => tapped.add(feature.nodes))),
          ),
        ),
      ),
    );
    await rest(tester);
    Map<Object?, Object?> platform(String node, int closed) => {
          'properties': {'nodes': node, 'closed': closed},
        };
    for (final (features, want) in [
      ({platformClosedLayer: [platform('n_old', 1)], platformLayer: [platform('n_now', 0)]}, 'n_now'),
      ({platformClosedLayer: [platform('n_old', 1)]}, 'n_old'),
      ({hubNodeClosedLayer: [platform('n_old', 1)], hubNodeLayer: [platform('n_now', 0)]}, 'n_now'),
      ({hubNodeClosedLayer: [platform('n_old', 1)]}, 'n_old'),
    ]) {
      fakeMaps.last.features = features;
      fakeMaps.last.onMapClickPlatform({'point': const math.Point<double>(100, 300), 'latLng': const LatLng(35, 135)});
      await rest(tester);
      expect(tapped.last, [want]);
    }
    await close(tester);
  });

  testWidgets('스타일을 읽는 사이에 켠 단독 보기는 전국 보기가 덮지 않는다', skip: noPack != null, (tester) async {
    final map = await start(tester);
    solo(line('야마노테선'));
    await waitUntil(tester, () => map.moves.isNotEmpty);
    await rest(tester);
    final tokyo = _targets(map).last;
    map.styleLoaded();
    await rest(tester);
    expect(_targets(map).last, tokyo);
    await close(tester);
  });

  testWidgets('단독 보기를 다른 노선으로 바꾸면 앞 노선의 배율 바로잡기가 뒤늦게 오지 않는다', skip: noPack != null, (tester) async {
    final map = await start(tester);
    map.styleLoaded();
    await waitUntil(tester, () => map.moves.isNotEmpty);
    await rest(tester);
    map.moves.clear();
    final gate = map.regionGate = Completer<void>();
    solo(line('야마노테선'));
    await waitUntil(tester, () => map.moves.length == 1);
    solo(line('쿠루리선'));
    await waitUntil(tester, () => map.moves.length == 2);
    final [first, second] = _targets(map);
    expect(first, isNot(second));
    map.regionGate = null;
    gate.complete();
    await rest(tester);
    expect(_targets(map).skip(1).toSet(), {second});
    await close(tester);
  });

  testWidgets('단독 보기는 지도 크기가 바뀌면 다시 맞추되 손으로 옮긴 지도는 그대로 둔다', skip: noPack != null, (tester) async {
    final map = await start(tester);
    map.styleLoaded();
    solo(line('쿠루리선'));
    await rest(tester);
    var moves = map.moves.length;
    tester.view.physicalSize = const Size(390, 700);
    await rest(tester);
    expect(map.moves.length, greaterThan(moves), reason: '맞춘 그대로면 새 크기로 다시 맞춘다');

    moves = map.moves.length;
    await tester.tapAt(const Offset(195, 400));
    const seen = CameraPosition(target: LatLng(35.3, 140.0), zoom: 12);
    map
      ..onCameraMovePlatform(seen)
      ..onCameraIdlePlatform(seen);
    tester.view.physicalSize = const Size(390, 844);
    await rest(tester);
    expect(map.moves, hasLength(moves));
    await close(tester);
  });
}
