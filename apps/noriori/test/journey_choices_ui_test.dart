import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/widgets/text_rules.dart';
import 'package:noriori/features/record/controller/journey_controller.dart';
import 'package:noriori/features/record/controller/journey_display.dart';
import 'package:noriori/features/record/controller/record_list_controller.dart' show nodeNamesOnProvider;
import 'package:noriori/features/record/ui/journey_choice_tile.dart';
import 'package:noriori/features/record/ui/journey_input_rows.dart';
import 'package:noriori/features/record/ui/journey_screen.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

// 한 번에 기록의 경로 후보 줄·시트·경유 줄·V 경계 줄 (DESIGN §6.1).

const _ongoing = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);

/// a –r1(l1)– m –r2(l2)– z 가 첫 후보(환승 한 번), a –r3(l3)– q –r3– z 가 다른 후보.
Network _network() {
  const routes = [
    ('r1', 'l1', ['a', 'm'], [2000]),
    ('r2', 'l2', ['m', 'z'], [2000]),
    ('r3', 'l3', ['a', 'q', 'z'], [4000, 4000]),
  ];
  final edges = <NetEdge>[];
  final routeEdges = <NetRouteEdge>[];
  final stops = <NetStop>[];
  final attrs = <NetAttr>[];
  for (final (id, line, nodes, meters) in routes) {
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
      for (final (id, line, nodes, _) in routes)
        NetRoute(id: id, lineId: line, role: 'main', fromNode: nodes.first, toNode: nodes.last, closed: false),
    ],
    edges: edges,
    routeEdges: routeEdges,
    stops: stops,
    attrs: attrs,
    lives: [for (final edge in edges) NetLife(edgeId: edge.id, suspended: false, period: _ongoing)],
    units: const [],
    publicNodes: const {'a', 'm', 'q', 'z'},
    nodeGroups: const {},
    // 다른 후보는 환승이 없다. 느린 노선이라 환승 1번인 첫 후보보다 일반화 시간이 길다(8 km 16분 대 4 km 4.8분 + 환승 10분)
    lineTypes: const {'l3': 'monorail'},
  ));
}

/// 좁은 폭·큰 글자에서 넘치기 쉽게 긴 이름을 준다.
const _names = {
  'a': 'Kokura Long Station',
  'm': 'Mojikō Retro Junction Station',
  'q': 'Shin-Unuma Meitetsu Station',
  'z': 'Yonezawa Long Terminal',
};

const _book = NameBook(
  lines: {
    'l1': 'Kagoshima Main Line (extended name)',
    'l2': 'San-yō Main Line (extended name)',
    'l3': 'Tōhoku Main Line (extended name)',
  },
  routes: {},
  operators: {},
);

