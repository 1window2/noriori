import 'dart:async';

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
/// 한국어는 낱말 단위로 접는다([NoticeText]). [noWidow]면 이름이 든 글이라 글자가 차는 대로 접고 끝줄에 한 글자만 남지 않게 묶는다([NoWidowText])
ScaffoldFeatureController<SnackBar, SnackBarClosedReason> showNotice(
  ScaffoldMessengerState messenger,
  String text, {
  SnackBarAction? action,
  Duration? duration,
  bool noWidow = false,
}) {
  // 알림이 뜬 채로 치운 자리(제 알림 자리를 가진 화면)는 닫혔다는 소식이 오지 않는다
  _noticed.removeWhere((messenger, _) => !messenger.mounted);
  _closeOn(messenger);
  final shown = messenger.showSnackBar(
    SnackBar(
      content: NoticeBox(child: noWidow ? NoWidowText(text) : NoticeText(text)),
      duration: duration ?? noticeDuration(text, action: action != null),
      persist: false,
      action: action,
    ),
  );
  _noticed[messenger] = shown;
  unawaited(shown.closed.then((_) {
    if (identical(_noticed[messenger], shown)) _noticed.remove(messenger);
  }));
  return shown;
}

/// 알림이 떠 있는 자리들. 역 선택기처럼 제 자리([ScaffoldMessenger])를 따로 가진 화면도 있다.
final _noticed = <ScaffoldMessengerState, ScaffoldFeatureController<SnackBar, SnackBarClosedReason>>{};

/// 알림을 적어 둔 자리의 수. 시험용이다
@visibleForTesting
int get noticedPlaces => _noticed.length;

void _closeOn(ScaffoldMessengerState messenger) => messenger
  ..clearSnackBars()
  ..removeCurrentSnackBar();

/// 알림에 자리를 비켜 주는 창. [NoticeInset]이 제가 든 창을 적는다.
final _roomy = Expando<bool>();

/// 시트나 대화상자가 열리면 떠 있던 알림을 걷는다. 앞 동작의 알림이 새 창의 목록과 단추를 덮고, 뜻이 다른 「되돌리기」가
/// 둘 보이던 것 (DESIGN §8.2). 알림만큼 비켜서는 창([NoticeInset]을 든 역 시트·환승역 카드 등)은 덮이는 것이 없어 알림을 남긴다.
/// 창이 열린 뒤에 뜨는 알림도 그대로다. 앱의 내비게이터가 하나씩 단다.
class NoticeCloser extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is! ModalBottomSheetRoute && route is! RawDialogRoute) return;
    final before = {..._noticed};
    if (before.isEmpty) return;
    // 창이 비켜서는지는 처음 그린 뒤에 안다. 그사이 새로 뜬 알림은 걷지 않는다
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_roomy[route] ?? false) return;
      for (final MapEntry(key: messenger, value: shown) in before.entries) {
        if (messenger.mounted && identical(_noticed[messenger], shown)) _closeOn(messenger);
      }
    });
  }
}

/// 지금 떠 있는 알림의 높이. 없으면 0이다. 알림은 화면 맨 아래에 겹쳐 뜨므로, 아래 끝에 누를 것이 있는 시트·카드가
/// 이만큼 비켜선다([NoticeInset]).
final ValueNotifier<double> noticeHeight = ValueNotifier(0);

/// 알림 하나가 화면 전환 중에 두 자리에 그려질 수 있어 자리마다 적는다.
final _noticeBoxes = <_NoticeBoxState, double>{};

/// 알림의 글을 싸서 알림 전체의 높이를 [noticeHeight]에 알린다. 글자 크기와 줄 수에 따라 높이가 달라 그린 뒤에 잰다.
class NoticeBox extends StatefulWidget {
  const NoticeBox({super.key, required this.child});

  final Widget child;

  @override
  State<NoticeBox> createState() => _NoticeBoxState();
}

class _NoticeBoxState extends State<NoticeBox> {
  static void _tell() => noticeHeight.value = _noticeBoxes.values.fold(0, (a, b) => a > b ? a : b);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 글자 크기나 폭이 바뀌면 다시 잰다
    MediaQuery.maybeOf(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      var height = 0.0;
      context.visitAncestorElements((element) {
        if (element.widget is SnackBar) return false;
        // 알림 바로 안쪽의 판. 나타나는 동안 잘려 보여도 이 판은 처음부터 제 높이다
        // 다른 화면에 덮인 알림은 놓이지 않아 크기가 없다
        if (element.widget is Material) {
          final box = element.renderObject! as RenderBox;
          if (box.hasSize) height = box.size.height;
        }
        return true;
      });
      _noticeBoxes[this] = height;
      _tell();
    });
  }

  @override
  void dispose() {
    _noticeBoxes.remove(this);
    // 위젯 나무가 잠긴 때라 그린 뒤에 알린다
    WidgetsBinding.instance.addPostFrameCallback((_) => _tell());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// 알림이 떠 있는 동안 [builder]의 `inset`이 알림 높이만큼 부드럽게 자란다. `keep`을 단 위젯은 다 자란 뒤에도 보이게 밀어 올린다.
class NoticeInset extends StatefulWidget {
  const NoticeInset({super.key, required this.builder});

  final Widget Function(BuildContext context, double inset, Key keep) builder;

  @override
  State<NoticeInset> createState() => _NoticeInsetState();
}

class _NoticeInsetState extends State<NoticeInset> {
  final _keep = GlobalKey();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ModalRoute.of(context) case final route?) _roomy[route] = true;
  }

  void _reveal(double height) {
    final kept = _keep.currentContext;
    if (height == 0 || kept == null || Scrollable.maybeOf(kept) == null) return;
    unawaited(Scrollable.ensureVisible(kept, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd));
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<double>(
        valueListenable: noticeHeight,
        builder: (context, height, _) => TweenAnimationBuilder<double>(
          tween: Tween(end: height),
          duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          onEnd: () => WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _reveal(height);
          }),
          builder: (context, inset, _) => widget.builder(context, inset, _keep),
        ),
      );
}
