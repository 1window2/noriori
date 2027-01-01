import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart';
// ignore: experimental_member_use
import 'package:drift/remote.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as s3;

import '../backup/backup_folder.dart';
import '../db/connection.dart';
import '../db/user_db.dart';
import '../pack/pack_folder.dart';
import '../pack/pack_meta.dart';
import '../pack/pack_signature.dart';
import '../records/cache_rebuild.dart';
import '../records/record_store.dart';
import 'user_db_file.dart';

/// 앱 지원 폴더의 구조 (ARCHITECTURE §3.1). 절대 경로는 저장하지 않는다.
final class StorePaths {
  const StorePaths(this.support);

  final Directory support;

  File get userDb => File(p.join(support.path, 'user.sqlite'));
  Directory get datasets => Directory(p.join(support.path, 'datasets'));
  Directory get quarantine => Directory(p.join(support.path, 'quarantine'));

  /// 백업 폴더를 고르지 않은 기기가 병합 전 스냅샷을 두는 자리 (ARCHITECTURE §3.7).
  Directory get premerge => Directory(p.join(support.path, 'premerge'));

  /// OS 백업에서 뺄 폴더 (ARCHITECTURE §3.1).
  List<Directory> get outsideOsBackup => [datasets, quarantine, premerge];

  /// OS 백업에 드는 크기. `user.sqlite`와 `-wal`의 합이다 (ARCHITECTURE §3.7).
  Future<int> osBackupBytes() async {
    var total = 0;
    for (final file in [userDb, File('${userDb.path}-wal')]) {
      if (await file.exists()) total += await file.length();
    }
    return total;
  }
}

sealed class StartOutcome {
  const StartOutcome();
}

final class StartReady extends StartOutcome {
  const StartReady(this.session);

  final AppSession session;
}

/// 앱보다 새 스키마다. 파일은 건드리지 않았다.
final class StartNeedsAppUpdate extends StartOutcome {
  const StartNeedsAppUpdate(this.fileVersion);

  final int fileVersion;
}

/// 시작이 멈춘 단계 (ARCHITECTURE §3.6의 차례). 화면은 예외 원문 대신 이 분류를 짧은 코드로 보인다.
enum StartStage {
  /// `user.sqlite`를 열어 보지 못했다(권한·잠금 등. 손상은 격리로 간다).
  userFile,

  /// 스키마를 올리지 못했다. 파일은 그대로다.
  migration,

  /// 데이터 팩을 고르거나 복사하지 못했다.
  pack,

  /// 팩을 붙여 세션을 여는 중(선로망 읽기, 캐시 다시 만들기)에 멈췄다.
  session,

  /// 어느 단계로도 가르지 못한 예외(S9). 손상도 공간 부족도 아닌 오류가 그대로 올라왔다.
  unclassified,
}

/// 파일을 그대로 두었다. 다음 시작에 다시 시도한다.
final class StartRetryLater extends StartOutcome {
  const StartRetryLater(this.reason, {required this.stage, this.noSpace = false});

  /// 예외 원문. 번역되지 않은 글이라 화면은 「자세히」 안에만 둔다.
  final String reason;

  final StartStage stage;

  /// 저장 공간이 모자랐다. 화면이 공간을 확보하라고 안내한다.
  final bool noSpace;
}

/// 격리한 파일이 있다. 복원을 마칠 때까지 빈 DB로 넘어가지 않는다.
final class StartRestoreOnly extends StartOutcome {
  const StartRestoreOnly(this.quarantined);

  final List<File> quarantined;
}

/// 한 세션. 세션 안에서 데이터 팩은 바뀌지 않는다 (불변식 4).
final class AppSession {
  AppSession._(this.db, this.pack, this.records, this.appBuild, this._packs, this._file, this._paths, {required this.bundledOnly});

  final UserDb db;
  final InstalledPack pack;
  final RecordStore records;
  final int appBuild;
  final PackFolder _packs;
  final UserDbFile _file;
  final StorePaths _paths;

  /// 내려받은 판을 거듭 읽지 못해 앱에 든 판으로 열었다. 그 판은 지우지 않고 두어 다음 시작에 다시 본다.
  final bool bundledOnly;

  /// 앱 지원 폴더. 팩 내려받기가 `datasets/`와 본 최고 판 기록을 여기에 둔다.
  StorePaths get paths => _paths;

  /// 복원 전용 화면이 내보내는 파일.
  List<File> get quarantined => _file.quarantined;

  /// 아직 닫지 않은 격리 사본. 복원 전용 화면이 여기서 기록을 살린다.
  List<QuarantineCopy> get openQuarantine => _file.openCopies;

  /// 닫은 격리 사본. 설정의 데이터 화면이 살리기·내보내기·삭제를 둔다.
  List<QuarantineCopy> get closedQuarantine => _file.closedCopies;

