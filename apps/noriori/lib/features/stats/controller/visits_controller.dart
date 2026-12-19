import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/session_providers.dart';

/// 방문 역 화면이 보는 값.
final class VisitsData {
  const VisitsData({required this.total, required this.closed, required this.byPref, this.boarded = 0});

  final int total;
  final int closed;

  /// 승하차로 밟은 역. 나머지([visitedOnly])는 역 방문으로만 들른 역이고 둘의 합이 [total]이다 (14회차).
  final int boarded;

  int get visitedOnly => total - boarded;

  /// (도도부현 번호, 역 수). 많은 곳이 먼저다.
  final List<(int, int)> byPref;

  int get unknown => total - byPref.fold(0, (sum, row) => sum + row.$2);
}

/// 가 본 역 가운데 승하차로 밟은 역 묶음 수. 역 방문으로만 들른 역은 나머지([VisitsData.visitedOnly])라 둘은 겹치지 않는다 (14회차).
int boardedCount(NetworkData data, Iterable<String> alighted, Set<int> stepped) => {
      for (final node in alighted) ?data.groupNumbers[data.nodeGroups[node]],
    }.intersection(stepped).length;

/// 방문 역 수는 역 방문과 승하차역의 합이다. 완주율과 별도 지표다 (DESIGN §5.2).
final visitsDataProvider = FutureProvider.autoDispose<VisitsData>((ref) async {
  final stepped = ref.watch(stationMarksProvider).stepped;
  final network = ref.watch(networkProvider);
  final alighted = ref.watch(alightedNodesProvider).value ?? const <String>{};
  final prefs = await ref.watch(packReaderProvider).groupPrefs(stepped);
  return VisitsData(
    total: stepped.length,
    closed: stepped.difference(network.openGroups).length,
    boarded: boardedCount(network.data, alighted, stepped),
    byPref: stationsByPref(stepped, prefs),
  );
});
