/// 지도 홈에 띄울 백업 안내. 위에 있을수록 먼저 보여 준다.
enum BackupNotice {
  /// 이 기기보다 새로운 값이 든 파일이 있다. 재설치나 OS 복원 뒤다.
  needsMerge,

  /// 마지막 자동 백업이 실패했다.
  failed,

  /// 폴더 권한을 잃었다.
  folderLost,

  /// 읽지 못한 파일이 있다. 지우지 않고 알린다.
  unreadable,

  /// 바뀐 기록이 오랫동안 백업되지 않았다.
  stale,

  /// 기록이 있는데 백업 폴더를 고르지 않았다.
  noFolder,
}

/// Android는 앱 백업이 25MB를 넘으면 클라우드 백업을 하지 않는다. 그 전에 설정에서 알린다 (ARCHITECTURE §3.7).
const osBackupNoticeBytes = 20 * 1024 * 1024;

/// OS 백업에 드는 파일(`user.sqlite`와 `-wal`)이 [osBackupNoticeBytes]를 넘었는가.
bool osBackupTooLarge(int bytes) => bytes > osBackupNoticeBytes;

/// 이 기간이 지나도록 바뀐 기록이 백업되지 않으면 알린다.
const staleBackupMillis = 7 * 24 * 60 * 60 * 1000;

/// [lastChangeAt]은 마지막으로 바뀐 기록의 시각(기록이 없으면 null)이고, [unsavedSince]는 아직 백업되지 않은 기록 가운데 가장 먼저 바뀐 것의 시각이다.
/// 마지막 백업이 얼마나 오래됐는지가 아니라 이 시각부터 잰다: 한 달 전에 백업한 뒤 방금 처음 고친 것은 아직 오래되지 않았다.
BackupNotice? backupNotice({
  required bool hasFolder,
  required bool granted,
  required bool failed,
  required bool unreadable,
  required bool needsMerge,
  required int? lastChangeAt,
  required int? unsavedSince,
  required int now,
}) {
  if (needsMerge) return BackupNotice.needsMerge;
  if (failed) return BackupNotice.failed;
  if (hasFolder && !granted) return BackupNotice.folderLost;
  if (unreadable) return BackupNotice.unreadable;
  if (lastChangeAt == null) return null;
  if (!hasFolder) return BackupNotice.noFolder;
  if (unsavedSince != null && now - unsavedSince > staleBackupMillis) return BackupNotice.stale;
  return null;
}
