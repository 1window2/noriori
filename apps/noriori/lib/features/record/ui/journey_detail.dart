import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/date_text.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../app/transfer_word.dart';
import '../../../app/widgets/long_word.dart';
import '../../../app/widgets/tap_semantics.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../i18n/strings.g.dart';
import '../controller/journey_display.dart';
import 'journey_choice_tile.dart' show kmStopsText;
import 'line_mark.dart';
import 'line_search_screen.dart' show TaggedTitle;
import 'walk_text.dart';

// 고른 경로의 상세: 역마다 한 줄 세로 노선도 (DESIGN §6.1 「경로 상세」).
// 줄기는 「이번에 기록될 구간」이라 기록 파랑 하나이고 노선 색은 칠하지 않는다.
// - 점: 내림·처음·끝 = 꽉 찬 점, 직통(내리지 않음) = 빈 고리, 통과 고정 = 펼친 통과역과 같은 작은 흰 점, 도보 = 줄기를 끊고 주황 점선.
// - 출발·도착에서 걷기: 기록되지 않는 자리라 줄기 밖이다. 고른 역은 흐린 고리([JourneyEndStationRow]), 그 사이는 주황 점선 한 줄
//   ([JourneyEndWalkBand])이고 누를 수 없다.
// - 역 사이 구간 띠: 배지(없으면 색 칩) + 이름 · km · n개 역. 누르면 그 사이에 서는 역이 작은 고리로 펼쳐진다. 계통 이름이면 아래 작은 글 「기록 노선 …」(두 이름이 같으면 없음).
// - 겹치는 구간(고를 계통이 있음)에는 「운행 계통 고르기 · 계통 n ›」 줄이 따로 있다.
// - 경계 스위치 이름표는 「내려서 환승함」 고정, 아래 작은 줄만 상태를 보인다: 켜짐이면 「직통 가능」(근거 있을 때), 꺼짐이면
//   「같은 열차로 직통」 (이름표를 상태마다 바꾸면 꺼진 「내리지 않음」이 이중 부정으로 읽힘).

/// 줄기 칸 폭.
const stemWidth = 56.0;

enum StemDot { filled, ring, pass, walk }

class _StemPainter extends CustomPainter {
  _StemPainter({required this.above, required this.below, required this.dot, required this.tokens, this.walkAbove = false, this.walkBelow = false, this.dotY});

  final bool above;
  final bool below;

  /// 줄기 대신 끝에서 걷기의 점선을 잇는다.
  final bool walkAbove;
  final bool walkBelow;
  final StemDot dot;

  /// 점의 세로 자리. null이면 줄 가운데다.
  final double? dotY;
  final AppTokens tokens;

  @override
  void paint(Canvas canvas, Size size) {
    const x = stemWidth / 2;
    const w = 6.0;
    final y = dotY ?? size.height / 2;
    final blue = Paint()..color = tokens.lineRidden;
    if (walkAbove) _dotted(canvas, y - 14, 0, tokens.walkTransfer);
    if (walkBelow) _dotted(canvas, y + 14, size.height, tokens.walkTransfer);
    if (dot == StemDot.walk) {
      if (above) canvas.drawRect(Rect.fromLTRB(x - w / 2, 0, x + w / 2, y - 12), blue);
      if (below) canvas.drawRect(Rect.fromLTRB(x - w / 2, y + 12, x + w / 2, size.height), blue);
      final dash = Paint()
        ..color = tokens.walkTransfer
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round;
      for (var d = y - 7.0; d < y + 7; d += 5) {
        canvas.drawLine(Offset(x, d), Offset(x, d + 2 < y + 7 ? d + 2 : y + 7), dash);
      }
      for (final at in [y - 12, y + 12]) {
        canvas.drawCircle(Offset(x, at), 5, blue);
      }
      return;
    }
    if (above) canvas.drawRect(Rect.fromLTRB(x - w / 2, 0, x + w / 2, y), blue);
    if (below) canvas.drawRect(Rect.fromLTRB(x - w / 2, y, x + w / 2, size.height), blue);
    switch (dot) {
      case StemDot.filled:
        canvas.drawCircle(Offset(x, y), 8, blue);
      case StemDot.ring:
        canvas.drawCircle(Offset(x, y), 8, Paint()..color = tokens.surface);
        canvas.drawCircle(
            Offset(x, y),
            8,
            Paint()
              ..color = tokens.lineRidden
              ..style = PaintingStyle.stroke
              ..strokeWidth = 3);
      case StemDot.pass:
        _passDot(canvas, Offset(x, y), tokens.surface);
      case StemDot.walk:
        break;
    }
  }

