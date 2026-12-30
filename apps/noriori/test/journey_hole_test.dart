import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/journey_fill_runner.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/features/record/controller/journey_controller.dart';
import 'package:noriori/features/record/controller/line_detail_controller.dart';
import 'package:noriori/features/record/controller/record_list_controller.dart';
import 'package:noriori_core/noriori_core.dart';

import 'real_pack_rig.dart';

/// 사용자가 스스로 비운 자리(가운데 기록 삭제·구간 끄기)는 끊긴 채 보이지만 「확인 필요」가 아니다 (DESIGN §6.1 묶음 모양).
void main() {
  late RealPack rig;
  late ProviderContainer container;
  setUpAll(() async => rig = await RealPack.open());
  tearDownAll(() => rig.close());
  setUp(() async {
    container = rig.container();
    await container.read(deviceIdProvider.future);
    RealPack.now += 60000;
  });
  tearDown(() => container.dispose());

  Future<List<Ride>> saved() async {
    final found = planJourneyChoices(rig.network, 'n_yokohama', 'n_omiya', date: DateSpan.parse('2026-05-02'), today: '2026-12-21')
        .all
        .map((choice) => choice.journey)
        .firstWhere((j) => journeyParts(j.legs, List.filled(j.legs.length - 1, true), viaSplits: j.viaSplits).length >= 3);
    final change = (await container.read(journeyCommandsProvider).save(found,
        title: '한 번에', date: '2026-05-02', alight: List.filled(found.legs.length - 1, true))).change;
    return change!.after.whereType<Ride>().toList();
  }

  Future<JourneyShape> shape(RideId key) async {
    final live = (await rig.session.records.ridesInJourney(key)).toList()..sort(compareJourneyMembers);
    return rideJourneyShape(live, (node) => journeyGroupOf(rig.network, node));
  }

  test('가운데 기록을 지운 묶음', skip: noPack, () async {
    final rides = await saved();
    await container.read(recordCommandsProvider).delete(rides[1].rideId);
    final after = await shape(rides.first.rideId);
    expect((after.kind, after.needsReview), (JourneyShapeKind.gap, false));
  });

  test('하위의 가운데 구간을 끈 묶음. 전체 수정도 막히지 않는다', skip: noPack, () async {
    final rides = await saved();
    int stops(Ride ride) => splittableStops(ride, rig.network).stops.length;
    final target = rides.reduce((a, b) => stops(b) > stops(a) ? b : a);
    final line = target.legs.first.lineId.value;
    final own = {for (final hit in RideInterpreter(rig.network).ride(target).edges) hit.edge};
    final route = lineDiagram(rig.network, line, hits: const {}, today: '2026-12-21')
        .routes
        .firstWhere((r) => r.routeId == target.legs.first.routeId.value);
    final cover = [
      for (final s in route.sections)
        if (s.editable && s.edges.every((e) => own.contains(rig.network.edges[e]!.n))) s,
    ];
    RealPack.now += 1000;
    final off = await container.read(sectionCommandsProvider).turnOff(line, [cover[cover.length ~/ 2]], only: {target.rideId});
    expect(off, isA<SectionOff>());
    final key = rides.first.rideId;
    final after = await shape(key);
    expect((after.kind, after.needsReview), (JourneyShapeKind.gap, false));

    // 저장된 경로로 열리고, 날짜만 고쳐 저장하면 끈 구간이 돌아오지 않는다
    List<Object> spans(List<Ride> rides) => [
          for (final ride in rides) (ride.rideId, ride.legs.first.fromNode, ride.legs.last.toNode, ride.journeySeq),
        ];
    final seed = (await container.read(journeyEditSeedProvider(key.value).future))!;
    final stored = storedJourney(rig.network, seed.legs, date: seed.date);
    final outcome = await container.read(journeyCommandsProvider).saveEdit(seed, stored,
        stored: true,
        date: '2026-05-03',
        dateTouched: true,
        // 화면처럼 저장된 승하차에서 시작한다. 끈 구간의 두 끝은 통과다
        alight: [for (final ride in seed.members.take(seed.members.length - 1)) ride.toAlighted]);
    expect(outcome, isA<JourneyEditSaved>());
    final live = (await rig.session.records.ridesInJourney(key)).toList()..sort(compareJourneyMembers);
    expect(spans(live), spans(seed.members));
    expect({for (final ride in live) ride.dateInput}, {'2026-05-03'});
    expect((await shape(key)).needsReview, isFalse);

    // 화면은 끊긴 자리를 걸어서 갈아탄 경계로 읽어 켜짐을 준다. 빈 자리의 두 끝은 그 값을 받지 않는다
    container.invalidate(journeyMembersProvider(key.value));
    final again = (await container.read(journeyEditSeedProvider(key.value).future))!;
    final hole = after.at;
    expect([again.members[hole].toAlighted, again.members[hole + 1].fromAlighted], [false, false]);
    final same = await container.read(journeyCommandsProvider).saveEdit(again, storedJourney(rig.network, again.legs, date: again.date),
        stored: true,
        date: again.date,
        dateTouched: false,
        alight: [
          for (final (i, ride) in again.members.take(again.members.length - 1).indexed) i == hole || ride.toAlighted,
        ]);
    expect(same, isA<JourneyEditUnchanged>());
  });
}
