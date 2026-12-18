import 'package:flutter/material.dart';

import 'notice_snack.dart';

/// 모든 변경 뒤 5초간 되돌리기를 띄운다. 확인 팝업은 쓰지 않는다 (DESIGN §8.2).
void showUndoSnack(
  ScaffoldMessengerState messenger, {
  required String message,
  required String undoLabel,
  required VoidCallback onUndo,
}) {
  showNotice(messenger, message, action: SnackBarAction(label: undoLabel, onPressed: onUndo));
}