  @override
  bool shouldRepaint(_StemPainter old) =>
      old.above != above ||
      old.below != below ||
      old.walkAbove != walkAbove ||
      old.walkBelow != walkBelow ||
      old.dot != dot ||
      old.dotY != dotY ||
      old.tokens != tokens;
}

/// 서지 않고 지나는 역의 점. 줄기 한가운데의 작고 옅은 점이고, 펼친 구간의 통과역과 경계의 통과역이 같은 것을 쓴다.
void _passDot(Canvas canvas, Offset at, Color hole) => canvas.drawCircle(at, 2, Paint()..color = hole.withValues(alpha: 0.6));

/// 끝에서 걷기의 세로 점선: 줄기 칸 가운데를 [from]부터 [to]까지.
void _dotted(Canvas canvas, double from, double to, Color color) {
  final step = to < from ? -6.0 : 6.0;
  for (var y = from; to < from ? y > to : y < to; y += step) {
    canvas.drawCircle(Offset(stemWidth / 2, y), 1.75, Paint()..color = color);
  }
}

/// 고른 출발역·도착역 가운데 열차를 타거나 내리지 않은 역. 지름 16dp의 흐린 고리이고 옆에 「출발」·「도착」을 적는다.
class JourneyEndStationRow extends StatelessWidget {
  const JourneyEndStationRow({super.key, required this.name, required this.entry});

  final String name;

  /// 출발역이다.
  final bool entry;

  @override
  Widget build(BuildContext context) {
    final t = context.t.journey;
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final word = text.bodyMedium?.copyWith(color: tokens.textMuted);
    return MergeSemantics(
      child: CustomPaint(
        painter: _EndRingPainter(entry: entry, tokens: tokens),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(stemWidth, 4, 16, 4),
            child: Row(
              spacing: 8,
              children: [
                Expanded(child: LongWordText(name, style: text.bodyLarge?.copyWith(color: tokens.textMuted))),
                Text(entry ? t.from : t.to, style: word),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EndRingPainter extends CustomPainter {
  const _EndRingPainter({required this.entry, required this.tokens});

  final bool entry;
  final AppTokens tokens;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    entry ? _dotted(canvas, y + 14, size.height, tokens.walkTransfer) : _dotted(canvas, y - 14, 0, tokens.walkTransfer);
    canvas.drawCircle(
        Offset(stemWidth / 2, y),
        7,
        Paint()
          ..color = tokens.textMuted
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2);
  }

  @override
  bool shouldRepaint(_EndRingPainter old) => old.entry != entry || old.tokens != tokens;
}

/// 고른 역과 타거나 내린 역 사이의 걷기 한 줄(「간접환승 · 기록 제외」). 구간이 아니라 서는 역도 화살표도 없다.
class JourneyEndWalkBand extends StatelessWidget {
  const JourneyEndWalkBand({super.key, required this.kind});

  final TransferKind kind;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final style = Theme.of(context).textTheme.bodySmall;
    return CustomPaint(
      painter: _EndWalkPainter(tokens.walkTransfer),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 30),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(stemWidth + 4, 3, 16, 3),
          child: Align(
            alignment: Alignment.centerLeft,
            heightFactor: 1,
            child: Text.rich(TextSpan(children: [
              TextSpan(text: transferWord(context, kind), style: style?.copyWith(color: tokens.walkTransferText)),
              TextSpan(text: ' · ${context.t.journey.notRecorded}', style: style?.copyWith(color: tokens.textMuted)),
            ])),
          ),
        ),
      ),
    );
  }
}

class _EndWalkPainter extends CustomPainter {
  const _EndWalkPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) => _dotted(canvas, 3, size.height, color);

  @override
  bool shouldRepaint(_EndWalkPainter old) => old.color != color;
}

/// 「다른 경로 n」 작은 칩: 이 자리에서 갈라지는 다른 후보가 있다. 누르면 시트에서 그 후보들을 강조한다
/// (「갈림: 2·4·5번」 번호 나열은 뜻이 안 읽힘).
class OtherRoutesChip extends StatelessWidget {
  const OtherRoutesChip({super.key, required this.count, required this.onTap});

