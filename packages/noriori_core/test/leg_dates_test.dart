import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

import 'ride_cut_test.dart' show attr, between, leg, ongoing, ride, stop, unit;

// 여러 구간의 기록에서 한 구간만 날짜가 맞지 않거나 풀리지 않을 때 (DESIGN §2.8 구간별 해석). 기록 전체의 상태·날짜만 보면 놓치는 자리들이다.

/// A 노선 a1-a2-s1(1900년부터), B 노선 s2-b1(2000년부터). s1·s2는 한 역이다. A 노선은 s1에 2021년부터 선다(그 전에는 지나기만 한다).
Network _network() {
  const edges = {'e1': ('a1', 'a2', 1, 'A'), 'e2': ('a2', 's1', 2, 'A'), 'e3': ('s2', 'b1', 3, 'B')};
  NetPeriod life(String edge) => edge == 'e3' ? between('2000-01-01', DateSpan.maxDate) : ongoing;
  return Network(NetworkData(
    routes: const [
      NetRoute(id: 'ra', lineId: 'A', role: 'main', fromNode: 'a1', toNode: 's1', closed: false),
      NetRoute(id: 'rb', lineId: 'B', role: 'main', fromNode: 's2', toNode: 'b1', closed: false),
    ],
    edges: [for (final MapEntry(:key, :value) in edges.entries) NetEdge(id: key, n: value.$3, from: value.$1, to: value.$2, meters: 1000)],
    routeEdges: const [
      NetRouteEdge(routeId: 'ra', seq: 1, edgeId: 'e1'),
      NetRouteEdge(routeId: 'ra', seq: 2, edgeId: 'e2'),
      NetRouteEdge(routeId: 'rb', seq: 1, edgeId: 'e3'),
    ],
    stops: [
      stop('ra', 1, 'a1'),
      stop('ra', 2, 'a2'),
      NetStop(routeId: 'ra', seq: 3, node: 's1', kmCum: 3, isStop: true, period: between('2021-01-01', DateSpan.maxDate)),
      stop('rb', 1, 's2'),
      stop('rb', 2, 'b1'),
    ],
    attrs: [for (final MapEntry(:key, :value) in edges.entries) attr(key, value.$4, period: life(key))],
    lives: [for (final e in edges.keys) NetLife(edgeId: e, suspended: false, period: life(e))],
    units: [for (final MapEntry(:key, :value) in edges.entries) unit(value.$3, key, value.$4, 1000)],
    publicNodes: const {'a1', 'a2', 's1', 's2', 'b1'},
    nodeGroups: const {'s1': 'g-s', 's2': 'g-s'},
  ));
}

