import 'package:drift/drift.dart';

import 'tables.dart';

part 'user_db.g.dart';

/// 앱이 아는 `user.sqlite` 스키마 버전.
///
/// 2(2026-12-04): 외래 키 2개(`ride_leg.ride_id`, `ride.trip_id`)를 선언하고 쓰지 않던 `photo` 표를 뺐다.
/// 3(2026-12-19): 방문에 갈래 칸(`visit.tone`)을 더했다. 옛 방문은 NULL(역 전체 방문)이다.
/// 4(2026-12-21): 기록에 한 번에 기록 묶음 칸 2개(`ride.journey_id`·`journey_seq`)를 더했다. 옛 기록은 NULL이고
/// 세션을 연 뒤 옛 기록 채움(`planJourneyFill`)이 다시 묶는다.
/// 5(2026-12-21): 해석 캐시에 화면 노선 칸(`ride_leg_cache.shown_line_id`)을 더했다. 원본 표는 그대로이고, 올릴 때
/// 캐시 표를 새 꼴로 다시 만든다. 이미 4를 깐 기기도 새 칸을 받으려면 버전이 올라야 한다.
/// 6(2026-12-22, 1.1.0): 기록 구간에 표시용 운행 계통 칸(`ride_leg.shown_service_id`)을 더했다. 옛 구간은 NULL(고르지 않음)이다.
/// 7(2026-12-27, 1.3.0): 기록에 애칭 열차 칸(`ride.named_train_id`)을 더했다. 옛 기록은 NULL(고르지 않음)이다. 해석 캐시는 구간마다의
/// 상태·날짜 범위 칸(`ride_leg_cache`·`ride_edge`·`ride_node`)을 받아 새 꼴로 다시 만든다.
const userSchemaVersion = 7;

/// 한 버전을 올리는 단계. 원본 테이블만 다룬다. 캐시는 마이그레이션하지 않고 다시 만든다.
///
/// 단계는 그 버전의 표 꼴을 SQL로 못 박아 적는다. 드리프트의 표 정의를 빌리면 뒤의 버전이
/// 열을 더했을 때 앞 단계의 결과가 달라진다. 백업을 올리는 단계(`backupSteps`)와 한 쌍으로 넣는다.
typedef SchemaStep = Future<void> Function(UserDb db, Migrator migrator);

/// `from`에서 `from + 1`로 올리는 단계들.
const Map<int, SchemaStep> schemaSteps = {
  1: _declareForeignKeys,
  2: _addVisitTone,
  3: _addJourney,
  4: _cacheShownLine,
  5: _addShownService,
  6: _addNamedTrain,
};

/// 6 → 7. 기록에 애칭 열차 칸을 더한다. 있는 행은 NULL(고르지 않음)로 남는다.
/// 열 정의를 새로 만든 DB(드리프트)와 같은 글자로 적어 올린 DB와 새 DB의 표 꼴이 같다.
Future<void> _addNamedTrain(UserDb db, Migrator migrator) =>
    db.customStatement('ALTER TABLE "ride" ADD COLUMN "named_train_id" TEXT NULL');

/// 5 → 6. 기록 구간에 표시용 운행 계통 칸을 더한다. 있는 행은 NULL(고르지 않음)로 남는다.
/// 열 정의를 새로 만든 DB(드리프트)와 같은 글자로 적어 올린 DB와 새 DB의 표 꼴이 같다.
Future<void> _addShownService(UserDb db, Migrator migrator) =>
    db.customStatement('ALTER TABLE "ride_leg" ADD COLUMN "shown_service_id" TEXT NULL');

/// 4 → 5. 원본 표는 바꾸지 않는다. 캐시 표는 올린 뒤 늘 다시 만들어 화면 노선 칸을 받는다.
Future<void> _cacheShownLine(UserDb db, Migrator migrator) async {}

/// 3 → 4. 기록에 한 번에 기록 묶음 칸 2개와 그 인덱스를 더한다. 있는 행은 NULL(묶음 없음)로 남는다.
/// 인덱스는 열 때 도는 문장([recordIndexesAt])과 같은 글자로 만든다. 올린 DB와 새 DB의 꼴이 같다.
Future<void> _addJourney(UserDb db, Migrator migrator) async {
  for (final statement in [
    'ALTER TABLE "ride" ADD COLUMN "journey_id" TEXT NULL',
    'ALTER TABLE "ride" ADD COLUMN "journey_seq" INTEGER NULL',
    rideJourneyIndex,
  ]) {
    await db.customStatement(statement);
  }
}

/// 한 번에 기록 묶음으로 같은 묶음의 기록을 찾는 인덱스 (스키마 4).
const rideJourneyIndex = 'CREATE INDEX IF NOT EXISTS ride_journey ON ride (journey_id)';

/// 해석 캐시에서 노선의 기록을 찾는 인덱스. 캐시 표가 지금 꼴이 된 버전(스키마 7)부터 연다.
const rideLegCacheLineIndex = 'CREATE INDEX IF NOT EXISTS ride_leg_cache_line ON ride_leg_cache (line_id)';

