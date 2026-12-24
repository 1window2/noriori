import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/date_text.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/widgets/text_rules.dart';
import 'package:noriori/features/record/controller/journey_controller.dart';
import 'package:noriori/features/record/controller/journey_display.dart';
import 'package:noriori/features/record/controller/record_list_controller.dart';
import 'package:noriori/features/record/ui/journey_screen.dart';
import 'package:noriori/features/record/ui/journey_station_picker.dart';
import 'package:noriori/features/record/ui/record_edit_screen.dart';
import 'package:noriori/features/record/ui/ride_tile.dart' show EndDot;
import 'package:noriori/features/record/ui/session_date.dart';
import 'package:noriori/features/record/ui/walk_text.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import 'shown_text.dart';

// 한 번에 기록의 경계 줄과 기본 탑승일 (DESIGN §6.1·§8.0, v1.1.0 설계 §3.4·§5·§12.1).

const _ongoing = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);

/// a –r1(l1)– x –r2(l2)– j(분기점) –r3(l3)– y1 ⇢(같은 역 묶음) y2 –r4(l4)– w –r5(l5)– z
/// 경계: x = C(직통 연결), j = P(통과 고정), y1→y2 = W(다른 노드), w = X(환승 연결뿐). [transfer]는 y1과 y2의 사이다.
Network _network([TransferKind transfer = TransferKind.direct]) {
  const chain = [
    ('r1', 'l1', 'a', 'x'),
    ('r2', 'l2', 'x', 'j'),
    ('r3', 'l3', 'j', 'y1'),
    ('r4', 'l4', 'y2', 'w'),
    ('r5', 'l5', 'w', 'z'),
  ];
  final edges = [for (final (i, (_, _, from, to)) in chain.indexed) NetEdge(id: 'e$i', n: i + 1, from: from, to: to, meters: 2000)];
  return Network(NetworkData(
    routes: [for (final (id, line, from, to) in chain) NetRoute(id: id, lineId: line, role: 'main', fromNode: from, toNode: to, closed: false)],
    edges: edges,
    routeEdges: [for (final (i, (id, _, _, _)) in chain.indexed) NetRouteEdge(routeId: id, seq: 0, edgeId: 'e$i')],
    stops: [
      for (final (id, _, from, to) in chain) ...[
        NetStop(routeId: id, seq: 0, node: from, kmCum: 0, isStop: from != 'j', isEndPoint: from == 'j', period: _ongoing),
        NetStop(routeId: id, seq: 1, node: to, kmCum: 2, isStop: to != 'j', isEndPoint: to == 'j', period: _ongoing),
      ],
    ],
    attrs: [
      for (final (i, (_, line, _, _)) in chain.indexed)
        NetAttr(edgeId: 'e$i', lineId: line, operatorId: 'o', lineageId: 'lg-$line', carryoverGroup: 'c-$line', period: _ongoing),
    ],
    lives: [for (final e in edges) NetLife(edgeId: e.id, suspended: false, period: _ongoing)],
    units: const [],
    publicNodes: const {'a', 'x', 'j', 'y1', 'y2', 'w', 'z'},
    nodeGroups: transfer == TransferKind.direct ? const {'y1': 'g-y', 'y2': 'g-y'} : const {},
    walks: [if (transfer != TransferKind.direct) NetWalk(from: 'y1', to: 'y2', period: _ongoing, kind: transfer)],
  ));
}

SelectorLink _link(int seq, String kind, String other, {String? side, String? next}) => SelectorLink(
      seq: seq,
      kind: kind,
      otherLineId: other,
      otherRouteId: null,
      validFromLo: '1900-01-01',
      validToHi: DateSpan.maxDate,
      side: side,
      nextStop: next,
    );

/// 계통마다의 연결. r1은 x에서 l2로 직통, r4는 w에서 l5로 환승뿐이다.
List<SelectorLink> _linksOf(String route) => switch (route) {
      'r1' => [_link(1, 'continue', 'l2', side: 'down', next: 'j')],
      'r4' => [_link(1, 'transfer', 'l5')],
      _ => const [],
    };

/// 좁은 폭·큰 글자에서 넘치기 쉽게 긴 이름을 준다.
const _names = {
  'a': 'Kokura Long Station',
  'x': 'Mojikō Retro Junction Station',
  'j': 'Biwajima Junction',
  'y1': 'Unuma Station East Exit',
  'y2': 'Shin-Unuma Meitetsu Station',
  'w': 'Fukushima Transfer Station',
  'z': 'Yonezawa Long Terminal',
};

