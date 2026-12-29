import '../date/date_span.dart';
import '../date/period.dart';
import 'network.dart';
import 'network_data.dart';
import 'rail_tone.dart';
import 'station_state.dart';

export 'rail_tone.dart';

/// 지도가 갈래를 가리는 날. 지금 지도는 오늘, 옛 철도망(타임 슬라이더)은 그해의 마지막 날이다.
/// 해 안에 3섹으로 넘어간 구간은 그해부터 넘겨받은 회사의 색이다.
String mapToneDay({required String today, int? year}) => year == null ? today : '$year-12-31';

/// 탄 구간의 칠. [closed]는 지금 달리지 않는 구간([Network.closedEdges])이고 빨강이다.
final class RiddenEdgeTones {
  const RiddenEdgeTones({this.jr = const {}, this.other = const {}, this.closed = const {}});

  final Set<int> jr;
  final Set<int> other;
  final Set<int> closed;

  /// 지금 달리는 탄 구간의 갈래. 칠하지 않았거나 폐선이면 없다.
  RailTone? of(int edge) => jr.contains(edge)
      ? RailTone.jr
      : other.contains(edge)
          ? RailTone.other
          : null;
}

/// 판 하나에서 한 번만 만드는 찾아보기 표. 구간 번호 → 구간, 노드 → 닿는 구간, 사업자 → 분류.
final class _ToneIndex {
  _ToneIndex(Network network) {
    for (final edge in network.edges.values) {
      byN[edge.n] = edge;
      (at[edge.from] ??= []).add(edge);
      if (edge.to != edge.from) (at[edge.to] ??= []).add(edge);
    }
    for (final operator in network.data.operators) {
      jr[operator.id] = operator.category == 'jr';
    }
    for (final attr in network.data.attrs) {
      (byLine[attr.lineId] ??= []).add(attr);
    }
  }

  static final _cache = Expando<_ToneIndex>();

  static _ToneIndex of(Network network) => _cache[network] ??= _ToneIndex(network);

  final Map<int, NetEdge> byN = {};
  final Map<String, List<NetEdge>> at = {};
  final Map<String, bool> jr = {};
  final Map<String, List<NetAttr>> byLine = {};

  RailTone tone(String operatorId) => (jr[operatorId] ?? false) ? RailTone.jr : RailTone.other;
}

/// 분모에 드는 (노선, 구간)인가. 분모 밖 노선(`extra`, 松田連絡線 같은 연결선)은 회사를 가릴 때 빼고 센다.
bool _normal(Network network, NetAttr attr) => network.unitOf(attr.lineId, attr.edgeId, carryover: false)?.normal ?? false;

/// 그날 그 구간을 맡은 행. 그날 확실히 맡은 행이 없으면 맡았을 수 있는 행, 그것도 없으면 그날 전에 끝난 마지막 행,
/// 그것도 없으면(그날 뒤에 생긴 구간) 처음 행이다. 기간 판정은 period.dart만 쓴다.
List<NetAttr> _attrsOn(Network network, String edgeId, String day) {
  final rows = network.attrsOfEdge(edgeId);
  if (rows.isEmpty) return const [];
  final sure = [for (final attr in rows) if (stateOnDay(day, attr.period) == PeriodState.yes) attr];
  if (sure.isNotEmpty) return sure;
  final maybe = [for (final attr in rows) if (stateOnDay(day, attr.period).possible) attr];
  if (maybe.isNotEmpty) return maybe;
  final ended = [for (final attr in rows) if (stateOnDay(day, attr.period) == PeriodState.after) attr];
  final pick = ended.isNotEmpty ? Network.attrAtEnd(ended, latest: true) : Network.attrAtEnd(rows, latest: false);
  return [?pick];
}

