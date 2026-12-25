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
import 'package:noriori/features/record/controller/record_session_controller.dart';
import 'package:noriori/features/record/ui/fold_view.dart';
import 'package:noriori/features/record/ui/record_session_screen.dart';
import 'package:noriori/features/record/ui/session_lines.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

// 분기·끝 이어짐·이관 안내로 다른 노선에 넘어가면 그 노선의 갈림 역으로 목록을 옮긴다 (13회차).
// 옮기라는 요청이 새 줄의 그리기보다 먼저 와 앞 노선의 목록에서 줄을 찾던 것, 다른 이름 역(otherNode)을 보지 않던 것,
// 그 역이 서지 않는 계통으로 넘어가던 것을 함께 본다. 판이 있어야 도는 시험은 실제 판으로 돈다.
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

  Network get network => world.network;

  List<Override> get overrides => [
        sessionProvider.overrideWithValue(session),
        networkProvider.overrideWithValue(world.network),
        nameBookProvider.overrideWithValue(world.books[AppLocale.ko]!),
        packReaderProvider.overrideWithValue(PackReader(session.db, languages: nameLanguages(AppLocale.ko))),
        editionProvider.overrideWithValue(session.pack.edition),
        todayProvider.overrideWithValue('2026-11-11'),
      ];

  List<String> get lineIds => {for (final route in world.network.routes.values) route.lineId}.toList()..sort();

  String lineNamed(String name) => lineIds.firstWhere((id) => (world.books[AppLocale.ja]!.lines[id] ?? '') == name);

  /// 이유 글에 적는 역. 노드 ID다
  String jaName(String node) => node;

  /// 날짜 모름 화면의 줄 (기록 화면과 같은 짓기)
  Future<SessionScreen> screen(String lineId, {String? routeId}) => SessionScreenBuilder(
        network,
        PackReader(session.db, languages: nameLanguages(AppLocale.ko)),
        DisplayRules(network, today: '2026-11-11'),
      ).build(lineId, routeId: routeId, options: const DisplayOptions());

  /// [node](같은 역 묶음 포함)가 그 화면에서 몇째 줄인가. 접힌 줄 안이면 그 접힌 줄의 자리다
  int rowIndex(List<SelectorLine> lines, String node) {
    final group = network.data.nodeGroups[node];
    bool same(String other) => other == node || (group != null && network.data.nodeGroups[other] == group);
    for (final (i, l) in lines.indexed) {
      if (l is StopLine && same(l.row.node)) return i;
    }
    for (final (i, l) in lines.indexed) {
      if (l is FoldLine && l.lines.any((x) => x is StopLine && same(x.row.node))) return i;
    }
    return -1;
  }
}

Future<_Rig> _open() async {
  final dir = Directory.systemTemp.createTempSync('jump');
  PackWorld? world;
  final outcome = await ColdStart(
    paths: StorePaths(dir),
    assets: _FileAssets(),
    appBuild: 15,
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
  for (var i = 0; i < 80 && !done(); i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await _frames(tester, 3);
  }
  await _frames(tester, 30);
  expect(done(), isTrue);
}

/// 처음 화면 위에 기록 화면을 띄우고 [lineId]를 날짜 모름으로 연다
Future<ProviderContainer> _session(WidgetTester tester, _Rig rig, String lineId, {List<Override> extra = const []}) async {
  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  LocaleSettings.setLocaleSync(AppLocale.ko);
  final container = ProviderContainer(overrides: [...rig.overrides, ...extra]);
  addTearDown(container.dispose);
  await tester.runAsync(() => container.read(recordSessionProvider.notifier).open(lineId: lineId, dateUnknown: true));
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (context, state) => const Scaffold(body: Text('처음'))),
      GoRoute(path: '/record/session', builder: (context, state) => const RecordSessionScreen()),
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
  unawaited(router.push<void>('/record/session'));
  await _settle(tester, () => container.read(recordSessionProvider).lines.isNotEmpty);
  return container;
}

