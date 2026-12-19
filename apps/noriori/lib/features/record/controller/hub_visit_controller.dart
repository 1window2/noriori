import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart' show VisitSummary;

import '../../../app/session_providers.dart';

/// 환승역 하나의 「이 역에 가 봤음」 상태 (DESIGN §5.2·§7.5). [hub]는 환승역 ID(`sh_` + 노드 ID)다.
/// 승강장 노드 → 환승역을 아직 읽지 못했으면 null이다.
final hubVisitProvider = Provider.autoDispose.family<HubVisitState?, String>((ref, hub) {
  final hubOf = ref.watch(stationHubsProvider).value;
  if (hubOf == null) return null;
  return hubVisitState(
    ref.watch(networkProvider),
    hub: hub,
    hubOf: hubOf,
    visits: [
      for (final visit in ref.watch(visitsProvider).value ?? const <VisitSummary>[])
        (id: visit.visitId.value, node: visit.node, tone: visit.tone),
    ],
    alighted: ref.watch(alightedNodesProvider).value ?? const {},
    edges: ref.watch(riddenEdgeTonesProvider),
    day: ref.watch(todayProvider),
  );
});

/// 지도에서 누른 승강장 노드들이 든 환승역. 라우터가 통합 노드를 눌러 연 팝업·시트에 넘긴다.
final hubOfNodesProvider = Provider<String? Function(Iterable<String> nodes)>((ref) {
  final hubOf = ref.watch(stationHubsProvider).value ?? const <String, String>{};
  return (nodes) {
    for (final node in nodes) {
      if (hubOf[node] case final hub?) return hub;
    }
    return null;
  };
});
