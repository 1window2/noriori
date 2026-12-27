// 기록 수정의 구간 규칙: 역 선택기·계통 입력으로 다시 고를 수 있는가, 선택기를 여는 값. 화면 없이 선로망만 본다.
import 'package:noriori_core/noriori_core.dart';

import 'record_session_types.dart' show EditRouteSeed;

/// 구간이 없거나 가져오기에서 노선을 찾지 못한 기록. 노선을 새로 골라 고친다.
bool needsNewLine(Network network, List<RideLeg> legs) =>
    legs.isEmpty || legs.first.routeId.value == unmatchedRef || !network.routes.containsKey(legs.first.routeId.value);

/// 순환 계통을 같은 역에서 여러 바퀴 돈 기록 (DESIGN §2.8 G).
bool isLapRide(Network network, List<RideLeg> legs) {
  if (legs.length < 2) return false;
  final first = legs.first;
  if (first.fromNode != first.toNode || !(network.routes[first.routeId.value]?.closed ?? false)) return false;
  return legs.every((leg) => leg.routeId == first.routeId && leg.fromNode == first.fromNode && leg.toNode == first.toNode);
}

/// 한 선택기 줄(같은 노선 계통·이관 노선)이 모든 구간과 두 끝역을 품는 기준 계통을 찾는다.
/// 이관 구간 역에서 출발하면 첫 구간이 이어받은 노선 계통이라 첫 구간만으로 판정하면 놓친다.
String? _anchorRoute(Network network, List<RideLeg> legs) {
  final selector = SelectorBuilder(network);
  final seen = <String>{};
  for (final leg in legs) {
    final id = leg.routeId.value;
    if (!seen.add(id)) continue;
    final route = network.routes[id];
    if (route == null) continue;
    final strip = {id, ...network.routesOfLine(route.lineId), ...selector.handRoutes(id)};
    if (!legs.every((item) => strip.contains(item.routeId.value))) continue;
    bool stopsAt(String node) =>
        strip.any((r) => network.routes.containsKey(r) && network.stops(r).any((stop) => stop.node == node));
    if (stopsAt(legs.first.fromNode.value) && stopsAt(legs.last.toNode.value)) return id;
  }
  return null;
}

/// 기록 수정에서 구간을 역 선택기로 다시 고를 수 있는가.
///
/// 구간이 없거나 노선을 찾지 못한 가져오기 기록은 노선을 새로 골라 고친다.
/// 구간이 하나, 여러 바퀴, 한 노선의 여러 계통, 한 선택기 줄(같은 노선의 계통·이관 노선)로 이어진 구간이면 된다.
/// 여러 노선을 한 번에 기록한 것은 아니다. 운행 계통 기록도 한 선택기 줄에 들면 된다(구간을 바꾸면 운행 계통을 지운다).
/// 여러 노선에 걸친 운행 계통 기록은 계통 입력 화면으로 다시 고른다([canRepickService]).
bool canEditRoute(Network network, Ride ride) {
  final legs = ride.legs;
  if (ride.serviceId != null && legs.isEmpty) return false;
  if (legs.isEmpty || legs.first.routeId.value == unmatchedRef) return true;
  if (legs.length == 1) return true;
  if (isLapRide(network, legs)) return true;
  if (legs.every((leg) => leg.lineId == legs.first.lineId)) return true;
  for (var i = 0; i + 1 < legs.length; i++) {
    if (legs[i].toNode != legs[i + 1].fromNode) return false;
  }
  return _anchorRoute(network, legs) != null;
}

/// 기록 수정에서 구간을 노선부터 다시 골라 고치는가. 운행 계통 없이 여러 노선에 걸친 기록이다: 애칭 열차를 떼었거나 그 열차가 판에서 빠진 기록이 이렇게
/// 남는다. 한 노선의 역 선택기가 품을 수 없어도 잠그지 않는다 (DESIGN §2.13).
bool repicksLine(Network network, Ride ride) => ride.serviceId == null && !canEditRoute(network, ride);

