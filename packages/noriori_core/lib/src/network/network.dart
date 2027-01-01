import 'dart:collection';

import '../date/date_rules.dart';
import '../date/date_span.dart';
import '../date/period.dart';
import 'network_data.dart';
import 'station_number.dart';

/// [offSeason]: 계절 운행 노선의 비시즌(해마다 정한 기간 밖). 폐지도 운휴도 아니고 그날 탈 수 없다 (사용자 결정 2026-11-24)
enum LifeState { open, suspended, maybeOpen, maybeSuspended, closed, before, unknown, offSeason }

/// 이 계통으로 그날 탈 수 있는 구간인가.
enum Usable {
  ok,
  maybe,
  suspended,

  /// 계절 운행 노선의 비시즌이라 그날은 다니지 않는다.
  offSeason,
  no;

  /// 경로를 찾을 때 지나갈 수 있다. 애매한 구간도 지난다.
  bool get ridable => this == ok || this == maybe;
}

/// 다른 역까지 걷는 빠르기. 부동산 광고 규약(不動産の表示に関する公正競争規約 施行規則)의 「道路距離80メートルにつき1分間」, 1분 미만은 올림과 같다.
/// 거리는 두 역 좌표의 직선거리다. 도는 길과 개찰구·계단은 환승 한 번의 시간에 든다. 도보환승은 이것으로 재지 않고 자료에 적힌 시간을 쓴다.
const walkMetersPerMinute = 80;

/// 계통 안의 구간 하나. 순번은 역 순번과 다를 수 있어 그래프로 다룬다 (ARCHITECTURE §3.5).
final class RouteHop {
  const RouteHop(this.seq, this.edge, this.a, this.b);

  final int seq;
  final String edge;
  final String a;
  final String b;
}

/// 끝이 없는 정차 공백(재개 미정의 정차 운휴, 陸羽西線 羽前前波 2022~). 그 날(날짜를 모르면 지금) 운휴 중이면 그 공백이다.
/// 노선 운휴와 같게 「운휴」다. 앞뒤 칸이 운행 중인지는 칸 수명(edge_life)이 따로 안다 (사용자 결정 2026-11-16)
NetPeriod? openStopGap(DateSpan? date, NetStop stop) {
  for (final gap in stop.gaps) {
    // 끝 없는 공백은 끝이 ongoing(가장 늦은 날)이다
    if (gap.ended) continue;
    // 공백이 시작될 때(범위면 이른 쪽) 그 노드가 승객 미취급 정식 역(staff 구간, node_identity staff_only)이면 운휴가 아니라 그 역의 본래 모습이다.
    // 해마다 잠깐 여는 임시 개방 역(黒部峡谷 猫又·笹平)의 마지막 개방 뒤 공백이 날짜 모름 화면에서 「운휴 2026~」로 보였다 (5회차 2026-11-24)
    if (stop.selectSpans.any((span) => span.style.startsWith('staff') && stateOnDay(gap.fromLo, span.period) == PeriodState.yes)) continue;
    if (date == null || stateOfPeriod(date, gap) == PeriodState.yes) return gap;
  }
  return null;
}

/// 그 날짜 범위 전체가 정차 기간 사이 서지 않은 때에 드는가. 걸치기만 하면 거짓이다.
bool inStopGap(DateSpan date, NetStop stop) => stopGapOn(date, stop) != null;

/// 그 날짜 범위 전체가 드는 정차 공백.
NetPeriod? stopGapOn(DateSpan date, NetStop stop) {
  for (final gap in stop.gaps) {
    if (stateOfPeriod(date, gap) == PeriodState.yes) return gap;
  }
  return null;
}

/// 판 하나의 선로망. 저장과 재해석이 같은 값을 본다.
final class Network {
  Network(this.data) {
    for (final route in data.routes) {
      routes[route.id] = route;
      (_lineRoutes[route.lineId] ??= []).add(route.id);
    }
    for (final edge in data.edges) {
      edges[edge.id] = edge;
    }
    for (final row in data.routeEdges) {
      final edge = edges[row.edgeId]!;
      (_routeHops[row.routeId] ??= []).add(RouteHop(row.seq, row.edgeId, edge.from, edge.to));
    }
    for (final stop in data.stops) {
      (_stops[stop.routeId] ??= []).add(stop);
      (_stopRoutes[stop.node] ??= {}).add(stop.routeId);
      if (stop.isStop && data.publicNodes.contains(stop.node)) _shown.add(stop.node);
    }
    for (final attr in data.attrs) {
      (_attrs[attr.edgeId] ??= []).add(attr);
    }
    for (final life in data.lives) {
      (_life[life.edgeId] ??= []).add(life);
    }
    for (final unit in data.units) {
      (unit.carryover ? _unitsOn : _unitsOff)[unit.key] = unit;
    }
    for (final row in data.oneWays) {
      (_oneWay['${row.routeId}\u0000${row.edgeId}'] ??= []).add(row);
    }
    for (final row in data.stopDirections) {
      (_stopDirection['${row.routeId}\u0000${row.node}'] ??= []).add(row);
    }
    // 비시즌 행은 기준 시점 해의 다음 해 말까지만 만들어져 있다. 그 마지막 해에도 비시즌이 있는 칸은 계절 운행이 이어지는 칸이고,
    // 그 뒤 날짜는 보통 운행 달로 판정한다 (9회차 결정 3-10c)
    final asOf = data.asOf;
    final lastYear = asOf == null ? null : int.parse(asOf.substring(0, 4)) + 1;
    _seasonEnd = lastYear == null ? null : '$lastYear-12-31';
    for (final row in data.seasonOff) {
      (_seasonOff[row.edge] ??= []).add(row.period);
      if (lastYear == null || row.period.toHi.compareTo('$lastYear-01-01') <= 0) continue;
      if (seasonRuleOf(row.lineId, routeId: row.routeId) case final rule?) _seasonLater[row.edge] = rule;
    }
    // 한 구간의 소속·수명 행은 기간 순이다. 읽어 온 차례(팩을 만든 차례)에 기대지 않고 여기서 세운다:
    // 「그날 행」을 앞에서부터 찾는 곳들이 같은 답을 낸다. 전체 목록([NetworkData.attrs])의 차례는 팩에 든 차례 그대로이고
    // 노선을 따라가는 순서라는 뜻으로 쓴다(그날의 회사들, 둘러보기) (4차 점검 R4B-13)
    for (final rows in _attrs.values) {
      sortByPeriod(rows, (attr) => attr.period);
    }
    for (final rows in _life.values) {
      sortByPeriod(rows, (life) => life.period);
    }
  }

  final Map<String, List<NetPeriod>> _seasonOff = {};

  /// 비시즌 행이 만들어져 있는 마지막 날(기준 시점 해의 다음 해 말). 기준 시점을 모르는 판은 null.
  late final String? _seasonEnd;

  /// 만들어진 범위의 마지막 해에도 비시즌이 있는 칸과 그 칸의 보통 운행 달.
  final Map<String, NetSeasonRule> _seasonLater = {};

  /// 그날 그 칸이 계절 운행의 비시즌인가. 경계를 범위로만 아는 날은 비시즌이 아니다(「아마」로 남김).
  ///
  /// 비시즌 행이 만들어진 범위를 넘는 날은 행이 없다. 계절 운행이 이어지는 칸이면 보통 운행 달(`season_rule`)로 본다:
  /// 그 날짜가 드는 달이 모두 운행 달 밖일 때만 비시즌이다. 운행 달 안의 며칠(4월 15일 개시 같은)은 해마다 달라 알 수 없으니 영업으로 둔다.
  bool offSeasonOn(String edge, DateSpan date) {
    if ((_seasonOff[edge] ?? const <NetPeriod>[]).any((period) => stateOfPeriod(date, period) == PeriodState.yes)) return true;
    final end = _seasonEnd;
    final rule = _seasonLater[edge];
    if (end == null || rule == null || date.lo.compareTo(end) <= 0) return false;
    return rule.offMonths(date.lo, date.hi);
  }

