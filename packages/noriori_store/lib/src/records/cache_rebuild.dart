import 'package:drift/drift.dart';
import 'package:noriori_core/noriori_core.dart';

import '../db/user_db.dart';
import 'cache_writer.dart';
import 'record_store.dart';

/// 캐시 키가 다르면 전부 다시 만든다. 한 트랜잭션이라 끝나지 않으면 없던 일이다.
///
/// 앱 빌드 번호가 키이므로 규칙을 고치고 올리는 것을 잊을 상수가 없다.
final class CacheRebuild {
  CacheRebuild(this._db, this._records);

  final UserDb _db;
  final RecordStore _records;

  /// 다시 만들었으면 참.
  Future<bool> runIfStale({required String edition, required int appBuild}) async {
    final state = await _db.select(_db.cacheStateTable).getSingleOrNull();
    if (state != null && state.edition == edition && state.appBuild == appBuild) {
      return false;
    }
    await _rebuild(edition: edition, appBuild: appBuild, compare: state != null);
    return true;
  }

  /// 원본 기록은 재해석 동안 바뀌지 않는다. 한 번 읽은 [rides]를 앞뒤 비교와 다시 쓰기가 함께 쓴다.
  Future<Map<String, RideOutcome>> _outcomes(List<Ride> rides) async {
    final legs = {
      for (final ride in rides)
        if (!ride.isDeleted && ride.legs.isNotEmpty) ride.id: ride.legs.first,
    };
    final rows = await _db.select(_db.rideCacheTable).get();
    final parts = <String, List<RideLegCacheRow>>{};
    for (final row in await (_db.select(_db.rideLegCacheTable)..orderBy([(t) => OrderingTerm(expression: t.rideId), (t) => OrderingTerm(expression: t.seq)])).get()) {
      (parts[row.rideId] ??= []).add(row);
    }
    // 스키마를 올린 직후에는 구간 캐시가 비어 있다. 그때는 기록 값만 견준다
    List<String>? linesOf(String ride, bool Function(RideLegCacheRow row) test) =>
        parts[ride] == null ? null : [for (final row in parts[ride]!) if (test(row)) row.lineId];
    bool resolved(RideLegCacheRow row) => row.resolveStatus == ResolveStatus.ok.wire || row.resolveStatus == ResolveStatus.partial.wire;
    return {
      for (final row in rows)
        if (legs[row.rideId] case final leg?)
          row.rideId: RideOutcome(
            lineId: leg.lineId.value,
            label: leg.lineLabel,
            status: row.resolveStatus,
            km10: row.km10,
            date: row.date,
            broken: linesOf(row.rideId, (leg) => !resolved(leg)),
            demoted: linesOf(row.rideId, (leg) => leg.demoted),
          ),
    };
  }

  /// 데이터나 규칙이 바뀌어 달라진 기록을 남긴다. 옛 판은 곧 없어져 다시 만들 수 없다.
  Future<void> _report(String edition, int appBuild, Map<String, RideOutcome> before, List<Ride> rides) async {
    final changes = diffRides(before, await _outcomes(rides));
    if (changes.isEmpty) return;
    final now = _records.now();
    // 같은 판과 빌드로 다시 만드는 일도 있다(판을 되돌렸다 올림). 그때마다 다른 내역이라 앞의 것을 덮지 않는다
    final taken = {for (final row in await _db.select(_db.changeReportTable).get()) row.id};
    var at = now;
    while (taken.contains('change-$edition-$appBuild-$at')) {
      at++;
    }
    await _db.into(_db.changeReportTable).insert(
          ChangeReportTableCompanion.insert(
            id: 'change-$edition-$appBuild-$at',
            createdAt: now,
            updatedAt: now,
            deviceId: '',
            edition: edition,
            body: encodeRideChanges(changes),
          ),
        );
  }

  Future<void> _rebuild({required String edition, required int appBuild, required bool compare}) =>
      _db.transaction(() async {
        final rides = [
          for (final ride in await _records.allRides())
            if (!ride.isDeleted) ride,
        ];
        final visits = [
          for (final visit in await _records.allVisits())
            if (!visit.isDeleted) visit,
        ];
        final before = compare ? await _outcomes(rides) : null;
        final caches = CacheWriter(_db);
        await caches.clearAll();
        final interpreter = _records.interpreter;
        // 방금 다 비웠으므로 기록마다 다시 지우지 않는다. 넣는 차례는 기록 차례 그대로다
        for (var start = 0; start < rides.length; start += RecordStore.writeChunk) {
          await _db.batch((batch) {
            for (final ride in rides.skip(start).take(RecordStore.writeChunk)) {
              caches.writeRide(batch, ride.id, interpretRideIsolated(interpreter, ride), emptied: true);
            }
          });
        }
        for (var start = 0; start < visits.length; start += RecordStore.writeChunk) {
          await _db.batch((batch) {
            for (final visit in visits.skip(start).take(RecordStore.writeChunk)) {
              caches.writeVisit(batch, visit.id, interpretVisitIsolated(interpreter, visit));
            }
          });
        }
        await _db.into(_db.cacheStateTable).insert(
              CacheStateTableCompanion.insert(edition: edition, appBuild: appBuild),
            );
        if (before != null) await _report(edition, appBuild, before, rides);
      });
}
