import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/session_providers.dart';
import '../../../app/shown_name.dart';
import '../../../app/spotlight_provider.dart' show exitSpotlight;
import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/app_bar_title.dart';
import '../../../app/widgets/confirm_delete.dart';
import '../../../app/widgets/guarded_write.dart';
import '../../../app/widgets/load_error.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../app/widgets/notice_snack.dart';
import '../../../app/widgets/undo_snack.dart';
import '../../../i18n/strings.g.dart';
import '../controller/browse_controller.dart' show RecordView, recordViewProvider;
import '../controller/edit_route_rules.dart';
import '../controller/journey_controller.dart';
import '../controller/journey_display.dart';
import '../controller/journey_trains.dart';
import '../controller/journey_worker.dart' show journeyCalls;
import '../controller/record_list_controller.dart' show nodeNamesOnProvider, recordCommandsProvider;
import '../controller/record_session_controller.dart' show RideTicketData;
import '../controller/train_catalog.dart';
import 'complete_card.dart';
import 'journey_choice_sheet.dart';
import 'journey_choice_tile.dart';
import 'journey_detail.dart';
import 'journey_input_rows.dart';
import 'journey_station_picker.dart';
import 'hue_fade.dart';
import 'line_mark.dart';
import 'route_mini_map.dart';
import 'route_strip.dart';
import 'walk_text.dart';
import 'session_date.dart';

typedef _Station = ({String node, String name});

/// 고르기 시트에서 열차를 가리키는 값의 앞머리. 계통 ID와 섞이지 않는다.
const _trainValue = 'train:';

/// 여러 노선 한 번에 기록. 환승이 많은 여행을 노선마다 따로 넣지 않게 한다.
///
/// 1.1.0 후보 표시 (DESIGN §6.1):
/// - 입력 아래 「경로」 줄(첫 노선 이름 · km, `i/n ›`)과, 갈림이 있으면 경로 그림 입구(미니 띠). 후보가 하나면 화살표·입구·시트가 없다.
/// - 상세는 역마다 한 줄 세로 노선도이고, 「기록하기」는 화면 아래에 붙박는다.
/// - 경로 그림에서 지금 경로의 갈래를 다시 누르면 선택 해제(「경로 미선택」), 후보 밖 조합은 검증하는 동안 저장을 막는다.
///
/// [edit]를 주면 이어 탄 기록 전체 수정이다 (DESIGN §6.1). 저장된 경로를 기준으로 열고(엔진 검증을
/// 거치지 않음), 출발·도착·경유를 바꾸거나 다른 후보를 고르면 그 경로로 다시 짠다. 날짜는 칸을 고쳤을 때만 모든 하위에 쓴다.
class JourneyScreen extends ConsumerStatefulWidget {
  const JourneyScreen({
    super.key,
    this.edit,
    this.initialFrom,
    this.initialTo,
    this.initialDate,
    @visibleForTesting this.initialVia = const [],
  });

  /// 전체 수정으로 열었으면 그 묶음.
  final JourneyEditSeed? edit;

  /// 처음부터 고른 출발역·도착역·경유역. 역은 [JourneyEntryScreen]이, 경유역은 시험이 준다.
  final ({String node, String name})? initialFrom;
  final ({String node, String name})? initialTo;
  final List<({String node, String name})> initialVia;

  /// 처음 탑승일. 주지 않으면 기본 탑승일이고, 값이 null이면 날짜 모름이다.
  final DateAnswer? initialDate;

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

  /// 날짜 칸을 고쳤다. 고쳤을 때만 모든 하위에 날짜를 쓴다(DESIGN §6.1).
  bool _dateTouched = false;

  /// 사용자가 무엇이든 바꿨다. 닫을 때 묻는다.
  bool _touched = false;

  /// 날짜마다 되살린 저장된 경로.
  final _storedOn = <String?, Journey>{};

  /// 저장된 경로의 경계 값(기록 사이는 앞 기록 도착 또는 뒤 기록 출발, 기록 안은 환승한 역). 사용자 값이 앞선다.
  final _storedAlight = <_BoundaryKey, bool>{};

  /// 날짜를 고쳐 달라진 경로의 경계로 옮겨 온 값(사용자가 바꾼 것이 아닌 것). 「저장된 경로로」 돌리면 비운다.
  final _carriedAlight = <_BoundaryKey, bool>{};

  /// 연 때의 묶음 모양(§7.2). 겹치면(overlap) 한 줄로 펼 수 없어 저장된 경로를 쓰지 않고, 후보를 고를 때까지 저장을 막는다.
  late final JourneyShape _shape =
      widget.edit == null
          ? JourneyShape.ok
          : rideJourneyShape(widget.edit!.members, stationGroupOf(ref.read(networkProvider)), walks: stationWalkOf(ref.read(networkProvider)), hops: serviceHopsBetween(ref.read(networkProvider)));

  bool get _overlapped => _shape.kind == JourneyShapeKind.overlap;

  /// 날짜·경계 값마다 저장된 경로를 그날 탈 수 없는가(날짜를 바꿨을 때만 본다, §4.4). 저장이 쓸 승하차로 보아 붉은 카드와 저장이 같게 답한다.
  final _refusedOn = <(String?, String), bool>{};

  bool _refused(String? date, List<bool> alight) => _refusedOn.putIfAbsent((date, alight.join(',')), () {
        final network = ref.read(networkProvider);
        final interpreter = RideInterpreter(network);
        final members = widget.edit!.members;
        final ends = editedEnds(network, members, alight, date: (input: date));
        return members.indexed
            .any((e) => e.$2.dateInput != date && interpreter.unridable(rideOnDate(e.$2, date, network: network, ends: ends[e.$1])));
      });

  /// [date]에 다시 읽은 저장된 경로. 이관된 구간은 그날 달린 계통으로 바뀐다([legsOnDate]).
  Journey _stored(String? date) => _storedOn.putIfAbsent(date, () {
        final network = ref.read(networkProvider);
        // 저장된 선형 답은 그 날짜의 답이다. 날짜를 고친 하위의 것은 버린다
        final legs = [for (final ride in widget.edit!.members) ...(ride.dateInput == date ? ride : rideOnDate(ride, date)).legs];
        return storedJourney(network, legsOnDate(network, legs, date), date: date);
      });

  /// 날짜를 고치기 전의 노선 이름과 경계 값(역 기준). 날짜가 노선을 바꿔도 같은 역의 환승을 이어 쓰고, 달라진 것을 알린다.
  /// 출발·도착·경유·후보를 바꾸면 그 경로가 기준이 되어 비운다.
  ({List<String> lines, Map<_StationKey, ({bool value, bool user, String name})> marks})? _before;

  /// 마지막으로 다 읽은 경로의 노선 이름과 경계 값. 그릴 때마다 고치고, 날짜를 고칠 때 [_before]가 된다.
  ({List<String> lines, Map<_StationKey, ({bool value, bool user, String name})> marks})? _settled;

  /// 마지막으로 본 후보 선택. 바뀌었을 때만 [_before]를 비운다.
  (String?, bool, bool)? _picked;

  /// 경유역(넣은 차례)과 경유마다의 「여기서 환승」 (DESIGN §6.1)
  late final _via = <_Station>[...widget.initialVia];
  late final _viaChange = [for (final _ in widget.initialVia) false];

  /// 기본 탑승일은 04:00에 바뀐다(막차 기준, DESIGN §8.0). 전체 수정은 하위 날짜(다르면 첫 하위의 날짜)다
  late String? _date = switch ((widget.edit, widget.initialDate)) {
    (final edit?, _) => edit.date,
    (null, final given?) => given.value,
    (null, null) => ref.read(rideDefaultDateProvider),
  };

  /// 사용자가 바꾼 경계 스위치. 열쇠는 (앞 구간 끝, 뒤 구간 처음, 앞 계통, 뒤 계통)이다. 질의가 바뀌어 경로가 다시 나오면
  /// 고른 후보에 있는 열쇠만 이어 쓰고 나머지는 버린다. 후보를 바꿀 때는 지우지 않는다 (DESIGN §6.1)
  final _alight = <_BoundaryKey, bool>{};

  /// 계통 고르기가 이웃을 묶으며 바꾼 경계(사용자가 직접 바꾼 값으로 세지 않음, DESIGN §6.1). 사용자 값이 앞선다.
  final _bound = <_BoundaryKey, bool>{};

  /// 「왕복」. 돌아오는 길도 함께 저장한다. 화면을 열 때마다 꺼져 있고 기억하지 않는다 (DESIGN §6.1).
  bool _roundTrip = false;

