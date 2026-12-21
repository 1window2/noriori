import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

// 한 번에 기록의 저장 짝·같은 노선 합치기·편집 이웃 짝 (DESIGN §6.1, v1.0.5 설계 §3.6·§12.2).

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

Ride _ride(String id, String from, String to, {String? journey = 'j', int? deletedAt}) => Ride(
      rideId: RideId(id),
      legs: [_rideLeg(from, to)],
      datasetVersion: 'v',
      createdAt: 1,
      updatedAt: 1,
      deviceId: 'd',
      deletedAt: deletedAt,
      journeyId: journey == null ? null : RideId(journey),
      journeySeq: 0,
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

    test('이어진 같은 노선 계통 변경은 한 기록의 여러 구간이고, 켜진 경계는 갈아탄 역', () {
      final legs = [_leg('l1', 'main', 'a', 'x'), _leg('l1', 'branch', 'x', 'b'), _leg('l2', 'r2', 'b', 'c')];
      final on = journeyParts(legs, [true, false]);
      expect(on, hasLength(2));
      expect([for (final leg in on.first.legs) leg.routeId], ['main', 'branch']);
      expect(on.first.transferNodes, ['x']);
      expect((on.first.fromAlighted, on.first.toAlighted), (true, false));
      expect((on.last.fromAlighted, on.last.toAlighted), (false, true));
      // 꺼진 경계는 갈아탄 역이 아니다(같은 열차로 지났다)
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

    test('경계 수가 맞지 않으면 받지 않는다', () {
      expect(() => journeyParts([_leg('l1', 'r1', 'a', 'x')], [true]), throwsArgumentError);
    });
  });

  group('journeyNeighbor', () {
    String group(String node) => node == 'x2' ? 'x' : node;

    test('같은 묶음에서 바꾼 끝과 맞닿은 기록이 하나면 그것', () {
      final after = _ride('a', 'p', 'x');
      final next = _ride('b', 'x2', 'q');
      final prev = _ride('c', 'o', 'p');
      expect(journeyNeighbor(after, [after, next, prev], toEnd: true, groupOf: group)?.rideId, 'b');
      expect(journeyNeighbor(after, [after, next, prev], toEnd: false, groupOf: group)?.rideId, 'c');
    });

    test('나누기 조각처럼 후보가 둘이면 바꾸지 않는다', () {
      final after = _ride('a', 'p', 'x');
      final siblings = [after, _ride('b', 'x', 'q'), _ride('b2', 'x', 'r')];
      expect(journeyNeighbor(after, siblings, toEnd: true, groupOf: group), isNull);
    });

    test('다른 묶음·지운 기록·묶음 없는 기록은 이웃이 아니다', () {
      final after = _ride('a', 'p', 'x');
      expect(journeyNeighbor(after, [_ride('b', 'x', 'q', journey: 'other')], toEnd: true, groupOf: group), isNull);
      expect(journeyNeighbor(after, [_ride('b', 'x', 'q', deletedAt: 5)], toEnd: true, groupOf: group), isNull);
      expect(journeyNeighbor(_ride('a', 'p', 'x', journey: null), [_ride('b', 'x', 'q')], toEnd: true, groupOf: group), isNull);
    });
  });
}
