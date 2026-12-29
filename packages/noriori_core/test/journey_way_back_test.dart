import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

// 「왕복」의 돌아오는 길 (DESIGN §6.1). 고른 경로를 뒤집고, 저장된 기록과 같은 해석으로 똑같이 펼쳐지는지 본다.

const _ongoing = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);
const _date = '2026-12-01';

/// a –r1(l1)– b – m –r2(l2)– y – z.
Network _network({List<NetOneWay> oneWays = const [], List<NetStopDirection> directions = const []}) {
  const routes = [
    ('r1', 'l1', ['a', 'b', 'm']),
    ('r2', 'l2', ['m', 'y', 'z']),
  ];
  final edges = <NetEdge>[];
  final routeEdges = <NetRouteEdge>[];
  final stops = <NetStop>[];
  final attrs = <NetAttr>[];
  for (final (id, line, nodes) in routes) {
    for (var k = 0; k + 1 < nodes.length; k++) {
      final edge = '${id}_$k';
      edges.add(NetEdge(id: edge, n: edges.length + 1, from: nodes[k], to: nodes[k + 1], meters: 1000 * (k + 1)));
      routeEdges.add(NetRouteEdge(routeId: id, seq: k, edgeId: edge));
      attrs.add(NetAttr(edgeId: edge, lineId: line, operatorId: 'o', lineageId: 'lg-$line', carryoverGroup: 'c', period: _ongoing));
    }
    for (final (seq, node) in nodes.indexed) {
      stops.add(NetStop(routeId: id, seq: seq, node: node, kmCum: null, isStop: true, period: _ongoing));
    }
  }
  return Network(NetworkData(
    routes: [
      for (final (id, line, nodes) in routes)
        NetRoute(id: id, lineId: line, role: 'main', fromNode: nodes.first, toNode: nodes.last, closed: false),
    ],
    edges: edges,
    routeEdges: routeEdges,
    stops: stops,
    attrs: attrs,
    lives: [for (final edge in edges) NetLife(edgeId: edge.id, suspended: false, period: _ongoing)],
    units: const [],
    oneWays: oneWays,
    stopDirections: directions,
    publicNodes: const {'a', 'b', 'm', 'y', 'z'},
    nodeGroups: const {},
  ));
}

Journey _find(Network network, String from, String to, {List<String> via = const []}) =>
    planJourney(network, from, to, date: DateSpan.parse(_date), today: _date, via: via, viaChange: [for (final _ in via) false]) as Journey;

