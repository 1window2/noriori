import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/features/record/controller/journey_controller.dart';
import 'package:noriori/features/record/ui/line_mark.dart';
import 'package:noriori/features/record/ui/record_edit_screen.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';

import 'real_pack_rig.dart';

/// 기록 수정의 「운행 계통 선택」 줄: 색 칩은 기호보다 좁아도 글까지의 사이가 같다.
void main() {
  late RealPack rig;
  setUpAll(() async => rig = await RealPack.open());
  tearDownAll(() => rig.close());

  testWidgets('색 칩과 글 사이가 기호 칸의 최소 폭만큼 벌어지지 않는다', skip: noPack != null, (tester) async {
    LocaleSettings.setLocaleSync(AppLocale.ko);
    tester.view.physicalSize = const Size(360, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Future<void> settle([int times = 25]) async {
      for (var i = 0; i < times; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
        await tester.pump(const Duration(milliseconds: 40));
      }
    }

    final container = ProviderContainer(overrides: [...rig.overrides, journeyWorkerProvider.overrideWith((ref) async => null)]);
    final ride = (await tester.runAsync(() async {
      await container.read(deviceIdProvider.future);
      final journey = planJourneyDefault(rig.network, 'n_tokyo', 'n_omiya', date: DateSpan.parse('2026-12-20'), today: '2026-12-21').preferred as Journey;
      final change = (await container
          .read(journeyCommandsProvider)
          .save(journey, title: '묶음', date: '2026-12-20', alight: List.filled(journey.legs.length - 1, true))).change;
      return change!.after.whereType<Ride>().first;
    }))!;
    await tester.pumpWidget(TranslationProvider(
      child: UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: appTheme(Brightness.light),
          supportedLocales: AppLocaleUtils.supportedLocales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: RecordEditScreen(rideId: ride.rideId.value),
        ),
      ),
    ));
    await settle();
    final row = find.byKey(const ValueKey('edit-shown-service-0'));
    expect(row, findsOneWidget);
    final mark = tester.widget<LineMark>(find.descendant(of: row, matching: find.byType(LineMark)));
    expect(mark.code, isNull, reason: '아직 고르지 않아 색 칩이다');
    final gap = tester.getTopLeft(find.descendant(of: row, matching: find.byType(Text)).first).dx -
        tester.getTopRight(find.descendant(of: row, matching: find.byType(LineMark))).dx;
    expect(gap, closeTo(12, 1));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await settle(5);
  });
}
