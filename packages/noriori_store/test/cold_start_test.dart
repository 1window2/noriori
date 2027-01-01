import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Migrator, MigrationStrategy;
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as s3;
import 'package:test/test.dart';

import 'support.dart';

// tools/model_check.py의 시작 시나리오를 실제 파일과 SQLite로 돌린다.
void main() {
  late Directory support;
  late StorePaths paths;
  late Map<String, Uint8List> files;
  late MemoryAssets assets;
  late StubInterpreter interpreter;
  late String key;

  setUpAll(() async => key = await testPublicKey());

  setUp(() {
    support = Directory.systemTemp.createTempSync('cold');
    addTearDown(() => support.deleteSync(recursive: true));
    paths = StorePaths(Directory(p.join(support.path, 'app')));
    files = packFiles(support);
    assets = MemoryAssets(files, edition: '2026-11-02');
    interpreter = StubInterpreter();
  });

  ColdStart cold({int appBuild = 1, int version = 1, Map<int, SchemaStep>? steps}) => ColdStart(
        paths: paths,
        assets: assets,
        appBuild: appBuild,
        interpreter: (_) async => interpreter,
        now: () => 1000,
        connect: openDirect,
        retryDelay: Duration.zero,
        appUserVersion: version,
        steps: steps ?? const {},
        packKeys: [key],
      );

  Future<AppSession> ready({int appBuild = 1, int version = 1, Map<int, SchemaStep>? steps}) async {
    final outcome = await cold(appBuild: appBuild, version: version, steps: steps).run();
    final session = (outcome as StartReady).session;
    addTearDown(session.close);
    return session;
  }

  List<String> packFolders() => paths.datasets
      .listSync()
      .map((e) => p.basename(e.path))
      .toList()
    ..sort();

  group('데이터 팩', () {
    test('첫 시작은 앱 자산을 복사하고 팩을 붙인다', () async {
      final session = await ready();
      expect(session.pack.edition, '2026-11-02');
      expect(packFolders(), ['2026-11-02']);
      final summary = await PackReader(session.db).summary();
      expect(summary.stations, 2);
      expect(summary.lines, 1);
    });

    test('팩은 읽기 전용이다', () async {
      final session = await ready();
      await expectLater(
        session.db.customStatement("INSERT INTO master.line VALUES ('x')"),
        throwsA(anything),
      );
    });

    test('폴더의 더 높은 판을 고른다', () async {
      await installPack(paths.datasets, files, edition: '2027-01-01');
      expect((await ready()).pack.edition, '2027-01-01');
    });

    test('지원하지 않는 스키마의 판은 고르지 않는다', () async {
      await installPack(paths.datasets, files, edition: '2099-01-01', schema: 2);
      expect((await ready()).pack.edition, '2026-11-02');
    });

    test('잘린 판은 지우고 다음 판을 고른다', () async {
      await installPack(paths.datasets, files, edition: '2027-01-01');
      final master = File(p.join(paths.datasets.path, '2027-01-01', 'master.sqlite'));
      master.writeAsBytesSync(master.readAsBytesSync().sublist(0, 100));
      expect((await ready()).pack.edition, '2026-11-02');
      expect(packFolders(), ['2026-11-02']);
    });

    test('헤더가 깨진 판도 같다', () async {
      await installPack(paths.datasets, files, edition: '2027-01-01');
      final rail = File(p.join(paths.datasets.path, '2027-01-01', 'rail.pmtiles'));
      rail.writeAsBytesSync(Uint8List(rail.lengthSync()));
      expect((await ready()).pack.edition, '2026-11-02');
    });

    test('판 이름이 같아도 내용이 다른 폴더 판은 앱 자산으로 갈아 끼운다', () async {
      final other = {...files, 'rail.pmtiles': Uint8List.fromList([...utf8.encode('PMTiles'), 3, 9, 9, 9])};
      await installPack(paths.datasets, other, edition: '2026-11-02');
      final session = await ready();
      expect(session.pack.edition, '2026-11-02');
      expect(File(session.pack.railTiles).readAsBytesSync(), files['rail.pmtiles']);
    });

    test('폴더 이름과 판 이름이 다른 판은 지운다', () async {
      await installPack(paths.datasets, files, edition: '2027-01-01');
      Directory(p.join(paths.datasets.path, '2027-01-01')).renameSync(p.join(paths.datasets.path, '2028-01-01'));
      expect((await ready()).pack.edition, '2026-11-02');
      expect(packFolders(), ['2026-11-02']);
    });

    test('서명 파일이 있는데 맞지 않는 판은 지운다', () async {
      await installPack(paths.datasets, files, edition: '2027-01-01');
      File(p.join(paths.datasets.path, '2027-01-01', 'manifest.json.sig')).writeAsStringSync(base64.encode(List.filled(64, 7)));
      expect((await ready()).pack.edition, '2026-11-02');
      expect(packFolders(), ['2026-11-02']);
    });

    test('매니페스트를 읽을 수 없는 폴더는 지운다', () async {
      Directory(p.join(paths.datasets.path, '2027-01-01')).createSync(recursive: true);
      expect((await ready()).pack.edition, '2026-11-02');
      expect(packFolders(), ['2026-11-02']);
    });

    test('복사 도중 실패하면 임시 폴더를 바로 지우고 다음 시작이 처음부터 한다', () async {
      assets.failOn = 'rail.pmtiles';
      // 한 번 판 폴더를 비우고 다시 고르지만 같은 자리에서 또 죽는다: 팩 단계(S3)의 재시도 화면이다
      expect(await cold().run(), isA<StartRetryLater>().having((s) => s.stage, 'stage', StartStage.pack).having((s) => s.noSpace, 'noSpace', isFalse));
      expect(packFolders(), isEmpty);
      assets.failOn = null;
      await ready();
      expect(packFolders(), ['2026-11-02']);
    });

    test('복사 도중 앱이 죽어 남은 임시 폴더는 다음 시작이 지운다', () async {
      final temp = Directory(p.join(paths.datasets.path, '.tmp-2026-11-02'))..createSync(recursive: true);
      File(p.join(temp.path, 'master.sqlite')).writeAsBytesSync([1, 2, 3]);
      File(p.join(temp.path, 'old.pmtiles')).writeAsBytesSync([4, 5, 6]);
      final session = await ready();
      expect(packFolders(), ['2026-11-02']);
      expect(File(session.pack.file('old.pmtiles')).existsSync(), isFalse, reason: '옛 임시 파일이 새 판에 섞이지 않는다');
    });

    test('자산의 해시가 다르면 쓰지 않는다', () async {
      final broken = Map.of(files);
      final manifest = await assets.manifestText();
      // 크기와 헤더는 멀쩡하고 내부만 깨진 파일. 해시만 잡을 수 있다.
      final master = Uint8List.fromList(files['master.sqlite']!);
      master[master.length - 1] ^= 0xff;
      broken['master.sqlite'] = master;
      final bad = _FixedManifest(broken, manifest);
      final start = ColdStart(
        paths: paths,
        assets: bad,
        appBuild: 1,
        interpreter: (_) async => interpreter,
        now: () => 1000,
        connect: openDirect,
      );
      expect(await start.run(), isA<StartRetryLater>().having((s) => s.stage, 'stage', StartStage.pack).having((s) => s.reason, 'reason', contains('해시')));
      expect(packFolders(), isEmpty);
    });

    test('더 새 앱을 요구하는 폴더 판은 고르지 않는다', () async {
      await installPack(paths.datasets, files, edition: '2027-01-01', minAppBuild: 9);
      expect((await ready(appBuild: 8)).pack.edition, '2026-11-02');
    });

    test('계약에 어긋난 폴더 판은 버리고 앱 자산의 팩으로 연다', () async {
      // 판 이름은 더 높지만 앱이 읽는 표가 빠졌다. 화면을 열 때가 아니라 붙인 직후에 드러난다
      final broken = packFiles(support, master: (db) => db.execute("DELETE FROM pack_contract WHERE table_name = 'route_link'"));
      await installPack(paths.datasets, broken, edition: '2027-01-01');
      final session = await ready();
      expect(session.pack.edition, '2026-11-02');
      expect(packFolders(), ['2026-11-02']);
    });

    test('앱 자산의 팩이 계약에 어긋나면 열지 않는다', () async {
      final broken = packFiles(support, master: (db) => db.execute("DELETE FROM pack_contract WHERE table_name = 'route_link'"));
      assets = MemoryAssets(broken, edition: '2026-11-02');
      final outcome = await cold().run();
      expect(outcome, isA<StartRetryLater>().having((s) => s.stage, 'stage', StartStage.pack).having((s) => s.reason, 'reason', contains('route_link')));
      expect(paths.userDb.existsSync(), isTrue, reason: '기록 파일은 그대로다');
    });

    test('팩을 읽다 예외가 나면 그 팩을 한 번 버리고 다시 고른다', () async {
      await installPack(paths.datasets, files, edition: '2027-01-01');
      var calls = 0;
      final start = ColdStart(
        paths: paths,
        assets: assets,
        appBuild: 1,
        interpreter: (_) async {
          // 손상도 공간 부족도 아닌 오류: 팩은 열리지만 읽는 중에 틀어졌다
          if (++calls == 1) throw const FormatException('읽을 수 없는 값');
          return interpreter;
        },
        now: () => 1000,
        connect: openDirect,
        appUserVersion: 1,
        steps: const {},
        packKeys: [key],
      );
      final outcome = await start.run();
      addTearDown((outcome as StartReady).session.close);
      expect(calls, 2);
      expect(outcome.session.pack.edition, '2026-11-02', reason: '읽지 못한 폴더 판을 버리고 앱 자산의 팩을 골랐다');
    });

    for (final (name, error) in [
      ('읽을 수 없는 값', const FormatException('읽을 수 없는 값')),
      ('깨진 파일', s3.SqliteException(extendedResultCode: s3.SqlError.SQLITE_CORRUPT, message: 'malformed')),
    ]) {
      test('깨진 판($name)을 지우지 못해도 앱에 든 판으로 연다', testOn: 'posix', () async {
        await installPack(paths.datasets, files, edition: '2027-01-01');
        final folder = p.join(paths.datasets.path, '2027-01-01');
        Process.runSync('chmod', ['500', folder]);
        addTearDown(() => Process.runSync('chmod', ['700', folder]));
        var calls = 0;
        final start = ColdStart(
          paths: paths,
          assets: assets,
          appBuild: 1,
          interpreter: (_) async => ++calls == 1 ? throw error : interpreter,
          now: () => 1000,
          connect: openDirect,
          appUserVersion: 1,
          steps: const {},
          packKeys: [key],
        );
        final session = ((await start.run()) as StartReady).session;
        addTearDown(session.close);
        expect((calls, session.pack.edition), (2, '2026-11-02'));
        expect(packFolders(), ['2026-11-02', '2027-01-01'], reason: '지우지 못한 판은 남아 있다');
      });
    }

    group('잠깐 읽지 못한 것으로 내려받은 판을 지우지 않는다', () {
      const tooMany = FileSystemException('열지 못함', 'master.sqlite', OSError('Too many open files', 24));
      ColdStart failing(Object error, {required int times}) {
        var calls = 0;
        return ColdStart(
          paths: paths,
          assets: assets,
          appBuild: 1,
          interpreter: (_) async => ++calls <= times ? throw error : interpreter,
          now: () => 1000,
          connect: openDirect,
          appUserVersion: 1,
          steps: const {},
          packKeys: [key],
        );
      }

      for (final (name, error) in [
        ('파일 손잡이 부족', tooMany),
        ('SQLITE_BUSY', s3.SqliteException(extendedResultCode: s3.SqlError.SQLITE_BUSY, message: 'locked')),
        ('SQLITE_CANTOPEN', s3.SqliteException(extendedResultCode: s3.SqlError.SQLITE_CANTOPEN, message: 'open')),
        ('SQLITE_IOERR', s3.SqliteException(extendedResultCode: s3.SqlError.SQLITE_IOERR | (1 << 8), message: 'read')),
      ]) {
        test('$name: 세 번 안에 읽히면 그 판을, 그래도 안 되면 앱에 든 판을 열고, 그것도 안 되면 재시도 화면이며 판은 남는다', () async {
          await installPack(paths.datasets, files, edition: '2027-01-01');
          for (final (times, edition) in [(1, '2027-01-01'), (2, '2027-01-01'), (3, '2026-11-02')]) {
            final outcome = await failing(error, times: times).run();
            final session = (outcome as StartReady).session;
            expect((session.pack.edition, session.bundledOnly), (edition, times == 3), reason: '$times번 실패');
            await session.close();
          }
          expect(
            await failing(error, times: 99).run(),
            isA<StartRetryLater>().having((s) => s.stage, 'stage', StartStage.session).having((s) => s.noSpace, 'noSpace', isFalse),
          );
          expect(packFolders(), contains('2027-01-01'));
        });
      }

      test('매니페스트를 계속 읽지 못하면 그 판을 둔 채 앱에 든 판으로 연다. 읽을 수 있게 되면 그 판으로 연다', testOn: 'posix', () async {
        await installPack(paths.datasets, files, edition: '2027-01-01');
        final manifest = File(p.join(paths.datasets.path, '2027-01-01', PackManifest.fileName));
        Process.runSync('chmod', ['000', manifest.path]);
        for (var start = 0; start < 2; start++) {
          final session = await ready();
          expect((session.pack.edition, session.bundledOnly), ('2026-11-02', true));
          session.deleteUnusedPacks();
          expect(packFolders(), ['2026-11-02', '2027-01-01'], reason: '읽지 못한 판을 첫 화면 뒤에도 지우지 않는다');
          await session.close();
        }
        Process.runSync('chmod', ['644', manifest.path]);
        final session = await ready();
        expect((session.pack.edition, session.bundledOnly), ('2027-01-01', false));
        session.deleteUnusedPacks();
        expect(packFolders(), ['2027-01-01']);
      });

      test('앱에 든 판의 폴더를 읽지 못하면 새로 복사해 연다', testOn: 'posix', () async {
        await (await ready()).close();
        Process.runSync('chmod', ['000', p.join(paths.datasets.path, '2026-11-02', PackManifest.fileName)]);
        expect((await ready()).pack.edition, '2026-11-02');
      });
    });

    // Dart는 UTF-8이 아닌 바이트도 파일 오류로 알린다. 잠깐 읽지 못한 것으로 보면 재시도 화면에서 나올 길이 없다
    group('깨진 판은 버리고 앱에 든 판으로 연다', () {
      const manifest = PackManifest.fileName, signature = '${PackManifest.fileName}.sig';
      const garbage = [0xff, 0xfe, 0x80, 0xc3, 0x28];
      for (final (name, file, bytes) in [
        ('UTF-8이 아닌 매니페스트', manifest, garbage),
        ('0으로 채워진 매니페스트', manifest, List.filled(64, 0)),
        ('빈 매니페스트', manifest, <int>[]),
        ('JSON이 잘린 매니페스트', manifest, utf8.encode('{"edition": "2027-')),
        ('칸이 없는 매니페스트', manifest, utf8.encode('{}')),
        ('UTF-8이 아닌 서명', signature, garbage),
        ('base64가 아닌 서명', signature, utf8.encode('서명이 아님')),
        ('빈 서명', signature, <int>[]),
        ('다른 내용의 서명', signature, utf8.encode(base64.encode(List.filled(64, 7)))),
      ]) {
        test(name, () async {
          await installPack(paths.datasets, files, edition: '2027-01-01');
          File(p.join(paths.datasets.path, '2027-01-01', file)).writeAsBytesSync(bytes);
          final session = await ready();
          expect((session.pack.edition, session.bundledOnly), ('2026-11-02', false));
          expect(packFolders(), ['2026-11-02']);
        });
        test('$name: 앱에 든 판의 폴더여도 새로 복사한다', () async {
          assets = MemoryAssets(files, edition: '2026-11-02', signed: true);
          await (await ready()).close();
          File(p.join(paths.datasets.path, '2026-11-02', file)).writeAsBytesSync(bytes);
          final session = await ready();
          expect(session.pack.edition, '2026-11-02');
          expect(File(session.pack.file(manifest)).readAsStringSync(), await assets.manifestText());
          expect(File(session.pack.file(signature)).readAsStringSync(), await assets.signatureText());
        });
      }

      test('번호 없는 파일 오류는 읽은 내용이 틀린 것이라 거듭하지 않고 판을 버린다', () async {
        await installPack(paths.datasets, files, edition: '2027-01-01');
        var calls = 0;
        final outcome = await ColdStart(
          paths: paths,
          assets: assets,
          appBuild: 1,
          interpreter: (_) async => ++calls == 1 ? throw const FileSystemException("Failed to decode data using encoding 'utf-8'", 'x') : interpreter,
          now: () => 1000,
          connect: openDirect,
          appUserVersion: 1,
          steps: const {},
          packKeys: [key],
        ).run();
        addTearDown((outcome as StartReady).session.close);
        expect((calls, outcome.session.pack.edition), (2, '2026-11-02'));
      });
    });

    // 크기와 헤더가 맞고 시작할 때 읽지 않는 자리라 여는 데는 문제가 없다
    group('가운데가 깨진 판', () {
      void damage(String edition) {
        final file = File(p.join(paths.datasets.path, edition, 'rail.pmtiles'));
        final bytes = file.readAsBytesSync();
        bytes[bytes.length - 1] ^= 0xff;
        file.writeAsBytesSync(bytes);
      }

      test('첫 화면 뒤에 드러나면 다음 시작이 버리고 앱에 든 판으로 연다', () async {
        await installPack(paths.datasets, files, edition: '2027-01-01');
        damage('2027-01-01');
        final session = await ready();
        expect(session.pack.edition, '2027-01-01');
        expect(await session.verifyPack(), isFalse);
        expect(File(session.pack.railTiles).existsSync(), isTrue, reason: '쓰는 중인 판은 지우지 않는다');
        await session.close();
        final next = await ready();
        expect((next.pack.edition, next.bundledOnly), ('2026-11-02', false));
        expect(packFolders(), ['2026-11-02']);
        expect(await next.verifyPack(), isTrue);
      });

      test('앱에 든 판의 폴더면 새로 복사한다', () async {
        await (await ready()).close();
        damage('2026-11-02');
        final session = await ready();
        expect(await session.verifyPack(), isFalse);
        await session.close();
        final next = await ready();
        expect(File(next.pack.railTiles).readAsBytesSync(), files['rail.pmtiles']);
        expect(await next.verifyPack(), isTrue);
      });

      test('성한 판과 이번에 읽지 못한 판에는 표시를 두지 않는다', testOn: 'posix', () async {
        final session = await ready();
        expect(await session.verifyPack(), isTrue);
        Process.runSync('chmod', ['000', session.pack.railTiles]);
        expect(await session.verifyPack(), isTrue);
        Process.runSync('chmod', ['644', session.pack.railTiles]);
        expect(File(session.pack.file(PackFolder.brokenMark)).existsSync(), isFalse);
      });
    });

    test('다시 고른 팩도 같은 예외면 분류하지 못한 예외(S9)로 알린다', () async {
      final start = ColdStart(
        paths: paths,
        assets: assets,
        appBuild: 1,
        interpreter: (_) async => throw const FormatException('읽을 수 없는 값'),
        now: () => 1000,
        connect: openDirect,
        appUserVersion: 1,
        steps: const {},
      );
      expect(
        await start.run(),
        isA<StartRetryLater>()
            .having((s) => s.stage, 'stage', StartStage.unclassified)
            .having((s) => s.reason, 'reason', contains('읽을 수 없는 값'))
            .having((s) => s.noSpace, 'noSpace', isFalse),
      );
    });

    test('쓰지 않는 판은 첫 화면 뒤에 지운다', () async {
      await installPack(paths.datasets, files, edition: '2027-01-01');
      await installPack(paths.datasets, files, edition: '2027-02-01');
      final session = await ready();
      expect(packFolders(), hasLength(2));
      session.deleteUnusedPacks();
      expect(packFolders(), ['2027-02-01']);
    });
  });

  group('캐시 키', () {
    Future<void> seed() async {
      final session = await ready();
      await session.records.apply(Change(before: const [], after: [sampleRide('r')]));
      await session.close();
    }

    test('판과 빌드가 같으면 다시 만들지 않는다', () async {
      await seed();
      interpreter.rides = 0;
      await ready();
      expect(interpreter.rides, 0);
    });

    test('앱 빌드가 바뀌면 다시 만든다', () async {
      await seed();
      interpreter.rides = 0;
      await ready(appBuild: 2);
      expect(interpreter.rides, 1);
    });

    test('판이 바뀌면 다시 만든다', () async {
      await seed();
      interpreter.rides = 0;
      await installPack(paths.datasets, files, edition: '2027-01-01');
      await ready();
      expect(interpreter.rides, 1);
    });

    test('재해석 도중 죽으면 옛 캐시와 키가 그대로다', () async {
      final first = await ready();
      await first.records.apply(
        Change(before: const [], after: [sampleRide('r'), sampleRide('s')]),
      );
      await first.close();
      final failing = _FailOnSecond();
      await expectLater(
        ColdStart(
          paths: paths,
          assets: assets,
          appBuild: 2,
          interpreter: (_) async => failing,
          now: () => 1000,
          connect: openDirect,
          appUserVersion: 1,
          steps: const {},
        ).run(),
        completion(isA<StartRetryLater>().having((s) => s.stage, 'stage', StartStage.unclassified)),
      );
      final session = await ready();
      final state = await session.db.select(session.db.cacheStateTable).getSingle();
      expect(state.appBuild, 1);
      expect(await session.db.select(session.db.rideCacheTable).get(), hasLength(2));
    });
  });

  test('세션을 닫으면 도는 일이 끝난 뒤 DB를 닫고, 두 번 닫아도 한 번이다', () async {
    final session = await ready();
    final gate = Completer<void>();
    final done = <String>[];
    // 화면과 상관없이 도는 쓰기(자동 백업, 병합). 도중에 다른 일을 더하기도 한다
    final work = session.track(gate.future.then((_) async {
      unawaited(session.track(Future<void>.delayed(const Duration(milliseconds: 20), () => SettingStore(session.db).write('theme', 'light')).then((_) => done.add('더한 일'))));
      await SettingStore(session.db).write('theme', 'dark');
      done.add('쓰기');
      return 7;
    }));
    final failing = session.track(Future<void>.delayed(Duration.zero, () => throw StateError('백업 실패')));
    expect(failing, throwsStateError, reason: '실패는 부른 쪽이 그대로 받는다');
    final closing = session.close();
    final again = session.close();
    var closed = false;
    unawaited(closing.then((_) => closed = true));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(closed, isFalse, reason: '도는 일이 남아 있다');
    gate.complete();
    expect(await work, 7);
    await closing;
    await again;
    expect(done, ['쓰기', '더한 일']);
    // 닫은 뒤 같은 파일을 다시 열어 읽는다
    final next = await ready();
    expect(await SettingStore(next.db).read('theme'), 'light');
  });

  test('OS 백업 크기는 user.sqlite와 -wal의 합이다', () async {
    expect(await paths.osBackupBytes(), 0);
    paths.support.createSync(recursive: true);
    paths.userDb.writeAsBytesSync(List.filled(300, 0));
    expect(await paths.osBackupBytes(), 300);
    File('${paths.userDb.path}-wal').writeAsBytesSync(List.filled(45, 0));
    expect(await paths.osBackupBytes(), 345);
  });

  group('user.sqlite', () {
    Future<void> seed() async {
      final session = await ready();
      await session.records.apply(Change(before: const [], after: [sampleRide('r')]));
      await session.close();
    }

    test('앱보다 새 스키마면 파일을 건드리지 않는다', () async {
      await seed();
      final db = s3.sqlite3.open(paths.userDb.path)..execute('PRAGMA user_version = 9');
      db.close();
      final before = paths.userDb.readAsBytesSync();
      final outcome = await cold().run();
      expect((outcome as StartNeedsAppUpdate).fileVersion, 9);
      expect(paths.userDb.readAsBytesSync(), before);
    });

    List<String> recordIndexNames() {
      final db = s3.sqlite3.open(paths.userDb.path, mode: s3.OpenMode.readOnly);
      final names = [
        for (final row in db.select(
          "SELECT name FROM sqlite_master WHERE type = 'index' AND tbl_name IN ('ride', 'ride_leg', 'visit') "
          "AND name NOT LIKE 'sqlite_%' ORDER BY name",
        ))
          row['name'] as String,
      ];
      db.close();
      return names;
    }

    test('새 DB에 원본 표의 인덱스가 있고 삭제한 기록 조회가 그 인덱스를 탄다', () async {
      final session = await ready();
      final plan = await session.db
          .customSelect('EXPLAIN QUERY PLAN SELECT id FROM ride WHERE deleted_at IS NOT NULL')
          .get();
      expect(plan.map((row) => row.read<String>('detail')).join(' '), contains('ride_deleted'));
      // 살아 있는 기록 조회는 삭제 표시 인덱스로 끌려가지 않는다
      final live = await session.db
          .customSelect('EXPLAIN QUERY PLAN SELECT id FROM ride WHERE deleted_at IS NULL')
          .get();
      expect(live.map((row) => row.read<String>('detail')).join(' '), isNot(contains('ride_deleted')));
      final trip = await session.db
          .customSelect("EXPLAIN QUERY PLAN SELECT id FROM ride WHERE trip_id = 't' AND deleted_at IS NULL")
          .get();
      expect(trip.map((row) => row.read<String>('detail')).join(' '), contains('ride_trip'));
      final line = await session.db.customSelect("EXPLAIN QUERY PLAN SELECT ride_id FROM ride_leg WHERE line_id = 'l'").get();
      expect(line.map((row) => row.read<String>('detail')).join(' '), contains('ride_leg_line'));
      await session.close();
      expect(recordIndexNames(), ['ride_created', 'ride_deleted', 'ride_leg_line', 'ride_trip', 'visit_node']);
    });

    test('인덱스가 없던 DB는 열 때 생기고 버전·기록·사본은 그대로다', () async {
      await seed();
      final old = s3.sqlite3.open(paths.userDb.path);
      for (final name in ['ride_created', 'ride_deleted', 'ride_leg_line', 'ride_trip', 'visit_node']) {
        old.execute('DROP INDEX $name');
      }
      old.close();
      expect(recordIndexNames(), isEmpty);
      interpreter.rides = 0;
      final session = await ready();
      expect(await session.records.ride(const RideId('r')), isNotNull);
      expect(interpreter.rides, 0, reason: '인덱스는 캐시를 다시 만들 까닭이 아니다');
      final version = await session.db.customSelect('PRAGMA user_version').getSingle();
      expect(version.read<int>('user_version'), 1);
      await session.close();
      expect(recordIndexNames(), ['ride_created', 'ride_deleted', 'ride_leg_line', 'ride_trip', 'visit_node']);
      expect(File(p.join(paths.support.path, 'user.before-1.sqlite')).existsSync(), isFalse);
      // 다시 열어도 같다
      await (await ready()).close();
      expect(recordIndexNames(), ['ride_created', 'ride_deleted', 'ride_leg_line', 'ride_trip', 'visit_node']);
    });

    test('마이그레이션은 사본을 남기고 올린다', () async {
      await seed();
      interpreter.rides = 0;
      final session = await ready(
        version: 2,
        steps: {
          1: (db, m) => db.customStatement('ALTER TABLE ride ADD COLUMN extra TEXT'),
        },
      );
      expect(await session.records.ride(const RideId('r')), isNotNull);
      expect(interpreter.rides, 1, reason: '캐시는 마이그레이션하지 않고 다시 만든다');
      final version = await session.db.customSelect('PRAGMA user_version').getSingle();
      expect(version.read<int>('user_version'), 2);
      expect(File(p.join(paths.support.path, 'user.before-1.sqlite')).existsSync(), isTrue);
      expect(await session.db.select(session.db.rideCacheTable).get(), hasLength(1));
    });

    test('마이그레이션이 실패하면 파일을 그대로 두고 고침 릴리스가 다시 올린다', () async {
      await seed();
      Future<void> broken(UserDb db, Migrator m) async {
        await db.customStatement('ALTER TABLE ride ADD COLUMN extra TEXT');
        throw StateError('버그');
      }

      final outcome = await cold(version: 2, steps: {1: broken}).run();
      expect(outcome, isA<StartRetryLater>());
      expect(paths.userDb.existsSync(), isTrue);

      final session = await ready(
        version: 2,
        steps: {1: (db, m) => db.customStatement('ALTER TABLE ride ADD COLUMN extra TEXT')},
      );
      expect(await session.records.ride(const RideId('r')), isNotNull);
    });

    test('마이그레이션 직후 죽어도 다음 시작이 같은 단계를 다시 돌리지 않는다', () async {
      await seed();
      Future<void> addColumn(UserDb db, Migrator m) =>
          db.customStatement('ALTER TABLE ride ADD COLUMN extra TEXT');

      // 드리프트가 버전을 쓰기 직전에 죽는다.
      final crashing = _DiesBeforeVersionWrite(
        openDirect(paths.userDb),
        version: 2,
        steps: {1: addColumn},
      );
      await expectLater(crashing.customSelect('SELECT 1').get(), throwsStateError);
      await crashing.close();

      final session = await ready(version: 2, steps: {1: addColumn});
      expect(await session.records.ride(const RideId('r')), isNotNull);
    });

    test('사본 임시 파일이 남아 있어도 재시도가 막히지 않는다', () async {
      await seed();
      // 실제 잔여물은 만들다 만 DB 파일이다.
      paths.userDb.copySync(p.join(paths.support.path, 'user.before-1.sqlite.tmp'));
      final session = await ready(
        version: 2,
        steps: {1: (db, m) => db.customStatement('ALTER TABLE ride ADD COLUMN extra TEXT')},
      );
      expect(await session.records.ride(const RideId('r')), isNotNull);
    });

    test('손상된 파일은 -wal까지 격리하고 빈 DB로 넘어가지 않는다', () async {
      await seed();
      paths.userDb.writeAsBytesSync(Uint8List.fromList(List.filled(8192, 7)));
      File('${paths.userDb.path}-wal').writeAsStringSync('wal');

      final first = await cold().run();
      expect(first, isA<StartRestoreOnly>());
      expect(paths.userDb.existsSync(), isFalse);
      final moved = (first as StartRestoreOnly).quarantined.map((f) => p.basename(f.path));
      expect(moved, containsAll(['user.sqlite', 'user.sqlite-wal']));

      expect(await cold().run(), isA<StartRestoreOnly>());
      expect(paths.userDb.existsSync(), isFalse);
    });

    test('데이터 페이지만 손상돼도 격리로 간다', () async {
      final session = await ready();
      for (var i = 0; i < 400; i++) {
        await session.records.apply(Change(before: const [], after: [sampleRide('r$i')]));
      }
      await session.checkpoint();
      await session.close();
      final bytes = paths.userDb.readAsBytesSync();
      const page = 4096;
      final pages = bytes.length ~/ page;
      expect(pages, greaterThan(20));
      // 첫 페이지와 스키마는 멀쩡하다
      for (var at = page * (pages ~/ 2); at < page * (pages - 2); at++) {
        bytes[at] = 0xA5;
      }
      paths.userDb.writeAsBytesSync(bytes);

      final outcome = await cold().run();
      expect(outcome, isA<StartRestoreOnly>());
      expect(paths.userDb.existsSync(), isFalse);
    });

    test('기록이 멀쩡한데 판을 읽다 손상을 만나면 판만 다시 고른다', () async {
      await seed();
      var calls = 0;
      final start = ColdStart(
        paths: paths,
        assets: assets,
        appBuild: 1,
        interpreter: (_) async {
          if (++calls == 1) throw s3.SqliteException(extendedResultCode: 11, message: 'malformed');
          return interpreter;
        },
        now: () => 1000,
        connect: openDirect,
        appUserVersion: 1,
        steps: const {},
      );
      final outcome = await start.run();
      expect(outcome, isA<StartReady>());
      addTearDown((outcome as StartReady).session.close);
      expect(calls, 2);
      expect(paths.userDb.existsSync(), isTrue);
      expect(paths.quarantine.existsSync(), isFalse);
    });

    test('다시 고른 판도 읽지 못해도 멀쩡한 기록을 격리하지 않는다', () async {
      await seed();
      final broken = ColdStart(
        paths: paths,
        assets: assets,
        appBuild: 1,
        interpreter: (_) async =>
            throw s3.SqliteException(extendedResultCode: 11, message: 'malformed'),
        now: () => 1000,
        connect: openDirect,
        appUserVersion: 1,
        steps: const {},
      );
      expect(await broken.run(), isA<StartRetryLater>());
      expect(paths.userDb.existsSync(), isTrue);
    });

    test('세션을 여는 도중 기록 DB가 깨졌으면 격리로 간다', () async {
      await seed();
      final broken = ColdStart(
        paths: paths,
        assets: assets,
        appBuild: 1,
        interpreter: (_) async {
          // 열린 뒤에 드러난 손상을 만든다
          final bytes = paths.userDb.readAsBytesSync();
          for (var at = 4096; at < bytes.length; at++) {
            bytes[at] = 0xff;
          }
          paths.userDb.writeAsBytesSync(bytes);
          throw s3.SqliteException(extendedResultCode: 11, message: 'malformed');
        },
        now: () => 1000,
        connect: openDirect,
        appUserVersion: 1,
        steps: const {},
      );
      expect(await broken.run(), isA<StartRestoreOnly>());
      expect(paths.userDb.existsSync(), isFalse);
    });

    // 팩과 선로망을 읽은 뒤(캐시를 다시 만드는 단계)에 드러난 손상도 같은 길이다. 위 시험은 선로망을 읽는 단계만 본다
    // (변이 시험 「세션 중 손상은 격리」가 이 단계에서 살아남았다, 10회차)
    test('캐시를 다시 만드는 도중 기록 DB가 깨졌으면 격리로 간다', () async {
      await seed();
      final broken = ColdStart(
        paths: paths,
        assets: assets,
        // 빌드가 달라 캐시를 다시 만든다. 선로망은 읽혔고 기록 표를 읽는 것은 그 단계가 처음이다
        appBuild: 2,
        interpreter: (_) async {
          final bytes = paths.userDb.readAsBytesSync();
          for (var at = 4096; at < bytes.length; at++) {
            bytes[at] = 0xff;
          }
          paths.userDb.writeAsBytesSync(bytes);
          return interpreter;
        },
        now: () => 1000,
        connect: openDirect,
        appUserVersion: 1,
        steps: const {},
      );
      expect(await broken.run(), isA<StartRestoreOnly>());
      expect(paths.userDb.existsSync(), isFalse);
    });

    test('캐시를 다시 만드는 도중 손상을 만나도 기록이 멀쩡하면 격리하지 않는다', () async {
      await seed();
      final broken = ColdStart(
        paths: paths,
        assets: assets,
        appBuild: 2,
        // 해석 결과가 달라져 바뀐 기록 보고를 쓴다. 그 자리가 시각을 묻는다
        interpreter: (_) async => const _AllErrors(),
        now: () => throw s3.SqliteException(extendedResultCode: 11, message: 'malformed'),
        connect: openDirect,
        appUserVersion: 1,
        steps: const {},
      );
      expect(await broken.run(), isA<StartRetryLater>());
      expect(paths.userDb.existsSync(), isTrue);
      expect(paths.quarantine.existsSync(), isFalse);
    });

    // 판이 바뀐 직후라 잠김이 가장 잦은 단계다. 앞의 단계와 같이 다시 해 보고, 그래도 안 되면 재시도 화면이다
    test('캐시를 다시 만드는 도중 잠깐 읽지 못하면 다시 해 보고, 계속되면 재시도 화면이다', () async {
      await seed();
      for (final (name, error) in <(String, Object)>[
        ('SQLITE_BUSY', s3.SqliteException(extendedResultCode: s3.SqlError.SQLITE_BUSY, message: 'locked')),
        ('파일 손잡이 부족', const FileSystemException('열지 못함', 'user.sqlite', OSError('Too many open files', 24))),
      ]) {
        for (final (times, retried) in [(1, true), (99, false)]) {
          var calls = 0;
          final outcome = await ColdStart(
            paths: paths,
            assets: assets,
            appBuild: 2,
            interpreter: (_) async => const _AllErrors(),
            now: () => ++calls <= times ? throw error : 1000,
            connect: openDirect,
            appUserVersion: 1,
            steps: const {},
          ).run();
          if (retried) {
            expect(outcome, isA<StartReady>(), reason: '$name $times번');
            // 다음 바퀴도 다시 만들게 옛 해석과 옛 빌드로 되돌린다
            await (outcome as StartReady).session.close();
            await (await ready()).close();
          } else {
            expect(outcome, isA<StartRetryLater>().having((s) => s.stage, 'stage', StartStage.session), reason: '$name $times번');
          }
          expect(calls, greaterThan(1), reason: name);
        }
      }
      expect(paths.quarantine.existsSync(), isFalse);
      expect(await (await ready()).records.ride(const RideId('r')), isNotNull);
    });

    // 손상은 팩에서 왔는데 기록 파일을 마침 열지 못한 때다. 열지 못한 것은 손상이 아니라 재시도다
    test('세션을 여는 도중 손상을 만나도 기록 파일을 잠깐 열지 못한 것뿐이면 격리하지 않는다', () async {
      await seed();
      void mode(String bits) => Process.runSync('chmod', [bits, paths.userDb.path]);
      addTearDown(() => paths.userDb.existsSync() ? mode('600') : null);
      ColdStart broken({required int appBuild, required Future<RecordInterpreter> Function() read}) => ColdStart(
            paths: paths,
            assets: assets,
            appBuild: appBuild,
            interpreter: (_) => read(),
            now: () => throw s3.SqliteException(extendedResultCode: 11, message: 'malformed'),
            connect: openDirect,
            appUserVersion: 1,
            steps: const {},
          );
      // 선로망을 읽는 단계
      final reading = await broken(
        appBuild: 1,
        read: () async {
          mode('000');
          throw s3.SqliteException(extendedResultCode: 11, message: 'malformed');
        },
      ).run();
      expect(reading, isA<StartRetryLater>().having((s) => s.stage, 'stage', StartStage.userFile));
      mode('600');
      // 캐시를 다시 만드는 단계
      final rebuilding = await broken(
        appBuild: 2,
        read: () async {
          mode('000');
          return const _AllErrors();
        },
      ).run();
      expect(rebuilding, isA<StartRetryLater>().having((s) => s.stage, 'stage', StartStage.userFile));
      mode('600');
      expect(paths.quarantine.existsSync(), isFalse);
      expect(await (await ready()).records.ride(const RideId('r')), isNotNull);
    }, testOn: 'posix');

    test('스키마의 이름이 UTF-8이 아니게 깨져도 손상이라 격리하고, 내보내기는 본체 사본이라도 준다', () async {
      await seed();
      final db = s3.sqlite3.open(paths.userDb.path);
      db.execute('PRAGMA wal_checkpoint(TRUNCATE)');
      db.execute('PRAGMA journal_mode = DELETE');
      db.close();
      final bytes = paths.userDb.readAsBytesSync();
      final rows = 'tablevisitvisit'.allMatches(latin1.decode(bytes)).toList();
      expect(rows, isNotEmpty);
      for (final row in rows) {
        bytes.fillRange(row.start + 5, row.start + 45, 0xFF);
      }
      paths.userDb.writeAsBytesSync(bytes, flush: true);

      expect(UserDbFile(paths.userDb, quarantine: paths.quarantine).probe(), isA<UserDbCorrupt>());
      final got = await rescueExport(paths: paths, edition: 'e', appBuild: 1, now: 6, appUserVersion: 1, steps: const {});
      expect(got, isA<RescueDatabase>());
      expect(await cold().run(), isA<StartRestoreOnly>());
      expect(paths.quarantine.existsSync(), isTrue);
    });

    // 첫 생성의 `PRAGMA journal_mode = WAL`은 롤백 저널로 첫 페이지를 쓴다. 그 사이에 죽으면 저널이 남고, 읽기 전용 연결은 되돌리지 못한다
    test('첫 생성 도중 죽어 롤백 저널이 남아도 다음 시작이 되돌리고 연다', () async {
      paths.support.createSync(recursive: true);
      final making = s3.sqlite3.open(paths.userDb.path);
      making.execute('PRAGMA journal_mode = DELETE');
      making.execute('PRAGMA cache_size = 1');
      making.execute('CREATE TABLE seed (a TEXT)');
      making.execute('BEGIN IMMEDIATE');
      for (var i = 0; i < 200; i++) {
        making.execute("INSERT INTO seed VALUES (hex(randomblob(500)))");
      }
      final journal = File('${paths.userDb.path}-journal');
      expect(journal.lengthSync(), greaterThan(0));
      final (body, hot) = (paths.userDb.readAsBytesSync(), journal.readAsBytesSync());
      making.execute('ROLLBACK');
      making.close();
      paths.userDb.writeAsBytesSync(body, flush: true);
      journal.writeAsBytesSync(hot, flush: true);

      expect(UserDbFile(paths.userDb, quarantine: paths.quarantine).probe(), isA<UserDbReadable>());
      expect(journal.existsSync(), isFalse);
      final back = s3.sqlite3.open(paths.userDb.path, mode: s3.OpenMode.readOnly);
      addTearDown(back.close);
      expect(back.select('SELECT count(*) AS n FROM seed').single['n'], 0, reason: '끝나지 않은 쓰기는 없던 일이다');
    });

    test('격리는 -wal을 본체보다 먼저 옮긴다', () {
      expect(UserDbFile.sidecars.first, '-wal');
      expect(UserDbFile.sidecars.last, '');
    });

    test('검사는 체크포인트 안 된 행을 건드리지 않는다', () async {
      final session = await ready();
      await session.records.apply(Change(before: const [], after: [sampleRide('r')]));
      // 닫지 않고 복사해 강제 종료 직후의 파일을 만든다.
      final crashed = Directory(p.join(support.path, 'crashed'))..createSync();
      final copy = File(p.join(crashed.path, 'user.sqlite'));
      paths.userDb.copySync(copy.path);
      final wal = File('${paths.userDb.path}-wal');
      expect(wal.lengthSync(), greaterThan(0));
      final copiedWal = wal.copySync('${copy.path}-wal');

      final file = UserDbFile(copy, quarantine: Directory(p.join(crashed.path, 'q')));
      expect(file.probe(), isA<UserDbReadable>());
      expect(copiedWal.existsSync(), isTrue);

      final db = s3.sqlite3.open(copy.path);
      expect(db.select('SELECT count(*) AS n FROM ride').single['n'], 1);
      db.close();
    });

    group('복원 전용', () {
      Future<void> corrupt() async {
        await seed();
        paths.userDb.writeAsBytesSync(Uint8List.fromList(List.filled(8192, 7)));
        expect(await cold().run(), isA<StartRestoreOnly>());
      }

      test('화면을 닫으면 보통 길로 돌아가고 격리 파일은 남는다', () async {
        await corrupt();
        final outcome = await cold().run(restoring: true);
        final session = (outcome as StartReady).session;
        addTearDown(session.close);
        expect(session.quarantined.map((f) => p.basename(f.path)), contains('user.sqlite'));
        expect(session.openQuarantine.single.files.map((f) => p.basename(f.path)), contains('user.sqlite'));
        expect(session.closedQuarantine, isEmpty);
        session.closeQuarantine();
        expect(session.quarantined, isEmpty);
        expect(session.openQuarantine, isEmpty);
        // 닫은 시각은 표식 파일로 남는다. 닫은 뒤 180일 동안 살리기·내보내기를 할 수 있다
        expect(session.closedQuarantine.single.closedAt, 1000);
        expect(session.dropExpiredQuarantine(), 0);
        await session.close();

        final next = await cold().run();
        expect(next, isA<StartReady>());
        await (next as StartReady).session.close();
        final kept = paths.quarantine
            .listSync(recursive: true)
            .whereType<File>()
            .map((f) => p.basename(f.path));
        expect(kept, contains('user.sqlite'));
      });

      test('닫기 전에 죽으면 복원한 내용을 지키고 다시 복원 화면이다', () async {
        await corrupt();
        final outcome = await cold().run(restoring: true);
        final session = (outcome as StartReady).session;
        await session.records.apply(Change(before: const [], after: [sampleRide('복원')]));
        await session.close();

        expect(await cold().run(), isA<StartRestoreOnly>());
        final again = (await cold().run(restoring: true)) as StartReady;
        addTearDown(again.session.close);
        expect(await again.session.records.allRides(), hasLength(1));
      });

      test('복원 세션의 새 DB가 다시 손상되어도 먼저 격리한 파일과 함께 남는다', () async {
        await corrupt();
        final first = (await cold().run(restoring: true)) as StartReady;
        await first.session.close();
        paths.userDb.writeAsBytesSync(Uint8List.fromList(List.filled(8192, 9)));
        for (final suffix in ['-wal', '-shm']) {
          final part = File('${paths.userDb.path}$suffix');
          if (part.existsSync()) part.deleteSync();
        }
        final second = await cold().run(restoring: true);
        final session = (second as StartReady).session;
        addTearDown(session.close);
        final moved = session.quarantined.where((f) => p.basename(f.path) == 'user.sqlite');
        expect(moved, hasLength(2));
      });
    });

    test('사본은 마지막 마이그레이션의 것만 남긴다', () async {
      await seed();
      File('${paths.support.path}/user.before-0.sqlite').writeAsStringSync('옛 사본');
      final session = await ready(
        version: 2,
        steps: {1: (db, m) async => db.customStatement('CREATE TABLE extra(a)')},
      );
      expect(session.db, isNotNull);
      final copies = paths.support
          .listSync()
          .map((e) => p.basename(e.path))
          .where((name) => name.startsWith('user.before-'));
      expect(copies, ['user.before-1.sqlite']);
    });

    test('공간이 모자라 팩을 복사하지 못하면 공간 부족으로 알린다', () async {
      assets.failure = const FileSystemException('쓰기 실패', 'x', OSError('No space', 28));
      final outcome = await cold().run();
      expect((outcome as StartRetryLater).noSpace, isTrue);
      assets.failure = null;
      final session = await ready();
      expect(session.pack.edition, '2026-11-02');
    });

    test('Android의 할당량 초과도 공간 부족이다', () async {
      assets.failure = const FileSystemException('쓰기 실패', 'x', OSError('Quota', 122));
      expect(((await cold().run()) as StartRetryLater).noSpace, isTrue);
    });

    test('백그라운드 연결의 SQLITE_FULL도 공간 부족이다', () async {
      final outcome = await ColdStart(
        paths: paths,
        assets: assets,
        appBuild: 1,
        interpreter: (db) async {
          await db.customStatement('PRAGMA max_page_count = 1');
          await db.customStatement('CREATE TABLE full_test (a TEXT)');
          throw StateError('공간이 남았다');
        },
        now: () => 1000,
        appUserVersion: 1,
        steps: const {},
      ).run();
      expect((outcome as StartRetryLater).noSpace, isTrue);
    });

    // 트랜잭션 안의 SQLITE_FULL은 SQLite가 스스로 되돌린다. 드리프트의 ROLLBACK까지 실패해 처음 오류가 한 겹 더 싸인다
    for (final (name, connect) in [('백그라운드', openBackground), ('직접', openDirect)]) {
      test('캐시를 다시 만드는 도중의 SQLITE_FULL도 공간 부족이다 ($name 연결)', () async {
        final session = await ready();
        await session.records.apply(Change(before: const [], after: [for (var i = 0; i < 1500; i++) sampleRide('r$i')]));
        await session.close();
        final outcome = await ColdStart(
          paths: paths,
          assets: assets,
          appBuild: 2,
          interpreter: (db) async {
            final pages = (await db.customSelect('PRAGMA page_count').getSingle()).read<int>('page_count');
            await db.customStatement('PRAGMA max_page_count = ${pages + 1}');
            return const _LongLegs();
          },
          now: () => 1000,
          connect: connect,
          appUserVersion: 1,
          steps: const {},
        ).run();
        expect(outcome, isA<StartRetryLater>().having((s) => s.noSpace, 'noSpace', isTrue).having((s) => s.stage, 'stage', StartStage.session));
      });
    }

    // 기록 파일을 들여다보는 단계. 롤백 저널을 되돌리려고 쓰다가 공간이 모자랄 수 있다
    for (final (name, error, noSpace) in [
      ('ENOSPC', const FileSystemException('쓰기 실패', 'x', OSError('No space', 28)), true),
      ('SQLITE_FULL', s3.SqliteException(extendedResultCode: s3.SqlError.SQLITE_FULL, message: 'database or disk is full'), true),
      ('권한', const FileSystemException('읽기 실패', 'x', OSError('Denied', 13)), false),
      ('SQLITE_CANTOPEN', s3.SqliteException(extendedResultCode: s3.SqlError.SQLITE_CANTOPEN, message: 'unable to open'), false),
    ]) {
      test('기록 파일을 들여다보다 난 $name 오류: 공간 부족 $noSpace', () async {
        await seed();
        final journal = '${paths.userDb.path}-journal';
        await IOOverrides.runZoned(() async {
          final probe = UserDbFile(paths.userDb, quarantine: paths.quarantine).probe();
          expect(probe, isA<UserDbUnavailable>().having((p) => p.noSpace, 'noSpace', noSpace));
          final outcome = await cold().run();
          expect(outcome, isA<StartRetryLater>().having((s) => s.stage, 'stage', StartStage.userFile).having((s) => s.noSpace, 'noSpace', noSpace));
        }, createFile: (path) {
          final file = Zone.root.run(() => File(path));
          return path == journal ? _FailingFile(file, error) : file;
        });
        expect(paths.userDb.existsSync(), isTrue);
        expect(await (await ready()).records.ride(const RideId('r')), isNotNull);
      });
    }

    test('마이그레이션 전 사본을 만들다 실패하면 쓰다 만 임시 파일을 남기지 않는다', () async {
      final session = await ready();
      for (var i = 0; i < 400; i++) {
        await session.records.apply(Change(before: const [], after: [sampleRide('r$i')]));
      }
      await session.checkpoint();
      await session.close();
      // 뒤쪽 페이지만 망가뜨려 사본을 쓰는 도중에 실패하게 한다
      final bytes = paths.userDb.readAsBytesSync();
      final from = bytes.length ~/ 2 ~/ 4096 * 4096;
      bytes.fillRange(from, bytes.length, 0x5A);
      paths.userDb.writeAsBytesSync(bytes);
      final file = UserDbFile(paths.userDb, quarantine: paths.quarantine);
      expect(() => file.copyBeforeMigration(1), throwsA(isA<s3.SqliteException>()));
      expect([for (final entry in paths.support.listSync()) p.basename(entry.path)].where((name) => name.startsWith('user.before-')), isEmpty);
    });

    test('공간 때문이 아닌 파일 오류는 공간 부족이라 하지 않는다', () async {
      assets.failure = const FileSystemException('쓰기 실패', 'x', OSError('Denied', 13));
      final outcome = await cold().run();
      expect(outcome, isA<StartRetryLater>().having((s) => s.stage, 'stage', StartStage.pack).having((s) => s.noSpace, 'noSpace', isFalse));
    });

    test('재설치 뒤 빈 폴더는 새 DB로 시작한다', () async {
      await seed();
      paths.support.deleteSync(recursive: true);
      final session = await ready();
      expect(await session.records.allRides(), isEmpty);
    });
  });

  group('시작 예외 복구 S9 (ARCHITECTURE §3.6)', () {
    test('팩을 고르다 예외가 나면 판 폴더를 한 번 모두 비우고 다시 고른다', () async {
      await installPack(paths.datasets, files, edition: '2026-01-01');
      final once = _FailOnce(assets);
      final outcome = await ColdStart(
        paths: paths,
        assets: once,
        appBuild: 1,
        interpreter: (_) async => interpreter,
        now: () => 1000,
        connect: openDirect,
        appUserVersion: 1,
        steps: const {},
        packKeys: [key],
      ).run();
      addTearDown((outcome as StartReady).session.close);
      expect(once.failures, 1);
      expect(outcome.session.pack.edition, '2026-11-02');
      expect(packFolders(), ['2026-11-02'], reason: '옛 판 폴더는 비우기에서 지워졌다');
    });

    test('비우기는 임시 폴더만 남긴다', () async {
      await installPack(paths.datasets, files, edition: '2027-01-01');
      Directory(p.join(paths.datasets.path, '.tmp-2027-02-01')).createSync();
      PackFolder(paths.datasets, assets: assets, appBuild: 1).discardAll();
      expect(packFolders(), ['.tmp-2027-02-01']);
      PackFolder(Directory(p.join(support.path, 'none')), assets: assets, appBuild: 1).discardAll();
    });

    test('기록 파일 내보내기: 체크포인트 전 -wal의 기록까지 백업 JSON으로, 판은 앱 자산의 판으로 적는다', () async {
      final session = await ready();
      await session.records.apply(Change(before: const [], after: [sampleRide('r1'), sampleRide('r2', deletedAt: 900)]));
      await SettingStore(session.db).write('theme', 'dark');
      expect(File('${paths.userDb.path}-wal').existsSync(), isTrue, reason: '세션이 열린 채라 기록이 -wal에 있다');
      final before = paths.userDb.readAsBytesSync();
      final got = await rescueExport(paths: paths, edition: '2026-11-02', appBuild: 7, now: 4242, appUserVersion: 1, steps: const {});
      expect(got, isA<RescueBackup>());
      final backup = got! as RescueBackup;
      expect(backup.name, 'noriori-4242.json');
      expect(backup.rides, 2);
      expect(backup.unreadable, isEmpty);
      final decoded = BackupFile.decode(utf8.decode(backup.bytes));
      expect(decoded.header.edition, '2026-11-02');
      expect(decoded.header.appBuild, 7);
      expect(decoded.contents.rides.map((r) => r.id), unorderedEquals(['r1', 'r2']));
      expect(decoded.contents.settings['theme'], 'dark');
      expect(paths.userDb.readAsBytesSync(), before, reason: '원본은 고치지 않는다');
      // 복원 판정은 판을 보지 않는다: 지금 팩보다 높거나 낮은 판을 적은 파일도 같은 길이다
      for (final edition in ['2026-11-02', '2099-01-01', '2000-01-01', '']) {
        final header = BackupHeader(userVersion: 1, edition: edition, appBuild: 7, exportedAt: 1);
        expect(restorePath(header: header, appVersion: 1), RestorePath.direct, reason: edition);
        expect(BackupFile.decodeHeader(BackupFile(header: header, contents: decoded.contents).encode()).edition, edition);
      }
    });

    test('기록 파일 내보내기: 옛 스키마의 파일은 백업과 같은 단계로 올려 적는다', () async {
      final session = await ready();
      await session.records.apply(Change(before: const [], after: [sampleRide('r1')]));
      await session.close();
      final got = await rescueExport(
        paths: paths,
        edition: 'e',
        appBuild: 1,
        now: 5,
        appUserVersion: 2,
        steps: {
          1: (tables) => {
                ...tables,
                'setting': [...?tables['setting'] as List<Object?>?, {'key': 'upgraded', 'value': '1'}],
              },
        },
      ) as RescueBackup;
      final decoded = BackupFile.decode(utf8.decode(got.bytes));
      expect(decoded.header.userVersion, 2);
      expect(decoded.contents.settings['upgraded'], '1');
      expect(decoded.contents.rides.single.id, 'r1');
    });

    test('기록 파일 내보내기: 앱보다 새 스키마면 JSON 대신 -wal을 합친 본체 사본이다', () async {
      final session = await ready();
      await session.records.apply(Change(before: const [], after: [sampleRide('r1')]));
      await session.close();
      final raw = s3.sqlite3.open(paths.userDb.path);
      raw.execute('PRAGMA user_version = 99');
      raw.close();
      final got = await rescueExport(paths: paths, edition: 'e', appBuild: 1, now: 6, appUserVersion: 1, steps: const {});
      expect(got, isA<RescueDatabase>());
      final copy = got! as RescueDatabase;
      expect(copy.name, 'noriori-6.sqlite');
      final out = File(p.join(support.path, 'out.sqlite'))..writeAsBytesSync(copy.bytes);
      final db = s3.sqlite3.open(out.path, mode: s3.OpenMode.readOnly);
      addTearDown(db.close);
      expect(db.select('SELECT id FROM ride').map((row) => row['id']), ['r1']);
    });

    test('기록 파일 내보내기: 공간이 모자라면 사본 없이 원본을 넘기고, 파일이 없으면 아무것도 없다', () async {
      expect(await rescueExport(paths: paths, edition: 'e', appBuild: 1, now: 1), isNull);
      final session = await ready();
      await session.records.apply(Change(before: const [], after: [sampleRide('r1')]));
      final got = await rescueExport(paths: paths, edition: 'e', appBuild: 1, now: 1, noSpace: true);
      expect(got, isA<RescueOriginal>());
      expect((got! as RescueOriginal).files.map((f) => p.basename(f.path)), ['user.sqlite', 'user.sqlite-wal']);
    });
  });

  group('내려받은 판의 서명 (ARCHITECTURE §4.5 P1)', () {
    test('앱 자산과 다른 판은 서명이 없으면 고르지 않고 지운다', () async {
      await installPack(paths.datasets, files, edition: '2027-01-01', signed: false);
      expect((await ready()).pack.edition, '2026-11-02');
      expect(packFolders(), ['2026-11-02']);
    });

    test('확인할 공개 키가 없으면 서명이 있어도 내려받은 판은 고르지 않는다', () async {
      await installPack(paths.datasets, files, edition: '2027-01-01');
      final outcome = await ColdStart(
        paths: paths,
        assets: assets,
        appBuild: 1,
        interpreter: (_) async => interpreter,
        now: () => 1000,
        connect: openDirect,
        appUserVersion: 1,
        steps: const {},
        packKeys: const [],
      ).run();
      addTearDown((outcome as StartReady).session.close);
      expect(outcome.session.pack.edition, '2026-11-02');
    });

    test('맞는 서명의 내려받은 판은 고른다', () async {
      await installPack(paths.datasets, files, edition: '2027-01-01');
      expect((await ready()).pack.edition, '2027-01-01');
    });

    test('받아 두고 아직 쓰지 않은 판을 찾는다. 다음 시작이 고를 판과 같은 검사를 본다', () async {
      Future<String?> waiting({String current = '2026-11-02', int appBuild = 1, List<String>? keys}) =>
          waitingEdition(paths.datasets, current: current, appBuild: appBuild, publicKeys: keys ?? [key]);
      expect(await waiting(), isNull, reason: '폴더가 없다');
      await installPack(paths.datasets, files, edition: '2027-01-01');
      expect(await waiting(), '2027-01-01');
      expect(await waiting(current: '2027-01-01'), isNull, reason: '이미 쓰는 판이다');
      expect(await waiting(keys: const []), isNull, reason: '확인할 키가 없다');
      // 서명 없는 판, 더 새 앱을 요구하는 판, 다른 스키마의 판은 기다리는 판이 아니다
      await installPack(paths.datasets, files, edition: '2027-02-01', signed: false);
      await installPack(paths.datasets, files, edition: '2027-03-01', minAppBuild: 99);
      await installPack(paths.datasets, files, edition: '2027-04-01', schema: packSchemaVersion + 1);
      expect(await waiting(), '2027-01-01');
      await installPack(paths.datasets, files, edition: '2027-05-01');
      expect(await waiting(), '2027-05-01', reason: '가장 높은 판이다');
      File(p.join(paths.datasets.path, '2027-05-01', 'rail.pmtiles')).writeAsBytesSync(const [1, 2, 3]);
      expect(await waiting(), '2027-01-01', reason: '잘린 판은 건너뛴다');
      expect(packFolders(), hasLength(5), reason: '찾기만 하고 지우지 않는다');
      expect((await ready()).pack.edition, '2027-01-01', reason: '다음 시작이 고르는 판과 같다');
    });

    test('서명 없는 앱 자산 판의 사본은 그대로 쓴다(CI의 IPA)', () async {
      await (await ready()).close();
      final marker = File(p.join(paths.datasets.path, '2026-11-02', 'kept'))..writeAsStringSync('x');
      expect((await ready()).pack.edition, '2026-11-02');
      expect(marker.existsSync(), isTrue, reason: '다시 복사하지 않았다');
    });

    test('서명이 있는 앱 자산 판과 같은 판 이름이라도 폴더에 서명이 빠졌으면 지우고 다시 복사한다', () async {
      assets = MemoryAssets(files, edition: '2026-11-02', signed: true);
      await installPack(paths.datasets, files, edition: '2026-11-02', signed: false);
      // 크기와 헤더는 유지한 채 본문만 바꾼 타일 파일: 서명 없이 같은 판 이름만으로 통과하면 안 된다
      final tampered = Uint8List.fromList(files['rail.pmtiles']!)..[files['rail.pmtiles']!.length - 1] ^= 0xff;
      File(p.join(paths.datasets.path, '2026-11-02', 'rail.pmtiles')).writeAsBytesSync(tampered);
      final session = await ready();
      expect(session.pack.edition, '2026-11-02');
      expect(File(session.pack.railTiles).readAsBytesSync(), files['rail.pmtiles']);
      expect(File(session.pack.file('manifest.json.sig')).existsSync(), isTrue);
    });

    test('같은 판 이름 폴더가 최소 앱 빌드 조건으로 탈락하면 기존 폴더를 그대로 쓰지 않고 앱 자산에서 새로 복사한다', () async {
      await installPack(paths.datasets, files, edition: '2026-11-02', minAppBuild: 99, signed: false);
      final tampered = Uint8List.fromList(files['rail.pmtiles']!)..[files['rail.pmtiles']!.length - 1] ^= 0xff;
      File(p.join(paths.datasets.path, '2026-11-02', 'rail.pmtiles')).writeAsBytesSync(tampered);
      final session = await ready(appBuild: 1);
      expect(session.pack.edition, '2026-11-02');
      expect(File(session.pack.railTiles).readAsBytesSync(), files['rail.pmtiles']);
    });
  });

  test('실제 판을 붙인다', () async {
    final build = Directory(p.join('..', '..', 'build'));
    if (!File(p.join(build.path, 'master.sqlite')).existsSync()) {
      markTestSkipped('build/가 없다');
      return;
    }
    Uint8List read(String name) => File(p.join(build.path, name)).readAsBytesSync();
    final real = {for (final n in PackManifest.required) n: read(n)};
    assets = MemoryAssets(real, edition: 'real');
    // 실제 판은 자기를 읽을 수 있는 가장 낮은 앱 빌드를 적어 온다. 그보다 낮은 빌드로는 붙지 않는다
    // 최소 앱 빌드는 같은 빌드의 매니페스트 값이다. 팩 스키마를 올릴 때마다 손으로 고칠 숫자가 없다
    final manifest = jsonDecode(File(p.join(build.path, 'manifest.json')).readAsStringSync()) as Map<String, dynamic>;
    final minAppBuild = manifest['min_app_build'] as int;
    expect(await cold(appBuild: minAppBuild - 1).run(), isA<StartRetryLater>().having((s) => s.stage, 'stage', StartStage.pack));
    final session = await ready(appBuild: minAppBuild);
    final summary = await PackReader(session.db).summary();
    // 기준값은 같은 빌드의 compile.py 보고다. 판이 바뀌어도 손으로 고칠 숫자가 없다
    final report = jsonDecode(File(p.join(build.path, 'report.json')).readAsStringSync()) as Map<String, dynamic>;
    expect(summary.stations, report['public_nodes']);
    expect(summary.lines, report['lines']);
  }, timeout: const Timeout(Duration(minutes: 1)));
}

