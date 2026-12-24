import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

// 같은 노선의 계통이 바뀌는 자리의 환승: 이어 달리면 0번, 방향을 바꾸면 1번이다 (DESIGN §6.1 「1번 고르기」).

const _today = '2026-12-24';
final _day = DateSpan.parse(_today);

NetPeriod _from(String from, [String to = DateSpan.maxDate]) => NetPeriod.fromRow(fromLo: from, fromHi: from, toLo: to, toHi: to);

final _always = _from('1900-01-01');

typedef _Route = ({String id, String line, List<String> nodes, List<int> meters});

_Route _r(String id, String line, List<String> nodes, List<int> meters) => (id: id, line: line, nodes: nodes, meters: meters);

/// 같은 노선 안의 연결: [route]가 [node]에서 [next] 쪽 계통으로 이어진다.
NetLineLink _link(String route, String node, String next, {String? side, bool reverse = false, NetPeriod? period}) =>
    NetLineLink(routeId: route, node: node, nextStop: next, side: side, reverse: reverse, period: period ?? _always);

NetService _service(String id, List<(String, String, String)> parts) => NetService(id: id, closed: false, editions: [
      NetServiceEdition(period: _always, parts: [for (final (route, from, to) in parts) NetServicePart(routeId: route, from: from, to: to)]),
    ]);

Network _net(List<_Route> routes,
    {List<NetLineLink> links = const [], List<NetService> services = const [], Map<String, NetPeriod> periods = const {}, Set<(String, String)> passOnly = const {}}) {
  final edges = [
    for (final route in routes)
      for (var k = 0; k + 1 < route.nodes.length; k++) (id: '${route.id}_$k', route: route, seq: k),
  ];
  NetPeriod of(String edge) => periods[edge] ?? _always;
  return Network(NetworkData(
    routes: [
      for (final route in routes)
        NetRoute(id: route.id, lineId: route.line, role: 'main', fromNode: route.nodes.first, toNode: route.nodes.last, closed: false),
    ],
    edges: [
      for (final (n, e) in edges.indexed)
        NetEdge(id: e.id, n: n + 1, from: e.route.nodes[e.seq], to: e.route.nodes[e.seq + 1], meters: e.route.meters[e.seq]),
    ],
    routeEdges: [for (final e in edges) NetRouteEdge(routeId: e.route.id, seq: e.seq, edgeId: e.id)],
    stops: [
      for (final route in routes)
        for (final (seq, node) in route.nodes.indexed)
          NetStop(routeId: route.id, seq: seq, node: node, kmCum: null, isStop: !passOnly.contains((route.id, node)), period: _always),
    ],
    attrs: [
      for (final e in edges)
        NetAttr(edgeId: e.id, lineId: e.route.line, operatorId: 'o', lineageId: 'lg-${e.route.line}', carryoverGroup: 'c', period: of(e.id)),
    ],
    lives: [for (final e in edges) NetLife(edgeId: e.id, suspended: false, period: of(e.id))],
    units: const [],
    publicNodes: {for (final route in routes) ...route.nodes},
    nodeGroups: const {},
    lineLinks: links,
    services: services,
  ));
}

