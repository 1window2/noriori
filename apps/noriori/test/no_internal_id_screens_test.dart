import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/features/data/ui/deleted_screen.dart';
import 'package:noriori/features/record/controller/journey_controller.dart';
import 'package:noriori/features/record/controller/line_search_controller.dart';
import 'package:noriori/features/record/controller/record_list_controller.dart';
import 'package:noriori/features/record/controller/record_session_controller.dart';
import 'package:noriori/features/record/controller/service_session_controller.dart';
import 'package:noriori/features/record/ui/journey_screen.dart';
import 'package:noriori/features/record/ui/line_detail_screen.dart';
import 'package:noriori/features/record/ui/record_edit_screen.dart';
import 'package:noriori/features/record/ui/record_list_screen.dart';
import 'package:noriori/features/record/ui/record_session_screen.dart';
import 'package:noriori/features/record/ui/record_split_screen.dart';
import 'package:noriori/features/record/ui/service_session_screen.dart';
import 'package:noriori/features/stats/ui/collection_screen.dart';
import 'package:noriori/features/stats/ui/remaining_screen.dart';
import 'package:noriori/features/stats/ui/stats_screen.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';

import 'real_pack_rig.dart';
import 'shown_id.dart';

/// 이름 행이 절반쯤 없는 판으로 화면을 띄운다. 이름이 없는 자리는 「이름 없음」이고 내부 ID는 어디에도 나오지 않는다 (DESIGN §9.1.0).
void main() {
  late RealPack rig;
  late Ride ride;
  late String journeyKey;
  final usual = RealPack.now;

  setUpAll(() async {
    if (noPack != null) return;
    rig = await RealPack.open();
    await rig.dropNames('length(entity_id) % 2 = 0');
    final container = rig.container();
    await container.read(deviceIdProvider.future);
    // 라벨도 이름이 없는 판에서 적힌다
    for (final (from, to, date) in const [('n_yokohama', 'n_omiya', '2026-05-02'), ('n_osaka', 'n_nara', '2026-05-03'), ('n_ueno', 'n_omiya', null)]) {
      final journey = planJourney(rig.network, from, to,
          date: date == null ? null : DateSpan.parse(date), today: '2026-12-21', via: const [], viaChange: const []) as Journey;
      RealPack.now += 60000;
      final change = (await container
          .read(journeyCommandsProvider)
          .save(journey, title: '묶음', date: date, alight: List.filled(journey.legs.length - 1, true))).change;
      final rides = change!.after.whereType<Ride>().toList();
      ride = rides.first;
      if (rides.length > 1) journeyKey = rides.first.journeyId!.value;
    }
    RealPack.now += 60000;
    final gone = (await rig.session.records.allRides()).last;
    await container.read(recordCommandsProvider).delete(gone.rideId);
    ride = (await rig.session.records.allRides()).firstWhere((one) => !one.isDeleted);
    container.dispose();
  });
  tearDownAll(() async {
    RealPack.now = usual;
    if (noPack == null) await rig.close();
  });

  test('이름이 없는 판에서 찾은 운행 계통의 두 끝은 이름 없음이다', skip: noPack, () async {
    LocaleSettings.setLocaleSync(AppLocale.ko);
    final container = rig.container();
    addTearDown(container.dispose);
    final sources = container.read(searchRowSourcesProvider);
    final hits = await sources.reader.searchHitsFor([for (final service in rig.network.data.services) ('service', service.id)]);
    final texts = [for (final row in await searchRowsFor(sources, hits)) ...[row.title, row.subtitle]];
    expect(texts.where((text) => text.contains('null')), isEmpty);
    expect(texts.where((text) => text.contains('–${t.common.unnamed}')), isNotEmpty, reason: '이름이 없는 끝 역을 실제로 지났다');
  });

  for (final locale in AppLocale.values) {
    testWidgets('이름이 없는 판의 화면에 내부 ID가 없다 (${locale.languageCode})', skip: noPack != null, (tester) async {
      LocaleSettings.setLocaleSync(locale);
      addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
      tester.view.physicalSize = const Size(390, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final found = <String>[];
      final unnamed = <String>{};

      Future<void> visit(String name, Widget screen, {Future<void> Function(ProviderContainer container)? before}) async {
        final container = ProviderContainer(overrides: [...rig.overrides, journeyWorkerProvider.overrideWith((ref) async => null)]);
        if (before != null) await tester.runAsync(() => before(container));
        await tester.pumpWidget(TranslationProvider(
          child: UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: appTheme(Brightness.light),
              locale: Locale(locale.languageCode),
              supportedLocales: AppLocaleUtils.supportedLocales,
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              home: screen,
            ),
          ),
        ));
        // 읽는 동안의 화면도 본다
        for (var i = 0; i < 25; i++) {
          if (shownId(tester) case final id?) found.add('$name: $id');
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
          await tester.pump(const Duration(milliseconds: 40));
        }
        if (missingName(tester) == t.common.unnamed) unnamed.add(name);
        expect(tester.takeException(), isNull, reason: name);
        await tester.pumpWidget(const SizedBox());
        container.dispose();
        await tester.pump(const Duration(seconds: 1));
      }

      await visit('기록 목록', const Scaffold(body: RecordListScreen()));
      await visit('기록 수정', RecordEditScreen(rideId: ride.rideId.value));
      await visit('기록 나누기', RecordSplitScreen(ride: ride));
      await visit('한 번에 기록',
          const JourneyScreen(initialFrom: (node: 'n_yokohama', name: '가'), initialTo: (node: 'n_omiya', name: '나')));
      await visit('전체 수정', JourneyEditScreen(journeyKey: journeyKey));
      await visit('노선 상세', LineDetailScreen(lineId: ride.legs.first.lineId.value));
      await visit('역 선택', const RecordSessionScreen(),
          before: (container) => container.read(recordSessionProvider.notifier).open(lineId: ride.legs.first.lineId.value));
      await visit('운행 계통', const ServiceSessionScreen(serviceId: 's_keihin_tohoku'),
          before: (container) => container.read(serviceSessionProvider.notifier).open('s_keihin_tohoku'));
      await visit('휴지통', const DeletedScreen());
      await visit('통계', const Scaffold(body: StatsScreen()));
      await visit('컬렉션', const CollectionScreen());
      await visit('남은 구간', const RemainingScreen());

      expect(found.toSet(), isEmpty);
      // 시험이 헛돌지 않는다: 이름이 없는 자리를 실제로 지났다
      expect(unnamed, containsAll(['기록 목록', '한 번에 기록', '전체 수정', '노선 상세', '역 선택', '운행 계통', '남은 구간']));
    });
  }
}
