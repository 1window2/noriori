import 'dart:io';

import 'package:flutter/material.dart';
import 'package:noriori/features/record/controller/record_list_controller.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/record_names.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/features/record/controller/hub_visit_controller.dart';
import 'package:noriori/features/record/ui/map_sheets.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import 'shown_text.dart';

// 환승역 「이 역에 가 봤음」 토글 (노선 고르기 카드·노선 시트 아래).

const _today = '2026-12-19';
const _hub = 'sh_x1';

NetAttr _attr(String edge, String line) => NetAttr(
      edgeId: edge,
      lineId: line,
      operatorId: 'o',
      lineageId: 'lg-$line',
      carryoverGroup: 'c-$line',
      period: const NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate),
    );

/// 이름이 짧은 노선 둘. 카드가 가장 좁은 폭(220dp)이 된다.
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

Widget _picker({Widget? footer}) => LinePicker(
      at: const Offset(180, 120),
      lines: tappedLines(_network, const [1], today: _today),
      names: const {'a': 'A', 'b': 'B'},
      onPick: (_) {},
      onInfo: (_) {},
      title: 'X',
      footer: footer,
    );

double _cardWidth(WidgetTester tester) => tester.getSize(find.byType(IntrinsicWidth)).width;

void main() {
  // 시험 기본 글꼴은 글자마다 1em이라 실기기보다 넓다. 앱 글꼴을 실어 폭을 실기기와 같게 잰다
  setUpAll(() async {
    final loader = FontLoader(appFontFamily);
    for (final weight in const ['Regular', 'Medium', 'Bold']) {
      loader.addFont(File('assets/fonts/Pretendard-Regular.otf'.replaceFirst('Regular', weight)).readAsBytes().then(ByteData.sublistView));
    }
    await loader.load();
  });

  group('JR·JR 외 환승역', () {
    for (final locale in AppLocale.values) {
      for (final scale in const [1.0, maxTextScale]) {
        testWidgets('${locale.languageCode} × $scale: 토글이 카드를 넓히지 않고 넘치지 않는다', (tester) async {
          final overrides = [hubVisitProvider(_hub).overrideWithValue(_state(toned: const {RailTone.jr, RailTone.other}))];
          await _pump(tester, _picker(), locale: locale, scale: scale, overrides: overrides);
          final bare = _cardWidth(tester);
          await _pump(
            tester,
            _picker(footer: const HubVisitPanel(hub: _hub)),
            locale: locale,
            scale: scale,
            overrides: overrides,
          );
          expect(tester.takeException(), isNull);
          expect(_cardWidth(tester), bare, reason: '카드 폭은 노선 목록이 정한다');
          final common = locale.buildSync().common;
          final buttons = [for (final label in [common.jr, common.nonJr]) find.text(label)];
          for (final button in buttons) {
            expect(button, findsOneWidget);
            if (scale == 1.0) {
              expect(tester.renderObject<RenderParagraph>(button).didExceedMaxLines, isFalse, reason: '가장 좁은 카드에서도 글자가 잘리지 않는다');
            }
          }
          // 두 단추는 나란히, 폭이 같다
          final rects = [
            for (final button in buttons) tester.getRect(find.ancestor(of: button, matching: find.byType(Material)).first),
          ];
          expect(rects[0].top, rects[1].top);
          expect(rects[0].width, closeTo(rects[1].width, 0.01));
          expect(rects[0].height, greaterThanOrEqualTo(44));
        });
      }
    }

    testWidgets('켜짐·꺼짐·잠김을 체크·자물쇠와 접근성 토글 상태로 알린다', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pump(
        tester,
        _picker(footer: const HubVisitPanel(hub: _hub)),
        overrides: [hubVisitProvider(_hub).overrideWithValue(_state(locked: const {RailTone.jr}))],
      );
      expect(find.byIcon(Icons.lock_outline), findsOneWidget);
      expect(find.byIcon(Icons.check), findsNothing);
      expect(
        tester.getSemantics(find.bySemanticsLabel('이 역에 가 봤음 · JR')),
        matchesSemantics(label: '이 역에 가 봤음 · JR', hasEnabledState: true, isEnabled: true, hasToggledState: true, isToggled: true, hasTapAction: true),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('이 역에 가 봤음 · JR 외')),
        matchesSemantics(label: '이 역에 가 봤음 · JR 외', hasEnabledState: true, isEnabled: true, hasToggledState: true, isToggled: false, hasTapAction: true),
      );
      // 잠긴 갈래를 누르면 기록에서 고치라는 안내가 뜬다
      await tester.tap(find.text('JR'));
      await tester.pump();
      expect(findShown(AppLocale.ko.buildSync().lineDetail.visitByRide), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('잠긴 갈래를 누르면 넘겨받은 처리를 부른다', (tester) async {
      final seen = <RailTone?>[];
      await _pump(
        tester,
        _picker(footer: HubVisitPanel(hub: _hub, onLocked: (_, tone) => seen.add(tone))),
        overrides: [hubVisitProvider(_hub).overrideWithValue(_state(locked: const {RailTone.other}))],
      );
      await tester.tap(find.text('JR 외'));
      await tester.pump();
      expect(seen, [RailTone.other]);
    });
  });

  testWidgets('한 갈래만 서는 환승역은 스위치 한 줄이고 그 갈래 색이다', (tester) async {
    await _pump(
      tester,
      const LineSheet(lineIds: [], hub: _hub),
      overrides: [
        networkProvider.overrideWithValue(_network),
        nameBookProvider.overrideWithValue(const NameBook(lines: {}, routes: {}, operators: {})),
        scoreTableProvider(const BasisCurrent()).overrideWithValue(const AsyncValue.loading()),
        hubVisitProvider(_hub).overrideWithValue(_state(tones: const {RailTone.jr}, visits: const [(id: 'v', node: 'x1', tone: null)])),
      ],
    );
    expect(tester.takeException(), isNull);
    final tile = tester.widget<SwitchListTile>(find.byType(SwitchListTile));
    expect(tile.value, isTrue);
    expect(find.byType(Divider), findsOneWidget);
  });

  testWidgets('토글은 시트를 연 채 곧 바뀌고 끌 때만 되돌리기를 띄운다. 잠긴 갈래는 안내를 띄운다', (tester) async {
    final dir = Directory.systemTemp.createTempSync('hub-toggle');
    final db = UserDb(openDirect(File('${dir.path}/user.sqlite')));
    final store = RecordStore(db, interpreter: RideInterpreter(_network), now: () => 5000);
    final commands = RecordCommands(store, () => 6000);
    var locked = const <RailTone>{};
    // 방문은 실제 DB에서 읽고, 갈래 상태는 그 방문으로 다시 만든다
    final overrides = [
      networkProvider.overrideWithValue(_network),
      nameBookProvider.overrideWithValue(const NameBook(lines: {}, routes: {}, operators: {})),
      scoreTableProvider(const BasisCurrent()).overrideWithValue(const AsyncValue.loading()),
      recordQueriesProvider.overrideWithValue(RecordQueries(db)),
      visitNamesProvider.overrideWithValue((visits) async => [for (final visit in visits) visit.label]),
      recordCommandsProvider.overrideWithValue(commands),
      deviceIdProvider.overrideWith((ref) async => 'd'),
      stationNameProvider.overrideWithValue((node) async => '역 $node'),
      hubVisitProvider(_hub).overrideWith((ref) {
        final visits = ref.watch(visitsProvider).value ?? const <VisitSummary>[];
        return _state(
          visits: [for (final v in visits) (id: v.visitId.value, node: v.node, tone: v.tone)],
          toned: {for (final v in visits) ?v.tone},
          locked: locked,
        );
      }),
    ];
    await _pump(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => showModalBottomSheet<void>(
            context: context,
            builder: (context) => const LineSheet(lineIds: [], hub: _hub),
          ),
          child: const Text('열기'),
        ),
      ),
      overrides: overrides,
    );
    Future<void> settle() async {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }

    final t = AppLocale.ko.buildSync().lineDetail;
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.check), findsNothing);

    await tester.tap(find.text('JR'));
    await settle();
    expect(find.byType(LineSheet), findsOneWidget, reason: '시트를 닫지 않는다');
    expect(find.byIcon(Icons.check), findsOneWidget, reason: 'JR 토글이 곧 켜진다');
    expect(find.byType(SnackBar), findsNothing, reason: '켤 때는 되돌리기를 띄우지 않는다');
    expect(findShown(t.visitAdded), findsNothing);
    final saved = (await tester.runAsync(() => RecordQueries(db).watchVisits(today: '2100-01-01').first))!;
    expect([for (final v in saved) (v.node, v.tone)], [('x1', RailTone.jr)]);

    // 다시 누르면 그 자리에서 꺼지고 되돌리기가 뜬다
    await tester.tap(find.text('JR'));
    await settle();
    expect(find.byType(LineSheet), findsOneWidget);
    expect(find.byIcon(Icons.check), findsNothing);
    expect(findShown(t.visitRemoved), findsOneWidget);
    expect((await tester.runAsync(() => RecordQueries(db).watchVisits(today: '2100-01-01').first))!, isEmpty);

    // 승하차로 잠긴 갈래는 시트를 닫고 안내를 띄운다
    locked = const {RailTone.other};
    ProviderScope.containerOf(tester.element(find.byType(LineSheet))).invalidate(hubVisitProvider(_hub));
    await tester.pump();
    await tester.tap(find.text('JR 외'));
    await tester.pumpAndSettle();
    expect(find.byType(LineSheet), findsNothing);
    expect(findShown(t.visitByRide), findsOneWidget);

    await tester.pumpAndSettle(const Duration(seconds: 6));
    // DB 스트림을 붙든 화면을 먼저 내린다
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(db.close);
    dir.deleteSync(recursive: true);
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
