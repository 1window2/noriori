import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/date_text.dart';
import '../../../app/session_providers.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/guarded_write.dart';
import '../../../app/widgets/undo_snack.dart';
import '../../../i18n/strings.g.dart';
import '../controller/journey_controller.dart';
import '../controller/journey_display.dart';
import '../controller/line_search_controller.dart';
import '../controller/record_list_controller.dart' show nodeNamesOnProvider;
import 'journey_choice_sheet.dart';
import 'journey_detail.dart';
import 'line_mark.dart';
import 'route_figure.dart';
import 'route_strip.dart';
import 'session_date.dart';

typedef _Station = ({String node, String name});

/// 여러 노선 한 번에 기록. 환승이 많은 여행을 노선마다 따로 넣지 않게 한다.
///
/// 1.1.0 후보 표시 (docs/research/v1.1.0-candidate-display.md·v1.1.0-display-impl.md):
/// - 입력 아래 「경로」 줄(첫 노선 이름 · km, `i/n ›`)과, 갈림이 있으면 경로 그림 입구(미니 띠). 후보가 하나면 화살표·입구·시트가 없다.
/// - 상세는 역마다 한 줄 세로 노선도이고, 「기록하기」는 화면 아래에 붙박는다.
/// - 경로 그림에서 지금 경로의 갈래를 다시 누르면 선택 해제(「경로 미선택」), 후보 밖 조합은 검증하는 동안 저장을 막는다.
class JourneyScreen extends ConsumerStatefulWidget {
  const JourneyScreen({
    super.key,
    @visibleForTesting this.initialFrom,
    @visibleForTesting this.initialTo,
    @visibleForTesting this.initialVia = const [],
  });

  /// 처음부터 고른 출발역·도착역·경유역. 시험이 역 찾기 대화상자를 거치지 않고 경로 화면을 연다.
  final ({String node, String name})? initialFrom;
  final ({String node, String name})? initialTo;
  final List<({String node, String name})> initialVia;

  @override
  ConsumerState<JourneyScreen> createState() => _JourneyScreenState();
}

class _JourneyScreenState extends ConsumerState<JourneyScreen> with GuardedWrite {
  late _Station? _from = widget.initialFrom;
  late _Station? _to = widget.initialTo;

  /// 경유역(넣은 차례)과 경유마다의 「여기서 갈아탐」 (v1.1.0 경로 후보 설계 §2)
  late final _via = <_Station>[...widget.initialVia];
  late final _viaChange = [for (final _ in widget.initialVia) false];

  /// 기본 탑승일은 04:00에 바뀐다(막차 기준, DESIGN §8.0)
  late String? _date = ref.read(rideDefaultDateProvider);

  /// 사용자가 바꾼 경계 스위치. 열쇠는 (앞 구간 끝, 뒤 구간 처음, 앞 계통, 뒤 계통)이다. 질의가 바뀌어 경로가 다시 나오면
  /// 고른 후보에 있는 열쇠만 이어 쓰고 나머지는 버린다. 후보를 바꿀 때는 지우지 않는다 (v1.1.0 설계 §3.4, 경로 후보 설계 §3.4)
  final _alight = <_BoundaryKey, bool>{};

  /// 계통 고르기가 이웃을 묶으며 바꾼 경계(사용자가 직접 바꾼 값으로 세지 않음, v1.1.0-candidate-display.md §6.3). 사용자 값이 앞선다.
  final _bound = <_BoundaryKey, bool>{};

  /// 후보(칸 열)마다 구간별로 고른 표시용 운행 계통. 「정하지 않음」은 null이다.
  final _services = <String, List<String?>>{};

  /// 후보 고르기 상태(시트·상세가 함께 봄).
  final _route = RoutePick();

  /// [_alight]를 마지막으로 정리한 질의
  JourneyQuery? _tidied;

  /// 마지막으로 그린 질의(바뀌면 선택 해제·검증·알림을 비움)
  JourneyQuery? _shown;

  @override
  void initState() {
    super.initState();
    _route.addListener(_routeChanged);
  }

