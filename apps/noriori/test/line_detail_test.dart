import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori/app/date_text.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/widgets/text_rules.dart';
import 'package:noriori/app/file_share.dart';
import 'package:noriori/features/data/controller/export_controller.dart';
import 'package:noriori/features/data/controller/news_controller.dart';
import 'package:noriori/features/record/controller/journey_controller.dart';
import 'package:noriori/features/record/controller/line_detail_controller.dart';
import 'package:noriori/features/record/controller/line_search_controller.dart';
import 'package:noriori/features/record/controller/record_list_controller.dart';
import 'package:noriori/features/record/controller/record_session_controller.dart';
import 'package:noriori/features/record/controller/service_session_controller.dart';
import 'package:noriori/features/record/ui/complete_card.dart';
import 'package:noriori/app/widgets/pills.dart';
import 'package:noriori/features/record/ui/line_detail_screen.dart';
import 'package:noriori/features/record/ui/line_stem.dart';
import 'package:noriori/features/record/ui/service_session_screen.dart';
import 'package:noriori/features/data/controller/deleted_controller.dart';
import 'package:noriori/features/data/ui/deleted_screen.dart';
import 'package:noriori/features/record/controller/trip_controller.dart';
import 'package:noriori/features/stats/controller/remaining_controller.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import 'shown_id.dart';
import 'shown_text.dart';
import 'wait_until.dart';

// 실제 판으로 구간 끄기와 노선 상세를 돈다. 팩은 tools/sync_pack.sh로 넣는다.
final _skip = File('assets/pack/manifest.json').existsSync() ? null : '팩이 없다';

final class _FileAssets implements PackAssets {
  @override
  Future<String> manifestText() => File('assets/pack/manifest.json').readAsString();

  @override
  Future<String?> signatureText() async => null;

  @override
  Future<Uint8List> fileBytes(String name) => File('assets/pack/$name').readAsBytes();
}

final class _Rig {
  _Rig(this.session, this.network, this.books);

  final AppSession session;
  final Network network;

  /// 언어마다 노선·역 이름이 다르다. 전수 화면 점검은 세 언어로 돈다
  final Map<AppLocale, NameBook> books;
  NameBook get names => books[AppLocale.ko]!;

  Future<List<Ride>> rides() => session.records.allRides();

  String line(String name) => names.lines.entries.firstWhere((e) => e.value == name).key;

  /// [net]을 주면 그 선로망을 쓴다. 판 데이터에 없는 운행 계통 판을 시험할 때다.
  ProviderContainer container({FileShare? share, Network? net, AppLocale locale = AppLocale.ko}) => ProviderContainer(
        overrides: [
          if (share != null) fileShareProvider.overrideWithValue(share),
          sessionProvider.overrideWithValue(session),
          networkProvider.overrideWithValue(net ?? network),
          nameBookProvider.overrideWithValue(books[locale]!),
          if (locale != AppLocale.ko)
            packReaderProvider.overrideWithValue(PackReader(session.db, languages: nameLanguages(locale))),
          editionProvider.overrideWithValue(session.pack.edition),
          todayProvider.overrideWithValue('2026-11-02'),
        ],
      );

  /// 노선의 표시 역 [a]번째에서 [b]번째까지 탄 기록.
  Ride ride(String id, String lineId, int a, int b, {String? date}) {
    final route = network.routesOfLine(lineId).firstWhere((r) => network.routes[r]!.role == 'main');
    final shown = network.stops(route).where((s) => network.isShown(s.node)).toList();
    return Ride(
      rideId: RideId(id),
      legs: [
        RideLeg(
          seq: 0,
          lineId: LineId(lineId),
          routeId: RouteId(route),
          fromNode: NodeId(shown[a].node),
          toNode: NodeId(shown[b].node),
          lineLabel: '노선',
          fromLabel: '가',
          toLabel: '나',
        ),
      ],
      datasetVersion: session.pack.edition,
      createdAt: 1000,
      updatedAt: 1000,
      deviceId: 'd',
      dateInput: date,
      note: '메모',
    );
  }
}

Future<_Rig> _open() async {
  final dir = Directory.systemTemp.createTempSync('line');
  Network? network;
  Map<AppLocale, NameBook>? books;
  final outcome = await ColdStart(
    paths: StorePaths(dir),
    assets: _FileAssets(),
    appBuild: 16,
    connect: openDirect,
    interpreter: (db) async {
      network = Network(await NetworkReader(db).read());
      books = {
        for (final locale in AppLocale.values) locale: await PackReader(db, languages: nameLanguages(locale)).nameBook(),
      };
      return RideInterpreter(network!);
    },
    now: () => DateTime.now().millisecondsSinceEpoch,
  ).run();
  return _Rig((outcome as StartReady).session, network!, books!);
}

Widget _app(ProviderContainer container, String lineId, {AppLocale locale = AppLocale.ko}) => TranslationProvider(
      child: UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: appTheme(Brightness.light),
          locale: Locale(locale.languageCode),
          supportedLocales: AppLocaleUtils.supportedLocales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          routerConfig: GoRouter(
            routes: [
              GoRoute(path: '/', builder: (context, state) => LineDetailScreen(lineId: lineId)),
            ],
          ),
        ),
      ),
    );

Future<void> _frames(WidgetTester tester, [int count = 20]) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

RideDerived interpreter(Network network, List<RideLeg> legs) => RideInterpreter(network).ride(
      Ride(
        rideId: const RideId('p'),
        legs: legs,
        datasetVersion: '',
        createdAt: 0,
        updatedAt: 0,
        deviceId: '',
      ),
    );

final class _FakeShare implements FileShare {
  String name = '';
  Uint8List bytes = Uint8List(0);

  @override
  Future<void> share(String name, Uint8List bytes) async {
    this.name = name;
    this.bytes = bytes;
  }

  @override
  Future<void> shareFiles(List<File> files) async => name = files.map((f) => f.path).join(',');
}

final class _NoFolder implements BackupFolder {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Rig rig;

  setUpAll(() async {
    if (_skip == null) rig = await _open();
  });

  test('세 언어 모두 문구를 동기로 읽어 앱이 시작된다', () {
    // main()이 runApp 전에 부른다. 지연 로딩이면 여기서 죽어 첫 화면이 나오지 않는다
    addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
    LocaleSettings.setLocaleSync(AppLocale.en);
    expect(t.tabs.map, 'Map');
    expect(t.session.stops(n: 1), '1 station');
    expect(t.session.stops(n: 2), '2 stations');
    expect(t.importing.broken(n: 1, count: '1'), '1 row unreadable');
    expect(dateText(t, '2026-11-02'), 'Nov 2, 2026');
    expect(dateText(t, '2026-11-XX'), 'Nov 2026');
    LocaleSettings.setLocaleSync(AppLocale.ja);
    expect(t.tabs.map, '地図');
    expect(dateText(t, '2026-11-02'), '2026.11.2');
    expect(t.prefNames.length, 47);
    expect(nameLanguages(AppLocale.en), PackReader.englishFirst);
    expect(nameLanguages(AppLocale.ja).first, 'ja');
  });

  test('기기 언어가 셋 중 하나가 아니면 영어다', () {
    expect(deviceLanguage('ko'), AppLocale.ko);
    expect(deviceLanguage('ja'), AppLocale.ja);
    expect(deviceLanguage('fr'), AppLocale.en);
  });

  test('실제 판의 무작위 기록을 잘라도 조각이 같은 경로와 날짜로 펼쳐진다', skip: _skip, () {
    final random = math.Random(11);
    final network = rig.network;
    final interpreter = RideInterpreter(network);
    final routes = [
      for (final route in network.routes.values)
        if (network.stops(route.id).where((s) => network.isShown(s.node)).length >= 4) route,
    ];
    var ok = 0;
    var skipped = 0;
    final blocked = <String, int>{};
    for (var i = 0; i < 4000; i++) {
      final route = routes[random.nextInt(routes.length)];
      final stops = network.stops(route.id).where((s) => network.isShown(s.node)).toList();
      final picks = [random.nextInt(stops.length), random.nextInt(stops.length)]..sort();
      if (picks[0] == picks[1]) {
        skipped++;
        continue;
      }
      final ride = Ride(
        rideId: RideId('r$i'),
        legs: [
          RideLeg(
            seq: 0,
            lineId: LineId(route.lineId),
            routeId: RouteId(route.id),
            fromNode: NodeId(stops[picks[0]].node),
            toNode: NodeId(stops[picks[1]].node),
            direction: route.closed ? (random.nextBool() ? seqUp : seqDown) : null,
            lineLabel: 'l',
            fromLabel: 'a',
            toLabel: 'b',
          ),
        ],
        datasetVersion: 'v',
        createdAt: 1,
        updatedAt: 1,
        deviceId: 'd',
        dateInput: random.nextBool() ? '2024-05-05' : null,
      );
      final derived = interpreter.ride(ride);
      if (derived.status != ResolveStatus.ok || derived.edges.length < 3) {
        skipped++;
        continue;
      }
      final hit = derived.edges[random.nextInt(derived.edges.length)];
      var next = 0;
      final outcome = cutSection(
        ride,
        network,
        offUnits: {hit.unitOn},
        carryover: true,
        nameOf: (node) => node,
        newId: () => 'n${next++}',
        now: 5,
      );
      switch (outcome) {
        case CutMissed():
          skipped++;
        case CutBlocked(:final reason):
          blocked[reason.name] = (blocked[reason.name] ?? 0) + 1;
        case CutDone(:final after):
          final all = <int>[];
          for (final piece in after) {
            all.addAll(interpreter.ride(piece).edges.map((e) => e.edge));
          }
          expect(all..sort(), [for (final e in derived.edges) e.edge]..sort());
          ok++;
      }
    }
    // ignore: avoid_print
    print('구간 끄기: 일치 $ok, 막힘 $blocked, 건너뜀 $skipped');
    expect(blocked[CutBlock.changesPath.name] ?? 0, 0);
    expect(ok, greaterThan(1500));
  });

  test('날짜 없는 中央本線 上諏訪→勝川은 어느 구간을 꺼도 같은 선형으로 남는다', skip: _skip, () {
    // みどり湖 쪽(1983~)이 田立 새 선형을 정한다. 그쪽을 끄면 남은 조각이 옛 田立 선형도 묻는다 (판 2026-11-11.5)
    final network = rig.network;
    final interpreter = RideInterpreter(network);
    const ride = Ride(
      rideId: RideId('chuo'),
      legs: [
        RideLeg(
          seq: 0,
          lineId: LineId('l_chuo_main_line'),
          routeId: RouteId('r_chuo_main_line'),
          fromNode: NodeId('n_kami_suwa'),
          toNode: NodeId('n_kachigawa'),
          lineLabel: 'l',
          fromLabel: 'a',
          toLabel: 'b',
        ),
      ],
      datasetVersion: 'v',
      createdAt: 1,
      updatedAt: 1,
      deviceId: 'd',
    );
    final derived = interpreter.ride(ride);
    final want = [for (final e in derived.edges) e.edge]..sort();
    expect(want.length, 37);
    for (final hit in derived.edges) {
      var next = 0;
      final outcome = cutSection(
        ride,
        network,
        offUnits: {hit.unitOn},
        carryover: true,
        nameOf: (node) => node,
        newId: () => 'n${next++}',
        now: 5,
      );
      expect(outcome, isA<CutDone>(), reason: '${hit.edge}');
      final all = <int>[
        for (final piece in (outcome as CutDone).after) ...interpreter.ride(piece).edges.map((e) => e.edge),
      ];
      expect(all..sort(), want);
    }
  });

  test('한 방향만 서는 역에서 끊어야 하면 구간 끄기를 하지 않고 그 이유를 따로 낸다', skip: _skip, () {
    // 士幌線 黒石平(하행만)·電力所前(상행만, 1963–1987). 清水谷→十勝三股 기록에서 둘 사이를 끄면 電力所前에서 상행으로 타는 조각이 생긴다
    final network = rig.network;
    final interpreter = RideInterpreter(network);
    const ride = Ride(
      rideId: RideId('shihoro'),
      legs: [
        RideLeg(
          seq: 0,
          lineId: LineId('l_shihoro_line'),
          routeId: RouteId('r_shihoro_line'),
          fromNode: NodeId('n_shimizudani'),
          toNode: NodeId('n_tokachi_mitsumata'),
          lineLabel: 'l',
          fromLabel: 'a',
          toLabel: 'b',
        ),
      ],
      datasetVersion: 'v',
      createdAt: 1,
      updatedAt: 1,
      deviceId: 'd',
    );
    final derived = interpreter.ride(ride);
    expect(derived.status, ResolveStatus.ok);
    final expansion = interpreter.expansions(ride).single;
    final at = expansion.nodes.indexOf('n_kuroishidaira');
    expect(expansion.nodes[at + 1], 'n_denryokushomae');
    final edge = int.parse(expansion.edges[at].substring(2));
    final hit = derived.edges.firstWhere((e) => e.edge == edge);
    var next = 0;
    final outcome = cutSection(
      ride,
      network,
      offUnits: {hit.unitOn},
      carryover: true,
      nameOf: (node) => node,
      newId: () => 'n${next++}',
      now: 5,
    );
    expect(outcome, isA<CutBlocked>());
    expect((outcome as CutBlocked).reason, CutBlock.noStop);
  });

  test('모든 노선의 노선도가 표시 역 사이 구간을 빠짐없이 만든다', skip: _skip, () {
    final network = rig.network;
    var empty = 0;
    var lost = 0;
    final lostNames = <String>[];
    for (final lineId in {for (final route in network.routes.values) route.lineId}) {
      final diagram = lineDiagram(network, lineId, hits: const {}, today: '2026-11-02');
      final drawn = {
        for (final route in diagram.routes)
          for (final section in route.sections) ...section.edges,
      };
      for (final route in diagram.routes) {
        if (route.sections.every((s) => s.edges.isEmpty)) empty++;
        expect(route.sections.length, route.stops.length - 1);
        for (final hop in network.hops(route.routeId)) {
          if (!drawn.contains(hop.edge)) {
            lost++;
            if (lost <= 12) lostNames.add('$lineId/${route.routeId}/${hop.edge}');
          }
        }
      }
    }
    // ignore: avoid_print
    print('노선도: 빈 계통 $empty, 그리지 못한 구간 $lost $lostNames');
    expect(empty, 0);
  });

  test('연도나 연대만 아는 날짜도 운행 계통은 질문 없이 펼쳐진다', skip: _skip, () {
    final network = rig.network;
    final splitter = ServiceSplitter(network);
    final interpreter = RideInterpreter(network);
    final asked = <String>{};
    var tried = 0;
    for (final raw in const ['197X-XX-XX', '198X-XX-XX', '199X-XX-XX', '200X-XX-XX', '201X-XX-XX', '1990-XX-XX', '2005-XX-XX', '2015-XX-XX']) {
      final date = DateSpan.parse(raw);
      for (final service in network.data.services) {
        final stops = splitter.stops(service, date);
        for (var a = 0; a < stops.length; a += 3) {
          for (var b = 0; b < stops.length; b += 4) {
            if (stops[a].node == stops[b].node) continue;
            for (final up in service.closed ? const [true, false] : const [true]) {
              final legs = splitter.legs(service, stops, stops[a], stops[b],
                  date: date, up: up, lineName: (id) => id, nodeName: (node) => node);
              if (legs == null) continue;
              tried++;
              for (final expansion in interpreter.expansions(Ride(
                rideId: const RideId('s'),
                legs: legs,
                datasetVersion: 'v',
                createdAt: 1,
                updatedAt: 1,
                deviceId: 'd',
                dateInput: raw,
              ))) {
                if (expansion.status == ResolveStatus.needsInput) asked.add('$raw ${service.id} ${expansion.reason}');
              }
            }
          }
        }
      }
    }
    // ignore: avoid_print
    print('운행 계통 날짜 범위: $tried조합, 질문 필요 ${asked.length} ${asked.take(10)}');
    expect(asked, isEmpty, reason: '이설 질문이 필요해지면 저장 화면에 답을 넣어야 한다');
  });

