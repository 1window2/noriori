import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:noriori_core/noriori_core.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as s3;

import '../db/user_db.dart';
import 'cold_start.dart';
import 'quarantine_salvage.dart';
import 'user_db_file.dart';

/// 시작하지 못한 앱이 내보내는 기록 파일 (ARCHITECTURE §3.6 S9). 세션 없이 만든다.
sealed class RescueFile {
  const RescueFile();
}

/// 백업 JSON. 다른 기기나 다시 깐 앱에서 「백업에서 복원」으로 읽는다.
final class RescueBackup extends RescueFile {
  const RescueBackup({required this.name, required this.bytes, required this.rides, required this.unreadable});

  final String name;
  final Uint8List bytes;

  /// 살린 기록 수(지운 기록 포함).
  final int rides;

  /// 끝까지 읽지 못한 표. 읽은 데까지는 [bytes]에 들어 있다.
  final List<String> unreadable;
}

/// JSON으로 읽지 못한 `user.sqlite`의 사본. `-wal`의 내용을 본체에 합친 한 파일이다.
final class RescueDatabase extends RescueFile {
  const RescueDatabase({required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;
}

/// 공간이 모자라 사본을 만들지 않았다. 원본 파일(`user.sqlite`, 있으면 `-wal`)을 그대로 넘긴다.
final class RescueOriginal extends RescueFile {
  const RescueOriginal(this.files);

  final List<File> files;
}

/// 시작이 멈춘 화면에서 기록 파일을 내보낸다. 원본은 고치지 않는다.
///
/// 격리 사본과 같은 길([QuarantineSalvage])로 `user.sqlite`(+`-wal`)의 사본을 읽기 전용으로 열어 백업 JSON을 만든다.
/// 머리말의 판([edition])은 앱 자산의 판이다: 복원은 형식과 사용자 스키마 버전만 보고 판은 보지 않는다
/// ([restorePath]). JSON을 만들 수 없으면(앱보다 새 스키마, 표를 하나도 읽지 못함) 본체 사본으로 돌아간다.
/// [noSpace]이면 사본을 만들 자리가 없으므로 원본 경로를 그대로 준다. 기록 파일이 없으면 null이다.
Future<RescueFile?> rescueExport({
  required StorePaths paths,
  required String edition,
  required int appBuild,
  required int now,
  bool noSpace = false,
  Directory? scratch,
  int appUserVersion = userSchemaVersion,
  Map<int, BackupStep> steps = backupSteps,
}) async {
  final main = paths.userDb;
  if (!main.existsSync()) return null;
  final wal = File('${main.path}-wal');
  final files = [main, if (wal.existsSync()) wal];
  if (noSpace) return RescueOriginal(files);
  final temp = (scratch ?? Directory.systemTemp).createTempSync('rescue');
  try {
    final merged = _merged(files, temp);
    try {
      final salvaged = QuarantineSalvage(scratch: temp, appUserVersion: appUserVersion, steps: steps)
          .read([
        QuarantineCopy(name: '$now-rescue', files: [
          merged,
          // 합치지 못한(손상된) 사본은 `-wal`도 함께 읽는다
          if (File('${merged.path}-wal') case final wal when wal.existsSync()) wal,
        ]),
      ]);
      if (!salvaged.tooNew && salvaged.unreadable.length < QuarantineSalvage.tables.length) {
        final text = BackupFile(
          header: BackupHeader(userVersion: appUserVersion, edition: edition, appBuild: appBuild, exportedAt: now),
          contents: salvaged.contents,
        ).encode();
        return RescueBackup(
          name: '${BackupHeader.namePrefix}$now.json',
          bytes: Uint8List.fromList(utf8.encode(text)),
          rides: salvaged.contents.rides.length,
          unreadable: salvaged.unreadable,
        );
      }
    } on Object {
      // 읽다가 난 예외는 본체 사본으로 돌아간다
    }
    return RescueDatabase(name: '${BackupHeader.namePrefix}$now.sqlite', bytes: merged.readAsBytesSync());
  } finally {
    temp.deleteSync(recursive: true);
  }
}

/// 본체와 `-wal`을 [temp]에 복사하고, 열어서 `-wal`을 본체에 합친 뒤 롤백 저널로 바꾼다: 파일 하나만으로 읽기 전용
/// 연결이 열린다(시스템 SQLite는 `-shm`을 새로 만들지 못해 WAL 꼴 파일을 읽기 전용으로 열지 못할 수 있다).
/// 원본은 열지 않는다. 사본을 열 수 없으면(손상) 복사한 그대로 둔다.
File _merged(List<File> files, Directory temp) {
  final main = File(p.join(temp.path, p.basename(files.first.path)));
  for (final file in files) {
    file.copySync(p.join(temp.path, p.basename(file.path)));
  }
  try {
    final db = s3.sqlite3.open(main.path);
    try {
      db.execute('PRAGMA wal_checkpoint(TRUNCATE)');
      db.execute('PRAGMA journal_mode = DELETE');
    } finally {
      db.close();
    }
  } on s3.SqliteException {
    // 손상된 사본은 살리기가 읽은 데까지 읽는다
  } on FormatException {
    // 오류의 글이 UTF-8이 아닌 손상도 같다
  }
  return main;
}
