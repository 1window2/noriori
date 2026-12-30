import 'dart:math' as math;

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
import 'route_strip.dart';
import 'walk_text.dart';

// 후보 타일 (DESIGN §6.1): 띠 + km, 「환승역 사슬」 제목, 부제.
// - 고른 출발역·도착역에서 걸으면 그 자리를 사슬의 처음·끝에 두 이름으로 적는다(「삿포로 ⇢ 삿포로(JR 홋카이도)」). 가운데서 이름이 같은 역으로 걸을 때도 같다.
// - 사슬: `▌노선 › ●환승역 › ▌노선`. 말줄임·「n개 더」가 없고, 줄은 덩어리(노선 낱말·역 이름) 사이에서만 바뀐다.
// - 모든 후보의 띠와 글이 같은 꼴이다: 노선은 보통 굵기, 갈아타는 역은 굵게. 1번과 같은 구간도 흐리지 않는다(사용자 결정 2026-12-24).
// - 4줄을 넘을 때만 줄인다: 2번부터 1번과 같은 구간 묶음(2구간 이상)을 「1번과 같음 · 노선 n」 알약으로 접고, 그래도 넘치고 압축이 2줄
//   이상 아끼면 노선 이름 대신 색 눈금(「노선 이름 보기」로 그 자리에서 펼침).

/// 사슬의 꼴: 전체 / 1번 대비(같은 묶음 접음) / 압축(노선 이름 대신 색 눈금).
enum ChainForm { full, relative, compact }

/// 사슬 한 덩어리. 줄바꿈은 덩어리 사이에서만 한다(역 이름은 끊지 않는다).
final class ChainUnit {
  const ChainUnit(this.width, this.child);

  final double width;
  final Widget child;
}

/// 줄 예산. 넘으면 1번 대비 → 압축 차례로 줄여 본다. 폭·글자 크기·언어마다 잰 줄 수 표가 바탕이다
/// (DESIGN §6.1).
const chainBudget = 4;

/// 압축은 이만큼 줄을 아낄 때만 쓴다(역 이름이 길이를 정하는 도심 경로에서 노선 이름만 잃는 것을 막음).
const compactSaving = 2;

/// 이름이 같은 후보를 가르는 말(「(무사시코스기 경유)」). 없으면 빈 글이다.
String choiceNoteText(BuildContext context, ChoiceNote? note) {
  if (note == null) return '';
  return parenthesized(context, note.via ? context.t.journey.viaStation(name: note.name) : note.name);
}

class _ChainBuilder {
  _ChainBuilder(this.context, this.choice, this.form);

  final BuildContext context;
  final ChoiceView choice;
  final ChainForm form;

  late final AppTokens tokens = context.tokens;
  late final TextTheme text = Theme.of(context).textTheme;
  late final TextScaler scaler = MediaQuery.textScalerOf(context);
  late final Translations t = context.t;
  late final bool cjk = Localizations.localeOf(context).languageCode == 'ja';

  double _textWidth(String s, TextStyle style) => s.isEmpty ? 0 : textWidth(context, s, style);

  TextStyle get _sepStyle => text.bodyMedium!.copyWith(color: tokens.textMuted);

  TextStyle get _lineStyle => text.bodyMedium!.copyWith(fontWeight: FontWeight.w400, color: tokens.text);

  /// 갈아타는 역은 굵게, 내리지 않는 경유역은 흐리게.
  TextStyle _stopStyle(ChainStop stop) => stop.mark == StopMark.via
      ? text.bodyMedium!.copyWith(fontWeight: FontWeight.w400, color: tokens.textMuted)
      : text.bodyMedium!.copyWith(fontWeight: FontWeight.w700, color: tokens.text);

