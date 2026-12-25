import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori/app/bootstrap.dart' show PackWorld;
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/widgets/marquee_text.dart';
import 'package:noriori/app/widgets/text_rules.dart';
import 'package:noriori/features/record/controller/line_detail_controller.dart';
import 'package:noriori/features/record/controller/record_session_controller.dart';
import 'package:noriori/features/record/controller/service_session_controller.dart';
import 'package:noriori/features/record/ui/line_detail_screen.dart';
import 'package:noriori/features/record/ui/map_sheets.dart';
import 'package:noriori/features/record/ui/one_way_bubble.dart';
import 'package:noriori/features/record/ui/record_edit_screen.dart';
import 'package:noriori/features/record/ui/record_session_screen.dart';
import 'package:noriori/features/record/ui/record_split_screen.dart';
import 'package:noriori/features/record/ui/ride_ticket.dart';
import 'package:noriori/features/record/ui/service_session_screen.dart';
import 'package:noriori/features/record/ui/session_date.dart';
import 'package:noriori/features/record/ui/session_lines.dart';
import 'package:noriori/features/record/ui/session_save_bar.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import 'real_pack_rig.dart' show noPack;
import 'shown_text.dart';

// 기록 화면들이 좁은 화면(320)·가로 화면(노치 옆 여백)·나눈 화면에서 넘치지 않고 단추에 닿는지 세 언어로 본다.
// 글 폭이 판정을 가르므로 앱 글꼴로 잰다. 실제 판으로 돈다.

final class _FileAssets implements PackAssets {
  @override
  Future<String> manifestText() => File('assets/pack/manifest.json').readAsString();

  @override
  Future<String?> signatureText() async => null;

  @override
  Future<Uint8List> fileBytes(String name) => File('assets/pack/$name').readAsBytes();
}

const _today = '2026-12-21';

/// 앞날(예정). 날짜 칩이 가장 길다.
const _planned = '2027-01-23';

late AppSession _session;
late PackWorld _world;

/// 지금 화면의 상태.
ProviderContainer? _container;

List<Override> _overrides(AppLocale locale) => [
      sessionProvider.overrideWithValue(_session),
      networkProvider.overrideWithValue(_world.network),
      nameBookProvider.overrideWithValue(_world.books[locale]!),
      packReaderProvider.overrideWithValue(PackReader(_session.db, languages: nameLanguages(locale))),
      editionProvider.overrideWithValue(_session.pack.edition),
      todayProvider.overrideWithValue(_today),
      nowProvider.overrideWithValue(() => DateTime.utc(2026, 12, 21, 3).millisecondsSinceEpoch),
    ];

/// 화면 하나의 크기와 노치 여백. 가로는 양옆 47, 세로는 위 47·아래 34다.
typedef _Shape = ({double width, double height, bool landscape});

const _shapes = <_Shape>[
  (width: 320, height: 568, landscape: false),
  (width: 390, height: 360, landscape: false),
  (width: 844, height: 390, landscape: true),
];

void _shape(WidgetTester tester, _Shape shape, double scale) {
  tester.view.physicalSize = Size(shape.width, shape.height);
  tester.view.devicePixelRatio = 1;
  final padding = shape.landscape ? const FakeViewPadding(left: 47, right: 47, bottom: 21) : const FakeViewPadding();
  tester.view.padding = padding;
  tester.view.viewPadding = padding;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
}

Future<void> _settle(WidgetTester tester, [int rounds = 8]) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pump(const Duration(milliseconds: 120));
  }
}

Future<ProviderContainer> _show(
  WidgetTester tester,
  AppLocale locale,
  Widget Function() screen, {
  _Shape shape = (width: 320, height: 568, landscape: false),
  double scale = maxTextScale,
  Future<void> Function(ProviderContainer container)? before,
}) async {
  _shape(tester, shape, scale);
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  LocaleSettings.setLocaleSync(locale);
  addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
  final container = _container = ProviderContainer(overrides: _overrides(locale));
  addTearDown(container.dispose);
  if (before != null) await tester.runAsync(() => before(container));
  final router = GoRouter(routes: [
    GoRoute(path: '/', builder: (context, state) => const Scaffold(body: Text('처음'))),
    GoRoute(path: '/screen', builder: (context, state) => screen()),
  ]);
  addTearDown(router.dispose);
  await tester.pumpWidget(TranslationProvider(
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
  ));
  await tester.pump();
  unawaited(router.push<void>('/screen'));
  await tester.pump();
  await _settle(tester);
  return container;
}

