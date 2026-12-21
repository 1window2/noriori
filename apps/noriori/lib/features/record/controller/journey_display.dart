import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import '../../../app/session_providers.dart';
import 'journey_controller.dart';
import 'journey_worker.dart' show ComboAnswer, computeCombo;
import 'record_list_controller.dart' show nodeNamesOnProvider;

// 한 번에 기록의 후보 표시 자료 (1.1.0 후보 표시 「목록 + 보조 경로 그림」, docs/research/v1.1.0-candidate-display.md·
// v1.1.0-candidate-list.md·v1.1.0-display-impl.md). 화면(시트·타일·경로 그림·상세)은 이 모델만 그린다.
//
// - 표시 구간: 같은 계통 묶음(직통 줄·고른 계통, core `legMarks`의 run) 또는 이어 탄 같은 법적 노선. 후보 타일의 「환승역 사슬」과
//   띠, 상세 머리 띠가 같은 구간을 쓴다.
// - 1번 대비: 표시 구간 열쇠(역 묶음|계통 또는 노선|역 묶음)의 가장 긴 공통 부분 열로 짝짓고, 짝이 2구간 이상 이어지면 접는다.
// - 갈림: 고른 후보가 다른 후보의 칸에서 벗어나는 첫 칸의 출발 역(상세의 「다른 경로 n」).

/// 팩의 노선·계통 색·기호 표. 표가 빈 팩이면 빈 것이다.
final routeMarksProvider = FutureProvider<RouteMarks>((ref) => ref.watch(packReaderProvider).routeMarks());

/// 법적 노선과 이름이 같은 운행 계통(계통 → 노선). 이름은 일본어로 견준다(공식 이름이 같은 것).
final sameNamedProvider = FutureProvider<Map<String, String>>((ref) async {
  final network = ref.watch(networkProvider);
  final reader = PackReader(ref.watch(sessionProvider).db, languages: const ['ja']);
  final (book, names) = await (reader.nameBook(), reader.serviceNames([for (final s in network.data.services) s.id])).wait;
  return sameNamedServices(network, serviceName: (id) => names[id], lineName: (id) => book.lines[id]);
});

/// 모든 운행 계통의 지금 언어 이름.
final serviceNamesProvider = FutureProvider<Map<String, String>>((ref) async {
  final network = ref.watch(networkProvider);
  return ref.watch(packReaderProvider).serviceNames([for (final s in network.data.services) s.id]);
});

/// 사슬 경계 하나의 꼴.
enum StopMark {
  /// 내려서 환승(처음 값 켜짐, 직통 근거 없음).
  alight,

  /// 내려서 환승이 처음 값이지만 직통 근거(S·C·R)가 있다.
  through,

  /// 다른 역으로 걸어서 갈아탐.
  walk,

  /// 경유역(V)에서 내리지 않음(처음 값 꺼짐). 이름만 흐리게 둔다.
  via,

  /// 앉은 채 이어감(통과 고정·이관 이음매·직통 처음 값). 사슬에서는 이름 없이 노선만 잇는다.
  stay,
}

/// 표시 구간 사이 경계.
final class ChainStop {
  const ChainStop({required this.node, required this.name, required this.mark, this.walkName, this.via = false});

  final String node;
  final String name;

  /// 걸어 간 쪽 이름(이름이 같으면 null).
  final String? walkName;
  final StopMark mark;

  /// 경유역이다(내렸어도 마름모를 단다).
  final bool via;
}

/// 표시 구간: 경로 구간 [first]..[last](끝 포함)를 이름 하나로 보인다.
final class DisplaySegment {
  const DisplaySegment({
    required this.first,
    required this.last,
    required this.name,
    required this.mark,
    required this.meters,
    required this.key,
  });

  final int first;
  final int last;

  /// 계통 이름 또는 법적 노선 이름(같은 노선을 다른 후보와 계통으로 갈라야 하면 「노선(계통)」).
  final String name;

