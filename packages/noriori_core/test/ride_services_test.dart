import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

/// 기록이 어느 운행 계통으로 탄 것인가 (DESIGN §6.1 이름 규칙).
void main() {
  const always = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);

  // 大宮(o)→東京(t) 東北(lt), 東京→横浜(y) 東海道(lk). 京浜東北(kt)이 두 노선을 이어 달리고 上野東京(ut)은 넓은 계통이다.
  // 東北의 上野(u)→東京에는 山手(ym)도 있다. 横浜→桜木町(s)은 따로 노는 노선이다
  Network net() {
    const routes = [
      ('rt', 'lt', ['o', 'u', 't']),
      ('rk', 'lk', ['t', 'y']),
      ('rs', 'ls', ['y', 's']),
    ];
    var n = 0;
    final edges = [
      for (final (route, _, nodes) in routes)
        for (var k = 0; k + 1 < nodes.length; k++) NetEdge(id: '${route}_$k', n: ++n, from: nodes[k], to: nodes[k + 1], meters: 1000),
    ];
    NetService service(String id, List<(String, String, String)> parts) => NetService(id: id, closed: false, editions: [
          NetServiceEdition(parts: [for (final (route, from, to) in parts) NetServicePart(routeId: route, from: from, to: to)]),
        ]);
    return Network(NetworkData(
      routes: [
        for (final (route, line, nodes) in routes)
          NetRoute(id: route, lineId: line, role: 'main', fromNode: nodes.first, toNode: nodes.last, closed: false),
      ],
      edges: edges,
      routeEdges: [
        for (final (route, _, nodes) in routes)
          for (var k = 0; k + 1 < nodes.length; k++) NetRouteEdge(routeId: route, seq: k, edgeId: '${route}_$k'),
      ],
      stops: [
        for (final (route, _, nodes) in routes)
          for (final (seq, node) in nodes.indexed) NetStop(routeId: route, seq: seq, node: node, kmCum: null, isStop: true, period: always),
      ],
      attrs: [
        for (final (route, line, nodes) in routes)
          for (var k = 0; k + 1 < nodes.length; k++)
            NetAttr(edgeId: '${route}_$k', lineId: line, operatorId: 'x', lineageId: 'lg-$line', carryoverGroup: 'c', period: always),
      ],
      lives: [for (final edge in edges) NetLife(edgeId: edge.id, suspended: false, period: always)],
      units: const [],
      publicNodes: const {'o', 'u', 't', 'y', 's'},
      nodeGroups: const {},
      services: [
        service('kt', const [('rt', 'o', 't'), ('rk', 't', 'y')]),
        service('ut', const [('rt', 'o', 't'), ('rk', 't', 'y')]),
        service('ym', const [('rt', 'u', 't')]),
      ],
    ));
  }

  final marks = RouteMarks(services: const [RouteMark(owner: 'ut', wide: true)], lines: const []);

  RideLeg leg(String line, String route, String from, String to, {String? service}) => RideLeg(
        seq: 0,
        lineId: LineId(line),
        routeId: RouteId(route),
        fromNode: NodeId(from),
        toNode: NodeId(to),
        lineLabel: line,
        fromLabel: from,
        toLabel: to,
        shownServiceId: service,
      );

  Ride ride(String id, List<RideLeg> legs,
          {String? date = '2026-05-02', String? service, String? journey, int? seq, List<String> transfers = const [], bool from = true, bool to = true}) =>
      Ride(
        rideId: RideId(id),
        legs: legs,
        datasetVersion: '1',
        createdAt: 1,
        updatedAt: 1,
        deviceId: 'd',
        dateInput: date,
        serviceId: service == null ? null : ServiceId(service),
        journeyId: journey == null ? null : RideId(journey),
        journeySeq: seq,
        transferNodes: [for (final node in transfers) NodeId(node)],
        fromAlighted: from,
        toAlighted: to,
      );

  Map<RideId, Set<String>> of(List<Ride> rides, {Map<String, String> exact = const {}}) {
    final network = net();
    return {
      for (final group in rideGroups(rides)) ...rideServices(network, group, marks: marks, sameNamed: SameNames(exact: exact)),
    };
  }

  test('계통으로 적은 기록과 구간에 고른 계통', () {
    expect(of([
      ride('a', [leg('lt', 'rt', 'o', 't')], service: 'kt'),
      ride('b', [leg('lt', 'rt', 'u', 't', service: 'ym')]),
      // 그 뒤 판에서 없어진 계통도 고른 것은 고른 것이다
      ride('c', [leg('lt', 'rt', 'u', 't', service: 'gone')]),
    ]), {
      'a': {'kt'},
      'b': {'ym'},
      'c': {'gone'},
    });
  });

  test('선로가 겹칠 뿐이고 고르지 않은 기록은 들지 않는다', () {
    expect(of([ride('a', [leg('lt', 'rt', 'o', 't')]), ride('b', [leg('ls', 'rs', 'y', 's')])]), isEmpty);
  });

  test('이어 달린 두 노선을 한 계통만 덮으면 그 계통이다: 한 기록 안, 묶음, 날짜 모름', () {
    final first = leg('lt', 'rt', 'o', 't');
    final second = leg('lk', 'rk', 't', 'y');
    for (final date in ['2026-05-02', null]) {
      expect(of([ride('a', [first, second], date: date)]), {
        'a': {'kt'},
      });
      expect(
        of([
          // 묶음 차례는 받은 차례와 상관없다
          ride('c', [leg('ls', 'rs', 'y', 's')], date: date, journey: 'j', seq: 3),
          ride('b', [second], date: date, journey: 'j', seq: 2),
          ride('a', [first], date: date, journey: 'j', seq: 1),
        ]),
        {
          'a': {'kt'},
          'b': {'kt'},
        },
        reason: '$date',
      );
    }
    // 묶이지 않은 두 기록은 이어 보지 않는다
    expect(of([ride('a', [first]), ride('b', [second])]), isEmpty);
  });

  test('노선과 이름이 같은 계통은 스스로 붙지 않고, 이 판에 없는 선로가 든 묶음은 저장된 값만 본다', () {
    final legs = [leg('lt', 'rt', 'o', 't'), leg('lk', 'rk', 't', 'y')];
    expect(of([ride('a', legs)], exact: const {'kt': 'lt'}), isEmpty);
    expect(of([ride('a', [...legs, leg('lz', 'rz', 'y', 'z', service: 'kt')])]), {
      'a': {'kt'},
    });
    expect(of([ride('a', [...legs, leg('lz', 'rz', 'y', 'z')])]), isEmpty);
  });

  test('저장된 「내려서 환승함」: 기록 안은 환승한 역, 하위 사이는 어느 한쪽이라도 내렸으면 내린 것', () {
    final legs = [leg('lt', 'rt', 'o', 't'), leg('lk', 'rk', 't', 'y')];
    expect(storedAlights([ride('a', legs)]), [false]);
    expect(storedAlights([ride('a', legs, transfers: ['t'])]), [true]);
    Ride one(bool to) => ride('a', [legs.first], to: to);
    Ride two(bool from) => ride('b', [legs.last], from: from);
    expect(storedAlights([one(false), two(false)]), [false]);
    expect(storedAlights([one(true), two(false)]), [true]);
    expect(storedAlights([one(false), two(true)]), [true]);
    expect(storedAlights([one(false)]), isEmpty);
  });
}
