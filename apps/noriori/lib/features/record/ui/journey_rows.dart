import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/date_text.dart';
import '../../../app/session_providers.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../i18n/strings.g.dart';
import '../controller/record_list_controller.dart' show RideSummary;
import '../controller/ride_filter.dart';
import 'ride_tile.dart';
import 'session_date.dart' show plannedLabel;

// 탑승 기록 목록의 이어 탄 기록 묶음 줄 (docs/research/v1.1.0-journey-list-design.md §2).
//
// 목록은 평평한 항목 열이다: 일반 줄 / 묶음 머리 / 하위 × k / 묶음 발. 접히면 머리 하나(아래로 겹친 카드 끝)만이고, 펼치면 머리·하위·발이
// 조각 장식으로 이어져 한 카드로 보인다. 발(아래 둥근 모서리)이 덩어리의 끝이다. 목록이 보이는 항목만 만든다.
// 일반 줄도 같은 폭·여백·모서리의 상자다(사용자 결정 2026-12-22). 묶음은 종이색으로 채워 튀어나온 카드이고, 일반 줄은 채우지 않고
// 테두리만 두른다(바탕이 화면 바탕 그대로, 겹친 끝 없음). 높이는 글 줄 수를 따른다. 두 줄의 뼈대는 [_UnitRow] 하나다.

/// 카드 바깥 좌우 여백.
const journeyCardInset = 8.0;

/// 카드 모서리 반지름.
const _radius = 12.0;

/// 하위 줄 들여쓰기와 안내선 자리(카드 안쪽 왼쪽에서).
const _childIndent = 40.0;
const _guideX = 28.0;

/// 고르는 동안의 체크 상자 자리: 카드 안쪽 왼쪽 여백과, 상자(48dp) 오른쪽의 글까지 간격. 머리·하위·일반 줄이 같은 열에 선다.
const _pickInset = 4.0;
const _pickGap = 4.0;

/// 접힌 카드 아래 겹친 카드 끝의 높이.
const journeyStackEdge = 4.0;

/// 덩어리 사이 간격.
const journeyGap = 8.0;

/// 카드 조각의 자리. [outline]은 묶음이 아닌 일반 줄이다.
enum CardPiece { whole, head, child, foot, outline }

/// 카드 조각 장식. 머리 = 위·양옆 테두리와 위 모서리, 하위 = 양옆, 발 = 아래·양옆과 아래 모서리, 통째 = 둥근 사각형과 겹친 끝,
/// 테두리 = 채우지 않은 둥근 사각형. 누름 물결은 채움 위에 그린다.
class JourneyCard extends StatelessWidget {
  const JourneyCard({super.key, required this.piece, required this.child, this.highlight = false});

  final CardPiece piece;
  final Widget child;

  /// 하위 줄 바탕을 강조색으로 칠한다(검색 결과).
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Padding(
      padding: EdgeInsets.only(
        left: journeyCardInset,
        right: journeyCardInset,
        bottom: piece == CardPiece.whole ? journeyStackEdge : 0,
      ),
      child: CustomPaint(
        painter: _PiecePainter(
          piece,
          fill: tokens.paper,
          // 12%와 45%는 까닭이 기록에 없다
          tint: highlight ? tokens.lineRidden.withValues(alpha: .12) : null,
          // 조각이 이어지는 자리에서 테두리가 겹친다. 반투명이면 그 자리만 진해지므로 섞은 불투명 색을 쓴다
          edge: Color.alphaBlend(tokens.textMuted.withValues(alpha: .45), tokens.paper),
        ),
        child: Material(type: MaterialType.transparency, child: child),
      ),
    );
  }
}

class _PiecePainter extends CustomPainter {
  const _PiecePainter(this.piece, {required this.fill, required this.edge, this.tint});

  final CardPiece piece;
  final Color fill;
  final Color edge;
  final Color? tint;

  static const _stroke = 1.5;

