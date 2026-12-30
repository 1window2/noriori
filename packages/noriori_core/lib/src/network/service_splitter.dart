import '../date/date_rules.dart';
import '../date/date_span.dart';
import '../date/period.dart';
import '../ids.dart';
import '../records/derived.dart';
import '../records/record.dart';
import 'leg_line.dart';
import 'network.dart';
import 'network_data.dart';
import 'ride_interpreter.dart';
import 'route_resolver.dart';

/// 운행 계통의 한 줄 노선도에 놓이는 역.
final class ServiceStop {
  const ServiceStop({
    required this.index,
    required this.node,
    required this.part,
    this.meters = 0,
    this.route = '',
    this.halts = true,
    this.onward,
    this.jumped = false,
    this.closes = false,
    this.forward = false,
  });

  /// 이 목록의 판은 적힌 차례로만 다닌다([NetServiceEdition.isForward]). 목록의 모든 줄이 같다.
  final bool forward;

  /// 고리의 끝 줄이다. 첫 줄과 같은 역이라 자리도 같다 ([ServiceSplitter.placeOf]).
  final bool closes;

  /// 앞 역(다른 역)에서 선로 연결로 곧장 넘어왔다 (伊予鉄 6号線: 城南線 西堀端 → 本町線 本町一丁目). 두 역 사이는 어느 부분의 구간도 아니다.
  final bool jumped;

  /// 다음 부분이 같은 역의 다른 노드에서 시작하면 그 노드 (長崎 住吉: 赤迫支線 끝과 本線 시작). 역 줄은 하나다.
  final String? onward;

  /// 정차하지 않는 역까지 넣은 전체 목록에서의 자리.
  final int index;
  final String node;

  /// 운행 계통의 시작에서 이 역까지의 거리.
  final int meters;

  /// 이 역까지 온 부분. 첫 역은 0이다.
  final int part;

  /// 이 역까지 온 부분의 공식 계통.
  final String route;

  /// 그날(날짜를 모르면 그 판의 기간에) 계통 열차가 서는 역이다. 화면은 선 역만 보이고, 구간 분해는 서지 않는 역까지 넣은 목록으로 한다.
  final bool halts;

  ServiceStop _with({bool? halts, String? onward, bool? closes}) => ServiceStop(
        index: index,
        node: node,
        part: part,
        meters: meters,
        route: route,
        halts: halts ?? this.halts,
        onward: onward ?? this.onward,
        jumped: jumped,
        closes: closes ?? this.closes,
        forward: forward,
      );
}

/// 운행 계통을 공식 구간으로 나눈다 (ARCHITECTURE `ServiceSplitter`, DESIGN §2.8 H).
final class ServiceSplitter {
  ServiceSplitter(this.network) : _resolver = RouteResolver(network);

  final Network network;
  final RouteResolver _resolver;

  /// 그날의 판. 그날이 확실한 판이 먼저이고, 없으면 그날일 수 있는(범위 날짜에 걸친) 판 중 가장 늦은 판이다. 날짜를 모르면 마지막(지금)
  /// 판이고, 그날 판이 없으면 null이다. 확실한지는 [possible]의 기간을 [surelyCovered]로 묻는다. 사람이 계통을 직접 골랐을 때만 확실하지 않은 판을 쓴다.
  NetServiceEdition? edition(NetService service, DateSpan? date) {
    if (service.editions.isEmpty) return null;
    if (date == null) return service.editions.last;
    NetServiceEdition? maybe;
    for (final edition in service.editions.reversed) {
      final state = stateOfPeriod(date, edition.period);
      if (state == PeriodState.yes) return edition;
      if (state == PeriodState.maybe) maybe ??= edition;
    }
    return maybe;
  }

  /// 그날일 수 있는 판(확실·아마, 기간 차례). 날짜를 모르면 마지막 판 하나다.
  List<NetServiceEdition> possible(NetService service, DateSpan? date) => date == null
      ? [if (service.editions.isNotEmpty) service.editions.last]
      : [
          for (final edition in service.editions)
            if (stateOfPeriod(date, edition.period).possible) edition,
        ];

  /// 화면에 그릴 판. 그날 판이 없으면 마지막 판을 그리고 역은 모두 고르지 못한다.
  NetServiceEdition? layout(NetService service, DateSpan? date) =>
      edition(service, date) ?? (service.editions.isEmpty ? null : service.editions.last);

