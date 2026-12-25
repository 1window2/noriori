import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/bootstrap.dart';
import 'package:noriori/app/start_gate.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_store/noriori_store.dart';

// 글자 배율 상한: 시스템을 2.0으로 두어도 경로·시트·대화상자·알림·메뉴·날짜 고르기·오버레이·시작 화면이 모두 상한 안이다.

/// 화면에 그려진 글의 실제 배율. 글자 배율을 끈 글(고정 크기 숫자)은 1이다.
double _drawnScale(WidgetTester tester, Finder text) =>
    tester.widget<RichText>(find.descendant(of: text, matching: find.byType(RichText)).first).textScaler.scale(100) / 100;

void main() {
  void system(WidgetTester tester, double scale) {
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }

  test('상한은 1.2다', () => expect(maxTextScale, 1.2));

  for (final (value, shown) in const [(0.85, 0.85), (1.0, 1.0), (2.0, maxTextScale)]) {
    testWidgets('시스템 $value → $shown: 경로 위에 뜨는 모든 층이 같은 배율이다', (tester) async {
      system(tester, value);
      late BuildContext page;
      await tester.pumpWidget(MaterialApp(
        theme: appTheme(Brightness.light),
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: withOverlayStyle,
        home: Scaffold(
          body: Builder(builder: (context) {
            page = context;
            return const Text('첫 화면');
          }),
        ),
      ));
      Future<void> check(String text) async {
        await tester.pumpAndSettle();
        expect(_drawnScale(tester, find.text(text).first), closeTo(shown, 1e-9), reason: text);
      }

      await check('첫 화면');
      unawaited(showModalBottomSheet<void>(context: page, useRootNavigator: true, builder: (_) => const Text('시트')));
      await check('시트');
      Navigator.of(page).pop();
      await tester.pumpAndSettle();
      unawaited(showDialog<void>(context: page, builder: (_) => const AlertDialog(title: Text('제목'), content: Text('대화상자'))));
      await check('대화상자');
      await check('제목');
      Navigator.of(page).pop();
      await tester.pumpAndSettle();
      unawaited(showMenu<int>(context: page, position: RelativeRect.fill, items: const [PopupMenuItem(value: 1, child: Text('메뉴'))]));
      await check('메뉴');
      Navigator.of(page).pop();
      await tester.pumpAndSettle();
      final entry = OverlayEntry(builder: (_) => const Material(child: Text('오버레이')));
      Overlay.of(page, rootOverlay: true).insert(entry);
      await check('오버레이');
      entry.remove();
      await tester.pumpAndSettle();
      unawaited(showDatePicker(context: page, initialDate: DateTime(2026, 12, 22), firstDate: DateTime(2000), lastDate: DateTime(2030)));
      await tester.pumpAndSettle();
      for (final text in tester.widgetList<RichText>(find.descendant(of: find.byType(DatePickerDialog), matching: find.byType(RichText)))) {
        expect(text.textScaler.scale(100) / 100, lessThanOrEqualTo(shown > 1 ? shown : 1), reason: text.text.toPlainText());
      }
      Navigator.of(page).pop();
      await tester.pumpAndSettle();
      unawaited(Navigator.of(page).push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('다음 화면')))));
      await check('다음 화면');
      Navigator.of(page).pop();
      await tester.pumpAndSettle();
      ScaffoldMessenger.of(page).showSnackBar(const SnackBar(content: Text('알림')));
      await check('알림');
      await tester.pumpWidget(const SizedBox());
    });
  }

  group('시작·막힘·복원 화면', () {
    for (final (name, start) in <(String, Future<AppStart> Function())>[
      ('여는 중', () => Completer<AppStart>().future),
      ('앱 갱신 필요', () async => const AppStart(StartNeedsAppUpdate(99), null)),
      ('공간 부족', () async => const AppStart(StartRetryLater('full', stage: StartStage.pack, noSpace: true), null)),
      ('다시 시도', () async => const AppStart(StartRetryLater('locked', stage: StartStage.userFile), null)),
      ('복원만', () async => const AppStart(StartRestoreOnly([]), null)),
    ]) {
      testWidgets('시스템 2.0 → 상한: $name', (tester) async {
        system(tester, 2.0);
        await tester.pumpWidget(TranslationProvider(child: StartGate(start: ({bool restoring = false}) => start())));
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        final texts = tester.widgetList<RichText>(find.descendant(of: find.byType(Text), matching: find.byType(RichText))).toList();
        expect(texts, isNotEmpty);
        for (final text in texts) {
          expect(text.textScaler.scale(100) / 100, closeTo(maxTextScale, 1e-9), reason: text.text.toPlainText());
        }
      });
    }

    test('앱을 띄우는 곳은 모두 상한을 건다', () {
      final app = RegExp(r'\bMaterialApp(?:\.router)?\(');
      final cap = RegExp(r'builder: (?:withOverlayStyle|\(context, child\) => withTextScaleCap\()');
      var found = 0;
      for (final file in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
        final source = file.readAsStringSync();
        final apps = app.allMatches(source).length;
        found += apps;
        expect(cap.allMatches(source).length, apps, reason: file.path);
      }
      expect(found, greaterThan(0));
    });
  });
}
