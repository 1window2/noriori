import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import '../../../app/log.dart';
import '../../../app/session_providers.dart';
import 'journey_worker.dart';
import 'record_list_controller.dart' show journeyMembersProvider;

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

/// 경로 구간마다의 그날 이름표(노선·두 끝 역). 요약 줄·경계 줄·여정 제목·저장 이름표가 같은 값을 쓴다 (v1.1.0 그날 설계 §4.4).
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
            network, resolver.record(leg.routeId, leg.from, leg.to, date: day, direction: leg.direction), leg.routeId, day);
        return LegAsk(id: line.id, shown: line.shown, routeId: leg.routeId, from: leg.from, to: leg.to, day: days[i]);
      }(),
  ];
  return ref.watch(packReaderProvider).legLabels(asks);
});

/// 경계 앞뒤 두 계통의 선로 연결(route_link). 날짜 모름 경로([Journey.day]가 null)는 승계 표 연결까지 읽는다 (v1.1.0 설계 §3.2).
final boundaryLinksProvider = FutureProvider.autoDispose
    .family<(List<SelectorLink>, List<SelectorLink>), ({String a, String b, bool carry})>((ref, key) async {
  final reader = ref.watch(packReaderProvider);
  final (a, b) = await (reader.routeLinks(key.a, carryover: key.carry), reader.routeLinks(key.b, carryover: key.carry)).wait;
  return (a, b);
});

/// 경로의 경계마다의 판정. 연결을 읽는 동안·읽지 못한 경계는 null이 아니라 각각 [BoundaryState.loading]·U다.
typedef BoundaryState = ({BoundaryCall? call, bool loading});

/// 경계 [index](앞 구간 index, 뒤 구간 index + 1)의 판정. 연결 없이 정할 수 있으면(P·S) 연결을 읽지 않는다.
/// 읽기에 실패하면 판정할 근거가 없는 U로 둔다 (v1.1.0 설계 §3.4).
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

/// 질의의 후보와 후보마다의 경계 판정 (경로 후보 설계 §3.5). 새 질의가 오면 앞 질의는 낡아 null로 끝난다.
final journeyChoicesProvider = FutureProvider.autoDispose.family<ChoicesAnswer?, JourneyQuery>((ref, query) async {
  final today = ref.watch(todayProvider);
  final worker = await ref.watch(journeyWorkerProvider.future);
  if (worker != null) return worker.ask(query, today: today);
  return computeChoices(ref.watch(networkProvider), ref.watch(journeyLinksProvider), query, today: today);
});

/// 후보 하나의 화면 값: 요약과 그 이름들.
final class JourneyChoiceView {
  const JourneyChoiceView({
    required this.journey,
    required this.slot,
    required this.summary,
    required this.lines,
    required this.routes,
    required this.via,
  });

  final Journey journey;
  final ChoiceSlot slot;
  final JourneySummary summary;

  /// 요약 구간마다의 노선 이름(상세 구간 줄과 같은 그날 이름).
  final List<String> lines;

  /// 요약 구간마다의 계통 이름. 계통으로 갈라야 할 때([SummaryLeg.showRoute])만 있다.
  final List<String?> routes;

  /// 「갈림 역」 이름.
  final String? via;
}

