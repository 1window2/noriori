import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/features/stats/controller/remaining_controller.dart';
import 'package:noriori_core/noriori_core.dart';

/// 다 탄 노선만 단위 수가 같다.
Score _score(int num, int den) =>
    Score(numMeters: num, denMeters: den, numUnits: num == den ? 2 : (num > 0 ? 1 : 0), denUnits: 2);

/// 회사 o1: 반쯤 탄 a(남은 3 km), 조금 탄 b(남은 9 km), 안 탄 c, 다 탄 d. 회사 o2: 안 탄 e뿐.
final _tree = BrowseTree(
  era: BrowseEra.current,
  total: _score(0, 0),
  categories: [
    BrowseCategory(
      category: 'jr',
      score: _score(0, 0),
      operators: [
        BrowseOperator(
          operatorId: 'o1',
          score: _score(0, 0),
          lines: [
            BrowseLine(lineId: 'b', score: _score(1000, 10000)),
            BrowseLine(lineId: 'c', score: _score(0, 5000)),
            BrowseLine(lineId: 'a', score: _score(3000, 6000)),
            BrowseLine(lineId: 'd', score: _score(4000, 4000)),
          ],
        ),
        BrowseOperator(
          operatorId: 'o2',
          score: _score(0, 0),
          lines: [BrowseLine(lineId: 'e', score: _score(0, 7000))],
        ),
      ],
    ),
  ],
);

List<RemainingSection> Function(String) _counting(List<String> asked) => (lineId) {
      asked.add(lineId);
      return [RemainingSection(lineId: lineId, from: '$lineId-1', to: '$lineId-2', meters: 1000)];
    };

void main() {
  test('남은 구간 화면은 탄 적 있는 노선의 노선도만 만든다 (안 탄 노선·완주 노선은 만들지 않는다)', () {
    final asked = <String>[];
    final (:groups, :byLine) = remainingGroups(_tree, _counting(asked));
    expect(asked, ['a', 'b']);
    expect(groups, hasLength(1));
    expect(groups.single.$1, 'o1');
    // 조금 남은 노선이 먼저다
    expect([for (final section in groups.single.$2) section.lineId], ['a', 'b']);
    expect(byLine.keys, unorderedEquals(['a', 'b']));
  });

  test('가까운 곳은 다 타지 않은 모든 노선을 보되 이미 만든 노선은 다시 만들지 않는다', () {
    final first = <String>[];
    final (groups: _, :byLine) = remainingGroups(_tree, _counting(first));
    final asked = <String>[];
    final all = remainingAll(_tree, byLine, _counting(asked));
    expect(asked, unorderedEquals(['c', 'e']));
    expect({for (final section in all) section.lineId}, {'a', 'b', 'c', 'e'});
  });
}