  /// 복원을 마치고 화면을 닫았다. 파일은 지우지 않고 닫은 시각을 적는다.
  void closeQuarantine() => _file.closeQuarantine(records.now());

  void deleteClosedQuarantine(String name) => _file.deleteClosed(name);

  /// 닫은 뒤 [keepDays]일이 지난 격리 사본을 지운다.
  int dropExpiredQuarantine() => _file.dropExpiredClosed(records.now());

  /// 앱 안의 스냅샷 자리. 백업 폴더를 고르지 않았을 때 쓴다.
  LocalBackupFolder get premergeFolder => LocalBackupFolder(_paths.premerge);

  /// 6단계. 첫 화면이 뜬 뒤에 부른다.
  void deleteUnusedPacks() {
    if (!bundledOnly) _packs.deleteOthers(pack);
  }

  /// 6단계 뒤. 쓰는 판의 내용이 깨졌는지 본다. 깨졌으면 false이고, 다음 시작이 그 판을 버리고 다시 고른다.
  Future<bool> verifyPack() => _packs.verify(pack);

  /// 앱이 백그라운드로 갈 때 부른다. OS 백업이 `-wal`을 놓쳐도 본체에 들어 있게 한다.
  Future<void> checkpoint() => db.customStatement('PRAGMA wal_checkpoint(TRUNCATE)');

  /// 화면과 상관없이 도는 세션의 일(자동 백업, 삭제한 기록 정리, 병합)을 적어 둔다. [close]가 DB를 닫기 전에 이것들이 끝나기를 기다린다.
  /// 돌려주는 값은 [work] 그대로다.
  Future<T> track<T>(Future<T> work) {
    late final Future<void> done;
    done = work.then<void>((_) {}, onError: (Object _) {}).whenComplete(() => _working.remove(done));
    _working.add(done);
    return work;
  }

  final _working = <Future<void>>{};
  Future<void>? _closing;

  /// 도는 일을 기다리는 한도. 백업 폴더가 답하지 않아도 새 세션을 언제까지나 막지 않는다.
  static const drainLimit = Duration(seconds: 20);

  /// 적어 둔 일이 모두 끝나기를 기다린다. 기다리는 사이 더해진 일도 기다린다.
  Future<void> drain() async {
    while (_working.isNotEmpty) {
      await Future.wait(_working.toList());
    }
  }

  /// 도는 일이 끝난 뒤 DB를 닫는다. 두 번 불러도 한 번 닫는다.
  Future<void> close() => _closing ??= () async {
        if (_working.isNotEmpty) await drain().timeout(drainLimit, onTimeout: () {});
        await db.close();
      }();
}

/// 콜드 스타트 (ARCHITECTURE §3.6). 판단은 core가 하고 여기서는 순서대로 실행만 한다.
///
/// 어느 단계에서 죽어도 다음 시작이 처음부터 하며 결과가 같다.
final class ColdStart {
  ColdStart({
    required this.paths,
    required this.assets,
    required this.appBuild,
    required this.interpreter,
    required this.now,
    this.connect = openBackground,
    this.appUserVersion = userSchemaVersion,
    this.steps = schemaSteps,
    this.packKeys = manifestPublicKeys,
    this.retryDelay = const Duration(milliseconds: 150),
  });

  final StorePaths paths;
  final PackAssets assets;
  final int appBuild;

  /// 팩이 붙고 계약 검사를 지난 뒤에 만든다. 해석은 그 판의 선로망을 본다.
  final Future<RecordInterpreter> Function(UserDb db) interpreter;
  final int Function() now;

  /// 백그라운드 연결을 쓰지 못하는 시험에서 바꾼다.
  final QueryExecutor Function(File file, {PackDatabases? pack}) connect;

  final int appUserVersion;
  final Map<int, SchemaStep> steps;

  /// 폴더 판의 매니페스트 서명을 확인하는 공개 키 (ARCHITECTURE §4.5). 시험은 자기 키를 넣는다.
  final List<String> packKeys;

  /// 잠깐 읽지 못한 뒤 다시 해 보기까지 쉬는 시간.
  final Duration retryDelay;

  /// 잠깐 읽지 못한 것으로 보고 같은 판을 여는 횟수(처음 것을 넣은 수).
  static const _tries = 3;

  UserDb _open(QueryExecutor executor) =>
      UserDb(executor, version: appUserVersion, steps: steps);

