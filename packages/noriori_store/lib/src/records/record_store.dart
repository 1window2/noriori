import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_core/noriori_core.dart' as core show previewMerge, previewRevert;

import '../db/user_db.dart';
import 'cache_writer.dart';
import 'record_mapper.dart';

/// 얻은 배지의 설정 키. 값은 배지 이름의 JSON 목록이다 (DESIGN §3.3).
const badgeSetting = 'badges.earned';

/// 「곧 탈 구간」의 지난 예정을 「그대로 두기」로 확인한 마지막 날(JST, `YYYY-MM-DD`) (DESIGN §5.5).
/// 그날까지 탈 날이 온 예정 기록은 다시 묻지 않는다. 기록을 고치지 않고 이 값 하나만 쓴다.
const plannedAckSetting = 'planned.ack_through';

/// 백업에 넣는 설정. `device_id`와 폴더 주소처럼 기기에 묶인 값은 옮기지 않는다.
/// 얻은 배지도 넣는다: 한 번 얻은 배지는 기기를 바꾸거나 복원해도 잃지 않는다(9회차 점검 A17).
const backedUpSettings = ['theme', 'language', 'carryover', 'show_closed', 'show_archive', 'show_branches', badgeSetting, plannedAckSetting];

/// 사용자 기록을 쓰는 유일한 곳. 동기화가 끼어들 자리도 여기다.
///
/// 원본 행과 그 기록의 캐시를 한 트랜잭션에 쓰므로 둘을 맞추는 절차가 따로 없다.
final class RecordStore {
  RecordStore(this._db, {required this.interpreter, required this.now})
      : _caches = CacheWriter(_db);

  final UserDb _db;
  final CacheWriter _caches;
  final RecordInterpreter interpreter;

  /// UTC 밀리초. 시험에서 시계를 움직일 수 있게 받는다.
  final int Function() now;

  /// [change]를 저장하고 시각이 찍힌 변경을 돌려준다. 되돌리기는 이 반환값으로 만든다.
  ///
  /// 지금 시각은 표마다 한 번에 읽고 쓰기는 [writeChunk]행씩 batch로 보낸다. 수천 건 가져오기도
  /// 변경 하나라 행마다 DB 격리를 오가면 그만큼 느려진다 (9회차 점검 A09).
  Future<Change> apply(Change change) => _db.transaction(() async {
        final at = now();
        final rows = _inWriteOrder(change.after);
        final stamps = await _stampsOf(rows);
        final trips = await _tripsOf(rows);
        final written = <UserRecord>[];
        for (var start = 0; start < rows.length; start += writeChunk) {
          await _db.batch((batch) {
            for (final row in rows.skip(start).take(writeChunk)) {
              final stamped = _sound(row, trips).stamped(nextStamp(now: at, previous: stamps.of(row)));
              // 같은 행이 한 변경에 두 번 들어오면 뒤의 것이 앞의 것보다 뒤 시각을 받는다
              stamps.put(stamped);
              _write(batch, stamped);
              if (stamped is Trip) trips.add(stamped.id);
              written.add(stamped);
            }
          });
        }
        return Change(before: change.before, after: written);
      });

  /// 한 batch에 싣는 행 수. 해석은 batch를 싣는 동안 부른 쪽 격리에서 돈다. 한 번에 다 실으면 그동안
  /// 화면이 멈추고 보낼 문장이 메모리에 쌓인다. 묶음 사이에서 화면이 한 번씩 돈다.
  static const writeChunk = 100;

  /// 병합 복원. 시각을 새로 찍지 않는다. 찍으면 옛 파일이 뒤따르는 새 파일을 이긴다.
  ///
  /// 들어온 행 수를 돌려준다. 전체가 한 트랜잭션이라 도중에 죽으면 없던 일이다.
  Future<int> merge(BackupContents contents) => _db.transaction(() async {
        final all = _inWriteOrder(contents.all);
        final stamps = await _stampsOf(all);
        final trips = await _tripsOf(all);
        final at = now();
        var taken = 0;
        for (var start = 0; start < all.length; start += writeChunk) {
          await _db.batch((batch) {
            for (final incoming in all.skip(start).take(writeChunk)) {
              if (!incomingRowWins(local: stamps.of(incoming), incoming: incoming, now: at)) continue;
              final row = _sound(incoming, trips);
              stamps.put(row);
              _write(batch, row);
              if (row is Trip) trips.add(row.id);
              taken++;
            }
          });
        }
        for (final MapEntry(:key, :value) in contents.settings.entries) {
          if (!backedUpSettings.contains(key)) continue;
          if (key == badgeSetting) {
            await _mergeBadges(value);
            continue;
          }
          if (key == plannedAckSetting) {
            await _mergePlannedAck(value);
            continue;
          }
          // 옛 파일이 지금 고른 설정을 덮지 않는다. 재설치 뒤처럼 빈 값만 채운다
          await _db.into(_db.settingTable).insert(
                SettingTableCompanion.insert(key: key, value: value),
                mode: InsertMode.insertOrIgnore,
              );
        }
        return taken;
      });

