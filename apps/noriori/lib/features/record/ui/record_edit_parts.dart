import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/session_providers.dart';
import '../../../app/shown_name.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/tap_semantics.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../i18n/strings.g.dart';
import '../controller/edit_route_rules.dart';
import '../controller/journey_controller.dart' show draftLegLabelsProvider;
import '../controller/journey_display.dart' show routeMarksProvider, sameNamedProvider, serviceNamesProvider;
import '../controller/record_list_controller.dart';
import 'line_mark.dart';
import 'ride_tile.dart' show EndDot;
import 'session_date.dart' show PlannedPill, plannedLabel;

// 기록 수정(RecordEditScreen) 위쪽의 조각들: 이어 탄 기록의 머리 줄, 구간 카드, 겹치는 구간의 표시용 운행 계통 줄. 값은 폼이 넘긴다.

/// 한 노선 기록의 구간을 표시용 운행 계통 판정에 넘길 경로로 바꾼다(거리는 쓰지 않음).
Journey shownJourney(List<RideLeg> legs, String? date) {
  final day = date == null ? null : DateSpan.parse(date);
  return Journey(
    [
      for (final leg in legs)
        JourneyLeg(
          lineId: leg.lineId.value,
          routeId: leg.routeId.value,
          from: leg.fromNode.value,
          to: leg.toNode.value,
          meters: 0,
          direction: leg.direction,
        ),
    ],
    day: day,
    dated: day != null,
  );
}

/// 겹치는 구간의 표시용 운행 계통 줄 (DESIGN §6.1). 고를 계통이 있는 구간마다 한 줄이고, 고른 계통이 있으면 기호·이름과
/// 「기록 노선 …」, 없으면 「운행 계통 고르기 · 계통 n ›」이다. 고를 계통이 없으면 아무것도 그리지 않는다.
class EditShownServiceRows extends ConsumerWidget {
  const EditShownServiceRows({super.key, required this.legs, required this.date, required this.onTap});

  final List<RideLeg> legs;
  final String? date;
  final ValueChanged<int>? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final marks = ref.watch(routeMarksProvider).value;
    final sameNamed = ref.watch(sameNamedProvider).value;
    if (marks == null || sameNamed == null || legs.isEmpty) return const SizedBox.shrink();
    final network = ref.watch(networkProvider);
    final names = ref.watch(serviceNamesProvider).value ?? const <String, String>{};
    final labels = ref.watch(draftLegLabelsProvider((date, draftLegsKey(legs)))).value;
    final journey = shownJourney(legs, date);
    final List<LegMark> shown;
    try {
      shown = legMarks(network, journey, const [],
          picks: [for (final leg in legs) leg.shownServiceId], day: journey.day, marks: marks, sameNamed: sameNamed);
    } on Object {
      return const SizedBox.shrink();
    }
    final t = context.t.journey;
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final accent = Theme.of(context).colorScheme.primary;
    final rows = [for (final (i, mark) in shown.indexed) if (mark.options.isNotEmpty) i];
    if (rows.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final i in rows)
          () {
            final mark = shown[i];
            final picked = mark.source == LegMarkSource.picked ? mark.serviceId : null;
            return ListTile(
              key: ValueKey('edit-shown-service-$i'),
              contentPadding: EdgeInsets.zero,
              enabled: onTap != null,
              onTap: onTap == null ? null : () => onTap!(i),
              // 색 칩은 기호보다 좁다. 기호 칸의 최소 폭을 두면 칩일 때만 글과 멀어진다
              minLeadingWidth: 0,
              horizontalTitleGap: LineMark.gapBeside(context, mark.emblem, 12),
              leading: LineMark(code: mark.code, shape: mark.shape, emblem: mark.emblem, color: mark.color),
              title: Text(picked == null ? '${t.pickService} · ${t.servicesCount(n: mark.options.length)}' : nameIn(names, picked),
                  style: picked == null ? text.bodyMedium?.copyWith(color: accent) : null),
              subtitle: Text(
                [
                  if (rows.length > 1 || legs.length > 1) t.span(a: legNameOf(labels, legs, legs[i]).from, b: legNameOf(labels, legs, legs[i]).to),
                  if (picked != null) t.recordedAs(line: legNameOf(labels, legs, legs[i]).line) else t.serviceNote,
                ].join(' · '),
                style: text.bodySmall?.copyWith(color: tokens.textMuted),
              ),
              trailing: Icon(Icons.chevron_right, color: tokens.textMuted),
            );
          }(),
      ],
    );
  }
}

