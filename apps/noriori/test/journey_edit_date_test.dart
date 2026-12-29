import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/features/record/controller/edit_route_rules.dart';
import 'package:noriori/features/record/controller/journey_controller.dart';
import 'package:noriori/features/record/controller/record_list_controller.dart';
import 'package:noriori/features/record/ui/journey_screen.dart';
import 'package:noriori/features/record/ui/session_date.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';

import 'real_pack_rig.dart';

/// 전체 수정에서 날짜를 고쳐 노선이 달라지면 알리고, 갈아탄 표시를 같은 역의 경계로 잇는다 (DESIGN §2.8 J·§6.1 전체 수정).
void main() {
  tearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));

  group('실제 판', () {
    late RealPack rig;
    setUpAll(() async => rig = await RealPack.open());
    tearDownAll(() => rig.close());

    /// 고료카쿠에서 갈아탄 기코나이 → 하코다테. 지금은 도난 이사리비 철도, 2016-03-25까지는 에사시선이다.
    Future<String> saved(ProviderContainer container, {bool alight = true}) async {
      await container.read(deviceIdProvider.future);
      RealPack.now += 60000;
      final journey = planJourneyDefault(rig.network, 'n_kikonai', 'n_hakodate', date: DateSpan.parse('2026-12-20'), today: '2026-12-21').preferred as Journey;
      final change = (await container.read(journeyCommandsProvider).save(journey, title: '묶음', date: '2026-12-20', alight: [alight])).change;
      return change!.after.whereType<Ride>().first.journeyId!.value;
    }

    Future<List<Ride>> rides(String key) async =>
        (await rig.session.records.ridesInJourney(RideId(key))).toList()..sort(compareJourneyMembers);

    for (final locale in AppLocale.values) {
      testWidgets('이관 전 날짜로 고치면 바뀐 노선을 알리고, 갈아탄 표시가 남아 그날 노선으로 저장된다 (${locale.languageCode})', skip: noPack != null, (tester) async {
        LocaleSettings.setLocaleSync(locale);
        tester.view.physicalSize = const Size(320, 1800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final t = locale.buildSync();
        Future<void> settle([int times = 20]) async {
          for (var i = 0; i < times; i++) {
            await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
            await tester.pump(const Duration(milliseconds: 40));
          }
        }

        final container = ProviderContainer(overrides: [...rig.overrides, journeyWorkerProvider.overrideWith((ref) async => null)]);
        Future<void> open(String key) async {
          await tester.pumpWidget(TranslationProvider(
            child: UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                theme: appTheme(Brightness.light),
                locale: Locale(locale.languageCode),
                supportedLocales: AppLocaleUtils.supportedLocales,
                localizationsDelegates: GlobalMaterialLocalizations.delegates,
                builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.2)), child: child!),
                home: Builder(
                  builder: (context) => Scaffold(
                    body: TextButton(
                      onPressed: () => Navigator.push<void>(context, MaterialPageRoute(builder: (_) => JourneyEditScreen(journeyKey: key))),
                      child: const Text('open'),
                    ),
                  ),
                ),
              ),
            ),
          ));
          await tester.pump();
          await tester.tap(find.text('open'));
          await settle();
        }

        Future<void> dateTo(String date) async {
          await tester.tap(find.text(t.session.dateTitle));
          await settle(10);
          await tester.enterText(find.descendant(of: find.byType(SessionDateDialog), matching: find.byType(TextField)), date);
          await tester.tap(find.widgetWithText(FilledButton, t.session.apply));
          await settle();
        }

        final key = (await tester.runAsync(() => saved(container)))!;
        await open(key);
        final change = find.byKey(const ValueKey('journey-boundary-0'));
        Switch mark() => tester.widget<Switch>(find.descendant(of: change, matching: find.byType(Switch)));
        expect(mark().value, isTrue);
        final names = [
          for (final date in ['2026-12-20', '2016-03-25']) rig.book.on(date).lines,
        ];
        final lines = t.journey.dateLines(from: names[0]['l_donan_isaribi_railway_line']!, to: names[1]['l_esashi_line']!);
        expect(find.text(lines), findsNothing);

        await dateTo('2016-03-25');
        expect(find.text(lines), findsOneWidget);
        expect(mark().value, isTrue, reason: '갈아탄 표시가 남는다');
        expect(find.textContaining(t.journey.dateTransferLost(stations: '').trim()), findsNothing);
        expect(find.byKey(const ValueKey('journey-edit-refused')), findsNothing);
        expect(tester.takeException(), isNull);

        // 처음 날짜로 돌아오면 달라진 것이 없다
        await dateTo('2026-12-20');
        expect(find.text(lines), findsNothing);
        expect(mark().value, isTrue);

        // 끈 표시도 이어진다
        await tester.tap(find.descendant(of: change, matching: find.byType(Switch)));
        await settle(5);
        await dateTo('2016-03-25');
        expect(mark().value, isFalse);
        await tester.tap(find.descendant(of: change, matching: find.byType(Switch)));
        await settle(5);
        expect(mark().value, isTrue);

        await tester.tap(find.byKey(const ValueKey('journey-edit-save')));
        await settle();
        final after = (await tester.runAsync(() => rides(key)))!;
        expect([for (final ride in after) (ride.dateInput, ride.legs.single.lineId.value, ride.legs.single.routeId.value)], [
          ('2016-03-25', 'l_esashi_line', 'r_esashi_line'),
          ('2016-03-25', 'l_hakodate_main_line', 'r_hakodate_main_line'),
        ]);
        expect((after[0].toAlighted, after[1].fromAlighted), (true, true));

        // 다시 열어도 표시가 남아 있고 알림은 없다
        await tester.pumpWidget(const SizedBox());
        container.invalidate(journeyMembersProvider(key));
        await open(key);
        expect(mark().value, isTrue);
        expect(find.text(lines), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        container.dispose();
        await settle(5);
      });
    }

    test('이관된 구간은 그날 달린 계통이 되고, 되돌아오면 처음 계통이다. 날짜를 모르거나 이관 날에 걸치면 그대로다', skip: noPack, () {
      final network = rig.network;
      RideLeg leg(String line, String route) => RideLeg(
            seq: 0,
            lineId: LineId(line),
            routeId: RouteId(route),
            fromNode: const NodeId('n_kikonai'),
            toNode: const NodeId('n_goryokaku'),
            lineLabel: '',
            fromLabel: '',
            toLabel: '',
          );
      final now = leg('l_donan_isaribi_railway_line', 'r_donan_isaribi_railway_line');
      String on(RideLeg leg, String? date) => legsOnDate(network, [leg], date).single.routeId.value;
      expect(on(now, '2016-03-25'), 'r_esashi_line');
      expect(on(now, '2016-03-26'), 'r_donan_isaribi_railway_line');
      expect(on(now, '2016-03-XX'), 'r_donan_isaribi_railway_line');
      expect(on(now, null), 'r_donan_isaribi_railway_line');
      final old = legsOnDate(network, [now], '2016-03-25').single;
      expect(old.lineId.value, 'l_esashi_line');
      expect(on(old, '2026-12-20'), 'r_donan_isaribi_railway_line');
    });
  });
}
