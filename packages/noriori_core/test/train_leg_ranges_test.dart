import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

// 같은 역을 두 번 지나는 길에서 기록과 구간의 짝, 한 방향 띠의 모든 구간 (DESIGN §6.1·§2.13). 만든 판으로 규칙만 본다.

const _always = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);
const _ended = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: '2000-01-01', toHi: '2000-01-01');

Network _network(List<(String, String, List<String>)> lines, {List<NetNamedTrain> trains = const [], List<NetCorridor> corridors = const []}) {
  final edges = [
    for (final (k, (route, _, nodes)) in lines.indexed)
      for (var i = 0; i + 1 < nodes.length; i++) NetEdge(id: '$route-$i', n: k * 10 + i + 1, from: nodes[i], to: nodes[i + 1], meters: 1000),
  ];
  return Network(NetworkData(
    asOf: '2026-12-01',
    routes: [for (final (route, line, nodes) in lines) NetRoute(id: route, lineId: line, role: 'main', fromNode: nodes.first, toNode: nodes.last, closed: false)],
    edges: edges,
    routeEdges: [for (final edge in edges) NetRouteEdge(routeId: edge.id.split('-').first, seq: int.parse(edge.id.split('-').last), edgeId: edge.id)],
    stops: [
      for (final (route, _, nodes) in lines)
        for (final (i, node) in nodes.indexed)
          NetStop(routeId: route, seq: i, node: node, kmCum: i.toDouble(), isStop: true, isEndPoint: false, period: _always),
    ],
    attrs: [
      for (final (route, line, nodes) in lines)
        for (var i = 0; i + 1 < nodes.length; i++)
          NetAttr(edgeId: '$route-$i', lineId: line, operatorId: 'o', lineageId: line, carryoverGroup: line, period: _always),
    ],
    lives: [for (final edge in edges) NetLife(edgeId: edge.id, suspended: false, period: _always)],
    units: const [],
    publicNodes: {for (final (_, _, nodes) in lines) ...nodes},
    nodeGroups: const {},
    trains: trains,
    corridors: corridors,
  ));
}

NetNamedTrain _train(String id, List<NetServicePart> parts, List<(int, String)> stops, {NetPeriod period = _always}) => NetNamedTrain(
      id: id,
      kind: 'ltd_exp',
      cadence: 'daily',
      period: period,
      editions: [
        NetTrainEdition(period: period, startKnown: true, stopsKnown: true, paths: [
          NetTrainPath(
            index: 0,
            isDefault: true,
            parts: parts,
            stops: [for (final (part, node) in stops) NetTrainStop(part: part, node: node, use: TrainStopUse.stop)],
          ),
        ]),
      ],
    );

JourneyLeg _leg(String line, String route, String from, String to, {String direction = seqUp}) =>
    JourneyLeg(lineId: line, routeId: route, from: from, to: to, meters: 1000, direction: direction);

void main() {
  group('A→B→C→B→D: B를 두 번 지나는 길', () {
    const lines = [('r1', 'l1', ['a', 'b', 'c']), ('r2', 'l2', ['b', 'd'])];
    // 열차 x는 C에서 방향을 바꿔 B로 돌아온다. 열차 y는 B에서 D로 간다
    const back = [NetServicePart(routeId: 'r1', from: 'a', to: 'c'), NetServicePart(routeId: 'r1', from: 'c', to: 'b')];
    const on = [NetServicePart(routeId: 'r2', from: 'b', to: 'd')];
    final legs = [
      _leg('l1', 'r1', 'a', 'b'),
      _leg('l1', 'r1', 'b', 'c'),
      _leg('l1', 'r1', 'c', 'b', direction: seqDown),
      _leg('l2', 'r2', 'b', 'd'),
    ];
    const trains = ['x', 'x', 'x', 'y'];
    const alight = [false, false, true];
    Network net({NetPeriod x = _always, NetPeriod y = _always}) => _network(lines, trains: [
          _train('x', back, const [(0, 'a'), (0, 'b'), (0, 'c'), (1, 'b')], period: x),
          _train('y', on, const [(0, 'b'), (0, 'd')], period: y),
        ]);
    List<String?> kept(Network network) =>
        keptTrains(network, Journey(legs, day: DateSpan.parse('2026-12-01'), dated: true), alight, trains: trains, date: '2026-12-01');

    test('기록은 제가 차지하는 구간 번호를 안다', () {
      final parts = journeyParts(legs, alight, trains: trains);
      expect([for (final part in parts) (part.first, part.last, part.namedTrainId)], [(0, 2, 'x'), (3, 3, 'y')]);
    });

    test('지킬 수 없는 열차의 구간만 비운다', () {
      expect(kept(net()), same(trains));
      expect(kept(net(x: _ended)), [null, null, null, 'y']);
      expect(kept(net(y: _ended)), ['x', 'x', 'x', null]);
      expect(kept(net(x: _ended, y: _ended)), [null, null, null, null]);
    });
  });

  test('경유에서 쪼갠 구간을 붙여도 원래 구간 번호를 센다', () {
    final legs = [_leg('l1', 'r1', 'a', 'b'), _leg('l1', 'r1', 'b', 'c'), _leg('l2', 'r2', 'c', 'd'), _leg('l3', 'r3', 'd', 'e')];
    final parts = journeyParts(legs, [false, true, true], viaSplits: const [ViaSplit(0, glue: true, change: false)]);
    expect([for (final part in parts) (part.first, part.last, part.legs.length)], [(0, 1, 1), (2, 2, 1), (3, 3, 1)]);
  });

  group('한 방향 띠', () {
    // 고리: r1로 들어와 r2로 c→d→e, r3으로 e→c를 돈다. 띠는 이 차례로만 달린다
    const lines = [('r1', 'l1', ['a', 'c']), ('r2', 'l2', ['c', 'd', 'e']), ('r3', 'l3', ['e', 'f', 'c'])];
    const parts = [
      NetServicePart(routeId: 'r1', from: 'a', to: 'c'),
      NetServicePart(routeId: 'r2', from: 'c', to: 'e'),
      NetServicePart(routeId: 'r3', from: 'e', to: 'c'),
    ];
    List<bool> flags(List<JourneyLeg> legs, {bool forward = true}) => defaultAlightedFlags(
          _network(lines, corridors: [NetCorridor(id: 'tc', tier: 'A', period: _always, parts: parts, forward: forward)]),
          Journey(legs, day: DateSpan.parse('2026-12-01'), dated: true),
          [for (var i = 0; i + 1 < legs.length; i++) const BoundaryCall(BoundaryKind.through)],
        );
    final enter = _leg('l1', 'r1', 'a', 'c');

    test('띠가 달리는 차례면 끝까지 갈아타지 않는다', () {
      expect(flags([enter, _leg('l2', 'r2', 'c', 'e'), _leg('l3', 'r3', 'e', 'c')]), [false, false]);
      expect(flags([enter, _leg('l2', 'r2', 'c', 'd')]), [false]);
    });

    test('첫 구간만 맞고 다음 구간에서 거슬러 가면 환승이다', () {
      final wrong = [enter, _leg('l3', 'r3', 'c', 'e', direction: seqDown)];
      expect(flags(wrong), [true]);
      expect(flags(wrong, forward: false), [false], reason: '두 방향 띠면 넘어간다');
      expect(flags([enter, _leg('l2', 'r2', 'c', 'e'), _leg('l3', 'r3', 'f', 'e', direction: seqDown)]), [false, true]);
    });
  });
}