  /// 마지막으로 본 돌아오는 길과 그 열쇠. 같은 경로·날짜·경계·계통이면 다시 펼치지 않는다.
  ((Journey, String?, String), WayBack)? _wayBackMemo;

  /// 고른 경로 [journey]로 돌아오는 길. 저장할 때 떨어질 열차([keptTrains])는 미리 떼고 본다: 화면이 된다고 한 왕복은 그대로 저장된다.
  WayBack _wayBack(Journey journey, String? date, List<bool> alight, List<String?> services, List<String?> trains) {
    final key = (journey, date, '${alight.join(',')}|${services.join(',')}|${trains.join(',')}');
    if (_wayBackMemo case (final held, final back)? when held == key) return back;
    final network = ref.read(networkProvider);
    final back = planWayBack(network, journey,
        date: date, alight: alight, services: services, trains: keptTrains(network, journey, alight, services: services, trains: trains, date: date));
    _wayBackMemo = (key, back);
    return back;
  }

  /// 후보(칸 열)마다 구간별로 고른 표시용 운행 계통. 「정하지 않음」은 null이다.
  final _services = <String, List<String?>>{};

  /// 후보(칸 열)마다 구간별로 고른 애칭 열차. 없으면 null이다. 저절로 붙이지 않는다 (DESIGN §6.1).
  final _trains = <String, List<String?>>{};

  /// 사용자가 열차를 고르거나 뗀 후보. 전체 수정에서 옛 열차를 옮겨 오지 않고, 떨어졌다고 알리지도 않는다.
  final _trainsPicked = <String>{};

  /// 고른 열차로 앉아 지나는 경계의 「내려서 환승」. 고르면 꺼지고 사용자가 켤 수 있다. 그 후보(칸 열)에만 듣는다: 같은 경계를 지나는 다른 후보의
  /// 환승([_alight]·[_bound])은 그대로이고, 열차를 떼면 그 값으로 돌아간다.
  final _trainAlight = <(String, _BoundaryKey), bool>{};

  /// 열차를 고르며 뗀 구간의 계통. 열쇠는 칸 열과 구간이다.
  final _heldServices = <(String, int), String?>{};

  /// 전체 수정으로 연 기록의 열차(구간마다).
  late final List<String?> _storedTrains = [
    for (final ride in widget.edit?.members ?? const <Ride>[])
      for (final _ in ride.legs) ride.namedTrainId?.value,
  ];

  /// 고른 열차를 그날 탈 수 있는지 본 경로.
  final _fitted = Expando<bool>();

  /// 마지막으로 그린 후보의 열차와, 그 열차 안에서 내린 것으로 켠 역. 저장된 경로이거나 열차가 없으면 null이다.
  _TrainTrip? _riding;

  /// 날짜를 고치기 전의 [_riding]. 새 날짜의 후보가 오면 다시 붙이고, 그때까지 저장을 막는다.
  _TrainTrip? _moving;

  /// 날짜를 고쳐 뗀 열차가 있는 [_moving]. 날짜를 다시 고치면 이것부터 붙여 본다.
  _TrainTrip? _left;

  /// 날짜를 고쳐 뗀 열차. 저장하기 전에 알린다.
  final _lost = <String>{};

  /// [_moving]을 붙이는 중이다.
  bool _movingNow = false;

  void _forgetMoved() {
    _moving = _left = null;
    _lost.clear();
  }

  /// 구간마다의 열차. 전체 수정의 다른 경로면 옛 열차 가운데 그 경로를 달리는 것을 옮겨 온다. 아직 찾는 중이면 null이다.
  List<String?>? _trainsOf(Journey journey, {required bool stored}) {
    final key = journey.pathKey;
    if (_trains[key] case final kept? when kept.length == journey.legs.length) {
      // 날짜를 바꾸면 경로를 새로 찾는다. 그날 다니지 않는 열차는 떼고 환승과 계통을 돌려준다. 저장된 경로는 저장할 때 떼고 미리 알린다
      if (stored || _fitted[journey] == true) return kept;
      _fitted[journey] = true;
      final fits = fittingTrains(ref.read(networkProvider), journey, kept, date: _date);
      _lost.addAll(kept.nonNulls.toSet().difference(fits.nonNulls.toSet()));
      _applyTrains(journey, fits);
      return fits;
    }
    final had = _storedTrains.nonNulls.toSet();
    if (had.isEmpty) return List.filled(journey.legs.length, null);
    if (stored && _storedTrains.length == journey.legs.length) return _trains[key] = _storedTrains;
    final runs = ref.watch(legTrainsProvider(journey));
    if (runs.hasError) return List.filled(journey.legs.length, null);
    final found = runs.value;
    if (found == null) return null;
    final carried = carriedTrains(ref.read(networkProvider), found, had, journey.legs.length);
    _applyTrains(journey, carried);
    return carried;
  }

  /// 후보 [journey]의 구간마다의 열차를 [next]로 바꾼다. 열차를 단 구간은 계통을 떼어 두고 이어 타는 경계의 환승을 끈다. 뗀 구간은 둘 다 돌려준다.
  void _applyTrains(Journey journey, List<String?> next) {
    final key = journey.pathKey;
    final legs = journey.legs;
    final before = _trains[key] ?? List<String?>.filled(legs.length, null);
    final services = [...?_services[key]];
    if (services.length < legs.length) services.addAll(List.filled(legs.length - services.length, null));
    for (var i = 0; i < legs.length; i++) {
      if (before[i] == null && next[i] != null) {
        _heldServices[(key, i)] = services[i];
        services[i] = null;
      } else if (before[i] != null && next[i] == null) {
        services[i] = _heldServices.remove((key, i)) ?? services[i];
      }
    }
    _services[key] = services;
    for (final (b, boundary) in _keysOf(legs).indexed) {
      final now = _joinedTrain(next, b);
      if (now != null) {
        if (now != _joinedTrain(before, b)) _trainAlight[(key, boundary)] = false;
      } else if (_trainAlight.remove((key, boundary)) ?? false) {
        // 열차 안에서 사용자가 켠 환승은 열차를 떼도 사용자 값이다
        _alight[boundary] = true;
      }
    }
    _trains[key] = next;
  }

  /// 경계 [b]를 앉은 채 지나는 열차.
  static String? _joinedTrain(List<String?> trains, int b) => trains[b] == trains[b + 1] ? trains[b] : null;

  /// 구간 [first]~[last]를 열차 [train]으로 탔다고 고른다. null이면 뗀다. 겹치는 다른 열차의 묶음은 통째로 뗀다. [plain]이면 뗀 구간에 고르기 전의
  /// 계통을 돌려주지 않고 법적 노선으로 둔다.
  void _setTrain(Journey journey, int first, int last, String? train, {bool plain = false}) {
    final key = journey.pathKey;
    final legs = journey.legs;
    final before = _trains[key] ?? List<String?>.filled(legs.length, null);
    final next = [...before];
    var from = first, to = last;
    while (from > 0 && before[from] != null && before[from - 1] == before[from]) {
      from--;
    }
    while (to + 1 < legs.length && before[to] != null && before[to + 1] == before[to]) {
      to++;
    }
    if (plain) {
      for (var i = from; i <= to; i++) {
        _heldServices.remove((key, i));
      }
    }
    next.fillRange(from, to + 1, null);
    next.fillRange(first, last + 1, train);
    _applyTrains(journey, next);
    _trainsPicked.add(key);
    _touched = true;
    _forgetMoved();
  }

