import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/widgets/text_rules.dart';
import 'package:noriori/app/widgets/name_value_text.dart';
import 'package:noriori/features/record/controller/journey_controller.dart';
import 'package:noriori/features/record/controller/journey_display.dart';
import 'package:noriori/features/record/controller/journey_worker.dart' show ComboAnswer, journeyCalls;
import 'package:noriori/features/record/controller/line_search_controller.dart';
import 'package:noriori/features/record/controller/record_list_controller.dart' show nodeNamesOnProvider;
import 'package:noriori/features/record/ui/journey_choice_tile.dart';
import 'package:noriori/features/record/ui/journey_detail.dart';
import 'package:noriori/features/record/ui/journey_screen.dart';
import 'package:noriori/features/record/ui/line_mark.dart';
import 'package:noriori/features/record/ui/session_date.dart';
import 'package:noriori/features/record/ui/route_mini_map.dart';
import 'package:noriori/features/record/ui/route_strip.dart';
import 'package:noriori/features/record/ui/walk_text.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import 'shown_text.dart';

// 1.1.0 후보 표시: 시트(미니 띠·펼친 그림), 그림 누름(선택 해제·노드·조합 검증·대체), 「다른 경로 n」, 처음 쓰는 사용자 단순화
// (DESIGN §6.1).

const _ongoing = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);

/// 마름모 둘: a –r1(l1)·r2(l2)– b –r3(l3)·r4(l4)– z. 후보는 l1+l3(1번)·l2+l3(2번)·l1+l4(3번)이고, l2+l4는 후보 밖 조합이다.
const _routes = [
  ('r1', 'l1', ['a', 'c', 'b'], [2000, 2000]),
  ('r2', 'l2', ['a', 'd', 'b'], [2500, 2500]),
  ('r3', 'l3', ['b', 'e', 'z'], [2000, 2000]),
  ('r4', 'l4', ['b', 'f', 'z'], [3000, 3000]),
];

Network _network({List<NetService> services = const []}) {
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
    services: services,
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

Future<_Setup> _setup({List<NetService> services = const []}) async {
  final network = _network(services: services);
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
  bool settle = true,
  Future<Map<String, String>> Function(Iterable<String> nodes)? namesOf,
  Future<ChoicesAnswer?>? choices,
  ChoicesAnswer? Function(List<List<BoundaryCall>> calls)? choicesOf,
  Future<void>? labelsReady,
  JourneyEditSeed? edit,
  List<({String node, String name})> via = const [],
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
      legLabelsProvider.overrideWith((ref, journey) async {
        if (labelsReady != null) await labelsReady;
        return [
          for (final leg in journey.legs) (line: _book.lines[leg.lineId]!, from: _names[leg.from]!, to: _names[leg.to]!),
        ];
      }),
      boundaryLinksProvider.overrideWith((ref, key) async => (const <SelectorLink>[], const <SelectorLink>[])),
      journeyWorkerProvider.overrideWith((ref) async => null),
      journeyLinksProvider.overrideWithValue((route, carry) async => const <SelectorLink>[]),
      journeyChoicesProvider.overrideWith((ref, query) async => choices != null ? await choices : choicesOf != null ? choicesOf(calls!) : ChoicesAnswer(
            JourneyChoices(first: setup.first, others: [
              if (!single) ...[JourneyChoice(setup.second, ChoiceSlot.alt), JourneyChoice(setup.third, ChoiceSlot.sibling)],
            ]),
            calls!,
          )),
      routeMarksProvider.overrideWith((ref) async => RouteMarks.empty),
      sameNamedProvider.overrideWith((ref) async => SameNames.none),
      serviceNamesProvider.overrideWith((ref) async => const <String, String>{}),
      nodeNamesOnProvider.overrideWithValue(
          (nodes, {date}) async => namesOf != null ? await namesOf(nodes) : {for (final n in nodes) n: _names[n] ?? n}),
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
            : JourneyScreen(initialFrom: (node: 'a', name: _names['a']!), initialTo: (node: 'z', name: _names['z']!), initialVia: via),
      ),
    ),
  ));
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }
}

/// 노선 [line]을 지나는 갈래.
int _branchOf(Network network, List<Journey> journeys, String line) {
  final tree = buildRouteTree(network, journeys, from: 'a', to: 'z', day: journeys.first.day);
  return tree.branches.firstWhere((b) => b.steps.any((s) => s.lineId == line)).id;
}

Future<void> _openExpanded(WidgetTester tester) async {
  // 낮은 화면에서는 입구가 아래에 있어 아직 만들어지지 않았다
  await tester.scrollUntilVisible(find.byKey(const ValueKey('journey-figure-entry')), 60, scrollable: find.byType(Scrollable).first);
  await tester.ensureVisible(find.byKey(const ValueKey('journey-figure-entry')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('journey-figure-entry')));
  await tester.pumpAndSettle();
}

bool _selected(WidgetTester tester, int i) => tester
    .widget<JourneyChoiceTile>(find.descendant(of: find.byKey(ValueKey('choice-tile-$i')), matching: find.byType(JourneyChoiceTile)))
    .selected;

/// 저장하면 메모가 사라지거나 옮겨진다고 되묻는 명령.
class _AskingCommands extends JourneyCommands {
  const _AskingCommands(super._ref, this.rides);

  final List<Ride> rides;

  @override
  Future<JourneyEditOutcome> saveEdit(JourneyEditSeed seed, Journey journey,
          {required bool stored,
          required String? date,
          required bool dateTouched,
          required List<bool> alight,
          List<String?> services = const [],
          List<String?>? trains, Set<String> announced = const {},
          bool confirmed = false}) async =>
      JourneyEditConfirm(lost: rides, moved: rides);
}

FilledButton _saveButton(WidgetTester tester) => tester.widget<FilledButton>(find.byKey(const ValueKey('journey-save')));

/// [tile] 안 사슬의 글 토막마다의 (글, 굵기, 색). 구분자는 뺀다.
List<(String, FontWeight?, Color?)> _chainSpans(WidgetTester tester, Finder tile) {
  final out = <(String, FontWeight?, Color?)>[];
  final chain = find.descendant(of: tile, matching: find.byType(ChainView));
  for (final rich in tester.widgetList<RichText>(find.descendant(of: chain, matching: find.byType(RichText)))) {
    rich.text.visitChildren((span) {
      if (span is TextSpan && span.text != null && span.text!.trim() != '›') out.add((span.text!.trim(), span.style?.fontWeight, span.style?.color));
      return true;
    });
  }
  return out;
}

