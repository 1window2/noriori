import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'support.dart';

/// 끝 역 스위치백 직통 표식 기간(route_link_reverse)을 이음에 붙여 읽는다 (11회차 S3).
void main() {
  Future<List<SelectorLink>> read(({String master, String names}) pack, String route) async {
    final db = await attachPack(pack);
    try {
      return await PackReader(db).routeLinks(route);
    } finally {
      await db.close();
    }
  }

  ({String master, String names}) pack({required bool withReverse}) {
    final dir = Directory.systemTemp.createTempSync('reverse');
    addTearDown(() => dir.deleteSync(recursive: true));
    return emptyPack(
      dir,
      master: (db) {
        void link(int seq, String line, String kind, String next, String terminal, String? from) => putRow(db, 'route_link', {
              'route_id': 'r_a',
              'seq': seq,
              'other_line_id': line,
              'kind': kind,
              'at_edge': 0,
              'next_stop_node': next,
              'terminal_node': terminal,
              ...period6(from),
              // 연결의 시작 원문은 비지 않는다. 모르는 시작은 범위로 적는다
              'valid_from': from ?? '[..1950-01-01]',
            });
        // 한 이음(1950~)에 표식 기간은 1959~2018뿐이다. 다른 줄은 표식이 없다
        link(0, 'l_b', 'continue', 'n_x', 'n_y', '1950-08-24');
        link(3, 'l_c', 'continue', 'n_z', 'n_z', null);
        link(3, 'l_b', 'transfer', 'n_x', 'n_y', null);
        if (withReverse) {
          putRow(db, 'route_link_reverse', {'route_id': 'r_a', 'seq': 0, 'other_line_id': 'l_b', 'next_stop_node': 'n_x', ...period6('1959-12-12', '2018-03-17')});
        }
      },
    );
  }

  test('표식 기간이 걸린 끝 이어짐만 표식이고, 그날 기간 밖이면 없다', () async {
    final links = await read(pack(withReverse: true), 'r_a');
    final marked = links.singleWhere((link) => link.reverseSpans.isNotEmpty);
    expect(marked.otherLineId, 'l_b');
    expect(marked.kind, 'continue');
    expect(reverseOn(marked, null), ReverseState.used);
    expect(reverseOn(marked, DateSpan.parse('1970-06-01')), ReverseState.used);
    expect(reverseOn(marked, DateSpan.parse('2026-11-16')), isNull);
    expect(reverseOn(marked, DateSpan.parse('1955-06-01')), isNull);
  });

  test('끝나지 않은 표식 기간이면 지금 직통이다', () {
    const link = SelectorLink(
      seq: 0,
      kind: 'continue',
      otherLineId: 'l_b',
      otherRouteId: null,
      validFromLo: '1950-08-24',
      validToHi: DateSpan.maxDate,
      reverseSpans: [ReverseSpan(NetPeriod.fromRow(fromLo: '1950-08-24', fromHi: '1950-08-24', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate))],
    );
    expect(reverseOn(link, null), ReverseState.now);
    expect(reverseOn(link, DateSpan.parse('2026-11-16')), ReverseState.now);
  });

  test('표식 기간이 없는 계통은 표식이 없다', () async {
    final links = await read(pack(withReverse: false), 'r_a');
    expect(links.every((link) => link.reverseSpans.isEmpty), isTrue);
  });

  final master = File('../../build/master.sqlite');
  final names = File('../../build/names.sqlite');
  test('실제 판: 富士山 大月線→河口湖線 이어짐은 지금 스위치백 직통이고 분기·환승 줄에는 표식이 없다', () async {
    final links = await read((master: master.absolute.path, names: names.absolute.path), 'r_otsuki_line');
    final fuji = links.where((link) => link.kind == 'continue' && link.otherLineId == 'l_kawaguchiko_line' && link.validToHi == DateSpan.maxDate).toList();
    expect(fuji, isNotEmpty);
    expect(fuji.every((link) => reverseOn(link, DateSpan.parse('2026-11-16')) == ReverseState.now), isTrue);
    expect(links.where((link) => link.kind != 'continue').every((link) => link.reverseSpans.isEmpty), isTrue);
  }, skip: needsPack([master, names]));
}