  void _routeChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _route
      ..removeListener(_routeChanged)
      ..dispose();
    super.dispose();
  }

  Future<_Station?> _ask() => showDialog<_Station>(
        context: context,
        useSafeArea: false,
        builder: (context) => _StationPicker(date: _date),
      );

  Future<void> _pick(bool start) async {
    final picked = await _ask();
    if (picked == null) return;
    final network = ref.read(networkProvider);
    setState(() {
      start ? _from = picked : _to = picked;
      // 출발·도착을 바꿔 경유와 겹치면 그 경유를 지운다
      for (var i = _via.length - 1; i >= 0; i--) {
        if (network.sameStation(_via[i].node, picked.node)) {
          _via.removeAt(i);
          _viaChange.removeAt(i);
        }
      }
    });
  }

  /// 경유역을 더한다. [replace]면(이미 가득) 마지막 경유역을 바꾼다.
  Future<void> _addVia({bool replace = false}) async {
    final messenger = ScaffoldMessenger.of(context);
    final same = context.t.journey.viaSame;
    final picked = await _ask();
    if (picked == null || !mounted) return;
    final network = ref.read(networkProvider);
    final taken = [?_from, ?_to, for (final (i, via) in _via.indexed) if (!(replace && i == _via.length - 1)) via];
    if (taken.any((station) => network.sameStation(station.node, picked.node))) {
      messenger.showSnackBar(SnackBar(content: Text(same)));
      return;
    }
    setState(() {
      if (replace && _via.isNotEmpty) {
        _via[_via.length - 1] = picked;
      } else {
        _via.add(picked);
        _viaChange.add(false);
      }
    });
  }

  Future<void> _editDate() async {
    final result = await showDialog<DateAnswer>(
      context: context,
      builder: (context) => SessionDateDialog(current: _date, today: ref.read(todayProvider), firstYear: ref.read(floorYearProvider), allowFuture: true),
    );
    if (result != null) setState(() => _date = result.value);
  }

  Future<void> _save(Journey journey, List<bool> alight, List<String?> services) async {
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final t = context.t;
    final commands = ref.read(journeyCommandsProvider);
    // 여정 제목은 첫 구간 출발·끝 구간 도착의 그날 이름이다
    final labels = await ref.read(legLabelsProvider(journey).future);
    final change = await commands.save(journey,
        title: '${labels.first.from} → ${labels.last.to}', date: _date, alight: alight, services: services);
    if (change == null) {
      if (mounted) await showUnridable(context, t.session.unridableSave);
      return;
    }
    if (mounted) router.go('/record');
    showUndoSnack(
      messenger,
      message: t.journey.saved(n: change.after.whereType<Ride>().length),
      undoLabel: t.record.undo,
      onUndo: () => commands.undo(change),
    );
  }

  /// 후보 시트를 연다. [expand]면 경로 그림을 펼친 채로, [highlight]는 강조할 후보(「다른 경로 n」).
  Future<void> _openChoices(JourneyQuery query, {bool expand = false, Set<int> highlight = const {}}) async {
    if (expand) _route.expanded = true;
    _route.highlight = highlight;
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (context) => JourneyChoiceSheet(
        query: query,
        pick: _route,
        viaFull: _via.length >= maxVia,
        onBranch: (display, branch) => _tapBranch(query, display, branch),
      ),
    );
    if (!mounted) return;
    _route
      ..highlight = const {}
      ..notice = null;
    setState(() {});
    if (picked == viaPickResult) await _addVia(replace: _via.length >= maxVia);
  }

  /// 경로 그림의 갈래를 눌렀다 (v1.1.0-candidate-display.md §3·§5).
  Future<void> _tapBranch(JourneyQuery query, JourneyDisplay display, int branch) async {
    if (_route.pending) return;
    final t = context.t.journey;
    final current = _route.currentIn(display);
    String rangesOf(int? before, int after) => [
          for (final r in display.tree.changedRanges(before, after, tapped: branch))
            t.span(a: display.nameOf(r.from), b: display.nameOf(r.to)),
        ].join(t.listSep);
    switch (display.tree.tap(current, branch)) {
      case RouteTapClear():
        _route.clear();
      case RouteTapCandidate(:final candidate):
        final ranges = rangesOf(current, candidate);
        _route.choose(display.choices[candidate].journey.pathKey, reveal: true);
        if (ranges.isNotEmpty) _route.show(RouteNotice(t.alsoChanged(ranges: ranges)));
      case RouteTapCombo(:final steps, :final fallback):
        final first = display.first;
        if (first == null) return;
        _route.setPending(true);
        final answer = await ref.read(comboVerifierProvider)(query, steps, first);
        if (!mounted) return;
        _route.setPending(false);
        final journey = answer?.check.journey;
        if (answer != null && journey != null) {
          ref.read(journeyCombosProvider(query).notifier).add((journey: journey, calls: answer.calls));
          // 목록 끝에 붙는다(이미 있던 칸 열이면 그 자리)
          final at = display.indexOf(journey);
          _route.choose(journey.pathKey, reveal: true);
          _route.show(RouteNotice(t.comboAdded(n: (at < 0 ? display.choices.length : at) + 1)));
        } else {
          final ranges = rangesOf(current, fallback);
          _route.choose(display.choices[fallback].journey.pathKey, reveal: true);
          _route.show(RouteNotice(t.comboFallback(n: fallback + 1), ranges.isEmpty ? null : t.alsoChanged(ranges: ranges)));
        }
    }
  }

  /// 겹치는 구간의 운행 계통 고르기 (v1.1.0-candidate-display.md §6).
  Future<void> _openService(
    Journey journey,
    int leg,
    List<BoundaryCall> calls,
    List<bool> alight,
    List<String?> picks,
    Set<int> touched,
    List<({String line, String from, String to})> labels,
  ) async {
    final t = context.t.journey;
    final messenger = ScaffoldMessenger.of(context);
    final network = ref.read(networkProvider);
    final marks = ref.read(routeMarksProvider).value ?? RouteMarks.empty;
    final sameNamed = ref.read(sameNamedProvider).value ?? const <String, String>{};
    final serviceNames = ref.read(serviceNamesProvider).value ?? const <String, String>{};
    final day = journey.day;
    final options = serviceOptions(network, journey, calls,
        leg: leg, picks: picks, alighted: alight, touched: touched, day: day, marks: marks, sameNamed: sameNamed);
    if (options.isEmpty) return;
    final nodes = {for (final o in options) ...[o.first, o.last]};
    final names = await ref.read(nodeNamesOnProvider)(nodes, date: day?.hi);
    if (!mounted) return;
    final mine = journey.legs[leg];
    final rows = <ServiceRow>[
      for (final o in options)
        () {
          final over = marks.serviceOver(o.serviceId, routeId: mine.routeId, from: mine.from, to: mine.to, day: day?.hi);
          final row = over.length == 1 ? over.single : (over.isEmpty ? marks.service(o.serviceId, day: day?.hi) : null);
          final reach = o.reachFrom < leg || o.reachTo > leg;
          return (
            id: o.serviceId,
            name: serviceNames[o.serviceId] ?? o.serviceId,
            code: row?.code,
            shape: row?.code == null ? null : row?.shape,
            color: row?.color ?? (over.isEmpty ? null : over.first.color),
            span: t.span(a: names[o.first] ?? o.first, b: names[o.last] ?? o.last),
            passes: o.passes,
            also: reach && o.reachFrom < labels.length && o.reachTo < labels.length
                ? t.span(a: labels[o.reachFrom].from, b: labels[o.reachTo].to)
                : null,
          );
        }(),
    ];
    final chosen = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (context) => ServicePickSheet(
        title: t.span(a: labels[leg].from, b: labels[leg].to),
        legal: labels[leg].line,
        current: leg < picks.length ? picks[leg] : null,
        rows: rows,
      ),
    );
    if (chosen == null || !mounted) return;
    final service = chosen.isEmpty ? null : chosen;
    final result = pickLegService(network, journey, calls,
        leg: leg, serviceId: service, picks: picks, alighted: alight, touched: touched, day: day);
    final legs = journey.legs;
    setState(() {
      _services[journey.pathKey] = result.picks;
      for (final MapEntry(key: b, value: v) in result.boundaries.entries) {
        if (b + 1 >= legs.length) continue;
        final key = _keyOf(legs[b], legs[b + 1]);
        v == null ? _bound.remove(key) : _bound[key] = v;
      }
    });
    if (service != null && result.also.isNotEmpty) {
      final ranges = [for (final r in result.also) t.span(a: labels[r.from].from, b: labels[r.to].to)].join(t.listSep);
      messenger.showSnackBar(SnackBar(content: Text(t.serviceBundled(range: ranges, name: serviceNames[service] ?? service))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t.journey;
    final text = Theme.of(context).textTheme;
    final tokens = context.tokens;
    final from = _from;
    final to = _to;
    final date = _date;
    // 작업 isolate는 이 화면이 보는 동안 살아 있다
    ref.watch(journeyWorkerProvider);
    final query = from == null || to == null || from.node == to.node
        ? null
        : JourneyQuery(from: from.node, to: to.node, date: date, via: [for (final via in _via) via.node], viaChange: _viaChange);
    if (query != _shown) {
      _shown = query;
      _route.resetForQuery();
    }
    // 경유가 없으면 첫 후보는 UI isolate에서 바로 찾는다. 경유가 있으면 첫 후보도 작업 isolate에서 온다
    final direct = query == null || query.via.isNotEmpty ? null : ref.watch(journeyProvider((from: query.from, to: query.to, date: date)));
    final answer = query == null ? null : ref.watch(journeyChoicesProvider(query)).value;
    final display = query == null ? null : ref.watch(journeyDisplayProvider(query)).value;
    final result = direct ?? answer?.choices.first;
    final first = result is Journey ? result : null;
    final listed = display != null && display.choices.isNotEmpty;
    // 고른 후보: 표시가 오면 기억한 칸 열(선택 해제면 null), 오기 전에는 첫 후보
    final current = listed ? _route.currentIn(display) : null;
    final cleared = listed && current == null;
    // 1번은 바로 찾은 첫 후보와 같은 경로다(목록이 오기 전과 뒤에 같은 객체를 써 판정을 다시 읽지 않게)
    final journey = listed ? (current == null ? null : (current == 0 && first != null ? first : display.choices[current].journey)) : first;
    // 기억한 선택이 첫 후보가 아니면 목록이 올 때까지 저장하지 않는다(고른 적 없는 길이 저장되지 않게, 설계 §3.1)
    final waiting = !listed && _route.chosen != null && _route.chosen != first?.pathKey;
    final labels = journey == null ? null : ref.watch(legLabelsProvider(journey)).value;
    // 운휴·우회 안내의 노선 이름은 입력한 날 이름이다
    final dayBook = ref.watch(nameBookOnProvider(date == null ? null : DateSpan.parse(date).hi));
    String lineNames(List<String> lines) => lines.map((line) => dayBook.lines[line] ?? line).join(' · ');
    // 경계마다의 판정과 스위치 값. 읽는 중인 경계가 있으면 저장하지 않는다
    final legs = journey?.legs ?? const <JourneyLeg>[];
    final states = [
      for (var i = 0; i + 1 < legs.length; i++) ref.watch(boundaryCallProvider((journey: journey!, index: i))),
    ];
    final keys = [for (var i = 0; i + 1 < legs.length; i++) _keyOf(legs[i], legs[i + 1])];
    // 질의가 바뀌고 고른 후보가 정해지면 그 후보에 없는 열쇠는 버린다. 화면에 보이는 값에는 영향이 없어 그리기 중에 지운다
    if (query != _tidied && journey != null && !waiting && (listed || query?.via.isEmpty == true)) {
      _tidied = query;
      _alight.removeWhere((key, _) => !keys.contains(key));
      _bound.removeWhere((key, _) => !keys.contains(key));
    }
    bool valueOf(int i) {
      final call = states[i].call;
      if (call == null) return true;
      return call.toggle ? (_alight[keys[i]] ?? _bound[keys[i]] ?? call.defaultAlighted) : call.defaultAlighted;
    }

    final loading = states.any((state) => state.loading);
    final network = ref.watch(networkProvider);
    final routeMarks = ref.watch(routeMarksProvider).value;
    final sameNamed = ref.watch(sameNamedProvider).value ?? const <String, String>{};
    final serviceNames = ref.watch(serviceNamesProvider).value ?? const <String, String>{};
    // 지금 값으로 구간 표시(고른 계통·직통 묶음). 판정을 다 읽은 뒤에만 정한다
    final calls = loading || journey == null ? null : [for (final s in states) s.call!];
    final alight = [for (var i = 0; i < states.length; i++) valueOf(i)];
    final picks = journey == null ? const <String?>[] : (_services[journey.pathKey] ?? const <String?>[]);
    final touched = {for (var i = 0; i < keys.length; i++) if (_alight.containsKey(keys[i])) i};
    final marks = calls == null || journey == null
        ? null
        : legMarks(network, journey, calls, alighted: alight, picks: picks, marks: routeMarks, sameNamed: sameNamed);
    final segments = marks == null || labels == null ? null : displaySegments(network, journey!, marks, labels, serviceNames: serviceNames);
    // 저장하는 계통은 사용자가 고른 것만이다(자동 직통 계통은 표시만)
    final saved = marks == null ? const <String?>[] : [for (final m in marks) m.source == LegMarkSource.picked ? m.serviceId : null];
    final many = listed && display.choices.length > 1;
    final figure = many && display.tree.branches.isNotEmpty;
    final forks = listed && current != null && many ? display.forksOf(current) : ForkMarks.none;
    void openForks(Set<int> others) => _openChoices(query!, expand: true, highlight: others);
    final blocked = cleared || _route.pending;
    final canSave = journey != null && !writing && !loading && !waiting && !blocked && calls != null;
    return Scaffold(
      appBar: AppBar(title: Text(t.title)),
      body: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text(t.hint, style: text.bodySmall),
          ),
          _PickRow(label: t.from, value: from?.name, placeholder: t.choose, onTap: () => _pick(true)),
          for (final (i, via) in _via.indexed)
            _ViaRow(
              label: _via.length > 1 ? t.viaN(n: i + 1) : t.via,
              name: via.name,
              change: _viaChange[i],
              onChange: (value) => setState(() => _viaChange[i] = value),
              onRemove: () => setState(() {
                _via.removeAt(i);
                _viaChange.removeAt(i);
              }),
            ),
          if (from != null && to != null && _via.length < maxVia)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 24),
              leading: const Icon(Icons.add),
              title: Text(t.viaAdd),
              onTap: _addVia,
            ),
          _PickRow(label: t.to, value: to?.name, placeholder: t.choose, onTap: () => _pick(false)),
          _PickRow(
            label: context.t.session.dateTitle,
            value: date == null ? context.t.session.dateUnknown : dateText(context.t, date),
            placeholder: context.t.session.dateUnknown,
            onTap: _editDate,
          ),
          LastTrainDayNote(dateInput: date, padding: const EdgeInsets.fromLTRB(24, 0, 24, 8)),
          const Divider(height: 1),
          if (query != null && result == null)
            // 경유가 있어 첫 후보도 작업 isolate에서 오는 동안
            Padding(
              padding: const EdgeInsets.all(24),
              child: Center(
                child: Semantics(
                  label: t.routesLoading,
                  child: const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2)),
                ),
              ),
            ),
          if (first != null && (journey != null || cleared)) ...[
            // 운휴·우회 안내는 질의 단위로 한 번이다(첫 후보의 것)
            if (first.detour.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                child: Text(t.detour(lines: lineNames(first.detour)), style: text.bodySmall?.copyWith(color: tokens.textMuted)),
              ),
            _ChoiceRow(
              label: t.route,
              summary: cleared ? t.noRoute : _summaryText(context.t, segments, journey ?? first),
              count: listed ? display.choices.length : null,
              index: current,
              muted: cleared,
              onTap: many ? () => _openChoices(query!) : null,
            ),
            if (figure)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: FigureEntry(
                  key: const ValueKey('journey-figure-entry'),
                  display: display,
                  current: current,
                  names: false,
                  onTap: () => _openChoices(query!, expand: true),
                ),
              ),
            const Divider(height: 1),
            if (cleared)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(t.noneHint, textAlign: TextAlign.center, style: text.bodyMedium?.copyWith(color: tokens.textMuted)),
              )
            else if (journey != null) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 8,
                  children: [
                    Text('${kmLabelOf(journey.meters, estimated: _estimated(network, journey))} km', style: text.titleLarge),
                    if (segments != null && segments.length > 1) _HeaderStrip(segments: segments, journey: journey, alight: alight),
                  ],
                ),
              ),
              // 역마다 한 줄. 구간 띠는 역 사이(같은 노선 계통 변경 경계도 줄로 둔다, v1.1.0 설계 §12.2)
              JourneyStationRow(
                name: labels?.first.from ?? '',
                role: StationRole.board,
                forks: forks.atRow[0]?.length ?? 0,
                onFork: forks.atRow[0] == null ? null : () => openForks(forks.atRow[0]!),
              ),
              for (final (i, leg) in legs.indexed) ...[
                if (marks != null && labels != null && i < labels.length)
                  JourneyLegBand(
                    mark: marks[i],
                    name: marks[i].serviceId != null ? (serviceNames[marks[i].serviceId] ?? marks[i].serviceId!) : labels[i].line,
                    legal: labels[i].line,
                    km: '${kmLabelOf(leg.meters, estimated: network.kmEstimatedBetween(leg.lineId, leg.from, leg.to, date: journey.dated ? journey.day : null))} km',
                    options: marks[i].options.length,
                    onPick: marks[i].pickable && !_route.pending
                        ? () => _openService(journey, i, calls!, alight, picks, touched, labels)
                        : null,
                    forks: forks.atLeg[i]?.length ?? 0,
                    onFork: forks.atLeg[i] == null ? null : () => openForks(forks.atLeg[i]!),
                  )
                else
                  const SizedBox(height: 30),
                if (i + 1 < legs.length)
                  JourneyStationRow(
                    key: ValueKey('journey-boundary-$i'),
                    name: _boundaryName(leg, legs[i + 1], labels, i),
                    role: StationRole.boundary,
                    call: states[i].call,
                    loading: states[i].loading,
                    value: valueOf(i),
                    onChanged: (value) => setState(() => _alight[keys[i]] = value),
                    forks: forks.atRow[i + 1]?.length ?? 0,
                    onFork: forks.atRow[i + 1] == null ? null : () => openForks(forks.atRow[i + 1]!),
                  ),
              ],
              JourneyStationRow(name: labels?.last.to ?? '', role: StationRole.exit),
              const SizedBox(height: 24),
            ],
          ] else if (result case final JourneyMiss miss)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Center(child: Text(_missText(context.t, miss, lineNames), textAlign: TextAlign.center)),
            ),
        ],
      ),
      // 「기록하기」는 붙박이. 막힌 까닭(선택 해제·조합 확인 중)을 단추 위에 적는다
      bottomNavigationBar: first == null
          ? null
          : SafeArea(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  border: Border(top: BorderSide(color: tokens.hairline)),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 4,
                    children: [
                      if (blocked)
                        Text(
                          _route.pending ? t.comboChecking : t.noRoute,
                          key: const ValueKey('journey-save-blocked'),
                          textAlign: TextAlign.center,
                          style: text.bodySmall?.copyWith(color: tokens.textMuted),
                        ),
                      FilledButton(
                        key: const ValueKey('journey-save'),
                        onPressed: canSave
                            ? () => guarded(() => _save(journey, alight, saved), failed: context.t.session.saveFailed)
                            : null,
                        child: Text(t.save),
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}

/// 상세 머리 띠: 지금 값의 표시 구간(내림 = 틈, 직통 = 금, 도보 = 점).
class _HeaderStrip extends StatelessWidget {
  const _HeaderStrip({required this.segments, required this.journey, required this.alight});

  final List<DisplaySegment> segments;
  final Journey journey;
  final List<bool> alight;

  @override
  Widget build(BuildContext context) {
    final legs = journey.legs;
    return RouteStrip(
      height: 8,
      pieces: [
        for (final (k, s) in segments.indexed) StripPiece(s.meters, colorOfHexOr(context, s.mark.color, k)),
      ],
      cuts: [
        for (var k = 0; k + 1 < segments.length; k++)
          () {
            final b = segments[k].last;
            if (legs[b].to != legs[b + 1].from) return StripCut.walk;
            return b < alight.length && alight[b] ? StripCut.alight : StripCut.through;
          }(),
      ],
    );
  }
}

/// km가 추정인 구간이 있다.
bool _estimated(Network network, Journey journey) => journey.legs.any(
    (leg) => network.kmEstimatedBetween(leg.lineId, leg.from, leg.to, date: journey.dated ? journey.day : null));

/// 경계 줄 이름. 다른 노드라도 이름이 같으면(같은 역의 다른 회사·다른 승강장 노드) 한 번만 적는다.
String _boundaryName(JourneyLeg a, JourneyLeg b, List<({String line, String from, String to})>? labels, int i) {
  if (labels == null || i + 1 >= labels.length) return '';
  final x = labels[i].to;
  final y = labels[i + 1].from;
  return a.to == b.from || x == y ? x : '$x → $y';
}

/// 경로 줄의 요약: 고른 후보의 첫 표시 이름(계통을 고르면 계통 이름, 구간이 둘 이상이면 「외 n」)과 km.
String _summaryText(Translations t, List<DisplaySegment>? segments, Journey journey) {
  if (segments == null || segments.isEmpty) return '${kmLabel(journey.meters)} km';
  final more = segments.length > 1 ? ' ${t.journey.linesMore(n: segments.length - 1)}' : '';
  return '${segments.first.name}$more · ${kmLabel(journey.meters)} km';
}

/// 길이 없을 때의 안내 (v1.1.0 그날 설계 §2.5). 운휴 칸을 지나면 길이 나오면 그 노선, 끝 역에 그날 서는 노선이 없으면
/// 그 역, 그 밖은 「이어지는 경로 없음」이다.
String _missText(Translations t, JourneyMiss miss, String Function(List<String>) lineNames) {
  if (miss.via) return t.journey.viaNone;
  if (miss.suspendedLines.isNotEmpty) return t.journey.suspendedMiss(lines: lineNames(miss.suspendedLines));
  if (miss.from == JourneyMissReason.noStop) return t.journey.noStopFrom;
  if (miss.to == JourneyMissReason.noStop) return t.journey.noStopTo;
  return t.journey.none;
}

typedef _BoundaryKey = (String x, String y, String routeA, String routeB);

_BoundaryKey _keyOf(JourneyLeg a, JourneyLeg b) => (a.to, b.from, a.routeId, b.routeId);

/// 고르는 줄 하나(출발역·도착역·날짜). 고른 값은 본문 색, 아직 고르지 않았으면 흐린 「선택」이고 오른쪽에 화살표가 있다.
/// 세 줄이 같은 꼴이라 어느 것이 눌리는 줄인지 한눈에 보인다
class _PickRow extends StatelessWidget {
  const _PickRow({required this.label, required this.value, required this.placeholder, required this.onTap});

  final String label;

  /// 고른 값. null이면 아직 고르지 않았다
  final String? value;
  final String placeholder;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    return ListTile(
      title: Text(label),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          // 긴 역 이름이 줄 이름을 밀어내지 않게 줄 폭의 절반까지만 쓴다
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .5),
            child: Text(
              value ?? placeholder,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text.bodyMedium?.copyWith(color: value == null ? tokens.textMuted : tokens.text),
            ),
          ),
          Icon(Icons.chevron_right, color: tokens.textMuted),
        ],
      ),
      onTap: onTap,
    );
  }
}

