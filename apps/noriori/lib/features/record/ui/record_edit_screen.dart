import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/date_text.dart';
import '../../../app/session_providers.dart';
import '../../../app/shown_name.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/transfer_word.dart';
import '../../../app/widgets/confirm_delete.dart';
import '../../../app/widgets/load_error.dart';
import '../../../app/widgets/tap_semantics.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../app/widgets/undo_snack.dart';
import '../../../i18n/strings.g.dart';
import '../controller/edit_route_rules.dart';
import '../controller/journey_controller.dart' show draftLegLabelsProvider, rideLegLabelsProvider;
import '../controller/journey_display.dart' show routeMarksProvider, sameNamedProvider, serviceNamesProvider;
import '../controller/line_search_controller.dart' show SearchRow;
import '../controller/record_list_controller.dart';
import '../controller/record_session_controller.dart';
import '../controller/service_session_controller.dart';
import 'line_search_screen.dart';
import 'record_session_screen.dart';
import 'journey_detail.dart' show ServicePickSheet, ServiceRow;
import 'line_mark.dart';
import 'record_split_screen.dart';
import 'service_session_screen.dart';
import 'ride_tile.dart' show EndDot;
import 'session_date.dart' show DateAnswer, PlannedPill, SessionDateDialog, plannedLabel, rideDateRefusal, showUnridable;
import 'session_save_bar.dart' show relocationLabel;
import '../../../app/log.dart';
import '../../../app/widgets/app_bar_title.dart';
import '../../../app/widgets/notice_snack.dart';

export '../controller/edit_route_rules.dart' show canEditRoute, canRepickService;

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
      appBar: AppBar(title: AppBarTitle(t.title)),
      body: switch (ride) {
        AsyncValue(hasValue: true) => Center(child: Text(t.missing)),
        AsyncValue(hasError: true, :final error) => LoadError(error, onRetry: () => ref.invalidate(rideProvider(rideId))),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}

class _Form extends ConsumerStatefulWidget {
  const _Form({required this.ride});

  final Ride ride;

  @override
  ConsumerState<_Form> createState() => _FormState();
}

class _FormState extends ConsumerState<_Form> {
  late final _date = TextEditingController(text: dateFieldText(widget.ride.dateInput));
  late final _times = TextEditingController(text: widget.ride.times);
  late final _train = TextEditingController(text: widget.ride.trainName);
  late final _car = TextEditingController(text: widget.ride.carNo);
  late final _note = TextEditingController(text: widget.ride.note);
  late bool _fromAlighted = widget.ride.fromAlighted;
  late bool _toAlighted = widget.ride.toAlighted;

  /// 고른 환승한 역. 구간을 바꿔 그 역을 지나지 않게 되어도 지우지 않는다: 원래대로 돌리면 다시 보인다. 저장은 지나는 역만이다
  late final _transfers = {for (final node in widget.ride.transferNodes) node.value};
  final _answers = <String, _Answer>{};

  /// 고치는 중인 구간. 처음에는 저장된 구간이다.
  late List<RideLeg> _legs = widget.ride.legs;

  /// 선택기가 구간을 판정한 날. 구간의 이름과 경로 답은 이 날의 것이다.
  String? _pickedDate;

  /// 고친 구간이 운행 계통 입력에서 왔다. 저장해도 운행 계통을 지우지 않는다.
  bool _keepService = false;

  /// 읽을 수 없는 날짜로 저장을 눌렀다. 까닭은 칸의 글이 날짜로 읽히지 않는 동안만 보인다.
  bool _badDate = false;
  bool _saving = false;

  /// 저장·삭제·버리기로 화면을 닫는 중이다. 닫기를 묻지 않는다.
  bool _leaving = false;

  late final _fields = [_date, _times, _train, _car, _note];

  /// 이어 탄 기록 묶음의 살아 있는 하위(묶음 차례). 이 기록이 그 하위면 하위 규칙(§5.2)이 얹힌다. 그릴 때마다 새로 읽는다.
  List<Ride> _members = const [];

  /// 묶음 안에서 이 기록의 자리. 하위가 아니면 -1이다.
  int get _at => _members.length < 2 ? -1 : _members.indexWhere((ride) => ride.rideId == widget.ride.rideId);

  bool get _member => _at >= 0;

