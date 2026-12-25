import 'package:flutter/material.dart';
import '../../i18n/strings.g.dart';
import '../log.dart';
import 'notice_snack.dart';

/// 쓰기 하나를 돌리고, 실패하면 화면에 알린다 (ARCHITECTURE §3.1). 쓰기는 한 트랜잭션이라 실패하면 바뀐 것이 없다.
///
/// 누름으로 기록을 쓰는 곳은 모두 이 함수나 [GuardedWrite.guarded]·`showUndoSnack`을 지난다(`guarded_writes_test.dart`가 지킨다).
/// [failed]가 없으면 「저장 실패 · 기록 변경 없음」이다. 성공했는지를 돌려준다.
Future<bool> guardWrite(ScaffoldMessengerState messenger, Future<void> Function() work, {String? failed}) async {
  try {
    await work();
    return true;
  } on Object catch (error) {
    logFailure('쓰기 실패', error);
    if (messenger.mounted) showNotice(messenger, failed ?? messenger.context.t.session.saveFailed);
    return false;
  }
}

/// 쓰기 동작을 한 번에 하나만 돌린다. 저장이 늦어져도 연타가 기록 두 건이 되지 않고,
/// 실패는 화면에 알린다 (ARCHITECTURE §3.1).
mixin GuardedWrite<T extends StatefulWidget> on State<T> {
  bool writing = false;

  /// 실패를 알릴 곳. 화면이 자기 알림 자리(로컬 [ScaffoldMessenger])를 두면 그것으로 바꾼다
  ScaffoldMessengerState get noticeMessenger => ScaffoldMessenger.of(context);

  Future<void> guarded(Future<void> Function() work, {required String failed}) async {
    if (writing) return;
    setState(() => writing = true);
    final messenger = noticeMessenger;
    await guardWrite(messenger, work, failed: failed);
    if (mounted) setState(() => writing = false);
  }
}
