import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/session_providers.dart';
import '../../../app/shown_name.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/app_bar_title.dart';
import '../../../app/widgets/confirm_delete.dart';
import '../../../app/widgets/guarded_write.dart';
import '../../../app/widgets/load_error.dart';
import '../../../app/widgets/long_word.dart';
import '../../../app/widgets/name_value_text.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../app/widgets/notice_snack.dart';
import '../../../app/widgets/undo_snack.dart';
import '../../../i18n/strings.g.dart';
import '../controller/edit_route_rules.dart';
import '../controller/journey_controller.dart';
import '../controller/journey_display.dart';
import '../controller/line_search_controller.dart';
import '../controller/record_list_controller.dart' show nodeNamesOnProvider, recordCommandsProvider;
import '../controller/record_session_controller.dart' show RideTicketData;
import 'complete_card.dart';
import 'journey_choice_sheet.dart';
import 'journey_choice_tile.dart';
import 'journey_detail.dart';
import 'hue_fade.dart';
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
///
/// [edit]를 주면 이어 탄 기록 전체 수정이다 (docs/research/v1.1.0-journey-list-design.md §4). 저장된 경로를 기준으로 열고(엔진 검증을
/// 거치지 않음), 출발·도착·경유를 바꾸거나 다른 후보를 고르면 그 경로로 다시 짠다. 날짜는 칸을 고쳤을 때만 모든 하위에 쓴다.
class JourneyScreen extends ConsumerStatefulWidget {
  const JourneyScreen({
    super.key,
    this.edit,
    @visibleForTesting this.initialFrom,
    @visibleForTesting this.initialTo,
    @visibleForTesting this.initialVia = const [],
  });

  /// 전체 수정으로 열었으면 그 묶음.
  final JourneyEditSeed? edit;

  /// 처음부터 고른 출발역·도착역·경유역. 시험이 역 찾기 대화상자를 거치지 않고 경로 화면을 연다.
  final ({String node, String name})? initialFrom;
  final ({String node, String name})? initialTo;
  final List<({String node, String name})> initialVia;

  @override
  ConsumerState<JourneyScreen> createState() => _JourneyScreenState();
}

class _JourneyScreenState extends ConsumerState<JourneyScreen> with GuardedWrite {
  late _Station? _from = widget.edit == null
      ? widget.initialFrom
      : (node: widget.edit!.members.first.legs.first.fromNode.value, name: widget.edit!.namesOf(widget.edit!.members.first).from);
  late _Station? _to = widget.edit == null
      ? widget.initialTo
      : (node: widget.edit!.members.last.legs.last.toNode.value, name: widget.edit!.namesOf(widget.edit!.members.last).to);

  // ── 전체 수정 (§4) ──

  /// 날짜 칸을 고쳤다. 고쳤을 때만 모든 하위에 날짜를 쓴다(v1.1.0-journey-list-design.md §4.5).
  bool _dateTouched = false;

  /// 사용자가 무엇이든 바꿨다. 닫을 때 묻는다.
  bool _touched = false;

  /// 날짜마다 되살린 저장된 경로.
  final _storedOn = <String?, Journey>{};

  /// 저장된 경로의 경계 값(기록 사이는 앞 기록 도착 또는 뒤 기록 출발, 기록 안은 환승한 역). 사용자 값이 앞선다.
  final _storedAlight = <_BoundaryKey, bool>{};

  /// 연 때의 묶음 모양(§7.2). 겹치면(overlap) 한 줄로 펼 수 없어 저장된 경로를 쓰지 않고, 후보를 고를 때까지 저장을 막는다.
  late final JourneyShape _shape =
      widget.edit == null
          ? JourneyShape.ok
          : rideJourneyShape(widget.edit!.members, stationGroupOf(ref.read(networkProvider)), walks: stationWalkOf(ref.read(networkProvider)));

  bool get _overlapped => _shape.kind == JourneyShapeKind.overlap;

  /// 날짜·경계 값마다 저장된 경로를 그날 탈 수 없는가(날짜를 바꿨을 때만 본다, §4.4). 저장이 쓸 승하차로 보아 붉은 카드와 저장이 같게 답한다.
  final _refusedOn = <(String?, String), bool>{};

  bool _refused(String? date, List<bool> alight) => _refusedOn.putIfAbsent((date, alight.join(',')), () {
        final network = ref.read(networkProvider);
        final interpreter = RideInterpreter(network);
        final members = widget.edit!.members;
        final ends = editedEnds(network, members, alight);
        return members.indexed
            .any((e) => e.$2.dateInput != date && interpreter.unridable(rideOnDate(e.$2, date, network: network, ends: ends[e.$1])));
      });

  /// [date]에 다시 읽은 저장된 경로. 이관된 구간은 그날 달린 계통으로 바뀐다([legsOnDate]).
  Journey _stored(String? date) => _storedOn.putIfAbsent(date, () {
        final network = ref.read(networkProvider);
        return storedJourney(network, legsOnDate(network, widget.edit!.legs, date), date: date);
      });

  /// 날짜를 고치기 전의 노선 이름과 경계 값(역 기준). 날짜가 노선을 바꿔도 같은 역의 환승을 이어 쓰고, 달라진 것을 알린다.
  /// 출발·도착·경유·후보를 바꾸면 그 경로가 기준이 되어 비운다.
  ({List<String> lines, Map<_StationKey, ({bool value, bool user, String name})> marks})? _before;

  /// 마지막으로 다 읽은 경로의 노선 이름과 경계 값. 그릴 때마다 고치고, 날짜를 고칠 때 [_before]가 된다.
  ({List<String> lines, Map<_StationKey, ({bool value, bool user, String name})> marks})? _settled;

  /// 마지막으로 본 후보 선택. 바뀌었을 때만 [_before]를 비운다.
  (String?, bool, bool)? _picked;

  /// 경유역(넣은 차례)과 경유마다의 「여기서 환승」 (v1.1.0 경로 후보 설계 §2)
  late final _via = <_Station>[...widget.initialVia];
  late final _viaChange = [for (final _ in widget.initialVia) false];

  /// 기본 탑승일은 04:00에 바뀐다(막차 기준, DESIGN §8.0). 전체 수정은 하위 날짜(다르면 첫 하위의 날짜)다
  late String? _date = widget.edit == null ? ref.read(rideDefaultDateProvider) : widget.edit!.date;

  /// 사용자가 바꾼 경계 스위치. 열쇠는 (앞 구간 끝, 뒤 구간 처음, 앞 계통, 뒤 계통)이다. 질의가 바뀌어 경로가 다시 나오면
  /// 고른 후보에 있는 열쇠만 이어 쓰고 나머지는 버린다. 후보를 바꿀 때는 지우지 않는다 (v1.1.0 설계 §3.4, 경로 후보 설계 §3.4)
  final _alight = <_BoundaryKey, bool>{};

  /// 계통 고르기가 이웃을 묶으며 바꾼 경계(사용자가 직접 바꾼 값으로 세지 않음, v1.1.0-candidate-display.md §6.3). 사용자 값이 앞선다.
  final _bound = <_BoundaryKey, bool>{};

  /// 「왕복」. 돌아오는 길도 함께 저장한다. 화면을 열 때마다 꺼져 있고 기억하지 않는다 (DESIGN §6.1).
  bool _roundTrip = false;

  /// 마지막으로 본 돌아오는 길과 그 열쇠. 같은 경로·날짜·경계·계통이면 다시 펼치지 않는다.
  ((Journey, String?, String), WayBack)? _wayBackMemo;

