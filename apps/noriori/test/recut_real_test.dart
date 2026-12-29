import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/journey_fill_runner.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/features/data/controller/deleted_controller.dart';
import 'package:noriori/features/record/controller/journey_controller.dart';
import 'package:noriori/features/record/controller/line_detail_controller.dart';
import 'package:noriori/features/record/controller/record_list_controller.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import 'real_pack_rig.dart';

// 이미 나눈 기록을 다시 나누기: 앱의 구간 끄기·기록 나누기를 실제 판으로 돌린다 (DESIGN §6.1·§8.2).

void main() {
  late RealPack rig;
  late ProviderContainer container;
  setUpAll(() async => rig = await RealPack.open());
  tearDownAll(() => rig.close());
  setUp(() async {
    container = rig.container();
    await container.read(deviceIdProvider.future);
  });
  tearDown(() => container.dispose());

  void later() => RealPack.now += 60000;
  String groupOf(String node) => journeyGroupOf(rig.network, node);

  Future<Journey> journey(String from, String to) async => planJourneyChoices(rig.network, from, to,
          date: DateSpan.parse('2026-05-02'), today: '2026-12-21')
      .all
      .map((choice) => choice.journey)
      .firstWhere((j) => journeyParts(j.legs, List.filled(j.legs.length - 1, true), viaSplits: j.viaSplits).length >= 3);

  /// 요코하마 → 오미야를 한 번에 기록한 묶음. 가운데 하위의 ID도 준다.
  Future<(RideId, List<Ride>)> saved() async {
    later();
    final found = await journey('n_yokohama', 'n_omiya');
    final change = (await container.read(journeyCommandsProvider).save(found,
        title: '한 번에', date: '2026-05-02', alight: List.filled(found.legs.length - 1, true))).change;
    final rides = change!.after.whereType<Ride>().toList();
    return (rides.first.rideId, rides);
  }

  Future<List<Ride>> live(RideId key) async => (await rig.session.records.ridesInJourney(key)).toList()..sort(compareJourneyMembers);

  /// 나누기 화면과 같은 길로 [ride]를 [stop]번째 후보 역에서 나눈다.
  Future<Change> split(RideId id, int stop) async {
    later();
    final ride = (await rig.session.records.ride(id))!;
    final stops = [for (final s in splittableStops(ride, rig.network).stops) if (s.canCut) s];
    final outcome = splitRide(ride, rig.network,
        cutAt: {stops[stop].index},
        alightAtCuts: true,
        nameOf: (node) => node,
        newId: () => uuidV7(millis: RealPack.now, randomBytes: List.generate(10, (i) => (stop + i) * 7)),
        now: RealPack.now,
        kin: await rig.session.records.cutKin(ride));
    return container.read(recordCommandsProvider).split(outcome as CutDone);
  }

  int stopsOf(Ride ride) => splittableStops(ride, rig.network).stops.where((s) => s.canCut).length;

  /// 역을 가장 많이 지나는 하위. 여러 번 나눌 수 있다.
  Ride longest(List<Ride> rides) => rides.reduce((a, b) => stopsOf(b) > stopsOf(a) ? b : a);

  Future<void> expectWhole(RideId key, List<Ride> before) async {
    final members = await live(key);
    expect(rideJourneyShape(members, groupOf), JourneyShape.ok);
    expect(members.first.legs.first.fromNode, before.first.legs.first.fromNode);
    expect(members.last.legs.last.toNode, before.last.legs.last.toNode);
  }

  test('한 번에 기록의 하위를 나누고 앞 조각을 또 나눠도 차례가 맞고, 되돌리면 앞 상태다', skip: noPack, () async {
    final (key, rides) = await saved();
    final target = longest(rides);
    expect(stopsOf(target), greaterThan(4));
    await split(target.rideId, stopsOf(target) - 1);
    await expectWhole(key, rides);
    final once = [for (final ride in await live(key)) (ride.rideId, ride.createdAt)];
    final second = await split(target.rideId, 1);
    await expectWhole(key, rides);
    expect(await live(key), hasLength(rides.length + 2));
    // 전체 수정이 여는 하위도 같은 차례다
    final seed = (await container.read(journeyEditSeedProvider(key.value).future))!;
    expect(rideJourneyShape(seed.members, groupOf), JourneyShape.ok);
    later();
    await container.read(recordCommandsProvider).undo(second);
    expect([for (final ride in await live(key)) (ride.rideId, ride.createdAt)], once);
    await expectWhole(key, rides);
    // 되돌린 조각이 휴지통에 남은 채 다시 나눠도 맞다
    await split(target.rideId, 0);
    await expectWhole(key, rides);
  });

  test('두 번 나눈 조각을 지웠다 되살려도, 백업을 빈 기기에 복원하고 다시 병합해도 차례가 그대로다', skip: noPack, () async {
    final (key, rides) = await saved();
    final target = longest(rides);
    await split(target.rideId, stopsOf(target) - 1);
    await split(target.rideId, 1);
    final order = [for (final ride in await live(key)) ride.rideId];
    final middle = order[order.indexOf(target.rideId) + 1];
    later();
    await container.read(recordCommandsProvider).delete(middle);
    later();
    final back = await container.read(deletedCommandsProvider).restoreChecked((await rig.session.records.ride(middle))!);
    expect(back.outside, isFalse);
    expect([for (final ride in await live(key)) ride.rideId], order);

    final text = BackupFile(
      header: BackupHeader(userVersion: userSchemaVersion, edition: 'e', appBuild: 16, exportedAt: RealPack.now),
      contents: await rig.session.records.snapshot(),
    ).encode();
    final other = await RealPack.open();
    addTearDown(other.close);
    for (var i = 0; i < 2; i++) {
      await other.session.records.merge(BackupFile.decode(text, upgradeTo: userSchemaVersion).contents);
      await runJourneyFill(other.session.records, other.network);
      final there = (await other.session.records.ridesInJourney(key)).toList()..sort(compareJourneyMembers);
      expect([for (final ride in there) ride.rideId], order);
      expect(rideJourneyShape(there, groupOf), JourneyShape.ok);
    }
    // 묶음 칸이 없는 파일(전체판 CSV)에서 돌아와도 채움이 같은 차례로 다시 잇는다
    await other.session.db.customStatement('UPDATE ride SET journey_id = NULL, journey_seq = NULL, trip_id = NULL');
    await runJourneyFill(other.session.records, other.network);
    final again = (await other.session.records.ridesInJourney(key)).toList()..sort(compareJourneyMembers);
    expect([for (final ride in again) ride.rideId], order);
  });

  test('따로 남긴 기록의 구간을 두 번 끄고 다시 시작해도 묶음이 되지 않는다', skip: noPack, () async {
    later();
    final found = planJourney(rig.network, 'n_tokyo', 'n_yokohama',
        date: DateSpan.parse('2026-05-02'), today: '2026-12-21', via: const [], viaChange: const []) as Journey;
    final line = found.legs.first;
    final id = RideId(uuidV7(millis: RealPack.now, randomBytes: List.filled(10, 1)));
    await rig.session.records.apply(Change(before: const [], after: [
      Ride(
        rideId: id,
        datasetVersion: rig.session.pack.edition,
        createdAt: RealPack.now,
        updatedAt: RealPack.now,
        deviceId: 'plain',
        dateInput: '2026-05-02',
        legs: [
          RideLeg(
            seq: 0,
            lineId: LineId(line.lineId),
            routeId: RouteId(line.routeId),
            fromNode: NodeId(line.from),
            toNode: NodeId(line.to),
            lineLabel: '',
            fromLabel: '',
            toLabel: '',
          ),
        ],
      ),
    ]));
    final sub = container.listen(lineDiagramProvider(line.lineId), (_, _) {});
    addTearDown(sub.close);
    Future<List<DiagramSection>> ridden() async {
      await container.read(unitHitsProvider.future);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      return [
        for (final s in container.read(lineDiagramProvider(line.lineId)).requireValue.routes.first.sections)
          if (s.editable && s.ridden) s,
      ];
    }

    final only = {id};
    for (final pick in [(List<DiagramSection> s) => s[s.length - 2], (List<DiagramSection> s) => s[1]]) {
      later();
      final edit = await container.read(sectionCommandsProvider).turnOff(line.lineId, [pick(await ridden())], only: only);
      expect(edit, isA<SectionOff>());
      expect((edit as SectionOff).rides, 1);
    }
    final pieces = [for (final ride in await rig.session.records.allRides()) if (ride.deviceId == 'plain') ride];
    expect(pieces, hasLength(5));
    expect({for (final ride in pieces) ride.createdAt}, hasLength(5), reason: '조각의 만든 시각이 겹치지 않는다');
    await runJourneyFill(rig.session.records, rig.network);
    expect([
      for (final ride in await rig.session.records.allRides())
        if (ride.deviceId == 'plain') ride.journeyId,
    ], everyElement(isNull));
  });
}
