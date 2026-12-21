import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/session_providers.dart';

/// 삭제 표시된 기록과 역 방문. 최근에 지운 것이 위다.
final deletedRecordsProvider = FutureProvider.autoDispose<List<UserRecord>>((ref) async {
  ref.watch(lastChangeProvider);
  final records = ref.watch(sessionProvider).records;
  final all = <UserRecord>[...await records.deletedRides(), ...await records.deletedVisits()];
  return all..sort((a, b) => (b.deletedAt ?? 0).compareTo(a.deletedAt ?? 0));
});

/// 가져온 파일별 기록. 키는 `출처:파일 이름`이고 파일 이름을 적기 전 기록은 출처뿐이다.
/// 파일 전체를 한 번에 지운다 (DESIGN §8.2).
final importedFilesProvider = FutureProvider.autoDispose<Map<String, List<Ride>>>((ref) async {
  ref.watch(lastChangeProvider);
  final rides = await ref.watch(sessionProvider).records.allRides();
  final files = <String, List<Ride>>{};
  for (final ride in rides) {
    final source = ride.importSource;
    if (source != null && !ride.isDeleted) (files[source] ??= []).add(ride);
  }
  return files;
});

final deletedCommandsProvider = Provider<DeletedCommands>((ref) => DeletedCommands(ref));

final class DeletedCommands {
  const DeletedCommands(this._ref);

  final Ref _ref;

  /// 여정째 지운 기록이면 여정도 함께 되살린다. 여정 없이 살아나면 묶음이 사라진다.
  ///
  /// 여정을 먼저 지워 되살릴 기간([restoreDays]일)이 지났거나 삭제 표시까지 지워졌으면 이름이 남아 있지
  /// 않다. 그때는 기록만 여정 없이 되살린다.
  Future<Change> restore(UserRecord record) async {
    final records = _ref.read(sessionProvider).records;
    final now = _ref.read(nowProvider)();
    final tripId = record is Ride ? record.tripId : null;
    final trip = tripId == null ? null : await records.trip(tripId);
    if (record is Ride && tripId != null && (trip == null || (trip.isDeleted && !isRestorable(trip, now: now)))) {
      return records.apply(Change(before: [record], after: [record.inTrip(null).withDeletedAt(null)]));
    }
    final before = [record, if (trip != null && trip.isDeleted) trip];
    return records.apply(Change(before: before, after: [for (final r in before) r.withDeletedAt(null)]));
  }

  Future<Change> deleteAll(List<Ride> rides) {
    final at = _ref.read(nowProvider)();
    return _ref.read(sessionProvider).records.apply(
          Change(before: rides, after: [for (final ride in rides) ride.withDeletedAt(at)]),
        );
  }

  /// 가져온 파일 하나의 기록을 양 끝 승하차로 바꾼다 (DESIGN §10.2 일괄 바꾸기, §2.8 M). 지우지 않은 기록 가운데
  /// 끝이 통과인 것만 바꾸고 다른 값은 그대로다. 바꿀 것이 없으면 null이다.
  ///
  /// 구조상 서지 않는 끝(분기점·신호장)은 켜도 해석이 통과로 읽으므로 바꾸지도 세지도 않는다 (DESIGN §2.8 해석 규칙).
  Future<Change?> filesAlight(List<Ride> rides) {
    final at = _ref.read(nowProvider)();
    final interpreter = RideInterpreter(_ref.read(networkProvider));
    final before = <Ride>[];
    final after = <Ride>[];
    for (final ride in rides) {
      if (ride.isDeleted || (ride.fromAlighted && ride.toAlighted)) continue;
      final ends = interpreter.endStops(ride);
      final from = ride.fromAlighted || ends.from;
      final to = ride.toAlighted || ends.to;
      if (from == ride.fromAlighted && to == ride.toAlighted) continue;
      before.add(ride);
      after.add(ride.piece(
        id: ride.rideId,
        legs: ride.legs,
        transferNodes: ride.transferNodes,
        fromAlighted: from,
        toAlighted: to,
        updatedAt: at,
        deletedAt: null,
      ));
    }
    if (before.isEmpty) return Future.value();
    return _ref.read(sessionProvider).records.apply(Change(before: before, after: after));
  }

  Future<void> undo(Change change) =>
      _ref.read(sessionProvider).records.apply(change.undo(now: _ref.read(nowProvider)()));
}
