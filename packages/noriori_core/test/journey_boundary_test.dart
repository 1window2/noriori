import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

// 한 번에 기록의 경계 판정 (DESIGN §6.1, v1.1.0 설계 §3.3·§11.1·§12.1). 실제 판 사례는 store의 journey_boundary_real_test다.

const _ongoing = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);

/// 계통 하나를 노드 차례대로 만든다. [nonStop]의 노드는 정차하지 않는 행(분기점)이다.
({NetRoute route, List<NetEdge> edges, List<NetRouteEdge> routeEdges, List<NetStop> stops, List<NetAttr> attrs})
    _line(String id, String line, List<String> nodes,
        {Set<String> nonStop = const {}, Map<String, List<NetPeriod>> gaps = const {}, required int n0}) {
  final edges = [
    for (var i = 0; i + 1 < nodes.length; i++)
      NetEdge(id: '$id-$i', n: n0 + i, from: nodes[i], to: nodes[i + 1], meters: 1000),
  ];
  return (
    route: NetRoute(id: id, lineId: line, role: 'main', fromNode: nodes.first, toNode: nodes.last, closed: false),
    edges: edges,
    routeEdges: [for (final (i, e) in edges.indexed) NetRouteEdge(routeId: id, seq: i, edgeId: e.id)],
    stops: [
      for (final (i, node) in nodes.indexed)
        NetStop(
            routeId: id,
            seq: i,
            node: node,
            kmCum: i.toDouble(),
            isStop: !nonStop.contains(node),
            isEndPoint: nonStop.contains(node),
            period: _ongoing,
            gaps: gaps[node] ?? const []),
    ],
    attrs: [
      for (final e in edges)
        NetAttr(edgeId: e.id, lineId: line, operatorId: 'o', lineageId: 'lg-$line', carryoverGroup: 'c-$line', period: _ongoing),
    ],
  );
}

/// r1(l1): a – x – c, r2(l2): x – q – r, r3(l3): y – z(x와 같은 역 묶음), r4(l4): j(분기점) – k, r5(l5): j – m
/// [xGaps]는 r1의 x 정차 공백이다.
Network _network({
  List<NetService> services = const [],
  List<NetStopDirection> stopDirections = const [],
  List<NetPeriod> xGaps = const [],
}) =>
    _build([
      _line('r1', 'l1', ['a', 'x', 'c'], gaps: {'x': xGaps}, n0: 1),
      _line('r2', 'l2', ['x', 'q', 'r'], n0: 10),
      _line('r3', 'l3', ['y', 'z'], n0: 20),
      _line('r4', 'l4', ['h', 'j', 'k'], nonStop: {'j'}, n0: 30),
      _line('r5', 'l5', ['j', 'm'], nonStop: {'j'}, n0: 40),
    ], nodeGroups: const {'x': 'g-x', 'y': 'g-x'}, services: services, stopDirections: stopDirections);

/// 닫힌 고리 loop(ll): s – t – u – s(이음매 s가 순번 0·3), 곁가지 r9(l9): s – w
Network _loopNetwork({List<NetStopDirection> stopDirections = const []}) => _build([
      _line('loop', 'll', ['s', 't', 'u', 's'], n0: 50),
      _line('r9', 'l9', ['s', 'w'], n0: 60),
    ], stopDirections: stopDirections);

Network _build(
  List<({NetRoute route, List<NetEdge> edges, List<NetRouteEdge> routeEdges, List<NetStop> stops, List<NetAttr> attrs})> parts, {
  Map<String, String> nodeGroups = const {},
  List<NetService> services = const [],
  List<NetStopDirection> stopDirections = const [],
}) {
  final edges = [for (final p in parts) ...p.edges];
  return Network(NetworkData(
    routes: [for (final p in parts) p.route],
    edges: edges,
    routeEdges: [for (final p in parts) ...p.routeEdges],
    stops: [for (final p in parts) ...p.stops],
    attrs: [for (final p in parts) ...p.attrs],
    lives: [for (final e in edges) NetLife(edgeId: e.id, suspended: false, period: _ongoing)],
    units: const [],
    publicNodes: {for (final p in parts) ...p.stops.map((stop) => stop.node)},
    nodeGroups: nodeGroups,
    services: services,
    stopDirections: stopDirections,
  ));
}

