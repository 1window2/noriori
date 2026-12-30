import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import '../../../app/log.dart';
import '../../../app/session_providers.dart';
import '../../../app/shown_name.dart';
import 'edit_route_rules.dart';
import 'journey_worker.dart';
import 'record_list_controller.dart' show DraftStopsKey, draftLegsOf, journeyMembersProvider, nodeNamesOnProvider;

export 'journey_worker.dart' show ChoicesAnswer, JourneyQuery, LinksOf;

/// 고른 두 역의 기본 후보(경유 없음). 날짜가 바뀌면 다시 찾는다. 길이 없으면 까닭([JourneyMiss])이다.
/// 작업 isolate의 목록 1번과 같은 판정이라(新幹線 줄기를 1번으로 올리는 것까지) 화면을 연 첫 경로·목록 1번·저장되는 경로가 같다.
/// 경유가 있으면 기본 후보도 작업 isolate([journeyChoicesProvider])에서 온다.
final journeyProvider = Provider.autoDispose
    .family<JourneyDefault, ({String from, String to, String? date})>((ref, pick) => planJourneyDefault(
          ref.watch(networkProvider),
          pick.from,
          pick.to,
          date: pick.date == null ? null : DateSpan.parse(pick.date!),
          today: ref.watch(todayProvider),
        ));

/// 경로 구간마다의 그날 이름표(노선·두 끝 역). 요약 줄·경계 줄·여정 제목·저장 이름표가 같은 값을 쓴다 (DESIGN §6.1).
/// 이름을 고르는 날은 저장 뒤 기록 목록과 같은 날([journeyNameDays])이라 요약 이름이 저장 뒤 목록 이름과 같다.
final legLabelsProvider =
    FutureProvider.autoDispose.family<List<({String line, String from, String to})>, Journey>((ref, journey) {
  final network = ref.watch(networkProvider);
  final resolver = RouteResolver(network);
  final day = journey.dated ? journey.day : null;
  final days = journeyNameDays(network, journey, createdAt: ref.read(nowProvider)());
  final asks = [
    for (final (i, leg) in journey.legs.indexed)
      () {
        final line = legLineOf(
            network, resolver.recordLeg(leg, date: day), leg.routeId, day);
        return LegAsk(id: line.id, shown: line.shown, routeId: leg.routeId, from: leg.from, to: leg.to, day: days[i]);
      }(),
  ];
  return ref.watch(packReaderProvider).legLabels(asks).then((labels) => _shownLabels(asks, labels));
});

/// 경로 구간마다 지나는 역의 이름. 두 끝 역의 이름표([legLabelsProvider])와 같은 날의 이름이라 옛 기록은 그날 이름으로 보인다.
final legNodeNamesProvider = FutureProvider.autoDispose.family<List<Map<String, String>>, Journey>((ref, journey) {
  final network = ref.watch(networkProvider);
  final names = ref.watch(nodeNamesOnProvider);
  final days = journeyNameDays(network, journey, createdAt: ref.read(nowProvider)());
  return Future.wait([
    for (final (i, day) in days.indexed) names(legNodes(network, journey, i), date: day),
  ]);
});

/// 이름이 없는 자리를 채운 이름표.
List<({String line, String from, String to})> _shownLabels(List<LegAsk> asks, List<({String? line, String? from, String? to})> labels) => [
      for (final (i, ask) in asks.indexed)
        (line: nameOr(labels[i].line, ask.shown), from: nameOr(labels[i].from, ask.from), to: nameOr(labels[i].to, ask.to)),
    ];

/// 경계 앞뒤 두 계통의 선로 연결(route_link). 날짜 모름 경로([Journey.day]가 null)는 승계 표 연결까지 읽는다 (DESIGN §6.1).
final boundaryLinksProvider = FutureProvider.autoDispose
    .family<(List<SelectorLink>, List<SelectorLink>), ({String a, String b, bool carry})>((ref, key) async {
  final reader = ref.watch(packReaderProvider);
  final (a, b) = await (reader.routeLinks(key.a, carryover: key.carry), reader.routeLinks(key.b, carryover: key.carry)).wait;
  return (a, b);
});

/// 경로의 경계마다의 판정. 연결을 읽는 동안·읽지 못한 경계는 null이 아니라 각각 [BoundaryState.loading]·U다.
typedef BoundaryState = ({BoundaryCall? call, bool loading});

/// 경계 [index](앞 구간 index, 뒤 구간 index + 1)의 판정. 연결 없이 정할 수 있으면(P·S) 연결을 읽지 않는다.
/// 읽기에 실패하면 판정할 근거가 없는 U로 둔다 (DESIGN §6.1).
final boundaryCallProvider = Provider.autoDispose.family<BoundaryState, ({Journey journey, int index})>((ref, key) {
  final network = ref.watch(networkProvider);
  final a = key.journey.legs[key.index];
  final b = key.journey.legs[key.index + 1];
  final day = key.journey.day;
  final dated = key.journey.dated;
  final seam = key.journey.seamAt(key.index);
  final via = key.journey.viaAt(key.index);
  final early = judgeBoundaryEarly(network, a, b, day: day, dated: dated, seam: seam, via: via);
  if (early != null) return (call: early, loading: false);
  final links = ref.watch(boundaryLinksProvider((a: a.routeId, b: b.routeId, carry: day == null)));
  return switch (links) {
    AsyncData(value: (final linksA, final linksB)) =>
      (call: judgeBoundary(network, a, b, linksA: linksA, linksB: linksB, day: day, dated: dated, seam: seam, via: via),
        loading: false
      ),
    AsyncError() => (call: BoundaryCall(BoundaryKind.unknown, seam: seam), loading: false),
    _ => (call: null, loading: true),
  };
});

