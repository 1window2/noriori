import '../date/date_span.dart';
import '../date/period.dart';
import 'network.dart';

/// 지도에서 누른 자리의 노선이 그 자리에서 어떤 상태인가 (DESIGN §7.4).
enum TappedLineKind {
  /// 누른 구간에서 오늘 영업 중이다.
  current,

  /// 다른 곳에서는 영업 중이지만 누른 구간은 아니다.
  partlyClosed,

  /// 어디서도 영업 중이 아니다.
  closed,
}

/// 겹친 노선 팝업의 줄 하나.
final class TappedLine {
  const TappedLine({required this.lineId, required this.kind});

  final String lineId;
  final TappedLineKind kind;

  @override
  bool operator ==(Object other) =>
      other is TappedLine && other.lineId == lineId && other.kind == kind;

  @override
  int get hashCode => Object.hash(lineId, kind);

  @override
  String toString() => 'TappedLine($lineId, ${kind.name})';
}

/// 지도에서 누른 선로 [tiles](타일의 edge 번호 `n`)를 지나는 노선들 (DESIGN §7.4).
///
/// 현행, 일부 폐지, 전체 폐선 순이고 같은 갈래 안은 팩의 노선 순서다. 판정은 [today]의
/// 집계 행으로만 한다. 승계로 넘어간 옛 노선도 그 구간에 행이 있으므로 따로 줄이 되고,
/// 그 구간에서는 영업 중이 아니라 폐선 쪽에 선다.
List<TappedLine> tappedLines(Network network, Iterable<int> tiles, {required String today}) {
  final day = DateSpan.parse(today);
  final wanted = tiles.toSet();
  final lines = <String>{};
  final openHere = <String>{};
  for (final edge in network.edges.values) {
    if (!wanted.contains(edge.n)) continue;
    for (final attr in network.attrsOfEdge(edge.id)) {
      lines.add(attr.lineId);
      if (stateOfPeriod(day, attr.period) == PeriodState.yes) openHere.add(attr.lineId);
    }
  }
  final openElsewhere = <String>{};
  for (final attr in network.data.attrs) {
    if (!lines.contains(attr.lineId) || openHere.contains(attr.lineId)) continue;
    if (stateOfPeriod(day, attr.period) == PeriodState.yes) openElsewhere.add(attr.lineId);
  }
  final rows = [
    for (final line in lines)
      TappedLine(
        lineId: line,
        kind: openHere.contains(line)
            ? TappedLineKind.current
            : openElsewhere.contains(line)
                ? TappedLineKind.partlyClosed
                : TappedLineKind.closed,
      ),
  ];
  return rows
    ..sort((a, b) {
      final kind = a.kind.index.compareTo(b.kind.index);
      return kind != 0 ? kind : network.lineRankOf(a.lineId).compareTo(network.lineRankOf(b.lineId));
    });
}
