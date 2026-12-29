import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/features/record/controller/record_session_controller.dart';
import 'package:noriori/features/record/controller/service_session_controller.dart';
import 'package:noriori_core/noriori_core.dart';

import 'real_pack_rig.dart';

/// 순환 노선과 고리 계통의 기록 화면: 고리 밖 줄기역, 「+N역」, 같은 역이 두 번 나오는 자리 (DESIGN §8).
void main() {
  late RealPack rig;
  late ProviderContainer container;
  setUpAll(() async {
    if (noPack == null) rig = await RealPack.open();
  });
  setUp(() {
    if (noPack == null) container = rig.container();
  });
  tearDown(() {
    if (noPack == null) container.dispose();
  });
  tearDownAll(() async {
    if (noPack == null) await rig.close();
  });

  group('노선', () {
    RecordSessionController session() => container.read(recordSessionProvider.notifier);
    RecordSessionState state() => container.read(recordSessionProvider);
    SelectorRow row(String node) => state().rows.firstWhere((row) => row.node == node && row.selectable);

    test('大江戸線의 고리 밖 줄기역을 다시 누르면 한 바퀴를 묻지 않고, 고리의 역이면 묻는다', () async {
      final route = rig.network.routes['r_oedo_line']!;
      await session().open(lineId: route.lineId, routeId: route.id);
      final ring = RouteResolver(rig.network).ringNodes(route.id);
      expect(ring, isNot(contains('n_hikarigaoka')));
      session().tap(row('n_hikarigaoka'));
      expect(session().asksLap(row('n_hikarigaoka')), isFalse);
      session().tap(row('n_hikarigaoka'));
      expect(state().from, isNull, reason: '해제한다');
      final inside = state().rows.firstWhere((row) => row.selectable && ring.contains(row.node));
      session().tap(inside);
      expect(session().asksLap(inside), isTrue);
    });

    test('순환 노선 전부: 「+N역」은 그 역을 누르면 처음에 도는 쪽의 역 수다', () async {
      var compared = 0;
      for (final route in rig.network.routes.values.where((route) => route.closed && route.role == 'main').take(6)) {
        await session().open(lineId: route.lineId, routeId: route.id);
        final open = [for (final row in state().rows) if (row.selectable) row];
        if (open.length < 6) continue;
        for (final to in [open[1], open[open.length ~/ 2], open.last]) {
          session().clearPicks();
          session().tap(open.first);
          final told = state().stopsAway(to);
          session().tap(to);
          if (state().preview?.saved != true || to.node == open.first.node) continue;
          final nodes = {for (final row in open) row.node};
          expect(told, state().preview!.nodes.skip(1).where(nodes.contains).length, reason: '${route.id} ${open.first.node} → ${to.node}');
          compared++;
        }
      }
      expect(compared, greaterThan(5));
    });
  }, skip: noPack);

  group('계통', () {
    ServiceSessionController session() => container.read(serviceSessionProvider.notifier);
    ServiceSessionState state() => container.read(serviceSessionProvider);

    test('伊予鉄 1号線: 두 번 나오는 南堀端는 자리마다 다른 역이고, 지난 자리만 칠한다', () async {
      await session().open('s_iyotetsu_1');
      final both = [for (final stop in state().stops) if (stop.node == 'n_minamihoribata') stop];
      expect(both, hasLength(2));
      final rows = state().stops;
      int at(ServiceStop stop) => rows.indexWhere((row) => row.index == stop.index);
      final before = rows[at(both.last) - 1];
      session().tap(before);
      session().tap(both.last);
      expect(state().isLap, isFalse);
      expect(state().path, hasLength(2));
      expect(state().covers(at(before)), isTrue);
      expect((state().passes(at(both.last)), state().passes(at(both.first))), (true, false));
      expect([for (var i = 0; i < rows.length; i++) if (state().covers(i)) i], [at(before)]);
    });

    test('고리 계통의 「+N역」은 고르면 처음에 도는 쪽의 역 수다', () async {
      var compared = 0;
      for (final id in ['s_iyotetsu_1', 's_iyotetsu_2']) {
        await session().open(id);
        final open = [for (final stop in state().stops) if (state().open.contains(stop.node)) stop];
        for (final to in [open[2], open[open.length ~/ 2], open[open.length - 3]]) {
          session().clear();
          session().tap(open[1]);
          if (to.index == state().from!.index) continue;
          final told = state().stopsAway(to);
          session().tap(to);
          expect(state().to, isNotNull);
          expect(told, state().path.skip(1).where((stop) => stop.halts && state().open.contains(stop.node)).length, reason: '$id ${to.node}');
          compared++;
        }
      }
      expect(compared, greaterThan(3));
    });
  }, skip: noPack);
}
