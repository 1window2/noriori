import 'network.dart';
import 'rail_tone.dart';

/// 지도 점의 상태 (DESIGN §5.3). 값은 역 묶음의 정수 키다.
final class StationMarks {
  const StationMarks({
    this.stepped = const {},
    this.passed = const {},
    this.steppedNodes = const {},
    this.passedNodes = const {},
    this.visitTones = const {},
    this.tonedOnlyNodes = const {},
  });

  /// 노드 단위. 환승역의 승강장 노드는 실제로 탄 노선(노드)에만 표시한다 (DESIGN §7.5).
  /// 갈래를 고른 방문(`visit.tone`)의 노드도 든다.
  final Set<String> steppedNodes;
  final Set<String> passedNodes;

  /// 승하차했거나 방문한 역. 꽉 찬 원이다.
  final Set<int> stepped;

  /// 지나가기만 한 역. 뚫린 원이다.
  final Set<int> passed;

  /// 노드 → 그 노드에 남긴, 갈래를 고른 방문의 갈래. 환승역의 그 갈래 반쪽만 꽉 찬다.
  final Map<String, Set<RailTone>> visitTones;

  /// 갈래를 고른 방문으로만 밟은 노드. 승하차와 역 전체 방문(`tone == null`)이 없다.
  /// 이 노드에 닿는 탄 선의 반쪽은 방문의 갈래가 아니면 꽉 차지 않는다.
  final Set<String> tonedOnlyNodes;

  StationMark of(Network network, String node) {
    final data = network.data;
    final group = data.groupNumbers[data.nodeGroups[node]];
    if (stepped.contains(group)) return StationMark.stepped;
    return passed.contains(group) ? StationMark.passed : StationMark.none;
  }

  /// [groups]·[nodes] 안의 점만 남긴다. 노선 단독 보기가 쓴다.
  StationMarks within({required Set<int> groups, required Set<String> nodes}) => StationMarks(
        stepped: stepped.intersection(groups),
        passed: passed.intersection(groups),
        steppedNodes: steppedNodes.intersection(nodes),
        passedNodes: passedNodes.intersection(nodes),
        visitTones: {
          for (final MapEntry(:key, :value) in visitTones.entries)
            if (nodes.contains(key)) key: value,
        },
        tonedOnlyNodes: tonedOnlyNodes.intersection(nodes),
      );
}

/// 역 원 하나의 상태.
enum StationMark { stepped, passed, none }

/// 같은 역 묶음에서 한 곳이라도 밟았으면 그 묶음은 밟은 역이다.
///
/// [visited]는 역 전체 방문(`tone == null`)의 노드, [tonedVisits]는 갈래를 고른 방문의 (노드, 갈래)다.
/// 갈래를 고른 방문도 그 노드와 역 묶음을 밟은 것으로 센다. 반쪽 칠은 [stationPaints]가 가린다.
StationMarks stationMarks(
  Network network, {
  required Iterable<String> alighted,
  required Iterable<String> visited,
  required Iterable<String> ridden,
  Iterable<(String, RailTone)> tonedVisits = const [],
}) {
  final data = network.data;
  int? group(String node) => data.groupNumbers[data.nodeGroups[node]];
  final visitTones = <String, Set<RailTone>>{};
  for (final (node, tone) in tonedVisits) {
    (visitTones[node] ??= {}).add(tone);
  }
  final whole = {...alighted, ...visited};
  final stepped = {
    for (final node in whole) ?group(node),
    for (final node in visitTones.keys) ?group(node),
  };
  final steppedNodes = {...whole, ...visitTones.keys};
  return StationMarks(
    stepped: stepped,
    passed: {for (final node in ridden) ?group(node)}.difference(stepped),
    steppedNodes: steppedNodes,
    passedNodes: ridden.toSet().difference(steppedNodes),
    visitTones: visitTones,
    tonedOnlyNodes: visitTones.keys.toSet().difference(whole),
  );
}
