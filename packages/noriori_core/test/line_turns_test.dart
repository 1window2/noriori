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
NetLineLink _link(String route, String node, String next, {String? side, bool reverse = false, bool sameLine = true, NetPeriod? period}) =>
    NetLineLink(routeId: route, node: node, nextStop: next, side: side, reverse: reverse, sameLine: sameLine, period: period ?? _always);

NetService _service(String id, List<(String, String, String)> parts) => NetService(id: id, closed: false, editions: [
      NetServiceEdition(period: _always, parts: [for (final (route, from, to) in parts) NetServicePart(routeId: route, from: from, to: to)]),
    ]);

Network _net(List<_Route> routes,
    {List<NetLineLink> links = const [], List<NetService> services = const [], Map<String, NetPeriod> periods = const {}, Set<(String, String)> passOnly = const {}, Map<(String, String), NetPeriod> stops = const {}}) {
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
          NetStop(routeId: route.id, seq: seq, node: node, kmCum: null, isStop: !passOnly.contains((route.id, node)), period: stops[(route.id, node)] ?? _always),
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

  test('이웃 역의 정차 행이 끝나도(신호장) 온 쪽을 알아 돌아선 것을 가린다', () {
    // 苫小牧→新千歳空港: o가 신호장이 된 뒤에도 열차는 지나간다
    final signal = _net([main, branch], links: links, stops: {('main', 'o'): _from('1900-01-01', '2017-03-04')});
    expect(turns(signal, 'main', 'o', 's', 'branch', 'n'), isTrue);
    expect(turns(signal, 'branch', 'n', 's', 'main', 'o'), isTrue);
    expect(turns(signal, 'main', 't', 's', 'branch', 'n'), isFalse);
  });

  test('고리는 돌아서 닿는 역이 아니라 그쪽으로 처음 서는 역을 본다', () {
    // ポートライナー: e─c로 들어온 본선이 c에서 고리 c─d─j─g─h─c를 돌고 j에서 공항 지선 a가 갈라진다. 지선의 열차는 d 쪽으로만 간다
    final ring = _net([
      _r('main', 'l', ['e', 'c', 'd', 'j', 'g', 'h', 'c'], [1000, 1000, 1000, 1000, 1000, 1000]),
      _r('air', 'l', ['j', 'a'], [2000]),
    ], links: [
      _link('main', 'j', 'a', side: 'down'),
      _link('air', 'j', 'd'),
    ]);
    expect(turns(ring, 'air', 'a', 'j', 'main', 'd'), isFalse);
    expect(turns(ring, 'air', 'a', 'j', 'main', 'g'), isTrue);
    expect(turns(ring, 'main', 'g', 'j', 'air', 'a'), isTrue);
  });

  test('거기서 끝나는 계통이 다른 노선으로만 이어지면 본선의 분기 행이 있어도 환승이다', () {
    // 大宮: 埼京線(branch)은 川越線으로 이어지고 東北本線(main)에는 분기 행만 있다
    final saikyo = [_link('main', 's', 'n', side: 'down'), _link('branch', 's', 'z', sameLine: false)];
    expect(turns(_net([main, branch], links: saikyo), 'main', 't', 's', 'branch', 'n'), isTrue);
    // 다른 노선으로 이어진 것이 다른 때의 일이면 그때의 직통을 지우지 않는다(目蒲線 田園調布)
    final later = [
      _link('main', 's', 'n', side: 'down', period: _from('1900-01-01', '2000-08-06')),
      _link('branch', 's', 'z', sameLine: false, period: _from('2000-08-06')),
    ];
    expect(turnsOnLine(_net([main, branch], links: later), a: 'main', before: 't', node: 's', b: 'branch', after: 'n', day: null), isFalse);
  });

  test('반대쪽에서 더 싸게 온 길이 이어 달릴 수 있는 쪽에서 온 길을 지우지 않는다', () {
    // s까지 t 쪽으로 오는 길이 k 쪽으로 오는 길보다 조금 멀지만, 지선 m으로 이어 달리는 것은 t 쪽이다(大崎→松戸의 日暮里)
    final fork = _net([
      main,
      _r('branch', 'l', ['s', 'm'], [4000]),
      _r('west', 'lw', ['a', 't'], [4000]),
      _r('east', 'le', ['a', 'o'], [3000]),
    ], links: [_link('main', 's', 'm', side: 'down'), _link('branch', 's', 't')]);
    final there = plan(fork, 'a', 'm');
    expect(way(there), ['a-west-t', 't-main-s', 's-branch-m']);
    expect(rankingTransfers(fork, there), 1);
    expect(way(plan(fork, 'm', 'a')), ['m-branch-s', 's-main-t', 't-west-a']);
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
