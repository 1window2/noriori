import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

// 이름이 다른 두 역을 걸어서 갈아타기 (docs/research/v1.1.0-walk-transfer-design.md).

const _always = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);
const _today = '2026-12-22';

NetPeriod _from(String from, [String to = DateSpan.maxDate]) => NetPeriod.fromRow(fromLo: from, fromHi: from, toLo: to, toHi: to);

typedef _Line = ({String id, String line, List<String> nodes, List<int> meters});

_Line _r(String id, String line, List<String> nodes, List<int> meters) => (id: id, line: line, nodes: nodes, meters: meters);

Network _net(
  List<_Line> routes, {
  List<NetWalk> walks = const [],
  Map<String, String> groups = const {},
  Map<String, String> hubs = const {},
  Set<(String, String)> passOnly = const {},
  Map<String, String> types = const {},
  Map<String, NetPeriod> periods = const {},
  Set<String> shinkansen = const {},
  List<NetService> services = const [],
}) {
  final edges = <NetEdge>[];
  final routeEdges = <NetRouteEdge>[];
  final stops = <NetStop>[];
  final attrs = <NetAttr>[];
  final lives = <NetLife>[];
  for (final route in routes) {
    final period = periods[route.id] ?? _always;
    for (var k = 0; k + 1 < route.nodes.length; k++) {
      final id = '${route.id}_$k';
      edges.add(NetEdge(id: id, n: edges.length + 1, from: route.nodes[k], to: route.nodes[k + 1], meters: route.meters[k]));
      routeEdges.add(NetRouteEdge(routeId: route.id, seq: k, edgeId: id));
      attrs.add(NetAttr(edgeId: id, lineId: route.line, operatorId: 'o', lineageId: 'lg-${route.line}', carryoverGroup: 'c', period: period));
      lives.add(NetLife(edgeId: id, suspended: false, period: period));
    }
    for (final (seq, node) in route.nodes.indexed) {
      stops.add(NetStop(
          routeId: route.id, seq: seq, node: node, kmCum: null, isStop: !passOnly.contains((route.id, node)), period: period));
    }
  }
  return Network(NetworkData(
    routes: [
      for (final route in routes)
        NetRoute(
            id: route.id, lineId: route.line, role: 'main', fromNode: route.nodes.first, toNode: route.nodes.last, closed: false),
    ],
    edges: edges,
    routeEdges: routeEdges,
    stops: stops,
    attrs: attrs,
    lives: lives,
    units: const [],
    publicNodes: {for (final route in routes) ...route.nodes},
    nodeGroups: groups,
    walks: walks,
    hubs: hubs,
    lineTypes: types,
    shinkansenLines: shinkansen,
    services: services,
  ));
}

List<String> _way(Journey journey) => [for (final leg in journey.legs) '${leg.from}-${leg.routeId}-${leg.to}'];

