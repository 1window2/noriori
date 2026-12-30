import 'dart:convert';
import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as s3;

import '../db/user_db.dart';
import 'user_db_file.dart';

/// 격리 사본에서 살린 기록 (ARCHITECTURE §3.7).
final class Salvaged {
  const Salvaged({required this.contents, required this.unreadable, required this.dropped, this.tooNew = false});

  /// 살린 원본. 여느 백업처럼 미리보기를 거쳐 병합한다.
  final BackupContents contents;

  /// 끝까지 읽지 못한 표. 읽은 데까지의 행은 [contents]에 들어 있다.
  final List<String> unreadable;

  /// 검사(형식·필수 칸)에 걸려 버린 행 수.
  final int dropped;

  /// 앱보다 새 스키마의 파일이다. 모르는 열을 버리지 않도록 읽지 않았다.
  final bool tooNew;
}

/// 격리한 `user.sqlite`에서 읽을 수 있는 기록을 꺼낸다.
///
/// 격리 폴더의 파일은 임시 폴더로 복사해 읽기 전용으로 연다. 원본은 건드리지 않는다: 손상된 파일을
/// 그 자리에서 열면 SQLite가 `-wal`·`-shm`을 고쳐 쓴다. 표마다, 행마다 따로 읽고, 읽다가 SQLite가
/// 오류를 답하면 그 표의 남은 행만 건너뛰고 다음 표로 간다.
final class QuarantineSalvage {
  const QuarantineSalvage({this.scratch, this.appUserVersion = userSchemaVersion, this.steps = backupSteps});

  /// 임시 사본을 둘 자리. 없으면 시스템 임시 폴더다.
  final Directory? scratch;
  final int appUserVersion;
  final Map<int, BackupStep> steps;

  /// 읽는 표. 차례는 백업 파일과 같다.
  static const tables = ['trip', 'ride', 'ride_leg', 'visit', 'setting', 'change_report'];

  /// 여러 사본을 한 묶음으로 읽는다. 같은 기록이 두 사본에 있으면 병합이 시각으로 가린다.
  Salvaged read(List<QuarantineCopy> copies) {
    final parts = [for (final copy in copies) _readCopy(copy)];
    return Salvaged(
      contents: BackupContents(
        trips: [for (final part in parts) ...part.contents.trips],
        rides: [for (final part in parts) ...part.contents.rides],
        visits: [for (final part in parts) ...part.contents.visits],
        changeNotes: [for (final part in parts) ...part.contents.changeNotes],
        settings: {for (final part in parts) ...part.contents.settings},
      ),
      unreadable: {for (final part in parts) ...part.unreadable}.toList(),
      dropped: parts.fold(0, (sum, part) => sum + part.dropped),
      tooNew: parts.isNotEmpty && parts.every((part) => part.tooNew),
    );
  }

  static const _nothing = BackupContents(trips: [], rides: [], visits: []);

  Salvaged _readCopy(QuarantineCopy copy) {
    final main = copy.files.where((file) => !_isSidecar(file.path)).firstOrNull;
    if (main == null) return const Salvaged(contents: _nothing, unreadable: tables, dropped: 0);
    final temp = (scratch ?? Directory.systemTemp).createTempSync('salvage');
    try {
      for (final file in copy.files) {
        // 본체와 같은 이름의 `-wal`·`-shm`만 딸려 간다
        if (file.path == main.path || file.path.startsWith(main.path)) {
          file.copySync(p.join(temp.path, p.basename(file.path)));
        }
      }
      return _readFile(p.join(temp.path, p.basename(main.path)));
    } on FileSystemException {
      return const Salvaged(contents: _nothing, unreadable: tables, dropped: 0);
    } finally {
      temp.deleteSync(recursive: true);
    }
  }

  static bool _isSidecar(String path) => path.endsWith('-wal') || path.endsWith('-shm');

