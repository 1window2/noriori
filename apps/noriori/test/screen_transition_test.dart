import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori/app/router.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/features/stats/controller/stats_controller.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart' show RideDay;

// 화면 넘김과 뒤로 가기. go_router가 앱의 MaterialApp을 못 알아봐 넘김 효과와 iOS 끝 밀기가 없었다

Future<GoRouter> _mount(WidgetTester tester, {Widget map = const Text('지도 자리')}) async {
  final router = buildRouter(map: map);
  addTearDown(router.dispose);
  await tester.pumpWidget(
    TranslationProvider(
      child: ProviderScope(
        overrides: [
          editionProvider.overrideWithValue('2026-11-02'),
          packFactsProvider.overrideWith((ref) async => const PackFacts(stations: 1, lines: 1)),
          yearlyStatsProvider.overrideWithValue(const []),
          rideDaysProvider.overrideWithValue(const AsyncData(<RideDay>[])),
        ],
        child: MaterialApp.router(
          theme: appTheme(Brightness.light),
          routerConfig: router,
          onNavigationNotification: (notification) => reportBackOwner(router, notification),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

/// 경로 나무의 모든 화면 경로
Iterable<GoRoute> _screens(List<RouteBase> routes) sync* {
  for (final route in routes) {
    if (route is GoRoute) yield route;
    yield* _screens(route.routes);
  }
}

/// 운영체제의 뒤로를 그대로 보낸다. 앱이 처리하지 않으면 앱을 나가 달라는 요청(SystemNavigator.pop)이 남는다
Future<bool> _back(WidgetTester tester) async {
  var left = false;
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'SystemNavigator.pop') left = true;
    return null;
  });
  addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
  return left;
}

/// 앱이 뒤로를 맡는다고 운영체제에 알린 값을 듣는다
void _listenHandles(WidgetTester tester, void Function(bool value) onValue) {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'SystemNavigator.setFrameworkHandlesBack') onValue(call.arguments as bool);
    return null;
  });
  addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
}

String _path(GoRouter router) => router.routerDelegate.currentConfiguration.last.matchedLocation;

/// 누르면 그 탭 안에 시트를 연다
class _Opener extends StatelessWidget {
  const _Opener();

  @override
  Widget build(BuildContext context) => Center(
        child: TextButton(
          onPressed: () => showModalBottomSheet<void>(context: context, builder: (_) => const SizedBox(height: 120, child: Text('시트'))),
          child: const Text('시트 열기'),
        ),
      );
}

/// 이어서 타기 목록처럼 뒤로를 막고 스스로 접는다
class _Expander extends StatefulWidget {
  const _Expander();

  @override
  State<_Expander> createState() => _ExpanderState();
}

class _ExpanderState extends State<_Expander> {
  bool _open = false;

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_open,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) setState(() => _open = false);
        },
        child: Center(
          child: TextButton(onPressed: () => setState(() => _open = true), child: Text(_open ? '펼침' : '목록 펼치기')),
        ),
      );
}