  final int count;
  final VoidCallback onTap;

  /// 글을 줄이지 않은 칩의 폭: 두 아이콘(13)·사이(4×2)·안쪽 여백(8 + 6)·테두리와 반올림 몫.
  static double widthOf(BuildContext context, int count) =>
      textWidth(context, context.t.journey.otherRoutes(n: count), Theme.of(context).textTheme.labelSmall) +
      MediaQuery.textScalerOf(context).scale(13) * 2 +
      8 + 14 + 4;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final accent = Theme.of(context).colorScheme.primary;
    final size = MediaQuery.textScalerOf(context).scale(13);
    final label = context.t.journey.otherRoutes(n: count);
    // 보이는 칩은 작아도 누르고 읽는 자리는 위아래의 빈 곳까지 48이다
    return TapSemantics(
      container: true,
      label: label,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            widthFactor: 1,
            heightFactor: 1,
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(12),
                child: Ink(
                  padding: const EdgeInsets.fromLTRB(8, 3, 6, 3),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: accent.withValues(alpha: 0.5)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 4,
                    children: [
                      Icon(Icons.call_split, size: size, color: accent),
                      Flexible(
                        // 좁은 폭에서 낱말 가운데(「다른 경/로 1」)로 접지 않고 한 줄에 들도록 줄인다
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(label, maxLines: 1, softWrap: false, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: accent)),
                        ),
                      ),
                      Icon(Icons.chevron_right, size: size, color: tokens.textMuted),
                    ],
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

/// 역 줄의 역할.
enum StationRole { board, exit, boundary }

/// 역 한 줄: 처음(승차)·끝(하차)·경계. 경계는 판정에 따라 스위치·고정 글·도보다.
class JourneyStationRow extends StatelessWidget {
  const JourneyStationRow({
    super.key,
    required this.name,
    required this.role,
    this.call,
    this.transfer = TransferKind.direct,
    this.loading = false,
    this.value = true,
    this.onChanged,
    this.forks = 0,
    this.onFork,
    this.walked = false,
    this.passing,
    this.nominal = false,
  });

  /// 서류로만 나뉜 경계([nominalBoundaries]). 역 이름과 빈 고리만 두고 스위치를 숨긴다.
  final bool nominal;

  /// 경계 줄에서 열차가 서지 않고 지난 옆 역의 이름([passingAt]). 작은 글로 적는다.
  final String? passing;

  /// 처음·끝 줄: 고른 역에서 걸어왔거나 고른 역까지 걸어간다.
  final bool walked;

  final StopTitle name;
  final StationRole role;
  final BoundaryCall? call;

  /// 경계 줄의 환승 갈래([Network.transferKind]). null이면 이어지지 않는 두 역이라 말을 적지 않는다.
  final TransferKind? transfer;

  /// 판정을 읽는 중.
  final bool loading;

  /// 지금의 「내려서 환승」.
  final bool value;
  final ValueChanged<bool>? onChanged;

  /// 이 역에서 갈라지는 다른 후보 수.
  final int forks;
  final VoidCallback? onFork;

  /// 통과역 줄의 가장 낮은 높이.
  static const _passedHeight = 36.0;

