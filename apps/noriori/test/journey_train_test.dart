import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/features/record/controller/journey_controller.dart';
import 'package:noriori/features/record/controller/record_list_controller.dart';
import 'package:noriori/features/record/ui/journey_detail.dart';
import 'package:noriori/features/record/ui/journey_input_rows.dart';
import 'package:noriori/features/record/ui/journey_screen.dart';
import 'package:noriori/features/record/ui/session_date.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';

import 'real_pack_rig.dart';
import 'station_rig.dart';
import 'train_rig.dart';

/// 한 번에 기록의 애칭 열차 (DESIGN §6.1): 「열차」 줄, 구간의 열차, 전체 수정과 왕복에서 열차를 지키는 것. 실제 판으로 본다.
void main() {
  late RealPack rig;
  setUpAll(() async {
    if (noPack == null) rig = await RealPack.open();
  });
  tearDownAll(() async {
    if (noPack == null) await rig.close();
  });

  Finder trainRow() => keyed('journey-train-row');
  Finder option(String value) => keyed('service-option-$value');
  Finder optionOf(String name) => find.ancestor(of: find.descendant(of: find.byType(ServicePickSheet), matching: shown(name)), matching: find.byType(InkWell)).first;
  String? rowValue(WidgetTester tester) => tester.widget<JourneyTrainRow>(find.byType(JourneyTrainRow)).value;
  List<bool> switches(WidgetTester tester) => [for (final row in tester.widgetList<JourneyStationRow>(find.byType(JourneyStationRow, skipOffstage: false))) if (row.role == StationRole.boundary) row.value];
  List<String> bands(WidgetTester tester) => [for (final band in tester.widgetList<JourneyLegBand>(find.byType(JourneyLegBand, skipOffstage: false))) band.name];

  Future<void> tap(StationApp app, Finder target) async {
    await app.tester.ensureVisible(target);
    await app.settle(2);
    await app.tester.tap(target);
    await app.settle();
  }

  const tall = Size(390, 2400);

  /// 후보와 이름을 다 읽을 때까지 기다린다. 여러 시험이 함께 돌면 느리다.
  Future<void> until(StationApp app, bool Function() ready) async {
    for (var i = 0; i < 40 && !ready(); i++) {
      await app.settle(10);
    }
    expect(ready(), isTrue);
    await app.settle(10);
  }

  Future<void> save(StationApp app) async {
    await app.tester.tap(keyed('journey-save'));
    await app.settle();
  }

  /// 저장한 묶음 가운데 가장 늦은 것.
  Future<List<Ride>> last(StationApp app) async {
    final rides = await savedRides(app, rig);
    final key = rides.reduce((a, b) => a.createdAt >= b.createdAt ? a : b).journeyId;
    return rides.where((ride) => ride.journeyId == key).toList();
  }

  testWidgets('다른 경로의 열차: 저절로 붙지 않고, 고르면 그 경로로 옮기며 안쪽 환승이 꺼진다. 한 기록으로 저장된다', skip: noPack != null, (tester) async {
    RealPack.now += 60000;
    await openAt(tester, rig, '/journey?from=n_kyoto&to=n_kansai_airport', size: tall, (app) async {
      await until(app, () => trainRow().evaluate().isNotEmpty);
      expect(find.byType(JourneyScreen), findsOneWidget);
      expect(rowValue(tester), isNull);
      expect(shown('정하지 않음', exact: true), findsOneWidget);
      expect(bands(tester), contains('난카이 본선'));
      await tap(app, trainRow());
      expect(shown('다른 경로 · 99.7 km (+5.6) · 한와선, 간사이 공항선 경유'), findsOneWidget);
      await tap(app, optionOf('하루카'));
      await until(app, () => rowValue(tester) == '하루카');
      expect(bands(tester), List.filled(6, '하루카'));
      expect(switches(tester), everyElement(isFalse));
      expect(shown('기록 노선 한와선'), findsOneWidget);
      // 후보 끝에 더해지고 1번은 그대로다
      expect(shown('5/5'), findsOneWidget);
      await save(app);
      final rides = await last(app);
      expect(rides, hasLength(1));
      expect(rides.single.namedTrainId?.value, 'nt_haruka');
      expect(rides.single.legs, hasLength(6));
      expect(rides.single.transferNodes, isEmpty);
    });
  });

  testWidgets('열차를 고르면 켜 둔 환승이 꺼지고, 「정하지 않음」이면 켠 채로 돌아온다. 경로는 그대로다', skip: noPack != null, (tester) async {
    await openAt(tester, rig, '/journey?from=n_kyoto&to=n_kansai_airport', size: tall, (app) async {
      await until(app, () => trainRow().evaluate().isNotEmpty);
      await tap(app, trainRow());
      await tap(app, optionOf('하루카'));
      await tap(app, trainRow());
      await tap(app, option('none'));
      expect(rowValue(tester), isNull);
      final free = switches(tester);
      // 天王寺에서 내린 것으로 바꾼다
      final at = tester.widgetList<JourneyStationRow>(find.byType(JourneyStationRow)).where((row) => row.role == StationRole.boundary).toList().indexWhere((row) => row.name.name == '텐노지');
      await tap(app, find.descendant(of: keyed('journey-boundary-$at'), matching: find.byType(Switch)));
      expect(switches(tester)[at], isTrue);
      final set = switches(tester);
      expect(set, isNot(free));
      await tap(app, trainRow());
      expect(shown('지금 경로와 같음 · 99.7 km'), findsOneWidget);
      await tap(app, optionOf('하루카'));
      expect(switches(tester), everyElement(isFalse));
      await tap(app, trainRow());
      await tap(app, option('none'));
      expect(switches(tester), set);
      expect(bands(tester), contains('한와선'));
    });
  });

  testWidgets('한 번에 잇는 열차가 없으면 줄이 없고, 구간의 고르기 시트에서 그 구간을 통째로 달리는 열차를 고른다', skip: noPack != null, (tester) async {
    RealPack.now += 60000;
    await openAt(tester, rig, '/journey?from=n_tokyo&to=n_kansai_airport', size: tall, (app) async {
      await until(app, () => shown('이 구간의 열차').evaluate().isNotEmpty);
      expect(trainRow(), findsNothing);
      expect(bands(tester).first, '도카이도 신칸센');
      expect(shown('이 구간의 열차 · 3'), findsOneWidget);
      await tap(app, find.byWidgetPredicate((w) => switch (w.key) { ValueKey<String>(:final value) => value.startsWith('leg-service-'), _ => false }).first);
      await tap(app, optionOf('노조미'));
      expect(bands(tester).first, '노조미');
      expect(shown('기록 노선 도카이도 신칸센'), findsOneWidget);
      // 노조미가 서는 역만 센다
      expect(shown('552.6 km · 16개 역'), findsNothing);
      await save(app);
      final rides = await last(app);
      expect([for (final ride in rides) ride.namedTrainId?.value], ['nt_nozomi', null, null, null]);
      expect(rides.expand((ride) => ride.legs).map((leg) => leg.shownServiceId), everyElement(isNull));
    });
  });

  testWidgets('왕복이면 돌아오는 길도 같은 열차다', skip: noPack != null, (tester) async {
    RealPack.now += 60000;
    await openAt(tester, rig, '/journey?from=n_osaka&to=n_himeji', size: tall, (app) async {
      await until(app, () => trainRow().evaluate().isNotEmpty);
      await tap(app, trainRow());
      await tap(app, optionOf('하마카제'));
      expect(rowValue(tester), '하마카제');
      await tap(app, find.byType(JourneyRoundTripBox));
      await save(app);
      final rides = (await savedRides(app, rig)).where((ride) => ride.createdAt > RealPack.now - 30000).toList();
      expect([for (final ride in rides) ride.namedTrainId?.value], ['nt_hamakaze', 'nt_hamakaze']);
      expect({rides.first.legs.first.fromNode.value, rides.last.legs.first.fromNode.value}, {'n_osaka', 'n_himeji'});
    });
  });

  group('전체 수정', () {
    /// 노조미로 도쿄에서 신오사카까지, 이어서 [second]로 [to]까지 탄 묶음.
    Future<String> saved(StationApp app, {required String second, required String to, required String date}) async => (await app.tester.runAsync(() async {
          await app.container.read(deviceIdProvider.future);
          RealPack.now += 60000;
          final trains = NamedTrains.of(rig.network);
          final day = DateSpan.parse(date);
          final legs = [
            ...trains.resolve('nt_nozomi', 'n_tokyo', 'n_shin_osaka', date: day).initial!.legs,
            ...trains.resolve(second, 'n_shin_osaka', to, date: day).initial!.legs,
          ];
          final journey = storedJourney(rig.network, legs, date: date);
          final change = await app.container.read(journeyCommandsProvider).save(journey, title: '묶음', date: date, alight: [
            for (var i = 0; i + 1 < legs.length; i++) i == 0,
          ], trains: [
            for (var i = 0; i < legs.length; i++) i == 0 ? 'nt_nozomi' : second,
          ]);
          return change!.after.whereType<Ride>().first.journeyId!.value;
        }))!;

    Future<void> edit(WidgetTester tester, Future<void> Function(StationApp app, String key) body,
            {String second = 'nt_haruka', String to = 'n_kansai_airport', String date = '2026-12-20'}) =>
        openAt(tester, rig, '/map', (app) async {
          final key = await saved(app, second: second, to: to, date: date);
          unawaited(app.router.push<void>('/record/journey/$key'));
          await until(app, () => bands(tester).length > 1);
          await body(app, key);
        }, size: tall);

    Future<List<Ride>> members(StationApp app, String key) async => [
          for (final ride in await savedRides(app, rig))
            if (ride.journeyId?.value == key) ride,
        ];

    Future<void> dateTo(StationApp app, String date) async {
      await app.tester.tap(find.text(t.session.dateTitle));
      await app.settle(10);
      await app.tester.enterText(find.descendant(of: find.byType(SessionDateDialog), matching: find.byType(TextField)), date);
      await app.tester.tap(find.widgetWithText(FilledButton, t.session.apply));
      await app.settle(40);
    }

    testWidgets('날짜만 고치면 두 열차가 그대로 남는다', skip: noPack != null, (tester) async {
      await edit(tester, (app, key) async {
        expect(bands(tester).toSet(), {'노조미', '하루카'});
        final before = await members(app, key);
        expect(before, hasLength(2));
        await dateTo(app, '2026-05-05');
        expect(shown('열차 표시 해제'), findsNothing);
        await tap(app, keyed('journey-edit-save'));
        final after = await members(app, key);
        expect([for (final ride in after) (ride.rideId, ride.namedTrainId?.value, ride.dateInput, ride.legs.length)],
            [for (final ride in before) (ride.rideId, ride.namedTrainId?.value, '2026-05-05', ride.legs.length)]);
      });
    });

    testWidgets('그날 다니지 않은 열차는 저장 전에 알리고 뗀다. 나머지 열차는 남는다', skip: noPack != null, (tester) async {
      // 마호로바는 2025-03-15부터다
      await edit(tester, second: 'nt_mahoroba', to: 'n_nara', (app, key) async {
        await dateTo(app, '2025-03-15');
        expect(shown('열차 표시 해제'), findsNothing);
        await dateTo(app, '2025-01-15');
        expect(shown('마호로바 경로와 다름 · 열차 표시 해제'), findsOneWidget);
        await tap(app, keyed('journey-edit-save'));
        final after = await members(app, key);
        expect([for (final ride in after) (ride.namedTrainId?.value, ride.dateInput)], [('nt_nozomi', '2025-01-15'), (null, '2025-01-15')]);
      });
    });

    testWidgets('다른 경로를 고르면 그 경로도 달리는 열차는 남고, 벗어난 열차는 알리고 뗀다', skip: noPack != null, (tester) async {
      await edit(tester, (app, key) async {
        // 후보를 다 찾기 전에는 줄을 누를 수 없다
        await until(app, () => tester.widget<JourneyChoiceRow>(find.byType(JourneyChoiceRow)).onTap != null);
        await tap(app, keyed('journey-route-row'));
        await until(app, () => keyed('choice-tile-0').evaluate().isNotEmpty);
        await tap(app, keyed('choice-tile-0'));
        await until(app, () => shown('열차 표시 해제').evaluate().isNotEmpty);
        expect(shown('하루카 경로와 다름 · 열차 표시 해제'), findsOneWidget);
        expect(shown('노조미 경로와 다름'), findsNothing);
        await tap(app, keyed('journey-edit-save'));
        final after = await members(app, key);
        expect([for (final ride in after) ride.namedTrainId?.value], ['nt_nozomi', null, null, null]);
      });
    });

    testWidgets('열차가 서지 않는 역에서 내린 것으로 고치면 저장 전에 묻고, 취소하면 그대로다', skip: noPack != null, (tester) async {
      await edit(tester, (app, key) async {
        final before = await members(app, key);
        final rows = tester.widgetList<JourneyStationRow>(find.byType(JourneyStationRow, skipOffstage: false)).where((row) => row.role == StationRole.boundary).toList();
        final at = rows.indexWhere((row) => row.name.name == '신이마미야');
        expect(at, isNonNegative, reason: '${[for (final row in rows) row.name.name]}');
        await tap(app, find.descendant(of: keyed('journey-boundary-$at'), matching: find.byType(Switch)));
        await tap(app, keyed('journey-edit-save'));
        expect(find.byType(AlertDialog), findsOneWidget);
        expect(find.descendant(of: find.byType(AlertDialog), matching: shown('하루카 경로와 다름 · 열차 표시 해제')), findsOneWidget);
        await tap(app, find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextButton)).first);
        expect([for (final ride in await members(app, key)) (ride.rideId, ride.namedTrainId?.value, ride.updatedAt)],
            [for (final ride in before) (ride.rideId, ride.namedTrainId?.value, ride.updatedAt)]);
        await tap(app, keyed('journey-edit-save'));
        await tap(app, find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextButton)).last);
        final after = await members(app, key);
        expect(after.first.namedTrainId?.value, 'nt_nozomi');
        expect(after.skip(1).map((ride) => ride.namedTrainId), everyElement(isNull));
        expect(after.length, greaterThan(before.length));
      });
    });

    testWidgets('구간의 열차를 떼면 노선마다의 기록으로 나뉘고, 되돌리면 저장된 열차로 돌아온다', skip: noPack != null, (tester) async {
      await edit(tester, (app, key) async {
        final change = find.byWidgetPredicate((w) => switch (w.key) { ValueKey<String>(:final value) => value.startsWith('leg-service-') && value.endsWith('하루카'), _ => false });
        await tap(app, change.first);
        await tap(app, option('none'));
        expect(bands(tester), isNot(contains('하루카')));
        await tap(app, keyed('journey-edit-reset'));
        expect(bands(tester), contains('하루카'));
        await tap(app, change.first);
        await tap(app, option('none'));
        expect(shown('열차 표시 해제'), findsNothing);
        await tap(app, keyed('journey-edit-save'));
        final after = await members(app, key);
        expect(after.first.namedTrainId?.value, 'nt_nozomi');
        expect(after.skip(1).map((ride) => ride.namedTrainId), everyElement(isNull));
        expect(after.every((ride) => {for (final leg in ride.legs) leg.lineId}.length == 1), isTrue);
      });
    });
  });

  group('저장 명령 saveEdit', () {
    const date = '2026-12-20';

    /// 노조미로 도쿄에서 신오사카까지, 하루카로 간사이 공항까지. 첫 경계에서만 내린다.
    Future<(String, List<RideLeg>)> saved(ProviderContainer container, {required String? first, required String? second}) async {
      await container.read(deviceIdProvider.future);
      RealPack.now += 60000;
      final trains = NamedTrains.of(rig.network);
      final day = DateSpan.parse(date);
      final legs = [
        ...trains.resolve('nt_nozomi', 'n_tokyo', 'n_shin_osaka', date: day).initial!.legs,
        ...trains.resolve('nt_haruka', 'n_shin_osaka', 'n_kansai_airport', date: day).initial!.legs,
      ];
      final change = await container.read(journeyCommandsProvider).save(storedJourney(rig.network, legs, date: date),
          title: '묶음', date: date, alight: [for (var i = 0; i + 1 < legs.length; i++) i == 0], trains: [first, for (var i = 1; i < legs.length; i++) second]);
      return (change!.after.whereType<Ride>().first.journeyId!.value, legs);
    }

    Future<List<String?>> trainsOf(String key) async =>
        [for (final ride in (await rig.session.records.ridesInJourney(RideId(key))).toList()..sort(compareJourneyMembers)) ride.namedTrainId?.value];

    test('새로 내린 역에 열차가 서지 않으면 묻기 전에는 저장하지 않는다. 화면이 이미 알렸으면 묻지 않는다', skip: noPack, () async {
      for (final (station, stops) in const [('n_shin_imamiya', false), ('n_tennoji', true)]) {
        for (final announced in [false, true]) {
          final container = rig.container();
          addTearDown(container.dispose);
          final (key, legs) = await saved(container, first: 'nt_nozomi', second: 'nt_haruka');
          expect(await trainsOf(key), ['nt_nozomi', 'nt_haruka']);
          final seed = (await container.read(journeyEditSeedProvider(key).future))!;
          final at = legs.indexWhere((leg) => leg.toNode.value == station);
          expect(at, greaterThan(0), reason: station);
          Future<JourneyEditOutcome> save({bool confirmed = false}) => container.read(journeyCommandsProvider).saveEdit(seed, storedJourney(rig.network, legs, date: date),
              stored: true,
              date: date,
              dateTouched: false,
              alight: [for (var i = 0; i + 1 < legs.length; i++) i == 0 || i == at],
              trains: ['nt_nozomi', for (var i = 1; i < legs.length; i++) 'nt_haruka'],
              announced: {if (announced) 'nt_haruka'},
              confirmed: confirmed);
          final outcome = await save();
          if (stops) {
            expect(outcome, isA<JourneyEditSaved>());
            expect(await trainsOf(key), ['nt_nozomi', 'nt_haruka', 'nt_haruka']);
            continue;
          }
          if (!announced) {
            expect(outcome, isA<JourneyEditConfirm>().having((o) => o.released, 'released', ['nt_haruka']));
            expect(await trainsOf(key), ['nt_nozomi', 'nt_haruka'], reason: '묻는 동안에는 그대로다');
            expect(await save(confirmed: true), isA<JourneyEditSaved>());
          } else {
            expect(outcome, isA<JourneyEditSaved>());
          }
          expect((await trainsOf(key)).first, 'nt_nozomi');
          expect((await trainsOf(key)).skip(1), everyElement(isNull));
        }
      }
    });

    test('한 구간의 열차만 붙이고 뗀다. 직접 뗀 열차는 묻지 않는다', skip: noPack, () async {
      final container = rig.container();
      addTearDown(container.dispose);
      final (key, legs) = await saved(container, first: null, second: 'nt_haruka');
      expect(await trainsOf(key), [null, 'nt_haruka']);
      Future<JourneyEditOutcome> save(String? first) async {
        container.invalidate(journeyMembersProvider(key));
        final seed = (await container.read(journeyEditSeedProvider(key).future))!;
        RealPack.now += 1000;
        return container.read(journeyCommandsProvider).saveEdit(seed, storedJourney(rig.network, legs, date: date),
            stored: true, date: date, dateTouched: false, alight: [for (var i = 0; i + 1 < legs.length; i++) i == 0], trains: [first, for (var i = 1; i < legs.length; i++) 'nt_haruka']);
      }

      expect(await save('nt_nozomi'), isA<JourneyEditSaved>());
      expect(await trainsOf(key), ['nt_nozomi', 'nt_haruka']);
      expect(await save('nt_nozomi'), isA<JourneyEditUnchanged>());
      expect(await save(null), isA<JourneyEditSaved>());
      expect(await trainsOf(key), [null, 'nt_haruka']);
    });
  });
}