  /// 첫 구간의 표시(색·기호·계통).
  final LegMark mark;
  final int meters;

  /// 1번 대비 열쇠 「역 묶음|계통 또는 노선|역 묶음」.
  final String key;
}

/// 표시 구간으로 묶는다. 계통이 정해진 구간은 같은 run끼리, 법적 노선 구간은 같은 노선을 이어 탄 것끼리 묶는다.
List<DisplaySegment> displaySegments(
  Network network,
  Journey journey,
  List<LegMark> marks,
  List<({String line, String from, String to})> labels, {
  Map<String, String> serviceNames = const {},
  List<String?> legalNames = const [],
}) {
  final legs = journey.legs;
  String group(String node) => network.data.nodeGroups[node] ?? node;
  bool joined(int b) {
    final a = marks[b];
    final c = marks[b + 1];
    if (a.serviceId != null || c.serviceId != null) return a.serviceId != null && a.serviceId == c.serviceId && a.run == c.run;
    return legs[b].lineId == legs[b + 1].lineId && legs[b].to == legs[b + 1].from;
  }

  final out = <DisplaySegment>[];
  var i = 0;
  while (i < legs.length) {
    var k = i;
    while (k + 1 < legs.length && k + 1 < marks.length && joined(k)) {
      k++;
    }
    final mark = marks[i];
    final service = mark.serviceId;
    final legal = i < legalNames.length ? legalNames[i] : null;
    out.add(DisplaySegment(
      first: i,
      last: k,
      name: service != null ? (serviceNames[service] ?? service) : (legal ?? (i < labels.length ? labels[i].line : legs[i].lineId)),
      mark: mark,
      meters: [for (var j = i; j <= k; j++) legs[j].meters].fold(0, (sum, m) => sum + m),
      key: '${group(legs[i].from)}|${service ?? legs[i].lineId}|${group(legs[k].to)}',
    ));
    i = k + 1;
  }
  return out;
}

/// 경계의 사슬 꼴. 판정은 경로 구간 경계의 처음 값을 그대로 쓴다(목록과 상세 처음 스위치 값이 같게).
StopMark stopMarkOf(BoundaryCall? call, {required bool walk}) {
  if (walk || call?.kind == BoundaryKind.walk) return StopMark.walk;
  if (call == null) return StopMark.alight;
  if (call.kind == BoundaryKind.via) return call.defaultAlighted ? StopMark.alight : StopMark.via;
  if (!call.defaultAlighted) return StopMark.stay;
  return call.through ? StopMark.through : StopMark.alight;
}

/// 표시 구간 사이 경계.
List<ChainStop> chainStops(
  Journey journey,
  List<DisplaySegment> segments,
  List<BoundaryCall> calls,
  List<({String line, String from, String to})> labels,
) {
  final legs = journey.legs;
  return [
    for (var k = 0; k + 1 < segments.length; k++)
      () {
        final b = segments[k].last;
        final call = b < calls.length ? calls[b] : null;
        final walk = legs[b].to != legs[b + 1].from;
        final name = b < labels.length ? labels[b].to : legs[b].to;
        final walkName = walk && b + 1 < labels.length ? labels[b + 1].from : null;
        return ChainStop(
          node: legs[b].to,
          name: name,
          walkName: walkName == null || walkName == name ? null : walkName,
          mark: stopMarkOf(call, walk: walk),
          via: journey.viaAt(b) != null || call?.kind == BoundaryKind.via,
        );
      }(),
  ];
}

