import '../date/date_rules.dart';
import '../date/date_span.dart';
import '../date/period.dart';
import '../records/derived.dart';
import '../records/record.dart';
import 'journey_boundary.dart';
import 'leg_line.dart';
import 'network.dart';
import 'network_data.dart';
import 'route_resolver.dart';

part 'journey_choices.dart';
part 'stored_journey.dart';

/// 경로의 한 구간. 한 계통 위를 달린다.
final class JourneyLeg {
  const JourneyLeg({
    required this.lineId,
    required this.routeId,
    required this.from,
    required this.to,
    required this.meters,
    this.direction,
  });

  /// 그날 이 구간 모든 칸의 주인 노선(계통의 노선). 날짜가 정해진 흐름은 그날 소속만 쓴다 (v1.1.0 그날 설계 §2.6).
  final String lineId;
  final String routeId;
  final String from;
  final String to;
  final int meters;

  /// 닫힌 계통(고리)에서 길이 도는 방향(`seq_up`·`seq_down`). 닫히지 않은 계통은 null이다. 고리의 긴 쪽을 도는 후보도
  /// 펼치기·경계 판정·이름·저장이 같은 칸을 보게 한다 (v1.1.0 경로 후보 설계 §1.6).
  final String? direction;

  @override
  bool operator ==(Object other) =>
      other is JourneyLeg &&
      other.lineId == lineId &&
      other.routeId == routeId &&
      other.from == from &&
      other.to == to &&
      other.meters == meters &&
      other.direction == direction;

  @override
  int get hashCode => Object.hash(lineId, routeId, from, to, meters, direction);
}

/// 경유역이 한 계통 구간 가운데라 같은 계통을 두 구간으로 쪼갠 경계 (v1.1.0 경로 후보 설계 §2.3·§10-1).
final class ViaSplit {
  const ViaSplit(this.boundary, {required this.glue, required this.change});

  /// 경계 번호(앞 구간 boundary, 뒤 구간 boundary + 1).
  final int boundary;

  /// 「내림」을 끄면 두 구간을 한 구간으로 붙일 수 있다: 같은 계통·같은 방향이고 붙인 구간을 다시 펼친 칸이 두 구간 칸의 이음과 같다.
  /// 길찾기가 노선망을 보고 정한다. 저장·이름 날이 같은 값을 쓴다.
  final bool glue;

  /// 그 경유에서 「여기서 환승」을 켰다. V 경계 스위치의 처음 값이다.
  final bool change;

  @override
  bool operator ==(Object other) => other is ViaSplit && other.boundary == boundary && other.glue == glue && other.change == change;

  @override
  int get hashCode => Object.hash(boundary, glue, change);
}

