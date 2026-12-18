import 'dart:async';

import 'package:flutter/material.dart';

import 'text_rules.dart';

/// 한 머리글 안의 흘림 글들이 같은 박자로 돌게 묶는다. 짧게 흐르는 글은 가장 긴 글이 끝날 때까지 끝에서 기다린다
class MarqueeGroup {
  final _spans = <Object, Duration>{};

  Duration get longest => _spans.values.fold(Duration.zero, (a, b) => a > b ? a : b);
}

/// 한 줄 글이 폭을 넘으면 천천히 흘려 보여 준다. 처음 부분을 잠깐 보여 주고 끝까지 흐른 뒤
/// 잠깐 멈추었다가 처음으로 돌아간다 (사용자 결정 2026-12-02: 보통·작은 글자에서 머리글의 날짜 칩은
/// 줄을 바꾸지 않고, 긴 노선 이름·회사 이름은 흘려 보인다).
/// 멈춰 있는 동안에는 프레임을 그리지 않는다. 움직임 줄이기 설정이면 흘리지 않고 말줄임한다.
class MarqueeText extends StatefulWidget {
  const MarqueeText(this.text, {super.key, this.style, this.group, this.speed = 30, this.startPause = const Duration(milliseconds: 1600), this.endPause = const Duration(milliseconds: 1200)});

  final String text;
  final TextStyle? style;
  final MarqueeGroup? group;

  /// 초당 흐르는 논리 픽셀
  final double speed;
  final Duration startPause;
  final Duration endPause;

  @override
  State<MarqueeText> createState() => _MarqueeTextState();
}

class _MarqueeTextState extends State<MarqueeText> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this)..addStatusListener(_onStatus);
  Timer? _timer;
  double _overflow = 0;

  void _onStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    _timer?.cancel();
    final own = _controller.duration ?? Duration.zero;
    final wait = widget.endPause + ((widget.group?.longest ?? own) - own);
    _timer = Timer(wait, () {
      if (!mounted) return;
      _controller.value = 0;
      _schedule();
    });
  }

  void _schedule() {
    _timer?.cancel();
    _timer = Timer(widget.startPause, () {
      if (mounted && _overflow > 0) _controller.forward(from: 0);
    });
  }

  /// 넘치는 폭이 바뀌면 처음부터 다시 흘린다
  void _setOverflow(double overflow) {
    if ((overflow - _overflow).abs() < 0.5) return;
    _overflow = overflow;
    widget.group?._spans.remove(this);
    _timer?.cancel();
    _controller
      ..stop()
      ..value = 0;
    if (overflow <= 0) return;
    _controller.duration = Duration(milliseconds: (overflow / widget.speed * 1000).round().clamp(300, 60000));
    widget.group?._spans[this] = _controller.duration!;
    _schedule();
  }

  @override
  void dispose() {
    widget.group?._spans.remove(this);
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style.merge(widget.style);
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return LayoutBuilder(
      builder: (context, box) {
        final painter = TextPainter(
          // 굵은 텍스트 설정이면 그리는 글처럼 굵게 잰다
          text: TextSpan(text: widget.text, style: drawnStyle(context, style)),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          locale: Localizations.maybeLocaleOf(context),
          maxLines: 1,
        )..layout();
        final textWidth = painter.width;
        final textHeight = painter.height;
        painter.dispose();
        final over = still || !box.maxWidth.isFinite ? 0.0 : textWidth - box.maxWidth;
        // 몇 px만 넘치면 흘려도 가장자리 흐림에 첫 글자만 잘려 보인다. 폭의 6% 안이면 흘리지 않고 눈에 띄지 않게 줄여 맞춘다 (흘림 시험 2026-12-03)
        final squeeze = over > 0 && textWidth <= box.maxWidth * 1.06;
        final overflow = squeeze ? 0.0 : over;
        // 그리는 중에 애니메이션 값을 바꾸면 듣는 위젯이 그리는 도중 다시 그려 달라고 한다. 다음 프레임 앞에서 바꾼다
        if ((overflow - _overflow).abs() >= 0.5) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _setOverflow(overflow) : null);
        if (squeeze) {
          return SizedBox(
            width: box.maxWidth,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(widget.text, maxLines: 1, softWrap: false, style: widget.style),
            ),
          );
        }
        if (overflow <= 0) {
          return Text(widget.text, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis, style: widget.style);
        }
        // 글이 잘리는 쪽 끝을 짧게 흐린다. 처음에는 오른쪽만, 흐르는 동안은 양쪽, 끝에서는 왼쪽만이다 (디자인 점검 2026-12-02)
        const fade = 14.0;
        final edge = (fade / box.maxWidth).clamp(0.0, 0.3);
        return SizedBox(
          width: box.maxWidth,
          height: textHeight,
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, child) {
              final left = _controller.value > 0 ? edge : 0.0;
              final right = _controller.value < 1 ? 1 - edge : 1.0;
              return ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (rect) => LinearGradient(colors: const [Color(0x00000000), Color(0xFF000000), Color(0xFF000000), Color(0x00000000)], stops: [0, left, right, 1]).createShader(rect),
                child: child,
              );
            },
            child: ClipRect(
              child: OverflowBox(
                alignment: Alignment.centerLeft,
                minWidth: 0,
                maxWidth: double.infinity,
                child: AnimatedBuilder(
                  animation: _controller,
                  builder: (context, child) => Transform.translate(offset: Offset(-_controller.value * overflow, 0), child: child),
                  child: Text(widget.text, maxLines: 1, softWrap: false, style: widget.style),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
