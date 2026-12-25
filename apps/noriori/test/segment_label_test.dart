import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/widgets/nav_tile.dart' show pageGutter;
import 'package:noriori/app/widgets/pills.dart';
import 'package:noriori/features/record/controller/ride_filter.dart';
import 'package:noriori/features/record/ui/ride_query_bar.dart';
import 'package:noriori/i18n/strings.g.dart';

import 'whole_words.dart';

/// 나뉜 단추(언어·테마·통계 기준·역 목록의 현행/폐선·정렬 차례)의 칸 이름은 가장 좁은 화면과 가장 큰 글자에서도 한 줄이고 칸 테두리에 닿지
/// 않는다(「システム設/定」 방지).
void main() {
  setUpAll(loadAppFont);

  Future<void> pump(WidgetTester tester, AppLocale locale, double width, double scale, Widget child) async {
    LocaleSettings.setLocaleSync(locale);
    addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(TranslationProvider(
      child: MaterialApp(
        theme: appTheme(Brightness.light),
        locale: Locale(locale.languageCode),
        supportedLocales: AppLocaleUtils.supportedLocales,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
        home: Scaffold(body: Padding(padding: const EdgeInsets.symmetric(horizontal: pageGutter), child: child)),
      ),
    ));
    await tester.pumpAndSettle();
  }

  RenderParagraph drawn(WidgetTester tester, String label) =>
      tester.renderObject<RenderParagraph>(find.descendant(of: find.text(label), matching: find.byType(RichText)));

  /// 화면에 그려진 글자의 자리(줄어든 뒤)
  Rect ink(WidgetTester tester, String label) {
    final p = drawn(tester, label);
    final box = p.getBoxesForSelection(TextSelection(baseOffset: 0, extentOffset: label.length)).map((b) => b.toRect()).reduce((a, b) => a.expandToInclude(b));
    return MatrixUtils.transformRect(p.getTransformTo(null), box);
  }

  void oneLine(WidgetTester tester, String label) {
    final tops = drawn(tester, label).getBoxesForSelection(TextSelection(baseOffset: 0, extentOffset: label.length)).map((b) => b.top.round()).toSet();
    expect(tops, hasLength(1), reason: '「$label」이 한 줄이 아니다');
  }

  for (final locale in AppLocale.values) {
    final t = locale.buildSync();
    for (final (width, scale) in const [(320.0, maxTextScale), (320.0, 1.0), (390.0, maxTextScale)]) {
      final at = '${locale.languageCode}, $width×$scale';

      testWidgets('미는 단추: 한 줄이고 칸 안에 여백이 있고 칸마다 글자 크기가 같다 ($at)', (tester) async {
        for (final labels in [
          [t.settings.themeLight, t.settings.themeDark, t.settings.themeSystem],
          ['한국어', '日本語', 'English'],
        ]) {
          for (final selected in labels) {
            await pump(tester, locale, width, scale,
                SlidingChoice<String>(values: labels, label: (v) => v, selected: selected, onChanged: (_) {}));
            final whole = tester.getRect(find.byType(SlidingChoice<String>)).deflate(4);
            final heights = <double>[];
            for (final (i, label) in labels.indexed) {
              oneLine(tester, label);
              final cell = Rect.fromLTWH(whole.left + whole.width / labels.length * i, whole.top, whole.width / labels.length, whole.height);
              final box = ink(tester, label);
              expect(box.left - cell.left, greaterThanOrEqualTo(7.5), reason: label);
              expect(cell.right - box.right, greaterThanOrEqualTo(7.5), reason: label);
              expect(box.center.dx, closeTo(cell.center.dx, 1), reason: '$label: 가운데');
              final p = drawn(tester, label);
              heights.add(MatrixUtils.transformRect(p.getTransformTo(null), Offset.zero & const Size(10, 10)).height);
            }
            for (final h in heights) {
              expect(h, closeTo(heights.first, .01), reason: '칸마다 줄인 비율이 같다: $labels');
            }
            expect(tester.takeException(), isNull);
          }
        }
      });

      testWidgets('작은 전환 단추와 정렬 차례 단추도 한 줄이고 넘치지 않는다 ($at)', (tester) async {
        for (final labels in [
          [t.stats.current, t.stats.allTime, t.stats.year],
          [t.record.era.current, t.record.era.closed],
        ]) {
          await pump(
            tester,
            locale,
            width,
            scale,
            Row(children: [
              const Expanded(child: SizedBox()),
              PillToggle<String>(values: labels, label: (v) => v, selected: labels.last, onChanged: (_) {}),
            ]),
          );
          for (final label in labels) {
            oneLine(tester, label);
          }
          expect(tester.takeException(), isNull);
        }
        await pump(tester, locale, width, scale,
            Builder(builder: (context) => TextButton(onPressed: () => showRideSortDialog(context, const RideSort()), child: const Text('open'))));
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        final whole = tester.getRect(find.byType(SegmentedButton<bool>));
        for (final label in [t.record.descending, t.record.ascending]) {
          oneLine(tester, label);
          expect(ink(tester, label).left - whole.left, greaterThan(8), reason: label);
          expect(whole.right - ink(tester, label).right, greaterThan(8), reason: label);
        }
        expect(tester.takeException(), isNull);
      });
    }
  }
}