/// 기록 수정 맨 위의 구간 카드. 기록 목록 한 줄(RideTile)과 같은 꼴이다: `● 탄 역 → ● 내린 역`, 둘째 줄은 노선·거리.
/// 누르면 역 선택기로 구간을 다시 고른다. 고칠 수 없는 기록은 누를 수 없고 그 까닭을 작게 적는다.
class EditRouteCard extends ConsumerWidget {
  const EditRouteCard({
    super.key,
    required this.draft,
    required this.stored,
    required this.changed,
    required this.unridable,
    required this.editable,
    required this.onTap,
    required this.today,
    this.ends = (from: true, to: true),
    this.byService = false,
    this.trainName,
    this.locked,
  });

  /// 고치는 중인 기록의 애칭 열차 이름. 열차가 없거나 이 판에 없는 열차면 null이고 노선 이름을 적는다.
  final String? trainName;

  /// 이어 탄 기록의 가운데 하위라 잠겼으면 그 까닭(§5.2). 누르면 선택기 대신 까닭을 알린다.
  final String? locked;

  /// 오늘(JST). 예정 기록(「곧 탈 구간」)의 「예정 · D-n」을 정한다.
  final String today;

  /// 두 끝이 구조상 설 수 있는 노드인가. 서지 않는 끝은 깃발이 켜져 있어도 통과 점이다 (DESIGN §2.8 해석 규칙).
  final ({bool from, bool to}) ends;

  /// 누르면 역 선택기가 아니라 운행 계통 입력 화면으로 다시 고른다.
  final bool byService;

  /// 고치는 중인 기록.
  final Ride draft;

  /// 저장된 기록. 운행 계통 이름을 찾는다.
  final Ride stored;
  final bool changed;
  final bool unridable;
  final bool editable;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t;
    final tokens = context.tokens;
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final network = ref.watch(networkProvider);
    final legs = draft.legs;
    final raw = draft.dateInput;
    final span = raw == null ? null : network.rideDate(DateSpan.parse(raw));
    final book = ref.watch(nameBookOnProvider(span?.lo));
    List<Expansion> expansions;
    try {
      expansions = legs.isEmpty ? const [] : RideInterpreter(network).expansions(draft);
    } on Object {
      expansions = const [];
    }
    final unknown = legs.isEmpty ||
        legs.first.routeId.value == unmatchedRef ||
        expansions.any((e) => e.status == ResolveStatus.unknownRef);
    // 노선 이름은 펼친 구간의 그날 노선이다. 펼치지 못하면 저장된 이름이다. 이어진 같은 노선은 한 번만 적는다
    List<String> distinct(Iterable<String> names) {
      final out = <String>[];
      for (final name in names) {
        if (name.isNotEmpty && (out.isEmpty || out.last != name)) out.add(name);
      }
      return out;
    }

