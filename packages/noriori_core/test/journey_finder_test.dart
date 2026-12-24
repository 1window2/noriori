import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

// 경로 찾기 (DESIGN §6.1, 9회차 4차 점검 R4B-24).

const _ongoing = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);
const _before2000 = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: '2000-01-01', toHi: '2000-01-01');

NetStop _stop(String routeId, int seq, String node) =>
    NetStop(routeId: routeId, seq: seq, node: node, kmCum: null, isStop: true, period: _ongoing);

NetAttr _attr(String edge, String line) =>
    NetAttr(edgeId: edge, lineId: line, operatorId: 'o', lineageId: 'lg-$line', carryoverGroup: 'c-$line', period: _ongoing);

/// 계통 one: p–q (1 km). 2000년 전에는 p→q 한 방향이다.
/// 계통 alt: q–r–p (2 km + 2 km). 양쪽으로 다닌다.
Network _network() => Network(
      NetworkData(
        routes: const [
          NetRoute(id: 'one', lineId: 'l1', role: 'main', fromNode: 'p', toNode: 'q', closed: false),
          NetRoute(id: 'alt', lineId: 'l2', role: 'main', fromNode: 'q', toNode: 'p', closed: false),
        ],
        edges: const [
          NetEdge(id: 'pq', n: 1, from: 'p', to: 'q', meters: 1000),
          NetEdge(id: 'qr', n: 2, from: 'q', to: 'r', meters: 2000),
          NetEdge(id: 'rp', n: 3, from: 'r', to: 'p', meters: 2000),
        ],
        routeEdges: const [
          NetRouteEdge(routeId: 'one', seq: 0, edgeId: 'pq'),
          NetRouteEdge(routeId: 'alt', seq: 0, edgeId: 'qr'),
          NetRouteEdge(routeId: 'alt', seq: 1, edgeId: 'rp'),
        ],
        stops: [_stop('one', 0, 'p'), _stop('one', 1, 'q'), _stop('alt', 0, 'q'), _stop('alt', 1, 'r'), _stop('alt', 2, 'p')],
        attrs: [_attr('pq', 'l1'), _attr('qr', 'l2'), _attr('rp', 'l2')],
        lives: [for (final e in const ['pq', 'qr', 'rp']) NetLife(edgeId: e, suspended: false, period: _ongoing)],
        units: const [],
        publicNodes: const {'p', 'q', 'r'},
        nodeGroups: const {},
        oneWays: const [NetOneWay(routeId: 'one', edgeId: 'pq', from: 'p', to: 'q', period: _before2000)],
      ),
    );