/// 작업 isolate를 띄우는 함수. 시험이 띄운 isolate를 지켜본다.
final journeyWorkerStartProvider = Provider<Future<JourneyWorker> Function(PackDatabases)>((ref) => JourneyWorker.start);

/// 작업 isolate. 한 번에 기록 화면이 보는 동안만 살아 있고, 화면을 닫으면 끈다. 데이터판이 바뀌면(세션이 바뀜) 다시 띄운다.
/// 띄우지 못하면(시험처럼 팩 파일이 없을 때) null이고, 후보는 UI isolate에서 같은 함수로 찾는다.
final journeyWorkerProvider = FutureProvider.autoDispose<JourneyWorker?>((ref) async {
  JourneyWorker? worker;
  ref.onDispose(() => worker?.close());
  try {
    worker = await ref.watch(journeyWorkerStartProvider)(ref.watch(sessionProvider).pack.databases);
  } on Object catch (error) {
    logFailure('경로 후보 작업 isolate를 띄우지 못함', error);
    return null;
  }
  if (ref.mounted) return worker;
  // 띄우는 동안 화면을 떠났다. 위의 onDispose는 이미 돌아 닫을 것이 없었다
  worker.close();
  return null;
});

/// 계통의 선로 연결을 읽는 함수. 작업 isolate를 못 띄웠을 때 UI isolate에서 후보의 경계를 판정한다.
final journeyLinksProvider = Provider<LinksOf>((ref) {
  final reader = ref.watch(packReaderProvider);
  return (route, carry) => reader.routeLinks(route, carryover: carry);
});

/// 질의의 후보와 후보마다의 경계 판정 (DESIGN §6.1). 새 질의가 오면 앞 질의는 낡아 null로 끝난다.
final journeyChoicesProvider = FutureProvider.autoDispose.family<ChoicesAnswer?, JourneyQuery>((ref, query) async {
  final today = ref.watch(todayProvider);
  final worker = await ref.watch(journeyWorkerProvider.future);
  if (worker != null) return worker.ask(query, today: today);
  return computeChoices(ref.watch(networkProvider), ref.watch(journeyLinksProvider), query, today: today);
});

final journeyCommandsProvider = Provider<JourneyCommands>(JourneyCommands.new);

/// 노선마다 한 건씩 저장하고 여정 하나와 한 번에 기록 묶음 하나로 묶는다 (DESIGN §6.1).
class JourneyCommands {
  const JourneyCommands(this._ref);

  final Ref _ref;

  /// 그날 탈 수 없는 노선이 하나라도 있으면 저장하지 않는다([JourneySaveUnridable], DESIGN §2.8 J).
  ///
  /// [alight]는 경계마다의 「내려서 환승」이고 길이는 구간 수 − 1이다. 이어진 같은 노선 구간은 한 기록의 여러 구간으로 합치고
  /// 그 사이 켜진 경계는 환승한 역(`transfer_nodes`)이 된다. 노선이 바뀌는 경계는 앞 기록의 도착·뒤 기록의 출발 승하차 짝이다
  /// (DESIGN §6.1).
  ///
  /// [services]는 구간마다 사용자가 고른 표시용 운행 계통이다(고르지 않았으면 null, 「정하지 않음」 = 법적 노선 그대로).
  /// 기록 구간의 `shownServiceId`로 옮긴다 (DESIGN §6.1). [trains]는 구간마다 고른 애칭 열차이고, 한 열차로 이어 탄 구간은 한 기록이 된다
  /// (DESIGN §2.13).
  ///
  /// 그 열차가 서지 않는 역에서 내렸거나 그날 다니지 않는 등 열차를 지킬 수 없는 기록([NamedTrains.keeps])은 열차를 떼고 노선마다 저장한다.
  /// 떼었는지는 돌려준 변경의 기록에 남아 있다.
  ///
  /// [back]을 주면 「왕복」이다(DESIGN §6.1): 돌아오는 길을 제 여정과 제 묶음으로 만들어 가는 길과 한 변경으로 쓴다. 손으로 두 번
  /// 적은 것과 같고, 되돌리기 한 번에 둘 다 없어진다. 가는 길과 똑같이 펼쳐지지 않으면 아무것도 쓰지 않고
  /// [JourneySaveNoWayBack]이다.
  Future<JourneySaveOutcome> save(
    Journey journey, {
    required String title,
    required String? date,
    required List<bool> alight,
    List<String?> services = const [],
    List<String?> trains = const [],
    WayBack? back,
  }) async {
    final session = _ref.read(sessionProvider);
    final network = _ref.read(networkProvider);
    final now = _ref.read(nowProvider)();
    final kept = keptTrains(network, journey, alight, services: services, trains: trains, date: date);
    if (!identical(kept, trains) && back != null) {
      back = planWayBack(network, journey, date: date, alight: alight, services: services, trains: kept);
      if (!back.exact) return const JourneySaveNoWayBack();
    }
    // 가는 길의 만든 시각을 당긴다. 돌아오는 길을 앞날로 밀면 자정 앞에서 등록일이 내일이 된다
    final out = await _make(journey, title: title, date: date, alight: alight, services: services, trains: kept, at: back == null ? now : now - wayBackGapMs);
    final home = back == null ? null : await _make(back.journey, date: date, alight: back.alight, services: back.services, trains: back.trains, at: now);
    final rides = [...out.rides, ...?home?.rides];
    final interpreter = RideInterpreter(network);
    if (rides.any(interpreter.unridable)) return const JourneySaveUnridable();
    if (home != null && wayBackMismatch(network, out.rides, home.rides) != null) return const JourneySaveNoWayBack();
    return JourneySaved(
        await session.records.apply(Change(before: const [], after: [out.trip, ...out.rides, if (home != null) ...[home.trip, ...home.rides]])));
  }