  /// 계절 운행 노선(계통)의 보통 운행 달. 없으면 계절 운행이 아니다.
  NetSeasonRule? seasonRuleOf(String lineId, {String? routeId}) {
    NetSeasonRule? line;
    for (final rule in data.seasonRules) {
      if (rule.lineId != lineId) continue;
      if (rule.routeId != null && rule.routeId == routeId) return rule;
      if (rule.routeId == null) line = rule;
    }
    return line;
  }

  final Map<String, List<NetOneWay>> _oneWay = {};

  /// 한 방향 칸이 있는 계통인가.
  bool hasOneWay(String routeId) => _oneWayRoutes.contains(routeId);
  late final Set<String> _oneWayRoutes = {for (final row in data.oneWays) row.routeId};

  /// 방향을 따지는 계통인가: 한 방향 칸이 있거나 한 방향 열차만 서는 역이 있다.
  bool isDirectional(String routeId) => _directionalRoutes.contains(routeId);
  late final Set<String> _directionalRoutes = {..._oneWayRoutes, for (final row in data.stopDirections) row.routeId};
  final Map<String, List<NetStopDirection>> _stopDirection = {};

  /// 그 계통에서 그 칸을 [from]에서 [to]로 지날 수 있는가 (DESIGN §8 한 방향 운행).
  /// 날짜를 모르면 그 칸이 있던 모든 날에 반대 방향이 막혀 있을 때만 막는다.
  bool passable(String routeId, String edge, String from, String to, DateSpan? date) {
    final rows = _oneWay['$routeId\u0000$edge'];
    if (rows == null) return true;
    final against = [for (final row in rows) if (row.from != from || row.to != to) row.period];
    if (against.isEmpty) return true;
    if (date != null) return !against.any((period) => stateOfPeriod(date, period) == PeriodState.yes);
    final life = _life[edge] ?? const <NetLife>[];
    if (life.isEmpty) return true;
    return !coversAll(against, [for (final row in life) row.period]);
  }

  /// 그 계통에서 그 칸이 그날 한 방향이면 지나는 방향(앞 노드, 뒤 노드). 날짜를 모르면 [passable]과 같은 기준이다.
  (String, String)? oneWayOf(String routeId, String edge, DateSpan? date) {
    final rows = _oneWay['$routeId\u0000$edge'];
    if (rows == null) return null;
    for (final row in rows) {
      if (!passable(routeId, edge, row.to, row.from, date)) return (row.from, row.to);
    }
    return null;
  }

  /// 그 계통에서 이웃한 두 역 사이 칸이 그날 모두 한 방향이면 그 방향(참이면 [p]에서 [q]로). 아니면 null이다.
  /// 다른 역은 지나지 않고 숨은 노드만 거친다. 노선 일람의 갈매기표에 쓴다 (DESIGN §8 한 방향 운행).
  bool? oneWayBetween(String routeId, String p, String q, DateSpan? date) {
    if (!hasOneWay(routeId) || p == q) return null;
    final others = {for (final stop in stops(routeId)) stop.node}..removeAll([p, q]);
    final next = <String, List<RouteHop>>{};
    for (final hop in hops(routeId)) {
      (next[hop.a] ??= []).add(hop);
      (next[hop.b] ??= []).add(hop);
    }
    final back = <String, (String, String)>{p: ('', '')};
    final queue = [p];
    for (var at = 0; at < queue.length && !back.containsKey(q); at++) {
      final node = queue[at];
      for (final hop in next[node] ?? const <RouteHop>[]) {
        final other = hop.a == node ? hop.b : hop.a;
        if (back.containsKey(other) || others.contains(other)) continue;
        back[other] = (node, hop.edge);
        queue.add(other);
      }
    }
    if (!back.containsKey(q)) return null;
    bool? way;
    for (var node = q; node != p;) {
      final (prev, edge) = back[node]!;
      final one = oneWayOf(routeId, edge, date);
      final forward = one == null ? null : (one.$1 == prev ? true : (one.$1 == node ? false : null));
      if (forward == null || (way != null && way != forward)) return null;
      way = forward;
      node = prev;
    }
    return way;
  }

  /// 그 역이 그날 한 방향 열차만 받으면 그 행. 날짜를 모르면 그 정차가 있던 모든 날에 걸릴 때만이다 (DESIGN §8 한 방향 정차).
  NetStopDirection? stopDirectionOf(String routeId, String node, DateSpan? date) {
    final rows = _stopDirection['$routeId\u0000$node'];
    if (rows == null) return null;
    if (date != null) {
      for (final row in rows) {
        if (stateOfPeriod(date, row.period) == PeriodState.yes) return row;
      }
      return null;
    }
    final life = [
      for (final stop in stops(routeId))
        if (stop.node == node && stop.isStop) stop.period,
    ];
    if (life.isEmpty) return null;
    for (final direction in const [seqUp, seqDown]) {
      final same = [for (final row in rows) if (row.direction == direction) row];
      if (same.isNotEmpty && coversAll([for (final row in same) row.period], life)) return same.first;
    }
    return null;
  }

  /// [route] 열차가 [day]에 [node]에 서서 승객이 타고 내릴 수 있는가. 표시 역이고, 정차 행이 그날 기간 안이며 정차 공백이 아니어야 한다.
  /// 날짜를 모르면(null) 정차한 적이 있으면 선다. 범위 날짜는 그 안 어느 날이든 서면 선다.
  ///
  /// [direction]은 정차 판정용 계통 순서 방향(`seq_up`·`seq_down`)이다. route_link의 `side`(`up`·`down`) 이름과 다르다 (DESIGN §6.1).
  /// [direction]과 [departing]을 둘 다 주면 한 방향 정차(`stop_direction`)가 그 방향·그 쪽 승하차를 막는지도 본다.
  bool stopsOn(String route, String node, DateSpan? day, {bool? departing, String? direction}) {
    if (!isShown(node)) return false;
    final stops = this.stops(route).any((stop) =>
        stop.node == node &&
        stop.isStop &&
        (day == null || (stateOfPeriod(day, stop.period).possible && !inStopGap(day, stop))));
    if (!stops) return false;
    if (direction == null || departing == null) return true;
    return !(stopDirectionOf(route, node, day)?.refuses(direction, departing: departing) ?? false);
  }

  /// [route]에서 [node]의 순번. [day]의 기간이 맞는 행만 본다(같은 노드가 시대마다 순번이 다를 수 있다). 날짜를 모르면 모든 행이다.
  /// 한 계통에 같은 노드가 둘 이상이면(고리) [near]에 가장 가까운 것이다. 그날 행이 없으면 null이다.
  int? seqAt(String route, String node, DateSpan? day, {int? near}) {
    int? best;
    for (final stop in stops(route)) {
      if (stop.node != node) continue;
      if (day != null && !stateOfPeriod(day, stop.period).possible) continue;
      if (best == null) {
        best = stop.seq;
        if (near == null) return best;
      } else if (near != null && (stop.seq - near).abs() < (best - near).abs()) {
        best = stop.seq;
      }
    }
    return best;
  }

  /// [routes] 가운데 하나라도 [node]에 정차 행(`is_stop`)이 있는가. 기간은 보지 않는다(구조 판정, DESIGN §2.8 해석 규칙).
  bool hasStopRow(Iterable<String> routes, String node) =>
      routes.any((route) => stops(route).any((stop) => stop.node == node && stop.isStop));

  /// [routes] 가운데 하나라도 [node]의 행(정차하지 않는 행 포함)이 있는가.
  bool hasRow(Iterable<String> routes, String node) => routes.any((route) => stops(route).any((stop) => stop.node == node));

  final NetworkData data;

