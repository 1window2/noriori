import 'change.dart';
import 'record.dart';
import 'retention.dart';

/// 복원은 병합만 있다. 같은 ID는 `updated_at`이 늦은 쪽, 같으면 로컬, 없는 ID는 추가.
bool incomingWins({required int? local, required int incoming}) =>
    local == null || incoming > local;

/// 들어온 행이 로컬을 이기는가. 병합과 회전이 함께 쓰는 하나뿐인 판정이다.
///
/// 보존 기간이 지난 삭제 표시는 로컬에 없으면 받지 않는다. 로컬은 그 표시를 이미 지웠고,
/// 받으면 정리가 다시 지울 뿐이다. 로컬에 그 행이 있으면 여느 행처럼 시각으로 가린다:
/// 오래 꺼 둔 기기의 살아 있는 행은 늦게 온 삭제에도 져야 한다.
///
/// 보관 기간([keepDays]일)이 지난 변경 내역은 로컬에 있든 없든 받지 않는다. 정리가 지운 내역이
/// 옛 백업에서 되살아나지 않는다.
///
/// 도장이 터무니없이 앞선 행([isFarFuture])은 로컬의 행을 이기지 못한다. 로컬에 없으면 그 백업에만 있는 기록이라 받되,
/// 쓰는 쪽이 도장을 지금으로 당긴다([settledStamp]).
bool incomingRowWins({required int? local, required UserRecord incoming, required int now}) {
  if (isExpiredNote(incoming, now: now)) return false;
  if (local == null ? isExpiredTombstone(incoming, now: now) : isFarFuture(incoming, now: now)) return false;
  return incomingWins(local: local, incoming: incoming.updatedAt);
}

/// 이 파일을 병합해도 아무것도 안 바뀌는가. 자동 백업 회전의 유일한 삭제 근거다.
///
/// 병합과 같은 판정이므로 규칙이 하나만 있다.
bool mergeChangesNothing({
  required Iterable<UserRecord> incoming,
  required Map<RecordKey, int> localStamps,
  required int now,
}) {
  for (final row in incoming) {
    if (incomingRowWins(local: localStamps[row.key], incoming: row, now: now)) return false;
  }
  return true;
}
