import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/theme/tokens.dart';
import 'package:noriori/features/record/controller/train_session_controller.dart';
import 'package:noriori/features/record/ui/line_mark.dart' show contrastOf;
import 'package:noriori/features/record/ui/stop_row.dart';

import 'real_pack_rig.dart';
import 'train_rig.dart';

// 열차가 서지 않고 지나는 역의 글자([AppTokens.textPassing], DESIGN §7.1).

void main() {
  test('통과역의 색은 바탕과 3:1을 넘는 불투명 색이고, 보조 글자보다 흐리다', () {
    for (final tokens in [AppTokens.light, AppTokens.dark]) {
      expect(tokens.textPassing.a, 1);
      expect(contrastOf(tokens.textPassing, tokens.surface), greaterThanOrEqualTo(3));
      expect(contrastOf(tokens.textPassing, tokens.surface), lessThan(contrastOf(tokens.textMuted, tokens.surface) - 1));
    }
  });

  group('실제 판', () {
    late RealPack rig;
    setUpAll(() async {
      if (noPack == null) rig = await RealPack.open();
    });
    tearDownAll(() async {
      if (noPack == null) await rig.close();
    });

    testWidgets('열차로 기록: 고른 두 역 사이에서 서지 않는 역만 14pt 통과역 색이고, 서는 역과 구간 밖의 역은 그대로다', skip: noPack != null, (tester) async {
      await openAt(tester, rig, '/train/nt_sunrise_izumo?from=n_tokyo', size: const Size(390, 6000), (app) async {
        await app.settle(20);
        final controller = app.container.read(trainSessionProvider.notifier);
        TrainSessionState state() => app.container.read(trainSessionProvider);
        final to = state().rows.indexWhere((row) => row.node == 'n_izumoshi');
        expect(controller.tap(to), TrainTap.done);
        if (state().chosen == null) controller.choose(0);
        await app.settle(4);
        final lo = state().from! < to ? state().from! : to, hi = state().from! < to ? to : state().from!;
        final rows = tester.widgetList<PickStopRow>(find.byType(PickStopRow)).toList();
        final passed = [for (var i = lo + 1; i < hi; i++) if (!state().stops.contains(i)) i];
        expect([for (final (i, row) in rows.indexed) if (row.skipped) i], passed);
        expect([for (final i in passed) state().rows[i].node], ['n_osaka', 'n_sannomiya'], reason: '상행만 서는 역');
        TextStyle styleOf(int i) => tester.widget<Text>(find.descendant(of: find.byWidget(rows[i]), matching: find.byType(Text)).first).style!;
        final tokens = tester.element(find.byType(PickStopRow).first).tokens;
        expect((styleOf(passed.first).color, styleOf(passed.first).fontSize), (tokens.textPassing, 14.0));
        expect(styleOf(lo).color, tokens.text);
      });
    });

    testWidgets('두 길이 한 목록에 있는 열차: 고른 길이 지나지 않는 역은 통과역이 아니라 구간 밖의 역처럼 적는다', skip: noPack != null, (tester) async {
      await openAt(tester, rig, '/train/nt_special_rapid_west?from=n_kyoto', size: const Size(390, 9000), (app) async {
        await app.settle(20);
        final controller = app.container.read(trainSessionProvider.notifier);
        TrainSessionState state() => app.container.read(trainSessionProvider);
        final to = state().rows.indexWhere((row) => row.node == 'n_tsuruga');
        expect(controller.tap(to), TrainTap.done);
        expect(state().choices, hasLength(2), reason: '코세이선과 마이바라');
        final others = <Set<String>>[];
        for (final way in const [0, 1]) {
          controller.choose(way);
          await app.settle(4);
          final lo = state().from! < to ? state().from! : to, hi = state().from! < to ? to : state().from!;
          final rail = state().rail;
          final rows = tester.widgetList<PickStopRow>(find.byType(PickStopRow)).toList();
          expect(rows, hasLength(state().rows.length));
          final other = [for (var i = lo + 1; i < hi; i++) if (!state().stops.contains(i) && !rail.contains(i - 1) && !rail.contains(i)) i];
          expect(other, isNotEmpty);
          others.add({for (final i in other) state().rows[i].node});
          final tokens = tester.element(find.byType(PickStopRow).first).tokens;
          for (final i in other) {
            expect(rows[i].skipped, isFalse, reason: '$way ${state().rows[i].node}');
            final style = tester.widget<Text>(find.descendant(of: find.byWidget(rows[i]), matching: find.byType(Text)).first).style!;
            expect(style.color, tokens.textMuted, reason: '$way ${state().rows[i].node}');
          }
        }
        expect(others.first.intersection(others.last), isEmpty, reason: '한 길의 역은 다른 길에서만 빠진다');
        expect(others.expand((nodes) => nodes), containsAll(['n_katata', 'n_maibara']));
      });
    });
  });
}
