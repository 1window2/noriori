import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

/// 노드의 순번([seqs])대로 칸을 이은 망. [periods]는 계통의 칸이 살아 있던 기간(없으면 늘).
Network _network(Map<String, Map<String, List<int>>> seqs, Map<String, String> lines, {Map<String, NetPeriod> periods = const {}}) {
  final edges = <NetEdge>[];
  final routeEdges = <NetRouteEdge>[];
  for (final MapEntry(key: route, value: at) in seqs.entries) {
    final nodes = {for (final MapEntry(key: node, value: list) in at.entries) for (final seq in list) seq: node};
    for (var seq = 0; seq + 1 < nodes.length; seq++) {
      edges.add(NetEdge(id: '${route}_$seq', n: edges.length + 1, from: nodes[seq]!, to: nodes[seq + 1]!, meters: 1000));
      routeEdges.add(NetRouteEdge(routeId: route, seq: seq, edgeId: '${route}_$seq'));
    }
  }
  return Network(NetworkData(
    routes: [for (final MapEntry(:key, :value) in lines.entries) NetRoute(id: key, lineId: value, role: 'main', fromNode: '', toNode: '', closed: false)],
    edges: edges,
    routeEdges: routeEdges,
    stops: const [],
    attrs: const [],
    lives: [
      for (final re in routeEdges) NetLife(edgeId: re.edgeId, suspended: false, period: periods[re.routeId] ?? NetPeriod.always),
    ],
    units: const [],
    publicNodes: const {},
    nodeGroups: const {},
  ));
}

/// 팩의 노선 색 결과를 되읽는 쪽 (docs/rules/line-colour.md). 색을 고르는 규칙은 여기 없다.
void main() {
  NetPeriod span(String lo, String hi) => NetPeriod.fromRow(fromLo: lo, fromHi: lo, toLo: hi, toHi: hi);
  final old = span(NetPeriod.minDate, '1987-04-01');
  final now = span('1987-04-01', DateSpan.maxDate);
  const seqs = {
    'r': {'a': [0], 'b': [1], 'c': [2], 'd': [3]},
    'r_branch': {'b': [0], 'e': [1]},
    // 없어진 가지
    'r_gone': {'c': [0], 'f': [1]},
    // 처음 역에 다시 서는 고리
    'r_ring': {'x': [0, 3], 'y': [1], 'z': [2]},
  };
  final hues = LineHues(
    seqs: seqs,
    lines: [
      LineHue(lineId: 'l', routeId: 'r', from: 'a', to: 'd', period: old),
      LineHue(lineId: 'l', routeId: 'r', from: 'a', to: 'b', period: now, color: 1),
      LineHue(lineId: 'l', routeId: 'r', from: 'b', to: 'd', period: now, color: 2),
      const LineHue(lineId: 'l', routeId: 'r_branch', from: 'b', to: 'e', color: 3),
      const LineHue(lineId: 'l', routeId: 'r_gone', from: 'c', to: 'f', color: 10),
      const LineHue(lineId: 'l_ring', routeId: 'r_ring', from: 'x', to: 'y', color: 4),
      const LineHue(lineId: 'l_ring', routeId: 'r_ring', from: 'y', to: 'z', color: 4),
      const LineHue(lineId: 'l_ring', routeId: 'r_ring', from: 'z', to: 'x', color: 5),
      const LineHue(lineId: 'l_lost', routeId: 'r_lost', from: 'x', to: 'y', color: 6),
    ],
    services: [OwnHue('s', 7, period: old), OwnHue('s', 8, period: now)],
    wholes: [OwnHue('l', 9, period: now)],
  );

  test('그날의 줄. 바뀐 날부터 새 색이고, 날짜를 모르면 지금 색이다', () {
    expect([for (final day in ['1950-01-01', '1987-03-31', '1987-04-01', null]) hues.cell('r', 0, day: day)], [null, null, 1, 1]);
    expect([hues.cell('r', 1), hues.cell('r', 2)], [2, 2]);
    expect([hues.service('s', day: '1987-03-31'), hues.service('s', day: '1987-04-01'), hues.service('s'), hues.service('none')], [7, 8, 8, null]);
    expect([hues.whole('l', day: '1987-03-31'), hues.whole('l')], [null, 9]);
  });

  test('모르는 계통·칸은 색이 없다', () {
    expect([hues.cell('none', 0), hues.cell('r', 3), hues.cell('r_lost', 0)], everyElement(isNull));
  });

  test('고리의 끝 칸은 가까운 쪽으로 읽는다', () {
    expect([for (final seq in [0, 1, 2]) hues.cell('r_ring', seq)], [4, 4, 5]);
  });

  test('역의 칩: 닿은 칸이 한 색이면 그 색, 여럿이면 노선 전체의 제 색, 없으면 첫 칸. 구간을 주면 그 안만', () {
    final network = _network(seqs, const {'r': 'l', 'r_branch': 'l', 'r_gone': 'l', 'r_ring': 'l_ring'}, periods: {'r_gone': old});
    int? at(String line, String node, {String? day, ({String routeId, String from, String to})? section}) =>
        stationHue(network, hues, line, [node], day: day, section: section);
    expect(at('l', 'a'), 1);
    expect(at('l', 'c'), 2, reason: '없어진 가지는 세지 않음');
    expect(at('l', 'f', day: '2000-01-01'), 10, reason: '살아 있는 칸이 없으면 닿은 칸 모두');
    expect(at('l', 'b'), 9);
    expect(at('l', 'b', section: (routeId: 'r', from: 'b', to: 'd')), 2);
    expect(at('l_ring', 'x'), 4, reason: '첫 순번의 칸이 먼저');
    expect(at('l', 'a', day: '1980-01-01'), isNull);
    expect(at('l_none', 'a'), isNull);
  });

  test('이웃한 같은 색을 잇고, 칩은 하나면 그 색·여럿이면 전체의 색', () {
    expect(joinHues(const [(meters: 1, color: 1), (meters: 2, color: 1), (meters: 3, color: null), (meters: 4, color: null), (meters: 5, color: 1)]),
        [(meters: 3, color: 1), (meters: 7, color: null), (meters: 5, color: 1)]);
    expect([chipHue(const [], null), chipHue(const [(meters: 1, color: null)], 9), chipHue(const [(meters: 1, color: 1), (meters: 1, color: 2)], null)], [null, null, 1]);
  });
}
