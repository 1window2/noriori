import 'dart:io';

import 'package:drift/drift.dart' show Variable;

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'support.dart';

/// 불변식을 실제 팩과 앱의 코드로 본다 (ARCHITECTURE §0.1, docs/research/audit10-schema-design.md §4).
///
/// 같은 뜻의 검사를 빌드의 시뮬레이터(tools/invariants.py)도 하지만 그것은 파이썬으로 다시 짠 길이다.
/// 여기는 앱이 실제로 쓰는 `RouteResolver`·`SelectorBuilder`·`Network`·`PackReader`가 답을 낸다.
///  (가) 도달성: 그날 고를 수 있는 이웃 역 쌍은 펼쳐지고, 펼친 길은 이어져 있고 거리의 합이 맞는다
///  (나) 날짜: 그날 서는 역은 그날 닿는 칸이 있고 그날 이름이 있다
///  (다) 기간 km: 그날 거리는 팩의 기간 km 행이 적은 값이다
///  (라) 계통을 넘는 펼치기와 이설 구간의 답 (9회차 앱 점검 B03·B04·B05)
void main() {
  final master = File('../../build/master.sqlite');
  final names = File('../../build/names.sqlite');
  final skip = needsPack([master, names]);

  late UserDb db;
  late Network network;
  late RouteResolver resolver;
  late SelectorBuilder builder;
  late PackReader reader;

  setUpAll(() async {
    if (skip != null) return;
    db = await attachPack((master: master.absolute.path, names: names.absolute.path));
    network = Network(await NetworkReader(db).read());
    resolver = RouteResolver(network);
    builder = SelectorBuilder(network);
    reader = PackReader(db, languages: PackReader.japaneseFirst);
  });

  tearDownAll(() async {
    if (skip == null) await db.close();
  });

  /// 계통의 표본 날짜: 기준일, 팩의 기준 시점, 그 계통의 칸이 열리고 닫힌 날에서 고르게 [most]개, 그리고 날짜 모름.
  List<DateSpan?> datesOf(String routeId, {int most = 8}) {
    final floor = network.floorDate;
    final asOf = network.data.asOf!;
    final all = {for (final day in network.lifeDates(routeId)) if (day.compareTo(floor) >= 0 && day.compareTo(asOf) <= 0) day}.toList()..sort();
    final step = all.length <= most ? 1 : all.length / most;
    final picked = {floor, asOf, for (var k = 0.0; k < all.length; k += step) all[k.floor()]};
    return [for (final day in picked) DateSpan.parse(day), null];
  }

  /// 펼친 길이 [a]에서 [b]까지 끊기지 않고, 구간으로 나눈 칸이 길의 칸과 같고, 거리가 구간마다 그날 km의 합인가.
  String? broken(Expansion x, String a, String b) {
    if (x.nodes.isEmpty || x.nodes.first != a || x.nodes.last != b) return '끝 역이 다르다(${x.nodes.isEmpty ? '' : '${x.nodes.first}…${x.nodes.last}'})';
    if (x.status == ResolveStatus.ok) {
      if (x.edges.length != x.nodes.length - 1) return '칸과 역의 수가 맞지 않다';
      for (final (i, id) in x.edges.indexed) {
        final edge = network.edges[id]!;
        if ({edge.from, edge.to}.length == 2 && !{edge.from, edge.to}.containsAll([x.nodes[i], x.nodes[i + 1]])) return '칸 $id가 이웃한 두 역을 잇지 않는다';
      }
    }
    if ([for (final leg in x.legs) ...leg.edges].join(',') != x.edges.join(',')) return '구간으로 나눈 칸이 길의 칸과 다르다';
    final meters = x.legs.fold(0, (sum, leg) => sum + network.metersOf(leg.edges, lineId: leg.lineId, date: x.date));
    return meters == x.meters ? null : '거리 ${x.meters}가 구간 합 $meters와 다르다';
  }

  /// 저장할 수 있는 펼침이 지나는 (노선, 칸). 길의 모양도 여기서 본다.
  Set<(String, String)> hitsOf(Iterable<Expansion> tried, String routeId, String a, String b, List<String> bad, {bool okOnly = false}) {
    final out = <(String, String)>{};
    for (final x in tried) {
      if (okOnly ? x.status != ResolveStatus.ok : !x.saved) continue;
      if (broken(x, a, b) case final why?) bad.add('$routeId ${x.date ?? '모름'} $a→$b: $why');
      // 하루로 정해진 날의 길은 그날 탈 수 없는 칸을 지나지 않는다
      final date = x.date;
      if (date != null && date.isDay && x.status == ResolveStatus.ok && x.edges.any((edge) => !network.edgeUsable(routeId, edge, date).ridable)) {
        bad.add('$routeId $date $a→$b: 그날 탈 수 없는 칸을 지난다');
      }
      for (final leg in x.legs) {
        for (final edge in leg.edges) {
          out.add((leg.lineId, edge));
        }
      }
    }
    return out;
  }

  /// 저장 흐름 그대로 넣는다. 물어볼 것은 답을 모두 넣어 본다 (tools/invariants.py의 ride_hits와 같은 뜻).
  Set<(String, String)> rideHits(String routeId, String a, String b, DateSpan? date, List<String> bad) {
    final first = resolver.record(routeId, a, b, date: date);
    final tried = <Expansion>[];
    if (first.status == ResolveStatus.needsInput) {
      if (first.reason == ExpandReason.relocatedParallel) {
        for (final option in first.options) {
          tried.add(resolver.record(routeId, a, b, date: date, asOf: DateSpan.parse(option.asOf)));
        }
      } else {
        for (final way in const [seqUp, seqDown]) {
          tried.add(resolver.record(routeId, a, b, date: date, direction: way));
        }
      }
    } else if (network.routes[routeId]!.closed) {
      for (final way in const [seqUp, seqDown]) {
        tried.add(resolver.record(routeId, a, b, date: date, direction: way));
      }
    } else {
      tried.add(first);
    }
    return hitsOf(tried, routeId, a, b, bad);
  }

  /// 이웃 두 역으로 못 넣으면 반대 차례와 한 역씩 넓힌 구간으로 넣는다. 한 방향 정차역 둘이 마주 보면 그 사이는 더 길게 타야만 지난다.
  Set<T> widen<T>(List<String> picks, int i, Set<T> Function(String a, String b) hits) {
    for (var k = 0; k < picks.length; k++) {
      var lo = i - k, hi = i + 1 + k;
      if (lo < 0 && hi >= picks.length) break;
      if (lo < 0) lo = 0;
      if (hi >= picks.length) hi = picks.length - 1;
      for (final (a, b) in [(picks[lo], picks[hi]), (picks[hi], picks[lo])]) {
        if (a == b) continue;
        final got = hits(a, b);
        if (got.isNotEmpty) return got;
      }
    }
    return {};
  }

  /// 여객 영업 이력이 없는 화물선(hidden)은 고를 수 없고, 화물선(extra)은 그날 날짜로 넣을 대상이 아니다.
  Future<Map<String, String>> lineClasses() async => {
        for (final row in await db.customSelect('SELECT id, rule_class FROM master.line').get()) row.read<String>('id'): row.readNullable<String>('rule_class') ?? '',
      };

  test('(가) 고를 수 있는 이웃 역 쌍은 저장 흐름으로 들어가고, 펼친 길은 이어져 있고 거리의 합이 맞다', () async {
    final classes = await lineClasses();
    final bad = <String>[];
    var pairs = 0;
    final reached = <(String, String)>{};
    for (final routeId in network.routes.keys) {
      if (classes[network.routes[routeId]!.lineId] == 'hidden') continue;
      for (final date in datesOf(routeId)) {
        final picks = [for (final row in builder.build(routeId, date)) if (row.selectable) row.node];
        for (var i = 0; i + 1 < picks.length; i++) {
          if (picks[i] == picks[i + 1]) continue;
          pairs++;
          var hits = rideHits(routeId, picks[i], picks[i + 1], date, bad);
          if (hits.isEmpty) hits = widen(picks, i, (a, b) => rideHits(routeId, a, b, date, bad));
          if (hits.isEmpty) bad.add('$routeId ${date ?? '모름'} ${picks[i]}→${picks[i + 1]}: 어떻게도 넣을 수 없다');
          reached.addAll(hits);
        }
      }
    }
    printOnFailure(bad.take(40).join('\n'));
    print('이웃 역 쌍 $pairs, 탈 수 있는 (노선, 칸) ${reached.length}, 어긋남 ${bad.length}');
    expect(bad, isEmpty);
    expect(pairs, greaterThan(50000));
  }, skip: skip, timeout: const Timeout(Duration(minutes: 10)));

  test('(가) 그날 영업한 칸은 그날 날짜로 넣을 수 있다', () async {
    final classes = await lineClasses();
    final bad = <String>[];
    // (노선, 칸) → 그 계통이 그날 확실히 영업한 날들
    final want = <(String, String), Set<String>>{};
    final got = <(String, String, String)>{};
    final askedDays = <String, Set<String>>{};
    Set<(String, String, String)> dayHits(String routeId, String a, String b, DateSpan date) => {
          for (final (line, edge) in hitsOf(
            [for (final way in const [null, seqUp, seqDown]) resolver.expand(routeId, a, b, date: date, direction: way)],
            routeId,
            a,
            b,
            bad,
            okOnly: true,
          ))
            (line, edge, date.lo),
        };
    void ride(String routeId, DateSpan date) {
      if (!(askedDays[routeId] ??= {}).add(date.lo)) return;
      final picks = [for (final row in builder.build(routeId, date)) if (row.selectable) row.node];
      for (var i = 0; i + 1 < picks.length; i++) {
        if (picks[i] == picks[i + 1]) continue;
        var hits = dayHits(routeId, picks[i], picks[i + 1], date);
        if (hits.isEmpty) hits = widen(picks, i, (a, b) => dayHits(routeId, a, b, date));
        got.addAll(hits);
      }
      if (network.routes[routeId]!.closed && picks.isNotEmpty) {
        final lap = resolver.expand(routeId, picks.first, picks.first, date: date, direction: seqUp);
        // 한 바퀴는 고리를 돈다. 올가미 모양 계통은 고리 밖 역에서 물어도 고리 부분만이다 (DESIGN §2.8 G)
        if (lap.status == ResolveStatus.ok) {
          final at = lap.nodes.isEmpty ? picks.first : lap.nodes.first;
          got.addAll([for (final (line, edge) in hitsOf([lap], routeId, at, at, bad, okOnly: true)) (line, edge, date.lo)]);
        }
      }
    }

    for (final routeId in network.routes.keys) {
      final lineId = network.routes[routeId]!.lineId;
      if (const {'extra', 'hidden'}.contains(classes[lineId])) continue;
      for (final date in datesOf(routeId, most: 100000).nonNulls) {
        for (final hop in network.hops(routeId)) {
          // 그날 이 계통의 노선이 이 칸을 확실히 가졌고 확실히 다녔다
          final member = network.attrsOf(hop.edge, lineId).any((attr) => !attr.period.startUnknown && stateOnDay(date.lo, attr.period) == PeriodState.yes);
          if (member && network.edgeUsable(routeId, hop.edge, date) == Usable.ok) (want[(lineId, hop.edge)] ??= {}).add(date.lo);
        }
        ride(routeId, date);
      }
    }
    var wanted = 0, elsewhere = 0;
    final gaps = <String>[];
    for (final MapEntry(key: (line, edge), value: days) in want.entries) {
      for (final day in days) {
        wanted++;
        if (got.contains((line, edge, day))) continue;
        // 그 칸에 닿는 다른 계통(같은 노선의 연장·옛 구간)으로 그날 넣을 수 있으면 된다
        final ends = {network.edges[edge]!.from, network.edges[edge]!.to};
        final date = DateSpan.parse(day);
        for (final other in network.routes.keys) {
          if (!network.stops(other).any((stop) => ends.contains(stop.node))) continue;
          ride(other, date);
          if (got.contains((line, edge, day))) break;
        }
        if (got.contains((line, edge, day))) {
          elsewhere++;
          continue;
        }
        // 같은 노선의 계통을 이어서: 칸의 양 끝에 가까운 역들 사이
        final routes = network.routesOfLine(line);
        final near = <String>{};
        for (final routeId in routes) {
          final seq = [for (final stop in network.stops(routeId)) stop.node];
          final picks = {for (final row in builder.build(routeId, date)) if (row.selectable) row.node};
          for (final end in ends) {
            final at = seq.indexOf(end);
            if (at < 0) continue;
            near.addAll([for (var k = at - 4 < 0 ? 0 : at - 4; k < seq.length && k <= at + 4; k++) if (picks.contains(seq[k])) seq[k]]);
          }
        }
        final list = near.toList()..sort();
        var ok = false;
        for (var i = 0; i < list.length && !ok; i++) {
          for (var j = i + 1; j < list.length && !ok; j++) {
            final x = resolver.acrossRoutes(routes, list[i], list[j], date: date);
            ok = x.status == ResolveStatus.ok && !x.demoted && x.legs.any((leg) => leg.lineId == line && leg.edges.contains(edge));
          }
        }
        // 앱은 그날 역이 아닌 붙는 점에서도 계통을 나눈다. 이 칸에 닿는 계통의 역과 같은 노선 다른 계통의 역 사이
        // (東京モノレール 1964–1967: 浜松町 → 옛 羽田, 붙는 점 整備場는 1967 개업 전)
        if (!ok) {
          List<String> picksOf(String routeId) => [for (final row in builder.build(routeId, date)) if (row.selectable) row.node];
          final touching = [for (final routeId in routes) if (network.stops(routeId).any((stop) => ends.contains(stop.node))) routeId];
          for (final r1 in touching) {
            for (final r2 in routes) {
              if (r1 == r2 || ok) continue;
              for (final p in picksOf(r1)) {
                for (final q in picksOf(r2)) {
                  if (p == q || ok) continue;
                  final x = resolver.acrossRoutes(routes, p, q, date: date);
                  ok = x.status == ResolveStatus.ok && !x.demoted && x.legs.any((leg) => leg.lineId == line && leg.edges.contains(edge));
                }
              }
            }
          }
        }
        if (ok) {
          elsewhere++;
        } else {
          gaps.add('$line $edge $day');
        }
      }
    }
    printOnFailure(bad.take(40).join('\n'));
    printOnFailure(gaps.take(60).join('\n'));
    print('그날 영업한 (노선, 칸, 날) $wanted: 다른 계통·이어서 넣은 것 $elsewhere, 못 넣는 것 ${gaps.length}, 길이 어긋난 것 ${bad.length}');
    expect(bad, isEmpty);
    expect(gaps, isEmpty);
    expect(wanted, greaterThan(50000));
  }, skip: skip, timeout: const Timeout(Duration(minutes: 20)));

  test('(나) 그날 서는 역은 그날 닿는 칸이 있고 그날 이름이 있다', () async {
    final bad = <String>[];
    var stops = 0;
    for (final routeId in network.routes.keys) {
      final lineId = network.routes[routeId]!.lineId;
      final around = <String, List<String>>{};
      for (final hop in network.hops(routeId)) {
        (around[hop.a] ??= []).add(hop.edge);
        (around[hop.b] ??= []).add(hop.edge);
      }
      final asks = <({Iterable<String> ids, String? lineId, String? date})>[];
      final dates = datesOf(routeId, most: 4);
      for (final date in dates) {
        final rows = builder.build(routeId, date);
        final open = [for (final row in rows) if (row.state == StopState.open && row.selectable && !row.passing && !row.noBoarding && row.savedAs == null && row.handedTo == null) row];
        asks.add((ids: [for (final row in rows) row.node], lineId: lineId, date: date?.lo));
        if (date == null) continue;
        for (final row in open) {
          stops++;
          // 정차 기간이 그날을 덮는다
          final stop = network.picks(routeId).firstWhere((s) => s.seq == row.seq);
          if (!stateOfPeriod(date, stop.period).possible) bad.add('$routeId $date ${row.node}: 열린 역인데 정차 기간 밖이다');
          // 그날 탈 수 있는 칸이 그 역에 닿는다(임시 운행만 있는 계통은 운행일에만)
          if (!(around[row.node] ?? const <String>[]).any((edge) => network.edgeUsable(routeId, edge, date).ridable)) {
            bad.add('$routeId $date ${row.node}: 열린 역인데 그날 닿는 칸이 없다');
          }
        }
      }
      // 이름: 어느 날이든 그 역의 이름이 있다(ID가 그대로 나오지 않는다)
      final named = await reader.nodeNamesFor(asks);
      for (final (i, got) in named.indexed) {
        for (final MapEntry(key: node, value: name) in got.entries) {
          if (name == node || name.isEmpty) bad.add('$routeId ${dates[i] ?? '모름'} $node: 이름이 없다');
        }
      }
    }
    printOnFailure(bad.take(40).join('\n'));
    print('그날 열린 역 $stops, 어긋남 ${bad.length}');
    expect(bad, isEmpty);
    expect(stops, greaterThan(30000));
  }, skip: skip, timeout: const Timeout(Duration(minutes: 10)));

  test('(나) 넓은 범위로 끝난 옛 이름은 가장 이른 날부터 뒤 이름이다 (사용자 결정 2026-12-04)', () async {
    Future<String?> on(String node, String date) async => (await reader.nodeNamesFor([(ids: [node], lineId: null, date: date)])).single[node];
    // (역, 옛 이름의 마지막 날, 옛 이름, 뒤 이름). 끝이 「그해 이후」「그날 이전」처럼 넓은 범위다
    const cases = [
      // 井ノ口: 1965-03-06 촬영 사진 설명까지 井ノ口라 넓은 범위 시작을 1965-03-07로 늦춤 (10-2회차 개칭일 조사)
      ('n_inokuchi_hiroden', '1965-03-06', '井ノ口', '井口'),
      ('n_kitsunegasaki', '1984-12-31', '狐ヶ崎ヤングランド前', '狐ヶ崎'),
      // 大高前: 넓은 범위였던 끝을 1951-05-01 개칭으로 좁힘(2026-12-21). 정해진 날 경계도 같은 규칙으로 맞는다
      ('n_daikomae', '1951-04-30', '成田山前', '大高前'),
      // 膝森: 위키 「1970年以前」 끝을 같은 이름 N05 연 범위 [1969..1970]로 좁힘 (10회차 F2)
      ('n_moritabokujomae', '1968-12-31', '膝森', '盛田牧場前'),
    ];
    for (final (node, lastDay, old, next) in cases) {
      final day = DateTime.parse(lastDay).add(const Duration(days: 1)).toIso8601String().substring(0, 10);
      expect(await on(node, lastDay), old, reason: '$node $lastDay');
      expect(await on(node, day), next, reason: '$node $day');
    }
    // 한 해 안에서 끝난 이름은 그해 끝까지 옛 이름이다: 넓은 범위가 아닌 행은 가장 늦은 날까지다
    final settled = await db.customSelect(
      "SELECT entity_id, text, valid_to_lo, valid_to_hi FROM names.name WHERE entity_type = 'node' AND lang = 'ja' AND line_id IS NULL "
      "AND valid_to_lo <> valid_to_hi AND substr(valid_to_lo, 1, 4) = substr(valid_to_hi, 1, 4) AND valid_to_lo >= ? ORDER BY entity_id LIMIT 50",
      variables: [Variable(network.floorDate)],
    ).get();
    expect(settled, isNotEmpty);
    for (final row in settled) {
      final node = row.read<String>('entity_id');
      // 같은 역에 그날을 덮는 다른 이름 행이 없을 때만 본다
      final others = await db.customSelect(
        "SELECT count(*) AS n FROM names.name WHERE entity_type = 'node' AND lang = 'ja' AND entity_id = ? AND valid_from IS NOT NULL AND valid_from_lo <= ? AND text <> ?",
        variables: [Variable(node), Variable(row.read<String>('valid_to_hi')), Variable(row.read<String>('text'))],
      ).getSingle();
      if (others.read<int>('n') > 0) continue;
      expect(await on(node, row.read<String>('valid_to_lo')), row.read<String>('text'), reason: '$node ${row.read<String>('valid_to_lo')}');
    }
  }, skip: skip);

  test('(나) 계절 운행 노선은 비시즌 행이 만들어진 범위 뒤에도 운행 달 밖이면 비시즌이다 (결정 3-10c)', () {
    final asOfYear = int.parse(network.data.asOf!.substring(0, 4));
    var edges = 0;
    for (final rule in network.data.seasonRules) {
      // 운행 달 밖의 한 달과 운행 달 안의 한 달
      final off = [for (var m = 1; m <= 12; m++) if (!rule.runsIn(m)) m].first, run = rule.fromMonth;
      String day(int month) => '${asOfYear + 3}-${month.toString().padLeft(2, '0')}-15';
      final last = {
        for (final row in network.data.seasonOff)
          if (row.lineId == rule.lineId && row.routeId == rule.routeId && row.period.toHi.compareTo('${asOfYear + 1}-01-01') > 0) row.edge,
      };
      for (final edge in last) {
        // 그날 영업 중인 칸만(운휴·폐지가 앞선다)
        if (network.lifeOn(edge, DateSpan.parse(day(run))) != LifeState.open) continue;
        edges++;
        expect(network.lifeOn(edge, DateSpan.parse(day(off))), LifeState.offSeason, reason: '${rule.lineId} $edge ${day(off)}');
      }
    }
    expect(edges, greaterThan(5));
  }, skip: skip);

  test('(다) 그날 거리는 팩의 기간 km 행이 적은 값이다', () async {
    // 팩의 행에서 따로 고른 값(읽는 차례와 고르는 법을 여기서 다시 적는다)과 Network가 낸 값을 견준다
    final rows = await db.customSelect(
      'SELECT edge_id, line_id, valid_from_lo, valid_from_hi, valid_to_lo, valid_to_hi, m FROM master.edge_km_period '
      'ORDER BY valid_from_lo, valid_to_hi, rowid',
    ).get();
    final byEdge = <String, List<({String? line, NetPeriod period, int m})>>{};
    for (final row in rows) {
      final line = row.readNullable<String>('line_id');
      (byEdge[row.read<String>('edge_id')] ??= []).add((line: line == null || line.isEmpty ? null : line, period: NetPeriod.fromRow(fromLo: row.read('valid_from_lo'), fromHi: row.read('valid_from_hi'), toLo: row.read('valid_to_lo'), toHi: row.read('valid_to_hi')), m: row.read('m')));
    }
    var checked = 0, changed = 0;
    final bad = <String>[];
    for (final MapEntry(key: edge, value: periods) in byEdge.entries) {
      if (!network.edges.containsKey(edge)) continue;
      final now = network.edges[edge]!.meters;
      for (final row in periods) {
        // 그 행만 확실히 걸리는 날: 시작의 가장 늦은 날(끝의 가장 이른 날보다 앞일 때)
        final day = row.period.fromHi.compareTo(network.floorDate) < 0 ? network.floorDate : row.period.fromHi;
        if (stateOnDay(day, row.period) != PeriodState.yes) continue;
        // 같은 날 걸리는 다른 행이 있으면(노선마다 다른 값) 그 노선으로 묻는다
        final lines = {for (final attr in network.attrsOfEdge(edge)) if (stateOnDay(day, attr.period) == PeriodState.yes) attr.lineId};
        final asked = row.line ?? (lines.length == 1 ? lines.single : null);
        if (row.line == null && periods.any((other) => other.line != null && lines.contains(other.line) && stateOnDay(day, other.period).possible)) continue;
        if (row.line != null && !lines.contains(row.line)) continue;
        final got = network.metersOf([edge], lineId: asked, date: DateSpan.parse(day));
        checked++;
        if (row.m != now) changed++;
        if (got != row.m) bad.add('$edge ${row.line ?? ''} $day: Network $got, 팩 ${row.m}');
      }
    }
    printOnFailure(bad.take(40).join('\n'));
    print('기간 km 행 대조 $checked(지금 km와 다른 값 $changed), 어긋남 ${bad.length}');
    expect(bad, isEmpty);
    expect(changed, greaterThan(100));

    // 계통 끝에서 끝까지의 그날 거리 = 지나는 칸의 그날 km 합 = 누적 km의 그날 값
    var routes = 0;
    for (final routeId in network.routes.keys) {
      if (network.routes[routeId]!.closed) continue;
      final lineId = network.routes[routeId]!.lineId;
      for (final date in datesOf(routeId, most: 4).nonNulls) {
        final picks = [for (final row in builder.build(routeId, date)) if (row.selectable && row.state == StopState.open) row];
        if (picks.length < 2) continue;
        final x = resolver.expand(routeId, picks.first.node, picks.last.node, date: date);
        if (x.status != ResolveStatus.ok || x.legs.length != 1 || x.legs.single.lineId != lineId) continue;
        routes++;
        final shift = network.kmShift(routeId, date);
        final stops = network.stops(routeId);
        final a = stops.indexWhere((s) => s.seq == picks.first.seq), b = stops.indexWhere((s) => s.seq == picks.last.seq);
        if (stops[a].kmEstimated || stops[b].kmEstimated || stops[a].kmCum == null || stops[b].kmCum == null) continue;
        final byKm = ((stops[b].kmCum! + shift[b]) - (stops[a].kmCum! + shift[a])).abs() * 1000;
        // 누적 km는 0.1 km로 적혀 있어 역마다 반올림이 다르다
        if ((byKm - x.meters!).abs() > 150) bad.add('$routeId $date: 펼친 거리 ${x.meters}, 누적 km로 ${byKm.round()}');
      }
    }
    printOnFailure(bad.take(40).join('\n'));
    print('계통 끝에서 끝까지 $routes, 어긋남 ${bad.length}');
    expect(bad, isEmpty);
  }, skip: skip, timeout: const Timeout(Duration(minutes: 10)));

  group('(라) 계통을 넘는 펼치기와 이설 구간', () {
    test('같은 노선의 계통을 넘어도 길은 이어져 있고, 계통마다 나눈 구간이 그 계통의 칸이다', () {
      final bad = <String>[];
      var tried = 0, saved = 0;
      for (final lineId in {for (final route in network.routes.values) route.lineId}) {
        final routes = network.routesOfLine(lineId);
        if (routes.length < 2) continue;
        final dates = {for (final routeId in routes) ...datesOf(routeId, most: 2)};
        for (final date in dates) {
          // 계통마다 그날 고를 수 있는 양 끝 역
          final ends = <String, List<String>>{};
          for (final routeId in routes) {
            final picks = [for (final row in builder.build(routeId, date)) if (row.selectable) row.node];
            if (picks.length >= 2) ends[routeId] = [picks.first, picks.last];
          }
          final list = ends.keys.toList();
          for (var i = 0; i < list.length; i++) {
            for (var j = i + 1; j < list.length; j++) {
              for (final a in ends[list[i]]!) {
                for (final b in ends[list[j]]!) {
                  if (a == b) continue;
                  tried++;
                  final x = resolver.acrossRoutes(routes, a, b, date: date);
                  if (x.demoted && date != null && network.rideDate(date) != null) {
                    // 내림은 그날 길이 없을 때뿐이다. 날짜 없이 다시 펼친 것이라 날짜가 비어 있다
                    if (x.date != null) bad.add('$lineId $date $a→$b: 내렸는데 날짜가 남았다');
                  }
                  if (x.status != ResolveStatus.ok) {
                    if (x.status == ResolveStatus.invalid && x.reason == null) bad.add('$lineId ${date ?? '모름'} $a→$b: 까닭 없는 실패');
                    continue;
                  }
                  saved++;
                  if (broken(x, a, b) case final why?) bad.add('$lineId ${date ?? '모름'} $a→$b: $why');
                  for (final leg in x.legs) {
                    final own = {for (final hop in network.hops(leg.routeId)) hop.edge};
                    if (!own.containsAll(leg.edges)) bad.add('$lineId ${date ?? '모름'} $a→$b: ${leg.routeId}의 칸이 아닌 칸이 그 구간에 있다');
                  }
                  // 날짜 모름: 지금 있는 칸만으로 가는 길이 있으면 그 길이다(옛 칸을 섞지 않는다)
                  if (date == null && x.edges.any((edge) => network.closedEdges.contains(network.edges[edge]!.n))) {
                    final open = [for (final edge in x.edges) if (!network.closedEdges.contains(network.edges[edge]!.n)) edge];
                    if (open.isNotEmpty && _connectedNow(network, routes, a, b)) bad.add('$lineId 모름 $a→$b: 지금의 길이 있는데 옛 칸을 지난다');
                  }
                }
              }
            }
          }
        }
      }
      printOnFailure(bad.take(40).join('\n'));
      print('계통을 넘는 쌍 $tried: 펼침 $saved, 어긋남 ${bad.length}');
      expect(bad, isEmpty);
      expect(saved, greaterThan(2000));
    }, skip: skip, timeout: const Timeout(Duration(minutes: 10)));

    test('井川線 千頭–井川: 범위 날짜가 이설일에 걸치면 방향이 아니라 선형을 묻는다 (B04)', () {
      Expansion ask(String? raw, {String? asOf, String? direction, bool unknown = false}) => resolver.expand(
            'r_ikawa_line',
            'n_senzu',
            'n_ikawa',
            date: raw == null ? null : DateSpan.parse(raw),
            asOf: asOf == null ? null : DateSpan.parse(asOf),
            direction: direction,
            resolveUnknown: unknown,
          );
      // 하루로 정해진 날은 그날 선형 하나다. 1990-10-02에 アプト 구간으로 바뀌었다
      expect(ask('1990-10-01').meters, 25600);
      expect(ask('1990-10-02').meters, 25500);
      for (final raw in const ['1990-XX-XX', '199X-XX-XX', null]) {
        final x = ask(raw);
        expect((x.status, x.reason), (ResolveStatus.needsInput, ExpandReason.relocatedParallel), reason: '$raw');
        expect([for (final option in x.options) option.meters]..sort(), [25500, 25600], reason: '$raw');
        // 고른 선형의 날로 펼친다. 방향은 묻지 않고 기록에도 남지 않는다
        for (final option in x.options) {
          final picked = ask(raw, asOf: option.asOf);
          expect((picked.status, picked.meters), (ResolveStatus.ok, option.meters), reason: '$raw ${option.asOf}');
        }
      }
    }, skip: skip);

    test('井川線 千頭–井川: 「모름」으로 답하면 두 선형이 함께 지나는 칸과 역만 남는다 (B05)', () {
      final x = resolver.expand('r_ikawa_line', 'n_senzu', 'n_ikawa', resolveUnknown: true);
      expect(x.status, ResolveStatus.partial);
      expect(x.nodes.first, 'n_senzu');
      expect(x.nodes.last, 'n_ikawa');
      // 새 선형에만 있는 역도 옛 선형에만 있는 역도 지나간 역이 아니다
      expect(x.nodes, isNot(contains('n_abt_ichishiro')));
      expect(x.nodes, isNot(contains('n_nagashima_dam')));
      expect(x.nodes, isNot(contains('n_kawane_karasawa')));
      // 남은 칸의 양 끝은 모두 남은 역이다
      for (final id in x.edges) {
        final edge = network.edges[id]!;
        expect(x.nodes, containsAll([edge.from, edge.to]), reason: id);
      }
    }, skip: skip);
  });
}

/// 지금 있는 칸만으로 [a]에서 [b]까지 닿는가(방향은 보지 않는다).
bool _connectedNow(Network network, List<String> routes, String a, String b) {
  final next = <String, Set<String>>{};
  for (final routeId in routes) {
    for (final hop in network.hops(routeId)) {
      if (network.closedEdges.contains(network.edges[hop.edge]!.n)) continue;
      (next[hop.a] ??= {}).add(hop.b);
      (next[hop.b] ??= {}).add(hop.a);
    }
  }
  final seen = {a};
  final queue = [a];
  for (var at = 0; at < queue.length; at++) {
    for (final other in next[queue[at]] ?? const <String>{}) {
      if (seen.add(other)) queue.add(other);
    }
  }
  return seen.contains(b);
}
