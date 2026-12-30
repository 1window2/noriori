import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/session_providers.dart';
import 'record_session_controller.dart' show DraftBusy, DraftFailed, DraftOutcome, DraftReady, DraftUnridable, RideTicketData;
import '../../../app/shown_name.dart';

/// 운행 계통 입력의 상태. 한 줄 노선도에서 두 역을 고른다 (DESIGN §8).
final class ServiceSessionState {
  const ServiceSessionState({
    this.service,
    this.title = '',
    this.dateInput,
    this.edition,
    this.all = const [],
    this.stops = const [],
    this.open = const {},
    this.names = const {},
    this.japanese = const {},
    this.readings = const {},
    this.lines = const {},
    this.gapEdges = const [],
    this.reachable,
    this.from,
    this.to,
    this.up,
    this.ways,
    this.laps = 1,
    this.path = const [],
    this.legs,
    this.summary = const [],
    this.meters,
    this.hops = const {},
  });

  final NetService? service;
  final String title;
  final String? dateInput;

  /// 탑승일의 판. 날짜를 모르면 지금 판, 그날 판이 없으면 마지막 판을 그린다.
  final NetServiceEdition? edition;

  /// 그 판 경로의 모든 역. 서지 않는 역도 들어 있고 구간 분해에 쓴다.
  final List<ServiceStop> all;

  /// 화면의 행. 그 판의 계통 열차가 서는 역만이고, 날짜와 상관없이 그린다. 그날 없는 역은 흐리게 그린다.
  final List<ServiceStop> stops;

  /// 그날 고를 수 있는 역.
  final Set<String> open;
  final Map<String, String> names;

  /// 역 이름 곁에 작게 적는 일본어 이름. 역 선택기와 같다
  final Map<String, String> japanese;

  /// 일본어판에서 역 이름 옆에 다는 읽기(히라가나). 다른 언어판은 비어 있다
  final Map<String, String> readings;
  final Map<String, String> lines;

  /// 화면 행 사이(`stops[g]`–`stops[g + 1]`)마다 지나는 구간(판 안의 정수 키). 서지 않는 역까지 넣어 나눈다.
  /// 탄 구간(riddenEdgesProvider)과 견주어 이미 탄 칸을 옅게 칠한다 (DESIGN §8.0.1). 나눌 수 없는 칸은 비어 있다
  final List<Set<int>> gapEdges;

  /// 출발역만 골랐을 때 그 역에서 갈 수 있는 역(전체 목록의 자리). 한 방향 운행·정차로 막힌 역은 빠진다. null이면 막는 것이 없다
  final Set<int>? reachable;
  final ServiceStop? from;
  final ServiceStop? to;

  /// 고리의 방향. 고르지 않으면 짧은 쪽이다.
  final bool? up;

  /// 고리에서 두 방향의 거리.
  final ({int up, int down})? ways;

  /// 한 바퀴를 몇 번 돌았는가.
  final int laps;

  /// 고른 구간을 지나는 역. 행에 있는 역(정차역)만이다.
  final List<ServiceStop> path;
  final List<RideLeg>? legs;
  final List<ServiceLegSummary> summary;
  final int? meters;

  String nameOf(String node) => nameIn(names, node);

  /// 고리의 「+N역」: 출발역을 고를 때 한 번 센 값이다(전체 목록의 자리 → 역 수). 고르면 처음에 도는 쪽으로 센다. 고리가 아니면 비어 있다
  final Map<int, int> hops;

  /// 한 바퀴를 골랐는가. 같은 역이 두 번 나오는 고리에서는 자리가 같아야 한 바퀴다.
  bool get isLap => switch ((from, to)) {
        (final from?, final to?) => ServiceSplitter.samePlace(all, from, to),
        _ => false,
      };

  /// 출발역을 고른 뒤 도착역 후보까지 몇 역인가. 그 계통이 서는 역만 센다 (DESIGN §1.5 거리 힌트).
  int? stopsAway(ServiceStop stop) {
    final start = from;
    if (start == null || to != null || !open.contains(stop.node) || start.index == stop.index) {
      return null;
    }
    // 그 방향으로 갈 수 없는 역(한 방향 운행·정차)에는 거리를 달지 않는다
    if (reachable case final ok? when !ok.contains(stop.index)) return null;
    if (hops[stop.index] case final n?) return n;
    final lo = start.index < stop.index ? start.index : stop.index;
    final hi = start.index < stop.index ? stop.index : start.index;
    return stops.where((s) => s.index > lo && s.index <= hi && open.contains(s.node)).length;
  }

