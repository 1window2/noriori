import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show CheckedState;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori/app/bootstrap.dart' show PackWorld;
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/features/record/controller/record_session_controller.dart';
import 'package:noriori/features/record/ui/fold_view.dart';
import 'package:noriori/features/record/controller/service_session_controller.dart';
import 'package:noriori/features/record/ui/record_session_screen.dart';
import 'package:noriori/features/record/ui/service_session_screen.dart';
import 'package:noriori/features/record/ui/session_lines.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

// 역 선택기의 역 찾기 (DESIGN §8 역 찾기, 9회차 4차 점검 R4B-07)와 입력 화면의 읽는 글 (A20, R4B-17). 실제 판으로 돈다.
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
  _Rig(this.session, this.world);

  final AppSession session;
  final PackWorld world;

  List<Override> overrides(AppLocale locale) => [
        sessionProvider.overrideWithValue(session),
        networkProvider.overrideWithValue(world.network),
        nameBookProvider.overrideWithValue(world.books[locale]!),
        packReaderProvider.overrideWithValue(PackReader(session.db, languages: nameLanguages(locale))),
        editionProvider.overrideWithValue(session.pack.edition),
        todayProvider.overrideWithValue('2026-11-11'),
      ];
}

Future<_Rig> _open() async {
  final dir = Directory.systemTemp.createTempSync('search');
  PackWorld? world;
  final outcome = await ColdStart(
    paths: StorePaths(dir),
    assets: _FileAssets(),
    appBuild: 1,
    supportedPackSchema: supportedPackSchema,
    connect: openDirect,
    interpreter: (db) async {
      final network = Network(await NetworkReader(db).read());
      world = PackWorld(network: network, books: {
        for (final locale in AppLocale.values) locale: await PackReader(db, languages: nameLanguages(locale)).nameBook(),
      });
      return RideInterpreter(network);
    },
    now: () => DateTime.now().millisecondsSinceEpoch,
  ).run();
  return _Rig((outcome as StartReady).session, world!);
}

Future<void> _frames(WidgetTester tester, [int count = 20]) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

/// 좁은 폭(360)·큰 글자(1.4배)로 세션 화면을 띄운다. 이 화면의 전수 점검(flows_test)과 같은 크기다.
Future<ProviderContainer> _screen(WidgetTester tester, _Rig rig, AppLocale locale, String lineId, {double width = 360, String? service, bool dateUnknown = true}) async {
  tester.view.physicalSize = Size(width, 740);
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = 1.4;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  LocaleSettings.setLocaleSync(locale);
  addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
  final container = ProviderContainer(overrides: rig.overrides(locale));
  addTearDown(container.dispose);
  if (service == null) {
    await tester.runAsync(() => container.read(recordSessionProvider.notifier).open(lineId: lineId, dateUnknown: dateUnknown));
  }
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (context, state) => const Scaffold(body: Text('처음'))),
      GoRoute(path: '/record/session', builder: (context, state) => const RecordSessionScreen()),
      GoRoute(path: '/service/:id', builder: (context, state) => ServiceSessionScreen(serviceId: state.pathParameters['id']!)),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    TranslationProvider(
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
    ),
  );
  await _frames(tester, 3);
  unawaited(router.push<void>(service == null ? '/record/session' : '/service/$service'));
  if (service != null) {
    // 운행 계통은 화면이 열리며 이름을 읽는다(진짜 DB 읽기)
    for (var i = 0; i < 20 && container.read(serviceSessionProvider).stops.isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await _frames(tester, 2);
    }
  }
  await _frames(tester, 30);
  return container;
}