const _book = NameBook(
  lines: {
    'l1': 'Kagoshima Main Line (extended name)',
    'l2': 'San-yō Main Line (extended name)',
    'l3': 'Inuyama Line (extended name)',
    'l4': 'Tōhoku Main Line (extended name)',
    'l5': 'Ōu Main Line (extended name)',
  },
  routes: {},
  operators: {},
);

/// 역 줄의 이름.
Finder _title(StopTitle title) => find.byWidgetPredicate((widget) => widget is WalkText && widget.title == title);

Future<void> _pump(
  WidgetTester tester, {
  AppLocale locale = AppLocale.ko,
  double width = 360,
  double height = 2400,
  double scale = 1.0,
  List<Override> overrides = const [],
  String today = '2026-12-19',
  bool withStations = true,
  Future<(List<SelectorLink>, List<SelectorLink>)> Function(({String a, String b, bool carry}) key)? links,
  bool settle = true,
  Map<String, String> names = _names,
  TransferKind transfer = TransferKind.direct,
}) async {
  LocaleSettings.setLocaleSync(locale);
  addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      networkProvider.overrideWithValue(_network(transfer)),
      nameBookProvider.overrideWithValue(_book),
      todayProvider.overrideWithValue(today),
      legLabelsProvider.overrideWith((ref, journey) async => [
            for (final leg in journey.legs) (line: _book.lines[leg.lineId] ?? leg.lineId, from: names[leg.from]!, to: names[leg.to]!),
          ]),
      boundaryLinksProvider.overrideWith((ref, key) => links?.call(key) ?? Future.value((_linksOf(key.a), _linksOf(key.b)))),
      // 후보는 작업 isolate 없이 같은 함수로 찾는다
      journeyWorkerProvider.overrideWith((ref) async => null),
      // 1.1.0 후보 표시: 색·계통 표가 빈 팩
      routeMarksProvider.overrideWith((ref) async => RouteMarks.empty),
      sameNamedProvider.overrideWith((ref) async => SameNames.none),
      serviceNamesProvider.overrideWith((ref) async => const <String, String>{}),
      nodeNamesOnProvider.overrideWithValue((nodes, {date}) async => {for (final n in nodes) n: names[n] ?? n}),
      journeyLinksProvider.overrideWithValue((route, carry) async => _linksOf(route)),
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
        home: withStations
            ? const JourneyScreen(initialFrom: (node: 'a', name: 'Kokura'), initialTo: (node: 'z', name: 'Yonezawa'))
            : const JourneyScreen(),
      ),
    ),
  ));
  // 읽는 중 표시는 돌아가는 그림이라 가라앉지 않는다
  settle ? await tester.pumpAndSettle() : await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  testWidgets('경계마다 판정대로: 직통 근거는 스위치(처음 켜짐)와 「직통 가능」, 분기점은 「통과」, 같은 역의 다른 노드·환승뿐은 「환승」', (tester) async {
    await _pump(tester);
    final t = AppLocale.ko.buildSync().journey;
    expect(find.byType(Switch), findsOneWidget);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    expect(find.text(noWidow(t.boundaryAlight)), findsOneWidget);
    expect(find.text(noWidow(t.boundaryThrough)), findsOneWidget);
    expect(findShown(t.boundaryPassed), findsOneWidget);
    // 환승 고정(w)과 같은 역의 다른 노드(y1→y2)는 둘 다 「환승」이고, 역 하나라 이름 하나에 걷는 표시가 없다
    expect(find.text(AppLocale.ko.buildSync().transferKind.direct), findsNWidgets(2));
    expect(_title(StopTitle(_names['y1']!)), findsOneWidget);
    expect(find.byType(WalkMark), findsNothing);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, AppLocale.ko.buildSync().session.save)).onPressed, isNotNull);
    expect(tester.takeException(), isNull);
  });

  for (final kind in const [TransferKind.indirect, TransferKind.walk]) {
    for (final locale in AppLocale.values) {
      testWidgets('${locale.languageCode} 다른 역까지 걷는 ${kind.name}: 두 이름을 걷는 표시로 잇고 갈래의 말을 적는다. 320dp·가장 큰 글자에서 넘치지 않는다', (tester) async {
        await _pump(tester, transfer: kind, locale: locale, width: 320, scale: 1.2);
        final words = locale.buildSync().transferKind;
        expect(_title(StopTitle.change(kind, _names['y1']!, _names['y2'])), findsOneWidget);
        expect(find.byType(WalkMark), findsOneWidget);
        expect(find.text(words.direct), findsOneWidget);
        expect(find.text(noWidow(kind == TransferKind.walk ? words.walk : words.indirect)), findsOneWidget);
        expect(find.text(noWidow(kind == TransferKind.walk ? words.indirect : words.walk)), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('같은 역의 다른 노드로 갈아타고 두 노드 이름이 같으면 역 이름을 한 번만 적는다', (tester) async {
    await _pump(tester, names: {..._names, 'y2': _names['y1']!});
    // 경계 줄은 이름 하나다. 한 역 안이라 걷는 표시도 없다
    expect(find.text(_names['y1']!), findsOneWidget);
    expect(find.byType(WalkMark), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('연결을 읽는 동안: 연결 없이 정한 경계(P)만 보이고 나머지는 확인 중, 저장 단추는 꺼짐', (tester) async {
    final pending = Completer<(List<SelectorLink>, List<SelectorLink>)>();
    await _pump(tester, links: (key) => pending.future, settle: false);
    final t = AppLocale.ko.buildSync().journey;
    expect(findShown(t.boundaryPassed), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(t.boundaryLoading)), findsNWidgets(3));
    expect(find.byType(Switch), findsNothing);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, AppLocale.ko.buildSync().session.save)).onPressed, isNull);
    pending.complete((const <SelectorLink>[], const <SelectorLink>[]));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp(t.boundaryLoading)), findsNothing);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, AppLocale.ko.buildSync().session.save)).onPressed, isNotNull);
  });

  testWidgets('읽기에 실패한 경계는 근거 없음(U): 스위치, 처음 켜짐, 「직통 가능」 없음', (tester) async {
    await _pump(tester, links: (key) async => throw StateError('읽기 실패'));
    final t = AppLocale.ko.buildSync().journey;
    // x·y1→y2·w 셋이 U다(도보도 연결이 없어 판정할 수 없다). 분기점은 연결 없이 통과다
    expect(find.byType(Switch), findsNWidgets(3));
    expect(find.text(noWidow(t.boundaryThrough)), findsNothing);
    expect(findShown(t.boundaryPassed), findsOneWidget);
  });

  testWidgets('끈 스위치는 날짜를 바꿔 경로가 다시 나와도 같은 경계면 그대로다', (tester) async {
    await _pump(tester);
    final t = AppLocale.ko.buildSync();
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
    await tester.tap(find.text(t.session.dateTitle));
    await tester.pumpAndSettle();
    await tester.enterText(find.descendant(of: find.byType(SessionDateDialog), matching: find.byType(TextField)), '2020-05-05');
    await tester.tap(find.widgetWithText(FilledButton, t.session.apply));
    await tester.pumpAndSettle();
    expect(find.text(dateText(t, '2020-05-05')), findsOneWidget);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
  });

  for (final locale in AppLocale.values) {
    testWidgets('320폭·가장 큰 글자에서 경계 줄이 넘치지 않는다 (${locale.languageCode})', (tester) async {
      await _pump(tester, locale: locale, width: 320, scale: maxTextScale);
      expect(find.byType(Switch), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  // 이관 이음매: x 경계(직통 근거 C)에 이음매를 단 경로. 스위치는 처음 꺼지고 「직통 가능」 대신 「{날짜} 이관 · 이후 직통」이다
  Override seamAt(String? raw, {List<String> detour = const []}) => journeyProvider.overrideWith((ref, pick) {
        final found = planJourney(_network(), pick.from, pick.to,
            date: pick.date == null ? null : DateSpan.parse(pick.date!), today: '2026-12-19') as Journey;
        return JourneyDefault(
            first: Journey(found.legs,
                day: found.day,
                dated: found.dated,
                seams: [SeamInfo(raw), for (var i = 2; i < found.legs.length; i++) null],
                detour: detour));
      });

  for (final locale in AppLocale.values) {
    testWidgets('이음매 경계: 스위치 처음 꺼짐, 「{날짜} 이관 · 이후 직통」, 320폭·가장 큰 글자에서 넘치지 않음 (${locale.languageCode})', (tester) async {
      await _pump(tester, locale: locale, width: 320, scale: maxTextScale, overrides: [seamAt('1997-10-01', detour: const ['l3'])]);
      final t = locale.buildSync();
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
      expect(find.text(t.journey.seamThrough(date: dateText(t, '1997-10-01'))), findsOneWidget);
      expect(find.text(noWidow(t.journey.boundaryThrough)), findsNothing);
      expect(find.text(t.journey.detour(lines: _book.lines['l3']!)), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('이관일을 모르는 이음매는 날짜 없이 「이관 · 이후 직통」', (tester) async {
    await _pump(tester, overrides: [seamAt(null)]);
    expect(find.text(AppLocale.ko.buildSync().journey.seamThroughUndated), findsOneWidget);
  });

  for (final locale in AppLocale.values) {
    testWidgets('길 없음: 까닭(그날 운휴 노선)을 적고 320폭·가장 큰 글자에서 넘치지 않는다 (${locale.languageCode})', (tester) async {
      await _pump(tester, locale: locale, width: 320, scale: maxTextScale, overrides: [
        journeyProvider.overrideWith((ref, pick) =>
            const JourneyDefault(first: JourneyMiss(from: JourneyMissReason.suspended, suspendedLines: ['l1', 'l2']))),
      ]);
      final t = locale.buildSync().journey;
      expect(find.text(t.suspendedMiss(lines: '${_book.lines['l1']} · ${_book.lines['l2']}')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  group('역 고르기 노선 줄', () {
    Future<void> pumpNames(WidgetTester tester, List<String> names, {AppLocale locale = AppLocale.ko, String? tail}) async {
      LocaleSettings.setLocaleSync(locale);
      addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final t = locale.buildSync().journey;
      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(size: Size(320, 800), textScaler: TextScaler.linear(maxTextScale)),
          child: Scaffold(
            body: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: LineNamesText(names: names, tail: tail, more: (n) => t.linesMore(n: n)),
            ),
          ),
        ),
      ));
    }

    String shown(WidgetTester tester) => tester.widget<Text>(find.descendant(of: find.byType(LineNamesText), matching: find.byType(Text))).data!;

    for (final locale in AppLocale.values) {
      testWidgets('넘치면 두 줄에 맞게 줄이고 「외 n」을 붙인다 (${locale.languageCode})', (tester) async {
        final names = [for (var i = 0; i < 12; i++) 'Very Long Railway Line Name $i'];
        await pumpNames(tester, names, locale: locale);
        final t = locale.buildSync().journey;
        final text = shown(tester);
        final n = RegExp(r'\d+').allMatches(text.split(LineNamesText.separator).last).map((m) => int.parse(m.group(0)!)).last;
        final kept = text.split(LineNamesText.separator).length - 1;
        expect(text.endsWith(t.linesMore(n: n)), isTrue, reason: text);
        expect(kept + n, names.length);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('들어가면 모두 「 · 」로 잇고 꼬리 글을 끝에 단다', (tester) async {
      await pumpNames(tester, const ['A', 'B'], tail: 'idle');
      expect(shown(tester), 'A · B · idle');
    });
  });

  testWidgets('기록 수정: 구조상 서지 않는 끝(분기점)의 승하차 스위치는 꺼져 있고 「통과」다. 서는 끝은 그대로 고칠 수 있다', (tester) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const ride = Ride(
      rideId: RideId('r1'),
      legs: [
        RideLeg(
          seq: 0,
          lineId: LineId('l2'),
          routeId: RouteId('r2'),
          fromNode: NodeId('x'),
          toNode: NodeId('j'),
          lineLabel: '노선',
          fromLabel: '가',
          toLabel: '분기점',
        ),
      ],
      datasetVersion: 'x',
      createdAt: 1,
      updatedAt: 1,
      deviceId: 'd',
      dateInput: '2020-05-05',
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [
        networkProvider.overrideWithValue(_network()),
        todayProvider.overrideWithValue('2026-12-19'),
        rideProvider('r1').overrideWith((ref) async => ride),
        nameBookProvider.overrideWithValue(_book),
      ],
      child: TranslationProvider(
        child: MaterialApp(
          theme: appTheme(Brightness.light),
          locale: const Locale('ko'),
          supportedLocales: AppLocaleUtils.supportedLocales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: const RecordEditScreen(rideId: 'r1'),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final t = AppLocale.ko.buildSync();
    final from = tester.widget<SwitchListTile>(find.widgetWithText(SwitchListTile, t.editRide.fromAlighted));
    final to = tester.widget<SwitchListTile>(find.widgetWithText(SwitchListTile, t.editRide.toAlighted));
    expect([from.value, from.onChanged != null], [true, true]);
    expect([to.value, to.onChanged != null], [false, false]);
    expect(find.descendant(of: find.widgetWithText(SwitchListTile, t.editRide.toAlighted), matching: findShown(t.journey.boundaryPassed)), findsOneWidget);
    // 구간 카드의 끝 점도 통과(빈 점)다
    expect([for (final dot in tester.widgetList<EndDot>(find.byType(EndDot))) dot.filled], [true, false]);
    expect(tester.takeException(), isNull);
  });

  group('기본 탑승일 (04:00 경계)', () {
    // 2026-12-21 03:59 JST = 2026-12-20 18:59 UTC
    final before = DateTime.utc(2026, 12, 20, 18, 59).millisecondsSinceEpoch;
    final at = DateTime.utc(2026, 12, 20, 19).millisecondsSinceEpoch;

    test('03:59는 전날, 04:00은 오늘. 오늘(예정 판정)은 자정 기준 그대로', () {
      for (final (now, want) in [(before, '2026-12-20'), (at, '2026-12-21')]) {
        final container = ProviderContainer(overrides: [nowProvider.overrideWithValue(() => now)]);
        addTearDown(container.dispose);
        expect(container.read(rideDefaultDateProvider), want);
        expect(container.read(todayProvider), '2026-12-21');
      }
    });

    test('오늘을 따로 정한 곳(시험)은 그 오늘을 그대로 쓴다', () {
      final container = ProviderContainer(overrides: [
        nowProvider.overrideWithValue(() => before),
        todayProvider.overrideWithValue('2020-01-01'),
      ]);
      addTearDown(container.dispose);
      expect(container.read(rideDefaultDateProvider), '2020-01-01');
    });

    for (final locale in AppLocale.values) {
      testWidgets('03:59: 한 번에 기록의 날짜는 전날이고 「막차 기준 전날」 한 줄, 04:00: 오늘이고 안내 없음 (${locale.languageCode})', (tester) async {
        final t = locale.buildSync();
        Future<void> open(int now) async {
          LocaleSettings.setLocaleSync(locale);
          addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
          tester.view.physicalSize = const Size(320, 1600);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          await tester.pumpWidget(ProviderScope(
            key: UniqueKey(),
            overrides: [
              networkProvider.overrideWithValue(_network()),
              nameBookProvider.overrideWithValue(_book),
              nowProvider.overrideWithValue(() => now),
            ],
            child: TranslationProvider(
              child: MaterialApp(
                theme: appTheme(Brightness.light),
                locale: locale.flutterLocale,
                supportedLocales: AppLocaleUtils.supportedLocales,
                localizationsDelegates: GlobalMaterialLocalizations.delegates,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(maxTextScale)),
                  child: child!,
                ),
                home: const JourneyScreen(),
              ),
            ),
          ));
          await tester.pumpAndSettle();
        }

        await open(before);
        expect(find.text(dateText(t, '2026-12-20')), findsOneWidget);
        expect(findShown(t.session.lastTrainDay), findsOneWidget);
        expect(tester.takeException(), isNull);
        // 앞 화면의 상태가 남지 않게 한 번 비운다
        await tester.pumpWidget(const SizedBox.shrink());
        await open(at);
        expect(find.text(dateText(t, '2026-12-21')), findsOneWidget);
        expect(findShown(t.session.lastTrainDay), findsNothing);
      });
    }

    testWidgets('기본값과 다른 날을 고르면 안내가 없다', (tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [nowProvider.overrideWithValue(() => before)],
        child: TranslationProvider(
          child: const MaterialApp(home: Scaffold(body: Column(children: [LastTrainDayNote(dateInput: '2026-12-19'), LastTrainDayNote(dateInput: null)]))),
        ),
      ));
      await tester.pump();
      expect(findShown(AppLocale.ko.buildSync().session.lastTrainDay), findsNothing);
    });
  });
}
