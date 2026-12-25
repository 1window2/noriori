import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori/app/date_text.dart';
import 'package:noriori/app/record_names.dart';
import 'package:noriori/app/router.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/widgets/nav_tile.dart';
import 'package:noriori/app/widgets/tab_title.dart';
import 'package:noriori/features/map/ui/map_home_screen.dart' show MapFeature;
import 'package:noriori/features/record/controller/record_list_controller.dart';
import 'package:noriori/features/record/controller/ride_query_controller.dart';
import 'package:noriori/features/record/ui/journey_rows.dart';
import 'package:noriori/features/record/ui/map_sheets.dart';
import 'package:noriori/features/record/ui/record_list_screen.dart';
import 'package:noriori/features/record/ui/ride_query_bar.dart';
import 'package:noriori/features/record/ui/ride_tile.dart';
import 'package:noriori/features/stats/controller/stats_controller.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import 'shown_text.dart';

// 탑승 기록 목록: 휴지통 삭제, 안 B 두 줄, 필터·정렬 팝업, 실시간 검색, 노선·역 기준 목록 (DESIGN §8.2).

const _ongoing = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);

/// JR 노선 하나(l_jr)와 JR 외 노선 하나(l_pv).
final _network = Network(
  const NetworkData(
    routes: [],
    edges: [],
    routeEdges: [],
    stops: [],
    attrs: [
      NetAttr(edgeId: 'e1', lineId: 'l_jr', operatorId: 'jr', lineageId: 'a', carryoverGroup: 'a', period: _ongoing),
      NetAttr(edgeId: 'e2', lineId: 'l_pv', operatorId: 'pv', lineageId: 'b', carryoverGroup: 'b', period: _ongoing),
    ],
    lives: [],
    units: [],
    publicNodes: {},
    nodeGroups: {},
    operators: [NetOperator(id: 'jr', category: 'jr'), NetOperator(id: 'pv', category: 'generalPrivate')],
    lineOrder: ['l_jr', 'l_pv'],
  ),
);

const _a = RideSummary(
  rideId: RideId('a'),
  status: ResolveStatus.ok,
  lineLabel: '야마노테선',
  fromLabel: '신주쿠',
  toLabel: '하라주쿠',
  lineId: 'l_jr',
  date: '2024-03-02',
  dateInput: '2024-03-02',
  km10: 3660,
  createdAtMs: 10,
  updatedAtMs: 10,
  importSource: 'noritsubushi:a.csv',
  fromAlighted: true,
  toAlighted: false,
  transferCount: 2,
  lineIds: {'l_jr'},
);

const _b = RideSummary(
  rideId: RideId('b'),
  status: ResolveStatus.ok,
  lineLabel: '도요코선',
  fromLabel: '시부야',
  toLabel: '요코하마',
  lineId: 'l_pv',
  date: '2023-01-01',
  dateInput: '2023-01-01',
  km10: 242,
  createdAtMs: 20,
  updatedAtMs: 20,
  fromAlighted: true,
  toAlighted: true,
  lineIds: {'l_pv'},
);

const _c = RideSummary(
  rideId: RideId('c'),
  status: ResolveStatus.ok,
  lineLabel: '주오선',
  fromLabel: '도쿄',
  toLabel: '다치카와',
  lineId: 'l_jr',
  createdAtMs: 30,
  updatedAtMs: 30,
  fromAlighted: true,
  toAlighted: true,
  lineIds: {'l_jr'},
);

Finder _row(String from) => find.textContaining('$from → ');

