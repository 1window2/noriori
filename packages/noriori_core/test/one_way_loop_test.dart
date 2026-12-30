import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

// 적힌 차례로만 다니는 운행 계통(service_edition.direction = forward)과 고리의 먼 쪽 후보 (DESIGN §6.1, §2.8 G).

const _always = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);
const _today = '2026-12-21';
final _day = DateSpan.parse(_today);

typedef _Line = (String route, List<String> nodes, List<int> meters);

Network _net(List<_Line> lines, List<NetService> services, {String type = 'tram'}) {
  final edges = <NetEdge>[];
  final routeEdges = <NetRouteEdge>[];
  final stops = <NetStop>[];
  final attrs = <NetAttr>[];
  for (final (route, nodes, meters) in lines) {
    for (final (seq, node) in nodes.indexed) {
      stops.add(NetStop(routeId: route, seq: seq, node: node, kmCum: null, isStop: true, period: _always));
      if (seq + 1 == nodes.length) continue;
      final id = '${route}_$seq';
      edges.add(NetEdge(id: id, n: edges.length + 1, from: node, to: nodes[seq + 1], meters: meters[seq]));
      routeEdges.add(NetRouteEdge(routeId: route, seq: seq, edgeId: id));
      attrs.add(NetAttr(edgeId: id, lineId: 'l_$route', operatorId: 'o', lineageId: 'lg_$route', carryoverGroup: 'c', period: _always));
    }
  }
  return Network(NetworkData(
    routes: [
      for (final (route, nodes, _) in lines) NetRoute(id: route, lineId: 'l_$route', role: 'main', fromNode: nodes.first, toNode: nodes.last, closed: false),
    ],
    edges: edges,
    routeEdges: routeEdges,
    stops: stops,
    attrs: attrs,
    lives: [for (final edge in edges) NetLife(edgeId: edge.id, suspended: false, period: _always)],
    units: const [],
    publicNodes: {for (final (_, nodes, _) in lines) ...nodes},
    nodeGroups: const {},
    services: services,
    lineTypes: {for (final (route, _, _) in lines) 'l_$route': type},
  ));
}

NetService _service(String id, List<(String, String, String)> parts, {bool closed = false, bool forward = false}) => NetService(
      id: id,
      closed: closed,
      editions: [
        NetServiceEdition(
          period: _always,
          parts: [for (final (route, from, to) in parts) NetServicePart(routeId: route, from: from, to: to)],
          direction: forward ? 'forward' : 'both',
        ),
      ],
    );

// 伊予鉄道 松山市内線의 꼴. 거리는 실제 영업 거리다. shi(松山市駅)는 고리 밖 줄기의 끝이고 두 계통은 거기 들렀다가 돈다
const _hanazono = ('hanazono', ['shi', 'minami'], [400]);
const _jonan = ('jonan', ['dogo', 'kami', 'okaido', 'kencho', 'minami', 'nishi'], [1200, 1000, 400, 600, 300]);
const _ote = ('ote', ['komachi', 'miyata', 'jr', 'nishi'], [400, 400, 600]);
const _johoku = ('johoku', ['komachi', 'kiya', 'heiwa', 'kami'], [1100, 1600, 100]);
const _lines = <_Line>[_hanazono, _jonan, _ote, _johoku];

const _one = [
  ('hanazono', 'shi', 'minami'),
  ('jonan', 'minami', 'nishi'),
  ('ote', 'nishi', 'komachi'),
  ('johoku', 'komachi', 'kami'),
  ('jonan', 'kami', 'minami'),
  ('hanazono', 'minami', 'shi'),
];
final _line1 = _service('line1', _one, closed: true, forward: true);
final _line2 = _service('line2', [for (final (route, from, to) in _one.reversed) (route, to, from)], closed: true, forward: true);
final _line5 = _service('line5', const [('ote', 'jr', 'nishi'), ('jonan', 'nishi', 'dogo')]);

List<BoundaryCall> _calls(Network network, Journey journey) => [
      for (var i = 0; i + 1 < journey.legs.length; i++)
        judgeBoundary(network, journey.legs[i], journey.legs[i + 1],
            linksA: const [], linksB: const [], day: journey.day, dated: journey.dated, seam: journey.seamAt(i), via: journey.viaAt(i)),
    ];

/// 구간마다 저절로 붙은 계통.
Set<String?> _names(Network network, Journey journey) => {for (final mark in legMarks(network, journey, _calls(network, journey))) mark.serviceId};

