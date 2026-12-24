import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/tap_semantics.dart';
import '../../../app/theme/tokens.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../i18n/strings.g.dart';
import '../controller/journey_display.dart';
import 'hue_fade.dart';
import 'line_mark.dart';
import 'walk_text.dart';

// 「경로 그림」: 후보 목록을 돕는 보조 그림 (1.1.0 후보 표시, docs/research/v1.1.0-candidate-display.md·v1.1.0-display-impl.md §2).
// - 세로 그림: 출발 위·도착 아래, 노드(역 캡슐) 사이에 갈래를 세로로 놓는다. 지금 경로의 갈래만 진하고 나머지는 흐리다(220 ms).
// - 막대는 닿는 노드에서 시작해 닿는 노드에서 끝나고, 닿지 않는 노드는 캡슐 사이 빈자리로 굽어 지난다(자리는 core의 배치가 정함).
//   막대끼리 피할 수 없이 만나면 아래 막대를 만나는 자리에서 끊어 교차로 보인다. 지금 경로의 막대는 늘 위다.
// - 노드는 맨 위 층이고 누름을 먹는다(아무것도 고르지 않음). 캡슐은 닿는 갈래를 덮고 이름만큼 넓어지되, 지나는 갈래와 옆 캡슐
//   앞에서 멈춘다. 흐린 노드도 바탕은 불투명하다(사용자 지적 2026-12-22).
// - 진한 갈래의 이름은 줄이지 않는다: 막대 오른쪽에 다 들어가면 오른쪽, 아니면 왼쪽, 양쪽 다 모자라면 넓은 쪽에서 줄을 바꾼다. 줄 수는
//   어느 후보를 골라도 같게 미리 잡아, 고를 때 그림 높이가 흔들리지 않는다.
// - 흐린 갈래의 선은 진한 갈래의 이름표 뒤로 지난다(바탕 가림 없음, 사용자 지적 2026-12-22). 기호는 다른 이름·기호와 닿지 않는다:
//   흐린 갈래의 기호는 제 막대를 따라 빈자리로 옮긴다. 어느 후보를 골라도 비는 자리가 있으면 거기라, 고를 때 흐린 기호가 옮겨 다니지
//   않는다. 자리가 없으면 거리를 빼고 기호만, 그래도 없으면 감춘다. 흐린 갈래의 갈아탐 역 이름은 제 고리 오른쪽에 서고, 다른 흐린 역
//   이름이나 다른 갈래의 고리와 닿으면 왼쪽에 선다. 거기도 막히면 감춘다.
// - 갈래 둘레(레인 폭 전체)를 넉넉히 누를 수 있다.
// - 가로 미니 그림: 같은 배치를 눕힌 띠. 시트 머리·상세 경로 줄 아래의 입구다.

/// 좁은 화면에서 레인이 줄 수 있는 폭. 이보다 좁아지면 그림을 옆으로 넘긴다. 손가락으로 누르는 자리의 가장 좁은 폭이라 글자 배율과
/// 상관없다. 더 넓게 잡으면 큰 글자에서 한 경로의 막대가 한 화면에 들지 않는다.
const figureLaneFloor = 44.0;

/// 흐린 갈래의 불투명도와 전환 시간 (v1.1.0-candidate-display.md §3). 수의 까닭은 기록에 없다.
const figureDim = 0.26;

/// 흐린 노드의 테두리·글자가 글자색에 가까운 정도(0이면 바탕색).
const figureNodeDim = 0.35;
const figureFade = Duration(milliseconds: 220);

/// 진한 막대와 흐린 막대의 굵기.
const figureBar = 7.0;
const figureBarDim = 5.0;

/// 교차에서 위 막대 양옆으로 비우는 폭.
const _crossGap = 3.5;

/// 세로 경로 그림. [current]는 지금 고른 경로(후보 번호 또는 [JourneyDisplay.storedIndex], 없으면 null: 모든 갈래 원래 밝기).
/// 갈래를 누르면 [onBranch]다.
class RouteFigure extends StatelessWidget {
  const RouteFigure({super.key, required this.display, required this.current, required this.onBranch});

