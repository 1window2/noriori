import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/bootstrap.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/features/record/controller/browse_controller.dart';
import 'package:noriori/features/record/ui/continue_sheet.dart';
import 'package:noriori/features/record/ui/line_tile.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart' show BrowseLine, LineStrip, Score, StripSegment;
import 'package:noriori_store/noriori_store.dart' show NameBook;

import 'shown_text.dart';

/// 콜드 스타트의 첫 화면 언어와 이어서 타기 시트의 첫 그림 (13회차).
void main() {
  group('언어 거울 파일', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('noriori-language'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('없으면 null이고, 쓴 언어를 읽으며, 모르는 값은 null이다', () async {
      expect(await readLanguageMirror(dir), isNull);
      await writeLanguageMirror(AppLocale.ja, dir);
      expect(await readLanguageMirror(dir), AppLocale.ja);
      File('${dir.path}/language').writeAsStringSync('xx\n');
      expect(await readLanguageMirror(dir), isNull);
    });

    test('시작할 때 DB의 언어와 다르면 맞춘다', () async {
      await writeLanguageMirror(AppLocale.en, dir);
      await syncLanguageMirror(dir, AppLocale.ko);
      expect(await readLanguageMirror(dir), AppLocale.ko);
      final stamp = File('${dir.path}/language').lastModifiedSync();
      await syncLanguageMirror(dir, AppLocale.ko);
      expect(File('${dir.path}/language').lastModifiedSync(), stamp);
    });
  });

  group('이어서 타기 시트', () {
    late ValueNotifier<double> height;

    // 시험 기본 글꼴은 글자마다 1em이라 실기기보다 넓다. 앱 글꼴(Pretendard)을 실어 큰 글자 넘침을 실기기 폭으로 본다
    setUpAll(() async {
      final loader = FontLoader(appFontFamily);
      for (final weight in const ['Regular', 'Medium', 'Bold']) {
        loader.addFont(File('assets/fonts/Pretendard-$weight.otf').readAsBytes().then((bytes) => ByteData.sublistView(bytes)));
      }
      await loader.load();
    });

    Future<void> pump(
      WidgetTester tester,
      Future<List<LineRow>> Function() rows, {
      Size size = const Size(1170, 2532),
      double ratio = 3,
      double scale = 1.0,
      AppLocale locale = AppLocale.ko,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = ratio;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      LocaleSettings.setLocaleSync(locale);
      addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
      height = ValueNotifier(continueSheetHeight);
      addTearDown(height.dispose);
      await tester.pumpWidget(
        TranslationProvider(
          child: ProviderScope(
            overrides: [
              continueRowsProvider.overrideWith((ref) => rows()),
              nameBookProvider.overrideWithValue(const NameBook(lines: {}, routes: {}, operators: {})),
              unmappedLinesProvider.overrideWith((ref) async => const <String>{}),
            ],
            child: MaterialApp(
              theme: appTheme(Brightness.light),
              locale: Locale(locale.languageCode),
              supportedLocales: AppLocaleUtils.supportedLocales,
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              home: Scaffold(body: Stack(fit: StackFit.expand, children: [ContinueSheet(height: height)])),
            ),
          ),
        ),
      );
    }

    /// 화면에 보이는 패널(둥근 바탕)의 영역
    Rect panel(WidgetTester tester) => tester.getRect(
          find.descendant(
            of: find.byType(ContinueSheet),
            matching: find.byWidgetPredicate((widget) => widget is DecoratedBox && widget.decoration is BoxDecoration && (widget.decoration as BoxDecoration).borderRadius != null && (widget.decoration as BoxDecoration).boxShadow != null),
          ).first,
        );

    List<LineRow> rowsOf(int count) => [
          for (var i = 0; i < count; i++)
            LineRow(
              line: BrowseLine(lineId: 'l$i', score: const Score(numMeters: 1000, denMeters: 4000, numUnits: 1, denUnits: 2)),
              strip: const LineStrip(totalMeters: 4000, segments: [StripSegment(0, 1000)]),
              startName: '처음역',
              endName: '끝역',
            ),
        ];

    bool shown(WidgetTester tester) {
      final hint = find.text('첫 탑승 기록');
      if (hint.evaluate().isEmpty) return false;
      final hidden = find.ancestor(of: hint, matching: find.byWidgetPredicate((widget) => widget is Visibility && !widget.visible));
      return hidden.evaluate().isEmpty;
    }

    testWidgets('읽는 동안은 「첫 탑승 기록」 안내를 보이지 않고 같은 높이 자리만 둔다', (tester) async {
      final rows = Completer<List<LineRow>>();
      await pump(tester, () => rows.future);
      await tester.pump();
      expect(shown(tester), isFalse);
      final hint = find.text('첫 탑승 기록', skipOffstage: false);
      expect(hint, findsOneWidget, reason: '자리는 안내와 같은 높이다');
      await tester.pump();
      final waiting = panel(tester);
      final reported = height.value;
      rows.complete(const []);
      await tester.pumpAndSettle();
      expect(shown(tester), isTrue);
      // 잰 패널 높이와 지도에 알린 높이 모두 읽기 전후로 같다(깜빡임 없음)
      expect(panel(tester), waiting);
      expect(height.value, reported);
      expect(height.value, closeTo(waiting.height, 0.5));
    });

    // 13회차 실기기: 기록이 없거나 적어도 위로 끌면 빈 판이 펼쳐지고, 접힌 패널 아래에 빈자리가 컸다
    testWidgets('기록 0건: 고정 패널이고 끌어도 높이가 그대로다. 안내 아래 여백은 12다', (tester) async {
      await pump(tester, () async => const []);
      await tester.pumpAndSettle();
      expect(find.byType(DraggableScrollableSheet), findsNothing);
      expect(find.bySemanticsLabel(AppLocale.ko.buildSync().map.sheetHandle), findsNothing);
      final before = panel(tester);
      expect(before.bottom, closeTo(2532 / 3, 0.5));
      final hint = tester.getRect(findShown(AppLocale.ko.buildSync().map.firstRideHint));
      expect(before.bottom - hint.bottom, closeTo(12, 2));
      expect(height.value, closeTo(before.height, 0.5));
      await tester.drag(find.text('이어서 타기'), const Offset(0, -500));
      await tester.pumpAndSettle();
      expect(panel(tester), before);
    });

    testWidgets('기록 2건: 가로 카드만 보이는 고정 패널이고 끌어도 높이가 그대로다', (tester) async {
      await pump(tester, () async => rowsOf(2));
      await tester.pumpAndSettle();
      expect(find.byType(DraggableScrollableSheet), findsNothing);
      final before = panel(tester);
      expect(height.value, closeTo(before.height, 0.5));
      await tester.drag(find.text('이어서 타기'), const Offset(0, -500));
      await tester.pumpAndSettle();
      expect(panel(tester), before);
      expect(find.byType(LineTile), findsNothing);
    });

    testWidgets('기록 5건: 끌어 올려 펼치되 펼친 높이는 목록 내용을 넘지 않는다', (tester) async {
      await pump(tester, () async => rowsOf(5));
      await tester.pumpAndSettle();
      expect(find.byType(DraggableScrollableSheet), findsOneWidget);
      final collapsed = panel(tester);
      expect(height.value, closeTo(collapsed.height, 1));
      await tester.drag(find.text('이어서 타기'), const Offset(0, -800));
      await tester.pumpAndSettle();
      final open = panel(tester);
      expect(open.height, greaterThan(collapsed.height));
      expect(find.byType(LineTile), findsNWidgets(5));
      // 내용 아래 빈자리가 없다: 마지막 줄이 패널 바닥에 닿거나 넘는다
      final last = tester.getRect(find.byType(LineTile).last);
      expect(last.bottom, greaterThanOrEqualTo(open.bottom - 1));
      // 접힌 높이는 펼쳐도 그대로 알린다
      expect(height.value, closeTo(collapsed.height, 1));
    });

    for (final locale in AppLocale.values) {
      for (final count in const [0, 2, 5]) {
        testWidgets('가장 큰 글자 ${locale.languageCode} 기록 $count건: 넘침 없음', (tester) async {
          await pump(tester, () async => rowsOf(count), size: const Size(360, 740), ratio: 1, scale: maxTextScale, locale: locale);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          // 지도에 알린 높이는 접힌 패널의 실제 높이다
          expect(height.value, closeTo(panel(tester).height, 1));
          if (count >= continueSheetDragMin) {
            await tester.drag(find.text(locale.buildSync().map.continueTitle), const Offset(0, -500));
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
          }
        });
      }
    }

    testWidgets('읽은 기록이 비었을 때만 안내를 보인다', (tester) async {
      await pump(tester, () async => const []);
      await tester.pumpAndSettle();
      expect(shown(tester), isTrue);
    });
  });
}