  /// 판의 기준일로 본 오늘. 손으로 만든 선로망은 끝나지 않은 행만 남는 먼 날이다.
  late final DateSpan today = DateSpan.parse(data.asOf ?? '9999-12-30');

  /// 기준일. 팩이 정한다 (DESIGN §4.6).
  String get floorDate => data.floorDate;

  /// 기준일의 해. 연도별 완주율과 지도의 연도 막대, 날짜 고르기가 여기서 시작한다.
  late final int floorYear = int.parse(floorDate.substring(0, 4));

  /// 탑승일로 쓸 날짜. 기준일보다 이르면 날짜 모름이다.
  DateSpan? rideDate(DateSpan? date) => normalizeRideDate(date, floor: floorDate);

  /// 기록 원문 날짜에서 탑승일로 쓸 첫날. 원문이 없거나 기준일보다 이르면 null이다.
  String? rideDayOf(String? raw) => raw == null ? null : rideDate(DateSpan.parse(raw))?.lo;

  /// 지금 달리지 않는 구간의 정수 키. 타일의 `closed` 값과 같다.
  late final Set<int> closedEdges = () {
    final open = {
      for (final life in data.lives)
        if (!life.period.ended) life.edgeId,
    };
    return {
      for (final edge in edges.values)
        if (!open.contains(edge.id)) edge.n,
    };
  }();

  /// 지도에서 폐역 점으로 그리는 역인가. 점 하나에 드는 노드를 모두 본다: 어느 노선이라도 지금 서면 아니다.
  bool isClosedStation(String node) {
    final own = ownSiteNodes(node);
    final nodes = own.isNotEmpty ? own : stationNodes(node).where((other) => !data.nodeSites.containsKey(other));
    return !nodes.any(_openNodes.contains);
  }

  late final Set<String> _openNodes = {
    for (final stop in data.stops)
      if (stop.isStop && !stop.period.ended) stop.node,
  };

  /// 지금 영업하는 역이 하나라도 있는 역 묶음의 번호.
  late final Set<int> openGroups = () {
    final data = this.data;
    return {
      for (final route in routes.keys)
        for (final stop in stops(route))
          if (stop.isStop && !stop.period.ended)
            ?data.groupNumbers[data.nodeGroups[stop.node]],
    };
  }();

  /// 지금 서는 역이 하나라도 있는 환승역([NetworkData.hubs]의 값). 나머지는 폐역 환승역이다(타일 `hubnode`의 `closed`).
  late final Set<String> openHubs = {
    for (final stop in data.stops)
      if (stop.isStop && !stop.period.ended) ?data.hubs[stop.node],
  };

  /// 지금 서는 역이 하나라도 있는 지도 자리([siteOf]). 나머지의 점은 폐역이다(타일 `station`의 `closed`).
  late final Set<int> openSites = {
    for (final stop in data.stops)
      if (stop.isStop && !stop.period.ended) ?siteOf(stop.node),
  };

  final Map<String, NetRoute> routes = {};
  final Map<String, NetEdge> edges = {};

  /// 이 판의 선로에 있는 역인가.
  bool knowsNode(String node) => _nodes.contains(node);

  /// 옛 ID → 그 ID의 redirect 행(split은 대상 차례대로 여럿).
  late final Map<String, List<NetRedirect>> _redirects = () {
    final out = <String, List<NetRedirect>>{};
    for (final row in data.redirects) {
      (out[row.oldId] ??= []).add(row);
    }
    return out;
  }();

  /// 판에 redirect가 하나라도 있는가. 없으면 해석은 ID를 그대로 쓴다.
  bool get hasRedirects => _redirects.isNotEmpty;

  /// 기록에 저장된 ID를 이 판의 ID로 옮겨 읽는다 (DESIGN §2.10 「redirect 규칙」, ARCHITECTURE §7.3 #2).
  ///
  /// 1:1 redirect는 사슬 끝까지 따라가고(여러 판을 건너뛴 갱신), split은 각 후보도 끝까지 풀어
  /// 살아 있는 대상만 차례대로 돌려준다. 묘비는 그대로 알리며, 순환은 빌드가 막지만 팩이 깨졌을 때
  /// 멈추지 않도록 [IdFate.cycle]로 끝낸다. 저장된 기록은 고치지 않는다.
  IdResolution resolveId(String id) {
    if (_redirects.isEmpty) return IdResolution(IdFate.same, id);
    return _resolveId(id, const {});
  }

  IdResolution _resolveId(String id, Set<String> ancestors) {
    var current = id;
    final seen = <String>{...ancestors, id};
    while (true) {
      final rows = _redirects[current];
      if (rows == null || rows.isEmpty) {
        return IdResolution(current == id ? IdFate.same : IdFate.moved, current);
      }
      final mode = rows.first.mode;
      if (mode == RedirectMode.tombstone) return IdResolution(IdFate.tombstone, id);
      if (mode == RedirectMode.split) {
        final resolved = <String>[];
        final seenCandidates = <String>{};
        for (final row in rows) {
          final target = row.newId;
          if (target == null || seen.contains(target)) return IdResolution(IdFate.cycle, id);
          final child = _resolveId(target, seen);
          switch (child.fate) {
            case IdFate.cycle:
              return IdResolution(IdFate.cycle, id);
            case IdFate.tombstone:
              break;
            case IdFate.same:
            case IdFate.moved:
              if (seenCandidates.add(child.id)) resolved.add(child.id);
            case IdFate.split:
              for (final candidate in child.candidates) {
                if (seenCandidates.add(candidate)) resolved.add(candidate);
              }
          }
        }
        if (resolved.isEmpty) return IdResolution(IdFate.tombstone, id);
        if (resolved.length == 1) return IdResolution(IdFate.moved, resolved.first);
        return IdResolution(IdFate.split, id, candidates: resolved);
      }
      final next = rows.first.newId;
      if (next == null || !seen.add(next)) return IdResolution(IdFate.cycle, id);
      current = next;
    }
  }
  late final Set<String> _nodes = {for (final edge in edges.values) ...[edge.from, edge.to]};
  final Map<String, List<String>> _lineRoutes = {};
  final Map<String, List<RouteHop>> _routeHops = {};
  final Map<String, List<NetStop>> _stops = {};
  final Map<String, Set<String>> _stopRoutes = {};
  final Set<String> _shown = {};
  final Map<String, List<NetAttr>> _attrs = {};
  final Map<String, List<NetLife>> _life = {};
  final Map<String, NetUnit> _unitsOn = {};
  final Map<String, NetUnit> _unitsOff = {};

  List<RouteHop> hops(String routeId) => _routeHops[routeId] ?? const [];
  List<NetStop> stops(String routeId) => _stops[routeId] ?? const [];

  late final Map<(String, String), List<NetLineLink>> _lineLinks = () {
    final out = <(String, String), List<NetLineLink>>{};
    for (final link in data.lineLinks) {
      (out[(link.routeId, link.node)] ??= []).add(link);
    }
    return out;
  }();

  /// [routeId]의 [node]에 적힌 연결([NetLineLink]).
  List<NetLineLink> lineLinksAt(String routeId, String node) => _lineLinks[(routeId, node)] ?? const [];

  late final Map<String, List<StationNumber>> _stationNumbers = () {
    final out = <String, List<StationNumber>>{};
    for (final row in data.stationNumbers) {
      (out[row.node] ??= []).add(row);
    }
    return out;
  }();

  /// 역 [node]의 번호 가운데 [day]에 쓰던 것(날짜가 없으면 지금 쓰는 것). [lineId]나 [serviceId]를 주면 그 노선·운행 계통이 매긴 것만이다.
  /// 둘 다 주면 둘 가운데 하나가 매긴 것이다(그 노선을 달리는 계통의 번호까지).
  List<StationNumber> stationNumbers(String node, {String? day, String? lineId, String? serviceId}) {
    final rows = _stationNumbers[node];
    if (rows == null) return const [];
    return numbersOn([
      for (final row in rows)
        if (lineId == null && serviceId == null || lineId != null && row.lineId == lineId || serviceId != null && row.serviceId == serviceId) row,
    ], day);
  }