  /// [contents]를 병합하면 지금 기록에서 달라지는 것. 병합과 같은 판정이고 아무것도 쓰지 않는다.
  ///
  /// 안내일 뿐이다. 그 사이 기록이 바뀌어도 [merge]는 그때의 시각으로 다시 고른다.
  /// [ownDevice]를 주면 처음 보는 기기의 기록이 들어오는지도 센다(남에게 받은 파일일 수 있을 때).
  Future<MergePreview> previewMerge(BackupContents contents, {String? ownDevice}) async => core.previewMerge(
        local: await snapshot(),
        incoming: contents,
        now: now(),
        interpreter: interpreter,
        ownDevice: ownDevice,
      );

  /// [to]로 되돌리면 지금 기록에서 달라지는 것. 아무것도 쓰지 않는다.
  Future<MergePreview> previewRevert(BackupContents to) async => core.previewRevert(
        local: await snapshot(),
        snapshot: to,
        now: now(),
        interpreter: interpreter,
      );

  /// 스냅샷 [to]의 상태로 되돌린다. 통째로 바꾸지 않고 지금 시각으로 다시 쓴다 (ARCHITECTURE §3.7).
  ///
  /// 스냅샷에 있는 기록은 그 내용으로, 스냅샷에 없고 살아 있는 기록은 삭제 표시로 쓴다([revertRows]).
  /// 모두 [apply]와 같이 `updated_at`을 지금으로 찍으므로, 잘못 합친 값이 든 백업을 다시 합쳐도
  /// 되돌린 값이 이긴다. 쓴 행 수를 돌려준다. 한 트랜잭션이라 도중에 죽으면 없던 일이다.
  Future<int> revertTo(BackupContents to) => _db.transaction(() async {
        final rows = revertRows(local: await snapshot(), snapshot: to, now: now());
        final change = await apply(Change(before: const [], after: rows));
        return change.after.length;
      });

  /// 옛 기록 채움의 후보 (docs/research/v1.1.0-design.md §4.2). 구간이 있는 모든 기록의 묶음 칸과 첫·끝 역이다.
  /// 거르기(가져옴·운행 계통·구간 수·휴지통 기간)는 [planJourneyFill]이 한다.
  Future<List<FillCandidate>> journeyCandidates() async {
    final rows = await _db.customSelect(
      'SELECT r.id, r.device_id, r.created_at, r.deleted_at, r.import_source, r.service_id, r.trip_id, r.journey_id, r.journey_seq, '
      'max(r.from_alighted, r.to_alighted) AS alighted, '
      'count(*) AS legs, '
      '(SELECT f.from_node FROM ride_leg f WHERE f.ride_id = r.id ORDER BY f.seq LIMIT 1) AS from_node, '
      '(SELECT t.to_node FROM ride_leg t WHERE t.ride_id = r.id ORDER BY t.seq DESC LIMIT 1) AS to_node '
      'FROM ride r JOIN ride_leg g ON g.ride_id = r.id GROUP BY r.id',
      readsFrom: {_db.rideTable, _db.rideLegTable},
    ).get();
    return [
      for (final row in rows)
        FillCandidate(
          rideId: row.read('id'),
          deviceId: row.read('device_id'),
          createdAt: row.read('created_at'),
          deletedAt: row.readNullable('deleted_at'),
          importSource: row.readNullable('import_source'),
          serviceId: row.readNullable('service_id'),
          tripId: row.readNullable('trip_id'),
          alighted: row.read('alighted'),
          legCount: row.read('legs'),
          fromNode: row.read('from_node'),
          toNode: row.read('to_node'),
          journeyId: row.readNullable('journey_id'),
          journeySeq: row.readNullable('journey_seq'),
        ),
    ];
  }

