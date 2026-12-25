import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/features/record/controller/browse_controller.dart';
import 'package:noriori/features/record/ui/progress_tile.dart';
import 'package:noriori/features/record/ui/record_home_screen.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart' show BrowseEra;

import 'real_pack_rig.dart';
import 'whole_words.dart';

/// 기록 탭 노선 목록을 끝까지 밀면 마지막 줄이 통째로 「+」 단추 위에 선다. 가장 좁은 화면과 가장 큰 글자에서도 km·%가 가려지지 않는다.
void main() {
  late RealPack rig;
  setUpAll(() async {
    await loadAppFont();
    if (noPack == null) rig = await RealPack.open();
  });
  tearDownAll(() async {
    if (noPack == null) await rig.close();
  });

  for (final locale in AppLocale.values) {
    for (final era in BrowseEra.values) {
      for (final (size, scale) in const [(Size(320, 568), maxTextScale), (Size(320, 640), 1.0), (Size(390, 844), 1.0)]) {
        testWidgets('${locale.languageCode} ${era.name} ${size.width.toInt()}×${size.height.toInt()} 글자 $scale배', skip: noPack != null, (tester) async {
          LocaleSettings.setLocaleSync(locale);
          addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final container = ProviderContainer(overrides: [...rig.overrides, initialLanguageProvider.overrideWithValue(locale)]);
          container.read(browseEraProvider.notifier).set(era);
          await tester.pumpWidget(TranslationProvider(
            child: UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                theme: appTheme(Brightness.light),
                locale: Locale(locale.languageCode),
                supportedLocales: AppLocaleUtils.supportedLocales,
                localizationsDelegates: GlobalMaterialLocalizations.delegates,
                builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
                // 셸과 같은 꼴: 아래 탭 막대와 셸 Scaffold가 다는 「+」 단추
                home: const Scaffold(
                  body: RecordHomeScreen(),
                  floatingActionButton: RecordAddButton(),
                  bottomNavigationBar: SizedBox(height: 80),
                ),
              ),
            ),
          ));
          for (var i = 0; i < 20; i++) {
            await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
            await tester.pump(const Duration(milliseconds: 40));
          }
          final list = find.byType(ListView);
          expect(list, findsOneWidget);
          await tester.drag(list, const Offset(0, -5000));
          await tester.pump(const Duration(seconds: 1));
          await tester.pump(const Duration(seconds: 1));
          final button = tester.getRect(find.byType(FloatingActionButton));
          final last = tester.getRect(find.byType(ProgressTile).last);
          final position = tester.state<ScrollableState>(find.descendant(of: list, matching: find.byType(Scrollable))).position;
          expect(position.extentAfter, 0, reason: '끝까지 밀었다');
          expect(last.bottom, lessThanOrEqualTo(button.top), reason: '마지막 줄 $last, 단추 $button');
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
          container.dispose();
          await tester.pump(const Duration(seconds: 1));
        });
      }
    }
  }
}
