import 'package:drift/drift.dart';
import 'package:noriori_core/noriori_core.dart';

import '../db/user_db.dart';

/// 캐시 행을 쓰는 유일한 곳. 원본과 같은 트랜잭션 안에서 불린다.
///
/// 문장을 바로 보내지 않고 부른 쪽의 [Batch]에 싣는다. 기록마다 DB 격리를 여러 번 오가면
/// 수천 건 가져오기와 전체 재해석이 기록 수에 비례해 느려진다 (9회차 점검 A09).
/// 실은 차례가 곧 실행 차례라, 지우기를 먼저 싣고 넣기를 뒤에 싣는다.
final class CacheWriter {
  const CacheWriter(this._db);

  final UserDb _db;

  void clearRide(Batch batch, String rideId) {
    batch.deleteWhere(_db.rideCacheTable, (t) => t.rideId.equals(rideId));
    batch.deleteWhere(_db.rideLegCacheTable, (t) => t.rideId.equals(rideId));
    batch.deleteWhere(_db.rideEdgeTable, (t) => t.rideId.equals(rideId));
    batch.deleteWhere(_db.rideNodeTable, (t) => t.rideId.equals(rideId));
  }

  /// [emptied]는 캐시 표를 방금 다 비웠다는 뜻이다. 전체 재해석이 기록마다 다시 지우지 않게 한다.
  void writeRide(Batch batch, String rideId, RideDerived derived, {bool emptied = false}) {
    if (!emptied) clearRide(batch, rideId);
    batch.insert(
      _db.rideCacheTable,
      RideCacheTableCompanion.insert(
        rideId: rideId,
        resolveStatus: derived.status.wire,
        date: Value(derived.date),
        km10: Value(derived.km10),
        effectiveLo: Value(derived.effectiveLo),
        effectiveHi: Value(derived.effectiveHi),
        pendingM: Value(derived.pendingMeters),
      ),
    );
    batch.insertAll(_db.rideLegCacheTable, [
      for (final leg in derived.legs)
        RideLegCacheTableCompanion.insert(
          rideId: rideId,
          seq: leg.seq,
          lineId: leg.lineId,
          routeId: leg.routeId,
          km10: leg.km10,
          shownLineId: Value(leg.shownLineId),
          resolveStatus: Value(leg.status.wire),
          demoted: Value(leg.demoted),
        ),
    ]);
    batch.insertAll(_db.rideEdgeTable, [
      for (final hit in derived.edges)
        RideEdgeTableCompanion.insert(
          edge: hit.edge,
          rideId: rideId,
          legSeq: hit.legSeq,
          unitOn: hit.unitOn,
          unitOff: hit.unitOff,
          effectiveLo: Value(hit.range == null ? derived.effectiveLo : hit.range!.lo),
          effectiveHi: Value(hit.range?.hi ?? derived.effectiveHi),
        ),
    ]);
    batch.insertAll(_db.rideNodeTable, [
      for (final hit in derived.nodes)
        RideNodeTableCompanion.insert(
          node: hit.node,
          rideId: rideId,
          role: hit.role.wire,
          effectiveHi: Value(hit.effectiveHi ?? derived.effectiveHi),
        ),
    ]);
  }

  void clearVisit(Batch batch, String visitId) =>
      batch.deleteWhere(_db.visitCacheTable, (t) => t.visitId.equals(visitId));

  void writeVisit(Batch batch, String visitId, VisitDerived derived) {
    final row = VisitCacheTableCompanion.insert(
      visitId: visitId,
      date: Value(derived.date),
      groupId: Value(derived.groupId),
    );
    batch.insert(_db.visitCacheTable, row, onConflict: DoUpdate((_) => row));
  }

  Future<void> clearAll() => _db.batch((batch) {
        for (final table in _db.cacheTables) {
          batch.deleteAll(table);
        }
      });
}