  /// 노선 한 구간: 첫 낱말에 배지(또는 색 칩), 끝 낱말에 뒤 구분자. 일본어는 한 덩어리.
  List<ChainUnit> _line(int k, String tail) {
    final segment = choice.segments[k];
    final name = '${segment.name}${choiceNoteText(context, choice.notes[k])}';
    final words = cjk ? [name] : name.split(' ');
    final style = _lineStyle;
    final mark = segment.mark;
    final beside = LineMark.gapBeside(context, mark.emblem, 4);
    final markW = LineMark.widthOf(context, code: mark.code, shape: mark.shape, emblem: mark.emblem) + beside;
    return [
      for (final (i, word) in words.indexed)
        () {
          final last = i == words.length - 1;
          final body = last ? word : '$word ';
          final w = (i == 0 ? markW : 0) + _textWidth(body, style) + (last ? _textWidth(tail, _sepStyle) : 0);
          return ChainUnit(
            w,
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (i == 0) ...[LineMark(code: mark.code, shape: mark.shape, emblem: mark.emblem, color: segment.color, neutral: k), SizedBox(width: beside)],
                Flexible(
                  child: Text.rich(TextSpan(children: [
                    TextSpan(text: body, style: style),
                    if (last && tail.isNotEmpty) TextSpan(text: tail, style: _sepStyle),
                  ])),
                ),
              ],
            ),
          );
        }(),
    ];
  }

  /// 색 눈금(압축 꼴에서 노선 이름 대신). 띠의 조각과 차례가 같다.
  ChainUnit _tick(int k, String tail) {
    final color = colorOfHex(choice.segments[k].color) ?? routeNeutral(context, k);
    final h = scaler.scale(14);
    return ChainUnit(
      5 + 3 + _textWidth(tail, _sepStyle),
      Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 5, height: h, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(1.5))),
        const SizedBox(width: 3),
        if (tail.isNotEmpty) Text(tail, style: _sepStyle),
      ]),
    );
  }

  ChainUnit _stop(int k, String tail) => _station(choice.stops[k], chainTitle(context, choice.stops[k]), tail);

  /// 출발이나 도착에서 걷는 자리.
  ChainUnit _end(EndWalkView end, String tail, {required bool entry}) =>
      _station(const ChainStop(node: '', name: '', mark: StopMark.walk), endTitle(context, end, entry: entry), tail);

  ChainUnit _station(ChainStop stop, StopTitle title, String tail) {
    final style = _stopStyle(stop);
    final dot = scaler.scale(11);
    final w = dot + 3 + stopTitleWidth(context, title, style) + _textWidth(tail, _sepStyle);
    return ChainUnit(
      w,
      Row(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(width: dot, height: dot, child: CustomPaint(painter: _StopDotPainter(stop, tokens))),
        const SizedBox(width: 3),
        Flexible(
          child: Text.rich(TextSpan(children: [
            stopTitleSpan(title, style: style, color: tokens.walkTransfer),
            if (tail.isNotEmpty) TextSpan(text: tail, style: _sepStyle),
          ])),
        ),
      ]),
    );
  }

  ChainUnit _same(int n, String tail) {
    final style = text.bodySmall!.copyWith(color: tokens.textMuted);
    final label = t.journey.sameAsFirst(n: n);
    return ChainUnit(
      16 + _textWidth(label, style) + _textWidth(tail, _sepStyle),
      Row(mainAxisSize: MainAxisSize.min, children: [
        Flexible(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(color: tokens.textMuted.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(4)),
            child: Text(label, style: style),
          ),
        ),
        if (tail.isNotEmpty) Text(tail, style: _sepStyle),
      ]),
    );
  }

  List<ChainUnit> build() {
    final out = <ChainUnit>[];
    final n = choice.segments.length;
    final compact = form == ChainForm.compact;
    final fold = form == ChainForm.full ? const <int, int>{} : choice.same;
    const arrow = ' › ';
    final gap = compact ? '  ' : arrow;
    final (:entry, :exit) = choice.ends;
    if (entry != null) out.add(_end(entry, gap, entry: true));
    var k = 0;
    while (k < n) {
      final end = fold[k];
      if (end != null) {
        final stay = end < n && choice.stops[end - 1].mark == StopMark.stay;
        out.add(_same(end - k, end == n ? (exit == null ? '' : arrow) : (stay ? ' · ' : arrow)));
        k = end;
        if (k < n && !stay) out.add(_stop(k - 1, arrow));
        continue;
      }
      final last = k == n - 1;
      final stop = last || k >= choice.stops.length ? null : choice.stops[k];
      final stay = stop != null && stop.mark == StopMark.stay;
      final keep = !compact || (choice.index > 0 && choice.diff.contains(k)) || choice.notes.containsKey(k);
      final tail = last && exit == null ? '' : (stay ? ' · ' : (compact && !keep ? '' : gap));
      if (keep) {
        // 앞 구분자와 기호 사이. 줄의 첫 덩어리가 되면 필요 없는 자리라 앞 덩어리의 끝에 둔다
        final before = LineMark.gapBeside(context, choice.segments[k].mark.emblem, 0) - _textWidth(' ', _sepStyle);
        if (out.isNotEmpty && before > 0) {
          final prev = out.removeLast();
          out.add(ChainUnit(prev.width + before, Padding(padding: EdgeInsets.only(right: before), child: prev.child)));
        }
        out.addAll(_line(k, tail));
      } else {
        out.add(_tick(k, tail));
      }
      if (stop != null && !stay) out.add(_stop(k, gap));
      k++;
    }
    if (exit != null) out.add(_end(exit, '', entry: false));
    return out;
  }
}

