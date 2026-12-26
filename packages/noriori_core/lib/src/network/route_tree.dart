import 'dart:math' as math;

import '../date/date_span.dart';
import 'journey_finder.dart';
import 'network.dart';
import 'route_figure_layout.dart';

// 「경로 그림」: 후보 목록을 돕는 보조 그림의 모델 (DESIGN §6.1). 화면은 이 모델만 그린다.
//
// - 갈래 = 같은 후보 묶음이 함께 지나는 칸의 사슬. 노드에서 노드까지다.
// - 접점 = 후보들이 같은 칸을 같은 노선으로 함께 타기 시작하거나 그만두는 역. 역을 스치기만 하면(新幹線 통과 등) 접점이 아니다.
// - 접점에 닿는 계통이 그날 모두 그 역 묶음에 서야 「노드」(역 캡슐)다. 아니면 이름 없는 합류로만 그리고 조합을 잇지 않는다.
// - 갈래 안에서 갈아타는 역이 다른 갈래의 환승 역이나 접점과 같으면 거기도 접점이다(한 역은 한 번만 그린다).
// - 걸어서 갈아타는 두 역(역 묶음이 다름, 三ノ宮→三宮)은 한 자리다. 접점 하나·고리 하나로 그리고 이름을 둘 다 적는다([RouteTree.passesAt]).
//   고른 출발역·도착역에서 걷는 후보([EndpointWalk])는 타거나 내린 역을 출발·도착 노드에 함께 넣는다.
// - 경유역은 늘 노드이고 한 띠에 모은다(경유 사이 구간마다 층을 따로 센다).
// - 양 끝 노드·층이 같고 모두 [bundleMeters] 이하인 갈래는 한 레인에 묶는다(도심 병주).
// - 고르기는 늘 완성된 후보 하나(또는 선택 없음)다. 갈래를 누르면 그 갈래를 품고 지금 경로와 가장 많이 겹치는 경로로 간다.

/// 짧은 병주 묶음 문턱(m). 양 끝 노드·층이 같은 갈래가 모두 이 이하면 한 레인에 묶는다 (DESIGN §6.1).
/// 근거가 얇은 값이라 바뀔 수 있다.
const bundleMeters = 8000;

/// 갈래 그래프에서 세는 출발→도착 경로 수 상한. 실측 최대 십여 개다 (DESIGN §6.1).
const routeComboLimit = 2000;

/// 노드 캡슐이 닿는 막대 바깥으로 늘 덮는 폭(레인 단위). 닿지 않는 갈래의 막대는 이 밖으로 지난다([RouteTree.intrusions]).
const nodeClearLanes = figureCapsulePad;

/// 선로 한 칸을 그 방향으로 지난 걸음.
final class RouteStep {
  const RouteStep({
    required this.edge,
    required this.from,
    required this.to,
    required this.fromGroup,
    required this.toGroup,
    required this.lineId,
    required this.routeId,
    required this.meters,
  });

  final String edge;
  final String from;
  final String to;
  final String fromGroup;
  final String toGroup;
  final String lineId;
  final String routeId;
  final int meters;

  /// 합집합 열쇠: 같은 칸을 같은 방향·같은 노선으로 지나면 같다.
  String get key => '$edge>$to@$lineId';

  /// 조합 검증([planJourneyCombo])의 한 걸음.
  ComboStep get combo => (edge: edge, routeId: routeId);
}

/// 경로의 걸음 열(구간 차례로 칸을 따라 걷는다).
List<RouteStep> routeStepsOf(Network network, Journey journey) {
  final group = network.groupOf;
  final out = <RouteStep>[];
  for (final (i, leg) in journey.legs.indexed) {
    var at = leg.from;
    for (final id in i < journey.edges.length ? journey.edges[i] : const <String>[]) {
      final edge = network.edges[id]!;
      final next = edge.from == at ? edge.to : edge.from;
      out.add(RouteStep(
        edge: id,
        from: at,
        to: next,
        fromGroup: group(at),
        toGroup: group(next),
        lineId: leg.lineId,
        routeId: leg.routeId,
        meters: edge.meters,
      ));
      at = next;
    }
  }
  return out;
}

/// 갈래 안의 한 계통 묶음. 묶음 사이 역이 갈래 안 환승(작은 점·이름)이다.
final class RouteRun {
  const RouteRun({required this.lineId, required this.routeId, required this.from, required this.to, required this.meters});

  final String lineId;
  final String routeId;
  final String from;
  final String to;
  final int meters;
}

/// 갈래의 앞뒤에서 출발과 도착을 가리키는 번호.
const _startMark = -1;
const _endMark = -2;

/// 갈래 하나.
final class RouteBranch {
  RouteBranch._(
    this.id,
    this.steps,
    this.candidates, {
    required this.section,
    required this.top,
    required this.bottom,
    required this.up,
    required this.rowX,
    required this.bandX,
    required this.bundle,
    required this.bundleIndex,
  });