  @override
  void paint(Canvas canvas, Size size) {
    const h = _stroke / 2;
    final w = size.width;
    final ht = size.height;
    final round = piece == CardPiece.whole || piece == CardPiece.outline;
    final top = round || piece == CardPiece.head;
    final bottom = round || piece == CardPiece.foot;
    final topR = top ? _radius : 0.0;
    final bottomR = bottom ? _radius : 0.0;
    final rect = RRect.fromLTRBAndCorners(
      h,
      top ? h : -1,
      w - h,
      bottom ? ht - h : ht + 1,
      topLeft: Radius.circular(topR),
      topRight: Radius.circular(topR),
      bottomLeft: Radius.circular(bottomR),
      bottomRight: Radius.circular(bottomR),
    );
    final stroke = Paint()
      ..color = edge
      ..style = PaintingStyle.stroke
      ..strokeWidth = _stroke;
    if (piece == CardPiece.whole) {
      // 안에 여러 장: 좌우 6dp 안쪽, 아래 4dp에 같은 테두리의 둘째 카드 끝
      final under = RRect.fromLTRBR(h + 6, h + journeyStackEdge, w - h - 6, ht - h + journeyStackEdge, const Radius.circular(_radius));
      canvas
        ..drawRRect(under, Paint()..color = fill)
        ..drawRRect(under, stroke);
    }
    // 채움은 제 칸 위로 넘지 않는다(넘으면 위 줄의 강조 바탕 끝을 덮어 흰 실선이 남는다). 아래로만 1dp 겹쳐 줄 사이 실틈을 막는다
    if (piece != CardPiece.outline) {
      final body = tint == null ? fill : Color.alphaBlend(tint!, fill);
      canvas
        ..save()
        ..clipRect(Rect.fromLTRB(0, 0, w, ht + 1))
        ..drawRRect(rect, Paint()..color = body)
        ..restore();
    }
    switch (piece) {
      case CardPiece.whole:
      case CardPiece.outline:
        canvas.drawRRect(rect, stroke);
      case CardPiece.head:
        canvas.drawPath(
          Path()
            ..moveTo(h, ht + 1)
            ..lineTo(h, h + _radius)
            ..arcToPoint(const Offset(h + _radius, h), radius: const Radius.circular(_radius))
            ..lineTo(w - h - _radius, h)
            ..arcToPoint(Offset(w - h, h + _radius), radius: const Radius.circular(_radius))
            ..lineTo(w - h, ht + 1),
          stroke,
        );
      case CardPiece.child:
        canvas
          ..drawLine(const Offset(h, -1), Offset(h, ht + 1), stroke)
          ..drawLine(Offset(w - h, -1), Offset(w - h, ht + 1), stroke);
      case CardPiece.foot:
        canvas.drawPath(
          Path()
            ..moveTo(h, -1)
            ..lineTo(h, ht - h - _radius)
            ..arcToPoint(Offset(h + _radius, ht - h), radius: const Radius.circular(_radius), clockwise: false)
            ..lineTo(w - h - _radius, ht - h)
            ..arcToPoint(Offset(w - h, ht - h - _radius), radius: const Radius.circular(_radius), clockwise: false)
            ..lineTo(w - h, -1),
          stroke,
        );
    }
  }

  @override
  bool shouldRepaint(_PiecePainter old) => old.piece != piece || old.fill != fill || old.edge != edge || old.tint != tint;
}

/// 묶음 발의 높이. 둥근 모서리가 다 들어가야 테두리가 위 하위 줄로 올라가지 않는다.
const _footHeight = _radius + 1;

/// 묶음 발: 아래 둥근 모서리. 덩어리의 끝이다.
class JourneyFoot extends StatelessWidget {
  const JourneyFoot({super.key});

  @override
  Widget build(BuildContext context) =>
      const ExcludeSemantics(child: JourneyCard(piece: CardPiece.foot, child: SizedBox(height: _footHeight, width: double.infinity)));
}

/// 기록 한 줄의 노선 자리: 계통으로 입력한 기록은 「계통 이름 탑승」, 아니면 노선 이름이다.
String rideLineText(BuildContext context, RideSummary ride) {
  final shown = shownLineName(service: ride.serviceName, line: ride.lineLabel);
  return shown.service ? context.t.record.viaService(name: shown.name) : shown.name;
}

/// 기록 [ride]의 km 글(추정이면 `?`). 없으면 null이다.
String? rideKmText(BuildContext context, Network network, RideSummary ride) {
  final km = ride.km10;
  if (km == null) return null;
  return context.t.record.km(km: kmLabelOf(km * 100, estimated: _estimated(network, ride)));
}

bool _estimated(Network network, RideSummary ride) =>
    ride.km10 != null &&
    rideKmEstimated(
      network,
      fromLine: ride.lineId,
      from: ride.fromNode,
      toLine: ride.toLineId,
      to: ride.toNode,
      date: ride.date == null ? null : DateSpan.parse(ride.date!),
    );