void main() {
  DateSpan day(String raw) => DateSpan.parse(raw);

  group('그날 소속·막 탄 자리 (그날 설계 §2.1·§2.6)', () {
    test('같은 사슬이라도 그날 그 칸을 가진 노선의 계통만 지난다(노선 차례가 앞선 옛 노선이 아님)', () {
      final network = _ownership();
      expect([for (final leg in findJourney(network, 'a', 'b', date: day('2010-05-05'), today: '2026-12-04')!.legs) leg.routeId], ['r_new']);
      expect([for (final leg in findJourney(network, 'a', 'b', date: day('1990-05-05'), today: '2026-12-04')!.legs) leg.routeId], ['r_old']);
    });

    test('막 탄 자리에서 곧바로 갈아타지 않는다: 서지 않고 지나는 계통으로 그 역에서 떠나는 길은 없다', () {
      expect(planJourney(_ownership(), 's', 'q', date: day('2010-05-05'), today: '2026-12-04'), isA<JourneyMiss>());
    });
  });
  List<String> routes(Journey? journey) => [for (final leg in journey?.legs ?? const <JourneyLeg>[]) leg.routeId];

  test('한 방향 칸은 운행 방향으로는 그대로 지난다', () {
    final journey = findJourney(_network(), 'p', 'q', date: day('1990-05-05'), today: '2026-12-04');
    expect(routes(journey), ['one']);
    expect(journey!.meters, 1000);
  });

  test('한 방향 칸을 거꾸로 지나는 길이 가장 짧아도 다른 길을 찾는다', () {
    final network = _network();
    // 고치기 전에는 가장 짧은 길(one을 거꾸로)을 고른 뒤 구간 확인에서 떨어져 경로 없음이었다
    expect(RouteResolver(network).record('one', 'q', 'p', date: day('1990-05-05')).reason, ExpandReason.oneWay);
    final journey = findJourney(network, 'q', 'p', date: day('1990-05-05'), today: '2026-12-04');
    expect(routes(journey), ['alt']);
    expect(journey!.meters, 4000);
    expect((journey.legs.single.from, journey.legs.single.to), ('q', 'p'));
  });

  // 1988년 전의 東京→掛川, 지금의 駒込→上中里의 꼴: 빠른 계통이 도착역을 서지 않고 지난다
  test('도착역을 서지 않고 지나는 빠른 계통이 있어도 그 역에 서는 계통으로 도착한다', () {
    NetStop stop(String route, int seq, String node, {bool stops = true}) =>
        NetStop(routeId: route, seq: seq, node: node, kmCum: null, isStop: stops, period: _ongoing);
    final network = Network(
      NetworkData(
        routes: const [
          NetRoute(id: 'slow', lineId: 'ls', role: 'main', fromNode: 'a', toNode: 'd', closed: false),
          NetRoute(id: 'fast', lineId: 'lf', role: 'main', fromNode: 'a', toNode: 'd', closed: false),
        ],
        edges: const [
          NetEdge(id: 's1', n: 1, from: 'a', to: 'm', meters: 50000),
          NetEdge(id: 's2', n: 2, from: 'm', to: 'b', meters: 10000),
          NetEdge(id: 's3', n: 5, from: 'b', to: 'd', meters: 50000),
          NetEdge(id: 'f1', n: 3, from: 'a', to: 'b', meters: 45000),
          NetEdge(id: 'f2', n: 4, from: 'b', to: 'd', meters: 45000),
        ],
        routeEdges: const [
          NetRouteEdge(routeId: 'slow', seq: 0, edgeId: 's1'),
          NetRouteEdge(routeId: 'slow', seq: 1, edgeId: 's2'),
          NetRouteEdge(routeId: 'slow', seq: 2, edgeId: 's3'),
          NetRouteEdge(routeId: 'fast', seq: 0, edgeId: 'f1'),
          NetRouteEdge(routeId: 'fast', seq: 1, edgeId: 'f2'),
        ],
        stops: [
          stop('slow', 0, 'a'), stop('slow', 1, 'm'), stop('slow', 2, 'b'), stop('slow', 3, 'd'),
          stop('fast', 0, 'a'), stop('fast', 1, 'b', stops: false), stop('fast', 2, 'd'),
        ],
        attrs: [_attr('s1', 'ls'), _attr('s2', 'ls'), _attr('s3', 'ls'), _attr('f1', 'lf'), _attr('f2', 'lf')],
        lives: [for (final e in const ['s1', 's2', 's3', 'f1', 'f2']) NetLife(edgeId: e, suspended: false, period: _ongoing)],
        units: const [],
        publicNodes: const {'a', 'm', 'b', 'd'},
        nodeGroups: const {},
      ),
    );
    final journey = findJourney(network, 'a', 'b', date: day('2010-05-05'), today: '2026-12-04');
    expect(routes(journey), ['slow']);
    expect((journey!.meters, journey.day), (60000, day('2010-05-05')));
    // 지나치는 열차가 가는 곳은 그대로 그 열차다
    expect(routes(findJourney(network, 'a', 'd', date: day('2010-05-05'), today: '2026-12-04')), ['fast']);
  });

  test('한 방향이 풀린 날에는 짧은 길로 간다', () {
    final journey = findJourney(_network(), 'q', 'p', date: day('2010-05-05'), today: '2026-12-04');
    expect(routes(journey), ['one']);
    expect(journey!.meters, 1000);
  });

  test('Journey.day: 입력한 날, 날짜 모름이면 오늘, 오늘 길이 없으면 모든 날(null)', () {
    expect(findJourney(_network(), 'p', 'q', date: day('1990-05-05'), today: '2026-12-04')!.day, day('1990-05-05'));
    expect(findJourney(_network(), 'q', 'p', today: '2026-12-04')!.day, day('2026-12-04'));
    // 입력한 날로 찾았는지(경계의 정차를 그날로 볼지)
    expect(findJourney(_network(), 'p', 'q', date: day('1990-05-05'), today: '2026-12-04')!.dated, isTrue);
    expect(findJourney(_network(), 'q', 'p', today: '2026-12-04')!.dated, isFalse);
    // 1990년에 없어진 선로는 오늘 망에 없어 모든 날로 넓혀 찾는다
    final closed = Network(
      NetworkData(
        routes: const [NetRoute(id: 'old', lineId: 'l9', role: 'main', fromNode: 's', toNode: 't', closed: false)],
        edges: const [NetEdge(id: 'st', n: 9, from: 's', to: 't', meters: 1000)],
        routeEdges: const [NetRouteEdge(routeId: 'old', seq: 0, edgeId: 'st')],
        stops: [_stop('old', 0, 's'), _stop('old', 1, 't')],
        attrs: [_attr('st', 'l9')],
        lives: const [NetLife(edgeId: 'st', suspended: false, period: _before2000)],
        units: const [],
        publicNodes: const {'s', 't'},
        nodeGroups: const {},
      ),
    );
    final wide = findJourney(closed, 's', 't', today: '2026-12-04');
    expect(routes(wide), ['old']);
    expect(wide!.day, isNull);
    expect(wide.dated, isFalse);
  });

  test('날짜를 모르면 오늘의 망에서 찾는다', () {
    expect(routes(findJourney(_network(), 'q', 'p', today: '2026-12-04')), ['one']);
    expect(routes(findJourney(_network(), 'q', 'p', today: '1999-12-31')), ['alt']);
  });

  test('같은 선로망·같은 날의 이웃 표는 한 번만 만든다', () {
    final network = _network();
    final start = debugJourneyGraphBuilds;
    for (var i = 0; i < 5; i++) {
      findJourney(network, 'p', 'q', date: day('2010-05-05'), today: '2026-12-04');
      findJourney(network, 'q', 'r', date: day('2010-05-05'), today: '2026-12-04');
    }
    expect(debugJourneyGraphBuilds - start, 1);
    findJourney(network, 'p', 'q', date: day('1990-05-05'), today: '2026-12-04');
    expect(debugJourneyGraphBuilds - start, 2, reason: '날이 다르면 표도 다르다');
    findJourney(network, 'p', 'q', date: day('2010-05-05'), today: '2026-12-04');
    expect(debugJourneyGraphBuilds - start, 2);
    // 다른 선로망(다른 판)은 따로다
    findJourney(_network(), 'p', 'q', date: day('2010-05-05'), today: '2026-12-04');
    expect(debugJourneyGraphBuilds - start, 3);
  });

  test('기억하는 날 수를 넘으면 가장 오래 안 쓴 것부터 버린다', () {
    final network = _network();
    final start = debugJourneyGraphBuilds;
    for (final date in ['2001-01-01', '2002-01-01', '2003-01-01', '2004-01-01', '2005-01-01', '2006-01-01']) {
      findJourney(network, 'p', 'q', date: day(date), today: '2026-12-04');
    }
    expect(debugJourneyGraphBuilds - start, 6);
    // 2001을 다시 써서 맨 뒤로 보낸 뒤 일곱째 날을 넣으면 2002가 밀려난다
    findJourney(network, 'p', 'q', date: day('2001-01-01'), today: '2026-12-04');
    findJourney(network, 'p', 'q', date: day('2007-01-01'), today: '2026-12-04');
    expect(debugJourneyGraphBuilds - start, 7);
    findJourney(network, 'p', 'q', date: day('2001-01-01'), today: '2026-12-04');
    expect(debugJourneyGraphBuilds - start, 7);
    findJourney(network, 'p', 'q', date: day('2002-01-01'), today: '2026-12-04');
    expect(debugJourneyGraphBuilds - start, 8);
  });
}

