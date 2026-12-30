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

  test('모든 열차의 갈래: 경로가 빠짐없이 한 갈래에만 들고, 줄의 차례와 줄 사이의 칸이 경로와 같으며 역은 경로가 다시 지날 때만 되풀이된다', () {
    /// 칸 [edges]가 [from]에서 끊기지 않고 이어져 닿는 역. 끊기면 null이다.
    String? walk(String from, List<String> edges) {
      String? at = network.groupOf(from);
      for (final id in edges) {
        final edge = network.edges[id]!;
        final (a, b) = (network.groupOf(edge.from), network.groupOf(edge.to));
        at = at == a ? b : at == b ? a : null;
        if (at == null) return null;
      }
      return at;
    }

    final repeated = <String>{};
    for (final train in network.data.trains) {
      for (final (i, edition) in train.editions.indexed) {
        final name = '${train.id}#$i';
        final last = edition.period.ended ? DateSpan.parse(dayBefore(edition.period.toLo)) : day();
        final all = trainBranches(trains, edition, date: last);
        final seen = [for (final branch in all) for (final path in branch.paths) path.index];
        expect(seen.toSet().length, seen.length, reason: name);
        final laid = {
          for (final path in edition.paths)
            if ((trains.trackOf(edition, path, date: last)?.halts.length ?? 0) > 1) path.index,
        };
        expect(seen.toSet(), laid, reason: name);
        for (final branch in all) {
          // 역마다 한 경로가 서는 횟수의 최댓값. 목록에 그보다 많이 나오면 합치며 되풀이한 것이다
          final most = <String, int>{};
          for (final path in branch.paths) {
            final halts = trains.trackOf(edition, path, date: last)!.halts;
            final rows = branch.rowsOf(path);
            expect([for (final row in rows) network.groupOf(branch.rows[row].node)], [for (final halt in halts) network.groupOf(halt.node)], reason: '$name ${path.index}');
            final steps = {for (var k = 1; k < rows.length; k++) (rows[k] - rows[k - 1]).sign};
            expect(steps, hasLength(1), reason: '$name ${path.index}: 줄이 한 방향으로만 간다');
            expect(steps, isNot(contains(0)), reason: '$name ${path.index}');
            for (var k = 1; k < rows.length; k++) {
              final cells = branch.between(rows[k - 1], rows[k]);
              expect(cells, isNotEmpty, reason: '$name ${path.index} ${halts[k].node}');
              final (a, b) = (network.groupOf(halts[k - 1].node), network.groupOf(halts[k].node));
              expect(walk(a, cells) == b || walk(b, cells) == a, isTrue, reason: '$name ${path.index} ${halts[k - 1].node}→${halts[k].node}');
            }
            final visits = <String, int>{};
            for (final halt in halts) {
              visits.update(network.groupOf(halt.node), (n) => n + 1, ifAbsent: () => 1);
            }
            visits.forEach((node, n) => most[node] = n > (most[node] ?? 0) ? n : most[node]!);
          }
          final count = <String, int>{};
          for (final row in branch.rows) {
            count.update(network.groupOf(row.node), (n) => n + 1, ifAbsent: () => 1);
          }
          expect(count, most, reason: name);
          if (count.values.any((n) => n > 1)) repeated.add(train.id);
        }
      }
    }
    expect(repeated, {'nt_ozora', 'nt_sonic', 'nt_nichirin'}, reason: '스위치백으로 같은 역에 다시 서는 열차');
  }, skip: skip);

  group('같은 역에 두 번 서는 열차: 札幌에 들르는 1982년의 おおぞら', () {
    // 函館 … 苫小牧 7 – 千歳空港 8 – 札幌 9 – 千歳空港 10 – 追分 11 … 釧路 18. 札幌에 들르지 않는 경로도 한 목록에 있다
    final date = DateSpan.parse('1982-06-01');
    late TrainBranch branch;
    TrainWay way(int from, int to) =>
        trains.resolve('nt_ozora', branch.rows[from].node, branch.rows[to].node, date: date, among: branch.among).initial!;
    ({(int, int) at, Set<int> stops, Set<int> rails}) picked(int from, int to) {
      final on = way(from, to);
      final at = branch.placed(on, from, to);
      return (at: (at.from, at.to), stops: branch.stopsOn(on, at.from, at.to), rails: branch.ridden(on, at.from, at.to));
    }

    Set<int> span(int a, int b) => {for (var k = a; k <= b; k++) k};

    setUp(() {
      if (skip != null) return;
      final train = trains.train('nt_ozora')!;
      branch = trainBranches(trains, train.editions[trains.editionOn(train, date).index], date: date).single;
    });

    test('갔다 온 역은 두 줄이고 나머지는 한 줄이다', () {
      expect([for (final (i, row) in branch.rows.indexed) if (row.node == 'n_minami_chitose') i], [8, 10]);
      expect((branch.rows[7].node, branch.rows[9].node, branch.rows[11].node), ('n_tomakomai', 'n_sapporo', 'n_oiwake_muroran_main'));
      expect(branch.rows, hasLength(19));
    }, skip: skip);

    test('두 줄 사이의 칸은 고른 쪽의 것이다', () {
      final there = branch.between(8, 9), back = branch.between(9, 10);
      expect(there, back.reversed);
      expect(branch.between(8, 10), [...there, ...back], reason: '갔다 온 칸을 모두 센다');
      expect(branch.between(7, 8).toSet().intersection(there.toSet()), isEmpty);
    }, skip: skip);

    test('어느 줄을 눌러도 그 길이 실제로 달린 줄만 고르고 칠한다', () {
      void check(int from, int to, (int, int) at, {Set<int>? stops, required Set<int> rails}) {
        final found = picked(from, to);
        expect(found.at, at, reason: '$from→$to');
        expect(found.stops, stops ?? span(at.$1, at.$2), reason: '$from→$to');
        expect(found.rails, rails, reason: '$from→$to');
      }

      // 札幌까지는 고른 쪽 그대로다
      check(8, 9, (8, 9), rails: {8});
      check(10, 9, (10, 9), stops: {9, 10}, rails: {9});
      check(7, 9, (7, 9), rails: {7, 8});
      check(9, 11, (9, 11), rails: {9, 10});
      // 千歳空港에서 釧路로는 札幌에 들르지 않으니 위의 줄을 눌러도 아래의 줄에서 떠난다
      check(8, 18, (10, 18), rails: span(10, 17));
      check(10, 18, (10, 18), rails: span(10, 17));
      // 끝에서 끝까지는 두 줄 모두 지난다. 大沼公園에는 이 경로가 서지 않는다
      check(0, 18, (0, 18), stops: span(0, 18).difference({1}), rails: span(0, 17));
    }, skip: skip);
  });

  test('모든 열차·판·갈래: 역 목록의 거리는 맨 위에서 0이고 아래로 갈수록 줄지 않는다', () {
    var seen = 0;
    for (final train in network.data.trains) {
      for (final (i, edition) in train.editions.indexed) {
        final last = edition.period.ended ? dayBefore(edition.period.toLo) : network.data.asOf!;
        for (final date in {if (!edition.period.startUnknown) edition.period.fromHi, last}) {
          for (final branch in trainBranches(trains, edition, date: DateSpan.parse(date))) {
            final meters = [for (final row in branch.rows) ?row.meters];
            expect(branch.rows.first.meters, anyOf(isNull, 0), reason: '${train.id}#$i $date');
            for (var k = 1; k < meters.length; k++) {
              expect(meters[k], greaterThanOrEqualTo(meters[k - 1]), reason: '${train.id}#$i $date ${branch.rows.first.node}');
            }
            seen++;
          }
        }
      }
    }
    expect(seen, greaterThan(2000));
  }, skip: skip);

  test('다른 역에서 떠나 도중에 만나는 경로도 한 기준에서 잰다: 大阪에서 떠나는 しなの', () {
    final train = trains.train('nt_shinano')!;
    final date = DateSpan.parse('1990-01-01');
    final branch = trainBranches(trains, train.editions[trains.editionOn(train, date).index], date: date).firstWhere((branch) => branch.rowOf('n_osaka') != null);
    int? km(String node) => branch.rows[branch.rowOf(node)!].meters;
    expect((km('n_osaka'), km('n_nagoya')), (0, 190400));
    final way = trains.resolve('nt_shinano', 'n_osaka', 'n_nagano', date: date).initial!;
    expect(km('n_nagano'), way.meters);
  }, skip: skip);

  test('노선마다의 거리: 줄 수가 달린 노선의 수이고, 합이 전체 거리이며 지선은 그 노선 안에 든다', () {
    var folded = 0;
    for (final train in network.data.trains) {
      for (final (i, edition) in train.editions.indexed) {
        final date = edition.period.ended ? dayBefore(edition.period.toLo) : network.data.asOf!;
        final span = DateSpan.parse(date);
        for (final branch in trainBranches(trains, edition, date: span)) {
          final whole = branch.whole;
          if (whole == null) continue;
          final way = trains.resolve(train.id, branch.rows[whole.from].node, branch.rows[whole.to].node, date: span, among: branch.among).initial;
          if (way == null) continue;
          final journey = storedJourney(network, way.legs, date: date, seams: false);
          final shares = lineShares(network, journey);
          final reason = '${train.id}#$i';
          expect([for (final share in shares) share.lineId], {for (final leg in journey.legs) leg.lineId}.toList(), reason: reason);
          expect(shares.fold(0, (sum, share) => sum + share.meters), journey.legs.fold(0, (sum, leg) => sum + leg.meters), reason: reason);
          for (final share in shares) {
            expect(share.branches.fold(0, (sum, branch) => sum + branch.meters), lessThanOrEqualTo(share.meters), reason: reason);
          }
          if (journey.legs.length > shares.length) folded++;
        }
      }
    }
    expect(folded, greaterThan(50));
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
      expect(trains.stopsOf(run.trainId, date: day())?.groups, isNotNull, reason: run.trainId);
    }
  }, skip: skip);

  test('방향을 바꿔 같은 칸을 두 번 지나는 열차도 찾는다: 2015-03-14 北斗星 上野–札幌', () {
    const on = '2015-03-14';
    final way = trains.resolve('nt_hokutosei', 'n_ueno', 'n_sapporo', date: DateSpan.parse(on)).initial!;
    expect(way.edges.toSet().length, lessThan(way.edges.length), reason: '函館에서 되돌아간다');
    expect(way.covers(way.edges.toSet()), isTrue);
    expect(way.covers({...way.edges.skip(1)}..remove(way.edges.first)), isFalse);
    final journey = storedJourney(network, way.legs, date: on);
    expect(trainRuns(trains, journey), contains((trainId: 'nt_hokutosei', from: 0, to: way.legs.length - 1)));
  }, skip: skip);

  test('노조미가 서는 역만 센다', () {
    final leg = trains.resolve('nt_nozomi', 'n_tokyo', 'n_shin_osaka', date: day()).initial!.legs;
    final journey = storedJourney(network, leg, date: network.data.asOf);
    final mark = legMarks(network, journey, const []).single;
    final all = legStops(network, journey, 0, mark);
    final fast = legStops(network, journey, 0, mark, halts: trains.stopsOf('nt_nozomi', date: day())?.groups);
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
        final halts = trains.stopsOf(train, date: day())?.groups;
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

  test('서는 역은 탄 갈래의 것만이다. 다른 갈래가 서는 역을 세지 않는다', () {
    // 열차, 두 끝, 그 갈래가 서는 역의 수(두 끝 포함)
    for (final (id, from, to, count) in const [('nt_hida', 'n_osaka', 'n_takayama', 10), ('nt_odoriko', 'n_tokyo', 'n_izukyu_shimoda', null)]) {
      final answer = trains.resolve(id, from, to, date: day());
      final way = answer.initial!;
      final own = {for (final stop in way.paths.first.stops) network.groupOf(stop.node)};
      final found = trains.stopsOf(id, date: day(), legs: way.legs)!.groups;
      expect(found.length, lessThan(trains.stopsOf(id, date: day())!.groups.length), reason: id);
      expect(found.containsAll(own), isTrue, reason: id);
      if (count != null) expect(found, hasLength(count), reason: id);
      final passing = trains.passingOf(id, way.legs, date: day());
      expect(own.any(passing), isFalse, reason: id);
    }
  }, skip: skip);

  test('고른 길의 칸만 달린 것으로 칠한다: 新快速의 두 경유, ひだ, しらさぎ', () {
    // 마이바라 쪽으로 가면 고세이선 역 사이가 빠지고, 거꾸로도 그렇다
    final branch = branches('nt_special_rapid_west').firstWhere((branch) => branch.rowOf('n_kyoto') != null && branch.rowOf('n_tsuruga') != null);
    final a = branch.rowOf('n_kyoto')!, b = branch.rowOf('n_tsuruga')!;
    final ways = trains.resolve('nt_special_rapid_west', 'n_kyoto', 'n_tsuruga', date: day(), among: branch.among).ways;
    expect(ways, hasLength(2));
    final rails = {for (final way in ways) way.legs.any((leg) => leg.lineId.value == 'l_kosei_line') ? 'kosei' : 'maibara': branch.ridden(way, a, b)};
    Set<String> names(Set<int> rail) => {for (final g in rail) ...[branch.rows[g].node, branch.rows[g + 1].node]};
    expect(names(rails['kosei']!), isNot(contains('n_maibara')));
    expect(names(rails['kosei']!), contains('n_katata'));
    expect(names(rails['maibara']!), contains('n_maibara'));
    expect(names(rails['maibara']!), isNot(contains('n_katata')));
    expect(rails['kosei']!.length + rails['maibara']!.length, lessThan((b - a).abs() * 2));

    // 길의 칸을 하나씩 걸어 역의 차례를 세고, 이웃한 두 줄을 그 차례대로 모두 지났을 때만 달린 줄이다. 화면이 쓰는 셈과 따로 구한 답이다
    List<String> walked(TrainWay way) {
      final cells = [for (final id in way.edges) network.edges[id]!];
      final out = [network.groupOf(way.legs.first.fromNode.value)];
      for (final cell in cells) {
        final (a, b) = (network.groupOf(cell.from), network.groupOf(cell.to));
        expect({a, b}, contains(out.last), reason: '길이 끊기지 않는다');
        out.add(out.last == a ? b : a);
      }
      return out;
    }

    var partial = 0;
    for (final id in ['nt_special_rapid_west', 'nt_hida', 'nt_shirasagi']) {
      for (final branch in branches(id)) {
        final (from, to) = (branch.rows.first.node, branch.rows.last.node);
        for (final way in trains.resolve(id, from, to, date: day(), among: branch.among).ways) {
          final path = walked(way);
          expect(path.last, network.groupOf(to));
          final rail = branch.ridden(way, 0, branch.rows.length - 1);
          for (var g = 0; g + 1 < branch.rows.length; g++) {
            final a = path.indexOf(network.groupOf(branch.rows[g].node)), b = path.indexOf(network.groupOf(branch.rows[g + 1].node));
            final rode = a >= 0 && b > a;
            expect(rail.contains(g), rode, reason: '$id ${branch.rows[g].node}');
            if (!rode) partial++;
          }
        }
      }
    }
    expect(partial, greaterThan(0));
  }, skip: skip);

  test('저장된 이설 선형의 답을 읽는다: 井川線 千頭→大森(1959-08-01의 선형)은 0 m가 아니다', () {
    RideLeg leg({String? asOf}) => RideLeg(
          seq: 0,
          lineId: LineId(network.routes['r_ikawa_line']!.lineId),
          routeId: const RouteId('r_ikawa_line'),
          fromNode: const NodeId('n_senzu'),
          toNode: const NodeId('n_omori_oigawa'),
          resolveAsOf: asOf,
          lineLabel: '',
          fromLabel: '',
          toLabel: '',
        );
    final ride = RideInterpreter(network).ride(Ride.draft(legs: [leg(asOf: '1959-08-01')], dateInput: null));
    final journey = storedJourney(network, [leg(asOf: '1959-08-01')]);
    expect(journey.legs.single.meters, 17900);
    expect((ride.km10 ?? 0) * 100, 17900);
    expect(journey.edges.single, hasLength(11));
    // 경계를 고쳐 다시 읽어도 답이 남는다
    expect(rideLegsOf(journey.legs).single.resolveAsOf, '1959-08-01');
    expect(legStops(network, journey, 0, legMarks(network, journey, const []).single).stopCount, greaterThan(0));
    expect(storedJourney(network, [leg()]).legs.single.meters, 0, reason: '답이 없으면 아직 물어야 한다');
  }, skip: skip);

  test('날짜를 모르는 기록에서 두 끝이 사이 구간보다 오래 남은 노선도 함께 있던 날의 역만 센다', () {
    final today = network.data.asOf!;
    for (final (route, most) in const [('r_sassho_line', 37), ('r_tempoku_line', 22), ('r_shinmei_line', 20), ('r_kita_matsue_line', 19)]) {
      final ends = [for (final stop in network.stops(route)) if (stop.isStop && network.isShown(stop.node)) stop.node];
      final journey = storedJourney(network, [
        RideLeg(
          seq: 0,
          lineId: LineId(network.routes[route]!.lineId),
          routeId: RouteId(route),
          fromNode: NodeId(ends.first),
          toNode: NodeId(ends.last),
          lineLabel: '',
          fromLabel: '',
          toLabel: '',
        ),
      ]);
      final on = stopDay(network, journey, today: today);
      expect(on, isNotNull, reason: route);
      final mark = legMarks(network, journey, const []).single;
      expect(legStops(network, journey, 0, mark, on: on).stopCount, inInclusiveRange(most - 2, most), reason: route);
      expect(legStops(network, journey, 0, mark).stopCount, greaterThan(most), reason: '$route: 모든 날의 역');
    }
  }, skip: skip);

  test('모든 열차·판·갈래: 역 목록의 거리는 그날 그 구간을 저장한 기록의 거리와 같다', () {
    final interpreter = RideInterpreter(network);
    final wrong = <String>[];
    var seen = 0;
    for (final train in network.data.trains) {
      for (final (i, edition) in train.editions.indexed) {
        final last = edition.period.ended ? dayBefore(edition.period.toLo) : network.data.asOf!;
        final date = DateSpan.parse(last);
        if (network.rideDate(date) == null) continue;
        for (final branch in trainBranches(trains, edition, date: date)) {
          for (final path in branch.paths) {
            final rows = branch.rowsOf(path);
            final (a, b) = (branch.rows[rows.first], branch.rows[rows.last]);
            if (a.meters == null || b.meters == null) continue;
            // 같은 역에 두 번 서는 열차는 짧은 쪽을 고르므로 줄의 거리와 견줄 수 없다
            if (rows.map((row) => network.groupOf(branch.rows[row].node)).toSet().length != rows.length) continue;
            for (final way in trains.resolve(train.id, a.node, b.node, date: date, among: {path}).ways) {
              final saved = interpreter.ride(Ride.draft(legs: way.legs, dateInput: last));
              if (saved.status != ResolveStatus.ok) continue;
              seen++;
              final shown = (b.meters! - a.meters!).abs();
              if ((shown + 50) ~/ 100 != saved.km10) wrong.add('${train.id}#$i $last ${a.node}–${b.node}: $shown / ${saved.km10}');
            }
          }
        }
      }
    }
    expect(seen, greaterThan(1000));
    expect(wrong, isEmpty, reason: '${wrong.length}/$seen');
  }, skip: skip);

  test('두 번 서는 역은 줄이 둘이다: 1982년 おおぞら의 千歳空港', () {
    final train = trains.train('nt_ozora')!;
    final date = DateSpan.parse('1982-06-01');
    final branch = trainBranches(trains, train.editions[trains.editionOn(train, date).index], date: date).single;
    expect(branch.rowsAt('n_minami_chitose'), [8, 10]);
    expect(branch.rowsAt('n_sapporo'), [9]);
  }, skip: skip);
}
