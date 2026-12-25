import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/widgets/pills.dart';
import 'package:noriori/app/widgets/text_rules.dart';
import 'package:noriori/features/record/controller/browse_controller.dart';
import 'package:noriori/features/record/ui/line_tile.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';

// 13회차 실기기(iPhone 15 Pro Max) 고침: 기록 탭 밑줄 탭이 왼쪽에 몰리던 것, 노선 줄 끝 역 이름이 오른쪽 끝에 붙지 않던 것,
// 굵은 텍스트 설정에서 잰 폭이 그린 글보다 좁던 것.

Future<void> _pump(
  WidgetTester tester,
  AppLocale locale,
  Widget child, {
  double width = 360,
  double scale = 1.0,
  bool bold = false,
}) async {
  tester.view.physicalSize = Size(width, 800);
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  if (bold) {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(boldText: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }
  LocaleSettings.setLocaleSync(locale);
  addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [unmappedLinesProvider.overrideWith((ref) async => const <String>{})],
      child: TranslationProvider(
        child: MaterialApp(
          theme: appTheme(Brightness.light),
          locale: Locale(locale.languageCode),
          supportedLocales: AppLocaleUtils.supportedLocales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Scaffold(body: Column(children: [child])),
        ),
      ),
    ),
  );
  await tester.pump();
}

String _viewLabel(AppLocale locale, RecordView view) {
  final t = locale.buildSync().record.view;
  return switch (view) {
    RecordView.lines => t.lines,
    RecordView.rides => t.rides,
    RecordView.trips => t.trips,
    RecordView.visits => t.visits,
  };
}

Widget _tabs(AppLocale locale, [RecordView selected = RecordView.lines]) => UnderlineTabs<RecordView>(
      values: RecordView.values,
      label: (value) => _viewLabel(locale, value),
      selected: selected,
      onChanged: (_) {},
    );

LineRow _row(String start, String end) => LineRow(
      line: const BrowseLine(lineId: 'L', score: Score(numMeters: 0, denMeters: 443800, numUnits: 0, denUnits: 10)),
      strip: const LineStrip(totalMeters: 443800, segments: []),
      startName: start,
      endName: end,
    );

