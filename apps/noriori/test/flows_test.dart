import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori/app/bootstrap.dart' show PackWorld;
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/widgets/text_rules.dart';
import 'package:noriori/features/record/controller/browse_controller.dart';
import 'package:noriori/features/record/controller/record_list_controller.dart';
import 'package:noriori/features/record/controller/record_session_controller.dart';
import 'package:noriori/features/record/controller/service_session_controller.dart';
import 'package:noriori/features/record/ui/browse_screens.dart';
import 'package:noriori/features/record/ui/continue_sheet.dart';
import 'package:noriori/features/record/ui/line_search_screen.dart';
import 'package:noriori/features/record/ui/line_tile.dart';
import 'package:noriori/features/record/ui/one_way_bubble.dart';
import 'package:noriori/features/record/ui/record_edit_screen.dart';
import 'package:noriori/features/record/ui/record_session_screen.dart';
import 'package:noriori/features/record/ui/service_session_screen.dart';
import 'package:noriori/features/record/ui/session_date.dart';
import 'package:noriori/features/record/ui/switchback_mark.dart';
import 'package:noriori/features/stats/ui/stats_screen.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

// 실제 판으로 화면 흐름을 돈다. 팩은 tools/sync_pack.sh로 넣는다.
final _skip = File('assets/pack/manifest.json').existsSync() ? null : '팩이 없다';

final class _FileAssets implements PackAssets {
  @override
  Future<String> manifestText() => File('assets/pack/manifest.json').readAsString();

  @override
  Future<String?> signatureText() async => null;

  @override
  Future<Uint8List> fileBytes(String name) => File('assets/pack/$name').readAsBytes();
}

/// 쓰기에서 기본 키가 겹쳐 트랜잭션이 실패한다. 공간 부족 같은 저장 실패의 대역이다.
final class _BadInterpreter implements RecordInterpreter {
  _BadInterpreter(this.inner);

  final RecordInterpreter inner;

  @override
  RideDerived ride(Ride ride) => const RideDerived(
        status: ResolveStatus.ok,
        legs: [
          LegDerived(seq: 0, lineId: LineId('l'), routeId: RouteId('r'), km10: 1),
          LegDerived(seq: 0, lineId: LineId('l'), routeId: RouteId('r'), km10: 1),
        ],
      );

  @override
  VisitDerived visit(Visit visit) => inner.visit(visit);
}

final class _Rig {
  _Rig(this.session, this.world);

  final AppSession session;
  final PackWorld world;

  Future<List<Ride>> live() async =>
      (await session.records.allRides()).where((ride) => !ride.isDeleted).toList();

  String line(String name) => world.books[AppLocale.ko]!.lines.entries.firstWhere((e) => e.value == name).key;

  List<Override> overrides({String? today, AppLocale locale = AppLocale.ko}) => [
        sessionProvider.overrideWithValue(session),
        networkProvider.overrideWithValue(world.network),
        nameBookProvider.overrideWithValue(world.books[locale]!),
        if (locale != AppLocale.ko)
          packReaderProvider.overrideWithValue(PackReader(session.db, languages: nameLanguages(locale))),
        editionProvider.overrideWithValue(session.pack.edition),
        if (today != null) todayProvider.overrideWithValue(today),
      ];
}

Future<_Rig> _open({RecordInterpreter Function(RecordInterpreter)? interpreter}) async {
  final dir = Directory.systemTemp.createTempSync('flows');
  PackWorld? world;
  final outcome = await ColdStart(
    paths: StorePaths(dir),
    assets: _FileAssets(),
    appBuild: 8,
    connect: openDirect,
    interpreter: (db) async {
      final network = Network(await NetworkReader(db).read());
      // 언어마다 노선·역 이름이 다르다. 전수 화면 점검은 세 언어로 돈다
      world = PackWorld(network: network, books: {
        for (final locale in AppLocale.values) locale: await PackReader(db, languages: nameLanguages(locale)).nameBook(),
      });
      final real = RideInterpreter(network);
      return interpreter == null ? real : interpreter(real);
    },
    now: () => DateTime.now().millisecondsSinceEpoch,
  ).run();
  return _Rig((outcome as StartReady).session, world!);
}

GoRouter _router(Widget home) => GoRouter(
      routes: [
        GoRoute(path: '/', builder: (context, state) => Scaffold(body: home)),
        GoRoute(path: '/record', builder: (context, state) => const Scaffold(body: Text('기록 탭'))),
        GoRoute(
          path: '/record/session',
          builder: (context, state) =>
              RecordSessionScreen(returnBack: state.uri.queryParameters['back'] == '1'),
        ),
      ],
    );

Widget _app(GoRouter router, ProviderContainer container, {AppLocale locale = AppLocale.ko}) => TranslationProvider(
      child: UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: appTheme(Brightness.light),
          locale: Locale(locale.languageCode),
          supportedLocales: AppLocaleUtils.supportedLocales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          routerConfig: router,
        ),
      ),
    );

/// 진짜 파일 쓰기가 끼면 pumpAndSettle이 끝나지 않는다. 프레임만 민다.
Future<void> _frames(WidgetTester tester, [int count = 20]) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

/// 화면 글자에 새어 나온 내부 ID(`n_…`, `r_…`, `l_…` 등). 이름 행이 없으면 ID가 그대로 나온다
final _idLike = RegExp(r'\b[nrlega]_[a-z0-9_]{3,}\b');
String? _leakedId(WidgetTester tester) {
  for (final paragraph in tester.allRenderObjects.whereType<RenderParagraph>()) {
    final match = _idLike.firstMatch(paragraph.text.toPlainText());
    if (match != null) return match.group(0);
  }
  return null;
}

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

/// 세션 화면을 띄우고 위에서 [a]번째, [b]번째 역을 고른다.
Future<ProviderContainer> _session(
  WidgetTester tester,
  _Rig rig,
  String line, {
  int a = 1,
  int b = 3,
  String? routeId,
  bool dateUnknown = false,
  String? today,
}) async {
  final container = ProviderContainer(overrides: rig.overrides(today: today));
  addTearDown(container.dispose);
  final session = container.read(recordSessionProvider.notifier);
  await tester.runAsync(
    () => session.open(lineId: line, routeId: routeId, dateUnknown: dateUnknown),
  );
  final router = _router(const Text('처음'));
  await tester.pumpWidget(_app(router, container));
  await _frames(tester, 3);
  unawaited(router.push<void>('/record/session?back=1'));
  await _frames(tester, 30);
  final rows = container.read(recordSessionProvider).rows;
  session.tap(rows[a]);
  session.tap(rows[b]);
  await _frames(tester, 3);
  return container;
}