  /// 경로 하나의 여정과 노선마다의 기록. [title]이 없으면 첫 구간 출발·끝 구간 도착의 이름이다.
  Future<({Trip trip, List<Ride> rides})> _make(
    Journey journey, {
    String? title,
    required String? date,
    required List<bool> alight,
    required List<String?> services,
    required List<String?> trains,
    required int at,
  }) async {
    final edition = _ref.read(sessionProvider).pack.edition;
    final labels = await _ref.read(legLabelsProvider(journey).future);
    final device = await _ref.read(deviceIdProvider.future);
    final hops = serviceHopsOf(_ref.read(networkProvider), journey);
    String id() => newUuid(at);

    final trip = Trip(
      tripId: TripId(id()),
      title: title ?? '${labels.first.from} → ${labels.last.to}',
      createdAt: at,
      updatedAt: at,
      deviceId: device,
    );
    final made = [
      for (final part in journeyParts(journey.legs, alight,
          viaSplits: journey.viaSplits, services: services.any((s) => s != null) ? services : const [], trains: trains, hops: hops))
        Ride(
          rideId: RideId(id()),
          datasetVersion: edition,
          createdAt: at,
          updatedAt: at,
          deviceId: device,
          dateInput: date,
          tripId: trip.tripId,
          fromAlighted: part.fromAlighted,
          toAlighted: part.toAlighted,
          transferNodes: [for (final node in part.transferNodes) NodeId(node)],
          legs: [for (final (seq, leg) in part.legs.indexed) _rideLegOf(labels, seq, leg, part.serviceAt(seq), part.spans[seq])],
          namedTrainId: part.namedTrainId == null ? null : NamedTrainId(part.namedTrainId!),
        ),
    ];
    // 한 번에 기록 묶음은 첫 기록의 ID, 차례는 합친 뒤 기록의 차례다(출발 노선부터, DESIGN §6.1)
    return (trip: trip, rides: [for (final (i, ride) in made.indexed) ride.inJourney(made.first.rideId, i)]);
  }

  Future<void> undo(Change change) =>
      _ref.read(sessionProvider).records.apply(change.undo(now: _ref.read(nowProvider)()));

