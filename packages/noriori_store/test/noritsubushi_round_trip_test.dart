import 'dart:convert';
import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'support.dart';

/// 노리츠부시 표의 모든 (노선, 이웃 역 쌍)과 노선 전체를 CSV 행으로 만들어 가져오고, 호환판으로 다시 내보내 원래 행과 견준다 (DESIGN §10).
/// ROUND_TRIP=<파일>이면 어긋난 행을 글로 낸다.
final class _Line {
  _Line(this.company, this.name, this.stops, this.closures, this.closed);

  final String company;
  final String name;
  final List<(String, int)> stops;

  /// (시작 역, 끝 역, 폐지일)
  final List<(String, String, String)> closures;
  final bool closed;
}

_Line _parse(Map<String, Object?> json) {
  final stops = [
    for (final row in json['s']! as List<Object?>)
      (((row! as List<Object?>)[0]! as String), (double.parse((row as List<Object?>)[1]! as String) * 1000).round()),
  ];
  var company = json['cn']! as String;
  final title = json['t']! as String;
  final boxed = RegExp('【(.*)】').firstMatch(title)?.group(1);
  var name = boxed ?? title.split(' 営業km').first.split(' ～ ').first;
  if (boxed == null) {
    final cut = name.lastIndexOf(' ');
    if (cut > 0) name = name.substring(0, cut);
  } else if (company.isNotEmpty && name.startsWith('$company ')) {
    name = name.substring(company.length + 1);
  } else if (json['g'] == 'prx') {
    company = name.split(' ').first;
    name = name.substring(company.length + 1);
  }
  final closures = <(String, String, String)>[];
  for (final table in json['h']! as List<Object?>) {
    final rows = (table! as List<Object?>).cast<List<Object?>>();
    if (rows.first.last != '廃止日') continue;
    for (final row in rows.skip(1)) {
      final ends = (row.first! as String).split('～');
      if (ends.length == 2) closures.add((ends[0], ends[1], row.last! as String));
    }
  }
  return _Line(company, name, stops, closures, json['g'] == 'tm');
}

