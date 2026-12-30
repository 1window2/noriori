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

    test('고리가 이어지기 전의 날에는 한 바퀴를 묻지 않고 해제한다', () async {
      // 大江戸線은 2000-12-12에 고리가 이어졌다. 그 앞에는 光が丘–国立競技場만 다녔다
      final route = rig.network.routes['r_oedo_line']!;
      await session().open(lineId: route.lineId, routeId: route.id);
      final ring = RouteResolver(rig.network).ringNodes(route.id);
      SelectorRow inside() => state().rows.firstWhere((row) => row.selectable && ring.contains(row.node));
      for (final (day, asks) in [('2000-12-12', true), ('2000-06-01', false), (null, true)]) {
        session().clearPicks();
        expect(await session().setDate(day), isFalse, reason: '$day');
        session().tap(inside());
        expect(session().asksLap(inside()), asks, reason: '$day');
        session().tap(inside());
        expect(state().from, isNull, reason: '다시 누르면 해제한다');
      }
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

    test('적힌 쪽으로만 도는 伊予鉄 1·2号線은 그 방향의 거리만 보이고, 고를 방향이 없다', () async {
      for (final (id, meters) in [('s_iyotetsu_1', 6000), ('s_iyotetsu_2', 1300)]) {
        await session().open(id);
        // 방향을 적지 않은 팩이면 볼 것이 없다
        if (!state().edition!.isForward) return markTestSkipped('$id: 두 방향');
        final stops = state().stops;
        session().tap(stops.firstWhere((stop) => stop.node == 'n_jr_matsuyama_ekimae'));
        // 두 끝이 같은 역(松山市駅)이다
        session().tap(stops.last);
        expect(state().ways, isNull, reason: '$id: 방향 단추가 없다');
        expect(state().meters, meters, reason: id);
      }
    });

    test('한 바퀴를 고른 채 고리가 이어지기 전의 날로는 바꾸지 않는다', () async {
      for (final id in ['s_meijo_loop', 's_sapporo_streetcar']) {
        await session().open(id);
        final before = rig.network.data.services.firstWhere((service) => service.id == id).editions.first;
        // 두 판에 모두 있는 역
        final old = {for (final stop in ServiceSplitter(rig.network).halts(state().service!, null, edition: before)) stop.node};
        final start = state().stops.firstWhere((stop) => old.contains(stop.node) && state().open.contains(stop.node));
        session().tap(start);
        expect(session().asksLap(start), isTrue, reason: id);
        session().pickLap();
        final legs = state().legs, day = state().dateInput, names = session().renamed;
        expect(legs, isNotNull);
        expect(session().setDate('2000-01-01'), isTrue, reason: '$id: 그날은 한 바퀴를 돌 수 없다');
        expect((state().dateInput, state().isLap, identical(state().legs, legs)), (day, true, true), reason: id);
        await names;
        await session().renamed;
        expect(state().dateInput, day);
        session().clear();
        expect(session().setDate('2000-01-01'), isFalse, reason: '고른 구간이 없으면 바꾼다');
        await session().renamed;
      }
    });

    test('伊予鉄 6号線: 선로 연결 너머의 역을 고르면 서지 않는 역에서 내린 것으로 적지 않고, 다시 열면 고른 역이다', () async {
      const day = '2026-11-21', far = 'n_honmachi_1_chome';
      ServiceStop at(String node) => state().stops.firstWhere((stop) => stop.node == node);
      final splitter = ServiceSplitter(rig.network);
      for (final near in ['n_matsuyama_city_iyotetsu_hanazono', 'n_minamihoribata']) {
        for (final (from, to) in [(near, far), (far, near)]) {
          await session().open('s_iyotetsu_6');
          session().setDate(day);
          session()
            ..tap(at(from))
            ..tap(at(to));
          final draft = await session().draft() as DraftReady;
          expect((draft.fromAlighted, draft.toAlighted), (from == near, to == near), reason: '$from→$to');
          final ends = {draft.legs.first.fromNode.value, draft.legs.last.toNode.value};
          expect(ends, isNot(contains(far)));
          final ride = splitter.ride(state().service!, draft.legs,
              id: const RideId('x'),
              dateInput: day,
              datasetVersion: 'v',
              deviceId: 'd',
              now: 1,
              fromAlighted: draft.fromAlighted,
              toAlighted: draft.toAlighted)!;
          final alighted = {for (final hit in RideInterpreter(rig.network).ride(ride).nodes) if (hit.role != NodeRole.passed) hit.node.value};
          expect(alighted, {near}, reason: '서지 않는 역은 방문이 아니다');
          final saved = await session().save() as ServiceSaved;
          expect((saved.ticket.fromName, saved.ticket.toName), (state().nameOf(from), state().nameOf(to)));
          expect(await session().openForEdit('s_iyotetsu_6', ServiceEditSeed(legs: draft.legs, dateInput: day)), isTrue);
          expect((state().from?.node, state().to?.node), (from, to), reason: '다시 열기');
        }
      }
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
