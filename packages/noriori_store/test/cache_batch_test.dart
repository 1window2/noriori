import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show ApplyInterceptor, BatchedStatements, QueryExecutor, QueryInterceptor;
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'support.dart';

// 캐시 쓰기를 batch로 묶기 전과 뒤의 결과가 같은지 본다 (9회차 점검 A09).
// fixtures/cache_rows.json은 묶기 전 코드(기록마다 clearRide·insert를 따로 보내던 2026-12-03 판)가
// 같은 기록 집합으로 만든 표 내용이다. 캐시 표의 꼴을 일부러 바꿀 때만 NORIORI_WRITE_FIXTURE=1로 다시 만든다.
final _fixture = File('test/fixtures/cache_rows.json');

/// 구간·역·날짜를 모두 채우는 해석. [scale]이 다르면 km가 달라져 재구성이 변경 내역을 남긴다.
final class _Wide implements RecordInterpreter {
  _Wide(this.scale);

  final int scale;

  @override
  RideDerived ride(Ride ride) {
    if (ride.note == '깨짐') throw StateError('깨짐');
    if (ride.note == '모름') return const RideDerived(status: ResolveStatus.needsInput);
    final number = ride.id.codeUnits.fold(0, (sum, unit) => sum + unit);
    return RideDerived(
      status: ride.legs.length > 2 ? ResolveStatus.partial : ResolveStatus.ok,
      date: ride.dateInput,
      km10: ride.legs.length * scale,
      effectiveLo: ride.dateInput,
      effectiveHi: ride.dateInput == null ? null : '2026-12-03',
      legs: [
        for (final leg in ride.legs)
          LegDerived(seq: leg.seq, lineId: leg.lineId, routeId: leg.routeId, km10: scale + leg.seq),
      ],
      edges: [
        for (final leg in ride.legs)
          for (var i = 0; i < 3; i++)
            // 같은 구간을 여러 기록이 지난다
            EdgeHit(edge: (number + leg.seq + i) % 7, legSeq: leg.seq, unitOn: (number + i) % 5, unitOff: (number + i) % 5 + 1),
      ],
      nodes: [
        const NodeHit(node: NodeId('n_a'), role: NodeRole.alighted),
        for (final leg in ride.legs) NodeHit(node: NodeId('n_p${leg.seq}'), role: NodeRole.passed),
        const NodeHit(node: NodeId('n_b'), role: NodeRole.alighted),
      ],
    );
  }

  @override
  VisitDerived visit(Visit visit) {
    if (visit.note == '깨짐') throw StateError('깨짐');
    return VisitDerived(date: visit.dateInput, groupId: 'g_${visit.nodeId}_$scale');
  }
}

Ride _ride(String id, {int legs = 1, String? note, String? date, int? deletedAt, int updatedAt = 0}) {
  final base = sampleRide(id, note: note, legs: legs, deletedAt: deletedAt);
  return Ride(
    rideId: base.rideId,
    legs: base.legs,
    datasetVersion: base.datasetVersion,
    createdAt: base.createdAt,
    updatedAt: updatedAt,
    deletedAt: deletedAt,
    deviceId: base.deviceId,
    dateInput: date,
    note: note,
    trainName: base.trainName,
    transferNodes: base.transferNodes,
    tripId: id.startsWith('t') ? const TripId('trip') : null,
  );
}

Visit _visit(String id, {String? note, String? date, int? deletedAt, int updatedAt = 0}) => Visit(
      visitId: VisitId(id),
      nodeId: NodeId('n_$id'),
      nodeLabel: id,
      nodeExplicit: true,
      createdAt: 1,
      updatedAt: updatedAt,
      deletedAt: deletedAt,
      deviceId: 'd',
      dateInput: date,
      note: note,
    );

const _trip = Trip(tripId: TripId('trip'), title: '여행', createdAt: 1, updatedAt: 0, deviceId: 'd');

/// 한 변경에 섞어 넣는 기록. 삭제 표시, 해석 실패, 구간 없는 기록, 같은 ID 두 번이 들어 있다.
List<UserRecord> _first() => [
      _trip,
      _ride('a', legs: 2, date: '2015-03-14'),
      _ride('b', legs: 4, date: '2019-XX-XX'),
      _ride('c', note: '깨짐'),
      _ride('d', note: '모름'),
      _ride('e', legs: 0),
      _ride('t1', legs: 3, date: '2020-01-02'),
      _ride('t2', date: '2020-01-03', deletedAt: 900),
      _visit('v1', date: '2015-03-14'),
      _visit('v2', note: '깨짐'),
      _visit('v3', deletedAt: 900),
      // 같은 변경 안에서 한 번 더 쓰면 뒤의 것이 남고 시각은 앞의 것보다 뒤다
      _ride('a', legs: 1, date: '2015-03-15'),
    ];

