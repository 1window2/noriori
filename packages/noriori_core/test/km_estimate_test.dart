import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

// 기록의 km에 `?`를 붙이는 조건 (DESIGN §4.5, 9회차 4차 점검 R4B-19의 남은 확인).

const _ongoing = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);

NetStop _stop(String routeId, int seq, String node, {bool estimated = false}) => NetStop(
      routeId: routeId,
      seq: seq,
      node: node,
      kmCum: null,
      isStop: true,
      kmEstimated: estimated,
      period: _ongoing,
    );

/// 노선 l1(a–b)과 l2(b–c). c의 km만 추정값이다.
Network _network() => Network(
      NetworkData(
        routes: const [
          NetRoute(id: 'r1', lineId: 'l1', role: 'main', fromNode: 'a', toNode: 'b', closed: false),
          NetRoute(id: 'r2', lineId: 'l2', role: 'main', fromNode: 'b', toNode: 'c', closed: false),
        ],
        edges: const [
          NetEdge(id: 'ab', n: 1, from: 'a', to: 'b', meters: 1000),
          NetEdge(id: 'bc', n: 2, from: 'b', to: 'c', meters: 1000),
        ],
        routeEdges: const [
          NetRouteEdge(routeId: 'r1', seq: 0, edgeId: 'ab'),
          NetRouteEdge(routeId: 'r2', seq: 0, edgeId: 'bc'),
        ],
        stops: [_stop('r1', 0, 'a'), _stop('r1', 1, 'b'), _stop('r2', 0, 'b'), _stop('r2', 1, 'c', estimated: true)],
        attrs: const [],
        lives: const [],
        units: const [],
        publicNodes: const {'a', 'b', 'c'},
        nodeGroups: const {},
      ),
    );

void main() {
  final network = _network();

  test('내린 역은 끝 구간의 노선에서 본다', () {
    // a에서 타 l1·l2를 지나 c에서 내린 기록
    expect(rideKmEstimated(network, fromLine: 'l1', from: 'a', toLine: 'l2', to: 'c'), isTrue);
    // 첫 구간의 노선으로만 보면 c는 그 노선의 역이 아니라 놓친다(고치기 전 기록 목록의 판정)
    expect(network.kmEstimatedBetween('l1', 'a', 'c'), isFalse);
  });

  test('끝 구간의 노선을 모르면 첫 구간의 노선으로 본다', () {
    expect(rideKmEstimated(network, fromLine: 'l2', from: 'b', toLine: null, to: 'c'), isTrue);
    expect(rideKmEstimated(network, fromLine: 'l1', from: 'a', toLine: null, to: 'b'), isFalse);
  });

  test('구간 여럿이면 첫 구간의 탄 역과 끝 구간의 내린 역만 본다', () {
    RideLeg leg(String line, String route, String from, String to) => RideLeg(
          seq: 0,
          lineId: LineId(line),
          routeId: RouteId(route),
          fromNode: NodeId(from),
          toNode: NodeId(to),
          direction: null,
          lineLabel: '',
          fromLabel: '',
          toLabel: '',
        );
    expect(legsKmEstimated(network, [leg('l1', 'r1', 'a', 'b'), leg('l2', 'r2', 'b', 'c')]), isTrue);
    expect(legsKmEstimated(network, [leg('l1', 'r1', 'a', 'b')]), isFalse);
    expect(legsKmEstimated(network, const []), isFalse);
  });

  test('탄 역이 추정값이어도 붙인다', () {
    expect(rideKmEstimated(network, fromLine: 'l2', from: 'c', toLine: 'l1', to: 'a'), isTrue);
    expect(rideKmEstimated(network, fromLine: null, from: null, toLine: null, to: null), isFalse);
  });
}
