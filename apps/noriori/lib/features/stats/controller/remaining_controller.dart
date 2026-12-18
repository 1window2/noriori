import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/session_providers.dart';

/// 회사별로 묶은 남은 구간과 노선별 남은 구간.
typedef RemainingGroups = ({
  List<(String, List<RemainingSection>)> groups,
  Map<String, List<RemainingSection>> byLine,
});

/// 탄 적 있는 노선(시작했고 아직 다 타지 않은 노선)의 남은 구간만 구한다. 조금 남은 노선이 먼저다.
/// 안 탄 노선은 [sectionsOf]를 부르지 않는다: 수백 개 노선의 노선도를 화면에 들어올 때마다 만들지 않는다 (13회차)
RemainingGroups remainingGroups(BrowseTree tree, List<RemainingSection> Function(String lineId) sectionsOf) {
  final groups = <(String, List<RemainingSection>)>[];
  final byLine = <String, List<RemainingSection>>{};
  for (final category in tree.categories) {
    for (final operator in category.operators) {
      final open = [
        for (final line in operator.lines)
          if (line.score.started && !line.score.complete) line,
      ]..sort((a, b) => a.score.remainingMeters.compareTo(b.score.remainingMeters));
      if (open.isEmpty) continue;
      groups.add((
        operator.operatorId,
        [for (final line in open) ...byLine.putIfAbsent(line.lineId, () => sectionsOf(line.lineId))],
      ));
    }
  }
  return (groups: groups, byLine: byLine);
}

/// 다 타지 않은 모든 노선의 남은 구간. 이미 구한 노선([known])은 다시 만들지 않는다. `가까운 곳`만 쓴다.
List<RemainingSection> remainingAll(
  BrowseTree tree,
  Map<String, List<RemainingSection>> known,
  List<RemainingSection> Function(String lineId) sectionsOf,
) =>
    [
      for (final line in tree.lines)
        if (!line.score.complete) ...known[line.lineId] ?? sectionsOf(line.lineId),
    ];

/// 남은 구간 화면이 보는 값. 탄 적 있는 노선만 든다.
final class RemainingData {
  RemainingData({required this.groups, required this.byLine, required this.names});

  /// 탄 적 있는 노선의 남은 구간. 회사별로 묶었고 조금 남은 노선이 먼저다.
  final List<(String, List<RemainingSection>)> groups;

  /// [groups]의 노선별 남은 구간. `가까운 곳`이 다시 만들지 않게 넘긴다.
  final Map<String, List<RemainingSection>> byLine;
  final Map<String, String> names;

  /// 회사를 가리지 않고 조금 남은 노선부터. 화면이 다시 그려질 때마다 정렬하지 않게 한 번만 구한다.
  late final List<RemainingSection> byShortest = () {
    final total = <String, int>{};
    final sections = groups.expand((group) => group.$2).toList();
    for (final section in sections) {
      total[section.lineId] = (total[section.lineId] ?? 0) + section.meters;
    }
    return sections
      ..sort((a, b) {
        final line = total[a.lineId]!.compareTo(total[b.lineId]!);
        return line != 0 ? line : a.lineId.compareTo(b.lineId);
      });
  }();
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
  List<RemainingSection> sectionsOf(String lineId) =>
      remainingSections(lineDiagram(network, lineId, hits: hits, today: today, carryover: carryover));
  return (tree, sectionsOf);
});

/// 남은 구간 화면에 들어오면 바로 구한다. 탄 적 있는 노선만 노선도를 만든다.
final remainingProvider = FutureProvider.autoDispose<RemainingData>((ref) async {
  final (tree, sectionsOf) = await ref.watch(_remainingBaseProvider.future);
  final (:groups, :byLine) = remainingGroups(tree, sectionsOf);
  final ends = {
    for (final (_, sections) in groups)
      for (final section in sections) ...[section.from, section.to],
  };
  return RemainingData(
    groups: groups,
    byLine: byLine,
    names: await ref.watch(packReaderProvider).nodeNames(ends),
  );
});

/// `가까운 곳`을 열고 위치를 얻은 뒤에만 구한다. 다 타지 않은 모든 노선의 노선도와 역 좌표를 읽는다.
final remainingNearbyProvider = FutureProvider.autoDispose<NearbyData>((ref) async {
  final (tree, sectionsOf) = await ref.watch(_remainingBaseProvider.future);
  final known = (await ref.watch(remainingProvider.future)).byLine;
  final all = remainingAll(tree, known, sectionsOf);
  final reader = ref.watch(packReaderProvider);
  final (names, positions) = await (
    reader.nodeNames({for (final section in all) ...[section.from, section.to]}),
    reader.nodePositions({for (final section in all) ...section.nodes}),
  ).wait;
  return NearbyData(all: all, names: names, positions: positions);
});
