import '../date/date_span.dart';
import '../date/period.dart';
import 'network.dart';
import 'network_data.dart';
import 'service_splitter.dart';

// 역 상세의 역명판 띠(이웃 역)에 놓는 값. 노선의 띠는 그 노선의 그날 역 차례, 운행 계통의 띠는 그 계통이 서는 역만 본다.
// 왼쪽은 노선 상세의 위쪽(기점 쪽), 오른쪽은 아래쪽(종점 쪽)이다. 끝 역이면 그쪽이 없다.

/// 띠의 한쪽.
final class TrackSide {
  const TrackSide({required this.node, this.extraCount = 0, this.suspended = false});

  /// 이름을 적을 이웃 역(본선 쪽).
  final String node;

  /// 같은 쪽의 다른 이웃 역 수(「외 n」).
  final int extraCount;

  /// 그쪽 선로가 그날 운휴·비시즌이다.
  final bool suspended;

  /// 이 역에서 선로가 갈라진다.
  bool get isForked => extraCount > 0;

  @override
  String toString() => 'TrackSide($node${isForked ? ' +$extraCount' : ''}${suspended ? ' suspended' : ''})';
}

/// 역명판 띠 하나.
final class StationTrack {
  const StationTrack({this.before, this.after});

  static const none = StationTrack();

  final TrackSide? before;
  final TrackSide? after;

  bool get isEmpty => before == null && after == null;
}

/// 법적 노선 [lineId]의 띠. [nodes]는 이 역의 노드, [day]는 그날(폐선이면 그 역에서 마지막으로 다닌 날)이다.
StationTrack lineTrack(Network network, Set<String> nodes, String lineId, DateSpan day) {
  final before = _Side(network), after = _Side(network);
  for (final route in network.routesOfLineMainFirst(lineId)) {
    for (final node in nodes) {
      if (!network.stopsOn(route, node, day)) continue;
      for (final step in _steps(network, route, node, day)) {
        final found = _nextStop(network, route, node, step, day, nodes);
        if (found != null) (step.up ? before : after).add(found.node, suspended: found.suspended);
      }
    }
  }
  return StationTrack(before: before.build(), after: after.build());
}

/// 운행 계통 [serviceId]의 띠: 그 계통이 서는 이웃 역이다. [lineId]의 역 차례와 거꾸로 도는 계통은 뒤집어 노선의 띠와 방향을 맞춘다.
StationTrack serviceTrack(Network network, Set<String> nodes, String serviceId, DateSpan day, {String? lineId}) {
  final service = network.data.services.where((item) => item.id == serviceId).firstOrNull;
  if (service == null) return StationTrack.none;
  final splitter = ServiceSplitter(network);
  final edition = splitter.edition(service, day);
  if (edition == null) return StationTrack.none;
  final all = splitter.stops(service, day, edition: edition);
  final loop = splitter.loops(service, all);
  var halts = [for (final stop in all) if (stop.halts) stop];
  // 고리는 처음 역이 끝에 한 번 더 있다. 한 번만 둔다
  if (loop && halts.length > 1 && network.sameStation(halts.first.node, halts.last.node)) halts = halts.sublist(0, halts.length - 1);
  if (halts.length < 2) return StationTrack.none;
  final before = _Side(network), after = _Side(network);
  bool here(ServiceStop stop) => nodes.contains(stop.node) || (stop.onward != null && nodes.contains(stop.onward));
  var down = 0, up = 0;
  for (final (at, stop) in halts.indexed) {
    if (!here(stop)) continue;
    final last = at == 0 ? (loop ? halts.last : null) : halts[at - 1];
    final next = at + 1 == halts.length ? (loop ? halts.first : null) : halts[at + 1];
    if (last != null && !here(last)) before.add(last.node);
    if (next != null && !here(next)) after.add(next.node);
    if (lineId == null) continue;
    // 이 역에 닿는 칸 가운데 그 노선의 것으로 방향을 견준다
    for (final (route, a, b) in [
      if (last != null && at > 0) (stop.route, last.node, stop.node),
      if (next != null && at + 1 < halts.length) (next.route, stop.onward ?? stop.node, next.node),
    ]) {
      if (network.routes[route]?.lineId != lineId) continue;
      final from = network.seqAt(route, a, day), to = network.seqAt(route, b, day);
      if (from == null || to == null || from == to) continue;
      from < to ? down++ : up++;
    }
  }
  final flipped = !loop && up > down;
  return StationTrack(before: (flipped ? after : before).build(), after: (flipped ? before : after).build());
}