class _DiesBeforeVersionWrite extends UserDb {
  _DiesBeforeVersionWrite(super.executor, {super.version, super.steps});

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: super.migration.onCreate,
        onUpgrade: super.migration.onUpgrade,
        beforeOpen: (details) => throw StateError('종료'),
      );
}

final class _FixedManifest implements PackAssets {
  _FixedManifest(this.files, this.manifest);

  final Map<String, Uint8List> files;
  final String manifest;

  @override
  Future<Uint8List> fileBytes(String name) async => files[name]!;

  @override
  Future<String> manifestText() async => manifest;


  @override
  Future<String?> signatureText() async => null;
}

/// 두 번째 기록을 쓰다가 저장이 실패한다.
final class _AllErrors implements RecordInterpreter {
  const _AllErrors();

  @override
  RideDerived ride(Ride ride) => const RideDerived.error();

  @override
  VisitDerived visit(Visit visit) => const VisitDerived();
}

/// 기록마다 긴 구간을 적어 캐시가 옛것보다 커진다.
final class _LongLegs implements RecordInterpreter {
  const _LongLegs();

  @override
  RideDerived ride(Ride ride) => RideDerived(
        status: ResolveStatus.ok,
        edges: [for (var i = 0; i < 20; i++) EdgeHit(edge: i, legSeq: 0, unitOn: 0, unitOff: 0)],
      );

  @override
  VisitDerived visit(Visit visit) => const VisitDerived();
}

final class _FailOnSecond implements RecordInterpreter {
  int _calls = 0;

  @override
  RideDerived ride(Ride ride) =>
      ++_calls == 2 ? duplicatedLegs(ride) : const RideDerived(status: ResolveStatus.ok);

  @override
  VisitDerived visit(Visit visit) => const VisitDerived();
}

/// 첫 파일을 읽을 때 한 번만 죽는다.
final class _FailOnce implements PackAssets {
  _FailOnce(this.inner);

  final PackAssets inner;
  int failures = 0;

  @override
  Future<Uint8List> fileBytes(String name) async {
    if (failures == 0) {
      failures++;
      throw StateError('복사 중 한 번 실패');
    }
    return inner.fileBytes(name);
  }

  @override
  Future<String> manifestText() => inner.manifestText();

  @override
  Future<String?> signatureText() => inner.signatureText();
}

/// 있는지 물으면 [error]를 던지는 파일.
final class _FailingFile implements File {
  _FailingFile(this._file, this.error);

  final File _file;
  final Exception error;

  @override
  String get path => _file.path;

  @override
  bool existsSync() => throw error;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
