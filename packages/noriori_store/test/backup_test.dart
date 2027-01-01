import 'dart:io';
import 'dart:typed_data';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'support.dart';

// tools/model_check.py의 백업 시나리오를 실제 SQLite와 파일로 돌린다.

/// 앱을 지우면 사라지는 쪽. 백업 폴더는 이 밖에 있다.
final class Device {
  Device(this.root, this.clock) {
    db = UserDb(openDirect(File('${root.path}/user.sqlite')));
    store = RecordStore(db, interpreter: StubInterpreter(), now: () => clock.value);
  }

  final Directory root;
  final Clock clock;
  late final UserDb db;
  late final RecordStore store;

  Future<void> save(UserRecord row) =>
      store.apply(Change(before: const [], after: [row]));
}

final class Clock {
  int value = 1000;
}

/// 구름 자리표시자, 쓰기 실패, 잘린 쓰기를 흉내 낸다.
final class FlakyFolder implements BackupFolder {
  FlakyFolder(this.inner);

  final LocalBackupFolder inner;
  final Set<String> placeholders = {};
  bool truncateWrites = false;
  bool failWrites = false;

  @override
  Future<List<String>> names() => inner.names();

  @override
  Future<String?> read(String name) async =>
      placeholders.contains(name) ? null : inner.read(name);

  @override
  Future<void> write(String name, String text) {
    if (failWrites) throw const FileSystemException('공간 부족');
    return inner.write(name, truncateWrites ? text.substring(0, text.length ~/ 2) : text);
  }

  @override
  Future<void> writeBytes(String name, Uint8List bytes) => inner.writeBytes(name, bytes);

  @override
  Future<void> delete(String name) => inner.delete(name);
}