/// 화면을 치우고, 닫히는 쿼리의 뒷정리까지 돌린다.
Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  // 기본 탑승일은 자정에 바뀌는 시계를 들고 있다
  _container?.dispose();
  await _settle(tester, 2);
}

/// 단추가 화면 안에 다 보이고 눌린다. 노치 여백에도 들지 않는다.
void _reachable(WidgetTester tester, Finder finder, _Shape shape, String reason) {
  expect(finder.hitTestable(), findsWidgets, reason: reason);
  final rect = tester.getRect(finder.first);
  final side = shape.landscape ? 47.0 : 0.0;
  expect(rect.left, greaterThanOrEqualTo(side), reason: reason);
  expect(rect.right, lessThanOrEqualTo(shape.width - side), reason: reason);
  expect(rect.top, greaterThanOrEqualTo(0), reason: reason);
  expect(rect.bottom, lessThanOrEqualTo(shape.height), reason: reason);
}

/// 역 목록이 적어도 한 줄([row]) 보이고 노치 여백에 들지 않는다.
void _roomForList(WidgetTester tester, _Shape shape, double row) {
  final list = tester.getRect(find.byType(ListView).last);
  final side = shape.landscape ? 47.0 : 0.0;
  expect(list.height, greaterThanOrEqualTo(row), reason: '역 줄이 하나는 보인다');
  expect((list.left, list.right), (side, shape.width - side), reason: '노치 여백');
}

/// 판에서 이름이 [name]인 노선.
String _line(String name) => _world.books[AppLocale.ko]!.lines.entries.firstWhere((e) => e.value == name).key;

/// 노선의 본선에서 [a]번째부터 [b]번째 표시 역까지의 구간.
RideLeg _leg(int seq, String lineId, int a, int b) {
  final network = _world.network;
  final route = network.routesOfLine(lineId).firstWhere((r) => network.routes[r]!.role == 'main');
  final shown = [for (final stop in network.stops(route)) if (network.isShown(stop.node)) stop.node];
  return RideLeg(
    seq: seq,
    lineId: LineId(lineId),
    routeId: RouteId(route),
    fromNode: NodeId(shown[a]),
    toNode: NodeId(shown[b]),
    lineLabel: '노선',
    fromLabel: '가',
    toLabel: '나',
  );
}

Ride _ride(String id, List<RideLeg> legs, {String? date = '2024-05-05'}) => Ride(
      rideId: RideId(id),
      legs: legs,
      datasetVersion: _session.pack.edition,
      createdAt: 1000,
      updatedAt: 1000,
      deviceId: 'd',
      dateInput: date,
      fromAlighted: true,
      toAlighted: true,
    );

/// 남은 기록을 모두 지운다. 세션을 시험끼리 나눠 쓴다.
Future<void> _wipe(WidgetTester tester) => tester.runAsync(() async {
      final live = [for (final ride in await _session.records.allRides()) if (!ride.isDeleted) ride];
      await _session.records.apply(Change(before: live, after: [for (final ride in live) ride.withDeletedAt(2000)]));
    });