  /// [restoring]이면 복원 전용 화면이 쓰는 세션을 연다. 격리한 파일은 그대로 둔다.
  ///
  /// 예외를 밖으로 내지 않는다: 어느 단계에도 들지 않는 예외는 S9([StartStage.unclassified])로 재시도 화면에 간다
  /// (ARCHITECTURE §3.6). 기록 파일은 그대로다.
  Future<StartOutcome> run({bool restoring = false}) async {
    try {
      return await _run(restoring: restoring);
    } on Object catch (e) {
      return StartRetryLater('$e', stage: StartStage.unclassified, noSpace: _isNoSpace(e));
    }
  }

  /// [tried]는 이 판을 잠깐 읽지 못해 이미 해 본 횟수, [bundledOnly]는 그 횟수를 다 써서 앱에 든 판만 쓰는 중이라는 표시,
  /// [stuck]은 버렸는데 지우지 못한 판의 폴더다([PackFolder.stuck]).
  Future<StartOutcome> _run({required bool restoring, bool packReplaced = false, int tried = 0, bool bundledOnly = false, Set<String> stuck = const {}}) async {
    // 잠깐 읽지 못한 것(권한, 파일 손잡이 부족, 잠김)은 판이 깨진 것이 아니다. 내려받은 새 판을 지우지 않고 몇 번 더 해 본다. 그래도 읽지 못하면 그 판은
    // 둔 채 앱에 든 판으로 연다. 앱에 든 판으로도 열지 못할 때만 재시도 화면이다: 읽지 못하는 판 하나가 앱을 영영 막지 않는다
    Future<StartOutcome> again(Object error, StartStage stage) async {
      final more = tried + 1 < _tries;
      if (!more && bundledOnly) return StartRetryLater('$error', stage: stage);
      if (more) await Future<void>.delayed(retryDelay);
      return _run(restoring: restoring, packReplaced: packReplaced, tried: more ? tried + 1 : 0, bundledOnly: bundledOnly || !more, stuck: stuck);
    }

    paths.support.createSync(recursive: true);
    final file = UserDbFile(paths.userDb, quarantine: paths.quarantine);
    final probe = file.probe();
    final action = decideUserDb(
      probe: probe,
      quarantinePresent: !restoring && file.hasQuarantine,
      appUserVersion: appUserVersion,
    );
    switch (action) {
      case UserDbAction.askAppUpdate:
        return StartNeedsAppUpdate((probe as UserDbReadable).userVersion);
      case UserDbAction.retryLater:
        final failed = probe as UserDbUnavailable;
        return StartRetryLater(failed.reason, stage: StartStage.userFile, noSpace: failed.noSpace);
      case UserDbAction.holdRestoreOnly:
        return StartRestoreOnly(file.quarantined);
      case UserDbAction.quarantine:
        file.moveToQuarantine(now());
        if (restoring) return _run(restoring: true);
        return StartRestoreOnly(file.quarantined);
      case UserDbAction.migrate:
        final failure = await _migrate(file, (probe as UserDbReadable).userVersion);
        if (failure != null) return failure;
      case UserDbAction.open:
        break;
    }
    final packs = PackFolder(paths.datasets, assets: assets, appBuild: appBuild, publicKeys: packKeys, stuck: stuck);
    final InstalledPack pack;
    try {
      pack = await packs.select(bundledOnly: bundledOnly);
    } on Object catch (e) {
      if (_isNoSpace(e)) return StartRetryLater('$e', stage: StartStage.pack, noSpace: true);
      if (_isTransient(e)) return again(e, StartStage.pack);
      // 고르다가 난 그 밖의 예외(해시 불일치, 읽을 수 없는 매니페스트 등)는 판 폴더를 한 번 모두 비우고 다시 고른다.
      // 다음 고르기는 앱 자산을 새로 복사한다. 세션 단계의 다시 고르기와 같은 표시([packReplaced])를 써 한 번만 한다
      if (!packReplaced && !bundledOnly) {
        packs.discardAll();
        return _run(restoring: restoring, packReplaced: true, tried: tried, stuck: packs.stuck);
      }
      return StartRetryLater('$e', stage: StartStage.pack);
    }
    final db = _open(connect(paths.userDb, pack: pack.databases));
    final RecordInterpreter reading;
    try {
      // 팩을 여는 단계: 계약(앱이 읽는 표·열이 다 있는가)을 한 번 보고 선로망을 읽는다
      await checkPackContract(db, appBuild: appBuild);
      reading = await interpreter(db);
    } on Object catch (e) {
      await db.close();
      if (_isNoSpace(e)) return StartRetryLater('$e', stage: StartStage.session, noSpace: true);
      // 오류만으로는 어느 파일이 깨졌는지 모른다. 기록 파일이 깨졌으면 격리다. 잠깐 열지 못한 것(권한·공간)은 손상이 아니다
      if (_isCorrupt(e) && file.probe() is UserDbCorrupt) {
        file.moveToQuarantine(now());
        return StartRestoreOnly(file.quarantined);
      }
      if (_isTransient(e)) return again(e, StartStage.session);
      // 기록이 멀쩡하면 그 팩을 한 번 버리고 다시 고른다: 폴더의 팩이 사라졌으니 앱 자산의 팩이 새로 복사된다(해시 확인).
      // 손상뿐 아니라 계약에 어긋난 팩, 읽다가 난 그 밖의 예외도 같은 길이다 (9회차 앱 점검 B06)
      if (!packReplaced) {
        packs.discard(pack);
        return _run(restoring: restoring, packReplaced: true, tried: tried, bundledOnly: bundledOnly, stuck: packs.stuck);
      }
      // 새로 복사한 앱 자산의 팩도 읽지 못했다
      if (e is PackUnavailable) return StartRetryLater('$e', stage: StartStage.pack);
      if (_isCorrupt(e)) return StartRetryLater('$e', stage: StartStage.session);
      rethrow;
    }
    try {
      final records = RecordStore(db, interpreter: reading, now: now);
      await CacheRebuild(db, records).runIfStale(edition: pack.edition, appBuild: appBuild);
      return StartReady(AppSession._(db, pack, records, appBuild, packs, file, paths, bundledOnly: bundledOnly));
    } on Object catch (e) {
      await db.close();
      if (_isNoSpace(e)) return StartRetryLater('$e', stage: StartStage.session, noSpace: true);
      if (_isCorrupt(e)) {
        if (file.probe() is UserDbCorrupt) {
          file.moveToQuarantine(now());
          return StartRestoreOnly(file.quarantined);
        }
        if (packReplaced) return StartRetryLater('$e', stage: StartStage.session);
        packs.discard(pack);
        return _run(restoring: restoring, packReplaced: true, tried: tried, bundledOnly: bundledOnly, stuck: packs.stuck);
      }
      // 판이 바뀐 직후라 잠김이 가장 잦은 자리다. 앞의 두 단계와 같이 다시 해 본다
      if (_isTransient(e)) return again(e, StartStage.session);
      rethrow;
    }
  }