  /// 역 [node]의 번호 줄 전부(옛 번호까지). 팩의 차례다.
  List<StationNumber> stationNumberRows(String node) => _stationNumbers[node] ?? const [];

  late final (Map<String, List<NetNodeMove>>, Map<String, List<NetNodeMove>>) _moves = () {
    final into = <String, List<NetNodeMove>>{}, out = <String, List<NetNodeMove>>{};
    for (final move in data.nodeMoves) {
      (into[move.newNode] ??= []).add(move);
      (out[move.oldNode] ??= []).add(move);
    }
    return (into, out);
  }();

  /// [node]로 옮겨 온 이설, [node]에서 옮겨 간 이설.
  List<NetNodeMove> movesInto(String node) => _moves.$1[node] ?? const [];
  List<NetNodeMove> movesFrom(String node) => _moves.$2[node] ?? const [];

  late final Map<(String, String), List<NetNodeAlias>> _aliases = () {
    final out = <(String, String), List<NetNodeAlias>>{};
    for (final alias in data.nodeAliases) {
      (out[(alias.routeId, alias.oldNode)] ??= []).add(alias);
    }
    return out;
  }();

  /// 나뉘기 전 판의 기록이 계통 [route]에서 [node]로 적은 역이 지금 가리키는 노드들. [date]를 알면 그날일 수 있는 것만이다.
  Iterable<String> aliasesOf(String route, String node, DateSpan? date) => [
        for (final alias in _aliases[(route, node)] ?? const <NetNodeAlias>[])
          if (date == null || stateOfPeriod(date, alias.period).possible) alias.newNode,
      ];

  late final Map<String, List<NetTrackLink>> _trackLinks = () {
    final out = <String, List<NetTrackLink>>{};
    for (final link in data.trackLinks) {
      (out[link.node] ??= []).add(link);
    }
    return out;
  }();

  /// [node]에서 두 노선의 선로가 이어지는 행([NetTrackLink]).
  List<NetTrackLink> trackLinksAt(String node) => _trackLinks[node] ?? const [];

  List<String> routesOfLine(String lineId) => _lineRoutes[lineId] ?? const [];

  /// 노선의 계통을 본선부터 늘어놓는다. 노선도와 가로 띠가 이 순서로 잇는다.
  List<String> routesOfLineMainFirst(String lineId) => routesOfLine(lineId).toList()
    ..sort((a, b) {
      final x = routes[a]!.role == 'main' ? 0 : 1;
      final y = routes[b]!.role == 'main' ? 0 : 1;
      return x.compareTo(y);
    });

  /// 노선의 본선 계통. 본선이 없으면 팩의 첫 계통이다.
  String mainRouteOf(String lineId) {
    final ids = routesOfLine(lineId);
    return ids.firstWhere((id) => routes[id]!.role == 'main', orElse: () => ids.first);
  }

  Set<String> routesAt(String node) => _stopRoutes[node] ?? const {};

  /// 계통 안에서 두 노드를 바로 잇는 구간. 방향은 보지 않고 계통의 순서를 따른다.
  List<String> edgesBetween(String routeId, String a, String b) =>
      (_pairEdges[routeId] ??= _pairsOf(routeId))[_pair(a, b)] ?? const [];
  final Map<String, Map<String, List<String>>> _pairEdges = {};

  Map<String, List<String>> _pairsOf(String routeId) {
    final byPair = <String, List<String>>{};
    for (final hop in hops(routeId)) {
      (byPair[_pair(hop.a, hop.b)] ??= []).add(hop.edge);
    }
    return byPair;
  }

  String _pair(String a, String b) => a.compareTo(b) < 0 ? '$a\u0000$b' : '$b\u0000$a';

  /// 그 역에 서는 계통 전체. 묶음의 다른 node에 서는 계통도 같은 역이다 (DESIGN §2.8 B).
  /// 순서는 노선 표를 따른다. ID는 이름이라 순서에 뜻이 없다.
  List<String> routesAtStation(String node) {
    final found = {for (final other in stationNodes(node)) ...routesAt(other)}.toList();
    return found
      ..sort((a, b) {
        final line = lineRankOf(routes[a]!.lineId).compareTo(lineRankOf(routes[b]!.lineId));
        return line != 0 ? line : a.compareTo(b);
      });
  }

  /// 노선 표 순서의 자리. 표에 없는 노선은 맨 뒤다.
  int lineRankOf(String lineId) => _lineRank[lineId] ?? _lineRank.length;

  /// 칸을 지나는 계통들(팩 차례).
  List<String> routesOfEdge(String edge) => _edgeRoutes[edge] ?? const [];
  late final Map<String, List<String>> _edgeRoutes = () {
    final out = <String, List<String>>{};
    for (final row in data.routeEdges) {
      final list = out[row.edgeId] ??= [];
      if (!list.contains(row.routeId)) list.add(row.routeId);
    }
    return out;
  }();

  late final Map<String, int> _lineRank = {
    for (final (index, line) in data.lineOrder.indexed) line: index,
  };

  late final Map<String, List<String>> _groupNodes = () {
    final nodes = <String, List<String>>{};
    for (final MapEntry(:key, :value) in data.nodeGroups.entries) {
      (nodes[value] ??= []).add(key);
    }
    return nodes;
  }();

  /// 그 역의 묶음 ID. 묶음이 없는 역은 자기 ID다.
  String groupOf(String node) => data.nodeGroups[node] ?? node;

  /// 지도에서 그 역을 그리는 점의 번호(타일 `g`). 떨어진 옛 자리의 폐역은 제 번호([NetworkData.nodeSites]), 나머지는 역 묶음 번호다.
  int? siteOf(String node) => data.nodeSites[node] ?? data.groupNumbers[data.nodeGroups[node]];

  /// 그 폐역과 같은 떨어진 자리에 그리는 노드. 역 묶음의 점에 그리는 역이면 비어 있다.
  Set<String> ownSiteNodes(String node) {
    final site = data.nodeSites[node];
    return {if (site != null) for (final other in stationNodes(node)) if (data.nodeSites[other] == site) other};
  }

  /// 노드 → 환승역. 지도의 승강장 배치([NetworkData.hubs])에, 새 역이 환승역 배치에 든 떨어진 폐역을 더한 것이다.
  /// 역 상세·방문·기록 목록이 한 역으로 보는 단위다. 지도의 칠은 [NetworkData.hubs]를 본다.
  late final Map<String, String> stationHubs = withSites(data.hubs);

  /// [hubs]에 떨어진 폐역을 더한다([stationHubs]).
  Map<String, String> withSites(Map<String, String> hubs) => {
        ...hubs,
        for (final node in data.nodeSites.keys)
          if (!hubs.containsKey(node)) node: ?stationNodes(node).map((other) => hubs[other]).nonNulls.firstOrNull,
      };

  /// 같은 역인가. 묶음이 있으면 묶음으로 본다 (DESIGN §2.8 B).
  bool sameStation(String a, String b) {
    final groups = data.nodeGroups;
    return a == b || (groups[a] != null && groups[a] == groups[b]);
  }

