import 'dart:convert';
import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  late UserDb db;
  late StubInterpreter interpreter;
  late RecordStore store;
  var clock = 1000;

  setUp(() {
    final dir = Directory.systemTemp.createTempSync('record');
    addTearDown(() => dir.deleteSync(recursive: true));
    db = UserDb(openDirect(File('${dir.path}/user.sqlite')));
    addTearDown(db.close);
    interpreter = StubInterpreter();
    clock = 1000;
    store = RecordStore(db, interpreter: interpreter, now: () => clock);
  });

  Future<int> cacheRows() async {
    final caches = await db.select(db.rideCacheTable).get();
    return caches.length;
  }

  Change insert(UserRecord row) => Change(before: const [], after: [row]);

  group('apply', () {
    test('원본과 캐시를 함께 쓴다', () async {
      await store.apply(insert(sampleRide('r', legs: 2)));
      final ride = await store.ride(const RideId('r'));
      expect(ride!.legs, hasLength(2));
      expect(ride.trainName, 'はやぶさ3号');
      expect(ride.transferNodes, [const NodeId('n_b')]);
      final cache = await db.select(db.rideCacheTable).getSingle();
      expect(cache.km10, 2);
      expect(cache.resolveStatus, 'ok');
      expect(await db.select(db.rideEdgeTable).get(), hasLength(2));
    });

    test('백업되지 않은 기록 가운데 가장 먼저 바뀐 시각: 백업 전의 것과 나중에 바뀐 것은 보지 않는다', () async {
      final queries = RecordQueries(db);
      expect(await queries.watchFirstChangeAfter(null).first, isNull);
      for (final (id, at) in const [('a', 1000), ('b', 5000), ('c', 9000)]) {
        clock = at;
        await store.apply(insert(sampleRide(id)));
      }
      expect(await queries.watchFirstChangeAfter(null).first, 1000);
      expect(await queries.watchFirstChangeAfter(1000).first, 5000);
      expect(await queries.watchFirstChangeAfter(9000).first, isNull);
      // 지운 것도 바뀐 기록이다
      clock = 12000;
      final kept = (await store.ride(const RideId('a')))!;
      await store.apply(Change(before: [kept], after: [kept.withDeletedAt(clock)]));
      expect(await queries.watchFirstChangeAfter(9000).first, 12000);
    });

    test('구간을 줄이면 옛 구간과 캐시가 남지 않는다', () async {
      await store.apply(insert(sampleRide('r', legs: 3)));
      await store.apply(insert(sampleRide('r', legs: 1)));
      expect((await store.ride(const RideId('r')))!.legs, hasLength(1));
      expect(await db.select(db.rideEdgeTable).get(), hasLength(1));
    });

    test('삭제는 표시만 남기고 캐시를 지운다', () async {
      final saved = await store.apply(insert(sampleRide('r')));
      clock = 2000;
      await store.apply(
        Change(before: saved.after, after: [saved.after.single.withDeletedAt(clock)]),
      );
      expect((await store.ride(const RideId('r')))!.isDeleted, isTrue);
      expect(await cacheRows(), 0);
      expect(await db.select(db.rideEdgeTable).get(), isEmpty);
    });

    test('계산 못 하는 기록은 그 기록만 error이고 원본은 남는다', () async {
      await store.apply(
        Change(
          before: const [],
          after: [sampleRide('good'), sampleRide('bad', note: '깨짐')],
        ),
      );
      final caches = await db.select(db.rideCacheTable).get();
      final status = {for (final c in caches) c.rideId: c.resolveStatus};
      expect(status, {'good': 'ok', 'bad': 'error'});
      expect(await store.ride(const RideId('bad')), isNotNull);
    });

    test('계산 못 하는 방문은 날짜와 묶음 없이 남는다', () async {
      await store.apply(insert(sampleVisit('v', note: '깨짐')));
      expect(await store.visit(const VisitId('v')), isNotNull);
      final cache = await db.select(db.visitCacheTable).getSingle();
      expect(cache.groupId, isNull);
    });

    test('중간에 실패하면 원본도 캐시도 남지 않는다', () async {
      final change = Change(
        before: const [],
        after: [sampleRide('r'), sampleRide('s', note: StubInterpreter.unwritable)],
      );
      await expectLater(store.apply(change), throwsA(anything));
      expect(await store.ride(const RideId('r')), isNull);
      expect(await store.ride(const RideId('s')), isNull);
      expect(await cacheRows(), 0);
    });
  });

  test('삭제한 기록은 넣은 차례로, 구간은 차례 번호 순으로 한 번에 읽는다', () async {
    await store.apply(
      Change(
        before: const [],
        after: [
          sampleRide('z', legs: 3, deletedAt: 5),
          sampleRide('live', legs: 2),
          sampleRide('a', legs: 0, deletedAt: 9),
          sampleRide('m', legs: 1, deletedAt: 1),
        ],
      ),
    );
    final deleted = await store.deletedRides();
    expect([for (final ride in deleted) ride.id], ['z', 'a', 'm']);
    expect([for (final ride in deleted) ride.legs.map((leg) => leg.seq).toList()], [[0, 1, 2], <int>[], [0]]);
    await store.apply(Change(before: const [], after: [sampleVisit('v2').withDeletedAt(3), sampleVisit('v1').withDeletedAt(8)]));
    expect([for (final visit in await store.deletedVisits()) visit.id], ['v2', 'v1']);
  });

  group('updated_at', () {
    test('시계가 되돌아가도 그 행에서는 앞으로만 간다', () async {
      await store.apply(insert(sampleRide('r')));
      clock = 500;
      final second = await store.apply(insert(sampleRide('r')));
      expect(second.after.single.updatedAt, 1001);
    });

    test('삭제도 시각을 올린다', () async {
      final saved = await store.apply(insert(sampleRide('r')));
      final deleted = await store.apply(
        Change(before: saved.after, after: [saved.after.single.withDeletedAt(clock)]),
      );
      expect(deleted.after.single.updatedAt, greaterThan(saved.after.single.updatedAt));
    });
  });

  group('되돌리기', () {
    test('새 변경으로 저장되어 그 사이 나간 백업을 이긴다', () async {
      final first = await store.apply(insert(sampleRide('r', note: '전')));
      final edit = await store.apply(
        Change(before: first.after, after: [sampleRide('r', note: '후')]),
      );
      final undone = await store.apply(edit.undo(now: clock));
      final ride = await store.ride(const RideId('r'));
      expect(ride!.note, '전');
      expect(undone.after.single.updatedAt, greaterThan(edit.after.single.updatedAt));
    });

    test('구간을 고친 기록은 같은 ID에서 구간·캐시가 바뀌고 여정이 남으며, 되돌리면 원래 구간이 돌아온다', () async {
      await store.apply(insert(const Trip(tripId: TripId('t'), title: '여정', createdAt: 1, updatedAt: 0, deviceId: 'd')));
      final first = await store.apply(insert(sampleRide('r').inTrip(const TripId('t'))));
      expect((await store.ride(const RideId('r')))!.tripId, const TripId('t'));
      final before = first.after.single as Ride;
      final edited = before.edited(
        dateInput: '2020-01-01',
        times: null,
        trainName: before.trainName,
        carNo: null,
        note: null,
        fromAlighted: false,
        toAlighted: true,
        legs: const [
          RideLeg(seq: 0, lineId: LineId('l_b'), routeId: RouteId('r_b'), fromNode: NodeId('n_c'), toNode: NodeId('n_d'), lineLabel: 'B線', fromLabel: 'C', toLabel: 'D'),
          RideLeg(seq: 1, lineId: LineId('l_b'), routeId: RouteId('r_b'), fromNode: NodeId('n_d'), toNode: NodeId('n_e'), lineLabel: 'B線', fromLabel: 'D', toLabel: 'E'),
        ],
      );
      clock = 2000;
      final edit = await store.apply(Change(before: [before], after: [edited]));
      final saved = (await store.ride(const RideId('r')))!;
      expect(saved.legs.map((leg) => leg.routeId), [const RouteId('r_b'), const RouteId('r_b')]);
      expect(saved.tripId, const TripId('t'));
      expect(saved.fromAlighted, isFalse);
      expect((await db.select(db.rideCacheTable).getSingle()).km10, 2);
      expect(await db.select(db.rideEdgeTable).get(), hasLength(2));
      expect((await store.allRides()).where((ride) => !ride.isDeleted), hasLength(1));
      clock = 3000;
      await store.apply(edit.undo(now: clock));
      final back = (await store.ride(const RideId('r')))!;
      expect(back.legs.single.routeId, const RouteId('r_a'));
      expect(back.tripId, const TripId('t'));
      expect(back.fromAlighted, isTrue);
      expect((await db.select(db.rideCacheTable).getSingle()).km10, 1);
      expect(await db.select(db.rideEdgeTable).get(), hasLength(1));
    });

    test('새 행은 삭제 표시가 되고 지워지지 않는다', () async {
      final saved = await store.apply(insert(sampleRide('r')));
      await store.apply(saved.undo(now: clock));
      expect((await store.ride(const RideId('r')))!.isDeleted, isTrue);
      expect(await cacheRows(), 0);
    });
  });

  test('변경 내역이 백업을 왕복한다', () async {
    await store.merge(
      const BackupContents(
        trips: [],
        rides: [],
        visits: [],
        changeNotes: [
          ChangeNote(noteId: 'n', edition: 'e', body: '[]', createdAt: 5, updatedAt: 5, deviceId: ''),
        ],
      ),
    );
    final snapshot = await store.snapshot();
    expect(snapshot.changeNotes.single.noteId, 'n');
    expect(snapshot.rowCount, 1);
  });

  test('옛 파일의 설정은 지금 고른 값을 덮지 않는다', () async {
    await db.customStatement("INSERT INTO setting (key, value) VALUES ('theme', 'light')");
    await store.merge(const BackupContents(trips: [], rides: [], visits: [], settings: {'theme': 'dark'}));
    final rows = await db.select(db.settingTable).get();
    expect(rows.singleWhere((row) => row.key == 'theme').value, 'light');
  });

  group('지도 스타일은 백업에 들어간다', () {
    Future<String?> mapStyle() async =>
        (await db.select(db.settingTable).get()).where((row) => row.key == 'map_style').map((row) => row.value).firstOrNull;
    Future<void> choose(String value) => db.customStatement("INSERT INTO setting (key, value) VALUES ('map_style', '$value')");

    test('파일로 내보냈다가 빈 기기에 복원하면 고른 값이 돌아온다', () async {
      await choose('terrain');
      final contents = await store.snapshot();
      expect(contents.settings['map_style'], 'terrain');
      final text = BackupFile(
        header: BackupHeader(userVersion: userSchemaVersion, edition: '2026-11-02', appBuild: 1, exportedAt: clock),
        contents: contents,
      ).encode();
      await db.customStatement('DELETE FROM setting');
      await store.merge(BackupFile.decode(text).contents);
      expect(await mapStyle(), 'terrain');
    });

    test('지도 스타일이 없는 옛 파일은 지금 값을 건드리지 않는다', () async {
      const old = BackupContents(trips: [], rides: [], visits: [], settings: {'theme': 'dark'});
      await store.merge(old);
      expect(await mapStyle(), isNull);
      await choose('standard');
      await store.merge(old);
      expect(await mapStyle(), 'standard');
    });

    test('이미 고른 스타일은 파일의 값이 덮지 않는다', () async {
      await choose('standard');
      await store.merge(const BackupContents(trips: [], rides: [], visits: [], settings: {'map_style': 'terrain'}));
      expect(await mapStyle(), 'standard');
    });
  });

  test('얻은 배지는 백업에 들어가고 병합하면 두 쪽을 합친다', () async {
    await db.customStatement("""INSERT INTO setting (key, value) VALUES ('badges.earned', '["line:a","line:b"]')""");
    expect((await store.snapshot()).settings[badgeSetting], '["line:a","line:b"]');
    await store.merge(const BackupContents(trips: [], rides: [], visits: [], settings: {badgeSetting: '["line:c","line:a"]'}));
    final rows = await db.select(db.settingTable).get();
    expect(rows.singleWhere((row) => row.key == badgeSetting).value, '["line:a","line:b","line:c"]');
    // 읽을 수 없는 값은 지금 것을 건드리지 않는다
    await store.merge(const BackupContents(trips: [], rides: [], visits: [], settings: {badgeSetting: 'x'}));
    expect((await db.select(db.settingTable).get()).singleWhere((row) => row.key == badgeSetting).value, '["line:a","line:b","line:c"]');
  });

  test('설정을 고쳐 쓰는 사이에 끼어든 병합의 배지를 잃지 않는다', () async {
    final settings = SettingStore(db);
    await settings.write(badgeSetting, '["line:a"]');
    Future<void> gain(String badge) => settings.update(badgeSetting, (now) => jsonEncode([...jsonDecode(now!) as List<Object?>, badge]));
    await Future.wait([
      gain('line:b'),
      store.merge(const BackupContents(trips: [], rides: [], visits: [], settings: {badgeSetting: '["line:c"]'})),
      gain('line:d'),
    ]);
    expect(jsonDecode((await settings.read(badgeSetting))!), unorderedEquals(['line:a', 'line:b', 'line:c', 'line:d']));
  });

  test('같은 판과 빌드로 다시 만들어도 앞의 변경 내역을 덮지 않는다', () async {
    await store.apply(Change(before: const [], after: [sampleRide('a')]));
    expect(await CacheRebuild(db, store).runIfStale(edition: 'e1', appBuild: 1), isTrue);
    for (final km10 in [20, 30]) {
      // 판을 되돌렸다가 다시 올린 것처럼, 같은 판인데 캐시가 낡았고 값이 다르다
      await db.customStatement("UPDATE cache_state SET edition = 'e0'");
      await db.customStatement('UPDATE ride_cache SET km10 = $km10');
      expect(await CacheRebuild(db, store).runIfStale(edition: 'e1', appBuild: 1), isTrue);
    }
    final notes = (await store.snapshot()).changeNotes;
    expect([for (final note in notes) decodeRideChanges(note.body).single.before], unorderedEquals([20, 30]));
    expect({for (final note in notes) note.id}, hasLength(2));
  });

  test('빈 기기에 복원하면 배지가 돌아온다', () async {
    await store.merge(const BackupContents(trips: [], rides: [], visits: [], settings: {badgeSetting: '["line:a"]'}));
    expect((await db.select(db.settingTable).get()).singleWhere((row) => row.key == badgeSetting).value, '["line:a"]');
  });

  test('확인 필요 합계는 살아 있는 ok 아닌 기록의 건수와 남은 거리다', () async {
    final pending = RecordStore(db, interpreter: _Pending(), now: () => clock);
    final queries = RecordQueries(db);
    expect(await queries.watchReview(today: '2100-01-01').first, (rides: 0, meters: 0));
    final saved = await pending.apply(
      Change(
        before: const [],
        after: [
          sampleRide('ok'),
          sampleRide('a', note: '1200'),
          sampleRide('b', note: '300'),
          sampleRide('gone', note: '5000'),
        ],
      ),
    );
    expect(await queries.watchReview(today: '2100-01-01').first, (rides: 3, meters: 6500));
    // 지운 기록은 빠지고, 답해서 ok가 된 기록도 빠진다
    final gone = saved.after.firstWhere((row) => row.id == 'gone');
    await pending.apply(Change(before: [gone], after: [gone.withDeletedAt(clock), sampleRide('b')]));
    expect(await queries.watchReview(today: '2100-01-01').first, (rides: 1, meters: 1200));
    // 재해석도 같은 값을 다시 싣는다
    expect(await CacheRebuild(db, pending).runIfStale(edition: 'e2', appBuild: 2), isTrue);
    expect(await queries.watchReview(today: '2100-01-01').first, (rides: 1, meters: 1200));
  });

  test('기록 목록은 탄 역의 노선과 내린 역의 노선을 따로 준다', () async {
    RideLeg leg(int seq, String line, String from, String to) => RideLeg(
          seq: seq,
          lineId: LineId(line),
          routeId: RouteId('r_$line'),
          fromNode: NodeId(from),
          toNode: NodeId(to),
          lineLabel: line,
          fromLabel: from,
          toLabel: to,
        );
    Ride two(String id, {String? note}) => Ride(
          rideId: RideId(id),
          legs: [leg(0, 'l_a', 'n_a', 'n_b'), leg(1, 'l_b', 'n_b', 'n_c')],
          datasetVersion: 'e',
          createdAt: 1,
          updatedAt: 0,
          deviceId: 'd',
          note: note,
        );
    // 해석이 구간별 노선을 캐시에 싣는 기록과, 해석하지 못해 캐시에 구간이 없는 기록
    await store.apply(Change(before: const [], after: [two('ok'), two('broken', note: '깨짐'), sampleRide('one')]));
    final rides = {for (final ride in await RecordQueries(db).watchRides().first) ride.rideId.value: ride};
    expect((rides['ok']!.lineId, rides['ok']!.toLineId, rides['ok']!.toNode), ('l_a', 'l_b', 'n_c'));
    expect((rides['broken']!.lineId, rides['broken']!.toLineId), ('l_a', 'l_b'), reason: '캐시가 없으면 저장된 구간의 노선이다');
    expect((rides['one']!.lineId, rides['one']!.toLineId), ('l_a', 'l_a'));
    expect(rides['ok']!.named(line: '새 이름').toLineId, 'l_b');
  });

  group('탄 해', () {
    Future<void> range(String? lo, String? hi, {String? date}) async {
      await db.customStatement(
        'UPDATE ride_cache SET effective_lo = ?, effective_hi = ?, date = ?',
        [lo, hi, date ?? lo],
      );
      // 칸의 범위는 기록의 것을 물려받는다
      await db.customStatement('UPDATE ride_edge SET effective_lo = ?, effective_hi = ?', [lo, hi]);
      db.markTablesUpdated([db.rideCacheTable, db.rideEdgeTable]);
    }

    test('연대만 아는 기록이 처음 탄 해와 마지막 해를 막지 않는다', () async {
      final queries = RecordQueries(db);
      await store.apply(insert(sampleRide('연대')));
      await range('1980-01-01', '1989-12-31', date: '198X-XX-XX');
      expect(await queries.watchRiddenEdgeYears(today: '2100-01-01').first, isEmpty);
      expect(await queries.lastRideYears(carryover: true, today: '2100-01-01'), isEmpty);
      await range('2015-01-01', '2015-12-31', date: '2015-XX-XX');
      expect((await queries.watchRiddenEdgeYears(today: '2100-01-01').first).values, [2015]);
      expect((await queries.lastRideYears(carryover: true, today: '2100-01-01')).values, [2015]);
    });

    test('유효 범위가 한 해로 좁혀진 연대 기록은 그 해로 센다', () async {
      final queries = RecordQueries(db);
      await store.apply(insert(sampleRide('연대')));
      // 1980년 6월에 폐지된 구간을 「1980년대」에 탔다
      await range('1980-01-01', '1980-05-31', date: '198X-XX-XX');
      expect((await queries.watchRiddenEdgeYears(today: '2100-01-01').first).values, [1980]);
      expect((await queries.lastRideYears(carryover: false, today: '2100-01-01')).values, [1980]);
    });

    test('날짜 모름과 해석하지 못한 기록은 들지 않는다', () async {
      final queries = RecordQueries(db);
      await store.apply(insert(sampleRide('모름')));
      // 날짜 모름: 상한(등록일)만 있다
      await range(null, '2026-12-04');
      expect(await queries.watchRiddenEdgeYears(today: '2100-01-01').first, isEmpty);
      await range(null, null);
      expect(await queries.lastRideYears(carryover: true, today: '2100-01-01'), isEmpty);
    });

    test('원문 날짜의 꼴이 무엇이든 죽지 않는다', () async {
      final queries = RecordQueries(db);
      await store.apply(insert(sampleRide('범위')));
      await range('2015-03-01', '2015-04-30', date: '[2015-03-01..2015-04-30]');
      expect((await queries.watchRiddenEdgeYears(today: '2100-01-01').first).values, [2015]);
      expect((await queries.lastRideYears(carryover: true, today: '2100-01-01')).values, [2015]);
      await range('2015-03-01', '2016-04-30', date: '[2015-03-01..2016-04-30]');
      expect(await queries.watchRiddenEdgeYears(today: '2100-01-01').first, isEmpty);
    });

    test('여러 기록 가운데 처음 해와 마지막 해를 고른다', () async {
      final queries = RecordQueries(db);
      await store.apply(Change(before: const [], after: [sampleRide('a'), sampleRide('b'), sampleRide('c')]));
      for (final (id, lo, hi) in [
        ('a', '2009-12-31', '2009-12-31'),
        ('b', '2021-07-01', '2021-07-31'),
        ('c', '199X', null),
      ]) {
        await db.customStatement('UPDATE ride_edge SET effective_lo = ?, effective_hi = ? WHERE ride_id = ?', [lo, hi, id]);
      }
      db.markTablesUpdated([db.rideEdgeTable]);
      expect((await queries.watchRiddenEdgeYears(today: '2100-01-01').first).values.toSet(), {2009});
      expect((await queries.lastRideYears(carryover: true, today: '2100-01-01')).values.toSet(), {2021});
    });
  });
}

/// 메모가 숫자면 그만큼(m)이 남은 확인 필요 기록이다.
final class _Pending implements RecordInterpreter {
  @override
  RideDerived ride(Ride ride) {
    final left = int.tryParse(ride.note ?? '');
    return left == null
        ? const RideDerived(status: ResolveStatus.ok, km10: 1)
        : RideDerived(status: ResolveStatus.needsInput, pendingMeters: left);
  }

  @override
  VisitDerived visit(Visit visit) => const VisitDerived();
}
