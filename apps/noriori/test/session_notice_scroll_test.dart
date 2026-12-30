import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori/app/bootstrap.dart' show PackWorld;
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/widgets/notice_snack.dart';
import 'package:noriori/app/widgets/text_rules.dart';
import 'package:noriori/features/record/controller/record_session_controller.dart';
import 'package:noriori/features/record/controller/service_session_controller.dart';
import 'package:noriori/features/record/ui/record_session_screen.dart';
import 'package:noriori/features/record/ui/service_session_screen.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

// 13회차 실기기 추가 보고: 알림은 줄 서지 않고 바로 바뀐다 · 세션 화면 알림은 화면을 닫으면 함께 사라진다 ·
// 분기로 넘어갔다 뒤로 오면 넘어가기 전 목록 자리 그대로다. 판이 있어야 도는 시험은 실제 판으로 돈다.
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

  List<Override> get overrides => [
        sessionProvider.overrideWithValue(session),
        networkProvider.overrideWithValue(world.network),
        nameBookProvider.overrideWithValue(world.books[AppLocale.ko]!),
        packReaderProvider.overrideWithValue(PackReader(session.db, languages: nameLanguages(AppLocale.ko))),
        editionProvider.overrideWithValue(session.pack.edition),
        todayProvider.overrideWithValue('2026-11-11'),
      ];

  String lineNamed(String name) => ({for (final route in world.network.routes.values) route.lineId}.toList()..sort())
      .firstWhere((id) => (world.books[AppLocale.ja]!.lines[id] ?? '') == name);
}