/// 묶음 줄의 날짜 글: 모두 같으면 그 날, 다르면 범위, 모르는 하위가 섞이면 「· 일부 모름」, 모두 모르면 「날짜 모름」.
String journeyDateText(BuildContext context, RideJourney journey) {
  final t = context.t;
  final from = journey.dateFrom;
  final to = journey.dateTo;
  if (from == null || to == null) return t.record.dateUnknown;
  final day = from == to ? dateText(t, from) : t.journey.span(a: dateText(t, from), b: dateText(t, to));
  return journey.dateMixed ? '$day · ${t.record.journeyDateSome}' : day;
}

/// 일반 줄과 묶음 머리가 함께 쓰는 줄의 뼈대: 왼쪽 표시 칸(펼침 화살표 자리, 고르는 동안 체크 상자), 역 줄과 그 아래 [detail],
/// 끝 단추(48dp, 휴지통이 맨 끝). 누름 물결은 카드 모서리를 따른다.
class _UnitRow extends StatelessWidget {
  const _UnitRow({
    required this.piece,
    required this.label,
    required this.from,
    required this.to,
    required this.detail,
    required this.onTap,
    required this.onLongPress,
    required this.actions,
    this.hint,
    this.expanded,
    this.lead,
    this.pick,
  });

  final CardPiece piece;
  final String label;
  final String? hint;
  final bool? expanded;

  /// 표시 칸(폭 20dp)에 둘 것. 일반 줄은 비운다.
  final Widget? lead;

  /// 고르는 동안의 체크 상자. 아니면 null이다.
  final Widget? pick;
  final ({String name, bool filled, Color? color}) from;
  final ({String name, bool filled, Color? color}) to;

