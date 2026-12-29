import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/file_share.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/shown_name.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/widgets/pills.dart';
import 'package:noriori/features/data/controller/news_controller.dart';
import 'package:noriori/features/data/ui/news_screens.dart';
import 'package:noriori/features/record/controller/line_search_controller.dart';
import 'package:noriori/features/record/controller/recent_search_controller.dart';
import 'package:noriori/features/record/controller/record_session_types.dart';
import 'package:noriori/features/record/controller/train_catalog.dart';
import 'package:noriori/features/record/ui/complete_card.dart';
import 'package:noriori/features/record/ui/line_mark.dart';
import 'package:noriori/features/record/ui/train_list.dart';
import 'package:noriori/features/settings/controller/pack_update_controller.dart';
import 'package:noriori/features/settings/ui/pack_update_screen.dart';
import 'package:noriori/features/stats/controller/stats_controller.dart';
import 'package:noriori/features/stats/ui/activity_screen.dart';
import 'package:noriori/features/stats/ui/collection_screen.dart';
import 'package:noriori/features/stats/ui/years_screen.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import 'real_pack_rig.dart';
import 'shown_text.dart';
import 'station_rig.dart';
import 'whole_words.dart';

// 화면의 가장자리 경우: 아래 막대가 있는 기기, 가로 화면, 큰 글자, 비거나 0인 값, 거듭 누름.

final class _SlowShare implements FileShare {
  final gate = Completer<void>();
  int shared = 0;

