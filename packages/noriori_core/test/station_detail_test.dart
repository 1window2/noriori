import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

// 역 상세의 값 (DESIGN §8.4): 역 단위, 노선·계통 두 단 목록, 이웃 역 띠, 연혁, 간접환승.

NetPeriod _p(String from, [String? to]) =>
    NetPeriod.fromRow(fromLo: from, fromHi: from, toLo: to ?? DateSpan.maxDate, toHi: to ?? DateSpan.maxDate);
final _on = _p('1900-01-01');

/// 계통 하나를 역 목록으로 짧게 적는다. 칸은 이웃한 두 역 사이마다 하나다.
typedef _Line = ({String id, String line, List<String> nodes, bool closed});

Network _net(
  List<_Line> lines, {
  Map<String, NetPeriod> stops = const {},
  Map<String, NetPeriod> edges = const {},
  Map<String, NetPeriod> suspended = const {},
  Map<String, List<NetPeriod>> gaps = const {},
  Set<String> passes = const {},
  Map<String, String> groups = const {},
  Map<String, String> hubs = const {},
  List<NetService> services = const [],
  List<StationNumber> numbers = const [],
  List<NetNodeMove> moves = const [],
  List<NetWalk> walks = const [],
  List<NetTrackLink> links = const [],
  Map<String, String> types = const {},
}) {
  final nodes = {for (final line in lines) ...line.nodes};
  final edgeOf = <String, NetEdge>{};
  final routeEdges = <NetRouteEdge>[];
  final attrs = <NetAttr>[];
  final lives = <NetLife>[];
  for (final line in lines) {
    for (var i = 0; i + 1 < line.nodes.length; i++) {
      final id = '${line.nodes[i]}-${line.nodes[i + 1]}@${line.id}';
      edgeOf[id] = NetEdge(id: id, n: edgeOf.length + 1, from: line.nodes[i], to: line.nodes[i + 1], meters: 1000);
      routeEdges.add(NetRouteEdge(routeId: line.id, seq: i, edgeId: id));
      final span = edges[id] ?? _on;
      attrs.add(NetAttr(edgeId: id, lineId: line.line, operatorId: 'o', lineageId: 'g-${line.line}', carryoverGroup: 'c', period: span));
      final off = suspended[id];
      if (off == null) {
        lives.add(NetLife(edgeId: id, suspended: false, period: span));
      } else {
        lives
          ..add(NetLife(edgeId: id, suspended: false, period: NetPeriod.fromRow(fromLo: span.fromLo, fromHi: span.fromHi, toLo: off.fromLo, toHi: off.fromHi)))
          ..add(NetLife(edgeId: id, suspended: true, period: off));
        if (off.ended) lives.add(NetLife(edgeId: id, suspended: false, period: NetPeriod.fromRow(fromLo: off.toLo, fromHi: off.toHi, toLo: span.toLo, toHi: span.toHi)));
      }
    }
  }
  return Network(NetworkData(
    routes: [
      for (final line in lines)
        NetRoute(id: line.id, lineId: line.line, role: line.id == line.line.replaceFirst('l', 'r') ? 'main' : 'branch', fromNode: line.nodes.first, toNode: line.nodes.last, closed: line.closed),
    ],
    edges: edgeOf.values.toList(),
    routeEdges: routeEdges,
    stops: [
      for (final line in lines)
        for (final (i, node) in line.nodes.indexed)
          NetStop(
            routeId: line.id,
            seq: i,
            node: node,
            kmCum: null,
            isStop: !passes.contains(node),
            period: stops['$node@${line.id}'] ?? stops[node] ?? _on,
            gaps: gaps[node] ?? const [],
          ),
    ],
    attrs: attrs,
    lives: lives,
    units: const [],
    publicNodes: nodes.difference(passes),
    nodeGroups: {for (final node in nodes) node: groups[node] ?? 'g_$node'},
    lineOrder: {for (final line in lines) line.line}.toList(),
    hubs: hubs,
    services: services,
    stationNumbers: numbers,
    nodeMoves: moves,
    walks: walks,
    trackLinks: links,
    lineTypes: types,
    asOf: '2020-01-01',
  ));
}

NetService _service(String id, List<(String, String, String)> parts, {Set<String>? stops, bool closed = false}) => NetService(
      id: id,
      closed: closed,
      editions: [
        NetServiceEdition(period: _on, stops: stops, parts: [for (final (route, from, to) in parts) NetServicePart(routeId: route, from: from, to: to)]),
      ],
    );

StationNumber _number(String node, String text, {String? line, String? service, String? symbol, NetPeriod? period}) => StationNumber(
      node: node, lineId: line, serviceId: service, text: text, symbol: symbol, body: text.replaceFirst(symbol ?? '', ''), ord: 1, period: period ?? _on);