void main() {
  String nambu() => _line('난부선');

  setUpAll(() async {
    if (noPack != null) return;
    final loader = FontLoader(appFontFamily);
    for (final weight in ['Regular', 'Medium', 'Bold']) {
      loader.addFont(rootBundle.load('assets/fonts/Pretendard-$weight.otf'));
    }
    await loader.load();
    final dir = Directory.systemTemp.createTempSync('layout');
    final outcome = await ColdStart(
      paths: StorePaths(dir),
      assets: _FileAssets(),
      appBuild: 13,
      connect: openDirect,
      interpreter: (db) async {
        final network = Network(await NetworkReader(db).read());
        _world = PackWorld(network: network, books: {
          for (final locale in AppLocale.values) locale: await PackReader(db, languages: nameLanguages(locale)).nameBook(),
        });
        return RideInterpreter(network);
      },
      now: () => DateTime.utc(2026, 12, 21, 3).millisecondsSinceEpoch,
    ).run();
    _session = (outcome as StartReady).session;
  });

  /// 역 선택기를 [date]로 열고 [pick]이면 첫 역과 끝 역을 고른다.
  Future<ProviderContainer> line(WidgetTester tester, AppLocale locale, String lineId, _Shape shape, double scale,
          {String? date, bool pick = false}) =>
      _show(tester, locale, () => const RecordSessionScreen(), shape: shape, scale: scale, before: (container) async {
        final session = container.read(recordSessionProvider.notifier);
        await session.open(lineId: lineId, dateUnknown: true);
        if (date != null) await session.setDate(date);
        if (pick) {
          final rows = container.read(recordSessionProvider).rows.where((row) => row.selectable).toList();
          session.tap(rows.first);
          session.tap(rows.last);
        }
      });

  /// 고른 두 역이 있는 운행 계통 입력.
  Future<ProviderContainer> service(WidgetTester tester, AppLocale locale, String id, _Shape shape, double scale, {String? date, int laps = 1}) async {
    final container = await _show(tester, locale, () => ServiceSessionScreen(serviceId: id), shape: shape, scale: scale);
    for (var i = 0; i < 30 && container.read(serviceSessionProvider).stops.isEmpty; i++) {
      await _settle(tester, 1);
    }
    final controller = container.read(serviceSessionProvider.notifier);
    if (date != null) await tester.runAsync(() async => controller.setDate(date));
    await _settle(tester, 3);
    final open = [for (final stop in container.read(serviceSessionProvider).stops) if (container.read(serviceSessionProvider).open.contains(stop.node)) stop];
    controller.tap(open.first);
    if (laps > 1) {
      controller.pickLap();
      controller.setLaps(laps);
    } else {
      controller.tap(open[open.length - 2]);
    }
    await _settle(tester, 3);
    return container;
  }

  for (final locale in AppLocale.values) {
    final code = locale.languageCode;
    final t = locale.buildSync();

    for (final scale in [1.0, maxTextScale]) {
      testWidgets('폭 320에서 예정 날짜 칩이 있어도 노선 이름을 읽을 수 있다 ($code, $scale배)', skip: noPack != null, (tester) async {
        const shape = (width: 320.0, height: 568.0, landscape: false);
        final least = 72 * scale;
        for (final open in <Future<Object?> Function()>[
          () => line(tester, locale, 'l_tokaido_main_line', shape, scale, date: _planned),
          () => service(tester, locale, 's_shonan_shinjuku', shape, scale, date: _planned),
        ]) {
          await open();
          final title = tester.getRect(find.byType(MarqueeText).first);
          final chip = tester.getRect(find.byType(SessionDateChip));
          expect(title.width, greaterThanOrEqualTo(least), reason: '노선 이름 칸 ${tester.widget<MarqueeText>(find.byType(MarqueeText).first).text}');
          expect(chip.right, lessThanOrEqualTo(320));
          expect(chip.overlaps(title), isFalse, reason: '칩이 제목을 덮지 않는다');
          // 칩 글을 줄여도 화면 읽기는 예정까지 읽는다
          expect(tester.widget<SessionDateChip>(find.byType(SessionDateChip)).label, contains(t.planned.badge));
          expect(tester.takeException(), isNull);
          await _close(tester);
        }
      });
    }

    for (final shape in _shapes) {
      final size = '${shape.width.round()}x${shape.height.round()}';

      testWidgets('역 선택기: 넘치지 않고 저장·역 줄에 닿는다 ($code, $size)', skip: noPack != null, (tester) async {
        // 난부선은 지선 칩이 있어 붙박이 줄이 많고, 야마노테선 계통이 아닌 도카이도 본선은 이름·요약이 길다
        for (final lineId in [nambu(), 'l_tokaido_main_line']) {
          await line(tester, locale, lineId, shape, maxTextScale, date: _planned, pick: true);
          expect(tester.takeException(), isNull, reason: lineId);
          _reachable(tester, find.descendant(of: find.byType(SessionSaveBar), matching: find.byType(FilledButton)), shape, '저장 단추');
          _reachable(tester, find.byType(SessionDateChip), shape, '날짜 칩');
          _roomForList(tester, shape, 56);
          await _close(tester);
        }
      });

      testWidgets('운행 계통 입력: 넘치지 않고 저장·역 줄에 닿는다 ($code, $size)', skip: noPack != null, (tester) async {
        // 여러 바퀴면 방향 칩·바퀴 수·노선별 거리까지 붙어 저장 줄이 가장 높다
        for (final laps in [1, 3]) {
          await service(tester, locale, 's_yamanote_loop', shape, maxTextScale, date: _planned, laps: laps);
          expect(tester.takeException(), isNull);
          _reachable(tester, find.byType(FilledButton), shape, '저장 단추');
          _roomForList(tester, shape, 56);
          await _close(tester);
        }
      });

      testWidgets('노선 상세: 넘치지 않고 기록 단추·끝 역에 닿는다 ($code, $size)', skip: noPack != null, (tester) async {
        await _show(tester, locale, () => LineDetailScreen(lineId: nambu()), shape: shape);
        expect(tester.takeException(), isNull);
        final list = find.byType(Scrollable).first;
        await tester.scrollUntilVisible(find.byType(FilledButton), 60, scrollable: list);
        _reachable(tester, find.byType(FilledButton), shape, '기록 단추');
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -6000));
        await _settle(tester, 2);
        expect(tester.takeException(), isNull);
      });

      testWidgets('기록 수정·나누기: 넘치지 않고 삭제·나누기 단추에 닿는다 ($code, $size)', skip: noPack != null, (tester) async {
        final ride = _ride('layout', [_leg(0, nambu(), 0, 6)]);
        await tester.runAsync(() => _session.records.apply(Change(before: const [], after: [ride])));
        await _show(tester, locale, () => const RecordEditScreen(rideId: 'layout'), shape: shape);
        expect(tester.takeException(), isNull);
        _reachable(tester, find.widgetWithText(TextButton, t.editRide.save), shape, '저장');
        await tester.dragUntilVisible(find.widgetWithText(TextButton, t.editRide.delete), find.byType(ListView).first, const Offset(0, -120));
        await _settle(tester, 1);
        _reachable(tester, find.widgetWithText(TextButton, t.editRide.delete), shape, '삭제');
        expect(tester.takeException(), isNull);
        await _close(tester);

        await _show(tester, locale, () => RecordSplitScreen(ride: ride), shape: shape);
        expect(tester.takeException(), isNull);
        _reachable(tester, find.byIcon(Icons.content_cut), shape, '나누기');
        _roomForList(tester, shape, 52);
        await _wipe(tester);
      });

      testWidgets('위치 미확인 표식의 시트: 넘치지 않고 단추까지 굴려 닿는다 ($code, $size)', skip: noPack != null, (tester) async {
        final leg = _leg(0, 'l_tokaido_main_line', 0, 6);
        final marker = MapMarker(id: 1, anchorNode: leg.fromNode.value, lineId: leg.lineId.value, toNode: leg.toNode.value, km: 12.3, edges: const {}, abolished: '1968-08-05');
        await _show(
          tester,
          locale,
          () => Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showModalBottomSheet<void>(context: context, isScrollControlled: true, builder: (context) => MarkerSheet(marker: marker)),
                child: const Text('열기'),
              ),
            ),
          ),
          shape: shape,
        );
        await tester.tap(find.text('열기'));
        await _settle(tester);
        expect(tester.takeException(), isNull);
        await tester.ensureVisible(find.byType(FilledButton));
        await _settle(tester, 2);
        _reachable(tester, find.byType(FilledButton), shape, '구간 보기');
        expect(findShownContaining('12.3 km'), findsOneWidget);
        await _close(tester);
      });

      testWidgets('날짜 창: 넘치지 않고 확인에 닿는다 ($code, $size)', skip: noPack != null, (tester) async {
        for (final visit in [false, true]) {
          await _show(
            tester,
            locale,
            () => Scaffold(body: SessionDateDialog(firstYear: 1987, current: _planned, today: _today, allowFuture: !visit, visit: visit)),
            shape: shape,
          );
          expect(tester.takeException(), isNull);
          _reachable(tester, find.byType(TextButton).last, shape, '확인');
          await _close(tester);
        }
      });
    }

    testWidgets('승차권은 좁은 폭에서도 도착역이 잘리지 않는다 ($code)', skip: noPack != null, (tester) async {
      // 판에서 가장 긴 축에 드는 이름이다
      const data = RideTicketData(lineName: 'Toden Arakawa Line', fromName: 'Takanawakitamachi', toName: 'Higashi-ikebukuro-yonchome', meters: 12300, dateInput: _planned);
      await _show(tester, locale, () => Scaffold(body: SingleChildScrollView(child: RideTicket(data: data, onUndo: () {}))));
      final route = findShown('${data.fromName} → ${data.toName}');
      expect(route, findsOneWidget);
      expect(tester.renderObject<RenderParagraph>(find.descendant(of: route, matching: find.byType(RichText))).didExceedMaxLines, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('저장 줄의 글이 좁은 칸에서 여러 줄로 접히지 않는다 ($code)', skip: noPack != null, (tester) async {
      const shape = (width: 390.0, height: 844.0, landscape: false);
      await line(tester, locale, nambu(), shape, 1, date: '2024-05-05', pick: true);
      final bar = find.byType(SessionSaveBar);
      final save = tester.getRect(find.descendant(of: bar, matching: find.byType(FilledButton)));
      // 요약의 모든 글(안내 줄도)을 잰다. 단추의 글만 뺀다
      final texts = find.descendant(of: bar, matching: find.byType(Text)).evaluate().where(
            (element) => element.findAncestorWidgetOfExactType<FilledButton>() == null && element.findAncestorWidgetOfExactType<TextButton>() == null,
          );
      expect(texts, isNotEmpty);
      for (final element in texts) {
        final box = element.renderObject! as RenderBox;
        final widget = element.widget as Text;
        final size = (widget.style?.fontSize ?? DefaultTextStyle.of(element).style.fontSize)!;
        expect((box.size.height / (size * 1.6)).ceil(), lessThanOrEqualTo(2), reason: widget.data);
        // 단추는 요약 옆이 아니라 아래에 있다
        expect(box.localToGlobal(Offset.zero).dy, lessThan(save.top), reason: widget.data);
      }
    });

    testWidgets('여러 바퀴를 골라도 노선은 한 번만, km는 단위와 띄어 적는다 ($code)', skip: noPack != null, (tester) async {
      const shape = (width: 390.0, height: 844.0, landscape: false);
      final container = await service(tester, locale, 's_yamanote_loop', shape, 1, laps: 3);
      final summary = container.read(serviceSessionProvider).summary;
      final lines = {for (final leg in summary) leg.lineId};
      expect(summary.length, greaterThan(lines.length), reason: '바퀴마다 되풀이되는 자료다');
      final names = [for (final id in lines) _world.books[locale]!.lines[id]!];
      final texts = [for (final text in tester.widgetList<Text>(find.byType(Text))) spoken(text.data ?? '')];
      final row = texts.singleWhere((text) => names.every(text.contains) && text.contains(' · '));
      for (final (i, id) in lines.indexed) {
        final km = summary.where((leg) => leg.lineId == id).fold(0, (sum, leg) => sum + leg.km10);
        expect(row, contains('${names[i]} ${(km / 10).toStringAsFixed(1)} km'));
      }
      expect(' km'.allMatches(row).length, lines.length);
      await _close(tester);
    });

    testWidgets('맞는 역이 없으면 그렇다고 적는다 ($code)', skip: noPack != null, (tester) async {
      await line(tester, locale, nambu(), (width: 320, height: 568, landscape: false), maxTextScale);
      await tester.tap(find.byIcon(Icons.search));
      await _settle(tester, 2);
      await tester.enterText(find.byType(TextField), 'zzzz');
      await _settle(tester, 2);
      expect(find.text(t.search.none), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.enterText(find.byType(TextField), '');
      await _settle(tester, 2);
      expect(find.text(t.search.none), findsNothing);
    });

    testWidgets('방문 날짜 창은 방문일이고 탑승 기록의 안내가 없다 ($code)', skip: noPack != null, (tester) async {
      await _show(tester, locale, () => const Scaffold(body: SessionDateDialog(firstYear: 1987, current: null, today: _today, visit: true)));
      expect(findShown(t.session.visitDateTitle), findsOneWidget);
      expect(findShown(t.session.dateTitle), findsNothing);
      expect(findShown(t.session.dateUnknownHint), findsNothing);
      await _close(tester);
      await _show(tester, locale, () => const Scaffold(body: SessionDateDialog(firstYear: 1987, current: null, today: _today)));
      expect(findShown(t.session.dateTitle), findsOneWidget);
      expect(findShown(t.session.dateUnknownHint), findsOneWidget);
    });

    testWidgets('노선 상세의 기록 줄은 기록이 없어도 자리를 지켜 구간을 눌러도 밀리지 않는다 ($code)', skip: noPack != null, (tester) async {
      final container = await _show(tester, locale, () => LineDetailScreen(lineId: nambu()), shape: (width: 390, height: 2400, landscape: false), scale: 1);
      expect(find.text(t.record.lineRides(n: 0)), findsOneWidget);
      expect(tester.widget<ListTile>(find.widgetWithText(ListTile, t.record.lineRides(n: 0))).enabled, isFalse);
      final rows = find.byWidgetPredicate((w) => w.runtimeType.toString() == '_SectionRow');
      final before = tester.getTopLeft(rows.first);
      await tester.tap(rows.first);
      await _settle(tester);
      expect(container.read(lineDiagramProvider(nambu())).value!.routes.first.sections.first.ridden, isTrue);
      expect([for (final text in tester.widgetList<Text>(find.descendant(of: find.byType(ListTile), matching: find.byType(Text)))) text.data], contains(t.record.lineRides(n: 1)));
      expect(tester.getTopLeft(rows.first), before);
      await _wipe(tester);
    });

    testWidgets('완주하는 마지막 구간을 눌러도 노선도가 밀리지 않는다 ($code)', skip: noPack != null, (tester) async {
      for (final line in const ['l_ome_line', 'l_hakushin_line']) {
        final container = await _show(tester, locale, () => LineDetailScreen(lineId: line), shape: (width: 320, height: 4000, landscape: false));
        final badge = find.text(t.lineDetail.completeCurrent).hitTestable();
        expect(badge, findsNothing);
        final rows = find.byWidgetPredicate((w) => w.runtimeType.toString() == '_SectionRow');
        List<DiagramSection> sections() => container.read(lineDiagramProvider(line)).value!.routes.first.sections;
        final commands = container.read(sectionCommandsProvider);
        await tester.runAsync(() => commands.turnOn(line, [for (final s in sections().skip(1)) if (!s.ridden) s]));
        await _settle(tester);
        final before = tester.getTopLeft(rows.first);
        await tester.tap(rows.first);
        await _settle(tester);
        expect(sections().every((s) => s.ridden), isTrue);
        expect(badge, findsWidgets, reason: line);
        expect(tester.getTopLeft(rows.first), before, reason: line);
        await _wipe(tester);
        await _close(tester);
      }
    });

    testWidgets('기록 나누기: 끊는 자리를 골라도 역 줄이 밀리지 않고, 고르기 전 단추는 개수 없이 꺼져 있다 ($code)', skip: noPack != null, (tester) async {
      final ride = _ride('split', [_leg(0, nambu(), 0, 6)]);
      await _show(tester, locale, () => RecordSplitScreen(ride: ride), shape: (width: 390, height: 844, landscape: false), scale: 1);
      expect(find.text(t.split.applyNone), findsOneWidget);
      expect(tester.widget<ButtonStyleButton>(find.ancestor(of: find.text(t.split.applyNone), matching: find.bySubtype<ButtonStyleButton>())).onPressed, isNull);
      final list = find.byType(ListView).last;
      final top = tester.getTopLeft(list);
      final stops = find.descendant(of: list, matching: find.byType(InkWell));
      for (final at in [1, 2, 3, 4]) {
        await tester.tap(stops.at(at));
        await _settle(tester, 1);
        expect(tester.getTopLeft(list), top, reason: '$at번째');
      }
      expect(find.text(t.split.apply(n: 5)), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('저장 줄의 맞바꾸기가 띄운 말풍선은 저장 줄 위에 뜬다', skip: noPack != null, (tester) async {
    const shape = (width: 390.0, height: 844.0, landscape: false);
    final container = await _show(tester, AppLocale.ko, () => const RecordSessionScreen(), shape: shape, scale: 1,
        before: (container) => container.read(recordSessionProvider.notifier).open(lineId: nambu(), dateUnknown: true));
    final session = container.read(recordSessionProvider.notifier);
    final rows = container.read(recordSessionProvider).rows.where((row) => row.selectable).toList();
    session.tap(rows[1]);
    session.tap(rows[3]);
    await _settle(tester, 3);
    final picked = container.read(recordSessionProvider);
    final bar = tester.element(find.byType(SessionSaveBar));
    final swap = tester.element(find.byIcon(Icons.swap_horiz));
    explainOneWay(swap, _ref(tester), OneWayNote.section(down: true, from: picked.from!, to: picked.to!), over: bar);
    await tester.pump();
    final title = findShown(AppLocale.ko.buildSync().session.sectionTitle);
    expect(title, findsOneWidget);
    expect(tester.getRect(title).bottom, lessThan(tester.getRect(find.byType(SessionSaveBar)).top));
    OneWayBubble.dismiss();
    await tester.pump();
  });
}

WidgetRef _ref(WidgetTester tester) => tester.state<ConsumerState>(find.byType(RecordSessionScreen)).ref;
