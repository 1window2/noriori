import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

/// 노선 상세 그림(lineDiagram)이 노선별 집계·기록 화면과 같은 것을 세고 그리는지 본다 (10-2회차 D2·D4).
const today = '2026-12-13';
const ongoing = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);
NetPeriod between(String from, String to) => NetPeriod.fromRow(fromLo: from, fromHi: from, toLo: to, toHi: to);

NetStop stop(String routeId, int seq, String node, double km, {bool isStop = true, NetPeriod period = ongoing}) =>
    NetStop(routeId: routeId, seq: seq, node: node, kmCum: km, isStop: isStop, period: period);

/// 본선 rl: a 0 – b 1 – e 1.5(서지 않는 자리) – c 2 – d 3. b는 1940년에 정차가 끝났다.
/// 옛 선형 rb: b 0 – q 1.5 – d 3 (1970 폐지, 본선 b·d에 붙음). 지선 rs: c 0 – s 2 (1970 폐지, 밖으로 뻗음).
/// 옛 끝 선형 rt: t 0 – a 0.5 (1970 폐지, 기점이 본선 밖). 넘긴 노선 old(ro: x–y–z)는 1980년에 new(rn)로 넘어갔다.
Network sample() {
  const edges = {
    'ab': ('a', 'b', 1, 'l'),
    'be': ('b', 'e', 2, 'l'),
    'ec': ('e', 'c', 3, 'l'),
    'cd': ('c', 'd', 4, 'l'),
    'bq': ('b', 'q', 5, 'l'),
    'qd': ('q', 'd', 6, 'l'),
    'cs': ('c', 's', 7, 'l'),
    'ta': ('t', 'a', 8, 'l'),
    'xy': ('x', 'y', 9, 'old'),
    'yz': ('y', 'z', 10, 'old'),
  };
  const gone = {'bq', 'qd', 'cs', 'ta'};
  final closed = between('1900-01-01', '1970-01-01');
  NetAttr attr(String edge, String line, NetPeriod period, String lineage) =>
      NetAttr(edgeId: edge, lineId: line, operatorId: 'o', lineageId: lineage, carryoverGroup: 'c-$line', period: period);
  NetUnit unit(int n, String key, String edge, int meters, {required bool carryover}) => NetUnit(
        n: n,
        key: key,
        carryover: carryover,
        edgeId: edge,
        meters: meters,
        normal: true,
        period: ongoing,
      );
  return Network(
    NetworkData(
      routes: const [
        NetRoute(id: 'rl', lineId: 'l', role: 'main', fromNode: 'a', toNode: 'd', closed: false),
        NetRoute(id: 'rb', lineId: 'l', role: 'branch', fromNode: 'b', toNode: 'd', closed: false),
        NetRoute(id: 'rs', lineId: 'l', role: 'branch', fromNode: 'c', toNode: 's', closed: false),
        NetRoute(id: 'rt', lineId: 'l', role: 'branch', fromNode: 't', toNode: 'a', closed: false),
        NetRoute(id: 'ro', lineId: 'old', role: 'main', fromNode: 'x', toNode: 'z', closed: false),
        NetRoute(id: 'rn', lineId: 'new', role: 'main', fromNode: 'x', toNode: 'z', closed: false),
      ],
      edges: [
        for (final MapEntry(:key, :value) in edges.entries) NetEdge(id: key, n: value.$3, from: value.$1, to: value.$2, meters: 1000),
      ],
      routeEdges: const [
        NetRouteEdge(routeId: 'rl', seq: 1, edgeId: 'ab'),
        NetRouteEdge(routeId: 'rl', seq: 2, edgeId: 'be'),
        NetRouteEdge(routeId: 'rl', seq: 3, edgeId: 'ec'),
        NetRouteEdge(routeId: 'rl', seq: 4, edgeId: 'cd'),
        NetRouteEdge(routeId: 'rb', seq: 1, edgeId: 'bq'),
        NetRouteEdge(routeId: 'rb', seq: 2, edgeId: 'qd'),
        NetRouteEdge(routeId: 'rs', seq: 1, edgeId: 'cs'),
        NetRouteEdge(routeId: 'rt', seq: 1, edgeId: 'ta'),
        NetRouteEdge(routeId: 'ro', seq: 1, edgeId: 'xy'),
        NetRouteEdge(routeId: 'ro', seq: 2, edgeId: 'yz'),
        NetRouteEdge(routeId: 'rn', seq: 1, edgeId: 'xy'),
        NetRouteEdge(routeId: 'rn', seq: 2, edgeId: 'yz'),
      ],
      stops: [
        stop('rl', 1, 'a', 0),
        stop('rl', 2, 'b', 1, period: between('1900-01-01', '1940-01-01')),
        stop('rl', 3, 'e', 1.5, isStop: false),
        stop('rl', 4, 'c', 2),
        stop('rl', 5, 'd', 3),
        stop('rb', 1, 'b', 0, period: closed),
        stop('rb', 2, 'q', 1.5, period: closed),
        stop('rb', 3, 'd', 3, period: closed),
        stop('rs', 1, 'c', 0, period: closed),
        stop('rs', 2, 's', 2, period: closed),
        stop('rt', 1, 't', 0, period: closed),
        stop('rt', 2, 'a', 0.5, period: closed),
        stop('ro', 1, 'x', 0, period: between('1900-01-01', '1980-01-01')),
        stop('ro', 2, 'y', 1, period: between('1900-01-01', '1980-01-01')),
        stop('ro', 3, 'z', 2, period: between('1900-01-01', '1980-01-01')),
        stop('rn', 1, 'x', 0, period: between('1980-01-01', DateSpan.maxDate)),
        stop('rn', 2, 'y', 1, period: between('1980-01-01', DateSpan.maxDate)),
        stop('rn', 3, 'z', 2, period: between('1980-01-01', DateSpan.maxDate)),
      ],
      attrs: [
        for (final MapEntry(:key, :value) in edges.entries)
          if (value.$4 == 'l') attr(key, 'l', ongoing, 'lg-l'),
        for (final e in ['xy', 'yz']) ...[
          attr(e, 'old', between('1900-01-01', '1980-01-01'), 'lg-x'),
          attr(e, 'new', between('1980-01-01', DateSpan.maxDate), 'lg-x'),
        ],
      ],
      lives: [
        for (final e in edges.keys) NetLife(edgeId: e, suspended: false, period: gone.contains(e) ? closed : ongoing),
      ],
      units: [
        for (final MapEntry(:key, :value) in edges.entries)
          if (value.$4 == 'l') ...[
            unit(value.$3, 'lg-l:$key', key, 1000, carryover: true),
            unit(100 + value.$3, 'c-l:$key', key, 1000, carryover: false),
          ],
        // 승계 켬에서 old·new는 한 사슬이라 한 단위, 끄면 따로다
        unit(9, 'lg-x:xy', 'xy', 1000, carryover: true),
        unit(10, 'lg-x:yz', 'yz', 1000, carryover: true),
        unit(109, 'c-old:xy', 'xy', 1000, carryover: false),
        unit(110, 'c-old:yz', 'yz', 1000, carryover: false),
        unit(209, 'c-new:xy', 'xy', 1000, carryover: false),
        unit(210, 'c-new:yz', 'yz', 1000, carryover: false),
      ],
      publicNodes: const {'a', 'b', 'c', 'd', 'e', 'q', 's', 't', 'x', 'y', 'z'},
      nodeGroups: const {},
      // 승계 켬이면 e는 국철 시대(1950–1960) 정차역이다
      carryoverStops: {
        'rl': {3: between('1950-01-01', '1960-01-01')},
      },
    ),
  );
}