void main() {
  final masterFile = File('../../build/master.sqlite');
  final tables = File('../../data/imports/noritsubushi/lines.json');
  final skip = needsPack([masterFile, tables], '판이나 노리츠부시 표가 없다');

  test('노리츠부시 표의 행은 가져와 다시 내보내도 같은 행이다', () async {
    final dir = masterFile.absolute.parent.path;
    final db = UserDb(openDirect(File(':memory:')));
    await db.customStatement("ATTACH 'file:$dir/names.sqlite?mode=ro&immutable=1' AS names");
    await db.customStatement("ATTACH 'file:$dir/master.sqlite?mode=ro&immutable=1' AS master");
    final network = Network(await NetworkReader(db).read());
    final reader = PackReader(db);
    final matcher = CsvMatcher(network, await reader.importNames());
    final exporter = CsvExporter(network, await reader.exportNames());
    await db.close();

    final lines = [
      for (final row in (jsonDecode(tables.readAsStringSync()) as List<Object?>)) _parse(row! as Map<String, Object?>),
    ];
    final out = StringBuffer('종류\t범위\t날짜\t회사\t노선\t시작\t끝\tkm\t결과\n');
    final counts = <String, Map<String, int>>{};
    final hits = <String, Set<String>>{};
    var n = 0;
    void check(_Line line, int from, int to, String span, String? date) {
      String plain(String name) => name.startsWith('*') ? name.substring(1) : name;
      n++;
      final meters = (line.stops[to].$2 - line.stops[from].$2).abs();
      final row = CsvRide(
        company: line.company,
        line: line.name,
        from: plain(line.stops[from].$1),
        to: plain(line.stops[to].$1),
        meters: meters,
        dateInput: date,
        comment: null,
        raw: '',
      );
      void fail(String kind, String detail) {
        final scope = '${line.closed ? '폐선' : '현행'} $span ${date == null ? '날짜 모름' : '날짜'}';
        (hits[kind] ??= {}).add(line.name);
        ((counts[kind] ??= {})).update(scope, (v) => v + 1, ifAbsent: () => 1);
        out.writeln([kind, '${line.closed ? '폐선' : '현행'} $span', date ?? '', line.company, line.name, line.stops[from].$1, line.stops[to].$1, meters / 1000, detail].join('\t'));
      }

      final result = matcher.match(row);
      if (result is RowMissed) return fail('못 맞춤 ${result.reason.name}', '');
      final matched = result as RowMatched;
      final ride = importedRide(
        ImportRow(row: row, result: matched, rideId: RideId('$n'), state: ImportState.fresh),
        edition: 'e', now: 0, deviceId: 'd', lineLabel: '', fromLabel: '', toLabel: '',
      );
      final derived = RideInterpreter(network).ride(ride);
      if (date != null && derived.date == null) fail('날짜가 빠짐', '${matched.routeId} ${matched.fromNode} ${matched.toNode}');
      final back = exporter.rows(ride);
      final text = back.map((r) => '${r.company}|${r.line}|${r.from}|${r.to}|${r.meters / 1000}').join(' + ');
      if (back.length != 1) return fail('여러 행', text);
      final one = back.single;
      if (one.line != row.line) fail('노선 이름', text);
      // 행에는 방향이 없고, 표식((臨)·【旧】·（旧…）·／)만 다른 이름은 가져올 때 같은 역이다
      bool alike(String a, String b) => importStationKeys(a).any(importStationKeys(b).contains);
      if (one.from != row.from || one.to != row.to) {
        final same = alike(one.from, row.from) && alike(one.to, row.to) || alike(one.from, row.to) && alike(one.to, row.from);
        fail(same ? '역 이름 표식' : '역 이름', text);
      }
      if ((one.meters - meters).abs() >= 50) fail('거리', text);
      if (one.company != row.company && line.company.isNotEmpty && line.company != '旧国鉄・JR各社') fail('회사', text);
    }

    for (final line in lines) {
      final last = line.stops.length - 1;
      bool gone(int at) => line.stops[at].$1.startsWith('*');
      String? closedOn(int from, int to) {
        for (final (a, b, day) in line.closures) {
          final x = line.stops.indexWhere((s) => s.$1 == a), y = line.stops.indexWhere((s) => s.$1 == b);
          if (x >= 0 && y >= 0 && x <= from && to <= y) return dayBefore(day);
        }
        return null;
      }

      for (var at = 0; at < last; at++) {
        check(line, at, at + 1, '이웃', null);
        final day = line.closed ? closedOn(at, at + 1) : (gone(at) || gone(at + 1) ? null : '2026-10-01');
        if (day != null) check(line, at, at + 1, '이웃', day);
      }
      if (last > 1) {
        check(line, 0, last, '전체', null);
        check(line, last, 0, '전체', null);
      }
    }
    if (Platform.environment['ROUND_TRIP'] case final path?) File(path).writeAsStringSync(out.toString());
    // ignore: avoid_print
    print('행 $n');
    for (final kind in counts.keys.toList()..sort()) {
      // ignore: avoid_print
      print('$kind ${counts[kind]!.values.fold(0, (a, b) => a + b)} ${counts[kind]}');
    }
    // 남는 어긋남은 아래뿐이다. 새 노선이 늘면 규칙이나 대응표가 모자란 것이다
    expect(hits['못 맞춤 line'] ?? {}, isEmpty, reason: '대응표에 없는 이름');
    expect(hits['못 맞춤 station'] ?? {}, isEmpty);
    expect(hits['못 맞춤 path'], unorderedEquals(['士幌線']), reason: '서로 다른 방향에만 서는 두 역');
    expect(hits['여러 행'], unorderedEquals(['札沼線', '幌内線']), reason: '국철 때와 JR 때 나뉘어 폐지된 노선의 전체');
    expect(hits['노선 이름'], unorderedEquals(['梅田貨物線 (東海道本線)']), reason: '그날 그 선로로 탈 수 없는 날짜');
    expect(hits['회사'], unorderedEquals(['東横線']), reason: '폐지된 때의 회사명');
    // 표의 이름이 폐지되기 전에 바뀐 옛 이름이다 (日之影는 日ノ影, 伊田·後藤寺는 1982년에 田川伊田·田川後藤寺).
    // 高岡軌道線·福武線은 없어진 자리(【旧】)를 지금 날짜로 적은 행이라 그날 있는 자리가 된다
    expect(hits['역 이름']!.difference({'高千穂線', '田川線', '伊田線', '糸田線', '高岡軌道線', '福武線'}), isEmpty);
    expect(counts['거리']!.values.fold(0, (a, b) => a + b), lessThan(170), reason: '공식 営業キロ와 노리츠부시 표의 차이');
  }, skip: skip, timeout: const Timeout(Duration(minutes: 10)));

  test('우리 구간을 그날의 이름으로 적은 행은 그날의 노선과 역으로 돌아온다', () async {
    final dir = masterFile.absolute.parent.path;
    final db = UserDb(openDirect(File(':memory:')));
    await db.customStatement("ATTACH 'file:$dir/names.sqlite?mode=ro&immutable=1' AS names");
    await db.customStatement("ATTACH 'file:$dir/master.sqlite?mode=ro&immutable=1' AS master");
    final network = Network(await NetworkReader(db).read());
    final reader = PackReader(db, languages: const ['ja']);
    final matcher = CsvMatcher(network, await reader.importNames());
    final exportNames = await reader.exportNames();
    final exporter = CsvExporter(network, exportNames);
    final resolver = RouteResolver(network);
    final interpreter = RideInterpreter(network);
    final public = network.data.nodeGroups.keys.toSet();

    final counts = <String, int>{};
    final misses = <String>{};
    final out = StringBuffer('방식\t종류\t계통\t시작\t끝\t날짜\t행\t결과\n');
    final days = Platform.environment['NAME_TRIP'] == null
        ? const <String?>[null, '1975-06-15', '2012-06-15']
        : const <String?>[null, '1951-06-15', '1975-06-15', '1990-06-15', '2012-06-15', '2026-10-01'];
    var n = 0;
    Future<void> check(String kind, String routeId, String from, String to, String? date, CsvRide row, List<String> want, String line) async {
      n++;
      void fail(String why, String detail) {
        misses.add(routeId);
        counts.update('$kind $why', (v) => v + 1, ifAbsent: () => 1);
        out.writeln([kind, why, routeId, from, to, date ?? '', '${row.company}|${row.line}|${row.from}|${row.to}|${row.meters! / 1000}', detail].join('\t'));
      }

      final result = matcher.match(row);
      if (result is! RowMatched) return fail('못 맞춤', '${(result as RowMissed).reason}');
      final derived = interpreter.ride(importedRide(
        ImportRow(row: row, result: result, rideId: const RideId('x'), state: ImportState.fresh),
        edition: 'e', now: 0, deviceId: 'd', lineLabel: '', fromLabel: '', toLabel: '',
      ));
      final edges = {for (final hit in derived.edges) hit.edge};
      final wanted = {for (final edge in want) network.edges[edge]!.n};
      if (date != null && derived.date == null) return fail('날짜가 빠짐', '${result.routeId} ${result.fromNode} ${result.toNode}');
      if ({result.fromNode, result.toNode}.difference({from, to}).isNotEmpty) return fail('다른 역', '${result.routeId} ${result.fromNode} ${result.toNode}');
      if (edges.length != wanted.length || !edges.containsAll(wanted)) return fail('다른 선로', '${result.routeId} ${result.meters} ${network.metersOf(want)}');
      if (derived.legs.map((leg) => leg.lineId.value).toSet().single != line) fail('다른 노선', '${derived.legs.map((leg) => leg.lineId.value).toSet()} $line');
    }

    for (final route in network.routes.values) {
      final stops = [for (final stop in network.stops(route.id)) if (stop.isStop && (public.isEmpty || public.contains(stop.node))) stop];
      final pairs = {
        for (var at = 0; at + 1 < stops.length; at++)
          for (var next = at + 1; next < stops.length && next <= at + 3; next++)
            if (stops[at].node != stops[next].node) (stops[at].node, stops[next].node),
      };
      for (final (a, b) in pairs) {
        for (final raw in days) {
          final date = raw == null ? null : DateSpan.parse(raw);
          // 정차 틈에는 서지 않은 것이다: 그때의 기록은 나뉜 역의 다른 자리로 읽는다(1957~2019년의 ケーブル八幡宮口는 八幡市)
          bool open(String node) => network.stops(route.id).any((s) =>
              s.node == node && s.isStop && (date == null ? !s.period.ended : stateOfPeriod(date, s.period) == PeriodState.yes && network.stopsOn(route.id, node, date)));
          if (!open(a) || !open(b)) continue;
          final expansion = resolver.record(route.id, a, b, date: date);
          if (!expansion.saved || expansion.demoted || expansion.edges.isEmpty || expansion.legs.length != 1) continue;
          if (expansion.legs.single.routeId != route.id) continue;
          final line = expansion.legs.single.lineId;
          final ride = Ride(
            rideId: const RideId('r'),
            datasetVersion: 'e',
            createdAt: 0,
            updatedAt: 0,
            deviceId: 'd',
            dateInput: raw,
            fromAlighted: false,
            toAlighted: false,
            legs: [RideLeg(seq: 0, lineId: LineId(line), routeId: RouteId(route.id), fromNode: NodeId(a), toNode: NodeId(b), lineLabel: '', fromLabel: '', toLabel: '')],
          );
          final rows = exporter.rows(ride);
          if (rows.length != 1) continue;
          CsvRide csv(CompatRow r, {String? line, String? from, String? to}) => CsvRide(
                company: r.company, line: line ?? r.line, from: from ?? r.from, to: to ?? r.to, meters: r.meters, dateInput: raw, comment: null, raw: '');
          await check('내보낸 행', route.id, a, b, raw, csv(rows.single), expansion.edges, line);
          if (date != null && raw != '2026-10-01') {
            final then = await reader.nodeNames([a, b], lineId: line, routeId: route.id, date: raw);
            await check('그날 이름', route.id, a, b, raw, csv(rows.single, from: then[a], to: then[b]), expansion.edges, line);
          }
        }
      }
    }
    if (Platform.environment['NAME_TRIP'] case final path?) File(path).writeAsStringSync(out.toString());
    await db.close();
    // ignore: avoid_print
    print('행 $n');
    for (final kind in counts.keys.toList()..sort()) {
      // ignore: avoid_print
      print('$kind ${counts[kind]}');
    }
    // 이름도 거리도 같은 길이 둘이라 행만으로는 가를 수 없는 곳
    expect(misses, everyElement(isIn(['r_keishin_line', 'r_kobe_kosoku_line_hanshin', 'r_keio_line_shinsen_shinjuku_sasazuka', 'r_fukuchiyama_line_tsukaguchi_amagasakiko'])));
  }, skip: needsPack([masterFile], '판이 없다'), timeout: const Timeout(Duration(minutes: 20)));
}
