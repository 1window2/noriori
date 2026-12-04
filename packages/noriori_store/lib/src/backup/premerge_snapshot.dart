import 'package:noriori_core/noriori_core.dart';

import '../db/user_db.dart';
import '../records/record_store.dart';
import 'backup_folder.dart';

/// 병합 전 스냅샷 한 줄. 복원 화면의 「병합 전 기록」 묶음이 보여 주고, 되돌리기가 읽는다.
final class SnapshotEntry {
  const SnapshotEntry({required this.folder, required this.name, required this.takenAt, this.rowCount});

  /// 스냅샷이 있는 자리. 고른 백업 폴더이거나 앱 안 폴더다.
  final BackupFolder folder;
  final String name;

  /// 만든 시각. 이름에 적혀 있다.
  final int takenAt;

  /// 든 행 수. 지금 읽을 수 없으면 null이다.
  final int? rowCount;
}

/// 스냅샷을 남기려던 결과. 병합과 되돌리기는 [SnapshotFailed]면 하지 않는다.
sealed class SnapshotKeep {
  const SnapshotKeep();
}

/// 썼다. 이 스냅샷으로 되돌릴 수 있다.
final class SnapshotKept extends SnapshotKeep {
  const SnapshotKept(this.entry);

  final SnapshotEntry entry;
}

/// 쓸 것이 없었다. 지킬 기록이 없거나(빈 DB) 병합해도 기록이 안 바뀐다.
final class SnapshotNotNeeded extends SnapshotKeep {
  const SnapshotNotNeeded();
}

/// 쓰지 못했다.
final class SnapshotFailed extends SnapshotKeep {
  const SnapshotFailed();
}

/// 병합 직전에 지금 기록을 남긴다 (9회차 보안 점검 S06, docs/research/audit9-2-app-retention-design.md §3.2).
///
/// 병합은 같은 ID에서 시각이 늦은 쪽이 이긴다. 받은 파일이 시각을 속였으면 기록이 덮이거나 삭제
/// 표시로 바뀐다. 이 스냅샷으로 되돌린다. 회전은 스냅샷을 지우지 않고(`rotationVictims`),
/// 만든 뒤 [keepDays]일에 [PremergeShelf.dropExpired]가 지운다.
final class PremergeSnapshot {
  const PremergeSnapshot({
    required this.folder,
    required this.records,
    required this.edition,
    required this.appBuild,
    required this.now,
    this.appUserVersion = userSchemaVersion,
  });

  /// 쓰는 자리. 백업 폴더를 골랐으면 그 폴더이고, 아니면 앱 안 폴더(`premerge/`)다.
  final BackupFolder folder;
  final RecordStore records;
  final String edition;
  final int appBuild;
  final int appUserVersion;
  final int Function() now;

  /// [incoming]을 병합하기 전에 부른다.
  ///
  /// 지킬 기록이 없거나(빈 DB) 병합해도 기록이 안 바뀌면 쓰지 않는다.
  Future<SnapshotKeep> keep(BackupContents incoming) => _keep(
        (local) => !mergeChangesNothing(incoming: incoming.all, localStamps: local.stamps, now: now()),
      );

  /// 되돌리기 전에 부른다. 되돌리기를 다시 되돌릴 사본이다. 빈 DB만 쓰지 않는다.
  Future<SnapshotKeep> keepNow() => _keep((_) => true);

  Future<SnapshotKeep> _keep(bool Function(BackupContents local) needed) async {
    try {
      final local = await records.snapshot();
      if (local.rowCount == 0 || !needed(local)) return const SnapshotNotNeeded();
      // 같은 밀리초에 두 번 남겨도 먼저 쓴 스냅샷을 덮지 않는다
      final taken = {...await folder.names()};
      var at = now();
      while (taken.contains(premergeName(at))) {
        at++;
      }
      final name = premergeName(at);
      final text = BackupFile(
        header: BackupHeader(userVersion: appUserVersion, edition: edition, appBuild: appBuild, exportedAt: at),
        contents: local,
      ).encode();
      await folder.write(name, text);
      // 자동 백업과 같이 다시 읽어 같을 때만 쓴 것으로 친다. 잘린 파일은 남기지 않는다
      if (await folder.read(name) == text) {
        return SnapshotKept(SnapshotEntry(folder: folder, name: name, takenAt: at, rowCount: local.rowCount));
      }
      await folder.delete(name);
      return const SnapshotFailed();
    } on Object {
      return const SnapshotFailed();
    }
  }
}

/// 스냅샷이 놓인 자리들을 한 목록으로 본다. 백업 폴더를 나중에 골랐어도 앱 안의 스냅샷이 남아 있다.
final class PremergeShelf {
  const PremergeShelf(this.places, {this.appUserVersion = userSchemaVersion, this.steps = backupSteps});

  final List<BackupFolder> places;
  final int appUserVersion;
  final Map<int, BackupStep> steps;

  /// 새 스냅샷이 먼저다. 읽지 못한 자리는 건너뛴다.
  Future<List<SnapshotEntry>> entries() async {
    final found = <SnapshotEntry>[];
    for (final place in places) {
      for (final name in await _names(place)) {
        final at = premergeTakenAt(name);
        if (at == null) continue;
        final contents = await _contents(place, name);
        found.add(SnapshotEntry(folder: place, name: name, takenAt: at, rowCount: contents?.rowCount));
      }
    }
    return found..sort((a, b) => b.takenAt.compareTo(a.takenAt));
  }

  /// 되돌릴 내용. 읽을 수 없으면(구름 자리표시자, 더 새로운 스키마, 깨진 파일) null이다.
  Future<BackupContents?> read(SnapshotEntry entry) => _contents(entry.folder, entry.name);

  Future<void> delete(SnapshotEntry entry) => entry.folder.delete(entry.name);

  /// 만든 뒤 [keepDays]일이 지난 스냅샷을 지운다. 지운 이름을 돌려준다.
  Future<List<String>> dropExpired({required int now}) async {
    final dropped = <String>[];
    for (final place in places) {
      for (final name in expiredSnapshots(await _names(place), now: now)) {
        try {
          await place.delete(name);
          dropped.add(name);
        } on Object {
          // 못 지우면 다음 정리가 다시 지운다
          continue;
        }
      }
    }
    return dropped;
  }

  Future<List<String>> _names(BackupFolder place) async {
    try {
      return [...await place.names()]..sort();
    } on Object {
      return const [];
    }
  }

  Future<BackupContents?> _contents(BackupFolder place, String name) async {
    try {
      final text = await place.read(name);
      if (text == null) return null;
      final header = BackupFile.decodeHeader(text);
      if (restorePath(header: header, appVersion: appUserVersion) == RestorePath.refuse) return null;
      return BackupFile.decode(text, upgradeTo: appUserVersion, steps: steps).contents;
    } on Object {
      return null;
    }
  }
}
