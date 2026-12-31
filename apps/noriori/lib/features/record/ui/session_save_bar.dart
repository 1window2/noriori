import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/session_providers.dart';
import '../../../app/shown_name.dart';
import '../../../app/spotlight_provider.dart' show exitSpotlight;
import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/guarded_write.dart';
import '../../../app/widgets/pills.dart';
import '../../../app/widgets/summary_actions.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../i18n/strings.g.dart';
import '../controller/browse_controller.dart' show RecordView, recordViewProvider;
import '../controller/record_list_controller.dart';
import '../controller/record_session_controller.dart';
import 'complete_card.dart';
import 'session_date.dart' show saveLabel, showUnridable;
import 'session_lines.dart' show explainOneWay, handDate;
import '../../../app/widgets/notice_snack.dart';

/// 이설 질문의 답. 바깥을 눌러 닫으면 답이 아니라 취소다.
final class _RelocationAnswer {
  const _RelocationAnswer(this.option);

  final RelocationOption? option;
}

/// 저장 때 묻는 답. 방향이나 이설 시기 하나다.
typedef _PathAnswer = ({String? direction, String? asOf, bool unknown});

/// 선택 요약과 기록하기 단추 하나.
///
/// [onCommit]을 주면 기록 수정의 선택기다: 단추는 「적용」이고 저장하지 않고 판정한 구간을 넘긴다.
/// 방향·이설 질문은 저장과 같고, 승차권·완주 카드와 기록 탭 이동은 없다.
class SessionSaveBar extends ConsumerStatefulWidget {
  const SessionSaveBar({super.key, required this.state, required this.returnBack, this.onCommit});

  final RecordSessionState state;
  final bool returnBack;
  final ValueChanged<DraftReady>? onCommit;

  @override
  ConsumerState<SessionSaveBar> createState() => _SessionSaveBarState();
}