/// 두 열의 가장 긴 공통 부분 열에서 짝지은 (a 번호, b 번호).
List<(int, int)> _lcs(List<String> a, List<String> b) {
  final n = a.length;
  final m = b.length;
  final t = List.generate(n + 1, (_) => List<int>.filled(m + 1, 0));
  for (var i = n - 1; i >= 0; i--) {
    for (var j = m - 1; j >= 0; j--) {
      t[i][j] = a[i] == b[j] ? t[i + 1][j + 1] + 1 : (t[i + 1][j] >= t[i][j + 1] ? t[i + 1][j] : t[i][j + 1]);
    }
  }
  final out = <(int, int)>[];
  var i = 0;
  var j = 0;
  while (i < n && j < m) {
    if (a[i] == b[j]) {
      out.add((i, j));
      i++;
      j++;
    } else if (t[i + 1][j] >= t[i][j + 1]) {
      i++;
    } else {
      j++;
    }
  }
  return out;
}

/// 1번 대비: 다른 표시 구간과, 접을 묶음(시작 구간 → 끝(배타)). 묶음은 2구간 이상이고 경유역에서 끊는다 (v1.1.0-candidate-list.md §3.4).
({Set<int> diff, Map<int, int> same}) compareToFirst(List<String> base, List<String> keys, List<ChainStop> stops) {
  final pairs = _lcs(base, keys);
  final matched = {for (final (_, j) in pairs) j};
  final diff = {for (var j = 0; j < keys.length; j++) if (!matched.contains(j)) j};
  final same = <int, int>{};
  var k = 0;
  while (k < pairs.length) {
    var e = k;
    while (e + 1 < pairs.length &&
        pairs[e + 1].$1 == pairs[e].$1 + 1 &&
        pairs[e + 1].$2 == pairs[e].$2 + 1 &&
        !(pairs[e].$2 < stops.length && stops[pairs[e].$2].via)) {
      e++;
    }
    if (e - k + 1 >= 2) same[pairs[k].$2] = pairs[e].$2 + 1;
    k = e + 1;
  }
  return (diff: diff, same: same);
}

/// 칸 걸음 열쇠(역 묶음 → 역 묶음 @ 노선)와 출발 노드, 그 걸음이 든 경로 구간.
typedef RouteStepKey = ({String key, String from, int leg});

List<RouteStepKey> routeStepKeys(Network network, Journey journey) {
  String group(String node) => network.data.nodeGroups[node] ?? node;
  final out = <RouteStepKey>[];
  for (final (i, leg) in journey.legs.indexed) {
    var at = leg.from;
    for (final id in i < journey.edges.length ? journey.edges[i] : const <String>[]) {
      final edge = network.edges[id];
      if (edge == null) continue;
      final next = edge.from == at ? edge.to : edge.from;
      out.add((key: '${group(at)}>${group(next)}@${leg.lineId}', from: at, leg: i));
      at = next;
    }
  }
  return out;
}

/// 상세의 갈림 자리: 역 줄 번호(0 = 출발, i = 경계 i − 1 뒤) 또는 구간 번호와, 그 자리에서 갈리는 다른 후보 번호들.
final class ForkMarks {
  const ForkMarks(this.atRow, this.atLeg);

  static const none = ForkMarks({}, {});

  final Map<int, Set<int>> atRow;
  final Map<int, Set<int>> atLeg;
}

/// 후보 하나의 표시 자료.
final class ChoiceView {
  ChoiceView({
    required this.index,
    required this.journey,
    required this.calls,
    required this.labels,
    required this.marks,
    required this.segments,
    required this.stops,
    required this.combined,
    required this.estimated,
    required this.steps,
  });

  final int index;
  final Journey journey;
  final List<BoundaryCall> calls;
  final List<({String line, String from, String to})> labels;

  /// 처음 값(고른 계통 없음, 경계 처음 값)의 구간 표시.
  final List<LegMark> marks;
  final List<DisplaySegment> segments;
  final List<ChainStop> stops;

  /// 경로 그림에서 갈래를 이어 더한 「조합 경로」다.
  final bool combined;

  /// km가 추정인 구간이 있다.
  final bool estimated;

  /// 칸 걸음(갈림 표시가 쓴다).
  final List<RouteStepKey> steps;

