import '../date/date_span.dart';
import '../records/derived.dart';
import 'network.dart';
import 'route_resolver.dart';

/// 경로의 한 구간. 한 계통 위를 달린다.
final class JourneyLeg {
  const JourneyLeg({
    required this.lineId,
    required this.routeId,
    required this.from,
    required this.to,
    required this.meters,
  });

  final String lineId;
  final String routeId;
  final String from;
  final String to;
  final int meters;

  @override
  bool operator ==(Object other) =>
      other is JourneyLeg &&
      other.lineId == lineId &&
      other.routeId == routeId &&
      other.from == from &&
      other.to == to &&
      other.meters == meters;

  @override
  int get hashCode => Object.hash(lineId, routeId, from, to, meters);
}

final class Journey {
  const Journey(this.legs, {this.day, this.dated = false});

  final List<JourneyLeg> legs;

  /// 길을 찾은 망의 날. 입력한 날(정규화한 탑승일), 날짜 모름이면 오늘, 오늘 길이 없어 모든 날로 넓혔으면 null이다.
  /// 경계 판정(`judgeBoundary`)이 같은 날로 정차·연결을 본다 (v1.0.5 설계 §3.2).
  final DateSpan? day;

  /// [day]가 입력한 날인가. 날짜 모름이면 거짓이다. 그때 오늘은 길을 찾을 망일 뿐이라 경계의 정차는 구조로 본다
  /// (v1.0.5 설계 §13.4).
  final bool dated;

  int get meters => legs.fold(0, (sum, leg) => sum + leg.meters);