/// 구간 하나의 갈래 (DESIGN §7.2).
///
/// 그날 그 구간을 맡은 분모 안 노선(분모 안 노선이 없으면 분모 밖 노선)의 회사로 가린다. 회사가 한 갈래면 그 갈래다.
/// JR과 다른 회사가 같은 선로를 함께 쓰는 구간(伯備線·井原鉄道, 関西空港線·南海空港線, 七尾線·のと鉄道)은
/// 실제로 탄 노선([rode], 기록의 `ride_leg_cache.line_id`)이 그날 맡은 행의 회사로 가린다. 둘 다 탔거나
/// 탄 노선을 가릴 수 없으면 JR이 먼저다. 맡은 행이 없는 번호(판에 없는 구간)는 파랑이다.
RailTone edgeTone(Network network, String edgeId, {required String day, Set<String> rode = const {}}) {
  final index = _ToneIndex.of(network);
  var rows = _attrsOn(network, edgeId, day);
  if (rows.isEmpty) return RailTone.other;
  final counted = [for (final attr in rows) if (_normal(network, attr)) attr];
  if (counted.isNotEmpty) rows = counted;
  final tones = {for (final attr in rows) index.tone(attr.operatorId)};
  if (tones.length == 1) return tones.single;
  // 탄 노선 그대로를 먼저 본다. 같은 선로를 함께 쓰는 두 노선은 사슬(lineage)이 같을 수 있다(七尾線·のと鉄道 七尾–和倉温泉).
  // 그날 맡은 행에 탄 노선이 없으면(옛 이름의 노선으로 탄 기록) 그 노선의 사슬로 잇는다
  var hit = {
    for (final attr in rows)
      if (rode.contains(attr.lineId)) index.tone(attr.operatorId),
  };
  if (hit.isEmpty) {
    final lineages = {
      for (final attr in network.attrsOfEdge(edgeId))
        if (rode.contains(attr.lineId)) attr.lineageId,
    };
    hit = {
      for (final attr in rows)
        if (lineages.contains(attr.lineageId)) index.tone(attr.operatorId),
    };
  }
  if (hit.length == 1) return hit.single;
  return RailTone.jr;
}

/// 그날 노선을 맡은 회사의 갈래 (기록 목록의 JR·JR 외 거르기, DESIGN §8.2). 오이토선처럼 둘일 수 있다.
/// 그날 맡은 회사가 없거나 날짜를 모르면 마지막 회사의 갈래 하나다. 판에 없는 노선은 비어 있다.
Set<RailTone> lineTones(Network network, String lineId, {DateSpan? date}) {
  final index = _ToneIndex.of(network);
  final rows = index.byLine[lineId] ?? const <NetAttr>[];
  if (rows.isEmpty) return const {};
  final running = {
    for (final attr in rows)
      if (stateOfPeriod(date, attr.period) == PeriodState.yes) index.tone(attr.operatorId),
  };
  if (running.isNotEmpty) return running;
  final last = Network.attrAtEnd(rows, latest: true);
  return {if (last != null) index.tone(last.operatorId)};
}

/// 기록 줄 끝 역 점의 갈래 (DESIGN §8.0). 그 끝 노선을 그날 맡은 회사의 갈래이고, 둘이면(같은 선로를 함께 쓰는 노선)
/// 지도처럼 JR이 먼저다([edgeTone]). 노선을 모르거나 판에 없으면 null이다.
RailTone? lineEndTone(Network network, String? lineId, {DateSpan? date}) {
  if (lineId == null) return null;
  final tones = lineTones(network, lineId, date: date);
  if (tones.isEmpty) return null;
  return tones.contains(RailTone.jr) ? RailTone.jr : RailTone.other;
}

/// 칠할 탄 구간을 갈래로 나눈다. [riddenLines]는 구간 번호 → 그 구간을 지난 기록의 노선이다.
RiddenEdgeTones riddenEdgeTones(
  Network network,
  Iterable<int> edges, {
  required String day,
  Map<int, Set<String>> riddenLines = const {},
}) {
  final index = _ToneIndex.of(network);
  final closedNow = network.closedEdges;
  final jr = <int>{}, other = <int>{}, closed = <int>{};
  for (final n in edges) {
    if (closedNow.contains(n)) {
      closed.add(n);
      continue;
    }
    final edge = index.byN[n];
    final tone = edge == null ? RailTone.other : edgeTone(network, edge.id, day: day, rode: riddenLines[n] ?? const {});
    (tone == RailTone.jr ? jr : other).add(n);
  }
  return RiddenEdgeTones(jr: jr, other: other, closed: closed);
}

/// 구간 번호 [edges]의 두 끝 가운데 역. 신호장 같은 숨은 노드는 뺀다.
Set<String> publicNodesOfEdges(Network network, Set<int> edges) {
  final byN = _ToneIndex.of(network).byN;
  final public = network.data.publicNodes;
  return {
    for (final n in edges)
      if (byN[n] case final edge?)
        for (final node in [edge.from, edge.to])
          if (public.contains(node)) node,
  };
}

