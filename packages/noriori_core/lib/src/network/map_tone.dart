import '../date/period.dart';
import 'network.dart';
import 'network_data.dart';
import 'station_state.dart';

/// 지도에서 탄 선과 점을 칠하는 갈래 (DESIGN §7.1·§7.2). 사업자 분류(§2.5)가 `jr`인 회사(JR 6사와 国鉄)는 녹색,
/// 그 밖의 회사는 파랑이다. 지금 달리지 않는 구간은 회사와 상관없이 빨강이라 이 갈래에 들지 않는다.
enum RailTone { jr, other }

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
  }

  static final _cache = Expando<_ToneIndex>();

  static _ToneIndex of(Network network) => _cache[network] ??= _ToneIndex(network);

  final Map<int, NetEdge> byN = {};
  final Map<String, List<NetEdge>> at = {};
  final Map<String, bool> jr = {};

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

/// 지도 점의 칠. 일반 역은 역 묶음 번호(타일 `g`), 환승역은 통합 노드(`sh`), 승강장 노드는 노드(`node`)가 열쇠다.
final class StationPaints {
  const StationPaints({this.groups = const {}, this.hubs = const {}, this.platforms = const {}});

  final Map<int, MarkPaint> groups;
  final Map<String, MarkPaint> hubs;

  /// 승강장 노드는 작아서 반반으로 가르지 않는다. 둘 다 탔으면 JR이다.
  final Map<String, MarkPaint> platforms;
}

/// 점의 색은 그 점에 닿는 탄 선의 갈래를 따른다 (DESIGN §5.3·§7.2).
///
/// 1. 지금 달리는 탄 선이 닿으면 그 갈래(둘이면 반반). 반쪽마다 그 갈래 노드에서 내렸거나 방문했으면 꽉 찬 반쪽이다.
/// 2. 폐선만 닿으면 빨강([MarkPaint.closedOnly]). 점 자체가 폐역이면 화면이 갈래와 상관없이 빨강으로 칠한다.
/// 3. 탄 선이 하나도 닿지 않으면(역 방문만) 그날 그 역에 서는 분모 안 노선의 갈래다.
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
    // 갈래 → 그 갈래로 밟은 노드가 있는가
    final ridden = <RailTone, bool>{};
    var closedHit = false;
    final quiet = <String>[];
    for (final node in nodes) {
      final tones = <RailTone>{};
      for (final edge in index.at[node] ?? const <NetEdge>[]) {
        if (edges.of(edge.n) case final tone?) {
          tones.add(tone);
        } else if (edges.closed.contains(edge.n)) {
          closedHit = true;
        }
      }
      final stepped = marks.steppedNodes.contains(node);
      for (final tone in tones) {
        ridden[tone] = (ridden[tone] ?? false) || stepped;
      }
      if (tones.isEmpty && stepped) quiet.add(node);
    }
    if (ridden.isEmpty) {
      if (closedHit) return MarkPaint(state);
      final serving = {for (final node in nodes) ...servingTones(network, node, day: day)};
      for (final tone in serving.isEmpty ? const {RailTone.other} : serving) {
        ridden[tone] = state == StationMark.stepped;
      }
    } else {
      // 탄 선이 닿지 않는 노드를 방문했으면 그 노드에 서는 갈래의 반쪽이 꽉 찬다
      for (final node in quiet) {
        for (final tone in servingTones(network, node, day: day)) {
          if (ridden.containsKey(tone)) ridden[tone] = true;
        }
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

  final groupNodes = <int, List<String>>{};
  for (final MapEntry(key: node, value: group) in data.nodeGroups.entries) {
    if (data.groupNumbers[group] case final number?) (groupNodes[number] ??= []).add(node);
  }
  final groups = <int, MarkPaint>{
    for (final (set, state) in [(marks.stepped, StationMark.stepped), (marks.passed, StationMark.passed)])
      for (final group in set)
        if (groupNodes[group] case final nodes?) group: paint(nodes, state),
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
  return StationPaints(groups: groups, hubs: hubs, platforms: platforms);
}
