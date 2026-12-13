import 'dart:io';

import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'support.dart';

/// 계통 한정 이름·표식(names.name_route·stop_mark_route)은 그 계통 화면에만 나온다. 판이 없으면 건너뛴다.
void main() {
  final master = File('../../build/master.sqlite');
  final names = File('../../build/names.sqlite');
  final skip = needsPack([master, names], '판이 없다');
  const line = 'l_fukuchiyama_line';
  const port = 'r_fukuchiyama_line_tsukaguchi_amagasakiko';
  late UserDb db;
  late PackReader reader;

  setUpAll(() async {
    if (skip != null) return;
    db = UserDb(openDirect(File(':memory:')));
    await db.customStatement("ATTACH 'file:${master.absolute.path}?mode=ro&immutable=1' AS master");
    await db.customStatement("ATTACH 'file:${names.absolute.path}?mode=ro&immutable=1' AS names");
    reader = PackReader(db);
  });
  tearDownAll(() async {
    if (skip == null) await db.close();
  });

  test('尼崎港線 계통에서만 尼崎가 옛 臨時乗降場 표식을 단다', () async {
    expect(await reader.pastTempMarks(['n_amagasaki'], line, routeId: port), {'n_amagasaki': 'rinji'});
    expect(await reader.pastTempMarks(['n_amagasaki'], line), isEmpty);
    expect(await reader.pastTempMarks(['n_amagasaki'], line, routeId: 'r_fukuchiyama_line'), isEmpty);
  }, skip: skip);

  test('그날의 계통 한정 이름이 노선 이름보다 먼저다 (尼崎港線 1960년 尼崎乗降場)', () async {
    Future<String?> on(String? route) async =>
        (await reader.nodeNames(['n_amagasaki'], lineId: line, routeId: route, date: '1960-01-01', languages: const ['ja']))['n_amagasaki'];
    // 표식 기간 이름은 표식 행 이름의 꼬리(乗降場)를 따른다 (11회차 S1, 4회차 chugoku_shikoku_1-008)
    expect(await on(port), '尼崎乗降場');
    expect(await on(null), '尼崎');
    expect(await on('r_fukuchiyama_line'), '尼崎');
  }, skip: skip);

  test('仮·臨인 채로 문을 닫아 날짜 모름 이름에 표시가 이미 있는 역은 작은 표식을 또 달지 않는다 (10-2회차 C3)', () async {
    // （臨）白木海水浴場 「臨」, 心岳寺仮乗降場 「仮」처럼 두 번 보였다
    expect(await reader.pastTempMarks(['n_shirakikaisuiyokujo'], 'l_betsudai_line'), isEmpty);
    expect(await reader.pastTempMarks(['n_shingakuji', 'n_kajikawa'], 'l_nippo_main_line'), isEmpty);
    expect(await reader.pastTempMarks(['n_kajikawa'], 'l_uetsu_main_line'), isEmpty);
    // 영어판도 이름이 일본어 표시를 따라 「Shingakuji (temp.)」라 표식을 달지 않는다
    expect(await PackReader(db, languages: const ['en']).pastTempMarks(['n_shingakuji'], 'l_nippo_main_line'), isEmpty);
  }, skip: skip);

  test('정식 역으로 오른 역은 옛 仮·臨 표식을 달지 않는다 (DESIGN §9.1.2, 10-2회차 C3 나머지)', () async {
    // 佐志生 仮乗降場 → 1947 역, 阿部山公園 臨時駅 1987-03 → 1987-04 역. 지금도 서는 정식 역이다
    expect(await reader.pastTempMarks(['n_sashiu', 'n_abeyamakoen', 'n_shingakuji'], 'l_nippo_main_line'), isEmpty);
    // 오른 뒤 문을 닫은 역도 같다(정식 역으로 끝났다)
    final closedAfter = await db.customSelect(
      "SELECT m.node_id, m.line_id FROM names.stop_mark m JOIN master.route r ON r.line_id = m.line_id "
      "JOIN master.route_stop s ON s.route_id = r.id AND s.node_id = m.node_id AND s.is_stop = 1 "
      "WHERE m.valid_to <> 'ongoing' AND s.valid_to <> 'ongoing' AND s.valid_to_hi > m.valid_to_hi "
      "AND m.node_id NOT IN (SELECT node_id FROM names.stop_mark x WHERE x.line_id = m.line_id AND x.valid_to = 'ongoing')",
    ).get();
    expect(closedAfter, isNotEmpty);
    for (final row in closedAfter.take(40)) {
      final (node, line) = (row.read<String>('node_id'), row.read<String>('line_id'));
      expect(await reader.pastTempMarks([node], line), isEmpty, reason: '$line $node');
    }
    // 仮·臨인 채로 그 노선의 정차가 끝났는데(이관·신호장 격하·폐지) 날짜 모름 이름이 표시 없는 다른 이름이면 단다
    expect(await reader.pastTempMarks(['n_okinami', 'n_koiji'], 'l_noto_line'), {'n_okinami': 'rinji', 'n_koiji': 'rinji'});
    expect(await reader.pastTempMarks(['n_kamikoshi'], 'l_sekihoku_main_line'), {'n_kamikoshi': 'kari'});
    // 끝난 날이 「1954-08..1954-12」처럼 넓으면 상한으로 견준다. 같은 폭의 정차는 오른 것이 아니다
    expect(await reader.pastTempMarks(['n_totorokaisuiyokujo'], 'l_nippo_main_line'), {'n_totorokaisuiyokujo': 'kari'});
    // 그 노선(会津線)에서 끝났고 뒤의 정차는 다른 노선(会津鉄道)이다
    expect(await reader.pastTempMarks(['n_to_no_hetsuri'], 'l_aizu_line'), {'n_to_no_hetsuri': 'kari'});
  }, skip: skip);

  test('전국: 작은 표식은 仮·臨인 채로 정차가 끝났고 날짜 모름 이름에 표시가 없는 역에만 단다 (10-2회차 C3)', () async {
    final ja = PackReader(db, languages: const ['ja']);
    final en = PackReader(db, languages: const ['en']);
    final rows = await db.customSelect('SELECT node_id, line_id, valid_to FROM names.stop_mark').get();
    final byLine = <String, Set<String>>{};
    final now = <String>{};
    for (final row in rows) {
      final line = row.read<String>('line_id'), node = row.read<String>('node_id');
      (byLine[line] ??= {}).add(node);
      if (row.read<String>('valid_to') == 'ongoing') now.add('$line|$node');
    }
    final marked = RegExp(r'^[(（]臨[)）]|(仮乗降場|臨時乗降場|乗降場|仮停車場|仮駅|臨時駅)$');
    // 표식이 끝난 뒤에도 그 노선에서 서면 정식 역으로 오른 것이다(끝난 날은 상한끼리 견준다)
    final ends = <String, String>{};
    for (final row in await db.customSelect('SELECT node_id, line_id, max(valid_to_hi) AS hi FROM names.stop_mark GROUP BY node_id, line_id').get()) {
      ends['${row.read<String>('line_id')}|${row.read<String>('node_id')}'] = row.read<String>('hi');
    }
    final promoted = <String>{};
    for (final row in await db.customSelect(
      'SELECT s.node_id, r.line_id, s.valid_to_hi FROM master.route_stop s JOIN master.route r ON r.id = s.route_id WHERE s.is_stop = 1',
    ).get()) {
      final key = '${row.read<String>('line_id')}|${row.read<String>('node_id')}';
      final end = ends[key];
      if (end != null && row.read<String>('valid_to_hi').compareTo(end) > 0) promoted.add(key);
    }
    var inName = 0, up = 0;
    final kept = <String>{};
    for (final MapEntry(key: line, value: nodes) in byLine.entries) {
      final marks = await ja.pastTempMarks(nodes, line);
      final names = await ja.nodeNames(nodes, lineId: line, languages: const ['ja']);
      final english = await en.nodeNames(marks.keys, lineId: line, languages: const ['en']);
      for (final node in nodes) {
        if (now.contains('$line|$node')) continue;
        final shown = names[node]!;
        if (marks.containsKey(node)) {
          kept.add('$line|$node');
          expect(promoted.contains('$line|$node'), isFalse, reason: '$line $node 정식 역으로 올랐다');
          expect(marked.hasMatch(shown), isFalse, reason: '$line $node $shown');
          expect(english[node], isNot(endsWith('(temp.)')), reason: '$line $node');
          expect(english[node], isNot(endsWith('(seasonal)')), reason: '$line $node');
        } else if (promoted.contains('$line|$node')) {
          up++;
        } else {
          inName++;
          expect(marked.hasMatch(shown), isTrue, reason: '$line $node $shown 표식이 빠졌다');
        }
      }
    }
    // 판 2026-12-04.16: 이름에 표시 151, 정식 역으로 오름 267, 남은 7(노선 표식. 계통 표식 尼崎는 위 시험)
    expect(inName, greaterThan(100));
    expect(up, greaterThan(200));
    expect(kept, {
      'l_nippo_main_line|n_totorokaisuiyokujo',
      'l_sekihoku_main_line|n_kamikoshi',
      'l_aizu_line|n_to_no_hetsuri',
      'l_kashima_rinko_line|n_kashima_soccer_stadium_kashima_rinkai',
      'l_toyamako_line|n_keirinjomae_toyama_chiho',
      'l_noto_line|n_koiji',
      'l_noto_line|n_okinami',
    });
  }, skip: skip);
}
