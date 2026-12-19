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

// SideStore·AltStore가 앱을 열며 보내는 주소(`sidestore-app.noriori.<팀>:///`)나 모르는 주소가 와도
// 오류 화면 없이 지금 화면을 지킨다. 첫 화면을 정하기 전이면 지도로 간다 (v1.0.1)

Future<void> _mount(WidgetTester tester, GoRouter router, {bool settle = true}) async {
  await tester.pumpWidget(
    TranslationProvider(
      child: ProviderScope(
        overrides: [
          editionProvider.overrideWithValue('2026-11-02'),
          packFactsProvider.overrideWith((ref) async => const PackFacts(stations: 1, lines: 1)),
          yearlyStatsProvider.overrideWithValue(const []),
          rideDaysProvider.overrideWithValue(const AsyncData(<RideDay>[])),
        ],
        child: MaterialApp.router(theme: appTheme(Brightness.light), routerConfig: router),
      ),
    ),
  );
  if (settle) await tester.pumpAndSettle();
}

/// 운영체제가 앱에 주소를 밀어 넣는 길(딥 링크) 그대로 보낸다.
Future<void> _deepLink(WidgetTester tester, String location) async {
  final message = const JSONMethodCodec().encodeMethodCall(
    MethodCall('pushRouteInformation', <String, dynamic>{'location': location, 'state': null}),
  );
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(SystemChannels.navigation.name, message, (_) {});
}

void _expectNoErrorPage(WidgetTester tester) {
  expect(tester.takeException(), isNull);
  expect(find.textContaining('GoException'), findsNothing);
  expect(find.textContaining('Page Not Found'), findsNothing);
}

/// 맨 위 화면의 주소. push로 쌓은 화면도 센다
String _path(GoRouter router) => router.routerDelegate.currentConfiguration.last.matchedLocation;

void main() {
  setUp(() => LocaleSettings.setLocaleSync(AppLocale.ko));

  testWidgets('통계 연도 화면에서 SideStore 주소가 와도 그 화면과 탭 스택이 그대로다', (tester) async {
    final router = buildRouter(map: const Text('지도 자리'));
    await _mount(tester, router);
    router.go('/stats');
    await tester.pumpAndSettle();
    unawaited(router.push<void>('/stats/years'));
    await tester.pumpAndSettle();
    expect(_path(router), '/stats/years');
    final before = router.routerDelegate.currentConfiguration.matches.length;

    await _deepLink(tester, 'sidestore-app.noriori.abc:///');
    await tester.pumpAndSettle();

    _expectNoErrorPage(tester);
    expect(_path(router), '/stats/years');
    expect(router.routerDelegate.currentConfiguration.matches.length, before, reason: '탭 안의 스택이 그대로다');
    expect(router.canPop(), isTrue, reason: '뒤로 가면 통계 첫 화면이다');
    router.pop();
    await tester.pumpAndSettle();
    expect(_path(router), '/stats');
  });

  testWidgets('SideStore 주소로 처음 열려도(첫 화면 전) 지도에 깨끗이 선다', (tester) async {
    tester.binding.platformDispatcher.defaultRouteNameTestValue = 'sidestore-app.noriori.abc:///';
    addTearDown(tester.binding.platformDispatcher.clearDefaultRouteNameTestValue);
    final router = buildRouter(map: const Text('지도 자리'));
    await _mount(tester, router);
    _expectNoErrorPage(tester);
    expect(_path(router), '/map');
    expect(find.text('지도 자리'), findsOneWidget);
  });

  testWidgets('올린 직후 첫 그림 사이에 SideStore 주소가 와도 지도에 선다', (tester) async {
    final router = buildRouter(map: const Text('지도 자리'));
    await _mount(tester, router, settle: false);
    await _deepLink(tester, 'sidestore-app.noriori.abc:///');
    await tester.pumpAndSettle();
    _expectNoErrorPage(tester);
    expect(_path(router), '/map');
    expect(find.text('지도 자리'), findsOneWidget);
  });

  for (final location in ['/', '/nope', 'altstore-app.noriori.abc:///', 'noriori:///x/y']) {
    testWidgets('모르는 주소 $location 는 지금 화면을 바꾸지 않는다', (tester) async {
      final router = buildRouter(map: const Text('지도 자리'));
      await _mount(tester, router);
      router.go('/settings');
      await tester.pumpAndSettle();
      expect(_path(router), '/settings');

      await _deepLink(tester, location);
      await tester.pumpAndSettle();

      _expectNoErrorPage(tester);
      expect(_path(router), '/settings');
      expect(find.text('2026-11-02'), findsOneWidget, reason: '설정 화면이 그대로 보인다');
    });
  }
}
