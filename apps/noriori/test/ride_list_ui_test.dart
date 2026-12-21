import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori/app/router.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/widgets/tab_title.dart';
import 'package:noriori/features/map/ui/map_home_screen.dart' show MapFeature;
import 'package:noriori/features/record/controller/record_list_controller.dart';
import 'package:noriori/features/record/controller/ride_query_controller.dart';
import 'package:noriori/features/record/ui/journey_bracket.dart';
import 'package:noriori/features/record/ui/map_sheets.dart';
import 'package:noriori/features/record/ui/record_list_screen.dart';
import 'package:noriori/features/record/ui/ride_query_bar.dart';
import 'package:noriori/features/record/ui/ride_tile.dart';
import 'package:noriori/features/stats/controller/stats_controller.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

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
      testWidgets('●/○ 점, 둘째 줄의 거리·날짜·출처·갈아탐·역할, 휴지통 (${locale.languageCode})', (tester) async {
        final handle = tester.ensureSemantics();
        final t = locale.buildSync().record;
        var deleted = 0;
        await _pump(
          tester,
          Scaffold(body: RideTile(ride: _a, stationRole: NodeRole.passed, onDelete: () => deleted++)),
          locale: locale,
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
        expect(find.bySemanticsLabel('${t.boarded(name: '신주쿠')}, ${t.passedAt(name: '하라주쿠')}'), findsOneWidget);
        // 둘째 줄: 노선 · 거리 · 날짜 · 출처 · 갈아탐 · 역할. 거리는 오른쪽 끝이 아니라 노선 바로 뒤다
        final meta = find.textContaining('야마노테선 · ${t.km(km: '366.0')} · ');
        expect(meta, findsOneWidget);
        final metaText = tester.widget<Text>(meta).data!;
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
      expect(find.textContaining('노리츠부시'), findsNothing);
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
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
      expect(await deleted(), isTrue);
      await tester.pump(const Duration(milliseconds: 750));
      expect(find.text('기록 삭제됨'), findsOneWidget);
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
    });

    testWidgets('역 방문 목록의 휴지통 삭제는 5초 되돌리기를 띄운다', (tester) async {
      final dir = Directory.systemTemp.createTempSync('visit-trash');
      final db = UserDb(openDirect(File('${dir.path}/user.sqlite')));
      final store = RecordStore(db, interpreter: RideInterpreter(_network), now: () => 5000);
      final commands = RecordCommands(store, () => 6000);
      await tester.runAsync(() => commands.addVisit(node: 'n', label: '신주쿠', deviceId: 'd', id: 'v1'));
      await _pump(tester, const Scaffold(body: VisitListView()), overrides: [
        recordQueriesProvider.overrideWithValue(RecordQueries(db)),
        recordCommandsProvider.overrideWithValue(commands),
      ]);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
      await tester.tap(find.byTooltip('삭제: 신주쿠'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 750));
      expect(find.text('방문 삭제됨'), findsOneWidget);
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
      expect(find.text('조건에 맞는 기록 없음'), findsNothing);
      expect(find.byIcon(Icons.filter_alt_outlined), findsOneWidget);
      expect(tester.takeException(), isNull);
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
          scale: 1.3,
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

  group('한 번에 기록 괄호', () {
    RideSummary part(String id, int seq, String from, String to) => RideSummary(
          rideId: RideId(id),
          status: ResolveStatus.ok,
          lineLabel: 'Very long line name for the narrow layout check',
          fromLabel: from,
          toLabel: to,
          lineId: 'l_jr',
          date: '2024-05-01',
          dateInput: '2024-05-01',
          km10: 1234,
          createdAtMs: 40,
          updatedAtMs: 40,
          fromAlighted: seq == 0,
          toAlighted: seq == 2,
          lineIds: const {'l_jr'},
          journeyId: const RideId('j1'),
          journeySeq: seq,
        );
    // 목록 차례와 묶음 차례가 다르게 넣는다
    final bundle = [part('j3', 2, '다', '라'), part('j1', 0, '가', '나'), part('j2', 1, '나', '다')];

    for (final locale in AppLocale.values) {
      testWidgets('묶음은 출발 노선부터 괄호로 잇고 좁은 폭·큰 글자에서도 넘치지 않는다 (${locale.languageCode})', (tester) async {
        final handle = tester.ensureSemantics();
        final t = locale.buildSync().record;
        await _pump(tester, _listHome(), overrides: _rides([...bundle, _b]), locale: locale, width: 320, scale: 2.0);
        expect(tester.takeException(), isNull);
        final brackets = tester.widgetList<JourneyBracket>(find.byType(JourneyBracket)).toList();
        expect(brackets.map((b) => b.part), [BracketPart.first, BracketPart.middle, BracketPart.last]);
        expect(_top(_row('가')), lessThan(_top(_row('나'))));
        expect(_top(_row('나')), lessThan(_top(_row('다'))));
        // 괄호는 줄 왼쪽 여백(24dp) 안이고 줄의 폭을 바꾸지 않는다
        for (final rect in [for (final e in find.byType(JourneyBracket).evaluate()) tester.getRect(find.byWidget(e.widget))]) {
          expect(rect.left, JourneyBracket.left);
          expect(rect.right, lessThanOrEqualTo(24));
        }
        final tiles = [for (final e in find.byType(RideTile).evaluate()) tester.getRect(find.byWidget(e.widget))];
        expect(tiles.map((r) => r.width).toSet(), hasLength(1), reason: '묶인 줄과 혼자인 줄의 폭이 같다');
        // 묶음 안 구분선은 괄호 자리를 비운다
        final dividers = tester.widgetList<Divider>(find.byType(Divider)).toList();
        expect(dividers.where((d) => d.indent == 16), hasLength(2));
        // 화면 읽기는 묶음 첫 줄에서 건수를 먼저 읽는다
        expect(find.bySemanticsLabel(RegExp('^${RegExp.escape(t.connectedRides(n: 3))}')), findsOneWidget);
        handle.dispose();
      });
    }

    testWidgets('고르는 동안 괄호는 체크박스 왼쪽에 있고, 거리 정렬에서는 풀린다', (tester) async {
      // 고르기 머리 줄은 다른 좁은 폭 시험과 같은 1.3배로 본다
      await _pump(tester, _listHome(), overrides: _rides([...bundle, _b]), width: 320, scale: 1.3);
      await tester.longPress(_row('가'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final box = tester.getRect(find.byType(Checkbox).first);
      final bracket = tester.getRect(find.byType(JourneyBracket).first);
      expect(bracket.right, lessThanOrEqualTo(box.center.dx - 9), reason: '체크 상자의 그림(가운데 18dp)보다 왼쪽');
      // 가로 표시 끝(괄호 칸 오른쪽)과 체크 상자 그림 사이가 붙지 않는다
      expect(box.center.dx - 9 - bracket.right, greaterThanOrEqualTo(8));
      // 괄호가 있는 줄과 없는 줄의 체크 상자·기록 줄 자리가 같다 (괄호는 폭을 늘리지 않는다)
      final boxes = [for (final e in find.byType(Checkbox).evaluate()) tester.getRect(find.byWidget(e.widget)).left];
      expect(boxes.toSet(), hasLength(1));
      final tiles = [for (final e in find.byType(RideTile).evaluate()) tester.getRect(find.byWidget(e.widget))];
      expect(tiles.map((r) => (r.left, r.width)).toSet(), hasLength(1));
      await tester.tap(find.byTooltip('취소'));
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(tester.element(find.byType(RecordListScreen)));
      container.read(rideQueryProvider(RideScope.home).notifier).setSort(const RideSort(key: RideSortKey.distance));
      await tester.pumpAndSettle();
      expect(find.byType(JourneyBracket), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('고르기 머리 줄', () {
    for (final locale in AppLocale.values) {
      testWidgets('320폭·글자 2.0배에서도 취소·건수·모두·삭제가 넘치지 않고 단추가 화면 안에 있다 (${locale.languageCode})', (tester) async {
        await _pump(tester, _listHome(), overrides: _rides([_a, _b, _c]), width: 320, scale: 2.0, locale: locale);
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
      expect(find.widgetWithText(AppBar, '도요코선'), findsOneWidget);
      expect(find.byType(RideQueryActions), findsOneWidget);
      expect(_row('시부야'), findsOneWidget);
      expect(_row('신주쿠'), findsNothing);
      expect(_row('도쿄'), findsNothing);
      router.pop();
      await tester.pumpAndSettle();

      unawaited(router.push(ridesLocation(station: 'n_shibuya', title: '시부야')));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, '시부야'), findsOneWidget);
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

    testWidgets('역 시트: 「이 역에 가 봤음」은 시트를 연 채 곧 바뀌고 되돌리기를 띄우지 않는다', (tester) async {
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
      expect(find.byType(SnackBar), findsNothing, reason: '되돌리기를 띄우지 않는다');
      expect(await saved(), 1);
      // 다시 누르면 그 자리에서 꺼진다
      await tester.tap(find.byType(Switch));
      await settle();
      expect(find.byType(StationSheet), findsOneWidget);
      expect(on(), isFalse);
      expect(find.byType(SnackBar), findsNothing);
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
      expect(find.text('승하차 기록으로 표시된 역 · 기록에서 직접 수정'), findsOneWidget);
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
      expect(find.textContaining('이 역을 지난 기록'), findsNothing);
      final plain = tester.getSize(find.byType(IntrinsicWidth)).width;
      Navigator.of(tester.element(find.byType(LinePicker))).pop();
      await tester.pumpAndSettle();

      // 0건이면 타일을 그리지 않는다
      await tester.tap(find.text('빈 카드'));
      await tester.pumpAndSettle();
      expect(find.byType(StationRidesTile), findsOneWidget);
      expect(find.textContaining('이 역을 지난 기록'), findsNothing);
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
      expect(await featureStation(const MapFeature.platform(['n_x']), nameOf), (station: 'n_x', title: 'n_x'));
      expect(await featureStation(const MapFeature.edges([1, 2]), nameOf), isNull);
    });
  });
}