/// 경유 줄 (경로 후보 설계 §3.1). 역 이름(폭 40%까지), 「여기서 갈아탐」 작은 스위치, 빼기 단추. 큰 글자·좁은 폭에서는 스위치와
/// 그 이름이 다음 줄로 내려간다.
class _ViaRow extends StatelessWidget {
  const _ViaRow({required this.label, required this.name, required this.change, required this.onChange, required this.onRemove});

  final String label;
  final String name;
  final bool change;
  final ValueChanged<bool> onChange;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final t = context.t.journey;
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 4, 8, 4),
      child: Row(
        spacing: 8,
        children: [
          Text(label, style: text.bodyLarge),
          Expanded(
            child: Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .4),
                  child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: text.bodyMedium?.copyWith(color: tokens.text)),
                ),
                MergeSemantics(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 4,
                    children: [
                      Flexible(child: Text(t.viaChange, style: text.labelSmall?.copyWith(color: tokens.textMuted))),
                      Switch(value: change, onChanged: onChange, materialTapTargetSize: MaterialTapTargetSize.shrinkWrap),
                    ],
                  ),
                ),
              ],
            ),
          ),
          IconButton(icon: const Icon(Icons.close), tooltip: t.viaRemove, onPressed: onRemove),
        ],
      ),
    );
  }
}