/// [units]를 [width]에 채울 때의 줄 수(Wrap과 같은 탐욕 배치, 줄보다 긴 덩어리는 안에서 줄을 바꾼다).
///
/// 폭이 없는 자리(배치가 정해지기 전의 0폭)에서는 한 덩어리도 놓을 수 없어 세지 않고 1줄이다.
int chainLines(List<ChainUnit> units, double width) {
  if (width <= 0) return 1;
  var lines = 1;
  var cur = 0.0;
  for (final unit in units) {
    var w = unit.width;
    if (cur > 0 && cur + w > width + 0.5) {
      lines++;
      cur = 0;
    }
    while (w > width + 0.5) {
      w -= width;
      lines++;
    }
    cur += w;
  }
  return lines;
}

/// 꼴 고르기(DESIGN §6.1): 전체가 예산 안이면 전체, 아니면 1번 대비, 그래도 넘치면 압축이 2줄 이상 아낄 때만 압축.
ChainForm pickChainForm(BuildContext context, ChoiceView choice, double width) {
  final full = chainLines(_ChainBuilder(context, choice, ChainForm.full).build(), width);
  if (full <= chainBudget) return ChainForm.full;
  var best = full;
  var form = ChainForm.full;
  if (choice.index > 0 && choice.same.isNotEmpty) {
    final rel = chainLines(_ChainBuilder(context, choice, ChainForm.relative).build(), width);
    if (rel <= chainBudget) return ChainForm.relative;
    if (rel < best) {
      best = rel;
      form = ChainForm.relative;
    }
  }
  final compact = chainLines(_ChainBuilder(context, choice, ChainForm.compact).build(), width);
  return compact <= best - compactSaving ? ChainForm.compact : form;
}

/// 사슬 그림. 말줄임이 없고, 덩어리 사이에서만 줄을 바꾼다.
class ChainView extends StatelessWidget {
  const ChainView({super.key, required this.choice, required this.form});

  final ChoiceView choice;
  final ChainForm form;

  @override
  Widget build(BuildContext context) => Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        // 줄마다 기호가 서므로 위아래 기호 사이도 옆만큼 뗀다
        runSpacing: [for (final segment in choice.segments) LineMark.gapBeside(context, segment.mark.emblem, 4)].fold(4, math.max),
        children: [for (final unit in _ChainBuilder(context, choice, form).build()) unit.child],
      );
}