Finder _tile(String type, bool Function(Object? line) test) =>
    find.byWidgetPredicate((w) => w.runtimeType.toString() == type && test((w as dynamic).line as Object?));

/// 세션 목록(세로로 가장 긴 스크롤)
ScrollPosition _list(WidgetTester tester) {
  final states = tester.stateList<ScrollableState>(find.byType(Scrollable)).where((s) => s.position.axis == Axis.vertical).toList()
    ..sort((a, b) => b.position.maxScrollExtent.compareTo(a.position.maxScrollExtent));
  return states.first.position;
}

/// 목록을 내려 [target]이 화면 안에 오게 한다
Future<void> _bring(WidgetTester tester, Finder target) async {
  final list = _list(tester);
  list.jumpTo(0);
  await tester.pump();
  for (var i = 0; i < 600 && target.hitTestable().evaluate().isEmpty; i++) {
    list.jumpTo(math.min(list.pixels + 150, list.maxScrollExtent));
    await tester.pump();
  }
  await tester.ensureVisible(target.first);
  await tester.pump();
  expect(target.hitTestable(), findsWidgets);
}

/// 지금 노선이 [lineId]가 되고 [node](같은 역 묶음 포함) 역 줄이 화면 안에 보인다. 목록 뒤쪽 줄이면 목록이 그만큼 내려왔다
void _expectShown(WidgetTester tester, ProviderContainer container, _Rig rig, String lineId, String node, String why) {
  final state = container.read(recordSessionProvider);
  expect(state.lineId, lineId, reason: why);
  final group = rig.network.data.nodeGroups[node];
  bool same(Object? l) => l is StopLine && (l.row.node == node || (group != null && rig.network.data.nodeGroups[l.row.node] == group));
  expect(_tile('_StopTile', same).hitTestable(), findsWidgets, reason: '$why: 갈림 역 줄이 화면 안이다');
  final at = rig.rowIndex(state.lines, node);
  if (at > 25) expect(_list(tester).pixels, greaterThan(300), reason: '$why: 목록 뒤쪽($at번째 줄)까지 내려왔다');
}

/// 따로 지은 화면의 줄과 기록 화면의 줄이 같은 줄인가 (객체는 다르다)
bool _same(Object? a, SelectorLine b) => switch ((a, b)) {
      (final BranchLine x, final BranchLine y) => x.at.seq == y.at.seq && x.up == y.up && x.item.link.otherLineId == y.item.link.otherLineId && x.item.link.otherNode == y.item.link.otherNode && x.item.link.midway == y.item.link.midway,
      (final EndLine x, final EndLine y) => x.at.seq == y.at.seq && x.up == y.up && x.items.first.link.otherLineId == y.items.first.link.otherLineId,
      (final NoticeLine x, final NoticeLine y) => x.kind == y.kind && x.lineId == y.lineId && x.top.seq == y.top.seq && x.top.archive == y.top.archive,
      _ => false,
    };

typedef _Hop = ({String from, SelectorLine line, SelectorLink link, SelectorRow at, String node, int index});