/// 접힌 선형이 있고, 그 안에 고를 수 있으면서 본선에는 없는 이름의 역이 있는 노선을 찾는다.
/// 판이 바뀌어도 시험이 따라가게 이름을 못 박지 않는다.
Future<({String lineId, FoldLine fold, SelectorRow row})?> _foldedStop(WidgetTester tester, _Rig rig, AppLocale locale) async {
  final network = rig.world.network;
  final container = ProviderContainer(overrides: rig.overrides(locale));
  addTearDown(container.dispose);
  final session = container.read(recordSessionProvider.notifier);
  final lines = {for (final route in network.routes.values) route.lineId}.toList()..sort();
  for (final lineId in lines) {
    await tester.runAsync(() => session.open(lineId: lineId, dateUnknown: true));
    final state = container.read(recordSessionProvider);
    final main = {for (final row in state.visible) state.nameOf(row.node)};
    for (final fold in state.lines.whereType<FoldLine>()) {
      // 역이 하나뿐인 선형은 늘 펼쳐져 있다
      if (fold.fold.single) continue;
      for (final row in fold.fold.rows.rows) {
        final name = state.nameOf(row.node);
        final same = state.rows.where((other) => state.nameOf(other.node).contains(name)).length;
        if (row.selectable && !main.contains(name) && same == 1 && name.length >= 2) return (lineId: lineId, fold: fold, row: row);
      }
    }
  }
  return null;
}