/// 그날 그 역에 닿는, 지금 달리는 분모 안 노선의 갈래. 역 방문만 있는 역의 색이다.
Set<RailTone> servingTones(Network network, String node, {required String day}) {
  final index = _ToneIndex.of(network);
  final closedNow = network.closedEdges;
  return {
    for (final edge in index.at[node] ?? const <NetEdge>[])
      if (!closedNow.contains(edge.n))
        for (final attr in network.attrsOfEdge(edge.id))
          if (stateOnDay(day, attr.period).possible && _normal(network, attr)) index.tone(attr.operatorId),
  };
}

/// 점 하나의 칠 (DESIGN §5.3·§7.2). [state]는 점 전체의 상태(밟음·지나감)이고, [jr]·[other]는 그 갈래 반쪽의 상태다.
/// 둘 다 있으면 왼쪽 녹색·오른쪽 파랑의 반반 표식, 하나만 있으면 그 색의 원, 둘 다 없으면 폐선만 탄 점(빨강)이다.
final class MarkPaint {
  const MarkPaint(this.state, {this.jr, this.other});

  final StationMark state;
  final StationMark? jr;
  final StationMark? other;

  /// 지금 달리는 선은 타지 않고 폐선만 탔다. 폐선을 끄면 칠하지 않는다.
  bool get closedOnly => jr == null && other == null;

  /// JR과 그 밖을 함께 탄 반반 표식.
  bool get split => jr != null && other != null;

  @override
  bool operator ==(Object other) => other is MarkPaint && other.state == state && other.jr == jr && other.other == this.other;

  @override
  int get hashCode => Object.hash(state, jr, other);

  @override
  String toString() => 'MarkPaint($state, jr: $jr, other: $other)';
}

/// 지도 점의 칠. 일반 역은 지도 자리 번호(타일 `g`, [Network.siteOf]), 환승역은 통합 노드(`sh`), 승강장 노드는 노드(`node`)가 열쇠다.
final class StationPaints {
  const StationPaints({this.sites = const {}, this.hubs = const {}, this.platforms = const {}});

  final Map<int, MarkPaint> sites;
  final Map<String, MarkPaint> hubs;

  /// 승강장 노드는 작아서 반반으로 가르지 않는다. 둘 다 탔으면 JR이다.
  final Map<String, MarkPaint> platforms;
}