  /// 1번과 다른 표시 구간(1번은 빈 집합).
  Set<int> diff = const {};

  /// 1번과 같아 접을 수 있는 표시 구간 묶음.
  Map<int, int> same = const {};

  int get meters => journey.meters;

  /// 처음 값이 「내림」인 표시 구간 경계 수와 그 가운데 직통 근거가 있는 수.
  int get alights => stops.where((s) => s.mark == StopMark.alight || s.mark == StopMark.through || s.mark == StopMark.walk).length;
  int get throughs => stops.where((s) => s.mark == StopMark.through).length;
}

/// 질의의 후보 표시 전부. 조합 경로는 목록 끝이다.
final class JourneyDisplay {
  JourneyDisplay({
    required this.query,
    required this.choices,
    required this.first,
    required this.tree,
    required this.names,
    required this.lines,
    required this.serviceNames,
    required this.routeMarks,
    required this.sameNamed,
    required this.network,
  });

  final JourneyQuery query;
  final List<ChoiceView> choices;

  /// 질의의 첫 후보(조합 검증의 날·상한 기준). 길이 없으면 null.
  final Journey? first;
  final RouteTree tree;

  /// 노드의 그날 이름(그림 노드·갈래 안 갈아탐·사슬 경계).
  final Map<String, String> names;

  /// 법적 노선의 그날 이름.
  final Map<String, String> lines;
  final Map<String, String> serviceNames;
  final RouteMarks routeMarks;
  final Map<String, String> sameNamed;
  final Network network;

  String nameOf(String node) => names[node] ?? node;

  /// 경로 [journey]가 몇 번 후보인가(없으면 −1).
  int indexOf(Journey journey) => choices.indexWhere((c) => c.journey.pathKey == journey.pathKey);

  /// 고른 후보 [current]가 다른 후보의 길에서 벗어나는 첫 칸마다 그 자리와 후보를 적는다 (v1.1.0-candidate-list.md §3.6).
  ForkMarks forksOf(int current) {
    final me = choices[current];
    final legs = me.journey.legs;
    final rows = <int, Set<int>>{};
    final atLeg = <int, Set<int>>{};
    for (final other in choices) {
      if (other.index == current) continue;
      final theirs = {for (final step in other.steps) step.key};
      for (var i = 0; i < me.steps.length; i++) {
        final mine = theirs.contains(me.steps[i].key);
        final before = i == 0 || theirs.contains(me.steps[i - 1].key);
        if (mine || !before) continue;
        final node = me.steps[i].from;
        var row = -1;
        if (node == legs.first.from) row = 0;
        for (var b = 0; b + 1 < legs.length && row < 0; b++) {
          if (legs[b].to == node || legs[b + 1].from == node) row = b + 1;
        }
        if (row >= 0) {
          (rows[row] ??= {}).add(other.index);
        } else {
          (atLeg[me.steps[i].leg] ??= {}).add(other.index);
        }
      }
    }
    return ForkMarks(rows, atLeg);
  }