void main() {
  test('기록 초안은 이설 앞뒤 선형의 답을 그대로 옮긴다', () {
    const journey = Journey([
      JourneyLeg(lineId: 'l1', routeId: 'r1', from: 'a', to: 'b', meters: 1, resolveAsOf: '1970-01-01'),
      JourneyLeg(lineId: 'l2', routeId: 'r2', from: 'm', to: 'y', meters: 1, resolveUnknown: true),
    ]);
    final legs = [
      for (final part in journeyParts(journey.legs, [true])) ...part.draft(dateInput: null, createdAt: 0).legs,
    ];
    expect([for (final leg in legs) (leg.resolveAsOf, leg.resolveUnknown)], [('1970-01-01', false), (null, true)]);
  });

  test('뒤집은 경로: 구간·칸·이음매·경유 쪼갬이 거꾸로이고 고리의 방향이 바뀐다. 두 번 뒤집으면 처음과 같다', () {
    const journey = Journey(
      [
        JourneyLeg(lineId: 'l1', routeId: 'r1', from: 'a', to: 'b', meters: 1, direction: seqUp),
        JourneyLeg(lineId: 'l1', routeId: 'r1', from: 'b', to: 'c', meters: 2, direction: seqUp),
        JourneyLeg(lineId: 'l2', routeId: 'r2', from: 'c', to: 'd', meters: 3),
      ],
      seams: [null, SeamInfo('1987-04-01')],
      viaSplits: [ViaSplit(0, glue: true, change: false)],
      edges: [
        ['1'],
        ['2', '3'],
        ['4'],
      ],
    );
    final back = mirrorJourney(journey);
    expect([for (final leg in back.legs) (leg.from, leg.to, leg.meters, leg.direction)],
        [('d', 'c', 3, null), ('c', 'b', 2, seqDown), ('b', 'a', 1, seqDown)]);
    expect(back.edges, [
      ['4'],
      ['3', '2'],
      ['1'],
    ]);
    expect(back.seams, [const SeamInfo('1987-04-01'), null]);
    expect(back.viaSplits, [const ViaSplit(1, glue: true, change: false)]);
    expect(mirrorJourney(back), journey);
    expect(mirrorJourney(back).pathKey, journey.pathKey);
  });

  test('막힌 곳이 없으면 똑같이 돌아온다. 경계 값은 같은 역에 그대로 옮긴다', () {
    final network = _network();
    final journey = _find(network, 'a', 'z', via: ['b']);
    expect([for (final leg in journey.legs) leg.to], ['b', 'm', 'z']);
    final back = planWayBack(network, journey, date: _date, alight: [false, true]);
    expect(back.exact, isTrue);
    expect([for (final leg in back.journey.legs) leg.from], ['z', 'm', 'b']);
    // 앞은 m(내림), 뒤는 b(내리지 않음)
    expect(back.alight, [true, false]);
  });

  test('돌아오는 방향이 막힌 칸이 있으면 한 방향 구간', () {
    final network = _network(oneWays: const [NetOneWay(routeId: 'r2', edgeId: 'r2_0', from: 'm', to: 'y', period: _ongoing)]);
    final back = planWayBack(network, _find(network, 'a', 'z'), date: _date, alight: [true]);
    expect((back.exact, back.block), (false, WayBackBlock.oneWay));
  });

  test('돌아오는 방향으로 타거나 내릴 수 없는 역이 있으면 그 역', () {
    // z는 순번이 커지는 방향의 열차만 선다: 내릴 수는 있어도 거기서 거꾸로 탈 수 없다
    for (final node in ['z', 'm']) {
      final network = _network(directions: [
        NetStopDirection(routeId: 'r2', node: node, direction: seqUp, label: null, period: _ongoing),
      ]);
      final back = planWayBack(network, _find(network, 'a', 'z'), date: _date, alight: [true]);
      expect((back.block, back.node), (WayBackBlock.stopDirection, node));
    }
  });

  test('한쪽으로만 막힌 역이라도 그 역에서 타고 내리지 않으면 왕복할 수 있다', () {
    final network = _network(directions: const [
      NetStopDirection(routeId: 'r2', node: 'y', direction: seqUp, label: null, period: _ongoing),
    ]);
    expect(planWayBack(network, _find(network, 'a', 'z'), date: _date, alight: [true]).exact, isTrue);
  });

  test('견주기: 칸·승하차·날짜가 하나라도 다르면 다른 길이다', () {
    final network = _network();
    Ride ride(String from, String to, {bool fromAlighted = true, bool toAlighted = true, String? date = _date}) => Ride.draft(
          dateInput: date,
          fromAlighted: fromAlighted,
          toAlighted: toAlighted,
          legs: [
            RideLeg(
              seq: 0,
              lineId: const LineId('l1'),
              routeId: const RouteId('r1'),
              fromNode: NodeId(from),
              toNode: NodeId(to),
              lineLabel: '',
              fromLabel: '',
              toLabel: '',
            ),
          ],
        );
    expect(wayBackMismatch(network, [ride('a', 'm')], [ride('m', 'a')]), isNull);
    expect(wayBackMismatch(network, [ride('a', 'm', toAlighted: false)], [ride('m', 'a', fromAlighted: false)]), isNull);
    for (final wrong in [
      ride('m', 'b'),
      ride('a', 'm'),
      ride('m', 'a', fromAlighted: false),
      ride('m', 'a', date: '2026-11-30'),
      ride('m', 'a', date: null),
    ]) {
      expect(wayBackMismatch(network, [ride('a', 'm')], [wrong])?.block, WayBackBlock.other);
    }
    expect(wayBackMismatch(network, [ride('a', 'm')], const [])?.block, WayBackBlock.other);
  });
}
