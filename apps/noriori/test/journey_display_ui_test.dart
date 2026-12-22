import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/features/record/controller/journey_controller.dart';
import 'package:noriori/features/record/controller/journey_display.dart';
import 'package:noriori/features/record/controller/journey_worker.dart' show ComboAnswer, journeyCalls;
import 'package:noriori/features/record/controller/record_list_controller.dart' show nodeNamesOnProvider;
import 'package:noriori/features/record/ui/journey_choice_tile.dart';
import 'package:noriori/features/record/ui/journey_detail.dart';
import 'package:noriori/features/record/ui/journey_screen.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

// 1.1.0 후보 표시: 시트(미니 띠·펼친 그림), 그림 누름(선택 해제·노드·조합 검증·대체), 「다른 경로 n」, 처음 쓰는 사용자 단순화
// (docs/research/v1.1.0-candidate-display.md, v1.1.0-display-impl.md).

const _ongoing = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);

/// 마름모 둘: a –r1(l1)·r2(l2)– b –r3(l3)·r4(l4)– z. 후보는 l1+l3(1번)·l2+l3(2번)·l1+l4(3번)이고, l2+l4는 후보 밖 조합이다.
const _routes = [
  ('r1', 'l1', ['a', 'c', 'b'], [2000, 2000]),
  ('r2', 'l2', ['a', 'd', 'b'], [2500, 2500]),
  ('r3', 'l3', ['b', 'e', 'z'], [2000, 2000]),
  ('r4', 'l4', ['b', 'f', 'z'], [3000, 3000]),
];

Network _network() {
  final edges = <NetEdge>[];
  final routeEdges = <NetRouteEdge>[];
  final stops = <NetStop>[];
  final attrs = <NetAttr>[];
  for (final (id, line, nodes, meters) in _routes) {
    for (var k = 0; k + 1 < nodes.length; k++) {
      final edge = '${id}_$k';
      edges.add(NetEdge(id: edge, n: edges.length + 1, from: nodes[k], to: nodes[k + 1], meters: meters[k]));
      routeEdges.add(NetRouteEdge(routeId: id, seq: k, edgeId: edge));
      attrs.add(NetAttr(edgeId: edge, lineId: line, operatorId: 'o', lineageId: 'lg-$line', carryoverGroup: 'c', period: _ongoing));
    }
    for (final (seq, node) in nodes.indexed) {
      stops.add(NetStop(routeId: id, seq: seq, node: node, kmCum: null, isStop: true, period: _ongoing));
    }
  }
  return Network(NetworkData(
    routes: [
      for (final (id, line, nodes, _) in _routes)
        NetRoute(id: id, lineId: line, role: 'main', fromNode: nodes.first, toNode: nodes.last, closed: false),
    ],
    edges: edges,
    routeEdges: routeEdges,
    stops: stops,
    attrs: attrs,
    lives: [for (final edge in edges) NetLife(edgeId: edge.id, suspended: false, period: _ongoing)],
    units: const [],
    publicNodes: const {'a', 'b', 'c', 'd', 'e', 'f', 'z'},
    nodeGroups: const {},
  ));
}

/// 좁은 폭·큰 글자에서 넘치기 쉽게 긴 이름을 준다.
const _names = {
  'a': 'Kokura Long Station',
  'b': 'Mojikō Retro Junction Station',
  'c': 'C',
  'd': 'D',
  'e': 'E',
  'f': 'F',
  'z': 'Yonezawa Long Terminal',
};

const _book = NameBook(
  lines: {
    'l1': 'Kagoshima Main Line (extended name)',
    'l2': 'Nippō Main Line (extended name)',
    'l3': 'San-yō Main Line (extended name)',
    'l4': 'Tōhoku Main Line (extended name)',
  },
  routes: {},
  operators: {},
);

/// 두 노선을 이은 경로(앞 노선 a→b, 뒤 노선 b→z).
Journey _pair(Journey like, int x, int y) {
  JourneyLeg leg(int i) {
    final (id, line, nodes, meters) = _routes[i];
    return JourneyLeg(lineId: line, routeId: id, from: nodes.first, to: nodes.last, meters: meters.fold(0, (a, b) => a + b));
  }

  return Journey(
    [leg(x), leg(y)],
    day: like.day,
    dated: like.dated,
    edges: [
      for (final i in [x, y]) [for (var k = 0; k + 1 < _routes[i].$3.length; k++) '${_routes[i].$1}_$k'],
    ],
  );
}

