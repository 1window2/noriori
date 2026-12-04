import 'record.dart';

// 삭제한 기록의 보존 규칙 (ARCHITECTURE §3.4, docs/research/audit9-tombstone-retention-design.md).
// 기간 값은 여기 한 곳에만 있다. 화면의 안내, 정리, 병합, 회전이 모두 이 값을 본다.

/// 삭제한 뒤 되살릴 수 있는 날 수. 이 동안은 행을 온전히 둔다.
const restoreDays = 30;

/// 삭제 표시를 두는 날 수. 그 뒤에는 행을 지운다.
///
/// 삭제 표시는 옛 백업을 병합할 때 지운 기록이 되살아나지 않게 막는다. 지운 뒤에는 그보다
/// 오래된 백업(삭제 전의 그 기록이 든 파일)을 병합하면 그 기록이 돌아온다.
const tombstoneDays = 365;

const _dayMillis = 24 * 60 * 60 * 1000;

/// 이 시각이나 그 전에 지운 행은 되살릴 수 없고 내용을 비운다.
int restoreCutoff(int now) => now - restoreDays * _dayMillis;

/// 이 시각이나 그 전에 지운 행은 삭제 표시도 지운다.
int tombstoneCutoff(int now) => now - tombstoneDays * _dayMillis;

/// 「삭제한 기록」에서 되살릴 수 있는가. 정리가 아직 돌지 않았어도 답이 같도록 시각으로만 본다.
bool isRestorable(UserRecord row, {required int now}) {
  final at = row.deletedAt;
  return at != null && at > restoreCutoff(now);
}

/// 지워도 되는 삭제 표시인가.
bool isExpiredTombstone(UserRecord row, {required int now}) {
  final at = row.deletedAt;
  return at != null && at <= tombstoneCutoff(now);
}
