import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/widgets/pills.dart';
import 'package:noriori/features/record/controller/record_list_controller.dart';
import 'package:noriori/features/record/ui/record_edit_screen.dart';
import 'package:noriori/features/record/ui/record_split_screen.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import 'shown_text.dart';

// 기록 나누기 (DESIGN §8.2): 기록 수정의 진입 단추와 저장 전 막기, 전체 화면의 끊는 자리 고르기·칩·내림 스위치·미리 보기,
// 한 변경으로 쓰기와 되돌리기, 좁은 폭·큰 글자. 판 없이 작은 선로망과 진짜 기록 저장소로 본다.

const _opened = NetPeriod.fromRow(fromLo: '2000-01-01', fromHi: '2000-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);

/// 노선 l(a–b–c–d–e)과 노선 k(e–f). 칸마다 1 km다.
Network _network() {
  NetStop stop(String route, int seq, String node) =>
      NetStop(routeId: route, seq: seq, node: node, kmCum: seq.toDouble(), isStop: true, period: _opened);
  const edges = [('ab', 'a', 'b', 'l'), ('bc', 'b', 'c', 'l'), ('cd', 'c', 'd', 'l'), ('de', 'd', 'e', 'l'), ('ef', 'e', 'f', 'k')];
  return Network(
    NetworkData(
      routes: const [
        NetRoute(id: 'o', lineId: 'l', role: 'main', fromNode: 'a', toNode: 'e', closed: false),
        NetRoute(id: 'k1', lineId: 'k', role: 'main', fromNode: 'e', toNode: 'f', closed: false),
      ],
      edges: [
        for (final (i, (id, from, to, _)) in edges.indexed) NetEdge(id: id, n: i + 1, from: from, to: to, meters: 1000),
      ],
      routeEdges: const [
        NetRouteEdge(routeId: 'o', seq: 0, edgeId: 'ab'),
        NetRouteEdge(routeId: 'o', seq: 1, edgeId: 'bc'),
        NetRouteEdge(routeId: 'o', seq: 2, edgeId: 'cd'),
        NetRouteEdge(routeId: 'o', seq: 3, edgeId: 'de'),
        NetRouteEdge(routeId: 'k1', seq: 0, edgeId: 'ef'),
      ],
      stops: [
        for (final (seq, node) in ['a', 'b', 'c', 'd', 'e'].indexed) stop('o', seq, node),
        stop('k1', 0, 'e'),
        stop('k1', 1, 'f'),
      ],
      attrs: [
        for (final (id, _, _, line) in edges)
          NetAttr(edgeId: id, lineId: line, operatorId: 'o', lineageId: 'lg_$line', carryoverGroup: 'c_$line', period: _opened),
      ],
      lives: [for (final (id, _, _, _) in edges) NetLife(edgeId: id, suspended: false, period: _opened)],
      units: const [],
      publicNodes: const {'a', 'b', 'c', 'd', 'e', 'f'},
      nodeGroups: const {},
    ),
  );
}

const _names = {'a': '가역', 'b': '나역', 'c': '다역', 'd': '라역', 'e': '마역', 'f': '바역'};

RideLeg _leg(int seq, String line, String route, String from, String to) => RideLeg(
      seq: seq,
      lineId: LineId(line),
      routeId: RouteId(route),
      fromNode: NodeId(from),
      toNode: NodeId(to),
      lineLabel: '노선 $line',
      fromLabel: _names[from]!,
      toLabel: _names[to]!,
    );

Ride _ride({List<String> transfers = const [], bool alighted = true, String? date = '2020-05-01'}) => Ride(
      rideId: const RideId('r1'),
      legs: [_leg(0, 'l', 'o', 'a', 'e'), _leg(1, 'k', 'k1', 'e', 'f')],
      datasetVersion: 'x',
      createdAt: 1000,
      updatedAt: 1000,
      deviceId: 'd',
      dateInput: date,
      note: '메모',
      trainName: '열차',
      transferNodes: [for (final node in transfers) NodeId(node)],
      fromAlighted: alighted,
      toAlighted: alighted,
    );

final class _Rig {
  _Rig(this.store, this.db);

  final RecordStore store;
  final UserDb db;
  var clock = 5000;

  /// 기록 DB를 잡아 둔다. 돌려준 것을 끝낼 때까지 다른 읽기와 쓰기가 기다린다(쓰기가 도는 사이를 만든다).
  Completer<void> hold() {
    final held = Completer<void>();
    unawaited(db.transaction(() => held.future));
    return held;
  }

  Future<List<Ride>> live() async => [for (final ride in await store.allRides()) if (!ride.isDeleted) ride];
}

Future<_Rig> _open(WidgetTester tester, Ride ride) async {
  final dir = Directory.systemTemp.createTempSync('split');
  addTearDown(() => dir.deleteSync(recursive: true));
  final db = UserDb(openDirect(File('${dir.path}/user.sqlite')));
  addTearDown(db.close);
  late final _Rig rig;
  final store = RecordStore(db, interpreter: RideInterpreter(_network()), now: () => rig.clock);
  rig = _Rig(store, db);
  await tester.runAsync(() => store.apply(Change(before: const [], after: [ride])));
  return rig;
}

Widget _app(_Rig rig, {required Widget home, AppLocale locale = AppLocale.ko, double scale = 1, int Function()? clock}) {
  final router = GoRouter(
    initialLocation: '/edit',
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => const Scaffold(body: Text('처음')),
        routes: [GoRoute(path: 'edit', builder: (context, state) => home)],
      ),
    ],
  );
  return ProviderScope(
    overrides: [
      networkProvider.overrideWithValue(_network()),
      todayProvider.overrideWithValue('2026-12-19'),
      nowProvider.overrideWithValue(() => rig.clock),
      nameBookProvider.overrideWithValue(const NameBook(lines: {'l': '노선 엘', 'k': '노선 케이'}, routes: {}, operators: {})),
      rideProvider.overrideWith((ref, id) => rig.store.ride(RideId(id))),
      draftStopsProvider.overrideWith((ref, key) async => const <String, DraftStop>{}),
      rideNodeNamesProvider.overrideWith((ref, ride) async => _names),
      recordCommandsProvider.overrideWithValue(RecordCommands(rig.store, clock ?? () => rig.clock)),
    ],
    child: TranslationProvider(
      child: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: MaterialApp.router(
          theme: appTheme(Brightness.light),
          locale: Locale(locale.languageCode),
          supportedLocales: AppLocaleUtils.supportedLocales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          routerConfig: router,
        ),
      ),
    ),
  );
}

