import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/features/record/controller/journey_controller.dart';
import 'package:noriori/features/record/ui/journey_detail.dart';
import 'package:noriori/features/record/ui/journey_screen.dart';
import 'package:noriori/i18n/strings.g.dart';

import 'real_pack_rig.dart';

// 「내려서 환승」의 처음 값 (DESIGN §6.1). 한 계통이 처음부터 끝까지 달리면 꺼진 채로 열린다. 실제 판으로 돈다.

void main() {
  late RealPack rig;
  setUpAll(() async {
    if (noPack == null) rig = await RealPack.open();
  });
  tearDownAll(() async {
    if (noPack == null) await rig.close();
  });

  final t = AppLocale.ko.buildSync().journey;

  for (final (name, from, to, switches, changes) in [
    ('신주쿠→우에노(타바타)', 'n_shinjuku', 'n_ueno', [false], t.changesNone),
    ('우에노→요코하마(도쿄)', 'n_ueno', 'n_yokohama', [false], t.changesNone),
    ('오사키→타마치(시나가와, 고리의 이음매)', 'n_osaki', 'n_tamachi', [false], t.changesNone),
    ('신주쿠→카마타', 'n_shinjuku', 'n_kamata', [true], t.changes(n: 1)),
  ]) {
    testWidgets('$name: 스위치 $switches', skip: noPack != null, (tester) async {
      tester.view.physicalSize = const Size(393, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final container = ProviderContainer(overrides: [...rig.overrides, journeyWorkerProvider.overrideWith((ref) async => null)]);
      await tester.pumpWidget(TranslationProvider(
        child: UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: appTheme(Brightness.light),
            locale: const Locale('ko'),
            supportedLocales: AppLocaleUtils.supportedLocales,
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: JourneyScreen(initialFrom: (node: from, name: '가'), initialTo: (node: to, name: '나')),
          ),
        ),
      ));
      for (var i = 0; i < 40; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
        await tester.pump(const Duration(milliseconds: 40));
      }
      final shown = tester.widgetList<Switch>(find.descendant(of: find.byType(JourneyStationRow), matching: find.byType(Switch)));
      expect([for (final one in shown) if (one.value) true], hasLength(switches.where((on) => on).length));
      expect(shown.length, greaterThanOrEqualTo(switches.length));
      expect(tester.widget<Text>(find.byKey(const ValueKey('journey-counts'))).data, endsWith(changes));
      await tester.pumpWidget(const SizedBox());
      container.dispose();
      await tester.pump(const Duration(seconds: 1));
    });
  }
}
