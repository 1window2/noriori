import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/widgets/text_rules.dart';
import 'package:noriori/features/data/ui/data_settings_screen.dart';
import 'package:noriori/features/data/ui/deleted_screen.dart';
import 'package:noriori/features/data/ui/news_screens.dart';
import 'package:noriori/features/record/controller/journey_controller.dart';
import 'package:noriori/features/record/controller/record_list_controller.dart';
import 'package:noriori/features/record/controller/service_session_controller.dart';
import 'package:noriori/features/record/controller/trip_controller.dart';
import 'package:noriori/features/record/ui/line_search_screen.dart';
import 'package:noriori/features/record/ui/record_list_screen.dart';
import 'package:noriori/features/record/ui/service_session_screen.dart';
import 'package:noriori/features/record/ui/trip_screens.dart';
import 'package:noriori/features/settings/ui/settings_screen.dart';
import 'package:noriori/features/stats/ui/activity_screen.dart';
import 'package:noriori/features/stats/ui/collection_screen.dart';
import 'package:noriori/features/stats/ui/remaining_screen.dart';
import 'package:noriori/features/stats/ui/stats_screen.dart';
import 'package:noriori/features/stats/ui/visits_screen.dart';
import 'package:noriori/features/stats/ui/years_screen.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import 'real_pack_rig.dart';
import 'whole_words.dart';

