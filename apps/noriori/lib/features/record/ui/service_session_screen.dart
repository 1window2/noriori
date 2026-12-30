import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/date_text.dart';
import '../../../app/shown_name.dart';
import '../../../app/spotlight_provider.dart';
import '../../../app/widgets/marquee_text.dart';
import '../../../app/session_providers.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/app_bar_title.dart';
import '../../../app/widgets/guarded_write.dart';
import '../../../app/widgets/list_reveal.dart';
import '../../../app/widgets/notice_snack.dart';
import '../../../app/widgets/pills.dart';
import '../../../app/widgets/summary_actions.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../i18n/strings.g.dart';
import '../controller/record_list_controller.dart';
import '../controller/record_session_controller.dart' show DraftFailed, DraftReady, DraftUnridable;
import '../controller/service_session_controller.dart';
import 'complete_card.dart';
import 'session_body.dart';
import 'session_date.dart';
import 'session_lines.dart' show StationAside, askLap, sideColumnOf;
import 'session_save_bar.dart' show LapCounter, summaryRoom;
import 'spotlight_button.dart';
import 'stop_row.dart';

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

/// 지도로 떠날 때 뜨는 화면의 상태.
typedef _Left = ({ServiceSessionState state, int? pickedRow, double offset});

class _ServiceSessionScreenState extends ConsumerState<ServiceSessionScreen> with GuardedWrite {
  /// 이 화면의 알림 자리. 화면을 닫으면 그 알림도 함께 사라진다 (13회차 실기기).
  /// 이 State의 context는 알림 자리보다 위라 ScaffoldMessenger.of(context)는 앞 화면의 것을 찾는다. 열쇠로 집는다
  final _messenger = GlobalKey<ScaffoldMessengerState>();

  @override
  ScaffoldMessengerState get noticeMessenger => _messenger.currentState ?? super.noticeMessenger;

  /// 지도에서 돌아왔으면 떠날 때의 상태다. 있으면 계통을 새로 열지 않는다.
  _Left? _left;
  VoidCallback? _release;
  late final _list = ScrollController(initialScrollOffset: _left?.offset ?? 0);
  final _pickedKey = GlobalKey();

  /// 열 때 골라져 있던 출발역의 줄 번호. 그 줄로 목록을 옮긴다
  int? _pickedRow;
  int _lastBuilt = 0;

  @override
  void initState() {
    super.initState();
    if (widget.edit == null) {
      final back = ref.read(spotlightReturnProvider), key = 'service/${widget.serviceId}';
      _left = back.take(key);
      _release = back.keep(key, _leave);
    }
    Future.microtask(_open);
  }

  /// 아직 다 열지 않았으면 떠 둘 것이 없다. 돌아오면 처음부터 연다.
  _Left? _leave() {
    final state = ref.read(serviceSessionProvider);
    if (state.service == null) return null;
    return (state: state, pickedRow: _pickedRow, offset: _list.hasClients ? _list.offset : 0);
  }

  /// 이 계통을 지도에 비춘다. 기준역은 고른 출발역이 아니라 이 화면을 연 역이다.
  void _showOnMap() {
    final raw = ref.read(serviceSessionProvider).dateInput;
    openSpotlight(
      context,
      ref,
      MapSpotlightTarget(
        ref: SpotService(widget.serviceId),
        day: raw == null ? null : ref.read(networkProvider).rideDate(DateSpan.parse(raw)),
        anchorNodeId: widget.fromNode,
        recordable: false,
      ),
    );
  }

  @override
  void dispose() {
    _release?.call();
    _list.dispose();
    super.dispose();
  }

  /// 이 판에 없는 운행 계통이거나(낡은 링크) 읽지 못하면 빈 화면에 머물지 않고 돌아간다. 읽지 못한 것은 앞 화면에 알린다.
  Future<void> _open() async {
    if (!mounted) return;
    if (_left case final left?) {
      setState(() => _pickedRow = left.pickedRow);
      return ref.read(serviceSessionProvider.notifier).restoreSnapshot(left.state);
    }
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
    final result = await askRideDate(context, ref, current);
    if (result == null || !mounted) return;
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
    if (!state.selects(stop)) {
      showNotice(noticeMessenger, context.t.train.noWay);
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
    final wide = appBarTitleWidth(context, extra: NavigationToolbar.kMiddleSpacing * 2 + 8);
    final onMap = widget.edit != null
        ? null
        : SpotlightButton(
            key: const ValueKey('service-map'),
            label: switch (state.names[widget.fromNode]) {
              final station? => context.t.spotlight.mapFrom(station: station),
              null => null,
            },
            onPressed: state.service == null ? null : _showOnMap,
          );
    // 날짜 칩까지 두고 이름이 몇 글자 남을 때만 머리글에 둔다. 좁으면 목록 위 줄의 오른쪽 끝이다
    final mapFits = onMap != null && SpotlightButton.fits(context, wide - SessionDateChip.widthOf(context, dateChip));
    final titleRoom = wide - (mapFits ? SpotlightButton.side : 0);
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
          if (mapFits) onMap,
          SessionDateChip(label: dateChip, shown: chipFits || !known || raw == today ? null : dateText(context.t, raw), onTap: () => _editDate(raw)),
          const SizedBox(width: 8),
        ],
      ),
      body: SessionBody(
        chrome: [
          // 새 기록의 기본 탑승일이 막차 기준 전날이면 한 줄로 알린다. 기록 수정은 저장된 날짜라 알리지 않는다 (DESIGN §8.0)
          if (widget.edit == null) LastTrainDayNote(dateInput: raw, padding: const EdgeInsets.fromLTRB(16, 8, 16, 0)),
          if (onMap != null && !mapFits) SpotlightButtonRow(button: onMap),
          if (state.open.isEmpty && stops.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: NoticeText(t.none, style: text.bodySmall),
            ),
        ],
        // 되돌린 상태가 오기 전에 빈 목록을 그리면 굴린 자리가 맨 위로 돌아간다
        list: _left != null && stops.isEmpty ? const SizedBox.expand() : ListView.builder(
              controller: _list,
              itemCount: stops.length,
              itemBuilder: (context, index) {
                _lastBuilt = index;
                final stop = stops[index];
                final name = state.nameOf(stop.node);
                return PickStopRow(
                  key: index == _pickedRow ? _pickedKey : null,
                  meters: stop.meters,
                  name: name,
                  aside: StationAside.of(name: name, japanese: state.japanese[stop.node], reading: state.readings[stop.node]),
                  trailing: trailing,
                  open: state.open.contains(stop.node),
                  selectable: state.open.contains(stop.node) && state.selects(stop),
                  isFrom: stop.index == state.from?.index,
                  isTo: stop.index == state.to?.index,
                  mark: marks.of(network, stop.node),
                  passing: state.passes(index),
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
                              : () => guarded(widget.edit == null ? _save : _commit, failed: session.saveFailed),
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
