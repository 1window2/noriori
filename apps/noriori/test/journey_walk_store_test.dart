import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/features/record/controller/journey_controller.dart';
import 'package:noriori/features/record/controller/ride_query_controller.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

// 이름이 다른 두 역을 걸어서 갈아탄 기록의 저장·목록·전체 수정·되돌리기 (docs/research/v1.1.0-walk-transfer-design.md §3·§4).

final _skip = File('assets/pack/manifest.json').existsSync() ? null : '팩이 없다';

final class _FileAssets implements PackAssets {
  @override
  Future<String> manifestText() => File('assets/pack/manifest.json').readAsString();

  @override
  Future<String?> signatureText() async => null;

  @override
  Future<Uint8List> fileBytes(String name) => File('assets/pack/$name').readAsBytes();
}

const _today = '2026-12-22';
final _now = DateTime.utc(2026, 12, 22, 3).millisecondsSinceEpoch;

void main() {
  group('걸어서 갈아탄 기록', skip: _skip, () {
    late Directory dir;
    late AppSession session;
    late Network network;
    late NameBook book;
    late ProviderContainer container;

    setUpAll(() async {
      dir = Directory.systemTemp.createTempSync('journey_walk');
      final outcome = await ColdStart(
        paths: StorePaths(dir),
        assets: _FileAssets(),
        appBuild: 15,
        connect: openDirect,
        interpreter: (db) async {
          network = Network(await NetworkReader(db).read());
          book = await PackReader(db).nameBook();
          return RideInterpreter(network);
        },
        now: () => _now,
      ).run();
      session = (outcome as StartReady).session;
    });
    tearDownAll(() async {
      await session.close();
      dir.deleteSync(recursive: true);
    });
    setUp(() async {
      for (final table in ['ride_cache', 'ride_leg_cache', 'ride_edge', 'ride_node', 'ride', 'trip']) {
        await session.db.customStatement('DELETE FROM $table');
      }
      container = ProviderContainer(overrides: [
        sessionProvider.overrideWithValue(session),
        networkProvider.overrideWithValue(network),
        nameBookProvider.overrideWithValue(book),
        editionProvider.overrideWithValue(session.pack.edition),
        todayProvider.overrideWithValue(_today),
        nowProvider.overrideWithValue(() => _now),
        journeyWorkerProvider.overrideWith((ref) async => null),
      ]);
      addTearDown(container.dispose);
    });

    int walkOf(Journey journey) =>
        [for (var b = 0; b + 1 < journey.legs.length; b++) b].firstWhere((b) => !network.sameStation(journey.legs[b].to, journey.legs[b + 1].from), orElse: () => -1);

    /// 걷는 환승이 든 첫 후보.
    Journey find(String from, String to, String date, {bool Function(String x, String y)? at}) => planJourneyChoices(network, from, to,
            date: DateSpan.parse(date), today: _today)
        .all
        .map((c) => c.journey)
        .firstWhere((j) => walkOf(j) >= 0 && (at?.call(j.legs[walkOf(j)].to, j.legs[walkOf(j) + 1].from) ?? true));

    Future<List<Ride>> members(RideId journey) async =>
        [...await session.records.ridesInJourney(journey)]..sort(compareJourneyMembers);

    Future<List<Ride>> save(Journey journey, String date) async {
      await container
          .read(journeyCommandsProvider)
          .save(journey, title: '여정', date: date, alight: List.filled(journey.legs.length - 1, true));
      final id = await session.db.customSelect('SELECT DISTINCT journey_id AS id FROM ride').getSingle();
      return members(RideId(id.read<String>('id')));
    }

    Future<List<RideListUnit>> units() async {
      final sub = container.listen(rideListResultProvider(RideScope.home), (_, _) {});
      addTearDown(sub.close);
      for (var i = 0; i < 200; i++) {
        final value = sub.read();
        if (value.hasValue && value.value!.units.isNotEmpty) return value.value!.units;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      fail('목록이 오지 않는다');
    }

    test('저장: 두 역 모두 내리고 탄 역이고, km는 탄 구간의 합이며, 목록에서 온전한 한 묶음이다', () async {
      final journey = find('n_kobe', 'n_moji', _today);
      final rides = await save(journey, _today);
      expect(rides.length, greaterThan(1));
      final b = [for (var i = 0; i + 1 < rides.length; i++) i]
          .firstWhere((i) => !network.sameStation(rides[i].legs.last.toNode.value, rides[i + 1].legs.first.fromNode.value));
      expect((rides[b].toAlighted, rides[b + 1].fromAlighted), (true, true));
      expect(rideJourneyShape(rides, stationGroupOf(network), walks: stationWalkOf(network)), JourneyShape.ok);
      final alighted = {
        for (final row in await session.db.customSelect("SELECT DISTINCT node AS id FROM ride_node WHERE role = 'alighted'").get()) row.read<String>('id'),
      };
      expect(alighted, containsAll([rides[b].legs.last.toNode.value, rides[b + 1].legs.first.fromNode.value]));
      final km = await session.db.customSelect('SELECT SUM(km10) AS km FROM ride_cache').getSingle();
      expect(km.read<int>('km') * 100, closeTo(journey.meters, 100.0 * rides.length));
      final unit = (await units()).single as JourneyUnit;
      expect((unit.journey.members.length, unit.journey.shape), (rides.length, JourneyShape.ok));
    });

    test('다시 열면 같은 칸 열이고, 전체 수정(그대로·경로 바꿈)과 되돌리기가 두 역을 지킨다', () async {
      final choices = [
        for (final c in planJourneyChoices(network, 'n_kobe', 'n_moji', date: DateSpan.parse(_today), today: _today).all) c.journey,
      ];
      final journey = choices.firstWhere((j) => walkOf(j) >= 0);
      final rides = await save(journey, _today);
      final back = storedJourney(network, [for (final ride in rides) ...ride.legs], date: _today);
      expect(back.pathKey, journey.pathKey);
      expect(judgeBoundaryEarly(network, back.legs[walkOf(back)], back.legs[walkOf(back) + 1], day: back.day)?.kind, BoundaryKind.walk);
      final commands = container.read(journeyCommandsProvider);
      final seed = JourneyEditSeed(key: rides.first.journeyId!.value, members: rides);
      final alight = List.filled(journey.legs.length - 1, true);
      expect(await commands.saveEdit(seed, back, stored: true, date: _today, dateTouched: false, alight: alight), isA<JourneyEditUnchanged>());

      // 다른 길로 바꿨다가 되돌린다
      final other = choices.firstWhere((j) => j.pathKey != journey.pathKey);
      final saved = await commands.saveEdit(seed, other,
          stored: false, date: _today, dateTouched: false, alight: List.filled(other.legs.length - 1, true), confirmed: true);
      expect(rideJourneyShape(await members(rides.first.journeyId!), stationGroupOf(network), walks: stationWalkOf(network)), JourneyShape.ok);
      await commands.undo((saved as JourneyEditSaved).change);
      final again = await members(rides.first.journeyId!);
      expect(storedJourney(network, [for (final ride in again) ...ride.legs], date: _today).pathKey, journey.pathKey);
    });

    test('날짜를 그 쌍이 없던 날로 바꾸면 저장하지 않는다(西鉄小郡–小郡은 1986년부터)', () async {
      bool ogori(String x, String y) => {x, y}.containsAll(const {'n_nishitetsu_ogori', 'n_ogori'});
      final journey = find('n_nishitetsu_futsukaichi', 'n_amagi_amagi', '1987-06-01', at: ogori);
      final rides = await save(journey, '1987-06-01');
      final seed = JourneyEditSeed(key: rides.first.journeyId!.value, members: rides);
      final commands = container.read(journeyCommandsProvider);
      final stored = storedJourney(network, [for (final ride in rides) ...ride.legs], date: '1987-06-01');
      Future<JourneyEditOutcome> to(String date) => commands.saveEdit(seed, stored,
          stored: true, date: date, dateTouched: true, alight: List.filled(stored.legs.length - 1, true));
      expect(await to('1985-06-01'), isA<JourneyEditUnridable>());
      expect(await to('1988-06-01'), isA<JourneyEditSaved>());
    });

    test('끝에서 걷는 경로로 바꾸는 것도 그날 걸을 수 있을 때만이다. 저장된 끝은 탄 역이다', () async {
      final rides = await save(planJourney(network, 'n_nishitetsu_futsukaichi', 'n_nishitetsu_ogori', date: DateSpan.parse('1987-06-01'), today: _today) as Journey, '1987-06-01');
      final seed = JourneyEditSeed(key: rides.first.journeyId!.value, members: rides);
      final walked = planJourneyChoices(network, 'n_nishitetsu_futsukaichi', 'n_ogori', date: DateSpan.parse('1987-06-01'), today: _today)
          .all
          .map((c) => c.journey)
          .firstWhere((j) => j.exit != null);
      expect((walked.legs.last.to, walked.exit!.nodeId), ('n_nishitetsu_ogori', 'n_ogori'));
      Future<JourneyEditOutcome> to(String date) => container.read(journeyCommandsProvider).saveEdit(seed, walked,
          stored: false, date: date, dateTouched: true, alight: List.filled(walked.legs.length - 1, true), confirmed: true);
      expect(await to('1985-06-01'), isA<JourneyEditUnridable>());
      expect(await to('1988-06-01'), isA<JourneyEditSaved>());
      expect((await members(rides.first.journeyId!)).last.legs.last.toNode.value, 'n_nishitetsu_ogori');
    });

    test('사이의 구간을 지운 여정은 걸은 것이 아니므로 날짜를 바꿀 수 있다', () async {
      final journey = planJourney(network, 'n_nagatoro', 'n_kamakura', date: DateSpan.parse(_today), today: _today) as Journey;
      final rides = await save(journey, _today);
      final k = [for (var i = 1; i + 1 < rides.length; i++) i].firstWhere(
          (i) => !network.sameStation(rides[i - 1].legs.last.toNode.value, rides[i + 1].legs.first.fromNode.value));
      await session.records.apply(Change(before: [rides[k]], after: [rides[k].withDeletedAt(_now)]));
      final rest = await members(rides.first.journeyId!);
      expect(rest, hasLength(rides.length - 1));
      expect(network.walkable(rest[k - 1].legs.last.toNode.value, rest[k].legs.first.fromNode.value, null), isFalse);
      final seed = JourneyEditSeed(key: rides.first.journeyId!.value, members: rest);
      final stored = storedJourney(network, [for (final ride in rest) ...ride.legs], date: _today);
      final outcome = await container.read(journeyCommandsProvider).saveEdit(seed, stored,
          stored: true, date: '2026-12-20', dateTouched: true, alight: List.filled(stored.legs.length - 1, true));
      expect(outcome, isA<JourneyEditSaved>());
    });
  });
}
