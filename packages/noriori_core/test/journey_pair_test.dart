import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

// 한 번에 기록의 저장 짝·같은 노선 합치기·편집 이웃 짝 (DESIGN §6.1).

JourneyLeg _leg(String line, String route, String from, String to) =>
    JourneyLeg(lineId: line, routeId: route, from: from, to: to, meters: 1000);

RideLeg _rideLeg(String from, String to) => RideLeg(
      seq: 0,
      lineId: const LineId('l'),
      routeId: const RouteId('r'),
      fromNode: NodeId(from),
      toNode: NodeId(to),
      lineLabel: 'l',
      fromLabel: from,
      toLabel: to,
    );

Ride _ride(String id, String from, String to,
        {String? journey = 'j', int seq = 0, int? deletedAt, bool fromAlighted = true, bool toAlighted = true}) =>
    Ride(
      rideId: RideId(id),
      legs: [_rideLeg(from, to)],
      datasetVersion: 'v',
      createdAt: 1,
      updatedAt: 1,
      deviceId: 'd',
      deletedAt: deletedAt,
      journeyId: journey == null ? null : RideId(journey),
      journeySeq: seq,
      fromAlighted: fromAlighted,
      toAlighted: toAlighted,
    );

void main() {
  group('journeyParts', () {
    test('노선이 바뀌는 경계는 앞 기록의 도착·뒤 기록의 출발 짝이고 맨 처음·맨 끝은 승하차', () {
      final legs = [_leg('l1', 'r1', 'a', 'x'), _leg('l2', 'r2', 'x', 'y'), _leg('l3', 'r3', 'y', 'z')];
      final parts = journeyParts(legs, [false, true]);
      expect(parts, hasLength(3));
      expect([for (final p in parts) (p.fromAlighted, p.toAlighted)], [(true, false), (false, true), (true, true)]);
      expect([for (final p in parts) p.transferNodes], [isEmpty, isEmpty, isEmpty]);
    });

    test('이어진 같은 노선 계통 변경은 한 기록의 여러 구간이고, 켜진 경계는 환승한 역', () {
      final legs = [_leg('l1', 'main', 'a', 'x'), _leg('l1', 'branch', 'x', 'b'), _leg('l2', 'r2', 'b', 'c')];
      final on = journeyParts(legs, [true, false]);
      expect(on, hasLength(2));
      expect([for (final leg in on.first.legs) leg.routeId], ['main', 'branch']);
      expect(on.first.transferNodes, ['x']);
      expect((on.first.fromAlighted, on.first.toAlighted), (true, false));
      expect((on.last.fromAlighted, on.last.toAlighted), (false, true));
      // 꺼진 경계는 환승한 역이 아니다(같은 열차로 지났다)
      expect(journeyParts(legs, [false, false]).first.transferNodes, isEmpty);
    });

    test('세 노선 이상에서 합치기와 노선 경계가 섞인다', () {
      final legs = [
        _leg('l1', 'r1', 'a', 'x'),
        _leg('l2', 'r2a', 'x', 'y'),
        _leg('l2', 'r2b', 'y', 'w'),
        _leg('l2', 'r2a', 'w', 'v'),
        _leg('l3', 'r3', 'v', 'z'),
      ];
      final parts = journeyParts(legs, [true, false, true, false]);
      expect([for (final p in parts) p.legs.length], [1, 3, 1]);
      expect(parts[1].transferNodes, ['w']);
      expect([for (final p in parts) (p.fromAlighted, p.toAlighted)], [(true, true), (true, false), (false, true)]);
    });

    test('같은 노선이라도 다른 노드에서 맞닿으면 합치지 않는다', () {
      final legs = [_leg('l1', 'r1', 'a', 'x'), _leg('l1', 'r1b', 'y', 'b')];
      expect(journeyParts(legs, [true]), hasLength(2));
    });

    test('애칭 열차가 같고 내리지 않았으면 노선이 달라도 한 기록이고, 다르거나 내렸으면 같은 노선도 나눈다 (DESIGN §2.13)', () {
      final legs = [_leg('l1', 'r1', 'a', 'x'), _leg('l2', 'r2', 'x2', 'y'), _leg('l2', 'r2', 'y', 'z')];
      List<(int, String?, bool, bool, int)> shape(List<bool> alight, List<String?> trains) => [
            for (final p in journeyParts(legs, alight, trains: trains)) (p.legs.length, p.namedTrainId, p.fromAlighted, p.toAlighted, p.transferNodes.length),
          ];
      expect(shape([false, false], ['t', 't', 't']), [(3, 't', true, true, 0)]);
      expect(shape([false, true], ['t', 't', 't']), [(2, 't', true, true, 0), (1, 't', true, true, 0)], reason: '같은 노선에서 내렸다');
      expect(shape([false, false], ['t', 't', 'u']), [(2, 't', true, false, 0), (1, 'u', false, true, 0)]);
      expect(shape([false, false], ['t', 't', null]), [(2, 't', true, false, 0), (1, null, false, true, 0)]);
      // 열차가 없으면 지금 규칙 그대로다
      expect(shape([false, true], const []), shape([false, true], [null, null, null]));
      expect(shape([false, true], const []), [(1, null, true, false, 0), (2, null, false, true, 1)]);
      expect(journeyParts(legs, [false, false], trains: ['t', 't', 't']).single.draft(dateInput: null).namedTrainId, 't');
    });

    test('경유에서 쪼갠 두 구간은 열차가 같을 때만 붙인다', () {
      final legs = [_leg('l1', 'r1', 'a', 'x'), _leg('l1', 'r1', 'x', 'b')];
      const splits = [ViaSplit(0, glue: true, change: false)];
      expect(journeyParts(legs, [false], viaSplits: splits, trains: ['t', 't']).single.legs.single.to, 'b');
      expect(journeyParts(legs, [false], viaSplits: splits, trains: ['t', null]), hasLength(2));
    });

    test('경계 수가 맞지 않으면 받지 않는다', () {
      expect(() => journeyParts([_leg('l1', 'r1', 'a', 'x')], [true]), throwsArgumentError);
    });
  });

  group('journeyNeighbor', () {
    String group(String node) => node == 'x2' ? 'x' : node;

    test('같은 묶음에서 바꾼 끝과 맞닿은 기록이 하나면 그것', () {
      final after = _ride('a', 'p', 'x', seq: 1);
      final next = _ride('b', 'x2', 'q', seq: 2);
      final prev = _ride('c', 'o', 'p');
      expect(journeyNeighbor(after, [after, next, prev], toEnd: true, groupOf: group)?.rideId, 'b');
      expect(journeyNeighbor(after, [after, next, prev], toEnd: false, groupOf: group)?.rideId, 'c');
    });

    test('나누기 조각처럼 후보가 둘이면 바꾸지 않는다', () {
      final after = _ride('a', 'p', 'x');
      final siblings = [after, _ride('b', 'x', 'q', seq: 1), _ride('b2', 'x', 'r', seq: 1)];
      expect(journeyNeighbor(after, siblings, toEnd: true, groupOf: group), isNull);
    });

    test('세 구간 고리(A→B→C→A)는 묶음 차례로 바로 옆만 이웃이고, 처음 출발과 마지막 도착은 짝이 아니다', () {
      final ab = _ride('a', 'A', 'B');
      final bc = _ride('b', 'B', 'C', seq: 1);
      final ca = _ride('c', 'C', 'A', seq: 2);
      final all = [ca, ab, bc];
      String? of(Ride ride, {required bool toEnd}) => journeyNeighbor(ride, all, toEnd: toEnd, groupOf: group)?.rideId.value;
      expect([of(ab, toEnd: true), of(bc, toEnd: true), of(ca, toEnd: true)], ['b', 'c', null]);
      expect([of(ab, toEnd: false), of(bc, toEnd: false), of(ca, toEnd: false)], [null, 'a', 'b']);
    });

    test('같은 역을 두 번 지나는 여정은 떨어진 기록이 아니라 바로 옆 기록이 이웃이다', () {
      // p→x, x→q, q→x, x→r: 첫 기록의 도착은 둘째 출발과만 맞닿는다(넷째 출발도 x다)
      final rides = [_ride('a', 'p', 'x'), _ride('b', 'x', 'q', seq: 1), _ride('c', 'q', 'x', seq: 2), _ride('d', 'x', 'r', seq: 3)];
      expect(journeyNeighbor(rides[0], rides, toEnd: true, groupOf: group)?.rideId, 'b');
      expect(journeyNeighbor(rides[3], rides, toEnd: false, groupOf: group)?.rideId, 'c');
    });

    test('다른 묶음·지운 기록·묶음 없는 기록은 이웃이 아니다', () {
      final after = _ride('a', 'p', 'x');
      expect(journeyNeighbor(after, [_ride('b', 'x', 'q', journey: 'other')], toEnd: true, groupOf: group), isNull);
      expect(journeyNeighbor(after, [_ride('b', 'x', 'q', deletedAt: 5)], toEnd: true, groupOf: group), isNull);
      expect(journeyNeighbor(_ride('a', 'p', 'x', journey: null), [_ride('b', 'x', 'q')], toEnd: true, groupOf: group), isNull);
    });
  });

  group('journeyNeighborEdits', () {
    String group(String node) => node;

    test('바꾼 끝마다 이웃의 반대쪽 끝을 같은 값으로 바꾼다', () {
      final before = _ride('a', 'p', 'x');
      final after = _ride('a', 'p', 'x', toAlighted: false);
      final next = _ride('b', 'x', 'q');
      final edits = journeyNeighborEdits(before, after, [after, next], groupOf: group, now: 9);
      expect(edits, hasLength(1));
      final (old, changed) = edits.single;
      expect(old, same(next));
      expect((changed.fromAlighted, changed.toAlighted, changed.updatedAt), (false, true, 9));
    });

    test('처음과 끝이 같은 역인 두 기록은 가운데 역의 승하차만 함께 바뀐다', () {
      // p→x, x→p 두 기록 묶음: a의 도착은 b의 출발과 맞닿는다. a의 출발(여정의 처음)과 b의 도착(여정의 끝)은 서로 다른 승하차다
      final before = _ride('a', 'p', 'x');
      final after = _ride('a', 'p', 'x', fromAlighted: false, toAlighted: false);
      final other = _ride('b', 'x', 'p', seq: 1);
      final edits = journeyNeighborEdits(before, after, [after, other], groupOf: group, now: 9);
      expect(edits, hasLength(1), reason: '여정의 끝은 바꾸지 않는다');
      final (old, changed) = edits.single;
      expect(old, same(other));
      expect((changed.fromAlighted, changed.toAlighted), (false, true));
    });

    test('끝을 바꾸지 않았거나 이웃이 없으면 빈 목록', () {
      final ride = _ride('a', 'p', 'x');
      expect(journeyNeighborEdits(ride, ride, [ride, _ride('b', 'x', 'q')], groupOf: group, now: 9), isEmpty);
      final after = _ride('a', 'p', 'x', toAlighted: false);
      expect(journeyNeighborEdits(ride, after, [after], groupOf: group, now: 9), isEmpty);
    });
  });
}