  /// 날짜를 고친 뒤 [trip]의 열차를 새 날짜의 후보에 다시 붙인다. 같은 경로면 그대로, 한 열차로 잇는 여정이면 그날의 길을 새로 풀어 후보에 더하고, 여러
  /// 구간의 열차면 지금 경로를 달리는 것만 옮긴다. 붙이지 못한 열차는 [_lost]에 적어 저장 전에 알린다.
  Future<void> _moveTrains(JourneyQuery query, Journey now, _TrainTrip trip) async {
    final network = ref.read(networkProvider);
    final had = trip.trains.nonNulls.toSet();
    void done(Set<String> lost) {
      _movingNow = false;
      if (!mounted || query != _shown) return;
      setState(() {
        _moving = null;
        _left = lost.isEmpty ? null : trip;
        _lost
          ..clear()
          ..addAll(lost);
      });
    }

    // 다시 붙인 뒤 그 열차 안에서 내린 것으로 켠 역을 이어 쓴다
    void attach(Journey journey, List<String?> trains) {
      _applyTrains(journey, trains);
      if (trip.picked) _trainsPicked.add(journey.pathKey);
      final keys = _keysOf(journey.legs);
      for (final (b, station) in _stationKeys(network, journey.legs).indexed) {
        final key = (journey.pathKey, keys[b]);
        if (trip.on.contains(station) && _trainAlight.containsKey(key)) _trainAlight[key] = true;
      }
      _fitted[journey] = true;
    }

    try {
      final same = now.pathKey == trip.journey.pathKey && now.legs.length == trip.trains.length;
      if (same) {
        final fits = fittingTrains(network, now, trip.trains, date: _date);
        if (fits.nonNulls.toSet().containsAll(had)) {
          attach(now, fits);
          return done(const {});
        }
      }
      if (had.length == 1 && !trip.trains.contains(null)) {
        final id = network.resolveId(had.single).id;
        final edges = {for (final list in trip.journey.edges) ...list};
        final ways = [
          for (final e in await ref.read(routeTrainsProvider(query).future))
            if (e.card.id == id) e,
        ]..sort((a, b) => b.way.edges.where(edges.contains).length - a.way.edges.where(edges.contains).length);
        if (!mounted || query != _shown) return done(const {});
        final taken = ways.isEmpty ? null : await _addWay(query, ways.first);
        if (taken != null) {
          attach(taken, List.filled(taken.legs.length, ways.first.card.id));
          _route.choose(taken.pathKey, reveal: true);
        }
        return done(taken == null ? had : const {});
      }
      final fits = same
          ? fittingTrains(network, now, trip.trains, date: _date)
          : carriedTrains(network, await ref.read(legTrainsProvider(now).future), had, now.legs.length);
      if (!mounted || query != _shown) return done(const {});
      attach(now, fits);
      done(had.difference(fits.nonNulls.toSet()));
    } on Object {
      done(had);
    }
  }

  /// 고른 열차와 계통으로 다시 판정한 경계 ([callWithTrain]). 탄 것이 서지 않는 역은 통과라 켜 둔 환승도 듣지 않는다.
  List<BoundaryCall> _judged(Journey journey, List<BoundaryCall> calls) {
    final network = ref.read(networkProvider);
    final trains = _trains[journey.pathKey] ?? const <String?>[], services = _services[journey.pathKey] ?? const <String?>[];
    return [for (final (i, call) in calls.indexed) callWithTrain(network, journey, i, trains, call, services: services)!];
  }

  /// 경로에 붙인 열차의 표시. 열차가 없으면 null이다.
  RouteTrains? _routeTrains(Journey journey, List<BoundaryCall> calls) {
    final trains = _trains[journey.pathKey];
    if (trains == null || trains.length != journey.legs.length || trains.every((train) => train == null)) return null;
    final network = ref.read(networkProvider);
    final cards = ref.read(trainCatalogProvider).value ?? const <String, TrainCard>{};
    final judged = _judged(journey, calls);
    return RouteTrains(
      trains: trains,
      names: {for (final id in trains.nonNulls) if (cards[network.resolveId(id).id] case final card?) id: card.name},
      alight: _alightsOf(journey, judged),
      calls: judged,
    );
  }

  /// 후보 고르기 상태(시트·상세가 함께 봄).
  final _route = RoutePick();

  /// [_alight]를 마지막으로 정리한 질의
  JourneyQuery? _tidied;

  /// 서는 역을 펼친 구간.
  final _openStops = <_LegKey>{};

  /// [_openStops]가 속한 경로: 출발·도착·경유와 칸 열. 달라지면 모두 접는다.
  String? _openOn;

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
      final keys = _keysOf(legs);
      for (final (k, alighted) in storedAlights(edit.members).indexed) {
        _storedAlight[keys[k]] = alighted;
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
        _carriedAlight.clear();
        _bound.clear();
        // 저장된 계통은 그릴 때 다시 읽는다
        _services.clear();
        _trains.clear();
        _trainsPicked.clear();
        _trainAlight.clear();
        _heldServices.clear();
        _forgetMoved();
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
    _forgetMoved();
  }

