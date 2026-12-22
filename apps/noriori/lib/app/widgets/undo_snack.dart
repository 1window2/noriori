import 'package:flutter/material.dart';

import 'confirm_delete.dart';
import 'guarded_write.dart';
import 'notice_snack.dart';

/// 모든 변경 뒤 5초간 되돌리기를 띄운다. 삭제는 그 전에 한 번 묻는다([confirmDelete], DESIGN §8.2).
/// 되돌리지 못하면 알린다([guardWrite]).
ScaffoldFeatureController<SnackBar, SnackBarClosedReason> showUndoSnack(
  ScaffoldMessengerState messenger, {
  required String message,
  required String undoLabel,
  required Future<void> Function() onUndo,
}) =>
    showNotice(messenger, message, action: SnackBarAction(label: undoLabel, onPressed: () => guardWrite(messenger, onUndo)));