  final int id;
  final List<RouteStep> steps;

  /// 이 갈래를 지나는 후보(목록 차례 번호).
  final Set<int> candidates;

  /// 경유 구간 번호(앞에 지난 경유 수).
  final int section;

  /// 위 끝과 아래 끝이 닿는 띠. 줄 r은 띠 r − 1과 r 사이다. 두 띠가 같으면 떠난 역으로 돌아오는 고리다.
  final int top;
  final int bottom;

  /// 아래에서 위로 달린다(후보마다 역 차례가 엇갈려 앞 후보의 차례를 거스름).
  final bool up;

  bool get loop => top == bottom;

  /// 막대가 지나는 줄([top] + 1부터 [bottom]까지)마다의 가로 자리(레인 단위, 막대 가운데). 고리는 줄 [top] + 1에서 내려가는 막대와
  /// 올라오는 막대다.
  final List<double> rowX;

  /// 띠([top]부터 [bottom]까지)마다의 가로 자리. 두 끝은 접점에 닿는 자리, 가운데는 캡슐 사이를 지나는 자리다. 고리는 [rowX]와 같다.
  final List<double> bandX;

  /// 이름표가 서는 첫 줄의 막대 자리(고리는 오른쪽 막대).
  double get x => loop ? rowX.last : rowX.first;

  /// 짧은 병주 묶음 번호(묶이지 않으면 null)와 묶음 안 차례.
  final int? bundle;
  final int bundleIndex;

  String get fromNode => steps.first.from;
  String get toNode => steps.last.to;
  int get meters => steps.fold(0, (sum, step) => sum + step.meters);

  /// 계통 묶음들.
  List<RouteRun> get runs {
    final out = <RouteRun>[];
    for (final step in steps) {
      if (out.isNotEmpty && out.last.routeId == step.routeId) {
        final prev = out.removeLast();
        out.add(RouteRun(lineId: prev.lineId, routeId: prev.routeId, from: prev.from, to: step.to, meters: prev.meters + step.meters));
      } else {
        out.add(RouteRun(lineId: step.lineId, routeId: step.routeId, from: step.from, to: step.to, meters: step.meters));
      }
    }
    return out;
  }
}

/// 띠의 접점 하나.
final class RouteJunction {
  const RouteJunction({
    required this.group,
    required this.node,
    required this.via,
    required this.end,
    required this.stops,
    required this.uppers,
    required this.lowers,
    required this.lo,
    required this.hi,
    this.arrives = const {},
    this.leaves = const {},
    this.places = const [],
  });

  final String group;

  /// 이름을 읽을 노드(처음 닿은 갈래의 노드).
  final String node;

  /// 경유역(모든 레인을 가로지르는 한 캡슐).
  final bool via;

  /// 출발·도착.
  final bool end;

  /// 닿는 계통이 그날 모두 이 역 묶음에 선다. 거짓이면 노드가 아니다(이름 없는 합류, 누를 수 없음).
  final bool stops;

  /// 위에서 닿는 갈래와 아래에서 닿는 갈래(고리는 아래).
  final Set<int> uppers;
  final Set<int> lowers;

  /// 타는 방향으로 여기서 끝나는 갈래와 시작하는 갈래.
  final Set<int> arrives;
  final Set<int> leaves;

  /// 걸어서 갈아타는 역까지 이 접점에 든 역마다의 노드(역 묶음마다 하나). 걷지 않는 접점이면 하나다.
  final List<String> places;

  /// 닿는 자리의 양 끝(레인 단위). 그림은 이 범위와 양옆 여백을 캡슐로 덮고, 닿지 않는 갈래는 그 밖으로 지난다.
  final double lo;
  final double hi;
}

/// 갈래를 눌렀을 때 갈 곳.
sealed class RouteTap {
  const RouteTap();
}

/// 지금 경로의 갈래를 다시 눌렀다: 선택 해제(모든 갈래 원래 밝기, 저장 막힘, DESIGN §6.1).
final class RouteTapClear extends RouteTap {
  const RouteTapClear();
}

/// 이미 있는 후보 [candidate](목록 차례 번호).
final class RouteTapCandidate extends RouteTap {
  const RouteTapCandidate(this.candidate);
  final int candidate;
}

/// 후보에 없는 조합. 엔진 검증([planJourneyCombo])을 통과하면 후보 끝에 「조합 경로」로 더한다.
/// 실패하면 [fallback]으로 가고, [RouteTree.changedRanges]로 함께 바뀐 구간을 알린다.
final class RouteTapCombo extends RouteTap {
  const RouteTapCombo(this.branches, this.steps, this.fallback);

  /// 조합의 갈래 차례.
  final List<int> branches;

  /// 조합의 칸 열(검증 입력).
  final List<ComboStep> steps;