void main() {
  // 본선 t─s─o─k와, s에서 갈라져 n·m으로 가는 지선, n에서 다시 갈라지는 z행 지선. 大崎支線·品鶴線·東海道本線의 꼴이다.
  // z에서 다른 노선 y로 s까지 가거나 r로 o까지 갈 수 있다
  final main = _r('main', 'l', ['t', 's', 'o', 'k'], [2000, 2000, 2000]);
  final branch = _r('branch', 'l', ['s', 'n', 'm'], [4000, 4000]);
  final spur = _r('spur', 'l', ['z', 'n'], [2000]);
  final other = _r('y', 'ly', ['z', 's'], [2000]);
  final links = [
    _link('main', 's', 'n', side: 'down'),
    _link('branch', 's', 't'),
    _link('branch', 'n', 'z', side: 'up'),
    _link('spur', 'n', 'm'),
  ];
  final yard = _net([main, branch, spur, other], links: links);

  Journey plan(Network network, String from, String to) =>
      planJourneyDefault(network, from, to, date: _day, today: _today).preferred as Journey;
  List<String> way(Journey journey) => [for (final leg in journey.legs) '${leg.from}-${leg.routeId}-${leg.to}'];
  bool turns(Network network, String a, String before, String node, String b, String after) =>
      turnsOnLine(network, a: a, before: before, node: node, b: b, after: after, day: _day);

  test('갈래에 놓인 쪽으로 나가면 이어 달리고, 온 쪽으로 돌아서면 방향을 바꾼다', () {
    for (final (a, before, node, b, after, expected) in const [
      ('main', 't', 's', 'branch', 'n', false),
      ('main', 'o', 's', 'branch', 'n', true),
      ('spur', 'z', 'n', 'branch', 'm', false),
      ('spur', 'z', 'n', 'branch', 's', true),
    ]) {
      expect(turns(yard, a, before, node, b, after), expected, reason: '$a $before→$node→$after $b');
      expect(turns(yard, b, after, node, a, before), expected, reason: '거꾸로 $b $after→$node→$before $a');
    }
  });

  test('노선 이름이 같아도 두 번 되돌아가는 길은 환승 2번이라 1번이 아니다', () {
    // 되돌아가는 길은 z-spur-n-branch-s-main-o 8 km, 갈아타는 길은 z-y-s-main-o 4 km·환승 1번. 전에는 앞의 길이 환승 0번이었다
    final found = plan(yard, 'z', 'o');
    expect(way(found), ['z-y-s', 's-main-o']);
    expect(rankingTransfers(yard, found), 1);
    // 다른 길이 없으면 그 길이고, 두 자리 모두 환승이다
    final alone = _net([main, branch, spur], links: links);
    final only = plan(alone, 'z', 'o');
    expect(way(only), ['z-spur-n', 'n-branch-s', 's-main-o']);
    expect(rankingTransfers(alone, only), 2);
    expect([journeyTurnsAt(alone, only, 0), journeyTurnsAt(alone, only, 1)], [true, true]);
  });

  test('이어 달리는 계통 바꿈은 환승 0번 그대로다', () {
    final found = plan(yard, 't', 'm');
    expect(way(found), ['t-main-s', 's-branch-m']);
    expect(rankingTransfers(yard, found), 0);
    expect(estimatedMinutes(yard, found), closeTo(12, 0.01));
  });

  test('서지 않는 분기점이라도 방향을 바꾸면 환승이다', () {
    final passing = _net([main, branch, spur], links: links, passOnly: const {('branch', 'n'), ('spur', 'n')});
    expect(rankingTransfers(passing, plan(passing, 'z', 'o')), 2);
  });

  test('방향을 바꾸는 연결(route_link_reverse)은 이어 달리는 것이 아니다. 운행 계통이 이어 다니면 환승이 아니다', () {
    // p─j─q 본선의 j에서 두 지선 u·v가 같은 쪽으로 갈라진다. u에서 v로는 j에서 방향을 바꿔야 한다
    final routes = [
      _r('main', 'l', ['p', 'j', 'q'], [2000, 2000]),
      _r('u', 'l', ['j', 'u1'], [2000]),
      _r('v', 'l', ['j', 'v1'], [2000]),
    ];
    final joined = [_link('u', 'j', 'v1'), _link('v', 'j', 'u1')];
    final back = [_link('u', 'j', 'v1', reverse: true), _link('v', 'j', 'u1', reverse: true)];
    expect(rankingTransfers(_net(routes, links: joined), plan(_net(routes, links: joined), 'u1', 'v1')), 0);
    final turned = _net(routes, links: [...joined, ...back]);
    expect(rankingTransfers(turned, plan(turned, 'u1', 'v1')), 1);
    final direct = _net(routes, links: [...joined, ...back], services: [
      _service('s', [('u', 'u1', 'j'), ('v', 'j', 'v1')]),
    ]);
    final found = plan(direct, 'u1', 'v1');
    expect(rankingTransfers(direct, found), 0);
    expect(journeyTurnsAt(direct, found, 0), isFalse);
  });

  test('연결은 그날의 것만 본다', () {
    final late = _net([main, branch], links: [
      _link('main', 's', 'n', side: 'down', period: _from('1980-01-01', '1990-01-01')),
      _link('branch', 's', 't', period: _from('1980-01-01', '1990-01-01')),
    ]);
    int on(String day) => rankingTransfers(late, planJourneyDefault(late, 't', 'm', date: DateSpan.parse(day), today: _today).preferred as Journey);
    expect(on('1985-06-01'), 0);
    expect(on('1995-06-01'), 1);
  });

  test('연결이 적혀 있지 않으면 두 계통이 모두 거기서 끝날 때만 이어 달린다', () {
    // 갈래: 본선은 j를 지나가고 지선은 거기서 시작한다(越後湯沢)
    final fork = _net([
      _r('main', 'l', ['p', 'j', 'q'], [2000, 2000]),
      _r('g', 'l', ['j', 'g1'], [2000]),
    ]);
    expect(rankingTransfers(fork, plan(fork, 'p', 'g1')), 1);
    expect(rankingTransfers(fork, plan(fork, 'g1', 'p')), 1);
    // 옮긴 선로: 그날 본선은 j까지이고 옛 선로가 이어받는다(田立)
    final moved = _net([
      _r('main', 'l', ['p', 'j', 'q'], [2000, 2000]),
      _r('old', 'l', ['j', 'x', 'w'], [2000, 2000]),
    ], periods: {'main_1': _from('2030-01-01')});
    expect(rankingTransfers(moved, plan(moved, 'p', 'w')), 0);
  });
}
