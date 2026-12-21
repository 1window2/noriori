part of 'journey_finder.dart';

// 한 번에 기록의 경로 후보 (v1.0.5 경로 후보 설계 §1). 첫 후보([planJourney]) 위에, 같은 그날 망·같은 규칙으로
// 비용 종류(alt·trunk)와 뺀 칸만 바꿔 찾은 다른 길을 고른다. 문턱·상수는 이 파일 맨 위 한 곳에만 둔다.

/// 후보 수 상한(첫 후보·형제 포함).
const choiceLimit = 5;

/// 경유역 수 상한.
const maxVia = 3;

/// 다른 후보를 찾을 때 찾기 수 상한(뿌리 두 번 포함). 경유가 많을수록 찾기 한 번이 무거워 줄인다.
int choiceBudget(int viaCount) => switch (viaCount) {
      0 => 16,
      1 => 12,
      _ => 8,
    };

/// 근소한 변형: 이미 고른 후보와 겹치지 않는 자기 거리가 이 비율보다 작으면 버린다.
const nearMinShare = 0.10;

/// 근소한 변형: 겹치지 않는 자기 거리가 이 거리보다 짧고 [nearOwnShare]보다 작으면 버린다.
const nearOwnMeters = 3000;
const nearOwnShare = 0.25;

/// 거리 상한: 첫 후보 `C_alt`에 min(max([capMeters], `C_alt` × [capShare]), [capMax])를 더한 값.
const capMeters = 6000;
const capShare = 0.5;
const capMax = 100000;

/// 新幹線 줄기 자리: 新幹線 거리가 전체의 이 비율 이상이어야 한다.
const trunkShare = 0.5;

/// V 경계(경유역이 한 계통 구간 가운데) 「내림」의 처음 값. 사용자 결정 2026-12-21.
const viaSplitDefault = false;

/// 후보가 목록에 든 까닭.
enum ChoiceSlot {
  /// 첫 후보(기본 길).
  first,

  /// 운행계통 이음을 환승으로 세지 않는 기준의 가장 짧은 길.
  alt,

  /// 新幹線 밖에서 탄 거리가 가장 적은 길(新幹線 줄기).
  trunk,

  /// 환승이 첫 후보보다 적은 길 가운데 가장 나은 것.
  minT,

  /// 같은 역 사이를 新幹線과 재래선이 나란히 잇는 다른 판.
  sibling,

  /// 그 밖의 서로 다른 길.
  plain,
}

/// 후보 하나.
final class JourneyChoice {
  const JourneyChoice(this.journey, this.slot);

  final Journey journey;
  final ChoiceSlot slot;
}

/// 질의 하나의 후보들.
final class JourneyChoices {
  const JourneyChoices({required this.first, this.others = const [], this.viaLabels = const {}});

  /// 첫 후보 또는 길이 없는 까닭.
  final JourneyResult first;

  /// 다른 후보. 목록 차례다.
  final List<JourneyChoice> others;

  /// 화면에서 같아 보이는 후보를 가를 「갈림 역」 노드. 열쇠는 [Journey.pathKey]다.
  final Map<String, String> viaLabels;

  /// 첫 후보를 앞에 둔 모든 후보. 길이 없으면 비어 있다.
  List<JourneyChoice> get all => [
        if (first case final Journey journey) JourneyChoice(journey, ChoiceSlot.first),
        ...others,
      ];
}

/// 단계형 후보 찾기. [step]마다 찾기 하나를 돈다. 작업 isolate가 step 사이에 세대 번호로 취소를 본다 (설계 §1.8·§3.5).
final class JourneyChoiceRun {
  JourneyChoiceRun(
    this.network,
    this.from,
    this.to, {
    this.date,
    required this.today,
    List<String> via = const [],
    List<bool> viaChange = const [],
  })  : _ask = _Ask.of(network, via, viaChange),
        _viaCount = via.length,
        first = planJourney(network, from, to, date: date, today: today, via: via, viaChange: viaChange) {
    _steps = _run().iterator;
  }

  final Network network;
  final String from;
  final String to;
  final DateSpan? date;
  final String today;
  final _Ask _ask;
  final int _viaCount;

  /// 첫 후보. [planJourney]와 같다.
  final JourneyResult first;

  late final Iterator<void> _steps;
  JourneyChoices? _result;

  /// 다른 후보를 찾는 데 쓴 찾기 수.
  int searches = 0;

