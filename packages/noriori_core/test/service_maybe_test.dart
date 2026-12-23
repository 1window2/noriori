import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

// 그날 다녔는지 확실하지 않은 운행 계통 (판의 시작·끝이 범위 날짜). 고를 거리로만 나오고 이름·배지·색·경계 판정·후보 차례를 바꾸지 않는다.

const _always = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);

NetPeriod _p(String fromLo, String fromHi, String toLo, String toHi) =>
    NetPeriod.fromRow(fromLo: fromLo, fromHi: fromHi, toLo: toLo, toHi: toHi);

/// 1950~1959년 사이에 시작해 1965~1970년 사이에 끝난 판. 1959-12-31~1964-12-31은 확실하다.
final _ranged = _p('1950-01-01', '1959-12-31', '1965-01-01', '1970-01-01');

/// 노선 l1(a-b-j)과 l2(j2-c-d). j와 j2는 같은 역(g_j), k는 l1 위의 서지 않는 분기점이고 l3(k-e)이 갈라진다.
Network _network(List<NetService> services, {String? rebuilt}) {
  const lines = [
    ('r1', 'l1', ['a', 'b', 'k', 'j']),
    ('r2', 'l2', ['j2', 'c', 'd']),
    ('r3', 'l3', ['k', 'e']),
  ];
  final edges = <NetEdge>[];
  final routeEdges = <NetRouteEdge>[];
  final stops = <NetStop>[];
  final attrs = <NetAttr>[];
  final lives = <NetLife>[];
  for (final (route, line, nodes) in lines) {
    for (final (seq, node) in nodes.indexed) {
      stops.add(NetStop(routeId: route, seq: seq, node: node, kmCum: null, isStop: node != 'k', period: _always));
      if (seq + 1 == nodes.length) continue;
      final id = '${route}_$seq';
      edges.add(NetEdge(id: id, n: edges.length + 1, from: node, to: nodes[seq + 1], meters: 1000));
      routeEdges.add(NetRouteEdge(routeId: route, seq: seq, edgeId: id));
      attrs.add(NetAttr(edgeId: id, lineId: line, operatorId: 'o', lineageId: 'lg', carryoverGroup: 'c', period: _always));
      if (rebuilt != null && id == 'r1_1') {
        // 가운데 칸만 [rebuilt]에 새로 열렸고, 그 앞 100년은 닫혀 있었다. 그 뒤의 운휴는 선로의 변화가 아니다
        lives
          ..add(NetLife(edgeId: id, suspended: false, period: _p('1880-01-01', '1880-01-01', '1890-01-01', '1890-01-01')))
          ..add(NetLife(edgeId: id, suspended: false, period: _p(rebuilt, rebuilt, '2015-01-01', '2015-01-01')))
          ..add(NetLife(edgeId: id, suspended: true, period: _p('2015-01-01', '2015-01-01', DateSpan.maxDate, DateSpan.maxDate)));
        continue;
      }
      lives.add(NetLife(edgeId: id, suspended: false, period: _always));
    }
  }
  return Network(NetworkData(
    routes: [
      for (final (route, line, nodes) in lines)
        NetRoute(id: route, lineId: line, role: 'main', fromNode: nodes.first, toNode: nodes.last, closed: false),
    ],
    edges: edges,
    routeEdges: routeEdges,
    stops: stops,
    attrs: attrs,
    lives: lives,
    units: const [],
    publicNodes: const {'a', 'b', 'j', 'j2', 'c', 'd', 'e'},
    nodeGroups: const {'j': 'g_j', 'j2': 'g_j'},
    services: services,
  ));
}

NetService _service(String id, List<(NetPeriod, List<(String, String, String)>)> editions) => NetService(
      id: id,
      closed: false,
      editions: [
        for (final (period, parts) in editions)
          NetServiceEdition(period: period, parts: [for (final (route, from, to) in parts) NetServicePart(routeId: route, from: from, to: to)]),
      ],
    );

JourneyLeg _leg(String line, String route, String from, String to) =>
    JourneyLeg(lineId: line, routeId: route, from: from, to: to, meters: 1000);

