import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/record_names.dart';
import 'package:noriori/app/router.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/features/record/controller/hub_visit_controller.dart';
import 'package:noriori/features/record/controller/record_list_controller.dart';
import 'package:noriori/features/record/controller/ride_query_controller.dart' show rideRolesAtStationProvider;
import 'package:noriori/features/record/ui/map_sheets.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import 'shown_text.dart';

// 지도에서 끈 방문의 되돌리기 (DESIGN §8.2). 실제 셸(아래 탭) 안에서 시트·카드를 띄워 알림이 보이고 눌리는지까지 본다.

const _today = '2026-12-19';
const _hub = 'sh_x1';

NetAttr _attr(String edge, String line) => NetAttr(
      edgeId: edge,
      lineId: line,
      operatorId: 'o',
      lineageId: 'lg-$line',
      carryoverGroup: 'c-$line',
      period: const NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate),
    );

final _network = Network(
  NetworkData(
    routes: const [],
    edges: const [NetEdge(id: 'e1', n: 1, from: 'x1', to: 'y', meters: 100)],
    routeEdges: const [],
    stops: const [],
    attrs: [_attr('e1', 'a'), _attr('e1', 'b')],
    lives: const [],
    units: const [],
    publicNodes: const {},
    nodeGroups: const {},
    lineOrder: const ['a', 'b'],
  ),
);

Visit _visit(String id, String node, {String? date, String? note, RailTone? tone}) => Visit(
      visitId: VisitId(id),
      nodeId: NodeId(node),
      nodeLabel: '역 $node',
      nodeExplicit: true,
      createdAt: 1000,
      updatedAt: 1000,
      deviceId: 'd',
      dateInput: date,
      note: note,
      tone: tone,
    );

/// 지도 자리의 단추들. 라우터가 여는 것과 같은 길로 시트와 카드를 연다.
class _Places extends ConsumerWidget {
  const _Places({required this.at, required this.lines});

  final Offset at;
  final int lines;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void sheet(Widget child) =>
        showModalBottomSheet<void>(context: context, isScrollControlled: true, builder: (context) => child);
    return Scaffold(
      body: SafeArea(
        child: Wrap(
          children: [
            TextButton(onPressed: () => sheet(const StationSheet(node: 'n1', name: '가')), child: const Text('역1')),
            TextButton(onPressed: () => sheet(const StationSheet(node: 'n2', name: '나')), child: const Text('역2')),
            TextButton(
              onPressed: () => sheet(LineSheet(lineIds: [for (var i = 0; i < lines; i++) 'a'], hub: _hub)),
              child: const Text('노선'),
            ),
            TextButton(
              onPressed: () => showLinePicker(
                context,
                ref,
                at: at,
                lines: [for (var i = 0; i < lines; i++) ...tappedLines(_network, const [1], today: _today)],
                title: 'X',
                hub: _hub,
              ),
              child: const Text('카드'),
            ),
          ],
        ),
      ),
    );
  }
}

class _Rig {
  _Rig(this.tester, this.db, this.dir, this.store);

  final WidgetTester tester;
  final UserDb db;
  final Directory dir;
  final RecordStore store;

  /// 저장이 끝나고 화면이 따라올 때까지. 알림의 5초는 지나지 않는다.
  Future<void> settle() async {
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    // 알림이 올라오고 시트가 비켜설 때까지 한 프레임씩
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  Future<void> open(String button) async {
    await tester.tap(find.text(button));
    await settle();
  }

  /// 시트·카드 바깥을 눌러 닫는다.
  Future<void> close() async {
    await tester.tapAt(const Offset(4, 4));
    await settle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.byType(LinePicker), findsNothing);
  }

  Future<void> tap(Finder finder) async {
    await tester.tap(finder);
    await settle();
  }

  Future<List<Visit>> live() async => (await tester.runAsync(() async => [
        for (final v in await RecordQueries(db).watchVisits(today: '2100-01-01').first) (await store.visit(v.visitId))!,
      ]))!
        ..sort((a, b) => a.id.compareTo(b.id));

  Future<List<Object?>> facts() async =>
      [for (final v in await live()) (v.id, v.nodeId.value, v.nodeLabel, v.dateInput, v.note, v.tone, v.createdAt)];

  Future<void> done() async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 7));
    await tester.runAsync(db.close);
    dir.deleteSync(recursive: true);
  }
}

