import '../date/date_span.dart';
import 'network.dart';

/// 노선의 두 끝 역. 노선 목록·통계의 띠, 노선 상세, 단독 보기, 스포트라이트가 모두 이것을 쓴다.
///
/// [edges](화면이 그 노선으로 세는 구간)에 닿고 [day]에 서며 화면에 보이는 역만 본다. 폐역·옮기기 전의 역·신호장·분기점은 끝이 아니다.
/// 끝은 본선의 것이다. 본선에 그런 역이 둘 남지 않으면(筑肥線: 博多–姪浜 폐지) 남은 계통의 처음과 끝이다.
/// 서는 역이 통틀어 하나 이하면(분기점–역 연결선) null이다. 처음과 끝이 같은 고리는 같은 역이 둘 나온다
({String start, String end})? lineEnds(Network n, String lineId, {required DateSpan day, required Set<String> edges}) {
  final spans = _spans(n, lineId, day, edges);
  return spans.isEmpty ? null : (start: spans.first.first, end: spans.last.last);
}

/// 끝 역 점을 그리는 노드. 본선이 달리면 [lineEnds]의 두 역이고, 지선만 남았으면 남은 계통마다의 두 끝이다.
Set<String> lineEndNodes(Network n, String lineId, {required DateSpan day, required Set<String> edges}) =>
    {for (final span in _spans(n, lineId, day, edges)) ...[span.first, span.last]};

/// 끝을 정하는 계통마다 서는 역(계통 차례).
List<List<String>> _spans(Network n, String lineId, DateSpan day, Set<String> edges) {
  List<String> halting(String route) {
    final touched = {
      for (final hop in n.hops(route))
        if (edges.contains(hop.edge)) ...[hop.a, hop.b],
    };
    return [
      for (final stop in n.stops(route))
        if (touched.contains(stop.node) && n.stopsOn(route, stop.node, day)) stop.node,
    ];
  }

  final routes = n.routesOfLineMainFirst(lineId);
  if (routes.isEmpty) return const [];
  final main = halting(routes.first);
  if (main.length > 1) return [main];
  final rest = [for (final route in routes.skip(1)) if (halting(route) case final stops when stops.isNotEmpty) stops];
  // 본선에 남은 한 역은 지선이 갈리는 역이라 지선의 끝으로도 나온다. 지선만으로 두 역이 안 되면 그 역까지 센다
  for (final spans in [rest, if (main.isNotEmpty) [main, ...rest]]) {
    if ({for (final span in spans) ...span}.length > 1) return spans;
  }
  return const [];
}