  /// 가운데 하위(첫·끝이 아님). 구간 카드가 잠긴다.
  bool get _middle => _member && _at > 0 && _at < _members.length - 1;

  /// 마지막으로 읽은 지나는 역. 구간·날짜를 바꿔 다시 읽는 동안 환승한 역 칸이 사라졌다 나타나지 않게 한다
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

  static String? _plain(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  bool get _legsChanged =>
      draftLegsKey(_legs) != draftLegsKey(widget.ride.legs) ||
      [for (final leg in _legs) leg.shownServiceId].join('|') != [for (final leg in widget.ride.legs) leg.shownServiceId].join('|');

  /// 날짜 칸의 글을 탑승일로 읽는다. 1년 뒤까지의 앞날을 하루로 받는다(「곧 탈 구간」, DESIGN §5.5).
  ///
  /// 칸을 고치지 않았으면 저장된 날짜 그대로다: 1년보다 먼 날짜로 들어온 기록도 메모·시각만 고쳐 저장할 수 있다.
  /// 읽을 수 없으면 [FormatException].
  String? _readDate(String text) {
    final stored = widget.ride.dateInput;
    if (stored != null && text.trim() == dateFieldText(stored)) return stored;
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
      times: _plain(_times.text),
      trainName: _plain(_train.text),
      carNo: _plain(_car.text),
      note: _plain(_note.text),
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
    return _date.text.trim() != (dateFieldText(ride.dateInput) ?? '') ||
        _plain(_times.text) != _plain(ride.times) ||
        _plain(_train.text) != _plain(ride.trainName) ||
        _plain(_car.text) != _plain(ride.carNo) ||
        _plain(_note.text) != _plain(ride.note) ||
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
      _date.text = dateFieldText(result.value) ?? '';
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
  ///
  /// 이어 탄 기록의 하위면(§5.2): 가운데 하위는 잠겨 선택기를 열지 않고, 첫·끝 하위는 바깥 끝만 바꾼다. 결과의 안쪽 끝 역 묶음이
  /// 그대로이고 날짜가 그대로일 때만 받는다(W2: 날짜는 묶음 전체의 것).
  Future<void> _editRoute() async {
    final notices = ScaffoldMessenger.of(context);
    if (_middle) {
      showNotice(notices, context.t.editRide.journeyLocked);
      return;
    }
    final network = ref.read(networkProvider);
    final date = _draftDate;
    final DraftReady? result;
    if (needsNewLine(network, _legs)) {
      final row = await Navigator.of(context).push<SearchRow>(
        MaterialPageRoute(builder: (context) => LineSearchScreen(onPick: (row) => Navigator.pop(context, row))),
      );
      if (row == null || !mounted) return;
      result = await _openPicker(
        EditRouteSeed(lineId: row.lineId, routeId: row.routeId, dateInput: date, editingRideId: widget.ride.rideId),
        line: row,
      );
    } else {
      result = await _openPicker(editSeedOf(network, _legs, date, widget.ride.rideId));
    }
    if (result == null || !mounted) return;
    if (_member) {
      final t = context.t.editRide;
      if (result.dateInput != date) {
        showNotice(notices, t.journeyDate);
        return;
      }
      final groupOf = stationGroupOf(network);
      final keep = _innerEnds(result.legs);
      if (keep.any((same) => !same(groupOf))) {
        showNotice(notices, t.journeyInnerEnd);
        return;
      }
    }
    _apply(result);
  }

  /// 하위의 안쪽 끝(첫 하위면 도착, 끝 하위면 출발, 둘 다면 둘)이 [legs]에서도 같은 역 묶음인지 보는 검사들.
  List<bool Function(String Function(String) groupOf)> _innerEnds(List<RideLeg> legs) {
    final at = _at;
    final stored = widget.ride.legs;
    if (at < 0 || stored.isEmpty || legs.isEmpty) return const [];
    return [
      if (at < _members.length - 1) (groupOf) => groupOf(legs.last.toNode.value) == groupOf(stored.last.toNode.value),
      if (at > 0) (groupOf) => groupOf(legs.first.fromNode.value) == groupOf(stored.first.fromNode.value),
    ];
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
      // 선택기는 표시용 계통을 모른다. 같은 계통·같은 두 끝인 구간은 고른 계통을 이어 둔다
      final shown = {for (final leg in previous) (leg.routeId, leg.fromNode, leg.toNode): leg.shownServiceId};
      _legs = [
        for (final leg in result.legs)
          leg.shownServiceId == null && shown[(leg.routeId, leg.fromNode, leg.toNode)] != null
              ? leg.withShownService(shown[(leg.routeId, leg.fromNode, leg.toNode)])
              : leg,
      ];
      _keepService = result.preserveService;
      _pickedDate = result.dateInput;
      _date.text = dateFieldText(result.dateInput) ?? '';
      _badDate = false;
      _answers.clear();
    });
  }

