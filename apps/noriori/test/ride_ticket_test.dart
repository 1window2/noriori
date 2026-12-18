import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/features/record/controller/record_session_controller.dart' show RideTicketData;
import 'package:noriori/features/record/ui/ride_ticket.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';

const _ticket = RideTicketData(lineName: '선', fromName: '가', toName: '나', meters: 1200, dateInput: '2026-11-03');

/// 승차권 닫기·자동 닫힘·읽기 영역 (DESIGN §8.0, 13회차).
void main() {
  late GoRouter router;
  var undo = 0;
  var under = 0;

  /// /save에서 「저장」을 누르면 기록 화면처럼 승차권을 띄우고 곧바로 /home으로 간다.
  Future<void> pump(WidgetTester tester, {bool accessible = false}) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(dismissRideTicket);
    undo = 0;
    under = 0;
    router = GoRouter(
      initialLocation: '/save',
      routes: [
        GoRoute(
          path: '/save',
          builder: (context, state) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () {
                  showRideTicket(context, _ticket, onUndo: () => undo++);
                  router.go('/home');
                },
                child: const Text('저장'),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/home',
          builder: (context, state) => Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: TextButton(onPressed: () => under++, child: const Text('아래 단추')),
            ),
          ),
        ),
        GoRoute(path: '/other', builder: (context, state) => const Scaffold(body: Text('다른 화면'))),
      ],
    );
    watchRideTicketRoutes(router);
    await tester.pumpWidget(
      TranslationProvider(
        child: MediaQuery(
          data: MediaQueryData(size: const Size(400, 800), accessibleNavigation: accessible),
          child: MaterialApp.router(theme: appTheme(Brightness.light), routerConfig: router),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    if (router.routerDelegate.currentConfiguration.uri.path != '/save') {
      router.go('/save');
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
  }

  testWidgets('닫기 단추(✕)는 늘 보이고 48dp이며 누르면 바로 닫는다', (tester) async {
    await pump(tester, accessible: true);
    await save(tester);
    expect(find.text('乗車'), findsOneWidget, reason: '저장 직후의 화면 이동으로는 닫지 않는다');
    final close = find.byTooltip('닫기');
    expect(close, findsOneWidget);
    expect(tester.getSize(close).width, greaterThanOrEqualTo(48));
    expect(tester.getSize(close).height, greaterThanOrEqualTo(48));
    await tester.tap(close);
    await tester.pumpAndSettle();
    expect(find.text('乗車'), findsNothing);
    expect(undo, 0);
  });

  testWidgets('화면 읽기로 자동으로 닫히지 않아도 화면 경로가 바뀌면 닫는다', (tester) async {
    await pump(tester, accessible: true);
    await save(tester);
    await tester.pump(const Duration(seconds: 10));
    expect(find.text('乗車'), findsOneWidget, reason: '화면 읽기를 쓰면 5초 타이머를 걸지 않는다');
    router.go('/other');
    await tester.pumpAndSettle();
    expect(find.text('乗車'), findsNothing);
  });

  testWidgets('다음 저장이 오면 앞 표를 닫고 새 표 한 장만 남는다', (tester) async {
    await pump(tester, accessible: true);
    await save(tester);
    await save(tester);
    expect(find.text('乗車'), findsOneWidget);
  });

  testWidgets('표는 읽기 알림 영역이고 카드 밖 화면을 덮지 않는다', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester, accessible: true);
    await save(tester);
    final node = tester.getSemantics(find.text('乗車'));
    SemanticsNode? live = node;
    while (live != null && !live.getSemanticsData().flagsCollection.isLiveRegion) {
      live = live.parent;
    }
    expect(live, isNotNull, reason: '표가 뜨면 화면 읽기가 알린다');
    final rect = live!.transform == null ? live.rect : MatrixUtils.transformRect(live.transform!, live.rect);
    expect(rect.height, lessThan(300));
    // 표 아래 화면은 그대로 누를 수 있다
    await tester.tap(find.text('아래 단추'));
    expect(under, 1);
    expect(find.text('乗車'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('폐지 구간만 처음 탄 기록은 역대 표식을 달고, 반올림으로 같아 보이면 km를 덧붙인다', (tester) async {
    await tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(
          theme: appTheme(Brightness.light),
          home: Scaffold(
            body: Column(
              children: [
                RideTicket(
                  data: const RideTicketData(
                    lineName: '선',
                    fromName: '가',
                    toName: '나',
                    meters: 300,
                    dateInput: null,
                    before: Score(numMeters: 0, denMeters: 600, numUnits: 0, denUnits: 2),
                    after: Score(numMeters: 300, denMeters: 600, numUnits: 1, denUnits: 2),
                    newMeters: 300,
                    allTime: true,
                  ),
                  onUndo: () {},
                ),
                RideTicket(
                  data: const RideTicketData(
                    lineName: '선',
                    fromName: '다',
                    toName: '라',
                    meters: 50000,
                    dateInput: null,
                    before: Score(numMeters: 123400000, denMeters: 1000000000, numUnits: 1, denUnits: 9),
                    after: Score(numMeters: 123450000, denMeters: 1000000000, numUnits: 2, denUnits: 9),
                    newMeters: 50000,
                  ),
                  onUndo: () {},
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('역대'), findsOneWidget);
    expect(find.text('0% → 50.0%'), findsOneWidget);
    expect(find.text('12.3% · +50.0 km'), findsOneWidget);
  });
}
