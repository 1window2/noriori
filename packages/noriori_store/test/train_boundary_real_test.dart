import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'support.dart';

/// 고른 애칭 열차와 운행 계통이 서지 않는 경계 (DESIGN §6.1). 앱에 실린 판의 모든 열차와 계통을 본다.
void main() {
  final master = File('../../apps/noriori/assets/pack/master.sqlite');
  final names = File('../../apps/noriori/assets/pack/names.sqlite');
  final skip = needsPack([master, names], '앱에 실을 판이 없다');

  late UserDb db;
  late Network network;
  late NamedTrains trains;

  setUpAll(() async {
    if (skip != null) return;
    db = UserDb(openDirect(File(':memory:')));
    await db.customStatement("ATTACH 'file:${master.absolute.path}?mode=ro&immutable=1' AS master");
    await db.customStatement("ATTACH 'file:${names.absolute.path}?mode=ro&immutable=1' AS names");
    network = Network(await NetworkReader(db).read());
    trains = NamedTrains.of(network);
  });

  tearDownAll(() async {
    if (skip == null) await db.close();
  });

  final today = DateSpan.parse('2026-12-21');

  test('모든 열차: 서지 않거나 승차·하차 전용인 경계에는 「내려서 환승함」 스위치가 없고, 서는 경계에는 있다', () {
    final wrong = <String>[];
    final passed = <String>{};
    var called = 0;
    for (final train in network.data.trains) {
      final edition = train.editions.last;
      if (!edition.stopsKnown || trains.editionOn(train, today).note.notRunning) continue;
      for (final path in edition.paths) {
        final (:from, :to) = trainEnds(path);
        for (final way in trains.resolve(train.id, from, to, date: today, path: path.index).ways) {
          final legs = way.journeyLegs(network, day: today);
          for (var i = 0; i + 1 < legs.length; i++) {
            final at = legs[i].to;
            // 되돌아 지나는 역(슈쿠라의 미야우치)은 이 경계에 닿는 부분에서 설 때만 서는 것이다
            bool halting(NetTrainPath path) => path.stops.any((stop) {
                  final part = path.parts[stop.part];
                  return network.sameStation(stop.node, at) && stop.use.boards && stop.use.alights && [part.from, part.to].any((end) => network.sameStation(end, at));
                });
            final halts = halting(path);
            // 같은 두 구간을 달리는 다른 경로가 서면 막지 않는다(뮤 스카이의 도코나메)
            if (!halts && edition.paths.any(halting)) continue;
            // 두 번 지나며 한 번만 서는 경계(마루마루노 하나시의 나가토시)는 어느 쪽인지에 따라 다르다
            if (path.parts.where((part) => part.to == at).length > 1) continue;
            final call = judgeBoundaryEarly(network, legs[i], legs[i + 1], day: today, train: train.id);
            final toggle = call?.toggle ?? true;
            if (!halts) {
              passed.add('${train.id} $at');
              if (toggle || call!.kind != BoundaryKind.passed) wrong.add('${train.id}: $at 통과 → ${call?.kind}');
            } else {
              called++;
              // 분기점과 한 방향 정차는 열차와 상관없이 통과다
              final alone = judgeBoundaryEarly(network, legs[i], legs[i + 1], day: today);
              if (!toggle && (alone?.toggle ?? true)) wrong.add('${train.id}: $at 정차 → ${call?.kind}');
            }
          }
        }
      }
    }
    expect(wrong, isEmpty);
    expect(passed.length, greaterThan(100));
    expect(called, greaterThan(100));
  }, skip: skip);

  test('모든 운행 계통: 서지 않는 접점에는 스위치가 없다', () {
    final wrong = <String>[];
    final passed = <String>{};
    final resolver = RouteResolver(network);
    for (final service in network.data.services) {
      final edition = service.editions.last;
      if (edition.stops == null || stateOfPeriod(today, edition.period) != PeriodState.yes) continue;
      for (var i = 0; i + 1 < edition.parts.length; i++) {
        final a = edition.parts[i], b = edition.parts[i + 1];
        if (a.to != b.from || edition.halts(a.to) || network.stationNodes(a.to).any(edition.halts)) continue;
        JourneyLeg leg(NetServicePart part) => JourneyLeg(
              lineId: network.routes[part.routeId]!.lineId,
              routeId: part.routeId,
              from: part.from,
              to: part.to,
              meters: resolver.record(part.routeId, part.from, part.to, date: today).meters ?? 0,
            );
        passed.add('${service.id} ${a.to}');
        final call = judgeBoundaryEarly(network, leg(a), leg(b), day: today, service: service.id);
        if (call?.toggle ?? true) wrong.add('${service.id}: ${a.to} → ${call?.kind}');
      }
    }
    expect(wrong, isEmpty);
    expect(passed, isNotEmpty);
  }, skip: skip);

  test('고르지 않은 열차와 다른 경로의 열차는 경계를 바꾸지 않는다', () {
    // 하루카는 신이마미야를 지나고, 텐노지에는 선다
    final legs = trains.resolve('nt_haruka', 'n_shin_osaka', 'n_kansai_airport', date: today).initial!.journeyLegs(network, day: today);
    BoundaryCall? at(String node, {String? train}) {
      final i = legs.indexWhere((leg) => leg.to == node);
      return judgeBoundaryEarly(network, legs[i], legs[i + 1], day: today, train: train);
    }

    expect(at('n_shin_imamiya', train: 'nt_haruka')!.kind, BoundaryKind.passed);
    expect(at('n_shin_imamiya')?.toggle ?? true, isTrue);
    expect(at('n_shin_imamiya', train: 'nt_nozomi')?.toggle ?? true, isTrue);
    expect(at('n_tennoji', train: 'nt_haruka')!.toggle, isTrue);
  }, skip: skip);

  group('실제 운행 기간', () {
    TrainDateNote on(String id, String day) => trains.editionOn(trains.train(id)!, DateSpan.parse(day)).note;

    test('마지막 호쿠토세이(2015-08-22 출발)는 다음 날 아침까지다', () {
      expect([for (final day in ['2015-08-22', '2015-08-23', '2015-08-24']) on('nt_hokutosei', day)],
          [TrainDateNote.none, TrainDateNote.none, TrainDateNote.afterEnd]);
    }, skip: skip);

    test('하루카(1994-09-04 첫 운행)는 그 전날과 1993년을 막고, 1994년은 막지 않는다', () {
      expect([for (final day in ['1993-XX-XX', '1994-09-03', '1994-09-04', '1994-XX-XX']) on('nt_haruka', day)],
          [TrainDateNote.beforeStart, TrainDateNote.beforeStart, TrainDateNote.none, TrainDateNote.maybe]);
    }, skip: skip);

    test('선더버드: 2020년은 가나자와, 지금은 쓰루가까지다. 2024년과 날짜 모름은 두 판을 모두 인정한다', () {
      List<TrainWay> ways(String to, String? day) => trains.resolve('nt_thunderbird', 'n_osaka', to, date: day == null ? null : DateSpan.parse(day)).ways;
      expect(ways('n_kanazawa', '2020-02-01'), isNotEmpty);
      expect(ways('n_kanazawa', '2026-12-01'), isEmpty);
      expect(ways('n_kanazawa', '2024-XX-XX'), isNotEmpty);
      expect(ways('n_tsuruga', '2024-XX-XX'), isNotEmpty);
    }, skip: skip);

    test('서는 역: 날짜를 모르면 모든 판의 합이고, 정차역을 모르는 판이 섞이면 확실하지 않다', () {
      // 오조라는 1970년에 하코다테에서 떠났고 지금은 삿포로에서 떠난다
      final old = trains.stopsOf('nt_ozora', date: DateSpan.parse('1970-07-01'))!;
      final present = trains.stopsOf('nt_ozora', date: today)!;
      final undated = trains.stopsOf('nt_ozora')!;
      final hakodate = network.groupOf('n_hakodate');
      expect((old.certain, old.groups.contains(hakodate)), (true, true));
      expect((present.certain, present.groups.contains(hakodate)), (true, false));
      expect(undated.groups.containsAll({...old.groups, ...present.groups}), isTrue);
      expect(undated.certain, isFalse);
      // 2020-03-14~2022-03-12의 선더버드는 정차역을 모르는 판이다. 시각표로 채운 판(2019-03-16~2020-03-14)은 안다
      expect(trains.stopsOf('nt_thunderbird', date: DateSpan.parse('2021-02-01')), isNull);
      expect(trains.stopsOf('nt_thunderbird', date: DateSpan.parse('2020-02-01'))!.certain, isTrue);
      expect(trains.stopsOf('nt_thunderbird', date: today)!.certain, isTrue);
    }, skip: skip);
  });

  test('다음 날 아침의 야간열차 기록은 열차를 지키고, 그 뒤로 고치면 뗀다', () {
    final way = trains.resolve('nt_hokutosei', 'n_ueno', 'n_sapporo', date: DateSpan.parse('2015-08-22')).initial!;
    Ride ride(String day) => Ride.draft(legs: way.legs, dateInput: day, namedTrainId: const NamedTrainId('nt_hokutosei'));
    expect(trains.settle(ride('2015-08-01'), ride('2015-08-23')).namedTrainId, isNotNull);
    expect(trains.settle(ride('2015-08-01'), ride('2015-08-24')).namedTrainId, isNull);
  }, skip: skip);
}