  /// `원래대로`. 구간과 두 끝의 승하차를 저장된 값으로 돌린다. 고른 환승한 역은 그대로다.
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
    // 구간마다 그날 펼친 노선의 이름과 그날 역 이름이다 (그날 설계 §4.4)
    final labels = await ref.read(rideLegLabelsProvider)(legs, date);
    return [
      for (final (i, leg) in legs.indexed)
        leg.labeled(lineLabel: labels[i].line, fromLabel: labels[i].from, toLabel: labels[i].to),
    ];
  }

  /// 고치는 중인 구간 [i]의 그날 이름. 아직 못 읽었으면 저장된 이름이다.
  ({String line, String from, String to}) _legName(int i) => _legNameOf(ref.read(draftLegLabelsProvider((_draftDate, draftLegsKey(_legs)))).value, _legs, _legs[i]);

  /// 겹치는 구간의 표시용 운행 계통을 고른다 (v1.1.0-candidate-display.md §6.4). 한 노선 기록(여정·운행 계통 기록 아님)만이다.
  /// 「정하지 않음」이면 법적 노선 그대로다. 기록 노선은 바뀌지 않는다.
  Future<void> _pickShown(int i) async {
    final t = context.t.journey;
    final network = ref.read(networkProvider);
    final marks = ref.read(routeMarksProvider).value;
    if (marks == null) return;
    final sameNamed = ref.read(sameNamedProvider).value ?? SameNames.none;
    final serviceNames = ref.read(serviceNamesProvider).value ?? const <String, String>{};
    final journey = _shownJourney(_legs, _draftDate);
    final picks = [for (final leg in _legs) leg.shownServiceId];
    final options = serviceOptions(network, journey, const [],
        leg: i, picks: picks, alighted: const [], day: journey.day, marks: marks, sameNamed: sameNamed);
    if (options.isEmpty) return;
    final names = await ref.read(nodeNamesOnProvider)({for (final o in options) ...[o.first, o.last]}, date: journey.day?.hi);
    if (!mounted) return;
    final leg = _legs[i];
    final legName = _legName(i);
    final at = journey.day?.hi;
    final rows = <ServiceRow>[
      for (final o in options)
        () {
          final over = marks.serviceOver(o.serviceId, routeId: leg.routeId.value, from: leg.fromNode.value, to: leg.toNode.value, day: at);
          final row = over.length == 1 ? over.single : (over.isEmpty ? marks.service(o.serviceId, day: at) : null);
          return (
            id: o.serviceId,
            name: nameIn(serviceNames, o.serviceId),
            code: row?.code,
            shape: row?.code == null ? null : row?.shape,
            emblem: row?.code == null ? null : row?.emblem,
            color: o.color,
            span: [t.span(a: nameIn(names, o.first), b: nameIn(names, o.last)), if (o.unsettled) t.serviceMaybe].join(' · '),
            passes: o.passes,
            also: null,
          );
        }(),
    ];
    final chosen = await showModalBottomSheet<String>(
      context: context,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      isScrollControlled: true,
      builder: (context) => ServicePickSheet(
        title: t.span(a: legName.from, b: legName.to),
        legal: legName.line,
        current: leg.shownServiceId,
        rows: rows,
      ),
    );
    if (chosen == null || !mounted) return;
    setState(() => _legs = [
          for (final (j, item) in _legs.indexed) j == i ? item.withShownService(chosen.isEmpty ? null : chosen) : item,
        ]);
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
      // 환승한 역은 고친 구간이 지나는 역만 남긴다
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
    final all = context.t;
    final ride = widget.ride;
    final ends = ride.legs.isEmpty
        ? null
        : ref.read(draftEndNamesProvider(draftEndsKey(ride.dateInput, ride.legs.first, ride.legs.last))).value;
    if (!await confirmDelete(context, title: all.confirmDelete.ride, lines: [
      [
        if (ride.legs.isNotEmpty) '${ends?.from ?? ride.legs.first.shownFrom} → ${ends?.to ?? ride.legs.last.shownTo}',
        ride.dateInput == null ? all.record.dateUnknown : dateText(all, ride.dateInput!),
      ].join(' · '),
      all.deleted.keep(days: restoreDays),
    ])) {
      return;
    }
    if (!mounted) return;
    setState(() => _saving = true);
    final router = GoRouter.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final t = context.t.record;
    final commands = ref.read(recordCommandsProvider);
    final gap = _middle;
    final Change? change;
    try {
      change = await commands.delete(widget.ride.rideId);
    } on Object catch (error) {
      logFailure('삭제 실패', error);
      showNotice(messenger, all.editRide.failed);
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
        // 가운데 하위를 지우면 묶음이 끊긴다. 묶음은 끊긴 채 하나로 남고 되살리면 다시 이어진다 (§5.4)
        message: gap ? t.journeyGapDeleted : t.deleted,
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
    // 물음이 둘 이상이면 어느 구간인지 그날 이름으로 적는다
    final legLabels = questions.length > 1 ? ref.watch(draftLegLabelsProvider((draftDate, draftLegsKey(_legs)))).value : null;
    final session = context.t.session;
    final changed = _legsChanged;
    final stops = ref.watch(draftStopsProvider((draft.dateInput, draftLegsKey(draft.legs)))).value ?? _lastStops;
    _lastStops = stops;
    // 날짜나 구간을 바꿔 그날 탈 수 없으면 카드가 빨갛다. 저장은 막지 않는다: 누르면 이유를 알린다
    final unridable = (draft.dateInput != ride.dateInput || changed) && RideInterpreter(network).unridable(draft);
    // 두 끝이 구조상 설 수 있는 노드인가. 승하차 스위치와 구간 카드의 점이 쓴다
    final ends = RideInterpreter(network).endStops(draft);
    final editable = canEditRoute(network, ride);
    final byService = canRepickService(network, ride);
    final journeyId = ride.journeyId;
    _members = journeyId == null ? const [] : ref.watch(journeyMembersProvider(journeyId.value)).value ?? const [];
    final member = _member;
    final at = _at;
    final shape = member ? rideJourneyShape(_members, stationGroupOf(network), walks: stationWalkOf(network)) : JourneyShape.ok;
    // 안쪽 끝이 이웃과 다른 노드면 그 끝은 켠 채 잠그고 환승의 갈래를 적는다. 이어지지 않는 두 역이면 환승이 아니라 잠그지 않는다
    TransferKind? walked(bool toEnd) {
      if (!member || ride.legs.isEmpty) return null;
      final neighbor = toEnd ? (at + 1 < _members.length ? _members[at + 1] : null) : (at > 0 ? _members[at - 1] : null);
      if (neighbor == null || neighbor.legs.isEmpty) return null;
      final mine = toEnd ? ride.legs.last.toNode : ride.legs.first.fromNode;
      final theirs = toEnd ? neighbor.legs.first.fromNode : neighbor.legs.last.toNode;
      if (mine == theirs) return null;
      final day = ride.dateInput == null ? null : network.rideDate(DateSpan.parse(ride.dateInput!));
      return network.transferKind(network.resolveId(mine.value).id, network.resolveId(theirs.value).id, day);
    }

    final walkFrom = walked(false);
    final walkTo = walked(true);
    // 묶음 날짜(첫 하위의 날짜)와 이 기록의 날짜가 다르면(옛 자료) 경고 색으로 알린다
    final otherDate = member && _members.any((other) => other.dateInput != ride.dateInput);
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
      // 저장·삭제가 도는 사이에는 뒤로 가기를 받지 않는다. 끝나면 화면이 스스로 닫히므로, 그사이 닫거나 물으면 아래 화면이나 물음 창이 대신 닫힌다
      canPop: _leaving || (!_saving && !dirty),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_saving) _confirmDiscard();
      },
      child: Scaffold(
        appBar: AppBar(
          title: AppBarTitle(t.title),
          actions: [
            TextButton(onPressed: _saving ? null : _save, child: Text(t.save)),
            const SizedBox(width: 8),
          ],
        ),
        // 끌거나 빈 곳을 누르면 키보드를 내린다. iOS 키보드에 가린 목록 끝 삭제에 닿게 한다 (13회차 재검증)
        // 가로 화면에서 노치 쪽 옆을 비운다
        body: SafeArea(top: false, bottom: false, child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: () => FocusScope.of(context).unfocus(),
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.all(24),
            children: [
              if (member)
                _JourneyHeader(
                  index: at,
                  count: _members.length,
                  check: shape.needsReview,
                  // 이 화면과 바꿔 연다: 전체 수정이 이 기록의 구간·날짜를 바꾸거나 지울 수 있어, 낡은 값을 든 화면을 뒤에 남기지 않는다.
                  // 고친 것이 있으면 먼저 저장한다(기록 나누기와 같음)
                  onOpen: _saving || dirty
                      ? null
                      : () => context.pushReplacement('/record/journey/${Uri.encodeComponent(journeyId!.value)}'),
                ),
              _RouteCard(
                draft: draft,
                stored: ride,
                today: ref.watch(todayProvider),
                changed: changed,
                unridable: unridable,
                ends: ends,
                editable: editable || byService,
                byService: byService,
                onTap: _saving || !(editable || byService) ? null : (editable ? _editRoute : _editService),
                locked: _middle ? t.journeyLocked : null,
              ),
              // 겹치는 구간(고를 운행 계통이 있음)의 표시용 계통. 한 노선 기록만이다: 여정은 한 번에 기록 화면, 계통 기록은 계통 입력이 맡는다
              if (editable && ride.serviceId == null && !needsNewLine(network, _legs))
                _ShownServiceRows(legs: _legs, date: draftDate, onTap: _saving ? null : _pickShown),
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
                if (questions.length > 1) Text(_legTitle(_legNameOf(legLabels, _legs, question.leg)), style: text.bodySmall),
                for (final answer in [...question.answers, const _Answer(unknown: true)])
                  () {
                    final label = switch (answer) {
                      _Answer(unknown: true) => session.dontKnow,
                      _Answer(:final asOf?) => relocationLabel(
                          context,
                          question.options,
                          question.options.firstWhere((option) => option.asOf == asOf),
                        ),
                      _ => session.directionKm(km: kmLabel(answer.meters ?? 0)),
                    };
                    final chosen = _chosen(question.leg, answer, draftDate);
                    void choose() => setState(() => _answers[_legKey(question.leg)] = answer);
                    // 고른 답은 체크 표시뿐 아니라 「선택됨」으로도 읽힌다
                    return TapSemantics(
                      container: true,
                      label: label,
                      selected: chosen,
                      onTap: choose,
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(label),
                        trailing: chosen ? const Icon(Icons.check) : null,
                        onTap: choose,
                      ),
                    );
                  }(),
                const SizedBox(height: 8),
              ],
              // 날짜는 숫자·붙임표만 친다. 한글 자판 대신 숫자 자판을 띄운다
              // 적는 꼴(하루·달·해)을 칸 안에 보이고, 오른쪽 달력 단추는 탑승 기록 화면과 같은 날짜 대화상자를 연다(하루·달·해·날짜 모름)
              // 이어 탄 기록의 하위는 날짜가 묶음 전체의 것이라 읽기 전용이다(달력 없음). 바꾸려면 전체 수정 (§5.2)
              if (member)
                TextField(
                  controller: _date,
                  readOnly: true,
                  enableInteractiveSelection: false,
                  decoration: InputDecoration(
                    labelText: t.date,
                    hintText: session.dateUnknown,
                    helperText: t.journeyDate,
                    helperStyle: otherDate ? TextStyle(color: tokens.noticeSuspended.title) : null,
                  ),
                )
              else
                field(
                  _date,
                  t.date,
                  error: _badDate && !_parsed.valid ? rideDateRefusal(context, _date.text, today: ref.watch(todayProvider), allowFuture: true) : null,
                  keyboard: TextInputType.datetime,
                  hint: session.dateHint,
                  suffix: IconButton(
                    tooltip: session.dateTitle,
                    icon: const Icon(Icons.calendar_today_outlined),
                    onPressed: _saving ? null : _pickDate,
                  ),
                ),
              const SizedBox(height: 8),
              // 구조상 서지 않는 끝(분기점·신호장)은 내릴 수 없다. 스위치를 끄고 「통과」로 보인다. 저장값은 건드리지 않는다
              // (해석이 통과로 읽는다, DESIGN §2.8 해석 규칙)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(t.fromAlighted),
                subtitle: !ends.from
                    ? NoticeText(context.t.journey.boundaryPassed)
                    : (walkFrom != null ? Text(transferWord(context, walkFrom)) : null),
                value: ends.from && (_fromAlighted || walkFrom != null),
                onChanged: ends.from && walkFrom == null ? (value) => setState(() => _fromAlighted = value) : null,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(t.toAlighted),
                subtitle: !ends.to
                    ? NoticeText(context.t.journey.boundaryPassed)
                    : (walkTo != null ? Text(transferWord(context, walkTo)) : null),
                value: ends.to && (_toAlighted || walkTo != null),
                onChanged: ends.to && walkTo == null ? (value) => setState(() => _toAlighted = value) : null,
              ),
              if (stops.isNotEmpty)
                ExpansionTile(
                  // 펼친 상태를 기억한다. 구간을 바꿔 칸을 다시 그려도 접히지 않는다
                  key: const PageStorageKey('transfers'),
                  tilePadding: EdgeInsets.zero,
                  title: Text(t.transfers),
                  subtitle: NoticeText(t.transfersHint),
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
        )),
      ),
    );
  }
}