  Future<_Station?> _ask() => showDialog<_Station>(
        context: context,
        useSafeArea: false,
        builder: (context) => JourneyStationPicker(date: _date),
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

  /// 출발과 도착을 맞바꾼다. 경유역과 그 「여기서 환승」도 거꾸로 세워 같은 길을 되짚는 질의가 된다.
  void _swapEnds() => setState(() {
        _leaveStored();
        final from = _from;
        _from = _to;
        _to = from;
        final via = _via.reversed.toList(), change = _viaChange.reversed.toList();
        _via
          ..clear()
          ..addAll(via);
        _viaChange
          ..clear()
          ..addAll(change);
      });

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
        if (result.value != _date) {
          _moving = _moving ?? _left ?? _riding;
          _lost.clear();
        }
        _date = result.value;
        _dateTouched = true;
        _touched = true;
      });
    }
  }

  /// 전체 수정 저장 (§4.5·§4.6). 재구성이 메모를 지우거나 옮기거나, 화면이 알리지 않은([announced] 밖의) 열차가 떨어지면 한 번 묻는다.
  Future<void> _saveEdit(Journey journey, List<bool> alight, List<String?> services, List<String?> trains, {required bool stored, required Set<String> announced}) async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final t = context.t;
    final commands = ref.read(journeyCommandsProvider);
    final edit = widget.edit!;
    Future<JourneyEditOutcome> run({bool confirmed = false}) => commands.saveEdit(edit, journey,
        stored: stored, date: _date, dateTouched: _dateTouched, alight: alight, services: services, trains: trains, announced: announced, confirmed: confirmed);
    var outcome = await run();
    if (outcome case JourneyEditConfirm(:final lost, :final moved, :final released)) {
      if (!mounted) return;
      final cards = ref.read(trainCatalogProvider).value ?? const <String, TrainCard>{};
      final network = ref.read(networkProvider);
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => _EditConfirmDialog(
          edit: widget.edit!,
          lost: lost,
          moved: moved,
          released: [for (final id in released) cards[network.resolveId(id).id]?.name ?? context.t.train.kind],
        ),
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
    }, failed: context.t.confirmDelete.failed);
  }

  /// 고친 것이 있는데 닫으려 하면 묻는다.
  Future<void> _confirmDiscard() async {
    final t = context.t.editRide;
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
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
    setState(() => _touched = false);
    Navigator.of(context).pop();
  }

  Future<void> _save(Journey journey, List<bool> alight, List<String?> services, List<String?> trains, {String? name, WayBack? back}) async {
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final t = context.t;
    final commands = ref.read(journeyCommandsProvider);
    final cards = ref.read(trainCatalogProvider).value ?? const <String, TrainCard>{};
    final network = ref.read(networkProvider);
    // 쓰는 동안 화면이 닫혀도 되돌리기를 띄울 수 있게 기다리기 전에 정한다
    final daysLeft = plannedDaysLeft(_date, ref.read(todayProvider));
    // 여정 제목은 첫 구간 출발·끝 구간 도착의 그날 이름이다
    final labels = await ref.read(legLabelsProvider(journey).future);
    final outcome = await commands.save(journey,
        title: '${labels.first.from} → ${labels.last.to}', date: _date, alight: alight, services: services, trains: trains, back: back);
    final Change change;
    switch (outcome) {
      case JourneySaveUnridable():
        if (mounted) await showUnridable(context, t.session.unridableSave);
        return;
      case JourneySaveNoWayBack():
        showNotice(messenger, t.journey.wayBackOther);
        if (mounted) setState(() => _roundTrip = false);
        return;
      case JourneySaved(change: final saved):
        change = saved;
    }
    final rides = change.after.whereType<Ride>().toList();
    // 앞날이면 노선 선택기와 같이 「예정 추가」와 곧 탈 승차권이다. 되돌리기는 승차권에 있다 (DESIGN §5.5)
    if (daysLeft != null && mounted) {
      final ticket = _plannedTicket(journey, rides, name: name ?? nameOr(labels.first.line, journey.legs.first.lineId), labels: labels, daysLeft: daysLeft, back: back);
      await showSavedRide(context, messenger, ticket, change, ref.read(recordCommandsProvider));
      if (mounted) _toRecord(router);
      return;
    }
    if (mounted) _toRecord(router);
    final count = rides.length;
    // 저장하며 뗀 열차가 있으면 함께 알린다
    final kept = {for (final ride in rides) ?ride.namedTrainId?.value};
    final released = [for (final id in trains.nonNulls.toSet()) if (!kept.contains(id)) t.train.released(name: cards[network.resolveId(id).id]?.name ?? t.train.kind)];
    showUndoSnack(
      messenger,
      message: [back == null ? t.journey.saved(n: count) : t.journey.savedRoundTrip(n: count), ...released].join('\n'),
      undoLabel: t.record.undo,
      onUndo: () => commands.undo(change),
    );
  }

  /// 저장을 마치고 기록 탭의 「탑승 기록」으로 간다. 노선 목록이 보이면 방금 저장한 기록을 찾아야 했다. 스포트라이트에서 연 화면이면 그 스포트라이트도 끝낸다.
  void _toRecord(GoRouter router) {
    exitSpotlight(ref);
    ref.read(recordViewProvider.notifier).set(RecordView.rides);
    router.go('/record');
  }

  /// 앞날로 저장한 경로의 곧 탈 승차권. 여러 노선이면 「첫 노선 외 n」이고 왕복이면 두 길을 더한 km다.
  RideTicketData _plannedTicket(Journey journey, List<Ride> rides,
      {required String name, required List<({String line, String from, String to})> labels, required int daysLeft, required WayBack? back}) {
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
      lineName: back != null ? '$name · ${context.t.journey.roundTrip}' : name,
      fromName: labels.first.from,
      toName: labels.last.to,
      dateInput: _date,
      meters: journey.meters + (back?.journey.meters ?? 0),
      kmEstimated: _estimated(network, journey) || back != null && _estimated(network, back.journey),
      newMeters: preview.newMeters,
      daysLeft: daysLeft,
    );
  }

  /// 쓰는 중인 저장된 경로의 표시(그림이 갈래를 밝히는 데 쓴다). 그릴 때마다 고친다.
  StoredView? _storedShown;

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

  /// 경로마다의 「내려서 환승」 처음 값. 판정이 같으면 같으므로 한 번만 센다.
  final _defaults = Expando<({List<BoundaryCall> calls, List<bool> flags})>();

  /// 경계마다의 「내려서 환승」: 이 후보의 열차가 정한 값([aboard]일 때) > 사용자 값 > 계통 고르기가 묶은 값([bound]일 때) > 저장된 값 >
  /// 처음 값([defaultAlightedFlags]).
  List<bool> _alightsOf(Journey journey, List<BoundaryCall> calls, {bool bound = true, bool aboard = true}) {
    // 열차를 고르면 경계의 판정이 바뀐다
    bool same(List<BoundaryCall> other) => other.length == calls.length && other.indexed.every((e) => identical(e.$2, calls[e.$1]) || e.$2.namedTrain == calls[e.$1].namedTrain && e.$2.trainChange == calls[e.$1].trainChange && e.$2.kind == calls[e.$1].kind);
    var held = _defaults[journey];
    if (held == null || !same(held.calls)) {
      held = _defaults[journey] = (calls: calls, flags: defaultAlightedFlags(ref.read(networkProvider), journey, calls));
    }
    final resting = held.flags;
    final keys = _keysOf(journey.legs);
    return [for (final (i, call) in calls.indexed) _alightOf(journey, keys[i], call, resting[i], bound: bound, aboard: aboard)];
  }

  bool _alightOf(Journey journey, _BoundaryKey key, BoundaryCall call, bool resting, {required bool bound, required bool aboard}) {
    if (!call.toggle) return resting;
    final train = _trainAlight[(journey.pathKey, key)];
    if (train != null && (aboard || train)) return train;
    return _alight[key] ?? (bound ? _bound[key] : null) ?? _storedAlight[key] ?? _carriedAlight[key] ?? resting;
  }

  /// 고른 계통·경계 값과 저장된 경로를 반영한 표시. 목록·그림·미니 그림이 상세와 같은 이름·기호·색을 쓴다.
  JourneyDisplay _applied(JourneyDisplay display) {
    final network = ref.read(networkProvider);
    final trains = {
      for (final choice in display.choices) choice.journey.pathKey: ?_routeTrains(choice.journey, choice.calls),
      if (_storedShown case final shown? when _route.stored) shown.journey.pathKey: ?_routeTrains(shown.journey, shown.calls),
    };
    return display.applied({
      for (final choice in display.choices)
        if (_services[choice.journey.pathKey] ?? const <String?>[] case final picks
            when picks.any((s) => s != null) || _alight.isNotEmpty || _bound.isNotEmpty || _storedAlight.isNotEmpty || _carriedAlight.isNotEmpty)
          choice.journey.pathKey: legMarks(network, choice.journey, trains[choice.journey.pathKey]?.calls ?? _judged(choice.journey, choice.calls),
              alighted: trains[choice.journey.pathKey]?.alight ?? _alightsOf(choice.journey, _judged(choice.journey, choice.calls)),
              picks: picks,
              marks: display.routeMarks,
              sameNamed: display.sameNamed),
    }, trains: trains, stored: _route.stored ? _storedShown : null);
  }

  /// 후보를 다시 찾고 표시를 다시 읽는다.
  void _retry(JourneyQuery query) {
    ref
      ..invalidate(routeMarksProvider)
      ..invalidate(sameNamedProvider)
      ..invalidate(serviceNamesProvider)
      ..invalidate(legLabelsProvider)
      ..invalidate(endWalksProvider)
      ..invalidate(journeyChoicesProvider(query))
      ..invalidate(journeyDisplayProvider(query));
  }

  /// 경로 그림의 갈래를 눌렀다 (DESIGN §6.1).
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

  /// 겹치는 구간의 운행 계통 고르기 (DESIGN §6.1).
  Future<void> _openService(
    Journey journey,
    int leg,
    List<BoundaryCall> calls,
    List<bool> alight,
    List<String?> picks,
    Set<int> touched,
    List<({String line, String from, String to})> labels,
    List<TrainRun> runs,
  ) async {
    final t = context.t.journey;
    final messenger = ScaffoldMessenger.of(context);
    final network = ref.read(networkProvider);
    final marks = ref.read(routeMarksProvider).value ?? RouteMarks.empty;
    final sameNamed = ref.read(sameNamedProvider).value ?? SameNames.none;
    final serviceNames = ref.read(serviceNamesProvider).value ?? const <String, String>{};
    final day = journey.day;
    // 계통이 묶은 값([_bound])을 뺀 경계 값. 저장된 기록이면 저장된 값으로 돌아간다
    final resting = _alightsOf(journey, calls, bound: false, aboard: false);
    final options = serviceOptions(network, journey, calls,
        leg: leg, picks: picks, alighted: alight, resting: resting, touched: touched, day: day, marks: marks, sameNamed: sameNamed);
    final cards = ref.read(trainCatalogProvider).value ?? const <String, TrainCard>{};
    final trains = [for (final run in runs) if (run.from <= leg && leg <= run.to && cards.containsKey(run.trainId)) run];
    if (options.isEmpty && trains.isEmpty) return;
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
            emblem: row?.emblem,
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
        current: switch (_trains[journey.pathKey]?.elementAtOrNull(leg)) {
          final id? => _trainValue + network.resolveId(id).id,
          null => leg < picks.length ? picks[leg] : null,
        },
        rows: rows,
        trains: [
          for (final run in trains)
            (
              value: _trainValue + run.trainId,
              name: cards[run.trainId]!.name,
              tag: cards[run.trainId]!.tag,
              note: t.span(a: labels[run.from].from, b: labels[run.to].to),
            ),
        ],
      ),
    );
    if (chosen == null || !mounted) return;
    if (chosen.startsWith(_trainValue)) {
      final run = trains.firstWhere((run) => run.trainId == chosen.substring(_trainValue.length));
      setState(() => _setTrain(journey, run.from, run.to, run.trainId));
      return;
    }
    // 계통이나 「정하지 않음」을 고르면 열차를 뗀다
    if (_trains[journey.pathKey]?.elementAtOrNull(leg) != null) {
      setState(() => _setTrain(journey, leg, leg, null, plain: true));
      if (chosen.isEmpty) return;
      return _pickService(journey, leg, chosen, day: day);
    }
    final service = chosen.isEmpty ? null : chosen;
    final result = pickLegService(network, journey, calls,
        leg: leg, serviceId: service, picks: picks, alighted: alight, resting: resting, touched: touched, day: day);
    final keys = _keysOf(journey.legs);
    setState(() {
      _touched = true;
      _services[journey.pathKey] = result.picks;
      for (final MapEntry(key: b, value: v) in result.boundaries.entries) {
        if (b >= keys.length) continue;
        final key = keys[b];
        v == null ? _bound.remove(key) : _bound[key] = v;
      }
    });
    if (service != null && result.also.isNotEmpty) {
      final ranges = [for (final r in result.also) t.span(a: labels[r.from].from, b: labels[r.to].to)].join(t.listSep);
      showNotice(messenger, t.serviceBundled(range: ranges, name: nameIn(serviceNames, service)));
    }
  }

  /// 열차를 뗀 자리에서 바로 계통을 고른다. 경계의 판정과 값은 열차를 뗀 뒤의 것이다.
  Future<void> _pickService(Journey journey, int leg, String service, {required DateSpan? day}) async {
    final network = ref.read(networkProvider);
    final read = await journeyCalls(network, ref.read(journeyLinksProvider), journey);
    if (!mounted) return;
    final calls = _judged(journey, read);
    final keys = _keysOf(journey.legs);
    final result = pickLegService(network, journey, calls,
        leg: leg,
        serviceId: service,
        picks: _services[journey.pathKey] ?? const [],
        alighted: _alightsOf(journey, calls),
        resting: _alightsOf(journey, calls, bound: false, aboard: false),
        touched: {for (final (b, key) in keys.indexed) if (_userSet(journey, key)) b},
        day: day);
    setState(() {
      _services[journey.pathKey] = result.picks;
      for (final MapEntry(key: b, value: v) in result.boundaries.entries) {
        if (b >= keys.length) continue;
        final key = keys[b];
        v == null ? _bound.remove(key) : _bound[key] = v;
      }
    });
  }

  /// 「열차」 줄의 값: 고른 열차의 이름(구간마다 다르면 모두). 고르지 않았으면 null이다.
  String? _trainNames(Map<String, TrainCard> cards, List<String?> trains) {
    final network = ref.read(networkProvider);
    final names = {for (final id in trains.nonNulls) ?cards[network.resolveId(id).id]?.name};
    return names.isEmpty ? null : names.join(context.t.journey.listSep);
  }

  /// 저장하면 떨어질 옛 열차(열차 ID → 이름). 사용자가 직접 뗀 것은 알리지 않는다.
  Map<String, String> _releasedTrains(Map<String, TrainCard> cards, Journey? journey, List<String?>? trains, {required bool stored}) {
    if (journey == null || trains == null || _trainsPicked.contains(journey.pathKey)) return const {};
    final network = ref.read(networkProvider);
    final now = stored ? (_dateTouched ? fittingTrains(network, journey, trains, date: _date) : trains) : trains;
    final left = now.nonNulls.toSet();
    return {
      for (final id in _storedTrains.nonNulls)
        if (!left.contains(id)) id: ?cards[network.resolveId(id).id]?.name,
    };
  }

  /// 「열차」 줄의 시트: 「정하지 않음」과 이 두 역에 모두 서는 열차. 다른 선로로 가는 열차를 고르면 그 경로를 후보 끝에 더해 고른다.
  Future<void> _openTrains(
      JourneyQuery query, Journey journey, List<RouteTrain> whole, List<String?> trains, List<({String line, String from, String to})>? labels) async {
    final t = context.t.train;
    final network = ref.read(networkProvider);
    final viaOf = ref.read(trainWayViaProvider);
    // 지금 경로와 같은 선로가 먼저다. 나머지는 팩의 차례다
    final ordered = [...whole.where((e) => sameTrack(e.way, journey)), ...whole.where((e) => !sameTrack(e.way, journey))];
    final mine = trains.isEmpty || trains.any((train) => train != trains.first) ? null : trains.first;
    final id = mine == null ? null : network.resolveId(mine).id;
    final now = id == null ? -1 : ordered.indexWhere((e) => e.card.id == id && sameTrack(e.way, journey));
    String noteOf(RouteTrain e) {
      final km = kmLabelOf(e.way.meters, estimated: _estimated(network, storedJourney(network, e.way.legs, date: journey.dated ? journey.day?.raw : null, seams: false)));
      if (sameTrack(e.way, journey)) return t.samePath(km: km);
      final diff = (e.way.meters - journey.meters) / 1000;
      return [
        t.otherPath(km: km, diff: '${diff < 0 ? '−' : '+'}${diff.abs().toStringAsFixed(1)}'),
        ?viaOf(e.way, journey),
      ].join(' · ');
    }

    final from = labels?.firstOrNull?.from ?? _from?.name ?? '';
    final to = labels?.lastOrNull?.to ?? _to?.name ?? '';
    final chosen = await showModalBottomSheet<String>(
      context: context,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      isScrollControlled: true,
      builder: (context) => ServicePickSheet(
        heading: t.pickTitle,
        title: context.t.journey.span(a: from, b: to),
        legal: '',
        none: t.unset,
        current: now >= 0 ? '$_trainValue$now' : (trains.every((train) => train == null) ? null : _trainValue),
        rows: const [],
        trains: [for (final (i, e) in ordered.indexed) (value: '$_trainValue$i', name: e.card.name, tag: e.card.tag, note: noteOf(e))],
      ),
    );
    if (chosen == null || !mounted || query != _shown) return;
    if (chosen.isEmpty) {
      setState(() => _setTrain(journey, 0, journey.legs.length - 1, null));
      return;
    }
    final picked = ordered[int.parse(chosen.substring(_trainValue.length))];
    if (sameTrack(picked.way, journey)) {
      setState(() => _setTrain(journey, 0, journey.legs.length - 1, picked.card.id));
      return;
    }
    await _takeTrain(query, picked);
  }

  /// 다른 선로로 가는 열차를 골랐다. 그 경로를 골라 열차를 붙인다. 더하지 못하면 알린다.
  Future<void> _takeTrain(JourneyQuery query, RouteTrain train) async {
    final messenger = ScaffoldMessenger.of(context);
    final failed = context.t.train.addFailed;
    final way = await _addWay(query, train);
    if (!mounted || query != _shown) return;
    if (way == null) {
      showNotice(messenger, failed);
      return;
    }
    _setTrain(way, 0, way.legs.length - 1, train.card.id);
    _route.choose(way.pathKey, reveal: true);
  }

  /// 열차의 길이 후보에 있으면 그 경로, 없으면 후보 끝에 더한 경로. 후보의 수와 1번은 바뀌지 않는다. 더하지 못했거나 그사이 질의가 바뀌었으면 null이다.
  Future<Journey?> _addWay(JourneyQuery query, RouteTrain train) async {
    final network = ref.read(networkProvider);
    _route.setPending(true);
    JourneyDisplay? shown;
    Journey? way;
    try {
      final listed = await ref.read(journeyDisplayProvider(query).future);
      way = listed?.choices.where((c) => sameTrack(train.way, c.journey)).firstOrNull?.journey;
      if (way == null) {
        final made = way = storedJourney(network, train.way.legs, date: query.date);
        final calls = await journeyCalls(network, ref.read(journeyLinksProvider), made);
        if (!mounted || query != _shown) return null;
        ref.read(journeyCombosProvider(query).notifier).add((journey: made, calls: calls));
      }
      shown = await ref.read(journeyDisplayProvider(query).future);
    } on Object {
      shown = null;
    }
    if (!mounted || query != _shown) return null;
    _route.setPending(false);
    return way == null || shown == null || shown.indexOf(way) < 0 ? null : way;
  }

  /// 사용자가 값을 정한 경계인가.
  bool _userSet(Journey journey, _BoundaryKey key) => _alight.containsKey(key) || (_trainAlight[(journey.pathKey, key)] ?? false);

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
      if (_trains[before] case final kept? when kept.length == stored.legs.length) {
        _trains[stored.pathKey] ??= kept;
        if (_trainsPicked.contains(before)) _trainsPicked.add(stored.pathKey);
      }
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
    // 기억한 선택이 첫 후보가 아니면 목록이 올 때까지 저장하지 않는다(고른 적 없는 길이 저장되지 않게, DESIGN §6.1)
    final waiting = !editStored && !listed && _route.chosen != null && _route.chosen != first?.pathKey;
    final named = journey == null ? null : ref.watch(legLabelsProvider(journey));
    final labels = named?.value;
    final ends = journey == null ? noEndWalks : ref.watch(endWalksProvider(journey)).value ?? noEndWalks;
    // 운휴·우회 안내의 노선 이름은 입력한 날 이름이다
    final dayBook = ref.watch(nameBookOnProvider(date == null ? null : DateSpan.parse(date).hi));
    String lineNames(List<String> lines) => lines.map((line) => nameIn(dayBook.lines, line)).join(' · ');
    // 경계마다의 판정과 스위치 값. 읽는 중인 경계가 있으면 저장하지 않는다
    final legs = journey?.legs ?? const <JourneyLeg>[];
    // 이름은 목록과 상세가 함께 읽는다
    final cards = ref.watch(trainCatalogProvider).value ?? const <String, TrainCard>{};
    final trains = journey == null ? const <String?>[] : _trainsOf(journey, stored: editStored);
    final states = [
      for (var i = 0; i + 1 < legs.length; i++)
        () {
          final read = ref.watch(boundaryCallProvider((journey: journey!, index: i)));
          final call = callWithTrain(ref.read(networkProvider), journey, i, trains ?? const [], read.call,
              services: _services[journey.pathKey] ?? const []);
          return (call: call, loading: call == null && read.loading);
        }(),
    ];
    final keys = _keysOf(legs);
    // 질의가 바뀌고 고른 후보가 정해지면 그 후보에 없는 열쇠는 버린다. 화면에 보이는 값에는 영향이 없어 그리기 중에 지운다
    if (query != _tidied && journey != null && !waiting && (listed || query?.via.isEmpty == true)) {
      _tidied = query;
      _alight.removeWhere((key, _) => !keys.contains(key));
      _bound.removeWhere((key, _) => !keys.contains(key));
    }
    // 다른 후보나 다른 역의 경로는 펼친 구간 없이 연다. 같은 구간이 들어 있어도 이어 쓰지 않는다
    if (journey != null && !waiting) {
      final on = [from?.node, to?.node, for (final via in _via) via.node, journey.pathKey].join('|');
      if (_openOn != on) _openStops.clear();
      _openOn = on;
    }
    final network = ref.watch(networkProvider);
    // 날짜를 고쳤으면 고치기 전의 경계 값을 같은 역의 경계로 옮긴다. 사용자가 바꾼 값은 사용자 값으로 남는다
    final stations = _stationKeys(network, legs);
    if (_before case final before? when !waiting) {
      for (final (i, station) in stations.indexed) {
        final mark = before.marks[station];
        if (mark == null || states[i].call?.toggle != true) continue;
        (mark.user ? _alight : _carriedAlight).putIfAbsent(keys[i], () => mark.value);
      }
    }
    final loading = trains == null || states.any((state) => state.loading);
    final routeMarks = ref.watch(routeMarksProvider).value;
    final sameNamed = ref.watch(sameNamedProvider).value ?? SameNames.none;
    final serviceNames = ref.watch(serviceNamesProvider).value ?? const <String, String>{};
    // 지금 값으로 구간 표시(고른 계통·직통 묶음). 판정을 다 읽은 뒤에만 정한다
    final calls = loading || journey == null ? null : [for (final s in states) s.call!];
    final alight = calls == null ? List.filled(states.length, true) : _alightsOf(journey!, calls);
    final transfers = [for (var i = 0; i + 1 < legs.length; i++) network.transferKind(legs[i].to, legs[i + 1].from, journey?.day)];
    final picks = journey == null ? const <String?>[] : (_services[journey.pathKey] ?? const <String?>[]);
    final touched = {for (var i = 0; i < keys.length; i++) if (_userSet(journey!, keys[i])) i};
    // 서류로만 나뉜 경계는 스위치를 숨긴다. 「전체 수정」은 저장된 값을 고치는 화면이라 모두 보인다
    final nominal = edit != null || journey == null || calls == null ? const <int>{} : nominalBoundaries(network, journey, calls, alighted: alight, picks: picks);
    // 열차가 끈 환승은 날짜를 고쳐도 옮기지 않는다. 열차를 떼면 돌아갈 값이다
    final settledAlight = calls == null ? alight : _alightsOf(journey!, calls, aboard: false);
    final marks = calls == null || journey == null
        ? null
        : legMarks(network, journey, calls, alighted: alight, picks: picks, marks: routeMarks, sameNamed: sameNamed);
    final ridden = calls == null || journey == null ? null : _routeTrains(journey, calls);
    // 구간을 통째로 달리는 열차. 구간 줄의 고르기에 넣는다
    final rules = NamedTrains.of(network), rideDay = _date == null ? null : DateSpan.parse(_date!);
    final runs = [
      if (journey != null)
        for (final run in ref.watch(legTrainsProvider(journey)).value ?? const <TrainRun>[])
          // 기준일보다 이른 날짜는 경로가 날짜 모름으로 풀린다. 그날 다니기 전인 열차는 고르지 못하게 여기서 뺀다
          if (rules.train(run.trainId) case final train? when !rules.editionOn(train, rideDay).note.notRunning) run,
    ];
    final whole = query == null ? const <RouteTrain>[] : ref.watch(routeTrainsProvider(query)).value ?? const <RouteTrain>[];
    _riding = editStored || journey == null || trains == null || trains.every((train) => train == null)
        ? null
        : (
            journey: journey,
            trains: trains,
            picked: _trainsPicked.contains(journey.pathKey),
            on: {for (final (i, station) in stations.indexed) if (_trainAlight[(journey.pathKey, keys[i])] ?? false) station},
          );
    if (_moving case final trip? when listed && !editStored && journey != null && !_movingNow && !_route.pending) {
      _movingNow = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_moveTrains(query!, journey, trip)));
    }
    final stops = marks == null || journey == null
        ? null
        : stopsOfLegs(network, journey, marks, calls: calls!, trains: ridden, passes: true, on: stopDay(network, journey, today: today));
    final stopCount = stops?.fold(0, (sum, leg) => sum + leg.stopCount) ?? 0;
    final nodeNames = journey == null ? null : ref.watch(legNodeNamesProvider(journey)).value;
    _storedShown = !editStored || calls == null || marks == null || labels == null
        ? null
        : (journey: stored, calls: calls, marks: marks, labels: labels, stopCount: stopCount);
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
        : displaySegments(network, journey!, marks, labels, serviceNames: serviceNames, naming: display?.naming, routeNames: routeNames, trains: ridden);
    // 저장하는 계통은 사용자가 고른 것만이다(자동 직통 계통은 표시만)
    final saved = marks == null ? const <String?>[] : [for (final m in marks) m.source == LegMarkSource.picked ? m.serviceId : null];
    // 「왕복」: 두 역이 같으면 없다. 고른 경로를 똑같이 돌아올 수 없으면 까닭을 보이고 끈다 (DESIGN §6.1)
    final oneStation = from != null && to != null && network.sameStation(from.node, to.node);
    final roundTripShown = edit == null && !oneStation;
    final wayBack = !roundTripShown || journey == null || calls == null ? null : _wayBack(journey, date, alight, saved, trains!);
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
    final canSave = journey != null && _moving == null && !writing && !loading && !waiting && !blocked && !unnamed && calls != null;
    final settled = calls == null || labels == null || waiting ? null : (
      lines: [
        for (final (i, label) in labels.indexed)
          if (i == 0 || label.line != labels[i - 1].line) label.line,
      ],
      marks: {
        for (final (i, call) in calls.indexed)
          // 저장된 경로의 경계는 모두 적어 둔 값이고, 나머지는 사용자가 바꾼 것만 옮긴다
          if (editStored || (call.toggle && touched.contains(i)))
            stations[i]: (value: settledAlight[i], user: touched.contains(i), name: (call.hop?.atAfter ?? false) && i + 1 < labels.length ? labels[i + 1].from : labels[i].to),
      },
    );
    _settled = settled;
    // 전체 수정의 안내 줄
    final droppedService = marks != null && picks.indexed.any((e) => e.$2 != null && e.$1 < marks.length && marks[e.$1].source != LegMarkSource.picked);
    final refused = editStored && _dateTouched && calls != null && _refused(date, alight);
    final released = edit == null ? const <String, String>{} : _releasedTrains(cards, journey, trains, stored: editStored);
    final lost = {for (final id in _lost) cards[network.resolveId(id).id]?.name ?? context.t.train.kind};
    final editNotes = edit == null
        ? const <String>[]
        : [
            if (!edit.sameDate && !_dateTouched) t.datesDiffer,
            if (_overlapped && cleared) t.overlapHint,
            if (editStored && _shape.kind == JourneyShapeKind.gap) t.gapNote,
            if (editStored && _shape.kind == JourneyShapeKind.pairMismatch) t.pairNote,
            if (edit.hasPieces && !editStored) t.splitMerged,
            if (droppedService) t.serviceCleared,
            for (final name in {...released.values, ...lost}) context.t.train.released(name: name),
            if (settled != null) ..._dateNotes(t, settled.lines, {for (final (i, station) in stations.indexed) station: settledAlight[i]}),
            // 탄 기록을 앞날로 옮기면 통계에서 빠진다고 알린다(기록 하나의 수정과 같다)
            if (isPlannedInput(date, today) && edit.members.any((ride) => !isPlannedInput(ride.dateInput, today))) context.t.planned.becomes,
          ];
    if (editStored && segments != null) _storedText = _summaryText(context, segments, stored, stopCount, estimated: _estimated(network, stored));
    final saveRoute = journey;
    void onSave() => guarded(
          () => edit == null
              ? _save(saveRoute!, alight, saved, trains!, name: _routeName(context.t, segments), back: _roundTrip ? wayBack : null)
              : _saveEdit(saveRoute!, alight, saved, trains!, stored: editStored, announced: {...released.keys, ..._lost}),
          failed: context.t.session.saveFailed,
        );
    // 경로 줄과 상세를 보인다
    final routed = (first != null || editStored) && (journey != null || cleared);
    final resetButton = TextButton.icon(
      key: const ValueKey('journey-edit-reset'),
      onPressed: _resetStored,
      icon: const Icon(Icons.undo, size: 18),
      label: Text(t.storedRestore),
    );
    // 지우기는 되돌릴 수 있어도 위험한 동작이라 경고 색이다
    final deleteButton = TextButton(
      key: const ValueKey('journey-edit-delete'),
      style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
      onPressed: writing ? null : _deleteEdit,
      child: Text(t.editDelete),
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
              JourneyPickRow(label: t.from, value: from?.name, placeholder: t.choose, onTap: () => _pick(true)),
              for (final (i, via) in _via.indexed)
                JourneyViaRow(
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
              // 경유 추가와 맞바꾸기가 출발·도착 사이의 한 줄을 나눠 쓴다. 경유가 다 차면 맞바꾸기만 남는다
              if (from != null && to != null)
                Row(
                  children: [
                    Expanded(
                      child: _via.length < maxVia
                          ? ListTile(
                              contentPadding: const EdgeInsets.only(left: 24, right: 8),
                              leading: const Icon(Icons.add),
                              title: Text(t.viaAdd),
                              onTap: _addVia,
                            )
                          : const SizedBox.shrink(),
                    ),
                    IconButton(
                      key: const ValueKey('journey-swap'),
                      tooltip: context.t.session.swapEndpoints,
                      constraints: const BoxConstraints.tightFor(width: 48, height: 48),
                      icon: const Icon(Icons.swap_horiz),
                      onPressed: _swapEnds,
                    ),
                    // 그림의 오른쪽 끝이 위아래 줄의 화살표와 맞는다
                    const SizedBox(width: 12),
                  ],
                ),
              JourneyPickRow(
                label: t.to,
                value: to?.name,
                placeholder: t.choose,
                onTap: () => _pick(false),
                option: roundTripShown
                    ? JourneyRoundTripBox(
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
              JourneyPickRow(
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
              if (routed) ...[
                // 운휴·우회 안내는 질의 단위로 한 번이다
                if (!editStored && detour.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                    child: Text(t.detour(lines: lineNames(detour)), style: text.bodySmall?.copyWith(color: tokens.textMuted)),
                  ),
                JourneyChoiceRow(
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
                // 이 두 역을 한 번에 잇는 열차. 없으면 줄도 없다
                if (whole.isNotEmpty && journey != null && calls != null)
                  JourneyTrainRow(
                    label: context.t.train.kind,
                    value: _trainNames(cards, trains!),
                    onTap: _route.pending ? null : () => _openTrains(query!, journey, whole, trains, labels),
                  ),
                if (edit == null && lost.isNotEmpty)
                  Padding(
                    key: const ValueKey('journey-train-lost'),
                    padding: const EdgeInsets.fromLTRB(24, 0, 16, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final name in lost)
                          NoticeText(context.t.train.released(name: name), style: text.bodySmall?.copyWith(color: tokens.noticeSuspended.title)),
                      ],
                    ),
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
                          resetButton,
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
                    child: NoticeText(t.noneHint, textAlign: TextAlign.center, style: text.bodyMedium?.copyWith(color: tokens.textMuted)),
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
                            Text(kmStopsText(context, '${kmLabelOf(journey.meters, estimated: _estimated(network, journey))} km', stopCount), style: text.titleLarge),
                            // 돌아오는 길이 다른 선로일 수 있어(新垂井) 두 길의 거리를 더한다
                            if (_roundTrip && wayBack != null)
                              Text(
                                t.roundTripKm(
                                    km: kmLabelOf(journey.meters + wayBack.journey.meters,
                                        estimated: _estimated(network, journey) || _estimated(network, wayBack.journey))),
                                key: const ValueKey('journey-round-trip-km'),
                                style: text.titleMedium?.copyWith(color: tokens.textMuted),
                              ),
                          ],
                        ),
                        if (segments != null) ...[
                          Text(
                            [_countText(t, segments, alight), ...endNotes(context, ends)].join(' · '),
                            key: const ValueKey('journey-counts'),
                            style: text.bodySmall?.copyWith(color: tokens.textMuted),
                          ),
                          _HeaderStrip(segments: segments, calls: calls!, transfers: transfers, alight: alight, ends: ends),
                        ],
                      ],
                    ),
                  ),
                  // 역마다 한 줄. 구간 띠는 역 사이(같은 노선 계통 변경 경계도 줄로 둔다, DESIGN §6.1)
                  if (ends.entry case final entry?) ...[
                    JourneyEndStationRow(key: const ValueKey('journey-entry'), name: endName(context, entry), entry: true),
                    JourneyEndWalkBand(kind: entry.kind),
                  ],
                  JourneyStationRow(
                    name: StopTitle(labels?.first.from ?? ''),
                    role: StationRole.board,
                    walked: ends.entry != null,
                    forks: forks.atRow[0]?.length ?? 0,
                    onFork: forks.atRow[0] == null ? null : () => openForks(forks.atRow[0]!),
                  ),
                  for (final (i, leg) in legs.indexed) ...[
                    if (marks != null && labels != null && i < labels.length)
                      JourneyLegBand(
                        mark: marks[i],
                        name: shownLineName(train: ridden?.nameAt(i), service: serviceNames[marks[i].serviceId], line: legalOf(i)).name,
                        train: ridden?.nameAt(i) != null,
                        trains: runs.where((run) => run.from <= i && i <= run.to && cards.containsKey(run.trainId)).length,
                        note: choiceNoteText(context, notes[i]),
                        legal: legalOf(i),
                        km: '${kmLabelOf(leg.meters, estimated: network.kmEstimatedBetween(leg.lineId, leg.from, leg.to, date: journey.dated ? journey.day : null))} km',
                        stopCount: stops![i].stopCount,
                        stops: [
                          for (final row in stops[i].rows) (name: nodeNames == null ? '' : nameIn(nodeNames[i], row.node), skipped: row.skipped),
                        ],
                        open: _openStops.contains(_legKey(leg)),
                        onToggle: () => setState(() => _openStops.remove(_legKey(leg)) || _openStops.add(_legKey(leg))),
                        options: marks[i].options.length,
                        onPick: (marks[i].pickable || runs.any((run) => run.from <= i && i <= run.to && cards.containsKey(run.trainId))) && !_route.pending
                            ? () => _openService(journey, i, calls!, alight, picks, touched, labels, runs)
                            : null,
                        forks: forks.atLeg[i]?.length ?? 0,
                        onFork: forks.atLeg[i] == null ? null : () => openForks(forks.atLeg[i]!),
                      )
                    else
                      const SizedBox(height: 30),
                    if (i + 1 < legs.length)
                      JourneyStationRow(
                        key: ValueKey('journey-boundary-$i'),
                        name: labels == null || i + 1 >= labels.length
                            ? const StopTitle('')
                            : boundaryTitle(states[i].call?.hop, transfers[i], labels[i].to, labels[i + 1].from),
                        passing: labels == null || i + 1 >= labels.length ? null : passingAt(states[i].call?.hop, labels[i].to, labels[i + 1].from),
                        role: StationRole.boundary,
                        call: states[i].call,
                        transfer: transfers[i],
                        // 스위치의 처음 값은 경로 전체로 정한다. 다 읽기 전에 보이면 켜졌다가 꺼진다
                        loading: states[i].loading || calls == null && states[i].call!.toggle,
                        value: alight[i],
                        nominal: nominal.contains(i),
                        onChanged: (value) => setState(() {
                          final aboard = (journey.pathKey, keys[i]);
                          _trainAlight.containsKey(aboard) ? _trainAlight[aboard] = value : _alight[keys[i]] = value;
                          _touched = true;
                        }),
                        forks: forks.atRow[i + 1]?.length ?? 0,
                        onFork: forks.atRow[i + 1] == null ? null : () => openForks(forks.atRow[i + 1]!),
                      ),
                  ],
                  JourneyStationRow(name: StopTitle(labels?.last.to ?? ''), role: StationRole.exit, walked: ends.exit != null),
                  if (ends.exit case final exit?) ...[
                    JourneyEndWalkBand(kind: exit.kind),
                    JourneyEndStationRow(key: const ValueKey('journey-exit'), name: endName(context, exit), entry: false),
                  ],
                  const SizedBox(height: 24),
                ],
                if (edit != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                    child: Align(alignment: Alignment.centerLeft, child: deleteButton),
                  ),
              ] else if (result case final JourneyMiss miss)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Center(child: Text(_missText(context.t, miss, lineNames), textAlign: TextAlign.center)),
                ),
              // 고친 역·날짜로 길이 없어도 저장된 경로로 돌아가거나 지울 수 있다
              if (edit != null && !routed)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                  child: Wrap(spacing: 8, children: [if (_touched) resetButton, deleteButton]),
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

