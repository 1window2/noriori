import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/features/stats/controller/stats_controller.dart';
import 'package:noriori/features/stats/ui/stats_screen.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart' show NameBook;

import 'shown_text.dart';

const _ongoing = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);

/// 노선 l(e1 1 km, e2 3 km). 역 a·b·c는 저마다 한 역 묶음이다.
Network _network() => Network(
      const NetworkData(
        routes: [],
        // 연도 기준 지나간 역은 그해 분모에 들고 그해 말까지 탄 구간의 끝 역만 센다(yearRiddenNodes)
        edges: [NetEdge(id: 'e1', n: 1, from: 'a', to: 'b', meters: 1000), NetEdge(id: 'e2', n: 2, from: 'b', to: 'c', meters: 3000)],
        routeEdges: [],
        stops: [],
        attrs: [
          NetAttr(edgeId: 'e1', lineId: 'l', operatorId: 'o', lineageId: 'lg', carryoverGroup: 'c', period: _ongoing),
          NetAttr(edgeId: 'e2', lineId: 'l', operatorId: 'o', lineageId: 'lg', carryoverGroup: 'c', period: _ongoing),
        ],
        lives: [],
        units: [
          NetUnit(n: 1, key: 'lg:e1', carryover: true, edgeId: 'e1', meters: 1000, normal: true, period: _ongoing),
          NetUnit(n: 2, key: 'lg:e2', carryover: true, edgeId: 'e2', meters: 3000, normal: true, period: _ongoing),
        ],
        publicNodes: {'a', 'b', 'c'},
        nodeGroups: {'a': 'ga', 'b': 'gb', 'c': 'gc'},
        operators: [NetOperator(id: 'o', category: 'jr')],
        lineOrder: ['l'],
        floorDate: '2020-01-01',
      ),
    );