  /// 찾기 하나를 돈다. 더 할 것이 없으면(끝났으면) false다.
  bool step() {
    if (_result != null) return false;
    _steps.moveNext();
    return _result == null;
  }

  /// 끝까지 돈 뒤의 후보.
  JourneyChoices get result {
    final result = _result;
    if (result == null) throw StateError('후보 찾기가 끝나지 않았다');
    return result;
  }

  Iterable<void> _run() sync* {
    final first = this.first;
    // 길이 없거나 모든 날의 망(②)으로 넓혀 찾았으면 다른 후보는 없다
    if (first is! Journey || first.day == null) {
      _result = JourneyChoices(first: first);
      return;
    }
    final day = first.day;
    // 날짜가 있으면 다른 후보는 운휴를 뺀 망만 본다. 날짜 모름(①·①½)은 첫 후보처럼 운휴도 지난다 (H5)
    final allow = !first.dated;
    final pick = _Pick(network, first);
    Journey? find(_Ask ask) {
      searches++;
      return _search(network, from, to, day, date, dated: first.dated, allowSuspended: allow, ask: ask)?.journey;
    }

    final budget = choiceBudget(_viaCount);
    final alt = find(_ask.copy(kind: _CostKind.alt));
    yield null;
    final trunk = find(_ask.copy(kind: _CostKind.trunk, cap: pick.cap));
    yield null;
    final found = <Journey>[];
    final queue = <(Journey, Set<String>)>[];
    final queued = <String>{};
    for (final root in [alt, trunk]) {
      if (root == null || !pick.sane(root) || !queued.add(root.pathKey)) continue;
      found.add(root);
      queue.add((root, const {}));
    }
    final tried = <String>{};
    while (queue.isNotEmpty && searches < budget) {
      queue.sort((x, y) => _byCost(x.$1, y.$1));
      final (journey, banned) = queue.removeAt(0);
      for (final leg in _runsOf(network, journey)) {
        if (searches >= budget) break;
        final more = {...banned, ...leg.edges};
        if (!tried.add((more.toList()..sort()).join(','))) continue;
        final next = find(_ask.copy(kind: _CostKind.alt, banned: more));
        yield null;
        if (next == null || !pick.sane(next)) continue;
        queue.add((next, more));
        found.add(next);
      }
    }
    _result = pick.choose(alt, trunk, found);
  }
}

/// 후보를 끝까지 찾는다. 시험·스윕용이다.
JourneyChoices planJourneyChoices(
  Network network,
  String from,
  String to, {
  DateSpan? date,
  required String today,
  List<String> via = const [],
  List<bool> viaChange = const [],
}) {
  final run = JourneyChoiceRun(network, from, to, date: date, today: today, via: via, viaChange: viaChange);
  while (run.step()) {}
  return run.result;
}

/// (C_alt, 칸 열) 차례.
int _byCost(Journey a, Journey b) => a.cost != b.cost ? a.cost - b.cost : a.pathKey.compareTo(b.pathKey);

/// 칸을 뺄 구간: 계통이 바뀔 때마다 끊고(경유 쪼갬은 잇는다) 거리 내림차순, 같으면 계통 ID 차례.
List<({String route, Set<String> edges, int meters})> _runsOf(Network network, Journey journey) {
  final runs = <({String route, Set<String> edges, int meters})>[];
  for (final (i, leg) in journey.legs.indexed) {
    final edges = journey.edges[i];
    final meters = edges.fold(0, (sum, edge) => sum + network.edges[edge]!.meters);
    if (runs.isNotEmpty && runs.last.route == leg.routeId && journey.viaAt(i - 1) != null) {
      final last = runs.removeLast();
      runs.add((route: last.route, edges: {...last.edges, ...edges}, meters: last.meters + meters));
      continue;
    }
    runs.add((route: leg.routeId, edges: edges.toSet(), meters: meters));
  }
  runs.sort((x, y) => x.meters != y.meters ? y.meters - x.meters : x.route.compareTo(y.route));
  return runs;
}

/// 첫 후보를 기준으로 한 거르기·고르기.
final class _Pick {
  _Pick(this.network, this.first)
      : t0 = structuralTransfers(network, first),
        cap = first.cost + _capOf(first.cost);

  final Network network;
  final Journey first;

  /// 첫 후보의 구조 환승 수.
  final int t0;

  /// 거리 상한(`C_alt`).
  final int cap;

  final _transfers = <String, int>{};

