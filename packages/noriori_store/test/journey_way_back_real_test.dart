import 'dart:io';
import 'dart:math';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'support.dart';

/// 실제 판으로 본 「왕복」 (DESIGN §6.1): 돌아오는 길이 가는 길과 같은 칸이고, 두 길이 한 변경으로 쓰이고 한 번에 되돌아간다.
void main() {
  final master = File('../../build/master.sqlite');
  final names = File('../../build/names.sqlite');
  final skip = needsPack([master, names], '판이 없다');
  const today = '2026-12-21';

  late UserDb db;
  late PackReader reader;
  late Network network;

  setUpAll(() async {
    if (skip != null) return;
    db = UserDb(openDirect(File(':memory:')));
    await db.customStatement("ATTACH 'file:${master.absolute.path}?mode=ro&immutable=1' AS master");
    await db.customStatement("ATTACH 'file:${names.absolute.path}?mode=ro&immutable=1' AS names");
    reader = PackReader(db);
    network = Network(await NetworkReader(db).read());
  });

  tearDownAll(() async {
    if (skip == null) await db.close();
  });

  Journey find(String from, String to, String? date, {List<String> via = const []}) {
    final found = planJourney(network, from, to,
        date: date == null ? null : DateSpan.parse(date), today: today, via: via, viaChange: [for (final _ in via) false]);
    expect(found, isA<Journey>(), reason: '$from → $to $date');
    return found as Journey;
  }

  Future<List<BoundaryCall>> calls(Journey journey) async => [
        for (var i = 0; i + 1 < journey.legs.length; i++)
          judgeBoundary(network, journey.legs[i], journey.legs[i + 1],
              linksA: await reader.routeLinks(journey.legs[i].routeId, carryover: journey.day == null),
              linksB: await reader.routeLinks(journey.legs[i + 1].routeId, carryover: journey.day == null),
              day: journey.day,
              dated: journey.dated,
              seam: journey.seamAt(i),
              via: journey.viaAt(i)),
      ];

  Future<List<bool>> defaults(Journey journey) async => [for (final call in await calls(journey)) call.defaultAlighted];

  String describe(Journey journey) => [for (final leg in journey.legs) '${leg.routeId}:${leg.from}>${leg.to}'].join(' | ');

  /// 앱이 [at]에 만드는 기록 ID. 이름은 화면 글자('a0')이고 값은 만든 때가 든 UUIDv7이다.
  RideId rideId(String name, int at) => RideId(uuidV7(millis: at, randomBytes: name.padRight(10).codeUnits));

  /// 그 길을 저장할 기록. 앱의 저장과 같은 나누기다.
  List<Ride> rides(String id, Journey journey, List<bool> alight, String? date, {int at = 1000000}) {
    final parts = journeyParts(journey.legs, alight, viaSplits: journey.viaSplits);
    return [
      for (final (i, part) in parts.indexed)
        Ride(
          rideId: rideId('$id$i', at),
          datasetVersion: 'v',
          createdAt: at,
          updatedAt: at,
          deviceId: 'd',
          dateInput: date,
          fromAlighted: part.fromAlighted,
          toAlighted: part.toAlighted,
          transferNodes: [for (final node in part.transferNodes) NodeId(node)],
          journeyId: rideId('${id}0', at),
          journeySeq: i,
          legs: [
            for (final (seq, leg) in part.legs.indexed)
              RideLeg(
                seq: seq,
                lineId: LineId(leg.lineId),
                routeId: RouteId(leg.routeId),
                fromNode: NodeId(leg.from),
                toNode: NodeId(leg.to),
                direction: leg.direction,
                lineLabel: leg.lineId,
                fromLabel: leg.from,
                toLabel: leg.to,
              ),
          ],
        ),
    ];
  }

  /// 구간·승하차·환승한 역만 남긴 모양. 손으로 고른 반대 길과 견준다.
  List<Object> shape(List<Ride> list) => [
        for (final ride in list)
          [
            ride.journeySeq,
            ride.fromAlighted,
            ride.toAlighted,
            [for (final node in ride.transferNodes) node.value].join(','),
            [for (final leg in ride.legs) '${leg.lineId}/${leg.routeId}/${leg.fromNode}/${leg.toNode}/${leg.direction}'].join(','),
          ].join(' '),
      ];

  // 왕복할 수 있는 길: 한 노선, 경유, 직통 운행 계통, 고리, 앞날, 지난날의 폐선, 날짜 모름
  for (final (label, from, to, date, via) in [
    ('한 노선', 'n_shinjuku', 'n_shibuya', today, const <String>[]),
    ('경유', 'n_yokohama', 'n_omiya', today, const ['n_shinagawa']),
    ('두 노선', 'n_yokohama', 'n_omiya', today, const <String>[]),
    ('직통 운행 계통', 'n_osaka_umeda_hankyu', 'n_kyoto_kawaramachi', today, const <String>[]),
    ('고리', 'n_tochomae', 'n_ryogoku', today, const <String>[]),
    ('분기점에서 이어 탐', 'n_meitetsu_nagoya', 'n_iwakura_meitetsu', today, const <String>[]),
    ('앞날', 'n_yokohama', 'n_omiya', '2027-05-01', const <String>[]),
    ('지난날의 폐선', 'n_obihiro', 'n_nukabira', '1980-05-05', const <String>[]),
    ('날짜 모름', 'n_yokohama', 'n_omiya', null, const <String>[]),
  ]) {
    test('$label: 손으로 반대 길을 고른 것과 같은 기록이다', () async {
      final journey = find(from, to, date, via: via);
      final alight = await defaults(journey);
      final back = planWayBack(network, journey, date: date, alight: alight);
      expect(back.exact, isTrue, reason: '${back.block} ${describe(journey)}');
      final byHand = find(to, from, date, via: via.reversed.toList());
      expect(back.journey, byHand);
      expect(back.journey.pathKey, byHand.pathKey);
      expect(back.alight, await defaults(byHand));
      expect(shape(rides('b', back.journey, back.alight, date)), shape(rides('b', byHand, await defaults(byHand), date)));
    }, skip: skip);
  }

  test('내려서 환승을 끈 경계는 돌아오는 길의 같은 역에서도 꺼져 있다', () {
    final journey = find('n_yokohama', 'n_omiya', today);
    final back = planWayBack(network, journey, date: today, alight: [false]);
    final home = rides('b', back.journey, back.alight, today);
    expect([for (final ride in home) (ride.fromAlighted, ride.toAlighted)], [(true, false), (false, true)]);
    expect(home.first.legs.last.toNode.value, journey.legs.first.to);
  }, skip: skip);

  test('고른 운행 계통은 돌아오는 구간도 덮으면 그대로다', () {
    final journey = find('n_yokohama', 'n_omiya', today);
    final marks = legMarks(network, journey, List.filled(journey.legs.length - 1, const BoundaryCall(BoundaryKind.unknown)));
    final services = [for (final mark in marks) mark.options.firstOrNull];
    expect(services.nonNulls, isNotEmpty);
    final back = planWayBack(network, journey, date: today, alight: [true], services: services);
    expect(back.exact, isTrue);
    expect(back.services, services.reversed.toList());
  }, skip: skip);

  for (final (label, from, to, date, block, node) in [
    ('藤城線(七飯→大沼)', 'n_nanae', 'n_onuma', today, WayBackBlock.oneWay, null),
    ('新垂井線(大垣→新垂井)', 'n_ogaki', 'n_shintarui', '1965-05-05', WayBackBlock.oneWay, null),
    ('ポートライナー 고리의 한 방향 구간', 'n_sannomiya_kobe_new_transit', 'n_naka_futo', today, WayBackBlock.oneWay, null),
    ('ディズニーリゾートライン', 'n_tokyo_disneyland', 'n_tokyo_disneysea', today, WayBackBlock.oneWay, null),
    ('偕楽園(하행만 정차)', 'n_kairakuen', 'n_mito', today, WayBackBlock.stopDirection, 'n_kairakuen'),
    ('福武線 本町通(한 방향 정차, 폐지)', 'n_hommachidori', 'n_nishi_sabae', '1985-05-05', WayBackBlock.stopDirection, 'n_hommachidori'),
    ('士幌線 黒石平(한 방향 정차, 폐선)', 'n_obihiro', 'n_kuroishidaira', '1980-05-05', WayBackBlock.stopDirection, 'n_kuroishidaira'),
  ]) {
    test('$label: 같은 길로 돌아올 수 없다', () async {
      final journey = find(from, to, date);
      final back = planWayBack(network, journey, date: date, alight: await defaults(journey));
      expect((back.block, back.node), (block, node), reason: describe(journey));
    }, skip: skip);
  }

  test('무작위 길: 막는 까닭은 방향뿐이고, 고정·스위치 경계는 두 방향이 같다', () async {
    final random = Random(11);
    for (final date in [today, '2027-05-01', '1985-05-05', '1965-XX-XX', null]) {
      final day = date == null ? null : network.rideDate(DateSpan.parse(date));
      final stops = [
        for (final route in network.routes.values)
          for (final stop in network.stops(route.id))
            if (network.stopsOn(route.id, stop.node, day)) stop.node,
      ];
      var seen = 0;
      for (var run = 0; run < 60; run++) {
        final found = planJourney(network, stops[random.nextInt(stops.length)], stops[random.nextInt(stops.length)],
            date: date == null ? null : DateSpan.parse(date), today: today);
        if (found is! Journey) continue;
        final out = await calls(found);
        final back = planWayBack(network, found, date: date, alight: [for (final call in out) call.defaultAlighted]);
        expect(back.block, isNot(WayBackBlock.other), reason: '$date ${describe(found)}');
        if (!back.exact) continue;
        seen++;
        final home = await calls(back.journey);
        for (final (i, call) in home.reversed.indexed) {
          if (call.kind == BoundaryKind.passed || out[i].kind == BoundaryKind.passed) continue;
          expect(call.toggle, out[i].toggle, reason: '$date 경계 $i ${describe(found)}');
        }
      }
      expect(seen, greaterThan(20), reason: '$date');
    }
  }, skip: skip, timeout: const Timeout(Duration(minutes: 5)));

  group('저장', () {
    late RecordStore store;
    late RecordQueries queries;

    setUp(() {
      if (skip != null) return;
      store = RecordStore(db, interpreter: RideInterpreter(network), now: () => 2000000);
      queries = RecordQueries(db);
    });

    tearDown(() async {
      if (skip != null) return;
      await db.customStatement('DROP TRIGGER IF EXISTS fail_back');
      for (final table in ['ride_cache', 'ride_leg_cache', 'ride_edge', 'ride_node', 'ride', 'trip']) {
        await db.customStatement('DELETE FROM $table');
      }
    });

    Future<int> count(String where) async => (await db.customSelect('SELECT count(*) AS n FROM $where').getSingle()).read<int>('n');

    Change roundTrip(String date) {
      final journey = find('n_yokohama', 'n_omiya', date);
      final back = planWayBack(network, journey, date: date, alight: [true]);
      return Change(before: const [], after: [
        ...rides('a', journey, [true], date),
        ...rides('b', back.journey, back.alight, date, at: 1000000 + wayBackGapMs),
      ]);
    }

    test('두 길이 한 변경으로 쓰이고, 완주 구간은 한 번, 탄 거리는 두 번이다. 되돌리기 한 번에 둘 다 없어진다', () async {
      final change = await store.apply(roundTrip(today));
      final km = [for (final ride in await queries.watchRides().first) ride.km10!];
      expect(km, hasLength(4));
      final one = await store.apply(Change(before: const [], after: rides('c', find('n_yokohama', 'n_omiya', today), [true], today)));
      final edges = await queries.watchRiddenEdges(today: today).first;
      await store.apply(change.undo(now: 3000000));
      expect(await count('ride WHERE deleted_at IS NULL'), 2);
      expect(await queries.watchRiddenEdges(today: today).first, edges, reason: '한 길의 칸이 왕복의 칸과 같다');
      expect(km.reduce((a, b) => a + b), 2 * (await queries.watchTotalKm10(today: today).first));
      await store.apply(one.undo(now: 3000001));
      expect(await count('ride WHERE deleted_at IS NULL'), 0);
      expect(await queries.watchRiddenEdges(today: today).first, isEmpty);
    }, skip: skip);

    test('돌아오는 길을 쓰다 실패하면 가는 길도 남지 않는다', () async {
      final last = rideId('b1', 1000000 + wayBackGapMs).value;
      await db.customStatement("CREATE TRIGGER fail_back BEFORE INSERT ON ride WHEN NEW.id = '$last' BEGIN SELECT RAISE(ABORT, '실패'); END");
      await expectLater(store.apply(roundTrip(today)), throwsA(anything));
      expect(await count('ride'), 0);
      expect(await count('ride_cache'), 0);
    }, skip: skip);

    test('앞날의 왕복은 둘 다 예정이고 탄 구간에 들지 않는다', () async {
      await store.apply(roundTrip('2027-05-01'));
      final planned = await queries.watchPlannedSummary(today: today).first;
      expect(planned.rides, 4);
      expect(await queries.watchTotalKm10(today: today).first, 0);
      expect(await queries.watchRiddenEdges(today: today).first, isEmpty);
      expect(planned.km10, await queries.watchTotalKm10(today: '2027-05-01').first);
    }, skip: skip);

    test('두 묶음은 옛 기록 채움이 하나로 잇지 않는다. 묶음 칸이 비어도 만든 시각이 떨어져 있다', () async {
      final change = await store.apply(roundTrip(today));
      final groupOf = stationGroupOf(network);
      expect(planJourneyFill(await store.journeyCandidates(), groupOf, now: 3000000), isEmpty);
      final bare = [for (final ride in change.after.cast<Ride>()) ride.inJourney(null, null)];
      await store.apply(Change(before: change.after, after: bare));
      final fills = planJourneyFill(await store.journeyCandidates(), groupOf, now: 3000000);
      expect({for (final fill in fills) fill.rideId: (fill.journeyId, fill.seq)},
          {
            for (final (name, at) in [('a', 1000000), ('b', 1000000 + wayBackGapMs)])
              for (final i in [0, 1]) rideId('$name$i', at).value: (rideId('${name}0', at).value, i),
          });
    }, skip: skip);
  });
}