/// 뒤따르는 변경. 구간을 줄이고, 지우고, 되살린다.
List<UserRecord> _second() => [
      _ride('b', legs: 1, date: '2019-05-XX'),
      _ride('t1', legs: 3, date: '2020-01-02', deletedAt: 1500),
      _ride('t2', date: '2020-01-03'),
      _visit('v1', date: '2015-03-14', deletedAt: 1500),
      _visit('v3'),
      _ride('f', legs: 2),
    ];

/// 병합으로 들어오는 파일. 이기는 행, 지는 행, 새 행, 삭제 표시가 섞여 있다.
BackupContents _incoming() => BackupContents(
      trips: const [Trip(tripId: TripId('trip2'), title: '둘째', createdAt: 5, updatedAt: 5, deviceId: 'x')],
      rides: [
        _ride('a', legs: 3, date: '2015-03-16', updatedAt: 9000),
        _ride('b', legs: 2, date: '2019-06-XX', updatedAt: 1),
        _ride('g', legs: 2, date: '2021-01-01', updatedAt: 50),
        _ride('f', legs: 2, deletedAt: 9000, updatedAt: 9000),
      ],
      visits: [
        _visit('v2', date: '2022-02-02', updatedAt: 9000),
        _visit('v4', updatedAt: 7),
      ],
    );

/// DB 격리로 보낸 요청 수를 센다. batch 하나는 한 번이다.
final class _Trips extends QueryInterceptor {
  int count = 0;

  @override
  Future<void> runBatched(QueryExecutor executor, BatchedStatements statements) {
    count++;
    return super.runBatched(executor, statements);
  }

  @override
  Future<int> runInsert(QueryExecutor executor, String statement, List<Object?> args) {
    count++;
    return super.runInsert(executor, statement, args);
  }

  @override
  Future<int> runUpdate(QueryExecutor executor, String statement, List<Object?> args) {
    count++;
    return super.runUpdate(executor, statement, args);
  }

  @override
  Future<int> runDelete(QueryExecutor executor, String statement, List<Object?> args) {
    count++;
    return super.runDelete(executor, statement, args);
  }

  @override
  Future<List<Map<String, Object?>>> runSelect(QueryExecutor executor, String statement, List<Object?> args) {
    count++;
    return super.runSelect(executor, statement, args);
  }

  @override
  Future<void> runCustom(QueryExecutor executor, String statement, List<Object?> args) {
    count++;
    return super.runCustom(executor, statement, args);
  }
}

const _tables = [
  'trip',
  'ride',
  'ride_leg',
  'visit',
  'change_report',
  'cache_state',
  'ride_cache',
  'ride_leg_cache',
  'ride_edge',
  'ride_node',
  'visit_cache',
];

/// 표마다 rowid 차례의 행. rowid까지 견주므로 넣은 차례가 달라져도 드러난다.
Future<Map<String, Object?>> _dump(UserDb db) async => {
      for (final table in _tables)
        table: [
          for (final row in await db.customSelect('SELECT rowid AS _rowid, * FROM $table ORDER BY rowid').get())
            {for (final key in row.data.keys.toList()..sort()) key: row.data[key]},
        ],
    };

