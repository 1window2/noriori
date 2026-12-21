import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/tap_semantics.dart';
import '../../../app/theme/tokens.dart';
import '../../../i18n/strings.g.dart';
import '../controller/journey_display.dart';
import 'line_mark.dart';

// 「경로 그림」: 후보 목록을 돕는 보조 그림 (1.1.0 후보 표시, docs/research/v1.1.0-candidate-display.md·v1.1.0-display-impl.md §2).
// - 세로 그림: 출발 위·도착 아래, 노드(역 캡슐) 사이에 갈래를 세로로 놓는다. 지금 경로의 갈래만 진하고 나머지는 흐리다(220 ms).
// - 노드는 맨 위 층이고 누름을 먹는다(아무것도 고르지 않음). 캡슐은 그 역에 닿는 갈래의 레인만 덮고, 닿지 않는 갈래의 레인 앞에서
//   멈춘다(선이 노드를 뚫지 않게). 출발·도착은 지나는 갈래가 없어 이름만큼 넓어도 된다.
// - 흐린 갈래의 선은 진한 갈래의 이름표 뒤로 지난다(바탕 가림 없음, 사용자 지적 2026-12-22).
// - 갈래 둘레(레인 폭 전체)를 넉넉히 누를 수 있다.
// - 가로 미니 그림: 같은 배치를 눕힌 띠. 시트 머리·상세 경로 줄 아래의 입구다.

/// 그림 칸의 레인 폭(글자 배율 1). 그림 칸(약 350dp)에 후보 5개(레인 5.0)까지 든다 (v1.1.0-candidate-display.md §2.2).
const figureLaneWidth = 70.0;

/// 흐린 갈래의 불투명도와 전환 시간 (v1.1.0-candidate-display.md §3).
const figureDim = 0.26;
const figureFade = Duration(milliseconds: 220);

/// 세로 경로 그림. [current]는 지금 고른 후보(없으면 null: 모든 갈래 원래 밝기). 갈래를 누르면 [onBranch]다.
class RouteFigure extends StatelessWidget {
  const RouteFigure({super.key, required this.display, required this.current, required this.onBranch});

