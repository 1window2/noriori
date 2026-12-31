import '../date/date_rules.dart';
import '../date/date_span.dart';
import '../date/period.dart';
import 'leg_marks.dart';
import 'network.dart';
import 'route_marks.dart';
import 'service_splitter.dart';

// 찾기 결과의 역 줄(역 − 법적 노선)에 붙이는 운행 계통 배지 (1.1.0, 사용자 확정 2026-12-22).
// - 그 역에 그날 서고, 그 역에서 그 법적 노선 위를 달리는 계통만 붙인다.
// - 지금 노선 줄은 오늘, 지금 서지 않는(흐린) 노선 줄은 그 역에서 그 노선이 마지막으로 다닌 날의 계통이다. 역대 모든 계통은 붙이지
//   않는다(줄이 부풀고 오래전 계통이 지금 것처럼 보임).
// - 넓은 계통(노선 총칭)은 뺀다. 차례: 법적 노선과 이름이 같은 계통 → 그 노선 위에서 서는 역이 많은 계통 → 계통 ID.
// - 노선 이름 그대로 안내하는 노선(京葉線 등)은 계통 행이 없다. 그 노선 자체의 기호는 화면이 맨 앞에 더한다
//   (앱 `stationBadgesProvider`).

/// 역 [node](같은 역 묶음 포함, [nodes]를 주면 그 노드들만)에서 법적 노선 [lineId]를 달리고 [day]에 그 역에 서는 운행 계통(차례대로).
/// [day]가 null이면 지금 판이고 끝난 계통은 뺀다. [sameNamed]는 법적 노선과 이름이 같은 계통(계통 → 노선)이다.
/// 검색 결과 줄마다 부르므로 그날의 「노선 → 노드 → 계통」 색인을 선로망·날마다 한 번 만들어 기억한다.
List<String> stationServices(
  Network network,
  String node,
  String lineId, {
  required DateSpan? day,
  RouteMarks? marks,
  SameNames sameNamed = SameNames.none,
  Iterable<String>? nodes,
}) {
  final index = _StationIndex.of(network, day);
  final rows = marks ?? RouteMarks.empty;
  final byNode = index.byLine[lineId];
  if (byNode == null) return const [];
  final ids = <String>{
    for (final n in nodes ?? network.stationNodes(node)) ...?byNode[n],
  };
  final found = [
    for (final id in ids)
      if (!rows.wide(id)) (id: id, twin: sameNamed.exact[id] == lineId, stops: index.stopsOnLine['$id\u0000$lineId'] ?? 0),
  ];
  found.sort((a, b) {
    if (a.twin != b.twin) return a.twin ? -1 : 1;
    if (a.stops != b.stops) return b.stops - a.stops;
    return a.id.compareTo(b.id);
  });
  return [for (final s in found) s.id];
}

/// 그날 계통 정차 색인: 노선 → 그 노선 위에서 서는 노드 → 계통, 그리고 (계통, 노선)마다 그 노선 위에서 서는 역 수.
final class _StationIndex {
  _StationIndex(this.byLine, this.stopsOnLine);

  static final _memo = Expando<Map<String, _StationIndex>>('station services index');

  /// 기억하는 날 수(오늘과 흐린 줄의 마지막 날 몇 개).
  static const _kept = 8;

  final Map<String, Map<String, Set<String>>> byLine;
  final Map<String, int> stopsOnLine;

  static _StationIndex of(Network network, DateSpan? day) {
    final kept = _memo[network] ??= {};
    final key = day == null ? '' : '${day.lo}~${day.hi}';
    final hit = kept.remove(key);
    if (hit != null) return kept[key] = hit;
    final built = _build(network, day);
    if (kept.length >= _kept) kept.remove(kept.keys.first);
    return kept[key] = built;
  }