  /// `stops[index]`와 다음 역 사이가 고른 구간에 드는가. 역이 아니라 자리로 본다: 같은 역이 두 번 나오면 지난 자리만 칠한다.
  bool covers(int index) {
    if (index < 0 || index + 1 >= stops.length) return false;
    int place(ServiceStop stop) => ServiceSplitter.placeOf(all, stop);
    final p = place(stops[index]), q = place(stops[index + 1]);
    for (var at = 0; at + 1 < path.length; at++) {
      final a = place(path[at]), b = place(path[at + 1]);
      if ((a == p && b == q) || (a == q && b == p)) return true;
    }
    return false;
  }

  /// 고를 수 있는 역인가. 출발역만 골랐으면 그 방향의 열차로 갈 수 있는 역만이다.
  bool selects(ServiceStop stop) => to != null || stop.index == from?.index || (reachable?.contains(stop.index) ?? true);

  /// `stops[index]`를 지나가는가. 위나 아래 칸이 고른 구간에 들면 지난다. 고리의 처음과 끝은 같은 역이지만 지난 쪽 줄만이다.
  bool passes(int index) => covers(index - 1) || covers(index);
}

/// 기록 수정이 운행 계통 입력을 여는 값. 저장된 구간과 기록 수정 화면의 탑승일이다 (ARCHITECTURE §2.3 `/record/:rideId`).
final class ServiceEditSeed {
  const ServiceEditSeed({required this.legs, required this.dateInput, this.editingRideId});

  final List<RideLeg> legs;
  final String? dateInput;

  /// 고치는 기록. 이미 탄 칸을 칠할 때 이 기록은 뺀다.
  final RideId? editingRideId;
}

sealed class ServiceOutcome {
  const ServiceOutcome();
}

/// 저장 결과. 승차권에 그대로 넘긴다.
final class ServiceSaved extends ServiceOutcome {
  const ServiceSaved(this.change, {required this.ticket});

  final Change change;
  final RideTicketData ticket;
}

/// 그날 그 구간을 탈 수 없다. 경고하고 저장하지 않는다 (DESIGN §2.8 J).
final class ServiceUnridable extends ServiceOutcome {
  const ServiceUnridable();
}

final serviceSessionProvider =
    NotifierProvider.autoDispose<ServiceSessionController, ServiceSessionState>(
  ServiceSessionController.new,
);

final class ServiceSessionController extends Notifier<ServiceSessionState> {
  @override
  ServiceSessionState build() => const ServiceSessionState();

  Network get _network => ref.read(networkProvider);

  ServiceSplitter get _splitter => ServiceSplitter(_network);

  /// 지금 판이 고리로 도는가. 고리 계통도 고리가 되기 전 판은 한 줄이다([ServiceSplitter.loops]).
  bool get _loops => _splitter.loops(state.service!, state.all);

  /// 고리를 두 방향으로 도는가. 한 방향으로만 도는 계통(伊予鉄 1号線, 富山 3系統)은 방향을 묻지 않는다.
  bool get _bothWays => _splitter.turns(state.service!, state.all, _date).length > 1;

  /// 고를 때 쓰는 날짜. 기준일보다 이르면 날짜 모름이다 (DESIGN §4.6).
  DateSpan? get _date {
    final raw = state.dateInput;
    return raw == null ? null : _network.rideDate(DateSpan.parse(raw));
  }

  /// 겹쳐 부른 열기 가운데 마지막 것만 상태를 채운다.
  int _opens = 0;

  /// 운행 계통을 연다. 이 판에 없는 ID면(낡은 링크) 거짓이고 화면이 닫는다.
  /// 이름을 읽는 사이 화면을 떠났거나 다른 열기가 시작됐으면 상태를 건드리지 않는다(참: 닫을 일이 아니다).
  ///
  /// [fromNode]를 주면 그 역을 출발역으로 골라 둔다. 그날 고를 수 없는 역이면(통과·운휴) 고르지 않는다.
  Future<bool> open(String serviceId, {String? fromNode}) async {
    final service = _network.data.services.where((s) => s.id == serviceId).firstOrNull;
    if (service == null) return false;
    final run = ++_opens;
    final reader = ref.read(packReaderProvider);
    // 기본 날짜는 노선과 같다: 오늘 운행하는 계통이면 오늘, 끝난 계통이면 날짜 모름 (長野新幹線).
    // 오늘은 04:00에 바뀐다(막차 기준, DESIGN §8.0)
    final today = ref.read(rideDefaultDateProvider);
    final current = _splitter.edition(service, _network.rideDate(DateSpan.parse(today))) != null;
    final title = nameOr((await reader.serviceNames([serviceId]))[serviceId], serviceId);
    if (!ref.mounted || run != _opens) return true;
    final day = current ? _network.rideDate(DateSpan.parse(today)) : null;
    final (names, aside) = await (_namesOn(service, day), _asideOn(service, day)).wait;
    if (!ref.mounted || run != _opens) return true;
    state = ServiceSessionState(
      service: service,
      title: title,
      dateInput: current ? today : null,
      names: names,
      japanese: aside.japanese,
      readings: aside.readings,
    );
    _applyDate();
    if (fromNode != null) _pickFrom(fromNode);
    return true;
  }

