import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart' show VisitSummary;

import '../../../app/session_providers.dart';

/// 환승역 하나의 「이 역에 가 봤음」 상태 (DESIGN §5.2·§7.5). [hub]는 환승역 ID(`sh_` + 노드 ID)다.
/// 승강장 노드 → 환승역을 아직 읽지 못했으면 null이다.
final hubVisitProvider = Provider.autoDispose.family<HubVisitState?, String>((ref, hub) {
  final hubOf = ref.watch(stationHubsProvider).value;
  if (hubOf == null) return null;
  final network = ref.watch(networkProvider);
  return hubVisitState(
    network,
    hub: hub,
    // 떨어진 옛 자리(博多（旧）)의 방문은 넣지 않는다. 그 자리의 화면이 따로 본다 ([stationVisitsProvider])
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
