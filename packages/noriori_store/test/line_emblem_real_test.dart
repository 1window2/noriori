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

  test('그림이 붙은 행에는 기호가 있다', () async {
    final rows = await db.customSelect('SELECT count(*) AS n FROM master.line_color WHERE emblem IS NOT NULL AND code IS NULL').getSingle();
    expect(rows.read<int>('n'), 0);
  }, skip: skip);
}
