import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/features/record/ui/session_date.dart';
import 'package:noriori/i18n/strings.g.dart';

import 'whole_words.dart';

/// 탑승일 팝업의 「오늘」은 한 번에 오늘 날짜를 적용한다.
void main() {
  // 시험 기본 글꼴은 글자마다 1em이라 실기기보다 넓다
  setUpAll(loadAppFont);

  testWidgets('오늘을 누르면 오늘 날짜로 바로 닫힌다', (tester) async {
    await LocaleSettings.setLocale(AppLocale.ko);
    DateAnswer? got;
    await tester.pumpWidget(TranslationProvider(
      child: MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              got = await showDialog<DateAnswer>(
                context: context,
                builder: (_) => const SessionDateDialog(current: '1985-XX-XX', today: '2026-11-08', firstYear: 1950),
              );
            },
            child: const Text('열기'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('오늘'));
    await tester.pumpAndSettle();
    expect(find.byType(SessionDateDialog), findsNothing);
    expect(got?.value, '2026-11-08');
  });

  testWidgets('숫자 자판을 띄우고, 붙임표 없이 적은 여덟 자리·여섯 자리와 X 없는 연대(198)도 받는다', (tester) async {
    await LocaleSettings.setLocale(AppLocale.ko);
    for (final (typed, want) in const [('20150314', '2015-03-14'), ('201503', '2015-03-XX'), ('2015-03-14', '2015-03-14'), ('198', '198X-XX-XX'), ('198X', '198X-XX-XX'), ('20261224', '2026-12-24')]) {
      DateAnswer? got;
      await tester.pumpWidget(TranslationProvider(
        child: MaterialApp(
          theme: appTheme(Brightness.light),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                got = await showDialog<DateAnswer>(
                  context: context,
                  builder: (_) => const SessionDateDialog(current: null, today: '2026-12-22', firstYear: 1950, allowFuture: true),
                );
              },
              child: const Text('열기'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(find.byType(TextField)).keyboardType, TextInputType.datetime);
      await tester.enterText(find.byType(TextField), typed);
      await tester.pump();
      expect(find.text(t.planned.badge), typed == '20261224' ? findsOneWidget : findsNothing, reason: typed);
      await tester.tap(find.text(t.session.apply));
      await tester.pumpAndSettle();
      expect(got?.value, want, reason: typed);
    }
  });

  for (final locale in AppLocale.values) {
    testWidgets('형식 오류는 적는 꼴의 예를 잘리지 않고 다 보인다 (${locale.languageCode} 320 × 1.2)', (tester) async {
      await LocaleSettings.setLocale(locale);
      addTearDown(() => LocaleSettings.setLocale(AppLocale.ko));
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(TranslationProvider(
        child: MaterialApp(
          theme: appTheme(Brightness.light),
          builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.2)), child: child!),
          home: const Scaffold(body: SessionDateDialog(current: null, today: '2026-11-08', firstYear: 1950, allowFuture: true)),
        ),
      ));
      await tester.enterText(find.byType(TextField), '20230229');
      await tester.tap(find.text(t.session.apply));
      await tester.pumpAndSettle();
      final error = find.text(t.session.dateBad);
      expect(error, findsOneWidget);
      expect(t.session.dateBad, contains('2015-03-14'));
      expect(tester.renderObject<RenderParagraph>(find.descendant(of: error, matching: find.byType(RichText))).didExceedMaxLines, isFalse);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('받지 않은 날짜를 고쳐 적으면 오류 글이 사라진다', (tester) async {
    await LocaleSettings.setLocale(AppLocale.ko);
    await tester.pumpWidget(TranslationProvider(
      child: const MaterialApp(home: Scaffold(body: SessionDateDialog(current: null, today: '2026-11-08', firstYear: 1950))),
    ));
    await tester.enterText(find.byType(TextField), '1900');
    await tester.tap(find.text(t.session.apply));
    await tester.pump();
    expect(find.text(t.session.dateTooEarly(year: 1950)), findsOneWidget);
    await tester.enterText(find.byType(TextField), '1985');
    await tester.pumpAndSettle();
    expect(find.text(t.session.dateTooEarly(year: 1950)), findsNothing);
  });
}