void main() {
  late _Rig rig;

  setUpAll(() async {
    if (_skip == null) rig = await _open();
  });

  for (final locale in AppLocale.values) {
    final code = locale.languageCode;

    testWidgets('접힌 선형 안의 역도 찾기에 나오고, 골라서 닫으면 그 선형이 펴져 목록에 보인다 ($code)', skip: _skip != null, (tester) async {
      final t = locale.buildSync().session;
      final target = await _foldedStop(tester, rig, locale);
      expect(target, isNotNull, reason: '이 판에 접힌 선형 안의 고를 수 있는 역이 없다');
      final container = await _screen(tester, rig, locale, target!.lineId);
      RecordSessionState state() => container.read(recordSessionProvider);
      // 다시 연 줄에서 같은 역을 찾는다(줄 객체는 열 때마다 새로 만든다)
      final fold = state().lines.whereType<FoldLine>().firstWhere((f) => foldKey(f) == foldKey(target.fold));
      final row = fold.fold.rows.rows.firstWhere((r) => r.node == target.row.node);
      final name = state().nameOf(row.node);
      Finder tileOf(SelectorRow row) =>
          find.byWidgetPredicate((widget) => widget is SessionLineTile && widget.line is StopLine && (widget.line as StopLine).row.seq == row.seq);
      // 접힌 채라 목록에는 없다
      expect(tileOf(row), findsNothing);

      await tester.tap(find.byTooltip(t.findStop));
      await _frames(tester, 5);
      await tester.enterText(find.byType(TextField), name);
      await _frames(tester, 5);
      expect(tileOf(row), findsOneWidget, reason: '$name이 찾기 결과에 없다');
      expect(find.byType(FoldHeadTile), findsNothing, reason: '찾기 결과는 역만이다');
      expect(tester.takeException(), isNull);

      await tester.tap(tileOf(row));
      await _frames(tester, 5);
      expect(state().from?.seq, row.seq);
      expect(tester.takeException(), isNull);

      // 찾기를 닫으면 접힌 선형이 펴지고 고른 역이 목록에 보인다
      await tester.tap(find.byIcon(Icons.close));
      await _frames(tester, 40);
      expect(find.byType(TextField), findsNothing);
      expect(tileOf(row), findsOneWidget, reason: '접힌 선형이 펴지고 그 역으로 옮겨야 한다');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('일본어판은 읽기(히라가나·가타카나)로도 찾는다', skip: _skip != null, (tester) async {
    final t = AppLocale.ja.buildSync().session;
    final container = await _screen(tester, rig, AppLocale.ja, 'l_yokohama_line');
    final state = container.read(recordSessionProvider);
    // 한자 이름이고 읽기가 있는 역
    final row = state.visible.firstWhere((row) {
      final reading = state.readings[row.node];
      return row.selectable && reading != null && reading.length >= 3 && !state.nameOf(row.node).contains(reading);
    });
    final reading = state.readings[row.node]!;
    final name = state.nameOf(row.node);
    final others = state.rows.where((other) => other.seq != row.seq && (state.readings[other.node] ?? '').contains(reading)).isEmpty;
    Finder tiles() => find.byWidgetPredicate((widget) => widget is SessionLineTile && widget.line is StopLine);
    bool shown() => tester.widgetList<SessionLineTile>(tiles()).any((tile) => (tile.line as StopLine).row.seq == row.seq);

    await tester.tap(find.byTooltip(t.findStop));
    await _frames(tester, 5);
    await tester.enterText(find.byType(TextField), reading);
    await _frames(tester, 5);
    expect(shown(), isTrue, reason: '$name을 읽기 $reading(으)로 찾지 못했다');
    if (others) expect(tiles(), findsOneWidget);

    final katakana = String.fromCharCodes([for (final unit in reading.runes) unit >= 0x3041 && unit <= 0x3096 ? unit + 0x60 : unit]);
    await tester.enterText(find.byType(TextField), katakana);
    await _frames(tester, 5);
    expect(shown(), isTrue, reason: '$name을 가타카나 $katakana(으)로 찾지 못했다');

    await tester.enterText(find.byType(TextField), 'ん$reading');
    await _frames(tester, 5);
    expect(shown(), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('찾아서 고른 역이 없으면 닫아도 목록은 그 자리다', skip: _skip != null, (tester) async {
    final t = AppLocale.ko.buildSync().session;
    final container = await _screen(tester, rig, AppLocale.ko, 'l_tokaido_main_line');
    final list = find.byType(ListView);
    await tester.drag(list, const Offset(0, -900));
    await _frames(tester, 10);
    final before = tester.state<ScrollableState>(find.descendant(of: list, matching: find.byType(Scrollable)).first).position.pixels;
    expect(before, greaterThan(0));
    await tester.tap(find.byTooltip(t.findStop));
    await _frames(tester, 5);
    await tester.tap(find.byIcon(Icons.close));
    await _frames(tester, 20);
    final after = tester.state<ScrollableState>(find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first).position.pixels;
    expect(after, before);
    expect(container.read(recordSessionProvider).from, isNull);
  });

  group('읽는 글', () {
    for (final locale in AppLocale.values) {
      final code = locale.languageCode;

      testWidgets('역 줄은 갈아타는 노선 이름까지 읽는다 ($code)', skip: _skip != null, (tester) async {
        final handle = tester.ensureSemantics();
        final t = locale.buildSync().session;
        final container = await _screen(tester, rig, locale, 'l_yamanote_line', dateUnknown: false);
        final state = container.read(recordSessionProvider);
        final book = rig.world.books[locale]!;
        // 화면 위쪽의 환승역
        final line = state.lines.whereType<StopLine>().firstWhere((l) => l.row.selectable && l.transfers.isNotEmpty);
        final name = state.nameOf(line.row.node);
        final node = find.semantics.byLabel(RegExp('^${RegExp.escape(name)},')).first;
        final label = node.evaluate().first.getSemanticsData().label;
        final count = line.transfers.fold(0, (sum, group) => sum + group.items.length);
        expect(label, contains(t.spokenTransfer(n: count)));
        final others = {
          for (final group in line.transfers)
            for (final item in group.items) book.lines[item.link.otherLineId],
        }.whereType<String>().toList();
        expect(others, isNotEmpty);
        // 같은 회사 노선은 앞머리를 떼고 묶어 적는다. 적어도 첫 노선 이름은 그대로 들어 있다
        expect(label, contains(others.first), reason: '어느 노선으로 갈아타는지 읽어야 한다: $label');
        expect(node.evaluate().first.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
        expect(tester.takeException(), isNull);
        handle.dispose();
      });

      testWidgets('표시 설정은 글과 체크 칸이 한 항목이다 ($code)', skip: _skip != null, (tester) async {
        final handle = tester.ensureSemantics();
        final t = locale.buildSync().session;
        final container = await _screen(tester, rig, locale, 'l_yamanote_line', dateUnknown: false);
        SemanticsData check(String label) => tester.getSemantics(find.bySemanticsLabel(label)).getSemanticsData();
        final closed = check(t.showClosed);
        expect(closed.flagsCollection.isChecked, isNot(CheckedState.none), reason: '체크 상태를 함께 읽는다');
        expect(closed.hasAction(SemanticsAction.tap), isTrue);
        final before = container.read(displayOptionsProvider).showClosed;
        expect(closed.flagsCollection.isChecked, before ? CheckedState.isTrue : CheckedState.isFalse);
        tester.semantics.tap(find.semantics.byLabel(t.showClosed));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await _frames(tester, 10);
        expect(container.read(displayOptionsProvider).showClosed, !before);
        expect(check(t.showClosed).flagsCollection.isChecked, before ? CheckedState.isFalse : CheckedState.isTrue);
        handle.dispose();
      });

      testWidgets('분기 줄은 끝난 해까지 읽는다 ($code)', skip: _skip != null, (tester) async {
        final handle = tester.ensureSemantics();
        final t = locale.buildSync().session;
        // 날짜 모름의 소야 본선: 폐지된 지선(天北線 등)이 끝난 해와 함께 나온다
        final container = await _screen(tester, rig, locale, 'l_soya_main_line');
        final state = container.read(recordSessionProvider);
        final book = rig.world.books[locale]!;
        final gone = state.lines.whereType<BranchLine>().where((l) => l.item.gone && l.archive == null && l.item.before.isEmpty).toList();
        expect(gone, isNotEmpty);
        // 처음 나오는 끝난 분기 줄까지 내린다
        final branch = gone.firstWhere((l) => book.lines[l.item.link.otherLineId] != null);
        final tile = find.byWidgetPredicate((widget) => widget is SessionLineTile && identical(widget.line, branch));
        await tester.dragUntilVisible(tile, find.byType(ListView), const Offset(0, -300), maxIteration: 80);
        await _frames(tester, 5);
        final name = book.lines[branch.item.link.otherLineId]!;
        final label = tester.getSemantics(find.descendant(of: tile, matching: find.bySemanticsLabel(RegExp('^${RegExp.escape(name)}'))).first).getSemanticsData().label;
        expect(label, matches(RegExp(r'\d{4}|\?')), reason: '끝난 해가 빠졌다: $label');
        expect(label.length, greaterThan(t.spokenBranch(line: name, next: '').length));
        expect(tester.takeException(), isNull);
        handle.dispose();
      });

      testWidgets('운행 계통의 역 줄: 이름·거리(단위)·영업 여부를 읽고 고른 역은 선택됨이다 ($code)', skip: _skip != null, (tester) async {
        final handle = tester.ensureSemantics();
        final t = locale.buildSync().session;
        // 오늘 운행하는 계통
        final network = rig.world.network;
        final today = DateSpan.parse('2026-11-11');
        final service = network.data.services.firstWhere((s) => ServiceSplitter(network).edition(s, today) != null);
        final container = await _screen(tester, rig, locale, '', service: service.id);
        final state = container.read(serviceSessionProvider);
        expect(state.stops, isNotEmpty);
        final stop = state.stops.first;
        final label = [
          state.nameOf(stop.node),
          t.spokenKm(km: (stop.meters / 1000).toStringAsFixed(1)),
          state.open.contains(stop.node) ? t.spokenOpen : t.whyClosed,
        ].join(', ');
        final node = find.semantics.byLabel(RegExp('^${RegExp.escape(label)}'));
        expect(node, findsOneWidget, reason: label);
        expect(node.evaluate().first.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
        tester.semantics.tap(node);
        await _frames(tester, 5);
        expect(container.read(serviceSessionProvider).from?.node, stop.node);
        final picked = find.semantics.byLabel(RegExp('^${RegExp.escape(label)}.*${RegExp.escape(t.spokenFrom)}'));
        expect(picked, findsOneWidget);
        expect(picked.evaluate().first.getSemanticsData().flagsCollection.isSelected.toBoolOrNull(), isTrue);
        expect(tester.takeException(), isNull);
        handle.dispose();
      });
    }
  });
}