/// 한 노선 기록의 구간을 표시용 운행 계통 판정에 넘길 경로로 바꾼다(거리는 쓰지 않음).
Journey _shownJourney(List<RideLeg> legs, String? date) {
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

/// 겹치는 구간의 표시용 운행 계통 줄 (v1.1.0-candidate-display.md §6.4). 고를 계통이 있는 구간마다 한 줄이고, 고른 계통이 있으면 기호·이름과
/// 「기록 노선 …」, 없으면 「운행 계통 고르기 · 계통 n ›」이다. 고를 계통이 없으면 아무것도 그리지 않는다.
class _ShownServiceRows extends ConsumerWidget {
  const _ShownServiceRows({required this.legs, required this.date, required this.onTap});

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
    final journey = _shownJourney(legs, date);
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
                  if (rows.length > 1 || legs.length > 1) t.span(a: _legNameOf(labels, legs, legs[i]).from, b: _legNameOf(labels, legs, legs[i]).to),
                  if (picked != null) t.recordedAs(line: _legNameOf(labels, legs, legs[i]).line) else t.serviceNote,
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
class _RouteCard extends ConsumerWidget {
  const _RouteCard({
    required this.draft,
    required this.stored,
    required this.changed,
    required this.unridable,
    required this.editable,
    required this.onTap,
    required this.today,
    this.ends = (from: true, to: true),
    this.byService = false,
    this.locked,
  });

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
    final shown = shownLineName(service: serviceName, line: lineNames.join(' → '));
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

String _legKey(RideLeg leg) => '${leg.routeId.value}|${leg.fromNode.value}|${leg.toNode.value}';

/// `노선 · 출발 → 도착`.
String _legTitle(({String line, String from, String to}) name) => '${name.line} · ${name.from} → ${name.to}';

/// 구간 [leg]의 이름: 읽은 그날 이름 [labels]([legs]와 같은 차례), 아직 없으면 저장된 이름표. 구간은 번호(`seq`)로 찾는다. 번호가 0부터
/// 이어지지 않는 기록이 있어 목록의 자리로 쓰지 않는다.
({String line, String from, String to}) _legNameOf(List<({String line, String from, String to})>? labels, List<RideLeg> legs, RideLeg leg) {
  final i = legs.indexWhere((x) => x.seq == leg.seq);
  return (i < 0 ? null : labels?.elementAtOrNull(i)) ?? (line: leg.shownLine, from: leg.shownFrom, to: leg.shownTo);
}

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

/// 이어 탄 기록 하위의 머리 줄 (§5.2): 「이어 탄 기록 2/3」과 「전체 수정 ›」. 묶음이 깨졌으면 「확인 필요」도.
class _JourneyHeader extends StatelessWidget {
  const _JourneyHeader({required this.index, required this.count, required this.check, required this.onOpen});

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
