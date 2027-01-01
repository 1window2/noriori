import '../date/period.dart';
import 'line_diagram.dart' show SoloLine;
import 'map_tone.dart' show MarkPaint, StationPaints;
import 'network.dart';
import 'network_data.dart' show NetEdge;

// 환승역의 노선별 역 점(타일 `linestop`, DESIGN §7.5). 환승역에 닿는 칸의 끝마다 점이 하나씩 있어, 노선 하나만 그리는 화면(스포트라이트·노선 단독 보기)은
// 역마다 그 가운데 하나를 골라 그린다.

/// 칸 번호 [n]의 끝([end]: 0은 [NetEdge.from], 1은 [NetEdge.to])의 열쇠. 타일 `linestop`의 `k`와 같다(tools/linestop.py의 key).
int hubStopKey(int n, int end) => 2 * n + end;

/// 환승역에 닿는 칸의 끝 하나.
final class HubStop {
  const HubStop({required this.key, required this.edge, required this.node, required this.hub, required this.closed});

  /// 타일 `linestop`의 `k`.
  final int key;

  /// 칸의 ID.
  final String edge;

  /// 그 끝의 노드와 환승역.
  final String node;
  final String hub;

  /// 지금은 없는 점이다: 칸이 달리지 않거나, 그 칸의 노선이 그 역에 서지 않는다. 타일 `linestop`의 `closed`와 같다.
  final bool closed;

  @override
  String toString() => 'HubStop($key $node $edge${closed ? ' 폐선' : ''})';
}

/// 노드를 지도에서 그리는 환승역(타일 `sh`). 환승역이 아니면 null이다. 배치에 빠진 노드도 같은 역의 다른 노드가 환승역이면 그 환승역이 대신
/// 그려진다. 떨어진 옛 자리의 폐역은 제 점이 있다.
String? spotHubOf(Network network, String node) {
  final hubs = network.data.hubs;
  if (hubs[node] case final hub?) return hub;
  if (network.data.nodeSites.containsKey(node)) return null;
  return network.stationNodes(node).map((other) => hubs[other]).nonNulls.firstOrNull;
}

/// 대상이 지나는 칸들에서 환승역마다 점 하나를 고른다.
///
/// 차례: 같은 노드의 끝 → 같은 역의 다른 노드 → 같은 환승역의 다른 노드. 그 안에서는 지금 달리는 칸이 먼저이고, 그래도 여럿이면 먼저 지나는 칸
/// (그 역에 닿는 쪽)이다.
final class HubStops {
  /// [edges]는 대상의 칸(달리는 차례)이다.
  HubStops(this.network, Iterable<String> edges) {
    final hubs = network.data.hubs;
    final seen = <String>{};
    for (final id in edges) {
      final edge = network.edges[id];
      if (edge == null || !seen.add(id)) continue;
      for (final (end, node) in [edge.from, edge.to].indexed) {
        final hub = hubs[node];
        if (hub == null) continue;
        final stop = HubStop(key: hubStopKey(edge.n, end), edge: id, node: node, hub: hub, closed: _closedAt(network, edge, node));
        (_byNode[node] ??= []).add(stop);
        (_byHub[hub] ??= []).add(stop);
      }
    }
  }

  final Network network;
  final _byNode = <String, List<HubStop>>{};
  final _byHub = <String, List<HubStop>>{};

  /// [node]의 점. 환승역이 아니거나 대상의 칸이 그 환승역에 닿지 않으면 null이다. [where]를 주면 그 칸 가운데서만 고른다.
  HubStop? of(String node, {bool Function(String edge)? where}) {
    final hub = spotHubOf(network, node);
    if (hub == null) return null;
    final all = _byHub[hub] ?? const <HubStop>[];
    HubStop? pick(Iterable<HubStop> stops) {
      HubStop? first;
      for (final stop in stops) {
        if (where != null && !where(stop.edge)) continue;
        if (!stop.closed) return stop;
        first ??= stop;
      }
      return first;
    }

    return pick(_byNode[node] ?? const []) ?? pick(all.where((stop) => network.sameStation(stop.node, node))) ?? pick(all);
  }
}

/// 칸 [edge]의 끝 [node]가 지금은 없는 역 점인가. 정차는 그 칸을 가진 적이 있는 노선의 것만 본다.
bool _closedAt(Network network, NetEdge edge, String node) {
  if (network.closedEdges.contains(edge.n)) return true;
  final lines = {for (final attr in network.attrsOfEdge(edge.id)) attr.lineId};
  final stops = [
    for (final route in network.routesAt(node))
      if (lines.contains(network.routes[route]!.lineId))
        for (final stop in network.stops(route))
          if (stop.node == node && stop.isStop) stop,
  ];
  return stops.isNotEmpty && stops.every((stop) => stop.period.ended);
}

// ── 노선 단독 보기 ──────────────────────────────────────────────────────

/// 단독 보기에 남길 역. [riddenNodes]를 주면(「승차만」) 탄 역, [year]를 주면 그해 그 노선이 서던 역이다.
///
/// 일반 역은 지도의 점(타일 `g`)이 하나라 같은 점의 다른 노드를 탔어도 남고, 환승역은 노선의 점이 노드마다 따로라 그 노드를 탄 것만 남는다.
Set<String> soloShownNodes(Network network, String lineId, SoloLine solo, {Set<String>? riddenNodes, int? year}) {
  if (riddenNodes == null && year == null) return solo.nodes;
  final hubs = network.data.hubs;
  final sites = riddenNodes == null ? null : {for (final node in riddenNodes) ?network.siteOf(node)};
  bool ridden(String node) => riddenNodes == null || (hubs.containsKey(node) ? riddenNodes.contains(node) : sites!.contains(network.siteOf(node)));
  bool there(String node) => year == null || _servedIn(network, lineId, node, year);
  return {for (final node in solo.nodes) if (ridden(node) && there(node)) node};
}