SelectorLink _link(String line, int seq, String kind, {String? otherNode, String? nextStop}) =>
    SelectorLink(
        seq: seq, otherLineId: line, otherRouteId: null, kind: kind, otherNode: otherNode, nextStop: nextStop, validFromLo: '1900-01-01', validToHi: DateSpan.maxDate);

void main() {
  const through = [('r1', 'a', 'j'), ('r2', 'j2', 'd')];
  final a = _leg('l1', 'r1', 'a', 'j');
  final b = _leg('l2', 'r2', 'j2', 'd');
  final maybeDay = DateSpan.parse('1955-05-01');
  final sureDay = DateSpan.parse('1962-05-01');
  // l1은 a–j가 한 색이다
  LineHues hues([int? service]) => LineHues(
        lines: const [LineHue(lineId: 'l1', routeId: 'r1', from: 'a', to: 'j', color: 0x111111)],
        services: [if (service != null) OwnHue('s', service)],
        seqs: const {
          'r1': {'a': [0], 'b': [1], 'k': [2], 'j': [3]},
        },
      );
  final marks = RouteMarks(
    services: const [RouteMark(owner: 's', code: 'S')],
    hues: hues(0x00ff00),
  );

  Journey ride(DateSpan? day, [List<JourneyLeg>? legs]) => Journey(legs ?? [a, b], day: day, dated: day != null, edges: const []);

  List<BoundaryCall> judge(Network network, Journey journey, {List<SelectorLink> links = const []}) => [
        for (var i = 0; i + 1 < journey.legs.length; i++)
          judgeBoundary(network, journey.legs[i], journey.legs[i + 1], linksA: links, linksB: const [], day: journey.day),
      ];

  group('surelyCovered', () {
    test('범위 날짜에 걸치면 확실하지 않다', () {
      expect(surelyCovered(maybeDay, [_ranged]), isFalse);
      expect(surelyCovered(sureDay, [_ranged]), isTrue);
      expect(surelyCovered(DateSpan.parse('1967-01-01'), [_ranged]), isFalse);
      expect(surelyCovered(null, [_ranged]), isTrue);
      expect(surelyCovered(null, const []), isFalse);
      // 확실히 다닌 날이 하루도 없는 판(표 시점만 앎)은 날짜를 몰라도 확실하지 않다
      expect(surelyCovered(null, [_p('1944-06-01', '1959-12-31', '1959-01-02', '1963-05-12')]), isFalse);
    });

    test('하루에 바뀐 이웃 판은 이어 본다. 바뀐 날이 범위면 그 사이는 확실하지 않다', () {
      final first = _p('1950-01-01', '1950-01-01', '1961-08-01', '1963-06-20');
      final next = _p('1961-08-01', '1963-06-20', '1970-01-01', '1970-01-01');
      expect(surelyCovered(DateSpan.parse('1962-01-01'), [first, next]), isFalse);
      // 해만 아는 탑승일이 판이 바뀐 해에 걸쳐도 둘을 이으면 확실하다
      expect(surelyCovered(DateSpan.parse('1986-XX-XX'),
          [_p('1980-01-01', '1980-01-01', '1986-03-03', '1986-03-03'), _p('1986-03-03', '1986-03-03', '1990-01-01', '1990-01-01')]), isTrue);
    });
  });

  test('판 고르기: 확실한 판이 먼저, 없으면 그날일 수 있는 가장 늦은 판', () {
    final service = _service('s', [
      (_p('1950-01-01', '1950-01-01', '1961-01-01', '1965-01-01'), const [('r1', 'a', 'b')]),
      (_p('1955-01-01', '1965-01-01', '1970-01-01', '1970-01-01'), const [('r1', 'a', 'j')]),
    ]);
    final splitter = ServiceSplitter(_network([service]));
    expect(splitter.edition(service, DateSpan.parse('1958-01-01')), same(service.editions.first));
    expect(splitter.edition(service, DateSpan.parse('1963-01-01')), same(service.editions.last));
    expect(splitter.possible(service, DateSpan.parse('1963-01-01')), hasLength(2));
    expect(splitter.usable(service, DateSpan.parse('1949-01-01')), isFalse);
  });

  group('「운행 시기 불확실」을 적는 날', () {
    // 2024-06-01에 다닌 것은 확실하지만 언제 시작했는지는 자료가 말하지 않는 판
    final open = _p(NetPeriod.minDate, '2024-06-01', DateSpan.maxDate, DateSpan.maxDate);
    ServiceOption option(String date, {NetPeriod? period, String? rebuilt}) {
      final network = _network([
        _service('s', [(period ?? open, const [('r1', 'a', 'b'), ('r1', 'b', 'j')])]),
      ], rebuilt: rebuilt);
      final journey = ride(DateSpan.parse(date), [_leg('l1', 'r1', 'a', 'b')]);
      if (date.compareTo('2024') < 0) {
        final shown = legMarks(network, journey, const [], marks: marks).single;
        expect((shown.serviceId, shown.code), (null, null), reason: '이름과 배지는 이 규칙과 상관없다');
      }
      return serviceOptions(network, journey, const [], leg: 0, alighted: const []).single;
    }

    test('지금도 다니고 시작의 하한이 없는 판은 1987-04-01부터 적지 않는다', () {
      expect((option('1987-04-01').maybe, option('1987-04-01').unsettled), (true, false));
      expect((option('1987-03-31').maybe, option('1987-03-31').unsettled), (true, true));
      expect((option('2024-07-01').maybe, option('2024-07-01').unsettled), (false, false));
      // 해만 아는 탑승일은 그해 첫날로 본다
      expect(option('1987-XX-XX').unsettled, isTrue);
      expect(option('1988-XX-XX').unsettled, isFalse);
    });

    test('경로의 선로가 나중에 바뀌었으면 그날부터다. 운휴는 바뀐 것이 아니다', () {
      expect(option('2004-12-31', rebuilt: '2005-01-01').unsettled, isTrue);
      expect(option('2005-01-01', rebuilt: '2005-01-01').unsettled, isFalse);
    });

    test('시작의 하한이 있거나 끝난 판은 그대로 적는다', () {
      expect(option('2005-01-01', period: _p('2000-01-01', '2024-06-01', DateSpan.maxDate, DateSpan.maxDate)).unsettled, isTrue);
      expect(option('2005-01-01', period: _p(NetPeriod.minDate, '2024-06-01', '2025-01-01', '2025-01-01')).unsettled, isTrue);
    });
  });

  group('법적 노선을 되풀이하는 계통', () {
    // s: l1 전체를 다니는 「一線（a–j）」, t: l1에서 l2로 이어지는 「一線（a–d）」
    final network = _network([
      _service('s', [(_always, const [('r1', 'a', 'j')])]),
      _service('t', [(_always, through)]),
    ]);
    SameNames names([String s = '一線（a–j）', String t = '一線（a～d）']) =>
        sameNamedServices(network, serviceName: (id) => {'s': s, 't': t}[id], lineName: (id) => const {'l1': '一線', 'l2': '二線'}[id]);
    List<String> offered(Journey journey, {SameNames? same, RouteMarks? marks}) {
      final calls = judge(network, journey);
      final options = serviceOptions(network, journey, calls,
          leg: 0, alighted: [for (final _ in calls) true], sameNamed: same ?? names(), marks: marks);
      final listed = legMarks(network, journey, calls, sameNamed: same ?? names(), marks: marks).first.options;
      expect(listed, unorderedEquals([for (final o in options) o.serviceId]));
      return listed;
    }

    test('구간 괄호를 떼면 이름이 같은 계통을 찾는다', () {
      expect(names().bare, {'s': 'l1', 't': 'l1'});
      expect(names('一線').exact, {'s': 'l1'});
      expect(names('一線').bare, {'t': 'l1'});
      expect(names('一線（旧線）').bare, {'t': 'l1'}, reason: '구간이 아닌 괄호는 떼지 않는다');
    });

    test('그 노선만 타면 고를 거리에서 빼고, 다른 노선으로 이어지면 남긴다', () {
      expect(offered(ride(sureDay, [a])), isEmpty);
      expect(offered(ride(sureDay)), ['t']);
      expect(offered(ride(sureDay, [a]), same: SameNames.none), ['s', 't']);
    });

    test('제 기호나 색이 있으면 남긴다. 노선과 같은 색뿐이면 뺀다', () {
      RouteMarks rows({String? code, int? color}) => RouteMarks(services: [if (code != null) RouteMark(owner: 's', code: code)], hues: hues(color));
      expect(offered(ride(sureDay, [a]), marks: rows(code: 'S')), ['s']);
      expect(offered(ride(sureDay, [a]), marks: rows(color: 0x00ff00)), ['s']);
      expect(offered(ride(sureDay, [a]), marks: rows(color: 0x111111)), isEmpty);
    });
  });

  group('구간 표시', () {
    final network = _network([
      _service('s', [(_ranged, through)]),
    ]);

    test('그날일 수만 있는 계통: 고를 거리에는 있고, 자동 이름·배지·계통 색은 없다', () {
      final journey = ride(maybeDay);
      final calls = judge(network, journey, links: [_link('l2', 3, 'continue', nextStop: 'c')]);
      final shown = legMarks(network, journey, calls, marks: marks);
      expect([for (final m in shown) m.serviceId], [null, null]);
      expect([for (final m in shown) m.source], everyElement(LegMarkSource.legal));
      expect([for (final m in shown) m.code], [null, null]);
      expect([for (final m in shown) m.color], [0x111111, null]);
      expect([for (final m in shown) m.options], everyElement(['s']));
      expect([for (final m in shown) m.pickable], everyElement(isTrue));
      final option = serviceOptions(network, journey, calls, leg: 0, alighted: const [true], marks: marks).single;
      expect((option.serviceId, option.maybe, option.reachFrom, option.reachTo, option.color), ('s', true, 0, 1, 0x00ff00));
    });

    test('고르면 고른 계통으로 두 구간이 함께 보인다', () {
      final journey = ride(maybeDay);
      final calls = judge(network, journey, links: [_link('l2', 3, 'continue', nextStop: 'c')]);
      final pick = pickLegService(network, journey, calls, leg: 0, serviceId: 's', alighted: const [true]);
      expect(pick.picks, ['s', 's']);
      expect(pick.boundaries, {0: false});
      final shown = legMarks(network, journey, calls, alighted: const [false], picks: pick.picks, marks: marks);
      expect([for (final m in shown) (m.serviceId, m.source, m.code)], everyElement(('s', LegMarkSource.picked, 'S')));
      expect({for (final m in shown) m.run}, hasLength(1));
    });

    test('확실한 날에는 저절로 이름이 붙고 배지도 난다', () {
      final journey = ride(sureDay);
      final calls = judge(network, journey);
      expect(calls.single.kind, BoundaryKind.service);
      final shown = legMarks(network, journey, calls, marks: marks);
      expect([for (final m in shown) (m.serviceId, m.source, m.code)], everyElement(('s', LegMarkSource.auto, 'S')));
      expect(serviceOptions(network, journey, calls, leg: 0, alighted: const [true]).single.maybe, isFalse);
    });

    test('그날일 수만 있는 계통은 확실한 계통의 자동 이름을 막지 않는다', () {
      final both = _network([
        _service('s', [(_ranged, through)]),
        _service('t', [(_always, through)]),
      ]);
      final journey = ride(maybeDay);
      final shown = legMarks(both, journey, judge(both, journey), marks: marks);
      expect([for (final m in shown) m.serviceId], ['t', 't']);
      expect([for (final m in shown) m.options], everyElement(['s', 't']));
    });

    test('노선과 이름이 같은 계통도 그날 다닌 것이 확실할 때만 노선을 대신한다: 확실하지 않으면 기호도 자동 이름도 바뀌지 않는다', () {
      const same = SameNames(exact: {'s': 'l1'});
      final named = _network([
        _service('s', [(_ranged, const [('r1', 'a', 'j')])]),
        _service('t', [(_always, const [('r1', 'a', 'j')])]),
      ]);
      LegMark shown(DateSpan day) => legMarks(named, ride(day, [a]), const [], marks: marks, sameNamed: same).single;
      expect((shown(sureDay).serviceId, shown(sureDay).code), (null, 'S'));
      expect((shown(maybeDay).serviceId, shown(maybeDay).code), (null, null));
    });
  });

  group('경계', () {
    final network = _network([
      _service('s', [(_ranged, through)]),
    ]);

    test('그날일 수만 있는 이음은 판정을 바꾸지 않고 그 사실만 적는다', () {
      for (final (links, kind, joinable) in [
        ([_link('l2', 3, 'continue', nextStop: 'c')], BoundaryKind.through, true),
        (const <SelectorLink>[], BoundaryKind.walk, false),
      ]) {
        final call = judgeBoundary(network, a, b, linksA: links, linksB: const [], day: maybeDay);
        expect((call.kind, call.byService, call.joined, call.joinable), (kind, Sure.maybe, false, joinable));
        expect(call.kind, judgeTrack(network, a, b, linksA: links, linksB: const [], day: maybeDay));
      }
      final sure = judgeBoundary(network, a, b, linksA: const [], linksB: const [], day: sureDay);
      expect((sure.kind, sure.byService, sure.joined), (BoundaryKind.service, Sure.yes, true));
    });

    test('같은 역 묶음의 다른 노드: 상대 노드가 빈 연결은 다음 정차역까지 맞을 때만 직통 근거다', () {
      final bare = _network(const []);
      BoundaryKind kind(SelectorLink link) => judgeBoundary(bare, a, b, linksA: [link], linksB: const [], day: sureDay).kind;
      expect(kind(_link('l2', 3, 'continue', nextStop: 'c')), BoundaryKind.through);
      expect(kind(_link('l2', 3, 'continue', nextStop: 'x')), BoundaryKind.walk);
      expect(kind(_link('l2', 3, 'continue')), BoundaryKind.walk);
      expect(kind(_link('l2', 3, 'continue', otherNode: 'j2')), BoundaryKind.through);
      expect(kind(_link('l2', 3, 'continue', otherNode: 'x')), BoundaryKind.walk);
      expect(kind(_link('l2', 3, 'transfer')), BoundaryKind.walk);
    });

    test('서지 않는 분기점을 지나는 계통: 통과 고정(P) 그대로, 이름은 이어진다', () {
      final branch = _network([
        _service('s', [(_always, const [('r1', 'a', 'k'), ('r3', 'k', 'e')])]),
      ]);
      final journey = ride(sureDay, [_leg('l1', 'r1', 'a', 'k'), _leg('l3', 'r3', 'k', 'e')]);
      final calls = judge(branch, journey);
      expect((calls.single.kind, calls.single.toggle, calls.single.byService, calls.single.joined), (BoundaryKind.passed, false, Sure.yes, true));
      final shown = legMarks(branch, journey, calls, marks: marks);
      expect([for (final m in shown) (m.serviceId, m.source)], everyElement(('s', LegMarkSource.auto)));
      expect({for (final m in shown) m.run}, hasLength(1));
    });
  });

  test('역 배지: 그날 선 것이 확실한 계통만', () {
    final network = _network([
      _service('s', [(_ranged, through)]),
    ]);
    expect(stationServices(network, 'b', 'l1', day: maybeDay), isEmpty);
    expect(stationServices(network, 'b', 'l1', day: sureDay), ['s']);
    expect(stationServices(network, 'j', 'l2', day: sureDay), ['s'], reason: '같은 역의 다른 노드에서 시작하는 부분');
  });

  test('선로 연결로 다른 역에 곧장 넘어가는 계통은 그 사이를 구간으로 만들지 않는다', () {
    // l1의 j에서 l2의 c로 곧장 들어간다(伊予鉄 6号線의 꼴)
    final service = _service('s', [(_always, const [('r1', 'a', 'j'), ('r2', 'c', 'd')])]);
    final splitter = ServiceSplitter(_network([service]));
    for (final day in [sureDay, null]) {
      final stops = splitter.stops(service, day);
      expect([for (final s in stops) s.node], ['a', 'b', 'j', 'c', 'd']);
      expect([for (final s in stops) s.jumped], [false, false, false, true, false]);
      List<(String, String, String)> legs(ServiceStop from, ServiceStop to) => [
            for (final leg in splitter.legs(service, stops, from, to, date: day, lineName: (id) => id, nodeName: (id) => id)!)
              (leg.routeId.value, leg.fromNode.value, leg.toNode.value),
          ];
      expect(legs(stops.first, stops.last), [('r1', 'a', 'j'), ('r2', 'c', 'd')]);
      expect(legs(stops.last, stops.first), [('r2', 'd', 'c'), ('r1', 'j', 'a')]);
    }
  });
}