Future<void> _pump(WidgetTester tester) async {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    TranslationProvider(
      child: ProviderScope(
        overrides: [
          networkProvider.overrideWithValue(_network()),
          nameBookProvider.overrideWithValue(const NameBook(lines: {'l': '시험선'}, routes: {}, operators: {'o': '시험철도'})),
          todayProvider.overrideWithValue('2026-11-02'),
          // e1은 2024년에, e2는 2026년에 탔다
          unitHitsProvider.overrideWith((ref) => Stream.value(const {1: '2024-05-01', 2: '2026-10-01'})),
          riddenNodesProvider.overrideWith((ref) => Stream.value(const {'a', 'b', 'c'})),
          riddenNodeHisProvider.overrideWith((ref) => Stream.value(const {'a': '2024-05-01', 'b': '2024-05-01', 'c': '2026-10-01'})),
          monthNewMetersProvider.overrideWithValue(1500),
          totalKm10Provider.overrideWith((ref) => Stream.value(123)),
          stationMarksProvider.overrideWithValue(const StationMarks(steppedGroups: {1, 2})),
        ],
        child: MaterialApp(theme: appTheme(Brightness.light), home: const Scaffold(body: StatsScreen())),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// 지나간 역 숫자 카드의 값.
String _stations(WidgetTester tester) {
  final card = find.ancestor(of: find.text('지나간 역'), matching: find.byType(Column)).first;
  return tester.widget<Text>(find.descendant(of: card, matching: find.byType(Text)).first).data!;
}

Future<void> _pickYear(WidgetTester tester, int year) async {
  await tester.tap(find.text('연도'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('$year년'));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => LocaleSettings.setLocaleSync(AppLocale.ko));

  test('연도 기준의 지나간 역은 그해 말까지 끝난 기록의 역만 센다', () {
    const his = {'a': '2024-05-01', 'b': '2025-12-31', 'c': '2026-01-01', 'd': null};
    const groups = {'a': 'g1', 'b': 'g1', 'c': 'g2'};
    expect(passedStationCount(his, groups, const BasisYear(2024)), 1);
    expect(passedStationCount(his, groups, const BasisYear(2025)), 1);
    expect(passedStationCount(his, groups, const BasisYear(2026)), 2);
    // 현행·역대는 날짜를 보지 않는다. 묶음 없는 역은 제 이름으로 센다
    expect(passedStationCount(his, groups, const BasisCurrent()), 3);
    expect(passedStationCount(his, groups, const BasisAllTime()), 3);
  });

  test('연도 기준의 지나간 역은 그해 철도망에 없던 역(날짜 모름 폐선 기록)을 뺀다', () {
    // 1994년에 폐지된 칸 x–y를 날짜 모름으로 탄 기록. 2020년의 철도망에는 c·d만 있다
    const his = {'x': '1994-08-31', 'y': '1994-08-31', 'c': '2019-05-01'};
    expect(passedStationCount(his, const {}, const BasisYear(2020), yearNodes: const {'c', 'd'}), 1);
    expect(passedStationCount(his, const {}, const BasisYear(1994), yearNodes: const {'x', 'y', 'c', 'd'}), 2);
    // 현행·역대는 철도망 집합을 보지 않는다
    expect(passedStationCount(his, const {}, const BasisAllTime(), yearNodes: const {'c', 'd'}), 3);
    expect(passedStationCount(his, const {}, const BasisCurrent(), yearNodes: const {'c', 'd'}), 3);
  });

  testWidgets('현행 기준은 이번 달·누적 탑승 거리·방문을 보이고 지나간 역은 전체다', (tester) async {
    await _pump(tester);
    expect(findShownContaining('이번 달 +1.5 km'), findsOneWidget);
    expect(findShownContaining('누적 탑승 거리 12.3 km'), findsOneWidget);
    expect(findShownContaining('타고 내렸거나 들른 역 2곳'), findsOneWidget);
    expect(_stations(tester), '3');
  });

  testWidgets('역대(폐선 포함) 기준도 누적 값을 보인다', (tester) async {
    await _pump(tester);
    await tester.tap(find.text('폐선 포함'));
    await tester.pumpAndSettle();
    expect(findShownContaining('이번 달 +1.5 km'), findsOneWidget);
    expect(findShownContaining('누적 탑승 거리 12.3 km'), findsOneWidget);
    expect(findShownContaining('타고 내렸거나 들른 역 2곳'), findsOneWidget);
    expect(_stations(tester), '3');
  });

  testWidgets('연도 기준은 올해를 골라도 누적 값을 숨기고 지나간 역은 그해 말까지다', (tester) async {
    await _pump(tester);
    await _pickYear(tester, 2026);
    expect(findShownContaining('이번 달'), findsNothing);
    expect(findShownContaining('누적 탑승 거리'), findsNothing);
    expect(findShownContaining('타고 내렸거나 들른 역'), findsNothing);
    expect(_stations(tester), '3');

    await tester.tap(find.text('2026'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2024년'));
    await tester.pumpAndSettle();
    expect(findShownContaining('누적 탑승 거리'), findsNothing);
    expect(_stations(tester), '2');
  });

  // 14회차: 입구 다섯 줄은 현행·폐선 포함·연도 어디서나 보이고 수집 배지·가 본 역 수는 기간 없는 누적 값이다
  Future<void> expectEntries(WidgetTester tester) async {
    final ko = AppLocale.ko.buildSync();
    for (final label in [ko.remaining.title, ko.collection.title, ko.years.title, ko.years.activity, ko.visits.title]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    // 수집 배지 수: 누적 지나간 역 3곳 기준(배지 0개). 가 본 역: 누적 2곳
    expect(find.text(ko.stats.badges(n: badgeCount(held: const {}, stations: 3))), findsOneWidget);
    expect(find.text(ko.visits.count(n: 2)), findsOneWidget);
  }

  testWidgets('입구 다섯 줄은 폐선 포함에서도 보인다', (tester) async {
    await _pump(tester);
    await expectEntries(tester);
    await tester.tap(find.text('폐선 포함'));
    await tester.pumpAndSettle();
    await expectEntries(tester);
  });

  testWidgets('입구 다섯 줄은 연도 기준에서도 보이고 값은 누적이다', (tester) async {
    await _pump(tester);
    await _pickYear(tester, 2024);
    // 연도 숫자 카드는 그해 말까지(2곳)지만 입구의 값은 누적이다
    expect(_stations(tester), '2');
    await expectEntries(tester);
  });
}