  /// 판 [edition]의 부분 [part]를 끝에서 끝까지 편 길. 날짜를 모르면 경로를 날짜 없이 펼친다. 이설 구간이 있어 길을 못 고르면(嵯峨野線) 그 판의 마지막 날로 펼쳐 행을 그린다.
  /// 끝나지 않은 판은 지금 선형이다. 저장하는 기록의 날짜는 그대로 모름이다.
  Expansion expandPart(NetServicePart part, DateSpan? date, NetServiceEdition edition) {
    final first = _resolver.expand(part.routeId, part.from, part.to, date: date, direction: _laps(part));
    if (first.nodes.isNotEmpty) return first;
    // 그날 부분 안에 운휴 구간이 있으면(2011~2020년 常磐線) 그날 길로는 끝에서 끝까지 이어지지 않는다. 부분을 통째로 비우면 운휴와 상관없는
    // 역까지 사라지므로 운휴를 뺀 길로 편다. 그 길의 칸이 그날 다녔는지는 쓰는 쪽이 따로 본다
    if (date != null) {
      final whole = _resolver.expand(part.routeId, part.from, part.to, direction: _laps(part));
      if (whole.nodes.isNotEmpty) return whole;
    }
    return _resolver.expand(part.routeId, part.from, part.to, date: lastDay(edition), direction: _laps(part));
  }

  /// 판의 마지막 날. 끝나지 않은 판은 지금 선형을 고를 가장 늦은 날이다.
  static DateSpan lastDay(NetServiceEdition edition) {
    if (!edition.period.ended) return DateSpan.parse('9999-12-30');
    return DateSpan.parse(dayBefore(edition.period.toHi));
  }

  String? _laps(NetServicePart part) =>
      network.routes[part.routeId]?.closed == true && part.from == part.to ? seqUp : null;

  /// 한 줄 노선도의 역. 부분이 이어지는 역은 한 번만 나온다.
  ///
  /// [edition]을 주지 않으면 그날의 판([layout])이다. 정차하지 않는 역도 들어 있다([ServiceStop.halts]).
  /// 구간 분해([legs])는 이 전체 목록으로 해야 서지 않는 역에서 노선이 바뀌어도 맞게 나뉜다.
  ///
  /// 판의 정차역 가운데 그날 그 노선이 서지 않는 역은 서지 않는 역이다. 칸은 지금까지 있던 모든 역에서 나뉘어 있어, 모든 역에 서는 계통의
  /// 경로에는 옛 역(1989년에 옮긴 金山橋)도 끼어 있다. 날짜를 모르거나 그날이 판 밖이면 판의 기간에 한 번이라도 서는 역이다.
  List<ServiceStop> stops(NetService service, DateSpan? date, {NetServiceEdition? edition}) {
    final chosen = edition ?? layout(service, date);
    if (chosen == null) return const [];
    final on = date != null && stateOfPeriod(date, chosen.period).possible ? date : null;
    bool halts(String route, String node) => network.isShown(node) && chosen.halts(node) && _served(route, node, on, chosen);
    final stops = <ServiceStop>[];
    var meters = 0;
    for (final (index, part) in chosen.parts.indexed) {
      final expansion = expandPart(part, date, chosen);
      for (final (at, node) in expansion.nodes.indexed) {
        if (at > 0 && at <= expansion.edges.length) {
          meters += network.metersOf([expansion.edges[at - 1]], lineId: network.routes[part.routeId]!.lineId, date: date);
        }
        // 화면에 없는 점(富山의 分岐点)도 부분이 바뀌는 자리면 남긴다. 빼면 그 부분이 목록에서 사라져 앞뒤 칸이 다른 계통으로 적힌다
        final shown = network.isShown(node);
        final joint = (at == 0 && index > 0) || (at == expansion.nodes.length - 1 && index + 1 < chosen.parts.length);
        if (!shown && !joint) continue;
        if (stops.isNotEmpty && stops.last.node == node) {
          // 부분이 바뀌는 역은 앞뒤 어느 노선이든 서면 선다
          if (!stops.last.halts && halts(part.routeId, node)) stops.add(stops.removeLast()._with(halts: true));
          continue;
        }
        // 부분이 같은 역 묶음의 다른 노드로 넘어가면 한 역 줄로 두고, 다음 부분이 쓸 노드만 적는다
        if (at == 0 && stops.isNotEmpty && stops.last.part != index && network.sameStation(stops.last.node, node)) {
          final last = stops.removeLast();
          stops.add(last._with(halts: last.halts || halts(part.routeId, node), onward: node));
          continue;
        }
        stops.add(ServiceStop(
          index: stops.length,
          node: node,
          part: index,
          meters: meters,
          route: part.routeId,
          halts: halts(part.routeId, node),
          jumped: at == 0 && index > 0 && stops.isNotEmpty,
          forward: chosen.isForward,
        ));
      }
    }
    if (stops.length > 1) {
      final first = stops.first, last = stops.last;
      if (first.node == last.node || (service.closed && network.sameStation(first.node, last.node))) {
        stops[stops.length - 1] = last._with(closes: true);
        // 고리의 두 끝이 같은 역의 다른 노드면 마지막 부분은 첫 줄에서 그 노드로 탄다. 부분이 바뀌는 자리와 같은 꼴이다
        if (first.node != last.node && first.onward == null) stops[0] = first._with(onward: last.node);
      }
    }
    return stops;
  }

