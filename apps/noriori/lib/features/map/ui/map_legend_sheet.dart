import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/session_providers.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../app/widgets/pills.dart';
import '../../../app/widgets/tap_semantics.dart';
import '../../../i18n/strings.g.dart';
import '../map_style.dart';

/// 범례 단추가 보이는가. 시트가 지도의 반 이상을 덮으면 숨긴다
bool legendButtonVisible({required double sheetHeight, required double mapHeight}) => sheetHeight < mapHeight * 0.5;

/// 지도 범례 시트를 연다 (DESIGN §7.2). 다른 시트처럼 끌기 손잡이는 없고 화면 높이의 7할까지다.
Future<void> showMapLegend(BuildContext context, {required bool showClosed, required bool heat, int? year, bool planned = false}) =>
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: context.tokens.paper,
      isScrollControlled: true,
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
      builder: (_) => MapLegend(showClosed: showClosed, heat: heat, year: year, planned: planned),
    );

/// 지도의 범례 단추. 예정 기록이 있는가를 처음부터 지켜본다. 누를 때 한 번 읽으면 통계 탭을 열기 전에는
/// 아직 값이 없어, 앱을 켜고 처음 누른 범례에 「곧 탈 구간」이 빠졌다(v1.0.4 시뮬레이터 시험 2026-12-21)
class MapLegendAnchor extends ConsumerWidget {
  const MapLegendAnchor({super.key, required this.visible, required this.showClosed, required this.heat, this.year});

  final bool visible;
  final bool showClosed;
  final bool heat;
  final int? year;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final planned = ref.watch(plannedSummaryProvider.select((summary) => (summary.value?.rides ?? 0) > 0));
    return MapLegendButton(
      visible: visible,
      onPressed: () => showMapLegend(context, showClosed: showClosed, heat: heat, year: year, planned: planned),
    );
  }
}

/// 왼쪽 아래 범례 단추. 44dp 누름 자리 가운데 32dp 둥근 판에 세 줄(녹색·파랑·회색) 아이콘이다. 글자가 없어 언어와 상관없다.
class MapLegendButton extends StatelessWidget {
  const MapLegendButton({super.key, required this.visible, required this.onPressed});