  WayBack _wayBack(Journey journey, String? date, List<bool> alight, List<String?> services) {
    final key = (journey, date, '${alight.join(',')}|${services.join(',')}');
    if (_wayBackMemo case (final held, final back)? when held == key) return back;
    final back = planWayBack(ref.read(networkProvider), journey, date: date, alight: alight, services: services);
    _wayBackMemo = (key, back);
    return back;
  }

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
    final edit = widget.edit;
    if (edit != null) {
      // 저장된 경계 값과 계통
      final stored = _stored(_date);
      final legs = stored.legs;
      // 짝이 어긋났으면(§7.2) 내린 것으로 연다. 저장하면 두 끝을 같은 값으로 쓴다
      for (final (k, alighted) in storedAlights(edit.members).indexed) {
        _storedAlight[_keyOf(legs[k], legs[k + 1])] = alighted;
      }
      _services[stored.pathKey] = [for (final leg in edit.legs) leg.shownServiceId];
      // 저장된 경로가 기준이다(엔진 검증 없음). 겹쳤으면 고르지 않은 상태로 연다
      if (!_overlapped) _route.storedKey = stored.pathKey;
      _route.useStored();
    }
  }

  void _routeChanged() {
    // 전체 수정에서 다른 후보를 고르면(또는 선택을 풀면) 고친 것이다
    if (widget.edit != null && !_route.stored && (_route.chosen != null || !_overlapped)) _touched = true;
    final picked = (_route.chosen, _route.stored, _route.cleared);
    if (picked != _picked) _before = null;
    _picked = picked;
    if (mounted) setState(() {});
  }

  /// 「저장된 경로로」: 출발·도착·경유·날짜·경계·계통을 연 때 값으로 돌린다.
  void _resetStored() {
    _route.useStored();
    setState(() {
        _before = null;
        final edit = widget.edit!;
        _from = (node: edit.members.first.legs.first.fromNode.value, name: edit.namesOf(edit.members.first).from);
        _to = (node: edit.members.last.legs.last.toNode.value, name: edit.namesOf(edit.members.last).to);
        _via.clear();
        _viaChange.clear();
        _date = edit.date;
        _dateTouched = false;
        _alight.clear();
        _bound.clear();
        // 저장된 계통은 그릴 때 다시 읽는다
        _services.clear();
        _touched = false;
      });
  }

  @override
  void dispose() {
    _route
      ..removeListener(_routeChanged)
      ..dispose();
    super.dispose();
  }

  /// 출발·도착·경유를 바꿨다. 저장된 경로를 떠나 새 질의의 후보로 간다.
  void _leaveStored() {
    _touched = true;
    _route.stored = false;
    _before = null;
  }

  Future<_Station?> _ask() => showDialog<_Station>(
        context: context,
        useSafeArea: false,
        builder: (context) => _StationPicker(date: _date),
      );

  Future<void> _pick(bool start) async {
    final picked = await _ask();
    if (picked == null || !mounted) return;
    final network = ref.read(networkProvider);
    setState(() {
      _leaveStored();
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
      showNotice(messenger, same);
      return;
    }
    setState(() {
      _leaveStored();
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
    if (result != null && mounted) {
      setState(() {
        // 날짜를 거듭 고쳐도 처음 노선과 견준다. 경계 값은 그사이 바꾼 것이 앞선다
        final now = result.value == _date ? null : _settled;
        if (now != null) _before = (lines: _before?.lines ?? now.lines, marks: {...?_before?.marks, ...now.marks});
        _date = result.value;
        _dateTouched = true;
        _touched = true;
      });
    }
  }

  /// 전체 수정 저장 (§4.5·§4.6). 재구성이 메모를 지우거나 옮기면 한 번 묻는다.
  Future<void> _saveEdit(Journey journey, List<bool> alight, List<String?> services, {required bool stored}) async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final t = context.t;
    final commands = ref.read(journeyCommandsProvider);
    final edit = widget.edit!;
    Future<JourneyEditOutcome> run({bool confirmed = false}) => commands.saveEdit(edit, journey,
        stored: stored, date: _date, dateTouched: _dateTouched, alight: alight, services: services, confirmed: confirmed);
    var outcome = await run();
    if (outcome case JourneyEditConfirm(:final lost, :final moved)) {
      if (!mounted) return;
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => _EditConfirmDialog(edit: widget.edit!, lost: lost, moved: moved),
      );
      if (ok != true || !mounted) return;
      outcome = await run(confirmed: true);
    }
    if (!mounted) return;
    switch (outcome) {
      case JourneyEditUnridable():
        await showUnridable(context, t.session.unridableSave);
      case JourneyEditStale():
        showNotice(messenger, t.journey.editStale);
      case JourneyEditConfirm():
        return;
      case JourneyEditUnchanged():
        setState(() => _touched = false);
        navigator.pop();
      case JourneyEditSaved(:final change):
        setState(() => _touched = false);
        navigator.pop();
        showUndoSnack(messenger, message: t.journey.editSaved, undoLabel: t.record.undo, onUndo: () => commands.undo(change));
    }
  }

  /// 이어 탄 기록 삭제. 한 번 묻고 지운다 (§5.4).
  Future<void> _deleteEdit() async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final t = context.t.record;
    final commands = ref.read(recordCommandsProvider);
    final edit = widget.edit!;
    final members = edit.members;
    if (!await confirmDelete(context, title: context.t.confirmDelete.journey, lines: [
      '${edit.namesOf(members.first).from} → ${edit.namesOf(members.last).to} · ${context.t.trip.rides(n: members.length)}',
      context.t.deleted.keep(days: restoreDays),
    ])) {
      return;
    }
    if (!mounted) return;
    await guarded(() async {
      final change = await commands.deleteAll([for (final ride in members) ride.rideId]);
      if (!mounted) return;
      setState(() => _touched = false);
      navigator.pop();
      if (change != null) {
        showUndoSnack(messenger, message: t.journeyDeleted(n: members.length), undoLabel: t.undo, onUndo: () => commands.undo(change));
      }
    }, failed: context.t.session.saveFailed);
  }

  /// 고친 것이 있는데 닫으려 하면 묻는다.
  Future<void> _confirmDiscard() async {
    final t = context.t.editRide;
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(t.discardTitle),
        content: Text(t.discardBody),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(t.keepEditing)),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
            onPressed: () => Navigator.pop(context, true),
            child: Text(t.discard),
          ),
        ],
      ),
    );
    if (discard != true || !mounted) return;
    setState(() => _touched = false);
    Navigator.of(context).pop();
  }

  Future<void> _save(Journey journey, List<bool> alight, List<String?> services, {String? name, WayBack? back}) async {
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final t = context.t;
    final commands = ref.read(journeyCommandsProvider);
    // 쓰는 동안 화면이 닫혀도 되돌리기를 띄울 수 있게 기다리기 전에 정한다
    final daysLeft = plannedDaysLeft(_date, ref.read(todayProvider));
    // 여정 제목은 첫 구간 출발·끝 구간 도착의 그날 이름이다
    final labels = await ref.read(legLabelsProvider(journey).future);
    final change = await commands.save(journey,
        title: '${labels.first.from} → ${labels.last.to}', date: _date, alight: alight, services: services, back: back);
    if (change == null) {
      if (mounted) await showUnridable(context, t.session.unridableSave);
      return;
    }
    final rides = change.after.whereType<Ride>().toList();
    // 앞날이면 노선 선택기와 같이 「예정 추가」와 곧 탈 승차권이다. 되돌리기는 승차권에 있다 (DESIGN §5.5)
    if (daysLeft != null && mounted) {
      final ticket = _plannedTicket(journey, rides, name: name ?? nameOr(labels.first.line, journey.legs.first.lineId), labels: labels, daysLeft: daysLeft, roundTrip: back != null);
      await showSavedRide(context, messenger, ticket, change, ref.read(recordCommandsProvider));
      if (mounted) router.go('/record');
      return;
    }
    if (mounted) router.go('/record');
    final count = rides.length;
    showUndoSnack(
      messenger,
      message: back == null ? t.journey.saved(n: count) : t.journey.savedRoundTrip(n: count),
      undoLabel: t.record.undo,
      onUndo: () => commands.undo(change),
    );
  }

  /// 앞날로 저장한 경로의 곧 탈 승차권. 여러 노선이면 「첫 노선 외 n」이고 왕복이면 두 길을 더한 km다.
  RideTicketData _plannedTicket(Journey journey, List<Ride> rides,
      {required String name, required List<({String line, String from, String to})> labels, required int daysLeft, required bool roundTrip}) {
    final network = ref.read(networkProvider);
    final interpreter = RideInterpreter(network);
    final preview = previewRide(
      network,
      lineIds: {for (final ride in rides) for (final leg in ride.legs) leg.lineId.value}.toList(),
      expansions: [for (final ride in rides) ...interpreter.expansions(ride)],
      hits: ref.read(unitHitsProvider).value ?? const {},
      today: ref.read(todayProvider),
      carryover: ref.read(carryoverProvider),
    );
    return RideTicketData(
      lineName: roundTrip ? '$name · ${context.t.journey.roundTrip}' : name,
      fromName: labels.first.from,
      toName: labels.last.to,
      dateInput: _date,
      meters: journey.meters * (roundTrip ? 2 : 1),
      kmEstimated: _estimated(network, journey),
      newMeters: preview.newMeters,
      daysLeft: daysLeft,
    );
  }

  /// 쓰는 중인 저장된 경로의 표시(그림이 갈래를 밝히는 데 쓴다). 그릴 때마다 고친다.
  ({Journey journey, List<BoundaryCall> calls, List<LegMark> marks, List<({String line, String from, String to})> labels})? _storedShown;

  /// 시트 「저장된 경로」 타일의 요약. 그릴 때마다 지금 이름으로 고친다.
  String _storedText = '';

  /// 후보 시트를 연다. [expand]면 경로 그림을 펼친 채로, [highlight]는 강조할 후보(「다른 경로 n」).
  Future<void> _openChoices(JourneyQuery query, {bool expand = false, Set<int> highlight = const {}}) async {
    if (expand) _route.expanded = true;
    _route.highlight = highlight;
    final picked = await showModalBottomSheet<String>(
      context: context,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      isScrollControlled: true,
      builder: (context) => JourneyChoiceSheet(
        query: query,
        pick: _route,
        viaFull: _via.length >= maxVia,
        onBranch: (display, branch) => _tapBranch(query, display, branch),
        apply: _applied,
        stored: _route.storedKey == null ? null : _storedText,
      ),
    );
    if (!mounted) return;
    _route
      ..highlight = const {}
      ..notice = null;
    setState(() {});
    if (picked == viaPickResult) await _addVia(replace: _via.length >= maxVia);
  }

  /// 경계 [i]의 「내려서 환승」: 사용자 값 > 계통 고르기가 묶은 값([bound]일 때) > 저장된 값 > 처음 값.
  bool _alightOf(List<JourneyLeg> legs, int i, BoundaryCall call, {bool bound = true}) {
    if (!call.toggle) return call.defaultAlighted;
    final key = _keyOf(legs[i], legs[i + 1]);
    return _alight[key] ?? (bound ? _bound[key] : null) ?? _storedAlight[key] ?? call.defaultAlighted;
  }

  /// 고른 계통·경계 값과 저장된 경로를 반영한 표시. 목록·그림·미니 그림이 상세와 같은 이름·기호·색을 쓴다.
  JourneyDisplay _applied(JourneyDisplay display) {
    final network = ref.read(networkProvider);
    return display.applied({
      for (final choice in display.choices)
        if (_services[choice.journey.pathKey] ?? const <String?>[] case final picks
            when picks.any((s) => s != null) || _alight.isNotEmpty || _bound.isNotEmpty || _storedAlight.isNotEmpty)
          choice.journey.pathKey: legMarks(network, choice.journey, choice.calls,
              alighted: [for (final (i, call) in choice.calls.indexed) _alightOf(choice.journey.legs, i, call)],
              picks: picks,
              marks: display.routeMarks,
              sameNamed: display.sameNamed),
    }, stored: _route.stored ? _storedShown : null);
  }

  /// 후보를 다시 찾고 표시를 다시 읽는다.
  void _retry(JourneyQuery query) {
    ref
      ..invalidate(routeMarksProvider)
      ..invalidate(sameNamedProvider)
      ..invalidate(serviceNamesProvider)
      ..invalidate(legLabelsProvider)
      ..invalidate(journeyChoicesProvider(query))
      ..invalidate(journeyDisplayProvider(query));
  }

  /// 경로 그림의 갈래를 눌렀다 (v1.1.0-candidate-display.md §3·§5).
  Future<void> _tapBranch(JourneyQuery query, JourneyDisplay display, int branch) async {
    if (_route.pending) return;
    final t = context.t.journey;
    final current = _route.currentIn(display);
    final path = display.pathOf(_route.figureIn(display));
    String rangesOf(int? before, int after) => [
          for (final r in display.tree.changedRanges(before, after, tapped: branch, path: path))
            t.span(a: display.nameOf(r.from), b: display.nameOf(r.to)),
        ].join(t.listSep);
    switch (display.tree.tap(current, branch, path: path)) {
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
        // 기다리는 동안 시트를 닫고 역·날짜를 바꿨으면 앞 질의의 답이다
        if (!mounted || query != _shown) return;
        final journey = answer?.check.journey;
        if (answer != null && journey != null) {
          ref.read(journeyCombosProvider(query).notifier).add((journey: journey, calls: answer.calls));
          // 목록 끝에 붙는다(이미 있던 칸 열이면 그 자리). 목록이 다시 온 뒤에 고른다: 먼저 고르면 그 칸 열이 아직 목록에 없어
          // 1번이 잠깐 고른 것으로 보이고 저장된다
          final at = display.indexOf(journey);
          JourneyDisplay? grown;
          try {
            grown = await ref.read(journeyDisplayProvider(query).future);
          } on Object {
            grown = null;
          }
          if (!mounted || query != _shown) return;
          _route.setPending(false);
          if (grown == null || grown.indexOf(journey) < 0) return;
          _route.choose(journey.pathKey, reveal: true);
          _route.show(RouteNotice(t.comboAdded(n: (at < 0 ? display.choices.length : at) + 1)));
        } else {
          _route.setPending(false);
          final ranges = rangesOf(current, fallback);
          _route.choose(display.choices[fallback].journey.pathKey, reveal: true);
          _route.show(RouteNotice(t.comboFallback(n: fallback + 1), ranges.isEmpty ? null : t.alsoChanged(ranges: ranges)));
        }
    }
  }

  /// 날짜를 고쳐 달라진 노선과, 그날 이어 쓸 수 없는 환승. [now]는 지금 경계의 값이다.
  List<String> _dateNotes(Translations$journey$ko t, List<String> lines, Map<_StationKey, bool> now) {
    final before = _before;
    if (before == null) return const [];
    String names(Iterable<String> list) => {...list}.join(t.listSep);
    final gone = before.lines.where((line) => !lines.contains(line));
    final added = lines.where((line) => !before.lines.contains(line));
    final lost = [for (final MapEntry(key: k, value: mark) in before.marks.entries) if (mark.value && now[k] != true) mark.name];
    final forced = [for (final MapEntry(key: k, value: mark) in before.marks.entries) if (!mark.value && now[k] == true) mark.name];
    return [
      if (gone.isNotEmpty && added.isNotEmpty)
        t.dateLines(from: names(gone), to: names(added))
      else if (gone.isNotEmpty || added.isNotEmpty)
        t.dateLinesNow(lines: names(lines)),
      if (lost.isNotEmpty) t.dateTransferLost(stations: names(lost)),
      if (forced.isNotEmpty) t.dateTransferForced(stations: names(forced)),
    ];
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
    final sameNamed = ref.read(sameNamedProvider).value ?? SameNames.none;
    final serviceNames = ref.read(serviceNamesProvider).value ?? const <String, String>{};
    final day = journey.day;
    // 계통이 묶은 값([_bound])을 뺀 경계 값. 저장된 기록이면 저장된 값으로 돌아간다
    final resting = [for (final (i, call) in calls.indexed) _alightOf(journey.legs, i, call, bound: false)];
    final options = serviceOptions(network, journey, calls,
        leg: leg, picks: picks, alighted: alight, resting: resting, touched: touched, day: day, marks: marks, sameNamed: sameNamed);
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
            name: nameIn(serviceNames, o.serviceId),
            code: row?.code,
            shape: row?.code == null ? null : row?.shape,
            emblem: row?.code == null ? null : row?.emblem,
            color: o.color,
            span: [t.span(a: nameIn(names, o.first), b: nameIn(names, o.last)), if (o.unsettled) t.serviceMaybe].join(' · '),
            passes: o.passes,
            also: reach && o.reachFrom < labels.length && o.reachTo < labels.length
                ? t.span(a: labels[o.reachFrom].from, b: labels[o.reachTo].to)
                : null,
          );
        }(),
    ];
    final chosen = await showModalBottomSheet<String>(
      context: context,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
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
        leg: leg, serviceId: service, picks: picks, alighted: alight, resting: resting, touched: touched, day: day);
    final legs = journey.legs;
    setState(() {
      _touched = true;
      _services[journey.pathKey] = result.picks;
      for (final MapEntry(key: b, value: v) in result.boundaries.entries) {
        if (b + 1 >= legs.length) continue;
        final key = _keyOf(legs[b], legs[b + 1]);
        v == null ? _bound.remove(key) : _bound[key] = v;
      }
    });
    if (service != null && result.also.isNotEmpty) {
      final ranges = [for (final r in result.also) t.span(a: labels[r.from].from, b: labels[r.to].to)].join(t.listSep);
      showNotice(messenger, t.serviceBundled(range: ranges, name: nameIn(serviceNames, service)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(todayProvider);
    // 곧 탈 승차권의 「타면 새 구간」이 이 값을 읽는다
    ref.listen(unitHitsProvider, (_, _) {});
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
      // 겹친 묶음(§7.2)은 사용자가 후보를 고를 때까지 고르지 않은 채다
      final unpicked = widget.edit != null && _overlapped && _route.cleared;
      _route.resetForQuery();
      _route.cleared = unpicked;
    }
    // 경유가 없으면 기본 후보(목록 1번)는 UI isolate에서 바로 찾는다. 경유가 있으면 기본 후보도 작업 isolate에서 온다
    final direct = query == null || query.via.isNotEmpty ? null : ref.watch(journeyProvider((from: query.from, to: query.to, date: date)));
    final answer = query == null ? null : ref.watch(journeyChoicesProvider(query)).value;
    final reading = query == null ? null : ref.watch(journeyDisplayProvider(query));
    final read = reading?.value;
    // 읽기에 실패했거나 작업 isolate가 찾다가 실패했다(null). 찾는 중 표시로 남기지 않는다
    final failed = reading != null && read == null && (reading.hasError || (reading.hasValue && !reading.isLoading));
    final result = direct?.preferred ?? answer?.choices.preferred ?? answer?.choices.first;
    final first = result is Journey ? result : null;
    final listed = read != null && read.choices.isNotEmpty;
    // 전체 수정: 저장된 경로를 쓰는 동안은 그것이 고른 경로다(엔진 후보는 다른 길을 고를 때만, §4.3)
    final edit = widget.edit;
    final stored = edit == null ? null : _stored(date);
    final editStored = stored != null && _route.stored;
    if (stored != null) {
      // 날짜를 바꾸면 칸 열이 달라질 수 있다(옮긴 선로 등). 고른 계통은 이어 쓴다
      final before = _route.storedKey;
      if (!_overlapped) _route.storedKey = stored.pathKey;
      _services[stored.pathKey] ??= _services[before] ?? [for (final leg in edit!.legs) leg.shownServiceId];
    }
    // 고른 후보: 표시가 오면 기억한 칸 열(선택 해제면 null), 오기 전에는 첫 후보
    final current = listed ? _route.currentIn(read) : null;
    final cleared = !editStored && (listed ? current == null : _route.cleared);
    // 1번은 바로 찾은 기본 후보와 같은 경로다(목록이 오기 전과 뒤에 같은 객체를 써 판정을 다시 읽지 않게)
    final journey = editStored
        ? stored
        : (listed
            ? (current == null ? null : (current == 0 && first != null ? first : read.choices[current].journey))
            : (cleared ? null : first));
    // 기억한 선택이 첫 후보가 아니면 목록이 올 때까지 저장하지 않는다(고른 적 없는 길이 저장되지 않게, 설계 §3.1)
    final waiting = !editStored && !listed && _route.chosen != null && _route.chosen != first?.pathKey;
    final named = journey == null ? null : ref.watch(legLabelsProvider(journey));
    final labels = named?.value;
    // 운휴·우회 안내의 노선 이름은 입력한 날 이름이다
    final dayBook = ref.watch(nameBookOnProvider(date == null ? null : DateSpan.parse(date).hi));
    String lineNames(List<String> lines) => lines.map((line) => nameIn(dayBook.lines, line)).join(' · ');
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
    final network = ref.watch(networkProvider);
    // 날짜를 고쳤으면 고치기 전의 경계 값을 같은 역의 경계로 옮긴다. 사용자가 바꾼 값은 사용자 값으로 남는다
    final stations = _stationKeys(network, legs);
    if (_before case final before? when !waiting) {
      for (final (i, station) in stations.indexed) {
        final mark = before.marks[station];
        if (mark == null || states[i].call?.toggle != true) continue;
        (mark.user ? _alight : _storedAlight).putIfAbsent(keys[i], () => mark.value);
      }
    }
    bool valueOf(int i) {
      final call = states[i].call;
      if (call == null) return true;
      return _alightOf(legs, i, call);
    }

    final loading = states.any((state) => state.loading);
    final routeMarks = ref.watch(routeMarksProvider).value;
    final sameNamed = ref.watch(sameNamedProvider).value ?? SameNames.none;
    final serviceNames = ref.watch(serviceNamesProvider).value ?? const <String, String>{};
    // 지금 값으로 구간 표시(고른 계통·직통 묶음). 판정을 다 읽은 뒤에만 정한다
    final calls = loading || journey == null ? null : [for (final s in states) s.call!];
    final alight = [for (var i = 0; i < states.length; i++) valueOf(i)];
    final transfers = [for (var i = 0; i + 1 < legs.length; i++) network.transferKind(legs[i].to, legs[i + 1].from, journey?.day)];
    final picks = journey == null ? const <String?>[] : (_services[journey.pathKey] ?? const <String?>[]);
    final touched = {for (var i = 0; i < keys.length; i++) if (_alight.containsKey(keys[i])) i};
    final marks = calls == null || journey == null
        ? null
        : legMarks(network, journey, calls, alighted: alight, picks: picks, marks: routeMarks, sameNamed: sameNamed);
    _storedShown = !editStored || calls == null || marks == null || labels == null
        ? null
        : (journey: stored, calls: calls, marks: marks, labels: labels);
    final display = read == null ? null : _applied(read);
    // 법적 노선 이름은 목록·그림과 같은 규칙이다
    final routeNames = display?.routeNames ?? const <String, String>{};
    String legalOf(int i) => display?.naming.of(labels![i].line, routeNames[legs[i].routeId]) ?? labels![i].line;
    // 똑같이 읽히는 다른 후보와 가르는 말. 목록과 같은 말을 그 구간 이름 뒤에 단다
    final notes = display == null || journey == null
        ? const <int, ChoiceNote>{}
        : {for (final c in display.choices) if (c.journey.pathKey == journey.pathKey) for (final note in c.notes.values) note.leg: note};
    final segments = marks == null || labels == null
        ? null
        : displaySegments(network, journey!, marks, labels, serviceNames: serviceNames, naming: display?.naming, routeNames: routeNames);
    // 저장하는 계통은 사용자가 고른 것만이다(자동 직통 계통은 표시만)
    final saved = marks == null ? const <String?>[] : [for (final m in marks) m.source == LegMarkSource.picked ? m.serviceId : null];
    // 「왕복」: 두 역이 같으면 없다. 고른 경로를 똑같이 돌아올 수 없으면 까닭을 보이고 끈다 (DESIGN §6.1)
    final oneStation = from != null && to != null && network.sameStation(from.node, to.node);
    final roundTripShown = edit == null && !oneStation;
    final wayBack = !roundTripShown || journey == null || calls == null ? null : _wayBack(journey, date, alight, saved);
    if (!roundTripShown || wayBack?.exact == false) _roundTrip = false;
    // 운휴·우회 안내는 질의의 첫 후보 것이다(新幹線 줄기를 1번으로 올려도 같다)
    final detour = switch (direct?.first ?? answer?.choices.first) { Journey(:final detour) => detour, _ => const <String>[] };
    final many = display != null && display.choices.length > 1;
    final figure = many && display.tree.branches.isNotEmpty;
    final forks = many && current != null ? display.forksOf(current) : ForkMarks.none;
    void openForks(Set<int> others) => _openChoices(query!, expand: true, highlight: others);
    final blocked = cleared || _route.pending;
    // 역·노선 이름이 비어 있는 동안은 무엇을 저장하는지 보이지 않아 막는다(이름을 읽지 못했으면 저장이 그 까닭을 알린다)
    final unnamed = named != null && !named.hasValue && !named.hasError;
    final canSave = journey != null && !writing && !loading && !waiting && !blocked && !unnamed && calls != null;
    final settled = calls == null || labels == null || waiting ? null : (
      lines: [
        for (final (i, label) in labels.indexed)
          if (i == 0 || label.line != labels[i - 1].line) label.line,
      ],
      marks: {
        for (final (i, call) in calls.indexed)
          // 저장된 경로의 경계는 모두 적어 둔 값이고, 나머지는 사용자가 바꾼 것만 옮긴다
          if (editStored || (call.toggle && _alight.containsKey(keys[i])))
            stations[i]: (value: alight[i], user: _alight.containsKey(keys[i]), name: labels[i].to),
      },
    );
    _settled = settled;
    // 전체 수정의 안내 줄
    final droppedService = marks != null && picks.indexed.any((e) => e.$2 != null && e.$1 < marks.length && marks[e.$1].source != LegMarkSource.picked);
    final refused = editStored && _dateTouched && calls != null && _refused(date, alight);
    final editNotes = edit == null
        ? const <String>[]
        : [
            if (!edit.sameDate && !_dateTouched) t.datesDiffer,
            if (_overlapped && cleared) t.overlapHint,
            if (editStored && _shape.kind == JourneyShapeKind.gap) t.gapNote,
            if (editStored && _shape.kind == JourneyShapeKind.pairMismatch) t.pairNote,
            if (edit.hasPieces && !editStored) t.splitMerged,
            if (droppedService) t.serviceCleared,
            if (settled != null) ..._dateNotes(t, settled.lines, {for (final (i, station) in stations.indexed) station: alight[i]}),
            // 탄 기록을 앞날로 옮기면 통계에서 빠진다고 알린다(기록 하나의 수정과 같다)
            if (isPlannedInput(date, today) && edit.members.any((ride) => !isPlannedInput(ride.dateInput, today))) context.t.planned.becomes,
          ];
    if (editStored && segments != null) _storedText = _summaryText(context.t, segments, stored, estimated: _estimated(network, stored));
    final saveRoute = journey;
    void onSave() => guarded(
          () => edit == null
              ? _save(saveRoute!, alight, saved, name: _routeName(context.t, segments), back: _roundTrip ? wayBack : null)
              : _saveEdit(saveRoute!, alight, saved, stored: editStored),
          failed: context.t.session.saveFailed,
        );
    return PopScope(
      canPop: edit == null || !_touched,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmDiscard();
      },
      child: Scaffold(
        appBar: AppBar(
          title: AppBarTitle(edit == null ? t.title : t.editTitle),
          actions: [
            if (edit != null) ...[
              TextButton(key: const ValueKey('journey-edit-save'), onPressed: canSave ? onSave : null, child: Text(t.editSave)),
              const SizedBox(width: 8),
            ],
          ],
        ),
        // 가로로 눕히면 노치가 옆에 온다. 목록은 아래 여백만 스스로 둔다
        body: SafeArea(
          top: false,
          bottom: false,
          child: ListView(
            children: [
              if (edit == null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                  child: NoWidowText(t.hint, style: text.bodySmall),
                ),
              _PickRow(label: t.from, value: from?.name, placeholder: t.choose, onTap: () => _pick(true)),
              for (final (i, via) in _via.indexed)
                _ViaRow(
                  label: _via.length > 1 ? t.viaN(n: i + 1) : t.via,
                  name: via.name,
                  change: _viaChange[i],
                  onChange: (value) => setState(() {
                    _leaveStored();
                    _viaChange[i] = value;
                  }),
                  onRemove: () => setState(() {
                    _leaveStored();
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
              _PickRow(
                label: t.to,
                value: to?.name,
                placeholder: t.choose,
                onTap: () => _pick(false),
                option: roundTripShown
                    ? _RoundTripBox(
                        value: _roundTrip,
                        onChanged: wayBack?.exact == false ? null : (value) => setState(() => _roundTrip = value),
                      )
                    : null,
              ),
              if (wayBack != null && !wayBack.exact)
                Padding(
                  key: const ValueKey('journey-way-back-blocked'),
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                  child: Builder(builder: (context) {
                    final reason = _wayBackText(t, wayBack, journey!, labels);
                    // 짧은 안내라 한국어는 낱말 단위로 접는다(「한 방 / 향」 방지)
                    return Text(
                      Localizations.localeOf(context).languageCode == 'ko' ? keepKoreanWords(reason) : noWidow(reason),
                      semanticsLabel: spoken(reason),
                      style: text.bodySmall?.copyWith(color: tokens.textMuted),
                    );
                  }),
                ),
              _PickRow(
                label: context.t.session.dateTitle,
                value: date == null ? context.t.session.dateUnknown : rideDateText(context, date, today),
                placeholder: context.t.session.dateUnknown,
                onTap: _editDate,
              ),
              LastTrainDayNote(dateInput: date, padding: const EdgeInsets.fromLTRB(24, 0, 24, 8)),
              const Divider(height: 1),
              if (failed && result == null)
                LoadError(reading.error, onRetry: () => _retry(query!))
              else if (query != null && result == null)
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
              if ((first != null || editStored) && (journey != null || cleared)) ...[
                // 운휴·우회 안내는 질의 단위로 한 번이다
                if (!editStored && detour.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                    child: Text(t.detour(lines: lineNames(detour)), style: text.bodySmall?.copyWith(color: tokens.textMuted)),
                  ),
                _ChoiceRow(
                  label: t.route,
                  summary: cleared
                      ? (name: t.noRoute, value: '')
                      : _summaryOf(context.t, segments, (journey ?? first)!,
                          lead: editStored ? t.storedRoute : null, estimated: _estimated(network, (journey ?? first)!)),
                  count: display != null && listed ? display.choices.length : (editStored && query == null ? 0 : null),
                  index: current,
                  muted: cleared,
                  failed: failed,
                  onTap: failed
                      ? () => _retry(query!)
                      : (many || (edit != null && listed) ? () => _openChoices(query!) : null),
                ),
                if (refused)
                  Padding(
                    key: const ValueKey('journey-edit-refused'),
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Theme.of(context).colorScheme.error),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(context.t.editRide.unridableHere,
                            style: text.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.error)),
                      ),
                    ),
                  ),
                if (edit != null && (editNotes.isNotEmpty || _touched))
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 0, 16, 8),
                    child: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      children: [
                        for (final note in editNotes)
                          Text(note, style: text.bodySmall?.copyWith(color: tokens.noticeSuspended.title)),
                        if (_touched)
                          TextButton.icon(
                            key: const ValueKey('journey-edit-reset'),
                            onPressed: _resetStored,
                            icon: const Icon(Icons.undo, size: 18),
                            label: Text(t.storedRestore),
                          ),
                      ],
                    ),
                  ),
                if (figure)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: FigureEntry(
                      key: const ValueKey('journey-figure-entry'),
                      display: display,
                      current: _route.figureIn(display),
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
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.end,
                          spacing: 12,
                          children: [
                            Text('${kmLabelOf(journey.meters, estimated: _estimated(network, journey))} km', style: text.titleLarge),
                            if (_roundTrip)
                              Text(
                                t.roundTripKm(km: kmLabelOf(journey.meters * 2, estimated: _estimated(network, journey))),
                                key: const ValueKey('journey-round-trip-km'),
                                style: text.titleMedium?.copyWith(color: tokens.textMuted),
                              ),
                          ],
                        ),
                        if (segments != null) ...[
                          Text(
                            _countText(t, segments, alight),
                            key: const ValueKey('journey-counts'),
                            style: text.bodySmall?.copyWith(color: tokens.textMuted),
                          ),
                          _HeaderStrip(segments: segments, calls: calls!, transfers: transfers, alight: alight),
                        ],
                      ],
                    ),
                  ),
                  // 역마다 한 줄. 구간 띠는 역 사이(같은 노선 계통 변경 경계도 줄로 둔다, v1.1.0 설계 §12.2)
                  JourneyStationRow(
                    name: StopTitle(labels?.first.from ?? ''),
                    role: StationRole.board,
                    forks: forks.atRow[0]?.length ?? 0,
                    onFork: forks.atRow[0] == null ? null : () => openForks(forks.atRow[0]!),
                  ),
                  for (final (i, leg) in legs.indexed) ...[
                    if (marks != null && labels != null && i < labels.length)
                      JourneyLegBand(
                        mark: marks[i],
                        name: shownLineName(service: serviceNames[marks[i].serviceId], line: legalOf(i)).name,
                        note: choiceNoteText(context, notes[i]),
                        legal: legalOf(i),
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
                        name: labels == null || i + 1 >= labels.length ? const StopTitle('') : StopTitle.change(transfers[i], labels[i].to, labels[i + 1].from),
                        role: StationRole.boundary,
                        call: states[i].call,
                        transfer: transfers[i],
                        loading: states[i].loading,
                        value: valueOf(i),
                        onChanged: (value) => setState(() {
                          _alight[keys[i]] = value;
                          _touched = true;
                        }),
                        forks: forks.atRow[i + 1]?.length ?? 0,
                        onFork: forks.atRow[i + 1] == null ? null : () => openForks(forks.atRow[i + 1]!),
                      ),
                  ],
                  JourneyStationRow(name: StopTitle(labels?.last.to ?? ''), role: StationRole.exit),
                  const SizedBox(height: 24),
                ],
                if (edit != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      // 지우기는 되돌릴 수 있어도 위험한 동작이라 경고 색이다
                      child: TextButton(
                        key: const ValueKey('journey-edit-delete'),
                        style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
                        onPressed: writing ? null : _deleteEdit,
                        child: Text(t.editDelete),
                      ),
                    ),
                  ),
              ] else if (result case final JourneyMiss miss)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Center(child: Text(_missText(context.t, miss, lineNames), textAlign: TextAlign.center)),
                ),
            ],
          ),
        ),
        // 「기록하기」는 붙박이. 막힌 까닭(선택 해제·조합 확인 중)을 단추 위에 적는다
        bottomNavigationBar: edit != null
            ? (blocked
                ? SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
                      child: Text(
                        _route.pending ? t.comboChecking : t.noRoute,
                        key: const ValueKey('journey-save-blocked'),
                        textAlign: TextAlign.center,
                        style: text.bodySmall?.copyWith(color: tokens.textMuted),
                      ),
                    ),
                  )
                : null)
            : first == null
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
                          onPressed: canSave ? onSave : null,
                          child: Text(saveLabel(context, date, today)),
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