/// 진짜 DB 쓰기가 끼면 pumpAndSettle이 끝나지 않는다. 쓰기를 기다리고 프레임만 민다.
Future<void> _settle(WidgetTester tester, [int frames = 30]) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

void _phone(WidgetTester tester, {double width = 390}) {
  tester.view.physicalSize = Size(width, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  final t = AppLocale.ko.buildSync();

  group('곧 탈 구간 (DESIGN §5.5)', () {
    testWidgets('1년보다 먼 날짜로 들어온 기록도 날짜 칸을 고치지 않으면 메모만 고쳐 저장한다', (tester) async {
      _phone(tester);
      final rig = await _open(tester, _ride(date: '2099-01-01'));
      await tester.pumpWidget(_app(rig, home: const RecordEditScreen(rideId: 'r1')));
      await _settle(tester);
      await tester.enterText(find.widgetWithText(TextField, t.editRide.note), '고친 메모');
      await _settle(tester, 5);
      await tester.tap(find.widgetWithText(TextButton, t.editRide.save));
      await _settle(tester, 60);
      expect(find.text(t.session.dateBad), findsNothing);
      final saved = (await tester.runAsync(rig.live))!.single;
      expect((saved.note, saved.dateInput), ('고친 메모', '2099-01-01'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('지난 기록을 앞날로 바꾸면 「예정 · D-n」과 통계에서 빠진다는 한 줄, 달로만 적은 앞날은 하루까지 적으라고 막는다', (tester) async {
      _phone(tester, width: 320);
      final rig = await _open(tester, _ride());
      await tester.pumpWidget(_app(rig, home: const RecordEditScreen(rideId: 'r1')));
      await _settle(tester);
      final date = find.widgetWithText(TextField, t.editRide.date);
      // 오늘은 2026-12-19다
      await tester.enterText(date, '2026-12-24');
      await _settle(tester, 5);
      expect(find.text('${t.planned.badge} · ${t.planned.daysLeft(n: 5)}'), findsOneWidget);
      expect(find.text(t.planned.becomes), findsOneWidget);
      await tester.enterText(date, '2027-01');
      await _settle(tester, 5);
      await tester.tap(find.widgetWithText(TextButton, t.editRide.save));
      await _settle(tester, 10);
      expect(findShown(t.planned.exactDay), findsOneWidget);
      await tester.enterText(date, '2028-01-05');
      await tester.tap(find.widgetWithText(TextButton, t.editRide.save));
      await _settle(tester, 10);
      expect(find.text(t.planned.tooFar), findsOneWidget);
      expect((await tester.runAsync(rig.live))!.single.dateInput, '2020-05-01');
      await tester.enterText(date, '2026-12-24');
      await tester.tap(find.widgetWithText(TextButton, t.editRide.save));
      await _settle(tester, 60);
      expect((await tester.runAsync(rig.live))!.single.dateInput, '2026-12-24');
      expect(tester.takeException(), isNull);
    });

    testWidgets('예정 기록을 나눌 때는 「내린 역 +n」을 보이지 않는다', (tester) async {
      _phone(tester);
      final ride = _ride(date: '2026-12-24');
      final rig = await _open(tester, ride);
      await tester.pumpWidget(_app(rig, home: RecordSplitScreen(ride: ride)));
      await _settle(tester);
      await tester.tap(find.text('나역'));
      await _settle(tester, 5);
      expect(find.text(t.split.pieces(n: 2)), findsOneWidget);
      expect(findShownContaining(t.split.alightedAdded(n: 1)), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('기록 수정의 「기록 나누기」는 고친 것이 있으면 막히고 「저장 뒤 가능」을 적는다', (tester) async {
    _phone(tester);
    final rig = await _open(tester, _ride());
    await tester.pumpWidget(_app(rig, home: const RecordEditScreen(rideId: 'r1')));
    await _settle(tester);
    final split = find.widgetWithText(TextButton, t.editRide.split);
    expect(split, findsOneWidget);
    expect(tester.widget<TextButton>(split).onPressed, isNotNull);
    expect(find.text(t.editRide.saveBeforeSplit), findsNothing);
    await tester.enterText(find.widgetWithText(TextField, t.editRide.note), '고친 메모');
    await _settle(tester, 5);
    expect(tester.widget<TextButton>(split).onPressed, isNull);
    expect(find.text(t.editRide.saveBeforeSplit), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('한 구간을 풀지 못한 기록도 나머지 구간의 역에서 나눈다. 모두 풀지 못하면 단추가 없다', (tester) async {
    _phone(tester);
    Ride broken({required bool all}) => _ride().piece(
          id: const RideId('r1'),
          legs: [all ? _leg(0, 'l', 'gone', 'a', 'e') : _leg(0, 'l', 'o', 'a', 'e'), _leg(1, 'k', 'gone', 'e', 'f')],
          transferNodes: const [],
          fromAlighted: true,
          toAlighted: true,
          updatedAt: 1000,
          deletedAt: null,
        );
    expect(RideInterpreter(_network()).ride(broken(all: false)).status, ResolveStatus.partial);
    final rig = await _open(tester, broken(all: false));
    await tester.pumpWidget(_app(rig, home: const RecordEditScreen(rideId: 'r1')));
    await _settle(tester);
    await tester.tap(find.widgetWithText(TextButton, t.editRide.split));
    await _settle(tester);
    await tester.tap(find.text('나역'));
    await _settle(tester, 5);
    await tester.tap(find.widgetWithText(FilledButton, t.split.apply(n: 2)));
    await _settle(tester, 60);
    final after = (await tester.runAsync(rig.live))!;
    expect([for (final ride in after) [for (final leg in ride.legs) (leg.routeId.value, leg.fromNode.value, leg.toNode.value)]], unorderedEquals([
      [('o', 'a', 'b')],
      [('o', 'b', 'e'), ('gone', 'e', 'f')],
    ]));

    final lost = await _open(tester, broken(all: true));
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(_app(lost, home: const RecordEditScreen(rideId: 'r1')));
    await _settle(tester);
    expect(find.byType(RecordEditScreen), findsOneWidget);
    expect(find.widgetWithText(TextButton, t.editRide.split), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('역 둘을 골라 세 조각으로 나누면 두 화면이 닫히고, 되돌리기 한 번이면 원래 기록 하나다', (tester) async {
    _phone(tester);
    final rig = await _open(tester, _ride());
    await tester.pumpWidget(_app(rig, home: const RecordEditScreen(rideId: 'r1')));
    await _settle(tester);
    await tester.tap(find.widgetWithText(TextButton, t.editRide.split));
    await _settle(tester);
    expect(find.byType(RecordSplitScreen), findsOneWidget);
    expect(findShown(t.split.pickHint), findsOneWidget);
    expect(findShown(t.split.copied), findsOneWidget);
    final apply = find.widgetWithText(FilledButton, t.split.applyNone);
    expect(tester.widget<FilledButton>(apply).onPressed, isNull);
    // 끝 역은 끊는 자리가 아니다
    await tester.tap(find.text('가역').last);
    await _settle(tester, 5);
    expect(findShown(t.split.pickHint), findsOneWidget);
    await tester.tap(find.text('나역'));
    await tester.tap(find.text('라역'));
    await _settle(tester, 5);
    expect(find.text(t.split.pieces(n: 3)), findsOneWidget);
    expect(find.textContaining('가역 → 나역'), findsOneWidget);
    expect(find.textContaining('나역 → 라역'), findsOneWidget);
    expect(find.textContaining('라역 → 바역'), findsOneWidget);
    // 원래 기록이 내린 역에서 끝났으면 나눈 역에서 내림이 켜져 있다
    expect(find.text(t.split.alightedAdded(n: 2)), findsOneWidget);
    expect(find.byIcon(Icons.content_cut), findsWidgets);
    await tester.tap(find.widgetWithText(FilledButton, t.split.apply(n: 3)));
    await _settle(tester, 60);
    expect(find.byType(RecordSplitScreen), findsNothing);
    expect(find.byType(RecordEditScreen), findsNothing);
    expect(findShown(t.split.done(n: 3)), findsOneWidget);
    final live = (await tester.runAsync(rig.live))!;
    expect(live, hasLength(3));
    final first = live.singleWhere((ride) => ride.rideId.value == 'r1');
    expect((first.legs.first.fromNode.value, first.legs.last.toNode.value, first.toAlighted), ('a', 'b', true));
    expect({for (final ride in live) ride.note}, {'메모'});
    expect({for (final ride in live) ride.legs.last.toLabel}, {'나역', '라역', '바역'});
    // 되돌리기
    await tester.tap(find.text(t.record.undo));
    await _settle(tester, 10);
    final back = (await tester.runAsync(rig.live))!;
    expect(back.single.rideId.value, 'r1');
    expect((back.single.legs.first.fromNode.value, back.single.legs.last.toNode.value), ('a', 'f'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('노선 경계·환승한 역 칩은 한 번에 고르고 다시 누르면 푼다. 내림을 끄면 새로 내린 역이 없다', (tester) async {
    _phone(tester);
    final rig = await _open(tester, _ride(transfers: ['c']));
    await tester.pumpWidget(_app(rig, home: RecordSplitScreen(ride: _ride(transfers: ['c']))));
    await _settle(tester);
    expect(find.widgetWithText(FilterPill, t.split.lineBoundaries), findsOneWidget);
    expect(find.widgetWithText(FilterPill, t.split.transfers), findsOneWidget);
    await tester.tap(find.widgetWithText(FilterPill, t.split.lineBoundaries));
    await _settle(tester, 5);
    expect(find.text(t.split.pieces(n: 2)), findsOneWidget);
    expect(find.textContaining('가역 → 마역'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilterPill, t.split.transfers));
    await _settle(tester, 5);
    expect(find.text(t.split.pieces(n: 3)), findsOneWidget);
    // 환승한 역 다는 원래 내린 역이라 세지 않는다
    expect(find.text(t.split.alightedAdded(n: 1)), findsOneWidget);
    await tester.tap(find.text(t.split.alightAtCuts));
    await _settle(tester, 5);
    expect(findShownContaining(t.split.alightedAdded(n: 1)), findsNothing);
    await tester.tap(find.widgetWithText(FilterPill, t.split.lineBoundaries));
    await _settle(tester, 5);
    expect(find.text(t.split.pieces(n: 2)), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('두 끝 모두 통과인 기록은 나눈 역에서 내림이 꺼진 채 시작한다', (tester) async {
    _phone(tester);
    final ride = _ride(alighted: false);
    final rig = await _open(tester, ride);
    await tester.pumpWidget(_app(rig, home: RecordSplitScreen(ride: ride)));
    await _settle(tester);
    expect(tester.widget<SwitchListTile>(find.widgetWithText(SwitchListTile, t.split.alightAtCuts)).value, isFalse);
  });

  group('쓰기가 도는 사이', () {
    testWidgets('나누는 사이의 뒤로 가기는 나누기가 끝난 뒤 한 번만 닫는다', (tester) async {
      _phone(tester);
      final rig = await _open(tester, _ride());
      await tester.pumpWidget(_app(rig, home: const RecordEditScreen(rideId: 'r1')));
      await _settle(tester);
      await tester.tap(find.widgetWithText(TextButton, t.editRide.split));
      await _settle(tester);
      await tester.tap(find.text('나역'));
      await _settle(tester, 5);
      final held = rig.hold();
      await tester.tap(find.widgetWithText(FilledButton, t.split.apply(n: 2)));
      await tester.pump();
      await tester.binding.handlePopRoute();
      await _settle(tester);
      expect(find.byType(RecordSplitScreen), findsOneWidget);
      held.complete();
      await _settle(tester, 60);
      expect(find.byType(RecordSplitScreen), findsNothing);
      expect(find.text('처음'), findsOneWidget, reason: '기록 수정까지 닫히고 그 아래 화면은 남는다');
      expect((await tester.runAsync(rig.live))!, hasLength(2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('저장하는 사이의 뒤로 가기는 버릴지 묻지 않고, 저장이 끝나면 닫힌다', (tester) async {
      _phone(tester);
      final rig = await _open(tester, _ride());
      await tester.pumpWidget(_app(rig, home: const RecordEditScreen(rideId: 'r1')));
      await _settle(tester);
      await tester.enterText(find.widgetWithText(TextField, t.editRide.note), '고친 메모');
      await _settle(tester, 5);
      final held = rig.hold();
      await tester.tap(find.widgetWithText(TextButton, t.editRide.save));
      await tester.pump();
      await tester.binding.handlePopRoute();
      await _settle(tester);
      expect(find.text(t.editRide.discardTitle), findsNothing);
      held.complete();
      await _settle(tester, 60);
      expect(find.byType(RecordEditScreen), findsNothing);
      expect((await tester.runAsync(rig.live))!.single.note, '고친 메모');
      expect(tester.takeException(), isNull);
    });

    testWidgets('삭제하는 사이의 뒤로 가기는 받지 않고, 실패하면 화면에 남아 알린다', (tester) async {
      _phone(tester);
      final rig = await _open(tester, _ride());
      await tester.pumpWidget(_app(rig, home: const RecordEditScreen(rideId: 'r1'), clock: () => throw StateError('실패')));
      await _settle(tester);
      await tester.ensureVisible(find.text(t.editRide.delete));
      await tester.tap(find.text(t.editRide.delete));
      await _settle(tester);
      final held = rig.hold();
      await tester.tap(find.byKey(const ValueKey('confirm-delete')));
      await _settle(tester);
      await tester.binding.handlePopRoute();
      await _settle(tester, 60);
      held.complete();
      await _settle(tester);
      expect(find.byType(RecordEditScreen), findsOneWidget);
      expect(findShown(t.confirmDelete.failed), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('잘못 적은 탑승일을 고치면 오류 글이 바로 사라진다', (tester) async {
    _phone(tester);
    final rig = await _open(tester, _ride());
    await tester.pumpWidget(_app(rig, home: const RecordEditScreen(rideId: 'r1')));
    await _settle(tester);
    final date = find.widgetWithText(TextField, t.editRide.date);
    await tester.enterText(date, '2020-13');
    await tester.tap(find.widgetWithText(TextButton, t.editRide.save));
    await _settle(tester, 5);
    expect(find.text(t.session.dateBad), findsOneWidget);
    await tester.enterText(date, '2020-12');
    await _settle(tester, 5);
    expect(find.text(t.session.dateBad), findsNothing);
  });

  for (final locale in AppLocale.values) {
    testWidgets('좁은 폭·큰 글자에서도 나누기 화면이 넘치지 않는다 (${locale.languageCode})', (tester) async {
      _phone(tester, width: 320);
      LocaleSettings.setLocaleSync(locale);
      addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
      final ride = _ride(transfers: ['c']);
      final rig = await _open(tester, ride);
      await tester.pumpWidget(_app(rig, home: RecordSplitScreen(ride: ride), locale: locale, scale: maxTextScale));
      await _settle(tester);
      final tl = locale.buildSync();
      for (final chip in [tl.split.lineBoundaries, tl.split.transfers]) {
        // 칩을 누르면 줄이 고른 칩 쪽으로 밀린다. 다 밀린 뒤 다음 칩을 찾는다
        await tester.ensureVisible(find.widgetWithText(FilterPill, chip));
        await _settle(tester, 30);
        await tester.tap(find.widgetWithText(FilterPill, chip));
        await _settle(tester, 30);
      }
      await _settle(tester, 5);
      expect(find.text(tl.split.pieces(n: 3)), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(_app(rig, home: const RecordEditScreen(rideId: 'r1'), locale: locale, scale: maxTextScale));
      await _settle(tester);
      expect(find.text(tl.editRide.split), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
