import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

/// 계통을 넘는 펼치기 (9회차 앱 점검 B03).
///
/// 계통 r1: a – b – c, 계통 r2: c – d 와 옛 지름길 b – d(1980년 폐지). 칸 ab는 1990년에 생겼다.
/// 칸 cd는 1982년부터 1987년까지 d → c 한 방향으로만 다녔다.
void main() {
  NetPeriod period(String from, [String? to]) => NetPeriod.fromRow(fromLo: from, fromHi: from, toLo: to ?? DateSpan.maxDate, toHi: to ?? DateSpan.maxDate);
  final spans = {
    'ab': period('1990-01-01'),
    'bc': period('1950-01-01'),
    'cd': period('1950-01-01'),
    'bd': period('1950-01-01', '1980-01-01'),
  };
  final network = Network(NetworkData(
    routes: const [
      NetRoute(id: 'r1', lineId: 'l', role: 'main', fromNode: 'a', toNode: 'c', closed: false),
      NetRoute(id: 'r2', lineId: 'l', role: 'branch', fromNode: 'b', toNode: 'c', closed: false),
    ],
    edges: const [
      NetEdge(id: 'ab', n: 1, from: 'a', to: 'b', meters: 1000),
      NetEdge(id: 'bc', n: 2, from: 'b', to: 'c', meters: 2000),
      NetEdge(id: 'cd', n: 3, from: 'c', to: 'd', meters: 2000),
      NetEdge(id: 'bd', n: 4, from: 'b', to: 'd', meters: 500),
    ],
    routeEdges: const [
      NetRouteEdge(routeId: 'r1', seq: 1, edgeId: 'ab'),
      NetRouteEdge(routeId: 'r1', seq: 2, edgeId: 'bc'),
      NetRouteEdge(routeId: 'r2', seq: 1, edgeId: 'bd'),
      NetRouteEdge(routeId: 'r2', seq: 2, edgeId: 'cd'),
    ],
    stops: [
      for (final (i, node) in ['a', 'b', 'c'].indexed) NetStop(routeId: 'r1', seq: i, node: node, kmCum: i * 1.0, isStop: true, period: period('1950-01-01')),
      for (final (i, node) in ['b', 'd', 'c'].indexed) NetStop(routeId: 'r2', seq: i, node: node, kmCum: i * 1.0, isStop: true, period: period('1950-01-01')),
    ],
    attrs: [
      for (final MapEntry(:key, :value) in spans.entries) NetAttr(edgeId: key, lineId: 'l', operatorId: 'o', lineageId: 'x', carryoverGroup: 'x', period: value),
    ],
    lives: [for (final MapEntry(:key, :value) in spans.entries) NetLife(edgeId: key, suspended: false, period: value)],
    units: const [],
    publicNodes: const {'a', 'b', 'c', 'd'},
    nodeGroups: const {},
    oneWays: [NetOneWay(routeId: 'r2', edgeId: 'cd', from: 'd', to: 'c', period: period('1982-01-01', '1988-01-01'))],
  ));
  final resolver = RouteResolver(network);
  Expansion across(String a, String b, [String? date]) =>
      resolver.acrossRoutes(const ['r1', 'r2'], a, b, date: date == null ? null : DateSpan.parse(date));

  test('날짜를 모르면 지금 있는 칸만으로 가는 길이다. 함께 있던 적 없는 옛 칸과 새 칸을 잇지 않는다', () {
    // 모든 시대를 합치면 ab(1990~) + bd(~1980)가 1.5 km로 가장 짧다
    final x = across('a', 'd');
    expect(x.status, ResolveStatus.ok);
    expect(x.edges, ['ab', 'bc', 'cd']);
    expect([for (final leg in x.legs) leg.routeId], ['r1', 'r2']);
  });

  test('지금 있는 칸으로는 못 가는 길(옛 칸)은 모든 시대의 칸으로 찾는다', () {
    // b → d를 옛 지름길 없이 가면 bc + cd다. 지금 길이 있으니 그 길이다
    expect(across('b', 'd').edges, ['bc', 'cd']);
    // 날짜를 고르면 그날 있던 칸이다
    expect(across('b', 'd', '1975-06-01').edges, ['bd']);
    expect(across('b', 'd', '1995-06-01').edges, ['bc', 'cd']);
  });

  test('그날 길이 없을 때만 날짜 모름으로 내린다', () {
    // 1975년에는 칸 ab가 없다: 날짜를 지우고 지금의 길로 저장한다
    final x = across('a', 'd', '1975-06-01');
    expect((x.status, x.demoted, x.date), (ResolveStatus.ok, true, null));
    expect(x.edges, ['ab', 'bc', 'cd']);
  });

  test('한 방향 운행으로 막힌 날은 날짜를 지워 저장하지 않는다', () {
    // 1985년: 옛 지름길은 없어졌고 c → d는 d → c 한 방향 운행에 막힌다
    final blocked = across('c', 'd', '1985-06-01');
    expect((blocked.status, blocked.reason, blocked.demoted), (ResolveStatus.invalid, ExpandReason.oneWay, false));
    expect(blocked.date?.raw, '1985-06-01');
    // 반대 방향은 그날 그대로 간다
    final back = across('d', 'c', '1985-06-01');
    expect((back.status, back.demoted), (ResolveStatus.ok, false));
    expect(back.edges, ['cd']);
  });

  test('어느 날에도 없는 길은 그렇게 알린다', () {
    final x = across('a', 'zz', '1975-06-01');
    expect((x.status, x.reason), (ResolveStatus.invalid, ExpandReason.noPathEver));
  });

  test('이설 선택지는 길이 끝난 날까지다. 새 선로가 뒤에 섰거나 새 선로도 없어졌으면 그 길의 끝이다', () {
    // 옛 선로 ~1954, 새 선로 1961~1968
    final spans = {'old': period('1950-01-01', '1954-01-01'), 'new': period('1961-01-01', '1968-01-01')};
    final moved = RouteResolver(Network(NetworkData(
      routes: const [NetRoute(id: 'r', lineId: 'l', role: 'branch', fromNode: 'a', toNode: 'b', closed: false)],
      edges: const [NetEdge(id: 'old', n: 1, from: 'a', to: 'b', meters: 1200), NetEdge(id: 'new', n: 2, from: 'a', to: 'b', meters: 1100)],
      routeEdges: const [NetRouteEdge(routeId: 'r', seq: 1, edgeId: 'new'), NetRouteEdge(routeId: 'r', seq: 2, edgeId: 'old')],
      stops: [for (final (i, node) in ['a', 'b'].indexed) NetStop(routeId: 'r', seq: i, node: node, kmCum: i * 1.0, isStop: true, period: period('1950-01-01'))],
      attrs: [for (final MapEntry(:key, :value) in spans.entries) NetAttr(edgeId: key, lineId: 'l', operatorId: 'o', lineageId: 'x', carryoverGroup: 'x', period: value)],
      lives: [for (final MapEntry(:key, :value) in spans.entries) NetLife(edgeId: key, suspended: false, period: value)],
      units: const [],
      publicNodes: const {'a', 'b'},
      nodeGroups: const {},
    )));
    expect([for (final option in moved.relocationOptions('r', 'a', 'b')) (option.meters, option.until)], [(1200, '1954-01-01'), (1100, '1968-01-01')]);
  });
}
