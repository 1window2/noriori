import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/widgets/load_error.dart';
import 'package:noriori/app/widgets/text_rules.dart';
import 'package:noriori/features/data/ui/manual_match_screen.dart';
import 'package:noriori/features/record/controller/line_detail_controller.dart';
import 'package:noriori/features/record/controller/line_search_controller.dart';
import 'package:noriori/features/record/controller/trip_controller.dart';
import 'package:noriori/features/record/ui/line_detail_screen.dart';
import 'package:noriori/features/record/ui/line_search_screen.dart';
import 'package:noriori/features/record/ui/trip_screens.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import 'shown_text.dart';

/// 읽기 실패·없는 항목·릴리스 빌드 실패 자리가 빈 화면이나 예외 글 없이 조용히 보이는지 본다.
const _secret = 'boom-secret-path';

Network _emptyNetwork() => Network(
      const NetworkData(
        routes: [],
        edges: [],
        routeEdges: [],
        stops: [],
        attrs: [],
        lives: [],
        units: [],
        publicNodes: {},
        nodeGroups: {},
        operators: [],
        lineOrder: [],
      ),
    );

/// 화면의 모든 글(RichText 포함). 예외 글이 새지 않았는지 본다
List<String> _allText(WidgetTester tester) => [
      for (final widget in tester.widgetList<RichText>(find.byType(RichText))) widget.text.toPlainText(),
    ];

void _expectClean(WidgetTester tester) {
  expect(tester.takeException(), isNull);
  for (final text in _allText(tester)) {
    expect(text, isNot(contains(_secret)));
    expect(text, isNot(contains('Exception')));
    expect(text, isNot(contains('Error')));
  }
}

Widget _app(Widget child, {Brightness brightness = Brightness.light, List<Override> overrides = const []}) =>
    TranslationProvider(
      child: ProviderScope(
        overrides: overrides,
        child: MaterialApp(theme: appTheme(brightness), home: child),
      ),
    );

/// NoWidowText는 끝줄 묶기 글자를 넣어 그린다
Finder _shown(String text) => find.byWidgetPredicate((widget) => widget is NoWidowText && widget.text == text);

/// 시험마다 세 언어 × 밝기 둘을 돈다.
const _locales = [AppLocale.ko, AppLocale.en, AppLocale.ja];