JourneyLeg _leg(String line, String route, String from, String to) =>
    JourneyLeg(lineId: line, routeId: route, from: from, to: to, meters: 1000);

SelectorLink _link(int seq, String kind, String other, {String? side, String? next, String? otherNode, String from = '1900-01-01'}) =>
    SelectorLink(
      seq: seq,
      kind: kind,
      otherLineId: other,
      otherRouteId: null,
      validFromLo: from,
      validFromHi: from,
      validToLo: DateSpan.maxDate,
      validToHi: DateSpan.maxDate,
      side: side,
      nextStop: next,
      otherNode: otherNode,
    );

void main() {
  final day = DateSpan.parse('2026-12-01');
  BoundaryCall judge(Network net, JourneyLeg a, JourneyLeg b,
          {List<SelectorLink> linksA = const [], List<SelectorLink> linksB = const [], DateSpan? on}) =>
      judgeBoundary(net, a, b, linksA: linksA, linksB: linksB, day: on ?? day);

  group('판정 7갈래', () {
    test('C: 나아가는 쪽 연결이 있으면 직통 가능, 토글, 처음 켜짐', () {
      // a→x는 순번이 커지는 쪽이라 연결의 분기 자리는 down이다
      final call = judge(_network(), _leg('l1', 'r1', 'a', 'x'), _leg('l2', 'r2', 'x', 'r'),
          linksA: [_link(1, 'continue', 'l2', side: 'down', next: 'q')]);
      expect(call.kind, BoundaryKind.through);
      expect([call.toggle, call.through, call.defaultAlighted], [true, true, true]);
    });

    test('이음매(이관 지점): 토글이면 처음 꺼짐, 환승 고정이면 그대로 켜짐, 이음매는 판정에 실린다 (그날 설계 §3.4)', () {
      const seam = SeamInfo('1997-10-01');
      final through = judgeBoundary(_network(), _leg('l1', 'r1', 'a', 'x'), _leg('l2', 'r2', 'x', 'r'),
          linksA: [_link(1, 'continue', 'l2', side: 'down', next: 'q')], linksB: const [], day: day, seam: seam);
      expect([through.toggle, through.through, through.defaultAlighted], [true, true, false]);
      expect(through.seam, seam);
      expect(through, isNot(BoundaryCall(through.kind, viaChange: through.viaChange, service: through.byService)), reason: '이음매도 같음에 든다');
      final early = judgeBoundaryEarly(_network(), _leg('l1', 'r1', 'a', 'x'), _leg('l2', 'r2', 'x', 'r'), day: day, seam: seam);
      expect(early?.seam, early == null ? null : seam);
      // 환승 고정(X)·통과(P)는 이음매가 있어도 자동이다
      expect(const BoundaryCall(BoundaryKind.cut, seam: seam).defaultAlighted, isTrue);
      expect(const BoundaryCall(BoundaryKind.passed, seam: seam).defaultAlighted, isFalse);
      expect(SeamInfo.of('2015-03-14', '2015-03-14'), const SeamInfo('2015-03-14'));
    });

    test('R: 연결은 있으나 반대쪽에서 들어오면 방향 전환', () {
      // c→x는 순번이 작아지는 쪽(분기 자리 up)이다. 연결은 down 쪽이다
      final call = judge(_network(), _leg('l1', 'r1', 'c', 'x'), _leg('l2', 'r2', 'x', 'r'),
          linksA: [_link(1, 'continue', 'l2', side: 'down', next: 'q')]);
      expect(call.kind, BoundaryKind.reversal);
      expect([call.toggle, call.through, call.defaultAlighted], [true, true, true]);
    });

    test('C: 뒤 계통 쪽 연결로도 판정한다(분기 자리는 뒤집어 본다)', () {
      // x→r은 순번이 커진다. 앞 노선(l1)은 그 반대쪽(up)에 붙는다
      final call = judge(_network(), _leg('l1', 'r1', 'a', 'x'), _leg('l2', 'r2', 'x', 'r'),
          linksB: [_link(0, 'branch', 'l1', side: 'up', next: 'a')]);
      expect(call.kind, BoundaryKind.through);
    });

    test('S: 운행 계통 표가 이어 적으면 연결이 없어도 직통 가능', () {
      const service = NetService(id: 's', closed: false, editions: [
        NetServiceEdition(parts: [
          NetServicePart(routeId: 'r1', from: 'a', to: 'x'),
          NetServicePart(routeId: 'r2', from: 'x', to: 'r'),
        ]),
      ]);
      final net = _network(services: [service]);
      final a = _leg('l1', 'r1', 'a', 'x');
      final b = _leg('l2', 'r2', 'x', 'r');
      expect(judge(net, a, b).kind, BoundaryKind.service);
      // 거꾸로 탄 경로도 같은 계통이다
      expect(judge(net, _leg('l2', 'r2', 'r', 'x'), _leg('l1', 'r1', 'x', 'a')).kind, BoundaryKind.service);
      // 연결 없이 정할 수 있어 화면이 연결을 읽지 않는다
      expect(judgeBoundaryEarly(net, a, b, day: day)?.kind, BoundaryKind.service);
      expect(judge(net, a, b).through, isTrue);
    });

    test('P: 같은 노드에서 내릴 수 없는 분기점은 통과 고정, 처음 꺼짐', () {
      final net = _network();
      final call = judge(net, _leg('l4', 'r4', 'h', 'j'), _leg('l5', 'r5', 'j', 'm'),
          linksA: [_link(1, 'branch', 'l5', side: 'down', next: 'm')]);
      expect(call.kind, BoundaryKind.passed);
      expect([call.toggle, call.through, call.defaultAlighted], [false, false, false]);
      expect(judgeBoundaryEarly(net, _leg('l4', 'r4', 'h', 'j'), _leg('l5', 'r5', 'j', 'm'), day: day)?.kind, BoundaryKind.passed);
    });

    test('W: 다른 노드로 갈아타면 환승 고정, 처음 켜짐', () {
      final call = judge(_network(), _leg('l1', 'r1', 'a', 'x'), _leg('l3', 'r3', 'y', 'z'));
      expect(call.kind, BoundaryKind.walk);
      expect([call.toggle, call.through, call.defaultAlighted], [false, false, true]);
    });

    test('W: 한쪽이 서지 않아도 다른 노드면 통과가 아니라 환승이다', () {
      // h–j(분기점)에서 다른 노드 y로: 같은 노드가 아니라 P를 건너뛴다
      final call = judge(_network(), _leg('l4', 'r4', 'h', 'j'), _leg('l3', 'r3', 'y', 'z'));
      expect(call.kind, BoundaryKind.walk);
    });

    test('C: 다른 노드라도 연결이 건너편 노드를 적으면 직통 가능', () {
      final call = judge(_network(), _leg('l1', 'r1', 'a', 'x'), _leg('l3', 'r3', 'y', 'z'),
          linksA: [_link(1, 'continue', 'l3', side: 'down', otherNode: 'y')]);
      expect(call.kind, BoundaryKind.through);
    });

    test('X: 연결이 환승뿐이면 환승 고정', () {
      final call = judge(_network(), _leg('l1', 'r1', 'a', 'x'), _leg('l2', 'r2', 'x', 'r'),
          linksA: [_link(1, 'transfer', 'l2')]);
      expect(call.kind, BoundaryKind.cut);
      expect([call.toggle, call.through, call.defaultAlighted], [false, false, true]);
    });

    test('U: 근거가 없으면 토글, 처음 켜짐, 직통 가능 표시 없음', () {
      final call = judge(_network(), _leg('l1', 'r1', 'a', 'x'), _leg('l2', 'r2', 'x', 'r'));
      expect(call.kind, BoundaryKind.unknown);
      expect([call.toggle, call.through, call.defaultAlighted], [true, false, true]);
    });

    test('다른 노선을 가리키는 연결·역 사이 분기는 보지 않는다', () {
      final call = judge(_network(), _leg('l1', 'r1', 'a', 'x'), _leg('l2', 'r2', 'x', 'r'), linksA: [
        _link(1, 'continue', 'l9', side: 'down'),
        const SelectorLink(seq: 1, kind: 'continue', otherLineId: 'l2', otherRouteId: null, validFromLo: '1900-01-01', validToHi: DateSpan.maxDate, midway: true),
      ]);
      expect(call.kind, BoundaryKind.unknown);
    });
  });

  group('날짜', () {
    test('범위 날짜가 연결 기간에 반만 걸치면 잠그지 않고 직통 가능', () {
      final links = [_link(1, 'continue', 'l2', side: 'down', from: '1995-04-01')];
      final a = _leg('l1', 'r1', 'a', 'x');
      final b = _leg('l2', 'r2', 'x', 'r');
      expect(judge(_network(), a, b, linksA: links, on: DateSpan.parse('1995-XX-XX')).kind, BoundaryKind.through);
      // 연결 전이면 근거가 없다
      expect(judge(_network(), a, b, linksA: links, on: DateSpan.parse('1990-05-05')).kind, BoundaryKind.unknown);
      // 날짜 모름은 모든 날이다
      expect(judgeBoundary(_network(), a, b, linksA: links, linksB: const [], day: null).kind, BoundaryKind.through);
    });

    test('환승 연결이 그날 이미 끝났으면 고정하지 않는다', () {
      final links = [
        const SelectorLink(seq: 1, kind: 'transfer', otherLineId: 'l2', otherRouteId: null, validFromLo: '1900-01-01', validToHi: '1990-01-01'),
      ];
      final call = judge(_network(), _leg('l1', 'r1', 'a', 'x'), _leg('l2', 'r2', 'x', 'r'), linksA: links);
      expect(call.kind, BoundaryKind.unknown);
    });
  });

  test('통과 고정은 두 구간이 같은 노드에서 만날 때만: 같은 역의 다른 노드면 서지 않는 날이어도 통과가 아니다', () {
    // r1의 x는 그날 정차 공백이고, r3의 y는 x와 같은 역 묶음의 다른 노드다
    final net = _network(xGaps: const [_ongoing]);
    final a = _leg('l1', 'r1', 'a', 'x');
    expect(judgeBoundaryEarly(net, a, _leg('l2', 'r2', 'x', 'r'), day: day)?.kind, BoundaryKind.passed);
    expect(judgeBoundaryEarly(net, a, _leg('l3', 'r3', 'y', 'z'), day: day), isNull);
    expect(judge(net, a, _leg('l3', 'r3', 'y', 'z')).kind, isNot(BoundaryKind.passed));
  });

  group('정차 방향 이름(설계 §11.1)', () {
    // x는 계통 순서가 커지는 열차(seq_up)만 선다. 연결의 분기 자리 이름(down)을 그대로 넘기면 늘 막혀 통과가 된다
    final oneWay = [const NetStopDirection(routeId: 'r1', node: 'x', direction: seqUp, period: _ongoing)];

    test('서는 방향으로 들어오면 내릴 수 있다', () {
      final call = judge(_network(stopDirections: oneWay), _leg('l1', 'r1', 'a', 'x'), _leg('l2', 'r2', 'x', 'r'));
      expect(call.kind, isNot(BoundaryKind.passed));
    });

    test('서지 않는 방향으로 들어오면 통과 고정', () {
      final call = judge(_network(stopDirections: oneWay), _leg('l1', 'r1', 'c', 'x'), _leg('l2', 'r2', 'x', 'r'));
      expect(call.kind, BoundaryKind.passed);
    });
  });

  group('고리 계통 방향(설계 §13.1)', () {
    // 이음매 s는 순번 0과 3이다. u→s는 순번이 커지며 들어오고(3), t→s는 작아지며 들어온다(0)
    final oneWay = [const NetStopDirection(routeId: 'loop', node: 's', direction: seqUp, period: _ongoing)];

    test('이음매로 들어오는 방향은 이웃 노드 순번에 가까운 쪽으로 읽는다(정차 방향)', () {
      final net = _loopNetwork(stopDirections: oneWay);
      final b = _leg('l9', 'r9', 's', 'w');
      expect(judge(net, _leg('ll', 'loop', 'u', 's'), b).kind, isNot(BoundaryKind.passed));
      expect(judge(net, _leg('ll', 'loop', 't', 's'), b).kind, BoundaryKind.passed);
    });

    test('이음매로 들어오는 방향은 이웃 노드 순번에 가까운 쪽으로 읽는다(분기 자리)', () {
      final net = _loopNetwork();
      final b = _leg('l9', 'r9', 's', 'w');
      // 순번 3 자리의 연결은 순번이 커지는 쪽(down)으로 나아가는 열차가 탄다
      final links = [_link(3, 'continue', 'l9', side: 'down', next: 'w')];
      expect(judge(net, _leg('ll', 'loop', 'u', 's'), b, linksA: links).kind, BoundaryKind.through);
      expect(judge(net, _leg('ll', 'loop', 't', 's'), b, linksA: links).kind, BoundaryKind.reversal);
    });

    test('이음매를 떠나는 방향도 이웃 노드 순번으로 읽는다', () {
      final net = _loopNetwork();
      final a = _leg('l9', 'r9', 'w', 's');
      // 고리 쪽 연결: 앞 노선(l9)은 뒤 구간이 떠나는 쪽의 반대에 붙는다
      final links = [_link(0, 'branch', 'l9', side: 'up', next: 'w')];
      // s(0)→t(1)은 순번이 커지는 쪽이라 반대쪽 up에 붙은 연결과 맞는다
      expect(judge(net, a, _leg('ll', 'loop', 's', 't'), linksB: links).kind, BoundaryKind.through);
      // s(3)→u(2)는 작아지는 쪽이다. 첫 행(0)으로 읽으면 커지는 쪽으로 뒤집혀 직통이 된다
      expect(judge(net, a, _leg('ll', 'loop', 's', 'u'), linksB: links).kind, BoundaryKind.reversal);
    });
  });

  group('날짜 모름의 통과 고정(설계 §13.4)', () {
    // x는 오늘을 포함해 지금까지 서지 않는다
    final gap = [
      const NetPeriod.fromRow(fromLo: '2026-01-01', fromHi: '2026-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate),
    ];
    final a = _leg('l1', 'r1', 'a', 'x');
    final b = _leg('l2', 'r2', 'x', 'r');

    test('입력한 날이 정차 공백이면 통과 고정', () {
      final net = _network(xGaps: gap);
      expect(judgeBoundaryEarly(net, a, b, day: day)?.kind, BoundaryKind.passed);
      expect(judge(net, a, b).kind, BoundaryKind.passed);
    });

    test('날짜 모름이면 오늘(길을 찾은 망의 날)의 정차 공백으로 잠그지 않는다', () {
      final net = _network(xGaps: gap);
      expect(judgeBoundaryEarly(net, a, b, day: day, dated: false), isNull);
      expect(judgeBoundary(net, a, b, linksA: const [], linksB: const [], day: day, dated: false).kind, BoundaryKind.unknown);
      // 구조상 서지 않는 분기점은 날짜 모름이어도 통과 고정이다
      expect(judgeBoundaryEarly(net, _leg('l4', 'r4', 'h', 'j'), _leg('l5', 'r5', 'j', 'm'), day: day, dated: false)?.kind,
          BoundaryKind.passed);
    });
  });

  group('Network 정차 도우미', () {
    test('stopsOn: 정차 행·표시 역·그날 기간', () {
      final net = _network();
      expect(net.stopsOn('r1', 'x', day), isTrue);
      expect(net.stopsOn('r4', 'j', day), isFalse);
      expect(net.stopsOn('r4', 'j', null), isFalse);
      expect(net.stopsOn('r1', 'q', day), isFalse);
    });

    test('hasStopRow: 기간과 무관한 구조 판정', () {
      final net = _network();
      expect(net.hasStopRow(['r4', 'r5'], 'j'), isFalse);
      expect(net.hasRow(['r4', 'r5'], 'j'), isTrue);
      expect(net.hasStopRow(['r1'], 'x'), isTrue);
    });

    test('seqAt: 고리처럼 같은 노드가 둘이면 가까운 순번', () {
      final loop = _line('loop', 'll', ['s', 't', 'u', 's'], n0: 50);
      final net = Network(NetworkData(
        routes: [loop.route],
        edges: loop.edges,
        routeEdges: loop.routeEdges,
        stops: loop.stops,
        attrs: loop.attrs,
        lives: [for (final e in loop.edges) NetLife(edgeId: e.id, suspended: false, period: _ongoing)],
        units: const [],
        publicNodes: const {'s', 't', 'u'},
        nodeGroups: const {},
      ));
      expect(net.seqAt('loop', 's', day), 0);
      expect(net.seqAt('loop', 's', day, near: 2), 3);
      expect(net.seqAt('loop', 's', day, near: 1), 0);
      expect(net.seqAt('loop', 'nowhere', day), isNull);
    });
  });
}
