import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori_core/noriori_core.dart';

import 'session_providers.dart';

// 지도 스포트라이트의 상태와 드나들기 (DESIGN §7.2 「지도 스포트라이트」). 들어오는 화면(기록)과 그리는 화면(지도)이 서로를 모르므로 여기서 만난다.

/// 스포트라이트의 대상.
@immutable
final class MapSpotlightTarget {
  const MapSpotlightTarget({required this.ref, this.day, this.anchorNodeId, this.recordable = true, this.routeId, this.dateUnknown = false});

  final SpotlightRef ref;

  /// 들어온 화면이 고른 날짜. 없으면 지금 모습이다.
  final DateSpan? day;

  /// 기준역. 화면이 열린 역이다(열차 화면에서 고른 출발역이 아니다).
  final String? anchorNodeId;

  /// 카드에 「기록하기」를 단다. 열차·운행 계통 화면에서 들어왔으면 돌아가는 곳이 그 화면이라 달지 않는다.
  final bool recordable;

  /// 들어온 줄이 가리키던 노선의 계통. 「기록하기」가 그 줄을 눌렀을 때와 같은 계통을 연다. 노선 전체를 비췄으면 null이다.
  final String? routeId;

  /// 이 역에서 이제 다니지 않는 줄이었다. 노선이 살아 있어도 「기록하기」는 날짜 모름으로 연다.
  final bool dateUnknown;

  MapSpotlightTarget withRef(SpotlightRef ref) =>
      MapSpotlightTarget(ref: ref, day: day, anchorNodeId: anchorNodeId, recordable: recordable, routeId: routeId, dateUnknown: dateUnknown);

  /// 카메라를 새로 맞출 만큼 다른 대상인가. 갈래만 바뀐 열차는 같은 대상이다.
  bool sameSubject(MapSpotlightTarget? other) =>
      other != null &&
      other.day == day &&
      other.anchorNodeId == anchorNodeId &&
      switch ((ref, other.ref)) {
        (SpotTrain(:final trainId), SpotTrain(trainId: final before)) => trainId == before,
        (final a, final b) => a == b,
      };

  @override
  bool operator ==(Object other) =>
      other is MapSpotlightTarget &&
      other.ref == ref &&
      other.day == day &&
      other.anchorNodeId == anchorNodeId &&
      other.recordable == recordable &&
      other.routeId == routeId &&
      other.dateUnknown == dateUnknown;

  @override
  int get hashCode => Object.hash(ref, day, anchorNodeId, recordable, routeId, dateUnknown);
}

/// 지금 보이는 대상. 스포트라이트가 아니면 null이다.
final spotlightProvider = NotifierProvider<Spotlight, MapSpotlightTarget?>(Spotlight.new);

final class Spotlight extends Notifier<MapSpotlightTarget?> {
  @override
  MapSpotlightTarget? build() => null;

  /// 마지막으로 끝낼 때 지도의 앞 자리로 돌아가지 않는다: 다른 역이나 노선으로 지도를 옮기는 길이다.
  bool get discarded => _discarded;
  bool _discarded = false;

  void show(MapSpotlightTarget target) {
    ref.read(spotlightPickProvider.notifier).pick(null);
    state = target;
  }

  /// 갈래를 바꾼다. 고른 역은 놓는다.
  void showBranch(int index) {
    final target = state;
    if (target == null) return;
    if (target.ref case SpotTrain(:final trainId)) show(target.withRef(SpotTrain(trainId, branchIndex: index)));
  }

  void close({bool discard = false}) {
    if (state == null) return;
    _discarded = discard;
    ref.read(spotlightPickProvider.notifier).pick(null);
    state = null;
  }
}

/// 스포트라이트에서 누른 역(노드). 기준역은 그대로다.
final spotlightPickProvider = NotifierProvider<SpotlightPick, String?>(SpotlightPick.new);

final class SpotlightPick extends Notifier<String?> {
  @override
  String? build() => null;

  void pick(String? node) => state = node;
}

/// 기준역으로 다시 맞추라는 부탁. 카드가 늘리고 지도가 듣는다.
final spotlightRefocusProvider = NotifierProvider<SpotlightRefocus, int>(SpotlightRefocus.new);

final class SpotlightRefocus extends Notifier<int> {
  @override
  int build() => 0;

  void ask() => state++;
}

/// 팩의 역 좌표 전부. 기준역·정차역의 자리와 통과역이 보이는 배율을 잰다.
/// 스포트라이트의 provider는 실패해도 스스로 다시 하지 않는다: 다시 하는 동안(기본값이면 38초까지) 카드가 실패를 알리지 못한다. 「다시 시도」가 다시 읽는다.
final spotPlacesProvider = FutureProvider<SpotPlaces>((ref) async {
  final db = ref.watch(sessionProvider).db;
  final (nodes, platforms) = await (
    db.customSelect('SELECT node_id, lat, lon FROM master.node_position WHERE lat IS NOT NULL AND lon IS NOT NULL').get(),
    db.customSelect('SELECT hub_id, cluster_id, node_id, line_id, lat, lon FROM master.station_platform ORDER BY hub_id, cluster_id, node_id, line_id').get(),
  ).wait;
  return SpotPlaces(
    nodes: {for (final row in nodes) row.read<String>('node_id'): (row.read<double>('lat'), row.read<double>('lon'))},
    platforms: [
      for (final row in platforms)
        StationPlatform(
          hub: row.read('hub_id'),
          cluster: row.read('cluster_id'),
          node: row.read('node_id'),
          line: row.readNullable('line_id'),
          lat: row.read('lat'),
          lon: row.read('lon'),
        ),
    ],
  );
}, retry: (_, _) => null);

