import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

const _always = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);

/// 곧은 노선 a-b-c-d. 칸마다 1 km다.
Network _line() {
  const nodes = ['a', 'b', 'c', 'd'];
  final edges = [for (var i = 0; i + 1 < nodes.length; i++) (id: '${nodes[i]}${nodes[i + 1]}', n: i + 1, from: nodes[i], to: nodes[i + 1])];
  return Network(
    NetworkData(
      routes: const [NetRoute(id: 'rl', lineId: 'l', role: 'main', fromNode: 'a', toNode: 'd', closed: false)],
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

Ride _ride(String id, String from, String to) => Ride(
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
      createdAt: 100,
      updatedAt: 100,
      deviceId: 'dev',
      dateInput: '2020-01-02',
      importSource: 'file.csv',
      importRaw: 'raw line',
    );

void main() {
  late UserDb db;
  late RecordStore store;
  late RecordQueries queries;
  final network = _line();
  var clock = 1000;

  setUp(() {
    final dir = Directory.systemTemp.createTempSync('split-ride');
    addTearDown(() => dir.deleteSync(recursive: true));
    db = UserDb(openDirect(File('${dir.path}/user.sqlite')));
    addTearDown(db.close);
    clock = 1000;
    store = RecordStore(db, interpreter: RideInterpreter(network), now: () => clock);
    queries = RecordQueries(db);
  });

  test('기록 나누기는 한 변경이고 되돌리기 한 번이면 나누기 전 기록 하나로 돌아온다', () async {
    final saved = await store.apply(Change(before: const [], after: [_ride('r', 'a', 'd')]));
    final whole = saved.after.single as Ride;
    var next = 0;
    final done = splitRide(
      whole,
      network,
      cutAt: {1, 2},
      alightAtCuts: true,
      nameOf: (node) => node.toUpperCase(),
      newId: () => 'p-${next++}',
      now: clock,
    ) as CutDone;
    clock = 2000;
    final change = await store.apply(Change(before: [done.before], after: done.after));
    final live = await queries.watchRideIdsForLine('l').first;
    expect(live, {const RideId('r'), const RideId('p-0'), const RideId('p-1')});
    expect((await store.ride(const RideId('r')))!.legs.single.toNode.value, 'b');
    expect((await store.ride(const RideId('p-1')))!.importRaw, isNull);
    // 나눈 뒤에도 탄 구간은 그대로다
    expect(await queries.watchRiddenEdges(today: '2100-01-01').first, {1, 2, 3});

    clock = 3000;
    await store.apply(change.undo(now: clock));
    expect(await queries.watchRideIdsForLine('l').first, {const RideId('r')});
    final back = (await store.ride(const RideId('r')))!;
    expect((back.legs.single.fromNode.value, back.legs.single.toNode.value), ('a', 'd'));
    expect(back.importRaw, 'raw line');
    expect((await store.ride(const RideId('p-0')))!.isDeleted, isTrue);
    expect((await store.ride(const RideId('p-1')))!.isDeleted, isTrue);
  });

  test('고치는 기록을 뺀 탄 구간과 탄 단위', () async {
    await store.apply(Change(before: const [], after: [_ride('edit', 'a', 'c'), _ride('other', 'b', 'c')]));
    expect(await queries.watchRiddenEdges(today: '2100-01-01').first, {1, 2});
    expect(await queries.watchRiddenEdges(today: '2100-01-01', excludeRideId: const RideId('edit')).first, {2});
    expect((await queries.watchUnitHits(carryover: true, today: '2100-01-01', excludeRideId: const RideId('edit')).first).keys, {2});
    expect((await queries.watchUnitHits(carryover: true, today: '2100-01-01').first).keys, {1, 2});
    expect(await queries.watchRiddenEdges(today: '2100-01-01', excludeRideId: const RideId('none')).first, {1, 2});
  });

  // 구간만 빼고 역은 남기면, 기록 수정에서 고르기를 지워도 고치는 기록의 역이 「탄 역」으로 남았다 (v1.0.4 시뮬레이터 시험 2026-12-21)
  test('고치는 기록을 뺀 탄 역과 승하차한 역', () async {
    await store.apply(Change(before: const [], after: [_ride('edit', 'a', 'c'), _ride('other', 'b', 'c')]));
    expect(await queries.watchRiddenNodes(today: '2100-01-01').first, {'a', 'b', 'c'});
    expect(await queries.watchAlightedNodes(today: '2100-01-01').first, {'a', 'b', 'c'});
    expect(await queries.watchRiddenNodes(today: '2100-01-01', excludeRideId: const RideId('edit')).first, {'b', 'c'});
    expect(await queries.watchAlightedNodes(today: '2100-01-01', excludeRideId: const RideId('edit')).first, {'b', 'c'});
    expect(await queries.watchRiddenNodes(today: '2100-01-01', excludeRideId: const RideId('none')).first, {'a', 'b', 'c'});
  });
}
