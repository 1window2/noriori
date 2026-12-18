import 'package:flutter/material.dart';

import 'text_rules.dart';

/// 알림의 기본 표시 시간. 되돌리기 같은 단추가 있으면 5초, 없으면 글 길이에 맞춰 4~8초다.
Duration noticeDuration(String text, {bool action = false}) {
  if (action) return const Duration(seconds: 5);
  final ms = 2500 + 60 * text.runes.length;
  return Duration(milliseconds: ms.clamp(4000, 8000));
}

/// 알림(스낵바)을 띄운다. 줄 선 알림과 지금 떠 있는 알림을 애니메이션을 기다리지 않고 바로 걷어내고 새 알림으로 바꾼다.
/// 열람 전용 역을 잇달아 누르면 앞 알림이 줄을 서서 몇 초씩 늦게 다시 뜨던 것 (13회차 실기기)
/// [noWidow]면 끝줄에 한 글자만 남지 않게 묶는다([NoWidowText])
ScaffoldFeatureController<SnackBar, SnackBarClosedReason> showNotice(
  ScaffoldMessengerState messenger,
  String text, {
  SnackBarAction? action,
  Duration? duration,
  bool noWidow = false,
}) {
  messenger
    ..clearSnackBars()
    ..removeCurrentSnackBar();
  return messenger.showSnackBar(
    SnackBar(
      content: noWidow ? NoWidowText(text) : Text(text),
      duration: duration ?? noticeDuration(text, action: action != null),
      persist: false,
      action: action,
    ),
  );
}
