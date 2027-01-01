import '../date/date_span.dart';
import '../network/line_ends.dart';
import '../network/network.dart';
import 'browse_tree.dart';

/// 노선을 실제 길이로 편 띠에서 탄 자리 하나. 단위는 미터다.
final class StripSegment {
  const StripSegment(this.from, this.to);

  final int from;
  final int to;
}

/// 얼마나 탔는지가 아니라 어디를 탔는지를 보여 주는 값 (DESIGN §1.5 가로 스트립).
final class LineStrip {
  const LineStrip({
    required this.totalMeters,
    required this.segments,
    this.startNode,
    this.endNode,
  });

  final int totalMeters;
  final List<StripSegment> segments;
  final String? startNode;
  final String? endNode;

  bool get complete =>
      segments.length == 1 && segments.single.from == 0 && segments.single.to >= totalMeters;
}

/// 본선부터 계통 순서로 구간을 늘어놓는다. 지선은 뒤에 잇고 같은 구간은 한 번만 센다.
/// 지금 달리는 구간이 든 줄의 끝 역은 [lineEnds]다. 아래의 규칙은 폐지 구간뿐인 줄과 서는 역이 하나 이하인 연결선의 것이다.
LineStrip lineStrip(Network network, BrowseLine line) {
  final routes = network.routesOfLineMainFirst(line.lineId);
  final ordered = <String>[];
  final seen = <String>{};
  // 끝 역은 본선의 것이다. 본선이 통째로 폐지돼 이 줄에 끝 역을 내지 못하면(筑肥線: 博多–姪浜 1983년 폐지) 남은 계통의 처음과 끝이다.
  // 본선이 살아 있는데 비는 줄(폐선 탭의 北陸本線: 옛 선로 토막들)은 비워 둔다. 떨어진 토막의 처음과 끝을 이으면 노선 전체처럼 읽힌다
  String? first;
  String? last;
  String? restFirst;
  String? restLast;
  for (final routeId in routes) {
    final stops = network.stops(routeId);
    for (var i = 0; i + 1 < stops.length; i++) {
      final p = stops[i].node;
      final q = stops[i + 1].node;
      for (final edge in network.edgesBetween(routeId, p, q)) {
        if (!line.edgeIds.contains(edge) || !seen.add(edge)) continue;
        ordered.add(edge);
        // 끝 역 이름은 화면에 보이는 역에서만 고른다. 숨은 분기점·신호장은 이름이 없어 ID가 새어 나온다 (八木連絡線 大和八木 上本町방 분기)
        if (routeId == routes.first) {
          if (network.isShown(p)) first ??= p;
          if (network.isShown(q)) last = q;
        } else {
          if (network.isShown(p)) restFirst ??= p;
          if (network.isShown(q)) restLast = q;
        }
      }
    }
  }
  if (first == null && last == null && routes.isNotEmpty) {
    final mainEnded = network.stops(routes.first).every((stop) => stop.period.toHi != DateSpan.maxDate);
    if (mainEnded) (first, last) = (restFirst, restLast);
  }
  final running = {
    for (final id in line.edgeIds)
      if (network.edges[id] case final edge? when !network.closedEdges.contains(edge.n)) id,
  };
  if (running.isNotEmpty) {
    if (lineEnds(network, line.lineId, day: network.today, edges: running) case final ends?) (first, last) = (ends.start, ends.end);
  }
  // 계통에 없는 구간도 분모에는 들어 있으므로 뒤에 붙인다
  for (final edge in line.edgeIds) {
    if (seen.add(edge)) ordered.add(edge);
  }
  final segments = <StripSegment>[];
  var at = 0;
  for (final edge in ordered) {
    final meters = network.edges[edge]?.meters ?? 0;
    if (line.riddenEdgeIds.contains(edge)) {
      if (segments.isNotEmpty && segments.last.to == at) {
        segments[segments.length - 1] = StripSegment(segments.last.from, at + meters);
      } else {
        segments.add(StripSegment(at, at + meters));
      }
    }
    at += meters;
  }
  return LineStrip(totalMeters: at, segments: segments, startNode: first, endNode: last);
}
