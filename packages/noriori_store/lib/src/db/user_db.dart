import 'package:drift/drift.dart';

import 'tables.dart';

part 'user_db.g.dart';

/// 앱이 아는 `user.sqlite` 스키마 버전.
const userSchemaVersion = 1;

/// 한 버전을 올리는 단계. 원본 테이블만 다룬다. 캐시는 마이그레이션하지 않고 다시 만든다.
typedef SchemaStep = Future<void> Function(UserDb db, Migrator migrator);

/// `from`에서 `from + 1`로 올리는 단계들.
const Map<int, SchemaStep> schemaSteps = {};

/// 원본 표의 보조 인덱스 (ARCHITECTURE §3.8, 9회차 점검 A16).
///
/// 스키마 버전을 올리지 않고 열 때마다 `IF NOT EXISTS`로 만든다. 버전을 올리면 마이그레이션 사본과
/// 백업 파일을 올리는 단계(`backupSteps`)가 함께 필요한데, 인덱스는 행을 바꾸지 않고 백업 형식에도 없다.
/// 이미 깔린 DB에는 다음에 열 때 생기고, 있으면 아무 일도 하지 않는다.
///
/// `ride_deleted`는 삭제 표시된 행만 싣는다. 거의 모든 행이 NULL이라 전체 인덱스는
/// `deleted_at IS NULL` 조회를 표 훑기보다 느린 길로 끌 수 있다.
const recordIndexes = [
  'CREATE INDEX IF NOT EXISTS ride_trip ON ride (trip_id)',
  'CREATE INDEX IF NOT EXISTS visit_node ON visit (node_id)',
  'CREATE INDEX IF NOT EXISTS ride_deleted ON ride (deleted_at) WHERE deleted_at IS NOT NULL',
];

@DriftDatabase(
  tables: [
    TripTable,
    RideTable,
    RideLegTable,
    VisitTable,
    PhotoTable,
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
  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) => transaction(() async {
          await m.createAll();
          await _writeVersion(_version);
        }),
        onUpgrade: (m, from, to) => transaction(() async {
          for (var version = from; version < to; version++) {
            final step = _steps[version];
            if (step == null) {
              throw StateError('$version에서 올리는 단계가 없다');
            }
            await step(this, m);
          }
          await _dropCaches(m);
          await _writeVersion(to);
        }),
        beforeOpen: (_) async {
          for (final statement in recordIndexes) {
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

  Future<void> _dropCaches(Migrator m) async {
    for (final table in cacheTables) {
      await customStatement('DROP TABLE IF EXISTS ${table.actualTableName}');
      await m.createTable(table);
    }
    for (final index in allSchemaEntities.whereType<Index>()) {
      await m.createIndex(index);
    }
  }

  Future<void> _writeVersion(int version) =>
      customStatement('PRAGMA user_version = $version');
}