void main() {
  late UserDb db;
  late _Trips trips;
  var clock = 1000;

  setUp(() {
    final dir = Directory.systemTemp.createTempSync('cache-batch');
    addTearDown(() => dir.deleteSync(recursive: true));
    trips = _Trips();
    db = UserDb(openDirect(File('${dir.path}/user.sqlite')).interceptWith(trips));
    addTearDown(db.close);
    clock = 1000;
  });

  /// 저장 2번 → 병합 → 규칙이 바뀐 판으로 재구성. 단계마다 표 전체를 남긴다.
  Future<Map<String, Object?>> scenario() async {
    final store = RecordStore(db, interpreter: _Wide(10), now: () => clock);
    final stages = <String, Object?>{};
    await store.apply(Change(before: const [], after: _first()));
    stages['apply'] = await _dump(db);
    clock = 2000;
    await store.apply(Change(before: const [], after: _second()));
    stages['apply2'] = await _dump(db);
    stages['merge_taken'] = await store.merge(_incoming());
    stages['merge'] = await _dump(db);
    expect(await CacheRebuild(db, store).runIfStale(edition: 'e1', appBuild: 1), isTrue);
    stages['rebuild_first'] = await _dump(db);
    clock = 3000;
    final changed = RecordStore(db, interpreter: _Wide(13), now: () => clock);
    expect(await CacheRebuild(db, changed).runIfStale(edition: 'e2', appBuild: 1), isTrue);
    stages['rebuild_changed'] = await _dump(db);
    return stages;
  }

  test('저장·병합·재구성의 표 내용이 묶기 전과 행 단위로 같다', () async {
    final stages = jsonDecode(jsonEncode(await scenario())) as Map<String, Object?>;
    if (Platform.environment['NORIORI_WRITE_FIXTURE'] == '1') {
      _fixture.writeAsStringSync('${const JsonEncoder.withIndent(' ').convert(stages)}\n');
    }
    final golden = jsonDecode(_fixture.readAsStringSync()) as Map<String, Object?>;
    expect(stages.keys, golden.keys);
    for (final stage in golden.keys) {
      final want = golden[stage];
      if (want is! Map<String, Object?>) {
        expect(stages[stage], want, reason: stage);
        continue;
      }
      final got = stages[stage]! as Map<String, Object?>;
      for (final table in _tables) {
        final wantRows = want[table]! as List<Object?>;
        final gotRows = got[table]! as List<Object?>;
        expect(gotRows, hasLength(wantRows.length), reason: '$stage $table');
        for (var i = 0; i < wantRows.length; i++) {
          expect(gotRows[i], wantRows[i], reason: '$stage $table ${i + 1}번째 행');
        }
      }
    }
  });

  test('한 batch와 한 번의 시각 읽기를 넘는 수천 건도 저장한 캐시와 재구성한 캐시가 같다', () async {
    final store = RecordStore(db, interpreter: _Wide(10), now: () => clock);
    final rides = [for (var i = 0; i < 1200; i++) _ride('r$i', legs: i % 3 + 1, date: '2015-03-14')];
    final visits = [for (var i = 0; i < 600; i++) _visit('v$i')];
    final first = await store.apply(Change(before: const [], after: [...rides, ...visits]));
    expect(first.after.map((row) => row.updatedAt).toSet(), {1000});
    // 시계가 되돌아가도 미리 읽은 시각보다 뒤로 간다. 시각을 500개씩 끊어 읽어도 빠지는 행이 없다
    clock = 500;
    final second = await store.apply(Change(before: const [], after: [...rides, ...visits]));
    expect(second.after.map((row) => row.updatedAt).toSet(), {1001});
    final saved = await _dump(db);
    expect(saved['ride_cache'], hasLength(1200));
    expect(await CacheRebuild(db, store).runIfStale(edition: 'e1', appBuild: 1), isTrue);
    final rebuilt = await _dump(db);
    for (final table in ['ride_cache', 'ride_leg_cache', 'ride_edge', 'ride_node', 'visit_cache']) {
      // 저장은 지우고 다시 넣어 rowid가 밀린다. 내용만 견준다
      List<String> rows(Map<String, Object?> dump) => [
            for (final row in dump[table]! as List<Object?>) jsonEncode({...row! as Map<String, Object?>}..remove('_rowid')),
          ];
      expect(rows(rebuilt), rows(saved), reason: table);
    }
  });

  test('저장·병합·재구성의 왕복 수는 기록 수가 아니라 묶음 수를 따른다', () async {
    final store = RecordStore(db, interpreter: _Wide(10), now: () => clock);
    final rides = [for (var i = 0; i < 250; i++) _ride('r$i', legs: 2, date: '2015-03-14')];
    final visits = [for (var i = 0; i < 50; i++) _visit('v$i')];
    await store.snapshot(); // 여는 일(표 만들기)을 세지 않게 먼저 연다

    // 묶기 전에는 기록 하나에 왕복이 10번쯤이었다(300행이면 3,000번)
    trips.count = 0;
    await store.apply(Change(before: const [], after: [...rides, ...visits]));
    expect(trips.count, lessThan(10), reason: '저장: 시각 읽기 2번 + batch 3개');

    trips.count = 0;
    await store.merge(BackupContents(trips: const [], rides: [for (final ride in rides) ride.stamped(5000) as Ride], visits: const []));
    expect(trips.count, lessThan(10), reason: '병합: 시각 읽기 1번 + batch 3개');

    trips.count = 0;
    expect(await CacheRebuild(db, store).runIfStale(edition: 'e1', appBuild: 1), isTrue);
    expect(trips.count, lessThan(20), reason: '재구성: 읽기 몇 번 + 비우기 1번 + batch 4개');

    trips.count = 0;
    await store.apply(Change(before: const [], after: [for (final ride in rides.take(40)) ride.withDeletedAt(9000)]));
    trips.count = 0;
    expect(await store.deletedRides(), hasLength(40));
    expect(trips.count, 1, reason: '삭제한 기록은 구간까지 한 번에 읽는다');
  });
}
