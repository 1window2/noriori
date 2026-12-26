import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/date_text.dart';
import '../../../app/shown_name.dart';
import '../../../app/widgets/marquee_text.dart';
import '../../../app/session_providers.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/guarded_write.dart';
import '../../../app/widgets/list_reveal.dart';
import '../../../app/widgets/long_word.dart';
import '../../../app/widgets/notice_snack.dart';
import '../../../app/widgets/pills.dart';
import '../../../app/widgets/summary_actions.dart';
import '../../../app/widgets/tap_semantics.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../i18n/strings.g.dart';
import '../controller/record_list_controller.dart';
import '../controller/record_session_controller.dart' show DraftFailed, DraftReady, DraftUnridable;
import '../controller/service_session_controller.dart';
import 'complete_card.dart';
import 'line_stem.dart';
import 'session_body.dart';
import 'session_date.dart';
import 'session_lines.dart' show SideColumn, StationAside, askLap, sideColumnOf, spokenKm;
import 'session_save_bar.dart' show LapCounter, summaryRoom;

/// 운행 계통 입력. 한 줄 노선도에서 고르고 공식 노선별 분해를 보여 준 뒤 저장한다 (DESIGN §8).
///
/// [edit]를 주면 기록 수정의 「계통으로 다시 고르기」다. 부른 쪽이 `serviceSessionProvider`를 제 ProviderScope로 덮어 연다.
/// 저장된 구간을 미리 고르고, 단추는 「적용」이며 고른 구간([DraftReady], 운행 계통 유지)을 돌려주며 닫는다.
class ServiceSessionScreen extends ConsumerStatefulWidget {
  const ServiceSessionScreen({super.key, required this.serviceId, this.fromNode, this.edit});

  final String serviceId;

  /// 출발역으로 골라 둘 역(노드 ID). 역 상세에서 열 때 준다.
  final String? fromNode;
  final ServiceEditSeed? edit;

  @override
  ConsumerState<ServiceSessionScreen> createState() => _ServiceSessionScreenState();
}

class _ServiceSessionScreenState extends ConsumerState<ServiceSessionScreen> with GuardedWrite {
  /// 이 화면의 알림 자리. 화면을 닫으면 그 알림도 함께 사라진다 (13회차 실기기).
  /// 이 State의 context는 알림 자리보다 위라 ScaffoldMessenger.of(context)는 앞 화면의 것을 찾는다. 열쇠로 집는다
  final _messenger = GlobalKey<ScaffoldMessengerState>();

  @override
  ScaffoldMessengerState get noticeMessenger => _messenger.currentState ?? super.noticeMessenger;

  final _list = ScrollController();
  final _pickedKey = GlobalKey();

  /// 열 때 골라져 있던 출발역의 줄 번호. 그 줄로 목록을 옮긴다
  int? _pickedRow;
  int _lastBuilt = 0;

  @override
  void initState() {
    super.initState();
    Future.microtask(_open);
  }

  @override
  void dispose() {
    _list.dispose();
    super.dispose();
  }

  /// 이 판에 없는 운행 계통이거나(낡은 링크) 읽지 못하면 빈 화면에 머물지 않고 돌아간다. 읽지 못한 것은 앞 화면에 알린다.
  Future<void> _open() async {
    if (!mounted) return;
    var found = false;
    await guardWrite(super.noticeMessenger, () async {
      final controller = ref.read(serviceSessionProvider.notifier);
      found = await switch (widget.edit) {
        final seed? => controller.openForEdit(widget.serviceId, seed),
        null => controller.open(widget.serviceId, fromNode: widget.fromNode),
      };
    }, failed: context.t.app.loadFailed);
    if (!mounted) return;
    if (!found) return context.pop();
    await _revealPicked();
  }

  /// 출발역이 골라진 채 열렸으면(역 상세에서 옴, 기록 수정) 목록을 그 역으로 옮긴다. 옮기지 않으면 긴 계통에서 고른 역이 화면 밖에 있다.
  Future<void> _revealPicked() async {
    final state = ref.read(serviceSessionProvider);
    final row = state.stops.indexWhere((stop) => stop.index == state.from?.index);
    if (row < 0) return;
    setState(() => _pickedRow = row);
    await revealRow(scroll: _list, rowKey: _pickedKey, target: row, lastBuilt: () => _lastBuilt, alive: () => mounted);
  }