  static int _capOf(int c0) {
    final half = (c0 * capShare).floor();
    final wide = half > capMeters ? half : capMeters;
    return wide < capMax ? wide : capMax;
  }

  int transfersOf(Journey journey) => _transfers.putIfAbsent(journey.pathKey, () => structuralTransfers(network, journey));

  /// 자동 후보로 둘 만한가: 역 묶음을 두 번 지나지 않고, 거리 상한 안이고, 환승이 max(첫 후보 + 1, 3) 이하다.
  bool sane(Journey journey) {
    if (_revisits(network, journey)) return false;
    if (journey.cost > cap) return false;
    final most = t0 + 1 > 3 ? t0 + 1 : 3;
    return transfersOf(journey) <= most;
  }

  int _shinkansenMeters(Journey journey) {
    final shinkansen = network.data.shinkansenLines;
    var sum = 0;
    for (final (i, leg) in journey.legs.indexed) {
      if (!shinkansen.contains(leg.lineId)) continue;
      for (final edge in journey.edges[i]) {
        sum += network.edges[edge]!.meters;
      }
    }
    return sum;
  }

  int _edgeMeters(Journey journey) => [
        for (final edges in journey.edges)
          for (final edge in edges) network.edges[edge]!.meters,
      ].fold(0, (sum, meters) => sum + meters);

  /// 이미 고른 후보 어느 것과도 근소한 변형이 아니다.
  bool _diverse(Journey journey, List<JourneyChoice> kept) {
    final total = _edgeMeters(journey);
    final mine = [for (final edges in journey.edges) ...edges];
    for (final other in kept) {
      final theirs = {for (final edges in other.journey.edges) ...edges};
      final own = mine.where((edge) => !theirs.contains(edge)).fold(0, (sum, edge) => sum + network.edges[edge]!.meters);
      if (own < total * nearMinShare) return false;
      if (own < nearOwnMeters && own < total * nearOwnShare) return false;
    }
    return true;
  }

  JourneyChoices choose(Journey? alt, Journey? trunk, List<Journey> found) {
    final kept = <JourneyChoice>[JourneyChoice(first, ChoiceSlot.first)];
    bool has(Journey journey) => kept.any((choice) => choice.journey.pathKey == journey.pathKey);
    // 자리 보장(근소한 변형 거르기 없음): alt, 新幹線 줄기, 환승이 더 적은 길
    if (alt != null && !has(alt)) kept.add(JourneyChoice(alt, ChoiceSlot.alt));
    if (trunk != null &&
        !has(trunk) &&
        _shinkansenMeters(trunk) >= _edgeMeters(trunk) * trunkShare &&
        transfersOf(trunk) <= t0 + 1 &&
        sane(trunk)) {
      kept.add(JourneyChoice(trunk, ChoiceSlot.trunk));
    }
    final sorted = [...found]..sort(_byCost);
    final fewer = [...sorted]..sort((x, y) {
        final by = transfersOf(x) - transfersOf(y);
        return by != 0 ? by : _byCost(x, y);
      });
    if (fewer.isNotEmpty && transfersOf(fewer.first) < t0 && !has(fewer.first) && kept.length < choiceLimit) {
      kept.add(JourneyChoice(fewer.first, ChoiceSlot.minT));
    }
    final withSibling = <String>{};
    for (final journey in sorted) {
      if (kept.length >= choiceLimit) break;
      if (has(journey)) continue;
      final base = kept.indexWhere((choice) => _siblings(network, choice.journey, journey));
      if (base >= 0) {
        // 형제는 기준 후보당 하나: 新幹線 거리가 가장 큰 것을 기준 바로 뒤에
        final key = kept[base].journey.pathKey;
        if (withSibling.contains(key)) continue;
        final all = [
          for (final other in sorted)
            if (!has(other) && _siblings(network, kept[base].journey, other)) other,
        ]..sort((x, y) => _shinkansenMeters(y) - _shinkansenMeters(x));
        if (all.first.pathKey != journey.pathKey) continue;
        withSibling.add(key);
        kept.insert(base + 1, JourneyChoice(journey, ChoiceSlot.sibling));
        continue;
      }
      if (_diverse(journey, kept)) kept.add(JourneyChoice(journey, ChoiceSlot.plain));
    }
    final labels = _split(kept);
    return JourneyChoices(first: first, others: kept.skip(1).toList(), viaLabels: labels);
  }

