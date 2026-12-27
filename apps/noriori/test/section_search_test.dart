import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/widgets/text_rules.dart';
import 'package:noriori/features/record/controller/journey_display.dart';
import 'package:noriori/features/record/controller/line_search_controller.dart';
import 'package:noriori/features/record/controller/recent_search_controller.dart';
import 'package:noriori/features/record/controller/record_list_controller.dart';
import 'package:noriori/features/record/controller/ride_query_controller.dart';
import 'package:noriori/features/record/ui/line_search_screen.dart';
import 'package:noriori/features/record/ui/record_edit_screen.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import 'shown_text.dart';

// 노선 한 구간의 애칭(구간 찾는 말, DESIGN §2.7 「운행 계통」)으로 찾기: 법적 노선이 나오고 둘째 줄이 그 구간이며, 애칭은 어디에도 보이지 않는다.
// 회사의 노선 목록이 한때 따로 한 항목으로 실은 말은 그 기간의 끝난 계통 줄에만 보이고, 노선 줄과 지금 다니는 계통 줄에는 보이지 않는다(docs/rules/service-name.md 2가).
// 앱 팩으로 돈다.
final _skip = File('assets/pack/manifest.json').existsSync() ? null : '팩이 없다';

final class _FileAssets implements PackAssets {
  @override
  Future<String> manifestText() => File('assets/pack/manifest.json').readAsString();

  @override
  Future<String?> signatureText() async => null;

  @override
  Future<Uint8List> fileBytes(String name) => File('assets/pack/$name').readAsBytes();
}

/// 찾은 말 → (제목, 둘째 줄) 언어별.
const _cases = <AppLocale, Map<String, List<(String, String)>>>{
  AppLocale.ko: {
    '사랑이 있는': [('요산선', 'JR 시코쿠 · 무카이바라–이요오즈')],
    '사랑': [('요산선', 'JR 시코쿠 · 무카이바라–이요오즈')],
    '愛ある': [('요산선', 'JR 시코쿠 · 무카이바라–이요오즈')],
    'Aiaru': [('요산선', 'JR 시코쿠 · 무카이바라–이요오즈')],
    '아이아루': [('요산선', 'JR 시코쿠 · 무카이바라–이요오즈')],
    '하나사키': [('네무로 본선', 'JR 홋카이도 · 쿠시로–네무로')],
    '에비노코겐선': [('히사츠선', 'JR 규슈 · 야츠시로–요시마츠'), ('킷토선', 'JR 규슈 · 요시마츠–미야코노죠')],
  },
  AppLocale.en: {
    '사랑이 있는': [('Yosan Line', 'JR Shikoku · Mukaibara–Iyo-Ōzu')],
    'Aiaru': [('Yosan Line', 'JR Shikoku · Mukaibara–Iyo-Ōzu')],
    'Hanasaki': [('Nemuro Main Line', 'JR Hokkaido · Kushiro–Nemuro')],
    'Ebino Kogen': [('Hisatsu Line', 'JR Kyushu · Yatsushiro–Yoshimatsu'), ('Kitto Line', 'JR Kyushu · Yoshimatsu–Miyakonojō')],
  },
  AppLocale.ja: {
    '愛ある': [('予讃線', 'JR四国 · 向井原–伊予大洲')],
    'あいある': [('予讃線', 'JR四国 · 向井原–伊予大洲')],
    '花咲': [('根室本線', 'JR北海道 · 釧路–根室')],
    'えびの高原線': [('肥薩線', 'JR九州 · 八代–吉松'), ('吉都線', 'JR九州 · 吉松–都城')],
  },
};

