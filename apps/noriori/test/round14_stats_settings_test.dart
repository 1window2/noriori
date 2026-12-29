import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/location.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/widgets/line_strip_bar.dart';
import 'package:noriori/app/widgets/nav_tile.dart';
import 'package:noriori/app/widgets/tab_title.dart';
import 'package:noriori/features/settings/ui/settings_screen.dart';
import 'package:noriori/features/stats/controller/remaining_controller.dart';
import 'package:noriori/features/stats/controller/visits_controller.dart';
import 'package:noriori/features/stats/ui/remaining_screen.dart';
import 'package:noriori/features/stats/ui/visits_screen.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import 'shown_text.dart';

// 14회차 Batch B: 남은 구간(곧 완주 노선 머리·위치 설정 단추), 가 본 역(승하차·방문 나눔), 설정 제목 줄.
// 세 언어, 좁은 폭(320), 가장 큰 글자로 본다.

Future<void> _pump(WidgetTester tester, AppLocale locale, Widget home, List<Override> overrides) async {
  tester.view.physicalSize = const Size(320, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  LocaleSettings.setLocaleSync(locale);
  await tester.pumpWidget(
    TranslationProvider(
      child: ProviderScope(
        overrides: overrides,
        child: MaterialApp(
          theme: appTheme(Brightness.light),
          locale: Locale(locale.languageCode),
          supportedLocales: AppLocaleUtils.supportedLocales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(maxTextScale)),
            child: child!,
          ),
          home: home,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// 위치를 정해 둔 값으로 돌려주고 연 설정을 센다.
final class _FakeLocation implements LocationSource {
  _FakeLocation(this.result);

  LocationResult result;
  final opened = <String>[];

  /// 설정 앱이 열리는 기기인가.
  bool settingsOpen = true;

  /// 위치를 물은 횟수.
  int asked = 0;

  @override
  Future<LocationResult> current() async {
    asked++;
    return result;
  }

  @override
  Future<bool> openAppSettings() async {
    opened.add('app');
    return settingsOpen;
  }

  @override
  Future<bool> openLocationSettings() async {
    opened.add('location');
    return settingsOpen;
  }
}

Score _score(int num, int den) => Score(numMeters: num, denMeters: den, numUnits: num > 0 ? 1 : 0, denUnits: 2);

/// 노선 m(남은 5 km, 구간 둘)과 노선 n(남은 3 km, 구간 하나).
RemainingData _remaining() {
  final m = BrowseLine(lineId: 'm', score: _score(1000, 6000));
  final n = BrowseLine(lineId: 'n', score: _score(1000, 4000));
  const ms = [
    RemainingSection(lineId: 'm', from: 'b', to: 'c', meters: 1000, operatorId: 'o1'),
    RemainingSection(lineId: 'm', from: 'c', to: 'd', meters: 4000, operatorId: 'o2'),
  ];
  const ns = [RemainingSection(lineId: 'n', from: 'x', to: 'y', meters: 3000, operatorId: 'o2')];
  return RemainingData(
    groups: [('o1', [ms.first]), ('o2', [...ns, ms.last])],
    byLine: const {'m': ms, 'n': ns},
    names: const {'b': 'B역', 'c': 'C역', 'd': 'D역', 'x': 'X역', 'y': 'Y역'},
    lines: [n, m],
    strips: const {
      'm': LineStrip(totalMeters: 6000, segments: [StripSegment(0, 1000)]),
      'n': LineStrip(totalMeters: 4000, segments: [StripSegment(0, 1000)]),
    },
  );
}

/// 부를 때마다 답을 기다리게 한다.
final class _SlowLocation implements LocationSource {
  final asked = <Completer<LocationResult>>[];

  @override
  Future<LocationResult> current() {
    asked.add(Completer());
    return asked.last.future;
  }

  @override
  Future<bool> openAppSettings() async => true;

  @override
  Future<bool> openLocationSettings() async => true;
}

List<Override> _remainingOverrides(LocationSource location) => [
      remainingProvider.overrideWith((ref) async => _remaining()),
      nameBookProvider.overrideWithValue(const NameBook(lines: {'m': '엠선', 'n': '엔선'}, routes: {}, operators: {})),
      locationProvider.overrideWithValue(location),
    ];

/// 좁은 폭·큰 글자에서는 알약 줄이 가로로 밀린다. 끌어와서 누른다.
Future<void> _openNear(WidgetTester tester, Translations t) async {
  await tester.ensureVisible(find.text(t.remaining.near));
  await tester.pumpAndSettle();
  await tester.tap(find.text(t.remaining.near));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    LocaleSettings.setLocaleSync(AppLocale.ko);
    addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
  });

  test('가 본 역: 승하차와 역 방문은 겹치지 않고 합이 전체다', () {
    const data = NetworkData(
      routes: [],
      edges: [],
      routeEdges: [],
      stops: [],
      attrs: [],
      lives: [],
      units: [],
      publicNodes: {},
      nodeGroups: {'a1': 'ga', 'a2': 'ga', 'b': 'gb', 'c': 'gc'},
      groupNumbers: {'ga': 1, 'gb': 2, 'gc': 3},
    );
    // 승하차 a1·a2(같은 묶음)와 b, 역 방문 b(겹침)·c
    final network = Network(data);
    final marks = stationMarks(network, alighted: const ['a1', 'a2', 'b'], visited: const ['b', 'c'], ridden: const []);
    final boarded = boardedCount(data, const ['a1', 'a2', 'b'], marks.steppedGroups);
    final visits = VisitsData(total: marks.steppedGroups.length, closed: 0, byPref: const [], boarded: boarded);
    expect((visits.boarded, visits.visitedOnly, visits.total), (2, 1, 3));
    expect(visits.boarded + visits.visitedOnly, visits.total);
  });

  testWidgets('가까운 곳: 위치를 찾는 동안 또 눌러도 한 번만 묻는다', (tester) async {
    final location = _SlowLocation();
    await _pump(tester, AppLocale.ko, const RemainingScreen(), _remainingOverrides(location));
    final near = find.text(AppLocale.ko.buildSync().remaining.near);
    await tester.ensureVisible(near);
    await tester.tap(near);
    await tester.pump();
    await tester.tap(near);
    await tester.pump();
    expect(location.asked, hasLength(1));
    location.asked.single.complete(const LocationDenied());
    await tester.pumpAndSettle();
    expect(findShown(AppLocale.ko.buildSync().remaining.nearDenied), findsOneWidget);
  });

  for (final locale in AppLocale.values) {
    final code = locale.languageCode;

    testWidgets('가 본 역: 제목과 승하차·방문 나눔 줄 ($code)', (tester) async {
      final t = locale.buildSync();
      await _pump(tester, locale, const VisitsScreen(), [
        visitsDataProvider.overrideWith((ref) async => const VisitsData(total: 6, closed: 1, byPref: [(13, 3)], boarded: 4)),
      ]);
      expect(tester.takeException(), isNull);
      expect(find.text(t.visits.title), findsOneWidget);
      final breakdown = findShown(t.visits.breakdown(a: 4, b: 2));
      expect(breakdown, findsOneWidget);
      // 나눔 줄은 현행·폐역 줄 바로 위다
      final split = findShownContaining(t.visits.split(open: 5, closed: 1));
      expect(tester.getTopLeft(breakdown).dy, lessThan(tester.getTopLeft(split).dy));
      if (code == 'ko') expect(t.visits.breakdown(a: 4, b: 2), '승하차 4 · 방문 2');
      if (code == 'en') expect(t.visits.title, 'Been there');
      if (code == 'ja') expect(t.visits.breakdown(a: 4, b: 2), '乗降 4駅 · 訪問 2駅');
    });

    testWidgets('남은 구간 곧 완주: 노선 머리(이름·남은 km·위치 띠) 아래에 구간을 들여 둔다 ($code)', (tester) async {
      final t = locale.buildSync();
      await _pump(tester, locale, const RemainingScreen(), _remainingOverrides(_FakeLocation(const LocationDenied())));
      expect(tester.takeException(), isNull);
      // 노선마다 머리 하나, 위치 띠 하나
      expect(findShown('엠선'), findsOneWidget);
      expect(findShown('엔선'), findsOneWidget);
      expect(find.byType(LineStripBar), findsNWidgets(2));
      expect(find.text(t.stats.left(km: kmLabel(5000))), findsOneWidget);
      expect(find.text(t.stats.left(km: kmLabel(3000))), findsOneWidget);
      // 남은 거리가 짧은 노선이 먼저고, 구간은 그 머리 아래에 들여 있다
      final n = tester.getTopLeft(findShown('엔선'));
      final m = tester.getTopLeft(findShown('엠선'));
      final xy = tester.getTopLeft(findShown('X역 – Y역'));
      final bc = tester.getTopLeft(findShown('B역 – C역'));
      expect(n.dy, lessThan(xy.dy));
      expect(xy.dy, lessThan(m.dy));
      expect(m.dy, lessThan(bc.dy));
      expect(xy.dx, greaterThan(n.dx));
      expect(findShown('C역 – D역'), findsOneWidget);
    });

    for (final (result, label, opened) in [
      (const LocationDeniedForever(), locale.buildSync().remaining.openSettings, 'app'),
      (const LocationServiceOff(), locale.buildSync().remaining.openLocation, 'location'),
    ]) {
      testWidgets('남은 구간 가까운 곳: ${result.runtimeType}이면 설정으로 가는 단추 ($code)', (tester) async {
        final t = locale.buildSync();
        final location = _FakeLocation(result);
        await _pump(tester, locale, const RemainingScreen(), _remainingOverrides(location));
        await _openNear(tester, t);
        expect(tester.takeException(), isNull);
        final button = find.widgetWithText(OutlinedButton, label);
        expect(button, findsOneWidget);
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(location.opened, [opened]);
        // 설정에서 돌아오면 다시 묻는다. 설정이 열리지 않은 기기에서는 돌아온 것이 아니라 묻지 않는다
        void resume() => tester.binding
          ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
          ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        resume();
        await tester.pumpAndSettle();
        expect(location.asked, 2);
        location.settingsOpen = false;
        await tester.tap(find.widgetWithText(OutlinedButton, label));
        await tester.pumpAndSettle();
        resume();
        await tester.pumpAndSettle();
        expect(location.asked, 2);
      });
    }

    testWidgets('남은 구간 가까운 곳: 한 번 거절이면 설정 단추 없이 안내와 다시 시도만 ($code)', (tester) async {
      final t = locale.buildSync();
      await _pump(tester, locale, const RemainingScreen(), _remainingOverrides(_FakeLocation(const LocationDenied())));
      await _openNear(tester, t);
      expect(findShown(t.remaining.nearDenied), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, t.start.retry), findsOneWidget);
      expect(find.byType(OutlinedButton), findsOneWidget);
    });

    testWidgets('남은 구간 가까운 곳: 시간 안에 찾지 못하면 권한 탓을 하지 않고, 다시 시도로 찾는다 ($code)', (tester) async {
      final t = locale.buildSync();
      final location = _FakeLocation(const LocationUnavailable());
      await _pump(tester, locale, const RemainingScreen(), _remainingOverrides(location));
      await _openNear(tester, t);
      expect(tester.takeException(), isNull);
      expect(findShown(t.remaining.nearFailed), findsOneWidget);
      expect(findShown(t.remaining.nearDenied), findsNothing);
      final retry = find.byKey(const ValueKey('near-retry'));
      expect(tester.getSize(retry).height, greaterThanOrEqualTo(48));
      location.result = const LocationOk(35.68, 139.76);
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(findShown(t.remaining.nearFailed), findsNothing);
      expect(retry, findsNothing);
    });

    testWidgets('설정: 기록·통계와 같은 제목 줄과 폐역·폐선 표시의 적용 범위 ($code)', (tester) async {
      final t = locale.buildSync();
      await _pump(tester, locale, const Scaffold(body: SettingsScreen()), [
        editionProvider.overrideWithValue('2026-12-19'),
        packFactsProvider.overrideWith((ref) async => const PackFacts(stations: 1, lines: 1)),
      ]);
      expect(tester.takeException(), isNull);
      final title = find.byType(TabTitle);
      expect(title, findsOneWidget);
      expect(find.descendant(of: title, matching: find.text(t.tabs.settings)), findsOneWidget);
      // 제목 글은 화면 여백 선(pageGutter)에서 시작한다
      expect(tester.getTopLeft(find.text(t.tabs.settings)).dx, pageGutter);
      expect(findShown(t.settings.showClosedHint), findsOneWidget);
      // 다른 화면으로 가는 줄은 꺾쇠가 있는 NavTile이다
      await tester.scrollUntilVisible(find.text(t.settings.data), 120, scrollable: find.byType(Scrollable).first);
      expect(find.widgetWithText(NavTile, t.settings.data), findsOneWidget);
      expect(find.descendant(of: find.widgetWithText(NavTile, t.settings.data), matching: find.byIcon(Icons.chevron_right)), findsOneWidget);
    });
  }
}
