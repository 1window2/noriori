import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/router.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/widgets/notice_snack.dart';
import 'package:noriori/i18n/strings.g.dart';

import 'shown_text.dart';

// 시트나 대화상자가 열리면 앞 동작의 알림이 걷힌다 (DESIGN §8.2 되돌리기). 실제 라우터의 탭 안에서 본다.

class _Opener extends StatelessWidget {
  const _Opener();

  @override
  Widget build(BuildContext context) {
    Widget body(String name) => SizedBox(
          height: 200,
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () => showNotice(ScaffoldMessenger.of(context), '창의 알림'),
              child: Text('$name 안'),
            ),
          ),
        );
    // 알림만큼 비켜서는 창
    Widget roomy(String name) => NoticeInset(
        builder: (context, inset, keep) => Padding(padding: EdgeInsets.only(bottom: inset), child: SizedBox(height: 100, child: Text('$name 안'))));
    return Scaffold(
      body: SafeArea(
        child: Wrap(
          children: [
            TextButton(
              onPressed: () => showNotice(ScaffoldMessenger.of(context), '앞 동작', action: SnackBarAction(label: '되돌리기', onPressed: () {})),
              child: const Text('알림'),
            ),
            for (final root in [false, true]) ...[
              TextButton(
                onPressed: () => showModalBottomSheet<void>(context: context, useRootNavigator: root, builder: (_) => body('시트')),
                child: Text('시트 $root'),
              ),
              TextButton(
                onPressed: () => showDialog<void>(context: context, useRootNavigator: root, builder: (_) => Dialog(child: body('창'))),
                child: Text('창 $root'),
              ),
              TextButton(
                onPressed: () => showGeneralDialog<void>(
                    context: context, useRootNavigator: root, pageBuilder: (_, _, _) => Center(child: Material(child: body('카드')))),
                child: Text('카드 $root'),
              ),
            ],
            for (final root in [false, true]) ...[
              TextButton(
                onPressed: () => showModalBottomSheet<void>(context: context, useRootNavigator: root, builder: (_) => roomy('비킴 시트')),
                child: Text('비킴 시트 $root'),
              ),
              TextButton(
                onPressed: () => showGeneralDialog<void>(
                    context: context, useRootNavigator: root, pageBuilder: (_, _, _) => Center(child: Material(child: roomy('비킴 카드')))),
                child: Text('비킴 카드 $root'),
              ),
            ],
            PopupMenuButton<int>(itemBuilder: (_) => const [PopupMenuItem(value: 1, child: Text('항목'))], child: const Text('메뉴')),
          ],
        ),
      ),
    );
  }
}

Future<void> _start(WidgetTester tester) async {
  await tester.pumpWidget(
    TranslationProvider(
      child: ProviderScope(
        overrides: [
          editionProvider.overrideWithValue('2026-11-02'),
          packFactsProvider.overrideWith((ref) async => const PackFacts(stations: 1, lines: 1)),
        ],
        child: MaterialApp.router(theme: appTheme(Brightness.light), routerConfig: buildRouter(map: const _Opener())),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final root in [false, true]) {
    for (final kind in ['시트', '창', '카드']) {
      testWidgets('$kind(뿌리 내비게이터 $root)를 열면 떠 있던 알림이 걷히고, 연 뒤의 알림은 보인다', (tester) async {
        await _start(tester);
        await tester.tap(find.text('알림'));
        await tester.pumpAndSettle();
        expect(findShown('앞 동작'), findsOneWidget);
        await tester.tap(find.text('$kind $root'));
        await tester.pumpAndSettle();
        expect(find.byType(SnackBar), findsNothing);
        await tester.tap(find.text('$kind 안'));
        await tester.pumpAndSettle();
        expect(findShown('창의 알림'), findsWidgets);
        await tester.pumpWidget(const SizedBox());
      });
    }
  }

  for (final root in [false, true]) {
    for (final kind in ['비킴 시트', '비킴 카드']) {
      testWidgets('$kind(뿌리 내비게이터 $root)는 알림만큼 비켜서므로 떠 있던 알림이 남는다', (tester) async {
        await _start(tester);
        await tester.tap(find.text('알림'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('$kind $root'));
        await tester.pumpAndSettle();
        expect(find.text('$kind 안'), findsOneWidget);
        expect(findShown('앞 동작'), findsOneWidget);
        expect(find.text('되돌리기'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      });
    }
  }

  testWidgets('창을 여는 바로 그때 띄운 새 알림은 걷지 않는다', (tester) async {
    await _start(tester);
    await tester.tap(find.text('알림'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('시트 false'));
    showNotice(ScaffoldMessenger.of(tester.element(find.text('알림'))), '새 알림');
    await tester.pumpAndSettle();
    expect(findShown('앞 동작'), findsNothing);
    expect(findShown('새 알림'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('제 알림 자리를 가진 화면이 알림이 뜬 채 닫히면 다음 알림 때 그 자리를 잊는다', (tester) async {
    Widget place(Key key) => MaterialApp(key: key, home: const Scaffold(body: Text('자리')));
    for (var i = 0; i < 3; i++) {
      await tester.pumpWidget(place(ValueKey(i)));
      showNotice(ScaffoldMessenger.of(tester.element(find.text('자리'))), '알림 $i');
      await tester.pump();
      expect(noticedPlaces, 1);
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('작은 메뉴는 알림을 걷지 않는다', (tester) async {
    await _start(tester);
    await tester.tap(find.text('알림'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('메뉴'));
    await tester.pumpAndSettle();
    expect(findShown('앞 동작'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