  final JourneyDisplay display;
  final int? current;
  final ValueChanged<int> onBranch;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final tree = display.tree;
        if (tree.branches.isEmpty) return const SizedBox.shrink();
        final path = display.pathOf(current);
        final geo = FigureGeometry.build(context, display, current, box.maxWidth);
        final none = path == null;
        final on = path?.toSet() ?? const <int>{};
        final tokens = context.tokens;
        final text = Theme.of(context).textTheme;
        final children = <Widget>[];
        final order = [...tree.branches.where((b) => !on.contains(b.id)), ...tree.branches.where((b) => on.contains(b.id))];
        // 1) 갈래 선(흐린 것 먼저, 진한 것 위)
        for (final branch in order) {
          final lit = none || on.contains(branch.id);
          final bold = on.contains(branch.id);
          children.add(Positioned.fill(
            key: ValueKey('figure-bar-${branch.id}'),
            child: IgnorePointer(
              child: AnimatedOpacity(
                duration: figureFade,
                curve: Curves.easeOut,
                opacity: lit ? 1 : figureDim,
                child: CustomPaint(
                  painter: _BarPainter(
                    bar: geo.bars[branch.id]!,
                    hues: [
                      for (final (i, run) in geo.stacks[branch.id]!.indexed)
                        hueBands(branch.up || branch.loop ? run.hues.reversed : run.hues, routeNeutral(context, i)),
                    ],
                    inset: geo.capsule / 2,
                    width: bold ? figureBar : figureBarDim,
                    gaps: [
                      for (final cross in geo.crossings)
                        if (cross.a == branch.id || cross.b == branch.id)
                          if (cross.a == branch.id ? cross.b : cross.a case final other)
                            if (order.indexWhere((b) => b.id == other) > order.indexOf(branch))
                              (at: cross.at, over: geo.bars[other]!.path, width: (on.contains(other) ? figureBar : figureBarDim) + 2 * _crossGap),
                    ],
                    tokens: tokens,
                  ),
                ),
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
                child: Stack(children: [
                  for (final (i, label) in geo.labels[branch.id]!.indexed)
                    Positioned.fromRect(
                      rect: label.rect,
                      child: AnimatedOpacity(
                        duration: figureFade,
                        curve: Curves.easeOut,
                        opacity: label.hidden ? 0 : 1,
                        child: ExcludeSemantics(child: _label(context, geo, label, i, on.contains(branch.id))),
                      ),
                    ),
                ]),
              ),
            ),
          ));
        }
        // 3) 갈래 누름 자리: 줄마다 옆 막대까지. 첫 줄(이름표가 서는 줄)의 열쇠가 갈래의 열쇠다.
        // 화면 읽기는 갈래마다 첫 줄 하나만 읽는다. 갈래를 이어 새 경로를 만드는 일은 아래 목록에 없어 그림을 통째로 가리지 않는다
        for (final branch in tree.branches) {
          void tap() => onBranch(branch.id);
          for (final (i, rect) in geo.hits[branch.id]!.indexed) {
            final area = GestureDetector(
              key: ValueKey(i == 0 ? 'figure-hit-${branch.id}' : 'figure-hit-${branch.id}-$i'),
              behavior: HitTestBehavior.opaque,
              onTap: tap,
            );
            children.add(Positioned.fromRect(
              rect: rect,
              child: i == 0
                  ? TapSemantics(label: _spokenBranch(context, branch.id), selected: on.contains(branch.id), onTap: tap, child: area)
                  : ExcludeSemantics(child: area),
            ));
          }
        }
        // 갈래 안의 갈아타는 고리도 역이다. 누름을 먹고 갈래를 고르지 않는다
        for (final branch in tree.branches) {
          for (final (i, y) in geo.bars[branch.id]!.cuts.indexed) {
            children.add(Positioned.fromRect(
              rect: Rect.fromCenter(center: Offset(geo.bars[branch.id]!.cutX, y), width: geo.tickH, height: geo.tickH),
              child: GestureDetector(
                key: ValueKey('figure-ring-${branch.id}-$i'),
                excludeFromSemantics: true,
                behavior: HitTestBehavior.opaque,
                onTap: () {},
              ),
            ));
          }
        }
        // 4) 노드: 맨 위 층. 누름을 먹고 아무것도 고르지 않는다. 이름은 갈래의 읽는 글에 든다
        for (final (b, band) in tree.bands.indexed) {
          for (final (j, junction) in band.indexed) {
            final rect = geo.nodes[(b, j)]!;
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
            final tall = geo.tall.contains((b, j));
            final title = _titleOf(context, junction, display.junctionName(junction, current));
            // 흐릴 때는 테두리·글자 색만 바탕 쪽으로 섞는다(바탕은 늘 불투명해 선이 비치지 않는다)
            final ink = lit ? tokens.text : Color.lerp(tokens.paper, tokens.text, figureNodeDim)!;
            children.add(Positioned.fromRect(
              rect: rect,
              child: GestureDetector(
                key: ValueKey('figure-node-$b-${junction.group}'),
                excludeFromSemantics: true,
                behavior: HitTestBehavior.opaque,
                onTap: () {},
                child: AnimatedContainer(
                  duration: figureFade,
                  curve: Curves.easeOut,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  margin: EdgeInsets.symmetric(vertical: (rect.height - geo.capsuleOf((b, j))) / 2),
                  decoration: BoxDecoration(
                    color: junction.via ? tokens.text : tokens.paper,
                    borderRadius: BorderRadius.circular(geo.capsule / 2),
                    border: Border.all(color: ink, width: junction.end ? 2.5 : 2),
                  ),
                  child: AnimatedDefaultTextStyle(
                    duration: figureFade,
                    curve: Curves.easeOut,
                    maxLines: tall ? 2 : 1,
                    textAlign: tall ? TextAlign.center : null,
                    overflow: TextOverflow.ellipsis,
                    style: (text.labelLarge ?? const TextStyle()).copyWith(
                      fontWeight: FontWeight.w700,
                      color: junction.via ? tokens.paper : ink,
                    ),
                    child: ExcludeSemantics(
                      child: WalkText(title, tall: tall, color: junction.via ? null : Color.lerp(tokens.paper, tokens.walkTransfer, lit ? 1 : figureNodeDim)),
                    ),
                  ),
                ),
              ),
            ));
          }
        }
        final figure = SizedBox(width: geo.width, height: geo.height, child: Stack(clipBehavior: Clip.none, children: children));
        return geo.width > box.maxWidth + 0.5
            ? _Sideways(view: box.maxWidth, current: current, start: geo.start, child: figure)
            : figure;
      });

  /// 갈래 하나를 읽는 글: 두 끝 역, 타는 차례의 노선과 그 사이 갈아타는 역, 거리.
  String _spokenBranch(BuildContext context, int branch) {
    final runs = display.runsOf(branch, current: current);
    if (runs.isEmpty) return context.t.journey.figure;
    return [
      context.t.journey.span(a: display.nameOf(runs.first.from), b: display.nameOf(runs.last.to)),
      for (final (i, run) in runs.indexed) ...[
        if (i > 0) spokenTitle(context, display.changeName(runs[i - 1].to, run.from)),
        run.name,
      ],
      '${kmLabel(runs.fold(0, (sum, run) => sum + run.meters))} km',
    ].join(', ');
  }

  Widget _label(BuildContext context, FigureGeometry geo, FigureLabel label, int i, bool lit) {
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final run = label.run;
    final end = label.left ? TextAlign.end : TextAlign.start;
    if (run == null) {
      return Align(
        alignment: label.left ? Alignment.centerRight : Alignment.centerLeft,
        child: WalkText(label.stop!,
            color: tokens.walkTransfer, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: end, style: text.bodySmall?.copyWith(color: tokens.textMuted)),
      );
    }
    return Column(
      crossAxisAlignment: label.left ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: geo.lineH,
              child: Center(widthFactor: 1, child: LineMark(code: run.code, shape: run.shape, emblem: run.emblem, color: run.color, neutral: label.tone)),
            ),
            if (lit) ...[
              SizedBox(width: LineMark.gapBeside(context, run.emblem, _markGap)),
              // 막대 왼쪽에서 줄이 바뀐 이름은 가장 긴 줄만큼만 차지한다. 그래야 기호가 글 바로 앞에 선다
              Flexible(
                child: NoWidowText(run.name,
                    textAlign: end, style: figureNameStyle(context), textWidthBasis: label.left ? TextWidthBasis.longestLine : null),
              ),
            ],
          ],
        ),
        if (label.km)
          Text('${kmLabel(run.meters)} km', maxLines: 1, softWrap: false, style: text.bodySmall?.copyWith(color: tokens.textMuted)),
      ],
    );
  }
}

/// 화면보다 넓은 그림을 옆으로 넘겨 본다. 처음과 고른 경로가 바뀔 때 그 경로의 자리([start], [FigureGeometry.start])로 옮긴다. 사용자가
/// 넘긴 자리는 고른 경로가 그대로면 건드리지 않는다.
class _Sideways extends StatefulWidget {
  const _Sideways({required this.view, required this.current, required this.start, required this.child});

  final double view;
  final int? current;

  /// 고른 경로가 없으면 null이다(움직이지 않는다).
  final double? start;
  final Widget child;

  @override
  State<_Sideways> createState() => _SidewaysState();
}

class _SidewaysState extends State<_Sideways> {
  late final _scroll = ScrollController(initialScrollOffset: widget.start ?? 0);

  @override
  void didUpdateWidget(_Sideways old) {
    super.didUpdateWidget(old);
    if (old.current == widget.current && old.view == widget.view && old.start == widget.start) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final to = widget.start;
      if (to != null && (to - _scroll.offset).abs() > 0.5) _scroll.animateTo(to, duration: figureFade, curve: Curves.easeOut);
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        key: const ValueKey('figure-h'),
        controller: _scroll,
        scrollDirection: Axis.horizontal,
        child: widget.child,
      );
}

/// 역 캡슐에 적는 글.
StopTitle _titleOf(BuildContext context, RouteJunction junction, StopTitle name) =>
    junction.via ? name.after('${context.t.journey.via} · ') : name;

/// 낱말 단위로 끊는 글(한글·가나·한자가 없음).
final _spaced = RegExp(r'^[^\u3040-\u30FF\u3400-\u9FFF\uAC00-\uD7A3]*$');

/// [noWidow]로 묶은 이름에서 줄이 나뉘지 않는 토막. 빈칸과 이음표 뒤에서 나뉜다. 글자마다 끊기는 글이면 비어 있다.
List<String> _words(String name) =>
    _spaced.hasMatch(name) ? [for (final word in noWidow(name).split(RegExp('(?<=[ -])'))) word.trimRight()] : const [];

/// 진한 갈래 이름의 글꼴.
TextStyle? figureNameStyle(BuildContext context) => Theme.of(context).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700);

/// 기호와 이름 사이.
const _markGap = 5.0;

/// 갈래 안 환승 고리의 반지름(바탕까지)과 테두리의 굵기.
const _ringRadius = 5.5;
const _ringLine = 2.0;

/// 막대와 이름표 사이.
const _labelGap = 7.0;

/// 흐린 기호를 다른 이름·기호에서 떼는 거리(글자 배율 1). 자리가 없으면 반까지 줄인다.
const figureMarkRoom = 6.0;

/// 이미 차지한 자리와 그것이 기호인가.
typedef _Taken = (Rect, bool);