/// 점의 색은 그 점에 닿는 탄 선의 갈래를 따른다 (DESIGN §5.3·§7.2).
///
/// 1. 지금 달리는 탄 선이 닿으면 그 갈래(둘이면 반반). 반쪽마다 그 갈래 노드에서 내렸거나 방문했으면 꽉 찬 반쪽이다.
///    탄 선이 닿지 않는 노드의 역 전체 방문은 그 노드에 서는 갈래의 반쪽을, 갈래를 고른 방문(`visit.tone`)은
///    그 갈래의 반쪽을 더한다. 타지 않은 갈래라도 더해 반반이 된다.
/// 2. 폐선만 닿으면 빨강([MarkPaint.closedOnly]). 점 자체가 폐역이면 화면이 갈래와 상관없이 빨강으로 칠한다.
/// 3. 탄 선이 하나도 닿지 않으면(역 방문만) 역 전체 방문은 그날 그 역에 서는 분모 안 노선의 갈래 모두,
///    갈래를 고른 방문만 있으면 고른 갈래만이다.
///
/// [edges]는 지도에 칠한 탄 구간이다. [hubOf]는 승강장 노드 → 환승역(`station_platform.hub_id`)이다.
StationPaints stationPaints(
  Network network,
  StationMarks marks,
  RiddenEdgeTones edges, {
  required String day,
  Map<String, String> hubOf = const {},
}) {
  final index = _ToneIndex.of(network);
  final data = network.data;

  MarkPaint paint(Iterable<String> nodes, StationMark state, {bool single = false}) {
    // 갈래 → 그 갈래 반쪽이 꽉 찼는가
    final ridden = <RailTone, bool>{};
    var closedHit = false;
    // 탄 선이 닿지 않는데 승하차·역 전체 방문으로 밟은 노드. [quietClosed]는 폐선만 닿는 노드다
    final quiet = <String>[], quietClosed = <String>[];
    // 갈래를 고른 방문(`visit.tone`)의 갈래
    final toned = <RailTone>{};
    for (final node in nodes) {
      final tones = <RailTone>{};
      var closedHere = false;
      for (final edge in index.at[node] ?? const <NetEdge>[]) {
        if (edges.of(edge.n) case final tone?) {
          tones.add(tone);
        } else if (edges.closed.contains(edge.n)) {
          closedHere = true;
        }
      }
      closedHit = closedHit || closedHere;
      // 갈래를 고른 방문만 있는 노드는 닿는 탄 선의 반쪽을 채우지 않는다. 반쪽은 방문의 갈래만 채운다
      final whole = marks.steppedNodes.contains(node) && !marks.tonedOnlyNodes.contains(node);
      for (final tone in tones) {
        ridden[tone] = (ridden[tone] ?? false) || whole;
      }
      if (tones.isEmpty && whole) (closedHere ? quietClosed : quiet).add(node);
      toned.addAll(marks.visitTones[node] ?? const <RailTone>{});
    }
    if (ridden.isEmpty) {
      if (toned.isNotEmpty && quiet.isEmpty && quietClosed.isEmpty) {
        // 갈래를 고른 방문만 있다. 고른 갈래만 칠한다
        for (final tone in toned) {
          ridden[tone] = true;
        }
      } else {
        if (closedHit && toned.isEmpty) return MarkPaint(state);
        // 역 전체 방문은 그날 그 역에 서는 갈래를 모두 칠한다
        final serving = {for (final node in nodes) ...servingTones(network, node, day: day)};
        for (final tone in serving.isEmpty ? const {RailTone.other} : serving) {
          ridden[tone] = state == StationMark.stepped;
        }
        for (final tone in toned) {
          ridden[tone] = true;
        }
      }
    } else {
      // 탄 선이 닿지 않는 노드를 역 전체로 방문했으면 그 노드에 서는 갈래의 반쪽이 꽉 찬다.
      // 그 갈래를 타지 않았어도 반쪽을 더한다(한 갈래만 타고 다른 갈래 승강장을 방문한 환승역은 반반이다)
      for (final node in quiet) {
        for (final tone in servingTones(network, node, day: day)) {
          ridden[tone] = true;
        }
      }
      // 폐선만 닿는 노드에서 내렸으면 이미 탄 갈래의 반쪽만 채운다
      for (final node in quietClosed) {
        for (final tone in servingTones(network, node, day: day)) {
          if (ridden.containsKey(tone)) ridden[tone] = true;
        }
      }
      // 갈래를 고른 방문은 그 갈래를 타지 않았어도 그 반쪽을 채운다
      for (final tone in toned) {
        ridden[tone] = true;
      }
    }
    if (single && ridden.length > 1) ridden.remove(RailTone.other);
    if (ridden.length == 1) {
      return ridden.keys.single == RailTone.jr ? MarkPaint(state, jr: state) : MarkPaint(state, other: state);
    }
    var jr = ridden[RailTone.jr]!, other = ridden[RailTone.other]!;
    if (state == StationMark.stepped && !jr && !other) jr = other = true;
    StationMark of(bool stepped) => stepped ? StationMark.stepped : StationMark.passed;
    return MarkPaint(state, jr: of(jr), other: of(other));
  }

  final siteNodes = <int, List<String>>{};
  for (final node in data.nodeGroups.keys) {
    if (network.siteOf(node) case final site?) (siteNodes[site] ??= []).add(node);
  }
  final sites = <int, MarkPaint>{
    for (final (set, state) in [(marks.stepped, StationMark.stepped), (marks.passed, StationMark.passed)])
      for (final site in set)
        if (siteNodes[site] case final nodes?) site: paint(nodes, state),
  };

  final hubNodes = <String, List<String>>{};
  for (final MapEntry(key: node, value: hub) in hubOf.entries) {
    (hubNodes[hub] ??= []).add(node);
  }
  StationMark? stateOf(String node) => marks.steppedNodes.contains(node)
      ? StationMark.stepped
      : marks.passedNodes.contains(node)
          ? StationMark.passed
          : null;
  final hubs = <String, MarkPaint>{};
  for (final MapEntry(key: hub, value: nodes) in hubNodes.entries) {
    final states = {for (final node in nodes) ?stateOf(node)};
    if (states.isEmpty) continue;
    hubs[hub] = paint(nodes, states.contains(StationMark.stepped) ? StationMark.stepped : StationMark.passed);
  }
  final platforms = <String, MarkPaint>{
    for (final node in hubOf.keys)
      if (stateOf(node) case final state?) node: paint([node], state, single: true),
  };
  return StationPaints(sites: sites, hubs: hubs, platforms: platforms);
}

/// 환승역 「이 역에 가 봤음」에 쓰는 방문 한 건. [tone]이 null이면 역 전체 방문이다.
typedef HubVisitRow = ({String id, String node, RailTone? tone});

