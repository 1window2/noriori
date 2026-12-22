import '../date/date_span.dart';
import '../ids.dart';
import '../network/journey_boundary.dart';
import '../network/journey_finder.dart';
import '../network/leg_marks.dart';
import '../network/network.dart';
import '../network/network_data.dart';
import '../network/ride_interpreter.dart';
import '../network/route_resolver.dart';
import 'derived.dart';
import 'journey_pair.dart';
import 'record.dart';

// 여러 노선 한 번에 기록의 「왕복」 (DESIGN §6.1, 사용자 결정 2026-12-22).
//
// 돌아오는 길은 다시 찾지 않는다. 고른 경로를 뒤집은 것([mirrorJourney])이고, 저장된 기록과 같은 해석([RideInterpreter])으로 펼쳐
// 가는 길과 같은 칸·역·거리인지 견준다([wayBackMismatch]). 하나라도 다르면 왕복으로 저장하지 않는다.

/// 돌아오는 기록의 만든 시각은 가는 기록보다 이만큼(밀리초) 늦다. 같은 날 안에서 뒤에 서고, 옛 기록 채움의 창
/// (`fillWindowMs`)보다 넓어 두 길이 한 묶음으로 이어지지 않는다.
const wayBackGapMs = 1000;

/// 같은 길로 돌아올 수 없는 까닭.
enum WayBackBlock {
  /// 돌아오는 방향으로 열차가 다니지 않는 칸이 있다.
  oneWay,

  /// 돌아오는 방향으로는 내리거나 탈 수 없는 역이 있다.
  stopDirection,

  /// 그 밖에 가는 길과 똑같이 펼쳐지지 않는다.
  other,
}

/// 돌아오는 길. [block]이 있으면 왕복으로 저장할 수 없다.
final class WayBack {
  const WayBack({required this.journey, required this.alight, this.services = const [], this.block, this.node});

  final Journey journey;

  /// 경계마다의 「내려서 환승」. 같은 역의 값을 그대로 옮긴 것이다.
  final List<bool> alight;

  /// 구간마다의 표시용 운행 계통. 돌아오는 구간을 덮지 않는 계통은 null이다.
  final List<String?> services;
  final WayBackBlock? block;

  /// [WayBackBlock.stopDirection]인 역.
  final String? node;

  bool get exact => block == null;
}

/// [journey]를 거꾸로 달리는 경로. 구간·칸·이음매·경유 쪼갬을 뒤집고 고리의 도는 방향을 바꾼다.
Journey mirrorJourney(Journey journey) {
  final last = journey.legs.length - 1;
  return Journey(
    [
      for (final leg in journey.legs.reversed)
        JourneyLeg(
          lineId: leg.lineId,
          routeId: leg.routeId,
          from: leg.to,
          to: leg.from,
          meters: leg.meters,
          direction: switch (leg.direction) { seqUp => seqDown, seqDown => seqUp, final other => other },
        ),
    ],
    day: journey.day,
    dated: journey.dated,
    seams: journey.seams.reversed.toList(),
    detour: journey.detour,
    viaSplits: [
      for (final split in journey.viaSplits.reversed) ViaSplit(last - 1 - split.boundary, glue: split.glue, change: split.change),
    ],
    cost: journey.cost,
    edges: [for (final edges in journey.edges.reversed) edges.reversed.toList()],
  );
}

/// [journey]를 같은 길로 돌아올 수 있는지 보고 돌아오는 길을 만든다. [date]는 탑승일 원문(모르면 null), [alight]·[services]는
/// 가는 길의 경계·구간마다의 값이다.
WayBack planWayBack(
  Network network,
  Journey journey, {
  required String? date,
  required List<bool> alight,
  List<String?> services = const [],
}) {
  final back = mirrorJourney(journey);
  final kept = alight.reversed.toList();
  // 방향에 따라 갈리는 판정은 선로 연결 없이 정해지는 통과 고정뿐이다. 나머지 고정은 두 방향이 같다
  final calls = [
    for (var i = 0; i + 1 < back.legs.length; i++)
      judgeBoundaryEarly(network, back.legs[i], back.legs[i + 1],
              day: back.day, dated: back.dated, seam: back.seamAt(i), via: back.viaAt(i)) ??
          const BoundaryCall(BoundaryKind.unknown),
  ];
  final found = wayBackMismatch(network, _drafts(journey, alight, date), _drafts(back, kept, date));
  if (found != null) return WayBack(journey: back, alight: kept, block: found.block, node: found.node);
  for (final (i, call) in calls.indexed) {
    // 가는 길에 내린 역인데 돌아오는 열차는 서지 않는다
    if (call.kind == BoundaryKind.passed && kept[i]) {
      return WayBack(journey: back, alight: kept, block: WayBackBlock.stopDirection, node: back.legs[i].to);
    }
  }
  return WayBack(
    journey: back,
    alight: kept,
    services: services.every((service) => service == null)
        ? const []
        : [
            for (final mark in legMarks(network, back, calls, alighted: kept, picks: [
              for (var i = journey.legs.length - 1; i >= 0; i--) i < services.length ? services[i] : null,
            ]))
              mark.source == LegMarkSource.picked ? mark.serviceId : null,
          ],
  );
}

