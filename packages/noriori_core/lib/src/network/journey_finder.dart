import '../date/date_rules.dart';
import '../date/date_span.dart';
import '../date/period.dart';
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

  /// 그날 이 구간 모든 칸의 주인 노선(계통의 노선). 날짜가 정해진 흐름은 그날 소속만 쓴다 (v1.0.5 그날 설계 §2.6).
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

/// 이관 이음매(같은 옛 노선의 칸이 그날 두 노선으로 나뉜 자리)에서 이어 달린 경계. [raw]는 이관일의 EDTF 꼴이다.
/// 10년·범위처럼 하루·달·해로 말할 수 없으면 null이다(날짜 없이 적음, v1.0.5 그날 설계 §2.3).
final class SeamInfo {
  const SeamInfo(this.raw);

  final String? raw;

  /// 이관 행 시작의 하한·상한에서 꼴을 되살린다. core에는 원문 EDTF가 없다.
  factory SeamInfo.of(String lo, String hi) {
    if (lo == hi) return SeamInfo(lo);
    final year = lo.substring(0, 4);
    if (lo == '$year-01-01' && hi == '$year-12-31') return SeamInfo('$year-XX-XX');
    if (lo.endsWith('-01')) {
      final month = '${lo.substring(0, 7)}-XX';
      if (DateSpan.parse(month).hi == hi) return SeamInfo(month);
    }
    return const SeamInfo(null);
  }

  @override
  bool operator ==(Object other) => other is SeamInfo && other.raw == raw;

  @override
  int get hashCode => raw.hashCode;

  @override
  String toString() => 'SeamInfo($raw)';
}

/// 길찾기 결과. 길을 찾았으면 [Journey], 못 찾았으면 [JourneyMiss]다.
sealed class JourneyResult {
  const JourneyResult();
}

final class Journey extends JourneyResult {
  const Journey(this.legs, {this.day, this.dated = false, this.seams = const [], this.detour = const []});

  final List<JourneyLeg> legs;

  /// 길을 찾은 망의 날. 입력한 날(정규화한 탑승일), 날짜 모름이면 오늘(또는 두 끝이 함께 선 마지막 날),
  /// 기준일 이전 원문이면 기준일, 그래도 길이 없어 모든 날로 넓혔으면 null이다.
  /// 경계 판정(`judgeBoundary`)이 같은 날로 정차·연결을 본다 (v1.0.5 설계 §3.2).
  final DateSpan? day;

  /// [day]가 입력한 날인가. 날짜 모름이면 거짓이다. 그때 [day]는 길을 찾을 망일 뿐이라 경계의 정차는 구조로 본다
  /// (v1.0.5 설계 §13.4).
  final bool dated;

  /// 경계마다(앞 구간 i, 뒤 구간 i + 1) 이관 이음매로 이어 달렸으면 그 정보. 비어 있으면 이음매가 없다.
  final List<SeamInfo?> seams;

  /// 날짜가 있고 그날 운휴·비시즌 칸 때문에 길이 돌아갔으면 그 칸의 노선들(그날 노선, 노선 표 순서).
  final List<String> detour;

  /// 경계 [index]의 이음매.
  SeamInfo? seamAt(int index) => index < seams.length ? seams[index] : null;

  int get meters => legs.fold(0, (sum, leg) => sum + leg.meters);

