import 'package:flutter/material.dart';
import '../log.dart';
import 'notice_snack.dart';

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
    try {
      await work();
    } on Object catch (error) {
      logFailure('쓰기 실패', error);
      showNotice(messenger, failed);
    } finally {
      if (mounted) setState(() => writing = false);
    }
  }
}
