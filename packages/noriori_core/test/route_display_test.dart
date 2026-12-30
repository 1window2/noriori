import 'dart:math' as math;

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_core/src/network/route_figure_layout.dart';
import 'package:test/test.dart';

// 1.1.0 후보 표시: 新幹線 승격(기본 후보 고르기), 조합 경로 검증, 경로 그림 모델, 구간 표시(legMarks)·계통 고르기,
// 고른 계통의 저장 짝 (DESIGN §6.1).

const _always = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);
const _today = '2026-12-21';

typedef _Line = ({String id, String line, List<String> nodes, List<int> meters});

_Line _r(String id, String line, List<String> nodes, List<int> meters) => (id: id, line: line, nodes: nodes, meters: meters);

/// 계통마다 칸을 따로 만드는 시험 망. [passOnly]는 서지 않고 지나는 (계통, 노드), [suspended]는 운휴 중인 계통이나 칸(`<계통>_<순번>`),
/// [stopPeriods]는 그 역에 서던 기간이다.
Network _net(
  List<_Line> routes, {
  Set<String> shinkansen = const {},
  Map<String, String> types = const {},
  Map<String, String> groups = const {},
  List<NetService> services = const [],
  Set<(String, String)> passOnly = const {},
  Set<String> suspended = const {},
  Map<(String, String), NetPeriod> stopPeriods = const {},
  List<NetMember> members = const [],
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
      lives.add(NetLife(edgeId: id, suspended: suspended.contains(route.id) || suspended.contains(id), period: _always));
    }
    for (final (seq, node) in route.nodes.indexed) {
      stops.add(NetStop(
          routeId: route.id, seq: seq, node: node, kmCum: null, isStop: !passOnly.contains((route.id, node)),
          period: stopPeriods[(route.id, node)] ?? _always));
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
    members: members,
  ));
}

/// 시험 망의 노선 색: 노선마다 한 색([lines]) 뒤에 구간 줄 [parts], 계통의 제 색, 노선 전체의 제 색.
LineHues _hues(Network network, {Map<String, int> lines = const {}, List<LineHue> parts = const [], Map<String, int> services = const {}, Map<String, int> wholes = const {}}) {
  final seqs = <String, Map<String, List<int>>>{};
  for (final stop in network.data.stops) {
    ((seqs[stop.routeId] ??= {})[stop.node] ??= []).add(stop.seq);
  }
  return LineHues(
    seqs: seqs,
    lines: [
      for (final route in network.data.routes)
        if (lines[route.lineId] case final color?) LineHue(lineId: route.lineId, routeId: route.id, from: route.fromNode, to: route.toNode, color: color),
      ...parts,
    ],
    services: [for (final MapEntry(:key, :value) in services.entries) OwnHue(key, value)],
    wholes: [for (final MapEntry(:key, :value) in wholes.entries) OwnHue(key, value)],
  );
}

NetService _service(String id, List<(String, String, String)> parts, {Set<String>? stops}) => NetService(
      id: id,
      closed: false,
      editions: [
        NetServiceEdition(
          parts: [for (final (route, from, to) in parts) NetServicePart(routeId: route, from: from, to: to)],
          stops: stops,
        ),
      ],
    );

List<String> _routes(Journey journey) => [for (final leg in journey.legs) leg.routeId];

List<BoundaryCall> _early(Network network, Journey journey) => [
      for (var i = 0; i + 1 < journey.legs.length; i++)
        judgeBoundaryEarly(network, journey.legs[i], journey.legs[i + 1],
                day: journey.day, dated: journey.dated, seam: journey.seamAt(i), via: journey.viaAt(i)) ??
            const BoundaryCall(BoundaryKind.unknown),
    ];

/// 그려진 띠 나누기에서 가장 적은 교차 수.
int _fewest(RouteTree tree) {
  final knots = [for (final (row, band) in tree.bands.indexed) for (final j in band) (band: row, junction: j)];
  int at(int row, int id) =>
      knots.indexWhere((k) => k.band == row && (k.junction.uppers.contains(id) || k.junction.lowers.contains(id)));
  return fewestCrossings(
    candidates: tree.paths.length,
    knots: [for (final k in knots) (band: k.band, width: 0.0)],
    bars: [
      for (final b in tree.branches)
        (
          upper: at(b.top, b.id),
          lower: at(b.bottom, b.id),
          candidates: b.candidates,
          lead: b.bundle == null ? b.id : tree.branches.firstWhere((o) => o.bundle == b.bundle && o.bundleIndex == 0).id,
          count: b.bundle == null ? 1 : tree.branches.where((o) => o.bundle == b.bundle).length,
        ),
    ],
  );
}

/// 그림의 불변식 (DESIGN §6.1): 역 하나에 노드 하나, 후보마다 갈래가 노드에서 노드로 빈틈없이 이어짐, 닿지 않는
/// 노드 뒤로 지나는 막대 없음, 캡슐·막대 겹침 없음, 줄일 수 있는 교차 없음.
void _expectDrawn(RouteTree tree, {String? reason}) {
  final all = [for (final band in tree.bands) ...band];
  // 역은 노드든 갈래 안 환승(작은 고리)이든 한 번만 그린다
  final rings = [
    for (final b in tree.branches)
      for (var i = 0; i + 1 < b.steps.length; i++)
        if (b.steps[i].routeId != b.steps[i + 1].routeId) b.steps[i].toGroup,
  ];
  final drawn = [...all.map((j) => j.group), ...rings];
  expect(drawn.toSet().length, drawn.length, reason: '같은 역이 두 번 $reason');
  expect(tree.intrusions, isEmpty, reason: '노드 침범 $reason');
  expect(tree.crossings.length, lessThanOrEqualTo(_fewest(tree)), reason: '줄일 수 있는 교차 $reason');
  RouteJunction touch(int band, int id) => tree.bands[band].singleWhere((j) => j.uppers.contains(id) || j.lowers.contains(id));
  for (final path in tree.paths) {
    RouteJunction? at;
    for (final id in path) {
      final b = tree.branches[id];
      final head = touch(b.up ? b.bottom : b.top, id);
      final tail = touch(b.up ? b.top : b.bottom, id);
      if (at == null) {
        expect(head, same(tree.bands.first.single), reason: '$reason');
      } else {
        expect(head, same(at), reason: '막대가 이어지는 노드에서 시작하지 않음 $reason');
      }
      expect(head.group, b.steps.first.fromGroup, reason: '$reason');
      expect(tail.group, b.steps.last.toGroup, reason: '$reason');
      at = tail;
    }
    expect(at, same(tree.bands.last.single), reason: '$reason');
  }
  for (final band in tree.bands) {
    for (var i = 0; i + 1 < band.length; i++) {
      expect(band[i + 1].lo - band[i].hi, greaterThanOrEqualTo(2 * nodeClearLanes - 1e-6), reason: '캡슐 겹침 $reason');
    }
  }
  for (var r = 1; r <= tree.rows; r++) {
    final xs = [
      for (final b in tree.branches)
        if (b.bundleIndex == 0)
          if (b.loop) ...(b.top + 1 == r ? b.rowX : const <double>[]) else if (b.top < r && r <= b.bottom) b.rowX[r - b.top - 1],
    ]..sort();
    for (var i = 0; i + 1 < xs.length; i++) {
      expect(xs[i + 1] - xs[i], greaterThanOrEqualTo(figureLoopGap - 1e-6), reason: '막대 겹침 $reason');
    }
  }
}