  /// 역 줄 아래의 글(노선·거리·날짜).
  final Widget detail;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return JourneyCard(
      piece: piece,
      child: Semantics(
        container: true,
        button: true,
        expanded: expanded,
        label: label,
        hint: hint,
        child: InkWell(
          borderRadius: piece == CardPiece.head
              ? const BorderRadius.vertical(top: Radius.circular(_radius))
              : BorderRadius.circular(_radius),
          onTap: onTap,
          onLongPress: onLongPress,
          child: Padding(
            padding: EdgeInsets.fromLTRB(_pickInset, 12, actions.isEmpty ? 16 : 0, 12),
            child: Row(
              children: [
                pick ?? SizedBox(width: 20, child: lead),
                const SizedBox(width: _pickGap),
                Expanded(
                  child: ExcludeSemantics(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 2,
                      children: [
                        _EndsLine(from: from, to: to, style: Theme.of(context).textTheme.titleMedium),
                        detail,
                      ],
                    ),
                  ),
                ),
                ...actions,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 역 줄 `● 출발 → ● 도착`. 한 줄에 다 들어가지 않으면 도착역을 다음 줄로 내린다. 역 이름은 줄이지 않는다.
class _EndsLine extends StatelessWidget {
  const _EndsLine({required this.from, required this.to, required this.style});

  final ({String name, bool filled, Color? color}) from;
  final ({String name, bool filled, Color? color}) to;
  final TextStyle? style;

  static const _gap = 4.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        List<InlineSpan> end(({String name, bool filled, Color? color}) at) => [
              WidgetSpan(alignment: PlaceholderAlignment.middle, child: EndDot(filled: at.filled, color: at.color)),
              const WidgetSpan(child: SizedBox(width: _gap)),
              TextSpan(text: at.name),
            ];
        final need = textWidth(context, '${from.name} → ${to.name}', style).ceilToDouble() + 1 + 2 * (EndDot.size + _gap);
        final one = need <= box.maxWidth;
        return Text.rich(
          TextSpan(children: [...end(from), TextSpan(text: one ? ' → ' : ' → \n'), ...end(to)]),
          style: style,
          maxLines: one ? 1 : null,
          softWrap: !one,
        );
      });
}

/// 기록 한 건의 둘째 줄 `노선 · 거리 · 날짜 · …`. 다 들어가면 한 줄이고, 아니면 묶음 머리처럼 노선 이름 줄과 거리·날짜 줄로 나눈다.
/// 나눈 뒤에도 넘치면 노선 이름만 줄이고, 거리·날짜와 그 뒤 항목은 줄이지 않고 항목 사이에서 다음 줄로 넘긴다.
class _RideMeta extends StatelessWidget {
  const _RideMeta({required this.line, required this.rest, this.planned, this.otherDay});

  final String line;
  final List<String> rest;
  final String? planned;

  /// 하위의 날짜가 묶음 날짜와 다르면 그 날짜. 맨 뒤에 다른 색으로 적는다.
  final String? otherDay;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final tokens = context.tokens;
        final style = Theme.of(context).textTheme.bodySmall?.copyWith(fontFeatures: tabularFigures);
        final plannedStyle = TextStyle(color: tokens.linePlanned, fontWeight: FontWeight.w700);
        final lead = planned == null ? null : '$planned · ';
        final room = box.maxWidth;
        double widthOf(String text, [TextStyle? own]) => textWidth(context, text, style?.merge(own)).ceilToDouble() + 1;
        Widget first(String text, {String? day}) => Text.rich(
              TextSpan(children: [
                if (lead != null) TextSpan(text: lead, style: plannedStyle),
                TextSpan(text: text),
                if (day != null) TextSpan(text: ' · $day', style: TextStyle(color: tokens.noticeSuspended.title)),
              ]),
              style: style,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
            );
        final all = [line, ...rest].join(' · ');
        final leadW = lead == null ? 0.0 : widthOf(lead, plannedStyle);
        if (leadW + widthOf([all, ?otherDay].join(' · ')) <= room) return first(all, day: otherDay);
        final items = [...rest, ?otherDay];
        if (items.isEmpty) return first(line);
        // 넘치면 항목 사이에서만 끊는다(「Dec 15, 2026」 가운데가 아니라). 한 항목이 폭보다 길 때만 그 안에서 끊긴다
        final whole = widthOf(items.join(' · ')) <= room;
        String part(int i) {
          final item = i + 1 < items.length ? '${items[i]} ·' : items[i];
          return whole || widthOf(item) > room ? item : item.replaceAll(' ', '\u00A0');
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            first(line),
            Text.rich(
              TextSpan(children: [
                for (final (i, _) in items.indexed)
                  TextSpan(
                    text: i == 0 ? part(i) : ' ${part(i)}',
                    style: otherDay != null && i == items.length - 1 ? TextStyle(color: tokens.noticeSuspended.title) : null,
                  ),
              ]),
              style: style,
            ),
          ],
        );
      });
}

Widget _action(BuildContext context, IconData icon, String tooltip, VoidCallback onPressed) => IconButton(
      tooltip: tooltip,
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      icon: Icon(icon, color: context.tokens.textMuted),
      onPressed: onPressed,
    );

/// 끝 역 점의 갈래 색(JR 초록·JR 외 파랑, 예정이면 점선 색, 노선을 모르면 기본).
Color? _toneColor(BuildContext context, Network network, String? lineId, DateSpan? day, {required bool planned}) {
  final tokens = context.tokens;
  return switch (lineEndTone(network, lineId, date: day)) {
    RailTone.jr => planned ? tokens.linePlannedJr : tokens.lineRiddenJr,
    RailTone.other => planned ? tokens.linePlanned : tokens.lineRiddenOther,
    null => planned ? tokens.linePlanned : null,
  };
}

/// 묶음이 아닌 일반 기록의 상자. 접힌 묶음 줄과 폭·여백·모서리·테두리·글 열이 같고, 바탕을 채우지 않아 화면 바탕이 그대로 보인다.
/// 겹친 카드 끝·펼침 화살표·연필은 없다. 둘째 줄은 `노선 · 거리 · 날짜 · 출처 · 환승 · 역할 · 상태`이고
/// 넘칠 때만 나눈다([_RideMeta]).
class RideCard extends ConsumerWidget {
  const RideCard({
    super.key,
    required this.ride,
    required this.onTap,
    this.onLongPress,
    this.onDelete,
    this.stationRole,
    this.picked,
    this.onPick,
  });

  final RideSummary ride;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onDelete;

  /// 역 기준 목록(`/rides?station=`)에서 그 역의 역할(승하차·통과).
  final NodeRole? stationRole;

