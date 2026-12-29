import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

// 운행 계통이 노드가 다른 두 역에 걸쳐 노선을 넘어가는 경계 (DESIGN §6.1). 두 역이 모두 서거나 모두 서지 않는 꼴은 실제 판에 없어 지어낸 망으로 본다.
// 실제 사례(伊予鉄道 6系統)는 store의 tram_service_rides_real_test와 앱의 journey_service_hop_test다.

const _ongoing = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);
const _late = NetPeriod.fromRow(fromLo: '2018-03-01', fromHi: '2018-03-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);

/// r1(l1): a – b – x, r2(l2): y – c – d. 계통 s가 x에서 y로 넘어간다. [stops]는 서는 역이다.
Network _network(Set<String>? stops, {NetPeriod period = _ongoing, Map<String, String> groups = const {}}) {
  const lines = [('r1', 'l1', ['a', 'b', 'x']), ('r2', 'l2', ['y', 'c', 'd'])];
  final edges = [
    for (final (k, (id, _, nodes)) in lines.indexed)
      for (var i = 0; i + 1 < nodes.length; i++) NetEdge(id: '$id-$i', n: k * 10 + i + 1, from: nodes[i], to: nodes[i + 1], meters: 1000),
  ];
  return Network(NetworkData(
    routes: [for (final (id, line, nodes) in lines) NetRoute(id: id, lineId: line, role: 'main', fromNode: nodes.first, toNode: nodes.last, closed: false)],
    edges: edges,
    routeEdges: [
      for (final (id, _, nodes) in lines)
        for (var i = 0; i + 1 < nodes.length; i++) NetRouteEdge(routeId: id, seq: i, edgeId: '$id-$i'),
    ],
    stops: [
      for (final (id, _, nodes) in lines)
        for (final (i, node) in nodes.indexed)
          NetStop(routeId: id, seq: i, node: node, kmCum: i.toDouble(), isStop: true, isEndPoint: false, period: _ongoing),
    ],
    attrs: [
      for (final (id, line, nodes) in lines)
        for (var i = 0; i + 1 < nodes.length; i++)
          NetAttr(edgeId: '$id-$i', lineId: line, operatorId: 'o', lineageId: line, carryoverGroup: line, period: _ongoing),
    ],
    lives: [for (final edge in edges) NetLife(edgeId: edge.id, suspended: false, period: _ongoing)],
    units: const [],
    publicNodes: const {'a', 'b', 'x', 'y', 'c', 'd'},
    nodeGroups: groups,
    services: [
      NetService(id: 's', closed: false, editions: [
        NetServiceEdition(period: period, stops: stops, parts: const [
          NetServicePart(routeId: 'r1', from: 'a', to: 'x'),
          NetServicePart(routeId: 'r2', from: 'y', to: 'd'),
        ]),
      ]),
    ],
  ));
}

const _there = [
  JourneyLeg(lineId: 'l1', routeId: 'r1', from: 'a', to: 'x', meters: 2000, direction: seqUp),
  JourneyLeg(lineId: 'l2', routeId: 'r2', from: 'y', to: 'd', meters: 2000, direction: seqUp),
];
const _back = [
  JourneyLeg(lineId: 'l2', routeId: 'r2', from: 'd', to: 'y', meters: 2000, direction: seqDown),
  JourneyLeg(lineId: 'l1', routeId: 'r1', from: 'x', to: 'a', meters: 2000, direction: seqDown),
];

void main() {
  final day = DateSpan.parse('2026-12-01');
  Journey journey(List<JourneyLeg> legs, {DateSpan? on}) => Journey(legs, day: on ?? day, dated: true);
  BoundaryCall judge(Network net, List<JourneyLeg> legs, {DateSpan? on}) =>
      judgeBoundary(net, legs[0], legs[1], linksA: const [], linksB: const [], day: on ?? day);

  // 서는 역, 경계의 판정, 앞·뒤 역의 정차, 켰을 때 (앞 기록 도착, 뒤 기록 출발), 구간마다 (역 수, 사이 역)
  final cases = <({String name, Set<String>? stops, List<JourneyLeg> legs, BoundaryKind kind, ServiceHop hop, List<(int, List<String>)> counts})>[
    (name: '뒤 역에만 선다', stops: {'a', 'b', 'y', 'c', 'd'}, legs: _there, kind: BoundaryKind.service, hop: (haltsBefore: false, haltsAfter: true), counts: [(2, ['b']), (2, ['c'])]),
    (name: '뒤 역에만 서는 계통을 거꾸로', stops: {'a', 'b', 'y', 'c', 'd'}, legs: _back, kind: BoundaryKind.service, hop: (haltsBefore: true, haltsAfter: false), counts: [(2, ['c']), (2, ['b'])]),
    (name: '두 역에 모두 선다', stops: {'a', 'b', 'x', 'y', 'c', 'd'}, legs: _there, kind: BoundaryKind.service, hop: (haltsBefore: true, haltsAfter: true), counts: [(2, ['b']), (3, ['y', 'c'])]),
    (name: '정차역 목록이 없으면 모두 선다', stops: null, legs: _back, kind: BoundaryKind.service, hop: (haltsBefore: true, haltsAfter: true), counts: [(2, ['c']), (3, ['x', 'b'])]),
    (name: '어느 역에도 서지 않는다', stops: {'a', 'b', 'c', 'd'}, legs: _there, kind: BoundaryKind.passed, hop: (haltsBefore: false, haltsAfter: false), counts: [(1, ['b']), (2, ['c'])]),
  ];
  for (final (:name, :stops, :legs, :kind, :hop, :counts) in cases) {
    test(name, () {
      final net = _network(stops);
      final call = judge(net, legs);
      expect((call.kind, call.hop, call.toggle), (kind, hop, kind == BoundaryKind.service));
      expect(serviceHopsOf(net, journey(legs)), [hop]);
      expect(serviceHopBetween(net, legs[0].to, legs[1].from, day), hop);
      expect(call.changingTrain().hop, hop);
      expect(hop.atAfter, hop == (haltsBefore: false, haltsAfter: true));

      List<(bool, bool)> ends(bool on) => [for (final part in journeyParts(legs, [on], hops: serviceHopsOf(net, journey(legs)))) (part.fromAlighted, part.toAlighted)];
      expect(ends(true), [(true, hop.haltsBefore), (hop.haltsAfter, true)], reason: '서는 쪽만 내리고 탄다');
      expect(ends(false), [(true, false), (false, true)]);

      final marks = legMarks(net, journey(legs), [call]);
      expect({for (final mark in marks) mark.serviceId}, {'s'});
      final found = [for (var i = 0; i < 2; i++) legStops(net, journey(legs), i, marks[i], before: i == 1 ? call.hop : null, after: i == 0 ? call.hop : null)];
      expect([for (final leg in found) leg.stopCount], [for (final (count, _) in counts) count]);
      expect([for (final leg in found) leg.intermediates], [for (final (_, nodes) in counts) nodes]);
      expect([for (final leg in found) [for (final row in leg.rows) row.node]], [for (final (_, nodes) in counts) nodes]);
    });
  }

  test('같은 역의 다른 노드로 이어지면 두 역이 아니다', () {
    final net = _network(const {'a', 'b', 'y', 'c', 'd'}, groups: const {'x': 'g', 'y': 'g'});
    expect((judge(net, _there).kind, judge(net, _there).hop), (BoundaryKind.service, null));
    expect(serviceHopsOf(net, journey(_there)), isEmpty);
    expect(hopsBetween(net, 'x', 'y'), isFalse);
  });

  test('그날일 수도 있는 판이면 걸은 것으로 잠그지 않고, 확실히 없던 날은 걸은 것이다', () {
    final net = _network(const {'a', 'b', 'y', 'c', 'd'}, period: _late);
    final maybe = judge(net, _there, on: DateSpan.parse('2018-XX-XX'));
    expect((maybe.kind, maybe.toggle, maybe.byService), (BoundaryKind.unknown, true, Sure.maybe));
    expect(maybe.hop, (haltsBefore: false, haltsAfter: true));
    final before = judge(net, _there, on: DateSpan.parse('2017-05-01'));
    expect((before.kind, before.hop), (BoundaryKind.walk, null));
    expect(serviceHopBetween(net, 'x', 'y', DateSpan.parse('2017-05-01')), isNull);
  });

  test('묶음 모양: 넘어간 두 역은 이어진 경계이고, 서는 쪽만 승하차라도 어긋남이 아니다', () {
    final net = _network(const {'a', 'b', 'y', 'c', 'd'});
    final hops = serviceHopsBetween(net);
    JourneyMemberEnds end(int seq, String from, String to, {bool on = true, bool off = true}) =>
        (seq: seq, createdAt: 0, from: from, to: to, fromAlighted: on, toAlighted: off);
    JourneyShape shape(List<JourneyMemberEnds> rides) => journeyShape(rides, stationGroupOf(net), walks: stationWalkOf(net), hops: hops);
    // 이 판정이 없던 판에서 두 끝을 모두 내린 것으로 남긴 기록도 그대로 온전하다
    for (final (off, on) in const [(false, true), (true, true), (false, false)]) {
      expect(shape([end(0, 'a', 'x', off: off), end(1, 'y', 'd', on: on)]), JourneyShape.ok);
      expect(shape([end(0, 'd', 'y', off: on), end(1, 'x', 'a', on: off)]), JourneyShape.ok);
    }
    expect(shape([end(0, 'a', 'b'), end(1, 'y', 'd')]).kind, JourneyShapeKind.gap);
    expect(shape([end(0, 'a', 'x'), end(0, 'y', 'd')]).kind, JourneyShapeKind.overlap, reason: '나눈 조각은 늘 같은 역에서 맞닿는다');
    expect(journeyShape([end(0, 'a', 'x', off: false), end(1, 'y', 'd')], stationGroupOf(net)).kind, JourneyShapeKind.gap);
  });
}