void main() {
  final day = DateSpan.parse(_today);
  // a ─ s ─ x(三ノ宮) ─ b 와 y(三宮) ─ m ─ z. x와 y는 이름이 다른 두 역이고 걸어서 갈아탄다
  const jr = (id: 'jr', line: 'ljr', nodes: ['a', 's', 'x', 'b'], meters: [9000, 1000, 7000]);
  const metro = (id: 'me', line: 'lme', nodes: ['y', 'm', 'z'], meters: [2000, 3000]);
  final xy = NetWalk(from: 'x', to: 'y', meters: 170, period: _from('2000-01-01'));

  Journey? find(Network network, String from, String to, {DateSpan? on, List<String> via = const []}) =>
      switch (planJourney(network, from, to, date: on ?? day, today: _today, via: via)) { final Journey j => j, _ => null };

  group('환승의 세 갈래', () {
    NetWalk pair(TransferKind kind, NetPeriod period, {bool track = false}) =>
        NetWalk(from: 'x', to: 'y', meters: 170, period: period, kind: kind, track: track);

    test('같은 역은 환승, 다른 역은 쌍의 갈래이고 두 방향이 같다. 적지 않은 갈래는 간접환승이다', () {
      final same = _net([jr, metro], groups: const {'x': 'g', 'y': 'g'});
      expect(same.transferKind('x', 'y', day), TransferKind.direct);
      expect(same.transferKind('x', 'x', day), TransferKind.direct);
      for (final (walk, kind) in [(xy, TransferKind.indirect), (pair(TransferKind.walk, _always), TransferKind.walk)]) {
        final network = _net([jr, metro], walks: [walk]);
        expect(network.transferKind('x', 'y', day), kind);
        expect(network.transferKind('y', 'x', day), kind);
        expect(network.transferKind('x', 'y', null), kind);
      }
    });

    test('지도가 한 환승역으로 그리는 두 역은 쌍이 있어도 환승이다', () {
      final network = _net([jr, metro], walks: [xy], hubs: const {'x': 'h', 'y': 'h', 'a': 'other'});
      expect(network.transferKind('x', 'y', day), TransferKind.direct);
      expect(network.transferKind('x', 'a', day), isNot(TransferKind.direct));
    });

    test('갈래는 그날 것이다. 그날 쌍이 없으면 다른 날의 갈래, 쌍이 아예 없으면 환승이 아니다', () {
      final network = _net([jr, metro], walks: [
        pair(TransferKind.indirect, _from('2000-01-01', '2010-01-01')),
        pair(TransferKind.walk, _from('2010-01-01', '2020-01-01')),
      ]);
      expect(network.transferKind('x', 'y', DateSpan.parse('2005-06-01')), TransferKind.indirect);
      expect(network.transferKind('x', 'y', DateSpan.parse('2015-06-01')), TransferKind.walk);
      expect(network.transferKind('x', 'y', day), TransferKind.indirect);
      expect(_net([jr, metro]).transferKind('x', 'y', day), isNull);
      expect(_net([jr, metro], walks: [pair(TransferKind.indirect, _always, track: true)]).transferKind('x', 'y', day), isNull,
          reason: '선로만 이어졌던 두 역은 쌍이 아니다');
    });

    test('도보환승 쌍도 한 번에 기록이 똑같이 걷는다. 길·환승 수·경계 판정이 간접환승과 같다', () {
      final indirect = _net([jr, metro], walks: [xy]);
      final walk = _net([jr, metro], walks: [pair(TransferKind.walk, xy.period)]);
      final journey = find(walk, 'a', 'z')!;
      expect(_way(journey), _way(find(indirect, 'a', 'z')!));
      expect(rankingTransfers(walk, journey), 1);
      expect(judgeBoundaryEarly(walk, journey.legs[0], journey.legs[1], day: day)?.kind, BoundaryKind.walk);
      expect(walk.walkable('x', 'y', day), isTrue);
    });
  });

  group('찾기', () {
    test('자료의 쌍이 있으면 걸어서 갈아타고, 없으면 길이 없다. 걷는 사이는 km가 늘지 않고 환승 한 번이다', () {
      expect(find(_net([jr, metro]), 'a', 'z'), isNull);
      final journey = find(_net([jr, metro], walks: [xy]), 'a', 'z')!;
      expect(_way(journey), ['a-jr-x', 'y-me-z']);
      expect(journey.meters, 15000);
      expect(rankingTransfers(_net([jr, metro], walks: [xy]), journey), 1);
    });

    test('한쪽 노선에만 적힌 쌍도 두 방향으로 걷는다', () {
      expect(_way(find(_net([jr, metro], walks: [xy]), 'z', 'a')!), ['z-me-y', 'x-jr-a']);
    });

    test('쌍의 기간 밖이면 걷지 않는다', () {
      final network = _net([jr, metro], walks: [xy]);
      expect(find(network, 'a', 'z', on: DateSpan.parse('1990-06-01')), isNull);
      expect(find(network, 'a', 'z', on: DateSpan.parse('2000-01-01')), isNotNull);
      expect(network.walkable('y', 'x', null), isTrue);
    });

    test('거리를 모르는 쌍도 걷는다. 시간은 환승 한 번만 센다', () {
      final network = _net([jr, metro], walks: [const NetWalk(from: 'x', to: 'y', period: _always)]);
      final journey = find(network, 'a', 'z')!;
      expect(_way(journey), ['a-jr-x', 'y-me-z']);
      expect(network.walkMinutes('x', 'y'), 0);
      expect(estimatedMinutes(network, journey), 15 / railKmh * 60 + transferMinutes);
    });

    test('자료에 걷는 시간이 있으면 두 방향 모두 그 값이고 거리로 재지 않는다. 없으면 거리에서 잰다', () {
      const pair = NetWalk(from: 'x', to: 'y', meters: 170, minutes: 47, period: _always, kind: TransferKind.walk);
      final network = _net([jr, metro], walks: [pair]);
      expect([network.walkMinutes('x', 'y'), network.walkMinutes('y', 'x')], [47, 47]);
      for (final (from, to) in const [('a', 'z'), ('z', 'a')]) {
        expect(estimatedMinutes(network, find(network, from, to)!), 15 / railKmh * 60 + transferMinutes + 47);
      }
      expect(_net([jr, metro], walks: [xy]).walkMinutes('y', 'x'), 3);
    });

    test('두 역의 선로가 이어진 동안은 걷지 않는다', () {
      final network = _net([jr, metro], walks: [xy, NetWalk(from: 'x', to: 'y', meters: 170, period: _from('2005-01-01', '2010-01-01'), track: true)]);
      expect(find(network, 'a', 'z', on: DateSpan.parse('2007-01-01')), isNull);
      expect(find(network, 'a', 'z', on: DateSpan.parse('2010-01-01')), isNotNull);
      expect(_net([jr, metro], walks: [const NetWalk(from: 'x', to: 'y', meters: 170, period: _always, track: true)]).walkable('x', 'y', null), isFalse,
          reason: '선로만 이어진 쌍은 걷는 쌍이 아니다');
    });

    test('그날 서지 않는 역에서는 걷지 않는다', () {
      expect(find(_net([jr, metro], walks: [xy], passOnly: {('jr', 'x')}), 'a', 'z'), isNull);
    });

    test('출발역에서 걸어 나가지 않고 도착역으로 걸어 들어가지 않는다', () {
      final network = _net([jr, metro], walks: [xy]);
      expect(find(network, 'x', 'z'), isNull);
      expect(find(network, 'a', 'y'), isNull);
    });

    test('도착역에 걸어갈 수 있는 역이 곁에 있어도 그 노선으로 가는 길은 그대로 찾는다', () {
      final far = _r('f', 'lf', ['a', 'm'], [30000]);
      expect(_way(find(_net([jr, metro, far], walks: [xy]), 'a', 'y')!), ['a-f-m', 'm-me-y']);
    });

    test('출발역에서 바로 걸어갈 수 있는 역으로 나중에 걸어 들어가지 않는다. 도착역 쪽도 같다', () {
      final walks = [xy, const NetWalk(from: 's', to: 'y', meters: 170, period: _always)];
      expect(find(_net([jr, metro], walks: walks), 's', 'z'), isNull);
      expect(find(_net([jr, metro], walks: walks), 'z', 's'), isNull);
      expect(_way(find(_net([jr, metro], walks: walks), 'a', 'z')!), ['a-jr-s', 'y-me-z'], reason: '다른 출발역이면 가까운 쪽에서 걷는다');
    });

    test('같은 역에서 갈아타는 길이 조금만 더 길면 걷지 않는다', () {
      final near = _r('n', 'ln', ['b', 'm'], [500]);
      expect(_way(find(_net([(id: 'jr', line: 'ljr', nodes: ['a', 'x', 'b'], meters: [9000, 1500]), metro, near], walks: [xy]), 'a', 'm')!),
          ['a-jr-b', 'b-n-m']);
    });

    test('걸어 들어간 역이 경유역이면 경유를 지난 것이고, 두 역을 차례로 경유로 둘 수 있다', () {
      final network = _net([jr, metro], walks: [xy]);
      for (final via in [['x'], ['y'], ['x', 'y'], ['y', 'm']]) {
        final journey = find(network, 'a', 'z', via: via);
        expect(journey, isNotNull, reason: '$via');
        expect((journey!.legs.first.to, journey.legs[1].from), ('x', 'y'), reason: '$via');
      }
      expect(find(network, 'a', 'z', via: ['y', 'x']), isNull);
    });
  });

  group('걷는 길이 첫 후보가 되는 때', () {
    const walked = ['a-jr-x', 'y-me-z'];

    /// 첫 후보와 목록. 길 하나만 찾는 답, 기본 후보, 목록의 1번이 모두 같은지도 본다.
    List<String> order(Network network, {List<String> via = const []}) {
      final all = planJourneyChoices(network, 'a', 'z', date: day, today: _today, via: via).all;
      final first = find(network, 'a', 'z', via: via)!;
      expect(all.first.journey.pathKey, first.pathKey);
      final plain = planJourneyDefault(network, 'a', 'z', date: day, today: _today, via: via).preferred;
      expect((plain as Journey).pathKey, first.pathKey);
      return [for (final choice in all) _way(choice.journey).join(' ')];
    }

    // 걷는 길은 늘 가장 싼 길이다. 지하철은 재래선보다 느려, 싼 길이 늦을 수 있다
    test('걷지 않는 길보다 추정 시간이 길고 환승이 적지 않으면 뒤로 간다. 목록에는 남는다', () {
      // 걷기 31분·환승 1번, 곧장 25분·환승 0번
      final direct = _net([jr, metro, _r('w', 'lw', ['a', 'z'], [21000])], walks: [xy]);
      expect(order(direct), ['a-w-z', walked.join(' ')]);
      // 환승 수가 같아도 늦으면 뒤다: 걷기 35분, b에서 갈아타면 32분
      final same = _net([jr, metro, _r('n', 'ln', ['b', 'z'], [1000])], walks: [xy], types: {'lme': 'subway'});
      expect(order(same), ['a-jr-b b-n-z', walked.join(' ')]);
    });

    test('걷지 않는 가장 싼 길이 늦어도, 그보다 비싼 다른 길이 걷는 길만큼 빠르면 그 길이 1번이다. 같은 노선의 계통 바꿈은 환승이 아니다', () {
      // 걷기 31분·환승 1번. 걷지 않는 가장 싼 길은 지하철 44분, 한 노선의 두 계통은 29분
      final network = _net([
        jr,
        metro,
        _r('w', 'lw', ['a', 'z'], [22000]),
        _r('p', 'lp', ['a', 'c'], [12500]),
        _r('q', 'lp', ['c', 'z'], [12000]),
      ], walks: [xy], types: {'lw': 'subway'});
      expect(order(network).first, 'a-p-c c-q-z');
    });

    test('서지 않는 분기점에서 갈리는 길은 그 자리의 환승을 세지 않고 견준다', () {
      // 걷기 31분·환승 1번. 걷지 않는 길은 분기점 c·d를 지나는 한 열차라 29분·환승 0번이다
      final network = _net([
        jr,
        metro,
        _r('w', 'lw', ['a', 'z'], [22000]),
        _r('p', 'lp', ['a', 'c'], [8500]),
        _r('q', 'lq', ['c', 'd'], [8000]),
        _r('r', 'lr', ['d', 'z'], [8000]),
      ], walks: [xy], types: {'lw': 'subway'}, passOnly: {('p', 'c'), ('q', 'c'), ('q', 'd'), ('r', 'd')});
      expect(order(network).first, 'a-p-c c-q-d d-r-z');
    });

    test('가장 빠른 길의 환승이 더 많으면, 환승이 많지 않은 길 가운데 가장 빠른 길과 견준다', () {
      // 걷기 45분·환승 1번. 걷지 않으면 38분·환승 2번, 40분·환승 0번
      final network = _net([
        jr,
        metro,
        _r('n', 'ln', ['a', 'c'], [5000]),
        _r('o', 'lo', ['c', 'd'], [5000]),
        _r('t', 'lt', ['d', 'z'], [5000]),
        _r('w', 'lw', ['a', 'z'], [33000]),
      ], walks: [xy], types: {'lme': 'tram'});
      expect(order(network).first, 'a-w-z');
    });

    test('환승이 더 많은 빠른 길이 갈아타는 역에 먼저 닿아도, 환승이 많지 않은 길이 거기서 갈아탈 수 있다', () {
      // 걷기 73분·환승 2번. 걷지 않고 m에서 q로 갈아타는 길은 둘이다: 47분·환승 3번, 57분·환승 2번
      final network = _net([
        _r('jr', 'ljr', ['a', 'x'], [2000]),
        _r('me', 'lme', ['y', 'v'], [10000]),
        _r('n', 'ln', ['v', 'z'], [2000]),
        _r('a1', 'la1', ['a', 'c'], [3000]),
        _r('a2', 'la2', ['c', 'd'], [3000]),
        _r('a3', 'la3', ['d', 'm'], [3000]),
        _r('b1', 'lb1', ['a', 'e'], [13000]),
        _r('b2', 'lb2', ['e', 'm'], [13000]),
        _r('q', 'lq', ['m', 'z'], [5000]),
      ], walks: [xy], types: {'lme': 'tram', 'ln': 'tram'});
      expect(order(network).first, 'a-b1-e e-b2-m m-q-z');
    });

    test('같은 역을 두 번 지나는 길에는 1번을 내주지 않는다. 그다음으로 빠른 길이 걷는 길보다 늦지 않으면 그 길이다', () {
      // 걷기 35분·환승 1번. 분기점 k까지 갔다 h로 되돌아오는 길은 앉은 채라 가장 빠르다(h에서 갈아타면 그보다 9분 늦음)
      Network network(int last) => _net([
            jr,
            _r('me', 'lme', ['y', 'm', 'z'], [2500, 2500]),
            _r('w', 'lw', ['a', 'z'], [20800]),
            _r('p', 'lp', ['a', 'h'], [10000]),
            _r('q', 'lp', ['h', 'k'], [500]),
            _r('r', 'lr', ['k', 'h', 'z'], [500, last]),
          ], walks: [xy], types: {'lw': 'subway', 'lme': 'subway'}, passOnly: {('q', 'k'), ('r', 'k')});
      expect(order(network(8000)).first, 'a-p-h h-r-z');
      final kept = order(network(12000));
      expect(kept.first, walked.join(' '));
      expect(kept, everyElement(isNot(contains('h-q-k'))));
    });

    test('지도가 한 환승역으로 그리는 두 역에서 갈아타는 길은 걷는 길이 아니라 1번을 내주지 않는다', () {
      final direct = [jr, metro, _r('w', 'lw', ['a', 'z'], [21000])];
      expect(order(_net(direct, walks: [xy])).first, 'a-w-z');
      const hubs = {'x': 'h', 'y': 'h'};
      expect(order(_net(direct, walks: [xy], hubs: hubs)).first, walked.join(' '));
      // 가장 싼 길은 u⇢v를 걸어 39분, 한 환승역에서 갈아타는 길은 31분이다
      final network = _net([
        jr,
        metro,
        _r('u', 'lu', ['a', 'u'], [10000]),
        _r('v', 'lv', ['v', 'z'], [4900]),
      ], walks: [xy, const NetWalk(from: 'u', to: 'v', meters: 170, period: _always)], hubs: hubs, types: {'lu': 'subway'});
      expect(order(network), [walked.join(' '), 'a-u-u v-v-z']);
    });

    test('추정 시간이 짧으면 1번이다', () {
      final network = _net([jr, metro, _r('n', 'ln', ['b', 'z'], [2000])], walks: [xy]);
      expect(order(network), [walked.join(' '), 'a-jr-b b-n-z']);
    });

    test('더 늦어도 환승이 적으면 1번이다', () {
      final slow = _r('me', 'lme', ['y', 'm', 'z'], [5000, 5000]);
      // 걷기 45분·환승 1번, 걷지 않으면 44분·환승 2번
      final network = _net([
        jr,
        slow,
        _r('n', 'ln', ['b', 'c'], [1000]),
        _r('o', 'lo', ['c', 'z'], [2000]),
      ], walks: [xy], types: {'lme': 'subway'});
      expect(order(network), [walked.join(' '), 'a-jr-b b-n-c c-o-z']);
    });

    group('싸지만 환승도 거리도 못하고 늦은 길은 1번이 아니다', () {
      // 가장 싼 길은 15 km·환승 2번·38분이다. 환승 한 번을 3 km로 쳐서, 걷기 5분(4.2 km)이 드는 길보다 싸다
      final cheap = [
        _r('p', 'lp', ['a', 'c'], [5000]),
        _r('q', 'lq', ['c', 'd'], [5000]),
        _r('r', 'lr', ['d', 'z'], [5000]),
      ];
      const kept = 'a-p-c c-q-d d-r-z';
      Network against(int near, int far, {int walk = 400}) => _net([
            ...cheap,
            _r('jr', 'ljr', ['a', 'x'], [near]),
            _r('me', 'lme', ['y', 'z'], [far]),
          ], walks: [NetWalk(from: 'x', to: 'y', meters: walk, period: _always)]);

      test('더 멀지 않고 환승이 많지 않은 길이 빠르면 얼마나 빠르든 그 길이 1번이고, 밀린 길은 목록에 남는다', () {
        // 14 km·환승 1번·31.8분, 15 km·환승 1번·37분
        expect(order(against(5000, 9000)), [walked.join(' '), kept]);
        expect(order(against(6000, 9000, walk: 720)), [walked.join(' '), kept]);
      });

      test('추정 시간이 같거나 더 먼 길로는 바꾸지 않는다', () {
        // 15 km·38분, 15.5 km·32.6분
        expect(order(against(6000, 9000, walk: 800)).first, kept);
        expect(order(against(6500, 9000, walk: 320)).first, kept);
      });

      test('100 km가 안 되면 나란한 新幹線이 빨라도 1번은 그대로다', () {
        final network = _net([
          _r('p', 'lp', ['a', 'c'], [5000]),
          _r('q', 'lq', ['c', 'z'], [60000]),
          _r('sh', 'lsh', ['c', 'z'], [60000]),
        ], shinkansen: {'lsh'});
        expect(order(network).first, 'a-p-c c-q-z');
      });
    });

    test('걷지 않으면 길이 없을 때는 늦어도 1번이다. 경유역이 걷는 길에만 있을 때도 같다', () {
      final network = _net([jr, metro, _r('w', 'lw', ['a', 'z'], [21000])], walks: [xy]);
      expect(order(network, via: ['m']).first, isNot('a-w-z'));
      expect(_way(find(network, 'a', 'z', via: ['y'])!), walked);
    });

    test('없어진 노선으로만 걷지 않고 갈 수 있으면 견주지 않는다', () {
      final network = _net([jr, metro, _r('w', 'lw', ['a', 'z'], [21000])], walks: [xy], periods: {'w': _from('1950-01-01', '2010-01-01')});
      final undated = planJourney(network, 'a', 'z', today: _today) as Journey;
      expect(_way(undated), walked);
      expect(_way(find(network, 'a', 'z', on: DateSpan.parse('2005-01-01'))!), ['a-w-z']);
    });
  });

  group('도보환승이 든 길', () {
    const walked = 'a-jr-x y-me-z';
    const ticketed = NetWalk(from: 'x', to: 'y', meters: 170, period: _always, kind: TransferKind.walk);

    /// 첫 후보와 목록. 기본 후보와 목록의 1번이 같은지도 본다.
    List<String> order(Network network, {DateSpan? on, List<String> via = const []}) {
      final all = planJourneyChoices(network, 'a', 'z', date: on ?? day, today: _today, via: via).all;
      final plain = planJourneyDefault(network, 'a', 'z', date: on ?? day, today: _today, via: via).preferred as Journey;
      expect(all.first.journey.pathKey, plain.pathKey);
      return [for (final choice in all) _way(choice.journey).join(' ')];
    }

    // 걷기 15 km·31분, 다른 길 60 km·지하철 120분. 시간도 거리도 환승 수도 걷는 길이 낫거나 비슷하다
    final slow = _r('w', 'lw', ['a', 'z'], [60000]);

    test('그것 없이 갈 수 있으면 아무리 늦어도 1번이 아니고 목록에 남는다. 간접환승이면 1번이다', () {
      expect(order(_net([jr, metro, slow], walks: [ticketed], types: {'lw': 'subway'})), ['a-w-z', walked]);
      expect(order(_net([jr, metro, slow], walks: [xy], types: {'lw': 'subway'})).first, walked);
    });

    test('그것 없이 가는 길이 같은 역을 두 번 지나는 것뿐이면 1번 그대로다', () {
      // r은 h에서 서지 않아, p로 k까지 갔다가 h를 다시 지난다
      final network = _net([
        jr,
        metro,
        _r('p', 'lp', ['a', 'h', 'k'], [10000, 1000]),
        _r('r', 'lr', ['k', 'h2', 'z'], [1000, 10000]),
      ], walks: [ticketed], groups: const {'h': 'g', 'h2': 'g'}, passOnly: {('r', 'h2')});
      expect(order(network), [walked]);
    });

    test('그것 없이는 길이 없으면 1번이다. 다른 길이 그날 없을 때도 같다', () {
      expect(order(_net([jr, metro], walks: [ticketed])), [walked]);
      expect(order(_net([jr, metro, slow], walks: [ticketed], periods: {'w': _from('1950-01-01', '2010-01-01')})), [walked]);
    });

    test('날짜를 모르면 오늘 망에서만 견준다. 없어진 노선으로 가는 길에 1번을 내주지 않는다', () {
      final network = _net([jr, metro, slow], walks: [ticketed], periods: {'w': _from('1950-01-01', '2010-01-01')});
      expect(_way(planJourney(network, 'a', 'z', today: _today) as Journey), walked.split(' '));
    });

    test('환승이 훨씬 많아도 목록에 남는다', () {
      // 이음으로 가는 길이 이음의 무게를 빼면 가장 싸다. 걷는 길은 환승 4번이라 다시 찾아도 환승 상한에 걸린다
      final many = _net([
        jr,
        _r('u', 'lu', ['a', 'k'], [14000]),
        _r('v', 'lv', ['k', 'z'], [14000]),
        for (final (k, (from, to)) in const [('y', 'c'), ('c', 'd'), ('d', 'e'), ('e', 'z')].indexed) _r('p$k', 'lp$k', [from, to], [1000]),
      ], walks: [ticketed], types: {'lu': 'tram', 'lv': 'tram'}, services: [
        const NetService(id: 's', closed: false, editions: [
          NetServiceEdition(parts: [NetServicePart(routeId: 'u', from: 'a', to: 'k'), NetServicePart(routeId: 'v', from: 'k', to: 'z')]),
        ]),
      ]);
      expect(order(many), ['a-u-k k-v-z', 'a-jr-x y-p0-c c-p1-d d-p2-e e-p3-z']);
    });

    test('같은 쌍이 그날 간접환승이면 간접환승으로 본다', () {
      final turned = _net([jr, metro, slow], walks: [
        NetWalk(from: 'x', to: 'y', meters: 170, period: _from('1950-01-01', '2000-01-01'), kind: TransferKind.walk),
        xy,
      ], types: {'lw': 'subway'});
      expect(order(turned).first, walked);
      expect(order(turned, on: DateSpan.parse('1990-06-01')).first, 'a-w-z');
    });

    test('도보환승으로 타는 新幹線 줄기는 1번으로 올리지 않는다. 그것 없이 타는 줄기가 있으면 그 줄기를 올린다', () {
      // 재래선 300 km. 新幹線은 y에서 탄다: a→x(60 km)에서 걷거나 r로 돌아(100 km) 간다
      Network network({required bool round}) => _net([
            _r('lc', 'lc', ['a', 'z'], [300000]),
            _r('jr', 'ljr', ['a', 'x'], [60000]),
            if (round) _r('r', 'lr', ['a', 'y'], [100000]),
            _r('sh', 'lsh', ['y', 'z'], [240000]),
          ], walks: [ticketed], shinkansen: {'lsh'});
      const trunk = 'a-jr-x y-sh-z';
      expect(order(network(round: false)), ['a-lc-z', trunk]);
      final all = order(network(round: true));
      expect(all.first, 'a-r-y y-sh-z');
      expect(all, containsAll(['a-lc-z', trunk]));
    });
  });

  group('경계·저장', () {
    final network = _net([jr, metro], walks: [xy]);
    final journey = find(network, 'a', 'z')!;

    test('늘 걷기(W): 스위치 없이 내림이고 직통이 아니다. 선로 연결이 적혀 있어도 같다', () {
      final early = judgeBoundaryEarly(network, journey.legs[0], journey.legs[1], day: day)!;
      expect((early.kind, early.toggle, early.defaultAlighted, early.through), (BoundaryKind.walk, false, true, false));
    });

    test('두 기록으로 나뉘고 걷는 두 역 모두 승하차다', () {
      final parts = journeyParts(journey.legs, [true]);
      expect([for (final p in parts) (p.fromAlighted, p.toAlighted)], [(true, true), (true, true)]);
      expect(parts.first.legs.single.to, 'x');
      expect(parts.last.legs.single.from, 'y');
    });

    test('왕복: 같은 두 역을 거꾸로 걷는다', () {
      final back = planWayBack(network, journey, date: _today, alight: [true]);
      expect(back.exact, isTrue);
      expect(_way(back.journey), ['z-me-y', 'x-jr-a']);
    });

    test('묶음 모양: 걷는 쌍은 이어진 것이다. 쌍의 기간은 보지 않고, 나누기 조각(같은 차례)에는 쓰지 않는다', () {
      JourneyMemberEnds m(String from, String to, int seq) => (seq: seq, createdAt: 0, from: from, to: to, fromAlighted: true, toAlighted: true);
      final walks = stationWalkOf(network);
      final groupOf = stationGroupOf(network);
      expect(journeyShape([m('a', 'x', 0), m('y', 'z', 1)], groupOf, walks: walks), JourneyShape.ok);
      expect(journeyShape([m('a', 's', 0), m('y', 'z', 1)], groupOf, walks: walks), const JourneyShape(JourneyShapeKind.gap, 0));
      expect(journeyShape([m('a', 'x', 0), m('y', 'z', 0)], groupOf, walks: walks), const JourneyShape(JourneyShapeKind.overlap, 0));
    });

    test('비운 자리 판정도 같다: 걷는 두 역 사이는 비운 자리가 아니다', () {
      Ride ride(int seq, String line, String from, String to) => Ride(
            rideId: RideId('$seq'),
            legs: [
              RideLeg(
                  seq: 0, lineId: LineId('l$line'), routeId: RouteId(line), fromNode: NodeId(from), toNode: NodeId(to),
                  lineLabel: line, fromLabel: from, toLabel: to),
            ],
            datasetVersion: 'e',
            createdAt: 1,
            updatedAt: 1,
            deviceId: 'd',
            journeyId: const RideId('j'),
            journeySeq: seq,
          );
      final groupOf = stationGroupOf(network);
      final walks = stationWalkOf(network);
      // 가운데 차례(1)가 빠졌다
      expect(emptiedBetween(ride(0, 'jr', 'a', 'x'), ride(2, 'me', 'y', 'z'), groupOf, walks: walks), isFalse);
      expect(emptiedBetween(ride(0, 'jr', 'a', 's'), ride(2, 'me', 'y', 'z'), groupOf, walks: walks), isTrue);
    });

    test('옛 기록 채움은 걷는 쌍을 잇지 않는다', () {
      // 한 번에 저장한 기록: ID와 여정의 시각이 같다
      String id(int n) => uuidV7(millis: 1000, randomBytes: List.filled(10, n));
      FillCandidate row(int n, String from, String to) => FillCandidate(
          rideId: id(n), deviceId: 'd', createdAt: 1000, legCount: 1, fromNode: from, toNode: to, tripId: id(9), alighted: true);
      expect(planJourneyFill([row(1, 'a', 'x'), row(2, 'y', 'z')], stationGroupOf(network), now: 2000), isEmpty);
      expect(planJourneyFill([row(1, 'a', 'x'), row(2, 'x', 'b')], stationGroupOf(network), now: 2000), hasLength(2));
    });
  });

  group('조합·경로 그림', () {
    // 두 후보가 x⇢y로 걷고 앞쪽만 다르다. 셋째는 다른 길이다
    final network = _net([
      jr,
      metro,
      _r('p', 'lp', ['a', 'q', 'x'], [6000, 9000]),
      _r('w', 'lw', ['a', 'z'], [21000]),
    ], walks: [xy]);
    Journey path(List<String> edges) {
      final all = planJourneyChoices(network, 'a', 'z', date: day, today: _today).all;
      return all.map((c) => c.journey).firstWhere((j) => j.edges.expand((e) => e).join(',') == edges.join(','));
    }

    final a = path(['jr_0', 'jr_1', 'me_0', 'me_1']);
    final b = path(['p_0', 'p_1', 'me_0', 'me_1']);
    final c = path(['w_0']);

    test('걷는 후보의 칸 열은 조합 검증을 그대로 통과한다. 쌍이 없으면 끊긴 칸 열이다', () {
      for (final journey in [a, b]) {
        expect(planJourneyCombo(network, 'a', 'z', journeySteps(journey), first: a, date: day)?.pathKey, journey.pathKey);
      }
      final bare = _net([jr, metro, _r('w', 'lw', ['a', 'z'], [21000])]);
      final check = verifyJourneyCombo(bare, 'a', 'z', journeySteps(a), first: c, date: day);
      expect(check.failure, ComboFailure.gap);
    });

    test('걸은 두 역은 노드 하나이고, 경로마다 내린 역과 다시 탄 역을 안다', () {
      final tree = buildRouteTree(network, [a, b, c], from: 'a', to: 'z', day: day);
      final knots = [for (final band in tree.bands) for (final j in band) if (j.places.length > 1) j];
      expect(knots, hasLength(1));
      expect(knots.single.places.toSet(), {'x', 'y'});
      expect(knots.single.stops, isTrue);
      expect(tree.passesAt(knots.single, tree.paths[0]), [(from: 'x', to: 'y')]);
      expect(tree.passesAt(knots.single, tree.paths[1]), [(from: 'x', to: 'y')]);
      expect(tree.passesAt(knots.single, tree.paths[2]), isEmpty);
      expect(tree.intrusions, isEmpty);
    });

    test('한 후보만 걸으면 막대 위 고리다', () {
      final tree = buildRouteTree(network, [a, c], from: 'a', to: 'z', day: day);
      expect([for (final band in tree.bands) ...band], hasLength(2));
      final runs = tree.branches[tree.paths[0].single].runs;
      expect((runs[0].to, runs[1].from), ('x', 'y'));
    });

    Journey made(Network on, List<(String, List<String>, String, String)> legs) => Journey(
          [for (final (r, _, f, t) in legs) JourneyLeg(lineId: on.routes[r]!.lineId, routeId: r, from: f, to: t, meters: 0)],
          day: day,
          edges: [for (final (_, e, _, _) in legs) e],
        );

    test('두 역을 열차로 잇는 다른 후보는 그 자리로 돌아오는 고리다', () {
      final link = _net([
        jr,
        metro,
        _r('k', 'lk', ['x', 'y'], [900]),
      ], walks: [xy]);
      final tree = buildRouteTree(link, [
        made(link, [('jr', ['jr_0', 'jr_1'], 'a', 'x'), ('me', ['me_0', 'me_1'], 'y', 'z')]),
        made(link, [('jr', ['jr_0', 'jr_1'], 'a', 'x'), ('k', ['k_0'], 'x', 'y'), ('me', ['me_0', 'me_1'], 'y', 'z')]),
      ], from: 'a', to: 'z', day: day);
      final loop = tree.branches.singleWhere((b) => b.loop);
      expect((loop.fromNode, loop.toNode), ('x', 'y'));
      final knot = [for (final band in tree.bands) for (final j in band) if (j.places.length > 1) j].single;
      expect(tree.passesAt(knot, tree.paths[1]), [(from: 'x', to: 'x'), (from: 'y', to: 'y')]);
    });

    test('세 역이 한 노드라도 조합은 걸을 수 있는 쌍만 건넌다', () {
      // x⇢y와 y⇢v는 걷지만 x–v는 안내가 없다. 세 역은 한 노드가 된다
      final three = _net([
        jr,
        metro,
        _r('p', 'lp', ['a', 'q', 'y'], [6000, 9000]),
        _r('v', 'lv', ['v', 'z'], [6000]),
      ], walks: [xy, const NetWalk(from: 'y', to: 'v', meters: 170, period: _always)]);
      final tree = buildRouteTree(three, [
        made(three, [('jr', ['jr_0', 'jr_1'], 'a', 'x'), ('me', ['me_0', 'me_1'], 'y', 'z')]),
        made(three, [('p', ['p_0', 'p_1'], 'a', 'y'), ('v', ['v_0'], 'v', 'z')]),
      ], from: 'a', to: 'z', day: day);
      final knot = [for (final band in tree.bands) for (final j in band) if (j.places.length > 1) j].single;
      expect(knot.places.toSet(), {'x', 'y', 'v'});
      final passes = {for (final combo in tree.combos) tree.passesAt(knot, combo).single};
      expect(passes, {(from: 'x', to: 'y'), (from: 'y', to: 'v'), (from: 'y', to: 'y')});
    });
  });
}
