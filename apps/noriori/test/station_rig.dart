import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori/app/router.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/features/record/ui/emblem_art.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_store/noriori_store.dart';

import 'fake_map.dart';
import 'real_pack_rig.dart';

// 실제 판과 실제 경로로 앱 전체를 띄우는 준비물. 지도 엔진만 가짜다. 시험 파일이 아니다.

/// 띄운 앱 하나.
final class StationApp {
  StationApp(this.tester, this.container, this.router);

  final WidgetTester tester;
  final ProviderContainer container;
  final GoRouter router;

  FakeMap get map => fakeMaps.last;

  String get path => router.routerDelegate.currentConfiguration.last.matchedLocation;

  /// DB를 읽는 진짜 시간과 그리는 가짜 시간을 번갈아 보낸다.
  Future<void> settle([int rounds = 24]) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 8)));
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  /// 안드로이드의 뒤로 단추. 앱이 맡지 않으면 거짓이다(앱이 닫힌다).
  Future<bool> back() async {
    final handled = await tester.binding.handlePopRoute();
    await settle();
    return handled;
  }

  Future<void> close() async {
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(seconds: 1));
  }
}

/// [rig]의 판으로 앱을 [at]에서 띄운다.
Future<StationApp> pumpStationApp(
  WidgetTester tester,
  RealPack rig, {
  String at = '/map',
  Size size = const Size(390, 844),
  AppLocale locale = AppLocale.ko,
  double scale = 1,
  Brightness brightness = Brightness.light,
  double statusBar = 0,
  double homeBar = 0,
  List<Override> overrides = const [],
}) async {
  useFakeMap();
  LocaleSettings.setLocaleSync(locale);
  addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.view.padding = FakeViewPadding(top: statusBar, bottom: homeBar);
  tester.view.viewPadding = FakeViewPadding(top: statusBar, bottom: homeBar);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  // 시험의 자산 읽기는 그 자리에서 끝나, 그리다 처음 읽으면 그리는 도중에 알림이 온다
  await tester.runAsync(EmblemArts.instance.load);
  // 이름도 그 언어로 본다
  rig.book = (await tester.runAsync(() => PackReader(rig.session.db, languages: nameLanguages(locale)).nameBook()))!;
  final container = ProviderContainer(overrides: [
    ...rig.overrides,
    railTilesProvider.overrideWithValue('/x/rail.pmtiles'),
    initialLanguageProvider.overrideWithValue(locale),
    ...overrides,
  ]);
  final router = buildRouter();
  addTearDown(router.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: TranslationProvider(
      child: MaterialApp.router(
        debugShowCheckedModeBanner: false,
        theme: appTheme(brightness),
        themeAnimationDuration: Duration.zero,
        locale: locale.flutterLocale,
        supportedLocales: AppLocaleUtils.supportedLocales,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        routerConfig: router,
      ),
    ),
  ));
  final app = StationApp(tester, container, router);
  await app.settle(6);
  if (at != '/map') router.go(at);
  await app.settle();
  if (fakeMaps.isNotEmpty) {
    app.map.styleLoaded();
    await app.settle(6);
  }
  return app;
}

/// 역 [node]의 [locale] 이름.
Future<String?> nameOfNode(RealPack rig, String node, AppLocale locale) async =>
    (await PackReader(rig.session.db, languages: nameLanguages(locale)).nodeNames([node]))[node];
