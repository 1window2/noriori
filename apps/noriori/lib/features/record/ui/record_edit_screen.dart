import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/session_providers.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/load_error.dart';
import '../../../app/widgets/tap_semantics.dart';
import '../../../app/widgets/undo_snack.dart';
import '../../../i18n/strings.g.dart';
import '../controller/line_search_controller.dart' show SearchRow;
import '../controller/record_list_controller.dart';
import '../controller/record_session_controller.dart';
import '../controller/service_session_controller.dart';
import 'line_search_screen.dart';
import 'record_session_screen.dart';
import 'record_split_screen.dart';
import 'service_session_screen.dart';
import 'ride_tile.dart' show EndDot;
import 'session_date.dart' show DateAnswer, PlannedPill, SessionDateDialog, plannedLabel, rideDateRefusal, showUnridable;
import 'session_save_bar.dart' show relocationLabel;
import '../../../app/log.dart';
import '../../../app/widgets/notice_snack.dart';

/// 기록 수정과 재해석 답변 (ARCHITECTURE §2.3 `/record/:rideId`).
class RecordEditScreen extends ConsumerWidget {
  const RecordEditScreen({super.key, required this.rideId});

  final String rideId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ride = ref.watch(rideProvider(rideId));
    final t = context.t.editRide;
    // 기록을 찾으면 폼이 저장 단추가 든 앱 바와 함께 제 Scaffold를 그린다
    if (ride case AsyncValue(hasValue: true, value: final found?)) return _Form(ride: found);
    return Scaffold(
      appBar: AppBar(title: Text(t.title)),
      body: switch (ride) {
        AsyncValue(hasValue: true) => Center(child: Text(t.missing)),
        AsyncValue(hasError: true, :final error) => LoadError(error, onRetry: () => ref.invalidate(rideProvider(rideId))),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}

/// 구간이 없거나 가져오기에서 노선을 찾지 못한 기록. 노선을 새로 골라 고친다.
bool _needsLine(Network network, List<RideLeg> legs) =>
    legs.isEmpty || legs.first.routeId.value == unmatchedRef || !network.routes.containsKey(legs.first.routeId.value);

/// 순환 계통을 같은 역에서 여러 바퀴 돈 기록 (DESIGN §2.8 G).
bool _isLaps(Network network, List<RideLeg> legs) {
  if (legs.length < 2) return false;
  final first = legs.first;
  if (first.fromNode != first.toNode || !(network.routes[first.routeId.value]?.closed ?? false)) return false;
  return legs.every((leg) => leg.routeId == first.routeId && leg.fromNode == first.fromNode && leg.toNode == first.toNode);
}

/// 한 선택기 줄(같은 노선 계통·이관 노선)이 모든 구간과 두 끝역을 품는 기준 계통을 찾는다.
/// 이관 구간 역에서 출발하면 첫 구간이 이어받은 노선 계통이라 첫 구간만으로 판정하면 놓친다.
String? _anchorRoute(Network network, List<RideLeg> legs) {
  final selector = SelectorBuilder(network);
  final seen = <String>{};
  for (final leg in legs) {
    final id = leg.routeId.value;
    if (!seen.add(id)) continue;
    final route = network.routes[id];
    if (route == null) continue;
    final strip = {id, ...network.routesOfLine(route.lineId), ...selector.handRoutes(id)};
    if (!legs.every((item) => strip.contains(item.routeId.value))) continue;
    bool stopsAt(String node) =>
        strip.any((r) => network.routes.containsKey(r) && network.stops(r).any((stop) => stop.node == node));
    if (stopsAt(legs.first.fromNode.value) && stopsAt(legs.last.toNode.value)) return id;
  }
  return null;
}

/// 기록 수정에서 구간을 역 선택기로 다시 고를 수 있는가.
///
/// 구간이 없거나 노선을 찾지 못한 가져오기 기록은 노선을 새로 골라 고친다.
/// 구간이 하나, 여러 바퀴, 한 노선의 여러 계통, 한 선택기 줄(같은 노선의 계통·이관 노선)로 이어진 구간이면 된다.
/// 여러 노선을 한 번에 기록한 것은 아니다. 운행 계통 기록도 한 선택기 줄에 들면 된다(구간을 바꾸면 운행 계통을 지운다).
/// 여러 노선에 걸친 운행 계통 기록은 계통 입력 화면으로 다시 고른다([canRepickService]).
bool canEditRoute(Network network, Ride ride) {
  final legs = ride.legs;
  if (ride.serviceId != null && legs.isEmpty) return false;
  if (legs.isEmpty || legs.first.routeId.value == unmatchedRef) return true;
  if (legs.length == 1) return true;
  if (_isLaps(network, legs)) return true;
  if (legs.every((leg) => leg.lineId == legs.first.lineId)) return true;
  for (var i = 0; i + 1 < legs.length; i++) {
    if (legs[i].toNode != legs[i + 1].fromNode) return false;
  }
  return _anchorRoute(network, legs) != null;
}

/// 역 선택기로 고칠 수 없는 운행 계통 기록을 계통 입력 화면으로 다시 고를 수 있는가. 그 계통이 지금 판에 있어야 한다.
bool canRepickService(Network network, Ride ride) {
  final id = ride.serviceId;
  return id != null && !canEditRoute(network, ride) && network.data.services.any((service) => service.id == id.value);
}

/// 저장된 구간으로 선택기를 여는 값.
EditRouteSeed _seedOf(Network network, List<RideLeg> legs, String? dateInput, RideId ride) {
  final first = legs.first;
  final last = legs.last;
  final crossLine = legs.length > 1 && !legs.every((leg) => leg.lineId == first.lineId);
  final anchorId = crossLine ? _anchorRoute(network, legs) : null;
  final anchor = anchorId == null ? null : network.routes[anchorId];
  return EditRouteSeed(
    lineId: anchor?.lineId ?? first.lineId.value,
    routeId: anchor?.id ?? first.routeId.value,
    fromNode: first.fromNode.value,
    toNode: last.toNode.value,
    lastRouteId: anchor?.id ?? last.routeId.value,
    dateInput: dateInput,
    direction: first.direction,
    laps: _isLaps(network, legs) ? legs.length : 1,
    editingRideId: ride,
  );
}

class _Form extends ConsumerStatefulWidget {
  const _Form({required this.ride});

  final Ride ride;

  @override
  ConsumerState<_Form> createState() => _FormState();
}

class _FormState extends ConsumerState<_Form> {
  late final _date = TextEditingController(text: widget.ride.dateInput?.replaceAll('-XX', ''));
  late final _times = TextEditingController(text: widget.ride.times);
  late final _train = TextEditingController(text: widget.ride.trainName);
  late final _car = TextEditingController(text: widget.ride.carNo);
  late final _note = TextEditingController(text: widget.ride.note);
  late bool _fromAlighted = widget.ride.fromAlighted;
  late bool _toAlighted = widget.ride.toAlighted;

  /// 고른 갈아탄 역. 구간을 바꿔 그 역을 지나지 않게 되어도 지우지 않는다: 원래대로 돌리면 다시 보인다. 저장은 지나는 역만이다
  late final _transfers = {for (final node in widget.ride.transferNodes) node.value};
  final _answers = <String, _Answer>{};

  /// 고치는 중인 구간. 처음에는 저장된 구간이다.
  late List<RideLeg> _legs = widget.ride.legs;

  /// 선택기가 구간을 판정한 날. 구간의 이름과 경로 답은 이 날의 것이다.
  String? _pickedDate;

  /// 고친 구간이 운행 계통 입력에서 왔다. 저장해도 운행 계통을 지우지 않는다.
  bool _keepService = false;
  bool _badDate = false;
  bool _saving = false;

  /// 저장·삭제·버리기로 화면을 닫는 중이다. 닫기를 묻지 않는다.
  bool _leaving = false;

  late final _fields = [_date, _times, _train, _car, _note];

  /// 마지막으로 읽은 지나는 역. 구간·날짜를 바꿔 다시 읽는 동안 갈아탄 역 칸이 사라졌다 나타나지 않게 한다
  Map<String, String> _lastStops = const {};

  @override
  void initState() {
    super.initState();
    // 칸의 글이 바뀌면 구간 카드(탈 수 있는지)·닫기 확인이 바로 따라온다
    for (final field in _fields) {
      field.addListener(_changed);
    }
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    for (final field in _fields) {
      field
        ..removeListener(_changed)
        ..dispose();
    }
    super.dispose();
  }

  String? _text(TextEditingController field) {
    final value = field.text.trim();
    return value.isEmpty ? null : value;
  }

  static String? _plain(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  bool get _legsChanged => draftLegsKey(_legs) != draftLegsKey(widget.ride.legs);

  /// 날짜 칸의 글을 탑승일로 읽는다. 1년 뒤까지의 앞날을 하루로 받는다(「곧 탈 구간」, DESIGN §5.5).
  ///
  /// 칸을 고치지 않았으면 저장된 날짜 그대로다: 1년보다 먼 날짜로 들어온 기록도 메모·시각만 고쳐 저장할 수 있다.
  /// 읽을 수 없으면 [FormatException].
  String? _readDate(String text) {
    final stored = widget.ride.dateInput;
    if (stored != null && text.trim() == stored.replaceAll('-XX', '')) return stored;
    final today = ref.read(todayProvider);
    return parseRideInput(text, today: today, horizon: futureHorizon(today));
  }

  /// 날짜 칸의 값. 날짜로 읽히지 않으면 `valid`가 거짓이다.
  ({bool valid, String? value}) get _parsed {
    try {
      return (valid: true, value: _readDate(_date.text));
    } on FormatException {
      return (valid: false, value: null);
    }
  }

  /// 판정에 쓰는 탑승일. 칸이 날짜로 읽히지 않으면 저장된 날짜다.
  String? get _draftDate {
    final parsed = _parsed;
    return parsed.valid ? parsed.value : widget.ride.dateInput;
  }

  /// 고치는 중인 기록. 저장된 기록에 고친 구간·탑승일·칸·답을 얹는다. [answered]가 거짓이면 경로 답을 얹지 않는다(질문을 만든다).
  Ride _build(String? date, {bool answered = true, List<NodeId>? transfers, List<RideLeg>? legs}) {
    final ride = widget.ride;
    final changed = _legsChanged;
    var after = ride.edited(
      dateInput: date,
      times: _text(_times),
      trainName: _text(_train),
      carNo: _text(_car),
      note: _text(_note),
      fromAlighted: _fromAlighted,
      toAlighted: _toAlighted,
      transferNodes: transfers,
      legs: changed ? legs ?? _legs : null,
      clearService: changed && ride.serviceId != null && !_keepService,
    );
    if (!answered) return after;
    for (final MapEntry(:key, value: answer) in _answers.entries) {
      after = after.answered(
        (leg) => _legKey(leg) == key,
        direction: answer.direction,
        asOf: answer.asOf,
        unknown: answer.unknown,
      );
    }
    return after;
  }

  Ride get _draft => _build(_draftDate);

  /// 고친 것이 있는가. 있으면 닫기 전에 묻는다.
  bool get _dirty {
    final ride = widget.ride;
    return _date.text.trim() != (ride.dateInput?.replaceAll('-XX', '') ?? '') ||
        _text(_times) != _plain(ride.times) ||
        _text(_train) != _plain(ride.trainName) ||
        _text(_car) != _plain(ride.carNo) ||
        _text(_note) != _plain(ride.note) ||
        _fromAlighted != ride.fromAlighted ||
        _toAlighted != ride.toAlighted ||
        !setEquals(_transfers, {for (final node in ride.transferNodes) node.value}) ||
        _answers.isNotEmpty ||
        _legsChanged;
  }

  /// 나눌 수 있는 역이 있는 기록인가. 저장된 기록이 해석되고(ok) 끊을 수 있는 안쪽 역이 하나라도 있어야 한다.
  /// 기록마다 한 번만 펼친다.
  (Ride, bool)? _splitsCache;
  bool _splitsOf(Network network, Ride ride) {
    final cached = _splitsCache;
    if (cached != null && identical(cached.$1, ride)) return cached.$2;
    var can = false;
    try {
      can = RideInterpreter(network).ride(ride).status == ResolveStatus.ok &&
          splittableStops(ride, network).stops.any((stop) => stop.canCut);
    } on Object catch (error) {
      logFailure('나눌 역 읽기 실패', error);
    }
    _splitsCache = (ride, can);
    return can;
  }

  /// 경로가 갈려 답이 필요한 구간. 같은 구간을 여러 번 돌았으면 한 번만 묻는다.
  /// 고치는 중인 구간과 탑승일로 묻는다(답은 얹지 않는다: 얹으면 갈리지 않아 질문이 사라진다).
  List<_Question> _questionsOf(Ride draft) {
    final raw = draft.dateInput;
    final date = raw == null ? null : DateSpan.parse(raw);
    final resolver = RouteResolver(ref.read(networkProvider));
    final out = <String, _Question>{};
    for (final leg in draft.legs) {
      Expansion record({String? direction}) => resolver.record(
            leg.routeId.value,
            leg.fromNode.value,
            leg.toNode.value,
            date: date,
            direction: direction ?? leg.direction,
            askDirection: true,
          );
      final open = record();
      if (open.status != ResolveStatus.needsInput) continue;
      final Iterable<_Answer> answers = open.reason == ExpandReason.ambiguousPath
          ? [
              for (final direction in const [seqUp, seqDown])
                if (record(direction: direction).meters case final meters?)
                  _Answer(direction: direction, meters: meters),
            ]
          : [for (final option in open.options) _Answer(asOf: option.asOf, meters: option.meters)];
      out[_legKey(leg)] = _Question(
        leg,
        answers.toList(),
        byDirection: open.reason == ExpandReason.ambiguousPath,
        options: open.options,
      );
    }
    return out.values.toList();
  }

  /// 고른 답인가. 고르지 않았으면 구간에 남은 답이다. 그 답은 그 구간을 판정한 날과 탑승일이 같을 때만 유효하다
  bool _chosen(RideLeg leg, _Answer answer, String? draftDate) {
    final picked = _answers[_legKey(leg)];
    if (picked != null) return picked == answer;
    final valid = _legsChanged ? draftDate == _pickedDate : draftDate == widget.ride.dateInput;
    return valid && ((answer.unknown && leg.resolveUnknown) || (answer.asOf != null && answer.asOf == leg.resolveAsOf));
  }

  /// 날짜 대화상자를 열어 고른 값을 칸에 적는다. 칸의 글이 날짜로 읽히지 않으면 빈 대화상자에서 시작한다
  Future<void> _pickDate() async {
    String? current;
    try {
      current = _readDate(_date.text);
    } on FormatException {
      current = null;
    }
    final result = await showDialog<DateAnswer>(
      context: context,
      builder: (context) => SessionDateDialog(current: current, today: ref.read(todayProvider), firstYear: ref.read(floorYearProvider), allowFuture: true),
    );
    if (result == null || !mounted) return;
    setState(() {
      _date.text = result.value?.replaceAll('-XX', '') ?? '';
      _badDate = false;
    });
  }

  /// 기록 수정의 역 선택기. 기록 탭의 입력 상태를 건드리지 않게 제 범위로 덮어 연다 (ARCHITECTURE §2.4).
  Future<DraftReady?> _openPicker(EditRouteSeed seed, {SearchRow? line}) => Navigator.of(context).push<DraftReady>(
        MaterialPageRoute(
          builder: (context) => ProviderScope(
            overrides: [recordSessionProvider.overrideWith(RecordSessionController.new)],
            child: RecordSessionScreen(edit: seed, editLine: line),
          ),
        ),
      );

  /// 구간 카드를 눌렀다. 노선을 모르는 기록은 노선부터 고른다.
  Future<void> _editRoute() async {
    final network = ref.read(networkProvider);
    final date = _draftDate;
    final DraftReady? result;
    if (_needsLine(network, _legs)) {
      final row = await Navigator.of(context).push<SearchRow>(
        MaterialPageRoute(builder: (context) => LineSearchScreen(onPick: (row) => Navigator.pop(context, row))),
      );
      if (row == null || !mounted) return;
      result = await _openPicker(
        EditRouteSeed(lineId: row.lineId, routeId: row.routeId, dateInput: date, editingRideId: widget.ride.rideId),
        line: row,
      );
    } else {
      result = await _openPicker(_seedOf(network, _legs, date, widget.ride.rideId));
    }
    if (result == null || !mounted) return;
    _apply(result);
  }

  /// 여러 노선에 걸친 운행 계통 기록을 계통 입력 화면으로 다시 고른다. 기록 탭의 입력 상태를 건드리지 않게 제 범위로 덮어 연다.
  Future<void> _editService() async {
    final service = widget.ride.serviceId;
    if (service == null) return;
    final result = await Navigator.of(context).push<DraftReady>(
      MaterialPageRoute(
        builder: (context) => ProviderScope(
          overrides: [serviceSessionProvider.overrideWith(ServiceSessionController.new)],
          child: ServiceSessionScreen(
            serviceId: service.value,
            edit: ServiceEditSeed(legs: _legs, dateInput: _draftDate, editingRideId: widget.ride.rideId),
          ),
        ),
      ),
    );
    if (result == null || !mounted) return;
    _apply(result);
  }

  /// 「기록 나누기」. 저장된 기록을 나눈다. 나누면 이 화면도 닫고 부른 곳(목록·여정·활동)으로 돌아간다.
  Future<void> _split() async {
    final router = GoRouter.of(context);
    final done = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (context) => RecordSplitScreen(ride: widget.ride)),
    );
    if (done != true || !mounted) return;
    setState(() => _leaving = true);
    router.pop();
  }

  /// 선택기가 돌려준 구간을 넣는다. 바뀐 끝의 승하차만 선택기의 값으로 바꾸고, 그대로인 끝은 고친 값을 둔다.
  /// 출발과 도착을 맞바꿨으면(⇄) 두 끝의 승하차도 함께 맞바꾼다. 새 끝이 승하차할 수 없는 노드면 통과다.
  void _apply(DraftReady result) {
    final previous = _legs;
    final swapped = previous.isNotEmpty &&
        result.legs.first.fromNode == previous.last.toNode &&
        result.legs.last.toNode == previous.first.fromNode &&
        previous.first.fromNode != previous.last.toNode;
    setState(() {
      if (swapped) {
        final (from, to) = (_toAlighted, _fromAlighted);
        _fromAlighted = result.fromAlighted && from;
        _toAlighted = result.toAlighted && to;
      } else {
        if (previous.isEmpty || result.legs.first.fromNode != previous.first.fromNode) _fromAlighted = result.fromAlighted;
        if (previous.isEmpty || result.legs.last.toNode != previous.last.toNode) _toAlighted = result.toAlighted;
      }
      _legs = result.legs;
      _keepService = result.preserveService;
      _pickedDate = result.dateInput;
      _date.text = result.dateInput?.replaceAll('-XX', '') ?? '';
      _badDate = false;
      _answers.clear();
    });
  }

  /// `원래대로`. 구간과 두 끝의 승하차를 저장된 값으로 돌린다. 고른 갈아탄 역은 그대로다.
  void _reset() => setState(() {
        _legs = widget.ride.legs;
        _keepService = false;
        _pickedDate = null;
        _fromAlighted = widget.ride.fromAlighted;
        _toAlighted = widget.ride.toAlighted;
        _answers.clear();
      });

  /// 구간 이름을 [date]의 이름으로 다시 적는다. 선택기에서 고른 뒤 탑승일을 또 바꿨을 때만 쓴다.
  Future<List<RideLeg>> _relabel(List<RideLeg> legs, String? date) async {
    final network = ref.read(networkProvider);
    final day = date == null ? null : normalizeRideDate(DateSpan.parse(date), floor: network.floorDate)?.lo;
    final book = ref.read(nameBookOnProvider(day));
    final names = await ref.read(nodeNamesOnProvider)(
      [for (final leg in legs) ...[leg.fromNode.value, leg.toNode.value]],
      date: day,
    );
    return [
      for (final leg in legs)
        leg.labeled(
          lineLabel: book.lines[leg.lineId.value] ?? leg.lineLabel,
          fromLabel: names[leg.fromNode.value] ?? leg.fromLabel,
          toLabel: names[leg.toNode.value] ?? leg.toLabel,
        ),
    ];
  }

  Future<void> _save() async {
    final String? date;
    try {
      date = _readDate(_date.text);
    } on FormatException {
      setState(() => _badDate = true);
      return;
    }
    final changed = _legsChanged;
    if (changed && _legs.isEmpty) return;
    setState(() {
      _saving = true;
      _badDate = false;
    });
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final t = context.t.editRide;
    final saved = t.saved;
    final refused = t.unridable;
    final undo = context.t.record.undo;
    try {
      final ride = widget.ride;
      final network = ref.read(networkProvider);
      // 선택기가 판정한 날과 다른 날로 저장하면 구간 이름을 그날 이름으로 다시 적는다.
      // 날짜만 고친 기록은 이름을 다시 적지 않는다: 목록은 판의 이름을 그날로 읽는다 (DESIGN §2.8 J)
      final legs = changed && date != _pickedDate ? await _relabel(_legs, date) : _legs;
      if (!mounted) return;
      final plain = _build(date, legs: legs);
      // 갈아탄 역은 고친 구간이 지나는 역만 남긴다
      Map<String, String>? stops;
      try {
        stops = await ref.read(draftStopsProvider((plain.dateInput, draftLegsKey(plain.legs))).future);
      } on Object catch (error) {
        logFailure('지나는 역 읽기 실패', error);
      }
      if (!mounted) return;
      final after = _build(
        date,
        legs: legs,
        transfers: [
          for (final node in _transfers)
            if (stops == null || stops.containsKey(node)) NodeId(node),
        ],
      );
      // 날짜나 구간을 바꿔 그날 탈 수 없게 되면 고치지 않는다. 적은 값은 그대로 두고 빨간 카드와 경고로 알린다 (DESIGN §2.8 J)
      if ((date != ride.dateInput || changed) && RideInterpreter(network).unridable(after)) {
        setState(() => _saving = false);
        await showUnridable(context, refused);
        return;
      }
      final commands = ref.read(recordCommandsProvider);
      final change = await commands.save(ride, after);
      if (mounted) {
        setState(() => _leaving = true);
        router.pop();
      }
      showUndoSnack(
        messenger,
        message: saved,
        undoLabel: undo,
        onUndo: () => commands.undo(change),
      );
    } on Object catch (error) {
      logFailure('수정 실패', error);
      showNotice(messenger, t.failed);
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    setState(() => _saving = true);
    final router = GoRouter.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final t = context.t.record;
    final commands = ref.read(recordCommandsProvider);
    final Change? change;
    try {
      change = await commands.delete(widget.ride.rideId);
    } on Object catch (error) {
      logFailure('삭제 실패', error);
      showNotice(messenger, context.t.editRide.failed);
      if (mounted) setState(() => _saving = false);
      return;
    }
    if (mounted) {
      setState(() => _leaving = true);
      router.pop();
    }
    if (change case final done?) {
      showUndoSnack(
        messenger,
        message: t.deleted,
        undoLabel: t.undo,
        onUndo: () => commands.undo(done),
      );
    }
  }

  /// 고친 것이 있는데 닫으려 하면 묻는다. 버리면 닫는다.
  Future<void> _confirmDiscard() async {
    final t = context.t.editRide;
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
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
    setState(() => _leaving = true);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t.editRide;
    final text = Theme.of(context).textTheme;
    final tokens = context.tokens;
    final ride = widget.ride;
    final network = ref.watch(networkProvider);
    final draftDate = _draftDate;
    final draft = _draft;
    final questions = _questionsOf(_build(draftDate, answered: false));
    final session = context.t.session;
    final changed = _legsChanged;
    final stops = ref.watch(draftStopsProvider((draft.dateInput, draftLegsKey(draft.legs)))).value ?? _lastStops;
    _lastStops = stops;
    // 날짜나 구간을 바꿔 그날 탈 수 없으면 카드가 빨갛다. 저장은 막지 않는다: 누르면 이유를 알린다
    final unridable = (draft.dateInput != ride.dateInput || changed) && RideInterpreter(network).unridable(draft);
    final editable = canEditRoute(network, ride);
    final byService = canRepickService(network, ride);
    final splits = _splitsOf(network, ride);
    final dirty = _dirty;
    Widget field(TextEditingController controller, String label,
            {String? error, int lines = 1, TextInputType? keyboard, String? hint, Widget? suffix}) =>
        TextField(
          controller: controller,
          maxLines: lines,
          keyboardType: keyboard,
          decoration: InputDecoration(labelText: label, errorText: error, hintText: hint, suffixIcon: suffix),
        );
    // 저장은 앱 바 오른쪽에 둔다. 목록 끝에 두면 메모를 쓰는 동안 키보드에 가려 닿지 않았다 (13회차)
    return PopScope(
      canPop: _leaving || !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmDiscard();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(t.title),
          actions: [
            TextButton(onPressed: _saving ? null : _save, child: Text(t.save)),
            const SizedBox(width: 8),
          ],
        ),
        // 끌거나 빈 곳을 누르면 키보드를 내린다. iOS 키보드에 가린 목록 끝 삭제에 닿게 한다 (13회차 재검증)
        body: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: () => FocusScope.of(context).unfocus(),
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.all(24),
            children: [
              _RouteCard(
                draft: draft,
                stored: ride,
                today: ref.watch(todayProvider),
                changed: changed,
                unridable: unridable,
                editable: editable || byService,
                byService: byService,
                onTap: _saving || !(editable || byService) ? null : (editable ? _editRoute : _editService),
              ),
              if (changed || splits)
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 4,
                  children: [
                    if (changed)
                      TextButton.icon(
                        onPressed: _saving ? null : _reset,
                        icon: const Icon(Icons.undo, size: 18),
                        label: Text(t.reset),
                      ),
                    // 저장하지 않은 고친 값이 있으면 나누지 않는다. 나눈 첫 조각이 고치기 전 값으로 덮어쓰지 않게 한다
                    if (splits)
                      TextButton.icon(
                        onPressed: _saving || dirty ? null : _split,
                        icon: const Icon(Icons.content_cut, size: 18),
                        label: Text(t.split),
                      ),
                    if (splits && dirty)
                      Text(t.saveBeforeSplit, style: text.bodySmall?.copyWith(color: tokens.textMuted)),
                  ],
                ),
              const SizedBox(height: 16),
              for (final question in questions) ...[
                Text(
                  question.byDirection ? session.chooseDirection : session.chooseRelocation,
                  style: text.titleSmall,
                ),
                if (questions.length > 1) Text(_legTitle(question.leg), style: text.bodySmall),
                for (final answer in [...question.answers, const _Answer(unknown: true)])
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(switch (answer) {
                      _Answer(unknown: true) => session.dontKnow,
                      _Answer(:final asOf?) => relocationLabel(
                          context,
                          question.options,
                          question.options.firstWhere((option) => option.asOf == asOf),
                        ),
                      _ => session.directionKm(km: kmLabel(answer.meters ?? 0)),
                    }),
                    trailing: _chosen(question.leg, answer, draftDate) ? const Icon(Icons.check) : null,
                    onTap: () => setState(() => _answers[_legKey(question.leg)] = answer),
                  ),
                const SizedBox(height: 8),
              ],
              // 날짜는 숫자·붙임표만 친다. 한글 자판 대신 숫자 자판을 띄운다
              // 적는 꼴(하루·달·해)을 칸 안에 보이고, 오른쪽 달력 단추는 탑승 기록 화면과 같은 날짜 대화상자를 연다(하루·달·해·날짜 모름)
              field(
                _date,
                t.date,
                error: _badDate ? rideDateRefusal(context, _date.text, today: ref.watch(todayProvider), allowFuture: true) : null,
                keyboard: TextInputType.datetime,
                hint: session.dateHint,
                suffix: IconButton(
                  tooltip: session.dateTitle,
                  icon: const Icon(Icons.calendar_today_outlined),
                  onPressed: _saving ? null : _pickDate,
                ),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(t.fromAlighted),
                value: _fromAlighted,
                onChanged: (value) => setState(() => _fromAlighted = value),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(t.toAlighted),
                value: _toAlighted,
                onChanged: (value) => setState(() => _toAlighted = value),
              ),
              if (stops.isNotEmpty)
                ExpansionTile(
                  // 펼친 상태를 기억한다. 구간을 바꿔 칸을 다시 그려도 접히지 않는다
                  key: const PageStorageKey('transfers'),
                  tilePadding: EdgeInsets.zero,
                  title: Text(t.transfers),
                  subtitle: Text(t.transfersHint),
                  children: [
                    for (final MapEntry(:key, :value) in stops.entries)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(value),
                        value: _transfers.contains(key),
                        onChanged: (on) => setState(() {
                          if (on ?? false) {
                            _transfers.add(key);
                          } else {
                            _transfers.remove(key);
                          }
                        }),
                      ),
                  ],
                ),
              const SizedBox(height: 12),
              Divider(color: tokens.hairline),
              const SizedBox(height: 12),
              field(_times, t.times),
              field(_train, t.train),
              field(_car, t.car),
              field(_note, t.note, lines: 3),
              const SizedBox(height: 16),
              // 지우기는 되돌릴 수 있어도 위험한 동작이라 경고 색이다
              TextButton(
                style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
                onPressed: _saving ? null : _delete,
                child: Text(t.delete),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 기록 수정 맨 위의 구간 카드. 기록 목록 한 줄(RideTile)과 같은 꼴이다: `● 탄 역 → ● 내린 역`, 둘째 줄은 노선·거리.
/// 누르면 역 선택기로 구간을 다시 고른다. 고칠 수 없는 기록은 누를 수 없고 그 까닭을 작게 적는다.
class _RouteCard extends ConsumerWidget {
  const _RouteCard({
    required this.draft,
    required this.stored,
    required this.changed,
    required this.unridable,
    required this.editable,
    required this.onTap,
    required this.today,
    this.byService = false,
  });

  /// 오늘(JST). 예정 기록(「곧 탈 구간」)의 「예정 · D-n」을 정한다.
  final String today;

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
    final span = raw == null ? null : normalizeRideDate(DateSpan.parse(raw), floor: network.floorDate);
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
        ? distinct([for (final leg in legs) leg.lineLabel])
        : distinct(expanded);
    final serviceId = draft.serviceId;
    final serviceName = serviceId == null ? null : ref.watch(serviceNameProvider(serviceId.value)).value;
    final laps = _isLaps(network, legs) ? legs.length : 1;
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
    final lineText = switch (serviceId) {
      _? => t.record.viaService(name: serviceName ?? (lineNames.firstOrNull ?? '')),
      null => lineNames.join(' → '),
    };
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
    final fromName = ends?.from ?? first?.fromLabel ?? '';
    final toName = ends?.to ?? last?.toLabel ?? '';
    final fromSpoken = draft.fromAlighted ? t.record.boarded(name: fromName) : t.record.passedAt(name: fromName);
    final toSpoken = draft.toAlighted ? t.record.gotOff(name: toName) : t.record.passedAt(name: toName);
    final lock = !editable ? (stored.serviceId != null ? t.editRide.serviceLocked : t.editRide.multiLineLocked) : null;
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
                    child: EndDot(filled: draft.fromAlighted, color: tone(first.lineId)),
                  ),
                  const WidgetSpan(child: SizedBox(width: 4)),
                  TextSpan(text: fromName),
                  const TextSpan(text: ' → '),
                  WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: EndDot(filled: draft.toAlighted, color: tone(last?.lineId ?? first.lineId)),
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
            child: Text(meta, style: text.bodySmall?.copyWith(color: tokens.textMuted, fontFeatures: tabularFigures)),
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

String _legKey(RideLeg leg) => '${leg.routeId.value}|${leg.fromNode.value}|${leg.toNode.value}';

/// `노선 · 출발 → 도착`.
String _legTitle(RideLeg leg) => '${leg.lineLabel} · ${leg.fromLabel} → ${leg.toLabel}';

/// 경로 질문의 답 하나.
final class _Answer {
  const _Answer({this.direction, this.asOf, this.meters, this.unknown = false});

  final String? direction;
  final String? asOf;
  final int? meters;

  /// `모름`. 공통 구간만 크레딧을 받는다.
  final bool unknown;

  @override
  bool operator ==(Object other) =>
      other is _Answer && other.direction == direction && other.asOf == asOf && other.unknown == unknown;

  @override
  int get hashCode => Object.hash(direction, asOf, unknown);
}

final class _Question {
  const _Question(this.leg, this.answers, {required this.byDirection, required this.options});

  final RideLeg leg;
  final List<_Answer> answers;
  final bool byDirection;
  final List<RelocationOption> options;
}
