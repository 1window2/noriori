import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

/// 남은 구간(곧 완주·가까운 곳·회사별)은 현행 완주율과 같은 분모만 센다 (13회차).
const _today = '2026-12-18';
const _ongoing = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);

/// 노선 m: a – b – s – c. b–s는 신호장까지의 분모 밖 단위(extra)다(山手線 駒込–田端信号場 같은 것).
/// 노선 x: p – q 하나뿐이고 분모 밖이다.
/// [open]의 칸은 분모에 넣는다.
Network _network({Set<String> suspended = const {}, Set<String> open = const {}}) {
  const edges = {
    'ab': ('a', 'b', 1, 'm', true),
    'bs': ('b', 's', 2, 'm', false),
    'sc': ('s', 'c', 3, 'm', true),
    'pq': ('p', 'q', 4, 'x', false),
  };
  return Network(
    NetworkData(
      routes: const [
        NetRoute(id: 'rm', lineId: 'm', role: 'main', fromNode: 'a', toNode: 'c', closed: false),
        NetRoute(id: 'rx', lineId: 'x', role: 'main', fromNode: 'p', toNode: 'q', closed: false),
      ],
      edges: [
        for (final MapEntry(:key, :value) in edges.entries) NetEdge(id: key, n: value.$3, from: value.$1, to: value.$2, meters: 1600),
      ],
      routeEdges: const [
        NetRouteEdge(routeId: 'rm', seq: 1, edgeId: 'ab'),
        NetRouteEdge(routeId: 'rm', seq: 2, edgeId: 'bs'),
        NetRouteEdge(routeId: 'rm', seq: 3, edgeId: 'sc'),
        NetRouteEdge(routeId: 'rx', seq: 1, edgeId: 'pq'),
      ],
      stops: [
        for (final (seq, node, km) in const [(1, 'a', 0.0), (2, 'b', 1.6), (3, 's', 3.2), (4, 'c', 4.8)])
          NetStop(routeId: 'rm', seq: seq, node: node, kmCum: km, isStop: true, period: _ongoing),
        for (final (seq, node, km) in const [(1, 'p', 0.0), (2, 'q', 1.6)])
          NetStop(routeId: 'rx', seq: seq, node: node, kmCum: km, isStop: true, period: _ongoing),
      ],
      attrs: [
        for (final MapEntry(:key, :value) in edges.entries)
          NetAttr(edgeId: key, lineId: value.$4, operatorId: 'o', lineageId: 'lg-${value.$4}', carryoverGroup: 'c-${value.$4}', period: _ongoing),
      ],
      lives: [for (final edge in edges.keys) NetLife(edgeId: edge, suspended: suspended.contains(edge), period: _ongoing)],
      units: [
        for (final MapEntry(:key, :value) in edges.entries)
          NetUnit(
            n: value.$3,
            key: 'lg-${value.$4}:$key',
            carryover: true,
            edgeId: key,
            meters: 1600,
            normal: value.$5 || open.contains(key),
            period: _ongoing,
          ),
      ],
      publicNodes: const {'a', 'b', 's', 'c', 'p', 'q'},
      nodeGroups: const {},
    ),
  );
}

void main() {
  final network = _network();

  test('분모 밖(extra) 구간은 남은 구간에 들지 않고 앞뒤가 따로 남는다', () {
    final diagram = lineDiagram(network, 'm', hits: const {}, today: _today);
    final sections = diagram.routes.single.sections;
    expect([for (final section in sections) section.normal], [true, false, true]);
    final left = remainingSections(diagram);
    expect([for (final section in left) '${section.from}-${section.to}'], ['a-b', 's-c']);
    expect(left.fold(0, (sum, section) => sum + section.meters), 3200);
  });

  test('분모 구간을 다 탔으면 분모 밖 구간이 남아 있어도 남은 구간이 없다', () {
    final diagram = lineDiagram(network, 'm', hits: const {1: null, 3: null}, today: _today);
    expect(remainingSections(diagram), isEmpty);
  });

  test('운휴 구간은 남은 구간에 들되 다니는 구간과 이어 붙이지 않는다', () {
    // b-s를 분모에 넣을 수 없어 ab만 운휴로 둔다: 이어지는 두 분모 구간은 노선 m에 없으므로 아래에서 따로 본다
    final left = remainingSections(lineDiagram(_network(suspended: {'ab'}), 'm', hits: const {}, today: _today));
    expect([for (final section in left) ('${section.from}-${section.to}', section.suspended)], [('a-b', true), ('s-c', false)]);
  });

  test('바로 맞닿은 두 분모 구간도 한쪽만 운휴면 그 경계에서 끊고, 둘 다 같은 상태면 잇는다', () {
    List<(String, bool)> left(Set<String> suspended) => [
          for (final section in remainingSections(lineDiagram(_network(suspended: suspended, open: {'bs'}), 'm', hits: const {}, today: _today)))
            ('${section.from}-${section.to}', section.suspended),
        ];
    expect(left({'ab'}), [('a-b', true), ('b-c', false)]);
    expect(left({'bs'}), [('a-b', false), ('b-s', true), ('s-c', false)]);
    expect(left({'ab', 'bs'}), [('a-s', true), ('s-c', false)]);
    expect(left(const {}), [('a-c', false)]);
  });

  test('전 구간이 분모 밖인 노선(outside)은 남은 구간이 없다', () {
    final diagram = lineDiagram(network, 'x', hits: const {}, today: _today);
    expect(diagram.routes.single.sections.single.normal, isFalse);
    expect(remainingSections(diagram), isEmpty);
  });

  test('이어 붙인 구간은 둘 중 하나라도 분모에 들면 분모 구간이다', () {
    final sections = lineDiagram(network, 'm', hits: const {}, today: _today).routes.single.sections;
    expect(joinSections(sections.take(2)).single.normal, isTrue);
    expect(joinSections(sections.skip(1).take(1)).single.normal, isFalse);
  });
}
