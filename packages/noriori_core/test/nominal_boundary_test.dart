import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

// 법적 노선이 서류로만 나뉘는 경계의 스위치 숨기기 (DESIGN §6.1 「명목상 경계」).

const _always = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);
const _past = NetPeriod.fromRow(fromLo: '1950-01-01', fromHi: '1950-01-01', toLo: '1960-01-01', toHi: '1960-01-01');
const _today = '2026-12-21';
final _day = DateSpan.parse(_today);

typedef _Part = (String route, String from, String to);

List<NetServicePart> _parts(List<_Part> parts) => [for (final (route, from, to) in parts) NetServicePart(routeId: route, from: from, to: to)];

NetService _service(String id, List<_Part> parts, {bool closed = false, NetPeriod period = _always, Set<String>? stops}) =>
    NetService(id: id, closed: closed, editions: [NetServiceEdition(period: period, parts: _parts(parts), stops: stops)]);

/// 노선 west(a-b-c)와 east(c-d-e)가 c에서 맞닿는다. [lines]로 선로를, [gone]으로 그날 없는 칸을 더한다. [shared]는 다른 노선이 함께 쓰는 칸이다
/// (`노선_차례` → 원래 칸).
Network _net(List<NetService> services,
    {List<(String, List<String>)> lines = const [], List<NetCorridor> corridors = const [], List<NetNamedTrain> trains = const [], Set<String> gone = const {}, Map<String, String> shared = const {}}) {
  final all = [('west', ['a', 'b', 'c']), ('east', ['c', 'd', 'e']), ...lines];
  final edges = <NetEdge>[];
  final routeEdges = <NetRouteEdge>[];
  final stops = <NetStop>[];
  final attrs = <NetAttr>[];
  for (final (name, nodes) in all) {
    final line = name.split('.').first;
    for (final (seq, node) in nodes.indexed) {
      stops.add(NetStop(routeId: name, seq: seq, node: node, kmCum: null, isStop: true, period: _always));
      if (seq + 1 == nodes.length) continue;
      final own = '${name}_$seq', id = shared[own] ?? own;
      final period = gone.contains(id) ? _past : _always;
      if (id == own) edges.add(NetEdge(id: id, n: edges.length + 1, from: node, to: nodes[seq + 1], meters: 1000));
      routeEdges.add(NetRouteEdge(routeId: name, seq: seq, edgeId: id));
      attrs.add(NetAttr(edgeId: id, lineId: 'l_$line', operatorId: 'o', lineageId: 'lg_$line', carryoverGroup: 'c', period: period));
    }
  }
  return Network(NetworkData(
    routes: [for (final (name, nodes) in all) NetRoute(id: name, lineId: 'l_${name.split('.').first}', role: 'main', fromNode: nodes.first, toNode: nodes.last, closed: false)],
    edges: edges,
    routeEdges: routeEdges,
    stops: stops,
    attrs: attrs,
    lives: [for (final edge in edges) NetLife(edgeId: edge.id, suspended: false, period: gone.contains(edge.id) ? _past : _always)],
    units: const [],
    publicNodes: {for (final (_, nodes) in all) ...nodes},
    nodeGroups: const {},
    services: services,
    corridors: corridors,
    trains: trains,
    lineTypes: const {'l_west': 'tram', 'l_east': 'tram'},
  ));
}

final _through = _service('through', const [('west', 'a', 'c'), ('east', 'c', 'e')]);

/// a→e에서 숨기는 경계.
Set<int> _hidden(Network network, {List<bool>? alighted, List<String?> picks = const [], DateSpan? day, bool undated = false}) {
  final journey = planJourneyChoices(network, 'a', 'e', date: undated ? null : day ?? _day, today: _today).preferred!;
  final calls = [
    for (var i = 0; i + 1 < journey.legs.length; i++)
      judgeBoundary(network, journey.legs[i], journey.legs[i + 1],
          linksA: const [], linksB: const [], day: journey.day, dated: journey.dated, seam: journey.seamAt(i), via: journey.viaAt(i)),
  ];
  expect(calls, hasLength(1));
  return nominalBoundaries(network, journey, calls, alighted: alighted ?? defaultAlightedFlags(network, journey, calls), picks: picks);
}

NetNamedTrain _train(NetPeriod period, List<_Part> parts) => NetNamedTrain(id: 't', kind: 'ltd_exp', cadence: 'regular', period: period, editions: [
      NetTrainEdition(period: period, startKnown: true, stopsKnown: false, paths: [NetTrainPath(index: 0, parts: _parts(parts))]),
    ]);

