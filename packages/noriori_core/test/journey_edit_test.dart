import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

// 이어 탄 기록 묶음: 모양 판정(journeyShape), 전체 수정의 재구성 짝짓기(planJourneyEdit), 저장된 경로 되살리기(storedJourney)
// (docs/research/v1.1.0-journey-list-design.md §4.3·§4.7·§7.2, 최종 점검 B1·B2).

const _always = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);
const _today = '2026-12-21';

typedef _Line = ({String id, String line, List<String> nodes, List<int> meters});

_Line _r(String id, String line, List<String> nodes, List<int> meters) => (id: id, line: line, nodes: nodes, meters: meters);

/// 계통마다 칸을 따로 만드는 시험 망. [passOnly]는 서지 않고 지나는 (계통, 노드), [suspended]는 운휴 중인 계통이다.
Network _net(
  List<_Line> routes, {
  Set<String> shinkansen = const {},
  Map<String, String> types = const {},
  Map<String, String> groups = const {},
  List<NetService> services = const [],
  Set<(String, String)> passOnly = const {},
  Set<String> suspended = const {},
}) {
  final edges = <NetEdge>[];
  final routeEdges = <NetRouteEdge>[];
  final stops = <NetStop>[];
  final attrs = <NetAttr>[];
  final lives = <NetLife>[];
  for (final route in routes) {
    for (var k = 0; k + 1 < route.nodes.length; k++) {
      final id = '${route.id}_$k';
      edges.add(NetEdge(id: id, n: edges.length + 1, from: route.nodes[k], to: route.nodes[k + 1], meters: route.meters[k]));
      routeEdges.add(NetRouteEdge(routeId: route.id, seq: k, edgeId: id));
      attrs.add(NetAttr(edgeId: id, lineId: route.line, operatorId: 'o', lineageId: 'lg-${route.line}', carryoverGroup: 'c', period: _always));
      lives.add(NetLife(edgeId: id, suspended: suspended.contains(route.id), period: _always));
    }
    for (final (seq, node) in route.nodes.indexed) {
      stops.add(NetStop(
          routeId: route.id, seq: seq, node: node, kmCum: null, isStop: !passOnly.contains((route.id, node)), period: _always));
    }
  }
  return Network(NetworkData(
    routes: [
      for (final route in routes)
        NetRoute(
          id: route.id,
          lineId: route.line,
          role: 'main',
          fromNode: route.nodes.first,
          toNode: route.nodes.last,
          closed: route.nodes.first == route.nodes.last,
        ),
    ],
    edges: edges,
    routeEdges: routeEdges,
    stops: stops,
    attrs: attrs,
    lives: lives,
    units: const [],
    publicNodes: {for (final route in routes) ...route.nodes},
    nodeGroups: groups,
    services: services,
    shinkansenLines: shinkansen,
    lineTypes: types,
  ));
}

JourneyMemberEnds _m(String from, String to, {int? seq, int at = 0, bool fromAlighted = true, bool toAlighted = true}) =>
    (seq: seq, createdAt: at, from: from, to: to, fromAlighted: fromAlighted, toAlighted: toAlighted);

EditSide _side(List<String> lines, Map<String, int> edges, String from, String to) =>
    EditSide(lines: lines, edges: edges, from: from, to: to);

