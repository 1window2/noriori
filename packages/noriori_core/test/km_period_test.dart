import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

/// 탑승한 날의 거리 (DESIGN §2.8 C). 칸 ab는 1985-10-28에 8.0 → 6.4 km가 되었고, 칸 bc는 국철 노선 시대에만 2.9 km다.
void main() {
  NetPeriod period(String from, [String? to]) => NetPeriod.fromRow(fromLo: from, fromHi: from, toLo: to ?? DateSpan.maxDate, toHi: to ?? DateSpan.maxDate);
  final network = Network(NetworkData(
    routes: const [NetRoute(id: 'r', lineId: 'jnr', role: 'main', fromNode: 'a', toNode: 'c', closed: false)],
    edges: const [
      NetEdge(id: 'ab', n: 1, from: 'a', to: 'b', meters: 6400),
      NetEdge(id: 'bc', n: 2, from: 'b', to: 'c', meters: 3000),
    ],
    routeEdges: const [NetRouteEdge(routeId: 'r', seq: 1, edgeId: 'ab'), NetRouteEdge(routeId: 'r', seq: 2, edgeId: 'bc')],
    stops: [
      for (final (i, (node, km)) in [('a', 0.0), ('b', 6.4), ('c', 9.3)].indexed)
        NetStop(routeId: 'r', seq: i, node: node, kmCum: km, isStop: true, period: period('1950-01-01')),
    ],
    attrs: [
      for (final edge in ['ab', 'bc']) ...[
        NetAttr(edgeId: edge, lineId: 'jnr', operatorId: 'o', lineageId: 'x', carryoverGroup: 'x', period: period('1950-01-01', '2000-01-01')),
        NetAttr(edgeId: edge, lineId: 'third', operatorId: 'p', lineageId: 'x', carryoverGroup: 'x', period: period('2000-01-01')),
      ],
    ],
    lives: [for (final edge in ['ab', 'bc']) NetLife(edgeId: edge, suspended: false, period: period('1950-01-01'))],
    units: const [
      NetUnit(n: 1, key: 'x:ab', carryover: true, edgeId: 'ab', meters: 6400, normal: true, period: NetPeriod.fromRow(fromLo: '1950-01-01', fromHi: '1950-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate)),
      NetUnit(n: 2, key: 'x:bc', carryover: true, edgeId: 'bc', meters: 3000, normal: true, period: NetPeriod.fromRow(fromLo: '1950-01-01', fromHi: '1950-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate)),
    ],
    publicNodes: const {'a', 'b', 'c'},
    nodeGroups: const {},
    eraMeters: const {'jnr\u0000bc': 2900},
    kmPeriods: const [
      NetKmPeriod(edgeId: 'ab', meters: 8000, period: NetPeriod.fromRow(fromLo: '1950-01-01', fromHi: '1950-01-01', toLo: '1985-10-28', toHi: '1985-10-28')),
      NetKmPeriod(edgeId: 'ab', meters: 6400, period: NetPeriod.fromRow(fromLo: '1985-10-28', fromHi: '1985-10-28', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate)),
      NetKmPeriod(edgeId: 'bc', meters: 3000, period: NetPeriod.fromRow(fromLo: '1950-01-01', fromHi: '1950-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate)),
      NetKmPeriod(edgeId: 'bc', lineId: 'jnr', meters: 2900, period: NetPeriod.fromRow(fromLo: '1950-01-01', fromHi: '1950-01-01', toLo: '2000-01-01', toHi: '2000-01-01')),
    ],
  ));
  int meters(String? date, {String? line = 'jnr', List<String> edges = const ['ab']}) =>
      network.metersOf(edges, lineId: line, date: date == null ? null : DateSpan.parse(date));
  Ride ride(String? date) => Ride(
        rideId: const RideId('x'),
        legs: const [RideLeg(seq: 0, lineId: LineId('jnr'), routeId: RouteId('r'), fromNode: NodeId('a'), toNode: NodeId('c'), lineLabel: '', fromLabel: '', toLabel: '')],
        datasetVersion: '',
        createdAt: DateTime.utc(2026, 11, 30).millisecondsSinceEpoch,
        updatedAt: 0,
        deviceId: '',
        dateInput: date,
      );

  test('그날의 km이고 바뀐 날부터 새 값이다', () {
    expect(meters('1980-06-01'), 8000);
    expect(meters('1985-10-27'), 8000);
    expect(meters('1985-10-28'), 6400);
    expect(meters(null), 6400);
  });

  test('범위 날짜는 마지막 날의 km다', () {
    expect(meters('1985-XX-XX'), 6400);
    expect(meters('1984-XX-XX'), 8000);
    expect(meters('198X-XX-XX'), 6400);
  });

  test('노선마다 다른 값은 그 노선의 것, 노선을 모르면 그날 가진 노선의 것이다', () {
    expect(meters('1990-01-01', edges: ['bc']), 2900);
    expect(meters('1990-01-01', edges: ['bc'], line: null), 2900);
    expect(meters('2010-01-01', edges: ['bc'], line: 'third'), 3000);
    expect(meters('2010-01-01', edges: ['bc']), 2900, reason: '이관 뒤 날짜의 앞 노선 화면은 종료 직전 값이다');
    expect(meters(null, edges: ['bc']), 2900, reason: '날짜를 모르면 그 노선의 종료 직전 값이다');
  });

  test('탑승 거리와 입력 화면의 거리가 같다. 날짜 모름은 지금 km다', () {
    final interpreter = RideInterpreter(network);
    final resolver = RouteResolver(network);
    for (final (date, km) in [('1980-06-01', 109), ('1990-06-01', 93), ('2020-06-01', 94), (null, 93)]) {
      expect(interpreter.ride(ride(date)).km10, km, reason: '$date');
      expect(resolver.record('r', 'a', 'c', date: date == null ? null : DateSpan.parse(date)).meters, km * 100, reason: '$date');
    }
  });

  test('특정 연도 분모는 그해 마지막 영업일의 km, 현행·역대는 지금 km다', () {
    Score score(ScoreBasis basis) => scoreTable(network, hits: const {1: '1980-06-01'}, basis: basis, carryover: true, today: '2026-11-30').total;
    expect(score(const BasisYear(1980)).denMeters, 8000 + 2900);
    expect(score(const BasisYear(1980)).numMeters, 8000);
    expect(score(const BasisYear(1985)).denMeters, 6400 + 2900);
    expect(score(const BasisCurrent()).denMeters, 9400);
    expect(score(const BasisCurrent()).numMeters, 6400);
    expect(score(const BasisAllTime()).denMeters, 9400);
  });

  test('노선도의 누적 km도 그날 값이다', () {
    expect(network.kmShift('r', DateSpan.parse('1980-06-01')), [0, 1.6, 1.6]);
    expect(network.kmShift('r', DateSpan.parse('1990-06-01')), [0, 0, 0]);
  });

  test('기간 km가 없는 팩은 지금 km다', () {
    final plain = Network(const NetworkData(
      routes: [], edges: [NetEdge(id: 'ab', n: 1, from: 'a', to: 'b', meters: 6400)], routeEdges: [], stops: [], attrs: [], lives: [], units: [], publicNodes: {}, nodeGroups: {},
    ));
    expect(plain.metersOf(['ab'], date: DateSpan.parse('1980-06-01')), 6400);
  });
}
