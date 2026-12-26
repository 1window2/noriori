import '../date/date_span.dart';
import '../date/period.dart';
import 'network.dart';
import 'network_data.dart';
import 'service_splitter.dart';

// 역 상세의 역명판 띠(이웃 역)에 놓는 값. 노선의 띠는 그 노선의 그날 역 차례, 운행 계통의 띠는 그 계통이 서는 역만 본다.
// 왼쪽은 노선 상세의 위쪽(기점 쪽), 오른쪽은 아래쪽(종점 쪽)이다. 끝 역이면 그쪽이 없다.

/// 띠의 한쪽.
final class TrackSide {
  const TrackSide({required this.node, this.suspended = false, this.others = const []});

  /// 곧은 선 끝에 이름을 적을 이웃 역(본선 쪽).
  final String node;

  /// 그쪽 선로가 그날 운휴·비시즌이다.
  final bool suspended;

  /// 같은 쪽으로 갈라진 다른 이웃 역. 본선 쪽 계통이 앞이고, 늘 같은 차례다.
  final List<TrackBranch> others;

  int get extraCount => others.length;

  /// 이 역에서 선로가 갈라진다.
  bool get isForked => others.isNotEmpty;

  @override
  String toString() => 'TrackSide($node${suspended ? ' suspended' : ''}${[for (final other in others) ' +$other'].join()})';
}

/// 갈라진 선로 하나: 이웃 역과, 그쪽 선로가 그날 운휴·비시즌인가.
final class TrackBranch {
  const TrackBranch(this.node, {this.suspended = false});

  final String node;
  final bool suspended;

  @override
  String toString() => '$node${suspended ? ' suspended' : ''}';
}

/// 역명판 띠 하나.
final class StationTrack {
  const StationTrack({this.before, this.after});

  static const none = StationTrack();

  final TrackSide? before;
  final TrackSide? after;

  bool get isEmpty => before == null && after == null;

  /// 어느 쪽이든 선로가 갈라진다.
  bool get isForked => (before?.isForked ?? false) || (after?.isForked ?? false);

  @override
  String toString() => 'StationTrack($before | $after)';
}

/// 법적 노선 [lineId]의 띠. [nodes]는 이 역의 노드, [day]는 그날(폐선이면 그 역에서 마지막으로 다닌 날)이다.
StationTrack lineTrack(Network network, Set<String> nodes, String lineId, DateSpan day) {
  final sides = _Sides(network);
  for (final route in network.routesOfLineMainFirst(lineId)) {
    for (final node in nodes) {
      if (!network.stopsOn(route, node, day)) continue;
      final found = [
        for (final step in _steps(network, route, node, day))
          if (_nextStop(network, route, node, step, day, nodes) case final next?) (node: next.node, suspended: next.suspended, before: step.up),
      ];
      // 옛 선로를 적은 계통은 순번이 본선과 거꾸로일 수 있다(外房線의 옛 蘇我–千葉). 이미 놓은 이웃 역에 방향을 맞춘다: 한 역이 양쪽에 나오지 않는다
      var agree = 0, against = 0;
      for (final next in found) {
        final held = sides.of(next.node);
        if (held != null) held == next.before ? agree++ : against++;
      }
      for (final next in found) {
        sides.add(next.node, before: next.before != against > agree, suspended: next.suspended);
      }
    }
  }
  return sides.build();
}

