import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/features/map/map_filters.dart';
import 'package:noriori/features/map/map_layer_ids.dart';
import 'package:noriori/features/map/ui/map_home_screen.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';

import 'real_pack_rig.dart';
import 'wait_until.dart';

// 지도 「연도」: 그해까지 탄 구간만 색으로 보인다 (DESIGN §6.1 타임 슬라이더). 실제 판과 실제 기록으로 층 필터를 본다.

/// 층 필터만 적어 두는 가짜 지도.
class _FakeMap extends MapLibrePlatform {
  final filters = <String, Object?>{};

  @override
  Future<void> initPlatform(int id) async {}

  @override
  Widget buildView(Map<String, dynamic> creationParams, OnPlatformViewCreatedCallback onPlatformViewCreated,
          Set<Factory<OneSequenceGestureRecognizer>>? gestureRecognizers) =>
      _Created(onCreated: () => onPlatformViewCreated(1));

  @override
  Future<void> setFilter(String layerId, dynamic filter) async => filters[layerId] = filter;

  /// 그 밖의 부름은 모두 아무 일도 하지 않는다.
  @override
  dynamic noSuchMethod(Invocation invocation) => switch (invocation.memberName) {
        #getVisibleRegion => Future.value(LatLngBounds(southwest: const LatLng(24, 122), northeast: const LatLng(46, 146))),
        #animateCamera || #moveCamera || #easeCamera => Future<bool?>.value(true),
        #updateMapOptions || #queryCameraPosition => Future<CameraPosition?>.value(),
        #setLayerVisibility => Future<void>.value(),
        #addImage || #setGeoJsonSource => Future<void>.value(),
        _ => Future<dynamic>.value(),
      };

  /// 탄 구간 층 셋이 고른 구간 번호.
  Set<int> get ridden => {
        for (final layer in [riddenJrLayer, riddenOtherLayer, riddenClosedLayer]) ..._numbers(filters[layer]),
      };

  static Set<int> _numbers(Object? filter) => {
        for (final hit in RegExp(r'"(\d+)"').allMatches(jsonEncode(filter))) int.parse(hit.group(1)!),
      };
}

class _Created extends StatefulWidget {
  const _Created({required this.onCreated});

  final VoidCallback onCreated;

  @override
  State<_Created> createState() => _CreatedState();
}

class _CreatedState extends State<_Created> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.onCreated());
  }

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