Future<void> _pump(
  WidgetTester tester,
  Widget home, {
  List<Override> overrides = const [],
  AppLocale locale = AppLocale.ko,
  double width = 360,
  double scale = 1.0,
}) async {
  LocaleSettings.setLocaleSync(locale);
  addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
  tester.view.physicalSize = Size(width, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [networkProvider.overrideWithValue(_network), ...overrides],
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
          home: home,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// 기록 탭의 탑승 기록과 같은 짜임: 위의 [필터] [정렬] [검색]과 아래 목록.
Widget _listHome() => Scaffold(
      appBar: AppBar(actions: const [RideQueryActions(scope: RideScope.home)]),
      body: const RecordListScreen(),
    );

List<Override> _rides(List<RideSummary> rides) => [rideListProvider.overrideWith((ref) => Stream.value(rides))];

double _top(Finder finder) => finder.evaluate().isEmpty ? double.infinity : (finder.evaluate().first.renderObject! as RenderBox).localToGlobal(Offset.zero).dy;

void main() {
  group('안 B 두 줄', () {
    for (final locale in AppLocale.values) {
      testWidgets('●/○ 점, 둘째 줄의 거리·날짜·출처·환승·역할, 휴지통 (${locale.languageCode})', (tester) async {
        final handle = tester.ensureSemantics();
        final t = locale.buildSync().record;
        var deleted = 0;
        await _pump(
          tester,
          Scaffold(body: Column(children: [RideCard(ride: _a, stationRole: NodeRole.passed, onTap: () {}, onDelete: () => deleted++)])),
          locale: locale,
          width: 1200,
        );
        expect(tester.takeException(), isNull);
        // 첫 줄: 승하차는 꽉 찬 점, 지나감은 빈 점
        expect(_row('신주쿠'), findsOneWidget);
        expect([for (final dot in tester.widgetList<EndDot>(find.byType(EndDot))) dot.filled], [true, false]);
        // 점과 이름 사이 4dp
        final dot = tester.getRect(find.byType(EndDot).first);
        final title = tester.getRect(_row('신주쿠'));
        expect(dot.left - title.left, lessThan(1));
        // 화면 읽기는 점을 뜻으로 읽는다
        expect(
          find.bySemanticsLabel(RegExp('^${RegExp.escape('${t.boarded(name: '신주쿠')}, ${t.passedAt(name: '하라주쿠')}, 야마노테선 · ')}')),
          findsOneWidget,
        );
        // 둘째 줄: 노선 · 거리 · 날짜 · 출처 · 환승 · 역할. 거리는 오른쪽 끝이 아니라 노선 바로 뒤다
        final meta = find.textContaining('야마노테선 · ${t.km(km: '366.0')} · ');
        expect(meta, findsOneWidget);
        final metaText = tester.widget<Text>(meta).textSpan!.toPlainText();
        expect(metaText, endsWith(' · ${t.sourceNoritsubushi} · ${t.transfers(n: 2)} · ${t.rolePassed}'));
        expect(tester.widget<Text>(meta).maxLines, 1);
        // 휴지통: 48dp, 차분한 색, 「삭제: 출발→도착」
        final trash = find.byTooltip(t.deleteRide(from: '신주쿠', to: '하라주쿠'));
        expect(trash, findsOneWidget);
        expect(tester.getSize(trash).width, greaterThanOrEqualTo(48));
        expect(tester.getSize(trash).height, greaterThanOrEqualTo(48));
        await tester.tap(trash);
        expect(deleted, 1);
        handle.dispose();
      });
    }

    testWidgets('긴 역 이름은 한 줄에서 말줄임하고 흐르지 않는다. 출처가 다른 가져오기·직접 기록', (tester) async {
      const long = RideSummary(
        rideId: RideId('l'),
        status: ResolveStatus.ok,
        lineLabel: '아주 긴 노선 이름 아주 긴 노선 이름',
        fromLabel: 'Higashi-Hannō-Kōen-mae-Station-Very-Long-Name',
        toLabel: 'Nishi-Kokubunji-Kōen-mae-Station-Very-Long-Name',
        importSource: 'other-app',
        fromAlighted: false,
        toAlighted: true,
      );
      await _pump(tester, const Scaffold(body: Column(children: [RideTile(ride: long), RideTile(ride: _b)])), width: 320);
      expect(tester.takeException(), isNull);
      final rich = tester.widget<RichText>(find.descendant(of: find.byType(RideTile).first, matching: find.byType(RichText)).first);
      expect(rich.maxLines, 1);
      expect(rich.overflow, TextOverflow.ellipsis);
      expect([for (final dot in tester.widgetList<EndDot>(find.byType(EndDot))) dot.filled], [false, true, true, true]);
      expect(find.textContaining(' · 가져옴'), findsOneWidget);
      // 직접 기록은 출처를 적지 않고, onDelete가 없으면 휴지통도 없다
      expect(find.textContaining('도요코선 · 24.2 km · '), findsOneWidget);
      expect(findShownContaining('노리츠부시'), findsNothing);
      expect(find.byIcon(Icons.delete_outline), findsNothing);
    });
    testWidgets('끝 역 점은 그 끝 노선의 갈래 색: JR 초록·JR 외 파랑, 직통은 끝마다, 노선을 모르면 기본 파랑', (tester) async {
      const mixed = RideSummary(
        rideId: RideId('m'),
        status: ResolveStatus.ok,
        lineLabel: '직통',
        fromLabel: '가',
        toLabel: '나',
        lineId: 'l_jr',
        toLineId: 'l_pv',
        date: '2024-03-02',
        dateInput: '2024-03-02',
        fromAlighted: true,
        toAlighted: false,
        lineIds: {'l_jr', 'l_pv'},
      );
      const reverse = RideSummary(
        rideId: RideId('r'),
        status: ResolveStatus.ok,
        lineLabel: '직통',
        fromLabel: '다',
        toLabel: '라',
        lineId: 'l_pv',
        toLineId: 'l_jr',
        fromAlighted: false,
        toAlighted: true,
        lineIds: {'l_jr', 'l_pv'},
      );
      const unresolved = RideSummary(
        rideId: RideId('u'),
        status: ResolveStatus.needsInput,
        lineLabel: '?',
        fromLabel: '마',
        toLabel: '바',
        fromAlighted: true,
        toAlighted: true,
      );
      await _pump(
        tester,
        const Scaffold(
          body: Column(
            children: [
              RideTile(ride: _a),
              RideTile(ride: _b),
              RideTile(ride: mixed),
              RideTile(ride: reverse),
              RideTile(ride: unresolved),
            ],
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      final tokens = tester.element(find.byType(RideTile).first).tokens;
      expect(tokens.lineRiddenJr, isNot(tokens.lineRiddenOther));
      final dots = tester.widgetList<EndDot>(find.byType(EndDot)).toList();
      expect([for (final dot in dots) dot.color], [
        tokens.lineRiddenJr, tokens.lineRiddenJr, // JR 노선
        tokens.lineRiddenOther, tokens.lineRiddenOther, // JR 외 노선
        tokens.lineRiddenJr, tokens.lineRiddenOther, // JR → JR 외 직통
        tokens.lineRiddenOther, tokens.lineRiddenJr, // JR 외 → JR 직통
        null, null, // 노선을 모르는 기록
      ]);
      // 꽉 찬 점은 그 색으로 채우고, 빈 점은 그 색 1.5dp 테에 바탕색이다
      BoxDecoration paint(int i) =>
          tester.widget<Container>(find.descendant(of: find.byType(EndDot).at(i), matching: find.byType(Container))).decoration! as BoxDecoration;
      expect(paint(4).color, tokens.lineRiddenJr);
      expect(paint(4).border, isNull);
      expect(paint(5).color, tokens.surface);
      expect((paint(5).border! as Border).top.color, tokens.lineRiddenOther);
      expect((paint(5).border! as Border).top.width, 1.5);
      expect(paint(8).color, tokens.lineRidden);
    });
  });

  group('휴지통 삭제', () {
    testWidgets('밀어서 지우기는 없고, 휴지통으로 지운 뒤 되돌리기로 살린다. 고르는 동안은 휴지통을 숨긴다', (tester) async {
      final dir = Directory.systemTemp.createTempSync('ride-trash');
      final db = UserDb(openDirect(File('${dir.path}/user.sqlite')));
      final store = RecordStore(db, interpreter: RideInterpreter(_network), now: () => 5000);
      const leg = RideLeg(
        seq: 0,
        lineId: LineId('l_jr'),
        routeId: RouteId('r'),
        fromNode: NodeId('n1'),
        toNode: NodeId('n2'),
        lineLabel: '야마노테선',
        fromLabel: '가',
        toLabel: '나',
      );
      const ride = Ride(rideId: RideId('x'), legs: [leg], datasetVersion: 'e', createdAt: 1, updatedAt: 1, deviceId: 'd');
      await tester.runAsync(() => store.apply(const Change(before: [], after: [ride])));
      Future<bool> deleted() async => (await tester.runAsync(store.allRides))!.single.isDeleted;
      const summary = RideSummary(
        rideId: RideId('x'),
        status: ResolveStatus.ok,
        lineLabel: '야마노테선',
        fromLabel: '가',
        toLabel: '나',
        fromAlighted: true,
        toAlighted: true,
      );
      await _pump(tester, _listHome(), overrides: [
        ..._rides(const [summary, _b]),
        recordCommandsProvider.overrideWithValue(RecordCommands(store, () => 6000)),
      ]);
      expect(find.byType(Dismissible), findsNothing);
      await tester.drag(_row('가'), const Offset(-300, 0));
      await tester.pumpAndSettle();
      expect(await deleted(), isFalse, reason: '밀어서는 지우지 않는다');

      // 고르는 동안에는 줄마다의 휴지통이 없다
      await tester.longPress(_row('가'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.delete_outline), findsNothing);
      await tester.tap(find.byTooltip('취소'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.delete_outline), findsNWidgets(2));

      await tester.tap(find.byTooltip('삭제: 가→나'));
      await tester.pumpAndSettle();
      expect(await deleted(), isFalse, reason: '먼저 묻는다');
      await tester.tap(find.byKey(const ValueKey('confirm-delete')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
      expect(await deleted(), isTrue);
      await tester.pump(const Duration(milliseconds: 750));
      expect(findShown('기록 삭제됨'), findsOneWidget);
      await tester.tap(find.text('되돌리기'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
      expect(await deleted(), isFalse);
      await tester.pumpAndSettle(const Duration(seconds: 6));
      await tester.runAsync(db.close);
      dir.deleteSync(recursive: true);
    });

    testWidgets('역 방문 목록도 밀지 않고 휴지통으로 지운다', (tester) async {
      await _pump(tester, const Scaffold(body: VisitListView()), overrides: [
        visitsProvider.overrideWith(
          (ref) => Stream.value(const [VisitSummary(visitId: VisitId('v'), node: 'n', label: '신주쿠')]),
        ),
      ]);
      expect(find.byType(Dismissible), findsNothing);
      final trash = find.byTooltip('삭제: 신주쿠');
      expect(trash, findsOneWidget);
      expect(tester.getSize(trash).height, greaterThanOrEqualTo(48));
      // 글은 다른 목록과 같은 왼쪽 선, 휴지통 그림의 오른쪽 끝도 같은 여백이다
      expect(tester.getTopLeft(find.text('신주쿠')).dx, pageGutter);
      expect(tester.getTopRight(find.descendant(of: trash, matching: find.byType(Icon))).dx, 360 - pageGutter);
    });

    for (final locale in AppLocale.values) {
      testWidgets('여럿을 골라 지우면 몇 건을 지웠는지 알린다 (${locale.languageCode})', (tester) async {
        final dir = Directory.systemTemp.createTempSync('ride-bulk');
        final db = UserDb(openDirect(File('${dir.path}/user.sqlite')));
        final store = RecordStore(db, interpreter: RideInterpreter(_network), now: () => 5000);
        const leg = RideLeg(
          seq: 0,
          lineId: LineId('l_jr'),
          routeId: RouteId('r'),
          fromNode: NodeId('n1'),
          toNode: NodeId('n2'),
          lineLabel: '야마노테선',
          fromLabel: '가',
          toLabel: '나',
        );
        await tester.runAsync(() => store.apply(Change(before: const [], after: [
              for (final id in const ['a', 'b'])
                Ride(rideId: RideId(id), legs: const [leg], datasetVersion: 'e', createdAt: 1, updatedAt: 1, deviceId: 'd'),
            ])));
        await _pump(
          tester,
          _listHome(),
          overrides: [
            ..._rides(const [_a, _b]),
            recordCommandsProvider.overrideWithValue(RecordCommands(store, () => 6000)),
          ],
          locale: locale,
        );
        final t = locale.buildSync().record;
        await tester.longPress(_row('신주쿠'));
        await tester.pumpAndSettle();
        await tester.tap(_row('시부야'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, t.delete));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('confirm-delete')));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 750));
        expect(findShown(t.deletedCount(n: 2)), findsOneWidget);
        expect(t.deletedCount(n: 2), contains('2'));
        await tester.pumpAndSettle(const Duration(seconds: 6));
        await tester.runAsync(db.close);
        dir.deleteSync(recursive: true);
      });
    }

    testWidgets('역 방문 목록의 휴지통 삭제는 5초 되돌리기를 띄운다', (tester) async {
      final dir = Directory.systemTemp.createTempSync('visit-trash');
      final db = UserDb(openDirect(File('${dir.path}/user.sqlite')));
      final store = RecordStore(db, interpreter: RideInterpreter(_network), now: () => 5000);
      final commands = RecordCommands(store, () => 6000);
      await tester.runAsync(() => commands.addVisit(node: 'n', label: '신주쿠', deviceId: 'd', id: 'v1'));
      await _pump(tester, const Scaffold(body: VisitListView()), overrides: [
        recordQueriesProvider.overrideWithValue(RecordQueries(db)),
        visitNamesProvider.overrideWithValue((visits) async => [for (final visit in visits) visit.label]),
        recordCommandsProvider.overrideWithValue(commands),
      ]);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
      await tester.tap(find.byTooltip('삭제: 신주쿠'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('confirm-delete')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 750));
      expect(findShown('방문 삭제됨'), findsOneWidget);
      expect(find.text('되돌리기'), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 6));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      await tester.runAsync(db.close);
      dir.deleteSync(recursive: true);
    });
  });

  group('필터·정렬', () {
    testWidgets('필터 팝업: 취소는 버리고 확인은 걸고 초기화는 되돌린다. 깔때기가 차고 강조색이 된다', (tester) async {
      await _pump(tester, _listHome(), overrides: _rides(const [_a, _b, _c]));
      final accent = Theme.of(tester.element(find.byType(RecordListScreen))).colorScheme.primary;
      expect(find.byIcon(Icons.filter_alt_outlined), findsOneWidget);
      expect(find.byIcon(Icons.filter_alt), findsNothing);

      Future<void> open() async {
        await tester.tap(find.byWidgetPredicate((w) => w is IconButton && (w.tooltip == '필터' || w.tooltip == '필터 적용 중')));
        await tester.pumpAndSettle();
      }

      bool checked(String label) =>
          tester.widget<CheckboxListTile>(find.widgetWithText(CheckboxListTile, label)).value!;

      await open();
      for (final head in ['검색어 매칭 범위', '노선', '출처']) {
        expect(find.text(head), findsOneWidget);
      }
      for (final label in ['승차역', '하차역', '구간 포함 역', 'JR', 'JR 외', '직접 기록', '노리츠부시']) {
        expect(checked(label), isTrue, reason: '$label 기본은 켬');
      }
      await tester.tap(find.text('JR 외'));
      await tester.pump();
      expect(checked('JR 외'), isFalse);
      await tester.tap(find.text('취소'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.filter_alt_outlined), findsOneWidget, reason: '취소는 버린다');
      expect(_row('시부야'), findsOneWidget);

      await open();
      expect(checked('JR 외'), isTrue);
      await tester.tap(find.text('JR 외'));
      await tester.tap(find.text('확인'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.filter_alt), findsOneWidget);
      expect(tester.widget<Icon>(find.byIcon(Icons.filter_alt)).color, accent);
      expect(find.byTooltip('필터 적용 중'), findsOneWidget);
      expect(_row('시부야'), findsNothing, reason: 'JR 외 기록이 빠진다');
      expect(_row('신주쿠'), findsOneWidget);
      expect(_row('도쿄'), findsOneWidget);

      await open();
      await tester.tap(find.text('초기화'));
      await tester.pump();
      expect(checked('JR 외'), isTrue);
      await tester.tap(find.text('확인'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.filter_alt_outlined), findsOneWidget);
      expect(_row('시부야'), findsOneWidget);

      // 0건이면 조건에 맞는 기록 없음과 필터 초기화
      await open();
      await tester.tap(find.text('직접 기록'));
      await tester.tap(find.text('노리츠부시'));
      await tester.tap(find.text('확인'));
      await tester.pumpAndSettle();
      expect(find.text('조건에 맞는 기록 없음'), findsOneWidget);
      await tester.tap(find.text('필터 초기화'));
      await tester.pumpAndSettle();
      expect(findShown('조건에 맞는 기록 없음'), findsNothing);
      expect(find.byIcon(Icons.filter_alt_outlined), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('필터 초기화는 검색 칸의 글자도 지운다', (tester) async {
      await _pump(tester, _listHome(), overrides: [..._rides([_a, _b]), rideSearchIndexProvider.overrideWith((ref) async => const RideSearchIndex())]);
      await tester.tap(find.byIcon(Icons.search));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '없는역');
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(tester.element(find.byType(RecordListScreen)));
      container.read(rideQueryProvider(RideScope.home).notifier).setFilter(const RideFilter(jr: false));
      await tester.pumpAndSettle();
      await tester.tap(find.text('필터 초기화'));
      await tester.pumpAndSettle();
      expect(_row('신주쿠'), findsOneWidget);
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty, reason: '모두 보이는데 검색어가 남아 있으면 안 된다');
    });

    testWidgets('정렬 팝업: 거리 오름차순은 거리 없는 기록을 맨 아래에 두고, 초기화는 탑승일자 내림차순이다', (tester) async {
      await _pump(tester, _listHome(), overrides: _rides(const [_a, _b, _c]));
      final accent = Theme.of(tester.element(find.byType(RecordListScreen))).colorScheme.primary;
      // 기본: 탑승일자 내림차순, 날짜 모름은 맨 아래
      expect(_top(_row('신주쿠')) < _top(_row('시부야')) && _top(_row('시부야')) < _top(_row('도쿄')), isTrue);
      expect(tester.widget<Icon>(find.byIcon(Icons.swap_vert)).color, isNot(accent));

      await tester.tap(find.byTooltip('정렬'));
      await tester.pumpAndSettle();
      for (final label in ['내림차순', '오름차순', '탑승일자', '거리(km)', '추가일자', '수정일자']) {
        expect(find.text(label), findsOneWidget);
      }
      await tester.tap(find.text('거리(km)'));
      await tester.tap(find.text('오름차순'));
      await tester.tap(find.text('확인'));
      await tester.pumpAndSettle();
      expect(_top(_row('시부야')) < _top(_row('신주쿠')) && _top(_row('신주쿠')) < _top(_row('도쿄')), isTrue);
      expect(tester.widget<Icon>(find.byIcon(Icons.swap_vert)).color, accent);

      // 취소는 그대로 둔다
      await tester.tap(find.byTooltip('정렬 변경됨'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('추가일자'));
      await tester.tap(find.text('취소'));
      await tester.pumpAndSettle();
      expect(_top(_row('시부야')) < _top(_row('신주쿠')), isTrue);

      await tester.tap(find.byTooltip('정렬 변경됨'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('초기화'));
      await tester.tap(find.text('확인'));
      await tester.pumpAndSettle();
      expect(_top(_row('신주쿠')) < _top(_row('시부야')) && _top(_row('시부야')) < _top(_row('도쿄')), isTrue);
      expect(tester.widget<Icon>(find.byIcon(Icons.swap_vert)).color, isNot(accent));
    });

    testWidgets('검색: 돋보기로 열어 칠 때마다 거르고, 구간 안의 역 이름(다른 언어)으로도 찾고, X로 닫으면 지운다', (tester) async {
      await _pump(tester, _listHome(), overrides: [
        ..._rides(const [_a, _b, _c]),
        rideSearchIndexProvider.overrideWith(
          (ref) async => const RideSearchIndex(
            nodes: {
              RideId('a'): RideNodeIndex(fromNode: 'n_shinjuku', toNode: 'n_harajuku', passed: {'n_yoyogi'}),
            },
            nodeNames: {
              'n_yoyogi': ['代々木', '요요기'],
            },
          ),
        ),
      ]);
      expect(find.byType(TextField), findsNothing);
      await tester.tap(find.byTooltip('탑승 기록 검색'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      await tester.enterText(find.byType(TextField), '요코');
      await tester.pumpAndSettle();
      expect(_row('시부야'), findsOneWidget);
      expect(_row('신주쿠'), findsNothing);
      await tester.enterText(find.byType(TextField), '代々木');
      await tester.pumpAndSettle();
      expect(_row('신주쿠'), findsOneWidget);
      expect(_row('시부야'), findsNothing);
      await tester.enterText(find.byType(TextField), '주오');
      await tester.pumpAndSettle();
      expect(_row('도쿄'), findsOneWidget, reason: '노선 이름');
      // 맞는 기록이 없으면 조건에 맞는 기록 없음
      await tester.enterText(find.byType(TextField), '없는 역');
      await tester.pumpAndSettle();
      expect(find.text('조건에 맞는 기록 없음'), findsOneWidget);
      // X로 닫으면 검색어를 지우고 접는다
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(_row('신주쿠'), findsOneWidget);
      expect(_row('시부야'), findsOneWidget);
      await tester.tap(find.byTooltip('탑승 기록 검색'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    });
  });

  group('좁은 폭·큰 글자', () {
    for (final locale in AppLocale.values) {
      testWidgets('세 단추 줄, 필터·정렬 팝업, 검색 줄이 넘치지 않는다 (${locale.languageCode})', (tester) async {
        final t = locale.buildSync().record;
        await _pump(
          tester,
          Scaffold(
            body: Column(
              children: [
                TabTitle(locale.buildSync().record.title, trailing: const RideQueryActions(scope: RideScope.home), trailingIsIcon: true),
                const Expanded(child: RecordListScreen()),
              ],
            ),
          ),
          overrides: _rides(const [_a, _b, _c]),
          locale: locale,
          width: 320,
          scale: maxTextScale,
        );
        expect(tester.takeException(), isNull);
        await tester.tap(find.byTooltip(t.filterButton));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        for (final label in [t.reset, t.cancel, t.apply, t.matchScope, t.matchVia]) {
          expect(find.text(label), findsOneWidget, reason: label);
        }
        await tester.tap(find.text(t.cancel));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip(t.sortButton));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text(t.byUpdated), findsOneWidget);
        await tester.tap(find.text(t.cancel));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip(t.search));
        await tester.pumpAndSettle();
        expect(find.byType(TextField), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('이어 탄 기록 묶음 줄 (v1.1.0-journey-list-design §2·§3)', () {
    RideSummary part(String id, int seq, String line, String from, String to, {String date = '2024-05-01', int created = 40}) =>
        RideSummary(
          rideId: RideId(id),
          status: ResolveStatus.ok,
          lineLabel: line,
          fromLabel: from,
          toLabel: to,
          fromNode: 'n_$from',
          toNode: 'n_$to',
          lineId: 'l_jr',
          date: date,
          dateInput: date,
          km10: 1234,
          createdAtMs: created,
          updatedAtMs: created,
          fromAlighted: true,
          toAlighted: true,
          lineIds: const {'l_jr'},
          journeyId: const RideId('j1'),
          journeySeq: seq,
        );
    // 목록 차례와 묶음 차례가 다르게 넣는다. 노선 넷(가운데 둘은 「2개 노선 경유」)
    final bundle = [
      part('j4', 3, 'Fourth Line With A Long Name', '라', '마'),
      part('j1', 0, 'First Line With A Long Name', '가', '나'),
      part('j3', 2, 'Third Line', '다', '라'),
      part('j2', 1, 'Second Line', '나', '다'),
    ];
    Finder head() => find.byType(JourneyHead);
    Finder child(String from) => find.descendant(of: find.byType(JourneyChildRow), matching: _row(from));

    for (final locale in AppLocale.values) {
      for (final (width, scale) in [(320.0, maxTextScale), (360.0, 1.0)]) {
        testWidgets('접힌 묶음 줄 하나, 둘째 줄의 km·날짜는 늘 보이고 누르면 펼침·접힘 (${locale.languageCode} $width×$scale)', (tester) async {
          final handle = tester.ensureSemantics();
          final t = locale.buildSync();
          await _pump(tester, _listHome(), overrides: _rides([...bundle, _b]), locale: locale, width: width, scale: scale);
          expect(tester.takeException(), isNull);
          expect(head(), findsOneWidget);
          expect(find.byType(JourneyChildRow), findsNothing, reason: '기본 접힘');
          expect(_row('가'), findsOneWidget, reason: '묶음 줄 첫 줄은 출발 → 도착');
          expect(find.textContaining('마'), findsWidgets);
          // 노선 열: 「A · 2개 노선 경유 · Z」, 고정부: km·날짜
          expect(find.textContaining(t.record.journeyVia(n: 2)), findsOneWidget);
          final fixed = find.descendant(of: head(), matching: find.textContaining(t.record.km(km: kmLabel(493600))));
          expect(fixed, findsOneWidget);
          final rect = tester.getRect(fixed);
          expect(rect.right, lessThanOrEqualTo(width - journeyCardInset), reason: 'km·날짜가 잘리지 않는다');
          final fixedText = tester.widget<Text>(fixed).data!;
          expect(fixedText, contains(dateText(t, '2024-05-01')));
          expect(tester.getSize(fixed).width, greaterThan(0));
          // 화면 읽기: 건수 먼저, 펼치기 힌트
          expect(find.bySemanticsLabel(RegExp('^${RegExp.escape(t.record.connectedRides(n: 4))}')), findsOneWidget);
          // 펼치면 하위 넷이 묶음 차례로, 끝에 발
          await tester.tap(head());
          await tester.pumpAndSettle();
          expect(find.byType(JourneyChildRow), findsNWidgets(4));
          expect(find.byType(JourneyFoot), findsOneWidget);
          expect(tester.getSize(find.byType(JourneyFoot)).height, greaterThan(12), reason: '모서리 12dp가 발 안에 다 들어간다');
          expect(_top(child('가')), lessThan(_top(child('나'))));
          expect(_top(child('나')), lessThan(_top(child('다'))));
          expect(_top(child('다')), lessThan(_top(child('라'))));
          expect(_top(find.byType(JourneyFoot)), lessThan(_top(_row('시부야'))), reason: '덩어리 끝 다음이 일반 줄');
          expect(find.byIcon(Icons.chevron_right), findsNWidgets(4), reason: '하위 줄은 휴지통 대신 ›');
          expect(find.bySemanticsLabel(RegExp(RegExp.escape(t.record.journeyPart(n: 4, i: 2)))), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.tap(find.descendant(of: head(), matching: find.byIcon(Icons.expand_more)));
          await tester.pumpAndSettle();
          expect(find.byType(JourneyChildRow), findsNothing);
          handle.dispose();
        });
      }
    }

    final cases = <(String, List<RideSummary>, List<String>)>[
      ('하나', [part('j1', 0, '같은선', '가', '나'), part('j2', 1, '같은선', '나', '다')], ['같은선']),
      ('둘', [part('j1', 0, '앞선', '가', '나'), part('j2', 1, '뒷선', '나', '다')], ['앞선', ' · ', '뒷선']),
      (
        '셋',
        [part('j1', 0, '앞선', '가', '나'), part('j2', 1, '가운데선', '나', '다'), part('j3', 2, '뒷선', '다', '라')],
        ['앞선', ' · 1개 노선 경유 · ', '뒷선'],
      ),
      (
        '떨어진 같은 노선은 둘로 셈(山手→中央→山手)',
        [part('j1', 0, '야마노테', '가', '나'), part('j2', 1, '주오', '나', '다'), part('j3', 2, '야마노테', '다', '라')],
        ['야마노테', ' · 1개 노선 경유 · '],
      ),
    ];
    for (final (name, rides, words) in cases) {
      testWidgets('노선 열 문구: $name (W4)', (tester) async {
        await _pump(tester, _listHome(), overrides: _rides(rides));
        for (final word in words) {
          expect(find.descendant(of: head(), matching: find.text(word)), findsWidgets, reason: word);
        }
        if (rides.length == 2 && words.length == 1) expect(find.text(' · '), findsNothing);
      });
    }

    testWidgets('둘째 줄: 다 들어갈 때만 한 줄, 아니면 이름 줄과 km·날짜 줄, 그래도 넘칠 때만 이름을 줄인다', (tester) async {
      Future<({Rect a, Rect mid, Rect z, Rect fixed, bool cutA, bool cutZ})> look(double width) async {
        await tester.pumpWidget(MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: const JourneyLinesLine(
                lines: ['Alpha Main Line', 'x', 'Zulu Branch Line'],
                middle: 'via 1',
                fixed: '12.3 km · May 1',
                style: TextStyle(fontSize: 12),
              ),
            ),
          ),
        ));
        expect(tester.takeException(), isNull);
        bool cut(String text) => tester.renderObject<RenderParagraph>(find.descendant(of: find.text(text), matching: find.byType(RichText))).didExceedMaxLines;
        final fixed = find.textContaining('12.3 km');
        return (
          a: tester.getRect(find.text('Alpha Main Line')),
          mid: tester.getRect(find.textContaining('via 1')),
          z: tester.getRect(find.text('Zulu Branch Line')),
          fixed: tester.getRect(fixed),
          cutA: cut('Alpha Main Line'),
          cutZ: cut('Zulu Branch Line'),
        );
      }

      final wide = await look(1200);
      expect([wide.cutA, wide.cutZ], [false, false]);
      expect(wide.fixed.top, wide.a.top);
      final all = wide.fixed.right;
      // 한 줄 폭에 조금 모자라면 이름을 줄이지 않고 두 줄로
      final split = await look(all - 8);
      expect([split.cutA, split.cutZ], [false, false]);
      expect(split.fixed.top, greaterThanOrEqualTo(split.a.bottom));
      expect(split.fixed.left, split.a.left);
      // 두 줄로도 모자라면 이름만 줄이고, 줄임표 뒤에 빈틈이 없다
      final tight = await look(split.z.right - 60);
      expect(tight.cutA || tight.cutZ, isTrue);
      expect(tight.z.right, lessThanOrEqualTo(split.z.right - 60));
      expect(tight.mid.left - tight.a.right, lessThan(1));
      expect(tight.z.left - tight.mid.right, lessThan(1));
    });

    testWidgets('검색이 일부 하위에만 맞으면 저절로 펼치고 맞은 하위를 강조, 접으면 이 검색 동안 접힌 채', (tester) async {
      final handle = tester.ensureSemantics();
      final t = AppLocale.ko.buildSync().record;
      await _pump(tester, _listHome(), overrides: _rides([...bundle, _b]));
      final container = ProviderScope.containerOf(tester.element(find.byType(RecordListScreen)));
      container.read(rideQueryProvider(RideScope.home).notifier).setText('Third');
      await tester.pumpAndSettle();
      expect(find.byType(JourneyChildRow), findsNWidgets(4), reason: '맥락을 위해 하위 모두');
      expect(find.bySemanticsLabel(RegExp('^${RegExp.escape(t.searchHit)}')), findsOneWidget);
      final hit = tester.widget<JourneyChildRow>(find.ancestor(of: child('다'), matching: find.byType(JourneyChildRow)));
      expect(hit.highlight, isTrue);
      expect(_row('시부야'), findsNothing, reason: '맞지 않은 일반 줄은 숨김');
      // 접으면 같은 검색 동안 접힌 채, 검색어를 바꾸면 다시 저절로
      await tester.tap(head());
      await tester.pumpAndSettle();
      expect(find.byType(JourneyChildRow), findsNothing);
      container.read(rideQueryProvider(RideScope.home).notifier).setText('Thir');
      await tester.pumpAndSettle();
      expect(find.byType(JourneyChildRow), findsNWidgets(4));
      // 모두 맞으면 접힌 채
      container.read(rideQueryProvider(RideScope.home).notifier).setText('Line');
      await tester.pumpAndSettle();
      expect(find.byType(JourneyChildRow), findsNothing);
      handle.dispose();
    });

    testWidgets('F13: 긴 묶음은 보이는 줄만 만들고, 강조 하위가 화면 밖이면 그 줄로 옮긴다', (tester) async {
      final names = [for (var i = 0; i <= 20; i++) '역$i'];
      final long = [for (var i = 0; i < 20; i++) part('p$i', i, i == 18 ? 'Target Line' : '노선$i', names[i], names[i + 1])];
      await _pump(tester, _listHome(), overrides: _rides([...long, _b]));
      final container = ProviderScope.containerOf(tester.element(find.byType(RecordListScreen)));
      final query = container.read(rideQueryProvider(RideScope.home).notifier);
      await tester.tap(head());
      await tester.pumpAndSettle();
      expect(find.byType(JourneyChildRow).evaluate().length, lessThan(20), reason: '보이는 줄만');
      await tester.tap(head());
      await tester.pumpAndSettle();
      query.setText('Target');
      await tester.pumpAndSettle();
      final hit = find.byWidgetPredicate((w) => w is JourneyChildRow && w.highlight);
      expect(hit, findsOneWidget);
      final view = tester.getRect(find.byType(ListView).first);
      expect(tester.getRect(hit).top, greaterThanOrEqualTo(view.top));
      expect(tester.getRect(hit).bottom, lessThanOrEqualTo(view.bottom));
      expect(tester.takeException(), isNull);
    });

    testWidgets('연결 역에 맞으면 경계 양쪽 하위를 강조한다', (tester) async {
      await _pump(tester, _listHome(), overrides: _rides([...bundle, _b]));
      final container = ProviderScope.containerOf(tester.element(find.byType(RecordListScreen)));
      container.read(rideQueryProvider(RideScope.home).notifier).setText('다');
      await tester.pumpAndSettle();
      final lit = [
        for (final e in find.byType(JourneyChildRow).evaluate())
          if ((e.widget as JourneyChildRow).highlight) (e.widget as JourneyChildRow).index,
      ];
      expect(lit, [1, 2], reason: '나→다, 다→라');
    });

    testWidgets('거르기만이면 접힌 채 「k/n 구간」', (tester) async {
      final t = AppLocale.ko.buildSync().record;
      final mixed = [part('j1', 0, 'A', '가', '나'), part('j2', 1, 'B', '나', '다'), part('j3', 2, 'C', '다', '라')];
      final privateLeg = RideSummary(
        rideId: mixed[1].rideId,
        status: ResolveStatus.ok,
        lineLabel: 'B',
        fromLabel: '나',
        toLabel: '다',
        fromNode: 'n_나',
        toNode: 'n_다',
        lineId: 'l_pv',
        date: '2024-05-01',
        dateInput: '2024-05-01',
        km10: 1234,
        createdAtMs: 40,
        updatedAtMs: 40,
        fromAlighted: true,
        toAlighted: true,
        lineIds: const {'l_pv'},
        journeyId: const RideId('j1'),
        journeySeq: 1,
      );
      await _pump(tester, _listHome(), overrides: _rides([mixed[0], privateLeg, mixed[2]]));
      final container = ProviderScope.containerOf(tester.element(find.byType(RecordListScreen)));
      container.read(rideQueryProvider(RideScope.home).notifier).setFilter(const RideFilter(nonJr: false));
      await tester.pumpAndSettle();
      expect(find.byType(JourneyChildRow), findsNothing);
      expect(find.textContaining(t.journeyMatched(k: 2, n: 3)), findsOneWidget);
    });

    testWidgets('연필은 전체 수정 주소로, 휴지통은 한 번 묻고 묶음째 지운 뒤 되돌리기 알림', (tester) async {
      LocaleSettings.setLocaleSync(AppLocale.ko);
      final t = AppLocale.ko.buildSync().record;
      final dir = Directory.systemTemp.createTempSync('journey-trash');
      final db = UserDb(openDirect(File('${dir.path}/user.sqlite')));
      final store = RecordStore(db, interpreter: RideInterpreter(_network), now: () => 5000);
      Ride ride(String id, int seq, String from, String to) => Ride(
            rideId: RideId(id),
            legs: [
              RideLeg(
                seq: 0,
                lineId: const LineId('l_jr'),
                routeId: const RouteId('r'),
                fromNode: NodeId('n_$from'),
                toNode: NodeId('n_$to'),
                lineLabel: 'L',
                fromLabel: from,
                toLabel: to,
              ),
            ],
            datasetVersion: 'e',
            createdAt: 1,
            updatedAt: 1,
            deviceId: 'd',
            journeyId: const RideId('j1'),
            journeySeq: seq,
          );
      await tester.runAsync(() => store.apply(Change(before: const [], after: [ride('j1', 0, '가', '나'), ride('j2', 1, '나', '다')])));
      final router = GoRouter(routes: [
        GoRoute(path: '/', builder: (context, state) => _listHome()),
        GoRoute(path: '/record/journey/:key', builder: (context, state) => Text('edit ${state.pathParameters['key']}')),
      ]);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          networkProvider.overrideWithValue(_network),
          ..._rides([part('j1', 0, 'A', '가', '나'), part('j2', 1, 'B', '나', '다')]),
          recordCommandsProvider.overrideWithValue(RecordCommands(store, () => 6000)),
        ],
        child: TranslationProvider(
          child: MaterialApp.router(
            theme: appTheme(Brightness.light),
            locale: AppLocale.ko.flutterLocale,
            supportedLocales: AppLocaleUtils.supportedLocales,
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            routerConfig: router,
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(t.journeyEdit(from: '가', to: '다')));
      await tester.pumpAndSettle();
      expect(find.text('edit j1'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(t.journeyDelete(from: '가', to: '다')));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('confirm-delete')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
      final all = (await tester.runAsync(store.allRides))!;
      expect(all.every((r) => r.isDeleted), isTrue);
      await tester.pump(const Duration(milliseconds: 750));
      expect(findShown(t.journeyDeleted(n: 2)), findsOneWidget);
      await tester.tap(find.text(t.undo));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      expect((await tester.runAsync(store.allRides))!.every((r) => !r.isDeleted), isTrue);
      await tester.runAsync(db.close);
      await tester.pumpWidget(const SizedBox());
    });

    /// 하위 줄마다 안내선 조각(위 끝, 아래 끝)과 점의 반지름. 높이는 줄 가운데가 0이다.
    List<({List<(double, double)> lines, double? dot, double half})> guides(WidgetTester tester) => [
          for (final row in find.byType(JourneyChildRow).evaluate())
            () {
              final at = find.descendant(
                of: find.byElementPredicate((e) => e == row),
                matching: find.byWidgetPredicate((w) => w is CustomPaint && '${w.painter.runtimeType}' == '_GuidePainter'),
              );
              final size = tester.getSize(at);
              final canvas = TestRecordingCanvas();
              tester.widget<CustomPaint>(at).painter!.paint(canvas, size);
              final half = size.height / 2;
              final lines = <(double, double)>[];
              double? dot;
              for (final call in canvas.invocations) {
                final args = call.invocation.positionalArguments;
                if (call.invocation.memberName == #drawLine && (args[0] as Offset).dx == (args[1] as Offset).dx) {
                  lines.add(((args[0] as Offset).dy - half, (args[1] as Offset).dy - half));
                }
                if (call.invocation.memberName == #drawCircle) dot = args[1] as double;
              }
              return (lines: lines, dot: dot, half: half);
            }(),
        ];

    testWidgets('안내선은 첫 하위의 점에서 마지막 하위의 점까지만 있고, 줄 사이에 틈이 없다. 강조한 줄도 같다', (tester) async {
      await _pump(tester, _listHome(), overrides: _rides([...bundle, _b]));
      void expectRun() {
        final rows = guides(tester);
        expect(rows, hasLength(4));
        // 첫 하위: 점 위에는 아무것도 없다
        expect(rows.first.lines, [(0, rows.first.half + 1)]);
        for (final row in rows.sublist(1, 3)) {
          expect(row.lines, [(-row.half - 1, 0), (0, row.half + 1)]);
        }
        expect(rows.last.lines, [(-rows.last.half - 1, 0)]);
      }

      await tester.tap(head());
      await tester.pumpAndSettle();
      expectRun();
      expect(guides(tester).map((row) => row.dot), everyElement(2.5));
      // 첫 하위만 맞는 검색: 강조해도 점 위에는 선이 없다
      final container = ProviderScope.containerOf(tester.element(find.byType(RecordListScreen)));
      container.read(rideQueryProvider(RideScope.home).notifier).setText('First Line');
      await tester.pumpAndSettle();
      expectRun();
      expect(guides(tester).map((row) => row.dot), [3.5, 2.5, 2.5, 2.5]);
    });

    testWidgets('끊긴 자리는 그 사이만 점선이고, 첫 점 위는 그대로 비운다', (tester) async {
      // 「나」까지 타고 「다」에서 이어진다(가운데 기록이 지워짐)
      final gap = [bundle[1], bundle[2], bundle[0]];
      await _pump(tester, _listHome(), overrides: _rides([...gap, _b]));
      await tester.tap(head());
      await tester.pumpAndSettle();
      final rows = guides(tester);
      expect(rows, hasLength(3));
      expect(rows[0].lines, [(0, rows[0].half)]);
      final dashes = rows[1].lines.where((line) => line.$2 <= 0).toList();
      expect(dashes.length, greaterThan(2));
      expect(dashes.first.$1, -rows[1].half);
      expect(rows[1].lines.last, (0, rows[1].half + 1));
      expect(rows[2].lines, [(-rows[2].half - 1, 0)]);
    });

    /// 카드 조각의 칠: 채운 색들, 테두리(모양·색·굵기)들.
    ({List<Color> fills, List<(Rect, Color, double)> edges}) paintOf(WidgetTester tester, Finder unit) {
      final at = find.descendant(
        of: unit,
        matching: find.byWidgetPredicate((w) => w is CustomPaint && '${w.painter.runtimeType}' == '_PiecePainter'),
      );
      final canvas = TestRecordingCanvas();
      tester.widget<CustomPaint>(at).painter!.paint(canvas, tester.getSize(at));
      final fills = <Color>[];
      final edges = <(Rect, Color, double)>[];
      for (final call in canvas.invocations.where((call) => call.invocation.memberName == #drawRRect)) {
        final args = call.invocation.positionalArguments;
        final paint = args[1] as Paint;
        paint.style == PaintingStyle.fill ? fills.add(paint.color) : edges.add(((args[0] as RRect).outerRect, paint.color, paint.strokeWidth));
      }
      return (fills: fills, edges: edges);
    }

    for (final brightness in Brightness.values) {
      testWidgets('일반 줄은 채우지 않은 상자다: 화면 바탕 그대로, 겹친 끝·화살표·연필 없음, 폭·여백·테두리·글 열은 묶음과 같다 (${brightness.name})', (tester) async {
        tester.platformDispatcher.platformBrightnessTestValue = brightness;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        await _pump(tester, _listHome(), overrides: _rides([...bundle, _b, _c]));
        final single = find.byType(RideCard);
        expect(single, findsNWidgets(2));
        final tokens = tester.element(single.first).tokens;
        final flat = paintOf(tester, single.first);
        final raised = paintOf(tester, head());
        expect(flat.fills, isEmpty, reason: '바탕을 칠하지 않는다');
        expect(raised.fills, everyElement(isSameColorAs(tokens.paper)));
        expect(flat.edges, hasLength(1), reason: '겹친 카드 끝이 없다');
        expect(raised.edges, hasLength(2), reason: '묶음만 겹친 끝이 있다');
        final (flatRect, flatColor, flatWidth) = flat.edges.single;
        final (raisedRect, raisedColor, raisedWidth) = raised.edges.last;
        expect((flatRect.left, flatRect.right, flatRect.top), (raisedRect.left, raisedRect.right, raisedRect.top));
        expect(flatColor, isSameColorAs(raisedColor));
        expect(flatWidth, raisedWidth);
        // 줄 안의 물감 층도 투명하다
        for (final material in tester.widgetList<Material>(find.descendant(of: single.first, matching: find.byType(Material)))) {
          expect(material.type == MaterialType.transparency || (material.color?.a ?? 0) == 0, isTrue);
        }
        expect(find.descendant(of: single, matching: find.byIcon(Icons.expand_more)), findsNothing);
        expect(find.descendant(of: single, matching: find.byIcon(Icons.edit_outlined)), findsNothing);
        // 물결이 둥근 상자를 따른다
        final ink = tester.widget<InkWell>(find.descendant(of: single.first, matching: find.byType(InkWell)).first);
        expect(ink.borderRadius, BorderRadius.circular(12));
        // 폭과 글 열, 상자 사이 간격(선 없음)
        expect(tester.getRect(single.first).width, tester.getRect(head()).width);
        expect(tester.getTopLeft(_row('시부야')).dx, tester.getTopLeft(_row('가')).dx);
        expect(find.byType(Divider), findsNothing);
        final tops = [tester.getRect(head()), tester.getRect(single.first), tester.getRect(single.last)]..sort((a, b) => a.top.compareTo(b.top));
        expect(tops[1].top - tops[0].bottom, journeyGap);
        expect(tops[2].top - tops[1].bottom, journeyGap);
        // 펼친 뒤에도 일반 줄은 그대로다
        await tester.tap(head());
        await tester.pumpAndSettle();
        expect(paintOf(tester, single.first).fills, isEmpty);
      });
    }

    for (final locale in AppLocale.values) {
      for (final scale in const [1.0, maxTextScale]) {
        testWidgets('일반 줄·하위 줄: 넘칠 때만 거리·날짜를 다음 줄로 내리고 줄이지 않는다 (${locale.languageCode} ×$scale)', (tester) async {
          const long = RideSummary(
            rideId: RideId('long'),
            status: ResolveStatus.ok,
            lineLabel: 'Tokyo Metro Marunouchi Line Branch',
            fromLabel: 'Nakano-shimbashi',
            toLabel: 'Shinjuku-sanchome',
            lineId: 'l_pv',
            date: '2024-12-15',
            dateInput: '2024-12-15',
            km10: 79,
            createdAtMs: 40,
            updatedAtMs: 40,
            fromAlighted: true,
            toAlighted: true,
            transferCount: 2,
            lineIds: {'l_pv'},
          );
          final t = locale.buildSync();
          final km = t.record.km(km: '7.9');
          List<RenderParagraph> texts() => [
                for (final e in find.descendant(of: find.byType(RideCard), matching: find.byType(RichText)).evaluate())
                  e.renderObject! as RenderParagraph,
              ];
          String shown(RenderParagraph p) => p.text.toPlainText().replaceAll('\u00A0', ' ');
          await _pump(tester, _listHome(), overrides: _rides([long]), locale: locale, width: 320, scale: scale);
          expect(tester.takeException(), isNull);
          final rest = texts().singleWhere((p) => shown(p).startsWith('$km · '));
          expect(rest.didExceedMaxLines, isFalse);
          expect(shown(rest), endsWith(t.record.transfers(n: 2)));
          // 도착역도 줄지 않고 다음 줄로 내려간다
          final ends = texts().singleWhere((p) => shown(p).contains('Shinjuku-sanchome'));
          expect(ends.didExceedMaxLines, isFalse);
          expect(shown(ends), contains(' → \n'));
          // 다 들어가는 폭에서는 전과 같은 한 줄씩이다
          await _pump(tester, _listHome(), overrides: _rides([long]), locale: locale, width: 1400, scale: scale);
          expect(texts().map(shown).where((s) => s.contains(km)).single, startsWith('Tokyo Metro Marunouchi Line Branch · $km · '));
          expect(texts().map(shown).where((s) => s.contains('\n')), isEmpty);
        });
      }
    }

    testWidgets('예정 묶음은 머리도 하위도 끝 점이 점선 색의 빈 점이다', (tester) async {
      final future = [part('j1', 0, 'A', '가', '나', date: '2024-06-01'), part('j2', 1, 'B', '나', '다', date: '2024-06-01')];
      for (final (today, planned) in [('2024-05-20', true), ('2024-06-02', false)]) {
        await tester.pumpWidget(const SizedBox());
        await _pump(tester, _listHome(), overrides: [..._rides(future), todayProvider.overrideWithValue(today)]);
        await tester.tap(head());
        await tester.pumpAndSettle();
        final tokens = tester.element(head()).tokens;
        final dots = tester.widgetList<EndDot>(find.byType(EndDot)).toList();
        expect(dots, hasLength(6));
        for (final dot in dots) {
          expect(dot.filled, !planned, reason: today);
          expect(dot.color, planned ? tokens.linePlannedJr : tokens.lineRiddenJr, reason: today);
        }
      }
    });

    for (final locale in AppLocale.values) {
      testWidgets('묶음 머리의 거리·날짜·상태는 두 줄을 넘어도 잘리지 않는다 (${locale.languageCode})', (tester) async {
        final t = locale.buildSync().record;
        // 날짜가 달라 범위로 적고, 「나」와 「다」가 이어지지 않아 확인이 필요하다
        await _pump(tester, _listHome(), overrides: _rides([
          part('j1', 0, 'First Line', '가', '나', date: '2024-05-31'),
          part('j2', 1, 'Third Line', '다', '라', date: '2025-06-01'),
        ]), locale: locale, width: 320, scale: maxTextScale);
        expect(tester.takeException(), isNull);
        final fixed = [
          for (final e in find.descendant(of: head(), matching: find.byType(RichText)).evaluate()) e.renderObject! as RenderParagraph,
        ].singleWhere((p) => p.text.toPlainText().contains('km'));
        expect(fixed.text.toPlainText(), endsWith(t.journeyCheck));
        expect(fixed.didExceedMaxLines, isFalse);
      });
    }

    testWidgets('하위 줄도 넘칠 때만 거리를 다음 줄로 내린다', (tester) async {
      await _pump(tester, _listHome(), overrides: _rides(bundle), width: 240, scale: maxTextScale);
      await tester.tap(head());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      for (final e in find.descendant(of: find.byType(JourneyChildRow), matching: find.byType(RichText)).evaluate()) {
        final p = e.renderObject! as RenderParagraph;
        if (p.text.toPlainText().contains('km')) expect(p.didExceedMaxLines, isFalse, reason: p.text.toPlainText());
      }
    });

    testWidgets('일반 줄은 두 줄 그대로다: 묶음이 세 줄이어도 높이를 맞추지 않는다', (tester) async {
      await _pump(tester, _listHome(), overrides: _rides([...bundle, _b]), width: 500);
      expect(find.descendant(of: find.byType(RideCard), matching: find.byType(RichText)).evaluate().where((e) => (e.widget as RichText).text.toPlainText().contains('도요코선')), hasLength(1));
      expect(tester.getSize(find.byType(RideCard)).height, lessThan(tester.getSize(head()).height));
      expect(tester.takeException(), isNull);
    });

    testWidgets('일반 줄과 묶음 줄: 휴지통이 한 열, 고르는 동안 체크 상자와 글이 한 열이다', (tester) async {
      final t = AppLocale.ko.buildSync().record;
      await _pump(tester, _listHome(), overrides: _rides([...bundle, _b]));
      double trash(String tip) => tester.getCenter(find.byTooltip(tip)).dx;
      expect(trash(t.deleteRide(from: '시부야', to: '요코하마')), trash(t.journeyDelete(from: '가', to: '마')));
      await tester.tap(head());
      await tester.pumpAndSettle();
      await tester.longPress(child('나'));
      await tester.pumpAndSettle();
      final boxes = {for (final box in find.byType(Checkbox).evaluate()) tester.getCenter(find.byElementPredicate((e) => e == box)).dx};
      expect(boxes, hasLength(1), reason: '머리·하위·일반 줄');
      final texts = {
        for (final row in [_row('시부야'), find.descendant(of: head(), matching: _row('가')), child('가'), child('나')]) tester.getTopLeft(row).dx,
      };
      expect(texts, hasLength(1));
      // 체크 상자가 점 자리에 서고 선은 상자 둘레를 비운다
      final rows = guides(tester);
      expect(rows.map((row) => row.dot), everyElement(isNull));
      for (final (a, b) in rows.expand((row) => row.lines)) {
        expect(a.abs() >= 12 && b.abs() >= 12 && a.sign == b.sign, isTrue, reason: '$a~$b');
      }
    });

    testWidgets('고르기: 머리를 길게 누르면 묶음째, 하위 하나만 고르면 머리는 「일부」, 거리 정렬에서도 묶음이 선다', (tester) async {
      final t = AppLocale.ko.buildSync().record;
      await _pump(tester, _listHome(), overrides: _rides([...bundle, _b]), width: 320, scale: maxTextScale);
      await tester.longPress(head());
      await tester.pumpAndSettle();
      expect(find.text(t.picked(count: 4)), findsOneWidget);
      expect(tester.widget<Checkbox>(find.descendant(of: head(), matching: find.byType(Checkbox))).value, isTrue);
      expect(find.byTooltip(t.journeyDelete(from: '가', to: '마')), findsNothing, reason: '고르는 동안 연필·휴지통 숨김');
      // 머리 누름 = 고르기(모두 풀기)
      await tester.tap(head());
      await tester.pumpAndSettle();
      expect(find.byType(Checkbox), findsNothing, reason: '다 풀리면 고르기 끝');
      // 펼친 뒤 하위 하나만
      await tester.tap(head());
      await tester.pumpAndSettle();
      await tester.longPress(child('나'));
      await tester.pumpAndSettle();
      expect(tester.widget<Checkbox>(find.descendant(of: head(), matching: find.byType(Checkbox))).value, isNull);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('취소'));
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(tester.element(find.byType(RecordListScreen)));
      container.read(rideQueryProvider(RideScope.home).notifier).setSort(const RideSort(key: RideSortKey.distance));
      await tester.pumpAndSettle();
      expect(head(), findsOneWidget, reason: '거리 정렬에서도 묶음');
    });
  });

  group('고르기 머리 줄', () {
    for (final locale in AppLocale.values) {
      testWidgets('320폭·가장 큰 글자에서도 취소·건수·모두·삭제가 넘치지 않고 단추가 화면 안에 있다 (${locale.languageCode})', (tester) async {
        await _pump(tester, _listHome(), overrides: _rides([_a, _b, _c]), width: 320, scale: maxTextScale, locale: locale);
        await tester.longPress(_row('신주쿠'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final t = locale.buildSync().record;
        for (final label in [t.pickAll, t.delete]) {
          final rect = tester.getRect(find.text(label));
          expect(rect.right, lessThanOrEqualTo(320), reason: label);
          expect(rect.left, greaterThanOrEqualTo(0), reason: label);
        }
        // 모두 고르기가 그대로 듣는다
        await tester.tap(find.text(t.pickAll));
        await tester.pumpAndSettle();
        expect(find.text(t.picked(count: 3)), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('넓은 폭·보통 글자에서는 한 줄이다', (tester) async {
      await _pump(tester, _listHome(), overrides: _rides([_a, _b]), width: 412);
      await tester.longPress(_row('신주쿠'));
      await tester.pumpAndSettle();
      final t = AppLocale.ko.buildSync().record;
      expect((tester.getCenter(find.text(t.pickAll)).dy - tester.getCenter(find.text(t.picked(count: 1))).dy).abs(), lessThan(2));
    });
  });

  group('끝 역할', () {
    testWidgets('해석이 통과로 읽은 끝(분기점)은 깃발이 켜져 있어도 빈 점·「통과」다. 역할을 모르면 깃발이다', (tester) async {
      const junction = RideSummary(
        rideId: RideId('j'),
        status: ResolveStatus.ok,
        lineLabel: '나고야 본선',
        fromLabel: '메이테쓰나고야',
        toLabel: '비와지마 분기점',
        lineId: 'l_pv',
        fromAlighted: true,
        toAlighted: true,
        fromRole: NodeRole.alighted,
        toRole: NodeRole.passed,
      );
      final handle = tester.ensureSemantics();
      await _pump(tester, const Scaffold(body: Column(children: [RideTile(ride: junction), RideTile(ride: _b)])));
      final t = AppLocale.ko.buildSync().record;
      expect([for (final dot in tester.widgetList<EndDot>(find.byType(EndDot))) dot.filled], [true, false, true, true]);
      expect(find.bySemanticsLabel('${t.boarded(name: '메이테쓰나고야')}, ${t.passedAt(name: '비와지마 분기점')}'), findsOneWidget);
      handle.dispose();
    });
  });

  group('노선·역 기준 목록', () {
    testWidgets('/rides?line=과 /rides?station=은 그 기록만 보이고, 역 기준은 역할(승하차·통과)을 적는다', (tester) async {
      LocaleSettings.setLocaleSync(AppLocale.ko);
      final router = buildRouter(map: const Text('지도 자리'));
      await tester.pumpWidget(
        TranslationProvider(
          child: ProviderScope(
            overrides: [
              editionProvider.overrideWithValue('2026-11-02'),
              packFactsProvider.overrideWith((ref) async => const PackFacts(stations: 1, lines: 1)),
              yearlyStatsProvider.overrideWithValue(const []),
              rideDaysProvider.overrideWithValue(const AsyncData(<RideDay>[])),
              networkProvider.overrideWithValue(_network),
              ..._rides(const [_a, _b, _c]),
              rideIdsForLineProvider('l_pv').overrideWith((ref) => Stream.value({const RideId('b')})),
              rideRolesAtStationProvider('n_shibuya').overrideWith(
                (ref) => Stream.value({const RideId('a'): NodeRole.passed, const RideId('b'): NodeRole.alighted}),
              ),
            ],
            child: MaterialApp.router(theme: appTheme(Brightness.light), routerConfig: router),
          ),
        ),
      );
      await tester.pumpAndSettle();

      unawaited(router.push(ridesLocation(lineId: 'l_pv', title: '도요코선')));
      await tester.pumpAndSettle();
      expect(findWithShown(AppBar, '도요코선'), findsOneWidget);
      expect(find.byType(RideQueryActions), findsOneWidget);
      expect(_row('시부야'), findsOneWidget);
      expect(_row('신주쿠'), findsNothing);
      expect(_row('도쿄'), findsNothing);
      router.pop();
      await tester.pumpAndSettle();

      unawaited(router.push(ridesLocation(station: 'n_shibuya', title: '시부야')));
      await tester.pumpAndSettle();
      expect(findWithShown(AppBar, '시부야'), findsOneWidget);
      expect(_row('신주쿠'), findsOneWidget);
      expect(_row('시부야'), findsOneWidget);
      expect(_row('도쿄'), findsNothing);
      expect(find.textContaining(' · 통과'), findsOneWidget);
      expect(find.textContaining(' · 승하차'), findsOneWidget);
      // 노선·역 기준 목록의 찾기 상태는 기록 탭의 것과 따로다
      await tester.tap(find.byTooltip('필터'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('JR'));
      await tester.tap(find.text('확인'));
      await tester.pumpAndSettle();
      expect(_row('신주쿠'), findsNothing);
      expect(_row('시부야'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('역 시트: 「이 역에 가 봤음」은 시트를 연 채 곧 바뀌고 끌 때만 되돌리기를 띄운다', (tester) async {
      LocaleSettings.setLocaleSync(AppLocale.ko);
      final dir = Directory.systemTemp.createTempSync('station-toggle');
      final db = UserDb(openDirect(File('${dir.path}/user.sqlite')));
      final store = RecordStore(db, interpreter: RideInterpreter(_network), now: () => 5000);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            networkProvider.overrideWithValue(_network),
            nameBookProvider.overrideWithValue(const NameBook(lines: {}, routes: {}, operators: {})),
            recordQueriesProvider.overrideWithValue(RecordQueries(db)),
            visitNamesProvider.overrideWithValue((visits) async => [for (final visit in visits) visit.label]),
            recordCommandsProvider.overrideWithValue(RecordCommands(store, () => 6000)),
            deviceIdProvider.overrideWith((ref) async => 'd'),
            rideRolesAtStationProvider('n_shibuya').overrideWith((ref) => Stream.value(const {})),
          ],
          child: TranslationProvider(
            child: MaterialApp(
              theme: appTheme(Brightness.light),
              home: Scaffold(
                body: Builder(
                  builder: (context) => TextButton(
                    onPressed: () => showModalBottomSheet<void>(
                      context: context,
                      builder: (context) => const StationSheet(node: 'n_shibuya', name: '시부야'),
                    ),
                    child: const Text('열기'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> settle() async {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 750));
      }

      bool on() => tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value;
      Future<int> saved() async => (await tester.runAsync(() => RecordQueries(db).watchVisits(today: '2100-01-01').first))!.length;

      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
      expect(on(), isFalse);
      await tester.tap(find.byType(Switch));
      await settle();
      expect(find.byType(StationSheet), findsOneWidget, reason: '시트를 닫지 않는다');
      expect(on(), isTrue);
      expect(find.byType(SnackBar), findsNothing, reason: '켤 때는 되돌리기를 띄우지 않는다');
      expect(await saved(), 1);
      // 다시 누르면 그 자리에서 꺼진다
      await tester.tap(find.byType(Switch));
      await settle();
      expect(find.byType(StationSheet), findsOneWidget);
      expect(on(), isFalse);
      expect(findShown(AppLocale.ko.buildSync().lineDetail.visitRemoved), findsOneWidget);
      expect(await saved(), 0);
      await tester.pumpAndSettle(const Duration(seconds: 6));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      await tester.runAsync(db.close);
      dir.deleteSync(recursive: true);
    });

    testWidgets('역 시트: 「이 역을 지난 기록 · n건」과 승하차 안내의 「기록 보기」가 그 역의 기록으로 간다', (tester) async {
      LocaleSettings.setLocaleSync(AppLocale.ko);
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => Scaffold(
              body: Consumer(
                builder: (context, ref, _) => TextButton(
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    builder: (context) => const StationSheet(node: 'n_shibuya', name: '시부야'),
                  ),
                  child: const Text('열기'),
                ),
              ),
            ),
          ),
          GoRoute(path: '/rides', builder: (context, state) => Scaffold(body: Text('목록 ${state.uri}'))),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            networkProvider.overrideWithValue(_network),
            nameBookProvider.overrideWithValue(const NameBook(lines: {}, routes: {}, operators: {})),
            visitsProvider.overrideWith((ref) => Stream.value(const <VisitSummary>[])),
            alightedNodesProvider.overrideWith((ref) => Stream.value({'n_shibuya'})),
            rideRolesAtStationProvider('n_shibuya').overrideWith(
              (ref) => Stream.value({const RideId('a'): NodeRole.passed, const RideId('b'): NodeRole.alighted}),
            ),
          ],
          child: TranslationProvider(child: MaterialApp.router(theme: appTheme(Brightness.light), routerConfig: router)),
        ),
      );
      await tester.pumpAndSettle();
      final location = ridesLocation(station: 'n_shibuya', title: '시부야');

      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
      expect(find.text('이 역을 지난 기록 · 2건'), findsOneWidget);
      await tester.tap(find.text('이 역을 지난 기록 · 2건'));
      await tester.pumpAndSettle();
      expect(find.byType(StationSheet), findsNothing, reason: '시트를 닫고 간다');
      expect(find.text('목록 $location'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();

      // 승하차로 켜진 「이 역에 가 봤음」: 시트를 닫고 안내와 「기록 보기」
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(find.byType(StationSheet), findsNothing);
      expect(findShown('승하차 기록으로 표시된 역 · 기록에서 직접 수정'), findsOneWidget);
      await tester.tap(find.text('기록 보기'));
      await tester.pumpAndSettle();
      expect(find.text('목록 $location'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('노선 시트·노선 고르기 카드: 역을 눌러 열면 「이 역을 지난 기록」을 달고 누르면 그 역의 기록으로 간다', (tester) async {
      LocaleSettings.setLocaleSync(AppLocale.ko);
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      // 승강장 노드는 이름을 들고 오지 않는다. 라우터와 같은 길로 제목을 채운다
      final rides = (await featureStation(const MapFeature.platform(['n_shibuya']), (node) async => '시부야'))!;
      const lines = [TappedLine(lineId: 'l_jr', kind: TappedLineKind.current), TappedLine(lineId: 'l_pv', kind: TappedLineKind.current)];
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => Scaffold(
              body: Consumer(
                builder: (context, ref, _) => Column(
                  children: [
                    TextButton(
                      onPressed: () => showModalBottomSheet<void>(
                        context: context,
                        builder: (context) => LineSheet(lineIds: const ['l_jr', 'l_pv'], station: rides.station, stationName: rides.title),
                      ),
                      child: const Text('시트'),
                    ),
                    TextButton(
                      onPressed: () => showLinePicker(context, ref, at: const Offset(180, 200), lines: lines, station: rides.station, stationName: rides.title),
                      child: const Text('카드'),
                    ),
                    TextButton(
                      onPressed: () => showLinePicker(context, ref, at: const Offset(180, 200), lines: lines),
                      child: const Text('선로 카드'),
                    ),
                    TextButton(
                      onPressed: () => showLinePicker(context, ref, at: const Offset(180, 200), lines: lines, station: 'n_none', stationName: '없음'),
                      child: const Text('빈 카드'),
                    ),
                  ],
                ),
              ),
            ),
          ),
          GoRoute(path: '/rides', builder: (context, state) => Scaffold(body: Text('목록 ${state.uri}'))),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            networkProvider.overrideWithValue(_network),
            nameBookProvider.overrideWithValue(const NameBook(lines: {'l_jr': '야마노테선', 'l_pv': '도요코선'}, routes: {}, operators: {})),
            scoreTableProvider(const BasisCurrent()).overrideWithValue(const AsyncValue.loading()),
            plannedRideIdsProvider.overrideWithValue({const RideId('c')}),
            rideRolesAtStationProvider('n_shibuya').overrideWith(
              (ref) => Stream.value({const RideId('a'): NodeRole.passed, const RideId('b'): NodeRole.alighted, const RideId('c'): NodeRole.alighted}),
            ),
            rideRolesAtStationProvider('n_none').overrideWith((ref) => Stream.value(const {})),
          ],
          child: TranslationProvider(child: MaterialApp.router(theme: appTheme(Brightness.light), routerConfig: router)),
        ),
      );
      await tester.pumpAndSettle();
      final location = ridesLocation(station: 'n_shibuya', title: '시부야');
      // 탄 기록과 예정 기록을 나눠 센다. 건수는 역 기준 목록과 같은 공급자에서 온다
      const label = '이 역을 지난 기록 · 2건 · +예정 1';

      // 노선 시트: 노선 줄 아래
      await tester.tap(find.text('시트'));
      await tester.pumpAndSettle();
      expect(find.text(label), findsOneWidget);
      expect(tester.getTopLeft(find.text(label)).dy, greaterThan(tester.getTopLeft(find.text('도요코선')).dy));
      // 글자 왼쪽 시작이 노선 줄과 같다 (앱 기본 24dp 여백으로 더 들여 쓰지 않는다)
      expect(tester.getTopLeft(find.text(label)).dx, tester.getTopLeft(find.text('도요코선')).dx);
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(find.byType(LineSheet), findsNothing, reason: '시트를 닫고 간다');
      expect(find.text('목록 $location'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();

      // 선로를 눌러 연 카드에는 없다. 카드 폭은 노선 목록이 정하고 타일이 넓히지 않는다
      await tester.tap(find.text('선로 카드'));
      await tester.pumpAndSettle();
      expect(findShownContaining('이 역을 지난 기록'), findsNothing);
      final plain = tester.getSize(find.byType(IntrinsicWidth)).width;
      Navigator.of(tester.element(find.byType(LinePicker))).pop();
      await tester.pumpAndSettle();

      // 0건이면 타일을 그리지 않는다
      await tester.tap(find.text('빈 카드'));
      await tester.pumpAndSettle();
      expect(find.byType(StationRidesTile), findsOneWidget);
      expect(findShownContaining('이 역을 지난 기록'), findsNothing);
      Navigator.of(tester.element(find.byType(LinePicker))).pop();
      await tester.pumpAndSettle();

      // 노선 고르기 카드: 노선 줄 아래, 조인 줄
      await tester.tap(find.text('카드'));
      await tester.pumpAndSettle();
      expect(find.text(label), findsOneWidget);
      expect(tester.getSize(find.byType(IntrinsicWidth)).width, plain);
      expect(tester.widget<ListTile>(find.ancestor(of: find.text(label), matching: find.byType(ListTile))).dense, isTrue);
      expect(tester.getTopLeft(find.text(label)).dy, greaterThan(tester.getTopLeft(find.text('도요코선')).dy));
      // 글자 왼쪽 시작이 노선 줄과 같다 (앱 기본 24dp 여백으로 더 들여 쓰지 않는다)
      expect(tester.getTopLeft(find.text(label)).dx, tester.getTopLeft(find.text('도요코선')).dx);
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(find.byType(LinePicker), findsNothing, reason: '카드를 닫고 간다');
      expect(find.text('목록 $location'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    test('지도에서 연 팝업의 역과 제목: 승강장 노드는 역 이름을 읽고, 통합 노드는 그 이름, 선로는 없다', () async {
      Future<String?> nameOf(String node) async => {'n_shibuya': '시부야'}[node];
      expect(await featureStation(const MapFeature.platform(['n_shibuya', 'n_other']), nameOf), (station: 'n_shibuya', title: '시부야'));
      expect(await featureStation(const MapFeature.platform(['n_shibuya'], hub: true, name: '시부야역'), nameOf), (station: 'n_shibuya', title: '시부야역'));
      expect(await featureStation(const MapFeature.platform(['n_x']), nameOf), (station: 'n_x', title: '이름 없음'));
      expect(await featureStation(const MapFeature.edges([1, 2]), nameOf), isNull);
    });
  });
}