/// 그날 소속·막 탄 자리 시험용 망 (v1.1.0 그날 설계 §2.1·§2.6).
/// ab: 2000년 전에는 old, 그 뒤는 new가 가진 칸(같은 사슬). 두 계통 모두 a·b에 선다. 노선 차례는 old가 먼저다.
/// st: 계통 rs(s–t). 계통 rp(p–s–q)는 s에 서지 않고 지난다.
Network _ownership() {
  const from2000 = NetPeriod.fromRow(fromLo: '2000-01-01', fromHi: '2000-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);
  NetAttr attr(String edge, String line, NetPeriod period) =>
      NetAttr(edgeId: edge, lineId: line, operatorId: 'o', lineageId: 'lg-ab', carryoverGroup: 'c', period: period);
  return Network(NetworkData(
    routes: const [
      NetRoute(id: 'r_old', lineId: 'old', role: 'main', fromNode: 'a', toNode: 'b', closed: false),
      NetRoute(id: 'r_new', lineId: 'new', role: 'main', fromNode: 'a', toNode: 'b', closed: false),
      NetRoute(id: 'rs', lineId: 'ls', role: 'main', fromNode: 's', toNode: 't', closed: false),
      NetRoute(id: 'rp', lineId: 'lp', role: 'main', fromNode: 'p', toNode: 'q', closed: false),
    ],
    edges: const [
      NetEdge(id: 'ab', n: 1, from: 'a', to: 'b', meters: 1000),
      NetEdge(id: 'st', n: 2, from: 's', to: 't', meters: 1000),
      NetEdge(id: 'ps', n: 3, from: 'p', to: 's', meters: 1000),
      NetEdge(id: 'sq', n: 4, from: 's', to: 'q', meters: 1000),
    ],
    routeEdges: const [
      NetRouteEdge(routeId: 'r_old', seq: 0, edgeId: 'ab'),
      NetRouteEdge(routeId: 'r_new', seq: 0, edgeId: 'ab'),
      NetRouteEdge(routeId: 'rs', seq: 0, edgeId: 'st'),
      NetRouteEdge(routeId: 'rp', seq: 0, edgeId: 'ps'),
      NetRouteEdge(routeId: 'rp', seq: 1, edgeId: 'sq'),
    ],
    stops: [
      _stop('r_old', 0, 'a'), _stop('r_old', 1, 'b'), _stop('r_new', 0, 'a'), _stop('r_new', 1, 'b'),
      _stop('rs', 0, 's'), _stop('rs', 1, 't'),
      _stop('rp', 0, 'p'),
      const NetStop(routeId: 'rp', seq: 1, node: 's', kmCum: null, isStop: false, period: _ongoing),
      _stop('rp', 2, 'q'),
    ],
    attrs: [attr('ab', 'old', _before2000), attr('ab', 'new', from2000), _attr('st', 'ls'), _attr('ps', 'lp'), _attr('sq', 'lp')],
    lives: [for (final e in const ['ab', 'st', 'ps', 'sq']) NetLife(edgeId: e, suspended: false, period: _ongoing)],
    units: const [],
    publicNodes: const {'a', 'b', 's', 't', 'p', 'q'},
    nodeGroups: const {},
    lineOrder: const ['old', 'new', 'ls', 'lp'],
  ));
}