  /// 한 역 묶음의 두 노드가 서로 갈아타는 자리인가. 옛 자리와 새 자리는 한 묶음이라, 옛 자리가 떨어져 있어 갈아타지 못하던 상대도 같은 묶음에
  /// 든다(国鉄 八田 옛 역과 지하철 八田, 2002-04-07에 역을 옮기고서야 환승). 함께 서던 때에 두 역의 노선을 잇는 행이 하나도 없으면 아니다.
  /// 같은 노선의 두 노드(옮긴 역·새 승강장)는 묻지 않는다. 손으로 만든 선로망은 행이 없어 모두 갈아탄다.
  bool changesInside(String a, String b) => !(_apart[a]?.contains(b) ?? false);
  late final Map<String, Set<String>> _apart = () {
    final out = <String, Set<String>>{};
    if (data.changes.isEmpty) return out;
    final changes = <String, List<NetChange>>{};
    for (final change in data.changes) {
      (changes[change.node] ??= []).add(change);
    }
    final halts = <String, List<({String line, NetPeriod period})>>{};
    for (final stop in data.stops) {
      if (!stop.isStop || (_groupNodes[data.nodeGroups[stop.node]]?.length ?? 0) < 2) continue;
      (halts[stop.node] ??= []).add((line: routes[stop.routeId]!.lineId, period: stop.period));
    }
    for (final MapEntry(key: a, value: mine) in halts.entries) {
      final lines = {for (final halt in mine) halt.line};
      for (final b in _groupNodes[data.nodeGroups[a]]!) {
        final theirs = halts[b];
        if (theirs == null || a == b || theirs.any((halt) => lines.contains(halt.line))) continue;
        final together = [
          for (final x in mine)
            for (final y in theirs)
              if (overlap(x.period, y.period) == Sure.yes) (x, y),
        ];
        bool linked(String node, String line, NetPeriod x, NetPeriod y) => (changes[node] ?? const <NetChange>[])
            .any((change) => change.line == line && overlap(change.period, x).possible && overlap(change.period, y).possible);
        if (together.isEmpty || together.any((it) => linked(a, it.$2.line, it.$1.period, it.$2.period) || linked(b, it.$1.line, it.$1.period, it.$2.period))) {
          continue;
        }
        (out[a] ??= {}).add(b);
      }
    }
    return out;
  }();

  /// 역 묶음이 다른 두 노드를 걸어서 갈아탈 수 있는가. 자료의 환승 쌍([NetworkData.walks])만 보고 거리로 지어내지 않는다.
  /// [day]가 null이면 어느 날이든 그 쌍이 있었으면 참이다. 그날 두 역을 잇는 선로가 있으면(1990년 鵜沼–新鵜沼) 걷지 않고 그 선로를 탄다.
  bool walkable(String a, String b, DateSpan? day) {
    final rows = _walks[a]?[b];
    if (rows == null) return false;
    if (day == null) return true;
    return rows.any((row) => !row.track && stateOfPeriod(day, row.period).possible) &&
        !rows.any((row) => row.track && stateOfPeriod(day, row.period) == PeriodState.yes);
  }

  /// [a]에서 내려 [b]에서 다시 타는 환승의 갈래. 앱의 모든 화면이 이 답만 쓴다 (DESIGN §6.1 「환승의 세 갈래」).
  ///
  /// 같은 역이거나 지도가 한 환승역으로 그리는 두 역(大阪梅田 阪急–阪神)은 환승이고, 나머지는 그날 쌍의 갈래다. 그날 두 갈래가 다 있으면 간접환승이다.
  /// 그날 쌍이 없으면 다른 날의 갈래를 쓴다(저장된 기록은 기간을 보지 않는다). 쌍이 아예 없으면 환승이 아니므로 null이다(가운데 기록을
  /// 지운 여정의 두 끝, 선로만 이어졌던 두 역).
  TransferKind? transferKind(String a, String b, DateSpan? day) {
    if (sameStation(a, b)) return TransferKind.direct;
    if (stationHubs[a] case final hub? when hub == stationHubs[b]) return TransferKind.direct;
    final rows = [...?_walks[a]?[b]?.where((row) => !row.track)];
    if (rows.isEmpty) return null;
    final open = day == null ? rows : [for (final row in rows) if (stateOfPeriod(day, row.period).possible) row];
    return (open.isEmpty ? rows : open).any((row) => row.kind == TransferKind.indirect) ? TransferKind.indirect : TransferKind.walk;
  }

  /// 걷는 쌍([walkable])의 걷는 시간(분). 걷는 쌍이 아니면 null이다. 자료에 적힌 시간(도보환승)이 있으면 그 값이고, 없으면 거리에서 잰다.
  /// 거리를 모르는 쌍은 0이라 환승 한 번만 센다.
  int? walkMinutes(String a, String b) => switch (_walks[a]?[b]) {
        null => null,
        final rows => rows.map((row) => row.minutes).nonNulls.firstOrNull ?? ((rows.first.meters ?? 0) / walkMetersPerMinute).ceil(),
      };

  /// 걷는 쌍의 직선거리(m). 걷는 쌍이 아니거나 거리를 모르면 null이다.
  int? walkMeters(String a, String b) => _walks[a]?[b]?.map((row) => row.meters).nonNulls.firstOrNull;

  /// [node]에서 그날 걸어서 갈아탈 수 있는 다른 역 묶음의 노드. ID 차례다.
  List<String> walksFrom(String node, DateSpan? day) => [
        for (final other in _walks[node]?.keys ?? const <String>[])
          if (walkable(node, other, day)) other,
      ];

  /// 노드 → 상대 노드 → 행. 걷는 쌍만 열쇠에 있다. 한쪽 노선에만 적힌 쌍도 두 방향으로 읽는다.
  late final Map<String, Map<String, List<NetWalk>>> _walks = () {
    final out = <String, Map<String, List<NetWalk>>>{};
    for (final walk in data.walks) {
      if (sameStation(walk.from, walk.to)) continue;
      ((out[walk.from] ??= SplayTreeMap())[walk.to] ??= []).add(walk);
      ((out[walk.to] ??= SplayTreeMap())[walk.from] ??= []).add(walk);
    }
    for (final far in out.values) {
      far.removeWhere((_, rows) => rows.every((row) => row.track));
    }
    return out;
  }();

  /// 그 역의 모든 node. 묶음이 없으면 자기 하나다 (DESIGN §2.8 B). 역 기준 기록 목록이 쓴다.
  Set<String> stationNodes(String node) {
    final group = data.nodeGroups[node];
    return {node, if (group != null) ...?_groupNodes[group]};
  }

  /// 노선도에 그리는 역인가. 신호장과 분기점은 아니다.
  bool isShown(String node) => _shown.contains(node);

  /// 역 묶음([groupOf])에 노선도에 그리는 역이 하나라도 있는가. 신호장과 분기점만의 묶음은 아니다.
  bool isShownGroup(String group) => _shownGroups.contains(group);
  late final Set<String> _shownGroups = {for (final node in _shown) groupOf(node)};

  /// 이 노선에서 이 역의 km가 추정값인가. 그 역에서 타거나 내린 기록의 km는 숫자 뒤에 `?`를 붙인다 (DESIGN §4.5).
  /// [date]를 주면 그날의 공식 기간 km로 잰 역은 추정이 아니다([datedStops]).
  bool kmEstimatedOn(String? lineId, String? node, {DateSpan? date}) {
    if (lineId == null || node == null || !_estimated.contains('$lineId|$node')) return false;
    return date == null ||
        !routesOfLine(lineId).any((route) {
          final at = stops(route).indexWhere((stop) => stop.node == node);
          return at >= 0 && datedStops(route, date).contains(at);
        });
  }

  /// 양 끝 중 하나라도 km가 추정값인 구간. 화면의 km는 `?`다 (DESIGN §4.5).
  bool kmEstimatedBetween(String? lineId, String? from, String? to, {DateSpan? date}) =>
      kmEstimatedOn(lineId, from, date: date) || kmEstimatedOn(lineId, to, date: date);
  late final Set<String> _estimated = {
    for (final stop in data.stops)
      if (stop.kmEstimated) '${routes[stop.routeId]?.lineId}|${stop.node}',
  };

  List<NetAttr> attrsOfEdge(String edge) => _attrs[edge] ?? const [];

