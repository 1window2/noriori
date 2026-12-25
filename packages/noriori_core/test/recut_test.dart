import 'dart:math';

import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

import 'ride_cut_test.dart' show attr, ongoing, stop, unit;

// 이미 나눈 조각을 다시 나누기 (ARCHITECTURE §3.4). 조각의 만든 시각은 겹치지 않고, 한 번에 기록의 하위는 탄 차례를 지킨다.

const _stations = 60;

/// 역 60개짜리 한 노선. 역 번호가 곧 탄 차례다.
Network _line() {
  String at(int i) => 's${i.toString().padLeft(2, '0')}';
  const edges = _stations - 1;
  return Network(NetworkData(
    routes: [NetRoute(id: 'rl', lineId: 'l', role: 'main', fromNode: at(0), toNode: at(edges), closed: false)],
    edges: [for (var i = 0; i < edges; i++) NetEdge(id: 'e$i', n: i + 1, from: at(i), to: at(i + 1), meters: 1000)],
    routeEdges: [for (var i = 0; i < edges; i++) NetRouteEdge(routeId: 'rl', seq: i + 1, edgeId: 'e$i')],
    stops: [for (var i = 0; i < _stations; i++) stop('rl', i + 1, at(i))],
    attrs: [for (var i = 0; i < edges; i++) attr('e$i', 'l')],
    lives: [for (var i = 0; i < edges; i++) NetLife(edgeId: 'e$i', suspended: false, period: ongoing)],
    units: [for (var i = 0; i < edges; i++) unit(i + 1, 'e$i', 'l', 1000)],
    publicNodes: {for (var i = 0; i < _stations; i++) at(i)},
    nodeGroups: const {},
  ));
}

const _saved = 1700000000000;

/// 저장소처럼 행을 들고 나누기를 그대로 쓴다.
final class _Book {
  _Book({required this.journey, int at = _saved, this.seed = 1}) : random = Random(seed) {
    final id = RideId(_newId(at));
    rows[id] = Ride(
      rideId: id,
      datasetVersion: '',
      createdAt: at,
      updatedAt: at,
      deviceId: 'd',
      dateInput: '2023-11-10',
      journeyId: journey ? id : null,
      journeySeq: journey ? 0 : null,
      legs: [
        const RideLeg(
          seq: 0,
          lineId: LineId('l'),
          routeId: RouteId('rl'),
          fromNode: NodeId('s00'),
          toNode: NodeId('s59'),
          lineLabel: '',
          fromLabel: '',
          toLabel: '',
        ),
      ],
    );
  }

  final bool journey;
  final int seed;
  final Random random;
  final rows = <RideId, Ride>{};
  var clock = _saved + 60000;
  var movedRows = 0;

  String _newId(int millis) => uuidV7(millis: millis, randomBytes: [for (var i = 0; i < 10; i++) random.nextInt(256)]);

  void _write(CutOutcome outcome) {
    final done = outcome as CutDone;
    movedRows += done.moved.length;
    for (final ride in [...done.after, for (final m in done.moved) m.after]) {
      rows[ride.rideId] = ride;
    }
    clock += 60000;
  }

  List<Ride> _kin(Ride ride) => [for (final row in rows.values) if (isCutKin(ride, row)) row];

  void split(Ride ride, Set<int> at) => _write(splitRide(ride, _network,
      cutAt: at, alightAtCuts: true, nameOf: (n) => n, newId: () => _newId(clock), now: clock, kin: _kin(ride)));

  void turnOff(Ride ride, Set<int> units) => _write(cutSection(ride, _network,
      offUnits: units, carryover: true, nameOf: (n) => n, newId: () => _newId(clock), now: clock, kin: _kin(ride)));

  List<Ride> get ordered => rows.values.toList()..sort(compareJourneyMembers);

  /// 탄 차례대로, 빈틈없이 처음부터 끝까지 서는가(휴지통의 끈 조각 포함).
  void expectInOrder(String why) {
    expect([for (final ride in ordered) from(ride)], [0, for (final ride in ordered.take(rows.length - 1)) to(ride)], reason: why);
    expect(to(ordered.last), _stations - 1, reason: why);
  }

  void expectDistinct(String why) {
    expect({for (final ride in rows.values) ride.createdAt}, hasLength(rows.length), reason: why);
    expect({for (final ride in rows.values) jstDate(ride.createdAt)}, {jstDate(rows.values.first.createdAt)}, reason: why);
  }

  static int from(Ride ride) => int.parse(ride.legs.first.fromNode.value.substring(1));
  static int to(Ride ride) => int.parse(ride.legs.last.toNode.value.substring(1));
}

final _network = _line();