  /// 고르는 중이면 체크 상자 값. 고르지 않으면 null이다. 고르는 동안에는 휴지통을 숨긴다.
  final bool? picked;
  final VoidCallback? onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.record;
    final network = ref.watch(networkProvider);
    final raw = ride.shownDate;
    final day = raw == null ? null : DateSpan.parse(raw);
    final planned = plannedLabel(context, ride.dateInput, ref.watch(todayProvider));
    final source = ride.importSource;
    final line = rideLineText(context, ride);
    final rest = [
      ?rideKmText(context, network, ride),
      if (raw == null) t.dateUnknown else dateText(context.t, raw),
      if (source != null) source.startsWith('noritsubushi') ? t.sourceNoritsubushi : t.sourceImported,
      if (ride.transferCount > 0) t.transfers(n: ride.transferCount),
      ?switch (stationRole) {
        NodeRole.alighted => t.roleAlighted,
        NodeRole.passed => t.rolePassed,
        null => null,
      },
      ?_badge(context, ride.status),
    ];
    Color? tone(String? lineId) => _toneColor(context, network, lineId, day, planned: planned != null);
    return _UnitRow(
      piece: CardPiece.outline,
      label: [
        ?planned,
        ride.fromShownAlighted ? t.boarded(name: ride.fromLabel) : t.passedAt(name: ride.fromLabel),
        ride.toShownAlighted ? t.gotOff(name: ride.toLabel) : t.passedAt(name: ride.toLabel),
        [line, ...rest].join(' · '),
      ].join(', '),
      pick: picked == null ? null : Checkbox(value: picked, onChanged: (_) => onPick?.call()),
      from: (name: ride.fromLabel, filled: planned == null && ride.fromShownAlighted, color: tone(ride.lineId)),
      to: (name: ride.toLabel, filled: planned == null && ride.toShownAlighted, color: tone(ride.toLineId ?? ride.lineId)),
      detail: _RideMeta(line: line, rest: rest, planned: planned),
      onTap: picked == null ? onTap : onPick,
      onLongPress: onLongPress,
      actions: [
        if (picked == null)
          if (onDelete case final delete?)
            _action(context, Icons.delete_outline, t.deleteRide(from: ride.fromLabel, to: ride.toLabel), delete),
      ],
    );
  }
}

/// 묶음 줄(머리). 첫 줄은 일반 줄과 같은 `● 출발 → ● 도착`이고, 그 아래는 노선 열과 늘 보이는 고정부(거리·날짜·상태)다.
/// 줄 전체가 펼침/접힘 단추이고, 끝에 연필(전체 수정)과 휴지통이 있다. 고르는 동안에는 둘 다 숨긴다.
class JourneyHead extends ConsumerWidget {
  const JourneyHead({
    super.key,
    required this.unit,
    required this.open,
    required this.onTap,
    this.onLongPress,
    this.onEdit,
    this.onDelete,
    this.picking = false,
    this.picked,
    this.onPick,
  });

  final JourneyUnit unit;
  final bool open;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  /// 고르는 중이다. 머리 누름은 고르기이고 연필·휴지통을 숨긴다.
  final bool picking;

