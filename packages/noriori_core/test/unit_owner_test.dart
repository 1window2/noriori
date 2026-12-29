import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

/// 단위의 마지막 소속 (DESIGN §2.8 E). 칸 ab는 노선 old(회사 o1)에서 2000-04-01에 next(회사 o2)로 넘어갔다(사철 → 사철이라 승계를 꺼도
/// 한 단위다). 칸 bc는 old가 계속 갖는다.
const _today = '2026-12-29';
NetPeriod _period(String from, [String to = DateSpan.maxDate]) => NetPeriod.fromRow(fromLo: from, fromHi: from, toLo: to, toHi: to);

Network _network({List<NetKmPeriod> kmPeriods = const [], int offMeters = 1000, String? abEnd}) {
  NetAttr attr(String edge, String line, String operator, NetPeriod period) =>
      NetAttr(edgeId: edge, lineId: line, operatorId: operator, lineageId: 'lg', carryoverGroup: 'c', period: period);
  NetUnit unit(int n, String edge, int meters, {required bool carryover}) => NetUnit(
        n: n,
        key: '${carryover ? 'lg' : 'c'}:$edge',
        carryover: carryover,
        edgeId: edge,
        meters: meters,
        normal: true,
        period: _period('1950-01-01', edge == 'ab' ? abEnd ?? DateSpan.maxDate : DateSpan.maxDate),
      );
  return Network(NetworkData(
    routes: const [
      NetRoute(id: 'r_old', lineId: 'old', role: 'main', fromNode: 'a', toNode: 'c', closed: false),
      NetRoute(id: 'r_next', lineId: 'next', role: 'main', fromNode: 'a', toNode: 'b', closed: false),
    ],
    edges: const [
      NetEdge(id: 'ab', n: 1, from: 'a', to: 'b', meters: 1000),
      NetEdge(id: 'bc', n: 2, from: 'b', to: 'c', meters: 2000),
    ],
    routeEdges: const [
      NetRouteEdge(routeId: 'r_old', seq: 1, edgeId: 'ab'),
      NetRouteEdge(routeId: 'r_old', seq: 2, edgeId: 'bc'),
      NetRouteEdge(routeId: 'r_next', seq: 1, edgeId: 'ab'),
    ],
    stops: [
      for (final (i, node) in ['a', 'b', 'c'].indexed)
        NetStop(routeId: 'r_old', seq: i, node: node, kmCum: i.toDouble(), isStop: true, period: _period('1950-01-01')),
      for (final (i, node) in ['a', 'b'].indexed)
        NetStop(routeId: 'r_next', seq: i, node: node, kmCum: i.toDouble(), isStop: true, period: _period('2000-04-01')),
    ],
    attrs: [
      // 표의 차례가 아니라 기간으로 마지막 소속을 고른다
      attr('ab', 'next', 'o2', _period('2000-04-01', abEnd ?? DateSpan.maxDate)),
      attr('ab', 'old', 'o1', _period('1950-01-01', '2000-04-01')),
      attr('bc', 'old', 'o1', _period('1950-01-01')),
    ],
    lives: [
      NetLife(edgeId: 'ab', suspended: false, period: _period('1950-01-01', abEnd ?? DateSpan.maxDate)),
      NetLife(edgeId: 'bc', suspended: false, period: _period('1950-01-01')),
    ],
    units: [
      unit(1, 'ab', 1000, carryover: true),
      unit(2, 'bc', 2000, carryover: true),
      unit(3, 'ab', offMeters, carryover: false),
      unit(4, 'bc', 2000, carryover: false),
    ],
    kmPeriods: kmPeriods,
    publicNodes: const {'a', 'b', 'c'},
    nodeGroups: const {},
  ));
}

void main() {
  test('역대는 승계를 켜든 끄든 넘긴 단위를 마지막 노선·회사에서 한 번만 센다', () {
    final network = _network();
    for (final carryover in [true, false]) {
      final table = scoreTable(network, hits: <int, String?>{carryover ? 1 : 3: null}, basis: const BasisAllTime(), carryover: carryover, today: _today);
      expect(table.total.denMeters, 3000, reason: '$carryover');
      expect({for (final MapEntry(:key, :value) in table.byLine.entries) key: (value.numMeters, value.denMeters)},
          {'old': (0, 2000), 'next': (1000, 1000)}, reason: '$carryover');
      expect({for (final MapEntry(:key, :value) in table.byOperator.entries) key: (value.numMeters, value.denMeters)},
          {'o1': (0, 2000), 'o2': (1000, 1000)}, reason: '$carryover');
    }
  });

  test('노선 상세도 넘긴 구간을 앞 노선에서 세지 않지만, 그 선로를 탔으면 탄 구간으로 보인다', () {
    final network = _network();
    for (final carryover in [true, false]) {
      final hits = <int, String?>{carryover ? 1 : 3: null};
      final diagram = lineDiagram(network, 'old', hits: hits, today: _today, carryover: carryover);
      expect((diagram.selfScore.numMeters, diagram.selfScore.denMeters), (0, 2000), reason: '$carryover');
      expect([for (final section in diagram.routes.single.sections) (section.ridden, section.counted)], [(true, false), (false, true)], reason: '$carryover');
      expect(network.ownsLast('old', network.unitOf('old', 'ab', carryover: carryover)!, carryover: carryover), isFalse);
      expect(network.ownsLast('next', network.unitOf('next', 'ab', carryover: carryover)!, carryover: carryover), isTrue);
    }
  });

  test('그해에 맞는 기간 km가 없으면 지금 km가 아니라 그 단위의 길이다', () {
    // 끔의 단위는 0.9 km다. 기간 km는 1960년까지만 있다
    final network = _network(offMeters: 900, kmPeriods: [NetKmPeriod(edgeId: 'ab', meters: 1500, period: _period('1950-01-01', '1961-01-01'))]);
    final off = network.data.units.singleWhere((unit) => unit.n == 3);
    expect(network.unitMeters(off, 1960), 1500);
    expect(network.unitMeters(off, 1970), 900);
    expect(network.unitMeters(network.data.units.first, 1970), 1000);
  });

  test('해 도중에 없어진 칸의 그해 길이는 마지막 영업일의 것이다', () {
    final network = _network(abEnd: '2010-04-01', kmPeriods: [
      NetKmPeriod(edgeId: 'ab', meters: 1500, period: _period('1950-01-01', '2005-01-01')),
      NetKmPeriod(edgeId: 'ab', meters: 1200, period: _period('2005-01-01', '2010-04-01')),
    ]);
    expect(network.edgeMetersIn('ab', 2004), 1500);
    expect(network.edgeMetersIn('ab', 2009), 1200);
    expect(network.edgeMetersIn('ab', 2010), 1200);
    expect(network.edgeMetersIn('bc', 2010), 2000);
  });
}