  /// 계통 [route]의 열차가 [node]에 [on]에(없으면 판 [edition]의 기간에) 서는가. 그 노선의 행이 하나도 없는 역은 판의 정차역 목록을 따른다. 행은 있는데
  /// 서지 않는 행뿐이면(신호장이던 때의 青山·巣子) 역이 아니다.
  bool _served(String route, String node, DateSpan? on, NetServiceEdition edition) {
    if (!network.hasRow([route], node)) return true;
    if (on != null) return network.stopsOn(route, node, on);
    return network.stops(route).any((stop) => stop.node == node && stop.isStop && overlap(stop.period, edition.period).possible);
  }

  /// 계통 열차가 서는 역만. 화면의 행이다. 거리와 자리는 전체 목록의 값 그대로다.
  List<ServiceStop> halts(NetService service, DateSpan? date, {NetServiceEdition? edition}) => [
        for (final stop in stops(service, date, edition: edition))
          if (stop.halts) stop,
      ];

  /// 그날 고를 수 있는 역. 날짜를 모르면 지금 판의 전부다. 그날 판이 없으면 없다.
  Set<String> openOn(NetService service, DateSpan? date) {
    final chosen = edition(service, date);
    if (chosen == null) return const {};
    return {for (final stop in stops(service, date, edition: chosen)) if (stop.halts) stop.node};
  }

  /// [stops]의 판이 고리로 도는가. 고리 계통([NetService.closed])도 고리가 되기 전 판(2004년 앞의 名城線)은 끝에서 끝까지 가는 한 줄이라,
  /// 판의 처음과 끝이 같은 역인지까지 본다.
  bool loops(NetService service, List<ServiceStop> stops) =>
      service.closed && stops.length > 1 && stops.last.closes;

  /// 고리를 도는 목록에서 [stop]의 자리. 고리의 끝 역은 첫 역과 같은 자리다. 그 밖의 역은 같은 역이 두 번 나와도(伊予鉄 1号線의 南堀端)
  /// 저마다 제 자리다.
  static int placeOf(List<ServiceStop> stops, ServiceStop stop) =>
      stop.index == stops.length - 1 && stops.last.closes ? 0 : stop.index;

  /// 두 자리가 같은 자리인가. 고리에서 출발과 도착이 같은 자리면 한 바퀴다.
  static bool samePlace(List<ServiceStop> stops, ServiceStop a, ServiceStop b) => placeOf(stops, a) == placeOf(stops, b);

  /// 고리를 도는 방향. 고리가 아니면 한 가지다. 적힌 차례로만 다니는 판([NetServiceEdition.isForward], 伊予鉄 1号線)과 한 방향 칸이 있는 고리(富山
  /// 3系統의 富山都心線)는 그쪽으로만 돈다.
  List<bool> turns(NetService service, List<ServiceStop> stops, DateSpan? date) {
    if (!loops(service, stops) || stops.first.forward) return const [true];
    final routeOf = {for (final stop in stops) stop.part: stop.route};
    for (var at = 0; at + 1 < stops.length; at++) {
      if (!_passes(stops[at + 1], stops[at], routeOf, stops.last.part, date)) return const [true];
    }
    return const [true, false];
  }