void main() {
  // 시험 기본 글꼴은 글자마다 1em이라 실기기보다 넓다. 앱 글꼴(Pretendard)을 실어 한국어·영어 폭을 실기기와 같게 잰다
  setUpAll(() async {
    final loader = FontLoader(appFontFamily);
    for (final weight in const ['Regular', 'Medium', 'Bold']) {
      loader.addFont(File('assets/fonts/Pretendard-$weight.otf').readAsBytes().then((bytes) => ByteData.sublistView(bytes)));
    }
    await loader.load();
  });

  group('기록 탭 밑줄 탭은 전체 폭을 쓴다', () {
    for (final locale in AppLocale.values) {
      for (final (width, scale) in const [(360.0, 1.0), (360.0, maxTextScale), (430.0, 1.0), (240.0, maxTextScale)]) {
        testWidgets('${locale.languageCode} $width × $scale: 넘침 없음, 마지막 탭이 오른쪽 여백까지 닿는다', (tester) async {
          await _pump(tester, locale, _tabs(locale), width: width, scale: scale);
          expect(tester.takeException(), isNull);
          final cells = [
            for (final view in RecordView.values) tester.getRect(find.ancestor(of: find.text(_viewLabel(locale, view)), matching: find.byType(Container)).first),
          ];
          final scrolls = find.descendant(of: find.byType(UnderlineTabs<RecordView>), matching: find.byType(SingleChildScrollView));
          if (scrolls.evaluate().isEmpty) {
            // 스크롤 없이 나눈 칸: 첫 칸은 왼쪽 여백에서, 마지막 칸은 오른쪽 여백에서 끝난다
            expect(cells.first.left, closeTo(UnderlineTabs.side, 1));
            expect(cells.last.right, closeTo(width - UnderlineTabs.side, 1));
          } else {
            // 글 폭 합이 화면보다 넓을 때만 넘긴다
            expect(width, lessThan(360), reason: '360부터는 가장 큰 글자에서도 스크롤 없이 들어가야 한다');
          }
          // 탭 글은 잘리지 않는다
          for (final view in RecordView.values) {
            final paragraph = tester.renderObject<RenderParagraph>(find.descendant(of: find.text(_viewLabel(locale, view)), matching: find.byType(RichText)).first);
            expect(paragraph.size.width, greaterThanOrEqualTo(paragraph.getMaxIntrinsicWidth(double.infinity) - 0.5), reason: view.name);
          }
          // 누르는 칸은 48 이상이다
          for (final cell in cells) {
            expect(cell.height, greaterThanOrEqualTo(48));
          }
        });
      }

      testWidgets('${locale.languageCode} 보통 글자에서는 네 칸 폭이 같다', (tester) async {
        for (final width in const [360.0, 430.0]) {
          await _pump(tester, locale, _tabs(locale, RecordView.visits), width: width);
          final widths = [
            for (final view in RecordView.values) tester.getSize(find.ancestor(of: find.text(_viewLabel(locale, view)), matching: find.byType(Container)).first).width,
          ];
          for (final w in widths) {
            expect(w, closeTo(widths.first, 1), reason: '$width $widths');
          }
          expect(widths.first, closeTo((width - UnderlineTabs.side * 2) / 4, 1));
          // 글은 칸 가운데다
          final label = tester.getRect(find.text(_viewLabel(locale, RecordView.lines)));
          final cell = tester.getRect(find.ancestor(of: find.text(_viewLabel(locale, RecordView.lines)), matching: find.byType(Container)).first);
          expect(label.center.dx, closeTo(cell.center.dx, 1));
        }
      });
    }

    testWidgets('굵은 텍스트 설정이면 폭을 굵은 글꼴로 잰다', (tester) async {
      await _pump(tester, AppLocale.en, Builder(builder: (context) {
        expect(drawnStyle(context, const TextStyle(fontSize: 12))?.fontWeight, FontWeight.bold);
        return const SizedBox();
      }), bold: true);
      tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
      await _pump(tester, AppLocale.en, Builder(builder: (context) {
        expect(drawnStyle(context, const TextStyle(fontSize: 12))?.fontWeight, isNull);
        return const SizedBox();
      }));
    });
  });

  group('노선 줄 끝 역 이름은 타일 오른쪽 끝에 붙는다', () {
    for (final locale in AppLocale.values) {
      for (final (start, end) in const [('A', 'B'), ('滝川', '根室'), ('Takikawa-Shimo-Higashi-Kita', 'Nemuro-Nishi-Kaigan-Higashi-Guchi-Mae')]) {
        testWidgets('${locale.languageCode} $start — $end', (tester) async {
          await _pump(tester, locale, LineTile(row: _row(start, end), title: '根室本線', onTap: () {}));
          expect(tester.takeException(), isNull);
          final tile = tester.getRect(find.byType(LineTile));
          // 타일 내용 오른쪽 끝(좌우 여백 24)
          final contentRight = tile.right - 24;
          final endText = find.text(end);
          final paragraph = tester.renderObject<RenderParagraph>(find.descendant(of: endText, matching: find.byType(RichText)));
          // 그린 글의 오른쪽 끝: 칸 오른쪽에서 글 폭만큼
          final box = tester.getRect(endText);
          expect(box.right, closeTo(contentRight, 1));
          final lines = paragraph.getBoxesForSelection(TextSelection(baseOffset: 0, extentOffset: paragraph.text.toPlainText().length));
          final drawnRight = box.left + lines.map((b) => b.right).fold(0.0, (a, b) => a > b ? a : b);
          expect(drawnRight, closeTo(contentRight, 1), reason: '끝 이름 글이 칸 오른쪽 끝에 붙는다');
          // 시작 이름은 왼쪽 끝이다
          expect(tester.getRect(find.text(start)).left, closeTo(tile.left + 24, 1));
        });
      }
    }
  });
}
