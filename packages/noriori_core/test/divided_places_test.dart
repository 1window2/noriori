import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

// 같은 역이 두 번 나오거나 한 역이 두 노드로 나뉜 선로망. 역이 아니라 자리로 보아야 맞는 규칙들을 만든 판으로 본다.

const _always = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);
const _until1990 = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: '1990-01-01', toHi: '1990-01-01');
const _from2000 = NetPeriod.fromRow(fromLo: '2000-01-01', fromHi: '2000-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);
const _today = '2026-12-29';

typedef _Hop = (String id, String from, String to, int meters);

/// 노선 하나에 계통 하나. [ring]이면 닫힌 계통이다.
Network _network(
  Map<String, List<_Hop>> routes, {
  Set<String> rings = const {},
  List<NetService> services = const [],
  List<NetNodeAlias> aliases = const [],
  List<NetNamedTrain> trains = const [],
  List<NetKmPeriod> kmPeriods = const [],
  List<NetOneWay> oneWays = const [],
  List<NetStopDirection> directions = const [],
  Map<String, String> groups = const {},
  Map<String, NetPeriod> lives = const {},
  Map<(String, String), NetPeriod> served = const {},
}) {
  final hops = [for (final MapEntry(:key, :value) in routes.entries) for (final hop in value) (route: key, hop: hop)];
  final ids = {for (final (i, item) in hops.indexed) item.hop.$1: i + 1};
  final edges = {for (final item in hops) item.hop.$1: item.hop};
  String line(String route) => 'l_$route';
  return Network(NetworkData(
    asOf: _today,
    routes: [
      for (final MapEntry(:key, :value) in routes.entries)
        NetRoute(id: key, lineId: line(key), role: 'main', fromNode: value.first.$2, toNode: value.last.$3, closed: rings.contains(key)),
    ],
    edges: [for (final MapEntry(:key, :value) in edges.entries) NetEdge(id: key, n: ids[key]!, from: value.$2, to: value.$3, meters: value.$4)],
    routeEdges: [
      for (final MapEntry(:key, :value) in routes.entries)
        for (final (i, hop) in value.indexed) NetRouteEdge(routeId: key, seq: i + 1, edgeId: hop.$1),
    ],
    stops: [
      for (final MapEntry(:key, :value) in routes.entries)
        for (final (i, node) in [value.first.$2, for (final hop in value) hop.$3].indexed)
          NetStop(routeId: key, seq: i + 1, node: node, kmCum: null, isStop: true, period: served[(key, node)] ?? _always),
    ],
    attrs: [
      for (final item in hops)
        NetAttr(edgeId: item.hop.$1, lineId: line(item.route), operatorId: 'o_${item.route}', lineageId: 'lg-${item.route}', carryoverGroup: 'c-${item.route}', period: lives[item.hop.$1] ?? _always),
    ],
    lives: [for (final id in edges.keys) NetLife(edgeId: id, suspended: false, period: lives[id] ?? _always)],
    // 0 km 칸은 분모 단위가 없다
    units: [
      for (final item in hops)
        if (item.hop.$4 > 0)
          NetUnit(n: ids[item.hop.$1]!, key: 'lg-${item.route}:${item.hop.$1}', carryover: true, edgeId: item.hop.$1, meters: item.hop.$4, normal: true, period: lives[item.hop.$1] ?? _always),
    ],
    publicNodes: {for (final hop in edges.values) ...[hop.$2, hop.$3]},
    nodeGroups: groups,
    services: services,
    nodeAliases: aliases,
    trains: trains,
    kmPeriods: kmPeriods,
    oneWays: oneWays,
    stopDirections: directions,
  ));
}

Ride _ride(String route, String from, String to, {String? date, String? direction, bool fromAlighted = true, bool toAlighted = true}) => Ride.draft(
      legs: [
        RideLeg(
          seq: 0,
          lineId: LineId('l_$route'),
          routeId: RouteId(route),
          fromNode: NodeId(from),
          toNode: NodeId(to),
          direction: direction,
          lineLabel: '',
          fromLabel: '',
          toLabel: '',
        ),
      ],
      dateInput: date,
    ).edited(dateInput: date, times: null, trainName: null, carNo: null, note: null, fromAlighted: fromAlighted, toAlighted: toAlighted);

void main() {
  group('같은 역에 두 번 서는 고리 계통', () {
    // 출발역 a에서 b를 지나 c, d를 돌고 다시 b를 거쳐 a로 온다 (伊予鉄 1号線의 南堀端). b는 자리가 둘이다
    const service = NetService(id: 's', closed: true, editions: [
      NetServiceEdition(
        parts: [
          NetServicePart(routeId: 'r1', from: 'a', to: 'b'),
          NetServicePart(routeId: 'r2', from: 'b', to: 'b'),
          NetServicePart(routeId: 'r1', from: 'b', to: 'a'),
        ],
        stops: null,
        period: _always,
      ),
    ]);
    final network = _network(
      const {
        'r1': [('ab', 'a', 'b', 500)],
        'r2': [('bc', 'b', 'c', 1000), ('cd', 'c', 'd', 1000), ('db', 'd', 'b', 1000)],
      },
      rings: const {'r2'},
      services: const [service],
    );
    final splitter = ServiceSplitter(network);
    final stops = splitter.stops(service, null);
    List<String> way(int from, int to, {bool up = true}) =>
        [for (final stop in splitter.path(service, stops, stops[from], stops[to], up: up)) stop.node];

    test('목록에 같은 역이 두 번 나오고 고리로 본다', () {
      expect([for (final stop in stops) stop.node], ['a', 'b', 'c', 'd', 'b', 'a']);
      expect(splitter.loops(service, stops), isTrue);
    });

    test('고른 자리에서 떠나고 고른 자리에서 내린다', () {
      expect(way(3, 4), ['d', 'b'], reason: '뒤의 b까지 한 칸이다. 앞의 b로 보면 고리를 더 돈다');
      expect(way(1, 2), ['b', 'c']);
      expect(way(4, 5), ['b', 'a'], reason: '뒤의 b에서 a까지 한 칸이다');
      expect(way(1, 4), ['b', 'c', 'd', 'b']);
      expect(way(4, 3, up: false), ['b', 'd']);
    });

    test('끝 역은 첫 역과 같은 자리이고, 가운데 되풀이된 역은 저마다 다른 자리다', () {
      expect(ServiceSplitter.placeOf(stops, stops.last), 0);
      expect(ServiceSplitter.samePlace(stops, stops.first, stops.last), isTrue);
      expect(ServiceSplitter.samePlace(stops, stops[1], stops[4]), isFalse);
      expect(way(0, 5), ['a', 'b', 'c', 'd', 'b', 'a']);
    });
  });

  group('끝 역이 두 노드로 나뉜 고리 계통', () {
    // a에서 b, c를 지나 같은 역의 다른 노드 a2로 돌아온다
    const service = NetService(id: 's', closed: true, editions: [
      NetServiceEdition(
        parts: [NetServicePart(routeId: 'r1', from: 'a', to: 'b'), NetServicePart(routeId: 'r2', from: 'b', to: 'a2')],
        stops: null,
        period: _always,
      ),
    ]);
    final network = _network(
      const {
        'r1': [('ab', 'a', 'b', 500)],
        'r2': [('bc', 'b', 'c', 700), ('ca', 'c', 'a2', 900)],
      },
      groups: const {'a': 'g', 'a2': 'g'},
      services: const [service],
    );
    final splitter = ServiceSplitter(network);
    final stops = splitter.stops(service, null);
    List<String> way(int from, int to, {bool up = true}) =>
        [for (final stop in splitter.path(service, stops, stops[from], stops[to], up: up)) stop.node];
    List<(String, String, String)> legs(int from, int to, {bool up = true}) => [
          for (final leg in splitter.legs(service, stops, stops[from], stops[to], date: null, up: up, lineName: (id) => id, nodeName: (id) => id)!)
            (leg.routeId.value, leg.fromNode.value, leg.toNode.value),
        ];

    test('두 끝은 한 자리이고 한 바퀴는 세 칸이다', () {
      expect(splitter.loops(service, stops), isTrue);
      expect(ServiceSplitter.placeOf(stops, stops.last), 0);
      expect(ServiceSplitter.samePlace(stops, stops.first, stops.last), isTrue);
      expect(way(0, 0), ['a', 'b', 'c', 'a']);
      expect(way(2, 1), ['c', 'a', 'b'], reason: '고리를 넘어가며 같은 역을 두 번 세지 않는다');
      expect(way(1, 2, up: false), ['b', 'a', 'c']);
    });

    test('고리를 넘어가는 구간은 부분마다 제 노드로 탄다', () {
      expect(legs(0, 0), [('r1', 'a', 'b'), ('r2', 'b', 'a2')]);
      expect(legs(2, 1), [('r2', 'c', 'a2'), ('r1', 'a', 'b')]);
      expect(legs(1, 2, up: false), [('r1', 'b', 'a'), ('r2', 'a2', 'c')]);
    });
  });

  group('선로 연결로 곧장 넘어가는 계통', () {
    // r1의 b와 r2의 c는 다른 역이고 선로만 이어진다. 그 사이는 어느 노선의 구간도 아니다 (伊予鉄 6号線)
    const service = NetService(id: 's', closed: false, editions: [
      NetServiceEdition(
        parts: [NetServicePart(routeId: 'r1', from: 'a', to: 'b'), NetServicePart(routeId: 'r2', from: 'c', to: 'd')],
        stops: {'a', 'c', 'd'},
        period: _always,
      ),
    ]);
    final network = _network(
      const {
        'r1': [('ab', 'a', 'b', 500)],
        'r2': [('cd', 'c', 'd', 700)],
      },
      services: const [service],
    );
    final splitter = ServiceSplitter(network);
    final stops = splitter.stops(service, null);
    ({bool from, bool to}) ends(int from, int to) => splitter.endsRidden(service, stops, stops[from], stops[to], date: null);

    test('넘어간 칸의 바깥쪽을 고른 끝만 타거나 내린 역이 아니다', () {
      expect([for (final stop in stops) stop.node], ['a', 'b', 'c', 'd']);
      expect(ends(0, 2), (from: true, to: false), reason: '구간은 a–b에서 끝나고 b에는 서지 않는다');
      expect(ends(2, 0), (from: false, to: true));
      expect(ends(0, 3), (from: true, to: true));
      expect(ends(2, 3), (from: true, to: true));
    });
  });

  group('올가미의 줄기역', () {
    final network = _network(
      const {
        'r': [('ab', 'a', 'b', 1000), ('bc', 'b', 'c', 1000), ('cd', 'c', 'd', 1000), ('db', 'd', 'b', 1000)],
      },
      rings: const {'r'},
    );
    final resolver = RouteResolver(network);

    test('고리 밖 줄기역에서는 한 바퀴를 돌 수 없다', () {
      final lap = resolver.lap('r', 'a', date: DateSpan.parse(_today));
      expect(lap.status, ResolveStatus.invalid);
      expect(lap.edges, isEmpty);
    });

    test('고리의 역에서는 고리만 한 바퀴다', () {
      for (final start in ['b', 'c', 'd']) {
        final lap = resolver.lap('r', start, date: DateSpan.parse(_today));
        expect(lap.status, ResolveStatus.ok, reason: start);
        expect(lap.edges.toSet(), {'bc', 'cd', 'db'}, reason: start);
      }
    });
  });

  group('나뉜 역으로 저장된 기록', () {
    // 역 x가 두 시설로 나뉘었다: 계통 r의 역은 x1(1990년까지), 다른 계통의 역은 x다
    final network = _network(
      const {
        'r': [('1', 'x1', 'y', 1000)],
        'q': [('2', 'x', 'z', 1000)],
      },
      aliases: const [NetNodeAlias(routeId: 'r', oldNode: 'x', newNode: 'x1', period: _until1990)],
    );
    final interpreter = RideInterpreter(network);

    test('그 계통의 시설로 읽는다. 거꾸로 타도, 날짜를 몰라도 같다', () {
      for (final date in const [null, '1970-05-01']) {
        for (final (from, to) in const [('x', 'y'), ('y', 'x')]) {
          final derived = interpreter.ride(_ride('r', from, to, date: date));
          expect((derived.status, derived.km10), (ResolveStatus.ok, 10), reason: '$date $from');
          expect({for (final node in derived.nodes) node.node}, {'x1', 'y'}, reason: '$date $from');
          expect(derived.date, date);
        }
      }
    });

    test('새로 고르는 화면은 옛 노드를 받지 않고, 저장된 구간은 고치지 않는다', () {
      expect(RouteResolver(network).record('r', 'x', 'y').reason, ExpandReason.noPathEver);
      final ride = _ride('r', 'x', 'y');
      interpreter.ride(ride);
      expect(ride.legs.single.fromNode.value, 'x');
    });

    test('대응이 없는 역은 읽지 않는다', () {
      expect(interpreter.ride(_ride('r', 'z', 'y')).status, isNot(ResolveStatus.ok));
    });
  });

  test('같은 역 묶음의 다른 노드로 적힌 기록은 그 계통이 지나는 노드로 읽는다', () {
    final network = _network(
      const {
        'r': [('1', 's1', 'y', 1000)],
        'q': [('2', 's2', 'z', 1000)],
      },
      groups: const {'s1': 'g', 's2': 'g'},
    );
    final derived = RideInterpreter(network).ride(_ride('r', 's2', 'y', date: '2010-05-01'));
    expect((derived.status, derived.km10), (ResolveStatus.ok, 10));
  });

  group('그날 탈 수 없는 방향', () {
    // b→c는 2000년부터 한 방향, 정차 방향이 정해진 역은 2000년부터 한쪽 열차만 선다
    final network = _network(
      const {
        'r': [('ab', 'a', 'b', 1000), ('bc', 'b', 'c', 1000)],
        't': [('de', 'd', 'e', 1000)],
      },
      oneWays: const [NetOneWay(routeId: 'r', edgeId: 'bc', from: 'b', to: 'c', period: _from2000)],
      directions: const [NetStopDirection(routeId: 't', node: 'd', direction: seqUp, label: 'down', period: _from2000)],
    );
    final interpreter = RideInterpreter(network);

    test('한 방향 칸을 거스르면 탈 수 없다', () {
      expect(interpreter.unridable(_ride('r', 'c', 'b', date: '2010-05-01')), isTrue);
      expect(interpreter.unridable(_ride('r', 'b', 'c', date: '2010-05-01')), isFalse);
      expect(interpreter.unridable(_ride('r', 'c', 'b', date: '1980-05-01')), isFalse, reason: '정해지기 전');
    });

    test('그 방향 열차가 서지 않는 역이면 탈 수 없다', () {
      expect(interpreter.unridable(_ride('t', 'e', 'd', date: '2010-05-01', direction: seqDown)), isTrue);
      expect(interpreter.unridable(_ride('t', 'd', 'e', date: '2010-05-01', direction: seqUp)), isFalse);
      expect(interpreter.unridable(_ride('t', 'e', 'd', date: '1980-05-01', direction: seqDown)), isFalse);
    });
  });

  test('그날 서지 않은 끝 역만 닫힌 것으로 알린다', () {
    // c는 2000년에 연 역이다. 선로는 전부터 있었다
    final network = _network(
      const {
        'r': [('ab', 'a', 'b', 1000), ('bc', 'b', 'c', 1000)],
      },
      served: const {('r', 'c'): _from2000},
    );
    final interpreter = RideInterpreter(network);
    expect(interpreter.endsOpen(_ride('r', 'a', 'c', date: '1980-05-01', toAlighted: false)), (from: true, to: false));
    expect(interpreter.endsOpen(_ride('r', 'c', 'a', date: '1980-05-01')), (from: false, to: true), reason: '이미 켠 스위치여도 알린다');
    expect(interpreter.endsOpen(_ride('r', 'a', 'c', date: '2010-05-01')), (from: true, to: true));
    expect(interpreter.endsOpen(_ride('r', 'a', 'c')), (from: true, to: true), reason: '날짜를 모르면 알리지 않는다');
  });

  group('나뉜 역의 두 자리를 잇는 0 km 칸', () {
    // a – b1 –(0 km)– b2 – c
    final network = _network(
      const {
        'r': [('1', 'a', 'b1', 1000), ('0', 'b1', 'b2', 0), ('2', 'b2', 'c', 1000)],
      },
    );
    List<bool> ridden(Map<int, String?> hits) =>
        [for (final section in lineDiagram(network, 'l_r', hits: hits, today: _today).routes.single.sections) section.ridden];

    test('옆 구간을 탔으면 안 탄 칸으로 남지 않는다', () {
      expect(ridden(const {1: null, 3: null}), [true, true, true]);
      expect(ridden(const {1: null}), [true, true, false]);
      expect(ridden(const {3: null}), [false, true, true]);
      expect(ridden(const {}), [false, false, false]);
    });

    test('폐선 모음에서는 앞뒤를 탄 자리만 잇고, 끝에 붙거나 홀로 서지 않는다', () {
      final gone = _network(
        const {
          'r': [('1', 'a', 'b1', 1000), ('0', 'b1', 'b2', 0), ('2', 'b2', 'c', 1000)],
        },
        lives: const {'1': _until1990, '0': _until1990, '2': _until1990},
      );
      List<String> rides(Map<int, String?> hits) =>
          [for (final ride in closedRides(gone, lines: const ['l_r'], hits: hits, today: _today)) '${ride.from}-${ride.to} ${ride.meters}'];
      expect(rides(const {1: null, 3: null}), ['a-c 2000']);
      expect(rides(const {1: null}), ['a-b1 1000']);
      expect(rides(const {3: null}), ['b2-c 1000']);
    });

    test('진행률·남은 구간에 들지 않고 고칠 수 없으며, 단독 보기도 탄 칸으로 칠한다', () {
      const hits = {1: null, 3: null};
      final diagram = lineDiagram(network, 'l_r', hits: hits, today: _today);
      final route = diagram.routes.single;
      expect((route.current.complete, route.current.denUnits), (true, 2));
      expect(route.sections[1].editable, isFalse);
      expect(remainingSections(diagram), isEmpty);
      expect(soloLine(network, diagram, hits: hits).ridden, {1, 2, 3});
      expect([for (final left in remainingSections(lineDiagram(network, 'l_r', hits: const {1: null}, today: _today))) '${left.from}-${left.to}'], ['b2-c']);
    });
  });

  group('열차로 기록의 역 목록', () {
    // 2000년에 ab의 거리가 1.0에서 1.4로 바뀌었다. 열차는 c에서 방향을 바꿔 b로 돌아와 d로 간다
    const parts = [
      NetServicePart(routeId: 'r', from: 'a', to: 'c'),
      NetServicePart(routeId: 'r', from: 'c', to: 'b'),
      NetServicePart(routeId: 'q', from: 'b', to: 'd'),
    ];
    const train = NetNamedTrain(id: 'nt', kind: 'ltd_exp', cadence: 'daily', period: _always, editions: [
      NetTrainEdition(period: _always, startKnown: true, stopsKnown: true, paths: [
        NetTrainPath(index: 0, isDefault: true, parts: parts, stops: [
          NetTrainStop(part: 0, node: 'a', use: TrainStopUse.stop),
          NetTrainStop(part: 0, node: 'b', use: TrainStopUse.stop),
          NetTrainStop(part: 0, node: 'c', use: TrainStopUse.stop),
          NetTrainStop(part: 1, node: 'b', use: TrainStopUse.stop),
          NetTrainStop(part: 2, node: 'd', use: TrainStopUse.stop),
        ]),
      ]),
    ]);
    final network = _network(
      const {
        'r': [('ab', 'a', 'b', 1400), ('bc', 'b', 'c', 2000)],
        'q': [('bd', 'b', 'd', 3000)],
      },
      trains: const [train],
      kmPeriods: const [NetKmPeriod(edgeId: 'ab', meters: 1000, period: NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: '2000-01-01', toHi: '2000-01-01'))],
    );
    final trains = NamedTrains.of(network);
    TrainBranch branch(String? date) =>
        trainBranches(trains, train.editions.single, date: date == null ? null : DateSpan.parse(date)).single;

    test('줄의 거리는 고른 날의 거리다', () {
      expect([for (final row in branch('2010-05-01').rows) row.meters], [0, 1400, 3400, 5400, 8400]);
      expect([for (final row in branch('1980-05-01').rows) row.meters], [0, 1000, 3000, 5000, 8000]);
      expect(branch(null).rows.last.meters, 8400, reason: '날짜를 모르면 지금 거리다');
    });

    test('두 번 서는 역의 줄은 모두 준다', () {
      final shown = branch('2010-05-01');
      expect(shown.rowsAt('b'), [1, 3]);
      expect(shown.rowOf('b'), 1);
      expect(shown.rowsAt('없는 역'), isEmpty);
    });
  });

  group('없어진 노선의 배지', () {
    // 노선 r은 1990년에 폐지됐고 q는 다닌다
    final network = _network(
      const {
        'r': [('1', 'a', 'b', 1000)],
        'q': [('2', 'b', 'c', 1000)],
      },
      lives: const {'1': _until1990},
    );
    const earned = {'line:l_r', 'operator:o_r', 'line:l_q', 'line:l_unknown'};
    Set<String> held(Map<int, String?> hits) {
      final table = scoreTable(network, hits: hits, basis: const BasisCurrent(), carryover: true, today: _today);
      return heldBadges(
        earned,
        lines: table.byLine,
        operators: table.byOperator,
        prefs: const {},
        rode: riddenBadges(network, hits: hits, carryover: true),
      );
    }

    test('탄 기록이 있으면 남고 다 지우면 사라진다', () {
      expect(held(const {1: null, 2: null}), {'line:l_r', 'operator:o_r', 'line:l_q', 'operator:o_q', 'line:l_unknown'});
      expect(held(const {2: null}), {'line:l_q', 'operator:o_q', 'line:l_unknown'}, reason: '이 판에 없는 노선은 판정할 수 없어 남긴다');
    });

    test('구간이 모두 폐지된 노선만 폐선이다', () {
      expect(lineAbolished(network, 'l_r', today: _today), isTrue);
      expect(lineAbolished(network, 'l_r', today: '1985-01-01'), isFalse, reason: '폐지되기 전');
      expect(lineAbolished(network, 'l_q', today: _today), isFalse);
      expect(lineAbolished(network, 'l_unknown', today: _today), isFalse);
    });
  });

  group('변경 소식', () {
    // 노선 r은 a–b가 다니고, 나뉜 역의 두 자리 b–b2(0 km)를 잇던 칸이 1990년에 끝났다. b2에는 1990년까지 섰다
    final network = _network(
      const {
        'r': [('1', 'a', 'b', 1000), ('2', 'b', 'b2', 0)],
        'q': [('3', 'x', 'y', 0), ('4', 'y', 'z', 500)],
      },
      groups: const {'b': 'b', 'b2': 'b'},
      lives: const {'2': _until1990, '3': _until1990, '4': _until1990},
      served: const {('r', 'b2'): _until1990},
    );
    final news = networkNews(network, _today);

    test('거리가 0인 칸은 노선의 개업·폐지가 아니다', () {
      expect(news.where((item) => item.node == null && item.lineId == 'l_r' && item.kind == NewsKind.lineClosed), isEmpty);
      expect(news.where((item) => item.node == null).every((item) => item.meters > 0), isTrue);
      // 같은 날 끝난 선로가 있으면 그 거리만 센다
      expect(news.singleWhere((item) => item.lineId == 'l_q' && item.kind == NewsKind.lineClosed).meters, 500);
    });

    test('그날 없어진 역은 노선 소식에 묻히지 않고 역의 소식으로 남는다', () {
      expect(news.where((item) => item.kind == NewsKind.stationClosed).map((item) => (item.node, item.date)), [('b2', '1990-01-01')]);
    });
  });
}