  /// 이어 탄 기록 전체 수정을 저장한다 (DESIGN §6.1).
  ///
  /// [stored]면 저장된 경로 그대로다(구조 보존): 하위 수·ID 그대로 값만 쓴다. 날짜는 [dateTouched]일 때만 모든 하위에 쓰고 그날
  /// 이름표로 다시 붙인다. 기록 사이 경계는 앞 기록 도착·뒤 기록 출발 승하차를 둘 다 그 값으로(짝 어긋남도 고쳐짐), 기록 안 경계는
  /// 환승한 역으로, 계통은 구간의 표시용 계통으로 쓴다. 옛 자료(같은 노선이 두 기록)도 합치지 않는다.
  ///
  /// 아니면 재구성이다: 새 경로를 노선마다 나눈 조각과 옛 하위를 [planJourneyEdit]로 짝지어, 짝은 ID·만든 시각·기기·여정·메모를 지키고
  /// 구간만 새 값, 짝 없는 옛 하위는 휴지통, 짝 없는 조각은 새 기록이다. 메모·답이 있는 옛 하위가 지워지거나 겹침이 절반이 안 되는
  /// 짝이 있거나 저장하면 애칭 열차가 떨어지면(그날 다니지 않음, 내린 역에 서지 않음) [confirmed] 전에는 저장하지 않고 확인 목록을 준다. 살아 있는 하위는 차례를 0부터 다시 매기고 묶음 ID는 그대로다.
  ///
  /// [trains]는 구간마다의 애칭 열차다. 주지 않으면 저장된 열차를 그대로 둔다. 경로가 그대로여도 열차가 하위의 나뉨을 바꾸면 재구성한다.
  /// [announced]는 화면이 저장 전에 떨어진다고 이미 알린 열차라 다시 묻지 않는다.
  ///
  /// 연 뒤에 하위가 바뀌었으면(5초 안의 되돌리기 등) 저장하지 않고 [JourneyEditStale]이다.
  /// 날짜·경로·승하차를 바꿨는데 탈 수 없는 하위가 생기면 저장하지 않는다. 둘 다 변경 하나라 되돌리기 한 번으로 돌아온다.
  Future<JourneyEditOutcome> saveEdit(
    JourneyEditSeed seed,
    Journey journey, {
    required bool stored,
    required String? date,
    required bool dateTouched,
    required List<bool> alight,
    List<String?> services = const [],
    List<String?>? trains,
    Set<String> announced = const {},
    bool confirmed = false,
  }) async {
    final session = _ref.read(sessionProvider);
    final network = _ref.read(networkProvider);
    final interpreter = RideInterpreter(network);
    final now = _ref.read(nowProvider)();
    final members = seed.members;
    // 연 뒤에 바뀐 하위를 연 때의 값으로 덮지 않는다. 확인 창을 거친 두 번째 부름도 다시 본다
    final live = {for (final ride in await session.records.ridesInJourney(RideId(seed.key))) ride.rideId: ride.updatedAt};
    if (live.length != members.length || members.any((ride) => live[ride.rideId] != ride.updatedAt)) return const JourneyEditStale();
    // 날짜 칸을 열어 같은 날을 다시 고른 것은 바꾼 것이 아니다
    if (dateTouched && members.every((ride) => ride.dateInput == date)) dateTouched = false;
    String? serviceAt(int i) => i < services.length ? services[i] : null;
    if (dateTouched && _walkClosed(network, journey, date)) return const JourneyEditUnridable();
    // 열차가 기록의 단위를 바꾸면(두 노선을 한 열차로 묶거나 묶음을 풂) 경로가 그대로여도 다시 나눈다
    if (stored && !_trainsKeepShape(members, trains, alight)) stored = false;
    if (stored) {
      final relabel = _ref.read(rideLegLabelsProvider);
      final ends = editedEnds(network, members, alight, date: dateTouched ? (input: date) : null);
      final before = <Ride>[];
      final after = <Ride>[];
      final released = <String>{};
      var k = 0;
      for (final (m, ride) in members.indexed) {
        final count = ride.legs.length;
        final base = k;
        k += count;
        // 한 기록이 같은 역을 두 번 지나면(고리, 되돌이) 그 역의 경계가 둘이다. 하나라도 내렸으면 환승한 역이다
        final legBounds = <String, List<int>>{};
        for (var j = 0; j + 1 < count; j++) {
          (legBounds[ride.legs[j].toNode.value] ??= []).add(base + j);
        }
        // 구간 경계에 있지 않은 환승한 역(구간 안에서 고른 역)은 그대로 두고, 구간 경계의 환승한 역만 경계 값으로 쓴다
        final transfers = [
          for (final node in ride.transferNodes)
            if (!legBounds.containsKey(node.value)) node,
          for (final MapEntry(key: node, value: bounds) in legBounds.entries)
            if (bounds.any((b) => b < alight.length && alight[b])) NodeId(node),
        ];
        final (from: fromAlighted, to: toAlighted) = ends[m];
        final dateInput = dateTouched ? date : ride.dateInput;
        var changed = ride.edited(
          dateInput: dateInput,
          times: ride.times,
          trainName: ride.trainName,
          carNo: ride.carNo,
          note: ride.note,
          fromAlighted: fromAlighted,
          toAlighted: toAlighted,
          transferNodes: transfers,
        );
        var legs = [for (final (j, leg) in changed.legs.indexed) leg.withShownService(serviceAt(base + j))];
        if (dateTouched && dateInput != ride.dateInput) {
          // 화면이 보인 그날 계통으로 적는다. 옛 계통으로 남기면 다시 열 때 환승한 역이 통과로 읽힌다
          legs = legsOnDate(network, legs, dateInput);
          final labels = await relabel(legs, dateInput);
          legs = [
            for (final (j, leg) in legs.indexed)
              leg.labeled(lineLabel: labels[j].line, fromLabel: labels[j].from, toLabel: labels[j].to),
          ];
        }
        changed = changed.piece(
          id: ride.rideId,
          legs: legs,
          transferNodes: changed.transferNodes,
          fromAlighted: fromAlighted,
          toAlighted: toAlighted,
          updatedAt: ride.updatedAt,
          deletedAt: ride.deletedAt,
        );
        if (trains != null && base < trains.length) changed = _onTrain(changed, trains[base]);
        final asked = changed.namedTrainId;
        changed = NamedTrains.of(network).settle(ride, changed, moved: false);
        if (asked != null && changed.namedTrainId == null && !announced.contains(asked.value)) released.add(asked.value);
        // 승하차만 바꿨으면 고치기 전에는 탈 수 있던 기록만 막는다: 이미 그날과 맞지 않던 기록도 나머지는 고칠 수 있다
        final alighted = changed.fromAlighted != ride.fromAlighted || changed.toAlighted != ride.toAlighted;
        if ((dateTouched || alighted && !interpreter.unridable(ride)) && interpreter.unridable(changed)) return const JourneyEditUnridable();
        if (_sameRide(ride, changed)) continue;
        before.add(ride);
        after.add(changed);
      }
      if (after.isEmpty) return const JourneyEditUnchanged();
      if (!confirmed && released.isNotEmpty) return JourneyEditConfirm(released: released.toList());
      return JourneyEditSaved(await session.records.apply(Change(before: before, after: after)));
    }

    // 재구성
    final labels = await _ref.read(legLabelsProvider(journey).future);
    final device = await _ref.read(deviceIdProvider.future);
    final parts = journeyParts(journey.legs, alight,
        viaSplits: journey.viaSplits,
        services: services.any((s) => s != null) ? services : const [],
        trains: trains ?? const [],
        hops: serviceHopsOf(network, journey));
    final groupOf = stationGroupOf(network);
    final day = network.rideDate(date == null ? null : DateSpan.parse(date));
    final resolver = RouteResolver(network);
    EditSide sideOf(List<JourneyLeg> legs) {
      final edges = <String, int>{};
      for (final leg in legs) {
        for (final edge in resolver.recordLeg(leg, date: day).edges) {
          edges[edge] = network.edges[edge]?.meters ?? 0;
        }
      }
      return EditSide(
        lines: [for (final leg in legs) leg.lineId],
        edges: edges,
        from: groupOf(legs.first.from),
        to: groupOf(legs.last.to),
      );
    }

    final oldSides = [
      for (final ride in members)
        // 날짜를 고치면 저장된 선형 답은 옛 날짜의 것이다
        sideOf([for (final leg in ride.legs) JourneyLeg.of(leg, answers: ride.dateInput == date)]),
    ];
    final newSides = [
      for (final part in parts)
        sideOf(part.legs),
    ];
    final plan = planJourneyEdit(oldSides, newSides);
    // 구간 안에서 고른 환승한 역은 화면에 스위치가 없다. 그 기록의 선로가 새 조각과 한쪽이 다른 쪽에 다 들면 그대로 옮긴다
    List<NodeId> keptTransfers(int j) {
      final part = parts[j];
      final edges = newSides[j].edges.keys.toSet();
      final inside = {
        for (final edge in edges)
          if (network.edges[edge] case final at?) ...[groupOf(at.from), groupOf(at.to)],
      }..removeAll([for (final leg in part.legs) ...[groupOf(leg.from), groupOf(leg.to)]]);
      return [
        for (final (m, ride) in members.indexed)
          if (oldSides[m].edges.keys.toSet() case final own when edges.containsAll(own) || own.containsAll(edges))
            for (final node in ride.transferNodes)
              if (inside.contains(groupOf(node.value)) && ride.legs.every((leg) => leg.toNode != node)) node,
      ];
    }

    bool keeps(Ride ride) =>
        ride.note != null ||
        ride.times != null ||
        ride.trainName != null ||
        ride.carNo != null ||
        ride.legs.any((leg) => leg.resolveAsOf != null || leg.resolveUnknown);
    final dropped = [for (final i in plan.dropped) members[i]];
    final moved = [for (final j in plan.moved) members[plan.matchOf[j]!]].where(keeps).toList();
    final lost = dropped.where(keeps).toList();
    final firstOld = members.first;
    final lastOld = members.last;
    final made = <Ride>[];
    final released = <String>{};
    TripId? lastTrip;
    for (final (j, part) in parts.indexed) {
      final matched = plan.matchOf[j];
      final old = matched == null ? null : members[matched];
      final dateInput = old != null && !dateTouched ? old.dateInput : date;
      final keepAnswers = old != null && dateInput == old.dateInput;
      final legs = [
        for (final (seq, leg) in part.legs.indexed)
          () {
            final made = _rideLegOf(labels, seq, leg, part.serviceAt(seq), part.spans[seq]);
            if (!keepAnswers) return made;
            // 경로 답은 같은 구간(계통·두 끝·방향)이 그대로이고 날짜도 그대로일 때만 지킨다
            for (final was in old.legs) {
              if (was.routeId == made.routeId && was.fromNode == made.fromNode && was.toNode == made.toNode && was.direction == made.direction) {
                return RideLeg(
                  seq: made.seq,
                  lineId: made.lineId,
                  routeId: made.routeId,
                  fromNode: made.fromNode,
                  toNode: made.toNode,
                  direction: made.direction,
                  resolveAsOf: was.resolveAsOf,
                  resolveUnknown: was.resolveUnknown,
                  lineLabel: made.lineLabel,
                  fromLabel: made.fromLabel,
                  toLabel: made.toLabel,
                  shownServiceId: made.shownServiceId,
                );
              }
            }
            return made;
          }(),
      ];
      // 맨 처음·맨 끝은 그 역이 그대로면 옛 승하차를 지킨다(이 화면에는 끝 스위치가 없다)
      final fromAlighted = j == 0 && legs.first.fromNode == firstOld.legs.first.fromNode ? firstOld.fromAlighted : part.fromAlighted;
      final toAlighted =
          j == parts.length - 1 && legs.last.toNode == lastOld.legs.last.toNode ? lastOld.toAlighted : part.toAlighted;
      final transfers = {...keptTransfers(j), for (final node in part.transferNodes) NodeId(node)}.toList();
      Ride ride;
      if (old != null) {
        ride = Ride(
          rideId: old.rideId,
          legs: legs,
          datasetVersion: session.pack.edition,
          createdAt: old.createdAt,
          updatedAt: old.updatedAt,
          deviceId: old.deviceId,
          tripId: old.tripId,
          dateInput: dateInput,
          times: old.times,
          trainName: old.trainName,
          carNo: old.carNo,
          note: old.note,
          transferNodes: transfers,
          fromAlighted: fromAlighted,
          toAlighted: toAlighted,
          importSource: old.importSource,
          // 구간이 그대로면 가져온 원문도 그 기록의 것이다. 길이 바뀌었으면 원문의 노선과 거리가 맞지 않아 버린다
          importRaw: _sameTrack(old.legs, legs) ? old.importRaw : null,
          journeyId: RideId(seed.key),
          journeySeq: j,
          namedTrainId: trains == null ? old.namedTrainId : (part.namedTrainId == null ? null : NamedTrainId(part.namedTrainId!)),
        );
        final asked = ride.namedTrainId;
        ride = NamedTrains.of(network).settle(old, ride);
        if (asked != null && ride.namedTrainId == null && !announced.contains(asked.value)) released.add(asked.value);
        lastTrip = old.tripId;
      } else {
        ride = Ride(
          rideId: RideId(newUuid(now)),
          legs: legs,
          datasetVersion: session.pack.edition,
          createdAt: now,
          updatedAt: now,
          deviceId: device,
          // 여정은 바로 앞 하위의 것(없으면 뒤, 없으면 없음)
          tripId: lastTrip ?? _nextTrip(plan.matchOf, members, j),
          dateInput: dateInput,
          transferNodes: transfers,
          fromAlighted: fromAlighted,
          toAlighted: toAlighted,
          journeyId: RideId(seed.key),
          journeySeq: j,
          namedTrainId: part.namedTrainId == null ? null : NamedTrainId(part.namedTrainId!),
        );
        // 새로 갈라진 조각도 같은 잣대로 본다: 그 열차가 서지 않는 역에서 내린 조각은 그 열차가 아니다
        if (ride.namedTrainId case final train?) {
          final why = NamedTrains.of(network).keeps(train.value, ride.legs,
              date: dateInput == null ? null : DateSpan.parse(dateInput), fromAlighted: fromAlighted, toAlighted: toAlighted);
          if (why != null && why != TrainRelease.unknownTrain) {
            ride = ride.withoutTrain();
            if (!announced.contains(train.value)) released.add(train.value);
          }
        }
      }
      made.add(ride);
    }
    if (!confirmed && (lost.isNotEmpty || moved.isNotEmpty || released.isNotEmpty)) {
      return JourneyEditConfirm(lost: lost, moved: moved, released: released.toList());
    }
    if (made.any(interpreter.unridable)) return const JourneyEditUnridable();
    return JourneyEditSaved(await session.records.apply(Change(
      before: [
        for (final (i, ride) in members.indexed)
          if (plan.matchOf.contains(i) || plan.dropped.contains(i)) ride,
      ],
      after: [
        ...made,
        for (final ride in dropped) ride.withDeletedAt(now),
      ],
    )));
  }
}

