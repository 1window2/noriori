import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

// 한 번에 기록의 경로 후보와 경유역 (DESIGN §6.1).

const _always = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);
const _today = '2026-12-21';

typedef _Line = ({String id, String line, List<String> nodes, List<int> meters});

_Line _r(String id, String line, List<String> nodes, List<int> meters) => (id: id, line: line, nodes: nodes, meters: meters);

/// 계통마다 칸을 따로 만드는 시험 망. 처음과 끝 노드가 같으면 닫힌 계통이다. [passOnly]는 서지 않고 지나는 (계통, 노드),
/// [suspended]는 운휴 중인 계통이다.
Network _net(
  List<_Line> routes, {
  Set<String> shinkansen = const {},
  Map<String, String> groups = const {},
  List<NetService> services = const [],
  Set<(String, String)> passOnly = const {},
  Set<String> suspended = const {},
  Map<String, String> types = const {},
  List<NetWalk> walks = const [],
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
      lives.add(NetLife(edgeId: id, suspended: suspended.contains(route.id), period: _always));
    }
    for (final (seq, node) in route.nodes.indexed) {
      stops.add(NetStop(
          routeId: route.id, seq: seq, node: node, kmCum: null, isStop: !passOnly.contains((route.id, node)), period: _always));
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
    walks: walks,
  ));
}

NetService _service(String id, List<(String, String, String)> parts) => NetService(
      id: id,
      closed: false,
      editions: [
        NetServiceEdition(parts: [for (final (route, from, to) in parts) NetServicePart(routeId: route, from: from, to: to)]),
      ],
    );

List<String> _routes(Journey journey) => [for (final leg in journey.legs) leg.routeId];

