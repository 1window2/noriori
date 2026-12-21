import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/session_providers.dart';

/// 고른 두 역의 경로. 날짜가 바뀌면 다시 찾는다.
final journeyProvider = Provider.autoDispose
    .family<Journey?, ({String from, String to, String? date})>((ref, pick) => findJourney(
          ref.watch(networkProvider),
          pick.from,
          pick.to,
          date: pick.date == null ? null : DateSpan.parse(pick.date!),
          today: ref.watch(todayProvider),
        ));

/// 구간 양 끝 역의 이름.
final legNamesProvider = FutureProvider.autoDispose.family<Map<String, String>, (String, String)>(
  (ref, pair) => ref.watch(packReaderProvider).nodeNames([pair.$1, pair.$2]),
);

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
  final early = judgeBoundaryEarly(network, a, b, day: day, dated: dated);
  if (early != null) return (call: early, loading: false);
  final links = ref.watch(boundaryLinksProvider((a: a.routeId, b: b.routeId, carry: day == null)));
  return switch (links) {
    AsyncData(value: (final linksA, final linksB)) =>
      (call: judgeBoundary(network, a, b, linksA: linksA, linksB: linksB, day: day, dated: dated), loading: false),
    AsyncError() => (call: const BoundaryCall(BoundaryKind.unknown), loading: false),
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
    final book = _ref.read(nameBookProvider);
    final names = await _ref.read(packReaderProvider).nodeNames({
      for (final leg in journey.legs) ...[leg.from, leg.to],
    });
    final device = await _ref.read(deviceIdProvider.future);
    final now = _ref.read(nowProvider)();
    final resolver = RouteResolver(network);
    final day = date == null ? null : DateSpan.parse(date);
    String id() => newUuid(now);
    RideLeg legOf(int seq, JourneyLeg leg) => RideLeg(
          seq: seq,
          lineId: LineId(leg.lineId),
          routeId: RouteId(leg.routeId),
          fromNode: NodeId(leg.from),
          toNode: NodeId(leg.to),
          direction: network.routes[leg.routeId]!.closed ? resolver.record(leg.routeId, leg.from, leg.to, date: day).direction : null,
          lineLabel: book.lines[leg.lineId] ?? leg.lineId,
          fromLabel: names[leg.from] ?? leg.from,
          toLabel: names[leg.to] ?? leg.to,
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
