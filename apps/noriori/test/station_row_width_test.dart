import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/features/record/controller/journey_display.dart';
import 'package:noriori/features/record/ui/journey_detail.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';

/// 상세의 역 줄: 「다른 경로 n」 칩과 「내려서 환승함」 스위치가 한 줄에 있어도 칩 글이 작아지거나 접히지 않는다.
void main() {
  setUpAll(() async {
    // 폭은 실제 글꼴로 재야 뜻이 있다(시험 글꼴은 글자마다 정사각형)
    final fonts = FontLoader(appFontFamily);
    for (final weight in const ['Regular', 'Medium', 'Bold']) {
      fonts.addFont(Future.value(File('assets/fonts/Pretendard-$weight.otf').readAsBytesSync().buffer.asByteData()));
    }
    await fonts.load();
  });

  for (final locale in AppLocale.values) {
    for (final (width, scale) in const [(320.0, 1.0), (320.0, maxTextScale), (390.0, 1.0)]) {
      testWidgets('칩 글은 줄지 않고 한 줄이다 (${locale.languageCode}, $width×$scale)', (tester) async {
        LocaleSettings.setLocaleSync(locale);
        addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
        tester.view.physicalSize = Size(width, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(TranslationProvider(
          child: MaterialApp(
            theme: appTheme(Brightness.light),
            locale: Locale(locale.languageCode),
            supportedLocales: AppLocaleUtils.supportedLocales,
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: Scaffold(
              body: JourneyStationRow(
                name: const StopTitle('品川'),
                role: StationRole.boundary,
                call: const BoundaryCall(BoundaryKind.through),
                onChanged: (_) {},
                forks: 4,
                onFork: () {},
              ),
            ),
          ),
        ));
        await tester.pumpAndSettle();
        final t = locale.buildSync().journey;
        final label = find.text(t.otherRoutes(n: 4));
        final paragraph = tester.renderObject<RenderParagraph>(find.descendant(of: label, matching: find.byType(RichText)));
        // 화면의 폭과 줄이기 전 폭이 같으면 줄지 않은 것이다
        expect(tester.getRect(label).width, moreOrLessEquals(paragraph.size.width, epsilon: .5));
        expect(paragraph.didExceedMaxLines, isFalse);
        expect(tester.getRect(find.byType(OtherRoutesChip)).right, lessThanOrEqualTo(tester.getRect(find.byType(Switch)).left));
        expect(find.byType(Switch), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