  /// 갈래 [branch]의 계통 묶음 표시. [lit]이면 [current] 후보의 표시(목록 이름과 같게), 아니면 그 갈래를 지나는 후보가 모두 같은
  /// 계통이면 그 계통, 아니면 법적 노선이다. 이어진 같은 계통 묶음은 하나로 합친다.
  List<FigureRun> runsOf(int branch, {int? current}) {
    final b = tree.branches[branch];
    final lit = current != null && b.candidates.contains(current);
    final owners = lit ? [current] : (b.candidates.toList()..sort());
    final out = <FigureRun>[];
    for (final run in b.runs) {
      ({LegMark mark, String line})? markIn(int c) {
        final choice = choices[c];
        final leg = _legOf(choice, run);
        if (leg == null) return null;
        return (mark: choice.marks[leg], line: leg < choice.labels.length ? choice.labels[leg].line : (lines[run.lineId] ?? run.lineId));
      }

      final seen = [for (final c in owners) ?markIn(c)];
      final head = seen.isEmpty ? null : seen.first;
      final service = head?.mark.serviceId;
      final agreed = service != null && seen.every((m) => m.mark.serviceId == service);
      final FigureRun piece;
      if (agreed) {
        piece = FigureRun(
          key: 's:$service',
          name: serviceNames[service] ?? service,
          color: head!.mark.color,
          code: head.mark.code,
          shape: head.mark.shape,
          from: run.from,
          to: run.to,
          meters: run.meters,
        );
      } else {
        final legal = head?.mark.serviceId == null ? head?.mark : null;
        final lineRow = routeMarks.line(run.lineId, day: query.span?.hi);
        piece = FigureRun(
          key: 'l:${run.lineId}:${run.routeId}',
          name: head?.line ?? (lines[run.lineId] ?? run.lineId),
          color: legal?.color ?? lineRow?.color,
          code: legal?.code,
          shape: legal?.shape,
          from: run.from,
          to: run.to,
          meters: run.meters,
        );
      }
      if (out.isNotEmpty && out.last.key == piece.key && piece.key.startsWith('s:')) {
        final prev = out.removeLast();
        out.add(prev.joined(piece));
      } else {
        out.add(piece);
      }
    }
    return out;
  }

  int? _legOf(ChoiceView choice, RouteRun run) {
    final journey = choice.journey;
    for (var i = 0; i < journey.legs.length; i++) {
      if (journey.legs[i].routeId != run.routeId) continue;
      final edges = i < journey.edges.length ? journey.edges[i] : const <String>[];
      if (edges.isEmpty) continue;
      // 그 묶음의 첫 걸음 노드가 이 구간 안에 있으면 이 구간이다
      if (journey.legs[i].from == run.from || edges.any((id) => network.edges[id]?.from == run.from || network.edges[id]?.to == run.from)) {
        return i;
      }
    }
    return null;
  }
}

/// 경로 그림 갈래의 계통 묶음 하나.
final class FigureRun {
  const FigureRun({
    required this.key,
    required this.name,
    required this.from,
    required this.to,
    required this.meters,
    this.color,
    this.code,
    this.shape,
  });

  final String key;
  final String name;
  final String from;
  final String to;
  final int meters;
  final int? color;
  final String? code;
  final String? shape;

  FigureRun joined(FigureRun next) =>
      FigureRun(key: key, name: name, from: from, to: next.to, meters: meters + next.meters, color: color, code: code, shape: shape);
}

/// 경로 그림에서 이어 더한 조합 경로(경계 판정 포함).
typedef ComboRoute = ({Journey journey, List<BoundaryCall> calls});

/// 질의마다 더한 조합 경로. 질의가 바뀌면 새로 시작한다.
final journeyCombosProvider = NotifierProvider.autoDispose.family<JourneyCombos, List<ComboRoute>, JourneyQuery>(JourneyCombos.new);

final class JourneyCombos extends Notifier<List<ComboRoute>> {
  JourneyCombos(this.query);

  final JourneyQuery query;

  @override
  List<ComboRoute> build() => const [];

  /// 조합 경로를 끝에 더한다. 이미 있는 칸 열이면 더하지 않는다.
  void add(ComboRoute route) {
    if (state.any((r) => r.journey.pathKey == route.journey.pathKey)) return;
    state = [...state, route];
  }
}

