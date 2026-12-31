import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as s3;

import '../pack/pack_folder.dart' show isNoSpaceCode;

/// `user.sqlite` 파일 자체를 다루는 곳. 열어 보고, 사본을 만들고, 격리한다.
final class UserDbFile {
  const UserDbFile(this.file, {required this.quarantine});

  final File file;
  final Directory quarantine;

  static const _copyPrefix = 'user.before-';

  /// `-wal`이 먼저다. 본체를 먼저 옮긴 뒤에 죽으면 남은 `-wal`을 다음 DB가 지운다.
  static const sidecars = ['-wal', '-shm', ''];

  /// 복원을 마친 격리 파일은 이 안으로 옮겨 시작을 막지 않는다. 닫은 뒤 [keepDays]일 동안 둔다.
  Directory get _closed => Directory(p.join(quarantine.path, 'closed'));

  /// 닫은 시각을 적는 표식 파일의 끝. 파일 시각은 OS 복원에서 바뀌므로 믿지 않는다.
  static const _closedMark = '.closed';

  List<FileSystemEntity> get _open => quarantine.existsSync()
      ? [
          for (final entry in quarantine.listSync())
            if (entry.path != _closed.path) entry,
        ]
      : const [];

  bool get hasQuarantine => _open.isNotEmpty;

  // 폴더 목록 순서는 파일 시스템마다 다르다. 이름순으로 고정해 복원 화면의 순서가 기기마다 같게 한다
  List<File> get quarantined => [
        for (final entry in _open) ..._filesOf(entry),
      ]..sort((a, b) => a.path.compareTo(b.path));

  static List<File> _filesOf(FileSystemEntity entry) => [
        if (entry is Directory)
          ...entry.listSync(recursive: true).whereType<File>()
        else if (entry is File)
          entry,
      ]..sort((a, b) => a.path.compareTo(b.path));

  /// 아직 닫지 않은 격리 사본. 복원 전용 화면이 여기서 기록을 살린다.
  List<QuarantineCopy> get openCopies => [
        for (final entry in _open) QuarantineCopy(name: p.basename(entry.path), files: _filesOf(entry)),
      ]..sort((a, b) => a.name.compareTo(b.name));

  /// 닫은 격리 사본. 새로 닫은 것이 먼저다.
  List<QuarantineCopy> get closedCopies {
    if (!_closed.existsSync()) return const [];
    return [
      for (final entry in _closed.listSync())
        if (!entry.path.endsWith(_closedMark))
          QuarantineCopy(name: p.basename(entry.path), files: _filesOf(entry), closedAt: _closedAt(entry.path)),
    ]..sort((a, b) {
        final byTime = (b.closedAt ?? 0).compareTo(a.closedAt ?? 0);
        return byTime != 0 ? byTime : b.name.compareTo(a.name);
      });
  }

  int? _closedAt(String path) {
    final mark = File('$path$_closedMark');
    if (!mark.existsSync()) return null;
    try {
      final at = int.tryParse(mark.readAsStringSync().trim());
      return at == null || at < 0 ? null : at;
    } on FileSystemException {
      return null;
    }
  }

  /// 사용자가 복원을 마치고 화면을 닫았다. 다음 시작부터 보통 길로 간다.
  ///
  /// 옮긴 뒤에 닫은 시각을 표식 파일에 적는다. 그 사이에 죽어 표식이 없으면 [dropExpiredClosed]가
  /// 그때의 시각을 적는다(더 오래 두는 쪽).
  void closeQuarantine(int now) {
    _closed.createSync(recursive: true);
    for (final entry in _open) {
      final base = p.basename(entry.path);
      // 같은 이름의 닫은 사본이 있으면 덮지 않는다 (시계가 돌아간 기기)
      var name = base;
      for (var i = 1; FileSystemEntity.typeSync(p.join(_closed.path, name)) != FileSystemEntityType.notFound; i++) {
        name = '$base-$i';
      }
      entry.renameSync(p.join(_closed.path, name));
      File(p.join(_closed.path, '$name$_closedMark')).writeAsStringSync('$now', flush: true);
    }
  }

  /// 닫은 사본 하나를 지운다. 사용자가 목록에서 고른 것이다.
  void deleteClosed(String name) {
    // 이름은 목록에서 온 것만 받는다. 폴더 밖을 가리키지 못한다
    if (!closedCopies.any((copy) => copy.name == name)) return;
    final path = p.join(_closed.path, name);
    final type = FileSystemEntity.typeSync(path);
    if (type == FileSystemEntityType.directory) {
      Directory(path).deleteSync(recursive: true);
    } else if (type != FileSystemEntityType.notFound) {
      File(path).deleteSync();
    }
    final mark = File('$path$_closedMark');
    if (mark.existsSync()) mark.deleteSync();
  }

  /// 닫은 뒤 [keepDays]일이 지난 사본을 지운다. 지운 수를 돌려준다.
  ///
  /// 닫은 시각을 모르는 사본(표식을 쓰기 전에 닫은 것)은 지금 닫은 것으로 적고 둔다.
  int dropExpiredClosed(int now) {
    var dropped = 0;
    for (final copy in closedCopies) {
      final at = copy.closedAt;
      if (at == null) {
        File(p.join(_closed.path, '${copy.name}$_closedMark')).writeAsStringSync('$now', flush: true);
      } else if (isPastKeep(at, now: now)) {
        deleteClosed(copy.name);
        dropped++;
      }
    }
    return dropped;
  }