  @override
  Widget build(BuildContext context) {
    final t = context.t.journey;
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final small = text.labelSmall?.copyWith(color: tokens.textMuted);
    final nameStyle = text.bodyLarge?.copyWith(fontWeight: FontWeight.w700);
    final width = MediaQuery.sizeOf(context).width;
    final room = width - stemWidth - 16;
    var sideMax = width * .5;
    // 오른쪽 말을 낱말 가운데서 끊지 않고 그리는 데 드는 폭(스위치 포함)
    var sideNeed = 0.0;
    final sideStyle = text.bodyMedium?.copyWith(color: tokens.textMuted);
    // 통과역의 이름과 「통과」. 펼친 구간의 통과역([JourneyStopRow])과 같은 글자다
    final passedStyle = text.bodySmall?.copyWith(color: tokens.textPassing);
    Widget sideWord(String word, {TextStyle? style}) {
      sideNeed = textWidth(context, word, style ?? sideStyle).ceilToDouble();
      return Text(word, style: style ?? sideStyle);
    }

    StemDot dot;
    Widget? side;
    String? note;
    switch (role) {
      case StationRole.board:
        dot = StemDot.filled;
        side = sideWord(t.stopBoard);
      case StationRole.exit:
        dot = StemDot.filled;
        side = sideWord(t.stopExit);
      case StationRole.boundary:
        final call = this.call;
        if (loading || call == null) {
          dot = StemDot.filled;
          side = Semantics(
            label: t.boundaryLoading,
            child: const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)),
          );
          break;
        }
        final via = call.kind == BoundaryKind.via;
        // 이관 이음매의 작은 글: 스위치 경계는 「{날짜} 이관 · 이후 직통」, 고정 경계는 「{날짜} 이관」 (DESIGN §6.1)
        final seam = call.seam;
        final seamDate = seam?.raw == null ? null : dateText(context.t, seam!.raw!);
        if (via) {
          note = t.boundaryVia;
        } else if (seam != null) {
          note = call.toggle
              ? (seamDate == null ? t.seamThroughUndated : t.seamThrough(date: seamDate))
              : (seamDate == null ? t.seamUndated : t.seam(date: seamDate));
        }
        if (passing case final name?) note = [context.t.record.passedAt(name: name), ?note].join(' · ');
        if (call.kind == BoundaryKind.walk && transfer != TransferKind.direct) {
          dot = StemDot.walk;
          final kind = transfer;
          if (kind == null) break;
          final word = transferWord(context, kind);
          final style = text.bodyMedium?.copyWith(color: tokens.walkTransferText);
          side = NoWidowText(word, textAlign: TextAlign.end, style: style);
          sideNeed = longestPieceWidth(context, noWidow(word), style).ceilToDouble();
          // 이름과 말이 한 줄에 다 들어가지 않으면 말이 먼저 줄을 바꾼다. 이름 뒤의 걷는 표시만 다음 줄로 떨어지지 않게
          final beside = room - 8 - stopTitleWidth(context, name, nameStyle).ceilToDouble() - 1;
          if (textWidth(context, word, style) > beside) sideMax = math.min(sideMax, math.max(width * .36, beside));
        } else if (nominal) {
          dot = StemDot.ring;
        } else if (call.toggle) {
          dot = value ? StemDot.filled : StemDot.ring;
          // 이름표는 고정, 아래 작은 줄만 상태: 켜짐 + 직통 근거면 「직통 가능」, 꺼짐이면 「같은 열차로 직통」
          final String? state = via ? null : (value ? (call.through && seam == null ? t.boundaryThrough : null) : t.boundaryStayed);
          final label = via ? t.boundaryStop : t.boundaryAlight;
          final labelStyle = text.bodySmall?.copyWith(color: tokens.text);
          // 이름표가 한 줄에 다 들어가면 절반을 조금 넘어도 준다(끝 글자만 다음 줄로 떨어지지 않게)
          final need = math.max(textWidth(context, label, labelStyle), state == null ? 0.0 : textWidth(context, state, small)).ceilToDouble() + 68;
          if (need <= width * .6) sideMax = math.max(sideMax, need);
          sideNeed = math.max(textWidth(context, label, labelStyle), state == null ? 0.0 : longestPieceWidth(context, noWidow(state), small)).ceilToDouble() + 68;
          // 스위치가 무엇을 켜는지 역 이름까지 함께 읽는다. 아래 작은 줄(직통 가능)은 그 상태의 설명이다
          side = TapSemantics(
            container: true,
            toggled: value,
            enabled: onChanged != null,
            label: [name.name, label, ?state].join(' · '),
            onTap: onChanged == null ? null : () => onChanged!(!value),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                Flexible(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      NoWidowText(label, textAlign: TextAlign.end, style: labelStyle),
                      if (state != null) NoWidowText(state, textAlign: TextAlign.end, style: small),
                    ],
                  ),
                ),
                Switch(value: value, onChanged: onChanged, materialTapTargetSize: MaterialTapTargetSize.shrinkWrap),
              ],
              ),
          );
        } else if (call.kind == BoundaryKind.passed) {
          dot = StemDot.pass;
          side = sideWord(t.boundaryPassed, style: passedStyle);
        } else {
          dot = StemDot.filled;
          side = sideWord(transferWord(context, TransferKind.direct));
        }
    }
    final passed = dot == StemDot.pass;
    final chip = forks > 0 && onFork != null ? OtherRoutesChip(count: forks, onTap: onFork!) : null;
    // 폭 나누기: 오른쪽 말은 낱말이 끊기지 않을 폭을 늘 받고(스위치 이름표는 한 줄) 남는 폭이 역 이름 칸이다. 그 칸에 칩이 안 들어가면 칩이,
    // 이름의 낱말(붙여 쓰는 글은 다섯 글자)이 안 들어가면 오른쪽 말이 아랫줄로 내려간다
    final chipBelow = chip != null && room - 8 - OtherRoutesChip.widthOf(context, forks) < sideNeed;
    if (chip != null && !chipBelow) sideMax = math.min(sideMax, math.max(width * .3, room - 8 - OtherRoutesChip.widthOf(context, forks)));
    // 줄 전체보다 긴 낱말은 다른 제목처럼 글자를 줄인다
    final shownStyle = fitLongWord(context, name.name, passed ? passedStyle : nameStyle, room);
    final piece = [name.name, ?name.next].map((part) => longestPieceWidth(context, part, shownStyle, letters: 5)).reduce(math.max).ceilToDouble();
    final left = room - 8 - piece;
    final sideBelow = left < sideNeed;
    sideMax = sideBelow ? room : math.max(sideNeed, math.min(sideMax, left));
    final sideBox = ConstrainedBox(constraints: BoxConstraints(maxWidth: sideMax), child: side);
    // 통과역은 「통과」와 점이 역 이름의 첫 줄에 선다. 이름 아래에 「다른 경로」 칩이 붙어도 가운데로 처지지 않는다
    final line = passed ? textHeight(context, shownStyle) : 0.0;
    final passedTop = math.max(4.0, (_passedHeight - line) / 2);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: stemWidth,
            child: CustomPaint(
              painter: _StemPainter(
                above: role != StationRole.board,
                below: role != StationRole.exit,
                walkAbove: walked && role == StationRole.board,
                walkBelow: walked && role == StationRole.exit,
                dot: dot,
                dotY: passed ? passedTop + line / 2 : null,
                tokens: tokens,
              ),
            ),
          ),
          Expanded(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: passed ? _passedHeight : 48),
              child: Padding(
                padding: EdgeInsets.fromLTRB(0, passed ? passedTop : 4, 16, 4),
                child: Column(
                  mainAxisAlignment: passed ? MainAxisAlignment.start : MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      spacing: 8,
                      crossAxisAlignment: passed ? CrossAxisAlignment.start : CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              MergeSemantics(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    WalkText(name,
                                        // 갈래는 오른쪽 글이 읽는다
                                        sayKind: false,
                                        color: tokens.walkTransfer,
                                        style: shownStyle),
                                    if (note != null) Text(note, style: small),
                                  ],
                                ),
                              ),
                              if (!chipBelow) ?chip,
                            ],
                          ),
                        ),
                        if (!sideBelow) sideBox,
                      ],
                    ),
                    if (chipBelow) Align(alignment: Alignment.centerLeft, child: chip),
                    if (sideBelow) Align(alignment: Alignment.centerRight, child: sideBox),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 구간의 줄기. 구간 전체 뒤에 한 번만 긋고, 위아래 역 줄과 1dp씩 겹쳐 실틈을 막는다.
