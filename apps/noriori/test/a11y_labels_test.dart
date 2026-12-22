import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/widgets/meter.dart';
import 'package:noriori/features/stats/controller/collection_controller.dart';
import 'package:noriori/features/stats/controller/stats_controller.dart';
import 'package:noriori/features/stats/ui/activity_screen.dart';
import 'package:noriori/features/stats/ui/collection_screen.dart';
import 'package:noriori/features/stats/ui/years_screen.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

// 색·모양으로만 전하던 상태를 읽는 글에도 싣는다 (9회차 점검 A20, 4차 점검 R4B-17).
// 세 언어, 좁은 폭(320), 가장 큰 글자로 본다.

final _emptyNetwork = Network(
  const NetworkData(routes: [], edges: [], routeEdges: [], stops: [], attrs: [], lives: [], units: [], publicNodes: {}, nodeGroups: {}),
);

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

RideSummary _ride(String id, String date, int km10) => RideSummary(
      rideId: RideId(id),
      status: ResolveStatus.ok,
      lineLabel: '시험선',
      fromLabel: '가',
      toLabel: '나',
      date: date,
      dateInput: date,
      km10: km10,
    );

void main() {
  setUp(() {
    LocaleSettings.setLocaleSync(AppLocale.ko);
    addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
  });

  for (final locale in AppLocale.values) {
    final code = locale.languageCode;

    testWidgets('연도 막대: 해와 값을 읽고 고른 막대는 선택됨이다 ($code)', (tester) async {
      final handle = tester.ensureSemantics();
      final t = locale.buildSync();
      const stats = [
        YearStat(year: 2024, km10: 1234, rides: 7, newMeters: 4500),
        YearStat(year: 2025, km10: 20, rides: 1, newMeters: 0),
      ];
      await _pump(tester, locale, const YearsScreen(), [
        yearlyStatsProvider.overrideWithValue(stats),
        rideDaysProvider.overrideWithValue(const AsyncData(<RideDay>[])),
      ]);
      expect(tester.takeException(), isNull);
      SemanticsData bar(int year, String value) =>
          tester.getSemantics(find.bySemanticsLabel('${t.stats.yearLabel(year: year)}, $value')).getSemanticsData();
      final last = bar(2025, '2.0 km');
      expect(last.flagsCollection.isSelected.toBoolOrNull(), isTrue, reason: '처음에는 가장 최근 해다');
      expect(last.hasAction(SemanticsAction.tap), isTrue);
      expect(last.flagsCollection.isButton, isTrue);
      final first = bar(2024, '123.4 km');
      expect(first.flagsCollection.isSelected.toBoolOrNull(), isFalse);

      // 화면 읽기로 눌러도 그 해가 골라진다
      tester.semantics.tap(find.semantics.byLabel('${t.stats.yearLabel(year: 2024)}, 123.4 km'));
      await tester.pumpAndSettle();
      expect(bar(2024, '123.4 km').flagsCollection.isSelected.toBoolOrNull(), isTrue);

      // 기준을 바꾸면 읽는 값도 그 기준이다
      await tester.tap(find.text(t.years.count));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('${t.stats.yearLabel(year: 2024)}, ${t.years.rides(n: 7)}'), findsOneWidget);
      expect(tester.takeException(), isNull);
      handle.dispose();
    });

    testWidgets('활동 달력: 탄 날은 건수와 거리를 읽고, 안 탄 날은 날짜만 읽는다 ($code)', (tester) async {
      final handle = tester.ensureSemantics();
      final t = locale.buildSync();
      await _pump(tester, locale, const ActivityScreen(), [
        networkProvider.overrideWithValue(_emptyNetwork),
        todayProvider.overrideWithValue('2026-11-03'),
        rideSummariesProvider.overrideWith(
          (ref) => Stream.value([_ride('a', '2026-11-01', 12), _ride('b', '2026-11-01', 30), _ride('c', '2026-11-02', 5)]),
        ),
      ]);
      expect(tester.takeException(), isNull);
      final busy = tester.getSemantics(find.byKey(const ValueKey('day-2026-11-01'))).getSemanticsData();
      expect(busy.label, '2026-11-01, ${t.years.rides(n: 2)} · 4.2 km');
      expect(busy.flagsCollection.isButton, isTrue);
      expect(busy.hasAction(SemanticsAction.tap), isTrue);
      final latest = tester.getSemantics(find.byKey(const ValueKey('day-2026-11-02'))).getSemanticsData();
      expect(latest.label, '2026-11-02, ${t.years.rides(n: 1)} · 0.5 km');
      expect(latest.flagsCollection.isSelected.toBoolOrNull(), isTrue, reason: '가장 최근에 탄 날이 처음부터 열려 있다');
      expect(tester.getSemantics(find.byKey(const ValueKey('day-2026-11-03'))).getSemanticsData().label, '2026-11-03');
      handle.dispose();
    });

    // 14회차: 달 머리는 짧은 달 이름(날짜 글의 달 이름과 따로), 왼쪽 열에 월·수·금이 그 줄과 같은 높이에 있다
    testWidgets('활동 달력: 짧은 달 머리와 왼쪽 월·수·금 ($code)', (tester) async {
      final t = locale.buildSync();
      await _pump(tester, locale, const ActivityScreen(), [
        networkProvider.overrideWithValue(_emptyNetwork),
        todayProvider.overrideWithValue('2026-11-03'),
        rideSummariesProvider.overrideWith((ref) => Stream.value([_ride('a', '2026-11-02', 12)])),
      ]);
      expect(tester.takeException(), isNull);
      // 지금 보이는 달(11월)의 머리
      expect(find.text(t.years.monthHead[10]), findsOneWidget);
      expect(t.years.monthHead, hasLength(12));
      if (code == 'en') expect(t.years.monthHead.first, 'Jan');
      if (code == 'ko') expect(t.years.monthHead.last, '12월');
      if (code == 'ja') expect(t.years.monthHead.last, '12月');
      // 2026-11-02는 월요일, 11-04는 수요일, 11-06은 금요일이다
      for (final (label, day) in [
        (t.years.weekHead[0], '2026-11-02'),
        (t.years.weekHead[1], '2026-11-04'),
        (t.years.weekHead[2], '2026-11-06'),
      ]) {
        final head = find.text(label);
        expect(head, findsOneWidget, reason: label);
        final cell = tester.getRect(find.byKey(ValueKey('day-$day')));
        expect((tester.getCenter(head).dy - cell.center.dy).abs(), lessThan(1.5), reason: '$label $day');
        // 요일 글은 칸 왼쪽에 따로 있다
        expect(tester.getRect(head).right, lessThanOrEqualTo(cell.left + 0.5), reason: label);
      }
      expect(t.years.weekHead, code == 'en' ? ['Mon', 'Wed', 'Fri'] : (code == 'ko' ? ['월', '수', '금'] : ['月', '水', '金']));
    });

    testWidgets('수집 칸: 다 타지 않은 칸만 아래에 가는 진행 막대를 깐다 ($code)', (tester) async {
      final t = locale.buildSync();
      final nodes = {for (var i = 0; i < 250; i++) 'n$i'};
      await _pump(tester, locale, const CollectionScreen(), [
        networkProvider.overrideWithValue(_emptyNetwork),
        nameBookProvider.overrideWithValue(const NameBook(lines: {}, routes: {}, operators: {})),
        todayProvider.overrideWithValue('2026-12-04'),
        unitHitsProvider.overrideWith((ref) => Stream.value(const <int, String?>{})),
        riddenNodesProvider.overrideWith((ref) => Stream.value(nodes)),
        heldBadgesProvider.overrideWith((ref) async => const <String>{}),
        closedRidesProvider.overrideWith((ref) async => (const <ClosedRide>[], const <String, String>{})),
      ]);
      await tester.ensureVisible(find.text(t.collection.stations));
      await tester.pumpAndSettle();
      await tester.tap(find.text(t.collection.stations));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // 역 100곳은 완주, 나머지 셋(500·1000·3000)은 진행 중이다
      final meters = tester.widgetList<Meter>(find.byType(Meter)).toList();
      expect(meters, hasLength(stationMilestones.where((goal) => goal > 250).length));
      for (final meter in meters) {
        expect(meter.height, 3);
      }
      final done = find.text(t.collection.stationGoal(n: countLabel(100)));
      expect(find.descendant(of: find.ancestor(of: done, matching: find.byType(Stack)), matching: find.byType(Meter)), findsNothing);
    });

    testWidgets('수집 칸: 완주한 칸은 완주라고, 나머지는 퍼센트를 읽는다 ($code)', (tester) async {
      final handle = tester.ensureSemantics();
      final t = locale.buildSync();
      // 역 묶음 250곳을 탔다: 「역 100곳」은 완주, 「역 500곳」은 50%
      final nodes = {for (var i = 0; i < 250; i++) 'n$i'};
      await _pump(tester, locale, const CollectionScreen(), [
        networkProvider.overrideWithValue(_emptyNetwork),
        nameBookProvider.overrideWithValue(const NameBook(lines: {}, routes: {}, operators: {})),
        todayProvider.overrideWithValue('2026-12-04'),
        unitHitsProvider.overrideWith((ref) => Stream.value(const <int, String?>{})),
        riddenNodesProvider.overrideWith((ref) => Stream.value(nodes)),
        heldBadgesProvider.overrideWith((ref) async => const <String>{}),
        closedRidesProvider.overrideWith((ref) async => (const <ClosedRide>[], const <String, String>{})),
      ]);
      // 좁은 폭에서는 알약 줄이 가로로 밀린다
      await tester.ensureVisible(find.text(t.collection.stations));
      await tester.pumpAndSettle();
      await tester.tap(find.text(t.collection.stations));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final goals = stationMilestones.toList();
      final done = goals.firstWhere((goal) => goal <= 250);
      final open = goals.firstWhere((goal) => goal > 250);
      final doneLabel = '${t.collection.stationGoal(n: countLabel(done))}, ${t.stats.kpi.complete}';
      final openScore = Score(numMeters: 250, denMeters: open, numUnits: 250, denUnits: open);
      final openLabel = '${t.collection.stationGoal(n: countLabel(open))}, ${percentLabel(openScore)}';
      expect(find.bySemanticsLabel(doneLabel), findsOneWidget, reason: '완주는 테두리 색만이 아니라 글로도 읽는다');
      expect(find.bySemanticsLabel(openLabel), findsOneWidget);
      // 누를 수 없는 칸은 버튼이 아니다
      expect(tester.getSemantics(find.bySemanticsLabel(doneLabel)).getSemanticsData().hasAction(SemanticsAction.tap), isFalse);
      handle.dispose();
    });
  }
}
