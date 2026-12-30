import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/features/record/controller/browse_controller.dart';
import 'package:noriori/features/record/ui/continue_sheet.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';

import 'real_pack_rig.dart';
import 'shown_text.dart';

/// 「이어서 타기」에 무엇이 들고, 들 것이 없을 때 무엇이라고 적는가.
void main() {
  test('이어서 타기: 다 탄 노선·폐선·분모 밖 노선이 마흔 넘게 앞서도 타다 만 노선을 보인다', skip: noPack, () async {
    BrowseLine line(String id, int num, {bool outside = false}) => BrowseLine(
          lineId: id,
          score: Score(numMeters: num, denMeters: 4000, numUnits: num == 4000 ? 2 : 1, denUnits: 2),
          outside: outside,
        );
    final rig = await RealPack.open();
    addTearDown(rig.close);
    final done = [for (var i = 0; i < 45; i++) 'done$i'];
    final container = ProviderContainer(
      overrides: [
        ...rig.overrides,
        browseTreeProvider(BrowseEra.current).overrideWithValue(
          AsyncData(
            BrowseTree(
              era: BrowseEra.current,
              total: const Score(numMeters: 0, denMeters: 0, numUnits: 0, denUnits: 0),
              categories: [
                BrowseCategory(
                  category: 'jr',
                  score: const Score(numMeters: 0, denMeters: 0, numUnits: 0, denUnits: 0),
                  operators: [
                    BrowseOperator(
                      operatorId: 'o_jr_east',
                      score: const Score(numMeters: 0, denMeters: 0, numUnits: 0, denUnits: 0),
                      lines: [for (final id in done) line(id, 4000), line('spur', 1000, outside: true), line('l_kururi_line', 1000)],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        recentLinesProvider.overrideWith((ref) => Stream.value([...done, 'closed', 'spur', 'l_kururi_line'])),
      ],
    );
    addTearDown(container.dispose);
    container.listen(continueRowsProvider, (_, _) {});
    await container.read(recentLinesProvider.future);
    final rows = await container.read(continueRowsProvider.future);
    expect([for (final row in rows) row.line.lineId], ['l_kururi_line']);
  });

  testWidgets('이어서 타기: 타는 중인 노선이 없으면, 기록이 있을 때는 그렇다고 적고 없을 때만 첫 탑승을 권한다', (tester) async {
    final t = AppLocale.ko.buildSync();
    for (final any in const [true, false]) {
      await tester.pumpWidget(
        ProviderScope(
          key: ValueKey(any),
          overrides: [
            continueRowsProvider.overrideWith((ref) async => const []),
            anyRideProvider.overrideWithValue(AsyncData(any)),
          ],
          child: TranslationProvider(
            child: MaterialApp(
              theme: appTheme(Brightness.light),
              home: const Scaffold(body: Stack(fit: StackFit.expand, children: [ContinueSheet()])),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(findShown(t.remaining.noneStarted), any ? findsOneWidget : findsNothing);
      expect(find.text(t.map.firstRide), any ? findsNothing : findsOneWidget);
    }
  });
}
