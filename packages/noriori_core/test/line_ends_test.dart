import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

/// 노선의 두 끝 역([lineEnds])의 규칙. 만든 판으로 본다.
void main() {
  NetPeriod during(String to) => NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: to, toHi: to);
  const gone = '1983-03-22';

  /// 계통마다 역의 줄. 첫 계통이 본선이다. [ended]의 역은 없어졌고 [silent]는 서지 않는 노드다. 구간 id는 `계통-번호`다.
  Network network(Map<String, String> routes, {Set<String> ended = const {}, Set<String> silent = const {}}) {
    final nodes = {for (final MapEntry(:key, :value) in routes.entries) key: value.split(' ')};
    return Network(NetworkData(
      asOf: '2026-12-01',
      routes: [
        for (final (i, MapEntry(:key, :value)) in nodes.entries.indexed)
          NetRoute(id: key, lineId: 'l', role: i == 0 ? 'main' : 'branch', fromNode: value.first, toNode: value.last, closed: false),
      ],
      edges: [
        for (final (r, MapEntry(:key, :value)) in nodes.entries.indexed)
          for (var i = 0; i + 1 < value.length; i++) NetEdge(id: '$key-$i', n: r * 100 + i + 1, from: value[i], to: value[i + 1], meters: 1000),
      ],
      routeEdges: [
        for (final MapEntry(:key, :value) in nodes.entries)
          for (var i = 0; i + 1 < value.length; i++) NetRouteEdge(routeId: key, seq: i, edgeId: '$key-$i'),
      ],
      stops: [
        for (final MapEntry(:key, :value) in nodes.entries)
          for (final (i, node) in value.indexed)
            NetStop(routeId: key, seq: i, node: node, kmCum: i.toDouble(), isStop: !silent.contains(node), period: during(ended.contains(node) ? gone : DateSpan.maxDate)),
      ],
      attrs: const [],
      lives: const [],
      units: const [],
      publicNodes: {for (final list in nodes.values) for (final node in list) if (!silent.contains(node)) node},
      nodeGroups: const {},
    ));
  }

  final today = DateSpan.parse('2026-12-01');
  (String, String)? ends(Network network, Set<String> edges, {DateSpan? day}) {
    final ends = lineEnds(network, 'l', day: day ?? today, edges: edges);
    return ends == null ? null : (ends.start, ends.end);
  }

  test('본선에서 그날 서는 처음과 마지막 역이다. 폐역과 분기점은 건너뛰고, 준 구간 밖은 보지 않는다', () {
    final line = network({'m': 'a b c d e', 'x': 'c p q'}, ended: {'a'}, silent: {'e'});
    final all = {for (var i = 0; i < 4; i++) 'm-$i', 'x-0', 'x-1'};
    expect(ends(line, all), ('b', 'd'));
    expect(ends(line, all, day: DateSpan.parse('1980-01-01')), ('a', 'd'));
    expect(ends(line, {'m-2', 'm-3', 'x-0', 'x-1'}), ('c', 'd'));
    expect(lineEndNodes(line, 'l', day: today, edges: all), {'b', 'd'});
  });

  test('본선에 서는 역이 둘 남지 않으면 남은 지선의 처음과 끝이고, 점은 지선마다의 끝이다', () {
    final line = network({'m': 'a b c', 'e': 'c d e', 'w': 'f g h'}, ended: {'a', 'b'});
    const left = {'e-0', 'e-1', 'w-0', 'w-1'};
    expect(ends(line, left), ('c', 'h'));
    expect(lineEndNodes(line, 'l', day: today, edges: left), {'c', 'e', 'f', 'h'});
  });

  test('단독 보기의 맞춤: 폐선을 끄면 지금 역만이고, 지금 역이 하나 이하면 모두다', () {
    SoloLine solo(Set<String> nodes, Set<String> closed) => SoloLine(edges: const {}, ridden: const {}, sites: const {}, nodes: nodes, closedNodes: closed);
    final line = solo(const {'a', 'b', 'c'}, const {'a'});
    expect(soloFitNodes(line, showClosed: false), {'b', 'c'});
    expect(soloFitNodes(line, showClosed: true), {'a', 'b', 'c'});
    expect(soloFitNodes(solo(const {'a', 'b'}, const {'a'}), showClosed: false), {'a', 'b'});
  });

  test('서는 역이 하나뿐인 연결선은 null이고, 처음과 끝이 같은 고리는 같은 역이 둘이다', () {
    expect(ends(network({'m': 's t'}, silent: {'s'}), {'m-0'}), isNull);
    expect(ends(network({'m': 'a b c a'}), {'m-0', 'm-1', 'm-2'}), ('a', 'a'));
    expect(ends(network({'m': 'a b'}), const {}), isNull);
    expect(lineEnds(network({'m': 'a b'}), 'x', day: today, edges: const {'m-0'}), isNull);
  });
}
