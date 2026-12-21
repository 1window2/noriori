import 'dart:math' as math;

import '../date/date_span.dart';
import 'journey_finder.dart';
import 'network.dart';

// 「경로 그림」: 후보 목록을 돕는 보조 그림의 모델 (v1.1.0-candidate-display.md·v1.1.0-route-tree.md). 화면은 이 모델만 그린다.
//
// - 갈래 = 같은 후보 묶음이 함께 지나는 칸의 사슬. 노드에서 노드까지다.
// - 접점 = 후보들이 같은 칸을 같은 노선으로 함께 타기 시작하거나 그만두는 역. 역을 스치기만 하면(新幹線 통과 등) 접점이 아니다.
// - 접점에 닿는 계통이 그날 모두 그 역 묶음에 서야 「노드」(역 캡슐)다. 아니면 이름 없는 합류로만 그리고 조합을 잇지 않는다.
// - 경유역은 늘 노드이고 한 띠에 모은다(경유 사이 구간마다 층을 따로 센다).
// - 양 끝 노드·층이 같고 모두 [bundleMeters] 이하인 갈래는 한 레인에 묶는다(도심 병주).
// - 고르기는 늘 완성된 후보 하나(또는 선택 없음)다. 갈래를 누르면 그 갈래를 품고 지금 경로와 가장 많이 겹치는 경로로 간다.

/// 짧은 병주 묶음 문턱(m). 양 끝 노드·층이 같은 갈래가 모두 이 이하면 한 레인에 묶는다 (v1.1.0-route-tree.md §3).
const bundleMeters = 8000;

/// 갈래 그래프에서 세는 출발→도착 경로 수 상한. 실측 최대 십여 개다 (v1.1.0-route-tree.md §2.2).
const routeComboLimit = 2000;

/// 노드 캡슐이 닿는 레인 범위 양옆으로 비워 두는 폭(레인 단위). 닿지 않는 갈래는 이 밖으로 지난다.
const nodeClearLanes = 0.5;

/// 레인 순열을 모두 재 보는 후보 수 상한. 넘으면 목록 차례 그대로 둔다(1번이 가운데에 가깝게).
const routeLayoutExhaustive = 7;

/// 노드 침범 하나의 배치 비용. 겹침(100)·교차(1)보다 늘 무거워 침범 수가 배치의 1순위 목적이 된다.
const intrusionWeight = 1e6;

/// 침범 없애기 단계의 최대 회수.
const routeLayoutRounds = 40;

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
  String group(String node) => network.data.nodeGroups[node] ?? node;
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

/// 갈래 안의 한 계통 묶음. 묶음 사이 역이 갈래 안 갈아탐(작은 점·이름)이다.
final class RouteRun {
  const RouteRun({required this.lineId, required this.routeId, required this.from, required this.to, required this.meters});

  final String lineId;
  final String routeId;
  final String from;
  final String to;
  final int meters;
}

/// 갈래 하나.
final class RouteBranch {
  RouteBranch._(
    this.id,
    this.steps,
    this.candidates, {
    required this.preds,
    required this.succs,
    required this.section,
    required this.layer,
    required this.last,
    required this.x,
    required this.bundle,
    required this.bundleIndex,
  });

  final int id;
  final List<RouteStep> steps;

  /// 이 갈래를 지나는 후보(목록 차례 번호).
  final Set<int> candidates;

  /// 앞뒤 갈래. [startMark]는 출발, [endMark]는 도착이다.
  final Set<int> preds;
  final Set<int> succs;

  static const startMark = -1;
  static const endMark = -2;

  /// 경유 구간 번호(앞에 지난 경유 수).
  final int section;

  /// 처음 층과 마지막 층(1부터). 띠 b는 층 b와 b + 1 사이다.
  final int layer;
  final int last;

  /// 가로 자리(레인 단위, 0부터).
  final double x;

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

  /// 이 접점에서 끝나는 갈래와 시작하는 갈래.
  final Set<int> uppers;
  final Set<int> lowers;