/// 경로 줄 (경로 후보 설계 §3.1). 경로가 있으면 처음부터 있고, 찾는 동안·찾은 뒤 높이가 같다.
/// 찾는 중이면 오른쪽에 작은 진행 표시이고 누를 수 없다. 다 찾으면 「i/n ›」이고, 후보가 하나면 화살표·누름이 없다(처음 쓰는 사용자 단순화).
/// 선택 해제면 요약이 흐린 「경로 미선택」이고 번호 없이 화살표만 있다.
class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow({
    required this.label,
    required this.summary,
    required this.count,
    required this.index,
    required this.onTap,
    this.muted = false,
  });

  final String label;
  final String summary;

  /// 후보 수. null이면 찾는 중이다.
  final int? count;

  /// 고른 후보 번호. null이면 선택 해제다.
  final int? index;
  final VoidCallback? onTap;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final t = context.t.journey;
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final count = this.count;
    final index = this.index;
    final end = count == null
        ? Semantics(
            label: t.routesLoading,
            child: const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)),
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 4,
            children: [
              if (count > 1 && index != null) Text(t.routeOf(i: index + 1, n: count), style: text.bodyMedium?.copyWith(color: tokens.textMuted)),
              if (onTap != null) Icon(Icons.chevron_right, color: tokens.textMuted),
            ],
          );
    // 끝의 「i/n ›」도 제목 줄 안에 둔다. 이름표가 폭의 절반을 넘는 큰 글자에서는 요약을 빼고 이름표가 줄을 바꾼다
    // (요약은 아래 상세에 그대로 있다)
    return ListTile(
      key: const ValueKey('journey-route-row'),
      contentPadding: const EdgeInsets.fromLTRB(24, 0, 16, 0),
      title: LayoutBuilder(builder: (context, box) {
        final painter = TextPainter(
          text: TextSpan(text: label, style: DefaultTextStyle.of(context).style),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        final roomy = painter.width < box.maxWidth / 2;
        painter.dispose();
        return Row(
          spacing: 12,
          children: [
            if (roomy) ...[
              Text(label),
              Expanded(
                child: Text(summary,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: text.bodyMedium?.copyWith(color: muted ? tokens.textMuted : tokens.text)),
              ),
            ] else
              Expanded(child: Text(label)),
            end,
          ],
        );
      }),
      onTap: onTap,
    );
  }
}

