import 'dart:io';

import 'package:drift/drift.dart' as d;
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

// 「곧 탈 구간」(DESIGN §5.5): 예정 기록은 날짜로만 정하고, 탄 기록을 세는 쿼리 어디에도 새지 않는다.

const _always = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);
const _today = '2026-12-21';

/// 곧은 노선 a-b-c-d-e. 칸마다 1 km다.
Network _line() {
  const nodes = ['a', 'b', 'c', 'd', 'e'];
  final edges = [for (var i = 0; i + 1 < nodes.length; i++) (id: '${nodes[i]}${nodes[i + 1]}', n: i + 1, from: nodes[i], to: nodes[i + 1])];
  return Network(
    NetworkData(
      routes: const [NetRoute(id: 'rl', lineId: 'l', role: 'main', fromNode: 'a', toNode: 'e', closed: false)],
      edges: [for (final e in edges) NetEdge(id: e.id, n: e.n, from: e.from, to: e.to, meters: 1000)],
      routeEdges: [for (final e in edges) NetRouteEdge(routeId: 'rl', seq: e.n, edgeId: e.id)],
      stops: [
        for (final (i, node) in nodes.indexed)
          NetStop(routeId: 'rl', seq: i + 1, node: node, kmCum: i.toDouble(), isStop: true, period: _always),
      ],
      attrs: [
        for (final e in edges)
          NetAttr(edgeId: e.id, lineId: 'l', operatorId: 'o', lineageId: 'lg', carryoverGroup: 'c', period: _always),
      ],
      lives: [for (final e in edges) NetLife(edgeId: e.id, suspended: false, period: _always)],
      units: [
        for (final e in edges)
          NetUnit(n: e.n, key: 'lg:${e.id}', carryover: true, edgeId: e.id, meters: 1000, normal: true, period: _always),
      ],
      publicNodes: nodes.toSet(),
      nodeGroups: const {},
    ),
  );
}

/// 2026-12-20 10:00 JST. 예정을 적은 때.
final _saved = DateTime.utc(2026, 12, 20, 1).millisecondsSinceEpoch;

Ride _ride(String id, String from, String to, String? date, {TripId? trip, int? at}) => Ride(
      rideId: RideId(id),
      legs: [
        RideLeg(
          seq: 0,
          lineId: const LineId('l'),
          routeId: const RouteId('rl'),
          fromNode: NodeId(from),
          toNode: NodeId(to),
          lineLabel: 'L',
          fromLabel: from,
          toLabel: to,
        ),
      ],
      datasetVersion: 'v1',
      createdAt: at ?? _saved,
      updatedAt: at ?? _saved,
      deviceId: 'dev',
      dateInput: date,
      tripId: trip,
    );

Visit _visit(String id, String node, String? date) => Visit(
      visitId: VisitId(id),
      nodeId: NodeId(node),
      nodeLabel: node,
      nodeExplicit: true,
      createdAt: _saved,
      updatedAt: _saved,
      deviceId: 'dev',
      dateInput: date,
    );

