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
      // 고리에서 노드가 두 번 서면 가까운 쪽이다
      final spans = [
        for (final a in seqs[route]![row.read<String>('from_node')]!)
          for (final b in seqs[route]![row.read<String>('to_node')]!) a < b ? (a, b) : (b, a),
      ]..sort((x, y) => (x.$2 - x.$1).compareTo(y.$2 - y.$1));
      (rows[route] ??= []).add((
        lo: spans.first.$1,
        hi: spans.first.$2,
        from: row.read('valid_from_lo'),
        to: row.read('valid_to_hi'),
        color: switch (row.read<String?>('hex')) { final hex? => int.parse(hex, radix: 16), null => null },
      ));
    }
  });

  tearDownAll(() async {
    if (skip == null) await db.close();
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
          final at = [
            for (final row in rows[route.id] ?? const <({int lo, int hi, String from, String to, int? color})>[])
              if (row.lo <= hop.seq && hop.seq < row.hi && row.from.compareTo(day) <= 0 && day.compareTo(row.to) < 0) row.color,
          ];
          // 뒤에 역이 없는 칸은 역 둘로 가리킬 수 없어 표에 없다
          if (at.isEmpty && !(seqs[route.id]!.values.any((s) => s.contains(hop.seq + 1)))) continue;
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