/// 운행 계통 [serviceId]의 띠: 그 계통이 서는 이웃 역이다. [lineId]를 주면 그 노선의 역 차례에 맞춰 노선의 띠와 방향이 같다.
///
/// 계통은 한 역을 두 번 지날 수 있다: 갔다가 같은 길로 돌아오는 노면 전차(富山港線), 가지로 들어갔다 나오는 계통(福井城址大名町), 고리의 어귀(南堀端).
/// 돌아오는 길의 이웃은 앞뒤가 뒤바뀌어 나오므로 이웃 역마다 한쪽만 정한다. 한 역이 양쪽에 나오지 않는다.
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
  bool here(ServiceStop stop) => nodes.contains(stop.node) || (stop.onward != null && nodes.contains(stop.onward));

  /// 이 역의 [at]와 이웃 [to] 사이를 달리는 계통 [route]가 그 노선의 것이면, 이웃이 기점 쪽인가. 모르면 null이다.
  bool? upward(String route, String at, Iterable<String> to) => lineId == null || loop || network.routes[route]?.lineId != lineId
      ? null
      : [for (final node in to) ?_towardsStart(network, route, at, node, day)].firstOrNull;
  final visits = <({String? last, String? next, bool? lastUp, bool? nextUp})>[];
  for (final (at, stop) in halts.indexed) {
    if (!here(stop)) continue;
    var last = at == 0 ? (loop ? halts.last : null) : halts[at - 1];
    var next = at + 1 == halts.length ? (loop ? halts.first : null) : halts[at + 1];
    if (last != null && here(last)) last = null;
    if (next != null && here(next)) next = null;
    if (last == null && next == null) continue;
    visits.add((
      last: last?.node,
      next: next?.node,
      lastUp: last == null ? null : upward(stop.route, stop.node, [last.node, ?last.onward]),
      nextUp: next == null ? null : upward(next.route, stop.onward ?? stop.node, [next.node]),
    ));
  }
  final sides = _Sides(network);
  // 노선의 역 차례로 쪽을 아는 이웃을 먼저 정한다. 나머지는 같은 때 지난 맞은편 이웃의 반대쪽이고, 그것도 모르면 온 쪽이 왼쪽이다
  final up = <String, bool>{};
  void settle(String node, bool side) => up.putIfAbsent(network.groupOf(node), () => side);
  for (final visit in visits) {
    if ((visit.last, visit.lastUp) case (final node?, final side?)) settle(node, side);
    if ((visit.next, visit.nextUp) case (final node?, final side?)) settle(node, side);
  }
  for (final (:last, :next, lastUp: _, nextUp: _) in visits) {
    final known = last == null ? null : up[network.groupOf(last)];
    final other = next == null ? null : up[network.groupOf(next)];
    if (last != null) settle(last, known ?? (other == null ? true : !other));
    if (next != null) settle(next, other ?? (last != null && !up[network.groupOf(last)]!));
  }
  // 한 번만 지나는 역의 두 이웃이 노선에서는 같은 쪽이어도(가지에서 나와 본선으로 되돌아 나감) 이 계통에는 앞뒤 역이다
  if (visits.length == 1) {
    if (visits.single case (:final last?, :final next?, lastUp: _, nextUp: _) 
        when !network.sameStation(last, next) && up[network.groupOf(last)] == up[network.groupOf(next)]) {
      up[network.groupOf(last)] = true;
      up[network.groupOf(next)] = false;
    }
  }
  for (final visit in visits) {
    for (final node in [?visit.last, ?visit.next]) {
      sides.add(node, before: up[network.groupOf(node)]!);
    }
  }
  return sides.build();
}

/// 띠의 두 쪽을 모은다. 역 묶음 하나는 처음 놓은 쪽에만 있다.
final class _Sides {
  _Sides(this.network);

  final Network network;

  /// 역 묶음 → (노드, 쪽, 운휴). 먼저 넣은 것(본선)이 앞이다.
  final _found = <String, ({String node, bool before, bool suspended})>{};

  /// [node]의 역이 이미 놓인 쪽. 없으면 null이다.
  bool? of(String node) => _found[network.groupOf(node)]?.before;

  void add(String node, {required bool before, bool suspended = false}) {
    final group = network.groupOf(node);
    final held = _found[group];
    if (held == null) {
      _found[group] = (node: node, before: before, suspended: suspended);
    } else if (held.suspended && !suspended) {
      _found[group] = (node: held.node, before: held.before, suspended: false);
    }
  }

  TrackSide? _side(bool before) {
    final found = [for (final item in _found.values) if (item.before == before) item];
    // 다니는 쪽이 하나라도 있으면 그 역이 곧은 선이다
    final first = found.where((item) => !item.suspended).firstOrNull ?? found.firstOrNull;
    if (first == null) return null;
    return TrackSide(
      node: first.node,
      suspended: first.suspended,
      others: [for (final item in found) if (item != first) TrackBranch(item.node, suspended: item.suspended)],
    );
  }

  StationTrack build() => StationTrack(before: _side(true), after: _side(false));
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