bool _servedIn(Network network, String lineId, String node, int year) => network.routesAt(node).any((route) =>
    network.routes[route]!.lineId == lineId && network.stops(route).any((stop) => stop.node == node && stop.isStop && ranInYear(stop.period, year).possible));

/// 단독 보기의 환승역 점 하나.
final class SoloHubDot {
  const SoloHubDot({required this.node, required this.stop, required this.closed, required this.hubOpen});

  /// 노선의 역 노드.
  final String node;
  final HubStop stop;

  /// 폐역의 점으로 그린다. 옛 철도망을 보는 해에 옛 선형의 점을 골랐어도, 그 역이 지금도 노선에 있으면 아니다: 일반 역의 점과 같다.
  final bool closed;

  /// 그 환승역에 지금 서는 노선이 있다. 탄 표시의 색이 이것을 따른다: 노선이 없어진 환승역만 폐역의 빨강이다.
  final bool hubOpen;

  @override
  String toString() => 'SoloHubDot($node $stop${closed ? ' 폐역' : ''})';
}

/// 단독 보기를 켤 때 화면에 맞출 역. 폐역이 숨어 있으면 지금 서는 역만이다: 숨은 폐선 구간(筑肥線의 博多 쪽)까지 넣으면 보이는 선이 한쪽으로 몰린다.
/// 지금 서는 역이 하나 이하면(분기점–역 연결선) 점 하나에 맞춰 지나치게 확대되므로 모두 넣는다.
Set<String> soloFitNodes(SoloLine solo, {required bool showClosed}) {
  final open = solo.nodes.difference(solo.closedNodes);
  return showClosed || open.length < 2 ? solo.nodes : open;
}

/// 노선 [lineId]의 역 [nodes]([soloShownNodes]) 가운데 환승역의 점. 역마다 하나이고, 그 노선의 구간([SoloLine.edges]) 위에 있다.
///
/// [year]를 주면 그해에 있던 구간의 점을 먼저 고른다: 그해의 지도에 선이 없는 자리에 점이 뜨지 않는다.
List<SoloHubDot> soloHubDots(Network network, String lineId, SoloLine solo, Iterable<String> nodes, {int? year}) {
  final stops = HubStops(network, [
    for (final route in network.routesOfLineMainFirst(lineId))
      for (final hop in network.hops(route))
        if (solo.edges.contains(network.edges[hop.edge]?.n)) hop.edge,
  ]);
  final seen = <int>{};
  final out = <SoloHubDot>[];
  for (final node in nodes) {
    final now = stops.of(node);
    if (now == null) continue;
    final then = year == null ? null : stops.of(node, where: (edge) => network.livesOf(edge).any((life) => ranInYear(life.period, year).possible));
    final stop = then ?? now;
    if (seen.add(stop.key)) out.add(SoloHubDot(node: node, stop: stop, closed: now.closed, hubOpen: network.openHubs.contains(stop.hub)));
  }
  return out;
}

/// 환승역의 칠([StationPaints.hubs])을 단독 보기의 점으로 옮긴다: 점(타일 `k`) → 칠. 색과 표식은 전국 지도의 통합 노드와 같다.
///
/// 한 노선이 한 환승역에 두 번 드는 역(町田와 옛 原町田)은 실제로 지나거나 내린 쪽에만 칠한다.
Map<int, MarkPaint> soloHubPaints(Iterable<SoloHubDot> dots, StationPaints paints) {
  final byHub = <String, List<SoloHubDot>>{};
  for (final dot in dots) {
    (byHub[dot.stop.hub] ??= []).add(dot);
  }
  return {
    for (final MapEntry(key: hub, value: here) in byHub.entries)
      if (paints.hubs[hub] case final paint?)
        for (final dot in _marked(here, paints)) dot.stop.key: paint,
  };
}

/// 단독 보기의 끝 역([SoloLine.endNodes]) 가운데 타일의 점이 폐역 점뿐인 것. 그 점은 z11.5~12에야 나타나므로 저배율의 점을 그때까지 남긴다.
///
/// 노선에서는 폐역이어도 다른 노선이 서서 지금 역의 점으로 그리는 자리와, 탄 표시([paints])가 먼저 나타나는 역은 아니다: 저배율의 점이 그 위를 덮는다.
Set<String> lateSoloEnds(Network network, SoloLine solo, Iterable<SoloHubDot> dots, StationPaints paints) {
  final hubs = {for (final dot in dots) dot.node: dot};
  final marked = soloHubPaints(hubs.values, paints);
  bool late(String node) {
    if (hubs[node] case final dot?) return dot.closed && !marked.containsKey(dot.stop.key);
    final site = network.siteOf(node);
    return site != null && !network.openSites.contains(site) && !paints.sites.containsKey(site);
  }

  return {for (final node in solo.endNodes) if (late(node)) node};
}

Iterable<SoloHubDot> _marked(List<SoloHubDot> dots, StationPaints paints) {
  final own = dots.where((dot) => paints.platforms.containsKey(dot.node));
  return own.isEmpty ? dots : own;
}
