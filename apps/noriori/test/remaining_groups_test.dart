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
    final (:groups, :byLine, lines: _) = remainingGroups(_tree, _counting(asked));
    expect(asked, ['a', 'b']);
    expect(groups, hasLength(1));
    expect(groups.single.$1, 'o1');
    // 조금 남은 노선이 먼저다
    expect([for (final section in groups.single.$2) section.lineId], ['a', 'b']);
    expect(byLine.keys, unorderedEquals(['a', 'b']));
  });

  test('가까운 곳은 다 타지 않은 모든 노선을 보되 이미 만든 노선은 다시 만들지 않는다', () async {
    final first = <String>[];
    final (groups: _, :byLine, lines: _) = remainingGroups(_tree, _counting(first));
    final asked = <String>[];
    final all = await remainingAll(_tree, byLine, _counting(asked));
    expect(asked, unorderedEquals(['c', 'e']));
    expect({for (final section in all) section.lineId}, {'a', 'b', 'c', 'e'});
  });

  test('가까운 곳: 화면을 닫으면 나머지 노선도를 만들지 않는다', () async {
    final asked = <String>[];
    await remainingAll(_tree, const {}, _counting(asked), alive: () => asked.length < 2);
    expect(asked, hasLength(2));
  });

  test('분모 밖 노선은 타다 말았어도 남은 구간에 들지 않는다', () async {
    final tree = BrowseTree(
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
              lines: [BrowseLine(lineId: 'x', score: _score(1000, 2000), outside: true), BrowseLine(lineId: 'a', score: _score(1000, 2000))],
            ),
          ],
        ),
      ],
    );
    final asked = <String>[];
    expect(remainingGroups(tree, _counting(asked)).byLine.keys, ['a']);
    await remainingAll(tree, const {}, _counting(asked));
    expect(asked, ['a', 'a']);
  });

  // 14회차: 두 회사가 나눠 가진 노선은 노선 전체로 한 번만 구하고, 회사별은 구간의 회사로 나눈다
  group('두 회사가 나눠 가진 노선', () {
    // 노선 m: o1 몫 남은 1 km, o2 몫 남은 4 km(노선 전체 5 km). 노선 n: o2뿐, 남은 3 km
    final tree = BrowseTree(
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
              lines: [BrowseLine(lineId: 'm', score: _score(1000, 2000), edgeIds: const {'m1', 'm2'})],
            ),
            BrowseOperator(
              operatorId: 'o2',
              score: _score(0, 0),
              lines: [
                BrowseLine(lineId: 'm', score: _score(0, 4000), edgeIds: const {'m3'}),
                BrowseLine(lineId: 'n', score: _score(1000, 4000), edgeIds: const {'n1'}),
              ],
            ),
          ],
        ),
      ],
    );
    List<RemainingSection> sections(String lineId) => switch (lineId) {
          'm' => const [
              RemainingSection(lineId: 'm', from: 'b', to: 'c', meters: 1000, operatorId: 'o1'),
              RemainingSection(lineId: 'm', from: 'c', to: 'd', meters: 4000, operatorId: 'o2'),
            ],
          _ => [RemainingSection(lineId: lineId, from: '$lineId-1', to: '$lineId-2', meters: 3000, operatorId: 'o2')],
        };

    test('노선마다 노선도를 한 번만 만들고 같은 구간이 두 번 나오지 않는다', () {
      final asked = <String>[];
      final (:groups, :byLine, :lines) = remainingGroups(tree, (lineId) {
        asked.add(lineId);
        return sections(lineId);
      });
      expect(asked, unorderedEquals(['m', 'n']));
      final all = [for (final (_, list) in groups) ...list];
      expect(all, hasLength(3));
      expect({for (final section in all) '${section.lineId}:${section.from}-${section.to}'}, hasLength(3));
      // 회사별은 구간의 회사로 나눈다
      expect([for (final (operator, list) in groups) '$operator:${[for (final s in list) s.from].join(',')}'], ['o1:b', 'o2:n-1,c']);
      // 노선 전체의 남은 거리 순서: n(3 km) < m(5 km)
      expect([for (final line in lines) line.lineId], ['n', 'm']);
      expect(lines.last.score.remainingMeters, 5000);
      expect(byLine['m'], hasLength(2));
    });

    test('곧 완주는 노선마다 한 번이고 노선 전체의 남은 거리 순서다', () {
      final (:groups, :byLine, :lines) = remainingGroups(tree, sections);
      final data = RemainingData(groups: groups, byLine: byLine, names: const {}, lines: lines);
      expect([for (final (line, list) in data.byShortest) '${line.lineId}:${list.length}'], ['n:1', 'm:2']);
    });

    test('빈 까닭: 탄 것이 없음, 모두 탐, 타다 만 노선 없음을 가른다', () {
      const none = Score(numMeters: 0, denMeters: 1, numUnits: 0, denUnits: 1);
      BrowseTree of(List<(int, int)> scores) => BrowseTree(era: tree.era, total: none, categories: [
            BrowseCategory(category: tree.categories.first.category, score: none, operators: [
              BrowseOperator(operatorId: 'o1', score: none, lines: [
                for (final (i, (num, den)) in scores.indexed)
                  BrowseLine(lineId: 'x$i', score: Score(numMeters: num, denMeters: den, numUnits: num == 0 ? 0 : 1, denUnits: 1)),
              ]),
            ]),
          ]);
      const some = <int, String?>{1: null};
      expect(remainingEmpty(of([(0, 5), (0, 3)]), const {}), RemainingEmpty.noneRidden);
      expect(remainingEmpty(of([(5, 5), (3, 3)]), some), RemainingEmpty.allDone);
      // 한 노선만 다 탔거나 폐선만 탔다
      expect(remainingEmpty(of([(5, 5), (0, 3)]), some), RemainingEmpty.noneStarted);
      expect(remainingEmpty(of([(0, 5), (0, 3)]), some), RemainingEmpty.noneStarted);
    });

    test('가까운 곳도 노선마다 한 번이다', () async {
      final all = await remainingAll(tree, const {}, sections);
      expect(all, hasLength(3));
    });
  });
}