  Future<void> _editDate(String? current) async {
    final result = await showDialog<DateAnswer>(
      context: context,
      builder: (context) => SessionDateDialog(current: current, today: ref.read(todayProvider), firstYear: ref.read(floorYearProvider), allowFuture: true),
    );
    if (result == null) return;
    // 고른 구간을 그날 탈 수 없으면 날짜를 바꾸지 않고 경고한다 (DESIGN §8.0.1 탑승일)
    final refused = ref.read(serviceSessionProvider.notifier).setDate(result.value);
    if (refused && mounted) await showUnridable(context, context.t.session.unridableDate);
  }

  Future<void> _tap(ServiceStop stop) async {
    final controller = ref.read(serviceSessionProvider.notifier);
    final state = ref.read(serviceSessionProvider);
    final session = context.t.session;
    if (!state.open.contains(stop.node)) {
      showNotice(noticeMessenger, session.whyClosed);
      return;
    }
    if (!controller.asksLap(stop)) return controller.tap(stop);
    final lap = await askLap(context, state.nameOf(stop.node));
    if (lap == null) return;
    if (lap) {
      controller.pickLap();
    } else {
      controller.tap(stop);
    }
  }

  Future<void> _save() async {
    final t = context.t.service;
    final messenger = noticeMessenger;
    final router = GoRouter.of(context);
    final commands = ref.read(recordCommandsProvider);
    final outcome = await ref.read(serviceSessionProvider.notifier).save();
    if (!mounted) return;
    if (outcome is ServiceUnridable) {
      await showUnridable(context, context.t.session.unridableSave);
      return;
    }
    if (outcome is! ServiceSaved) {
      showNotice(messenger, t.failed);
      return;
    }
    await showSavedRide(context, super.noticeMessenger, outcome.ticket, outcome.change, commands);
    if (!mounted) return;
    router.pop();
  }

