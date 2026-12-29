import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/features/record/controller/journey_controller.dart';
import 'package:noriori/features/record/ui/journey_detail.dart';
import 'package:noriori_core/noriori_core.dart';

import 'real_pack_rig.dart';
import 'train_rig.dart';

/// 같은 곳을 두 번 갈아타는 묶음 (DESIGN §6.1): 경계마다 제 스위치가 있고, 고치지 않은 것은 그대로다. 실제 판으로 본다.
void main() {
  late RealPack rig;
  setUpAll(() async {
    if (noPack == null) rig = await RealPack.open();
  });
  tearDownAll(() async {
    if (noPack == null) await rig.close();
  });

  const day = '2026-12-20';

  /// [via]를 거치는 [from] → [to]를 저장한다. [stops]는 경계마다 내렸는가이고, 주지 않으면 모두 내렸다.
  Future<List<Ride>> saved(ProviderContainer container, String from, String to, List<String> via, [List<bool>? stops]) async {
    RealPack.now += 60000;
    final journey = planJourney(rig.network, from, to, date: DateSpan.parse(day), today: '2026-12-21', via: via) as Journey;
    final alight = stops ?? List.filled(journey.legs.length - 1, true);
    final outcome = await container.read(journeyCommandsProvider).save(journey, title: '두 번', date: day, alight: alight);
    return outcome.change!.after.whereType<Ride>().toList()..sort(compareJourneyMembers);
  }

  Future<List<Ride>> stored(String key) async => (await rig.session.records.ridesInJourney(RideId(key))).toList()..sort(compareJourneyMembers);

  testWidgets('같은 두 노선을 같은 역에서 두 번 갈아타면 한쪽 스위치가 다른 쪽을 바꾸지 않는다', skip: noPack != null, (tester) async {
    // 타치카와 → 쿠니타치·신코다이라(환승) → 신아키츠 → 쿠니타치·신코다이라(환승) → 타치카와 → 쿠니타치·신코다이라(환승) → 신아키츠. 처음과 마지막의 환승이 같은 역·같은 두 노선이다
    await openAt(tester, rig, '/rides', size: const Size(390, 2400), (app) async {
      await tester.runAsync(() => app.container.read(deviceIdProvider.future));
      final rides = (await tester.runAsync(
          () => saved(app.container, 'n_tachikawa', 'n_shin_akitsu', const ['n_shin_akitsu', 'n_tachikawa'])))!;
      final key = rides.first.journeyId!.value;
      app.router.go('/record/journey/$key');
      await app.settle(60);
      List<bool> switches() => [
            for (final row in tester.widgetList<JourneyStationRow>(find.byType(JourneyStationRow, skipOffstage: false)))
              if (row.role == StationRole.boundary) row.value,
          ];
      expect(switches(), hasLength(rides.length - 1 + rides.expand((ride) => ride.legs).length - rides.length));
      var toggled = 0;
      for (var at = 0; at < switches().length; at++) {
        final own = find.descendant(of: keyed('journey-boundary-$at'), matching: find.byType(Switch));
        if (own.evaluate().isEmpty) continue;
        final before = switches();
        await tester.ensureVisible(own);
        await tester.tap(own);
        await app.settle(3);
        expect(switches(), [for (final (i, value) in before.indexed) i == at ? !value : value], reason: '$at');
        toggled++;
      }
      expect(toggled, greaterThan(4));
      expect(tester.takeException(), isNull);
    });
  });

  test('한 노선을 되돌아 같은 역의 경계가 둘인 기록: 하나만 내렸어도 고친 뒤에 환승역이 남고, 한 번만 적는다', () async {
    final container = rig.container();
    addTearDown(container.dispose);
    await container.read(deviceIdProvider.future);
    // 타치카와 → 쿠니타치 다음의 쿠니타치 → 신코다이라 → 쿠니타치 → 신코다이라 → 쿠니타치 → 신코다이라 → 신아키츠가 모두 한 노선이라 한 기록이고, 신코다이라의
    // 경계가 셋이다
    const via = ['n_shin_kodaira', 'n_kunitachi', 'n_shin_kodaira', 'n_kunitachi'];
    final rides = await saved(container, 'n_tachikawa', 'n_shin_akitsu', via, const [true, true, false, false, false, true]);
    final key = rides.first.journeyId!.value;
    expect(rides, hasLength(2));
    expect(rides.last.transferNodes, const [NodeId('n_shin_kodaira')]);
    // 가져온 원문이 있는 기록으로 바꾼다
    await rig.session.db.customStatement("UPDATE ride SET import_raw = '원문' WHERE id = '${rides.last.rideId.value}'");
    final planned = planJourney(rig.network, 'n_tachikawa', 'n_shin_akitsu', date: DateSpan.parse(day), today: '2026-12-21', via: via) as Journey;
    for (final (kept, alight) in const [
      (true, [true, true, false, false, false, true]),
      (true, [true, false, false, true, false, true]),
      (false, [true, true, false, true, false, true]),
      (false, [true, true, false, false, false, true]),
    ]) {
      RealPack.now += 60000;
      final seed = JourneyEditSeed(key: key, members: await stored(key));
      final journey = kept ? storedJourney(rig.network, [for (final ride in seed.members) ...ride.legs], date: day) : planned;
      final outcome = await container.read(journeyCommandsProvider).saveEdit(seed, journey, stored: kept, date: day, dateTouched: false, alight: alight, confirmed: true);
      expect(outcome, anyOf(isA<JourneyEditSaved>(), isA<JourneyEditUnchanged>()), reason: '$kept $alight');
      final now = await stored(key);
      expect(now.last.transferNodes, const [NodeId('n_shin_kodaira')], reason: '$kept $alight');
      expect(now.last.importRaw, '원문', reason: '$kept $alight');
    }
  }, skip: noPack);
}
