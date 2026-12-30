import 'dart:async' show unawaited;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/date_text.dart';
import '../../../app/session_providers.dart';
import '../../../app/shown_name.dart';
import '../../../app/spotlight_provider.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/theme/tokens.dart' show NoticeTone;
import '../../../app/widgets/app_bar_title.dart';
import '../../../app/widgets/guarded_write.dart';
import '../../../app/widgets/list_reveal.dart';
import '../../../app/widgets/marquee_text.dart';
import '../../../app/widgets/notice_snack.dart';
import '../../../app/widgets/pills.dart';
import '../../../app/widgets/summary_actions.dart';
import '../../../app/widgets/tap_semantics.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../i18n/strings.g.dart';
import '../controller/journey_display.dart' show sameNamedProvider;
import '../controller/record_list_controller.dart';
import '../controller/record_session_controller.dart' show DraftFailed, DraftReady, DraftUnridable;
import '../controller/service_session_controller.dart' show ServiceSaved, ServiceUnridable;
import '../controller/train_session_controller.dart';
import 'complete_card.dart';
import 'hue_fade.dart';
import 'line_mark.dart' show routeNeutral;
import 'route_strip.dart';
import 'session_body.dart';
import 'session_date.dart';
import 'session_lines.dart' show StationAside, sideColumnOf, spokenKm;
import 'session_save_bar.dart' show summaryRoom;
import 'spotlight_button.dart';
import 'stop_row.dart';

/// 열차로 기록 (`/train/:id`, DESIGN §2.13·§8.5). 열차의 정차역에서 두 역을 고르고, 법적 노선으로 나눈 구간을 기록 하나로 저장한다.
///
/// [edit]를 주면 기록 수정의 구간 변경이다. 부른 쪽이 `trainSessionProvider`를 제 ProviderScope로 덮어 연다.
/// 저장된 구간을 미리 고르고, 단추는 「적용」이며 고른 구간([DraftReady])을 돌려주며 닫는다.
class TrainSessionScreen extends ConsumerStatefulWidget {
  const TrainSessionScreen({super.key, required this.trainId, this.fromNode, this.edit});

  final String trainId;

  /// 출발역으로 골라 둘 역(노드 ID). 역 상세에서 열 때 준다.
  final String? fromNode;
  final TrainEditSeed? edit;

  @override
  ConsumerState<TrainSessionScreen> createState() => _TrainSessionScreenState();
}

/// 지도로 떠날 때 뜨는 화면의 상태.
typedef _Left = ({TrainSessionState state, int? pickedRow, bool expanded, double offset});

class _TrainSessionScreenState extends ConsumerState<TrainSessionScreen> with GuardedWrite {
  /// 이 화면의 알림 자리. 화면을 닫으면 그 알림도 함께 사라진다(운행 계통 입력과 같다).
  final _messenger = GlobalKey<ScaffoldMessengerState>();

  @override
  ScaffoldMessengerState get noticeMessenger => _messenger.currentState ?? super.noticeMessenger;

  /// 지도에서 돌아왔으면 떠날 때의 상태다. 있으면 열차를 새로 열지 않는다.
  _Left? _left;
  VoidCallback? _release;
  late final _list = ScrollController(initialScrollOffset: _left?.offset ?? 0);
  final _pickedKey = GlobalKey();

  /// 열 때 골라져 있던 출발역의 줄. 그 줄로 목록을 옮긴다
  int? _pickedRow;
  int _lastBuilt = 0;

  /// 노선마다의 거리를 펼쳤다.
  bool _expanded = false;

  @override
  void initState() {
    super.initState();
    if (widget.edit == null) {
      final back = ref.read(spotlightReturnProvider), key = 'train/${widget.trainId}';
      _left = back.take(key);
      _release = back.keep(key, _leave);
    }
    Future.microtask(_open);
  }

  /// 아직 다 열지 않았으면 떠 둘 것이 없다. 돌아오면 처음부터 연다.
  _Left? _leave() {
    final state = ref.read(trainSessionProvider);
    if (state.train == null) return null;
    return (state: state, pickedRow: _pickedRow, expanded: _expanded, offset: _list.hasClients ? _list.offset : 0);
  }

