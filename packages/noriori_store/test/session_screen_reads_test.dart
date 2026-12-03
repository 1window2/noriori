import 'dart:io';

import 'package:drift/drift.dart' show ApplyInterceptor, QueryExecutor, QueryInterceptor;
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

// 노선 화면 하나가 팩을 읽는 횟수 (9회차 앱 2차 점검 B01·B08).
// 연결 표는 날짜와 무관한데 그날·오늘·날짜 모름마다 다시 읽었고, 표가 있는지도 그때마다 물었다.

/// 보낸 SELECT를 문장과 값으로 센다.
final class _Reads extends QueryInterceptor {
  final sent = <String, int>{};

  @override
  Future<List<Map<String, Object?>>> runSelect(QueryExecutor executor, String statement, List<Object?> args) {
    final key = '$statement | ${args.join(',')}';
    sent[key] = (sent[key] ?? 0) + 1;
    return super.runSelect(executor, statement, args);
  }
}

void main() {
  final master = File('../../build/master.sqlite');
  final names = File('../../build/names.sqlite');
  final skip = master.existsSync() && names.existsSync() ? null : '판이 없다';
  const today = '2026-12-01';

  late UserDb db;
  late _Reads reads;
  late PackReader reader;
  late Network network;

  setUpAll(() async {
    if (skip != null) return;
    reads = _Reads();
    db = UserDb(openDirect(File(':memory:')).interceptWith(reads));
    await db.customStatement("ATTACH 'file:${master.absolute.path}?mode=ro&immutable=1' AS master");
    await db.customStatement("ATTACH 'file:${names.absolute.path}?mode=ro&immutable=1' AS names");
    reader = PackReader(db);
    network = Network(await NetworkReader(db).read());
  });

  tearDownAll(() async {
    if (skip == null) await db.close();
  });

  test('노선 화면은 계통의 연결 표를 한 번씩만 읽고, 표가 있는지는 세션에 한 번만 묻는다', () async {
    final screens = SessionScreenBuilder(network, reader, DisplayRules(network, today: today));
    // 계통이 가장 많은 노선
    final byLine = <String, int>{};
    for (final route in network.routes.values) {
      byLine[route.lineId] = (byLine[route.lineId] ?? 0) + 1;
    }
    final line = (byLine.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key;
    expect(byLine[line], greaterThan(5));
    reads.sent.clear();
    await screens.build(line, date: DateSpan.parse('1975-06-15'), options: const DisplayOptions());
    final links = {
      for (final MapEntry(:key, :value) in reads.sent.entries)
        if (key.contains('FROM master.route_link WHERE') || key.contains('master.route_stop_carryover WHERE') || key.contains('master.route_link_reverse WHERE')) key: value,
    };
    expect(links, isNotEmpty);
    expect(links.values.toSet(), {1}, reason: '같은 계통의 연결을 두 번 읽지 않는다');
    final probes = {
      for (final MapEntry(:key, :value) in reads.sent.entries)
        if (key.contains('sqlite_master') || key.contains('pragma_table_info')) key: value,
    };
    expect(probes.values.every((count) => count == 1), isTrue, reason: '$probes');
    // 다른 날짜로 다시 그려도 표가 있는지는 다시 묻지 않는다
    reads.sent.clear();
    await screens.build(line, date: null, options: const DisplayOptions());
    expect(reads.sent.keys.where((key) => key.contains('sqlite_master') || key.contains('pragma_table_info')), isEmpty);
    // 언어가 달라 새로 만든 읽기 객체도 같은 답을 쓴다
    await SessionScreenBuilder(network, PackReader(db, languages: PackReader.englishFirst), DisplayRules(network, today: today))
        .build(line, date: null, options: const DisplayOptions());
    expect(reads.sent.keys.where((key) => key.contains('sqlite_master') || key.contains('pragma_table_info')), isEmpty);
  }, skip: skip);

  test('여러 물음의 역 이름을 한 문장으로 읽어도 물음마다 읽은 것과 같다', () async {
    // 노선 300개의 본선 양 끝 역을 그 노선·날짜로 묻는다. 날짜는 물음마다 다르게 섞는다
    const days = [null, '1965-04-01', '1987-03-31', '2010-10-10'];
    final asks = <({Iterable<String> ids, String? lineId, String? date})>[];
    for (final route in network.routes.values) {
      if (asks.length == 300) break;
      final stops = network.stops(route.id);
      if (stops.length < 2) continue;
      asks.add((ids: [stops.first.node, stops.last.node], lineId: route.lineId, date: days[asks.length % days.length]));
    }
    expect(asks, hasLength(300));
    for (final languages in [PackReader.koreanFirst, PackReader.englishFirst, PackReader.japaneseFirst]) {
      final one = PackReader(db, languages: languages);
      reads.sent.clear();
      final together = await one.nodeNamesFor(asks);
      expect(reads.sent.values.fold(0, (sum, count) => sum + count), lessThanOrEqualTo(2), reason: '역 600개는 500개씩 2문장');
      expect(together, hasLength(asks.length));
      for (var i = 0; i < asks.length; i++) {
        expect(together[i], await one.nodeNames(asks[i].ids, lineId: asks[i].lineId, date: asks[i].date), reason: '$i번째 물음 ${asks[i]}');
      }
    }
    expect(await reader.nodeNamesFor(const []), isEmpty);
  }, skip: skip);
}