void main() {
  late AppSession session;
  late Network network;
  late Map<AppLocale, NameBook> books;
  late Set<String> nicknames;
  late Set<String> ended;

  setUpAll(() async {
    if (_skip != null) return;
    final outcome = await ColdStart(
      paths: StorePaths(Directory.systemTemp.createTempSync('section')),
      assets: _FileAssets(),
      appBuild: 16,
      connect: openDirect,
      interpreter: (db) async {
        network = Network(await NetworkReader(db).read());
        books = {for (final locale in AppLocale.values) locale: await PackReader(db, languages: nameLanguages(locale)).nameBook()};
        return RideInterpreter(network);
      },
      now: () => DateTime.now().millisecondsSinceEpoch,
    ).run();
    session = (outcome as StartReady).session;
    nicknames = {
      for (final row in await session.db.customSelect("SELECT text FROM names.alias WHERE entity_type = 'alias_section'").get()) row.read<String>('text'),
    };
    ended = {
      for (final row in await session.db.customSelect("SELECT id FROM master.service WHERE valid_to <> 'ongoing'").get()) row.read<String>('id'),
    };
  });

  ProviderContainer container(AppLocale locale) {
    LocaleSettings.setLocaleSync(locale);
    addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
    final made = ProviderContainer(overrides: [
      sessionProvider.overrideWithValue(session),
      networkProvider.overrideWithValue(network),
      nameBookProvider.overrideWithValue(books[locale]!),
      packReaderProvider.overrideWithValue(PackReader(session.db, languages: nameLanguages(locale))),
      editionProvider.overrideWithValue(session.pack.edition),
      todayProvider.overrideWithValue('2026-12-22'),
    ]);
    addTearDown(made.dispose);
    return made;
  }

  Future<List<SearchRow>> search(ProviderContainer made, String text) => made.read(lineSearchProvider(text).future);

  group('찾기 결과', () {
    for (final MapEntry(key: locale, value: cases) in _cases.entries) {
      for (final MapEntry(key: text, value: want) in cases.entries) {
        test('${locale.languageCode} 「$text」', () async {
          final rows = await search(container(locale), text);
          final lines = [for (final row in rows) if (row.kind == 'line') (row.title, row.subtitle)];
          expect(lines, want);
          expect([for (final row in rows) if (row.kind == 'line') (row.routeId, row.serviceId, row.fromNode)], everyElement((null, null, null)), reason: '노선 전체를 연다');
          for (final row in rows) {
            if (row.kind == 'service' && ended.contains(row.serviceId)) continue;
            for (final nickname in nicknames) {
              expect('${row.title} ${row.subtitle}', isNot(contains(nickname)));
            }
          }
        });
      }
    }

    test('하나사키: 이름이 하나사키로 시작하는 역이 노선보다 먼저', () async {
      final rows = await search(container(AppLocale.ko), '하나사키');
      expect(rows.first.kind, isNot('line'));
      expect(rows.first.title, startsWith('하나사키'));
    });

    test('노선 이름으로 찾으면 둘째 줄은 평소와 같다', () async {
      for (final (locale, text, title, subtitle) in [
        (AppLocale.ko, '요산선', '요산선', 'JR 시코쿠'),
        (AppLocale.en, 'Yosan', 'Yosan Line', 'JR Shikoku'),
        (AppLocale.ja, '予讃線', '予讃線', 'JR四国'),
        (AppLocale.ko, '네무로', '네무로 본선', 'JR 홋카이도'),
      ]) {
        final row = (await search(container(locale), text)).firstWhere((row) => row.kind == 'line');
        expect((row.title, row.subtitle), (title, subtitle), reason: text);
      }
    });

    test('키노쿠니선은 그대로 운행 계통이다', () async {
      final rows = await search(container(AppLocale.ko), '키노쿠니선');
      expect(rows.first.title, '키노쿠니선');
      expect(rows.first.serviceId, isNotNull);
      expect(rows.where((row) => row.kind == 'line' && row.lineId == 'l_kisei_main_line'), isEmpty);
    });
  }, skip: _skip);

  test('최근 검색: 애칭으로 찾아 연 노선은 평소의 노선 줄로 남는다', () async {
    final made = container(AppLocale.ko);
    final row = (await search(made, '사랑이 있는')).single;
    expect(row.subtitle, contains('무카이바라'));
    final recent = made.read(recentSearchProvider.notifier);
    await recent.loaded;
    final recording = recent.record(row);
    await recent.loaded;
    await Future<void>.delayed(Duration.zero);
    // 풀이가 끝나기 전에도, 끝난 뒤에도 구간이 보이지 않는다
    for (final item in made.read(recentSearchProvider)) {
      expect((item.row.title, item.row.subtitle), ('요산선', 'JR 시코쿠'));
    }
    await recording;
    final item = made.read(recentSearchProvider).first;
    expect((item.key.kind, item.key.id, item.row.title, item.row.subtitle), ('line', 'l_yosan_line', '요산선', 'JR 시코쿠'));
    recent.clearAll();
  }, skip: _skip);

  test('역 줄 기호: 시모나다의 요산선 줄은 S, 마츠야마는 S가 없다', () async {
    final made = container(AppLocale.ko);
    Future<List<StationBadge>> badges(String node) async {
      final sub = made.listen(stationBadgesProvider((node: node, lineId: 'l_yosan_line', dim: false)), (_, _) {});
      addTearDown(sub.close);
      return made.read(stationBadgesProvider((node: node, lineId: 'l_yosan_line', dim: false)).future);
    }

    expect([for (final badge in await badges('n_shimonada')) (badge.code, badge.color)], [('S', 0x9BA7DC)]);
    expect([for (final badge in await badges('n_matsuyama')) badge.code], isNot(contains('S')));
  }, skip: _skip);

  test('역 줄 기호: 역을 덮는 구간 기호는 노선의 것이든 계통의 것이든 모든 역에서 보인다', () async {
    final made = container(AppLocale.ko);
    final network = made.read(networkProvider);
    final day = made.read(todayProvider);
    final (marks, named) = await (made.read(routeMarksProvider.future), made.read(sameNamedProvider.future)).wait;
    final missing = <String>[];
    final sections = <String>{};
    final seen = <(String, String)>{};
    var pairs = 0;
    for (final route in network.routes.values) {
      for (final stop in network.stops(route.id)) {
        if (!stop.isStop || !network.stopsOn(route.id, stop.node, DateSpan.parse(day)) || !seen.add((route.lineId, network.groupOf(stop.node)))) continue;
        final nodes = network.stationNodes(stop.node);
        final want = [
          for (final owner in [route.lineId, ...stationServices(network, stop.node, route.lineId, day: DateSpan.parse(day), marks: marks, sameNamed: named)])
            for (final row in marks.sectionsAt(owner, nodes, day: day))
              if (row.hasMark) row,
        ];
        if (want.isEmpty) continue;
        final provider = stationBadgesProvider((node: stop.node, lineId: route.lineId, dim: false));
        final sub = made.listen(provider, (_, _) {});
        final badges = await made.read(provider.future);
        sub.close();
        for (final row in want) {
          pairs++;
          sections.add('${row.owner} ${row.routeId} ${row.fromNode} ${row.toNode}');
          if (!badges.any((badge) => row.emblem == null ? badge.code == row.code : badge.emblem?.id == row.emblem!.id)) {
            missing.add('${route.lineId} ${stop.node} ${row.owner} ${row.code}');
          }
        }
      }
    }
    expect(missing, isEmpty, reason: missing.take(20).join('\n'));
    // 고치기 전에는 안내 구간만 보아 52구간, 1,000쌍 남짓이 빠졌다. 표가 비어 헛도는 일이 없게 크기를 본다
    printOnFailure('${sections.length}구간 $pairs쌍');
    expect(sections.length, greaterThan(100));
    expect(pairs, greaterThan(1500));
  }, skip: _skip);

  Widget app(ProviderContainer made, AppLocale locale, Widget home) => UncontrolledProviderScope(
        container: made,
        child: TranslationProvider(
          child: MaterialApp.router(
            theme: appTheme(Brightness.light),
            locale: Locale(locale.languageCode),
            supportedLocales: AppLocaleUtils.supportedLocales,
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            routerConfig: GoRouter(routes: [GoRoute(path: '/', builder: (_, _) => home)]),
          ),
        ),
      );

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  for (final (locale, text, title, subtitle) in [
    (AppLocale.ko, '사랑이 있는', '요산선', 'JR 시코쿠 · 무카이바라–이요오즈'),
    (AppLocale.en, 'Aiaru', 'Yosan Line', 'JR Shikoku · Mukaibara–Iyo-Ōzu'),
    (AppLocale.ja, '愛ある', '予讃線', 'JR四国 · 向井原–伊予大洲'),
  ]) {
    testWidgets('기록의 노선 바꾸기 찾기도 애칭으로 법적 노선을 고른다 (${locale.languageCode})', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final picked = <SearchRow>[];
      await tester.pumpWidget(app(container(locale), locale, LineSearchScreen(onPick: picked.add)));
      await tester.enterText(find.byType(TextField), text);
      await settle(tester);
      expect(find.byWidgetPredicate((w) => w is NoWidowText && w.text == title), findsOneWidget);
      final second = find.byWidgetPredicate((w) => w is NamesText && w.text == subtitle);
      expect(second, findsOneWidget);
      await tester.tap(second);
      expect((picked.single.lineId, picked.single.serviceId), ('l_yosan_line', null));
      expect(tester.takeException(), isNull);
    }, skip: _skip != null);
  }

  group('뺀 운행 계통 ID가 든 옛 기록', () {
    RideLeg leg(int seq, String line, String route, String from, String to) => RideLeg(
        seq: seq, lineId: LineId(line), routeId: RouteId(route), fromNode: NodeId(from), toNode: NodeId(to), //
        lineLabel: '저장 이름', fromLabel: '가', toLabel: '나');
    Ride ride(String id, String service, List<RideLeg> legs) => Ride(
        rideId: RideId(id), legs: legs, datasetVersion: 'old', createdAt: 1, updatedAt: 1, deviceId: 'd', dateInput: '2024-05-05', serviceId: ServiceId(service));

    test('목록: 법적 노선 이름, 구간·거리·저장된 ID는 그대로. 애칭으로 찾으면 그 구간을 탄 기록만', () async {
      final made = container(AppLocale.ko);
      await session.records.apply(Change(before: const [], after: [
        ride('r_love', 's_ai_iyonada', [leg(0, 'l_yosan_line', 'r_yosan_line', 'n_mukaibara', 'n_iyo_ozu')]),
        ride('r_ebino', 's_ebino_kogen', [leg(0, 'l_hisatsu_line', 'r_hisatsu_line', 'n_hitoyoshi', 'n_yoshimatsu'), leg(1, 'l_kitto_line', 'r_kitto_line', 'n_yoshimatsu', 'n_miyakonojo')]),
        ride('r_east', 's_gone_long_ago', [leg(0, 'l_yosan_line', 'r_yosan_line', 'n_takamatsu_kotoku', 'n_matsuyama')]),
      ]));
      final sub = made.listen(rideSummariesProvider, (_, _) {});
      addTearDown(sub.close);
      final all = {for (final item in await made.read(rideSummariesProvider.future)) item.rideId.value: item};
      expect((all['r_love']!.serviceName, all['r_love']!.lineLabel, all['r_love']!.serviceId?.value), (null, '요산선', 's_ai_iyonada'));
      expect((all['r_ebino']!.serviceName, all['r_ebino']!.lineLabel), (null, '히사츠선'));
      expect(all['r_love']!.km10, isNotNull);
      final kept = await session.records.ride(const RideId('r_love'));
      expect((kept!.serviceId?.value, kept.legs.single.fromNode.value, kept.legs.single.toNode.value), ('s_ai_iyonada', 'n_mukaibara', 'n_iyo_ozu'));

      final indexSub = made.listen(rideSearchIndexProvider, (_, _) {});
      addTearDown(indexSub.close);
      final index = await made.read(rideSearchIndexProvider.future);
      List<String> found(String text) {
        final hits = RideTextHits(text, index);
        return [for (final id in ['r_love', 'r_ebino', 'r_east']) if (hits.matches(all[id]!, const RideFilter())) id];
      }

      expect(found('사랑이 있는'), ['r_love']);
      expect(found('에비노코겐선'), ['r_ebino']);
      expect(found('요산선'), ['r_love', 'r_east']);
    });

    testWidgets('수정 화면: 노선 이름만 적고 계통 ID·애칭은 보이지 않는다', (tester) async {
      tester.view.physicalSize = const Size(390, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final (item, want) in [
        (ride('r_love', 's_ai_iyonada', [leg(0, 'l_yosan_line', 'r_yosan_line', 'n_mukaibara', 'n_iyo_ozu')]), '요산선 · '),
        (ride('r_ebino', 's_ebino_kogen', [leg(0, 'l_hisatsu_line', 'r_hisatsu_line', 'n_hitoyoshi', 'n_yoshimatsu'), leg(1, 'l_kitto_line', 'r_kitto_line', 'n_yoshimatsu', 'n_miyakonojo')]), '히사츠선 → 킷토선'),
      ]) {
        final made = ProviderContainer(parent: container(AppLocale.ko), overrides: [rideProvider(item.rideId.value).overrideWith((ref) async => item)]);
        addTearDown(made.dispose);
        await tester.pumpWidget(app(made, AppLocale.ko, RecordEditScreen(rideId: item.rideId.value)));
        await settle(tester);
        expect(findShownContaining(want), findsWidgets, reason: item.rideId.value);
        expect(find.textContaining('s_'), findsNothing);
        for (final nickname in nicknames) {
          expect(find.textContaining(nickname), findsNothing);
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 10));
      }
    });
  }, skip: _skip);
}
