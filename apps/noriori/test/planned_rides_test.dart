import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override, ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/theme/tokens.dart';
import 'package:noriori/app/widgets/text_rules.dart';
import 'package:noriori/features/map/map_style.dart';
import 'package:noriori/features/map/ui/map_legend_sheet.dart';
import 'package:noriori/features/record/controller/record_session_controller.dart';
import 'package:noriori/features/record/controller/ride_filter.dart';
import 'package:noriori/features/record/controller/trip_controller.dart';
import 'package:noriori/features/record/ui/planned_banner.dart';
import 'package:noriori/features/record/ui/ride_ticket.dart';
import 'package:noriori/features/record/ui/ride_tile.dart';
import 'package:noriori/features/record/ui/session_date.dart';
import 'package:noriori/features/record/ui/trip_screens.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import 'shown_text.dart';

// 「곧 탈 구간」(DESIGN §5.5): 앞날의 탑승 기록. 날짜만으로 예정을 정하고, 탄 기록의 집계·배지·활동에 새지 않으며,
// 그날 0시(JST)가 되면 저절로 탄 기록이 되고 한 번만 확인을 묻는다.

final _skip = File('assets/pack/manifest.json').existsSync() ? null : '팩이 없다';

final class _FileAssets implements PackAssets {
  @override
  Future<String> manifestText() => File('assets/pack/manifest.json').readAsString();

  @override
  Future<String?> signatureText() async => null;

  @override
  Future<Uint8List> fileBytes(String name) => File('assets/pack/$name').readAsBytes();
}

const _monorail = 'l_okinawa_urban_monorail_line';

/// 2026-12-20 10:00 JST. 예정을 적은 때.
final _savedAt = DateTime.utc(2026, 12, 20, 1).millisecondsSinceEpoch;

final class _Rig {
  _Rig(this.session, this.network);

  final AppSession session;
  final Network network;

  ProviderContainer container(String today) => ProviderContainer(
        overrides: [
          sessionProvider.overrideWithValue(session),
          networkProvider.overrideWithValue(network),
          editionProvider.overrideWithValue(session.pack.edition),
          todayProvider.overrideWithValue(today),
        ],
      );

  /// ゆいレール 전 구간. 한 기록으로 노선을 완주한다.
  Ride whole(String id, String? date, {int? at}) {
    final route = network.routesOfLine(_monorail).firstWhere((r) => network.routes[r]!.role == 'main');
    final shown = network.stops(route).where((s) => network.isShown(s.node)).toList();
    return Ride(
      rideId: RideId(id),
      legs: [
        RideLeg(
          seq: 0,
          lineId: const LineId(_monorail),
          routeId: RouteId(route),
          fromNode: NodeId(shown.first.node),
          toNode: NodeId(shown.last.node),
          lineLabel: '유이레일',
          fromLabel: '가',
          toLabel: '나',
        ),
      ],
      datasetVersion: session.pack.edition,
      createdAt: at ?? _savedAt,
      updatedAt: at ?? _savedAt,
      deviceId: 'd',
      dateInput: date,
    );
  }
}

Future<_Rig> _open() async {
  final dir = Directory.systemTemp.createTempSync('planned');
  Network? network;
  final outcome = await ColdStart(
    paths: StorePaths(dir),
    assets: _FileAssets(),
    appBuild: 17,
    connect: openDirect,
    interpreter: (db) async {
      network = Network(await NetworkReader(db).read());
      return RideInterpreter(network!);
    },
    // 저장 시각은 기록 저장소가 이 시계로 다시 찍는다. 벽시계면 탑승일이 지난 날부터 「예정으로 적은 기록」이 아니게 된다
    now: () => _savedAt,
  ).run();
  return _Rig((outcome as StartReady).session, network!);
}