  /// 기록 수정의 「적용」. 저장하지 않고 고른 구간을 돌려주며 닫는다.
  Future<void> _commit() async {
    final outcome = await ref.read(serviceSessionProvider.notifier).draft();
    if (!mounted) return;
    switch (outcome) {
      case DraftReady():
        Navigator.of(context).pop(outcome);
      case DraftUnridable():
        await showUnridable(context, context.t.session.unridableSave);
      case DraftFailed():
        showNotice(noticeMessenger, context.t.session.noPath);
      default:
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(serviceSessionProvider);
    final controller = ref.read(serviceSessionProvider.notifier);
    final t = context.t.service;
    final session = context.t.session;
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final raw = state.dateInput;
    final today = ref.watch(todayProvider);
    // 저장이 오르는 완주율을 이 값으로 미리 센다. 듣지 않으면 읽을 때 비어 있거나 지난 값일 수 있다
    ref.listen(unitHitsProvider, (_, _) {});
    // 기준일보다 이른 날짜는 입력해도 날짜 모름이다 (DESIGN §4.6)
    final known = raw != null && ref.watch(networkProvider).rideDate(DateSpan.parse(raw)) != null;
    final dateChip = !known
        ? session.dateUnknown
        : raw == today
            ? session.today
            : rideDateText(context, raw, today);
    // 폭 320에서 예정 날짜의 칩이 계통 이름 자리를 다 차지하면 「예정」을 뺀 날짜만 보인다. 예정은 저장 단추(「예정 저장」)도 알린다
    final titleRoom = MediaQuery.sizeOf(context).width - MediaQuery.paddingOf(context).horizontal - kToolbarHeight - NavigationToolbar.kMiddleSpacing * 2 - 8;
    final chipFits = titleRoom - SessionDateChip.widthOf(context, dateChip) >= SessionDateChip.minTitle(context);
    final ways = state.ways;
    final summary = state.summary;
    final stops = state.stops;
    final network = ref.watch(networkProvider);
    // 기록 수정이면 고치는 기록은 이미 탄 칸·탄 역으로 칠하지 않는다
    final editing = widget.edit?.editingRideId;
    final marks = editing == null ? ref.watch(stationMarksProvider) : ref.watch(stationMarksExcludingProvider(editing));
    final ridden = (editing == null ? ref.watch(riddenEdgesProvider) : ref.watch(riddenEdgesExcludingProvider(editing))).value ?? const <int>{};
    // 이미 탄 칸: 그 칸이 지나는 구간을 모두 탔다. 줄기 칸의 칠하기는 역 선택기와 같은 차례다 (DESIGN §8.0.1)
    bool riddenGap(int gap) {
      final edges = gap < state.gapEdges.length ? state.gapEdges[gap] : const <int>{};
      return edges.isNotEmpty && edges.every(ridden.contains);
    }

    Color? stem(int gap) {
      if (gap < 0 || gap >= stops.length - 1) return null;
      if (state.covers(gap)) return tokens.lineRidden;
      if (riddenGap(gap)) return tokens.lineRiddenSoft;
      final a = state.open.contains(stops[gap].node);
      final b = state.open.contains(stops[gap + 1].node);
      return a && b ? tokens.text : tokens.selectorGone;
    }

    // 오른쪽 칸(출발·도착·「+N역」과 km)은 모든 역 줄이 같은 폭이다. 역을 눌러도 이름 칸이 그대로다
    final maxKm = stops.fold('0.0', (longest, stop) {
      final label = (stop.meters / 1000).toStringAsFixed(1);
      return label.length > longest.length ? label : longest;
    });
    final trailing = sideColumnOf(
      context,
      labels: [session.from, session.to, session.away(n: math.max(99, stops.length))],
      labelStyle: text.bodySmall?.copyWith(fontWeight: FontWeight.w700),
      maxKm: maxKm,
      kmStyle: text.bodySmall?.copyWith(fontFeatures: tabularFigures),
    );

    // 이 화면의 알림은 이 화면에만 띄운다. 화면을 닫으면 함께 사라져 앞 화면에 남지 않는다 (13회차 실기기)
    return ScaffoldMessenger(
      key: _messenger,
      child: Scaffold(
      appBar: AppBar(
        // 긴 계통 이름은 날짜 칩을 밀어내지 않고 흘려 보인다 (사용자 결정 2026-12-02)
        title: MarqueeText(state.title),
        // 칩을 줄여도 좁으면 제목 양옆 여백까지 이름에 준다
        titleSpacing: chipFits ? null : 0,
        actions: [
          SessionDateChip(label: dateChip, shown: chipFits || !known || raw == today ? null : dateText(context.t, raw), onTap: () => _editDate(raw)),
          const SizedBox(width: 8),
        ],
      ),
      body: SessionBody(
        chrome: [
          // 새 기록의 기본 탑승일이 막차 기준 전날이면 한 줄로 알린다. 기록 수정은 저장된 날짜라 알리지 않는다 (DESIGN §8.0)
          if (widget.edit == null) LastTrainDayNote(dateInput: raw, padding: const EdgeInsets.fromLTRB(16, 8, 16, 0)),
          if (state.open.isEmpty && stops.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: NoticeText(t.none, style: text.bodySmall),
            ),
        ],
        list: ListView.builder(
              controller: _list,
              itemCount: stops.length,
              itemBuilder: (context, index) {
                _lastBuilt = index;
                final stop = stops[index];
                final name = state.nameOf(stop.node);
                return _StopRow(
                  key: index == _pickedRow ? _pickedKey : null,
                  stop: stop,
                  name: name,
                  aside: StationAside.of(name: name, japanese: state.japanese[stop.node], reading: state.readings[stop.node]),
                  trailing: trailing,
                  open: state.open.contains(stop.node),
                  isFrom: stop.index == state.from?.index,
                  isTo: stop.index == state.to?.index,
                  mark: marks.of(network, stop.node),
                  passing: state.passes(stop.node),
                  away: state.stopsAway(stop),
                  above: stem(index - 1),
                  below: stem(index),
                  onTap: () => _tap(stop),
                );
              },
            ),
      ),
      // 저장 줄은 역 선택기와 같이 아래 막대 자리다. 안내(SnackBar)가 단추를 덮지 않는다
      bottomNavigationBar: Container(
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
                  spacing: 4,
                  children: [
                    if (ways != null)
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          FilterPill(
                            label: session.directionKm(km: kmLabel(ways.up)),
                            selected: state.up ?? true,
                            onTap: () => controller.setUp(true),
                          ),
                          FilterPill(
                            label: session.directionKm(km: kmLabel(ways.down)),
                            selected: !(state.up ?? true),
                            onTap: () => controller.setUp(false),
                          ),
                        ],
                      ),
                    if (state.isLap) LapCounter(laps: state.laps, onChanged: controller.setLaps),
                    if (summary.isNotEmpty)
                      // 여러 바퀴면 노선마다 한 번만, 그 노선에서 탄 거리를 모두 더해 적는다
                      NoWidowText(
                        [
                          for (final MapEntry(key: line, value: km10) in _byLine(summary).entries)
                            '${nameIn(state.lines, line)} ${(km10 / 10).toStringAsFixed(1)} km',
                        ].join(' · '),
                        style: text.bodySmall,
                      ),
                    SummaryActions(
                      actionSpacing: 4,
                      minSummary: summaryRoom(context, picked: state.to != null),
                      summary: NoWidowText(
                            switch ((state.from, state.to, state.meters)) {
                              (null, _, _) => session.pickFrom,
                              (final from?, null, _) => session.leaving(name: state.nameOf(from.node)),
                              (final from?, final to?, final meters?) => session.summary(
                                  from: state.nameOf(from.node),
                                  to: state.nameOf(to.node),
                                  km: kmLabelOf(meters, estimated: controller.kmEstimated),
                                ),
                              // 길이 둘 이상이라 저장 뒤 수정 화면에서 고른다
                              (final from?, final to?, null) when state.legs != null =>
                                '${state.nameOf(from.node)} → ${state.nameOf(to.node)}',
                              _ => session.noPath,
                            },
                            style: text.labelLarge,
                          ),
                      actions: [
                        if (state.from != null)
                          TextButton(style: SummaryActions.compactText, onPressed: controller.clear, child: Text(session.cancel)),
                        FilledButton(
                          onPressed: state.legs == null || writing
                              ? null
                              : () => guarded(widget.edit == null ? _save : _commit, failed: t.failed),
                          child: Text(widget.edit != null ? context.t.editRide.apply : saveLabel(context, raw, today)),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
    ),
    );
  }
}

/// 노선별 거리(0.1 km). 여러 바퀴는 바퀴마다 같은 노선이 되풀이되므로 처음 나온 차례대로 더한다.
Map<String, int> _byLine(Iterable<ServiceLegSummary> legs) {
  final out = <String, int>{};
  for (final leg in legs) {
    out.update(leg.lineId, (km) => km + leg.km10, ifAbsent: () => leg.km10);
  }
  return out;
}

/// 계통의 역 한 줄. 누르면 출발역이나 도착역이 된다.
class _StopRow extends StatelessWidget {
  const _StopRow({
    super.key,
    required this.stop,
    required this.name,
    required this.aside,
    required this.trailing,
    required this.open,
    required this.isFrom,
    required this.isTo,
    required this.mark,
    required this.passing,
    required this.away,
    required this.above,
    required this.below,
    required this.onTap,
  });

  final ServiceStop stop;
  final String name;

  /// 이름 곁의 일본어 이름·읽기 ([StationAside])
  final String? aside;

  /// 오른쪽 칸의 고정 폭(고른 표시 하나 + km)
  final SideColumn trailing;

  /// 그날 영업하는 역이다.
  final bool open;
  final bool isFrom;
  final bool isTo;
  final StationMark mark;

  /// 고른 구간이 지나는 역이다.
  final bool passing;
  final int? away;
  final Color? above;
  final Color? below;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final session = context.t.session;
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final end = isFrom || isTo;
    // 역 선택기의 역 줄과 같은 차례로 읽는다. 그날 없는 역(흐린 글자)과 탄 역(원 색)은 색으로만 보이므로 글로 적고,
    // 거리에는 단위를 붙인다 (9회차 점검 A20, 4차 점검 R4B-17)
    final spoken = [
      name,
      spokenKm(context, stop.meters / 1000),
      open ? session.spokenOpen : session.whyClosed,
      if (mark != StationMark.none) session.spokenRidden,
      if (isFrom) session.spokenFrom else if (isTo) session.spokenTo,
    ].join(', ');
    return TapSemantics(
      container: true,
      enabled: open,
      selected: end || passing,
      label: spoken,
      onTap: onTap,
      child: InkWell(
      onTap: onTap,
      child: CustomPaint(
        painter: LineNodePainter(
          above: above,
          aboveWidth: 6,
          below: below,
          belowWidth: 6,
          ring: end || passing || mark != StationMark.none
              ? tokens.lineRidden
              : (open ? tokens.text : tokens.textClosed),
          fill: end || mark == StationMark.stepped ? tokens.lineRidden : tokens.surface,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Row(
            spacing: 10,
            children: [
              const SizedBox(width: lineStemColumn - 10),
              Expanded(
                // 긴 로마자 역 이름은 낱말 가운데서 끊지 않게 줄인다. 역 선택기·노선 상세의 역 줄과 같다 (fitLongWord)
                child: LayoutBuilder(builder: (context, box) => Text.rich(
                  TextSpan(children: [
                    TextSpan(text: name),
                    // 역 선택기와 같이 일본어 이름(다른 언어판)·읽기(일본어판)를 이름 뒤에 작게 단다
                    if (aside case final note?)
                      StationAside.span(note, text.bodySmall?.copyWith(color: open ? tokens.textMuted : tokens.textClosed, fontWeight: FontWeight.w400)),
                  ]),
                  style: fitLongWord(
                    context,
                    name,
                    text.titleMedium?.copyWith(
                      fontWeight: end ? FontWeight.w700 : FontWeight.w500,
                      color: open ? tokens.text : tokens.textClosed,
                    ),
                    box.maxWidth,
                  ),
                )),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 16),
                // 오른쪽 칸은 늘 같은 폭이다. 「출발」·「+N역」이 붙어도 이름 칸이 줄지 않는다.
                // 큰 글자·좁은 폭이라 한 줄에 둘 수 없으면(이름 칸이 절반 아래로 줄면) 고른 표시를 km 위 제 줄에 두고 그 자리를 늘 비워 둔다
                child: Builder(builder: (context) {
                  final room = (MediaQuery.sizeOf(context).width - lineStemColumn - 16) * .5;
                  final pickStyle = text.bodySmall?.copyWith(color: tokens.lineRidden, fontWeight: FontWeight.w700);
                  final pick = end
                      ? Text(isFrom ? session.from : session.to, style: pickStyle)
                      : switch (away) {
                          final count? => Text(session.away(n: count), style: text.bodySmall?.copyWith(color: tokens.textMuted)),
                          _ => null,
                        };
                  final km = Text(
                    (stop.meters / 1000).toStringAsFixed(1),
                    style: text.bodySmall?.copyWith(
                      color: open ? tokens.textMuted : tokens.textClosed,
                      fontFeatures: tabularFigures,
                    ),
                  );
                  if (trailing.width > room) {
                    return ConstrainedBox(
                      constraints: BoxConstraints(minWidth: math.min(math.max(trailing.label, trailing.km), room)),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          pick ??
                              Visibility(
                                visible: false,
                                maintainSize: true,
                                maintainAnimation: true,
                                maintainState: true,
                                child: Text(session.from, style: pickStyle),
                              ),
                          km,
                        ],
                      ),
                    );
                  }
                  return ConstrainedBox(
                    constraints: BoxConstraints(minWidth: trailing.width),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.end,
                      spacing: 10,
                      children: [?pick, km],
                    ),
                  );
                }),
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }
}