final spotlightResolverProvider = FutureProvider<SpotlightResolver>((ref) async {
  final network = ref.watch(networkProvider);
  final (marks, places) = await (ref.watch(routeMarksProvider.future), ref.watch(spotPlacesProvider.future)).wait;
  return SpotlightResolver(network, marks.hues, places: places);
}, retry: (_, _) => null);

/// 지금 대상의 꼴. 읽는 중이거나 그릴 선로가 없으면 값이 null이다.
final spotlightShapeProvider = Provider<AsyncValue<SpotlightShape?>>((ref) {
  final target = ref.watch(spotlightProvider);
  if (target == null) return const AsyncData(null);
  return ref.watch(spotlightResolverProvider).whenData(
        (resolver) => resolver.resolve(target.ref, day: target.day, anchorNodeId: target.anchorNodeId),
      );
});

/// 스포트라이트를 끝낼 때 돌아갈 화면과, 그 화면들이 이어받을 상태.
final spotlightReturnProvider = Provider<SpotlightReturn>((ref) => SpotlightReturn());

/// 들어올 때 쌓여 있던 화면의 상태를 떠 두었다가 다시 만들어진 화면에 한 번만 돌려준다.
///
/// 지도로 가면 쌓인 화면이 모두 사라지고, 돌아오면 같은 경로로 새로 만들어진다. 새 화면은 [take]로 제 상태를 받으면 다시 읽지 않는다. 화면마다
/// 스스로 이름([keep])을 걸어 두므로 들어온 화면 밑에 쌓인 화면(검색 → 열차)도 함께 돌아온다.
final class SpotlightReturn {
  final _savers = <({String key, Object? Function() save})>[];
  final _held = <String, List<Object>>{};
  RouteMatchList? _route;

  /// 돌아갈 화면이 있다.
  bool get hasRoute => _route != null;

  /// 화면 [key]가 살아 있는 동안 상태를 뜨는 함수를 걸어 둔다. 돌려준 함수로 푼다.
  VoidCallback keep(String key, Object? Function() save) {
    final entry = (key: key, save: save);
    _savers.add(entry);
    return () => _savers.remove(entry);
  }

  /// 지금 쌓인 화면을 뜬다. [route]가 null이면 지도에서 바로 들어온 것이라 돌아갈 화면이 없다.
  void capture(RouteMatchList? route) {
    clear();
    _route = route;
    if (route == null) return;
    for (final (:key, :save) in _savers) {
      if (save() case final state?) (_held[key] ??= []).add(state);
    }
  }

  /// 화면 [key]의 떠 둔 상태. 한 번 받으면 없어진다. 같은 이름이 여럿이면 아래에 쌓인 것부터다.
  T? take<T extends Object>(String key) {
    // 스포트라이트가 떠 있는 동안 새로 연 화면은 돌아온 화면이 아니다
    if (_route != null) return null;
    final list = _held[key];
    if (list == null || list.isEmpty || list.first is! T) return null;
    return list.removeAt(0) as T;
  }

  /// 돌아갈 경로를 내주고, 이때부터 [take]가 상태를 돌려준다.
  RouteMatchList? release() {
    final route = _route;
    _route = null;
    return route;
  }

  void clear() {
    _route = null;
    _held.clear();
  }
}

/// 지금 화면이 지도 탭 그대로인가. 위에 쌓인 화면이 없어야 한다.
bool _onMap(RouteMatchList at) => at.uri.path == '/map' && at.matches.length == 1;

/// [target]을 지도에 비춘다. 이미 스포트라이트면(그 위에 연 역 상세의 지도 단추) 대상만 바꾸고 처음 돌아갈 화면은 그대로 둔다.
void openSpotlight(BuildContext context, WidgetRef ref, MapSpotlightTarget target) {
  // 키보드가 남으면 줄어든 지도에 맞춘다
  FocusManager.instance.primaryFocus?.unfocus();
  final router = GoRouter.of(context);
  final at = router.routerDelegate.currentConfiguration;
  final onMap = _onMap(at);
  if (ref.read(spotlightProvider) == null) ref.read(spotlightReturnProvider).capture(onMap ? null : at);
  ref.read(spotlightProvider.notifier).show(target);
  if (!onMap) router.go('/map');
}

/// ✕와 뒤로. 들어온 화면으로 돌아간다.
void leaveSpotlight(BuildContext context, WidgetRef ref) {
  final route = ref.read(spotlightReturnProvider).release();
  ref.read(spotlightProvider.notifier).close();
  if (route != null) GoRouter.of(context).restore(route);
}

/// 지도를 다른 역이나 노선으로 옮기는 화면이 먼저 부른다. 스포트라이트를 끝내고 돌아갈 화면을 버린다.
void exitSpotlight(WidgetRef ref) {
  if (ref.read(spotlightProvider) == null) return;
  ref.read(spotlightReturnProvider).clear();
  ref.read(spotlightProvider.notifier).close(discard: true);
}