/// 여러 노선 한 번에 기록의 주소(`/journey?from=&to=&date=`). 주소가 역과 날짜를 주면(열차로 기록의 「다른 역에서 승하차」) 역 이름을 읽고 고른 채로
/// 연다. 이 판에 없는 역은 고르지 않는다. 날짜가 비어 있으면(`date=`) 날짜 모름이고, 없거나 날짜가 아니면 기본 탑승일이다.
class JourneyEntryScreen extends ConsumerWidget {
  const JourneyEntryScreen({super.key, this.from, this.to, this.date});

  final String? from;
  final String? to;
  final String? date;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final day = switch (date) {
      null => null,
      '' => const DateAnswer(null),
      final raw => _isDate(raw) ? DateAnswer(raw) : null,
    };
    if (from == null && to == null) return JourneyScreen(initialDate: day);
    return switch (ref.watch(_entryStationsProvider((from: from, to: to, date: day == null ? ref.read(rideDefaultDateProvider) : day.value)))) {
      AsyncValue(hasValue: true, value: final stations?) => JourneyScreen(initialFrom: stations.from, initialTo: stations.to, initialDate: day),
      AsyncValue(hasError: true) => JourneyScreen(initialDate: day),
      _ => Scaffold(appBar: AppBar(title: AppBarTitle(context.t.journey.title))),
    };
  }
}