/// 구간마다의 열차 [trains]가 저장된 하위의 나뉨과 맞는가: 한 하위의 구간은 모두 같은 열차이고, 열차를 떼도 한 노선이며, 내리지 않은 이웃 하위가
/// 같은 열차가 아니고, 열차로 탄 하위의 안쪽 경계에서 새로 내리지 않았다.
bool _trainsKeepShape(List<Ride> members, List<String?>? trains, List<bool> alight) {
  if (trains == null) return true;
  var k = 0;
  ({String? train, bool changed})? last;
  for (final ride in members) {
    final own = trains.skip(k).take(ride.legs.length).toSet();
    if (own.length > 1) return false;
    final train = own.firstOrNull;
    // 바꾸지 않은 하위는 옛 자료의 나뉨 그대로 둔다
    final changed = train != ride.namedTrainId?.value;
    if (train != null) {
      final off = {for (final node in ride.transferNodes) node.value};
      for (var j = 0; j + 1 < ride.legs.length; j++) {
        // 이 열차로 저장할 때 이미 내린 역만 그대로 둔다. 새로 단 열차의 안쪽에서 내렸으면 두 기록이다
        if (k + j < alight.length && alight[k + j] && (changed || !off.contains(ride.legs[j].toNode.value))) return false;
      }
    }
    if (changed && train == null && {for (final leg in ride.legs) leg.lineId}.length > 1) return false;
    if (train != null && last?.train == train && (changed || last!.changed) && k - 1 < alight.length && !alight[k - 1]) return false;
    last = (train: train, changed: changed);
    k += ride.legs.length;
  }
  return true;
}

