import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/features/record/ui/session_date.dart';
import 'package:noriori/i18n/strings.g.dart';

/// 탑승일 팝업의 「오늘」은 한 번에 오늘 날짜를 적용한다.
void main() {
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
