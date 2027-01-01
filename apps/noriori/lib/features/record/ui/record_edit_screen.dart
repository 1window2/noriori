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
import '../controller/journey_display.dart' show sameNamedProvider, serviceNamesProvider;
import '../controller/line_search_controller.dart' show SearchRow;
import '../controller/record_list_controller.dart';
import '../controller/record_session_controller.dart';
import '../controller/service_session_controller.dart';
import '../controller/train_catalog.dart';
import '../controller/train_session_controller.dart';
import 'line_search_screen.dart';
import 'record_session_screen.dart';
import 'journey_detail.dart' show ServicePickSheet, ServiceRow;
import 'record_edit_parts.dart';
import 'record_split_screen.dart';
import 'service_session_screen.dart';
import 'train_session_screen.dart';
import 'session_date.dart' show askRideDate, rideDateRefusal, showUnridable;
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

  /// 화면에서 고른 경로 답과, 그 답을 고를 때의 탑승일.
  final _answers = <String, ({_Answer answer, String? date})>{};

  /// 고치는 중인 구간. 처음에는 저장된 구간이다.
  late List<RideLeg> _legs = widget.ride.legs;

  /// 구간을 판정한 날. 구간의 이름과 경로 답은 이 날의 것이다. 처음에는 저장된 날이고, 선택기에서 고르면 그 날이다.
  late String? _pickedDate = widget.ride.dateInput;

  /// 고친 구간이 운행 계통 입력에서 왔다. 저장해도 운행 계통을 지우지 않는다.
  bool _keepService = false;

  /// 「열차 지정 해제」를 눌렀다. 구간은 그대로 두고 열차만 뗀다. 그 뒤에는 노선의 역 선택기로 구간을 고친다.
  bool _releaseTrain = false;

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
  Map<String, DraftStop> _lastStops = const {};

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
      legs: legs ?? (changed ? _legsOn(date) : null),
      clearService: changed && ride.serviceId != null && !_keepService,
      // 열차가 지나친 역에서 환승한 것으로 새로 고르면 그 열차로 탄 것이 아니다. 저장돼 있던 역은 열차와 함께 둔다
      clearNamedTrain: _releaseTrain ||
          _transfers.any((node) => !ride.transferNodes.contains(NodeId(node)) && _passes(ride, date)(node)),
    );
    after = NamedTrains.of(ref.read(networkProvider)).settle(ride, after);
    if (!answered) return after;
    for (final MapEntry(:key, value: (:answer, date: on)) in _answers.entries) {
      // 선형의 답은 고를 때의 탑승일에만 맞다. 날짜를 또 바꿨으면 버리고 다시 펼친다. 도는 쪽은 날짜와 상관없다
      if (on != date && answer.direction == null) continue;
      after = after.answered(
        (leg) => _legKey(leg) == key,
        direction: answer.direction,
        asOf: answer.asOf,
        unknown: answer.unknown,
      );
    }
    return after;
  }

  /// 선택기에서 고른 구간을 [date]에 쓸 꼴로. 선택기가 판정한 날과 다르면 그날의 선로를 두고 고른 답을 지운다.
  List<RideLeg> _legsOn(String? date) => date == _pickedDate ? _legs : [for (final leg in _legs) leg.unanswered()];

  ((String?, String), bool Function(String node))? _passesMemo;

  /// 저장된 열차나 계통이 고친 구간에서 지나치는 역. 구간과 날짜가 같으면 다시 풀지 않는다.
  bool Function(String node) _passes(Ride ride, String? date) {
    final key = (date, draftLegsKey(_legs));
    if (_passesMemo case (final held, final passes) when held == key) return passes;
    final passes = ridePasses(ref.read(networkProvider),
        Ride.draft(legs: _legs, dateInput: date, serviceId: ride.serviceId, namedTrainId: ride.namedTrainId));
    _passesMemo = (key, passes);
    return passes;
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
        _releaseTrain ||
        _legsChanged;
  }

  /// 나눌 수 있는 역이 있는 기록인가. 저장된 기록이 한 구간이라도 해석되고(ok·partial) 끊을 수 있는 안쪽 역이 하나라도 있어야 한다.
  /// 기록마다 한 번만 펼친다.
  (Ride, bool)? _splitsCache;
  bool _splitsOf(Network network, Ride ride) {
    final cached = _splitsCache;
    if (cached != null && identical(cached.$1, ride)) return cached.$2;
    var can = false;
    try {
      can = const {ResolveStatus.ok, ResolveStatus.partial}.contains(RideInterpreter(network).ride(ride).status) &&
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
            stored: true,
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
    if (picked != null && (picked.date == draftDate || picked.answer.direction != null)) return picked.answer == answer;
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
    final result = await askRideDate(context, ref, current);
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

  /// 구간을 고칠 때 여는 애칭 열차. 떼었거나 이 판에 없는 열차면 null이고, 노선의 역 선택기로 고친다.
  String? get _trainId {
    final id = widget.ride.namedTrainId;
    return id == null || _releaseTrain ? null : NamedTrains.of(ref.read(networkProvider)).train(id.value)?.id;
  }

  /// 구간 카드를 눌렀다. 애칭 열차로 탄 기록은 노선이 하나라도 그 열차의 화면을 연다. 노선을 모르거나 여러 노선에 걸친 기록은 노선부터 고른다.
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
    if (_trainId case final train? when !needsNewLine(network, _legs)) {
      result = await Navigator.of(context).push<DraftReady>(
        MaterialPageRoute(
          builder: (context) => ProviderScope(
            overrides: [trainSessionProvider.overrideWith(TrainSessionController.new)],
            child: TrainSessionScreen(
              trainId: train,
              edit: TrainEditSeed(legs: _legs, dateInput: date, editingRideId: widget.ride.rideId),
            ),
          ),
        ),
      );
    } else if (needsNewLine(network, _legs) || repicksLine(network, _draft)) {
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
      if (!_keepsInnerEnds(network, result.legs)) {
        showNotice(notices, t.journeyInnerEnd);
        return;
      }
    }
    _apply(result);
  }

  /// 하위의 안쪽 끝(첫 하위면 도착, 끝 하위면 출발, 가운데면 둘 다)이 [legs]에서도 저장된 구간과 같은 역 묶음인가.
  bool _keepsInnerEnds(Network network, List<RideLeg> legs) {
    final at = _at;
    final stored = widget.ride.legs;
    if (at < 0 || stored.isEmpty || legs.isEmpty) return true;
    final groupOf = stationGroupOf(network);
    bool same(NodeId a, NodeId b) => groupOf(a.value) == groupOf(b.value);
    return (at == _members.length - 1 || same(legs.last.toNode, stored.last.toNode)) &&
        (at == 0 || same(legs.first.fromNode, stored.first.fromNode));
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
        _releaseTrain = false;
        _pickedDate = widget.ride.dateInput;
        _fromAlighted = widget.ride.fromAlighted;
        _toAlighted = widget.ride.toAlighted;
        _answers.clear();
      });

  /// 구간 이름을 [date]의 이름으로 다시 적는다. 선택기에서 고른 뒤 탑승일을 또 바꿨을 때만 쓴다.
  Future<List<RideLeg>> _relabel(List<RideLeg> legs, String? date) async {
    // 구간마다 그날 펼친 노선의 이름과 그날 역 이름이다 (DESIGN §6.1)
    final labels = await ref.read(rideLegLabelsProvider)(legs, date);
    return [
      for (final (i, leg) in legs.indexed)
        leg.labeled(lineLabel: labels[i].line, fromLabel: labels[i].from, toLabel: labels[i].to),
    ];
  }

  /// 저장할 구간. 구간을 판정한 날(고른 구간이면 선택기의 날, 아니면 저장된 날짜) 그대로면 null이다: 고칠 것이 없다.
  ///
  /// 날이 달라지면 이관된 구간은 그날 달린 계통으로 적고([legsOnDate], 전체 수정과 같다) 이름도 그날 이름으로 다시 적는다. 옛 노선(江差線)으로 남기면
  /// 그 노선의 기록을 지울 때 이관 뒤(道南いさりび鉄道線) 기록까지 딸려 간다. 날짜만 고쳤고 계통이 그대로면 이름은 두고 목록이 판의 이름을 그날로 읽는다
  /// (DESIGN §2.8 J)
  Future<List<RideLeg>?> _legsToSave(String? date) async {
    final changed = _legsChanged;
    if (date == (changed ? _pickedDate : widget.ride.dateInput)) return null;
    // 앞 날짜로 답한 선형은 지운 구간에서 시작한다
    final legs = changed ? _legsOn(date) : _build(date, answered: false).legs;
    final moved = legsOnDate(ref.read(networkProvider), legs, date);
    final same = moved.indexed.every((item) => identical(item.$2, legs[item.$1]));
    return same && !changed ? null : _relabel(moved, date);
  }

  /// 고치는 중인 구간 [i]의 그날 이름. 아직 못 읽었으면 저장된 이름이다.
  ({String line, String from, String to}) _legName(int i) => legNameOf(ref.read(draftLegLabelsProvider((_draftDate, draftLegsKey(_legs)))).value, _legs, _legs[i]);

  /// 겹치는 구간의 표시용 운행 계통을 고른다 (DESIGN §6.1). 한 노선 기록(여정·운행 계통 기록 아님)만이다.
  /// 「정하지 않음」이면 법적 노선 그대로다. 기록 노선은 바뀌지 않는다.
  Future<void> _pickShown(int i) async {
    final t = context.t.journey;
    final network = ref.read(networkProvider);
    final marks = ref.read(routeMarksProvider).value;
    if (marks == null) return;
    final sameNamed = ref.read(sameNamedProvider).value ?? SameNames.none;
    final serviceNames = ref.read(serviceNamesProvider).value ?? const <String, String>{};
    final journey = shownJourney(_legs, _draftDate);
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
            emblem: row?.emblem,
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

  /// [after]로 저장하면 그날 탈 수 없는 기록이 되는가. 날짜나 구간을 바꿨으면 늘 보고, 승하차만 바꿨으면 고치기 전에는 탈 수 있던 기록만 본다:
  /// 이미 그날과 맞지 않던 기록도 메모와 승하차는 고칠 수 있다 (DESIGN §2.8 J).
  bool _refused(RideInterpreter interpreter, Ride after) {
    final ride = widget.ride;
    if (after.dateInput != ride.dateInput || _legsChanged) return interpreter.unridable(after);
    if (after.fromAlighted == ride.fromAlighted && after.toAlighted == ride.toAlighted) return false;
    return interpreter.unridable(after) && !interpreter.unridable(ride);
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
      final legs = await _legsToSave(date);
      if (!mounted) return;
      final plain = _build(date, legs: legs);
      // 환승한 역은 고친 구간이 지나는 역만 남긴다
      Map<String, DraftStop>? stops;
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
      // 날짜·구간·승하차를 바꿔 그날 탈 수 없게 되면 고치지 않는다. 적은 값은 그대로 두고 빨간 카드와 경고로 알린다 (DESIGN §2.8 J)
      if (_refused(RideInterpreter(network), after)) {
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
      showNotice(messenger, all.confirmDelete.failed);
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
        content: NoticeText(t.discardBody),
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
    // 그날 없던 역은 이미 고른 것만 보인다. 저장된 것을 풀어도 다시 고를 수 있게 남긴다
    final picked = {..._transfers, for (final node in ride.transferNodes) node.value};
    final passes = _releaseTrain ? (String _) => false : _passes(ride, draftDate);
    // 열차가 정해진 기록에서는 그 열차가 지나는 역을 고를 일이 없어 목록에 두지 않는다. 이미 고른 역은 풀 수 있게 남기고, 열차를 떼면 모두 다시 보인다
    final hidesPassed = draft.namedTrainId != null;
    final offered = [
      for (final MapEntry(:key, :value) in stops.entries)
        if (picked.contains(key) || (value.present && !(hidesPassed && passes(key)))) (node: key, name: value.name),
    ];
    final interpreter = RideInterpreter(network);
    // 날짜·구간·승하차를 바꿔 그날 탈 수 없으면 카드가 빨갛다. 저장은 막지 않는다: 누르면 이유를 알린다
    final unridable = _refused(interpreter, draft);
    // 두 끝이 구조상 설 수 있는 노드인가. 승하차 스위치와 구간 카드의 점이 쓴다
    final ends = interpreter.endStops(draft);
    // 그날 내리고 탈 수 있던 역인가. 스위치는 막지 않고 아래에 알린다: 잘못 켜 둔 값을 끌 수 있어야 한다
    final open = interpreter.endsOpen(draft);
    Widget? endNote({required bool stops, required bool open, TransferKind? walk}) {
      if (!stops) return NoticeText(context.t.journey.boundaryPassed);
      if (!open) return NoticeText(t.endClosed, style: text.bodySmall?.copyWith(color: tokens.noticeSuspended.title));
      return walk == null ? null : Text(transferWord(context, walk));
    }
    final editable = canEditRoute(network, ride) || repicksLine(network, ride);
    final trainId = _trainId;
    final cards = ref.watch(trainCatalogProvider).value ?? const <String, TrainCard>{};
    // 저장하면 열차가 떨어지는가. 직접 뗀 것은 알리지 않는다
    final released = trainId != null && draft.namedTrainId == null ? cards[trainId]?.name : null;
    final byService = canRepickService(network, ride);
    final journeyId = ride.journeyId;
    _members = journeyId == null ? const [] : ref.watch(journeyMembersProvider(journeyId.value)).value ?? const [];
    final member = _member;
    final at = _at;
    final shape = member ? rideJourneyShape(_members, stationGroupOf(network), walks: stationWalkOf(network), hops: serviceHopsBetween(network)) : JourneyShape.ok;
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
          decoration: InputDecoration(labelText: label, errorText: error, errorMaxLines: 2, hintText: hint, suffixIcon: suffix),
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
            padding: EdgeInsets.fromLTRB(24, 24, 24, 24 + MediaQuery.paddingOf(context).bottom),
            children: [
              if (member)
                EditJourneyHeader(
                  index: at,
                  count: _members.length,
                  check: shape.needsReview,
                  // 이 화면과 바꿔 연다: 전체 수정이 이 기록의 구간·날짜를 바꾸거나 지울 수 있어, 낡은 값을 든 화면을 뒤에 남기지 않는다.
                  // 고친 것이 있으면 먼저 저장한다(기록 나누기와 같음)
                  onOpen: _saving || dirty
                      ? null
                      : () => context.pushReplacement('/record/journey/${Uri.encodeComponent(journeyId!.value)}'),
                ),
              EditRouteCard(
                draft: draft,
                stored: ride,
                today: ref.watch(todayProvider),
                trainName: draft.namedTrainId == null ? null : cards[trainId]?.name,
                changed: changed || _releaseTrain,
                unridable: unridable,
                ends: ends,
                editable: editable || byService,
                byService: byService,
                onTap: _saving || !(editable || byService) ? null : (editable ? _editRoute : _editService),
                locked: _middle ? t.journeyLocked : null,
              ),
              // 겹치는 구간(고를 운행 계통이 있음)의 표시용 계통. 한 노선 기록만이다: 여정은 한 번에 기록 화면, 계통 기록은 계통 입력이 맡는다
              if (released != null)
                Padding(
                  key: const ValueKey('ride-train-released'),
                  padding: const EdgeInsets.only(top: 8),
                  child: NoticeText(context.t.train.released(name: released), style: text.bodySmall?.copyWith(color: tokens.noticeSuspended.title)),
                ),
              if (editable && ride.serviceId == null && trainId == null && !needsNewLine(network, _legs) && !repicksLine(network, draft))
                EditShownServiceRows(legs: _legs, date: draftDate, onTap: _saving ? null : _pickShown),
              if (changed || splits || trainId != null || _releaseTrain)
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 4,
                  children: [
                    if (changed || _releaseTrain)
                      TextButton.icon(
                        onPressed: _saving ? null : _reset,
                        icon: const Icon(Icons.undo, size: 18),
                        label: Text(t.reset),
                      ),
                    if (trainId != null)
                      TextButton.icon(
                        key: const ValueKey('ride-train-release'),
                        onPressed: _saving ? null : () => setState(() => _releaseTrain = true),
                        icon: const Icon(Icons.label_off_outlined, size: 18),
                        label: Text(context.t.train.release),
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
                if (questions.length > 1) Text(_legTitle(legNameOf(legLabels, _legs, question.leg)), style: text.bodySmall),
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
                    void choose() => setState(() => _answers[_legKey(question.leg)] = (answer: answer, date: draftDate));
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
                subtitle: endNote(stops: ends.from, open: open.from, walk: walkFrom),
                value: ends.from && (_fromAlighted || walkFrom != null),
                onChanged: ends.from && walkFrom == null ? (value) => setState(() => _fromAlighted = value) : null,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(t.toAlighted),
                subtitle: endNote(stops: ends.to, open: open.to, walk: walkTo),
                value: ends.to && (_toAlighted || walkTo != null),
                onChanged: ends.to && walkTo == null ? (value) => setState(() => _toAlighted = value) : null,
              ),
              if (offered.isNotEmpty)
                ExpansionTile(
                  // 펼친 상태를 기억한다. 구간을 바꿔 칸을 다시 그려도 접히지 않는다
                  key: const PageStorageKey('transfers'),
                  tilePadding: EdgeInsets.zero,
                  minTileHeight: 56,
                  // 펼치면 제 위아래에 긋는 기본 테를 뺀다. 아래의 구분선과 두 줄이 된다
                  shape: const Border(),
                  collapsedShape: const Border(),
                  title: Text(t.transfers),
                  subtitle: NoticeText(t.transfersHint),
                  children: [
                    for (final (:node, :name) in offered)
                      // 두 줄인 줄도 위아래를 6만 띄우고, 한 줄이어도 누르는 높이는 48이다
                      ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          minTileHeight: 48,
                          minVerticalPadding: 6,
                          title: Text(name, style: passes(node) ? TextStyle(color: tokens.textMuted) : null),
                          // 고르면 열차가 떨어진다. 위의 알림은 접힌 목록 밖이라 누른 자리에도 적는다
                          subtitle: passes(node)
                              ? NoticeText([
                                  context.t.journey.boundaryPassed,
                                  if (released != null && _transfers.contains(node)) context.t.train.labelOff(name: released),
                                ].join(' · '))
                              : null,
                          value: _transfers.contains(node),
                          onChanged: (on) => setState(() {
                            if (on ?? false) {
                              _transfers.add(node);
                            } else {
                              _transfers.remove(node);
                            }
                          }),
                        ),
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

String _legKey(RideLeg leg) => '${leg.routeId.value}|${leg.fromNode.value}|${leg.toNode.value}';

/// `노선 · 출발 → 도착`.
String _legTitle(({String line, String from, String to}) name) => '${name.line} · ${name.from} → ${name.to}';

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