void main() {
  final network = sample();
  List<String> nodes(RouteDiagram route) => [for (final s in route.stops) s.node];
  RouteDiagram routeOf(LineDiagram diagram, String id) => diagram.routes.firstWhere((r) => r.routeId == id);

  test('승계 켬에서 뒤 노선이 이어받은 계통은 진행률·띠에 들지 않고 그 노선으로 안내한다', () {
    final on = lineDiagram(network, 'old', hits: const {}, today: today);
    final table = scoreTable(network, hits: const {}, basis: const BasisAllTime(), carryover: true, today: today).byLine;
    expect(on.routes.single.successorLineId, 'new');
    expect(on.routes.single.allTime.denMeters, 0);
    expect(on.selfScore.denMeters, table['old']?.denMeters ?? 0);
    expect(diagramStrip(network, on).totalMeters, 0);
    expect(on.routes.single.sections.every((s) => !s.counted && s.editable), isTrue);
    // 뒤 노선은 제 것으로 센다
    final next = lineDiagram(network, 'new', hits: const {}, today: today);
    expect(next.routes.single.successorLineId, isNull);
    expect(next.selfScore.denMeters, table['new']!.denMeters);
    expect(diagramStrip(network, next).totalMeters, 2000);
    // 승계 끔은 노선마다 단위가 따로라 앞 노선도 제 구간을 센다
    final off = lineDiagram(network, 'old', hits: const {}, today: today, carryover: false);
    expect(off.routes.single.successorLineId, isNull);
    expect(off.selfScore.denMeters, 2000);
    expect(diagramStrip(network, off).totalMeters, 2000);
  });

  test('오늘 다 폐지된 옛 선형의 km는 본선의 붙는 역 km에서 잰다. 밖으로 뻗는 지선과 본선은 그대로다', () {
    final diagram = lineDiagram(network, 'l', hits: const {}, today: today);
    Map<String, double?> km(String route) => {for (final s in routeOf(diagram, route).stops) s.node: s.kmCum};
    expect(km('rl'), {'a': 0, 'b': 1, 'e': 1.5, 'c': 2, 'd': 3});
    // 본선 b·d에 붙는 옛 선형: 붙는 역은 본선 km, 사이 역은 b에서 잰다
    expect(km('rb'), {'b': 1, 'q': 2.5, 'd': 3});
    // 분기역 c에서 밖으로 뻗는 지선은 제 km
    expect(km('rs'), {'c': 0, 's': 2});
    // 기점이 본선 밖인 옛 끝 선형은 본선 기점 너머라 음수
    expect(km('rt'), {'t': -0.5, 'a': 0});
  });

  test('승계 켬이면 국철 시대 폐역을 기록 화면처럼 정차역으로 그리고 폐지 해는 선택기 행과 같다', () {
    final on = routeOf(lineDiagram(network, 'l', hits: const {}, today: today), 'rl');
    final off = routeOf(lineDiagram(network, 'l', hits: const {}, today: today, carryover: false), 'rl');
    expect(nodes(on), ['a', 'b', 'e', 'c', 'd']);
    expect(nodes(off), ['a', 'b', 'c', 'd']);
    final rows = {
      for (final row in SelectorBuilder(network).build('rl', null, carryoverStops: network.data.carryoverStops['rl']!)) row.node: row.closeYear,
    };
    expect({for (final s in on.stops) s.node: s.closeYear}, rows);
    expect(on.stops.firstWhere((s) => s.node == 'e').closeYear, '1960');
  });

  test('「옛 역·노선도 표시」를 끄면 1950년 전에 정차가 끝난 역을 숨기고 그 칸은 이웃 칸에 붙는다', () {
    final shown = routeOf(lineDiagram(network, 'l', hits: const {}, today: today, carryover: false), 'rl');
    final hidden = routeOf(lineDiagram(network, 'l', hits: const {}, today: today, carryover: false, showArchive: false), 'rl');
    expect(nodes(shown), ['a', 'b', 'c', 'd']);
    expect(nodes(hidden), ['a', 'c', 'd']);
    expect(hidden.sections.first.edges, ['ab', 'be', 'ec']);
    // 그리는 역만 바뀌고 세는 구간은 같다
    expect(hidden.allTime.denMeters, shown.allTime.denMeters);
  });

  test('구간이 모두 분모 밖인 계통은 자체 거리로 센다. 분모에 드는 계통과 노선별 집계는 그대로다', () {
    // 본선 m(a–b 1 km, 분모 안)과 별선 f(b–c 2 km, 분모 밖)
    NetUnit unit(int n, String edge, int meters, {required bool normal}) =>
        NetUnit(n: n, key: 'lg:$edge', carryover: true, edgeId: edge, meters: meters, normal: normal, period: ongoing);
    NetAttr attr(String edge) => NetAttr(edgeId: edge, lineId: 'l', operatorId: 'o', lineageId: 'lg', carryoverGroup: 'c', period: ongoing);
    final spur = Network(NetworkData(
      routes: const [
        NetRoute(id: 'm', lineId: 'l', role: 'main', fromNode: 'a', toNode: 'b', closed: false),
        NetRoute(id: 'f', lineId: 'l', role: 'branch', fromNode: 'b', toNode: 'c', closed: false),
      ],
      edges: const [NetEdge(id: 'ab', n: 1, from: 'a', to: 'b', meters: 1000), NetEdge(id: 'bc', n: 2, from: 'b', to: 'c', meters: 2000)],
      routeEdges: const [NetRouteEdge(routeId: 'm', seq: 1, edgeId: 'ab'), NetRouteEdge(routeId: 'f', seq: 1, edgeId: 'bc')],
      stops: [stop('m', 1, 'a', 0), stop('m', 2, 'b', 1), stop('f', 1, 'b', 0), stop('f', 2, 'c', 2)],
      attrs: [attr('ab'), attr('bc')],
      lives: const [NetLife(edgeId: 'ab', suspended: false, period: ongoing), NetLife(edgeId: 'bc', suspended: false, period: ongoing)],
      units: [unit(1, 'ab', 1000, normal: true), unit(2, 'bc', 2000, normal: false)],
      publicNodes: const {'a', 'b', 'c'},
      nodeGroups: const {},
    ));
    for (final (hits, ridden) in const [(<int, String?>{}, 0), (<int, String?>{2: null}, 2000)]) {
      final diagram = lineDiagram(spur, 'l', hits: hits, today: today);
      final main = routeOf(diagram, 'm'), freight = routeOf(diagram, 'f');
      expect((main.outside, freight.outside), (false, true));
      expect((freight.allTime.denMeters, freight.current.denMeters), (0, 0));
      expect((freight.selfScore.numMeters, freight.selfScore.denMeters), (ridden, 2000));
      expect(freight.selfScore.complete, ridden == 2000);
      expect(scoreTable(spur, hits: hits, basis: const BasisAllTime(), carryover: true, today: today).total.denMeters, 1000);
    }
  });
}