  /// 지도에서 돌아온 화면이 떠날 때의 상태 [saved]를 한 번에 되돌린다. 떠 있는 열기가 뒤늦게 끝나도 이 상태를 덮지 않는다.
  /// 그사이 앱 언어가 바뀌었을 수 있어 이름만 다시 읽는다.
  void restoreSnapshot(ServiceSessionState saved) {
    _opens++;
    state = saved;
    if (saved.service != null) unawaited(_renaming = _rename());
  }

  /// [node]의 역을 출발역으로 고른다. 노드가 같은 줄이 먼저이고, 없으면 같은 역·같은 환승역의 줄이다.
  void _pickFrom(String node) {
    final open = [for (final stop in state.stops) if (state.open.contains(stop.node)) stop];
    final found = open.where((stop) => stop.node == node || stop.onward == node).firstOrNull ??
        open.where((stop) => sameStationUnit(_network, stop.node, node)).firstOrNull;
    if (found != null) tap(found);
  }

  /// 기록 수정으로 연다. 탑승일은 기록 수정 화면의 값 그대로이고, 저장된 구간이 되도록 두 역·고리 방향·바퀴 수를 다시 고른다.
  /// 이 판에 없는 운행 계통이면 거짓이다. 그날 판으로 저장된 구간을 다시 만들 수 없으면 고르지 않고 연다(처음부터 고른다).
  Future<bool> openForEdit(String serviceId, ServiceEditSeed seed) async {
    final service = _network.data.services.where((s) => s.id == serviceId).firstOrNull;
    if (service == null) return false;
    final run = ++_opens;
    final reader = ref.read(packReaderProvider);
    final title = nameOr((await reader.serviceNames([serviceId]))[serviceId], serviceId);
    if (!ref.mounted || run != _opens) return true;
    final raw = seed.dateInput;
    final day = raw == null ? null : _network.rideDate(DateSpan.parse(raw));
    final (names, aside) = await (_namesOn(service, day), _asideOn(service, day)).wait;
    if (!ref.mounted || run != _opens) return true;
    state = ServiceSessionState(
      service: service,
      title: title,
      dateInput: raw,
      names: names,
      japanese: aside.japanese,
      readings: aside.readings,
    );
    _applyDate();
    _restore(seed.legs);
    return true;
  }

  /// 저장된 구간을 다시 만드는 두 역을 찾아 고른다. 끝 역은 다음 부분이 시작하는 같은 역의 다른 노드([ServiceStop.onward])일 수 있고,
  /// 고리는 두 방향과 바퀴 수를 맞춰 본다. 방향까지 같은 것이 먼저이고, 없으면 계통·두 끝만 같은 것이다.
  void _restore(List<RideLeg> stored) {
    if (stored.isEmpty || state.stops.isEmpty) return;
    // 고른 끝이 선로 연결로 곧장 넘어간 칸의 바깥쪽이었으면 저장된 끝은 그 칸의 안쪽 역이다([ServiceSplitter.endsRidden], 伊予鉄 6号線). 제 역이 먼저다
    bool across(ServiceStop stop, NodeId node) {
      final all = state.all, at = stop.index;
      return (stop.jumped && all[at - 1].node == node.value) || (at + 1 < all.length && all[at + 1].jumped && all[at + 1].node == node.value);
    }

    List<ServiceStop> ends(NodeId node) => [
          for (final stop in state.stops) if (stop.node == node.value || stop.onward == node.value) stop,
          for (final stop in state.stops) if (across(stop, node)) stop,
        ];
    final froms = ends(stored.first.fromNode), tos = ends(stored.last.toNode);
    final closed = _loops;
    for (final strict in const [true, false]) {
      String key(RideLeg leg) => '${leg.routeId.value}|${leg.fromNode.value}|${leg.toNode.value}|${strict ? leg.direction : ''}';
      final want = [for (final leg in stored) key(leg)];
      for (final from in froms) {
        for (final to in tos) {
          final lap = ServiceSplitter.samePlace(state.all, from, to);
          if (lap && !closed) continue;
          for (final up in _splitter.turns(state.service!, state.all, _date)) {
            final once = _legs(from, lap ? from : to, up);
            if (once == null || once.isEmpty || want.length % once.length != 0) continue;
            final laps = want.length ~/ once.length;
            if (laps > 1 && !lap) continue;
            final got = [for (final leg in once) key(leg)];
            var same = true;
            for (var i = 0; i < want.length && same; i++) {
              same = want[i] == got[i % got.length];
            }
            if (!same) continue;
            _pick(from, lap ? from : to, closed ? up : null, clampLaps(laps));
            return;
          }
        }
      }
    }
    _restoreByEdges(stored);
  }