class _RailPainter extends CustomPainter {
  const _RailPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) =>
      canvas.drawRect(Rect.fromLTRB(stemWidth / 2 - 3, -1, stemWidth / 2 + 3, size.height + 1), Paint()..color = color);

  @override
  bool shouldRepaint(_RailPainter old) => old.color != color;
}

/// 역 사이 구간 띠. 이름 줄을 누르면 구간 안에서 서는 역([stops])이 펼쳐진다. [onPick]이 있으면(겹치는 구간) 그 아래에 운행 계통 고르기
/// 줄이 따로 있다.
class JourneyLegBand extends StatelessWidget {
  const JourneyLegBand({
    super.key,
    required this.mark,
    required this.name,
    required this.legal,
    required this.km,
    this.stopCount = 0,
    this.stops = const [],
    this.open = false,
    this.onToggle,
    this.note = '',
    this.options = 0,
    this.trains = 0,
    this.train = false,
    this.onPick,
    this.forks = 0,
    this.onFork,
  });

  final LegMark mark;

  /// 보이는 이름(계통 이름 또는 법적 노선 이름).
  final String name;

  /// 이름 뒤의 가르는 말(「(무사시코스기 경유)」).
  final String note;

  /// 법적 노선의 그날 이름(「기록 노선」).
  final String legal;
  final String km;

