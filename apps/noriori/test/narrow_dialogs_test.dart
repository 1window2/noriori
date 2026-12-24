import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/widgets/lead_trail_row.dart';
import 'package:noriori/app/widgets/tab_title.dart';
import 'package:noriori/features/record/controller/ride_filter.dart';
import 'package:noriori/features/record/ui/ride_query_bar.dart';
import 'package:noriori/features/record/ui/trip_screens.dart';
import 'package:noriori/i18n/strings.g.dart';

import 'whole_words.dart';

/// 팝업·제목 줄이 좁은 폭과 큰 글자에서 낱말 가운데서 끊기지 않고, 한 줄의 단추는 같은 높이로 한 줄에 선다.
void main() {
  setUpAll(loadAppFont);

  Future<void> pump(WidgetTester tester, Widget home, {AppLocale locale = AppLocale.ko, double width = 390, double height = 900, double scale = 1}) async {
    LocaleSettings.setLocaleSync(locale);
    addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(TranslationProvider(
      child: MaterialApp(
        theme: appTheme(Brightness.light),
        locale: locale.flutterLocale,
        supportedLocales: AppLocaleUtils.supportedLocales,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
        home: Scaffold(body: home),
      ),
    ));
  }

  Future<void> open(WidgetTester tester, void Function(BuildContext context) show, {required AppLocale locale, double width = 390, double height = 900, double scale = 1}) async {
    await pump(tester, Builder(builder: (context) => TextButton(onPressed: () => show(context), child: const Text('open'))),
        locale: locale, width: width, height: height, scale: scale);
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  /// 단추들이 한 줄에 있고 높이가 같다
  void expectOneRow(WidgetTester tester, List<Finder> buttons) {
    final rects = [for (final button in buttons) tester.getRect(button)];
    for (final rect in rects.skip(1)) {
      expect(rect.center.dy, closeTo(rects.first.center.dy, .5));
      expect(rect.height, rects.first.height);
    }
  }

  for (final locale in AppLocale.values) {
    final t = locale.buildSync();
    for (final (width, scale) in const [(320.0, 1.0), (320.0, maxTextScale), (390.0, 1.0), (390.0, maxTextScale)]) {
      final at = '${locale.languageCode}, $width×$scale';

      testWidgets('필터·정렬 팝업: 낱말이 온전하고 초기화·취소·확인이 한 줄이다 ($at)', (tester) async {
        for (final show in [
          (BuildContext context) => showRideSortDialog(context, const RideSort()),
          (BuildContext context) => showRideFilterDialog(context, const RideFilter()),
        ]) {
          await open(tester, show, locale: locale, width: width, scale: scale);
          final dialog = find.byType(AlertDialog);
          expect(dialog, findsOneWidget);
          for (final p in paragraphs(tester)) {
            expect(brokenWord(p) ?? brokenKoreanWord(p), isNull);
          }
          Finder button(Type type, String label) => find.ancestor(of: find.text(label), matching: find.byType(type));
          expectOneRow(tester, [button(TextButton, t.record.reset), button(TextButton, t.record.cancel), button(FilledButton, t.record.apply)]);
          expect(tester.takeException(), isNull);
          await tester.tap(find.text(t.record.cancel));
          await tester.pumpAndSettle();
        }
      });

      testWidgets('탭 제목은 오른쪽 단추가 넓어도 한 줄이다 ($at)', (tester) async {
        await pump(
          tester,
          TabTitle(t.stats.title, trailing: const SizedBox(width: 210, height: 40)),
          locale: locale,
          width: width,
          scale: scale,
        );
        final title = find.text(t.stats.title);
        expect(brokenWord(tester.renderObject(find.descendant(of: title, matching: find.byType(RichText)))), isNull);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('여정 이름이 비었거나 빈칸뿐이면 저장을 누를 수 없다 (${locale.languageCode})', (tester) async {
      await open(tester, askTripName, locale: locale, width: 320, scale: maxTextScale);
      final save = find.widgetWithText(FilledButton, t.trip.save);
      bool on() => tester.widget<FilledButton>(save).enabled;
      expect(on(), isFalse);
      await tester.enterText(find.byType(TextField), '   ');
      await tester.pump();
      expect(on(), isFalse);
      await tester.enterText(find.byType(TextField), ' 교토 ');
      await tester.pump();
      expect(on(), isTrue);
      expectOneRow(tester, [find.widgetWithText(TextButton, t.session.cancel), save]);
    });

    testWidgets('낮은 화면에서 자판이 올라와도 여정 이름 팝업이 넘치지 않고 저장이 보인다 (${locale.languageCode})', (tester) async {
      tester.view.viewInsets = const FakeViewPadding(bottom: 216);
      await open(tester, askTripName, locale: locale, width: 320, height: 390, scale: maxTextScale);
      expect(tester.takeException(), isNull);
      expect(find.widgetWithText(FilledButton, t.trip.save).hitTestable(), findsOneWidget);
    });
  }

  testWidgets('글 단추·테두리 단추·꽉 찬 단추의 높이가 같다', (tester) async {
    for (final scale in const [1.0, maxTextScale]) {
      await pump(
        tester,
        Row(children: [
          TextButton(onPressed: () {}, child: const Text('가')),
          OutlinedButton(onPressed: () {}, child: const Text('가')),
          FilledButton(onPressed: () {}, child: const Text('가')),
        ]),
        scale: scale,
      );
      final heights = {for (final type in [TextButton, OutlinedButton, FilledButton]) tester.getSize(find.byType(type)).height};
      expect(heights, hasLength(1), reason: '$scale');
    }
  });

  testWidgets('끝 묶음의 단추 사이 간격까지 넣어 한 줄에 드는지 잰다', (tester) async {
    Widget box(String key, double width) => SizedBox(key: ValueKey(key), width: width, height: 40);
    Future<void> show(double width) => pump(
          tester,
          Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: LeadTrailRow(lead: box('lead', 100), trail: Wrap(spacing: 8, children: [box('a', 60), box('b', 60)])),
            ),
          ),
        );
    double y(String key) => tester.getTopLeft(find.byKey(ValueKey(key))).dy;
    await show(228);
    expect({y('lead'), y('a'), y('b')}, hasLength(1));
    // 간격 8이 모자라면 끝 묶음이 통째로 내려간다. 끝 단추 하나만 떨어지지 않는다
    await show(224);
    expect(y('a'), greaterThan(y('lead')));
    expect(y('b'), y('a'));
  });
}