  /// 화면에서 같은 후보(합친 노선 열·경계 역 묶음·구간 계통이 같음)를 「갈림 역」으로 가른다. 갈림 역까지 같으면 싼 쪽만 남긴다
  /// (설계 §1.1·H4). [kept]에서 뺄 것은 빼고 갈림 역 노드를 돌려준다.
  Map<String, String> _split(List<JourneyChoice> kept) {
    final labels = <String, String>{};
    String keyOf(Journey journey) => [
          for (final leg in _merged(network, journey))
            '${_group(network, leg.from)}|${leg.lineId}|${leg.routes.join('+')}|${_group(network, leg.to)}',
        ].join('>');
    final groups = <String, List<JourneyChoice>>{};
    for (final choice in kept) {
      (groups[keyOf(choice.journey)] ??= []).add(choice);
    }
    for (final same in groups.values) {
      if (same.length < 2) continue;
      final dropped = <JourneyChoice>{};
      for (var i = 0; i < same.length; i++) {
        for (var k = i + 1; k < same.length; k++) {
          final a = same[i];
          final b = same[k];
          if (dropped.contains(a) || dropped.contains(b)) continue;
          final la = _forkNode(network, a.journey, b.journey);
          final lb = _forkNode(network, b.journey, a.journey);
          // 한쪽에만 갈림 역이 있으면 그것으로 갈린다. 둘 다 없거나 같은 역이면 화면에서 가를 수 없다
          if ((la == null && lb == null) || (la != null && lb != null && _group(network, la) == _group(network, lb))) {
            // 첫 후보는 늘 남긴다. 그 밖은 싼 쪽
            final drop = a.slot == ChoiceSlot.first || _byCost(a.journey, b.journey) <= 0 ? b : a;
            dropped.add(drop);
            continue;
          }
          if (la != null) labels.putIfAbsent(a.journey.pathKey, () => la);
          if (lb != null) labels.putIfAbsent(b.journey.pathKey, () => lb);
        }
      }
      kept.removeWhere(dropped.contains);
    }
    return labels;
  }
}

String _group(Network network, String node) => network.data.nodeGroups[node] ?? node;

/// 같은 노선을 이어 탄(같은 노드에서 맞닿은) 구간을 합친 노선 열.
List<({String lineId, String from, String to, List<String> routes, List<int> legs})> _merged(Network network, Journey journey) {
  final out = <({String lineId, String from, String to, List<String> routes, List<int> legs})>[];
  for (final (i, leg) in journey.legs.indexed) {
    if (out.isNotEmpty && out.last.lineId == leg.lineId && out.last.to == leg.from) {
      final last = out.removeLast();
      out.add((
        lineId: last.lineId,
        from: last.from,
        to: leg.to,
        routes: [...last.routes, if (last.routes.last != leg.routeId) leg.routeId],
        legs: [...last.legs, i],
      ));
      continue;
    }
    out.add((lineId: leg.lineId, from: leg.from, to: leg.to, routes: [leg.routeId], legs: [i]));
  }
  return out;
}

/// 형제: 합친 구간 끝 역 묶음 열이 같고, 노선이 다른 구간은 모두 「한쪽 新幹線, 다른 쪽 재래선」이다.
bool _siblings(Network network, Journey a, Journey b) {
  final x = _merged(network, a);
  final y = _merged(network, b);
  if (x.length != y.length) return false;
  final shinkansen = network.data.shinkansenLines;
  var differ = 0;
  for (var i = 0; i < x.length; i++) {
    if (_group(network, x[i].from) != _group(network, y[i].from) || _group(network, x[i].to) != _group(network, y[i].to)) {
      return false;
    }
    if (x[i].lineId == y[i].lineId) continue;
    if (shinkansen.contains(x[i].lineId) == shinkansen.contains(y[i].lineId)) return false;
    differ++;
  }
  return differ > 0;
}

/// 길이 지나는 노드 차례(구간마다 칸을 따라 걷는다).
List<List<String>> _legNodes(Network network, Journey journey) => [
      for (final (i, leg) in journey.legs.indexed)
        () {
          final nodes = [leg.from];
          for (final edge in journey.edges[i]) {
            final row = network.edges[edge]!;
            nodes.add(row.from == nodes.last ? row.to : row.from);
          }
          return nodes;
        }(),
    ];