  /// 체크 상자 값: 보이는 하위가 모두 골라짐 true, 일부 null, 없음 false.
  final bool? picked;
  final VoidCallback? onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.record;
    final tokens = context.tokens;
    final network = ref.watch(networkProvider);
    final journey = unit.journey;
    final first = journey.first;
    final last = journey.last;
    final planned = plannedLabel(context, journey.dateInput, ref.watch(todayProvider));
    final day = journey.dateFrom == null ? null : DateSpan.parse(journey.dateFrom!);
    Color? tone(String? lineId) => _toneColor(context, network, lineId, day, planned: planned != null);
    final km10 = journey.km10;
    final estimated = journey.kmPartial || journey.members.any((ride) => _estimated(network, ride));
    final status = _badge(context, journey.status) ?? (journey.shape.needsReview ? t.journeyCheck : null);
    final fixed = [
      if (km10 != null) t.km(km: kmLabelOf(km10 * 100, estimated: estimated)),
      journeyDateText(context, journey),
      ?status,
      if (unit.partial) t.journeyMatched(k: unit.matched.length, n: journey.members.length),
    ].join(' · ');
    final lines = journey.lines;
    final lineWords = switch (lines.length) {
      1 => lines.single,
      2 => '${lines.first} · ${lines.last}',
      _ => '${lines.first} · ${t.journeyVia(n: lines.length - 2)} · ${lines.last}',
    };
    return _UnitRow(
      piece: open ? CardPiece.head : CardPiece.whole,
      label: [
        t.connectedRides(n: journey.members.length),
        ?planned,
        first.fromShownAlighted ? t.boarded(name: first.fromLabel) : t.passedAt(name: first.fromLabel),
        last.toShownAlighted ? t.gotOff(name: last.toLabel) : t.passedAt(name: last.toLabel),
        lineWords,
        fixed,
      ].join(', '),
      hint: open ? t.collapse : t.expand,
      expanded: open,
      lead: ExcludeSemantics(
        child: AnimatedRotation(
          turns: open ? .5 : 0,
          duration: const Duration(milliseconds: 200),
          child: Icon(Icons.expand_more, size: 18, color: tokens.textMuted),
        ),
      ),
      pick: picking ? Checkbox(tristate: true, value: picked, onChanged: (_) => onPick?.call()) : null,
      from: (name: first.fromLabel, filled: planned == null && first.fromShownAlighted, color: tone(first.lineId)),
      to: (name: last.toLabel, filled: planned == null && last.toShownAlighted, color: tone(last.toLineId ?? last.lineId)),
      detail: JourneyLinesLine(
        lines: lines,
        middle: lines.length > 2 ? t.journeyVia(n: lines.length - 2) : null,
        fixed: fixed,
        planned: planned,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(fontFeatures: tabularFigures),
        plannedColor: tokens.linePlanned,
        fixedColor: status == null ? null : tokens.noticeSuspended.title,
      ),
      onTap: picking ? onPick : onTap,
      onLongPress: onLongPress,
      actions: [
        if (!picking && onEdit != null)
          _action(context, Icons.edit_outlined, t.journeyEdit(from: first.fromLabel, to: last.toLabel), onEdit!),
        if (!picking && onDelete != null)
          _action(context, Icons.delete_outline, t.journeyDelete(from: first.fromLabel, to: last.toLabel), onDelete!),
      ],
    );
  }
}

String? _badge(BuildContext context, ResolveStatus status) {
  final t = context.t.record.status;
  return switch (status) {
    ResolveStatus.ok => null,
    ResolveStatus.partial => t.partial,
    ResolveStatus.needsInput => t.needsInput,
    ResolveStatus.unknownRef => t.unknownRef,
    ResolveStatus.invalid => t.invalid,
    ResolveStatus.error => t.error,
  };
}

/// 묶음 줄의 둘째 줄 (v1.1.0-journey-list-design.md §2.1). 노선 열(`A · n개 노선 경유 · Z`)과 고정부(거리·날짜·상태)가 하나도 줄지 않고 다 들어갈 때만 한 줄이고,
/// 아니면 두 줄(노선 열 / 고정부)이다. 두 줄에서도 노선 열이 넘칠 때만 양쪽 노선 이름을 말줄임하고 가운데 글은 지킨다. 고정부는 줄이지 않고 넘치면 줄을 바꾼다.
class JourneyLinesLine extends StatelessWidget {
  const JourneyLinesLine({
    super.key,
    required this.lines,
    required this.middle,
    required this.fixed,
    this.planned,
    this.style,
    this.plannedColor,
    this.fixedColor,
  });

  final List<String> lines;

  /// 셋 이상이면 「n개 노선 경유」. 아니면 null이다.
  final String? middle;
  final String fixed;
  final String? planned;
  final TextStyle? style;
  final Color? plannedColor;

  /// 고정부 색(확인 필요). 없으면 본문 색.
  final Color? fixedColor;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final base = style ?? DefaultTextStyle.of(context).style;
        final plannedStyle = base.copyWith(color: plannedColor, fontWeight: FontWeight.w700);
        final fixedStyle = base.copyWith(color: fixedColor);
        double widthOf(String text, TextStyle style) => textWidth(context, text, style).ceilToDouble() + 1;