  /// 팩을 붙이지 않고 연다. 마이그레이션은 사용자 스키마만 다룬다.
  Future<StartRetryLater?> _migrate(UserDbFile file, int fromVersion) async {
    try {
      file.copyBeforeMigration(fromVersion);
      final db = _open(openDirect(paths.userDb));
      try {
        await db.customSelect('SELECT 1').get();
      } finally {
        await db.close();
      }
      file.pruneCopies(keep: fromVersion);
      return null;
    } on Object catch (e) {
      return StartRetryLater('$e', stage: StartStage.migration, noSpace: _isNoSpace(e));
    }
  }

  /// 백그라운드 연결의 SQLite 오류는 드리프트가 한 번 싸서 보낸다. 공간이 모자라면 SQLite가 트랜잭션을 스스로 되돌려 드리프트의
  /// ROLLBACK까지 실패하고, 처음 오류는 [CouldNotRollBackException] 안에 든다.
  Object _cause(Object error) => switch (error) {
        DriftRemoteException(:final remoteCause) => _cause(remoteCause),
        CouldNotRollBackException(:final cause) => _cause(cause),
        _ => error,
      };

  /// 공간 부족은 파일 쪽과 SQLite 쪽 두 곳에서 온다.
  bool _isNoSpace(Object error) => switch (_cause(error)) {
        FileSystemException(:final osError?) => isNoSpaceCode(osError.errorCode),
        s3.SqliteException(:final resultCode) => resultCode == s3.SqlError.SQLITE_FULL,
        _ => false,
      };

  bool _isCorrupt(Object error) => switch (_cause(error)) {
        s3.SqliteException(:final resultCode) =>
          resultCode == s3.SqlError.SQLITE_CORRUPT || resultCode == s3.SqlError.SQLITE_NOTADB,
        _ => false,
      };

  /// 파일은 멀쩡한데 이번에 읽지 못한 오류. 다시 하면 될 수 있으므로 판을 버리는 근거가 아니다.
  bool _isTransient(Object error) => switch (_cause(error)) {
        // 운영체제가 알린 오류만이다. 번호가 없는 것은 읽은 내용이 틀린 것(깨진 글자 등)이라 다시 해도 같다
        FileSystemException(:final osError) => osError != null,
        s3.SqliteException(:final resultCode) => const {
            s3.SqlError.SQLITE_PERM,
            s3.SqlError.SQLITE_BUSY,
            s3.SqlError.SQLITE_LOCKED,
            s3.SqlError.SQLITE_NOMEM,
            s3.SqlError.SQLITE_INTERRUPT,
            s3.SqlError.SQLITE_IOERR,
            s3.SqlError.SQLITE_CANTOPEN,
          }.contains(resultCode),
        _ => false,
      };
}
