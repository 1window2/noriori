import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/bootstrap.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/features/record/controller/browse_controller.dart';
import 'package:noriori/features/record/ui/continue_sheet.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_store/noriori_store.dart' show NameBook;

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
    Future<void> pump(WidgetTester tester, Future<List<LineRow>> Function() rows) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        TranslationProvider(
          child: ProviderScope(
            overrides: [
              continueRowsProvider.overrideWith((ref) => rows()),
              nameBookProvider.overrideWithValue(const NameBook(lines: {}, routes: {}, operators: {})),
            ],
            child: MaterialApp(
              theme: appTheme(Brightness.light),
              home: const Scaffold(body: Stack(fit: StackFit.expand, children: [ContinueSheet()])),
            ),
          ),
        ),
      );
    }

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
      final waiting = tester.getSize(find.byType(ContinueSheet));
      rows.complete(const []);
      await tester.pumpAndSettle();
      expect(shown(tester), isTrue);
      expect(tester.getSize(find.byType(ContinueSheet)), waiting);
    });

    testWidgets('읽은 기록이 비었을 때만 안내를 보인다', (tester) async {
      await pump(tester, () async => const []);
      await tester.pumpAndSettle();
      expect(shown(tester), isTrue);
    });
  });
}