/// 이관 이음매(같은 옛 노선의 칸이 그날 두 노선으로 나뉜 자리)에서 이어 달린 경계. [raw]는 이관일의 EDTF 꼴이다.
/// 10년·범위처럼 하루·달·해로 말할 수 없으면 null이다(날짜 없이 적음, v1.1.0 그날 설계 §2.3).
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
  const Journey(
    this.legs, {
    this.day,
    this.dated = false,
    this.seams = const [],
    this.detour = const [],
    this.viaSplits = const [],
    this.cost = 0,
    this.edges = const [],
  });

  final List<JourneyLeg> legs;

  /// 길을 찾은 망의 날. 입력한 날(정규화한 탑승일), 날짜 모름이면 오늘(또는 두 끝이 함께 선 마지막 날),
  /// 기준일 이전 원문이면 기준일, 그래도 길이 없어 모든 날로 넓혔으면 null이다.
  /// 경계 판정(`judgeBoundary`)이 같은 날로 정차·연결을 본다 (v1.1.0 설계 §3.2).
  final DateSpan? day;

  /// [day]가 입력한 날인가. 날짜 모름이면 거짓이다. 그때 [day]는 길을 찾을 망일 뿐이라 경계의 정차는 구조로 본다
  /// (v1.1.0 설계 §13.4).
  final bool dated;

  /// 경계마다(앞 구간 i, 뒤 구간 i + 1) 이관 이음매로 이어 달렸으면 그 정보. 비어 있으면 이음매가 없다.
  final List<SeamInfo?> seams;

  /// 날짜가 있고 그날 운휴·비시즌 칸 때문에 길이 돌아갔으면 그 칸의 노선들(그날 노선, 노선 표 순서).
  final List<String> detour;

  /// 경유역에서 같은 계통을 쪼갠 경계들(V). 경계 번호 차례다.
  final List<ViaSplit> viaSplits;

  /// 운행계통 이음을 환승으로 세지 않는 비용(칸 거리 + 환승 3000 m, `C_alt`). 후보 정렬·거르기가 쓴다. 같음 판정에 넣지 않는다.
  final int cost;

  /// 구간마다 지난 칸 ID(차례대로). 후보의 「칸 열」이다. 같음 판정에 넣지 않는다(구간이 정하면 칸도 정해진다).
  final List<List<String>> edges;

  /// 경계 [index]의 이음매.
  SeamInfo? seamAt(int index) => index < seams.length ? seams[index] : null;

  /// 경계 [index]가 경유 쪼갬이면 그것.
  ViaSplit? viaAt(int index) {
    for (final split in viaSplits) {
      if (split.boundary == index) return split;
    }
    return null;
  }

  int get meters => legs.fold(0, (sum, leg) => sum + leg.meters);

  /// 칸 열 (칸, 노선). 후보를 고른 것을 질의가 바뀌어도 알아보는 열쇠다 (v1.1.0 경로 후보 설계 §3.4).
  String get pathKey => [
    for (final (i, leg) in legs.indexed)
      for (final edge in i < edges.length ? edges[i] : const <String>[]) '$edge/${leg.lineId}',
  ].join(',');

  /// 같은 구간·같은 날이면 같은 경로다. 화면이 경로를 열쇠로 경계 판정을 기억한다.
  @override
  bool operator ==(Object other) {
    if (other is! Journey ||
        other.day != day ||
        other.dated != dated ||
        other.legs.length != legs.length ||
        other.seams.length != seams.length ||
        other.detour.length != detour.length ||
        other.viaSplits.length != viaSplits.length) {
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
    for (var i = 0; i < viaSplits.length; i++) {
      if (other.viaSplits[i] != viaSplits[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode =>
      Object.hash(day, dated, Object.hashAll(legs), Object.hashAll(seams), Object.hashAll(detour), Object.hashAll(viaSplits));
}

/// 끝 역에서 길을 못 찾은 까닭.
enum JourneyMissReason {
  none,

  /// 그날 그 역에 서는 노선이 없다.
  noStop,

  /// 그 역의 노선이 그날 운휴·비시즌이다.
  suspended,
}

/// 길이 없다. 날짜가 있으면 끝 역마다 까닭과, 운휴 칸을 지나면 길이 나오는 노선들을 싣는다 (v1.1.0 그날 설계 §2.5).
final class JourneyMiss extends JourneyResult {
  const JourneyMiss({
    this.from = JourneyMissReason.none,
    this.to = JourneyMissReason.none,
    this.suspendedLines = const [],
    this.via = false,
  });

  final JourneyMissReason from;
  final JourneyMissReason to;
  final List<String> suspendedLines;

  /// 경유역 때문에만 길이 없다(경유 없이는 길이 있다).
  final bool via;

  @override
  bool operator ==(Object other) =>
      other is JourneyMiss &&
      other.from == from &&
      other.to == to &&
      other.via == via &&
      other.suspendedLines.join('\u0000') == suspendedLines.join('\u0000');

  @override
  int get hashCode => Object.hash(from, to, via, Object.hashAll(suspendedLines));
}

/// 찾기 한 번이 길 위에 쌓는 값. 비교 키([_Cost])는 찾기 종류마다 이것으로 만든다.
///
/// - [weighted]: 그 찾기의 거리 비용(첫 후보·alt는 칸 거리 + 환승, trunk는 新幹線 칸이 0)
/// - [real]: 칸의 실제 거리 합
/// - [stale]: 범위 끝에 자기 노선이 갖지 않는 칸 수
/// - [joins]: 운행계통 이음 수의 음수(많을수록 앞)
/// - [shink]: 新幹線 칸 수
/// - [alt]: 운행계통 이음을 환승으로 세지 않는 비용(`C_alt`)
typedef _Tally = ({int weighted, int real, int stale, int joins, int shink, int alt});

const _Tally _zero = (weighted: 0, real: 0, stale: 0, joins: 0, shink: 0, alt: 0);

/// 힙의 한 상태. 비교 키는 (비용 네 칸, 노선 표 자리, 계통, 노드, 막 탄 상태, 경유 층)의 전순서다 (그날 설계 §2.4,
/// 경로 후보 설계 §1.2).
final class _Step {
  const _Step(
    this.cost,
    this.tally,
    this.suspended,
    this.rank,
    this.node,
    this.routeId, {
    required this.fresh,
    required this.layer,
    this.edge,
  });

  final _Cost cost;
  final _Tally tally;

  /// 지나온 운휴·비시즌 칸 수. 비교 키가 아니다(운휴를 지나는 찾기의 결과가 운휴 칸을 썼는지 알려고 든다).
  final int suspended;
  final int rank;
  final String node;
  final String routeId;

  /// 이 노드에서 막 탔다(그 계통으로 아직 달리지 않음). 막 탄 상태에서는 다시 갈아타지 않는다:
  /// 길이 0인 구간이 빠지면서 그날 서지 않는 자리에서 출발·환승하는 것처럼 보이게 된다(불변식 C).
  final bool fresh;

  /// 지난 경유역 수(경유 층).
  final int layer;

  /// 이 상태로 타고 온 칸. 환승·다시 타기·출발이면 null이다. 비교 키가 아니다.
  final String? edge;

  int compareTo(_Step other) {
    final by = _order(cost, other.cost);
    if (by != 0) return by;
    if (rank != other.rank) return rank.compareTo(other.rank);
    final route = routeId.compareTo(other.routeId);
    if (route != 0) return route;
    final at = node.compareTo(other.node);
    if (at != 0) return at;
    if (fresh != other.fresh) return fresh ? 1 : -1;
    return layer.compareTo(other.layer);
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

/// 그날 소속·그날 서는 노드만으로 두 역을 잇는다 (v1.1.0 그날 설계 §2).
///
/// - 하루·범위 날짜: 그날 망. 운휴·비시즌 칸은 지나지 않고, 그 칸 때문에 돌아가면 [Journey.detour]에 적는다.
/// - 날짜 모름: 오늘 망 → 두 끝 역이 함께 선 마지막 날의 망 → 모든 날의 망. 앞의 둘은 운휴 칸도 지난다.
/// - 기준일 이전 원문: 오늘 대신 기준일 망부터 찾는다. 저장은 날짜 모름이다.
///
/// [via]는 차례대로 지날 경유역(역 묶음으로 본다), [viaChange]는 경유마다 「여기서 환승」이다. 켜면 그 역에서 내리거나
/// 갈아타는 길만 찾고, 같은 계통을 그 역에서 다시 타는 것도 환승으로 친다 (v1.1.0 경로 후보 설계 §2.2).
///
/// 짜임: 그날 망([_Graph], 날마다 한 번 만들고 기억), 그날 노드 상태([_Rules]), 한 망 찾기([_search])로 나눈다.
/// 경로 후보([JourneyChoiceRun])는 같은 망·같은 규칙 위에 뺀 칸·비용 종류만 바꿔 찾는다.
JourneyResult planJourney(
  Network network,
  String from,
  String to, {
  DateSpan? date,
  required String today,
  List<String> via = const [],
  List<bool> viaChange = const [],
}) {
  final ask = _Ask.of(network, via, viaChange);
  final found = _plan(network, from, to, date: date, today: today, ask: ask);
  if (found is JourneyMiss && via.isNotEmpty) {
    // 경유 때문에만 길이 없는지: 경유 없이 같은 날짜 사슬로 한 번 더 본다
    if (_plan(network, from, to, date: date, today: today, ask: const _Ask()) is Journey) {
      return JourneyMiss(from: found.from, to: found.to, suspendedLines: found.suspendedLines, via: true);
    }
  }
  return found;
}

JourneyResult _plan(Network network, String from, String to, {DateSpan? date, required String today, required _Ask ask}) {
  final day = network.rideDate(date);
  if (day != null) return _planDated(network, from, to, day, date, ask);
  // 날짜 모름: 원문이 기준일보다 이르면 기준일 망, 아니면 오늘 망부터. 운휴 칸도 지난다(그날을 모르므로)
  final first = DateSpan.parse(date == null ? today : network.floorDate);
  final one = _search(network, from, to, first, date, dated: false, allowSuspended: true, ask: ask);
  if (one != null) return one.journey;
  final last = _lastSharedDay(network, from, to);
  if (last != null && last.compareTo(first.lo) < 0 && last.compareTo(network.floorDate) >= 0) {
    final half = _search(network, from, to, DateSpan.parse(last), date, dated: false, allowSuspended: true, ask: ask);
    if (half != null) return half.journey;
  }
  final all = _search(network, from, to, null, date, dated: false, ask: ask);
  return all?.journey ?? const JourneyMiss();
}

/// 날짜가 있는 찾기 (N4). 운휴 칸까지 넣어 먼저 찾고, 그 길이 운휴 칸을 지나지 않으면 그대로 답이다(운휴를 뺀 망은 부분 망이라
/// 같은 길이 가장 짧다). 지나면 운휴를 뺀 망에서 다시 찾아, 길이 돌아가면 우회로, 없으면 운휴로 안내한다.
JourneyResult _planDated(Network network, String from, String to, DateSpan day, DateSpan? date, _Ask ask) {
  final around = _search(network, from, to, day, date, dated: true, allowSuspended: true, ask: ask);
  if (around != null && around.suspended == 0) return around.journey;
  final found = around == null ? null : _search(network, from, to, day, date, dated: true, ask: ask);
  if (found != null) {
    if (found.weighted <= around!.weighted) return found.journey;
    return found.journey.withDetour(_suspendedLines(network, around.journey, day));
  }
  return JourneyMiss(
    from: _missAt(network, from, day),
    to: _missAt(network, to, day),
    suspendedLines: around == null ? const [] : _suspendedLines(network, around.journey, day),
  );
}

extension on Journey {
  Journey withDetour(List<String> lines) =>
      Journey(legs, day: day, dated: dated, seams: seams, detour: lines, viaSplits: viaSplits, cost: cost, edges: edges);
}

/// 운휴 칸까지 지나 찾은 길에서 그날 운휴·비시즌인 칸의 노선들. 노선 표 순서다.
List<String> _suspendedLines(Network network, Journey journey, DateSpan day) {
  final lines = <String>{};
  for (final leg in journey.legs) {
    final edges = RouteResolver(network).record(leg.routeId, leg.from, leg.to, date: day, direction: leg.direction).edges;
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
/// [edge]는 그 칸의 ID다(후보 찾기가 칸을 뺀다).
typedef _Hop = ({String routeId, String node, String edge, int meters, int stale, int shink, int suspended});

/// 이관 이음 칸: (X, A)에서 B로 e2([edge])를 타고 Y로 나간다. e2가 빠지면 이 이음도 못 쓴다.
typedef _Seam = ({String routeId, String node, String edge, int meters, int stale, int shink, int suspended, SeamInfo info});

/// 그날 망. 역 묶음과, 역마다 그날 노선 자신이 가진 칸으로 지나는 계통의 이웃, 이관 이음 칸이다.
/// 운휴·비시즌 칸도 표시를 달아 함께 든다. 한 망으로 운휴를 지나는 찾기와 빼는 찾기를 모두 한다.
final class _Graph {
  _Graph(this.members, this.next, this.seams, this.serviceJoins);

  /// 묶음 → 그 묶음의 노드.
  final Map<String, List<String>> members;

  /// 노드 → (계통, 건너편 노드, 거리, …). 그 방향으로 갈 수 있는 것만 든다.
  final Map<String, List<_Hop>> next;

  /// `노드\u0000계통` → 그 자리에서 이어 달릴 이음 칸.
  final Map<String, List<_Seam>> seams;

  /// 운행계통 이음: 그날 판이 맞는 운행계통의 이웃한 두 부분이 같은 노드에서 다른 계통으로 이어진다.
  /// `노드\u0000앞 계통\u0000뒤 계통`(양쪽 차례 모두)이다 (v1.1.0 경로 후보 설계 §1.2).
  final Set<String> serviceJoins;
}

/// 선로망마다 최근에 쓴 날의 그래프. 세션 안에서 선로망은 바뀌지 않으므로 같은 날이면 다시 만들지 않는다.
/// 찾기 한 번이 전 계통의 칸을 훑지 않게 한다 (9회차 4차 점검 R4B-24).
final _graphs = Expando<Map<String, _Graph>>('journey graphs');

/// 기억해 두는 날 수. 날짜 모름 찾기가 오늘·두 끝이 함께 선 마지막 날·「모든 날」을 쓴다.
const _graphsKept = 6;

/// 선로망마다 기억할 날 수를 바꾼 값. 작업 isolate는 메모리를 아끼려고 둘만 둔다 (v1.1.0 경로 후보 설계 §3.5).
final _keptOf = Expando<int>('journey graphs kept');

/// [network]의 그날 망을 [count]개까지 기억한다.
void keepJourneyGraphs(Network network, int count) => _keptOf[network] = count;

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
  while (kept.length > (_keptOf[network] ?? _graphsKept)) {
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
        (next[hop.a] ??= []).add((
          routeId: route,
          node: hop.b,
          edge: hop.edge,
          meters: meters,
          stale: stale,
          shink: shink,
          suspended: suspended,
        ));
      }
      if (!oneWay || network.passable(route, hop.edge, hop.b, hop.a, day)) {
        (next[hop.b] ??= []).add((
          routeId: route,
          node: hop.a,
          edge: hop.edge,
          meters: meters,
          stale: stale,
          shink: shink,
          suspended: suspended,
        ));
      }
    }
  }
  final seams = day == null ? const <String, List<_Seam>>{} : _seamsOf(network, day, staleOf);
  return _Graph(members, next, seams, _serviceJoinsOf(network, day));
}

/// 그날 운행계통 이음. 그날 다녔는지 확실한 것만 센다(범위 날짜에 걸친 판은 후보 차례를 바꾸지 않는다). 모든 날의 망(null)이면
/// 확실히 다닌 날이 있는 판이다.
Set<String> _serviceJoinsOf(Network network, DateSpan? day) {
  final out = <String>{};
  for (final service in network.data.services) {
    final joins = <String, List<NetPeriod>>{};
    for (final edition in service.editions) {
      if (day != null && !stateOfPeriod(day, edition.period).possible) continue;
      final parts = edition.parts;
      for (var k = 0; k + 1 < parts.length; k++) {
        final p = parts[k];
        final q = parts[k + 1];
        if (p.to != q.from || p.routeId == q.routeId) continue;
        (joins['${p.to}\u0000${p.routeId}\u0000${q.routeId}'] ??= []).add(edition.period);
        (joins['${p.to}\u0000${q.routeId}\u0000${p.routeId}'] ??= []).add(edition.period);
      }
    }
    for (final MapEntry(key: join, value: periods) in joins.entries) {
      if (surelyCovered(day, periods)) out.add(join);
    }
  }
  return out;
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
                edge: h2.edge,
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
      final previous = network
          .attrsOfEdge(edge)
          .where((row) => row.lineId == now.lineId && row.lineageId == now.lineageId && row.period.toLo == now.period.fromLo && row != now);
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
  bool stands(String route, String node) => _standing.putIfAbsent('$node\u0000$route', () => network.stopsOn(route, node, day));

  /// 정차 행은 그날 기간 안인데 서지 않는다(정차 공백). 그 자리에서는 갈아타지 않는다.
  bool idle(String route, String node) =>
      _idling.putIfAbsent('$node\u0000$route', () => !stands(route, node) && !network.passesOn(route, node, day));

  /// 다른 노드로 걸어 갈아타면 두 끝 모두 서야 하고, 같은 노드면 둘 다 정차 공백이 아니어야 한다.
  bool canChange(String x, String a, String y, String b) => x != y ? stands(a, x) && stands(b, y) : !idle(a, x) && !idle(b, x);

  /// [previous]에서 와서 [node]에 서서 내릴 수 있다: 그날 서고, 한 방향 정차가 그 방향의 내림을 막지 않는다.
  /// 경유에서 같은 계통을 다시 탈 때 본다. 경계 판정의 통과 고정과 같은 규칙이다 (경로 후보 설계 §10-2).
  bool arrives(String route, String node, String? previous) =>
      stands(route, node) && (previous == null || !_refuses(route, node, from: previous, to: node, departing: false));

  /// [node]에서 [toward]로 떠나며 탈 수 있다(한 방향 정차가 막지 않는다).
  bool leaves(String route, String node, String toward) => !_refuses(route, node, from: node, to: toward, departing: true);

  bool _refuses(String route, String node, {required String from, required String to, required bool departing}) {
    final row = network.stopDirectionOf(route, node, day);
    if (row == null) return false;
    final a = network.seqAt(route, from, day, near: network.seqAt(route, to, day));
    final b = a == null ? null : network.seqAt(route, to, day, near: a);
    if (a == null || b == null || a == b) return false;
    return row.refuses(a < b ? seqUp : seqDown, departing: departing);
  }
}

// ── 한 망 찾기 ───────────────────────────────────────────────────────────

/// 갈아타기 한 번을 이만큼의 거리로 친다. 조금 돌더라도 환승이 적은 길을 고른다. 시험을 맞추려고 바꾸지
/// 않는다(DESIGN §6.1).
const _transferMeters = 3000;

/// 추정 시간에 맞춘 新幹線 줄기 찾기([_CostKind.timedTrunk])의 환승 한 번. 추정 시간([estimatedMinutes])의 환승 시간을 재래선 거리로
/// 바꾼 값이다(10분 = 8.3 km).
const _timedTransferMeters = transferMinutes * railKmh * 1000 ~/ 60;

/// 경로 단위로 누적되는 비교 키 (§2.4). 앞에서부터 사전식으로 본다. 네 칸의 뜻은 찾기 종류마다 다르다([_costOf]).
typedef _Cost = (int, int, int, int);

/// 사전식 비교. 음수면 [a]가 앞이다.
int _order(_Cost a, _Cost b) {
  if (a.$1 != b.$1) return a.$1 < b.$1 ? -1 : 1;
  if (a.$2 != b.$2) return a.$2 < b.$2 ? -1 : 1;
  if (a.$3 != b.$3) return a.$3 < b.$3 ? -1 : 1;
  if (a.$4 != b.$4) return a.$4 < b.$4 ? -1 : 1;
  return 0;
}

bool _better(_Cost cost, _Cost? held) => held == null || _order(cost, held) < 0;

/// 찾기의 비용 종류 (v1.1.0 경로 후보 설계 §1.2).
enum _CostKind {
  /// 첫 후보: (거리 + 환승, 묵은 칸, −운행계통 이음, 新幹線 칸). 이음 수는 정확히 같은 비용의 동률만 가른다.
  first,

  /// 다른 후보: 운행계통 이음의 환승 무게만 0. 이음 수 키는 늘 0이다(무게 0인 비용에서 음수 키는 동률 깨기를 흔든다).
  alt,

  /// 新幹線 줄기 뿌리: 新幹線 칸 무게 0, 동률은 실제 거리. 라벨마다 `C_alt`를 들고 상한을 넘으면 버린다.
  trunk,

  /// 1번으로 올릴 수 있는 거리([preferMinMeters] 이상)의 줄기 뿌리: 칸 거리를 종별 속도([_kmhOf])로 재래선 거리에 맞추고(新幹線 1 km는
  /// 재래선 1/4 km), 환승은 [_timedTransferMeters]다. 거리 상한이 없다. 新幹線 무게를 0으로 두면 상한 없이는 거꾸로 돌아가서라도
  /// 新幹線만 탄다(大阪→福井를 東京으로 돈다).
  timedTrunk,
}

/// 찾기 조건. 기본값이면 경유 없는 첫 후보 찾기다.
final class _Ask {
  const _Ask({
    this.kind = _CostKind.first,
    this.banned = const {},
    this.via = const [],
    this.viaChange = const [],
    this.cap,
    this.only,
  });

  /// 경유역 원문(노드 ID)을 그 역 묶음의 노드 집합으로 바꾼다.
  factory _Ask.of(Network network, List<String> via, List<bool> viaChange) => via.isEmpty
      ? const _Ask()
      : _Ask(
          via: [for (final node in via) network.stationNodes(node)],
          viaChange: [for (var i = 0; i < via.length; i++) i < viaChange.length && viaChange[i]],
        );

  _Ask copy({_CostKind? kind, Set<String>? banned, int? cap, Set<String>? only}) => _Ask(
        kind: kind ?? this.kind,
        banned: banned ?? this.banned,
        via: via,
        viaChange: viaChange,
        cap: cap ?? this.cap,
        only: only ?? this.only,
      );

  final _CostKind kind;

  /// 뺀 칸.
  final Set<String> banned;

  /// 경유 역 묶음의 노드 집합, 차례대로.
  final List<Set<String>> via;

  /// 경유마다 「여기서 환승」.
  final List<bool> viaChange;

  /// trunk 가지치기 상한(`C_alt`).
  final int? cap;

  /// 허용 칸: `칸\u0000계통`. 있으면 이 밖의 칸(이관 이음 칸 포함)은 타지 않는다. 사용자가 경로 그림에서 고른 갈래의 조합을
  /// 검증하는 찾기다(조합 칸 열만 허용, v1.1.0-route-tree.md §5.2).
  final Set<String>? only;
}

/// [Journey.edges]와 짝인 허용 칸 열쇠.
String _onlyKey(String edge, String route) => '$edge\u0000$route';

_Cost _costOf(_CostKind kind, _Tally t) => switch (kind) {
  _CostKind.first => (t.weighted, t.stale, t.joins, t.shink),
  _CostKind.alt => (t.weighted, t.stale, 0, t.shink),
  _CostKind.trunk || _CostKind.timedTrunk => (t.weighted, t.real, t.stale, 0),
};

/// 찾은 길과 그 비용(찾기 종류의 거리 비용), 지난 운휴·비시즌 칸 수.
typedef _Found = ({Journey journey, int weighted, int suspended});

/// 되짚기 한 걸음: 앞 상태와, 이 상태로 온 움직임의 칸(칸을 타지 않은 환승·다시 타기면 null)·이음매.
typedef _Back = ({String node, String route, bool fresh, int layer, SeamInfo? seam, String? edge});

/// 한 망에서 찾는다. [day]가 null이면 모든 날의 망이다. [allowSuspended]면 운휴·비시즌 칸도 지난다.
_Found? _search(
  Network network,
  String from,
  String to,
  DateSpan? day,
  DateSpan? date, {
  required bool dated,
  bool allowSuspended = false,
  _Ask ask = const _Ask(),
}) {
  final groups = network.data.nodeGroups;
  final graph = _graphOf(network, day);
  final next = graph.next;
  final rules = _Rules(network, day);
  final kind = ask.kind;
  final banned = ask.banned;
  final via = ask.via;
  final viaChange = ask.viaChange;
  final cap = kind == _CostKind.trunk ? ask.cap : null;
  final change = kind == _CostKind.timedTrunk ? _timedTransferMeters : _transferMeters;
  final only = ask.only;
  List<String> sameStation(String node) => graph.members[groups[node]] ?? [node];
  final goal = sameStation(to).toSet();
  String key(String node, String route, int layer) => '$node\u0000$route\u0000$layer';
  String state(String node, String route, bool fresh, int layer) => '$node\u0000$route\u0000${fresh ? 1 : 0}\u0000$layer';
  bool usable(int suspended) => allowSuspended || suspended == 0;
  // 경유 층 오름: 지금 층의 경유 묶음에 들었고, 「여기서 환승」이면 갈아탈(내릴) 때만 오른다
  int up(int layer, String node, {required bool changing}) {
    while (layer < via.length && via[layer].contains(node) && (changing || !viaChange[layer])) {
      layer++;
    }
    return layer;
  }

  final best = <String, _Cost>{};
  final back = <String, _Back>{};
  final heap = _Heap();
  final boarded = <String>{};
  final speeds = <String, int>{};
  int kmhOf(String route) => speeds[route] ??= _kmhOf(network, network.routes[route]!.lineId);
  int rankOf(String route) => network.lineRankOf(network.routes[route]!.lineId);
  for (final node in sameStation(from)) {
    final layer = up(0, node, changing: true);
    for (final hop in next[node] ?? const <_Hop>[]) {
      final at = state(node, hop.routeId, true, layer);
      if (best.containsKey(at) || !usable(hop.suspended) || !rules.stands(hop.routeId, node)) continue;
      best[at] = _costOf(kind, _zero);
      heap.add(_Step(_costOf(kind, _zero), _zero, 0, rankOf(hop.routeId), node, hop.routeId, fresh: true, layer: layer));
    }
  }
  _Step? arrived;
  while (!heap.isEmpty) {
    final step = heap.take();
    if (_better(best[state(step.node, step.routeId, step.fresh, step.layer)]!, step.cost)) continue;
    if (step.fresh) boarded.add(key(step.node, step.routeId, step.layer));
    if (!step.fresh && step.layer == via.length && goal.contains(step.node) && rules.stands(step.routeId, step.node)) {
      arrived = step;
      break;
    }
    final t = step.tally;
    void go(String node, String route, _Tally tally, int suspended, int layer, {SeamInfo? seam, String? edge, bool fresh = false}) {
      // 新幹線 줄기 뿌리는 상한을 넘는 라벨을 만들지 않는다. 같은 상태를 상한 안의 다음 라벨이 차지한다 (H1)
      if (cap != null && tally.alt > cap) return;
      final at = state(node, route, fresh, layer);
      // 탄 자리로 같은 계통을 타고 되돌아오지 않는다. 되돌아온 구간은 길이 0이라 빠지고, 그날 서지 않는 자리에서
      // 갈아탄 것처럼 보이게 된다(1960 佃: 土讃線으로 나갔다 돌아와 徳島線)
      if (!fresh && boarded.contains(key(node, route, layer))) return;
      final cost = _costOf(kind, tally);
      if (!_better(cost, best[at])) return;
      best[at] = cost;
      back[at] = (node: step.node, route: step.routeId, fresh: step.fresh, layer: step.layer, seam: seam, edge: edge);
      heap.add(_Step(cost, tally, step.suspended + suspended, rankOf(route), node, route, fresh: fresh, layer: layer, edge: edge));
    }

    _Tally ride(int meters, int stale, int shink, String route) => (
      weighted: t.weighted +
          switch (kind) {
            _CostKind.timedTrunk => meters * railKmh ~/ kmhOf(route),
            _CostKind.trunk when shink > 0 => 0,
            _ => meters,
          },
      real: t.real + meters,
      stale: t.stale + stale,
      joins: t.joins,
      shink: t.shink + shink,
      alt: t.alt + meters,
    );

    // 경유에서 다시 탄 상태면 떠나는 방향도 한 방향 정차에 막히지 않아야 한다
    final reboard = step.fresh ? back[state(step.node, step.routeId, true, step.layer)] : null;
    final again = reboard != null && reboard.node == step.node && reboard.route == step.routeId;
    final hops = next[step.node] ?? const <_Hop>[];
    // 이 노드에 닿으며 경유 층이 오른 상태(경유역을 막 지남)
    final passed = step.layer > 0 && back[state(step.node, step.routeId, step.fresh, step.layer)]?.layer == step.layer - 1;
    for (final hop in hops) {
      if (hop.routeId != step.routeId || !usable(hop.suspended) || banned.contains(hop.edge)) continue;
      if (only != null && !only.contains(_onlyKey(hop.edge, hop.routeId))) continue;
      if (again && !rules.leaves(step.routeId, step.node, hop.node)) continue;
      // 타고 온 칸을 바로 되짚기: 그 계통이 끝나는 막다른 곳이면 열차가 돌아 나가 무게가 없다. 계통 가운데면 내려서 반대 방향을
      // 다시 타는 것이라 막 지난 경유역에서만 되고 환승 무게가 붙는다. 그래야 닫힌 계통에서 경유역까지 갔다 무게 없이
      // 되돌아오는 길이 반대쪽으로 도는 길을 이기지 않는다
      final turn = hop.edge == step.edge && hops.where((other) => other.routeId == step.routeId).length > 1;
      if (turn && !passed) continue;
      final rode = ride(hop.meters, hop.stale, hop.shink, hop.routeId);
      go(
        hop.node,
        hop.routeId,
        turn
            ? (
                weighted: rode.weighted + change,
                real: rode.real,
                stale: rode.stale,
                joins: rode.joins,
                shink: rode.shink,
                alt: rode.alt + _transferMeters,
              )
            : rode,
        hop.suspended,
        up(step.layer, hop.node, changing: false),
        edge: hop.edge,
      );
    }
    // 막 탄 상태에서는 다시 갈아타지 않는다: 길이 0인 구간이 빠지면서 그날 서지 않는 자리에서 출발·환승하는 것처럼 보인다
    if (step.fresh) continue;
    // 이관 이음매에서 이어 달린다. 환승 무게 없이 뒤 칸을 실제로 타고 나갈 때만이다
    for (final seam in graph.seams['${step.node}\u0000${step.routeId}'] ?? const <_Seam>[]) {
      if (!usable(seam.suspended) || banned.contains(seam.edge)) continue;
      if (only != null && !only.contains(_onlyKey(seam.edge, seam.routeId))) continue;
      if (rules.idle(step.routeId, step.node) || rules.idle(seam.routeId, step.node)) continue;
      go(
        seam.node,
        seam.routeId,
        ride(seam.meters, seam.stale, seam.shink, seam.routeId),
        seam.suspended,
        up(step.layer, seam.node, changing: false),
        seam: seam.info,
        edge: seam.edge,
      );
    }
    // 경유역에서 「여기서 환승」이면 같은 계통을 그 역에서 다시 탈 수 있다(途中下車). 경유 노드에서만이고,
    // 한 방향 정차가 그 방향 승하차를 막지 않아야 한다(V 판정의 통과 고정과 같은 규칙, 설계 §10-2)
    final layer = step.layer;
    if (layer < via.length &&
        viaChange[layer] &&
        via[layer].contains(step.node) &&
        rules.arrives(step.routeId, step.node, back[state(step.node, step.routeId, false, layer)]?.node)) {
      go(
        step.node,
        step.routeId,
        (
          weighted: t.weighted + change,
          real: t.real,
          stale: t.stale,
          joins: t.joins,
          shink: t.shink,
          alt: t.alt + _transferMeters,
        ),
        0,
        layer + 1,
        fresh: true,
      );
    }
    // 같은 역의 다른 계통으로 갈아탄다. 같은 노드의 운행계통 이음은 다른 후보 찾기(alt·줄기)에서 무게가 없다
    final changed = up(layer, step.node, changing: true);
    for (final node in sameStation(step.node)) {
      for (final hop in next[node] ?? const <_Hop>[]) {
        if (hop.routeId == step.routeId || !rules.canChange(step.node, step.routeId, node, hop.routeId)) continue;
        final join = node == step.node && graph.serviceJoins.contains('$node\u0000${step.routeId}\u0000${hop.routeId}');
        final free = join && kind != _CostKind.first;
        go(
          node,
          hop.routeId,
          (
            weighted: t.weighted + (free ? 0 : change),
            real: t.real,
            stale: t.stale,
            joins: t.joins - (join && kind == _CostKind.first ? 1 : 0),
            shink: t.shink,
            alt: t.alt + (join ? 0 : _transferMeters),
          ),
          0,
          changed,
          fresh: true,
        );
      }
    }
  }
  if (arrived == null) return null;
  final journey = _journeyOf(network, arrived, back, state, day, date, dated: dated, via: viaChange);
  return journey == null ? null : (journey: journey, weighted: arrived.tally.weighted, suspended: arrived.suspended);
}

/// 길 위 한 자리: 노드, 계통, 경유 층, 이 자리로 온 칸(칸을 타지 않았으면 null), 이 자리에서 시작한 이음매.
typedef _Mark = ({String node, String route, int layer, String? edge, SeamInfo? seam});

/// 되짚어 구간을 만든다 (v1.1.0 경로 후보 설계 §1.6).
///
/// - 계통이 바뀌거나 칸을 타지 않고 같은 계통을 다시 탄 자리(경유 다시 타기)에서 끊는다.
/// - 칸을 타고 경유 층이 오른 자리(경유를 지나감)에서도 끊는다. 그 노드는 앞 구간의 끝이자 뒤 구간의 처음이다.
/// - 이음 칸으로 온 상태는 뒤 계통 구간이 이음매에서 시작한다.
/// - 닫힌 계통은 길의 칸과 같은 칸을 펼치는 방향을 구간에 싣는다. 어느 방향도 맞지 않으면 그 길은 버린다(null).
Journey? _journeyOf(
  Network network,
  _Step arrived,
  Map<String, _Back> back,
  String Function(String node, String route, bool fresh, int layer) state,
  DateSpan? day,
  DateSpan? date, {
  required bool dated,
  required List<bool> via,
}) {
  final marks = <_Mark>[];
  var node = arrived.node;
  var route = arrived.routeId;
  var fresh = arrived.fresh;
  var layer = arrived.layer;
  while (true) {
    final before = back[state(node, route, fresh, layer)];
    if (before == null) {
      marks.add((node: node, route: route, layer: layer, edge: null, seam: null));
      break;
    }
    marks.add((node: node, route: route, layer: layer, edge: before.edge, seam: null));
    if (before.seam != null) marks.add((node: before.node, route: route, layer: before.layer, edge: null, seam: before.seam));
    node = before.node;
    route = before.route;
    fresh = before.fresh;
    layer = before.layer;
  }
  final ordered = marks.reversed.toList();
  final resolver = RouteResolver(network);
  final on = date ?? day;
  final legs = <JourneyLeg>[];
  final legEdges = <List<String>>[];
  final seams = <SeamInfo?>[];
  final splits = <({int boundary, bool change})>[];
  ({bool change})? pending;
  var start = 0;
  bool close(int end) {
    final first = ordered[start];
    final a = first.node;
    final b = ordered[end].node;
    final edges = [for (var k = start + 1; k <= end; k++) ?ordered[k].edge];
    if (a == b || edges.isEmpty) return true;
    final direction = _directionOf(network, resolver, first.route, a, b, edges, on);
    if (direction == '') return false;
    final walked = resolver.record(first.route, a, b, date: on, direction: direction);
    if (!walked.saved && walked.status != ResolveStatus.needsInput) return false;
    if (legs.isNotEmpty) {
      seams.add(first.seam);
      // 경유가 노선(계통)이 바뀌는 자리와 같으면 쪼갬이 아니다. 그 경계의 판정·기본값 그대로다 (설계 §2.3)
      if (pending != null && legs.last.routeId == first.route) {
        splits.add((boundary: legs.length - 1, change: pending!.change));
      }
    }
    pending = null;
    legs.add(
      JourneyLeg(
        lineId: network.routes[first.route]!.lineId,
        routeId: first.route,
        from: a,
        to: b,
        meters: walked.meters ?? 0,
        direction: direction,
      ),
    );
    legEdges.add(edges);
    return true;
  }

  for (var at = 1; at <= ordered.length; at++) {
    if (at < ordered.length) {
      final mark = ordered[at];
      final previous = ordered[at - 1];
      if (mark.route == previous.route && mark.edge != null && mark.layer == previous.layer) continue;
      if (mark.route == previous.route && mark.layer != previous.layer) {
        if (mark.edge != null) {
          // 경유를 타고 지나감: 그 노드까지가 앞 구간이고 그 노드에서 뒤 구간이 시작한다
          if (!close(at)) return null;
          pending = (change: via[previous.layer]);
          start = at;
          continue;
        }
        // 경유에서 같은 계통을 다시 탐
        if (!close(at - 1)) return null;
        pending = (change: via[previous.layer]);
        start = at;
        continue;
      }
    }
    if (!close(at - 1)) return null;
    start = at;
  }
  if (legs.isEmpty) return null;
  return Journey(
    legs,
    day: day,
    dated: dated,
    seams: seams.any((seam) => seam != null) ? seams : const [],
    viaSplits: [
      for (final (:boundary, :change) in splits)
        ViaSplit(
          boundary,
          change: change,
          glue: _glues(network, resolver, legs[boundary], legs[boundary + 1], legEdges[boundary], legEdges[boundary + 1], on),
        ),
    ],
    cost: arrived.tally.alt,
    edges: legEdges,
  );
}

/// 닫힌 계통 구간의 방향: 짧은 쪽(방향 없이 펼친 것)부터 두 방향을 차례로 펼쳐 길의 칸과 같은 것. 닫히지 않은 계통은 null,
/// 맞는 방향이 없으면 빈 문자열이다.
String? _directionOf(Network network, RouteResolver resolver, String route, String a, String b, List<String> edges, DateSpan? on) {
  if (!network.routes[route]!.closed) return null;
  for (final direction in const [null, seqUp, seqDown]) {
    final walked = resolver.record(route, a, b, date: on, direction: direction);
    if (walked.saved && _sameEdges(walked.edges, edges)) return walked.direction;
  }
  return '';
}

bool _sameEdges(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// 경유 쪼갬의 두 구간을 「내림」을 끄면 한 구간으로 붙일 수 있는가 (설계 §2.4·§10-1). 같은 계통·같은 방향이고, 붙인 구간을 다시
/// 펼친 칸이 두 구간 칸의 이음과 같아야 한다. 되짚기·고리 긴 쪽처럼 맞지 않으면 붙이지 않는다.
bool _glues(Network network, RouteResolver resolver, JourneyLeg a, JourneyLeg b, List<String> edgesA, List<String> edgesB, DateSpan? on) {
  if (a.routeId != b.routeId || a.direction != b.direction || a.from == b.to) return false;
  final walked = resolver.record(a.routeId, a.from, b.to, date: on, direction: a.direction);
  return walked.saved && _sameEdges(walked.edges, [...edgesA, ...edgesB]);
}

/// 그날 망의 이관 이음 칸 목록(이음 노드, 앞 계통, 뒤 계통, 이관일 꼴). 시험·점검이 이음매 전수를 본다.
List<({String node, String fromRoute, String toRoute, String? raw})> debugJourneySeams(Network network, DateSpan day) => [
  for (final MapEntry(:key, :value) in _graphOf(network, day).seams.entries)
    for (final seam in value)
      (node: key.split('\u0000').first, fromRoute: key.split('\u0000').last, toRoute: seam.routeId, raw: seam.info.raw),
];
