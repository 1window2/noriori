import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

// 서지 않고 지나는 자리에서 다른 노선으로 넘어가려면 두 노선의 선로가 이어져야 한다 (DESIGN §6.1).
// 실제 판 사례는 store의 journey_choices_real_test다.

const _today = '2026-12-04';

NetPeriod _from(String from, [String to = DateSpan.maxDate]) => NetPeriod.fromRow(fromLo: from, fromHi: from, toLo: to, toHi: to);

final _always = _from('1900-01-01');

/// 노선 하나. ID는 계통·노선에 같이 쓴다. 이웃 칸 사이의 길이가 [meters]이고 [passed]의 노드에는 서지 않는다
typedef _Line = ({String id, List<String> nodes, List<int> meters, Set<String> passed});

_Line _line(String id, List<String> nodes, List<int> meters, {Set<String> passed = const {}}) =>
    (id: id, nodes: nodes, meters: meters, passed: passed);

/// [opened]의 (노선, 노드)는 그날부터 선다. 그 전에는 지나기만 한다
Network _net(List<_Line> lines, {List<NetTrackLink> links = const [], Map<(String, String), String> opened = const {}}) {
  final edges = [
    for (final l in lines)
      for (final (k, meters) in l.meters.indexed) (id: '${l.id}_$k', line: l.id, seq: k, from: l.nodes[k], to: l.nodes[k + 1], meters: meters),
  ];
  return Network(NetworkData(
    routes: [
      for (final l in lines) NetRoute(id: l.id, lineId: l.id, role: 'main', fromNode: l.nodes.first, toNode: l.nodes.last, closed: false),
    ],
    edges: [for (final (n, e) in edges.indexed) NetEdge(id: e.id, n: n + 1, from: e.from, to: e.to, meters: e.meters)],
    routeEdges: [for (final e in edges) NetRouteEdge(routeId: e.line, seq: e.seq, edgeId: e.id)],
    stops: [
      for (final l in lines)
        for (final (seq, node) in l.nodes.indexed)
          NetStop(
              routeId: l.id,
              seq: seq,
              node: node,
              kmCum: null,
              isStop: !l.passed.contains(node),
              period: switch (opened[(l.id, node)]) { final since? => _from(since), null => _always }),
    ],
    attrs: [
      for (final e in edges)
        NetAttr(edgeId: e.id, lineId: e.line, operatorId: 'o', lineageId: 'lg-${e.line}', carryoverGroup: 'c', period: _always),
    ],
    lives: [for (final e in edges) NetLife(edgeId: e.id, suspended: false, period: _always)],
    units: const [],
    publicNodes: {for (final l in lines) ...l.nodes},
    nodeGroups: const {},
    trackLinks: links,
  ));
}

