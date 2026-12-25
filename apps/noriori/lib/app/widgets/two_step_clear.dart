import 'dart:async';

import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/material.dart';

import 'tap_semantics.dart';
import 'text_rules.dart';

/// 두 번 눌러 비우는 휴지통 (DESIGN §8.0 최근 검색, 사용자 결정 2026-12-22).
///
/// 한 번 누르면 빨간 휴지통이 그 자리에서 빨간 글([confirmLabel])로 바뀌고, 그 글을 다시 눌러야 [onClear]가 돈다. 창은 띄우지 않는다.
/// 오른쪽 끝은 그대로이고 왼쪽으로만 자란다. 4초가 지나거나 다른 곳을 누르면 스스로 휴지통으로 돌아온다. 목록을 밀거나 글을 적는 일은
/// 부르는 쪽이 [TwoStepClearState.cancel]로 알린다. 빠르게 두 번 누른 것은 한 번으로 친다.
class TwoStepClear extends StatefulWidget {
  const TwoStepClear({super.key, required this.label, required this.confirmLabel, required this.onClear});

  /// 휴지통의 이름(말풍선·화면 읽기).
  final String label;
  final String confirmLabel;
  final VoidCallback onClear;

  /// 바뀌는 시간.
  static const fade = Duration(milliseconds: 180);

  /// 이만큼 지나면 휴지통으로 돌아온다.
  static const patience = Duration(seconds: 4);

  @override
  State<TwoStepClear> createState() => TwoStepClearState();
}

class TwoStepClearState extends State<TwoStepClear> with SingleTickerProviderStateMixin {
  late final _motion = AnimationController(vsync: this, duration: TwoStepClear.fade);
  Timer? _ready;
  Timer? _back;
  bool _armed = false;

  @override
  void dispose() {
    _ready?.cancel();
    _back?.cancel();
    _motion.dispose();
    super.dispose();
  }

  void _tap() {
    if (!_armed) {
      setState(() => _armed = true);
      _turn(1);
      // 글이 다 나온 뒤이면서, 두 번 누르기로 보는 시간도 지나야 둘째 누름을 받는다
      _ready = Timer(kDoubleTapTimeout, () {});
      // 화면 읽기·스위치 제어로는 4초 안에 다시 누르기 어렵다. 그때는 스스로 돌아오지 않는다
      if (!MediaQuery.accessibleNavigationOf(context)) _back = Timer(TwoStepClear.patience, cancel);
      return;
    }
    if ((_ready?.isActive ?? false) || !_motion.isCompleted) return;
    cancel();
    widget.onClear();
  }

  /// 휴지통으로 되돌린다. 이미 휴지통이면 아무것도 하지 않는다.
  void cancel() {
    _ready?.cancel();
    _back?.cancel();
    if (!_armed || !mounted) return;
    setState(() => _armed = false);
    _turn(0);
  }

  void _turn(double to) {
    // 움직임 줄이기 설정이면 바로 바꾼다
    if (MediaQuery.disableAnimationsOf(context)) {
      _motion.value = to;
    } else {
      unawaited(_motion.animateTo(to, curve: Curves.easeOut));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.error);
    final full = (textWidth(context, widget.confirmLabel, style) + 24).ceilToDouble();
    final name = _armed ? widget.confirmLabel : widget.label;
    return TapRegion(
      onTapOutside: _armed ? (_) => cancel() : null,
      child: Tooltip(
        message: widget.label,
        excludeFromSemantics: true,
        child: TapSemantics(
          container: true,
          label: name,
          onTap: _tap,
          child: InkWell(
            borderRadius: BorderRadius.circular(24),
            onTap: _tap,
            child: AnimatedBuilder(
              animation: _motion,
              builder: (context, _) {
                final v = _motion.value;
                return SizedBox(
                  height: 48,
                  width: 48 + (full > 48 ? full - 48 : 0) * v,
                  child: Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.centerRight,
                    children: [
                      if (v < 1)
                        Positioned(
                          right: 12,
                          child: Opacity(opacity: 1 - v, child: Icon(Icons.delete_outline, color: theme.colorScheme.error)),
                        ),
                      if (v > 0)
                        Positioned(
                          right: 12,
                          child: Opacity(
                            opacity: v,
                            child: Transform.scale(
                              scale: .9 + .1 * v,
                              alignment: Alignment.centerRight,
                              child: Text(widget.confirmLabel, maxLines: 1, softWrap: false, style: style),
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