void main() {
  late UserDb db;
  late RecordStore store;
  late RecordQueries queries;
  final network = _line();
  var clock = 0;

  setUp(() {
    final dir = Directory.systemTemp.createTempSync('planned-rides');
    addTearDown(() => dir.deleteSync(recursive: true));
    db = UserDb(openDirect(File('${dir.path}/user.sqlite')));
    addTearDown(db.close);
    clock = _saved;
    store = RecordStore(db, interpreter: RideInterpreter(network), now: () => clock);
    queries = RecordQueries(db);
  });

  test('Dart isPlannedInput와 SQL 판정은 같다', () async {
    const inputs = [
      null,
      '2026-12-20',
      '2026-12-21',
      '2026-12-22',
      '2027-05-01',
      '2026-12-XX',
      '2027-01-XX',
      '2026-11-XX',
      '2026-XX-XX',
      '2027-XX-XX',
      '202X-XX-XX',
      '203X-XX-XX',
      '201X-XX-XX',
      '1987-04-01',
    ];
    const days = [_today, '2026-12-22', '2026-12-31', '2027-01-01', '2030-01-01', '2026-01-01'];
    for (final today in days) {
      for (final input in inputs) {
        final row = await db.customSelect(
          'SELECT (?1 IS NOT NULL AND ${RecordQueries.plannedLo('?1')} > ?2) AS planned',
          variables: [d.Variable<String>(input), d.Variable.withString(today)],
        ).getSingle();
        expect(row.read<int>('planned') != 0, isPlannedInput(input, today), reason: '$input @ $today');
      }
    }
  });

  /// 탄 기록을 세는 모든 쿼리의 답. 예정 기록을 더해도 같아야 한다.
  Future<Map<String, Object?>> ridden(String today) async => {
        'edges': await queries.watchRiddenEdges(today: today).first,
        'edgesExcl': await queries.watchRiddenEdges(today: today, excludeRideId: const RideId('past')).first,
        'edgeLines': await queries.watchRiddenEdgeLines(today: today).first,
        'years': await queries.watchRiddenEdgeYears(today: today).first,
        'lastYears': await queries.lastRideYears(carryover: true, today: today),
        'nodes': await queries.watchRiddenNodes(today: today).first,
        'nodeHis': await queries.watchRiddenNodeHis(today: today).first,
        'alighted': await queries.watchAlightedNodes(today: today).first,
        'units': await queries.watchUnitHits(carryover: true, today: today).first,
        'unitsOff': await queries.watchUnitHits(carryover: false, today: today).first,
        'unitsExcl': await queries.watchUnitHits(carryover: true, today: today, excludeRideId: const RideId('past')).first,
        'km': await queries.watchTotalKm10(today: today).first,
        'undated': await queries.watchUndatedUnits(carryover: true, today: today, since: '${today.substring(0, 7)}-01').first,
        'recentLines': await queries.watchRecentLines(today: today).first,
        'ridesOn': await queries.countRidesOn({1, 2, 3, 4}, today: today),
        'review': await queries.watchReview(today: today).first,
        'visits': [for (final v in await queries.watchVisits(today: today).first) v.visitId.value],
        'covering': await queries.ridesCovering({1, 2, 3, 4}, carryover: true, today: today),
        'trips': [
          for (final t in await queries.watchTrips(today: today).first) (t.title, t.km10),
        ],
      };

  test('최근에 탄 노선은 예정 기록만 있는 노선을 넣지 않고, 개수로 자르지 않는다', () async {
    await store.apply(Change(before: const [], after: [_ride('plan', 'c', 'e', '2026-12-24')]));
    expect(await queries.watchRecentLines(today: _today).first, isEmpty);
    expect(await queries.watchRecentLines(today: '2026-12-24').first, ['l']);
    for (var i = 0; i < 60; i++) {
      await db.customInsert(
        "INSERT INTO ride_leg_cache (ride_id, seq, line_id, route_id, km10, resolve_status) VALUES ('plan', ${100 + i}, 'x$i', 'r', 0, 'ok')",
        updates: {db.rideLegCacheTable},
      );
    }
    expect(await queries.watchRecentLines(today: '2026-12-24').first, hasLength(61));
  });

  test('이번 달 새 km는 이번 달에 처음 탄 것이 확실한 구간만 센다. 해·연대만 아는 기록은 매달 되풀이해 세지 않는다', () async {
    await store.apply(Change(before: const [], after: [
      _ride('day', 'a', 'b', '2026-12-05'),
      _ride('year', 'b', 'c', '2026-XX-XX'),
      _ride('decade', 'c', 'd', '202X-XX-XX'),
      _ride('month', 'd', 'e', '2026-12-XX'),
    ]));
    Future<int> fresh(String today) async => newMetersSince(
          network,
          hits: await queries.watchUnitHits(carryover: true, today: today).first,
          since: '${today.substring(0, 7)}-01',
          today: today,
          undated: await queries.watchUndatedUnits(today: today, since: '${today.substring(0, 7)}-01').first,
          carryover: true,
        );
    expect(await fresh('2026-12-31'), 2000);
    expect(await fresh('2027-01-15'), 0);
    expect(await fresh('2029-12-31'), 0);
  });

  test('예정 기록 하나를 더해도 탄 기록의 쿼리는 모두 그대로이고, 그날이 오면 저절로 탄 기록이 된다', () async {
    const trip = TripId('t');
    await store.apply(Change(before: const [], after: [
      Trip(tripId: trip, title: '여행', createdAt: _saved, updatedAt: _saved, deviceId: 'dev'),
      _ride('past', 'a', 'b', '2015-03-14', trip: trip),
      _ride('undated', 'b', 'c', null),
      _visit('v', 'a', '2015-03-14'),
    ]));
    final before = await ridden(_today);
    expect(before['edges'], {1, 2});

    await store.apply(Change(before: const [], after: [
      _ride('plan', 'c', 'e', '2026-12-24', trip: trip),
      // 앞날로 들어온 방문(파일)도 미리 칠하지 않는다
      _visit('vplan', 'e', '2026-12-24'),
    ]));
    expect(await ridden(_today), before);
    // 그 전날까지도 예정이다
    expect(await ridden('2026-12-23'), before);

    // 예정만 따로 보인다
    expect(await queries.watchPlannedEdges(today: _today).first, {3, 4});
    expect((await queries.watchPlannedEdgeLines(today: _today).first).keys.toSet(), {3, 4});
    expect(await queries.watchPlannedSummary(today: _today).first, (rides: 1, km10: 20));
    final trips = await queries.watchTrips(today: _today).first;
    expect((trips.single.rides, trips.single.km10, trips.single.plannedRides, trips.single.plannedKm10), (2, 10, 1, 20));
    // 기록 목록과 역·노선 목록에는 든다(화면이 「예정」으로 보인다)
    expect((await queries.watchRides().first).map((r) => r.rideId.value), contains('plan'));
    expect(await queries.watchRideIdsForLine('l').first, contains(const RideId('plan')));

    // 자정이 지나 그날이 오면 탄 기록이다
    final after = await ridden('2026-12-24');
    expect(after['edges'], {1, 2, 3, 4});
    expect((after['units']! as Map).keys.toSet(), {1, 2, 3, 4});
    expect(after['km'], 40);
    expect(after['visits'], containsAll(['v', 'vplan']));
    expect(after['covering'], containsAll([const RideId('past'), const RideId('plan')]));
    expect(await queries.watchPlannedEdges(today: '2026-12-24').first, isEmpty);
    expect(await queries.watchPlannedSummary(today: '2026-12-24').first, (rides: 0, km10: 0));
  });

  test('날짜만 고쳐 예정이 되거나 풀리면 지켜보는 쿼리가 다시 센다', () async {
    final saved = await store.apply(Change(before: const [], after: [_ride('r', 'a', 'c', '2015-03-14')]));
    final stream = queries.watchRiddenEdges(today: _today);
    final seen = <Set<int>>[];
    final sub = stream.listen(seen.add);
    addTearDown(sub.cancel);
    await pumpEventQueue();
    final ride = saved.after.single as Ride;
    clock += 1000;
    await store.apply(Change(before: [ride], after: [
      ride.edited(dateInput: '2027-01-05', times: null, trainName: null, carNo: null, note: null, fromAlighted: true, toAlighted: true),
    ]));
    await pumpEventQueue();
    expect(seen.first, {1, 2});
    expect(seen.last, isEmpty);
  });

  test('지난 예정: SQL과 Dart가 같은 기록을 고르고, 확인한 날 뒤의 것만 묻는다', () async {
    final late = DateTime.utc(2026, 12, 23).millisecondsSinceEpoch;
    await store.apply(Change(before: const [], after: [
      _ride('due', 'a', 'b', '2026-12-21'),
      _ride('soon', 'b', 'c', '2026-12-22'),
      _ride('old', 'c', 'd', '2015-03-14'),
      _ride('none', 'd', 'e', null),
    ]));
    // 그날 뒤에 적은 기록은 예정이 아니었다
    clock = late;
    await store.apply(Change(before: const [], after: [_ride('after', 'a', 'b', '2026-12-22', at: late)]));
    final rides = await store.allRides();
    for (final (today, ack) in [(_today, null), ('2026-12-22', null), ('2026-12-22', '2026-12-21'), ('2026-12-30', '2026-12-22'), ('2026-12-20', null)]) {
      final sql = await queries.watchPendingGraduatedRides(today: today, ackThrough: ack).first;
      final dart = [
        for (final r in rides)
          if (pendingGraduation(
              dateInput: r.dateInput, createdAt: r.createdAt, updatedAt: r.updatedAt, deleted: r.isDeleted, today: today, ackThrough: ack))
            r.rideId,
      ];
      expect(sql.toSet(), dart.toSet(), reason: '$today / $ack');
    }
    expect(await queries.watchPendingGraduatedRides(today: '2026-12-22', ackThrough: null).first, [const RideId('due'), const RideId('soon')]);
    expect(await queries.watchPendingGraduatedRides(today: '2026-12-22', ackThrough: '2026-12-21').first, [const RideId('soon')]);
  });

  test('구간 끄기는 예정 기록을 자르지 않는다', () async {
    await store.apply(Change(before: const [], after: [
      _ride('past', 'a', 'c', '2015-03-14'),
      _ride('plan', 'a', 'c', '2027-01-05'),
    ]));
    expect(await queries.ridesCovering({1}, carryover: true, today: _today), [const RideId('past')]);
    expect((await queries.ridesCovering({1}, carryover: true, today: '2027-01-05')).toSet(), {const RideId('past'), const RideId('plan')});
  });

  test('구간을 지난 기록의 수는 예정 기록을 세지 않는다', () async {
    await store.apply(Change(before: const [], after: [
      _ride('past', 'a', 'c', '2015-03-14'),
      _ride('undated', 'a', 'b', null),
      _ride('plan', 'a', 'c', '2027-01-05'),
    ]));
    expect(await queries.countRidesOn({1}, today: _today), 2);
    expect(await queries.countRidesOn({1, 2}, today: _today), 2);
    expect(await queries.countRidesOn({1}, today: '2027-01-05'), 3, reason: '그날이 되면 센다');
    expect(await queries.countRidesOn(const {}, today: _today), 0);
  });

  test('확인한 날은 백업에 들고 병합은 늦은 날을 남긴다', () async {
    final settings = SettingStore(db);
    await settings.write(plannedAckSetting, '2026-12-21');
    expect((await store.snapshot()).settings[plannedAckSetting], '2026-12-21');
    BackupContents incoming(String value) => BackupContents(trips: const [], rides: const [], visits: const [], settings: {plannedAckSetting: value});
    await store.merge(incoming('2026-12-01'));
    expect(await settings.read(plannedAckSetting), '2026-12-21');
    await store.merge(incoming('2027-01-02'));
    expect(await settings.read(plannedAckSetting), '2027-01-02');
    await store.merge(incoming('엉터리'));
    expect(await settings.read(plannedAckSetting), '2027-01-02');
    // 파일로 오간다
    final file = BackupFile(
      header: const BackupHeader(userVersion: userSchemaVersion, edition: 'e', appBuild: 1, exportedAt: 0),
      contents: await store.snapshot(),
    );
    final back = BackupFile.decode(file.encode());
    expect(back.contents.settings[plannedAckSetting], '2027-01-02');
  });

  test('여정의 앞뒤 날짜는 그 날짜가 될 수 있는 첫날과 끝날로 견주고, 적힌 정밀도 그대로 보인다', () async {
    Trip trip(String id, int at) => Trip(tripId: TripId(id), title: id, createdAt: at, updatedAt: at, deviceId: 'dev');
    await store.apply(Change(before: const [], after: [
      for (final (i, id) in const ['month', 'decade', 'none', 'mixed', 'later'].indexed) trip(id, _saved + i),
      // 5월의 어느 날과 5월 20일: 끝날은 31일인 「2026-05-XX」가 뒤다
      _ride('m1', 'a', 'b', '2026-05-XX', trip: const TripId('month')),
      _ride('m2', 'b', 'c', '2026-05-20', trip: const TripId('month')),
      _ride('m3', 'c', 'd', '2026-04-30', trip: const TripId('month')),
      _ride('d1', 'a', 'b', '2019-XX-XX', trip: const TripId('decade')),
      _ride('d2', 'b', 'c', '2019-07-01', trip: const TripId('decade')),
      _ride('n1', 'a', 'b', null, trip: const TripId('none')),
      _ride('x1', 'a', 'b', '2026-05-25', trip: const TripId('mixed')),
      _ride('x2', 'b', 'c', null, trip: const TripId('mixed')),
      _ride('l1', 'a', 'b', '2026-06-01', trip: const TripId('later')),
    ]));
    final trips = await queries.watchTrips(today: _today).first;
    expect(
      [for (final t in trips) (t.title, t.firstDate, t.lastDate, t.undatedRides)],
      [
        ('later', '2026-06-01', '2026-06-01', 0),
        ('month', '2026-04-30', '2026-05-XX', 0),
        ('mixed', '2026-05-25', '2026-05-25', 1),
        ('decade', '2019-XX-XX', '2019-XX-XX', 0),
        ('none', null, null, 1),
      ],
    );
  });

  test('내린 역에 닿는 탄 선은 거기서 내린 기록의 것만 잇는다', () async {
    // b에서 내린 기록은 a–b이고, b를 지나기만 한 기록은 a–c다
    await store.apply(Change(before: const [], after: [
      _ride('off', 'a', 'b', '2015-03-14'),
      _ride('plan', 'b', 'c', '2027-03-14'),
    ]));
    Future<Map<String, Set<int>>> at(Set<String> nodes, Set<int> edges) => queries.watchAlightedEdges(today: _today, nodes: nodes, edges: edges).first;
    expect(await at({'b'}, {1, 2}), {'b': {1}}, reason: '예정 기록은 들지 않는다');
    await store.apply(Change(before: const [], after: [_ride('pass', 'a', 'd', '2016-03-14')]));
    expect(await at({'b'}, {1, 2}), {'b': {1}}, reason: '지나기만 한 기록의 b–c는 들지 않는다');
    await store.apply(Change(before: const [], after: [_ride('on', 'b', 'c', '2017-03-14')]));
    expect(await at({'b', 'd'}, {1, 2, 3}), {'b': {1, 2}, 'd': {1, 2, 3}}, reason: '그 역에 닿는지는 부른 쪽이 본다');
    expect(await at(const {}, {1}), isEmpty);
    expect(await at({'b'}, const {}), isEmpty);
  });

  test('되돌리면 백업에 드는 설정도 스냅샷의 값이고, 기기 설정은 그대로다', () async {
    final settings = SettingStore(db);
    await settings.write('theme', 'light');
    await settings.write('device_id', '이 기기');
    final snapshot = await store.snapshot();
    // 병합이 채운 설정과 그 뒤에 바꾼 설정
    await settings.write('theme', 'dark');
    await settings.write('carryover', 'off');
    await settings.write('device_id', '그대로');
    expect((await store.previewRevert(snapshot)).settings, 2);
    await store.revertTo(snapshot);
    expect(await settings.read('theme'), 'light');
    expect(await settings.read('carryover'), isNull);
    expect(await settings.read('device_id'), '그대로');
    expect((await store.previewRevert(snapshot)).settings, 0);
  });
}
