import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'support.dart';

/// 화면이 칠하는 노선 색이 팩의 결과 표와 같은가 (docs/rules/line-colour.md 「지키는 검사」).
///
/// 모든 계통을 처음부터 끝까지 탄 구간의 띠([LegMark.stretches])를, 표를 여기서 따로 읽어 칸마다 찾은 색과 맞춘다. 표에 없는 색을 화면이 만들거나
/// 표를 거치지 않고 고르면 여기서 걸린다.
void main() {
  final master = File('../../build/pack-master.sqlite');
  final names = File('../../build/names.sqlite');
  final skip = needsPack([master, names]);
  late UserDb db;
  late Network network;
  late RouteMarks marks;
  final rows = <String, List<({int lo, int hi, String from, String to, int? color})>>{};
  final seqs = <String, Map<String, Set<int>>>{};

  /// 계통 [route]에서 두 노드의 순번 범위. 고리에서 노드가 두 번 서면 가까운 쪽이다.
  (int, int) spanOf(String route, String a, String b) => ([
        for (final x in seqs[route]![a]!)
          for (final y in seqs[route]![b]!) x < y ? (x, y) : (y, x),
      ]..sort((x, y) => (x.$2 - x.$1).compareTo(y.$2 - y.$1)))
          .first;

  setUpAll(() async {
    if (skip != null) return;
    db = await attachPack((master: master.absolute.path, names: names.absolute.path));
    network = Network(await NetworkReader(db).read());
    marks = await PackReader(db).routeMarks();
    for (final row in await db.customSelect('SELECT route_id, node_id, seq FROM master.route_stop').get()) {
      ((seqs[row.read<String>('route_id')] ??= {})[row.read<String>('node_id')] ??= {}).add(row.read<int>('seq'));
    }
    for (final row in await db.customSelect('SELECT route_id, from_node, to_node, valid_from_lo, valid_to_hi, hex FROM master.line_hue').get()) {
      final route = row.read<String>('route_id');
      final (lo, hi) = spanOf(route, row.read('from_node'), row.read('to_node'));
      (rows[route] ??= []).add((
        lo: lo,
        hi: hi,
        from: row.read('valid_from_lo'),
        to: row.read('valid_to_hi'),
        color: switch (row.read<String?>('hex')) { final hex? => int.parse(hex, radix: 16), null => null },
      ));
    }
  });

  tearDownAll(() async {
    if (skip == null) await db.close();
  });

  // 옛 선형의 칸이 뒤에 붙은 계통은 칸의 순번이 하나씩 밀린다. 그것으로 색을 읽으면 색이 바뀌는 역이 한 칸 어긋난다
  test('색이 바뀌는 역 바로 옆의 칸과 역도 제 색이다: 中央本線 塩尻, 筑肥線 大入', () {
    const kiso = 0x327198; // 塩尻–名古屋
    const airport = 0x8C2B99; // 姪浜–大入
    const karatsu = 0x8F3E97; // 大入–唐津
    int? leg(String line, String route, String from, String to) => legMarks(
          network,
          Journey([JourneyLeg(lineId: line, routeId: route, from: from, to: to, meters: 1)], day: DateSpan.parse('2026-12-24'), dated: true),
          const [],
          marks: marks,
        ).single.legalStretches.single.color;
    expect(leg('l_chuo_main_line', 'r_chuo_main_line', 'n_shiojiri', 'n_kiso_fukushima'), kiso);
    expect(leg('l_chikuhi_line', 'r_chikuhi_line_meinohama_karatsu', 'n_fukuyoshi', 'n_dainyu'), karatsu);
    expect(leg('l_chikuhi_line', 'r_chikuhi_line_meinohama_karatsu', 'n_fukaehama', 'n_dainyu'), airport);
    expect(stationHue(network, marks.hues, 'l_chuo_main_line', ['n_seba']), kiso);
  });

  test('모든 계통의 모든 칸에서 화면의 색이 결과 표의 색이고, 줄은 늘 하나다', () {
    var cells = 0;
    final wrong = <String>[];
    final hops = <String, List<NetRouteEdge>>{};
    for (final row in network.data.routeEdges) {
      (hops[row.routeId] ??= []).add(row);
    }
    for (final day in ['1950-01-01', '1965-10-01', '1980-01-01', '1987-04-01', '2000-01-01', '2016-03-26', '2026-12-22']) {
      for (final route in network.data.routes) {
        for (final hop in hops[route.id] ?? const <NetRouteEdge>[]) {
          final edge = network.edges[hop.edgeId]!;
          // 칸의 순번(route_edge.seq)은 역의 순번과 따로다. 칸의 자리는 두 끝 역이 정한다
          final (seq, _) = spanOf(route.id, edge.from, edge.to);
          final at = [
            for (final row in rows[route.id] ?? const <({int lo, int hi, String from, String to, int? color})>[])
              if (row.lo <= seq && seq < row.hi && row.from.compareTo(day) <= 0 && day.compareTo(row.to) < 0) row.color,
          ];
          final leg = JourneyLeg(lineId: route.lineId, routeId: route.id, from: edge.from, to: edge.to, meters: edge.meters);
          final journey = Journey([leg], day: DateSpan.parse(day), dated: true, edges: [[hop.edgeId]]);
          final shown = legMarks(network, journey, const [], marks: marks).single;
          cells++;
          if (at.length != 1 || shown.legalStretches.single.color != at.single) wrong.add('$day ${route.id} ${hop.seq} ${shown.legalStretches} $at');
        }
      }
    }
    expect(wrong, isEmpty);
    expect(cells, greaterThan(100000));
  }, skip: skip, timeout: const Timeout(Duration(minutes: 5)));
}
