import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

// 두 新幹線이 한 줄로 이어지는 자리의 환승은 0번이다 (DESIGN §6.1).

const _today = '2026-12-23';

NetPeriod _from(String from, [String to = DateSpan.maxDate]) => NetPeriod.fromRow(fromLo: from, fromHi: from, toLo: to, toHi: to);

final _always = _from('1900-01-01');

typedef _Line = ({String line, List<String> nodes, int meters});

/// 노선마다 계통 하나인 시험 망. 계통 ID는 노선 ID와 같고 칸 길이는 노선마다 하나다.
Network _net(List<_Line> lines, {required Set<String> shinkansen, List<NetTrackLink> links = const []}) {
  final edges = [
    for (final l in lines)
      for (var k = 0; k + 1 < l.nodes.length; k++) (id: '${l.line}_$k', line: l.line, seq: k, from: l.nodes[k], to: l.nodes[k + 1], meters: l.meters),
  ];
  return Network(NetworkData(
    routes: [
      for (final l in lines) NetRoute(id: l.line, lineId: l.line, role: 'main', fromNode: l.nodes.first, toNode: l.nodes.last, closed: false),
    ],
    edges: [for (final (n, e) in edges.indexed) NetEdge(id: e.id, n: n + 1, from: e.from, to: e.to, meters: e.meters)],
    routeEdges: [for (final e in edges) NetRouteEdge(routeId: e.line, seq: e.seq, edgeId: e.id)],
    stops: [
      for (final l in lines)
        for (final (seq, node) in l.nodes.indexed) NetStop(routeId: l.line, seq: seq, node: node, kmCum: null, isStop: true, period: _always),
    ],
    attrs: [
      for (final e in edges)
        NetAttr(edgeId: e.id, lineId: e.line, operatorId: 'o', lineageId: 'lg-${e.line}', carryoverGroup: 'c', period: _always),
    ],
    lives: [for (final e in edges) NetLife(edgeId: e.id, suspended: false, period: _always)],
    units: const [],
    publicNodes: {for (final l in lines) ...l.nodes},
    nodeGroups: const {},
    shinkansenLines: shinkansen,
    trackLinks: links,
  ));
}

void main() {
  final day = DateSpan.parse(_today);
  NetTrackLink link(String line, String other, {bool reverse = false, NetPeriod? period}) =>
      NetTrackLink(line: line, node: 'm', otherLine: other, reverse: reverse, period: period ?? _always);

  // 新幹線 s1(a→m)과 s2(m→z)가 m에서 끝난다
  const s1 = (line: 's1', nodes: ['a', 'm'], meters: 200000);
  const s2 = (line: 's2', nodes: ['m', 'z'], meters: 200000);
  Network joined({List<_Line> lines = const [s1, s2], Set<String> shinkansen = const {'s1', 's2'}, List<NetTrackLink>? links}) =>
      _net(lines, shinkansen: shinkansen, links: links ?? [link('s1', 's2')]);
  int transfers(Network network, {DateSpan? on}) =>
      rankingTransfers(network, findJourney(network, 'a', 'z', date: on ?? day, today: _today)!);

  test('두 新幹線이 모두 끝나고 선로가 이어지면 환승이 아니다. 한쪽에만 적혀도 두 방향이 같다', () {
    final network = joined();
    expect(shinkansenJoinsOn(network, day), {(node: 'm', from: 's1', to: 's2'), (node: 'm', from: 's2', to: 's1')});
    for (final (from, to) in const [('a', 'z'), ('z', 'a')]) {
      final journey = findJourney(network, from, to, date: day, today: _today)!;
      expect(journey.legs, hasLength(2));
      expect(rankingTransfers(network, journey), 0);
      expect(estimatedMinutes(network, journey), closeTo(120, 0.01));
    }
  });

  test('선로 연결이 없으면 환승이다', () => expect(transfers(joined(links: const [])), 1));

  test('한쪽이라도 新幹線이 아니면 선로가 이어져도 환승이다', () {
    expect(transfers(joined(shinkansen: const {'s1'})), 1);
    expect(transfers(joined(shinkansen: const {})), 1);
  });

  test('그날 이어져 있을 때만이다. 이어지는 날이 범위에 다 들지 않으면 환승이다', () {
    final network = joined(links: [link('s1', 's2', period: _from('2010-06-01', '2020-01-01'))]);
    expect(transfers(network), 1);
    expect(transfers(network, on: DateSpan.parse('2015-06-01')), 0);
    expect(shinkansenJoinsOn(network, DateSpan.parse('2010-05-01')), isEmpty);
    expect(shinkansenJoinsOn(network, DateSpan.parse('[2010-05-01..2010-06-30]')), isEmpty);
    expect(shinkansenJoinsOn(network, DateSpan.parse('[2010-06-01..2010-06-30]')), hasLength(2));
    expect(shinkansenJoinsOn(network, null), isEmpty);
  });

  test('한쪽이 그 역을 지나가면(大宮, 高崎) 환승이다', () {
    expect(transfers(joined(lines: const [s1, (line: 's2', nodes: ['k', 'm', 'z'], meters: 200000)])), 1);
    expect(transfers(joined(lines: const [(line: 's1', nodes: ['a', 'm', 'k'], meters: 200000), s2])), 1);
  });

  test('진행 방향을 바꾸면(1982~1985년의 大宮) 환승이다', () {
    expect(transfers(joined(links: [link('s1', 's2'), link('s2', 's1', reverse: true)])), 1);
    expect(transfers(joined(links: [link('s1', 's2'), link('s2', 's1', reverse: true, period: _from('1982-11-15', '1985-03-14'))])), 0);
  });

  test('찾기도 환승으로 세지 않는다: 갈아타는 것으로 보면 느린 길보다 이어 달리는 길이 1번이다', () {
    // s1→s2는 120분(환승으로 세면 130분), 곧장 가는 s3은 123분
    final lines = [s1, s2, (line: 's3', nodes: const ['a', 'z'], meters: 410000)];
    List<String> best(List<NetTrackLink> links) => [
          for (final leg in (planJourneyDefault(_net(lines, shinkansen: const {'s1', 's2', 's3'}, links: links), 'a', 'z', date: day, today: _today)
                  .preferred as Journey)
              .legs)
            leg.lineId,
        ];
    expect(best([link('s1', 's2')]), ['s1', 's2']);
    expect(best(const []), ['s3']);
  });
}
