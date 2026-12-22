import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/date_text.dart';
import '../../../app/session_providers.dart';
import '../../../app/theme/app_theme.dart';
import '../../../i18n/strings.g.dart';
import '../controller/record_list_controller.dart' show RideSummary;
import '../controller/ride_filter.dart';
import 'ride_tile.dart';
import 'session_date.dart' show plannedLabel;

// 탑승 기록 목록의 이어 탄 기록 묶음 줄 (docs/research/v1.1.0-journey-list-design.md §2).
//
// 목록은 평평한 항목 열이다: 일반 줄 / 묶음 머리 / 하위 × k / 묶음 발. 접히면 머리 하나(아래로 겹친 카드 끝)만이고, 펼치면 머리·하위·발이
// 조각 장식으로 이어져 한 카드로 보인다. 발(아래 둥근 모서리)이 덩어리의 끝이다. 목록이 보이는 항목만 만든다.

/// 카드 바깥 좌우 여백.
const journeyCardInset = 8.0;

/// 카드 모서리 반지름.
const _radius = 12.0;

/// 하위 줄 들여쓰기와 안내선 자리(카드 안쪽 왼쪽에서).
const _childIndent = 40.0;
const _guideX = 28.0;

/// 접힌 카드 아래 겹친 카드 끝의 높이.
const journeyStackEdge = 4.0;

/// 덩어리 사이 간격.
const journeyGap = 8.0;

/// 카드 조각의 자리.
enum CardPiece { whole, head, child, foot }