bool _isDate(String raw) {
  try {
    DateSpan.parse(raw);
    return true;
  } on FormatException {
    return false;
  }
}

final _entryStationsProvider =
    FutureProvider.autoDispose.family<({_Station? from, _Station? to}), ({String? from, String? to, String? date})>((ref, ends) async {
  final network = ref.read(networkProvider);
  final known = network.data.publicNodes;
  // 주소의 날짜는 적은 그대로(「2016-XX-XX」, 「198X-XX-XX」, 기준일 전의 날)라 이름을 고르는 하루로 옮긴다. 화면 본문의 역 이름과 같은 날이다
  final day = network.rideDate(ends.date == null ? null : DateSpan.parse(ends.date!))?.hi;
  final nodes = [for (final node in [ends.from, ends.to]) if (node != null && known.contains(node)) node];
  final names = nodes.isEmpty ? const <String, String>{} : await ref.read(nodeNamesOnProvider)(nodes, date: day);
  _Station? station(String? node) => node != null && nodes.contains(node) ? (node: node, name: nameOr(names[node], node)) : null;
  return (from: station(ends.from), to: station(ends.to));
});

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
  const _EditConfirmDialog({required this.edit, required this.lost, required this.moved, required this.released});

  final JourneyEditSeed edit;
  final List<Ride> lost;
  final List<Ride> moved;

  /// 저장하면 기록에서 떨어질 애칭 열차의 이름.
  final List<String> released;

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
          if (released.isNotEmpty) ...[
            if (lost.isNotEmpty || moved.isNotEmpty) const SizedBox(height: 8),
            for (final name in released) NoticeText(t.train.released(name: name), style: text.titleSmall),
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
  const _HeaderStrip({required this.segments, required this.calls, required this.transfers, required this.alight, required this.ends});

  final List<DisplaySegment> segments;
  final List<BoundaryCall> calls;

  /// 경계마다 환승의 갈래.
  final List<TransferKind?> transfers;
  final List<bool> alight;
  final EndWalks ends;

  @override
  Widget build(BuildContext context) => RouteStrip(
        height: 8,
        lead: ends.entry != null,
        tail: ends.exit != null,
        pieces: [
          for (final (k, s) in segments.indexed) StripPiece(hueBands(s.hues, routeNeutral(context, k))),
        ],
        cuts: [
          for (final s in segments.take(segments.length - 1))
            if (stopMarkOf(calls[s.last], transfers[s.last], alighted: true) == StopMark.walk)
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

/// 「저장된 경로」 타일의 요약: 첫 표시 이름(계통을 고르면 계통 이름, 구간이 둘 이상이면 「외 n」)과 km, 서는 역 수. [estimated]면 km에 `?`를 단다.
String _summaryText(BuildContext context, List<DisplaySegment>? segments, Journey journey, int stops, {bool estimated = false}) {
  final (:name, :value) = _summaryOf(context.t, segments, journey, estimated: estimated);
  return ['$name$value', if (stops > 0) context.t.journey.stops(n: stops)].join(' · ');
}

/// 요약을 이름과 줄이지 않을 뒤(「외 n · km」)로 나눈 것. [lead]는 이름 앞의 말(「저장된 경로」)이다.
({String name, String value}) _summaryOf(Translations t, List<DisplaySegment>? segments, Journey journey, {String? lead, bool estimated = false}) {
  final km = '${kmLabelOf(journey.meters, estimated: estimated)} km';
  if (segments == null || segments.isEmpty) return lead == null ? (name: km, value: '') : (name: lead, value: ' · $km');
  final more = segments.length > 1 ? ' ${t.journey.linesMore(n: segments.length - 1)}' : '';
  return (name: [?lead, segments.first.name].join(' · '), value: '$more · $km');
}

/// 길이 없을 때의 안내 (DESIGN §6.1). 운휴 칸을 지나면 길이 나오면 그 노선, 끝 역에 그날 서는 노선이 없으면
/// 그 역, 그 밖은 「이어지는 경로 없음」이다.
String _missText(Translations t, JourneyMiss miss, String Function(List<String>) lineNames) {
  if (miss.via) return t.journey.viaNone;
  if (miss.suspendedLines.isNotEmpty) return t.journey.suspendedMiss(lines: lineNames(miss.suspendedLines));
  if (miss.from == JourneyMissReason.noStop) return t.journey.noStopFrom;
  if (miss.to == JourneyMissReason.noStop) return t.journey.noStopTo;
  return t.journey.none;
}

/// 펼친 구간의 열쇠: 계통, 두 끝, 도는 방향.
typedef _LegKey = (String routeId, String from, String to, String? direction);

_LegKey _legKey(JourneyLeg leg) => (leg.routeId, leg.from, leg.to, leg.direction);

/// 고른 후보 하나의 열차: 경로, 구간마다의 열차, 사용자가 골랐는가, 열차 안에서 내린 것으로 켠 역.
typedef _TrainTrip = ({Journey journey, List<String?> trains, bool picked, Set<_StationKey> on});

/// 경계의 열쇠: 앞 구간이 끝난 역, 뒤 구간이 시작한 역, 두 계통, 그런 경계 가운데 몇 번째인가. 경유로 같은 곳을 두 번 갈아타는 경로에서 두 경계를 가른다.
typedef _BoundaryKey = (String x, String y, String routeA, String routeB, int nth);

List<_BoundaryKey> _keysOf(List<JourneyLeg> legs) {
  final seen = <(String, String, String, String), int>{};
  return [
    for (var i = 0; i + 1 < legs.length; i++)
      () {
        final at = (legs[i].to, legs[i + 1].from, legs[i].routeId, legs[i + 1].routeId);
        final nth = seen[at] ?? 0;
        seen[at] = nth + 1;
        return (at.$1, at.$2, at.$3, at.$4, nth);
      }(),
  ];
}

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