        final lead = planned == null ? null : '$planned · ';
        final a = lines.first;
        final z = lines.length > 1 ? lines.last : null;
        final mid = switch (lines.length) {
          1 => null,
          2 => ' · ',
          _ => ' · $middle · ',
        };
        final tail = ' · $fixed';
        final leadW = lead == null ? 0.0 : widthOf(lead, plannedStyle);
        final midW = mid == null ? 0.0 : widthOf(mid, base);
        final aW = widthOf(a, base);
        final zW = z == null ? 0.0 : widthOf(z, base);
        final tailW = widthOf(tail, fixedStyle);
        // 노선 열에 [room]을 줄 때의 줄. 양쪽 이름만 줄이고(남는 폭은 짧은 쪽이 다 쓰고 나머지를 긴 쪽에), 가운데 글은 지킨다
        Widget names(double room) {
          final left = (room - leadW - midW).clamp(0.0, double.infinity);
          var aRoom = aW;
          var zRoom = zW;
          if (aW + zW > left) {
            final half = left / 2;
            if (z == null) {
              aRoom = left;
            } else if (aW <= half) {
              zRoom = left - aW;
            } else if (zW <= half) {
              aRoom = left - zW;
            } else {
              aRoom = half;
              zRoom = half;
            }
          }
          // 말줄임한 글의 실제 폭만 차지한다(… 뒤에 빈틈이 남지 않게)
          Widget name(String text, double width) => ConstrainedBox(
                constraints: BoxConstraints(maxWidth: width.floorToDouble().clamp(0.0, double.infinity)),
                child: Text(text,
                    style: base, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis, textWidthBasis: TextWidthBasis.longestLine),
              );
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (lead != null) Text(lead, style: plannedStyle, maxLines: 1, softWrap: false),
              name(a, aRoom),
              if (mid != null)
                Flexible(child: Text(mid, style: base, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis)),
              if (z != null) name(z, zRoom),
            ],
          );
        }

        if (leadW + aW + midW + zW + tailW <= box.maxWidth) {
          return Row(children: [
            Flexible(child: names(box.maxWidth - tailW)),
            Text(tail, style: fixedStyle, maxLines: 1, softWrap: false),
          ]);
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            names(box.maxWidth),
            Text(fixed, style: fixedStyle),
          ],
        );
      });
}

/// 펼친 묶음의 하위 줄 (§2.2). 왼쪽 40dp 들여쓰기에 세로 안내선과 점, 첫 줄은 `● 출발 → ● 도착`, 둘째 줄은
/// `노선 · 거리 · [환승] · [역할] · [상태]`이고 날짜는 묶음 날짜와 다를 때만 적는다. 끝은 휴지통 없이 ›(누르면 기록 수정)이다.
class JourneyChildRow extends ConsumerWidget {
  const JourneyChildRow({
    super.key,
    required this.unit,
    required this.index,
    required this.onTap,
    this.onLongPress,
    this.highlight = false,
    this.stationRole,
    this.picked,
    this.onPick,
  });

  final JourneyUnit unit;

  /// 묶음 차례의 몇 번째 하위인가.
  final int index;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool highlight;
  final NodeRole? stationRole;

