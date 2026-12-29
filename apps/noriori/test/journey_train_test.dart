import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/widgets/text_rules.dart' show spoken;
import 'package:noriori/features/record/controller/journey_controller.dart';
import 'package:noriori/features/record/controller/journey_display.dart';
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

  testWidgets('주소의 날짜가 해나 기준일 전이어도 출발·도착의 이름은 화면 본문과 같은 날의 것이다', skip: noPack != null, (tester) async {
    // アリーナ前는 2016-03-01까지 市民会館前, 2025-12-01까지 函館アリーナ前였다. 범위 날짜는 그 끝 날, 기준일 전의 날은 날짜 모름(지금 이름)이다
    for (final (date, name) in const [
      ('2016-XX-XX', '하코다테아레나마에'),
      ('2016-02-XX', '시민카이칸마에'),
      ('201X-XX-XX', '하코다테아레나마에'),
      ('200X-XX-XX', '시민카이칸마에'),
      ('2025-XX-XX', '아레나마에'),
      ('1945-XX-XX', '아레나마에'),
      ('1945-08-15', '아레나마에'),
      ('', '아레나마에'),
    ]) {
      await openAt(tester, rig, '/journey?from=n_hakodate_arena_mae&date=$date', (app) async {
        await until(app, () => find.byType(JourneyScreen).evaluate().isNotEmpty);
        expect(tester.widget<JourneyScreen>(find.byType(JourneyScreen)).initialFrom, (node: 'n_hakodate_arena_mae', name: name), reason: date);
      });
    }
  });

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

  test('저장할 때 열차가 떨어지는 왕복: 떨어질 열차를 떼고 본 돌아오는 길은 그대로 저장되고, 떼지 않고 본 길은 오류가 아니라 결과로 알린다', () async {
    final container = rig.container();
    addTearDown(container.dispose);
    await container.read(deviceIdProvider.future);
    const day = '2026-12-20';
    // 하루카가 서지 않는 新今宮에서 내린 길
    final journey = planJourney(rig.network, 'n_kyoto', 'n_kansai_airport', date: DateSpan.parse(day), today: '2026-12-21', via: const ['n_tennoji']) as Journey;
    final trains = List<String?>.filled(journey.legs.length, 'nt_haruka');
    var dropped = 0;
    for (var at = 0; at + 1 < journey.legs.length; at++) {
      final alight = [for (var i = 0; i + 1 < journey.legs.length; i++) i == at];
      final kept = keptTrains(rig.network, journey, alight, services: const [], trains: trains, date: day);
      if (kept.every((train) => train != null)) continue;
      final back = planWayBack(rig.network, journey, date: day, alight: alight, trains: kept);
      // 그 역에 한 방향만 서면(福島) 돌아올 수 없고 화면이 왕복을 막는다
      if (!back.exact) continue;
      dropped++;
      RealPack.now += 60000;
      final outcome = await container.read(journeyCommandsProvider).save(journey, title: '왕복', date: day, alight: alight, trains: trains, back: back);
      expect(outcome, isA<JourneySaved>(), reason: journey.legs[at].to);
      final raw = planWayBack(rig.network, journey, date: day, alight: alight, trains: trains);
      expect(await container.read(journeyCommandsProvider).save(journey, title: '왕복', date: day, alight: alight, trains: trains, back: raw), isA<JourneySaveOutcome>());
    }
    expect(dropped, greaterThan(0));
  }, skip: noPack);

  testWidgets('왕복 거리는 두 길의 합이다: 시라사기는 내려갈 때 新垂井, 올라올 때 垂井를 지난다', skip: noPack != null, (tester) async {
    RealPack.now += 60000;
    await openAt(tester, rig, '/journey?from=n_nagoya&to=n_maibara', size: tall, (app) async {
      await until(app, () => trainRow().evaluate().isNotEmpty);
      await tap(app, trainRow());
      await tap(app, optionOf('시라사기'));
      expect(rowValue(tester), '시라사기');
      await tap(app, find.byType(JourneyRoundTripBox));
      await until(app, () => keyed('journey-round-trip-km').evaluate().isNotEmpty);
      final told = spoken(tester.widget<Text>(keyed('journey-round-trip-km')).data!);
      await save(app);
      final rides = (await savedRides(app, rig)).where((ride) => ride.createdAt > RealPack.now - 30000).toList();
      final interpreter = RideInterpreter(rig.network);
      final km = [for (final ride in rides) interpreter.ride(ride).km10!];
      expect(km, hasLength(2));
      expect(told, contains(kmLabel((km[0] + km[1]) * 100)));
    });
  });

  /// 탑승일을 [date]로 고친다.
  Future<void> dateTo(StationApp app, String date) async {
    await app.tester.tap(find.text(t.session.dateTitle));
    await app.settle(10);
    await app.tester.enterText(find.descendant(of: find.byType(SessionDateDialog), matching: find.byType(TextField)), date);
    await app.tester.tap(find.widgetWithText(FilledButton, t.session.apply));
    await app.settle(40);
  }

  /// 경계 역의 이름 → 「내려서 환승」.
  Map<String, bool> transfers(WidgetTester tester) => {
        for (final row in tester.widgetList<JourneyStationRow>(find.byType(JourneyStationRow, skipOffstage: false)))
          if (row.role == StationRole.boundary) row.name.name: row.value,
      };

  Future<void> toggle(StationApp app, String station) async {
    final at = transfers(app.tester).keys.toList().indexOf(station);
    expect(at, isNonNegative, reason: station);
    await tap(app, find.descendant(of: keyed('journey-boundary-$at'), matching: find.byType(Switch)));
  }

  Future<void> chooseTile(StationApp app, int index) async {
    await tap(app, keyed('journey-route-row'));
    await until(app, () => keyed('choice-tile-$index').evaluate().isNotEmpty);
    await tap(app, keyed('choice-tile-$index'));
  }

  List<LegMarkSource> sources(WidgetTester tester) =>
      [for (final band in tester.widgetList<JourneyLegBand>(find.byType(JourneyLegBand, skipOffstage: false))) band.mark.source];

  testWidgets('다른 경로의 열차를 고른 뒤 날짜를 고쳐도 열차와 그 경로, 열차 안에서 켠 환승이 남는다', skip: noPack != null, (tester) async {
    RealPack.now += 60000;
    await openAt(tester, rig, '/journey?from=n_kyoto&to=n_kansai_airport', size: tall, (app) async {
      await until(app, () => trainRow().evaluate().isNotEmpty);
      await tap(app, trainRow());
      await tap(app, optionOf('하루카'));
      await until(app, () => rowValue(tester) == '하루카');
      await toggle(app, '텐노지');
      await dateTo(app, '2026-05-05');
      await until(app, () => trainRow().evaluate().isNotEmpty && rowValue(tester) == '하루카');
      expect(bands(tester), List.filled(6, '하루카'));
      expect([for (final MapEntry(:key, :value) in transfers(tester).entries) if (value) key], ['텐노지']);
      expect(keyed('journey-train-lost'), findsNothing);
      await save(app);
      final rides = await last(app);
      expect([for (final ride in rides) (ride.namedTrainId?.value, ride.dateInput)], List.filled(2, ('nt_haruka', '2026-05-05')));
    });
  });

  testWidgets('고친 날에 다니지 않은 열차는 떼고 알리며 환승과 계통을 돌려준다. 다니는 날로 다시 고치면 도로 붙는다', skip: noPack != null, (tester) async {
    RealPack.now += 60000;
    // 하루카는 1994-09-04부터다. 칸사이 공항선은 그해 6월에 열렸다
    await openAt(tester, rig, '/journey?from=n_kyoto&to=n_kansai_airport', size: tall, (app) async {
      await until(app, () => trainRow().evaluate().isNotEmpty);
      await tap(app, trainRow());
      await tap(app, optionOf('하루카'));
      await until(app, () => rowValue(tester) == '하루카');
      final ridden = bands(tester).length;
      await dateTo(app, '1994-09-03');
      await until(app, () => keyed('journey-train-lost').evaluate().isNotEmpty);
      expect(find.descendant(of: keyed('journey-train-lost'), matching: shown('하루카 경로와 다름 · 열차 표시 해제')), findsOneWidget);
      expect(bands(tester), isNot(contains('하루카')));
      expect(tester.widget<FilledButton>(keyed('journey-save')).onPressed, isNotNull);
      await dateTo(app, '2026-05-05');
      await until(app, () => bands(tester).contains('하루카'));
      expect(bands(tester), List.filled(ridden, '하루카'));
      expect(keyed('journey-train-lost'), findsNothing);
      await dateTo(app, '1994-09-03');
      await until(app, () => keyed('journey-train-lost').evaluate().isNotEmpty);
      await save(app);
      expect([for (final ride in await last(app)) ride.namedTrainId], everyElement(isNull));
    });
  });

  testWidgets('첫 운행일 전의 열차는 고를 수 있는 열차에 없고, 첫 운행일에는 있다', skip: noPack != null, (tester) async {
    await openAt(tester, rig, '/journey?from=n_kyoto&to=n_kansai_airport', size: tall, (app) async {
      await until(app, () => trainRow().evaluate().isNotEmpty);
      // 하루카는 1994-09-04부터다. 칸사이 공항선은 그해 6월에 열렸다
      await dateTo(app, '1994-09-04');
      await until(app, () => trainRow().evaluate().isNotEmpty);
      await tap(app, trainRow());
      expect(find.descendant(of: find.byType(ServicePickSheet), matching: shown('하루카')), findsWidgets);
      await tap(app, option('none'));
      await dateTo(app, '1994-09-03');
      await until(app, () => bands(tester).isNotEmpty);
      if (trainRow().evaluate().isNotEmpty) await tap(app, trainRow());
      expect(shown('하루카'), findsNothing);
    });
  });

  testWidgets('같은 경로가 남는 날짜로 고쳐 열차가 떨어지면 켜 둔 환승과 고른 계통이 돌아온다', skip: noPack != null, (tester) async {
    // GRAN 텐쿠는 2026-04-24부터다. 텐가차야~고쿠라쿠바시의 1번 경로는 그 앞날에도 같다
    await openAt(tester, rig, '/journey?from=n_tengachaya_nankai&to=n_gokurakubashi', size: tall, (app) async {
      await until(app, () => trainRow().evaluate().isNotEmpty);
      final leg = find.byWidgetPredicate((w) => switch (w.key) { ValueKey<String>(:final value) => value.startsWith('leg-service-'), _ => false });
      final station = transfers(tester).keys.single;
      await tap(app, leg.first);
      await tap(app, optionOf('난카이 고야선'));
      await toggle(app, station);
      final set = (transfers(tester), sources(tester), bands(tester));
      expect(set.$1, {station: true});
      expect(set.$2, contains(LegMarkSource.picked));
      await tap(app, trainRow());
      await tap(app, optionOf('GRAN 텐쿠'));
      expect(transfers(tester), {station: false});
      await dateTo(app, '2026-04-01');
      await until(app, () => keyed('journey-train-lost').evaluate().isNotEmpty);
      expect((transfers(tester), sources(tester), bands(tester)).toString(), set.toString());
    });
  });

  testWidgets('열차가 끈 환승은 그 후보에만 듣는다. 같은 경계를 지나는 다른 후보의 값은 그대로다', skip: noPack != null, (tester) async {
    await openAt(tester, rig, '/journey?from=n_kyoto&to=n_kansai_airport', size: tall, (app) async {
      await until(app, () => trainRow().evaluate().isNotEmpty);
      final first = transfers(tester);
      expect(first['신오사카'], isFalse);
      await toggle(app, '신오사카');
      expect(transfers(tester)['신오사카'], isTrue);
      await tap(app, trainRow());
      await tap(app, optionOf('하루카'));
      await until(app, () => rowValue(tester) == '하루카');
      expect(transfers(tester).values, everyElement(isFalse));
      await chooseTile(app, 0);
      expect(bands(tester), isNot(contains('하루카')));
      expect(transfers(tester), {...first, '신오사카': true});
    });
  });

  testWidgets('구간의 고르기에서 「정하지 않음」을 고르면 열차를 달기 전에 고른 계통이 되살아나지 않는다', skip: noPack != null, (tester) async {
    await openAt(tester, rig, '/journey?from=n_osaka&to=n_himeji', size: tall, (app) async {
      await until(app, () => trainRow().evaluate().isNotEmpty);
      final leg = find.byWidgetPredicate((w) => switch (w.key) { ValueKey<String>(:final value) => value.startsWith('leg-service-'), _ => false });
      final resting = sources(tester);
      await tap(app, leg.first);
      await tap(app, optionOf('JR 고베선'));
      expect(sources(tester), contains(LegMarkSource.picked));
      final picked = sources(tester);
      await tap(app, trainRow());
      await tap(app, optionOf('하마카제'));
      // 「열차」 줄의 「정하지 않음」은 고르기 전으로 돌린다
      await tap(app, trainRow());
      await tap(app, option('none'));
      expect(sources(tester), picked);
      await tap(app, trainRow());
      await tap(app, optionOf('하마카제'));
      await tap(app, leg.first);
      await tap(app, option('none'));
      expect(bands(tester), isNot(contains('하마카제')));
      expect(sources(tester), resting);
    });
  });

  testWidgets('다른 경로의 열차를 더하지 못하면 알리고 고른 것을 그대로 둔다', skip: noPack != null, (tester) async {
    // 후보를 다 찾은 뒤에는 새 경로의 표시를 읽지 못한다
    var broken = false;
    final ends = endWalksProvider.overrideWith((ref, journey) async => broken ? throw StateError('읽지 못함') : noEndWalks);
    await openAt(tester, rig, '/journey?from=n_kyoto&to=n_kansai_airport', size: tall, overrides: [ends], (app) async {
      await until(app, () => trainRow().evaluate().isNotEmpty);
      // 열차 줄은 후보를 다 찾기 전에도 뜬다. 느린 기기에서 찾는 중에 고장 내면 알림이 제때 뜨지 않는다
      await until(app, () => tester.widget<JourneyChoiceRow>(find.byType(JourneyChoiceRow)).count != null);
      final before = bands(tester);
      broken = true;
      await tap(app, trainRow());
      await tap(app, optionOf('하루카'));
      expect(shown('열차 경로 추가 실패'), findsOneWidget);
      expect(bands(tester), before);
      expect(rowValue(tester), isNull);
    });
  });

  testWidgets('열차로 탄 구간을 펼치면 서는 역은 고리와 보통 글자, 지나는 역은 점과 흐린 글자다. 역 수는 서는 역만이다', skip: noPack != null, (tester) async {
    await openAt(tester, rig, '/journey?from=n_osaka&to=n_himeji', size: tall, (app) async {
      await until(app, () => trainRow().evaluate().isNotEmpty);
      await tap(app, trainRow());
      await tap(app, optionOf('하마카제'));
      JourneyLegBand band(int i) => tester.widgetList<JourneyLegBand>(find.byType(JourneyLegBand, skipOffstage: false)).elementAt(i);
      expect([for (final stop in band(0).stops) if (!stop.skipped) stop.name], ['산노미야']);
      expect(band(0).stopCount, 2, reason: '산노미야와 고베');
      await tap(app, find.byWidgetPredicate((w) => switch (w.key) { ValueKey<String>(:final value) => value.startsWith('leg-stops-'), _ => false }).first);
      final tokens = tester.element(find.byType(JourneyStopRow).first).tokens;
      Color? colorOf(String name) => tester
          .widget<Text>(find.descendant(of: find.byWidgetPredicate((w) => w is JourneyStopRow && w.name == name), matching: find.byType(Text)))
          .style
          ?.color;
      expect(colorOf('산노미야'), tokens.text);
      expect(colorOf('아시야'), tokens.textMuted);
      final passed = find.byWidgetPredicate((w) => w is JourneyStopRow && w.name == '아시야');
      expect(tester.getSize(passed).height, inInclusiveRange(24, 27));
      final handle = tester.ensureSemantics();
      await app.settle(2);
      expect(find.bySemanticsLabel(RegExp('^아시야 통과\$', multiLine: true)), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('이 구간 14역 통과')), findsOneWidget);
      handle.dispose();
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
          final change = (await app.container.read(journeyCommandsProvider).save(journey, title: '묶음', date: date, alight: [
            for (var i = 0; i + 1 < legs.length; i++) i == 0,
          ], trains: [
            for (var i = 0; i < legs.length; i++) i == 0 ? 'nt_nozomi' : second,
          ])).change;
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
      // 하루카는 1994-09-04부터다
      await edit(tester, (app, key) async {
        await dateTo(app, '1994-09-04');
        expect(shown('열차 표시 해제'), findsNothing);
        await dateTo(app, '1994-09-03');
        expect(shown('하루카 경로와 다름 · 열차 표시 해제'), findsOneWidget);
        await tap(app, keyed('journey-edit-save'));
        final after = await members(app, key);
        expect([for (final ride in after) (ride.namedTrainId?.value, ride.dateInput)], [('nt_nozomi', '1994-09-03'), (null, '1994-09-03')]);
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

    testWidgets('열차가 서지 않는 역은 통과라고만 적고 내린 것으로 고칠 수 없다. 서는 역은 고칠 수 있다', skip: noPack != null, (tester) async {
      await edit(tester, (app, key) async {
        final before = await members(app, key);
        final rows = tester.widgetList<JourneyStationRow>(find.byType(JourneyStationRow, skipOffstage: false)).where((row) => row.role == StationRole.boundary).toList();
        final at = rows.indexWhere((row) => row.name.name == '신이마미야');
        expect(at, isNonNegative, reason: '${[for (final row in rows) row.name.name]}');
        Finder toggle(int at) => find.descendant(of: keyed('journey-boundary-$at'), matching: find.byType(Switch));
        expect(toggle(at), findsNothing);
        expect(find.descendant(of: keyed('journey-boundary-$at'), matching: shown('통과')), findsOneWidget);
        // 텐노지에는 서므로 내려서 다시 탄 것으로 고치면 하루카 기록 둘이 된다
        final stop = rows.indexWhere((row) => row.name.name == '텐노지');
        await tap(app, toggle(stop));
        await tap(app, keyed('journey-edit-save'));
        expect(find.byType(AlertDialog), findsNothing);
        final after = await members(app, key);
        expect([for (final ride in after) ride.namedTrainId?.value], ['nt_nozomi', 'nt_haruka', 'nt_haruka']);
        expect(before, hasLength(2));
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
      final change = (await container.read(journeyCommandsProvider).save(storedJourney(rig.network, legs, date: date),
          title: '묶음', date: date, alight: [for (var i = 0; i + 1 < legs.length; i++) i == 0], trains: [first, for (var i = 1; i < legs.length; i++) second])).change;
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

    test('새로 저장할 때도 열차가 서지 않는 역에서 내린 구간에는 열차를 적지 않는다', skip: noPack, () async {
      final trains = NamedTrains.of(rig.network);
      final legs = trains.resolve('nt_haruka', 'n_shin_osaka', 'n_kansai_airport', date: DateSpan.parse(date)).initial!.legs;
      for (final (station, kept) in const [('n_shin_imamiya', false), ('n_tennoji', true)]) {
        final container = rig.container();
        addTearDown(container.dispose);
        await container.read(deviceIdProvider.future);
        RealPack.now += 60000;
        final change = (await container.read(journeyCommandsProvider).save(storedJourney(rig.network, legs, date: date),
            title: '묶음', date: date, alight: [for (var i = 0; i + 1 < legs.length; i++) legs[i].toNode.value == station], trains: List.filled(legs.length, 'nt_haruka'))).change;
        final rides = change!.after.whereType<Ride>().toList();
        expect(rides.any((ride) => ride.legs.last.toNode.value == station && ride.toAlighted), isTrue, reason: station);
        expect({for (final ride in rides) ride.namedTrainId?.value}, {kept ? 'nt_haruka' : null}, reason: station);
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

    test('뒤 구간에만 열차를 달아 다시 나눠도 손대지 않은 앞 기록의 환승한 역이 남는다', skip: noPack, () async {
      final container = rig.container();
      addTearDown(container.dispose);
      final (key, legs) = await saved(container, first: null, second: null);
      final before = (await rig.session.records.ridesInJourney(RideId(key))).toList()..sort(compareJourneyMembers);
      expect(before.length, greaterThan(2));
      // 도쿄~신오사카 안쪽의 나고야에서 환승했다. 구간의 끝이 아니라 화면에는 스위치가 없다
      final ride = before.first;
      await rig.session.records.apply(Change(before: [
        ride,
      ], after: [
        ride.edited(
          dateInput: ride.dateInput,
          times: ride.times,
          trainName: ride.trainName,
          carNo: ride.carNo,
          note: ride.note,
          fromAlighted: ride.fromAlighted,
          toAlighted: ride.toAlighted,
          transferNodes: const [NodeId('n_nagoya')],
        ),
      ]));
      final seed = (await container.read(journeyEditSeedProvider(key).future))!;
      expect(seed.members.first.transferNodes.single.value, 'n_nagoya');
      final outcome = await container.read(journeyCommandsProvider).saveEdit(seed, storedJourney(rig.network, legs, date: date),
          stored: true,
          date: date,
          dateTouched: false,
          alight: [for (var i = 0; i + 1 < legs.length; i++) i == 0],
          trains: [null, for (var i = 1; i < legs.length; i++) 'nt_haruka'],
          confirmed: true);
      expect(outcome, isA<JourneyEditSaved>());
      expect(await trainsOf(key), [null, 'nt_haruka']);
      final after = (await rig.session.records.ridesInJourney(RideId(key))).toList()..sort(compareJourneyMembers);
      expect([for (final node in after.first.transferNodes) node.value], ['n_nagoya']);
      expect(after.last.transferNodes, isEmpty);
    });

    test('이미 환승한 역이 있는 기록에 열차를 달고 그 역에서 내린 채면 두 기록으로 나눈다', skip: noPack, () async {
      final container = rig.container();
      addTearDown(container.dispose);
      await container.read(deviceIdProvider.future);
      RealPack.now += 60000;
      final found = NamedTrains.of(rig.network).resolve('nt_hamakaze', 'n_osaka', 'n_himeji', date: DateSpan.parse(date)).initial!.legs;
      RideLeg part(RideLeg leg, String from, String to) => RideLeg(
          seq: 0, lineId: leg.lineId, routeId: leg.routeId, fromNode: NodeId(from), toNode: NodeId(to), direction: leg.direction, lineLabel: '', fromLabel: '', toLabel: '');
      final legs = [found.first, part(found.last, found.last.fromNode.value, 'n_akashi'), part(found.last, 'n_akashi', 'n_himeji')];
      final journey = storedJourney(rig.network, legs, date: date);
      final change = (await container.read(journeyCommandsProvider).save(journey, title: '묶음', date: date, alight: [true, true])).change;
      final made = change!.after.whereType<Ride>().toList();
      expect([for (final ride in made) [for (final node in ride.transferNodes) node.value]], [<String>[], ['n_akashi']]);
      final key = made.first.journeyId!.value;
      final seed = (await container.read(journeyEditSeedProvider(key).future))!;
      final outcome = await container.read(journeyCommandsProvider).saveEdit(seed, journey,
          stored: true, date: date, dateTouched: false, alight: [true, true], trains: [null, 'nt_hamakaze', 'nt_hamakaze'], confirmed: true);
      expect(outcome, isA<JourneyEditSaved>());
      expect(await trainsOf(key), [null, 'nt_hamakaze', 'nt_hamakaze']);
    });

    test('이 판에 없는 열차는 날짜만 고치면 기록에 남는다', skip: noPack, () async {
      final container = rig.container();
      addTearDown(container.dispose);
      final (key, legs) = await saved(container, first: 'nt_gone', second: 'nt_haruka');
      final seed = (await container.read(journeyEditSeedProvider(key).future))!;
      final outcome = await container.read(journeyCommandsProvider).saveEdit(seed, storedJourney(rig.network, legs, date: '2026-05-05'),
          stored: true,
          date: '2026-05-05',
          dateTouched: true,
          alight: [for (var i = 0; i + 1 < legs.length; i++) i == 0],
          trains: ['nt_gone', for (var i = 1; i < legs.length; i++) 'nt_haruka']);
      expect(outcome, isA<JourneyEditSaved>());
      expect(await trainsOf(key), ['nt_gone', 'nt_haruka']);
    });
  });
}
