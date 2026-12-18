import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

const _today = '2026-11-02';

NetPeriod _span(String from, String to) => NetPeriod.fromRow(fromLo: from, fromHi: from, toLo: to, toHi: to);

/// 노선 l은 a-b-c-d 한 줄이다. ab(100m)·bc(200m)는 현행이고 cd(300m)는 2000년에 폐지됐다.
/// 노선 z는 p-q(400m) 하나뿐인 폐선이다.
final _network = Network(
  NetworkData(
    routes: const [],
    edges: const [
      NetEdge(id: 'ab', n: 1, from: 'a', to: 'b', meters: 100),
      NetEdge(id: 'bc', n: 2, from: 'b', to: 'c', meters: 200),
      NetEdge(id: 'cd', n: 3, from: 'c', to: 'd', meters: 300),
      NetEdge(id: 'pq', n: 4, from: 'p', to: 'q', meters: 400),
    ],
    routeEdges: const [],
    stops: const [],
    attrs: [
      for (final (edge, line, to) in const [
        ('ab', 'l', DateSpan.maxDate),
        ('bc', 'l', DateSpan.maxDate),
        ('cd', 'l', '2000-01-01'),
        ('pq', 'z', '1990-01-01'),
      ])
        NetAttr(
          edgeId: edge,
          lineId: line,
          operatorId: 'o',
          lineageId: 'lg-$line',
          carryoverGroup: 'c-$line',
          period: _span('1900-01-01', to),
        ),
    ],
    lives: const [],
    units: [
      for (final (n, edge, line, meters, to) in const [
        (1, 'ab', 'l', 100, DateSpan.maxDate),
        (2, 'bc', 'l', 200, DateSpan.maxDate),
        (3, 'cd', 'l', 300, '2000-01-01'),
        (4, 'pq', 'z', 400, '1990-01-01'),
      ])
        NetUnit(
          n: n,
          key: 'lg-$line:$edge',
          carryover: true,
          edgeId: edge,
          meters: meters,
          normal: true,
          period: _span('1900-01-01', to),
        ),
    ],
    publicNodes: const {'a', 'b', 'c', 'd', 'p', 'q'},
    nodeGroups: const {},
  ),
);

Expansion _ride(String line, List<String> edges) => Expansion(
      status: ResolveStatus.ok,
      legs: [ExpandedLeg(lineId: line, routeId: 'r', edges: edges)],
    );

RidePreview _preview(String line, List<String> edges, {Map<int, String?> hits = const {}}) => previewRide(
      _network,
      lineIds: [line],
      expansions: [_ride(line, edges)],
      hits: hits,
      today: _today,
    );

void main() {
  group('저장 미리 보기의 기준 (DESIGN §8.0)', () {
    test('현행 구간을 처음 타면 현행 기준이다', () {
      final preview = _preview('l', ['ab', 'cd']);
      expect(preview.allTime, isFalse);
      expect(preview.before!.denMeters, 300);
      expect(preview.after!.numMeters, 100);
    });

    test('처음 타는 구간이 모두 폐지 구간이면 역대(현행+폐지) 기준으로 바꿔 0% → 0%가 되지 않는다', () {
      final preview = _preview('l', ['cd']);
      expect(preview.allTime, isTrue);
      expect(preview.newMeters, 300);
      expect(preview.before!.denMeters, 600);
      expect(preview.before!.numMeters, 0);
      expect(preview.after!.numMeters, 300);
      expect(percentLabel(preview.before!), '0%');
      expect(percentLabel(preview.after!), '50.0%');
    });

    test('이미 탄 현행 구간이 있어도 새로 탄 것이 폐지 구간뿐이면 역대 기준이다', () {
      final preview = _preview('l', ['bc', 'cd'], hits: const {2: null});
      expect(preview.allTime, isTrue);
      expect(preview.before!.numMeters, 200);
      expect(preview.after!.numMeters, 500);
    });

    test('다 폐지된 노선은 원래 역대 기준이고 표식도 단다', () {
      final preview = _preview('z', ['pq']);
      expect(preview.allTime, isTrue);
      expect(preview.after!.denMeters, 400);
      final again = _preview('z', ['pq'], hits: const {4: null});
      expect(again.newMeters, 0);
      expect(again.allTime, isTrue);
    });

    test('새로 탄 것이 없는 현행 노선은 현행 기준 그대로다', () {
      final preview = _preview('l', ['ab'], hits: const {1: null});
      expect(preview.allTime, isFalse);
      expect(preview.after!.numMeters, preview.before!.numMeters);
    });
  });

  group('완주율 변화 글자의 반올림 안전망', () {
    Score score(int num, int den) => Score(numMeters: num, denMeters: den, numUnits: 0, denUnits: 0);

    test('앞뒤 글자가 다르면 그대로 화살표로 잇는다', () {
      expect(percentChangeLabel(score(0, 600), score(300, 600), newMeters: 300), '0% → 50.0%');
    });

    test('반올림으로 앞뒤가 같게 보이면 처음 탄 km를 덧붙인다', () {
      // 1,000 km 중 123.40 km → 123.45 km는 둘 다 12.3%다
      final before = score(123400000, 1000000000);
      final after = score(123450000, 1000000000);
      expect(percentLabel(before), percentLabel(after));
      expect(percentChangeLabel(before, after, newMeters: 50000), '12.3% · +50.0 km');
    });

    test('새로 탄 km가 없으면 덧붙이지 않는다', () {
      expect(percentChangeLabel(score(100, 600), score(100, 600), newMeters: 0), '16.6% → 16.6%');
    });
  });
}