  /// 계통·두 끝으로 맞지 않으면(판이 바뀌어 구간의 계통·노드가 달라진 기록) 지나는 구간 집합으로 맞춘다.
  /// 두 끝은 같은 역 묶음이면 되고, 펼친 구간 집합이 같아야 한다. 맞는 후보가 둘 이상이면 고르지 않는다(처음부터 고른다)
  void _restoreByEdges(List<RideLeg> stored) {
    final interpreter = RideInterpreter(_network);
    Set<int> edgesOf(List<RideLeg> legs) => {
          for (final hit in interpreter.ride(Ride.draft(legs: legs, dateInput: state.dateInput)).edges) hit.edge,
        };
    final want = edgesOf(stored);
    if (want.isEmpty) return;
    bool near(ServiceStop stop, NodeId node) =>
        [stop.node, ?stop.onward].any((at) => _network.sameStation(at, node.value));
    final froms = [for (final stop in state.stops) if (near(stop, stored.first.fromNode)) stop];
    final tos = [for (final stop in state.stops) if (near(stop, stored.last.toNode)) stop];
    final closed = _loops;
    final found = <({ServiceStop from, ServiceStop to, bool? up, int laps})>[];
    for (final from in froms) {
      for (final to in tos) {
        final lap = ServiceSplitter.samePlace(state.all, from, to);
        if (lap && !closed) continue;
        for (final up in _splitter.turns(state.service!, state.all, _date)) {
          final once = _legs(from, lap ? from : to, up);
          if (once == null || once.isEmpty) continue;
          final got = edgesOf(once);
          if (got.length != want.length || !got.containsAll(want)) continue;
          final laps = lap && stored.length % once.length == 0 ? stored.length ~/ once.length : 1;
          found.add((from: from, to: lap ? from : to, up: closed ? up : null, laps: clampLaps(laps)));
        }
      }
    }
    if (found.length != 1) return;
    final only = found.single;
    _pick(only.from, only.to, only.up, only.laps);
  }

  /// 기록 수정의 「적용」. 저장하지 않고 고른 구간을 돌려준다. 운행 계통은 그대로 둔다([DraftReady.preserveService]).
  Future<DraftOutcome> draft() async {
    // 날짜를 막 바꿨으면 그날 이름으로 이름표를 다시 구울 때까지 기다린다
    await renamed;
    if (!ref.mounted) return const DraftBusy();
    final legs = state.legs;
    if (legs == null || legs.isEmpty) return const DraftFailed(null);
    if (_unridable()) return const DraftUnridable();
    final ends = _ends;
    return DraftReady(
      legs: legs,
      fromAlighted: ends.from,
      toAlighted: ends.to,
      dateInput: state.dateInput,
      meters: state.meters ?? 0,
      kmEstimated: kmEstimated,
      preserveService: true,
    );
  }

  /// 그날의 역 이름. 날짜를 바꾸면 판이 바뀔 수 있어 모든 판의 역을 함께 읽는다
  Future<Map<String, String>> _namesOn(NetService service, DateSpan? date) => ref.read(packReaderProvider).nodeNames(_nodesOf(service), date: date?.lo);

  /// 모든 판의 역
  Set<String> _nodesOf(NetService service) => {
        for (final edition in service.editions)
          for (final stop in _splitter.stops(service, null, edition: edition)) stop.node,
      };

  /// 역 이름 곁의 일본어 이름과 읽기. 역 선택기(RecordSessionController)와 같은 읽기다: 일본어 이름은 늘, 읽기는 일본어판에서만
  Future<({Map<String, String> japanese, Map<String, String> readings})> _asideOn(NetService service, DateSpan? date) async {
    final reader = ref.read(packReaderProvider);
    final nodes = _nodesOf(service);
    final japaneseRead = reader.nodeNames(nodes, date: date?.lo, languages: const ['ja']);
    final readingsRead = reader.languages.first == 'ja' ? reader.nodeReadings(nodes, date: date?.lo) : Future.value(const <String, String>{});
    final (japanese, readings) = await (japaneseRead, readingsRead).wait;
    return (japanese: japanese, readings: readings);
  }

  /// 날짜를 바꾼 뒤 도는 이름 읽기. 저장은 이것이 끝나기를 기다린다.
  Future<void>? _renaming;