/// [provider]의 값이 [ok]를 만족할 때까지 기다린다. 스트림·설정 읽기가 끝나야 판정이 선다.
Future<T> _until<T>(ProviderContainer container, ProviderListenable<AsyncValue<T>> provider, bool Function(T value) ok) async {
  final sub = container.listen(provider, (_, _) {}, fireImmediately: true);
  try {
    for (var i = 0; i < 200; i++) {
      final value = container.read(provider).value;
      if (value != null && ok(value)) return value;
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    fail('$provider 이 기다린 값이 되지 않았다: ${container.read(provider)}');
  } finally {
    sub.close();
  }
}

Future<Set<String>> _persisted(AppSession session) async {
  final raw = await SettingStore(session.db).read(badgeSetting);
  return raw == null ? {} : {...(jsonDecode(raw) as List<dynamic>).cast<String>()};
}

Future<void> _pump(WidgetTester tester, Widget home, {List<Override> overrides = const [], AppLocale locale = AppLocale.ko, double width = 360, double scale = 1}) async {
  LocaleSettings.setLocaleSync(locale);
  addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: TranslationProvider(
        child: MaterialApp(
          theme: appTheme(Brightness.light),
          locale: locale.flutterLocale,
          supportedLocales: AppLocaleUtils.supportedLocales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Scaffold(body: home),
        ),
      ),
    ),
  );
  await tester.pump();
}

const _sizes = [(width: 320.0, scale: 1.0), (width: 360.0, scale: maxTextScale)];