/// 2 → 3. 방문에 갈래 칸을 더한다. 있는 행은 NULL(역 전체 방문)로 남는다.
/// 열 정의를 새로 만든 DB(드리프트)와 같은 글자로 적어 올린 DB와 새 DB의 표 꼴이 같다.
Future<void> _addVisitTone(UserDb db, Migrator migrator) => db.customStatement('ALTER TABLE "visit" ADD COLUMN "tone" TEXT NULL');

/// 1 → 2. 외래 키는 있는 표에 덧붙일 수 없어 `ride`와 `ride_leg`를 다시 만든다.
///
/// 없는 여정을 가리키던 기록은 묶음만 풀고, 기록 없는 구간은 옮기지 않는다(읽는 곳이 없던 행이다).
/// 인덱스는 표와 함께 사라지고 열 때 다시 생긴다([recordIndexes]).
Future<void> _declareForeignKeys(UserDb db, Migrator migrator) async {
  const rideColumns = 'id, created_at, updated_at, deleted_at, device_id, trip_id, date_input, times, train_name, '
      'car_no, note, service_id, transfer_nodes, from_alighted, to_alighted, dataset_version, import_source, import_raw';
  const legColumns = 'ride_id, seq, line_id, route_id, from_node, to_node, direction, resolve_as_of, resolve_unknown, '
      'line_label, from_label, to_label';
  for (final statement in [
    'CREATE TABLE "ride_v2" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, '
        '"deleted_at" INTEGER NULL, "device_id" TEXT NOT NULL, '
        '"trip_id" TEXT NULL REFERENCES trip (id) ON DELETE SET NULL, "date_input" TEXT NULL, "times" TEXT NULL, '
        '"train_name" TEXT NULL, "car_no" TEXT NULL, "note" TEXT NULL, "service_id" TEXT NULL, '
        '"transfer_nodes" TEXT NOT NULL DEFAULT \'[]\', '
        '"from_alighted" INTEGER NOT NULL CHECK ("from_alighted" IN (0, 1)), '
        '"to_alighted" INTEGER NOT NULL CHECK ("to_alighted" IN (0, 1)), "dataset_version" TEXT NOT NULL, '
        '"import_source" TEXT NULL, "import_raw" TEXT NULL, PRIMARY KEY ("id"))',
    'INSERT INTO ride_v2 ($rideColumns) SELECT ${rideColumns.replaceFirst('trip_id', '(SELECT t.id FROM trip t WHERE t.id = ride.trip_id)')} '
        'FROM ride ORDER BY rowid',
    'DROP TABLE ride',
    'ALTER TABLE ride_v2 RENAME TO ride',
    'CREATE TABLE "ride_leg_v2" ("ride_id" TEXT NOT NULL REFERENCES ride (id) ON DELETE CASCADE, '
        '"seq" INTEGER NOT NULL, "line_id" TEXT NOT NULL, "route_id" TEXT NOT NULL, "from_node" TEXT NOT NULL, '
        '"to_node" TEXT NOT NULL, "direction" TEXT NULL, "resolve_as_of" TEXT NULL, '
        '"resolve_unknown" INTEGER NOT NULL CHECK ("resolve_unknown" IN (0, 1)), "line_label" TEXT NOT NULL, '
        '"from_label" TEXT NOT NULL, "to_label" TEXT NOT NULL, PRIMARY KEY ("ride_id", "seq"))',
    'INSERT INTO ride_leg_v2 ($legColumns) SELECT $legColumns FROM ride_leg '
        'WHERE ride_id IN (SELECT id FROM ride) ORDER BY rowid',
    'DROP TABLE ride_leg',
    'ALTER TABLE ride_leg_v2 RENAME TO ride_leg',
    'DROP TABLE IF EXISTS photo',
  ]) {
    await db.customStatement(statement);
  }
}

/// 원본 표의 보조 인덱스 (ARCHITECTURE §3.8, 9회차 점검 A16).
///
/// 스키마 버전과 따로 열 때마다 `IF NOT EXISTS`로 만든다. 인덱스는 행을 바꾸지 않고 백업 형식에도 없다.
/// 이미 깔린 DB에는 다음에 열 때 생기고, 있으면 아무 일도 하지 않는다. 표를 다시 만드는 이관 단계 뒤에도
/// 여기서 되살아난다.
///
/// `ride_deleted`는 삭제 표시된 행만 싣는다. 거의 모든 행이 NULL이라 전체 인덱스는
/// `deleted_at IS NULL` 조회를 표 훑기보다 느린 길로 끌 수 있다.
const recordIndexes = [
  'CREATE INDEX IF NOT EXISTS ride_trip ON ride (trip_id)',
  'CREATE INDEX IF NOT EXISTS visit_node ON visit (node_id)',
  'CREATE INDEX IF NOT EXISTS ride_created ON ride (created_at)',
  'CREATE INDEX IF NOT EXISTS ride_leg_line ON ride_leg (line_id)',
  'CREATE INDEX IF NOT EXISTS ride_deleted ON ride (deleted_at) WHERE deleted_at IS NOT NULL',
];