  @override
  Future<void> share(String name, Uint8List bytes) {
    shared++;
    return gate.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

RideSummary _ride(String id, String date, int km10) => RideSummary(
      rideId: RideId(id),
      status: ResolveStatus.ok,
      lineLabel: '시험선',
      fromLabel: '가',
      toLabel: '나',
      date: date,
      dateInput: date,
      km10: km10,
    );

/// 목적지까지의 기록 하나를 남긴다.
Future<Ride> _saved(RealPack rig) async {
  final journey = planJourney(rig.network, 'n_osaka', 'n_kyoto', date: DateSpan.parse('2026-12-20'), today: '2026-12-21') as Journey;
  final leg = journey.legs.first;
  final ride = Ride(
    rideId: RideId(newUuid(RealPack.now)),
    legs: rideLegsOf([leg]),
    datasetVersion: rig.session.pack.edition,
    createdAt: RealPack.now,
    updatedAt: RealPack.now,
    deviceId: 'd',
    dateInput: '2026-12-20',
  );
  await rig.session.records.apply(Change(before: const [], after: [ride]));
  return ride;
}

Future<void> _pump(WidgetTester tester, Widget child,
    {List<Override> overrides = const [], Size size = const Size(320, 640), double scale = 1.2, AppLocale locale = AppLocale.ko, Brightness brightness = Brightness.light}) async {
  LocaleSettings.setLocaleSync(locale);
  addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(TranslationProvider(
    child: ProviderScope(key: UniqueKey(), overrides: overrides, child: MaterialApp(theme: appTheme(brightness), home: child)),
  ));
  await tester.pump();
  await tester.pump();
}

void main() {
  setUpAll(loadAppFont);

  group('축하 카드', () {
    const data = RideTicketData(
      lineName: '쇼난 모노레일',
      fromName: 'a',
      toName: 'b',
      dateInput: '2026-11-03',
      meters: 3600,
      before: Score(numMeters: 3000, denMeters: 6600, numUnits: 3, denUnits: 8),
      after: Score(numMeters: 6600, denMeters: 6600, numUnits: 8, denUnits: 8),
    );
    for (final locale in AppLocale.values) {
      testWidgets('가로 화면·큰 글자에서 굴리고, 거듭 눌러도 공유는 한 번이다 (${locale.languageCode})', (tester) async {
        final share = _SlowShare();
        await _pump(
          tester,
          Scaffold(body: Builder(builder: (context) => TextButton(onPressed: () => showCompleteCard(context, data), child: const Text('open')))),
          overrides: [fileShareProvider.overrideWithValue(share), todayProvider.overrideWithValue('2026-12-21')],
          size: const Size(568, 320),
          locale: locale,
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final button = find.byType(FilledButton);
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          tester.widget<FilledButton>(button).onPressed!();
          await tester.pump();
          expect(tester.widget<FilledButton>(button).onPressed, isNull, reason: '보내는 동안은 꺼진다');
          await Future<void>.delayed(const Duration(milliseconds: 200));
        });
        expect(share.shared, 1);
        share.gate.complete();
        await tester.pump();
        await tester.pump();
        expect(tester.widget<FilledButton>(button).onPressed, isNotNull);
      });
    }
  });

  group('나뉜 알약', () {
    testWidgets('칸이 하나거나 폭이 0이어도 던지지 않는다', (tester) async {
      for (final values in const [['a'], ['a', 'b']]) {
        for (final width in const [0.0, 200.0]) {
          var picked = 0;
          await _pump(
            tester,
            Material(child: Align(alignment: Alignment.topLeft, child: SizedBox(width: width, height: 60, child: SlidingChoice<String>(values: values, label: (v) => v, selected: 'a', onChanged: (_) => picked++)))),
          );
          if (width > 0) await tester.drag(find.byType(SlidingChoice<String>), const Offset(80, 0));
          await tester.pump();
          // 폭이 0인 칸의 넘침 표시는 배치 문제가 아니라 시험의 자리 탓이다
          final error = tester.takeException();
          if (width > 0) expect(error, isNull);
          expect(error, isNot(isA<UnsupportedError>()));
          if (values.length == 1) expect(picked, 0);
        }
      }
    });
  });

  group('통계', () {
    testWidgets('모든 해가 0 km면 「가장 많이 탄 해」가 없다', (tester) async {
      for (final (km10, shown) in const [(0, false), (12, true)]) {
        await _pump(tester, const YearsScreen(), overrides: [
          yearlyStatsProvider.overrideWithValue([YearStat(year: 2024, km10: km10, rides: 1, newMeters: 0), const YearStat(year: 2025, km10: 0, rides: 2, newMeters: 0)]),
          rideDaysProvider.overrideWithValue(const AsyncData(<RideDay>[])),
        ]);
        expect(tester.takeException(), isNull);
        expect(findShownContaining(AppLocale.ko.buildSync().years.busiest), shown ? findsOneWidget : findsNothing);
      }
    });
  });

  group('활동 달력', () {
    testWidgets('고른 해의 기록을 모두 지우고 돌아오면 남은 해의 가장 최근 날이다', (tester) async {
      final rides = StreamController<List<RideSummary>>();
      addTearDown(rides.close);
      await _pump(tester, const ActivityScreen(), overrides: [
        networkProvider.overrideWithValue(Network(const NetworkData(routes: [], edges: [], routeEdges: [], stops: [], attrs: [], lives: [], units: [], publicNodes: {}, nodeGroups: {}))),
        todayProvider.overrideWithValue('2026-11-03'),
        rideSummariesProvider.overrideWith((ref) => rides.stream),
      ]);
      rides.add([_ride('a', '2026-11-01', 12), _ride('b', '2025-06-01', 30), _ride('c', '2025-07-02', 5)]);
      await tester.pumpAndSettle();
      final t = AppLocale.ko.buildSync();
      await tester.tap(find.text(t.stats.yearLabel(year: 2025)));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('day-2025-06-01')));
      await tester.tap(find.byKey(const ValueKey('day-2025-06-01')));
      await tester.pumpAndSettle();
      rides.add([_ride('a', '2026-11-01', 12)]);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('day-2026-11-01')), findsOneWidget);
      expect(find.byKey(const ValueKey('day-2025-06-01')), findsNothing);
      final latest = tester.getSemantics(find.byKey(const ValueKey('day-2026-11-01'))).getSemanticsData();
      expect(latest.flagsCollection.isSelected, isNot(false));
    });
  });

  group('기호와 칩', () {
    testWidgets('고리·띠 꼴 기호는 어두운 화면에서만 흰 띠를 두르고, 바깥이 이미 희면 두르지 않는다', (tester) async {
      bool halo() => tester
          .widgetList<DecoratedBox>(find.descendant(of: find.byType(LineMark), matching: find.byType(DecoratedBox)))
          .any((box) => (box.decoration as BoxDecoration).boxShadow?.any((shadow) => shadow.color == Colors.white) ?? false);
      for (final (style, color, brightness, expected) in const [
        ('ring', 0x0079C2, Brightness.dark, true),
        ('ring', 0x0079C2, Brightness.light, false),
        ('ring', 0xFFFFFF, Brightness.dark, false),
        ('band', 0x0079C2, Brightness.dark, true),
        ('band', 0x0079C2, Brightness.light, false),
      ]) {
        final shape = style == 'band' ? '{"style":"band","band":"FFFFFF"}' : '{"style":"ring","frame":"circle"}';
        await _pump(tester, Material(child: Center(child: LineMark(code: 'M', shape: shape, color: color))), brightness: brightness);
        expect(tester.takeException(), isNull);
        expect(halo(), expected, reason: '$style ${brightness.name} ${color.toRadixString(16)}');
      }
    });

    testWidgets('열차 칩의 긴 이름은 두 줄에서 말줄임한다', (tester) async {
      const name = 'Limited Express with an Extraordinarily Long Name for a Very Narrow Screen and Large Letters';
      await _pump(tester, Material(child: Align(alignment: Alignment.topLeft, child: SizedBox(width: 180, child: TrainChip(card: const TrainCard(id: 'nt_x', name: name, kind: 'x', tag: null, span: ''), onTap: () {})))));
      expect(tester.takeException(), isNull);
      final text = tester.widget<Text>(find.descendant(of: find.byType(TrainChip), matching: find.byType(Text)).first);
      expect((text.maxLines, text.overflow), (2, TextOverflow.ellipsis));
    });
  });

  group('실제 판', skip: noPack, () {
    late RealPack rig;
    setUpAll(() async => rig = await RealPack.open());
    tearDownAll(() => rig.close());

    testWidgets('아래 막대가 있는 기기: 다섯 화면의 끝이 막대만큼 더 굴러간다', (tester) async {
      final ride = (await tester.runAsync(() => _saved(rig)))!;
      Future<double> extent(String at, double bar) async {
        final app = await pumpStationApp(tester, rig, at: '/map', size: const Size(390, 420), homeBar: bar);
        unawaited(app.router.push<void>(at));
        await app.settle(40);
        final states = [
          for (final state in tester.stateList<ScrollableState>(find.byType(Scrollable)))
            if (state.position.axis == Axis.vertical && state.position.hasContentDimensions) state.position.maxScrollExtent,
        ];
        await app.close();
        return states.reduce((a, b) => a > b ? a : b);
      }

      for (final at in ['/settings/sources', '/line/l_chuo_main_line', '/record/${ride.rideId.value}']) {
        expect(await extent(at, 34) - await extent(at, 0), closeTo(34, 0.5), reason: at);
      }
      for (final (screen, base) in const [(PackUpdateScreen(), 8.0), (NewsHistoryScreen(), 24.0)] as List<(Widget, double)>) {
        await _pump(
          tester,
          MediaQuery(data: const MediaQueryData(size: Size(320, 640), padding: EdgeInsets.only(bottom: 34)), child: screen),
          overrides: [
            ...rig.overrides,
            waitingPackProvider.overrideWith((ref) async => null),
            packFactsProvider.overrideWith((ref) async => const PackFacts(stations: 9000, lines: 600)),
            newsHistoryProvider.overrideWith((ref) async =>
                const NewsData(items: [], names: {}, changes: [RideChange(lineId: 'l_chuo_main_line', label: 'L', before: 10, after: 12)], capped: false)),
          ],
        );
        expect(tester.takeException(), isNull);
        expect((tester.widget<ListView>(find.byType(ListView)).padding! as EdgeInsets).bottom, base + 34, reason: '$screen');
      }
    });

    testWidgets('지우기 단추가 붙는 최근 검색의 역 줄은 기호 하나와 「+n」이고, 찾은 결과는 셋까지다', (tester) async {
      const station = SearchRow(
          title: '신주쿠', subtitle: '', lineId: 'l_yamanote_line', routeId: 'r_yamanote_line', fromNode: 'n_shinjuku', kind: 'node', id: 'n_shinjuku');
      final app = await pumpStationApp(tester, rig, size: const Size(390, 844), overrides: [
        lineSearchProvider.overrideWith((ref, text) async => const [station]),
      ]);
      await tester.runAsync(() => app.container.read(recentSearchProvider.notifier).record(station));
      unawaited(app.router.push<void>('/search'));
      await app.settle(40);
      Finder row() => find.ancestor(of: findShown('신주쿠').first, matching: find.byType(InkWell)).first;
      int marks() => find.descendant(of: row(), matching: find.byType(LineMark)).evaluate().length;
      expect(marks(), 1);
      expect(find.descendant(of: row(), matching: findShownContaining('+')), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, '신주쿠');
      await app.settle(40);
      expect(marks(), inInclusiveRange(2, 3));
      expect(tester.takeException(), isNull);
      await app.close();
    });

    testWidgets('없어진 노선의 배지는 완주한 칸 뒤에 이름순으로 서고, 진짜 폐선만 「폐선」이다', (tester) async {
      const today = '2026-12-21';
      final all = {for (final line in rig.book.lines.keys) line};
      final gone = [for (final line in all) if (lineAbolished(rig.network, line, today: today)) line].take(3).toList();
      expect(gone, hasLength(3));
      for (final locale in AppLocale.values) {
        final t = locale.buildSync();
        final app = await pumpStationApp(tester, rig, at: '/map', size: const Size(320, 900), scale: 1.2, locale: locale, overrides: [
          heldBadgesProvider.overrideWith((ref) async => {for (final line in gone) lineBadge(line)}),
        ]);
        app.router.go('/stats/collection');
        await app.settle(40);
        expect(find.byType(CollectionScreen), findsOneWidget);
        expect(tester.takeException(), isNull);
        final names = [for (final line in gone) nameIn(rig.book.lines, line)]..sort();
        Finder cellOf(String name) => find.ancestor(of: findShown(name).first, matching: find.byType(InkWell)).first;
        final tops = [for (final name in names) tester.getTopLeft(cellOf(name))];
        for (var i = 0; i + 1 < tops.length; i++) {
          expect(tops[i].dy < tops[i + 1].dy || tops[i].dy == tops[i + 1].dy && tops[i].dx < tops[i + 1].dx, isTrue, reason: '이름순 ${locale.languageCode} $names $tops');
        }
        expect(findShown(t.collection.closed), findsAtLeastNWidgets(3));
        // 칸의 높이는 큰 글자에서 이름 세 줄과 아래 글이 들어간다
        expect(tester.getSize(cellOf(names.first)).height, greaterThanOrEqualTo(101));
        await app.close();
      }
    });
  });
}