void main() {
  group('실제 판', () {
    late _Rig rig;
    setUpAll(() async {
      if (_skip == null) rig = await _open();
    });

    setUp(() async {
      if (_skip != null) return;
      // 시험마다 빈 기록과 빈 배지·확인 날짜에서 시작한다
      final live = [for (final ride in await rig.session.records.allRides()) if (!ride.isDeleted) ride];
      if (live.isNotEmpty) {
        await rig.session.records.apply(Change(before: live, after: [for (final ride in live) ride.withDeletedAt(1)]));
      }
      await SettingStore(rig.session.db).delete(badgeSetting);
      await SettingStore(rig.session.db).delete(plannedAckSetting);
    });

    test('설정 표의 배지를 읽을 수 없으면 없는 것으로 보고 다시 판정한다', skip: _skip, () async {
      for (final broken in const ['["line:a', '{"line:a":1}', '[1,2]', '']) {
        await SettingStore(rig.session.db).write(badgeSetting, broken);
        final container = rig.container('2026-12-21');
        addTearDown(container.dispose);
        expect(await _until(container, heldBadgesProvider, (_) => true), isEmpty, reason: broken);
      }
    });

    test('예정 기록은 활동·해·완주·배지에 들지 않고, 그날이 오면 탄 기록이 되지만 확인 전에는 배지를 굳히지 않는다', skip: _skip, () async {
      final badge = lineBadge(_monorail);
      await rig.session.records.apply(Change(before: const [], after: [rig.whole('plan', '2026-12-24')]));

      // 전날: 예정
      final before = rig.container('2026-12-21');
      addTearDown(before.dispose);
      final days = await _until(before, rideDaysProvider, (_) => true);
      expect(days.where((day) => day.date == '2026-12-24'), isEmpty, reason: '활동·해 화면은 앞날로 열리지 않는다');
      final hits = await _until(before, unitHitsProvider, (_) => true);
      expect(hits, isEmpty);
      final summary = await _until(before, plannedSummaryProvider, (s) => s.rides > 0);
      expect(summary.rides, 1);
      expect(summary.km10, greaterThan(0));
      expect((await _until(before, plannedEdgesProvider, (e) => e.isNotEmpty)), isNotEmpty);
      final held = await _until(before, heldBadgesProvider, (_) => true);
      expect(held, isNot(contains(badge)));
      expect(await _persisted(rig.session), isNot(contains(badge)));

      // 그날: 저절로 탄 기록. 지난 예정이라 묻고, 보이는 배지는 있어도 굳히지 않는다
      final day = rig.container('2026-12-24');
      addTearDown(day.dispose);
      expect((await _until(day, unitHitsProvider, (h) => h.isNotEmpty)), isNotEmpty);
      expect(await _until(day, rideDaysProvider, (d) => d.isNotEmpty), contains(predicate<RideDay>((d) => d.date == '2026-12-24')));
      expect(await _until(day, pendingGraduatedRidesProvider, (p) => p.isNotEmpty), [const RideId('plan')]);
      expect(await _until(day, heldBadgesProvider, (h) => h.contains(badge)), contains(badge));
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(await _persisted(rig.session), isNot(contains(badge)), reason: '확인 전에는 배지를 설정 표에 굳히지 않는다');

      // 「그대로 두기」: 확인한 날을 쓰고, 그때 굳힌다
      final sub = day.listen(heldBadgesProvider, (_, _) {});
      addTearDown(sub.close);
      await day.read(plannedAckProvider.notifier).acknowledge('2026-12-24');
      expect(await _until(day, pendingGraduatedRidesProvider, (p) => p.isEmpty), isEmpty);
      for (var i = 0; i < 100 && !(await _persisted(rig.session)).contains(badge); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(await _persisted(rig.session), contains(badge));
      expect(await SettingStore(rig.session.db).read(plannedAckSetting), '2026-12-24');
    });

    test('지난 예정을 확인하지 않고 지우면 그 기록으로 얻은 배지는 남지 않는다', skip: _skip, () async {
      final badge = lineBadge(_monorail);
      await rig.session.records.apply(Change(before: const [], after: [rig.whole('missed', '2026-12-24')]));
      final day = rig.container('2026-12-25');
      addTearDown(day.dispose);
      expect(await _until(day, heldBadgesProvider, (h) => h.contains(badge)), contains(badge));
      final ride = (await rig.session.records.ride(const RideId('missed')))!;
      await rig.session.records.apply(Change(before: [ride], after: [ride.withDeletedAt(_savedAt + 1)]));
      expect(await _until(day, heldBadgesProvider, (h) => !h.contains(badge)), isNot(contains(badge)));
      expect(await _persisted(rig.session), isNot(contains(badge)));
    });

    test('지도 점선: 탄 구간이 이기고, 해 보기·승차만 보기에서 숨고, 단독 보기는 그 노선만', skip: _skip, () async {
      await rig.session.records.apply(Change(before: const [], after: [rig.whole('plan', '2026-12-24')]));
      final c = rig.container('2026-12-21');
      addTearDown(c.dispose);
      final planned = await _until(c, plannedEdgesProvider, (e) => e.isNotEmpty);
      final lines = await _until(c, plannedEdgeLinesProvider, (l) => l.isNotEmpty);
      final one = planned.first;
      final paint = plannedPaint(rig.network, planned: planned, ridden: {one}, plannedLines: lines, today: '2026-12-21');
      expect({...paint.jr, ...paint.other}, planned.difference({one}));
      expect(paint.jr, isEmpty, reason: 'ゆいレール는 JR 외다');
      final hidden = plannedPaint(rig.network, planned: planned, ridden: const {}, plannedLines: lines, today: '2026-12-21', hidden: true);
      expect([...hidden.jr, ...hidden.other], isEmpty);
      final solo = plannedPaint(rig.network, planned: planned, ridden: const {}, plannedLines: lines, today: '2026-12-21', soloEdges: {one});
      expect([...solo.jr, ...solo.other], [one]);
      final other = plannedPaint(rig.network, planned: planned, ridden: const {}, plannedLines: lines, today: '2026-12-21', soloEdges: const {});
      expect([...other.jr, ...other.other], isEmpty);
    });
  });

  group('날짜 대화상자', () {
    Future<DateAnswer?> open(WidgetTester tester, {required bool future, AppLocale locale = AppLocale.ko, double width = 360, double scale = 1}) async {
      DateAnswer? answer;
      await _pump(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () async => answer = await showDialog<DateAnswer>(
              context: context,
              builder: (_) => SessionDateDialog(current: null, today: '2026-12-21', firstYear: 1950, allowFuture: future),
            ),
            child: const Text('열기'),
          ),
        ),
        locale: locale,
        width: width,
        scale: scale,
      );
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
      return answer;
    }

    for (final locale in AppLocale.values) {
      for (final size in _sizes) {
        testWidgets('앞날은 하루로 1년 뒤까지, 「예정」과 한 줄 안내 ($locale ${size.width}×${size.scale})', (tester) async {
          final t = locale.buildSync();
          await open(tester, future: true, locale: locale, width: size.width, scale: size.scale);
          final field = find.byType(TextField);
          expect(findShown(t.planned.exactDay), findsOneWidget);
          await tester.enterText(field, '2027-01');
          await tester.tap(find.widgetWithText(FilledButton, t.session.apply));
          await tester.pumpAndSettle();
          // 칸 아래의 오류와 한 줄 안내가 같은 글이다
          expect(findShown(t.planned.exactDay), findsNWidgets(2));
          await tester.enterText(field, '2027-12-22');
          await tester.tap(find.widgetWithText(FilledButton, t.session.apply));
          await tester.pumpAndSettle();
          expect(find.text(t.planned.tooFar), findsOneWidget);
          await tester.enterText(field, '2026-12-24');
          await tester.pump();
          expect(find.text(t.planned.badge), findsOneWidget);
          expect(findShown(t.planned.dateNote), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.tap(find.widgetWithText(FilledButton, t.session.apply));
          await tester.pumpAndSettle();
          expect(find.byType(SessionDateDialog), findsNothing);
        });
      }
    }

    testWidgets('역 방문은 앞날을 받지 않는다', (tester) async {
      final t = AppLocale.ko.buildSync();
      await open(tester, future: false);
      expect(findShown(t.planned.exactDay), findsNothing);
      await tester.enterText(find.byType(TextField), '2026-12-24');
      await tester.pump();
      expect(find.text(t.planned.badge), findsNothing);
      await tester.tap(find.widgetWithText(FilledButton, t.session.apply));
      await tester.pumpAndSettle();
      expect(find.text(t.session.dateBad), findsOneWidget);
      expect(find.byType(SessionDateDialog), findsOneWidget);
    });
  });

  group('기록 목록·여정·승차권', () {
    const planned = RideSummary(
      rideId: RideId('p'),
      status: ResolveStatus.ok,
      lineLabel: '야마노테선',
      fromLabel: '신주쿠',
      toLabel: '시부야',
      date: '2026-12-24',
      dateInput: '2026-12-24',
      km10: 34,
      fromAlighted: true,
      toAlighted: true,
    );
    const ridden = RideSummary(
      rideId: RideId('r'),
      status: ResolveStatus.ok,
      lineLabel: '야마노테선',
      fromLabel: '도쿄',
      toLabel: '간다',
      date: '2026-12-01',
      dateInput: '2026-12-01',
      km10: 13,
      fromAlighted: true,
      toAlighted: true,
    );
    final network = Network(
      const NetworkData(
        routes: [],
        edges: [],
        routeEdges: [],
        stops: [],
        attrs: [],
        lives: [],
        units: [],
        publicNodes: {},
        nodeGroups: {},
      ),
    );

    for (final locale in AppLocale.values) {
      for (final size in _sizes) {
        testWidgets('예정 기록 줄은 「예정 · D-n」과 빈 점 ($locale ${size.width}×${size.scale})', (tester) async {
          final t = locale.buildSync();
          await _pump(
            tester,
            const Column(children: [RideTile(ride: planned), RideTile(ride: ridden)]),
            overrides: [networkProvider.overrideWithValue(network), todayProvider.overrideWithValue('2026-12-21')],
            locale: locale,
            width: size.width,
            scale: size.scale,
          );
          expect(tester.takeException(), isNull);
          final label = '${t.planned.badge} · ${t.planned.daysLeft(n: 3)}';
          expect(find.textContaining(label, findRichText: true), findsOneWidget);
          final dots = [for (final dot in tester.widgetList<EndDot>(find.byType(EndDot))) dot.filled];
          expect(dots, [false, false, true, true], reason: '예정은 승하차여도 빈 점');
        });
      }
    }

    test('「예정」 거르기', () {
      RideQuery only({required bool ridden, required bool planned}) =>
          RideQuery(filter: RideFilter(ridden: ridden, planned: planned));
      Set<String> ids(RideQuery query) => {
            for (final ride in arrangeRides([planned, ridden], query, tonesOf: (_) => const {}, today: '2026-12-21').rides) ride.rideId.value,
          };
      expect(ids(const RideQuery()), {'p', 'r'});
      expect(ids(only(ridden: false, planned: true)), {'p'});
      expect(ids(only(ridden: true, planned: false)), {'r'});
      expect(const RideFilter(planned: false).narrows, isTrue);
      // 그날이 오면 탄 기록이다
      expect({
        for (final ride in arrangeRides([planned], only(ridden: true, planned: false), tonesOf: (_) => const {}, today: '2026-12-24').rides) ride.rideId.value,
      }, {'p'});
    });

    for (final locale in AppLocale.values) {
      testWidgets('여정은 「탄 km (+예정 km)」 ($locale)', (tester) async {
        final t = locale.buildSync();
        await _pump(
          tester,
          const TripListView(),
          overrides: [
            tripListProvider.overrideWith(
              (ref) => Stream.value(const [
                TripSummary(tripId: TripId('t'), title: '여행', rides: 3, km10: 120, plannedRides: 1, plannedKm10: 55),
                TripSummary(tripId: TripId('u'), title: '지난 여행', rides: 1, km10: 30),
              ]),
            ),
          ],
          locale: locale,
          width: 320,
          scale: maxTextScale,
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(findShownContaining(t.planned.tripKm(ridden: '12.0', planned: '5.5')), findsOneWidget);
        expect(findShownContaining(t.record.km(km: '3.0')), findsOneWidget);
      });
    }

    for (final locale in AppLocale.values) {
      testWidgets('「곧 탈 승차권」은 D-n과 타면 새 구간이고 완주율 막대·완주 도장이 없다 ($locale)', (tester) async {
        final t = locale.buildSync();
        const data = RideTicketData(
          lineName: '유이레일',
          fromName: '나하 공항',
          toName: '데다코우라니시',
          dateInput: '2026-12-24',
          meters: 17000,
          newMeters: 17000,
          daysLeft: 3,
        );
        expect(data.planned, isTrue);
        expect(data.completed, isFalse);
        await _pump(tester, RideTicket(data: data, onUndo: () {}), locale: locale, width: 320, scale: maxTextScale);
        expect(tester.takeException(), isNull);
        expect(find.text('${t.planned.ticket} · ${t.planned.daysLeft(n: 3)}'), findsOneWidget);
        expect(findShown(t.planned.newKm(km: '17.0')), findsOneWidget);
        expect(find.text(t.ticket.plannedStamp), findsOneWidget);
        expect(find.text(t.ticket.completeStamp), findsNothing);
      });
    }

    for (final locale in AppLocale.values) {
      testWidgets('지난 예정 띠: 있을 때만 보이고 「그대로 두기」가 확인한 날을 쓴다 ($locale)', (tester) async {
        final t = locale.buildSync();
        final acked = <String>[];
        await _pump(
          tester,
          const PlannedBanner(),
          overrides: [
            pendingGraduatedRidesProvider.overrideWith((ref) => Stream.value(const [RideId('a'), RideId('b')])),
            plannedAckProvider.overrideWith(() => _FakeAck(acked)),
            todayProvider.overrideWithValue('2026-12-24'),
          ],
          locale: locale,
          width: 320,
          scale: maxTextScale,
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.byWidgetPredicate((w) => w is NoWidowText && w.text == t.planned.bannerTitle(n: 2)), findsOneWidget);
        await tester.tap(find.text(t.planned.keep));
        expect(acked, ['2026-12-24']);
      });
    }

    testWidgets('지난 예정이 없으면 띠가 없다', (tester) async {
      await _pump(
        tester,
        const PlannedBanner(),
        overrides: [pendingGraduatedRidesProvider.overrideWith((ref) => Stream.value(const <RideId>[]))],
      );
      await tester.pump();
      expect(find.byType(NoWidowText), findsNothing);
    });
  });

  test('통계의 예정 한 줄: 영어는 건수의 단·복수를 가린다', () {
    expect(AppLocale.en.buildSync().planned.summary(n: 1, km: '12.3'), 'Upcoming: 1 ride · 12.3 km');
    expect(AppLocale.en.buildSync().planned.summary(n: 3, km: '45.6'), 'Upcoming: 3 rides · 45.6 km');
    expect(AppLocale.ko.buildSync().planned.summary(n: 3, km: '45.6'), '곧 탈 구간 3건 · 45.6 km');
    expect(AppLocale.ja.buildSync().planned.summary(n: 1, km: '12.3'), '乗車予定 1件 · 12.3 km');
  });

  group('지도 범례', () {
    // 앱을 켜고 통계 탭을 열기 전에 처음 누른 범례에도 「곧 탈 구간」이 있어야 한다. 누를 때 한 번 읽으면 아직 값이 없었다
    for (final (rides, shown) in [(2, true), (0, false)]) {
      testWidgets('예정 기록 $rides건이면 첫 누름부터 「곧 탈 구간」이 ${shown ? '있다' : '없다'}', (tester) async {
        await _pump(
          tester,
          const Align(alignment: Alignment.bottomLeft, child: MapLegendAnchor(visible: true, showClosed: false, heat: false)),
          overrides: [plannedSummaryProvider.overrideWith((ref) => Stream.value((rides: rides, km10: 123)))],
        );
        await tester.tap(find.byType(MapLegendButton));
        await tester.pumpAndSettle();
        expect(find.byType(MapLegend), findsOneWidget);
        expect(find.text(AppLocale.ko.buildSync().planned.legend), shown ? findsOneWidget : findsNothing);
      });
    }
  });

  group('지도 스타일', () {
    String style(AppTokens tokens) =>
        railStyle(tiles: '/x/rail.pmtiles', osmTiles: '/x/rail-osm.pmtiles', baseTiles: '/x/base.pmtiles', glyphs: '/x/glyph-{range}.pbf', tokens: tokens);

    test('곧 탈 구간 층은 미승 선 위·탄 선 아래이고 dasharray 없는 둥근 끝 흐린 실선이다', () {
      for (final tokens in [AppTokens.light, AppTokens.dark]) {
        final layers = ((jsonDecode(style(tokens)) as Map<String, Object?>)['layers']! as List<Object?>).cast<Map<String, Object?>>();
        final ids = [for (final layer in layers) layer['id']! as String];
        for (final suffix in ['', osmSuffix]) {
          int at(String id) => ids.indexOf('$id$suffix');
          for (final id in plannedLayers) {
            expect(at(id), greaterThan(at(railLayer)));
            expect(at(id), greaterThan(at(railSoloLayer)));
            expect(at(id), lessThan(at(riddenClosedLayer)));
            expect(at(id), lessThan(at(riddenOtherLayer)));
            expect(at(id), lessThan(at(riddenJrLayer)));
            final layer = layers[at(id)];
            final paint = layer['paint']! as Map<String, Object?>;
            expect(paint.containsKey('line-dasharray'), isFalse);
            expect((layer['layout']! as Map<String, Object?>)['line-cap'], 'round');
            expect((layer['layout']! as Map<String, Object?>)['line-join'], 'round');
            // 폐선 여부를 묻지 않는다
            expect(jsonEncode(layer['filter']), isNot(contains('closed')));
          }
          expect(at(plannedOtherLayer), lessThan(at(plannedJrLayer)));
          expect(at(plannedJrLayer), lessThan(ids.indexOf('$stationLayer$suffix')));
        }
        // 파일을 가로질러도 같다: rail-osm의 안 탄 선(폐선 점선 포함)이 rail의 곧 탈 선·탄 선을 덮지 않는다 (高島町–桜木町)
        const stack = [railClosedLayer, railLayer, railSoloLayer, plannedOtherLayer, plannedJrLayer, riddenClosedLayer, riddenOtherLayer, riddenJrLayer];
        expect(
          [for (final id in ids) if (stack.contains(id.replaceAll(osmSuffix, ''))) id],
          [for (final id in stack) for (final suffix in ['', osmSuffix]) '$id$suffix'],
        );
        final jr = layers.firstWhere((l) => l['id'] == plannedJrLayer)['paint']! as Map<String, Object?>;
        expect(jr['line-color'], '#${(tokens.mapLinePlannedJr.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}');
        final other = layers.firstWhere((l) => l['id'] == plannedOtherLayer)['paint']! as Map<String, Object?>;
        expect(other['line-color'], '#${(tokens.mapLinePlanned.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}');
      }
      expect(plannedWidths, [1.6, 2.0, 2.4, 3.4, 4.6]);
      expect(plannedFilter(const {}), ['==', ['get', 'n'], -1]);
      expect(jsonEncode(plannedFilter({12, 3})), contains('"3","12"'));
    });
  });
}

final class _FakeAck extends PlannedAck {
  _FakeAck(this.acked);

  final List<String> acked;

  @override
  String? build() => null;

  @override
  Future<void> acknowledge(String today) async {
    acked.add(today);
    state = today;
  }
}
