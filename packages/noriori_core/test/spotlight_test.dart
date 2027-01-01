import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

// 지도 스포트라이트의 색과 꼴. 만든 판으로 규칙만 본다.

const _landLight = 0xF5F0E6, _textLight = 0x1F2328, _railLight = 0xC1C1BE;
const _landDark = 0x14171C, _textDark = 0xE8EAED, _railDark = 0x373C42;

NetPeriod _during(String from, [String? to]) =>
    NetPeriod.fromRow(fromLo: from, fromHi: from, toLo: to ?? DateSpan.maxDate, toHi: to ?? DateSpan.maxDate);
final _always = _during('1900-01-01');

/// 계통 하나. 구간의 정수 키는 [n]부터이고 id는 `계통-번호`다. 역은 늘 서는 역이다.
typedef _Route = ({String id, String line, int n, List<String> nodes, bool closed, String role});

_Route _route(String id, String line, int n, String nodes, {bool closed = false, String role = 'main'}) =>
    (id: id, line: line, n: n, nodes: nodes.split(' '), closed: closed, role: role);

/// [ended]의 구간과 역은 그날 없어졌다. [silent]는 서지 않는 노드(신호장·분기점)다. [owners]는 구간의 소속을 바꾼다.
Network _network(
  List<_Route> routes, {
  Map<String, String> ended = const {},
  Set<String> silent = const {},
  Map<String, List<(String line, NetPeriod period)>> owners = const {},
  Map<String, String> groups = const {},
  Map<String, int> sites = const {},
  Map<String, String> hubs = const {},
  Set<String> shinkansen = const {},
  List<NetNamedTrain> trains = const [],
  List<NetService> services = const [],
  List<NetNodeAlias> aliases = const [],
  Set<String> knownNodes = const {},
}) {
  final edges = [
    for (final route in routes)
      for (var i = 0; i + 1 < route.nodes.length; i++)
        NetEdge(id: '${route.id}-$i', n: route.n + i, from: route.nodes[i], to: route.nodes[i + 1], meters: 1000),
  ];
  final lineOf = {for (final route in routes) route.id: route.line};
  final nodes = {for (final route in routes) ...route.nodes, ...knownNodes};
  final grouped = {for (final node in nodes) node: groups[node] ?? 'g_$node'};
  return Network(NetworkData(
    asOf: '2026-12-01',
    routes: [
      for (final route in routes)
        NetRoute(id: route.id, lineId: route.line, role: route.role, fromNode: route.nodes.first, toNode: route.nodes.last, closed: route.closed),
    ],
    edges: edges,
    routeEdges: [for (final edge in edges) NetRouteEdge(routeId: edge.id.split('-').first, seq: int.parse(edge.id.split('-').last), edgeId: edge.id)],
    stops: [
      for (final route in routes)
        for (final (i, node) in route.nodes.indexed)
          NetStop(routeId: route.id, seq: i, node: node, kmCum: i.toDouble(), isStop: !silent.contains(node), period: _during('1900-01-01', ended[node])),
    ],
    attrs: [
      for (final edge in edges)
        for (final (line, period) in owners[edge.id] ?? [(lineOf[edge.id.split('-').first]!, _during('1900-01-01', ended[edge.id]))])
          NetAttr(edgeId: edge.id, lineId: line, operatorId: 'o', lineageId: 'g', carryoverGroup: 'c', period: period),
    ],
    lives: [for (final edge in edges) NetLife(edgeId: edge.id, suspended: false, period: _during('1900-01-01', ended[edge.id]))],
    units: const [],
    publicNodes: nodes,
    nodeGroups: grouped,
    groupNumbers: {for (final (i, group) in grouped.values.toSet().indexed) group: i + 1},
    nodeSites: sites,
    hubs: hubs,
    shinkansenLines: shinkansen,
    trains: trains,
    services: services,
    nodeAliases: aliases,
  ));
}

/// 계통의 두 역 사이에 색을 준다. 적지 않은 구간은 색이 없다.
LineHues _hues(List<_Route> routes, List<(String route, String from, String to, int color)> rows, {Map<String, int> services = const {}}) {
  final seqs = <String, Map<String, List<int>>>{};
  for (final route in routes) {
    for (final (i, node) in route.nodes.indexed) {
      ((seqs[route.id] ??= {})[node] ??= []).add(i);
    }
  }
  return LineHues(
    seqs: seqs,
    lines: [for (final (route, from, to, color) in rows) LineHue(lineId: '', routeId: route, from: from, to: to, color: color)],
    services: [for (final MapEntry(:key, :value) in services.entries) OwnHue(key, value)],
  );
}

NetTrainPath _path(int index, List<(String route, String from, String to)> parts, String stops,
        {bool forward = false, bool isDefault = false, Set<String> some = const {}}) =>
    NetTrainPath(
      index: index,
      forward: forward,
      isDefault: isDefault,
      parts: [for (final (route, from, to) in parts) NetServicePart(routeId: route, from: from, to: to)],
      // 「1:c」는 두 번째 부분의 c다
      stops: [
        for (final stop in stops.split(' '))
          if (stop.split(':') case final at)
            NetTrainStop(part: at.length > 1 ? int.parse(at.first) : 0, node: at.last, use: some.contains(at.last) ? TrainStopUse.partial : TrainStopUse.stop),
      ],
    );

NetNamedTrain _train(String id, List<NetTrainPath> paths, {bool stopsKnown = true, String? until}) => NetNamedTrain(
      id: id,
      kind: 'ltd_exp',
      cadence: 'regular',
      period: _during('1990-01-01', until),
      editions: [NetTrainEdition(period: _during('1990-01-01', until), startKnown: true, stopsKnown: stopsKnown, paths: paths)],
    );

SpotlightShape _spot(Network network, SpotlightRef ref, {LineHues? hues, String? anchor, String? day, SpotPlaces? places}) =>
    SpotlightResolver(network, hues ?? LineHues.empty, places: places)
        .resolve(ref, anchorNodeId: anchor, day: day == null ? null : DateSpan.parse(day))!;