void main() {
  group('실제 판', skip: _skip != null, () {
    late _Rig rig;

    setUpAll(() async {
      if (_skip == null) rig = await _open();
    });

    testWidgets('폐지 구간을 숨겨 다른 계통이 본선이 되면 그 계통의 탄 칸을 칠한다', (tester) async {
      const running = 'r_chikuhi_line_meinohama_karatsu';
      final ridden = {for (final hop in rig.network.hops(running)) rig.network.edges[hop.edge]!.n};
      final container = await _session(tester, rig, 'l_chikuhi_line', extra: [
        riddenEdgesProvider.overrideWith((ref) => Stream.value(ridden)),
      ]);
      await tester.runAsync(() async {
        await container.read(recordSessionProvider.notifier).setDate('2026-11-11');
        await container.read(displayOptionsProvider.notifier).update(showClosed: false);
      });
      await _settle(tester, () => container.read(recordSessionProvider).mainRoute == running);
      final tile = tester.widgetList<SessionLineTile>(find.byType(SessionLineTile)).first;
      final rows = container.read(recordSessionProvider).visible.length;
      expect(rows, greaterThan(10));
      expect(tile.trunk.ridden.take(rows - 1), everyElement(isTrue));
    });

    /// [sources] 노선들의 [pick] 줄 가운데 넘어간 노선에서 갈림 역이 가장 뒤에 있는 것
    Future<_Hop> farthest(WidgetTester tester, Iterable<String> sources, Iterable<_Hop> Function(String from, SessionScreen screen) pick) async {
      _Hop? best;
      await tester.runAsync(() async {
        final cache = <(String, String?), SessionScreen>{};
        for (final from in sources) {
          for (final hop in pick(from, await rig.screen(from))) {
            final other = hop.link.otherLineId!;
            final there = cache[(other, hop.link.otherRouteId)] ??= await rig.screen(other, routeId: hop.link.otherRouteId);
            final index = rig.rowIndex(there.lines, hop.node);
            if (best == null || index > best!.index) best = (from: hop.from, line: hop.line, link: hop.link, at: hop.at, node: hop.node, index: index);
          }
        }
      });
      expect(best, isNotNull);
      return best!;
    }

    bool opens(String? lineId, String from) => lineId != null && lineId != from && rig.network.routesOfLine(lineId).isNotEmpty;

    Iterable<_Hop> branches(String from, SessionScreen screen) => [
          for (final l in screen.lines)
            if (l is BranchLine && l.archive == null && opens(l.item.link.otherLineId, from))
              (from: from, line: l, link: l.item.link, at: l.at, node: l.item.link.otherNode ?? l.at.node, index: -1),
        ];

    Iterable<_Hop> ends(String from, SessionScreen screen) => [
          for (final l in screen.lines)
            if (l is EndLine && opens(l.items.first.link.otherLineId, from))
              (from: from, line: l, link: l.items.first.link, at: l.at, node: l.items.first.link.otherNode ?? l.at.node, index: -1),
        ];

    /// 줄을 화면에 두고 눌러 넘어간 뒤 갈림 역이 보이는지 본다
    Future<ProviderContainer> hop(WidgetTester tester, _Hop hop, String type) async {
      final container = await _session(tester, rig, hop.from);
      final tile = _tile(type, (l) => _same(l, hop.line));
      await _bring(tester, tile);
      await tester.tap(tile.hitTestable().first);
      final other = hop.link.otherLineId!;
      await _settle(tester, () {
        final now = container.read(recordSessionProvider);
        return now.lineId == other && now.lines.isNotEmpty && !container.read(recordSessionProvider.notifier).busy;
      });
      _expectShown(tester, container, rig, other, hop.node, '${hop.from} → $other ${rig.jaName(hop.node)} (${hop.index}번째 줄)');
      return container;
    }

    final hubs = ['東海道本線', '東北本線', '山陽本線', '鹿児島本線', '函館本線', '中央本線', '信越本線', '奥羽本線'];

    testWidgets('분기 줄로 넘어가면 넘어간 노선의 갈림 역까지 내려간다', (tester) async {
      final target = await farthest(tester, [for (final name in hubs) rig.lineNamed(name)], branches);
      expect(target.index, greaterThan(25), reason: '목록을 내려야 보이는 갈림 역');
      await hop(tester, target, '_BranchTile');
    });

    testWidgets('끝 이어짐 줄로 넘어가면 넘어간 노선의 갈림 역까지 내려간다', (tester) async {
      final target = await farthest(tester, [for (final name in hubs) rig.lineNamed(name)], ends);
      expect(target.index, greaterThan(25));
      await hop(tester, target, '_EndTile');
    });

    testWidgets('긴 노선의 먼 끝: 北陸本線 米原에서 東海道本線으로 넘어가면 東海道本線의 米原까지 내려간다', (tester) async {
      final tokaido = rig.lineNamed('東海道本線');
      final target = await farthest(tester, [rig.lineNamed('北陸本線')], (from, screen) => [
            for (final h in [...branches(from, screen), ...ends(from, screen)])
              if (h.link.otherLineId == tokaido && h.at.node == 'n_maibara') h,
          ]);
      expect(target.index, greaterThan(100), reason: '東海道本線의 米原은 목록 한참 뒤다');
      await hop(tester, target, target.line is EndLine ? '_EndTile' : '_BranchTile');
    });

    testWidgets('다른 이름 역으로 이어지는 분기·끝 이어짐은 넘어간 노선의 그 역(otherNode)으로 간다', (tester) async {
      // 넘어간 노선에 이 노선 쪽 역(at)이 없는 것만 고른다. 예전에는 at 역을 찾다 못 찾아 맨 위에 머물렀다
      final candidates = <_Hop>[];
      await tester.runAsync(() async {
        for (final from in rig.lineIds) {
          final screen = await rig.screen(from);
          for (final h in [...branches(from, screen), ...ends(from, screen)]) {
            final other = h.link.otherNode;
            if (other == null || other == h.at.node) continue;
            final group = rig.network.data.nodeGroups[h.at.node];
            if (group != null && group == rig.network.data.nodeGroups[other]) continue;
            candidates.add(h);
          }
          if (candidates.length > 40) break;
        }
      });
      expect(candidates, isNotEmpty);
      final target = await farthest(tester, {for (final c in candidates) c.from}, (from, screen) => [
            for (final h in [...branches(from, screen), ...ends(from, screen)])
              if (candidates.any((c) => c.from == from && c.link.otherNode == h.link.otherNode && h.link.otherNode != null && h.at.node == c.at.node)) h,
          ]);
      expect(target.node, isNot(target.at.node));
      await hop(tester, target, target.line is EndLine ? '_EndTile' : '_BranchTile');
    });

    testWidgets('이관 안내의 「노선 보기」로 넘어가면 이어받은 노선의 그 역까지 내려간다', (tester) async {
      _Hop? best;
      NoticeLine? notice;
      await tester.runAsync(() async {
        final cache = <String, SessionScreen>{};
        for (final from in rig.lineIds) {
          final screen = await rig.screen(from);
          for (final l in screen.lines) {
            if (l is! NoticeLine || l.kind != NoticeKind.hand || l.at == null || !opens(l.lineId, from)) continue;
            final there = cache[l.lineId!] ??= await rig.screen(l.lineId!);
            final index = rig.rowIndex(there.lines, l.at!.node);
            if (best == null || index > best!.index) {
              best = (from: from, line: l, link: SelectorLink(seq: 0, kind: 'hand', otherLineId: l.lineId, otherRouteId: null, validFromLo: null, validToHi: null), at: l.at!, node: l.at!.node, index: index);
              notice = l;
            }
          }
          if ((best?.index ?? 0) > 40) break;
        }
      });
      expect(notice, isNotNull);
      expect(best!.index, greaterThan(25));
      await hop(tester, best!, '_NoticeTile');
    });

    testWidgets('접힌 줄 안의 역으로 넘어가면 그 줄을 펴고 그 역까지 내려간다', (tester) async {
      String? lineId;
      String? node;
      var far = -1;
      await tester.runAsync(() async {
        for (final name in [...hubs, '室蘭本線', '根室本線', '常磐線', '北陸本線', '山陰本線']) {
          final id = rig.lineNamed(name);
          final screen = await rig.screen(id);
          final shown = {for (final row in screen.visible) row.node};
          for (final (i, l) in screen.lines.indexed) {
            if (l is! FoldLine || l.fold.single || i <= far) continue;
            final inner = l.lines.whereType<StopLine>().where((s) => !shown.contains(s.row.node)).firstOrNull;
            if (inner == null) continue;
            (lineId, node, far) = (id, inner.row.node, i);
          }
        }
      });
      expect(far, greaterThan(25), reason: '목록 뒤쪽의 접힌 줄');
      final container = await _session(tester, rig, rig.lineNamed('函館本線'));
      final session = container.read(recordSessionProvider.notifier);
      unawaited(session.jumpToLine(lineId!, node!));
      await _settle(tester, () => container.read(recordSessionProvider).lineId == lineId && !session.busy);
      final state = container.read(recordSessionProvider);
      expect(state.routeId, state.mainRoute, reason: '접힌 선형 계통이 아니라 본선 줄 화면이다');
      expect(find.byType(FoldHeadTile), findsWidgets);
      _expectShown(tester, container, rig, lineId!, node!, '${rig.jaName(node!)} (접힌 줄 안)');
    });

    testWidgets('본선에 없는 갈래 계통의 역으로 넘어가면 그 계통 화면에서 그 역까지 내려간다', (tester) async {
      String? lineId, routeId, node;
      var far = -1;
      await tester.runAsync(() async {
        for (final name in [...hubs, '山陰本線', '常磐線', '総武本線', '紀勢本線']) {
          final id = rig.lineNamed(name);
          final main = await rig.screen(id);
          final onMain = {for (final row in main.rows) row.node};
          for (final chip in main.chips) {
            final screen = await rig.screen(id, routeId: chip);
            for (final (i, l) in screen.lines.indexed) {
              if (l is StopLine && !onMain.contains(l.row.node) && i > far) (lineId, routeId, node, far) = (id, chip, l.row.node, i);
            }
          }
        }
      });
      expect(routeId, isNotNull);
      final container = await _session(tester, rig, rig.lineNamed('函館本線'));
      final session = container.read(recordSessionProvider.notifier);
      unawaited(session.jumpToLine(lineId!, node!));
      await _settle(tester, () => container.read(recordSessionProvider).lineId == lineId && !session.busy);
      expect(container.read(recordSessionProvider).routeId, routeId, reason: '그 역이 서는 갈래 계통');
      _expectShown(tester, container, rig, lineId!, node!, '${rig.jaName(node!)} ($routeId)');
    });

    testWidgets('넘어가서 갈림 역까지 내려간 뒤 뒤로 오면 넘어가기 전 자리와 편 접힌 줄이 그대로다', (tester) async {
      final from = rig.lineNamed('東北本線');
      final target = await farthest(tester, [from], branches);
      final container = await _session(tester, rig, from);
      final session = container.read(recordSessionProvider.notifier);
      // 접힌 줄 하나를 펴 둔다
      final head = find.byType(FoldHeadTile);
      await _bring(tester, head);
      final fold = tester.widget<FoldHeadTile>(head.hitTestable().first).line;
      await tester.tap(head.hitTestable().first);
      await _frames(tester, 5);
      // 다시 지은 줄은 객체가 다르므로 접힌 선형 안 역(본선 줄에 없는 노드)으로 가린다
      final main = {for (final row in container.read(recordSessionProvider).visible) row.node};
      final nodes = {for (final l in fold.lines) if (l is StopLine && !main.contains(l.row.node)) l.row.node};
      expect(nodes, isNotEmpty);
      bool inner(Object? l) => l is StopLine && nodes.contains(l.row.node);
      expect(_tile('_StopTile', inner), findsWidgets, reason: '편 접힌 줄');
      final tile = _tile('_BranchTile', (l) => _same(l, target.line));
      await _bring(tester, tile);
      final offset = _list(tester).pixels;
      await tester.tap(tile.hitTestable().first);
      final other = target.link.otherLineId!;
      await _settle(tester, () => container.read(recordSessionProvider).lineId == other && !session.busy);
      _expectShown(tester, container, rig, other, target.node, '앞으로');
      await tester.tap(find.byType(BackButton));
      await _settle(tester, () => container.read(recordSessionProvider).lineId == from && !session.busy);
      await _frames(tester, 30);
      expect(container.read(recordSessionProvider).depth, 0);
      expect(_list(tester).pixels, closeTo(offset, 1.0), reason: '넘어가기 직전 자리');
      // 편 접힌 줄도 그대로다(목록을 그 자리로 옮겨 본다)
      await _bring(tester, _tile('_StopTile', inner));
    });
  });
}