/// 돌아오는 기록 [back]이 가는 기록 [out]과 같은 길을 거꾸로 지나는지 본다. 같으면 null, 다르면 까닭이다.
///
/// 저장된 기록과 같은 해석으로 두 쪽을 펼친다: 칸과 역이 정확히 거꾸로이고, 상태·날짜·거리·역마다의 승하차가 같아야 한다.
({WayBackBlock block, String? node})? wayBackMismatch(Network network, List<Ride> out, List<Ride> back) {
  const other = (block: WayBackBlock.other, node: null);
  if (out.length != back.length) return other;
  final interpreter = RideInterpreter(network);
  var differs = false;
  for (final (i, home) in back.indexed) {
    final away = out[out.length - 1 - i];
    final paths = interpreter.expansions(away);
    final returns = interpreter.expansions(home);
    // 방향 때문에 막힌 까닭이 있으면 그것을 먼저 알린다
    for (final (j, path) in returns.indexed) {
      if (path.reason == ExpandReason.oneWay) return (block: WayBackBlock.oneWay, node: null);
      if (path.reason == ExpandReason.stopDirection) {
        return (block: WayBackBlock.stopDirection, node: _refusedEnd(network, home.legs[j], home.dateInput));
      }
    }
    differs = differs || paths.length != returns.length || !_sameRide(interpreter, away, home);
    if (differs) continue;
    for (final (j, path) in returns.indexed) {
      final gone = paths[paths.length - 1 - j];
      differs = differs ||
          path.status != gone.status ||
          !_same(path.edges, gone.edges.reversed.toList()) ||
          !_same(path.nodes, gone.nodes.reversed.toList());
    }
  }
  return differs ? other : null;
}

/// 해석한 값이 방향 말고는 같은가. 완주율·거리·지도 점이 모두 이 값에서 나온다.
bool _sameRide(RideInterpreter interpreter, Ride away, Ride home) {
  final a = interpreter.ride(away);
  final b = interpreter.ride(home);
  if (a.status == ResolveStatus.invalid || a.status == ResolveStatus.unknownRef || a.status == ResolveStatus.error) return false;
  Set<Object> edges(RideDerived ride) => {for (final hit in ride.edges) (hit.edge, hit.unitOn, hit.unitOff)};
  Set<Object> nodes(RideDerived ride) => {for (final hit in ride.nodes) (hit.node.value, hit.role)};
  List<Object> legs(RideDerived ride) => [for (final leg in ride.legs) (leg.lineId.value, leg.routeId.value, leg.km10, leg.shownLineId?.value)];
  return a.status == b.status &&
      a.date == b.date &&
      a.km10 == b.km10 &&
      a.effectiveLo == b.effectiveLo &&
      a.effectiveHi == b.effectiveHi &&
      a.pendingMeters == b.pendingMeters &&
      a.edges.length == b.edges.length &&
      edges(a).containsAll(edges(b)) &&
      nodes(a).length == nodes(b).length &&
      nodes(a).containsAll(nodes(b)) &&
      _same(legs(b), legs(a).reversed.toList()) &&
      away.fromAlighted == home.toAlighted &&
      away.toAlighted == home.fromAlighted &&
      interpreter.unridable(away) == interpreter.unridable(home);
}

bool _same(List<Object> a, List<Object> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// 구간의 두 끝 가운데 그 방향 열차가 태우거나 내려 주지 않는 역.
String? _refusedEnd(Network network, RideLeg leg, String? date) {
  final day = network.rideDate(date == null ? null : DateSpan.parse(date));
  final route = leg.routeId.value;
  final from = leg.fromNode.value;
  final to = leg.toNode.value;
  final a = network.seqAt(route, from, day);
  final b = network.seqAt(route, to, day);
  final direction = leg.direction ?? (a == null || b == null || a < b ? seqUp : seqDown);
  bool refuses(String node, {required bool departing}) =>
      network.stopDirectionOf(route, node, day)?.refuses(direction, departing: departing) ?? false;
  if (refuses(from, departing: true)) return from;
  return refuses(to, departing: false) ? to : null;
}

/// 저장할 기록과 같은 모양의 판정용 기록들.
List<Ride> _drafts(Journey journey, List<bool> alight, String? date) => [
      for (final part in journeyParts(journey.legs, alight, viaSplits: journey.viaSplits))
        Ride(
          rideId: const RideId('draft'),
          datasetVersion: '',
          createdAt: 0,
          updatedAt: 0,
          deviceId: '',
          dateInput: date,
          fromAlighted: part.fromAlighted,
          toAlighted: part.toAlighted,
          transferNodes: [for (final node in part.transferNodes) NodeId(node)],
          legs: [
            for (final (seq, leg) in part.legs.indexed)
              RideLeg(
                seq: seq,
                lineId: LineId(leg.lineId),
                routeId: RouteId(leg.routeId),
                fromNode: NodeId(leg.from),
                toNode: NodeId(leg.to),
                direction: leg.direction,
                lineLabel: '',
                fromLabel: '',
                toLabel: '',
              ),
          ],
        ),
    ];