/// 열차를 [train]으로 바꾼 기록. null이면 뗀다.
Ride _onTrain(Ride ride, String? train) => ride.namedTrainId?.value == train
    ? ride
    : ride.edited(
        dateInput: ride.dateInput,
        times: ride.times,
        trainName: ride.trainName,
        carNo: ride.carNo,
        note: ride.note,
        fromAlighted: ride.fromAlighted,
        toAlighted: ride.toAlighted,
        namedTrain: train == null ? null : NamedTrainId(train),
        clearNamedTrain: train == null,
      );

/// 저장된 경로를 그대로 저장할 때 하위마다의 두 끝 승하차. 기록 사이 경계는 화면의 값([alight], 구간 경계 차례)을 앞 기록 도착과 뒤 기록
/// 출발에 똑같이 쓴다. 운행 계통이 두 역에 걸쳐 넘어간 경계는 열차가 서는 쪽 끝에만 쓴다([ServiceHop]). 사용자가 비운 자리의 두 끝은 갈아탄 경계가 아니라 화면의 값(걸어서 환승)을 받지 않고 저장된 승하차 그대로 둔다.
/// 서는 쪽은 저장할 날짜의 판으로 가린다: [date]는 새로 적을 탑승일(날짜 모름이면 `input`이 null)이고, 날짜를 고치지 않았으면 null이라 저장된 날짜다.
List<({bool from, bool to})> editedEnds(Network network, List<Ride> members, List<bool> alight, {({String? input})? date}) {
  final groupOf = stationGroupOf(network);
  final walks = stationWalkOf(network);
  final hops = serviceHopsBetween(network);
  final out = [for (final ride in members) (from: ride.fromAlighted, to: ride.toAlighted)];
  var k = -1;
  for (var m = 0; m + 1 < members.length; m++) {
    k += members[m].legs.length;
    if (k >= alight.length || emptiedBetween(members[m], members[m + 1], groupOf, walks: walks, hops: hops)) continue;
    final hop = members[m].legs.isEmpty || members[m + 1].legs.isEmpty ? null : _hopAt(network, members[m], members[m + 1], date == null ? members[m].dateInput : date.input);
    out[m] = (from: out[m].from, to: alight[k] && (hop?.haltsBefore ?? true));
    out[m + 1] = (from: alight[k] && (hop?.haltsAfter ?? true), to: out[m + 1].to);
  }
  return out;
}

/// 이웃한 두 기록 사이에서 [date](기록에 적을 날짜)에 운행 계통이 두 역에 걸쳐 넘어간 자리.
ServiceHop? _hopAt(Network network, Ride a, Ride b, String? date) {
  JourneyLeg on(RideLeg leg) {
    final own = JourneyLeg.of(leg);
    return JourneyLeg(
      lineId: network.resolveId(own.lineId).id,
      routeId: network.resolveId(own.routeId).id,
      from: network.resolveId(own.from).id,
      to: network.resolveId(own.to).id,
      meters: own.meters,
      direction: own.direction,
    );
  }

  return serviceHopAt(network, on(a.legs.last), on(b.legs.first), date == null ? null : network.rideDate(DateSpan.parse(date)));
}