  /// 옛 기록에 묶음과 차례를 쓴다. 사용자가 고친 것이 아니라 `updated_at`과 변경 내역은 그대로다.
  /// 같은 자료면 기기마다 같은 값이 나오므로 시각을 찍지 않아도 병합이 수렴한다. 쓴 행 수를 돌려준다.
  Future<int> fillJourneys(List<JourneyFill> fills) async {
    if (fills.isEmpty) return 0;
    await _db.transaction(() async {
      for (final fill in fills) {
        await _db.customUpdate(
          'UPDATE ride SET journey_id = ?, journey_seq = ? WHERE id = ?',
          variables: [Variable.withString(fill.journeyId), Variable.withInt(fill.seq), Variable.withString(fill.rideId)],
          updates: {_db.rideTable},
        );
      }
    });
    return fills.length;
  }

  /// 후보를 읽어 채움을 계획하고 쓴다. 세션을 연 직후와 병합·되돌리기 뒤에 돈다. [groupOf]는 역 묶음이다.
  Future<int> fillOldJourneys(String Function(String node) groupOf) async =>
      fillJourneys(planJourneyFill(await journeyCandidates(), groupOf, now: now()));

  /// 얻은 배지는 고른 설정이 아니라 쌓이는 것이라 두 쪽을 합친다. 읽을 수 없는 값은 버린다.
  Future<void> _mergeBadges(String incoming) async {
    Set<String> parse(String? raw) {
      if (raw == null) return {};
      try {
        return {...(jsonDecode(raw) as List<Object?>).whereType<String>()};
      } on Object {
        return {};
      }
    }

    final local = await (_db.select(_db.settingTable)..where((t) => t.key.equals(badgeSetting))).getSingleOrNull();
    final merged = {...parse(local?.value), ...parse(incoming)};
    if (merged.isEmpty || merged.length == parse(local?.value).length) return;
    await _db.into(_db.settingTable).insertOnConflictUpdate(
          SettingTableCompanion.insert(key: badgeSetting, value: jsonEncode(merged.toList()..sort())),
        );
  }