final _day = DateSpan.parse('2020-01-01');
String _side(TrackSide? side) =>
    side == null ? '|' : '${side.node}${side.suspended ? '!' : ''}${[for (final other in side.others) '+${other.node}${other.suspended ? '!' : ''}'].join()}';
String _track(StationTrack track) => '${_side(track.before)} ${_side(track.after)}';

void main() {
  group('역 단위', () {
    final net = _net(
      [
        (id: 'r1', line: 'l1', nodes: ['n_a', 'n_b'], closed: false),
        (id: 'r2', line: 'l2', nodes: ['n_x', 'n_y'], closed: false),
        (id: 'r3', line: 'l3', nodes: ['n_p', 'n_q'], closed: false),
      ],
      groups: {'n_y': 'g_n_b', 'n_p': 'g_n_a'},
      hubs: {'n_b': 'sh_n_b', 'n_x': 'sh_n_b'},
    );

    test('환승역은 어느 노드로 열어도 한 단위고, 누른 승강장을 기억한다', () {
      final byHub = stationUnitOf(net, 'sh_n_b')!, byNode = stationUnitOf(net, 'n_x')!;
      expect(byHub.nodes, {'n_b', 'n_x', 'n_y'});
      expect((byHub.key, byHub.main, byHub.platform, byHub.scope), ('sh_n_b', 'n_b', null, 'sh_n_b'));
      expect((byNode.key, byNode.main, byNode.platform), ('sh_n_b', 'n_x', 'n_x'));
      expect(byNode.nodes, byHub.nodes);
      expect(sameStationUnit(net, 'n_y', 'sh_n_b'), isTrue);
    });

    test('환승역이 아니면 역 묶음이고, 승강장은 없다', () {
      final unit = stationUnitOf(net, 'n_p')!;
      expect(unit.nodes, {'n_a', 'n_p'});
      expect((unit.key, unit.platform, unit.hub), ('g_n_a', null, null));
    });

    test('열람 전용 역은 노드 없이 열리고, 없는 노드는 null', () {
      expect(stationUnitOf(net, 'a_old')!.viewOnly, isTrue);
      expect(stationUnitOf(net, 'n_none'), isNull);
      expect(stationUnitOf(net, 'sh_none'), isNull);
    });
  });

  group('이웃 역', () {
    test('기점 쪽이 왼쪽, 끝 역은 한쪽이 없다', () {
      final net = _net([(id: 'r1', line: 'l1', nodes: ['a', 'b', 'c'], closed: false)]);
      expect(_track(lineTrack(net, {'b'}, 'l1', _day)), 'a c');
      expect(_track(lineTrack(net, {'a'}, 'l1', _day)), '| b');
      expect(_track(lineTrack(net, {'c'}, 'l1', _day)), 'b |');
    });

    test('갈라지는 역은 본선 쪽 이웃과 「외 n」, 끝난 지선은 세지 않는다', () {
      List<_Line> lines() => [
            (id: 'r1x', line: 'l1', nodes: ['b', 'x'], closed: false),
            (id: 'r1', line: 'l1', nodes: ['a', 'b', 'c'], closed: false),
          ];
      final side = lineTrack(_net(lines()), {'b'}, 'l1', _day).after!;
      expect((side.node, side.extraCount, side.isForked), ('c', 1, true));
      final closed = _net(lines(), edges: {'b-x@r1x': _p('1900-01-01', '1980-01-01')}, stops: {'b@r1x': _p('1900-01-01', '1980-01-01'), 'x': _p('1900-01-01', '1980-01-01')});
      expect(_track(lineTrack(closed, {'b'}, 'l1', _day)), 'a c');
    });

    test('그날 서지 않는 역은 건너뛰고, 옛 자리를 지나도 다음 역까지 간다', () {
      final net = _net([(id: 'r1', line: 'l1', nodes: ['a', 'old', 'b', 'c'], closed: false)], stops: {'old': _p('1900-01-01', '1973-01-01')});
      expect(_track(lineTrack(net, {'a'}, 'l1', _day)), '| b');
      expect(_track(lineTrack(net, {'a'}, 'l1', DateSpan.parse('1960-01-01'))), '| old');
    });

    test('고리는 처음 역도 양쪽이 있다', () {
      final net = _net(
        [(id: 'r1', line: 'l1', nodes: ['a', 'b', 'c', 'a'], closed: true)],
        services: [_service('s', [('r1', 'a', 'a')], closed: true)],
      );
      expect(_track(lineTrack(net, {'a'}, 'l1', _day)), 'c b');
      expect(_track(serviceTrack(net, {'a'}, 's', _day)), 'c b');
      expect(_track(serviceTrack(net, {'b'}, 's', _day)), 'a c');
    });

    test('운휴 쪽은 표시를 단다', () {
      final net = _net([(id: 'r1', line: 'l1', nodes: ['a', 'b', 'c'], closed: false)], suspended: {'b-c@r1': _p('2019-01-01')});
      expect(_track(lineTrack(net, {'b'}, 'l1', _day)), 'a c!');
    });

    test('서지 않는 자리에서 끝나는 노선은 이어지는 노선의 첫 역', () {
      final net = _net(
        [(id: 'r1', line: 'l1', nodes: ['a', 'j'], closed: false), (id: 'r2', line: 'l2', nodes: ['i', 'j', 'z'], closed: false)],
        passes: {'j'},
        links: [
          NetTrackLink(line: 'l1', route: 'r1', node: 'j', otherLine: 'l2', nextStop: 'z', reverse: true, period: _on),
          NetTrackLink(line: 'l1', route: 'r1', node: 'j', otherLine: 'l2', nextStop: 'z', period: _on),
          NetTrackLink(line: 'l1', route: 'r1', node: 'j', otherLine: 'l2', nextStop: 'i', period: _on),
        ],
      );
      expect(_track(lineTrack(net, {'a'}, 'l1', _day)), '| i');
    });

    test('계통의 띠는 그 계통이 서는 역이고, 노선과 거꾸로 적힌 계통은 뒤집는다', () {
      final net = _net(
        [(id: 'r1', line: 'l1', nodes: ['a', 'b', 'c', 'd', 'e'], closed: false)],
        services: [
          _service('rapid', [('r1', 'a', 'e')], stops: {'a', 'c', 'e'}),
          _service('back', [('r1', 'e', 'a')], stops: {'a', 'c', 'd', 'e'}),
        ],
      );
      expect(_track(serviceTrack(net, {'c'}, 'rapid', _day, lineId: 'l1')), 'a e');
      expect(_track(serviceTrack(net, {'c'}, 'back', _day, lineId: 'l1')), 'a d');
      expect(_track(serviceTrack(net, {'c'}, 'back', _day)), 'd a');
    });

    test('갈라지는 선로는 본선 쪽이 먼저고, 운휴는 갈래마다 따로다', () {
      final lines = <_Line>[
        (id: 'r1x', line: 'l1', nodes: ['b', 'x'], closed: false),
        (id: 'r1', line: 'l1', nodes: ['a', 'b', 'c'], closed: false),
        (id: 'r1y', line: 'l1', nodes: ['b', 'y'], closed: false),
      ];
      expect(_track(lineTrack(_net(lines), {'b'}, 'l1', _day)), 'a c+x+y');
      expect(_track(lineTrack(_net(lines, suspended: {'b-y@r1y': _p('2019-01-01')}), {'b'}, 'l1', _day)), 'a c+x+y!');
      // 본선이 쉬면 다니는 갈래가 곧은 선이다
      expect(_track(lineTrack(_net(lines, suspended: {'b-c@r1': _p('2019-01-01')}), {'b'}, 'l1', _day)), 'a x+c!+y');
    });

    test('순번이 본선과 거꾸로인 옛 선로가 같은 칸을 지나도 갈라지지 않는다(外房線)', () {
      final net = _net([
        (id: 'r1', line: 'l1', nodes: ['a', 'b', 'c'], closed: false),
        (id: 'r1old', line: 'l1', nodes: ['c', 'b', 'old'], closed: false),
      ], edges: {'b-old@r1old': _p('1900-01-01', '1963-04-28')});
      expect(_track(lineTrack(net, {'b'}, 'l1', _day)), 'a c');
      expect(_track(lineTrack(net, {'c'}, 'l1', _day)), 'b |');
      // 옛 선로가 다니던 날에는 옛 역이 본선의 기점 쪽에 선다
      expect(_track(lineTrack(net, {'b'}, 'l1', DateSpan.parse('1960-01-01'))), 'a+old c');
    });

    test('한 역을 두 번 지나는 계통: 왕복·가지·고리의 어귀에서 이웃은 한쪽에만 나온다', () {
      final net = _net(
        [
          (id: 'r1', line: 'l1', nodes: ['a', 'b', 'c'], closed: false),
          (id: 'r1x', line: 'l1', nodes: ['b', 'x'], closed: false),
          (id: 'r2', line: 'l2', nodes: ['c', 'd', 'e', 'c'], closed: true),
        ],
        services: [
          _service('return', [('r1', 'a', 'c'), ('r1', 'c', 'a')]),
          _service('spur', [('r1', 'a', 'b'), ('r1x', 'b', 'x'), ('r1x', 'x', 'b'), ('r1', 'b', 'c')]),
          _service('side', [('r1x', 'x', 'b'), ('r1', 'b', 'c')]),
          _service('loop', [('r1', 'b', 'c'), ('r2', 'c', 'c'), ('r1', 'c', 'b')], closed: true),
        ],
      );
      for (final line in ['l1', null]) {
        expect(_track(serviceTrack(net, {'b'}, 'return', _day, lineId: line)), 'a c');
        expect(_track(serviceTrack(net, {'c'}, 'return', _day, lineId: line)), 'b |');
        expect(_track(serviceTrack(net, {'c'}, 'loop', _day, lineId: line)), 'b d+e');
        expect(_track(serviceTrack(net, {'b'}, 'loop', _day, lineId: line)), 'c |');
        expect(_track(serviceTrack(net, {'b'}, 'side', _day, lineId: line)), 'x c');
      }
      expect(_track(serviceTrack(net, {'b'}, 'spur', _day, lineId: 'l1')), 'a x+c');
    });
  });

  group('노선 줄', () {
    // l1: a-b-c, l2: b-d-e-f. 계통은 b를 지난다
    List<_Line> lines() => [
          (id: 'r1', line: 'l1', nodes: ['a', 'b', 'c'], closed: false),
          (id: 'r2', line: 'l2', nodes: ['b', 'd', 'e', 'f'], closed: false),
        ];
    List<StationLineRow> rows(Network net, String node, {RouteMarks? marks, SameNames same = SameNames.none}) =>
        stationLineRows(net, stationUnitOf(net, node)!, _day, marks: marks ?? RouteMarks.empty, sameNamed: same);

    test('계통이 없으면 노선 줄 하나', () {
      final found = rows(_net(lines()), 'b');
      expect([for (final row in found) (row.lineId, row.header, row.merged, row.children.length)], [('l1', false, null, 0), ('l2', false, null, 0)]);
    });

    test('노선 하나에 계통 하나면 합치고 번호도 받는다. 이름이 다르면 노선으로 연다', () {
      final net = _net(lines(), services: [_service('s', [('r1', 'a', 'c')])], numbers: [_number('b', 'S2', service: 's', symbol: 'S')]);
      final row = rows(net, 'b').first;
      expect((row.merged, row.opensService, row.numbers.single.text), ('s', false, 'S2'));
      expect(_track(row.track), 'a c');
    });

    test('이름이 같은 계통이 노선을 다 덮으면 계통 화면을 열고, 띠도 계통의 것이다', () {
      // 계통은 l1을 다 지나 l2까지 간다. c에서는 법적 노선의 다음 역이 없지만 계통은 d로 이어진다
      final net = _net(
        [(id: 'r1', line: 'l1', nodes: ['a', 'b', 'c'], closed: false), (id: 'r2', line: 'l2', nodes: ['c', 'd'], closed: false)],
        services: [_service('s', [('r1', 'a', 'c'), ('r2', 'c', 'd')])],
      );
      const same = SameNames(exact: {'s': 'l1'});
      final row = rows(net, 'c', same: same).first;
      expect((row.lineId, row.merged, row.opensService, _track(row.track)), ('l1', 's', true, 'b d'));
      // 계통은 역마다 한 번만 나온다: l2 줄에는 없다
      expect(rows(net, 'c', same: same)[1].merged, isNull);
      // 노선의 한 역이라도 지나지 않으면 노선으로 연다
      final part = _net(lines(), services: [_service('s', [('r1', 'a', 'b')])]);
      expect(rows(part, 'b', same: same).first.opensService, isFalse);
    });

    test('계통은 역마다 한 번: 이름이 같은 노선 → 더 길게 달리는 노선 → 앞선 노선', () {
      final net = _net(lines(), services: [
        _service('long', [('r1', 'a', 'b'), ('r2', 'b', 'f')]),
        _service('named', [('r1', 'a', 'b'), ('r2', 'b', 'f')]),
      ]);
      final found = rows(net, 'b', same: const SameNames(exact: {'named': 'l1'}));
      expect((found[0].merged, found[1].merged), ('named', 'long'));
    });

    test('계통이 여럿이면 머리글과 아래 줄이고, 번호 없는 계통은 접지 않고 번호 있는 계통 뒤에 잇는다', () {
      NetworkData data(int bare) => _net(lines(), services: [
            _service('s1', [('r1', 'a', 'c')]),
            for (var i = 0; i < bare; i++) _service('x$i', [('r1', 'a', 'c')]),
          ], numbers: [_number('b', 'S2', service: 's1', symbol: 'S')]).data;
      for (final bare in [1, 2]) {
        final row = rows(Network(data(bare)), 'b').first;
        expect(row.header, isTrue);
        expect([for (final child in row.children) child.serviceId], ['s1', for (var i = 0; i < bare; i++) 'x$i']);
      }
    });

    test('번호 없는 계통만 둘 이상이면 노선 줄이 머리글이 되지 않는다: 新幹線의 띠와 픽토그램이 남는다', () {
      NetworkData data(int bare) => _net(lines(), services: [
            for (var i = 0; i < bare; i++) _service('x$i', [('r1', 'a', 'c')]),
          ]).data;
      final row = rows(Network(data(2)), 'b').first;
      expect((row.header, _track(row.track)), (false, 'a c'));
      expect([for (final child in row.children) child.serviceId], ['x0', 'x1']);
    });

    test('제 번호가 없는 계통은 지나는 노선의 번호를 쓴다. 다른 글자의 기호가 있는 철도 계통은 아니다', () {
      Network net({String type = 'rail'}) => _net(
            lines(),
            services: [_service('s2', [('r1', 'a', 'c')]), _service('s5', [('r1', 'a', 'c')])],
            numbers: [_number('b', 'DY01', line: 'l1', symbol: 'DY')],
            types: {'l1': type},
          );
      List<List<String>> numbers(Network net, Map<String, String> codes) => [
            for (final child in stationLineRows(net, stationUnitOf(net, 'b')!, _day, marks: RouteMarks(services: [for (final e in codes.entries) RouteMark(owner: e.key, code: e.value)])).first.children) [for (final n in child.numbers) n.text],
          ];
      expect(numbers(net(), const {}), [['DY01'], ['DY01']]);
      expect(numbers(net(), const {'s2': '2', 's5': 'JM'}), [['DY01'], <String>[]]);
      expect(numbers(net(type: 'tram'), const {'s2': '2', 's5': 'L'}), [['DY01'], ['DY01']]);
    });

    test('계통이 여럿이어도 이름이 노선과 똑같은 계통은 노선 줄에 합치고 나머지만 아래에 단다', () {
      final net = _net(
        [(id: 'r1', line: 'l1', nodes: ['a', 'b', 'c'], closed: false)],
        services: [_service('other', [('r1', 'a', 'c')]), _service('named', [('r1', 'a', 'c')]), _service('short', [('r1', 'a', 'b')])],
        numbers: [_number('b', 'Y17', service: 'named', symbol: 'Y'), _number('b', 'A11', service: 'other', symbol: 'A')],
      );
      final row = rows(net, 'b', same: const SameNames(exact: {'named': 'l1'})).single;
      expect((row.merged, row.opensService, row.header, row.numbers.single.text, _track(row.track)), ('named', true, false, 'Y17', 'a c'));
      expect([for (final s in row.children) s.serviceId], ['other', 'short']);
      // 노선을 다 덮지 않는 같은 이름의 계통도 합치되, 누르면 노선이 열린다
      final part = rows(net, 'b', same: const SameNames(exact: {'short': 'l1'})).single;
      expect((part.merged, part.opensService, part.header), ('short', false, false));
      expect([for (final s in part.children) s.serviceId], ['named', 'other']);
    });

    test('제 번호가 있는 노선은 다른 계통이 있어도 제 줄을 지킨다', () {
      final net = _net(lines(), services: [_service('other', [('r1', 'a', 'c')])], numbers: [_number('b', 'E2', line: 'l1', symbol: 'E')]);
      final row = rows(net, 'b').first;
      expect((row.header, row.merged, row.numbers.single.text, row.children.single.serviceId), (false, null, 'E2', 'other'));
      expect(_track(row.track), 'a c');
    });

    test('같은 기호 그림을 쓰는 계통은 다른 계통에만 적힌 번호를 함께 쓴다', () {
      const emblem = LineEmblem(id: 'A', show: EmblemShow.vector, vector: 'a');
      final net = _net(lines(), services: [_service('s1', [('r1', 'a', 'b')]), _service('s2', [('r1', 'b', 'c')])], numbers: [_number('b', 'A31', service: 's1', symbol: 'A')]);
      final marks = RouteMarks(services: const [RouteMark(owner: 's1', code: 'A', emblem: emblem), RouteMark(owner: 's2', code: 'A', emblem: emblem)]);
      final row = rows(net, 'b', marks: marks).first;
      expect([for (final s in row.children) for (final n in s.numbers) (s.serviceId, n.text)], [('s1', 'A31'), ('s2', 'A31')]);
    });

    test('누른 승강장의 노선이 먼저다', () {
      final net = _net(
        [(id: 'r1', line: 'l1', nodes: ['a', 'b'], closed: false), (id: 'r2', line: 'l2', nodes: ['b2', 'd'], closed: false)],
        hubs: {'b': 'sh_b', 'b2': 'sh_b'},
        numbers: [_number('b', 'A1', line: 'l1', symbol: 'A'), _number('b2', 'B1', line: 'l2', symbol: 'B')],
      );
      final unit = stationUnitOf(net, 'b2')!;
      final found = stationLineRows(net, unit, _day, marks: RouteMarks.empty);
      expect([for (final row in found) (row.lineId, row.here)], [('l2', true), ('l1', false)]);
      expect([for (final n in stationHeaderNumbers(net, unit, found, _day).numbers) n.text], ['B1', 'A1']);
      final hub = stationUnitOf(net, 'sh_b')!;
      expect([for (final row in stationLineRows(net, hub, _day, marks: RouteMarks.empty)) row.lineId], ['l1', 'l2']);
    });

    test('머리글은 JR-가 붙는 번호를 앞에 모으고, 그 안과 밖의 차례는 노선 줄 그대로다', () {
      final ids = ['r1', 'r2', 'r3', 'r4'];
      StationNumber number(String node, String text, String line, {String? lead}) =>
          StationNumber(node: node, lineId: line, text: text, lead: lead, symbol: 'A', body: text.substring(text.length - 2), ord: 1, period: _p('1900-01-01'));
      final net = _net(
        [for (final (i, id) in ids.indexed) (id: id, line: 'l$i', nodes: ['b$i', 'c$i'], closed: false)],
        hubs: {for (var i = 0; i < ids.length; i++) 'b$i': 'sh_b'},
        numbers: [number('b0', 'A01', 'l0'), number('b1', 'JR-A31', 'l1', lead: 'JR'), number('b2', 'A11', 'l2'), number('b3', 'JR-A02', 'l3', lead: 'JR')],
      );
      final unit = stationUnitOf(net, 'sh_b')!;
      final found = stationLineRows(net, unit, _day, marks: RouteMarks.empty);
      expect([for (final row in found) row.lineId], ['l0', 'l1', 'l2', 'l3']);
      final head = stationHeaderNumbers(net, unit, found, _day);
      expect(head.former, isFalse);
      expect([for (final n in head.numbers) n.text], ['JR-A31', 'JR-A02', 'A01', 'A11']);
    });

    test('폐선은 마지막 날의 이웃과 옛 번호, 폐역의 머리글은 옛 번호', () {
      final gone = _p('1900-01-01', '2000-04-01');
      final net = _net(
        [(id: 'r1', line: 'l1', nodes: ['a', 'b', 'c'], closed: false)],
        stops: {'a': gone, 'b': gone, 'c': gone},
        edges: {'a-b@r1': gone, 'b-c@r1': gone},
        numbers: [_number('b', '02', line: 'l1', period: _p('1990-01-01', '2000-04-01')), _number('b', '2', line: 'l1', period: _p('1980-01-01', '1990-01-01'))],
      );
      final unit = stationUnitOf(net, 'b')!;
      final found = stationLineRows(net, unit, _day, marks: RouteMarks.empty);
      expect((found.single.line.kind, found.single.lastDay, _track(found.single.track)), (StationLineKind.closed, '2000-03-31', 'a c'));
      final head = stationHeaderNumbers(net, unit, found, _day);
      expect((head.former, head.numbers.single.text), (true, '02'));
      expect(stationStatusOf(net, unit, found, _day), StationStatus.closed);
    });

    test('개업 전과 운휴', () {
      final soon = _p('2030-01-01');
      final net = _net([(id: 'r1', line: 'l1', nodes: ['a', 'b'], closed: false)], stops: {'a': soon, 'b': soon}, edges: {'a-b@r1': soon});
      final unit = stationUnitOf(net, 'a')!;
      expect(stationStatusOf(net, unit, stationLineRows(net, unit, _day, marks: RouteMarks.empty), _day), StationStatus.before);
      final off = _net([(id: 'r1', line: 'l1', nodes: ['a', 'b'], closed: false)], suspended: {'a-b@r1': _p('2019-01-01')});
      final paused = stationUnitOf(off, 'a')!;
      expect(stationStatusOf(off, paused, stationLineRows(off, paused, _day, marks: RouteMarks.empty), _day), StationStatus.suspended);
    });

    test('보이는 이름이 겹치는 노선', () {
      expect(linesSharingName(['a', 'b', 'c'], (id) => const {'a': '본선', 'b': '본선', 'c': '지선'}[id]), {'a', 'b'});
    });
  });

  group('간접환승', () {
    test('route_link 환승만, 도보환승(walk_pair)·선로가 이어진 쌍·같은 환승역은 뺀다', () {
      final net = _net(
        [for (final n in ['a', 'b', 'c', 'd', 'e']) (id: 'r$n', line: 'l$n', nodes: [n, '${n}9'], closed: false)],
        hubs: {'a': 'sh_a', 'e': 'sh_a'},
        walks: [
          NetWalk(from: 'a', to: 'b', period: _on, meters: 300),
          NetWalk(from: 'c', to: 'a', period: _on, meters: 100),
          NetWalk(from: 'a', to: 'd', period: _on, meters: 50, minutes: 3, kind: TransferKind.walk),
          NetWalk(from: 'a', to: 'e', period: _on, meters: 10),
        ],
      );
      final unit = stationUnitOf(net, 'sh_a')!;
      expect([for (final t in stationTransfers(net, unit, _day)) (t.node, t.meters)], [('c', 100), ('b', 300)]);
    });

    test('끝난 환승은 그날 없다', () {
      final net = _net(
        [for (final n in ['a', 'b']) (id: 'r$n', line: 'l$n', nodes: [n, '${n}9'], closed: false)],
        walks: [NetWalk(from: 'a', to: 'b', period: _p('1950-01-01', '1990-01-01'))],
      );
      expect(stationTransfers(net, stationUnitOf(net, 'a')!, _day), isEmpty);
      expect(stationTransfers(net, stationUnitOf(net, 'a')!, DateSpan.parse('1970-01-01')), hasLength(1));
    });
  });

  group('연혁', () {
    List<String> of(Network net, String id, {StationNameRows names = const {}}) => [
          for (final row in stationHistory(net, stationUnitOf(net, id)!, names: names))
            '${row.lo}${row.exact ? '' : '~${row.hi}'} ${row.precision.name}: ${[
              for (final e in row.events)
                '${e.kind.name}${e.from == null ? '' : ' ${e.from}→${e.to}'}${e.other == null ? '' : ' ${e.other}'}${e.lastDay == null ? '' : ' (${e.lastDay})'}',
            ].join(', ')}',
        ];

    test('두 번 옮긴 역은 처음 연 날까지 거슬러 올라가고, 다른 단위의 옛 역만 잇는다', () {
      final net = _net(
        [(id: 'r1', line: 'l1', nodes: ['z', 'x1', 'x2', 'x3'], closed: false)],
        stops: {'x1': _p('1910-04-15', '1966-03-01'), 'x2': _p('1966-03-01', '1999-04-01'), 'x3': _p('1999-04-01')},
        groups: {'x2': 'g_x', 'x3': 'g_x'},
        moves: const [
          NetNodeMove(oldNode: 'x1', newNode: 'x2', lo: '1966-03-01', hi: '1966-03-01'),
          NetNodeMove(oldNode: 'x2', newNode: 'x3', lo: '1999-04-01', hi: '1999-04-01'),
        ],
      );
      expect(of(net, 'x3'), [
        '1910-04-15 exactDay: opened',
        '1966-03-01 exactDay: moved x1',
        '1999-04-01 exactDay: moved',
      ]);
      // 옛 역에서는 옮겨 간 역으로 잇는다
      expect(of(net, 'x1'), ['1910-04-15 exactDay: opened', '1966-03-01 closure: closed (1966-02-28), movedAway x2']);
      expect(stationHistoryNodes(net, stationUnitOf(net, 'x3')!), {'x1', 'x2', 'x3'});
    });

    test('이름·번호가 바뀐 날은 한 줄로 모으고, 표시용 머리글은 떼고 견준다', () {
      final net = _net(
        [(id: 'r1', line: 'l1', nodes: ['a', 'b'], closed: false)],
        numbers: [_number('b', '06', line: 'l1', period: _p('2000-01-01', '2012-10-01')), _number('b', 'M07', line: 'l1', symbol: 'M', period: _p('2012-10-01'))],
      );
      final names = <String, Map<String, List<NameRow>>>{
        'b': {
          'ja': [
            NameRow(text: '（臨）中', period: _p('1920-01-01', '1930-01-01')),
            NameRow(text: '中', period: _p('1930-01-01', '2012-10-01')),
            const NameRow(text: '新'),
          ],
        },
      };
      expect(of(net, 'b', names: names), ['1900-01-01 exactDay: opened', '2012-10-01 exactDay: renamed 中→新, renumbered 06→M07']);
    });

    test('신호장이 된 역은 폐지가 아니라 신호장', () {
      final net = _net([(id: 'r1', line: 'l1', nodes: ['a', 'b', 'c'], closed: false)], stops: {'b': _p('1930-01-01', '2022-03-12')});
      final names = <String, Map<String, List<NameRow>>>{
        'b': {
          'ja': [NameRow(text: '石谷', period: _p('1930-01-01', '2022-03-12')), const NameRow(text: '石谷信号場')],
        },
      };
      expect(of(net, 'b', names: names), ['1930-01-01 exactDay: opened', '2022-03-12 exactDay: downgraded']);
    });

    test('날짜의 정밀도: 하루는 고리, 해·범위는 세로 알약, 폐지는 차막이', () {
      const range = NetPeriod.fromRow(fromLo: '1920-01-01', fromHi: '1920-12-31', toLo: '1970-05-01', toHi: '1970-05-01');
      final net = _net([(id: 'r1', line: 'l1', nodes: ['a', 'b'], closed: false)], stops: {'b': range});
      expect(of(net, 'b'), ['1920-01-01~1920-12-31 approxOrRange: opened', '1970-05-01 closure: closed (1970-04-30)']);
    });

    test('운휴와 재개: 닿는 칸이 모두 쉰 때와 정차 공백. 한쪽만 쉬면 역은 쉬지 않았다', () {
      List<_Line> lines() => [(id: 'r1', line: 'l1', nodes: ['a', 'b', 'c'], closed: false)];
      final off = _p('2011-03-11', '2017-04-01');
      final both = _net(lines(), suspended: {'a-b@r1': off, 'b-c@r1': off});
      expect(of(both, 'b'), ['1900-01-01 exactDay: opened', '2011-03-11 exactDay: suspended', '2017-04-01 exactDay: resumed']);
      expect(of(_net(lines(), suspended: {'a-b@r1': off}), 'b'), ['1900-01-01 exactDay: opened']);
      expect(of(_net(lines(), gaps: {'b': [_p('1944-01-01', '1995-01-01')]}), 'b'),
          ['1900-01-01 exactDay: opened', '1944-01-01 exactDay: suspended', '1995-01-01 exactDay: resumed']);
    });

    test('환승역은 노선마다 연 날에 노선을 붙이고, 한 노선만 닫힌 것은 역의 폐지가 아니다', () {
      final net = _net(
        [(id: 'r1', line: 'l1', nodes: ['a', 'b'], closed: false), (id: 'r2', line: 'l2', nodes: ['b2', 'd'], closed: false)],
        hubs: {'b': 'sh_b', 'b2': 'sh_b'},
        stops: {'b2': _p('1950-01-01', '1980-01-01'), 'd': _p('1950-01-01', '1980-01-01')},
      );
      final rows = stationHistory(net, stationUnitOf(net, 'sh_b')!);
      expect([for (final row in rows) (row.lo, row.events.single.kind, row.events.single.lines.join(), row.precision)], [
        ('1900-01-01', StationEventKind.opened, 'l1', StationEventPrecision.exactDay),
        ('1950-01-01', StationEventKind.opened, 'l2', StationEventPrecision.exactDay),
        ('1980-01-01', StationEventKind.closed, 'l2', StationEventPrecision.exactDay),
      ]);
    });

    List<(String, String)> starts(Network net, String id) => [
          for (final row in stationHistory(net, stationUnitOf(net, id)!))
            for (final e in row.events)
              if (e.kind == StationEventKind.opened) (row.lo, [...e.lines, ...e.services].join('·')),
        ];

    test('한 노드에 나중에 들어온 노선은 저마다 적고, 같은 날이면 한 줄로 모은다', () {
      final net = _net([
        (id: 'r1', line: 'l1', nodes: ['a', 'b'], closed: false),
        (id: 'r2', line: 'l2', nodes: ['b', 'c'], closed: false),
        (id: 'r3', line: 'l3', nodes: ['b', 'd'], closed: false),
        (id: 'r4', line: 'l4', nodes: ['b', 'e'], closed: false),
      ], stops: {'b@r2': _p('1950-01-01'), 'b@r3': _p('1980-01-01'), 'b@r4': _p('1980-01-01')});
      expect(starts(net, 'b'), [('1900-01-01', ''), ('1950-01-01', 'l2'), ('1980-01-01', 'l3·l4')]);
    });

    test('같은 노선이 계통만 갈아타거나 자리만 옮긴 날은 노선의 시작이 아니다', () {
      final net = _net(
        [
          (id: 'r1', line: 'l1', nodes: ['a', 'b'], closed: false),
          (id: 'r1x', line: 'l1', nodes: ['b', 'c'], closed: false),
          (id: 'r2', line: 'l2', nodes: ['p', 'q'], closed: false),
          (id: 'r2x', line: 'l2', nodes: ['p2', 'q'], closed: false),
        ],
        hubs: {'b': 'sh_b', 'p': 'sh_b', 'p2': 'sh_b'},
        stops: {'b@r1x': _p('1950-01-01'), 'p': _p('1920-01-01', '1970-01-01'), 'p2': _p('1970-01-01')},
      );
      expect(starts(net, 'sh_b'), [('1900-01-01', 'l1'), ('1920-01-01', 'l2')]);
    });

    test('노선이 이미 서는 역에 새 승강장으로 난 갈래는 그날 생긴 운행 계통으로 적는다', () {
      final net = _net(
        [(id: 'r1', line: 'l1', nodes: ['b', 'c'], closed: false), (id: 'r1x', line: 'l1', nodes: ['b2', 'c'], closed: false)],
        hubs: {'b': 'sh_b', 'b2': 'sh_b'},
        stops: {'b2': _p('1978-10-31')},
        services: [
          NetService(id: 's_new', closed: false, editions: [NetServiceEdition(period: _p('1978-10-31'), parts: const [NetServicePart(routeId: 'r1x', from: 'b2', to: 'c')])]),
          _service('s_old', [('r1', 'b', 'c')]),
        ],
      );
      expect(starts(net, 'sh_b'), [('1900-01-01', ''), ('1978-10-31', 's_new')]);
    });

    test('열람 전용 역은 연 날과 닫은 날', () {
      expect([for (final row in archiveHistory(_p('1903-06-28', '1904-07-18'))) row.events.single.kind], [StationEventKind.opened, StationEventKind.closed]);
      expect(archiveHistory(const NetPeriod.fromRow(fromLo: NetPeriod.minDate, fromHi: NetPeriod.minDate, toLo: '1908-05-01', toHi: '1908-05-01')), hasLength(1));
    });
  });
}