/// 버전마다 [recordIndexes]에 더하는 인덱스. 그 열이 생긴 버전부터 연다(옛 버전으로 여는 시험·격리 사본 읽기).
List<String> recordIndexesAt(int version) => [...recordIndexes, if (version >= 4) rideJourneyIndex, if (version >= 7) rideLegCacheLineIndex];

@DriftDatabase(
  tables: [
    TripTable,
    RideTable,
    RideLegTable,
    VisitTable,
    SettingTable,
    ChangeReportTable,
    CacheStateTable,
    RideCacheTable,
    RideLegCacheTable,
    RideEdgeTable,
    RideNodeTable,
    VisitCacheTable,
  ],
)
class UserDb extends _$UserDb {
  UserDb(super.executor, {int? version, Map<int, SchemaStep>? steps})
      : _version = version ?? userSchemaVersion,
        _steps = steps ?? schemaSteps;

  final int _version;
  final Map<int, SchemaStep> _steps;

  @override
  int get schemaVersion => _version;

  /// 드리프트는 버전을 마이그레이션이 끝난 뒤 따로 쓴다. 그 사이에 죽으면 다음 시작마다 같은
  /// 단계가 다시 돌아 실패하므로, 버전까지 한 트랜잭션에 쓴다 (ARCHITECTURE §3.6).
  ///
  /// 외래 키 검사는 올리는 동안 끈다. 켠 채로 표를 다시 만들면 옛 표를 버릴 때 딸린 행이 함께 지워진다.
  /// 이 설정은 트랜잭션 안에서 바꿀 수 없어 밖에서 끄고, 끝에 어긋난 행이 없는지 보고 나서 커밋한다.
  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) => transaction(() async {
          await m.createAll();
          await _writeVersion(_version);
        }),
        onUpgrade: (m, from, to) => _unchecked(() async {
          for (var version = from; version < to; version++) {
            final step = _steps[version];
            if (step == null) {
              throw StateError('$version에서 올리는 단계가 없다');
            }
            await step(this, m);
          }
          final broken = await customSelect('PRAGMA foreign_key_check').get();
          if (broken.isNotEmpty) {
            throw StateError('올린 뒤 외래 키가 어긋난 행 ${broken.length}개');
          }
          await _dropCaches(m, from: from);
          await _writeVersion(to);
        }),
        // 연결 설정([configureConnection])을 거치지 않은 연결(메모리 DB)도 여기서 켠다
        beforeOpen: (_) async {
          await customStatement('PRAGMA foreign_keys = ON');
          for (final statement in recordIndexesAt(_version)) {
            await customStatement(statement);
          }
        },
      );

  Iterable<TableInfo<Table, dynamic>> get cacheTables => [
        cacheStateTable,
        rideCacheTable,
        rideLegCacheTable,
        rideEdgeTable,
        rideNodeTable,
        visitCacheTable,
      ];

  /// 캐시 표를 새 꼴로 다시 만든다.
  ///
  /// 기록 캐시(`ride_cache`)는 6부터 꼴이 같아 값을 남긴다: 다음 시작의 [CacheRebuild]가 옛 판의 거리·날짜·상태와 견주어 변경 내역을 적는다. 비우면 앱을
  /// 올리며 함께 바뀐 데이터의 내역이 조용히 사라진다. `cache_state`는 어느 판과도 다른 값으로 낡았다고 적어 반드시 다시 만들게 한다.
  Future<void> _dropCaches(Migrator m, {required int from}) async {
    final kept = from >= _rideCacheSince ? {cacheStateTable.actualTableName, rideCacheTable.actualTableName} : const <String>{};
    for (final table in cacheTables) {
      if (kept.contains(table.actualTableName)) continue;
      await customStatement('DROP TABLE IF EXISTS ${table.actualTableName}');
      await m.createTable(table);
    }
    if (kept.isNotEmpty) await customStatement("UPDATE cache_state SET edition = ''");
    for (final index in allSchemaEntities.whereType<Index>()) {
      await customStatement('DROP INDEX IF EXISTS ${index.entityName}');
      await m.createIndex(index);
    }
  }

  /// `ride_cache`가 지금 꼴이 된 스키마.
  static const _rideCacheSince = 6;

  Future<void> _writeVersion(int version) =>
      customStatement('PRAGMA user_version = $version');

  /// 외래 키 검사를 끄고 한 트랜잭션으로 돌린다. 다시 켜는 곳은 `beforeOpen`이다.
  Future<void> _unchecked(Future<void> Function() steps) async {
    await customStatement('PRAGMA foreign_keys = OFF');
    await transaction(steps);
  }
}
