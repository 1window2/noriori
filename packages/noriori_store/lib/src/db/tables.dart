import 'package:drift/drift.dart';

// ARCHITECTURE §3.8이 기준이다. 원본 테이블은 백업되고, 캐시 테이블은 언제든 버리고 다시 만든다.

mixin RecordColumns on Table {
  TextColumn get id => text()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
  IntColumn get deletedAt => integer().nullable()();
  TextColumn get deviceId => text()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

// ---------------------------------------------------------------- 원본

@DataClassName('TripRow')
class TripTable extends Table with RecordColumns {
  @override
  String get tableName => 'trip';

  TextColumn get title => text()();
  TextColumn get note => text().nullable()();
}

@DataClassName('RideRow')
class RideTable extends Table with RecordColumns {
  @override
  String get tableName => 'ride';

  /// 여정을 지우면 묶음만 풀린다. `updated_at`은 그대로다: 사용자가 고친 것이 아니다.
  TextColumn get tripId => text().nullable().references(TripTable, #id, onDelete: KeyAction.setNull)();
  TextColumn get dateInput => text().nullable()();
  TextColumn get times => text().nullable()();
  TextColumn get trainName => text().nullable()();
  TextColumn get carNo => text().nullable()();
  TextColumn get note => text().nullable()();
  TextColumn get serviceId => text().nullable()();

  /// JSON 배열.
  TextColumn get transferNodes => text().withDefault(const Constant('[]'))();
  BoolColumn get fromAlighted => boolean()();
  BoolColumn get toAlighted => boolean()();
  TextColumn get datasetVersion => text()();
  TextColumn get importSource => text().nullable()();
  TextColumn get importRaw => text().nullable()();

  /// 여러 노선 한 번에 기록의 묶음(그때 만든 첫 기록의 ID)과 그 안 차례 (스키마 4). 따로 남긴 기록은 NULL이다.
  /// 인덱스는 다른 원본 인덱스처럼 열 때 만든다(`recordIndexesAt`).
  TextColumn get journeyId => text().nullable()();
  IntColumn get journeySeq => integer().nullable()();

  /// 사용자가 고른 애칭 열차(스키마 7). 표시용이고 해석·집계는 보지 않는다. 고르지 않았으면 NULL이다.
  TextColumn get namedTrainId => text().nullable()();
}

@DataClassName('RideLegRow')
class RideLegTable extends Table {
  @override
  String get tableName => 'ride_leg';

  /// 구간은 기록 없이 있을 수 없다.
  TextColumn get rideId => text().references(RideTable, #id, onDelete: KeyAction.cascade)();
  IntColumn get seq => integer()();
  TextColumn get lineId => text()();
  TextColumn get routeId => text()();
  TextColumn get fromNode => text()();
  TextColumn get toNode => text()();
  TextColumn get direction => text().nullable()();
  TextColumn get resolveAsOf => text().nullable()();
  BoolColumn get resolveUnknown => boolean()();
  TextColumn get lineLabel => text()();
  TextColumn get fromLabel => text()();
  TextColumn get toLabel => text()();

  /// 표시용 운행 계통(사용자가 겹치는 구간에서 고른 계통, 스키마 6). 해석·집계는 보지 않는다. 고르지 않았으면 NULL이다.
  TextColumn get shownServiceId => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {rideId, seq};
}

@DataClassName('VisitRow')
class VisitTable extends Table with RecordColumns {
  @override
  String get tableName => 'visit';

  TextColumn get nodeId => text()();
  TextColumn get nodeLabel => text()();
  BoolColumn get nodeExplicit => boolean()();
  TextColumn get dateInput => text().nullable()();
  TextColumn get note => text().nullable()();

  /// 환승역의 한 갈래만 가 본 방문. `'jr'`·`'other'`이고 NULL이면 역 전체 방문이다 (스키마 3).
  TextColumn get tone => text().nullable()();
}

@DataClassName('SettingRow')
class SettingTable extends Table {
  @override
  String get tableName => 'setting';

  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column<Object>> get primaryKey => {key};
}

/// 판 사이 변경 내역. 다시 만들 수 없으므로 원본 쪽에 둔다.
@DataClassName('ChangeReportRow')
class ChangeReportTable extends Table with RecordColumns {
  @override
  String get tableName => 'change_report';

  TextColumn get edition => text()();
  TextColumn get body => text()();
}

// ---------------------------------------------------------------- 캐시

@DataClassName('CacheStateRow')
class CacheStateTable extends Table {
  @override
  String get tableName => 'cache_state';

  IntColumn get id => integer().withDefault(const Constant(1))();
  TextColumn get edition => text()();
  IntColumn get appBuild => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('RideCacheRow')
class RideCacheTable extends Table {
  @override
  String get tableName => 'ride_cache';

  TextColumn get rideId => text()();
  TextColumn get resolveStatus => text()();
  TextColumn get date => text().nullable()();
  IntColumn get km10 => integer().nullable()();

  /// 유효 날짜 범위(DESIGN §2.8 J). 하한은 입력 날짜의 첫날이고 날짜 모름이면 NULL이다. 상한은 입력의
  /// 끝날을 폐지일·정차 기간으로 줄인 날이고, 날짜 모름이면 등록일에서 줄인다. 해석하지 못한 기록은 둘 다 NULL이다.
  /// 해 통계는 두 끝의 해가 같은 기록만 센다([RecordQueries.watchRiddenEdgeYears]).
  TextColumn get effectiveLo => text().nullable()();
  TextColumn get effectiveHi => text().nullable()();

  /// 확인 필요 기록의 남은 거리(m). 통계가 SQL 합 한 문장으로 읽는다.
  IntColumn get pendingM => integer().withDefault(const Constant(0))();

  @override
  Set<Column<Object>> get primaryKey => {rideId};
}

@DataClassName('RideLegCacheRow')
class RideLegCacheTable extends Table {
  @override
  String get tableName => 'ride_leg_cache';

  TextColumn get rideId => text()();
  IntColumn get seq => integer()();
  TextColumn get lineId => text()();
  TextColumn get routeId => text()();
  IntColumn get km10 => integer()();

  /// 화면 노선. 그날 구간 한정 소속(只見線 会津若松–会津坂下 1971년 전 = 会津線)이면 그 소속 노선이고, 같으면 NULL이다.
  /// 목록 노선 이름만 쓴다. 거르기·집계는 [lineId]다 (스키마 5, ARCHITECTURE §3.8).
  TextColumn get shownLineId => text().nullable()();

  /// 이 구간의 해석 상태(스키마 7). `ok`·`partial`이 아니면 이 구간만 풀지 못한 것이고 노선은 입력 값, 거리는 0이다.
  TextColumn get resolveStatus => text().withDefault(const Constant('ok'))();

  /// 기록의 날짜가 이 구간에만 맞지 않아 이 구간만 날짜 모름으로 센다 (스키마 7).
  BoolColumn get demoted => boolean().withDefault(const Constant(false))();

  @override
  Set<Column<Object>> get primaryKey => {rideId, seq};
}

@DataClassName('RideEdgeRow')
@TableIndex(name: 'ride_edge_edge', columns: {#edge})
@TableIndex(name: 'ride_edge_ride', columns: {#rideId})
@TableIndex(name: 'ride_edge_on', columns: {#unitOn, #effectiveHi})
@TableIndex(name: 'ride_edge_off', columns: {#unitOff, #effectiveHi})
class RideEdgeTable extends Table {
  @override
  String get tableName => 'ride_edge';

  IntColumn get edge => integer()();
  TextColumn get rideId => text()();
  IntColumn get legSeq => integer()();
  IntColumn get unitOn => integer()();
  IntColumn get unitOff => integer()();

  /// 이 칸의 유효 날짜 범위. 보통 기록([RideCacheTable])과 같고, 날짜가 맞지 않는 구간의 칸만 하한이 NULL이다(날짜 모름, 스키마 7).
  TextColumn get effectiveLo => text().nullable()();
  TextColumn get effectiveHi => text().nullable()();
}

@DataClassName('RideNodeRow')
@TableIndex(name: 'ride_node_node', columns: {#node})
@TableIndex(name: 'ride_node_ride', columns: {#rideId})
class RideNodeTable extends Table {
  @override
  String get tableName => 'ride_node';

  TextColumn get node => text()();
  TextColumn get rideId => text()();
  TextColumn get role => text()();

  /// 이 역을 지난 구간들의 유효 날짜 범위 상한 (스키마 7).
  TextColumn get effectiveHi => text().nullable()();
}

@DataClassName('VisitCacheRow')
class VisitCacheTable extends Table {
  @override
  String get tableName => 'visit_cache';

  TextColumn get visitId => text()();
  TextColumn get date => text().nullable()();
  TextColumn get groupId => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {visitId};
}