  /// 고르는 중이면 체크 상자 값. 고르지 않으면 null이다.
  final bool? picked;
  final VoidCallback? onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.record;
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final network = ref.watch(networkProvider);
    final journey = unit.journey;
    final ride = journey.members[index];
    final last = index == journey.members.length - 1;
    final raw = ride.shownDate;
    final day = raw == null ? null : DateSpan.parse(raw);
    // 「예정 · D-n」은 머리가 말한다. 끝 점은 머리·일반 줄처럼 점선 색의 빈 점이다 (DESIGN §5.5)
    final planned = isPlannedInput(ride.dateInput, ref.watch(todayProvider));
    Color? tone(String? lineId) => _toneColor(context, network, lineId, day, planned: planned);
    // 날짜는 묶음 날짜와 다를 때만(옛 자료·날짜를 따로 고친 기록)
    final otherDay = !journey.sameDate && raw != journey.dateFrom ? (raw == null ? t.dateUnknown : dateText(context.t, raw)) : null;
    final line = rideLineText(context, ride);
    final rest = [
      ?rideKmText(context, network, ride),
      if (ride.transferCount > 0) t.transfers(n: ride.transferCount),
      ?switch (stationRole) {
        NodeRole.alighted => t.roleAlighted,
        NodeRole.passed => t.rolePassed,
        null => null,
      },
      ?_badge(context, ride.status),
    ];
    final from = ride.fromShownAlighted ? t.boarded(name: ride.fromLabel) : t.passedAt(name: ride.fromLabel);
    final to = ride.toShownAlighted ? t.gotOff(name: ride.toLabel) : t.passedAt(name: ride.toLabel);
    // 끊김은 하위 gapAt과 그다음 사이다
    final gapAt = journey.shape.kind == JourneyShapeKind.gap ? journey.shape.at : null;
    final gapAbove = gapAt != null && gapAt == index - 1;
    return JourneyCard(
      piece: CardPiece.child,
      highlight: highlight,
      child: Semantics(
        container: true,
        button: true,
        label: [
          if (highlight) t.searchHit,
          t.journeyPart(n: journey.members.length, i: index + 1),
          from,
          to,
          [line, ...rest].join(' · '),
          ?otherDay,
        ].join(', '),
        child: InkWell(
          onTap: picked != null ? onPick : onTap,
          onLongPress: onLongPress,
          child: CustomPaint(
            painter: _GuidePainter(
              first: index == 0,
              last: last,
              hit: highlight,
              gapAbove: gapAbove,
              gapBelow: gapAt == index,
              picking: picked != null,
              line: tokens.textMuted,
              rule: tokens.hairline,
              dot: highlight ? tokens.lineRidden : tokens.textMuted,
            ),
            child: Padding(
              padding: EdgeInsets.fromLTRB(picked != null ? 0 : _childIndent, 10, 8, 10),
              child: Row(
                children: [
                  if (picked != null)
                    Padding(
                      padding: const EdgeInsets.only(left: _pickInset, right: _pickGap),
                      child: Checkbox(value: picked, onChanged: (_) => onPick?.call()),
                    ),
                  Expanded(
                    child: ExcludeSemantics(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 2,
                        children: [
                          _EndsLine(
                            from: (name: ride.fromLabel, filled: !planned && ride.fromShownAlighted, color: tone(ride.lineId)),
                            to: (name: ride.toLabel, filled: !planned && ride.toShownAlighted, color: tone(ride.toLineId ?? ride.lineId)),
                            style: text.titleSmall,
                          ),
                          _RideMeta(line: line, rest: rest, otherDay: otherDay),
                        ],
                      ),
                    ),
                  ),
                  if (picked == null) Icon(Icons.chevron_right, size: 20, color: tokens.textMuted),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 하위 줄의 세로 안내선·점과 위 구분선. 첫 하위는 머리와 사이에 카드 안 전폭 선, 나머지는 왼쪽 40dp를 비운 선이다.
/// 안내선은 첫 하위의 점에서 시작해 마지막 하위의 점에서 끝난다(첫 점 위의 선은 출발역 앞에서도 타고 온 것으로 읽힌다, 사용자 지적
/// 2026-12-22). 끊김(§7.2 gap) 자리의 줄 사이만 점선이다. 고르는 동안에는 체크 상자가 점 자리에 서고 선은 상자 둘레를 비운다.
class _GuidePainter extends CustomPainter {
  const _GuidePainter({
    required this.first,
    required this.last,
    required this.hit,
    required this.gapAbove,
    required this.gapBelow,
    required this.picking,
    required this.line,
    required this.rule,
    required this.dot,
  });

  final bool first;
  final bool last;
  final bool hit;
  final bool gapAbove;
  final bool gapBelow;
  final bool picking;

  /// 체크 상자 가운데에서 선을 비우는 반.
  static const _pickBox = 12.0;

  final Color line;
  final Color rule;
  final Color dot;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.height / 2;
    canvas.drawLine(Offset(first ? 1.5 : _childIndent, 0), Offset(size.width - 1.5, 0), Paint()
      ..color = rule
      ..strokeWidth = 1);
    final stroke = Paint()
      ..color = line
      ..strokeWidth = 2;
    final clear = picking ? _pickBox : 0.0;
    // 줄 높이가 화소에 딱 맞지 않으면 줄 사이에 실틈이 비친다. 이어지는 끝을 1dp씩 겹쳐 긋는다
    if (gapAbove) {
      for (var y = 0.0; y < middle - clear; y += 6) {
        canvas.drawLine(Offset(_guideX, y), Offset(_guideX, (y + 3).clamp(0, middle - clear)), stroke);
      }
    } else if (!first) {
      canvas.drawLine(const Offset(_guideX, -1), Offset(_guideX, middle - clear), stroke);
    }
    if (!last) canvas.drawLine(Offset(_guideX, middle + clear), Offset(_guideX, size.height + (gapBelow ? 0 : 1)), stroke);
    if (!picking) canvas.drawCircle(Offset(_guideX, middle), hit ? 3.5 : 2.5, Paint()..color = dot);
  }

  @override
  bool shouldRepaint(_GuidePainter old) =>
      old.first != first ||
      old.last != last ||
      old.hit != hit ||
      old.gapAbove != gapAbove ||
      old.gapBelow != gapBelow ||
      old.picking != picking ||
      old.line != line ||
      old.rule != rule ||
      old.dot != dot;
}