  final bool visible;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return AnimatedOpacity(
      opacity: visible ? 1 : 0,
      duration: const Duration(milliseconds: 180),
      child: IgnorePointer(
        ignoring: !visible,
        child: ExcludeSemantics(
          excluding: !visible,
          child: TapSemantics(
            label: context.t.map.legend,
            onTap: onPressed,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onPressed,
              child: SizedBox.square(
                dimension: 44,
                child: Center(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: tokens.paper,
                      shape: BoxShape.circle,
                      border: Border.all(color: tokens.hairline),
                      boxShadow: softShadow,
                    ),
                    child: SizedBox.square(
                      dimension: 32,
                      child: Center(
                        child: CustomPaint(size: const Size.square(18), painter: LegendIconPainter(tokens)),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 범례 단추의 아이콘: 둥근 끝의 가로 막대 셋(JR 녹색, 그 밖 파랑, 안 탄 회색).
class LegendIconPainter extends CustomPainter {
  const LegendIconPainter(this.tokens);

  final AppTokens tokens;

  @override
  void paint(Canvas canvas, Size size) {
    final bar = size.height / 6;
    for (final (i, color) in [tokens.lineRiddenJr, tokens.lineRidden, tokens.lineUnridden].indexed) {
      final y = size.height * (i + 1) / 4;
      canvas.drawLine(
        Offset(bar / 2 + 1, y),
        Offset(size.width - bar / 2 - 1, y),
        Paint()
          ..color = color
          ..strokeWidth = bar
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(LegendIconPainter old) => old.tokens != tokens;
}

/// 범례 내용. 한 줄에 견본 하나와 이름 하나를 쌓아 좁은 폭과 큰 글자에서도 넘치지 않는다.
/// 견본은 지도와 같은 토큰·굵기(z11 선 굵기, 점선 비율, 역 원·반반 표식·꼬리)로 그린다.
/// 폐선 묶음은 늘 보이고, 폐선을 끄면 흐리게 하고 「표시 꺼짐」을 단다. 켜고 끄는 단추는 지도의 칩 하나뿐이다
class MapLegend extends StatelessWidget {
  const MapLegend({super.key, required this.showClosed, required this.heat, this.year, this.planned = false});

  final bool showClosed;
  final bool heat;
  final int? year;

  /// 예정 기록(「곧 탈 구간」)이 있다. 있을 때만 그 흐린 실선 줄을 단다 (DESIGN §5.5)
  final bool planned;

  @override
  Widget build(BuildContext context) {
    final t = context.t.map;
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(header: true, child: Text(t.legend, style: text.titleMedium)),
            _Group(
              title: t.legendLines,
              rows: [
                _Row(label: t.legendRiddenJr, swatch: _LineSwatch(color: tokens.lineRiddenJr, width: 3.2)),
                _Row(label: t.legendRiddenOther, swatch: _LineSwatch(color: tokens.lineRidden, width: 3.2)),
                if (planned)
                  _Row(
                    label: context.t.planned.legend,
                    swatch: _PlannedSwatch(left: tokens.mapLinePlannedJr, right: tokens.mapLinePlanned, width: plannedWidths[2].toDouble()),
                  ),
                _Row(label: t.legendUnridden, swatch: _LineSwatch(color: tokens.lineUnridden, width: 1.4)),
              ],
            ),
            _Group(
              title: t.legendStations,
              rows: [
                _Row(label: t.legendPassed, swatch: _DotSwatch(color: tokens.lineRidden, center: tokens.surface, radius: 5, stroke: 1.5)),
                _Row(label: t.legendStepped, swatch: _DotSwatch(color: tokens.lineRidden, center: tokens.lineRidden, radius: 5, stroke: 1.5)),
                _Row(label: t.legendTransfer, swatch: _DotSwatch(color: tokens.lineUnridden, center: tokens.surface, radius: 7, stroke: 2)),
                _Row(label: t.legendMixed, swatch: _SplitSwatch(left: tokens.lineRiddenJr, right: tokens.lineRidden, radius: 5, stroke: 1.5)),
              ],
            ),
            _Group(
              title: context.t.map.closed,
              off: showClosed ? null : t.legendOff,
              rows: [
                _Row(label: t.legendClosedRidden, swatch: _LineSwatch(color: tokens.lineClosedRidden, width: 3.2 * 0.8)),
                _Row(label: t.legendClosedUnridden, swatch: _LineSwatch(color: tokens.lineClosedUnridden, width: 1.6, dash: const [3, 2])),
                _Row(label: t.legendClosedUnknown, swatch: _TailSwatch(color: tokens.lineClosedUnridden)),
              ],
            ),
            _Group(
              title: t.legendOther,
              rows: [
                _Row(label: t.legendWalk, swatch: _LineSwatch(color: tokens.walkTransfer, width: 1.5, dash: const [1, 2], round: true)),
                if (heat) _Row(label: '${t.legendHeat} 0%–50%+', swatch: _HeatSwatch(color: tokens.lineRidden)),
              ],
              note: year == null ? null : t.yearHint,
            ),
          ],
        ),
      ),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.title, required this.rows, this.off, this.note});

  final String title;
  final List<Widget> rows;

  /// 지도에서 꺼진 묶음의 꼬리표. 있으면 묶음을 흐리게 그린다
  final String? off;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final label = off;
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...rows,
        if (note case final note?)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(note, style: text.bodySmall?.copyWith(color: tokens.textMuted)),
          ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Semantics(header: true, child: Text(title, style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700, color: tokens.textMuted))),
              if (label != null)
                DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: tokens.hairline),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    child: Text(label, style: text.labelSmall?.copyWith(color: tokens.textMuted)),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          if (label != null) Opacity(opacity: 0.45, child: body) else body,
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.swatch});

  final String label;
  final CustomPainter swatch;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        spacing: 12,
        children: [
          // 견본은 지도 땅 위에 그린다. 지도에서 보는 대비 그대로다
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: ColoredBox(
              color: tokens.land,
              child: CustomPaint(size: const Size(44, 24), painter: swatch),
            ),
          ),
          Expanded(child: Text(label, style: Theme.of(context).textTheme.bodyMedium)),
        ],
      ),
    );
  }
}

/// 선 견본. [dash]는 지도의 `line-dasharray`처럼 선 굵기의 배수다.
class _LineSwatch extends CustomPainter {
  const _LineSwatch({required this.color, required this.width, this.dash, this.round = false});