  /// 이웃한 두 자리를 [a]에서 [b]로 지날 수 있는가. 한 방향 칸이나 적힌 차례로만 다니는 판을 거스르면 거짓이다.
  bool _passes(ServiceStop a, ServiceStop b, Map<int, String> routeOf, int lastPart, DateSpan? date) {
    if (a.forward && b.index < a.index) return false;
    final part = _hop(a, b, lastPart);
    final route = routeOf[part];
    if (route == null || !network.hasOneWay(route)) return true;
    return network.oneWayBetween(route, _nodeOn(a, part, route), _nodeOn(b, part, route), date) != false;
  }

  /// [stop]을 그 부분의 구간으로 탈 때 쓰는 노드. 부분이 같은 역의 다른 노드에서 시작하면 그 노드다.
  String _nodeOn(ServiceStop stop, int part, String route) =>
      stop.onward != null && stop.part != part && network.stops(route).any((x) => x.node == stop.onward) ? stop.onward! : stop.node;

  /// 고른 두 역 사이의 역들. 화면이 범위를 칠한다. [stops]는 서지 않는 역까지 넣은 전체 목록이다.
  List<ServiceStop> path(
    NetService service,
    List<ServiceStop> stops,
    ServiceStop from,
    ServiceStop to, {
    DateSpan? date,
    bool up = true,
  }) =>
      _way(service, stops, from, to, date: date, up: up);

  /// 두 역 사이의 자리들. 한 방향 칸을 거스르면 그 계통이 실제로 도는 쪽으로 돌아간다: 고리는 도는 방향([turns])이고,
  /// 고리가 아니면 같은 역을 두 번 지나는 자리에서 갈아타며 잇는 가장 짧은 길이다 (大阪市電 21系統의 大阪港, 富山 6系統의 都心線).
  /// 적힌 차례로만 다니는 판으로 갈 수 없으면 길이 없다(비어 있다).
  List<ServiceStop> _way(
    NetService service,
    List<ServiceStop> stops,
    ServiceStop from,
    ServiceStop to, {
    required DateSpan? date,
    required bool up,
  }) {
    if (loops(service, stops)) return _walk(stops, from, to, closed: true, up: turns(service, stops, date).contains(up) ? up : !up);
    final straight = _walk(stops, from, to, closed: false, up: up);
    final routeOf = {for (final stop in stops) stop.part: stop.route};
    bool passes(ServiceStop a, ServiceStop b) => _passes(a, b, routeOf, stops.last.part, date);
    var refused = false;
    for (var at = 0; at + 1 < straight.length && !refused; at++) {
      refused = !passes(straight[at], straight[at + 1]);
    }
    if (!refused) return straight;
    // 역 하나를 지나는 값은 1, 같은 역의 다른 자리로 옮기는 값은 0이다
    final best = <int, int>{};
    final back = <int, int>{};
    final queue = [(stop: from.index, before: from.index, cost: 0)];
    while (queue.isNotEmpty) {
      var least = 0;
      for (var i = 1; i < queue.length; i++) {
        if (queue[i].cost < queue[least].cost) least = i;
      }
      final (stop: at, :before, :cost) = queue.removeAt(least);
      if (best.containsKey(at)) continue;
      best[at] = cost;
      back[at] = before;
      if (stops[at].node == to.node) {
        final way = [stops[at]];
        for (var i = at; i != from.index;) {
          i = back[i]!;
          way.add(stops[i]);
        }
        return way.reversed.toList();
      }
      for (final next in [at + 1, at - 1]) {
        if (next < 0 || next >= stops.length || best.containsKey(next)) continue;
        if (passes(stops[at], stops[next])) queue.add((stop: next, before: at, cost: cost + 1));
      }
      for (final same in stops) {
        if (same.index != at && same.node == stops[at].node) queue.add((stop: same.index, before: at, cost: cost));
      }
    }
    return from.forward ? const [] : straight;
  }