  /// 캡슐이 덮는 가로 범위(레인 단위): 닿는 갈래의 자리 가운데 가장 왼쪽·오른쪽. 그림은 이 범위만 캡슐로 덮고(양옆 여백은
  /// 화면 몫), 닿지 않는 레인은 캡슐 밖으로 지난다. 그 역을 지나기만 하는 갈래만 캡슐 뒤로 지날 수 있다.
  final double lo;
  final double hi;
}

/// 갈래를 눌렀을 때 갈 곳.
sealed class RouteTap {
  const RouteTap();
}

/// 지금 경로의 갈래를 다시 눌렀다: 선택 해제(모든 갈래 원래 밝기, 저장 막힘, v1.1.0-candidate-display.md §3).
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
  const RouteTree._(this.branches, this.rows, this.bands, this.lanes, this.paths, this.combos, this.intrusions);

  static const empty = RouteTree._([], 0, [], 0, [], [], []);

  final List<RouteBranch> branches;

  /// 층 수. 띠는 0(출발)부터 [rows](도착)까지다.
  final int rows;

  /// 띠마다의 접점.
  final List<List<RouteJunction>> bands;

  /// 그림 폭(레인 단위).
  final double lanes;

  /// 후보마다 지나는 갈래(차례대로).
  final List<List<int>> paths;

  /// 갈래 그래프의 출발→도착 경로(실제로 이을 수 있는 것만, [routeComboLimit]까지).
  final List<List<int>> combos;

  /// 배치가 끝내 피하지 못한 노드 침범(띠, 그 띠의 접점 차례, 갈래). 늘 비어 있어야 한다(시험이 본다).
  final List<({int band, int junction, int branch})> intrusions;

  int get candidateCount => paths.length;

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
  RouteTap tap(int? current, int branch) {
    if (current == null) {
      for (var c = 0; c < paths.length; c++) {
        if (paths[c].contains(branch)) return RouteTapCandidate(c);
      }
      return const RouteTapClear();
    }
    final now = paths[current].toSet();
    if (now.contains(branch)) return const RouteTapClear();
    List<int>? best;
    var bestOverlap = -1;
    for (final path in combos) {
      if (!path.contains(branch)) continue;
      final overlap = _overlap(path, now);
      if (overlap > bestOverlap || (overlap == bestOverlap && path.length < best!.length)) {
        bestOverlap = overlap;
        best = path;
      }
    }
    final fallback = fallbackOf(current, branch);
    if (best == null) return RouteTapCandidate(fallback);
    final candidate = candidateOf(best);
    if (candidate != null) return RouteTapCandidate(candidate);
    return RouteTapCombo(List.unmodifiable(best), stepsOf(best), fallback);
  }

  /// 갈래 [branch]를 품은 후보 가운데 [current] 경로와 가장 많이 겹치는 것(같으면 앞 번호). 조합 검증이 실패했을 때 간다.
  int fallbackOf(int? current, int branch) {
    final now = current == null ? const <int>{} : paths[current].toSet();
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

  /// 갈래 열의 칸 열.
  List<ComboStep> stepsOf(List<int> path) => [
        for (final b in path)
          for (final step in branches[b].steps) step.combo,
      ];

  /// [before]에서 [after]로 옮길 때 누른 갈래 [tapped] 말고 함께 바뀐 구간(경로 차례로 이어진 갈래는 한 구간, 양 끝 노드).
  /// 조합 실패로 다른 후보로 옮길 때 알림 문구에 쓴다 (v1.1.0-candidate-display.md §4). [before]가 없으면 비어 있다.
  List<({String from, String to})> changedRanges(int? before, int after, {int? tapped}) {
    if (before == null) return const [];
    final old = paths[before].toSet();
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
RouteTree buildRouteTree(
  Network network,
  List<Journey> journeys, {
  required String from,
  required String to,
  List<String> via = const [],
  DateSpan? day,
}) {
  if (journeys.isEmpty) return RouteTree.empty;
  String group(String node) => network.data.nodeGroups[node] ?? node;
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
  for (final (c, seq) in seqs.indexed) {
    var prev = start;
    var k = 0;
    for (final step in seq) {
      if (!stepOf.containsKey(step.key)) {
        stepOf[step.key] = step;
        order.add(step.key);
      }
      (candsOf[step.key] ??= {}).add(c);
      (succ[prev] ??= {}).add(step.key);
      (pred[step.key] ??= {}).add(prev);
      if (k < viaGroups.length && step.toGroup == viaGroups[k] && step.fromGroup != viaGroups[k]) {
        viaKeys.add(step.key);
        k++;
      }
      prev = step.key;
    }
    (succ[prev] ??= {}).add(finish);
    (pred[finish] ??= {}).add(prev);
  }
  bool starts(String key) {
    final p = pred[key]!;
    if (p.length != 1 || p.single == start) return true;
    if (viaKeys.contains(p.single)) return true;
    return succ[p.single]!.length != 1;
  }

  // 갈래: 앞이 하나뿐이고 그 앞의 뒤도 하나뿐인 칸끼리 사슬로 잇는다
  final chains = <List<String>>[];
  final branchOf = <String, int>{};
  for (final key in order) {
    if (!starts(key)) continue;
    final chain = [key];
    var at = key;
    while (!viaKeys.contains(at) &&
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
  final n = chains.length;
  final preds = [for (var b = 0; b < n; b++) <int>{}];
  final succs = [for (var b = 0; b < n; b++) <int>{}];
  for (var b = 0; b < n; b++) {
    for (final p in pred[chains[b].first]!) {
      if (p == start) {
        preds[b].add(RouteBranch.startMark);
      } else if (branchOf[p] != b) {
        preds[b].add(branchOf[p]!);
      }
    }
    for (final s in succ[chains[b].last]!) {
      if (s == finish) {
        succs[b].add(RouteBranch.endMark);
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
  // 층: 구간 머리부터의 가장 긴 경로를 앞 구간 깊이만큼 민다(경유가 한 띠에 모이게)
  final localMemo = <int, int>{};
  int localOf(int id, int depth) {
    if (id < 0 || depth > n + 2) return 0;
    final held = localMemo[id];
    if (held != null) return held;
    var most = 0;
    for (final p in preds[id]) {
      if (p < 0 || section[p] != section[id]) continue;
      most = math.max(most, localOf(p, depth + 1));
    }
    return localMemo[id] = 1 + most;
  }

  final sections = section.fold(0, math.max) + 1;
  final depth = List.filled(sections, 0);
  for (var b = 0; b < n; b++) {
    depth[section[b]] = math.max(depth[section[b]], localOf(b, 0));
  }
  final offset = List.filled(sections, 0);
  for (var s = 1; s < sections; s++) {
    offset[s] = offset[s - 1] + depth[s - 1];
  }
  final layer = [for (var b = 0; b < n; b++) offset[section[b]] + localOf(b, 0)];
  var endLayer = 1;
  for (var b = 0; b < n; b++) {
    if (succs[b].contains(RouteBranch.endMark)) endLayer = math.max(endLayer, layer[b] + 1);
  }
  final last = [
    for (var b = 0; b < n; b++)
      math.max(layer[b], succs[b].map((s) => s == RouteBranch.endMark ? endLayer : layer[s]).fold(endLayer, math.min) - 1),
  ];
  final rows = endLayer - 1;
  int meters(int b) => [for (final k in chains[b]) stepOf[k]!.meters].fold(0, (sum, m) => sum + m);

  // 짧은 병주 묶음: 양 끝 역 묶음·층이 같고 모두 문턱 이하
  final byEnds = <String, List<int>>{};
  for (var b = 0; b < n; b++) {
    final head = stepOf[chains[b].first]!;
    final tail = stepOf[chains[b].last]!;
    (byEnds['${head.fromGroup}>${tail.toGroup}@${layer[b]}:${last[b]}'] ??= []).add(b);
  }
  final bundle = List<int?>.filled(n, null);
  final bundleIndex = List.filled(n, 0);
  var bundles = 0;
  for (final members in byEnds.values) {
    if (members.length < 2 || members.any((b) => meters(b) > bundleMeters)) continue;
    for (final (i, b) in members.indexed) {
      bundle[b] = bundles;
      bundleIndex[b] = i;
    }
    bundles++;
  }

  // 띠의 접점
  final bandRows = [for (var b = 0; b <= rows; b++) <_Junction>[]];
  _Junction at(int band, String node, {bool via = false, bool end = false}) {
    final g = group(node);
    for (final junction in bandRows[band]) {
      if (junction.group == g) return junction;
    }
    final junction = _Junction(g, node, via: via, end: end);
    bandRows[band].add(junction);
    return junction;
  }

  for (var b = 0; b < n; b++) {
    if (preds[b].contains(RouteBranch.startMark)) at(0, from, end: true).lowers.add(b);
    if (succs[b].contains(RouteBranch.endMark)) at(rows, to, end: true).uppers.add(b);
    for (final s in succs[b]) {
      if (s < 0) continue;
      final junction = at(last[b], stepOf[chains[b].last]!.to, via: endsAtVia(b));
      junction.uppers.add(b);
      junction.lowers.add(s);
    }
  }
  // 노드 규칙: 닿는 계통이 그날 그 역 묶음 어느 노드에든 서야 한다
  for (final band in bandRows) {
    for (final junction in band) {
      if (junction.end || junction.via) continue;
      final touch = <(String, String)>{
        for (final u in junction.uppers) (stepOf[chains[u].last]!.routeId, stepOf[chains[u].last]!.to),
        for (final l in junction.lowers) (stepOf[chains[l].first]!.routeId, stepOf[chains[l].first]!.from),
      };
      junction.stops = touch.every((rn) => network.stationNodes(rn.$2).any((node) => network.stopsOn(rn.$1, node, day)));
    }
  }
  final x = List.filled(n, 0.0);
  // 갈래가 실제로 그려지는 위 끝 층: 앞 갈래가 더 위 띠에서 끝나면 그 띠까지 늘린다(층 건너뛰는 이음)
  final top = [...layer];
  for (var band = 0; band <= rows; band++) {
    for (final junction in bandRows[band]) {
      for (final l in junction.lowers) {
        top[l] = math.min(top[l], band + 1);
      }
    }
  }
  // 그 역 묶음을 지나기만 하는(서지 않는) 갈래: 노드 캡슐 뒤로 지나가도 된다
  bool passesThrough(int b, String g) {
    final steps = chains[b];
    for (var k = 0; k + 1 < steps.length; k++) {
      if (stepOf[steps[k]]!.toGroup == g) return true;
    }
    return false;
  }

  /// 노드 침범: 노드(역 캡슐)는 그 역에 닿는 갈래의 레인 범위만 덮고 그림의 가장 위 층이다. 그 역에 닿지 않고 지나지도 않는
  /// 갈래가 그 띠를 캡슐 범위 안에서 가로지르면 침범이다(사용자 결정 2026-12-22). 이름 없는 합류(노드 아님)는 보지 않는다.
  List<({int band, int junction, int branch})> intrusions() {
    final out = <({int band, int junction, int branch})>[];
    for (var band = 0; band <= rows; band++) {
      for (final (j, junction) in bandRows[band].indexed) {
        if (!junction.stops && !junction.via && !junction.end) continue;
        final touching = {...junction.uppers, ...junction.lowers};
        if (touching.isEmpty) continue;
        final lo = touching.map((b) => x[b]).reduce(math.min) - nodeClearLanes;
        final hi = touching.map((b) => x[b]).reduce(math.max) + nodeClearLanes;
        for (var c = 0; c < n; c++) {
          if (touching.contains(c) || top[c] > band || last[c] < band + 1) continue;
          if (passesThrough(c, junction.group)) continue;
          if (x[c] > lo && x[c] < hi) out.add((band: band, junction: j, branch: c));
        }
      }
    }
    return out;
  }

  // 가로 자리: 후보마다 집 레인을 정하고 갈래는 지나는 후보 레인의 평균. 겹침·교차·흩어짐이 가장 적고 1번이 가운데에 가까운 순열
  final cands = [for (var b = 0; b < n; b++) candsOf[chains[b].first]!];
  final count = journeys.length;
  void place(List<int> lanes) {
    for (var b = 0; b < n; b++) {
      x[b] = cands[b].map((c) => lanes[c]).reduce((a, c) => a + c) / cands[b].length;
    }
  }

  double costOf(List<int> lanes) {
    place(lanes);
    var cost = 0.0;
    for (var r = 1; r <= rows; r++) {
      final row = [for (var b = 0; b < n; b++) if (layer[b] <= r && last[b] >= r) b];
      for (var i = 0; i < row.length; i++) {
        for (var j = i + 1; j < row.length; j++) {
          if (bundle[row[i]] != null && bundle[row[i]] == bundle[row[j]]) continue;
          if ((x[row[i]] - x[row[j]]).abs() < 0.75) cost += 100;
        }
      }
    }
    for (var b = 0; b < n; b++) {
      final own = cands[b].map((c) => lanes[c]);
      cost += 2 * ((own.reduce(math.max) - own.reduce(math.min)) - (own.length - 1));
    }
    final arcs = <(int, double, double)>[];
    for (var b = 0; b < n; b++) {
      for (final s in succs[b]) {
        if (s >= 0) arcs.add((last[b], x[b], x[s]));
      }
    }
    for (var i = 0; i < arcs.length; i++) {
      for (var j = i + 1; j < arcs.length; j++) {
        if (arcs[i].$1 != arcs[j].$1) continue;
        if ((arcs[i].$2 - arcs[j].$2) * (arcs[i].$3 - arcs[j].$3) < 0) cost += 1;
      }
    }
    // 노드 침범 최소가 1순위 목적이다(겹침·교차보다 늘 무겁게)
    cost += intrusionWeight * intrusions().length;
    return cost + 0.3 * (lanes[0] - (count - 1) / 2).abs();
  }

  // 순열이 많으면 1번을 가운데에 두고 나머지를 차례대로 양옆에 둔다
  var best = [for (var i = 0; i < count; i++) i];
  if (count <= routeLayoutExhaustive) {
    var bestCost = double.infinity;
    final lanes = [for (var i = 0; i < count; i++) i];
    void permute(int k) {
      if (k == count) {
        final cost = costOf(lanes);
        if (cost < bestCost) {
          bestCost = cost;
          best = [...lanes];
        }
        return;
      }
      for (var i = k; i < count; i++) {
        final held = lanes[k];
        lanes[k] = lanes[i];
        lanes[i] = held;
        permute(k + 1);
        lanes[i] = lanes[k];
        lanes[k] = held;
      }
    }

    permute(0);
  } else {
    final middle = (count - 1) ~/ 2;
    best = List.filled(count, 0);
    for (var c = 0; c < count; c++) {
      final step = (c + 1) ~/ 2;
      best[c] = (middle + (c.isOdd ? -step : step)).clamp(0, count - 1);
    }
  }
  place(best);
  // 묶음은 한 자리(평균)에 모은다
  for (var g = 0; g < bundles; g++) {
    final members = [for (var b = 0; b < n; b++) if (bundle[b] == g) b];
    final mean = members.map((b) => x[b]).reduce((a, c) => a + c) / members.length;
    for (final b in members) {
      x[b] = mean;
    }
  }
  // 같은 층에서 너무 붙은 갈래를 벌린다(묶음은 대표 하나만)
  void spread() {
    for (var round = 0; round < 12; round++) {
      var moved = false;
      for (var r = 1; r <= rows; r++) {
        final row = [for (var b = 0; b < n; b++) if (layer[b] <= r && last[b] >= r && (bundle[b] == null || bundleIndex[b] == 0)) b]
          ..sort((a, c) => x[a] != x[c] ? x[a].compareTo(x[c]) : a.compareTo(c));
        for (var i = 1; i < row.length; i++) {
          final gap = x[row[i]] - x[row[i - 1]];
          if (gap < 0.95) {
            final push = (0.95 - gap) / 2;
            x[row[i - 1]] -= push;
            x[row[i]] += push;
            moved = true;
          }
        }
        for (final head in row.where((b) => bundle[b] != null)) {
          for (var b = 0; b < n; b++) {
            if (bundle[b] == bundle[head]) x[b] = x[head];
          }
        }
      }
      if (!moved) break;
    }
  }

  spread();
  // 노드 침범 없애기(1순위): 후보 레인 순열로도 남는 침범은 갈래 자리를 옮겨 없앤다. 노드에 닿지 않는 갈래는 노드 바깥 양쪽으로
  // 밀고, 노드는 닿는 갈래 쪽으로 모은다. 캡슐은 둘로 나누지 않는다. 움직임마다 전체 배치 비용(침범 > 겹침 > 교차 > 이음 길이·폭)을
  // 다시 재서 가장 싼 것을 받고, 더 줄지 않으면 멈춘다.
  double xCost() {
    var cost = intrusionWeight * intrusions().length;
    for (var r = 1; r <= rows; r++) {
      final row = [for (var b = 0; b < n; b++) if (layer[b] <= r && last[b] >= r) b];
      for (var i = 0; i < row.length; i++) {
        for (var j = i + 1; j < row.length; j++) {
          if (bundle[row[i]] != null && bundle[row[i]] == bundle[row[j]]) continue;
          if ((x[row[i]] - x[row[j]]).abs() < 0.75) cost += 100;
        }
      }
    }
    final arcs = <(int, double, double)>[];
    for (var b = 0; b < n; b++) {
      for (final s in succs[b]) {
        if (s < 0) continue;
        arcs.add((last[b], x[b], x[s]));
        cost += 0.05 * (x[b] - x[s]).abs();
      }
    }
    for (var i = 0; i < arcs.length; i++) {
      for (var j = i + 1; j < arcs.length; j++) {
        if (arcs[i].$1 == arcs[j].$1 && (arcs[i].$2 - arcs[j].$2) * (arcs[i].$3 - arcs[j].$3) < 0) cost += 1;
      }
    }
    return cost + 0.2 * (x.reduce(math.max) - x.reduce(math.min));
  }

  void shiftBranch(int c, double to) {
    final shift = to - x[c];
    for (var b = 0; b < n; b++) {
      if (b == c || (bundle[c] != null && bundle[b] == bundle[c])) x[b] += shift;
    }
  }

  for (var round = 0; round < routeLayoutRounds; round++) {
    final found = intrusions();
    if (found.isEmpty) break;
    final base = [...x];
    var bestCost = xCost();
    List<double>? bestX;
    void tryMove(void Function() move) {
      move();
      spread();
      final cost = xCost();
      if (cost < bestCost - 1e-9) {
        bestCost = cost;
        bestX = [...x];
      }
      x.setAll(0, base);
    }

    for (final hit in found.take(6)) {
      final junction = bandRows[hit.band][hit.junction];
      final touching = {...junction.uppers, ...junction.lowers};
      final c = hit.branch;
      final lo = touching.map((b) => base[b]).reduce(math.min);
      final hi = touching.map((b) => base[b]).reduce(math.max);
      // 닿지 않는 갈래를 노드 바깥 왼쪽·오른쪽 끝으로
      tryMove(() => shiftBranch(c, lo - 1));
      tryMove(() => shiftBranch(c, hi + 1));
      // 노드를 닿는 갈래 쪽으로 모음: c 오른쪽(왼쪽)에 있는 닿는 갈래를 c 반대편으로 차례 그대로 옮김
      final right = [for (final t in touching) if (base[t] > base[c]) t];
      final left = [for (final t in touching) if (base[t] < base[c]) t];
      if (right.isNotEmpty) {
        final top = right.map((t) => base[t]).reduce(math.max);
        tryMove(() {
          for (final t in right) {
            shiftBranch(t, base[c] - 1 - (top - base[t]));
          }
        });
      }
      if (left.isNotEmpty) {
        final bottom = left.map((t) => base[t]).reduce(math.min);
        tryMove(() {
          for (final t in left) {
            shiftBranch(t, base[c] + 1 + (base[t] - bottom));
          }
        });
      }
      // 닿는 갈래 하나와 자리 바꾸기(예: 鶴見에 닿는 갈래와 東急東横線을 바꿔 노드를 한쪽으로 몲)
      for (final t in touching) {
        tryMove(() {
          final xt = base[t];
          shiftBranch(t, base[c]);
          shiftBranch(c, xt);
        });
      }
    }
    final chosen = bestX;
    if (chosen == null) break;
    x.setAll(0, chosen);
  }
  final low = x.reduce(math.min);
  for (var b = 0; b < n; b++) {
    x[b] -= low;
  }
  final lanes = x.reduce(math.max) + 1;

  // 갈래 그래프의 출발→도착 경로(조합)
  final combos = <List<int>>[];
  void walk(int here, List<int> path) {
    if (combos.length >= routeComboLimit) return;
    // 노드(그날 모두 서는 접점)에서는 들어온 갈래가 그 노드에서 시작하는 어느 갈래로도 이어진다. 그 밖은 실제 후보가 이은 갈래만
    final next = here < 0
        ? [for (var b = 0; b < n; b++) if (preds[b].contains(RouteBranch.startMark)) b]
        : {
            ...succs[here],
            for (final junction in bandRows[last[here]])
              if (junction.stops && junction.uppers.contains(here)) ...junction.lowers,
          }.toList()
      ..sort();
    for (final y in next) {
      if (y == RouteBranch.endMark) {
        combos.add(List.unmodifiable(path));
        continue;
      }
      if (path.contains(y)) continue;
      path.add(y);
      walk(y, path);
      path.removeLast();
    }
  }

  walk(RouteBranch.startMark, []);
  final branches = [
    for (var b = 0; b < n; b++)
      RouteBranch._(
        b,
        List.unmodifiable([for (final k in chains[b]) stepOf[k]!]),
        Set.unmodifiable(cands[b]),
        preds: Set.unmodifiable(preds[b]),
        succs: Set.unmodifiable(succs[b]),
        section: section[b],
        layer: layer[b],
        last: last[b],
        x: x[b],
        bundle: bundle[b],
        bundleIndex: bundleIndex[b],
      ),
  ];
  return RouteTree._(
    List.unmodifiable(branches),
    rows,
    List.unmodifiable([
      for (final band in bandRows)
        List<RouteJunction>.unmodifiable([
          for (final j in band)
            RouteJunction(
              group: j.group,
              node: j.node,
              via: j.via,
              end: j.end,
              stops: j.stops,
              uppers: Set.unmodifiable(j.uppers),
              lowers: Set.unmodifiable(j.lowers),
              lo: {...j.uppers, ...j.lowers}.map((b) => x[b]).fold(double.infinity, math.min),
              hi: {...j.uppers, ...j.lowers}.map((b) => x[b]).fold(double.negativeInfinity, math.max),
            ),
        ]),
    ]),
    lanes,
    List.unmodifiable([for (final path in paths) List<int>.unmodifiable(path)]),
    List.unmodifiable(combos),
    List.unmodifiable(intrusions()),
  );
}

final class _Junction {
  _Junction(this.group, this.node, {required this.via, required this.end});

  final String group;
  final String node;
  final bool via;
  final bool end;
  bool stops = true;
  final uppers = <int>{};
  final lowers = <int>{};
}