  final Color color;
  final double width;
  final List<double>? dash;
  final bool round;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = width
      ..strokeCap = round || dash == null ? StrokeCap.round : StrokeCap.butt;
    final y = size.height / 2;
    const inset = 6.0;
    final pattern = dash;
    if (pattern == null) {
      canvas.drawLine(Offset(inset, y), Offset(size.width - inset, y), paint);
      return;
    }
    final on = pattern[0] * width, off = pattern[1] * width;
    for (var x = inset; x < size.width - inset; x += on + off) {
      canvas.drawLine(Offset(x, y), Offset(math.min(x + on, size.width - inset), y), paint);
    }
  }

  @override
  bool shouldRepaint(_LineSwatch old) => old.color != color || old.width != width || old.dash != dash || old.round != round;
}

/// 「곧 탈 구간」 견본. 지도와 같은 둥근 끝 흐린 실선이고 앞 반은 JR(녹색), 뒤 반은 그 밖(파랑)이다.
class _PlannedSwatch extends CustomPainter {
  const _PlannedSwatch({required this.left, required this.right, required this.width});

  final Color left;
  final Color right;
  final double width;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    const inset = 6.0;
    final middle = size.width / 2;
    // 한 줄을 반씩 잘라 칠한다. 가운데에서 둥근 끝이 겹치지 않는다
    for (final (color, clip) in [(left, Rect.fromLTRB(0, 0, middle, size.height)), (right, Rect.fromLTRB(middle, 0, size.width, size.height))]) {
      final paint = Paint()
        ..color = color
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round;
      canvas
        ..save()
        ..clipRect(clip)
        ..drawLine(Offset(inset, y), Offset(size.width - inset, y), paint)
        ..restore();
    }
  }

  @override
  bool shouldRepaint(_PlannedSwatch old) => old.left != left || old.right != right || old.width != width;
}

/// 역 원 견본. 지나감은 바탕색 가운데에 색 테, 밟음은 꽉 찬 원이다 (DESIGN §5.3)
class _DotSwatch extends CustomPainter {
  const _DotSwatch({required this.color, required this.center, required this.radius, required this.stroke});

  final Color color;
  final Color center;
  final double radius;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final at = size.center(Offset.zero);
    canvas
      ..drawCircle(at, radius + stroke, Paint()..color = color)
      ..drawCircle(at, radius, Paint()..color = center);
  }

  @override
  bool shouldRepaint(_DotSwatch old) => old.color != color || old.center != center || old.radius != radius || old.stroke != stroke;
}

/// 반반 표식 견본: 왼쪽 JR 녹색, 오른쪽 그 밖 파랑의 꽉 찬 반원.
class _SplitSwatch extends CustomPainter {
  const _SplitSwatch({required this.left, required this.right, required this.radius, required this.stroke});

  final Color left;
  final Color right;
  final double radius;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final at = size.center(Offset.zero);
    final outer = Rect.fromCircle(center: at, radius: radius + stroke);
    canvas
      ..drawArc(outer, math.pi / 2, math.pi, true, Paint()..color = left)
      ..drawArc(outer, -math.pi / 2, math.pi, true, Paint()..color = right);
  }

  @override
  bool shouldRepaint(_SplitSwatch old) => old.left != left || old.right != right || old.radius != radius || old.stroke != stroke;
}

/// 위치 미확인 폐선의 꼬리 견본. 지도의 꼬리(map_home_screen의 _tail)를 눕혀 그린다: 끝으로 갈수록 사라지는 점선 셋이다 (DESIGN §7.3)
class _TailSwatch extends CustomPainter {
  const _TailSwatch({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    for (var dash = 0; dash < 3; dash++) {
      // 지도의 꼬리는 3배 그림의 7px 점선을 16px 간격으로 그린다
      final x = 10 + dash * 16 / 3;
      canvas.drawLine(
        Offset(x, y),
        Offset(x + 7 / 3, y),
        Paint()
          ..color = color.withValues(alpha: 1 - dash * .3)
          ..strokeWidth = 7 / 3
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(_TailSwatch old) => old.color != color;
}

/// 히트맵 견본. 칠하는 네 단계와 같은 옅기다.
class _HeatSwatch extends CustomPainter {
  const _HeatSwatch({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final step = (size.width - 8) / heatLevels.length;
    for (final (i, opacity) in heatLevels.indexed) {
      canvas.drawRect(
        Rect.fromLTWH(4 + i * step, size.height / 2 - 5, step - 1, 10),
        Paint()..color = color.withValues(alpha: opacity),
      );
    }
  }

  @override
  bool shouldRepaint(_HeatSwatch old) => old.color != color;
}
