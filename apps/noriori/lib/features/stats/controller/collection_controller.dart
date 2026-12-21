import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/session_providers.dart';

/// 탔고 지금은 없어진 구간과 그 끝 역의 이름. 폐지일이 늦은 것부터 보여 준다.
final closedRidesProvider = FutureProvider.autoDispose<(List<ClosedRide>, Map<String, String>)>((ref) async {
  final network = ref.watch(networkProvider);
  final hits = await ref.watch(unitHitsProvider.future);
  final today = ref.watch(todayProvider);
  final carryover = ref.watch(carryoverProvider);
  final table = scoreTable(network, hits: hits, basis: const BasisAllTime(), carryover: carryover, today: today);
  final lastYears = await ref.watch(recordQueriesProvider).lastRideYears(carryover: carryover, today: today);
  final rides = closedRides(
    network,
    lines: startedLines(table),
    hits: hits,
    today: today,
    lastYears: lastYears,
    carryover: carryover,
  );
  final names = await ref.watch(packReaderProvider).nodeNames({
    for (final ride in rides) ...[ride.from, ride.to],
  });
  return (rides, names);
});