void main() {
  setUp(() => LocaleSettings.setLocaleSync(AppLocale.ko));

  test('모든 화면 경로가 페이지를 스스로 정한다', () {
    final router = buildRouter(map: const SizedBox());
    addTearDown(router.dispose);
    final screens = _screens(router.configuration.routes).toList();
    expect(screens.length, greaterThan(20));
    for (final route in screens) {
      expect(route.pageBuilder, isNotNull, reason: route.path);
      expect(route.builder, isNull, reason: route.path);
    }
    expect(router.configuration.routes.whereType<StatefulShellRoute>().single.pageBuilder, isNotNull);
  });

  for (final location in ['/settings/sources', '/stats/years']) {
    testWidgets('$location: 넘김 효과가 있는 MaterialPage 경로이고 이름·인자를 지닌다', (tester) async {
      final router = await _mount(tester);
      unawaited(router.push<void>('$location?a=1'));
      await tester.pumpAndSettle();
      final route = ModalRoute.of(tester.element(find.byType(AppBar).last))! as PageRoute;
      expect(route.settings, isA<MaterialPage<void>>());
      expect(route.settings.name, isNotNull);
      expect(route.settings.arguments, containsPair('a', '1'));
      expect(route.transitionDuration, greaterThan(Duration.zero));
    });
  }

  testWidgets('iOS: 화면 왼쪽 끝을 밀면 앞 화면으로 돌아간다', (tester) async {
    final router = await _mount(tester);
    router.go('/settings');
    await tester.pumpAndSettle();
    for (final location in ['/settings/sources', '/stats/years']) {
      if (location.startsWith('/stats')) {
        router.go('/stats');
        await tester.pumpAndSettle();
      }
      final before = _path(router);
      unawaited(router.push<void>(location));
      await tester.pumpAndSettle();
      expect(_path(router), location);
      await tester.dragFrom(const Offset(5, 300), const Offset(600, 0));
      await tester.pumpAndSettle();
      expect(_path(router), before, reason: location);
    }
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));

  testWidgets('탭을 바꿀 때는 넘김 효과가 없다', (tester) async {
    await _mount(tester);
    await tester.tap(find.text('설정'));
    await tester.pump();
    expect(find.text('2026-11-02'), findsOneWidget);
    expect(find.text('지도 자리'), findsNothing);
  });

  group('Android 뒤로', () {
    testWidgets('다른 탭에서는 지도 탭으로 돌아가고, 그 탭의 자리는 남으며, 지도 탭에서는 앱을 나간다', (tester) async {
      final router = await _mount(tester);
      router.go('/stats');
      await tester.pumpAndSettle();
      unawaited(router.push<void>('/stats/years'));
      await tester.pumpAndSettle();
      // 탭 안에 쌓인 화면이 먼저다
      expect(await _back(tester), isFalse);
      expect(_path(router), '/stats');
      expect(await _back(tester), isFalse);
      expect(_path(router), '/map');
      expect(await _back(tester), isTrue);
    });

    testWidgets('탭 위에 쌓인 화면을 먼저 닫고 그 탭에 남는다', (tester) async {
      final router = await _mount(tester);
      await tester.tap(find.text('설정'));
      await tester.pumpAndSettle();
      unawaited(router.push<void>('/settings/sources'));
      await tester.pumpAndSettle();
      expect(await _back(tester), isFalse);
      expect(_path(router), '/settings');
    });

    testWidgets('앱이 뒤로를 맡는지를 운영체제에 바르게 알린다 (예측 뒤로)', (tester) async {
      bool? handles;
      _listenHandles(tester, (value) => handles = value);
      final router = await _mount(tester);
      await tester.tap(find.text('통계'));
      await tester.pumpAndSettle();
      expect(handles, isTrue, reason: '다른 탭은 지도 탭으로 돌아가야 해 앱이 맡는다');
      unawaited(router.push<void>('/stats/years'));
      await tester.pumpAndSettle();
      expect(handles, isTrue);
      router.pop();
      await tester.pumpAndSettle();
      expect(handles, isTrue, reason: '탭 안의 화면을 닫은 뒤에도 앱이 맡는다');
      unawaited(router.push<void>('/settings/sources'));
      await tester.pumpAndSettle();
      expect(handles, isTrue);
      router.pop();
      await tester.pumpAndSettle();
      expect(handles, isTrue, reason: '탭 위의 화면을 닫은 뒤에도 앱이 맡는다');
      await tester.tap(find.text('지도'));
      await tester.pumpAndSettle();
      expect(handles, isFalse, reason: '지도 탭에서는 운영체제가 홈으로 보낸다');
    });

    for (final (name, map, open) in [
      ('시트', const _Opener(), '시트 열기'),
      ('펼친 목록', const _Expander(), '목록 펼치기'),
    ]) {
      testWidgets('지도 탭의 $name: 다른 화면·다른 탭에 다녀와도 앱이 뒤로를 맡는다', (tester) async {
        bool? handles;
        _listenHandles(tester, (value) => handles = value);
        final router = await _mount(tester, map: map);
        await tester.tap(find.text(open));
        await tester.pumpAndSettle();
        expect(handles, isTrue);
        unawaited(router.push<void>('/settings/sources'));
        await tester.pumpAndSettle();
        router.pop();
        await tester.pumpAndSettle();
        expect(handles, isTrue, reason: '탭 위의 화면을 닫은 뒤');
        router.go('/stats');
        await tester.pumpAndSettle();
        expect(handles, isTrue);
        expect(await _back(tester), isFalse);
        expect(_path(router), '/map');
        _listenHandles(tester, (value) => handles = value);
        router.go('/stats');
        await tester.pumpAndSettle();
        router.go('/map');
        await tester.pumpAndSettle();
        expect(handles, isTrue, reason: '다른 탭에서 돌아온 뒤');
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(handles, isFalse, reason: '닫은 뒤에는 운영체제가 맡는다');
      });
    }

    testWidgets('지도 탭에서 연 시트는 앱을 나가지 않고 시트만 닫는다', (tester) async {
      await _mount(tester, map: const _Opener());
      await tester.tap(find.text('시트 열기'));
      await tester.pumpAndSettle();
      expect(find.text('시트'), findsOneWidget);
      expect(await _back(tester), isFalse);
      expect(find.text('시트'), findsNothing);
      expect(await _back(tester), isTrue);
    });

    testWidgets('지도로 돌아와도 다른 탭 안에 열어 둔 화면은 그대로다', (tester) async {
      final router = await _mount(tester);
      router.go('/stats/years');
      await tester.pumpAndSettle();
      await tester.tap(find.text('설정'));
      await tester.pumpAndSettle();
      expect(await _back(tester), isFalse);
      expect(_path(router), '/map');
      await tester.tap(find.text('통계'));
      await tester.pumpAndSettle();
      expect(_path(router), '/stats/years');
    });
  });
}
