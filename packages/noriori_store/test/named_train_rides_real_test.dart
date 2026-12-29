import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'support.dart';

/// 앱에 실린 판으로 본 여러 노선에 걸친 기록: 한 구간이 고장 나도 나머지는 산다 (DESIGN §2.8), 열차 이름표는 숫자를 바꾸지 않는다 (§2.13).
void main() {
  final master = File('../../apps/noriori/assets/pack/master.sqlite');
  final names = File('../../apps/noriori/assets/pack/names.sqlite');
  final skip = needsPack([master, names], '앱에 실을 판이 없다');
  const today = '2026-12-21';
  const day = '2026-12-01';

  late Network network;
  late RideInterpreter interpreter;
  late ExportNames exportNames;

  Future<UserDb> open() => attachPack((master: master.absolute.path, names: names.absolute.path));

  setUpAll(() async {
    if (skip != null) return;
    final db = await open();
    network = Network(await NetworkReader(db).read());
    exportNames = await PackReader(db).exportNames();
    interpreter = RideInterpreter(network);
    await db.close();
  });

  List<RideLeg> legsOf(String train, String from, String to) => NamedTrains.of(network)
      .resolve(train, from, to, date: DateSpan.parse(day), lineName: (id) => id, nodeName: (id) => id)
      .initial!
      .legs;

  Ride ride(List<RideLeg> legs, {String id = 'r', String? date = day, String? train}) => Ride(
        rideId: RideId(id),
        datasetVersion: 'v',
        createdAt: 1000,
        updatedAt: 1000,
        deviceId: 'd',
        dateInput: date,
        legs: legs,
        namedTrainId: train == null ? null : NamedTrainId(train),
      );

  /// 阪和線 구간의 끝을 이 판에 없는 역으로 바꾼 것.
  List<RideLeg> broken(List<RideLeg> legs) => [
        for (final leg in legs)
          if (leg.routeId.value == 'r_hanwa_line')
            RideLeg(
              seq: leg.seq,
              lineId: leg.lineId,
              routeId: leg.routeId,
              fromNode: leg.fromNode,
              toNode: const NodeId('n_nowhere'),
              lineLabel: leg.lineLabel,
              fromLabel: leg.fromLabel,
              toLabel: leg.toLabel,
            )
          else
            leg,
      ];

  List<(int, int, String?, String?)> hits(RideDerived derived, int input) => [
        for (final hit in derived.edges)
          if (derived.legs.firstWhere((leg) => leg.seq == hit.legSeq).input == input) (hit.edge, hit.unitOn, hit.range?.lo, hit.range?.hi),
      ];

  group('はるか의 구간 하나가 고장 나도', () {
    test('나머지 구간의 칸·거리·날짜가 그대로다', () {
      final legs = legsOf('nt_haruka', 'n_kyoto', 'n_kansai_airport');
      final whole = interpreter.ride(ride(legs, train: 'nt_haruka'));
      final hurt = interpreter.ride(ride(broken(legs), train: 'nt_haruka'));
      final at = legs.indexWhere((leg) => leg.routeId.value == 'r_hanwa_line');
      expect((whole.status, whole.legs.length, whole.km10), (ResolveStatus.ok, 6, 997));
      expect((hurt.status, hurt.date, hurt.awaitsAnswer), (ResolveStatus.partial, day, false));
      expect([for (final leg in hurt.legs) if (!leg.resolved) leg.input], [at]);
      for (var i = 0; i < legs.length; i++) {
        expect(hits(hurt, i), i == at ? isEmpty : hits(whole, i), reason: '구간 $i');
        expect(hurt.legOf(i)!.km10, i == at ? 0 : whole.legOf(i)!.km10, reason: '구간 $i');
      }
      expect(hurt.km10, closeTo(whole.km10! - whole.legOf(at)!.km10, 1));
      // 고장은 열차를 떼지 않고, 고치기도 잠그지 않는다
      expect(NamedTrains.of(network).keeps('nt_haruka', broken(legs), date: DateSpan.parse(day)), isNull);
      expect(interpreter.unridable(ride(broken(legs))), isFalse);
    }, skip: skip);

    test('목록·확인 필요·탄 칸·최근 노선이 산 구간만큼 센다', () async {
      final db = await open();
      addTearDown(db.close);
      final store = RecordStore(db, interpreter: interpreter, now: () => 1000);
      final legs = legsOf('nt_haruka', 'n_kyoto', 'n_kansai_airport');
      await store.apply(Change(before: const [], after: [ride(broken(legs), train: 'nt_haruka')]));
      final queries = RecordQueries(db);
      final row = (await PackReader(db).currentNames(await queries.watchRides().first)).single;
      expect((row.status, row.brokenLegs, row.demotedLegs), (ResolveStatus.partial, 1, 0));
      expect((row.namedTrainId?.value, row.namedTrainName), ('nt_haruka', '하루카'));
      expect((await queries.watchReview(today: today).first).rides, 1);
      final alive = {for (final hit in interpreter.ride(ride(broken(legs))).edges) hit.edge};
      expect(alive, isNotEmpty);
      expect(await queries.watchRiddenEdges(today: today).first, alive);
      expect(await queries.watchRecentLines(today: today).first, isNot(contains('l_hanwa_line')));
      expect((await queries.watchRiddenEdgeYears(today: today).first).values.toSet(), {2026});
    }, skip: skip);

    test('날짜가 한 구간에만 맞지 않으면 그 구간만 날짜 모름이다', () async {
      // 関西空港線은 1994-06-15에 열었다. 그 앞날로 적으면 그 구간만 그날 탈 수 없다
      const early = '1994-06-01';
      final legs = [
        for (final leg in legsOf('nt_haruka', 'n_kyoto', 'n_kansai_airport'))
          if (const {'r_hanwa_line', 'r_kansai_airport_line'}.contains(leg.routeId.value)) leg,
      ];
      final derived = interpreter.ride(ride(legs, date: early));
      expect((derived.status, derived.date), (ResolveStatus.ok, early));
      expect([for (final leg in derived.legs) leg.demoted], [false, true]);
      final alone = interpreter.ride(ride([legs.first], date: early));
      expect([for (final hit in derived.edges) if (hit.legSeq == 0) (hit.edge, hit.range)], [for (final hit in alone.edges) (hit.edge, hit.range)]);
      expect([for (final hit in derived.edges) if (hit.legSeq == 1) hit.range?.lo], everyElement(isNull));

      final db = await open();
      addTearDown(db.close);
      final store = RecordStore(db, interpreter: interpreter, now: () => 1000);
      await store.apply(Change(before: const [], after: [ride(legs, date: early)]));
      final queries = RecordQueries(db);
      final years = await queries.watchRiddenEdgeYears(today: today).first;
      expect(years.keys.toSet(), {for (final hit in derived.edges) if (hit.legSeq == 0) hit.edge});
      expect(years.values.toSet(), {1994});
      expect((await queries.watchRides().first).single.demotedLegs, 1);
    }, skip: skip);

    test('풀지 못한 구간이 섞여도 나머지 구간의 날짜가 맞지 않으면 그날 탈 수 없는 기록이다', () {
      final legs = [
        for (final leg in legsOf('nt_haruka', 'n_kyoto', 'n_kansai_airport'))
          if (const {'r_hanwa_line', 'r_kansai_airport_line'}.contains(leg.routeId.value)) leg,
      ];
      expect(interpreter.ride(ride(broken(legs), date: '1994-06-01')).status, ResolveStatus.partial);
      expect(interpreter.unridable(ride(broken(legs), date: '1994-06-01')), isTrue);
      expect(interpreter.unridable(ride(broken(legs))), isFalse);
    }, skip: skip);
  });

  test('열차 이름표를 넣고 빼도 칸·거리·완주율·배지·CSV·중복 열쇠가 똑같다', () async {
    final trips = [
      for (final (i, (train, from, to)) in const [
        ('nt_haruka', 'n_kyoto', 'n_kansai_airport'),
        ('nt_shirasagi', 'n_nagoya', 'n_tsuruga'),
        ('nt_meihan', 'n_osaka_namba_kintetsu', 'n_kintetsu_nagoya'),
        ('nt_special_rapid_west', 'n_kyoto', 'n_himeji'),
      ].indexed)
        (id: 'r$i', train: train, legs: legsOf(train, from, to)),
    ];
    Future<Map<String, String>> state({required bool named}) async {
      final db = await open();
      try {
        final store = RecordStore(db, interpreter: interpreter, now: () => 1000);
        final rides = [for (final trip in trips) ride(trip.legs, id: trip.id, train: named ? trip.train : null)];
        if (named) {
          // 이름표 없이 적은 뒤에 붙인다. 붙이고 떼는 것만으로 캐시가 달라지지 않아야 한다
          await store.apply(Change(before: const [], after: [for (final trip in trips) ride(trip.legs, id: trip.id)]));
          await store.apply(Change(before: await store.allRides(), after: rides));
        } else {
          await store.apply(Change(before: const [], after: rides));
        }
        final saved = await store.allRides()..sort((a, b) => a.id.compareTo(b.id));
        expect([for (final ride in saved) ride.namedTrainId?.value], [for (final trip in trips) named ? trip.train : null]);
        final out = <String, String>{};
        for (final table in ['ride_edge', 'ride_node', 'ride_cache', 'ride_leg_cache']) {
          final rows = [for (final row in await db.customSelect('SELECT * FROM $table').get()) '${row.data}']..sort();
          expect(rows, isNotEmpty);
          out[table] = rows.join('\n');
        }
        final queries = RecordQueries(db);
        out['km'] = '${await queries.watchTotalKm10(today: today).first}';
        for (final carryover in [true, false]) {
          final hits = await queries.watchUnitHits(carryover: carryover, today: today).first;
          for (final basis in const [BasisCurrent(), BasisAllTime(), BasisYear(2026)]) {
            final table = scoreTable(network, hits: hits, basis: basis, carryover: carryover, today: today);
            final lines = {for (final MapEntry(:key, :value) in table.byLine.entries) if (value.started) key: '${value.numMeters}/${value.denMeters} ${value.numUnits}/${value.denUnits}'};
            expect(lines, isNotEmpty);
            out['$carryover $basis'] = '$lines ${heldBadges(const {}, lines: table.byLine, operators: table.byOperator, prefs: const {})}';
          }
        }
        final exporter = CsvExporter(network, exportNames);
        out['compat'] = exporter.compat(saved);
        out['full'] = exporter.full(BackupContents(trips: const [], rides: saved, visits: const []));
        out['keys'] = '${[for (final ride in saved) rideKeyOf(ride, network)]}';
        return out;
      } finally {
        await db.close();
      }
    }

    final without = await state(named: false);
    final with_ = await state(named: true);
    for (final key in without.keys) {
      expect(with_[key], without[key], reason: key);
    }
  }, skip: skip);

  // 苗穂는 2018-11-17에 옮겼고 두 자리가 같은 본선(白石–苗穂–札幌)에 나란히 있다. 옛 열차의 千歳線–函館本線 경계를 새 자리로 적으면
  // 선로는 이어져 보여도 苗穂에서 타거나 내릴 수 없고, 옛 자리와 새 자리 사이의 칸을 타지 않은 것이 된다
  group('옛 자리의 나에보를 지나는 おおぞら·北斗', () {
    const old = 'n_naebo_old', now = 'n_naebo';
    // 1966-12-01은 정차역을 모르는 판이라 그날 서던 역이면 다 타고 내린다. 1970-07-01은 아는 판이고 苗穂에는 서지 않는다
    const unknown = '1966-12-01', known = '1970-07-01';

    List<RideLeg> legs(String train, String from, String to, String day) => NamedTrains.of(network)
        .resolve(train, from, to, date: DateSpan.parse(day), lineName: (id) => id, nodeName: (id) => id)
        .ways
        .first
        .legs;

    test('판마다 그때의 자리를 지난다', () {
      final wrong = <String>[];
      var seen = 0;
      for (final train in network.data.trains) {
        for (final (k, edition) in train.editions.indexed) {
          final before = edition.period.toHi.compareTo('2018-11-17') <= 0;
          for (final path in edition.paths) {
            for (final part in path.parts) {
              for (final end in [part.from, part.to]) {
                if (end != old && end != now) continue;
                seen++;
                if ((end == old) != before) wrong.add('${train.id}#$k $end');
              }
            }
          }
        }
      }
      expect(wrong, isEmpty);
      expect(seen, greaterThan(50));
    }, skip: skip);

    test('타고 내린다', () {
      for (final (from, to) in const [('n_hakodate', old), (old, 'n_hakodate')]) {
        final ridden = legs('nt_suzuran', from, to, unknown);
        final derived = interpreter.ride(ride(ridden, date: unknown, train: 'nt_suzuran'));
        expect((ridden.first.fromNode.value, ridden.last.toNode.value), (from, to));
        expect((derived.status, derived.date), (ResolveStatus.ok, unknown), reason: '$from→$to');
        expect(NamedTrains.of(network).keeps('nt_suzuran', ridden, date: DateSpan.parse(unknown)), isNull, reason: '$from→$to');
      }
      // 札幌까지는 苗穂까지에 한 역을 더한 것이다
      double km(String to) => interpreter.ride(ride(legs('nt_suzuran', 'n_hakodate', to, unknown), date: unknown)).km10! / 10;
      expect(km('n_sapporo') - km(old), closeTo(2.2, 0.2));
    }, skip: skip);

    test('기록을 나눈다: 노선이 바뀌는 자리이고, 서지 않던 때에 내린 것으로 나누면 열차가 떨어진다', () {
      CutOutcome cut(Ride target, int at, {required bool alight}) {
        var next = 0;
        return splitRide(target, network, cutAt: {at}, alightAtCuts: alight, nameOf: (id) => id, newId: () => 'new-${next++}', now: 2000);
      }

      for (final (train, day, stops) in const [('nt_suzuran', unknown, true), ('nt_ozora', known, false), ('nt_hokuto', known, false)]) {
        final whole = ride(legs(train, 'n_hakodate', 'n_sapporo', day), date: day, train: train);
        final at = splittableStops(whole, network).stops.where((stop) => network.sameStation(stop.node, old)).toList();
        expect([for (final stop in at) (stop.node, stop.canCut, stop.isLineBoundary, stop.passes)], [(old, true, true, !stops)], reason: '$train $day');
        for (final alight in [true, false]) {
          final done = cut(whole, at.single.index, alight: alight) as CutDone;
          final pieces = [...done.after]..sort((a, b) => a.id.compareTo(b.id));
          expect(pieces, hasLength(2));
          final ends = {for (final piece in pieces) ...[piece.legs.first.fromNode.value, piece.legs.last.toNode.value]};
          expect(ends, {'n_hakodate', old, 'n_sapporo'}, reason: '$train $day $alight');
          expect([for (final piece in pieces) interpreter.ride(piece).status], everyElement(ResolveStatus.ok));
          expect(pieces.fold(0, (sum, piece) => sum + interpreter.ride(piece).km10!), closeTo(interpreter.ride(whole).km10!, 1));
          final kept = [for (final piece in pieces) piece.namedTrainId?.value];
          expect(kept, stops || !alight ? [train, train] : everyElement(isNull), reason: '$train $day $alight');
        }
      }
    }, skip: skip);
  });
}
