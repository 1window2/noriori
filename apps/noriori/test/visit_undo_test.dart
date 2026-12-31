import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/features/record/controller/record_list_controller.dart';
import 'package:noriori/features/record/controller/station_detail_controller.dart';
import 'package:noriori/features/record/ui/station_panel.dart';
import 'package:noriori/features/record/ui/station_visits.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';

import 'real_pack_rig.dart';
import 'shown_text.dart';
import 'station_rig.dart';
import 'whole_words.dart';

// 지도에서 끈 방문의 되돌리기 (DESIGN §8.2). 실제 판과 실제 셸(아래 탭)에서 역 상세 패널을 띄워 알림이 보이고 눌리는지까지 본다.

const _one = 'n_hamada';
const _two = 'n_tochomae';

/// JR과 JR 외가 함께 서는 환승역(카마쿠라).
const _hub = 'n_kamakura';
const _hubOther = 'n_kamakura_enoshima';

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

class _Rig {
  _Rig(this.app, this.real);

  final StationApp app;
  final RealPack real;

  WidgetTester get tester => app.tester;

  Future<void> open(String node) async {
    app.container.read(stationPanelProvider.notifier).open(StationTarget(node));
    await app.settle(30);
    expect(find.byType(StationRecordStrip).hitTestable(), findsOneWidget);
  }

  Future<void> close() async {
    app.container.read(stationPanelProvider.notifier).close();
    await app.settle(20);
    expect(find.byType(StationPanel), findsNothing);
  }

  Future<void> tap(Finder finder) async {
    await tester.tap(finder);
    await app.settle(16);
  }

  Future<List<Visit>> live() async => (await tester.runAsync(() async => [
        for (final v in await app.container.read(recordQueriesProvider).watchVisits(today: '2100-01-01').first) (await real.session.records.visit(v.visitId))!,
      ]))!
        ..sort((a, b) => a.id.compareTo(b.id));

  Future<List<Object?>> facts() async =>
      [for (final v in await live()) (v.id, v.nodeId.value, v.nodeLabel, v.dateInput, v.note, v.tone, v.createdAt)];

  Future<void> done() async {
    final left = await live();
    if (left.isNotEmpty) await tester.runAsync(() => app.container.read(recordCommandsProvider).deleteVisits([for (final v in left) v.visitId]));
    await tester.pump(const Duration(seconds: 6));
    await app.close();
  }
}

/// 알림이 화면 안에 온전히 있고 토글([control])을 가리지 않는다. 둘 다 실제로 눌리는 자리에 있다.
void _expectClear(WidgetTester tester, Finder control, String undo) {
  final notice = tester.getRect(find.descendant(of: find.byType(SnackBar), matching: find.byType(Material)).first);
  final screen = Offset.zero & tester.view.physicalSize;
  expect(screen.contains(notice.topLeft) && screen.contains(notice.bottomRight - const Offset(1, 1)), isTrue, reason: '$notice');
  expect(tester.getRect(control).bottom, lessThanOrEqualTo(notice.top + 0.5), reason: '알림이 토글을 가리지 않는다');
  expect(find.text(undo).hitTestable(), findsOneWidget);
  expect(control.hitTestable(), findsOneWidget);
  expect(tester.takeException(), isNull);
}

