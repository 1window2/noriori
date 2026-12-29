import '../network/network.dart';
import 'scorer.dart';

/// 도도부현별 완주율. 키는 JIS 코드(1~47)다. 경계에 걸친 구간은 현마다 나눠 센다.
Map<int, Score> prefScores(
  Network network, {
  required Map<int, String?> hits,
  required ScoreBasis basis,
  required String today,
  bool carryover = true,
}) {
  final byEdge = <String, List<(int, int)>>{};
  for (final row in network.data.edgePrefs) {
    (byEdge[row.edgeId] ??= []).add((row.pref, row.meters));
  }
  final lengthOf = basisMeters(network, basis);
  final num = <int, int>{};
  final den = <int, int>{};
  final numUnits = <int, int>{};
  final denUnits = <int, int>{};
  for (final unit in network.data.units) {
    if (unit.carryover != carryover || !unitCounts(unit, basis, today: today)) continue;
    final hit = hits.containsKey(unit.n) && hitCounts(hits[unit.n], basis);
    // 특정 연도는 그해의 길이를 도도부현 몫대로 나눈다
    final length = lengthOf?.call(unit) ?? unit.meters;
    // 현 몫은 그 칸의 지금 km를 나눈 값이다. 이 단위의 길이가 그 합과 다르면(특정 연도의 길이, 승계를 끈
    // 단위의 그 시기 길이) 몫의 비율로 나누고 마지막 현이 나머지를 받는다. 그래야 현별 분모의 합이 전국 분모와 같다
    // (9회차 앱 2차 점검 B12: 승계 끔·역대 기준에서 226단위, 4.4 km가 어긋났다)
    final shares = byEdge[unit.edgeId] ?? const <(int, int)>[];
    final shareTotal = shares.fold(0, (sum, row) => sum + row.$2);
    var left = length;
    for (final (at, (pref, share)) in shares.indexed) {
      final meters = shareTotal == length || shareTotal == 0
          ? share
          : (at == shares.length - 1 ? (left < 0 ? 0 : left) : (share * length / shareTotal).round());
      left -= meters;
      den[pref] = (den[pref] ?? 0) + meters;
      denUnits[pref] = (denUnits[pref] ?? 0) + 1;
      if (hit) {
        num[pref] = (num[pref] ?? 0) + meters;
        numUnits[pref] = (numUnits[pref] ?? 0) + 1;
      }
    }
  }
  return {
    for (final pref in den.keys)
      pref: Score(
        numMeters: num[pref] ?? 0,
        denMeters: den[pref]!,
        numUnits: numUnits[pref] ?? 0,
        denUnits: denUnits[pref]!,
      ),
  };
}

/// 이번 달에 처음 탄 km. 날짜 모름 기록은 언제 탔는지 모르므로 세지 않는다. 가져온 기록이
/// 이번 달 값으로 잡히면 안 된다. [undated]는 [since] 전에 탔을 수도 있는 단위다: 날짜 모름 기록이나, 날짜 범위가 [since] 앞에서 시작하는
/// 기록(「2026년」「2020년대」)으로 탄 단위. 넣지 않으면 그 해·그 연대 내내 달마다 이번 달 거리로 다시 센다.
int newMetersSince(
  Network network, {
  required Map<int, String?> hits,
  required String since,
  required String today,
  Set<int> undated = const {},
  bool carryover = true,
}) {
  var meters = 0;
  for (final unit in network.data.units) {
    if (unit.carryover != carryover || !unitCounts(unit, const BasisAllTime(), today: today)) continue;
    if (!hits.containsKey(unit.n) || undated.contains(unit.n)) continue;
    final hi = hits[unit.n];
    if (hi != null && hi.compareTo(since) >= 0) meters += unit.meters;
  }
  return meters;
}
