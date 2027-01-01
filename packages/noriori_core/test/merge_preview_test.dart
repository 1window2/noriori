import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

// 병합 미리보기·되돌리기·보관 기간 (ARCHITECTURE §3.1·§3.7).

const _day = 24 * 60 * 60 * 1000;

RideLeg leg(String line, String from, String to, {int seq = 0}) => RideLeg(
      seq: seq,
      lineId: LineId(line),
      routeId: RouteId('r_$line'),
      fromNode: NodeId(from),
      toNode: NodeId(to),
      lineLabel: line,
      fromLabel: from,
      toLabel: to,
    );

Ride ride(
  String id, {
  int updatedAt = 10,
  String? note,
  int? deletedAt,
  String? date,
  List<RideLeg>? legs,
}) =>
    Ride(
      rideId: RideId(id),
      legs: legs ?? [leg('l_a', 'n_a', 'n_b')],
      datasetVersion: 'e',
      createdAt: 1,
      updatedAt: updatedAt,
      deviceId: 'd',
      note: note,
      deletedAt: deletedAt,
      dateInput: date,
    );

Visit visit(String id, {int updatedAt = 10, String node = 'n_a', int? deletedAt, String? date}) => Visit(
      visitId: VisitId(id),
      nodeId: NodeId(node),
      nodeLabel: node,
      nodeExplicit: true,
      createdAt: 1,
      updatedAt: updatedAt,
      deviceId: 'd',
      deletedAt: deletedAt,
      dateInput: date,
    );

Trip trip(String id, {int updatedAt = 10, String title = '여정', int? deletedAt}) =>
    Trip(tripId: TripId(id), title: title, createdAt: 1, updatedAt: updatedAt, deviceId: 'd', deletedAt: deletedAt);

ChangeNote note(String id, {required int createdAt, int? updatedAt}) => ChangeNote(
      noteId: id,
      edition: 'e',
      body: '[]',
      createdAt: createdAt,
      updatedAt: updatedAt ?? createdAt,
      deviceId: 'd',
    );

BackupContents contents({
  List<Ride> rides = const [],
  List<Visit> visits = const [],
  List<Trip> trips = const [],
  List<ChangeNote> notes = const [],
}) =>
    BackupContents(trips: trips, rides: rides, visits: visits, changeNotes: notes);

/// 거리는 구간 수다. 구간이 늘면 거리가 달라진다.
final class _LegCount implements RecordInterpreter {
  @override
  RideDerived ride(Ride ride) => RideDerived(status: ResolveStatus.ok, km10: ride.legs.length * 10);

  @override
  VisitDerived visit(Visit visit) => const VisitDerived();
}

/// 기기 하나의 기록. 병합과 되돌리기를 store와 같은 규칙으로 흉내 낸다.
final class _Device {
  final rows = <String, UserRecord>{};
  int clock = 1000;

  BackupContents get snapshot => BackupContents(
        trips: rows.values.whereType<Trip>().toList(),
        rides: rows.values.whereType<Ride>().toList(),
        visits: rows.values.whereType<Visit>().toList(),
        changeNotes: rows.values.whereType<ChangeNote>().toList(),
      );

  void save(UserRecord row) =>
      rows[row.id] = row.stamped(nextStamp(now: clock, previous: rows[row.id]?.updatedAt));

  /// `RecordStore.merge`: 시각을 새로 찍지 않는다. 터무니없이 앞선 도장만 당긴다.
  int merge(BackupContents incoming) {
    var taken = 0;
    for (final row in incoming.all) {
      if (!incomingRowWins(local: rows[row.id]?.updatedAt, incoming: row, now: clock)) continue;
      rows[row.id] = settledStamp(row, now: clock);
      taken++;
    }
    return taken;
  }

  /// `RecordStore.revertTo`: 되돌릴 행을 지금 시각으로 쓴다.
  void revertTo(BackupContents to) {
    for (final row in revertRows(local: snapshot, snapshot: to, now: clock)) {
      save(row);
    }
  }