  Salvaged _readFile(String path) {
    final s3.Database db;
    try {
      db = s3.sqlite3.open(path, mode: s3.OpenMode.readOnly);
    } on s3.SqliteException {
      return const Salvaged(contents: _nothing, unreadable: tables, dropped: 0);
    }
    try {
      final version = _userVersion(db);
      if (version > appUserVersion) {
        return const Salvaged(contents: _nothing, unreadable: [], dropped: 0, tooNew: true);
      }
      final unreadable = <String>[];
      final read = <String, List<Map<String, Object?>>>{};
      for (final table in tables) {
        final (rows, complete) = _rows(db, table);
        read[table] = rows;
        if (!complete) unreadable.add(table);
      }
      final legs = read['ride_leg']!;
      // 구간을 읽다 끊겼으면 마지막에 읽던 기록의 구간은 다 왔는지 알 수 없다. 반쪽 기록을 만들지 않는다
      if (unreadable.contains('ride_leg') && legs.isNotEmpty) {
        final last = legs.last['ride_id'];
        legs.removeWhere((leg) => leg['ride_id'] == last);
      }
      Map<String, Object?> shaped = {
        'trip': read['trip'],
        'ride': _rides(read['ride']!, legs),
        'visit': [for (final row in read['visit']!) _bools(row, const ['node_explicit'])],
        'setting': read['setting'],
        'change_report': read['change_report'],
      };
      // 옛 스키마의 파일은 백업과 같은 단계로 올린다. 단계가 없으면 읽지 못한 파일이다
      for (var at = version < 1 ? _shapeVersion(db) : version; at < appUserVersion; at++) {
        final step = steps[at];
        if (step == null) return const Salvaged(contents: _nothing, unreadable: tables, dropped: 0);
        shaped = step(shaped);
      }
      final decoded = BackupFile.decodeRows({
        for (final MapEntry(:key, :value) in shaped.entries)
          key: [for (final row in value as List<Object?>? ?? const <Object?>[]) row! as Map<String, Object?>],
      });
      return Salvaged(contents: decoded.contents, unreadable: unreadable, dropped: decoded.dropped);
    } finally {
      db.close();
    }
  }

  /// 파일이 적은 스키마 판. 머리말을 못 읽거나 그 자리가 지워졌으면 0이다. 우리 앱의 판은 1부터라 0은 모르는 것이다.
  static int _userVersion(s3.Database db) {
    try {
      return db.select('PRAGMA user_version').single.values.first as int? ?? 0;
    } on s3.SqliteException {
      return 0;
    } on FormatException {
      return 0;
    }
  }

  /// 판을 모르는 파일의 판을 표의 꼴로 찾는다. 판마다 더한 칸이 있으면 적어도 그 판이다(마이그레이션 `user_db.dart`와 같은 차례).
  /// 칸 목록도 못 읽으면 지금 판으로 보고 표를 읽은 그대로 쓴다.
  int _shapeVersion(s3.Database db) {
    Set<String> columns(String table) {
      try {
        return {for (final row in db.select('PRAGMA table_info("$table")')) '${row['name']}'};
      } on s3.SqliteException {
        return const {};
      } on FormatException {
        // 칸 이름의 글자가 깨졌다(UTF-8이 아님)
        return const {};
      }
    }

    final ride = columns('ride'), leg = columns('ride_leg'), visit = columns('visit');
    if (ride.isEmpty && leg.isEmpty && visit.isEmpty) return appUserVersion;
    final version = ride.contains('named_train_id')
        ? 7
        : leg.contains('shown_service_id')
            ? 6
            : ride.contains('journey_id')
                ? 4
                : visit.contains('tone')
                    ? 3
                    : columns('photo').isEmpty
                        ? 2
                        : 1;
    return version < appUserVersion ? version : appUserVersion;
  }

  /// 읽은 데까지의 행과, 끝까지 읽었는가. UTF-8이 아닌 글자가 든 행도 거기서 끊긴 것으로 본다.
  static (List<Map<String, Object?>>, bool) _rows(s3.Database db, String table) {
    final rows = <Map<String, Object?>>[];
    s3.PreparedStatement? statement;
    try {
      statement = db.prepare('SELECT * FROM "$table"');
      final cursor = statement.selectCursor();
      while (cursor.moveNext()) {
        rows.add({...cursor.current});
      }
      return (rows, true);
    } on s3.SqliteException {
      return (rows, false);
    } on FormatException {
      return (rows, false);
    } finally {
      statement?.close();
    }
  }

  /// DB 행을 백업 파일의 행 꼴로 바꾼다. 꼴이 어긋난 값은 그대로 두어 읽는 쪽 검사가 버리게 한다.
  static List<Map<String, Object?>> _rides(List<Map<String, Object?>> rides, List<Map<String, Object?>> legs) {
    final byRide = <Object?, List<Map<String, Object?>>>{};
    for (final leg in legs) {
      (byRide[leg['ride_id']] ??= []).add(_bools(leg, const ['resolve_unknown']));
    }
    for (final list in byRide.values) {
      list.sort((a, b) => _seq(a).compareTo(_seq(b)));
    }
    return [
      for (final row in rides)
        {
          ..._bools(row, const ['from_alighted', 'to_alighted']),
          'transfer_nodes': _list(row['transfer_nodes']),
          'legs': byRide[row['id']] ?? const <Map<String, Object?>>[],
        },
    ];
  }

  static int _seq(Map<String, Object?> leg) => leg['seq'] is int ? leg['seq']! as int : 0;

  static Map<String, Object?> _bools(Map<String, Object?> row, List<String> columns) => {
        ...row,
        for (final column in columns)
          if (row[column] case final int value) column: value != 0,
      };

  static Object? _list(Object? raw) {
    if (raw is! String) return raw;
    try {
      return jsonDecode(raw);
    } on FormatException {
      return raw;
    }
  }
}
