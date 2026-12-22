// 이어 탄 기록 전체 수정의 재구성 짝짓기 (docs/research/v1.1.0-journey-list-design.md §4.5·§4.7).
//
// 경로를 바꿔 저장하면 새 경로를 노선마다 다시 나눈 조각([JourneyPart])이 나온다. 옛 하위와 새 조각을 차례를 지키며 짝지어,
// 짝지은 하위는 ID·만든 시각·메모를 지키고 구간만 새 값으로 쓴다. 짝 없는 옛 하위는 휴지통으로, 짝 없는 새 조각은 새 기록이다.
// 칸을 펼치는 일(선로망)은 부르는 쪽이 하고, 여기는 펼친 값만 받는 순수 함수다.

/// 짝짓기 입력 한 쪽(옛 하위나 새 조각).
final class EditSide {
  const EditSide({required this.lines, required this.edges, required this.from, required this.to});

  /// 법적 노선 열(구간 차례). 같지 않으면 짝이 될 수 없다.
  final List<String> lines;

  /// 지난 칸과 그 거리(m).
  final Map<String, int> edges;

  /// 두 끝의 역 묶음.
  final String from;
  final String to;

  int get meters => edges.values.fold(0, (sum, m) => sum + m);
}

/// 짝짓기 결과.
final class JourneyEditPlan {
  const JourneyEditPlan({required this.matchOf, required this.dropped, required this.moved});

  /// 새 조각마다 짝지은 옛 하위 번호. 짝이 없으면 null(새 기록)이다.
  final List<int?> matchOf;

  /// 짝 없는 옛 하위 번호(휴지통으로).
  final List<int> dropped;

  /// 짝은 지었지만 겹친 거리가 절반이 안 되는 새 조각 번호(「메모가 옮겨지는 기록」 확인 목록).
  final List<int> moved;
}

/// 겹침 비율이 이보다 작으면 짝지은 하위라도 「메모가 옮겨지는 기록」으로 묻는다.
const journeyMoveRatio = 0.5;

/// 차례를 지키는 최대 점수 짝(가중 LCS). 점수는 1 + 겹침 비율(겹친 거리 / 두 거리 중 큰 것)이고, 법적 노선 열이 다르거나
/// 겹침이 0이면서 두 끝 역 묶음이 하나도 닿지 않으면 짝이 될 수 없다. 같은 점수면 앞쪽 옛 하위를 먼저 쓴다(결정적).
JourneyEditPlan planJourneyEdit(List<EditSide> old, List<EditSide> next) {
  final p = old.length;
  final q = next.length;
  double? score(int i, int j) {
    final a = old[i];
    final b = next[j];
    if (a.lines.length != b.lines.length) return null;
    for (var k = 0; k < a.lines.length; k++) {
      if (a.lines[k] != b.lines[k]) return null;
    }
    var shared = 0;
    for (final MapEntry(key: edge, value: m) in a.edges.entries) {
      if (b.edges.containsKey(edge)) shared += m;
    }
    final most = a.meters > b.meters ? a.meters : b.meters;
    final ratio = most == 0 ? 0.0 : shared / most;
    if (shared == 0 && !{a.from, a.to}.any({b.from, b.to}.contains)) return null;
    return 1 + ratio;
  }

  final scores = [for (var i = 0; i < p; i++) [for (var j = 0; j < q; j++) score(i, j)]];
  // best[i][j]: old[i..]과 next[j..]의 최대 점수
  final best = List.generate(p + 1, (_) => List<double>.filled(q + 1, 0));
  for (var i = p - 1; i >= 0; i--) {
    for (var j = q - 1; j >= 0; j--) {
      var value = best[i + 1][j] > best[i][j + 1] ? best[i + 1][j] : best[i][j + 1];
      final s = scores[i][j];
      if (s != null && best[i + 1][j + 1] + s > value) value = best[i + 1][j + 1] + s;
      best[i][j] = value;
    }
  }
  final matchOf = List<int?>.filled(q, null);
  final used = <int>{};
  var i = 0;
  var j = 0;
  const eps = 1e-9;
  while (i < p && j < q) {
    final s = scores[i][j];
    if (s != null && (best[i][j] - (best[i + 1][j + 1] + s)).abs() < eps) {
      matchOf[j] = i;
      used.add(i);
      i++;
      j++;
    } else if ((best[i][j] - best[i][j + 1]).abs() < eps && best[i][j + 1] >= best[i + 1][j]) {
      j++;
    } else {
      i++;
    }
  }
  final moved = <int>[];
  for (var k = 0; k < q; k++) {
    final o = matchOf[k];
    if (o != null && scores[o][k]! - 1 < journeyMoveRatio) moved.add(k);
  }
  return JourneyEditPlan(
    matchOf: matchOf,
    dropped: [for (var k = 0; k < p; k++) if (!used.contains(k)) k],
    moved: moved,
  );
}
