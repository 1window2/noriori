import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart' show VisitSummary;

import '../../../app/session_providers.dart';

/// 환승역 [hub]의 승강장마다 거기서 승하차한 기록이 탄, 그 승강장에 닿는 구간. 지나가기만 한 기록의 선은 들지 않는다.
final hubAlightedEdgesProvider = StreamProvider.autoDispose.family<Map<String, Set<int>>, String>((ref, hub) {
  final hubOf = ref.watch(stationHubsProvider).value ?? const <String, String>{};
  final nodes = {for (final MapEntry(key: node, value: of) in hubOf.entries) if (of == hub) node};
  return ref.watch(recordQueriesProvider).watchAlightedEdges(
        today: ref.watch(todayProvider),
        nodes: nodes,
        edges: edgesTouching(ref.watch(networkProvider), nodes),
      );
});

/// 환승역 하나의 「이 역에 가 봤음」 상태 (DESIGN §5.2·§7.5). [hub]는 환승역 ID(`sh_` + 노드 ID)다.
/// 승강장 노드 → 환승역이나 내린 기록의 선을 아직 읽지 못했으면 null이다.
final hubVisitProvider = Provider.autoDispose.family<HubVisitState?, String>((ref, hub) {
  final hubOf = ref.watch(stationHubsProvider).value;
  final rodeAt = ref.watch(hubAlightedEdgesProvider(hub)).value;
  if (hubOf == null || rodeAt == null) return null;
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
    rodeAt: rodeAt,
    edges: ref.watch(riddenEdgeTonesProvider),
    day: ref.watch(todayProvider),
  );
});