Future<void> _pump(
  WidgetTester tester, {
  AppLocale locale = AppLocale.ko,
  double width = 360,
  double scale = 1.0,
  List<({String node, String name})> via = const [],
}) async {
  LocaleSettings.setLocaleSync(locale);
  addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
  tester.view.physicalSize = Size(width, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      networkProvider.overrideWithValue(_network()),
      nameBookProvider.overrideWithValue(_book),
      todayProvider.overrideWithValue('2026-12-21'),
      legLabelsProvider.overrideWith((ref, journey) async => [
            for (final leg in journey.legs) (line: _book.lines[leg.lineId]!, from: _names[leg.from]!, to: _names[leg.to]!),
          ]),
      boundaryLinksProvider.overrideWith((ref, key) async => (const <SelectorLink>[], const <SelectorLink>[])),
      journeyWorkerProvider.overrideWith((ref) async => null),
      // 1.1.0 후보 표시: 색·계통 표가 빈 팩
      routeMarksProvider.overrideWith((ref) async => RouteMarks.empty),
      sameNamedProvider.overrideWith((ref) async => SameNames.none),
      serviceNamesProvider.overrideWith((ref) async => const <String, String>{}),
      nodeNamesOnProvider.overrideWithValue((nodes, {date}) async => {for (final n in nodes) n: _names[n] ?? n}),
      journeyLinksProvider.overrideWithValue((route, carry) async => const <SelectorLink>[]),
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
        home: JourneyScreen(
          initialFrom: (node: 'a', name: _names['a']!),
          initialTo: (node: 'z', name: _names['z']!),
          initialVia: via,
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('후보 고르기 줄: 다 찾으면 「1/2」, 시트에서 고르면 상세가 그 후보로 바뀌고 「2/2」', (tester) async {
    await _pump(tester);
    final t = AppLocale.ko.buildSync().journey;
    expect(find.text(t.routeOf(i: 1, n: 2)), findsOneWidget);
    await tester.tap(find.text(t.routeOf(i: 1, n: 2)));
    await tester.pumpAndSettle();
    expect(find.text(t.routesTitle), findsOneWidget);
    expect(find.byType(JourneyChoiceTile), findsNWidgets(2));
    // 첫 후보는 환승 한 번, 다른 후보는 환승 없음
    Finder inTile(String text) => find.descendant(of: find.byType(JourneyChoiceTile), matching: find.textContaining(text));
    expect(inTile(t.changes(n: 1)), findsOneWidget);
    expect(inTile(t.changesNone), findsOneWidget);
    await tester.tap(find.byType(JourneyChoiceTile).at(1));
    await tester.pumpAndSettle();
    expect(find.text(t.routeOf(i: 2, n: 2)), findsOneWidget);
    // 경로 줄 요약과 상세 구간 띠가 고른 후보의 노선이다
    expect(find.textContaining('Tōhoku Main Line (extended name)'), findsWidgets);
    expect(find.textContaining('Kagoshima Main Line (extended name)'), findsNothing);
  });

  testWidgets('경유가 한 계통 가운데면 V 경계 줄: 「내림」 처음 꺼짐과 「경유」, 「여기서 환승」을 켜면 켜짐', (tester) async {
    await _pump(tester, via: [(node: 'q', name: _names['q']!)]);
    final t = AppLocale.ko.buildSync().journey;
    // 경유 줄 이름표, 경계 줄의 「경유」(ko는 같은 글)
    expect(find.text(t.via), findsWidgets);
    expect(find.text(t.viaChange), findsOneWidget);
    expect(find.text(noWidow(t.boundaryStop)), findsOneWidget);
    expect(find.text(t.boundaryVia), findsNWidgets(t.via == t.boundaryVia ? 2 : 1));
    // 위가 경유 줄의 「여기서 환승」, 아래가 V 경계의 「내림」
    final switches = find.byType(Switch);
    expect(tester.widget<Switch>(switches.at(0)).value, isFalse);
    expect(tester.widget<Switch>(switches.at(1)).value, isFalse);
    await tester.tap(switches.at(0));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(find.byType(Switch).at(1)).value, isTrue);
  });

  testWidgets('맞바꾸기: 출발과 도착, 경유 순서, 경유마다의 「여기서 환승」이 함께 뒤집히고, 한 번 더 누르면 처음으로 돌아온다', (tester) async {
    await _pump(tester, via: [(node: 'm', name: _names['m']!), (node: 'q', name: _names['q']!)]);
    final swap = find.byKey(const ValueKey('journey-swap'));
    final t = AppLocale.ko.buildSync();
    expect(tester.getSize(swap), const Size(48, 48));
    expect(find.byTooltip(t.journey.swapEnds), findsOneWidget);
    // 경유의 작은 스위치도 누르는 높이가 48이다. 360 폭에서는 스위치가 다음 줄로 내려가 48짜리 두 줄과 위아래 4다
    for (final row in find.byType(JourneyViaRow).evaluate()) {
      final at = find.byWidget(row.widget);
      expect(tester.getSize(find.descendant(of: at, matching: find.byType(Switch))).height, 48);
      expect(tester.getSize(at).height, 104);
    }
    // 첫 경유(m)에만 「여기서 환승」을 켠다
    await tester.tap(find.byType(Switch).at(0));
    await tester.pumpAndSettle();
    final rows = find.byWidgetPredicate((w) => w is JourneyPickRow || w is JourneyViaRow);
    List<(String?, bool?)> asked() => [
          for (final row in tester.widgetList(rows))
            if (row is JourneyViaRow) (row.name, row.change) else if (row is JourneyPickRow && {t.journey.from, t.journey.to}.contains(row.label)) (row.value, null),
        ];
    final forward = [(_names['a'], null), (_names['m'], true), (_names['q'], false), (_names['z'], null)];
    expect(asked(), forward);
    await tester.tap(swap);
    await tester.pumpAndSettle();
    expect(asked(), forward.reversed.toList());
    await tester.tap(swap);
    await tester.pumpAndSettle();
    expect(asked(), forward);
    expect(tester.takeException(), isNull);
  });

  testWidgets('맞바꾸면 찾은 경로도 거꾸로다. 경유가 없어도 된다', (tester) async {
    await _pump(tester);
    final t = AppLocale.ko.buildSync().journey;
    expect(find.text(t.routeOf(i: 1, n: 2)), findsOneWidget);
    double top(String line) => tester.getTopLeft(find.textContaining(_book.lines[line]!).first).dy;
    expect(top('l1'), lessThan(top('l2')));
    await tester.tap(find.byKey(const ValueKey('journey-swap')));
    await tester.pumpAndSettle();
    expect(find.text(t.routeOf(i: 1, n: 2)), findsOneWidget);
    expect(top('l2'), lessThan(top('l1')));
  });

  for (final locale in AppLocale.values) {
    testWidgets('320폭·가장 큰 글자에서 후보 줄·시트·경유 줄·V 경계 줄이 넘치지 않는다 (${locale.languageCode})', (tester) async {
      await _pump(tester, locale: locale, width: 320, scale: maxTextScale, via: [(node: 'q', name: _names['q']!)]);
      expect(tester.takeException(), isNull);
      // 스위치가 다음 줄로 내려가도 역 이름은 「경유」와 같은 줄에 남는다
      final t = locale.buildSync().journey;
      final name = tester.getRect(find.text(_names['q']!).first);
      expect(name.center.dy, closeTo(tester.getCenter(find.text(t.via).first).dy, 1));
      expect(tester.getTopLeft(find.byType(Switch).first).dy, greaterThan(name.bottom));
      await tester.pumpWidget(const SizedBox());
      await _pump(tester, locale: locale, width: 320, scale: maxTextScale);
      await tester.tap(find.text(t.routeOf(i: 1, n: 2)));
      await tester.pumpAndSettle();
      expect(find.byType(JourneyChoiceTile), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });
  }
}