/// 경계 점: 내림 = 꽉 찬 점, 직통 가능 = 작은 점 + 겹고리, 도보 = 주황 점, 경유 = 마름모(내리지 않으면 흐림).
class _StopDotPainter extends CustomPainter {
  _StopDotPainter(this.stop, this.tokens);

  final ChainStop stop;
  final AppTokens tokens;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width * 0.3;
    if (stop.via) {
      final d = r * 1.3;
      final path = Path()
        ..moveTo(c.dx, c.dy - d)
        ..lineTo(c.dx + d, c.dy)
        ..lineTo(c.dx, c.dy + d)
        ..lineTo(c.dx - d, c.dy)
        ..close();
      canvas.drawPath(path, Paint()..color = stop.mark == StopMark.via ? tokens.textMuted : tokens.lineRidden);
      return;
    }
    switch (stop.mark) {
      case StopMark.alight:
        canvas.drawCircle(c, r, Paint()..color = tokens.lineRidden);
      case StopMark.through:
        canvas.drawCircle(c, r * 0.8, Paint()..color = tokens.lineRidden);
        canvas.drawCircle(
            c,
            size.width / 2 - 0.75,
            Paint()
              ..color = tokens.lineRidden
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.2);
      case StopMark.walk:
        canvas.drawCircle(c, r, Paint()..color = tokens.walkTransfer);
      case StopMark.via:
      case StopMark.stay:
        break;
    }
  }

  @override
  bool shouldRepaint(_StopDotPainter old) => old.stop != stop || old.tokens != tokens;
}

/// 후보의 띠 조각(표시 구간 단위, 경계는 처음 값). 색이 없는 구간의 톤은 사슬의 기호·색 눈금처럼 구간 차례로 정한다.
({List<StripPiece> pieces, List<StripCut> cuts}) choiceStrip(BuildContext context, ChoiceView choice) {
  final pieces = [
    for (final (k, segment) in choice.segments.indexed) StripPiece(hueBands(segment.hues, routeNeutral(context, k))),
  ];
  final cuts = [
    for (final stop in choice.stops)
      switch (stop.mark) {
        StopMark.walk => StripCut.walk,
        StopMark.stay || StopMark.via => StripCut.through,
        _ => StripCut.alight,
      },
  ];
  return (pieces: pieces, cuts: cuts);
}

/// 거리 뒤에 서는 역 수를 붙인 글(「12.0 km · 15개 역」). 서는 역이 없으면 거리만이다. 수와 단위는 한 덩어리로 줄을 바꾼다.
String kmStopsText(BuildContext context, String km, int stops) =>
    [km, if (stops > 0) context.t.journey.stops(n: stops)].map((part) => part.replaceAll(' ', '\u00A0')).join(' · ');

/// km 차이 글(±0.0 km 포함).
String kmDeltaText(int meters) {
  if (meters == 0) return '±0.0 km';
  return '${meters > 0 ? '+' : '−'}${kmLabel(meters.abs())} km';
}

/// 후보 타일. 고른 타일은 라디오 + 옅은 바탕(기록 파랑 6%). [highlighted]면 왼쪽에 강조 띠(상세 「다른 경로」에서 왔을 때).
class JourneyChoiceTile extends StatelessWidget {
  const JourneyChoiceTile({
    super.key,
    required this.choice,
    required this.base,
    required this.selected,
    required this.onTap,
    this.highlighted = false,
    this.expanded = false,
    this.onExpand,
  });

  final ChoiceView choice;

  /// 1번 후보(km 차이 기준).
  final ChoiceView base;
  final bool selected;
  final bool highlighted;

  /// 압축 꼴을 펼쳐 노선 이름을 보인다.
  final bool expanded;
  final VoidCallback onTap;
  final VoidCallback? onExpand;

