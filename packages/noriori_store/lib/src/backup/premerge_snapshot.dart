import 'package:noriori_core/noriori_core.dart';

import '../db/user_db.dart';
import '../records/record_store.dart';
import 'backup_folder.dart';

/// 병합 직전에 지금 기록을 백업 폴더에 남긴다 (9회차 보안 점검 S06).
///
/// 병합은 같은 ID에서 시각이 늦은 쪽이 이긴다. 받은 파일이 시각을 속였으면 기록이 덮이거나 삭제
/// 표시로 바뀌고, 뒤이은 자동 백업의 회전이 옛 정상 파일을 지운다. 이 스냅샷은 회전이 뒤이은
/// [premergeHeldRotations]번 동안 지우지 않는다 (`rotationVictims`).
final class PremergeSnapshot {
  const PremergeSnapshot({
    required this.folder,
    required this.records,
    required this.edition,
    required this.appBuild,
    required this.now,
    this.appUserVersion = userSchemaVersion,
  });

  final BackupFolder folder;
  final RecordStore records;
  final String edition;
  final int appBuild;
  final int appUserVersion;
  final int Function() now;

  /// 쓴 파일 이름. 쓰지 않았으면 null이다.
  ///
  /// 지킬 기록이 없거나(빈 DB) [incoming]을 병합해도 기록이 안 바뀌면 쓰지 않는다. 쓰지 못해도
  /// 병합을 막지 않는다: 폴더를 고르지 않은 기기도 병합은 한다.
  Future<String?> keep(BackupContents incoming) async {
    try {
      final local = await records.snapshot();
      if (local.rowCount == 0) return null;
      final at = now();
      if (mergeChangesNothing(incoming: incoming.all, localStamps: local.stamps, now: at)) return null;
      final name = '${BackupHeader.namePrefix}$at${BackupHeader.premergeSuffix}';
      final text = BackupFile(
        header: BackupHeader(userVersion: appUserVersion, edition: edition, appBuild: appBuild, exportedAt: at),
        contents: local,
      ).encode();
      await folder.write(name, text);
      // 자동 백업과 같이 다시 읽어 같을 때만 쓴 것으로 친다. 잘린 파일은 남기지 않는다
      if (await folder.read(name) == text) return name;
      await folder.delete(name);
      return null;
    } on Object {
      return null;
    }
  }
}