Future<_Rig> _start(
  WidgetTester tester, {
  List<Visit> visits = const [],
  Brightness brightness = Brightness.light,
  AppLocale locale = AppLocale.ko,
  Size size = const Size(390, 760),
  double scale = 1,
  Offset at = const Offset(180, 120),
  int lines = 1,
}) async {
  LocaleSettings.setLocaleSync(locale);
  addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final dir = Directory.systemTemp.createTempSync('visit-undo');
  final db = UserDb(openDirect(File('${dir.path}/user.sqlite')));
  final store = RecordStore(db, interpreter: RideInterpreter(_network), now: () => 5000);
  if (visits.isNotEmpty) await tester.runAsync(() => store.apply(Change(before: const [], after: visits)));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        editionProvider.overrideWithValue(_today),
        todayProvider.overrideWithValue(_today),
        packFactsProvider.overrideWith((ref) async => const PackFacts(stations: 1, lines: 1)),
        networkProvider.overrideWithValue(_network),
        nameBookProvider.overrideWithValue(const NameBook(lines: {'a': 'A', 'b': 'B'}, routes: {}, operators: {})),
        scoreTableProvider(const BasisCurrent()).overrideWithValue(const AsyncValue.loading()),
        heldBadgesProvider.overrideWithValue(const AsyncValue.loading()),
        recordQueriesProvider.overrideWithValue(RecordQueries(db)),
        visitNamesProvider.overrideWithValue((visits) async => [for (final visit in visits) visit.label]),
        recordCommandsProvider.overrideWithValue(RecordCommands(store, () => 6000)),
        deviceIdProvider.overrideWith((ref) async => 'd'),
        stationNameProvider.overrideWithValue((node) async => '역 $node'),
        for (final node in ['n1', 'n2']) rideRolesAtStationProvider(node).overrideWith((ref) => Stream.value(const {})),
        alightedNodesProvider.overrideWith((ref) => Stream.value(const <String>{})),
        hubVisitProvider(_hub).overrideWith((ref) {
          final visits = [
            for (final v in ref.watch(visitsProvider).value ?? const <VisitSummary>[])
              if (v.node.startsWith('x')) v,
          ];
          return HubVisitState(
            hub: _hub,
            nodes: const ['x1', 'x2'],
            tones: const {RailTone.jr, RailTone.other},
            representatives: const {RailTone.jr: 'x1', RailTone.other: 'x2'},
            wholeNode: 'x1',
            visits: [for (final v in visits) (id: v.visitId.value, node: v.node, tone: v.tone)],
            toned: {for (final v in visits) ?v.tone},
            whole: visits.any((v) => v.tone == null),
            locked: const {},
          );
        }),
      ],
      child: TranslationProvider(
        child: MaterialApp.router(
          theme: appTheme(brightness),
          locale: locale.flutterLocale,
          supportedLocales: AppLocaleUtils.supportedLocales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          routerConfig: buildRouter(map: _Places(at: at, lines: lines)),
        ),
      ),
    ),
  );
  final rig = _Rig(tester, db, dir, store);
  await rig.settle();
  return rig;
}

bool _on(WidgetTester tester) => tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value;

/// 알림이 화면 안에 온전히 있고 스위치·토글([control])을 가리지 않는다. 둘 다 실제로 눌리는 자리에 있다.
void _expectClear(WidgetTester tester, Finder control, String undo) {
  final notice = tester.getRect(find.descendant(of: find.byType(SnackBar), matching: find.byType(Material)).first);
  final screen = Offset.zero & tester.view.physicalSize;
  expect(screen.contains(notice.topLeft) && screen.contains(notice.bottomRight - const Offset(1, 1)), isTrue, reason: '$notice');
  expect(tester.getRect(control).bottom, lessThanOrEqualTo(notice.top + 0.5), reason: '알림이 스위치를 가리지 않는다');
  expect(find.text(undo).hitTestable(), findsOneWidget);
  expect(control.hitTestable(), findsOneWidget);
  expect(tester.takeException(), isNull);
}

