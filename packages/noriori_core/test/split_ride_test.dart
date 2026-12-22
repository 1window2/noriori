import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

import 'ride_cut_test.dart' show attr, leg, ongoing, relocated, ride, sample, stop, unit;

/// 두 노선이 같은 역의 다른 노드에서 이어진다: A 노선 a1-a2-s1, B 노선 s2-b1. s1·s2는 한 역(長崎 住吉 꼴).
/// [a2Stops]가 거짓이면 a2는 2021년에 여는 역이다(그 전 날짜의 기록에서는 지나기만 한다). [a2Closed]면 1990년에 없어진 역이다.
Network onward({bool a2Stops = true, bool a2Closed = false}) {
  const edges = {'e1': ('a1', 'a2', 21, 'A'), 'e2': ('a2', 's1', 22, 'A'), 'e3': ('s2', 'b1', 23, 'B')};
  return Network(
    NetworkData(
      routes: const [
        NetRoute(id: 'ra', lineId: 'A', role: 'main', fromNode: 'a1', toNode: 's1', closed: false),
        NetRoute(id: 'rb', lineId: 'B', role: 'main', fromNode: 's2', toNode: 'b1', closed: false),
      ],
      edges: [
        for (final MapEntry(:key, :value) in edges.entries)
          NetEdge(id: key, n: value.$3, from: value.$1, to: value.$2, meters: 1000),
      ],
      routeEdges: const [
        NetRouteEdge(routeId: 'ra', seq: 1, edgeId: 'e1'),
        NetRouteEdge(routeId: 'ra', seq: 2, edgeId: 'e2'),
        NetRouteEdge(routeId: 'rb', seq: 1, edgeId: 'e3'),
      ],
      stops: [
        stop('ra', 1, 'a1'),
        if (a2Closed)
          const NetStop(
            routeId: 'ra',
            seq: 2,
            node: 'a2',
            kmCum: 2,
            isStop: true,
            period: NetPeriod.fromRow(fromLo: '1950-01-01', fromHi: '1950-01-01', toLo: '1990-03-31', toHi: '1990-03-31'),
          )
        else if (a2Stops)
          stop('ra', 2, 'a2')
        else
          const NetStop(
            routeId: 'ra',
            seq: 2,
            node: 'a2',
            kmCum: 2,
            isStop: true,
            period: NetPeriod.fromRow(fromLo: '2021-01-01', fromHi: '2021-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate),
          ),
        stop('ra', 3, 's1'),
        stop('rb', 1, 's2'),
        stop('rb', 2, 'b1'),
      ],
      attrs: [for (final MapEntry(:key, :value) in edges.entries) attr(key, value.$4)],
      lives: [for (final e in edges.keys) NetLife(edgeId: e, suspended: false, period: ongoing)],
      units: [for (final MapEntry(:key, :value) in edges.entries) unit(value.$3, key, value.$4, 1000)],
      publicNodes: const {'a1', 'a2', 's1', 's2', 'b1'},
      nodeGroups: const {'s1': 'g-s', 's2': 'g-s'},
    ),
  );
}

/// 올가미: 줄기 a-b, 한 방향 고리 b→c→d→b (神戸 ポートアイランド線, ユーカリが丘線 꼴).
Network lasso() {
  const edges = {'ab': ('a', 'b', 31), 'bc': ('b', 'c', 32), 'cd': ('c', 'd', 33), 'db': ('d', 'b', 34)};
  return Network(
    NetworkData(
      routes: const [NetRoute(id: 'rl', lineId: 'L', role: 'main', fromNode: 'a', toNode: 'b', closed: true)],
      edges: [
        for (final MapEntry(:key, :value) in edges.entries) NetEdge(id: key, n: value.$3, from: value.$1, to: value.$2, meters: 1000),
      ],
      routeEdges: [for (final (at, id) in edges.keys.indexed) NetRouteEdge(routeId: 'rl', seq: at + 1, edgeId: id)],
      stops: [for (final (at, node) in const ['a', 'b', 'c', 'd', 'b'].indexed) stop('rl', at + 1, node)],
      oneWays: [
        for (final id in const ['bc', 'cd', 'db']) NetOneWay(routeId: 'rl', edgeId: id, from: edges[id]!.$1, to: edges[id]!.$2, period: ongoing),
      ],
      attrs: [for (final id in edges.keys) attr(id, 'L')],
      lives: [for (final id in edges.keys) NetLife(edgeId: id, suspended: false, period: ongoing)],
      units: [for (final MapEntry(:key, :value) in edges.entries) unit(value.$3, key, 'L', 1000)],
      publicNodes: const {'a', 'b', 'c', 'd'},
      nodeGroups: const {},
    ),
  );
}

CutOutcome split(Network network, Ride target, Set<int> at, {bool alight = false}) {
  var next = 0;
  return splitRide(
    target,
    network,
    cutAt: at,
    alightAtCuts: alight,
    nameOf: (node) => 'n:$node',
    newId: () => 's-${next++}',
    now: 500,
  );
}

(String, String) ends(Ride r) => (r.legs.first.fromNode.value, r.legs.last.toNode.value);

Set<int> edgesOf(Network network, Ride r) => {for (final hit in RideInterpreter(network).ride(r).edges) hit.edge};

void main() {
  group('올가미 노선의 줄기 조각', () {
    // 고리를 seqUp으로 돌고 줄기로 나오면(d→b→a) 줄기 b→a의 역 차례는 거꾸로다. 고리의 방향을 줄기 조각과 견주면 나눌 수 없었다
    test('고리에서 줄기로 나오는 기록을 갈림 역에서 나눈다', () {
      final network = lasso();
      final target = ride([leg(0, 'rl', 'L', 'd', 'a', direction: seqUp)]);
      expect(RideInterpreter(network).ride(target).edges.map((e) => e.edge), [34, 31]);
      final outcome = split(network, target, {1});
      expect(outcome, isA<CutDone>());
      final after = (outcome as CutDone).after;
      expect(after.map(ends), [('d', 'b'), ('b', 'a')]);
      expect(after.map((r) => edgesOf(network, r)), [{34}, {31}]);
    });

    test('줄기만 지나는 구간은 적힌 방향이 어느 쪽이든 펼친다', () {
      final resolver = RouteResolver(lasso());
      for (final direction in const [null, seqUp, seqDown]) {
        for (final (from, to) in const [('a', 'b'), ('b', 'a')]) {
          final got = resolver.record('rl', from, to, direction: direction);
          expect((got.status, got.edges.join(' ')), (ResolveStatus.ok, 'ab'), reason: '$from→$to $direction');
        }
      }
    });

    test('고리를 지나는 구간은 여전히 다니는 방향만 받는다', () {
      final resolver = RouteResolver(lasso());
      expect(resolver.record('rl', 'a', 'c', direction: seqUp).edges, ['ab', 'bc']);
      expect(resolver.record('rl', 'a', 'c', direction: seqDown).status, ResolveStatus.invalid);
    });
  });

  final network = sample();

  group('후보 역', () {
    test('끝 역과 숨은 노드는 빠지고 자리 번호는 펼친 칸 수다', () {
      final found = splittableStops(ride([leg(0, 'rl', 'l', 'a', 'd')], date: '2020-01-02'), network);
      expect([for (final s in found.stops) (s.index, s.node)], [(1, 'b'), (3, 'c')]);
      expect([for (final s in found.stops) s.meters], [1000, 6000]);
      expect(found.meters, 10000);
      expect(found.stops.every((s) => s.canCut && !s.isLineBoundary), isTrue);
    });

    test('숨은 노드의 노선 경계는 후보가 아니고 센다', () {
      final found = splittableStops(ride([leg(0, 'rl', 'l', 'b', 'h'), leg(1, 'rm', 'm', 'h', 'p')]), network);
      expect(found.stops, isEmpty);
      expect(found.hiddenLineBoundaries, 1);
    });

    test('같은 역의 다른 노드로 이어지는 경계는 끊는 자리 하나다', () {
      final net = onward();
      final found = splittableStops(ride([leg(0, 'ra', 'A', 'a1', 's1'), leg(1, 'rb', 'B', 's2', 'b1')], transfers: ['s2']), net);
      expect([for (final s in found.stops) (s.index, s.node, s.onward)], [(1, 'a2', null), (2, 's1', 's2')]);
      expect(found.stops.last.isLineBoundary, isTrue);
      expect(found.stops.last.isTransfer, isTrue);
    });

    test('여러 바퀴는 같은 역도 자리마다 따로이고 몇 번째인지 센다', () {
      final laps = ride([
        leg(0, 'rr', 'r', 'x', 'x', direction: seqDown),
        leg(1, 'rr', 'r', 'x', 'x', direction: seqDown),
      ]);
      final found = splittableStops(laps, network);
      expect(found.stops, hasLength(5));
      final again = found.stops.singleWhere((s) => s.node == 'x');
      expect((again.index, again.occurrence), (3, 2));
      expect([for (final s in found.stops) s.occurrence], [1, 1, 2, 2, 2]);
    });

    // 2026년 小田急 기록의 나누기에 오래전 없어진 옛 南新宿가 나왔다 (v1.0.4 시뮬레이터 시험 2026-12-21)
    test('날짜를 아는 기록은 그날 없던 역(없어진 역·아직 열지 않은 역)을 후보로 내놓지 않고, 날짜 모름은 다 보인다', () {
      List<String> nodes(Network net, String? date) =>
          [for (final s in splittableStops(ride([leg(0, 'ra', 'A', 'a1', 's1')], date: date), net).stops) s.node];
      final closed = onward(a2Closed: true);
      expect(nodes(closed, '2026-12-01'), isEmpty);
      expect(nodes(closed, '1980-05-01'), ['a2']);
      expect(nodes(closed, null), ['a2']);
      // 달만 아는 날짜가 폐지일을 걸치면 그날 있었을 수 있다
      expect(nodes(closed, '1990-03-XX'), ['a2']);
      final opening = onward(a2Stops: false);
      expect(nodes(opening, '2020-01-02'), isEmpty);
      expect(nodes(opening, '2022-01-02'), ['a2']);
      // 그날 없는 노선 경계는 숨은 노드처럼 센다
      final boundary = splittableStops(ride([leg(0, 'ra', 'A', 'a1', 'a2'), leg(1, 'ra', 'A', 'a2', 's1')], date: '2026-12-01'), closed);
      expect(boundary.stops, isEmpty);
    });

    test('한 방향 정차역은 끊을 수 없는 까닭이 붙는다', () {
      final net = sample(stopDirections: [
        const NetStopDirection(routeId: 'rl', node: 'c', direction: seqDown, period: ongoing),
      ]);
      final target = ride([leg(0, 'rl', 'l', 'a', 'd')]);
      final c = splittableStops(target, net).stops.singleWhere((s) => s.node == 'c');
      expect(c.block, CutBlock.noStop);
      expect((split(net, target, {c.index}) as CutBlocked).reason, CutBlock.noStop);
    });
  });

  group('나누기', () {
    test('세 조각: 첫 조각이 원래 ID, 나머지는 새 ID, 원문은 버리고 나머지 열은 복사한다', () {
      final done = split(network, ride([leg(0, 'rl', 'l', 'a', 'd')], date: '2020-01-02'), {1, 3}) as CutDone;
      expect([for (final r in done.after) r.rideId.value], ['ride', 's-0', 's-1']);
      expect([for (final r in done.after) ends(r)], [('a', 'b'), ('b', 'c'), ('c', 'd')]);
      expect([for (final r in done.after) r.createdAt], [100, 111, 122]);
      for (final piece in done.after) {
        expect(piece.isDeleted, isFalse);
        expect(piece.importRaw, isNull);
        expect(piece.importSource, 'file.csv');
        expect((piece.tripId?.value, piece.dateInput, piece.times, piece.trainName, piece.carNo, piece.note),
            ('trip', '2020-01-02', '09:00', '열차', '3', '메모'));
        expect((piece.datasetVersion, piece.updatedAt), ('v1', 500));
      }
      expect(done.after[1].legs.single.fromLabel, 'n:b');
      expect(done.after[1].legs.single.toLabel, 'n:c');
      expect(done.after.first.legs.single.fromLabel, 'A', reason: '원래 끝의 이름은 그대로다');
      expect([for (final r in done.after) edgesOf(network, r)], [{1}, {2, 3}, {4}]);
    });

    test('나눈 역에서 내림을 끄면 통과, 켜면 내린 역이다', () {
      final target = ride([leg(0, 'rl', 'l', 'a', 'd')], date: '2020-01-02');
      final passed = (split(network, target, {1, 3}) as CutDone).after;
      expect([for (final r in passed) (r.fromAlighted, r.toAlighted)], [(true, false), (false, false), (false, true)]);
      final alighted = (split(network, target, {1, 3}, alight: true) as CutDone).after;
      expect([for (final r in alighted) (r.fromAlighted, r.toAlighted)], [(true, true), (true, true), (true, true)]);
    });

    test('그날 서지 않는 역에서 나누면 내림을 켜도 통과다', () {
      final net = onward(a2Stops: false);
      final done = split(net, ride([leg(0, 'ra', 'A', 'a1', 's1')], date: '2020-01-02'), {1}, alight: true) as CutDone;
      expect([for (final r in done.after) (r.fromAlighted, r.toAlighted)], [(true, false), (false, true)]);
    });

    test('환승한 역: 끊는 역은 빠지고 내린 끝이 되며, 나머지는 안쪽 역인 조각에만 남는다', () {
      final target = ride([leg(0, 'rl', 'l', 'a', 'd')], transfers: ['b', 'c']);
      final [front, back] = (split(network, target, {1}) as CutDone).after;
      expect(front.transferNodes, isEmpty);
      expect(back.transferNodes, [const NodeId('c')]);
      expect((front.toAlighted, back.fromAlighted), (true, true), reason: '환승한 역은 내림을 꺼도 내린 끝이다');
    });

    test('같은 역의 다른 노드 경계에서 나누면 앞은 닿은 노드, 뒤는 떠난 노드에서 시작한다', () {
      final net = onward();
      final [front, back] = (split(net, ride([leg(0, 'ra', 'A', 'a1', 's1'), leg(1, 'rb', 'B', 's2', 'b1')]), {2}) as CutDone).after;
      expect((ends(front), ends(back)), (('a1', 's1'), ('s2', 'b1')));
    });

    test('운행 계통은 한 노선만 남는 조각에서 지우고 두 노선이면 둔다', () {
      final net = onward();
      final serviced = ride([leg(0, 'ra', 'A', 'a1', 's1'), leg(1, 'rb', 'B', 's2', 'b1')]);
      final withService = Ride(
        rideId: serviced.rideId,
        legs: serviced.legs,
        datasetVersion: serviced.datasetVersion,
        createdAt: serviced.createdAt,
        updatedAt: serviced.updatedAt,
        deviceId: serviced.deviceId,
        serviceId: const ServiceId('svc'),
      );
      final [front, back] = (split(net, withService, {1}) as CutDone).after;
      expect(front.serviceId, isNull);
      expect(back.serviceId?.value, 'svc');
      expect(back.legs.map((l) => l.lineId.value), ['A', 'B']);
    });

    test('여러 바퀴를 바퀴 경계에서 나누면 한 바퀴씩이고 두 번째 지난 역에서도 나뉜다', () {
      final laps = ride([
        leg(0, 'rr', 'r', 'x', 'x', direction: seqDown),
        leg(1, 'rr', 'r', 'x', 'x', direction: seqDown),
      ]);
      final [first, second] = (split(network, laps, {3}) as CutDone).after;
      expect(first.legs.single.fromNode.value, 'x');
      expect(second.legs.single.direction, seqDown);
      expect(edgesOf(network, first), {6, 7, 8});
      expect(edgesOf(network, second), {6, 7, 8});
      final stops = splittableStops(laps, network).stops;
      final later = stops.where((s) => s.occurrence == 2 && s.node != 'x').first;
      final [head, tail] = (split(network, laps, {later.index}) as CutDone).after;
      expect(head.legs, hasLength(2));
      expect(ends(head), ('x', later.node));
      expect(ends(tail), (later.node, 'x'));
    });

    test('날짜 없는 기록의 조각은 원래 지난 이설 선형을 날짜로 지킨다', () {
      final moved = relocated();
      final whole = ride([leg(0, 'rv', 'v', 'e', 'k')]);
      final f = splittableStops(whole, moved).stops.singleWhere((s) => s.node == 'f');
      final [front, back] = (split(moved, whole, {f.index}) as CutDone).after;
      expect(front.legs.single.resolveAsOf, isNull);
      expect(back.legs.single.resolveAsOf, '1970-01-01');
      expect(edgesOf(moved, back), {12, 15});
    });

    test('자정 바로 앞에 만든 기록은 조각이 전날로 넘어가지 않게 앞으로 당긴다', () {
      final c = DateTime.utc(2020, 1, 1, 14, 59, 59, 999).millisecondsSinceEpoch; // JST 23:59:59.999
      final base = ride([leg(0, 'rl', 'l', 'a', 'd')]);
      final late = Ride(
        rideId: base.rideId,
        legs: base.legs,
        datasetVersion: base.datasetVersion,
        createdAt: c,
        updatedAt: c,
        deviceId: base.deviceId,
      );
      final pieces = (split(network, late, {1, 3}) as CutDone).after;
      expect([for (final r in pieces) r.createdAt], [c - 22, c - 11, c]);
      expect({for (final r in pieces) jstDate(r.createdAt)}, {jstDate(c)});
    });

    test('나눌 자리가 없거나 범위 밖이면 그대로 둔다', () {
      final target = ride([leg(0, 'rl', 'l', 'a', 'd')]);
      expect(split(network, target, const {}), isA<CutMissed>());
      expect(split(network, target, {0, 4}), isA<CutMissed>());
    });

    test('숨은 노드에서는 나누지 않는다', () {
      final target = ride([leg(0, 'rl', 'l', 'a', 'd')]);
      expect((split(network, target, {2}) as CutBlocked).reason, CutBlock.hiddenNode);
    });

    test('되돌리기 한 번이면 원래 기록 하나로 돌아오고 새 조각은 삭제 표시다', () {
      final target = ride([leg(0, 'rl', 'l', 'a', 'd')]);
      final done = split(network, target, {1, 3}) as CutDone;
      final undone = Change(before: [done.before], after: done.after).undo(now: 900);
      expect(undone.after.first, same(target));
      expect([for (final row in undone.after.skip(1)) row.deletedAt], [900, 900]);
    });
  });

  test('미리 보기는 조각마다 끝 역과 거리, 새로 내린 역의 수를 준다', () {
    final target = ride([leg(0, 'rl', 'l', 'a', 'd')], date: '2020-01-02', transfers: ['c']);
    final preview = previewSplit(target, network, cutAt: {1, 3}, alightAtCuts: true);
    expect([for (final p in preview.pieces) (p.from, p.to, p.meters)], [('a', 'b', 1000), ('b', 'c', 5000), ('c', 'd', 4000)]);
    expect(preview.addedAlighted, 1, reason: '환승한 역 c는 원래 내린 역이다');
    expect(previewSplit(target, network, cutAt: {2}, alightAtCuts: false).block, CutBlock.hiddenNode);
  });
}