void main() {
  group('journeyShape (§7.2, B1 구조만)', () {
    String same(String node) => const {'b2': 'b'}[node] ?? node;

    test('이어진 묶음·걷기 환승·고리 여정은 ok', () {
      expect(journeyShape([_m('a', 'b', seq: 0), _m('b', 'c', seq: 1)], same), JourneyShape.ok);
      expect(journeyShape([_m('a', 'b', seq: 0), _m('b2', 'c', seq: 1)], same), JourneyShape.ok, reason: '같은 역 묶음');
      expect(journeyShape([_m('a', 'b', seq: 0), _m('b', 'a', seq: 1)], same), JourneyShape.ok, reason: '고리');
      expect(journeyShape([_m('a', 'b')], same), JourneyShape.ok);
    });

    test('나누기 조각(같은 seq, 앞 도착 = 뒤 출발)은 ok', () {
      expect(journeyShape([_m('a', 'b', seq: 0), _m('b', 'x', seq: 1), _m('x', 'c', seq: 1)], same), JourneyShape.ok);
    });

    test('끊김·겹침·짝 어긋남과 그 자리, 차례는 겹침 > 끊김 > 짝', () {
      expect(journeyShape([_m('a', 'b', seq: 0), _m('c', 'd', seq: 1)], same), const JourneyShape(JourneyShapeKind.gap, 0));
      expect(journeyShape([_m('a', 'b', seq: 0), _m('a', 'b', seq: 0)], same), const JourneyShape(JourneyShapeKind.overlap, 0));
      expect(journeyShape([_m('a', 'b', seq: 0, toAlighted: false), _m('b', 'c', seq: 1)], same),
          const JourneyShape(JourneyShapeKind.pairMismatch, 0));
      // 짝 어긋남(0)·끊김(1)·겹침(2)이 함께면 겹침
      final mixed = [
        _m('a', 'b', seq: 0, toAlighted: false),
        _m('b', 'c', seq: 1),
        _m('x', 'y', seq: 2),
        _m('p', 'q', seq: 2),
      ];
      expect(journeyShape(mixed, same), const JourneyShape(JourneyShapeKind.overlap, 2));
      expect(journeyShape(mixed.sublist(0, 3), same), const JourneyShape(JourneyShapeKind.gap, 1));
    });

    test('사용자가 비운 자리만 있는 끊김은 확인할 것이 아니다', () {
      // 가운데 기록 삭제: 차례가 빠졌다
      expect(journeyShape([_m('a', 'b', seq: 0), _m('c', 'd', seq: 2)], same), const JourneyShape.emptied(0));
      // 가운데 구간 끄기: 한 기록을 나눈 조각이라 만든 시각이 가깝고 다르다
      final cut = [_m('a', 'b', seq: 1, at: 100), _m('c', 'd', seq: 1, at: 111)];
      expect(journeyShape(cut, same), const JourneyShape.emptied(0));
      expect(journeyShape(cut, same, strict: true).kind, JourneyShapeKind.overlap);
      expect(const JourneyShape.emptied(0).needsReview, isFalse);
      // 나눈 조각이 아닌 두 기록이 같은 차례다: 함께 저장했거나 다른 때 만들었다
      for (final at in [100, 5000]) {
        expect(journeyShape([_m('a', 'b', seq: 1, at: 100), _m('c', 'd', seq: 1, at: at)], same).kind, JourneyShapeKind.overlap);
      }
      // 어긋난 자리가 하나라도 함께 있으면 확인할 것이다
      final gap = [_m('a', 'b', seq: 0), _m('c', 'd', seq: 2), _m('x', 'y', seq: 3)];
      expect(journeyShape(gap, same), const JourneyShape(JourneyShapeKind.gap, 1));
      final pair = [_m('a', 'b', seq: 0), _m('c', 'd', seq: 2, toAlighted: false), _m('d', 'e', seq: 3)];
      expect(journeyShape(pair, same), const JourneyShape(JourneyShapeKind.gap, 0));
      expect(journeyShape(pair, same).needsReview, isTrue);
    });

    test('역을 모르는 경계는 판정하지 않는다', () {
      expect(journeyShape([(seq: 0, createdAt: 0, from: 'a', to: null, fromAlighted: true, toAlighted: true), _m('z', 'c', seq: 1)], same),
          JourneyShape.ok);
    });
  });

  group('planJourneyEdit (§4.7 가중 짝)', () {
    test('구조가 같으면 차례대로 모두 짝, 지움·옮김 없음', () {
      final old = [
        _side(['l1'], {'e1': 100, 'e2': 100}, 'a', 'b'),
        _side(['l2'], {'e3': 100}, 'b', 'c'),
      ];
      final plan = planJourneyEdit(old, old);
      expect(plan.matchOf, [0, 1]);
      expect(plan.dropped, isEmpty);
      expect(plan.moved, isEmpty);
    });

    test('가운데 노선이 바뀌면 앞뒤만 짝, 가운데는 지움 + 새 기록', () {
      final old = [
        _side(['l1'], {'e1': 100}, 'a', 'b'),
        _side(['l2'], {'e2': 100}, 'b', 'c'),
        _side(['l3'], {'e3': 100}, 'c', 'd'),
      ];
      final next = [
        _side(['l1'], {'e1': 100}, 'a', 'b'),
        _side(['l9'], {'e9': 300}, 'b', 'c'),
        _side(['l3'], {'e3': 100}, 'c', 'd'),
      ];
      final plan = planJourneyEdit(old, next);
      expect(plan.matchOf, [0, null, 2]);
      expect(plan.dropped, [1]);
    });

    test('F7: 山手(A→B)·中央·山手(C→D) → 山手 A→D 하나는 겹침이 큰 山手와 짝, 다른 쪽은 지움', () {
      final old = [
        _side(['yamanote'], {'y1': 100, 'y2': 100}, 'A', 'B'),
        _side(['chuo'], {'c1': 500}, 'B', 'C'),
        _side(['yamanote'], {'y5': 100, 'y6': 100, 'y7': 100}, 'C', 'D'),
      ];
      final next = [
        _side(['yamanote'], {'y1': 100, 'y2': 100, 'y3': 100, 'y4': 100, 'y5': 100, 'y6': 100, 'y7': 100}, 'A', 'D'),
      ];
      final plan = planJourneyEdit(old, next);
      expect(plan.matchOf, [2], reason: '세 칸이 겹친 뒤쪽 山手');
      expect(plan.dropped, [0, 1]);
      expect(plan.moved, [0], reason: '겹침 3/7 < 0.5');
    });

    test('겹침 0이고 끝이 하나도 닿지 않으면 짝 불가', () {
      final plan = planJourneyEdit([_side(['l1'], {'e1': 100}, 'a', 'b')], [_side(['l1'], {'e8': 100}, 'x', 'y')]);
      expect(plan.matchOf, [null]);
      expect(plan.dropped, [0]);
      // 끝이 닿으면 겹침 0이라도 짝(옮김)
      final touch = planJourneyEdit([_side(['l1'], {'e1': 100}, 'a', 'b')], [_side(['l1'], {'e8': 100}, 'a', 'y')]);
      expect(touch.matchOf, [0]);
      expect(touch.moved, [0]);
    });

    test('법적 노선 열이 다르면 짝 불가, 차례를 거스르지 않는다', () {
      final old = [_side(['l1'], {'e1': 100}, 'a', 'b'), _side(['l2'], {'e2': 100}, 'b', 'c')];
      final next = [_side(['l2'], {'e2': 100}, 'a', 'b'), _side(['l1'], {'e1': 100}, 'b', 'c')];
      final plan = planJourneyEdit(old, next);
      expect([for (final m in plan.matchOf) m].where((m) => m != null).length, 1, reason: '교차 짝은 하나만');
    });
  });

  group('storedJourney (B2)', () {
    final day = DateSpan.parse(_today);
    Network net() => _net([
          _r('ry', 'ly', ['s', 'y', 'w'], [700, 800]),
          _r('rc', 'lc', ['w', 'k'], [6600]),
          _r('rt', 'lt', ['u', 'k', 't'], [3000, 1300]),
        ]);

    List<RideLeg> saved(Journey journey, List<bool> alight) => [
          for (final part in journeyParts(journey.legs, alight, viaSplits: journey.viaSplits))
            for (final (seq, leg) in part.legs.indexed)
              RideLeg(
                seq: seq,
                lineId: LineId(leg.lineId),
                routeId: RouteId(leg.routeId),
                fromNode: NodeId(leg.from),
                toNode: NodeId(leg.to),
                direction: leg.direction,
                lineLabel: '',
                fromLabel: '',
                toLabel: '',
              ),
        ];

    test('저장 → 되살림의 칸 열(pathKey)이 같다', () {
      final network = net();
      final journey = planJourney(network, 's', 't', date: day, today: _today) as Journey;
      final back = storedJourney(network, saved(journey, [true, true]), date: _today);
      expect(back.pathKey, journey.pathKey);
      expect(back.meters, journey.meters);
      expect(back.dated, isTrue);
      expect([for (final leg in back.legs) leg.routeId], ['ry', 'rc', 'rt']);
    });

    test('경유 쪼갬: 내리지 않아 붙인 구간도 칸 열이 같고, 쪼갠 두 구간은 경유 쪼갬으로 되살린다', () {
      final network = net();
      final journey = planJourney(network, 's', 't', date: day, today: _today, via: ['y'], viaChange: [false]) as Journey;
      expect(journey.viaSplits, isNotEmpty);
      final glued = saved(journey, List.filled(journey.legs.length - 1, false));
      expect(glued.length, journey.legs.length - 1, reason: '붙임');
      expect(storedJourney(network, glued, date: _today).pathKey, journey.pathKey);
      final kept = saved(journey, List.filled(journey.legs.length - 1, true));
      final back = storedJourney(network, kept, date: _today);
      expect(back.pathKey, journey.pathKey);
      expect(back.viaSplits.map((s) => s.boundary), [0]);
      expect(back.viaSplits.single.glue, isTrue);
    });

    test('이관 이음매: 저장된 구간에서도 그날 망의 이음매를 되살린다(처음 꺼지는 경계)', () {
      // l의 a–b–c–d에서 c–d가 2010년에 h로 넘어갔다
      const before = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: '2010-04-01', toHi: '2010-04-01');
      const after = NetPeriod.fromRow(fromLo: '2010-04-01', fromHi: '2010-04-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);
      NetAttr attr(String edge, String line, NetPeriod period) =>
          NetAttr(edgeId: edge, lineId: line, operatorId: 'o_$line', lineageId: 'lg', carryoverGroup: 'c', period: period);
      NetStop stop(String route, int seq, String node, NetPeriod period) =>
          NetStop(routeId: route, seq: seq, node: node, kmCum: null, isStop: true, period: period);
      final network = Network(NetworkData(
        routes: const [
          NetRoute(id: 'o', lineId: 'l', role: 'main', fromNode: 'a', toNode: 'd', closed: false),
          NetRoute(id: 'h', lineId: 'hl', role: 'main', fromNode: 'c', toNode: 'd', closed: false),
        ],
        edges: const [
          NetEdge(id: 'ab', n: 1, from: 'a', to: 'b', meters: 1000),
          NetEdge(id: 'bc', n: 2, from: 'b', to: 'c', meters: 1000),
          NetEdge(id: 'cd', n: 3, from: 'c', to: 'd', meters: 1000),
        ],
        routeEdges: const [
          NetRouteEdge(routeId: 'o', seq: 0, edgeId: 'ab'),
          NetRouteEdge(routeId: 'o', seq: 1, edgeId: 'bc'),
          NetRouteEdge(routeId: 'o', seq: 2, edgeId: 'cd'),
          NetRouteEdge(routeId: 'h', seq: 0, edgeId: 'cd'),
        ],
        stops: [
          for (final (seq, node) in ['a', 'b', 'c', 'd'].indexed) stop('o', seq, node, _always),
          stop('h', 0, 'c', after),
          stop('h', 1, 'd', after),
        ],
        attrs: [attr('ab', 'l', _always), attr('bc', 'l', _always), attr('cd', 'l', before), attr('cd', 'hl', after)],
        lives: const [
          NetLife(edgeId: 'ab', suspended: false, period: _always),
          NetLife(edgeId: 'bc', suspended: false, period: _always),
          NetLife(edgeId: 'cd', suspended: false, period: _always),
        ],
        units: const [],
        publicNodes: const {'a', 'b', 'c', 'd'},
        nodeGroups: const {},
      ));
      final journey = planJourney(network, 'a', 'd', date: day, today: _today) as Journey;
      expect(journey.seams, [const SeamInfo('2010-04-01')]);
      final back = storedJourney(network, saved(journey, [true]), date: _today);
      expect(back.seams, journey.seams);
      expect(back.pathKey, journey.pathKey);
      expect(storedJourney(network, saved(journey, [true])).seams, isEmpty, reason: '날짜 모름은 이음매를 보지 않는다');
    });

    test('날짜 모름이면 날 없는 경로(dated 거짓)', () {
      final network = net();
      final journey = planJourney(network, 's', 't', date: day, today: _today) as Journey;
      final back = storedJourney(network, saved(journey, [true, true]));
      expect(back.dated, isFalse);
      expect(back.pathKey, journey.pathKey);
    });
  });
}
