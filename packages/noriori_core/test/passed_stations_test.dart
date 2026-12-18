import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

/// 연도 기준 지나간 역은 그해 분모에 들고 그해 말까지 탄 구간의 역만 센다 (13회차 재검증).
void main() {
  NetPeriod span(String from, String to) => NetPeriod.fromRow(fromLo: from, fromHi: from, toLo: to, toHi: to);
  // a는 본선(ac, 1950~현재)과 폐지 지선(ab, 1950~1994-09-01)의 분기역(예: 砂川)이다
  final data = NetworkData(
    routes: const [],
    edges: const [
      NetEdge(id: 'ab', n: 1, from: 'a', to: 'b', meters: 1000),
      NetEdge(id: 'ac', n: 2, from: 'a', to: 'c', meters: 1000),
    ],
    routeEdges: const [],
    stops: const [],
    attrs: const [],
    lives: const [],
    units: [
      NetUnit(n: 1, key: 'ab', carryover: false, edgeId: 'ab', meters: 1000, normal: true, period: span('1950-01-01', '1994-09-01')),
      NetUnit(n: 2, key: 'ac', carryover: false, edgeId: 'ac', meters: 1000, normal: true, period: span('1950-01-01', DateSpan.maxDate)),
    ],
    publicNodes: const {'a', 'b', 'c'},
    nodeGroups: const {},
  );
  // 날짜 모름으로 저장한 폐지 지선(ab) 기록만 있다. 분기역 a는 2020년에도 본선(ac)에 살아 있지만 ac는 타지 않았다
  const hits = {1: '1994-08-31'};
  const his = {'a': '1994-08-31', 'b': '1994-08-31'};

  test('그해 탄 구간의 역은 분기역이 현행 노선에 살아 있어도 폐지 지선만 탔으면 비어 있다', () {
    expect(yearRiddenNodes(data, hits, 1994), {'a', 'b'});
    expect(yearRiddenNodes(data, hits, 2020), isEmpty);
  });

  test('날짜 모름 폐선 기록의 역은 분기역을 포함해 폐지 뒤 해에 세지 않고 그 전 해·역대에는 센다', () {
    int count(ScoreBasis basis) => passedStationCount(
          his,
          const {},
          basis,
          yearNodes: basis is BasisYear ? yearRiddenNodes(data, hits, basis.year) : null,
        );
    expect(count(const BasisYear(2020)), 0);
    expect(count(const BasisYear(1994)), 2);
    expect(count(const BasisAllTime()), 2);
    expect(count(const BasisCurrent()), 2);
  });
}