final class _Side {
  _Side(this.network);

  final Network network;

  /// 역 묶음 → (노드, 운휴). 먼저 넣은 것(본선)이 앞이다.
  final _found = <String, ({String node, bool suspended})>{};

  void add(String node, {bool suspended = false}) {
    final group = network.groupOf(node);
    final held = _found[group];
    if (held == null || (held.suspended && !suspended)) _found[group] = (node: held?.node ?? node, suspended: suspended);
  }

  TrackSide? build() {
    // 다니는 쪽이 하나라도 있으면 그 역을 적는다
    final first = _found.values.where((side) => !side.suspended).firstOrNull ?? _found.values.firstOrNull;
    if (first == null) return null;
    return TrackSide(node: first.node, extraCount: _found.length - 1, suspended: first.suspended);
  }
}

typedef _Step = ({String edge, String to, bool up, bool suspended});

/// [node]에서 [route]의 그날 칸 하나를 지나는 걸음들. [up]은 순번이 작아지는 쪽(기점 쪽)이다.
List<_Step> _steps(Network network, String route, String node, DateSpan day) => [
      for (final hop in network.hops(route))
        if (hop.a == node || hop.b == node)
          if (network.edgeOwned(route, hop.edge, day) case final state when state != Usable.no)
            if (hop.a == node ? hop.b : hop.a case final to when to != node)
              if (_towardsStart(network, route, node, to, day) case final up?)
                (edge: hop.edge, to: to, up: up, suspended: !state.ridable),
    ];

/// [to]가 [node]보다 기점 쪽인가. 고리의 처음·끝 역은 순번이 둘이라 가장 가까운 짝으로 가린다. 순번을 모르면 null이다.
bool? _towardsStart(Network network, String route, String node, String to, DateSpan day) {
  final rows = [for (final stop in network.stops(route)) if (stop.node == node) stop];
  // 그날 서지 않고 지나기만 하는 옛 역(南新宿의 옛 자리)은 그날 행이 없다. 그때는 모든 행을 본다
  final open = [for (final stop in rows) if (stateOfPeriod(day, stop.period).possible) stop];
  int? best;
  for (final a in open.isEmpty ? rows : open) {
    for (final b in network.stops(route)) {
      if (b.node != to) continue;
      final gap = b.seq - a.seq;
      if (gap != 0 && (best == null || gap.abs() < best.abs())) best = gap;
    }
  }
  return best == null ? null : best < 0;
}

/// [step]으로 나가 처음 만나는, 그날 서는 다른 역. 계통이 서지 않는 자리에서 끝나면 이어지는 노선의 첫 정차역이다(白新線의 上沼垂信号場 → 新潟).
({String node, bool suspended})? _nextStop(Network network, String route, String from, _Step step, DateSpan day, Set<String> home) {
  final seen = {from};
  var at = step.to;
  var suspended = step.suspended;
  while (seen.add(at)) {
    if (!home.contains(at) && network.stopsOn(route, at, day)) return (node: at, suspended: suspended);
    final onward = [for (final next in _steps(network, route, at, day)) if (next.up == step.up && !seen.contains(next.to)) next];
    if (onward.isEmpty) break;
    final next = onward.where((next) => !next.suspended).firstOrNull ?? onward.first;
    suspended = suspended || next.suspended;
    at = next.to;
  }
  final line = network.routes[route]!.lineId;
  final joins = [
    for (final link in network.trackLinksAt(at))
      if (link.line == line && (link.route == null || link.route == route) && !link.fork && stateOfPeriod(day, link.period).possible) link,
  ];
  final reversed = {for (final link in joins) if (link.reverse) (link.otherLine, link.nextStop)};
  for (final NetTrackLink(:otherLine, :nextStop, :reverse) in joins) {
    if (reverse || nextStop == null || reversed.contains((otherLine, nextStop)) || home.contains(nextStop)) continue;
    if (network.isShown(nextStop)) return (node: nextStop, suspended: suspended);
  }
  return null;
}