/// 질의의 후보 표시. 후보를 다 찾을 때까지 기다린다. 낡은 질의면 null이다.
final journeyDisplayProvider = FutureProvider.autoDispose.family<JourneyDisplay?, JourneyQuery>((ref, query) async {
  final answer = await ref.watch(journeyChoicesProvider(query).future);
  if (answer == null) return null;
  final combos = ref.watch(journeyCombosProvider(query));
  final network = ref.watch(networkProvider);
  final book = ref.watch(nameBookOnProvider(query.span?.hi));
  final nodeNames = ref.watch(nodeNamesOnProvider);
  final (marks, sameNamed, serviceNames) =
      await (ref.watch(routeMarksProvider.future), ref.watch(sameNamedProvider.future), ref.watch(serviceNamesProvider.future)).wait;
  final listed = answer.choices.all;
  final journeys = [for (final c in listed) c.journey, for (final c in combos) c.journey];
  final calls = [...answer.calls, for (final c in combos) c.calls];
  final labels = [for (final journey in journeys) await ref.watch(legLabelsProvider(journey).future)];
  // 같은 노선 열·같은 역 묶음인 후보는 계통 이름으로 가른다(기존 요약 규칙 H4)
  final summaries = summarizeChoices(network, journeys, calls, viaLabels: answer.choices.viaLabels);
  final choices = <ChoiceView>[];
  for (final (c, journey) in journeys.indexed) {
    final legMarksOf = legMarks(network, journey, calls[c], marks: marks, sameNamed: sameNamed);
    final legal = List<String?>.filled(journey.legs.length, null);
    var at = 0;
    for (final leg in summaries[c].legs) {
      while (at < journey.legs.length && journey.legs[at].from != leg.from) {
        at++;
      }
      if (at >= journey.legs.length) break;
      if (leg.showRoute) {
        final base = at < labels[c].length ? labels[c][at].line : (book.lines[leg.shownLineId] ?? leg.lineId);
        legal[at] = '$base(${leg.routeIds.map((r) => book.routes[r] ?? r).join(' · ')})';
      }
      at++;
    }
    final segments = displaySegments(network, journey, legMarksOf, labels[c], serviceNames: serviceNames, legalNames: legal);
    choices.add(ChoiceView(
      index: c,
      journey: journey,
      calls: calls[c],
      labels: labels[c],
      marks: legMarksOf,
      segments: segments,
      stops: chainStops(journey, segments, calls[c], labels[c]),
      combined: c >= listed.length,
      estimated: summaries[c].estimated,
      steps: routeStepKeys(network, journey),
    ));
  }
  if (choices.isNotEmpty) {
    final base = [for (final s in choices.first.segments) s.key];
    for (final choice in choices.skip(1)) {
      final cmp = compareToFirst(base, [for (final s in choice.segments) s.key], choice.stops);
      choice
        ..diff = cmp.diff
        ..same = cmp.same;
    }
  }
  final day = journeys.isEmpty ? null : journeys.first.day;
  final tree = journeys.length < 2
      ? RouteTree.empty
      : buildRouteTree(network, journeys, from: query.from, to: query.to, via: query.via, day: day);
  final wanted = <String>{
    for (final band in tree.bands)
      for (final junction in band) junction.node,
    for (final branch in tree.branches)
      for (final run in branch.runs) ...[run.from, run.to],
  };
  final names = wanted.isEmpty ? const <String, String>{} : await nodeNames(wanted, date: query.span?.hi);
  final first = answer.choices.first;
  return JourneyDisplay(
    query: query,
    choices: choices,
    first: first is Journey ? first : null,
    tree: tree,
    names: names,
    lines: book.lines,
    serviceNames: serviceNames,
    routeMarks: marks,
    sameNamed: sameNamed,
    network: network,
  );
});

/// 후보 밖 조합을 검증한다(작업 isolate, 못 띄웠으면 UI isolate). 낡은 질의·실패면 null이다 (구현 설계 §1).
final comboVerifierProvider = Provider<Future<ComboAnswer?> Function(JourneyQuery query, List<ComboStep> steps, Journey first)>(
  (ref) => (query, steps, first) async {
    try {
      final worker = ref.read(journeyWorkerProvider).value;
      if (worker != null) return await worker.verify(query, steps, first: first);
      return await computeCombo(ref.read(networkProvider), ref.read(journeyLinksProvider), query, steps, first: first);
    } on Object {
      return null;
    }
  },
);