/// 이름표 하나의 자리들([FigureLabel.ink]). 첫째가 기호다.
List<_Taken> _marked(List<Rect> ink) => [for (final (i, rect) in ink.indexed) (rect, i == 0)];

/// 막대 하나의 선과 계통 묶음. 묶음은 위에서 아래 차례이고 [cuts]는 묶음 사이 높이다. 고리는 내려가는 막대([lead])를 첫 묶음 색으로
/// 따로 긋는다.
final class FigureBarShape {
  const FigureBarShape({required this.path, required this.cuts, required this.cutX, this.lead});

  final Path path;
  final Path? lead;
  final List<double> cuts;
  final double cutX;
}

class _BarPainter extends CustomPainter {
  _BarPainter(
      {required this.bar, required this.hues, required this.inset, required this.width, required this.gaps, required this.tokens});

  final FigureBarShape bar;

  /// 묶음마다의 색 토막(위에서 아래).
  final List<List<HueBand>> hues;

  /// 막대의 두 끝에서 노드 캡슐이 덮는 길이. 짧은 토막이 그 뒤에 숨지 않게 색 자리를 그 안에서 나눈다.
  final double inset;
  final double width;

  /// 위로 지나는 막대와 만나는 자리. 그 막대 둘레를 비운다.
  final List<({Offset at, Path over, double width})> gaps;
  final AppTokens tokens;

  @override
  void paint(Canvas canvas, Size size) {
    Paint stroke(Paint paint) => paint
      ..style = PaintingStyle.stroke
      ..strokeWidth = width;
    final bounds = bar.path.getBounds();
    final whole = Offset.zero & size;
    if (gaps.isNotEmpty) canvas.saveLayer(whole.inflate(20), Paint());
    if (bar.lead case final lead?) {
      final color = hues.last.last.color;
      final edge = lineEdgeFor(color, tokens);
      canvas.drawPath(lead, stroke(Paint()..color = edge ?? color));
      if (edge != null) canvas.drawPath(lead, stroke(Paint()..color = color)..strokeWidth = width - 2 * hueEdge);
    }
    for (final (i, run) in hues.indexed) {
      final top = i == 0 ? bounds.top + inset : bar.cuts[i - 1];
      final bottom = i == hues.length - 1 ? bounds.bottom - (bar.lead == null ? inset : 0) : bar.cuts[i];
      final edges = hueEdges(run, tokens);
      canvas
        ..save()
        ..clipRect(Rect.fromLTRB(-20, i == 0 ? -20 : bar.cuts[i - 1], size.width + 20, i == hues.length - 1 ? size.height + 20 : bar.cuts[i]))
        ..drawPath(bar.path, stroke(huePaint(edges ?? run, Offset(0, top), Offset(0, bottom), fade: 2 * hueFade)));
      if (edges != null) {
        canvas.drawPath(bar.path, stroke(huePaint(run, Offset(0, top), Offset(0, bottom), fade: 2 * hueFade))..strokeWidth = width - 2 * hueEdge);
      }
      canvas.restore();
    }
    for (final gap in gaps) {
      canvas
        ..save()
        ..clipRect(Rect.fromCircle(center: gap.at, radius: 18))
        ..drawPath(
            gap.over,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = gap.width
              ..blendMode = BlendMode.clear)
        ..restore();
    }
    if (gaps.isNotEmpty) canvas.restore();
    // 갈래 안 환승: 작은 고리
    for (final y in bar.cuts) {
      final at = Offset(bar.cutX, y);
      canvas
        ..drawCircle(at, _ringRadius, Paint()..color = tokens.paper)
        ..drawCircle(
            at,
            _ringRadius - _ringLine / 2,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = _ringLine
              ..color = tokens.text);
    }
  }

  @override
  bool shouldRepaint(_BarPainter old) => true;
}

/// 이름표 한 칸: 계통 묶음([run]) 또는 묶음 사이 환승 역([stop]).
final class FigureLabel {
  const FigureLabel(
      {required this.rect, required this.left, required this.ink, this.run, this.tone = 0, this.stop, this.km = true, this.hidden = false});

  final Rect rect;

  /// 막대 왼쪽에 선다(오른쪽 맞춤).
  final bool left;
  final FigureRun? run;

  /// 색이 없을 때의 중립 톤.
  final int tone;
  final StopTitle? stop;

  /// 실제로 차지하는 자리: 기호, 이름(진한 갈래만), 거리의 차례. 갈아탐 역은 이름 하나다.
  final List<Rect> ink;

  /// 거리도 적는가.
  final bool km;

  /// 닿지 않는 자리가 없어 감춘다.
  final bool hidden;
}

/// 두 띠 사이 굽이의 곡선: 양 끝이 세로인 한 곡선이라 좌우 차례가 그대로인 두 막대는 만나지 않는다.
void _bend(Path path, Offset from, Offset to) {
  final mid = (from.dy + to.dy) / 2;
  path.cubicTo(from.dx, mid, to.dx, mid, to.dx, to.dy);
}

/// 그림의 폭과 두 줄로 적는 노드, 경로마다의 이름표 모양, 처음 보이는 왼쪽 끝.
typedef _Layout = ({double width, Set<(int, int)> tall, Map<int, Map<int, _Plan>> plans, Map<int, double> starts});

final _layouts = Expando<Map<(double, double, Locale?), _Layout>>('figure layouts');

/// 이름을 놓을 자리의 나쁨: 넘겨 보아도 읽을 수 없는 이름(잘리거나 다른 것과 겹침) 하나, 처음 화면 안에 다 보이지 않는 이름 하나, 두 줄을
/// 넘는 이름 하나. 줄 바꿈 하나는 10이다.
const _broken = 10000.0;
const _unseen = 1000.0;
const _tall = 300.0;

/// 처음 화면에서 끝이 잘리는 역 캡슐이나 막대 하나. 이름이 보이는 자리들 가운데서 고를 때만 보고, 그림의 크기에는 넣지 않는다.
const _cut = 15.0;

/// 막대가 화면 끝에서 떨어지는 거리. 갈아타는 고리(반지름 5.5)와 진한 막대가 잘리지 않는다.
const _edgeRoom = 8.0;

/// 갈래를 누르는 자리가 막대 좌우로 뻗는 거리.
const _hitSide = 20.0;

/// 갈래 이름표의 모양: 서는 쪽, 폭, 칸마다의 높이.
typedef _Plan = ({bool left, double width, List<double> heights});

/// 세로 그림의 배치 값.
final class FigureGeometry {
  FigureGeometry._(
      {required this.width, required this.height, required this.capsule, required this.lineH, required this.tickH});

  final double width;
  final double height;
  final double capsule;

  /// 이름 한 줄의 높이와 환승 역 칸의 높이.
  final double lineH;
  final double tickH;

  /// 갈래마다의 막대, 위에서 아래 차례의 계통 묶음, 이름표, 줄마다의 누름 자리.
  final bars = <int, FigureBarShape>{};
  final stacks = <int, List<FigureRun>>{};
  final labels = <int, List<FigureLabel>>{};
  final hits = <int, List<Rect>>{};

  /// 노드마다 캡슐이 서는 띠 칸(폭은 캡슐 폭).
  final nodes = <(int, int), Rect>{};

  /// 그림이 화면보다 넓을 때 고른 경로를 보이는 왼쪽 끝. 고른 경로의 이름은 모두 여기서 화면 폭 안에 들게 놓는다. 화면에 들어가거나 고른
  /// 경로가 없으면 null이다.
  double? start;

  /// 지금 이름을 두 줄로 적는 노드.
  final tall = <(int, int)>{};

  final crossings = <({int a, int b, Offset at})>[];

  double capsuleOf((int, int) at) => tall.contains(at) ? capsule + lineH : capsule;

