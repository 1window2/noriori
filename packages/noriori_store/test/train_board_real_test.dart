import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'support.dart';

/// 열차로 기록 화면의 역 목록과 한 번에 기록의 열차 찾기를 앱에 실린 판으로 본다 (DESIGN §2.13·§6.1).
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

  DateSpan day() => DateSpan.parse(network.data.asOf!);
  NetTrainEdition edition(String id) => trains.train(id)!.editions.last;
  List<TrainBranch> branches(String id) => trainBranches(trains, edition(id), date: day());

  test('모든 열차의 갈래: 경로가 빠짐없이 한 갈래에만 들고, 역은 한 번씩이며 이웃한 줄의 차례가 경로와 같다', () {
    for (final train in network.data.trains) {
      for (final edition in train.editions) {
        final last = edition.period.ended ? DateSpan.parse(dayBefore(edition.period.toLo)) : day();
        final all = trainBranches(trains, edition, date: last);
        final seen = [for (final branch in all) ...branch.indexes];
        expect(seen.toSet().length, seen.length, reason: train.id);
        final laid = {
          for (final path in edition.paths)
            if ((trains.trackOf(edition, path, date: last)?.halts.length ?? 0) > 1) path.index,
        };
        expect(seen.toSet(), laid, reason: train.id);
        for (final branch in all) {
          for (final path in branch.paths) {
            final halts = trains.trackOf(edition, path, date: last)!.halts;
            final rows = [for (final halt in halts) branch.rowOf(halt.node)];
            expect(rows, isNot(contains(null)), reason: '${train.id} ${path.index}');
          }
        }
      }
    }
  }, skip: skip);

  test('끝이 갈라지는 열차는 갈래가 여럿이고, 선로만 갈리는 열차는 하나다', () {
    expect(branches('nt_odoriko').length, greaterThan(1));
    expect(branches('nt_haruka'), hasLength(1));
    expect(branches('nt_shirasagi'), hasLength(1));
  }, skip: skip);

  test('경로의 구간을 통째로 달리는 열차만 고르고, 두 구간에 걸친 열차는 한 묶음이다', () {
    final legs = [
      ...trains.resolve('nt_nozomi', 'n_tokyo', 'n_shin_osaka', date: day()).initial!.legs,
      ...trains.resolve('nt_haruka', 'n_shin_osaka', 'n_kansai_airport', date: day()).initial!.legs,
    ];
    final journey = storedJourney(network, legs, date: network.data.asOf);
    final runs = trainRuns(trains, journey);
    expect(runs, contains((trainId: 'nt_nozomi', from: 0, to: 0)));
    expect(runs, contains((trainId: 'nt_haruka', from: 1, to: legs.length - 1)));
    // 정차역을 모르는 열차는 없다
    for (final run in runs) {
      expect(trains.stopGroups(run.trainId, date: day()), isNotNull, reason: run.trainId);
    }
  }, skip: skip);

  test('노조미가 서는 역만 센다', () {
    final leg = trains.resolve('nt_nozomi', 'n_tokyo', 'n_shin_osaka', date: day()).initial!.legs;
    final journey = storedJourney(network, leg, date: network.data.asOf);
    final mark = legMarks(network, journey, const []).single;
    final all = legStops(network, journey, 0, mark);
    final fast = legStops(network, journey, 0, mark, halts: trains.stopGroups('nt_nozomi', date: day()));
    expect(fast.intermediates, ['n_shinagawa', 'n_shin_yokohama', 'n_nagoya', 'n_kyoto']);
    expect(fast.stopCount, 5);
    expect(all.stopCount, greaterThan(fast.stopCount));
  }, skip: skip);

  test('날짜를 모르는 기록의 서는 역은 저장하기 전과 같다. 없어진 역이 끼지 않고, 폐선은 다니던 마지막 날의 역이다', () {
    final today = network.data.asOf!;
    int count(Journey journey, {DateSpan? on}) {
      final marks = legMarks(network, journey, const []);
      return [for (var i = 0; i < journey.legs.length; i++) legStops(network, journey, i, marks[i], on: on).stopCount].fold(0, (sum, n) => sum + n);
    }

    (int, int, int) both(String from, String to) {
      final found = planJourney(network, from, to, today: today) as Journey;
      final legs = [
        for (final (seq, leg) in found.legs.indexed)
          RideLeg(
              seq: seq, lineId: LineId(leg.lineId), routeId: RouteId(leg.routeId), fromNode: NodeId(leg.from), toNode: NodeId(leg.to), direction: leg.direction, lineLabel: '', fromLabel: '', toLabel: ''),
      ];
      final stored = storedJourney(network, legs);
      expect(stored.day, isNull);
      return (count(found), count(stored, on: stopDay(network, stored, today: today)), count(stored));
    }

    final soya = both('n_asahikawa', 'n_wakkanai');
    expect(soya.$2, soya.$1);
    expect(soya.$3, greaterThan(soya.$1), reason: '모든 날의 역을 세면 없어진 역이 낀다');
    final sanko = both('n_gotsu', 'n_miyoshi');
    expect(sanko.$2, sanko.$1);
    expect(sanko.$1, greaterThan(1));
    // 노선을 고르게 골라 두 끝 사이를 본다
    var seen = 0;
    for (final (i, route) in network.routes.keys.indexed) {
      if (i % 12 != 0) continue;
      final ends = [for (final stop in network.stops(route)) if (stop.isStop && network.isShown(stop.node)) stop.node];
      if (ends.length < 3 || network.sameStation(ends.first, ends.last)) continue;
      if (planJourney(network, ends.first, ends.last, today: today) is! Journey) continue;
      final (before, after, _) = both(ends.first, ends.last);
      expect(after, before, reason: route);
      seen++;
    }
    expect(seen, greaterThan(50));
  }, skip: skip);

  test('애칭 열차가 지나는 역은 줄에만 끼우고 역 수와 서는 역은 그대로다. 두 방향의 역이 같다', () {
    for (final (train, from, to) in const [('nt_nozomi', 'n_tokyo', 'n_shin_osaka'), ('nt_haruka', 'n_kyoto', 'n_kansai_airport'), ('nt_hamakaze', 'n_osaka', 'n_himeji')]) {
      Set<String> rows(String a, String b) {
        final journey = storedJourney(network, trains.resolve(train, a, b, date: day()).initial!.legs, date: network.data.asOf);
        final marks = legMarks(network, journey, const []);
        final halts = trains.stopGroups(train, date: day());
        final skipped = <String>{};
        for (var i = 0; i < journey.legs.length; i++) {
          final plain = legStops(network, journey, i, marks[i], halts: halts);
          final passed = legStops(network, journey, i, marks[i], halts: halts, passes: true);
          expect((passed.stopCount, passed.intermediates.join()), (plain.stopCount, plain.intermediates.join()), reason: train);
          expect([for (final row in passed.rows) if (!row.skipped) row.node], plain.intermediates, reason: train);
          expect(plain.skipped, 0);
          for (final row in passed.rows) {
            expect(halts!.contains(network.groupOf(row.node)), !row.skipped, reason: '$train ${row.node}');
            expect(network.stopsOn(journey.legs[i].routeId, row.node, day()), isTrue, reason: '$train ${row.node}');
            if (row.skipped) skipped.add(network.groupOf(row.node));
          }
        }
        return skipped;
      }

      final down = rows(from, to);
      expect(down, isNotEmpty, reason: train);
      expect(rows(to, from), down, reason: train);
    }
  }, skip: skip);

  test('名阪特急은 中川短絡線에서 두 노선을 0.6 km씩 남기고, 역에 서는 열차는 남기지 않는다', () {
    final meihan = trains.resolve('nt_meihan', 'n_osaka_namba_kintetsu', 'n_kintetsu_nagoya', date: day()).initial!;
    final missed = missedAtShortcuts(network, meihan.legs, day());
    expect([for (final item in missed) (item.lineId, item.meters)], [('l_osaka_line', 600), ('l_nagoya_line', 600)]);
    final haruka = trains.resolve('nt_haruka', 'n_kyoto', 'n_kansai_airport', date: day()).initial!;
    expect(missedAtShortcuts(network, haruka.legs, day()), isEmpty);
  }, skip: skip);

  test('운영사는 달리는 칸의 회사만이다', () {
    expect(trains.operatorsOf(edition('nt_haruka'), date: day()), ['o_jr_west']);
  }, skip: skip);
}