Future<List<BoundaryCall>> _calls(Network network, Journey journey) =>
    journeyCalls(network, (route, carry) async => const <SelectorLink>[], journey);

typedef _Setup = ({Network network, Journey first, Journey second, Journey third});

Future<_Setup> _setup() async {
  final network = _network();
  final first = planJourney(network, 'a', 'z', today: '2026-12-21') as Journey;
  return (network: network, first: first, second: _pair(first, 1, 2), third: _pair(first, 0, 3));
}

Future<void> _pump(
  WidgetTester tester,
  _Setup setup, {
  AppLocale locale = AppLocale.ko,
  double width = 360,
  double height = 2400,
  double scale = 1.0,
  bool single = false,
  JourneyEditSeed? edit,
  List<Override> overrides = const [],
}) async {
  LocaleSettings.setLocaleSync(locale);
  addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final network = setup.network;
  final journeys = [setup.first, if (!single) ...[setup.second, setup.third]];
  final calls = await tester.runAsync(() async => [for (final j in journeys) await _calls(network, j)]);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      networkProvider.overrideWithValue(network),
      nameBookProvider.overrideWithValue(_book),
      todayProvider.overrideWithValue('2026-12-21'),
      legLabelsProvider.overrideWith((ref, journey) async => [
            for (final leg in journey.legs) (line: _book.lines[leg.lineId]!, from: _names[leg.from]!, to: _names[leg.to]!),
          ]),
      boundaryLinksProvider.overrideWith((ref, key) async => (const <SelectorLink>[], const <SelectorLink>[])),
      journeyWorkerProvider.overrideWith((ref) async => null),
      journeyLinksProvider.overrideWithValue((route, carry) async => const <SelectorLink>[]),
      journeyChoicesProvider.overrideWith((ref, query) async => ChoicesAnswer(
            JourneyChoices(first: setup.first, others: [
              if (!single) ...[JourneyChoice(setup.second, ChoiceSlot.alt), JourneyChoice(setup.third, ChoiceSlot.sibling)],
            ]),
            calls!,
          )),
      routeMarksProvider.overrideWith((ref) async => RouteMarks.empty),
      sameNamedProvider.overrideWith((ref) async => const <String, String>{}),
      serviceNamesProvider.overrideWith((ref) async => const <String, String>{}),
      nodeNamesOnProvider.overrideWithValue((nodes, {date}) async => {for (final n in nodes) n: _names[n] ?? n}),
      ...overrides,
    ],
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
        home: edit != null
            ? JourneyScreen(edit: edit)
            : JourneyScreen(initialFrom: (node: 'a', name: _names['a']!), initialTo: (node: 'z', name: _names['z']!)),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

/// 노선 [line]을 지나는 갈래.
int _branchOf(Network network, List<Journey> journeys, String line) {
  final tree = buildRouteTree(network, journeys, from: 'a', to: 'z', day: journeys.first.day);
  return tree.branches.firstWhere((b) => b.steps.any((s) => s.lineId == line)).id;
}

Future<void> _openExpanded(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('journey-figure-entry')));
  await tester.pumpAndSettle();
}

bool _selected(WidgetTester tester, int i) => tester
    .widget<JourneyChoiceTile>(find.descendant(of: find.byKey(ValueKey('choice-tile-$i')), matching: find.byType(JourneyChoiceTile)))
    .selected;

FilledButton _saveButton(WidgetTester tester) => tester.widget<FilledButton>(find.byKey(const ValueKey('journey-save')));

