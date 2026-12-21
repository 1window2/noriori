import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

const ongoing = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);

/// 계통 셋: one(한 방향 칸만), stop(한 방향 열차만 서는 역만), both(둘 다). plain은 방향을 따지지 않는다.
Network sample({String floorDate = defaultFloorDate}) => Network(
      NetworkData(
        routes: const [],
        edges: const [],
        routeEdges: const [],
        stops: const [],
        attrs: const [],
        lives: const [],
        units: const [],
        publicNodes: const {},
        nodeGroups: const {},
        oneWays: const [
          NetOneWay(routeId: 'one', edgeId: 'ab', from: 'a', to: 'b', period: ongoing),
          NetOneWay(routeId: 'both', edgeId: 'cd', from: 'c', to: 'd', period: ongoing),
        ],
        stopDirections: const [
          NetStopDirection(routeId: 'stop', node: 'e', direction: seqUp, period: ongoing),
          NetStopDirection(routeId: 'both', node: 'c', direction: seqDown, period: ongoing),
        ],
        floorDate: floorDate,
      ),
    );

void main() {
  test('한 방향 칸이나 한 방향 정차가 있는 계통은 방향을 따진다', () {
    final network = sample();
    expect(network.isDirectional('one'), isTrue);
    expect(network.isDirectional('stop'), isTrue);
    expect(network.isDirectional('both'), isTrue);
    expect(network.isDirectional('plain'), isFalse);
    // 한 방향 칸만 묻는 hasOneWay와는 다르다
    expect(network.hasOneWay('stop'), isFalse);
  });

  test('기록 원문 날짜의 탑승일 첫날', () {
    final network = sample(floorDate: '1987-04-01');
    expect(network.rideDayOf(null), isNull);
    expect(network.rideDayOf('2020-05-06'), '2020-05-06');
    expect(network.rideDayOf('2020-05-XX'), '2020-05-01');
    expect(network.rideDayOf('2020-XX-XX'), '2020-01-01');
    // 범위 날짜는 가장 이른 날, 기준일보다 이르면 날짜 모름
    expect(network.rideDayOf('[1990-01-01..1990-06-30]'), '1990-01-01');
    expect(network.rideDayOf('1987-XX-XX'), isNull);
    expect(network.rideDayOf('1987-03-31'), isNull);
    expect(network.rideDayOf('1987-04-01'), '1987-04-01');
  });
}