/// 환승역 하나의 방문 상태 (DESIGN §5.2·§7.5). 노선 고르기 팝업과 노선 시트 아래의 토글이 본다.
///
/// 같은 환승역인지는 역 묶음([Network.sameStation])이 아니라 승강장 노드 → 환승역([hubOf])으로 가린다.
/// 묶음이 갈린 환승역(朝倉·伊野·新宿·京橋·大阪梅田 등)도 한 역으로 본다.
final class HubVisitState {
  const HubVisitState({
    required this.hub,
    required this.nodes,
    required this.tones,
    required this.representatives,
    required this.wholeNode,
    required this.visits,
    required this.toned,
    required this.whole,
    required this.locked,
  });

  /// 환승역 ID(`sh_` + 노드 ID).
  final String hub;

  /// 이 환승역의 승강장 노드. 사전순이다.
  final List<String> nodes;

  /// 그날 이 역에 서는 분모 안 노선의 갈래. 비면 폐선만 닿는 역이다.
  final Set<RailTone> tones;

  /// 갈래 → 그 갈래로 방문을 남길 대표 승강장 노드([hubToneNode]).
  final Map<RailTone, String> representatives;

  /// 갈래가 하나이거나 폐선만 닿는 역에서 역 전체 방문을 남길 노드.
  final String wholeNode;

  /// 이 환승역에 남은 방문.
  final List<HubVisitRow> visits;

  /// 갈래를 고른 방문의 갈래.
  final Set<RailTone> toned;

  /// 역 전체 방문(`tone == null`)이 있다. 모든 갈래가 켜진 것으로 본다.
  final bool whole;

  /// 탑승 기록으로 승하차가 찍힌 갈래. 방문을 꺼도 켜진 채다. 갈래가 없는 역(폐선만)은 [RailTone.other]로 적는다.
  final Set<RailTone> locked;

  /// JR과 JR 외가 함께 서는 역. 갈래마다 토글 두 개를 둔다.
  bool get split => tones.length > 1;

  /// 그 갈래의 방문이 있다(갈래를 고른 방문이나 역 전체 방문).
  bool visitedAs(RailTone tone) => whole || toned.contains(tone);

  /// 그 갈래가 켜졌다. 방문했거나 승하차했다.
  bool isOn(RailTone tone) => visitedAs(tone) || locked.contains(tone);

  /// 한 줄 스위치(갈래가 하나이거나 폐선만)의 켜짐.
  bool get anyOn => visits.isNotEmpty || locked.isNotEmpty;
}

/// 환승역 갈래 [tone]의 대표 승강장 노드. 정하는 순서는 결정적이다.
///
/// 1. 환승역 ID와 같은 노드(`sh_` 뒤 이름)가 속한 역 묶음 안의 노드
/// 2. [tone]만 맡는 노드(두 갈래를 함께 맡는 노드보다 먼저)
/// 3. 환승역 ID와 같은 노드 그 자체
/// 4. 노드 ID 사전순
///
/// 그 갈래가 서는 노드가 없으면 null이다.
String? hubToneNode(Network network, String hub, Iterable<String> nodes, RailTone tone, {required String day}) {
  final self = _hubSelf(hub);
  final data = network.data;
  final selfGroup = data.nodeGroups[self];
  final candidates = <(String, Set<RailTone>)>[
    for (final node in nodes)
      if (servingTones(network, node, day: day) case final tones when tones.contains(tone)) (node, tones),
  ];
  if (candidates.isEmpty) return null;
  int rank(bool good) => good ? 0 : 1;
  candidates.sort((a, b) {
    final (an, at) = a;
    final (bn, bt) = b;
    for (final (x, y) in [
      (rank(selfGroup != null && data.nodeGroups[an] == selfGroup), rank(selfGroup != null && data.nodeGroups[bn] == selfGroup)),
      (rank(at.length == 1), rank(bt.length == 1)),
      (rank(an == self), rank(bn == self)),
    ]) {
      if (x != y) return x - y;
    }
    return an.compareTo(bn);
  });
  return candidates.first.$1;
}

String _hubSelf(String hub) => hub.startsWith('sh_') ? hub.substring(3) : hub;

/// 노드 [nodes]에 닿는 구간의 번호. 그 역에서 내린 기록이 탄 구간을 물을 때 쓴다([hubVisitState]의 `rodeAt`).
Set<int> edgesTouching(Network network, Iterable<String> nodes) {
  final index = _ToneIndex.of(network);
  return {for (final node in nodes) for (final edge in index.at[node] ?? const <NetEdge>[]) edge.n};
}

