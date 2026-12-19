import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import '../../../app/session_providers.dart';

export 'package:noriori_store/noriori_store.dart' show RideSummary, VisitSummary;

/// 이름은 지금 판의 값이다. 표기를 정정하면 옛 기록에도 보인다.
final rideListProvider = rideSummariesProvider;

/// 수정 화면이 여는 기록.
final rideProvider = FutureProvider.autoDispose.family<Ride?, String>(
  (ref, id) => ref.watch(sessionProvider).records.ride(RideId(id)),
);

/// 기록 경로 위의 표시 역과 이름. `여기서 갈아탐`을 고른다.
final rideStopsProvider = FutureProvider.autoDispose.family<Map<String, String>, String>((ref, id) async {
  final ride = await ref.watch(rideProvider(id).future);
  if (ride == null) return const {};
  final network = ref.watch(networkProvider);
  final nodes = [
    for (final expansion in RideInterpreter(network).expansions(ride))
      for (final node in expansion.nodes)
        if (network.isShown(node)) node,
  ];
  if (nodes.length < 3) return const {};
  final inside = nodes.sublist(1, nodes.length - 1);
  return ref.watch(packReaderProvider).nodeNames(inside);
});

/// 위치 미확인 표식의 양 끝 역 이름과 그 구간을 지난 기록 수 (DESIGN §7.3).
final markerFactsProvider = FutureProvider.autoDispose.family<(Map<String, String>, int), MapMarker>((ref, marker) async {
  final names = await ref.watch(packReaderProvider).nodeNames([marker.anchorNode, marker.toNode]);
  final rides = await ref.watch(recordQueriesProvider).countRidesOn(marker.edges);
  return (names, rides);
});

/// 역 하나의 지금 언어 이름을 읽는 길. 지도에서 역을 눌러 시트를 열 때 쓴다.
/// 화면과 라우터는 저장소 객체를 직접 들지 않는다 (ARCHITECTURE §2.2).
final stationNameProvider = Provider<Future<String?> Function(String node)>(
  (ref) => (node) async => (await ref.read(packReaderProvider).nodeNames([node]))[node],
);

final recordCommandsProvider = Provider<RecordCommands>(
  (ref) => RecordCommands(ref.watch(sessionProvider).records, ref.watch(nowProvider)),
);

/// 기록을 바꾸는 명령. 모든 변경은 `RecordStore.apply`를 지난다.
final class RecordCommands {
  const RecordCommands(this._records, this._now);

  final RecordStore _records;
  final int Function() _now;

  /// 되돌릴 수 있도록 저장된 변경을 돌려준다.
  Future<Change?> delete(RideId id) async {
    final ride = await _records.ride(id);
    if (ride == null) return null;
    return _records.apply(Change(before: [ride], after: [ride.withDeletedAt(_now())]));
  }

  /// 여러 기록을 한 변경으로 지운다. 되돌리기 한 번으로 모두 돌아온다 (DESIGN §8.2).
  Future<Change?> deleteAll(Iterable<RideId> ids) async {
    final rides = [
      for (final id in ids) ?await _records.ride(id),
    ];
    if (rides.isEmpty) return null;
    final at = _now();
    return _records.apply(Change(before: rides, after: [for (final ride in rides) ride.withDeletedAt(at)]));
  }

  /// 역 방문을 남긴다. 완주율과 거리에는 들지 않고 지도의 점만 칠한다 (DESIGN §5.2).
  ///
  /// [tone]은 환승역의 한 갈래(JR·JR 외)만 가 본 방문이다. null이면 역 전체 방문이다.
  Future<Change> addVisit({
    required String node,
    required String label,
    required String deviceId,
    required String id,
    RailTone? tone,
  }) {
    final now = _now();
    return _records.apply(
      Change(
        before: const [],
        after: [
          Visit(
            visitId: VisitId(id),
            nodeId: NodeId(node),
            nodeLabel: label,
            nodeExplicit: true,
            createdAt: now,
            updatedAt: now,
            deviceId: deviceId,
            tone: tone,
          ),
        ],
      ),
    );
  }

  /// 방문 여러 건을 지우고 하나를 남기는 편집을 한 변경으로 저장한다. 환승역 토글이 쓴다.
  /// 되돌리기 한 번으로 지운 방문이 돌아오고 남긴 방문은 삭제 표시가 된다. 바꿀 것이 없으면 null이다.
  Future<Change?> editVisits({
    required Iterable<VisitId> remove,
    ({String node, String label, RailTone? tone})? add,
    required String deviceId,
    required String id,
  }) async {
    final gone = [
      for (final visitId in remove) ?await _records.visit(visitId),
    ];
    if (gone.isEmpty && add == null) return null;
    final now = _now();
    return _records.apply(
      Change(
        before: gone,
        after: [
          for (final visit in gone) visit.withDeletedAt(now),
          if (add != null)
            Visit(
              visitId: VisitId(id),
              nodeId: NodeId(add.node),
              nodeLabel: add.label,
              nodeExplicit: true,
              createdAt: now,
              updatedAt: now,
              deviceId: deviceId,
              tone: add.tone,
            ),
        ],
      ),
    );
  }

  /// 역 방문을 지운다.
  Future<Change?> deleteVisit(VisitId id) async {
    final visit = await _records.visit(id);
    if (visit == null) return null;
    return _records.apply(Change(before: [visit], after: [visit.withDeletedAt(_now())]));
  }

  /// 한 역의 방문을 모두 지운다.
  Future<Change?> deleteVisits(Iterable<VisitId> ids) async {
    final visits = [
      for (final id in ids) ?await _records.visit(id),
    ];
    if (visits.isEmpty) return null;
    final at = _now();
    return _records.apply(Change(before: visits, after: [for (final visit in visits) visit.withDeletedAt(at)]));
  }

  /// 방문일을 고친다.
  Future<Change?> setVisitDate(VisitId id, String? date) async {
    final visit = await _records.visit(id);
    if (visit == null) return null;
    return _records.apply(Change(before: [visit], after: [visit.dated(date)]));
  }

  /// 고친 기록을 저장한다. 재해석은 저장과 같은 함수다.
  Future<Change> save(Ride before, Ride after) =>
      _records.apply(Change(before: [before], after: [after]));

  /// 되돌리기는 새 변경이다. 그 사이 나간 백업을 이긴다.
  Future<void> undo(Change change) => _records.apply(change.undo(now: _now()));
}
