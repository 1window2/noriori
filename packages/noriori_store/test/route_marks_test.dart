import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'support.dart';

/// 팩의 기호 표(`line_color`·`service_color`)와 색 표(`line_hue`·`service_hue`·`line_own_hue`)를 읽는 쪽. 기호 행의 구간 열 NULL은 노선 전체이고,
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
      line({'line_id': 'l_a', ...period6(null, '2018-03-17')});
      line({'line_id': 'l_a', ...period6('2018-03-17'), 'code': 'A', 'shape': '{"frame":"square","style":"fill"}'});
      line({'line_id': 'l_a', 'route_id': 'r_a', 'from_node': 'n_b', 'to_node': 'n_c', ...period6(null), 'code': 'B'});
      putRow(db, 'service_color', {'service_id': 's_wide', ...period6(null), 'wide': 1});
      putRow(db, 'service_color', {'service_id': 's_a', ...period6(null), 'code': 'JK', 'wide': 0});
      void hue(String from, String to, String? color, Map<String, Object?> period) => putRow(db, 'line_hue',
          {'line_id': 'l_a', 'route_id': 'r_a', 'from_node': from, 'to_node': to, 'hex': color, ...period});
      hue('n_a', 'n_c', null, period6(null, '2018-03-17'));
      hue('n_a', 'n_b', '0073BC', period6('2018-03-17'));
      hue('n_b', 'n_c', 'F15A22', period6('2018-03-17'));
      putRow(db, 'service_hue', {'service_id': 's_a', 'hex': '00BFFF', ...period6(null)});
      putRow(db, 'line_own_hue', {'line_id': 'l_a', 'hex': '0072BC', ...period6('2018-03-17')});
    });
    final db = await attachPack(pack);
    addTearDown(db.close);
    final reader = PackReader(db);
    final marks = await reader.routeMarks();
    expect(identical(marks, await reader.routeMarks()), isTrue, reason: 'DB마다 한 번 읽는다');

    final now = marks.line('l_a')!;
    expect((now.code, now.shape, now.isSection), ('A', '{"frame":"square","style":"fill"}', false));
    expect(marks.lineOver('l_a', routeId: 'r_a', from: 'n_c', to: 'n_b').single.code, 'B');
    expect([for (final m in marks.lineOver('l_a', routeId: 'r_a', from: 'n_a', to: 'n_c')) m.code], ['A', 'B']);
    expect(marks.lineOver('l_a', routeId: 'r_a', from: 'n_a', to: 'n_c', day: '2000-01-01').first.code, isNull);

    expect(marks.service('s_a')!.code, 'JK');
    final hues = marks.hues;
    expect([hues.cell('r_a', 0), hues.cell('r_a', 1)], [0x0073BC, 0xF15A22]);
    expect([hues.cell('r_a', 0, day: '2018-03-16'), hues.cell('r_a', 0, day: '2018-03-17')], [null, 0x0073BC]);
    expect([hues.service('s_a'), hues.service('s_wide'), hues.whole('l_a'), hues.whole('l_a', day: '2000-01-01')], [0x00BFFF, null, 0x0072BC, null]);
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

    test('노선 기호는 들인 날부터: 그 앞은 기호가 없고, 바뀐 날이 범위면 그 사이도 없다', () {
      String? code(String line, String day) => marks.line(line, day: day)?.code;
      expect((code('l_ginza_line', '2004-03-31'), code('l_ginza_line', '2004-04-01')), (null, 'G'));
      // 丸ノ内線 分岐線: 2004-04-01 m, 2016년 11월에 Mb
      const branch = 'l_marunouchi_line_honancho_branch';
      expect([for (final day in ['2004-03-31', '2010-01-01', '2016-11-15', '2016-11-30']) code(branch, day)], [null, 'm', null, 'Mb']);
      // 松戸線: 新京成 때 SL, 2025-04-01부터 KS
      expect((code('l_matsudo_line', '2025-03-31'), code('l_matsudo_line', '2025-04-01')), ('SL', 'KS'));
      // 시작을 모르는 기호는 확인한 날부터만 (湘南モノレール SMR)
      expect((code('l_enoshima_line_shonan_monorail', '2020-01-01'), code('l_enoshima_line_shonan_monorail', '2026-12-14')), (null, 'SMR'));
    }, skip: skip);

    test('기호 바탕이 노선 색과 다르면 기호 꼴이 바탕 색을 가진다 (道南いさりび鉄道線)', () {
      final isaribi = marks.line('l_donan_isaribi_railway_line', day: '2026-12-01')!;
      expect(isaribi.code, 'sh');
      expect(isaribi.shape, contains('"fill":"1734B4"'));
    }, skip: skip);

    test('기호가 일부 구간뿐인 계통은 그 구간에서만 기호 (予土線 窪川–宇和島, 번호는 若井부터)', () {
      expect(marks.service('s_yodo_kubokawa_uwajima', day: '2026-12-01')?.code, isNull);
      expect(marks.serviceOver('s_yodo_kubokawa_uwajima', routeId: 'r_yodo_line', from: 'n_wakai', to: 'n_kita_uwajima', day: '2026-12-01').single.code, 'G');
    }, skip: skip);

    test('운행 계통 기호 (京浜東北線 JK, 넓은 계통 常磐線)', () {
      expect(marks.service('s_keihin_tohoku')!.code, 'JK');
      expect(marks.wide('s_keihin_tohoku'), isFalse);
      expect(marks.wide('s_joban'), isTrue);
    }, skip: skip);
  });
}