void main() {
  test('모든 열차가 그대로 지나 달리는 경계는 숨긴다', () {
    expect(_hidden(_net([_through])), {0});
    expect(_hidden(_net([_through, _service('b_d', const [('west', 'b', 'c'), ('east', 'c', 'd')])])), {0});
  });

  test('켠 스위치와, 앞뒤에 서로 다른 계통을 고른 경계는 보인다', () {
    final network = _net([_through, _service('b_d', const [('west', 'b', 'c'), ('east', 'c', 'd')])]);
    expect(_hidden(network, alighted: const [true]), isEmpty);
    expect(_hidden(network, picks: const ['through', 'b_d']), isEmpty);
    expect(_hidden(network, picks: const ['through', 'through']), {0});
    expect(_hidden(network, picks: const ['through', null]), {0});
  });

  test('처음 값이 켜짐인 경계는 끈 뒤에도 보인다', () {
    final network = _net([_service('w', const [('west', 'a', 'c')]), _service('e', const [('east', 'c', 'e')])]);
    expect(_hidden(network, alighted: const [false]), isEmpty);
  });

  test('선로가 그 역에서 더 나가면 보인다. 그날 없는 선로는 세지 않는다', () {
    final branch = _service('branch', const [('west.b', 'x', 'c'), ('east', 'c', 'e')]);
    const lines = [('west.b', ['x', 'c'])];
    expect(_hidden(_net([_through, branch], lines: lines)), isEmpty);
    expect(_hidden(_net([_through], lines: lines, gone: const {'west.b_0'})), {0});
  });

  test('다른 노선이 갈라지는 역도, 그 역을 그대로 지나지 않는 계통이 있으면 보인다', () {
    const lines = [('north', ['c', 'n'])];
    expect(_hidden(_net([_through, _service('turn', const [('west', 'a', 'c'), ('north', 'c', 'n')])], lines: lines)), isEmpty);
    expect(_hidden(_net([_through], lines: lines)), {0}, reason: '스치는 다른 노선만으로는 달라지지 않는다');
  });

  test('시종착하는 계통·직통 띠·애칭 열차가 있으면 보인다', () {
    expect(_hidden(_net([_through, _service('short', const [('west', 'a', 'c')])])), isEmpty);
    expect(_hidden(_net([_through, _service('old', const [('west', 'a', 'c')], period: _past)])), {0}, reason: '그날 없는 계통은 세지 않는다');
    expect(
        _hidden(_net([_through], corridors: [
          NetCorridor(id: 'c', tier: 'A', period: _always, parts: _parts(const [('west', 'b', 'c')])),
        ])),
        isEmpty);
    expect(_hidden(_net([_through], trains: [_train(_past, const [('east', 'c', 'e')])])), isEmpty, reason: '애칭 열차는 모든 시기를 본다');
    expect(_hidden(_net([_through], trains: [_train(_always, const [('west', 'a', 'c'), ('east', 'c', 'e')])])), {0});
  });

  test('그 역에 서지 않는 계통은 세지 않는다', () {
    const lines = [('north', ['c', 'n'])];
    final fast = _service('fast', const [('west', 'a', 'c'), ('north', 'c', 'n')], stops: {'a', 'n'});
    expect(_hidden(_net([_through, fast], lines: lines)), {0});
  });

  test('고리 계통의 이음매는 끝이 아니다', () {
    const lines = [('back', ['e', 'a'])];
    const ring = [('east', 'c', 'e'), ('back', 'e', 'a'), ('west', 'a', 'c')];
    // 고리가 아니면 뒤쪽으로 도는 길이 갈아타지 않아 앞선다. c로 가는 길을 골라 견준다
    Set<int> hidden(bool closed) {
      final network = _net([_service('ring', ring, closed: closed)], lines: lines);
      final journey = planJourneyChoices(network, 'b', 'd', date: _day, today: _today)
          .all
          .map((choice) => choice.journey)
          .firstWhere((journey) => journey.legs.first.to == 'c');
      final call = judgeBoundary(network, journey.legs[0], journey.legs[1], linksA: const [], linksB: const [], day: _day);
      return nominalBoundaries(network, journey, [call], alighted: const [false]);
    }

    expect(hidden(true), {0});
    expect(hidden(false), isEmpty);
  });

  test('표가 덮지 않는 칸이 있으면 보인다. 날짜가 없으면 오늘의 망으로 정한다', () {
    expect(_hidden(_net([_through], lines: const [('west.b', ['a', 'y'])])), isEmpty);
    expect(_hidden(_net([_through]), undated: true), {0});
  });

  test('한 칸을 두 노선이 함께 쓰면 노선마다 따로 정한다. 먼저 물은 노선의 답이 남지 않는다', () {
    // tram은 west의 b-c를 함께 쓰고 c에서 n으로 더 나간다
    JourneyLeg leg(String line, String from, String to) => JourneyLeg(lineId: 'l_$line', routeId: line, from: from, to: to, meters: 2000);
    final ways = {'west': [leg('west', 'a', 'c'), leg('east', 'c', 'e')], 'tram': [leg('tram', 'b', 'c'), leg('east', 'c', 'e')]};
    for (final order in const [['west', 'tram'], ['tram', 'west']]) {
      final network = _net([_through, _service('tram', const [('tram', 'b', 'c'), ('east', 'c', 'e')])],
          lines: const [('tram', ['b', 'c', 'n'])], shared: const {'tram_0': 'west_1'});
      for (final line in order) {
        final journey = Journey(ways[line]!, day: _day, dated: true);
        final call = judgeBoundary(network, journey.legs[0], journey.legs[1], linksA: const [], linksB: const [], day: _day, dated: true);
        expect(call.kind, BoundaryKind.service, reason: line);
        expect(nominalBoundaries(network, journey, [call], alighted: const [false]), line == 'west' ? {0} : isEmpty, reason: '$order $line');
      }
    }
  });

  test('날마다 따로 정한다', () {
    final network = _net([_through, _service('old', const [('west', 'a', 'c')], period: _past)]);
    expect(_hidden(network), {0});
    expect(_hidden(network, day: DateSpan.parse('1955-05-05')), isEmpty);
    expect(_hidden(network), {0});
  });
}