void main() {
  final day = DateSpan.parse(_today);
  JourneyChoices choices(Network network, String from, String to,
          {DateSpan? date, List<String> via = const [], List<bool> viaChange = const []}) =>
      planJourneyChoices(network, from, to, date: date, today: _today, via: via, viaChange: viaChange);
  List<List<String>> others(JourneyChoices found) => [for (final choice in found.others) _routes(choice.journey)];

  group('첫 후보·동률 키 (§1.2)', () {
    // 같은 거리·같은 환승 둘: a1→b1(m에서 환승)과 x1→y1(운행계통이 m에서 한 열차로 적음)
    Network tie() => _net([
          _r('a1', 'la', ['a', 'm'], [5000]),
          _r('b1', 'lb', ['m', 'z'], [5000]),
          _r('x1', 'lx', ['a', 'm'], [5000]),
          _r('y1', 'ly', ['m', 'z'], [5000]),
        ], services: [
          _service('s', [('x1', 'a', 'm'), ('y1', 'm', 'z')]),
        ]);

    test('경유가 없으면 첫 후보는 planJourney와 같다', () {
      final network = tie();
      expect(choices(network, 'a', 'z', date: day).first, planJourney(network, 'a', 'z', date: day, today: _today));
    });

    test('비용이 정확히 같으면 운행계통 이음이 많은 길이 첫 후보다. C_alt는 이음을 환승으로 세지 않는다', () {
      final journey = findJourney(tie(), 'a', 'z', date: day, today: _today)!;
      expect(_routes(journey), ['x1', 'y1']);
      expect(journey.cost, 10000);
    });
  });

  group('운행계통 이음의 쪽', () {
    // 계통 s는 a→m→z다. m에서 c 쪽, w 쪽으로는 그 계통의 열차가 없다
    final network = _net([
      _r('x', 'lx', ['a', 'm', 'c'], [5000, 5000]),
      _r('y', 'ly', ['w', 'm', 'z'], [5000, 5000]),
    ], services: [
      _service('s', [('x', 'a', 'm'), ('y', 'm', 'z')]),
    ]);
    Journey go(String from, String to) => findJourney(network, from, to, date: day, today: _today)!;

    test('계통이 놓인 쪽에서 와서 놓인 쪽으로 나갈 때만 환승이 아니다. 두 방향이 같다', () {
      for (final (from, to, joined) in const [
        ('a', 'z', true),
        ('z', 'a', true),
        ('c', 'z', false),
        ('z', 'c', false),
        ('a', 'w', false),
        ('w', 'a', false),
      ]) {
        final journey = go(from, to);
        expect(journey.cost, joined ? 10000 : 13000, reason: '$from→$to');
        expect(rankingTransfers(network, journey), joined ? 0 : 1, reason: '$from→$to 경계 판정도 같다');
      }
    });
  });

  group('新幹線과 재래선이 나란하고 m에서 z까지 더 짧은 길이 있을 때', () {
    final network = _net([
      _r('p', 'lp', ['a', 'm', 'z'], [100000, 100000]),
      _r('sh', 'lsh', ['a', 'm', 'z'], [100000, 100000]),
      _r('q', 'lq', ['m', 'k', 'z'], [50000, 40000]),
    ], shinkansen: {'lsh'});

    test('같은 우회는 한 번만 자리를 받는다: 앞 구간을 新幹線으로 바꾸는 것은 다른 후보가 이미 보인다', () {
      final all = choices(network, 'a', 'z', date: day).all;
      expect([for (final choice in all) _routes(choice.journey)], [['sh'], ['p', 'q'], ['p']]);
    });
  });

  test('저장하면 같은 기록이 되는 길은 한 후보다', () {
    // 계통 s의 열차는 m을 지나 끝 역 c까지 갔다가 돌아 나온다. 구간은 a→m, m→z 둘뿐이라 m에서 갈아탄 길과 같게 저장된다
    final network = _net([
      _r('x', 'lx', ['a', 'm'], [20000]),
      _r('y', 'ly', ['c', 'm', 'z'], [1000, 20000]),
    ], services: [
      _service('s', [('x', 'a', 'm'), ('y', 'm', 'c')]),
    ]);
    final all = choices(network, 'a', 'z', date: day).all;
    expect([for (final choice in all) choice.journey.savedKey], ['x a m ,y m z ']);
    expect(all.single.journey.edges, [['x_0'], ['y_1']]);
  });

  test('한 계통 안에서 다른 칸으로 가도 저장하는 구간이 같으면 한 후보다', () {
    // 계통 r은 b에서 z로 바로 가는 칸과 k를 도는 칸을 다 가진다. 기록은 「r b→z」 하나다
    final network = _net([
      _r('p', 'lp', ['a', 'b'], [10000]),
      _r('r', 'lr', ['x', 'b', 'z', 'k', 'b'], [5000, 10000, 6000, 6000]),
    ]);
    expect([for (final choice in choices(network, 'a', 'z', date: day).all) choice.journey.edges], [[['p_0'], ['r_1']]]);
  });

  test('운행계통 이음으로 가장 싼 길도 같은 역을 두 번 지나면 후보가 아니다', () {
    // 한 열차가 x, y, w를 이어 m을 두 번 지난다. m에서 갈아타면 3 km, 그 열차를 타고 c를 돌면 2 km다
    final network = _net([
      _r('x', 'lx', ['a', 'm'], [20000]),
      _r('y', 'ly', ['m', 'c'], [1000]),
      _r('w', 'lw', ['c', 'm', 'z'], [1000, 20000]),
    ], services: [
      _service('s', [('x', 'a', 'm'), ('y', 'm', 'c'), ('w', 'c', 'z')]),
    ]);
    expect([for (final choice in choices(network, 'a', 'z', date: day).all) _routes(choice.journey)], [['x', 'w']]);
  });

  group('운행계통 이음으로 가는 길이 1번이 되는 때', () {
    // 계통 s가 x·y를 한 열차로 잇는다. 이음을 환승으로 세면 k에서 갈아타는 p·q가 G가 더 작다
    Network network({List<int> x = const [20000], List<int> y = const [20000], List<int> change = const [19000, 19000], Map<String, String> types = const {}}) => _net([
          _r('x', 'lx', ['a', 'm'], x),
          _r('y', 'ly', ['m', 'z'], y),
          _r('p', 'lp', ['a', 'k'], [change[0]]),
          _r('q', 'lq', ['k', 'z'], [change[1]]),
        ], services: [
          _service('s', [('x', 'a', 'm'), ('y', 'm', 'z')]),
        ], types: types);

    /// 첫 후보. 기본 후보와 목록의 1번이 같은지도 본다.
    List<String> top(Network network) {
      final found = planJourneyDefault(network, 'a', 'z', date: day, today: _today).preferred as Journey;
      expect(choices(network, 'a', 'z', date: day).preferred!.pathKey, found.pathKey);
      return _routes(found);
    }

    test('타는 시간이 길어도 환승이 적어 G가 작으면 1번이고, 다른 길은 목록에 남는다', () {
      expect(top(network()), ['x', 'y']);
      final all = choices(network(), 'a', 'z', date: day).all;
      expect([for (final choice in all) _routes(choice.journey).join(' ')], ['x y', 'p q']);
    });

    test('1번보다 환승이 훨씬 많은 길은 목록에 없다', () {
      final many = _net([
        _r('x', 'lx', ['a', 'm'], [20000]),
        _r('y', 'ly', ['m', 'z'], [20000]),
        for (final (k, (from, to)) in const [('a', 'b'), ('b', 'c'), ('c', 'd'), ('d', 'e'), ('e', 'z')].indexed) _r('p$k', 'lp$k', [from, to], [6000]),
      ], services: [
        _service('s', [('x', 'a', 'm'), ('y', 'm', 'z')]),
      ]);
      expect(top(many), ['x', 'y']);
      expect([for (final choice in choices(many, 'a', 'z', date: day).all) _routes(choice.journey).join(' ')], ['x y']);
    });

    test('환승이 적어도 G가 크면 1번이 아니다', () {
      expect(top(network(types: const {'lx': 'subway', 'ly': 'subway'})), ['p', 'q']);
    });

    test('환승이 많아도 G가 작으면 1번이다', () {
      // p·q는 지하철로 90분·환승 1번. 이음으로 가는 길은 그 뒤에 두 번 갈아타도 63분이다
      final slow = _net([
        _r('x', 'lx', ['a', 'm'], [10000]),
        _r('y', 'ly', ['m', 'c'], [10000]),
        _r('v', 'lv', ['c', 'd'], [8000]),
        _r('w', 'lw', ['d', 'z'], [8000]),
        _r('p', 'lp', ['a', 'k'], [20000]),
        _r('q', 'lq', ['k', 'z'], [20000]),
      ], services: [
        _service('s', [('x', 'a', 'm'), ('y', 'm', 'c')]),
      ], types: const {'lp': 'subway', 'lq': 'subway'});
      expect(top(slow), ['x', 'y', 'v', 'w']);
    });

    test('같은 역을 두 번 지나면 1번이 되지 않는다', () {
      final back = _net([
        _r('x', 'lx', ['a', 'g1', 'h'], [5000, 5000]),
        _r('y', 'ly', ['h', 'g2', 'z'], [5000, 5000]),
        _r('p', 'lp', ['a', 'k'], [9500]),
        _r('q', 'lq', ['k', 'z'], [9500]),
      ], services: [
        _service('s', [('x', 'a', 'h'), ('y', 'h', 'z')]),
      ], groups: {'g1': 'g', 'g2': 'g'}, passOnly: {('x', 'g1')});
      expect(top(back), ['p', 'q']);
    });
  });

  group('같은 역을 두 번 지나는 줄기', () {
    // 재래선 a→z 300 km. 新幹線은 s에서 타고, s로 가는 가까운 길은 역 g를 지나쳐 h까지 갔다 되돌아온다
    Network network({required bool other}) => _net([
          _r('lc', 'lc', ['a', 'z'], [300000]),
          _r('r1', 'l1', ['a', 'g1', 'h'], [5000, 5000]),
          _r('r2', 'l2', ['h', 'g2', 's'], [5000, 1000]),
          if (other) _r('r3', 'l3', ['a', 's'], [30000]),
          _r('sh', 'lsh', ['s', 'z'], [290000]),
        ], shinkansen: {'lsh'}, groups: {'g1': 'g', 'g2': 'g'}, passOnly: {('r1', 'g1')});

    test('되돌아오지 않는 다음 줄기를 찾아 1번으로 올린다. 목록과 기본 후보가 같다', () {
      final found = planJourneyDefault(network(other: true), 'a', 'z', date: day, today: _today);
      expect(found.promoted, isTrue);
      expect(_routes(found.trunk!), ['r3', 'sh']);
      expect(choices(network(other: true), 'a', 'z', date: day).preferred!.pathKey, found.trunk!.pathKey);
    });

    test('新幹線까지 되돌아오지 않는 길이 없으면 올리지 않는다', () {
      final found = planJourneyDefault(network(other: false), 'a', 'z', date: day, today: _today);
      expect(found.trunk, isNull);
      expect(found.promoted, isFalse);
      expect(_routes(found.preferred as Journey), ['lc']);
    });
  });

  group('칸 빼기·거르기 (§1.1·§1.4)', () {
    // 첫 후보 r1(a→c) + r2(c→d). r3은 c→d만 조금 다른 근소한 변형, r4는 a→c를 아주 다르게 간다
    Network spread() => _net([
          _r('r1', 'l1', ['a', 'b', 'c'], [5000, 5000]),
          _r('r2', 'l2', ['c', 'd'], [2000]),
          _r('r3', 'l3', ['c', 'z', 'd'], [1000, 1100]),
          _r('r4', 'l4', ['a', 'w', 'c'], [6000, 6000]),
        ]);

    test('다른 계통으로 돌아가는 길은 후보, 겹치지 않는 거리가 3 km 미만이고 25% 미만인 변형은 뺀다', () {
      final found = choices(spread(), 'a', 'd', date: day);
      expect(_routes(found.first as Journey), ['r1', 'r2']);
      expect(others(found), [
        ['r4', 'r2'],
      ]);
    });

    test('역 묶음을 두 번 지나는 길은 후보가 아니다', () {
      // r7은 같은 역 묶음 B의 두 노드(b2·b3)를 지난다. 묶음이 없으면 후보다
      Network network(Map<String, String> groups) => _net([
            _r('r1', 'l1', ['a', 'b', 'c', 'd'], [2000, 2000, 2000]),
            _r('r7', 'l7', ['a', 'b2', 'm', 'b3', 'd'], [1000, 1000, 1000, 4000]),
          ], groups: groups);
      expect(others(choices(network(const {}), 'a', 'd', date: day)), [
        ['r7'],
      ]);
      expect(others(choices(network(const {'b2': 'B', 'b3': 'B'}), 'a', 'd', date: day)), isEmpty);
    });

    group('한 노선만 타는 길에서 가운데가 갈라졌다 같은 노선으로 돌아오는 길', () {
      // r1은 a→p→x→q→z이고, 다른 계통이 p에서 갈라져 q로 돌아온다. a–p·q–z는 함께 쓴다. 환승이 둘이라 짧아도 가장 싼 길은 아니다
      Network forked(int meters, {Set<String> suspended = const {}}) => _net([
            _r('r1', 'l1', ['a', 'p', 'x', 'q', 'z'], [10000, 10000, 10000, 10000]),
            _r('r2', 'l2', ['p', 'y', 'q'], [meters, meters]),
          ], suspended: suspended);

      test('첫 후보보다 짧으면 두 방향 모두 후보다', () {
        for (final (from, to) in const [('a', 'z'), ('z', 'a'), ('a', 'q'), ('p', 'z')]) {
          final found = choices(forked(8000), from, to, date: day);
          expect(_routes(found.first as Journey), ['r1'], reason: '$from→$to');
          expect(others(found), [
            [if (from != 'p') 'r1', 'r2', if (to != 'q') 'r1'],
          ], reason: '$from→$to');
          expect(found.others.single.journey.meters, (found.first as Journey).meters - 4000);
        }
      });

      test('첫 후보보다 길거나 같으면 후보가 아니다', () {
        for (final meters in const [10000, 10500, 12000]) {
          expect(others(choices(forked(meters), 'a', 'z', date: day)), isEmpty, reason: '$meters');
        }
      });

      test('걷는 거리까지 쳐서 짧아야 한다', () {
        // 옆 노선이 4 km 짧다. 양 끝에서 걷는 거리(1분 80 m)가 그보다 길면 짧은 길이 아니다
        Network beside(int minutes) => _net([
              _r('r1', 'l1', ['a', 'p', 'x', 'q', 'z'], [10000, 10000, 10000, 10000]),
              _r('r2', 'l2', ['p2', 'y', 'q2'], [8000, 8000]),
            ], walks: [
              for (final (from, to) in const [('p', 'p2'), ('q', 'q2')]) NetWalk(from: from, to: to, period: _always, minutes: minutes),
            ]);
        expect(others(choices(beside(1), 'a', 'z', date: day)), [
          ['r1', 'r2', 'r1'],
        ]);
        // 거리 상한이 아니라 걷는 거리가 막는지 보려고 상한 안의 가장 짧은 차이로 잰다
        final near = _net([
          _r('r1', 'l1', ['a', 'p', 'x', 'q', 'z'], [10000, 10000, 10000, 10000]),
          _r('r2', 'l2', ['p2', 'y', 'q2'], [9950, 9950]),
        ], walks: [
          for (final (from, to) in const [('p', 'p2'), ('q', 'q2')]) NetWalk(from: from, to: to, period: _always, minutes: 1),
        ]);
        expect(others(choices(near, 'a', 'z', date: day)), isEmpty);
      });

      test('그날 운휴인 길은 후보가 아니고, 찾기 수는 상한을 넘지 않는다', () {
        expect(others(choices(forked(8000, suspended: const {'r2'}), 'a', 'z', date: day)), isEmpty);
        // 갈림목이 상한보다 많은 노선: 역마다 막다른 지선이 있다
        final nodes = ['a', for (var i = 0; i < 40; i++) 'n$i', 'z'];
        final many = _net([
          _r('r1', 'l1', nodes, [for (var i = 0; i + 1 < nodes.length; i++) 1000]),
          for (var i = 0; i < 40; i++) _r('b$i', 'lb$i', ['n$i', 'e$i'], [500]),
        ]);
        final run = JourneyChoiceRun(many, 'a', 'z', date: day, today: _today);
        while (run.step()) {}
        expect(run.result.others, isEmpty);
        expect(run.searches, choiceBudget(0));
      });
    });

    test('같은 입력이면 늘 같은 후보다. 계통을 다른 차례로 넣은 망에서도 같다', () {
      final lines = [
        _r('r1', 'l1', ['a', 'b', 'c'], [5000, 5000]),
        _r('r2', 'l2', ['c', 'd'], [2000]),
        _r('r3', 'l3', ['c', 'z', 'd'], [1000, 1100]),
        _r('r4', 'l4', ['a', 'w', 'c'], [6000, 6000]),
      ];
      String keys(Network network) => [for (final choice in choices(network, 'a', 'd', date: day).all) choice.journey.pathKey].join('|');
      final once = keys(_net(lines));
      expect(keys(_net(lines)), once);
      expect(keys(_net(lines.reversed.toList())), once);
    });
  });

  group('新幹線 줄기·형제 (§1.2·§1.4)', () {
    test('新幹線 칸 무게 0의 길이 거리 상한을 넘으면 버리고, 상한 안의 新幹線 길을 줄기 자리에 둔다', () {
      // 新幹線 없는 길이 24분으로 가장 빨라, 新幹線 길(27분, 60분)은 줄기 찾기만 낸다
      final network = _net([
        _r('r1', 'l1', ['a', 'b', 'd'], [10000, 10000]),
        _r('sh1', 'S1', ['a', 'c'], [15000]),
        _r('r2', 'l2', ['c', 'd'], [10000]),
        _r('sh2', 'S2', ['a', 'e', 'd'], [100000, 100000]),
      ], shinkansen: {
        'S1',
        'S2'
      });
      final found = choices(network, 'a', 'd', date: day);
      expect(_routes(found.first as Journey), ['r1']);
      final trunk = found.others.where((choice) => choice.slot == ChoiceSlot.trunk).single;
      expect(_routes(trunk.journey), ['sh1', 'r2']);
    });

    test('같은 두 역 사이를 新幹線과 재래선이 나란히 이으면 형제 하나를 기준 바로 뒤에 둔다', () {
      final network = _net([
        _r('r1', 'l1', ['a', 'm'], [40000]),
        _r('r2', 'l2', ['m', 'z'], [30000]),
        _r('sh', 'S', ['m', 'z'], [30000]),
      ], shinkansen: {
        'S'
      });
      final found = choices(network, 'a', 'z', date: day);
      expect(_routes(found.first as Journey), ['r1', 'r2']);
      expect([for (final choice in found.others) choice.slot], [ChoiceSlot.sibling]);
      expect(_routes(found.others.single.journey), ['r1', 'sh']);
    });
  });

  group('날짜와 운휴 (H5)', () {
    Network down() => _net([
          _r('r1', 'l1', ['a', 'b', 'c'], [5000, 5000]),
          _r('r2', 'l2', ['a', 'x', 'c'], [6000, 6000]),
        ], suspended: {
          'r2'
        });

    test('날짜가 있으면 그날 운휴 노선은 다른 후보에 없다. 날짜를 모르면 있다', () {
      expect(others(choices(down(), 'a', 'c', date: day)), isEmpty);
      expect(others(choices(down(), 'a', 'c')), [
        ['r2'],
      ]);
    });
  });

  group('경유역 (§2)', () {
    Network line() => _net([
          _r('r1', 'l1', ['a', 'b', 'c', 'd'], [2000, 2000, 2000]),
        ]);

    test('지나기만 하는 경유는 같은 계통을 두 구간으로 쪼개고, V 처음 값은 꺼짐, 꺼진 채 저장하면 한 구간이다', () {
      final network = line();
      final journey = choices(network, 'a', 'd', date: day, via: ['c']).first as Journey;
      expect([for (final leg in journey.legs) (leg.routeId, leg.from, leg.to)], [('r1', 'a', 'c'), ('r1', 'c', 'd')]);
      expect(journey.viaSplits, [const ViaSplit(0, glue: true, change: false)]);
      expect(journey.cost, 6000);
      final call = judgeBoundaryEarly(network, journey.legs[0], journey.legs[1], day: day, via: journey.viaAt(0))!;
      expect(call.kind, BoundaryKind.via);
      expect((call.toggle, call.through, call.defaultAlighted), (true, false, false));
      final glued = journeyParts(journey.legs, [false], viaSplits: journey.viaSplits).single;
      expect([for (final leg in glued.legs) (leg.from, leg.to, leg.meters)], [('a', 'd', 6000)]);
      final split = journeyParts(journey.legs, [true], viaSplits: journey.viaSplits).single;
      expect(split.legs.length, 2);
      expect(split.transferNodes, ['c']);
    });

    test('「여기서 환승」이면 그 경유 노드에서만 같은 계통을 다시 탄다. V 처음 값은 켜짐이다', () {
      final network = line();
      final journey = choices(network, 'a', 'd', date: day, via: ['c'], viaChange: [true]).first as Journey;
      expect([for (final leg in journey.legs) (leg.from, leg.to)], [('a', 'c'), ('c', 'd')]);
      expect(journey.viaSplits, [const ViaSplit(0, glue: true, change: true)]);
      expect(journey.cost, 9000);
      expect(judgeBoundaryEarly(network, journey.legs[0], journey.legs[1], day: day, via: journey.viaAt(0))!.defaultAlighted, isTrue);
    });

    test('경유가 노선이 바뀌는 역이면 쪼개지 않고 그 경계 그대로다', () {
      final network = _net([
        _r('r1', 'l1', ['a', 'b'], [2000]),
        _r('r2', 'l2', ['b', 'c'], [2000]),
      ]);
      final journey = choices(network, 'a', 'c', date: day, via: ['b']).first as Journey;
      expect(_routes(journey), ['r1', 'r2']);
      expect(journey.viaSplits, isEmpty);
    });

    test('서지 않는 노드가 경유면 통과 고정(P)이 V보다 먼저다', () {
      final network = _net([
        _r('r1', 'l1', ['a', 'b', 'c'], [2000, 2000]),
      ], passOnly: {
        ('r1', 'b')
      });
      final journey = choices(network, 'a', 'c', date: day, via: ['b']).first as Journey;
      final call = judgeBoundaryEarly(network, journey.legs[0], journey.legs[1], day: day, via: journey.viaAt(0))!;
      expect((call.kind, call.toggle, call.defaultAlighted), (BoundaryKind.passed, false, false));
    });

    test('막다른 지선 끝을 경유로 넣으면 되짚어 돌아온다. 되짚은 두 구간은 붙이지 않는다', () {
      final network = _net([
        _r('r1', 'l1', ['a', 'b', 'c'], [2000, 2000]),
        _r('r2', 'l2', ['b', 't'], [1000]),
      ]);
      final journey = choices(network, 'a', 'c', date: day, via: ['t']).first as Journey;
      expect([for (final leg in journey.legs) (leg.routeId, leg.from, leg.to)], [
        ('r1', 'a', 'b'),
        ('r2', 'b', 't'),
        ('r2', 't', 'b'),
        ('r1', 'b', 'c'),
      ]);
      expect(journey.viaSplits, [const ViaSplit(1, glue: false, change: false)]);
      final parts = journeyParts(journey.legs, [true, false, true], viaSplits: journey.viaSplits);
      expect([for (final part in parts) part.legs.length], [1, 2, 1]);
    });

    test('계통 가운데의 경유역에서는 내려서 되짚을 수 있고 환승 무게가 붙는다. 경유가 아닌 가운데에서는 되짚지 않는다', () {
      final network = _net([
        _r('r1', 'l1', ['a', 'b', 't', 'u'], [2000, 1000, 1000]),
        _r('r2', 'l2', ['b', 'c'], [2000]),
      ]);
      final journey = choices(network, 'a', 'c', date: day, via: ['t']).first as Journey;
      expect([for (final leg in journey.legs) (leg.routeId, leg.from, leg.to)], [
        ('r1', 'a', 't'),
        ('r1', 't', 'b'),
        ('r2', 'b', 'c'),
      ]);
      expect(journey.viaSplits, [const ViaSplit(0, glue: false, change: false)]);
      expect(journey.cost, 6000 + 3000 + 3000);
    });

    test('경유 때문에만 길이 없으면 그렇다고 알린다', () {
      final network = _net([
        _r('r1', 'l1', ['a', 'b'], [2000]),
        _r('r9', 'l9', ['p', 'q'], [2000]),
      ]);
      final miss = choices(network, 'a', 'b', date: day, via: ['p']).first;
      expect(miss, isA<JourneyMiss>());
      expect((miss as JourneyMiss).via, isTrue);
      expect((planJourney(network, 'a', 'q', date: day, today: _today) as JourneyMiss).via, isFalse);
    });
  });

  group('닫힌 계통 방향 (§1.6)', () {
    // 고리 x→y→z→x: xy 100, yz 200, zx 400
    Network loop() => _net([
          _r('o', 'm', ['x', 'y', 'z', 'x'], [100, 200, 400]),
        ]);

    test('고리의 긴 쪽 후보는 그 방향과 거리를 구간에 싣고, 펼친 칸도 같다', () {
      final network = loop();
      final found = choices(network, 'y', 'z', date: day);
      final short = (found.first as Journey).legs.single;
      expect((short.direction, short.meters), (seqUp, 200));
      final long = found.others.single.journey;
      expect((long.legs.single.direction, long.meters), (seqDown, 500));
      expect(long.legs.single == short, isFalse);
      expect(long.edges, [
        ['o_0', 'o_2'],
      ]);
      final ride = Ride.draft(dateInput: _today, legs: [
        RideLeg(
          seq: 0,
          lineId: const LineId('m'),
          routeId: const RouteId('o'),
          fromNode: const NodeId('y'),
          toNode: const NodeId('z'),
          direction: long.legs.single.direction,
          lineLabel: '',
          fromLabel: '',
          toLabel: '',
        ),
      ]);
      expect(RideInterpreter(network).expansions(ride).single.edges, ['o_0', 'o_2']);
      // 날짜 모름이어도 이름 날이 비지 않는다(방향을 묻는 needsInput이 아님)
      final undated = choices(network, 'y', 'z').others.single.journey;
      expect(journeyNameDays(network, undated, createdAt: DateTime.utc(2026, 12, 21).millisecondsSinceEpoch).single, isNotNull);
    });

    test('경유로 긴 쪽을 돌면 구간마다 방향을 싣고, 같은 방향이면 붙일 수 있다', () {
      final journey = choices(loop(), 'y', 'z', date: day, via: ['x']).first as Journey;
      expect([for (final leg in journey.legs) (leg.from, leg.to, leg.direction, leg.meters)], [
        ('y', 'x', seqDown, 100),
        ('x', 'z', seqDown, 400),
      ]);
      expect(journey.viaSplits.single.glue, isTrue);
    });
  });

  group('요약 (§3.3)', () {
    test('환승 수는 처음 값이 내림인 경계 수(한 계통으로 이어 탄 경계는 빼고), 직통 가능은 그 가운데 직통 근거가 있는 수', () {
      final network = _net([
        _r('r1', 'l1', ['a', 'b'], [2000]),
        _r('r2', 'l2', ['b', 'c'], [2000]),
        _r('r3', 'l3', ['c', 'd'], [2000]),
      ], services: [
        _service('s', [('r1', 'a', 'b'), ('r2', 'b', 'c')]),
      ]);
      final journey = findJourney(network, 'a', 'd', date: day, today: _today)!;
      const calls = [BoundaryCall(BoundaryKind.service), BoundaryCall(BoundaryKind.unknown)];
      final summary = summarize(network, journey, calls: calls);
      expect((summary.alights, summary.throughs, summary.meters), (1, 0, 6000));
      const track = [BoundaryCall(BoundaryKind.through), BoundaryCall(BoundaryKind.unknown)];
      final parted = summarize(network, journey, calls: track);
      expect((parted.alights, parted.throughs), (2, 1));
      expect([for (final leg in summary.legs) leg.lineId], ['l1', 'l2', 'l3']);
      expect([for (final stop in summary.changes) stop.node], ['b', 'c']);
    });

    test('같은 노선·같은 끝인데 계통이 다르면 그 구간에 계통 이름을 보인다', () {
      final network = _net([
        _r('p', 'l1', ['a', 'b', 'z'], [2000, 2000]),
        _r('q', 'l1', ['a', 'c', 'z'], [3000, 3000]),
      ]);
      final found = choices(network, 'a', 'z', date: day);
      final journeys = [for (final choice in found.all) choice.journey];
      expect(journeys.length, 2);
      final summaries = summarizeChoices(network, journeys, [const [], const []], viaLabels: found.viaLabels);
      expect([for (final summary in summaries) summary.legs.single.showRoute], [true, true]);
    });
  });
}