void main() {
  testWidgets('탄 해에는 색이 있고 그 앞 해에는 없다. 기록이 바뀌면 다시 칠한다', skip: noPack != null, (tester) async {
    final map = _FakeMap();
    final before = MapLibrePlatform.createInstance;
    MapLibrePlatform.createInstance = () => map;
    addTearDown(() => MapLibrePlatform.createInstance = before);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final rig = (await tester.runAsync(RealPack.open))!;
    // 두 해에 한 노선씩: 山手線은 2024년, 久留里線은 2025년
    final network = rig.network;
    ({Ride ride, Set<int> edges}) ride(String id, String lineId, String date) {
      final route = network.routes.values.firstWhere((r) => r.lineId == lineId);
      final stops = [for (final stop in network.stops(route.id)) if (network.isShown(stop.node)) stop.node];
      final made = Ride(
        rideId: RideId(id),
        legs: [
          RideLeg(
            seq: 0,
            lineId: LineId(lineId),
            routeId: RouteId(route.id),
            fromNode: NodeId(stops[0]),
            toNode: NodeId(stops[1]),
            direction: null,
            lineLabel: 'x',
            fromLabel: 'a',
            toLabel: 'b',
          ),
        ],
        dateInput: date,
        datasetVersion: rig.session.pack.edition,
        createdAt: 1,
        updatedAt: 1,
        deviceId: 'd',
      );
      final derived = RideInterpreter(network).ride(made);
      return (ride: made, edges: {for (final hit in derived.edges) hit.edge});
    }

    final lines = [
      for (final MapEntry(:key, :value) in rig.book.lines.entries)
        if (value == '야마노테선' || value == '쿠루리선') key,
    ];
    expect(lines, hasLength(2));
    final first = ride('r1', lines[0], '2024-05-01');
    final second = ride('r2', lines[1], '2025-05-01');
    expect(first.edges, isNotEmpty);
    expect(second.edges, isNotEmpty);
    await tester.runAsync(() => rig.session.records.apply(Change(before: const [], after: [first.ride])));

    final container = ProviderContainer(overrides: [...rig.overrides, railTilesProvider.overrideWithValue('rail.pmtiles')]);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TranslationProvider(
          child: MaterialApp(theme: appTheme(Brightness.light), home: const Scaffold(body: MapHomeScreen())),
        ),
      ),
    );
    await tester.pump();
    map.onMapStyleLoadedPlatform(null);
    await waitUntil(tester, () => map.ridden.isNotEmpty);
    expect(map.ridden, first.edges);

    // 연도를 켠다. 올해(2026)까지 탄 구간이 모두 색이다. 읽는 동안에도 앞의 칠이 남아 깜빡이지 않는다
    await tester.tap(find.text(AppLocale.ko.buildSync().map.chip.year));
    await tester.pump();
    expect(map.ridden, first.edges);
    final slider = find.byType(Slider);
    void slide(int year) => tester.widget<Slider>(slider).onChanged!(year.toDouble());
    // 해를 앞뒤로 옮긴다. 2023년에는 아직 타지 않았다
    await waitUntil(tester, () => container.read(riddenYearsProvider).hasValue);
    await tester.pump(const Duration(milliseconds: 40));
    slide(2023);
    await waitUntil(tester, () => map.ridden.isEmpty);
    slide(2024);
    await waitUntil(tester, () => map.ridden.isNotEmpty);
    expect(map.ridden, first.edges);
    final year2024 = jsonEncode(yearFilter(2024).last);
    // 그해에 없던 선로는 칠하지 않는다: 탄 선의 필터도 그해 조건을 갖는다
    for (final layer in [riddenJrLayer, riddenOtherLayer, riddenClosedLayer]) {
      expect(jsonEncode(map.filters[layer]), contains(year2024), reason: layer);
    }

    // 켜 둔 채 기록이 늘면 따라온다
    slide(2026);
    await tester.pump();
    await tester.runAsync(() => rig.session.records.apply(Change(before: const [], after: [second.ride])));
    await waitUntil(tester, () => map.ridden.length > first.edges.length);
    expect(map.ridden, {...first.edges, ...second.edges});
    slide(2024);
    await waitUntil(tester, () => map.ridden.length == first.edges.length);

    // 「승차만」의 역도 그해까지 탄 구간의 것만이다. 이듬해 탄 역이 선 없는 땅에 떠 있지 않다
    Set<int> sites(Set<int> edges) => {for (final node in publicNodesOfEdges(network, edges)) ?network.siteOf(node)};
    final chip = find.text(AppLocale.ko.buildSync().map.chip.ridden);
    await tester.tap(chip);
    await waitUntil(tester, () => _FakeMap._numbers(map.filters[stationLayer]).isNotEmpty);
    expect(sites(first.edges), isNotEmpty);
    expect(_FakeMap._numbers(map.filters[stationLayer]), sites(first.edges));
    expect(sites(second.edges).difference(sites(first.edges)), isNotEmpty);
    slide(2026);
    await waitUntil(tester, () => _FakeMap._numbers(map.filters[stationLayer]).length > sites(first.edges).length);
    expect(_FakeMap._numbers(map.filters[stationLayer]), sites({...first.edges, ...second.edges}));
    await tester.tap(chip);
    slide(2024);
    await waitUntil(tester, () => map.ridden.length == first.edges.length);

    // 껐다 켜면 올해부터다. 끄기 전의 해로 다시 옮겨도 칠이 따라온다
    await tester.tap(find.text(AppLocale.ko.buildSync().map.chip.year));
    await waitUntil(tester, () => map.ridden.length > first.edges.length);
    await tester.tap(find.text(AppLocale.ko.buildSync().map.chip.year));
    await tester.pump();
    slide(2024);
    await waitUntil(tester, () => map.ridden.length == first.edges.length);
    expect(map.ridden, first.edges);

    // 단독 보기에서는 그 노선만이다
    slide(2026);
    await waitUntil(tester, () => map.ridden.length > first.edges.length);
    container.read(soloLineIdProvider.notifier).set(lines[1]);
    await waitUntil(tester, () => map.ridden.length == second.edges.length && map.ridden.containsAll(second.edges));

    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(rig.close);
  });
}