  /// 누른 갈래를 품은 후보 가운데 지금 경로와 가장 많이 겹치는 것.
  final int fallback;
}

/// 후보 합집합 그림과 고르기 규칙.
final class RouteTree {
  const RouteTree._(this.branches, this.rows, this.bands, this.lanes, this.paths, this.combos, this.crossings, this._from, this._to);

  static const empty = RouteTree._([], 0, [], 0, [], [], [], _none, _none);
  static const _none = (node: '', group: '');

  /// 질의의 두 끝.
  final ({String node, String group}) _from;
  final ({String node, String group}) _to;

  final List<RouteBranch> branches;

  /// 줄 수. 띠는 0(출발)부터 [rows](도착)까지다.
  final int rows;

  /// 띠마다의 접점(왼쪽부터). 역 묶음 하나는 접점 하나다. 경유가 있으면 경유 구간마다 하나다.
  final List<List<RouteJunction>> bands;

  /// 그림 폭(레인 단위).
  final double lanes;

  /// 후보마다 지나는 갈래(차례대로).
  final List<List<int>> paths;

  /// 갈래 그래프의 출발→도착 경로(실제로 이을 수 있는 것만, [routeComboLimit]까지).
  final List<List<int>> combos;

  /// 두 갈래의 교차. 그림을 평면에 그릴 수 없을 때만 남는다.
  final List<FigureCrossing> crossings;

  /// 노드 침범: 닿지 않는 갈래의 막대가 접점의 범위 안을 지남(띠, 그 띠의 접점 차례, 갈래). 배치의 차례 조건 때문에 늘 비어 있다.
  List<({int band, int junction, int branch})> get intrusions => [
        for (final (b, band) in bands.indexed)
          for (final (j, junction) in band.indexed)
            for (final branch in branches)
              if (branch.top < b && b < branch.bottom)
                if (branch.bandX[b - branch.top] > junction.lo - nodeClearLanes && branch.bandX[b - branch.top] < junction.hi + nodeClearLanes)
                  (band: b, junction: j, branch: branch.id),
      ];

  /// 갈래 열 [path]가 접점 [junction]을 지날 때마다의 내린 노드와 다시 탄 노드. 지나지 않으면 비어 있고, 출발·도착이면 두 노드가 같다. 출발·도착에서
  /// 걸으면 고른 출발역에서 탄 역, 내린 역에서 고른 도착역이다.
  /// 떠난 자리로 돌아오는 고리가 있으면 둘이다.
  List<({String from, String to})> passesAt(RouteJunction junction, List<int> path) => [
        if (path.isNotEmpty && junction.leaves.contains(path.first))
          (from: _boards(path.first), to: branches[path.first].fromNode),
        for (final (i, b) in path.indexed)
          if (junction.arrives.contains(b))
            (from: branches[b].toNode, to: i + 1 < path.length ? branches[path[i + 1]].fromNode : _alights(b)),
      ];

  String _boards(int first) => branches[first].steps.first.fromGroup == _from.group ? branches[first].fromNode : _from.node;

  String _alights(int last) => branches[last].steps.last.toGroup == _to.group ? branches[last].toNode : _to.node;

  int _overlap(List<int> path, Set<int> current) => path.where(current.contains).fold(0, (sum, b) => sum + branches[b].meters);

  /// 갈래 열이 어떤 후보와 같으면 그 번호.
  int? candidateOf(List<int> path) {
    final key = path.join(',');
    for (var c = 0; c < paths.length; c++) {
      if (paths[c].join(',') == key) return c;
    }
    return null;
  }

  /// 갈래 [branch]를 누르면 갈 곳. [current]는 지금 고른 후보(선택 없음이면 null)다.
  ///
  /// - 지금 경로의 갈래: 선택 해제.
  /// - 선택 없음: 그 갈래를 품은 첫 후보.
  /// - 그 밖: 그 갈래를 품은 출발→도착 경로 가운데 지금 경로와 겹치는 거리가 가장 길고(같으면 갈래 수가 적고, 그래도 같으면 먼저 센)
  ///   것. 후보면 그 후보, 아니면 조합이다.
  ///
  /// [path]는 후보가 아닌 지금 경로(전체 수정의 저장된 경로)의 갈래 열이다. 있으면 [current]보다 먼저다.
  RouteTap tap(int? current, int branch, {List<int>? path}) {
    final held = path ?? (current == null ? null : paths[current]);
    if (held == null) {
      for (var c = 0; c < paths.length; c++) {
        if (paths[c].contains(branch)) return RouteTapCandidate(c);
      }
      return const RouteTapClear();
    }
    final now = held.toSet();
    if (now.contains(branch)) return const RouteTapClear();
    List<int>? best;
    var bestOverlap = -1;
    for (final combo in combos) {
      if (!combo.contains(branch)) continue;
      final overlap = _overlap(combo, now);
      if (overlap > bestOverlap || (overlap == bestOverlap && combo.length < best!.length)) {
        bestOverlap = overlap;
        best = combo;
      }
    }
    final fallback = fallbackOf(current, branch, path: held);
    if (best == null) return RouteTapCandidate(fallback);
    final candidate = candidateOf(best);
    if (candidate != null) return RouteTapCandidate(candidate);
    return RouteTapCombo(List.unmodifiable(best), stepsOf(best), fallback);
  }