  /// 타고 나서 서는 역의 수(「n개 역」).
  final int stopCount;

  /// 탄 역과 내린 역 사이에 서는 역과 애칭 열차가 지나는 역의 이름. 비어 있으면 펼칠 것이 없다.
  final List<({String name, bool skipped})> stops;

  /// [stops]를 펼쳤다.
  final bool open;
  final VoidCallback? onToggle;

  /// 고를 수 있는 계통 수.
  final int options;

  /// 고를 수 있는 애칭 열차 수.
  final int trains;

  /// [name]이 사용자가 고른 애칭 열차의 이름이다.
  final bool train;
  final VoidCallback? onPick;

  /// 이 구간 가운데서 갈라지는 다른 후보 수.
  final int forks;
  final VoidCallback? onFork;

  /// 펼친 역 목록과 다음 역 줄 사이의 틈.
  static const listGap = 12.0;

  @override
  Widget build(BuildContext context) {
    final t = context.t.journey;
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final accent = Theme.of(context).colorScheme.primary;
    final small = text.labelSmall?.copyWith(color: tokens.textMuted);
    final scaler = MediaQuery.textScalerOf(context);
    final motion = MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 200);
    // 계통 이름이 기록 노선 이름과 같으면 같은 말을 되풀이하지 않는다
    final recorded = train
        ? t.recordedAs(line: legal)
        : mark.serviceId == null || sameShownName(name, legal)
        ? null
        : switch (mark.source) {
            LegMarkSource.auto => '${t.autoService} · ${t.recordedAs(line: legal)}',
            LegMarkSource.picked => t.recordedAs(line: legal),
            LegMarkSource.legal => null,
          };
    final iconSize = scaler.scale(13);
    final folds = stops.isNotEmpty && onToggle != null;
    final amount = kmStopsText(context, km, stopCount);
    final skipped = stops.where((stop) => stop.skipped).length;
    final head = ConstrainedBox(
      constraints: BoxConstraints(minHeight: folds ? 44 : 30, minWidth: double.infinity),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(stemWidth + 4, 3, 16, 3),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              spacing: LineMark.gapBeside(context, mark.emblem, 8),
              children: [
                // 기호는 보이는 이름의 것만이다. 열차에는 기호가 없어 색 칩만 둔다
                train ? LineMark(code: null, color: mark.color) : LineMark(code: mark.code, shape: mark.shape, emblem: mark.emblem, color: mark.color),
                Flexible(
                  child: Text.rich(TextSpan(children: [
                    TextSpan(text: namesOf(context, '$name$note'), style: text.bodyMedium?.copyWith(color: tokens.text)),
                    TextSpan(text: ' · $amount', style: text.bodySmall?.copyWith(color: tokens.textMuted, fontFeatures: tabularFigures)),
                    if (folds) ...[
                      // 화살표가 혼자 다음 줄로 떨어지지 않게 앞 글에 묶는다
                      const TextSpan(text: '\u2060'),
                      WidgetSpan(
                        alignment: PlaceholderAlignment.middle,
                        child: AnimatedRotation(
                          turns: open ? 0.5 : 0,
                          duration: motion,
                          curve: Curves.easeOut,
                          child: Icon(Icons.expand_more, size: scaler.scale(18), color: accent),
                        ),
                      ),
                    ],
                  ])),
                ),
              ],
            ),
            if (recorded != null) Padding(padding: const EdgeInsets.only(left: 2), child: NamesText(recorded, style: small)),
          ],
        ),
      ),
    );
    final listed = open
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final stop in stops) JourneyStopRow(name: stop.name, skipped: stop.skipped),
              // 다음 경계의 역도 통과역이면 같은 모양이라, 띄우지 않으면 이 구간의 역으로 읽힌다
              const SizedBox(height: listGap),
            ],
          )
        : const SizedBox(width: double.infinity);
    return CustomPaint(
      painter: _RailPainter(tokens.lineRidden),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (folds)
            TapSemantics(
              label: ['$name$note', amount, if (skipped > 0) t.servicePasses(n: skipped), ?recorded].join(', '),
              expanded: open,
              onTap: onToggle,
              child: InkWell(key: ValueKey('leg-stops-${mark.run}-$name'), onTap: onToggle, child: head),
            )
          else
            MergeSemantics(child: head),
          if (onPick != null)
            MergeSemantics(
              child: InkWell(
                key: ValueKey('leg-service-${mark.run}-$name'),
                onTap: onPick,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(stemWidth + 4, 4, 16, 4),
                    child: Row(
                      spacing: 2,
                      children: [
                        Icon(Icons.tune, size: iconSize, color: accent),
                        Flexible(
                          child: Text(
                            train || mark.source == LegMarkSource.picked
                                ? t.changeService
                                : options == 0
                                ? '${context.t.train.pickTitle} · $trains'
                                : '${t.pickService} · ${t.servicesCount(n: options)}',
                            style: text.labelSmall?.copyWith(color: accent),
                          ),
                        ),
                        Icon(Icons.chevron_right, size: iconSize, color: tokens.textMuted),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          if (forks > 0 && onFork != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(stemWidth + 4, 0, 16, 0),
              child: Align(alignment: Alignment.centerLeft, child: OtherRoutesChip(count: forks, onTap: onFork!)),
            ),
          // 길이가 0인 AnimatedSize는 배치하다가 저를 다시 더럽혀 던진다. 움직이지 않을 때는 그대로 둔다
          if (folds)
            motion == Duration.zero
                ? listed
                : AnimatedSize(duration: motion, curve: Curves.easeOut, alignment: Alignment.topCenter, child: listed),
        ],
      ),
    );
  }
}