  final JourneyDisplay display;
  final int? current;
  final ValueChanged<int> onBranch;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final tree = display.tree;
        if (tree.branches.isEmpty) return const SizedBox.shrink();
        final current = this.current;
        final runs = [for (final b in tree.branches) display.runsOf(b.id, current: current)];
        final geo = _FigureGeo.build(context, display, runs, box.maxWidth);
        final none = current == null;
        final on = none ? <int>{} : tree.paths[current].toSet();
        final tokens = context.tokens;
        final text = Theme.of(context).textTheme;
        final children = <Widget>[];
        final order = [...tree.branches.where((b) => !on.contains(b.id)), ...tree.branches.where((b) => on.contains(b.id))];
        // 1) 갈래 선(흐린 것 먼저, 진한 것 위)
        for (final branch in order) {
          final lit = none || on.contains(branch.id);
          children.add(Positioned.fill(
            key: ValueKey('figure-bar-${branch.id}'),
            child: IgnorePointer(
              child: AnimatedOpacity(
                duration: figureFade,
                curve: Curves.easeOut,
                opacity: lit ? 1 : figureDim,
                child: Stack(children: _bars(context, geo, branch, runs[branch.id], on.contains(branch.id))),
              ),
            ),
          ));
        }
        // 2) 이름표(흐린 것 먼저). 바탕을 깔지 않아 흐린 선이 글자 뒤로 지난다
        for (final branch in order) {
          final lit = none || on.contains(branch.id);
          children.add(Positioned.fill(
            key: ValueKey('figure-label-${branch.id}'),
            child: IgnorePointer(
              child: AnimatedOpacity(
                duration: figureFade,
                curve: Curves.easeOut,
                opacity: lit ? 1 : figureDim,
                child: Stack(children: _labels(context, geo, branch, runs[branch.id], on.contains(branch.id))),
              ),
            ),
          ));
        }
        // 3) 갈래 누름 자리: 레인 폭 전체(노드 띠 안쪽은 뺌)
        for (final branch in tree.branches) {
          children.add(Positioned.fromRect(
            rect: geo.hit[branch.id]!,
            child: GestureDetector(
              key: ValueKey('figure-hit-${branch.id}'),
              behavior: HitTestBehavior.opaque,
              onTap: () => onBranch(branch.id),
            ),
          ));
        }
        // 4) 노드: 맨 위 층. 누름을 먹고 아무것도 고르지 않는다
        for (final (b, band) in tree.bands.indexed) {
          for (final (j, junction) in band.indexed) {
            final rect = geo.node[(b, j)]!;
            final touching = {...junction.uppers, ...junction.lowers};
            final lit = none || touching.any(on.contains) || junction.end || junction.via;
            if (!junction.stops) {
              // 노드가 아닌 합류(그날 한쪽이 서지 않음): 이름 없이 가는 이음만
              children.add(Positioned.fromRect(
                rect: rect,
                child: IgnorePointer(
                  child: AnimatedOpacity(
                    duration: figureFade,
                    opacity: lit ? 1 : 0.3,
                    child: Center(child: Container(height: 3, color: tokens.textMuted)),
                  ),
                ),
              ));
              continue;
            }
            final name = display.nameOf(junction.node);
            children.add(Positioned.fromRect(
              rect: rect,
              child: GestureDetector(
                key: ValueKey('figure-node-$b-${junction.group}'),
                behavior: HitTestBehavior.opaque,
                onTap: () {},
                child: AnimatedOpacity(
                  duration: figureFade,
                  opacity: lit ? 1 : 0.35,
                  child: Container(
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    margin: EdgeInsets.symmetric(vertical: (rect.height - geo.capsule) / 2),
                    decoration: BoxDecoration(
                      color: junction.via ? tokens.text : tokens.paper,
                      borderRadius: BorderRadius.circular(geo.capsule / 2),
                      border: Border.all(color: tokens.text, width: junction.end ? 2.5 : 2),
                    ),
                    child: Text(
                      junction.via ? '${context.t.journey.via} · $name' : name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.labelLarge?.copyWith(
                        fontWeight: junction.end || junction.via ? FontWeight.w700 : FontWeight.w600,
                        color: junction.via ? tokens.paper : tokens.text,
                      ),
                    ),
                  ),
                ),
              ),
            ));
          }
        }
        final figure = SizedBox(width: geo.width, height: geo.height, child: Stack(clipBehavior: Clip.none, children: children));
        return geo.width > box.maxWidth + 0.5
            ? SingleChildScrollView(key: const ValueKey('figure-h'), scrollDirection: Axis.horizontal, child: figure)
            : figure;
      });

  List<Widget> _bars(BuildContext context, _FigureGeo geo, RouteBranch branch, List<FigureRun> runs, bool lit) {
    final tokens = context.tokens;
    final x = geo.barX[branch.id]!;
    final (top, bottom) = geo.span[branch.id]!;
    final cuts = geo.cuts(branch.id, runs.length);
    final width = lit ? 7.0 : 5.0;
    final out = <Widget>[];
    for (var i = 0; i < runs.length; i++) {
      final y0 = i == 0 ? top : cuts[i - 1];
      final y1 = i == runs.length - 1 ? bottom : cuts[i];
      out.add(Positioned(
        left: x - width / 2,
        top: y0,
        width: width,
        height: math.max(0, y1 - y0),
        child: ColoredBox(color: colorOfHex(runs[i].color) ?? routeNeutral(context, i)),
      ));
    }
    // 갈래 안 갈아탐: 작은 고리
    for (final y in cuts) {
      out.add(Positioned(
        left: x - 5.5,
        top: y - 5.5,
        width: 11,
        height: 11,
        child: DecoratedBox(
          decoration: BoxDecoration(shape: BoxShape.circle, color: tokens.paper, border: Border.all(color: tokens.text, width: 2)),
        ),
      ));
    }
    return out;
  }

  List<Widget> _labels(BuildContext context, _FigureGeo geo, RouteBranch branch, List<FigureRun> runs, bool lit) {
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final t = context.t.journey;
    final left = geo.labelX[branch.id]!;
    final labelTop = geo.labelTop[branch.id]!;
    final cuts = geo.cuts(branch.id, runs.length);
    // 진한 갈래 이름표는 옆 레인 위로 넓힌다(바탕은 깔지 않는다)
    final width = lit ? math.min(geo.width - left - 4, geo.labelW * 3 + 40) : geo.labelW;
    final out = <Widget>[];
    for (var i = 1; i < runs.length; i++) {
      final y = cuts[i - 1];
      out.add(Positioned(
        left: left,
        top: y - geo.tickH / 2,
        width: width,
        height: geo.tickH,
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(display.nameOf(runs[i].from),
              maxLines: 1, overflow: TextOverflow.ellipsis, style: text.bodySmall?.copyWith(color: tokens.textMuted)),
        ),
      ));
    }
    for (var i = 0; i < runs.length; i++) {
      final y = labelTop + i * (geo.runH + geo.tickH);
      final run = runs[i];
      out.add(Positioned(
        left: left,
        top: y,
        width: width,
        height: geo.runH,
        child: Align(
          alignment: Alignment.topLeft,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  LineMark(code: run.code, shape: run.shape, color: run.color, size: 16, neutral: i),
                  if (lit) ...[
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(run.name,
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                    ),
                  ],
                ],
              ),
              Text('${kmLabel(run.meters)} km', maxLines: 1, style: text.bodySmall?.copyWith(color: tokens.textMuted)),
            ],
          ),
        ),
      ));
    }
    if (runs.isEmpty) out.add(Positioned(left: left, top: labelTop, child: Text(t.figure, style: text.bodySmall)));
    return out;
  }
}