  /// 갈래 [branch]를 품은 후보 가운데 [current] 경로와 가장 많이 겹치는 것(같으면 앞 번호). 조합 검증이 실패했을 때 간다.
  int fallbackOf(int? current, int branch, {List<int>? path}) {
    final now = (path ?? (current == null ? const <int>[] : paths[current])).toSet();
    var fallback = -1;
    var score = -1;
    for (var c = 0; c < paths.length; c++) {
      if (!paths[c].contains(branch)) continue;
      final overlap = _overlap(paths[c], now);
      if (overlap > score) {
        score = overlap;
        fallback = c;
      }
    }
    return fallback;
  }

  /// 경로 [steps]가 이 그림의 갈래를 빈틈없이 이은 것이면 그 갈래 열, 아니면 null이다. 후보에 없는 경로(저장된 경로)를 그림에서
  /// 밝힐 때 쓴다.
  List<int>? pathOf(List<RouteStep> steps) {
    final heads = {for (final branch in branches) branch.steps.first.key: branch};
    final out = <int>[];
    for (var at = 0; at < steps.length;) {
      final branch = heads[steps[at].key];
      if (branch == null || at + branch.steps.length > steps.length) return null;
      for (final (i, step) in branch.steps.indexed) {
        if (steps[at + i].key != step.key) return null;
      }
      out.add(branch.id);
      at += branch.steps.length;
    }
    return out.isEmpty ? null : out;
  }

  /// 갈래 열의 칸 열.
  List<ComboStep> stepsOf(List<int> path) => [
        for (final b in path)
          for (final step in branches[b].steps) step.combo,
      ];

  /// [before]에서 [after]로 옮길 때 누른 갈래 [tapped] 말고 함께 바뀐 구간(경로 차례로 이어진 갈래는 한 구간, 양 끝 노드).
  /// 조합 실패로 다른 후보로 옮길 때 알림 문구에 쓴다 (DESIGN §6.1). [before]가 없으면 비어 있다.
  List<({String from, String to})> changedRanges(int? before, int after, {int? tapped, List<int>? path}) {
    final held = path ?? (before == null ? null : paths[before]);
    if (held == null) return const [];
    final old = held.toSet();
    final out = <({String from, String to})>[];
    String? start;
    String? end;
    for (final id in paths[after]) {
      final branch = branches[id];
      if (!old.contains(id) && id != tapped) {
        start ??= branch.fromNode;
        end = branch.toNode;
      } else if (start != null) {
        out.add((from: start, to: end!));
        start = null;
      }
    }
    if (start != null) out.add((from: start, to: end!));
    return out;
  }
}