  /// 나뉜 역의 두 자리를 잇는 0 km 칸인가. 길이가 0이고 분모 단위가 없는 칸은 그것뿐이다 (DESIGN §2.8, 감사 K332).
  bool isSplitCell(String edge) => _splitCells.contains(edge);

  late final Set<String> _splitCells = () {
    final units = {for (final unit in data.units) unit.edgeId};
    return {for (final edge in data.edges) if (edge.meters == 0 && !units.contains(edge.id)) edge.id};
  }();

  /// 구간들의 길이. 노선을 주면 그 노선 시대의 길이다. 3섹 전환 때 km가 바뀐 구간은 국철·JR 노선에서 옛 km다.
  ///
  /// [date]를 주면 그날의 営業キロ다. 범위 날짜는 마지막 날로 본다(탑승 거리는 `effective_hi` 시점, DESIGN §2.8 C).
  /// 날짜를 모르면 지금 km(끝난 노선이면 종료 직전)다
  int metersOf(Iterable<String> edgeIds, {String? lineId, DateSpan? date}) =>
      edgeIds.fold(0, (sum, id) => sum + _meters(id, lineId, date?.hi));

  late final Map<String, List<NetKmPeriod>> _kmPeriods = () {
    final out = <String, List<NetKmPeriod>>{};
    for (final row in data.kmPeriods) {
      (out[row.edgeId] ??= []).add(row);
    }
    return out;
  }();

  int _meters(String edge, String? lineId, String? day) =>
      _periodMeters(edge, lineId, day) ?? (lineId == null ? null : data.eraMeters['$lineId\u0000$edge']) ?? edges[edge]!.meters;

  /// 그날의 기간 km([NetKmPeriod]). 그날에 맞는 행이 없으면 null이다.
  int? _periodMeters(String edge, String? lineId, String? day) {
    final rows = day == null ? null : _kmPeriods[edge];
    if (day != null && rows != null) {
      final span = DateSpan.parse(day);
      // 노선마다 다른 값이면 그 노선의 것(그 노선이 끝난 뒤면 종료 직전 값), 노선을 모르면 그날 그 구간을 가진 노선의 것이다
      final owners = lineId != null
          ? {lineId}
          : {for (final attr in attrsOfEdge(edge)) if (stateOfPeriod(span, attr.period) == PeriodState.yes) attr.lineId};
      final own = [for (final row in rows) if (row.lineId != null && owners.contains(row.lineId)) row];
      // 행은 기간 순이다(리더가 시작 순으로 읽는다). 경계가 범위라 두 행이 함께 걸리는 날은 앞 기간의 값이고, 끝난 행 가운데서는 가장 뒤 기간의 값이다
      bool on(NetKmPeriod row) => stateOnDay(day, row.period).possible;
      final hit = own.where(on).firstOrNull ??
          (lineId != null && _ownedBefore(edge, lineId, span) ? own.where((row) => stateOnDay(day, row.period) == PeriodState.after).lastOrNull : null) ??
          rows.where((row) => row.lineId == null && on(row)).firstOrNull;
      return hit?.meters;
    }
    return null;
  }

  /// 그 노선이 그 구간을 그날 전에 모두 내놓았는가.
  bool _ownedBefore(String edge, String lineId, DateSpan day) {
    final rows = attrsOf(edge, lineId);
    return rows.isNotEmpty && rows.every((row) => stateOfPeriod(day, row.period) == PeriodState.after);
  }

  /// 계통의 역 순서마다 그날 누적 km에서 지금 누적 km([NetStop.kmCum])를 뺀 값(km). 기간 km가 바뀐 칸이 없으면 모두 0이다
  List<double> kmShift(String routeId, DateSpan date) {
    final line = routes[routeId]!.lineId;
    final at = List.filled(stops(routeId).length, 0.0);
    for (final span in hopSpans(routeId)) {
      for (final edge in span.edges) {
        if (!_kmPeriods.containsKey(edge)) continue;
        if (const {LifeState.before, LifeState.closed}.contains(lifeOn(edge, date))) continue;
        final delta = (_meters(edge, line, date.hi) - _meters(edge, line, null)) / 1000;
        for (var i = span.hi; i < at.length; i++) {
          at[i] += delta;
        }
      }
    }
    return at;
  }

  /// 그날의 공식 기간 km로 잰 칸(지금 km와 다른 값)에 닿은 역의 순번. 지금 km가 추정인 옛 자리(奥羽本線 赤岩（旧）)도 그날 거리는 추정이 아니다
  Set<int> datedStops(String routeId, DateSpan date) {
    final line = routes[routeId]!.lineId;
    return {
      for (final span in hopSpans(routeId))
        if (span.edges.any((edge) =>
            _kmPeriods.containsKey(edge) &&
            !const {LifeState.before, LifeState.closed}.contains(lifeOn(edge, date)) &&
            _meters(edge, line, date.hi) != _meters(edge, line, null))) ...[span.lo, span.hi],
    };
  }

  /// 특정 연도 완주율의 단위 길이. 그해 마지막 영업일의 営業キロ다 (DESIGN §2.8 C).
  /// 그날에 맞는 기간 km가 없으면 그 단위의 길이([NetUnit.meters])다: 승계를 끈 국철·JR 단위는 지금 km가 아니라 그 시기의 km다
  int unitMeters(NetUnit unit, int year) {
    if (!_kmPeriods.containsKey(unit.edgeId)) return unit.meters;
    var day = '$year-12-31';
    if (stateOnDay(day, unit.period) == PeriodState.after) day = dayBefore(unit.period.toHi);
    final span = DateSpan.parse(day);
    // 그날 이 단위를 가진 노선. 같은 칸을 따로 가진 다른 노선의 km는 보지 않는다
    final lines = {
      for (final attr in attrsOfEdge(unit.edgeId))
        if (stateOfPeriod(span, attr.period) == PeriodState.yes && unitOf(attr.lineId, attr.edgeId, carryover: unit.carryover)?.n == unit.n)
          attr.lineId,
    };
    return _periodMeters(unit.edgeId, lines.length == 1 ? lines.single : null, day) ?? unit.meters;
  }

  /// 칸 [edge]의 [year]년 길이. 그해 말의 営業キロ이고, 그 전에 끝난 칸은 마지막 영업일의 것이다(1987-03-31 폐지면 그날)
  int edgeMetersIn(String edge, int year) {
    final last = '$year-12-31';
    final end = endOf(edge);
    return metersOf([edge], date: DateSpan.parse(end == null || end.compareTo(last) > 0 ? last : dayBefore(end)));
  }

  LifeState lifeOn(String edge, DateSpan? date) {
    if (date == null) return LifeState.unknown;
    LifeState? best;
    var allBefore = true;
    for (final row in _life[edge] ?? const <NetLife>[]) {
      final state = stateOfPeriod(date, row.period);
      if (state != PeriodState.before) allBefore = false;
      if (state == PeriodState.yes) {
        best = row.suspended ? LifeState.suspended : LifeState.open;
      } else if (state == PeriodState.maybe) {
        best ??= row.suspended ? LifeState.maybeSuspended : LifeState.maybeOpen;
      }
    }
    if (best == LifeState.open && offSeasonOn(edge, date)) return LifeState.offSeason;
    if (best != null) return best;
    return allBefore ? LifeState.before : LifeState.closed;
  }

  List<NetLife> livesOf(String edge) => _life[edge] ?? const [];

  /// 구간이 끝난 날. 아직 있으면 없다.
  String? endOf(String edge) => endSpanOf(edge)?.hi;

  /// 구간이 끝난 날의 범위(가장 늦게 끝난 수명 행의 것). 아직 있으면 없다.
  /// 끝이 「196X년 어느 날」처럼 범위인 구간은 해를 하나로 말할 수 없다 ([yearLabel]).
  ({String? lo, String hi})? endSpanOf(String edge) {
    ({String? lo, String hi})? end;
    for (final row in _life[edge] ?? const <NetLife>[]) {
      if (!row.period.ended) return null;
      final to = row.period.toHi;
      if (end == null || to.compareTo(end.hi) > 0) end = (lo: row.period.toLo, hi: to);
    }
    return end;
  }

