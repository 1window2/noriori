import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../app/widgets/tap_semantics.dart';
import '../../../i18n/strings.g.dart';
import '../controller/journey_display.dart';
import 'hue_fade.dart';
import 'line_mark.dart';
import 'route_figure.dart' show figureFade;

// 경로 그림(`route_figure.dart`)과 같은 배치를 눕힌 미니 띠와, 그것을 담은 입구(시트 머리·상세 경로 줄 아래).

/// 가로 미니 그림: 출발 왼쪽·도착 오른쪽, 레인은 세로 그림과 같은 자리. 지금 경로만 노선 색으로 진하고 나머지는 흐린 회색(220 ms).
/// 고른 것이 없으면 모두 같은 회색이다. 띠 전체가 하나의 입구라 갈래 누름은 없다.
class MiniRouteMap extends StatefulWidget {
  const MiniRouteMap({super.key, required this.display, required this.current, this.names = true});

  final JourneyDisplay display;
  final int? current;

  /// 양 끝 아래에 출발·도착 이름을 단다.
  final bool names;

  @override
  State<MiniRouteMap> createState() => _MiniRouteMapState();
}

class _MiniRouteMapState extends State<MiniRouteMap> with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(vsync: this, duration: figureFade, value: 1);
  List<int>? _from;

  @override
  void didUpdateWidget(MiniRouteMap old) {
    super.didUpdateWidget(old);
    if (old.display.tree != widget.display.tree) {
      _from = widget.display.pathOf(widget.current);
      _anim.value = 1;
    } else if (!listEquals(old.display.pathOf(old.current), widget.display.pathOf(widget.current))) {
      _from = old.display.pathOf(old.current);
      _anim.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final display = widget.display;
    final tree = display.tree;
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final current = widget.current;
    final path = display.pathOf(current);
    final colors = [
      for (final b in tree.branches)
        () {
          final travel = display.runsOf(b.id, current: current);
          final runs = b.up ? travel.reversed.toList() : travel;
          return (
            pieces: [
              for (final (i, run) in runs.indexed)
                (meters: run.meters, hues: hueBands(b.up ? run.hues.reversed : run.hues, routeNeutral(context, i))),
            ],
          );
        }(),
    ];
    final height = math.max(26.0, (tree.lanes - 1) * 12 + 16);
    final small = text.labelSmall?.copyWith(color: tokens.textMuted);
    final legs = display.choices.isEmpty ? const <JourneyLeg>[] : display.choices.first.journey.legs;
    return ExcludeSemantics(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: height,
            child: AnimatedBuilder(
              animation: _anim,
              builder: (context, _) => CustomPaint(
                size: Size.infinite,
                painter: _MiniPainter(
                  tree: tree,
                  pieces: [for (final c in colors) c.pieces],
                  from: _from,
                  to: path,
                  t: Curves.easeOut.transform(_anim.value),
                  tokens: tokens,
                ),
              ),
            ),
          ),
          if (widget.names && legs.isNotEmpty)
            Row(
              spacing: 8,
              children: [
                Expanded(
                  child: Text(display.choices.first.labels.firstOrNull?.from ?? '',
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: small),
                ),
                Expanded(
                  child: Text(display.choices.first.labels.lastOrNull?.to ?? '',
                      maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.end, style: small),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// 미니 그림에서 길이 [length]의 선을 묶음마다 [meters]에 비례해 나누는 자리. 묶음 사이 고리는 선 위에 서고, 양 끝 노드와 서로에게서
/// 떨어진다(짧은 묶음도 보이게).
///
/// 고리마다 떼는 거리를 먼저 주고 남은 길이(slack) 안에서만 자리를 옮긴다. 앞 고리가 옮긴 만큼이 다음 고리의 아래 끝이고 위 끝은 늘
/// slack이라, 고리가 아무리 많고 선이 짧아도 아래 끝이 위 끝을 넘지 않는다.
@visibleForTesting
List<double> miniCuts(double length, List<int> meters) {
  final total = math.max(1, meters.fold(0, (sum, m) => sum + m));
  final apart = math.min(9.0, length / (meters.length + 1));
  final slack = math.max(0.0, length - apart * meters.length);
  final cuts = <double>[];
  var moved = 0.0;
  var sum = 0;
  for (final (i, m) in meters.take(meters.length - 1).indexed) {
    sum += m;
    final least = apart * (i + 1);
    moved = (length * sum / total - least).clamp(moved, slack);
    cuts.add(least + moved);
  }
  return cuts;
}

class _MiniPainter extends CustomPainter {
  _MiniPainter({required this.tree, required this.pieces, required this.from, required this.to, required this.t, required this.tokens});

  final RouteTree tree;
  final List<List<({int meters, List<HueBand> hues})>> pieces;

  /// 앞 경로와 지금 경로의 갈래(고른 것이 없으면 null).
  final List<int>? from;
  final List<int>? to;
  final double t;
  final AppTokens tokens;

  double _weight(List<int>? path, int branch) => path != null && path.contains(branch) ? 1 : 0;

  /// 고른 것이 없는 정도(1이면 모두 같은 회색).
  double get _none => lerpDouble(from == null ? 1 : 0, to == null ? 1 : 0, t)!;

  double _lit(int branch) => _weight(from, branch) + (_weight(to, branch) - _weight(from, branch)) * t;

  @override
  void paint(Canvas canvas, Size size) {
    final rows = math.max(1, tree.rows);
    const padX = 6.0;
    const padY = 6.0;
    double bx(int b) => padX + b * (size.width - 2 * padX) / rows;
    final lanes = tree.lanes;
    final gap = lanes <= 1 ? 0.0 : (size.height - 2 * padY) / (lanes - 1);
    double ly(double lane) => lanes <= 1 ? size.height / 2 : padY + lane * gap;
    // 접점 높이: 닿는 자리의 가운데. 닿는 막대는 그 점으로 모이고, 닿지 않는 막대는 세로 그림과 같은 쪽으로 비켜 지난다
    double jy(RouteJunction junction) => ly((junction.lo + junction.hi) / 2);
    double endOf(RouteBranch b, int band) =>
        jy(tree.bands[band].firstWhere((j) => (band == b.top ? j.lowers : j.uppers).contains(b.id)));
    // 굽이 길이: 띠마다 모든 막대가 같아야 차례가 지켜진다
    final d = math.min(12.0, (bx(1) - bx(0)) / 3);
    final paths = <int, Path>{};
    for (final b in tree.branches) {
      final off = b.bundleIndex * 2.5;
      final path = Path();
      final x0 = bx(b.top);
      if (b.loop) {
        final [near, far] = [for (final lane in b.rowX) ly(lane)];
        final y0 = endOf(b, b.top);
        final turn = x0 + (bx(1) - bx(0)) * 0.6;
        path
          ..moveTo(x0, y0)
          ..cubicTo(x0 + d * 0.5, y0, x0 + d * 0.5, near, x0 + d, near)
          ..lineTo(turn, near)
          ..arcToPoint(Offset(turn, far), radius: Radius.circular((far - near).abs() / 2))
          ..lineTo(x0 + d, far)
          ..cubicTo(x0 + d * 0.5, far, x0 + d * 0.5, y0, x0, y0);
        paths[b.id] = path;
        continue;
      }
      var at = endOf(b, b.top);
      path.moveTo(x0, at);
      for (var r = b.top + 1; r <= b.bottom; r++) {
        final row = ly(b.rowX[r - b.top - 1]) + off;
        final next = r == b.bottom ? endOf(b, r) : ly(b.bandX[r - b.top]) + off;
        final from = bx(r - 1);
        final to = bx(r);
        path
          ..cubicTo(from + d * 0.5, at, from + d * 0.5, row, from + d, row)
          ..lineTo(to - d, row)
          ..cubicTo(to - d * 0.5, row, to - d * 0.5, next, to, next);
        at = next;
      }
      paths[b.id] = path;
    }
    final none = _none;
    // 1) 흐린 회색 바탕(고른 것이 없으면 모두 보통 회색)
    for (final b in tree.branches) {
      final lit = _lit(b.id);
      if (lit >= 0.999) continue;
      canvas.drawPath(
        paths[b.id]!,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2 + 0.6 * none
          ..strokeCap = StrokeCap.round
          ..color = tokens.textMuted.withValues(alpha: (0.4 + 0.4 * none) * (1 - lit)),
      );
    }
    // 2) 지금 경로: 계통 묶음마다 노선 색, km 비례로 선의 길이를 나눈다
    final order = [...tree.branches]..sort((a, b) => _lit(a.id).compareTo(_lit(b.id)));
    for (final b in order) {
      final lit = _lit(b.id);
      if (lit <= 0.001) continue;
      // 자리가 아주 좁으면 선의 길이가 0이다
      final metric = paths[b.id]!.computeMetrics().firstOrNull;
      if (metric == null || metric.length <= 0) continue;
      final list = pieces[b.id];
      final cuts = miniCuts(metric.length, [for (final piece in list) piece.meters]);
      for (final (i, piece) in list.indexed) {
        final from = i == 0 ? 0.0 : cuts[i - 1];
        final to = i == list.length - 1 ? metric.length : cuts[i];
        void line(double a, double b, Color color, StrokeCap cap, double width) => canvas.drawPath(
              metric.extractPath(a, b),
              Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = width
                ..strokeCap = cap
                ..color = color.withValues(alpha: lit),
            );
        void draw(double a, double b, Color color, StrokeCap cap) {
          final width = 2 + 2.5 * lit;
          final edge = lineEdgeFor(color, tokens);
          line(a, b, edge ?? color, cap, width);
          if (edge != null) line(a, b, color, cap, width - 2 * hueEdge);
        }

        if (piece.hues.length == 1) {
          draw(from, to, piece.hues.single.color, StrokeCap.round);
          continue;
        }
        // 색이 바뀌는 묶음: 선이 굽으므로 길이를 따라 잘게 나눠 칠한다. 두 끝의 점·고리가 덮는 길이는 색 자리에서 뺀다
        const covered = 5.0;
        final stops = hueStops(piece.hues, math.max(1, to - from - 2 * covered));
        for (var k = 0; k + 1 < stops.length; k++) {
          final a = k == 0 ? from : from + covered + stops[k].at;
          final b = k + 2 == stops.length ? to : from + covered + stops[k + 1].at;
          if (b > a) draw(a, math.min(to, b + (k + 2 == stops.length ? 0 : 0.4)), stops[k].color, StrokeCap.butt);
        }
      }
      for (final cut in cuts) {
        final at = metric.getTangentForOffset(cut)!.position;
        canvas.drawCircle(at, 2.4, Paint()..color = tokens.paper.withValues(alpha: lit));
        canvas.drawCircle(
          at,
          2.4,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2
            ..color = tokens.text.withValues(alpha: lit),
        );
      }
    }
    // 3) 노드: 출발·도착은 꽉 찬 점, 경유는 마름모, 합류·갈림은 흰 고리. 노드 아닌 합류는 점 없음
    for (final (b, band) in tree.bands.indexed) {
      for (final junction in band) {
        if (!junction.stops) continue;
        final c = Offset(bx(b), jy(junction));
        final lit = junction.end || junction.via
            ? 1.0
            : {...junction.uppers, ...junction.lowers}.map(_lit).fold(none, math.max) * 0.65 + 0.35;
        // 고리 테두리 밑으로 선이 비치지 않게 불투명한 섞은 색을 쓴다
        final ink = Color.lerp(tokens.paper, tokens.text, lit)!;
        if (junction.end) {
          canvas.drawCircle(c, 4.5, Paint()..color = ink);
        } else if (junction.via) {
          const r = 5.0;
          canvas.drawPath(
            Path()
              ..moveTo(c.dx, c.dy - r)
              ..lineTo(c.dx + r, c.dy)
              ..lineTo(c.dx, c.dy + r)
              ..lineTo(c.dx - r, c.dy)
              ..close(),
            Paint()..color = ink,
          );
        } else {
          canvas.drawCircle(c, 3.4, Paint()..color = tokens.paper);
          canvas.drawCircle(
            c,
            3.4,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.6
              ..color = ink,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(_MiniPainter old) => old.t != t || old.from != from || old.to != to || old.tree != tree || old.pieces != pieces || old.tokens != tokens;
}

/// 미니 그림을 담은 입구. 접힌 시트 머리와 상세 경로 줄 아래가 같은 꼴을 쓴다.
class FigureEntry extends StatelessWidget {
  const FigureEntry({super.key, required this.display, required this.current, required this.onTap, this.names = true, this.label});

  final JourneyDisplay display;
  final int? current;
  final VoidCallback onTap;
  final bool names;

  /// 오른쪽 글(「펼치기」). null이면 펼침 아이콘만.
  final String? label;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final t = context.t.journey;
    final accent = Theme.of(context).colorScheme.primary;
    return TapSemantics(
      label: '${t.figure}${label == null ? '' : ', $label'}',
      onTap: onTap,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Ink(
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: tokens.hairline)),
            padding: const EdgeInsets.fromLTRB(12, 6, 8, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              spacing: 4,
              children: [
                Row(
                  spacing: 6,
                  children: [
                    Icon(Icons.account_tree_outlined, size: 16, color: tokens.textMuted),
                    Expanded(
                      child: Text(t.figure, maxLines: 1, overflow: TextOverflow.ellipsis, style: text.labelLarge?.copyWith(color: tokens.textMuted)),
                    ),
                    if (label != null)
                      Expanded(
                        child: Text(label!,
                            maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.end, style: text.labelLarge?.copyWith(color: accent)),
                      ),
                    Icon(label != null ? Icons.expand_more : Icons.open_in_full,
                        size: label != null ? 20 : 16, color: label != null ? accent : tokens.textMuted),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: MiniRouteMap(display: display, current: current, names: names),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