class _SessionSaveBarState extends ConsumerState<SessionSaveBar> with GuardedWrite {
  /// 경로가 둘이면 탄 쪽을 묻는다. 닫으면 null이다.
  Future<_PathAnswer?> _askDirection(int upMeters, int downMeters) async {
    final t = context.t;
    final direction = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(t.session.chooseDirection),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, seqUp),
            child: Text(t.session.directionKm(km: kmLabel(upMeters))),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, seqDown),
            child: Text(t.session.directionKm(km: kmLabel(downMeters))),
          ),
        ],
      ),
    );
    return direction == null ? null : (direction: direction, asOf: null, unknown: false);
  }

  /// 이설 구간이면 어느 시기의 선로였는지 묻는다. 바깥을 눌러 닫으면 답이 아니라 취소(null)다.
  Future<_PathAnswer?> _askRelocation(List<RelocationOption> options) async {
    final t = context.t;
    final answer = await showDialog<_RelocationAnswer>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(t.session.chooseRelocation),
        children: [
          for (final option in options)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, _RelocationAnswer(option)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  Text(relocationLabel(context, options, option)),
                  // 길마다 존속 기간을 작게 적는다 (사용자 요청 2026-11-08)
                  Text(
                    relocationSpan(options, option),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: context.tokens.textMuted),
                  ),
                ],
              ),
            ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, const _RelocationAnswer(null)),
            child: Text(t.session.dontKnow),
          ),
        ],
      ),
    );
    if (answer == null) return null;
    final option = answer.option;
    return option == null ? (direction: null, asOf: null, unknown: true) : (direction: null, asOf: option.asOf, unknown: false);
  }

  /// 판정이 방향이나 이설 시기를 되물었으면 답을 받아 [retry]로 다시 판정한다. 묻지 않았으면 [outcome] 그대로다.
  /// 답하지 않고 닫았거나 그사이 화면이 사라졌으면 null이다. 저장과 기록 수정의 「적용」이 같이 쓴다.
  Future<T?> _answerFor<T extends Object>(T outcome, Future<T> Function(_PathAnswer answer) retry) async {
    final asked = switch (outcome) {
      SaveAskDirection(:final upMeters, :final downMeters) ||
      DraftAskDirection(:final upMeters, :final downMeters) =>
        _askDirection(upMeters, downMeters),
      SaveAskRelocation(:final options) || DraftAskRelocation(:final options) => _askRelocation(options),
      _ => null,
    };
    if (asked == null) return outcome;
    final answer = await asked;
    if (answer == null || !mounted) return null;
    return retry(answer);
  }

  Future<void> _save() async {
    final controller = ref.read(recordSessionProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final t = context.t;
    final first = await controller.save();
    if (!mounted) return;
    final outcome = await _answerFor(
      first,
      (answer) => controller.save(direction: answer.direction, asOf: answer.asOf, resolveUnknown: answer.unknown),
    );
    if (outcome == null || !mounted) return;
    switch (outcome) {
      case SaveDone(:final change, :final ticket):
        final commands = ref.read(recordCommandsProvider);
        // 저장하면 이 화면이 닫힌다. 화면의 알림 자리 대신 내비게이터 위의 자리에 알린다
        await showSavedRide(context, ScaffoldMessenger.of(Navigator.of(context).context), ticket, change, commands);
        if (!mounted) return;
        if (widget.returnBack) {
          router.pop();
        } else {
          // 스포트라이트의 「기록하기」로 연 화면이면 지도에 남은 대상도 끝낸다
          exitSpotlight(ref);
          // 노선 목록을 보던 기록 탭도 방금 저장한 기록이 있는 「탑승 기록」으로 연다. 여러 노선 한 번에 기록과 같다
          ref.read(recordViewProvider.notifier).set(RecordView.rides);
          router.go('/record');
        }
      case SaveUnridable():
        await showUnridable(context, t.session.unridableSave);
      case SaveFailed():
        showNotice(messenger, t.session.noPath);
      default:
    }
  }

  /// 기록 수정의 「적용」. 저장하지 않고 판정한 구간을 넘긴다.
  Future<void> _commit(ValueChanged<DraftReady> commit) async {
    final controller = ref.read(recordSessionProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);
    final t = context.t;
    final first = await controller.draft();
    if (!mounted) return;
    final outcome = await _answerFor(
      first,
      (answer) => controller.draft(direction: answer.direction, asOf: answer.asOf, resolveUnknown: answer.unknown),
    );
    if (outcome == null || !mounted) return;
    switch (outcome) {
      case DraftReady():
        commit(outcome);
      case DraftUnridable():
        await showUnridable(context, t.session.unridableSave);
      case DraftFailed():
        showNotice(messenger, t.session.noPath);
      default:
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final t = context.t.session;
    final text = Theme.of(context).textTheme;
    final tokens = context.tokens;
    final preview = state.preview;
    final from = state.from;
    final to = state.to;
    final title = switch ((from, to, preview)) {
      // 임시 운행만 있는 계통에서 운행일이 아닌 날이면 운행일부터 고르게 한다 (사용자 결정 2026-11-19)
      (null, _, _) when state.isTemporary && !state.rows.any((row) => row.selectable) => t.tempPickDay,
      (null, _, _) => t.pickFrom,
      (final start?, null, _) => t.leaving(name: state.nameOf(start.node)),
      (_?, _?, Expansion(saved: true, meters: final meters?)) => t.summary(
          from: state.nameOf(from!.node),
          to: state.nameOf(to!.node),
          km: kmLabelOf(meters * (state.isLap ? state.laps : 1), estimated: state.kmEstimated),
        ),
      (_?, _?, Expansion(status: ResolveStatus.needsInput)) =>
        '${state.nameOf(from!.node)} → ${state.nameOf(to!.node)}',
      _ => t.noPath,
    };
    final ride = state.ridePreview;
    final before = ride?.before;
    final after = ride?.after;
    // 예정 기록(「곧 탈 구간」)은 완주율이 오르지 않는다: 오르는 값 대신 「타면 새 구간」이다 (DESIGN §5.5)
    final planned = isPlannedInput(state.dateInput, ref.watch(todayProvider));
    final detail = ride == null
        ? null
        : [
            if (planned) context.t.planned.badge,
            t.stops(n: state.pickedStops),
            if (planned)
              ride.newMeters > 0 ? context.t.planned.newKm(km: kmLabel(ride.newMeters)) : context.t.planned.noNew
            else if (ride.newMeters > 0)
              t.fresh(km: kmLabel(ride.newMeters))
            else if (ride.counted)
              t.noFresh,
            if (!planned && before != null && after != null && ride.newMeters > 0)
              t.change(before: percentLabel(before), after: percentLabel(after)),
          ].join(' · ');
    final unsure = state.rows.any((row) => row.state == StopState.maybe && state.isPicked(row.seq));
    final ready = preview != null &&
        (preview.saved || preview.status == ResolveStatus.needsInput);
    final ways = state.ways;
    final way = state.direction ?? preview?.direction;
    final controller = ref.read(recordSessionProvider.notifier);
    return Container(
      decoration: BoxDecoration(
        color: tokens.paper,
        border: Border(top: BorderSide(color: tokens.hairline)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 16, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (ways != null)
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    FilterPill(
                      label: t.directionKm(km: kmLabel(ways.up)),
                      selected: way == seqUp,
                      onTap: () => controller.setDirection(seqUp),
                    ),
                    FilterPill(
                      label: t.directionKm(km: kmLabel(ways.down)),
                      selected: way == seqDown,
                      onTap: () => controller.setDirection(seqDown),
                    ),
                  ],
                ),
              if (state.isLap) LapCounter(laps: state.laps, onChanged: controller.setLaps),
              SummaryActions(
                actionSpacing: 4,
                minSummary: summaryRoom(context, picked: to != null),
                summary: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        NoWidowText(title, style: text.labelLarge),
                        if (from != null && to == null) NoticeText(t.pickTo, style: text.bodySmall),
                        if (state.split.isNotEmpty)
                          NoWidowText(
                            [
                              for (final part in state.split)
                                '${nameIn(ref.watch(nameBookOnProvider(state.day)).lines, part.lineId)} ${kmLabel(part.meters)} km',
                            ].join(' · '),
                            style: text.bodySmall,
                          ),
                        if (detail != null) NoWidowText(detail, style: text.bodySmall),
                        if (to != null) NoticeText(t.repick, style: text.bodySmall),
                        if (unsure) NoticeText(t.maybeHint, style: text.bodySmall),
                      ],
                    ),
                actions: [
                  // 출발·도착 맞바꾸기. 새 기록과 기록 수정에서 같다. 받지 않으면(한 방향 운행·정차) 단추 옆에 말풍선으로 까닭을 알린다
                  if (state.canSwap)
                    Builder(
                      builder: (button) => IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: t.swapEndpoints,
                        icon: const Icon(Icons.swap_horiz),
                        onPressed: writing ? null : () => explainOneWay(button, ref, controller.swap(), over: context),
                      ),
                    ),
                  if (from != null)
                    TextButton(style: SummaryActions.compactText, onPressed: controller.clearPicks, child: Text(t.cancel)),
                  FilledButton(
                    onPressed: !ready || writing
                        ? null
                        : switch (widget.onCommit) {
                            final commit? => () => guarded(() => _commit(commit), failed: t.saveFailed),
                            null => () => guarded(_save, failed: t.saveFailed),
                          },
                    child: Text(
                      widget.onCommit != null
                          ? context.t.editRide.apply
                          : saveLabel(context, state.dateInput, ref.watch(todayProvider)),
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

/// 저장 줄의 요약에 남겨 둘 폭. 두 역을 고르면 요약이 길어(구간·역 수·오르는 완주율·안내) 단추를 다음 줄로 내려 넓게 쓴다.
/// 단추 셋 옆의 좁은 칸에서는 보통 폭의 전화에서도 글이 5~6줄로 접혔다
double summaryRoom(BuildContext context, {required bool picked}) => MediaQuery.textScalerOf(context).scale(picked ? 200 : 60);

/// 한 바퀴 기록의 바퀴 수. 하나 아래로는 줄지 않고 한도([maxLaps]) 위로는 늘지 않는다.
class LapCounter extends StatelessWidget {
  const LapCounter({super.key, required this.laps, required this.onChanged});

  final int laps;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.t.session;
    return Row(
      children: [
        Text(t.laps(n: laps), style: Theme.of(context).textTheme.labelLarge),
        IconButton(
          tooltip: t.lapLess,
          icon: const Icon(Icons.remove),
          onPressed: laps > 1 ? () => onChanged(laps - 1) : null,
        ),
        IconButton(
          tooltip: t.lapMore,
          icon: const Icon(Icons.add),
          onPressed: laps < maxLaps ? () => onChanged(laps + 1) : null,
        ),
      ],
    );
  }
}

/// 그 길을 쓴 기간. 가장 이른 길은 기록 하한 전부터라 끝만 적는다 (`~1968.8.5`, `1968.8.5~`).
String relocationSpan(List<RelocationOption> options, RelocationOption option) {
  final first = options.every((other) => option.asOf.compareTo(other.asOf) <= 0);
  final from = first ? '' : handDate(option.asOf);
  final to = option.until == null ? '' : handDate(option.until!);
  return '$from~$to';
}

/// 이설이 한 번이면 옛 선로와 새 선로로, 더 많으면 시점으로 적는다 (DESIGN §2.8).
String relocationLabel(BuildContext context, List<RelocationOption> options, RelocationOption option) {
  final t = context.t.session;
  final km = kmLabel(option.meters);
  if (options.length != 2) return t.relocationOption(date: handDate(option.asOf), km: km);
  final isOld = option.asOf.compareTo(options.first.asOf == option.asOf ? options.last.asOf : options.first.asOf) < 0;
  return isOld ? t.relocationOld(km: km) : t.relocationNew(km: km);
}