  /// 날짜를 바꾼 뒤의 이름 읽기가 끝났다. 읽기가 없었으면 바로 끝난다.
  Future<void> get renamed => _renaming ?? Future.value();

  /// 날짜를 바꾼 뒤 그날의 역 이름으로 바꾼다.
  Future<void> _rename() async {
    final service = state.service!, input = state.dateInput;
    final (names, aside) = await (_namesOn(service, _date), _asideOn(service, _date)).wait;
    if (!ref.mounted || state.service != service || state.dateInput != input) return;
    final s = state;
    state = ServiceSessionState(
      service: s.service,
      title: s.title,
      dateInput: s.dateInput,
      edition: s.edition,
      all: s.all,
      stops: s.stops,
      open: s.open,
      names: names,
      japanese: aside.japanese,
      readings: aside.readings,
      lines: s.lines,
      gapEdges: s.gapEdges,
      reachable: s.reachable,
      from: s.from,
      to: s.to,
      up: s.up,
      ways: s.ways,
      laps: s.laps,
      path: s.path,
      legs: s.legs,
      summary: s.summary,
      meters: s.meters,
      hops: s.hops,
    );
    // 고른 구간의 이름표는 고르는 순간의 이름으로 구워진다. 날짜를 바꾸며 다시 고른 구간은 바꾸기 전 날짜의 이름을 달고 있으므로
    // 그날 이름이 온 지금 다시 굽는다. 날짜를 먼저 바꾸고 고른 것과 같은 이름이 저장된다 (9회차 4차 점검 R4B-04)
    final from = state.from, to = state.to;
    if (from != null && to != null) _pick(from, to, state.up, state.laps);
  }

  /// 탑승일의 판으로 행을 다시 만들고 그날 고를 수 있는 역을 정한다. 판이 같으면 행은 그대로다.
  void _applyDate() {
    final current = state;
    final service = current.service!;
    final edition = _splitter.layout(service, _date);
    final same = edition == current.edition && current.all.isNotEmpty;
    // 행은 날짜와 상관없이 그 판의 역 전부다. 그날 없는 역은 흐리게 그린다
    final all = same ? current.all : _splitter.stops(service, null, edition: edition);
    state = ServiceSessionState(
      service: service,
      title: current.title,
      dateInput: current.dateInput,
      edition: edition,
      all: all,
      stops: same ? current.stops : [for (final stop in all) if (stop.halts) stop],
      open: _splitter.openOn(service, _date),
      names: current.names,
      japanese: current.japanese,
      readings: current.readings,
      lines: ref.read(nameBookOnProvider(_date?.lo)).lines,
    );
    state = _with(state, gapEdges: _gapEdges());
  }

  /// 화면 행 사이마다 지나는 구간. 고를 때와 같이 서지 않는 역까지 넣은 목록으로 나눠 펼친다.
  /// 그날 펼쳐지지 않는 칸(그날 없는 구간)은 날짜 없이 한 번 더 펼친다. 구간 키는 날짜와 상관없다
  List<Set<int>> _gapEdges() {
    final stops = state.stops;
    final interpreter = RideInterpreter(_network);
    Set<int> edgesOf(List<RideLeg>? legs, String? dateInput) {
      if (legs == null || legs.isEmpty) return const {};
      final derived = interpreter.ride(Ride.draft(legs: legs, dateInput: dateInput));
      // 한 구간이라도 풀지 못했으면 그 칸 사이는 모자란 답이다
      if (derived.legs.any((leg) => !leg.resolved)) return const {};
      return {for (final hit in derived.edges) hit.edge};
    }

    return [
      for (var g = 0; g + 1 < stops.length; g++)
        () {
          final legs = _legs(stops[g], stops[g + 1], true);
          final dated = edgesOf(legs, state.dateInput);
          return dated.isNotEmpty || state.dateInput == null ? dated : edgesOf(legs, null);
        }(),
    ];
  }

  /// 출발역 [from]에서 갈 수 있는 역. 역 선택기의 tap과 같은 판정이다: 나눈 구간을 그 계통으로 펼쳐 한 방향 운행·정차로 막히면 갈 수 없다.
  /// 고리는 어느 한 방향으로 닿으면 갈 수 있다. 적힌 차례로만 다니는 판은 그 차례로만 간다. 한 방향 판도, 지나는 계통의 한 방향 칸·정차도 없으면 펼쳐 보지
  /// 않고 null(모두 갈 수 있다)이다
  Set<int>? _reachableFrom(ServiceStop from) {
    final network = _network;
    final routes = {for (final stop in state.all) if (stop.route.isNotEmpty) stop.route};
    final forward = state.edition?.isForward ?? false;
    if (!forward && !routes.any(network.isDirectional)) return null;
    final resolver = RouteResolver(network);
    final date = _date;
    bool blocked(List<RideLeg>? legs) {
      if (legs == null) return forward;
      for (final leg in legs) {
        final reason = resolver
            .record(leg.routeId.value, leg.fromNode.value, leg.toNode.value, date: date, direction: leg.direction)
            .reason;
        if (reason?.wrongWay ?? false) return true;
      }
      return false;
    }

    final both = _bothWays;
    return {
      for (final stop in state.stops)
        if (stop.index != from.index && state.open.contains(stop.node))
          if (!blocked(_legs(from, stop, true)) || (both && !blocked(_legs(from, stop, false)))) stop.index,
    };
  }