void main() {
  late RealPack real;
  setUpAll(() async {
    await loadAppFont();
    if (noPack == null) real = await RealPack.open();
  });
  tearDownAll(() async {
    if (noPack == null) await real.close();
  });

  var made = 0;
  Future<_Rig> start(
    WidgetTester tester, {
    List<Visit> visits = const [],
    Brightness brightness = Brightness.light,
    AppLocale locale = AppLocale.ko,
    Size size = const Size(390, 760),
    double scale = 1,
  }) async {
    made++;
    // 앞 시험이 지운 방문과 ID가 겹치지 않게 한다
    final fresh = [for (final v in visits) _visit('$made-${v.id}', v.nodeId.value, date: v.dateInput, note: v.note, tone: v.tone)];
    if (fresh.isNotEmpty) await tester.runAsync(() => real.session.records.apply(Change(before: const [], after: fresh)));
    return _Rig(await pumpStationApp(tester, real, brightness: brightness, locale: locale, size: size, scale: scale), real);
  }

  final words = AppLocale.ko.buildSync();
  final t = words.lineDetail;
  final undo = find.text(t.undo);
  final visited = find.text(words.station.visited);
  bool on(WidgetTester tester, Finder label) => tester.widget<Text>(label).style!.fontWeight == FontWeight.w700;

  for (final brightness in Brightness.values) {
    testWidgets('역 상세 ${brightness.name}: 끄면 되돌리기가 패널 위에 뜨고, 누르면 여러 방문이 그대로 돌아온다', skip: noPack != null, (tester) async {
      final rig = await start(tester, brightness: brightness, visits: [
        _visit('v1', _one, date: '2024-05-01', note: '벚꽃'),
        _visit('v2', _one, date: '2025-08'),
        _visit('v3', _two, date: '2023'),
      ]);
      final before = await rig.facts();
      await rig.open(_one);
      expect(on(tester, visited), isTrue);
      await rig.tap(visited);
      expect(find.byType(StationPanel), findsOneWidget, reason: '패널을 닫지 않는다');
      expect(find.byType(AlertDialog), findsNothing);
      expect(on(tester, visited), isFalse);
      expect([for (final v in await rig.live()) v.id], [endsWith('v3')]);
      expect(findShown(t.visitRemoved), findsOneWidget);
      _expectClear(tester, visited, t.undo);
      await rig.tap(undo);
      expect(await rig.facts(), before);
      expect(on(tester, visited), isTrue);
      expect(find.byType(SnackBar), findsNothing);
      await rig.done();
    });
  }

  testWidgets('켤 때는 알림이 없다', skip: noPack != null, (tester) async {
    final rig = await start(tester);
    await rig.open(_one);
    await rig.tap(visited);
    expect(on(tester, visited), isTrue);
    expect(find.byType(SnackBar), findsNothing);
    await rig.close();
    await rig.open(_hub);
    await rig.tap(find.text('JR'));
    expect(find.byType(SnackBar), findsNothing);
    expect(await rig.live(), hasLength(2));
    await rig.done();
  });

  testWidgets('환승역: 한 갈래를 끄고 되돌린다', skip: noPack != null, (tester) async {
    final rig = await start(tester, visits: [
      _visit('v1', _hub, date: '2024-05-01', note: '첫 방문', tone: RailTone.jr),
      _visit('v2', _hubOther, date: '2024-06-02', tone: RailTone.other),
    ]);
    final before = await rig.facts();
    await rig.open(_hub);
    await rig.tap(find.text('JR'));
    expect([for (final v in await rig.live()) v.id], [endsWith('v2')]);
    _expectClear(tester, find.text('JR'), t.undo);
    await rig.tap(undo);
    expect(await rig.facts(), before);
    expect(find.byType(StationRecordStrip), findsOneWidget, reason: '열어 둔 채다');
    await rig.done();
  });

  testWidgets('갈래 없는 방문에서 한 갈래만 껐다가 되돌리면 남긴 방문은 사라지고 옛 방문만 있다', skip: noPack != null, (tester) async {
    final rig = await start(tester, visits: [_visit('v1', _hub, date: '2020-01-02', note: '메모')]);
    final before = await rig.facts();
    await rig.open(_hub);
    await rig.tap(find.text('JR'));
    expect([for (final v in await rig.live()) v.tone], [RailTone.other]);
    await rig.tap(undo);
    expect(await rig.facts(), before);
    await rig.done();
  });

  testWidgets('패널을 닫거나 다른 역을 연 뒤에도 그 역만 되돌린다', skip: noPack != null, (tester) async {
    final rig = await start(tester, visits: [_visit('v1', _one, date: '2024-05-01'), _visit('v2', _two)]);
    final before = await rig.facts();
    await rig.open(_one);
    await rig.tap(visited);
    await rig.close();
    expect(undo.hitTestable(), findsOneWidget);
    await rig.tap(undo);
    expect(await rig.facts(), before);

    await rig.open(_one);
    await rig.tap(visited);
    // 닫지 않고 바로 다른 역으로 바꾼다
    await rig.open(_two);
    _expectClear(tester, visited, t.undo);
    await rig.tap(undo);
    expect(await rig.facts(), before);
    expect(on(tester, visited), isTrue);
    await rig.done();
  });

  for (final (place, label) in [(_one, words.station.visited), (_hub, 'JR')]) {
    final control = find.text(label);
    List<Visit> both() => [_visit('v1', _one, date: '2024-05-01'), _visit('v2', _hub, date: '2024-05-02', tone: RailTone.jr)];

    testWidgets('$place: 다시 켠 뒤 되돌려도 방문이 겹치지 않는다', skip: noPack != null, (tester) async {
      final rig = await start(tester, visits: both());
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

    testWidgets('$place: 빠르게 두 번 누르면 한 번만 꺼지고 되돌아온다', skip: noPack != null, (tester) async {
      final rig = await start(tester, visits: both());
      final before = await rig.facts();
      await rig.open(place);
      await tester.tap(control);
      await tester.tap(control);
      await rig.app.settle();
      expect(await rig.live(), hasLength(1));
      expect(find.byType(SnackBar), findsOneWidget);
      await rig.tap(undo);
      expect(await rig.facts(), before);
      await rig.done();
    });
  }

  testWidgets('두 역을 잇달아 끄면 알림은 뒤의 역 것이고 그 역만 돌아온다', skip: noPack != null, (tester) async {
    final rig = await start(tester, visits: [_visit('v1', _one, date: '2024-05-01'), _visit('v2', _two, date: '2024-05-02')]);
    await rig.open(_one);
    await rig.tap(visited);
    await rig.open(_two);
    await rig.tap(visited);
    expect(await rig.live(), isEmpty);
    expect(find.byType(SnackBar), findsOneWidget);
    await rig.tap(undo);
    final left = (await rig.live()).single;
    expect((left.nodeId.value, left.dateInput), (_two, '2024-05-02'));
    await rig.done();
  });

  test('이미 지운 방문을 또 지우라고 해도 바뀌는 것이 없다', skip: noPack != null, () async {
    final container = real.container();
    addTearDown(container.dispose);
    final commands = container.read(recordCommandsProvider);
    await real.session.records.apply(Change(before: const [], after: [_visit('again', _hub, date: '2024-05-01', tone: RailTone.jr)]));
    Future<List<String?>> dates() async => [
          for (final v in await container.read(recordQueriesProvider).watchVisits(today: '2100-01-01').first) (await real.session.records.visit(v.visitId))!.dateInput,
        ];
    const ids = [VisitId('again')];
    final first = await commands.deleteVisits(ids);
    expect(first, isNotNull);
    expect(await commands.deleteVisits(ids), isNull);
    expect(await commands.editVisits(remove: ids, add: (node: _hubOther, label: '역', tone: RailTone.other), deviceId: 'd', id: 'v9'), isNull);
    expect(await dates(), isEmpty);
    await commands.undoVisits(first!);
    expect(await dates(), ['2024-05-01']);
    await commands.deleteVisits(ids);
  });

  testWidgets('접힌 패널은 알림이 뜨고 사라져도 움직이지 않는다', skip: noPack != null, (tester) async {
    final rig = await start(tester, visits: [_visit('v1', _one)]);
    await rig.open(_one);
    final rest = tester.getRect(visited);
    await rig.tap(visited);
    expect(find.byType(SnackBar), findsOneWidget);
    expect(tester.getRect(visited).top, closeTo(rest.top, 0.5));
    await tester.pump(const Duration(seconds: 6));
    await rig.app.settle();
    expect(find.byType(SnackBar), findsNothing);
    expect(tester.getRect(visited).top, closeTo(rest.top, 0.5));
    await rig.done();
  });

  for (final locale in AppLocale.values) {
    for (final size in const [Size(320, 568), Size(320, 480)]) {
      testWidgets('${locale.languageCode} 320×${size.height.round()} × $maxTextScale: 토글도 되돌리기도 가리지 않는다', skip: noPack != null, (tester) async {
        final words = locale.buildSync();
        final rig = await start(
          tester,
          locale: locale,
          size: size,
          scale: maxTextScale,
          visits: [_visit('v1', _one, date: '2024-05-01'), _visit('v2', _hub, date: '2024-05-02', tone: RailTone.jr)],
        );
        final before = await rig.facts();
        for (final (place, control) in [(_one, find.text(words.station.visited)), (_hub, find.text(words.common.jr))]) {
          await rig.open(place);
          await rig.tap(control);
          expect(await rig.live(), hasLength(1), reason: place);
          expect(findShown(words.lineDetail.visitRemoved), findsOneWidget);
          _expectClear(tester, control, words.lineDetail.undo);
          await rig.tap(find.text(words.lineDetail.undo));
          expect(await rig.facts(), before, reason: place);
        }
        await rig.done();
      });
    }
  }
}
