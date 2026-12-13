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
    // (臨)白木海水浴場 「臨」, 心岳寺仮乗降場 「仮」처럼 두 번 보였다
    expect(await reader.pastTempMarks(['n_shirakikaisuiyokujo'], 'l_betsudai_line'), isEmpty);
    expect(await reader.pastTempMarks(['n_shingakuji', 'n_kajikawa'], 'l_nippo_main_line'), isEmpty);
    expect(await reader.pastTempMarks(['n_kajikawa'], 'l_uetsu_main_line'), isEmpty);
    // 영어판도 이름이 일본어 표시를 따라 「Shingakuji (temp.)」라 표식을 달지 않는다
    expect(await PackReader(db, languages: const ['en']).pastTempMarks(['n_shingakuji'], 'l_nippo_main_line'), isEmpty);
    // 나중에 정식 역이 된 역은 이름에 표시가 없어 그대로 단다
    expect(
      await reader.pastTempMarks(['n_sashiu', 'n_abeyamakoen', 'n_shingakuji'], 'l_nippo_main_line'),
      {'n_sashiu': 'kari', 'n_abeyamakoen': 'rinji'},
    );
  }, skip: skip);

  test('전국: 작은 표식을 다는 역의 날짜 모름 이름에는 仮·臨 표시가 없고, 표시가 없는 옛 仮·臨 역은 모두 표식을 단다 (10-2회차 C3)', () async {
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
    final marked = RegExp(r'^\(臨\)|(仮乗降場|臨時乗降場|乗降場|仮停車場|仮駅|臨時駅)$');
    var kept = 0, dropped = 0;
    for (final MapEntry(key: line, value: nodes) in byLine.entries) {
      final marks = await ja.pastTempMarks(nodes, line);
      final names = await ja.nodeNames(nodes, lineId: line, languages: const ['ja']);
      final english = await en.nodeNames(marks.keys, lineId: line, languages: const ['en']);
      for (final node in nodes) {
        if (now.contains('$line|$node')) continue;
        final shown = names[node]!;
        if (marks.containsKey(node)) {
          kept++;
          expect(marked.hasMatch(shown), isFalse, reason: '$line $node $shown');
          expect(english[node], isNot(endsWith('(temp.)')), reason: '$line $node');
          expect(english[node], isNot(endsWith('(seasonal)')), reason: '$line $node');
        } else {
          dropped++;
          expect(marked.hasMatch(shown), isTrue, reason: '$line $node $shown 표식이 빠졌다');
        }
      }
    }
    expect(kept, greaterThan(0));
    expect(dropped, greaterThan(0));
  }, skip: skip);
}