  /// 같은 구간·같은 날이면 같은 경로다. 화면이 경로를 열쇠로 경계 판정을 기억한다.
  @override
  bool operator ==(Object other) {
    if (other is! Journey || other.day != day || other.dated != dated || other.legs.length != legs.length) return false;
    for (var i = 0; i < legs.length; i++) {
      if (other.legs[i] != legs[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(day, dated, Object.hashAll(legs));
}

/// 갈아타기 한 번을 이만큼의 거리로 친다. 조금 돌더라도 환승이 적은 길을 고른다.
const _transferMeters = 3000;

final class _Step {
  const _Step(this.cost, this.node, this.routeId);

  final int cost;
  final String node;
  final String routeId;
}

/// 최소 힙. core는 패키지를 쓰지 않는다.
final class _Heap {
  final _items = <_Step>[];

  bool get isEmpty => _items.isEmpty;

  void add(_Step step) {
    _items.add(step);
    var at = _items.length - 1;
    while (at > 0) {
      final up = (at - 1) ~/ 2;
      if (_items[up].cost <= _items[at].cost) break;
      final held = _items[up];
      _items[up] = _items[at];
      _items[at] = held;
      at = up;
    }
  }

  _Step take() {
    final top = _items.first;
    final last = _items.removeLast();
    if (_items.isNotEmpty) {
      _items[0] = last;
      var at = 0;
      while (true) {
        final left = at * 2 + 1;
        final right = left + 1;
        var least = at;
        if (left < _items.length && _items[left].cost < _items[least].cost) least = left;
        if (right < _items.length && _items[right].cost < _items[least].cost) least = right;
        if (least == at) break;
        final held = _items[least];
        _items[least] = _items[at];
        _items[at] = held;
        at = least;
      }
    }
    return top;
  }
}

/// 노선을 넘어 두 역을 잇는다. 시각표는 보지 않는다. 기록을 한 번에 넣기 위한 길찾기다 (DESIGN §6.1).
///
/// 저장은 노선마다 한 건이고 여정으로 묶는다.
///
/// 날짜를 모르면 [today]의 망에서 먼저 찾고 없을 때만 폐선까지 넓힌다.
Journey? findJourney(Network network, String from, String to, {DateSpan? date, required String today}) {
  final day = network.rideDate(date);
  if (day != null) return _search(network, from, to, day, date);
  return _search(network, from, to, DateSpan.parse(today), date) ?? _search(network, from, to, null, date);
}

/// 탐색 그래프. 역 묶음과, 역마다 지나는 계통의 이웃이다.
final class _Graph {
  _Graph(this.members, this.next);

  /// 묶음 → 그 묶음의 노드.
  final Map<String, List<String>> members;

  /// 노드 → (계통, 건너편 노드, 거리). 그 방향으로 갈 수 있는 것만 든다.
  final Map<String, List<(String routeId, String node, int meters)>> next;
}

/// 선로망마다 최근에 쓴 날의 그래프. 세션 안에서 선로망은 바뀌지 않으므로 같은 날이면 다시 만들지 않는다.
/// 찾기 한 번이 전 계통의 칸을 훑지 않게 한다 (9회차 4차 점검 R4B-24).
final _graphs = Expando<Map<String, _Graph>>('journey graphs');

/// 기억해 두는 날 수. 날짜 모름 찾기가 오늘과 「모든 날」 둘을 쓴다.
const _graphsKept = 4;

/// 그래프를 새로 만든 횟수. 기억이 듣는지 시험이 본다.
int debugJourneyGraphBuilds = 0;

_Graph _graphOf(Network network, DateSpan? day) {
  final kept = _graphs[network] ??= {};
  final key = day == null ? '' : '${day.lo}\u0000${day.hi}';
  final found = kept.remove(key);
  if (found != null) {
    // 방금 쓴 것을 맨 뒤로 옮긴다
    kept[key] = found;
    return found;
  }
  debugJourneyGraphBuilds++;
  final groups = network.data.nodeGroups;
  final members = <String, List<String>>{};
  for (final MapEntry(:key, :value) in groups.entries) {
    (members[value] ??= []).add(key);
  }
  final next = <String, List<(String routeId, String node, int meters)>>{};
  for (final route in network.routes.keys) {
    final oneWay = network.hasOneWay(route);
    for (final hop in network.hops(route)) {
      final state = network.edgeUsable(route, hop.edge, day);
      if (state != Usable.ok && state != Usable.maybe) continue;
      final meters = network.edges[hop.edge]!.meters;
      // 한 방향 칸은 그 방향으로만 잇는다. 양쪽으로 이으면 거꾸로 지나는 길이 가장 짧을 때 그 길을 고르고,
      // 구간 확인에서 떨어져 다른 길이 있어도 「경로 없음」이 된다
      if (!oneWay || network.passable(route, hop.edge, hop.a, hop.b, day)) {
        (next[hop.a] ??= []).add((route, hop.b, meters));
      }
      if (!oneWay || network.passable(route, hop.edge, hop.b, hop.a, day)) {
        (next[hop.b] ??= []).add((route, hop.a, meters));
      }
    }
  }
  final graph = _Graph(members, next);
  kept[key] = graph;
  while (kept.length > _graphsKept) {
    kept.remove(kept.keys.first);
  }
  return graph;
}

Journey? _search(Network network, String from, String to, DateSpan? day, DateSpan? date) {
  final groups = network.data.nodeGroups;
  final graph = _graphOf(network, day);
  final next = graph.next;
  List<String> sameStation(String node) => graph.members[groups[node]] ?? [node];
  final goal = sameStation(to).toSet();
  String key(String node, String route) => '$node\u0000$route';
  final best = <String, int>{};
  final back = <String, (String node, String route)>{};
  final heap = _Heap();
  for (final node in sameStation(from)) {
    for (final (route, _, _) in next[node] ?? const <(String, String, int)>[]) {
      final at = key(node, route);
      if (best.containsKey(at)) continue;
      best[at] = 0;
      heap.add(_Step(0, node, route));
    }
  }
  _Step? arrived;
  while (!heap.isEmpty) {
    final step = heap.take();
    if (step.cost > (best[key(step.node, step.routeId)] ?? 0)) continue;
    if (goal.contains(step.node)) {
      arrived = step;
      break;
    }
    void go(String node, String route, int cost) {
      final at = key(node, route);
      if (cost >= (best[at] ?? 1 << 62)) return;
      best[at] = cost;
      back[at] = (step.node, step.routeId);
      heap.add(_Step(cost, node, route));
    }

    for (final (route, node, meters) in next[step.node] ?? const <(String, String, int)>[]) {
      if (route == step.routeId) go(node, route, step.cost + meters);
    }
    // 같은 역의 다른 계통으로 갈아탄다
    for (final node in sameStation(step.node)) {
      for (final (route, _, _) in next[node] ?? const <(String, String, int)>[]) {
        if (route != step.routeId) go(node, route, step.cost + _transferMeters);
      }
    }
  }
  if (arrived == null) return null;
  final path = <(String, String)>[(arrived.node, arrived.routeId)];
  for (var before = back[key(arrived.node, arrived.routeId)];
      before != null;
      before = back[key(before.$1, before.$2)]) {
    path.add(before);
  }
  final legs = <JourneyLeg>[];
  final ordered = path.reversed.toList();
  var start = 0;
  for (var at = 1; at <= ordered.length; at++) {
    if (at < ordered.length && ordered[at].$2 == ordered[start].$2) continue;
    final route = ordered[start].$2;
    final a = ordered[start].$1;
    final b = ordered[at - 1].$1;
    start = at;
    if (a == b) continue;
    final walked = RouteResolver(network).record(route, a, b, date: date ?? day);
    if (!walked.saved && walked.status != ResolveStatus.needsInput) return null;
    legs.add(
      JourneyLeg(
        lineId: network.routes[route]!.lineId,
        routeId: route,
        from: a,
        to: b,
        meters: walked.meters ?? 0,
      ),
    );
  }
  return legs.isEmpty ? null : Journey(legs, day: day, dated: network.rideDate(date) != null);
}