  /// 고른 두 역을 공식 구간 legs로 나눈다. 고리면 [up]이 역 순서 방향이다.
  ///
  /// [stops]는 서지 않는 역까지 넣은 전체 목록([ServiceSplitter.stops])이다. 정차역만 주면 서지 않는 역에서
  /// 노선이 바뀌는 곳(中央快速線의 代々木)을 놓친다. 이름은 저장 당시 라벨이다. 펼칠 수 없으면 null이다.
  List<RideLeg>? legs(
    NetService service,
    List<ServiceStop> stops,
    ServiceStop from,
    ServiceStop to, {
    required DateSpan? date,
    required String Function(String lineId) lineName,
    required String Function(String node) nodeName,
    bool up = true,
  }) {
    final path = _way(service, stops, from, to, date: date, up: up);
    if (path.length < 2) return null;
    final hops = [
      for (var at = 0; at + 1 < path.length; at++)
        path[at].node == path[at + 1].node ? _jump : _hop(path[at], path[at + 1], stops.last.part),
    ];
    // 부분 번호의 계통. 판마다 부분이 달라 운행 계통이 아니라 역 목록에서 읽는다
    final routeOf = {for (final stop in stops) stop.part: stop.route};
    final legs = <RideLeg>[];
    var begin = 0;
    for (var at = 1; at <= hops.length; at++) {
      if (at < hops.length && hops[at] == hops[begin]) continue;
      // 선로 연결로 곧장 넘어간 칸과 같은 역의 다른 자리로 옮긴 칸은 구간이 아니다
      if (hops[begin] == _jump) {
        begin = at;
        continue;
      }
      final slice = path.sublist(begin, at + 1);
      final route = network.routes[routeOf[hops[begin]]]!;
      // 부분이 같은 역의 다른 노드에서 시작하면 그 노드로 탄다. 반대 방향이면 끝 역 쪽이다
      String nodeOn(ServiceStop stop) => _nodeOn(stop, hops[begin], route.id);
      legs.add(
        RideLeg(
          seq: legs.length,
          lineId: LineId(route.lineId),
          routeId: RouteId(route.id),
          fromNode: NodeId(nodeOn(slice.first)),
          toNode: NodeId(nodeOn(slice.last)),
          direction: _direction(route, slice, date),
          // 이름표만 그날 화면 노선(이관 뒤면 그날 주인, 구간 한정 소속이면 그 소속)이다. 저장 ID는 계통의 노선 그대로다 (DESIGN §6.1)
          lineLabel: lineName(legLineOf(
            network,
            RouteResolver(network).record(route.id, nodeOn(slice.first), nodeOn(slice.last), date: network.rideDate(date)),
            route.id,
            network.rideDate(date),
          ).shown),
          fromLabel: nodeName(slice.first.node),
          toLabel: nodeName(slice.last.node),
        ),
      );
      begin = at;
    }
    return legs;
  }

  /// 고른 두 끝이 [legs]의 두 끝인가. 끝이 선로 연결로 곧장 넘어간 칸의 바깥쪽이면(伊予鉄 6号線: 南堀端 → 本町一丁目) 그 칸은 구간이 아니라 [legs]는
  /// 그 앞 역(西堀端)에서 끝난다. 그 역은 지나갔을 뿐 타거나 내린 역이 아니므로 그 끝은 거짓이다.
  ({bool from, bool to}) endsRidden(
    NetService service,
    List<ServiceStop> stops,
    ServiceStop from,
    ServiceStop to, {
    required DateSpan? date,
    bool up = true,
  }) {
    final path = _way(service, stops, from, to, date: date, up: up);
    if (path.length < 2) return (from: true, to: true);
    bool rides(ServiceStop a, ServiceStop b) => a.node == b.node || _hop(a, b, stops.last.part) != _jump;
    return (from: rides(path[0], path[1]), to: rides(path[path.length - 2], path.last));
  }

  /// 구간이 아닌 칸(선로 연결로 곧장 넘어간 [ServiceStop.jumped], 같은 역의 다른 자리)의 부분 번호.
  static const _jump = -1;

  /// 두 역 사이가 어느 부분인가. 번호가 큰 쪽 역이 그 부분에 들어 있다.
  int _hop(ServiceStop a, ServiceStop b, int lastPart) {
    final gap = a.index - b.index;
    if (gap == 1 || gap == -1) {
      final later = a.index > b.index ? a : b;
      return later.jumped ? _jump : later.part;
    }
    return lastPart; // 고리를 넘어가는 칸의 번호 큰 쪽 역은 고리의 끝, 곧 첫 역이다
  }

