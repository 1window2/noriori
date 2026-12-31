import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:noriori/features/record/controller/record_list_controller.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/theme/tokens.dart';
import 'package:noriori/features/record/controller/hub_visit_controller.dart';
import 'package:noriori/features/record/controller/ride_query_controller.dart' show rideRolesAtStationProvider, ridesLocation;
import 'package:noriori/features/record/ui/map_sheets.dart';
import 'package:noriori/features/record/ui/station_visits.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import 'shown_text.dart';
import 'whole_words.dart';

// 역 상세 머리글 아래의 내 기록 띠: 「가 봤음」 토글과 지난 기록 (DESIGN §8.4).

const _hub = 'sh_x1';
const _unit = StationUnit(key: _hub, nodes: {'x1', 'x2'}, main: 'x1', hub: _hub);
const _single = StationUnit(key: 'x1', nodes: {'x1'}, main: 'x1');
const _strip = StationRecordStrip(unit: _unit, name: '역');

NetAttr _attr(String edge, String line) => NetAttr(
      edgeId: edge,
      lineId: line,
      operatorId: 'o',
      lineageId: 'lg-$line',
      carryoverGroup: 'c-$line',
      period: const NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate),
    );

final _network = Network(
  NetworkData(
    routes: const [],
    edges: const [NetEdge(id: 'e1', n: 1, from: 'x1', to: 'y', meters: 100)],
    routeEdges: const [],
    stops: const [],
    attrs: [_attr('e1', 'a'), _attr('e1', 'b')],
    lives: const [],
    units: const [],
    publicNodes: const {},
    nodeGroups: const {},
    lineOrder: const ['a', 'b'],
  ),
);

HubVisitState _state({
  Set<RailTone> tones = const {RailTone.jr, RailTone.other},
  Set<RailTone> toned = const {},
  Set<RailTone> locked = const {},
  List<HubVisitRow> visits = const [],
}) =>
    HubVisitState(
      hub: _hub,
      nodes: const ['x1', 'x2'],
      tones: tones,
      representatives: {for (final tone in tones) tone: tone == RailTone.jr ? 'x1' : 'x2'},
      wholeNode: 'x1',
      visits: visits,
      toned: toned,
      whole: false,
      locked: locked,
    );

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  AppLocale locale = AppLocale.ko,
  double scale = 1.0,
  double width = 360,
  List<Override> overrides = const [],
}) async {
  LocaleSettings.setLocaleSync(locale);
  addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
  tester.view.physicalSize = Size(width, 720);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: TranslationProvider(
        child: MaterialApp(
          theme: appTheme(Brightness.light),
          locale: locale.flutterLocale,
          supportedLocales: AppLocaleUtils.supportedLocales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Scaffold(body: child),
        ),
      ),
    ),
  );
  await tester.pump();
}

/// 토글 앞의 원이 찼는가.
bool _filled(WidgetTester tester, String label) {
  final row = find.ancestor(of: find.text(label), matching: find.byType(Row)).first;
  final dot = tester.widgetList<Container>(find.descendant(of: row, matching: find.byType(Container))).map((c) => c.decoration).whereType<BoxDecoration>().firstWhere((d) => d.shape == BoxShape.circle);
  return dot.color != null;
}

Color _tone(WidgetTester tester, String label) {
  final row = find.ancestor(of: find.text(label), matching: find.byType(Row)).first;
  final dot = tester.widgetList<Container>(find.descendant(of: row, matching: find.byType(Container))).map((c) => c.decoration).whereType<BoxDecoration>().firstWhere((d) => d.shape == BoxShape.circle);
  return (dot.border! as Border).top.color;
}

/// 방문도 예정도 없는 자리. [rides]는 그 역의 지난 기록이다.
List<Override> _bare(HubVisitState state, {Map<RideId, NodeRole> rides = const {}}) => [
      networkProvider.overrideWithValue(_network),
      visitsProvider.overrideWith((ref) => Stream.value(const <VisitSummary>[])),
      alightedNodesProvider.overrideWith((ref) => Stream.value(const <String>{})),
      plannedRideIdsProvider.overrideWithValue(const {}),
      rideRolesAtStationProvider.overrideWith((ref, station) => Stream.value(rides)),
      hubVisitProvider(_hub).overrideWithValue(state),
      todayProvider.overrideWithValue('2026-12-19'),
    ];