Future<_Rig> _open() async {
  final dir = Directory.systemTemp.createTempSync('notice');
  PackWorld? world;
  final outcome = await ColdStart(
    paths: StorePaths(dir),
    assets: _FileAssets(),
    appBuild: 16,
    connect: openDirect,
    interpreter: (db) async {
      final network = Network(await NetworkReader(db).read());
      world = PackWorld(network: network, books: {
        for (final locale in [AppLocale.ko, AppLocale.ja]) locale: await PackReader(db, languages: nameLanguages(locale)).nameBook(),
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

/// 판 읽기(진짜 비동기)가 끝나 [done]이 될 때까지 기다린다
Future<void> _settle(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 60 && !done(); i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await _frames(tester, 3);
  }
  await _frames(tester, 20);
  expect(done(), isTrue);
}

/// 처음 화면 위에 [page]를 띄운다
Future<(ProviderContainer, GoRouter)> _screen(WidgetTester tester, _Rig rig, String path, Widget page, {Future<void> Function(ProviderContainer)? before}) async {
  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  LocaleSettings.setLocaleSync(AppLocale.ko);
  final container = ProviderContainer(overrides: rig.overrides);
  addTearDown(container.dispose);
  if (before != null) await tester.runAsync(() => before(container));
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (context, state) => const Scaffold(body: Text('처음'))),
      GoRoute(path: path, builder: (context, state) => page),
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
  unawaited(router.push<void>(path));
  await _frames(tester, 40);
  return (container, router);
}

/// 줄 그림 위젯(이름이 [type]인 비공개 타일)의 필드
Object? _field(Widget widget, String name) {
  final value = widget as dynamic;
  // ignore: avoid_dynamic_calls
  return name == 'meters' ? value.meters : value.line;
}

Finder _tile(String type, bool Function(Object? value) test, {String field = 'line'}) =>
    find.byWidgetPredicate((w) => w.runtimeType.toString() == type && test(_field(w, field)));

/// 세션 목록(세로로 가장 긴 스크롤)
ScrollableState _scrollable(WidgetTester tester) {
  final states = tester.stateList<ScrollableState>(find.byType(Scrollable)).where((s) => s.position.axis == Axis.vertical).toList()
    ..sort((a, b) => b.position.maxScrollExtent.compareTo(a.position.maxScrollExtent));
  return states.first;
}

ScrollPosition _list(WidgetTester tester) => _scrollable(tester).position;

/// 목록을 내려 [target]의 위 끝을 화면 [alignment] 자리에 둔다(목록 끝을 넘지 않는다)
Future<void> _bring(WidgetTester tester, Finder target, {double alignment = 0.5}) async {
  final list = _list(tester);
  list.jumpTo(0);
  await tester.pump();
  for (var i = 0; i < 400 && target.evaluate().isEmpty; i++) {
    list.jumpTo(math.min(list.pixels + 150, list.maxScrollExtent));
    await tester.pump();
  }
  expect(target, findsWidgets);
  await tester.ensureVisible(target.first);
  await tester.pump();
  final box = _scrollable(tester).context.findRenderObject()! as RenderBox;
  final top = box.localToGlobal(Offset.zero).dy;
  final want = top + list.viewportDimension * alignment;
  final delta = tester.getRect(target.first).top - want;
  list.jumpTo((list.pixels + delta).clamp(0.0, list.maxScrollExtent));
  await tester.pump();
  expect(target.hitTestable(), findsWidgets, reason: '옮긴 뒤에도 화면 안이다');
}

/// 지금 떠 있는 알림. 둘 이상이면 실패다
SnackBar? _snack(WidgetTester tester) {
  final bars = tester.widgetList<SnackBar>(find.byType(SnackBar)).toList();
  expect(bars.length, lessThanOrEqualTo(1), reason: '알림은 한 번에 하나다');
  return bars.isEmpty ? null : bars.single;
}

String? _text(SnackBar? bar) => switch (bar?.content) {
      NoticeBox(child: NoWidowText(:final text)) => text,
      NoticeBox(child: NoticeText(:final text)) => text,
      NoticeBox(child: Text(:final data)) => data,
      _ => null,
    };

/// A를 누르고 다 뜬 뒤 B를 누른다. 한 프레임 뒤 B만 들어오고(앞 알림이 물러나며 줄 서지 않는다), B가 사라질 때까지 A가 다시 뜨지 않는다
Future<void> _replaces(WidgetTester tester, Finder a, Finder b) async {
  await _bring(tester, a, alignment: 0.3);
  await tester.tap(a.first);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
  final first = _snack(tester);
  expect(first, isNotNull, reason: 'A를 누르면 알림이 뜬다');
  final aText = _text(first);
  // 목록만 옮긴다(시간은 흐르지 않는다)
  if (b.hitTestable().evaluate().isEmpty) await _bring(tester, b, alignment: 0.3);
  await tester.tap(b.first);
  await tester.pump();
  final second = _snack(tester);
  expect(second, isNotNull);
  // 앞 알림은 물러나는 애니메이션 없이 바로 걷히고, 지금 그리는 것은 들어오는 B다
  expect(second!.animation?.status, AnimationStatus.forward, reason: '한 프레임 뒤 들어오는 B만 있다');
  final bText = _text(second);
  // B가 끝날 때까지 A(다른 글이면)는 다시 뜨지 않고, 끝나면 남는 알림이 없다
  final until = noticeDuration(bText!) + const Duration(seconds: 2);
  for (var waited = Duration.zero; waited < until; waited += const Duration(milliseconds: 250)) {
    await tester.pump(const Duration(milliseconds: 250));
    final now = _text(_snack(tester));
    if (aText != bText) expect(now, isNot(aText), reason: 'A가 줄 서 있다 다시 뜨지 않는다');
  }
  expect(_snack(tester), isNull, reason: 'B가 끝나면 줄 선 알림이 없다');
}

void main() {
  group('showNotice', () {
    testWidgets('앞 알림을 기다리지 않고 바로 바꾼다', (tester) async {
      late ScaffoldMessengerState messenger;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: Builder(builder: (context) {
          messenger = ScaffoldMessenger.of(context);
          return const SizedBox();
        })),
      ));
      showNotice(messenger, 'A');
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('A'), findsOneWidget);
      showNotice(messenger, 'B');
      await tester.pump();
      expect(find.text('A'), findsNothing);
      expect(find.text('B'), findsOneWidget);
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.text('A'), findsNothing);
      }
      expect(find.byType(SnackBar), findsNothing);
    });

    test('표시 시간: 글 길이에 맞춰 4~8초, 되돌리기는 5초', () {
      expect(noticeDuration('짧다'), const Duration(seconds: 4));
      expect(noticeDuration('가' * 40), const Duration(milliseconds: 4900));
      expect(noticeDuration('가' * 200), const Duration(seconds: 8));
      expect(noticeDuration('가' * 200, action: true), const Duration(seconds: 5));
    });
  });

  group('실제 판', skip: _skip != null, () {
    late _Rig rig;

    setUpAll(() async {
      if (_skip == null) rig = await _open();
    });

    Future<(ProviderContainer, GoRouter)> hakodate(WidgetTester tester) async {
      final lineId = rig.lineNamed('函館本線');
      final opened = await _screen(
        tester,
        rig,
        '/record/session',
        const RecordSessionScreen(),
        before: (c) => c.read(recordSessionProvider.notifier).open(lineId: lineId, dateUnknown: true),
      );
      await _settle(tester, () => opened.$1.read(recordSessionProvider).lines.isNotEmpty);
      return opened;
    }

    testWidgets('열람 전용 역을 잇달아 누르면 뒤 역의 알림만 남는다', (tester) async {
      final (container, _) = await hakodate(tester);
      final stops = container.read(recordSessionProvider).lines.whereType<ArchiveLine>().toList();
      expect(stops.length, greaterThanOrEqualTo(2));
      await _replaces(
        tester,
        _tile('_ArchiveTile', (l) => identical(l, stops[0])),
        _tile('_ArchiveTile', (l) => identical(l, stops[1])),
      );
    });

    testWidgets('고를 수 없는 역(_whyNot)과 열람 전용 분기(_BranchTile)도 바로 바뀐다', (tester) async {
      final (container, _) = await hakodate(tester);
      final lines = container.read(recordSessionProvider).lines;
      final closed = lines.whereType<StopLine>().where((s) => !s.row.selectable).toList();
      expect(closed.length, greaterThanOrEqualTo(2));
      await _replaces(
        tester,
        _tile('_StopTile', (l) => identical(l, closed[0])),
        _tile('_StopTile', (l) => identical(l, closed[1])),
      );
      final branches = lines.whereType<BranchLine>().where((l) => l.archive != null).toList();
      expect(branches.length, greaterThanOrEqualTo(2));
      await _replaces(
        tester,
        _tile('_BranchTile', (l) => identical(l, branches[0])),
        _tile('_BranchTile', (l) => identical(l, branches[1])),
      );
    });

    testWidgets('운행 계통 화면에서 고를 수 없는 역(whyClosed)도 바로 바뀐다', (tester) async {
      // 그날 고를 수 없는 역이 둘 이상인 운행 계통과 날짜를 고른다
      (String, String)? pick;
      await tester.runAsync(() async {
        final probe = ProviderContainer(overrides: rig.overrides);
        try {
          final notifier = probe.read(serviceSessionProvider.notifier);
          for (final service in rig.world.network.data.services.take(80)) {
            if (!await notifier.open(service.id)) continue;
            for (final date in ['1955-06-01', '1965-06-01', '1975-06-01', '1990-06-01', '2005-06-01']) {
              notifier.setDate(date);
              final state = probe.read(serviceSessionProvider);
              if (state.stops.where((s) => !state.open.contains(s.node)).length >= 2) {
                pick = (service.id, date);
                return;
              }
            }
          }
        } finally {
          probe.dispose();
        }
      });
      expect(pick, isNotNull);
      final (serviceId, date) = pick!;
      final (container, _) = await _screen(tester, rig, '/service', ServiceSessionScreen(serviceId: serviceId));
      await _settle(tester, () => container.read(serviceSessionProvider).stops.isNotEmpty);
      container.read(serviceSessionProvider.notifier).setDate(date);
      await _frames(tester, 10);
      final state = container.read(serviceSessionProvider);
      final closed = state.stops.where((s) => !state.open.contains(s.node)).toList();
      expect(closed.length, greaterThanOrEqualTo(2), reason: '$serviceId $date');
      await _replaces(
        tester,
        _tile('PickStopRow', (at) => at == closed[0].meters, field: 'meters'),
        _tile('PickStopRow', (at) => at == closed[1].meters, field: 'meters'),
      );
    });

    testWidgets('세션 화면의 경고 알림은 화면을 닫으면 남지 않는다. 앞 화면에 띄운 알림은 그대로다', (tester) async {
      final (container, router) = await hakodate(tester);
      // 앞 화면(처음)에 띄운 알림: 세션 화면을 닫은 뒤에도 남아야 한다 (저장·삭제 뒤 되돌리기와 같은 자리)
      final root = ScaffoldMessenger.of(tester.element(find.text('처음', skipOffstage: false)));
      final closed = container.read(recordSessionProvider).lines.whereType<StopLine>().firstWhere((s) => !s.row.selectable);
      final tile = _tile('_StopTile', (l) => identical(l, closed));
      await _bring(tester, tile, alignment: 0.3);
      await tester.tap(tile);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(SnackBar), findsOneWidget, reason: '세션 화면에 경고가 뜬다');
      // 줄을 세워 띄운다: 세션 경고가 루트에 있었다면 그것이 먼저 남아 이 알림이 보이지 않는다
      root.showSnackBar(const SnackBar(content: Text('앞 화면 알림'), duration: Duration(seconds: 30)));
      router.pop();
      await _frames(tester, 40);
      expect(find.text('처음'), findsOneWidget);
      expect(find.byType(SnackBar), findsOneWidget, reason: '세션 경고는 사라지고 앞 화면 알림만 남는다');
      expect(find.text('앞 화면 알림'), findsOneWidget);
      root.removeCurrentSnackBar();
      await _frames(tester, 5);
    });

    testWidgets('분기로 넘어갔다 뒤로 오면 넘어가기 전 목록 자리로 돌아온다(두 단계)', (tester) async {
      final (container, _) = await hakodate(tester);
      final session = container.read(recordSessionProvider.notifier);
      final trail = <(String, double)>[];

      /// 지금 노선에서 열 수 있는 분기 중 목록 뒤쪽 것을 화면 아래쪽에 두고 누른다
      Future<void> jump() async {
        final state = container.read(recordSessionProvider);
        final from = state.lineId!;
        // 목록 뒤쪽(줄 15개 뒤)에서 열 수 있는 분기 중 가장 긴 노선으로 가는 것. 그래야 넘어간 노선에서도 한 번 더 넘어갈 곳이 있다
        final network = rig.world.network;
        final today = DateSpan.parse('2026-11-11');
        int size(BranchLine l) => SelectorBuilder(network).build(network.mainRouteOf(l.item.link.otherLineId!), today).length;
        final options = [
          for (final (i, l) in state.lines.indexed)
            if (i > 15 && l is BranchLine && l.archive == null && l.item.link.otherLineId != null && session.canOpen(l.item.link.otherLineId) && l.item.link.otherLineId != from) l,
        ];
        expect(options, isNotEmpty, reason: '$from에서 넘어갈 분기');
        final branch = options.reduce((a, b) => size(b) >= size(a) ? b : a);
        final tile = _tile('_BranchTile', (l) => identical(l, branch));
        await _bring(tester, tile, alignment: 0.75);
        final offset = _list(tester).pixels;
        expect(offset, greaterThan(100), reason: '맨 위가 아닌 자리에서 넘어간다');
        trail.add((from, offset));
        await tester.tap(tile);
        await _settle(tester, () {
          final now = container.read(recordSessionProvider);
          return now.lineId != from && now.lines.isNotEmpty && !session.busy;
        });
      }

      Future<void> back() async {
        final (lineId, offset) = trail.removeLast();
        await tester.tap(find.byType(BackButton));
        await _settle(tester, () {
          final now = container.read(recordSessionProvider);
          return now.lineId == lineId && now.lines.isNotEmpty && !session.busy;
        });
        await _frames(tester, 30);
        expect(_list(tester).pixels, closeTo(offset, 1.0), reason: '$lineId: 넘어가기 직전 자리');
      }

      await jump();
      expect(container.read(recordSessionProvider).depth, 1);
      await jump();
      expect(container.read(recordSessionProvider).depth, 2);
      await back();
      expect(container.read(recordSessionProvider).depth, 1);
      await back();
      expect(container.read(recordSessionProvider).depth, 0);
    });
  });
}
