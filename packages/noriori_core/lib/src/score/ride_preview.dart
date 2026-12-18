import '../date/date_span.dart';
import '../date/period.dart';
import '../network/network.dart';
import '../network/network_data.dart';
import '../network/route_resolver.dart';
import 'scorer.dart';

/// 저장 전에 보여 줄 값. 저장해도 안 오르면 안 오른다고 말한다.
final class RidePreview {
  const RidePreview({required this.newMeters, required this.counted, this.before, this.after, this.allTime = false});

  /// 이 기록으로 처음 타는 km.
  final int newMeters;

  /// 분모에 드는 구간이 있는가. 분모 밖 노선을 `이미 탄 구간`으로 말하면 안 된다.
  final bool counted;

  /// 고른 노선들의 완주율을 합친 값. 분모가 없는 노선이면 없다.
  final Score? before;
  final Score? after;

  /// [before]·[after]가 역대(현행+폐지 분모, DESIGN §3.2·§3.3) 기준이다. 처음 타는 단위가 모두 폐지 구간이면
  /// 현행 완주율은 움직이지 않으므로(0% → 0%) 역대로 바꿔 보여 준다 (DESIGN §8.0)
  final bool allTime;
}

/// 그 노선의 단위. 현행이 있으면 현행, 다 폐지된 노선이면 폐지 구간이다.
/// [running]이면 그날 영업한 칸을 분모 기간과 상관없이 센다. 노선 화면 머리의 길이는 그날 영업 거리다
/// (阪急 神戸高速線 1975년은 高速神戸–西代를 阪神 쪽 칸이 분모로 세지만 노선 길이는 5.7 km, docs/research/licensee-era-2026-11-30.md)
(Set<NetUnit>, ScoreBasis) lineUnits(Network network, String lineId, String today, {bool carryover = true, bool running = false}) {
  final (current, closed) = _splitUnits(network, lineId, today, carryover: carryover, running: running);
  if (current.isNotEmpty) return (current, const BasisCurrent());
  if (closed.isNotEmpty) return (closed, const BasisAllTime());
  // 전 구간이 분모 밖이면 노선 자체의 km를 보여 준다 (DESIGN §3.1)
  return (
    {
      for (final attr in network.data.attrs)
        if (attr.lineId == lineId) ?network.unitOf(attr.lineId, attr.edgeId, carryover: carryover),
    },
    const BasisAllTime(),
  );
}

/// 그 노선의 분모 단위(normal)를 오늘 영업하는 것과 그 밖(폐지)으로 나눈다.
(Set<NetUnit>, Set<NetUnit>) _splitUnits(Network network, String lineId, String today, {required bool carryover, bool running = false}) {
  final day = DateSpan.parse(today);
  final current = <NetUnit>{};
  final closed = <NetUnit>{};
  for (final attr in network.data.attrs) {
    if (attr.lineId != lineId) continue;
    final unit = network.unitOf(attr.lineId, attr.edgeId, carryover: carryover);
    if (unit == null || !unit.normal) continue;
    final open = stateOfPeriod(day, attr.period) == PeriodState.yes &&
        (running || unitCounts(unit, const BasisCurrent(), today: today));
    (open ? current : closed).add(unit);
  }
  return (current, closed);
}

RidePreview previewRide(
  Network network, {
  required List<String> lineIds,
  required List<Expansion> expansions,
  required Map<int, String?> hits,
  required String today,
  bool carryover = true,
}) {
  final fresh = <int, NetUnit>{};
  var counted = false;
  for (final leg in expansions.expand((expansion) => expansion.legs)) {
    for (final edge in leg.edges) {
      final unit = network.unitOf(leg.lineId, edge, carryover: carryover);
      counted = counted || (unit?.normal ?? false);
      // 분모 밖 구간은 어느 화면에도 km로 나오지 않는다 (DESIGN §4.6)
      if (unit != null && unit.normal && !hits.containsKey(unit.n)) fresh[unit.n] = unit;
    }
  }
  final newMeters = fresh.values.fold(0, (sum, unit) => sum + unit.meters);
  // 처음 타는 단위가 하나라도 현행이면 현행 기준, 모두 폐지 구간이면 역대(현행+폐지) 기준이다 (DESIGN §8.0)
  final splits = [for (final lineId in lineIds) _splitUnits(network, lineId, today, carryover: carryover)];
  final currentNs = {for (final (current, _) in splits) for (final unit in current) unit.n};
  final allTime = fresh.isNotEmpty && !fresh.keys.any(currentNs.contains);
  final lines = (allTime
          ? [
              for (final (current, closed) in splits) (<NetUnit>{...current, ...closed}, const BasisAllTime() as ScoreBasis),
            ]
          : [
              for (final lineId in lineIds) lineUnits(network, lineId, today, carryover: carryover),
            ])
      .where((line) => line.$1.isNotEmpty)
      .toList();
  if (lines.isEmpty) return RidePreview(counted: counted, newMeters: newMeters);
  Score of(Map<int, String?> all) {
    final scores = [
      for (final (units, basis) in lines) computeScore(units: units, hits: all, basis: basis, today: today),
    ];
    return Score(
      numMeters: scores.fold(0, (sum, score) => sum + score.numMeters),
      denMeters: scores.fold(0, (sum, score) => sum + score.denMeters),
      numUnits: scores.fold(0, (sum, score) => sum + score.numUnits),
      denUnits: scores.fold(0, (sum, score) => sum + score.denUnits),
    );
  }

  final after = of({...hits, for (final n in fresh.keys) n: today});
  // 전 구간이 분모 밖이면 퍼센트가 없다
  if (after.denMeters == 0) return RidePreview(counted: counted, newMeters: newMeters);
  // 다 폐지된 노선은 원래 역대 기준이다
  final shownAllTime = allTime || lines.every((line) => line.$2 is BasisAllTime);
  return RidePreview(counted: counted, newMeters: newMeters, before: of(hits), after: after, allTime: shownAllTime);
}