  @override
  Widget build(BuildContext context) {
    final t = context.t.journey;
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final accent = Theme.of(context).colorScheme.primary;
    final second = choice.index > 0;
    final km = kmStopsText(context, '${kmLabelOf(choice.meters, estimated: choice.estimated)} km', choice.stopCount);
    final delta = second ? kmDeltaText(choice.meters - base.meters) : null;
    final note = [
      t.linesCount(n: choice.segments.length),
      if (choice.shownTransfers == 0) t.changesNone else t.changes(n: choice.shownTransfers),
      if (choice.throughs > 0) t.throughCount(n: choice.throughs),
      ...endNotes(context, choice.ends),
    ].join(' · ');
    final shape = choiceStrip(context, choice);
    final kmStyle = text.bodyMedium?.copyWith(fontFeatures: tabularFigures);
    final (:entry, :exit) = choice.ends;
    final lead = entry != null, tail = exit != null;
    final names = [
      if (entry != null) spokenTitle(context, endTitle(context, entry, entry: true)),
      for (final (k, segment) in choice.segments.indexed) ...[
        '${segment.name}${choiceNoteText(context, choice.notes[k])}',
        if (k < choice.stops.length && choice.stops[k].mark != StopMark.stay) spokenTitle(context, chainTitle(context, choice.stops[k])),
      ],
      if (exit != null) spokenTitle(context, endTitle(context, exit, entry: false)),
    ].join(', ');
    return LayoutBuilder(builder: (context, box) {
      // 글 폭 = 타일 폭 − 왼쪽 16 − 라디오 24 − 틈 12 − 오른쪽 20
      final width = box.maxWidth - 72;
      final picked = pickChainForm(context, choice, width);
      final compact = picked == ChainForm.compact;
      final form = compact && expanded ? (second && choice.same.isNotEmpty ? ChainForm.relative : ChainForm.full) : picked;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          TapSemantics(
            selected: selected,
            inMutuallyExclusiveGroup: true,
            label: [t.candidate(n: choice.index + 1), names, km, note, ?delta].join(', '),
            onTap: onTap,
            child: InkWell(
              onTap: onTap,
              child: Container(
                decoration: BoxDecoration(
                  // 6%는 까닭이 기록에 없다
                  color: selected ? tokens.lineRidden.withValues(alpha: 0.06) : null,
                  border: highlighted ? Border(left: BorderSide(color: accent, width: 3)) : null,
                ),
                padding: EdgeInsets.fromLTRB(highlighted ? 13 : 16, 10, 20, compact ? 2 : 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 12,
                  children: [
                    Icon(selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                        color: selected ? accent : tokens.textMuted),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        spacing: 6,
                        children: [
                          if (choice.combined)
                            Text(t.comboTitle, style: text.labelMedium?.copyWith(color: accent, fontWeight: FontWeight.w700)),
                          // 글 옆에 띠의 조각이 다 들지 않으면 글을 띠 아래로 내린다
                          if (width - 10 - textWidth(context, km, kmStyle) >= RouteStrip.leastWidth(shape.pieces, shape.cuts, lead: lead, tail: tail))
                            Row(
                              spacing: 10,
                              children: [
                                Expanded(child: RouteStrip(pieces: shape.pieces, cuts: shape.cuts, height: 6, lead: lead, tail: tail)),
                                Text(km, style: kmStyle),
                              ],
                            )
                          else ...[
                            RouteStrip(pieces: shape.pieces, cuts: shape.cuts, height: 6, lead: lead, tail: tail),
                            Text(km, style: kmStyle),
                          ],
                          ChainView(choice: choice, form: form),
                          Text.rich(
                            TextSpan(children: [
                              TextSpan(text: note),
                              if (delta != null) TextSpan(text: ' · $delta', style: TextStyle(fontFeatures: tabularFigures, color: tokens.text)),
                            ]),
                            style: text.bodySmall?.copyWith(color: tokens.textMuted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (compact && onExpand != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(44, 0, 16, 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: ValueKey('choice-lines-${choice.index}'),
                  onPressed: onExpand,
                  icon: Icon(expanded ? Icons.expand_less : Icons.expand_more, size: 18),
                  label: Text(expanded ? t.linesHide : t.linesShow),
                ),
              ),
            ),
        ],
      );
    });
  }
}
