import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

/// 떨어진 옛 자리의 폐역 (`node.site`, DESIGN §7.2). 지도의 점·역 상세의 머리글은 자리마다이고, 방문 역 수·환승은 역 묶음 그대로다.
const _until2000 = NetPeriod.fromRow(fromLo: '1950-01-01', fromHi: '1950-01-01', toLo: '2000-04-01', toHi: '2000-04-01');
const _from2000 = NetPeriod.fromRow(fromLo: '2000-04-01', fromHi: '2000-04-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);
const _always = NetPeriod.fromRow(fromLo: '1950-01-01', fromHi: '1950-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);
final _today = DateSpan.parse('2026-12-28');

/// 노선 l이 2000년에 x_old를 버리고 x로 옮겼다. a·b는 그대로다. x는 옆 노선 m의 y와 한 환승역이고, x_old는 그 배치에 없다.
///   a –old1– x_old –old2– b   (~2000)
///   a –new1– x –new2– b       (2000~)
///   y –m1– c
final _network = Network(NetworkData(
  routes: const [
    NetRoute(id: 'r_l', lineId: 'l', role: 'main', fromNode: 'a', toNode: 'b', closed: false),
    NetRoute(id: 'r_m', lineId: 'm', role: 'main', fromNode: 'y', toNode: 'c', closed: false),
  ],
  edges: const [
    NetEdge(id: 'old1', n: 1, from: 'a', to: 'x_old', meters: 1000),
    NetEdge(id: 'old2', n: 2, from: 'x_old', to: 'b', meters: 1000),
    NetEdge(id: 'new1', n: 3, from: 'a', to: 'x', meters: 1000),
    NetEdge(id: 'new2', n: 4, from: 'x', to: 'b', meters: 1000),
    NetEdge(id: 'm1', n: 5, from: 'y', to: 'c', meters: 1000),
  ],
  routeEdges: const [
    NetRouteEdge(routeId: 'r_l', seq: 0, edgeId: 'old1'),
    NetRouteEdge(routeId: 'r_l', seq: 1, edgeId: 'new1'),
    NetRouteEdge(routeId: 'r_l', seq: 2, edgeId: 'old2'),
    NetRouteEdge(routeId: 'r_l', seq: 3, edgeId: 'new2'),
    NetRouteEdge(routeId: 'r_m', seq: 0, edgeId: 'm1'),
  ],
  stops: const [
    NetStop(routeId: 'r_l', seq: 0, node: 'a', kmCum: null, isStop: true, period: _always),
    NetStop(routeId: 'r_l', seq: 1, node: 'x_old', kmCum: null, isStop: true, period: _until2000),
    NetStop(routeId: 'r_l', seq: 2, node: 'x', kmCum: null, isStop: true, period: _from2000),
    NetStop(routeId: 'r_l', seq: 3, node: 'b', kmCum: null, isStop: true, period: _always),
    NetStop(routeId: 'r_m', seq: 0, node: 'y', kmCum: null, isStop: true, period: _always),
    NetStop(routeId: 'r_m', seq: 1, node: 'c', kmCum: null, isStop: true, period: _always),
  ],
  attrs: [
    for (final (edge, line, period) in const [('old1', 'l', _until2000), ('old2', 'l', _until2000), ('new1', 'l', _from2000), ('new2', 'l', _from2000), ('m1', 'm', _always)])
      NetAttr(edgeId: edge, lineId: line, operatorId: 'o', lineageId: 'g_$line', carryoverGroup: 'c_$line', period: period),
  ],
  lives: [
    for (final (edge, period) in const [('old1', _until2000), ('old2', _until2000), ('new1', _from2000), ('new2', _from2000), ('m1', _always)])
      NetLife(edgeId: edge, suspended: false, period: period),
  ],
  units: const [],
  publicNodes: const {'a', 'b', 'c', 'x', 'x_old', 'y'},
  nodeGroups: const {'a': 'g_a', 'b': 'g_b', 'c': 'g_c', 'x': 'g_x', 'x_old': 'g_x', 'y': 'g_y'},
  groupNumbers: const {'g_a': 1, 'g_b': 2, 'g_c': 3, 'g_x': 4, 'g_y': 5},
  nodeSites: const {'x_old': 6},
  hubs: const {'x': 'sh_x', 'y': 'sh_x'},
));

void main() {
  StationMarks marks({List<String> alighted = const [], List<String> ridden = const []}) =>
      stationMarks(_network, alighted: alighted, visited: const [], ridden: ridden);

  test('자리 번호는 떨어진 폐역만 제 것이고 나머지는 역 묶음의 것이다', () {
    expect((_network.siteOf('x'), _network.siteOf('x_old'), _network.siteOf('a')), (4, 6, 1));
    expect(_network.ownSiteNodes('x_old'), {'x_old'});
    expect(_network.ownSiteNodes('x'), isEmpty);
    expect(_network.sameStation('x', 'x_old'), isTrue, reason: '역 묶음은 그대로 하나다');
  });

  test('새 역만 탄 기록은 옛 자리의 점을 칠하지 않고, 옛 역의 기록은 새 역의 점을 칠하지 않는다', () {
    final now = marks(alighted: ['x'], ridden: ['a']);
    expect((now.of(_network, 'x'), now.of(_network, 'x_old'), now.of(_network, 'a')), (StationMark.stepped, StationMark.none, StationMark.passed));
    final old = marks(ridden: ['x_old']);
    expect((old.of(_network, 'x'), old.of(_network, 'x_old')), (StationMark.none, StationMark.passed));
  });

  test('방문 역 수는 두 자리를 다 밟아도 한 역이다', () {
    final both = marks(alighted: ['x', 'x_old']);
    expect(both.stepped, {4, 6});
    expect(both.steppedGroups, {4});
  });

  test('지도 점의 칠도 자리마다다', () {
    final paints = stationPaints(_network, marks(alighted: ['x']), riddenEdgeTones(_network, const {}, day: '2026-12-28'), day: '2026-12-28');
    expect(paints.sites.keys, contains(4));
    expect(paints.sites.keys, isNot(contains(6)));
  });

  test('떨어진 폐역도 새 역의 환승역으로 같은 역에서 갈아탄 것이다', () {
    expect(_network.data.hubs.containsKey('x_old'), isFalse);
    expect(_network.stationHubs['x_old'], 'sh_x');
    expect(_network.transferKind('x_old', 'y', _today), _network.transferKind('x', 'y', _today));
  });

  test('옛 자리로 열면 그 자리의 줄이 먼저고, 이웃·마지막 해·상태는 그 노드의 것이다', () {
    final unit = stationUnitOf(_network, 'x_old')!;
    expect(unit.site, {'x_old'});
    expect(unit.nodes, containsAll(['x', 'x_old', 'y']));
    final rows = stationLineRows(_network, unit, _today, marks: RouteMarks.empty);
    expect(rows.where((row) => row.here).map((row) => (row.lineId, row.node)), [('l', 'x_old')]);
    expect(rows.first.here, isTrue);
    expect(rows.first.lastDay, '2000-03-31');
    expect(rows.where((row) => !row.here).map((row) => row.lineId), ['l', 'm']);
    expect(stationStatusOf(_network, unit, rows, _today), StationStatus.closed);

    final now = stationUnitOf(_network, 'x')!;
    expect(now.site, isEmpty);
    expect(now.split, isNull);
    expect(stationStatusOf(_network, now, stationLineRows(_network, now, _today, marks: RouteMarks.empty), _today), StationStatus.open);
  });

  test('노드를 주면 역 묶음이 아니라 그 노드의 상태다', () {
    expect(stationLinesOn(_network, 'x_old', _today).single.kind, StationLineKind.stops);
    expect(stationLinesOn(_network, 'x_old', _today, nodes: ['x_old']).single.kind, isNot(StationLineKind.stops));
    expect(stationLineLastDay(_network, 'x_old', 'l', nodes: ['x_old']), '2000-03-31');
  });
}