/// 한 번에 기록의 역 고르기 (v1.1.0 그날 설계 §5.3·§13). 역 묶음(같은 역)당 한 줄이고, 부제는 판정일에 그 역에 서는 노선을
/// 노선 표 차례로 「 · 」로 잇는다(두 줄을 넘으면 「외 n」). 서는 노선이 없고 운휴만 있으면 그 노선과 「운휴」·「휴무」,
/// 둘 다 없으면 흐리게 목록 아래로 내리고 「그날 정차 없음」을 붙인다. 흐린 줄도 고를 수 있다(길찾기가 까닭을 안내).
///
/// 판정일은 하루·범위 날짜면 그 날, 날짜 모름이면 오늘, 기준일 이전 원문이면 기준일이다.
class _StationPicker extends ConsumerStatefulWidget {
  const _StationPicker({required this.date});

  /// 한 번에 기록 화면의 탑승일 원문. null이면 날짜 모름이다.
  final String? date;

  @override
  ConsumerState<_StationPicker> createState() => _StationPickerState();
}

class _StationPickerState extends ConsumerState<_StationPicker> {
  String _text = '';

  @override
  Widget build(BuildContext context) {
    final t = context.t.journey;
    final tokens = context.tokens;
    final value = _text.trim();
    final rows = value.isEmpty ? const <SearchRow>[] : ref.watch(lineSearchProvider(value)).value ?? const <SearchRow>[];
    final network = ref.watch(networkProvider);
    final raw = widget.date;
    final dated = raw == null ? null : network.rideDate(DateSpan.parse(raw));
    final day = dated ?? DateSpan.parse(raw == null ? ref.watch(todayProvider) : network.floorDate);
    final book = ref.watch(nameBookOnProvider(dated?.hi));
    final session = context.t.session.state;
    final idle = dated == null ? t.stationIdleNow : (dated.isDay ? t.stationIdleDay : t.stationIdlePeriod);
    // 같은 역이 회사·승강장마다 따로 있어도 한 줄이다. 이름만 같은 다른 역은 노선으로 구분한다
    final groups = network.data.nodeGroups;
    final seen = <String>{};
    final standing = <({String node, String name, List<String> lines, String? tail, bool dim})>[];
    final idleRows = <({String node, String name, List<String> lines, String? tail, bool dim})>[];
    for (final row in rows) {
      final node = row.fromNode;
      if (node == null || !seen.add(groups[node] ?? node)) continue;
      final lines = stationLinesOn(network, node, day);
      String name(StationLine line) => book.lines[line.lineId] ?? line.lineId;
      final stops = [for (final line in lines) if (line.kind == StationLineKind.stops) name(line)];
      final suspended = [for (final line in lines) if (line.kind == StationLineKind.suspended) line];
      if (stops.isNotEmpty) {
        standing.add((node: node, name: row.title, lines: stops, tail: null, dim: false));
      } else if (suspended.isNotEmpty) {
        final off = suspended.every((line) => line.offSeason);
        standing.add((
          node: node,
          name: row.title,
          lines: [for (final line in suspended) name(line)],
          tail: off ? session.offSeason : session.suspended,
          dim: false,
        ));
      } else {
        idleRows.add((node: node, name: row.title, lines: [for (final line in lines) name(line)], tail: idle, dim: true));
      }
    }
    final stations = [...standing, ...idleRows];
    return Dialog.fullscreen(
      child: Scaffold(
        appBar: AppBar(
          title: TextField(
            autofocus: true,
            autocorrect: false,
            // enableSuggestions: false는 안드로이드에서 visiblePassword 입력이 되어 Gboard가 한국어·일본어를 끈다
            decoration: InputDecoration(hintText: t.stationHint, border: InputBorder.none),
            onChanged: (value) => setState(() => _text = value),
          ),
        ),
        body: ListView.builder(
          itemCount: stations.length,
          itemBuilder: (context, index) {
            final station = stations[index];
            final color = station.dim ? tokens.textClosed : null;
            return ListTile(
              title: Text(station.name, style: TextStyle(color: color)),
              subtitle: LineNamesText(
                names: station.lines,
                tail: station.tail,
                more: (n) => t.linesMore(n: n),
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: color ?? tokens.textMuted),
              ),
              onTap: () => Navigator.pop(context, (node: station.node, name: station.name)),
            );
          },
        ),
      ),
    );
  }
}