/// 갈래 그림을 만든다. [journeys]는 목록 차례의 후보(조합 경로를 더했으면 그것까지), [from]·[to]는 질의의 두 끝, [via]는 경유역,
/// [day]는 노드 자격(그날 정차)을 볼 날이다(날짜 모름이면 길을 찾은 망의 날, [Journey.day]).
/// [nodeWidths]는 노드 이름이 다 들어가는 캡슐 폭(레인 단위)이다. 있으면 배치가 그만큼 자리를 비운다.
RouteTree buildRouteTree(
  Network network,
  List<Journey> journeys, {
  required String from,
  required String to,
  List<String> via = const [],
  DateSpan? day,
  Map<String, double> nodeWidths = const {},
}) {
  if (journeys.isEmpty) return RouteTree.empty;
  final group = network.groupOf;
  final viaGroups = [for (final v in via) group(v)];
  const start = '^', finish = r'$';
  final seqs = [for (final journey in journeys) routeStepsOf(network, journey)];
  final succ = <String, Set<String>>{};
  final pred = <String, Set<String>>{};
  final stepOf = <String, RouteStep>{};
  final candsOf = <String, Set<int>>{};
  final order = <String>[];
  // 경유역에 처음 닿는 칸(후보마다 경유 차례대로). 거기서 갈래를 끊어 경유를 노드로 만든다
  final viaKeys = <String>{};
  // 후보가 걸어서 갈아탄 두 역 묶음
  final walked = <(String, String)>{};
  for (final (c, seq) in seqs.indexed) {
    var prev = start;
    var k = 0;
    // 출발역에서 걸어간 첫 역이 경유역이다. 출발 노드에 함께 들어 있다
    if (k < viaGroups.length && seq.isNotEmpty && seq.first.fromGroup != group(from) && seq.first.fromGroup == viaGroups[k]) k++;
    for (final step in seq) {
      if (!stepOf.containsKey(step.key)) {
        stepOf[step.key] = step;
        order.add(step.key);
      }
      (candsOf[step.key] ??= {}).add(c);
      (succ[prev] ??= {}).add(step.key);
      (pred[step.key] ??= {}).add(prev);
      // 경유역으로 걸어 들어가 거기서 타면 걷기 앞 칸이 경유에 닿는 칸이다
      if (k < viaGroups.length && step.fromGroup == viaGroups[k] && prev != start && stepOf[prev]!.toGroup != step.fromGroup) {
        viaKeys.add(prev);
        k++;
      }
      if (k < viaGroups.length && step.toGroup == viaGroups[k] && step.fromGroup != viaGroups[k]) {
        viaKeys.add(step.key);
        k++;
      }
      if (prev != start && stepOf[prev]!.toGroup != step.fromGroup) walked.add((stepOf[prev]!.toGroup, step.fromGroup));
      prev = step.key;
    }
    (succ[prev] ??= {}).add(finish);
    (pred[finish] ??= {}).add(prev);
    if (seq.isEmpty) continue;
    if (seq.first.fromGroup != group(from)) walked.add((group(from), seq.first.fromGroup));
    if (seq.last.toGroup != group(to)) walked.add((group(to), seq.last.toGroup));
  }
  // 갈래를 끊는 칸. 경유역에, 아래에서 찾는 「두 번 그려질 역」을 더한다
  final cutKeys = {...viaKeys};
  bool starts(String key) {
    final p = pred[key]!;
    if (p.length != 1 || p.single == start) return true;
    if (cutKeys.contains(p.single)) return true;
    return succ[p.single]!.length != 1;
  }

  // 갈래: 앞이 하나뿐이고 그 앞의 뒤도 하나뿐인 칸끼리 사슬로 잇는다
  final chains = <List<String>>[];
  final branchOf = <String, int>{};
  void chainUp() {
    chains.clear();
    branchOf.clear();
    for (final key in order) {
      if (!starts(key)) continue;
      final chain = [key];
      var at = key;
      while (!cutKeys.contains(at) &&
          succ[at]!.length == 1 &&
          succ[at]!.single != finish &&
          pred[succ[at]!.single]!.length == 1 &&
          !branchOf.containsKey(succ[at]!.single) &&
          !chain.contains(succ[at]!.single)) {
        at = succ[at]!.single;
        chain.add(at);
      }
      for (final k in chain) {
        branchOf[k] = chains.length;
      }
      chains.add(chain);
    }
    // 사슬 머리가 아니면서 어느 사슬에도 들지 않은 칸(되짚기 고리)은 따로 갈래로 둔다
    for (final key in order) {
      if (branchOf.containsKey(key)) continue;
      branchOf[key] = chains.length;
      chains.add([key]);
    }
  }

  // 한 역은 한 번만 그린다: 갈래 안에서 계통이 바뀌는 역(작은 고리)이 다른 갈래의 고리나 접점과 같은 역이면, 거기서 갈래를 끊어 모두 한
  // 접점으로 모은다. 지나거나 서기만 하는 갈래는 끊지 않는다(그 역을 비켜 지난다)
  // 걸어서 갈아탄 두 역은 한 자리로 센다. 그 둘을 열차로 잇는 다른 후보가 있으면 떠난 자리로 돌아오는 고리가 된다
  final placeOf = <String, String>{};
  String place(String group) {
    var at = group;
    while (placeOf[at] != null) {
      at = placeOf[at]!;
    }
    return at;
  }

  for (final (a, b) in walked) {
    final x = place(a), y = place(b);
    // 출발과 도착은 한 자리가 되지 않는다(가운데 역이 두 끝 모두에서 걸어갈 수 있는 곳)
    final apart = {x, y}.containsAll([place(group(from)), place(group(to))]);
    if (x != y && !apart) placeOf[y] = x;
  }
  for (var again = true; again;) {
    chainUp();
    again = false;
    final drawn = <String, int>{};
    final changes = <String, List<String>>{};
    for (final chain in chains) {
      final ends = {place(stepOf[chain.first]!.fromGroup), place(stepOf[chain.last]!.toGroup)};
      for (final g in ends) {
        drawn[g] = math.max(drawn[g] ?? 0, 1);
      }
    }
    for (final chain in chains) {
      for (var i = 0; i + 1 < chain.length; i++) {
        final step = stepOf[chain[i]]!;
        if (step.routeId == stepOf[chain[i + 1]]!.routeId) continue;
        final at = place(step.toGroup);
        drawn[at] = (drawn[at] ?? 0) + 1;
        (changes[at] ??= []).add(chain[i]);
      }
    }
    for (final MapEntry(key: g, value: keys) in changes.entries) {
      if (drawn[g]! > 1) again = keys.map(cutKeys.add).contains(true) || again;
    }
  }
  final n = chains.length;
  final preds = [for (var b = 0; b < n; b++) <int>{}];
  final succs = [for (var b = 0; b < n; b++) <int>{}];
  for (var b = 0; b < n; b++) {
    for (final p in pred[chains[b].first]!) {
      if (p == start) {
        preds[b].add(_startMark);
      } else if (branchOf[p] != b) {
        preds[b].add(branchOf[p]!);
      }
    }
    for (final s in succ[chains[b].last]!) {
      if (s == finish) {
        succs[b].add(_endMark);
      } else if (branchOf[s] != b) {
        succs[b].add(branchOf[s]!);
      }
    }
  }
  final paths = [
    for (final seq in seqs)
      [for (final step in seq) branchOf[step.key]!].fold<List<int>>([], (out, b) {
        if (out.isEmpty || out.last != b) out.add(b);
        return out;
      }),
  ];
  bool endsAtVia(int b) => viaKeys.contains(chains[b].last);
  // 경유 구간: 갈래 앞에 끝난 경유 갈래 수(가장 긴 것)
  final sectionMemo = <int, int>{};
  int sectionOf(int id, int depth) {
    if (id < 0 || depth > n + 2) return 0;
    final held = sectionMemo[id];
    if (held != null) return held;
    var most = 0;
    for (final p in preds[id]) {
      if (p < 0) continue;
      most = math.max(most, sectionOf(p, depth + 1) + (endsAtVia(p) ? 1 : 0));
    }
    return sectionMemo[id] = most;
  }

  final section = [for (var b = 0; b < n; b++) sectionOf(b, 0)];
  final lastSection = section.fold(0, math.max);
  int meters(int b) => [for (final k in chains[b]) stepOf[k]!.meters].fold(0, (sum, m) => sum + m);

  // 접점: 갈래의 끝과 다음 갈래의 처음은 한 접점이다. 그다음 같은 역 묶음의 접점을 하나로 모은다(경유가 있으면 경유 구간마다 하나).
  // 갈래 b의 처음은 2b, 끝은 2b + 1, 출발은 2n, 도착은 2n + 1이다
  final startPort = 2 * n;
  final endPort = 2 * n + 1;
  final root = [for (var p = 0; p < 2 * n + 2; p++) p];
  int find(int p) {
    while (root[p] != p) {
      p = root[p] = root[root[p]];
    }
    return p;
  }

  void join(int a, int b) {
    final x = find(a), y = find(b);
    if (x != y) root[math.max(x, y)] = math.min(x, y);
  }

  for (var b = 0; b < n; b++) {
    if (preds[b].contains(_startMark)) join(2 * b, startPort);
    if (succs[b].contains(_endMark)) join(2 * b + 1, endPort);
    for (final s in succs[b]) {
      if (s >= 0) join(2 * b + 1, 2 * s);
    }
  }
  String nodeAt(int port) => port == startPort
      ? from
      : (port == endPort ? to : (port.isEven ? stepOf[chains[port ~/ 2].first]!.from : stepOf[chains[port ~/ 2].last]!.to));
  // 그 끝에 닿는 계통이 그날 그 역 묶음 어느 노드에든 서는가
  final halts = [
    for (var p = 0; p < 2 * n; p++)
      () {
        final step = stepOf[p.isEven ? chains[p ~/ 2].first : chains[p ~/ 2].last]!;
        return network.stationNodes(nodeAt(p)).any((node) => network.stopsOn(step.routeId, node, day));
      }(),
  ];
  final knots = <_Knot>[];
  final knotOf = List.filled(2 * n + 2, -1);
  final byKey = <String, int>{};
  final members = <int, List<int>>{};
  for (final p in [startPort, for (var p = 0; p < 2 * n; p++) p, endPort]) {
    (members[find(p)] ??= []).add(p);
  }
  for (final ports in members.values) {
    final isStart = ports.contains(startPort);
    final isEnd = ports.contains(endPort);
    final viaEnd = ports.where((p) => p < 2 * n && p.isOdd && endsAtVia(p ~/ 2)).firstOrNull;
    final real = ports.where((p) => p < 2 * n);
    final g = place(group(nodeAt(ports.first)));
    final key = viaEnd != null
        ? 'via ${section[viaEnd ~/ 2]}'
        : '$g@${isStart ? 0 : (isEnd ? lastSection : section[real.first ~/ 2])}';
    final at = byKey.putIfAbsent(key, () {
      knots.add(_Knot(g, nodeAt(isEnd ? endPort : ports.first)));
      return knots.length - 1;
    });
    final knot = knots[at]
      ..via |= viaEnd != null
      ..end |= isStart || isEnd
      ..stops |= isStart || isEnd || viaEnd != null || real.every((p) => halts[p]);
    for (final p in ports) {
      knotOf[p] = at;
      knot.places.putIfAbsent(group(nodeAt(p)), () => nodeAt(p));
      if (p >= 2 * n) continue;
      (p.isEven ? knot.leaves : knot.arrives).add(p ~/ 2);
    }
  }
  final startKnot = knotOf[startPort];
  final endKnot = knotOf[endPort];
  int headOf(int b) => knotOf[2 * b];
  int tailOf(int b) => knotOf[2 * b + 1];

  // 띠: 출발부터의 가장 긴 길. 후보마다 역 차례가 엇갈리면(순환) 앞 후보의 차례를 따르고, 거스르는 갈래는 아래에서 위로 달린다
  final below = [for (final _ in knots) <int>{}];
  bool reaches(int a, int b) {
    final seen = <int>{a};
    final queue = [a];
    while (queue.isNotEmpty) {
      final at = queue.removeLast();
      if (at == b) return true;
      queue.addAll(below[at].where(seen.add));
    }
    return false;
  }

  void above(int a, int b) {
    if (a != b && !reaches(b, a)) below[a].add(b);
  }

  for (var k = 0; k < knots.length; k++) {
    above(startKnot, k);
    above(k, endKnot);
  }
  // 경유역: 앞 구간의 접점은 모두 위, 뒤 구간의 접점은 모두 아래
  for (final (k, knot) in knots.indexed) {
    if (!knot.via) continue;
    final at = section[knot.arrives.firstWhere(endsAtVia)];
    for (var b = 0; b < n; b++) {
      if (section[b] <= at) above(headOf(b), k);
      if (section[b] > at) above(k, tailOf(b));
    }
  }
  for (final path in paths) {
    for (final b in path) {
      above(headOf(b), tailOf(b));
    }
  }
  void setBands() {
    final memo = <int, int>{};
    int bandOf(int k) => memo[k] ??= () {
          var most = 0;
          for (var a = 0; a < knots.length; a++) {
            if (below[a].contains(k)) most = math.max(most, bandOf(a) + 1);
          }
          return most;
        }();
    for (final (k, knot) in knots.indexed) {
      knot.band = bandOf(k);
    }
  }

  // 짧은 병주 묶음: 두 접점이 같고 모두 문턱 이하
  final byEnds = <(int, int), List<int>>{};
  for (var b = 0; b < n; b++) {
    if (headOf(b) != tailOf(b)) (byEnds[(headOf(b), tailOf(b))] ??= []).add(b);
  }
  final bundle = List<int?>.filled(n, null);
  final bundleIndex = List.filled(n, 0);
  final bundled = <int, int>{};
  var bundles = 0;
  for (final same in byEnds.values) {
    if (same.length < 2 || same.any((b) => meters(b) > bundleMeters)) continue;
    for (final (i, b) in same.indexed) {
      bundle[b] = bundles;
      bundleIndex[b] = i;
    }
    bundled[same.first] = same.length;
    bundles++;
  }
  final cands = [for (var b = 0; b < n; b++) candsOf[chains[b].first]!];
  List<FigureKnot> knotsNow() => [
        for (final knot in knots) (band: knot.band, width: knot.via || !knot.stops ? 0.0 : (nodeWidths[knot.node] ?? 0.0)),
      ];
  List<FigureBar> barsNow() => [
        for (var b = 0; b < n; b++)
          (
            upper: knots[headOf(b)].band <= knots[tailOf(b)].band ? headOf(b) : tailOf(b),
            lower: knots[headOf(b)].band <= knots[tailOf(b)].band ? tailOf(b) : headOf(b),
            candidates: cands[b],
            lead: bundle[b] == null ? b : byEnds[(headOf(b), tailOf(b))]!.first,
            count: bundled[b] ?? 1,
          ),
      ];
  int crossed() => fewestCrossings(candidates: journeys.length, knots: knotsNow(), bars: barsNow());

  setBands();
  // 교차가 남으면 같은 띠의 두 접점 가운데 하나를 한 띠 내려 풀리는지 본다(띠가 늘 수 있어, 교차가 줄 때만 받는다)
  for (var left = crossed(), better = true; left > 0 && better;) {
    better = false;
    ({int a, int k})? pick;
    for (var a = 0; a < knots.length; a++) {
      for (var k = 0; k < knots.length; k++) {
        if (a == k || knots[a].band != knots[k].band || reaches(k, a)) continue;
        below[a].add(k);
        setBands();
        final count = crossed();
        if (count < left) {
          left = count;
          pick = (a: a, k: k);
        }
        below[a].remove(k);
        setBands();
      }
    }
    if (pick != null) {
      below[pick.a].add(pick.k);
      setBands();
      better = true;
    }
  }
  final placed = placeRouteFigure(candidates: journeys.length, knots: knotsNow(), bars: barsNow(), paths: paths);
  final rows = knots[endKnot].band;

  final combos = _combosOf(network, day, preds: preds, succs: succs, knots: knots, knotOf: knotOf, halts: halts, nodeAt: nodeAt);
  final branches = [
    for (var b = 0; b < n; b++)
      RouteBranch._(
        b,
        List.unmodifiable([for (final k in chains[b]) stepOf[k]!]),
        Set.unmodifiable(cands[b]),
        section: section[b],
        top: math.min(knots[headOf(b)].band, knots[tailOf(b)].band),
        bottom: math.max(knots[headOf(b)].band, knots[tailOf(b)].band),
        up: knots[headOf(b)].band > knots[tailOf(b)].band,
        rowX: List.unmodifiable(placed.rowX[b]),
        bandX: List.unmodifiable(placed.bandX[b]),
        bundle: bundle[b],
        bundleIndex: bundleIndex[b],
      ),
  ];
  final bands = [for (var band = 0; band <= rows; band++) <RouteJunction>[]];
  for (final k in [for (var k = 0; k < knots.length; k++) k]..sort((a, b) => placed.lo[a].compareTo(placed.lo[b]))) {
    final knot = knots[k];
    final touching = {...knot.arrives, ...knot.leaves};
    bands[knot.band].add(RouteJunction(
      group: knot.group,
      node: knot.node,
      via: knot.via,
      end: knot.end,
      stops: knot.stops,
      uppers: Set.unmodifiable({for (final b in touching) if (branches[b].bottom == knot.band && !branches[b].loop) b}),
      lowers: Set.unmodifiable({for (final b in touching) if (branches[b].top == knot.band) b}),
      lo: placed.lo[k],
      hi: placed.hi[k],
      arrives: Set.unmodifiable(knot.arrives),
      leaves: Set.unmodifiable(knot.leaves),
      places: List.unmodifiable(knot.places.values),
    ));
  }
  return RouteTree._(
    List.unmodifiable(branches),
    rows,
    List.unmodifiable([for (final band in bands) List<RouteJunction>.unmodifiable(band)]),
    placed.lanes,
    List.unmodifiable([for (final path in paths) List<int>.unmodifiable(path)]),
    List.unmodifiable(combos),
    List.unmodifiable(placed.crossings),
    (node: from, group: group(from)),
    (node: to, group: group(to)),
  );
}