void main() {
  testWidgets('시트는 처음에 접힘(미니 띠): 「펼치기」로 그림이 펼쳐지고, 접힘에서 타일을 누르면 고르고 닫힌다', (tester) async {
    final setup = await _setup();
    await _pump(tester, setup);
    final t = AppLocale.ko.buildSync().journey;
    // 상세 위의 경로 그림 입구
    expect(find.byKey(const ValueKey('journey-figure-entry')), findsOneWidget);
    await tester.tap(find.text(t.routeOf(i: 1, n: 3)));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('choice-mini')), findsOneWidget);
    expect(find.byKey(const ValueKey('choice-figure')), findsNothing);
    expect(find.byKey(const ValueKey('choice-done')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('choice-mini')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('choice-figure')), findsOneWidget);
    expect(find.byKey(const ValueKey('choice-done')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('choice-figure-collapse')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('choice-mini')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('choice-tile-1')));
    await tester.pumpAndSettle();
    expect(find.text(t.routesTitle), findsNothing);
    expect(find.text(t.routeOf(i: 2, n: 3)), findsOneWidget);
  });

  testWidgets('펼친 그림: 갈래를 누르면 목록이 따라 바뀌고 시트는 남는다, 노드를 누르면 아무것도 고르지 않는다', (tester) async {
    final setup = await _setup();
    await _pump(tester, setup);
    await _openExpanded(tester);
    expect(_selected(tester, 0), isTrue);
    final l2 = _branchOf(setup.network, [setup.first, setup.second, setup.third], 'l2');
    // l2 갈래를 품고 지금 경로와 가장 많이 겹치는 것은 2번(l2+l3). 다른 구간은 그대로라 알림이 없다
    await tester.tap(find.byKey(ValueKey('figure-hit-$l2')));
    await tester.pumpAndSettle();
    expect(_selected(tester, 1), isTrue);
    expect(find.byKey(const ValueKey('choice-notice')), findsNothing);
    // 노드(가운데 b)는 맨 위 층이고 누름을 먹는다
    await tester.tap(find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('figure-node-1-')));
    await tester.pumpAndSettle();
    expect(_selected(tester, 1), isTrue);
    await tester.tap(find.byKey(const ValueKey('choice-done')));
    await tester.pumpAndSettle();
    expect(find.text(AppLocale.ko.buildSync().journey.routeOf(i: 2, n: 3)), findsOneWidget);
  });

  testWidgets('지금 경로의 갈래를 다시 누르면 선택 해제: 「경로 미선택」, 저장 막힘. 목록에서 고르면 풀린다', (tester) async {
    final setup = await _setup();
    await _pump(tester, setup);
    final t = AppLocale.ko.buildSync().journey;
    await _openExpanded(tester);
    final l1 = _branchOf(setup.network, [setup.first, setup.second, setup.third], 'l1');
    await tester.tap(find.byKey(ValueKey('figure-hit-$l1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('choice-none')), findsOneWidget);
    expect(_selected(tester, 0), isFalse);
    expect(_selected(tester, 1), isFalse);
    await tester.tap(find.byKey(const ValueKey('choice-done')));
    await tester.pumpAndSettle();
    expect(find.text(t.noRoute), findsWidgets);
    expect(find.byKey(const ValueKey('journey-save-blocked')), findsOneWidget);
    expect(_saveButton(tester).onPressed, isNull);
    expect(find.byType(JourneyStationRow), findsNothing);
    await tester.tap(find.byKey(const ValueKey('journey-route-row')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('choice-tile-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('choice-done')));
    await tester.pumpAndSettle();
    expect(_saveButton(tester).onPressed, isNotNull);
    expect(find.byKey(const ValueKey('journey-save-blocked')), findsNothing);
  });

  testWidgets('후보 밖 조합: 검증하는 동안 목록·완료·저장이 막히고, 통과하면 「조합 경로」로 끝에 더해 고른다', (tester) async {
    final setup = await _setup();
    final combo = _pair(setup.first, 1, 3);
    final comboCalls = await _calls(setup.network, combo);
    final wait = Completer<ComboAnswer?>();
    await _pump(tester, setup, overrides: [comboVerifierProvider.overrideWithValue((query, steps, first) => wait.future)]);
    final t = AppLocale.ko.buildSync().journey;
    await _openExpanded(tester);
    // 2번(l2+l3)에서 l4를 누르면 l2+l4: 후보 밖 조합
    await tester.tap(find.byKey(const ValueKey('choice-tile-1')));
    await tester.pumpAndSettle();
    final l4 = _branchOf(setup.network, [setup.first, setup.second, setup.third], 'l4');
    await tester.tap(find.byKey(ValueKey('figure-hit-$l4')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('choice-pending')), findsOneWidget);
    expect(tester.widget<TextButton>(find.byKey(const ValueKey('choice-done'))).onPressed, isNull);
    wait.complete(ComboAnswer(ComboCheck.ok(combo), comboCalls));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('choice-pending')), findsNothing);
    expect(find.byKey(const ValueKey('choice-tile-3')), findsOneWidget);
    expect(_selected(tester, 3), isTrue);
    expect(find.text(t.comboTitle), findsOneWidget);
    expect(find.text(t.comboAdded(n: 4)), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('choice-done')));
    await tester.pumpAndSettle();
    expect(find.text(t.routeOf(i: 4, n: 4)), findsOneWidget);
    expect(_saveButton(tester).onPressed, isNotNull);
  });

  testWidgets('조합이 검증을 통과하지 못하면 그 갈래를 품은 후보로 가고, 함께 바뀐 구간을 알린다(되돌리기 없음)', (tester) async {
    final setup = await _setup();
    await _pump(tester, setup, overrides: [
      comboVerifierProvider.overrideWithValue((query, steps, first) async => const ComboAnswer(ComboCheck.failed(ComboFailure.undated), [])),
    ]);
    final t = AppLocale.ko.buildSync().journey;
    await _openExpanded(tester);
    await tester.tap(find.byKey(const ValueKey('choice-tile-1')));
    await tester.pumpAndSettle();
    final l4 = _branchOf(setup.network, [setup.first, setup.second, setup.third], 'l4');
    await tester.tap(find.byKey(ValueKey('figure-hit-$l4')));
    await tester.pumpAndSettle();
    // l4를 품은 후보 가운데 2번과 가장 많이 겹치는 3번(l1+l4)으로, a～b 구간도 바뀜
    expect(_selected(tester, 2), isTrue);
    expect(find.text(t.comboFallback(n: 3)), findsOneWidget);
    expect(find.text(t.alsoChanged(ranges: t.span(a: _names['a']!, b: _names['b']!))), findsOneWidget);
    expect(find.byKey(const ValueKey('choice-notice-close')), findsOneWidget);
    expect(find.widgetWithText(TextButton, AppLocale.ko.buildSync().record.undo), findsNothing);
  });

  testWidgets('상세: 「다른 경로 n」 칩을 누르면 그 후보를 강조한 채 그림을 펼친 시트가 열린다', (tester) async {
    final setup = await _setup();
    await _pump(tester, setup);
    final t = AppLocale.ko.buildSync().journey;
    // 출발(2번이 갈림)과 b(3번이 갈림)에 칩이 하나씩
    expect(find.text(t.otherRoutes(n: 1)), findsNWidgets(2));
    await tester.tap(find.byType(OtherRoutesChip).first);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('choice-figure')), findsOneWidget);
    final tile = tester.widget<JourneyChoiceTile>(
        find.descendant(of: find.byKey(const ValueKey('choice-tile-1')), matching: find.byType(JourneyChoiceTile)));
    expect(tile.highlighted, isTrue);
  });

  testWidgets('후보가 하나면 화살표·그림 입구·다른 경로 칩이 없다(처음 쓰는 사용자 단순화)', (tester) async {
    final setup = await _setup();
    await _pump(tester, setup, single: true);
    final t = AppLocale.ko.buildSync().journey;
    expect(find.byKey(const ValueKey('journey-figure-entry')), findsNothing);
    expect(find.byType(OtherRoutesChip), findsNothing);
    expect(find.descendant(of: find.byKey(const ValueKey('journey-route-row')), matching: find.byIcon(Icons.chevron_right)), findsNothing);
    // 역마다 한 줄: 승차·경계·하차
    expect(find.byType(JourneyStationRow), findsNWidgets(3));
    expect(find.text(t.stopBoard), findsOneWidget);
    expect(find.text(t.stopExit), findsOneWidget);
    expect(_saveButton(tester).onPressed, isNotNull);
  });

  for (final locale in AppLocale.values) {
    testWidgets('320폭·글자 2.0배: 상세·펼친 시트·조합 알림이 넘치지 않는다 (${locale.languageCode})', (tester) async {
      final setup = await _setup();
      await _pump(tester, setup, locale: locale, width: 320, height: 1600, scale: 2.0, overrides: [
        comboVerifierProvider.overrideWithValue((query, steps, first) async => const ComboAnswer(ComboCheck.failed(ComboFailure.undated), [])),
      ]);
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.byKey(const ValueKey('journey-figure-entry')));
      await _openExpanded(tester);
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.byKey(const ValueKey('choice-tile-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('choice-tile-1')));
      await tester.pumpAndSettle();
      final l4 = _branchOf(setup.network, [setup.first, setup.second, setup.third], 'l4');
      await tester.ensureVisible(find.byKey(ValueKey('figure-hit-$l4')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('figure-hit-$l4')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  group('운행 계통 고르기 시트', () {
    Future<String?> pumpSheet(WidgetTester tester, {AppLocale locale = AppLocale.ko, double width = 360, double scale = 1.0, String? tap}) async {
      LocaleSettings.setLocaleSync(locale);
      addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      String? result = 'unset';
      final t = locale.buildSync().journey;
      await tester.pumpWidget(TranslationProvider(
        child: MaterialApp(
          theme: appTheme(Brightness.light),
          locale: locale.flutterLocale,
          supportedLocales: AppLocaleUtils.supportedLocales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async => result = await showModalBottomSheet<String>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => ServicePickSheet(
                    title: t.span(a: _names['a']!, b: _names['z']!),
                    legal: _book.lines['l4']!,
                    current: 's2',
                    rows: [
                      for (var i = 0; i < 6; i++)
                        (
                          id: 's$i',
                          name: 'Very Long Through Service Name $i',
                          code: i.isEven ? 'J$i' : null,
                          shape: null,
                          color: 0x00AA55 + i,
                          span: t.span(a: _names['a']!, b: _names['z']!),
                          passes: 3 + i,
                          also: i == 1 ? t.span(a: _names['b']!, b: _names['z']!) : null,
                        ),
                    ],
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      if (tap != null) {
        await tester.ensureVisible(find.byKey(ValueKey('service-option-$tap')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(ValueKey('service-option-$tap')));
        await tester.pumpAndSettle();
      }
      return result;
    }

    testWidgets('「정하지 않음」은 맨 위 고정이고 빈 글을 돌려준다', (tester) async {
      final t = AppLocale.ko.buildSync().journey;
      await pumpSheet(tester);
      expect(find.text(t.serviceNone(line: _book.lines['l4']!)), findsOneWidget);
      expect(find.text(t.serviceTitle), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('service-option-none')));
      await tester.pumpAndSettle();
      expect(find.text(t.serviceTitle), findsNothing);
    });

    testWidgets('계통을 고르면 그 ID', (tester) async {
      expect(await pumpSheet(tester, tap: 's3'), 's3');
    });

    for (final locale in AppLocale.values) {
      testWidgets('320폭·글자 2.0배에서 넘치지 않는다 (${locale.languageCode})', (tester) async {
        await pumpSheet(tester, locale: locale, width: 320, scale: 2.0);
        expect(tester.takeException(), isNull);
      });
    }
  });

  test('사슬 줄 수: 덩어리 사이에서만 줄을 바꾸고, 줄보다 긴 덩어리는 안에서 바꾼다', () {
    ChainUnit unit(double w) => ChainUnit(w, const SizedBox());
    expect(chainLines([unit(40), unit(40)], 100), 1);
    expect(chainLines([unit(60), unit(60)], 100), 2);
    expect(chainLines([unit(250)], 100), 3);
    expect(chainLines(const [], 100), 1);
  });

  group('이어 탄 기록 전체 수정 화면 (v1.1.0-journey-list-design §4)', () {
    /// 하위 하나: 계통 [i]의 [from]→[to].
    Ride member(String id, int seq, int i, String from, String to,
        {String? date = '2026-12-20', bool fromAlighted = true, bool toAlighted = true, String? service}) {
      final (route, line, _, _) = _routes[i];
      return Ride(
        rideId: RideId(id),
        legs: [
          RideLeg(
            seq: 0,
            lineId: LineId(line),
            routeId: RouteId(route),
            fromNode: NodeId(from),
            toNode: NodeId(to),
            lineLabel: _book.lines[line]!,
            fromLabel: _names[from]!,
            toLabel: _names[to]!,
            shownServiceId: service,
          ),
        ],
        datasetVersion: 'e',
        createdAt: 1,
        updatedAt: 1,
        deviceId: 'd',
        dateInput: date,
        fromAlighted: fromAlighted,
        toAlighted: toAlighted,
        journeyId: const RideId('j'),
        journeySeq: seq,
      );
    }

    JourneyEditSeed seedOf(List<Ride> members) => JourneyEditSeed(key: 'j', members: members);
    List<Ride> plain({String? date = '2026-12-20'}) => [member('j', 0, 0, 'a', 'b', date: date), member('k', 1, 2, 'b', 'z', date: date)];
    VoidCallback? saveOf(WidgetTester tester) => tester.widget<TextButton>(find.byKey(const ValueKey('journey-edit-save'))).onPressed;
    final reset = find.byKey(const ValueKey('journey-edit-reset'));

    Future<void> openSheet(WidgetTester tester) async {
      await tester.ensureVisible(find.byKey(const ValueKey('journey-route-row')));
      await tester.tap(find.byKey(const ValueKey('journey-route-row')));
      await tester.pumpAndSettle();
    }

    for (final locale in AppLocale.values) {
      testWidgets('저장된 경로로 열린다: 빨간 카드 없이 바로 저장할 수 있고 좁은 폭·큰 글자에서 넘치지 않는다 (${locale.languageCode})', (tester) async {
        final setup = await _setup();
        await _pump(tester, setup, edit: seedOf(plain()), locale: locale, width: 320, scale: 1.4);
        final t = locale.buildSync().journey;
        expect(tester.takeException(), isNull);
        expect(find.text(t.editTitle), findsOneWidget);
        expect(saveOf(tester), isNotNull);
        expect(find.byKey(const ValueKey('journey-save')), findsNothing, reason: '「기록하기」는 없다');
        expect(find.byKey(const ValueKey('journey-edit-refused')), findsNothing);
        expect(reset, findsNothing, reason: '아직 고친 것이 없다');
        await openSheet(tester);
        expect(find.text(t.storedRoute), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.byKey(const ValueKey('choice-tile-1')));
        await tester.pumpAndSettle();
        expect(reset, findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('시트 첫 자리는 「저장된 경로」(칸 열이 같은 후보를 합침). 다른 후보 → 저장된 경로로 → 같은 후보를 다시 고를 수 있다', (tester) async {
      final setup = await _setup();
      await _pump(tester, setup, edit: seedOf(plain()));
      final t = AppLocale.ko.buildSync().journey;
      expect(find.text(t.routeOf(i: 1, n: 3)), findsOneWidget, reason: '번호는 같은 후보 것');
      await openSheet(tester);
      final stored = find.byKey(const ValueKey('choice-stored'));
      expect(tester.widget<ListTile>(stored).selected, isTrue);
      expect(find.byKey(const ValueKey('choice-tile-0')), findsNothing);
      expect(find.byKey(const ValueKey('choice-none')), findsNothing);
      for (var round = 0; round < 2; round++) {
        if (round > 0) await openSheet(tester);
        await tester.tap(find.byKey(const ValueKey('choice-tile-1')));
        await tester.pumpAndSettle();
        expect(find.text(t.routeOf(i: 2, n: 3)), findsOneWidget, reason: '$round번째');
        expect(saveOf(tester), isNotNull);
        await tester.tap(reset);
        await tester.pumpAndSettle();
        expect(find.text(t.routeOf(i: 1, n: 3)), findsOneWidget);
        expect(reset, findsNothing);
      }
      // 시트에서 저장된 경로로 돌아가는 길
      await openSheet(tester);
      await tester.tap(find.byKey(const ValueKey('choice-tile-2')));
      await tester.pumpAndSettle();
      await openSheet(tester);
      expect(tester.widget<ListTile>(stored).selected, isFalse);
      await tester.tap(stored);
      await tester.pumpAndSettle();
      expect(find.text(t.routeOf(i: 1, n: 3)), findsOneWidget);
    });

    testWidgets('저장된 경로가 후보에 없어도 기준이다: 고른 후보 없이 저장할 수 있다', (tester) async {
      final setup = await _setup();
      await _pump(tester, setup, edit: seedOf([member('j', 0, 1, 'a', 'b'), member('k', 1, 3, 'b', 'z')]));
      expect(saveOf(tester), isNotNull);
      expect(find.byType(JourneyStationRow), findsWidgets);
      await openSheet(tester);
      expect(tester.widget<ListTile>(find.byKey(const ValueKey('choice-stored'))).selected, isTrue);
      for (var i = 0; i < 3; i++) {
        expect(_selected(tester, i), isFalse);
      }
    });

    testWidgets('F1·F3: 날짜 모름과 출발 = 도착인 고리 여정도 거절 없이 열린다', (tester) async {
      final setup = await _setup();
      for (final members in [
        plain(date: null),
        [member('j', 0, 0, 'a', 'b'), member('k', 1, 1, 'b', 'a')],
      ]) {
        await _pump(tester, setup, edit: seedOf(members));
        expect(tester.takeException(), isNull);
        expect(saveOf(tester), isNotNull);
        expect(find.byKey(const ValueKey('journey-edit-refused')), findsNothing);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('겹친 묶음은 고르지 않은 채 저장을 막고, 후보를 고르면 풀린다. 끊김·짝 어긋남은 안내만 하고 저장된다', (tester) async {
      final setup = await _setup();
      final t = AppLocale.ko.buildSync().journey;
      await _pump(tester, setup, edit: seedOf([member('j', 0, 0, 'a', 'b'), member('k', 1, 2, 'b', 'z'), member('m', 1, 3, 'b', 'z')]));
      expect(find.text(t.overlapHint), findsOneWidget);
      expect(saveOf(tester), isNull);
      await openSheet(tester);
      expect(find.byKey(const ValueKey('choice-stored')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('choice-tile-0')));
      await tester.pumpAndSettle();
      expect(saveOf(tester), isNotNull);
      await tester.pumpWidget(const SizedBox());

      await _pump(tester, setup, edit: seedOf([member('j', 0, 0, 'a', 'c'), member('k', 1, 2, 'b', 'z')]));
      expect(tester.takeException(), isNull);
      expect(find.text(t.gapNote), findsOneWidget);
      expect(saveOf(tester), isNotNull);
      await tester.pumpWidget(const SizedBox());

      await _pump(tester, setup, edit: seedOf([member('j', 0, 0, 'a', 'b', toAlighted: false), member('k', 1, 2, 'b', 'z')]));
      expect(find.text(t.pairNote), findsOneWidget);
      expect(saveOf(tester), isNotNull);
    });

    testWidgets('날짜가 다르면 알리고, 덮지 않는 계통은 「정하지 않음」으로 바뀐다고 알린다 (F8·F14)', (tester) async {
      final setup = await _setup();
      final t = AppLocale.ko.buildSync().journey;
      await _pump(tester, setup,
          edit: seedOf([member('j', 0, 0, 'a', 'b', service: 's_gone'), member('k', 1, 2, 'b', 'z', date: '2026-12-19')]));
      expect(find.text(t.datesDiffer), findsOneWidget);
      expect(find.text(t.serviceCleared), findsOneWidget);
    });

    testWidgets('경계를 바꾸면 고친 것이다: 닫을 때 묻고, 「저장된 경로로」가 경계까지 되돌린다', (tester) async {
      final setup = await _setup();
      await _pump(tester, setup, edit: seedOf(plain()));
      final toggle = find.byType(Switch);
      expect(tester.widget<Switch>(toggle).value, isTrue);
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(tester.widget<Switch>(toggle).value, isFalse);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      final t = AppLocale.ko.buildSync().editRide;
      expect(find.text(t.discardTitle), findsOneWidget);
      await tester.tap(find.text(t.keepEditing));
      await tester.pumpAndSettle();
      await tester.tap(reset);
      await tester.pumpAndSettle();
      expect(tester.widget<Switch>(toggle).value, isTrue);
    });
  });
}
