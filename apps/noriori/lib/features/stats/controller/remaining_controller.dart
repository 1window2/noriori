import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/session_providers.dart';
import '../../../app/time_slice.dart';

/// 회사별로 묶은 남은 구간, 노선별 남은 구간, 남은 거리가 짧은 순서의 노선.
typedef RemainingGroups = ({
  List<(String, List<RemainingSection>)> groups,
  Map<String, List<RemainingSection>> byLine,
  List<BrowseLine> lines,
});

/// 노선마다 구간 → 지금 그 구간을 가진 회사. 두 회사가 나눠 가진 노선의 남은 구간을 회사 경계에서 끊는다
Map<String, Map<String, String>> edgeOwners(BrowseTree tree) {
  final out = <String, Map<String, String>>{};
  for (final category in tree.categories) {
    for (final operator in category.operators) {
      for (final line in operator.lines) {
        final edges = out[line.lineId] ??= {};
        for (final edge in line.edgeIds) {
          edges.putIfAbsent(edge, () => operator.operatorId);
        }
      }
    }
  }
  return out;
}

/// 탄 적 있는 노선(시작했고 아직 다 타지 않은 노선)의 남은 구간만 구한다. 조금 남은 노선이 먼저다.
/// 분모 밖 노선(별선·단락선, [BrowseLine.outside])은 다 탈 대상이 아니라 들지 않는다. 곧 완주([BrowseTree.nearlyComplete])와 같다.
/// 안 탄 노선은 [sectionsOf]를 부르지 않는다: 수백 개 노선의 노선도를 화면에 들어올 때마다 만들지 않는다.
/// 두 회사가 나눠 가진 노선도 노선 전체로 한 번만 구하고, 회사별은 구간의 회사([RemainingSection.operatorId])로 나눈다.
/// 회사마다 노선을 다시 펼치면 같은 구간이 두 번 나온다
RemainingGroups remainingGroups(BrowseTree tree, List<RemainingSection> Function(String lineId) sectionsOf) {
  final lines = [
    for (final line in tree.mergedLines)
      if (!line.outside && line.score.started && !line.score.complete) line,
  ];
  final order = {for (final (i, line) in tree.lines.indexed) line.lineId: i};
  lines.sort((a, b) {
    final left = a.score.remainingMeters.compareTo(b.score.remainingMeters);
    return left != 0 ? left : order[a.lineId]!.compareTo(order[b.lineId]!);
  });
  final byLine = {for (final line in lines) line.lineId: sectionsOf(line.lineId)};
  // 회사를 모르는 구간은 그 노선을 처음 가진 회사로 둔다
  final firstOwner = <String, String>{};
  for (final category in tree.categories) {
    for (final operator in category.operators) {
      for (final line in operator.lines) {
        firstOwner.putIfAbsent(line.lineId, () => operator.operatorId);
      }
    }
  }
  final byOperator = <String, Map<String, List<RemainingSection>>>{};
  for (final line in lines) {
    for (final section in byLine[line.lineId]!) {
      final owner = section.operatorId ?? firstOwner[line.lineId] ?? '';
      ((byOperator[owner] ??= {})[line.lineId] ??= []).add(section);
    }
  }
  final groups = <(String, List<RemainingSection>)>[];
  final seen = <String>{};
  for (final category in tree.categories) {
    for (final operator in category.operators) {
      final mine = byOperator[operator.operatorId];
      if (mine == null || !seen.add(operator.operatorId)) continue;
      // 그 회사 몫의 남은 거리(회사 줄의 점수)로 줄 세운다. 회사 줄이 없으면 구간의 합이다
      final slice = {for (final line in operator.lines) line.lineId: line.score.remainingMeters};
      int left(String lineId) => slice[lineId] ?? mine[lineId]!.fold(0, (sum, section) => sum + section.meters);
      final ids = mine.keys.toList()
        ..sort((a, b) {
          final km = left(a).compareTo(left(b));
          return km != 0 ? km : order[a]!.compareTo(order[b]!);
        });
      groups.add((operator.operatorId, [for (final id in ids) ...mine[id]!]));
    }
  }
  return (groups: groups, byLine: byLine, lines: lines);
}

/// 다 타지 않은 모든 노선의 남은 구간. 이미 구한 노선([known])은 다시 만들지 않는다. `가까운 곳`만 쓴다.
/// 노선도를 수백 개 만들므로 화면이 멎지 않게 끊어 간다. [alive]가 거짓이 되면(화면을 닫음) 그만둔다.
Future<List<RemainingSection>> remainingAll(
  BrowseTree tree,
  Map<String, List<RemainingSection>> known,
  List<RemainingSection> Function(String lineId) sectionsOf, {
  bool Function()? alive,
}) async {
  final out = <RemainingSection>[];
  final slice = TimeSlice();
  for (final line in tree.mergedLines) {
    if (line.outside || line.score.complete) continue;
    out.addAll(known[line.lineId] ?? sectionsOf(line.lineId));
    await slice.rest();
    if (!(alive?.call() ?? true)) break;
  }
  return out;
}