void main() {
  test('묶음의 하위를 나누고 앞 조각을 다시 나눠도 탄 차례이고 모양이 온전하다', () {
    for (var seed = 0; seed < 200; seed++) {
      final book = _Book(journey: true, seed: seed);
      book.split(book.ordered.single, {30});
      book.split(book.ordered.first, {10});
      book.expectInOrder('seed $seed');
      expect(rideJourneyShape(book.ordered, (n) => n), JourneyShape.ok);
      expect(book.movedRows, 0, reason: '다른 조각은 건드리지 않는다');
    }
  });

  test('구간 끄기를 되풀이해도 산 조각과 휴지통 조각이 모두 제자리다', () {
    final book = _Book(journey: true);
    book.turnOff(book.ordered.single, {41, 42});
    book.turnOff(book.ordered.first, {11});
    book.turnOff(book.ordered.last, {50});
    book.expectInOrder('끄기 세 번');
    expect(book.movedRows, 0);
  });

  test('아무 조각이나 여러 번 나눠도 탄 차례이고 시각이 겹치지 않는다', () {
    for (var seed = 0; seed < 60; seed++) {
      final book = _Book(journey: true, seed: seed, at: seed.isEven ? _saved : DateTime.utc(2023, 11, 10, 14, 59, 59, 995).millisecondsSinceEpoch);
      for (var round = 0; round < 25; round++) {
        final live = [for (final r in book.ordered) if (!r.isDeleted && _Book.to(r) - _Book.from(r) >= 3) r];
        if (live.isEmpty) break;
        final ride = live[book.random.nextInt(live.length)];
        final length = _Book.to(ride) - _Book.from(ride);
        final at = 1 + book.random.nextInt(length - 2);
        if (book.random.nextBool()) {
          book.split(ride, {at, if (book.random.nextBool()) at + 1});
        } else {
          book.turnOff(ride, {_Book.from(ride) + at + 1});
        }
        book
          ..expectInOrder('seed $seed round $round')
          ..expectDistinct('seed $seed round $round');
      }
    }
  });

  test('앞 조각만 거듭 나눠 자리가 모자라면 같은 차례의 조각을 다시 매긴다', () {
    final book = _Book(journey: true);
    for (var end = _stations - 1; end > 40; end--) {
      book.split(book.ordered.first, {end - 1});
      book
        ..expectInOrder('$end')
        ..expectDistinct('$end');
    }
    expect(book.movedRows, greaterThan(0));
  });

  test('따로 남긴 기록의 조각도 시각이 겹치지 않고, 채움이 묶지 않는다', () {
    for (var seed = 0; seed < 30; seed++) {
      final book = _Book(journey: false, seed: seed);
      for (var round = 0; round < 20; round++) {
        final live = [for (final r in book.rows.values) if (_Book.to(r) - _Book.from(r) >= 2) r];
        if (live.isEmpty) break;
        final ride = live[book.random.nextInt(live.length)];
        book.split(ride, {1 + book.random.nextInt(_Book.to(ride) - _Book.from(ride) - 1)});
        book.expectDistinct('seed $seed round $round');
        if (round < 2) book.expectInOrder('seed $seed round $round');
      }
      expect(book.movedRows, 0, reason: '묶음 밖 기록은 다른 기록을 옮기지 않는다');
      expect(
        planJourneyFill([
          for (final r in book.rows.values)
            FillCandidate(
              rideId: r.rideId.value,
              deviceId: r.deviceId,
              createdAt: r.createdAt,
              legCount: 1,
              fromNode: r.legs.first.fromNode.value,
              toNode: r.legs.last.toNode.value,
              alighted: true,
            ),
        ], (n) => n, now: book.clock),
        isEmpty,
      );
    }
  });

  test('1.0.4가 1ms씩 매긴 조각 사이의 기록을 나눠도 시각이 겹치지 않는다', () {
    final book = _Book(journey: false);
    final whole = book.rows.values.single;
    Ride old(String id, int from, int to, int at) => Ride(
          rideId: RideId(id),
          datasetVersion: '',
          createdAt: _saved + at,
          updatedAt: _saved,
          deviceId: 'd',
          legs: [
            RideLeg(
              seq: 0,
              lineId: whole.legs.single.lineId,
              routeId: whole.legs.single.routeId,
              fromNode: NodeId('s${'$from'.padLeft(2, '0')}'),
              toNode: NodeId('s${'$to'.padLeft(2, '0')}'),
              lineLabel: '',
              fromLabel: '',
              toLabel: '',
            ),
          ],
        );
    book.rows
      ..clear()
      ..addAll({for (final r in [old('a', 0, 20, 0), old('b', 20, 40, 1), old('c', 40, 59, 2)]) r.rideId: r});
    book.split(book.rows[const RideId('b')]!, {5, 10});
    book.expectDistinct('가운데 조각');
    expect([for (final id in ['a', 'b', 'c']) book.rows[RideId(id)]!.createdAt - _saved], [0, 1, 2]);
  });

  test('나눌 때 비켜야 할 기록: 같은 기기, 같은 묶음과 차례, 가까운 시각', () {
    final base = _Book(journey: true).rows.values.single;
    Ride other({int at = 16, RideId? journey, int? seq = 0, String device = 'd'}) => Ride(
          rideId: const RideId('x'),
          datasetVersion: '',
          createdAt: base.createdAt + at,
          updatedAt: 0,
          deviceId: device,
          journeyId: journey ?? base.journeyId,
          journeySeq: seq,
          legs: base.legs,
        );
    expect(isCutKin(base, other()), isTrue);
    expect(isCutKin(base, other(at: 0)), isTrue);
    expect(isCutKin(base, other(at: wayBackGapMs)), isFalse);
    expect(isCutKin(base, other(seq: 1)), isFalse);
    expect(isCutKin(base, other(device: 'e')), isFalse);
    expect(isCutKin(base, other(journey: const RideId('j'))), isFalse);
    expect(isCutKin(base, base), isFalse);
    final plain = base.inJourney(null, null);
    expect(isCutKin(plain, other().inJourney(null, null)), isTrue);
    expect(isCutKin(plain, other(at: 0).inJourney(null, null)), isFalse, reason: '함께 가져온 기록');
  });
}