/// 여섯 구간 가운데 앞 넷이 1번과 같은 2번 후보. 경계 [i]의 꼴은 [markOf], 구간의 색은 [colorOf]다.
ChoiceView _sixLines(_Setup setup, StopMark Function(int i) markOf, {int? Function(int i)? colorOf, int stopCount = 0}) => ChoiceView(
      index: 1,
      journey: setup.second,
      calls: const [],
      labels: const [],
      marks: const [],
      segments: [
        for (var i = 0; i < 6; i++)
          DisplaySegment(
            first: i,
            last: i,
            name: 'Line $i',
            mark: LegMark(run: i, source: LegMarkSource.legal, lineId: 'l$i', shownLineId: 'l$i'),
            meters: 1,
            hues: [(meters: 1, color: colorOf?.call(i))],
            key: '$i',
          ),
      ],
      stops: [for (var i = 0; i < 5; i++) ChainStop(node: 'n$i', name: 'Stop $i', mark: markOf(i), via: markOf(i) == StopMark.via)],
      combined: false,
      estimated: false,
      steps: const [],
      stopCount: stopCount,
    )
      ..diff = {4, 5}
      ..same = {0: 4};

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

  testWidgets('조합을 더해 목록을 다시 읽는 동안 1번이 고른 것처럼 보이지 않고, 목록이 오면 새 후보가 화면에 보인다', (tester) async {
    final setup = await _setup();
    final combo = _pair(setup.first, 1, 3);
    final comboCalls = await _calls(setup.network, combo);
    final gate = Completer<void>();
    var added = false;
    // 낮은 화면: 펼친 그림 아래 목록 끝의 새 후보는 끌어 올려야 보인다
    await _pump(tester, setup, height: 640, overrides: [
      comboVerifierProvider.overrideWithValue((query, steps, first) async => ComboAnswer(ComboCheck.ok(combo), comboCalls)),
    ], namesOf: (nodes) async {
      // 조합을 더한 뒤의 다시 읽기만 붙잡아 둔다
      if (added) await gate.future;
      return {for (final n in nodes) n: _names[n] ?? n};
    });
    await _openExpanded(tester);
    await tester.ensureVisible(find.byKey(const ValueKey('choice-tile-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('choice-tile-1')));
    await tester.pumpAndSettle();
    final l4 = _branchOf(setup.network, [setup.first, setup.second, setup.third], 'l4');
    await tester.ensureVisible(find.byKey(ValueKey('figure-hit-$l4')));
    await tester.pumpAndSettle();
    added = true;
    await tester.tap(find.byKey(ValueKey('figure-hit-$l4')));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 60));
      expect(_selected(tester, 0), isFalse, reason: '1번이 잠깐 골라지면 안 된다');
      expect(_selected(tester, 1), isTrue);
    }
    expect(find.byKey(const ValueKey('choice-pending')), findsOneWidget, reason: '목록이 올 때까지 완료·저장이 막힌다');
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('choice-pending')), findsNothing);
    expect(_selected(tester, 3), isTrue);
    final tile = tester.getRect(find.byKey(const ValueKey('choice-tile-3')));
    expect(tile.top, greaterThanOrEqualTo(0));
    expect(tile.top, lessThan(640 - 40), reason: '새 후보가 화면 안에 있다');
  });

  testWidgets('조합을 확인하는 동안 시트를 닫고 날짜를 바꾸면, 늦게 온 답이 새 날짜의 고른 경로와 알림을 바꾸지 않는다', (tester) async {
    final setup = await _setup();
    final wait = Completer<ComboAnswer?>();
    await _pump(tester, setup, overrides: [comboVerifierProvider.overrideWithValue((query, steps, first) => wait.future)]);
    final t = AppLocale.ko.buildSync();
    await _openExpanded(tester);
    await tester.tap(find.byKey(const ValueKey('choice-tile-1')));
    await tester.pumpAndSettle();
    final l4 = _branchOf(setup.network, [setup.first, setup.second, setup.third], 'l4');
    await tester.tap(find.byKey(ValueKey('figure-hit-$l4')));
    await tester.pump(const Duration(milliseconds: 300));
    // 진행 표시가 돌고 있어 pumpAndSettle을 쓰지 않는다
    Navigator.of(tester.element(find.byKey(const ValueKey('choice-pending')))).pop();
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    await tester.tap(find.text(t.session.dateTitle));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.session.dateUnknown).last);
    await tester.pumpAndSettle();
    expect(find.text(t.journey.routeOf(i: 2, n: 3)), findsOneWidget);
    // 통과하지 못한 답이라 옛 질의에서는 l4를 품은 3번으로 가려 했다
    wait.complete(null);
    await tester.pumpAndSettle();
    expect(find.text(t.journey.routeOf(i: 2, n: 3)), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('journey-route-row')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('choice-notice')), findsNothing);
  });

  testWidgets('시트를 닫은 사이에 온 알림은 다시 열면 보이고 6초 뒤 사라진다', (tester) async {
    final setup = await _setup();
    final combo = _pair(setup.first, 1, 3);
    final comboCalls = await _calls(setup.network, combo);
    final wait = Completer<ComboAnswer?>();
    await _pump(tester, setup, overrides: [comboVerifierProvider.overrideWithValue((query, steps, first) => wait.future)]);
    await _openExpanded(tester);
    await tester.tap(find.byKey(const ValueKey('choice-tile-1')));
    await tester.pumpAndSettle();
    final l4 = _branchOf(setup.network, [setup.first, setup.second, setup.third], 'l4');
    await tester.tap(find.byKey(ValueKey('figure-hit-$l4')));
    await tester.pump(const Duration(milliseconds: 300));
    Navigator.of(tester.element(find.byKey(const ValueKey('choice-pending')))).pop();
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    wait.complete(ComboAnswer(ComboCheck.ok(combo), comboCalls));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('journey-route-row')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const ValueKey('choice-notice')), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('choice-notice')), findsNothing);
  });

  for (final locale in AppLocale.values) {
    testWidgets('후보를 읽지 못하면 찾는 중으로 남지 않고 다시 시도할 수 있다 (${locale.languageCode})', (tester) async {
      final setup = await _setup();
      final t = locale.buildSync();
      // 경유가 없으면 첫 경로는 보이고 경로 줄만 실패다. 경유가 있으면 첫 경로도 없다
      for (final via in [
        const <({String node, String name})>[],
        [(node: 'b', name: _names['b']!)],
      ]) {
        var broken = true;
        await _pump(tester, setup, locale: locale, width: 320, scale: maxTextScale, via: via, settle: false,
            choicesOf: (calls) => broken
                ? null
                : ChoicesAnswer(JourneyChoices(first: setup.first, others: [JourneyChoice(setup.second, ChoiceSlot.alt)]), calls.take(2).toList()));
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(tester.takeException(), isNull);
        final retry = find.text(t.start.retry);
        expect(retry, findsOneWidget);
        expect(find.byKey(const ValueKey('journey-save')), via.isEmpty ? findsOneWidget : findsNothing);
        broken = false;
        await tester.tap(retry);
        await tester.pumpAndSettle();
        expect(retry, findsNothing);
        expect(find.text(t.journey.routeOf(i: 1, n: 2)), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      }
    });
  }

  testWidgets('화면을 연 첫 경로가 목록 1번이다: 목록이 오기 전에도 승격된 新幹線을 보이고 우회 안내는 첫 후보 기준이다', (tester) async {
    NetEdge edge(String id, int n, int meters) => NetEdge(id: id, n: n, from: 'a', to: 'z', meters: meters);
    final network = Network(NetworkData(
      routes: [
        for (final (r, l) in const [('r1', 'l1'), ('r2', 'l2')]) NetRoute(id: r, lineId: l, role: 'main', fromNode: 'a', toNode: 'z', closed: false),
      ],
      edges: [edge('r1_0', 1, 300000), edge('r2_0', 2, 310000)],
      routeEdges: const [NetRouteEdge(routeId: 'r1', seq: 0, edgeId: 'r1_0'), NetRouteEdge(routeId: 'r2', seq: 0, edgeId: 'r2_0')],
      stops: [
        for (final r in const ['r1', 'r2'])
          for (final (seq, node) in const ['a', 'z'].indexed) NetStop(routeId: r, seq: seq, node: node, kmCum: null, isStop: true, period: _ongoing),
      ],
      attrs: [
        for (final (r, l) in const [('r1', 'l1'), ('r2', 'l2')])
          NetAttr(edgeId: '${r}_0', lineId: l, operatorId: 'o', lineageId: 'g$l', carryoverGroup: 'c', period: _ongoing),
      ],
      lives: [for (final r in const ['r1', 'r2']) NetLife(edgeId: '${r}_0', suspended: false, period: _ongoing)],
      units: const [],
      publicNodes: const {'a', 'z'},
      nodeGroups: const {},
      shinkansenLines: const {'l2'},
    ));
    final day = DateSpan.parse('2026-12-21');
    final chosen = planJourneyDefault(network, 'a', 'z', date: day, today: '2026-12-21');
    final list = planJourneyChoices(network, 'a', 'z', date: day, today: '2026-12-21');
    expect(chosen.promoted, isTrue);
    final wait = Completer<ChoicesAnswer?>();
    final first = chosen.first as Journey;
    await _pump(tester, (network: network, first: first, second: first, third: first), choices: wait.future, settle: false);
    final container = ProviderScope.containerOf(tester.element(find.byType(JourneyScreen)));
    final direct = container.read(journeyProvider((from: 'a', to: 'z', date: '2026-12-21')));
    expect((direct.preferred as Journey).pathKey, list.preferred!.pathKey);
    expect(direct.first, first);
    expect(find.textContaining(_book.lines['l2']!), findsWidgets);
    expect(find.textContaining(_book.lines['l1']!), findsNothing);
    // 목록이 와도 그대로다
    wait.complete(ChoicesAnswer(list, const [[], []]));
    await tester.pumpAndSettle();
    expect(find.text(AppLocale.ko.buildSync().journey.routeOf(i: 1, n: 2)), findsOneWidget);
    // 좁으면 이름을 줄여 그리므로 줄이기 전의 이름으로 본다
    expect(tester.widget<NameValueText>(find.descendant(of: find.byKey(const ValueKey('journey-route-row')), matching: find.byType(NameValueText))).name,
        contains(_book.lines['l2']!));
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

  testWidgets('상세 머리는 노선 수와 환승 수를 적고, 환승 수와 띠의 끊김은 스위치 값을 따른다', (tester) async {
    final setup = await _setup();
    await _pump(tester, setup);
    final t = AppLocale.ko.buildSync().journey;
    String counts() => tester.widget<Text>(find.byKey(const ValueKey('journey-counts'))).data!;
    RouteStrip strip() => tester.widget<RouteStrip>(find.byType(RouteStrip));
    expect(counts(), '${t.linesCount(n: 2)} · ${t.changes(n: 1)}');
    expect(strip().cuts, [StripCut.alight]);
    expect(tester.getSize(find.byType(Switch)).height, 48, reason: '누르는 높이');
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(counts(), '${t.linesCount(n: 2)} · ${t.changesNone}');
    expect(strip().cuts, [StripCut.through]);
  });

  testWidgets('시트의 「원하는 경로가 없으면 경유역 추가」를 누르면 시트가 닫히고 경유역 고르기가 열린다', (tester) async {
    final setup = await _setup();
    await _pump(tester, setup);
    final t = AppLocale.ko.buildSync().journey;
    await tester.tap(find.byKey(const ValueKey('journey-route-row')));
    await tester.pumpAndSettle();
    final via = find.byKey(const ValueKey('choice-via'));
    expect(find.descendant(of: via, matching: find.text(t.viaHint)), findsOneWidget);
    await tester.tap(via);
    await tester.pumpAndSettle();
    expect(find.text(t.routesTitle), findsNothing);
    expect(find.widgetWithText(TextField, t.stationHint), findsOneWidget);
  });

  testWidgets('경유역이 가득(3곳)이면 같은 자리가 「경유역 바꾸기」이고, 고른 역이 마지막 경유역을 갈아 낀다', (tester) async {
    final setup = await _setup();
    await _pump(tester, setup, via: [for (final n in ['c', 'b', 'e']) (node: n, name: _names[n]!)], overrides: [
      stationSearchProvider.overrideWith((ref, text) async => [const SearchRow(title: 'F station', subtitle: '', lineId: 'l4', fromNode: 'f')]),
    ]);
    final t = AppLocale.ko.buildSync().journey;
    expect(find.text(t.viaAdd), findsNothing);
    await tester.tap(find.byKey(const ValueKey('journey-route-row')));
    await tester.pumpAndSettle();
    final via = find.byKey(const ValueKey('choice-via'));
    expect(find.descendant(of: via, matching: find.text(t.viaFull)), findsOneWidget);
    expect(findShown(t.viaHint), findsNothing);
    await tester.tap(via);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, t.stationHint), 'f');
    await tester.pumpAndSettle();
    await tester.tap(find.text('F station'));
    await tester.pumpAndSettle();
    expect(find.text(t.viaN(n: 3)), findsOneWidget);
    expect(find.text('F station'), findsOneWidget);
    expect(find.text(_names['e']!), findsNothing);
  });

  testWidgets('역·노선 이름을 읽는 동안은 저장할 수 없고, 읽으면 풀린다', (tester) async {
    final setup = await _setup();
    final names = Completer<void>();
    await _pump(tester, setup, settle: false, labelsReady: names.future);
    expect(find.byType(JourneyStationRow), findsWidgets, reason: '경로는 이미 나왔다');
    expect(_saveButton(tester).onPressed, isNull);
    names.complete();
    await tester.pumpAndSettle();
    expect(_saveButton(tester).onPressed, isNotNull);
  });

  for (final locale in AppLocale.values) {
    for (final size in const [Size(320, 568), Size(844, 390), Size(390, 240)]) {
      testWidgets('역 고르기: 맞는 역이 없으면 「검색 결과 없음」, 바탕은 키보드 뒤까지 깔린다 (${locale.languageCode} ${size.width.toInt()}×${size.height.toInt()})', (tester) async {
        final setup = await _setup();
        final answer = Completer<List<SearchRow>>();
        await _pump(tester, setup, locale: locale, scale: maxTextScale, overrides: [
          stationSearchProvider.overrideWith((ref, text) => answer.future),
        ]);
        final t = locale.buildSync();
        await tester.tap(find.text(t.journey.viaAdd));
        await tester.pumpAndSettle();
        tester.view.physicalSize = size;
        tester.view.viewInsets = FakeViewPadding(bottom: size.height / 2);
        addTearDown(tester.view.resetViewInsets);
        await tester.pumpAndSettle();
        final none = find.text(t.search.none);
        expect(none, findsNothing, reason: '아직 찾지 않았다');
        final field = find.widgetWithText(TextField, t.journey.stationHint);
        await tester.enterText(field, 'qq');
        await tester.pump();
        expect(none, findsNothing, reason: '찾는 중이다');
        answer.complete(const []);
        await tester.pumpAndSettle();
        expect(none, findsOneWidget);
        expect(tester.takeException(), isNull);
        final page = find.ancestor(of: field, matching: find.byType(Scaffold)).first;
        expect(tester.getRect(page), Offset.zero & size);
        await tester.enterText(field, '');
        await tester.pumpAndSettle();
        expect(none, findsNothing);
      });
    }
  }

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
    testWidgets('내림 스위치의 이름표: 끝 한 글자만 다음 줄로 떨어지지 않는다 (${locale.languageCode})', (tester) async {
      final setup = await _setup();
      for (final (width, scale) in const [(320.0, 1.0), (320.0, maxTextScale), (390.0, maxTextScale)]) {
        await _pump(tester, setup, locale: locale, width: width, scale: scale);
        final label = find.text(noWidow(locale.buildSync().journey.boundaryAlight)).first;
        final text = tester.renderObject<RenderParagraph>(find.descendant(of: label, matching: find.byType(RichText)));
        final plain = text.text.toPlainText();
        expect(tester.takeException(), isNull);
        if (locale == AppLocale.en) continue; // 영어는 낱말 단위로 바꾼다
        final last = text.getBoxesForSelection(TextSelection(baseOffset: plain.length - 1, extentOffset: plain.length)).single;
        final before = text.getBoxesForSelection(TextSelection(baseOffset: plain.length - 3, extentOffset: plain.length - 2)).single;
        expect(before.top, last.top, reason: '$width×$scale');
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('320폭·가장 큰 글자: 상세·펼친 시트·조합 알림이 넘치지 않는다 (${locale.languageCode})', (tester) async {
      final setup = await _setup();
      await _pump(tester, setup, locale: locale, width: 320, height: 1600, scale: maxTextScale, overrides: [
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

  /// 가로로 돌린 폰, 작은 폰, 나눈 화면, 아주 낮은 화면.
  const low = [Size(844, 390), Size(320, 568), Size(390, 360), Size(320, 240)];

  for (final locale in AppLocale.values) {
    testWidgets('낮은 화면·가장 큰 글자: 펼친 그림의 시트가 어느 높이에서도 넘치지 않고, 끝의 타일까지 넘겨 고른다 (${locale.languageCode})', (tester) async {
      final setup = await _setup();
      for (final size in low) {
        await _pump(tester, setup, locale: locale, width: size.width, height: size.height, scale: maxTextScale, overrides: [
          comboVerifierProvider.overrideWithValue((query, steps, first) async => const ComboAnswer(ComboCheck.failed(ComboFailure.undated), [])),
        ]);
        expect(tester.takeException(), isNull, reason: '$size 화면');
        await _openExpanded(tester);
        expect(find.byKey(const ValueKey('choice-figure')), findsOneWidget);
        expect(tester.takeException(), isNull, reason: '$size 펼친 시트');
        // 끝 타일을 고르고, 후보 밖 조합의 알림까지 띄운다
        await tester.ensureVisible(find.byKey(const ValueKey('choice-tile-1')));
        await tester.pumpAndSettle();
        // 타일이 화면보다 높을 수 있어 라디오를 누른다
        await tester.tapAt(tester.getTopLeft(find.byKey(const ValueKey('choice-tile-1'))) + const Offset(28, 20));
        await tester.pumpAndSettle();
        expect(_selected(tester, 1), isTrue, reason: '$size');
        final l4 = find.byKey(ValueKey('figure-hit-${_branchOf(setup.network, [setup.first, setup.second, setup.third], 'l4')}'));
        await tester.ensureVisible(l4);
        await tester.pumpAndSettle();
        await tester.tap(l4);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('choice-notice')), findsOneWidget, reason: '$size');
        expect(tester.takeException(), isNull, reason: '$size 알림');
        await tester.tap(find.byKey(const ValueKey('choice-notice-close')));
        await tester.pumpAndSettle();
        // 같은 갈래를 다시 누르면 선택이 풀리고 안내 줄이 는다
        await tester.ensureVisible(l4);
        await tester.pumpAndSettle();
        await tester.tap(l4);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('choice-none')), findsOneWidget, reason: '$size');
        expect(tester.takeException(), isNull, reason: '$size 선택 해제');
        await tester.pumpWidget(const SizedBox());
      }
    });
  }

  testWidgets('펼친 시트를 세로에서 가로로 돌리는 첫 틀부터 넘치지 않는다', (tester) async {
    final setup = await _setup();
    await _pump(tester, setup, width: 390, height: 844);
    await _openExpanded(tester);
    expect(find.byKey(const ValueKey('choice-figure-scroll')), findsOneWidget, reason: '세로에서는 그림 칸이 붙박이다');
    for (final size in const [Size(844, 390), Size(390, 844), Size(390, 640), Size(390, 844)]) {
      tester.view.physicalSize = size;
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 40));
        expect(tester.takeException(), isNull, reason: '$size $i번째 틀');
      }
      expect(find.byKey(const ValueKey('choice-figure-scroll')), size.height > 400 ? findsOneWidget : findsNothing);
    }
  });

  testWidgets('낮은 화면에서 갈래를 누르면 보던 그림이 그대로 있다', (tester) async {
    final setup = await _setup();
    await _pump(tester, setup, width: 844, height: 390);
    await _openExpanded(tester);
    final hit = find.byKey(ValueKey('figure-hit-${_branchOf(setup.network, [setup.first, setup.second, setup.third], 'l2')}'));
    await tester.ensureVisible(hit);
    await tester.pumpAndSettle();
    final before = tester.getTopLeft(hit);
    await tester.tap(hit);
    await tester.pumpAndSettle();
    expect(_selected(tester, 1), isTrue);
    expect(tester.getTopLeft(hit), before);
  });

  group('운행 계통 고르기 시트', () {
    Future<String?> pumpSheet(WidgetTester tester,
        {AppLocale locale = AppLocale.ko, double width = 360, double height = 900, double scale = 1.0, String? tap}) async {
      LocaleSettings.setLocaleSync(locale);
      addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
      tester.view.physicalSize = Size(width, height);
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
                          emblem: null,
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
        await tester.scrollUntilVisible(find.byKey(ValueKey('service-option-$tap')), 60, scrollable: find.byType(Scrollable).last);
        await tester.pumpAndSettle();
        // 줄이 화면보다 높을 수 있어 라디오를 누른다
        await tester.ensureVisible(find.byKey(ValueKey('service-option-$tap')));
        await tester.pumpAndSettle();
        await tester.tapAt(tester.getTopLeft(find.byKey(ValueKey('service-option-$tap'))) + const Offset(28, 16));
        await tester.pumpAndSettle();
      }
      return result;
    }

    testWidgets('「정하지 않음」은 맨 위 고정이고 빈 글을 돌려준다', (tester) async {
      final t = AppLocale.ko.buildSync().journey;
      await pumpSheet(tester);
      expect(findShown(t.serviceNone(line: _book.lines['l4']!)), findsOneWidget);
      expect(find.text(t.serviceTitle), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('service-option-none')));
      await tester.pumpAndSettle();
      expect(find.text(t.serviceTitle), findsNothing);
    });

    testWidgets('화면 읽기: 고름 단추마다 계통 이름과 범위를 읽고, 「정하지 않음」도 이름이 있다. 실행하면 고른다', (tester) async {
      final handle = tester.ensureSemantics();
      final t = AppLocale.ko.buildSync().journey;
      await pumpSheet(tester);
      final span = t.span(a: _names['a']!, b: _names['z']!);
      final want = {
        'none': t.serviceNone(line: _book.lines['l4']!),
        's0': 'Very Long Through Service Name 0, $span, ${t.servicePasses(n: 3)}',
        's2': 'Very Long Through Service Name 2, $span, ${t.servicePasses(n: 5)}',
      };
      for (final MapEntry(key: id, value: label) in want.entries) {
        final data = tester.getSemantics(find.byKey(ValueKey('service-option-$id'))).getSemanticsData();
        expect(data.label, label);
        expect(data.flagsCollection.isInMutuallyExclusiveGroup, isTrue);
        expect(data.flagsCollection.isSelected == Tristate.isTrue, id == 's2', reason: id);
      }
      tester.semantics.tap(find.semantics.byLabel(want['s0']!));
      await tester.pumpAndSettle();
      expect(find.text(t.serviceTitle), findsNothing);
      handle.dispose();
    });

    testWidgets('계통을 고르면 그 ID', (tester) async {
      expect(await pumpSheet(tester, tap: 's3'), 's3');
    });

    for (final locale in AppLocale.values) {
      testWidgets('320폭·가장 큰 글자에서 넘치지 않는다 (${locale.languageCode})', (tester) async {
        await pumpSheet(tester, locale: locale, width: 320, scale: maxTextScale);
        expect(tester.takeException(), isNull);
        for (final size in low) {
          await tester.pumpWidget(const SizedBox());
          expect(await pumpSheet(tester, locale: locale, width: size.width, height: size.height, scale: maxTextScale, tap: 's5'), 's5');
          expect(tester.takeException(), isNull, reason: '$size');
        }
      });
    }
  });

  testWidgets('후보 타일은 모두 같은 꼴이다: 노선은 보통 굵기, 갈아타는 역은 굵게, 색은 글자색 하나. 1번과 같은 구간도 다르지 않다', (tester) async {
    final setup = await _setup();
    // 시험 글꼴은 넓어 좁은 폭에서는 이름이 색 눈금으로 줄어든다
    await _pump(tester, setup, width: 1200);
    await tester.tap(find.byKey(const ValueKey('journey-route-row')));
    await tester.pumpAndSettle();
    final tokens = tester.element(find.byType(ChainView).first).tokens;
    for (var i = 0; i < 3; i++) {
      final all = _chainSpans(tester, find.byKey(ValueKey('choice-tile-$i')));
      final stops = all.where((s) => s.$1 == _names['b']);
      final lines = all.where((s) => s.$1 != _names['b']);
      expect(stops, hasLength(1), reason: '$i번 후보');
      expect(lines, isNotEmpty);
      expect([for (final s in stops) (s.$2, s.$3)], [(FontWeight.w700, tokens.text)], reason: '$i번 후보의 환승역');
      expect({for (final s in lines) (s.$2, s.$3)}, {(FontWeight.w400, tokens.text)}, reason: '$i번 후보의 노선');
    }
  });

  testWidgets('내리지 않는 경유역은 보통 굵기로 흐리다. 「1번과 같음」 알약은 사슬이 네 줄을 넘을 때만 쓴다', (tester) async {
    final setup = await _setup();
    final choice = _sixLines(setup, (i) => i == 4 ? StopMark.via : StopMark.alight);
    late BuildContext context;
    await tester.pumpWidget(TranslationProvider(
      child: MaterialApp(
        theme: appTheme(Brightness.light),
        home: Material(child: Builder(builder: (c) {
          context = c;
          return ChainView(choice: choice, form: ChainForm.full);
        })),
      ),
    ));
    final tokens = context.tokens;
    final spans = {for (final (text, weight, color) in _chainSpans(tester, find.byType(Material))) text: (weight, color)};
    expect(spans['Stop 4'], (FontWeight.w400, tokens.textMuted));
    expect(spans['Stop 0'], (FontWeight.w700, tokens.text));
    expect(pickChainForm(context, choice, 1000), ChainForm.full);
    expect(pickChainForm(context, choice, 280), ChainForm.relative);
  });

  testWidgets('접은 「1번과 같음」 뒤에 앉은 채 이어지는 역은 이름을 적지 않는다', (tester) async {
    final setup = await _setup();
    for (final (mark, shown) in [(StopMark.stay, false), (StopMark.alight, true)]) {
      final choice = _sixLines(setup, (i) => i == 3 ? mark : StopMark.alight);
      await tester.pumpWidget(TranslationProvider(
        child: MaterialApp(theme: appTheme(Brightness.light), home: Material(child: ChainView(choice: choice, form: ChainForm.relative))),
      ));
      final words = [for (final (text, _, _) in _chainSpans(tester, find.byType(Material))) text];
      expect(words.contains('Stop 3'), shown, reason: '$words');
      expect(words, contains('Stop 4'));
    }
  });

  testWidgets('색이 없는 구간의 띠 조각과 색 칩은 같은 톤이다', (tester) async {
    final setup = await _setup();
    final choice = _sixLines(setup, (_) => StopMark.alight, colorOf: (i) => i == 1 ? 0x00AA55 : null);
    late BuildContext context;
    await tester.pumpWidget(TranslationProvider(
      child: MaterialApp(
        theme: appTheme(Brightness.light),
        home: Material(child: Builder(builder: (c) {
          context = c;
          return ChainView(choice: choice, form: ChainForm.full);
        })),
      ),
    ));
    final chips = [
      for (final chip in tester.widgetList<Container>(find.descendant(of: find.byType(LineMark), matching: find.byType(Container))))
        (chip.decoration! as BoxDecoration).color,
    ];
    expect([for (final piece in choiceStrip(context, choice).pieces) piece.hues.single.color], chips);
  });

  group('서는 역 수와 펼치기', () {
    final stops = find.byType(JourneyStopRow);
    Finder toggle(int i) => find.byWidgetPredicate((w) => w is InkWell && '${w.key}'.contains('leg-stops-$i-'));

    testWidgets('후보 목록·상세 머리·구간 줄에 서는 역 수를 km 뒤에 적는다', (tester) async {
      final setup = await _setup();
      await _pump(tester, setup);
      final t = AppLocale.ko.buildSync().journey;
      expect(findShown('8.0 km · ${t.stops(n: 4)}'), findsOneWidget, reason: '상세 머리');
      expect(findShownContaining('4.0 km · ${t.stops(n: 2)}'), findsNWidgets(2), reason: '구간마다');
      final band = tester.widget<Text>(findShownContaining('4.0 km · ${t.stops(n: 2)}').first).textSpan! as TextSpan;
      expect((band.children![1] as TextSpan).style!.color, tester.element(find.byType(JourneyScreen)).tokens.textMuted);
      await tester.tap(find.text(t.routeOf(i: 1, n: 3)));
      await tester.pumpAndSettle();
      expect(find.descendant(of: find.byKey(const ValueKey('choice-tile-0')), matching: findShown('8.0 km · ${t.stops(n: 4)}')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('^${t.candidate(n: 1)}, .*, 8\\.0 km · ${t.stops(n: 4)}, ')), findsOneWidget);
    });

    testWidgets('구간 이름 줄을 누르면 그 사이에 서는 역이 펼쳐지고 다시 누르면 접힌다. 구간마다 따로다', (tester) async {
      final handle = tester.ensureSemantics();
      final setup = await _setup();
      await _pump(tester, setup);
      expect(stops, findsNothing);
      expect(tester.getSize(toggle(0)).height, greaterThanOrEqualTo(44));
      expect(tester.getSize(toggle(0)).width, 360);
      expect(tester.getSemantics(toggle(0)).flagsCollection.isExpanded, Tristate.isFalse);
      await tester.tap(toggle(0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.widget<AnimatedRotation>(find.descendant(of: toggle(0), matching: find.byType(AnimatedRotation))).turns, 0.5);
      await tester.pumpAndSettle();
      expect(tester.widgetList<JourneyStopRow>(stops).map((row) => row.name), ['C']);
      expect(tester.getSize(stops).height, greaterThanOrEqualTo(28));
      expect(tester.getTopLeft(find.descendant(of: stops, matching: find.text('C'))).dx, stemWidth);
      expect(tester.getSemantics(toggle(0)).flagsCollection.isExpanded, Tristate.isTrue);
      await tester.tap(toggle(1));
      await tester.pumpAndSettle();
      expect(tester.widgetList<JourneyStopRow>(stops).map((row) => row.name), ['C', 'E']);
      await tester.tap(toggle(0));
      await tester.pumpAndSettle();
      expect(tester.widgetList<JourneyStopRow>(stops).map((row) => row.name), ['E']);
      handle.dispose();
    });

    testWidgets('다른 후보를 고르면 펼친 구간이 접힌다. 같은 경로에서 화면을 굴리면 그대로다', (tester) async {
      final setup = await _setup();
      await _pump(tester, setup, height: 500);
      final t = AppLocale.ko.buildSync().journey;
      Finder page() => find.byType(Scrollable).first;
      Future<void> open() async {
        await tester.scrollUntilVisible(toggle(0), 80, scrollable: page());
        await tester.ensureVisible(toggle(0));
        await tester.pumpAndSettle();
        await tester.tap(toggle(0));
        await tester.pumpAndSettle();
        expect(tester.widgetList<JourneyStopRow>(stops).map((row) => row.name), ['C']);
      }

      Future<void> choose(int now, int next) async {
        await tester.scrollUntilVisible(find.text(t.routeOf(i: now, n: 3)), -80, scrollable: page());
        await tester.pumpAndSettle();
        await tester.tap(find.text(t.routeOf(i: now, n: 3)));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byKey(ValueKey('choice-tile-${next - 1}')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(ValueKey('choice-tile-${next - 1}')));
        await tester.pumpAndSettle();
      }

      List<bool> opened() => [for (final band in tester.widgetList<JourneyLegBand>(find.byType(JourneyLegBand, skipOffstage: false))) band.open];

      await open();
      await tester.drag(page(), const Offset(0, 2000));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(toggle(0), 80, scrollable: page());
      expect(opened().first, isTrue, reason: '굴려도 펼친 채다');
      // 1번과 3번은 첫 구간이 같다
      await choose(1, 3);
      await tester.scrollUntilVisible(toggle(0), 80, scrollable: page());
      expect(opened(), everyElement(isFalse));
      await choose(3, 1);
      await tester.scrollUntilVisible(toggle(0), 80, scrollable: page());
      expect(opened(), everyElement(isFalse), reason: '처음 후보로 돌아와도 접힌 채다');
    });

    testWidgets('경유역을 더하면 같은 길이 다시 나와도 펼친 구간이 접힌다', (tester) async {
      await _pump(tester, await _setup(), overrides: [
        stationSearchProvider.overrideWith((ref, text) async => [const SearchRow(title: 'C station', subtitle: '', lineId: 'l1', fromNode: 'c')]),
      ]);
      final t = AppLocale.ko.buildSync().journey;
      await tester.tap(toggle(0));
      await tester.pumpAndSettle();
      expect(stops, findsOneWidget);
      await tester.tap(find.text(t.viaAdd));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, t.stationHint), 'c');
      await tester.pumpAndSettle();
      await tester.tap(find.text('C station'));
      await tester.pumpAndSettle();
      expect(find.text(t.routeOf(i: 1, n: 3)), findsOneWidget);
      expect(stops, findsNothing);
    });

    testWidgets('후보 타일: 띠의 조각이 다 들지 않게 좁으면 거리와 역 수를 띠 아래로 내린다', (tester) async {
      final choice = _sixLines(await _setup(), (_) => StopMark.alight, stopCount: 123);
      for (final (width, beside) in [(393.0, true), (230.0, false)]) {
        await tester.pumpWidget(TranslationProvider(
          child: MaterialApp(
            theme: appTheme(Brightness.light),
            home: Material(
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(width: width, child: SingleChildScrollView(child: JourneyChoiceTile(choice: choice, base: choice, selected: false, onTap: () {}))),
              ),
            ),
          ),
        ));
        final strip = tester.getRect(find.byType(RouteStrip)), km = tester.getRect(findShownContaining(' · 123개 역'));
        expect(km.top >= strip.bottom, !beside, reason: '$width');
        expect(strip.width, greaterThanOrEqualTo(6 * 6 + 5 * 3));
      }
    });

    testWidgets('움직임을 줄이는 설정이면 곧바로 펼친다', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await _pump(tester, await _setup());
      final before = tester.getSize(find.byType(JourneyLegBand).first).height;
      await tester.tap(toggle(0));
      await tester.pump();
      await tester.pump();
      expect(tester.getSize(find.byType(JourneyLegBand).first).height, greaterThanOrEqualTo(before + 28));
      expect(tester.takeException(), isNull);
    });

    testWidgets('펼친 목록의 끝과 다음 역 줄 사이는 목록 안의 줄 사이보다 넓다', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      LocaleSettings.setLocaleSync(AppLocale.ko);
      const passing = ['노다', '니시쿠조', '이마미야'];
      await tester.pumpWidget(TranslationProvider(
        child: MaterialApp(
          theme: appTheme(Brightness.light),
          home: Scaffold(
            body: Column(mainAxisSize: MainAxisSize.min, children: [
              JourneyLegBand(
                mark: const LegMark(run: 0, source: LegMarkSource.legal, lineId: 'l1', shownLineId: 'l1'),
                name: '오사카 순환선',
                legal: '오사카 순환선',
                km: '6.5 km',
                stopCount: 1,
                stops: [for (final name in passing) (name: name, skipped: true)],
                open: true,
                onToggle: () {},
              ),
              const JourneyStationRow(name: StopTitle('신이마미야'), role: StationRole.boundary, call: BoundaryCall(BoundaryKind.passed)),
            ]),
          ),
        ),
      ));
      double center(String name) => tester.getCenter(findShown(name)).dy;
      final inside = center(passing[2]) - center(passing[1]);
      expect(center('신이마미야') - center(passing[2]), greaterThanOrEqualTo(inside + 16));
      // 줄기는 끊기지 않는다
      expect(tester.getRect(find.byType(JourneyLegBand)).bottom, tester.getRect(find.byType(JourneyStationRow)).top);
    });

    testWidgets('사이에 서는 역이 없으면 화살표가 없고 누를 수 없다. 서는 역이 없으면 수도 적지 않는다', (tester) async {
      Future<void> pump(int count, List<String> names, {VoidCallback? onPick}) => tester.pumpWidget(TranslationProvider(
            child: MaterialApp(
              theme: appTheme(Brightness.light),
              home: Scaffold(
                body: Align(
                  alignment: Alignment.topLeft,
                  child: JourneyLegBand(
                    mark: const LegMark(run: 0, source: LegMarkSource.legal, lineId: 'l1', shownLineId: 'l1'),
                    name: '메구로선',
                    legal: '메구로선',
                    km: '6.5 km',
                    stopCount: count,
                    stops: [for (final name in names) (name: name, skipped: false)],
                    onToggle: () {},
                    options: 2,
                    onPick: onPick,
                  ),
                ),
              ),
            ),
          ));
      await pump(1, const []);
      expect(findShownContaining('6.5 km · 1개 역'), findsOneWidget);
      expect(find.byIcon(Icons.expand_more), findsNothing);
      expect(find.byType(InkWell), findsNothing);
      await pump(0, const []);
      expect(findShownContaining('개 역'), findsNothing);
      // 운행 계통 고르기는 펼치기와 다른 줄이다
      var picked = 0;
      await pump(2, const ['오오카야마'], onPick: () => picked++);
      final service = find.byKey(const ValueKey('leg-service-0-메구로선'));
      expect(tester.getSize(service).height, greaterThanOrEqualTo(44));
      expect(tester.getRect(service).top, tester.getRect(toggle(0)).bottom);
      await tester.tap(service);
      expect(picked, 1);
      expect(find.byIcon(Icons.expand_more), findsOneWidget);
    });

    for (final locale in AppLocale.values) {
      testWidgets('320폭·가장 큰 글자에서 긴 역 이름은 말줄임 없이 접힌다 (${locale.languageCode})', (tester) async {
        const long = 'Minamiaso Mizu-no-Umareru-Sato Hakusui-Kogen Station';
        await _pump(tester, await _setup(), locale: locale, width: 320, scale: maxTextScale, namesOf: (nodes) async => {for (final n in nodes) n: long});
        await tester.tap(toggle(0));
        await tester.pumpAndSettle();
        final text = find.descendant(of: stops, matching: find.byType(RichText));
        final paragraph = tester.renderObject<RenderParagraph>(text);
        expect(paragraph.maxLines, isNull);
        expect(paragraph.overflow, isNot(TextOverflow.ellipsis));
        expect(tester.getSize(stops).height, greaterThan(40), reason: '두 줄로 접혔다');
        expect(tester.takeException(), isNull);
      });
    }
  });

  testWidgets('구간 띠: 계통 이름이 기록 노선 이름과 같으면 「기록 노선」을 되풀이하지 않는다', (tester) async {
    final t = AppLocale.ko.buildSync().journey;
    Future<void> pump(LegMarkSource source, String name, {String note = ''}) => tester.pumpWidget(TranslationProvider(
          child: MaterialApp(
            theme: appTheme(Brightness.light),
            home: Scaffold(
              body: JourneyLegBand(
                mark: LegMark(run: 0, source: source, lineId: 'l1', shownLineId: 'l1', serviceId: 's1'),
                name: name,
                note: note,
                legal: '메구로선',
                km: '6.5 km',
              ),
            ),
          ),
        ));
    LocaleSettings.setLocaleSync(AppLocale.ko);
    for (final source in [LegMarkSource.auto, LegMarkSource.picked]) {
      for (final note in ['', ' (덴엔쵸후 경유)']) {
        await pump(source, '메구로선', note: note);
        expect(findShownContaining('메구로선$note'), findsOneWidget);
        expect(findShownContaining(t.recordedAs(line: '')), findsNothing, reason: '$source');
        expect(findShownContaining(t.autoService), findsNothing, reason: '$source');
      }
      await pump(source, '토요코선');
      expect(findShownContaining(t.recordedAs(line: '메구로선')), findsOneWidget, reason: '$source');
    }
  });

  test('사슬 줄 수: 덩어리 사이에서만 줄을 바꾸고, 줄보다 긴 덩어리는 안에서 바꾼다', () {
    ChainUnit unit(double w) => ChainUnit(w, const SizedBox());
    expect(chainLines([unit(40), unit(40)], 100), 1);
    expect(chainLines([unit(60), unit(60)], 100), 2);
    expect(chainLines([unit(250)], 100), 3);
    // 폭이 없는 자리에서도 끝난다(전에는 멈추지 않았다)
    expect(chainLines([unit(40), unit(40)], 0), 1);
    expect(chainLines([unit(40)], -4), 1);
    expect(chainLines(const [], 100), 1);
  });

  group('이어 탄 기록 전체 수정 화면 (DESIGN §6.1)', () {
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
        await _pump(tester, setup, edit: seedOf(plain()), locale: locale, width: 320, scale: maxTextScale);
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

    // l1과 l3은 b에서 서류로만 나뉘고 모든 열차가 그대로 지나 달린다
    const through = NetService(id: 's_through', closed: false, editions: [
      NetServiceEdition(period: _ongoing, parts: [NetServicePart(routeId: 'r1', from: 'a', to: 'b'), NetServicePart(routeId: 'r3', from: 'b', to: 'z')]),
    ]);
    const local = NetService(id: 's_local', closed: false, editions: [
      NetServiceEdition(period: _ongoing, parts: [NetServicePart(routeId: 'r1', from: 'a', to: 'b')]),
    ]);
    for (final locale in AppLocale.values) {
      testWidgets('명목상 경계는 역 이름과 빈 고리만 두고 스위치를 숨긴다. 시종착하는 계통이 있거나 「전체 수정」이면 보인다 (${locale.languageCode})', (tester) async {
        final row = find.byKey(const ValueKey('journey-boundary-0'));
        final toggle = find.descendant(of: row, matching: find.byType(Switch));
        for (final (services, edited, shown) in [
          (const [through], false, false),
          (const [through, local], false, true),
          (const [through], true, true),
        ]) {
          final setup = await _setup(services: services);
          final stored = [member('j', 0, 0, 'a', 'b', toAlighted: false), member('k', 1, 2, 'b', 'z', fromAlighted: false)];
          await _pump(tester, setup, single: true, edit: edited ? seedOf(stored) : null, locale: locale, width: 320, scale: maxTextScale);
          expect(tester.takeException(), isNull);
          final why = '${services.length} $edited';
          expect(row, findsOneWidget, reason: why);
          expect(tester.widget<JourneyStationRow>(row).value, isFalse, reason: '$why: 저장하는 값은 꺼짐 그대로다');
          expect(toggle, shown ? findsOneWidget : findsNothing, reason: why);
          expect(find.descendant(of: row, matching: find.byType(WalkText)), findsOneWidget, reason: '$why: 역 이름은 늘 있다');
          await tester.pumpWidget(const SizedBox());
        }
      });
    }

    testWidgets('명목상 경계: 앞뒤 구간에 서로 다른 계통을 고르면 갈아탄 것일 수 있어 스위치가 다시 보이고, 같은 계통으로 되돌리면 숨는다', (tester) async {
      // 앞 구간의 가운데 역 c에서 떠나 b를 그대로 지나간다. 앞 구간을 다 덮지 않아 뒤 구간에서만 고른다
      const express = NetService(id: 's_express', closed: false, editions: [
        NetServiceEdition(period: _ongoing, parts: [NetServicePart(routeId: 'r1', from: 'c', to: 'b'), NetServicePart(routeId: 'r3', from: 'b', to: 'z')]),
      ]);
      // 두 구간을 다 달리는 계통이 둘이면 저절로 정하지 않고 구간마다 고르게 한다
      const other = NetService(id: 's_other', closed: false, editions: [
        NetServiceEdition(period: _ongoing, parts: [NetServicePart(routeId: 'r1', from: 'a', to: 'b'), NetServicePart(routeId: 'r3', from: 'b', to: 'z')]),
      ]);
      await _pump(tester, await _setup(services: const [through, other, express]), single: true);
      final row = find.byKey(const ValueKey('journey-boundary-0'));
      final toggle = find.descendant(of: row, matching: find.byType(Switch));
      Future<void> pick(int leg, String service) async {
        final line = find.descendant(
            of: find.byType(JourneyLegBand).at(leg),
            matching: find.byWidgetPredicate((widget) => switch (widget.key) { ValueKey<String>(:final value) => value.startsWith('leg-service-'), _ => false }));
        await tester.ensureVisible(line);
        await tester.tap(line);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(ValueKey('service-option-$service')));
        await tester.pumpAndSettle();
      }

      expect(toggle, findsNothing);
      await pick(1, 's_express');
      expect(toggle, findsNothing, reason: '한쪽만 골랐다');
      await pick(0, 's_through');
      expect(toggle, findsOneWidget, reason: '앞은 직통, 뒤는 급행이다');
      expect(tester.widget<Switch>(toggle).value, isFalse, reason: '값은 바뀌지 않는다');
      await pick(1, 's_through');
      expect(toggle, findsNothing);
      expect(tester.takeException(), isNull);
    });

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

    testWidgets('「저장된 경로」 타일은 거리를 한 번만 적고, 추정 거리면 물음표를 남긴다', (tester) async {
      final setup = await _setup();
      final t = AppLocale.ko.buildSync();
      for (final estimated in [false, true]) {
        final data = setup.network.data;
        final network = Network(NetworkData(
          routes: data.routes,
          edges: data.edges,
          routeEdges: data.routeEdges,
          stops: [
            for (final s in data.stops)
              NetStop(
                  routeId: s.routeId, seq: s.seq, node: s.node, kmCum: null, isStop: true, period: _ongoing, kmEstimated: estimated && s.node == 'a'),
          ],
          attrs: data.attrs,
          lives: data.lives,
          units: const [],
          publicNodes: data.publicNodes,
          nodeGroups: data.nodeGroups,
        ));
        await _pump(tester, (network: network, first: setup.first, second: setup.second, third: setup.third), edit: seedOf(plain()));
        await openSheet(tester);
        final summary = (tester.widget<ListTile>(find.byKey(const ValueKey('choice-stored'))).subtitle! as Text).data!;
        final km = kmLabelOf(8000, estimated: estimated);
        expect(km.contains('?'), estimated);
        expect(t.record.km(km: km).allMatches(summary).length, 1, reason: summary);
        expect('km'.allMatches(summary).length, 1, reason: summary);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('출발·도착은 저장된 이름표가 아니라 지금 언어의 이름이고, 그것만으로는 고친 것이 아니다', (tester) async {
      final setup = await _setup();
      final members = plain();
      await _pump(tester, setup,
          edit: JourneyEditSeed(key: 'j', members: members, labels: const {
            'j': [(line: '노선 하나', from: '코쿠라 새 이름', to: '모지코')],
            'k': [(line: '노선 둘', from: '모지코', to: '요네자와 새 이름')],
          }));
      expect(findShown('코쿠라 새 이름'), findsWidgets);
      expect(findShown('요네자와 새 이름'), findsWidgets);
      expect(reset, findsNothing);
      // 닫을 때도 묻지 않는다
      expect(tester.widget<PopScope<Object?>>(find.byWidgetPredicate((w) => w is PopScope).first).canPop, isTrue);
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
      // 저장된 경로(l2+l4)는 후보의 갈래로 이을 수 있으므로 그림에서 그 갈래가 진하다
      final mini = tester.widget<MiniRouteMap>(find.byType(MiniRouteMap).last);
      final path = mini.display.pathOf(mini.current)!;
      expect([for (final id in path) mini.display.tree.branches[id].steps.first.lineId], ['l2', 'l4']);
      // 그 경로의 갈래를 다시 누르면 선택이 풀린다
      await tester.tap(find.byKey(const ValueKey('choice-mini')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('figure-hit-${path.first}')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('choice-none')), findsOneWidget);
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

    for (final locale in AppLocale.values) {
      testWidgets('고친 날짜에 갈아탄 역이 없으면 환승 표시가 풀린다고 알리고, 보이는 값 그대로 저장할 수 있다 (${locale.languageCode})', (tester) async {
        final setup = await _setup();
        final data = setup.network.data;
        const opened = NetPeriod.fromRow(fromLo: '2020-01-01', fromHi: '2020-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);
        final network = Network(NetworkData(
          routes: data.routes,
          edges: data.edges,
          routeEdges: data.routeEdges,
          stops: [
            for (final s in data.stops)
              s.node == 'b' ? NetStop(routeId: s.routeId, seq: s.seq, node: s.node, kmCum: null, isStop: true, period: opened) : s,
          ],
          attrs: data.attrs,
          lives: data.lives,
          units: const [],
          publicNodes: data.publicNodes,
          nodeGroups: data.nodeGroups,
        ));
        await _pump(tester, (network: network, first: setup.first, second: setup.second, third: setup.third),
            edit: seedOf(plain()), locale: locale, width: 320, scale: maxTextScale);
        final t = locale.buildSync();
        final lost = find.text(t.journey.dateTransferLost(stations: _names['b']!));
        Future<void> dateTo(String date) async {
          await tester.ensureVisible(find.text(t.session.dateTitle));
          await tester.tap(find.text(t.session.dateTitle));
          await tester.pumpAndSettle();
          await tester.enterText(find.descendant(of: find.byType(SessionDateDialog), matching: find.byType(TextField)), date);
          await tester.tap(find.widgetWithText(FilledButton, t.session.apply));
          await tester.pumpAndSettle();
        }

        expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
        await dateTo('2019-05-05');
        expect(lost, findsOneWidget);
        expect(find.byType(Switch), findsNothing);
        expect(find.byKey(const ValueKey('journey-edit-refused')), findsNothing, reason: '저장하는 값으로 본다');
        expect(saveOf(tester), isNotNull);
        expect(tester.takeException(), isNull);
        await dateTo('2021-05-05');
        expect(lost, findsNothing);
        expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue, reason: '다시 이을 수 있으면 돌아온다');
      });
    }

    for (final locale in AppLocale.values) {
      for (final size in const [Size(844, 390), Size(390, 360), Size(320, 568), Size(320, 240)]) {
        testWidgets('낮은 화면에서 전체 수정과 그 확인 창이 넘치지 않고, 옆 노치에 글이 가리지 않는다 (${locale.languageCode} ${size.width.toInt()}×${size.height.toInt()})', (tester) async {
          final setup = await _setup();
          // 옆 노치는 가로로 눕혔을 때만 있다
          final notch = size.width > size.height && size.width > 320 ? 47.0 : 0.0;
          tester.view.padding = FakeViewPadding(left: notch, right: notch);
          tester.view.viewPadding = FakeViewPadding(left: notch, right: notch);
          await _pump(tester, setup,
              edit: seedOf(plain()),
              locale: locale,
              width: size.width,
              height: size.height,
              scale: maxTextScale,
              overrides: [journeyCommandsProvider.overrideWith((ref) => _AskingCommands(ref, plain()))]);
          final t = locale.buildSync();
          final page = find.descendant(of: find.byType(JourneyScreen), matching: find.byType(Scrollable)).first;
          await tester.scrollUntilVisible(find.byKey(const ValueKey('journey-counts')), 60, scrollable: page);
          expect(tester.getTopLeft(find.byKey(const ValueKey('journey-counts'))).dx, greaterThanOrEqualTo(notch + 24));
          await tester.scrollUntilVisible(find.byType(Switch), 60, scrollable: page);
          await tester.ensureVisible(find.byType(Switch));
          await tester.pumpAndSettle();
          await tester.tap(find.byType(Switch));
          await tester.pumpAndSettle();
          await tester.scrollUntilVisible(find.byKey(const ValueKey('journey-edit-delete')), 60, scrollable: page);
          expect(tester.takeException(), isNull);
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          expect(find.text(t.editRide.discardTitle), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.tap(find.text(t.editRide.keepEditing));
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('journey-edit-save')));
          await tester.pumpAndSettle();
          expect(find.text(t.journey.editConfirm), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.tap(find.text(t.editRide.keepEditing));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        });
      }
    }

    for (final locale in AppLocale.values) {
      testWidgets('고친 역으로 길이 없어도 저장된 경로로 돌아가거나 지울 수 있다 (${locale.languageCode})', (tester) async {
        final setup = await _setup();
        await _pump(tester, setup, edit: seedOf(plain()), locale: locale, width: 320, height: 568, scale: maxTextScale, overrides: [
          stationSearchProvider.overrideWith((ref, text) async => const [SearchRow(title: 'Nowhere', subtitle: '', lineId: 'l4', fromNode: 'q')]),
        ]);
        await tester.tap(find.text(locale.buildSync().journey.to));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'q');
        await tester.pumpAndSettle();
        await tester.tap(find.text('Nowhere'));
        await tester.pumpAndSettle();
        expect(find.text(locale.buildSync().journey.noStopTo), findsOneWidget);
        expect(tester.takeException(), isNull);
        expect(find.byKey(const ValueKey('journey-edit-delete')), findsOneWidget);
        await tester.tap(reset);
        await tester.pumpAndSettle();
        expect(find.text('Nowhere'), findsNothing);
        expect(saveOf(tester), isNotNull);
      });
    }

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
