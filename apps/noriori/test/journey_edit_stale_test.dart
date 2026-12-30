import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/features/record/controller/journey_controller.dart';
import 'package:noriori/features/record/controller/record_list_controller.dart';
import 'package:noriori/features/record/ui/journey_screen.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';

import 'real_pack_rig.dart';
import 'shown_text.dart';

/// 전체 수정을 연 사이 하위가 바뀌면(앞선 수정을 되돌림 등) 연 때의 값으로 덮어쓰지 않는다 (DESIGN §6.1 전체 수정).
void main() {
  late RealPack rig;
  setUpAll(() async => rig = await RealPack.open());
  tearDownAll(() => rig.close());

  /// 요코하마 → 오미야 묶음을 저장하고, 첫 하위에 메모를 단 변경과 묶음 열쇠를 준다.
  Future<(Journey, String, Change)> saved(ProviderContainer container) async {
    await container.read(deviceIdProvider.future);
    RealPack.now += 60000;
    final journey = planJourney(rig.network, 'n_yokohama', 'n_omiya',
        date: DateSpan.parse('2026-05-02'), today: '2026-12-21', via: const [], viaChange: const []) as Journey;
    final change = (await container
        .read(journeyCommandsProvider)
        .save(journey, title: '묶음', date: '2026-05-02', alight: List.filled(journey.legs.length - 1, true))).change;
    final first = change!.after.whereType<Ride>().first;
    RealPack.now += 60000;
    final noted = await rig.session.records.apply(Change(before: [first], after: [
      first.edited(
        dateInput: first.dateInput,
        times: null,
        trainName: null,
        carNo: null,
        note: '메모',
        fromAlighted: first.fromAlighted,
        toAlighted: first.toAlighted,
      ),
    ]));
    return (journey, first.journeyId!.value, noted);
  }

  Future<List<Object?>> values(String key) async => [
        for (final ride in (await rig.session.records.ridesInJourney(RideId(key))).toList()..sort(compareJourneyMembers))
          (ride.rideId, ride.note, ride.updatedAt, ride.fromAlighted, ride.toAlighted, ride.dateInput),
      ];

  test('연 뒤에 하위가 바뀌거나 지워지면 구조 보존도 재구성도 저장하지 않는다. 다시 열면 저장된다', skip: noPack, () async {
    final container = rig.container();
    addTearDown(container.dispose);
    final (journey, key, noted) = await saved(container);
    final commands = container.read(journeyCommandsProvider);
    Future<JourneyEditSeed> open() async {
      container.invalidate(journeyMembersProvider(key));
      final seed = await container.read(journeyEditSeedProvider(key).future);
      return seed!;
    }

    Future<JourneyEditOutcome> save(JourneyEditSeed seed, {required bool stored}) => commands.saveEdit(seed, journey,
        stored: stored, date: '2026-05-03', dateTouched: true, alight: List.filled(journey.legs.length - 1, false));

    final seed = await open();
    RealPack.now += 1000;
    await container.read(recordCommandsProvider).undo(noted);
    final undone = await values(key);
    for (final stored in [true, false]) {
      expect(await save(seed, stored: stored), isA<JourneyEditStale>());
    }
    expect(await values(key), undone, reason: '되돌린 값 그대로다');

    final again = await open();
    final gone = await container.read(recordCommandsProvider).delete(again.members.last.rideId);
    expect(await save(again, stored: true), isA<JourneyEditStale>());
    await container.read(recordCommandsProvider).undo(gone!);
    expect(await save(await open(), stored: true), isA<JourneyEditSaved>());
  });

  for (final locale in AppLocale.values) {
    testWidgets('화면은 저장하지 않은 까닭을 알리고 열린 채 남는다 (${locale.languageCode})', skip: noPack != null, (tester) async {
      LocaleSettings.setLocaleSync(locale);
      tester.view.physicalSize = const Size(320, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Future<void> settle([int times = 20]) async {
        for (var i = 0; i < times; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
          await tester.pump(const Duration(milliseconds: 40));
        }
      }

      final container = ProviderContainer(overrides: [...rig.overrides, journeyWorkerProvider.overrideWith((ref) async => null)]);
      final (_, key, noted) = (await tester.runAsync(() => saved(container)))!;
      await tester.pumpWidget(TranslationProvider(
        child: UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: appTheme(Brightness.light),
            locale: Locale(locale.languageCode),
            supportedLocales: AppLocaleUtils.supportedLocales,
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: JourneyEditScreen(journeyKey: key),
          ),
        ),
      ));
      await settle();
      await tester.ensureVisible(find.byType(Switch).first);
      await tester.tap(find.byType(Switch).first);
      await settle(5);
      RealPack.now += 1000;
      await tester.runAsync(() => container.read(recordCommandsProvider).undo(noted));
      final undone = await tester.runAsync(() => values(key));
      await tester.tap(find.byKey(const ValueKey('journey-edit-save')));
      await settle();
      expect(findShown(locale.buildSync().journey.editStale), findsOneWidget);
      expect(find.byType(JourneyScreen), findsOneWidget);
      expect(await tester.runAsync(() => values(key)), undone);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      // 날짜 타이머까지 거둔다
      container.dispose();
      await settle(5);
    });
  }
}