/// 탑승일을 [date]로 바꾼 기록(날짜가 바뀌면 경로 답은 지워진다). [network]를 주면 구간도 그날 계통이 된다([legsOnDate]).
/// 그날 탈 수 있는지 볼 때 쓴다.
///
/// [ends]는 저장할 승하차([editedEnds])이고, 없으면 저장된 값이다.
Ride rideOnDate(Ride ride, String? date, {Network? network, ({bool from, bool to})? ends}) {
  Ride on(Ride from, {List<RideLeg>? legs}) => from.edited(
        dateInput: date,
        times: ride.times,
        trainName: ride.trainName,
        carNo: ride.carNo,
        note: ride.note,
        fromAlighted: ends?.from ?? ride.fromAlighted,
        toAlighted: ends?.to ?? ride.toAlighted,
        legs: legs,
      );
  final moved = on(ride);
  return network == null ? moved : on(moved, legs: legsOnDate(network, moved.legs, date));
}

/// 짝 없는 새 조각의 여정: 뒤쪽 첫 짝의 여정.
TripId? _nextTrip(List<int?> matchOf, List<Ride> members, int from) {
  for (var j = from + 1; j < matchOf.length; j++) {
    final o = matchOf[j];
    if (o != null) return members[o].tripId;
  }
  return null;
}

/// 저장할 값이 같은 기록인가(시각·판 빼고). 구조 보존 저장이 바뀌지 않은 하위를 건너뛴다.
bool _sameRide(Ride a, Ride b) {
  if (a.dateInput != b.dateInput ||
      a.fromAlighted != b.fromAlighted ||
      a.toAlighted != b.toAlighted ||
      a.namedTrainId != b.namedTrainId ||
      a.legs.length != b.legs.length ||
      {for (final n in a.transferNodes) n.value}.length != {for (final n in b.transferNodes) n.value}.length ||
      !{for (final n in a.transferNodes) n.value}.containsAll({for (final n in b.transferNodes) n.value})) {
    return false;
  }
  for (var i = 0; i < a.legs.length; i++) {
    final x = a.legs[i];
    final y = b.legs[i];
    if (x.shownServiceId != y.shownServiceId ||
        x.lineLabel != y.lineLabel ||
        x.fromLabel != y.fromLabel ||
        x.toLabel != y.toLabel ||
        x.resolveAsOf != y.resolveAsOf ||
        x.resolveUnknown != y.resolveUnknown) {
      return false;
    }
  }
  return true;
}

/// 두 기록의 구간이 노선·계통·두 끝·방향까지 같은가.
bool _sameTrack(List<RideLeg> a, List<RideLeg> b) =>
    a.length == b.length &&
    a.indexed.every((e) {
      final (x, y) = (e.$2, b[e.$1]);
      return x.lineId == y.lineId && x.routeId == y.routeId && x.fromNode == y.fromNode && x.toNode == y.toNode && x.direction == y.direction;
    });

/// 경로 구간 [leg]의 기록 구간. 이름표는 구간마다다: 경유 쪼갬을 붙인 구간은 앞 구간의 노선·출발 이름과 뒤 구간의 도착 이름이다.
/// [span]은 원래 경로의 구간 번호다([JourneyPart.spans]). 같은 노선을 두 번 타는 경로가 있어 노선과 역으로는 찾지 않는다.
RideLeg _rideLegOf(List<({String line, String from, String to})> labels, int seq, JourneyLeg leg, String? service, ({int first, int last}) span) {
  final label = (line: labels[span.first].line, from: labels[span.first].from, to: labels[span.last].to);
  return RideLeg(
    seq: seq,
    lineId: LineId(leg.lineId),
    routeId: RouteId(leg.routeId),
    fromNode: NodeId(leg.from),
    toNode: NodeId(leg.to),
    // 고리의 긴 쪽 후보도 그 방향 그대로 저장한다 (DESIGN §6.1)
    direction: leg.direction,
    resolveAsOf: leg.resolveAsOf,
    resolveUnknown: leg.resolveUnknown,
    lineLabel: label.line,
    fromLabel: label.from,
    toLabel: label.to,
    shownServiceId: service,
  );
}

/// 전체 수정을 여는 값: 묶음 열쇠와 연 때의 살아 있는 하위(묶음 차례) (DESIGN §6.1).
final class JourneyEditSeed {
  const JourneyEditSeed({required this.key, required this.members, this.labels = const {}});

  final String key;
  final List<Ride> members;

  /// 하위 기록 ID → 구간마다의 지금 언어·그날 이름. 저장된 이름표는 적을 때의 언어라 화면에는 이것을 쓴다.
  final Map<String, List<({String line, String from, String to})>> labels;

  /// [ride]의 첫 노선·출발·도착 이름.
  ({String line, String from, String to}) namesOf(Ride ride) {
    final named = labels[ride.rideId.value];
    return named == null || named.isEmpty
        ? (line: ride.legs.first.shownLine, from: ride.legs.first.shownFrom, to: ride.legs.last.shownTo)
        : (line: named.first.line, from: named.first.from, to: named.last.to);
  }

  /// 모든 하위의 구간을 묶음 차례로 한 줄로 편 것(저장된 경로).
  List<RideLeg> get legs => [for (final ride in members) ...ride.legs];

  /// 하위 날짜가 모두 같은가.
  bool get sameDate => members.every((ride) => ride.dateInput == members.first.dateInput);

  /// 처음 날짜 칸: 모두 같으면 그 값, 다르면 첫 하위의 날짜.
  String? get date => members.first.dateInput;