void main() {
  setUpAll(() async {
    final loader = FontLoader(appFontFamily);
    for (final weight in const ['Regular', 'Medium', 'Bold']) {
      loader.addFont(File('assets/fonts/Pretendard-$weight.otf').readAsBytes().then(ByteData.sublistView));
    }
    await loader.load();
  });

  final t = AppLocale.ko.buildSync().lineDetail;
  final undo = find.text(t.undo);

  for (final brightness in Brightness.values) {
    testWidgets('역 시트 ${brightness.name}: 끄면 되돌리기가 시트 위에 뜨고, 누르면 여러 방문이 그대로 돌아온다', (tester) async {
      final rig = await _start(tester, brightness: brightness, visits: [
        _visit('v1', 'n1', date: '2024-05-01', note: '벚꽃'),
        _visit('v2', 'n1', date: '2025-08'),
        _visit('v3', 'n2', date: '2023'),
      ]);
      final before = await rig.facts();
      await rig.open('역1');
      expect(_on(tester), isTrue);
      await rig.tap(find.byType(Switch));
      expect(find.byType(StationSheet), findsOneWidget, reason: '시트를 닫지 않는다');
      expect(find.byType(AlertDialog), findsNothing);
      expect(_on(tester), isFalse);
      expect([for (final v in await rig.live()) v.id], ['v3']);
      expect(findShown(t.visitRemoved), findsOneWidget);
      _expectClear(tester, find.byType(Switch), t.undo);
      await rig.tap(undo);
      expect(await rig.facts(), before);
      expect(_on(tester), isTrue);
      expect(find.byType(SnackBar), findsNothing);
      await rig.done();
    });
  }

  testWidgets('켤 때는 알림이 없다', (tester) async {
    final rig = await _start(tester);
    await rig.open('역1');
    await rig.tap(find.byType(Switch));
    expect(_on(tester), isTrue);
    expect(find.byType(SnackBar), findsNothing);
    await rig.close();
    await rig.open('카드');
    await rig.tap(find.text('JR'));
    expect(find.byType(SnackBar), findsNothing);
    expect(await rig.live(), hasLength(2));
    await rig.done();
  });

  for (final place in ['노선', '카드']) {
    for (final lines in [1, 12]) {
      testWidgets('환승역 $place, 노선 $lines줄: 한 갈래를 끄고 되돌린다', (tester) async {
        final rig = await _start(tester, lines: lines, at: const Offset(180, 600), visits: [
          _visit('v1', 'x1', date: '2024-05-01', note: '첫 방문', tone: RailTone.jr),
          _visit('v2', 'x2', date: '2024-06-02', tone: RailTone.other),
        ]);
        final before = await rig.facts();
        await rig.open(place);
        await tester.ensureVisible(find.text('JR'));
        await rig.settle();
        await rig.tap(find.text('JR'));
        expect([for (final v in await rig.live()) v.id], ['v2']);
        _expectClear(tester, find.text('JR'), t.undo);
        await rig.tap(undo);
        expect(await rig.facts(), before);
        expect(find.byType(HubVisitPanel), findsOneWidget, reason: '열어 둔 채다');
        await rig.done();
      });
    }
  }

  testWidgets('갈래 없는 방문에서 한 갈래만 껐다가 되돌리면 남긴 방문은 사라지고 옛 방문만 있다', (tester) async {
    final rig = await _start(tester, visits: [_visit('v1', 'x1', date: '2020-01-02', note: '메모')]);
    final before = await rig.facts();
    await rig.open('카드');
    await rig.tap(find.text('JR'));
    expect([for (final v in await rig.live()) v.tone], [RailTone.other]);
    await rig.tap(undo);
    expect(await rig.facts(), before);
    await rig.done();
  });

  testWidgets('시트를 닫거나 다른 역을 연 뒤에도 그 역만 되돌린다', (tester) async {
    final rig = await _start(tester, visits: [_visit('v1', 'n1', date: '2024-05-01'), _visit('v2', 'n2')]);
    final before = await rig.facts();
    await rig.open('역1');
    await rig.tap(find.byType(Switch));
    await rig.close();
    expect(undo.hitTestable(), findsOneWidget);
    await rig.tap(undo);
    expect(await rig.facts(), before);

    await rig.open('역1');
    await rig.tap(find.byType(Switch));
    await rig.close();
    await rig.open('역2');
    _expectClear(tester, find.byType(Switch), t.undo);
    await rig.tap(undo);
    expect(await rig.facts(), before);
    expect(_on(tester), isTrue);
    await rig.done();
  });

  for (final (place, control) in [('역1', find.byType(Switch)), ('카드', find.text('JR'))]) {
    testWidgets('$place: 다시 켠 뒤 되돌려도 방문이 겹치지 않는다', (tester) async {
      final rig = await _start(tester, visits: [
        _visit('v1', 'n1', date: '2024-05-01'),
        _visit('v2', 'x1', date: '2024-05-02', tone: RailTone.jr),
      ]);
      final before = await rig.facts();
      await rig.open(place);
      await rig.tap(control);
      await rig.tap(control);
      expect(await rig.live(), hasLength(2), reason: '새 방문으로 켜졌다');
      expect(await rig.facts(), isNot(before));
      await rig.tap(undo);
      expect(await rig.facts(), before);
      await rig.done();
    });

    testWidgets('$place: 빠르게 두 번 누르면 한 번만 꺼지고 되돌아온다', (tester) async {
      final rig = await _start(tester, visits: [
        _visit('v1', 'n1', date: '2024-05-01'),
        _visit('v2', 'x1', date: '2024-05-02', tone: RailTone.jr),
      ]);
      final before = await rig.facts();
      await rig.open(place);
      await tester.tap(control);
      await tester.tap(control);
      await rig.settle();
      expect(await rig.live(), hasLength(1));
      expect(find.byType(SnackBar), findsOneWidget);
      await rig.tap(undo);
      expect(await rig.facts(), before);
      await rig.done();
    });
  }

  testWidgets('두 역을 잇달아 끄면 알림은 뒤의 역 것이고 그 역만 돌아온다', (tester) async {
    final rig = await _start(tester, visits: [_visit('v1', 'n1', date: '2024-05-01'), _visit('v2', 'n2', date: '2024-05-02')]);
    await rig.open('역1');
    await rig.tap(find.byType(Switch));
    await rig.close();
    await rig.open('역2');
    await rig.tap(find.byType(Switch));
    expect(await rig.live(), isEmpty);
    expect(find.byType(SnackBar), findsOneWidget);
    await rig.tap(undo);
    expect([for (final v in await rig.live()) (v.id, v.dateInput)], [('v2', '2024-05-02')]);
    await rig.done();
  });

  testWidgets('이미 지운 방문을 또 지우라고 해도 바뀌는 것이 없다', (tester) async {
    final rig = await _start(tester, visits: [_visit('v1', 'x1', date: '2024-05-01', tone: RailTone.jr)]);
    final commands = RecordCommands(rig.store, () => 6000);
    const ids = [VisitId('v1')];
    final first = await tester.runAsync(() => commands.deleteVisits(ids));
    expect(first, isNotNull);
    expect(await tester.runAsync(() => commands.deleteVisits(ids)), isNull);
    expect(
      await tester.runAsync(() => commands.editVisits(remove: ids, add: (node: 'x2', label: '역 x2', tone: RailTone.other), deviceId: 'd', id: 'v9')),
      isNull,
    );
    expect(await rig.live(), isEmpty);
    await tester.runAsync(() => commands.undoVisits(first!));
    expect([for (final v in await rig.live()) (v.id, v.dateInput)], [('v1', '2024-05-01')]);
    await rig.done();
  });

  testWidgets('알림이 사라지면 시트가 제자리로 돌아온다', (tester) async {
    final rig = await _start(tester, visits: [_visit('v1', 'n1')]);
    await rig.open('역1');
    final rest = tester.getRect(find.byType(Switch));
    await rig.tap(find.byType(Switch));
    expect(tester.getRect(find.byType(Switch)).top, lessThan(rest.top));
    await tester.pump(const Duration(seconds: 6));
    await rig.settle();
    expect(find.byType(SnackBar), findsNothing);
    expect(tester.getRect(find.byType(Switch)), rest);
    await rig.done();
  });

  for (final locale in AppLocale.values) {
    for (final size in const [Size(320, 568), Size(320, 380)]) {
      testWidgets('${locale.languageCode} 320×${size.height.round()} × $maxTextScale: 시트와 카드에서 스위치도 되돌리기도 가리지 않는다', (tester) async {
        final words = locale.buildSync();
        final rig = await _start(
          tester,
          locale: locale,
          size: size,
          scale: maxTextScale,
          at: Offset(160, size.height - 150),
          lines: 6,
          visits: [_visit('v1', 'n1', date: '2024-05-01'), _visit('v2', 'x1', date: '2024-05-02', tone: RailTone.jr)],
        );
        final before = await rig.facts();
        for (final (place, control) in [
          ('역1', find.byType(Switch)),
          ('노선', find.text(words.common.jr)),
          ('카드', find.text(words.common.jr)),
        ]) {
          await rig.open(place);
          // 낮은 화면의 긴 목록은 아래쪽을 아직 짓지 않았다
          if (control.evaluate().isEmpty) await tester.drag(find.byType(ListView), const Offset(0, -900));
          await rig.settle();
          await tester.ensureVisible(control);
          await rig.settle();
          await rig.tap(control);
          expect(await rig.live(), hasLength(1), reason: place);
          expect(findShown(words.lineDetail.visitRemoved), findsOneWidget);
          _expectClear(tester, control, words.lineDetail.undo);
          await rig.tap(find.text(words.lineDetail.undo));
          expect(await rig.facts(), before, reason: place);
          await rig.close();
        }
        await rig.done();
      });
    }
  }
}
