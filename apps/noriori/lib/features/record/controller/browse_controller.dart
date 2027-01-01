import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/session_providers.dart';

/// 노선 한 줄. 위치 띠와 양 끝 역 이름까지 든다.
final class LineRow {
  const LineRow({required this.line, required this.strip, this.startName, this.endName, this.startClosed = false, this.endClosed = false});

  final BrowseLine line;
  final LineStrip strip;
  final String? startName;
  final String? endName;

  /// 그 끝 역이 어느 노선도 이제 서지 않는 폐역인가. 이름을 폐역 색으로 적는다.
  final bool startClosed;
  final bool endClosed;
}

Future<List<LineRow>> _rows(Ref ref, Iterable<BrowseLine> lines) async {
  final network = ref.watch(networkProvider);
  final strips = [for (final line in lines) (line, lineStrip(network, line))];
  final names = await ref.watch(packReaderProvider).nodeNames({
    for (final (_, strip) in strips) ...[?strip.startNode, ?strip.endNode],
  });
  bool closed(String? node) => node != null && network.isClosedStation(node);
  return [
    for (final (line, strip) in strips)
      LineRow(
        line: line,
        strip: strip,
        startName: names[strip.startNode],
        endName: names[strip.endNode],
        startClosed: closed(strip.startNode),
        endClosed: closed(strip.endNode),
      ),
  ];
}

typedef LineListKey = ({BrowseEra era, String category, String operatorId});

/// 한 회사의 노선들.
final lineRowsProvider = FutureProvider.family<List<LineRow>, LineListKey>((ref, key) async {
  final tree = ref.watch(browseTreeProvider(key.era)).value;
  if (tree == null) return const [];
  final operators = tree.category(key.category)?.operators ?? const <BrowseOperator>[];
  return _rows(ref, [
    for (final operator in operators)
      if (operator.operatorId == key.operatorId) ...operator.lines,
  ]);
});

/// 최근에 탄 노선 중 아직 다 타지 않은 것.
final continueRowsProvider = FutureProvider<List<LineRow>>((ref) async {
  final trees = ref.watch(browseTreeProvider(BrowseEra.current));
  final recents = ref.watch(recentLinesProvider);
  final tree = trees.value;
  final recent = recents.value;
  // 읽는 동안은 빈 목록이 아니라 읽는 중이다. 빈 목록으로 끝내면 기록이 있어도 「첫 탑승 기록」 안내가 잠깐 비친다.
  // 위 값이 오면 다시 만들어지므로 이 미래는 버려진다
  for (final value in [trees, recents]) {
    if (value case AsyncValue(hasValue: false, hasError: true, :final error, :final stackTrace?)) {
      Error.throwWithStackTrace(error!, stackTrace);
    }
  }
  if (tree == null || recent == null) return Completer<List<LineRow>>().future;
  // 두 회사가 나눠 가진 노선은 노선 전체로 본다. 회사 몫만 보이면 %·남은 km·위치 띠가 노선 상세와 어긋난다
  final byLine = {
    for (final line in tree.mergedLines)
      if (!line.outside && line.score.started && !line.score.complete) line.lineId: line,
  };
  return _rows(ref, [
    for (final id in recent)
      if (byLine[id] != null) byLine[id]!,
  ]);
});

/// 기록 탭에서 지금 보는 것. 탭을 옮겨도 유지한다.
enum RecordView { lines, rides, trips, visits }

final recordViewProvider = NotifierProvider<_Choice<RecordView>, RecordView>(
  () => _Choice(RecordView.lines),
);

final browseEraProvider = NotifierProvider<_Choice<BrowseEra>, BrowseEra>(
  () => _Choice(BrowseEra.current),
);

final class _Choice<T> extends Notifier<T> {
  _Choice(this._first);

  final T _first;

  @override
  T build() => _first;

  void set(T value) => state = value;
}