void main() {
  tearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));

  group('WidgetErrorFallback', () {
    for (final brightness in Brightness.values) {
      testWidgets('앱 안 ($brightness)', (tester) async {
        await tester.pumpWidget(_app(const Scaffold(body: WidgetErrorFallback()), brightness: brightness));
        expect(find.byIcon(Icons.error_outline), findsOneWidget);
        expect(findShown(t.app.reopen), findsOneWidget);
        _expectClean(tester);
      });
    }

    testWidgets('MaterialApp·Directionality 없이 맨몸', (tester) async {
      await tester.pumpWidget(const WidgetErrorFallback());
      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(find.byType(Directionality), findsWidgets);
      _expectClean(tester);
    });

    testWidgets('40×40 칸에서도 넘치지 않는다', (tester) async {
      await tester.pumpWidget(const Directionality(
        textDirection: TextDirection.ltr,
        child: Center(child: SizedBox(width: 40, height: 40, child: WidgetErrorFallback())),
      ));
      expect(tester.getSize(find.byType(WidgetErrorFallback)), const Size(40, 40));
      _expectClean(tester);
    });

    testWidgets('ErrorWidget.builder로 걸면 빌드 실패 자리에 예외 글 없이 그린다', (tester) async {
      final previous = ErrorWidget.builder;
      // 시험 틀은 본문이 끝날 때 builder가 원래대로인지 본다. 본문 안에서 되돌린다
      ErrorWidget.builder = (details) => const WidgetErrorFallback();
      try {
        await tester.pumpWidget(_app(Scaffold(body: Builder(builder: (_) => throw StateError(_secret)))));
        expect(tester.takeException(), isA<StateError>());
        expect(find.byType(WidgetErrorFallback), findsOneWidget);
        _expectClean(tester);
      } finally {
        ErrorWidget.builder = previous;
      }
    });
  });

  group('LoadError', () {
    testWidgets('다시 시도를 누르면 onRetry가 불린다', (tester) async {
      var tapped = 0;
      await tester.pumpWidget(_app(Scaffold(body: LoadError(StateError(_secret), onRetry: () => tapped++))));
      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      final button = find.widgetWithText(TextButton, t.start.retry);
      expect(button, findsOneWidget);
      expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
      await tester.tap(button);
      expect(tapped, 1);
      // 여기서 다시 할 수 있으므로 앱을 다시 열라고 하지 않는다
      expect(findShown(t.app.loadFailed), findsOneWidget);
      expect(findShown(t.app.reopen), findsNothing);
      _expectClean(tester);
    });

    testWidgets('onRetry가 없으면 단추도 없다', (tester) async {
      await tester.pumpWidget(_app(Scaffold(body: LoadError(StateError(_secret)))));
      expect(find.byType(TextButton), findsNothing);
      _expectClean(tester);
    });

    testWidgets('missing은 안내 아이콘과 글만', (tester) async {
      await tester.pumpWidget(_app(const Scaffold(body: LoadError.missing('없음'))));
      expect(find.byIcon(Icons.info_outline), findsOneWidget);
      expect(find.byIcon(Icons.error_outline), findsNothing);
      expect(find.byType(TextButton), findsNothing);
      _expectClean(tester);
    });
  });

  for (final locale in _locales) {
    for (final brightness in Brightness.values) {
      group('${locale.languageCode} $brightness', () {
        setUp(() => LocaleSettings.setLocaleSync(locale));

        testWidgets('/trip/없는 여정: 없음 안내', (tester) async {
          await tester.pumpWidget(_app(
            const TripDetailScreen(tripId: 'nonexistent'),
            brightness: brightness,
            overrides: [tripListProvider.overrideWith((ref) => Stream.value(const <TripSummary>[]))],
          ));
          await tester.pumpAndSettle();
          expect(_shown(t.trip.missing), findsOneWidget);
          _expectClean(tester);
        });

        testWidgets('/trip 읽기 실패: 다시 시도로 다시 읽는다', (tester) async {
          var calls = 0;
          await tester.pumpWidget(_app(
            const TripDetailScreen(tripId: 'nonexistent'),
            brightness: brightness,
            overrides: [
              tripListProvider.overrideWith((ref) {
                calls++;
                return calls == 1 ? Stream.error(StateError(_secret)) : Stream.value(const <TripSummary>[]);
              }),
            ],
          ));
          await tester.pumpAndSettle();
          expect(_shown(t.app.loadFailed), findsOneWidget);
          _expectClean(tester);
          await tester.tap(find.text(t.start.retry));
          await tester.pumpAndSettle();
          expect(calls, 2);
          expect(_shown(t.trip.missing), findsOneWidget);
          _expectClean(tester);
        });

        List<Override> lineOverrides(Stream<Map<int, String?>> Function() hits) => [
              networkProvider.overrideWithValue(_emptyNetwork()),
              nameBookProvider.overrideWithValue(const NameBook(lines: {}, routes: {}, operators: {})),
              todayProvider.overrideWithValue('2026-11-02'),
              unitHitsProvider.overrideWith((ref) => hits()),
              lineStopNamesProvider.overrideWith((ref, lineId) async => const <String, String>{}),
              visitsProvider.overrideWith((ref) => Stream.value(const <VisitSummary>[])),
              alightedNodesProvider.overrideWith((ref) => Stream.value(const <String>{})),
              riddenNodesProvider.overrideWith((ref) => Stream.value(const <String>{})),
            ];

        testWidgets('/line/없는 노선: 없음 안내', (tester) async {
          await tester.pumpWidget(_app(
            const LineDetailScreen(lineId: 'nonexistent'),
            brightness: brightness,
            overrides: lineOverrides(() => Stream.value(const <int, String?>{})),
          ));
          await tester.pumpAndSettle();
          expect(_shown(t.lineDetail.missing), findsOneWidget);
          _expectClean(tester);
        });

        testWidgets('/line 읽기 실패: 삼키지 않고 다시 시도', (tester) async {
          var calls = 0;
          await tester.pumpWidget(_app(
            const LineDetailScreen(lineId: 'nonexistent'),
            brightness: brightness,
            overrides: lineOverrides(() {
              calls++;
              return calls == 1 ? Stream.error(StateError(_secret)) : Stream.value(const <int, String?>{});
            }),
          ));
          await tester.pumpAndSettle();
          expect(_shown(t.app.loadFailed), findsOneWidget);
          _expectClean(tester);
          await tester.tap(find.text(t.start.retry));
          await tester.pumpAndSettle();
          expect(calls, 2);
          expect(_shown(t.lineDetail.missing), findsOneWidget);
          _expectClean(tester);
        });

        testWidgets('수동 맞추기: 가져오기 상태가 없으면 없음 안내', (tester) async {
          await tester.pumpWidget(_app(const ManualMatchScreen(index: 3), brightness: brightness));
          await tester.pumpAndSettle();
          expect(_shown(t.importing.manualMissing), findsOneWidget);
          _expectClean(tester);
        });

        testWidgets('검색 실패: 예외 글 대신 안내와 다시 시도', (tester) async {
          var calls = 0;
          await tester.pumpWidget(_app(
            const LineSearchScreen(),
            brightness: brightness,
            overrides: [
              lineSearchProvider.overrideWith((ref, text) async {
                calls++;
                if (calls == 1) throw StateError(_secret);
                return const <SearchRow>[];
              }),
            ],
          ));
          await tester.pump();
          await tester.enterText(find.byType(TextField), 'abc');
          await tester.pumpAndSettle();
          expect(_shown(t.app.loadFailed), findsOneWidget);
          _expectClean(tester);
          await tester.tap(find.text(t.start.retry));
          await tester.pumpAndSettle();
          expect(calls, 2);
          expect(findShown(t.search.none), findsOneWidget);
          _expectClean(tester);
        });
      });
    }
  }
}
