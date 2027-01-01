import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../theme/app_theme.dart';
import 'nav_tile.dart' show pageGutter;
import 'text_rules.dart';

/// 나뉜 단추의 칸 이름. 늘 한 줄이고, 칸보다 길면 글을 접거나 자르지 않고 줄인다(DESIGN 「글꼴」). [room]을 주면 그 폭의 글로 보고 줄인다:
/// 같은 단추의 가장 긴 이름의 폭을 모든 칸에 주면 칸마다 글자 크기가 달라지지 않는다.
class SegmentLabel extends StatelessWidget {
  const SegmentLabel(this.label, {super.key, this.style, this.room});

  final String label;
  final TextStyle? style;
  final double? room;

  @override
  Widget build(BuildContext context) {
    final text = Text(label, style: style, maxLines: 1, softWrap: false, textAlign: TextAlign.center);
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: room == null ? text : ConstrainedBox(constraints: BoxConstraints(minWidth: room!), child: text),
    );
  }
}

/// 작은 전환 단추. 선택은 먹색이다.
class PillToggle<T> extends StatelessWidget {
  const PillToggle({
    super.key,
    required this.values,
    required this.label,
    required this.selected,
    required this.onChanged,
  });

  final List<T> values;
  final String Function(T value) label;
  final T selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    // 보이는 캡슐은 그대로 두고 누르는 곳만 위아래로 48dp까지 넓힌다
    return Stack(
      children: [
        Positioned.fill(
          top: _reach - 3,
          bottom: _reach - 3,
          child: DecoratedBox(
            decoration: BoxDecoration(color: tokens.land, borderRadius: BorderRadius.circular(999)),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final value in values)
                Semantics(
                  button: true,
                  selected: value == selected,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onChanged(value),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: _reach),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                        decoration: BoxDecoration(
                          color: value == selected ? tokens.text : Colors.transparent,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: SegmentLabel(
                          label(value),
                          style: text.labelMedium?.copyWith(
                            fontSize: 12,
                            fontWeight: value == selected ? FontWeight.w700 : FontWeight.w500,
                            color: value == selected ? tokens.surface : tokens.textMuted,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  static const _reach = 12.0;
}

/// 밀어서 고르는 단추. 지금 값 위로 바탕이 미끄러져 온다. 눌러도 끌어도 바뀐다.
class SlidingChoice<T> extends StatelessWidget {
  const SlidingChoice({
    super.key,
    required this.values,
    required this.label,
    required this.selected,
    required this.onChanged,
  });

  final List<T> values;
  final String Function(T value) label;
  final T selected;
  final ValueChanged<T> onChanged;

  /// 단추의 높이. 대화 상자처럼 높이를 미리 물어보는 자리에 쓴다
  static const height = 52.0;

  /// 칸 테두리와 글 사이
  static const _inset = 8.0;

  void _drag(double x, double width) {
    if (width <= 0 || values.length < 2) return;
    final index = (x / width * values.length).floor().clamp(0, values.length - 1);
    if (values[index] != selected) onChanged(values[index]);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final at = values.indexOf(selected);
    final style = (text.labelLarge ?? const TextStyle()).copyWith(fontSize: 14);
    // 굵은 꼴로 재서 고를 때마다 글자 크기가 바뀌지 않는다
    final bold = DefaultTextStyle.of(context).style.merge(style.copyWith(fontWeight: FontWeight.w700));
    final room = values.map((value) => textWidth(context, label(value), bold)).reduce(math.max).ceilToDouble();
    return LayoutBuilder(
      builder: (context, box) => GestureDetector(
        onHorizontalDragUpdate: (drag) => _drag(drag.localPosition.dx, box.maxWidth),
        child: Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(color: tokens.land, borderRadius: BorderRadius.circular(14)),
          child: Stack(
            children: [
              Positioned.fill(
                child: AnimatedAlign(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment(values.length < 2 ? 0 : -1 + 2 * at / (values.length - 1), 0),
                  child: FractionallySizedBox(
                    widthFactor: 1 / values.length,
                    heightFactor: 1,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: tokens.paper,
                        borderRadius: BorderRadius.circular(10),
                        boxShadow: softShadow,
                      ),
                    ),
                  ),
                ),
              ),
              Row(
                children: [
                  for (final value in values)
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: value == selected,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => onChanged(value),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: height - 8),
                            child: Container(
                              alignment: Alignment.center,
                              padding: const EdgeInsets.symmetric(horizontal: _inset),
                              child: AnimatedDefaultTextStyle(
                                duration: const Duration(milliseconds: 200),
                                style: style.copyWith(
                                  fontWeight: value == selected ? FontWeight.w700 : FontWeight.w500,
                                  color: value == selected ? tokens.text : tokens.textMuted,
                                ),
                                child: SegmentLabel(label(value), room: room),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 필터 칩 하나.
class FilterPill extends StatelessWidget {
  const FilterPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.elevated = false,
    this.badge,
    this.tail,
  });

  final String label;

  /// 이름 뒤에 줄이지 않고 늘 보이는 글(노선 강조 칩의 「· 모든 노선 보기」). 폭이 모자라면 [label]만 말줄임한다
  final String? tail;
  final bool selected;
  final VoidCallback onTap;

  /// 이름 뒤의 작은 네모 표시(임시 운행만 있는 계통의 「임시」, 사용자 결정 2026-11-19)
  final String? badge;

  /// 지도 위에 뜬 칩이다.
  final bool elevated;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        // 칩은 작게 보여도 누르는 곳은 48dp다
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: selected ? tokens.text : (elevated ? tokens.paper : Colors.transparent),
              borderRadius: BorderRadius.circular(999),
              // 고른 칩도 같은 굵기의 테(먹색)를 둔다. 테가 생겼다 없어지면 누를 때마다 칩 크기가 2dp씩 바뀐다.
              // 지도 위의 칩은 지도에 뜬 다른 판(MapFloating)과 같은 테다
              border: Border.all(color: selected ? tokens.text : (elevated ? tokens.mapEdge : tokens.hairline)),
              boxShadow: elevated ? softShadow : null,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                // 칩이 놓인 폭(지도 위 세로 줄 등)보다 글이 길면 넘치지 않고 말줄임한다(큰 글자 秋田内陸縦貫鉄道, 5회차 2026-11-26)
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textWidthBasis: TextWidthBasis.longestLine,
                    style: text.labelMedium?.copyWith(
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected ? tokens.surface : tokens.textMuted,
                    ),
                  ),
                ),
                if (tail case final more?)
                  Text(
                    more,
                    maxLines: 1,
                    style: text.labelMedium?.copyWith(
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected ? tokens.surface : tokens.textMuted,
                    ),
                  ),
                if (badge case final mark?) KindTag(mark, color: selected ? tokens.surface : null),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 이름 뒤의 작은 네모 표시: 임시 운행 계통의 「임시」, 애칭 열차의 종별, 정차 방식(「일부 정차」·「승차 전용」).
class KindTag extends StatelessWidget {
  const KindTag(this.label, {super.key, this.color});

  final String label;

  /// 테두리와 글의 색. 없으면 흐린 글자색이다.
  final Color? color;

  /// 글 사이에 끼울 때. 이름의 마지막 낱말 뒤에 붙고, 자리가 없으면 표시째 다음 줄로 간다.
  static InlineSpan span(String label, {Color? color}) => WidgetSpan(
        alignment: PlaceholderAlignment.middle,
        child: Padding(padding: const EdgeInsets.only(left: 6), child: KindTag(label, color: color)),
      );

  @override
  Widget build(BuildContext context) {
    final ink = color ?? context.tokens.textMuted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(4), border: Border.all(color: ink)),
      child: Text(
        label,
        maxLines: 1,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700, color: ink, height: 1.2),
      ),
    );
  }
}

/// 가로로 미는 칩 줄. 높이는 칩이 정한다.
///
/// 부모가 높이를 숫자로 정하면 칩의 터치 영역이나 글자 크기가 바뀔 때 칩이 눌려 찌그러진다.
/// 칩 줄은 항상 이 위젯으로 만든다.
///
/// 줄은 늘 화면 왼쪽(글 방향의 시작)에 붙는다. 가운데 맞춤 Column 안에서도 짧은 줄이 가운데로 몰리지 않는다.
/// [left]가 화면의 좌우 여백이고 기본은 [pageGutter]다. 지도 위와 역 선택기만 제 여백을 준다. 부모는 칩 줄에 좌우 여백을 더 주지 않는다(겹친다).
/// 고른 칩([FilterPill.selected])이 바뀌어 화면 밖에 있으면 그 칩이 보이게 줄을 민다. 이미 보이면 움직이지 않는다
class FilterPillRow extends StatefulWidget {
  const FilterPillRow({super.key, required this.pills, this.left = pageGutter, this.clip = Clip.hardEdge});

  final List<Widget> pills;

  /// 화면 글자 열에 맞춘다.
  final double left;

  /// 지도 위에서는 칩 그림자가 잘리지 않게 끈다.
  final Clip clip;

  /// 오른쪽 끝을 흐리게 지우는 폭. 칩이 화면 끝에서 칼로 자른 듯 끊겨 보이지 않고 더 있다는 것을 알린다 (10-2회차 B5)
  static const fadeWidth = 24.0;

  @override
  State<FilterPillRow> createState() => _FilterPillRowState();
}

class _FilterPillRowState extends State<FilterPillRow> {
  /// 오른쪽으로 더 밀 칩이 있는가. 있으면 오른쪽 끝을 흐리게 한다
  bool _more = false;

  final _scroll = ScrollController();

  /// 칩마다의 열쇠. 고른 칩을 보이게 밀 때 그 칩의 자리를 찾는다
  final _keys = <GlobalKey>[];

  /// 고른 칩의 자리들. 칩 줄은 [FilterPill]의 [FilterPill.selected]로 안다
  static Set<int> _selected(List<Widget> pills) => {
        for (final (i, pill) in pills.indexed)
          if (pill is FilterPill && pill.selected) i,
      };

  @override
  void didUpdateWidget(FilterPillRow old) {
    super.didUpdateWidget(old);
    final before = _selected(old.pills);
    final fresh = _selected(widget.pills).difference(before);
    if (fresh.isEmpty) return;
    final at = fresh.first;
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(at));
  }

  /// [at]번 칩이 줄 밖에 있으면 보이게 민다. 바깥(세로 목록)은 건드리지 않고 이 줄만 민다
  void _reveal(int at) {
    if (!mounted || at >= _keys.length || !_scroll.hasClients) return;
    final object = _keys[at].currentContext?.findRenderObject();
    if (object == null || !object.attached) return;
    final position = _scroll.position;
    final viewport = RenderAbstractViewport.maybeOf(object);
    if (viewport == null) return;
    // 칩이 화면 밖이면 양끝 여백(오른쪽 흐림 포함)까지 함께 보이게 민다. 이미 화면 안이면 움직이지 않는다
    final start = viewport.getOffsetToReveal(object, 0).offset;
    final end = viewport.getOffsetToReveal(object, 1).offset;
    final double target;
    if (position.pixels > start) {
      target = (start - widget.left).clamp(position.minScrollExtent, position.maxScrollExtent);
    } else if (position.pixels < end) {
      final rightPad = widget.clip == Clip.none || at == _keys.length - 1
          ? widget.left
          : math.max(widget.left, FilterPillRow.fadeWidth);
      target = (end + rightPad).clamp(position.minScrollExtent, position.maxScrollExtent);
    } else {
      return;
    }
    if ((target - position.pixels).abs() < 0.5) return;
    unawaited(position.animateTo(
      target,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    ));
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  bool _measure(ScrollMetrics metrics, int depth) {
    if (depth != 0 || metrics.axis != Axis.horizontal) return false;
    final more = metrics.extentAfter > 0.5;
    if (more != _more) setState(() => _more = more);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    while (_keys.length < widget.pills.length) {
      _keys.add(GlobalKey());
    }
    if (_keys.length > widget.pills.length) _keys.removeRange(widget.pills.length, _keys.length);
    final row = NotificationListener<ScrollMetricsNotification>(
      onNotification: (note) => _measure(note.metrics, note.depth),
      child: NotificationListener<ScrollNotification>(
        onNotification: (note) => _measure(note.metrics, note.depth),
        child: SingleChildScrollView(
          controller: _scroll,
          scrollDirection: Axis.horizontal,
          clipBehavior: widget.clip,
          padding: EdgeInsets.only(left: widget.left, right: widget.left),
          child: Row(spacing: 8, children: [
            for (final (i, pill) in widget.pills.indexed) KeyedSubtree(key: _keys[i], child: pill),
          ]),
        ),
      ),
    );
    // 지도 위(자르지 않는 줄)는 칩 그림자가 줄 밖으로 나가므로 흐리게 하지 않는다. 가림막(ShaderMask)이 줄 밖 그림자를 지운다
    // 늘 같은 가림막으로 감싼다. 더 밀 칩이 없으면 끝까지 진하다. 가림막을 붙였다 뗐다 하면 줄의 밀린 자리를 잃는다
    final masked = widget.clip == Clip.none
        ? row
        : ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (rect) {
              final fade = rect.width <= 0 ? 0.0 : (FilterPillRow.fadeWidth / rect.width).clamp(0.0, 1.0);
              return LinearGradient(
                colors: [const Color(0xFF000000), const Color(0xFF000000), Color(_more ? 0x00000000 : 0xFF000000)],
                stops: [0, 1 - fade, 1],
              ).createShader(rect);
            },
            child: row,
          );
    // 가운데 맞춤 부모(역 선택기의 Column) 안에서도 짧은 칩 줄은 왼쪽에 붙는다
    return SizedBox(
      width: double.infinity,
      child: Align(alignment: AlignmentDirectional.centerStart, child: masked),
    );
  }
}

/// [FilterPillRow]의 오른쪽 끝이 지금 흐린가. 시험용이다
@visibleForTesting
bool filterPillRowFaded(State state) => state is _FilterPillRowState && state._more;

const softShadow = [
  BoxShadow(color: Color(0x24000000), offset: Offset(0, 2), blurRadius: 10),
];

/// 밑줄 탭. 토글을 두 줄 쌓지 않으려고 쓴다.
class UnderlineTabs<T> extends StatelessWidget {
  const UnderlineTabs({
    super.key,
    required this.values,
    required this.label,
    required this.selected,
    required this.onChanged,
  });

  final List<T> values;
  final String Function(T value) label;
  final T selected;
  final ValueChanged<T> onChanged;

  /// 좌우 여백
  static const side = pageGutter;

  /// 탭 글 양옆 여유를 합친 폭
  static const gap = 12.0;

  /// 탭 하나를 누르는 높이의 하한
  static const minHeight = 48.0;

  TextStyle? _style(BuildContext context, {required bool selected}) {
    final tokens = context.tokens;
    return Theme.of(context).textTheme.bodyLarge?.copyWith(
          fontSize: 15,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
          color: selected ? tokens.text : tokens.textMuted,
        );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    // 폭은 선택된 꼴(굵게)로 잰다. 고를 때마다 칸이 출렁이지 않는다. 굵은 텍스트 설정도 textWidth가 반영한다
    final measureStyle = DefaultTextStyle.of(context).style.merge(_style(context, selected: true));
    final widths = [for (final value in values) textWidth(context, label(value), measureStyle).ceilToDouble()];
    return DecoratedBox(
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: tokens.hairline))),
      // 칸 나누기 (13회차 실기기: 탭이 왼쪽에 몰려 오른쪽이 비었다)
      // 1. 가장 긴 탭이 균등 칸에 들어가면 폭을 똑같이 나눈다. 2. 아니면 글 폭에 비례해 나눈다(스크롤 없음).
      // 3. 글 폭 합이 화면을 넘을 때만 옆으로 넘긴다
      child: LayoutBuilder(builder: (context, box) {
        final inner = box.maxWidth - side * 2;
        final longest = widths.fold(0.0, (a, b) => a > b ? a : b);
        final total = widths.fold(0.0, (a, b) => a + b) + gap * values.length;
        if (box.maxWidth.isFinite && longest <= inner / values.length - gap) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: side),
            child: Row(children: [for (final value in values) Expanded(child: _tab(context, value))]),
          );
        }
        if (box.maxWidth.isFinite && total <= inner) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: side),
            child: Row(children: [
              for (final (i, value) in values.indexed) Expanded(flex: ((widths[i] + gap) * 10).round(), child: _tab(context, value)),
            ]),
          );
        }
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: side),
          child: Row(children: [for (final value in values) _tab(context, value)]),
        );
      }),
    );
  }

  Widget _tab(BuildContext context, T value) {
    final tokens = context.tokens;
    final on = value == selected;
    return Semantics(
      button: true,
      selected: on,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onChanged(value),
        child: Container(
          constraints: const BoxConstraints(minHeight: minHeight),
          alignment: Alignment.center,
          padding: const EdgeInsets.fromLTRB(gap / 2, 14, gap / 2, 12),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(width: 2, color: on ? tokens.text : Colors.transparent)),
          ),
          child: Text(
            label(value),
            maxLines: 1,
            softWrap: false,
            textAlign: TextAlign.center,
            style: _style(context, selected: on),
          ),
        ),
      ),
    );
  }
}