/// 질의의 후보 목록(첫 후보부터). 후보를 다 찾을 때까지 기다린다. 낡은 질의면 null이다.
final journeyChoiceViewsProvider =
    FutureProvider.autoDispose.family<List<JourneyChoiceView>?, JourneyQuery>((ref, query) async {
  final answer = await ref.watch(journeyChoicesProvider(query).future);
  if (answer == null) return null;
  final network = ref.watch(networkProvider);
  final choices = answer.choices.all;
  final journeys = [for (final choice in choices) choice.journey];
  final summaries = summarizeChoices(network, journeys, answer.calls, viaLabels: answer.choices.viaLabels);
  final book = ref.watch(nameBookOnProvider(query.span?.hi));
  final viaNodes = {for (final summary in summaries) ?summary.viaLabel};
  final nodeNames =
      viaNodes.isEmpty ? const <String, String>{} : await ref.read(packReaderProvider).nodeNames(viaNodes, date: query.span?.hi);
  return [
    for (final (i, choice) in choices.indexed)
      await () async {
        final labels = await ref.watch(legLabelsProvider(choice.journey).future);
        final summary = summaries[i];
        // 요약 구간의 첫 구간 이름표를 쓴다(같은 노선을 합친 구간)
        var at = 0;
        final lines = <String>[];
        for (final leg in summary.legs) {
          while (at < choice.journey.legs.length && choice.journey.legs[at].from != leg.from) {
            at++;
          }
          lines.add(at < labels.length ? labels[at].line : (book.lines[leg.shownLineId] ?? leg.lineId));
        }
        return JourneyChoiceView(
          journey: choice.journey,
          slot: choice.slot,
          summary: summary,
          lines: lines,
          routes: [
            for (final leg in summary.legs)
              leg.showRoute ? leg.routeIds.map((route) => book.routes[route] ?? route).join(' · ') : null,
          ],
          via: summary.viaLabel == null ? null : nodeNames[summary.viaLabel] ?? summary.viaLabel,
        );
      }(),
  ];
});

final journeyCommandsProvider = Provider<JourneyCommands>(JourneyCommands.new);

/// 노선마다 한 건씩 저장하고 여정 하나와 한 번에 기록 묶음 하나로 묶는다 (DESIGN §6.1).
final class JourneyCommands {
  const JourneyCommands(this._ref);

  final Ref _ref;

  /// 그날 탈 수 없는 노선이 하나라도 있으면 저장하지 않고 null을 준다 (DESIGN §2.8 J).
  ///
  /// [alight]는 경계마다의 「내려서 환승」이고 길이는 구간 수 − 1이다. 이어진 같은 노선 구간은 한 기록의 여러 구간으로 합치고
  /// 그 사이 켜진 경계는 갈아탄 역(`transfer_nodes`)이 된다. 노선이 바뀌는 경계는 앞 기록의 도착·뒤 기록의 출발 승하차 짝이다
  /// (v1.1.0 설계 §12.2).
  ///
  /// [services]는 구간마다 사용자가 고른 표시용 운행 계통이다(고르지 않았으면 null, 「정하지 않음」 = 법적 노선 그대로).
  /// 기록 구간의 `shownServiceId`로 옮긴다 (v1.1.0-candidate-display.md §6.3).
  ///
  /// [back]을 주면 「왕복」이다(DESIGN §6.1): 돌아오는 길을 제 여정과 제 묶음으로 만들어 가는 길과 한 변경으로 쓴다. 손으로 두 번
  /// 적은 것과 같고, 되돌리기 한 번에 둘 다 없어진다. 가는 길과 똑같이 펼쳐지지 않으면 아무것도 쓰지 않고 [StateError]다.
  Future<Change?> save(
    Journey journey, {
    required String title,
    required String? date,
    required List<bool> alight,
    List<String?> services = const [],
    WayBack? back,
  }) async {
    final session = _ref.read(sessionProvider);
    final network = _ref.read(networkProvider);
    final now = _ref.read(nowProvider)();
    // 가는 길의 만든 시각을 당긴다. 돌아오는 길을 앞날로 밀면 자정 앞에서 등록일이 내일이 된다
    final out = await _make(journey, title: title, date: date, alight: alight, services: services, at: back == null ? now : now - wayBackGapMs);
    final home = back == null ? null : await _make(back.journey, date: date, alight: back.alight, services: back.services, at: now);
    final rides = [...out.rides, ...?home?.rides];
    final interpreter = RideInterpreter(network);
    if (rides.any(interpreter.unridable)) return null;
    if (home != null && wayBackMismatch(network, out.rides, home.rides) != null) {
      throw StateError('돌아오는 길이 가는 길과 다르다');
    }
    return session.records.apply(Change(before: const [], after: [out.trip, ...out.rides, if (home != null) ...[home.trip, ...home.rides]]));
  }