void main() {
  group('색 계산', () {
    test('섞기는 앱의 띠(hue_fade.dart)와 같은 값이다', () {
      expect([
        mixHues(0xF15A22, 0x00B5AD, 0.5),
        mixHues(0xFFD400, _textLight, 0.6),
        mixHues(0x041452, _textDark, 0.6),
        mixHues(0x80C241, _landLight, 0.4),
      ], [0xAE9373, 0x706537, 0x8291AF, 0xAFD58A]);
      expect([mixHues(0x123456, 0xFFFFFF, 0), mixHues(0x123456, 0xABCDEF, 1), mixHues(0x123456, 0xABCDEF, -1), mixHues(0x123456, 0xABCDEF, 2)],
          [0x123456, 0xABCDEF, 0x123456, 0xABCDEF]);
      for (final grey in [0x000000, 0x777777, 0xFFFFFF]) {
        expect(mixHues(grey, grey, 0.37), grey);
      }
    });

    test('대비와 색 거리는 앱의 선 테두리(line_mark.dart)와 같은 값이다', () {
      expect(contrastRatio(0x000000, 0xFFFFFF), closeTo(21, 1e-9));
      expect(contrastRatio(0xF15A22, 0x00B5AD), closeTo(1.3192011509958308, 1e-12));
      expect(contrastRatio(0x00B5AD, 0xF15A22), contrastRatio(0xF15A22, 0x00B5AD));
      expect(labDistance(0x232927, 0x232830), closeTo(7.1, 0.1));
      expect(labDistance(0x003149, 0x232830), closeTo(14.3, 0.1));
      expect(labDistance(0x1B2A51, 0x232830), closeTo(21.5, 0.1));
      expect(labDistance(0xF15A22, 0x00B5AD), closeTo(116.17299324247668, 1e-9));
      expect(labDistance(0x123456, 0x123456), 0);
    });

    test('케이싱은 땅에 묻히는 색에만 두른다', () {
      expect({for (final hue in [0xFFD400, 0xFFF200, 0x80C241, 0xFF9500, 0x041452]) hue: needsSpotlightCasingForHue(hue, _landLight)},
          {0xFFD400: true, 0xFFF200: true, 0x80C241: false, 0xFF9500: false, 0x041452: false});
      expect({for (final hue in [0x231F20, 0x003149, 0xFFD400, 0x80C241]) hue: needsSpotlightCasingForHue(hue, _landDark)},
          {0x231F20: true, 0x003149: true, 0xFFD400: false, 0x80C241: false});
      // 두 문턱 가운데 하나만 걸려도 두른다: 대비는 낮고 색은 먼 노랑, 대비는 넘지만 색이 가까운 어두운 회색
      expect([contrastRatio(0xFFD400, _landLight) < 1.5, labDistance(0xFFD400, _landLight) < 22], [true, false]);
      expect([contrastRatio(0x3A3D42, _landDark) < 1.5, labDistance(0x3A3D42, _landDark) < 22], [false, true]);
      expect(needsSpotlightCasingForHue(0x3A3D42, _landDark), isTrue);
    });

    test('대상에는 한 색이라도 묻히면 두르고, 갈래가 여럿이면 색과 상관없이 두른다', () {
      bool target(List<int> hues, {bool many = false}) => needsSpotlightCasingForTarget(hues: hues, landHex: _landLight, hasMultipleBranches: many);
      expect([target([0x80C241]), target([0x80C241, 0xFFD400]), target([]), target([0x80C241], many: true), target([], many: true)],
          [false, true, false, true, true]);
    });

    test('활성 갈래의 케이싱은 어느 색에서나 비선택 갈래보다 또렷하고, 비선택 갈래는 배경 선보다 또렷하다', () {
      for (final (land, text) in [(_landLight, _textLight), (_landDark, _textDark)]) {
        for (var r = 0; r < 256; r += 17) {
          for (var g = 0; g < 256; g += 17) {
            for (var b = 0; b < 256; b += 17) {
              final hue = r << 16 | g << 8 | b;
              expect(contrastRatio(spotlightCasingColor(hue, text), land), greaterThan(contrastRatio(spotlightAltBranchColor(hue, text, land), land)),
                  reason: '${hueHex(hue)} ${hueHex(land)}');
            }
          }
        }
      }
      for (final hue in [0xFFD400, 0xFFF200, 0x80C241, 0xF15A22, 0x0072BC, 0x041452, 0x231F20, 0x4F5A66, 0xC3C9D1]) {
        expect(contrastRatio(spotlightAltBranchColor(hue, _textLight, _landLight), _landLight), greaterThan(contrastRatio(_railLight, _landLight)), reason: hueHex(hue));
        expect(contrastRatio(spotlightAltBranchColor(hue, _textDark, _landDark), _landDark), greaterThan(contrastRatio(_railDark, _landDark)), reason: hueHex(hue));
      }
      expect(spotlightAltBranchColor(0x0072BC, _textLight, _landLight), mixHues(mixHues(0x0072BC, _textLight, 0.6), _landLight, 0.4));
    });
  });

  group('색 식', () {
    test('구간이 없으면 null, 한 색이면 상수다', () {
      expect(spotlightColorExpression(const {}, fallback: 0), isNull);
      expect(spotlightColorExpression(const {3: 0x00B5AD, 9: 0x00B5AD}, fallback: 0), '#00B5AD');
    });

    test('여러 색은 문자열 열쇠의 match 식이다. 열쇠가 겹치지 않고 빈 배열이 없다', () {
      expect(spotlightColorExpression(const {12: 0x0000FF, 3: 0xFF0000, 7: 0x0000FF}, fallback: 0x4F5A66), [
        'match',
        ['to-string', ['get', 'n']],
        ['7', '12'],
        '#0000FF',
        ['3'],
        '#FF0000',
        '#4F5A66',
      ]);
      final many = spotlightColorExpression({for (var n = 1; n <= 300; n++) n: n % 14}, fallback: 0)! as List<Object>;
      final keys = [for (var i = 2; i < many.length - 1; i += 2) many[i] as List<Object>];
      expect(keys, everyElement(isNotEmpty));
      expect(keys.expand((k) => k), everyElement(isA<String>()));
      expect(keys.expand((k) => k).toSet(), {for (var n = 1; n <= 300; n++) '$n'});
      expect(keys.expand((k) => k), hasLength(300));
      expect({for (var i = 3; i < many.length - 1; i += 2) many[i]}, hasLength(14));
    });

    test('색 없는 구간은 중립 색으로 채운다', () {
      expect(spotlightHues(const {1: 5, 2: null}, neutral: 0x4F5A66), {1: 5, 2: 0x4F5A66});
    });
  });

  group('노선', () {
    final abc = _route('r1', 'l1', 1, 'a b c d');

    test('한 색: 모든 역이 정차이고 두 끝이 시종착이다', () {
      final spot = _spot(_network([abc]), const SpotLine('l1'), hues: _hues([abc], [('r1', 'a', 'd', 5)]));
      expect(spot.active.edges, {1: 5, 2: 5, 3: 5});
      expect(spot.active.stops, {'a', 'b', 'c', 'd'});
      expect([spot.active.ends, spot.active.passes, spot.active.partialStops], [{'a', 'd'}, <String>{}, <String>{}]);
      expect(spot.active.orderedStopNodes, ['a', 'b', 'c', 'd']);
      expect(spot.active.stripSegments, const [SpotStripSegment(meters: 3000, hue: 5)]);
      expect([spot.active.totalKm, spot.active.isLoop, spot.lineIds, spot.excludedSc, spot.editionDay], [3.0, false, ['l1'], 'a', null]);
      expect(spot.active.label((node) => node.toUpperCase()), 'A–D');
      expect([spot.anchorRole, spot.anchorHasPosition], [null, false]);
    });

    test('여러 색과 색 없는 구간: 띠와 지도의 색이 같다', () {
      final spot = _spot(_network([abc]), const SpotLine('l1'), hues: _hues([abc], [('r1', 'a', 'b', 5), ('r1', 'c', 'd', 6)]));
      expect(spot.active.edges, {1: 5, 2: null, 3: 6});
      expect(spot.active.stripSegments, const [SpotStripSegment(meters: 1000, hue: 5), SpotStripSegment(meters: 1000), SpotStripSegment(meters: 1000, hue: 6)]);
    });

    test('일부가 없어진 노선: 없어진 구간과 그 역도 보이지만 거리와 띠에는 들지 않고, 폐선 섞인 환승역은 모든 승강장 쪽을 그린다', () {
      final spot = _spot(_network([abc], ended: {'r1-2': '1985-04-01', 'd': '1985-04-01'}), const SpotLine('l1'), hues: _hues([abc], [('r1', 'a', 'd', 5)]));
      expect([spot.active.edges.keys.toSet(), spot.active.closedEdges, spot.active.openEdges], [{1, 2, 3}, {3}, {1, 2}]);
      expect([spot.active.stops, spot.active.ends, spot.active.orderedStopNodes], [{'a', 'b', 'c', 'd'}, {'a', 'c'}, ['a', 'b', 'c']]);
      expect([spot.active.totalKm, spot.active.stripSegments.single.meters], [2.0, 2000]);
      expect([spot.hasClosedContent, spot.excludedSc, spot.editionDay], [true, 'o', null]);
    });

    test('이 노선이 이제 서지 않는 역: 기준역이면 폐선 구간의 역이고, 지금 역과 한 자리의 옛 역·없어진 노선·날짜를 고른 노선에는 없다', () {
      final network = _network([abc], ended: {'r1-2': '1985-04-01', 'd': '1985-04-01'});
      final now = _spot(network, const SpotLine('l1'), anchor: 'd');
      expect([now.active.closedStops, now.anchorRole, now.matchedAnchorNodeId], [{'d'}, AnchorRole.closed, 'd']);
      expect(_spot(network, const SpotLine('l1'), anchor: 'c').anchorRole, AnchorRole.stop);
      expect((now.active.fromNodeId, now.active.toNodeId), ('a', 'c'));
      final then = _spot(network, const SpotLine('l1'), day: '1980-01-01', anchor: 'd');
      expect([then.active.closedStops, then.anchorRole], [<String>{}, AnchorRole.stop]);
      // 폐선 구간의 끝(옛 c)이 지금 역과 한 묶음·한 자리면 역 하나다
      final moved = _network([_route('r1', 'l1', 1, 'a b c'), _route('r2', 'l1', 11, 'd e', role: 'branch')],
          ended: {'r2-0': '1985-04-01', 'd': '1985-04-01', 'e': '1985-04-01'}, groups: {'c': 'g', 'd': 'g'});
      final same = _spot(moved, const SpotLine('l1'), anchor: 'd');
      expect([same.active.closedStops, same.anchorRole, same.matchedAnchorNodeId], [{'e'}, AnchorRole.stop, 'c']);
      final apart = _spot(_network([_route('r1', 'l1', 1, 'a b c'), _route('r2', 'l1', 11, 'd e', role: 'branch')],
          ended: {'r2-0': '1985-04-01', 'd': '1985-04-01', 'e': '1985-04-01'}, groups: {'c': 'g', 'd': 'g'}, sites: {'d': 90}), const SpotLine('l1'));
      expect(apart.active.closedStops, {'d', 'e'});
      final gone = {for (final id in ['r1-0', 'r1-1', 'r1-2', 'a', 'b', 'c', 'd']) id: '2015-03-14'};
      expect(_spot(_network([abc], ended: gone), const SpotLine('l1')).active.closedStops, isEmpty);
    });

    test('달리는 선로에서 없어진 역은 보이지 않는다', () {
      final spot = _spot(_network([abc], ended: {'b': '1985-04-01'}), const SpotLine('l1'));
      expect([spot.active.stops, spot.hasClosedContent, spot.excludedSc], [{'a', 'c', 'd'}, false, 'a']);
    });

    test('없어진 노선은 마지막 모습이다', () {
      final gone = {for (final id in ['r1-0', 'r1-1', 'r1-2', 'a', 'b', 'c', 'd']) id: '2015-03-14'};
      final spot = _spot(_network([abc], ended: gone), const SpotLine('l1'));
      expect([spot.active.closedEdges, spot.active.stops, spot.active.ends, spot.active.totalKm], [{1, 2, 3}, {'a', 'b', 'c', 'd'}, {'a', 'd'}, 3.0]);
      expect([spot.hasClosedContent, spot.editionDay], [true, DateSpan.parse('2015-03-13')]);
    });

    test('다른 노선에 넘겨 지금도 달리는 구간은 넣지 않고, 역의 줄이 거기서 끊긴다. 넘기기 전 날짜로는 이 노선이다', () {
      final long = _route('r1', 'l1', 1, 'a b c d e f');
      final network = _network([long, _route('r2', 'l2', 90, 'x y')], owners: {
        'r1-2': [('l1', _during('1900-01-01', '2002-12-01')), ('l2', _during('2002-12-01'))],
      });
      final now = _spot(network, const SpotLine('l1'), anchor: 'c');
      expect([now.active.edges.keys.toSet(), now.active.closedEdges, now.active.totalKm], [{1, 2, 4, 5}, <int>{}, 4.0]);
      expect([for (final run in now.active.runs) [for (final station in run.stations) station.node]], [['a', 'b', 'c'], ['d', 'e', 'f']]);
      expect(anchorRefocusNodes(network, now), ['b', 'c'], reason: '선로가 끊긴 d는 이웃이 아니다');
      final then = _spot(network, const SpotLine('l1'), day: '1990-05-05');
      expect([then.active.edges.keys.toSet(), then.editionDay], [{1, 2, 3, 4, 5}, DateSpan.parse('1990-05-05')]);
      expect(_spot(network, const SpotLine('l1'), day: '2020-05-05').editionDay, isNull, reason: '지금과 같은 모습이면 날짜를 적지 않는다');
    });

    test('세 토막으로 끊긴 노선(信越本線)의 구간 이름은 첫 토막의 처음과 마지막 토막의 끝이다', () {
      final long = _route('r1', 'l1', 1, 'a b c d e f g h');
      final gone = [('l1', _during('1900-01-01', '1997-10-01')), ('l2', _during('1997-10-01'))];
      final spot = _spot(_network([long, _route('r2', 'l2', 90, 'x y')], owners: {'r1-1': gone, 'r1-4': gone}), const SpotLine('l1'));
      expect([for (final run in spot.active.runs) [for (final station in run.stations) station.node]], [['a', 'b'], ['c', 'd', 'e'], ['f', 'g', 'h']]);
      expect(spot.active.label((node) => node), 'a–h');
      expect(spot.active.ends, {'a', 'b', 'c', 'e', 'f', 'h'});
    });

    test('본선이 다 없어지고 지선만 달리는 노선(筑肥線)의 끝은 남은 지선마다의 끝이다. 단독 보기와 노선 상세의 띠도 같다', () {
      (String?, String?) strip(Network network) {
        final strip = diagramStrip(network, lineDiagram(network, 'l', hits: const {}, today: '2026-12-01'));
        return (strip.startNode, strip.endNode);
      }

      final routes = [_route('m', 'l', 1, 'a b c'), _route('e', 'l', 11, 'c d e', role: 'branch'), _route('w', 'l', 21, 'f g h', role: 'branch')];
      final gone = _network([_route('m', 'l', 1, 'a b x'), ...routes.skip(1)],
          ended: const {'m-0': '1983-03-22', 'm-1': '1983-03-22', 'a': '1983-03-22', 'b': '1983-03-22', 'x': '1983-03-22'});
      // 뒤엣것은 본선과 지선이 갈리는 역(c)의 본선 정차 행이 남은 꼴이다
      for (final network in [
        gone,
        _network(routes, ended: const {'m-0': '1983-03-22', 'm-1': '1983-03-22', 'a': '1983-03-22', 'b': '1983-03-22'}),
      ]) {
        final left = _spot(network, const SpotLine('l')).active;
        expect((left.fromNodeId, left.toNodeId), ('c', 'h'));
        expect(left.ends, {'c', 'e', 'f', 'h'});
        expect(left.closedEdges, {1, 2});
        expect(soloLine(network, lineDiagram(network, 'l', hits: const {}, today: '2026-12-01'), hits: const {}).endNodes, {'c', 'e', 'f', 'h'});
        expect(strip(network), ('c', 'h'));
      }
      // 본선이 달리던 때와, 다 없어진 노선은 본선의 끝 그대로다
      final before = _spot(gone, const SpotLine('l'), day: '1980-01-01').active;
      expect((before.fromNodeId, before.toNodeId), ('a', 'x'));
      expect(before.ends, {'a', 'x'});
      final all = _network(routes.take(1).toList(), ended: const {'m-0': '1983-03-22', 'm-1': '1983-03-22', 'a': '1983-03-22', 'b': '1983-03-22', 'c': '1983-03-22'});
      expect(soloLine(all, lineDiagram(all, 'l', hits: const {}, today: '2026-12-01'), hits: const {}).endNodes, {'a', 'c'});
      expect(strip(all), ('a', 'c'));
      // 본선이 달리면 지선이 있어도 본선의 끝이고, 서는 역이 통틀어 하나면 한 역에서 그 역으로 가는 띠가 되지 않는다
      expect(strip(_network(routes)), ('a', 'c'));
      expect(strip(_network(routes.take(1).toList(), ended: const {'a': '1983-03-22', 'b': '1983-03-22'})), ('a', 'c'));
    });

    test('판에 없는 대상은 null이다', () {
      final resolver = SpotlightResolver(_network([abc]), LineHues.empty);
      expect([resolver.resolve(const SpotLine('x')), resolver.resolve(const SpotService('x')), resolver.resolve(const SpotTrain('x'))], everyElement(isNull));
    });
  });

  group('고리', () {
    List<String> around(Network network, String line, String node, {int near = 0}) =>
        anchorRefocusNodes(network, _spot(network, SpotLine(line), anchor: node), near: near);

    test('한 바퀴 도는 노선은 처음과 끝을 넘어 앞뒤 역을 센다', () {
      for (final nodes in ['a b c d a', 'a b c d']) {
        // 끝에 첫 역을 다시 적지 않은 고리는 끝과 처음을 잇는 칸이 따로 있다
        final ring = _route('r1', 'l1', 1, nodes, closed: true);
        final base = _network([ring]);
        final network = nodes.endsWith(' a')
            ? base
            : Network(NetworkData(
                routes: base.data.routes,
                edges: [...base.data.edges, const NetEdge(id: 'r1-3', n: 4, from: 'd', to: 'a', meters: 1000)],
                routeEdges: [...base.data.routeEdges, const NetRouteEdge(routeId: 'r1', seq: 3, edgeId: 'r1-3')],
                stops: base.data.stops,
                attrs: [...base.data.attrs, NetAttr(edgeId: 'r1-3', lineId: 'l1', operatorId: 'o', lineageId: 'g', carryoverGroup: 'c', period: _always)],
                lives: [...base.data.lives, NetLife(edgeId: 'r1-3', suspended: false, period: _always)],
                units: const [],
                publicNodes: base.data.publicNodes,
                nodeGroups: base.data.nodeGroups,
              ));
        final spot = _spot(network, const SpotLine('l1'));
        expect([spot.active.isLoop, spot.active.runs.single.ring, spot.active.ends, spot.active.edges.length], [true, true, <String>{}, 4], reason: nodes);
        expect(around(network, 'l1', 'a'), ['d', 'a', 'b'], reason: nodes);
        expect(around(network, 'l1', 'd'), ['c', 'd', 'a'], reason: nodes);
      }
    });

    test('꼬리가 달린 고리(大江戸線): 光が丘는 끝 역이고, 두 번 서는 都庁前은 앞뒤가 모두 있는 자리다', () {
      final oedo = _route('r_oedo', 'l_oedo', 1, '都庁前 新宿西口 飯田橋 大門 新宿 都庁前 西新宿五丁目 練馬 光が丘', closed: true);
      final network = _network([oedo]);
      final spot = _spot(network, const SpotLine('l_oedo'));
      expect([spot.active.isLoop, spot.active.runs.single.ring, spot.active.ends], [true, false, {'都庁前', '光が丘'}]);
      expect(around(network, 'l_oedo', '光が丘'), ['練馬', '光が丘']);
      expect(around(network, 'l_oedo', '都庁前'), ['新宿', '都庁前', '西新宿五丁目']);
      expect(around(network, 'l_oedo', '新宿西口'), ['都庁前', '新宿西口', '飯田橋']);
    });

    test('꼬리에서 시작하는 고리(ポートアイランド線): 三宮는 끝 역이고, 두 번 서는 中公園은 갈림목이다', () {
      final port = _route('r_port', 'l_port', 1, '三宮 貿易センター ポートターミナル 中公園 みなとじま 南公園 北埠頭 中公園', closed: true);
      final network = _network([port]);
      expect(around(network, 'l_port', '三宮'), ['三宮', '貿易センター']);
      expect(around(network, 'l_port', '中公園'), ['ポートターミナル', '中公園', 'みなとじま']);
      expect(around(network, 'l_port', '北埠頭'), ['南公園', '北埠頭', '中公園']);
    });

    test('앞뒤가 모두 있는 자리가 둘이면 가까운 자리다', () {
      final eight = _route('r1', 'l1', 1, 'a x b c x d');
      final network = _network([eight]);
      expect(around(network, 'l1', 'x'), ['a', 'x', 'b']);
      expect(around(network, 'l1', 'x', near: 5), ['c', 'x', 'd']);
    });
  });

  group('운행 계통', () {
    final r1 = _route('r1', 'l1', 1, 'a b c'), r2 = _route('r2', 'l2', 11, 'c d e');
    NetService service(List<NetServiceEdition> editions, {bool closed = false}) => NetService(id: 's', closed: closed, editions: editions);
    const parts = [NetServicePart(routeId: 'r1', from: 'a', to: 'c'), NetServicePart(routeId: 'r2', from: 'c', to: 'e')];
    final rows = [('r1', 'a', 'c', 5), ('r2', 'c', 'e', 6)];

    test('제 색이 있으면 그 색 하나, 없으면 지나는 노선의 색이다', () {
      final network = _network([r1, r2], services: [service([const NetServiceEdition(parts: parts)])]);
      final own = _spot(network, const SpotService('s'), hues: _hues([r1, r2], rows, services: {'s': 9}));
      expect([own.active.edges, own.active.stripSegments], [{1: 9, 2: 9, 11: 9, 12: 9}, const [SpotStripSegment(meters: 4000, hue: 9)]]);
      final many = _spot(network, const SpotService('s'), hues: _hues([r1, r2], rows));
      expect(many.active.edges, {1: 5, 2: 5, 11: 6, 12: 6});
      expect(many.active.stripSegments, const [SpotStripSegment(meters: 2000, hue: 5), SpotStripSegment(meters: 2000, hue: 6)]);
      expect([many.lineIds, many.active.totalKm, many.active.ends], [['l1', 'l2'], 4.0, {'a', 'e'}]);
    });

    test('서지 않는 역은 통과이고 신호장은 역이 아니다', () {
      final network = _network([r1, r2], silent: {'d'}, services: [service([const NetServiceEdition(parts: parts, stops: {'a', 'c', 'e'})])]);
      final spot = _spot(network, const SpotService('s'), anchor: 'b');
      expect([spot.active.stops, spot.active.passes, spot.anchorRole], [{'a', 'c', 'e'}, {'b'}, AnchorRole.pass]);
      expect(anchorRefocusNodes(network, spot), ['a', 'b', 'c']);
    });

    test('고리 계통은 끝이 없고 처음과 끝이 이어진다', () {
      final ring = _route('r1', 'l1', 1, 'a b c d a', closed: true);
      final network = _network([ring], services: [
        service(closed: true, [
          const NetServiceEdition(parts: [NetServicePart(routeId: 'r1', from: 'a', to: 'a')]),
        ]),
      ]);
      final spot = _spot(network, const SpotService('s'), anchor: 'a');
      expect([spot.active.isLoop, spot.active.ends], [true, <String>{}]);
      expect(anchorRefocusNodes(network, spot), unorderedEquals(['d', 'a', 'b']));
    });

    test('끝난 계통은 마지막 날의 모습이다', () {
      final network = _network([r1, r2], services: [service([NetServiceEdition(period: _during('1990-01-01', '2010-03-13'), parts: parts)])]);
      expect(_spot(network, const SpotService('s')).editionDay, DateSpan.parse('2010-03-12'));
      expect(_spot(network, const SpotService('s'), day: '2000-01-01').editionDay, DateSpan.parse('2000-01-01'));
    });
  });

  group('열차', () {
    // l1: a – b – c – d – e, c에서 l2: c – x – y
    final r1 = _route('r1', 'l1', 1, 'a b c d e'), r2 = _route('r2', 'l2', 11, 'c x y');
    final hues = _hues([r1, r2], [('r1', 'a', 'e', 5)]);
    final forked = _train('t', [
      _path(0, [('r1', 'a', 'e')], 'a c e', isDefault: true),
      _path(1, [('r1', 'a', 'c'), ('r2', 'c', 'y')], 'a 1:x 1:y'),
    ]);

    test('갈래가 여럿이면 다른 갈래에만 있는 구간을 따로 준다', () {
      final network = _network([r1, r2], trains: [forked]);
      final spot = _spot(network, const SpotTrain('t'), hues: hues);
      expect([spot.branches.length, spot.activeBranch, spot.hasMultipleBranches], [2, 0, true]);
      expect([spot.active.edges, spot.altBranchEdges, spot.altBranchClosedEdges], [{1: 5, 2: 5, 3: 5, 4: 5}, {11: null, 12: null}, <int>{}]);
      expect([for (final branch in spot.branches) branch.label((node) => node)], ['a–e', 'a–y']);
      final other = _spot(network, const SpotTrain('t', branchIndex: 1), hues: hues);
      expect([other.activeBranch, other.active.edges, other.altBranchEdges], [1, {1: 5, 2: 5, 11: null, 12: null}, {3: 5, 4: 5}]);
      expect(other.active.stripSegments, const [SpotStripSegment(meters: 2000, hue: 5), SpotStripSegment(meters: 2000)]);
      expect(other.lineIds, ['l1', 'l2']);
    });

    test('활성 갈래: 고른 갈래, 기준역이 서는 갈래, 지나는 갈래, 기본 갈래의 차례다', () {
      final network = _network([r1, r2], trains: [forked]);
      int active(String? anchor, {int? branch}) => _spot(network, SpotTrain('t', branchIndex: branch), anchor: anchor).activeBranch;
      expect({for (final anchor in ['x', 'd', 'b', 'c', 'zz', null]) anchor: active(anchor)}, {'x': 1, 'd': 0, 'b': 0, 'c': 0, 'zz': 0, null: 0});
      expect([active('x', branch: 0), active('d', branch: 1), active('x', branch: 9)], [0, 1, 1], reason: '없는 번호는 고르지 않은 것과 같다');
      // 기본이 아닌 갈래만 서는 역이면 기본 갈래가 지나더라도 그 갈래다
      final reversed = _network([r1, r2], trains: [
        _train('t', [_path(0, [('r1', 'a', 'e')], 'a c e', isDefault: true), _path(1, [('r1', 'b', 'c'), ('r2', 'c', 'y')], 'b 1:y')]),
      ]);
      expect(_spot(reversed, const SpotTrain('t'), anchor: 'b').activeBranch, 1);
    });

    test('통과역은 여객이 서는 역만이고 정차역과 겹치지 않는다', () {
      final network = _network([r1, r2, _route('r3', 'l3', 21, 'd2 z')], silent: {'b'}, groups: {'c': 'g', 'c2': 'g'}, trains: [
        _train('t', [_path(0, [('r1', 'a', 'e')], 'a e', isDefault: true)]),
      ]);
      expect(_spot(network, const SpotTrain('t')).active.passes, {'c', 'd'}, reason: 'b는 신호장이다');
      // 같은 역의 다른 노드에 서면 통과가 아니다
      final joint = [_route('r1', 'l1', 1, 'a b c'), _route('r2', 'l2', 11, 'c2 x y')];
      final joined = _network(joint, groups: {'c': 'g', 'c2': 'g'}, trains: [
        _train('t', [_path(0, [('r1', 'a', 'c'), ('r2', 'c2', 'y')], 'a 1:c2 1:y', isDefault: true)]),
      ]);
      final spot = _spot(joined, const SpotTrain('t'));
      expect([spot.active.stops, spot.active.passes, spot.active.edges.keys.toSet()], [{'a', 'c2', 'y'}, {'b', 'x'}, {1, 2, 11, 12}]);
      expect([for (final station in spot.active.runs.single.stations) station.node], ['a', 'b', 'c2', 'x', 'y']);
    });

    test('양쪽으로 다니는 갈래에서 한쪽만 서는 역은 일부 정차다. 한쪽으로만 다니면 아니다', () {
      final down = _path(0, [('r1', 'a', 'e')], 'a b c e', forward: true, isDefault: true);
      final up = _path(1, [('r1', 'e', 'a')], 'e c a', forward: true);
      final both = _network([r1], trains: [_train('t', [down, up])]);
      final spot = _spot(both, const SpotTrain('t'), anchor: 'b');
      expect([spot.branches.length, spot.active.stops, spot.active.partialStops, spot.active.passes], [1, {'a', 'c', 'e'}, {'b'}, {'d'}]);
      expect([spot.anchorRole, anchorRefocusNodes(both, spot)], [AnchorRole.partial, ['a', 'b', 'c']]);
      final single = _spot(_network([r1], trains: [_train('t', [down])]), const SpotTrain('t'), anchor: 'b');
      expect([single.active.partialStops, single.active.stops, single.anchorRole], [<String>{}, {'a', 'b', 'c', 'e'}, AnchorRole.stop]);
    });

    test('일부 열차만 서는 역도 일부 정차다', () {
      final spot = _spot(_network([r1], trains: [_train('t', [_path(0, [('r1', 'a', 'e')], 'a c e', isDefault: true, some: {'c'})])]), const SpotTrain('t'));
      expect([spot.active.stops, spot.active.partialStops], [{'a', 'e'}, {'c'}]);
    });

    test('정차역을 모르면 두 끝만 정차이고, 가운데 기준역은 통과가 아니라 모름이다', () {
      final network = _network([r1], trains: [_train('t', [_path(0, [('r1', 'a', 'e')], 'a e', isDefault: true)], stopsKnown: false)]);
      final spot = _spot(network, const SpotTrain('t'), anchor: 'c');
      expect([spot.stopsKnown, spot.active.stops, spot.active.ends, spot.active.passes, spot.active.partialStops], [false, {'a', 'e'}, {'a', 'e'}, <String>{}, <String>{}]);
      expect([spot.active.orderedStopNodes, spot.anchorRole, spot.matchedAnchorNodeId], [['a', 'e'], AnchorRole.unknown, 'c']);
      expect(anchorRefocusNodes(network, spot), ['b', 'c', 'd']);
      expect(_spot(network, const SpotTrain('t'), anchor: 'a').anchorRole, AnchorRole.stop);
      expect(_spot(network, const SpotTrain('t'), anchor: 'zz').anchorRole, AnchorRole.outside);
    });

    test('끝난 열차는 마지막 날의 모습이고, 그 뒤 없어진 선로는 파선이다', () {
      final network = _network([r1], ended: {'r1-3': '2005-04-01', 'e': '2005-04-01'}, trains: [
        _train('t', [_path(0, [('r1', 'a', 'e')], 'a c e', isDefault: true)], until: '2002-12-01'),
      ]);
      final spot = _spot(network, const SpotTrain('t'));
      expect([spot.editionDay, spot.active.closedEdges, spot.active.stops, spot.excludedSc], [DateSpan.parse('2002-11-30'), {4}, {'a', 'c', 'e'}, 'o']);
      expect(_spot(network, const SpotTrain('t'), day: '1995-07-07').editionDay, DateSpan.parse('1995-07-07'));
      expect(_spot(network, const SpotTrain('t'), day: '2020-07-07').editionDay, DateSpan.parse('2002-11-30'));
    });

    test('기준역 찾기: 같은 노드, 같은 역, 같은 환승역, 나뉘기 전 노드의 차례이고 없으면 경로 밖이다', () {
      final network = _network(
        [r1],
        groups: {'c': 'g', 'c2': 'g'},
        hubs: {'d': 'sh_d', 'far': 'sh_d'},
        knownNodes: {'c2', 'far', 'old', 'zz'},
        aliases: [NetNodeAlias(routeId: 'r1', oldNode: 'old', newNode: 'e', period: _always)],
        trains: [_train('t', [_path(0, [('r1', 'a', 'e')], 'a c e', isDefault: true)])],
      );
      expect({
        for (final anchor in ['c', 'c2', 'far', 'sh_d', 'old', 'zz'])
          anchor: switch (_spot(network, const SpotTrain('t'), anchor: anchor)) { final spot => (spot.matchedAnchorNodeId, spot.anchorRole) },
      }, {
        'c': ('c', AnchorRole.stop),
        'c2': ('c', AnchorRole.stop),
        'far': ('d', AnchorRole.pass),
        'sh_d': ('d', AnchorRole.pass),
        'old': ('e', AnchorRole.stop),
        'zz': (null, AnchorRole.outside),
      });
      final outside = _spot(network, const SpotTrain('t'), anchor: 'zz');
      expect([outside.anchorNodeId, anchorRefocusNodes(network, outside), outsideAnchorZoom], ['zz', ['zz'], 12.0]);
      final end = _spot(network, const SpotTrain('t'), anchor: 'a');
      expect(anchorRefocusNodes(network, end), ['a', 'c'], reason: '통과역은 이웃 정차역이 아니다');
      expect(anchorRefocusNodes(network, _spot(network, const SpotTrain('t'))), isEmpty);
    });
  });

  group('지도의 열쇠와 좌표', () {
    test('환승역은 대상의 칸 끝(k), 나머지는 g다. 역마다 하나이고 정차·일부 정차·통과 가운데 하나에만 든다', () {
      final r1 = _route('r1', 'l1', 1, 'a b c d');
      // b와 c는 이름이 다른 두 역이지만 한 환승역이다. 점은 노선의 선 위에 따로 선다
      final network = _network([r1], hubs: {'b': 'sh_b', 'c': 'sh_b', 'd': 'sh_d'}, trains: [
        _train('t', [_path(0, [('r1', 'a', 'd')], 'a b d', isDefault: true)]),
      ]);
      final branch = _spot(network, const SpotTrain('t')).active;
      // 칸 1(a–b)의 끝 b, 칸 2(b–c)의 끝 c, 칸 3(c–d)의 끝 d: 모두 닿는 쪽이다
      expect([branch.stopKeys.hubs, branch.stopKeys.sites], [{3, 7}, {network.siteOf('a')}]);
      expect([branch.passes, branch.passKeys.hubs, branch.passKeys.sites], [{'c'}, {5}, isEmpty]);
      expect([branch.endKeys.hubs, branch.endKeys.sites], [{7}, {network.siteOf('a')}]);
    });

    test('일반 역의 g와 환승역의 k가 같은 수여도 서로 지우지 않는다', () {
      final network = _network([_route('r1', 'l1', 1, 'a b c')], hubs: {'b': 'sh_b'});
      final keys = _spot(network, const SpotLine('l1')).active.stopKeys;
      expect(network.siteOf('c'), 3);
      expect([keys.sites, keys.hubs], [{1, 3}, {3}]);
    });

    test('떨어진 옛 자리의 폐역은 새 역과 다른 점이고 시종착이 아니다', () {
      final r1 = _route('r1', 'l1', 1, 'a b'), old = _route('r2', 'l1', 11, 'a b_old');
      final network = _network([r1, old], ended: {'r2-0': '1960-01-01', 'b_old': '1960-01-01'}, groups: {'b': 'g', 'b_old': 'g'}, sites: {'b_old': 99});
      final spot = _spot(network, const SpotLine('l1'));
      expect([spot.active.stops, spot.active.ends, spot.hasClosedContent], [{'a', 'b', 'b_old'}, {'a', 'b'}, true]);
      expect(spot.active.stopKeys.sites, {network.siteOf('a'), network.siteOf('b'), 99});
      expect(spotStopRank(network, spot.active), {'a': 10, 'b': 10, 'b_old': 200});
    });

    test('환승역은 승강장 묶음의 평균이다. 폐선이 섞이면 대상에 폐선이 있을 때만 모두 센다', () {
      final routes = [_route('r1', 'l1', 1, 'a h'), _route('r2', 'l2', 11, 'h2 x'), _route('r3', 'l3', 21, 'h3 y'), _route('r4', 'l4', 31, 'h z')];
      final network = _network(routes, ended: {'h3': '1980-01-01', 'r3-0': '1980-01-01'}, hubs: {'h': 'sh_h', 'h2': 'sh_h', 'h3': 'sh_h'});
      StationPlatform platform(String cluster, String node, double at, {String? line}) =>
          StationPlatform(hub: 'sh_h', cluster: cluster, node: node, line: line, lat: at, lon: 100 + at);
      final places = SpotPlaces(nodes: {'a': (35, 135), 'h': (0, 0)}, platforms: [
        // 한 묶음에 행이 둘이어도 한 번만 센다
        platform('c1', 'h', 10),
        platform('c1', 'h', 10, line: 'l1'),
        platform('c2', 'h2', 20),
        platform('c3', 'h3', 60),
      ]);
      (double, double)? at(String node, {required bool closed}) => spotStationPosition(network, node, places, hasClosedContent: closed);
      expect([at('h', closed: false), at('h', closed: true)], [(15.0, 115.0), (30.0, 130.0)]);
      expect([at('a', closed: false), at('x', closed: false)], [(35.0, 135.0), null]);

      expect(_spot(network, const SpotLine('l1'), anchor: 'h', places: places).anchorHasPosition, isTrue);
      expect(_spot(network, const SpotLine('l2'), anchor: 'x', places: places).anchorHasPosition, isFalse, reason: '좌표를 모르는 역');
      expect(_spot(network, const SpotLine('l1'), anchor: 'h').anchorHasPosition, isFalse, reason: '좌표를 주지 않았다');
    });

    test('노선이 적힌 승강장은 그 노선이 없어졌으면 역이 있어도 폐선이다', () {
      final routes = [_route('r1', 'l1', 1, 'a h'), _route('r2', 'l2', 11, 'h b')];
      final base = _network(routes);
      final network = Network(NetworkData(
        asOf: '2026-12-01',
        routes: base.data.routes,
        edges: base.data.edges,
        routeEdges: base.data.routeEdges,
        stops: [
          for (final stop in base.data.stops)
            NetStop(routeId: stop.routeId, seq: stop.seq, node: stop.node, kmCum: stop.kmCum, isStop: true, period: stop.routeId == 'r2' ? _during('1900-01-01', '1969-05-11') : _always),
        ],
        attrs: base.data.attrs,
        lives: base.data.lives,
        units: const [],
        publicNodes: base.data.publicNodes,
        nodeGroups: base.data.nodeGroups,
        hubs: const {'h': 'sh_h'},
      ));
      final places = SpotPlaces(platforms: const [
        StationPlatform(hub: 'sh_h', cluster: 'c1', node: 'h', lat: 10, lon: 110),
        StationPlatform(hub: 'sh_h', cluster: 'c2', node: 'h', line: 'l2', lat: 20, lon: 120),
      ]);
      expect(spotStationPosition(network, 'h', places, hasClosedContent: false), (10.0, 110.0));
      expect(spotStationPosition(network, 'h', places, hasClosedContent: true), (15.0, 115.0));
    });

    test('통과역 배율: 하나 이하면 10.5, 촘촘하면 간격이 8 dp가 되는 배율이다', () {
      final r1 = _route('r1', 'l1', 1, 'a b c d e');
      double zoom(String stops, double step) {
        final network = _network([r1], trains: [_train('t', [_path(0, [('r1', 'a', 'e')], stops, isDefault: true)])]);
        final places = SpotPlaces(nodes: {for (final (i, node) in r1.nodes.indexed) node: (0, 135 + i * step)});
        return _spot(network, const SpotTrain('t'), places: places).active.passingMinZoom;
      }

      expect([zoom('a b c d e', 0.0001), zoom('a b c e', 0.0001), zoom('a e', 0.03)], [10.5, 10.5, 10.5]);
      // 적도에서 배율 z의 1 dp는 360 / 512 / 2^z 도다
      expect(zoom('a e', 8 * 360 / 512 / 4096), closeTo(12, 1e-9));
      expect(zoom('a e', 8 * 360 / 512 / 16384), closeTo(14, 1e-9));
    });
  });

  group('환승역의 노선별 역 점', () {
    test('같은 노드, 같은 역, 같은 환승역의 차례다', () {
      final network = _network(
        [_route('r1', 'l1', 1, 'a h1 h2 z')],
        groups: {'h2': 'g', 'h2_other': 'g'},
        hubs: {'h1': 'sh_h', 'h2': 'sh_h', 'h2_other': 'sh_h', 'h3': 'sh_h', 'x': 'sh_x'},
        knownNodes: {'h2_other', 'h3', 'x'},
      );
      final stops = HubStops(network, ['r1-0', 'r1-1', 'r1-2']);
      expect([for (final node in ['h1', 'h2', 'h2_other', 'h3']) stops.of(node)?.key], [hubStopKey(1, 1), hubStopKey(2, 1), hubStopKey(2, 1), hubStopKey(1, 1)]);
      expect([stops.of('a'), stops.of('x')], [null, null], reason: '환승역이 아니거나 대상의 칸이 닿지 않는다');
    });

    test('지금 달리는 칸이 먼저이고, 그래도 여럿이면 먼저 지나는 칸이다. 거꾸로 달리면 반대쪽 칸이다', () {
      final network = _network([_route('r1', 'l1', 1, 'a h b'), _route('r2', 'l1', 11, 'h c')], ended: {'r1-0': '1990-01-01'}, hubs: {'h': 'sh_h'});
      expect(HubStops(network, ['r1-0', 'r1-1', 'r2-0']).of('h')!.key, hubStopKey(2, 0));
      expect(HubStops(network, ['r2-0', 'r1-1', 'r1-0']).of('h')!.key, hubStopKey(11, 0));
      final shut = HubStops(network, ['r1-0']).of('h')!;
      expect([shut.key, shut.closed], [hubStopKey(1, 1), isTrue]);
    });

    test('칸은 달려도 그 칸의 노선이 서지 않게 된 역의 점은 지금 없는 점이다', () {
      final network = _network([_route('r1', 'l1', 1, 'a old now b'), _route('r2', 'l2', 11, 'old x')], ended: {'old': '1980-04-01'}, hubs: {'old': 'sh_h', 'now': 'sh_h'});
      final stops = HubStops(network, ['r1-0', 'r1-1', 'r1-2']);
      expect([stops.of('old')!.closed, stops.of('now')!.closed], [true, false]);
    });

    test('좌표는 그 칸의 노선이 서는 승강장이고, 없으면 노선이 빈 승강장이다', () {
      final network = _network([_route('r1', 'l1', 1, 'a h'), _route('r2', 'l2', 11, 'h b')], hubs: {'h': 'sh_h'});
      final places = SpotPlaces(nodes: {'h': (0, 0)}, platforms: const [
        StationPlatform(hub: 'sh_h', cluster: 'c1', node: 'h', lat: 10, lon: 110),
        StationPlatform(hub: 'sh_h', cluster: 'c2', node: 'h', line: 'l2', lat: 20, lon: 120),
      ]);
      (double, double)? at(String line) =>
          spotStationPosition(network, 'h', places, hasClosedContent: false, stops: _spot(network, SpotLine(line)).active.hubStops);
      expect([at('l1'), at('l2')], [(10.0, 110.0), (20.0, 120.0)]);
      expect(spotStationPosition(network, 'h', places, hasClosedContent: false), (15.0, 115.0), reason: '경로 밖 기준역은 통합 노드다');
    });

    test('같은 역이나 같은 환승역에서 기준역을 찾을 때 지금 역이 폐역보다 먼저다', () {
      // 옮기기 전의 역이 본선의 앞에 있다(恵美須町)
      final network = _network(
        [_route('r1', 'l1', 1, 'old a b now'), _route('r2', 'l2', 11, 'other x')],
        ended: {'old': '2020-02-01', 'r1-0': '2020-02-01'},
        hubs: {'old': 'sh_h', 'now': 'sh_h', 'other': 'sh_h'},
      );
      expect(_spot(network, const SpotLine('l1'), anchor: 'other').matchedAnchorNodeId, 'now');
      expect(_spot(network, const SpotLine('l1'), anchor: 'old').matchedAnchorNodeId, 'old', reason: '같은 노드가 가장 먼저다');
    });
  });

  group('단독 보기의 환승역', () {
    // 옛 역 old와 지금 역 now가 한 환승역이다. 칸 1은 1985년에 없어졌다
    final network = _network(
      [_route('r1', 'l1', 1, 'a h old b now'), _route('r2', 'l1', 11, 'a h', role: 'branch'), _route('r3', 'l2', 21, 'old x')],
      ended: {'old': '1980-04-01', 'r1-0': '1985-01-01'},
      hubs: {'h': 'sh_h', 'old': 'sh_m', 'now': 'sh_m'},
    );
    final solo = soloLine(network, lineDiagram(network, 'l1', hits: const {}, today: '2026-12-01'), hits: const {});
    Map<String, int> keys({int? year, Set<String>? ridden}) => {
          for (final dot in soloHubDots(network, 'l1', solo, soloShownNodes(network, 'l1', solo, riddenNodes: ridden, year: year), year: year))
            dot.node: dot.stop.key,
        };

    test('역마다 그 노선의 점 하나이고, 연도를 켜면 그해에 서던 역만이다', () {
      expect(keys(), {'h': hubStopKey(2, 0), 'old': hubStopKey(2, 1), 'now': hubStopKey(4, 1)});
      expect(keys(year: 1970), keys());
      expect(keys(year: 1990), {'h': hubStopKey(2, 0), 'now': hubStopKey(4, 1)}, reason: '1980년에 없어진 역은 없다');
      expect([for (final dot in soloHubDots(network, 'l1', solo, {'h', 'old'})) (dot.node, dot.closed, dot.hubOpen)], [('h', false, true), ('old', true, true)]);
    });

    test('고를 칸을 좁히면 그 가운데의 점이고, 없으면 null이다', () {
      final stops = HubStops(network, ['r1-0', 'r1-1', 'r2-0']);
      final old = stops.of('h', where: (edge) => edge == 'r1-0')!;
      expect([old.key, old.closed], [hubStopKey(1, 1), true]);
      expect(stops.of('h', where: (edge) => false), isNull);
    });

    test('「승차만」은 탄 노드의 점만 남긴다', () {
      expect(keys(ridden: {'now', 'x'}).keys, {'now'});
      expect(soloShownNodes(network, 'l1', solo, riddenNodes: {'a'}), {'a'});
    });

    test('환승역의 칠은 그대로 옮기고, 두 번 드는 환승역은 탄 쪽에만 칠한다', () {
      const jr = MarkPaint(StationMark.passed, jr: StationMark.passed), other = MarkPaint(StationMark.stepped, other: StationMark.stepped);
      final dots = soloHubDots(network, 'l1', solo, solo.nodes);
      expect(soloHubPaints(dots, const StationPaints(hubs: {'sh_h': jr, 'sh_m': other, 'sh_none': jr}, platforms: {'h': jr, 'now': other})),
          {hubStopKey(2, 0): jr, hubStopKey(4, 1): other});
      expect(soloHubPaints(dots, const StationPaints(hubs: {'sh_m': other})).keys, {hubStopKey(2, 1), hubStopKey(4, 1)});
    });
  });

  group('저배율 차례', () {
    test('시종착, 환승역, 빈 자리를 나누는 역, 나머지의 차례다', () {
      final nodes = [for (var i = 0; i <= 16; i++) 's$i'];
      final network = _network([_route('r1', 'l1', 1, nodes.join(' ')), _route('r2', 'l2', 101, 's8 p'), _route('r3', 'l3', 201, 's4 q')], shinkansen: {'l2'});
      final rank = spotStopRank(network, _spot(network, const SpotLine('l1')).active);
      expect(rank.keys.toSet(), nodes.toSet());
      expect([rank['s0'], rank['s16'], rank['s8'], rank['s4']], [10, 10, 96, 98], reason: '신칸센은 3점이라 먼저다');
      expect([rank['s12'], rank['s2'], rank['s6']], [100, 101, 102], reason: '가장 넓은 자리의 가운데부터다');
      expect([rank['s1'], rank['s3'], rank['s15']], [200, 200, 200], reason: '두 역 사이의 하나는 더 나누지 않는다');
      expect(rank.values, everyElement(inInclusiveRange(10, 200)));
    });

    test('고리는 네 자리마다 노선이 가장 많은 역이 먼저다', () {
      final ring = _route('r1', 'l1', 1, 'a b c d e f g h a', closed: true);
      final network = _network([ring, _route('r2', 'l2', 101, 'b p'), _route('r3', 'l3', 201, 'g q')]);
      final rank = spotStopRank(network, _spot(network, const SpotLine('l1')).active);
      expect({for (final MapEntry(:key, :value) in rank.entries) if (value == 10) key}, {'b', 'c', 'e', 'g'});
    });

    test('일부만 서는 역은 나중이다', () {
      final r1 = _route('r1', 'l1', 1, 'a b c d e');
      final network = _network([r1, _route('r2', 'l2', 101, 'c p')], trains: [_train('t', [_path(0, [('r1', 'a', 'e')], 'a c e', isDefault: true, some: {'c'})])]);
      expect(spotStopRank(network, _spot(network, const SpotTrain('t')).active), {'a': 10, 'e': 10, 'c': 200});
    });
  });

  test('대상은 값으로 견준다', () {
    expect(const SpotTrain('t', branchIndex: 1), SpotTrain('t', branchIndex: int.parse('1')));
    expect(const SpotTrain('t'), isNot(const SpotTrain('t', branchIndex: 0)));
    expect(<SpotlightRef>{const SpotLine('x'), const SpotService('x'), const SpotTrain('x'), SpotLine('x'.toString())}, hasLength(3));
  });
}