  Ride rideOf(String id) => rows[id]! as Ride;
}

void main() {
  test('도장이 터무니없이 앞선 기록: 로컬에 없으면 새로 들어옴으로 세고, 있으면 바뀜으로 세지 않는다', () {
    final incoming = contents(rides: [ride('mine', updatedAt: maxRecordStamp, note: '덮음'), ride('only', updatedAt: maxRecordStamp)]);
    final preview = previewMerge(local: contents(rides: [ride('mine')]), incoming: incoming, now: 1000);
    expect((preview.added, preview.changed, preview.deleted), (1, 0, 0));
  });

  group('처음 보는 기기 (보안 점검 S06)', () {
    Ride from(String id, String device, {int updatedAt = 10, int? deletedAt}) => Ride(
          rideId: RideId(id),
          legs: [leg('l_a', 'n_a', 'n_b')],
          datasetVersion: 'e',
          createdAt: 1,
          updatedAt: updatedAt,
          deviceId: device,
          deletedAt: deletedAt,
        );

    test('기기 ID를 주지 않으면 세지 않는다', () {
      final preview = previewMerge(local: contents(), incoming: contents(rides: [from('a', 'x')]), now: 1000);
      expect(preview.unseenDevices, 0);
      expect(preview.added, 1);
    });

    test('이 기기와, 지금 기록에 ID가 남은 기기는 아는 기기다', () {
      final local = contents(rides: [from('mine', 'me'), from('old', 'phone1', deletedAt: 900)]);
      final incoming = contents(rides: [from('a', 'me'), from('b', 'phone1'), from('c', 'me')]);
      expect(previewMerge(local: local, incoming: incoming, now: 1000, ownDevice: 'me').unseenDevices, 0);
      // 기록이 하나도 없는 새 설치도 자기 ID는 안다
      expect(previewMerge(local: contents(), incoming: contents(rides: [from('a', 'me')]), now: 1000, ownDevice: 'me').unseenDevices, 0);
    });

    test('처음 보는 기기는 기기 수로 센다. 건수는 그대로다', () {
      final local = contents(rides: [from('mine', 'me')]);
      final incoming = contents(
        rides: [from('a', 'x'), from('b', 'x'), from('c', 'y')],
        visits: [visit('v')],
        trips: [trip('t')],
      );
      final preview = previewMerge(local: local, incoming: incoming, now: 1000, ownDevice: 'me');
      // 방문과 여정의 기기 'd'까지 3대
      expect(preview.unseenDevices, 3);
      expect((preview.added, preview.changed, preview.deleted, preview.revived), (5, 0, 0, 0));
      expect(preview.asksFirst, isFalse, reason: '묻는 조건은 그대로다(바뀜·삭제가 있을 때)');
    });

    test('들어오지 않는 행의 기기는 세지 않는다', () {
      const day = 24 * 60 * 60 * 1000;
      final now = 1000 * day;
      final local = contents(rides: [from('same', 'me', updatedAt: 50)]);
      final incoming = contents(
        rides: [
          // 시각이 늦지 않아 지는 행
          from('same', 'x', updatedAt: 50),
          // 보존 기간이 지난 삭제 표시
          from('gone', 'y', deletedAt: now - 400 * day),
        ],
        // 변경 내역은 사용자가 만든 기록이 아니다
        notes: [note('n', createdAt: now - day)],
      );
      final preview = previewMerge(local: local, incoming: incoming, now: now, ownDevice: 'me');
      expect(preview.unseenDevices, 0);
      expect(preview.total, 0);
    });

    test('한 번 합친 기기는 그 뒤로 아는 기기다', () {
      final device = _Device()..save(from('mine', 'me'));
      final file = contents(rides: [from('a', 'x', updatedAt: 2000)]);
      expect(previewMerge(local: device.snapshot, incoming: file, now: device.clock, ownDevice: 'me').unseenDevices, 1);
      device.merge(file);
      final next = contents(rides: [from('b', 'x', updatedAt: 3000)]);
      expect(previewMerge(local: device.snapshot, incoming: next, now: device.clock, ownDevice: 'me').unseenDevices, 0);
    });

    test('ID가 빈 행은 세지 않는다', () {
      expect(
        unseenDeviceIds(local: contents(), rows: [from('a', ''), from('b', 'x')], ownDevice: 'me'),
        {'x'},
      );
    });
  });

  group('병합 미리보기', () {
    test('들어올 행을 새로 들어옴·바뀜·삭제됨·되살아남으로 나눈다', () {
      final local = contents(
        rides: [
          ride('same'),
          ride('edit', note: '전'),
          ride('gone'),
          ride('back', deletedAt: 5),
          ride('older', updatedAt: 50, note: '로컬이 늦다'),
          ride('dead', deletedAt: 5),
        ],
      );
      final incoming = contents(
        rides: [
          ride('same', updatedAt: 20),
          ride('edit', updatedAt: 20, note: '후'),
          ride('gone', updatedAt: 20, deletedAt: 20),
          ride('back', updatedAt: 20),
          ride('older', updatedAt: 40, note: '파일이 이르다'),
          ride('dead', updatedAt: 20, deletedAt: 6),
          ride('new', updatedAt: 20),
          ride('newDead', updatedAt: 20, deletedAt: 20),
        ],
      );
      final preview = previewMerge(local: local, incoming: incoming, now: 100);
      expect((preview.added, preview.changed, preview.deleted, preview.revived), (1, 1, 1, 1));
      expect(preview.total, 4);
      expect(preview.asksFirst, isTrue);
      expect([for (final diff in preview.diffs) (diff.effect, diff.before.id)], [
        (MergeEffect.changed, 'edit'),
        (MergeEffect.deleted, 'gone'),
      ]);
      // 메모만 다르면 「그 밖의 내용」이다
      expect(preview.diffs.first.fields, [DiffField.other]);
      expect((preview.diffs.first.before as Ride).note, '전');
      expect((preview.diffs.first.after as Ride).note, '후');
    });

    test('병합과 같은 판정이다: 시각이 같거나 이른 행, 기간이 지난 삭제 표시와 변경 내역은 세지 않는다', () {
      const now = 500 * _day;
      final local = contents(rides: [ride('a', updatedAt: 30, note: '로컬')]);
      final incoming = contents(
        rides: [
          ride('a', updatedAt: 30, note: '같은 시각'),
          ride('old', updatedAt: 5, deletedAt: now - tombstoneDays * _day),
        ],
        notes: [note('n', createdAt: now - keepDays * _day), note('m', createdAt: now - _day)],
      );
      final preview = previewMerge(local: local, incoming: incoming, now: now);
      expect(preview.total, 0);
      expect(preview.asksFirst, isFalse);
      expect(preview.diffs, isEmpty);
    });

    test('새로 들어옴·되살아남뿐이면 묻지 않는다', () {
      final preview = previewMerge(
        local: contents(rides: [ride('back', deletedAt: 5)], visits: [visit('v')]),
        incoming: contents(rides: [ride('back', updatedAt: 20), ride('new')], visits: [visit('w')], trips: [trip('t')]),
        now: 100,
      );
      expect((preview.added, preview.changed, preview.deleted, preview.revived), (3, 0, 0, 1));
      expect(preview.asksFirst, isFalse);
    });

    test('달라지는 칸을 적는다: 날짜·노선·출발역·도착역·거리', () {
      final before = ride('r', date: '2020-01-02');
      final after = ride(
        'r',
        updatedAt: 20,
        date: '2021-03-04',
        legs: [leg('l_b', 'n_x', 'n_m'), leg('l_c', 'n_m', 'n_y', seq: 1)],
      );
      final preview = previewMerge(
        local: contents(rides: [before]),
        incoming: contents(rides: [after]),
        now: 100,
        interpreter: _LegCount(),
      );
      final diff = preview.diffs.single;
      expect(diff.fields, [DiffField.date, DiffField.line, DiffField.from, DiffField.to, DiffField.distance]);
      expect((diff.km10Before, diff.km10After), (10, 20));
      // 해석기가 없으면 거리는 견주지 않는다
      final plain = previewMerge(local: contents(rides: [before]), incoming: contents(rides: [after]), now: 100);
      expect(plain.diffs.single.fields, [DiffField.date, DiffField.line, DiffField.from, DiffField.to]);
    });

    test('역 방문과 여정도 같은 넷으로 센다', () {
      final preview = previewMerge(
        local: contents(visits: [visit('v'), visit('w')], trips: [trip('t'), trip('u')]),
        incoming: contents(
          visits: [visit('v', updatedAt: 20, node: 'n_z', date: '2020'), visit('w', updatedAt: 20, deletedAt: 20)],
          trips: [trip('t', updatedAt: 20, title: '새 이름'), trip('u', updatedAt: 20, deletedAt: 20)],
        ),
        now: 100,
      );
      expect((preview.changed, preview.deleted), (2, 2));
      expect(
        {for (final diff in preview.diffs) diff.before.id: diff.fields},
        {
          't': [DiffField.title],
          'u': <DiffField>[],
          'v': [DiffField.date, DiffField.from],
          'w': <DiffField>[],
        },
      );
    });

    test('같은 ID의 기록과 역 방문은 서로 다른 행이다', () {
      final preview = previewMerge(
        local: contents(rides: [ride('x', note: '기록')]),
        incoming: contents(visits: [visit('x', updatedAt: 5)]),
        now: 100,
      );
      expect((preview.added, preview.changed), (1, 0));
    });
  });

  group('되돌리기', () {
    test('스냅샷의 기록은 그 내용으로, 스냅샷에 없는 살아 있는 기록은 삭제 표시로 쓴다', () {
      final snapshot = contents(rides: [ride('a', note: '옛값'), ride('b', deletedAt: 3)], trips: [trip('t')]);
      final local = contents(
        rides: [ride('a', updatedAt: 90, note: '덮인 값'), ride('b', updatedAt: 90), ride('c'), ride('d', deletedAt: 4)],
        trips: [trip('t')],
        notes: [note('n', createdAt: 50)],
      );
      final rows = revertRows(local: local, snapshot: snapshot, now: 100);
      expect({for (final row in rows) row.id: row.deletedAt}, {'a': null, 'b': 3, 'c': 100});
      expect((rows.firstWhere((row) => row.id == 'a') as Ride).note, '옛값');
      // 지금도 내용이 같은 여정 t는 다시 쓰지 않는다. 시각을 새로 찍으면 다른 기기에서 그 뒤에 고친 값을 이긴다
      final preview = previewRevert(local: local, snapshot: snapshot, now: 100);
      expect((preview.added, preview.changed, preview.deleted, preview.revived), (0, 1, 2, 0));
      expect([for (final diff in preview.diffs) diff.before.id], ['a', 'b', 'c']);
    });

    test('로컬에 없는, 보존 기간이 지난 삭제 표시는 되돌리지 않는다', () {
      const now = 500 * _day;
      final snapshot = contents(rides: [ride('old', deletedAt: now - tombstoneDays * _day), ride('kept', deletedAt: 5)]);
      final rows = revertRows(local: contents(rides: [ride('kept')]), snapshot: snapshot, now: now);
      expect([for (final row in rows) row.id], ['kept']);
    });

    test('되돌리면 달라지는 설정을 센다. 스냅샷 뒤에 생긴 설정은 지운다', () {
      BackupContents settings(Map<String, String> values) => BackupContents(trips: const [], rides: const [], visits: const [], settings: values);
      final local = settings(const {'theme': 'dark', 'carryover': 'on', 'new': '1'});
      final snapshot = settings(const {'theme': 'light', 'carryover': 'on', 'gone': 'x'});
      expect(revertedSettings(local: local, snapshot: snapshot), {'theme': 'light', 'gone': 'x', 'new': null});
      expect(previewRevert(local: local, snapshot: snapshot, now: 100).settings, 3);
      expect(previewRevert(local: local, snapshot: local, now: 100).settings, 0);
    });

    test('되돌린 뒤 어떤 옛 백업을 합쳐도 되돌린 값이 유지된다', () {
      final device = _Device();
      device.save(ride('a', note: '내 기록'));
      device.save(ride('b', note: '그대로'));
      device.clock += 10;
      final backup0 = device.snapshot;

      // 시각을 속인 파일: 같은 ID에 먼 미래의 시각과 삭제 표시
      final forged = contents(
        rides: [ride('a', updatedAt: device.clock + 100000, note: '덮은 값'), ride('b', updatedAt: device.clock + 100000, deletedAt: 9)],
      );
      final before = device.snapshot;
      expect(device.merge(forged), 2);
      expect(device.rideOf('a').note, '덮은 값');
      expect(device.rideOf('b').isDeleted, isTrue);
      device.clock += 10;
      final backup1 = device.snapshot; // 잘못 합친 값이 든 자동 백업
      device.save(ride('c', note: '병합 뒤에 넣은 기록'));
      device.clock += 10;
      final backup2 = device.snapshot;

      device.clock += 10;
      device.revertTo(before);
      expect(device.rideOf('a').note, '내 기록');
      expect(device.rideOf('b').isDeleted, isFalse);
      expect(device.rideOf('c').isDeleted, isTrue, reason: '스냅샷에 없던 기록은 삭제 표시다');
      final reverted = device.snapshot;

      for (final old in [backup0, backup1, backup2, forged, before]) {
        expect(device.merge(old), 0);
        expect(mergeChangesNothing(incoming: old.all, localStamps: device.snapshot.stamps, now: device.clock), isTrue);
      }
      expect(device.snapshot.sameAs(reverted), isTrue);
      // 속인 시각보다도 뒤다: 그 행에서 시각은 앞으로만 간다
      expect(device.rideOf('a').updatedAt, greaterThan(forged.rides.first.updatedAt));
    });

    test('스냅샷에 묶음 칸이 비었으면 채움이 넣은 값만 다른 기록은 그대로 두고, 그 밖의 차이는 되돌린다', () {
      Ride filled(String id, int seq, {String? note}) => ride(id, note: note).inJourney(const RideId('a'), seq);
      final snapshot = contents(rides: [ride('a'), ride('b'), ride('c')]);
      final local = contents(rides: [filled('a', 0), filled('b', 1, note: '고침'), filled('c', 2)]);
      final rows = revertRows(local: local, snapshot: snapshot, now: 100);
      expect([for (final row in rows) row.id], ['b']);
      expect((rows.single as Ride).journeyId, isNull);
      expect(previewRevert(local: local, snapshot: snapshot, now: 100).changed, 1);
      // 스냅샷에 묶음이 있으면 묶음이 달라진 것도 되돌린다
      final grouped = contents(rides: [filled('a', 0), filled('b', 1), filled('c', 2)]);
      final loose = contents(rides: [filled('a', 0), ride('b'), filled('c', 1)]);
      expect([for (final row in revertRows(local: loose, snapshot: grouped, now: 100)) row.id], ['b', 'c']);
    });

    test('되돌리기를 다시 되돌릴 수 있다', () {
      final device = _Device();
      device.save(ride('a', note: '처음'));
      final first = device.snapshot;
      device.clock += 10;
      device.merge(contents(rides: [ride('a', updatedAt: device.clock + 5, note: '합친 값'), ride('n', updatedAt: device.clock)]));
      device.clock += 10;

      // 되돌리기 직전의 기록도 스냅샷이다
      final merged = device.snapshot;
      device.revertTo(first);
      expect(device.rideOf('a').note, '처음');
      expect(device.rideOf('n').isDeleted, isTrue);

      device.clock += 10;
      final undone = device.snapshot;
      device.revertTo(merged);
      expect(device.rideOf('a').note, '합친 값');
      expect(device.rideOf('n').isDeleted, isFalse);

      // 다시 처음으로도 간다. 횟수 제한이 없다
      device.clock += 10;
      device.revertTo(undone);
      expect(device.rideOf('a').note, '처음');
      expect(device.rideOf('n').isDeleted, isTrue);
      for (final old in [first, merged, undone]) {
        expect(device.merge(old), 0);
      }
    });
  });

  group('보관 기간 180일', () {
    test('스냅샷·닫은 격리 사본·변경 내역이 한 값을 본다', () {
      expect(keepDays, 180);
      expect((restoreDays, tombstoneDays), (30, 365));
      const now = 1000 * _day;
      expect(keepCutoff(now), now - 180 * _day);
      expect(isPastKeep(now - 180 * _day, now: now), isTrue);
      expect(isPastKeep(now - 180 * _day + 1, now: now), isFalse);
      expect(isPastKeep(now, now: now), isFalse);
    });

    test('180일이 지난 변경 내역은 병합이 받지 않는다', () {
      const now = 1000 * _day;
      final old = note('old', createdAt: now - 180 * _day, updatedAt: now - 1);
      final fresh = note('fresh', createdAt: now - 180 * _day + 1);
      expect(isExpiredNote(old, now: now), isTrue);
      expect(isExpiredNote(fresh, now: now), isFalse);
      expect(isExpiredNote(ride('r'), now: now), isFalse);
      // 로컬에 없어도, 로컬보다 늦어도 받지 않는다
      expect(incomingRowWins(local: null, incoming: old, now: now), isFalse);
      expect(incomingRowWins(local: 1, incoming: old, now: now), isFalse);
      expect(incomingRowWins(local: null, incoming: fresh, now: now), isTrue);
      // 회전도 같은 판정이다: 옛 내역만 더 든 파일은 병합해도 바뀌는 것이 없다
      expect(mergeChangesNothing(incoming: [old], localStamps: const {}, now: now), isTrue);
      expect(mergeChangesNothing(incoming: [old, fresh], localStamps: const {}, now: now), isFalse);
    });
  });

  group('격리 사본의 행 읽기', () {
    Map<String, Object?> rideRow(String id, {Object? legs, Object? deletedAt}) => {
          'id': id,
          'created_at': 1,
          'updated_at': 2,
          'deleted_at': deletedAt,
          'device_id': 'd',
          'transfer_nodes': const <Object?>[],
          'from_alighted': true,
          'to_alighted': true,
          'dataset_version': 'e',
          'legs': legs ??
              [
                {
                  'seq': 0,
                  'line_id': 'l',
                  'route_id': 'r',
                  'from_node': 'a',
                  'to_node': 'b',
                  'resolve_unknown': false,
                  'line_label': 'L',
                  'from_label': 'A',
                  'to_label': 'B',
                },
              ],
        };

    test('백업과 같은 검사에 걸린 행만 버리고 나머지는 읽는다', () {
      final read = BackupFile.decodeRows({
        'ride': [
          rideRow('ok'),
          rideRow('noLegs', legs: const <Object?>[]),
          rideRow('emptied', legs: const <Object?>[], deletedAt: 5),
          {...rideRow('badStamp'), 'updated_at': -1},
          {...rideRow('noDevice'), 'device_id': null},
        ],
        'visit': [
          {'id': 'v', 'created_at': 1, 'updated_at': 2, 'deleted_at': null, 'device_id': 'd', 'node_id': 'n', 'node_label': 'N', 'node_explicit': true},
          {'id': 'w', 'created_at': 1, 'updated_at': 2, 'device_id': 'd', 'node_id': 'n', 'node_label': 'N', 'node_explicit': 1},
        ],
        'setting': [
          {'key': 'theme', 'value': 'dark'},
          {'key': 'broken', 'value': null},
        ],
      });
      expect([for (final ride in read.contents.rides) ride.id], ['ok', 'emptied']);
      expect([for (final visit in read.contents.visits) visit.id], ['v']);
      expect(read.contents.trips, isEmpty);
      expect(read.contents.settings, {'theme': 'dark'});
      expect(read.dropped, 5);
    });
  });
}
