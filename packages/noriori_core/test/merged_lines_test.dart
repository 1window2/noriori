import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

/// 두 회사가 나눠 가진 노선은 노선 전체로 한 줄이다(이어서 타기·곧 완주·남은 구간, 14회차).
const _today = '2026-12-19';
const _ongoing = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);

/// 노선 m: a – b – c – d – e. a–c는 회사 o1, c–e는 회사 o2다. 노선 s: p – q, 회사 o1뿐.
Network _network() {
  const edges = {
    'ab': ('a', 'b', 1, 'm', 'o1'),
    'bc': ('b', 'c', 2, 'm', 'o1'),
    'cd': ('c', 'd', 3, 'm', 'o2'),
    'de': ('d', 'e', 4, 'm', 'o2'),
    'pq': ('p', 'q', 5, 's', 'o1'),
  };
  return Network(
    NetworkData(
      routes: const [
        NetRoute(id: 'rm', lineId: 'm', role: 'main', fromNode: 'a', toNode: 'e', closed: false),
        NetRoute(id: 'rs', lineId: 's', role: 'main', fromNode: 'p', toNode: 'q', closed: false),
      ],
      edges: [
        for (final MapEntry(:key, :value) in edges.entries) NetEdge(id: key, n: value.$3, from: value.$1, to: value.$2, meters: 1000),
      ],
      routeEdges: const [
        NetRouteEdge(routeId: 'rm', seq: 1, edgeId: 'ab'),
        NetRouteEdge(routeId: 'rm', seq: 2, edgeId: 'bc'),
        NetRouteEdge(routeId: 'rm', seq: 3, edgeId: 'cd'),
        NetRouteEdge(routeId: 'rm', seq: 4, edgeId: 'de'),
        NetRouteEdge(routeId: 'rs', seq: 1, edgeId: 'pq'),
      ],
      stops: [
        for (final (seq, node) in const [(1, 'a'), (2, 'b'), (3, 'c'), (4, 'd'), (5, 'e')])
          NetStop(routeId: 'rm', seq: seq, node: node, kmCum: (seq - 1) * 1.0, isStop: true, period: _ongoing),
        for (final (seq, node) in const [(1, 'p'), (2, 'q')])
          NetStop(routeId: 'rs', seq: seq, node: node, kmCum: (seq - 1) * 1.0, isStop: true, period: _ongoing),
      ],
      attrs: [
        for (final MapEntry(:key, :value) in edges.entries)
          NetAttr(edgeId: key, lineId: value.$4, operatorId: value.$5, lineageId: 'lg-${value.$4}', carryoverGroup: 'c-${value.$4}', period: _ongoing),
      ],
      lives: [for (final edge in edges.keys) NetLife(edgeId: edge, suspended: false, period: _ongoing)],
      units: [
        for (final MapEntry(:key, :value) in edges.entries)
          NetUnit(n: value.$3, key: 'lg-${value.$4}:$key', carryover: true, edgeId: key, meters: 1000, normal: true, period: _ongoing),
      ],
      publicNodes: const {'a', 'b', 'c', 'd', 'e', 'p', 'q'},
      nodeGroups: const {},
      operators: const [NetOperator(id: 'o1', category: 'jr'), NetOperator(id: 'o2', category: 'jr')],
      lineOrder: const ['m', 's'],
    ),
  );
}

void main() {
  final network = _network();

  // m은 a–b(o1)와 d–e(o2)를 탔다: 노선 전체로는 4 km 중 2 km, 남은 2 km
  // s는 p–q 1 km 중 0 km를 탔다(시작 안 함)
  const hits = <int, String?>{1: null, 4: null};

  test('mergedLines는 노선마다 한 줄이고 점수·구간을 합친다', () {
    final tree = browseTree(network, era: BrowseEra.current, hits: hits, today: _today);
    // 회사 줄로는 m이 두 번 나온다
    expect([for (final line in tree.lines) line.lineId], ['m', 's', 'm']);
    final merged = {for (final line in tree.mergedLines) line.lineId: line};
    expect(merged.keys, ['m', 's']);
    final m = merged['m']!;
    expect((m.score.numMeters, m.score.denMeters), (2000, 4000));
    expect(m.score.remainingMeters, 2000);
    expect(m.edgeIds, {'ab', 'bc', 'cd', 'de'});
    expect(m.riddenEdgeIds, {'ab', 'de'});
    // 요약의 노선 수는 그대로 노선 하나로 센다
    expect(tree.lineCount, 2);
    expect(tree.startedLineCount, 1);
  });

  test('곧 완주는 회사 몫이 아니라 노선 전체의 남은 거리로 고른다', () {
    final tree = browseTree(network, era: BrowseEra.current, hits: hits, today: _today);
    final nearly = tree.nearlyComplete();
    expect([for (final line in nearly) line.lineId], ['m']);
    expect(nearly.single.score.remainingMeters, 2000);
  });

  test('남은 구간은 회사 경계에서 끊고 회사를 단다', () {
    final tree = browseTree(network, era: BrowseEra.current, hits: const {1: null}, today: _today);
    final owners = {
      for (final category in tree.categories)
        for (final operator in category.operators)
          for (final line in operator.lines)
            for (final edge in line.edgeIds) edge: operator.operatorId,
    };
    final diagram = lineDiagram(network, 'm', hits: const {1: null}, today: _today);
    // 회사를 모르면 b–e 한 구간이다
    expect([for (final section in remainingSections(diagram)) '${section.from}-${section.to}'], ['b-e']);
    final split = remainingSections(diagram, ownerOf: (edge) => owners[edge]);
    expect([for (final section in split) '${section.from}-${section.to}:${section.operatorId}'], ['b-c:o1', 'c-e:o2']);
    expect([for (final section in split) section.meters], [1000, 2000]);
    expect(split.last.nodes.toSet(), {'c', 'd', 'e'});
  });
}
