import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/features/record/controller/record_session_controller.dart';
import 'package:noriori/features/record/controller/service_session_controller.dart';
import 'package:noriori/features/record/ui/line_detail_screen.dart';
import 'package:noriori/features/record/ui/map_sheets.dart';
import 'package:noriori/features/record/ui/record_session_screen.dart';
import 'package:noriori/features/record/ui/ride_ticket.dart';
import 'package:noriori/features/record/ui/service_session_screen.dart';
import 'package:noriori/i18n/strings.g.dart';

import 'real_pack_rig.dart';
import 'shown_text.dart';
import 'wait_until.dart';

// 화면이 닫히거나 바뀌는 사이의 기록 화면들: 저장 뒤 알림, 읽는 사이 떠나기, 읽기 실패, 끊긴 길게 누르기.

const _planned = '2026-12-24';

void main() {
  late RealPack rig;
  final t = AppLocale.ko.buildSync();

  setUpAll(() async {
    if (noPack == null) rig = await RealPack.open();
  });
  tearDownAll(() async {
    if (noPack == null) await rig.close();
  });

  Future<(GoRouter, ProviderContainer)> show(WidgetTester tester, {List<Override> overrides = const [], Widget? home}) async {
    LocaleSettings.setLocaleSync(AppLocale.ko);
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(overrides: [...rig.overrides, ...overrides]);
    addTearDown(container.dispose);
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (context, state) => home ?? const Scaffold(body: Text('처음'))),
      GoRoute(path: '/record', builder: (context, state) => const Scaffold(body: Text('기록 탭'))),
      GoRoute(path: '/line', builder: (context, state) => const LineDetailScreen(lineId: 'l_nambu_line')),
      GoRoute(path: '/record/session', builder: (context, state) => const RecordSessionScreen(returnBack: true)),
      GoRoute(path: '/service', builder: (context, state) => const ServiceSessionScreen(serviceId: 's_chuo_rapid')),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(TranslationProvider(
      child: UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: appTheme(Brightness.light),
          locale: const Locale('ko'),
          supportedLocales: AppLocaleUtils.supportedLocales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          routerConfig: router,
        ),
      ),
    ));
    await tester.pump();
    return (router, container);
  }

  Future<void> frames(WidgetTester tester, [int count = 40]) async {
    for (var i = 0; i < count; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  /// 화면과 듣기를 모두 거두고 알림·승차권의 시계가 끝나게 한다.
  Future<void> close(WidgetTester tester, ProviderContainer container) async {
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(seconds: 10));
  }

  /// 승차권의 되돌리기를 누른다. 쓰기는 실패하게 막아 두었다.
  Future<void> undoFails(WidgetTester tester, ProviderContainer container) async {
    await waitUntil(tester, () => find.byType(RideTicket).evaluate().isNotEmpty);
    await frames(tester);
    expect(findShown(t.planned.added), findsOneWidget, reason: '화면이 닫혀도 안내가 남는다');
    await tester.runAsync(() => rig.session.db.customStatement(
        "CREATE TEMP TRIGGER no_undo BEFORE UPDATE ON ride BEGIN SELECT RAISE(ABORT, '실패'); END"));
    await tester.tap(find.descendant(of: find.byType(RideTicket), matching: find.text(t.record.undo)));
    await waitUntil(tester, () => findShown(t.session.saveFailed).evaluate().isNotEmpty);
    await tester.runAsync(() => rig.session.db.customStatement('DROP TRIGGER no_undo'));
    await close(tester, container);
  }

  testWidgets('예정 기록을 저장하면 닫힌 뒤의 화면에 「예정 추가」가 보이고, 되돌리지 못하면 알린다', skip: noPack != null, (tester) async {
    final (router, container) = await show(tester);
    final session = container.read(recordSessionProvider.notifier);
    await tester.runAsync(() => session.open(lineId: 'l_nambu_line'));
    await tester.runAsync(() => session.setDate(_planned));
    unawaited(router.push<void>('/record/session'));
    await frames(tester);
    final rows = container.read(recordSessionProvider).rows.where((row) => row.selectable).toList();
    session
      ..tap(rows[1])
      ..tap(rows[4]);
    await frames(tester, 3);
    await tester.tap(find.text(t.planned.save));
    await undoFails(tester, container);
  });

  testWidgets('운행 계통으로 저장한 예정 기록도 닫힌 뒤의 화면에 알린다', skip: noPack != null, (tester) async {
    final (router, container) = await show(tester);
    unawaited(router.push<void>('/service'));
    await waitUntil(tester, () => container.exists(serviceSessionProvider) && container.read(serviceSessionProvider).stops.isNotEmpty);
    await frames(tester);
    final session = container.read(serviceSessionProvider.notifier)..setDate(_planned);
    final stops = container.read(serviceSessionProvider).stops;
    session
      ..tap(stops[0])
      ..tap(stops[3]);
    await tester.runAsync(() => session.renamed);
    await frames(tester, 3);
    await tester.tap(find.text(t.planned.save));
    await undoFails(tester, container);
  });

  testWidgets('노선 상세에서 역 선택기를 여는 사이 떠나면 역 선택기를 띄우지 않는다', skip: noPack != null, (tester) async {
    final (router, container) = await show(tester);
    unawaited(router.push<void>('/line'));
    await waitUntil(tester, () => find.text(t.lineDetail.record).evaluate().isNotEmpty);
    await frames(tester);
    final held = Completer<void>();
    unawaited(rig.session.db.transaction(() => held.future));
    await tester.tap(find.text(t.lineDetail.record));
    await tester.pump();
    router.pop();
    await frames(tester);
    held.complete();
    await waitUntil(tester, () => container.read(recordSessionProvider).rows.isNotEmpty);
    await frames(tester);
    expect(find.byType(RecordSessionScreen), findsNothing);
    expect(find.text('처음'), findsOneWidget);
    await close(tester, container);
  });

  testWidgets('길게 눌러 고르던 구간은 누르기가 끊기면 풀린다', skip: noPack != null, (tester) async {
    final (router, container) = await show(tester);
    unawaited(router.push<void>('/line'));
    final sections = find.byWidgetPredicate((widget) => widget.runtimeType.toString() == '_SectionRow');
    await waitUntil(tester, () => sections.evaluate().isNotEmpty);
    await frames(tester);
    bool picked() => (tester.widgetList(sections).first as dynamic).picked as bool;
    final gesture = await tester.startGesture(tester.getCenter(sections.first));
    await tester.pump(const Duration(milliseconds: 700));
    expect(picked(), isTrue);
    await gesture.cancel();
    await frames(tester, 3);
    expect(picked(), isFalse);
    await close(tester, container);
  });

  group('읽지 못하면', () {
    List<Override> broken() => [displayRulesProvider.overrideWith((ref) => throw StateError('실패'))];

    testWidgets('지도 시트에서 연 역 선택기는 뜨지 않고 까닭을 알린다', skip: noPack != null, (tester) async {
      final (_, container) = await show(tester, overrides: broken(), home: const Scaffold(body: LineSheet(lineIds: ['l_nambu_line'])));
      // 시트처럼 닫을 것이 있어야 한다
      unawaited(Navigator.of(tester.element(find.byType(LineSheet))).push<void>(
        MaterialPageRoute(builder: (context) => const Scaffold(body: LineSheet(lineIds: ['l_nambu_line']))),
      ));
      await frames(tester);
      await tester.tap(find.byType(ListTile).last);
      await waitUntil(tester, () => findShown(t.app.loadFailed).evaluate().isNotEmpty);
      expect(find.byType(RecordSessionScreen), findsNothing);
      expect(tester.takeException(), isNull);
      await close(tester, container);
    });

    testWidgets('기록 수정의 역 선택기는 빈 화면에 머물지 않고 닫히며 알린다', skip: noPack != null, (tester) async {
      final (router, container) = await show(tester, overrides: broken());
      unawaited(Navigator.of(tester.element(find.text('처음'))).push<void>(
        MaterialPageRoute(
          builder: (context) => const RecordSessionScreen(edit: EditRouteSeed(lineId: 'l_nambu_line', routeId: null, dateInput: '2026-12-01')),
        ),
      ));
      await waitUntil(tester, () => findShown(t.app.loadFailed).evaluate().isNotEmpty);
      await frames(tester);
      expect(find.byType(RecordSessionScreen), findsNothing);
      expect(router.canPop(), isFalse);
      expect(tester.takeException(), isNull);
      await close(tester, container);
    });

    testWidgets('운행 계통 입력도 빈 화면에 머물지 않고 닫히며 알린다', skip: noPack != null, (tester) async {
      final (router, container) = await show(tester, overrides: [packReaderProvider.overrideWith((ref) => throw StateError('실패'))]);
      unawaited(router.push<void>('/service'));
      await waitUntil(tester, () => findShown(t.app.loadFailed).evaluate().isNotEmpty);
      await frames(tester);
      expect(find.byType(ServiceSessionScreen), findsNothing);
      expect(find.text('처음'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await close(tester, container);
    });
  });
}