  /// 고리에서 출발역 [from]부터 다른 역까지의 역 수. 도착역을 누르면 처음에 도는 쪽([_pick]과 같은 쪽)으로 센다. 고리가 아니면 비어 있다.
  Map<int, int> _hopsFrom(ServiceStop from) {
    if (!_loops) return const {};
    final both = _bothWays;
    final out = <int, int>{};
    for (final stop in state.stops) {
      if (stop.index == from.index || !state.open.contains(stop.node)) continue;
      final up = !both || _shorterUp(_km(_legs(from, stop, true)), _km(_legs(from, stop, false)));
      final path = _splitter.path(state.service!, state.all, from, stop, date: _date, up: up);
      out[stop.index] = path.skip(1).where((s) => s.halts && state.open.contains(s.node)).length;
    }
    return out;
  }

  /// 저장하면 남을 거리(0.1 km). 길이 하나로 정해지지 않으면 null이다.
  int? _km(List<RideLeg>? legs) => switch (_derive(legs)) {
        RideDerived(status: ResolveStatus.ok, :final km10) => km10,
        _ => null,
      };

  /// 방향을 고르지 않았을 때 역 순서대로 도는가. 짧은 쪽이고, 한쪽으로만 갈 수 있으면 그쪽이다.
  static bool _shorterUp(int? up, int? down) => down == null || (up != null && up <= down);

  /// 판이 바뀌었으면 고른 역을 새 행의 같은 역으로 옮긴다. 새 판에 없으면 null이다.
  ServiceStop? _carry(ServiceStop stop, List<ServiceStop> before) {
    // 판이 같으면 행도 같다. 고리의 처음과 끝처럼 같은 역이 두 번 나와도 고른 자리를 그대로 둔다
    if (identical(before, state.stops)) return stop;
    // 같은 역이 두 번 나오면 몇 번째로 나온 자리인지까지 맞춘다. 새 판에 그만큼 나오지 않으면 마지막 자리다
    final nth = before.where((other) => other.node == stop.node && other.index < stop.index).length;
    final same = [for (final candidate in state.stops) if (candidate.node == stop.node) candidate];
    return same.elementAtOrNull(nth) ?? same.lastOrNull;
  }

  /// 탑승일을 바꾸면 고를 수 있는 역을 다시 정한다.
  ///
  /// 고른 구간을 그날 탈 수 없으면 날짜 변경을 받지 않는다. 고른 역과 원래 날짜는 그대로다
  /// (DESIGN §8.0.1 탑승일, §2.8 J). 받지 않았으면 참이고 화면이 경고한다.
  bool setDate(String? raw) {
    final current = state;
    state = ServiceSessionState(
      service: current.service,
      title: current.title,
      dateInput: raw,
      edition: current.edition,
      all: current.all,
      stops: current.stops,
      names: current.names,
      japanese: current.japanese,
      readings: current.readings,
      lines: current.lines,
    );
    _applyDate();
    if (current.from == null) {
      unawaited(_renaming = _rename());
      return false;
    }
    // 판이 바뀌면 행이 새로 만들어지므로 고른 역을 새 행의 같은 역으로 옮긴다
    final from = _carry(current.from!, current.stops);
    final to = current.to == null ? null : _carry(current.to!, current.stops);
    if (from == null ||
        (current.to != null && to == null) ||
        [from, ?to].any((stop) => !state.open.contains(stop.node))) {
      state = current;
      return true;
    }
    if (to != null) _pick(from, to, current.up, current.laps);
    // 고리가 이어지기 전 판의 한 바퀴처럼 그날 구간이 아예 나오지 않는 것도 탈 수 없는 것이다
    if ((to != null && state.legs == null) || _unridable()) {
      state = current;
      return true;
    }
    if (to == null) state = _with(state, from: from, reachable: _reachableFrom(from), hops: _hopsFrom(from));
    // 받지 않은 날짜의 이름은 읽지 않는다
    unawaited(_renaming = _rename());
    return false;
  }

