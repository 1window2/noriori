import 'package:noriori_core/noriori_core.dart';

import '../db/user_db.dart';
import '../records/record_store.dart';
import 'backup_folder.dart';
import 'premerge_snapshot.dart';

enum CandidateState {
  ready,

  /// 앱보다 새 파일이다. 앱을 갱신해야 한다.
  tooNew,

  /// 읽지 못했다. 구름 자리표시자나 깨진 파일이다.
  unreadable,
}

/// 복원 화면의 파일 한 줄.
final class BackupCandidate {
  const BackupCandidate({
    required this.name,
    required this.state,
    this.exportedAt,
    this.rowCount,
  });

  final String name;
  final CandidateState state;
  final int? exportedAt;
  final int? rowCount;
}

sealed class RestoreOutcome {
  const RestoreOutcome();
}

/// 들어온(되돌리며 쓴) 행 수. 0이면 이미 다 있는 파일이다.
final class RestoreMerged extends RestoreOutcome {
  const RestoreMerged(this.taken, {this.snapshot});

  final int taken;

  /// 직전에 남긴 스냅샷. 이것으로 되돌린다. 남길 것이 없었으면 null이다.
  final SnapshotEntry? snapshot;

  /// 그 스냅샷의 이름.
  String? get premerge => snapshot?.name;
}

/// 스냅샷을 쓰지 못해 병합(되돌리기)하지 않았다. 기록은 그대로다.
final class RestoreUnsaved extends RestoreOutcome {
  const RestoreUnsaved();
}

final class RestoreRefused extends RestoreOutcome {
  const RestoreRefused(this.state);

  final CandidateState state;
}

/// 복원은 병합만 있다 (ARCHITECTURE §3.7). 옛 파일을 골라도 새 기록이 사라지지 않는다.
///
/// 백업 복원, 전체판 CSV, 격리 사본에서 살린 기록이 모두 [mergeContents]를 지난다. 되돌리기([revertTo])도
/// 스냅샷의 상태를 지금 시각으로 다시 쓰는 병합이다.
final class BackupRestore {
  const BackupRestore({
    required this.folder,
    required this.records,
    this.appUserVersion = userSchemaVersion,
    this.steps = backupSteps,
    this.premerge,
    this.afterWrite,
  });

  final BackupFolder folder;
  final RecordStore records;
  final int appUserVersion;
  final Map<int, BackupStep> steps;

  /// 병합 직전에 지금 기록을 남기는 길. 앱은 늘 준다: 백업 폴더가 없으면 앱 안 폴더에 쓴다.
  /// null이면 스냅샷 없이 합친다(되돌릴 사본이 필요 없는 시험).
  final PremergeSnapshot? premerge;

  /// 병합·되돌리기로 기록을 쓴 뒤 한 번 부른다. 앱은 옛 기록 채움을 건다: 옛 백업의 기록은 묶음 칸이 비어 있고,
  /// 더 새 시각의 옛 행이 채운 묶음을 null로 덮을 수도 있다. 백업 파일·전체판 CSV·격리 사본·되돌리기가 모두 이 길이다.
  final Future<void> Function()? afterWrite;

  /// 머리말로 알아본다. 이름이 비슷해도 noriori 백업이 아니면 고를 수 없다. 새 파일이 먼저다.
  ///
  /// 병합 직전 스냅샷은 여기 없다. 그것은 병합이 아니라 되돌리기의 대상이다 ([PremergeShelf]).
  Future<List<BackupCandidate>> candidates() async {
    final found = <BackupCandidate>[];
    for (final name in await folder.names()) {
      if (isPremergeBackup(name)) continue;
      final text = await _read(name);
      if (isOurBackup(name, text)) found.add(_inspect(name, text));
    }
    found.sort((a, b) => (b.exportedAt ?? 0).compareTo(a.exportedAt ?? 0));
    return found;
  }

  Future<String?> _read(String name) async {
    try {
      return await folder.read(name);
    } on Object {
      return null;
    }
  }

  BackupCandidate _inspect(String name, String? text) => _open(name, text).$1;

  /// 파일의 상태와, 고를 수 있으면 그 내용.
  (BackupCandidate, BackupContents?) _open(String name, String? text) {
    if (text == null) return (BackupCandidate(name: name, state: CandidateState.unreadable), null);
    try {
      final header = BackupFile.decodeHeader(text);
      if (restorePath(header: header, appVersion: appUserVersion) == RestorePath.refuse) {
        return (BackupCandidate(name: name, state: CandidateState.tooNew, exportedAt: header.exportedAt), null);
      }
      final file = BackupFile.decode(text, upgradeTo: appUserVersion, steps: steps);
      return (
        BackupCandidate(
          name: name,
          state: CandidateState.ready,
          exportedAt: header.exportedAt,
          rowCount: file.contents.rowCount,
        ),
        file.contents,
      );
    } on Object {
      return (BackupCandidate(name: name, state: CandidateState.unreadable), null);
    }
  }

  /// 폴더의 파일에서 병합할 내용을 꺼낸다. 아무것도 쓰지 않는다. 미리보기가 쓴다.
  Future<({CandidateState state, BackupContents? contents})> read(String name) async =>
      readText(name, await _read(name));

  /// 폴더 밖에서 고른 파일도 같다. 고를 수 없는 파일이면 내용이 null이다.
  ({CandidateState state, BackupContents? contents}) readText(String name, String? text) {
    if (text != null && !isOurBackup(name, text)) return (state: CandidateState.unreadable, contents: null);
    final (inspected, contents) = _open(name, text);
    return (state: inspected.state, contents: contents);
  }

  /// 전체가 한 트랜잭션이다. 도중에 죽으면 없던 일이고 다시 해도 결과가 같다.
  Future<RestoreOutcome> merge(String name) async => mergeText(name, await _read(name));

  /// 공유로 받은 파일처럼 폴더 밖에서 고른 백업도 같은 길로 합친다.
  Future<RestoreOutcome> mergeText(String name, String? text) async {
    if (text != null && !isOurBackup(name, text)) return const RestoreRefused(CandidateState.unreadable);
    final (inspected, contents) = _open(name, text);
    if (inspected.state != CandidateState.ready) return RestoreRefused(inspected.state);
    return mergeContents(contents!);
  }

  /// 병합의 하나뿐인 길. 먼저 지금 기록을 스냅샷으로 남기고, 쓰지 못하면 합치지 않는다.
  Future<RestoreOutcome> mergeContents(BackupContents contents) async {
    final kept = await premerge?.keep(contents);
    if (kept is SnapshotFailed) return const RestoreUnsaved();
    final taken = await records.merge(contents);
    await afterWrite?.call();
    return RestoreMerged(taken, snapshot: kept is SnapshotKept ? kept.entry : null);
  }

  /// 스냅샷 [to]의 상태로 되돌린다 (`RecordStore.revertTo`). 직전의 기록도 스냅샷으로 남기므로
  /// 되돌리기를 다시 되돌릴 수 있다. 쓰지 못하면 되돌리지 않는다.
  Future<RestoreOutcome> revertTo(BackupContents to) async {
    final kept = await premerge?.keepNow();
    if (kept is SnapshotFailed) return const RestoreUnsaved();
    final written = await records.revertTo(to);
    await afterWrite?.call();
    return RestoreMerged(written, snapshot: kept is SnapshotKept ? kept.entry : null);
  }
}