/// 역 묶음을 두 번 지나는가. 잇닿은 같은 묶음은 하나로 보고, 경유역 바로 앞뒤 되짚기(A→경유→A)는 세지 않는다.
bool _revisits(Network network, Journey journey) {
  final groups = <String>[];
  final vias = <int>[];
  for (final (i, nodes) in _legNodes(network, journey).indexed) {
    for (final node in nodes) {
      final group = _group(network, node);
      if (groups.isEmpty || groups.last != group) groups.add(group);
    }
    if (journey.viaAt(i) != null) vias.add(groups.length - 1);
  }
  final mirrored = <int>{};
  for (final at in vias) {
    for (var back = at - 1, ahead = at + 1; back >= 0 && ahead < groups.length && groups[back] == groups[ahead]; back--, ahead++) {
      mirrored.add(ahead);
    }
  }
  final seen = <String>{};
  for (final (i, group) in groups.indexed) {
    if (mirrored.contains(i)) continue;
    if (!seen.add(group)) return true;
  }
  return false;
}

/// [a]가 [b]와 갈리는 곳의 노드: [a]가 [b]에 없는 칸만으로 지나는 노드 가운데 차례 가운데 것. 없으면 [b]가 지나지 않는
/// 노드 가운데 가운데 것, 그것도 없으면 null이다.
String? _forkNode(Network network, Journey a, Journey b) {
  final theirs = {for (final edges in b.edges) ...edges};
  final theirNodes = {for (final nodes in _legNodes(network, b)) ...nodes.map((node) => _group(network, node))};
  final inner = <String>[];
  final outside = <String>[];
  for (final (i, nodes) in _legNodes(network, a).indexed) {
    final edges = a.edges[i];
    for (var k = 1; k + 1 < nodes.length; k++) {
      if (!theirs.contains(edges[k - 1]) && !theirs.contains(edges[k])) inner.add(nodes[k]);
    }
    for (final node in nodes) {
      if (!theirNodes.contains(_group(network, node))) outside.add(node);
    }
  }
  final pool = inner.isNotEmpty ? inner : outside;
  return pool.isEmpty ? null : pool[pool.length ~/ 2];
}

/// 구조 환승 수 T (설계 §1.5): 경계 가운데 같은 노선 계통 바꿈(같은 노드)·이관 이음매·운행계통 이음·통과 고정(P)·경유 쪼갬(V)이
/// 아닌 것의 수. 후보 생성·거르기·자리 보장에만 쓴다.
int structuralTransfers(Network network, Journey journey) {
  var count = 0;
  for (var i = 0; i + 1 < journey.legs.length; i++) {
    final a = journey.legs[i];
    final b = journey.legs[i + 1];
    if (journey.viaAt(i) != null || journey.seamAt(i) != null) continue;
    if (a.to == b.from && a.lineId == b.lineId) continue;
    if (judgeBoundaryEarly(network, a, b, day: journey.day, dated: journey.dated) != null) continue;
    count++;
  }
  return count;
}

// ── 후보 요약 ────────────────────────────────────────────────────────────

/// 후보 요약의 한 구간: 같은 노선을 이어 탄 구간을 합친 것 (설계 §3.3).
final class SummaryLeg {
  const SummaryLeg({
    required this.lineId,
    required this.shownLineId,
    required this.routeIds,
    required this.showRoute,
    required this.from,
    required this.to,
    required this.meters,
    required this.shinkansen,
  });

  /// 저장될 노선.
  final String lineId;

  /// 그날 표시 노선(구간 한정 소속이면 그 노선). 이름·색·엠블럼의 열쇠다.
  final String shownLineId;
  final List<String> routeIds;

  /// 목록 안에서 계통 이름을 보여야 다른 후보와 갈린다.
  final bool showRoute;
  final String from;
  final String to;
  final int meters;
  final bool shinkansen;
}

/// 후보 요약의 노선 사이 경계.
final class SummaryStop {
  const SummaryStop({required this.node, required this.walkTo, required this.kind, required this.via});

  final String node;

  /// 다른 노드로 걸어 갈아탔으면 그 노드.
  final String? walkTo;
  final BoundaryKind kind;

  /// 경유 쪼갬 경계다.
  final bool via;
}

/// 후보 요약. 판정·이름 읽기 없이 만들 수 있는 것만 core가 만든다. 화면의 표시 방식은 이 모델만 본다.
final class JourneySummary {
  const JourneySummary({
    required this.legs,
    required this.changes,
    required this.meters,
    required this.alights,
    required this.throughs,
    required this.estimated,
    this.viaLabel,
  });