  /// 닫힌 계통은 짧은 쪽이 아니라 그 구간을 지나는 방향을 남긴다.
  String? _direction(NetRoute route, List<ServiceStop> slice, DateSpan? date) {
    if (!route.closed) return null;
    final want = [for (final stop in slice) stop.node];
    for (final direction in const [seqUp, seqDown]) {
      final nodes = _resolver.expand(route.id, want.first, want.last, date: date, direction: direction).nodes;
      final shown = nodes.where(network.isShown).toList();
      if (shown.length == want.length && _same(shown, want)) return direction;
    }
    return seqUp;
  }

  bool _same(List<String> a, List<String> b) {
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  List<ServiceStop> _walk(
    List<ServiceStop> stops,
    ServiceStop from,
    ServiceStop to, {
    required bool closed,
    required bool up,
  }) {
    if (!closed) {
      final lo = from.index < to.index ? from.index : to.index;
      final hi = from.index < to.index ? to.index : from.index;
      final slice = stops.sublist(lo, hi + 1);
      return from.index < to.index ? slice : slice.reversed.toList();
    }
    // 고리의 끝 역은 첫 역과 같으므로 한 번만 돈다
    final ring = stops.last.closes ? stops.sublist(0, stops.length - 1) : stops;
    final size = ring.length;
    final step = up ? 1 : size - 1;
    // 같은 역이 두 번 나오는 고리(伊予鉄 1号線의 南堀端)가 있어 역이 아니라 자리로 찾는다
    var at = placeOf(stops, from);
    final end = placeOf(stops, to);
    final path = <ServiceStop>[ring[at]];
    do {
      at = (at + step) % size;
      path.add(ring[at]);
    } while (at != end && path.length <= size);
    return path;
  }

  /// 운행 계통으로 입력한 기록. 저장 뒤에는 평범한 기록이고 `service_id`는 표시용이다.
  ///
  /// 길이 둘 이상인 구간(`needs_input`)도 받는다. 역 선택기의 저장과 같은 규칙이다: 저장하고 수정 화면에서
  /// 답한다 (DESIGN §2.8 상태표). 입력 화면이 그런 구간에서 저장 단추를 켜므로 여기서 거르면 저장이 늘 실패한다
  /// (9회차 4차 점검 R4B-23). 펼치지 못하는 구간(`invalid`·`unknown_ref`)은 기록이 되지 않는다.
  Ride? ride(
    NetService service,
    List<RideLeg> legs, {
    required RideId id,
    required String? dateInput,
    required String datasetVersion,
    required String deviceId,
    required int now,

    /// 두 끝에서 타고 내렸는가 ([endsRidden]).
    bool fromAlighted = true,
    bool toAlighted = true,
  }) {
    final ride = Ride(
      rideId: id,
      legs: legs,
      fromAlighted: fromAlighted,
      toAlighted: toAlighted,
      datasetVersion: datasetVersion,
      createdAt: now,
      updatedAt: now,
      deviceId: deviceId,
      dateInput: dateInput,
      serviceId: ServiceId(service.id),
    );
    final derived = RideInterpreter(network).ride(ride);
    return derived.status == ResolveStatus.ok || derived.awaitsAnswer ? ride : null;
  }
}

/// 한 공식 노선에서 달린 거리. 저장 전 요약에 쓴다 (DESIGN §8).
final class ServiceLegSummary {
  const ServiceLegSummary(this.lineId, this.km10);

  final String lineId;
  final int km10;
}

/// 같은 노선이 이어지면 한 줄로 합친다.
List<ServiceLegSummary> summarizeLegs(RideDerived derived) {
  final rows = <ServiceLegSummary>[];
  for (final leg in derived.legs) {
    if (rows.isNotEmpty && rows.last.lineId == leg.lineId.value) {
      rows[rows.length - 1] = ServiceLegSummary(leg.lineId.value, rows.last.km10 + leg.km10);
    } else {
      rows.add(ServiceLegSummary(leg.lineId.value, leg.km10));
    }
  }
  return rows;
}