  /// 저장할 구간의 두 끝이 고른 두 역인가 ([ServiceSplitter.endsRidden]). 아닌 끝은 서지 않고 지나간 역이라 타고 내린 역으로 적지 않는다.
  ({bool from, bool to}) get _ends => switch ((state.from, state.to)) {
        (final from?, final to?) => _splitter.endsRidden(state.service!, state.all, from, to, date: _date, up: state.up ?? true),
        _ => (from: true, to: true),
      };

  /// 고른 구간을 탑승일에 탈 수 없는가. 기준일 이전은 기록 범위 밖이라 아니다.
  bool _unridable() {
    final legs = state.legs;
    if (legs == null) return false;
    return RideInterpreter(_network).unridable(Ride.draft(legs: legs, dateInput: state.dateInput));
  }

  ServiceSessionState _with(
    ServiceSessionState base, {
    ServiceStop? from,
    ServiceStop? to,
    bool? up,
    ({int up, int down})? ways,
    int? laps,
    List<ServiceStop>? path,
    List<RideLeg>? legs,
    List<ServiceLegSummary>? summary,
    int? meters,
    List<Set<int>>? gapEdges,
    Set<int>? reachable,
    Map<int, int> hops = const {},
  }) =>
      ServiceSessionState(
        service: base.service,
        title: base.title,
        dateInput: base.dateInput,
        edition: base.edition,
        all: base.all,
        stops: base.stops,
        open: base.open,
        names: base.names,
        japanese: base.japanese,
        readings: base.readings,
        lines: base.lines,
        gapEdges: gapEdges ?? base.gapEdges,
        reachable: reachable,
        from: from,
        to: to,
        up: up,
        ways: ways,
        laps: laps ?? 1,
        path: path ?? const [],
        legs: legs,
        summary: summary ?? const [],
        meters: meters,
        hops: hops,
      );

  /// 고리에서 같은 역을 다시 누르면 해제와 한 바퀴 중에 고른다 (DESIGN §8). 그 역에서 한 바퀴를 돌 수 없으면 묻지 않고 해제한다.
  bool asksLap(ServiceStop stop) =>
      state.service != null &&
      _loops &&
      state.from?.index == stop.index &&
      state.to == null &&
      _splitter.turns(state.service!, state.all, _date).any((up) => _derive(_legs(stop, stop, up)) != null);

  void pickLap() {
    final from = state.from;
    if (from != null) _pick(from, from, null, 1);
  }

  /// 첫 탭은 출발역, 둘째 탭은 도착역이다. 범위가 있을 때 다시 누르면 처음부터다.
  void tap(ServiceStop stop) {
    if (!state.open.contains(stop.node)) return;
    final from = state.from;
    if (from == null || state.to != null) {
      state = _with(state, from: stop, reachable: _reachableFrom(stop), hops: _hopsFrom(stop));
    } else if (from.index == stop.index) {
      state = _with(state);
    } else {
      _pick(from, stop, null, 1);
    }
  }

  void setUp(bool up) {
    final from = state.from;
    final to = state.to;
    if (from != null && to != null) _pick(from, to, up, state.laps);
  }

  void setLaps(int laps) {
    final from = state.from;
    final to = state.to;
    if (from != null && to != null) _pick(from, to, state.up, clampLaps(laps));
  }

  /// 탄 역이나 내린 역의 km가 추정값이다. 승차 km는 숫자 뒤에 `?`를 붙인다 (DESIGN §4.5).
  bool get kmEstimated {
    final legs = state.legs;
    return legs != null && legsKmEstimated(_network, legs, date: _date);
  }

  void clear() => state = _with(state);

  /// 구간 분해는 서지 않는 역까지 넣은 전체 목록으로 한다. 서지 않는 역에서 노선이 바뀌어도 맞게 나뉘고 km도 공식 경로 전체다.
  List<RideLeg>? _legs(ServiceStop from, ServiceStop to, bool up) => _splitter.legs(
        state.service!,
        state.all,
        from,
        to,
        date: _date,
        up: up,
        lineName: (id) => nameIn(state.lines, id),
        nodeName: state.nameOf,
      );

  RideDerived? _derive(List<RideLeg>? legs) {
    if (legs == null) return null;
    final derived = RideInterpreter(_network).ride(Ride.draft(legs: legs, dateInput: state.dateInput));
    // 경로가 둘 이상이면 역 선택기처럼 저장하고 수정 화면에서 답한다 (DESIGN §2.8 상태표 needs_input)
    return derived.status == ResolveStatus.ok || derived.awaitsAnswer ? derived : null;
  }