/// 이어 탄 기록 전체 수정 화면(`/record/journey/:journeyKey`). 살아 있는 하위를 읽어 한 번에 기록 화면을 수정 모드로 연다.
/// 하위가 둘 미만이면(이미 지워짐 등) 「기록 없음」이다.
class JourneyEditScreen extends ConsumerStatefulWidget {
  const JourneyEditScreen({super.key, required this.journeyKey});

  final String journeyKey;

  @override
  ConsumerState<JourneyEditScreen> createState() => _JourneyEditScreenState();
}

class _JourneyEditScreenState extends ConsumerState<JourneyEditScreen> {
  /// 연 때의 하위. 한 번만 연다: 저장·삭제 뒤 하위가 다시 읽혀(둘 미만이 되기도 함) 닫는 중인 화면을 갈아 끼우지 않는다.
  JourneyEditSeed? _seed;

  @override
  Widget build(BuildContext context) {
    if (_seed case final seed?) return JourneyScreen(edit: seed);
    final opened = ref.watch(journeyEditSeedProvider(widget.journeyKey));
    final t = context.t;
    if (opened case AsyncValue(hasValue: true, value: final seed?)) return JourneyScreen(edit: _seed = seed);
    return Scaffold(
      appBar: AppBar(title: AppBarTitle(t.journey.editTitle)),
      body: switch (opened) {
        AsyncValue(hasValue: true) => LoadError.missing(t.editRide.missing),
        AsyncValue(hasError: true, :final error) => LoadError(error, onRetry: () => ref.invalidate(journeyEditSeedProvider(widget.journeyKey))),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}

/// 재구성 저장 전 확인 (§4.5): 지워질 하위 가운데 메모·답이 있는 것과, 메모가 다른 구간으로 옮겨지는 하위.
class _EditConfirmDialog extends StatelessWidget {
  const _EditConfirmDialog({required this.edit, required this.lost, required this.moved});

  final JourneyEditSeed edit;
  final List<Ride> lost;
  final List<Ride> moved;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final text = Theme.of(context).textTheme;
    String line(Ride ride) {
      final names = edit.namesOf(ride);
      return '${names.line} · ${t.journey.span(a: names.from, b: names.to)}';
    }

    return AlertDialog(
      scrollable: true,
      title: Text(t.journey.editConfirm),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: [
          if (lost.isNotEmpty) ...[
            NoticeText(t.journey.memoLoss(n: lost.length), style: text.titleSmall),
            for (final ride in lost) Text(line(ride), style: text.bodySmall),
          ],
          if (moved.isNotEmpty) ...[
            if (lost.isNotEmpty) const SizedBox(height: 8),
            Text(t.journey.memoMoved, style: text.titleSmall),
            for (final ride in moved) Text(line(ride), style: text.bodySmall),
          ],
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(t.editRide.keepEditing)),
        TextButton(onPressed: () => Navigator.pop(context, true), child: Text(t.journey.editSave)),
      ],
    );
  }
}

/// 상세 머리의 「노선 n · 환승 n회」. 목록 타일과 같은 셈이다: 노선은 표시 구간 수, 환승은 지금 스위치 값의 [shownTransfersOf]다.
String _countText(Translations$journey$ko t, List<DisplaySegment> segments, List<bool> alight) {
  final changes = shownTransfersOf(segments, alight);
  return [t.linesCount(n: segments.length), if (changes == 0) t.changesNone else t.changes(n: changes)].join(' · ');
}

/// 상세 머리 띠: 지금 값의 표시 구간(내림 = 틈, 직통 = 금, 도보 = 점). 표시 구간이 하나여도 목록처럼 한 줄로 그린다.
class _HeaderStrip extends StatelessWidget {
  const _HeaderStrip({required this.segments, required this.calls, required this.transfers, required this.alight});

