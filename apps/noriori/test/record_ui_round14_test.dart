import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/widgets/pills.dart';
import 'package:noriori/features/record/controller/record_list_controller.dart';
import 'package:noriori/features/record/controller/record_session_controller.dart';
import 'package:noriori/features/record/ui/journey_screen.dart';
import 'package:noriori/features/record/ui/map_sheets.dart';
import 'package:noriori/features/record/ui/one_way_bubble.dart';
import 'package:noriori/features/record/ui/record_edit_screen.dart';
import 'package:noriori/features/record/ui/record_layout.dart';
import 'package:noriori/features/record/ui/session_date.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

// 14회차 기록 화면 고침(묶음 A): 칩 줄 왼쪽 맞춤·고른 칩 보이기, 한 방향 말풍선 카드, 갈 수 없는 역의 「+N」,
// 기록 수정의 지우기 색·달력 단추, 여러 노선 기록의 고르는 줄, 방문 목록 아래 여백. 판 없이 작은 선로망과 가짜 값으로 본다.

const _ongoing = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);

/// 계통 o: a–b–c–d–e. b→c는 한 방향(아래로만)이다.
Network _network() => Network(
      NetworkData(
        routes: const [NetRoute(id: 'o', lineId: 'l', role: 'main', fromNode: 'a', toNode: 'e', closed: false)],
        edges: const [
          NetEdge(id: 'ab', n: 1, from: 'a', to: 'b', meters: 1000),
          NetEdge(id: 'bc', n: 2, from: 'b', to: 'c', meters: 1000),
          NetEdge(id: 'cd', n: 3, from: 'c', to: 'd', meters: 1000),
          NetEdge(id: 'de', n: 4, from: 'd', to: 'e', meters: 1000),
        ],
        routeEdges: const [
          NetRouteEdge(routeId: 'o', seq: 0, edgeId: 'ab'),
          NetRouteEdge(routeId: 'o', seq: 1, edgeId: 'bc'),
          NetRouteEdge(routeId: 'o', seq: 2, edgeId: 'cd'),
          NetRouteEdge(routeId: 'o', seq: 3, edgeId: 'de'),
        ],
        stops: [
          for (final (seq, node) in ['a', 'b', 'c', 'd', 'e'].indexed)
            NetStop(routeId: 'o', seq: seq, node: node, kmCum: seq.toDouble(), isStop: true, period: _ongoing),
        ],
        attrs: [
          for (final edge in ['ab', 'bc', 'cd', 'de'])
            NetAttr(edgeId: edge, lineId: 'l', operatorId: 'o', lineageId: 'lg', carryoverGroup: 'c', period: _ongoing),
        ],
        lives: [for (final edge in ['ab', 'bc', 'cd', 'de']) NetLife(edgeId: edge, suspended: false, period: _ongoing)],
        units: const [],
        publicNodes: const {'a', 'b', 'c', 'd', 'e'},
        nodeGroups: const {},
        oneWays: const [NetOneWay(routeId: 'o', edgeId: 'bc', from: 'b', to: 'c', period: _ongoing)],
      ),
    );

SelectorRow _row(int seq, String node) =>
    SelectorRow(seq: seq, node: node, state: StopState.open, selectable: true, kmCum: seq.toDouble(), links: const []);

Widget _app(Widget home, {Brightness brightness = Brightness.light, List<Override> overrides = const []}) => ProviderScope(
      overrides: overrides,
      child: TranslationProvider(
        child: MaterialApp(
          theme: appTheme(brightness),
          locale: const Locale('ko'),
          supportedLocales: AppLocaleUtils.supportedLocales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: home,
        ),
      ),
    );

/// 칩 [count]개 가운데 [selected]번을 고른 줄. 칩마다 열쇠가 있어 자리를 잰다
Widget _pills(int count, int selected) => FilterPillRow(
      pills: [
        for (var i = 0; i < count; i++)
          FilterPill(key: ValueKey('pill$i'), label: '계통 이름 $i번', selected: i == selected, onTap: () {}),
      ],
    );

