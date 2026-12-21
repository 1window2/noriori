import '../date/date_span.dart';
import '../date/period.dart';
import 'network.dart';
import 'network_data.dart';
import 'route_resolver.dart';

/// 펼친 구간(입력 구간 하나)의 노선(id)과 화면 노선(shown) (v1.1.0 그날 설계 §4.1).
///
/// - id: 펼침이 한 노선이면 그 노선, 여러 노선이면 그날 계통의 노선([Network.lineOnDate]). 펼치지 못했으면 계통의 노선이다.
/// - shown: 그날 id 구간 전체가 구간 한정 소속(1971년 전 只見線 会津若松–会津坂下 = 会津線) 안이면 그 소속 노선, 아니면 id.
///   노선 전체 소속(1972년 전 赤羽線 = 山手線)은 이름 책의 [NameBook.on] 몫이라 여기서는 id 그대로다.
({String id, String shown}) legLineOf(Network net, Expansion e, String routeId, DateSpan? day) {
  final lines = {for (final leg in e.legs) leg.lineId};
  final id = switch (lines.length) {
    1 => lines.single,
    0 => net.routes[routeId]?.lineId ?? '',
    _ => net.lineOnDate(routeId, day),
  };
  final nodes = <String>{
    for (final leg in e.legs)
      if (leg.lineId == id)
        for (final edge in leg.edges) ...[net.edges[edge]!.from, net.edges[edge]!.to],
  };
  return (id: id, shown: shownLineOf(net, id, routeId, nodes, day));
}

/// 그날 [lineId]의 [nodes](한 구간이 지나는 노드)가 모두 같은 소속 노선을 가진 구간 한정 member 행들의 합집합 안이면
/// 그 소속 노선이다. member 행은 개업 구간마다 따로라(只見線→会津線 5행) 합쳐서 본다(그날 설계 §12-1).
/// member 경계에 걸친 구간은 나누지 않고 [lineId]다(Q4).
String shownLineOf(Network net, String lineId, String routeId, Iterable<String> nodes, DateSpan? day) {
  if (day == null) return lineId;
  final members = net.data.members;
  if (members.isEmpty) return lineId;
  final byOwner = <String, List<NetMember>>{};
  for (final m in members) {
    if (m.lineId != lineId || m.fromNode == null || stateOfPeriod(day, m.period) != PeriodState.yes) continue;
    (byOwner[m.memberOf] ??= []).add(m);
  }
  if (byOwner.isEmpty) return lineId;
  final wanted = nodes.toSet();
  if (wanted.isEmpty) return lineId;
  final routes = [routeId, ...net.routesOfLine(lineId).where((r) => r != routeId)];
  for (final MapEntry(key: owner, value: rows) in byOwner.entries) {
    for (final route in routes) {
      final spans = [for (final m in rows) ?memberSpanOn(net, route, m)];
      if (spans.isEmpty) continue;
      final seqs = <String, List<int>>{};
      for (final stop in net.stops(route)) {
        (seqs[stop.node] ??= []).add(stop.seq);
      }
      bool inside(String node) => (seqs[node] ?? const <int>[]).any((seq) => spans.any((s) => s.$1 <= seq && seq <= s.$2));
      if (wanted.every(seqs.containsKey) && wanted.every(inside)) return owner;
    }
  }
  return lineId;
}

/// 구간 한정 member 행이 계통 [routeId]에서 덮는 순번 범위. 두 끝 노드가 그 계통에 없으면 null이다.
/// 노선 이어 그리기([LineStitch])와 화면 노선([shownLineOf])이 함께 쓴다.
(int, int)? memberSpanOn(Network net, String routeId, NetMember m) {
  int? a, b;
  for (final stop in net.stops(routeId)) {
    if (stop.node == m.fromNode) a ??= stop.seq;
    if (stop.node == m.toNode) b = stop.seq;
  }
  if (a == null || b == null) return null;
  return a <= b ? (a, b) : (b, a);
}