    final expanded = [
      for (final e in expansions)
        if (e.saved)
          for (final leg in e.legs) book.lines[leg.lineId] ?? '',
    ];
    final lineNames = unknown || expanded.isEmpty || expanded.contains('')
        ? distinct([for (final leg in legs) leg.shownLine])
        : distinct(expanded);
    final serviceId = draft.serviceId;
    final serviceName = serviceId == null ? null : ref.watch(serviceNameProvider(serviceId.value)).value;
    final laps = isLapRide(network, legs) ? legs.length : 1;
    final resolved = !unknown && expansions.isNotEmpty && expansions.every((e) => e.saved && e.meters != null);
    final meters = !resolved ? null : (laps > 1 ? expansions.first.meters! : expansions.fold(0, (sum, e) => sum + e.meters!));
    final first = legs.firstOrNull;
    final last = legs.lastOrNull;
    final estimated = meters != null &&
        rideKmEstimated(
          network,
          fromLine: first?.lineId.value,
          from: first?.fromNode.value,
          toLine: last?.lineId.value,
          to: last?.toNode.value,
          date: span,
        );
    // 계통 이름을 읽는 동안과 판에서 뺀 계통으로 남은 기록은 노선 이름이다
    final shown = shownLineName(train: trainName, service: serviceName, line: lineNames.join(' → '));
    final lineText = shown.service ? t.record.viaService(name: shown.name) : shown.name;
    final kmText = meters == null ? null : t.record.km(km: kmLabelOf(meters, estimated: estimated));
    final meta = [
      if (lineText.isNotEmpty) lineText,
      if (kmText != null) laps > 1 ? '$kmText ×$laps' : kmText,
    ].join(' · ');
    Color? tone(LineId? lineId) => switch (lineEndTone(network, lineId?.value, date: span)) {
          RailTone.jr => tokens.lineRiddenJr,
          RailTone.other => tokens.lineRiddenOther,
          null => null,
        };
    // 두 끝 역은 지금 언어의 그날 이름이다. 읽는 동안과 노선을 찾지 못한 기록은 저장된 이름표다
    final ends = first == null || last == null || unknown
        ? null
        : ref.watch(draftEndNamesProvider(draftEndsKey(raw, first, last))).value;
    final fromName = ends?.from ?? first?.shownFrom ?? '';
    final toName = ends?.to ?? last?.shownTo ?? '';
    final fromAlighted = draft.fromAlighted && this.ends.from;
    final toAlighted = draft.toAlighted && this.ends.to;
    final fromSpoken = fromAlighted ? t.record.boarded(name: fromName) : t.record.passedAt(name: fromName);
    final toSpoken = toAlighted ? t.record.gotOff(name: toName) : t.record.passedAt(name: toName);
    final lock = locked ?? (!editable ? (network.data.services.any((s) => s.id == stored.serviceId?.value) ? t.editRide.serviceLocked : t.editRide.multiLineLocked) : null);
    // 예정 기록(「곧 탈 구간」, DESIGN §5.5). 지난 날의 기록을 앞날로 바꾸는 중이면 통계에서 빠진다고 알린다
    final plannedText = plannedLabel(context, raw, today);
    final becomesPlanned = plannedText != null && !isPlannedInput(stored.dateInput, today);
    Widget pill(String label, {Color? background, Color? foreground}) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: background ?? scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(label, style: text.labelSmall?.copyWith(color: foreground ?? tokens.textMuted)),
        );
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        // 점은 뜻으로 읽는다(「신주쿠 승차, 도쿄 하차」). 큰 글자에서는 줄을 바꾼다
        ExcludeSemantics(
          child: Text.rich(
            TextSpan(
              children: [
                if (first != null) ...[
                  WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: EndDot(filled: fromAlighted, color: tone(first.lineId)),
                  ),
                  const WidgetSpan(child: SizedBox(width: 4)),
                  TextSpan(text: fromName),
                  const TextSpan(text: ' → '),
                  WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: EndDot(filled: toAlighted, color: tone(last?.lineId ?? first.lineId)),
                  ),
                  const WidgetSpan(child: SizedBox(width: 4)),
                  TextSpan(text: toName),
                ] else
                  TextSpan(text: t.editRide.route),
              ],
            ),
            style: text.titleMedium,
          ),
        ),
        if (meta.isNotEmpty)
          ExcludeSemantics(
            child: NoWidowText(meta, style: text.bodySmall?.copyWith(color: tokens.textMuted, fontFeatures: tabularFigures)),
          ),
        if (unknown || changed || plannedText != null)
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              if (plannedText != null) PlannedPill(label: plannedText),
              if (unknown) pill(t.editRide.needsCheck),
              if (changed) pill(t.editRide.changed, background: scheme.primaryContainer, foreground: scheme.primary),
            ],
          ),
        // 탄 기록을 앞날로 옮기면 통계에서 빠진다고 한 줄 알린다
        if (becomesPlanned) Text(t.planned.becomes, style: text.bodySmall?.copyWith(color: tokens.textMuted)),
        if (unridable)
          Row(
            spacing: 4,
            children: [
              Icon(Icons.error_outline, size: 18, color: scheme.error),
              Flexible(child: Text(t.editRide.unridableHere, style: text.bodySmall?.copyWith(color: scheme.error))),
            ],
          ),
        if (lock != null) Text(lock, style: text.bodySmall?.copyWith(color: tokens.textMuted)),
        if (byService) Text(t.editRide.serviceRepick, style: text.bodySmall?.copyWith(color: tokens.textMuted)),
      ],
    );
    final border = Border.all(color: unridable ? scheme.error : tokens.hairline);
    final radius = BorderRadius.circular(12);
    final label = [
      if (first != null) ...[fromSpoken, toSpoken] else t.editRide.route,
      if (lineText.isNotEmpty) lineText,
      ?kmText,
      ?plannedText,
      if (unknown) t.editRide.needsCheck,
      if (changed) t.editRide.changed,
      if (unridable) t.editRide.unridableHere,
      ?lock,
    ].join(', ');
    if (!editable) {
      return Semantics(
        container: true,
        label: label,
        child: ExcludeSemantics(
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(color: tokens.paper, border: border, borderRadius: radius),
            child: body,
          ),
        ),
      );
    }
    return TapSemantics(
      container: true,
      label: label,
      hint: byService ? t.editRide.serviceRepick : t.editRide.routeEdit,
      enabled: onTap != null,
      onTap: onTap,
      child: Material(
        color: tokens.paper,
        shape: RoundedRectangleBorder(
          side: BorderSide(color: unridable ? scheme.error : tokens.hairline),
          borderRadius: radius,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
            child: Row(
              children: [
                Expanded(child: body),
                SizedBox.square(
                  dimension: 48,
                  child: Icon(Icons.chevron_right, color: tokens.textMuted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 구간 [leg]의 이름: 읽은 그날 이름 [labels]([legs]와 같은 차례), 아직 없으면 저장된 이름표. 구간은 번호(`seq`)로 찾는다. 번호가 0부터
/// 이어지지 않는 기록이 있어 목록의 자리로 쓰지 않는다.
({String line, String from, String to}) legNameOf(List<({String line, String from, String to})>? labels, List<RideLeg> legs, RideLeg leg) {
  final i = legs.indexWhere((x) => x.seq == leg.seq);
  return (i < 0 ? null : labels?.elementAtOrNull(i)) ?? (line: leg.shownLine, from: leg.shownFrom, to: leg.shownTo);
}

/// 이어 탄 기록 하위의 머리 줄 (§5.2): 「이어 탄 기록 2/3」과 「전체 수정 ›」. 묶음이 깨졌으면 「확인 필요」도.
class EditJourneyHeader extends StatelessWidget {
  const EditJourneyHeader({super.key, required this.index, required this.count, required this.check, required this.onOpen});

  final int index;
  final int count;
  final bool check;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final t = context.t.editRide;
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        children: [
          Text(t.journeyHeader(i: index + 1, n: count), style: text.titleSmall),
          if (check) Text(context.t.record.journeyCheck, style: text.bodySmall?.copyWith(color: tokens.noticeSuspended.title)),
          TextButton(
            key: const ValueKey('edit-journey-open'),
            onPressed: onOpen,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [Text(t.journeyOpen), const Icon(Icons.chevron_right, size: 18)],
            ),
          ),
        ],
      ),
    );
  }
}