  test('운행 계통은 어느 두 역을 골라도 공식 구간으로 나뉘어 펼쳐진다', skip: _skip, timeout: const Timeout(Duration(minutes: 15)), () {
    final network = rig.network;
    final splitter = ServiceSplitter(network);
    final interpreter = RideInterpreter(network);
    final bad = <String>[];
    final sided = <(String, String)>{};
    var ok = 0;
    var asked = 0;
    for (final service in network.data.services) {
      final stops = splitter.stops(service, null);
      // 羽衣線(鳳~東羽衣)처럼 두 역뿐인 계통도 있다
      expect(stops.length, greaterThanOrEqualTo(2), reason: service.id);
      // 사용자가 고를 수 있는 모든 짝: 서는 역만, 방향은 그 판이 도는 쪽(한 방향 고리는 하나). 모든 판은 noriori_store service_maybe_real_test가 본다
      final turns = splitter.turns(service, stops, null);
      for (var a = 0; a < stops.length; a++) {
        if (!stops[a].halts) continue;
        for (var b = 0; b < stops.length; b++) {
          if (!stops[b].halts || stops[a].node == stops[b].node) continue;
          for (final up in turns) {
            final legs = splitter.legs(
              service,
              stops,
              stops[a],
              stops[b],
              date: null,
              up: up,
              lineName: (id) => id,
              nodeName: (node) => node,
            );
            final ride = legs == null
                ? null
                : splitter.ride(
                    service,
                    legs,
                    id: const RideId('s'),
                    dateInput: null,
                    datasetVersion: 'v',
                    deviceId: 'd',
                    now: 1,
                  );
            if (ride == null) {
              // 날짜를 모르는데 이설 구간을 지나면 길을 묻는다. 화면은 저장하고 수정 화면에서 답한다 (DESIGN §2.8 needs_input)
              final status = legs == null
                  ? null
                  : interpreter
                      .ride(Ride(rideId: const RideId('q'), legs: legs, datasetVersion: '', createdAt: 0, updatedAt: 0, deviceId: ''))
                      .status;
              if (status == ResolveStatus.needsInput) {
                asked++;
                continue;
              }
              // 한 방향 열차만 서는 역(富山軌道線 中町은 富山駅 쪽만)에서 반대쪽으로 타고 내릴 수 없는 것은 맞다. 그 짝의 되돌아오는 쪽은 펼쳐져야 한다
              final refused = legs?.any((l) =>
                      RouteResolver(network).record(l.routeId.value, l.fromNode.value, l.toNode.value, direction: l.direction).reason ==
                      ExpandReason.stopDirection) ??
                  false;
              if (refused) {
                sided.add((stops[a].node, stops[b].node));
                continue;
              }
              if (bad.length < 12) bad.add('${service.id} ${stops[a].node}~${stops[b].node} $status');
              continue;
            }
            expect(interpreter.ride(ride).edges, isNotEmpty);
            ok++;
          }
        }
      }
    }
    // ignore: avoid_print
    print('운행 계통: 일치 $ok, 길 질문 $asked, 한 방향 정차 ${sided.length}, 실패 ${bad.length} $bad');
    expect(bad, isEmpty);
    expect(sided.where((pair) => sided.contains((pair.$2, pair.$1))), isEmpty);
  });

  test('츄오 쾌속선 도쿄~신주쿠는 명세의 세 노선으로 나뉜다', skip: _skip, () {
    final network = rig.network;
    final splitter = ServiceSplitter(network);
    final service = network.data.services.firstWhere((s) => s.id == 's_chuo_rapid');
    final stops = splitter.stops(service, null);
    final legs = splitter.legs(
      service,
      stops,
      stops.firstWhere((s) => s.node == 'n_tokyo'),
      stops.firstWhere((s) => s.node == 'n_shinjuku'),
      date: null,
      lineName: (id) => id,
      nodeName: (node) => node,
    )!;
    expect([for (final leg in legs) leg.routeId.value], [
      'r_tohoku_main_line',
      'r_chuo_main_line_kanda_yoyogi',
      'r_yamanote_line',
    ]);
    final rows = summarizeLegs(interpreter(network, legs));
    expect([for (final row in rows) row.km10], [13, 83, 7]);
  });

