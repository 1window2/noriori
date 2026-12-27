import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'support.dart';

// 삭제한 기록의 보존 규칙 (ARCHITECTURE §3.1).
// 삭제 뒤 30일은 온전히, 그 뒤에는 내용을 비운 표시로, 365일 뒤에는 지운다.
const _day = 24 * 60 * 60 * 1000;

/// 시험의 오늘. 2026-12-03 무렵이다.
const _today = 1764700000000;

Future<List<Map<String, Object?>>> _rows(UserDb db, String table) async => [
      for (final row in await db.customSelect('SELECT * FROM $table ORDER BY rowid').get()) row.data,
    ];

void main() {
  late Directory scratch;
  late UserDb db;
  late RecordStore store;
  var clock = _today;

  UserDb open(String name) {
    final opened = UserDb(openDirect(File('${scratch.path}/$name.sqlite')));
    addTearDown(opened.close);
    return opened;
  }

  setUp(() {
    scratch = Directory.systemTemp.createTempSync('retention');
    addTearDown(() => scratch.deleteSync(recursive: true));
    clock = _today;
    db = open('user');
    store = RecordStore(db, interpreter: StubInterpreter(), now: () => clock);
  });

  Future<void> save(List<UserRecord> rows) => store.apply(Change(before: const [], after: rows));

  /// [daysAgo]일 전에 지운 기록. [extra] 밀리초만큼 더 최근이다.
  Ride gone(String id, int daysAgo, {int extra = 0}) => Ride(
        rideId: RideId(id),
        legs: sampleRide(id, legs: 2).legs,
        datasetVersion: '2026-11-02',
        createdAt: 1,
        updatedAt: 0,
        deviceId: 'd',
        deletedAt: _today - daysAgo * _day + extra,
        tripId: const TripId('t'),
        dateInput: '2015-03-14',
        times: '10:00',
        trainName: 'はやぶさ3号',
        carNo: '5',
        note: '메모',
        serviceId: const ServiceId('s'),
        transferNodes: const [NodeId('n_b')],
        importSource: 'noritsubushi:a.csv',
        importRaw: '원문',
        journeyId: RideId(id),
        journeySeq: 0,
        namedTrainId: const NamedTrainId('nt'),
      );

  Visit goneVisit(String id, int daysAgo, {int extra = 0}) => Visit(
        visitId: VisitId(id),
        nodeId: const NodeId('n_a'),
        nodeLabel: 'A',
        nodeExplicit: true,
        createdAt: 1,
        updatedAt: 0,
        deviceId: 'd',
        deletedAt: _today - daysAgo * _day + extra,
        dateInput: '2015-03-14',
        note: '메모',
      );

  Trip goneTrip(String id, int daysAgo, {int extra = 0}) => Trip(
        tripId: TripId(id),
        title: '여행',
        note: '메모',
        createdAt: 1,
        updatedAt: 0,
        deviceId: 'd',
        deletedAt: _today - daysAgo * _day + extra,
      );

  test('30일 경계: 꼭 30일이 된 행부터 내용을 비우고 시각과 ID만 남긴다', () async {
    await save([
      gone('안', 30, extra: 1),
      gone('경계', 30),
      goneVisit('v안', 30, extra: 1),
      goneVisit('v경계', 30),
      goneTrip('t안', 30, extra: 1),
      goneTrip('t경계', 30),
      sampleRide('live', legs: 2),
    ]);
    final before = {for (final row in await _rows(db, 'ride')) row['id']: row};
    final report = await store.tidy();
    expect(report.emptied, 3);
    expect(report.dropped, 0);

    final rides = {for (final row in await _rows(db, 'ride')) row['id']: row};
    expect(rides['안'], before['안'], reason: '30일 안은 온전히 둔다');
    expect(rides['live'], before['live']);
    expect(rides['경계'], {
      'id': '경계',
      'created_at': 1,
      'updated_at': before['경계']!['updated_at'],
      'deleted_at': _today - 30 * _day,
      'device_id': 'd',
      'trip_id': null,
      'date_input': null,
      'times': null,
      'train_name': null,
      'car_no': null,
      'note': null,
      'service_id': null,
      'transfer_nodes': '[]',
      'from_alighted': 0,
      'to_alighted': 0,
      'dataset_version': '',
      'import_source': null,
      'import_raw': null,
      'journey_id': null,
      'journey_seq': null,
      'named_train_id': null,
    });
    final legs = await _rows(db, 'ride_leg');
    expect({for (final leg in legs) leg['ride_id']}, {'안', 'live'});

    final visits = {for (final row in await _rows(db, 'visit')) row['id']: row};
    expect(visits['v안']!['node_label'], 'A');
    expect(visits['v경계'], {
      'id': 'v경계',
      'created_at': 1,
      'updated_at': visits['v경계']!['updated_at'],
      'deleted_at': _today - 30 * _day,
      'device_id': 'd',
      'node_id': '',
      'node_label': '',
      'node_explicit': 0,
      'date_input': null,
      'note': null,
      'tone': null,
    });
    final trips = {for (final row in await _rows(db, 'trip')) row['id']: row};
    expect(trips['t안']!['title'], '여행');
    expect(trips['t경계']!['title'], '');
    expect(trips['t경계']!['note'], isNull);
    expect(trips['t경계']!['deleted_at'], _today - 30 * _day);

    // 도메인 타입으로도 읽힌다
    final emptied = (await store.ride(const RideId('경계')))!;
    expect(emptied.legs, isEmpty);
    expect(emptied.isDeleted, isTrue);
    expect(emptied.transferNodes, isEmpty);
  });

  test('365일 경계: 꼭 365일이 된 삭제 표시부터 지운다', () async {
    await save([
      gone('남음', 365, extra: 1),
      gone('지움', 365),
      goneVisit('v남음', 365, extra: 1),
      goneVisit('v지움', 365),
      goneTrip('t남음', 365, extra: 1),
      goneTrip('t지움', 365),
      sampleRide('live'),
      sampleVisit('vlive'),
    ]);
    final report = await store.tidy();
    expect(report.dropped, 3);
    expect(report.emptied, 3, reason: '남은 것은 30일이 지났으므로 비운다');
    expect([for (final row in await _rows(db, 'ride')) row['id']], ['남음', 'live']);
    expect([for (final row in await _rows(db, 'visit')) row['id']], ['v남음', 'vlive']);
    expect([for (final row in await _rows(db, 'trip')) row['id']], ['t남음']);
    expect({for (final leg in await _rows(db, 'ride_leg')) leg['ride_id']}, {'live'});
  });

  test('다시 돌려도 같고, 정리할 것이 없으면 아무것도 쓰지 않는다', () async {
    await save([gone('a', 40), gone('b', 400), gone('c', 3), goneVisit('v', 40), goneTrip('t', 40), sampleRide('live')]);
    final first = await store.tidy();
    expect(first.emptied, 3);
    expect(first.dropped, 1);
    Future<Map<String, Object?>> all() async => {
          for (final table in ['trip', 'ride', 'ride_leg', 'visit', 'ride_cache', 'ride_edge', 'visit_cache'])
            table: await _rows(db, table),
        };
    final once = await all();
    var wrote = 0;
    final watch = db.tableUpdates().listen((_) => wrote++);
    addTearDown(watch.cancel);
    final again = await store.tidy();
    await Future<void>.delayed(Duration.zero);
    expect(again.emptied, 0);
    expect(again.dropped, 0);
    expect(await all(), once);
    expect(wrote, 0);
    // 날이 지나면 다음 것을 정리한다
    clock = _today + 27 * _day;
    expect((await store.tidy()).emptied, 1);
    clock = _today + 325 * _day;
    final later = await store.tidy();
    expect(later.dropped, 3, reason: '40일 전에 지운 기록·방문·여정');
    expect([for (final row in await _rows(db, 'ride')) row['id']], ['c', 'live'], reason: '3일 전에 지운 c는 아직 표시로 남는다');
  });

  test('살아 있는 기록과 캐시·목록·통계는 정리 앞뒤가 같다', () async {
    await save([
      sampleRide('live1', legs: 2),
      sampleRide('live2'),
      sampleVisit('vlive'),
      gone('old', 40),
      gone('older', 400),
      goneVisit('vold', 40),
    ]);
    final queries = RecordQueries(db);
    Future<Map<String, Object?>> seen() async => {
          'ride_cache': await _rows(db, 'ride_cache'),
          'ride_leg_cache': await _rows(db, 'ride_leg_cache'),
          'ride_edge': await _rows(db, 'ride_edge'),
          'ride_node': await _rows(db, 'ride_node'),
          'visit_cache': await _rows(db, 'visit_cache'),
          'rides': [for (final ride in await queries.watchRides().first) ride.rideId.value],
          'visits': [for (final visit in await queries.watchVisits(today: '2100-01-01').first) visit.node],
          'km': await queries.watchTotalKm10(today: '2100-01-01').first,
          'edges': await queries.watchRiddenEdges(today: '2100-01-01').first,
        };
    final before = await seen();
    expect(before['rides'], unorderedEquals(['live1', 'live2']));
    await store.tidy();
    expect(await seen(), before);
  });

  test('되살릴 수 있는 목록은 30일 안의 것뿐이다. 정리가 돌기 전에도 같다', () async {
    await save([gone('최근', 3), gone('경계', 30), gone('안', 30, extra: 1), gone('옛', 200), goneVisit('v최근', 29), goneVisit('v옛', 31)]);
    expect([for (final ride in await store.deletedRides()) ride.id], ['최근', '안']);
    expect([for (final visit in await store.deletedVisits()) visit.id], ['v최근']);
    await store.tidy();
    final rides = await store.deletedRides();
    expect([for (final ride in rides) ride.id], ['최근', '안']);
    expect(rides.first.legs, hasLength(2));
    expect(rides.first.note, '메모');
    expect([for (final visit in await store.deletedVisits()) visit.id], ['v최근']);
    // 날이 지나면 목록에서 빠진다
    clock = _today + 28 * _day;
    expect(await store.deletedRides(), isEmpty);
  });

  group('병합', () {
    /// 지우기 전에 나간 백업. 그 기록이 살아 있다.
    BackupContents oldBackup(String id) => BackupContents(
          trips: const [],
          rides: [
            Ride(
              rideId: RideId(id),
              legs: sampleRide(id).legs,
              datasetVersion: '2026-11-02',
              createdAt: 1,
              updatedAt: 500,
              deviceId: 'd',
              note: '옛 백업',
            ),
          ],
          visits: const [],
        );

    test('비운 삭제 표시는 옛 백업의 같은 기록을 이긴다', () async {
      await save([gone('r', 40)]);
      final stamp = (await store.ride(const RideId('r')))!.updatedAt;
      await store.tidy();
      expect((await store.ride(const RideId('r')))!.updatedAt, stamp, reason: '비우기는 시각을 올리지 않는다');
      expect(await store.merge(oldBackup('r')), 0);
      final after = (await store.ride(const RideId('r')))!;
      expect(after.isDeleted, isTrue);
      expect(after.legs, isEmpty);
      expect(await _rows(db, 'ride_cache'), isEmpty);
    });

    test('비우기 전에 나간 백업(같은 시각의 온전한 삭제 행)을 병합해도 비운 채로 남는다', () async {
      await save([gone('r', 40)]);
      final full = await store.snapshot();
      await store.tidy();
      expect(await store.merge(full), 0);
      expect((await store.ride(const RideId('r')))!.legs, isEmpty);
      expect(mergeChangesNothing(incoming: full.all, localStamps: (await store.snapshot()).stamps, now: clock), isTrue);
    });

    test('비운 표시가 든 백업은 왕복하고 새 기기에서도 그 기록을 막는다', () async {
      await save([gone('r', 40), goneVisit('v', 40), goneTrip('t', 40), sampleRide('live')]);
      await store.tidy();
      final text = BackupFile(
        header: const BackupHeader(userVersion: 1, edition: 'e', appBuild: 1, exportedAt: _today),
        contents: await store.snapshot(),
      ).encode();
      final back = BackupFile.decode(text, upgradeTo: 1);
      expect(back.contents.sameAs(await store.snapshot()), isTrue);

      final otherDb = open('other');
      final other = RecordStore(otherDb, interpreter: StubInterpreter(), now: () => clock);
      expect(await other.merge(back.contents), 4);
      expect((await other.ride(const RideId('r')))!.isDeleted, isTrue);
      expect(await other.merge(oldBackup('r')), 0, reason: '삭제 표시가 옛 백업을 막는다');
      expect((await other.ride(const RideId('r')))!.isDeleted, isTrue);
      expect(await other.deletedRides(), isEmpty, reason: '비운 표시는 되살릴 목록에 없다');
      expect((await other.tidy()).emptied, 0, reason: '이미 비운 행이다');
    });

    test('365일이 지나 지운 삭제 표시는 병합으로 다시 들어오지 않는다', () async {
      await save([gone('r', 300), sampleRide('live')]);
      final withTombstone = await store.snapshot();
      clock = _today + 65 * _day;
      expect((await store.tidy()).dropped, 1);
      expect(await store.ride(const RideId('r')), isNull);
      expect(await store.merge(withTombstone), 0);
      expect(await store.ride(const RideId('r')), isNull);
      expect(mergeChangesNothing(incoming: withTombstone.all, localStamps: (await store.snapshot()).stamps, now: clock), isTrue);
    });

    test('삭제 표시를 지운 뒤에는 그보다 오래된 백업의 그 기록이 돌아온다 (알려진 한계)', () async {
      await save([gone('r', 365)]);
      await store.tidy();
      expect(await store.merge(oldBackup('r')), 1);
      expect((await store.ride(const RideId('r')))!.isDeleted, isFalse);
    });
  });

  group('자동 백업과 회전', () {
    late LocalBackupFolder folder;

    setUp(() => folder = LocalBackupFolder(Directory('${scratch.path}/folder')));

    Future<BackupReport> backup() {
      clock += 10;
      return AutoBackup(folder: folder, records: store, edition: 'e', appBuild: 1, now: () => clock).run();
    }

    test('비우면 내용이 달라져 새 백업을 쓰고, 옛 파일은 병합할 것이 없어 회전으로 나간다', () async {
      await save([gone('r', 29), sampleRide('live')]);
      expect((await backup()).written, isTrue);
      expect((await backup()).upToDate, isTrue);
      clock += 2 * _day;
      expect((await store.tidy()).emptied, 1);
      final report = await backup();
      expect(report.written, isTrue);
      expect(report.needsMerge, isEmpty);
      // 새 파일의 삭제 행은 비어 있다
      final names = await folder.names();
      final newest = BackupFile.decode((await folder.read(names.last))!);
      expect(newest.contents.rides.singleWhere((ride) => ride.id == 'r').legs, isEmpty);
      for (var i = 0; i < 4; i++) {
        await save([sampleVisit('tick', note: '$i')]);
        final next = await backup();
        expect(next.written, isTrue);
        expect(next.needsMerge, isEmpty);
      }
      expect(await folder.names(), hasLength(3));
      expect(await folder.names(), isNot(contains(names.first)));
    });

    test('삭제 표시를 지운 뒤에도 그 표시가 든 옛 파일은 병합을 묻지 않고 회전으로 나간다', () async {
      await save([gone('r', 364), sampleRide('live')]);
      expect((await backup()).written, isTrue);
      final first = (await folder.names()).single;
      clock += 2 * _day;
      expect((await store.tidy()).dropped, 1);
      for (var i = 0; i < 4; i++) {
        await save([sampleVisit('tick', note: '$i')]);
        final report = await backup();
        expect(report.written, isTrue);
        expect(report.needsMerge, isEmpty, reason: '지운 삭제 표시만 다른 파일이다');
      }
      expect(await folder.names(), hasLength(3));
      expect(await folder.names(), isNot(contains(first)));
    });
  });

  group('변경 내역 보관', () {
    ChangeNote note(String id, int daysAgo, {int extra = 0}) => ChangeNote(
          noteId: id,
          edition: '2026-11-02',
          body: '[]',
          createdAt: _today - daysAgo * _day + extra,
          updatedAt: 0,
          deviceId: 'd',
        );

    test('만든 지 180일이 지난 변경 내역은 정리가 지우고 그보다 새것은 둔다', () async {
      await save([note('old', 181), note('edge', keepDays), note('kept', keepDays, extra: 1), note('new', 3), sampleRide('r')]);
      final report = await store.tidy();
      expect((report.notes, report.emptied, report.dropped), (2, 0, 0));
      expect([for (final row in await _rows(db, 'change_report')) row['id']], ['kept', 'new']);
      expect((await store.snapshot()).changeNotes.map((n) => n.id), ['kept', 'new']);
      // 다시 돌려도 같다
      expect((await store.tidy()).notes, 0);
      clock += 1;
      expect((await store.tidy()).notes, 1);
    });

    test('지운 변경 내역은 옛 백업을 병합해도 되살아나지 않는다', () async {
      await save([note('old', 100), note('new', 3)]);
      final backup = await store.snapshot();
      clock += 90 * _day;
      expect((await store.tidy()).notes, 1);
      expect(await store.merge(backup), 0);
      expect([for (final row in await _rows(db, 'change_report')) row['id']], ['new']);
      expect(mergeChangesNothing(incoming: backup.all, localStamps: (await store.snapshot()).stamps, now: clock), isTrue);

      // 새 기기도 받지 않는다. 그보다 새 내역은 받는다
      final other = RecordStore(open('other'), interpreter: StubInterpreter(), now: () => clock);
      expect(await other.merge(backup), 1);
      expect((await other.snapshot()).changeNotes.single.id, 'new');
    });
  });
}
