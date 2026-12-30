import 'dart:io';
import 'dart:typed_data';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as s3;
import 'package:test/test.dart';

import 'support.dart';

// 격리 사본에서 기록 살리기와 닫은 사본의 보관 (ARCHITECTURE §3.1·§3.7).

const _day = 24 * 60 * 60 * 1000;

/// 표의 뿌리 페이지가 가리키는 잎 페이지. 뿌리가 잎이면 비어 있다.
List<int> _leaves(Uint8List bytes, int pageSize, int root) {
  final at = (root - 1) * pageSize;
  final page = ByteData.sublistView(bytes, at, at + pageSize);
  // 안쪽 표 페이지(0x05)만 자식이 있다
  if (page.getUint8(0) != 0x05) return const [];
  final cells = page.getUint16(3);
  return [
    for (var i = 0; i < cells; i++) page.getUint32(page.getUint16(12 + 2 * i)),
    page.getUint32(8),
  ];
}

void main() {
  late Directory scratch;
  late File userDb;
  late Directory quarantine;
  late UserDbFile file;

  setUp(() {
    scratch = Directory.systemTemp.createTempSync('salvage-test');
    addTearDown(() => scratch.deleteSync(recursive: true));
    userDb = File(p.join(scratch.path, 'app', 'user.sqlite'))..parent.createSync();
    quarantine = Directory(p.join(scratch.path, 'app', 'quarantine'));
    file = UserDbFile(userDb, quarantine: quarantine);
  });

  /// 기록 [rides]건(구간 2개씩)과 방문·여정·설정·변경 내역을 넣은 DB를 만들고 닫는다.
  Future<void> seed({int rides = 600}) async {
    final db = UserDb(openDirect(userDb));
    final store = RecordStore(db, interpreter: StubInterpreter(), now: () => 5000);
    await store.apply(
      Change(
        before: const [],
        after: [
          for (var i = 0; i < rides; i++) sampleRide('r${'$i'.padLeft(4, '0')}', legs: 2, note: '메모 $i ${'가' * 40}'),
          for (var i = 0; i < 30; i++) sampleVisit('v$i', note: '방문 $i'),
          const Trip(tripId: TripId('t'), title: '여정', createdAt: 1, updatedAt: 0, deviceId: 'd'),
          const ChangeNote(noteId: 'n', edition: 'e', body: '[]', createdAt: 4000, updatedAt: 0, deviceId: 'd'),
          sampleRide('gone', deletedAt: 4000),
        ],
      ),
    );
    await SettingStore(db).write('theme', 'dark');
    await SettingStore(db).write('device_id', '기기');
    await db.customStatement('PRAGMA wal_checkpoint(TRUNCATE)');
    await db.close();
  }

  /// [table]의 잎 페이지 하나를 쓰레기로 덮는다. [which]는 잎들 가운데 자리(0~1)다.
  void corrupt(String table, {double which = 0.5}) {
    // 먼저 WAL을 본 파일에 접어 넣고 롤백 저널로 바꿔 파일 하나만으로 열리게 한다. WAL 꼴 파일에서 `-wal`만 지우면 읽기 전용 연결은
    // `-wal`을 새로 만들어야 열리는데, 그것이 되는지는 SQLite 판에 달렸다. 시스템 SQLite(네이티브 자산 연결 없이 컴파일된 시험이 쓰는 것, 새 작업 트리의 첫 실행)는 못 만들어
    // 손상이 아니라 「열 수 없음」이 되고 살리기도 표를 하나도 못 읽었다 (10-2회차)
    final writer = s3.sqlite3.open(userDb.path);
    expect(writer.select('PRAGMA journal_mode = DELETE').single.values.first, 'delete');
    writer.close();
    final probe = s3.sqlite3.open(userDb.path, mode: s3.OpenMode.readOnly);
    final root = probe.select('SELECT rootpage FROM sqlite_master WHERE name = ?', [table]).single.values.first! as int;
    final pageSize = probe.select('PRAGMA page_size').single.values.first! as int;
    probe.close();
    for (final suffix in ['-wal', '-shm']) {
      final part = File('${userDb.path}$suffix');
      if (part.existsSync()) part.deleteSync();
    }
    final bytes = userDb.readAsBytesSync();
    final leaves = _leaves(bytes, pageSize, root);
    expect(leaves.length, greaterThan(4), reason: '$table이 여러 페이지에 걸쳐 있어야 한다');
    final leaf = leaves[(leaves.length * which).floor()];
    bytes.fillRange((leaf - 1) * pageSize, leaf * pageSize, 0xA5);
    userDb.writeAsBytesSync(bytes, flush: true);
  }

  Map<String, List<int>> bytesOf(Directory dir) => {
        for (final entry in dir.listSync(recursive: true).whereType<File>())
          p.relative(entry.path, from: dir.path): entry.readAsBytesSync(),
      };

  group('살리기', () {
    test('UTF-8이 아닌 글자가 든 행이 있어도 그 표의 나머지만 건너뛰고 다음 표를 읽는다', () async {
      await seed(rides: 5);
      final raw = s3.sqlite3.open(userDb.path);
      raw.execute("UPDATE visit SET note = CAST(x'41ff42' AS TEXT) WHERE id = 'v3'");
      raw.close();
      file.moveToQuarantine(1000);
      final got = const QuarantineSalvage().read(file.openCopies);
      expect(got.unreadable, ['visit']);
      expect(got.contents.rides, hasLength(6));
      expect(got.contents.visits.map((visit) => visit.id), ['v0', 'v1', 'v2']);
      expect(got.contents.trips, hasLength(1));
    });

    test('멀쩡한 사본은 전부 읽는다', () async {
      await seed(rides: 20);
      file.moveToQuarantine(1000);
      final got = const QuarantineSalvage().read(file.openCopies);
      expect(got.unreadable, isEmpty);
      expect(got.dropped, 0);
      expect(got.tooNew, isFalse);
      expect(got.contents.rides, hasLength(21));
      expect(got.contents.visits, hasLength(30));
      expect(got.contents.trips.single.title, '여정');
      expect(got.contents.changeNotes.single.id, 'n');
      expect(got.contents.settings['theme'], 'dark');
      final ride = got.contents.rides.firstWhere((ride) => ride.id == 'r0003');
      expect(ride.legs.map((leg) => leg.seq), [0, 1]);
      expect(ride.note, startsWith('메모 3 '));
      expect((ride.trainName, ride.fromAlighted), ('はやぶさ3号', true));
      expect(ride.transferNodes, const [NodeId('n_b')]);
      expect(got.contents.rides.firstWhere((ride) => ride.id == 'gone').deletedAt, 4000);
    });

    test('깨진 표는 읽은 데까지만 살리고 다른 표는 그대로 읽는다. 원본 파일은 바이트까지 그대로다', () async {
      await seed();
      corrupt('ride');
      expect(file.probe(), isA<UserDbCorrupt>());
      // 격리 폴더에 `-wal`도 함께 있다
      File('${userDb.path}-wal').writeAsBytesSync(List.filled(64, 3));
      file.moveToQuarantine(1000);
      final before = bytesOf(quarantine);
      expect(before.keys, containsAll(['1000/user.sqlite', '1000/user.sqlite-wal']));

      final got = QuarantineSalvage(scratch: scratch).read(file.openCopies);
      expect(got.unreadable, ['ride']);
      expect(got.contents.rides.length, inInclusiveRange(1, 599));
      expect(got.contents.rides.every((ride) => ride.legs.length == 2), isTrue);
      expect(got.contents.visits, hasLength(30));
      expect(got.contents.trips, hasLength(1));
      expect(got.contents.changeNotes, hasLength(1));

      final after = bytesOf(quarantine);
      expect(after.keys, unorderedEquals(before.keys), reason: '원본 옆에 `-shm` 같은 파일을 만들지 않는다');
      for (final name in before.keys) {
        expect(after[name], before[name], reason: name);
      }
      expect(scratch.listSync().where((entry) => p.basename(entry.path).startsWith('salvage')), isEmpty,
          reason: '임시 사본은 지운다');
    });

    test('구간 표가 끊기면 구간이 다 오지 않은 기록은 살리지 않는다', () async {
      await seed();
      corrupt('ride_leg', which: 0.4);
      file.moveToQuarantine(1000);
      final got = const QuarantineSalvage().read(file.openCopies);
      expect(got.unreadable, ['ride_leg']);
      final live = got.contents.rides.where((ride) => !ride.isDeleted).toList();
      expect(live.length, inInclusiveRange(1, 599));
      expect(live.every((ride) => ride.legs.length == 2), isTrue, reason: '반쪽 기록을 만들지 않는다');
      expect(got.dropped, 600 - live.length, reason: '구간이 없는 살아 있는 기록은 백업과 같은 검사에 걸린다');
      expect(got.contents.visits, hasLength(30));
    });

    test('SQLite 파일이 아니면 아무것도 살리지 못하고 그렇게 답한다', () {
      userDb.writeAsBytesSync(Uint8List.fromList(List.filled(8192, 7)));
      file.moveToQuarantine(1000);
      final got = const QuarantineSalvage().read(file.openCopies);
      expect(got.contents.rowCount, 0);
      expect(got.unreadable, QuarantineSalvage.tables);
    });

    test('판 번호 자리가 지워진 사본은 표의 꼴로 판을 알아내 모두 읽는다', () async {
      await seed(rides: 20);
      final raw = s3.sqlite3.open(userDb.path);
      raw.execute('PRAGMA user_version = 0');
      raw.close();
      file.moveToQuarantine(1000);
      final got = const QuarantineSalvage().read(file.openCopies);
      expect(got.unreadable, isEmpty);
      expect((got.dropped, got.tooNew), (0, false));
      expect((got.contents.rides.length, got.contents.visits.length, got.contents.trips.length, got.contents.changeNotes.length), (21, 30, 1, 1));
      expect(got.contents.settings['theme'], 'dark');
      expect(got.contents.rides.firstWhere((ride) => ride.id == 'r0003').legs, hasLength(2));
    });

    test('판 번호도 칸 이름의 글자도 깨진 표가 있으면 그 표만 빼고 읽는다', () async {
      await seed(rides: 5);
      final raw = s3.sqlite3.open(userDb.path);
      raw
        ..execute('PRAGMA user_version = 0')
        ..execute('PRAGMA writable_schema = ON')
        ..execute("UPDATE sqlite_master SET sql = replace(sql, 'node_label', CAST(x'41ff42' AS TEXT)) WHERE name = 'visit'")
        ..execute('PRAGMA writable_schema = OFF')
        ..close();
      file.moveToQuarantine(1000);
      final got = const QuarantineSalvage().read(file.openCopies);
      expect(got.contents.rides, hasLength(6));
      expect(got.contents.trips, hasLength(1));
      expect(got.unreadable, ['visit']);
    });

    test('앱보다 새 스키마의 사본은 읽지 않는다', () async {
      await seed(rides: 3);
      final raw = s3.sqlite3.open(userDb.path);
      raw.execute('PRAGMA user_version = 9');
      raw.close();
      file.moveToQuarantine(1000);
      final got = const QuarantineSalvage().read(file.openCopies);
      expect(got.tooNew, isTrue);
      expect(got.contents.rowCount, 0);
    });

    test('살린 기록은 여느 백업처럼 미리보기를 거쳐, 스냅샷을 남기고 병합한다', () async {
      await seed();
      corrupt('ride');
      file.moveToQuarantine(1000);
      final got = const QuarantineSalvage().read(file.openCopies);

      final db = UserDb(openDirect(userDb));
      addTearDown(db.close);
      final store = RecordStore(db, interpreter: StubInterpreter(), now: () => 9000);
      await store.apply(Change(before: const [], after: [sampleRide('mine', note: '복원 화면에서 넣은 기록')]));
      final folder = LocalBackupFolder(Directory(p.join(scratch.path, 'premerge')));
      final restore = BackupRestore(
        folder: folder,
        records: store,
        premerge: PremergeSnapshot(folder: folder, records: store, edition: 'e', appBuild: 1, now: () => 9000),
      );
      final preview = await store.previewMerge(got.contents);
      final live = got.contents.rides.where((ride) => !ride.isDeleted).length;
      expect((preview.added, preview.changed, preview.deleted, preview.revived), (live + 30 + 1, 0, 0, 0));
      expect(preview.asksFirst, isFalse);
      final merged = await restore.mergeContents(got.contents) as RestoreMerged;
      expect(merged.taken, got.contents.rowCount);
      expect(merged.snapshot, isNotNull, reason: '살리기도 병합이라 직전 기록을 남긴다');
      expect((await store.ride(const RideId('mine')))!.note, '복원 화면에서 넣은 기록');
      expect((await db.select(db.rideCacheTable).get()).length, live + 1);
      // 기기에 묶인 설정은 옮기지 않는다
      expect(await SettingStore(db).read('theme'), 'dark');
      expect(await SettingStore(db).read('device_id'), isNull);
    });
  });

  group('닫은 격리 사본', () {
    test('닫으면 닫은 시각을 표식 파일에 적고, 그 뒤 180일에 지운다', () async {
      await seed(rides: 2);
      file.moveToQuarantine(1000);
      expect(file.closedCopies, isEmpty);
      const closed = 50 * _day;
      file.closeQuarantine(closed);
      expect(file.hasQuarantine, isFalse);
      final copy = file.closedCopies.single;
      expect((copy.name, copy.closedAt, copy.quarantinedAt), ('1000', closed, 1000));
      expect(copy.files.map((f) => p.basename(f.path)), contains('user.sqlite'));

      // 파일 시각은 믿지 않는다: OS 복원이 시각을 바꿔도 표식의 시각으로 센다
      for (final part in copy.files) {
        part.setLastModifiedSync(DateTime.fromMillisecondsSinceEpoch(1000));
      }
      expect(file.dropExpiredClosed(closed + keepDays * _day - 1), 0);
      expect(file.closedCopies, hasLength(1));
      // 그 전까지는 살릴 수 있다
      expect(const QuarantineSalvage().read(file.closedCopies).contents.rides, hasLength(3));

      expect(file.dropExpiredClosed(closed + keepDays * _day), 1);
      expect(file.closedCopies, isEmpty);
      expect(Directory(p.join(quarantine.path, 'closed')).listSync(), isEmpty, reason: '표식 파일도 지운다');
    });

    test('표식이 없는 사본은 지우지 않고 그때를 닫은 시각으로 적는다', () async {
      await seed(rides: 2);
      file.moveToQuarantine(1000);
      file.closeQuarantine(5 * _day);
      File(p.join(quarantine.path, 'closed', '1000.closed')).deleteSync();
      expect(file.closedCopies.single.closedAt, isNull);

      const later = 900 * _day;
      expect(file.dropExpiredClosed(later), 0);
      expect(file.closedCopies.single.closedAt, later);
      expect(file.dropExpiredClosed(later + keepDays * _day - 1), 0);
      expect(file.dropExpiredClosed(later + keepDays * _day), 1);
    });

    test('목록에서 지우면 그 사본만 사라지고, 같은 이름으로 다시 닫아도 덮지 않는다', () async {
      await seed(rides: 2);
      file.moveToQuarantine(1000);
      file.closeQuarantine(2000);
      await seed(rides: 4);
      file.moveToQuarantine(1000);
      file.closeQuarantine(3000);
      final copies = file.closedCopies;
      expect(copies.map((copy) => (copy.name, copy.closedAt)), [('1000-1', 3000), ('1000', 2000)]);
      expect(const QuarantineSalvage().read([copies.first]).contents.rides, hasLength(5));
      expect(const QuarantineSalvage().read([copies.last]).contents.rides, hasLength(3));

      file.deleteClosed('1000');
      expect(file.closedCopies.map((copy) => copy.name), ['1000-1']);
      // 목록에 없는 이름은 아무것도 지우지 않는다
      file.deleteClosed('../../user.sqlite');
      file.deleteClosed('없는 것');
      expect(file.closedCopies, hasLength(1));
    });
  });
}
