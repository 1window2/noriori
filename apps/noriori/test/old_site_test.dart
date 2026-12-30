import 'package:flutter/widgets.dart' show Size;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/router.dart' show mapSelectionOf;
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/features/record/controller/line_search_controller.dart';
import 'package:noriori/features/record/controller/record_list_controller.dart' show recordCommandsProvider;
import 'package:noriori/features/record/controller/station_detail_controller.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart' show VisitSummary;

import 'real_pack_rig.dart';
import 'station_rig.dart';
import 'whole_words.dart';

// 떨어진 옛 자리의 폐역(東名（旧）): 찾기의 줄과 지도의 고리 (DESIGN §7.2·§8.4). 실제 판으로 돈다.
void main() {
  late RealPack rig;
  setUpAll(() async {
    if (noPack == null) rig = await RealPack.open();
  });
  tearDownAll(() async {
    if (noPack == null) await rig.close();
  });

  testWidgets('찾기: 옮긴 역의 옛 줄은 흐리고 지금 역의 줄은 흐리지 않다', skip: noPack != null, (tester) async {
    final container = rig.container();
    addTearDown(container.dispose);
    for (final (text, old, now) in const [
      ('東名', 'n_tona_old', 'n_tona'),
      ('塩尻', 'n_shiojiri_old', 'n_shiojiri'),
      ('松井田', 'n_matsuida_old', 'n_matsuida'),
      ('南稚内', 'n_minami_wakkanai_old', 'n_minami_wakkanai'),
    ]) {
      final rows = (await tester.runAsync(() => container.read(lineSearchProvider(text).future)))!;
      List<bool> dim(String node) => [for (final row in rows) if (row.fromNode == node || row.id == node) row.dim];
      expect(dim(old), allOf(isNotEmpty, everyElement(isTrue)), reason: '$text 옛 역');
      expect(dim(now), allOf(isNotEmpty, contains(isFalse)), reason: '$text 지금 역');
    }
  });

  testWidgets('찾기: 흐린 옛 역의 줄에는 새 역의 계통 기호가 없다', skip: noPack != null, (tester) async {
    final container = rig.container();
    addTearDown(container.dispose);
    final badges = await tester.runAsync(() => container.read(stationBadgesProvider((node: 'n_shiojiri_old', lineId: 'l_chuo_main_line', dim: true)).future));
    final now = await tester.runAsync(() => container.read(stationBadgesProvider((node: 'n_shiojiri', lineId: 'l_chuo_main_line', dim: false)).future));
    // 새 역에는 계통의 기호(CO)가 있고, 옛 역은 노선 색 칩뿐이다
    expect(now!.map((badge) => badge.code), contains('CO'));
    expect(badges!.map((badge) => badge.code).nonNulls, isEmpty);
  });

  testWidgets('지도의 고리: 옛 역은 제 점에, 환승역에 든 새 역은 환승역에 두른다', skip: noPack != null, (tester) async {
    final network = rig.network;
    for (final node in const ['n_tona_old', 'n_shiojiri_old', 'n_hakata_old']) {
      final ring = mapSelectionOf(network, StationTarget(node))!;
      expect((ring.node, ring.site, ring.hub), (node, network.data.nodeSites[node], null), reason: node);
    }
    final hakata = mapSelectionOf(network, StationTarget('n_hakata'))!;
    expect(hakata.hub, isNotNull);
    expect(hakata.site, network.data.groupNumbers[network.groupOf('n_hakata')]);
  });

  /// [old]와 같은 역의 지금 자리 노드. 옛 자리뿐인 묶음이면 null이다.
  String? nowOf(Network network, String old) =>
      network.stationNodes(old).where((node) => !network.data.nodeSites.containsKey(node) && network.data.publicNodes.contains(node)).firstOrNull;

  /// 환승역에 든 옛 자리.
  List<String> inHubs(Network network) => [for (final node in network.data.nodeSites.keys) if (stationUnitOf(network, node)?.hub != null) node]..sort();

  test('환승역에 든 옛 자리에는 한 갈래의 선만 닿는다. 그래서 「가 봤음」 토글이 하나다', skip: noPack != null, () {
    final network = rig.network;
    final nodes = inHubs(network);
    expect(nodes.length, greaterThanOrEqualTo(25));
    for (final node in nodes) {
      final site = stationUnitOf(network, node)!.site;
      final tones = {
        for (final edge in network.edges.values)
          if (site.contains(edge.from) || site.contains(edge.to))
            for (final attr in network.attrsOfEdge(edge.id)) network.data.operators.firstWhere((operator) => operator.id == attr.operatorId).category == 'jr',
      };
      expect(tones, hasLength(1), reason: '$node: 갈래가 둘이면 갈래마다 토글을 두어야 한다');
    }
  });

  test('옛 자리와 지금 역은 서로의 방문과 승하차를 보지 않는다', skip: noPack != null, () async {
    final network = rig.network;
    var pairs = 0;
    for (final old in network.data.nodeSites.keys) {
      final now = nowOf(network, old);
      if (now == null) continue;
      pairs++;
      VisitSummary visit(String node) => VisitSummary(visitId: VisitId('v-$node'), node: node, label: node);
      Future<(StationVisits, StationVisits)> read({List<String> visited = const [], Set<String> alighted = const {}}) async {
        final container = ProviderContainer(overrides: [
          ...rig.overrides,
          visitsProvider.overrideWith((ref) => Stream.value([for (final node in visited) visit(node)])),
          alightedNodesProvider.overrideWith((ref) => Stream.value(alighted)),
          riddenEdgeTonesProvider.overrideWithValue(riddenEdgeTones(network, const {}, day: rig.today)),
          stationHubsProvider.overrideWith((ref) => network.data.hubs),
        ]);
        addTearDown(container.dispose);
        final here = stationVisitsProvider(stationUnitOf(network, old)!), there = stationVisitsProvider(stationUnitOf(network, now)!);
        container
          ..listen(here, (_, _) {})
          ..listen(there, (_, _) {});
        await Future.wait([container.read(visitsProvider.future), container.read(alightedNodesProvider.future), container.read(stationHubsProvider.future)]);
        return (container.read(here), container.read(there));
      }

      final (oldBoth, nowBoth) = await read(visited: [old, now]);
      expect(oldBoth.visits.map((visit) => visit.node), [old], reason: old);
      expect(nowBoth.visits.map((visit) => visit.node), [now], reason: old);
      expect(oldBoth.split, isFalse, reason: old);
      final (oldLocked, nowFree) = await read(alighted: {old});
      expect((oldLocked.locked.isNotEmpty, nowFree.locked.isEmpty, nowFree.anyOn), (true, true, false), reason: old);
      final (oldFree, nowLocked) = await read(alighted: {now});
      expect((nowLocked.locked.isNotEmpty, oldFree.locked.isEmpty, oldFree.anyOn), (true, true, false), reason: old);
    }
    expect(pairs, greaterThan(290));
  });

  testWidgets('환승역에 든 옛 자리에서 켠 방문은 연 자리에 남고, 어느 쪽에서 꺼도 다른 자리의 방문은 그대로다', skip: noPack != null, (tester) async {
    await tester.runAsync(loadAppFont);
    final network = rig.network;
    final app = await pumpStationApp(tester, rig, size: const Size(390, 760));
    final visited = find.text(AppLocale.ko.buildSync().station.visited);
    Future<List<VisitSummary>> live() async =>
        (await tester.runAsync(() => app.container.read(recordQueriesProvider).watchVisits(today: '2100-01-01').first))!;
    Future<void> open(String node) async {
      app.container.read(stationPanelProvider.notifier).open(StationTarget(node));
      await app.settle(12);
    }

    final commands = app.container.read(recordCommandsProvider);
    for (final old in inHubs(network)) {
      final now = nowOf(network, old)!;
      await open(old);
      expect(visited.hitTestable(), findsOneWidget, reason: '$old: 토글이 하나다');
      await tester.tap(visited);
      await app.settle(10);
      expect([for (final visit in await live()) (visit.node, visit.tone)], [(old, null)], reason: old);
      final marks = stationMarks(network, alighted: const [], visited: [for (final visit in await live()) visit.node], ridden: const []);
      expect((marks.stepped.contains(network.siteOf(old)), marks.stepped.contains(network.siteOf(now))), (true, false), reason: old);

      // 지금 역도 가 봤다. 옛 자리에서 끄면 옛 자리의 방문만 사라진다
      await tester.runAsync(() => commands.addVisitNow(node: now, label: now, deviceId: Future.value('d')));
      await app.settle(4);
      await tester.tap(visited);
      await app.settle(10);
      expect([for (final visit in await live()) visit.node], [now], reason: old);

      // 거꾸로 지금 역에서 끄면(갈래마다 토글이면 둘 다) 옛 자리의 방문이 남는다
      await tester.runAsync(() => commands.addVisitNow(node: old, label: old, deviceId: Future.value('d')));
      await open(now);
      final toggles = [find.text('JR'), find.text('JR 외'), visited].where((finder) => finder.hitTestable().evaluate().isNotEmpty).toList();
      await tester.tap(toggles.first.hitTestable().first);
      await app.settle(10);
      if (toggles.length > 1 && (await live()).length > 1) {
        await tester.tap(toggles[1].hitTestable().first);
        await app.settle(10);
      }
      expect([for (final visit in await live()) visit.node], [old], reason: now);
      await tester.runAsync(() async => commands.deleteVisits([for (final visit in await app.container.read(recordQueriesProvider).watchVisits(today: '2100-01-01').first) visit.visitId]));
      await app.settle(4);
    }
    await tester.pump(const Duration(seconds: 6));
    await app.close();
  });
}
