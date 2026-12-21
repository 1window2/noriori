import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import '../../../app/session_providers.dart';

/// 고른 두 역의 경로. 날짜가 바뀌면 다시 찾는다. 길이 없으면 까닭([JourneyMiss])이다.
final journeyProvider = Provider.autoDispose
    .family<JourneyResult, ({String from, String to, String? date})>((ref, pick) => planJourney(
          ref.watch(networkProvider),
          pick.from,
          pick.to,
          date: pick.date == null ? null : DateSpan.parse(pick.date!),
          today: ref.watch(todayProvider),
        ));

/// 경로 구간마다의 그날 이름표(노선·두 끝 역). 요약 줄·경계 줄·여정 제목·저장 이름표가 같은 값을 쓴다 (v1.0.5 그날 설계 §4.4).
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
        final line = legLineOf(network, resolver.record(leg.routeId, leg.from, leg.to, date: day), leg.routeId, day);
        return LegAsk(id: line.id, shown: line.shown, routeId: leg.routeId, from: leg.from, to: leg.to, day: days[i]);
      }(),
  ];
  return ref.watch(packReaderProvider).legLabels(asks);
});

/// 경계 앞뒤 두 계통의 선로 연결(route_link). 날짜 모름 경로([Journey.day]가 null)는 승계 표 연결까지 읽는다 (v1.0.5 설계 §3.2).
final boundaryLinksProvider = FutureProvider.autoDispose
    .family<(List<SelectorLink>, List<SelectorLink>), ({String a, String b, bool carry})>((ref, key) async {
  final reader = ref.watch(packReaderProvider);
  final (a, b) = await (reader.routeLinks(key.a, carryover: key.carry), reader.routeLinks(key.b, carryover: key.carry)).wait;
  return (a, b);
});

/// 경로의 경계마다의 판정. 연결을 읽는 동안·읽지 못한 경계는 null이 아니라 각각 [BoundaryState.loading]·U다.
typedef BoundaryState = ({BoundaryCall? call, bool loading});

/// 경계 [index](앞 구간 index, 뒤 구간 index + 1)의 판정. 연결 없이 정할 수 있으면(P·S) 연결을 읽지 않는다.
/// 읽기에 실패하면 판정할 근거가 없는 U로 둔다 (v1.0.5 설계 §3.4).
final boundaryCallProvider = Provider.autoDispose.family<BoundaryState, ({Journey journey, int index})>((ref, key) {
  final network = ref.watch(networkProvider);
  final a = key.journey.legs[key.index];
  final b = key.journey.legs[key.index + 1];
  final day = key.journey.day;
  final dated = key.journey.dated;
  final seam = key.journey.seamAt(key.index);
  final early = judgeBoundaryEarly(network, a, b, day: day, dated: dated, seam: seam);
  if (early != null) return (call: early, loading: false);
  final links = ref.watch(boundaryLinksProvider((a: a.routeId, b: b.routeId, carry: day == null)));
  return switch (links) {
    AsyncData(value: (final linksA, final linksB)) =>
      (call: judgeBoundary(network, a, b, linksA: linksA, linksB: linksB, day: day, dated: dated, seam: seam),
        loading: false
      ),
    AsyncError() => (call: BoundaryCall(BoundaryKind.unknown, seam: seam), loading: false),
    _ => (call: null, loading: true),
  };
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
  /// (v1.0.5 설계 §12.2).
  Future<Change?> save(Journey journey, {required String title, required String? date, required List<bool> alight}) async {
    final session = _ref.read(sessionProvider);
    final network = _ref.read(networkProvider);
    final labels = await _ref.read(legLabelsProvider(journey).future);
    final device = await _ref.read(deviceIdProvider.future);
    final now = _ref.read(nowProvider)();
    final resolver = RouteResolver(network);
    final day = date == null ? null : DateSpan.parse(date);
    String id() => newUuid(now);
    final labelOf = {for (final (i, leg) in journey.legs.indexed) leg: labels[i]};
    RideLeg legOf(int seq, JourneyLeg leg) => RideLeg(
          seq: seq,
          lineId: LineId(leg.lineId),
          routeId: RouteId(leg.routeId),
          fromNode: NodeId(leg.from),
          toNode: NodeId(leg.to),
          direction: network.routes[leg.routeId]!.closed ? resolver.record(leg.routeId, leg.from, leg.to, date: day).direction : null,
          lineLabel: labelOf[leg]!.line,
          fromLabel: labelOf[leg]!.from,
          toLabel: labelOf[leg]!.to,
        );
    final trip = Trip(tripId: TripId(id()), title: title, createdAt: now, updatedAt: now, deviceId: device);
    final made = [
      for (final part in journeyParts(journey.legs, alight))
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
          legs: [for (final (seq, leg) in part.legs.indexed) legOf(seq, leg)],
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