/// 펼친 구간의 역 한 줄. 누를 수 없다. 표시는 줄기([_RailPainter]) 위에 그린다: 서는 역은 고리이고, 애칭 열차가 지나는 역([skipped])은 고리 없이
/// 작은 점과 한 단계 작고 흐린 이름([AppTokens.textPassing])이다. 폐역의 색([AppTokens.textClosed])은 쓰지 않는다.
class JourneyStopRow extends StatelessWidget {
  const JourneyStopRow({super.key, required this.name, this.skipped = false});

  final String name;
  final bool skipped;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    return CustomPaint(
      painter: _StopDotPainter(ring: skipped ? null : tokens.lineRidden, hole: tokens.surface),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: skipped ? 22 : 28),
        child: Padding(
          padding: EdgeInsets.fromLTRB(stemWidth, skipped ? 3 : 5, 16, skipped ? 3 : 5),
          child: Align(
            alignment: Alignment.centerLeft,
            heightFactor: 1,
            child: LongWordText(
              name,
              style: skipped ? text.bodySmall?.copyWith(color: tokens.textPassing) : text.bodyMedium?.copyWith(color: tokens.text, fontWeight: FontWeight.w400),
              semanticsLabel: skipped ? context.t.record.passedAt(name: name) : null,
            ),
          ),
        ),
      ),
    );
  }
}

/// 서는 역의 고리([ring])나 지나는 역의 점([ring]이 null).
class _StopDotPainter extends CustomPainter {
  const _StopDotPainter({required this.ring, required this.hole});

  final Color? ring;
  final Color hole;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(stemWidth / 2, size.height / 2);
    final ring = this.ring;
    if (ring == null) return _passDot(canvas, center, hole);
    canvas.drawCircle(center, 5, Paint()..color = ring);
    canvas.drawCircle(center, 3, Paint()..color = hole);
  }

  @override
  bool shouldRepaint(_StopDotPainter old) => old.ring != ring || old.hole != hole;
}

/// 운행 계통 고르기 시트의 한 줄.
typedef ServiceRow = ({String id, String name, String? code, String? shape, LineEmblem? emblem, int? color, String span, int passes, String? also});

/// 고르기 시트의 열차 한 줄. [value]는 고르면 돌려줄 값이다.
typedef TrainPickRow = ({String value, String name, String? tag, String note});