  /// 이 노선에서 [edges]가 끝난 기간: 칸의 수명과 이 노선 소속 가운데 가장 늦은 끝. [until]을 주면 그날까지 끝난 것만 본다.
  /// 수명은 운휴 행까지다. 운휴인 채 폐지된 칸은 폐지 신고일이 끝이다(高千穂線 ~2007·~2008, 운휴 시작 2005가 아님).
  /// 구간의 폐지 해는 역의 폐역 해로 짐작하지 않는다 (DESIGN §8.0.1)
  NetPeriod? sectionEnd(Iterable<String> edges, String lineId, {DateSpan? until}) {
    NetPeriod? hit;
    for (final edge in edges) {
      for (final period in [...livesOf(edge).map((l) => l.period), ...attrsOf(edge, lineId).map((a) => a.period)]) {
        if (!period.ended) continue;
        if (until != null && period.toLo.compareTo(until.lo) > 0) continue;
        if (hit == null || period.toHi.compareTo(hit.toHi) > 0) hit = period;
      }
    }
    return hit;
  }

  /// 계통의 칸마다 역 순서에서 덮는 자리. 중간 노드를 건너뛰어 잇는 칸(桜島線 安治川口–桜島)은 여러 자리를 덮는다.
  /// 같은 역이 두 번 나오면(순환·올가미) 가장 가까운 자리끼리다
  List<({int lo, int hi, List<String> edges})> hopSpans(String routeId) => _hopSpans[routeId] ??= () {
        final at = <String, List<int>>{};
        for (final (i, stop) in stops(routeId).indexed) {
          (at[stop.node] ??= []).add(i);
        }
        final out = <({int lo, int hi, List<String> edges})>[];
        for (final pair in (_pairEdges[routeId] ??= _pairsOf(routeId)).entries) {
          final [a, b] = pair.key.split('\u0000');
          final spans = [
            for (final i in at[a] ?? const <int>[])
              for (final j in at[b] ?? const <int>[])
                if (i != j) (lo: i < j ? i : j, hi: i < j ? j : i, edges: pair.value),
          ];
          if (spans.isEmpty) continue;
          final near = spans.map((s) => s.hi - s.lo).reduce((x, y) => x < y ? x : y);
          out.addAll(spans.where((s) => s.hi - s.lo == near));
        }
        return out;
      }();
  final Map<String, List<({int lo, int hi, List<String> edges})>> _hopSpans = {};

  List<NetAttr> attrsOf(String edge, String lineId) => [
        for (final attr in attrsOfEdge(edge))
          if (attr.lineId == lineId) attr,
      ];

  late final Map<String, List<NetLineDup>> _dups = () {
    final out = <String, List<NetLineDup>>{};
    for (final dup in data.lineDups) {
      (out['${dup.lineId}\u0000${dup.node}'] ??= []).add(dup);
    }
    return out;
  }();

  /// 그날(범위면 [day]부터 [dayEnd]까지 내내) 그 노선이 그 역에서 다른 노선과 같은 면허 구간뿐인가 (환승·분기에 적지 않는다, 神戸高速線 1968~88).
  bool duplicateAt(String? lineId, String node, String day, [String? dayEnd]) =>
      lineId != null &&
      _dups.isNotEmpty &&
      (_dups['$lineId\u0000$node'] ?? const <NetLineDup>[]).any((dup) => stateOfSpan(day, dayEnd ?? day, dup.period) == PeriodState.yes);

  /// 기간 행들 가운데 끝 쪽([latest]) 또는 처음 쪽의 행. 「마지막 회사」「처음 노선」처럼 기간의 끝과 처음을 묻는 곳은
  /// 표의 행 순서(`first`·`last`)가 아니라 이 함수로 고른다: 행 순서는 읽는 문장과 팩을 만드는 차례에 달려 있어
  /// 답이 조용히 바뀔 수 있다 (9회차 점검 A11 北勢線: 近鉄이 아니라 三岐, 4차 점검 R4B-13).
  ///
  /// 끝 쪽은 끝이 가장 늦은 행이고 같으면 시작이 늦은 행, 처음 쪽은 시작이 가장 이른 행이고 같으면 끝이 이른 행이다.
  /// 기간이 똑같은 행끼리만 차례를 따른다(끝 쪽은 뒤의 행, 처음 쪽은 앞의 행).
  static NetAttr? attrAtEnd(Iterable<NetAttr> rows, {required bool latest}) {
    String from(NetAttr attr) => attr.period.fromLo;
    String to(NetAttr attr) => attr.period.toHi;
    NetAttr? best;
    for (final attr in rows) {
      if (best == null) {
        best = attr;
        continue;
      }
      final (first, second) = latest
          ? (to(attr).compareTo(to(best)), from(attr).compareTo(from(best)))
          : (from(best).compareTo(from(attr)), to(best).compareTo(to(attr)));
      final order = first != 0 ? first : second;
      if (order > 0 || (order == 0 && latest)) best = attr;
    }
    return best;
  }

  /// 그날 노선을 맡은 회사들. 오이토선처럼 둘일 수 있다. 맡은 회사가 없으면 마지막 회사 하나다.
  List<String> operatorsOn(String lineId, DateSpan? date) {
    final rows = [
      for (final attr in data.attrs)
        if (attr.lineId == lineId) attr,
    ];
    return _operatorsOf(rows, date);
  }

  List<String> _operatorsOf(List<NetAttr> rows, DateSpan? date) {
    final running = {
      for (final attr in rows)
        if (stateOfPeriod(date, attr.period) == PeriodState.yes) attr.operatorId,
    };
    if (running.isNotEmpty) return running.toList();
    return [?attrAtEnd(rows, latest: true)?.operatorId];
  }

  /// 그날 칸 [edge]를 맡은 회사들. 날짜를 모르거나 그날 맡은 회사가 없으면 마지막 회사다. 두 회사가 함께 쓰는 칸(りんくうタウン–関西空港)은
  /// 노선 [among]의 회사만이다. 그 노선들의 칸이 아니면(이관 앞의 노선) 칸의 회사 모두다.
  List<String> operatorsOfEdge(String edge, DateSpan? date, {Set<String> among = const {}}) {
    final rows = attrsOfEdge(edge);
    final own = [for (final attr in rows) if (among.contains(attr.lineId)) attr];
    return _operatorsOf(own.isEmpty ? rows.toList() : own, date);
  }

  /// 그날 [nodes]에 닿는 노선 칸을 맡은 회사들. 긴 노선을 여러 회사가 나눠 맡으면 그 역의 회사만이다(토카이도 본선 오사카는 JR 서일본).
  /// 그날 맡은 칸이 없으면 닿는 칸의 마지막 회사이고, 닿는 칸을 모르면 노선 전체로 본다.
  List<String> operatorsAt(Iterable<String> nodes, String lineId, DateSpan? date) {
    final at = nodes.toSet();
    final rows = [
      for (final edge in {
        for (final route in routesOfLine(lineId))
          for (final hop in hops(route))
            if (at.contains(hop.a) || at.contains(hop.b)) hop.edge,
      })
        ...attrsOf(edge, lineId),
    ];
    return rows.isEmpty ? operatorsOn(lineId, date) : _operatorsOf(rows, date);
  }

  /// 그날의 (노선, 구간) 멤버십. 같은 사슬의 다른 노선까지 본다 (DESIGN §8).
  (NetAttr?, PeriodState) attrOn(String edge, String lineId, DateSpan? date) {
    final lineages = {for (final attr in attrsOf(edge, lineId)) attr.lineageId};
    (NetAttr, PeriodState)? hit;
    for (final attr in attrsOfEdge(edge)) {
      if (!lineages.contains(attr.lineageId)) continue;
      final state = stateOfPeriod(date, attr.period);
      if (state == PeriodState.yes) return (attr, PeriodState.yes);
      if (state == PeriodState.maybe) hit = (attr, PeriodState.maybe);
    }
    return hit ?? (null, PeriodState.unknown);
  }