void main() {
  late Directory scratch;
  late FlakyFolder folder;
  late Clock clock;
  late Device device;

  setUp(() {
    scratch = Directory.systemTemp.createTempSync('backup');
    addTearDown(() => scratch.deleteSync(recursive: true));
    folder = FlakyFolder(LocalBackupFolder(Directory('${scratch.path}/folder')));
    clock = Clock();
    device = freshDevice(scratch, clock, 'a');
    addTearDown(device.db.close);
  });

  Future<BackupReport> backup(Device on) {
    clock.value += 10;
    return AutoBackup(
      folder: folder,
      records: on.store,
      edition: '2026-11-02',
      appBuild: 1,
      now: () => clock.value,
    ).run();
  }

  /// 바뀐 것이 있어야 쓴다. 방문 한 행을 고치고 백업한다.
  Future<BackupReport> edited(Device on, int i) async {
    await on.save(sampleVisit('tick', note: '$i'));
    return backup(on);
  }

  Future<int> filesHolding(String id) async {
    var count = 0;
    for (final name in await folder.inner.names()) {
      final text = await folder.inner.read(name);
      if (BackupFile.decode(text!).contents.all.any((row) => row.id == id)) count++;
    }
    return count;
  }

  /// 앱을 지우고 다시 깐다. 백업 폴더만 남는다.
  Device reinstall(String name) {
    final next = freshDevice(scratch, clock, name);
    addTearDown(next.db.close);
    return next;
  }

  group('회전', () {
    test('읽을 수 있는 파일 3개를 유지한다', () async {
      await device.save(sampleRide('r'));
      for (var i = 0; i < 6; i++) {
        final report = await edited(device, i);
        expect(report.written, isTrue);
      }
      expect(await folder.names(), hasLength(3));
    });

    test('재설치 뒤 복원을 미뤄도 옛 기록이 든 파일이 지워지지 않는다', () async {
      for (var i = 0; i < 40; i++) {
        await device.save(sampleRide('old$i'));
      }
      for (var i = 0; i < 3; i++) {
        await edited(device, i);
      }
      final next = reinstall('b');
      await next.save(sampleRide('new'));
      for (var i = 0; i < 5; i++) {
        final report = await edited(next, i);
        expect(report.needsMerge, hasLength(3));
      }
      expect(await filesHolding('old7'), 3);

      // 복원을 마치면 옛 파일은 무변경이 되어 다시 회전한다.
      // 옛 기록이 든 파일을 고른다. 폴더 목록의 첫 파일이 그 파일이라고 가정하지 않는다 (Linux CI에서 새 기기 파일이 먼저 나옴, 2026-11-20)
      BackupFile? old;
      for (final name in await folder.inner.names()) {
        final file = BackupFile.decode((await folder.read(name))!);
        if (file.contents.all.any((row) => row.id == 'old7')) old = file;
      }
      await next.store.merge(old!.contents);
      expect(await next.store.allRides(), hasLength(41));
      final report = await backup(next);
      expect(report.needsMerge, isEmpty);
      expect(report.deleted, isNotEmpty);
    });

    test('OS 복원으로 DB가 되돌아가도 새 값이 든 파일이 지워지지 않는다', () async {
      await device.save(sampleRide('r', note: '옛값'));
      await device.db.customStatement('PRAGMA wal_checkpoint(TRUNCATE)');
      final snapshot = File('${device.root.path}/user.sqlite').readAsBytesSync();
      clock.value += 100;
      await device.save(sampleRide('r', note: '새값'));
      for (var i = 0; i < 3; i++) {
        await edited(device, i);
      }
      await device.db.close();
      final restored = Directory('${scratch.path}/restored')..createSync();
      File('${restored.path}/user.sqlite').writeAsBytesSync(snapshot);
      final next = Device(restored, clock);
      addTearDown(next.db.close);
      expect((await next.store.ride(const RideId('r')))!.note, '옛값');
      for (var i = 0; i < 4; i++) {
        final report = await edited(next, i);
        expect(report.needsMerge, isNotEmpty);
      }
      final holders = [
        for (final name in await folder.inner.names())
          if (BackupFile.decode((await folder.read(name))!).contents.rides.single.note == '새값')
            name,
      ];
      expect(holders, hasLength(3));
    });

    test('읽지 못한 파일은 지우지 않고 알린다', () async {
      await device.save(sampleRide('r'));
      for (var i = 0; i < 3; i++) {
        await edited(device, i);
      }
      folder.placeholders.addAll(await folder.names());
      for (var i = 0; i < 3; i++) {
        final report = await edited(device, i + 10);
        expect(report.unreadable, hasLength(3));
      }
      expect(await folder.names(), hasLength(6));
      expect(folder.placeholders.every((n) => File('${folder.inner.directory.path}/$n').existsSync()), isTrue);
    });

    test('앱보다 새 스키마 파일은 읽지 못한 파일이다', () async {
      await device.save(sampleRide('r'));
      final newer = BackupFile(
        header: const BackupHeader(userVersion: 99, edition: 'e', appBuild: 1, exportedAt: 1),
        contents: await device.store.snapshot(),
      );
      await folder.write('noriori-1.json', newer.encode());
      for (var i = 0; i < 5; i++) {
        expect((await backup(device)).unreadable, ['noriori-1.json']);
      }
      expect(await folder.names(), contains('noriori-1.json'));
    });

    test('다른 앱의 JSON은 지우지 않고 안내도 하지 않는다', () async {
      await device.save(sampleRide('r'));
      await folder.write('photos.json', '{"mine":true}');
      await folder.write('list.json', '[1,2]');
      for (var i = 0; i < 5; i++) {
        final report = await edited(device, i);
        expect(report.unreadable, isEmpty);
      }
      expect(await folder.names(), containsAll(['photos.json', 'list.json']));
    });

    test('다른 앱의 JSON은 복원 목록에도 없다', () async {
      await device.save(sampleRide('r'));
      await backup(device);
      await folder.write('photos.json', '{"mine":true}');
      final found = await BackupRestore(folder: folder, records: device.store).candidates();
      expect(found.map((c) => c.name), isNot(contains('photos.json')));
      expect(found, hasLength(1));
    });

    test('앱보다 새 형식의 파일은 읽지 못한 파일이고 복원하지 않는다', () async {
      await device.save(sampleRide('r'));
      final newer = BackupFile(
        header: const BackupHeader(
          userVersion: userSchemaVersion,
          edition: 'e',
          appBuild: 1,
          exportedAt: 1,
          format: BackupHeader.currentFormat + 1,
        ),
        contents: await device.store.snapshot(),
      );
      await folder.write('noriori-1.json', newer.encode());
      expect((await backup(device)).unreadable, ['noriori-1.json']);
      final restore = BackupRestore(folder: folder, records: device.store);
      final found = await restore.candidates();
      expect(found.firstWhere((c) => c.name == 'noriori-1.json').state, CandidateState.tooNew);
      expect(await restore.merge('noriori-1.json'), isA<RestoreRefused>());
    });
  });

  group('변경이 있을 때만 쓴다', () {
    test('같은 내용이 폴더에 있으면 쓰지 않고 실패도 아니다', () async {
      await device.save(sampleRide('r'));
      expect((await backup(device)).written, isTrue);
      final report = await backup(device);
      expect(report.written, isFalse);
      expect(report.upToDate, isTrue);
      expect(await folder.names(), hasLength(1));
    });

    test('파일을 사용자가 지웠으면 다시 쓴다', () async {
      await device.save(sampleRide('r'));
      await backup(device);
      await folder.delete((await folder.names()).single);
      expect((await backup(device)).written, isTrue);
    });

    test('빈 DB는 쓰지 않고 옛 파일을 알린다', () async {
      await device.save(sampleRide('r'));
      await backup(device);
      final next = reinstall('b');
      final report = await backup(next);
      expect(report.written, isFalse);
      expect(report.needsMerge, hasLength(1));
      expect(await folder.names(), hasLength(1));
    });
  });

  group('복원', () {
    // 백업은 지금 스키마 버전으로 쓰인다. 옛 파일 시험은 그보다 한 버전 앞선 앱을 흉내 낸다
    BackupRestore restoreOn(Device on, {int version = userSchemaVersion, Map<int, BackupStep> steps = const {}}) =>
        BackupRestore(folder: folder, records: on.store, appUserVersion: version, steps: steps);

    test('새 파일이 먼저 나오고 읽지 못한 파일과 앱보다 새 파일을 구분한다', () async {
      await device.save(sampleRide('r'));
      await backup(device);
      await edited(device, 1);
      final newer = (await device.store.snapshot());
      await folder.write(
        'noriori-9.json',
        BackupFile(
          header: const BackupHeader(userVersion: 99, edition: 'e', appBuild: 1, exportedAt: 9),
          contents: newer,
        ).encode(),
      );
      await folder.write('noriori-8.json', '{"kind":"noriori-backup","trun');
      await folder.write('photos.json', '{"mine":true}');
      final list = await restoreOn(device).candidates();
      final ready = list.where((c) => c.state == CandidateState.ready).toList();
      expect(ready, hasLength(2));
      expect(ready.first.exportedAt, greaterThan(ready.last.exportedAt!));
      expect(ready.first.rideCount, 1);
      expect(list.where((c) => c.state == CandidateState.tooNew).single.name, 'noriori-9.json');
      expect(list.where((c) => c.state == CandidateState.unreadable).single.name, 'noriori-8.json');
      expect(list.map((c) => c.name), isNot(contains('photos.json')));
    });

    test('재설치 뒤 병합하면 행과 캐시가 돌아오고 다시 해도 같다', () async {
      await device.save(sampleRide('r'));
      await device.save(sampleVisit('v'));
      await backup(device);
      final name = (await folder.names()).single;
      final next = reinstall('b');
      final restore = restoreOn(next);
      expect(await restore.merge(name), isA<RestoreMerged>());
      expect(await next.store.allRides(), hasLength(1));
      expect(await next.store.allVisits(), hasLength(1));
      expect(await next.db.select(next.db.rideCacheTable).get(), hasLength(1));
      final again = await restore.merge(name);
      expect((again as RestoreMerged).taken, 0);
    });

    test('앱보다 새 파일은 거부하고 아무것도 바꾸지 않는다', () async {
      await device.save(sampleRide('r'));
      await folder.write(
        'noriori-9.json',
        BackupFile(
          header: const BackupHeader(userVersion: 99, edition: 'e', appBuild: 1, exportedAt: 9),
          contents: await device.store.snapshot(),
        ).encode(),
      );
      final next = reinstall('b');
      final result = await restoreOn(next).merge('noriori-9.json');
      expect((result as RestoreRefused).state, CandidateState.tooNew);
      expect(await next.store.allRides(), isEmpty);
    });

    test('옛 스키마 파일은 단계를 거쳐 올린 뒤 병합한다', () async {
      await device.save(sampleRide('r', note: '옛'));
      await backup(device);
      final name = (await folder.names()).single;
      final next = reinstall('b');
      Map<String, Object?> rename(Map<String, Object?> tables) => {
            ...tables,
            'ride': [
              for (final row in tables['ride']! as List<Object?>)
                {...row! as Map<String, Object?>, 'note': '올림'},
            ],
          };
      final result = await restoreOn(next, version: userSchemaVersion + 1, steps: {userSchemaVersion: rename}).merge(name);
      expect(result, isA<RestoreMerged>());
      expect((await next.store.ride(const RideId('r')))!.note, '올림');
    });

    test('올리는 단계가 없으면 읽지 못한 파일이다', () async {
      await device.save(sampleRide('r'));
      await backup(device);
      final name = (await folder.names()).single;
      final next = reinstall('b');
      final result = await restoreOn(next, version: userSchemaVersion + 1).merge(name);
      expect((result as RestoreRefused).state, CandidateState.unreadable);
      expect(await next.store.allRides(), isEmpty);
    });
  });

  group('쓰기 실패', () {
    test('잘린 파일은 남기지 않고 성공으로 치지 않는다', () async {
      await device.save(sampleRide('r'));
      await backup(device);
      folder.truncateWrites = true;
      final report = await edited(device, 1);
      expect(report.written, isFalse);
      expect(report.upToDate, isFalse);
      expect(await folder.names(), hasLength(1));
    });

    test('다시 읽어 풀리지 않는 파일은 글자가 같아도 성공으로 치지 않고 남기지 않는다', () async {
      // 상한을 넘은 시각은 쓸 수는 있어도 읽을 때 거부된다
      await device.save(const Visit(
        visitId: VisitId('v'),
        nodeId: NodeId('n_a'),
        nodeLabel: 'A',
        nodeExplicit: false,
        createdAt: maxRecordStamp + 1,
        updatedAt: 1,
        deviceId: 'd',
      ));
      final report = await backup(device);
      expect((report.written, report.upToDate), (false, false));
      expect(await folder.names(), isEmpty);
    });

    test('도장이 터무니없이 앞선 행은 로컬에 없을 때만 도장을 지금으로 당겨 합치고, 그 행이 든 기기도 백업이 이어진다', () async {
      clock.value = DateTime.utc(2027).millisecondsSinceEpoch;
      const far = Visit(visitId: VisitId('far'), nodeId: NodeId('n_a'), nodeLabel: 'A', nodeExplicit: false, createdAt: 1, updatedAt: maxRecordStamp, deviceId: 'd');
      expect(await device.store.merge(BackupContents(trips: const [], rides: const [], visits: [far, sampleVisit('near')])), 2);
      expect({for (final visit in await device.store.allVisits()) visit.id: visit.updatedAt}, {'far': clock.value, 'near': sampleVisit('near').updatedAt});
      // 이제 로컬에 있는 행이다. 같은 파일을 다시 합쳐도 덮지 않는다
      clock.value += 10;
      expect(await device.store.merge(const BackupContents(trips: [], rides: [], visits: [far])), 0);
      // 전에 받아 둔 기기라도 고친 행의 도장이 상한을 넘지 않아 백업이 읽힌다
      await device.db.customStatement('UPDATE visit SET updated_at = $maxRecordStamp');
      await device.save(sampleVisit('near', note: '고침'));
      expect((await backup(device)).written, isTrue);
      expect(await filesHolding('near'), 1);
    });

    test('도장이 터무니없이 앞선 기록만 든 백업은 회전이 지우지 않고 병합을 묻는다. 합친 뒤에는 지운다', () async {
      clock.value = DateTime.utc(2027).millisecondsSinceEpoch;
      const far = Visit(visitId: VisitId('far'), nodeId: NodeId('n_a'), nodeLabel: 'A', nodeExplicit: false, createdAt: 1, updatedAt: maxRecordStamp, deviceId: 'd');
      const name = 'noriori-1.json';
      await folder.write(
        name,
        const BackupFile(
          header: BackupHeader(userVersion: userSchemaVersion, edition: '2026-11-02', appBuild: 1, exportedAt: 1),
          contents: BackupContents(trips: [], rides: [], visits: [far]),
        ).encode(),
      );
      late BackupReport report;
      for (var i = 0; i < 5; i++) {
        report = await edited(device, i);
      }
      expect(report.needsMerge, [name]);
      expect(await filesHolding('far'), 1);
      expect(await BackupRestore(folder: folder, records: device.store).merge(name), isA<RestoreMerged>());
      expect([for (final visit in await device.store.allVisits()) visit.id], contains('far'));
      report = await edited(device, 9);
      expect(report.needsMerge, isEmpty);
      expect(report.deleted, contains(name));
    });

    test('쓰지 못하면 아무것도 지우지 않는다', () async {
      await device.save(sampleRide('r'));
      for (var i = 0; i < 3; i++) {
        await edited(device, i);
      }
      await folder.write('noriori-1.json', (await folder.read((await folder.names()).first))!);
      folder.failWrites = true;
      final before = await folder.names();
      final report = await edited(device, 9);
      expect(report.written, isFalse);
      expect(report.upToDate, isFalse);
      expect(report.deleted, isEmpty);
      expect(await folder.names(), unorderedEquals(before));
    });
  });

  group('파일 폴더의 쓰기', () {
    late Directory place;
    late LocalBackupFolder local;
    List<String> files() => [for (final entry in place.listSync()) entry.uri.pathSegments.lastWhere((s) => s.isNotEmpty)]..sort();

    setUp(() {
      place = Directory('${scratch.path}/local')..createSync();
      local = LocalBackupFolder(place);
    });

    test('쓰지 못하면 임시 파일을 남기지 않는다', () async {
      // 같은 이름의 폴더가 있어 이름 바꾸기가 실패한다
      Directory('${place.path}/noriori-1-premerge.json').createSync();
      await expectLater(local.write('noriori-1-premerge.json', '내용'), throwsA(isA<FileSystemException>()));
      expect(files(), ['noriori-1-premerge.json']);
    });

    test('도중에 죽어 남은 임시 파일은 다음 쓰기가 지우고, 우리 것이 아닌 파일은 그대로 둔다', () async {
      File('${place.path}/noriori-1-premerge.json.tmp').writeAsStringSync('반쯤');
      File('${place.path}/other.json.tmp').writeAsStringSync('남의 것');
      await local.write('noriori-2-premerge.json', '내용');
      expect(files(), ['noriori-2-premerge.json', 'other.json.tmp']);
      expect(await local.read('noriori-2-premerge.json'), '내용');
    });
  });

  group('병합 직전 스냅샷', () {
    const day = 24 * 60 * 60 * 1000;

    /// 백업 폴더를 고르지 않은 기기가 쓰는 앱 안 폴더.
    LocalBackupFolder inApp(Device on) => LocalBackupFolder(Directory('${on.root.path}/premerge'));

    PremergeSnapshot snapshotOn(Device on, {bool withFolder = true}) => PremergeSnapshot(
          folder: withFolder ? folder : inApp(on),
          records: on.store,
          edition: '2026-11-02',
          appBuild: 1,
          now: () => clock.value,
        );

    BackupRestore restoreOn(Device on, {bool withFolder = true}) =>
        BackupRestore(folder: folder, records: on.store, premerge: snapshotOn(on, withFolder: withFolder));

    PremergeShelf shelfOn(Device on) => PremergeShelf([folder, inApp(on)]);

    /// 같은 ID에 늦은 시각과 삭제 표시를 단 파일. 받은 파일이 시각을 속인 경우다.
    Future<String> planted(Device on, {String name = 'noriori-0999.json'}) async {
      final now = await on.store.snapshot();
      final contents = BackupContents(
        trips: const [],
        rides: [
          for (final ride in now.rides) ride.stamped(clock.value + 100000).withDeletedAt(clock.value + 100000) as Ride,
        ],
        visits: const [],
      );
      await folder.write(
        name,
        BackupFile(
          header: BackupHeader(userVersion: 1, edition: 'e', appBuild: 1, exportedAt: clock.value),
          contents: contents,
        ).encode(),
      );
      return name;
    }

    Future<List<String>> snapshots() async => [
          for (final name in await folder.names())
            if (isPremergeBackup(name)) name,
        ];

    Future<List<String>> cached(Device on) async => [
          for (final row in await on.db.select(on.db.rideCacheTable).get()) row.rideId,
        ]..sort();

    test('병합 전에 지금 기록을 폴더에 남긴다', () async {
      await device.save(sampleRide('r', note: '내 기록'));
      final name = await planted(device);
      clock.value += 10;
      final outcome = await restoreOn(device).merge(name) as RestoreMerged;
      expect(outcome.taken, 1);
      expect((await device.store.ride(const RideId('r')))!.isDeleted, isTrue);
      expect(outcome.premerge, 'noriori-${clock.value}-premerge.json');
      expect(outcome.snapshot!.takenAt, clock.value);
      expect(outcome.snapshot!.rideCount, 1);
      expect(await snapshots(), [outcome.premerge]);
      final kept = BackupFile.decode((await folder.read(outcome.premerge!))!);
      expect(kept.header.exportedAt, clock.value);
      expect(kept.contents.rides.single.note, '내 기록');
      expect(kept.contents.rides.single.isDeleted, isFalse);
    });

    test('회전은 스냅샷을 지우지 않고 보통 파일 3개도 그대로 둔다', () async {
      await device.save(sampleRide('r'));
      for (var i = 0; i < 4; i++) {
        await edited(device, i);
      }
      final name = await planted(device, name: 'noriori-1001.json');
      clock.value += 10;
      final outcome = await restoreOn(device).merge(name) as RestoreMerged;
      final snapshot = outcome.premerge!;
      Future<int> plain() async =>
          (await folder.names()).where((n) => !isPremergeBackup(n) && n != name).length;
      for (var i = 0; i < 8; i++) {
        final report = await edited(device, 100 + i);
        expect(report.written, isTrue);
        expect(report.deleted, isNot(contains(snapshot)));
        expect(await snapshots(), [snapshot], reason: '${i + 1}번째 회전');
        expect(await plain(), 3);
      }
    });

    test('스냅샷은 만든 뒤 180일에 지운다', () async {
      await device.save(sampleRide('r'));
      final name = await planted(device);
      final outcome = await restoreOn(device).merge(name) as RestoreMerged;
      final taken = outcome.snapshot!.takenAt;
      final shelf = shelfOn(device);
      expect(await shelf.dropExpired(now: taken + keepDays * day - 1), isEmpty);
      expect(await snapshots(), [outcome.premerge]);
      expect(await shelf.dropExpired(now: taken + keepDays * day), [outcome.premerge]);
      expect(await snapshots(), isEmpty);
      // 보통 백업은 건드리지 않는다
      expect(await folder.names(), [name]);
    });

    test('빈 DB와 바뀔 것이 없는 병합은 스냅샷을 쓰지 않는다', () async {
      await device.save(sampleRide('r'));
      await backup(device);
      final name = (await folder.names()).single;
      // 바뀔 것이 없다
      expect(((await restoreOn(device).merge(name)) as RestoreMerged).premerge, isNull);
      // 재설치 직후의 빈 DB는 지킬 기록이 없다
      final next = reinstall('b');
      final first = await restoreOn(next).merge(name) as RestoreMerged;
      expect(first.taken, 1);
      expect(first.premerge, isNull);
      expect(await snapshots(), isEmpty);
      expect(await shelfOn(next).entries(), isEmpty);
    });

    test('백업 폴더를 고르지 않은 기기는 앱 안 폴더에 스냅샷을 쓴다', () async {
      await device.save(sampleRide('r', note: '내 기록'));
      final bad = await planted(device);
      clock.value += 10;
      final merged = await restoreOn(device, withFolder: false).merge(bad) as RestoreMerged;
      expect(merged.taken, 1);
      expect(merged.premerge, isNotNull);
      expect(await snapshots(), isEmpty, reason: '고른 폴더가 아니라 앱 안에 쓴다');
      expect(await inApp(device).names(), [merged.premerge]);
      // 나중에 폴더를 골라도 앱 안의 스냅샷이 목록에 남는다
      final entry = (await shelfOn(device).entries()).single;
      expect((entry.name, entry.takenAt, entry.rideCount), (merged.premerge, clock.value, 1));
      expect((await shelfOn(device).read(entry))!.rides.single.note, '내 기록');
    });

    test('스냅샷을 쓰지 못하면 병합하지 않고 잘린 파일도 남기지 않는다', () async {
      await device.save(sampleRide('r', note: '내 기록'));
      final name = await planted(device);
      final before = await device.store.snapshot();
      folder.truncateWrites = true;
      expect(await restoreOn(device).merge(name), isA<RestoreUnsaved>());
      expect(await snapshots(), isEmpty);
      expect((await device.store.snapshot()).sameAs(before), isTrue, reason: '기록은 그대로다');
      folder.truncateWrites = false;
      folder.failWrites = true;
      expect(await restoreOn(device).merge(name), isA<RestoreUnsaved>());
      expect((await device.store.ride(const RideId('r')))!.isDeleted, isFalse);
      // 되돌리기도 같다: 직전 기록을 남기지 못하면 하지 않는다
      expect(await restoreOn(device).revertTo(const BackupContents(trips: [], rides: [], visits: [])), isA<RestoreUnsaved>());
      expect((await device.store.snapshot()).sameAs(before), isTrue);
      // 쓸 수 있게 되면 병합한다
      folder.failWrites = false;
      final merged = await restoreOn(device).merge(name) as RestoreMerged;
      expect(merged.taken, 1);
      expect(merged.premerge, isNotNull);
    });

    test('스냅샷은 복원 목록과 자동 백업의 안내에 끼지 않고 따로 보인다', () async {
      await device.save(sampleRide('r'));
      final name = await planted(device);
      clock.value += 10;
      final outcome = await restoreOn(device).merge(name) as RestoreMerged;
      final report = await backup(device);
      expect(report.unreadable, isEmpty);
      expect(report.needsMerge, isEmpty);
      final list = await restoreOn(device).candidates();
      expect(list.map((c) => c.name), isNot(contains(outcome.premerge)));
      expect(list.map((c) => c.name), contains(name));
      final entries = await shelfOn(device).entries();
      expect(entries.map((e) => e.name), [outcome.premerge]);
      // 읽지 못하는 스냅샷도 지도 홈의 「읽지 못한 파일」이 아니다
      folder.placeholders.add(outcome.premerge!);
      await device.save(sampleVisit('tick', note: 'x'));
      expect((await backup(device)).unreadable, isEmpty);
      expect((await shelfOn(device).entries()).single.rideCount, isNull);
      expect(await shelfOn(device).read(entries.single), isNull);
    });

    test('같은 내용의 스냅샷이 있어도 보통 백업은 따로 쓴다', () async {
      await device.save(sampleRide('r'));
      expect(await snapshotOn(device).keepNow(), isA<SnapshotKept>());
      final report = await backup(device);
      expect(report.written, isTrue);
      expect(report.upToDate, isFalse);
    });

    test('되돌리면 덮인 기록이 돌아오고 캐시도 맞다. 그 뒤 어떤 옛 백업을 합쳐도 그대로다', () async {
      await device.save(sampleRide('r', note: '내 기록', legs: 2));
      await device.save(sampleVisit('v', note: '방문'));
      await backup(device);
      final forged = clock.value + 100000;
      final name = await planted(device);
      clock.value += 10;
      final restore = restoreOn(device);
      final merged = await restore.merge(name) as RestoreMerged;
      expect((await device.store.ride(const RideId('r')))!.isDeleted, isTrue);
      expect(await cached(device), isEmpty);
      // 병합 뒤에 넣은 기록과, 잘못 합친 값이 든 자동 백업
      await device.save(sampleRide('after'));
      await backup(device);

      clock.value += 10;
      final shelf = shelfOn(device);
      final to = (await shelf.read(merged.snapshot!))!;
      final preview = await device.store.previewRevert(to);
      expect((preview.added, preview.changed, preview.deleted, preview.revived), (0, 0, 1, 1));
      expect(preview.diffs.single.before.id, 'after');
      final reverted = await restore.revertTo(to) as RestoreMerged;
      expect(reverted.taken, 2, reason: '덮인 1행과 삭제 표시 1행을 쓴다. 내용이 그대로인 행은 쓰지 않는다');
      final back = (await device.store.ride(const RideId('r')))!;
      expect((back.isDeleted, back.note, back.legs.length), (false, '내 기록', 2));
      expect(back.updatedAt, forged + 1, reason: '속인 시각보다 뒤다. 그 행에서 시각은 앞으로만 간다');
      expect((await device.store.ride(const RideId('after')))!.deletedAt, clock.value);
      expect((await device.store.visit(const VisitId('v')))!.updatedAt, lessThan(clock.value), reason: '내용이 그대로인 방문은 시각을 새로 찍지 않는다');
      expect(await cached(device), ['r']);
      expect((await device.store.deletedRides()).map((ride) => ride.id), ['after'], reason: '30일 동안 되살릴 수 있다');

      // 폴더의 모든 백업(잘못 합친 값이 든 것, 속인 파일, 스냅샷)을 다시 합쳐도 바뀌지 않는다
      final state = await device.store.snapshot();
      for (final file in await folder.names()) {
        final again = await BackupRestore(folder: folder, records: device.store).merge(file);
        expect((again as RestoreMerged).taken, 0, reason: file);
      }
      expect((await device.store.snapshot()).sameAs(state), isTrue);
      final report = await backup(device);
      expect(report.needsMerge, isEmpty);
    });

    test('되돌리기 직전의 기록도 스냅샷으로 남아 되돌리기를 다시 되돌린다', () async {
      await device.save(sampleRide('r', note: '내 기록'));
      final name = await planted(device);
      final restore = restoreOn(device);
      // 시계가 그대로여도 스냅샷 이름이 겹치지 않는다
      final merged = await restore.merge(name) as RestoreMerged;
      await device.save(sampleRide('after', note: '병합 뒤'));
      final shelf = shelfOn(device);
      final undo = await restore.revertTo((await shelf.read(merged.snapshot!))!) as RestoreMerged;
      expect(undo.snapshot, isNotNull);
      expect(undo.premerge, isNot(merged.premerge));
      expect(await snapshots(), unorderedEquals([merged.premerge, undo.premerge]));
      expect((await device.store.ride(const RideId('r')))!.isDeleted, isFalse);
      expect((await device.store.ride(const RideId('after')))!.isDeleted, isTrue);

      clock.value += 10;
      final redo = await restore.revertTo((await shelf.read(undo.snapshot!))!) as RestoreMerged;
      expect((await device.store.ride(const RideId('r')))!.isDeleted, isTrue);
      final after = (await device.store.ride(const RideId('after')))!;
      expect((after.isDeleted, after.note), (false, '병합 뒤'));
      expect(await cached(device), ['after']);
      expect(await snapshots(), hasLength(3));
      expect((await shelf.entries()).first.name, redo.premerge, reason: '새 스냅샷이 먼저다');

      // 목록에서 지운 스냅샷은 사라진다
      await shelf.delete((await shelf.entries()).first);
      expect(await snapshots(), hasLength(2));
    });

    test('미리보기는 병합과 같은 판정이고 거리도 견준다', () async {
      await device.save(sampleRide('r', note: '전'));
      await device.save(sampleRide('same'));
      final local = await device.store.snapshot();
      final incoming = BackupContents(
        trips: const [],
        rides: [
          for (final ride in local.rides)
            if (ride.id == 'r') sampleRide('r', note: '후', legs: 3).stamped(clock.value + 5) as Ride else ride,
          sampleRide('new').stamped(1) as Ride,
        ],
        visits: const [],
      );
      final preview = await device.store.previewMerge(incoming);
      expect((preview.added, preview.changed, preview.deleted, preview.revived), (1, 1, 0, 0));
      final diff = preview.diffs.single;
      expect(diff.fields, [DiffField.line, DiffField.distance]);
      expect((diff.km10Before, diff.km10After), (1, 3));
      // 미리보기는 아무것도 쓰지 않는다
      expect((await device.store.snapshot()).sameAs(local), isTrue);
      expect(await device.store.merge(incoming), 2);
    });
  });

  group('병합', () {
    Future<BackupContents> fileOf(Device on) async => on.store.snapshot();

    test('옛 파일을 복원해도 새 기록이 사라지지 않는다', () async {
      await device.save(sampleRide('r', note: '옛값'));
      final old = await fileOf(device);
      clock.value += 10;
      await device.save(sampleRide('r', note: '새값'));
      await device.save(sampleRide('s'));
      expect(await device.store.merge(old), 0);
      expect((await device.store.ride(const RideId('r')))!.note, '새값');
      expect(await device.store.ride(const RideId('s')), isNotNull);
    });

    test('옛 파일 뒤에 새 파일을 병합해도 새 값이 이긴다', () async {
      await device.save(sampleRide('r', note: '옛값'));
      final older = await fileOf(device);
      clock.value += 10;
      await device.save(sampleRide('r', note: '새값'));
      final newer = await fileOf(device);
      final next = reinstall('b');
      await next.store.merge(older);
      await next.store.merge(newer);
      expect((await next.store.ride(const RideId('r')))!.note, '새값');
    });

    test('병합한 기록의 캐시가 만들어지고 삭제 표시는 캐시를 남기지 않는다', () async {
      await device.save(sampleRide('r'));
      await device.save(sampleRide('gone', deletedAt: 5));
      final next = reinstall('b');
      expect(await next.store.merge(await fileOf(device)), 2);
      final caches = await next.db.select(next.db.rideCacheTable).get();
      expect(caches.map((c) => c.rideId), ['r']);
      expect((await next.store.ride(const RideId('gone')))!.isDeleted, isTrue);
    });

    test('시계가 되돌아간 뒤의 수정이 옛 파일에 지지 않는다', () async {
      await device.save(sampleRide('r', note: 'v1'));
      await backup(device);
      final old = await fileOf(device);
      clock.value = 500;
      await device.save(sampleRide('r', note: 'v2'));
      await device.store.merge(old);
      expect((await device.store.ride(const RideId('r')))!.note, 'v2');
    });

    test('시계가 되돌아간 뒤의 삭제가 되살아나지 않는다', () async {
      final saved = await device.store.apply(
        Change(before: const [], after: [sampleRide('r')]),
      );
      final old = await fileOf(device);
      clock.value = 500;
      await device.store.apply(
        Change(before: saved.after, after: [saved.after.single.withDeletedAt(500)]),
      );
      await device.store.merge(old);
      expect((await device.store.ride(const RideId('r')))!.isDeleted, isTrue);
    });

    test('되돌린 삭제는 그 사이 나간 백업을 복원해도 유지된다', () async {
      final saved = await device.store.apply(
        Change(before: const [], after: [sampleRide('r')]),
      );
      final deleted = await device.store.apply(
        Change(before: saved.after, after: [saved.after.single.withDeletedAt(clock.value)]),
      );
      final whileDeleted = await fileOf(device);
      await device.store.apply(deleted.undo(now: clock.value));
      await device.store.merge(whileDeleted);
      expect((await device.store.ride(const RideId('r')))!.isDeleted, isFalse);
    });

    test('병합이 도중에 실패하면 없던 일이다', () async {
      final next = reinstall('b');
      final bad = BackupContents(
        trips: const [],
        rides: [sampleRide('a'), sampleRide('b', note: StubInterpreter.unwritable)],
        visits: const [],
      );
      await expectLater(next.store.merge(bad), throwsA(anything));
      expect(await next.store.allRides(), isEmpty);
    });
  });
}

Device freshDevice(Directory scratch, Clock clock, String name) {
  final root = Directory('${scratch.path}/$name')..createSync();
  return Device(root, clock);
}