void main() {
  late _Rig rig;

  setUpAll(() async {
    if (_skip == null) rig = await _open();
  });

  testWidgets('순환에서 고른 방향은 날짜를 바꿔도 남는다', skip: _skip != null, (tester) async {
    final network = rig.world.network;
    final container = ProviderContainer(overrides: rig.overrides());
    addTearDown(container.dispose);
    final route = network.routes.values.firstWhere((item) => item.closed && item.role == 'main');
    final session = container.read(recordSessionProvider.notifier);
    await tester.runAsync(() => session.open(lineId: route.lineId, routeId: route.id));
    final rows = container.read(recordSessionProvider).rows.where((row) => row.selectable).toList();
    session.tap(rows[1]);
    session.tap(rows[4]);
    final shorter = container.read(recordSessionProvider).preview?.direction;
    final longer = shorter == seqUp ? seqDown : seqUp;
    session.setDirection(longer);
    final meters = container.read(recordSessionProvider).preview?.meters;
    await tester.runAsync(() => session.setDate('2026-01-01'));
    final state = container.read(recordSessionProvider);
    expect(state.direction, longer);
    expect(state.preview?.meters, meters);
  });

  testWidgets('탑승일을 바꿔 줄의 순번이 바뀌어도 고른 역은 같은 역이다 (DESIGN §8.3)', skip: _skip != null, (tester) async {
    // 町田은 날짜 모름에서 原町田 뒤로 밀려 순번이 바뀐다
    final container = ProviderContainer(overrides: rig.overrides());
    addTearDown(container.dispose);
    final session = container.read(recordSessionProvider.notifier);
    RecordSessionState state() => container.read(recordSessionProvider);
    String nodeAt(int seq) => state().rows.firstWhere((row) => row.seq == seq).node;
    SelectorRow at(String node) => state().rows.firstWhere((row) => row.node == node && row.selectable);
    await tester.runAsync(() => session.open(lineId: 'l_yokohama_line'));
    session.tap(at('n_higashi_kanagawa'));
    session.tap(at('n_machida_yokohama'));
    final before = state().to!.seq;
    expect(await tester.runAsync(() => session.setDate(null)), isFalse);
    expect(state().to!.seq, isNot(before));
    expect((nodeAt(state().from!.seq), nodeAt(state().to!.seq)), ('n_higashi_kanagawa', 'n_machida_yokohama'));
    expect(state().preview?.saved, isTrue);
    // 그날 탈 수 없으면 받지 않고 고른 것과 날짜가 그대로다
    expect(await tester.runAsync(() => session.setDate('1970-06-01')), isTrue);
    expect((state().dateInput, nodeAt(state().to!.seq)), (null, 'n_machida_yokohama'));
  });

  testWidgets('날짜를 고른 화면에서 그날 아직 열지 않은 역은 연 날의 이름이다 (10-2회차 C2)', skip: _skip != null, (tester) async {
    final container = ProviderContainer(overrides: rig.overrides(locale: AppLocale.ja));
    addTearDown(container.dispose);
    final session = container.read(recordSessionProvider.notifier);
    RecordSessionState state() => container.read(recordSessionProvider);
    SelectorRow row(String node) => state().rows.firstWhere((row) => row.node == node);
    // 1952 京急本線: 1945–1955 정차 공백 뒤 1955년에 다시 선 湘南富岡(지금 京急富岡). 그날 이름 행이 없어 지금 이름으로 떨어졌다
    await tester.runAsync(() => session.open(lineId: 'l_keikyu_main_line'));
    await tester.runAsync(() => session.setDate('1952-06-01'));
    expect((row('n_keikyu_tomioka').state, row('n_keikyu_tomioka').reopenDate), (StopState.closed, '1955-12-01'));
    expect(state().names['n_keikyu_tomioka'], '湘南富岡');
    expect(state().japanese['n_keikyu_tomioka'], '湘南富岡');
    expect(state().readings['n_keikyu_tomioka'], 'しょうなんとみおか');
    // 그날 열린 옛 자리는 그날 이름이고, 옮겨 갈 역과 이름이 같아 이전 표시를 달지 않는다(전에는 「京急富岡로 이전」)
    expect(row('n_keikyu_tomioka_old').state, StopState.open);
    expect(state().names['n_keikyu_tomioka_old'], '湘南富岡');
    expect(state().movedNotes, isNot(contains('n_keikyu_tomioka_old')));
    // 1970 京津線: 1946–1981 공백 뒤 1981년에 다시 선 浜大津(지금 びわ湖浜大津)
    await tester.runAsync(() => session.open(lineId: 'l_keishin_line'));
    await tester.runAsync(() => session.setDate('1970-06-01'));
    expect((row('n_biwako_hamaotsu').state, row('n_biwako_hamaotsu').reopenDate), (StopState.closed, '1981-04-12'));
    expect(state().names['n_biwako_hamaotsu'], '浜大津');
    expect(state().movedNotes, isNot(contains('n_hamaotsu')));
    // 날짜 모름은 그대로 지금 이름이고, 옛 자리에는 지금 이름으로 이전 표시를 단다
    await tester.runAsync(() => session.setDate(null));
    expect(state().names['n_biwako_hamaotsu'], 'びわ湖浜大津');
    expect(state().movedNotes['n_hamaotsu'], (name: 'びわ湖浜大津', year: '1981'));
    // 1954 留萌本線: 1963년에 仮乗降場으로 연 阿分. 연 날 이름에 仮乗降場 표시가 붙는다
    await tester.runAsync(() => session.open(lineId: 'l_rumoi_main_line'));
    await tester.runAsync(() => session.setDate('1954-06-01'));
    expect((row('n_afun').state, row('n_afun').openDate), (StopState.beforeOpen, '1963-12-01'));
    expect(state().names['n_afun'], '阿分仮乗降場');
    await tester.runAsync(() => session.setDate(null));
    expect(state().names['n_afun'], '阿分');
  });

  testWidgets('한국어판도 그날 아직 열지 않은 역은 연 날의 이름이다 (10-2회차 C2)', skip: _skip != null, (tester) async {
    final container = ProviderContainer(overrides: rig.overrides());
    addTearDown(container.dispose);
    final session = container.read(recordSessionProvider.notifier);
    RecordSessionState state() => container.read(recordSessionProvider);
    await tester.runAsync(() => session.open(lineId: 'l_keikyu_main_line'));
    await tester.runAsync(() => session.setDate('1952-06-01'));
    final opened = await tester.runAsync(
      () => PackReader(rig.session.db, languages: nameLanguages(AppLocale.ko)).nodeNames(['n_keikyu_tomioka'], lineId: 'l_keikyu_main_line', date: '1955-12-01'),
    );
    final now = await tester.runAsync(() => PackReader(rig.session.db, languages: nameLanguages(AppLocale.ko)).nodeNames(['n_keikyu_tomioka']));
    expect(state().names['n_keikyu_tomioka'], opened!['n_keikyu_tomioka']);
    expect(state().names['n_keikyu_tomioka'], isNot(now!['n_keikyu_tomioka']));
    expect(state().japanese['n_keikyu_tomioka'], '湘南富岡');
    // 한국어판은 읽기를 달지 않는다
    expect(state().readings, isEmpty);
  });

  testWidgets('기준일보다 이른 날짜의 화면은 날짜 모름과 같다 (DESIGN §8.0.1)', skip: _skip != null, (tester) async {
    final container = ProviderContainer(overrides: rig.overrides());
    addTearDown(container.dispose);
    final session = container.read(recordSessionProvider.notifier);
    String drawn() => [
          for (final line in container.read(recordSessionProvider).lines)
            switch (line) {
              StopLine(:final row, :final transfers) => '${row.node} ${row.state.name} ${[for (final g in transfers) for (final i in g.items) '${i.link.otherLineId}${i.gone}']}',
              BranchLine(:final item, :final up) => 'B$up ${item.link.otherLineId} ${item.gone}',
              EndLine(:final items, :final up) => 'E$up ${[for (final i in items) '${i.link.otherLineId}${i.gone}']}',
              NoticeLine(:final kind, :final year) => '[ ${kind.name} $year',
              _ => '${line.runtimeType}',
            },
        ].join('\n');
    for (final line in ['l_tokaido_main_line', 'l_kobe_kosoku_line_hankyu']) {
      await tester.runAsync(() => session.open(lineId: line, dateUnknown: true));
      final unknown = drawn();
      await tester.runAsync(() => session.setDate('1949-05-05'));
      expect(drawn(), unknown, reason: line);
      expect(container.read(recordSessionProvider).dateInput, '1949-05-05');
    }
  });

  testWidgets('접힌 줄 안의 역까지 몇 역인지는 붙는 역을 거쳐 센다 (DESIGN §8.3)', skip: _skip != null, (tester) async {
    final container = ProviderContainer(overrides: rig.overrides());
    addTearDown(container.dispose);
    final session = container.read(recordSessionProvider.notifier);
    await tester.runAsync(() => session.open(lineId: 'l_yokohama_line', dateUnknown: true));
    RecordSessionState state() => container.read(recordSessionProvider);
    final folds = state().lines.whereType<FoldLine>().where((f) => !f.fold.up && f.fold.rows.rows.any((row) => row.selectable)).toList();
    if (folds.isEmpty) return;
    final fold = folds.first;
    final anchor = state().visible.indexWhere((row) => row.seq == fold.fold.anchor);
    session.tap(state().visible[anchor]);
    expect(state().stopsAway(fold.fold.rows.rows.firstWhere((row) => row.selectable)), 1);
    expect(state().rowsBetween(fold.fold.anchor, fold.fold.rows.rows.last.seq).length, fold.fold.rows.rows.length + 1);
  });

  testWidgets('연달아 연 노선은 마지막 노선의 줄만 남는다', skip: _skip != null, (tester) async {
    final container = ProviderContainer(overrides: rig.overrides());
    addTearDown(container.dispose);
    final session = container.read(recordSessionProvider.notifier);
    final tokaido = rig.line('도카이도 본선');
    final yamanote = rig.line('야마노테선');
    await tester.runAsync(
      () => Future.wait([session.open(lineId: tokaido), session.open(lineId: yamanote)]),
    );
    final state = container.read(recordSessionProvider);
    expect(state.lineId, yamanote);
    final nodes = rig.world.network.routesOfLine(yamanote).expand(rig.world.network.picks).map((stop) => stop.node).toSet();
    expect(state.rows.every((row) => nodes.contains(row.node)), isTrue);
  });

  // 9회차 4차 점검 R4B-01: 전환 한 건이 끝날 때까지 다음 전환·누름·저장을 받지 않는다
  testWidgets('날짜를 바꾸는 사이의 누름·저장·날짜·계통 바꾸기는 받지 않는다', skip: _skip != null, (tester) async {
    final container = ProviderContainer(overrides: rig.overrides());
    addTearDown(container.dispose);
    final session = container.read(recordSessionProvider.notifier);
    RecordSessionState state() => container.read(recordSessionProvider);
    SelectorRow at(String node) => state().rows.firstWhere((row) => row.node == node && row.selectable);
    final saved = (await tester.runAsync(rig.live))!.length;
    await tester.runAsync(() => session.open(lineId: 'l_yokohama_line'));
    session.tap(at('n_higashi_kanagawa'));
    session.tap(at('n_machida_yokohama'));
    final today = state().dateInput;
    final other = state().rows.firstWhere((row) => row.selectable && row.node != 'n_higashi_kanagawa' && row.node != 'n_machida_yokohama');
    final route = state().routeId;
    await tester.runAsync(() async {
      // 기다리지 않고 부른다: 첫 날짜 바꾸기가 줄을 읽는 동안 나머지가 들어온다
      final first = session.setDate(null);
      expect(session.busy, isTrue);
      expect(session.tap(other), isNull);
      expect((state().from?.node, state().to?.node), ('n_higashi_kanagawa', 'n_machida_yokohama'), reason: '읽는 사이의 누름은 받지 않는다');
      expect(await session.save(), isA<SaveBusy>());
      // 그날 탈 수 없는 날짜지만 받지 않았을 뿐이라 경고(참)도 아니다
      expect(await session.setDate('1970-06-01'), isFalse);
      await session.selectRoute(route!);
      session.setDirection(seqDown);
      expect(await first, isFalse);
    });
    expect(session.busy, isFalse);
    expect(state().dateInput, isNull, reason: '먼저 부른 날짜 바꾸기만 적용된다');
    expect(state().dateInput, isNot(today));
    String nodeAt(int seq) => state().rows.firstWhere((row) => row.seq == seq).node;
    expect((nodeAt(state().from!.seq), nodeAt(state().to!.seq)), ('n_higashi_kanagawa', 'n_machida_yokohama'));
    expect(state().direction, isNull);
    expect(state().preview?.saved, isTrue);
    expect(await tester.runAsync(rig.live), hasLength(saved), reason: '읽는 사이의 저장은 기록을 만들지 않는다');
  });

  testWidgets('계통 칩을 연달아 눌러도 먼저 누른 계통의 줄에 출발역이 선다', skip: _skip != null, (tester) async {
    final network = rig.world.network;
    final container = ProviderContainer(overrides: rig.overrides());
    addTearDown(container.dispose);
    final session = container.read(recordSessionProvider.notifier);
    RecordSessionState state() => container.read(recordSessionProvider);
    // 본선과 칩 계통이 함께 서는 역이 있는 첫 노선
    String? chip, node;
    for (final line in network.routes.values.map((route) => route.lineId).toSet().toList()..sort()) {
      await tester.runAsync(() => session.open(lineId: line, dateUnknown: true));
      for (final candidate in state().chips) {
        final shared = {for (final stop in network.stops(candidate)) stop.node};
        node = state().rows.where((row) => row.selectable && shared.contains(row.node)).firstOrNull?.node;
        if (node != null) chip = candidate;
        if (chip != null) break;
      }
      if (chip != null) break;
    }
    expect(chip, isNotNull);
    final main = state().mainRoute!;
    session.tap(state().rows.firstWhere((row) => row.node == node && row.selectable));
    await tester.runAsync(() async {
      final first = session.selectRoute(chip!);
      // 첫 전환이 줄을 읽는 동안의 둘째 칩은 받지 않는다. 받으면 첫 전환의 뒤처리가 둘째 계통의 빈 줄 위에서 출발역을 「줄 없는 역」으로 둔다
      await session.selectRoute(main);
      await first;
    });
    expect(state().routeId, chip);
    expect(state().from?.node, node);
    final carried = state().rows.where((row) => row.node == node && row.selectable);
    if (carried.isNotEmpty) {
      expect(carried.map((row) => row.seq), contains(state().from!.seq), reason: '새 계통에 그 역 줄이 있으면 그 줄에 선다');
    }
    expect(session.busy, isFalse);
  });

  testWidgets('날짜를 바꾸는 사이 다른 노선을 열면 연 노선이 남고 날짜 바꾸기의 뒤처리는 돌지 않는다', skip: _skip != null, (tester) async {
    final container = ProviderContainer(overrides: rig.overrides(today: '2026-11-02'));
    addTearDown(container.dispose);
    final session = container.read(recordSessionProvider.notifier);
    RecordSessionState state() => container.read(recordSessionProvider);
    SelectorRow at(String node) => state().rows.firstWhere((row) => row.node == node && row.selectable);
    await tester.runAsync(() => session.open(lineId: 'l_yokohama_line', dateUnknown: true));
    session.tap(at('n_higashi_kanagawa'));
    session.tap(at('n_machida_yokohama'));
    final yamanote = rig.line('야마노테선');
    await tester.runAsync(() async {
      final change = session.setDate('2020-01-01');
      await session.open(lineId: yamanote);
      // 밀려난 날짜 바꾸기는 받았다고도 거절했다고도 하지 않는다(경고 없음)
      expect(await change, isFalse);
    });
    expect(state().lineId, yamanote);
    // 뒤처리가 돌면 고른 역을 새 노선에서 못 찾아 「받지 않음」으로 보고 날짜를 옛 값(날짜 모름)으로 되돌린다
    expect(state().dateInput, '2026-11-02');
    expect(state().from, isNull);
    expect(session.busy, isFalse);
  });

  // 9회차 4차 점검 R4B-02: 읽는 글을 따로 주는 줄도 화면 읽기로 실행할 수 있다
  testWidgets('역 줄·날짜 칩은 화면 읽기의 누름 동작으로도 고를 수 있다', skip: _skip != null, (tester) async {
    _phone(tester);
    final handle = tester.ensureSemantics();
    final container = await _session(tester, rig, rig.line('야마노테선'));
    final session = container.read(recordSessionProvider.notifier);
    session.clearPicks();
    await _frames(tester, 3);
    final state = container.read(recordSessionProvider);
    final row = state.visible.firstWhere((row) => row.selectable);
    final label = RegExp('^${RegExp.escape(state.nameOf(row.node))},');
    final node = find.semantics.byLabel(label).first;
    expect(node.evaluate().first.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    tester.semantics.tap(node);
    await _frames(tester, 3);
    expect(container.read(recordSessionProvider).from?.node, row.node);
    // 날짜 칩
    final chip = tester.getSemantics(find.byType(SessionDateChip));
    expect(chip.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    handle.dispose();
  });

  // 9회차 4차 점검 R4B-05: 임시 운행일 칩도 날짜 대화상자와 같이 거절을 알린다
  testWidgets('임시 운행일 칩으로 바꾼 날짜가 받아들여지지 않으면 경고한다', skip: _skip != null, (tester) async {
    _phone(tester);
    final container = ProviderContainer(overrides: rig.overrides(today: '2026-11-02'));
    addTearDown(container.dispose);
    final session = container.read(recordSessionProvider.notifier);
    RecordSessionState state() => container.read(recordSessionProvider);
    SelectorRow at(String node) => state().rows.firstWhere((row) => row.node == node && row.selectable);
    await tester.runAsync(() => session.open(lineId: 'l_yokohama_line', dateUnknown: true));
    session.tap(at('n_higashi_kanagawa'));
    session.tap(at('n_machida_yokohama'));
    // 실제 임시 계통에는 칩끼리 거절되는 조합이 없어, 고른 구간을 탈 수 없는 날을 운행일 칩으로 세운다(칩이 타는 길은 같다)
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    session.state = state().copyWith(tempWindows: [(from: '1970-06-01', to: '1970-06-02')]);
    final router = _router(const Text('처음'));
    await tester.pumpWidget(_app(router, container));
    await _frames(tester, 3);
    unawaited(router.push<void>('/record/session?back=1'));
    await _frames(tester, 30);
    await tester.tap(find.text('1970.6.1'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await _frames(tester, 20);
    expect(find.text('해당일 탑승 불가 구간'), findsOneWidget);
    expect(state().dateInput, isNull, reason: '원래 날짜를 지킨다');
    expect((state().from?.node, state().to?.node), ('n_higashi_kanagawa', 'n_machida_yokohama'));
  });

  testWidgets('역 묶음의 도도부현을 팩에서 읽는다', skip: _skip != null, (tester) async {
    await tester.runAsync(() async {
      final db = rig.session.db;
      final rows = await db.customSelect("SELECT n FROM master.station_group WHERE id = 'g_shinjuku'").get();
      final group = rows.single.read<int>('n');
      expect(await PackReader(db).groupPrefs({group, -1}), {group: 13});
    });
  });

  testWidgets('기록하기를 두 번 눌러도 한 건이다', skip: _skip != null, (tester) async {
    _phone(tester);
    final before = (await tester.runAsync(rig.live))!.length;
    await _session(tester, rig, rig.line('야마노테선'));
    final save = find.text('기록하기');
    await tester.tap(save);
    await tester.tap(save, warnIfMissed: false);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await _frames(tester, 30);
    expect((await tester.runAsync(rig.live))!.length, before + 1);
  });

  testWidgets('이설 질문을 바깥을 눌러 닫으면 저장하지 않는다', skip: _skip != null, (tester) async {
    _phone(tester);
    final network = rig.world.network;
    final resolver = RouteResolver(network);
    late String route;
    late int a;
    late int b;
    search:
    for (final id in network.routes.keys) {
      final rows = SelectorBuilder(network).build(id, null).where((row) => row.selectable).toList();
      if (rows.length > 40) continue;
      for (final (i, x) in rows.indexed) {
        for (final (j, y) in rows.indexed) {
          if (j <= i) continue;
          if (resolver.record(id, x.node, y.node).reason == ExpandReason.relocatedParallel) {
            (route, a, b) = (id, i, j);
            break search;
          }
        }
      }
    }
    final before = (await tester.runAsync(rig.live))!.length;
    await _session(
      tester,
      rig,
      network.routes[route]!.lineId,
      routeId: route,
      a: a,
      b: b,
      dateUnknown: true,
    );
    await tester.tap(find.text('기록하기'));
    await _frames(tester);
    expect(find.text('선로 시기 선택'), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await _frames(tester, 30);
    expect(find.text('선로 시기 선택'), findsNothing);
    expect(find.byType(RecordSessionScreen), findsOneWidget);
    expect((await tester.runAsync(rig.live))!.length, before);
  });

  testWidgets('탑승일을 바꿔도 스크롤이 맨 위로 가지 않는다', skip: _skip != null, (tester) async {
    _phone(tester);
    final container = await _session(tester, rig, rig.line('도카이도 본선'));
    final list = find.byType(ListView).last;
    await tester.drag(list, const Offset(0, -2500));
    await _frames(tester, 60);
    double offset() => tester
        .state<ScrollableState>(find.descendant(of: list, matching: find.byType(Scrollable)).first)
        .position
        .pixels;
    final before = offset();
    expect(before, greaterThan(0));
    final change = container.read(recordSessionProvider.notifier).setDate('2000-01-01');
    await tester.pump();
    expect(offset(), before);
    await tester.runAsync(() => change);
    await _frames(tester);
    expect(offset(), before);
  });

  testWidgets('노선을 연달아 눌러도 세션 화면은 한 장이다', skip: _skip != null, (tester) async {
    _phone(tester);
    final network = rig.world.network;
    final tree = browseTree(network, era: BrowseEra.current, hits: const {}, today: '2026-11-02');
    final category = tree.categories.first;
    final container = ProviderContainer(
      overrides: [
        ...rig.overrides(today: '2026-11-02'),
        unitHitsProvider.overrideWith((ref) => Stream.value(const <int, String?>{})),
      ],
    );
    addTearDown(container.dispose);
    final router = _router(
      LineListScreen(
        era: BrowseEra.current,
        category: category.category,
        operatorId: category.operators.first.operatorId,
      ),
    );
    await tester.pumpWidget(_app(router, container));
    await _frames(tester, 30);
    final row = find.byType(InkWell).at(6);
    await tester.tap(row);
    await tester.tap(row, warnIfMissed: false);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await _frames(tester, 40);
    expect(find.byType(RecordSessionScreen, skipOffstage: false), findsOneWidget);
  });

  testWidgets('저장에 실패하면 화면에 알리고 그 화면에 남는다', skip: _skip != null, (tester) async {
    _phone(tester);
    final broken = (await tester.runAsync(() => _open(interpreter: _BadInterpreter.new)))!;
    await _session(tester, broken, broken.line('야마노테선'));
    await tester.tap(find.text('기록하기'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await _frames(tester, 30);
    expect(find.text('저장 실패 · 기록 변경 없음'), findsOneWidget);
    expect(find.byType(RecordSessionScreen), findsOneWidget);
  });

  testWidgets('순환선은 짧은 쪽을 칠하고 탄 방향을 저장한다', skip: _skip != null, (tester) async {
    _phone(tester);
    final network = rig.world.network;
    final route = network.routes.values.firstWhere((route) => route.closed);
    final container = await _session(tester, rig, route.lineId, routeId: route.id, a: 1, b: 0);
    final session = container.read(recordSessionProvider.notifier);
    final rows = container.read(recordSessionProvider).rows;
    // 끝을 넘는 짧은 쪽: 끝에서 두 번째 역 → 두 번째 역
    session.tap(rows[rows.length - 2]);
    session.tap(rows[1]);
    await _frames(tester, 3);
    final state = container.read(recordSessionProvider);
    final preview = state.preview!;
    expect(preview.saved, isTrue);
    final walked = preview.nodes.where(network.data.publicNodes.contains).toSet();
    final painted = {
      for (final row in rows)
        if (state.isPicked(row.seq)) row.node,
    };
    expect(painted, walked);
    expect(state.coversBelow(rows[rows.length ~/ 2].seq), isFalse);

    final before = (await tester.runAsync(rig.live))!.length;
    await tester.tap(find.text('기록하기'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await _frames(tester, 30);
    final rides = (await tester.runAsync(rig.live))!;
    expect(rides.length, before + 1);
    final saved = rides.reduce((a, b) => a.createdAt >= b.createdAt ? a : b);
    expect(saved.legs.single.direction, preview.direction);
    expect(saved.legs.single.direction, isNotNull);
  });

  testWidgets('날짜 모름으로 내려간 기록은 입력한 날짜로 보이지 않는다', skip: _skip != null, (tester) async {
    _phone(tester);
    final container = await _session(tester, rig, rig.line('야마노테선'), a: 2, b: 4);
    final session = container.read(recordSessionProvider.notifier);
    await tester.runAsync(() => session.setDate('1949-05-05'));
    await _frames(tester, 3);
    final state = container.read(recordSessionProvider);
    if (state.preview == null) {
      session.tap(state.rows[2]);
      session.tap(state.rows[4]);
    }
    await tester.tap(find.text('기록하기'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await _frames(tester, 30);
    final rides = (await tester.runAsync(
      () => RecordQueries(rig.session.db).watchRides().first,
    ))!;
    final shown = rides.firstWhere((ride) => ride.dateInput == '1949-05-05');
    expect(shown.date, isNull);
    expect(shown.shownDate, isNull);
  });

  /// 오늘은 고를 역이 없고 날짜를 모르면 고를 수 있는 폐선 계통. 고를 수 있는 줄의 번호를 함께 준다.
  (String, List<int>) closedRoute() {
    final network = rig.world.network;
    final builder = SelectorBuilder(network);
    for (final route in network.routes.values) {
      if (route.closed || route.role != 'main') continue;
      if (builder.build(route.id, DateSpan.parse('2026-11-02')).any((row) => row.selectable)) continue;
      final rows = builder.build(route.id, null);
      final open = [for (final (i, row) in rows.indexed) if (row.selectable) i];
      if (open.length >= 4) return (route.id, open);
    }
    throw StateError('폐선 계통이 없다');
  }

  testWidgets('고른 구간을 그날 탈 수 없으면 날짜를 바꾸지 않고 경고한다', skip: _skip != null, (tester) async {
    _phone(tester);
    final (route, open) = closedRoute();
    final container = await _session(
      tester,
      rig,
      rig.world.network.routes[route]!.lineId,
      routeId: route,
      a: open[1],
      b: open[3],
      dateUnknown: true,
      today: '2026-11-02',
    );
    final before = container.read(recordSessionProvider);
    expect(before.dateInput, isNull);
    expect(before.preview?.saved, isTrue);
    await tester.tap(find.byType(SessionDateChip));
    await _frames(tester, 10);
    await tester.enterText(
      find.descendant(of: find.byType(SessionDateDialog), matching: find.byType(TextField)),
      '2026-11-01',
    );
    await tester.tap(find.text('적용'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await _frames(tester, 20);
    expect(find.text('해당일 탑승 불가 구간'), findsOneWidget);
    expect(find.textContaining('1950'), findsNothing);
    final after = container.read(recordSessionProvider);
    expect(after.dateInput, isNull, reason: '원래 날짜를 지킨다');
    expect(after.from?.seq, before.from?.seq);
    expect(after.to?.seq, before.to?.seq);
    expect(after.preview?.saved, isTrue);
    await tester.tap(find.widgetWithText(TextButton, '확인'));
    await _frames(tester, 40);
    expect(find.text('해당일 탑승 불가 구간'), findsNothing);
    // 기준일보다 이른 날짜는 기록 범위 밖이라 경고 없이 받는다
    final session = container.read(recordSessionProvider.notifier);
    expect(await tester.runAsync(() => session.setDate('1949-05-05')), isFalse);
    expect(container.read(recordSessionProvider).dateInput, '1949-05-05');
    expect(container.read(recordSessionProvider).to?.seq, before.to?.seq);
  });

  testWidgets('기록의 날짜를 그날 탈 수 없는 날로 고치면 경고하고 고치지 않는다', skip: _skip != null, (tester) async {
    _phone(tester);
    final (route, open) = closedRoute();
    final container = await _session(
      tester,
      rig,
      rig.world.network.routes[route]!.lineId,
      routeId: route,
      a: open[1],
      b: open[3],
      dateUnknown: true,
      today: '2026-11-02',
    );
    final outcome = await tester.runAsync(() => container.read(recordSessionProvider.notifier).save());
    expect(outcome, isA<SaveDone>());
    final ride = (outcome! as SaveDone).change.after.single as Ride;
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (context, state) => const Scaffold(body: Text('처음'))),
        GoRoute(path: '/edit', builder: (context, state) => RecordEditScreen(rideId: ride.rideId.value)),
      ],
    );
    await tester.pumpWidget(_app(router, container));
    await _frames(tester, 3);
    unawaited(router.push<void>('/edit'));
    await _frames(tester, 10);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await _frames(tester, 10);
    await tester.enterText(find.widgetWithText(TextField, '탑승일'), '2026-11-01');
    await _frames(tester, 3);
    // 고친 날짜로는 탈 수 없어 구간 카드가 바로 빨갛게 알린다. 저장은 막지 않는다(누르면 까닭을 알린다)
    expect(find.text('이 날짜에 탈 수 없는 구간'), findsOneWidget);
    // 저장은 앱 바에 있어 키보드에 가리지 않는다 (13회차)
    expect(find.descendant(of: find.byType(AppBar), matching: find.text('저장')), findsOneWidget);
    await tester.ensureVisible(find.text('저장'));
    await _frames(tester, 3);
    await tester.tap(find.text('저장'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await _frames(tester, 20);
    expect(find.text('해당일 탑승 불가 구간'), findsOneWidget);
    // 적은 날짜는 지우지 않는다
    expect(tester.widget<TextField>(find.widgetWithText(TextField, '탑승일')).controller?.text, '2026-11-01');
    final kept = (await tester.runAsync(() => rig.session.records.ride(ride.rideId)))!;
    expect(kept.dateInput, isNull);
    expect(kept.updatedAt, ride.updatedAt);
  });

  testWidgets('첫 기록이 아주 짧아도 통계 머리가 깨지지 않는다', skip: _skip != null, (tester) async {
    _phone(tester);
    final unit = rig.world.network.data.units.firstWhere(
      (unit) => unit.carryover && unit.normal && unit.meters < 1500 && !unit.period.ended,
    );
    final container = ProviderContainer(
      overrides: [
        ...rig.overrides(today: '2026-11-02'),
        unitHitsProvider.overrideWith((ref) => Stream.value({unit.n: '2026-11-02'})),
        riddenNodesProvider.overrideWith((ref) => Stream.value(const <String>{})),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      TranslationProvider(
        child: UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: appTheme(Brightness.light),
            home: const Scaffold(body: StatsScreen()),
          ),
        ),
      ),
    );
    await _frames(tester, 30);
    expect(find.text('<0.01%'), findsOneWidget);
    expect(find.text('<0.01'), findsNothing);
  });

  testWidgets('켜 둔 채 자정을 넘기면 오늘이 바뀐다', (tester) async {
    var clock = DateTime.utc(2026, 11, 2, 14, 59, 59).millisecondsSinceEpoch;
    final container = ProviderContainer(overrides: [nowProvider.overrideWithValue(() => clock)]);
    final seen = <String>[];
    final watch = container.listen(todayProvider, (_, next) => seen.add(next), fireImmediately: true);
    expect(seen, ['2026-11-02']);
    clock += 1000;
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(seen, ['2026-11-02', '2026-11-03']);
    watch.close();
    container.dispose();
  });

  testWidgets('역 선택기에 환승, 분기, 폐역, 열람 전용 역이 나온다', skip: _skip != null, (tester) async {
    _phone(tester);
    final container = await _session(
      tester,
      rig,
      rig.line('소야 본선'),
      a: 0,
      b: 1,
      today: '2026-11-02',
    );
    final state = container.read(recordSessionProvider);
    expect(state.lines.whereType<BranchLine>(), isNotEmpty);
    expect(state.lines.whereType<EndLine>(), isNotEmpty);
    final pier = state.lines.whereType<ArchiveLine>().last;
    expect(state.archiveNames[pier.stop.id], '왓카나이잔교');
    expect(state.lines.last, pier);
    // 화면 글은 마지막 줄 한 글자 막기(noWidow)를 거친 글이다
    expect(find.text(noWidow('세키호쿠 본선')), findsOneWidget);
    expect(find.text('폐역·폐선 표시'), findsOneWidget);
    expect(find.textContaining('旭川'), findsWidgets);
    expect(state.rows.any((row) => row.closeYear == '2021' && !row.selectable), isTrue);
  });

  testWidgets('운휴로 끊긴 연결은 끝난 해 대신 운휴 중으로 적는다 (外房線 大原의 いすみ線, 10회차 G1 kanto_3-007)', skip: _skip != null, (tester) async {
    // 전수 화면 점검과 같은 좁은 폰·큰 글자 (사용자 지시 2026-11-12: 세 언어)
    for (final (width, scale, locale) in const [(360.0, maxTextScale, AppLocale.ko), (360.0, maxTextScale, AppLocale.en), (360.0, maxTextScale, AppLocale.ja)]) {
      LocaleSettings.setLocaleSync(locale);
      tester.view.physicalSize = Size(width * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      final container = ProviderContainer(overrides: rig.overrides(today: '2026-11-16', locale: locale));
      final session = container.read(recordSessionProvider.notifier);
      await tester.runAsync(() => session.open(lineId: 'l_sotobo_line', routeId: 'r_sotobo_line'));
      final router = _router(const Text('처음'));
      await tester.pumpWidget(_app(router, container, locale: locale));
      await _frames(tester, 2);
      unawaited(router.push<void>('/record/session?back=1'));
      await _frames(tester, 12);
      final state = container.read(recordSessionProvider);
      expect(state.lines.whereType<BranchLine>().any((line) => line.item.suspended && line.item.link.otherLineId == 'l_isumi_line'), isTrue);
      final word = switch (locale) { AppLocale.ko => '운휴 중', AppLocale.en => 'Suspended', AppLocale.ja => '運休中' };
      await tester.scrollUntilVisible(find.textContaining(word), 300, scrollable: find.descendant(of: find.byType(ListView).last, matching: find.byType(Scrollable)).first);
      expect(find.textContaining(word), findsWidgets);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      container.dispose();
    }
    // 세션 화면이 남긴 지연 타이머를 흘려 보낸다
    await tester.pump(const Duration(seconds: 10));
    LocaleSettings.setLocaleSync(AppLocale.ko);
    tester.view.reset();
    tester.platformDispatcher.clearTextScaleFactorTestValue();
  });

  testWidgets('머리글의 노선 이름·회사 이름은 큰 글자에서도 잘리지 않는다 (山手線·秋田市電新大工町線, 기기 순회 2026-11-26)', skip: _skip != null, (tester) async {
    for (final locale in AppLocale.values) {
      for (final (line, route) in const [
        ('l_yamanote_line', 'r_yamanote_freight_line'),
        ('l_shindaikumachi_line', 'r_shindaikumachi_line'),
        ('l_tokaido_main_line', null),
        ('l_matsushimaminamiokajima_line', null),
      ]) {
        LocaleSettings.setLocaleSync(locale);
        tester.view.physicalSize = const Size(402 * 3, 874 * 3);
        tester.view.devicePixelRatio = 3;
        tester.platformDispatcher.textScaleFactorTestValue = maxTextScale;
        final container = ProviderContainer(overrides: rig.overrides(today: '2026-11-16', locale: locale));
        final session = container.read(recordSessionProvider.notifier);
        await tester.runAsync(() => session.open(lineId: line, routeId: route, dateUnknown: true));
        final router = _router(const Text('처음'));
        await tester.pumpWidget(_app(router, container, locale: locale));
        await _frames(tester, 2);
        unawaited(router.push<void>('/record/session?back=1'));
        await _frames(tester, 12);
        final bar = find.byType(AppBar).last;
        final cut = [
          for (final p in tester.renderObjectList<RenderParagraph>(find.descendant(of: bar, matching: find.byType(RichText))))
            if (p.didExceedMaxLines) p.text.toPlainText(),
        ];
        // 시험 글꼴은 글자마다 1em이라 실제보다 훨씬 넓다. 그래서 「잘림이 없다」 대신 규칙을 본다:
        // 제목·회사 줄이 잘렸으면 날짜 칩은 반드시 머리글 아래 줄로 내려가 있어야 한다(칩 옆에서 잘리는 일이 없다)
        if (cut.isNotEmpty) {
          final chip = tester.getRect(find.byType(SessionDateChip));
          final title = tester.getRect(find.ancestor(of: find.text(cut.first), matching: find.byType(Column)).first);
          expect(chip.top, greaterThanOrEqualTo(title.bottom - 1), reason: '$locale $line $cut');
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        container.dispose();
      }
    }
    await tester.pump(const Duration(seconds: 10));
    LocaleSettings.setLocaleSync(AppLocale.ko);
    tester.view.reset();
    tester.platformDispatcher.clearTextScaleFactorTestValue();
  });

  testWidgets('첫 역 앞의 열람 전용 역은 첫 역 위에 보인다 (志度線 瓦町 앞 中野町·藤塚·公園前, 10회차 G1 chugoku_shikoku_2-003)', skip: _skip != null, (tester) async {
    for (final locale in AppLocale.values) {
      LocaleSettings.setLocaleSync(locale);
      tester.view.physicalSize = const Size(360 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      tester.platformDispatcher.textScaleFactorTestValue = maxTextScale;
      final container = ProviderContainer(overrides: rig.overrides(today: '2026-11-16', locale: locale));
      final session = container.read(recordSessionProvider.notifier);
      await tester.runAsync(() => session.open(lineId: 'l_shido_line', routeId: 'r_shido_line'));
      final router = _router(const Text('처음'));
      await tester.pumpWidget(_app(router, container, locale: locale));
      await _frames(tester, 2);
      unawaited(router.push<void>('/record/session?back=1'));
      await _frames(tester, 12);
      final state = container.read(recordSessionProvider);
      final top = state.lines.takeWhile((line) => line is! StopLine).whereType<ArchiveLine>().toList();
      expect(top.length, greaterThanOrEqualTo(3));
      expect(top.every((line) => line.gap == -1), isTrue);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      container.dispose();
    }
    // 세션 화면이 남긴 지연 타이머를 흘려 보낸다
    await tester.pump(const Duration(seconds: 10));
    LocaleSettings.setLocaleSync(AppLocale.ko);
    tester.view.reset();
    tester.platformDispatcher.clearTextScaleFactorTestValue();
  });

  testWidgets('끝 역 스위치백 직통은 점선 왼쪽 표식을 누르면 말풍선으로 알린다 (富士山 大月線→河口湖線, 11회차 S3)', skip: _skip != null, (tester) async {
    for (final locale in AppLocale.values) {
      LocaleSettings.setLocaleSync(locale);
      tester.view.physicalSize = const Size(360 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      tester.platformDispatcher.textScaleFactorTestValue = maxTextScale;
      final container = ProviderContainer(overrides: rig.overrides(today: '2026-11-16', locale: locale));
      final session = container.read(recordSessionProvider.notifier);
      await tester.runAsync(() => session.open(lineId: 'l_otsuki_line', routeId: 'r_otsuki_line'));
      final router = _router(const Text('처음'));
      await tester.pumpWidget(_app(router, container, locale: locale));
      await _frames(tester, 2);
      unawaited(router.push<void>('/record/session?back=1'));
      await _frames(tester, 12);
      final state = container.read(recordSessionProvider);
      final end = state.lines.whereType<EndLine>().where((line) => line.items.first.link.otherLineId == 'l_kawaguchiko_line');
      // 표식 칸이 없는 옛 판이면 표식도 없다
      if (end.isEmpty || !end.first.items.any((item) => reverseOn(item.link, DateSpan.parse('2026-11-16')) != null)) {
        await tester.pumpWidget(const SizedBox());
        container.dispose();
        continue;
      }
      final mark = find.byType(SwitchbackMark);
      final list = find.descendant(of: find.byType(ListView).last, matching: find.byType(Scrollable)).first;
      await tester.scrollUntilVisible(mark, 300, scrollable: list);
      // 끝 줄이 화면 아래 저장 막대 밑에 걸리면 조금 더 올린다(바뀜 표기로 환승 줄이 길어져 끝 줄이 내려감, 2026-11-19)
      await tester.drag(list, const Offset(0, -200));
      await tester.pumpAndSettle();
      await tester.tap(mark.first);
      await tester.pump();
      final word = switch (locale) { AppLocale.ko => '진행 방향을 바꿔', AppLocale.en => 'everse', AppLocale.ja => '進行方向を変えて' };
      expect(find.textContaining(word), findsOneWidget);
      expect(tester.takeException(), isNull);
      OneWayBubble.dismiss();
      await tester.pumpWidget(const SizedBox());
      container.dispose();
    }
    // 세션 화면과 말풍선이 남긴 지연 타이머를 흘려 보낸다
    await tester.pump(const Duration(seconds: 10));
    LocaleSettings.setLocaleSync(AppLocale.ko);
    tester.view.reset();
    tester.platformDispatcher.clearTextScaleFactorTestValue();
  });

  testWidgets('환승 묶음이 둘 이상이면 번호를 붙인다', skip: _skip != null, (tester) async {
    _phone(tester);
    final container = await _session(tester, rig, rig.line('도카이도 본선'), today: '2026-11-02');
    final state = container.read(recordSessionProvider);
    final numbered = state.lines
        .whereType<StopLine>()
        .where((line) => line.transfers.length > 1)
        .toList();
    expect(numbered, isNotEmpty);
    // 번호는 그 역에 있는 묶음의 차례다(지나감 → 위 → 아래 → 방향 모름). 없는 종류를 건너뛰지 않는다 (DESIGN §2.9, 10-2회차 D5)
    for (final line in numbered) {
      expect(line.transfers.map((g) => g.number), [for (var i = 1; i <= line.transfers.length; i++) i]);
      expect(line.transfers.map((g) => g.flow.index).toList(), [...line.transfers.map((g) => g.flow.index)]..sort());
    }
    expect(numbered.every((line) => line.transfers.length <= 4), isTrue);
  });

  testWidgets('폐역 표시를 끄면 그날 없는 역이 사라지고 켜면 돌아온다', skip: _skip != null, (tester) async {
    _phone(tester);
    final container = await _session(tester, rig, rig.line('소야 본선'), today: '2026-11-02');
    final before = container.read(recordSessionProvider).visible.length;
    await tester.runAsync(() async {
      container.read(displayOptionsProvider.notifier).state = const DisplayOptions(showClosed: false);
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await _frames(tester, 5);
    final hidden = container.read(recordSessionProvider);
    expect(hidden.visible.length, lessThan(before));
    expect(hidden.lines.whereType<ArchiveLine>(), isEmpty);
    await tester.runAsync(() async {
      container.read(displayOptionsProvider.notifier).state = const DisplayOptions();
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await _frames(tester, 5);
    expect(container.read(recordSessionProvider).visible.length, before);
  });

  testWidgets('순환은 두 방향의 거리를 보여 주고 고른 방향으로 칠한다', skip: _skip != null, (tester) async {
    _phone(tester);
    final network = rig.world.network;
    final route = network.routes.values.firstWhere((route) => route.closed);
    final container = await _session(tester, rig, route.lineId, routeId: route.id, a: 1, b: 3);
    final state = container.read(recordSessionProvider);
    final ways = state.ways!;
    expect(ways.up, isNot(ways.down));
    final session = container.read(recordSessionProvider.notifier);
    final longer = ways.up > ways.down ? seqUp : seqDown;
    session.setDirection(longer);
    await _frames(tester, 3);
    expect(container.read(recordSessionProvider).preview!.meters, [ways.up, ways.down].reduce(math.max));
  });

  testWidgets('이어서 타기를 끌어 올리면 목록이 된다', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        // 끌어 올려 펼치는 것은 기록이 셋 이상일 때다(적으면 고정 패널, 13회차 실기기)
        continueRowsProvider.overrideWith(
          (ref) async => [
            for (final id in const ['l', 'm', 'n'])
              LineRow(
                line: BrowseLine(
                  lineId: id,
                  score: const Score(numMeters: 1000, denMeters: 4000, numUnits: 1, denUnits: 2),
                ),
                strip: const LineStrip(totalMeters: 4000, segments: [StripSegment(0, 1000)]),
                startName: id == 'l' ? '처음역' : '다른역',
              ),
          ],
        ),
        nameBookProvider.overrideWithValue(
          const NameBook(lines: {'l': '시험선', 'm': '둘째선', 'n': '셋째선'}, routes: {}, operators: {}),
        ),
      ],
    );
    await tester.pumpWidget(
      TranslationProvider(
        child: UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: appTheme(Brightness.light),
            home: const Scaffold(body: Stack(fit: StackFit.expand, children: [ContinueSheet()])),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(LineTile), findsNothing);
    await tester.drag(find.text('이어서 타기'), const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(find.byType(LineTile), findsNWidgets(3));
    expect(find.text('처음역'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    container.dispose();
  });

  testWidgets('기록을 고치면 날짜와 메모가 바뀌고 다시 해석된다', skip: _skip != null, (tester) async {
    _phone(tester);
    final session = rig.session;
    final container = await _session(tester, rig, rig.line('야마노테선'), a: 2, b: 4);
    await tester.tap(find.text('기록하기'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await _frames(tester, 30);
    final rides = (await tester.runAsync(rig.live))!;
    final ride = rides.reduce((a, b) => a.createdAt >= b.createdAt ? a : b);
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (context, state) => const Scaffold(body: Text('처음'))),
        GoRoute(
          path: '/edit',
          builder: (context, state) => RecordEditScreen(rideId: ride.rideId.value),
        ),
      ],
    );
    await tester.pumpWidget(_app(router, container));
    await _frames(tester, 3);
    unawaited(router.push<void>('/edit'));
    await _frames(tester, 10);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await _frames(tester, 10);
    await tester.enterText(find.widgetWithText(TextField, '탑승일'), '2020-05');
    await tester.enterText(find.widgetWithText(TextField, '메모'), '처음 탄 날');
    await _frames(tester, 3);
    // 기록 직후의 안내가 아직 떠 있으면 아래쪽 버튼을 가린다
    ScaffoldMessenger.of(tester.element(find.byType(RecordEditScreen))).removeCurrentSnackBar();
    await _frames(tester, 3);
    await tester.ensureVisible(find.text('저장'));
    await _frames(tester, 3);
    await tester.tap(find.text('저장'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await _frames(tester, 20);
    final saved = (await tester.runAsync(() => session.records.ride(ride.rideId)))!;
    expect(saved.dateInput, '2020-05-XX');
    expect(saved.note, '처음 탄 날');
    expect(saved.updatedAt, greaterThan(ride.updatedAt));
    final list = (await tester.runAsync(() => RecordQueries(session.db).watchRides().first))!;
    expect(list.firstWhere((row) => row.rideId == ride.rideId).date, '2020-05-XX');
  });

  group('기록 수정의 구간 고치기', () {
    final t = AppLocale.ko.buildSync();

    /// 새 기록 하나를 저장하고 돌려준다. 역 선택기 화면은 띄우지 않는다
    Future<(ProviderContainer, Ride)> saved(WidgetTester tester, String line, {int a = 2, int b = 4, String? routeId}) async {
      final container = await _session(tester, rig, line, a: a, b: b, routeId: routeId);
      final outcome = await tester.runAsync(() => container.read(recordSessionProvider.notifier).save());
      return (container, ((outcome! as SaveDone).change.after.single as Ride));
    }

    Future<GoRouter> edit(WidgetTester tester, ProviderContainer container, Ride ride) async {
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (context, state) => const Scaffold(body: Text('처음'))),
          GoRoute(path: '/edit', builder: (context, state) => RecordEditScreen(rideId: ride.rideId.value)),
        ],
      );
      await tester.pumpWidget(_app(router, container));
      await _frames(tester, 3);
      unawaited(router.push<void>('/edit'));
      await _frames(tester, 10);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await _frames(tester, 10);
      return router;
    }

    /// 열린 역 선택기의 제 범위 컨테이너. 줄을 다 읽을 때까지 기다린다
    Future<ProviderContainer> picker(WidgetTester tester, {bool Function(RecordSessionState state)? until}) async {
      final ready = until ?? (state) => state.rows.isNotEmpty;
      for (var i = 0; i < 40; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await _frames(tester, 2);
        final found = find.byType(RecordSessionScreen);
        if (found.evaluate().isEmpty) continue;
        final scoped = ProviderScope.containerOf(tester.element(found));
        if (ready(scoped.read(recordSessionProvider))) {
          // 화면이 다 미끄러져 들어올 때까지 민다
          await _frames(tester, 30);
          return scoped;
        }
      }
      fail('역 선택기가 열리지 않았다');
    }

    Finder inSearch(Type type) => find.descendant(of: find.byType(LineSearchScreen), matching: find.byType(type));

    /// 쓰기를 기다리고 화면 넘김이 끝날 때까지 민다
    Future<void> settle(WidgetTester tester) async {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await _frames(tester, 60);
    }

    testWidgets('도착역을 바꿔 적용·저장하면 같은 기록이 바뀌고, 되돌리면 돌아오며, 기록 탭의 입력 상태는 그대로다', skip: _skip != null, (tester) async {
      _phone(tester);
      final (container, ride) = await saved(tester, rig.line('야마노테선'));
      final global = container.read(recordSessionProvider);
      final count = (await tester.runAsync(rig.live))!.length;
      await edit(tester, container, ride);
      // 맨 위가 구간 카드다. 그 아래 화살표는 겹치는 구간의 표시용 운행 계통 줄(1.1.0)이다
      expect(find.byIcon(Icons.chevron_right), findsWidgets);
      await tester.tap(find.byIcon(Icons.chevron_right).first);
      final scoped = await picker(tester, until: (state) => state.to != null);
      expect(identical(scoped, container), isFalse);
      final seeded = scoped.read(recordSessionProvider);
      expect(seeded.nameOf(seeded.from!.node), ride.legs.first.fromLabel);
      expect(seeded.to!.node, ride.legs.last.toNode.value);
      expect(seeded.dateInput, ride.dateInput);
      expect(seeded.editPristine, isTrue);
      // 다시 고르기 안내는 저장 줄의 한 줄뿐이다(위아래에 두 번 뜨지 않는다)
      expect(find.byWidgetPredicate((widget) => widget is NoWidowText && widget.text == t.session.repick), findsOneWidget);
      // 노선 상세로 나가는 단추 대신 노선 변경 단추다
      expect(find.byIcon(Icons.info_outline), findsNothing);
      expect(find.byTooltip(t.editRide.changeLine), findsOneWidget);
      final session = scoped.read(recordSessionProvider.notifier);
      final rows = seeded.rows;
      session.tap(rows[2]);
      session.tap(rows[6]);
      await _frames(tester, 3);
      expect(scoped.read(recordSessionProvider).editPristine, isFalse);
      await tester.tap(find.widgetWithText(FilledButton, t.editRide.apply));
      await settle(tester);
      expect(find.byType(RecordSessionScreen), findsNothing);
      expect(find.text(t.editRide.changed), findsOneWidget);
      expect(find.text(t.editRide.reset), findsOneWidget);
      await tester.tap(find.text(t.editRide.save));
      await settle(tester);
      expect(find.byType(RecordEditScreen), findsNothing);
      final after = (await tester.runAsync(() => rig.session.records.ride(ride.rideId)))!;
      expect(after.legs.last.toNode.value, rows[6].node);
      expect(after.legs.first.fromNode.value, rows[2].node);
      expect(after.createdAt, ride.createdAt);
      expect((await tester.runAsync(rig.live))!.length, count);
      // 기록 탭의 입력 상태는 건드리지 않는다
      final untouched = container.read(recordSessionProvider);
      expect((untouched.lineId, untouched.routeId, untouched.from?.seq, untouched.to?.seq),
          (global.lineId, global.routeId, global.from?.seq, global.to?.seq));
      await tester.tap(find.text(t.record.undo));
      await settle(tester);
      final back = (await tester.runAsync(() => rig.session.records.ride(ride.rideId)))!;
      expect(back.legs.map((leg) => (leg.fromNode, leg.toNode)), ride.legs.map((leg) => (leg.fromNode, leg.toNode)));
    });

    testWidgets('원래대로는 구간을 돌리고 고른 갈아탄 역을 다시 보이며, 고친 것이 있으면 닫기 전에 묻는다', skip: _skip != null, (tester) async {
      _phone(tester);
      final (container, ride) = await saved(tester, rig.line('야마노테선'), a: 1, b: 6);
      await edit(tester, container, ride);
      // 갈아탄 역 하나를 고른다
      await tester.tap(find.text(t.editRide.transfers));
      await _frames(tester, 30);
      final boxes = find.byType(CheckboxListTile);
      expect(boxes, findsWidgets);
      final first = tester.widget<CheckboxListTile>(boxes.first);
      final stopName = (first.title! as Text).data!;
      await tester.tap(boxes.first);
      await _frames(tester, 3);
      // 그 역을 지나지 않게 구간을 줄인다
      await tester.ensureVisible(find.byIcon(Icons.chevron_right).first);
      await tester.tap(find.byIcon(Icons.chevron_right).first);
      final scoped = await picker(tester, until: (state) => state.to != null);
      final session = scoped.read(recordSessionProvider.notifier);
      final rows = scoped.read(recordSessionProvider).rows;
      session.tap(rows[3]);
      session.tap(rows[5]);
      await _frames(tester, 3);
      await tester.tap(find.widgetWithText(FilledButton, t.editRide.apply));
      await settle(tester);
      expect(find.text(t.editRide.changed), findsOneWidget);
      expect(find.text(stopName), findsNothing);
      await tester.tap(find.text(t.editRide.reset));
      await _frames(tester, 10);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await _frames(tester, 10);
      expect(find.text(t.editRide.changed), findsNothing);
      expect(tester.widget<CheckboxListTile>(find.widgetWithText(CheckboxListTile, stopName)).value, isTrue);
      // 고친 것(갈아탄 역)이 남아 있어 닫기 전에 묻는다. 앱 바의 뒤로 단추도 그대로다
      expect(find.byType(BackButton), findsOneWidget);
      await tester.binding.handlePopRoute();
      await _frames(tester, 10);
      expect(find.text(t.editRide.discardTitle), findsOneWidget);
      await tester.tap(find.text(t.editRide.keepEditing));
      await _frames(tester, 10);
      expect(find.byType(RecordEditScreen), findsOneWidget);
      await tester.binding.handlePopRoute();
      await _frames(tester, 10);
      await tester.tap(find.text(t.editRide.discard));
      await _frames(tester, 20);
      expect(find.byType(RecordEditScreen), findsNothing);
      final kept = (await tester.runAsync(() => rig.session.records.ride(ride.rideId)))!;
      expect(kept.updatedAt, ride.updatedAt);
    });

    testWidgets('순환 기록을 그대로 적용하면 방향을 다시 묻지 않고 구간도 바뀌지 않는다', skip: _skip != null, (tester) async {
      _phone(tester);
      final network = rig.world.network;
      final route = network.routes.values.firstWhere((route) => route.closed);
      final container = await _session(tester, rig, route.lineId, routeId: route.id, a: 1, b: 0);
      final session = container.read(recordSessionProvider.notifier);
      final rows = container.read(recordSessionProvider).rows;
      session.tap(rows[rows.length - 2]);
      session.tap(rows[1]);
      await _frames(tester, 3);
      final outcome = await tester.runAsync(() => session.save());
      final ride = (outcome! as SaveDone).change.after.single as Ride;
      expect(ride.legs.single.direction, isNotNull);
      await edit(tester, container, ride);
      await tester.tap(find.byIcon(Icons.chevron_right).first);
      final scoped = await picker(tester, until: (state) => state.to != null);
      expect(scoped.read(recordSessionProvider).direction ?? scoped.read(recordSessionProvider).preview?.direction, ride.legs.single.direction);
      await tester.tap(find.widgetWithText(FilledButton, t.editRide.apply));
      await settle(tester);
      expect(find.byType(SimpleDialog), findsNothing);
      expect(find.byType(RecordSessionScreen), findsNothing);
      expect(find.text(t.editRide.changed), findsNothing);
    });

    testWidgets('기록 수정 선택기는 고치는 기록을 이미 탄 구간·머리 진행률·저장 미리 보기에서 뺀다', skip: _skip != null, (tester) async {
      _phone(tester);
      // 이 파일의 다른 시험이 타지 않는 노선이다
      const line = 'l_ome_line';
      final (container, ride) = await saved(tester, line, a: 1, b: 6);
      final network = rig.world.network;
      final edges = {for (final hit in RideInterpreter(network).ride(ride).edges) hit.edge};
      await tester.runAsync(() => container.read(unitHitsProvider.future));
      expect(container.read(scoreTableProvider(const BasisCurrent())).value!.byLine[line]!.numMeters, greaterThan(0));
      await edit(tester, container, ride);
      await tester.tap(find.byIcon(Icons.chevron_right).first);
      final scoped = await picker(tester, until: (state) => state.to != null && state.ridePreview != null);
      final state = scoped.read(recordSessionProvider);
      expect(state.editingRideId, ride.rideId);
      // 이 기록을 빼면 이 노선을 탄 기록이 없다: 고른 구간이 모두 새로 타는 구간이고 바뀌기 전은 0이다
      expect(state.ridePreview!.newMeters, greaterThan(0));
      expect(state.ridePreview!.before?.numMeters ?? 0, 0);
      expect(scoped.read(riddenEdgesExcludingProvider(ride.rideId)).value!.intersection(edges), isEmpty);
      expect(scoped.read(scoreTableExcludingProvider(ride.rideId)).value!.byLine[line]?.numMeters ?? 0, 0);
      // 노선 변경 단추는 맞바꾸기(⇄)와 다른 모양이다
      expect(find.byIcon(Icons.alt_route), findsOneWidget);
      // 노선·계통을 바꿔도 고치는 기록은 남는다
      await tester.runAsync(() => scoped.read(recordSessionProvider.notifier).setDate(null));
      expect(scoped.read(recordSessionProvider).editingRideId, ride.rideId);
      expect(tester.takeException(), isNull);
    });

    testWidgets('저장 줄의 ⇄는 출발·도착을 맞바꾸고, 적용하면 두 끝의 승하차도 함께 맞바뀐다', skip: _skip != null, (tester) async {
      _phone(tester);
      final (container, ride) = await saved(tester, 'l_nambu_line', a: 1, b: 5);
      await edit(tester, container, ride);
      // 탄 역을 통과로 바꿔 둔다
      await tester.tap(find.text(t.editRide.fromAlighted));
      await _frames(tester, 3);
      await tester.tap(find.byIcon(Icons.chevron_right).first);
      final scoped = await picker(tester, until: (state) => state.to != null);
      final before = scoped.read(recordSessionProvider);
      expect(before.canSwap, isTrue);
      await tester.tap(find.byTooltip(t.session.swapEndpoints));
      await _frames(tester, 3);
      final after = scoped.read(recordSessionProvider);
      expect((after.from!.node, after.to!.node), (before.to!.node, before.from!.node));
      expect(after.preview!.meters, before.preview!.meters);
      await tester.tap(find.widgetWithText(FilledButton, t.editRide.apply));
      await settle(tester);
      expect(find.byType(RecordSessionScreen), findsNothing);
      final switches = tester.widgetList<SwitchListTile>(find.byType(SwitchListTile)).toList();
      expect((switches[0].value, switches[1].value), (true, false));
      await tester.tap(find.text(t.editRide.save));
      await settle(tester);
      final stored = (await tester.runAsync(() => rig.session.records.ride(ride.rideId)))!;
      expect((stored.legs.first.fromNode, stored.legs.last.toNode), (ride.legs.last.toNode, ride.legs.first.fromNode));
      expect((stored.fromAlighted, stored.toAlighted), (true, false));
    });

    testWidgets('여러 노선에 걸친 운행 계통 기록은 계통으로 다시 골라 고치고 운행 계통이 남는다', skip: _skip != null, (tester) async {
      _phone(tester);
      const serviceId = 's_fujikyu';
      final container = ProviderContainer(overrides: rig.overrides());
      addTearDown(container.dispose);
      final service = container.read(serviceSessionProvider.notifier);
      await tester.runAsync(() => service.open(serviceId));
      final halts = container.read(serviceSessionProvider).stops.where((stop) => container.read(serviceSessionProvider).open.contains(stop.node)).toList();
      service.tap(halts.first);
      service.tap(halts.last);
      final outcome = (await tester.runAsync(service.save))! as ServiceSaved;
      final ride = outcome.change.after.single as Ride;
      final network = rig.world.network;
      expect({for (final leg in ride.legs) leg.lineId}.length, greaterThan(1));
      expect(canEditRoute(network, ride), isFalse);
      expect(canRepickService(network, ride), isTrue);
      await edit(tester, container, ride);
      expect(find.text(t.editRide.serviceRepick), findsOneWidget);
      await tester.tap(find.byIcon(Icons.chevron_right).first);
      ProviderContainer? scoped;
      for (var i = 0; i < 40 && scoped == null; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await _frames(tester, 2);
        final found = find.byType(ServiceSessionScreen);
        if (found.evaluate().isEmpty) continue;
        final candidate = ProviderScope.containerOf(tester.element(found));
        if (candidate.read(serviceSessionProvider).to != null) scoped = candidate;
      }
      expect(scoped, isNotNull, reason: '저장된 구간이 다시 골라져야 한다');
      expect(identical(scoped, container), isFalse);
      final restored = scoped!.read(serviceSessionProvider);
      expect((restored.from!.node, restored.to!.node), (halts.first.node, halts.last.node));
      expect(restored.dateInput, ride.dateInput);
      // 도착역을 하나 앞으로 당긴다
      final shorter = restored.stops.where((stop) => restored.open.contains(stop.node)).toList();
      final controller = scoped.read(serviceSessionProvider.notifier);
      controller.tap(shorter.first);
      controller.tap(shorter[shorter.length - 2]);
      await _frames(tester, 30);
      await tester.tap(find.widgetWithText(FilledButton, t.editRide.apply));
      await settle(tester);
      expect(find.byType(ServiceSessionScreen), findsNothing);
      expect(find.text(t.editRide.changed), findsOneWidget);
      await tester.tap(find.text(t.editRide.save));
      await settle(tester);
      final stored = (await tester.runAsync(() => rig.session.records.ride(ride.rideId)))!;
      expect(stored.serviceId?.value, serviceId);
      expect(stored.legs.last.toNode.value, isNot(ride.legs.last.toNode.value));
      expect(tester.takeException(), isNull);
    });

    testWidgets('노선을 찾지 못한 기록은 노선부터 골라 고치고, 탑승일은 기록의 날짜 그대로다', skip: _skip != null, (tester) async {
      _phone(tester);
      final container = ProviderContainer(overrides: rig.overrides(today: '2026-11-02'));
      addTearDown(container.dispose);
      const ride = Ride(
        rideId: RideId('unmatched-edit'),
        datasetVersion: 'x',
        createdAt: 5,
        updatedAt: 5,
        deviceId: 'd',
        dateInput: '2020-05-XX',
        importSource: 'noritsubushi',
        legs: [
          RideLeg(
            seq: 0,
            lineId: LineId(unmatchedRef),
            routeId: RouteId(unmatchedRef),
            fromNode: NodeId(unmatchedRef),
            toNode: NodeId(unmatchedRef),
            lineLabel: '謎線',
            fromLabel: '赤',
            toLabel: '青',
          ),
        ],
      );
      await tester.runAsync(() => rig.session.records.apply(const Change(before: [], after: [ride])));
      await edit(tester, container, ride);
      expect(find.text(t.editRide.needsCheck), findsOneWidget);
      await tester.tap(find.byIcon(Icons.chevron_right).first);
      await _frames(tester, 10);
      // 고르기 전용 검색: 여러 노선 기록 줄이 없다
      expect(find.text(t.journey.title), findsNothing);
      await tester.enterText(inSearch(TextField), '야마노테선');
      for (var i = 0; i < 20 && inSearch(ListTile).evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await _frames(tester, 3);
      }
      expect(find.byIcon(Icons.map_outlined), findsNothing);
      await tester.tap(inSearch(ListTile).first);
      final scoped = await picker(tester);
      expect(scoped.read(recordSessionProvider).dateInput, '2020-05-XX');
      // 노선 변경도 고르던 탑승일 그대로 연다
      await tester.tap(find.byTooltip(t.editRide.changeLine));
      await _frames(tester, 10);
      await tester.enterText(inSearch(TextField), '야마노테선');
      for (var i = 0; i < 20 && inSearch(ListTile).evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await _frames(tester, 3);
      }
      await tester.tap(inSearch(ListTile).first);
      await settle(tester);
      expect(scoped.read(recordSessionProvider).dateInput, '2020-05-XX');
      final rows = scoped.read(recordSessionProvider).rows;
      final session = scoped.read(recordSessionProvider.notifier);
      session.tap(rows[1]);
      session.tap(rows[3]);
      await _frames(tester, 3);
      await tester.tap(find.widgetWithText(FilledButton, t.editRide.apply));
      await settle(tester);
      expect(find.text(t.editRide.needsCheck), findsNothing);
      await tester.tap(find.text(t.editRide.save));
      await settle(tester);
      final after = (await tester.runAsync(() => rig.session.records.ride(ride.rideId)))!;
      expect(after.legs.single.fromNode.value, rows[1].node);
      expect(after.dateInput, '2020-05-XX');
      expect(after.importSource, 'noritsubushi');
      // 되돌리기 안내가 저절로 닫힐 때까지 민다
      await tester.pump(const Duration(seconds: 10));
      await _frames(tester, 30);
    });
  });

  testWidgets('방문은 완주율을 바꾸지 않고 지도의 점만 칠한다', skip: _skip != null, (tester) async {
    _phone(tester);
    final network = rig.world.network;
    final node = network.stops(network.routes.values.first.id).first.node;
    final container = ProviderContainer(overrides: rig.overrides(today: '2026-11-02'));
    addTearDown(container.dispose);
    final commands = container.read(recordCommandsProvider);
    final queries = RecordQueries(rig.session.db);
    final before = (await tester.runAsync(rig.live))!.length;
    await tester.runAsync(
      () => commands.addVisit(node: node, label: '시험역', deviceId: 'd', id: 'visit-1'),
    );
    final visits = (await tester.runAsync(() => queries.watchVisits(today: '2100-01-01').first))!;
    expect(visits.single.label, '시험역');
    expect((await tester.runAsync(rig.live))!.length, before);
    await tester.runAsync(() => commands.deleteVisit(const VisitId('visit-1')));
    expect((await tester.runAsync(() => queries.watchVisits(today: '2100-01-01').first))!, isEmpty);
  });

  /// 北陸本線을 열고 [from], [to] 역을 골라 저장한다. 저장한 기록과 목록의 요약을 돌려준다 (DESIGN §8.0.1 이관 구간).
  Future<(Ride, RideSummary)> saveOnHokuriku(
    WidgetTester tester,
    String from,
    String to, {
    bool dateUnknown = false,
  }) async {
    final container = await _session(tester, rig, 'l_hokuriku_main_line', today: '2026-11-07', dateUnknown: dateUnknown);
    final session = container.read(recordSessionProvider.notifier);
    SelectorRow at(String node) => container.read(recordSessionProvider).rows.singleWhere((row) => row.node == node);
    session.clearPicks();
    session.tap(at(from));
    session.tap(at(to));
    await _frames(tester, 3);
    final state = container.read(recordSessionProvider);
    expect(state.preview?.saved, isTrue);
    // 고른 두 역 사이가 칠해진다
    expect(state.rows.where((row) => state.isPicked(row.seq)).map((row) => row.node), containsAll([from, to]));
    final before = (await tester.runAsync(rig.live))!.length;
    await tester.tap(find.text('기록하기'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await _frames(tester, 30);
    final rides = (await tester.runAsync(rig.live))!;
    expect(rides.length, before + 1);
    final saved = rides.reduce((a, b) => a.createdAt >= b.createdAt ? a : b);
    final list = (await tester.runAsync(() => RecordQueries(rig.session.db).watchRides().first))!;
    return (saved, list.singleWhere((ride) => ride.rideId == saved.rideId));
  }

  testWidgets('이관 뒤 날짜에 구간 안의 새 역을 골라 저장하면 이어받은 노선과 그 km로 저장된다', skip: _skip != null, (tester) async {
    _phone(tester);
    final (saved, summary) = await saveOnHokuriku(tester, 'n_shikibu', 'n_fukui');
    final derived = RideInterpreter(rig.world.network).ride(saved);
    // ハピラインふくい線 しきぶ 33.3km → 福井 54.0km
    expect([for (final leg in derived.legs) (leg.lineId, leg.km10)], [('l_hapi_line_fukui_line', 207)]);
    expect(derived.date, '2026-11-07');
    expect(summary.lineId, 'l_hapi_line_fukui_line');
    expect(summary.km10, 207);
    expect(summary.lineLabel, '하피라인 후쿠이선');
  });

  testWidgets('국철 쪽 역에서 이관 뒤 새 역까지 고르면 두 노선에 나눠 저장된다', skip: _skip != null, (tester) async {
    _phone(tester);
    final (saved, summary) = await saveOnHokuriku(tester, 'n_shin_hikida', 'n_shikibu');
    final derived = RideInterpreter(rig.world.network).ride(saved);
    // 新疋田 39.2km → 敦賀 45.9km는 北陸本線, 敦賀 → しきぶ 33.3km는 ハピラインふくい線
    expect([for (final leg in derived.legs) (leg.lineId, leg.km10)], [
      ('l_hokuriku_main_line', 67),
      ('l_hapi_line_fukui_line', 333),
    ]);
    expect(summary.km10, 400);
  });

  testWidgets('날짜 모름에서 이관 뒤 새 역을 고르면 이어받은 노선 계통으로 저장된다', skip: _skip != null, (tester) async {
    _phone(tester);
    final (saved, summary) = await saveOnHokuriku(tester, 'n_shikibu', 'n_fukui', dateUnknown: true);
    expect(saved.dateInput, isNull);
    expect([for (final leg in saved.legs) (leg.lineId, leg.routeId, leg.fromNode, leg.toNode, leg.lineLabel)], [
      ('l_hapi_line_fukui_line', 'r_hapi_line_fukui_line', 'n_shikibu', 'n_fukui', '하피라인 후쿠이선'),
    ]);
    expect(summary.km10, 207);
  });

  testWidgets('뒤쪽 역을 먼저 누르면 그 역이 출발역, 다음에 누른 역이 도착역으로 저장된다', skip: _skip != null, (tester) async {
    _phone(tester);
    final (saved, summary) = await saveOnHokuriku(tester, 'n_fukui', 'n_shikibu', dateUnknown: true);
    expect([for (final leg in saved.legs) (leg.fromNode, leg.toNode)], [('n_fukui', 'n_shikibu')]);
    expect(summary.km10, 207);
  });






  group('한 방향 운행·정차 (DESIGN §8)', () {
    Future<(ProviderContainer, SelectorRow Function(String))> open(WidgetTester tester, String line, String route, {String? date}) async {
      final container = ProviderContainer(overrides: rig.overrides(today: '2026-11-07'));
      addTearDown(container.dispose);
      final session = container.read(recordSessionProvider.notifier);
      await tester.runAsync(() async {
        await session.open(lineId: line, routeId: route);
        if (date != null) await session.setDate(date);
      });
      SelectorRow at(String node) => container.read(recordSessionProvider).rows.firstWhere((row) => row.node == node);
      return (container, at);
    }

    testWidgets('한 방향 순환을 거꾸로 고르면 돌아가는 길로 받고 알린다', skip: _skip != null, (tester) async {
      final (container, at) = await open(tester, 'l_yukarigaoka_line', 'r_yukarigaoka_line');
      final session = container.read(recordSessionProvider.notifier);
      expect(container.read(recordSessionProvider).oneWayGaps.whereType<bool>(), isNotEmpty);
      expect(session.tap(at('n_chugakko')), isNull);
      final note = session.tap(at('n_joshidai'));
      expect(note?.kind, OneWayKind.around);
      final state = container.read(recordSessionProvider);
      // 中学校→井野→公園→女子大 = 0.8 + 0.6 + 0.9
      expect(state.preview?.meters, 2300);
      expect(state.ways, isNull);
      // 방향 바꾸기는 女子大→中学校로 바로 간다
      expect(session.reverse(note!), isNull);
      expect(container.read(recordSessionProvider).preview?.meters, 800);
    });

    testWidgets('한 방향 열차만 서는 역을 거꾸로 고르면 받지 않고, 방향 바꾸기로 뒤집는다', skip: _skip != null, (tester) async {
      final (container, at) = await open(tester, 'l_joban_line', 'r_joban_line', date: '2026-02-20');
      final session = container.read(recordSessionProvider.notifier);
      final kairakuen = at('n_kairakuen');
      expect(container.read(recordSessionProvider).stopDirections[kairakuen.seq]?.label, 'down');
      session.tap(at('n_mito'));
      final note = session.tap(kairakuen);
      expect(note?.kind, OneWayKind.stop);
      expect(note?.label, 'down');
      var state = container.read(recordSessionProvider);
      expect(state.from?.node, 'n_mito');
      expect(state.to, isNull);
      session.reverse(note!);
      state = container.read(recordSessionProvider);
      expect((state.from?.node, state.to?.node), ('n_kairakuen', 'n_mito'));
      expect(state.preview?.saved, isTrue);
    });

    testWidgets('⇄: 한 방향 열차만 서는 역 쪽으로 맞바꾸면 받지 않고 고른 것을 둔다(방향 바꾸기 없음)', skip: _skip != null, (tester) async {
      final (container, at) = await open(tester, 'l_joban_line', 'r_joban_line', date: '2026-02-20');
      final session = container.read(recordSessionProvider.notifier);
      session.tap(at('n_kairakuen'));
      expect(session.tap(at('n_mito')), isNull);
      final note = session.swap();
      expect((note?.kind, note?.canReverse), (OneWayKind.stop, false));
      final state = container.read(recordSessionProvider);
      expect((state.from?.node, state.to?.node), ('n_kairakuen', 'n_mito'));
      expect(state.preview?.saved, isTrue);
    });

    testWidgets('⇄: 한 방향 순환은 맞바꾸면 갈 수 있는 쪽으로 돌고, 양방향 순환은 같은 선로를 거꾸로 돈다', skip: _skip != null, (tester) async {
      final (container, at) = await open(tester, 'l_yukarigaoka_line', 'r_yukarigaoka_line');
      final session = container.read(recordSessionProvider.notifier);
      session.tap(at('n_chugakko'));
      expect(session.tap(at('n_joshidai'))?.kind, OneWayKind.around);
      expect(session.swap(), isNull);
      var state = container.read(recordSessionProvider);
      expect((state.from?.node, state.to?.node, state.preview?.meters), ('n_joshidai', 'n_chugakko', 800));
      // 양방향 순환: 고른 쪽의 반대로 돌아 같은 칸을 지난다
      final network = rig.world.network;
      final loop = network.routes.values.firstWhere((route) => route.closed && route.role == 'main' && !network.hasOneWay(route.id));
      await tester.runAsync(() => session.open(lineId: loop.lineId, routeId: loop.id));
      final rows = container.read(recordSessionProvider).rows.where((row) => row.selectable).toList();
      session.tap(rows[1]);
      session.tap(rows[5]);
      session.setDirection(seqDown);
      final before = container.read(recordSessionProvider);
      final edges = before.preview!.edges.toSet();
      expect(session.swap(), isNull);
      state = container.read(recordSessionProvider);
      expect((state.from?.node, state.to?.node), (rows[5].node, rows[1].node));
      expect(state.direction, seqUp);
      expect(state.preview!.edges.toSet(), edges);
      expect(state.preview!.meters, before.preview!.meters);
    });

    testWidgets('하차전용 역은 첫 탭에서 바로 알리고 출발역으로 받지 않는다', skip: _skip != null, (tester) async {
      final (container, at) = await open(tester, 'l_joban_line', 'r_joban_line', date: '1960-03-01');
      final session = container.read(recordSessionProvider.notifier);
      final kairakuen = at('n_kairakuen');
      expect(container.read(recordSessionProvider).stopDirections[kairakuen.seq]?.use, 'alight');
      final note = session.tap(kairakuen);
      expect((note?.kind, note?.alight, note?.canReverse), (OneWayKind.stop, true, false));
      expect(container.read(recordSessionProvider).from, isNull);
      // 도착역으로는 고를 수 있다
      session.tap(at('n_akatsuka_joban'));
      expect(session.tap(kairakuen), isNull);
      expect(container.read(recordSessionProvider).preview?.saved, isTrue);
    });

    testWidgets('한 방향으로만 다니는 구간을 거꾸로 고르면 받지 않는다', skip: _skip != null, (tester) async {
      // 東海道本線 大垣–関ケ原 新垂井 경유 계통은 내려가는 열차만 다닌다. 그 계통 칩에서 거꾸로 고르면 받지 않는다
      final (container, at) = await open(tester, 'l_tokaido_main_line', 'r_tokaido_main_line_ogaki_sekigahara', date: '1970-06-01');
      final session = container.read(recordSessionProvider.notifier);
      session.tap(at('n_sekigahara'));
      final note = session.tap(at('n_ogaki'));
      expect(note?.kind, OneWayKind.section);
      expect(container.read(recordSessionProvider).to, isNull);
      session.reverse(note!);
      expect(container.read(recordSessionProvider).preview?.saved, isTrue);
    });

    testWidgets('자기 역이 없는 한 방향 계통은 칩이 없고, 본선 열에서는 다른 선로로 거꾸로 갈 수 있다', skip: _skip != null, (tester) async {
      // 函館本線 藤城線(七飯→大沼 내려가는 열차만)은 따로 된 역이 없어 칩을 만들지 않는다(DESIGN §8.3 규칙 4). 大沼→七飯은 仁山 경유 본선이다
      final (container, at) = await open(tester, 'l_hakodate_main_line', 'r_hakodate_main_line');
      final session = container.read(recordSessionProvider.notifier);
      session.tap(at('n_onuma'));
      expect(session.tap(at('n_nanae')), isNull);
      final state = container.read(recordSessionProvider);
      expect(state.preview?.saved, isTrue);
      expect(state.preview?.legs.map((l) => l.routeId), ['r_hakodate_main_line']);
    });
  });

  test('경로가 끝을 넘으면 그 사이만 칠한다', () {
    SelectorRow row(int seq, String node) => SelectorRow(
          seq: seq,
          node: node,
          state: StopState.open,
          selectable: true,
          
          kmCum: null,
          links: const [],
        );
    final rows = [row(0, 'x'), row(1, 'y'), row(2, 'z'), row(3, 'x')];
    final wrapped = PickedPath.of(rows, const ['z', 'x']);
    expect(wrapped.below, {2});
    expect(wrapped.stops, {0, 2, 3});
    final plain = PickedPath.of(rows, const ['x', 'hidden', 'y', 'z']);
    expect(plain.below, {0, 1});
  });

  // 전수 화면 점검: 모든 계통의 세션 화면과 모든 분류의 노선 일람을 좁은 폰·큰 글자로 끝까지 내려 그리기 오류(넘침 등)가 없는지 본다.
  // 오래 걸려 FULL_RENDER=1일 때만 돈다 (`FULL_RENDER=1 flutter test test/flows_test.dart --plain-name 전수`)
  final full = Platform.environment['FULL_RENDER'] == '1' ? null : 'FULL_RENDER=1일 때만';
  // 영어는 글이 길어 칩·줄이 넘치기 쉽다. 한국어만이 아니라 세 언어 모두 좁은 폰·큰 글자로 본다 (사용자 지시 2026-11-12)
  for (final (width, scale, locale) in const [
    (390.0, 1.0, AppLocale.ko),
    (360.0, maxTextScale, AppLocale.ko),
    (390.0, 1.0, AppLocale.en),
    (360.0, maxTextScale, AppLocale.en),
    (360.0, maxTextScale, AppLocale.ja),
  ]) {
    testWidgets('전수: 모든 계통의 세션 화면을 끝까지 내려도 그리기 오류가 없다 (폭 $width, 글자 $scale배, ${locale.languageCode})',
        skip: _skip != null || full != null, (tester) async {
      LocaleSettings.setLocaleSync(locale);
      addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
      tester.view.physicalSize = Size(width * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final network = rig.world.network;
      final failures = <String>[];
      var screens = 0, steps = 0;
      final only = Platform.environment['FULL_RENDER_ROUTE'];
      // 한 계통만 보거나 FULL_RENDER_VERBOSE=1이면 넘친 위젯과 글을 알 수 있게 오류 내용을 모두 찍는다
      if (only != null || Platform.environment['FULL_RENDER_VERBOSE'] == '1') {
        final previous = FlutterError.onError;
        FlutterError.onError = (details) {
          // ignore: avoid_print
          print(details.toString());
          previous?.call(details);
        };
        addTearDown(() => FlutterError.onError = previous);
      }
      for (final routeId in network.routes.keys.where((r) => only == null || r == only).toList()..sort()) {
        for (final unknown in const [false, true]) {
          final container = ProviderContainer(overrides: rig.overrides(today: '2026-11-11', locale: locale));
          final session = container.read(recordSessionProvider.notifier);
          await tester.runAsync(
            () => session.open(lineId: network.routes[routeId]!.lineId, routeId: routeId, dateUnknown: unknown),
          );
          final router = _router(const Text('처음'));
          await tester.pumpWidget(_app(router, container, locale: locale));
          await _frames(tester, 2);
          unawaited(router.push<void>('/record/session?back=1'));
          await _frames(tester, 12);
          Object? error = tester.takeException();
          var leaked = _leakedId(tester);
          final list = find.byType(ListView);
          for (var step = 0; error == null && list.evaluate().isNotEmpty && step < 200; step++) {
            final scrollable = tester.state<ScrollableState>(
              find.descendant(of: list.last, matching: find.byType(Scrollable)).first,
            );
            if (scrollable.position.pixels >= scrollable.position.maxScrollExtent) break;
            await tester.drag(list.last, const Offset(0, -600), warnIfMissed: false);
            await _frames(tester, 4);
            error = tester.takeException();
            leaked ??= _leakedId(tester);
            steps++;
          }
          screens++;
          if (only != null) {
            final rows = container.read(recordSessionProvider).rows.length;
            // ignore: avoid_print
            print('$routeId 행 $rows, 내림 $steps, 보이는 줄 ${find.byType(ListView).evaluate().length}');
          }
          if (error != null) failures.add('$routeId ${unknown ? '날짜 모름' : '오늘'}: ${'$error'.split('\n').first}');
          if (leaked != null) failures.add('$routeId ${unknown ? '날짜 모름' : '오늘'}: 화면에 ID $leaked');
          await tester.pumpWidget(const SizedBox());
          container.dispose();
        }
      }
      // 세션 화면이 남긴 지연 타이머를 흘려 보낸다
      await tester.pump(const Duration(seconds: 10));
      // ignore: avoid_print
      print('세션 화면 $screens개, 내림 $steps번, 오류 ${failures.length}');
      if (only == null) expect(screens, network.routes.length * 2);
      expect(failures, isEmpty, reason: failures.take(30).join('\n'));
    }, timeout: const Timeout(Duration(hours: 2)));

    testWidgets('전수: 모든 분류·사업자의 노선 일람을 끝까지 내려도 그리기 오류가 없다 (폭 $width, 글자 $scale배, ${locale.languageCode})',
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
      final network = rig.world.network;
      final failures = <String>[];
      for (final era in BrowseEra.values) {
        final tree = browseTree(network, era: era, hits: const {}, today: '2026-11-11');
        for (final category in tree.categories) {
          for (final operator in category.operators) {
            final container = ProviderContainer(
              overrides: [
                ...rig.overrides(today: '2026-11-11', locale: locale),
                unitHitsProvider.overrideWith((ref) => Stream.value(const <int, String?>{})),
              ],
            );
            await tester.pumpWidget(
              _app(
                _router(LineListScreen(era: era, category: category.category, operatorId: operator.operatorId)),
                container,
                locale: locale,
              ),
            );
            await _frames(tester, 6);
            Object? error = tester.takeException();
            var leaked = _leakedId(tester);
            final list = find.byType(Scrollable);
            for (var step = 0; error == null && list.evaluate().isNotEmpty && step < 100; step++) {
              final scrollable = tester.state<ScrollableState>(list.first);
              if (scrollable.position.pixels >= scrollable.position.maxScrollExtent) break;
              await tester.drag(list.first, const Offset(0, -600), warnIfMissed: false);
              await _frames(tester, 3);
              error = tester.takeException();
              leaked ??= _leakedId(tester);
            }
            if (error != null && failures.isEmpty) {
              // 넘친 가로 줄의 글자를 찾아 적는다
              for (final flex in tester.allRenderObjects.whereType<RenderFlex>()) {
                if (flex.direction != Axis.horizontal) continue;
                var used = 0.0;
                flex.visitChildren((child) => used += (child as RenderBox).size.width);
                if (used <= flex.size.width + 0.5) continue;
                final texts = <String>[];
                void walk(RenderObject node) {
                  if (node is RenderParagraph) texts.add(node.text.toPlainText());
                  node.visitChildren(walk);
                }
                walk(flex);
                // ignore: avoid_print
                print('넘침 ${used - flex.size.width}: ${texts.join(' | ')}');
              }
            }
            if (error != null) failures.add('${era.name} ${category.category} ${operator.operatorId}: ${'$error'.split('\n').first}');
            if (leaked != null) failures.add('${era.name} ${category.category} ${operator.operatorId}: 화면에 ID $leaked');
            await tester.pumpWidget(const SizedBox());
            container.dispose();
          }
        }
      }
      expect(failures, isEmpty, reason: failures.take(30).join('\n'));
    }, timeout: const Timeout(Duration(hours: 1)));
  }
}
