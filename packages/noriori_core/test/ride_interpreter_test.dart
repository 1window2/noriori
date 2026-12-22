import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

// 해석 규칙: 구조상 서지 않는 끝은 내림이 아니다 (DESIGN §2.8 해석 규칙, v1.1.0 설계 §3.7).

const _ongoing = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);
const _gap = NetPeriod.fromRow(fromLo: '2000-01-01', fromHi: '2000-01-01', toLo: '2010-01-01', toHi: '2010-01-01');

/// 계통 main(l1): h – j(분기점) – k, 계통 branch(l2): j – m – g. g는 2000~2010에 서지 않았다.
Network _network() {
  NetStop stop(String route, int seq, String node, {bool isStop = true, List<NetPeriod> gaps = const []}) =>
      NetStop(routeId: route, seq: seq, node: node, kmCum: seq.toDouble(), isStop: isStop, isEndPoint: !isStop, period: _ongoing, gaps: gaps);
  NetAttr attr(String edge, String line) =>
      NetAttr(edgeId: edge, lineId: line, operatorId: 'o', lineageId: 'lg-$line', carryoverGroup: 'c-$line', period: _ongoing);
  const edges = [
    NetEdge(id: 'hj', n: 1, from: 'h', to: 'j', meters: 1000),
    NetEdge(id: 'jk', n: 2, from: 'j', to: 'k', meters: 1000),
    NetEdge(id: 'jm', n: 3, from: 'j', to: 'm', meters: 1000),
    NetEdge(id: 'mg', n: 4, from: 'm', to: 'g', meters: 1000),
  ];
  return Network(NetworkData(
    routes: const [
      NetRoute(id: 'main', lineId: 'l1', role: 'main', fromNode: 'h', toNode: 'k', closed: false),
      NetRoute(id: 'branch', lineId: 'l2', role: 'main', fromNode: 'j', toNode: 'g', closed: false),
    ],
    edges: edges,
    routeEdges: const [
      NetRouteEdge(routeId: 'main', seq: 0, edgeId: 'hj'),
      NetRouteEdge(routeId: 'main', seq: 1, edgeId: 'jk'),
      NetRouteEdge(routeId: 'branch', seq: 0, edgeId: 'jm'),
      NetRouteEdge(routeId: 'branch', seq: 1, edgeId: 'mg'),
    ],
    stops: [
      stop('main', 0, 'h'),
      stop('main', 1, 'j', isStop: false),
      stop('main', 2, 'k'),
      stop('branch', 0, 'j', isStop: false),
      stop('branch', 1, 'm'),
      stop('branch', 2, 'g', gaps: const [_gap]),
    ],
    attrs: [attr('hj', 'l1'), attr('jk', 'l1'), attr('jm', 'l2'), attr('mg', 'l2')],
    lives: [for (final e in edges) NetLife(edgeId: e.id, suspended: false, period: _ongoing)],
    units: const [],
    publicNodes: const {'h', 'j', 'k', 'm', 'g'},
    nodeGroups: const {},
  ));
}

RideLeg _leg(int seq, String line, String route, String from, String to) => RideLeg(
      seq: seq,
      lineId: LineId(line),
      routeId: RouteId(route),
      fromNode: NodeId(from),
      toNode: NodeId(to),
      lineLabel: line,
      fromLabel: from,
      toLabel: to,
    );

Ride _ride(List<RideLeg> legs, {String? date = '2026-12-01', List<String> transfers = const [], bool from = true, bool to = true}) => Ride(
      rideId: const RideId('r'),
      legs: legs,
      datasetVersion: 'v',
      createdAt: 1,
      updatedAt: 1,
      deviceId: 'd',
      dateInput: date,
      fromAlighted: from,
      toAlighted: to,
      transferNodes: [for (final node in transfers) NodeId(node)],
    );

void main() {
  final interpreter = RideInterpreter(_network());
  Map<String, NodeRole> roles(Ride ride) => {for (final hit in interpreter.ride(ride).nodes) hit.node.value: hit.role};

  test('1.0.4식 분기점 끝 「내림」은 해석에서 통과다. 저장값은 그대로다', () {
    final ride = _ride([_leg(0, 'l1', 'main', 'h', 'j')]);
    expect(roles(ride), {'h': NodeRole.alighted, 'j': NodeRole.passed});
    expect(ride.toAlighted, isTrue);
    expect(interpreter.endStops(ride), (from: true, to: false));
  });

  test('분기점에서 출발한 끝도 통과다', () {
    final ride = _ride([_leg(0, 'l2', 'branch', 'j', 'm')]);
    expect(roles(ride)['j'], NodeRole.passed);
    expect(roles(ride)['m'], NodeRole.alighted);
    expect(interpreter.endStops(ride), (from: false, to: true));
  });

  test('분기점을 환승한 역(transfer_nodes)으로 적어도 통과다', () {
    final ride = _ride([_leg(0, 'l1', 'main', 'h', 'j'), _leg(1, 'l2', 'branch', 'j', 'm')], transfers: ['j']);
    expect(roles(ride)['j'], NodeRole.passed);
  });

  test('날짜와 무관하다: 날짜 모름 기록도 같다', () {
    final ride = _ride([_leg(0, 'l1', 'main', 'h', 'j')], date: null);
    expect(roles(ride)['j'], NodeRole.passed);
  });

  test('서는 역의 끝은 지금처럼 깃발대로다', () {
    expect(roles(_ride([_leg(0, 'l1', 'main', 'h', 'k')]))['k'], NodeRole.alighted);
    expect(roles(_ride([_leg(0, 'l1', 'main', 'h', 'k')], to: false))['k'], NodeRole.passed);
  });

  test('정차 공백 끝은 통과로 바꾸지 않고 지금처럼 날짜 모름이다(§9 결론)', () {
    final ride = _ride([_leg(0, 'l2', 'branch', 'm', 'g')], date: '2005-05-05');
    final derived = interpreter.ride(ride);
    expect(derived.date, isNull);
    expect(roles(ride)['g'], NodeRole.alighted);
    expect(interpreter.endStops(ride).to, isTrue);
  });
}