/// 카드 조각 장식. 머리 = 위·양옆 테두리와 위 모서리, 하위 = 양옆, 발 = 아래·양옆과 아래 모서리, 통째 = 둥근 사각형과 겹친 끝.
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
          tint: highlight ? tokens.lineRidden.withValues(alpha: .12) : null,
          edge: tokens.textMuted.withValues(alpha: .45),
        ),
        child: child,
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
    final topR = piece == CardPiece.whole || piece == CardPiece.head ? _radius : 0.0;
    final bottomR = piece == CardPiece.whole || piece == CardPiece.foot ? _radius : 0.0;
    final rect = RRect.fromLTRBAndCorners(
      h,
      piece == CardPiece.whole || piece == CardPiece.head ? h : -1,
      w - h,
      piece == CardPiece.whole || piece == CardPiece.foot ? ht - h : ht + 1,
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
    canvas.drawRRect(rect, Paint()..color = fill);
    if (tint case final tint?) canvas.drawRRect(rect.deflate(h), Paint()..color = tint);
    switch (piece) {
      case CardPiece.whole:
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

/// 묶음 발: 높이 8dp의 아래 둥근 모서리. 덩어리의 끝이다.
class JourneyFoot extends StatelessWidget {
  const JourneyFoot({super.key});

  @override
  Widget build(BuildContext context) =>
      const ExcludeSemantics(child: JourneyCard(piece: CardPiece.foot, child: SizedBox(height: 8, width: double.infinity)));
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

/// 묶음 줄(머리). 첫 줄은 일반 줄과 같은 `● 출발 → ● 도착`이고, 둘째 줄은 노선 열과 늘 보이는 고정부(거리·날짜·상태)다.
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
    final text = Theme.of(context).textTheme;
    final network = ref.watch(networkProvider);
    final journey = unit.journey;
    final first = journey.first;
    final last = journey.last;
    final planned = plannedLabel(context, journey.dateInput, ref.watch(todayProvider));
    final day = journey.dateFrom == null ? null : DateSpan.parse(journey.dateFrom!);
    Color? toneColor(String? lineId) => switch (lineEndTone(network, lineId, date: day)) {
          RailTone.jr => planned != null ? tokens.linePlannedJr : tokens.lineRiddenJr,
          RailTone.other => planned != null ? tokens.linePlanned : tokens.lineRiddenOther,
          null => planned != null ? tokens.linePlanned : null,
        };
    final km10 = journey.km10;
    final estimated = journey.kmPartial || journey.members.any((ride) => _estimated(network, ride));
    final status = _badge(context, journey.status) ?? (journey.shape.isOk ? null : t.journeyCheck);
    final fixed = [
      if (km10 != null) t.km(km: kmLabelOf(km10 * 100, estimated: estimated)),
      journeyDateText(context, journey),
      ?status,
      if (unit.partial) t.journeyMatched(k: unit.matched.length, n: journey.members.length),
    ].join(' · ');
    final lines = journey.lines;
    final from = first.fromShownAlighted ? t.boarded(name: first.fromLabel) : t.passedAt(name: first.fromLabel);
    final to = last.toShownAlighted ? t.gotOff(name: last.toLabel) : t.passedAt(name: last.toLabel);
    final lineWords = switch (lines.length) {
      1 => lines.single,
      2 => '${lines.first} · ${lines.last}',
      _ => '${lines.first} · ${t.journeyVia(n: lines.length - 2)} · ${lines.last}',
    };
    final small = text.bodySmall?.copyWith(fontFeatures: tabularFigures);
    final checkColor = status == null ? null : tokens.noticeSuspended.title;
    final label = [
      t.connectedRides(n: journey.members.length),
      ?planned,
      from,
      to,
      lineWords,
      fixed,
    ].join(', ');
    return JourneyCard(
      piece: open ? CardPiece.head : CardPiece.whole,
      child: Semantics(
        container: true,
        button: true,
        expanded: open,
        label: label,
        hint: open ? t.collapse : t.expand,
        child: InkWell(
          borderRadius: open
              ? const BorderRadius.vertical(top: Radius.circular(_radius))
              : BorderRadius.circular(_radius),
          onTap: picking ? onPick : onTap,
          onLongPress: onLongPress,
          child: Padding(
            padding: EdgeInsets.fromLTRB(4, 12, onEdit == null && onDelete == null ? 16 : 0, 12),
            child: Row(
              children: [
                if (picking)
                  Checkbox(tristate: true, value: picked, onChanged: (_) => onPick?.call())
                else
                  ExcludeSemantics(
                    child: SizedBox(
                      width: 20,
                      child: AnimatedRotation(
                        turns: open ? .5 : 0,
                        duration: const Duration(milliseconds: 200),
                        child: Icon(Icons.expand_more, size: 18, color: tokens.textMuted),
                      ),
                    ),
                  ),
                const SizedBox(width: 4),
                Expanded(
                  child: ExcludeSemantics(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 2,
                      children: [
                        Text.rich(
                          TextSpan(children: [
                            WidgetSpan(
                              alignment: PlaceholderAlignment.middle,
                              child: EndDot(filled: planned == null && first.fromShownAlighted, color: toneColor(first.lineId)),
                            ),
                            const WidgetSpan(child: SizedBox(width: 4)),
                            TextSpan(text: first.fromLabel),
                            const TextSpan(text: ' → '),
                            WidgetSpan(
                              alignment: PlaceholderAlignment.middle,
                              child: EndDot(
                                filled: planned == null && last.toShownAlighted,
                                color: toneColor(last.toLineId ?? last.lineId),
                              ),
                            ),
                            const WidgetSpan(child: SizedBox(width: 4)),
                            TextSpan(text: last.toLabel),
                          ]),
                          style: text.titleMedium,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                        ),
                        JourneyLinesLine(
                          lines: lines,
                          middle: lines.length > 2 ? t.journeyVia(n: lines.length - 2) : null,
                          fixed: fixed,
                          planned: planned,
                          style: small,
                          plannedColor: tokens.linePlanned,
                          fixedColor: checkColor,
                        ),
                      ],
                    ),
                  ),
                ),
                if (!picking && onEdit != null)
                  IconButton(
                    tooltip: t.journeyEdit(from: first.fromLabel, to: last.toLabel),
                    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                    icon: Icon(Icons.edit_outlined, color: tokens.textMuted),
                    onPressed: onEdit,
                  ),
                if (!picking && onDelete != null)
                  IconButton(
                    tooltip: t.journeyDelete(from: first.fromLabel, to: last.toLabel),
                    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                    icon: Icon(Icons.delete_outline, color: tokens.textMuted),
                    onPressed: onDelete,
                  ),
              ],
            ),
          ),
        ),
      ),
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

/// 묶음 줄의 둘째 줄 (v1.1.0-journey-list-design.md §2.1). 노선 열(`A · n개 노선 경유 · Z`)만 줄이고 고정부(거리·날짜·상태)는 줄이지 않는다.
/// 폭이 모자라면 양쪽 노선 이름만 말줄임하고 가운데 글은 지킨다. 고정부만으로도 넘치는 아주 좁은 폭에서만 두 줄(노선 열 / 고정부)이다.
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

  /// 노선 이름 하나가 줄어도 남기는 최소 폭(두어 글자와 말줄임).
  static const _minName = 28.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final scaler = MediaQuery.textScalerOf(context);
        final base = style ?? DefaultTextStyle.of(context).style;
        final plannedStyle = base.copyWith(color: plannedColor, fontWeight: FontWeight.w700);
        final fixedStyle = base.copyWith(color: fixedColor);
        double widthOf(String text, TextStyle style) {
          final painter = TextPainter(
            text: TextSpan(text: text, style: style),
            textDirection: Directionality.of(context),
            textScaler: scaler,
            maxLines: 1,
          )..layout();
          final w = painter.width;
          painter.dispose();
          return w.ceilToDouble() + 1;
        }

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
        double least(double w) => w < _minName ? w : _minName;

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
          Widget name(String text, double width) => SizedBox(
                width: width.floorToDouble().clamp(0.0, double.infinity),
                child: Text(text, style: base, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis),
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

        final oneLine = leadW + midW + least(aW) + least(zW) + tailW <= box.maxWidth;
        if (oneLine) {
          return Row(children: [
            Flexible(child: names(box.maxWidth - tailW)),
            Text(tail, style: fixedStyle, maxLines: 1, softWrap: false),
          ]);
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            names(box.maxWidth),
            Text(fixed, style: fixedStyle, maxLines: 2),
          ],
        );
      });
}