/// 역 선택기로 고칠 수 없는 운행 계통 기록을 계통 입력 화면으로 다시 고를 수 있는가. 그 계통이 지금 판에 있어야 한다.
bool canRepickService(Network network, Ride ride) {
  final id = ride.serviceId;
  return id != null && !canEditRoute(network, ride) && network.data.services.any((service) => service.id == id.value);
}

/// 저장된 구간으로 선택기를 여는 값.
EditRouteSeed editSeedOf(Network network, List<RideLeg> legs, String? dateInput, RideId ride) {
  final first = legs.first;
  final last = legs.last;
  final crossLine = legs.length > 1 && !legs.every((leg) => leg.lineId == first.lineId);
  final anchorId = crossLine ? _anchorRoute(network, legs) : null;
  final anchor = anchorId == null ? null : network.routes[anchorId];
  return EditRouteSeed(
    lineId: anchor?.lineId ?? first.lineId.value,
    routeId: anchor?.id ?? first.routeId.value,
    fromNode: first.fromNode.value,
    toNode: last.toNode.value,
    lastRouteId: anchor?.id ?? last.routeId.value,
    dateInput: dateInput,
    direction: first.direction,
    laps: isLapRide(network, legs) ? legs.length : 1,
    editingRideId: ride,
  );
}

/// 저장된 구간을 [date]에 같은 선로를 달린 계통으로 맞춘다 (DESIGN §2.8 J: 날짜 수정은 `line_id`·`route_id`를 탑승일의 멤버십으로).
///
/// 이관된 구간(江差線 → 道南いさりび鉄道)의 계통은 정차가 이관 날부터라, 그대로 두면 이관 전 날짜에서 「서지 않는 역」이 되어
/// 내려서 환승한 역까지 통과로 굳는다. 그날 두 끝에 서는 계통이면 그대로 두고, 칸이 모두 같은 계통이 없어도 그대로 둔다
/// (탈 수 없는 날은 부르는 쪽이 따로 막는다). 날짜를 모르거나 이관 날에 걸친 범위면 저장된 노선을 지킨다.
List<RideLeg> legsOnDate(Network network, List<RideLeg> legs, String? date) {
  final day = network.rideDate(date == null ? null : DateSpan.parse(date));
  if (day == null) return legs;
  return [for (final leg in legs) _legOn(network, leg, day)];
}

RideLeg _legOn(Network network, RideLeg leg, DateSpan day) {
  final from = leg.fromNode.value;
  final to = leg.toNode.value;
  final own = network.routes[leg.routeId.value];
  bool stops(String route) => network.stopsOn(route, from, day) && network.stopsOn(route, to, day);
  if (own == null || stops(own.id)) return leg;
  final resolver = RouteResolver(network);
  Expansion on(String route) => resolver.record(route, from, to, date: day, direction: leg.direction);
  final edges = on(own.id).edges;
  if (edges.isEmpty) return leg;
  final found = [
    for (final route in network.routesOfEdge(edges.first))
      if (stops(route) && network.lineOnDate(route, day) == network.routes[route]!.lineId)
        if (on(route) case final x when !x.demoted && x.edges.length == edges.length && x.edges.toSet().containsAll(edges)) route,
  ];
  if (found.isEmpty) return leg;
  // 같은 노선의 다른 계통이 먼저, 다음은 본선이다
  int rank(String route) => (network.routes[route]!.lineId == own.lineId ? 0 : 2) + (network.routes[route]!.role == 'main' ? 0 : 1);
  final route = found.reduce((a, b) => rank(b) < rank(a) ? b : a);
  return RideLeg(
    seq: leg.seq,
    lineId: LineId(network.routes[route]!.lineId),
    routeId: RouteId(route),
    fromNode: leg.fromNode,
    toNode: leg.toNode,
    direction: leg.direction,
    lineLabel: leg.lineLabel,
    fromLabel: leg.fromLabel,
    toLabel: leg.toLabel,
    shownServiceId: leg.shownServiceId,
  );
}
