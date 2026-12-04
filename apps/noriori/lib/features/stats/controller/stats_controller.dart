import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/session_providers.dart';

// 통계 화면이 그리는 값. 화면의 build 안에서 구하면 화면이 다시 그려질 때마다(다른 값이 도착할 때, 알약·막대를 누를 때)
// 전 구간을 다시 훑는다. 여기 두면 입력(기록·판·오늘)이 바뀔 때만 다시 구한다 (9회차 4차 점검 R4B-14).

/// 이번 달 새로 탄 거리 (통계 탭 머리).
final monthNewMetersProvider = Provider.autoDispose<int>((ref) {
  final today = ref.watch(todayProvider);
  return newMetersSince(
    ref.watch(networkProvider),
    hits: ref.watch(unitHitsProvider).value ?? const <int, String?>{},
    since: '${today.substring(0, 7)}-01',
    today: today,
    undated: ref.watch(undatedUnitsProvider).value ?? const {},
    carryover: ref.watch(carryoverProvider),
  );
});

/// 연도별 숫자. 처음 기록한 해부터 올해까지다.
final yearlyStatsProvider = Provider.autoDispose<List<YearStat>>((ref) {
  final network = ref.watch(networkProvider);
  final today = ref.watch(todayProvider);
  final edges = {for (final edge in network.edges.values) edge.n: edge.id};
  return yearlyStats(
    ref.watch(rideDaysProvider).value ?? const <RideDay>[],
    edgeYears: ref.watch(riddenYearsProvider).value ?? const {},
    // 그해 처음 탄 구간은 그해의 길이다
    metersOf: (edge, year) => edges[edge] == null ? 0 : network.metersOf([edges[edge]!], date: DateSpan.parse('$year-12-31')),
    lastYear: int.parse(today.substring(0, 4)),
  );
});