  /// 경로 하나의 여정과 노선마다의 기록. [title]이 없으면 첫 구간 출발·끝 구간 도착의 이름이다.
  Future<({Trip trip, List<Ride> rides})> _make(
    Journey journey, {
    String? title,
    required String? date,
    required List<bool> alight,
    required List<String?> services,
    required int at,
  }) async {
    final edition = _ref.read(sessionProvider).pack.edition;
    final labels = await _ref.read(legLabelsProvider(journey).future);
    final device = await _ref.read(deviceIdProvider.future);
    String id() => newUuid(at);
    RideLeg legOf(int seq, JourneyLeg leg, String? service) => _rideLegOf(journey, labels, seq, leg, service);

    final trip = Trip(
      tripId: TripId(id()),
      title: title ?? '${labels.first.from} → ${labels.last.to}',
      createdAt: at,
      updatedAt: at,
      deviceId: device,
    );
    final made = [
      for (final part in journeyParts(journey.legs, alight,
          viaSplits: journey.viaSplits, services: services.any((s) => s != null) ? services : const []))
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
          legs: [for (final (seq, leg) in part.legs.indexed) legOf(seq, leg, part.serviceAt(seq))],
        ),
    ];
    // 한 번에 기록 묶음은 첫 기록의 ID, 차례는 합친 뒤 기록의 차례다(출발 노선부터, DESIGN §6.1)
    return (trip: trip, rides: [for (final (i, ride) in made.indexed) ride.inJourney(made.first.rideId, i)]);
  }

  Future<void> undo(Change change) =>
      _ref.read(sessionProvider).records.apply(change.undo(now: _ref.read(nowProvider)()));

  /// 이어 탄 기록 전체 수정을 저장한다 (docs/research/v1.1.0-journey-list-design.md §4.5·§4.6).
  ///
  /// [stored]면 저장된 경로 그대로다(구조 보존): 하위 수·ID 그대로 값만 쓴다. 날짜는 [dateTouched]일 때만 모든 하위에 쓰고 그날
  /// 이름표로 다시 붙인다. 기록 사이 경계는 앞 기록 도착·뒤 기록 출발 승하차를 둘 다 그 값으로(짝 어긋남도 고쳐짐), 기록 안 경계는
  /// 갈아탄 역으로, 계통은 구간의 표시용 계통으로 쓴다. 옛 자료(같은 노선이 두 기록)도 합치지 않는다.
  ///
  /// 아니면 재구성이다: 새 경로를 노선마다 나눈 조각과 옛 하위를 [planJourneyEdit]로 짝지어, 짝은 ID·만든 시각·기기·여정·메모를 지키고
  /// 구간만 새 값, 짝 없는 옛 하위는 휴지통, 짝 없는 조각은 새 기록이다. 메모·답이 있는 옛 하위가 지워지거나 겹침이 절반이 안 되는
  /// 짝이 있으면 [confirmed] 전에는 저장하지 않고 확인 목록을 준다. 살아 있는 하위는 차례를 0부터 다시 매기고 묶음 ID는 그대로다.
  ///
  /// 연 뒤에 하위가 바뀌었으면(5초 안의 되돌리기 등) 저장하지 않고 [JourneyEditStale]이다.
  /// 날짜나 경로를 바꿨는데 탈 수 없는 하위가 생기면 저장하지 않는다. 둘 다 변경 하나라 되돌리기 한 번으로 돌아온다.
  Future<JourneyEditOutcome> saveEdit(
    JourneyEditSeed seed,
    Journey journey, {
    required bool stored,
    required String? date,
    required bool dateTouched,
    required List<bool> alight,
    List<String?> services = const [],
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
    if (stored) {
      final relabel = _ref.read(rideLegLabelsProvider);
      final before = <Ride>[];
      final after = <Ride>[];
      var k = 0;
      for (final (m, ride) in members.indexed) {
        final count = ride.legs.length;
        final base = k;
        k += count;
        final legBounds = {for (var j = 0; j + 1 < count; j++) ride.legs[j].toNode.value: base + j};
        // 구간 경계에 있지 않은 갈아탄 역(구간 안에서 고른 역)은 그대로 두고, 구간 경계의 갈아탄 역만 경계 값으로 쓴다
        final transfers = [
          for (final node in ride.transferNodes)
            if (!legBounds.containsKey(node.value)) node,
          for (final MapEntry(key: node, value: b) in legBounds.entries)
            if (b < alight.length && alight[b]) NodeId(node),
        ];
        final fromAlighted = m == 0 ? ride.fromAlighted : (base - 1 < alight.length ? alight[base - 1] : ride.fromAlighted);
        final toAlighted = m == members.length - 1 ? ride.toAlighted : (k - 1 < alight.length ? alight[k - 1] : ride.toAlighted);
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
        if (dateTouched && interpreter.unridable(changed)) return const JourneyEditUnridable();
        if (_sameRide(ride, changed)) continue;
        before.add(ride);
        after.add(changed);
      }
      if (after.isEmpty) return const JourneyEditUnchanged();
      return JourneyEditSaved(await session.records.apply(Change(before: before, after: after)));
    }

    // 재구성
    final labels = await _ref.read(legLabelsProvider(journey).future);
    final device = await _ref.read(deviceIdProvider.future);
    final parts = journeyParts(journey.legs, alight,
        viaSplits: journey.viaSplits, services: services.any((s) => s != null) ? services : const []);
    final groupOf = stationGroupOf(network);
    final day = network.rideDate(date == null ? null : DateSpan.parse(date));
    final resolver = RouteResolver(network);
    EditSide sideOf(List<({String line, String route, String from, String to, String? direction})> legs) {
      final edges = <String, int>{};
      for (final leg in legs) {
        for (final edge in resolver.record(leg.route, leg.from, leg.to, date: day, direction: leg.direction).edges) {
          edges[edge] = network.edges[edge]?.meters ?? 0;
        }
      }
      return EditSide(
        lines: [for (final leg in legs) leg.line],
        edges: edges,
        from: groupOf(legs.first.from),
        to: groupOf(legs.last.to),
      );
    }

    final oldSides = [
      for (final ride in members)
        sideOf([
          for (final leg in ride.legs)
            (line: leg.lineId.value, route: leg.routeId.value, from: leg.fromNode.value, to: leg.toNode.value, direction: leg.direction),
        ]),
    ];
    final newSides = [
      for (final part in parts)
        sideOf([
          for (final leg in part.legs) (line: leg.lineId, route: leg.routeId, from: leg.from, to: leg.to, direction: leg.direction),
        ]),
    ];
    final plan = planJourneyEdit(oldSides, newSides);
    bool keeps(Ride ride) =>
        ride.note != null ||
        ride.times != null ||
        ride.trainName != null ||
        ride.carNo != null ||
        ride.legs.any((leg) => leg.resolveAsOf != null || leg.resolveUnknown);
    final dropped = [for (final i in plan.dropped) members[i]];
    final moved = [for (final j in plan.moved) members[plan.matchOf[j]!]].where(keeps).toList();
    final lost = dropped.where(keeps).toList();
    if (!confirmed && (lost.isNotEmpty || moved.isNotEmpty)) return JourneyEditConfirm(lost: lost, moved: moved);
    final firstOld = members.first;
    final lastOld = members.last;
    final made = <Ride>[];
    TripId? lastTrip;
    for (final (j, part) in parts.indexed) {
      final matched = plan.matchOf[j];
      final old = matched == null ? null : members[matched];
      final dateInput = old != null && !dateTouched ? old.dateInput : date;
      final keepAnswers = old != null && dateInput == old.dateInput;
      final legs = [
        for (final (seq, leg) in part.legs.indexed)
          () {
            final made = _rideLegOf(journey, labels, seq, leg, part.serviceAt(seq));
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
      final transfers = [for (final node in part.transferNodes) NodeId(node)];
      final Ride ride;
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
          journeyId: RideId(seed.key),
          journeySeq: j,
        );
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
        );
      }
      made.add(ride);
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

/// 탑승일만 [date]로 바꾼 기록(날짜가 바뀌면 경로 답은 지워진다). 그날 탈 수 있는지 볼 때 쓴다.
Ride rideOnDate(Ride ride, String? date) => ride.edited(
      dateInput: date,
      times: ride.times,
      trainName: ride.trainName,
      carNo: ride.carNo,
      note: ride.note,
      fromAlighted: ride.fromAlighted,
      toAlighted: ride.toAlighted,
    );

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

/// 경로 구간 [leg]의 기록 구간. 이름표는 구간마다다: 경유 쪼갬을 붙인 구간은 앞 구간의 노선·출발 이름과 뒤 구간의 도착 이름이다.
RideLeg _rideLegOf(Journey journey, List<({String line, String from, String to})> labels, int seq, JourneyLeg leg, String? service) {
  ({String line, String from, String to}) labelOf() {
    final own = journey.legs.indexWhere((one) => identical(one, leg));
    if (own >= 0) return labels[own];
    final start = journey.legs.indexWhere((one) => one.routeId == leg.routeId && one.from == leg.from);
    final end = journey.legs.lastIndexWhere((one) => one.routeId == leg.routeId && one.to == leg.to);
    return (line: labels[start].line, from: labels[start].from, to: labels[end].to);
  }

  final label = labelOf();
  return RideLeg(
    seq: seq,
    lineId: LineId(leg.lineId),
    routeId: RouteId(leg.routeId),
    fromNode: NodeId(leg.from),
    toNode: NodeId(leg.to),
    // 고리의 긴 쪽 후보도 그 방향 그대로 저장한다 (경로 후보 설계 §4)
    direction: leg.direction,
    lineLabel: label.line,
    fromLabel: label.from,
    toLabel: label.to,
    shownServiceId: service,
  );
}

/// 전체 수정을 여는 값: 묶음 열쇠와 연 때의 살아 있는 하위(묶음 차례) (v1.1.0-journey-list-design §4.1).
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
        ? (line: ride.legs.first.lineLabel, from: ride.legs.first.fromLabel, to: ride.legs.last.toLabel)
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

/// 날짜·경로를 바꿨는데 탈 수 없는 하위가 생겼다. 저장하지 않았다.
final class JourneyEditUnridable extends JourneyEditOutcome {
  const JourneyEditUnridable();
}

/// 연 뒤에 하위가 바뀌었다(앞선 수정을 되돌림, 병합 등). 연 때의 값으로 쓰면 그 변경을 덮으므로 저장하지 않았다.
final class JourneyEditStale extends JourneyEditOutcome {
  const JourneyEditStale();
}

/// 재구성이 메모·답이 있는 하위를 지우거나([lost]) 메모를 다른 구간으로 옮긴다([moved]). 확인 뒤 다시 부른다.
final class JourneyEditConfirm extends JourneyEditOutcome {
  const JourneyEditConfirm({required this.lost, required this.moved});

  final List<Ride> lost;
  final List<Ride> moved;
}

/// 기록 구간을 그 탑승일 이름표로 다시 붙이는 함수. 구간마다 그날 펼친 노선(이관 뒤면 그날 주인, 구간 한정 소속이면 그 소속)의
/// 이름과 그날 역 이름이다. 기록 수정이 날짜를 바꿨을 때 쓴다 (그날 설계 §4.4).
final rideLegLabelsProvider =
    Provider<Future<List<({String line, String from, String to})>> Function(List<RideLeg> legs, String? date)>((ref) {
  final network = ref.watch(networkProvider);
  final reader = ref.watch(packReaderProvider);
  return (legs, date) {
    final span = date == null ? null : network.rideDate(DateSpan.parse(date));
    final expansions = RideInterpreter(network).expansions(Ride.draft(legs: legs, dateInput: date));
    return reader.legLabels([
      for (final (i, leg) in legs.indexed)
        () {
          final line = legLineOf(network, expansions[i], leg.routeId.value, span);
          return LegAsk(id: line.id, shown: line.shown, routeId: leg.routeId.value, from: leg.fromNode.value, to: leg.toNode.value);
        }(),
    ], day: network.rideDayOf(date));
  };
});
