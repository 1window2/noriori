import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

Ride ride(String id, {int updatedAt = 10, String? note, int? deletedAt}) => Ride(
      rideId: RideId(id),
      legs: const [],
      datasetVersion: '2026-11-02',
      createdAt: 1,
      updatedAt: updatedAt,
      deviceId: 'd',
      note: note,
      deletedAt: deletedAt,
    );

final class _Broken implements RecordInterpreter {
  @override
  RideDerived ride(Ride ride) => throw StateError('깨짐');

  @override
  VisitDerived visit(Visit visit) => const VisitDerived();
}

void main() {
  group('nextStamp', () {
    test('새 행은 현재 시각', () => expect(nextStamp(now: 5, previous: null), 5));
    test('시계가 정상이면 현재 시각', () => expect(nextStamp(now: 9, previous: 5), 9));
    test('시계가 되돌아가도 앞으로 간다', () => expect(nextStamp(now: 3, previous: 5), 6));
    test('같은 시각이어도 앞으로 간다', () => expect(nextStamp(now: 5, previous: 5), 6));
    test('백업이 읽는 상한을 넘기지 않는다', () {
      expect(nextStamp(now: 5, previous: maxRecordStamp - 1), maxRecordStamp);
      expect(nextStamp(now: 5, previous: maxRecordStamp), maxRecordStamp);
    });
  });

  group('Change.undo', () {
    test('고친 행은 원래 값으로 돌아간다', () {
      final change = Change(before: [ride('r', note: '전')], after: [ride('r', note: '후')]);
      final undo = change.undo(now: 99);
      expect((undo.after.single as Ride).note, '전');
      expect((undo.before.single as Ride).note, '후');
    });

    test('새 행은 지우지 않고 삭제 표시로 둔다', () {
      final change = Change(before: const [], after: [ride('r')]);
      final row = change.undo(now: 99).after.single;
      expect(row.id, 'r');
      expect(row.deletedAt, 99);
    });

    test('삭제를 되돌리면 삭제 표시가 사라진다', () {
      final change = Change(before: [ride('r')], after: [ride('r', deletedAt: 50)]);
      expect(change.undo(now: 99).after.single.isDeleted, isFalse);
    });

    test('표가 다르면 ID가 같아도 제 행으로 돌아간다', () {
      const trip = Trip(tripId: TripId('x'), title: '전', createdAt: 1, updatedAt: 1, deviceId: 'd');
      final change = Change(before: [ride('x', note: '전'), trip], after: [ride('x', note: '후'), trip.named('후')]);
      final undo = change.undo(now: 99).after;
      expect((undo.first as Ride).note, '전');
      expect((undo.last as Trip).title, '전');
    });
  });

  group('병합', () {
    test('늦은 쪽, 같으면 로컬, 없으면 추가', () {
      expect(incomingWins(local: 5, incoming: 6), isTrue);
      expect(incomingWins(local: 5, incoming: 5), isFalse);
      expect(incomingWins(local: 5, incoming: 4), isFalse);
      expect(incomingWins(local: null, incoming: 1), isTrue);
    });

    test('파일의 모든 행이 로컬보다 늦지 않으면 무변경', () {
      expect(
        mergeChangesNothing(
          incoming: [ride('a', updatedAt: 1), ride('b', updatedAt: 2)],
          localStamps: {(RecordKind.ride, 'a'): 1, (RecordKind.ride, 'b'): 3, (RecordKind.ride, 'c'): 9},
          now: 100,
        ),
        isTrue,
      );
    });

    test('로컬에 없는 행이 있으면 변경', () {
      expect(mergeChangesNothing(incoming: [ride('a', updatedAt: 1)], localStamps: const {}, now: 100), isFalse);
    });

    test('파일이 더 새로우면 변경', () {
      expect(mergeChangesNothing(incoming: [ride('a', updatedAt: 7)], localStamps: {(RecordKind.ride, 'a'): 5}, now: 100), isFalse);
    });
  });

  group('터무니없이 앞선 도장', () {
    final now = DateTime.utc(2027).millisecondsSinceEpoch;
    final years = [for (final year in const [2030, 2040]) DateTime.utc(year).millisecondsSinceEpoch];

    test('로컬에 없는 행은 받고 도장을 지금으로 당긴다. 그 행이 든 백업은 회전이 지우지 않는다', () {
      for (final stamp in [years.last, maxRecordStamp]) {
        final far = ride('r', updatedAt: stamp);
        expect(incomingRowWins(local: null, incoming: far, now: now), isTrue);
        expect(settledStamp(far, now: now).updatedAt, now);
        expect(settledStamp(far, now: now).createdAt, far.createdAt, reason: '멀쩡한 시각은 그대로다');
        expect(mergeChangesNothing(incoming: [far], localStamps: const {}, now: now), isFalse);
      }
    });

    test('로컬에 있는 행은 덮지 못한다. 시계가 몇 해 앞선 기기의 기록은 도장 그대로 받는다', () {
      const key = (RecordKind.ride, 'r');
      for (final stamp in [years.last, maxRecordStamp]) {
        final far = ride('r', updatedAt: stamp);
        expect(incomingRowWins(local: 1, incoming: far, now: now), isFalse);
        expect(mergeChangesNothing(incoming: [far], localStamps: {key: 1}, now: now), isTrue);
        expect(mergeChangesNothing(incoming: [far, ride('new', updatedAt: stamp)], localStamps: {key: 1}, now: now), isFalse);
      }
      final near = ride('r', updatedAt: years.first);
      expect(incomingRowWins(local: 1, incoming: near, now: now), isTrue);
      expect(identical(settledStamp(near, now: now), near), isTrue);
    });

    test('만든 시각과 지운 시각도 함께 당긴다. 모든 종류의 행이 같다', () {
      final far = years.last;
      for (final row in <UserRecord>[
        Ride(rideId: const RideId('r'), legs: const [], datasetVersion: 'e', createdAt: far, updatedAt: far, deletedAt: far, deviceId: 'd'),
        Visit(visitId: const VisitId('v'), nodeId: const NodeId('n'), nodeLabel: 'n', nodeExplicit: true, createdAt: far, updatedAt: far, deletedAt: far, deviceId: 'd'),
        Trip(tripId: const TripId('t'), title: 't', createdAt: far, updatedAt: far, deletedAt: far, deviceId: 'd'),
        ChangeNote(noteId: 'n', edition: 'e', body: '[]', createdAt: far, updatedAt: far, deletedAt: far, deviceId: 'd'),
      ]) {
        final settled = settledStamp(row, now: now);
        expect((settled.createdAt, settled.updatedAt, settled.deletedAt), (now, now, now), reason: '${row.kind}');
        expect(isFarFuture(settled, now: now), isFalse);
      }
    });

    test('보존 기간이 지난 삭제 표시는 도장이 앞서도 로컬에 없으면 받지 않는다', () {
      final expired = ride('r', updatedAt: years.last, deletedAt: 1);
      expect(incomingRowWins(local: null, incoming: expired, now: now), isFalse);
    });

    test('시계가 1970년으로 돌아간 기기도 지금 기록을 받는다', () {
      expect(incomingRowWins(local: null, incoming: ride('r', updatedAt: now), now: 1000), isTrue);
    });
  });

  group('삭제한 기록의 보존', () {
    const day = 24 * 60 * 60 * 1000;
    const now = 1000 * day;

    test('삭제 뒤 30일 동안만 되살릴 수 있다', () {
      expect(restoreDays, 30);
      expect(isRestorable(ride('r'), now: now), isFalse, reason: '지우지 않은 기록은 되살릴 것이 아니다');
      expect(isRestorable(ride('r', deletedAt: now), now: now), isTrue);
      expect(isRestorable(ride('r', deletedAt: now - 30 * day + 1), now: now), isTrue);
      expect(isRestorable(ride('r', deletedAt: now - 30 * day), now: now), isFalse);
      expect(restoreCutoff(now), now - 30 * day);
    });

    test('삭제 표시는 365일이 지나면 지워도 된다', () {
      expect(tombstoneDays, 365);
      expect(isExpiredTombstone(ride('r'), now: now), isFalse);
      expect(isExpiredTombstone(ride('r', deletedAt: now - 365 * day + 1), now: now), isFalse);
      expect(isExpiredTombstone(ride('r', deletedAt: now - 365 * day), now: now), isTrue);
      expect(tombstoneCutoff(now), now - 365 * day);
    });

    test('기간이 지난 삭제 표시는 로컬에 없으면 받지 않는다', () {
      final expired = ride('r', updatedAt: 50, deletedAt: now - 365 * day);
      expect(incomingRowWins(local: null, incoming: expired, now: now), isFalse);
      expect(mergeChangesNothing(incoming: [expired], localStamps: const {}, now: now), isTrue);
      // 기간 안의 삭제 표시는 받는다. 옛 백업이 그 기록을 되살리지 못하게 막는 것이 이 행이다
      final kept = ride('r', updatedAt: 50, deletedAt: now - 365 * day + 1);
      expect(incomingRowWins(local: null, incoming: kept, now: now), isTrue);
    });

    test('로컬에 그 행이 살아 있으면 기간이 지난 삭제도 시각으로 가린다', () {
      final expired = ride('r', updatedAt: 50, deletedAt: now - 400 * day);
      expect(incomingRowWins(local: 40, incoming: expired, now: now), isTrue);
      expect(incomingRowWins(local: 50, incoming: expired, now: now), isFalse);
      expect(mergeChangesNothing(incoming: [expired], localStamps: {(RecordKind.ride, 'r'): 40}, now: now), isFalse);
    });
  });

  group('uuidV7', () {
    test('버전과 변형 비트, 시각 접두', () {
      final id = uuidV7(millis: 0x0123456789ab, randomBytes: List.filled(10, 0xff));
      expect(id, '01234567-89ab-7fff-bfff-ffffffffffff');
    });

    test('시각 순으로 정렬된다', () {
      final a = uuidV7(millis: 1000, randomBytes: List.filled(10, 0xff));
      final b = uuidV7(millis: 1001, randomBytes: List.filled(10, 0));
      expect(a.compareTo(b), isNegative);
    });

    test('난수 길이를 검사한다', () {
      expect(() => uuidV7(millis: 1, randomBytes: const [1]), throwsArgumentError);
    });
  });

  group('interpretRideIsolated', () {
    test('한 기록의 예외는 그 기록만 error로 만든다', () {
      final derived = interpretRideIsolated(_Broken(), ride('r'));
      expect(derived.status, ResolveStatus.error);
    });
  });

  group('기록 수정', () {
    const ride = Ride(
      rideId: RideId('r'),
      datasetVersion: 'e',
      createdAt: 1,
      updatedAt: 2,
      deviceId: 'd',
      dateInput: '2010-01-01',
      importSource: 'csv',
      legs: [
        RideLeg(
          seq: 0,
          lineId: LineId('l'),
          routeId: RouteId('r'),
          fromNode: NodeId('a'),
          toNode: NodeId('b'),
          resolveAsOf: '2000-01-01',
          resolveUnknown: true,
          lineLabel: '',
          fromLabel: '',
          toLabel: '',
        ),
      ],
    );

    Ride edit({String? date = '2010-01-01'}) => ride.edited(
          dateInput: date,
          times: '10:00',
          trainName: null,
          carNo: null,
          note: '메모',
          fromAlighted: true,
          toAlighted: false,
        );

    test('날짜를 그대로 두면 경로 답이 남는다', () {
      final leg = edit().legs.single;
      expect(leg.resolveAsOf, '2000-01-01');
      expect(leg.resolveUnknown, isTrue);
    });

    test('날짜를 바꾸면 경로 답을 지운다', () {
      final leg = edit(date: '2011-01-01').legs.single;
      expect(leg.resolveAsOf, isNull);
      expect(leg.resolveUnknown, isFalse);
    });

    test('답을 고르면 그 답이 남고 모름은 풀린다', () {
      final leg = edit().answered((_) => true, asOf: '2020-01-01').legs.single;
      expect(leg.resolveAsOf, '2020-01-01');
      expect(leg.resolveUnknown, isFalse);
    });

    test('고친 값 외에는 그대로다', () {
      final got = edit();
      expect(got.note, '메모');
      expect(got.toAlighted, isFalse);
      expect(got.importSource, 'csv');
      expect(got.createdAt, 1);
    });

    const picked = RideLeg(
      seq: 0,
      lineId: LineId('l2'),
      routeId: RouteId('r2'),
      fromNode: NodeId('c'),
      toNode: NodeId('d'),
      resolveAsOf: '2011-02-02',
      lineLabel: '새 노선',
      fromLabel: '다',
      toLabel: '라',
    );
    const serviced = Ride(
      rideId: RideId('s'),
      datasetVersion: 'e',
      createdAt: 1,
      updatedAt: 2,
      deviceId: 'dev',
      tripId: TripId('t'),
      dateInput: '2010-01-01',
      serviceId: ServiceId('svc'),
      importSource: 'csv',
      importRaw: 'raw',
      legs: [picked],
    );

    Ride swap(Ride from, {List<RideLeg>? legs, bool clearService = false, String? date = '2011-02-02'}) => from.edited(
          dateInput: date,
          times: null,
          trainName: null,
          carNo: null,
          note: null,
          fromAlighted: true,
          toAlighted: true,
          legs: legs,
          clearService: clearService,
        );

    test('구간을 주면 그 구간을 그대로 쓰고 날짜가 바뀌어도 경로 답을 지우지 않는다', () {
      final got = swap(ride, legs: const [picked]);
      expect(got.legs.single.routeId, const RouteId('r2'));
      expect(got.legs.single.fromNode, const NodeId('c'));
      expect(got.legs.single.resolveAsOf, '2011-02-02');
      expect(got.legs.single.lineLabel, '새 노선');
    });

    test('구간을 주지 않으면 전처럼 날짜가 바뀌면 경로 답을 지운다', () {
      final got = swap(ride);
      expect(got.legs.single.routeId, const RouteId('r'));
      expect(got.legs.single.resolveAsOf, isNull);
    });

    test('빈 구간은 받지 않는다', () {
      expect(() => swap(ride, legs: const []), throwsArgumentError);
    });

    test('운행 계통 지우기는 계통만 비우고 ID·여정·가져온 원문·만든 시각·판·기기는 남긴다', () {
      final got = swap(serviced, legs: const [picked], clearService: true);
      expect(got.serviceId, isNull);
      expect(got.rideId, const RideId('s'));
      expect(got.tripId, const TripId('t'));
      expect(got.importSource, 'csv');
      expect(got.importRaw, 'raw');
      expect(got.createdAt, 1);
      expect(got.datasetVersion, 'e');
      expect(got.deviceId, 'dev');
      expect(swap(serviced).serviceId, const ServiceId('svc'));
    });

    test('표시 이름만 바꾼 구간은 나머지가 그대로다', () {
      final got = picked.labeled(lineLabel: 'A', fromLabel: 'B', toLabel: 'C');
      expect((got.lineLabel, got.fromLabel, got.toLabel), ('A', 'B', 'C'));
      expect((got.routeId, got.fromNode, got.toNode, got.resolveAsOf), (picked.routeId, picked.fromNode, picked.toNode, picked.resolveAsOf));
    });
  });

  test('바퀴 수는 1에서 한도까지다', () {
    expect([clampLaps(-3), clampLaps(0), clampLaps(1), clampLaps(7), clampLaps(maxLaps), clampLaps(maxLaps + 1)], [1, 1, 1, 7, maxLaps, maxLaps]);
    expect(maxLaps, 99);
  });

  test('판정용 기록은 구간·날짜·승하차만 싣고 나머지는 비어 있다', () {
    const leg = RideLeg(
      seq: 0,
      lineId: LineId('l'),
      routeId: RouteId('r'),
      fromNode: NodeId('a'),
      toNode: NodeId('b'),
      lineLabel: '',
      fromLabel: '',
      toLabel: '',
    );
    const draft = Ride.draft(legs: [leg], dateInput: '2020-01-02', toAlighted: false);
    expect(draft.legs.single.toNode, 'b');
    expect(draft.dateInput, '2020-01-02');
    expect([draft.fromAlighted, draft.toAlighted], [true, false]);
    expect([draft.deviceId, draft.datasetVersion, draft.createdAt, draft.updatedAt], ['', '', 0, 0]);
    expect([draft.tripId, draft.serviceId, draft.note, draft.deletedAt], everyElement(isNull));
  });

  group('한 번에 기록 묶음과 애칭 열차', () {
    const bound = Ride(
      rideId: RideId('r'),
      datasetVersion: 'e',
      createdAt: 1,
      updatedAt: 2,
      deviceId: 'd',
      journeyId: RideId('j'),
      journeySeq: 3,
      namedTrainId: NamedTrainId('nt'),
      legs: [
        RideLeg(
          seq: 0,
          lineId: LineId('l'),
          routeId: RouteId('r'),
          fromNode: NodeId('a'),
          toNode: NodeId('b'),
          lineLabel: '',
          fromLabel: '',
          toLabel: '',
        ),
      ],
    );

    test('고치기·여정·조각·시각 사본이 묶음과 차례, 열차를 물려받는다', () {
      final copies = <Ride>[
        bound.edited(
          dateInput: '2020-01-01',
          times: null,
          trainName: null,
          carNo: null,
          note: null,
          fromAlighted: false,
          toAlighted: true,
        ),
        bound.answered((_) => true, asOf: '2020-01-01'),
        bound.inTrip(const TripId('t')),
        bound.piece(
          id: const RideId('p'),
          legs: bound.legs,
          transferNodes: const [],
          fromAlighted: true,
          toAlighted: true,
          updatedAt: 9,
          deletedAt: 9,
          createdAt: 2,
        ),
        bound.withDeletedAt(5) as Ride,
        bound.stamped(7) as Ride,
      ];
      for (final copy in copies) {
        expect([copy.journeyId, copy.journeySeq, copy.namedTrainId], [const RideId('j'), 3, const NamedTrainId('nt')]);
      }
      // 운행 계통을 지우는 나누기도 열차는 지우지 않는다. 고친 구간이 열차의 것이 아닐 때만 부르는 쪽이 뗀다
      final split = bound.piece(
        id: const RideId('p'),
        legs: bound.legs,
        transferNodes: const [],
        fromAlighted: true,
        toAlighted: true,
        updatedAt: 9,
        deletedAt: null,
        dropService: true,
      );
      expect(split.namedTrainId, const NamedTrainId('nt'));
      final moved = bound.edited(
        dateInput: null,
        times: null,
        trainName: null,
        carNo: null,
        note: null,
        fromAlighted: true,
        toAlighted: true,
        clearNamedTrain: true,
      );
      expect(moved.namedTrainId, isNull);
    });

    test('묶음만 바꾼 사본은 나머지가 그대로다', () {
      final moved = bound.inJourney(const RideId('k'), 0);
      expect([moved.journeyId, moved.journeySeq], [const RideId('k'), 0]);
      expect([moved.rideId, moved.createdAt, moved.updatedAt, moved.legs.single.toNode], [const RideId('r'), 1, 2, const NodeId('b')]);
      final loose = bound.inJourney(null, null);
      expect([loose.journeyId, loose.journeySeq], [null, null]);
    });
  });
}