void main() {
  JourneyChoices choices(Network network, String from, String to, {List<String> via = const []}) =>
      planJourneyChoices(network, from, to, date: _day, today: _today, via: via);
  List<int> meters(JourneyChoices found) => [for (final choice in found.all) choice.journey.meters];

  group('두 방향이 저마다 한 계통인 고리 (伊予鉄 1号線·2号線의 꼴)', () {
    final both = _net(_lines, [_line1, _line2]);
    final network = _net(_lines, [_line1, _line2, _line5]);

    test('짧은 쪽은 그 방향의 계통이고, 1.5배를 넘게 먼 쪽은 목록에 없다', () {
      for (final (from, to, service) in const [('jr', 'shi', 'line2'), ('shi', 'jr', 'line1')]) {
        final found = choices(network, from, to);
        expect(meters(found), [1300], reason: '$from→$to');
        expect(_names(network, found.preferred!), {service}, reason: '$from→$to');
      }
    });

    test('먼 쪽의 역을 경유로 고르면 먼 쪽 계통이 돌아온다', () {
      for (final (from, to, service) in const [('jr', 'shi', 'line1'), ('shi', 'jr', 'line2')]) {
        final far = choices(network, from, to, via: const ['kami']).preferred!;
        expect(far.meters, 6000, reason: '$from→$to');
        expect(_names(network, far), {service}, reason: '$from→$to');
      }
    });

    test('大街道 경유: 가까운 길로 되돌아오는 것과 고리를 도는 것이 모두 후보다', () {
      final found = choices(network, 'jr', 'shi', via: const ['okaido']);
      expect(meters(found), containsAll([3300, 6000]));
      expect(_names(network, found.all.firstWhere((choice) => choice.journey.meters == 6000).journey), {'line1'});
    });

    test('松山市駅에 들르지 않는 1.9 km 직행은 고리 계통이 아니고, 들르는 2.7 km가 그 계통이다', () {
      final direct = choices(both, 'jr', 'okaido').preferred!;
      expect(direct.meters, 1900);
      expect(_names(both, direct), {null});
      expect(legMarks(both, direct, _calls(both, direct)).last.options, isEmpty, reason: '西堀端에서 곧장 大街道로 가는 고리 열차는 없다');
      expect(defaultAlightedFlags(both, direct, _calls(both, direct)), [true]);
      expect(_names(network, choices(network, 'jr', 'okaido').preferred!), {'line5'});
      final around = choices(network, 'jr', 'okaido', via: const ['shi']).preferred!;
      expect(around.meters, 2700);
      expect(_names(network, around), {'line2'});
    });

    test('들르는 줄기를 건너뛴 먼 길도 도는 쪽으로 견준다', () {
      expect(meters(choices(network, 'okaido', 'heiwa')), [1100]);
    });

    test('두 방향이 1.5배 안이면 함께 나오고 「갈림 역」이 붙는다', () {
      final found = choices(network, 'komachi', 'okaido');
      expect(meters(found), [2700, 3800]);
      final [near, far] = [for (final choice in found.all) found.viaLabels[choice.journey.pathKey]];
      expect(near, anyOf('jr', 'nishi', 'minami', 'kencho'));
      expect(far, anyOf('kiya', 'heiwa', 'kami'));
    });

    test('왕복이면 돌아오는 길은 반대 방향 계통이다', () {
      final out = choices(network, 'shi', 'jr').preferred!;
      for (final (service, back) in const [('line1', 'line2')]) {
        final way = planWayBack(network, out, date: _today, alight: const [false, false], services: [service, service, service]);
        expect(way.exact, isTrue);
        expect(way.services, [back, back, back]);
      }
      expect(returningService(network, 'line2', _day), 'line1');
      expect(returningService(network, 'line5', _day), 'line5', reason: '두 방향으로 다니는 계통은 그대로다');
      expect(returningService(_net(_lines, [_line1]), 'line1', _day), isNull);
    });

    test('계통 화면은 적힌 쪽으로만 돈다', () {
      final splitter = ServiceSplitter(network);
      for (final (service, km) in [(_line1, 6000), (_line2, 1300)]) {
        final stops = splitter.stops(service, _day);
        expect(splitter.turns(service, stops, _day), [true]);
        ServiceStop at(String node) => stops.lastWhere((stop) => stop.node == node);
        for (final up in const [true, false]) {
          final legs = splitter.legs(service, stops, at('jr'), at('shi'), date: _day, up: up, lineName: (id) => id, nodeName: (id) => id)!;
          final derived = RideInterpreter(network).ride(Ride.draft(legs: legs, dateInput: _today));
          expect(derived.km10! * 100, km, reason: '${service.id} $up');
        }
      }
    });
  });

  group('두 방향으로 다니는 고리 (山手線의 꼴)', () {
    // 두 계통이 a·z에서 맞닿는다. 위쪽 10 km, 아래쪽은 [far]
    Network ring(int far, {List<_Line> more = const []}) => _net([
          ('up', ['a', 'm', 'z'], [5000, 5000]),
          ('down', ['a', 'w', 'z'], [far ~/ 2, far - far ~/ 2]),
          ...more,
        ], [
          _service('loop', const [('up', 'a', 'z'), ('down', 'z', 'a')], closed: true),
        ]);

    test('두 방향을 모두 고를 수 있다', () {
      final network = ring(12000);
      final splitter = ServiceSplitter(network);
      final service = network.data.services.single;
      expect(splitter.turns(service, splitter.stops(service, _day), _day), [true, false]);
      expect(returningService(network, 'loop', _day), 'loop');
    });

    test('1.5배까지는 남고, 1 m라도 넘으면 빠진다. 경유가 있으면 보지 않는다', () {
      expect(meters(choices(ring(15000), 'a', 'z')), [10000, 15000]);
      expect(meters(choices(ring(15001), 'a', 'z')), [10000]);
      expect(meters(choices(ring(15001), 'a', 'z', via: const ['w'])), contains(15001));
      expect(meters(choices(ring(15001), 'z', 'a')), [10000], reason: '반대로 가도 같다');
    });

    test('다른 후보가 많아도 1.5배 안의 반대쪽에는 자리 하나가 있다', () {
      final network = ring(14900, more: [
        for (var k = 0; k < 6; k++) ('p$k', ['a', 'q$k', 'z'], [5100 + k * 10, 5100]),
      ]);
      final found = choices(network, 'a', 'z');
      expect(found.all, hasLength(choiceLimit));
      expect(meters(found), containsAll([10000, 14900]));
      final far = found.all.firstWhere((choice) => choice.journey.meters == 14900).journey;
      expect(found.viaLabels[far.pathKey], 'w');
      expect(found.viaLabels[found.preferred!.pathKey], 'm');
    });
  });

  group('고리가 아닌, 적힌 차례로만 다니는 계통 (1969년 富山 5·6系統의 꼴)', () {
    const lines = <_Line>[
      ('r1', ['a', 'b', 'c'], [1000, 1000]),
      ('r2', ['c', 'd', 'e'], [1000, 1000]),
    ];
    final five = _service('five', const [('r1', 'a', 'c'), ('r2', 'c', 'e')], forward: true);
    final six = _service('six', const [('r2', 'e', 'c'), ('r1', 'c', 'a')], forward: true);

    test('거꾸로는 길이 없다', () {
      final network = _net(lines, [five]);
      final splitter = ServiceSplitter(network);
      final stops = splitter.stops(five, _day);
      ServiceStop at(String node) => stops.firstWhere((stop) => stop.node == node);
      List<RideLeg>? legs(String from, String to) =>
          splitter.legs(five, stops, at(from), at(to), date: _day, lineName: (id) => id, nodeName: (id) => id);
      expect(legs('b', 'd'), hasLength(2));
      expect(legs('d', 'b'), isNull);
      expect(splitter.path(five, stops, at('d'), at('b'), date: _day), isEmpty);
      expect(splitter.endsRidden(five, stops, at('d'), at('b'), date: _day), (from: true, to: true));
    });

    test('이음도 적힌 차례만이다: 반대로 가면 환승이고, 반대 계통이 있으면 그 계통이다', () {
      final alone = _net(lines, [five]);
      final paired = _net(lines, [five, six]);
      Journey go(Network network, String from, String to) => choices(network, from, to).preferred!;
      expect(rankingTransfers(alone, go(alone, 'a', 'e')), 0);
      expect(rankingTransfers(alone, go(alone, 'e', 'a')), 1);
      expect(_calls(alone, go(alone, 'a', 'e')).single.byService, Sure.yes);
      expect(_calls(alone, go(alone, 'e', 'a')).single.byService, Sure.no);
      expect(_names(paired, go(paired, 'a', 'e')), {'five'});
      expect(_names(paired, go(paired, 'e', 'a')), {'six'});
      expect((returningService(paired, 'five', _day), returningService(alone, 'five', _day)), ('six', null));
    });

    test('나갔다가 같은 선로로 돌아오는 판은 어느 자리에서 타도 달리는 차례로 간다', () {
      // a→b→c까지 갔다가 되돌아온다. 돌아오는 b에서 c로 가려면 나가는 b의 자리에서 탄다
      final shuttle = _service('shuttle', const [('r1', 'a', 'c'), ('r1', 'c', 'a')], forward: true);
      final splitter = ServiceSplitter(_net(lines, [shuttle]));
      final stops = splitter.stops(shuttle, _day);
      final path = splitter.path(shuttle, stops, stops.lastWhere((stop) => stop.node == 'b'), stops.firstWhere((stop) => stop.node == 'c'), date: _day);
      expect([for (final stop in path) stop.node].last, 'c');
      expect(path.last.index, greaterThan(path[path.length - 2].index));
    });
  });
}