  /// 손상은 SQLite가 그렇다고 답할 때만이다. 권한이나 공간 문제로 기록을 격리하면 안 된다.
  ///
  /// 읽기 전용으로 연다. 쓰기로 열면 손상된 파일을 닫으면서 SQLite가 `-wal`을 지운다.
  /// 롤백 저널이 남아 있을 때만 먼저 되돌린다([_rollBackJournal]).
  UserDbProbe probe() {
    if (!file.existsSync()) return const UserDbAbsent();
    s3.Database? db;
    try {
      _rollBackJournal();
      db = s3.sqlite3.open(file.path, mode: s3.OpenMode.readOnly);
      final version = db.select('PRAGMA user_version').single.values.first! as int;
      db.select('SELECT count(*) FROM sqlite_master');
      // 첫 페이지만 보면 데이터 페이지 손상을 지나친다. 앱이 쓰다가 막히고 자동 백업도 실패한다
      final verdict = db.select('PRAGMA quick_check(1)').single.values.first;
      if (verdict != 'ok') return const UserDbCorrupt();
      return UserDbReadable(version);
    } on s3.SqliteException catch (e) {
      final code = e.resultCode;
      if (code == s3.SqlError.SQLITE_CORRUPT || code == s3.SqlError.SQLITE_NOTADB) {
        return const UserDbCorrupt();
      }
      return UserDbUnavailable(e.message, noSpace: code == s3.SqlError.SQLITE_FULL);
    } on FormatException {
      // SQLite의 답에 UTF-8이 아닌 글자가 섞였다(망가진 스키마의 표 이름 등). 권한·공간 오류의 글은 늘 ASCII다
      return const UserDbCorrupt();
    } on FileSystemException catch (e) {
      return UserDbUnavailable(e.message, noSpace: isNoSpaceCode(e.osError?.errorCode));
    } finally {
      db?.close();
    }
  }

  /// 첫 생성이 WAL로 바뀌기 전에 죽으면 롤백 저널(`-journal`)이 남는다. 읽기 전용 연결은 저널을 되돌리지 못해 시작마다
  /// 같은 오류가 나므로, 저널이 있을 때만 쓰기로 한 번 열어 SQLite가 되돌리게 한다. WAL로 쓰는 파일에는 저널이 생기지 않는다.
  void _rollBackJournal() {
    if (!File('${file.path}-journal').existsSync()) return;
    final db = s3.sqlite3.open(file.path, mode: s3.OpenMode.readWrite);
    try {
      db.select('SELECT count(*) FROM sqlite_master');
    } finally {
      db.close();
    }
  }

  /// 마이그레이션 전 사본. 고정 이름에 `VACUUM INTO`를 하면 재시도가 막히므로 임시 이름을 거친다.
  void copyBeforeMigration(int fromVersion) {
    final dir = file.parent;
    final target = File(p.join(dir.path, '$_copyPrefix$fromVersion.sqlite'));
    final temp = File('${target.path}.tmp');
    if (temp.existsSync()) temp.deleteSync();
    final db = s3.sqlite3.open(file.path, mode: s3.OpenMode.readWrite);
    try {
      db.execute('VACUUM INTO ?', [temp.path]);
    } on Object {
      // 쓰다 만 사본이 남으면 모자란 공간을 더 차지한다. 지우지 못해도 처음 오류를 알린다
      try {
        temp.deleteSync();
      } on FileSystemException {
        // 만들기도 전에 실패했거나, 다음 시도가 지운다
      }
      rethrow;
    } finally {
      db.close();
    }
    temp.renameSync(target.path);
  }

  /// 사본은 마지막 마이그레이션의 것 하나만 둔다. 그 앞의 사본은 지금 DB가 대신한다.
  void pruneCopies({required int keep}) {
    final kept = '$_copyPrefix$keep.sqlite';
    for (final entry in file.parent.listSync().whereType<File>()) {
      final name = p.basename(entry.path);
      if (name.startsWith(_copyPrefix) && name != kept) entry.deleteSync();
    }
  }

  /// 본체와 `-wal`을 함께 옮긴다. 본체만 옮기면 체크포인트 안 된 행이 사라진다.
  void moveToQuarantine(int now) {
    // 같은 이름으로 옮기면 먼저 격리한 파일을 덮어쓴다.
    var dir = Directory(p.join(quarantine.path, '$now'));
    for (var i = 1; dir.existsSync(); i++) {
      dir = Directory(p.join(quarantine.path, '$now-$i'));
    }
    dir.createSync(recursive: true);
    for (final suffix in sidecars) {
      final part = File('${file.path}$suffix');
      if (part.existsSync()) {
        part.renameSync(p.join(dir.path, p.basename(part.path)));
      }
    }
  }
}

/// 격리한 사본 하나. 본체와 `-wal`, `-shm`이 함께 있다.
final class QuarantineCopy {
  const QuarantineCopy({required this.name, required this.files, this.closedAt});

  /// 격리 폴더의 이름. 격리한 시각(UTC 밀리초)으로 시작한다.
  final String name;
  final List<File> files;

  /// 닫은 시각. 아직 닫지 않았거나 표식이 없으면 null이다.
  final int? closedAt;

  /// 격리한 시각. 이름에서 읽는다.
  int? get quarantinedAt => int.tryParse(name.split('-').first);
}
