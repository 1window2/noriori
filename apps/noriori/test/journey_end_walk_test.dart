import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/features/record/controller/journey_controller.dart';
import 'package:noriori/features/record/controller/journey_display.dart';
import 'package:noriori/features/record/ui/journey_choice_tile.dart';
import 'package:noriori/features/record/ui/journey_detail.dart';
import 'package:noriori/features/record/ui/journey_screen.dart';
import 'package:noriori/features/record/ui/route_strip.dart';
import 'package:noriori/features/record/ui/walk_text.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import 'real_pack_rig.dart';

// 고른 출발역·도착역에서 걷기 (DESIGN §6.1 「끝에서 걷기」): 상세·후보 타일의 꼴과, 걸은 역이 기록에 남지 않는 것. 실제 판으로 돈다.

const _susukino = 'n_susukino_sapporo_city', _sapporoCity = 'n_sapporo_sapporo_city', _sapporo = 'n_sapporo';

void main() {
  late RealPack rig;
  setUpAll(() async {
    if (noPack != null) return;
    rig = await RealPack.open();
    // 폭은 앱의 글꼴로 재야 뜻이 있다
    final fonts = FontLoader('Pretendard');
    for (final weight in const ['Regular', 'Medium', 'Bold']) {
      fonts.addFont(File('assets/fonts/Pretendard-$weight.otf').readAsBytes().then((bytes) => ByteData.view(bytes.buffer)));
    }
    await fonts.load();
  });
  tearDownAll(() async {
    if (noPack == null) await rig.close();
  });

  Future<void> wait(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 200 && !done(); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
      await tester.pump(const Duration(milliseconds: 40));
    }
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// [from]→[to]의 한 번에 기록 화면. 이름은 [locale]의 것이다. 시험이 끝나기 전에 돌려준 것으로 닫는다(자정 시계가 남지 않게).
  Future<Future<void> Function()> open(WidgetTester tester, String from, String to, {AppLocale locale = AppLocale.ko, double width = 393, double scale = 1}) async {
    LocaleSettings.setLocaleSync(locale);
    addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
    tester.view.physicalSize = Size(width, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final reader = PackReader(rig.session.db, languages: [locale.languageCode, 'ja']);
    final (book, names) = (await tester.runAsync(() => (reader.nameBook(), reader.nodeNames([from, to])).wait))!;
    final container = ProviderContainer(overrides: [
      sessionProvider.overrideWithValue(rig.session),
      networkProvider.overrideWithValue(rig.network),
      editionProvider.overrideWithValue(rig.session.pack.edition),
      todayProvider.overrideWithValue('2026-12-21'),
      nowProvider.overrideWithValue(() => RealPack.now),
      nameBookProvider.overrideWithValue(book),
      packReaderProvider.overrideWithValue(reader),
      journeyWorkerProvider.overrideWith((ref) async => null),
    ]);
    await tester.pumpWidget(TranslationProvider(
      child: UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: appTheme(Brightness.light),
          locale: locale.flutterLocale,
          supportedLocales: AppLocaleUtils.supportedLocales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
            child: RepaintBoundary(key: const ValueKey('shot'), child: child),
          ),
          home: JourneyScreen(initialFrom: (node: from, name: names[from]!), initialTo: (node: to, name: names[to]!)),
        ),
      ),
    ));
    await wait(tester, () => find.byKey(const ValueKey('journey-figure-entry')).evaluate().isNotEmpty && find.byKey(const ValueKey('journey-counts')).evaluate().isNotEmpty);
    return () async {
      await tester.pumpWidget(const SizedBox());
      container.dispose();
      await tester.pump(const Duration(seconds: 1));
    };
  }

  Future<void> shot(WidgetTester tester, String name) async {
    final dir = Platform.environment['SHOTS'];
    if (dir == null) return;
    await tester.runAsync(() async {
      final image = await (tester.renderObject(find.byKey(const ValueKey('shot'))) as dynamic).toImage(pixelRatio: 1.5) as ui.Image;
      final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      File('$dir/$name.png').writeAsBytesSync(bytes.buffer.asUint8List());
    });
  }

  Future<void> openSheet(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('journey-figure-entry')));
    await wait(tester, () => find.byType(JourneyChoiceTile).evaluate().isNotEmpty);
  }

  for (final locale in AppLocale.values) {
    for (final (width, scale) in const [(393.0, 1.0), (320.0, maxTextScale)]) {
      testWidgets('걷는 끝은 구간이 아닌 줄이고 하차·승차는 탄 역에 남는다. 넘치지 않는다 (${locale.languageCode} ${width.toInt()}×$scale)', skip: noPack != null, (tester) async {
        for (final (from, to, entry) in const [(_susukino, _sapporo, false), (_sapporo, _susukino, true)]) {
          final close = await open(tester, from, to, locale: locale, width: width, scale: scale);
          expect(tester.takeException(), isNull);
          final t = locale.buildSync();
          final kind = t.transferKind.indirect;
          final asked = tester.widget<JourneyEndStationRow>(find.byType(JourneyEndStationRow));
          expect(asked.entry, entry);
          final band = find.byType(JourneyEndWalkBand);
          expect(find.descendant(of: band, matching: find.textContaining('$kind · ${t.journey.notRecorded}', findRichText: true)), findsOneWidget);
          expect(find.descendant(of: band, matching: find.byType(InkWell)), findsNothing);
          expect(find.descendant(of: band, matching: find.byType(Icon)), findsNothing);
          expect(find.byType(JourneyLegBand), findsOneWidget, reason: '구간은 탄 것 하나다');
          final rows = tester.widgetList<JourneyStationRow>(find.byType(JourneyStationRow)).toList();
          expect([for (final row in rows) (row.role, row.walked)], [(StationRole.board, entry), (StationRole.exit, !entry)]);
          expect(find.descendant(of: find.byType(JourneyStationRow), matching: find.text(t.journey.stopBoard)), findsOneWidget);
          expect(find.descendant(of: find.byType(JourneyStationRow), matching: find.text(t.journey.stopExit)), findsOneWidget);
          // 세로 차례: 출발은 고른 역 → 걷기 → 승차, 도착은 하차 → 걷기 → 고른 역
          final ys = [
            tester.getCenter(find.byType(JourneyStationRow).at(entry ? 0 : 1)).dy,
            tester.getCenter(band).dy,
            tester.getCenter(find.byType(JourneyEndStationRow)).dy,
          ];
          expect(entry ? ys.reversed.toList() : ys, [...ys]..sort());
          final rail = rows[entry ? 0 : 1].name.name;
          if (sameShownName(rail, asked.name.split(RegExp(r'\s?[(（]')).first)) expect(asked.name, matches(RegExp('[(（].+[)）]')), reason: '이름이 같으면 회사로 가른다');
          final counts = tester.widget<Text>(find.byKey(const ValueKey('journey-counts'))).data!;
          expect(counts, endsWith(entry ? t.journey.walkStart(kind: kind) : t.journey.walkEnd(kind: kind)));
          await shot(tester, 'detail-${locale.languageCode}-${width.toInt()}-$entry');
          await openSheet(tester);
          expect(tester.takeException(), isNull);
          await shot(tester, 'sheet-${locale.languageCode}-${width.toInt()}-$entry');
          await close();
        }
      });
    }
  }

  testWidgets('후보 타일: 띠는 탄 거리만 색이고 걷는 끝에 14dp 점선이 붙는다. 이름이 같아도 두 역을 다 적는다', skip: noPack != null, (tester) async {
    final close = await open(tester, _susukino, _sapporo);
    await openSheet(tester);
    final tile = find.byType(JourneyChoiceTile).first;
    final strip = tester.widget<RouteStrip>(find.descendant(of: tile, matching: find.byType(RouteStrip)));
    expect((strip.lead, strip.tail), (false, true));
    final dots = find.descendant(of: tile, matching: find.byWidgetPredicate((w) => w is CustomPaint && w.painter is StripWalkPainter));
    expect(tester.getSize(dots).width, 14);
    final bar = find.descendant(of: find.descendant(of: tile, matching: find.byType(RouteStrip)), matching: find.byType(Expanded));
    expect(tester.getTopLeft(dots).dx - tester.getBottomRight(bar).dx, 3);
    final choice = tester.widget<JourneyChoiceTile>(tile).choice;
    final title = endTitle(tester.element(tile), choice.ends.exit!, entry: false);
    expect((title.name, title.next, title.walk), ('삿포로', '삿포로(JR 홋카이도)', true));
    expect(find.descendant(of: tile, matching: find.textContaining('삿포로(JR 홋카이도)', findRichText: true)), findsOneWidget);
    expect(find.descendant(of: tile, matching: find.textContaining('도착 간접환승', findRichText: true)), findsOneWidget);
    expect(find.descendant(of: tile, matching: find.textContaining('4분', findRichText: true)), findsNothing, reason: '걷는 시간은 적지 않는다');
    // 걷지 않는 후보에는 점선이 없다
    final riding = tester.widgetList<JourneyChoiceTile>(find.byType(JourneyChoiceTile, skipOffstage: false)).firstWhere((w) => !w.choice.journey.walksEnds);
    expect(riding.choice.ends, noEndWalks);
    await close();
  });

  testWidgets('후보 타일: 가운데서 이름이 같은 역으로 걸으면 두 역을 회사로 갈라 다 적는다. 걷는 표시 뒤가 비지 않는다', skip: noPack != null, (tester) async {
    Finder chain(Finder tile) => find.descendant(of: find.descendant(of: tile, matching: find.byType(ChainView)), matching: find.byType(RichText));
    for (final (from, to, locale, shown) in const [
      (_susukino, _sapporo, AppLocale.ko, '신삿포로 \uFFFC 신삿포로(JR 홋카이도)'),
      (_susukino, _sapporo, AppLocale.en, 'Shin Sapporo \uFFFC Shin-Sapporo (JR Hokkaido)'),
      (_susukino, _sapporo, AppLocale.ja, '新さっぽろ \uFFFC 新札幌'),
    ]) {
      final close = await open(tester, from, to, locale: locale);
      await openSheet(tester);
      final tiles = find.byType(JourneyChoiceTile, skipOffstage: false);
      final texts = [for (final rich in tester.widgetList<RichText>(chain(tiles))) rich.text.toPlainText()];
      expect(texts.where((text) => text.startsWith(shown)), isNotEmpty, reason: '$texts');
      expect(texts.where((text) => RegExp('\uFFFC\\s*(›|\$)').hasMatch(text)), isEmpty, reason: '$texts');
      expect(tester.takeException(), isNull);
      await close();
    }
  });

  testWidgets('저장: 탄 구간만 남는다. 걸은 역(JR 삿포로)은 방문·거리·역 수·완주율 어디에도 없다. 왕복도 같다', skip: noPack != null, (tester) async {
    await tester.runAsync(() async {
      final session = rig.session;
      final day = DateSpan.parse('2026-12-21');
      final container = ProviderContainer(overrides: [...rig.overrides, journeyWorkerProvider.overrideWith((ref) async => null)]);
      addTearDown(container.dispose);
      final journey = planJourney(rig.network, _susukino, _sapporo, date: day, today: '2026-12-21') as Journey;
      expect(journey.exit?.nodeId, _sapporo);
      Future<Set<String>> column(String sql) async => {for (final row in await session.db.customSelect(sql).get()) row.read<String>('id')};
      Future<void> check({required int rides}) async {
        final saved = await session.db.customSelect('SELECT id FROM ride WHERE deleted_at IS NULL').get();
        expect(saved, hasLength(rides));
        final nodes = await column('SELECT DISTINCT node AS id FROM ride_node');
        expect(nodes, containsAll({_susukino, 'n_odori', _sapporoCity}));
        expect(nodes, isNot(contains(_sapporo)));
        final edges = await session.db.customSelect('SELECT DISTINCT edge AS n FROM ride_edge').get();
        expect({for (final row in edges) row.read<int>('n')}, {for (final part in journey.edges) for (final id in part) rig.network.edges[id]!.n});
        final km = await session.db.customSelect('SELECT SUM(km10) AS km FROM ride_cache').getSingle();
        expect(km.read<int>('km') * 100, journey.meters * rides);
        final ends = await column('SELECT to_node AS id FROM ride_leg UNION SELECT from_node AS id FROM ride_leg');
        expect(ends, {_susukino, _sapporoCity});
      }

      final commands = container.read(journeyCommandsProvider);
      final change = (await commands.save(journey, title: '여정', date: '2026-12-21', alight: const [])).change;
      await check(rides: 1);
      await container.read(journeyCommandsProvider).undo(change!);
      final back = planWayBack(rig.network, journey, date: '2026-12-21', alight: const []);
      expect((back.exact, back.journey.entry?.nodeId), (true, _sapporo));
      await commands.save(journey, title: '여정', date: '2026-12-21', alight: const [], back: back);
      await check(rides: 2);
    });
  });
}