  static _StationIndex _build(Network network, DateSpan? day) {
    final splitter = ServiceSplitter(network);
    String? lineOf(String route) => network.routes[route]?.lineId;
    final byLine = <String, Map<String, Set<String>>>{};
    final counts = <String, int>{};
    for (final service in network.data.services) {
      // 노선·노드마다 그 역에 서는 판의 기간. 그날 선 것이 확실한 역에만 배지를 붙인다(범위 날짜에 걸친 판만 있으면 붙이지 않음)
      final periods = <(String, String), List<NetPeriod>>{};
      final rows = <String, int>{};
      for (final edition in splitter.possible(service, day)) {
        if (day == null && edition.period.ended) continue;
        final stops = splitter.stops(service, day, edition: edition);
        rows.clear();
        for (var k = 0; k < stops.length; k++) {
          final stop = stops[k];
          if (!stop.halts) continue;
          // 이 역으로 들어온 부분과 이 역에서 나가는 부분의 노선. 둘 중 하나가 그 노선이면 그 노선 위에서 선다
          final lines = {lineOf(stop.route), if (k + 1 < stops.length) lineOf(stops[k + 1].route)}.nonNulls;
          for (final line in lines) {
            for (final node in {stop.node, ?stop.onward}) {
              (periods[(line, node)] ??= []).add(edition.period);
            }
            rows[line] = (rows[line] ?? 0) + 1;
          }
        }
      }
      for (final MapEntry(key: (line, node), value: held) in periods.entries) {
        if (!surelyCovered(day, held)) continue;
        ((byLine[line] ??= {})[node] ??= {}).add(service.id);
        counts['${service.id}\u0000$line'] = rows[line] ?? 0;
      }
    }
    return _StationIndex(byLine, counts);
  }
}

/// 역 [node]에서 법적 노선 [lineId]가 마지막으로 그 역에 선 날. 그 역 묶음의 그 노선 계통 정차 행과, 그 역에 닿는 그 노선 소속 칸
/// 가운데 끝이 가장 늦은 것의 전날이다(끝이 범위면 확실한 쪽, 늦은 시작 `toLo`). 아직 다니면(끝이 열림) null이다.
/// 정차 기간이 열려 있어도 재개가 정해지지 않은 공백(大沢 2024-12~) 중이면 그 공백이 시작될 때가 끝이다.
/// [nodes]를 주면 역 묶음 대신 그 노드들만 본다.
String? stationLineLastDay(Network network, String node, String lineId, {Iterable<String>? nodes}) {
  String? latest;
  var open = false;
  for (final n in nodes ?? network.stationNodes(node)) {
    for (final route in network.routesAt(n)) {
      if (network.routes[route]?.lineId != lineId) continue;
      final stops = [for (final stop in network.stops(route)) if (stop.node == n && stop.isStop) stop];
      if (stops.isEmpty) continue;
      // 정차 행과 칸 소속 가운데 이른 쪽이 그 역에서 그 노선이 끝난 때다
      String? stopEnd;
      var stopOpen = false;
      for (final stop in stops) {
        // 여닫은 때가 겹치는 범위인 역(1954-08 임시역)은 끝의 이른 쪽이 여는 날이라 그 전날에는 아직 없다. 가장 이른 첫날까지는 선 것으로 본다
        final NetPeriod(:fromLo, :toLo, :ended, :startUnknown) = stop.period;
        final end = !ended ? openStopGap(null, stop)?.fromLo : startUnknown ? toLo : later(toLo, dayAfter(fromLo));
        if (end == null) {
          stopOpen = true;
        } else if (stopEnd == null || end.compareTo(stopEnd) > 0) {
          stopEnd = end;
        }
      }
      String? edgeEnd;
      var edgeOpen = false;
      for (final hop in network.hops(route)) {
        if (hop.a != n && hop.b != n) continue;
        for (final attr in network.attrsOfEdge(hop.edge)) {
          if (attr.lineId != lineId) continue;
          if (!attr.period.ended) {
            edgeOpen = true;
          } else if (edgeEnd == null || attr.period.toLo.compareTo(edgeEnd) > 0) {
            edgeEnd = attr.period.toLo;
          }
        }
      }
      final ends = [if (!stopOpen) stopEnd, if (!edgeOpen) edgeEnd].nonNulls.toList();
      if (ends.isEmpty) {
        if (stopOpen && (edgeOpen || edgeEnd == null)) open = true;
        continue;
      }
      ends.sort();
      if (latest == null || ends.first.compareTo(latest) > 0) latest = ends.first;
    }
  }
  if (open || latest == null) return null;
  return dayBefore(latest);
}
