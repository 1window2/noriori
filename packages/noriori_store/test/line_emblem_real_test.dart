import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'support.dart';

/// 실제 판의 노선 기호 그림: 갈래, 들인 날, 법적 노선과 계통 (docs/research/v1.1.0-line-emblems.md).
void main() {
  final master = File('../../build/master.sqlite');
  final names = File('../../build/names.sqlite');
  final skip = needsPack([master, names], '판이 없다');
  late UserDb db;
  late RouteMarks marks;

  setUpAll(() async {
    if (skip != null) return;
    db = UserDb(openDirect(File(':memory:')));
    await db.customStatement("ATTACH 'file:${master.absolute.path}?mode=ro&immutable=1' AS master");
    await db.customStatement("ATTACH 'file:${names.absolute.path}?mode=ro&immutable=1' AS names");
    marks = await PackReader(db).routeMarks();
  });
  tearDownAll(() async {
    if (skip == null) await db.close();
  });

  test('갈래: 東京メトロ는 운영사 파일이 실렸으면 그 파일과 오릴 원, 아니면 벡터. 둘레 흰 원은 어느 쪽이든 같다', () {
    final ginza = marks.line('l_ginza_line')!.emblem!;
    expect(ginza.show, ginza.official == null ? EmblemShow.vector : EmblemShow.official);
    expect(ginza.circle == null, ginza.official == null);
    expect((ginza.vector, ginza.rim), ('o_tokyo_metro/G', 0.054));
    expect(marks.line('l_midosuji_line')!.emblem!.show, EmblemShow.vector);
    expect(marks.line('l_higashiyama_line')!.emblem!.vector, 'o_nagoya/H_disc');
  }, skip: skip);

  test('들인 날 앞에는 그림이 없다', () {
    expect(marks.line('l_ginza_line', day: '2004-03-31')?.emblem, isNull);
    expect(marks.line('l_ginza_line', day: '2004-04-01')?.emblem, isNotNull);
    expect(marks.service('s_yamanote_loop', day: '2016-07-31')?.emblem, isNull);
    expect(marks.service('s_yamanote_loop', day: '2016-10-01')?.emblem?.id, 'jr_east_JY');
    expect(marks.line('l_midosuji_line', day: '2004-06-30')?.emblem, isNull);
  }, skip: skip);

  test('그림이 붙은 행의 글자는 그림의 글자다. 글자 없는 행은 글자 없는 그림(신칸센)뿐이다', () async {
    final rows = await db.customSelect('SELECT count(*) AS n FROM master.line_mark l JOIN master.emblem e ON e.id = l.emblem WHERE l.code IS NOT e.code').getSingle();
    expect(rows.read<int>('n'), 0);
    final textless = await db.customSelect('SELECT DISTINCT line_id FROM master.line_mark WHERE emblem IS NOT NULL AND code IS NULL').get();
    expect({for (final row in textless) row.read<String>('line_id')}, {
      'l_tokaido_shinkansen', 'l_sanyo_shinkansen', 'l_tohoku_shinkansen', 'l_joetsu_shinkansen', //
      'l_hokuriku_shinkansen', 'l_hokkaido_shinkansen', 'l_kyushu_shinkansen', 'l_nishi_kyushu_shinkansen', //
      'l_keishin_line', 'l_ishiyama_sakamoto_line',
    });
  }, skip: skip);

  test('신칸센: 글자 없이 그림만 있고, 北陸新幹線은 上越妙高에서 그림이 갈린다', () {
    final row = marks.line('l_tokaido_shinkansen', day: '2026-11-20')!;
    expect((row.code, row.emblem?.id, row.hasMark), (null, 'jr_central_shinkansen', true));
    String? over(String from, String to) =>
        marks.badgeOver(lineId: 'l_hokuriku_shinkansen', routeId: 'r_hokuriku_shinkansen', from: from, to: to, day: '2026-11-20')?.emblem?.id;
    expect(over('n_nagano', 'n_takasaki'), 'jr_east_shinkansen');
    expect(over('n_toyama', 'n_kanazawa'), 'jr_west_shinkansen');
    expect(over('n_nagano', 'n_toyama'), isNull, reason: '두 그림에 걸친 구간');
  }, skip: skip);
}