  void _pick(ServiceStop from, ServiceStop to, bool? chosen, int laps) {
    final closed = _loops;
    final upLegs = _legs(from, to, true);
    final both = _bothWays;
    final downLegs = both ? _legs(from, to, false) : null;
    final upKm = _km(upLegs);
    final downKm = _km(downLegs);
    final lap = ServiceSplitter.samePlace(state.all, from, to);
    final ways = upKm != null && downKm != null && !lap
        ? (up: upKm * 100, down: downKm * 100)
        : null;
    // 한 방향으로만 도는 계통은 고를 방향이 없다. 두 방향이던 날에서 날짜를 바꿔 왔으면 고른 방향이 남아 있다
    final up = !both || (chosen ?? _shorterUp(upKm, downKm));
    final once = up ? upLegs : downLegs;
    final repeat = closed && lap ? laps : 1;
    final legs = once == null
        ? null
        : [
            for (var lap = 0; lap < repeat; lap++)
              for (final leg in once)
                RideLeg(
                  seq: lap * once.length + leg.seq,
                  lineId: leg.lineId,
                  routeId: leg.routeId,
                  fromNode: leg.fromNode,
                  toNode: leg.toNode,
                  direction: leg.direction,
                  lineLabel: leg.lineLabel,
                  fromLabel: leg.fromLabel,
                  toLabel: leg.toLabel,
                ),
          ];
    final derived = _derive(legs);
    state = _with(
      state,
      from: from,
      to: to,
      up: chosen == null && !closed ? null : up,
      ways: ways,
      laps: laps,
      // 갈 길이 없으면 아무 칸도 타지 않았다. 두 끝만 골라 둔다
      path: derived == null ? const [] : [
        for (final stop in _splitter.path(state.service!, state.all, from, to, date: _date, up: up))
          if (stop.halts) stop,
      ],
      legs: derived == null ? null : legs,
      summary: derived?.status == ResolveStatus.ok ? summarizeLegs(derived!) : const [],
      meters: derived?.status == ResolveStatus.ok ? (derived!.km10 ?? 0) * 100 : null,
    );
  }

  Future<ServiceOutcome?> save() async {
    // 날짜를 막 바꿨으면 그날 이름으로 이름표를 다시 구울 때까지 기다린다
    await renamed;
    if (!ref.mounted) return null;
    final legs = state.legs;
    if (legs == null) return null;
    final session = ref.read(sessionProvider);
    final now = ref.read(nowProvider)();
    // 상태에서 읽을 것은 DB를 다녀오기 전에 읽는다
    final service = state.service!, dateInput = state.dateInput, title = state.title, meters = state.meters ?? 0;
    final estimated = kmEstimated;
    final ends = _ends, fromName = state.nameOf(state.from!.node), toName = state.nameOf(state.to!.node);
    final ride = _splitter.ride(
      service,
      legs,
      id: RideId(newUuid(now)),
      dateInput: dateInput,
      datasetVersion: session.pack.edition,
      deviceId: await ref.read(deviceIdProvider.future),
      now: now,
      fromAlighted: ends.from,
      toAlighted: ends.to,
    );
    if (ride == null) return null;
    final interpreter = RideInterpreter(_network);
    // 그날 탈 수 없으면 날짜 모름으로 내리지 않고 경고한다 (DESIGN §2.8 J)
    if (interpreter.unridable(ride)) return const ServiceUnridable();
    final expansions = interpreter.expansions(ride);
    // 기준일보다 이른 날짜는 설명 없이 날짜 모름이다 (DESIGN §4.6)
    final demoted = expansions.any((expansion) => expansion.demoted);
    // 저장 뒤에는 탄 구간이 이미 들어가 있으니 오르는 값은 먼저 계산한다
    final preview = previewRide(
      _network,
      lineIds: {for (final leg in ride.legs) leg.lineId.value}.toList(),
      expansions: expansions,
      hits: ref.read(unitHitsProvider).value ?? const {},
      today: ref.read(todayProvider),
      carryover: ref.read(carryoverProvider),
    );
    final change = await session.records.apply(Change(before: const [], after: [ride]));
    // 예정 기록은 완주율이 오르지 않는다 (DESIGN §5.5)
    final daysLeft = plannedDaysLeft(dateInput, ref.read(todayProvider));
    return ServiceSaved(
      change,
      ticket: RideTicketData(
        lineName: title,
        fromName: ends.from ? ride.legs.first.shownFrom : fromName,
        toName: ends.to ? ride.legs.last.shownTo : toName,
        dateInput: demoted ? null : dateInput,
        meters: meters,
        kmEstimated: estimated,
        before: daysLeft == null ? preview.before : null,
        after: daysLeft == null ? preview.after : null,
        newMeters: preview.newMeters,
        allTime: daysLeft == null && preview.allTime,
        daysLeft: daysLeft,
      ),
    );
  }
}
