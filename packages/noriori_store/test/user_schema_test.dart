import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as s3;
import 'package:test/test.dart';

import 'support.dart';

// 사용자 DB 스키마 2: 외래 키 2개와 `photo` 표 빼기 (ARCHITECTURE §3.8).

/// 스키마 1의 원본 표. 0.1.0 b3까지의 앱이 만든 꼴 그대로 못 박아 둔다(캐시 표는 올릴 때 다시 만든다).
const _schema1 = [
  'CREATE TABLE "trip" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, '
      '"deleted_at" INTEGER NULL, "device_id" TEXT NOT NULL, "title" TEXT NOT NULL, "note" TEXT NULL, PRIMARY KEY ("id"))',
  'CREATE TABLE "ride" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, '
      '"deleted_at" INTEGER NULL, "device_id" TEXT NOT NULL, "trip_id" TEXT NULL, "date_input" TEXT NULL, '
      '"times" TEXT NULL, "train_name" TEXT NULL, "car_no" TEXT NULL, "note" TEXT NULL, "service_id" TEXT NULL, '
      '"transfer_nodes" TEXT NOT NULL DEFAULT \'[]\', "from_alighted" INTEGER NOT NULL CHECK ("from_alighted" IN (0, 1)), '
      '"to_alighted" INTEGER NOT NULL CHECK ("to_alighted" IN (0, 1)), "dataset_version" TEXT NOT NULL, '
      '"import_source" TEXT NULL, "import_raw" TEXT NULL, PRIMARY KEY ("id"))',
  'CREATE TABLE "ride_leg" ("ride_id" TEXT NOT NULL, "seq" INTEGER NOT NULL, "line_id" TEXT NOT NULL, '
      '"route_id" TEXT NOT NULL, "from_node" TEXT NOT NULL, "to_node" TEXT NOT NULL, "direction" TEXT NULL, '
      '"resolve_as_of" TEXT NULL, "resolve_unknown" INTEGER NOT NULL CHECK ("resolve_unknown" IN (0, 1)), '
      '"line_label" TEXT NOT NULL, "from_label" TEXT NOT NULL, "to_label" TEXT NOT NULL, PRIMARY KEY ("ride_id", "seq"))',
  'CREATE TABLE "visit" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, '
      '"deleted_at" INTEGER NULL, "device_id" TEXT NOT NULL, "node_id" TEXT NOT NULL, "node_label" TEXT NOT NULL, '
      '"node_explicit" INTEGER NOT NULL CHECK ("node_explicit" IN (0, 1)), "date_input" TEXT NULL, "note" TEXT NULL, '
      'PRIMARY KEY ("id"))',
  'CREATE TABLE "photo" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, '
      '"deleted_at" INTEGER NULL, "device_id" TEXT NOT NULL, "owner_type" TEXT NOT NULL, "owner_id" TEXT NOT NULL, '
      '"sha256" TEXT NOT NULL, "thumb_path" TEXT NULL, PRIMARY KEY ("id"))',
  'CREATE TABLE "setting" ("key" TEXT NOT NULL, "value" TEXT NOT NULL, PRIMARY KEY ("key"))',
  'CREATE TABLE "change_report" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, '
      '"deleted_at" INTEGER NULL, "device_id" TEXT NOT NULL, "edition" TEXT NOT NULL, "body" TEXT NOT NULL, '
      'PRIMARY KEY ("id"))',
  'CREATE TABLE "cache_state" ("id" INTEGER NOT NULL DEFAULT 1, "edition" TEXT NOT NULL, "app_build" INTEGER NOT NULL, '
      'PRIMARY KEY ("id"))',
  'CREATE TABLE "ride_cache" ("ride_id" TEXT NOT NULL, "resolve_status" TEXT NOT NULL, "date" TEXT NULL, '
      '"km10" INTEGER NULL, "effective_lo" TEXT NULL, "effective_hi" TEXT NULL, PRIMARY KEY ("ride_id"))',
  'CREATE INDEX ride_trip ON ride (trip_id)',
  'CREATE INDEX visit_node ON visit (node_id)',
  'CREATE INDEX ride_deleted ON ride (deleted_at) WHERE deleted_at IS NOT NULL',
];

const _legValues = "'l_a', 'r_a', 'n_a', 'n_b', NULL, NULL, 0, '線', 'A', 'B'";

/// 스키마 1의 DB. 기록 3건(구간 2·1·1개), 없는 여정을 가리키는 기록, 기록 없는 구간을 넣는다.
void _writeSchema1(File file) {
  final db = s3.sqlite3.open(file.path);
  for (final statement in _schema1) {
    db.execute(statement);
  }
  db.execute("INSERT INTO trip VALUES ('t', 1, 10, NULL, 'd', '여정', '메모')");
  db.execute("INSERT INTO trip VALUES ('t_gone', 1, 11, 500, 'd', '지운 여정', NULL)");
  String ride(String id, String? trip, int stamp, {int? deleted}) =>
      "INSERT INTO ride VALUES ('$id', 1, $stamp, ${deleted ?? 'NULL'}, 'd', ${trip == null ? 'NULL' : "'$trip'"}, "
      "'2020-05-XX', '10:00', 'はやぶさ3号', '7', '메모 $id', NULL, '[\"n_b\"]', 1, 0, '2026-11-02', 'csv', '원문')";
  db.execute(ride('r1', 't', 21));
  db.execute(ride('r2', 't_nowhere', 22));
  db.execute(ride('r3', 't_gone', 23, deleted: 600));
  for (final (id, seq) in [('r1', 0), ('r1', 1), ('r2', 0), ('r3', 0), ('r_nowhere', 0)]) {
    db.execute("INSERT INTO ride_leg VALUES ('$id', $seq, $_legValues)");
  }
  db.execute("INSERT INTO visit VALUES ('v', 1, 31, NULL, 'd', 'n_a', 'A', 1, '2021-01-02', NULL)");
  db.execute("INSERT INTO photo VALUES ('p', 1, 1, NULL, 'd', 'ride', 'r1', 'ab', NULL)");
  db.execute("INSERT INTO setting VALUES ('theme', 'dark'), ('device_id', '기기')");
  db.execute("INSERT INTO change_report VALUES ('n', 900, 41, NULL, 'd', 'e', '[]')");
  db.execute("INSERT INTO cache_state VALUES (1, '2026-11-02', 1)");
  db.execute("INSERT INTO ride_cache VALUES ('r1', 'ok', '2020-05-XX', 2, NULL, NULL)");
  db.execute('PRAGMA user_version = 1');
  db.close();
}

Map<String, String?> _definitions(File file) {
  final db = s3.sqlite3.open(file.path, mode: s3.OpenMode.readOnly);
  try {
    return {
      for (final row in db.select(
        "SELECT type || ' ' || name AS name, sql FROM sqlite_master WHERE name NOT LIKE 'sqlite_%' ORDER BY 1",
      ))
        row['name'] as String: row['sql'] as String?,
    };
  } finally {
    db.close();
  }
}

/// 애칭 열차를 고른 [ride].
Ride _withTrain(Ride ride, String train) => Ride(
      rideId: ride.rideId,
      legs: ride.legs,
      datasetVersion: ride.datasetVersion,
      createdAt: ride.createdAt,
      updatedAt: ride.updatedAt,
      deviceId: ride.deviceId,
      transferNodes: ride.transferNodes,
      namedTrainId: NamedTrainId(train),
    );