  /// 같은 구간·같은 날이면 같은 경로다. 화면이 경로를 열쇠로 경계 판정을 기억한다.
  @override
  bool operator ==(Object other) {
    if (other is! Journey ||
        other.day != day ||
        other.dated != dated ||
        other.legs.length != legs.length ||
        other.seams.length != seams.length ||
        other.detour.length != detour.length) {
      return false;
    }
    for (var i = 0; i < legs.length; i++) {
      if (other.legs[i] != legs[i]) return false;
    }
    for (var i = 0; i < seams.length; i++) {
      if (other.seams[i] != seams[i]) return false;
    }
    for (var i = 0; i < detour.length; i++) {
      if (other.detour[i] != detour[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(day, dated, Object.hashAll(legs), Object.hashAll(seams), Object.hashAll(detour));
}

/// 끝 역에서 길을 못 찾은 까닭.
enum JourneyMissReason {
  none,

  /// 그날 그 역에 서는 노선이 없다.
  noStop,

  /// 그 역의 노선이 그날 운휴·비시즌이다.
  suspended,
}

/// 길이 없다. 날짜가 있으면 끝 역마다 까닭과, 운휴 칸을 지나면 길이 나오는 노선들을 싣는다 (v1.0.5 그날 설계 §2.5).
final class JourneyMiss extends JourneyResult {
  const JourneyMiss({this.from = JourneyMissReason.none, this.to = JourneyMissReason.none, this.suspendedLines = const []});

  final JourneyMissReason from;
  final JourneyMissReason to;
  final List<String> suspendedLines;

  @override
  bool operator ==(Object other) =>
      other is JourneyMiss &&
      other.from == from &&
      other.to == to &&
      other.suspendedLines.join('\u0000') == suspendedLines.join('\u0000');

  @override
  int get hashCode => Object.hash(from, to, Object.hashAll(suspendedLines));
}

/// 힙의 한 상태. 비교 키는 (비용, 범위 끝에 안 가진 칸 수, 新幹線 칸 수, 노선 표 자리, 계통, 노드)의 전순서다 (§2.4).
final class _Step {
  const _Step(this.cost, this.stale, this.shink, this.suspended, this.rank, this.node, this.routeId, {required this.fresh});

  final int cost;
  final int stale;
  final int shink;

  /// 지나온 운휴·비시즌 칸 수. 비교 키가 아니다(운휴를 지나는 찾기의 결과가 운휴 칸을 썼는지 알려고 든다).
  final int suspended;
  final int rank;
  final String node;
  final String routeId;

  /// 이 노드에서 막 탔다(그 계통으로 아직 달리지 않음). 막 탄 상태에서는 다시 갈아타지 않는다:
  /// 길이 0인 구간이 빠지면서 그날 서지 않는 자리에서 출발·환승하는 것처럼 보이게 된다(불변식 C).
  final bool fresh;

  int compareTo(_Step other) {
    if (cost != other.cost) return cost.compareTo(other.cost);
    if (stale != other.stale) return stale.compareTo(other.stale);
    if (shink != other.shink) return shink.compareTo(other.shink);
    if (rank != other.rank) return rank.compareTo(other.rank);
    final route = routeId.compareTo(other.routeId);
    if (route != 0) return route;
    final at = node.compareTo(other.node);
    if (at != 0) return at;
    return (fresh ? 1 : 0).compareTo(other.fresh ? 1 : 0);
  }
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
      if (_items[up].compareTo(_items[at]) <= 0) break;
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
        if (left < _items.length && _items[left].compareTo(_items[least]) < 0) least = left;
        if (right < _items.length && _items[right].compareTo(_items[least]) < 0) least = right;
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
/// 길이 없으면 null이다. 까닭이 필요하면 [planJourney]를 쓴다.
Journey? findJourney(Network network, String from, String to, {DateSpan? date, required String today}) =>
    switch (planJourney(network, from, to, date: date, today: today)) {
      final Journey journey => journey,
      JourneyMiss() => null,
    };

/// 그날 소속·그날 서는 노드만으로 두 역을 잇는다 (v1.0.5 그날 설계 §2).
///
/// - 하루·범위 날짜: 그날 망. 운휴·비시즌 칸은 지나지 않고, 그 칸 때문에 돌아가면 [Journey.detour]에 적는다.
/// - 날짜 모름: 오늘 망 → 두 끝 역이 함께 선 마지막 날의 망 → 모든 날의 망. 앞의 둘은 운휴 칸도 지난다.
/// - 기준일 이전 원문: 오늘 대신 기준일 망부터 찾는다. 저장은 날짜 모름이다.
///
/// 짜임: 그날 망([_Graph], 날마다 한 번 만들고 기억), 그날 노드 상태([_Rules]), 한 망 찾기([_search])로 나눈다.
/// 경로 후보·경유역은 같은 망·같은 규칙 위에 찾기만 더 얹는다.
JourneyResult planJourney(Network network, String from, String to, {DateSpan? date, required String today}) {
  final day = network.rideDate(date);
  if (day != null) return _planDated(network, from, to, day, date);
  // 날짜 모름: 원문이 기준일보다 이르면 기준일 망, 아니면 오늘 망부터. 운휴 칸도 지난다(그날을 모르므로)
  final first = DateSpan.parse(date == null ? today : network.floorDate);
  final one = _search(network, from, to, first, date, dated: false, allowSuspended: true);
  if (one != null) return one.journey;
  final last = _lastSharedDay(network, from, to);
  if (last != null && last.compareTo(first.lo) < 0 && last.compareTo(network.floorDate) >= 0) {
    final half = _search(network, from, to, DateSpan.parse(last), date, dated: false, allowSuspended: true);
    if (half != null) return half.journey;
  }
  final all = _search(network, from, to, null, date, dated: false);
  return all?.journey ?? const JourneyMiss();
}

/// 날짜가 있는 찾기 (N4). 운휴 칸까지 넣어 먼저 찾고, 그 길이 운휴 칸을 지나지 않으면 그대로 답이다(운휴를 뺀 망은 부분 망이라
/// 같은 길이 가장 짧다). 지나면 운휴를 뺀 망에서 다시 찾아, 길이 돌아가면 우회로, 없으면 운휴로 안내한다.
JourneyResult _planDated(Network network, String from, String to, DateSpan day, DateSpan? date) {
  final around = _search(network, from, to, day, date, dated: true, allowSuspended: true);
  if (around != null && around.suspended == 0) return around.journey;
  final found = around == null ? null : _search(network, from, to, day, date, dated: true);
  if (found != null) {
    if (found.cost <= around!.cost) return found.journey;
    return found.journey.withDetour(_suspendedLines(network, around.journey, day));
  }
  return JourneyMiss(
    from: _missAt(network, from, day),
    to: _missAt(network, to, day),
    suspendedLines: around == null ? const [] : _suspendedLines(network, around.journey, day),
  );
}

extension on Journey {
  Journey withDetour(List<String> lines) => Journey(legs, day: day, dated: dated, seams: seams, detour: lines);
}

/// 운휴 칸까지 지나 찾은 길에서 그날 운휴·비시즌인 칸의 노선들. 노선 표 순서다.
List<String> _suspendedLines(Network network, Journey journey, DateSpan day) {
  final lines = <String>{};
  for (final leg in journey.legs) {
    final edges = RouteResolver(network).record(leg.routeId, leg.from, leg.to, date: day).edges;
    for (final edge in edges) {
      if (_suspendedOn(network.edgeOwned(leg.routeId, edge, day))) lines.add(leg.lineId);
    }
  }
  return lines.toList()..sort((a, b) => network.lineRankOf(a).compareTo(network.lineRankOf(b)));
}

bool _suspendedOn(Usable state) => state == Usable.suspended || state == Usable.offSeason;

/// 날짜가 있는데 길이 없을 때 끝 역의 까닭. 그날 서고 그날 탈 칸이 있는 계통이 있으면 까닭 없음,
/// 운휴·비시즌 칸뿐이면 운휴, 아니면 그날 서는 노선 없음이다.
JourneyMissReason _missAt(Network network, String node, DateSpan day) {
  final graph = _graphOf(network, day);
  var suspended = false;
  for (final n in network.stationNodes(node)) {
    for (final hop in graph.next[n] ?? const <_Hop>[]) {
      if (!network.stopsOn(hop.routeId, n, day)) continue;
      if (hop.suspended == 0) return JourneyMissReason.none;
      suspended = true;
    }
  }
  return suspended ? JourneyMissReason.suspended : JourneyMissReason.noStop;
}

/// 두 역 묶음이 함께 선(정차 행 기간 − 정차 공백) 마지막 날. 없으면 null이다 (§2.5 ①½).
String? _lastSharedDay(Network network, String from, String to) {
  final end = lastSharedEnd(_standSpans(network, from), _standSpans(network, to));
  return end == null ? null : dayBefore(end);
}

/// 역 묶음의 모든 노드·계통이 확실히 선 기간들 [처음, 끝). 정차 공백을 뺀다.
List<DaySpan> _standSpans(Network network, String node) {
  final out = <DaySpan>[];
  for (final n in network.stationNodes(node)) {
    if (!network.isShown(n)) continue;
    for (final route in network.routesAt(n)) {
      for (final stop in network.stops(route)) {
        if (stop.node != n || !stop.isStop) continue;
        var spans = <DaySpan>[(stop.period.fromHi, stop.period.toLo)];
        for (final gap in stop.gaps) {
          spans = [for (final span in spans) ...spanWithout(span, gap)];
        }
        out.addAll(spans);
      }
    }
  }
  return out;
}

// ── 그날 망 ──────────────────────────────────────────────────────────────

/// 탐색 그래프의 한 칸 이웃. [suspended]는 그날 운휴·비시즌이라 운휴를 지나는 찾기에서만 쓰는 칸(1)이다.
typedef _Hop = ({String routeId, String node, int meters, int stale, int shink, int suspended});

/// 이관 이음 칸: (X, A)에서 B로 e2를 타고 Y로 나간다.
typedef _Seam = ({String routeId, String node, int meters, int stale, int shink, int suspended, SeamInfo info});

/// 그날 망. 역 묶음과, 역마다 그날 노선 자신이 가진 칸으로 지나는 계통의 이웃, 이관 이음 칸이다.
/// 운휴·비시즌 칸도 표시를 달아 함께 든다. 한 망으로 운휴를 지나는 찾기와 빼는 찾기를 모두 한다.
final class _Graph {
  _Graph(this.members, this.next, this.seams);

  /// 묶음 → 그 묶음의 노드.
  final Map<String, List<String>> members;

  /// 노드 → (계통, 건너편 노드, 거리, …). 그 방향으로 갈 수 있는 것만 든다.
  final Map<String, List<_Hop>> next;

  /// `노드\u0000계통` → 그 자리에서 이어 달릴 이음 칸.
  final Map<String, List<_Seam>> seams;
}

/// 선로망마다 최근에 쓴 날의 그래프. 세션 안에서 선로망은 바뀌지 않으므로 같은 날이면 다시 만들지 않는다.
/// 찾기 한 번이 전 계통의 칸을 훑지 않게 한다 (9회차 4차 점검 R4B-24).
final _graphs = Expando<Map<String, _Graph>>('journey graphs');

/// 기억해 두는 날 수. 날짜 모름 찾기가 오늘·두 끝이 함께 선 마지막 날·「모든 날」을 쓴다.
const _graphsKept = 6;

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
  final graph = _build(network, day);
  kept[key] = graph;
  while (kept.length > _graphsKept) {
    kept.remove(kept.keys.first);
  }
  return graph;
}

_Graph _build(Network network, DateSpan? day) {
  final groups = network.data.nodeGroups;
  final members = <String, List<String>>{};
  for (final MapEntry(:key, :value) in groups.entries) {
    (members[value] ??= []).add(key);
  }
  final shinkansen = network.data.shinkansenLines;
  // 범위 날짜에서 범위 끝에 자기 노선이 갖지 않는 칸은 1이다. 같은 비용이면 늦은 주인의 계통을 고른다
  final end = day == null || day.isDay ? null : DateSpan.parse(day.hi);
  int staleOf(String route, String edge) {
    if (end == null) return 0;
    final line = network.routes[route]!.lineId;
    return network.attrsOf(edge, line).any((attr) => stateOfPeriod(end, attr.period) == PeriodState.yes) ? 0 : 1;
  }

  final next = <String, List<_Hop>>{};
  for (final route in network.routes.keys) {
    final oneWay = network.hasOneWay(route);
    final shink = shinkansen.contains(network.routes[route]!.lineId) ? 1 : 0;
    for (final hop in network.hops(route)) {
      final state = network.edgeOwned(route, hop.edge, day);
      final suspended = _suspendedOn(state) ? 1 : 0;
      if (!state.ridable && suspended == 0) continue;
      final meters = network.edges[hop.edge]!.meters;
      final stale = staleOf(route, hop.edge);
      // 한 방향 칸은 그 방향으로만 잇는다. 양쪽으로 이으면 거꾸로 지나는 길이 가장 짧을 때 그 길을 고르고,
      // 구간 확인에서 떨어져 다른 길이 있어도 「경로 없음」이 된다
      if (!oneWay || network.passable(route, hop.edge, hop.a, hop.b, day)) {
        (next[hop.a] ??= []).add((routeId: route, node: hop.b, meters: meters, stale: stale, shink: shink, suspended: suspended));
      }
      if (!oneWay || network.passable(route, hop.edge, hop.b, hop.a, day)) {
        (next[hop.b] ??= []).add((routeId: route, node: hop.a, meters: meters, stale: stale, shink: shink, suspended: suspended));
      }
    }
  }
  final seams = day == null ? const <String, List<_Seam>>{} : _seamsOf(network, day, staleOf);
  return _Graph(members, next, seams);
}

/// 이관 이음 칸 (§2.3). 사슬 관용으로 그날 지나는 옛 계통 R의 이웃한 두 칸이 노드 X에서 만나고 그날 두 칸의 주인이
/// 다르면, 앞 칸 주인의 계통 A에서 뒤 칸 주인의 계통 B로 X에서 환승 무게 없이 이어 달린다. e2를 실제로 타고 나갈 때만이다.
Map<String, List<_Seam>> _seamsOf(Network network, DateSpan day, int Function(String route, String edge) staleOf) {
  final out = <String, List<_Seam>>{};
  final seen = <String>{};
  final shinkansen = network.data.shinkansenLines;
  bool runs(Usable state) => state.ridable || _suspendedOn(state);
  for (final route in network.routes.values) {
    final at = <String, List<RouteHop>>{};
    for (final hop in network.hops(route.id)) {
      if (!runs(network.edgeUsable(route.id, hop.edge, day))) continue;
      (at[hop.a] ??= []).add(hop);
      (at[hop.b] ??= []).add(hop);
    }
    for (final MapEntry(key: x, value: hops) in at.entries) {
      if (hops.length < 2) continue;
      for (final h1 in hops) {
        for (final h2 in hops) {
          if (h1.edge == h2.edge) continue;
          final o1 = network.ownerOn(h1.edge, day, lineId: route.lineId);
          final o2 = network.ownerOn(h2.edge, day, lineId: route.lineId);
          if (o1 == null || o2 == null || o1 == o2) continue;
          // 앞날의 사슬로 과거에 소급하지 않는다: 두 칸 모두 R의 노선이 그날 가졌거나 그 전에 넘겨준 칸이어야 한다 (N1)
          bool handed(String edge) =>
              network.ownerOn(edge, day, lineId: route.lineId) == route.lineId ||
              network.attrsOf(edge, route.lineId).any((attr) => stateOfPeriod(day, attr.period) == PeriodState.after);
          if (!handed(h1.edge) || !handed(h2.edge)) continue;
          final y = h2.a == x ? h2.b : h2.a;
          final info = _seamDate(network, h1.edge, h2.edge, route.lineId, day);
          for (final a in network.routesOfEdge(h1.edge)) {
            if (network.routes[a]!.lineId != o1 || !runs(network.edgeOwned(a, h1.edge, day))) continue;
            for (final b in network.routesOfEdge(h2.edge)) {
              if (network.routes[b]!.lineId != o2) continue;
              final state = network.edgeOwned(b, h2.edge, day);
              if (!runs(state)) continue;
              if (network.hasOneWay(b) && !network.passable(b, h2.edge, x, y, day)) continue;
              if (!seen.add('$x\u0000$a\u0000$b\u0000$y')) continue;
              (out['$x\u0000$a'] ??= []).add((
                routeId: b,
                node: y,
                meters: network.edges[h2.edge]!.meters,
                stale: staleOf(b, h2.edge),
                shink: shinkansen.contains(o2) ? 1 : 0,
                suspended: _suspendedOn(state) ? 1 : 0,
                info: info,
              ));
            }
          }
        }
      }
    }
  }
  return out;
}

/// 이음매의 이관일 (N3): 두 칸 가운데 R의 노선에서 넘어간 칸의 주인 행 시작. 같은 노선의 회사 행 쪼개짐(国鉄→JR)은
/// 거슬러 올라가 건너뛴다. 둘 다 넘어갔으면 늦은 쪽이다.
SeamInfo _seamDate(Network network, String e1, String e2, String line, DateSpan day) {
  (String, String)? handover(String edge) {
    var current = network.ownerRowOn(edge, day, lineId: line);
    if (current == null || current.lineId == line) return null;
    for (var guard = 0; guard < 64; guard++) {
      final now = current!;
      final previous = network.attrsOfEdge(edge).where((row) =>
          row.lineId == now.lineId && row.lineageId == now.lineageId && row.period.toLo == now.period.fromLo && row != now);
      if (previous.isEmpty) break;
      current = previous.first;
    }
    return (current!.period.fromLo, current.period.fromHi);
  }

  final one = handover(e1);
  final two = handover(e2);
  final pick = one == null ? two : (two == null || one.$1.compareTo(two.$1) >= 0 ? one : two);
  return pick == null ? const SeamInfo(null) : SeamInfo.of(pick.$1, pick.$2);
}

// ── 그날 노드 상태 ───────────────────────────────────────────────────────

/// 한 찾기의 노드 상태 판정 (§2.2). 같은 판정을 여러 번 묻지 않게 기억한다.
final class _Rules {
  _Rules(this.network, this.day);

  final Network network;
  final DateSpan? day;
  final _standing = <String, bool>{};
  final _idling = <String, bool>{};

  /// 출발·도착·도보 환승의 두 끝: 그날 그 계통이 그 노드에 서서 타고 내릴 수 있다.
  bool stands(String route, String node) =>
      _standing.putIfAbsent('$node\u0000$route', () => network.stopsOn(route, node, day));

  /// 정차 행은 그날 기간 안인데 서지 않는다(정차 공백). 그 자리에서는 갈아타지 않는다.
  bool idle(String route, String node) =>
      _idling.putIfAbsent('$node\u0000$route', () => !stands(route, node) && !network.passesOn(route, node, day));

  /// 다른 노드로 걸어 갈아타면 두 끝 모두 서야 하고, 같은 노드면 둘 다 정차 공백이 아니어야 한다.
  bool canChange(String x, String a, String y, String b) => x != y ? stands(a, x) && stands(b, y) : !idle(a, x) && !idle(b, x);
}

// ── 한 망 찾기 ───────────────────────────────────────────────────────────

/// 갈아타기 한 번을 이만큼의 거리로 친다. 조금 돌더라도 환승이 적은 길을 고른다.
const _transferMeters = 3000;

/// 경로 단위로 누적되는 비교 키 (§2.4). 앞에서부터 사전식으로 본다.
typedef _Cost = (int meters, int stale, int shink);

bool _better(_Cost cost, _Cost? held) {
  if (held == null) return true;
  if (cost.$1 != held.$1) return cost.$1 < held.$1;
  if (cost.$2 != held.$2) return cost.$2 < held.$2;
  return cost.$3 < held.$3;
}

/// 찾은 길과 그 비용, 지난 운휴·비시즌 칸 수.
typedef _Found = ({Journey journey, int cost, int suspended});

/// 한 망에서 찾는다. [day]가 null이면 모든 날의 망이다. [allowSuspended]면 운휴·비시즌 칸도 지난다.
_Found? _search(
  Network network,
  String from,
  String to,
  DateSpan? day,
  DateSpan? date, {
  required bool dated,
  bool allowSuspended = false,
}) {
  final groups = network.data.nodeGroups;
  final graph = _graphOf(network, day);
  final next = graph.next;
  final rules = _Rules(network, day);
  List<String> sameStation(String node) => graph.members[groups[node]] ?? [node];
  final goal = sameStation(to).toSet();
  String key(String node, String route) => '$node\u0000$route';
  String state(String node, String route, bool fresh) => '$node\u0000$route\u0000${fresh ? 1 : 0}';
  bool usable(int suspended) => allowSuspended || suspended == 0;

  final best = <String, _Cost>{};
  final back = <String, ({String node, String route, bool fresh, SeamInfo? seam})>{};
  final heap = _Heap();
  final boarded = <String>{};
  int rankOf(String route) => network.lineRankOf(network.routes[route]!.lineId);
  for (final node in sameStation(from)) {
    for (final hop in next[node] ?? const <_Hop>[]) {
      final at = state(node, hop.routeId, true);
      if (best.containsKey(at) || !usable(hop.suspended) || !rules.stands(hop.routeId, node)) continue;
      best[at] = (0, 0, 0);
      heap.add(_Step(0, 0, 0, 0, rankOf(hop.routeId), node, hop.routeId, fresh: true));
    }
  }
  _Step? arrived;
  while (!heap.isEmpty) {
    final step = heap.take();
    if (_better(best[state(step.node, step.routeId, step.fresh)]!, (step.cost, step.stale, step.shink))) continue;
    if (step.fresh) boarded.add(key(step.node, step.routeId));
    if (!step.fresh && goal.contains(step.node) && rules.stands(step.routeId, step.node)) {
      arrived = step;
      break;
    }
    void go(String node, String route, _Cost cost, int suspended, SeamInfo? seam, {bool fresh = false}) {
      final at = state(node, route, fresh);
      // 탄 자리로 같은 계통을 타고 되돌아오지 않는다. 되돌아온 구간은 길이 0이라 빠지고, 그날 서지 않는 자리에서
      // 갈아탄 것처럼 보이게 된다(1960 佃: 土讃線으로 나갔다 돌아와 徳島線)
      if (!fresh && boarded.contains(key(node, route))) return;
      if (!_better(cost, best[at])) return;
      best[at] = cost;
      back[at] = (node: step.node, route: step.routeId, fresh: step.fresh, seam: seam);
      heap.add(_Step(cost.$1, cost.$2, cost.$3, step.suspended + suspended, rankOf(route), node, route, fresh: fresh));
    }

    for (final hop in next[step.node] ?? const <_Hop>[]) {
      if (hop.routeId != step.routeId || !usable(hop.suspended)) continue;
      go(hop.node, hop.routeId, (step.cost + hop.meters, step.stale + hop.stale, step.shink + hop.shink), hop.suspended, null);
    }
    // 막 탄 상태에서는 다시 갈아타지 않는다: 길이 0인 구간이 빠지면서 그날 서지 않는 자리에서 출발·환승하는 것처럼 보인다
    if (step.fresh) continue;
    // 이관 이음매에서 이어 달린다. 환승 무게 없이 뒤 칸을 실제로 타고 나갈 때만이다
    for (final seam in graph.seams[key(step.node, step.routeId)] ?? const <_Seam>[]) {
      if (!usable(seam.suspended) || rules.idle(step.routeId, step.node) || rules.idle(seam.routeId, step.node)) continue;
      go(seam.node, seam.routeId, (step.cost + seam.meters, step.stale + seam.stale, step.shink + seam.shink), seam.suspended,
          seam.info);
    }
    // 같은 역의 다른 계통으로 갈아탄다
    for (final node in sameStation(step.node)) {
      for (final hop in next[node] ?? const <_Hop>[]) {
        if (hop.routeId == step.routeId || !rules.canChange(step.node, step.routeId, node, hop.routeId)) continue;
        go(node, hop.routeId, (step.cost + _transferMeters, step.stale, step.shink), 0, null, fresh: true);
      }
    }
  }
  if (arrived == null) return null;
  final journey = _journeyOf(network, arrived, back, (node, route, fresh) => state(node, route, fresh), day, date, dated: dated);
  return journey == null ? null : (journey: journey, cost: arrived.cost, suspended: arrived.suspended);
}

/// 되짚어 구간을 만든다. 이음 칸으로 온 상태는 뒤 계통 구간이 이음매에서 시작하게 (X, B)를 끼운다.
Journey? _journeyOf(
  Network network,
  _Step arrived,
  Map<String, ({String node, String route, bool fresh, SeamInfo? seam})> back,
  String Function(String node, String route, bool fresh) state,
  DateSpan? day,
  DateSpan? date, {
  required bool dated,
}) {
  final path = <({String node, String route, SeamInfo? seam})>[(node: arrived.node, route: arrived.routeId, seam: null)];
  var current = state(arrived.node, arrived.routeId, arrived.fresh);
  var currentRoute = arrived.routeId;
  for (var before = back[current]; before != null; before = back[current]) {
    if (before.seam != null) path.add((node: before.node, route: currentRoute, seam: before.seam));
    path.add((node: before.node, route: before.route, seam: null));
    current = state(before.node, before.route, before.fresh);
    currentRoute = before.route;
  }
  final ordered = path.reversed.toList();
  final legs = <JourneyLeg>[];
  final seams = <SeamInfo?>[];
  var start = 0;
  for (var at = 1; at <= ordered.length; at++) {
    if (at < ordered.length && ordered[at].route == ordered[start].route) continue;
    final route = ordered[start].route;
    final a = ordered[start].node;
    final b = ordered[at - 1].node;
    final seam = ordered[start].seam;
    start = at;
    if (a == b) continue;
    final walked = RouteResolver(network).record(route, a, b, date: date ?? day);
    if (!walked.saved && walked.status != ResolveStatus.needsInput) return null;
    if (legs.isNotEmpty) seams.add(seam);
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
  if (legs.isEmpty) return null;
  return Journey(legs, day: day, dated: dated, seams: seams.any((seam) => seam != null) ? seams : const []);
}

/// 그날 망의 이관 이음 칸 목록(이음 노드, 앞 계통, 뒤 계통, 이관일 꼴). 시험·점검이 이음매 전수를 본다.
List<({String node, String fromRoute, String toRoute, String? raw})> debugJourneySeams(Network network, DateSpan day) => [
      for (final MapEntry(:key, :value) in _graphOf(network, day).seams.entries)
        for (final seam in value)
          (node: key.split('\u0000').first, fromRoute: key.split('\u0000').last, toRoute: seam.routeId, raw: seam.info.raw),
    ];
