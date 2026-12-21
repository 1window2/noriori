import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart' show RideNodeIndex, RideSummary;

import '../../../app/session_providers.dart';
import 'ride_filter.dart';

export 'ride_filter.dart';

/// 탑승 기록 목록이 열린 자리 (DESIGN §8.2). 기록 탭 첫 화면, 한 노선의 기록(`/rides?line=`), 한 역을 지난 기록(`/rides?station=`).
/// [station]은 역 노드 ID나 환승역 ID(`sh_` + 노드 ID)다.
final class RideScope {
  const RideScope({this.lineId, this.station});

  static const home = RideScope();

  final String? lineId;
  final String? station;

  @override
  bool operator ==(Object other) => other is RideScope && other.lineId == lineId && other.station == station;

  @override
  int get hashCode => Object.hash(lineId, station);
}

/// 목록마다의 찾기·거르기·정렬 상태. 기록 탭 첫 화면의 것은 탭을 오가도 남는다(기록 탭 화면이 늘 지켜본다).
final rideQueryProvider = NotifierProvider.autoDispose.family<RideQueryController, RideQuery, RideScope>(
  RideQueryController.new,
);

final class RideQueryController extends Notifier<RideQuery> {
  RideQueryController(this.scope);

  final RideScope scope;

  @override
  RideQuery build() => const RideQuery();

  /// 돋보기. 열려 있으면 검색어를 지우고 닫는다.
  void toggleSearch() => state = state.searchOpen ? state.copyWith(searchOpen: false, text: '') : state.copyWith(searchOpen: true);

  void closeSearch() => state = state.copyWith(searchOpen: false, text: '');

  void setText(String text) => state = state.copyWith(text: text);

  void setFilter(RideFilter filter) => state = state.copyWith(filter: filter);

  void setSort(RideSort sort) => state = state.copyWith(sort: sort);

  /// 「필터 초기화」. 거르기와 검색어를 지운다. 정렬은 그대로다.
  void resetFilter() => state = state.copyWith(filter: const RideFilter(), text: '');
}

/// 역 기준 목록이 보는 노드. 환승역에 든 역이면 그 환승역의 모든 노드, 아니면 역 묶음의 모든 노드다.
Set<String> stationScopeNodes(Network network, Map<String, String> hubOf, String station) {
  final hub = station.startsWith('sh_') ? station : hubOf[station];
  final seeds = {
    if (!station.startsWith('sh_')) station,
    if (hub != null)
      for (final MapEntry(key: node, value: of) in hubOf.entries)
        if (of == hub) node,
  };
  // 환승역 ID에 든 노드가 판에 없으면(판이 바뀜) 환승역 ID가 가리키는 노드 하나를 본다
  if (seeds.isEmpty && hub != null) seeds.add(hub.substring(3));
  return {for (final node in seeds) ...network.stationNodes(node)};
}

/// 그 노선을 지난 기록 (`/rides?line=`, 노선 상세의 「이 노선의 기록」).
final rideIdsForLineProvider = StreamProvider.autoDispose.family<Set<RideId>, String>(
  (ref, lineId) => ref.watch(recordQueriesProvider).watchRideIdsForLine(lineId),
);

/// 그 역(환승역·역 묶음 전체)을 지난 기록과 역할(승하차·통과) (`/rides?station=`, 역 시트의 「이 역을 지난 기록」).
final rideRolesAtStationProvider = StreamProvider.autoDispose.family<Map<RideId, NodeRole>, String>((ref, station) async* {
  final hubOf = await ref.watch(stationHubsProvider.future);
  final nodes = stationScopeNodes(ref.watch(networkProvider), hubOf, station);
  yield* ref.watch(recordQueriesProvider).watchRideRolesForNodes(nodes);
});

/// 살아 있는 모든 기록의 역.
final rideNodeIndexProvider = StreamProvider.autoDispose<Map<RideId, RideNodeIndex>>(
  (ref) => ref.watch(recordQueriesProvider).watchAllRideNodes(),
);