/// 갈래 그래프의 출발→도착 경로(조합). [preds]·[succs]는 갈래마다의 앞뒤 갈래, [knotOf]·[halts]·[nodeAt]은 접점 번호(갈래 b의 처음 2b, 끝 2b + 1,
/// 출발 2n)로 읽는 노드·그날 서는지·역이다.
List<List<int>> _combosOf(
  Network network,
  DateSpan? day, {
  required List<Set<int>> preds,
  required List<Set<int>> succs,
  required List<_Knot> knots,
  required List<int> knotOf,
  required List<bool> halts,
  required String Function(int port) nodeAt,
}) {
  int tailOf(int b) => knotOf[2 * b + 1];
  final combos = <List<int>>[];
  final been = <int>{knotOf[2 * preds.length]};
  // 갈아타는 두 노드: 같은 역이거나 그날 걸어서 갈아탈 수 있다
  bool meets(int here, int next) {
    final a = nodeAt(2 * here + 1), b = nodeAt(2 * next);
    return network.sameStation(a, b) || network.walkable(a, b, day);
  }
  void walk(int here, List<int> path) {
    if (combos.length >= routeComboLimit) return;
    // 노드에서는 그날 서는 갈래가 그 노드에서 서며 떠나는 어느 갈래로도 이어진다(지나온 노드로는 돌아가지 않음). 그 밖은 실제 후보가
    // 이은 갈래만
    final knot = here < 0 ? null : knots[tailOf(here)];
    final next = here < 0
        ? [for (var b = 0; b < preds.length; b++) if (preds[b].contains(_startMark)) b]
        : {
            ...succs[here],
            if (knot!.stops && (knot.via || knot.end || halts[2 * here + 1]))
              for (final y in knot.leaves)
                if ((knot.via || knot.end || halts[2 * y]) && !been.contains(tailOf(y)) && meets(here, y)) y,
          }.toList()
      ..sort();
    for (final y in next) {
      if (y == _endMark) {
        combos.add(List.unmodifiable(path));
        continue;
      }
      if (path.contains(y)) continue;
      final fresh = been.add(tailOf(y));
      path.add(y);
      walk(y, path);
      path.removeLast();
      if (fresh) been.remove(tailOf(y));
    }
  }

  walk(_startMark, []);
  return combos;
}

/// 접점을 모으는 동안의 자료.
final class _Knot {
  _Knot(this.group, this.node);

  final String group;
  final String node;
  bool via = false;
  bool end = false;
  bool stops = false;
  int band = 0;

  /// 여기서 끝나는 갈래와 시작하는 갈래(타는 방향).
  final arrives = <int>{};
  final leaves = <int>{};

  /// 역 묶음 → 처음 닿은 노드.
  final places = <String, String>{};
}
