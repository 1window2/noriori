import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori/app/record_names.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/features/record/controller/journey_controller.dart' show draftLegLabelsProvider, rideLegLabelsProvider;
import 'package:noriori/features/record/controller/line_detail_controller.dart';
import 'package:noriori/features/record/controller/record_list_controller.dart';
import 'package:noriori/features/record/controller/record_session_types.dart';
import 'package:noriori/features/record/ui/record_edit_screen.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import 'real_pack_rig.dart';
import 'shown_text.dart';

// 기록 수정의 구간 카드: 고칠 수 있는 기록 판정, 잠긴 카드, 그날 탈 수 없는 구간의 빨간 카드, 닫기 확인, 좁은 폭·큰 글자.
// 판 없이 작은 선로망으로 본다. 역 선택기를 거치는 흐름은 실제 판으로 flows_test가 본다.

/// 2000년에 연 계통 o(a–b–c–d–e, 노선 l)와 순환 계통 z(p–q–r–p, 노선 m), 노선 k의 계통 k1(e–f).
const _opened = NetPeriod.fromRow(fromLo: '2000-01-01', fromHi: '2000-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);

Network _network() {
  NetStop stop(String route, int seq, String node) =>
      NetStop(routeId: route, seq: seq, node: node, kmCum: seq.toDouble(), isStop: true, period: _opened);
  const edges = [('ab', 'a', 'b', 'l'), ('bc', 'b', 'c', 'l'), ('cd', 'c', 'd', 'l'), ('de', 'd', 'e', 'l'), ('ef', 'e', 'f', 'k'), ('pq', 'p', 'q', 'm'), ('qr', 'q', 'r', 'm'), ('rp', 'r', 'p', 'm')];
  return Network(
    NetworkData(
      routes: const [
        NetRoute(id: 'o', lineId: 'l', role: 'main', fromNode: 'a', toNode: 'e', closed: false),
        NetRoute(id: 'k1', lineId: 'k', role: 'main', fromNode: 'e', toNode: 'f', closed: false),
        NetRoute(id: 'z', lineId: 'm', role: 'main', fromNode: 'p', toNode: 'p', closed: true),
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
        NetRouteEdge(routeId: 'z', seq: 0, edgeId: 'pq'),
        NetRouteEdge(routeId: 'z', seq: 1, edgeId: 'qr'),
        NetRouteEdge(routeId: 'z', seq: 2, edgeId: 'rp'),
      ],
      stops: [
        for (final (seq, node) in ['a', 'b', 'c', 'd', 'e'].indexed) stop('o', seq, node),
        stop('k1', 0, 'e'),
        stop('k1', 1, 'f'),
        for (final (seq, node) in ['p', 'q', 'r', 'p'].indexed) stop('z', seq, node),
      ],
      attrs: [
        for (final (id, _, _, line) in edges)
          NetAttr(edgeId: id, lineId: line, operatorId: 'o', lineageId: 'lg_$line', carryoverGroup: 'c_$line', period: _opened),
      ],
      lives: [for (final (id, _, _, _) in edges) NetLife(edgeId: id, suspended: false, period: _opened)],
      units: const [],
      publicNodes: const {'a', 'b', 'c', 'd', 'e', 'f', 'p', 'q', 'r'},
      nodeGroups: const {},
    ),
  );
}

RideLeg _leg(int seq, String line, String route, String from, String to, {String fromLabel = '가', String toLabel = '나'}) => RideLeg(
      seq: seq,
      lineId: LineId(line),
      routeId: RouteId(route),
      fromNode: NodeId(from),
      toNode: NodeId(to),
      lineLabel: '노선 $line',
      fromLabel: fromLabel,
      toLabel: toLabel,
    );

Ride _ride(List<RideLeg> legs, {String id = 'r1', String? date = '2020-05-XX', ServiceId? service}) => Ride(
      rideId: RideId(id),
      legs: legs,
      datasetVersion: 'x',
      createdAt: 1,
      updatedAt: 1,
      deviceId: 'd',
      dateInput: date,
      serviceId: service,
    );

Widget _app(
  Ride ride, {
  AppLocale locale = AppLocale.ko,
  double scale = 1,
  Future<({String? from, String? to})> Function(DraftEndsKey key)? ends,
  List<Ride>? members,
  List<({String line, String from, String to})>? labels,
  RecordStore? store,
}) {
  final router = GoRouter(
    initialLocation: '/edit',
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => const Scaffold(body: Text('처음')),
        routes: [
          GoRoute(path: 'edit', builder: (context, state) => RecordEditScreen(rideId: ride.rideId.value)),
          GoRoute(path: 'record/journey/:key', builder: (context, state) => Scaffold(body: Text('전체 ${state.pathParameters['key']}'))),
        ],
      ),
    ],
  );
  return ProviderScope(
    overrides: [
      networkProvider.overrideWithValue(_network()),
      todayProvider.overrideWithValue('2026-12-19'),
      nameBookProvider.overrideWithValue(const NameBook(lines: {'l': '노선 엘', 'k': '노선 케이', 'm': '순환선'}, routes: {}, operators: {})),
      rideProvider(ride.rideId.value).overrideWith((ref) async => ride),
      // 지나는 역 이름은 판에서 읽는다. 판이 없는 시험이라 비운다
      draftStopsProvider.overrideWith((ref, key) async => const <String, DraftStop>{}),
      if (members != null) journeyMembersProvider(members.first.journeyId!.value).overrideWith((ref) async => members),
      if (labels != null) draftLegLabelsProvider.overrideWith((ref, key) async => labels),
      if (store != null) ...[
        recordCommandsProvider.overrideWithValue(RecordCommands(store, () => 6000)),
        rideLegLabelsProvider.overrideWithValue((legs, date) async => [for (final leg in legs) (line: leg.lineLabel, from: leg.fromLabel, to: leg.toLabel)]),
      ],
      if (ends != null) draftEndNamesProvider.overrideWith((ref, key) => ends(key)),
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

void main() {
  group('고칠 수 있는 구간', () {
    final network = _network();

    test('구간 하나·여러 바퀴·한 노선·노선을 찾지 못한 기록은 고칠 수 있다', () {
      expect(canEditRoute(network, _ride([_leg(0, 'l', 'o', 'a', 'c')])), isTrue);
      expect(canEditRoute(network, _ride([for (var i = 0; i < 3; i++) _leg(i, 'm', 'z', 'p', 'p')])), isTrue);
      expect(canEditRoute(network, _ride([_leg(0, 'l', 'o', 'a', 'b'), _leg(1, 'l', 'o', 'b', 'c')])), isTrue);
      expect(canEditRoute(network, _ride([_leg(0, unmatchedRef, unmatchedRef, unmatchedRef, unmatchedRef)])), isTrue);
      expect(canEditRoute(network, _ride(const [])), isTrue);
    });

    test('한 노선 안의 운행 계통 기록은 고칠 수 있고, 여러 노선에 걸친 운행 계통·여러 노선 기록은 선택기로 고칠 수 없다', () {
      expect(canEditRoute(network, _ride([_leg(0, 'l', 'o', 'a', 'c')], service: const ServiceId('s'))), isTrue);
      expect(canEditRoute(network, _ride([_leg(0, 'l', 'o', 'a', 'b'), _leg(1, 'l', 'o', 'b', 'c')], service: const ServiceId('s'))), isTrue);
      final crossing = _ride([_leg(0, 'l', 'o', 'a', 'e'), _leg(1, 'k', 'k1', 'e', 'f')], service: const ServiceId('s'));
      expect(canEditRoute(network, crossing), isFalse);
      // 그 계통이 판에 없으면 계통 입력으로도 고를 수 없다
      expect(canRepickService(network, crossing), isFalse);
      expect(canEditRoute(network, _ride([_leg(0, 'l', 'o', 'a', 'e'), _leg(1, 'k', 'k1', 'e', 'f')])), isFalse);
      expect(canEditRoute(network, _ride([_leg(0, 'l', 'o', 'a', 'b'), _leg(1, 'm', 'z', 'p', 'q')])), isFalse);
    });

    test('이관 구간에서 출발해 원래 노선으로 넘어간 기록도 양방향 모두 고칠 수 있다', () {
      const before = NetPeriod.fromRow(fromLo: '2000-01-01', fromHi: '2000-01-01', toLo: '2010-03-31', toHi: '2010-03-31');
      const after = NetPeriod.fromRow(fromLo: '2010-04-01', fromHi: '2010-04-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);
      NetStop stop(String route, int seq, String node) =>
          NetStop(routeId: route, seq: seq, node: node, kmCum: seq.toDouble(), isStop: true, period: _opened);
      final handed = Network(
        NetworkData(
          routes: const [
            NetRoute(id: 'o', lineId: 'l', role: 'main', fromNode: 'a', toNode: 'd', closed: false),
            NetRoute(id: 'h', lineId: 'h_line', role: 'main', fromNode: 'c', toNode: 'd', closed: false),
          ],
          edges: const [
            NetEdge(id: 'ab', n: 1, from: 'a', to: 'b', meters: 1000),
            NetEdge(id: 'bc', n: 2, from: 'b', to: 'c', meters: 1000),
            NetEdge(id: 'cd', n: 3, from: 'c', to: 'd', meters: 1000),
          ],
          routeEdges: const [
            NetRouteEdge(routeId: 'o', seq: 0, edgeId: 'ab'),
            NetRouteEdge(routeId: 'o', seq: 1, edgeId: 'bc'),
            NetRouteEdge(routeId: 'o', seq: 2, edgeId: 'cd'),
            NetRouteEdge(routeId: 'h', seq: 0, edgeId: 'cd'),
          ],
          stops: [
            stop('o', 0, 'a'),
            stop('o', 1, 'b'),
            stop('o', 2, 'c'),
            stop('o', 3, 'd'),
            stop('h', 0, 'c'),
            stop('h', 1, 'd'),
          ],
          attrs: const [
            NetAttr(edgeId: 'ab', lineId: 'l', operatorId: 'o', lineageId: 'lg_l', carryoverGroup: 'c_l', period: _opened),
            NetAttr(edgeId: 'bc', lineId: 'l', operatorId: 'o', lineageId: 'lg_l', carryoverGroup: 'c_l', period: _opened),
            NetAttr(edgeId: 'cd', lineId: 'l', operatorId: 'o', lineageId: 'lg_l', carryoverGroup: 'c_l', period: before),
            NetAttr(edgeId: 'cd', lineId: 'h_line', operatorId: 'oh', lineageId: 'lg_l', carryoverGroup: 'c_l', period: after),
          ],
          lives: const [
            NetLife(edgeId: 'ab', suspended: false, period: _opened),
            NetLife(edgeId: 'bc', suspended: false, period: _opened),
            NetLife(edgeId: 'cd', suspended: false, period: _opened),
          ],
          units: const [],
          publicNodes: const {'a', 'b', 'c', 'd'},
          nodeGroups: const {},
        ),
      );
      // 원래 노선 → 이관 노선
      expect(canEditRoute(handed, _ride([_leg(0, 'l', 'o', 'a', 'c'), _leg(1, 'h_line', 'h', 'c', 'd')])), isTrue);
      // 이관 노선에서 출발 → 원래 노선 (첫 구간이 h라도 o 줄로 복원 가능해야 한다)
      expect(canEditRoute(handed, _ride([_leg(0, 'h_line', 'h', 'd', 'c'), _leg(1, 'l', 'o', 'c', 'a')])), isTrue);
    });
  });

  // 구간만 빼고 역은 남기면, 기록 수정에서 고르기를 지워도 고치는 기록의 역이 「탄 역」으로 남았다 (v1.0.4 시뮬레이터 시험 2026-12-21)
  test('기록 수정의 역 표시는 고치는 기록을 빼고, 다른 기록의 역은 그대로 칠한다', () async {
    final network = _network();
    final dir = Directory.systemTemp.createTempSync('edit-marks');
    addTearDown(() => dir.deleteSync(recursive: true));
    final db = UserDb(openDirect(File('${dir.path}/user.sqlite')));
    addTearDown(db.close);
    final store = RecordStore(db, interpreter: RideInterpreter(network), now: () => 1000);
    await store.apply(
      Change(before: const [], after: [_ride([_leg(0, 'l', 'o', 'a', 'c')], id: 'edit', date: '2020-05-01'), _ride([_leg(0, 'l', 'o', 'd', 'e')], id: 'other', date: '2020-05-01')]),
    );
    final container = ProviderContainer(
      overrides: [
        networkProvider.overrideWithValue(network),
        todayProvider.overrideWithValue('2026-12-19'),
        recordQueriesProvider.overrideWithValue(RecordQueries(db)),
        visitNamesProvider.overrideWithValue((visits) async => [for (final visit in visits) visit.label]),
      ],
    );
    addTearDown(container.dispose);
    const edit = RideId('edit');
    final subs = [
      container.listen(stationMarksProvider, (_, _) {}),
      container.listen(stationMarksExcludingProvider(edit), (_, _) {}),
    ];
    addTearDown(() => [for (final sub in subs) sub.close()]);
    await container.read(riddenNodesProvider.future);
    await container.read(alightedNodesProvider.future);
    await container.read(riddenNodesExcludingProvider(edit).future);
    await container.read(alightedNodesExcludingProvider(edit).future);
    await container.read(visitsProvider.future);
    // 이 작은 선로망은 역 묶음이 없어 노드 단위로 본다
    final all = container.read(stationMarksProvider);
    final editing = container.read(stationMarksExcludingProvider(edit));
    expect(all.steppedNodes, {'a', 'c', 'd', 'e'});
    expect(all.passedNodes, {'b'});
    expect(editing.steppedNodes, {'d', 'e'});
    expect(editing.passedNodes, isEmpty);
  });

  // 날짜만 고치면 구간의 노선이 옛 노선으로 남아, 그 노선의 「기록 모두 삭제」가 이관된 노선의 기록을 지우던 것
  testWidgets('이관 경계를 넘게 날짜만 고치면 그날 노선으로 저장되고, 다른 노선의 전체 삭제가 이 기록을 지우지 않는다', skip: noPack != null, (tester) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const isaribi = 'l_donan_isaribi_railway_line', esashi = 'l_esashi_line';
    final rig = (await tester.runAsync(RealPack.open))!;
    final ride = Ride(
      rideId: const RideId('handed'),
      legs: const [
        RideLeg(
          seq: 0,
          lineId: LineId(isaribi),
          routeId: RouteId('r_donan_isaribi_railway_line'),
          fromNode: NodeId('n_kikonai'),
          toNode: NodeId('n_goryokaku'),
          lineLabel: '도난 이사리비 철도선',
          fromLabel: '기코나이',
          toLabel: '고료카쿠',
        ),
      ],
      dateInput: '2026-12-20',
      datasetVersion: rig.session.pack.edition,
      createdAt: 1,
      updatedAt: 1,
      deviceId: 'd',
    );
    await tester.runAsync(() => rig.session.records.apply(Change(before: const [], after: [ride])));
    final container = rig.container();
    Future<void> settle() async {
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
        await tester.pump(const Duration(milliseconds: 40));
      }
    }

    Future<String> on(String line) async =>
        [for (final id in (await tester.runAsync(() => container.read(recordQueriesProvider).watchRideIdsForLine(line).first))!) id.value].join(',');
    expect((await on(isaribi), await on(esashi)), ('handed', ''));

    final router = GoRouter(initialLocation: '/edit', routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => const Scaffold(body: Text('처음')),
        routes: [GoRoute(path: 'edit', builder: (context, state) => const RecordEditScreen(rideId: 'handed'))],
      ),
    ]);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: TranslationProvider(child: MaterialApp.router(theme: appTheme(Brightness.light), routerConfig: router)),
    ));
    await settle();
    final t = AppLocale.ko.buildSync();
    await tester.enterText(find.widgetWithText(TextField, '2026-12-20'), '2016-03-25');
    await tester.pump();
    await tester.tap(find.text(t.editRide.save));
    await settle();
    expect(find.text('처음'), findsOneWidget);

    final saved = (await tester.runAsync(() => rig.session.records.ride(const RideId('handed'))))!;
    expect((saved.dateInput, saved.legs.single.lineId.value, saved.legs.single.routeId.value), ('2016-03-25', esashi, 'r_esashi_line'));
    expect(saved.legs.single.lineLabel, rig.book.on('2016-03-25').lines[esashi]);
    expect((await on(isaribi), await on(esashi)), ('', 'handed'));

    Future<bool> alive() async => await tester.runAsync(() => rig.session.records.ride(const RideId('handed'))) != null;
    Future<void> clear(String line) =>
        tester.runAsync(() async => container.read(sectionCommandsProvider).turnOff(line, const <DiagramSection>[], whole: true));
    await clear(isaribi);
    expect(await on(esashi), 'handed');
    expect(await alive(), isTrue);

    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(rig.close);
  });

  testWidgets('구간 카드는 목록 한 줄과 같은 꼴이고, 누를 수 있으면 오른쪽 화살표가 있다', (tester) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(_ride([_leg(0, 'l', 'o', 'a', 'c')])));
    await tester.pumpAndSettle();
    final t = AppLocale.ko.buildSync();
    expect(find.byIcon(Icons.chevron_right), findsOneWidget);
    expect(find.textContaining('노선 엘'), findsOneWidget);
    expect(find.textContaining('2.0'), findsOneWidget);
    expect(find.text(t.editRide.changed), findsNothing);
    expect(find.text(t.editRide.reset), findsNothing);
    expect(find.bySemanticsLabel(RegExp('가 승차, 나 하차')), findsOneWidget);
    // 승하차 스위치를 끄면 카드의 점과 읽기가 바로 따라온다
    await tester.tap(find.text(t.editRide.fromAlighted));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp('가 통과, 나 하차')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  // 저장된 이름표는 적을 때의 언어다. 영어로 바꾸면 카드만 「시나가와 → 이케부쿠로」로 남았다 (v1.0.4 시뮬레이터 시험 2026-12-21)
  testWidgets('구간 카드의 두 끝 역은 지금 언어의 그날 이름이고, 이름이 없으면 저장된 이름표다', (tester) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    LocaleSettings.setLocaleSync(AppLocale.en);
    addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
    final asked = <DraftEndsKey>[];
    final ride = _ride([_leg(0, 'l', 'o', 'a', 'c', fromLabel: '시나가와', toLabel: '이케부쿠로')], date: '2020-05-01');
    await tester.pumpWidget(
      _app(ride, locale: AppLocale.en, ends: (key) async {
        asked.add(key);
        return (from: 'Shinagawa', to: null);
      }),
    );
    await tester.pumpAndSettle();
    expect(asked.map((key) => (key.dateInput, key.from.node, key.from.routeId, key.to.node, key.to.lineId)).toSet(), {('2020-05-01', 'a', 'o', 'c', 'l')});
    expect(find.textContaining('Shinagawa'), findsOneWidget);
    expect(find.textContaining('시나가와'), findsNothing);
    // 이름이 없는 끝은 저장된 이름표 그대로다
    expect(find.textContaining('이케부쿠로'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Shinagawa')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('판에 없는 운행 계통 기록은 카드가 잠기고 까닭을 적는다. 계통 없이 여러 노선에 걸친 기록은 노선부터 다시 고른다', (tester) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = AppLocale.ko.buildSync();
    // 한 노선 안의 운행 계통 기록은 역 선택기로 고친다
    await tester.pumpWidget(_app(_ride([_leg(0, 'l', 'o', 'a', 'c')], service: const ServiceId('s'), id: 'r0')));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.chevron_right), findsOneWidget);
    expect(find.text(t.editRide.serviceLocked), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(_app(_ride([_leg(0, 'l', 'o', 'a', 'e'), _leg(1, 'k', 'k1', 'e', 'f')], service: const ServiceId('s'))));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.chevron_right), findsNothing);
    expect(find.text(t.editRide.serviceLocked), findsNothing);
    expect(find.text(t.editRide.multiLineLocked), findsOneWidget);
    // 판에 없는 계통의 ID는 보이지 않고, 달린 노선을 적는다
    expect(find.textContaining('노선 엘 → 노선 케이'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(_app(_ride([_leg(0, 'l', 'o', 'a', 'e'), _leg(1, 'k', 'k1', 'e', 'f')], id: 'r2')));
    await tester.pumpAndSettle();
    // 애칭 열차를 뗀 기록이 이렇게 남는다. 잠그지 않는다
    expect(find.byIcon(Icons.chevron_right), findsOneWidget);
    expect(find.text(t.editRide.multiLineLocked), findsNothing);
    // 여러 노선은 「A → B」로 적는다
    expect(find.textContaining('노선 엘 → 노선 케이'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('경로를 물을 구간이 여럿이면 구간 번호가 0부터 이어지지 않아도 제 이름으로 묻는다', (tester) async {
    LocaleSettings.setLocaleSync(AppLocale.ko);
    final ride = _ride([_leg(3, 'm', 'z', 'p', 'q', fromLabel: '피', toLabel: '큐'), _leg(7, 'm', 'z', 'q', 'r', fromLabel: '큐', toLabel: '아르')], date: '2020-05-05');
    // 이름을 읽기 전에는 저장된 이름표, 읽은 뒤에는 같은 차례의 이름이다
    for (final (labels, wanted) in const [
      (null, ['노선 m · 피 → 큐', '노선 m · 큐 → 아르']),
      ([(line: '순환선', from: '새 피', to: '새 큐'), (line: '순환선', from: '새 큐', to: '새 아르')], ['순환선 · 새 피 → 새 큐', '순환선 · 새 큐 → 새 아르']),
    ]) {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(_app(ride, labels: labels));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text(AppLocale.ko.buildSync().session.chooseDirection, skipOffstage: false), findsNWidgets(2));
      for (final name in wanted) {
        expect(find.text(name, skipOffstage: false), findsOneWidget);
      }
    }
  });

  testWidgets('고른 경로 답은 체크 표시뿐 아니라 선택됨으로도 읽힌다', (tester) async {
    LocaleSettings.setLocaleSync(AppLocale.ko);
    final t = AppLocale.ko.buildSync();
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_app(_ride([_leg(0, 'm', 'z', 'p', 'q')], date: '2020-05-05')));
    await tester.pumpAndSettle();
    final unknown = find.widgetWithText(ListTile, t.session.dontKnow);
    bool selected() => tester.getSemantics(find.bySemanticsLabel(t.session.dontKnow)).getSemanticsData().flagsCollection.isSelected.toBoolOrNull() ?? false;
    await tester.ensureVisible(unknown);
    expect(selected(), isFalse);
    await tester.tap(unknown);
    await tester.pumpAndSettle();
    expect(selected(), isTrue);
    handle.dispose();
  });

  // 선택기가 그날의 선로를 두고 답한 선형이 날짜를 또 바꾼 뒤에도 남아, 그날 없는 선형으로 저장되던 것
  for (final (name, typed, wanted) in const [
    ('날짜를 그대로 두면 답한 선형이 남는다', null, ('2015-01-01', true)),
    ('날짜를 또 바꾸면 답한 선형을 지우고 저장한다', '2021-05-05', (null, false)),
    ('바꿨다가 그날로 되돌리면 답한 선형이 남는다', '2020-05-01', ('2015-01-01', true)),
  ]) {
    testWidgets('선택기로 고친 구간: $name', (tester) async {
      LocaleSettings.setLocaleSync(AppLocale.ko);
      tester.view.physicalSize = const Size(390, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final t = AppLocale.ko.buildSync().editRide;
      final dir = Directory.systemTemp.createTempSync('record-edit');
      final db = UserDb(openDirect(File('${dir.path}/user.sqlite')));
      addTearDown(() => dir.deleteSync(recursive: true));
      final ride = _ride([_leg(0, 'l', 'o', 'a', 'c')], date: '2019-01-01');
      final store = RecordStore(db, interpreter: RideInterpreter(_network()), now: () => 5000);
      await tester.runAsync(() => store.apply(Change(before: const [], after: [ride])));
      await tester.pumpWidget(_app(ride, store: store));
      await tester.pumpAndSettle();
      final navigator = tester.state<NavigatorState>(find.byType(Navigator).last);
      await tester.tap(find.textContaining('노선 엘'));
      final picked = _leg(0, 'l', 'o', 'b', 'd');
      navigator.pop(DraftReady(
        legs: [
          RideLeg(
            seq: 0,
            lineId: picked.lineId,
            routeId: picked.routeId,
            fromNode: picked.fromNode,
            toNode: picked.toNode,
            lineLabel: picked.lineLabel,
            fromLabel: picked.fromLabel,
            toLabel: picked.toLabel,
            resolveAsOf: '2015-01-01',
            resolveUnknown: true,
          ),
        ],
        fromAlighted: true,
        toAlighted: true,
        dateInput: '2020-05-01',
        meters: 2000,
        kmEstimated: false,
      ));
      await tester.pumpAndSettle();
      if (typed != null) {
        final field = find.widgetWithText(TextField, t.date);
        await tester.enterText(field, '2021-05-05');
        await tester.pumpAndSettle();
        await tester.enterText(field, typed);
        await tester.pumpAndSettle();
      }
      await tester.tap(find.widgetWithText(TextButton, t.save));
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
        await tester.pump(const Duration(milliseconds: 40));
      }
      final saved = (await tester.runAsync(() => store.ride(ride.rideId)))!;
      expect((saved.dateInput, saved.legs.single.fromNode.value), (typed ?? '2020-05-01', 'b'));
      expect((saved.legs.single.resolveAsOf, saved.legs.single.resolveUnknown), wanted);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
      await tester.runAsync(db.close);
    });
  }

  group('이어 탄 기록의 하위 (DESIGN §6.1)', () {
    Ride member(int seq, String line, String route, String from, String to, {String? date = '2020-05-01'}) => Ride(
          rideId: RideId('m$seq'),
          legs: [_leg(0, line, route, from, to)],
          datasetVersion: 'x',
          createdAt: 1,
          updatedAt: 1,
          deviceId: 'd',
          dateInput: date,
          journeyId: const RideId('m0'),
          journeySeq: seq,
        );
    final members = [member(0, 'l', 'o', 'a', 'c'), member(1, 'l', 'o', 'c', 'e'), member(2, 'k', 'k1', 'e', 'f')];
    TextField dateOf(WidgetTester tester, Translations t) => tester.widget(find.widgetWithText(TextField, t.editRide.date));

    for (final locale in AppLocale.values) {
      testWidgets('머리 「i/n」·전체 수정, 날짜 읽기 전용: 좁은 폭·큰 글자에서 넘치지 않는다 (${locale.languageCode})', (tester) async {
        tester.view.physicalSize = const Size(320, 1800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        LocaleSettings.setLocaleSync(locale);
        addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
        final t = locale.buildSync();
        await tester.pumpWidget(_app(members[1], members: members, locale: locale, scale: maxTextScale));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text(t.editRide.journeyHeader(i: 2, n: 3)), findsOneWidget);
        expect(find.text(t.editRide.journeyLocked), findsOneWidget);
        expect(dateOf(tester, t).readOnly, isTrue);
        expect(find.byIcon(Icons.calendar_today_outlined), findsNothing);
        expect(find.text(t.editRide.journeyDate), findsOneWidget);
      });
    }

    testWidgets('가운데 하위의 구간 카드는 까닭만 알린다. 첫·끝 하위는 잠긴 글이 없다', (tester) async {
      tester.view.physicalSize = const Size(390, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final t = AppLocale.ko.buildSync();
      await tester.pumpWidget(_app(members[1], members: members));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('노선 엘'));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.byType(RecordEditScreen), findsOneWidget, reason: '선택기를 열지 않는다');
      for (final i in [0, 2]) {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(_app(members[i], members: members));
        await tester.pumpAndSettle();
        expect(find.text(t.editRide.journeyLocked), findsNothing, reason: '$i');
        expect(find.byIcon(Icons.chevron_right), findsWidgets);
      }
    });

    testWidgets('가운데 기록을 지운 자리는 환승이 아니다: 환승의 갈래를 적지 않고 승하차를 잠그지 않는다', (tester) async {
      tester.view.physicalSize = const Size(390, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final t = AppLocale.ko.buildSync();
      await tester.pumpWidget(_app(members[0], members: [members[0], members[2]]));
      await tester.pumpAndSettle();
      final words = t.transferKind;
      for (final word in [words.direct, words.indirect, words.walk]) {
        expect(find.text(word), findsNothing);
      }
      expect(tester.widget<SwitchListTile>(find.widgetWithText(SwitchListTile, t.editRide.toAlighted)).onChanged, isNotNull);
    });

    // 선택기의 결과를 흉내 낸다. 선택기 자체는 실제 판으로 flows_test가 본다
    Future<void> pick(WidgetTester tester, List<RideLeg> legs, {String? date = '2020-05-01'}) async {
      final navigator = tester.state<NavigatorState>(find.byType(Navigator).last);
      await tester.tap(find.textContaining('노선 엘'));
      navigator.pop(DraftReady(legs: legs, fromAlighted: true, toAlighted: true, dateInput: date, meters: 1000, kmEstimated: false));
      await tester.pumpAndSettle();
    }

    for (final locale in AppLocale.values) {
      testWidgets('첫·끝 하위는 바깥 끝만 바뀐다: 안쪽 끝이나 날짜가 바뀐 결과는 까닭을 알리고 받지 않는다 (${locale.languageCode})', (tester) async {
        LocaleSettings.setLocaleSync(locale);
        addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
        final t = locale.buildSync().editRide;
        await tester.pumpWidget(_app(members[0], members: members, locale: locale));
        await tester.pumpAndSettle();
        // 첫 하위(a→c): 안쪽 끝은 도착 c다
        await pick(tester, [_leg(0, 'l', 'o', 'a', 'd')]);
        expect(findShown(t.journeyInnerEnd), findsOneWidget);
        expect(find.text(t.reset), findsNothing);
        ScaffoldMessenger.of(tester.element(find.byType(RecordEditScreen))).removeCurrentSnackBar();
        await tester.pumpAndSettle();
        // 날짜 칸 아래에도 같은 안내가 늘 있어, 알림이 하나 더 뜬다
        await pick(tester, [_leg(0, 'l', 'o', 'b', 'c')], date: '2021-05-05');
        expect(findShown(t.journeyDate), findsNWidgets(2));
        expect(find.text(t.reset), findsNothing);
        ScaffoldMessenger.of(tester.element(find.byType(RecordEditScreen))).removeCurrentSnackBar();
        await tester.pumpAndSettle();
        // 바깥 끝(출발)만 바뀌면 받는다
        await pick(tester, [_leg(0, 'l', 'o', 'b', 'c')]);
        expect(findShown(t.journeyInnerEnd), findsNothing);
        expect(find.text(t.reset), findsOneWidget);
      });
    }

    testWidgets('전체 수정은 이 화면과 바꿔 열고(뒤에 낡은 화면이 남지 않음), 고친 값이 있으면 막힌다', (tester) async {
      tester.view.physicalSize = const Size(390, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final t = AppLocale.ko.buildSync();
      await tester.pumpWidget(_app(members[0], members: members));
      await tester.pumpAndSettle();
      final open = find.byKey(const ValueKey('edit-journey-open'));
      final note = find.widgetWithText(TextField, t.editRide.note);
      await tester.enterText(note, '메모');
      await tester.pumpAndSettle();
      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(find.byType(RecordEditScreen), findsOneWidget);
      await tester.enterText(note, '');
      await tester.pumpAndSettle();
      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(find.text('전체 m0'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('처음'), findsOneWidget);
    });

    testWidgets('홀로 남은 묶음 기록은 보통 기록이다: 머리가 없고 날짜를 고칠 수 있다', (tester) async {
      tester.view.physicalSize = const Size(390, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final t = AppLocale.ko.buildSync();
      await tester.pumpWidget(_app(members[1], members: [members[1]]));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('edit-journey-open')), findsNothing);
      expect(dateOf(tester, t).readOnly, isFalse);
    });
  });

  testWidgets('노선을 찾지 못한 기록은 확인 필요로 보이고 누를 수 있다', (tester) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = AppLocale.ko.buildSync();
    await tester.pumpWidget(_app(_ride([_leg(0, unmatchedRef, unmatchedRef, unmatchedRef, unmatchedRef, fromLabel: '赤', toLabel: '青')])));
    await tester.pumpAndSettle();
    expect(find.text(t.editRide.needsCheck), findsOneWidget);
    expect(find.byIcon(Icons.chevron_right), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('그날 탈 수 없는 날짜를 적으면 카드가 빨갛게 알리고, 저장을 누르면 까닭을 띄우고 적은 날짜는 남는다', (tester) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = AppLocale.ko.buildSync();
    await tester.pumpWidget(_app(_ride([_leg(0, 'l', 'o', 'a', 'c')])));
    await tester.pumpAndSettle();
    expect(find.text(t.editRide.unridableHere), findsNothing);
    await tester.enterText(find.widgetWithText(TextField, t.editRide.date), '1990-06-01');
    await tester.pumpAndSettle();
    expect(find.text(t.editRide.unridableHere), findsOneWidget);
    expect(find.byIcon(Icons.error_outline), findsOneWidget);
    final save = tester.widget<TextButton>(find.widgetWithText(TextButton, t.editRide.save));
    expect(save.onPressed, isNotNull);
    await tester.tap(find.widgetWithText(TextButton, t.editRide.save));
    await tester.pumpAndSettle();
    expect(find.text(t.session.unridableTitle), findsOneWidget);
    await tester.tap(find.text(t.session.unridableOk));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.widgetWithText(TextField, t.editRide.date)).controller?.text, '1990-06-01');
    // 탈 수 있는 날로 고치면 빨간 카드가 사라진다
    await tester.enterText(find.widgetWithText(TextField, t.editRide.date), '2010');
    await tester.pumpAndSettle();
    expect(find.text(t.editRide.unridableHere), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('고친 것이 있으면 닫기 전에 묻고, 계속 수정하면 남고 나가면 닫힌다', (tester) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = AppLocale.ko.buildSync();
    await tester.pumpWidget(_app(_ride([_leg(0, 'l', 'o', 'a', 'c')])));
    await tester.pumpAndSettle();
    // 고친 것이 없으면 묻지 않고 닫힌다
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(RecordEditScreen), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(_app(_ride([_leg(0, 'l', 'o', 'a', 'c')])));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, t.editRide.note), '메모');
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text(t.editRide.discardTitle), findsOneWidget);
    await tester.tap(find.text(t.editRide.keepEditing));
    await tester.pumpAndSettle();
    expect(find.byType(RecordEditScreen), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.editRide.discard));
    await tester.pumpAndSettle();
    expect(find.byType(RecordEditScreen), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final locale in AppLocale.values) {
    testWidgets('좁은 폭·큰 글자에서도 구간 카드가 넘치지 않는다 (${locale.languageCode})', (tester) async {
      tester.view.physicalSize = const Size(320, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      LocaleSettings.setLocaleSync(locale);
      addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
      final long = [
        _leg(0, 'l', 'o', 'a', 'e', fromLabel: '아주 긴 이름의 출발역 히가시나카노', toLabel: '아주 긴 이름의 도착역 니시후나바시'),
      ];
      await tester.pumpWidget(_app(_ride(long), locale: locale, scale: maxTextScale));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(_app(_ride([_leg(0, 'l', 'o', 'a', 'e'), _leg(1, 'k', 'k1', 'e', 'f')], service: const ServiceId('s'), id: 'r3'), locale: locale, scale: maxTextScale));
      await tester.pumpAndSettle();
      expect(find.text(locale.buildSync().editRide.multiLineLocked), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
