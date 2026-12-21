import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import '../../../app/session_providers.dart';
import 'journey_worker.dart';

export 'journey_worker.dart' show ChoicesAnswer, JourneyQuery, LinksOf;

/// 고른 두 역의 첫 후보(경유 없음). 날짜가 바뀌면 다시 찾는다. 길이 없으면 까닭([JourneyMiss])이다.
/// 경유가 있으면 첫 후보도 작업 isolate([journeyChoicesProvider])에서 온다.
final journeyProvider = Provider.autoDispose
    .family<JourneyResult, ({String from, String to, String? date})>((ref, pick) => planJourney(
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

/// 작업 isolate. 한 번에 기록 화면이 보는 동안만 살아 있고, 화면을 닫으면 끈다. 데이터판이 바뀌면(세션이 바뀜) 다시 띄운다.
/// 띄우지 못하면(시험처럼 팩 파일이 없을 때) null이고, 후보는 UI isolate에서 같은 함수로 찾는다.
final journeyWorkerProvider = FutureProvider.autoDispose<JourneyWorker?>((ref) async {
  JourneyWorker? worker;
  ref.onDispose(() => worker?.close());
  try {
    worker = await JourneyWorker.start(ref.watch(sessionProvider).pack.databases);
  } on Object {
    return null;
  }
  return worker;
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
  Future<Change?> save(
    Journey journey, {
    required String title,
    required String? date,
    required List<bool> alight,
    List<String?> services = const [],
  }) async {
    final session = _ref.read(sessionProvider);
    final network = _ref.read(networkProvider);
    final labels = await _ref.read(legLabelsProvider(journey).future);
    final device = await _ref.read(deviceIdProvider.future);
    final now = _ref.read(nowProvider)();
    String id() => newUuid(now);
    // 이름표는 구간마다다. 경유 쪼갬을 붙인 구간은 앞 구간의 노선·출발 이름과 뒤 구간의 도착 이름이다
    ({String line, String from, String to}) labelOf(JourneyLeg leg) {
      final own = journey.legs.indexWhere((one) => identical(one, leg));
      if (own >= 0) return labels[own];
      final start = journey.legs.indexWhere((one) => one.routeId == leg.routeId && one.from == leg.from);
      final end = journey.legs.lastIndexWhere((one) => one.routeId == leg.routeId && one.to == leg.to);
      return (line: labels[start].line, from: labels[start].from, to: labels[end].to);
    }

    RideLeg legOf(int seq, JourneyLeg leg, String? service) {
      final label = labelOf(leg);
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

    final trip = Trip(tripId: TripId(id()), title: title, createdAt: now, updatedAt: now, deviceId: device);
    final made = [
      for (final part in journeyParts(journey.legs, alight,
          viaSplits: journey.viaSplits, services: services.any((s) => s != null) ? services : const []))
        Ride(
          rideId: RideId(id()),
          datasetVersion: session.pack.edition,
          createdAt: now,
          updatedAt: now,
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
    final rides = [for (final (i, ride) in made.indexed) ride.inJourney(made.first.rideId, i)];
    final interpreter = RideInterpreter(network);
    if (rides.any(interpreter.unridable)) return null;
    return session.records.apply(Change(before: const [], after: [trip, ...rides]));
  }

  Future<void> undo(Change change) =>
      _ref.read(sessionProvider).records.apply(change.undo(now: _ref.read(nowProvider)()));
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