  /// 이 열차를 지도에 비춘다. 기준역은 고른 출발역이 아니라 이 화면을 연 역이다.
  void _showOnMap() {
    final state = ref.read(trainSessionProvider), raw = state.dateInput;
    openSpotlight(
      context,
      ref,
      MapSpotlightTarget(
        ref: SpotTrain(widget.trainId, branchIndex: state.branches.length > 1 ? state.branch : null),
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

  /// 이 판에 없는 열차이거나(낡은 링크) 읽지 못하면 돌아간다. 읽지 못한 것은 앞 화면에 알린다.
  Future<void> _open() async {
    if (!mounted) return;
    if (_left case final left?) {
      setState(() {
        _pickedRow = left.pickedRow;
        _expanded = left.expanded;
      });
      return ref.read(trainSessionProvider.notifier).restoreSnapshot(left.state);
    }
    var found = false;
    await guardWrite(super.noticeMessenger, () async {
      final controller = ref.read(trainSessionProvider.notifier);
      found = await switch (widget.edit) {
        final seed? => controller.openForEdit(widget.trainId, seed),
        null => controller.open(widget.trainId, fromNode: widget.fromNode),
      };
    }, failed: context.t.app.loadFailed);
    if (!mounted) return;
    if (!found) return context.pop();
    final row = ref.read(trainSessionProvider).from;
    if (row == null) return;
    setState(() => _pickedRow = row);
    await revealRow(scroll: _list, rowKey: _pickedKey, target: row, lastBuilt: () => _lastBuilt, alive: () => mounted);
  }

  Future<void> _editDate(String? current) async {
    final result = await askRideDate(context, ref, current);
    if (result == null || !mounted) return;
    final refused = ref.read(trainSessionProvider.notifier).setDate(result.value);
    if (refused && mounted) await showUnridable(context, context.t.session.unridableDate);
  }

  void _tap(int row) {
    final t = context.t;
    final why = switch (ref.read(trainSessionProvider.notifier).tap(row)) {
      TrainTap.done => null,
      TrainTap.closed => t.session.whyClosed,
      TrainTap.alightOnly => t.train.cannotBoard,
      TrainTap.boardOnly => t.train.cannotAlight,
      TrainTap.noWay => t.train.noWay,
    };
    if (why != null) showNotice(noticeMessenger, why);
  }

  Future<void> _save() async {
    final failed = context.t.session.saveFailed;
    final messenger = noticeMessenger;
    final router = GoRouter.of(context);
    final commands = ref.read(recordCommandsProvider);
    final outcome = await ref.read(trainSessionProvider.notifier).save();
    if (!mounted) return;
    if (outcome is ServiceUnridable) return showUnridable(context, context.t.session.unridableSave);
    if (outcome is! ServiceSaved) {
      showNotice(messenger, failed);
      return;
    }
    await showSavedRide(context, super.noticeMessenger, outcome.ticket, outcome.change, commands);
    if (mounted) router.pop();
  }

  /// 기록 수정의 「적용」. 저장하지 않고 고른 구간을 돌려주며 닫는다.
  Future<void> _commit() async {
    final outcome = await ref.read(trainSessionProvider.notifier).draft();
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
    final state = ref.watch(trainSessionProvider);
    final controller = ref.read(trainSessionProvider.notifier);
    final session = context.t.session;
    final t = context.t.train;
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final raw = state.dateInput;
    final today = ref.watch(todayProvider);
    // 저장이 오르는 완주율을 이 값으로 미리 센다
    ref.listen(unitHitsProvider, (_, _) {});
    final network = ref.watch(networkProvider);
    final known = raw != null && network.rideDate(DateSpan.parse(raw)) != null;
    final dateChip = !known
        ? session.dateUnknown
        : raw == today
            ? session.today
            : rideDateText(context, raw, today);
    final wide = appBarTitleWidth(context, extra: NavigationToolbar.kMiddleSpacing * 2 + 8);
    final onMap = widget.edit != null
        ? null
        : SpotlightButton(
            key: const ValueKey('train-map'),
            label: switch (state.names[widget.fromNode]) {
              final station? => context.t.spotlight.mapFrom(station: station),
              null => null,
            },
            onPressed: state.train == null ? null : _showOnMap,
          );
    // 날짜 칩까지 두고 이름이 몇 글자 남을 때만 머리글에 둔다. 좁으면 목록 위 줄의 오른쪽 끝이다
    final mapFits = onMap != null && SpotlightButton.fits(context, wide - SessionDateChip.widthOf(context, dateChip));
    final titleRoom = wide - (mapFits ? SpotlightButton.side : 0);
    final chipFits = titleRoom - SessionDateChip.widthOf(context, dateChip) >= SessionDateChip.minTitle(context);
    // 칩과 이름의 앞 글자 곁에 종별 표시를 둘 자리가 없으면(폭 320의 영어) 둘째 줄 맨 앞에 적는다
    final tagRoom = titleRoom + (chipFits ? 0 : NavigationToolbar.kMiddleSpacing * 2) - SessionDateChip.widthOf(context, chipFits || !known ? dateChip : dateText(context.t, raw));
    final tag = state.tag;
    final subtitle = controller.subtitleOf(ref.watch(nameBookProvider));
    final tagFits = tag == null || textWidth(context, tag, text.labelSmall?.copyWith(fontWeight: FontWeight.w700)) + 16 <= tagRoom - MediaQuery.textScalerOf(context).scale(48);
    final rows = state.rows;
    final editing = widget.edit?.editingRideId;
    final marks = editing == null ? ref.watch(stationMarksProvider) : ref.watch(stationMarksExcludingProvider(editing));
    final ridden = (editing == null ? ref.watch(riddenEdgesProvider) : ref.watch(riddenEdgesExcludingProvider(editing))).value ?? const <int>{};
    final down = state.down;
    final lo = down == null ? 0 : math.min(state.from!, state.to!), hi = down == null ? -1 : math.max(state.from!, state.to!);

    final rail = state.rail;

    // 줄기 칸의 칠하기는 역 선택기·운행 계통 입력과 같은 차례다 (DESIGN §8.0.1)
    Color? stem(int gap) {
      if (gap < 0 || gap >= rows.length - 1) return null;
      if (rail.contains(gap)) return tokens.lineRidden;
      final edges = gap < state.gapEdges.length ? state.gapEdges[gap] : const <int>{};
      if (edges.isNotEmpty && edges.every(ridden.contains)) return tokens.lineRiddenSoft;
      return state.open.contains(gap) && state.open.contains(gap + 1) ? tokens.text : tokens.selectorGone;
    }

    // 고를 수 있는 줄인가: 그날 영업하고, 출발역을 골랐으면 그 방향의 열차로 갈 수 있고, 두 역을 골랐으면 고른 길이 지나며 건너뛰지 않는 역이다
    bool lively(int row) {
      if (!state.open.contains(row)) return false;
      if (state.from == null || row == state.from) return true;
      if (state.to == null) return state.reaches(row);
      return state.choice == null || row <= lo || row >= hi || state.stops.contains(row);
    }

    final maxKm = rows.fold('0.0', (longest, row) {
      final label = row.meters == null ? '' : (row.meters! / 1000).toStringAsFixed(1);
      return label.length > longest.length ? label : longest;
    });
    final trailing = sideColumnOf(
      context,
      labels: [session.from, session.to, session.away(n: math.max(99, rows.length))],
      labelStyle: text.bodySmall?.copyWith(fontWeight: FontWeight.w700),
      maxKm: maxKm,
      kmStyle: text.bodySmall?.copyWith(fontFeatures: tabularFigures),
    );
    final whole = state.from == null ? controller.whole : null;
    final from = state.from, to = state.to;
    final muted = text.bodySmall?.copyWith(color: tokens.textMuted);
    // 그날 다니지 않는 열차는 저장을 막고, 확실하지 않으면 막지 않고 저장 바 위에 남겨 둔다
    final blocked = switch (state.note) {
      TrainDateNote.beforeStart => t.beforeStart,
      TrainDateNote.betweenEditions => t.betweenEditions,
      TrainDateNote.afterEnd => t.afterEnd,
      _ => null,
    };
    final unsure = switch (state.note) {
      TrainDateNote.beforeConfirmed => t.beforeConfirmed,
      TrainDateNote.maybe || TrainDateNote.startUnknown => t.maybeRunning,
      _ => null,
    };

    final branches = state.branches.length < 2
        ? null
        : FilterPillRow(
            key: const ValueKey('train-branches'),
            pills: [
              for (final (i, branch) in state.branches.indexed)
                FilterPill(
                  label: '${nameIn(state.names, branch.rows.first.node)}–${nameIn(state.names, branch.rows.last.node)}',
                  selected: i == state.branch,
                  onTap: () => controller.showBranch(i),
                ),
            ],
          );

    // 저장 막대에서 요약·취소·저장 단추 위에 놓이는 것들
    final extras = <Widget>[
      if (unsure != null) _DateBand(key: const ValueKey('train-date-note'), text: unsure, tone: tokens.noticeSuspended, inset: EdgeInsets.zero),
      // 그날 다니지 않는다는 띠가 위에 있으면 날짜부터 고쳐야 하므로, 구간을 다시 고르라는 말은 겹쳐 적지 않는다
      if (state.notice case final notice? when blocked == null)
        _DateBand(key: const ValueKey('train-notice'), text: notice, tone: tokens.noticeSuspended, inset: EdgeInsets.zero),
      if (whole != null)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: FilterPill(key: const ValueKey('train-whole'), label: t.fullRoute, selected: false, onTap: controller.pickWhole),
        ),
      if (state.choices.length > 1)
        Wrap(
          key: const ValueKey('train-ways'),
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final (i, choice) in state.choices.indexed)
              FilterPill(
                label: [?choice.via, '${kmLabelOf(choice.way.meters, estimated: controller.estimatedWay(choice.way))} km'].join(' · '),
                selected: i == state.chosen,
                onTap: () => controller.choose(i),
              ),
          ],
        ),
      if (state.choice != null) ...[
        _RouteSummary(state: state, expanded: _expanded, onToggle: () => setState(() => _expanded = !_expanded)),
        if (state.missed.isNotEmpty)
          NamesText(
            key: const ValueKey('train-missed'),
            t.missed(lines: [for (final gap in state.missed) t.missedLine(line: nameIn(state.lines, gap.lineId), km: kmLabel(gap.meters))].join(' · ')),
            style: text.bodySmall?.copyWith(color: tokens.noticeSuspended.title),
          ),
      ],
    ];

    return ScaffoldMessenger(
      key: _messenger,
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                spacing: 6,
                children: [
                  Flexible(child: MarqueeText(state.title)),
                  if (tag != null && tagFits) KindTag(tag),
                ],
              ),
              if ([if (!tagFits) tag, if (subtitle.isNotEmpty) subtitle] case final sub when sub.isNotEmpty) MarqueeText(sub.join(' · '), style: muted),
            ],
          ),
          titleSpacing: chipFits ? null : 0,
          actions: [
            if (mapFits) onMap,
            SessionDateChip(label: dateChip, shown: chipFits || !known || raw == today ? null : dateText(context.t, raw), onTap: () => _editDate(raw)),
            const SizedBox(width: 8),
          ],
        ),
        body: SessionBody(
          chrome: [
            if (widget.edit == null) LastTrainDayNote(dateInput: raw, padding: const EdgeInsets.fromLTRB(16, 8, 16, 0)),
            if (onMap != null && !mapFits) SpotlightButtonRow(button: onMap, beside: branches) else ?branches,
            if (blocked != null) _DateBand(key: const ValueKey('train-date-blocked'), text: blocked, tone: tokens.noticeClosed),
            if (state.train != null)
              for (final (key, note) in [('train-stops-unknown', state.stopsKnown ? null : t.stopsUnknown), ('train-none', rows.isEmpty || state.open.isEmpty ? t.none : null)])
                if (note != null)
                  Padding(
                    key: ValueKey(key),
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                    child: NoticeText(note, style: muted),
                  ),
          ],
          // 되돌린 상태가 오기 전에 빈 목록을 그리면 굴린 자리가 맨 위로 돌아간다
          list: _left != null && rows.isEmpty ? const SizedBox.expand() : ListView.builder(
            controller: _list,
            itemCount: rows.isEmpty ? 0 : rows.length + (widget.edit == null ? 1 : 0),
            itemBuilder: (context, index) {
              if (index == rows.length) return _Elsewhere(from: from == null ? null : rows[from].node, to: to == null ? null : rows[to].node, date: raw);
              _lastBuilt = index;
              final row = rows[index];
              final name = state.nameOf(index);
              return PickStopRow(
                key: index == _pickedRow ? _pickedKey : ValueKey('train-stop-$index-${row.node}'),
                meters: row.meters,
                name: name,
                tag: switch (state.useAt(index)) {
                  TrainStopUse.partial => t.partial,
                  TrainStopUse.boardOnly => t.boardOnly,
                  TrainStopUse.alightOnly => t.alightOnly,
                  _ => null,
                },
                aside: StationAside.of(name: name, japanese: state.japanese[row.node], reading: state.readings[row.node]),
                trailing: trailing,
                open: state.open.contains(index),
                selectable: lively(index),
                isFrom: index == from,
                isTo: index == to,
                mark: marks.of(network, row.node),
                passing: state.choice != null && index > lo && index < hi && state.stops.contains(index),
                skipped: state.choice != null && index > lo && index < hi && !state.stops.contains(index),
                away: state.stopsAway(index),
                above: stem(index - 1),
                below: stem(index),
                onTap: () => _tap(index),
              );
            },
          ),
        ),
        bottomNavigationBar: Container(
          decoration: BoxDecoration(color: tokens.paper, border: Border(top: BorderSide(color: tokens.hairline))),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 16, 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 4,
                children: [
                  // 알림·길·노선마다의 거리는 이 안에서만 굴린다. 무엇이 겹쳐 떠도 역 목록과 요약·저장 단추의 자리가 남는다
                  if (extras.isNotEmpty)
                    ConstrainedBox(
                      key: const ValueKey('train-route-room'),
                      // 지도 단추만의 줄이 목록 위에 있으면 그만큼 덜 차지한다. 낮은 화면에서도 역이 두 줄은 보인다
                      constraints: BoxConstraints(
                        maxHeight: MediaQuery.sizeOf(context).height * .3 - (onMap != null && !mapFits && branches == null ? SpotlightButton.side : 0),
                      ),
                      child: SingleChildScrollView(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 4, children: extras),
                      ),
                    ),
                  SummaryActions(
                    actionSpacing: 4,
                    minSummary: summaryRoom(context, picked: to != null),
                    summary: NoWidowText(
                      switch ((from, to, state.meters)) {
                        (null, _, _) => session.pickFrom,
                        (final a?, null, _) => session.leaving(name: state.nameOf(a)),
                        (final a?, final b?, final meters?) => [
                            session.summary(from: state.nameOf(a), to: state.nameOf(b), km: kmLabelOf(meters, estimated: controller.kmEstimated)),
                            // 상·하행의 선로가 다른 열차만 경유지를 적는다. 길을 고른 것이면 위의 칩에 있다
                            if (state.choices.length == 1) ?state.choice?.via,
                          ].join(' · '),
                        (final a?, final b?, null) when state.asksWay => '${state.nameOf(a)} → ${state.nameOf(b)}',
                        _ => session.noPath,
                      },
                      style: text.labelLarge,
                    ),
                    actions: [
                      if (from != null) TextButton(style: SummaryActions.compactText, onPressed: controller.clear, child: Text(session.cancel)),
                      FilledButton(
                        key: const ValueKey('train-save'),
                        onPressed: state.legs == null || state.blocked || writing
                            ? null
                            : () => guarded(widget.edit == null ? _save : _commit, failed: context.t.session.saveFailed),
                        child: Text(state.asksWay
                            ? t.chooseRoute
                            : widget.edit != null
                                ? context.t.editRide.apply
                                : saveLabel(context, raw, today)),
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

/// 날짜와 열차의 사이를 알리는 띠. 저장 바나 역 목록 위에 붙어 있어 사라지지 않는다.
class _DateBand extends StatelessWidget {
  const _DateBand({super.key, required this.text, required this.tone, this.inset = const EdgeInsets.fromLTRB(16, 8, 16, 4)});

  final String text;
  final NoticeTone tone;
  final EdgeInsets inset;

  @override
  Widget build(BuildContext context) => Padding(
        padding: inset,
        child: Semantics(
          container: true,
          liveRegion: true,
          child: DecoratedBox(
            decoration: BoxDecoration(color: tone.box, borderRadius: BorderRadius.circular(8)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: NoticeText(text, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: tone.title, fontWeight: FontWeight.w700)),
            ),
          ),
        ),
      );
}

/// 고른 구간의 요약: 노선 색 띠와 「노선 n · 같은 열차로 직통」(노선이 하나면 「노선 1」). 누르면 노선마다 한 줄씩 거리를 펼치고, 연결선·지선은 그 줄의
/// 덧말로 적는다.
class _RouteSummary extends ConsumerWidget {
  const _RouteSummary({required this.state, required this.expanded, required this.onToggle});

  final TrainSessionState state;
  final bool expanded;
  final VoidCallback onToggle;

  /// 노선 [line] 줄의 덧말: 달린 지선의 이름과 거리. 노선 전부를 지선 하나로 달렸으면 거리는 옆에 있으므로 이름만이다. 노선과 이름이 같은 지선은 적지 않는다.
  static String? _branches(Map<String, String> routes, String line, LineShare share) {
    final named = [
      for (final branch in share.branches)
        if (routes[branch.routeId] case final name? when name != line) branch.meters == share.meters ? name : '$name ${kmLabel(branch.meters)} km',
    ];
    return named.isEmpty ? null : named.join(' · ');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.train;
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final legs = state.legs!;
    final journey = storedJourney(ref.watch(networkProvider), legs, date: state.dateInput, seams: false);
    final marks = legMarks(
      ref.watch(networkProvider),
      journey,
      const [],
      alighted: List.filled(legs.length - 1, false),
      marks: ref.watch(routeMarksProvider).value,
      sameNamed: ref.watch(sameNamedProvider).value ?? SameNames.none,
    );
    // 노선마다의 거리. 본선이 아닌 선로(우메다 화물선, 나카가와 단락선)는 그 노선의 덧말이라 줄 수가 「노선 n」과 같다
    final routes = ref.watch(nameBookOnProvider(journey.day?.lo)).routes;
    final parts = [
      for (final share in lineShares(ref.watch(networkProvider), journey))
        (name: nameIn(state.lines, share.lineId), meters: share.meters, sub: _branches(routes, nameIn(state.lines, share.lineId), share)),
    ];
    // 노선이 하나면 이어 달린다는 말이 뜻이 없다
    final label = parts.length == 1 ? t.oneLine : t.through(n: parts.length);
    final muted = text.bodySmall?.copyWith(color: tokens.textMuted);
    return TapSemantics(
      container: true,
      expanded: expanded,
      label: [
        label,
        if (expanded) for (final part in parts) ...['${part.name} ${spokenKm(context, part.meters / 1000)}', ?part.sub],
      ].join(', '),
      onTap: onToggle,
      child: InkWell(
        key: const ValueKey('train-route'),
        onTap: onToggle,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 6,
            children: [
              RouteStrip(
                height: 8,
                pieces: [for (final (k, mark) in marks.indexed) StripPiece(hueBands(mark.stretches.hues, routeNeutral(context, k)))],
                cuts: List.filled(marks.length - 1, StripCut.through),
              ),
              Row(
                children: [
                  Expanded(child: NoWidowText(label, style: muted)),
                  Icon(expanded ? Icons.expand_more : Icons.expand_less, size: 20, color: tokens.textMuted),
                ],
              ),
              if (expanded)
                for (final part in parts)
                  Row(
                    spacing: 12,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            NamesText(part.name, style: text.bodySmall),
                            if (part.sub case final sub?) NamesText(sub, style: text.labelSmall?.copyWith(color: tokens.textMuted)),
                          ],
                        ),
                      ),
                      Text('${kmLabel(part.meters)} km', style: muted?.copyWith(fontFeatures: tabularFigures)),
                    ],
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 목록 맨 아래의 출구: 이 열차가 서지 않는 역에서 타거나 내렸으면 여러 노선 한 번에 기록으로 간다. 고른 역과 탑승일은 가져간다.
class _Elsewhere extends StatelessWidget {
  const _Elsewhere({required this.from, required this.to, required this.date});

  final String? from;
  final String? to;

  /// 고른 탑승일. 날짜 모름이면 null이고, 받는 화면에도 날짜 모름으로 연다.
  final String? date;

  @override
  Widget build(BuildContext context) => ListTile(
        key: const ValueKey('train-elsewhere'),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
        title: NamesText(context.t.train.elsewhere, style: Theme.of(context).textTheme.bodyMedium),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => unawaited(context.push(
          Uri(path: '/journey', queryParameters: {'from': ?from, 'to': ?to, 'date': date ?? ''}).toString(),
        )),
      );
}