void main() {
  late Directory scratch;
  late StorePaths paths;

  setUp(() {
    scratch = Directory.systemTemp.createTempSync('schema-test');
    addTearDown(() => scratch.deleteSync(recursive: true));
    paths = StorePaths(Directory(p.join(scratch.path, 'app')));
  });

  // 실제 버전과 실제 단계로 연다
  ColdStart cold() => ColdStart(
        paths: paths,
        assets: MemoryAssets(packFiles(scratch), edition: '2026-11-02'),
        appBuild: 1,
        interpreter: (_) async => StubInterpreter(),
        now: () => 1000,
        connect: openDirect,
      );

  Future<UserDb> open(String name) async {
    final db = UserDb(openDirect(File(p.join(scratch.path, '$name.sqlite'))));
    addTearDown(db.close);
    return db;
  }

  Trip trip(String id, {int? deletedAt, int updatedAt = 0}) =>
      Trip(tripId: TripId(id), title: '여정 $id', createdAt: 1, updatedAt: updatedAt, deletedAt: deletedAt, deviceId: 'd');

  group('스키마 1에서 올리기', () {
    test('버전 번호와 단계가 한 쌍이다', () {
      expect(userSchemaVersion, 7);
      expect(backupSteps.keys, [for (var from = 1; from < userSchemaVersion; from++) from]);
    });

    test('행은 그대로고 표의 꼴은 새로 만든 DB와 같다', () async {
      paths.support.createSync(recursive: true);
      _writeSchema1(paths.userDb);
      final outcome = await cold().run();
      final session = (outcome as StartReady).session;
      final store = session.records;

      final version = await session.db.customSelect('PRAGMA user_version').getSingle();
      expect(version.read<int>('user_version'), userSchemaVersion);
      expect(File(p.join(paths.support.path, 'user.before-1.sqlite')).existsSync(), isTrue, reason: '올리기 전 사본');

      final rides = {for (final ride in await store.allRides()) ride.id: ride};
      expect(rides.keys, unorderedEquals(['r1', 'r2', 'r3']));
      final r1 = rides['r1']!;
      expect(r1.tripId, 't');
      expect(r1.legs.map((leg) => leg.seq), [0, 1]);
      expect(r1.legs.first.lineLabel, '線');
      expect(
        [r1.updatedAt, r1.dateInput, r1.times, r1.trainName, r1.carNo, r1.note, r1.importSource, r1.importRaw],
        [21, '2020-05-XX', '10:00', 'はやぶさ3号', '7', '메모 r1', 'csv', '원문'],
      );
      expect(r1.transferNodes, ['n_b']);
      expect([r1.fromAlighted, r1.toAlighted], [true, false]);
      // 없는 여정을 가리키던 기록은 묶음만 풀린다. 시각은 그대로다
      expect(rides['r2']!.tripId, isNull);
      expect(rides['r2']!.updatedAt, 22);
      expect(rides['r2']!.legs, hasLength(1));
      // 삭제 표시인 여정도 행이 있으면 가리킬 수 있다
      expect(rides['r3']!.tripId, 't_gone');
      expect(rides['r3']!.deletedAt, 600);
      final legs = await session.db.customSelect('SELECT ride_id FROM ride_leg ORDER BY ride_id, seq').get();
      expect(legs.map((row) => row.read<String>('ride_id')), ['r1', 'r1', 'r2', 'r3'], reason: '기록 없는 구간은 버린다');

      expect((await store.trip(const TripId('t')))!.note, '메모');
      expect((await store.trip(const TripId('t_gone')))!.deletedAt, 500);
      final visit = (await store.visit(const VisitId('v')))!;
      expect([visit.updatedAt, visit.dateInput, visit.nodeExplicit, visit.tone], [31, '2021-01-02', true, null]);
      expect((await store.snapshot()).changeNotes.single.updatedAt, 41);
      expect(await SettingStore(session.db).read('device_id'), '기기');
      expect(await session.db.select(session.db.rideCacheTable).get(), hasLength(2), reason: '캐시는 다시 만든다');
      await session.close();

      final fresh = File(p.join(scratch.path, 'fresh.sqlite'));
      final db = UserDb(openDirect(fresh));
      await db.customSelect('SELECT 1').get();
      await db.close();
      expect(_definitions(paths.userDb), _definitions(fresh));
      expect(_definitions(fresh).keys, isNot(contains('table photo')));
    });

    test('스키마 2의 방문은 갈래 칸이 NULL(역 전체 방문)로 남고 표의 꼴은 새로 만든 DB와 같다', () async {
      paths.support.createSync(recursive: true);
      _writeSchema1(paths.userDb);
      // 스키마 2까지만 올린다. 그 판의 방문 표에는 tone이 없다
      final two = UserDb(openDirect(paths.userDb), version: 2);
      final columns = await two.customSelect("SELECT name FROM pragma_table_info('visit')").get();
      expect(columns.map((row) => row.read<String>('name')), isNot(contains('tone')));
      await two.close();

      final session = ((await cold().run()) as StartReady).session;
      final version = await session.db.customSelect('PRAGMA user_version').getSingle();
      expect(version.read<int>('user_version'), userSchemaVersion);
      expect(File(p.join(paths.support.path, 'user.before-2.sqlite')).existsSync(), isTrue, reason: '올리기 전 사본');
      final store = session.records;
      final visit = (await store.visit(const VisitId('v')))!;
      expect([visit.nodeId.value, visit.dateInput, visit.tone], ['n_a', '2021-01-02', null]);
      // 올린 DB에 갈래를 고른 방문을 쓰고 읽는다
      await store.apply(const Change(before: [], after: [
        Visit(
          visitId: VisitId('v_jr'),
          nodeId: NodeId('n_a'),
          nodeLabel: 'A',
          nodeExplicit: true,
          createdAt: 1,
          updatedAt: 1,
          deviceId: 'd',
          tone: RailTone.jr,
        ),
      ]));
      expect((await store.visit(const VisitId('v_jr')))!.tone, RailTone.jr);
      await session.close();

      final fresh = File(p.join(scratch.path, 'fresh.sqlite'));
      final db = UserDb(openDirect(fresh));
      await db.customSelect('SELECT 1').get();
      await db.close();
      expect(_definitions(paths.userDb), _definitions(fresh));
    });

    test('스키마 3(1.0.4)의 기록은 묶음 칸이 NULL로 올라오고, 채움이 한 번에 기록을 다시 묶는다', () async {
      paths.support.createSync(recursive: true);
      _writeSchema1(paths.userDb);
      // 스키마 3까지만 올린다. 그 판의 기록 표에는 묶음 칸이 없다
      final three = UserDb(openDirect(paths.userDb), version: 3);
      final columns = await three.customSelect("SELECT name FROM pragma_table_info('ride')").get();
      expect(columns.map((row) => row.read<String>('name')), isNot(contains('journey_id')));
      // 1.0.4의 한 번에 기록: 같은 기기·같은 시각에 노선마다 한 기록. ID에도 그 시각이 들어 있다
      final [j1, j2, j3] = [for (final i in [1, 2, 3]) uuidV7(millis: 5000, randomBytes: List.filled(10, i))];
      for (final (id, from, to) in [(j2, 'n_b', 'n_c'), (j1, 'n_a', 'n_b'), (j3, 'n_c', 'n_d')]) {
        await three.customStatement(
          "INSERT INTO ride (id, created_at, updated_at, deleted_at, device_id, transfer_nodes, from_alighted, to_alighted, "
          "dataset_version) VALUES ('$id', 5000, 5000, NULL, 'd', '[]', 1, 1, 'e')",
        );
        await three.customStatement(
          "INSERT INTO ride_leg VALUES ('$id', 0, 'l_a', 'r_a', '$from', '$to', NULL, NULL, 0, '線', 'A', 'B')",
        );
      }
      await three.close();

      final session = ((await cold().run()) as StartReady).session;
      final version = await session.db.customSelect('PRAGMA user_version').getSingle();
      expect(version.read<int>('user_version'), userSchemaVersion);
      expect(File(p.join(paths.support.path, 'user.before-3.sqlite')).existsSync(), isTrue, reason: '올리기 전 사본');
      // 스키마 5: 다시 만든 해석 캐시에 화면 노선 칸이 있다
      final cacheColumns = await session.db.customSelect("SELECT name FROM pragma_table_info('ride_leg_cache')").get();
      expect([for (final row in cacheColumns) row.read<String>('name')], contains('shown_line_id'));
      final store = session.records;
      final before = {for (final ride in await store.allRides()) ride.id: ride};
      expect([for (final id in [j1, j2, j3]) (before[id]!.journeyId, before[id]!.journeySeq)], everyElement((null, null)));
      final indexes = await session.db.customSelect("SELECT name FROM pragma_index_list('ride')").get();
      expect(indexes.map((row) => row.read<String>('name')), contains('ride_journey'));

      expect(await store.fillOldJourneys((node) => node), 3);
      final after = {for (final ride in await store.allRides()) ride.id: ride};
      expect([for (final id in [j1, j2, j3]) (after[id]!.journeyId, after[id]!.journeySeq)], [
        (RideId(j1), 0),
        (RideId(j1), 1),
        (RideId(j1), 2),
      ]);
      expect([for (final id in [j1, j2, j3]) after[id]!.updatedAt], everyElement(5000), reason: '사용자가 고친 것이 아니다');
      // 가져온 기록(같은 시각의 r1·r2)은 묶지 않는다
      expect(after['r1']!.journeyId, isNull);
      expect(await store.fillOldJourneys((node) => node), 0, reason: '두 번째는 바꿀 것이 없다');
      final listed = {for (final ride in await RecordQueries(session.db).watchRides().first) ride.rideId.value: ride};
      expect((listed[j3]!.journeyId, listed[j3]!.journeySeq), (RideId(j1), 2));
      await session.close();

      final fresh = File(p.join(scratch.path, 'fresh.sqlite'));
      final db = UserDb(openDirect(fresh));
      await db.customSelect('SELECT 1').get();
      await db.close();
      expect(_definitions(paths.userDb), _definitions(fresh));
    });

    Future<Map<String, List<Map<String, Object?>>>> rowsOf(UserDb db) async => {
          for (final (table, order) in [('trip', 'id'), ('ride', 'id'), ('ride_leg', 'ride_id, seq'), ('visit', 'id'), ('setting', 'key')])
            table: [for (final row in await db.customSelect('SELECT * FROM $table ORDER BY $order').get()) row.data],
        };

    test('스키마 4의 행은 한 칸도 바뀌지 않고, 계통·애칭 열차 칸만 NULL로 더해진다. 이미 묶인 기록은 다시 묶지 않는다', () async {
      paths.support.createSync(recursive: true);
      _writeSchema1(paths.userDb);
      final four = UserDb(openDirect(paths.userDb), version: 4);
      Future<List<String>> columnsOf(UserDb db, String table) async =>
          [for (final row in await db.customSelect("SELECT name FROM pragma_table_info('$table')").get()) row.read<String>('name')];
      expect(await columnsOf(four, 'ride'), allOf(containsAll(['journey_id', 'journey_seq']), isNot(contains('named_train_id'))));
      expect(await columnsOf(four, 'ride_leg'), isNot(contains('shown_service_id')));
      // 모든 칸이 찬 기록과 비울 수 있는 칸이 다 빈 기록, 한 번에 기록으로 묶인 둘, 갈래를 적은 방문
      for (final statement in [
        "INSERT INTO trip VALUES ('t4', 10, 20, NULL, 'd4', '여정', '여정 메모')",
        "INSERT INTO ride (id, created_at, updated_at, deleted_at, device_id, trip_id, date_input, times, train_name, car_no, note, "
            "service_id, transfer_nodes, from_alighted, to_alighted, dataset_version, import_source, import_raw, journey_id, journey_seq) "
            "VALUES ('full4', 11, 21, NULL, 'd4', 't4', '2020-05-05', '09:00', 'はるか1号', '4', '메모', 's_x', '[\"n_c\"]', 0, 1, 'e4', "
            "'file.csv', 'raw', 'full4', 0)",
        "INSERT INTO ride (id, created_at, updated_at, device_id, transfer_nodes, from_alighted, to_alighted, dataset_version, "
            "journey_id, journey_seq) VALUES ('next4', 11, 21, 'd4', '[]', 1, 1, 'e4', 'full4', 1)",
        "INSERT INTO ride (id, created_at, updated_at, device_id, transfer_nodes, from_alighted, to_alighted, dataset_version) "
            "VALUES ('bare4', 12, 22, 'd4', '[]', 1, 1, 'e4')",
        "INSERT INTO ride_leg VALUES ('full4', 0, 'l_a', 'r_a', 'n_a', 'n_c', 'seq_up', '2020-05-05', 1, '線', 'A', 'C')",
        "INSERT INTO ride_leg VALUES ('full4', 1, 'l_b', 'r_b', 'n_c', 'n_b', NULL, NULL, 0, '線2', 'C', 'B')",
        "INSERT INTO ride_leg VALUES ('next4', 0, 'l_b', 'r_b', 'n_b', 'n_d', NULL, NULL, 0, '線2', 'B', 'D')",
        "INSERT INTO ride_leg VALUES ('bare4', 0, 'l_a', 'r_a', 'n_a', 'n_b', NULL, NULL, 0, '線', 'A', 'B')",
        "INSERT INTO visit (id, created_at, updated_at, device_id, node_id, node_label, node_explicit, date_input, note, tone) "
            "VALUES ('v4', 13, 23, 'd4', 'n_c', 'C', 1, '2021-03-04', '방문 메모', 'jr')",
        // 지금 코드는 캐시 표를 늘 새 꼴로 만든다. 스키마 4의 기기처럼 화면 노선 칸이 없는 옛 꼴로 바꿔 둔다
        'DROP TABLE ride_leg_cache',
        'CREATE TABLE ride_leg_cache ("ride_id" TEXT NOT NULL, "seq" INTEGER NOT NULL, "line_id" TEXT NOT NULL, '
            '"route_id" TEXT NOT NULL, "km10" INTEGER NOT NULL, PRIMARY KEY ("ride_id", "seq"))',
        "INSERT INTO ride_leg_cache VALUES ('full4', 0, 'l_a', 'r_a', 10)",
      ]) {
        await four.customStatement(statement);
      }
      final before = await rowsOf(four);
      await four.close();

      final session = ((await cold().run()) as StartReady).session;
      final version = await session.db.customSelect('PRAGMA user_version').getSingle();
      expect(version.read<int>('user_version'), userSchemaVersion);
      expect(File(p.join(paths.support.path, 'user.before-4.sqlite')).existsSync(), isTrue, reason: '올리기 전 사본');
      expect(await session.db.customSelect('PRAGMA foreign_key_check').get(), isEmpty);
      expect(await columnsOf(session.db, 'ride_leg_cache'), containsAll(['shown_line_id', 'resolve_status', 'demoted']));
      final after = await rowsOf(session.db);
      for (final (table, added) in [('trip', null), ('ride', 'named_train_id'), ('ride_leg', 'shown_service_id'), ('visit', null)]) {
        expect(before[table], isNotEmpty, reason: table);
        if (added != null) {
          expect(after[table]!.map((row) => row.containsKey(added) && row[added] == null), everyElement(isTrue), reason: '$table.$added');
        }
        expect([for (final row in after[table]!) {...row}..remove(added)], before[table], reason: table);
      }

      // 묶음은 스키마 4에서 이미 정해졌다. 채움이 바꾸지 않는다
      final store = session.records;
      await store.fillOldJourneys((node) => node);
      final rides = {for (final ride in await store.allRides()) ride.id: ride};
      expect((rides['full4']!.journeyId, rides['full4']!.journeySeq), (const RideId('full4'), 0));
      expect((rides['next4']!.journeyId, rides['next4']!.journeySeq), (const RideId('full4'), 1));
      expect(rides['bare4']!.journeyId, isNull);
      expect([for (final leg in rides['full4']!.legs) (leg.lineLabel, leg.shownServiceId)], [('線', null), ('線2', null)]);
      await session.close();

      final fresh = File(p.join(scratch.path, 'fresh-from4.sqlite'));
      final db = UserDb(openDirect(fresh));
      await db.customSelect('SELECT 1').get();
      await db.close();
      expect(_definitions(paths.userDb), _definitions(fresh));
    });

    test('스키마 5(1.0.x)의 구간은 표시용 계통 칸이 NULL로 올라오고, 고른 계통은 저장·수정·백업을 거쳐 남는다', () async {
      paths.support.createSync(recursive: true);
      _writeSchema1(paths.userDb);
      // 스키마 5까지만 올린다. 그 판의 구간 표에는 표시용 계통 칸이 없다
      final five = UserDb(openDirect(paths.userDb), version: 5);
      final columns = await five.customSelect("SELECT name FROM pragma_table_info('ride_leg')").get();
      expect(columns.map((row) => row.read<String>('name')), isNot(contains('shown_service_id')));
      await five.customStatement(
        "INSERT INTO ride (id, created_at, updated_at, deleted_at, device_id, transfer_nodes, from_alighted, to_alighted, "
        "dataset_version) VALUES ('s5', 5000, 5000, NULL, 'd', '[]', 1, 1, 'e')",
      );
      await five.customStatement("INSERT INTO ride_leg VALUES ('s5', 0, 'l_a', 'r_a', 'n_a', 'n_b', NULL, NULL, 0, '線', 'A', 'B')");
      await five.close();

      final session = ((await cold().run()) as StartReady).session;
      final version = await session.db.customSelect('PRAGMA user_version').getSingle();
      expect(version.read<int>('user_version'), userSchemaVersion);
      expect(File(p.join(paths.support.path, 'user.before-5.sqlite')).existsSync(), isTrue, reason: '올리기 전 사본');
      final store = session.records;
      final old = (await store.allRides()).firstWhere((ride) => ride.id == 's5');
      expect([old.legs.single.shownServiceId, old.legs.single.lineLabel, old.updatedAt], [null, '線', 5000]);

      // 고른 계통을 저장하고, 이름표만 고친 수정에도 남는다
      final picked = sampleRide('p', legs: 2);
      final withService = picked.piece(
        id: picked.rideId,
        legs: [picked.legs.first.withShownService('s_keihin_tohoku'), picked.legs.last],
        transferNodes: picked.transferNodes,
        fromAlighted: picked.fromAlighted,
        toAlighted: picked.toAlighted,
        updatedAt: 1,
        deletedAt: null,
      );
      await store.apply(Change(before: const [], after: [withService]));
      final saved = (await store.allRides()).firstWhere((ride) => ride.id == 'p');
      expect([for (final leg in saved.legs) leg.shownServiceId], ['s_keihin_tohoku', null]);
      final relabeled = saved.piece(
        id: saved.rideId,
        legs: [for (final leg in saved.legs) leg.labeled(lineLabel: '新', fromLabel: leg.fromLabel, toLabel: leg.toLabel)],
        transferNodes: saved.transferNodes,
        fromAlighted: saved.fromAlighted,
        toAlighted: saved.toAlighted,
        updatedAt: 2,
        deletedAt: null,
      );
      await store.apply(Change(before: [saved], after: [relabeled]));
      final edited = (await store.allRides()).firstWhere((ride) => ride.id == 'p');
      expect([for (final leg in edited.legs) (leg.lineLabel, leg.shownServiceId)], [('新', 's_keihin_tohoku'), ('新', null)]);
      // 백업에 들어가고 다시 읽힌다
      final snapshot = await store.snapshot();
      final text = BackupFile(
        header: const BackupHeader(userVersion: userSchemaVersion, edition: 'e', appBuild: 1, exportedAt: 1),
        contents: snapshot,
      ).encode();
      final back = BackupFile.decode(text, upgradeTo: userSchemaVersion).contents.rides.firstWhere((ride) => ride.id == 'p');
      expect([for (final leg in back.legs) leg.shownServiceId], ['s_keihin_tohoku', null]);
      await session.close();

      final fresh = File(p.join(scratch.path, 'fresh6.sqlite'));
      final db = UserDb(openDirect(fresh));
      await db.customSelect('SELECT 1').get();
      await db.close();
      expect(_definitions(paths.userDb), _definitions(fresh));
    });

    /// 스키마 6의 기록 두 개. 모든 칸이 찬 것과 비울 수 있는 칸이 다 빈 것이다.
    Future<void> writeSix(UserDb six) async {
      for (final statement in [
        "INSERT INTO trip VALUES ('t6', 10, 20, NULL, 'd6', '여정', '여정 메모')",
        "INSERT INTO ride (id, created_at, updated_at, deleted_at, device_id, trip_id, date_input, times, train_name, car_no, note, "
            "service_id, transfer_nodes, from_alighted, to_alighted, dataset_version, import_source, import_raw, journey_id, journey_seq) "
            "VALUES ('full6', 11, 21, NULL, 'd6', 't6', '2020-05-05', '09:00', 'はるか1号', '4', '메모', 's_x', '[\"n_c\"]', 0, 1, 'e6', "
            "'file.csv', 'raw', 'full6', 0)",
        "INSERT INTO ride (id, created_at, updated_at, device_id, transfer_nodes, from_alighted, to_alighted, dataset_version) "
            "VALUES ('bare6', 12, 22, 'd6', '[]', 1, 1, 'e6')",
        "INSERT INTO ride_leg VALUES ('full6', 0, 'l_a', 'r_a', 'n_a', 'n_c', 'seq_up', '2020-05-05', 1, '線', 'A', 'C', 's_y')",
        "INSERT INTO ride_leg VALUES ('full6', 1, 'l_b', 'r_b', 'n_c', 'n_b', NULL, NULL, 0, '線2', 'C', 'B', NULL)",
        "INSERT INTO ride_leg VALUES ('bare6', 0, 'l_a', 'r_a', 'n_a', 'n_b', NULL, NULL, 0, '線', 'A', 'B', NULL)",
      ]) {
        await six.customStatement(statement);
      }
    }

    test('스키마 6(1.1.0~1.2.0)의 행은 한 칸도 바뀌지 않고, 애칭 열차 칸만 NULL로 더해진다', () async {
      paths.support.createSync(recursive: true);
      _writeSchema1(paths.userDb);
      final six = UserDb(openDirect(paths.userDb), version: 6);
      expect([for (final row in await six.customSelect("SELECT name FROM pragma_table_info('ride')").get()) row.read<String>('name')],
          isNot(contains('named_train_id')));
      await writeSix(six);
      final before = await rowsOf(six);
      await six.close();

      final session = ((await cold().run()) as StartReady).session;
      expect(File(p.join(paths.support.path, 'user.before-6.sqlite')).existsSync(), isTrue, reason: '올리기 전 사본');
      final after = await rowsOf(session.db);
      expect(after['ride']!.map((row) => row.containsKey('named_train_id') && row['named_train_id'] == null), everyElement(isTrue));
      for (final table in ['trip', 'ride', 'ride_leg', 'visit']) {
        expect([for (final row in after[table]!) {...row}..remove('named_train_id')], before[table], reason: table);
      }

      // 고른 열차는 저장·수정·백업을 거쳐 남고, 뗄 수도 있다
      final store = session.records;
      final old = (await store.ride(const RideId('full6')))!;
      Ride edited(Ride ride, {bool clear = false}) => ride.edited(
            dateInput: ride.dateInput,
            times: ride.times,
            trainName: ride.trainName,
            carNo: ride.carNo,
            note: '고침',
            fromAlighted: ride.fromAlighted,
            toAlighted: ride.toAlighted,
            clearNamedTrain: clear,
          );
      await store.apply(Change(before: const [], after: [_withTrain(sampleRide('n6', legs: 2), 'nt_haruka')]));
      final named = (await store.ride(const RideId('n6')))!;
      expect(named.namedTrainId, 'nt_haruka');
      await store.apply(Change(before: [named], after: [edited(named)]));
      expect((await store.ride(const RideId('n6')))!.namedTrainId, 'nt_haruka');
      expect(old.namedTrainId, isNull);
      final snapshot = await store.snapshot();
      final text = BackupFile(
        header: const BackupHeader(userVersion: userSchemaVersion, edition: 'e', appBuild: 1, exportedAt: 1),
        contents: snapshot,
      ).encode();
      final back = BackupFile.decode(text, upgradeTo: userSchemaVersion).contents;
      expect(back.sameAs(snapshot), isTrue);
      expect(back.rides.firstWhere((ride) => ride.id == 'n6').namedTrainId, 'nt_haruka');
      final again = (await store.ride(const RideId('n6')))!;
      await store.apply(Change(before: [again], after: [edited(again, clear: true)]));
      expect((await store.ride(const RideId('n6')))!.namedTrainId, isNull);
      await session.close();

      final fresh = File(p.join(scratch.path, 'fresh7.sqlite'));
      final db = UserDb(openDirect(fresh));
      await db.customSelect('SELECT 1').get();
      await db.close();
      expect(_definitions(paths.userDb), _definitions(fresh));
    });

    test('스키마 6에서 올리며 데이터도 바뀌면 변경 내역이 남는다: 기록 캐시는 견줄 때까지 살아 있다', () async {
      paths.support.createSync(recursive: true);
      _writeSchema1(paths.userDb);
      final six = UserDb(openDirect(paths.userDb), version: 6);
      await writeSix(six);
      // 앞 판에서 잰 값. full6은 새 판의 거리와 다르고 bare6은 같다. 새 판과 이름이 같은 판이어도 올린 뒤에는 다시 만든다
      for (final statement in [
        'DELETE FROM cache_state',
        'DELETE FROM ride_cache',
        "INSERT INTO cache_state (id, edition, app_build) VALUES (1, '2026-11-02', 1)",
        "INSERT INTO ride_cache (ride_id, resolve_status, date, km10) VALUES ('full6', 'ok', NULL, 77), ('bare6', 'ok', NULL, 1)",
      ]) {
        await six.customStatement(statement);
      }
      await six.close();

      final session = ((await cold().run()) as StartReady).session;
      final note = (await session.records.snapshot()).changeNotes.singleWhere((note) => note.noteId != 'n');
      expect([for (final change in decodeRideChanges(note.body)) (change.lineId, change.before, change.after, change.statusChanged, change.dateChanged)],
          [('l_a', 77, 2, false, false)]);
      final state = await session.db.select(session.db.cacheStateTable).getSingle();
      expect((state.edition, state.appBuild), ('2026-11-02', 1));
      expect({for (final row in await session.db.select(session.db.rideCacheTable).get()) row.rideId: row.km10}, containsPair('full6', 2));
      expect(await session.db.select(session.db.rideLegCacheTable).get(), isNotEmpty);
      await session.close();
      // 다시 열면 견줄 것이 없다
      final again = ((await cold().run()) as StartReady).session;
      expect((await again.records.snapshot()).changeNotes, hasLength(2));
      await again.close();
    });

    test('스키마 6의 JSON 백업도 모든 값이 그대로 올라오고 애칭 열차는 비어 있다', () async {
      // 지금 판의 백업에서 새 칸을 빼면 스키마 6의 백업이다
      final db = await open('six-backup');
      await writeSix(db);
      final store = RecordStore(db, interpreter: StubInterpreter(), now: () => 9000);
      final now = await store.snapshot();
      final json = jsonDecode(BackupFile(
        header: const BackupHeader(userVersion: userSchemaVersion, edition: 'e6', appBuild: 1, exportedAt: 7000),
        contents: now,
      ).encode()) as Map<String, Object?>;
      json['user_version'] = 6;
      final rides = (json['tables']! as Map<String, Object?>)['ride']! as List<Object?>;
      expect(rides, hasLength(2));
      for (final row in rides) {
        final fields = row! as Map<String, Object?>;
        expect(fields.containsKey('named_train_id'), isTrue);
        fields.remove('named_train_id');
      }
      final read = BackupFile.decode(jsonEncode(json), upgradeTo: userSchemaVersion).contents;
      expect(read.sameAs(now), isTrue);
      final other = await open('six-merged');
      final target = RecordStore(other, interpreter: StubInterpreter(), now: () => 9000);
      expect(await target.merge(read), 3);
      final merged = await rowsOf(other);
      final source = await rowsOf(db);
      for (final table in ['trip', 'ride', 'ride_leg']) {
        expect(merged[table], source[table], reason: table);
      }
      expect(merged['ride']!.map((row) => row['named_train_id']), everyElement(isNull));
    });

    test('채움은 updated_at·변경 내역을 바꾸지 않고 목록 스트림에 알린다', () async {
      final db = await open('fill');
      final store = RecordStore(db, interpreter: StubInterpreter(), now: () => 9000);
      await store.apply(Change(before: const [], after: [sampleRide('a'), sampleRide('b')]));
      final stamps = {for (final ride in await store.allRides()) ride.id: ride.updatedAt};
      final notes = (await store.snapshot()).changeNotes.length;
      final seen = <List<String?>>[];
      final watching = RecordQueries(db).watchRides().listen((rows) => seen.add([for (final r in rows) r.journeyId?.value]));
      addTearDown(watching.cancel);
      await pumpEventQueue();
      expect(
        await store.fillJourneys(const [
          JourneyFill(rideId: 'a', journeyId: 'a', seq: 0),
          JourneyFill(rideId: 'b', journeyId: 'a', seq: 1),
        ]),
        2,
      );
      expect(await store.fillJourneys(const []), 0);
      final rides = {for (final ride in await store.allRides()) ride.id: ride};
      expect({for (final MapEntry(:key, :value) in rides.entries) key: value.updatedAt}, stamps);
      expect([rides['a']!.journeySeq, rides['b']!.journeyId], [0, const RideId('a')]);
      expect((await store.snapshot()).changeNotes, hasLength(notes));
      await pumpEventQueue();
      expect(seen.last, ['a', 'a']);
    });

    test('올린 DB를 다시 열어도 같은 단계를 또 돌리지 않는다', () async {
      paths.support.createSync(recursive: true);
      _writeSchema1(paths.userDb);
      await ((await cold().run()) as StartReady).session.close();
      final before = _definitions(paths.userDb);
      final session = ((await cold().run()) as StartReady).session;
      addTearDown(session.close);
      expect(await session.records.allRides(), hasLength(3));
      expect(_definitions(paths.userDb), before);
    });

    test('옛 격리 사본도 같은 단계로 올려 살린다', () {
      final dir = Directory(p.join(paths.quarantine.path, '1000'))..createSync(recursive: true);
      final copy = File(p.join(dir.path, 'user.sqlite'));
      _writeSchema1(copy);
      final salvaged = const QuarantineSalvage().read([QuarantineCopy(name: '1000', files: [copy])]);
      expect(salvaged.unreadable, isEmpty);
      expect(salvaged.dropped, 0);
      expect(salvaged.contents.rides.map((ride) => ride.id), unorderedEquals(['r1', 'r2', 'r3']));
      expect(salvaged.contents.trips, hasLength(2));
    });
  });

  test('판 번호가 지워진 스키마 1의 격리 사본도 옛 백업과 같은 단계로 올려 살린다', () {
    Salvaged read(String name, {required int version}) {
      final file = File(p.join(scratch.path, name, 'user.sqlite'))..parent.createSync();
      _writeSchema1(file);
      final raw = s3.sqlite3.open(file.path);
      raw.execute('PRAGMA user_version = $version');
      raw.close();
      final own = UserDbFile(file, quarantine: Directory(p.join(scratch.path, name, 'quarantine')))..moveToQuarantine(1000);
      return const QuarantineSalvage().read(own.openCopies);
    }

    final whole = read('whole', version: 1);
    final got = read('blank', version: 0);
    expect(got.unreadable, isEmpty);
    expect(got.contents.rides, isNotEmpty);
    expect(got.contents.sameAs(whole.contents), isTrue);
  });

  group('외래 키', () {
    Future<int> enforced(UserDb db) async =>
        (await db.customSelect('PRAGMA foreign_keys').getSingle()).read<int>('foreign_keys');

    test('어느 연결이든 켜져 있다', () async {
      final direct = await open('direct');
      expect(await enforced(direct), 1);
      expect(await direct.transaction(() => enforced(direct)), 1);

      final memory = UserDb(NativeDatabase.memory());
      addTearDown(memory.close);
      expect(await enforced(memory), 1);

      // 쓰기 연결과 읽기 풀
      final background = UserDb(openBackground(File(p.join(scratch.path, 'background.sqlite'))));
      addTearDown(background.close);
      expect(await enforced(background), 1);
      expect(await background.transaction(() => enforced(background)), 1);
      await expectLater(
        background.customStatement("INSERT INTO ride_leg VALUES ('nowhere', 0, $_legValues)"),
        throwsA(anything),
      );
    });

    test('선언은 2개다', () async {
      final db = await open('declared');
      Future<List<String>> keys(String table) async => [
            for (final row in await db.customSelect('PRAGMA foreign_key_list($table)').get())
              '${row.read<String>('from')} → ${row.read<String>('table')}.${row.read<String>('to')} '
                  '${row.read<String>('on_delete')}',
          ];
      expect(await keys('ride_leg'), ['ride_id → ride.id CASCADE']);
      expect(await keys('ride'), ['trip_id → trip.id SET NULL']);
      for (final table in ['trip', 'visit', 'setting', 'change_report']) {
        expect(await keys(table), isEmpty);
      }
    });

    test('기록을 지우면 구간이 함께 지워지고, 여정을 지우면 묶음만 풀린다', () async {
      final db = await open('actions');
      final store = RecordStore(db, interpreter: StubInterpreter(), now: () => 1000);
      await store.apply(Change(before: const [], after: [trip('t'), sampleRide('r', legs: 2).inTrip(const TripId('t'))]));
      final stamp = (await store.ride(const RideId('r')))!.updatedAt;
      await db.customStatement("DELETE FROM trip WHERE id = 't'");
      final loose = (await store.ride(const RideId('r')))!;
      expect(loose.tripId, isNull);
      expect(loose.updatedAt, stamp);
      expect(loose.legs, hasLength(2));
      await db.customStatement("DELETE FROM ride WHERE id = 'r'");
      expect(await db.select(db.rideLegTable).get(), isEmpty);
    });
  });

  group('쓰는 차례', () {
    test('한 변경에서 기록이 여정보다 앞에 와도 여정을 먼저 쓴다', () async {
      final db = await open('order');
      final store = RecordStore(db, interpreter: StubInterpreter(), now: () => 1000);
      final change = await store.apply(
        Change(
          before: const [],
          after: [
            sampleRide('r1').inTrip(const TripId('t')),
            sampleVisit('v'),
            trip('t'),
            sampleRide('r2', legs: 3).inTrip(const TripId('t')),
          ],
        ),
      );
      expect(change.after.map((row) => row.id), ['t', 'r1', 'v', 'r2']);
      expect((await store.ride(const RideId('r1')))!.tripId, 't');
      expect((await store.ride(const RideId('r2')))!.legs, hasLength(3));
      // 되돌리기도 같은 길이다
      await store.apply(change.undo(now: 2000));
      expect((await store.trip(const TripId('t')))!.isDeleted, isTrue);
      expect((await store.ride(const RideId('r1')))!.isDeleted, isTrue);
    });

    test('가져오기 크기의 변경도 묶음 경계와 상관없이 들어간다', () async {
      final db = await open('chunks');
      final store = RecordStore(db, interpreter: StubInterpreter(), now: () => 1000);
      final rides = [for (var i = 0; i < 250; i++) sampleRide('r$i').inTrip(TripId('t${i % 3}'))];
      await store.apply(Change(before: const [], after: [...rides, for (var i = 0; i < 3; i++) trip('t$i')]));
      final saved = await store.allRides();
      expect(saved, hasLength(250));
      expect(saved.every((ride) => ride.tripId != null && ride.legs.length == 1), isTrue);
    });

    test('없는 여정을 가리키는 기록은 묶음을 풀어 쓴다', () async {
      final db = await open('dangling');
      final store = RecordStore(db, interpreter: StubInterpreter(), now: () => 1000);
      final change = await store.apply(Change(before: const [], after: [sampleRide('r').inTrip(const TripId('nowhere'))]));
      expect((change.after.single as Ride).tripId, isNull);
      expect((await store.ride(const RideId('r')))!.tripId, isNull);
    });

    test('병합: 보존 기간이 지나 받지 않는 여정의 기록은 묶음이 풀려 들어온다', () async {
      const day = 24 * 60 * 60 * 1000;
      const today = 800 * day;
      final db = await open('merge');
      final store = RecordStore(db, interpreter: StubInterpreter(), now: () => today);
      final incoming = BackupContents(
        // 기록이 여정보다 앞에 있는 파일
        trips: [trip('t_live', updatedAt: 5), trip('t_old', deletedAt: today - 400 * day, updatedAt: 6)],
        rides: [
          sampleRide('a').inTrip(const TripId('t_live')).stamped(7) as Ride,
          sampleRide('b', legs: 2).inTrip(const TripId('t_old')).stamped(8) as Ride,
          sampleRide('c').inTrip(const TripId('t_missing')).stamped(9) as Ride,
        ],
        visits: const [],
      );
      expect(await store.merge(incoming), 4, reason: '지난 삭제 표시 1개만 받지 않는다');
      expect(await store.trip(const TripId('t_old')), isNull);
      expect((await store.ride(const RideId('a')))!.tripId, 't_live');
      final b = (await store.ride(const RideId('b')))!;
      expect([b.tripId, b.updatedAt, b.legs.length], [null, 8, 2]);
      expect((await store.ride(const RideId('c')))!.tripId, isNull);
      // 다시 합쳐도 바뀌는 것이 없다
      expect(await store.merge(incoming), 0);
      expect((await db.customSelect('PRAGMA foreign_key_check').get()), isEmpty);
    });

    test('되돌리기: 스냅샷의 여정과 기록을 함께 되살린다', () async {
      final db = await open('revert');
      var clock = 1000;
      final store = RecordStore(db, interpreter: StubInterpreter(), now: () => clock);
      await store.apply(Change(before: const [], after: [trip('t'), sampleRide('r', legs: 2).inTrip(const TripId('t'))]));
      final snapshot = await store.snapshot();
      clock = 2000;
      final other = await open('revert-other');
      final blank = RecordStore(other, interpreter: StubInterpreter(), now: () => clock);
      expect(await blank.revertTo(snapshot), 2);
      expect((await blank.ride(const RideId('r')))!.tripId, 't');
      expect((await blank.ride(const RideId('r')))!.legs, hasLength(2));
    });

    test('정리: 삭제 표시인 여정을 지우면 살아 있는 기록은 묶음만 풀린다', () async {
      const day = 24 * 60 * 60 * 1000;
      var clock = 1000;
      final db = await open('tidy');
      final store = RecordStore(db, interpreter: StubInterpreter(), now: () => clock);
      await store.apply(
        Change(
          before: const [],
          after: [
            trip('t'),
            sampleRide('live', legs: 2).inTrip(const TripId('t')),
            sampleRide('gone', legs: 2).inTrip(const TripId('t')),
          ],
        ),
      );
      final t = (await store.trip(const TripId('t')))!;
      final gone = (await store.ride(const RideId('gone')))!;
      await store.apply(Change(before: [t, gone], after: [t.withDeletedAt(clock), gone.withDeletedAt(clock)]));
      final stamp = (await store.ride(const RideId('live')))!.updatedAt;

      final seen = <List<String?>>[];
      final watching = db.select(db.rideTable).watch().listen((rows) => seen.add([for (final row in rows) row.tripId]));
      addTearDown(watching.cancel);
      clock += 366 * day;
      final report = await store.tidy();
      expect(report.dropped, 2);
      expect(await store.trip(const TripId('t')), isNull);
      expect(await store.ride(const RideId('gone')), isNull);
      final live = (await store.ride(const RideId('live')))!;
      expect([live.tripId, live.updatedAt, live.legs.length], [null, stamp, 2]);
      expect(await db.select(db.rideLegTable).get(), hasLength(2), reason: '지운 기록의 구간만 사라진다');
      expect((await db.customSelect('PRAGMA foreign_key_check').get()), isEmpty);
      await pumpEventQueue();
      expect(seen.last, [null], reason: '기록을 보는 화면에 풀린 묶음이 전해진다');
    });
  });

  group('옛 백업', () {
    /// 스키마 1의 앱이 쓴 파일. `photo` 표가 있고 머리말의 버전이 1이다.
    String backup1() => jsonEncode({
          'kind': 'noriori-backup',
          'format': 2,
          'user_version': 1,
          'edition': '2026-11-02',
          'app_build': 3,
          'exported_at': 500,
          'tables': {
            'trip': [
              {'id': 't', 'created_at': 1, 'updated_at': 10, 'deleted_at': null, 'device_id': 'd', 'title': '여정', 'note': null},
            ],
            'ride': [
              for (final (id, tripId) in [('r1', 't'), ('r2', 't_nowhere')])
                {
                  'id': id,
                  'created_at': 1,
                  'updated_at': 20,
                  'deleted_at': null,
                  'device_id': 'd',
                  'trip_id': tripId,
                  'date_input': '2020-05-XX',
                  'times': null,
                  'train_name': null,
                  'car_no': null,
                  'note': null,
                  'service_id': null,
                  'transfer_nodes': const <String>[],
                  'from_alighted': true,
                  'to_alighted': true,
                  'dataset_version': '2026-11-02',
                  'import_source': null,
                  'import_raw': null,
                  'legs': [
                    {
                      'seq': 0,
                      'line_id': 'l_a',
                      'route_id': 'r_a',
                      'from_node': 'n_a',
                      'to_node': 'n_b',
                      'direction': null,
                      'resolve_as_of': null,
                      'resolve_unknown': false,
                      'line_label': '線',
                      'from_label': 'A',
                      'to_label': 'B',
                    },
                  ],
                },
            ],
            'visit': const <Object>[],
            'setting': [
              {'key': 'theme', 'value': 'dark'},
            ],
            'photo': const <Object>[],
            'change_report': const <Object>[],
          },
        });

    test('스키마 1의 백업은 올림 단계를 거쳐 병합된다', () async {
      final db = await open('old-backup');
      final store = RecordStore(db, interpreter: StubInterpreter(), now: () => 1000);
      final folder = LocalBackupFolder(Directory(p.join(scratch.path, 'folder')));
      await folder.write('noriori-500.json', backup1());
      // 실제 버전과 실제 단계
      final restore = BackupRestore(folder: folder, records: store);
      final candidate = (await restore.candidates()).single;
      expect([candidate.state, candidate.rideCount], [CandidateState.ready, 2]);
      final outcome = await restore.merge('noriori-500.json');
      expect((outcome as RestoreMerged).taken, 3);
      expect((await store.ride(const RideId('r1')))!.tripId, 't');
      expect((await store.ride(const RideId('r2')))!.tripId, isNull);
      expect(await SettingStore(db).read('theme'), 'dark');
      expect(((await restore.merge('noriori-500.json')) as RestoreMerged).taken, 0);
    });

    /// 1.0.4(스키마 3)의 앱이 쓴 파일. 기록에 묶음 칸이 없다. [ids]의 기록은 같은 시각에 역으로 이어진다.
    // 한 번에 기록으로 6000에 함께 저장한 기록의 ID
    String k(int i) => uuidV7(millis: 6000, randomBytes: List.filled(10, i));

    String backup3({required int updatedAt, List<int> ids = const [1, 2, 3]}) => jsonEncode({
          'kind': 'noriori-backup',
          'format': 2,
          'user_version': 3,
          'edition': '2026-12-21',
          'app_build': 11,
          'exported_at': 7000,
          'tables': {
            'trip': const <Object>[],
            'ride': [
              for (final id in ids)
                {
                  'id': k(id),
                  'created_at': 6000,
                  'updated_at': updatedAt,
                  'deleted_at': null,
                  'device_id': 'old',
                  'trip_id': null,
                  'date_input': '2024-05-01',
                  'times': null,
                  'train_name': null,
                  'car_no': null,
                  'note': null,
                  'service_id': null,
                  'transfer_nodes': const <String>[],
                  'from_alighted': true,
                  'to_alighted': true,
                  'dataset_version': '2026-12-21',
                  'import_source': null,
                  'import_raw': null,
                  'legs': [
                    {
                      'seq': 0,
                      'line_id': 'l_a',
                      'route_id': 'r_a',
                      'from_node': 'n_$id',
                      'to_node': 'n_${id + 1}',
                      'direction': null,
                      'resolve_as_of': null,
                      'resolve_unknown': false,
                      'line_label': '線',
                      'from_label': 'A',
                      'to_label': 'B',
                    },
                  ],
                },
            ],
            'visit': const <Object>[],
            'setting': const <Object>[],
            'change_report': const <Object>[],
          },
        });

    test('스키마 3의 백업을 병합하면 채움이 한 번에 기록을 묶고, null로 덮은 행도 다시 채운다', () async {
      final db = await open('journey-backup');
      final store = RecordStore(db, interpreter: StubInterpreter(), now: () => 9000);
      final folder = LocalBackupFolder(Directory(p.join(scratch.path, 'folder')));
      await folder.write('noriori-7000.json', backup3(updatedAt: 6000));
      var filled = 0;
      final restore = BackupRestore(
        folder: folder,
        records: store,
        afterWrite: () async => filled += await store.fillOldJourneys((node) => node),
      );
      expect(((await restore.merge('noriori-7000.json')) as RestoreMerged).taken, 3);
      expect(filled, 3);
      Future<List<(String?, int?)>> bundle() async {
        final rides = {for (final ride in await store.allRides()) ride.id: ride};
        return [for (final id in [k(1), k(2), k(3)]) (rides[id]!.journeyId?.value, rides[id]!.journeySeq)];
      }

      expect(await bundle(), [(k(1), 0), (k(1), 1), (k(1), 2)]);
      // 더 새 시각의 옛 행 하나가 묶음을 null로 덮는다. 채움이 같은 묶음으로 되돌린다
      await folder.write('noriori-7001.json', backup3(updatedAt: 6500, ids: [2]));
      expect(((await restore.merge('noriori-7001.json')) as RestoreMerged).taken, 1);
      expect(filled, 4);
      expect(await bundle(), [(k(1), 0), (k(1), 1), (k(1), 2)]);
      // 되돌리기도 같은 길로 채운다
      final snapshot = await store.snapshot();
      await db.customStatement('UPDATE ride SET journey_id = NULL, journey_seq = NULL');
      await restore.revertTo(snapshot);
      expect(await bundle(), [(k(1), 0), (k(1), 1), (k(1), 2)]);
    });

    test('스키마 3의 스냅샷으로 되돌리면 채운 묶음 칸만 다른 기록은 다시 쓰지 않고, 달라진 하위는 돌아와 다시 묶인다', () async {
      final db = await open('journey-revert');
      var clock = 9000;
      final store = RecordStore(db, interpreter: StubInterpreter(), now: () => clock);
      final snapshot = BackupFile.decode(backup3(updatedAt: 6000), upgradeTo: userSchemaVersion).contents;
      final folder = LocalBackupFolder(Directory(p.join(scratch.path, 'folder')));
      final restore = BackupRestore(folder: folder, records: store, afterWrite: () => store.fillOldJourneys((node) => node));
      await store.merge(snapshot);
      await store.fillOldJourneys((node) => node);
      Future<Map<String, (String?, int?, int, String?)>> rows() async => {
            for (final ride in await store.allRides())
              ride.id: (ride.journeyId?.value, ride.journeySeq, ride.updatedAt, ride.note),
          };
      final filled = await rows();
      expect(filled[k(2)], (k(1), 1, 6000, null));

      final preview = await store.previewRevert(snapshot);
      expect((preview.total, preview.asksFirst), (0, false));
      await restore.revertTo(snapshot);
      expect(await rows(), filled, reason: '시각까지 그대로다. 다른 기기에서 그 뒤에 고친 값을 이기지 않는다');

      clock = 9500;
      final middle = (await store.ride(RideId(k(2))))!;
      await store.apply(Change(before: [middle], after: [
        middle.edited(
          dateInput: middle.dateInput,
          times: null,
          trainName: null,
          carNo: null,
          note: '고친 메모',
          fromAlighted: true,
          toAlighted: true,
        ),
      ]));
      clock = 9900;
      expect((await store.previewRevert(snapshot)).changed, 1);
      await restore.revertTo(snapshot);
      expect(await rows(), {...filled, k(2): (k(1), 1, 9900, null)});
    });

    test('지금 쓰는 백업에는 photo 표가 없고 다시 읽힌다', () async {
      final db = await open('new-backup');
      final store = RecordStore(db, interpreter: StubInterpreter(), now: () => 1000);
      await store.apply(Change(before: const [], after: [trip('t'), sampleRide('r').inTrip(const TripId('t'))]));
      final folder = LocalBackupFolder(Directory(p.join(scratch.path, 'folder')));
      await AutoBackup(folder: folder, records: store, edition: 'e', appBuild: 1, now: () => 2000).run();
      final text = (await folder.read((await folder.names()).single))!;
      final json = jsonDecode(text) as Map<String, Object?>;
      expect(json['user_version'], userSchemaVersion);
      expect((json['tables']! as Map<String, Object?>).keys, isNot(contains('photo')));
      final back = BackupFile.decode(text, upgradeTo: userSchemaVersion);
      expect(back.contents.sameAs(await store.snapshot()), isTrue);
    });
  });
}