void main() {
  // 시험 기본 글꼴은 글자마다 1em이라 실기기보다 넓다. 앱 글꼴을 실어 폭을 실기기와 같게 잰다
  setUpAll(loadAppFont);

  for (final locale in AppLocale.values) {
    for (final scale in const [1.0, maxTextScale]) {
      testWidgets('${locale.languageCode} 320 × $scale: 두 토글과 지난 기록·예정 기록이 한 줄에 들어간다', (tester) async {
        await _pump(tester, const Column(children: [_strip]), locale: locale, scale: scale, width: 320, overrides: [
          networkProvider.overrideWithValue(_network),
          visitsProvider.overrideWith((ref) => Stream.value(const <VisitSummary>[])),
          alightedNodesProvider.overrideWith((ref) => Stream.value(const <String>{})),
          plannedRideIdsProvider.overrideWithValue({const RideId('c')}),
          rideRolesAtStationProvider(_hub).overrideWith((ref) => Stream.value({for (var i = 0; i < 1234; i++) RideId('$i'): NodeRole.passed, const RideId('c'): NodeRole.alighted})),
          hubVisitProvider(_hub).overrideWithValue(_state(locked: const {RailTone.jr, RailTone.other})),
          todayProvider.overrideWithValue('2026-12-19'),
        ]);
        await tester.pump();
        expect(tester.takeException(), isNull);
        final strip = tester.getRect(find.byType(StationRecordStrip));
        expect(strip.height, inInclusiveRange(48, 50));
        final common = locale.buildSync().common;
        final buttons = [for (final label in [common.jr, common.nonJr]) find.ancestor(of: find.text(label), matching: find.byType(InkWell))];
        for (final button in buttons) {
          expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
          expect(tester.getSize(button).width, greaterThanOrEqualTo(48));
        }
        expect(tester.getRect(buttons[0]).right, lessThanOrEqualTo(tester.getRect(buttons[1]).left));
        expect(findShownContaining('1234'), findsOneWidget);
        expect(tester.getRect(find.byIcon(Icons.chevron_right)).right, lessThanOrEqualTo(320));
      });
    }
  }

  for (final locale in AppLocale.values) {
    for (final width in const [390.0, 320.0]) {
      for (final count in const [0, 99]) {
        testWidgets('${locale.languageCode} $width × 1.2, 지난 기록 $count건: 두 토글 앞이나 위에 「가 봤음」이 온전히 보이고 겹치거나 넘치지 않는다', (tester) async {
          await _pump(tester, const Column(children: [_strip]), locale: locale, scale: 1.2, width: width, overrides: [
            ..._bare(_state(locked: const {RailTone.jr, RailTone.other}), rides: {for (var i = 0; i < count; i++) RideId('$i'): NodeRole.alighted}),
          ]);
          await tester.pump();
          expect(tester.takeException(), isNull);
          final t = locale.buildSync();
          final lead = tester.getRect(find.text(t.station.visited));
          final jr = tester.getRect(find.text(t.common.jr)), other = tester.getRect(find.text(t.common.nonJr));
          expect(lead.left, 20);
          expect(tester.renderObject<RenderParagraph>(find.descendant(of: find.text(t.station.visited), matching: find.byType(RichText))).size.width, lessThan(100));
          expect(lead.right <= jr.left - 20 || lead.bottom <= jr.top + 2, isTrue, reason: '$lead $jr');
          expect(jr.right, lessThan(other.left));
          expect(tester.getSize(find.byType(StationRecordStrip)).height, inInclusiveRange(48, 50));
          expect(find.byIcon(Icons.lock_outline), findsNWidgets(2));
          if (count == 0) {
            expect(lead.center.dy, closeTo(jr.center.dy, 1), reason: '자리가 남으면 한 줄이다');
          } else {
            final rides = tester.getRect(findShown(t.station.rides(n: count)));
            expect(rides.left, greaterThan(other.right));
            expect(rides.center.dy, closeTo(jr.center.dy, 1));
            expect(tester.getRect(find.byIcon(Icons.chevron_right)).right, lessThanOrEqualTo(width));
          }
        });
      }
    }
  }

  testWidgets('켜짐·꺼짐·잠김을 원과 자물쇠, 접근성 토글 상태로 알린다', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester, _strip, overrides: _bare(_state(locked: const {RailTone.jr})));
    await tester.pump();
    expect(find.byIcon(Icons.lock_outline), findsOneWidget);
    expect(_filled(tester, 'JR'), isTrue);
    expect(_filled(tester, 'JR 외'), isFalse);
    final hint = AppLocale.ko.buildSync().mapSheet.visitedHint;
    expect(
      tester.getSemantics(find.bySemanticsLabel('이 역에 가 봤음 · JR')),
      matchesSemantics(label: '이 역에 가 봤음 · JR', hint: hint, hasEnabledState: true, isEnabled: true, hasToggledState: true, isToggled: true, hasTapAction: true),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('이 역에 가 봤음 · JR 외')),
      matchesSemantics(label: '이 역에 가 봤음 · JR 외', hint: hint, hasEnabledState: true, isEnabled: true, hasToggledState: true, isToggled: false, hasTapAction: true),
    );
    // 잠긴 갈래를 누르면 기록에서 고치라는 안내가 뜬다
    await tester.tap(find.text('JR'));
    await tester.pump();
    expect(findShown(AppLocale.ko.buildSync().lineDetail.visitByRide), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('한 갈래만 서는 환승역은 토글 하나이고 그 갈래 색이다. 기록이 없으면 오른쪽은 비어 있다', (tester) async {
    await _pump(tester, _strip, overrides: _bare(_state(tones: const {RailTone.jr}, visits: const [(id: 'v', node: 'x1', tone: null)])));
    await tester.pump();
    expect(find.text('JR'), findsNothing);
    expect(find.text('가 봤음'), findsOneWidget);
    expect(_tone(tester, '가 봤음'), AppTokens.light.lineRiddenJr);
    expect(find.byIcon(Icons.chevron_right), findsNothing);
  });

  testWidgets('지난 기록을 누르면 그 역의 기록으로 가고, 잠긴 토글의 안내도 같은 곳으로 보낸다', (tester) async {
    LocaleSettings.setLocaleSync(AppLocale.ko);
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (context, state) => const Scaffold(body: StationRecordStrip(unit: _single, name: '시부야'))),
      GoRoute(path: '/rides', builder: (context, state) => Scaffold(body: Text('목록 ${state.uri}'))),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        networkProvider.overrideWithValue(_network),
        todayProvider.overrideWithValue('2026-12-19'),
        visitsProvider.overrideWith((ref) => Stream.value(const <VisitSummary>[])),
        alightedNodesProvider.overrideWith((ref) => Stream.value({'x1'})),
        plannedRideIdsProvider.overrideWithValue({const RideId('c')}),
        rideRolesAtStationProvider('x1').overrideWith(
          (ref) => Stream.value({const RideId('a'): NodeRole.passed, const RideId('b'): NodeRole.alighted, const RideId('c'): NodeRole.alighted}),
        ),
      ],
      child: TranslationProvider(child: MaterialApp.router(theme: appTheme(Brightness.light), routerConfig: router)),
    ));
    await tester.pumpAndSettle();
    final location = ridesLocation(station: 'x1', title: '시부야');
    // 탄 기록과 예정 기록을 나눠 센다
    await tester.tap(find.text('지난 기록 2건 · +예정 1'));
    await tester.pumpAndSettle();
    expect(find.text('목록 $location'), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();
    await tester.tap(find.text('가 봤음'));
    await tester.pumpAndSettle();
    expect(findShown(AppLocale.ko.buildSync().lineDetail.visitByRide), findsOneWidget);
    await tester.tap(find.text('기록 보기'));
    await tester.pumpAndSettle();
    expect(find.text('목록 $location'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('방문 목록은 갈래를 고른 방문에 JR·JR 외 꼬리표를 단다', (tester) async {
    await _pump(
      tester,
      const VisitListView(),
      overrides: [
        visitsProvider.overrideWith((ref) => Stream.value(const [
              VisitSummary(visitId: VisitId('a'), node: 'x1', label: '역 가', tone: RailTone.jr),
              VisitSummary(visitId: VisitId('b'), node: 'x2', label: '역 나', tone: RailTone.other),
              VisitSummary(visitId: VisitId('c'), node: 'y', label: '역 다'),
            ])),
      ],
    );
    await tester.pumpAndSettle();
    expect(find.text('JR'), findsOneWidget);
    expect(find.text('JR 외'), findsOneWidget);
    expect(find.text('역 다'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