/// 실시간 찾기의 색인. 내 기록에 나온 표시 역과 노선만 이름을 읽는다(신호장·분기점은 뺀다).
final rideSearchIndexProvider = FutureProvider.autoDispose<RideSearchIndex>((ref) async {
  final nodes = await ref.watch(rideNodeIndexProvider.future);
  final rides = await ref.watch(rideSummariesProvider.future);
  final network = ref.watch(networkProvider);
  final reader = ref.watch(packReaderProvider);
  final shown = {
    for (final at in nodes.values)
      for (final node in at.all)
        if (network.isShown(node)) node,
  };
  final lines = {
    for (final ride in rides) ...{...ride.lineIds, ?ride.lineId},
  };
  return RideSearchIndex(
    nodes: nodes,
    nodeNames: await reader.nameTexts('node', shown),
    lineNames: await reader.nameTexts('line', lines),
  );
});

/// 기록이 지난 노선의 회사 갈래. 탄 날짜에 맡은 회사로 가린다.
Set<RailTone> rideTones(Network network, RideSummary ride) {
  final raw = ride.shownDate;
  final date = raw == null ? null : DateSpan.parse(raw);
  return {
    for (final lineId in {...ride.lineIds, ?ride.lineId}) ...lineTones(network, lineId, date: date),
  };
}

/// 목록에 보일 기록. [total]은 거르기 전 그 자리의 건수, [roles]는 역 기준 목록에서 기록마다 그 역의 역할이다.
///
/// [rides]는 거르고 정렬한 차례, [rows]는 그것을 한 번에 기록 묶음으로 붙여 세운 화면의 줄이다([groupRides]).
final class RideListResult {
  RideListResult({required this.rides, required this.total, this.roles = const {}, List<RideRow>? rows})
      : rows = rows ?? [for (final ride in rides) (ride: ride, part: BracketPart.none)];

  final List<RideSummary> rides;
  final List<RideRow> rows;
  final int total;
  final Map<RideId, NodeRole> roles;
}

/// 자리([RideScope])로 고르고, 찾고 거른 뒤 정렬한 기록.
final rideListResultProvider = Provider.autoDispose.family<AsyncValue<RideListResult>, RideScope>((ref, scope) {
  final all = ref.watch(rideSummariesProvider);
  final query = ref.watch(rideQueryProvider(scope));
  final network = ref.watch(networkProvider);
  final today = ref.watch(todayProvider);
  AsyncValue<Set<RideId>>? only;
  var roles = const <RideId, NodeRole>{};
  if (scope.lineId case final lineId?) {
    only = ref.watch(rideIdsForLineProvider(lineId));
  } else if (scope.station case final station?) {
    final found = ref.watch(rideRolesAtStationProvider(station));
    roles = found.value ?? const {};
    only = found.whenData((value) => value.keys.toSet());
  }
  // 검색어가 있을 때만 색인을 읽는다. 읽는 동안에는 기록에 적힌 이름으로만 견준다
  final index = query.text.trim().isEmpty
      ? const RideSearchIndex()
      : ref.watch(rideSearchIndexProvider).value ?? const RideSearchIndex();
  if (only != null && !only.hasValue) {
    return only.hasError ? AsyncValue.error(only.error!, only.stackTrace ?? StackTrace.empty) : const AsyncValue.loading();
  }
  return all.whenData((rides) {
    final within = only?.value;
    final scoped = within == null ? rides : [for (final ride in rides) if (within.contains(ride.rideId)) ride];
    final sorted = applyRideQuery(scoped, query, tonesOf: (ride) => rideTones(network, ride), index: index, today: today);
    return RideListResult(
      rides: sorted,
      rows: groupRides(sorted, query.sort),
      total: scoped.length,
      roles: roles,
    );
  });
});

/// `/rides` 화면의 제목. 주소에 제목이 없으면 노선·역의 지금 언어 이름이다.
final rideScopeTitleProvider = FutureProvider.autoDispose.family<String, RideScope>((ref, scope) async {
  if (scope.lineId case final lineId?) return ref.watch(nameBookProvider).lines[lineId] ?? lineId;
  final station = scope.station;
  if (station == null) return '';
  final node = station.startsWith('sh_') ? station.substring(3) : station;
  return (await ref.watch(packReaderProvider).nodeNames([node]))[node] ?? node;
});

/// 한 노선·한 역의 기록 목록 주소(`/rides?line=…`·`/rides?station=…`). [title]은 앱 바 제목이다.
String ridesLocation({String? lineId, String? station, String? title}) => Uri(
      path: '/rides',
      queryParameters: {'line': ?lineId, 'station': ?station, 'title': ?title},
    ).toString();