/// 남은 구간이 하나도 보이지 않는 까닭.
enum RemainingEmpty {
  /// 탄 노선이 없다.
  noneRidden,

  /// 지금 다니는 노선을 모두 다 탔다.
  allDone,

  /// 탄 노선은 있으나 타다 만 것이 없다(다 탄 노선이나 폐선만 탔다).
  noneStarted,
}

/// [hits]는 탄 구간, [tree]는 지금 다니는 노선이다.
RemainingEmpty remainingEmpty(BrowseTree tree, Map<int, String?> hits) {
  if (hits.isEmpty) return RemainingEmpty.noneRidden;
  return tree.mergedLines.every((line) => line.outside || line.score.complete) ? RemainingEmpty.allDone : RemainingEmpty.noneStarted;
}

/// 남은 구간 화면이 보는 값. 탄 적 있는 노선만 든다.
final class RemainingData {
  RemainingData({
    required this.groups,
    required this.byLine,
    required this.names,
    this.lines = const [],
    this.strips = const {},
    this.empty = RemainingEmpty.noneStarted,
  });

  /// 탄 적 있는 노선의 남은 구간. 구간의 회사별로 묶었고 그 회사 몫이 조금 남은 노선이 먼저다.
  final List<(String, List<RemainingSection>)> groups;

  /// 노선별 남은 구간. 노선마다 한 번만 구하고, `가까운 곳`이 다시 만들지 않게 넘긴다.
  final Map<String, List<RemainingSection>> byLine;
  final Map<String, String> names;

  /// 두 회사 몫을 합친 노선. 남은 거리가 짧은 것이 먼저다.
  final List<BrowseLine> lines;

  /// 노선의 위치 띠. 통계 홈의 곧 완주와 같은 띠다.
  final Map<String, LineStrip> strips;

  /// 보일 구간이 없을 때의 까닭.
  final RemainingEmpty empty;

  /// 회사를 가리지 않고 조금 남은 노선부터. 노선마다 한 번이고 그 노선의 구간이 아래에 든다.
  late final List<(BrowseLine, List<RemainingSection>)> byShortest = [
    for (final line in lines)
      if (byLine[line.lineId] case final sections? when sections.isNotEmpty) (line, sections),
  ];
}

/// `가까운 곳`이 보는 값. 현재 노선 전체의 남은 구간과 그 역 좌표다.
final class NearbyData {
  const NearbyData({required this.all, required this.names, required this.positions});

  final List<RemainingSection> all;
  final Map<String, String> names;
  final Map<String, (double, double)> positions;
}

/// 두 값이 함께 쓰는 현행 노선 목록과 노선도 만들기.
final _remainingBaseProvider = FutureProvider.autoDispose<(BrowseTree, List<RemainingSection> Function(String))>((ref) async {
  final network = ref.watch(networkProvider);
  final today = ref.watch(todayProvider);
  final carryover = ref.watch(carryoverProvider);
  final hits = await ref.watch(unitHitsProvider.future);
  final tree = browseTree(network, era: BrowseEra.current, hits: hits, today: today, carryover: carryover);
  final owners = edgeOwners(tree);
  List<RemainingSection> sectionsOf(String lineId) => remainingSections(
        lineDiagram(network, lineId, hits: hits, today: today, carryover: carryover),
        ownerOf: (edgeId) => owners[lineId]?[edgeId],
      );
  return (tree, sectionsOf);
});

/// 남은 구간 화면에 들어오면 바로 구한다. 탄 적 있는 노선만 노선도를 만든다.
final remainingProvider = FutureProvider.autoDispose<RemainingData>((ref) async {
  final (tree, sectionsOf) = await ref.watch(_remainingBaseProvider.future);
  final (:groups, :byLine, :lines) = remainingGroups(tree, sectionsOf);
  final network = ref.watch(networkProvider);
  final ends = {
    for (final (_, sections) in groups)
      for (final section in sections) ...[section.from, section.to],
  };
  return RemainingData(
    groups: groups,
    byLine: byLine,
    lines: lines,
    empty: remainingEmpty(tree, await ref.watch(unitHitsProvider.future)),
    strips: {for (final line in lines) line.lineId: lineStrip(network, line)},
    names: await ref.watch(packReaderProvider).nodeNames(ends),
  );
});

/// `가까운 곳`을 열고 위치를 얻은 뒤에만 구한다. 다 타지 않은 모든 노선의 노선도와 역 좌표를 읽는다.
final remainingNearbyProvider = FutureProvider.autoDispose<NearbyData>((ref) async {
  final (tree, sectionsOf) = await ref.watch(_remainingBaseProvider.future);
  final known = (await ref.watch(remainingProvider.future)).byLine;
  final reader = ref.watch(packReaderProvider);
  final all = await remainingAll(tree, known, sectionsOf, alive: () => ref.mounted);
  if (!ref.mounted) return const NearbyData(all: [], names: {}, positions: {});
  final (names, positions) = await (
    reader.nodeNames({for (final section in all) ...[section.from, section.to]}),
    reader.nodePositions({for (final section in all) ...section.nodes}),
  ).wait;
  return NearbyData(all: all, names: names, positions: positions);
});