/// 노선 이름들을 「 · 」로 잇고 [maxLines]줄을 넘으면 뒤를 「외 n」으로 줄인다. [tail]은 줄이지 않고 끝에 붙인다.
@visibleForTesting
class LineNamesText extends StatelessWidget {
  const LineNamesText({super.key, required this.names, required this.more, this.tail, this.style, this.maxLines = 2});

  final List<String> names;
  final String? tail;
  final String Function(int n) more;
  final TextStyle? style;
  final int maxLines;

  static const separator = ' · ';

  /// [count]개를 보이고 나머지를 줄인 글.
  String _text(int count) => [
        ...names.take(count),
        if (count < names.length) more(names.length - count),
        ?tail,
      ].join(separator);

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, constraints) {
        final scaler = MediaQuery.textScalerOf(context);
        final direction = Directionality.of(context);
        bool fits(String text) {
          final painter = TextPainter(
            text: TextSpan(text: text, style: style ?? DefaultTextStyle.of(context).style),
            textDirection: direction,
            textScaler: scaler,
            maxLines: maxLines,
          )..layout(maxWidth: constraints.maxWidth);
          final over = painter.didExceedMaxLines;
          painter.dispose();
          return !over;
        }

        var count = names.length;
        // 다 들어가지 않으면 「외 n」을 붙이고 들어갈 때까지 줄인다. 하나도 못 넣으면 하나에 말줄임이다
        while (count > 1 && !fits(_text(count))) {
          count--;
        }
        return Text(_text(count), style: style, maxLines: maxLines, overflow: TextOverflow.ellipsis);
      });
}