  static FigureGeometry build(BuildContext context, JourneyDisplay display, int? current, double maxWidth) {
    final tree = display.tree;
    final text = Theme.of(context).textTheme;
    final s = MediaQuery.textScalerOf(context).scale(1);
    final tickH = 22 * s;
    final lineH = 20 * s;
    // 이름 한 줄 + km
    final runH = 40 * s;
    final lanes = math.max(1.0, tree.lanes);
    final floor = lanes * figureLaneFloor;
    var width = math.max(maxWidth, floor);
    var laneW = width / lanes;
    double xOf(double lane) => lane * laneW + 18;
    // 한 묶음 안의 막대 간격은 9 dp다. 수의 까닭은 기록에 없다
    double barX(RouteBranch b, double lane) => xOf(lane) + b.bundleIndex * 9;
    final last = <int, int>{};
    for (final b in tree.branches) {
      if (b.bundle case final id?) last[id] = math.max(last[id] ?? 0, b.bundleIndex);
    }
    // 이름표가 막대에서 떨어져 시작하는 자리(묶음은 마지막 막대 오른쪽)
    double rightOf(RouteBranch b) => xOf(b.x) + (b.bundle == null ? 0 : last[b.bundle]!) * 9 + _labelGap;
    double leftOf(RouteBranch b) => xOf(b.rowX.first) - _labelGap;
    // 줄마다 지나는 막대 자리
    List<double> rowBars(RouteBranch b, int r) => b.loop
        ? (b.top + 1 == r ? [for (final x in b.rowX) barX(b, x)] : const [])
        : (b.top < r && r <= b.bottom ? [barX(b, b.rowX[r - b.top - 1])] : const []);
    // 타는 차례를 위에서 아래 차례로
    final stacked = <(int, int?), List<FigureRun>>{};
    List<FigureRun> stackOf(RouteBranch b, int? current) => stacked[(b.id, current)] ??= () {
          final runs = display.runsOf(b.id, current: current);
          return b.up || b.loop ? runs.reversed.toList() : runs;
        }();

    // 갈래 안에서 갈아타는 자리의 이름(타는 차례로 읽는다)
    StopTitle stopAt(RouteBranch b, List<FigureRun> stack, int i) =>
        b.up || b.loop ? display.changeName(stack[i].to, stack[i - 1].from) : display.changeName(stack[i - 1].to, stack[i].from);
    final measured = <(String, bool), double>{};
    double nameW(String value) => measured[(value, true)] ??= textWidth(context, value, figureNameStyle(context)).ceilToDouble() + 1;
    double smallW(String value) => measured[(value, false)] ??= textWidth(context, value, text.bodySmall).ceilToDouble() + 1;
    final changes = <StopTitle, double>{};
    double changeW(StopTitle title) => changes[title] ??= stopTitleWidth(context, title, text.bodySmall).ceilToDouble() + 1;
    final marked = <FigureRun, double>{};
    double markW(FigureRun run) => marked[run] ??= LineMark.widthOf(context, code: run.code, shape: run.shape, emblem: run.emblem) + LineMark.gapBeside(context, run.emblem, _markGap);

    // 낱말 가운데서 끊기지 않는 폭(글자마다 끊기는 한국어·일본어는 낱말이 없다). 마지막 두 낱말은 [noWidow]가 붙인다
    double wordW(String name) => [for (final word in _words(name)) nameW(word)].fold(0.0, math.max);
    double smallest(RouteBranch b, List<FigureRun> stack) => [
          for (final run in stack) smallW('${kmLabel(run.meters)} km'),
          for (var i = 1; i < stack.length; i++) changeW(stopAt(b, stack, i)),
        ].fold(0.0, math.max);

    // 진한 갈래의 이름표. 같은 줄에 진한 막대가 둘 이상이면(되돌아가는 경로) 서는 쪽을 함께 정하고, 마주 보면 사이를 나눠 쓴다.
    // 줄 바꿈이 가장 적은 쪽, 같으면 오른쪽이다.
    // 폭이 넓을수록 줄 수는 늘지 않으므로, 잰 두 폭 사이의 줄 수가 같으면 다시 재지 않는다
    final counted = <String, Map<double, int>>{};
    int linesOf(String name, double width) {
      if (nameW(name) <= width) return 1;
      final known = counted[name] ??= {};
      var (most, least) = (1 << 30, 0);
      for (final MapEntry(key: at, value: lines) in known.entries) {
        if (at <= width) most = math.min(most, lines);
        if (at >= width) least = math.max(least, lines);
      }
      return most == least ? most : known[width] = textLines(context, noWidow(name), figureNameStyle(context), width);
    }

    // [from]은 화면의 왼쪽 끝이다. 이름표는 그 화면 안에 놓는다. 둘째 값은 자리의 나쁨이다: 들어가지 않는 이름이 [_unseen]씩, 두 줄을
    // 넘는 이름이 [_tall]씩
    (Map<int, _Plan>, double) litPlans(int? c, List<int> path, double from) {
      var total = 0.0;
      final out = <int, _Plan>{};
      final rows = <int, List<RouteBranch>>{};
      for (final id in path) {
        final b = tree.branches[id];
        (rows[b.top + 1] ??= []).add(b);
      }
      for (final MapEntry(key: row, value: group) in rows.entries) {
        group.sort((a, b) => leftOf(a).compareTo(leftOf(b)));
        final stacks = [for (final b in group) stackOf(b, c)];
        final needs = [
          for (final (i, b) in group.indexed)
            [for (final run in stacks[i]) markW(run) + nameW(run.name)].fold(smallest(b, stacks[i]), math.max),
        ];
        List<_Plan>? best;
        var least = double.infinity;
        for (var sides = 0; sides < 1 << group.length; sides++) {
          bool left(int i) => sides & (1 << i) != 0;
          final plans = <_Plan>[];
          var cost = 0.0;
          for (final (i, b) in group.indexed) {
            final own = rowBars(b, row);
            // 같은 경로의 다른 막대는 이름표가 넘지 않는다
            final others = [
              for (final id in path)
                if (id != b.id) ...rowBars(tree.branches[id], row),
            ];
            // 화면 안의 폭과, 넘겨 보면 쓸 수 있는 폭(그림 끝과 다른 진한 막대까지)
            double room, whole;
            if (left(i)) {
              final wall = others.where((x) => x < own.first).fold(4.0, (most, x) => math.max(most, x + 8));
              whole = leftOf(b) - wall;
              room = leftOf(b) - math.max(wall, from + 4);
            } else {
              final wall = others.where((x) => x > own.last).fold(width - 4, (most, x) => math.min(most, x - 8));
              whole = wall - rightOf(b);
              room = math.min(wall, from + maxWidth - 4) - rightOf(b);
            }
            // 마주 보는 이름표와 사이를 나눔: 둘 다 들어가면 그대로, 아니면 필요한 폭에 비례
            final facing = left(i) ? (i > 0 && !left(i - 1) ? i - 1 : null) : (i + 1 < group.length && left(i + 1) ? i + 1 : null);
            if (facing != null) {
              final (l, r) = facing < i ? (facing, i) : (i, facing);
              final between = leftOf(group[r]) - rightOf(group[l]) - 6;
              if (needs[l] + needs[r] > between) {
                final share = between * needs[i] / (needs[l] + needs[r]);
                room = math.min(room, share);
                whole = math.min(whole, share);
              }
            }
            final floor = [48.0 * s, smallest(b, stacks[i]), for (final run in stacks[i]) markW(run) + wordW(run.name)].reduce(math.max);
            // 잰 폭에는 1의 여유가 들어 있다
            if (room < floor - 1) cost += _unseen + floor - room;
            // 막대가 화면 밖이면 이름표는 막대 쪽 끝부터 잘린다
            if (left(i) ? leftOf(b) > from + maxWidth : rightOf(b) < from) cost += _unseen;
            // 그림 밖이나 다른 진한 막대 위로 나간 이름은 넘겨 보아도 읽을 수 없다
            if (whole < floor - 1) cost += _broken;
            final most = math.min(needs[i], math.max(floor, math.min(room, maxWidth - 8)));
            final lines = [for (final run in stacks[i]) linesOf(run.name, most - markW(run))];
            cost += lines.fold(0, (sum, n) => sum + n - 1) * 10 + (left(i) ? 1 : 0);
            if (lines.any((n) => n > 2)) cost += _tall;
            plans.add((left: left(i), width: most, heights: [for (final n in lines) runH + (n - 1) * lineH]));
          }
          if (cost < least) {
            least = cost;
            best = plans;
          }
        }
        total += least;
        for (final (i, b) in group.indexed) {
          out[b.id] = best![i];
        }
      }
      return (out, total);
    }

    late final Map<int, Map<int, _Plan>> lit;
    _Plan plan(RouteBranch b, List<FigureRun> stack, int? c) {
      final path = display.pathOf(c);
      if (path != null && path.contains(b.id)) return lit[c]![b.id]!;
      return (left: false, width: math.max(laneW - 28, smallest(b, stack)), heights: [for (final _ in stack) runH]);
    }

    final style = text.labelLarge;
    // 그리는 굵기로 잰다(얇게 재면 자리가 있어도 이름이 줄어든다)
    final titled = <(RouteJunction, StopTitle, bool), double>{};
    double titleW(RouteJunction junction, StopTitle name, {required bool tall}) => titled[(junction, name, tall)] ??= () {
          final weighted = style?.copyWith(fontWeight: FontWeight.w700);
          final title = _titleOf(context, junction, name);
          final full = stopTitleWidth(context, title, weighted, tall: tall);
          if (!tall || title.next != null) return full;
          // 낱말보다 좁으면 낱말 가운데서 끊긴다
          var width = [full / 2, for (final word in _words(name.name)) textWidth(context, word, weighted)].reduce(math.max);
          while (width < full && stopTitleLines(context, title, weighted, width) > 2) {
            width += 6;
          }
          return math.min(width, full);
        }();

    // 노드 캡슐: 닿는 막대를 덮고 이름만큼 넓힌다. 이 띠를 지나는 갈래와 옆 캡슐 앞에서 멈춘다.
    // [tall]의 노드는 두 줄로 잰다. 이름이 들어가지 않는 노드는 [clipped]에 든다
    final clipped = <(int, int)>{};
    Map<(int, int), (double, double)> capsules(Set<(int, int)> tall) {
      clipped.clear();
      final out = <(int, int), (double, double)>{};
      for (final (b, band) in tree.bands.indexed) {
        final passing = [
          for (final other in tree.branches)
            if (other.top < b && b < other.bottom) barX(other, other.bandX[b - other.top]),
        ];
        final ends = [
          for (final junction in band)
            () {
              final xs = [
                for (final id in {...junction.uppers, ...junction.lowers})
                  if (tree.branches[id] case final x)
                    for (final lane in x.loop ? x.bandX : [junction.lowers.contains(id) ? x.bandX.first : x.bandX.last]) barX(x, lane),
              ];
              return (lo: xs.reduce(math.min), hi: xs.reduce(math.max));
            }(),
        ];
        for (final (j, junction) in band.indexed) {
          final (:lo, :hi) = ends[j];
          var left = lo - 14;
          var right = hi + 14;
          if (junction.via && passing.isEmpty && band.length == 1) {
            left = 4;
            right = width - 4;
          } else if (junction.stops) {
            final minLeft = [
              2.0,
              for (final x in passing) if (x < lo) x + 9,
              if (j > 0) (ends[j - 1].hi + lo) / 2 + 3,
            ].reduce(math.max);
            final maxRight = [
              width - 2,
              for (final x in passing) if (x > hi) x - 9,
              if (j + 1 < band.length) (hi + ends[j + 1].lo) / 2 - 3,
            ].reduce(math.min);
            left = math.max(left, minLeft);
            right = math.min(right, maxRight);
            final need = [for (final name in display.junctionNames(junction)) titleW(junction, name, tall: tall.contains((b, j)))].reduce(math.max).ceilToDouble() + 24;
            // 모자라면 양쪽으로 고르게, 막힌 쪽은 다른 쪽으로 넓힌다
            var short = need - (right - left);
            if (short > 0) {
              final growL = math.min(short / 2, left - minLeft);
              left -= growL;
              short -= growL;
              final growR = math.min(short, maxRight - right);
              right += growR;
              short -= growR;
              final more = math.min(short, left - minLeft);
              left -= more;
              if (short - more > 0.5) clipped.add((b, j));
            }
          }
          out[(b, j)] = (left, math.max(left + 28 * s, right));
        }
      }
      return out;
    }

    // 경로마다 화면 하나를 정하고 그 경로의 이름을 모두 그 안에 놓는다. 이름표는 그 안에서 줄을 바꾼다.
    // 어느 경로를 골라도 이름이 두 줄 안에 다른 진한 막대를 넘지 않고 다 보일 때까지, 먼저 들어가지 않는 역 이름을 두 줄로 적고 그다음
    // 그림을 넓힌다(넘치면 옆으로 넘겨 본다). 끝내 안 되면 가장 나은 것이다
    final choices = [
      for (var c = 0; c < tree.paths.length; c++) c,
      if (display.storedPath != null) JourneyDisplay.storedIndex,
    ];
    _Layout fit() {
      _Layout? best;
      var bestCost = double.infinity;
      for (var widen = 0; widen <= 8; widen++) {
        var good = false;
        for (var tall = <(int, int)>{};;) {
          final boxes = capsules(tall);
          final _Layout now = (width: width, tall: tall, plans: {}, starts: {});
          // 다음에 두 줄로 적어 볼 노드
          final cut = {...clipped};
          var cost = widen * 5.0 + tall.length * 5.0 + clipped.length * _broken;
          good = clipped.isEmpty;
          for (final c in choices) {
            final path = display.pathOf(c)!;
            // 이 경로가 닿는 노드: 캡슐과 이름 폭의 반(캡슐 끝까지의 여백을 더함)
            final named = [
              for (final (b, band) in tree.bands.indexed)
                for (final (j, junction) in band.indexed)
                  if (junction.stops && {...junction.uppers, ...junction.lowers}.any(path.contains))
                    (
                      at: (b, j),
                      box: boxes[(b, j)]!,
                      half: titleW(junction, display.junctionName(junction, c), tall: tall.contains((b, j))) / 2 + 10,
                    ),
            ];
            // 이름표가 서는 막대가 모두 드는 화면만 본다. 그런 화면이 없으면 모두 본다
            final bars = [for (final id in path) ...rowBars(tree.branches[id], tree.branches[id].top + 1)];
            final last = math.max(0.0, width - maxWidth);
            var from = (bars.reduce(math.max) + 4 - maxWidth).clamp(0.0, last);
            var stop = (bars.reduce(math.min) - 4).clamp(0.0, last);
            if (from > stop) (from, stop) = (0, last);
            var least = double.infinity;
            var nicest = double.infinity;
            // 잘리지 않아야 하는 것: 역 캡슐과 막대(굽어 들어가는 자리까지). 화면보다 넓은 것은 어디서나 잘리므로 세지 않는다
            final lanes = [
              for (final id in path)
                for (final lane in [...tree.branches[id].rowX, ...tree.branches[id].bandX]) barX(tree.branches[id], lane),
            ];
            final whole = [
              for (final (at: _, :box, half: _) in named) box,
              (lanes.reduce(math.min) - _edgeRoom, lanes.reduce(math.max) + _edgeRoom),
            ].where((box) => box.$2 - box.$1 <= maxWidth).toList();
            // 16씩 옮겨 보고, 캡슐과 막대의 끝이 화면 끝에 딱 맞는 자리도 본다
            final spots = {
              for (var x = from; x < stop; x += 16) x,
              stop,
              for (final (left, right) in whole)
                for (final x in [left, right - maxWidth]) if (from < x && x < stop) x,
            }.toList()..sort();
            var unseen = const <(int, int)>[];
            for (from in spots) {
              var (plan, own) = litPlans(c, path, from);
              final hidden = <(int, int)>[];
              for (final (:at, box: (left, right), :half) in named) {
                final center = (left + right) / 2;
                final over = [left - center, center - right, from - center, center - from - maxWidth].reduce(math.max) + half;
                if (over > 0.5) {
                  own += _unseen + over;
                  hidden.add(at);
                }
              }
              // 이름이 보여도 캡슐이나 막대가 잘리는 자리는 뒤로 미룬다
              var look = own;
              for (final (left, right) in whole) {
                final over = math.max(from - left, right - from - maxWidth);
                if (over > 0.5) look += _cut + math.min(over, _cut);
              }
              if (look < nicest) {
                nicest = look;
                least = own;
                unseen = hidden;
                now.plans[c] = plan;
                now.starts[c] = from;
              }
            }
            cost += least;
            cut.addAll(unseen);
            if (least >= _tall) good = false;
          }
          if (cost < bestCost) {
            bestCost = cost;
            best = now;
          }
          if (good || tall.containsAll(cut)) break;
          tall = {...tall, ...cut};
        }
        if (good) break;
        width *= 1.1;
        laneW = width / lanes;
      }
      return best!;
    }

    // 고른 경로와 상관없는 값이라 한 번만 찾는다
    final layout = (_layouts[display] ??= {})[(maxWidth, s, Localizations.maybeLocaleOf(context))] ??= fit();
    lit = layout.plans;
    width = layout.width;
    laneW = width / lanes;

    double bandH(int band) => (40 + (layout.tall.any((at) => at.$1 == band) ? 20 : 0)) * s;
    double blockOf(_Plan plan) => plan.heights.fold(0.0, (sum, h) => sum + h) + (plan.heights.length - 1) * tickH + 8;
    // 줄 높이: 지금 고른 것과 상관없이, 어느 경로를 골라도 그 줄의 이름표가 다 들어가게
    final block = <int, double>{
      for (final b in tree.branches)
        b.id: [
          null,
          for (final c in b.candidates) c,
          if (display.storedPath?.contains(b.id) ?? false) JourneyDisplay.storedIndex,
        ].map((c) => blockOf(plan(b, stackOf(b, c), c))).fold(0.0, math.max),
    };
    final rowH = List<double>.filled(tree.rows + 2, 28 * s);
    for (var r = 1; r <= tree.rows; r++) {
      final bundles = <int, double>{};
      for (final b in tree.branches.where((b) => b.top + 1 == r)) {
        if (b.bundle case final id?) {
          bundles[id] = (bundles[id] ?? 0) + block[b.id]!;
        } else {
          rowH[r] = math.max(rowH[r], block[b.id]! + (b.loop ? 14 * s : 0));
        }
      }
      rowH[r] = bundles.values.fold(rowH[r], math.max);
    }
    // 굽이 칸: 굽는 막대가 있는 띠의 위(줄 → 띠)와 아래(띠 → 줄)에만 둔다. 많이 옮길수록 높다
    double zone(Iterable<double> shifts) {
      final most = shifts.fold(0.0, math.max);
      return most < 0.02 ? 0 : (14 + 12 * most).clamp(16, 44) * s;
    }

    final above = List<double>.filled(tree.rows + 1, 0);
    final below = List<double>.filled(tree.rows + 1, 0);
    for (var b = 0; b <= tree.rows; b++) {
      above[b] = zone([
        for (final x in tree.branches)
          if (!x.loop && x.top < b && b <= x.bottom) (x.rowX[b - x.top - 1] - x.bandX[b - x.top]).abs(),
      ]);
      below[b] = zone([
        for (final x in tree.branches)
          if (!x.loop && x.top <= b && b < x.bottom) (x.bandX[b - x.top] - x.rowX[b - x.top]).abs(),
      ]);
    }
    final bandTop = List<double>.filled(tree.rows + 1, 0);
    final rowTop = List<double>.filled(tree.rows + 2, 0);
    var y = 0.0;
    for (var b = 0; b <= tree.rows; b++) {
      y += above[b];
      bandTop[b] = y;
      y += bandH(b) + below[b];
      if (b < tree.rows) {
        rowTop[b + 1] = y;
        y += rowH[b + 1];
      }
    }
    final geo = FigureGeometry._(width: width, height: y, capsule: 28 * s, lineH: lineH, tickH: tickH);
    double centerOf(int band) => bandTop[band] + bandH(band) / 2;

    // 이름표가 시작하는 높이. 묶음은 차례로 쌓는다
    final labelTop = <int, double>{};
    final bundleTop = <int, double>{};
    for (final b in tree.branches) {
      var at = rowTop[b.top + 1] + 4;
      if (b.bundle case final id?) {
        at += bundleTop[id] ?? 0;
        bundleTop[id] = (bundleTop[id] ?? 0) + block[b.id]!;
      }
      labelTop[b.id] = at;
    }
    final markH = lineMarkHeight(context);
    // 계통 묶음 이름표가 차지하는 자리. [x]는 막대 쪽 끝이고, [lit]이면 이름 줄까지다
    List<Rect> inkOf(FigureRun run, double x, double top, {required bool left, bool lit = false, double width = 0, double? height, bool km = true}) {
      final w = LineMark.widthOf(context, code: run.code, shape: run.shape, emblem: run.emblem);
      final h = run.code == null ? LineMark.chip : markH;
      final room = width - markW(run);
      final whole = !lit
          ? w
          : nameW(run.name) <= room
              ? markW(run) + nameW(run.name)
              : left
                  ? markW(run) + longestLineWidth(context, noWidow(run.name), figureNameStyle(context), room)
                  : width;
      final from = left ? x - whole : x;
      final names = lit ? height! - runH + lineH : lineH;
      final small = smallW('${kmLabel(run.meters)} km');
      return [
        Rect.fromLTWH(from, top + (lineH - h) / 2, w, h),
        if (lit) Rect.fromLTWH(from + markW(run), top, whole - markW(run), names),
        if (km) Rect.fromLTWH(left ? x - small : x, top + names, small, runH - lineH),
      ];
    }

    Rect stopInk(RouteBranch b, List<FigureRun> stack, int i, double x, double top, bool left) {
      final w = changeW(stopAt(b, stack, i));
      return Rect.fromLTWH(left ? x - w : x, top, w, tickH);
    }

    // 후보마다 진한 이름표가 차지하는 자리(흐린 이름표가 피할 곳)
    List<_Taken> boldInk(int c) => [
          for (final id in display.pathOf(c)!)
            ...() {
              final b = tree.branches[id];
              final stack = stackOf(b, c);
              final shape = plan(b, stack, c);
              final x = shape.left ? leftOf(b) : rightOf(b);
              var top = labelTop[id]!;
              final out = <_Taken>[];
              for (final (i, run) in stack.indexed) {
                if (i > 0) {
                  out.add((stopInk(b, stack, i, x, top, shape.left), false));
                  top += tickH;
                }
                out.addAll(_marked(inkOf(run, x, top, left: shape.left, lit: true, width: shape.width, height: shape.heights[i])));
                top += shape.heights[i];
              }
              return out;
            }(),
        ];
    final bold = {for (final c in choices) c: boldInk(c)};
    final now = current == null ? const <_Taken>[] : bold[current] ?? boldInk(current);
    final on = display.pathOf(current)?.toSet() ?? const <int>{};
    List<double> topsOf(RouteBranch b, List<FigureRun> stack) => [for (var i = 0; i < stack.length; i++) labelTop[b.id]! + i * (runH + tickH)];
    // 갈래 안 고리의 자리: 도는 갈래는 돌아오는 막대에 선다. 높이는 묶음 사이 역 이름 줄의 가운데
    double cutX(RouteBranch b) => barX(b, b.loop ? b.rowX.last : b.rowX.first);
    List<double> cutsOf(RouteBranch b, List<FigureRun> stack) {
      final heights = plan(b, stack, current).heights;
      var top = labelTop[b.id]!;
      return [
        for (var i = 1; i < stack.length; i++) (top += heights[i - 1] + tickH) - tickH / 2,
      ];
    }

    // 기호와 다른 것 사이는 [room], 글자끼리는 2만큼 뗀다
    bool clear(_Taken own, Iterable<_Taken> others, double room) =>
        others.every((other) => !other.$1.inflate((own.$2 || other.$2 ? room : 2) - 0.01).overlaps(own.$1));
    bool free(List<Rect> ink, Iterable<_Taken> others, double room) => _marked(ink).every((own) => clear(own, others, room));

    // 흐린 갈래의 갈아탐 역 이름(갈래마다 위에서 아래). 제 고리 옆에 있어야 하므로 고리의 오른쪽 아니면 왼쪽이다. 진한 이름표에 가리면
    // 감추고, 다른 갈래의 고리나 먼저 놓은 흐린 이름과 닿으면 왼쪽, 거기도 막히면(그림 밖, 진한 막대 위 포함) 감춘다. 이름은 오른쪽 이웃
    // 쪽으로 뻗으므로 오른쪽 막대의 이름부터 놓는다. 그래야 왼쪽 막대의 이름이 비켜설 자리가 남는다
    final rings = [
      for (final b in tree.branches)
        for (final y in cutsOf(b, stackOf(b, current)))
          (b.id, (Rect.fromCircle(center: Offset(cutX(b), y), radius: _ringRadius), false)),
    ];
    final stops = <int, List<({Rect ink, bool left, bool hidden})>>{};
    // 흐린 이름표가 이미 차지한 자리. 역 이름이 먼저다
    final taken = <(int, _Taken)>[];
    for (final b in [
      for (final b in tree.branches)
        if (!on.contains(b.id)) b,
    ]..sort((a, b) => switch (rightOf(b).compareTo(rightOf(a))) { 0 => a.id.compareTo(b.id), final order => order })) {
      final stack = stackOf(b, current);
      final others = [for (final (id, ink) in rings) if (id != b.id) ink];
      final litBars = [for (final other in tree.branches) if (on.contains(other.id)) ...rowBars(other, b.top + 1)];
      stops[b.id] = [
        for (final (i, top) in topsOf(b, stack).indexed)
          if (i > 0)
            () {
              final right = stopInk(b, stack, i, rightOf(b), top - tickH, false);
              final other = stopInk(b, stack, i, leftOf(b), top - tickH, true);
              // 위아래 줄과는 줄 간격대로 붙어도 되고, 옆으로는 뗀다
              bool apart(Rect ink, List<_Taken> bold) {
                final line = (Rect.fromLTRB(ink.left, ink.top + 2, ink.right, ink.bottom - 2), false);
                return [others, [for (final (_, name) in taken) name], bold].every((list) => clear(line, list, figureMarkRoom / 2 * s));
              }

              final hidden = (ink: right, left: false, hidden: true);
              if (!clear((right, false), now, figureMarkRoom / 2 * s)) return hidden;
              final left = !apart(right, const []);
              if (left && (other.left < 2 || litBars.any((x) => other.left - 5 < x && x < other.right) || !apart(other, now))) return hidden;
              final ink = left ? other : right;
              taken.add((b.id, (ink, false)));
              return (ink: ink, left: left, hidden: false);
            }(),
      ];
    }

    // 흐린 갈래의 이름표. 계통 묶음마다 제 색이 칠해진 막대 구간 안에서 원래 자리에 가까운 곳부터 막대의 오른쪽과 왼쪽을 본다. 먼저 이
    // 갈래가 흐려지는 모든 후보의 진한 이름표를 피하는 자리(고를 때 움직이지 않음), 없으면 지금 고른 후보의 것만 피하는 자리다
    List<FigureLabel> fadedLabels(RouteBranch b, List<FigureRun> stack) {
      final any = [
        for (final c in choices)
          if (!display.pathOf(c)!.contains(b.id)) ...bold[c]!,
      ];
      final tops = topsOf(b, stack);
      // 색이 바뀌는 곳은 갈아탐 역의 고리라, 묶음의 색은 역 이름 줄의 가운데 가까이까지 이어진다
      final ring = tickH / 2 - 5 * s;
      final others = [for (final (id, ink) in taken) if (id != b.id) ink];
      final mine = [for (final (id, ink) in taken) if (id == b.id) ink.$1];
      final placed = <_Taken>[];
      final out = <FigureLabel>[];
      for (final (i, run) in stack.indexed) {
        if (i > 0) {
          final (:ink, :left, :hidden) = stops[b.id]![i - 1];
          out.add(FigureLabel(rect: ink, left: left, stop: stopAt(b, stack, i), ink: [ink], hidden: hidden));
        }
        final last = i == stack.length - 1;
        // (줄, 위, 아래): 이 묶음의 색이 칠해진 구간. 마지막 묶음은 아래 줄까지 이어진다
        final spans = <(int, double, double)>[
          (
            b.top + 1,
            i > 0 ? tops[i] - ring : (b.bundle == null ? rowTop[b.top + 1] : tops[i]),
            !last ? tops[i] + runH + ring : (b.bundle == null ? rowTop[b.top + 1] + rowH[b.top + 1] : tops[i] + runH),
          ),
          if (last && !b.loop)
            for (var r = b.top + 2; r <= b.bottom; r++) (r, rowTop[r], rowTop[r] + rowH[r]),
        ];
        double end(int r, bool left) {
          final shift = b.loop ? 0.0 : barX(b, b.rowX[r - b.top - 1]) - barX(b, b.rowX.first);
          return (left ? leftOf(b) : rightOf(b)) + shift;
        }

        final spots = <(int, double, bool, double)>[
          (b.top + 1, spans.first.$3, false, tops[i]),
          for (final (r, from, to) in spans)
            for (var top = from + 2; top + lineH / 2 <= to; top += 3 * s)
              for (final side in const [false, true]) (r, to, side, top),
        ];
        double far((int, double, bool, double) spot) => (spot.$4 - tops[i]).abs() + (spot.$3 ? 2 * s : 0);
        spots.sort((p, q) => far(p).compareTo(far(q)));
        FigureLabel? pick(List<_Taken> avoid, {required bool km, required bool overBars, double room = figureMarkRoom}) {
          for (final (r, floor, side, top) in spots) {
            final ink = inkOf(run, end(r, side), top, left: side, km: km);
            if (ink.any((rect) => rect.left < 2 || rect.right > width - 2 || rect.bottom > floor + 0.5)) continue;
            if (!free(ink, avoid, room * s) || !free(ink, others, room * s)) continue;
            // 제 갈래의 이름표끼리는 줄 간격대로 위아래로 붙는다
            if (ink.any((own) => mine.any((other) => other.deflate(0.01).overlaps(own)))) continue;
            final crossed = !overBars &&
                [
                  for (final other in tree.branches)
                    if (other.id != b.id && (b.bundle == null || other.bundle != b.bundle)) ...rowBars(other, r),
                ].any((bar) => ink.any((rect) => rect.left - 5 < bar && bar < rect.right + 5));
            if (crossed) continue;
            final box = ink.reduce((a, c) => a.expandToInclude(c));
            return FigureLabel(
                rect: Rect.fromLTRB(box.left, top, box.right, top + (km ? runH : lineH)), left: side, run: run, tone: i, ink: ink, km: km);
          }
          return null;
        }

        final spot = pick(any, km: true, overBars: false) ??
            pick(now, km: true, overBars: false) ??
            pick(now, km: false, overBars: false) ??
            pick(now, km: true, overBars: true) ??
            pick(now, km: false, overBars: true) ??
            // 좁은 그림에서는 반만 떼고라도 보인다
            pick(now, km: false, overBars: true, room: figureMarkRoom / 2);
        if (spot != null) {
          out.add(spot);
        } else {
          final ink = inkOf(run, rightOf(b), tops[i], left: false);
          final box = ink.reduce((a, c) => a.expandToInclude(c));
          out.add(FigureLabel(rect: Rect.fromLTRB(box.left, tops[i], box.right, tops[i] + runH), left: false, run: run, tone: i, ink: ink, hidden: true));
        }
        if (!out.last.hidden) {
          mine.addAll(out.last.ink);
          placed.addAll(_marked(out.last.ink));
        }
      }
      taken.addAll([for (final ink in placed) (b.id, ink)]);
      return out;
    }

    for (final b in tree.branches) {
      final stack = geo.stacks[b.id] = stackOf(b, current);
      final shape = plan(b, stack, current);
      // 이름표
      final at = labelTop[b.id]!;
      final x = shape.left ? leftOf(b) - shape.width : rightOf(b);
      final edge = shape.left ? leftOf(b) : rightOf(b);
      final cuts = cutsOf(b, stack);
      final rows = <FigureLabel>[];
      var top = at;
      for (final (i, run) in stack.indexed) {
        if (i > 0) {
          rows.add(FigureLabel(rect: Rect.fromLTWH(x, top, shape.width, tickH), left: shape.left, stop: stopAt(b, stack, i), ink: [stopInk(b, stack, i, edge, top, shape.left)]));
          top += tickH;
        }
        rows.add(FigureLabel(
            rect: Rect.fromLTWH(x, top, shape.width, shape.heights[i]),
            left: shape.left,
            run: run,
            tone: i,
            ink: inkOf(run, edge, top, left: shape.left, lit: true, width: shape.width, height: shape.heights[i])));
        top += shape.heights[i];
      }
      geo.labels[b.id] = on.contains(b.id) ? rows : fadedLabels(b, stack);
      // 막대: 닿는 노드의 한가운데에서 시작해 닿는 노드의 한가운데에서 끝난다
      final path = Path();
      if (b.loop) {
        final [down, back] = [for (final lane in b.rowX) barX(b, lane)];
        final turn = rowTop[b.top + 1] + rowH[b.top + 1] - 4 * s - (back - down) / 2;
        final r = Radius.circular((back - down) / 2);
        geo.bars[b.id] = FigureBarShape(
          lead: Path()
            ..moveTo(down, centerOf(b.top))
            ..lineTo(down, turn)
            ..arcToPoint(Offset(back, turn), radius: r, clockwise: false),
          path: path
            ..moveTo(back, centerOf(b.top))
            ..lineTo(back, turn),
          cuts: cuts,
          cutX: cutX(b),
        );
      } else {
        path.moveTo(barX(b, b.bandX.first), centerOf(b.top));
        for (var r = b.top + 1; r <= b.bottom; r++) {
          final row = barX(b, b.rowX[r - b.top - 1]);
          final before = barX(b, b.bandX[r - b.top - 1]);
          final after = barX(b, b.bandX[r - b.top]);
          final y0 = bandTop[r - 1] + bandH(r - 1);
          final y1 = rowTop[r] + rowH[r];
          path.lineTo(before, y0);
          if (below[r - 1] > 0) _bend(path, Offset(before, y0), Offset(row, rowTop[r]));
          path.lineTo(row, y1);
          if (above[r] > 0) _bend(path, Offset(row, y1), Offset(after, bandTop[r]));
        }
        path.lineTo(barX(b, b.bandX.last), centerOf(b.bottom));
        geo.bars[b.id] = FigureBarShape(path: path, cuts: cuts, cutX: cutX(b));
      }
      // 누름 자리: 줄마다 레인 폭, 옆 막대 앞까지. 묶음의 첫 줄은 제 이름표 높이만
      geo.hits[b.id] = [
        for (var r = b.top + 1; r <= math.max(b.bottom, b.top + 1); r++)
          () {
            final own = rowBars(b, r);
            final next = [
              for (final other in tree.branches)
                if (other.id != b.id && (b.bundle == null || other.bundle != b.bundle))
                  for (final x in rowBars(other, r)) if (x > own.last) x,
            ].fold(double.infinity, math.min);
            final before = [
              for (final other in tree.branches)
                if (other.id != b.id && (b.bundle == null || other.bundle != b.bundle))
                  for (final x in rowBars(other, r)) if (x < own.first) x,
            ].fold(double.negativeInfinity, math.max);
            final first = own.first - b.bundleIndex * 9;
            // 양쪽 모두 20까지. 옆 막대가 그보다 가까우면 그 막대의 12 앞에서 멈춘다
            final left = math.max(0.0, math.min(first - 12, math.max(first - _hitSide, before + 12)));
            final right = math.max(own.last + 12, math.min(own.last - b.bundleIndex * 9 + laneW - _hitSide, next - _hitSide));
            return b.bundle != null && r == b.top + 1
                ? Rect.fromLTRB(left, at - 4, right, at - 4 + block[b.id]!)
                : Rect.fromLTRB(left, rowTop[r], right, rowTop[r] + rowH[r]);
          }(),
      ];
    }
    // 교차: 같은 곡선으로 굽으므로 두 막대의 간격이 0이 되는 높이가 하나다
    for (final cross in tree.crossings) {
      final (a, b) = (tree.branches[cross.a], tree.branches[cross.b]);
      final a0 = barX(a, a.rowX[cross.band - a.top - 1]), a1 = barX(a, a.bandX[cross.band - a.top]);
      final b0 = barX(b, b.rowX[cross.band - b.top - 1]), b1 = barX(b, b.bandX[cross.band - b.top]);
      final f = ((b0 - a0) / ((a1 - a0) - (b1 - b0))).clamp(0.0, 1.0);
      var lo = 0.0, hi = 1.0;
      for (var i = 0; i < 24; i++) {
        final t = (lo + hi) / 2;
        3 * t * t - 2 * t * t * t < f ? lo = t : hi = t;
      }
      final t = (lo + hi) / 2;
      // 세로 조절점이 모두 가운데 높이인 3차 곡선의 높이
      final v = 1.5 * t * (1 - t) * (1 - t) + 1.5 * t * t * (1 - t) + t * t * t;
      geo.crossings.add((a: cross.a, b: cross.b, at: Offset(a0 + (a1 - a0) * f, bandTop[cross.band] - above[cross.band] * (1 - v))));
    }
    for (final MapEntry(key: (b, j), value: (left, right)) in capsules(layout.tall).entries) {
      geo.nodes[(b, j)] = Rect.fromLTRB(left, bandTop[b], right, bandTop[b] + bandH(b));
    }
    if (width > maxWidth + 0.5) geo.start = layout.starts[current];
    // 지금 적는 이름이 한 줄로 화면 안에 들어가면 캡슐도 한 줄 높이다(띠의 높이는 경로를 바꿔도 그대로다)
    for (final at in layout.tall) {
      final junction = tree.bands[at.$1][at.$2];
      final box = geo.nodes[at]!;
      final half = titleW(junction, display.junctionName(junction, current), tall: false) / 2 + 10;
      final from = geo.start;
      final cut = from != null && (box.center.dx - half < from || box.center.dx + half > from + maxWidth);
      if (2 * half > box.width || cut) geo.tall.add(at);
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
  final slack = length - apart * meters.length;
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
      final metric = paths[b.id]!.computeMetrics().first;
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
