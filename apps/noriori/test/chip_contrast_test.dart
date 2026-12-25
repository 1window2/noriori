import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/features/record/controller/journey_controller.dart';
import 'package:noriori/features/record/ui/line_detail_screen.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';

import 'real_pack_rig.dart';

/// 글자색과 바탕색의 대비 (WCAG 2.1)
double contrast(Color a, Color b) {
  final (x, y) = (a.computeLuminance(), b.computeLuminance());
  return (math.max(x, y) + .05) / (math.min(x, y) + .05);
}

void main() {
  late RealPack rig;

  setUpAll(() async {
    if (noPack != null) return;
    rig = await RealPack.open();
    final container = rig.container();
    await container.read(deviceIdProvider.future);
    // 유이 레일을 끝에서 끝까지 탄다
    final journey = planJourney(rig.network, 'n_naha_airport', 'n_tedako_uranishi',
        date: DateSpan.parse('2026-05-02'), today: '2026-12-21', via: const [], viaChange: const []) as Journey;
    await container.read(journeyCommandsProvider).save(journey, title: '유이 레일', date: '2026-05-02', alight: const []);
    container.dispose();
  });
  tearDownAll(() async {
    if (noPack == null) await rig.close();
  });

  for (final brightness in Brightness.values) {
    testWidgets('노선 상세의 완주 표시는 바탕과 글자 대비가 4.5 이상이다 (${brightness.name})', skip: noPack != null, (tester) async {
      tester.view.physicalSize = const Size(390, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final container = ProviderContainer(overrides: [...rig.overrides, journeyWorkerProvider.overrideWith((ref) async => null)]);
      addTearDown(container.dispose);
      await tester.pumpWidget(TranslationProvider(
        child: UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: appTheme(brightness),
            locale: const Locale('ko'),
            supportedLocales: AppLocaleUtils.supportedLocales,
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: const LineDetailScreen(lineId: 'l_okinawa_urban_monorail_line'),
          ),
        ),
      ));
      final badge = find.text(AppLocale.ko.buildSync().lineDetail.completeCurrent);
      for (var i = 0; i < 60 && badge.evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
        await tester.pump(const Duration(milliseconds: 40));
      }
      expect(badge, findsWidgets);
      final ground = tester.widget<Container>(find.ancestor(of: badge.first, matching: find.byType(Container)).first).decoration! as BoxDecoration;
      expect(contrast(tester.widget<Text>(badge.first).style!.color!, ground.color!), greaterThanOrEqualTo(4.5));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  }
}
