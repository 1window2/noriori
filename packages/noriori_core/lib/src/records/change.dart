import 'dart:math' as math;

import 'record.dart';

/// 모든 변경의 단위. 저장, 수정, 삭제, 구간 탭, 일괄 삭제, 가져오기, 복원이 모두 이것이다.
final class Change {
  const Change({required this.before, required this.after});

  /// 변경 전 행. 새 행은 여기에 없다.
  final List<UserRecord> before;
  final List<UserRecord> after;

  /// 되돌리기. 원래 행을 그대로 쓰지 않고 새 변경을 만든다.
  ///
  /// 그 사이 자동 백업이 나갔어도 복원에서 되돌린 결과가 이겨야 하고,
  /// 되돌림으로 없어지는 새 행은 지우지 않고 삭제 표시로 둔다 (ARCHITECTURE §3.4).
  Change undo({required int now}) {
    final old = {for (final row in before) row.key: row};
    return Change(
      before: after,
      after: [
        for (final row in after) old[row.key] ?? row.withDeletedAt(now),
      ],
    );
  }
}

/// 시각 도장의 상한(9999-12-31, 밀리초). 백업은 이 안의 도장만 읽는다.
/// 음수나 터무니없이 큰 값이 든 파일은 우리 앱이 쓴 것이 아니다(보안 점검 2026-12-03)
const maxRecordStamp = 253402300799999;

/// `updated_at`. 기기 시계가 돌아가도 그 행에서는 앞으로만 간다 (ARCHITECTURE §3.4).
///
/// 상한을 넘기지 않는다. 한 행이라도 넘으면 그 기록이 든 백업 파일을 통째로 읽지 못한다.
int nextStamp({required int now, required int? previous}) =>
    math.min(previous == null || now > previous ? now : previous + 1, maxRecordStamp);

/// 들어오는 행의 도장이 지금보다 이만큼 앞서면 믿지 않는다. 시계가 조금 어긋난 기기의 도장은 그대로 받는다.
const _stampLead = 3653 * Duration.millisecondsPerDay;

/// 시계가 1970년으로 돌아간 기기에서 멀쩡한 백업을 거르지 않게 하는 「지금」의 바닥(2026-01-01).
const _clockFloor = 1767225600000;

/// 도장이 터무니없이 앞선 행인가. 그 도장 그대로 받으면 그 뒤에 고친 어떤 값도 이기지 못하고, 고칠 때마다 도장이 상한([maxRecordStamp])으로 다가간다.
bool isFarFuture(UserRecord row, {required int now}) =>
    math.max(row.updatedAt, row.createdAt) > math.max(now, _clockFloor) + _stampLead;

/// 병합이 쓸 꼴. 도장이 터무니없이 앞선 행([isFarFuture])은 지금을 넘는 시각을 지금으로 당기고, 다른 행은 그대로다.
/// 당기지 않고 버리면 그 백업에만 있던 기록을 잃는다.
UserRecord settledStamp(UserRecord row, {required int now}) {
  if (!isFarFuture(row, now: now)) return row;
  final cap = math.max(now, _clockFloor);
  final deletedAt = row.deletedAt;
  return row.withMeta(
    createdAt: math.min(row.createdAt, cap),
    updatedAt: math.min(row.updatedAt, cap),
    deletedAt: deletedAt == null ? null : math.min(deletedAt, cap),
  );
}