void main() {
  final day = DateSpan.parse(_today);

  group('新幹線이 1번이 되는 때 (DESIGN §6.1)', () {
    // 재래선 a→z(가운데 m)과 新幹線 a→z. 新幹線이 조금 길어 첫 후보는 재래선이다
    Network straight(int rail, int fast) => _net([
          _r('rc', 'lc', ['a', 'm', 'z'], [rail ~/ 2, rail - rail ~/ 2]),
          _r('rs', 'ls', ['a', 'z'], [fast]),
        ], shinkansen: {'ls'});

    test('G가 30분 이상 작으면 新幹線 길이 1번, 新幹線 없는 길은 2번', () {
      final network = straight(300000, 310000);
      final picked = planJourneyDefault(network, 'a', 'z', date: day, today: _today);
      expect(_routes(picked.first as Journey), ['rc']);
      expect(picked.promoted, isTrue);
      expect(_routes(picked.preferred as Journey), ['rs']);
      final list = planJourneyChoices(network, 'a', 'z', date: day, today: _today);
      expect(list.promoted, isTrue);
      expect([for (final choice in list.all) _routes(choice.journey)], [['rs'], ['rc']]);
      expect([for (final choice in list.all) choice.slot], [ChoiceSlot.trunk, ChoiceSlot.first]);
      expect(list.preferred, picked.preferred, reason: '화면 isolate의 기본 후보와 작업 isolate 목록 1번이 같다');
    });

    // 줄기: 新幹線 a→k + 재래선 k→z. 첫 후보: 재래선 a→z
    Network bent(int rail, int fast, int rest) => _net([
          _r('rc', 'lc', ['a', 'm', 'z'], [rail ~/ 2, rail - rail ~/ 2]),
          _r('rs', 'ls', ['a', 'k'], [fast]),
          _r('rk', 'lk', ['k', 'z'], [rest]),
        ], shinkansen: {'ls'});

    test('新幹線 없는 길이 100 km 미만이면 환승이 늘지 않을 때만 1번이다', () {
      for (final (network, promoted, why) in [
        (straight(99999, 105000), true, '환승이 그대로다(東京→小田原)'),
        (bent(99999, 60000, 20000), false, '환승이 1번 는다'),
        (bent(100000, 60000, 20000), true, '100 km부터는 환승이 늘어도 된다'),
      ]) {
        final picked = planJourneyDefault(network, 'a', 'z', date: day, today: _today);
        expect(estimatedMinutes(network, picked.first as Journey) - estimatedMinutes(network, picked.trunk!), greaterThan(60), reason: why);
        expect(picked.promoted, promoted, reason: why);
        final list = planJourneyChoices(network, 'a', 'z', date: day, today: _today);
        expect(list.preferred!.pathKey, (picked.preferred as Journey).pathKey, reason: why);
        expect([for (final choice in list.all) choice.journey.pathKey], containsAll([(picked.first as Journey).pathKey, picked.trunk!.pathKey]), reason: why);
      }
    });

    test('가장 빠른 新幹線 길이 환승을 늘리면, 늘리지 않는 新幹線 길 가운데 30분 이상 빠른 것이 1번이다', () {
      // 新幹線 없는 길은 90 km·환승 2번·128분이다. 新幹線은 m에서 탄다. m까지 9 km·환승 2번이면 65분, 26 km·환승 1번이면 75분이다.
      // 환승이 많은 길이 m에 먼저 닿아도 환승이 적은 길을 가리지 않는다
      final network = _net([
        for (final (k, (from, to)) in const [('a', 'p'), ('p', 'q'), ('q', 'z')].indexed) _r('w$k', 'lw$k', [from, to], [30000]),
        for (final (k, (from, to)) in const [('a', 'c'), ('c', 'd'), ('d', 'm')].indexed) _r('a$k', 'la$k', [from, to], [3000]),
        for (final (k, (from, to)) in const [('a', 'e'), ('e', 'm')].indexed) _r('b$k', 'lb$k', [from, to], [13000]),
        _r('s', 'ls', ['m', 'z'], [80000]),
      ], shinkansen: {'ls'});
      final picked = planJourneyDefault(network, 'a', 'z', date: day, today: _today);
      expect(_routes(picked.first as Journey), ['w0', 'w1', 'w2']);
      expect(picked.promoted, isTrue);
      expect(_routes(picked.trunk!), ['b0', 'b1', 's']);
      final list = planJourneyChoices(network, 'a', 'z', date: day, today: _today);
      expect(_routes(list.preferred!), ['b0', 'b1', 's']);
      expect([for (final choice in list.all) _routes(choice.journey)], contains(equals(['a0', 'a1', 'a2', 's'])), reason: '자리를 내준 길은 목록에 남는다');
    });

    test('서지 않는 자리는 날짜를 알 때만 환승이 아니다: 찾기의 무게와 G가 같다', () {
      // k에는 2000년까지 섰다. p→q는 12분, k에서 갈아탄 것으로 세면 22분이고 곧장 가는 w는 18분이다
      const until = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: '2000-01-01', toHi: '2000-01-01');
      final network = _net([
        _r('p', 'lp', ['a', 'k'], [5000]),
        _r('q', 'lq', ['k', 'z'], [5000]),
        _r('w', 'lw', ['a', 'z'], [15000]),
      ], stopPeriods: {('p', 'k'): until, ('q', 'k'): until});
      for (final (date, routes) in [(day, ['p', 'q']), (null, ['w'])]) {
        expect(_routes(planJourneyDefault(network, 'a', 'z', date: date, today: _today).preferred as Journey), routes, reason: '$date');
      }
    });

    test('시간 문턱: G가 30분 작으면 1번이고, 29.4분이면 후보로만 남는다', () {
      // 新幹線 길: 新幹線 60 km 18분 + 환승 10분 + 재래선 60 km 72분 = 100분
      for (final (rail, minutes, promoted) in [(107834, 129.4, false), (108334, 130.0, true)]) {
        final network = bent(rail, 60000, 60000);
        final picked = planJourneyDefault(network, 'a', 'z', date: day, today: _today);
        expect(estimatedMinutes(network, picked.first as Journey), closeTo(minutes, 0.01));
        expect(estimatedMinutes(network, picked.trunk!), closeTo(100, 0.01));
        expect(picked.promoted, promoted, reason: '$minutes분');
        final list = planJourneyChoices(network, 'a', 'z', date: day, today: _today);
        expect(list.promoted, promoted);
        expect(list.preferred!.pathKey, (picked.preferred as Journey).pathKey);
        expect([for (final choice in list.all) choice.slot], containsAll([ChoiceSlot.first, ChoiceSlot.trunk]));
      }
    });

    test('단축 비율·新幹線 비중·돌아가는 거리는 보지 않는다', () {
      for (final (rail, fast, rest, why) in [
        (200000, 60000, 139000, '시간은 13%만 줄고 新幹線이 전체의 30%'),
        (200000, 500000, 1000, '첫 후보의 2.5배를 돌아간다'),
      ]) {
        final network = bent(rail, fast, rest);
        final picked = planJourneyDefault(network, 'a', 'z', date: day, today: _today);
        expect(_routes(picked.first as Journey), ['rc'], reason: why);
        expect(picked.promoted, isTrue, reason: why);
        expect(planJourneyChoices(network, 'a', 'z', date: day, today: _today).preferred!.pathKey, picked.trunk!.pathKey, reason: why);
      }
    });

    test('줄기는 추정 시간이 짧은 길로 찾는다: 新幹線만 타고 크게 돌지 않는다', () {
      // 新幹線 a→k 다음 z까지 재래선 40 km(48분), 또는 新幹線으로 h를 돌아 600 km(180분)
      final network = _net([
        _r('rc', 'lc', ['a', 'm', 'z'], [100000, 100000]),
        _r('rs', 'ls', ['a', 'k'], [170000]),
        _r('rk', 'lk', ['k', 'z'], [40000]),
        _r('rh', 'ls', ['k', 'h', 'z'], [300000, 300000]),
      ], shinkansen: {'ls'});
      final picked = planJourneyDefault(network, 'a', 'z', date: day, today: _today);
      expect(_routes(picked.trunk!), ['rs', 'rk']);
      expect(picked.promoted, isTrue);
    });

    test('한 노선을 곧장 타고 옛 자리와 새 자리를 잇달아 지나면 같은 역 두 번이 아니다', () {
      const gone = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: '1962-07-15', toHi: '1962-07-15');
      // 옛 자리가 그날 서는 역이면(고리 등) 두 번이다
      for (final moved in [{('l', 'old'): gone}, const <(String, String), NetPeriod>{}]) {
        final network = _net([
          _r('r', 'lr', ['a', 'z'], [180000]),
          _r('f', 'lf', ['a', 'u'], [180000]),
          _r('l', 'll', ['u', 'old', 'k', 'new', 'z'], [1000, 1000, 1000, 1000]),
        ], shinkansen: {'lf'}, groups: {'old': 'g', 'new': 'g'}, stopPeriods: moved);
        expect(planJourneyDefault(network, 'a', 'z', date: day, today: _today).promoted, moved.isNotEmpty);
        final all = planJourneyChoices(network, 'a', 'z', date: day, today: _today).all;
        final trunk = all.where((c) => c.journey.legs.length > 1).firstOrNull?.journey;
        expect(trunk != null, moved.isNotEmpty);
        if (trunk == null) continue;
        expect(planJourneyCombo(network, 'a', 'z', journeySteps(trunk), first: all[1].journey, date: day)?.pathKey, trunk.pathKey);
      }
    });

    test('종별 속도: 지하철은 37 km/h, 모노레일·AGT·가이드웨이버스·자기부상은 30 km/h, 종별을 모르면 재래선', () {
      for (final (type, meters) in [('subway', 37000), for (final type in ['monorail', 'agt', 'guideway_bus', 'maglev']) (type, 30000)]) {
        final network = _net([
          _r('rm', 'lm', ['a', 'z'], [meters]),
        ], types: {'lm': type});
        final journey = planJourney(network, 'a', 'z', date: day, today: _today) as Journey;
        expect(estimatedMinutes(network, journey), closeTo(60, 0.01), reason: type);
      }
      final plain = _net([_r('rm', 'lm', ['a', 'z'], [50000])]);
      expect(estimatedMinutes(plain, planJourney(plain, 'a', 'z', date: day, today: _today) as Journey), closeTo(60, 0.01));
    });

    test('新幹線이 없는 망·모든 날의 망(②)은 승격이 없다', () {
      final network = _net([_r('rc', 'lc', ['a', 'z'], [300000])]);
      expect(planJourneyDefault(network, 'a', 'z', date: day, today: _today).promoted, isFalse);
      expect(planJourneyDefault(network, 'a', 'x', date: day, today: _today).first, isA<JourneyMiss>());
    });
  });

  group('짧은 新幹線 토막 (DESIGN §6.1)', () {
    // 재래선 a─m─n─z, 新幹線 m─n. 재래선 m─n을 新幹線으로 바꾸면 환승이 두 번 는다
    Network hop(int rail, int fast, {bool parallel = true}) => _net([
          if (parallel) _r('rc', 'lc', ['a', 'm', 'n', 'z'], [20000, rail, 20000]),
          if (!parallel) ...[_r('ra', 'lc', ['a', 'm'], [20000]), _r('rz', 'lz', ['n', 'z'], [20000]), _r('rw', 'lw', ['a', 'z'], [60000])],
          _r('rs', 'ls', ['m', 'n'], [fast]),
        ], shinkansen: {'ls'});
    List<List<String>> listed(Network network, {String from = 'a', String to = 'z', List<String> via = const []}) => [
          for (final choice in planJourneyChoices(network, from, to, date: day, today: _today, via: via).all) _routes(choice.journey),
        ];
    const ridden = ['rc', 'rs', 'rc'];

    /// m─n을 재래선 rc와 [middle]이 잇고, 앞뒤는 다른 노선이라 늘 갈아탄다.
    Network between(int rail, List<_Line> middle, {List<NetService> services = const []}) => _net([
          _r('ra', 'la', ['a', 'm'], [20000]),
          _r('rc', 'lc', ['m', 'n'], [rail]),
          _r('rz', 'lz', ['n', 'z'], [20000]),
          ...middle,
        ], shinkansen: {'ls', 'ls1', 'ls2'}, services: services);

    test('재래선으로 바꾼 것보다 G가 10분을 넘게 작아야 후보다. 꼭 10분이면 빠진다', () {
      // 新幹線 10 km 3분 + 환승 2번 20분. 재래선 27.5 km는 33분이라 차이가 꼭 10분이다
      expect(listed(hop(27500, 10000)), [['rc']]);
      expect(listed(hop(27600, 10000)), contains(equals(ridden)));
    });

    test('新幹線 없이 갈 수 없는 토막은 둔다', () {
      expect(listed(hop(0, 10000, parallel: false)), contains(equals(['ra', 'rs', 'rz'])));
    });

    test('토막의 두 끝을 모두 고르면 둔다. 한쪽만 고르면 거른다', () {
      final network = between(5000, [_r('rs', 'ls', ['m', 'n'], [5000])]);
      expect(listed(network, from: 'm', to: 'n'), containsAll([equals(['rc']), equals(['rs'])]));
      expect(listed(network, from: 'm'), isNot(contains(contains('rs'))));
      expect(listed(network, via: ['m', 'n']).where((routes) => routes.contains('rs')), isNotEmpty);
      expect(listed(network, via: ['m']).where((routes) => routes.contains('rs')), isEmpty);
    });

    test('내리지 않고 잇달아 탄 新幹線은 한 토막이다. 갈아타면 따로 본다', () {
      // m─k─n을 두 新幹線이 나누어 달린다. 재래선은 21분이라 합쳐 5분이면 16분, k에서 갈아타면 6분을 줄인다
      Network split({required bool joined}) => between(17500, [
            _r('s1', 'ls1', ['m', 'k'], [8000]),
            _r('s2', 'ls2', ['k', 'n'], [8000]),
            _r('rk', 'lk', ['m', 'k', 'n'], [8800, 8800]),
          ], services: [
            if (joined)
              const NetService(id: 'through', closed: false, editions: [
                NetServiceEdition(parts: [NetServicePart(routeId: 's1', from: 'm', to: 'k'), NetServicePart(routeId: 's2', from: 'k', to: 'n')]),
              ]),
          ]);
      bool rides(Network network) => listed(network).any((routes) => routes.contains('s1') && routes.contains('s2'));
      expect(rides(split(joined: true)), isTrue);
      expect(rides(split(joined: false)), isFalse);
    });

    test('줄기에 짧은 토막이 걸리면 그 토막만 재래선으로 바꿔 줄기를 살린다(中山→上野)', () {
      // 新幹線 m─n(40 km)과 n─z(4 km). 뒤 토막은 갈아타야 하고 줄이는 것이 없다
      final network = _net([
        _r('rc', 'lc', ['a', 'm', 'n', 'z'], [5000, 45000, 4000]),
        _r('s1', 'ls1', ['m', 'n'], [40000]),
        _r('s2', 'ls2', ['n', 'z'], [4000]),
      ], shinkansen: {'ls1', 'ls2'});
      final choices = planJourneyChoices(network, 'a', 'z', date: day, today: _today);
      expect([for (final choice in choices.all) _routes(choice.journey)], [['rc'], ['rc', 's1', 'rc']]);
    });

    test('1번에는 묻지 않는다', () {
      // 新幹線 없이 가는 길이 없는 앞 토막과, 재래선보다 나을 것 없는 뒤 토막. 1번은 그대로다
      final network = _net([_r('s1', 'ls1', ['a', 'n'], [40000]), _r('s2', 'ls2', ['n', 'z'], [4000])], shinkansen: {'ls1', 'ls2'});
      expect(listed(network), [['s1', 's2']]);
    });

    test('빈자리는 다른 길이 받는다', () {
      final network = between(5000, [_r('rs', 'ls', ['m', 'n'], [5000]), _r('rb', 'lb', ['m', 'b', 'n'], [4000, 4000])]);
      expect(listed(network), [['ra', 'rc', 'rz'], ['ra', 'rb', 'rz']]);
    });
  });

  group('조합 경로 검증 (DESIGN §6.1)', () {
    // a→m 두 길(p1 짧음, p2 김), m→z 두 길(q1 짧음, q2 김). m은 모두 선다
    Network diamond({Set<String> suspended = const {}}) => _net([
          _r('p1', 'lp1', ['a', 'm'], [10000]),
          _r('p2', 'lp2', ['a', 'n', 'm'], [6000, 6000]),
          _r('q1', 'lq1', ['m', 'z'], [10000]),
          _r('q2', 'lq2', ['m', 'o', 'z'], [6000, 6000]),
        ], suspended: suspended);
    List<ComboStep> steps(List<String> edges) => [for (final e in edges) (edge: e, routeId: e.substring(0, 2))];

    test('허용 칸 열 그대로의 경로를 낸다(칸 열·구간·비용)', () {
      final network = diamond();
      final first = planJourney(network, 'a', 'z', date: day, today: _today) as Journey;
      expect(_routes(first), ['p1', 'q1']);
      final combo = planJourneyCombo(network, 'a', 'z', steps(['p2_0', 'p2_1', 'q2_0', 'q2_1']), first: first, date: day);
      expect(combo, isNotNull);
      expect(_routes(combo!), ['p2', 'q2']);
      expect(journeySteps(combo), steps(['p2_0', 'p2_1', 'q2_0', 'q2_1']));
      expect(combo.cost, 24000 + 3000);
      expect(combo.day, first.day);
    });

    test('실패 사유: 이어지지 않음·그날 칸·서지 않는 역·같은 역 두 번·경유·우회·날 없음', () {
      ComboFailure? why(Network network, List<String> edges, {List<String> via = const []}) {
        final first = planJourney(network, 'a', 'z', date: day, today: _today) as Journey;
        final check = verifyJourneyCombo(network, 'a', 'z', steps(edges), first: first, date: day, via: via);
        expect(check.ok, check.failure == null);
        return check.failure;
      }

      // p2가 m이 아닌 m2(다른 역)에서 끝나면 p2+q2는 이을 수 없다
      final apart = _net([
        _r('p1', 'lp1', ['a', 'm'], [10000]),
        _r('p2', 'lp2', ['a', 'n', 'm2'], [6000, 6000]),
        _r('q1', 'lq1', ['m', 'z'], [10000]),
        _r('q2', 'lq2', ['m', 'o', 'z'], [6000, 6000]),
      ]);
      expect(why(apart, ['p2_0', 'p2_1', 'q2_0', 'q2_1']), ComboFailure.gap);
      expect(why(diamond(), ['q2_0', 'q2_1', 'p2_0', 'p2_1']), ComboFailure.gap, reason: '차례가 틀림');
      expect(why(diamond(suspended: {'q2'}), ['p2_0', 'p2_1', 'q2_0', 'q2_1']), ComboFailure.closed);
      // p2는 m을 지나되 서지 않는다(m 너머 k까지 감). q2는 같은 역의 다른 노드 m2에서 떠난다(걸어 환승)
      final pass = _net([
        _r('p1', 'lp1', ['a', 'm'], [10000]),
        _r('p2', 'lp2', ['a', 'n', 'm', 'k'], [6000, 6000, 6000]),
        _r('q1', 'lq1', ['m', 'z'], [10000]),
        _r('q2', 'lq2', ['m2', 'o', 'z'], [6000, 6000]),
      ], passOnly: {('p2', 'm')}, groups: const {'m': 'g_m', 'm2': 'g_m'});
      expect(why(pass, ['p2_0', 'p2_1', 'q2_0', 'q2_1']), ComboFailure.noStop);
      final loop = _net([
        _r('p1', 'lp1', ['a', 'm'], [10000]),
        _r('p2', 'lp2', ['a', 'n', 'm'], [6000, 6000]),
        _r('q1', 'lq1', ['m', 'z'], [10000]),
        _r('x1', 'lx1', ['a', 'w', 'z'], [15000, 15000]),
      ]);
      expect(why(loop, ['p2_0', 'p2_1', 'p1_0', 'x1_0', 'x1_1']), ComboFailure.revisit);
      expect(why(diamond(), ['p1_0', 'q2_0', 'q2_1'], via: ['n']), ComboFailure.via);
      final far = _net([
        _r('p1', 'lp1', ['a', 'm'], [10000]),
        _r('q1', 'lq1', ['m', 'z'], [10000]),
        _r('lg', 'llg', ['a', 'y', 'z'], [50000, 50000]),
      ]);
      expect(why(far, ['lg_0', 'lg_1']), ComboFailure.detour);
      final network = diamond();
      final first = planJourney(network, 'a', 'z', date: day, today: _today) as Journey;
      expect(verifyJourneyCombo(network, 'a', 'z', const [], first: first, date: day).failure, ComboFailure.gap);
      final undated = Journey(first.legs, day: null, dated: false, edges: first.edges);
      expect(verifyJourneyCombo(network, 'a', 'z', journeySteps(first), first: undated).failure, ComboFailure.undated);
      // 후보 자신의 칸 열은 늘 통과하고 왕복 일치한다
      expect(verifyJourneyCombo(network, 'a', 'z', journeySteps(first), first: first, date: day).journey?.pathKey, first.pathKey);
      expect(planJourneyCombo(pass, 'a', 'z', steps(['p2_0', 'p2_1', 'q2_0', 'q2_1']),
              first: planJourney(pass, 'a', 'z', date: day, today: _today) as Journey, date: day),
          isNull);
    });
  });

  group('경로 그림 모델', () {
    // a→m 세 길과 m→z 두 길. 후보는 목록 차례대로 받는다
    Network net() => _net([
          _r('p1', 'lp1', ['a', 'm'], [10000]),
          _r('p2', 'lp2', ['a', 'n', 'm'], [6000, 6000]),
          _r('q1', 'lq1', ['m', 'z'], [10000]),
          _r('q2', 'lq2', ['m', 'o', 'z'], [6000, 6000]),
          _r('x1', 'lx1', ['a', 'w', 'z'], [15000, 15000]),
        ]);
    Journey path(Network network, List<String> edges) {
      final legs = <JourneyLeg>[];
      final legEdges = <List<String>>[];
      for (final id in edges) {
        final route = id.substring(0, 2);
        final edge = network.edges[id]!;
        if (legs.isNotEmpty && legs.last.routeId == route) {
          final last = legs.removeLast();
          legs.add(JourneyLeg(lineId: last.lineId, routeId: route, from: last.from, to: edge.to, meters: last.meters + edge.meters));
          legEdges.last.add(id);
        } else {
          legs.add(JourneyLeg(lineId: 'l$route', routeId: route, from: edge.from, to: edge.to, meters: edge.meters));
          legEdges.add([id]);
        }
      }
      return Journey(legs, day: day, dated: true, edges: legEdges);
    }

    test('갈래·노드·후보 대응, 누름(해제·후보·조합), 함께 바뀐 구간, 노드 침범 없음', () {
      final network = net();
      // 후보: p1+q1, p1+q2, p2+q1, x1. p2+q2는 후보에 없는 조합이다
      final journeys = [
        path(network, ['p1_0', 'q1_0']),
        path(network, ['p1_0', 'q2_0', 'q2_1']),
        path(network, ['p2_0', 'p2_1', 'q1_0']),
        path(network, ['x1_0', 'x1_1']),
      ];
      final tree = buildRouteTree(network, journeys, from: 'a', to: 'z', day: day);
      expect(tree.paths, hasLength(4));
      expect(tree.branches.length, 5);
      String name(int b) => tree.branches[b].steps.first.routeId;
      int id(String route) => tree.branches.firstWhere((b) => b.steps.first.routeId == route).id;
      expect([for (final p in tree.paths) [for (final b in p) name(b)]], [
        ['p1', 'q1'],
        ['p1', 'q2'],
        ['p2', 'q1'],
        ['x1'],
      ]);
      expect(tree.branches[id('p1')].candidates, {0, 1});
      // 노드 m은 띠 하나에 모이고 그날 선다
      final m = [for (final band in tree.bands) ...band].where((j) => j.group == 'm').single;
      expect(m.stops, isTrue);
      expect(m.uppers, {id('p1'), id('p2')});
      expect(m.lowers, {id('q1'), id('q2')});
      // 지나지 않는 갈래 x1은 m 캡슐 밖으로 지난다
      expect(tree.intrusions, isEmpty);
      final x1 = tree.branches[id('x1')];
      expect(x1.bandX, hasLength(3));
      expect(x1.bandX[1] <= m.lo - nodeClearLanes || x1.bandX[1] >= m.hi + nodeClearLanes, isTrue, reason: 'x1 ${x1.bandX}, m ${m.lo}~${m.hi}');
      // 출발·도착 노드도 닿는 레인 범위만큼 넓다
      for (final end in [tree.bands.first.single, tree.bands.last.single]) {
        final xs = [for (final b in end.uppers) tree.branches[b].bandX.last, for (final b in end.lowers) tree.branches[b].bandX.first];
        expect([end.lo, end.hi], [xs.reduce((a, c) => a < c ? a : c), xs.reduce((a, c) => a > c ? a : c)]);
        expect(end.hi - end.lo, greaterThan(0));
      }
      // 조합: p1+q1, p1+q2, p2+q1, p2+q2, x1
      expect(tree.combos.length, 5);
      // 지금 경로의 갈래를 다시 누르면 해제
      expect(tree.tap(0, id('p1')), isA<RouteTapClear>());
      // 선택 없음에서 누르면 그 갈래를 품은 첫 후보
      expect((tree.tap(null, id('q2')) as RouteTapCandidate).candidate, 1);
      // 1번에서 q2: p1+q2가 후보(2번)
      expect((tree.tap(0, id('q2')) as RouteTapCandidate).candidate, 1);
      // 3번(p2+q1)에서 q2: 지금 경로와 p2가 겹치는 p2+q2 조합
      final combo = tree.tap(2, id('q2')) as RouteTapCombo;
      expect([for (final b in combo.branches) name(b)], ['p2', 'q2']);
      expect(combo.steps, [
        (edge: 'p2_0', routeId: 'p2'),
        (edge: 'p2_1', routeId: 'p2'),
        (edge: 'q2_0', routeId: 'q2'),
        (edge: 'q2_1', routeId: 'q2'),
      ]);
      expect(combo.fallback, 1);
      // 실패하면 2번으로 가고, 누른 q2 말고 함께 바뀐 구간은 a~m(p1)
      expect(tree.changedRanges(2, combo.fallback, tapped: id('q2')), [(from: 'a', to: 'm')]);
      expect(tree.changedRanges(null, 1, tapped: id('q2')), isEmpty);
      // 다른 후보만의 갈래: x1 → 4번
      expect((tree.tap(0, id('x1')) as RouteTapCandidate).candidate, 3);
      expect(tree.fallbackOf(0, id('p2')), 2);
      // 조합 칸 열은 엔진 검증을 통과한다
      final verified = planJourneyCombo(network, 'a', 'z', combo.steps,
          first: planJourney(network, 'a', 'z', date: day, today: _today) as Journey, date: day);
      expect(_routes(verified!), ['p2', 'q2']);
      // 조합을 후보 끝에 더해 다시 그리면 그 조합이 후보다
      final added = buildRouteTree(network, [...journeys, verified], from: 'a', to: 'z', day: day);
      expect(added.candidateOf(added.paths.last), 4);
      expect(added.intrusions, isEmpty);
      // 네 갈래가 모두 m에서 만나도 교차하지 않는다
      expect(added.crossings, isEmpty);
      // 같은 입력이면 같은 그림
      final again = buildRouteTree(network, journeys, from: 'a', to: 'z', day: day);
      expect([for (final b in again.branches) b.x], [for (final b in tree.branches) b.x]);
    });

    test('닿지 않는 갈래는 그 역을 지나는 갈래라도 노드 밖으로 지난다', () {
      // 다섯 후보 모두 m에서 만나고 1번 x1만 m을 지나지 않는다
      final network = net();
      final journeys = [
        path(network, ['x1_0', 'x1_1']),
        path(network, ['p1_0', 'q1_0']),
        path(network, ['p1_0', 'q2_0', 'q2_1']),
        path(network, ['p2_0', 'p2_1', 'q1_0']),
        path(network, ['p2_0', 'p2_1', 'q2_0', 'q2_1']),
      ];
      void clear(RouteTree tree) {
        expect(tree.intrusions, isEmpty);
        final m = [for (final band in tree.bands) ...band].where((j) => j.node == 'm').single;
        final x1 = tree.branches.firstWhere((b) => b.steps.first.routeId == 'x1');
        expect({...m.uppers, ...m.lowers}, isNot(contains(x1.id)));
        expect(x1.bandX[1] <= m.lo - nodeClearLanes || x1.bandX[1] >= m.hi + nodeClearLanes, isTrue);
      }

      clear(buildRouteTree(network, journeys, from: 'a', to: 'z', day: day));
      // x1의 가운데 역 w가 m과 같은 역 묶음이다(新幹線이 지나기만 하는 역)
      final through = _net([
        _r('p1', 'lp1', ['a', 'm'], [10000]),
        _r('p2', 'lp2', ['a', 'n', 'm'], [6000, 6000]),
        _r('q1', 'lq1', ['m', 'z'], [10000]),
        _r('q2', 'lq2', ['m', 'o', 'z'], [6000, 6000]),
        _r('x1', 'lx1', ['a', 'w', 'z'], [15000, 15000]),
      ], groups: const {'w': 'g_m', 'm': 'g_m'});
      clear(buildRouteTree(through, [
        path(through, ['p1_0', 'q1_0']),
        path(through, ['x1_0', 'x1_1']),
        path(through, ['p1_0', 'q2_0', 'q2_1']),
      ], from: 'a', to: 'z', day: day));
    });

    group('노드가 많은 그림', () {
      // 역 둘마다 양쪽으로 달리는 계통 하나(칸 하나)인 망. 경로는 역 차례로 쓴다
      const stations = ['a', 'k', 'l', 'm', 'n', 'p', 'q', 'z'];
      final network = _net([
        for (final x in stations)
          for (final y in stations)
            if (x != y) _r('$x$y', 'l$x$y', [x, y], [10000]),
      ]);
      RouteTree draw(List<String> trips, {Map<String, double> widths = const {}}) => buildRouteTree(
          network,
          [
            for (final trip in trips)
              path(network, [for (var i = 0; i + 1 < trip.length; i++) '${trip.substring(i, i + 2)}_0']),
          ],
          from: 'a',
          to: 'z',
          day: day,
          nodeWidths: widths);

      test('역 하나는 노드 하나이고, 막대는 닿는 노드에서 닿는 노드까지다', () {
        // k에 둘째 후보가 m을 거쳐 닿는다: k는 m보다 아래 띠의 한 노드이고 kz 막대는 거기서 시작한다
        final tree = draw(['akz', 'amkz', 'amz']);
        _expectDrawn(tree);
        final k = [for (final band in tree.bands) ...band].where((j) => j.node == 'k').single;
        expect(k.uppers.length, 2);
        final kz = tree.branches.firstWhere((b) => b.steps.first.routeId == 'kz');
        final m = tree.bands.indexWhere((band) => band.any((j) => j.node == 'm'));
        expect(kz.top, greaterThan(m));
        expect(k.lowers, {kz.id});
      });

      test('후보마다 역 차례가 거꾸로면 거스르는 갈래를 위로 달리게 한다', () {
        final tree = draw(['akmz', 'amkz', 'akz', 'amz']);
        _expectDrawn(tree);
        final up = tree.branches.where((b) => b.up).single;
        expect((up.fromNode, up.toNode), ('m', 'k'));
        expect(up.top, lessThan(up.bottom));
      });

      test('두 갈래가 저마다 같은 역에서 갈아타면 그 역은 노드 하나다', () {
        final tree = draw(['alkmz', 'apkqz']);
        _expectDrawn(tree);
        final k = [for (final band in tree.bands) ...band].where((j) => j.node == 'k').single;
        expect((k.uppers.length, k.lowers.length), (2, 2));
        // 그 역에서 갈아타 섞은 길도 조합이다
        expect(tree.combos, hasLength(4));
        // 한 갈래만 갈아타는 역은 갈래 안 고리로 남는다
        expect([for (final band in draw(['alkmz', 'apnqz']).bands) band.length], [1, 1]);
      });

      test('같은 역으로 돌아오는 갈래는 그 노드의 고리다', () {
        final tree = draw(['akz', 'aklmkz', 'akmz']);
        _expectDrawn(tree);
        final loop = draw(['akz', 'aklkz']);
        _expectDrawn(loop);
        final round = loop.branches.where((b) => b.loop).single;
        expect(round.steps.map((s) => s.routeId), ['kl', 'lk']);
        final k = [for (final band in loop.bands) ...band].where((j) => j.node == 'k').single;
        expect(k.lowers, contains(round.id));
        expect(k.uppers, isNot(contains(round.id)));
        expect(round.rowX.last - round.rowX.first, greaterThanOrEqualTo(figureLoopGap - 1e-9));
      });

      test('평면에 그릴 수 있으면 교차가 없고, 없으면 최소 하나만 남는다', () {
        for (final trips in [
          ['aknpz', 'amnqz', 'alpz', 'aknqz', 'akqz'],
          ['akpz', 'amlz', 'amlpz', 'aklpz', 'alpz'],
        ]) {
          _expectDrawn(draw(trips));
        }
        // k·m·a와 p·q·z가 서로 모두 이어진 K3,3
        final knotted = draw(['akpz', 'akqz', 'ampz', 'amqz', 'akz', 'amz', 'apz', 'aqz']);
        _expectDrawn(knotted);
        expect(knotted.crossings, isNotEmpty);
      });

      test('이름이 긴 노드에는 자리를 비운다', () {
        // k와 m이 같은 띠에 나란하고, 이름 폭 2.4가 두 캡슐에 다 들어간다
        const trips = ['akz', 'aklz', 'amz', 'amnz'];
        double room(RouteTree tree) {
          final [a, b] = tree.bands[1];
          expect({a.node, b.node}, {'k', 'm'});
          return b.hi - a.lo;
        }

        final narrow = draw(trips);
        final wide = draw(trips, widths: const {'k': 2.4, 'm': 2.4});
        _expectDrawn(wide);
        expect(room(wide), greaterThan(room(narrow) + 0.3));
        expect(wide.lanes, lessThanOrEqualTo(figureLaneGoal + 1e-9));
      });

      test('무작위 후보 묶음 400개', () {
        final random = math.Random(20261222);
        for (var n = 0; n < 400; n++) {
          final trips = <String>{};
          while (trips.length < 3 + n % 4) {
            final middle = stations.sublist(1, stations.length - 1).toList()..shuffle(random);
            trips.add('a${middle.take(1 + random.nextInt(4)).join()}z');
          }
          _expectDrawn(draw(trips.toList()), reason: '$trips');
        }
      });
    });

    test('서지 않는 접점은 노드가 아니고, 실제 후보가 이은 갈래끼리만 잇는다', () {
      final network = _net([
        _r('p1', 'lp1', ['a', 'm'], [10000]),
        _r('p2', 'lp2', ['a', 'n', 'm'], [6000, 6000]),
        _r('q1', 'lq1', ['m', 'z'], [10000]),
        _r('q2', 'lq2', ['m', 'o', 'z'], [6000, 6000]),
      ], passOnly: {('p2', 'm')});
      final journeys = [
        path(network, ['p1_0', 'q1_0']),
        path(network, ['p1_0', 'q2_0', 'q2_1']),
        path(network, ['p2_0', 'p2_1', 'q1_0']),
      ];
      final tree = buildRouteTree(network, journeys, from: 'a', to: 'z', day: day);
      final m = [for (final band in tree.bands) ...band].where((j) => j.group == 'm').single;
      expect(m.stops, isFalse);
      // p2+q2 조합은 없다
      expect(tree.combos.length, 3);
    });

    test('노드에 모인 갈래라도 거기 서지 않는 계통으로는 갈아타지 못한다', () {
      // q2는 m을 지나기만 한다(p2에서 그대로 이어 달림). p1·q1·p2는 m에 선다
      final network = _net([
        _r('p1', 'lp1', ['a', 'm'], [10000]),
        _r('q1', 'lq1', ['m', 'z'], [10000]),
        _r('p2', 'lp2', ['a', 'n', 'm'], [6000, 6000]),
        _r('q2', 'lq2', ['k', 'm', 'o', 'z'], [6000, 6000, 6000]),
      ], passOnly: {('q2', 'm')});
      final tree = buildRouteTree(network, [
        path(network, ['p1_0', 'q1_0']),
        path(network, ['p2_0', 'p2_1', 'q2_1', 'q2_2']),
      ], from: 'a', to: 'z', day: day);
      final m = [for (final band in tree.bands) ...band].where((j) => j.group == 'm').single;
      expect(m.stops, isTrue);
      String routes(List<int> combo) => combo.map((id) => tree.branches[id].steps.first.routeId).join('+');
      expect(tree.combos.map(routes).toSet(), {'p1+q1', 'p2+q2', 'p2+q1'});
    });

    test('짧은 병주는 한 레인에 묶고, 긴 병주는 따로 둔다', () {
      final network = _net([
        _r('s1', 'ls1', ['a', 'm'], [4000]),
        _r('s2', 'ls2', ['a', 'n', 'm'], [2000, 2500]),
        _r('t1', 'lt1', ['m', 'z'], [20000]),
        _r('t2', 'lt2', ['m', 'o', 'z'], [12000, 12000]),
      ]);
      final journeys = [
        path(network, ['s1_0', 't1_0']),
        path(network, ['s2_0', 's2_1', 't1_0']),
        path(network, ['s1_0', 't2_0', 't2_1']),
      ];
      final tree = buildRouteTree(network, journeys, from: 'a', to: 'z', day: day);
      RouteBranch of(String route) => tree.branches.firstWhere((b) => b.steps.first.routeId == route);
      expect(of('s1').bundle, isNotNull);
      expect(of('s1').bundle, of('s2').bundle);
      expect(of('s1').x, of('s2').x);
      expect(of('t1').bundle, isNull);
      expect(of('t2').bundle, isNull);
      expect(of('t1').x, isNot(of('t2').x));
      expect(tree.intrusions, isEmpty);
    });

    test('경유역은 늘 노드이고 경유 구간마다 층을 센다', () {
      final network = net();
      final journeys = [
        path(network, ['p1_0', 'q1_0']),
        path(network, ['p2_0', 'p2_1', 'q2_0', 'q2_1']),
      ];
      final tree = buildRouteTree(network, journeys, from: 'a', to: 'z', via: ['m'], day: day);
      final m = [for (final band in tree.bands) ...band].where((j) => j.group == 'm').single;
      expect(m.via, isTrue);
      expect({for (final b in tree.branches) b.steps.first.from == 'm' ? b.section : -1}..remove(-1), {1});
    });
  });

  group('구간 표시 legMarks (DESIGN §6.1)', () {
    // 新宿(s)→代々木(y) 山手, 代々木→神田(k) 中央, 神田→東京(t) 東北. 中央快速(c)·中央東線(e, 넓음)이 세 구간을 덮고,
    // 山手(ym)은 山手 구간만, 京浜東北(kt)은 東北 神田→東京 구간만 덮는다
    Network tokyo() => _net([
          _r('ry', 'ly', ['s', 'y'], [700]),
          _r('rc', 'lc', ['y', 'k'], [6600]),
          _r('rt', 'lt', ['u', 'k', 't'], [3000, 1300]),
        ], services: [
          _service('c', [('rt', 't', 'k'), ('rc', 'k', 'y'), ('ry', 'y', 's')]),
          _service('e', [('rt', 't', 'k'), ('rc', 'k', 'y'), ('ry', 'y', 's')]),
          _service('ym', [('ry', 's', 'y')]),
          _service('kt', [('rt', 'u', 't')]),
        ]);
    final marks = RouteMarks(services: const [
      RouteMark(owner: 'e', wide: true),
      RouteMark(owner: 'c', code: 'JC'),
      RouteMark(owner: 'kt', code: 'JK'),
      RouteMark(owner: 'ym', code: 'JY'),
    ], hues: _hues(tokyo(), lines: const {'lt': 0x3CB371}, services: const {'c': 0xF15A22, 'kt': 0x00B2E5, 'ym': 0x9ACD32}));

    test('직통 줄 전체를 넓지 않은 계통 하나만 덮으면 그 계통 이름·색·기호(토글과 무관)', () {
      final network = tokyo();
      final journey = planJourney(network, 's', 't', date: day, today: _today) as Journey;
      expect(_routes(journey), ['ry', 'rc', 'rt']);
      final calls = _early(network, journey);
      expect([for (final c in calls) c.kind], [BoundaryKind.service, BoundaryKind.service]);
      final shown = legMarks(network, journey, calls, marks: marks);
      expect([for (final m in shown) m.serviceId], ['c', 'c', 'c']);
      expect({for (final m in shown) m.run}.length, 1);
      expect([for (final m in shown) m.source], everyElement(LegMarkSource.auto));
      expect([for (final m in shown) (m.code, m.color)], everyElement(('JC', 0xF15A22)));
      expect([for (final m in shown) m.pickable], everyElement(isFalse));
      expect([for (final m in shown) m.lineId], ['ly', 'lc', 'lt'], reason: '기록 노선은 그대로');
      // 경계를 「내려서 환승」으로 켜도 이름은 그대로다(DESIGN §6.1)
      final down = legMarks(network, journey, calls, alighted: [true, true], marks: marks);
      expect([for (final m in down) m.serviceId], ['c', 'c', 'c']);
      // 순위에 쓰는 환승 수는 앉은 채 지나는 이음을 세지 않는다. 한 계통이 세 구간을 모두 태우므로 「내려서 환승함」의 처음 값도 꺼짐이다
      expect(rankingTransfers(network, journey), 0);
      expect(defaultAlightedFlags(network, journey, calls), [false, false]);
      // 넓은 계통 표식이 없으면 둘이 덮어 법적 노선
      final plain = legMarks(network, journey, calls);
      expect([for (final m in plain) m.serviceId], [null, null, null]);
      expect({for (final m in plain) m.run}.length, 3);
    });

    group('「내려서 환승」의 처음 값 defaultAlightedFlags', () {
      // 고리 loop: s–(la)–t–(lb)–s. 이음은 t와, 마지막 부분과 첫 부분이 만나는 s에 있다
      Network ring({bool closed = true}) => _net([
            _r('ra', 'la', ['s', 'a', 't'], [1000, 1000]),
            _r('rb', 'lb', ['t', 'b', 's'], [3000, 1000]),
          ], services: [
            NetService(id: 'loop', closed: closed, editions: const [
              NetServiceEdition(parts: [
                NetServicePart(routeId: 'ra', from: 's', to: 't'),
                NetServicePart(routeId: 'rb', from: 't', to: 's'),
              ]),
            ]),
          ]);

      test('고리 계통은 처음 역에서도 이어 달린다. 고리가 아니면 잇지 않는다', () {
        final network = ring();
        final journey = planJourney(network, 'b', 'a', date: day, today: _today) as Journey;
        final calls = _early(network, journey);
        expect((journey.legs.first.to, calls.single.byService), ('s', Sure.yes));
        expect(defaultAlightedFlags(network, journey, calls), [false]);
        expect(rankingTransfers(network, journey), 0);
        // 고리의 두 이음이 모두 있어야 어느 쪽으로 돌아도 같다
        for (final (a, node, c) in const [('rb', 's', 'ra'), ('ra', 's', 'rb'), ('ra', 't', 'rb')]) {
          JourneyLeg leg(String route, String from, String to) => JourneyLeg(lineId: 'l${route[1]}', routeId: route, from: from, to: to, meters: 1000);
          expect(judgeBoundaryEarly(network, leg(a, a[1], node), leg(c, node, c[1]), day: day)?.kind, BoundaryKind.service, reason: '$a $node $c');
        }
        final open = ring(closed: false);
        expect(_early(open, journey).single.byService, Sure.no);
      });

      // p–q–r–s 네 노선. x는 p~r, y는 q~s를 달린다
      Network chain({Set<String>? stops, List<NetService> more = const []}) => _net([
            _r('r1', 'l1', ['p', 'q'], [1000]),
            _r('r2', 'l2', ['q', 'r'], [1000]),
            _r('r3', 'l3', ['r', 's'], [1000]),
          ], services: [
            _service('x', [('r1', 'p', 'q'), ('r2', 'q', 'r')], stops: stops),
            _service('y', [('r2', 'q', 'r'), ('r3', 'r', 's')]),
            ...more,
          ]);
      List<bool> flags(Network network, {List<BoundaryCall>? calls}) {
        final journey = planJourney(network, 'p', 's', date: day, today: _today) as Journey;
        return defaultAlightedFlags(network, journey, calls ?? _early(network, journey));
      }

      test('경계마다 계통이 이어도 끝까지 태우는 계통이 없으면, 앞 계통이 끝나는 자리에서만 켜진다', () {
        expect(flags(chain()), [false, true]);
        expect(flags(chain(more: [_service('z', [('r1', 'p', 'q'), ('r2', 'q', 'r'), ('r3', 'r', 's')])])), [false, false]);
      });

      test('계통은 탄 역과 내린 역에 서야 한다', () {
        // x가 r에 서지 않으면 q에서 y로 갈아탄 것이다
        expect(flags(chain(stops: {'p', 'q'})), [true, false]);
        // x가 p에 서지 않으면 p에서 탈 수 없다
        expect(flags(chain(stops: {'q', 'r'})), [true, false]);
      });

      test('선로만 이어짐·그날일 수만 있는 계통·근거 없음·환승 고정은 켜지고, 이음매와 통과는 꺼진다', () {
        const seam = BoundaryCall(BoundaryKind.through, seam: SeamInfo('1997-10-01'));
        for (final call in const [
          BoundaryCall(BoundaryKind.through),
          BoundaryCall(BoundaryKind.reversal),
          BoundaryCall(BoundaryKind.unknown),
          BoundaryCall(BoundaryKind.unknown, service: Sure.maybe),
          BoundaryCall(BoundaryKind.walk),
          BoundaryCall(BoundaryKind.cut),
        ]) {
          expect(flags(chain(), calls: [call, call]), [true, true], reason: '$call');
        }
        expect(flags(chain(), calls: const [seam, BoundaryCall(BoundaryKind.passed)]), [false, false]);
        // 앉은 채 지난 경계 뒤에서도 이어 탄 계통을 센다
        expect(flags(chain(), calls: const [seam, BoundaryCall(BoundaryKind.service)]), [false, true], reason: 'x로 r까지, 거기서 y');
        expect(flags(chain(), calls: const [BoundaryCall(BoundaryKind.via, viaChange: true), BoundaryCall(BoundaryKind.via)]), [true, false]);
      });

      test('앞뒤 구간의 열차가 다르면 이음매·같은 계통이어도 켜진다. 스위치가 없는 자리는 그대로다', () {
        final whole = chain(more: [_service('z', [('r1', 'p', 'q'), ('r2', 'q', 'r'), ('r3', 'r', 's')])]);
        const same = BoundaryCall(BoundaryKind.service, service: Sure.yes);
        expect(flags(whole, calls: const [same, same]), [false, false]);
        for (final call in const [same, BoundaryCall(BoundaryKind.through, seam: SeamInfo('1997-10-01')), BoundaryCall(BoundaryKind.via)]) {
          expect(call.changingTrain().defaultAlighted, isTrue, reason: '$call');
          expect(flags(whole, calls: [call.changingTrain(), same]), [true, false], reason: '$call');
          expect(call.changingTrain(), isNot(call));
        }
        expect(flags(whole, calls: [const BoundaryCall(BoundaryKind.passed).changingTrain(), same]), [false, false]);
      });

      test('같은 노선을 곧장 이어 달리면 꺼지고, 방향을 바꾸면 켜진다', () {
        final network = _net([
          _r('ra', 'l1', ['p', 'q'], [1000]),
          _r('rb', 'l1', ['q', 'r'], [1000]),
        ]);
        final journey = planJourney(network, 'p', 'r', date: day, today: _today) as Journey;
        expect(defaultAlightedFlags(network, journey, const [BoundaryCall(BoundaryKind.unknown)]), [false]);
        expect(defaultAlightedFlags(network, journey, const [BoundaryCall(BoundaryKind.reversal)]), [true]);
      });
    });

    group('구간에 서는 역 legStops', () {
      Network line({List<NetService> services = const [], Map<(String, String), NetPeriod> stopPeriods = const {}, Set<(String, String)> passOnly = const {}}) => _net([
            _r('r1', 'l1', ['a', 'b', 'c', 'c2', 'd', 'e'], [1000, 1000, 100, 1000, 1000]),
          ], groups: const {'c': 'g_c', 'c2': 'g_c'}, services: services, stopPeriods: stopPeriods, passOnly: passOnly);
      List<Object> stops(Network network, {String from = 'a', String to = 'e', DateSpan? date, List<String?> picks = const [], bool dated = true}) {
        final found = planJourney(network, from, to, date: dated ? date ?? day : null, today: _today) as Journey;
        final mark = legMarks(network, found, const [], picks: picks).first;
        final LegStops(:stopCount, :intermediates) = legStops(network, found, 0, mark);
        return [stopCount, ...intermediates];
      }

      test('탄 역은 빼고 내린 역은 세며, 한 역의 두 노드는 한 번만 센다. 거꾸로 타도 같다', () {
        expect(stops(line()), [4, 'b', 'c', 'd']);
        expect(stops(line(), from: 'e', to: 'a'), [4, 'd', 'c2', 'b']);
        expect(stops(line(), to: 'b'), [1]);
      });

      test('계통 이름으로 보이는 구간은 그 계통이 서는 역만 센다', () {
        final rapid = _service('rapid', [('r1', 'a', 'e')], stops: {'a', 'c', 'e'});
        expect(stops(line(services: [rapid]), picks: ['rapid']), [2, 'c']);
        expect(stops(line(services: [rapid])), [4, 'b', 'c', 'd'], reason: '법적 노선 이름이면 그 노선의 모든 역');
      });

      test('그날 서지 않는 역은 세지 않는다. 날짜를 몰라도 없어진 역은 빠진다', () {
        final closed = line(stopPeriods: {
          ('r1', 'b'): const NetPeriod.fromRow(fromLo: NetPeriod.minDate, fromHi: NetPeriod.minDate, toLo: '1990-01-01', toHi: '1990-01-01'),
        });
        expect(stops(closed), [3, 'c', 'd']);
        expect(stops(closed, dated: false), [3, 'c', 'd']);
        expect(stops(closed, date: DateSpan.parse('1980-01-01')), [4, 'b', 'c', 'd']);
      });

      test('지나는 역은 청할 때만 줄에 끼우고, 역 수와 서는 역은 그대로다', () {
        List<Object> rows(Network network, Set<String> halts, {bool passes = true, String to = 'e'}) {
          final found = planJourney(network, 'a', to, date: day, today: _today) as Journey;
          final LegStops(:stopCount, :intermediates, :rows, :skipped) = legStops(network, found, 0, legMarks(network, found, const []).first, halts: halts, passes: passes);
          expect([for (final row in rows) if (!row.skipped) row.node], intermediates);
          return [stopCount, skipped, for (final row in rows) row.skipped ? '-${row.node}' : row.node];
        }

        expect(rows(line(), {'a', 'g_c', 'e'}), [2, 2, '-b', 'c', '-d']);
        expect(rows(line(), {'a', 'g_c', 'e'}, passes: false), [2, 0, 'c']);
        // 한 역의 두 노드는 지나도 한 줄이다. 내리는 역은 줄에 없다
        expect(rows(line(), {'a', 'e'}), [1, 3, '-b', '-c', '-d']);
        expect(rows(line(), {'a'}), [0, 3, '-b', '-c', '-d']);
        // 그날 서지 않는 역은 지나는 역도 아니다
        final closed = line(stopPeriods: {
          ('r1', 'b'): const NetPeriod.fromRow(fromLo: NetPeriod.minDate, fromHi: NetPeriod.minDate, toLo: '1990-01-01', toHi: '1990-01-01'),
        });
        expect(rows(closed, {'a', 'e'}), [1, 2, '-c', '-d']);
      });

      test('날짜를 모르는 저장된 경로는 오늘 다니면 오늘, 아니면 두 끝이 함께 선 마지막 날의 역을 센다', () {
        final gone = const NetPeriod.fromRow(fromLo: NetPeriod.minDate, fromHi: NetPeriod.minDate, toLo: '1990-01-01', toHi: '1990-01-01');
        final network = line(stopPeriods: {('r1', 'b'): gone});
        final legs = [
          const RideLeg(seq: 0, lineId: LineId('l1'), routeId: RouteId('r1'), fromNode: NodeId('a'), toNode: NodeId('e'), lineLabel: '', fromLabel: '', toLabel: ''),
        ];
        final journey = storedJourney(network, legs);
        expect(journey.day, isNull);
        final on = stopDay(network, journey, today: _today);
        expect(on?.lo, _today);
        final mark = legMarks(network, journey, const []).first;
        expect(legStops(network, journey, 0, mark).intermediates, ['b', 'c', 'd']);
        expect(legStops(network, journey, 0, mark, on: on).intermediates, ['c', 'd']);
        expect(stopDay(network, storedJourney(network, legs, date: '1980-01-01'), today: _today)?.lo, '1980-01-01');
      });

      test('구간 끝이 서지 않는 분기점이면 그 자리는 세지 않는다', () {
        final network = _net([
          _r('r1', 'l1', ['a', 'b', 'j'], [1000, 1000]),
          _r('r2', 'l2', ['j', 'x', 'z'], [1000, 1000]),
        ], passOnly: {('r1', 'j'), ('r2', 'j')});
        final journey = planJourney(network, 'a', 'z', date: day, today: _today) as Journey;
        final marks = legMarks(network, journey, _early(network, journey));
        expect([for (var i = 0; i < 2; i++) [legStops(network, journey, i, marks[i]).stopCount, ...legStops(network, journey, i, marks[i]).intermediates]], [
          [1, 'b'],
          [2, 'x'],
        ]);
      });
    });

    test('한 노선 구간만 덮는 계통으로는 이름이 바뀌지 않고(福島→仙台), 고를 거리로 남는다', () {
      final network = _net([
        _r('rts', 'lts', ['t', 'f', 's', 'm'], [270000, 80000, 180000]),
        _r('rta', 'lta', ['m', 'a'], [120000]),
      ], services: [
        _service('akita', [('rts', 't', 'm'), ('rta', 'm', 'a')]),
      ], shinkansen: {'lts'});
      final journey = planJourney(network, 'f', 's', date: day, today: _today) as Journey;
      final shown = legMarks(network, journey, const [], marks: RouteMarks(hues: _hues(network, lines: const {'lts': 0x008000})));
      expect(shown.single.serviceId, isNull);
      expect(shown.single.source, LegMarkSource.legal);
      expect(shown.single.color, 0x008000);
      expect(shown.single.options, ['akita']);
      expect(shown.single.pickable, isTrue);
      // 법적 노선과 이름이 같은 계통은 그 노선 자체다: 자동으로 그 계통, 고를 거리 없음
      final same = legMarks(network, journey, const [], sameNamed: const SameNames(exact: {'akita': 'lts'}));
      expect(same.single.serviceId, 'akita');
      expect(same.single.source, LegMarkSource.auto);
      expect(same.single.pickable, isFalse);
    });

    // 1994~2008년 小竹向原–池袋 꼴: 새 노선(ln)의 k–i는 그날 옛 노선(lo)의 일부였고 그 선로만 다니는 계통(new)이 있었다. 뒤에 생긴 노선의
    // 색으로 칠하면서 옛 노선의 이름과 기호를 달면 셋이 서로 다른 때의 것이 된다
    group('다른 노선의 일부이던 선로에만 다니던 계통이 그 선로의 이름이다', () {
      Network at(List<NetService> services, {String? until}) => _net([
            _r('rn', 'ln', ['w', 'k', 'm', 'i', 's'], [4000, 1000, 2000, 6000]),
            _r('ro', 'lo', ['w', 'k', 'c', 'i'], [4000, 1500, 1700]),
            _r('rx', 'lx', ['x', 'k'], [2000]),
          ], services: services, members: [
            NetMember(
                lineId: 'ln',
                memberOf: 'lo',
                fromNode: 'k',
                toNode: 'i',
                period: until == null ? _always : NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: until, toHi: until)),
          ]);
      final own = _service('new', [('rn', 'k', 'i')]);
      RouteMarks marks(Network network) => RouteMarks(
          lines: const [RouteMark(owner: 'lo', code: 'Y')],
          services: const [RouteMark(owner: 'new', code: 'N')],
          hues: _hues(network, lines: const {'ln': 0x9C3605, 'lo': 0xCE9B40}, services: const {'new': 0xC44C04, 'wide': 0x00B2E5}));
      Journey ride(List<(String, String, String, String)> legs) => Journey([
            for (final (route, line, from, to) in legs) JourneyLeg(lineId: line, routeId: route, from: from, to: to, meters: 1000),
          ], day: day, dated: true);
      const leg = ('rn', 'ln', 'k', 'i');

      test('이름·색·기호가 모두 그 계통의 것이고 거꾸로 타도 같다', () {
        final network = at([own]);
        for (final way in const [leg, ('rn', 'ln', 'i', 'k')]) {
          final mark = legMarks(network, ride([way]), const [], marks: marks(network)).single;
          expect([mark.source, mark.serviceId, mark.code, mark.color], [LegMarkSource.auto, 'new', 'N', 0xC44C04]);
          expect([mark.lineId, mark.shownLineId], ['ln', 'lo'], reason: '기록 노선은 그대로');
        }
      });

      test('같은 열차로 이어진 다른 노선 구간이 앞에 붙어도 그 선로의 이름은 그대로다', () {
        final network = at([own]);
        final shown = legMarks(network, ride(const [('rx', 'lx', 'x', 'k'), leg]), const [BoundaryCall(BoundaryKind.service)], marks: marks(network));
        expect([for (final m in shown) m.serviceId], [null, 'new']);
        expect(shown.last.color, 0xC44C04);
        expect({for (final m in shown) m.run}.length, 2);
      });

      test('그 선로를 경유역에서 둘로 나눠 타도 이름 하나로 묶인다', () {
        final network = at([own]);
        final shown = legMarks(network, ride(const [('rn', 'ln', 'k', 'm'), ('rn', 'ln', 'm', 'i')]), const [BoundaryCall(BoundaryKind.via)],
            alighted: const [false], marks: marks(network));
        expect([for (final m in shown) m.serviceId], ['new', 'new']);
        expect({for (final m in shown) m.run}.length, 1);
      });

      test('선로 밖까지 달리는 계통은 이름이 아니고, 소속이 끝난 뒤에는 법적 노선이다', () {
        final wide = at([_service('wide', [('rn', 'w', 'i')])]);
        final through = legMarks(wide, ride(const [leg]), const [], marks: marks(wide)).single;
        expect([through.source, through.serviceId, through.options], [LegMarkSource.legal, null, ['wide']]);
        final later = at([own], until: '2008-06-14');
        final now = legMarks(later, ride(const [leg]), const [], marks: marks(later)).single;
        expect([now.source, now.serviceId, now.shownLineId, now.color], [LegMarkSource.legal, null, 'ln', 0x9C3605]);
      });

      test('이름이 될 계통이 둘이면 고르지 않고 법적 노선이다', () {
        final network = at([own, _service('two', [('rn', 'k', 'i')])]);
        final mark = legMarks(network, ride(const [leg]), const [], marks: marks(network)).single;
        expect([mark.source, mark.options], [LegMarkSource.legal, ['new', 'two']]);
      });
    });

    test('법적 노선 이름이면 그 노선의 기호·색만(덮는 계통의 기호를 붙이지 않음), 고른 계통이 있으면 그 이름·색, 덮지 않는 계통은 무시', () {
      final network = tokyo();
      final journey = planJourney(network, 'k', 't', date: day, today: _today) as Journey;
      final shown = legMarks(network, journey, const [], marks: marks).single;
      expect(shown.options, ['c', 'kt']);
      expect(shown.code, isNull, reason: '덮는 계통의 기호 JC·JK');
      expect(shown.color, 0x3CB371);
      final picked = legMarks(network, journey, const [], picks: const ['kt'], marks: marks).single;
      expect([picked.source, picked.serviceId, picked.code, picked.color], [LegMarkSource.picked, 'kt', 'JK', 0x00B2E5]);
      expect(picked.pickable, isTrue, reason: '바꾸기');
      final stale = legMarks(network, journey, const [], picks: const ['ym'], marks: marks).single;
      expect(stale.source, LegMarkSource.legal);
      expect([picked.legalCode, chipHue(picked.legalStretches.hues, picked.legalWhole)], [null, 0x3CB371], reason: '법적 노선으로 보일 때의 것은 따로 든다');
      // 덮는 계통이 하나뿐이라도 노선 이름에는 노선의 색 칩만이다
      final near = planJourney(network, 'u', 'k', date: day, today: _today) as Journey;
      final one = legMarks(network, near, const [], marks: marks).single;
      expect([one.serviceId, one.options, one.code, one.color], [null, ['kt'], null, 0x3CB371]);
      final chosen = legMarks(network, near, const [], picks: const ['kt'], marks: marks).single;
      expect([chosen.serviceId, chosen.code, chosen.color], ['kt', 'JK', 0x00B2E5]);
    });

    test('계통 고르기: 이웃 묶기(S 경계, 덮음, 사용자가 내림을 켜지 않음), 정하지 않음은 묶음 전체를 풂', () {
      final network = tokyo();
      final journey = planJourney(network, 's', 't', date: day, today: _today) as Journey;
      final calls = _early(network, journey);
      final alighted = [true, true];
      final options = serviceOptions(network, journey, calls, leg: 2, alighted: alighted, marks: marks);
      expect([for (final o in options) (o.serviceId, o.reachFrom, o.reachTo)], [('c', 0, 2), ('kt', 2, 2)],
          reason: '이웃까지 이어지는 계통이 먼저');
      final bound = pickLegService(network, journey, calls, leg: 2, serviceId: 'c', alighted: alighted);
      expect(bound.picks, ['c', 'c', 'c']);
      expect(bound.boundaries, {0: false, 1: false});
      expect(bound.also, [(from: 0, to: 1)]);
      final shown = legMarks(network, journey, calls, alighted: [false, false], picks: bound.picks, marks: marks);
      expect([for (final m in shown) m.source], everyElement(LegMarkSource.picked));
      expect({for (final m in shown) m.run}.length, 1);
      // 사용자가 직접 내림을 켠 경계는 넘지 않는다
      final held = pickLegService(network, journey, calls, leg: 2, serviceId: 'c', alighted: alighted, touched: const {1});
      expect(held.picks, [null, null, 'c']);
      expect(held.boundaries, isEmpty);
      // 정하지 않음: 묶음 전체를 풀고 묶을 때 바꾼 경계를 처음 값으로
      final cleared = pickLegService(network, journey, calls, leg: 0, serviceId: null, picks: bound.picks, alighted: [false, false]);
      expect(cleared.picks, [null, null, null]);
      expect(cleared.boundaries, {0: null, 1: null});
      // 다른 계통으로 바꾸면 그 계통 기준으로 다시 묶는다(kt는 東北 구간만)
      final changed = pickLegService(network, journey, calls, leg: 2, serviceId: 'kt', picks: bound.picks, alighted: [false, false]);
      expect(changed.picks, [null, null, 'kt']);
      expect(changed.boundaries, {0: null, 1: null});
      // 고른 묶음 안 경계에서 내려도 고른 계통은 남고 표시만 둘로 나뉜다
      final split = legMarks(network, journey, calls, alighted: [false, true], picks: bound.picks, marks: marks);
      expect([for (final m in split) m.serviceId], ['c', 'c', 'c']);
      expect({for (final m in split) m.run}.length, 2);
    });

    test('고른 묶음이 있어도 시트는 푼 상태에서 잰다: 적은 범위가 고른 뒤의 범위와 같고, 고르면 사라질 계통을 권하지 않는다', () {
      final network = tokyo();
      final journey = planJourney(network, 's', 't', date: day, today: _today) as Journey;
      final calls = _early(network, journey);
      final bound = pickLegService(network, journey, calls, leg: 2, serviceId: 'c', alighted: const [true, true]);
      List<(String, int, int)> sheet(List<String?> picks, List<bool> alighted, {Set<int> touched = const {}}) => [
            for (final o in serviceOptions(network, journey, calls, leg: 2, picks: picks, alighted: alighted, touched: touched, marks: marks))
              (o.serviceId, o.reachFrom, o.reachTo),
          ];
      expect(sheet(bound.picks, const [false, false]), sheet(const [], const [true, true]));
      expect(sheet(bound.picks, const [false, false]).first, ('c', 0, 2));
      // 사용자가 직접 직통으로 둔 경계는 풀어도 직통이다
      expect(sheet(bound.picks, const [false, false], touched: const {0, 1}).first, ('c', 0, 2));

      // near는 k에 서지 않는다. k에서 내린 것으로 저장된 기록이면, wide로 묶어 k를 지나가게 둔 상태에서 near를 고르면 k에서 내리게 된다
      final other = _net([
        _r('ra', 'la', ['s', 'k'], [1000]),
        _r('rb', 'lb', ['k', 't'], [1000]),
      ], services: [
        _service('wide', [('ra', 's', 'k'), ('rb', 'k', 't')]),
        _service('near', [('ra', 's', 'k')], stops: {'s'}),
      ]);
      final through = planJourney(other, 's', 't', date: day, today: _today) as Journey;
      final joints = _early(other, through);
      final held = pickLegService(other, through, joints, leg: 0, serviceId: 'wide', alighted: const [true], resting: const [true]);
      expect(held.boundaries, {0: false});
      final options = serviceOptions(other, through, joints, leg: 0, picks: held.picks, alighted: const [false], resting: const [true]);
      expect([for (final o in options) o.serviceId], ['wide']);
      for (final option in options) {
        final again = pickLegService(other, through, joints,
            leg: 0, serviceId: option.serviceId, picks: held.picks, alighted: const [false], resting: const [true]);
        final after = [true];
        again.boundaries.forEach((b, value) => after[b] = value ?? true);
        final shown = legMarks(other, through, joints, picks: again.picks, alighted: after).first;
        expect((shown.source, shown.serviceId), (LegMarkSource.picked, option.serviceId));
      }

      // 직통으로 저장된 기록은 풀어도 저장된 값이다. near는 k를 지나가기만 하므로 고를 수 있고, 고른 뒤에도 남는다
      final stored = serviceOptions(other, through, joints, leg: 0, picks: held.picks, alighted: const [false], resting: const [false]);
      expect([for (final o in stored) o.serviceId], ['wide', 'near']);
      final near = pickLegService(other, through, joints,
          leg: 0, serviceId: 'near', picks: held.picks, alighted: const [false], resting: const [false]);
      expect(near.picks, ['near', null]);
      expect(near.boundaries, {0: null});
      expect(legMarks(other, through, joints, picks: near.picks, alighted: const [false]).first.serviceId, 'near');
    });

    test('지금 고른 계통은 푼 상태에서 맞지 않아도 시트에 남아 풀 수 있고, 다시 골라도 그대로다', () {
      // x는 s·m에만 선다. 셋째 구간을 y로 고른 동안 s~m을 x로 묶고 y를 풀면, x는 t까지 넓혀 재어 맞지 않는다
      final network = _net([
        _r('ra', 'la', ['s', 'k'], [1000]),
        _r('rb', 'lb', ['k', 'm'], [1000]),
        _r('rc', 'lc', ['m', 't'], [1000]),
      ], services: [
        _service('x', [('ra', 's', 'k'), ('rb', 'k', 'm'), ('rc', 'm', 't')], stops: {'s', 'm'}),
        _service('y', [('rc', 'm', 't')]),
      ]);
      final journey = planJourney(network, 's', 't', date: day, today: _today) as Journey;
      final calls = _early(network, journey);
      const picks = ['x', 'x', null], alighted = [false, true];
      expect(legMarks(network, journey, calls, picks: picks, alighted: alighted).first.serviceId, 'x');
      final sheet = serviceOptions(network, journey, calls, leg: 0, picks: picks, alighted: alighted);
      expect([for (final o in sheet) (o.serviceId, o.reachFrom)], [('x', 0)]);
      final again = pickLegService(network, journey, calls, leg: 0, serviceId: 'x', picks: picks, alighted: alighted);
      expect(again.picks, picks);
      expect(again.boundaries, {0: null}, reason: '처음 값도 직통이라 묶은 값을 따로 두지 않는다');
      expect(defaultAlightedFlags(network, journey, calls), alighted, reason: 'x는 m에 서고 t에는 서지 않는다');
      final none = pickLegService(network, journey, calls, leg: 0, serviceId: null, picks: picks, alighted: alighted);
      expect(none.picks, [null, null, null]);
      expect(none.boundaries, {0: null});
    });

    group('기호는 구간 전체를 덮을 때만', () {
      // 東海道本線(東京–熱海–米原)의 CA는 熱海부터, 山陽本線(岩国–下関–門司)의 JA는 下関부터인 꼴. o–p–q–r–s 한 계통
      final network = _net([
        _r('rt', 'lt', ['o', 'p', 'q', 'r', 's'], [1000, 1000, 1000, 1000]),
      ], services: [
        _service('v', [('rt', 'o', 's')]),
      ]);
      const seqs = {
        'rt': {'o': [0], 'p': [1], 'q': [2], 'r': [3], 's': [4]},
      };
      RouteMark part(String owner, String from, String to, {String? code = 'CA'}) =>
          RouteMark(owner: owner, routeId: 'rt', fromNode: from, toNode: to, code: code);
      LegMark show(String from, String to, {List<RouteMark> lines = const [], List<RouteMark> services = const [], String? pick}) => legMarks(
              network, planJourney(network, from, to, date: day, today: _today) as Journey, const [],
              picks: [pick], marks: RouteMarks(lines: lines, services: services, seqs: seqs))
          .single;

      test('법적 노선: 전체를 덮으면 기호, 앞·뒤·가운데가 비면 칩만', () {
        String? of(String from, String to, List<RouteMark> lines) => show(from, to, lines: lines).code;

        final tail = [part('lt', 'p', 's')];
        expect(of('p', 's', tail), 'CA');
        expect(of('q', 'r', tail), 'CA');
        expect(of('o', 's', tail), isNull, reason: '앞이 빔');
        expect(of('s', 'o', tail), isNull, reason: '거꾸로 타도 같다');
        expect(of('o', 's', [part('lt', 'o', 'r')]), isNull, reason: '뒤가 빔');
        // 둘로 나뉜 행이 함께 덮으면 기호, 가운데 한 칸이 비면 없음
        expect(of('o', 's', [part('lt', 'o', 'q'), part('lt', 'q', 's')]), 'CA');
        expect(of('o', 's', [part('lt', 'o', 'q'), part('lt', 'r', 's')]), isNull, reason: '가운데가 빔');
      });

      test('이름이 같아 노선 자체로 보는 계통의 기호는 그 노선의 것이다', () {
        LegMark of(Map<String, String> exact) => legMarks(
                network, planJourney(network, 'o', 's', date: day, today: _today) as Journey, const [],
                marks: RouteMarks(services: [part('v', 'o', 's')], seqs: seqs), sameNamed: SameNames(exact: exact))
            .single;
        final same = of(const {'v': 'lt'});
        expect([same.code, same.legalCode], ['CA', 'CA']);
        final other = of(const {});
        expect([other.serviceId, other.code, other.legalCode], [null, null, null]);
      });

      test('고른 계통: 일부만 덮는 기호는 구간의 것이 아니다', () {
        LegMark picked(List<RouteMark> services) => show('o', 's', services: services, pick: 'v');
        final full = picked([part('v', 'o', 's')]);
        expect([full.source, full.code], [LegMarkSource.picked, 'CA']);
        final half = picked([part('v', 'q', 's')]);
        expect([half.source, half.code], [LegMarkSource.picked, null]);
      });
    });

    group('구간 안에서 바뀌는 색', () {
      // 紀勢本線 꼴: o–p(회사 색), p–r(구간의 색), r–s(색 없음)
      final network = _net([
        _r('rt', 'lt', ['o', 'p', 'q', 'r', 's'], [1000, 2000, 3000, 4000]),
      ], services: [
        _service('v', [('rt', 'o', 's')]),
      ]);
      const parts = [
        LineHue(lineId: 'lt', routeId: 'rt', from: 'o', to: 'p', color: 0xF77321),
        LineHue(lineId: 'lt', routeId: 'rt', from: 'p', to: 'r', color: 0x1AB3C3),
        LineHue(lineId: 'lt', routeId: 'rt', from: 'r', to: 's'),
      ];
      LegMark show(String from, String to, {Map<String, int> services = const {}, Map<String, int> wholes = const {}, String? pick}) => legMarks(
              network, planJourney(network, from, to, date: day, today: _today) as Journey, const [],
              picks: [pick], marks: RouteMarks(hues: _hues(network, parts: parts, services: services, wholes: wholes)))
          .single;

      test('타는 차례의 토막과 길이. 거꾸로 타면 거꾸로다', () {
        expect(show('o', 's').stretches.hues, [(meters: 1000, color: 0xF77321), (meters: 5000, color: 0x1AB3C3), (meters: 4000, color: null)]);
        expect(show('s', 'o').stretches.hues, [(meters: 4000, color: null), (meters: 5000, color: 0x1AB3C3), (meters: 1000, color: 0xF77321)]);
        expect([for (final s in show('o', 's').stretches) '${s.from} ${s.to} ${s.edges.join(' ')}'], ['o p rt_0', 'p r rt_1 rt_2', 'r s rt_3']);
        expect(show('q', 'r').stretches.hues, [(meters: 3000, color: 0x1AB3C3)]);
      });

      test('저장한 기록에서 펼친 칸이 계통 차례여도 토막은 타는 차례다', () {
        final ride = planJourney(network, 's', 'o', date: day, today: _today) as Journey;
        final kept = Journey(ride.legs, day: ride.day, dated: ride.dated, edges: [for (final leg in ride.edges) leg.reversed.toList()]);
        final mark = legMarks(network, kept, const [], marks: RouteMarks(hues: _hues(network, parts: parts))).single;
        expect(mark.stretches.hues, show('s', 'o').stretches.hues);
      });

      test('칩: 색이 하나면 그 색, 여럿이면 노선 전체의 제 색, 없으면 타는 역 쪽 첫 토막의 색', () {
        expect(show('q', 'r', wholes: const {'lt': 0x111111}).color, 0x1AB3C3);
        expect(show('o', 'r', wholes: const {'lt': 0x111111}).color, 0x111111);
        expect(show('o', 'r').color, 0xF77321);
        expect(show('r', 'o').color, 0x1AB3C3);
        expect(show('s', 'o').color, isNull, reason: '첫 토막이 회색');
      });

      test('고른 계통에 제 색이 있으면 띠가 그 한 색이고, 없으면 달리는 구간의 노선 색이다', () {
        final own = show('o', 's', services: const {'v': 0x3CB371}, wholes: const {'lt': 0x111111}, pick: 'v');
        expect([own.stretches.hues, own.color], [
          [(meters: 10000, color: 0x3CB371)],
          0x3CB371,
        ]);
        expect(own.legalStretches.hues, show('o', 's').stretches.hues);
        final plain = show('o', 's', pick: 'v');
        expect([plain.serviceId, plain.stretches.hues], ['v', show('o', 's').stretches.hues]);
      });
    });

    test('고리 계통(closed)도 덮음에 든다: closed는 폐지가 아니라 고리', () {
      final network = tokyo();
      final loop = Network(NetworkData(
        routes: network.data.routes,
        edges: network.data.edges,
        routeEdges: network.data.routeEdges,
        stops: network.data.stops,
        attrs: network.data.attrs,
        lives: network.data.lives,
        units: const [],
        publicNodes: network.data.publicNodes,
        nodeGroups: network.data.nodeGroups,
        services: [
          const NetService(id: 'ring', closed: true, editions: [
            NetServiceEdition(parts: [NetServicePart(routeId: 'rt', from: 'u', to: 't')]),
          ]),
        ],
      ));
      final journey = planJourney(loop, 'k', 't', date: day, today: _today) as Journey;
      expect(legMarks(loop, journey, const []).single.options, ['ring']);
    });

    test('계통의 한 칸이 쉬는 날에도 다니던 구간은 그 계통이 덮고, 쉬는 칸이 든 구간은 덮지 않는다', () {
      Network net(Set<String> suspended) => _net([
            _r('ra', 'la', ['a', 'b'], [1000]),
            _r('rb', 'lb', ['b', 'c', 'd', 'e'], [1000, 1000, 1000]),
          ], services: [
            _service('through', [('ra', 'a', 'b'), ('rb', 'b', 'e')]),
          ], suspended: suspended);
      for (final suspended in [const <String>{}, const {'rb_2'}]) {
        final network = net(suspended);
        final journey = planJourney(network, 'a', 'c', date: day, today: _today) as Journey;
        final shown = legMarks(network, journey, _early(network, journey));
        expect([for (final m in shown) m.serviceId], ['through', 'through'], reason: '$suspended');
        expect(serviceOptions(network, journey, _early(network, journey), leg: 1, alighted: const [true]).single.reachFrom, 0);
      }
      final network = net(const {'rb_2'});
      const over = JourneyLeg(lineId: 'lb', routeId: 'rb', from: 'b', to: 'e', meters: 3000);
      final across = Journey(const [over], day: day, dated: true, edges: const [['rb_0', 'rb_1', 'rb_2']]);
      expect(legMarks(network, across, const []).single.options, isEmpty);
    });

    test('서지 않는 역 수(정차 차이)', () {
      final network = _net([
        _r('rt', 'lt', ['u', 'p', 'q', 't'], [1000, 1000, 1000]),
      ], services: [
        _service('rapid', [('rt', 'u', 't')], stops: {'u', 't'}),
        _service('local', [('rt', 'u', 't')]),
      ]);
      final journey = planJourney(network, 'u', 't', date: day, today: _today) as Journey;
      final options = serviceOptions(network, journey, const [], leg: 0, alighted: const []);
      expect([for (final o in options) (o.serviceId, o.passes, o.first, o.last)], [('local', 0, 'u', 't'), ('rapid', 2, 'u', 't')]);
    });

    test('정차 조건: 탄 역·내린 역에 서지 않는 계통은 권하지도 이름 붙이지도 않는다. 직통 경계는 지나가기만 하면 된다', () {
      // u—p—q—t 한 계통(rt)과 t—w 다른 계통(rw). rapid는 u·t·w에만 서고 local은 모두 선다. rapid만 t 너머 w까지 간다
      final network = _net([
        _r('rt', 'lt', ['u', 'p', 'q', 't'], [1000, 1000, 1000]),
        _r('rw', 'lw', ['t', 'w'], [1000]),
      ], services: [
        _service('rapid', [('rt', 'u', 't'), ('rw', 't', 'w')], stops: {'u', 't', 'w'}),
        _service('local', [('rt', 'u', 't')]),
      ]);
      // p→t: rapid는 p에 서지 않는다
      final fromP = planJourney(network, 'p', 't', date: day, today: _today) as Journey;
      expect(legMarks(network, fromP, const []).single.options, ['local']);
      expect([for (final o in serviceOptions(network, fromP, const [], leg: 0, alighted: const [])) o.serviceId], ['local']);
      expect(legMarks(network, fromP, const [], picks: const ['rapid']).single.source, LegMarkSource.legal, reason: '옛 고름도 산 표시가 아니다');
      // u→t: 둘 다 선다
      final fromU = planJourney(network, 'u', 't', date: day, today: _today) as Journey;
      expect(legMarks(network, fromU, const []).single.options, ['local', 'rapid']);
      // p→w: p에서 rt를 타고 t에서 rw로. 경계 t가 직통(내리지 않음)이면 rapid가 지나가기만 해도 되지만 탄 역 p에는 서야 한다
      final across = planJourney(network, 'p', 'w', date: day, today: _today) as Journey;
      final calls = _early(network, across);
      expect([for (final m in legMarks(network, across, calls, alighted: const [false])) m.options], [
        ['local'],
        ['rapid'],
      ]);
      // q→w를 rapid로 고른 경우와 같은 꼴: q에 서지 않으므로 묶음째 거른다
      expect(legMarks(network, across, calls, alighted: const [false], picks: const ['rapid', 'rapid']).first.source,
          LegMarkSource.legal);
      // 자동 이름: u→w 직통 줄 전체를 덮는 계통은 rapid 하나이고 두 끝(u·w)에 선다. p→w는 탄 역 p에 서지 않아 이름이 없다
      final whole = planJourney(network, 'u', 'w', date: day, today: _today) as Journey;
      expect([for (final m in legMarks(network, whole, _early(network, whole))) m.serviceId], everyElement('rapid'));
      expect([for (final m in legMarks(network, across, calls)) m.serviceId], everyElement(isNull), reason: '탄 역 p에 서지 않는다');
      expect(servicesWithoutStops(network), 1);
    });

    test('정차 조건: 내리지 않은 경계의 역은 서지 않아도 되고, 내린 경계면 서야 한다', () {
      // through는 u–t를 지나지만 u에만 선다. t 너머는 제 자료에 없어 그 구간 하나만 묶는다
      final network = _net([
        _r('rt', 'lt', ['u', 'p', 't'], [1000, 1000]),
        _r('rw', 'lw', ['t', 'w'], [1000]),
      ], services: [
        _service('through', [('rt', 'u', 't')], stops: {'u'}),
        _service('back', [('rw', 't', 'w')], stops: {'w'}),
      ]);
      final whole = planJourney(network, 'u', 'w', date: day, today: _today) as Journey;
      final calls = _early(network, whole);
      List<List<String>> options(bool alight) => [for (final m in legMarks(network, whole, calls, alighted: [alight])) m.options];
      expect(options(false), [
        ['through'],
        ['back'],
      ]);
      expect(options(true), [isEmpty, isEmpty]);
      expect([for (final o in serviceOptions(network, whole, calls, leg: 0, alighted: const [false])) o.serviceId], ['through']);
      expect(serviceOptions(network, whole, calls, leg: 0, alighted: const [true]), isEmpty);
    });

    test('법적 노선과 이름이 같은 계통 찾기', () {
      final network = tokyo();
      final found = sameNamedServices(network,
          serviceName: (s) => const {'ym': '山手線', 'c': '中央線快速'}[s], lineName: (l) => const {'ly': '山手線', 'lc': '中央本線'}[l]);
      expect(found.exact, {'ym': 'ly'});
      expect(found.bare, isEmpty);
    });
  });

  group('고른 계통의 저장 짝 (journeyParts)', () {
    JourneyLeg leg(String route, String line, String from, String to) =>
        JourneyLeg(lineId: line, routeId: route, from: from, to: to, meters: 1000);

    test('구간마다 기록 구간으로 옮기고, 붙인 두 구간은 같을 때만 남긴다', () {
      final legs = [leg('r1', 'l1', 'a', 'b'), leg('r1', 'l1', 'b', 'c'), leg('r2', 'l2', 'c', 'd')];
      final parts = journeyParts(legs, [false, true], services: const ['s', 's', null]);
      expect([for (final part in parts) part.services], [
        ['s', 's'],
        [null],
      ]);
      final glued = journeyParts(legs, [false, true],
          viaSplits: const [ViaSplit(0, glue: true, change: false)], services: const ['s', 's', 'x']);
      expect([for (final part in glued) [for (var i = 0; i < part.legs.length; i++) part.serviceAt(i)]], [
        ['s'],
        ['x'],
      ]);
      final mixed = journeyParts(legs, [false, true],
          viaSplits: const [ViaSplit(0, glue: true, change: false)], services: const ['s', 't', null]);
      expect(mixed.first.serviceAt(0), isNull);
      expect(journeyParts(legs, [true, true]).first.services, isEmpty, reason: '고른 것이 없으면 비어 있다');
    });
  });
}
