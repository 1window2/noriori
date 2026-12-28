import '../date/date_span.dart';
import '../date/period.dart';
import 'network.dart';

/// 그날 역에서 노선이 어떤 상태인가 (DESIGN §5.4 「그날 원칙」). 차례가 곧 보이는 차례다.
enum StationLineKind {
  /// 그날 서고 탈 칸이 있다.
  stops,

  /// 그날 서지만 닿는 칸이 모두 운휴·비시즌이다.
  suspended,

  /// 노선은 그날 영업하지만 이 역에 서지 않는다(폐역·정차 공백·이 역 쪽 구간 폐지).
  notHere,

  /// 노선이 그날 영업하지 않는다(폐선·개업 전).
  closed,
}

/// 역의 노선 하나. [routeId]는 그 갈래의 첫 계통이다.
final class StationLine {
  const StationLine({required this.lineId, required this.routeId, required this.kind, this.offSeason = false});

  final String lineId;
  final String routeId;
  final StationLineKind kind;

  /// [StationLineKind.suspended]인데 운휴가 아니라 계절 운행의 비시즌이다(「휴무」).
  final bool offSeason;

  @override
  bool operator ==(Object other) =>
      other is StationLine && other.lineId == lineId && other.routeId == routeId && other.kind == kind && other.offSeason == offSeason;

  @override
  int get hashCode => Object.hash(lineId, routeId, kind, offSeason);

  @override
  String toString() => 'StationLine($lineId, $routeId, ${kind.name}${offSeason ? ', offSeason' : ''})';
}

/// [node]의 역 묶음 전체에 정차 행이 있는 노선들의 그날 상태. 노선마다 가장 앞 갈래 하나이고, 갈래 다음 노선 표 차례다.
/// 날짜는 늘 준다(찾기·지도는 오늘, 한 번에 기록은 그 날). 범위 날짜는 그 안 어느 날이든 가능하면 본다.
/// [nodes]를 주면 역 묶음 대신 그 노드들만 본다: 옮긴 역의 옛 노드를 새 역의 상태로 적지 않는 찾기 줄과 역 상세의 자리별 줄이 쓴다.
/// 생성 흐름이라 같은 사슬의 다른 노선 칸은 보지 않는다([Network.edgeOwned]).
List<StationLine> stationLinesOn(Network net, String node, DateSpan day, {Iterable<String>? nodes}) {
  final open = _openLines(net, day);
  final best = <String, StationLine>{};
  for (final n in nodes ?? net.stationNodes(node)) {
    for (final route in net.routesAt(n)) {
      if (!net.stops(route).any((stop) => stop.node == n && stop.isStop)) continue;
      final line = net.routes[route]!.lineId;
      var offSeason = false;
      StationLineKind kind;
      if (net.stopsOn(route, n, day)) {
        final states = [
          for (final hop in net.hops(route))
            if (hop.a == n || hop.b == n) net.edgeOwned(route, hop.edge, day),
        ];
        if (states.any((state) => state.ridable)) {
          kind = StationLineKind.stops;
        } else if (states.any((state) => state == Usable.suspended || state == Usable.offSeason)) {
          // 닿는 칸 가운데 운휴·비시즌이 하나라도 있고 나머지는 없는 칸이다 (N6)
          kind = StationLineKind.suspended;
          offSeason = states.every((state) => state != Usable.suspended);
        } else {
          kind = open.contains(line) ? StationLineKind.notHere : StationLineKind.closed;
        }
      } else {
        kind = open.contains(line) ? StationLineKind.notHere : StationLineKind.closed;
      }
      final held = best[line];
      if (held == null || kind.index < held.kind.index) {
        best[line] = StationLine(lineId: line, routeId: route, kind: kind, offSeason: offSeason);
      }
    }
  }
  return best.values.toList()
    ..sort((a, b) {
      final kind = a.kind.index.compareTo(b.kind.index);
      return kind != 0 ? kind : net.lineRankOf(a.lineId).compareTo(net.lineRankOf(b.lineId));
    });
}

/// 그날 칸 하나라도 그 노선 자신의 소속 행이 가능한 노선. 선로망·날마다 한 번 만든다.
Set<String> _openLines(Network net, DateSpan day) {
  final kept = _open[net] ??= {};
  final key = '${day.lo}\u0000${day.hi}';
  final found = kept[key];
  if (found != null) return found;
  final lines = {
    for (final attr in net.data.attrs)
      if (stateOfPeriod(day, attr.period).possible) attr.lineId,
  };
  if (kept.length >= 4) kept.remove(kept.keys.first);
  return kept[key] = lines;
}

final _open = Expando<Map<String, Set<String>>>('open lines');