void main() {
  final day = DateSpan.parse(_today);
  NetTrackLink link(String line, String other, {bool fork = false, NetPeriod? period}) =>
      NetTrackLink(line: line, node: 'm', otherLine: other, reverse: false, fork: fork, period: period ?? _always);
  bool across(Network net, String a, String b, {DateSpan? on, bool dated = true}) {
    final there = runsAcross(net, a: a, b: b, node: 'm', day: on ?? day, dated: dated);
    expect(runsAcross(net, a: b, b: a, node: 'm', day: on ?? day, dated: dated), there, reason: '두 방향이 같다');
    return there;
  }

  List<List<String>> paths(Network net, String from, String to) => [
        for (final choice in planJourneyChoices(net, from, to, date: day, today: _today).all)
          [for (final leg in choice.journey.legs) leg.routeId],
      ];

  // 나란한 두 노선: slow는 m에 서고 fast는 지난다. 칸마다 짧은 쪽이 달라 섞으면 어느 쪽보다도 짧다
  final slow = _line('slow', ['a', 'm', 'z'], [1000, 1200]);
  final fast = _line('fast', ['a', 'm', 'z'], [1100, 900], passed: {'m'});

  group('두 노선의 선로가 이어지는가', () {
    test('한쪽만 서는 자리는 연결이 적혀 있어야 이어진다(직통·분기 모두)', () {
      expect(across(_net([slow, fast]), 'slow', 'fast'), isFalse);
      expect(across(_net([slow, fast], links: [link('slow', 'fast')]), 'slow', 'fast'), isTrue);
      expect(across(_net([slow, fast], links: [link('fast', 'slow', fork: true)]), 'slow', 'fast'), isTrue);
      expect(across(_net([slow, fast], links: [link('slow', 'other')]), 'slow', 'fast'), isFalse, reason: '다른 노선과의 연결');
    });

    test('연결은 그날 살아 있어야 한다', () {
      final net = _net([slow, fast], links: [link('slow', 'fast', period: _from('2000-01-01', '2010-01-01'))]);
      expect([for (final d in const ['1999-05-05', '2005-05-05', '2010-05-05']) across(net, 'slow', 'fast', on: DateSpan.parse(d))],
          [false, true, false]);
    });

    test('둘 다 서지 않는 자리: 한 노선이 끝나거나 갈래 하나를 같이 쓰면 분기점이다', () {
      final ends = _net([
        _line('main', ['a', 'm', 'z'], [1000, 1000], passed: {'m'}),
        _line('branch', ['m', 'k'], [1000], passed: {'m'}),
      ]);
      expect(across(ends, 'main', 'branch'), isTrue);
      final fork = _net([
        _line('main', ['a', 'm', 'z'], [1000, 1000], passed: {'m'}),
        _line('other', ['a', 'm', 'k'], [1000, 1000], passed: {'m'}),
      ]);
      expect(across(fork, 'main', 'other'), isTrue);
    });

    test('둘 다 서지 않아도 엇갈리거나(갈래가 모두 다름) 나란하면(모두 같음) 이어지지 않는다', () {
      final cross = _net([
        _line('main', ['a', 'm', 'z'], [1000, 1000], passed: {'m'}),
        _line('other', ['b', 'm', 'k'], [1000, 1000], passed: {'m'}),
      ]);
      expect(across(cross, 'main', 'other'), isFalse);
      final beside = _net([
        _line('main', ['a', 'm', 'z'], [1000, 1000], passed: {'m'}),
        _line('other', ['z', 'm', 'a'], [900, 1100], passed: {'m'}),
      ]);
      expect(across(beside, 'main', 'other'), isFalse);
    });

    test('날짜를 모르면 정차는 모든 날로 본다', () {
      // 두 노선이 갈래 하나를 같이 쓰고 other는 2008년부터 m에 선다
      final net = _net([
        _line('main', ['a', 'm', 'z'], [1000, 1000], passed: {'m'}),
        _line('other', ['a', 'm', 'k'], [1000, 1000]),
      ], opened: const {('other', 'm'): '2008-06-14'});
      final before = DateSpan.parse('2006-05-01');
      expect(across(net, 'main', 'other', on: before), isTrue);
      expect(across(net, 'main', 'other', on: before, dated: false), isFalse);
    });
  });

  group('경로 찾기', () {
    test('나란한 노선을 정차하지 않는 역에서 바꿔 타 더 짧은 길을 만들지 않는다', () {
      final net = _net([slow, fast]);
      for (final (from, to) in const [('a', 'z'), ('z', 'a')]) {
        expect(paths(net, from, to), [
          ['fast'],
          ['slow'],
        ]);
        final first = planJourney(net, from, to, date: day, today: _today) as Journey;
        expect(([for (final leg in first.legs) leg.routeId].single, first.meters), ('fast', 2000));
      }
    });

    test('역이 열려 두 노선이 모두 서는 날부터는 그 역에서 갈아탈 수 있다', () {
      final net = _net([
        slow,
        _line('fast', ['a', 'm', 'k'], [1100, 900]),
      ], opened: const {('fast', 'm'): '2008-06-14'});
      final open = planJourney(net, 'z', 'k', date: DateSpan.parse('2008-06-14'), today: _today);
      expect([for (final leg in (open as Journey).legs) leg.routeId], ['slow', 'fast']);
      // 그 전에는 fast도 서는 a까지 가야 갈아탄다
      final shut = planJourney(net, 'z', 'k', date: DateSpan.parse('2006-05-01'), today: _today) as Journey;
      expect([for (final leg in shut.legs) (leg.routeId, leg.to)], [('slow', 'a'), ('fast', 'k')]);
    });

    test('선로가 이어지는 분기점에서는 앉은 채 넘어간다', () {
      final net = _net([
        _line('main', ['a', 'm', 'z'], [1000, 1000], passed: {'m'}),
        _line('branch', ['m', 'k'], [1000], passed: {'m'}),
      ]);
      final journey = planJourney(net, 'a', 'k', date: day, today: _today) as Journey;
      expect([for (final leg in journey.legs) leg.routeId], ['main', 'branch']);
      expect(rankingTransfers(net, journey), 0);
    });

    test('한쪽만 서는 자리도 연결이 적혀 있으면 앉은 채 넘어간다', () {
      _Line onto(String id) => _line(id, ['m', 'k'], [1000]);
      final main = _line('main', ['a', 'm', 'z'], [1000, 1000], passed: {'m'});
      expect(planJourney(_net([main, onto('branch')]), 'a', 'k', date: day, today: _today), isA<JourneyMiss>());
      final linked = planJourney(_net([main, onto('branch')], links: [link('main', 'branch')]), 'a', 'k', date: day, today: _today);
      expect([for (final leg in (linked as Journey).legs) leg.routeId], ['main', 'branch']);
    });

    test('다른 후보를 찾을 때도, 그 역에 먼저 내린 다른 노선들이 앉은 채 넘어가는 길을 가리지 않는다', () {
      // m에 서는 near1·near2가 m에 먼저 닿지만 branch는 m에 서지 않아 갈아탈 수 없다. main만 선로가 이어진다
      final net = _net([
        _line('direct', ['a', 'k'], [10000]),
        _line('near1', ['a', 'm'], [4000]),
        _line('near2', ['a', 'm'], [4100]),
        _line('main', ['a', 'm', 'z'], [5000, 1000], passed: {'m'}),
        _line('branch', ['m', 'k'], [6000], passed: {'m'}),
      ]);
      expect(paths(net, 'a', 'k'), [
        ['direct'],
        ['main', 'branch'],
      ]);
    });

    test('직접 고른 조합도 선로가 이어지지 않는 역에서는 넘어가지 못한다', () {
      final net = _net([slow, fast]);
      final first = planJourney(net, 'a', 'z', date: day, today: _today) as Journey;
      ComboCheck combo(Network on) =>
          verifyJourneyCombo(on, 'a', 'z', const [(edge: 'slow_0', routeId: 'slow'), (edge: 'fast_1', routeId: 'fast')], first: first, date: day);
      expect((combo(net).failure, combo(net).at), (ComboFailure.noStop, 'm'));
      expect(combo(_net([slow, fast], links: [link('slow', 'fast')])).ok, isTrue);
    });
  });

  test('분기 연결은 新幹線의 한 줄 이음이 아니다', () {
    Network net({required bool fork}) => Network(NetworkData(
          routes: const [
            NetRoute(id: 's1', lineId: 's1', role: 'main', fromNode: 'a', toNode: 'm', closed: false),
            NetRoute(id: 's2', lineId: 's2', role: 'main', fromNode: 'm', toNode: 'z', closed: false),
          ],
          edges: const [NetEdge(id: 'e1', n: 1, from: 'a', to: 'm', meters: 1000), NetEdge(id: 'e2', n: 2, from: 'm', to: 'z', meters: 1000)],
          routeEdges: const [NetRouteEdge(routeId: 's1', seq: 0, edgeId: 'e1'), NetRouteEdge(routeId: 's2', seq: 0, edgeId: 'e2')],
          stops: [
            for (final (route, seq, node) in const [('s1', 0, 'a'), ('s1', 1, 'm'), ('s2', 0, 'm'), ('s2', 1, 'z')])
              NetStop(routeId: route, seq: seq, node: node, kmCum: null, isStop: true, period: _always),
          ],
          attrs: [
            for (final (edge, line) in const [('e1', 's1'), ('e2', 's2')])
              NetAttr(edgeId: edge, lineId: line, operatorId: 'o', lineageId: line, carryoverGroup: 'c', period: _always),
          ],
          lives: [for (final e in const ['e1', 'e2']) NetLife(edgeId: e, suspended: false, period: _always)],
          units: const [],
          publicNodes: const {'a', 'm', 'z'},
          nodeGroups: const {},
          shinkansenLines: const {'s1', 's2'},
          trackLinks: [link('s1', 's2', fork: fork)],
        ));
    expect(shinkansenJoinsOn(net(fork: false), day), isNotEmpty);
    expect(shinkansenJoinsOn(net(fork: true), day), isEmpty);
  });
}