  final List<DisplaySegment> segments;
  final List<BoundaryCall> calls;

  /// 경계마다 환승의 갈래.
  final List<TransferKind?> transfers;
  final List<bool> alight;

  @override
  Widget build(BuildContext context) => RouteStrip(
        height: 8,
        pieces: [
          for (final (k, s) in segments.indexed) StripPiece(hueBands(s.hues, routeNeutral(context, k))),
        ],
        cuts: [
          for (final s in segments.take(segments.length - 1))
            if (stopMarkOf(calls[s.last], transfers[s.last]) == StopMark.walk)
              StripCut.walk
            else
              s.last < alight.length && alight[s.last] ? StripCut.alight : StripCut.through,
        ],
      );
}

/// km가 추정인 구간이 있다.
bool _estimated(Network network, Journey journey) => journey.legs.any(
    (leg) => network.kmEstimatedBetween(leg.lineId, leg.from, leg.to, date: journey.dated ? journey.day : null));

/// 경로의 노선 자리: 첫 표시 이름과, 구간이 둘 이상이면 「외 n」.
String? _routeName(Translations t, List<DisplaySegment>? segments) => segments == null || segments.isEmpty
    ? null
    : [segments.first.name, if (segments.length > 1) t.journey.linesMore(n: segments.length - 1)].join(' ');

/// 경로 줄의 요약: 고른 후보의 첫 표시 이름(계통을 고르면 계통 이름, 구간이 둘 이상이면 「외 n」)과 km. [estimated]면 km에 `?`를 단다.
String _summaryText(Translations t, List<DisplaySegment>? segments, Journey journey, {bool estimated = false}) {
  final (:name, :value) = _summaryOf(t, segments, journey, estimated: estimated);
  return '$name$value';
}

/// 요약을 이름과 줄이지 않을 뒤(「외 n · km」)로 나눈 것. [lead]는 이름 앞의 말(「저장된 경로」)이다.
({String name, String value}) _summaryOf(Translations t, List<DisplaySegment>? segments, Journey journey, {String? lead, bool estimated = false}) {
  final km = '${kmLabelOf(journey.meters, estimated: estimated)} km';
  if (segments == null || segments.isEmpty) return lead == null ? (name: km, value: '') : (name: lead, value: ' · $km');
  final more = segments.length > 1 ? ' ${t.journey.linesMore(n: segments.length - 1)}' : '';
  return (name: [?lead, segments.first.name].join(' · '), value: '$more · $km');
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

/// 노선을 보지 않는 경계의 열쇠: 앞 구간이 끝난 역, 뒤 구간이 시작한 역(역 묶음), 그 역을 몇 번째 지나는가.
typedef _StationKey = (String x, String y, int nth);

List<_StationKey> _stationKeys(Network network, List<JourneyLeg> legs) {
  final groupOf = stationGroupOf(network);
  final out = <_StationKey>[];
  for (var i = 0; i + 1 < legs.length; i++) {
    final x = groupOf(legs[i].to);
    final y = groupOf(legs[i + 1].from);
    out.add((x, y, out.where((k) => k.$1 == x && k.$2 == y).length));
  }
  return out;
}

/// 같은 길로 돌아올 수 없는 까닭. 역 이름은 구간 이름표에서 찾는다.
String _wayBackText(Translations$journey$ko t, WayBack back, Journey journey, List<({String line, String from, String to})>? labels) {
  switch (back.block) {
    case WayBackBlock.oneWay:
      return t.wayBackOneWay;
    case WayBackBlock.stopDirection:
      for (final (i, leg) in journey.legs.indexed) {
        if (labels == null || i >= labels.length) break;
        if (leg.from == back.node) return t.wayBackStop(name: labels[i].from);
        if (leg.to == back.node) return t.wayBackStop(name: labels[i].to);
      }
      return t.wayBackOther;
    case WayBackBlock.other || null:
      return t.wayBackOther;
  }
}

/// 도착 줄의 「왕복」 체크 상자. 글자까지 한 단추이고 줄(역 고르기)을 누르지 않는다. [onChanged]가 null이면 끌 수도 켤 수도 없다.
class _RoundTripBox extends StatelessWidget {
  const _RoundTripBox({required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final onChanged = this.onChanged;
    final text = Theme.of(context).textTheme;
    // 체크 상자와 글자를 한 칸으로 읽는다
    return MergeSemantics(
      child: InkWell(
        key: const ValueKey('journey-round-trip'),
        borderRadius: BorderRadius.circular(8),
        // 막혔을 때도 누름을 여기서 받는다. 비워 두면 줄이 받아 역 고르기가 열린다
        onTap: () => onChanged?.call(!value),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 4,
              children: [
                SizedBox.square(
                  dimension: 24,
                  child: Checkbox(value: value, onChanged: onChanged == null ? null : (_) => onChanged(!value)),
                ),
                Flexible(
                  child: Text(
                    context.t.journey.roundTrip,
                    style: text.bodyMedium?.copyWith(color: onChanged == null ? context.tokens.textClosed : context.tokens.text),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 고르는 줄 하나(출발역·도착역·날짜). 고른 값은 본문 색, 아직 고르지 않았으면 흐린 「선택」이고 오른쪽에 화살표가 있다.
/// 세 줄이 같은 꼴이라 어느 것이 눌리는 줄인지 한눈에 보인다
class _PickRow extends StatelessWidget {
  const _PickRow({required this.label, required this.value, required this.placeholder, required this.onTap, this.option});

  final String label;

  /// 고른 값. null이면 아직 고르지 않았다
  final String? value;
  final String placeholder;
  final VoidCallback onTap;

  /// 이름 바로 오른쪽의 단추(도착 줄의 「왕복」). 있으면 역 이름은 남는 폭만 쓰고 모자라면 두 줄이다.
  final Widget? option;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    if (option case final option?) {
      return ListTile(
        minVerticalPadding: 4,
        title: LayoutBuilder(
          builder: (context, box) => Row(
            children: [
              Text(label),
              const SizedBox(width: 4),
              // 글자가 아주 넓어도 역 이름 자리를 남긴다. 모자라면 단추 이름이 줄을 바꾼다
              ConstrainedBox(constraints: BoxConstraints(maxWidth: box.maxWidth * .6), child: option),
              const SizedBox(width: 4),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, room) => Text(
                    value == null ? placeholder : noWidow(value!),
                    semanticsLabel: value ?? placeholder,
                    maxLines: 2,
                    textAlign: TextAlign.end,
                    overflow: TextOverflow.ellipsis,
                    // 긴 로마자 낱말은 낱말 가운데서 끊지 않게 줄인다(「Shimonosek/i」)
                    style: fitLongWord(context, value ?? placeholder,
                        text.bodyMedium?.copyWith(color: value == null ? tokens.textMuted : tokens.text), room.maxWidth),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Icon(Icons.chevron_right, color: tokens.textMuted),
            ],
          ),
        ),
        onTap: onTap,
      );
    }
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

/// 경유 줄 (경로 후보 설계 §3.1). 역 이름(폭 40%까지), 「여기서 환승」 작은 스위치, 빼기 단추. 큰 글자·좁은 폭에서는 스위치와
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
    final nameStyle = text.bodyMedium?.copyWith(color: tokens.text);
    final noteStyle = text.labelSmall?.copyWith(color: tokens.textMuted);
    final shown = Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.end, style: nameStyle);
    final toggle = MergeSemantics(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          Flexible(child: Text(t.viaChange, style: noteStyle)),
          Switch(value: change, onChanged: onChange, materialTapTargetSize: MaterialTapTargetSize.shrinkWrap),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 4, 8, 4),
      child: LayoutBuilder(builder: (context, box) {
        // 이름과 스위치가 한 줄에 들지 않으면 스위치만 다음 줄로 내린다. 이름은 늘 「경유 n」과 같은 줄이다(이름만 위로 올라가 보이던 것).
        // 스위치 60, 닫기 단추 48, 사이 8·8·8·4
        final room = box.maxWidth - textWidth(context, label, text.bodyLarge) - textWidth(context, t.viaChange, noteStyle) - 60 - 48 - 28 - 2;
        final one = textWidth(context, name, nameStyle) <= room;
        final head = Row(
          spacing: 8,
          children: [
            Text(label, style: text.bodyLarge),
            Expanded(child: shown),
            if (one) toggle,
            IconButton(icon: const Icon(Icons.close), tooltip: t.viaRemove, onPressed: onRemove),
          ],
        );
        if (one) return head;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [head, Padding(padding: const EdgeInsetsDirectional.only(end: 56), child: toggle)],
        );
      }),
    );
  }
}

/// 경로 줄 (경로 후보 설계 §3.1). 경로가 있으면 처음부터 있고, 찾는 동안·찾은 뒤 높이가 같다.
/// 찾는 중이면 오른쪽에 작은 진행 표시이고 누를 수 없다. 찾지 못하고 실패하면 「다시 시도」다. 다 찾으면 「i/n ›」이고, 후보가 하나면 화살표·누름이 없다(처음 쓰는 사용자 단순화).
/// 선택 해제면 요약이 흐린 「경로 미선택」이고 번호 없이 화살표만 있다.
class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow({
    required this.label,
    required this.summary,
    required this.count,
    required this.index,
    required this.onTap,
    this.muted = false,
    this.failed = false,
  });

  final String label;

  /// 노선 이름과 「외 n · km」. 좁으면 이름만 줄인다.
  final ({String name, String value}) summary;

  /// 후보 수. null이면 찾는 중이다.
  final int? count;

  /// 고른 후보 번호. null이면 선택 해제다.
  final int? index;
  final VoidCallback? onTap;
  final bool muted;

  /// 다른 후보를 읽지 못했다. 오른쪽이 「다시 시도」이고 [onTap]이 다시 찾는다.
  final bool failed;

  @override
  Widget build(BuildContext context) {
    final t = context.t.journey;
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final count = this.count;
    final index = this.index;
    final end = failed
        ? Text(context.t.start.retry, semanticsLabel: '${context.t.app.loadFailed}, ${context.t.start.retry}', style: text.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.primary))
        : count == null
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
        final roomy = textWidth(context, label, DefaultTextStyle.of(context).style) < box.maxWidth / 2;
        return Row(
          spacing: 12,
          children: [
            if (roomy) ...[
              Text(label),
              Expanded(
                child: NameValueText(
                    name: summary.name,
                    value: summary.value,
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
    final found = value.isEmpty ? null : ref.watch(lineSearchProvider(value));
    final rows = found?.value ?? const <SearchRow>[];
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
      String name(StationLine line) => nameIn(book.lines, line.lineId);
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
    // Dialog.fullscreen은 키보드 높이만큼 안쪽으로 줄어 iOS 키보드의 둥근 모서리 뒤로 어두운 막이 비친다. Scaffold만 두면 바탕이 끝까지 깔린다
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          autofocus: true,
          autocorrect: false,
          // enableSuggestions: false는 안드로이드에서 visiblePassword 입력이 되어 Gboard가 한국어·일본어를 끈다
          decoration: InputDecoration(hintText: t.stationHint, border: InputBorder.none),
          onChanged: (value) => setState(() => _text = value),
        ),
      ),
      body: switch (found) {
        AsyncValue(hasValue: false, hasError: true, :final error) => LoadError(error, onRetry: () => ref.invalidate(lineSearchProvider(value))),
        AsyncValue(hasValue: true) when stations.isEmpty => Center(
            child: SingleChildScrollView(padding: const EdgeInsets.all(24), child: Text(context.t.search.none, textAlign: TextAlign.center)),
          ),
        _ => ListView.builder(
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
      },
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
            text: TextSpan(text: text, style: drawnStyle(context, style ?? DefaultTextStyle.of(context).style)),
            textDirection: direction,
            textScaler: scaler,
            // 글자 언어를 넣어야 화면과 같은 글꼴로 잰다
            locale: Localizations.maybeLocaleOf(context),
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
