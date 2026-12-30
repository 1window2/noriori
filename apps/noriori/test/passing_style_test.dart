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
  });
}