/// 펼친 묶음의 하위 줄 (§2.2). 왼쪽 40dp 들여쓰기에 세로 안내선과 점, 첫 줄은 `● 출발 → ● 도착`, 둘째 줄은
/// `노선 · 거리 · [갈아탐] · [역할] · [상태]`이고 날짜는 묶음 날짜와 다를 때만 적는다. 끝은 휴지통 없이 ›(누르면 기록 수정)이다.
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
    Color? toneColor(String? lineId) => switch (lineEndTone(network, lineId, date: day)) {
          RailTone.jr => tokens.lineRiddenJr,
          RailTone.other => tokens.lineRiddenOther,
          null => null,
        };
    // 날짜는 묶음 날짜와 다를 때만(옛 자료·날짜를 따로 고친 기록)
    final otherDay = !journey.sameDate && raw != journey.dateFrom ? (raw == null ? t.dateUnknown : dateText(context.t, raw)) : null;
    final meta = [
      switch (ride.serviceName) {
        final name? => t.viaService(name: name),
        null => ride.lineLabel,
      },
      ?rideKmText(context, network, ride),
      if (ride.transferCount > 0) t.transfers(n: ride.transferCount),
      ?switch (stationRole) {
        NodeRole.alighted => t.roleAlighted,
        NodeRole.passed => t.rolePassed,
        null => null,
      },
      ?_badge(context, ride.status),
    ].join(' · ');
    final from = ride.fromShownAlighted ? t.boarded(name: ride.fromLabel) : t.passedAt(name: ride.fromLabel);
    final to = ride.toShownAlighted ? t.gotOff(name: ride.toLabel) : t.passedAt(name: ride.toLabel);
    final gapAbove = journey.shape.kind == JourneyShapeKind.gap && journey.shape.at == index - 1;
    final small = text.bodySmall?.copyWith(fontFeatures: tabularFigures);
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
          meta,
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
              line: tokens.textMuted,
              rule: tokens.hairline,
              dot: highlight ? tokens.lineRidden : tokens.textMuted,
            ),
            child: Padding(
              padding: EdgeInsets.fromLTRB(picked != null ? 0 : _childIndent, 10, 8, 10),
              child: Row(
                children: [
                  if (picked != null)
                    SizedBox(
                      width: _childIndent + 8,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: Checkbox(value: picked, onChanged: (_) => onPick?.call()),
                      ),
                    ),
                  Expanded(
                    child: ExcludeSemantics(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 2,
                        children: [
                          Text.rich(
                            TextSpan(children: [
                              WidgetSpan(
                                alignment: PlaceholderAlignment.middle,
                                child: EndDot(filled: ride.fromShownAlighted, color: toneColor(ride.lineId)),
                              ),
                              const WidgetSpan(child: SizedBox(width: 4)),
                              TextSpan(text: ride.fromLabel),
                              const TextSpan(text: ' → '),
                              WidgetSpan(
                                alignment: PlaceholderAlignment.middle,
                                child: EndDot(filled: ride.toShownAlighted, color: toneColor(ride.toLineId ?? ride.lineId)),
                              ),
                              const WidgetSpan(child: SizedBox(width: 4)),
                              TextSpan(text: ride.toLabel),
                            ]),
                            style: text.titleSmall,
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text.rich(
                            TextSpan(children: [
                              TextSpan(text: meta),
                              if (otherDay != null)
                                TextSpan(text: ' · $otherDay', style: TextStyle(color: tokens.noticeSuspended.title)),
                            ]),
                            style: small,
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                          ),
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
/// 안내선은 머리 아래에서 시작해 마지막 하위의 점에서 끝나고, 끊김(§7.2 gap) 자리 위쪽 절반만 점선이다.
class _GuidePainter extends CustomPainter {
  const _GuidePainter({
    required this.first,
    required this.last,
    required this.hit,
    required this.gapAbove,
    required this.line,
    required this.rule,
    required this.dot,
  });

  final bool first;
  final bool last;
  final bool hit;
  final bool gapAbove;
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
    if (gapAbove) {
      for (var y = 0.0; y < middle; y += 6) {
        canvas.drawLine(Offset(_guideX, y), Offset(_guideX, (y + 3).clamp(0, middle)), stroke);
      }
    } else {
      canvas.drawLine(const Offset(_guideX, 0), Offset(_guideX, middle), stroke);
    }
    if (!last) canvas.drawLine(Offset(_guideX, middle), Offset(_guideX, size.height), stroke);
    canvas.drawCircle(Offset(_guideX, middle), hit ? 3.5 : 2.5, Paint()..color = dot);
  }

  @override
  bool shouldRepaint(_GuidePainter old) =>
      old.first != first ||
      old.last != last ||
      old.hit != hit ||
      old.gapAbove != gapAbove ||
      old.line != line ||
      old.rule != rule ||
      old.dot != dot;
}