/// 실제 판의 긴 이름으로 기록·통계·데이터·설정 화면을 띄운다. 로마자 낱말, 수와 단위, 영어 날짜, 한국어 안내 글의 낱말 가운데서 줄이 바뀌지 않는다.
void main() {
  late RealPack rig;
  late String trip;
  final usual = RealPack.now;

  setUpAll(() async {
    await loadAppFont();
    if (noPack != null) return;
    rig = await RealPack.open();
    final container = rig.container();
    await container.read(deviceIdProvider.future);
    for (final (from, to, date) in const [('n_yokohama', 'n_omiya', '2026-05-02'), ('n_osaka', 'n_nara', '2025-12-18'), ('n_ueno', 'n_omiya', null)]) {
      final journey = planJourney(rig.network, from, to,
          date: date == null ? null : DateSpan.parse(date), today: '2026-12-21', via: const [], viaChange: const []) as Journey;
      RealPack.now += 60000;
      await container
          .read(journeyCommandsProvider)
          .save(journey, title: '묶음', date: date, alight: List.filled(journey.legs.length - 1, true));
    }
    final rides = await rig.session.records.allRides();
    final made = await container.read(tripCommandsProvider).make('Kansai weekend with a rather long name', [rides[0].rideId, rides[1].rideId]);
    trip = made.after.whereType<Trip>().single.tripId.value;
    await container.read(recordCommandsProvider).delete(rides.last.rideId);
    container.dispose();
  });
  tearDownAll(() async {
    RealPack.now = usual;
    if (noPack == null) await rig.close();
  });

  // 수집의 칸은 화면의 3분의 1이라 가장 좁다. 묶은 끝 두 낱말(「Yurakucho Line」)이 칸을 넘어 「L / ine」으로 끊기던 것 (345dp, 1.2배)
  for (final locale in AppLocale.values) {
    testWidgets('수집의 모든 노선 칸에서 낱말이 끊기지 않는다 (${locale.languageCode})', skip: noPack != null, (tester) async {
      LocaleSettings.setLocaleSync(locale);
      addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
      rig.book = (await tester.runAsync(() => PackReader(rig.session.db, languages: nameLanguages(locale)).nameBook()))!;
      // 모든 노선을 한 칸씩 탔다
      final hits = {for (final (i, unit) in rig.network.data.units.indexed) if (i.isEven) unit.n: null as String?};
      final broken = <String>{};
      for (final (width, scale) in const [(320.0, maxTextScale), (345.0, 1.0), (345.0, maxTextScale), (360.0, maxTextScale), (390.0, maxTextScale)]) {
        tester.view.physicalSize = Size(width, 30000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(TranslationProvider(
          child: ProviderScope(
            key: ValueKey((width, scale)),
            overrides: [...rig.overrides, initialLanguageProvider.overrideWithValue(locale), unitHitsProvider.overrideWith((ref) => Stream.value(hits))],
            child: MaterialApp(
              theme: appTheme(Brightness.light),
              locale: Locale(locale.languageCode),
              supportedLocales: AppLocaleUtils.supportedLocales,
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
              home: const CollectionScreen(),
            ),
          ),
        ));
        for (var i = 0; i < 6; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
          await tester.pump(const Duration(milliseconds: 40));
        }
        final all = paragraphs(tester).toList();
        expect(all.length, greaterThan(600), reason: '모든 노선의 칸이 그려졌다');
        for (final p in all) {
          if (brokenWord(p) case final word?) broken.add('$width×$scale: $word');
        }
        expect(tester.takeException(), isNull);
        if (locale == AppLocale.en && width == 345 && scale == maxTextScale) {
          final lines = {for (final p in all) p.text.toPlainText(): drawnLines(p)};
          expect(lines['Yamanote Line'], ['Yamanote', 'Line']);
          expect(lines['Tokyo Metro Yurakucho Line'], ['Tokyo Metro', 'Yurakucho', 'Line']);
        }
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      expect(broken, isEmpty);
    });
  }

  for (final locale in AppLocale.values) {
    for (final (width, scale) in const [(320.0, maxTextScale), (390.0, 1.0)]) {
      testWidgets('낱말 가운데서 끊긴 글이 없다 (${locale.languageCode}, $width×$scale)', skip: noPack != null, (tester) async {
        LocaleSettings.setLocaleSync(locale);
        addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
        tester.view.physicalSize = Size(width, 6000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        // 이름도 그 언어로 본다
        rig.book = (await tester.runAsync(() => PackReader(rig.session.db, languages: nameLanguages(locale)).nameBook()))!;
        final broken = <String>{};
        var seen = 0;

        Future<void> visit(String name, Widget screen, {Future<void> Function(ProviderContainer container)? before}) async {
          final container = ProviderContainer(overrides: [
            ...rig.overrides,
            initialLanguageProvider.overrideWithValue(locale),
            journeyWorkerProvider.overrideWith((ref) async => null),
          ]);
          if (before != null) await tester.runAsync(() => before(container));
          await tester.pumpWidget(TranslationProvider(
            child: UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                theme: appTheme(Brightness.light),
                locale: Locale(locale.languageCode),
                supportedLocales: AppLocaleUtils.supportedLocales,
                localizationsDelegates: GlobalMaterialLocalizations.delegates,
                builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
                home: screen,
              ),
            ),
          ));
          for (var i = 0; i < 20; i++) {
            await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
            await tester.pump(const Duration(milliseconds: 40));
          }
          for (final p in paragraphs(tester)) {
            seen++;
            if (brokenWord(p) ?? brokenNumber(p) case final word?) broken.add('$name: $word');
          }
          for (final e in find.byType(NoticeText).evaluate()) {
            final p = tester.renderObject<RenderParagraph>(find.descendant(of: find.byElementPredicate((x) => identical(x, e)), matching: find.byType(RichText)));
            if (brokenKoreanWord(p) case final word?) broken.add('$name: $word');
          }
          expect(tester.takeException(), isNull, reason: name);
          await tester.pumpWidget(const SizedBox());
          container.dispose();
          await tester.pump(const Duration(seconds: 1));
        }

        await visit('기록 목록', const Scaffold(body: RecordListScreen()));
        await visit('여정 목록', const Scaffold(body: TripListView()));
        await visit('여정', TripDetailScreen(tripId: trip));
        await visit('찾기', const LineSearchScreen());
        await visit('운행 계통', const ServiceSessionScreen(serviceId: 's_yamagata_line'),
            before: (container) => container.read(serviceSessionProvider.notifier).open('s_yamagata_line'));
        await visit('통계', const Scaffold(body: StatsScreen()));
        await visit('컬렉션', const CollectionScreen());
        await visit('남은 구간', const RemainingScreen());
        await visit('활동', const ActivityScreen());
        await visit('연도별', const YearsScreen());
        await visit('가 본 역', const VisitsScreen());
        await visit('설정', const Scaffold(body: SettingsScreen()));
        await visit('데이터', const DataSettingsScreen());
        await visit('삭제한 기록', const DeletedScreen());
        await visit('변경 내역', const NewsHistoryScreen());

        expect(broken, isEmpty);
        expect(seen, greaterThan(200), reason: '시험이 헛돌지 않는다');
      });
    }
  }
}