/// 환승역 [hub]의 방문 상태. [hubOf]는 승강장 노드 → 환승역, [visits]는 모든 방문, [alighted]는 승하차한 노드,
/// [rodeAt]은 그 노드에서 승하차한 기록들이 탄 구간, [edges]는 지금 칠한 탄 구간의 갈래다. 내린 노드의 갈래는 그 노드에 닿는, 거기서 내린 기록이
/// 탄 선의 갈래이고, 그런 선이 없으면 그 노드에 서는 갈래다. JR과 다른 회사가 함께 쓰는 노드(富山)를 한 갈래로 지나기만 하고 다른 갈래에서 내렸으면
/// 내린 갈래만이다.
HubVisitState hubVisitState(
  Network network, {
  required String hub,
  required Map<String, String> hubOf,
  required Iterable<HubVisitRow> visits,
  required Iterable<String> alighted,
  required Map<String, Set<int>> rodeAt,
  required RiddenEdgeTones edges,
  required String day,
}) {
  final index = _ToneIndex.of(network);
  final nodes = [
    for (final MapEntry(key: node, value: of) in hubOf.entries)
      if (of == hub) node,
  ]..sort();
  final tones = {for (final node in nodes) ...servingTones(network, node, day: day)};
  final representatives = <RailTone, String>{};
  for (final tone in tones) {
    if (hubToneNode(network, hub, nodes, tone, day: day) case final node?) representatives[tone] = node;
  }
  final self = _hubSelf(hub);
  final wholeNode = tones.length == 1
      ? representatives[tones.single]!
      : nodes.contains(self) || nodes.isEmpty
          ? self
          : nodes.first;
  final mine = [
    for (final visit in visits)
      if (hubOf[visit.node] == hub) visit,
  ];
  final locked = <RailTone>{};
  for (final node in alighted) {
    if (hubOf[node] != hub) continue;
    final taken = rodeAt[node] ?? const <int>{};
    final rode = {
      for (final edge in index.at[node] ?? const <NetEdge>[])
        if (taken.contains(edge.n)) ?edges.of(edge.n),
    };
    final at = rode.isNotEmpty ? rode : servingTones(network, node, day: day);
    locked.addAll(at.isEmpty ? const {RailTone.other} : at);
  }
  return HubVisitState(
    hub: hub,
    nodes: nodes,
    tones: tones,
    representatives: representatives,
    wholeNode: wholeNode,
    visits: mine,
    toned: {for (final visit in mine) ?visit.tone},
    whole: mine.any((visit) => visit.tone == null),
    locked: locked,
  );
}

/// 환승역 방문 토글 한 번의 편집. 하나의 변경(`Change`)으로 저장해 되돌리기 한 번으로 돌아온다.
final class HubVisitEdit {
  const HubVisitEdit({this.remove = const [], this.add});

  /// 지울 방문 ID.
  final List<String> remove;

  /// 새로 남길 방문의 (노드, 갈래).
  final ({String node, RailTone? tone})? add;

  bool get isEmpty => remove.isEmpty && add == null;
}

/// 갈래 [tone]을 켜거나([on]) 끈다. [tone]이 null이면 한 줄 스위치(역 전체)다.
///
/// 끌 때는 그 갈래의 방문만 지운다. 역 전체 방문이 있는데 한 갈래만 끄면 역 전체 방문을 지우고
/// 반대 갈래의 방문 하나를 남긴다(반대 갈래의 방문이 이미 있으면 남기지 않는다).
HubVisitEdit hubVisitToggle(HubVisitState state, {required RailTone? tone, required bool on}) {
  if (tone == null) {
    if (on) return state.visits.isEmpty ? HubVisitEdit(add: (node: state.wholeNode, tone: null)) : const HubVisitEdit();
    return HubVisitEdit(remove: [for (final visit in state.visits) visit.id]);
  }
  if (on) {
    if (state.visitedAs(tone)) return const HubVisitEdit();
    final node = state.representatives[tone];
    return node == null ? const HubVisitEdit() : HubVisitEdit(add: (node: node, tone: tone));
  }
  final remove = [
    for (final visit in state.visits)
      if (visit.tone == tone || visit.tone == null) visit.id,
  ];
  final opposite = tone.opposite;
  final keep = state.whole && !state.toned.contains(opposite) && state.representatives[opposite] != null;
  return HubVisitEdit(
    remove: remove,
    add: keep ? (node: state.representatives[opposite]!, tone: opposite) : null,
  );
}
