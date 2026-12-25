import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

/// 노선 기호 그림이 붙는 날과 붙는 이름 (docs/research/v1.1.0-line-emblems.md §2).
void main() {
  const own = LineEmblem(id: 'line', show: EmblemShow.vector, vector: 'o/L');
  const theirs = LineEmblem(id: 'service', show: EmblemShow.vector, vector: 'o/S');
  const today = '2026-12-21';
  final day = DateSpan.parse(today);

  NetPeriod from(String lo, [String? hi]) =>
      NetPeriod.fromRow(fromLo: lo, fromHi: hi ?? lo, toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);

  test('갈래의 이름: 모르는 값은 공통 배지', () {
    expect([for (final v in ['official', 'vector', 'common_badge', 'x', null]) EmblemShow.parse(v)],
        [EmblemShow.official, EmblemShow.vector, EmblemShow.common, EmblemShow.common, EmblemShow.common]);
  });

  test('쓰이기 전 날과 들인 날이 확실하지 않은 날에는 그림이 없다', () {
    final marks = RouteMarks(lines: [
      RouteMark(owner: 'l', period: from('2016-03-14', '2016-03-31'), code: 'A', emblem: own),
    ]);
    expect(marks.line('l', day: '2016-03-01')?.emblem, isNull, reason: '앞');
    expect(marks.line('l', day: '2016-03-20')?.emblem, isNull, reason: '아마');
    expect(marks.line('l', day: '2016-03-31')?.emblem, own);
    expect(marks.line('l')?.emblem, own, reason: '날짜 모름은 지금');
  });

  test('기호가 같은 행들의 그림이 서로 다르거나 하나라도 없으면 그림이 없다', () {
    LineEmblem? shown(LineEmblem? service) {
      final badge = RouteMarks(
        lines: const [RouteMark(owner: 'l', code: 'L', emblem: own)],
        services: [RouteMark(owner: 's', code: 'L', emblem: service)],
      ).badgeOver(lineId: 'l', serviceIds: const ['s'], routeId: 'r', from: 'a', to: 'b');
      expect(badge?.code, 'L');
      return badge?.emblem;
    }

    expect(shown(own), own);
    expect(shown(theirs), isNull, reason: '다른 그림');
    expect(shown(null), isNull, reason: '그림이 없는 행');
  });

  group('구간의 이름과 그림', () {
    const always = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);
    final network = Network(const NetworkData(
      routes: [NetRoute(id: 'r', lineId: 'l', role: 'main', fromNode: 'a', toNode: 'b', closed: false)],
      edges: [NetEdge(id: 'e', n: 1, from: 'a', to: 'b', meters: 1000)],
      routeEdges: [NetRouteEdge(routeId: 'r', seq: 0, edgeId: 'e')],
      stops: [
        NetStop(routeId: 'r', seq: 0, node: 'a', kmCum: null, isStop: true, period: always),
        NetStop(routeId: 'r', seq: 1, node: 'b', kmCum: null, isStop: true, period: always),
      ],
      attrs: [NetAttr(edgeId: 'e', lineId: 'l', operatorId: 'o', lineageId: 'g', carryoverGroup: 'c', period: always)],
      lives: [NetLife(edgeId: 'e', suspended: false, period: always)],
      units: [],
      publicNodes: {'a', 'b'},
      nodeGroups: {},
      services: [
        NetService(id: 's', closed: false, editions: [
          NetServiceEdition(parts: [NetServicePart(routeId: 'r', from: 'a', to: 'b')], stops: null),
        ]),
      ],
    ));
    final journey = planJourney(network, 'a', 'b', date: day, today: today) as Journey;
    LegMark mark(RouteMarks marks, {List<String?> picks = const [], SameNames sameNamed = SameNames.none}) =>
        legMarks(network, journey, const [], picks: picks, marks: marks, sameNamed: sameNamed).single;
    const line = RouteMark(owner: 'l', code: 'L', emblem: own);
    const service = RouteMark(owner: 's', code: 'S', emblem: theirs);

    test('법적 노선 이름이면 그 노선의 그림', () {
      final shown = mark(RouteMarks(lines: const [line], services: const [service]));
      expect((shown.serviceId, shown.code, shown.emblem), (null, 'L', own));
    });

    test('노선에 기호가 없으면 계통의 그림을 노선 이름에 붙이지 않는다', () {
      final shown = mark(RouteMarks(lines: const [RouteMark(owner: 'l')], services: const [service]));
      expect(shown.serviceId, isNull);
      expect(shown.emblem, isNull);
    });

    test('계통 이름이면 그 계통의 그림', () {
      final shown = mark(RouteMarks(lines: const [line], services: const [service]), picks: const ['s']);
      expect((shown.serviceId, shown.code, shown.emblem), ('s', 'S', theirs));
    });
  });
}
