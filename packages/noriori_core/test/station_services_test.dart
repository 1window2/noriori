import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

// 찾기 역 줄의 운행 계통 배지 (station_services.dart): 그날 그 역에 그 노선 위에서 서는 계통, 흐린 줄의 마지막 날.

const _ongoing = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);

/// 2000-04-01부터 c–d 칸과 d 정차가 끝난(l1이 d에서 끊긴) 기간.
const _cut = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: '2000-04-01', toHi: '2000-04-01');

/// 2010-12-01부터 재개가 정해지지 않은 정차 공백.
const _openGap = NetPeriod.fromRow(fromLo: '2010-12-01', fromHi: '2010-12-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);

/// 1954년 8월에 열어 그해 안에 닫은 임시역. 연 날과 닫은 날의 범위가 겹친다.
const _summer = NetPeriod.fromRow(fromLo: '1954-08-01', fromHi: '1954-08-31', toLo: '1954-08-01', toHi: '1954-12-31');

NetStop _stop(String routeId, int seq, String node, {NetPeriod period = _ongoing, List<NetPeriod> gaps = const []}) =>
    NetStop(routeId: routeId, seq: seq, node: node, kmCum: null, isStop: true, period: period, gaps: gaps);

NetAttr _attr(String edge, String line, {NetPeriod period = _ongoing}) =>
    NetAttr(edgeId: edge, lineId: line, operatorId: 'o', lineageId: 'lg-$line', carryoverGroup: 'c-$line', period: period);

/// 노선 l1(a-b-c-d)과 l2(d-e-f). 계통 s는 1985년 판이 a~d에서 a·c·d, 1986년 판이 a~f에서 a·c·f에 선다.
/// 계통 loc은 l1 a~d 모든 역에 선다.
Network _network({bool cut = false, bool gap = false, NetPeriod? b}) => Network(NetworkData(
      routes: const [
        NetRoute(id: 'r1', lineId: 'l1', role: 'main', fromNode: 'a', toNode: 'd', closed: false),
        NetRoute(id: 'r2', lineId: 'l2', role: 'main', fromNode: 'd', toNode: 'f', closed: false),
      ],
      edges: const [
        NetEdge(id: 'ab', n: 1, from: 'a', to: 'b', meters: 1000),
        NetEdge(id: 'bc', n: 2, from: 'b', to: 'c', meters: 2000),
        NetEdge(id: 'cd', n: 3, from: 'c', to: 'd', meters: 3000),
        NetEdge(id: 'de', n: 4, from: 'd', to: 'e', meters: 400),
        NetEdge(id: 'ef', n: 5, from: 'e', to: 'f', meters: 600),
      ],
      routeEdges: const [
        NetRouteEdge(routeId: 'r1', seq: 0, edgeId: 'ab'),
        NetRouteEdge(routeId: 'r1', seq: 1, edgeId: 'bc'),
        NetRouteEdge(routeId: 'r1', seq: 2, edgeId: 'cd'),
        NetRouteEdge(routeId: 'r2', seq: 0, edgeId: 'de'),
        NetRouteEdge(routeId: 'r2', seq: 1, edgeId: 'ef'),
      ],
      stops: [
        _stop('r1', 0, 'a'),
        _stop('r1', 1, 'b', period: b ?? _ongoing),
        _stop('r1', 2, 'c', gaps: [if (gap) _openGap]),
        _stop('r1', 3, 'd', period: cut ? _cut : _ongoing),
        _stop('r2', 0, 'd'),
        _stop('r2', 1, 'e'),
        _stop('r2', 2, 'f'),
      ],
      attrs: [
        _attr('ab', 'l1'),
        _attr('bc', 'l1'),
        _attr('cd', 'l1', period: cut ? _cut : _ongoing),
        _attr('de', 'l2'),
        _attr('ef', 'l2'),
      ],
      lives: [for (final e in const ['ab', 'bc', 'cd', 'de', 'ef']) NetLife(edgeId: e, suspended: false, period: _ongoing)],
      units: const [],
      publicNodes: const {'a', 'b', 'c', 'd', 'e', 'f'},
      nodeGroups: const {},
      services: const [
        NetService(id: 's', closed: false, editions: [
          NetServiceEdition(
            parts: [NetServicePart(routeId: 'r1', from: 'a', to: 'd')],
            stops: {'a', 'c', 'd'},
            period: NetPeriod.fromRow(fromLo: '1985-09-30', fromHi: '1985-09-30', toLo: '1986-03-03', toHi: '1986-03-03'),
          ),
          NetServiceEdition(
            parts: [NetServicePart(routeId: 'r1', from: 'a', to: 'd'), NetServicePart(routeId: 'r2', from: 'd', to: 'f')],
            stops: {'a', 'c', 'f'},
            period: NetPeriod.fromRow(fromLo: '1986-03-03', fromHi: '1986-03-03', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate),
          ),
        ]),
        NetService(id: 'loc', closed: false, editions: [
          NetServiceEdition(parts: [NetServicePart(routeId: 'r1', from: 'a', to: 'd')], period: _ongoing),
        ]),
      ],
    ));

void main() {
  final day = DateSpan.parse('2000-01-01');

  test('그날 그 역에 그 노선 위에서 서는 계통만: 서는 역이 많은 계통이 앞', () {
    final network = _network();
    expect(stationServices(network, 'c', 'l1', day: day), ['loc', 's']);
    // s는 b에 서지 않는다
    expect(stationServices(network, 'b', 'l1', day: day), ['loc']);
    // f는 l2 위에서만: s(1986년 판)가 선다. l1 줄에는 없다
    expect(stationServices(network, 'f', 'l2', day: day), ['s']);
    expect(stationServices(network, 'f', 'l1', day: day), isEmpty);
    // e에는 아무 계통도 서지 않는다
    expect(stationServices(network, 'e', 'l2', day: day), isEmpty);
  });

  test('법적 노선과 이름이 같은 계통이 맨 앞', () {
    expect(stationServices(_network(), 'c', 'l1', day: day, sameNamed: const SameNames(exact: {'s': 'l1'})), ['s', 'loc']);
  });

  test('넓은 계통(노선 총칭)은 배지가 되지 않는다', () {
    final marks = RouteMarks(services: const [RouteMark(owner: 'loc', wide: true), RouteMark(owner: 's', code: 'S')]);
    expect(stationServices(_network(), 'c', 'l1', day: day, marks: marks), ['s']);
  });

  test('날마다 그날 판: 1985년 판은 d에 서고 그 뒤 판은 서지 않는다', () {
    final network = _network();
    expect(stationServices(network, 'd', 'l1', day: DateSpan.parse('1985-12-01')), ['loc', 's']);
    expect(stationServices(network, 'd', 'l1', day: day), ['loc']);
    // 판이 없는 날(1985년 판 전)에는 그 계통이 없다
    expect(stationServices(network, 'c', 'l1', day: DateSpan.parse('1980-01-01')), ['loc']);
  });

  test('날짜 모름은 지금 판, 같은 선로망·날은 색인을 다시 쓴다', () {
    final network = _network();
    expect(stationServices(network, 'c', 'l1', day: null), ['loc', 's']);
    expect(stationServices(network, 'c', 'l1', day: null), ['loc', 's']);
  });

  test('흐린 줄의 마지막 날: 그 역에서 그 노선이 끝난 날의 전날, 아직 다니면 null', () {
    final cut = _network(cut: true);
    expect(stationLineLastDay(cut, 'd', 'l1'), '2000-03-31');
    expect(stationLineLastDay(cut, 'c', 'l1'), isNull);
    expect(stationLineLastDay(_network(), 'd', 'l1'), isNull);
    // 그 노선이 서지 않는 역
    expect(stationLineLastDay(cut, 'e', 'l1'), isNull);
    // 재개가 정해지지 않은 정차 공백 중이면 공백이 시작되기 전날이다 (大沢 2024-12~)
    expect(stationLineLastDay(_network(gap: true), 'c', 'l1'), '2010-11-30');
  });

  test('연 날과 닫은 날의 범위가 겹치는 역의 마지막 날은 여는 날보다 앞서지 않는다', () {
    final network = _network(b: _summer);
    expect(stationLineLastDay(network, 'b', 'l1'), '1954-08-01');
    expect(network.stopsOn('r1', 'b', DateSpan.parse('1954-08-01')), isTrue);
    expect(network.stopsOn('r1', 'b', DateSpan.parse('1954-07-31')), isFalse);
  });
}