  /// 확인한 날은 늦은 쪽을 남긴다: 다른 기기에서 확인한 지난 예정을 다시 묻지 않는다. 날짜가 아닌 값은 버린다.
  Future<void> _mergePlannedAck(String incoming) async {
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(incoming)) return;
    final local = await (_db.select(_db.settingTable)..where((t) => t.key.equals(plannedAckSetting))).getSingleOrNull();
    if (local != null && local.value.compareTo(incoming) >= 0) return;
    await _db.into(_db.settingTable).insertOnConflictUpdate(
          SettingTableCompanion.insert(key: plannedAckSetting, value: incoming),
        );
  }

  /// 백업에 넣을 원본 전부. 한 읽기 트랜잭션이라 기록과 구간이 어긋나지 않는다.
  Future<BackupContents> snapshot() => _db.transaction(() async {
        final trips = await _db.select(_db.tripTable).get();
        final settings = await (_db.select(_db.settingTable)
              ..where((t) => t.key.isIn(backedUpSettings)))
            .get();
        return BackupContents(
          trips: [for (final row in trips) tripFromRow(row)],
          rides: await allRides(),
          visits: await allVisits(),
          changeNotes: [
            for (final row in await _db.select(_db.changeReportTable).get()) noteFromRow(row),
          ],
          settings: {for (final row in settings) row.key: row.value},
        );
      });

  Future<Ride?> ride(RideId id) async {
    final row = await (_db.select(_db.rideTable)..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    return row == null ? null : rideFromRow(row, await _legsOf(id));
  }

  /// 한 번에 기록 묶음 [journey]의 살아 있는 기록. 기록 수정이 이웃 기록의 승하차 짝을 맞출 때 쓴다 (DESIGN §6.1).
  Future<List<Ride>> ridesInJourney(RideId journey) async {
    final rows = await (_db.select(_db.rideTable)
          ..where((t) => t.journeyId.equals(journey.value) & t.deletedAt.isNull()))
        .get();
    return [for (final row in rows) rideFromRow(row, await _legsOf(row.id))];
  }

  /// [ride]를 나눌 때 만든 시각을 비켜야 할 기록([isCutKin]). 휴지통의 조각도 든다. 구간 끄기와 기록 나누기가 조각의 차례를 정할 때 쓴다.
  Future<List<Ride>> cutKin(Ride ride) async {
    final journey = ride.journeyId?.value;
    final rows = await (_db.select(_db.rideTable)
          ..where((t) =>
              t.createdAt.isBetweenValues(ride.createdAt - cutKinMs, ride.createdAt + cutKinMs) &
              (journey == null
                  ? t.journeyId.isNull() & t.createdAt.equals(ride.createdAt).not()
                  : t.journeyId.equals(journey))))
        .get();
    return [
      for (final row in rows)
        if (rideFromRow(row, const []) case final bare when isCutKin(ride, bare)) rideFromRow(row, await _legsOf(row.id)),
    ];
  }

  Future<Trip?> trip(TripId id) async {
    final row = await (_db.select(_db.tripTable)..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    return row == null ? null : tripFromRow(row);
  }

  Future<Visit?> visit(VisitId id) async {
    final row = await (_db.select(_db.visitTable)..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    return row == null ? null : visitFromRow(row);
  }

  /// 삭제 표시를 포함한 모든 기록. 재해석과 백업이 쓴다.
  Future<List<Ride>> allRides() async {
    final legs = await (_db.select(_db.rideLegTable)
          ..orderBy([(t) => OrderingTerm(expression: t.rideId), (t) => OrderingTerm(expression: t.seq)]))
        .get();
    final byRide = <String, List<RideLegRow>>{};
    for (final leg in legs) {
      (byRide[leg.rideId] ??= []).add(leg);
    }
    final rows = await _db.select(_db.rideTable).get();
    return [for (final row in rows) rideFromRow(row, byRide[row.id] ?? const [])];
  }

  /// 되살릴 수 있는 삭제 기록(삭제 뒤 [restoreDays]일 안). 구간 켜기가 되살릴 조각을 찾고,
  /// 삭제한 기록 화면이 보여 준다. 그보다 오래된 삭제 표시는 내용을 비우므로 내주지 않는다.
  ///
  /// 기록마다 구간을 따로 묻지 않고 한 번에 잇는다. 차례는 넣은 차례(rowid)로 못 박는다:
  /// 인덱스를 타면 차례가 달라질 수 있다.
  Future<List<Ride>> deletedRides() async {
    final query = _db.select(_db.rideTable).join([
      leftOuterJoin(_db.rideLegTable, _db.rideLegTable.rideId.equalsExp(_db.rideTable.id)),
    ])
      ..where(_db.rideTable.deletedAt.isBiggerThanValue(restoreCutoff(now())))
      ..orderBy([OrderingTerm(expression: _db.rideTable.rowId), OrderingTerm(expression: _db.rideLegTable.seq)]);
    final rides = <String, RideRow>{};
    final legs = <String, List<RideLegRow>>{};
    for (final row in await query.get()) {
      final ride = row.readTable(_db.rideTable);
      rides[ride.id] = ride;
      final leg = row.readTableOrNull(_db.rideLegTable);
      if (leg != null) (legs[ride.id] ??= []).add(leg);
    }
    return [for (final ride in rides.values) rideFromRow(ride, legs[ride.id] ?? const [])];
  }

  /// 되살릴 수 있는 삭제된 역 방문. 삭제한 기록 화면이 보여 준다.
  Future<List<Visit>> deletedVisits() async {
    final rows = await (_db.select(_db.visitTable)
          ..where((t) => t.deletedAt.isBiggerThanValue(restoreCutoff(now())))
          ..orderBy([(t) => OrderingTerm(expression: t.rowId)]))
        .get();
    return [for (final row in rows) visitFromRow(row)];
  }

  Future<List<Visit>> allVisits() async {
    final rows = await _db.select(_db.visitTable).get();
    return [for (final row in rows) visitFromRow(row)];
  }

  /// 삭제한 기록을 보존 규칙대로 정리한다 (ARCHITECTURE §3.4). 한 트랜잭션이고 다시 돌려도 같다.
  ///
  /// - 삭제 뒤 [restoreDays]일이 지난 행은 내용을 비운다. 구간·메모·가져온 원문·이름을 지우고
  ///   `id`, 시각 3개, `device_id`만 남긴다. `updated_at`은 건드리지 않는다: 사용자가 고친 것이
  ///   아니고, 올리면 비운 표시가 다른 기기의 사본을 이겨 병합마다 서로 덮는다.
  /// - 삭제 뒤 [tombstoneDays]일이 지난 행은 지운다.
  /// - 만든 지 [keepDays]일이 지난 변경 내역은 지운다. 삭제 표시를 두지 않는다: 병합이 그런 내역을
  ///   받지 않으므로([incomingRowWins]) 옛 백업에서 되살아나지 않는다.
  ///
  /// 정리할 것이 없으면 아무것도 쓰지 않는다. 화면이 보는 표가 괜히 다시 읽히지 않는다.
  Future<TidyReport> tidy() => _db.transaction(() async {
        final at = now();
        final empty = Variable.withInt(restoreCutoff(at));
        final drop = Variable.withInt(tombstoneCutoff(at));
        final old = Variable.withInt(keepCutoff(at));
        Future<int> count(String sql, Variable<int> cutoff) async =>
            (await _db.customSelect(sql, variables: [cutoff]).getSingle()).read<int>('n');

        final notes = await count('SELECT count(*) AS n FROM change_report WHERE created_at <= ?1', old);
        if (notes > 0) {
          await _db.customUpdate(
            'DELETE FROM change_report WHERE created_at <= ?',
            variables: [old],
            updates: {_db.changeReportTable},
          );
        }

        final dropped = await count(
          'SELECT (SELECT count(*) FROM ride WHERE deleted_at <= ?1) + (SELECT count(*) FROM visit WHERE deleted_at <= ?1) '
          '+ (SELECT count(*) FROM trip WHERE deleted_at <= ?1) AS n',
          drop,
        );
        if (dropped > 0) {
          const gone = '(SELECT id FROM ride WHERE deleted_at <= ?)';
          // 지우는 차례는 쓰는 차례의 거꾸로다: 구간 → 기록 → 여정. 구간은 외래 키(CASCADE)로도 지워지지만
          // 보는 화면에 알리려고 따로 지운다. 삭제한 기록에는 캐시가 없지만, 남아 있으면 주인 없는 행이 되므로 함께 지운다
          await _db.customUpdate('DELETE FROM ride_leg WHERE ride_id IN $gone', variables: [drop], updates: {_db.rideLegTable});
          await _db.customUpdate('DELETE FROM ride_cache WHERE ride_id IN $gone', variables: [drop], updates: {_db.rideCacheTable});
          await _db.customUpdate('DELETE FROM ride_leg_cache WHERE ride_id IN $gone', variables: [drop], updates: {_db.rideLegCacheTable});
          await _db.customUpdate('DELETE FROM ride_edge WHERE ride_id IN $gone', variables: [drop], updates: {_db.rideEdgeTable});
          await _db.customUpdate('DELETE FROM ride_node WHERE ride_id IN $gone', variables: [drop], updates: {_db.rideNodeTable});
          await _db.customUpdate(
            'DELETE FROM visit_cache WHERE visit_id IN (SELECT id FROM visit WHERE deleted_at <= ?)',
            variables: [drop],
            updates: {_db.visitCacheTable},
          );
          await _db.customUpdate('DELETE FROM ride WHERE deleted_at <= ?', variables: [drop], updates: {_db.rideTable});
          await _db.customUpdate('DELETE FROM visit WHERE deleted_at <= ?', variables: [drop], updates: {_db.visitTable});
          // 지운 여정을 가리키던 기록은 외래 키가 묶음을 푼다(SET NULL)
          await _db.customUpdate(
            'DELETE FROM trip WHERE deleted_at <= ?',
            variables: [drop],
            updates: {_db.tripTable, _db.rideTable},
          );
        }

        final emptied = await count(
          'SELECT (SELECT count(*) FROM ride WHERE deleted_at <= ?1 AND $_rideHasContent) '
          '+ (SELECT count(*) FROM visit WHERE deleted_at <= ?1 AND $_visitHasContent) '
          '+ (SELECT count(*) FROM trip WHERE deleted_at <= ?1 AND $_tripHasContent) AS n',
          empty,
        );
        if (emptied > 0) {
          const old = '(SELECT id FROM ride WHERE deleted_at <= ?)';
          await _db.customUpdate('DELETE FROM ride_leg WHERE ride_id IN $old', variables: [empty], updates: {_db.rideLegTable});
          await _db.customUpdate('DELETE FROM ride_cache WHERE ride_id IN $old', variables: [empty], updates: {_db.rideCacheTable});
          await _db.customUpdate('DELETE FROM ride_leg_cache WHERE ride_id IN $old', variables: [empty], updates: {_db.rideLegCacheTable});
          await _db.customUpdate('DELETE FROM ride_edge WHERE ride_id IN $old', variables: [empty], updates: {_db.rideEdgeTable});
          await _db.customUpdate('DELETE FROM ride_node WHERE ride_id IN $old', variables: [empty], updates: {_db.rideNodeTable});
          await _db.customUpdate(
            'DELETE FROM visit_cache WHERE visit_id IN (SELECT id FROM visit WHERE deleted_at <= ?)',
            variables: [empty],
            updates: {_db.visitCacheTable},
          );
          await _db.customUpdate(
            'UPDATE ride SET trip_id = NULL, date_input = NULL, times = NULL, train_name = NULL, car_no = NULL, '
            "note = NULL, service_id = NULL, transfer_nodes = '[]', from_alighted = 0, to_alighted = 0, "
            "dataset_version = '', import_source = NULL, import_raw = NULL, journey_id = NULL, journey_seq = NULL "
            'WHERE deleted_at <= ?',
            variables: [empty],
            updates: {_db.rideTable},
          );
          await _db.customUpdate(
            "UPDATE visit SET node_id = '', node_label = '', node_explicit = 0, date_input = NULL, note = NULL, tone = NULL "
            'WHERE deleted_at <= ?',
            variables: [empty],
            updates: {_db.visitTable},
          );
          await _db.customUpdate(
            "UPDATE trip SET title = '', note = NULL WHERE deleted_at <= ?",
            variables: [empty],
            updates: {_db.tripTable},
          );
        }
        return TidyReport(emptied: emptied, dropped: dropped, notes: notes);
      });

  // 아직 비우지 않은 삭제 표시를 가리는 조건. 비운 행은 이 칸들이 모두 빈 값이다.
  static const _rideHasContent = "(dataset_version <> '' OR trip_id IS NOT NULL OR date_input IS NOT NULL "
      'OR times IS NOT NULL OR train_name IS NOT NULL OR car_no IS NOT NULL OR note IS NOT NULL '
      "OR service_id IS NOT NULL OR transfer_nodes <> '[]' OR from_alighted <> 0 OR to_alighted <> 0 "
      'OR import_source IS NOT NULL OR import_raw IS NOT NULL OR journey_id IS NOT NULL OR journey_seq IS NOT NULL '
      'OR EXISTS (SELECT 1 FROM ride_leg l WHERE l.ride_id = ride.id))';
  static const _visitHasContent =
      "(node_id <> '' OR node_label <> '' OR node_explicit <> 0 OR date_input IS NOT NULL OR note IS NOT NULL "
      'OR tone IS NOT NULL)';
  static const _tripHasContent = "(title <> '' OR note IS NOT NULL)";

  /// 쓰는 차례. 외래 키가 여정 → 기록 → 구간을 요구한다. 구간은 기록 바로 뒤에 쓰고([_writeRide]),
  /// 같은 표 안의 차례는 받은 그대로다.
  static List<UserRecord> _inWriteOrder(Iterable<UserRecord> rows) {
    final list = rows.toList();
    return [...list.whereType<Trip>(), ...list.where((row) => row is! Trip)];
  }

  /// [rows]의 기록이 가리키는 여정 가운데 지금 DB에 있는 것. 쓰면서 새로 쓴 여정을 더해 간다.
  Future<Set<String>> _tripsOf(Iterable<UserRecord> rows) async {
    final wanted = {
      for (final row in rows)
        if (row case Ride(:final tripId?)) tripId as String,
    }.toList();
    final found = <String>{};
    for (var start = 0; start < wanted.length; start += _stampChunk) {
      final query = _db.selectOnly(_db.tripTable)
        ..addColumns([_db.tripTable.id])
        ..where(_db.tripTable.id.isIn(wanted.skip(start).take(_stampChunk)));
      for (final result in await query.get()) {
        found.add(result.read(_db.tripTable.id)!);
      }
    }
    return found;
  }

  /// 없는 여정을 가리키는 기록은 묶음을 풀어 쓴다. 보존 기간이 지나 지운 여정의 기록이 옛 백업에서 올 때다.
  /// 여정을 지울 때 외래 키가 하는 일(SET NULL)과 같고, 시각은 건드리지 않는다.
  static UserRecord _sound(UserRecord row, Set<String> trips) =>
      row is Ride && row.tripId != null && !trips.contains(row.tripId) ? row.inTrip(null) : row;

  /// 지금 있는 행의 `updated_at`을 표마다 한 번에 읽는다.
  Future<_Stamps> _stampsOf(Iterable<UserRecord> rows) async {
    final stamps = _Stamps();
    final wanted = <_Kind, Set<String>>{};
    for (final row in rows) {
      (wanted[_Kind.of(row)] ??= {}).add(row.id);
    }
    for (final MapEntry(key: kind, value: ids) in wanted.entries) {
      final (TableInfo<Table, Object?> table, GeneratedColumn<String> id, GeneratedColumn<int> stamp) = switch (kind) {
        _Kind.ride => (_db.rideTable, _db.rideTable.id, _db.rideTable.updatedAt),
        _Kind.visit => (_db.visitTable, _db.visitTable.id, _db.visitTable.updatedAt),
        _Kind.trip => (_db.tripTable, _db.tripTable.id, _db.tripTable.updatedAt),
        _Kind.note => (_db.changeReportTable, _db.changeReportTable.id, _db.changeReportTable.updatedAt),
      };
      final list = ids.toList();
      // SQLite는 한 문장의 변수 수에 한도가 있다
      for (var start = 0; start < list.length; start += _stampChunk) {
        final query = _db.selectOnly(table)
          ..addColumns([id, stamp])
          ..where(id.isIn(list.skip(start).take(_stampChunk)));
        for (final result in await query.get()) {
          stamps._set(kind, result.read(id)!, result.read(stamp)!);
        }
      }
    }
    return stamps;
  }

  static const _stampChunk = 500;

  Future<List<RideLegRow>> _legsOf(String rideId) => (_db.select(_db.rideLegTable)
        ..where((t) => t.rideId.equals(rideId))
        ..orderBy([(t) => OrderingTerm(expression: t.seq)]))
      .get();

  void _write(Batch batch, UserRecord row) => switch (row) {
        Ride() => _writeRide(batch, row),
        Visit() => _writeVisit(batch, row),
        Trip() => _upsert(batch, _db.tripTable, tripToRow(row)),
        ChangeNote() => _upsert(batch, _db.changeReportTable, noteToRow(row)),
      };

  void _upsert<T extends Table, D>(Batch batch, TableInfo<T, D> table, Insertable<D> row) =>
      batch.insert(table, row, onConflict: DoUpdate((_) => row));

  void _writeRide(Batch batch, Ride ride) {
    _upsert(batch, _db.rideTable, rideToRow(ride));
    batch.deleteWhere(_db.rideLegTable, (t) => t.rideId.equals(ride.id));
    batch.insertAll(_db.rideLegTable, [
      for (final leg in ride.legs) legToRow(ride.rideId, leg),
    ]);
    if (ride.isDeleted) return _caches.clearRide(batch, ride.id);
    _caches.writeRide(batch, ride.id, interpretRideIsolated(interpreter, ride));
  }

  void _writeVisit(Batch batch, Visit visit) {
    _upsert(batch, _db.visitTable, visitToRow(visit));
    if (visit.isDeleted) return _caches.clearVisit(batch, visit.id);
    _caches.writeVisit(batch, visit.id, interpretVisitIsolated(interpreter, visit));
  }
}

/// 정리 한 번의 결과.
final class TidyReport {
  const TidyReport({required this.emptied, required this.dropped, this.notes = 0});

  /// 내용을 비운 삭제 표시 수.
  final int emptied;

  /// 지운 삭제 표시 수.
  final int dropped;

  /// 지운 변경 내역 수.
  final int notes;
}

/// ID는 표 안에서만 하나다. 시각은 표와 ID로 찾는다.
enum _Kind {
  ride,
  visit,
  trip,
  note;

  static _Kind of(UserRecord row) => switch (row) {
        Ride() => ride,
        Visit() => visit,
        Trip() => trip,
        ChangeNote() => note,
      };
}

final class _Stamps {
  final _byKind = <_Kind, Map<String, int>>{};

  int? of(UserRecord row) => _byKind[_Kind.of(row)]?[row.id];

  void put(UserRecord row) => _set(_Kind.of(row), row.id, row.updatedAt);

  void _set(_Kind kind, String id, int stamp) => (_byKind[kind] ??= {})[id] = stamp;
}