/// 겹치는 구간의 운행 계통 고르기 (DESIGN §6.1). 맨 위 「정하지 않음 · 법적 노선」(고정, 고르면 기록 노선 그대로), 아래는 이 구간을 달리는
/// 계통: 기호·이름, 계통 전체 범위, 이 구간 통과 역 수, 이웃 구간까지 이어지는지. 계통이 많으면 시트가 화면 70%까지 늘고 제목 아래만 스크롤한다.
/// 고르면 그 계통 ID, 「정하지 않음」이면 빈 글을 돌려준다.
///
/// 이 구간과 선로가 똑같은 애칭 열차([trains])는 계통 아래 「열차」 묶음이다. 계통이나 열차 하나만 고른다. 「열차」 줄이 여는 시트도 같은 틀이다:
/// [heading]과 [none]을 주고 계통 없이 연다.
class ServicePickSheet extends StatelessWidget {
  const ServicePickSheet({
    super.key,
    required this.title,
    required this.legal,
    required this.current,
    required this.rows,
    this.trains = const [],
    this.heading,
    this.none,
  });

  final String title;
  final String legal;

  /// 지금 고른 값. 어느 것도 아니면(구간마다 다른 열차) 줄에 없는 값이다.
  final String? current;
  final List<ServiceRow> rows;
  final List<TrainPickRow> trains;
  final String? heading;
  final String? none;

  @override
  Widget build(BuildContext context) {
    final t = context.t.journey;
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final small = text.bodySmall?.copyWith(color: tokens.textMuted);
    Widget row(String value, Widget? mark, String label, List<String> notes, {LineEmblem? emblem, String? tag}) {
      final on = (current ?? '') == value;
      void pick() => Navigator.pop(context, value);
      return TapSemantics(
        label: [label, ?tag, ...notes].join(', '),
        selected: on,
        inMutuallyExclusiveGroup: true,
        onTap: pick,
        child: InkWell(
          key: ValueKey('service-option-${value.isEmpty ? 'none' : value}'),
          onTap: pick,
          child: Container(
            color: on ? tokens.lineRidden.withValues(alpha: 0.06) : null,
            padding: const EdgeInsets.fromLTRB(16, 10, 20, 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [
                Icon(on ? Icons.radio_button_checked : Icons.radio_button_unchecked, color: on ? scheme.primary : tokens.textMuted),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 2,
                    children: [
                      if (mark == null)
                        TaggedTitle(label, tag: tag, style: text.bodyLarge)
                      else
                        Row(spacing: LineMark.gapBeside(context, emblem, 8), children: [mark, Flexible(child: NamesText(label, style: text.bodyLarge))]),
                      for (final note in notes) NamesText(note, style: small),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(padding: const EdgeInsets.fromLTRB(24, 16, 24, 0), child: Text(heading ?? (rows.isEmpty ? context.t.train.pickTitle : t.serviceTitle), style: text.titleMedium)),
            // 큰 글자·낮은 화면에서도 넘치지 않게 제목 아래는 한 목록이다. 「정하지 않음」은 늘 목록 맨 위다
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  Padding(padding: EdgeInsets.fromLTRB(24, 2, 24, rows.isEmpty ? 8 : 0), child: Text(title, style: text.bodyMedium)),
                  if (rows.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(24, 2, 24, 8), child: NoticeText(t.serviceNote, style: small)),
                  Divider(height: 1, color: tokens.hairline),
                  row('', Icon(Icons.horizontal_rule, size: 18, color: tokens.textMuted), none ?? t.serviceNone(line: legal), const []),
                  Divider(height: 1, color: tokens.hairline),
                  for (final r in rows)
                    row(
                      r.id,
                      LineMark(code: r.code, shape: r.shape, emblem: r.emblem, color: r.color),
                      r.name,
                      [r.span, if (r.passes > 0) t.servicePasses(n: r.passes), if (r.also != null) t.serviceAlso(range: r.also!)],
                      emblem: r.emblem,
                    ),
                  if (rows.isNotEmpty && trains.isNotEmpty) ...[
                    Divider(height: 1, color: tokens.hairline),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 12, 24, 4),
                      child: Semantics(header: true, child: Text(context.t.train.kind, style: small)),
                    ),
                  ],
                  // 열차는 기호·색 없이 글만이다 (DESIGN §2.13)
                  for (final r in trains) row(r.value, null, r.name, [r.note], tag: r.tag),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}