  /// 그날 이 계통이 속한 노선. 이관 전 날짜면 같은 사슬의 앞 노선이다 (DESIGN §8).
  /// 그날 이 계통 노선이 가진 칸이 하나라도 있으면 그 노선이다. 첫 칸만 보면 넘겨준 옛 구간이 계통 머리에 있을 때
  /// (徳島線 三縄–阿波池田, 1935부터 土讃線) 오늘 화면이 土讃線으로 나왔다 (2026-11-21)
  String lineOnDate(String routeId, DateSpan? date) {
    final line = routes[routeId]!.lineId;
    if (date == null) return line;
    String? other;
    for (final hop in hops(routeId)) {
      final (attr, state) = attrOn(hop.edge, line, date);
      if (attr == null || state != PeriodState.yes) continue;
      if (attr.lineId == line) return line;
      other ??= attr.lineId;
    }
    return other ?? line;
  }

  Usable edgeUsable(String routeId, String edge, DateSpan? date) {
    if (date == null) return Usable.ok;
    final life = lifeOn(edge, date);
    final (attr, state) = attrOn(edge, routes[routeId]!.lineId, date);
    return switch (life) {
      LifeState.suspended => Usable.suspended,
      LifeState.offSeason => Usable.offSeason,
      LifeState.maybeSuspended => Usable.maybe,
      LifeState.before || LifeState.closed => Usable.no,
      _ when attr == null => Usable.no,
      LifeState.maybeOpen => Usable.maybe,
      _ when state == PeriodState.maybe => Usable.maybe,
      _ => Usable.ok,
    };
  }

  /// 생성 흐름(한 번에 기록 길찾기·역 고르기) 전용. [routeId]의 노선 **자신이** [day]에 [edge]를 가지는가.
  /// 같은 사슬의 다른 노선 행은 보지 않는다(해석의 [edgeUsable]과 다름, DESIGN §6.1).
  /// 날짜를 모르면(null) 그 노선이 그 칸을 가진 적이 있으면 탄다.
  /// [passSuspended]면 칸 수명의 운휴·비시즌도 지날 수 있다(폐지·개업 전만 막음).
  Usable edgeOwned(String routeId, String edge, DateSpan? day, {bool passSuspended = false}) {
    final own = attrsOf(edge, routes[routeId]!.lineId);
    if (day == null) return own.isEmpty ? Usable.no : Usable.ok;
    var state = PeriodState.unknown;
    for (final attr in own) {
      final at = stateOfPeriod(day, attr.period);
      if (at == PeriodState.yes) {
        state = at;
        break;
      }
      if (at == PeriodState.maybe) state = at;
    }
    if (!state.possible) return Usable.no;
    var life = lifeOn(edge, day);
    if (passSuspended && const {LifeState.suspended, LifeState.offSeason, LifeState.maybeSuspended}.contains(life)) {
      life = LifeState.open;
    }
    return switch (life) {
      LifeState.suspended => Usable.suspended,
      LifeState.offSeason => Usable.offSeason,
      LifeState.maybeSuspended => Usable.maybe,
      LifeState.before || LifeState.closed => Usable.no,
      LifeState.maybeOpen => Usable.maybe,
      _ when state == PeriodState.maybe => Usable.maybe,
      _ => Usable.ok,
    };
  }

  /// 그날 그 칸의 주인 노선. 범위 날짜면 범위 내내 확실한(yes) 행의 노선이고, 없으면 null이다.
  /// [lineId]를 주면 그 노선의 사슬 행만 본다(같은 칸을 따로 가진 다른 노선은 보지 않음).
  String? ownerOn(String edge, DateSpan day, {String? lineId}) => ownerRowOn(edge, day, lineId: lineId)?.lineId;

  /// [ownerOn]의 행.
  NetAttr? ownerRowOn(String edge, DateSpan day, {String? lineId}) {
    final lineages = lineId == null ? null : {for (final attr in attrsOf(edge, lineId)) attr.lineageId};
    for (final attr in attrsOfEdge(edge)) {
      if (lineages != null && !lineages.contains(attr.lineageId)) continue;
      if (stateOfPeriod(day, attr.period) == PeriodState.yes) return attr;
    }
    return null;
  }

  /// [route]가 그날 [node]를 지나기만 한다: 그날 기간이 가능한 정차 행(`is_stop`)이 하나도 없다.
  /// 날짜를 모르면 정차 행이 아예 없을 때다. 분기점·옛 선형 이음처럼 앉은 채 지나는 자리다 (DESIGN §6.1).
  bool passesOn(String route, String node, DateSpan? day) => !stops(route).any(
      (stop) => stop.node == node && stop.isStop && (day == null || stateOfPeriod(day, stop.period).possible));

  /// 구간 수명에서 나온 날짜들. 이설의 선택지를 만들 때 쓴다.
  Iterable<String> lifeDates(String routeId) sync* {
    for (final hop in hops(routeId)) {
      for (final row in _life[hop.edge] ?? const <NetLife>[]) {
        yield row.period.fromLo;
        final to = row.period.toLo;
        if (to.compareTo(DateSpan.maxDate) < 0) yield dayBefore(to);
      }
    }
  }

  /// 단위마다 마지막 소속 행([attrAtEnd]와 같은 기준). 한 단위를 차례로 가진 노선이 여럿이면 지금(마지막) 노선의 것으로 센다 (DESIGN §2.8 E).
  /// 승계를 끄면 국철·JR에서 다른 회사로 넘어간 구간만 단위가 갈리고, 국철→JR·사철→사철 이관은 여전히 한 단위라 끔에도 필요하다.
  /// 노선별 역대 집계([scoreTable])와 노선 상세([lineDiagram])가 같은 표를 써서, 넘겨준 구간을 앞 노선에서 또 세지 않는다
  /// (足尾線 桐生–間藤 → わたらせ渓谷線: 머리 7.0 km와 띠·계통 44.1·51.1 km가 어긋났다, 10-2회차 D2)
  Map<int, NetAttr> latestOwnersOf({required bool carryover}) => carryover ? _latestOn : _latestOff;

  late final Map<int, NetAttr> _latestOn = _latestOwners(carryover: true);
  late final Map<int, NetAttr> _latestOff = _latestOwners(carryover: false);

  Map<int, NetAttr> _latestOwners({required bool carryover}) {
    final rows = <int, List<NetAttr>>{};
    for (final attr in data.attrs) {
      final unit = unitOf(attr.lineId, attr.edgeId, carryover: carryover);
      if (unit != null) (rows[unit.n] ??= []).add(attr);
    }
    return {for (final MapEntry(:key, :value) in rows.entries) key: attrAtEnd(value, latest: true)!};
  }

  /// 단위를 [lineId]가 마지막으로 가졌는가.
  bool ownsLast(String lineId, NetUnit unit, {required bool carryover}) =>
      (latestOwnersOf(carryover: carryover)[unit.n]?.lineId ?? lineId) == lineId;

  /// 기록한 (노선, 구간)의 단위. 승계 끔의 단위는 line_id가 이미 탑승일 기준이다.
  NetUnit? unitOf(String lineId, String edge, {required bool carryover}) {
    // 그 노선이 그 구간을 마지막으로 가진 때의 묶음이다(지금 자료는 행마다 같다)
    final row = attrAtEnd(attrsOf(edge, lineId), latest: true);
    if (row == null) return null;
    final key = '${carryover ? row.lineageId : row.carryoverGroup}:$edge';
    return (carryover ? _unitsOn : _unitsOff)[key];
  }
}