void main() {
  final network = _network();
  final interpreter = RideInterpreter(network);

  group('기록 나누기', () {
    final legs = [leg(0, 'ra', 'A', 'a1', 'a2'), leg(1, 'ra', 'A', 'a2', 's1'), leg(2, 'rb', 'B', 's2', 'b1')];
    CutOutcome split(Ride target) {
      var next = 0;
      return splitRide(target, network, cutAt: {2}, alightAtCuts: true, nameOf: (node) => node, newId: () => 'new-${next++}', now: 500);
    }

    test('날짜가 맞던 구간이 조각에서 날짜 모름이 되면 그 끝을 통과로 둔다', () {
      final target = ride(legs, date: '2020-05-05');
      expect([for (final leg in interpreter.ride(target).legs) leg.demoted], [false, false, false]);
      final done = split(target) as CutDone;
      expect([for (final piece in done.after) (piece.legs.length, piece.fromAlighted, piece.toAlighted)], [(2, true, false), (1, false, true)]);
      for (final piece in done.after) {
        final derived = interpreter.ride(piece);
        expect(derived.date, '2020-05-05');
        expect([for (final leg in derived.legs) leg.demoted], everyElement(isFalse));
      }
    });

    test('갈아탄 역이라 통과로 둘 수 없으면 나누지 않는다', () {
      final outcome = split(ride(legs, date: '2020-05-05', transfers: ['s1']));
      expect(outcome, isA<CutBlocked>().having((o) => o.reason, 'reason', CutBlock.changesPath));
      // 그 역에 서는 날이면 나뉜다
      expect(split(ride(legs, date: '2022-05-05', transfers: ['s1'])), isA<CutDone>());
    });
  });

  group('그날 탈 수 없는 기록', () {
    final off = leg(1, 'rb', 'B', 's2', 'b1');
    test('풀지 못한 구간이 섞여도 나머지 구간이 그날과 맞지 않으면 탈 수 없다', () {
      final broken = leg(0, 'ra', 'A', 'a1', 'nowhere');
      expect(interpreter.unridable(ride([broken, off], date: '1990-05-05')), isTrue);
      expect(interpreter.unridable(ride([broken, off], date: '2010-05-05')), isFalse);
      expect(interpreter.unridable(ride([broken], date: '1990-05-05')), isFalse, reason: '경로가 없는 것은 날짜 탓이 아니다');
      // 선로는 있었지만 그날 서지 않은 역에서 내린 구간
      final early = leg(1, 'ra', 'A', 'a2', 's1');
      expect(interpreter.unridable(ride([broken, early], date: '2020-05-05')), isTrue);
      expect(interpreter.unridable(ride([broken, early], date: '2022-05-05')), isFalse);
    });

    test('가져오기는 한 구간만 날짜 모름이 되는 행도 센다', () {
      final file = parseNoritsubushiCsv([
        '会社名,路線名,乗車開始駅,乗車終了駅,乗車キロ,乗車日',
        '会社,直通,えー,びー,3.0,1990-05-05',
        '会社,直通,えー,びー,3.0,2010-05-05',
        '',
      ].join('\n')).rides;
      final matched = RowMatched(
        lineId: 'A',
        routeId: 'ra',
        fromNode: 'a1',
        toNode: 'b1',
        meters: 3000,
        legs: [leg(0, 'ra', 'A', 'a1', 's1'), off],
      );
      ImportRow row(int at) => ImportRow(row: file[at], result: matched, rideId: RideId('row$at'), state: ImportState.fresh);
      final plan = ImportPlan(rows: [row(0), row(1)], broken: const [])
          .withManual(0, matched, existing: DuplicateIndex(network, const []), interpreter: interpreter)
          .withManual(1, matched, existing: DuplicateIndex(network, const []), interpreter: interpreter);
      final derived = interpreter.ride(ride([leg(0, 'ra', 'A', 'a1', 's1'), off], date: '1990-05-05'));
      expect(derived.date, '1990-05-05', reason: '기록 전체의 날짜만 보면 놓친다');
      expect([for (final leg in derived.legs) leg.demoted], [false, true]);
      expect([for (final row in plan.rows) row.undated], [true, false]);
    });
  });

  group('판이 바뀐 뒤의 견주기 diffRides', () {
    RideOutcome outcome({String status = 'ok', int? km10 = 30, String? date = '2020-05-05', List<String>? broken = const [], List<String>? demoted = const []}) =>
        RideOutcome(lineId: 'A', label: 'A', status: status, km10: km10, date: date, broken: broken, demoted: demoted);
    List<(bool, bool)> diff(RideOutcome before, RideOutcome after) =>
        [for (final change in diffRides({'r': before}, {'r': after})) (change.statusChanged, change.dateChanged)];

    test('기록의 상태·날짜·거리가 그대로여도 한 구간의 날짜나 해석이 바뀌면 알린다', () {
      expect(diff(outcome(), outcome()), isEmpty);
      expect(diff(outcome(), outcome(demoted: ['B'])), [(false, true)]);
      expect(diff(outcome(demoted: ['B']), outcome(demoted: ['A'])), [(false, true)]);
      expect(diff(outcome(status: 'partial', broken: ['A']), outcome(status: 'partial', broken: ['B'])), [(true, false)]);
      expect(diff(outcome(), outcome(km10: 31)), [(false, false)]);
    });

    test('옛 캐시에 구간 값이 없으면 기록 값만 견준다', () {
      expect(diff(outcome(broken: null, demoted: null), outcome(demoted: ['B'])), isEmpty);
      expect(diff(outcome(broken: null, demoted: null, date: null), outcome()), [(false, true)]);
    });
  });
}