  testWidgets('운행 계통을 검색해서 두 역을 고르면 분해를 보여 주고 공식 구간으로 저장한다', skip: _skip != null, (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final container = rig.container();
    addTearDown(container.dispose);
    final hits = await tester.runAsync(() => container.read(lineSearchProvider('츄오 쾌속').future));
    expect(hits!.where((row) => row.serviceId == 's_chuo_rapid'), isNotEmpty);
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (context, state) => const Scaffold(body: Text('처음'))),
        GoRoute(
          path: '/service',
          builder: (context, state) => const ServiceSessionScreen(serviceId: 's_chuo_rapid'),
        ),
      ],
    );
    await tester.pumpWidget(
      TranslationProvider(
        child: UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            theme: appTheme(Brightness.light),
            locale: const Locale('ko'),
            supportedLocales: AppLocaleUtils.supportedLocales,
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            routerConfig: router,
          ),
        ),
      ),
    );
    await _frames(tester, 3);
    unawaited(router.push<void>('/service'));
    await _frames(tester, 10);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await _frames(tester, 10);
    final notifier = container.read(serviceSessionProvider.notifier);
    final stops = container.read(serviceSessionProvider).stops;
    notifier
      ..tap(stops.firstWhere((s) => s.node == 'n_tokyo'))
      ..tap(stops.firstWhere((s) => s.node == 'n_shinjuku'));
    await _frames(tester, 3);
    final state = container.read(serviceSessionProvider);
    expect(state.covers(0), isTrue);
    int rowOf(String node) => state.stops.indexWhere((s) => s.node == node);
    expect(state.passes(rowOf('n_kanda_chuo_main')), isTrue);
    expect(state.passes(rowOf('n_takao')), isFalse);
    expect(findShownContaining('1.3 km'), findsOneWidget);
    expect(findShownContaining('8.3 km'), findsOneWidget);
    await tester.tap(find.text('기록하기'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
    await _frames(tester, 10);
    final live = (await tester.runAsync(rig.rides))!.where((r) => !r.isDeleted).toList();
    final ride = live.singleWhere((r) => r.serviceId?.value == 's_chuo_rapid');
    expect(ride.legs.length, 3);
    await tester.runAsync(
      () => rig.session.records.apply(Change(before: [ride], after: [ride.withDeletedAt(9999999)])),
    );
  });

  test('앱의 폐선 구간 판정이 타일의 closed 값과 같다', skip: _skip, () async {
    final rows = await rig.session.db.customSelect(
      "SELECT n FROM master.edge WHERE id NOT IN "
      "(SELECT edge_id FROM master.edge_life WHERE valid_to = 'ongoing')",
    ).get();
    expect(rig.network.closedEdges, {for (final row in rows) row.read<int>('n')});
  });

  for (final locale in AppLocale.values) {
    testWidgets('되살린 기록이 묶음과 겹치면 묶음 밖으로 되살렸다고 알린다 (좁은 폭, 큰 글자, ${locale.languageCode})', skip: _skip != null, (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      LocaleSettings.setLocaleSync(locale);
      addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
      String dayOf(String id) => '2024-0${locale.index + 1}-0${'abc'.indexOf(id) + 1}';
      final now = DateTime.now().millisecondsSinceEpoch;
      Ride ride(String id, String from, String to, {String? group, int? seq, int? deletedAt}) => Ride(
            rideId: RideId('outside-${locale.languageCode}-$id'),
            legs: [
              RideLeg(
                seq: 0,
                lineId: LineId(rig.network.routes['r_yamanote_line']!.lineId),
                routeId: const RouteId('r_yamanote_line'),
                fromNode: NodeId(from),
                toNode: NodeId(to),
                lineLabel: '노선 $id ${locale.languageCode}',
                fromLabel: '출발 $id',
                toLabel: '도착 $id',
              ),
            ],
            // 목록은 지금 판의 이름을 보이므로 줄은 날짜로 가른다
            dateInput: dayOf(id),
            datasetVersion: 'e',
            createdAt: now,
            updatedAt: now,
            deviceId: 'd',
            deletedAt: deletedAt,
            journeyId: group == null ? null : RideId('outside-${locale.languageCode}-$group'),
            journeySeq: seq,
          );
      // 전체 수정으로 다시 짠 하위와, 그 전에 지운 같은 차례의 옛 하위(겹침). 셋째는 묶음이 아닌 보통 기록이다
      final rides = [
        ride('a', 'n_shinagawa', 'n_shinjuku', group: 'a', seq: 0),
        ride('b', 'n_shibuya', 'n_shinjuku', group: 'a', seq: 0, deletedAt: now),
        ride('c', 'n_shibuya', 'n_shinjuku', deletedAt: now),
      ];
      await tester.runAsync(() => rig.session.records.apply(Change(before: const [], after: rides)));
      final t = locale.buildSync().deleted;
      for (final (index, message) in [(1, t.restoredOutside), (2, t.restored)]) {
        final container = rig.container();
        addTearDown(container.dispose);
        // 목록은 실제 시간에서 먼저 읽어 둔다. 시험의 가짜 시간에서 시작한 DB 읽기는 끝나지 않는다
        await tester.runAsync(() {
          container.listen(deletedNamesProvider, (_, _) {});
          return container.read(deletedNamesProvider.future);
        });
        await tester.pumpWidget(TranslationProvider(
          child: UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              key: ValueKey(index),
              theme: appTheme(Brightness.light),
              locale: Locale(locale.languageCode),
              supportedLocales: AppLocaleUtils.supportedLocales,
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(maxTextScale)),
                child: child!,
              ),
              home: const DeletedScreen(),
            ),
          ),
        ));
        await _frames(tester);
        final row = find.ancestor(of: findShownContaining(dateText(locale.buildSync(), dayOf(index == 1 ? 'b' : 'c'))), matching: find.byType(ListTile));
        await tester.scrollUntilVisible(row, 200, scrollable: find.byType(Scrollable).first);
        await tester.tap(find.descendant(of: row, matching: find.text(t.restore)));
        for (var i = 0; i < 20 && find.byType(SnackBar).evaluate().isEmpty; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
          await _frames(tester, 3);
        }
        expect(findShown(message), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      }
      await tester.runAsync(() async {
        final back = [for (final ride in rides) (await rig.session.records.ride(ride.rideId))!];
        expect([for (final ride in back) ride.isDeleted], everyElement(isFalse));
        expect([for (final ride in back) ride.journeyId], [isNotNull, isNull, isNull]);
        await rig.session.records.apply(Change(before: back, after: [for (final ride in back) ride.withDeletedAt(now + 1)]));
      });
    });
  }

  testWidgets('여정은 고른 기록을 묶고 풀어도 기록은 남으며 되돌릴 수 있다', (tester) async {
    final container = rig.container();
    addTearDown(container.dispose);
    await tester.runAsync(() async {
      await container.read(deviceIdProvider.future);
      final lineId = rig.line('야마노테선');
      final a = rig.ride('trip-a', lineId, 0, 2);
      final b = rig.ride('trip-b', lineId, 3, 5);
      final records = rig.session.records;
      await records.apply(Change(before: const [], after: [a, b]));
      final commands = container.read(tripCommandsProvider);
      await commands.make('간사이 여행', [a.rideId, b.rideId]);
      final queries = container.read(recordQueriesProvider);
      final trips = await queries.watchTrips(today: '2100-01-01').first;
      final trip = trips.singleWhere((item) => item.title == '간사이 여행');
      expect(trip.rides, 2);
      expect(trip.km10, greaterThan(0));
      await commands.rename(trip.tripId, '오사카 여행');
      expect((await queries.watchTrips(today: '2100-01-01').first).single.title, '오사카 여행');
      final change = (await commands.dissolve(trip.tripId))!;
      expect(await queries.watchTrips(today: '2100-01-01').first, isEmpty);
      expect((await records.ride(a.rideId))!.tripId, isNull);
      expect((await records.ride(a.rideId))!.deletedAt, isNull);
      await commands.undo(change);
      expect((await queries.watchTrips(today: '2100-01-01').first).single.rides, 2);
      expect((await records.ride(b.rideId))!.tripId, trip.tripId);
      final now = await records.ride(a.rideId);
      final other = await records.ride(b.rideId);
      final kept = await records.trip(trip.tripId);
      await records.apply(Change(before: [?now, ?other, ?kept], after: [
        now!.withDeletedAt(99999999),
        other!.withDeletedAt(99999999),
        kept!.withDeletedAt(99999999),
      ]));
    });
  }, skip: _skip != null);

  testWidgets('삭제한 기록에는 역 방문도 나오고 여정째 지운 기록을 되살리면 여정도 돌아온다', (tester) async {
    final container = rig.container();
    addTearDown(container.dispose);
    await tester.runAsync(() async {
      await container.read(deviceIdProvider.future);
      final lineId = rig.line('야마노테선');
      final a = rig.ride('gone-a', lineId, 0, 2);
      final b = rig.ride('gone-b', lineId, 3, 5);
      final visit = Visit(
        visitId: const VisitId('gone-visit'),
        nodeId: a.legs.first.fromNode,
        nodeLabel: a.legs.first.fromLabel,
        nodeExplicit: true,
        createdAt: 1,
        updatedAt: 1,
        deviceId: 'test',
        deletedAt: DateTime.now().millisecondsSinceEpoch - 1000,
      );
      // 되살릴 기간(30일)이 지난 방문은 목록에 없다
      final stale = Visit(
        visitId: const VisitId('gone-long-ago'),
        nodeId: a.legs.first.fromNode,
        nodeLabel: a.legs.first.fromLabel,
        nodeExplicit: true,
        createdAt: 1,
        updatedAt: 1,
        deviceId: 'test',
        deletedAt: DateTime.now().millisecondsSinceEpoch - (restoreDays + 1) * 24 * 60 * 60 * 1000,
      );
      final records = rig.session.records;
      await records.apply(Change(before: const [], after: [a, b, visit, stale]));
      final trips = container.read(tripCommandsProvider);
      await trips.make('지운 여행', [a.rideId, b.rideId]);
      final trip = (await container.read(recordQueriesProvider).watchTrips(today: '2100-01-01').first).singleWhere((t) => t.title == '지운 여행');
      await trips.deleteWithRides(trip.tripId);
      final listed = await container.read(deletedRecordsProvider.future);
      expect(listed.whereType<Visit>().map((v) => v.visitId), contains(visit.visitId));
      expect(listed.whereType<Visit>().map((v) => v.visitId), isNot(contains(stale.visitId)));
      expect(listed.whereType<Ride>().map((r) => r.rideId), containsAll([a.rideId, b.rideId]));
      final commands = container.read(deletedCommandsProvider);
      await commands.restoreChecked((await records.ride(a.rideId))!);
      expect((await records.trip(trip.tripId))!.isDeleted, isFalse, reason: '여정 없이 살아나면 묶음이 사라진다');
      expect((await records.ride(a.rideId))!.isDeleted, isFalse);
      await commands.restoreChecked((await records.visit(visit.visitId))!);
      expect((await records.visit(visit.visitId))!.isDeleted, isFalse);
      // 여정을 오래전에 지워 이름이 비워졌으면 기록만 여정 없이 되살린다
      final old = DateTime.now().millisecondsSinceEpoch - (restoreDays + 5) * 24 * 60 * 60 * 1000;
      final lost = Trip(tripId: const TripId('gone-trip'), title: '옛 여행', createdAt: 1, updatedAt: 1, deviceId: 'test', deletedAt: old);
      final c = rig.ride('gone-c', lineId, 6, 8).inTrip(lost.tripId).withDeletedAt(DateTime.now().millisecondsSinceEpoch - 1000);
      await records.apply(Change(before: const [], after: [lost, c]));
      expect((await records.tidy()).emptied, greaterThanOrEqualTo(1));
      expect((await records.trip(lost.tripId))!.title, isEmpty);
      await commands.restoreChecked((await records.ride(const RideId('gone-c')))!);
      final back = (await records.ride(const RideId('gone-c')))!;
      expect(back.isDeleted, isFalse);
      expect(back.tripId, isNull);
      expect(back.legs, isNotEmpty);
      expect((await records.trip(lost.tripId))!.isDeleted, isTrue, reason: '이름이 비워진 여정은 되살리지 않는다');
      await records.apply(Change(before: [back], after: [back.withDeletedAt(99999999)]));
      final now = [await records.ride(a.rideId), await records.ride(b.rideId), await records.trip(trip.tripId), await records.visit(visit.visitId)];
      await records.apply(Change(before: [for (final r in now) r!], after: [for (final r in now) r!.withDeletedAt(99999999)]));
    });
  }, skip: _skip != null);

  testWidgets('처음 완주하면 축하 카드가 뜨고 카드 이미지를 공유한다', (tester) async {
    final shared = _FakeShare();
    final container = rig.container(share: shared);
    addTearDown(container.dispose);
    const score = Score(numMeters: 6600, denMeters: 6600, numUnits: 8, denUnits: 8);
    const partly = Score(numMeters: 3000, denMeters: 6600, numUnits: 3, denUnits: 8);
    const data = RideTicketData(
      lineName: '쇼난 모노레일',
      fromName: 'a',
      toName: 'b',
      dateInput: '2026-11-03',
      meters: 3600,
      before: partly,
      after: score,
    );
    expect(data.completed, isTrue);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TranslationProvider(
          child: MaterialApp(
            theme: appTheme(Brightness.light),
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () => showCompleteCard(context, data),
                child: const Text('열기'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
    expect(find.text('쇼난 모노레일'), findsOneWidget);
    expect(findShownContaining('6.6 km'), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.text('공유하기'));
      await tester.pump();
    });
    await waitUntil(tester, () => shared.bytes.isNotEmpty);
    expect(shared.name, endsWith('.png'));
    expect(shared.bytes.take(4), [0x89, 0x50, 0x4E, 0x47]);
    await tester.tap(find.text('닫기'));
    await tester.pumpAndSettle();
    expect(find.text('쇼난 모노레일'), findsNothing);
  }, skip: _skip != null);

  testWidgets('남은 구간은 현재 노선 전체를 계산하고 폐지 구간은 뺀다', (tester) async {
    final container = rig.container();
    addTearDown(container.dispose);
    final watch = Stopwatch()..start();
    final data = (await tester.runAsync(() async {
      final keep = container.listen(remainingNearbyProvider, (_, _) {});
      final value = await container.read(remainingNearbyProvider.future);
      keep.close();
      return value;
    }))!;
    // ignore: avoid_print
    print('남은 구간: ${data.all.length}구간 ${watch.elapsedMilliseconds}ms');
    expect(data.all, isNotEmpty);
    final gone = rig.network.closedEdges;
    for (final section in data.all.take(200)) {
      final diagram = lineDiagram(rig.network, section.lineId, hits: const {}, today: '2026-11-02');
      expect(diagram.routes, isNotEmpty);
    }
    expect(gone, isNotEmpty);
    final near = nearbySections(data.all, positions: data.positions, lat: 35.466, lon: 139.622);
    expect(near, isNotEmpty);
    expect(near.last.$2, lessThanOrEqualTo(nearbyKm));
  }, skip: _skip != null);

  test('변경 소식은 신설과 폐지를 모으고 키는 판이 바뀌어도 같다', skip: _skip, () {
    final items = networkNews(rig.network, '2026-11-02');
    expect(items.map((item) => item.kind).toSet(), NewsKind.values.toSet());
    expect(items.every((item) => item.date.compareTo('2026-11-02') <= 0), isTrue);
    expect(items.first.date.compareTo(items.last.date), greaterThanOrEqualTo(0));
    final later = networkNews(rig.network, '2030-01-01');
    expect(later.length, greaterThanOrEqualTo(items.length));
    expect(items.map((item) => item.key).toSet().length, items.length);
    expect(newsHash('abc'), newsHash('abc'));
    // ignore: avoid_print
    print('변경 소식: ${items.length}건 예: ${items.take(3).map((i) => i.key)}');
  });

  testWidgets('처음 켜면 소식을 띄우지 않고 새 소식만 한 번 보여 준다', (tester) async {
    final container = rig.container();
    addTearDown(container.dispose);
    await tester.runAsync(() async {
      final store = SettingStore(rig.session.db);
      await store.delete('news_seen');
      final first = await container.read(unseenNewsProvider.future);
      expect(first.items, isEmpty);
      final raw = (await store.read('news_seen'))!;
      expect(raw, isNotEmpty);
      container.invalidate(unseenNewsProvider);
      expect((await container.read(unseenNewsProvider.future)).items, isEmpty);
      final hashes = raw.split(',');
      await store.write('news_seen', hashes.skip(1).join(','));
      container.invalidate(unseenNewsProvider);
      expect((await container.read(unseenNewsProvider.future)).items.length, 1);
      await store.delete('news_seen');
    });
  }, skip: _skip != null);

  test('여러 노선 한 번에 기록: 묶음은 첫 기록의 ID, 차례는 출발 노선부터', skip: _skip, () async {
    final network = rig.network;
    final day = DateSpan.parse('2026-11-02');
    final interpreter = RideInterpreter(network);
    final stops = [
      for (final route in network.routes.values)
        if (route.role == 'main')
          ...network
              .stops(route.id)
              .where((stop) =>
                  stop.isStop && network.isShown(stop.node) && stateOfPeriod(day, stop.period) == PeriodState.yes)
              .map((stop) => stop.node),
    ];
    final random = math.Random(5);
    Journey? journey;
    for (var run = 0; run < 400 && journey == null; run++) {
      final found = findJourney(
        network,
        stops[random.nextInt(stops.length)],
        stops[random.nextInt(stops.length)],
        date: day,
        today: '2026-11-02',
      );
      if (found != null && found.legs.length >= 3) journey = found;
    }
    expect(journey, isNotNull, reason: '노선 셋 이상을 잇는 경로');
    final container = rig.container();
    addTearDown(container.dispose);
    await container.read(deviceIdProvider.future);
    final alight = List.filled(journey!.legs.length - 1, true);
    final change = (await container.read(journeyCommandsProvider).save(journey, title: '한 번에', date: '2026-11-02', alight: alight)).change;
    expect(change, isNotNull);
    final rides = change!.after.whereType<Ride>().toList();
    // 이어진 같은 노선 구간은 한 기록이다(DESIGN §6.1)
    final parts = journeyParts(journey.legs, alight);
    expect(rides, hasLength(parts.length));
    for (final (i, ride) in rides.indexed) {
      expect([ride.journeyId, ride.journeySeq], [rides.first.rideId, i]);
      expect([for (final leg in ride.legs) leg.fromNode.value], [for (final leg in parts[i].legs) leg.from]);
      expect(interpreter.unridable(ride), isFalse);
      // 저장한 행에도 그대로 있다
      final saved = (await rig.session.records.ride(ride.rideId))!;
      expect([saved.journeyId, saved.journeySeq], [rides.first.rideId, i]);
    }
    // 1.1.0에서 저장한 묶음은 채움의 씨앗이 아니다
    expect(planJourneyFill(await rig.session.records.journeyCandidates(), (node) => node, now: rides.first.createdAt), isEmpty);
    final trip = change.after.whereType<Trip>().single;
    await rig.session.records.apply(Change(before: change.after, after: [
      for (final row in change.after) row.withDeletedAt(99999999),
    ]));
    expect((await rig.session.records.trip(trip.tripId))!.isDeleted, isTrue);
  });

  group('한 번에 기록 경계 (DESIGN §6.1)', () {
    // 같은 판·같은 기록 저장소를 다른 시험과 나눠 쓰므로 남긴 기록을 지운다
    tearDown(() async {
      final all = await rig.session.records.snapshot();
      final live = <UserRecord>[
        for (final ride in all.rides) if (!ride.isDeleted) ride,
        for (final trip in all.trips) if (!trip.isDeleted) trip,
      ];
      if (live.isEmpty) return;
      await rig.session.records.apply(Change(before: live, after: [for (final row in live) row.withDeletedAt(9999999)]));
    });

    Map<String, NodeRole> roles(Ride ride) => {for (final hit in RideInterpreter(rig.network).ride(ride).nodes) hit.node.value: hit.role};

    Future<BoundaryState> boundary(ProviderContainer container, Journey journey, int index) async {
      final a = journey.legs[index];
      final b = journey.legs[index + 1];
      final sub = container.listen(boundaryCallProvider((journey: journey, index: index)), (_, _) {});
      addTearDown(sub.close);
      if (sub.read().loading) {
        await container.read(boundaryLinksProvider((a: a.routeId, b: b.routeId, carry: journey.day == null)).future);
      }
      return sub.read();
    }

    // 小倉–下関 계통을 확인한 날(2018-09-30) 앞이라 계통이 아니라 선로 근거(C)다
    test('小倉→下関(1999): 門司는 직통 근거(C), 토글 처음 켜짐·「직통 가능」. 끄고 저장하면 앞 기록 도착·뒤 기록 출발이 통과 짝이다', skip: _skip, () async {
      final journey = findJourney(rig.network, 'n_kokura', 'n_shimonoseki', date: DateSpan.parse('1999-06-01'), today: '2026-11-02')!;
      expect([for (final leg in journey.legs) leg.lineId], ['l_kagoshima_main_line', 'l_sanyo_main_line']);
      final container = rig.container();
      addTearDown(container.dispose);
      await container.read(deviceIdProvider.future);
      final state = await boundary(container, journey, 0);
      expect(state.call?.kind, BoundaryKind.through);
      expect([state.call!.toggle, state.call!.defaultAlighted, state.call!.through], [true, true, true]);
      final change = (await container.read(journeyCommandsProvider).save(journey, title: '小倉→下関', date: '1999-06-01', alight: [false])).change;
      final rides = change!.after.whereType<Ride>().toList();
      expect(rides, hasLength(2));
      expect([rides[0].fromAlighted, rides[0].toAlighted, rides[1].fromAlighted, rides[1].toAlighted], [true, false, false, true]);
      expect([for (final ride in rides) (ride.journeyId, ride.journeySeq)], [(rides[0].rideId, 0), (rides[0].rideId, 1)]);
      expect(roles(rides[0])['n_moji'], NodeRole.passed);
      expect(roles(rides[1])['n_moji'], NodeRole.passed);

      // 기록 수정: 앞 기록의 도착을 다시 승하차로 바꾸면 이웃(뒤 기록)의 출발도 함께 바뀐다. 한 변경이다
      final commands = container.read(recordCommandsProvider);
      final before = (await rig.session.records.ride(rides[0].rideId))!;
      final after = before.edited(
        dateInput: before.dateInput,
        times: null,
        trainName: null,
        carNo: null,
        note: null,
        fromAlighted: true,
        toAlighted: true,
      );
      final edit = await commands.save(before, after);
      expect(edit.after.whereType<Ride>().map((r) => r.rideId).toSet(), {rides[0].rideId, rides[1].rideId});
      expect((await rig.session.records.ride(rides[1].rideId))!.fromAlighted, isTrue);
      // 되돌리면 둘 다 돌아온다
      await commands.undo(edit);
      expect((await rig.session.records.ride(rides[0].rideId))!.toAlighted, isFalse);
      expect((await rig.session.records.ride(rides[1].rideId))!.fromAlighted, isFalse);

      // 나누기 조각처럼 門司에서 출발한 같은 묶음 기록이 둘이면 이웃을 바꾸지 않는다
      final piece = (await rig.session.records.ride(rides[1].rideId))!;
      await rig.session.records.apply(Change(before: const [], after: [
        piece.piece(id: const RideId('piece-copy'), legs: piece.legs, transferNodes: const [], fromAlighted: false, toAlighted: true, updatedAt: 1, deletedAt: null),
      ]));
      final again = (await rig.session.records.ride(rides[0].rideId))!;
      final lone = await commands.save(again, again.edited(dateInput: again.dateInput, times: null, trainName: null, carNo: null, note: null, fromAlighted: true, toAlighted: true));
      expect(lone.after.whereType<Ride>().map((r) => r.rideId), [rides[0].rideId]);
      expect((await rig.session.records.ride(rides[1].rideId))!.fromAlighted, isFalse);
    });

    test('名鉄 名古屋本線→犬山線: 枇杷島分岐点은 연결을 읽지 않고 통과 고정(P), 저장하면 통과다', skip: _skip, () async {
      final journey = findJourney(rig.network, 'n_meitetsu_nagoya', 'n_iwakura_meitetsu', date: DateSpan.parse('2026-11-02'), today: '2026-11-02')!;
      expect(journey.legs.first.to, 'n_biwajima_junction');
      final container = rig.container();
      addTearDown(container.dispose);
      await container.read(deviceIdProvider.future);
      final state = container.read(boundaryCallProvider((journey: journey, index: 0)));
      expect(state.loading, isFalse);
      expect(state.call?.kind, BoundaryKind.passed);
      final change = (await container.read(journeyCommandsProvider).save(journey, title: '名古屋→岩倉', date: '2026-11-02', alight: [state.call!.defaultAlighted])).change;
      final rides = change!.after.whereType<Ride>().toList();
      expect([rides[0].toAlighted, rides[1].fromAlighted], [false, false]);
      expect(roles(rides[0])['n_biwajima_junction'], NodeRole.passed);
      // 1.0.4처럼 분기점 끝을 「내림」으로 저장한 기록도 해석은 통과다
      final old = rides[0].piece(id: rides[0].rideId, legs: rides[0].legs, transferNodes: const [], fromAlighted: true, toAlighted: true, updatedAt: 1, deletedAt: null);
      expect(roles(old)['n_biwajima_junction'], NodeRole.passed);
      expect(RideInterpreter(rig.network).endStops(old), (from: true, to: false));
    });

    test('「양 끝 승하차로」는 구조상 서지 않는 끝(분기점)만 꺼진 기록을 바꾸지도 세지도 않는다', skip: _skip, () async {
      final container = rig.container();
      addTearDown(container.dispose);
      RideLeg leg(String route, String line, String from, String to) => RideLeg(
            seq: 0,
            lineId: LineId(line),
            routeId: RouteId(route),
            fromNode: NodeId(from),
            toNode: NodeId(to),
            lineLabel: line,
            fromLabel: from,
            toLabel: to,
          );
      Ride ride(String id, RideLeg leg) => Ride(
            rideId: RideId(id),
            legs: [leg],
            datasetVersion: rig.session.pack.edition,
            createdAt: 1000,
            updatedAt: 1000,
            deviceId: 'd',
            dateInput: '2026-11-02',
            toAlighted: false,
            importSource: 'csv:a.csv',
          );
      final junction = ride('alight-junction', leg('r_nagoya_main_line', 'l_nagoya_main_line', 'n_meitetsu_nagoya', 'n_biwajima_junction'));
      final station = ride('alight-station', leg('r_inuyama_line', 'l_inuyama_line', 'n_biwajima_junction', 'n_iwakura_meitetsu'));
      await rig.session.records.apply(Change(before: const [], after: [junction, station]));
      final change = await container.read(deletedCommandsProvider).filesAlight([junction, station]);
      expect(change!.after.whereType<Ride>().map((r) => r.rideId), ['alight-station']);
      final fixed = change.after.whereType<Ride>().single;
      // 출발 끝(분기점)은 그대로 두고 도착 끝만 켠다
      expect([fixed.fromAlighted, fixed.toAlighted], [true, true]);
      expect(await container.read(deletedCommandsProvider).filesAlight([junction]), isNull);
    });

    test('같은 노선의 계통 변경(山陽本線 本線→和田岬線)은 한 기록의 두 구간이고, 켜면 兵庫가 환승한 역이다', skip: _skip, () async {
      final journey = findJourney(rig.network, 'n_kobe', 'n_wadamisaki', date: DateSpan.parse('2026-11-02'), today: '2026-11-02')!;
      expect([for (final leg in journey.legs) leg.routeId], ['r_sanyo_main_line', 'r_sanyo_main_line_hyogo_wadamisaki']);
      expect(journey.legs.first.to, 'n_hyogo');
      final container = rig.container();
      addTearDown(container.dispose);
      await container.read(deviceIdProvider.future);
      final state = await boundary(container, journey, 0);
      expect(state.call!.toggle, isTrue);
      expect(state.call!.defaultAlighted, isTrue);
      for (final alight in [true, false]) {
        final change = (await container.read(journeyCommandsProvider).save(journey, title: '神戸→和田岬', date: '2026-11-02', alight: [alight])).change;
        final ride = change!.after.whereType<Ride>().single;
        expect([for (final leg in ride.legs) (leg.seq, leg.routeId.value)], [(0, 'r_sanyo_main_line'), (1, 'r_sanyo_main_line_hyogo_wadamisaki')]);
        expect([ride.fromAlighted, ride.toAlighted], [true, true]);
        expect([for (final node in ride.transferNodes) node.value], alight ? ['n_hyogo'] : isEmpty);
        expect(roles(ride)['n_hyogo'], alight ? NodeRole.alighted : NodeRole.passed);
        expect((ride.journeyId, ride.journeySeq), (ride.rideId, 0));
        expect(RideInterpreter(rig.network).unridable(ride), isFalse);
      }
    });
  });

  group('이어 탄 기록 전체 수정·되살리기 (DESIGN §6.1)', () {
    const today = '2026-11-02';
    tearDown(() async {
      final all = await rig.session.records.snapshot();
      final live = <UserRecord>[
        for (final ride in all.rides) if (!ride.isDeleted) ride,
        for (final trip in all.trips) if (!trip.isDeleted) trip,
      ];
      if (live.isEmpty) return;
      await rig.session.records.apply(Change(before: live, after: [for (final row in live) row.withDeletedAt(9999999)]));
    });

    Journey find(String from, String to, {String day = today}) =>
        findJourney(rig.network, from, to, date: DateSpan.parse(day), today: today)!;

    String Function(String) groupOf() => stationGroupOf(rig.network);

    Future<List<Ride>> live(RideId journey) async =>
        (await rig.session.records.ridesInJourney(journey)).toList()..sort(compareJourneyMembers);

    /// 경로를 저장하고 기록마다 메모를 붙인 묶음. 수정 화면이 여는 값과 같다.
    Future<(JourneyCommands, JourneyEditSeed)> saved(ProviderContainer container, Journey journey, {String? date = today, bool notes = true}) async {
      await container.read(deviceIdProvider.future);
      final commands = container.read(journeyCommandsProvider);
      final change = (await commands.save(journey, title: '묶음', date: date, alight: List.filled(journey.legs.length - 1, true))).change;
      final rides = change!.after.whereType<Ride>().toList();
      final key = rides.first.journeyId!;
      if (notes) {
        await rig.session.records.apply(Change(before: rides, after: [
          for (final (i, ride) in rides.indexed)
            ride.edited(dateInput: ride.dateInput, times: '09:0$i', trainName: null, carNo: null, note: '메모$i', fromAlighted: ride.fromAlighted, toAlighted: ride.toAlighted),
        ]));
      }
      return (commands, JourneyEditSeed(key: key.value, members: await live(key)));
    }

    /// 저장된 모든 기록의 값(삭제 표시 포함). 되돌리기 왕복을 견준다.
    String values(Iterable<Ride> rides) => ([
          for (final r in rides)
            if (!r.isDeleted)
              [
                r.rideId.value, r.journeyId?.value, r.journeySeq, r.tripId?.value, r.dateInput, r.note, r.times, r.fromAlighted, r.toAlighted,
                [for (final n in r.transferNodes) n.value],
                [for (final l in r.legs) [l.routeId.value, l.fromNode.value, l.toNode.value, l.direction, l.shownServiceId, l.lineLabel, l.fromLabel, l.toLabel]],
              ].toString(),
        ]..sort())
            .join('\n');

    test('구조 보존: 경계만 바꾸면 ID·수·메모·날짜 그대로, 두 끝이 같은 값. 변경 하나로 되돌아온다', skip: _skip, () async {
      final container = rig.container();
      addTearDown(container.dispose);
      final (commands, first) = await saved(container, find('n_kokura', 'n_shimonoseki'));
      // F8: 하위 날짜가 다른 옛 자료. 짝도 어긋났다(F4)
      final second = first.members[1];
      await rig.session.records.apply(Change(before: [second], after: [
        second.edited(dateInput: '2026-11-01', times: second.times, trainName: null, carNo: null, note: second.note, fromAlighted: false, toAlighted: true),
      ]));
      final seed = JourneyEditSeed(key: first.key, members: await live(RideId(first.key)));
      expect(seed.sameDate, isFalse);
      expect(rideJourneyShape(seed.members, groupOf()).kind, JourneyShapeKind.pairMismatch);
      final before = values(await rig.rides());
      final stored = storedJourney(rig.network, seed.legs, date: seed.date);
      final outcome = await commands.saveEdit(seed, stored, stored: true, date: seed.date, dateTouched: false, alight: [false]);
      final change = (outcome as JourneyEditSaved).change;
      final after = await live(RideId(seed.key));
      expect([for (final r in after) r.rideId], [for (final r in seed.members) r.rideId]);
      expect([for (final r in after) r.note], ['메모0', '메모1']);
      expect([for (final r in after) r.dateInput], [today, '2026-11-01'], reason: '날짜를 건드리지 않으면 하위마다 그대로');
      expect([after[0].toAlighted, after[1].fromAlighted], [false, false]);
      expect(rideJourneyShape(after, groupOf()), JourneyShape.ok, reason: '짝 어긋남이 고쳐진다');
      await commands.undo(change);
      expect(values(await rig.rides()), before);
      // 바꾼 것이 없으면 저장하지 않는다
      await rig.session.records.apply(change);
      final again = await live(RideId(seed.key));
      final same = JourneyEditSeed(key: seed.key, members: again);
      expect(await commands.saveEdit(same, stored, stored: true, date: seed.date, dateTouched: false, alight: [false]), isA<JourneyEditUnchanged>());
      // 화면이 보이는 지금 언어의 이름은 고친 것이 아니다: 저장된 이름표와 달라도 바뀐 것이 없고 이름표를 다시 쓰지 않는다
      final renamed = JourneyEditSeed(key: seed.key, members: again, labels: {
        for (final ride in again) ride.rideId.value: [for (final _ in ride.legs) (line: '다른 말 노선', from: '다른 말 출발', to: '다른 말 도착')],
      });
      expect(renamed.namesOf(after.first), (line: '다른 말 노선', from: '다른 말 출발', to: '다른 말 도착'));
      expect(await commands.saveEdit(renamed, stored, stored: true, date: seed.date, dateTouched: false, alight: [false]),
          isA<JourneyEditUnchanged>());
    });

    test('날짜를 고치면 모든 하위에 쓰고, 그날 탈 수 없으면 거절. 경계만이면 탈 수 없는 기록도 저장된다 (F8·F15)', skip: _skip, () async {
      final container = rig.container();
      addTearDown(container.dispose);
      final (commands, seed) = await saved(
          container,
          planJourneyChoices(rig.network, 'n_tokyo', 'n_hakata', date: DateSpan.parse(today), today: today)
              .all
              .map((c) => c.journey)
              .firstWhere((j) => j.legs.map((l) => l.lineId).join(',') == 'l_tokaido_shinkansen,l_sanyo_shinkansen'));
      final stored = storedJourney(rig.network, seed.legs, date: '2020-05-05');
      expect(await commands.saveEdit(seed, stored, stored: true, date: '2020-05-05', dateTouched: true, alight: [true]), isA<JourneyEditSaved>());
      expect({for (final r in await live(RideId(seed.key))) r.dateInput}, {'2020-05-05'});
      // 두 新幹線이 열리기 전
      final early = JourneyEditSeed(key: seed.key, members: await live(RideId(seed.key)));
      final before = values(await rig.rides());
      final refused = await commands.saveEdit(early, storedJourney(rig.network, early.legs, date: '1960-05-05'),
          stored: true, date: '1960-05-05', dateTouched: true, alight: [true]);
      expect(refused, isA<JourneyEditUnridable>());
      expect(values(await rig.rides()), before, reason: '아무것도 쓰지 않는다');
      // 지금 판에서 탈 수 없게 된 기록이라도 경계만 고친 저장은 된다
      await rig.session.records.apply(Change(before: early.members, after: [for (final r in early.members) rideOnDate(r, '1960-05-05')]));
      final broken = JourneyEditSeed(key: seed.key, members: await live(RideId(seed.key)));
      expect(broken.members.every(RideInterpreter(rig.network).unridable), isTrue);
      final kept = await commands.saveEdit(broken, storedJourney(rig.network, broken.legs, date: '1960-05-05'),
          stored: true, date: '1960-05-05', dateTouched: false, alight: [false]);
      expect(kept, isA<JourneyEditSaved>());
      // 날짜 칸에서 같은 날을 다시 고른 것은 바꾼 것이 아니다
      final again = JourneyEditSeed(key: seed.key, members: await live(RideId(seed.key)));
      expect(
          await commands.saveEdit(again, storedJourney(rig.network, again.legs, date: '1960-05-05'),
              stored: true, date: '1960-05-05', dateTouched: true, alight: [true]),
          isA<JourneyEditSaved>());
    });

    test('재구성: 도착만 늘리면 같은 하위(ID·메모)에 새 구간, 묻지 않는다', skip: _skip, () async {
      final container = rig.container();
      addTearDown(container.dispose);
      final (commands, seed) = await saved(container, find('n_kokura', 'n_shimonoseki'));
      final next = find('n_kokura', 'n_ozuki');
      expect([for (final l in next.legs) l.lineId], ['l_kagoshima_main_line', 'l_sanyo_main_line']);
      final before = values(await rig.rides());
      final outcome = await commands.saveEdit(seed, next, stored: false, date: today, dateTouched: false, alight: [true]);
      // 山陽本線 하위는 門司→下関(6 km)에서 門司→小月로 늘어 겹침이 절반이 안 되면 메모가 옮겨진다고 묻는다
      final JourneyEditSaved done;
      if (outcome is JourneyEditConfirm) {
        expect(outcome.lost, isEmpty);
        expect([for (final r in outcome.moved) r.rideId], [seed.members[1].rideId]);
        expect(values(await rig.rides()), before, reason: '확인 전에는 쓰지 않는다');
        done = await commands.saveEdit(seed, next, stored: false, date: today, dateTouched: false, alight: [true], confirmed: true) as JourneyEditSaved;
      } else {
        done = outcome as JourneyEditSaved;
      }
      final after = await live(RideId(seed.key));
      expect([for (final r in after) r.rideId], [for (final r in seed.members) r.rideId]);
      expect([for (final r in after) (r.note, r.times, r.createdAt)], [for (final r in seed.members) (r.note, r.times, r.createdAt)]);
      expect(after.last.legs.last.toNode.value, 'n_ozuki');
      await commands.undo(done.change);
      expect(values(await rig.rides()), before);
    });

    test('재구성: 다른 노선으로 돌아가면 짝 없는 옛 하위는 휴지통(메모가 있으면 확인), 새 조각은 새 기록, 되살리면 묶음 밖', skip: _skip, () async {
      final container = rig.container();
      addTearDown(container.dispose);
      final choices = planJourneyChoices(rig.network, 'n_yokohama', 'n_omiya', date: DateSpan.parse(today), today: today).all;
      List<String> linesOf(Journey j) => [for (final part in journeyParts(j.legs, List.filled(j.legs.length - 1, true), viaSplits: j.viaSplits)) part.legs.first.lineId];
      final base = choices.first.journey;
      final other = choices.map((c) => c.journey).firstWhere((j) {
        final a = linesOf(base);
        final b = linesOf(j);
        return a.length >= 2 && b.length >= 2 && a.toSet().difference(b.toSet()).isNotEmpty && b.toSet().difference(a.toSet()).isNotEmpty;
      });
      final (commands, seed) = await saved(container, base);
      final before = values(await rig.rides());
      final alight = List.filled(other.legs.length - 1, true);
      final ask = await commands.saveEdit(seed, other, stored: false, date: today, dateTouched: false, alight: alight);
      expect(ask, isA<JourneyEditConfirm>());
      final lost = (ask as JourneyEditConfirm).lost;
      expect(lost, isNotEmpty);
      final done = await commands.saveEdit(seed, other, stored: false, date: today, dateTouched: false, alight: alight, confirmed: true) as JourneyEditSaved;
      final after = await live(RideId(seed.key));
      expect([for (final r in after) r.journeySeq], [for (var i = 0; i < after.length; i++) i]);
      expect(rideJourneyShape(after, groupOf()), JourneyShape.ok);
      expect(storedJourney(rig.network, [for (final r in after) ...r.legs], date: today).pathKey, other.pathKey);
      expect(after.map((r) => r.tripId).toSet(), {seed.members.first.tripId}, reason: '새 기록도 같은 여정');
      final oldIds = {for (final r in seed.members) r.rideId};
      for (final r in after) {
        if (oldIds.contains(r.rideId)) {
          expect(r.note, seed.members.firstWhere((o) => o.rideId == r.rideId).note);
        } else {
          expect(r.note, isNull);
        }
      }
      final gone = (await rig.session.records.ride(lost.first.rideId))!;
      expect(gone.isDeleted, isTrue);
      expect(gone.note, isNotNull, reason: '메모는 휴지통에 남는다');

      // 옛 하위를 되살리면 다시 짠 묶음과 겹쳐 묶음 밖으로 간다(W3: 지금 살아 있는 구성원으로 본다). 채움도 다시 묶지 않는다
      final restore = await container.read(deletedCommandsProvider).restoreChecked(gone);
      expect(restore.outside, isTrue);
      final back = (await rig.session.records.ride(gone.rideId))!;
      expect([back.isDeleted, back.journeyId, back.journeySeq, back.note], [false, null, null, gone.note]);
      expect([for (final r in await live(RideId(seed.key))) r.rideId], [for (final r in after) r.rideId]);
      expect(planJourneyFill(await rig.session.records.journeyCandidates(), groupOf(), now: DateTime.now().millisecondsSinceEpoch), isEmpty);
      await container.read(deletedCommandsProvider).undo(restore.change);
      expect((await rig.session.records.ride(gone.rideId))!.journeyId, isNotNull, reason: '되돌리기는 묶음 칸까지');

      await commands.undo(done.change);
      expect(values(await rig.rides()), before, reason: '되돌리기 한 번에 새 기록은 지워지고 옛 하위가 돌아온다');
    });

    test('가운데 하위를 지웠다 되살리면 묶음 안으로 돌아와 이어진다', skip: _skip, () async {
      final container = rig.container();
      addTearDown(container.dispose);
      final journey = planJourneyChoices(rig.network, 'n_yokohama', 'n_omiya', date: DateSpan.parse(today), today: today)
          .all
          .map((c) => c.journey)
          .firstWhere((j) => journeyParts(j.legs, List.filled(j.legs.length - 1, true), viaSplits: j.viaSplits).length >= 3);
      final (_, seed) = await saved(container, journey, notes: false);
      await container.read(recordCommandsProvider).delete(seed.members[1].rideId);
      expect(rideJourneyShape(await live(RideId(seed.key)), groupOf()).kind, JourneyShapeKind.gap);
      final restore = await container.read(deletedCommandsProvider).restoreChecked((await rig.session.records.ride(seed.members[1].rideId))!);
      expect(restore.outside, isFalse);
      expect(rideJourneyShape(await live(RideId(seed.key)), groupOf()), JourneyShape.ok);
    });

    test('저장된 경로 되살리기: 실제 판의 후보 경로는 저장 → 되살림의 칸 열이 같다 (B2)', skip: _skip, () async {
      final container = rig.container();
      addTearDown(container.dispose);
      var seen = 0;
      for (final (from, to) in const [
        ('n_yokohama', 'n_omiya'),
        ('n_shinjuku', 'n_tokyo'),
        ('n_kokura', 'n_shimonoseki'),
        ('n_meitetsu_nagoya', 'n_iwakura_meitetsu'),
        ('n_osaka', 'n_kobe'),
      ]) {
        for (final choice in planJourneyChoices(rig.network, from, to, date: DateSpan.parse(today), today: today).all) {
          final (_, seed) = await saved(container, choice.journey, notes: false);
          expect(storedJourney(rig.network, seed.legs, date: today).pathKey, choice.journey.pathKey, reason: '$from→$to');
          seen++;
        }
      }
      expect(seen, greaterThan(8));
    });
  });

  test('두 역을 노선을 넘어 잇고 구간마다 재해석된다', skip: _skip, () {
    final network = rig.network;
    final day = DateSpan.parse('2026-11-02');
    final interpreter = RideInterpreter(network);
    final stops = [
      for (final route in network.routes.values)
        if (route.role == 'main')
          // 그날 영업하는 역만 고른다. 폐역끼리는 그날 잇는 길이 없어 길찾기를 시험하지 못한다
          ...network
              .stops(route.id)
              .where((stop) =>
                  stop.isStop && network.isShown(stop.node) && stateOfPeriod(day, stop.period) == PeriodState.yes)
              .map((stop) => stop.node),
    ].toList();
    final random = math.Random(7);
    var found = 0;
    final watch = Stopwatch()..start();
    for (var run = 0; run < 60; run++) {
      final a = stops[random.nextInt(stops.length)];
      final b = stops[random.nextInt(stops.length)];
      if (a == b) continue;
      final journey = findJourney(network, a, b, date: day, today: '2026-11-02');
      if (journey == null) continue;
      found++;
      for (final leg in journey.legs) {
        expect(leg.from, isNot(leg.to));
        final ride = Ride(
          rideId: const RideId('j'),
          datasetVersion: 'v',
          createdAt: 1,
          updatedAt: 1,
          deviceId: 'd',
          dateInput: '2026-11-02',
          legs: [
            RideLeg(
              seq: 0,
              lineId: LineId(leg.lineId),
              routeId: RouteId(leg.routeId),
              fromNode: NodeId(leg.from),
              toNode: NodeId(leg.to),
              direction: network.routes[leg.routeId]!.closed
                  ? RouteResolver(network).record(leg.routeId, leg.from, leg.to, date: day).direction
                  : null,
              lineLabel: '',
              fromLabel: '',
              toLabel: '',
            ),
          ],
        );
        final status = interpreter.ride(ride).status;
        expect(status, anyOf(ResolveStatus.ok, ResolveStatus.needsInput), reason: '${leg.routeId} ${leg.from} ${leg.to}');
      }
    }
    // ignore: avoid_print
    print('경로 찾기: 60회 중 $found개 ${watch.elapsedMilliseconds}ms');
    expect(found, greaterThan(30));
  });

  test('판이 바뀌어 기록이 달라지면 변경 내역을 남긴다', skip: _skip, () async {
    final lineId = rig.line('야마노테선');
    final ride = rig.ride('report', lineId, 0, 3);
    final records = rig.session.records;
    await records.apply(Change(before: const [], after: [ride]));
    final db = rig.session.db;
    await db.customStatement('UPDATE ride_cache SET km10 = 1 WHERE ride_id = ?', [ride.rideId.value]);
    final state = (await db.select(db.cacheStateTable).get()).single;
    final rebuild = CacheRebuild(db, records);
    await rebuild.runIfStale(edition: 'test-next', appBuild: state.appBuild);
    final queries = RecordQueries(db);
    final report = (await queries.watchChangeReports().first).first;
    expect(report.edition, 'test-next');
    final change = report.changes.single;
    expect(change.before, 1);
    expect(change.after, greaterThan(1));
    expect(change.statusChanged, isFalse);
    await db.customStatement("DELETE FROM change_report WHERE edition = 'test-next'");
    await rebuild.runIfStale(edition: state.edition, appBuild: state.appBuild);
    await records.apply(Change(before: [ride], after: [ride.withDeletedAt(99999999)]));
  });

  test('백업 폴더 없이 공유로 내보내고 그 파일로 복원한다', skip: _skip, () async {
    final shared = _FakeShare();
    final container = rig.container(share: shared);
    addTearDown(container.dispose);
    final lineId = rig.line('야마노테선');
    final ride = rig.ride('share', lineId, 0, 3);
    await rig.session.records.apply(Change(before: const [], after: [ride]));
    final commands = container.read(exportCommandsProvider);
    await commands.export(ExportKind.compat);
    expect(shared.name, endsWith('.csv'));
    expect(shared.bytes, isNotEmpty);
    await commands.export(ExportKind.full);
    expect(shared.name, contains('full'));
    await commands.exportBackup();
    expect(shared.name, startsWith(BackupHeader.namePrefix));
    final text = utf8.decode(shared.bytes);
    await rig.session.records.apply(Change(before: [ride], after: [ride.withDeletedAt(99999999)]));
    final restore = BackupRestore(folder: _NoFolder(), records: rig.session.records);
    expect(await restore.mergeText(shared.name, text), isA<RestoreMerged>());
    final refused = await restore.mergeText('other.json', '{}');
    expect(refused, isA<RestoreRefused>());
    final back = await rig.session.records.ride(ride.rideId);
    await rig.session.records.apply(Change(before: [?back], after: [ride.withDeletedAt(99999999)]));
  });

  test('승계를 끄면 JR 시절 기록이 넘어간 노선을 채우지 않는다', skip: _skip, () {
    final network = rig.network;
    final byEdge = <String, List<NetAttr>>{};
    for (final attr in network.data.attrs) {
      (byEdge[attr.edgeId] ??= []).add(attr);
    }
    const today = '2026-11-02';
    var checked = 0;
    for (final MapEntry(key: edge, value: attrs) in byEdge.entries) {
      final split = [
        for (final attr in attrs)
          for (final other in attrs)
            if (attr.lineageId == other.lineageId &&
                attr.carryoverGroup != other.carryoverGroup &&
                other.period.toHi == DateSpan.maxDate)
              (attr, other),
      ];
      if (split.isEmpty) continue;
      final (old, now) = split.first;
      final on = network.unitOf(old.lineId, edge, carryover: true);
      final off = network.unitOf(old.lineId, edge, carryover: false);
      if (on == null || off == null || !on.normal) continue;
      Score? line({required bool carryover, required int unit}) => scoreTable(
            network,
            hits: {unit: null},
            basis: const BasisCurrent(),
            carryover: carryover,
            today: today,
          ).byLine[now.lineId];
      expect(line(carryover: true, unit: on.n)?.numUnits ?? 0, greaterThan(0), reason: edge);
      expect(line(carryover: false, unit: off.n)?.numUnits ?? 0, 0, reason: edge);
      if (++checked >= 40) break;
    }
    expect(checked, 40);
  });

  testWidgets('지선 역에서 칩을 바꿔 본선 역을 고르면 분기역에서 나눠 저장한다', (tester) async {
    final network = rig.network;
    var tried = 0;
    final interpreter = RideInterpreter(network);
    for (final branch in network.routes.values.where((r) => r.role != 'main')) {
      final routes = network.routesOfLine(branch.lineId);
      final main = routes.firstWhere((id) => network.routes[id]!.role == 'main', orElse: () => '');
      if (main.isEmpty) continue;
      final onMain = {for (final stop in network.stops(main)) stop.node};
      final onBranch = network.stops(branch.id).where((s) => network.isShown(s.node)).toList();
      if (onBranch.every((s) => onMain.contains(s.node))) continue;
      final container = rig.container();
      addTearDown(container.dispose);
      final session = container.read(recordSessionProvider.notifier);
      await tester.runAsync(
        () => session.open(lineId: branch.lineId, routeId: branch.id, dateUnknown: true),
      );
      final start = container.read(recordSessionProvider).rows
          .where((row) => row.selectable && !onMain.contains(row.node))
          .firstOrNull;
      if (start == null) continue;
      session.tap(start);
      await tester.runAsync(() => session.selectRoute(main));
      final state = container.read(recordSessionProvider);
      expect(state.from?.node, start.node, reason: '칩을 바꿔도 출발역이 남는다');
      final end = state.rows.where((row) => row.selectable).toList();
      if (end.isEmpty) continue;
      session.tap(end.last);
      final preview = container.read(recordSessionProvider).preview;
      if (preview == null || !preview.saved) continue;
      // 본선과 겹치는 계통은 한 구간으로 끝날 수 있다
      final outcome = await tester.runAsync(session.save);
      final done = outcome! as SaveDone;
      final ride = done.change.after.single as Ride;
      expect(ride.legs.length, preview.legs.length, reason: branch.id);
      // 날짜 모름으로 옛 경로가 따로 있는 구간(東北本線 옛 千曳)을 지나면 경로를 되묻는다 (ARCHITECTURE §7.2)
      final status = interpreter.ride(ride).status;
      expect(status, anyOf(ResolveStatus.ok, ResolveStatus.needsInput), reason: branch.id);
      if (status == ResolveStatus.ok) {
        expect((interpreter.ride(ride).km10 ?? 0) * 100, closeTo(preview.meters!, 100), reason: branch.id);
      }
      await tester.runAsync(
        () => rig.session.records.apply(Change(before: [ride], after: [ride.withDeletedAt(9999999)])),
      );
      if (preview.legs.length > 1) tried++;
    }
    // ignore: avoid_print
    print('계통 넘기: $tried개 지선');
    expect(tried, greaterThan(20));
  }, skip: _skip != null);

  testWidgets('닫힌 계통은 맨 위와 맨 아래 같은 역을 고르면 한 바퀴이고 끝 줄이 돌아옴이다', (tester) async {
    for (final route in rig.network.routes.values.where((r) => r.closed)) {
      final container = rig.container();
      addTearDown(container.dispose);
      final session = container.read(recordSessionProvider.notifier);
      await tester.runAsync(
        () => session.open(lineId: route.lineId, routeId: route.id, dateUnknown: true),
      );
      final state = container.read(recordSessionProvider);
      final rows = state.rows.where((row) => row.selectable).toList();
      final pairs = [
        for (final (at, row) in rows.indexed)
          for (final later in rows.skip(at + 1))
            if (later.node == row.node) (row, later),
      ];
      expect(pairs, isNotEmpty, reason: route.id);
      final (top, bottom) = pairs.first;
      session
        ..tap(top)
        ..tap(bottom);
      final picked = container.read(recordSessionProvider);
      expect(picked.isLap, isTrue, reason: route.id);
      expect(picked.ridePreview, isNotNull, reason: '${route.id} 한 바퀴를 저장할 수 있어야 한다');
      final lines = picked.lines.whereType<StopLine>();
      expect(lines.where((line) => line.returnsTo != null), isNotEmpty, reason: route.id);
    }
  }, skip: _skip != null);

  testWidgets('역 선택기에서 두 바퀴를 저장하면 실패로 보이지 않고 한 건만 남는다', skip: _skip != null, (tester) async {
    final container = rig.container();
    addTearDown(container.dispose);
    final network = rig.network;
    final route = network.routes.values.firstWhere((r) => r.closed);
    final session = container.read(recordSessionProvider.notifier);
    await tester.runAsync(
      () => session.open(lineId: route.lineId, routeId: route.id, dateUnknown: true),
    );
    final row = container.read(recordSessionProvider).rows.firstWhere((r) => r.selectable);
    session.tap(row);
    session.pickLap();
    session.setLaps(2);
    await tester.runAsync(() => session.setDate(null));
    expect(container.read(recordSessionProvider).laps, 2, reason: '날짜만 바꾸면 바퀴 수를 그대로 둔다');
    final outcome = (await tester.runAsync(session.save))!;
    expect(outcome, isA<SaveDone>());
    final done = outcome as SaveDone;
    final ride = done.change.after.single as Ride;
    expect(ride.legs.length, 2);
    final one = RideInterpreter(network).ride(ride).km10!;
    expect(done.ticket.meters, closeTo(one * 100, 100));
    await tester.runAsync(
      () => rig.session.records.apply(Change(before: [ride], after: [ride.withDeletedAt(9999999)])),
    );
  });

  testWidgets('운행 계통 고리는 짧은 쪽이 기본이고 한 바퀴와 횟수를 저장하며 없던 날은 못 고른다', skip: _skip != null, (tester) async {
    final container = rig.container();
    addTearDown(container.dispose);
    final sub = container.listen(serviceSessionProvider, (_, _) {});
    addTearDown(sub.close);
    final notifier = container.read(serviceSessionProvider.notifier);
    await tester.runAsync(() => notifier.open('s_yamanote_loop'));
    final stops = container.read(serviceSessionProvider).stops;
    final tokyo = stops.firstWhere((s) => s.node == 'n_tokyo');
    final kanda = stops.firstWhere((s) => s.node == 'n_kanda_chuo_main');
    notifier
      ..tap(tokyo)
      ..tap(kanda);
    var state = container.read(serviceSessionProvider);
    expect(state.ways, isNotNull);
    expect(state.meters, lessThan(3000), reason: '기본은 짧은 쪽이다');
    notifier.setUp(!(state.up ?? true));
    state = container.read(serviceSessionProvider);
    expect(state.meters, greaterThan(30000));
    notifier
      ..clear()
      ..tap(tokyo);
    expect(notifier.asksLap(tokyo), isTrue);
    notifier
      ..pickLap()
      ..setLaps(2);
    state = container.read(serviceSessionProvider);
    final once = state.legs!.length ~/ 2;
    expect(once, greaterThanOrEqualTo(3));
    expect((state.meters! / 1000).round(), closeTo(69, 2), reason: '일주 34.5km를 두 번');
    final saved = (await tester.runAsync(notifier.save))! as ServiceSaved;
    final ride = saved.change.after.single as Ride;
    expect(ride.serviceId?.value, 's_yamanote_loop');
    await tester.runAsync(
      () => rig.session.records.apply(Change(before: [ride], after: [ride.withDeletedAt(9999999)])),
    );
    await tester.runAsync(() => notifier.open('s_ueno_tokyo'));
    notifier.setDate('2000-01-01');
    state = container.read(serviceSessionProvider);
    expect(state.open, isEmpty, reason: '2015년 개통 전이다');
    notifier.tap(state.stops.first);
    expect(container.read(serviceSessionProvider).from, isNull);
    // 고른 구간을 그날 탈 수 없으면 날짜를 바꾸지 않는다. 고른 역과 원래 날짜는 그대로다 (DESIGN §8.0.1)
    notifier.setDate(null);
    state = container.read(serviceSessionProvider);
    notifier
      ..tap(state.stops.first)
      ..tap(state.stops.last);
    final picked = container.read(serviceSessionProvider);
    expect(picked.legs, isNotNull);
    expect(notifier.setDate('2000-01-01'), isTrue);
    state = container.read(serviceSessionProvider);
    expect(state.dateInput, isNull);
    expect(state.from?.node, picked.from?.node);
    expect(state.to?.node, picked.to?.node);
    expect(state.legs, isNotNull);
    // 기준일 이전은 기록 범위 밖이라 받고, 날짜 모름처럼 모든 역을 고를 수 있다
    expect(notifier.setDate('1949-05-05'), isFalse);
    state = container.read(serviceSessionProvider);
    expect(state.dateInput, '1949-05-05');
    expect(state.to?.node, picked.to?.node);
  });

  testWidgets('이름이 공식 노선과 같은 운행 계통은 검색 결과에 범위를 붙인다', skip: _skip != null, (tester) async {
    final container = rig.container();
    addTearDown(container.dispose);
    final hits = (await tester.runAsync(() => container.read(lineSearchProvider('高崎線').future)))!;
    final service = hits.singleWhere((row) => row.serviceId == 's_takasaki');
    final line = hits.firstWhere((row) => row.lineId == 'l_takasaki_line');
    expect(service.title, isNot(line.title));
    expect(service.title, startsWith(line.title));
    expect(service.title, contains('~'));
  });

  testWidgets('검색: 노선 한정 이름 新一宮는 그 노선 줄이 맨 위이고, 다른 노선 줄에는 맞은 이름을 붙인다 (E1·E4)', skip: _skip != null,
      (tester) async {
    for (final (locale, text, title, line) in [
      (AppLocale.ja, '新一宮', '新一宮', '名鉄一宮'),
      (AppLocale.ko, '신이치노미야', '신이치노미야', '메이테츠이치노미야'),
      (AppLocale.ko, '新一宮', '신이치노미야', '메이테츠이치노미야'),
      (AppLocale.en, 'Shin-ichinomiya', 'Shin-Ichinomiya', 'Meitetsu Ichinomiya'),
    ]) {
      LocaleSettings.setLocaleSync(locale);
      addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
      final container = rig.container(locale: locale);
      addTearDown(container.dispose);
      final rows = (await tester.runAsync(() => container.read(lineSearchProvider(text).future)))!
          .where((row) => row.fromNode == 'n_meitetsu_ichinomiya')
          .toList();
      expect(rows.first.title, title, reason: '$locale');
      expect(rows.first.lineId, 'l_okoshi_line', reason: '$locale');
      expect(rows.first.subtitle, isNot(contains(title)), reason: '$locale 제목이 곧 맞은 이름');
      final others = rows.skip(1).toList();
      expect(others, isNotEmpty, reason: '$locale');
      for (final row in others) {
        expect(row.title, line, reason: '$locale');
        expect(row.subtitle, endsWith(' · $title'), reason: '$locale');
      }
    }
  });

  testWidgets('검색: 옛 이름·별칭으로만 맞으면 부제에 까닭을 붙이고, 지금 이름으로 맞으면 붙이지 않는다 (E2)', skip: _skip != null,
      (tester) async {
    for (final (locale, old) in [
      (AppLocale.ko, '옛 이름 테도리유엔'),
      (AppLocale.en, 'formerly Tedoriyuen'),
      (AppLocale.ja, '旧 手取遊園'),
    ]) {
      LocaleSettings.setLocaleSync(locale);
      addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
      final container = rig.container(locale: locale);
      addTearDown(container.dispose);
      Future<List<SearchRow>> find(String text) async =>
          (await tester.runAsync(() => container.read(lineSearchProvider(text).future)))!;
      final tedori = (await find('手取遊園')).where((row) => row.fromNode == 'n_tedori_onsen').toList();
      expect(tedori, isNotEmpty, reason: '$locale');
      for (final row in tedori) {
        expect(row.subtitle, endsWith(' · $old'), reason: '$locale');
      }
      final yui = (await find('ゆいレール')).singleWhere((row) => row.lineId == 'l_okinawa_urban_monorail_line');
      expect(yui.subtitle, endsWith('ゆいレール'), reason: '$locale');
      for (final text in ['大曽根', 'おおぞね', 'Ozone']) {
        final ozone = (await find(text)).where((row) => row.fromNode == 'n_ozone').toList();
        expect(ozone, isNotEmpty, reason: '$locale $text');
        for (final row in ozone) {
          expect(row.subtitle, isNot(contains(' · ')), reason: '$locale $text: ${row.subtitle}');
        }
      }
    }
  });

  testWidgets('운행 계통 화면은 탑승일 판의 정차역만 보이고 저장 분해와 km는 공식 노선 전체다', skip: _skip != null, (tester) async {
    // 판 데이터에 정차역이 아직 없어 츄오 쾌속선에 가짜 두 판을 둔다. 1986년 판은 代々木(노선이 바뀌는 역)에 서지 않는다
    final real = rig.network.data.services.firstWhere((s) => s.id == 's_chuo_rapid');
    final fake = NetService(id: real.id, closed: real.closed, editions: [
      NetServiceEdition(
        parts: real.parts,
        stops: const {'n_tokyo', 'n_shinjuku', 'n_takao'},
        period: const NetPeriod.fromRow(fromLo: '1980-01-01', fromHi: '1980-01-01', toLo: '1986-03-03', toHi: '1986-03-03'),
      ),
      NetServiceEdition(
        parts: real.parts,
        stops: const {'n_tokyo', 'n_kanda_chuo_main', 'n_ochanomizu', 'n_yotsuya', 'n_shinjuku', 'n_takao'},
        period: const NetPeriod.fromRow(fromLo: '1986-03-03', fromHi: '1986-03-03', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate),
      ),
    ]);
    final data = rig.network.data;
    final network = Network(NetworkData(
      routes: data.routes,
      edges: data.edges,
      routeEdges: data.routeEdges,
      stops: data.stops,
      attrs: data.attrs,
      lives: data.lives,
      units: data.units,
      publicNodes: data.publicNodes,
      nodeGroups: data.nodeGroups,
      groupNumbers: data.groupNumbers,
      services: [for (final s in data.services) s.id == fake.id ? fake : s],
      operators: data.operators,
      lineOrder: data.lineOrder,
      edgePrefs: data.edgePrefs,
      eraMeters: data.eraMeters,
    ));
    final container = rig.container(net: network);
    addTearDown(container.dispose);
    final sub = container.listen(serviceSessionProvider, (_, _) {});
    addTearDown(sub.close);
    final notifier = container.read(serviceSessionProvider.notifier);
    await tester.runAsync(() => notifier.open('s_chuo_rapid'));
    var state = container.read(serviceSessionProvider);
    List<String> nodes(List<ServiceStop> stops) => [for (final stop in stops) stop.node];
    expect(nodes(state.stops), ['n_tokyo', 'n_kanda_chuo_main', 'n_ochanomizu', 'n_yotsuya', 'n_shinjuku', 'n_takao']);
    expect(state.all.length, greaterThan(state.stops.length));
    ServiceStop at(String node) => container.read(serviceSessionProvider).stops.firstWhere((s) => s.node == node);
    notifier.tap(at('n_tokyo'));
    // 거리 힌트도 서는 역만 센다
    expect(container.read(serviceSessionProvider).stopsAway(at('n_shinjuku')), 4);
    notifier.tap(at('n_shinjuku'));
    state = container.read(serviceSessionProvider);
    expect(nodes(state.path), ['n_tokyo', 'n_kanda_chuo_main', 'n_ochanomizu', 'n_yotsuya', 'n_shinjuku']);
    expect(state.covers(3), isTrue);
    expect(state.covers(4), isFalse);
    // 서지 않는 代々木에서도 노선이 바뀐다. 모든 역에 서던 옛 동작과 분해·km가 같다
    expect([for (final leg in state.legs!) leg.routeId.value], [
      'r_tohoku_main_line',
      'r_chuo_main_line_kanda_yoyogi',
      'r_yamanote_line',
    ]);
    expect([for (final row in state.summary) row.km10], [13, 83, 7]);
    final splitter = ServiceSplitter(rig.network);
    final old = splitter.stops(real, null);
    final oldLegs = splitter.legs(real, old, old.firstWhere((s) => s.node == 'n_tokyo'), old.firstWhere((s) => s.node == 'n_shinjuku'),
        date: null, lineName: (id) => id, nodeName: (node) => node)!;
    expect([for (final leg in state.legs!) (leg.routeId, leg.fromNode, leg.toNode)],
        [for (final leg in oldLegs) (leg.routeId, leg.fromNode, leg.toNode)]);
    expect(state.meters, interpreter(rig.network, oldLegs).km10! * 100);

    // 1985년이면 1985년 판의 정차역이다. 고른 두 역이 그 판에도 서므로 날짜를 받는다
    expect(notifier.setDate('1985-06-01'), isFalse);
    state = container.read(serviceSessionProvider);
    expect(nodes(state.stops), ['n_tokyo', 'n_shinjuku', 'n_takao']);
    expect(state.from?.node, 'n_tokyo');
    expect(state.to?.node, 'n_shinjuku');
    expect(state.legs, hasLength(3));
    // 어느 판에도 없는 날짜는 받지 않는다
    expect(notifier.setDate('1975-01-01'), isTrue);
    expect(container.read(serviceSessionProvider).dateInput, '1985-06-01');
    notifier.clear();
    notifier.setDate('1975-01-01');
    state = container.read(serviceSessionProvider);
    expect(state.open, isEmpty, reason: '그 날짜에 운행하지 않던 운행 계통');
    expect(nodes(state.stops), hasLength(6), reason: '화면은 마지막 판을 그린다');
    // 날짜 모름이면 지금 판이다
    notifier.setDate(null);
    expect(nodes(container.read(serviceSessionProvider).stops), hasLength(6));
  });

  // 9회차 4차 점검 R4B-04: 고른 뒤 날짜를 바꿔도 저장 이름표는 그날 이름이다
  testWidgets('운행 계통: 구간을 고른 뒤 날짜를 바꿔도 날짜를 먼저 바꾼 것과 같은 이름으로 저장된다', skip: _skip != null, (tester) async {
    // 中央線快速의 高尾는 1961년까지 浅川였다
    const service = 's_chuo_rapid', day = '1960-01-01';
    Future<(ServiceSessionState, Ride)> run({required bool dateFirst}) async {
      final container = rig.container();
      addTearDown(container.dispose);
      final sub = container.listen(serviceSessionProvider, (_, _) {});
      addTearDown(sub.close);
      final notifier = container.read(serviceSessionProvider.notifier);
      ServiceSessionState state() => container.read(serviceSessionProvider);
      void pick() {
        final open = state().stops.where((stop) => state().open.contains(stop.node)).toList();
        notifier.tap(open.firstWhere((stop) => stop.node == 'n_tokyo'));
        notifier.tap(open.firstWhere((stop) => stop.node == 'n_takao'));
      }

      return (await tester.runAsync(() async {
        expect(await notifier.open(service), isTrue);
        if (dateFirst) {
          expect(notifier.setDate(day), isFalse);
          await notifier.renamed;
          pick();
        } else {
          pick();
          expect(notifier.setDate(day), isFalse);
        }
        // 이름 읽기가 끝나기 전에 저장해도 그날 이름을 기다려 저장한다
        final saved = (await notifier.save())! as ServiceSaved;
        final ride = saved.change.after.single as Ride;
        expect(saved.ticket.toName, ride.legs.last.toLabel);
        await rig.session.records.apply(Change(before: [ride], after: [ride.withDeletedAt(9999999)]));
        return (state(), ride);
      }))!;
    }

    final (first, a) = await run(dateFirst: true);
    final (second, b) = await run(dateFirst: false);
    expect(a.legs.last.toLabel, first.nameOf('n_takao'));
    expect(a.legs.last.toLabel, isNot('타카오'), reason: '1960년의 이름(浅川)이다');
    expect([for (final leg in b.legs) (leg.lineLabel, leg.fromLabel, leg.toLabel)], [for (final leg in a.legs) (leg.lineLabel, leg.fromLabel, leg.toLabel)]);
    expect(second.legs!.last.toLabel, a.legs.last.toLabel, reason: '화면의 구간도 그날 이름으로 다시 구워진다');
  });

  // 9회차 4차 점검 R4B-19
  testWidgets('운행 계통: 이 판에 없는 ID는 던지지 않고 거짓이며, 추정 km 역에 닿는 승차권은 물음표를 단다', skip: _skip != null, (tester) async {
    final container = rig.container();
    addTearDown(container.dispose);
    final sub = container.listen(serviceSessionProvider, (_, _) {});
    addTearDown(sub.close);
    final notifier = container.read(serviceSessionProvider.notifier);
    ServiceSessionState state() => container.read(serviceSessionProvider);
    expect(await tester.runAsync(() => notifier.open('s_없는_계통')), isFalse);
    expect(state().service, isNull);
    // 날짜 모름에서 추정 km 역에 서는 첫 운행 계통
    final network = rig.network;
    ServiceSaved? saved;
    for (final service in network.data.services) {
      await tester.runAsync(() async {
        await notifier.open(service.id);
        if (notifier.setDate(null)) return;
        await notifier.renamed;
      });
      final open = state().stops.where((stop) => state().open.contains(stop.node)).toList();
      final at = open.indexWhere((stop) => network.kmEstimatedOn(network.routes[stop.route]?.lineId, stop.node));
      if (at < 0 || open.length < 2) continue;
      // 정한 km 역끼리는 물음표가 없다
      final exact = open.where((stop) => !network.kmEstimatedOn(network.routes[stop.route]?.lineId, stop.node)).toList();
      notifier.tap(open[at]);
      notifier.tap(at > 0 ? open[at - 1] : open[at + 1]);
      if (state().legs == null || !notifier.kmEstimated) continue;
      saved = (await tester.runAsync(notifier.save)) as ServiceSaved?;
      if (saved == null) continue;
      final ride = saved.change.after.single as Ride;
      await tester.runAsync(() => rig.session.records.apply(Change(before: [ride], after: [ride.withDeletedAt(9999999)])));
      if (exact.length >= 2) {
        notifier.clear();
        notifier.tap(exact[0]);
        notifier.tap(exact[1]);
        if (state().legs != null) expect(notifier.kmEstimated, isFalse, reason: service.id);
      }
      break;
    }
    if (saved == null) {
      // ignore: avoid_print
      print('추정 km 역에 서는 운행 계통이 이 판에 없다');
      return;
    }
    expect(saved.ticket.kmEstimated, isTrue);
  });

  testWidgets('분기로 넘어가면 고른 역이 지워지고 뒤로 가면 직전 노선으로 돌아온다', skip: _skip != null, (tester) async {
    final container = rig.container();
    addTearDown(container.dispose);
    final session = container.read(recordSessionProvider.notifier);
    final start = rig.line('소야 본선');
    await tester.runAsync(() => session.open(lineId: start, dateUnknown: true));
    var state = container.read(recordSessionProvider);
    final branch = state.lines.whereType<BranchLine>().firstWhere((b) => session.canOpen(b.item.link.otherLineId));
    final route = state.routeId;
    session.tap(state.rows.firstWhere((r) => r.selectable));
    await tester.runAsync(() => session.jumpTo(branch.item.link, branch.at));
    state = container.read(recordSessionProvider);
    expect(state.lineId, branch.item.link.otherLineId);
    expect(state.from, isNull, reason: '고른 역은 넘어가며 지워진다');
    expect(state.depth, 1);
    expect(state.rows.any((r) => r.seq == state.focus && r.node == branch.at.node), isTrue);
    expect(await tester.runAsync(session.jumpBack), isTrue);
    state = container.read(recordSessionProvider);
    expect((state.lineId, state.routeId), (start, route));
    expect(state.depth, 0);
    expect(await tester.runAsync(session.jumpBack), isFalse, reason: '더 돌아갈 곳이 없으면 화면을 닫는다');
  });

  test('두 바퀴 기록은 같은 구간을 두 번 지나도 저장된다', skip: _skip, () async {
    final network = rig.network;
    final route = network.routes.values.firstWhere((r) => r.closed);
    final start = network.stops(route.id).firstWhere((s) => network.isShown(s.node)).node;
    RideLeg lap(int seq) => RideLeg(
          seq: seq,
          lineId: LineId(route.lineId),
          routeId: RouteId(route.id),
          fromNode: NodeId(start),
          toNode: NodeId(start),
          direction: seqUp,
          lineLabel: 'l',
          fromLabel: 'a',
          toLabel: 'a',
        );
    final ride = Ride(
      rideId: const RideId('laps'),
      legs: [lap(0), lap(1)],
      datasetVersion: rig.session.pack.edition,
      createdAt: 5,
      updatedAt: 5,
      deviceId: 'd',
    );
    final one = RideInterpreter(network).ride(
      Ride(
        rideId: const RideId('one'),
        legs: [lap(0)],
        datasetVersion: 'v',
        createdAt: 5,
        updatedAt: 5,
        deviceId: 'd',
      ),
    );
    final two = RideInterpreter(network).ride(ride);
    expect(two.km10, one.km10! * 2);
    await rig.session.records.apply(Change(before: const [], after: [ride]));
    await rig.session.records.apply(Change(before: [ride], after: [ride.withDeletedAt(9999999)]));
  });

  group('노선 상세', () {
    late String lineId;

    setUp(() => lineId = rig.line('난부선'));

    Future<ProviderContainer> show(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final container = rig.container();
      addTearDown(container.dispose);
      await tester.pumpWidget(_app(container, lineId));
      await tester.runAsync(() => container.read(lineStopNamesProvider(lineId).future));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await _frames(tester, 10);
      return container;
    }

    Future<void> settle(WidgetTester tester) async {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await _frames(tester, 10);
    }

    tearDown(() async {
      final live = await rig.rides();
      await rig.session.records.apply(
        Change(before: live, after: [for (final r in live) r.withDeletedAt(9999999)]),
      );
    });

    testWidgets('구간을 누르면 기록이 잘리고 되돌리기로 돌아온다', skip: _skip != null, (tester) async {
      await tester.runAsync(
        () => rig.session.records.apply(
          Change(before: const [], after: [rig.ride('whole', lineId, 0, 4, date: '2024-05-05')]),
        ),
      );
      final container = await show(tester);
      await settle(tester);
      final diagram = container.read(lineDiagramProvider(lineId)).value!;
      expect(diagram.routes.first.sections.take(4).every((s) => s.ridden), isTrue);
      // 기록이 있으면 머리에 「이 노선의 기록 · n건」 줄이 하나 더 있다
      expect(find.text('이 노선의 기록 · 1건'), findsOneWidget);
      final second = diagram.routes.first.sections[1];
      await tester.tap(find.byKey(ValueKey('line-section-${second.from}-${second.to}')));
      await settle(tester);
      final after = (await tester.runAsync(rig.rides))!;
      final live = [for (final r in after) if (!r.isDeleted) r];
      expect(live.length, greaterThanOrEqualTo(1));
      expect(after.where((r) => r.rideId.value == 'whole').single.dateInput, '2024-05-05');
      for (final piece in live) {
        expect(piece.dateInput, '2024-05-05');
        expect(piece.note, '메모');
      }
      expect(findShownContaining('기록 1건 수정'), findsOneWidget);
      await tester.tap(find.text('되돌리기'));
      await settle(tester);
      final back = (await tester.runAsync(rig.rides))!.where((r) => !r.isDeleted).toList();
      expect(back.single.rideId.value, 'whole');
      expect(back.single.legs.single.toNode, rig.ride('x', lineId, 0, 4).legs.single.toNode);
    });

    testWidgets('끈 구간을 다시 켜면 날짜째 되살아나고 없으면 날짜 없는 기록이 된다', skip: _skip != null, (tester) async {
      await tester.runAsync(
        () => rig.session.records.apply(
          Change(before: const [], after: [rig.ride('whole', lineId, 0, 3, date: '2024-05-05')]),
        ),
      );
      final container = await show(tester);
      await settle(tester);
      final commands = container.read(sectionCommandsProvider);
      final section = container.read(lineDiagramProvider(lineId)).value!.routes.first.sections[1];
      final off = await tester.runAsync(() => commands.turnOff(lineId, [section]));
      expect(off, isA<SectionOff>());
      await settle(tester);
      final fresh = container.read(lineDiagramProvider(lineId)).value!.routes.first.sections;
      expect(fresh[1].ridden, isFalse);
      final on = await tester.runAsync(() => commands.turnOn(lineId, [fresh[1]]));
      expect((on! as SectionOn).restored, isTrue);
      await settle(tester);
      var live = (await tester.runAsync(rig.rides))!.where((r) => !r.isDeleted).toList();
      expect(live.every((r) => r.dateInput == '2024-05-05'), isTrue);
      final far = container.read(lineDiagramProvider(lineId)).value!.routes.first.sections[6];
      final made = await tester.runAsync(() => commands.turnOn(lineId, [far]));
      expect((made! as SectionOn).restored, isFalse);
      // 저장이 깨운 화면 쿼리를 먼저 돌린다(첫 켜기와 같다). 탄 기록 쿼리는 이제 ride 표도 지켜본다
      await settle(tester);
      live = (await tester.runAsync(rig.rides))!.where((r) => !r.isDeleted).toList();
      final undated = live.singleWhere((r) => r.dateInput == null);
      expect((undated.fromAlighted, undated.toAlighted), (false, false));
    });

    // 노선 기록 삭제 (DESIGN §8.2 삭제 확인, 2026-12-22)
    Finder shown(String text) => find.byWidgetPredicate((w) => w is Text && spoken(w.data ?? '') == text);
    const confirm = ValueKey('confirm-delete');

    /// 난부선 안에서만 탄 기록 하나와, 도카이도 본선까지 이어진 기록 하나, 앞날의 기록 하나.
    List<Ride> three() {
      Ride withLegs(Ride ride, List<RideLeg> legs) => Ride(
            rideId: ride.rideId,
            legs: legs,
            datasetVersion: ride.datasetVersion,
            createdAt: ride.createdAt,
            updatedAt: ride.updatedAt,
            deviceId: ride.deviceId,
            dateInput: ride.dateInput,
          );
      final through = rig.ride('through', lineId, 3, 0, date: '2024-05-06');
      final kawasaki = through.legs.single.toNode;
      return [
        rig.ride('inside', lineId, 4, 6, date: '2024-05-05'),
        withLegs(through, [
          through.legs.single,
          RideLeg(
            seq: 1,
            lineId: const LineId('l_tokaido_main_line'),
            routeId: const RouteId('r_tokaido_main_line'),
            fromNode: kawasaki,
            toNode: const NodeId('n_yokohama'),
            lineLabel: '도카이도 본선',
            fromLabel: '가',
            toLabel: '나',
          ),
        ]),
        rig.ride('later', lineId, 0, 2, date: '2099-01-01'),
      ];
    }

    Future<void> openClear(WidgetTester tester, {String item = '이 노선 탑승 기록 모두 지우기'}) async {
      await tester.tap(find.byType(PopupMenuButton<void>));
      await tester.pumpAndSettle();
      await tester.tap(find.text(item));
      await settle(tester);
      await tester.pumpAndSettle();
    }

    Future<Map<String, Ride>> live(WidgetTester tester) async =>
        {for (final r in (await tester.runAsync(rig.rides))!) if (!r.isDeleted) r.rideId.value: r};

    testWidgets('노선 기록 모두 지우기는 먼저 묻는다: 건수와 이 노선 구간만 잘릴 건수를 밝히고, 취소하면 그대로다', skip: _skip != null, (tester) async {
      await tester.runAsync(() => rig.session.records.apply(Change(before: const [], after: three())));
      await show(tester);
      await settle(tester);
      await openClear(tester);
      expect(shown('노선 기록 삭제'), findsOneWidget);
      expect(shown('난부선 · 기록 2건'), findsOneWidget, reason: '예정 기록은 세지 않는다');
      expect(shown('그중 1건은 이 노선 구간만 삭제, 나머지 유지'), findsOneWidget);
      expect(shown('삭제 후 30일간 복원 가능'), findsOneWidget);
      await tester.tap(find.text('취소'));
      await settle(tester);
      expect((await live(tester)).keys.toSet(), {'inside', 'through', 'later'});
      expect(findShownContaining('삭제됨'), findsNothing);

      await openClear(tester);
      await tester.tap(find.byKey(confirm));
      await settle(tester);
      final left = await live(tester);
      // 통째로 이 노선인 기록은 지워지고, 이어진 기록은 도카이도 본선 구간만 남고, 예정 기록은 그대로다
      expect(left.containsKey('inside'), isFalse);
      expect(left['later']!.legs.single.lineId.value, lineId);
      final rest = [for (final r in left.values) if (r.rideId.value != 'later') r];
      expect(rest.single.legs.map((leg) => leg.lineId.value), ['l_tokaido_main_line']);
      expect(findShownContaining('기록 2건 삭제됨'), findsOneWidget, reason: '확인 창의 건수와 같다');
      await tester.tap(find.text('되돌리기'));
      await settle(tester);
      final back = await live(tester);
      expect(back.keys.toSet(), {'inside', 'through', 'later'});
      expect(back['through']!.legs, hasLength(2));
    });

    testWidgets('노선 기록 모두 지우기는 확인 필요 기록도 지운다: 창의 건수·지운 기록·알림이 같고, 다른 노선까지 이어진 확인 필요 기록은 그대로다', skip: _skip != null, (tester) async {
      // 이 노선에 없는 역까지 탔다고 적혀 구간을 칠하지 못하는 기록
      Ride lost(String id, {bool through = false, String date = '2024-05-07'}) {
        final base = rig.ride(id, lineId, 3, 0, date: date);
        final first = base.legs.single;
        RideLeg leg(int seq, String line, String route, NodeId from, String to) => RideLeg(
              seq: seq,
              lineId: LineId(line),
              routeId: RouteId(route),
              fromNode: from,
              toNode: NodeId(to),
              lineLabel: '노선',
              fromLabel: '가',
              toLabel: '나',
            );
        return Ride(
          rideId: base.rideId,
          legs: [
            leg(0, lineId, first.routeId.value, first.fromNode, 'n_yokohama'),
            if (through) leg(1, 'l_tokaido_main_line', 'r_tokaido_main_line', const NodeId('n_yokohama'), 'n_tachikawa'),
          ],
          datasetVersion: base.datasetVersion,
          createdAt: 1000,
          updatedAt: 1000,
          deviceId: 'd',
          dateInput: date,
        );
      }

      // 칠한 구간이 하나도 없어도 지울 수 있다
      await tester.runAsync(() => rig.session.records.apply(Change(before: const [], after: [lost('alone')])));
      await show(tester);
      await settle(tester);
      await openClear(tester);
      expect(shown('난부선 · 기록 1건'), findsOneWidget);
      await tester.tap(find.byKey(confirm));
      await settle(tester);
      expect(await live(tester), isEmpty);
      expect(findShownContaining('기록 1건 삭제됨'), findsOneWidget);

      await tester.runAsync(() => rig.session.records.apply(Change(
            before: const [],
            after: [three().first, lost('check'), lost('through check', through: true), lost('later check', date: '2099-01-01')],
          )));
      await settle(tester);
      await openClear(tester);
      expect(shown('난부선 · 기록 2건'), findsOneWidget);
      await tester.tap(find.byKey(confirm));
      await settle(tester);
      expect((await live(tester)).keys.toSet(), {'through check', 'later check'});
      expect(findShownContaining('기록 2건 삭제됨'), findsOneWidget);
      await tester.tap(find.text('되돌리기').last);
      await settle(tester);
      expect((await live(tester)).keys.toSet(), {'inside', 'check', 'through check', 'later check'});
    });

    testWidgets('노선 기록 창: 잘릴 기록이 없으면 그 줄이 없고, 떠 있는 동안 들어온 기록은 지우지 않는다', skip: _skip != null, (tester) async {
      await tester.runAsync(() => rig.session.records.apply(Change(before: const [], after: [three().first])));
      await show(tester);
      await settle(tester);
      await openClear(tester);
      expect(shown('난부선 · 기록 1건'), findsOneWidget);
      expect(findShownContaining('이 노선 구간만'), findsNothing);
      await tester.runAsync(
        () => rig.session.records.apply(Change(before: const [], after: [rig.ride('new', lineId, 4, 6, date: '2024-06-01')])),
      );
      await tester.tap(find.byKey(confirm));
      await settle(tester);
      expect((await live(tester)).keys, ['new']);
    });

    testWidgets('노선 기록 창: 탄 구간이 없거나 자를 수 없으면 묻지 않는다', skip: _skip != null, (tester) async {
      await show(tester);
      await settle(tester);
      await openClear(tester);
      expect(find.byKey(confirm), findsNothing);

      // 枇杷島分岐点(역이 아닌 자리)에서 나고야 본선으로 이어진 기록 하나는 이누야마선만 잘라 낼 수 없다
      RideLeg leg(int seq, String line, String route, String from, String to) => RideLeg(
            seq: seq,
            lineId: LineId(line),
            routeId: RouteId(route),
            fromNode: NodeId(from),
            toNode: NodeId(to),
            lineLabel: '노선',
            fromLabel: '가',
            toLabel: '나',
          );
      await tester.runAsync(() => rig.session.records.apply(Change(before: const [], after: [
            Ride(
              rideId: const RideId('branch'),
              legs: [
                leg(0, 'l_nagoya_main_line', 'r_nagoya_main_line', 'n_meitetsu_nagoya', 'n_biwajima_junction'),
                leg(1, 'l_inuyama_line', 'r_inuyama_line', 'n_biwajima_junction', 'n_iwakura_meitetsu'),
              ],
              datasetVersion: rig.session.pack.edition,
              createdAt: 1000,
              updatedAt: 1000,
              deviceId: 'd',
              dateInput: '2024-05-05',
            ),
          ])));
      lineId = 'l_inuyama_line';
      await tester.pumpWidget(const SizedBox());
      await show(tester);
      await settle(tester);
      await openClear(tester);
      expect(find.byKey(confirm), findsNothing);
      expect(findShownContaining('해제 불가'), findsOneWidget);
      expect((await live(tester)).keys, ['branch']);
    });

    for (final locale in AppLocale.values) {
      testWidgets('노선 기록 창은 320dp에서 넘치지 않는다 (${locale.languageCode})', skip: _skip != null, (tester) async {
        final before = LocaleSettings.currentLocale;
        LocaleSettings.setLocaleSync(locale);
        addTearDown(() => LocaleSettings.setLocaleSync(before));
        await tester.runAsync(() => rig.session.records.apply(Change(before: const [], after: three())));
        tester.platformDispatcher.textScaleFactorTestValue = 1.2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final container = rig.container();
        addTearDown(container.dispose);
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(_app(container, lineId, locale: locale));
        await tester.runAsync(() => container.read(lineStopNamesProvider(lineId).future));
        await settle(tester);
        await openClear(tester, item: locale.translations.lineDetail.clear);
        expect(shown(locale.translations.confirmDelete.line), findsOneWidget);
        expect(shown(locale.translations.confirmDelete.lineTrimmed(n: 1)), findsOneWidget);
        expect(tester.getRect(find.byKey(confirm)).right, lessThanOrEqualTo(320));
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('길게 누른 뒤 끌면 여러 구간을 한 번에 켜고 되돌릴 수 있다', skip: _skip != null, (tester) async {
      final container = await show(tester);
      await settle(tester);
      final rows = find.byWidgetPredicate((w) => w.runtimeType.toString() == '_SectionRow');
      final first = tester.getCenter(rows.at(0));
      final third = tester.getCenter(rows.at(2));
      final gesture = await tester.startGesture(first);
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.moveTo(Offset(first.dx, (first.dy + third.dy) / 2));
      await tester.pump(const Duration(milliseconds: 16));
      await gesture.moveTo(third);
      await tester.pump(const Duration(milliseconds: 16));
      await gesture.up();
      await settle(tester);
      final sections = container.read(lineDiagramProvider(lineId)).value!.routes.first.sections;
      expect(sections.take(3).every((s) => s.ridden), isTrue);
      expect(sections[3].ridden, isFalse);
      final live = (await tester.runAsync(rig.rides))!.where((r) => !r.isDeleted).toList();
      expect(live.length, 1, reason: '이어진 구간은 기록 하나다');
      await tester.tap(find.text('되돌리기'));
      await settle(tester);
      expect((await tester.runAsync(rig.rides))!.where((r) => !r.isDeleted), isEmpty);
    });

    testWidgets('켜고 끌 수 없는 자리에서 길게 눌러 끌면 목록이 움직이지 않고 아무 구간도 고르지 않는다', skip: _skip != null, (tester) async {
      await show(tester);
      await settle(tester);
      final rows = find.byWidgetPredicate((w) => w.runtimeType.toString() == '_SectionRow');
      double offset() => tester.state<ScrollableState>(find.byType(Scrollable).first).position.pixels;
      final before = offset(), top = tester.getTopLeft(rows.at(0));
      final gesture = await tester.startGesture(Offset(top.dx + 40, top.dy - 6));
      await tester.pump(const Duration(milliseconds: 600));
      final bottom = tester.getBottomLeft(find.byType(Scaffold).first).dy;
      for (final y in [tester.getCenter(rows.at(1)).dy, bottom - 20, bottom - 10]) {
        await gesture.moveTo(Offset(top.dx + 40, y));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(offset(), before);
      expect([for (final row in tester.widgetList(rows)) (row as dynamic).picked as bool], everyElement(isFalse));
      await gesture.up();
      await settle(tester);
      expect((await tester.runAsync(rig.rides))!.where((r) => !r.isDeleted), isEmpty);
    });

    testWidgets('끝 역 이름은 칸 반을 다 써 오른쪽 끝에 붙고, 접힌 이어짐 단추는 역 이름 왼쪽 끝에 맞으며 km는 첫 줄에 남는다', skip: _skip != null, (tester) async {
      // 좁은 폭·큰 글자로 이어짐 단추가 다음 줄로 접히게 한다
      tester.platformDispatcher.textScaleFactorTestValue = maxTextScale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await show(tester);
      tester.view.physicalSize = const Size(320 * 3, 2532);
      await _frames(tester, 10);
      expect(tester.takeException(), isNull);
      // 진행 막대 아래 양 끝 역: 둘 다 Expanded라 폭이 같고, 끝 역 글은 오른쪽 맞춤이다
      final ends = find.byWidgetPredicate((w) => w is Text && w.maxLines == 2 && w.overflow == TextOverflow.ellipsis);
      final start = tester.getRect(ends.at(0)), end = tester.getRect(ends.at(1));
      expect((tester.widget<Text>(ends.at(1))).textAlign, TextAlign.end);
      expect(end.width, closeTo(start.width, 0.5));
      expect(end.left, greaterThan(160));
      // 역 줄: 이어짐 단추가 있는 줄(남부선 尻手의 지선)이 보일 때까지 내린다
      final wraps = find.ancestor(of: find.byType(TextButton), matching: find.byType(Wrap));
      for (var step = 0; step < 40 && wraps.evaluate().isEmpty; step++) {
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -300), warnIfMissed: false);
        await _frames(tester, 3);
      }
      expect(wraps, findsWidgets);
      var wrapped = 0;
      for (final wrap in wraps.evaluate()) {
        final texts = find.descendant(of: find.byWidget(wrap.widget), matching: find.byType(Text));
        final name = tester.getRect(texts.first);
        for (final button in find.descendant(of: find.byWidget(wrap.widget), matching: find.byType(TextButton)).evaluate()) {
          final box = tester.getRect(find.byWidget(button.widget));
          final label = tester.getRect(find.descendant(of: find.byWidget(button.widget), matching: find.byType(Text)));
          // 왼쪽 안쪽 여백이 없고 눌림 높이는 48 이상이다
          expect(label.left, closeTo(box.left, 0.5));
          expect(box.height, greaterThanOrEqualTo(48));
          if (box.top > name.top + 1) {
            wrapped++;
            expect(box.left, closeTo(name.left, 0.5), reason: '접힌 단추는 역 이름 칸 왼쪽 끝');
          }
        }
        // km는 역 줄 첫 줄(48) 가운데다. 단추가 접혀 줄이 높아져도 아래로 밀리지 않는다
        final row = find.ancestor(of: find.byWidget(wrap.widget), matching: find.byType(Row)).first;
        final km = find.descendant(of: row, matching: find.byWidgetPredicate((w) => w is Text && RegExp(r'^\d+\.\d\??$').hasMatch(w.data ?? '')));
        if (km.evaluate().isNotEmpty) {
          expect(tester.getCenter(km).dy - tester.getRect(row).top, closeTo(24, 1));
        }
      }
      expect(wrapped, greaterThan(0), reason: '시험이 접힌 단추를 실제로 지난다');
    });

    testWidgets('머리에 큰 %, 현행·역대, 구간 km가 나온다', skip: _skip != null, (tester) async {
      await show(tester);
      expect(find.text('현재 구간'), findsOneWidget);
      // 南武線은 폐지 구간이 없어 「폐지 구간 포함」이 현행 줄과 숫자가 같다. 같은 줄을 두 번 보이지 않는다 (14회차)
      expect(find.text('폐지 구간 포함'), findsNothing);
      expect(find.text('이 노선 기록하기'), findsOneWidget);
      expect(find.textContaining('km'), findsWidgets);
      expect(tester.takeException(), isNull);
      // 폐지 구간이 있는 노선(根室本線 富良野–新得)은 두 줄이 다 나온다
      await tester.pumpWidget(const SizedBox());
      lineId = 'l_nemuro_main_line';
      await show(tester);
      expect(find.text('현재 구간'), findsOneWidget);
      expect(find.text('폐지 구간 포함'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    // 승계 켬에서 桐生–間藤는 わたらせ渓谷線 것이라 머리(7.0 km)와 계통 줄이 어긋났다(0 / 44.1). 그 계통은 넘어간 노선으로 안내한다 (10-2회차 D2)
    testWidgets('다른 노선으로 넘어간 계통은 진행률 대신 넘어간 노선을 안내한다 (足尾線 → わたらせ渓谷線)', skip: _skip != null, (tester) async {
      lineId = rig.line('아시오선');
      await show(tester);
      expect(findShown('이관된 노선으로 기록'), findsOneWidget);
      // 이름은 줄바꿈 규칙(noWidow)의 이음표가 들어 있어 빼고 본다
      String plain(String? text) => (text ?? '').replaceAll('\u2060', '').replaceAll('\u00A0', ' ');
      expect(find.byWidgetPredicate((w) => w is Text && plain(w.data).contains('와타라세 계곡선 →')), findsOneWidget);
      expect(findShownContaining('/ 44.1 km'), findsNothing);
      expect(findShownContaining('/ 7.0 km'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('분모 밖 계통의 줄은 0.0 / 0.0 km가 아니라 자체 거리이고, 노선은 집계에 들면 까닭을 적는다', skip: _skip != null, (tester) async {
      // 임시 열차만 다닌 노선: 까닭은 머리에 한 번만 적는다
      lineId = 'l_sendai_rinkai_railway_nishiko_line';
      await show(tester);
      expect(findShownContaining('/ 0.0 km'), findsNothing);
      expect(findShownContaining('0.0 / 2.2 km'), findsOneWidget);
      expect(findShown('전체 통계 제외 노선 · 이 노선 거리만으로 집계'), findsOneWidget);
      expect(findShown('전체 통계 제외 구간 · 이 구간 거리만으로 집계'), findsNothing);
      expect(tester.takeException(), isNull);
      // 집계에 드는 노선의 별선: 그 계통의 줄 아래에 적는다
      await tester.pumpWidget(const SizedBox());
      lineId = 'l_yamanote_line';
      await show(tester);
      expect(findShown('전체 통계 제외 구간 · 이 구간 거리만으로 집계'), findsNothing);
      await tester.tap(find.byType(FilterPill).last);
      await _frames(tester, 6);
      expect(findShownContaining('/ 0.0 km'), findsNothing);
      expect(findShownContaining('/ 1.6 km'), findsOneWidget);
      expect(findShown('전체 통계 제외 구간 · 이 구간 거리만으로 집계'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    // 14회차: 지선 화면의 이어짐 단추가 계통 이름표(「浜川崎支線」 쪽 이름)가 아니라 칩과 같은 「본선 →」이다. 칩 줄은 화면 여백 16에 붙는다(32 아님)
    testWidgets('이어짐 단추의 계통 이름은 칩 이름과 같고(본선 →), 칩 줄 왼쪽은 화면 여백 16이다', skip: _skip != null, (tester) async {
      await show(tester);
      String plain(String? text) => (text ?? '').replaceAll('\u2060', '').replaceAll('\u00A0', ' ').replaceAll('\u200B', '');
      final pills = tester.widgetList<FilterPill>(find.byType(FilterPill)).toList();
      final labels = [for (final pill in pills) pill.label];
      expect(labels, contains('본선'));
      expect(tester.getRect(find.byType(FilterPill).first).left, closeTo(16, 0.5));
      // 지선 칩으로 바꾸면 갈림 역의 이어짐 단추가 본선 칩 이름 그대로다
      await tester.tap(find.byWidget(pills.firstWhere((pill) => pill.label != '본선')));
      await _frames(tester, 10);
      final links = [
        for (final button in tester.widgetList<TextButton>(find.byType(TextButton)))
          for (final text in tester.widgetList<RichText>(find.descendant(of: find.byWidget(button), matching: find.byType(RichText))))
            plain(text.text.toPlainText()),
      ];
      expect(links, contains('본선 →'));
      // 계통 진행률 줄의 이름도 같은 함수다
      expect(find.byWidgetPredicate((w) => w is Text && w.data == pills.firstWhere((pill) => pill.label != '본선').label), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });

  // 14회차: 출발역만 골랐을 때 한 방향 정차로 갈 수 없는 쪽 역에는 「+N」을 달지 않는다(長崎 電車 昭和町通: 한 방향 열차만 선다).
  // 거리 힌트가 없는 역은 골라도 길이 없어 저장할 수 없다(같은 판정)
  testWidgets('운행 계통: 한 방향 정차 역에서 갈 수 없는 쪽 역은 거리 힌트가 없다 (長崎 1계통 昭和町通)', skip: _skip != null, (tester) async {
    final container = rig.container();
    addTearDown(container.dispose);
    final sub = container.listen(serviceSessionProvider, (_, _) {});
    addTearDown(sub.close);
    final notifier = container.read(serviceSessionProvider.notifier);
    await tester.runAsync(() => notifier.open('s_nagasaki_1'));
    ServiceStop at(String node) => container.read(serviceSessionProvider).stops.firstWhere((s) => s.node == node);
    final start = at('n_showamachidori');
    expect(container.read(serviceSessionProvider).open, contains(start.node));
    notifier.tap(start);
    final state = container.read(serviceSessionProvider);
    expect(state.reachable, isNotNull);
    final others = [for (final stop in state.stops) if (stop.index != start.index && state.open.contains(stop.node)) stop];
    final away = {for (final stop in others) stop: state.stopsAway(stop)};
    final blocked = [for (final MapEntry(:key, :value) in away.entries) if (value == null) key];
    final reachable = [for (final MapEntry(:key, :value) in away.entries) if (value != null) key];
    expect(blocked, isNotEmpty, reason: '한쪽은 갈 수 없다');
    expect(reachable, isNotEmpty, reason: '다른 쪽은 간다');
    // 힌트가 없는 역은 골라도 저장할 경로가 없고, 힌트가 있는 역은 있다
    for (final (target, ok) in [(blocked.first, false), (reachable.first, true)]) {
      notifier
        ..clear()
        ..tap(start)
        ..tap(target);
      expect(container.read(serviceSessionProvider).legs != null, ok, reason: target.node);
    }
  });

  // 14회차: 운행 계통 화면의 줄기도 역 선택기와 같은 차례로 칠한다(DESIGN §8.0.1): 고른 구간 > 이미 탄 칸(옅은 색) > 영업 칸(본문 색) > 그날 없는 칸.
  // 역 이름 곁에는 역 선택기와 같이 일본어 이름(다른 언어판)을 단다
  testWidgets('운행 계통 화면: 이미 탄 칸은 옅게, 영업 칸은 본문 색이고 역 이름 곁에 일본어 이름이 붙는다 (中央線快速)', skip: _skip != null, (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final ridden = StreamController<Set<int>>.broadcast();
    addTearDown(ridden.close);
    final base = rig.container();
    addTearDown(base.dispose);
    final container = ProviderContainer(parent: base, overrides: [riddenEdgesProvider.overrideWith((ref) => ridden.stream)]);
    addTearDown(container.dispose);
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (context, state) => const Scaffold(body: Text('처음'))),
        GoRoute(path: '/service', builder: (context, state) => const ServiceSessionScreen(serviceId: 's_chuo_rapid')),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      TranslationProvider(
        child: UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            theme: appTheme(Brightness.light),
            locale: const Locale('ko'),
            supportedLocales: AppLocaleUtils.supportedLocales,
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            routerConfig: router,
          ),
        ),
      ),
    );
    await _frames(tester, 3);
    unawaited(router.push<void>('/service'));
    await _frames(tester, 10);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await _frames(tester, 10);
    final state = container.read(serviceSessionProvider);
    expect(state.gapEdges, hasLength(state.stops.length - 1));
    expect(state.gapEdges.every((edges) => edges.isNotEmpty), isTrue, reason: '모든 칸이 구간으로 나뉜다');
    // 東京–神田를 탄 것으로 한다. 구간 키는 기록 캐시(ride_edge)와 같은 정수 키다
    ridden.add(state.gapEdges[0]);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await _frames(tester, 5);
    final tokens = tester.element(find.byType(ServiceSessionScreen)).tokens;
    final painters = [
      for (final paint in tester.widgetList<CustomPaint>(find.byWidgetPredicate((w) => w is CustomPaint && w.painter is LineNodePainter)))
        paint.painter! as LineNodePainter,
    ];
    expect(painters.first.below, tokens.lineRiddenSoft, reason: '이미 탄 칸');
    expect(painters[1].above, tokens.lineRiddenSoft);
    expect(painters[1].below, tokens.text, reason: '영업 중인 안 탄 칸은 본문 색');
    // 東京의 일본어 이름이 한국어 이름 곁에 붙는다
    expect(state.japanese['n_tokyo'], '東京');
    expect(
      find.byWidgetPredicate((w) {
        if (w is! RichText) return false;
        // 곁 글에는 마지막 줄 외톨이 글자 막기(noWidow)의 이음표가 들어 있어 빼고 본다
        final shown = w.text.toPlainText().replaceAll('\u2060', '').replaceAll('\u00A0', ' ');
        return shown.contains('東京') && shown.contains(state.nameOf('n_tokyo'));
      }),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    // 화면을 내려 흐르는 글(머리글)의 타이머를 끝낸다
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  // 전수 화면 점검: 모든 노선의 노선 상세(노선도)를 좁은 폰·큰 글자로 끝까지 내려 그리기 오류와 화면에 새어 나온 ID가 없는지 본다.
  // 오래 걸려 FULL_RENDER=1일 때만 돈다
  final full = Platform.environment['FULL_RENDER'] == '1' ? null : 'FULL_RENDER=1일 때만';
  // 영어는 글이 길어 넘치기 쉽다. 세 언어 모두 좁은 폰·큰 글자로 본다 (사용자 지시 2026-11-12)
  for (final (width, scale, locale) in const [
    (390.0, 1.0, AppLocale.ko),
    (360.0, maxTextScale, AppLocale.ko),
    (390.0, 1.0, AppLocale.en),
    (360.0, maxTextScale, AppLocale.en),
    (360.0, maxTextScale, AppLocale.ja),
  ]) {
    testWidgets('전수: 모든 노선의 노선 상세를 끝까지 내려도 그리기 오류와 ID 노출이 없다 (폭 $width, 글자 $scale배, ${locale.languageCode})',
        skip: _skip != null || full != null, (tester) async {
      LocaleSettings.setLocaleSync(locale);
      addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
      if (Platform.environment['FULL_RENDER_VERBOSE'] == '1') {
        final previous = FlutterError.onError;
        FlutterError.onError = (details) {
          // ignore: avoid_print
          print(details.toString());
          previous?.call(details);
        };
        addTearDown(() => FlutterError.onError = previous);
      }
      tester.view.physicalSize = Size(width * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final failures = <String>[];
      var screens = 0;
      final only = Platform.environment['FULL_RENDER_LINE'];
      final lines = {for (final route in rig.network.routes.values) route.lineId}.where((l) => only == null || l == only).toList()..sort();
      for (final lineId in lines) {
        final container = rig.container(locale: locale);
        await tester.pumpWidget(_app(container, lineId, locale: locale));
        await _frames(tester, 12);
        Object? error = tester.takeException();
        String? leaked;
        void look() => leaked ??= missingName(tester);
        look();
        final list = find.byType(Scrollable);
        for (var step = 0; error == null && list.evaluate().isNotEmpty && step < 150; step++) {
          final scrollable = tester.state<ScrollableState>(list.first);
          if (scrollable.position.pixels >= scrollable.position.maxScrollExtent) break;
          await tester.drag(list.first, const Offset(0, -600), warnIfMissed: false);
          await _frames(tester, 3);
          error = tester.takeException();
          look();
        }
        screens++;
        if (error != null) failures.add('$lineId: ${'$error'.split('\n').first}');
        if (leaked != null) failures.add('$lineId: 화면에 ID나 이름 없음 $leaked');
        await tester.pumpWidget(const SizedBox());
        container.dispose();
      }
      await tester.pump(const Duration(seconds: 10));
      // ignore: avoid_print
      print('노선 상세 $screens개, 문제 ${failures.length}');
      expect(failures, isEmpty, reason: failures.take(40).join('\n'));
    }, timeout: const Timeout(Duration(hours: 1)));
  }
}