  /// 같은 노선을 합친 구간.
  final List<SummaryLeg> legs;

  /// [legs] 사이 경계.
  final List<SummaryStop> changes;
  final int meters;

  /// 처음 값이 「내림」인 경계 수. 상세 화면의 처음 스위치 값과 같은 셈이다 (N7).
  final int alights;

  /// 그 가운데 직통 근거(S·C·R)가 있는 수.
  final int throughs;

  /// km가 추정인 구간이 있다.
  final bool estimated;

  /// 화면에서 같은 후보를 가를 「갈림 역」 노드. 없으면 null이다.
  final String? viaLabel;
}

/// 후보 하나의 요약. [calls]는 경계마다의 판정이다(길이 = 구간 수 − 1).
JourneySummary summarize(Network network, Journey journey, {required List<BoundaryCall> calls, String? viaLabel}) {
  final day = journey.dated ? journey.day : null;
  final resolver = RouteResolver(network);
  final shinkansen = network.data.shinkansenLines;
  final merged = _merged(network, journey);
  final legs = [
    for (final run in merged)
      () {
        final head = journey.legs[run.legs.first];
        final line = legLineOf(network, resolver.record(head.routeId, head.from, head.to, date: day, direction: head.direction),
            head.routeId, day);
        return SummaryLeg(
          lineId: run.lineId,
          shownLineId: line.shown,
          routeIds: run.routes,
          showRoute: false,
          from: run.from,
          to: run.to,
          meters: run.legs.fold(0, (sum, i) => sum + journey.legs[i].meters),
          shinkansen: shinkansen.contains(run.lineId),
        );
      }(),
  ];
  final changes = [
    for (var k = 0; k + 1 < merged.length; k++)
      () {
        final at = merged[k].legs.last;
        final a = journey.legs[at];
        final b = journey.legs[at + 1];
        return SummaryStop(
          node: a.to,
          walkTo: b.from == a.to ? null : b.from,
          kind: at < calls.length ? calls[at].kind : BoundaryKind.unknown,
          via: journey.viaAt(at) != null,
        );
      }(),
  ];
  var alights = 0;
  var throughs = 0;
  for (final call in calls) {
    if (!call.defaultAlighted) continue;
    alights++;
    if (call.through) throughs++;
  }
  return JourneySummary(
    legs: legs,
    changes: changes,
    meters: journey.meters,
    alights: alights,
    throughs: throughs,
    estimated: journey.legs.any((leg) => network.kmEstimatedBetween(leg.lineId, leg.from, leg.to, date: day)),
    viaLabel: viaLabel,
  );
}

/// 후보 목록의 요약. 목록 안에 합친 노선 열과 경계 역 묶음이 같은 후보가 둘 이상이면 서로 다른 구간에 계통 이름을 보인다(H4).
List<JourneySummary> summarizeChoices(Network network, List<Journey> journeys, List<List<BoundaryCall>> calls,
    {Map<String, String> viaLabels = const {}}) {
  final plain = [
    for (final (i, journey) in journeys.indexed)
      summarize(network, journey, calls: calls[i], viaLabel: viaLabels[journey.pathKey]),
  ];
  String keyOf(JourneySummary summary) => [
        for (final leg in summary.legs) '${_group(network, leg.from)}|${leg.lineId}|${_group(network, leg.to)}',
      ].join('>');
  final keys = [for (final summary in plain) keyOf(summary)];
  return [
    for (final (i, summary) in plain.indexed)
      () {
        final same = [
          for (final (k, other) in plain.indexed)
            if (k != i && keys[k] == keys[i]) other,
        ];
        if (same.isEmpty) return summary;
        return JourneySummary(
          legs: [
            for (final (n, leg) in summary.legs.indexed)
              SummaryLeg(
                lineId: leg.lineId,
                shownLineId: leg.shownLineId,
                routeIds: leg.routeIds,
                showRoute: same.any((other) => other.legs[n].routeIds.join('+') != leg.routeIds.join('+')),
                from: leg.from,
                to: leg.to,
                meters: leg.meters,
                shinkansen: leg.shinkansen,
              ),
          ],
          changes: summary.changes,
          meters: summary.meters,
          alights: summary.alights,
          throughs: summary.throughs,
          estimated: summary.estimated,
          viaLabel: summary.viaLabel,
        );
      }(),
  ];
}
