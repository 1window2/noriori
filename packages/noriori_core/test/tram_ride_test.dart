import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

// 노면전차의 길찾기: 두 역 사이를 정차 없이 넘어가는 운행 계통, 한 방향만 서는 정류장, 선로 구간마다 다른 속도 (DESIGN §6.1).

const _always = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);
const _today = '2026-12-29';
final _day = DateSpan.parse(_today);

typedef _Line = (String route, List<String> nodes);

/// 이웃 역 사이는 모두 300 m, 노선은 모두 노면전차다.
Network _network(
  List<_Line> lines, {
  List<NetService> services = const [],
  List<NetStopDirection> directions = const [],
  Map<String, String> edgeTypes = const {},
  Map<String, String> groups = const {},
}) {
  final edges = <NetEdge>[];
  final routeEdges = <NetRouteEdge>[];
  final stops = <NetStop>[];
  final attrs = <NetAttr>[];
  final lives = <NetLife>[];
  for (final (route, nodes) in lines) {
    for (final (seq, node) in nodes.indexed) {
      stops.add(NetStop(routeId: route, seq: seq, node: node, kmCum: null, isStop: true, period: _always));
      if (seq + 1 == nodes.length) continue;
      final id = '${route}_$seq';
      edges.add(NetEdge(id: id, n: edges.length + 1, from: node, to: nodes[seq + 1], meters: 300));
      routeEdges.add(NetRouteEdge(routeId: route, seq: seq, edgeId: id));
      attrs.add(NetAttr(edgeId: id, lineId: 'l_$route', operatorId: 'o', lineageId: 'lg_$route', carryoverGroup: 'c', period: _always));
      lives.add(NetLife(edgeId: id, suspended: false, period: _always));
    }
  }
  return Network(NetworkData(
    routes: [
      for (final (route, nodes) in lines)
        NetRoute(id: route, lineId: 'l_$route', role: 'main', fromNode: nodes.first, toNode: nodes.last, closed: false),
    ],
    edges: edges,
    routeEdges: routeEdges,
    stops: stops,
    attrs: attrs,
    lives: lives,
    units: const [],
    publicNodes: {for (final (_, nodes) in lines) ...nodes},
    nodeGroups: groups,
    services: services,
    stopDirections: directions,
    lineTypes: {for (final (route, _) in lines) 'l_$route': 'tram'},
    edgeTypes: edgeTypes,
  ));
}

NetService _service(String id, List<(String, String, String)> parts, {Set<String>? stops}) => NetService(
      id: id,
      closed: false,
      editions: [
        NetServiceEdition(parts: [for (final (route, from, to) in parts) NetServicePart(routeId: route, from: from, to: to)], stops: stops),
      ],
    );

Journey? _go(Network network, String from, String to) => switch (planJourney(network, from, to, date: _day, today: _today)) {
      final Journey journey => journey,
      JourneyMiss() => null,
    };

List<String> _legs(Journey? journey) => [for (final leg in journey?.legs ?? const <JourneyLeg>[]) '${leg.routeId}:${leg.from}>${leg.to}'];

void main() {
  group('옆 역으로 정차 없이 넘어가는 계통 (伊予鉄道 6号線의 꼴)', () {
    // 南 s–j는 花園線, 고리 e–j–w는 본선, n0–n1–n2는 本町線이다. 계통 six는 w에 서지 않고 n0으로 곧장 넘어가며 n0에도 서지 않는다
    const lines = [
      ('south', ['s', 'j']),
      ('ring', ['e', 'j', 'w']),
      ('north', ['n0', 'n1', 'n2']),
    ];
    final six = _service('six', const [('south', 's', 'j'), ('ring', 'j', 'w'), ('north', 'n0', 'n2')], stops: {'s', 'j', 'n1', 'n2'});
    final joined = _network(lines, services: [six]);

    test('그 계통이 서는 역끼리는 어느 쪽으로도 환승이 없다', () {
      for (final (from, to) in const [('s', 'n1'), ('s', 'n2'), ('j', 'n2'), ('n2', 's'), ('n1', 'j')]) {
        final journey = _go(joined, from, to);
        expect(journey, isNotNull, reason: '$from→$to');
        expect(rankingTransfers(joined, journey!), 0, reason: '$from→$to ${_legs(journey)}');
      }
      expect(_legs(_go(joined, 's', 'n2')).last, 'north:n0>n2');
    });

    test('계통이 없으면 두 노선은 이어지지 않는다', () {
      expect(_go(_network(lines), 's', 'n2'), isNull);
    });

    test('그 계통이 서지 않는 역에서는 그 열차를 타거나 내릴 수 없다', () {
      expect(_go(joined, 'w', 'n2') == null || rankingTransfers(joined, _go(joined, 'w', 'n2')!) > 0, isTrue);
    });

    test('계통 밖에서 온 손님은 계통에 드는 역에서 한 번 갈아탄다', () {
      for (final (from, to) in const [('e', 'n2'), ('n2', 'e')]) {
        final journey = _go(joined, from, to);
        expect(journey, isNotNull, reason: '$from→$to');
        expect(rankingTransfers(joined, journey!), 1, reason: '$from→$to ${_legs(journey)}');
      }
    });
  });

  group('한 방향만 서는 정류장', () {
    // c에는 순번이 커지는 방향의 열차만 선다
    final network = _network(
      const [('r', ['a', 'b', 'c', 'd', 'e'])],
      directions: const [NetStopDirection(routeId: 'r', node: 'c', direction: seqUp, period: _always)],
    );

    test('서는 방향은 그대로 탄다', () {
      expect(_legs(_go(network, 'a', 'c')), ['r:a>c']);
      expect(_legs(_go(network, 'c', 'e')), ['r:c>e']);
    });

    test('서지 않는 방향은 바로 다음 역에서 한 번만 되돌아온다: 멀리 돌지 않는다', () {
      expect(_legs(_go(network, 'e', 'c')), ['r:e>b', 'r:b>c']);
      expect(_legs(_go(network, 'c', 'a')), ['r:c>d', 'r:d>a']);
      for (final (from, to) in const [('e', 'c'), ('c', 'a')]) {
        final journey = _go(network, from, to)!;
        expect(rankingTransfers(network, journey), 1, reason: '$from→$to');
        expect([for (final split in journey.viaSplits) split.turned], [true]);
      }
    });
  });

  test('노선과 다른 종별로 적힌 선로 구간은 그 구간만 그 종별의 속도다 (福井鉄道 福武線의 꼴)', () {
    const lines = [('r', ['a', 'b', 'c'])];
    final tram = _network(lines);
    final mixed = _network(lines, edgeTypes: const {'r_0': 'rail'});
    double minutes(Network network, String from, String to) => estimatedMinutes(network, _go(network, from, to)!);
    expect(minutes(mixed, 'b', 'c'), closeTo(minutes(tram, 'b', 'c'), 0.001));
    expect(minutes(mixed, 'a', 'b'), lessThan(minutes(tram, 'a', 'b') / 2));
    expect(minutes(mixed, 'a', 'c'), closeTo(minutes(mixed, 'a', 'b') + minutes(mixed, 'b', 'c'), 0.001));
  });
}
