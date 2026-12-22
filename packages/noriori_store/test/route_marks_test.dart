import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'support.dart';

/// 팩의 식별 색 표(`line_color`·`service_color`, 스키마 6·7)를 읽는 쪽. 구간 열 NULL은 노선 전체, hex는 정수 색,
/// 구간 행은 그 계통의 순번으로 칸 단위로 고른다 (docs/research/v1.1.0-route-display-design.md §6.4·§7.1).
void main() {
  late Directory scratch;

  setUp(() {
    scratch = Directory.systemTemp.createTempSync('marks');
    addTearDown(() => scratch.deleteSync(recursive: true));
  });

  test('두 표를 읽어 그날·구간 단위로 고른다', () async {
    final pack = emptyPack(scratch, master: (db) {
      for (final (seq, node) in ['n_a', 'n_b', 'n_c'].indexed) {
        putRow(db, 'route_stop', {
          'route_id': 'r_a',
          'seq': seq,
          'node_id': node,
          'km_cum': seq.toDouble(),
          'is_stop': 1,
          'is_end_point': seq == 0 || seq == 2 ? 1 : 0,
          'km_estimated': 0,
          ...period6('1900-01-01'),
        });
      }
      void line(Map<String, Object?> row) => putRow(db, 'line_color', {'badge': 0, ...row});
      line({'line_id': 'l_a', ...period6(null, '2018-03-17'), 'hex': '0072BC'});
      line({'line_id': 'l_a', ...period6('2018-03-17'), 'hex': '0073BC', 'code': 'A', 'shape': '{"frame":"square","style":"fill"}'});
      line({'line_id': 'l_a', 'route_id': 'r_a', 'from_node': 'n_b', 'to_node': 'n_c', ...period6(null), 'hex': 'F15A22', 'code': 'B'});
      putRow(db, 'service_color', {'service_id': 's_wide', ...period6(null), 'wide': 1});
      putRow(db, 'service_color', {'service_id': 's_a', ...period6(null), 'hex': '00BFFF', 'code': 'JK', 'wide': 0});
    });
    final db = await attachPack(pack);
    addTearDown(db.close);
    final reader = PackReader(db);
    final marks = await reader.routeMarks();
    expect(identical(marks, await reader.routeMarks()), isTrue, reason: 'DB마다 한 번 읽는다');

    expect(marks.line('l_a', day: '2000-01-01')!.color, 0x0072BC);
    final now = marks.line('l_a')!;
    expect((now.color, now.code, now.shape, now.isSection), (0x0073BC, 'A', '{"frame":"square","style":"fill"}', false));
    expect(marks.lineOver('l_a', routeId: 'r_a', from: 'n_c', to: 'n_b').single.code, 'B');
    expect([for (final m in marks.lineOver('l_a', routeId: 'r_a', from: 'n_a', to: 'n_c')) m.code], ['A', 'B']);
    expect(marks.lineOver('l_a', routeId: 'r_a', from: 'n_a', to: 'n_c', day: '2000-01-01').first.code, isNull);

    expect(marks.service('s_a')!.code, 'JK');
    expect(marks.service('s_wide')!.color, isNull);
    expect(marks.wide('s_wide'), isTrue);
    expect(marks.wide('s_a'), isFalse);
  });

  test('빈 팩은 빈 표', () async {
    final db = await attachPack(emptyPack(scratch));
    addTearDown(db.close);
    expect((await PackReader(db).routeMarks()).isEmpty, isTrue);
  });

  group('실제 판', () {
    final master = File('../../build/master.sqlite');
    final skip = needsPack([master], '판이 없다');
    late UserDb db;
    late RouteMarks marks;

    setUpAll(() async {
      if (skip != null) return;
      db = UserDb(openDirect(File(':memory:')));
      await db.customStatement("ATTACH 'file:${master.absolute.path}?mode=ro&immutable=1' AS master");
      marks = await PackReader(db).routeMarks();
    });

    tearDownAll(() async {
      if (skip == null) await db.close();
    });

    test('노선 색은 Wikidata 사본 값이다 (東北本線 3CB371, 山手線 9ACD32)', () {
      expect(marks.line('l_tohoku_main_line')!.color, 0x3CB371);
      expect(marks.line('l_yamanote_line')!.color, 0x9ACD32);
      expect(marks.lineOver('l_tohoku_main_line', routeId: 'r_tohoku_main_line', from: 'n_tokyo', to: 'n_ueno').single.color, 0x3CB371);
    }, skip: skip);

    test('운영사 항목 색(函館市企業局交通部)·색이 둘인 항목(成田線)은 받지 않는다', () {
      // 函館市電은 기호(DY)만 확인했다. 색은 비어 있다
      expect(marks.line('l_yunokawa_line', day: '2026-12-01')!.code, 'DY');
      expect(marks.line('l_yunokawa_line', day: '2026-12-01')!.color, isNull);
      expect(marks.line('l_yunokawa_line', day: '1990-01-01'), isNull);
      expect(marks.line('l_narita_line'), isNull);
    }, skip: skip);

    test('노선 기호는 들인 날부터: 그 앞은 색만, 바뀐 날이 범위면 그 사이도 색만', () {
      String? code(String line, String day) => marks.line(line, day: day)!.code;
      expect((code('l_ginza_line', '2004-03-31'), code('l_ginza_line', '2004-04-01')), (null, 'G'));
      // 丸ノ内線 分岐線: 2004-04-01 m, 2016년 11월에 Mb
      const branch = 'l_marunouchi_line_honancho_branch';
      expect([for (final day in ['2004-03-31', '2010-01-01', '2016-11-15', '2016-11-30']) code(branch, day)], [null, 'm', null, 'Mb']);
      // 松戸線: 新京成 때 SL, 2025-04-01부터 KS
      expect((code('l_matsudo_line', '2025-03-31'), code('l_matsudo_line', '2025-04-01')), ('SL', 'KS'));
      // 시작을 모르는 기호는 확인한 날부터만 (湘南モノレール SMR)
      expect((code('l_enoshima_line_shonan_monorail', '2020-01-01'), code('l_enoshima_line_shonan_monorail', '2026-12-14')), (null, 'SMR'));
    }, skip: skip);

    test('기호 바탕이 노선 색과 다르면 둘 다 둔다 (道南いさりび鉄道線: 노선 EEAA15, 배지 1734B4)', () {
      final isaribi = marks.line('l_donan_isaribi_railway_line', day: '2026-12-01')!;
      expect((isaribi.color, isaribi.code), (0xEEAA15, 'sh'));
      expect(isaribi.shape, contains('"fill":"1734B4"'));
    }, skip: skip);

    test('기호가 일부 구간뿐인 계통은 그 구간에서만 기호 (予土線 窪川–宇和島, 번호는 若井부터)', () {
      expect(marks.service('s_yodo_kubokawa_uwajima', day: '2026-12-01'), isNull);
      expect(marks.serviceOver('s_yodo_kubokawa_uwajima', routeId: 'r_yodo_line', from: 'n_wakai', to: 'n_kita_uwajima', day: '2026-12-01').single.code, 'G');
    }, skip: skip);

    test('운행 계통 색·기호 (上野東京ライン, 京浜東北線 JK, 넓은 계통 中央東線)', () {
      expect(marks.service('s_ueno_tokyo')!.color, 0x91278F);
      expect(marks.service('s_keihin_tohoku')!.color, 0x00A7E3);
      expect(marks.service('s_keihin_tohoku')!.code, 'JK');
      expect(marks.wide('s_keihin_tohoku'), isFalse);
      expect(marks.wide('s_chuo_east'), isTrue);
    }, skip: skip);
  });
}