/// 그림 배치 값.
final class _FigureGeo {
  _FigureGeo({
    required this.width,
    required this.height,
    required this.capsule,
    required this.runH,
    required this.tickH,
    required this.labelW,
  });

  final double width;
  final double height;
  final double capsule;
  final double runH;
  final double tickH;
  final double labelW;
  final barX = <int, double>{};
  final labelX = <int, double>{};
  final labelTop = <int, double>{};
  final span = <int, (double, double)>{};
  final hit = <int, Rect>{};
  final node = <(int, int), Rect>{};

  /// 갈래 [branch]의 계통 묶음 경계 높이([count] − 1개).
  List<double> cuts(int branch, int count) => [
        for (var i = 1; i < count; i++) labelTop[branch]! + i * (runH + tickH) - tickH / 2,
      ];

  static _FigureGeo build(BuildContext context, JourneyDisplay display, List<List<FigureRun>> runs, double maxWidth) {
    final tree = display.tree;
    final s = MediaQuery.textScalerOf(context).scale(1);
    final bandH = 40 * s;
    final capsule = 28 * s;
    final runH = 40 * s;
    final tickH = 22 * s;
    // 흐린 갈래는 기호·km만, 진한(지금 경로) 갈래만 이름까지 쓰고 옆 레인 위로 넓힌다. 그래서 레인은 좁게 둔다
    final laneMin = figureLaneWidth * s;
    final lanes = math.max(1.0, tree.lanes);
    final width = math.max(maxWidth, lanes * laneMin);
    final laneW = width / lanes;
    double labelH(RouteBranch b) {
      final n = math.max(1, runs[b.id].length);
      return n * runH + (n - 1) * tickH + 8;
    }

    final rowH = List<double>.filled(tree.rows + 2, 0);
    for (var r = 1; r <= tree.rows; r++) {
      var most = 28 * s;
      final bundles = <int, double>{};
      for (final b in tree.branches.where((b) => b.layer == r)) {
        if (b.bundle != null) {
          bundles[b.bundle!] = (bundles[b.bundle!] ?? 0) + labelH(b);
        } else {
          most = math.max(most, labelH(b));
        }
      }
      for (final h in bundles.values) {
        most = math.max(most, h);
      }
      rowH[r] = most;
    }
    final bandTop = List<double>.filled(tree.rows + 1, 0);
    final rowTop = List<double>.filled(tree.rows + 2, 0);
    var y = 0.0;
    for (var b = 0; b <= tree.rows; b++) {
      bandTop[b] = y;
      y += bandH;
      if (b < tree.rows) {
        rowTop[b + 1] = y;
        y += rowH[b + 1];
      }
    }
    final geo = _FigureGeo(width: width, height: y, capsule: capsule, runH: runH, tickH: tickH, labelW: laneW - 28);
    final startBand = <int, int>{};
    final bundleTop = <int, double>{};
    double xOf(double lane) => lane * laneW + 18;
    // 묶음(같은 두 노드 사이 나란한 갈래)의 막대 수. 이름표는 묶음의 마지막 막대 오른쪽에서 시작한다(막대가 글자를 가리지 않게)
    final bundleBars = <int, int>{};
    for (final b in tree.branches) {
      if (b.bundle case final id?) bundleBars[id] = math.max(bundleBars[id] ?? 0, b.bundleIndex + 1);
    }
    for (final b in tree.branches) {
      final x = xOf(b.x) + b.bundleIndex * 9;
      geo.barX[b.id] = x;
      geo.labelX[b.id] = xOf(b.x) + ((b.bundle == null ? 1 : bundleBars[b.bundle]!) - 1) * 9 + 7;
      // 층을 건너뛰는 이음(앞 갈래가 더 위 띠에서 끝남)은 이 갈래 막대를 그 띠까지 늘려 잇는다
      final from = b.preds.map((p) => p < 0 ? 0 : tree.branches[p].last).fold(b.layer - 1, math.min);
      startBand[b.id] = from;
      final top = bandTop[from] + bandH / 2;
      final bottom = bandTop[b.last] + bandH / 2;
      geo.span[b.id] = (top, bottom);
      var lt = rowTop[b.layer] + 4;
      if (b.bundle != null) {
        lt += bundleTop[b.bundle!] ?? 0;
        bundleTop[b.bundle!] = (bundleTop[b.bundle!] ?? 0) + labelH(b);
      }
      geo.labelTop[b.id] = lt;
      // 누름 자리: 레인 폭 전체, 노드 띠 안쪽은 뺀다. 묶음은 제 이름표 높이만
      final left = b.x * laneW + 2;
      geo.hit[b.id] = b.bundle != null
          ? Rect.fromLTWH(left, lt - 4, laneW - 4, labelH(b))
          : Rect.fromLTRB(left, top + bandH / 2, left + laneW - 4, math.max(top + bandH / 2 + 1, bottom - bandH / 2));
    }
    // 노드 캡슐: 닿는 갈래의 막대를 덮고, 닿지 않고 이 띠를 지나는 갈래의 막대 앞에서 멈춘다. 이름이 모자라면 그 안에서만 넓힌다
    final style = Theme.of(context).textTheme.labelLarge;
    final intruding = {for (final i in tree.intrusions) (i.band, i.junction, i.branch)};
    for (final (b, band) in tree.bands.indexed) {
      for (final (j, junction) in band.indexed) {
        final touching = {...junction.uppers, ...junction.lowers};
        final xs = [for (final id in touching) geo.barX[id]!];
        var left = (xs.isEmpty ? xOf(junction.lo) : xs.reduce(math.min)) - 14;
        var right = (xs.isEmpty ? xOf(junction.hi) : xs.reduce(math.max)) + 14;
        if (junction.via) {
          left = 4;
          right = width - 4;
        } else if (junction.stops) {
          // 이 띠를 세로로 지나는 다른 갈래(침범으로 남은 것은 뺌)
          final passing = [
            for (final other in tree.branches)
              if (!touching.contains(other.id) && startBand[other.id]! < b && b < other.last && !intruding.contains((b, j, other.id)))
                geo.barX[other.id]!,
          ];
          final xl = xs.isEmpty ? left : xs.reduce(math.min);
          final xr = xs.isEmpty ? right : xs.reduce(math.max);
          final minLeft = [for (final x in passing) if (x < xl) x + 6].fold(2.0, math.max);
          final maxRight = [for (final x in passing) if (x > xr) x - 6].fold(width - 2, math.min);
          left = math.max(left, minLeft);
          right = math.min(right, maxRight);
          final painter = TextPainter(
            text: TextSpan(text: display.nameOf(junction.node), style: style),
            textDirection: TextDirection.ltr,
            textScaler: MediaQuery.textScalerOf(context),
            maxLines: 1,
          )..layout();
          final need = painter.width + 24;
          painter.dispose();
          // 모자라면 양쪽으로 고르게, 막힌 쪽은 다른 쪽으로 넓힌다
          var short = need - (right - left);
          if (short > 0) {
            final growL = math.min(short / 2, left - minLeft);
            left -= growL;
            short -= growL;
            final growR = math.min(short, maxRight - right);
            right += growR;
            short -= growR;
            left -= math.min(short, left - minLeft);
          }
        }
        geo.node[(b, j)] = Rect.fromLTRB(left, bandTop[b], math.max(left + 2 * capsule / 2, right), bandTop[b] + bandH);
      }
    }
    return geo;
  }
}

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
  int? _from;

  @override
  void didUpdateWidget(MiniRouteMap old) {
    super.didUpdateWidget(old);
    if (old.display.tree != widget.display.tree) {
      _from = widget.current;
      _anim.value = 1;
    } else if (old.current != widget.current) {
      _from = old.current;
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
    final colors = [
      for (final b in tree.branches)
        () {
          final runs = display.runsOf(b.id, current: current);
          return (
            pieces: [for (final (i, run) in runs.indexed) (meters: run.meters, color: colorOfHex(run.color) ?? routeNeutral(context, i))],
          );
        }(),
    ];
    final height = math.max(26.0, (tree.lanes - 1) * 9 + 16);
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
                  from: _from ?? current,
                  to: current,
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

class _MiniPainter extends CustomPainter {
  _MiniPainter({required this.tree, required this.pieces, required this.from, required this.to, required this.t, required this.tokens});

  final RouteTree tree;
  final List<List<({int meters, Color color})>> pieces;
  final int? from;
  final int? to;
  final double t;
  final AppTokens tokens;

  double _weight(int? cand, int branch) =>
      cand == null || cand >= tree.paths.length ? 0 : (tree.paths[cand].contains(branch) ? 1 : 0);

  double _lit(int branch) => _weight(from, branch) + (_weight(to, branch) - _weight(from, branch)) * t;

  @override
  void paint(Canvas canvas, Size size) {
    final rows = math.max(1, tree.rows);
    const padX = 6.0;
    const padY = 6.0;
    double bx(int b) => padX + b * (size.width - 2 * padX) / rows;
    final lanes = tree.lanes;
    final gap = lanes <= 1 ? 0.0 : (size.height - 2 * padY) / (lanes - 1);
    double ly(RouteBranch b) => (lanes <= 1 ? size.height / 2 : padY + b.x * gap) + b.bundleIndex * 2.5;
    // 접점 높이: 닿는 갈래 레인의 가운데
    final jy = <(int, int), double>{};
    for (final (b, band) in tree.bands.indexed) {
      for (final (j, junction) in band.indexed) {
        final ys = [for (final id in {...junction.uppers, ...junction.lowers}) ly(tree.branches[id])];
        jy[(b, j)] = ys.isEmpty ? size.height / 2 : (ys.reduce(math.min) + ys.reduce(math.max)) / 2;
      }
    }
    double? junctionY(int band, int branch, {required bool lower}) {
      if (band < 0 || band >= tree.bands.length) return null;
      for (final (j, junction) in tree.bands[band].indexed) {
        if ((lower ? junction.lowers : junction.uppers).contains(branch)) return jy[(band, j)];
      }
      return null;
    }

    final paths = <int, (Path, double, double, double)>{};
    for (final b in tree.branches) {
      final startBand = b.preds.map((p) => p < 0 ? 0 : tree.branches[p].last).fold(b.layer - 1, math.min);
      final y1 = ly(b);
      final y0 = junctionY(startBand, b.id, lower: true) ?? y1;
      final y3 = junctionY(b.last, b.id, lower: false) ?? y1;
      final x0 = bx(startBand);
      final x3 = bx(b.last);
      final d = math.min(12.0, (x3 - x0) / 3);
      final path = Path()
        ..moveTo(x0, y0)
        ..cubicTo(x0 + d * 0.6, y0, x0 + d * 0.4, y1, x0 + d, y1)
        ..lineTo(x3 - d, y1)
        ..cubicTo(x3 - d * 0.4, y1, x3 - d * 0.6, y3, x3, y3);
      paths[b.id] = (path, x0, x3, y1);
    }
    final none = to == null && from == null;
    // 1) 흐린 회색 바탕(고른 것이 없으면 모두 보통 회색)
    for (final b in tree.branches) {
      final lit = _lit(b.id);
      if (lit >= 0.999) continue;
      canvas.drawPath(
        paths[b.id]!.$1,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = none ? 2.6 : 2
          ..strokeCap = StrokeCap.round
          ..color = tokens.textMuted.withValues(alpha: (none ? 0.8 : 0.4) * (1 - lit)),
      );
    }
    // 2) 지금 경로: 계통 묶음마다 노선 색, km 비례로 가로를 나눈다
    final order = [...tree.branches]..sort((a, b) => _lit(a.id).compareTo(_lit(b.id)));
    for (final b in order) {
      final lit = _lit(b.id);
      if (lit <= 0.001) continue;
      final (path, x0, x3, y1) = paths[b.id]!;
      final list = pieces[b.id];
      final total = math.max(1, list.fold(0, (sum, p) => sum + p.meters));
      var at = x0;
      final cuts = <double>[];
      for (final (i, piece) in list.indexed) {
        final next = i == list.length - 1 ? x3 + 4 : at + (x3 - x0) * piece.meters / total;
        canvas.save();
        canvas.clipRect(Rect.fromLTRB(i == 0 ? x0 - 4 : at, -10, next, size.height + 10));
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2 + 2.5 * lit
            ..strokeCap = StrokeCap.round
            ..color = piece.color.withValues(alpha: lit),
        );
        canvas.restore();
        if (i > 0) cuts.add(at);
        at = next;
      }
      for (final x in cuts) {
        canvas.drawCircle(Offset(x, y1), 2.4, Paint()..color = tokens.paper.withValues(alpha: lit));
        canvas.drawCircle(
          Offset(x, y1),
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
      for (final (j, junction) in band.indexed) {
        if (!junction.stops) continue;
        final c = Offset(bx(b), jy[(b, j)]!);
        final lit = junction.end || junction.via || none
            ? 1.0
            : {...junction.uppers, ...junction.lowers}.map(_lit).fold(0.0, math.max) * 0.65 + 0.35;
        final ink = tokens.text.withValues(alpha: lit);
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
  bool shouldRepaint(_MiniPainter old) => old.t != t || old.from != from || old.to != to || old.tree != tree || old.pieces != pieces;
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
                      Flexible(child: Text(label!, maxLines: 1, overflow: TextOverflow.ellipsis, style: text.labelLarge?.copyWith(color: accent))),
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