  /// 나누기 조각(같은 차례의 하위 둘 이상)이 들었다. 재구성하면 노선마다 한 건으로 합쳐진다.
  bool get hasPieces => {for (final ride in members) ride.journeySeq}.length < members.length;
}

/// 전체 수정 화면이 여는 묶음. 하위가 둘 미만이면 null이다.
final journeyEditSeedProvider = FutureProvider.autoDispose.family<JourneyEditSeed?, String>((ref, key) async {
  final labelsOf = ref.watch(rideLegLabelsProvider);
  final members = await ref.watch(journeyMembersProvider(key).future);
  if (members.length < 2) return null;
  final labels = await Future.wait([for (final ride in members) labelsOf(ride.legs, ride.dateInput)]);
  return JourneyEditSeed(key: key, members: members, labels: {for (final (i, ride) in members.indexed) ride.rideId.value: labels[i]});
});

/// 새 여정 저장의 결과.
sealed class JourneySaveOutcome {
  const JourneySaveOutcome();

  /// 저장했으면 그 변경, 저장하지 않았으면 null이다.
  Change? get change => null;
}

final class JourneySaved extends JourneySaveOutcome {
  const JourneySaved(this.change);

  @override
  final Change change;
}

/// 그날 탈 수 없는 노선이 있다. 저장하지 않았다.
final class JourneySaveUnridable extends JourneySaveOutcome {
  const JourneySaveUnridable();
}

/// 돌아오는 길을 가는 길과 똑같이 만들 수 없다. 저장하지 않았다.
final class JourneySaveNoWayBack extends JourneySaveOutcome {
  const JourneySaveNoWayBack();
}

/// 전체 수정 저장의 결과.
sealed class JourneyEditOutcome {
  const JourneyEditOutcome();
}

final class JourneyEditSaved extends JourneyEditOutcome {
  const JourneyEditSaved(this.change);

  final Change change;
}

/// 바꾼 것이 없다.
final class JourneyEditUnchanged extends JourneyEditOutcome {
  const JourneyEditUnchanged();
}

/// 날짜·경로·승하차를 바꿨는데 탈 수 없는 하위가 생겼다. 저장하지 않았다.
final class JourneyEditUnridable extends JourneyEditOutcome {
  const JourneyEditUnridable();
}

/// 연 뒤에 하위가 바뀌었다(앞선 수정을 되돌림, 병합 등). 연 때의 값으로 쓰면 그 변경을 덮으므로 저장하지 않았다.
final class JourneyEditStale extends JourneyEditOutcome {
  const JourneyEditStale();
}

/// 재구성이 메모·답이 있는 하위를 지우거나([lost]) 메모를 다른 구간으로 옮기거나([moved]), 저장하면 애칭 열차가 떨어진다([released], 열차 ID).
/// 확인 뒤 다시 부른다.
final class JourneyEditConfirm extends JourneyEditOutcome {
  const JourneyEditConfirm({this.lost = const [], this.moved = const [], this.released = const []});

  final List<Ride> lost;
  final List<Ride> moved;
  final List<String> released;
}

/// 기록 구간을 그 탑승일 이름표로 다시 붙이는 함수. 구간마다 그날 펼친 노선(이관 뒤면 그날 주인, 구간 한정 소속이면 그 소속)의
/// 이름과 그날 역 이름이다. 기록 수정이 날짜를 바꿨을 때 쓴다 (DESIGN §6.1).
final rideLegLabelsProvider =
    Provider<Future<List<({String line, String from, String to})>> Function(List<RideLeg> legs, String? date)>((ref) {
  final network = ref.watch(networkProvider);
  final reader = ref.watch(packReaderProvider);
  return (legs, date) async {
    final span = date == null ? null : network.rideDate(DateSpan.parse(date));
    final expansions = RideInterpreter(network).expansions(Ride.draft(legs: legs, dateInput: date));
    final asks = [
      for (final (i, leg) in legs.indexed)
        () {
          final line = legLineOf(network, expansions[i], leg.routeId.value, span);
          return LegAsk(id: line.id, shown: line.shown, routeId: leg.routeId.value, from: leg.fromNode.value, to: leg.toNode.value);
        }(),
    ];
    return _shownLabels(asks, await reader.legLabels(asks, day: network.rideDayOf(date)));
  };
});

/// 고치는 중인 구간마다의 그날 이름(지금 언어). 구간이나 탑승일을 바꾸면 다시 구한다.
final draftLegLabelsProvider = FutureProvider.autoDispose.family<List<({String line, String from, String to})>, DraftStopsKey>(
    (ref, key) => ref.watch(rideLegLabelsProvider)(draftLegsOf(key.$2), key.$1));

/// [date]에는 걸어서 갈아탈 수 없는 두 역 사이를 걷는 경로인가(출발·도착에서 걷기도 같다). 날짜를 바꿀 때만 본다: 고를 때 있던 쌍은 자료가 고쳐져도 그대로 둔다.
bool _walkClosed(Network network, Journey journey, String? date) {
  final day = network.rideDate(date == null ? null : DateSpan.parse(date));
  final walks = [
    if (journey.entry case final walk?) (walk.nodeId, journey.legs.first.from),
    for (var b = 0; b + 1 < journey.legs.length; b++) (journey.legs[b].to, journey.legs[b + 1].from),
    if (journey.exit case final walk?) (journey.legs.last.to, walk.nodeId),
  ];
  for (final (x, y) in walks) {
    // 어느 날에도 걷는 쌍이 아니면 걸은 것이 아니라 사이의 구간을 뺀 여정이다
    if (network.walkable(x, y, null) && !network.walkable(x, y, day)) return true;
  }
  return false;
}