void main() {
  setUp(() => LocaleSettings.setLocaleSync(AppLocale.ko));

  group('칩 줄', () {
    testWidgets('가운데 맞춤 부모 안에서도 짧은 칩 줄은 화면 여백(16)에 붙는다', (tester) async {
      tester.view.physicalSize = const Size(390, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(Scaffold(
        body: Column(
          // 역 선택기 몸통과 같은 가운데 맞춤
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [_pills(2, 0)],
        ),
      )));
      expect(tester.getRect(find.byKey(const ValueKey('pill0'))).left, 16);
      expect(tester.takeException(), isNull);
    });

    testWidgets('고른 칩이 화면 밖이면 그 칩이 보이게 밀고, 보이는 칩을 고르면 움직이지 않는다. 바깥 세로 목록은 그대로다', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final outer = ScrollController();
      addTearDown(outer.dispose);
      Widget screen(int selected) => _app(Scaffold(
            body: ListView(
              controller: outer,
              children: [_pills(10, selected), const SizedBox(height: 2000)],
            ),
          ));
      await tester.pumpWidget(screen(0));
      final row = tester.getRect(find.byType(FilterPillRow));
      expect(tester.getRect(find.byKey(const ValueKey('pill9'))).left, greaterThan(row.right), reason: '처음에는 마지막 칩이 화면 밖이다');
      // 오른쪽 밖의 마지막 칩을 고르면 그 칩이 화면 안으로 들어온다
      await tester.pumpWidget(screen(9));
      await tester.pumpAndSettle();
      final last = tester.getRect(find.byKey(const ValueKey('pill9')));
      expect(last.left, greaterThanOrEqualTo(row.left));
      expect(last.right, lessThanOrEqualTo(row.right + 0.5));
      expect(outer.offset, 0, reason: '세로 목록은 움직이지 않는다');
      // 보이는 칩(바로 왼쪽)을 고르면 줄이 그대로다
      final before = tester.getRect(find.byKey(const ValueKey('pill8'))).left;
      await tester.pumpWidget(screen(8));
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byKey(const ValueKey('pill8'))).left, before);
      // 왼쪽 밖의 첫 칩을 고르면 왼쪽 끝으로 돌아온다
      await tester.pumpWidget(screen(0));
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byKey(const ValueKey('pill0'))).left, greaterThanOrEqualTo(row.left));
      expect(outer.offset, 0);
      expect(tester.takeException(), isNull);
    });
  });

  group('한 방향 말풍선', () {
    for (final brightness in Brightness.values) {
      testWidgets('밝기와 상관없이 종이 바탕·가는 테 카드에 본문 색 제목, 흐린 설명, 탄 구간 색 단추다 (${brightness.name})', (tester) async {
        await tester.pumpWidget(_app(
          brightness: brightness,
          Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: TextButton(
                  onPressed: () => OneWayBubble.show(context, title: '제목', detail: '설명', action: '방향 바꾸기', onAction: () {}),
                  child: const Text('역'),
                ),
              ),
            ),
          ),
        ));
        await tester.tap(find.text('역'));
        await tester.pump();
        addTearDown(OneWayBubble.dismiss);
        final tokens = tester.element(find.text('역')).tokens;
        // 말풍선 글은 마지막 줄 외톨이 글자 막기(noWidow)의 이음표가 들어 있어 빼고 찾는다
        Finder shown(String text) => find.byWidgetPredicate(
            (w) => w is RichText && w.text.toPlainText().replaceAll('\u2060', '').replaceAll('\u00A0', ' ') == text);
        final card = tester.widget<Container>(find.ancestor(of: shown('제목'), matching: find.byType(Container)).first);
        final decoration = card.decoration! as BoxDecoration;
        expect(decoration.color, tokens.paper);
        expect((decoration.border! as Border).top.color, tokens.hairline);
        expect(decoration.boxShadow, isNotEmpty);
        if (brightness == Brightness.dark) {
          expect(decoration.boxShadow!.first.color, const Color(0x66000000), reason: '어두운 바탕과 갈리는 짙은 그림자');
        }
        RichText rich(String text) => tester.widget<RichText>(shown(text).first);
        Color? colorOf(String text) {
          Color? found;
          rich(text).text.visitChildren((span) {
            found ??= span.style?.color;
            return found == null;
          });
          return found ?? rich(text).text.style?.color;
        }

        expect(colorOf('제목'), tokens.text);
        expect(colorOf('설명'), tokens.textMuted);
        final button = tester.widget<TextButton>(find.ancestor(of: shown('방향 바꾸기'), matching: find.byWidgetPredicate((w) => w is TextButton)).first);
        expect(button.style?.foregroundColor?.resolve({}), tokens.lineRidden);
        OneWayBubble.dismiss();
        await tester.pump();
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('갈 수 없는 반대 방향 역의 「+N」', () {
    test('한 방향 구간 너머의 역은 거리 힌트가 없고, 눌러도 받지 않는 역과 같다', () {
      final rows = [for (final (i, node) in ['a', 'b', 'c', 'd', 'e'].indexed) _row(i, node)];
      final container = ProviderContainer(
        overrides: [
          networkProvider.overrideWithValue(_network()),
          recordSessionProvider.overrideWithBuild(
            (ref, notifier) => RecordSessionState(floorDate: defaultFloorDate, lineId: 'l', routeId: 'o', rows: rows, visible: rows),
          ),
        ],
      );
      addTearDown(container.dispose);
      final session = container.read(recordSessionProvider.notifier);
      // d에서 a·b로는 c→b를 거꾸로 가야 해서 갈 수 없다. e로는 간다
      session.tap(rows[3]);
      final state = container.read(recordSessionProvider);
      expect(state.reachable, {2, 4});
      expect(state.stopsAway(rows[0]), isNull);
      expect(state.stopsAway(rows[1]), isNull);
      expect(state.stopsAway(rows[2]), 1);
      expect(state.stopsAway(rows[4]), 1);
      // 힌트가 없는 역은 tap도 받지 않는다(같은 판정)
      for (final row in rows) {
        if (row.seq == 3) continue;
        session.clearPicks();
        session.tap(rows[3]);
        final away = container.read(recordSessionProvider).stopsAway(row);
        final note = session.tap(row);
        final refused = note?.kind == OneWayKind.section || note?.kind == OneWayKind.stop;
        expect(away == null, refused, reason: row.node);
      }
    });

    test('한 방향 칸·정차가 없는 노선은 펼쳐 보지 않고 모두 갈 수 있다', () {
      final rows = [for (final (i, node) in ['a', 'b'].indexed) _row(i, node)];
      final container = ProviderContainer(
        overrides: [
          networkProvider.overrideWithValue(Network(NetworkData(
            routes: const [NetRoute(id: 'p', lineId: 'm', role: 'main', fromNode: 'a', toNode: 'b', closed: false)],
            edges: const [NetEdge(id: 'ab', n: 1, from: 'a', to: 'b', meters: 1000)],
            routeEdges: const [NetRouteEdge(routeId: 'p', seq: 0, edgeId: 'ab')],
            stops: [for (final (seq, node) in ['a', 'b'].indexed) NetStop(routeId: 'p', seq: seq, node: node, kmCum: null, isStop: true, period: _ongoing)],
            attrs: const [NetAttr(edgeId: 'ab', lineId: 'm', operatorId: 'o', lineageId: 'lg', carryoverGroup: 'c', period: _ongoing)],
            lives: const [NetLife(edgeId: 'ab', suspended: false, period: _ongoing)],
            units: const [],
            publicNodes: const {'a', 'b'},
            nodeGroups: const {},
          ))),
          recordSessionProvider.overrideWithBuild(
            (ref, notifier) => RecordSessionState(floorDate: defaultFloorDate, lineId: 'm', routeId: 'p', rows: rows, visible: rows),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.read(recordSessionProvider.notifier).tap(rows[0]);
      final state = container.read(recordSessionProvider);
      expect(state.reachable, isNull);
      expect(state.stopsAway(rows[1]), 1);
    });
  });

  group('기록 수정', () {
    const ride = Ride(
      rideId: RideId('r1'),
      legs: [
        RideLeg(
          seq: 0,
          lineId: LineId('l'),
          routeId: RouteId('o'),
          fromNode: NodeId('a'),
          toNode: NodeId('b'),
          lineLabel: '노선',
          fromLabel: '가',
          toLabel: '나',
        ),
      ],
      datasetVersion: 'x',
      createdAt: 1,
      updatedAt: 1,
      deviceId: 'd',
      dateInput: '2020-05-XX',
    );

    testWidgets('지우기는 경고 색이고, 날짜 칸에 적는 꼴과 달력 단추가 있으며 달력에서 고른 값이 칸에 들어간다', (tester) async {
      tester.view.physicalSize = const Size(390, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(
        const RecordEditScreen(rideId: 'r1'),
        overrides: [
          networkProvider.overrideWithValue(_network()),
          todayProvider.overrideWithValue('2026-12-19'),
          rideProvider('r1').overrideWith((ref) async => ride),
          nameBookProvider.overrideWithValue(const NameBook(lines: {}, routes: {}, operators: {})),
        ],
      ));
      await tester.pumpAndSettle();
      final t = AppLocale.ko.buildSync();
      final context = tester.element(find.byType(RecordEditScreen));
      final delete = tester.widget<TextButton>(find.widgetWithText(TextButton, t.editRide.delete));
      expect(delete.style?.foregroundColor?.resolve({}), Theme.of(context).colorScheme.error);
      final field = tester.widget<TextField>(find.widgetWithText(TextField, t.editRide.date));
      expect(field.decoration?.hintText, t.session.dateHint);
      expect(field.controller?.text, '2020-05');
      // 달력 단추는 탑승 기록 화면과 같은 날짜 대화상자다. 날짜 모름을 고르면 칸이 빈다
      await tester.tap(find.byIcon(Icons.calendar_today_outlined));
      await tester.pumpAndSettle();
      expect(find.byType(SessionDateDialog), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, t.session.dateUnknown));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(find.widgetWithText(TextField, t.editRide.date)).controller?.text, '');
      // 해만 적어도(부분 날짜) 그대로 칸에 들어간다
      await tester.tap(find.byIcon(Icons.calendar_today_outlined));
      await tester.pumpAndSettle();
      await tester.enterText(find.descendant(of: find.byType(SessionDateDialog), matching: find.byType(TextField)), '1999');
      await tester.tap(find.widgetWithText(FilledButton, t.session.apply));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(find.widgetWithText(TextField, t.editRide.date)).controller?.text, '1999');
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('여러 노선 기록: 세 고르는 줄이 같은 꼴이다(고른 값은 본문 색, 안 고른 값은 흐린 색, 오른쪽 화살표)', (tester) async {
    await tester.pumpWidget(_app(
      const JourneyScreen(),
      overrides: [
        networkProvider.overrideWithValue(_network()),
        todayProvider.overrideWithValue('2026-12-19'),
        nameBookProvider.overrideWithValue(const NameBook(lines: {}, routes: {}, operators: {})),
      ],
    ));
    await tester.pumpAndSettle();
    final t = AppLocale.ko.buildSync().journey;
    final tokens = tester.element(find.byType(JourneyScreen)).tokens;
    expect(find.byIcon(Icons.chevron_right), findsNWidgets(3));
    final choose = tester.widgetList<Text>(find.text(t.choose)).toList();
    expect(choose, hasLength(2));
    for (final text in choose) {
      expect(text.style?.color, tokens.textMuted);
    }
    // 날짜는 오늘로 골라져 있다: 본문 색
    final tiles = tester.widgetList<ListTile>(find.byType(ListTile)).toList();
    final dateTile = tiles[2];
    final value = ((dateTile.trailing! as Row).children.first as ConstrainedBox).child! as Text;
    expect(value.style?.color, tokens.text);
    expect(tester.takeException(), isNull);
  });

  testWidgets('방문 목록도 마지막 줄이 「+」 단추에 가리지 않게 아래를 띄운다', (tester) async {
    await tester.pumpWidget(_app(
      const Scaffold(body: VisitListView()),
      overrides: [
        visitsProvider.overrideWith((ref) => Stream.value([
              for (var i = 0; i < 3; i++) VisitSummary(visitId: VisitId('v$i'), node: 'a', label: '역 $i'),
            ])),
      ],
    ));
    await tester.pumpAndSettle();
    final list = tester.widget<ListView>(find.byType(ListView));
    expect(list.padding, const EdgeInsets.only(bottom: fabClearance));
    expect(tester.takeException(), isNull);
  });
}
