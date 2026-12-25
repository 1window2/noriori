import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/bootstrap.dart';
import 'package:noriori/app/start_gate.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/features/data/ui/blocked_start_screen.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_store/noriori_store.dart';

import 'shown_text.dart';

// 막힌 시작 화면 (9회차 점검 B06). 세 언어, 좁은 폭(320), 가장 큰 글자로 넘침까지 본다.

const _raw = "SqliteException(1): while preparing statement, no such column: valid_from_lo, SQL logic error (code 1)\n"
    '  Causing statement: SELECT * FROM master.edge_life, parameters: /data/user/0/app/files/datasets/2026-12-04.4/master.sqlite';

Future<void> _pump(WidgetTester tester, AppLocale locale, Widget home) async {
  tester.view.physicalSize = const Size(320, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  LocaleSettings.setLocaleSync(locale);
  await tester.pumpWidget(
    TranslationProvider(
      child: MaterialApp(
        theme: appTheme(Brightness.light),
        locale: Locale(locale.languageCode),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(maxTextScale)),
          child: child!,
        ),
        home: home,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    LocaleSettings.setLocaleSync(AppLocale.ko);
    addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
  });

  test('분류 코드는 시작 단계마다 다르고 분류 못 한 예외는 S9다', () {
    final codes = [for (final stage in StartStage.values) startCode(stage), startCode(null)];
    expect(codes, ['S1', 'S2', 'S3', 'S4', 'S9', 'S9']);
    expect(startCode(StartStage.unclassified), 'S9');
  });

  test('세 언어 문구', () {
    expect(AppLocale.ko.buildSync().start.details, '자세히');
    expect(AppLocale.en.buildSync().start.details, 'Details');
    expect(AppLocale.ja.buildSync().start.details, '詳細');
    expect(AppLocale.ko.buildSync().start.errorCode(code: 'S9'), '코드 S9');
    expect(AppLocale.en.buildSync().start.errorCode(code: 'S9'), 'Code S9');
    expect(AppLocale.ja.buildSync().start.errorCode(code: 'S9'), 'コード S9');
  });

  for (final locale in AppLocale.values) {
    final code = locale.languageCode;

    testWidgets('분류 못 한 시작 예외: 원문은 접혀 있고 「자세히」를 눌러야 보인다 ($code)', (tester) async {
      final start = locale.buildSync().start;
      var retried = 0;
      await _pump(tester, locale, BlockedStartScreen.retry(reason: _raw, code: startCode(null), onAction: () => retried++));
      expect(findShown(start.retryTitle), findsOneWidget);
      expect(findShown(start.retryBody), findsOneWidget);
      expect(findShown(start.retryHint), findsOneWidget);
      expect(find.textContaining('SqliteException'), findsNothing, reason: '예외 원문은 본문에 없다');
      expect(find.textContaining('S9'), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.ensureVisible(find.widgetWithText(FilledButton, start.retry));
      await tester.tap(find.widgetWithText(FilledButton, start.retry));
      expect(retried, 1);

      final details = find.widgetWithText(TextButton, start.details);
      await tester.ensureVisible(details);
      await tester.pumpAndSettle();
      expect(tester.getSemantics(find.bySemanticsLabel(start.details)).flagsCollection.isExpanded.toBoolOrNull(), isFalse);
      await tester.tap(details);
      await tester.pumpAndSettle();
      expect(find.textContaining(start.errorCode(code: 'S9')), findsOneWidget);
      expect(find.textContaining('SqliteException'), findsOneWidget);
      expect(tester.getSemantics(find.bySemanticsLabel(start.details)).flagsCollection.isExpanded.toBoolOrNull(), isTrue);
      expect(tester.takeException(), isNull);
      // 편 뒤에도 단추에 닿는다
      await tester.ensureVisible(find.widgetWithText(FilledButton, start.retry));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(FilledButton, start.retry).hitTestable(), findsOneWidget);

      await tester.ensureVisible(details);
      await tester.pumpAndSettle();
      await tester.tap(details);
      await tester.pumpAndSettle();
      expect(find.textContaining('SqliteException'), findsNothing);
    });

    testWidgets('공간 부족과 단계가 있는 실패도 원문을 접어 둔다 ($code)', (tester) async {
      final start = locale.buildSync().start;
      await _pump(
        tester,
        locale,
        BlockedStartScreen.noSpace(reason: 'FileSystemException: ENOSPC ' * 20, code: startCode(StartStage.pack), onAction: () {}),
      );
      expect(findShown(start.noSpaceTitle), findsOneWidget);
      expect(findShown(start.retryHint), findsNothing, reason: '공간 부족은 할 일이 본문에 있다');
      expect(find.textContaining('ENOSPC'), findsNothing);
      await tester.ensureVisible(find.widgetWithText(TextButton, start.details));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, start.details));
      await tester.pumpAndSettle();
      expect(find.textContaining(start.errorCode(code: 'S3')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('앱 갱신과 복원 전용 화면에는 「자세히」가 없다', (tester) async {
    await _pump(tester, AppLocale.ko, const BlockedStartScreen.update());
    expect(find.text('자세히'), findsNothing);
    await _pump(tester, AppLocale.ko, BlockedStartScreen.restoreOnly(onAction: () {}));
    expect(find.text('자세히'), findsNothing);
  });

  testWidgets('시작이 예외로 끝나면 번역된 안내와 접힌 원문이 뜬다', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var calls = 0;
    await tester.pumpWidget(
      TranslationProvider(
        child: StartGate(
          start: ({bool restoring = false}) async {
            calls++;
            throw const FormatException('팩의 꼴이 다르다: edge_life');
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(findShown('기록 열기 실패'), findsOneWidget);
    expect(find.textContaining('FormatException'), findsNothing);
    await tester.tap(find.text('자세히'));
    await tester.pumpAndSettle();
    expect(find.textContaining('코드 S9'), findsOneWidget);
    expect(find.textContaining('edge_life'), findsOneWidget);
    await tester.tap(find.text('다시 시도'));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.textContaining('edge_life'), findsNothing, reason: '다시 시도하면 접힌 채로 돌아온다');
  });

  testWidgets('단계가 있는 실패는 그 단계의 코드를 보인다', (tester) async {
    await tester.pumpWidget(
      TranslationProvider(
        child: StartGate(
          start: ({bool restoring = false}) async =>
              const AppStart(StartRetryLater('database is locked', stage: StartStage.userFile), null),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('database is locked'), findsNothing);
    await tester.tap(find.text('자세히'));
    await tester.pumpAndSettle();
    expect(find.textContaining('코드 S1'), findsOneWidget);
    expect(find.textContaining('database is locked'), findsOneWidget);
  });
}
