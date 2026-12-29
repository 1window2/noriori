import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

/// 구간마다 그 노선으로 해석하고, 메모가 `직통`이면 가운데에 지나간 노선 하나를 더 싣는다.
/// 탄 역·내린 역은 승하차, 가운데 역 `n_mid`는 지나감이다.
final class _NodeInterpreter implements RecordInterpreter {
  @override
  RideDerived ride(Ride ride) {
    if (ride.note == '깨짐') throw StateError('깨짐');
    // 펼치지 못한 기록(needs_input)
    if (ride.note == '모름') return const RideDerived(status: ResolveStatus.needsInput);
    // 1.0.4 꼴: 입력은 이관 전 노선, 해석은 그날 주인 노선이고 화면 노선은 구간 한정 소속이다
    if (ride.note == '이관') {
      return RideDerived(
        status: ResolveStatus.ok,
        km10: 1,
        legs: [
          LegDerived(seq: 0, lineId: const LineId('l_new'), routeId: ride.legs.first.routeId, km10: 1, shownLineId: const LineId('l_member')),
        ],
      );
    }
    final through = ride.note == '직통';
    return RideDerived(
      status: ResolveStatus.ok,
      km10: 1,
      legs: [
        for (final leg in ride.legs)
          LegDerived(
            seq: leg.seq * 2,
            lineId: leg.lineId,
            routeId: leg.routeId,
            km10: 1,
          ),
        if (through)
          const LegDerived(
            seq: 1,
            lineId: LineId('l_via'),
            routeId: RouteId('r_via'),
            km10: 1,
          ),
      ],
      nodes: [
        NodeHit(
          node: ride.legs.first.fromNode,
          role: ride.fromAlighted ? NodeRole.alighted : NodeRole.passed,
        ),
        const NodeHit(node: NodeId('n_mid'), role: NodeRole.passed),
        // 메모가 `분기점`이면 도착 끝은 구조상 서지 않는 노드라 깃발이 켜져 있어도 지나감이다
        NodeHit(
          node: ride.legs.last.toNode,
          role: ride.toAlighted && ride.note != '분기점' ? NodeRole.alighted : NodeRole.passed,
        ),
      ],
    );
  }

  @override
  VisitDerived visit(Visit visit) =>
      VisitDerived(date: visit.dateInput, groupId: 'g_${visit.nodeId}');
}

Ride _ride(
  String id, {
  String line = 'l_a',
  String from = 'n_a',
  String to = 'n_b',
  bool fromAlighted = true,
  bool toAlighted = true,
  String? note,
  String? importSource,
  List<String> transfers = const [],
  int createdAt = 1,
  int updatedAt = 1,
  int? deletedAt,
}) => Ride(
  rideId: RideId(id),
  datasetVersion: '2026-11-02',
  createdAt: createdAt,
  updatedAt: updatedAt,
  deletedAt: deletedAt,
  deviceId: 'd',
  note: note,
  importSource: importSource,
  fromAlighted: fromAlighted,
  toAlighted: toAlighted,
  transferNodes: [for (final node in transfers) NodeId(node)],
  legs: [
    RideLeg(
      seq: 0,
      lineId: LineId(line),
      routeId: RouteId('r_$line'),
      fromNode: NodeId(from),
      toNode: NodeId(to),
      lineLabel: line,
      fromLabel: from,
      toLabel: to,
    ),
  ],
);

void main() {
  late UserDb db;
  late RecordStore store;
  late RecordQueries queries;
  var clock = 1000;

  setUp(() {
    final dir = Directory.systemTemp.createTempSync('ride-queries');
    addTearDown(() => dir.deleteSync(recursive: true));
    db = UserDb(openDirect(File('${dir.path}/user.sqlite')));
    addTearDown(db.close);
    clock = 1000;
    store = RecordStore(db, interpreter: _NodeInterpreter(), now: () => clock);
    queries = RecordQueries(db);
  });

  Future<void> put(List<UserRecord> rows) =>
      store.apply(Change(before: const [], after: rows));

  test('변경 내역 하나의 본문이 꼴에 어긋나도 나머지 내역은 보인다', () async {
    final body = encodeRideChanges(const [RideChange(lineId: 'l_a', label: '가', before: 10, after: 20)]);
    await put([
      for (final (i, text) in ['{}', '[1]', '[{}]', '아님', body].indexed)
        ChangeNote(noteId: 'n$i', edition: 'e$i', body: text, createdAt: 100 + i, updatedAt: 0, deviceId: 'd'),
    ]);
    final reports = await queries.watchChangeReports().first;
    expect(reports.map((report) => report.edition), ['e4', 'e3', 'e2', 'e1', 'e0']);
    expect(reports.map((report) => report.changes.length), [1, 0, 0, 0, 0]);
  });

  test('기록 목록에 시각·가져온 출처·승하차·갈아탄 수·지난 노선이 실린다', () async {
    clock = 5000;
    await put([
      _ride(
        'app',
        transfers: const ['n_x', 'n_y'],
        fromAlighted: false,
        note: '직통',
      ),
      _ride(
        'csv',
        line: 'l_b',
        importSource: 'noritsubushi',
        toAlighted: false,
      ),
    ]);
    final rides = {
      for (final ride in await queries.watchRides().first)
        ride.rideId.value: ride,
    };
    final app = rides['app']!;
    expect(app.createdAt, DateTime.fromMillisecondsSinceEpoch(1));
    expect(
      app.updatedAt,
      DateTime.fromMillisecondsSinceEpoch(5000),
      reason: '저장이 시각을 찍는다',
    );
    expect((app.importSource, app.imported), (null, false));
    expect((app.fromAlighted, app.toAlighted), (false, true));
    expect(app.transferCount, 2);
    expect(app.lineIds, {'l_a', 'l_via'}, reason: '직통으로 지난 노선까지');
    final csv = rides['csv']!;
    expect((csv.importSource, csv.imported), ('noritsubushi', true));
    expect((csv.fromAlighted, csv.toAlighted), (true, false));
    expect(csv.transferCount, 0);
    expect(csv.lineIds, {'l_b'});
    expect(csv.named(line: '새 이름').importSource, 'noritsubushi');
  });

  test('노선 거르기의 노선: 해석한 기록은 해석 노선만, 펼치지 못한 기록만 입력 노선도 본다 (DESIGN §6.1)', () async {
    await put([
      _ride('handed', line: 'l_old', note: '이관'),
      _ride('pending', line: 'l_b', note: '모름'),
    ]);
    final rides = {
      for (final ride in await queries.watchRides().first) ride.rideId.value: ride,
    };
    expect(rides['handed']!.lineIds, {'l_new'}, reason: '입력에 남은 이관 전 노선으로 걸리지 않는다');
    expect((rides['handed']!.lineId, rides['handed']!.shownLineId), ('l_new', 'l_member'));
    expect(rides['pending']!.lineIds, {'l_b'});
    expect(rides['pending']!.shownLineId, isNull);
  });

  test('기록 목록의 끝 역할(fromRole·toRole)은 ride_node와 같고, 화면의 끝은 깃발과 역할을 함께 본다', () async {
    await put([
      _ride('plain'),
      _ride('junction', note: '분기점'),
      _ride('off', fromAlighted: false),
    ]);
    final rides = {for (final ride in await queries.watchRides().first) ride.rideId.value: ride};
    final cached = <String, Map<String, String>>{};
    for (final row in await db.select(db.rideNodeTable).get()) {
      (cached[row.rideId] ??= {})[row.node] = row.role;
    }
    for (final ride in rides.values) {
      expect(ride.fromRole?.wire, cached[ride.rideId.value]![ride.fromNode], reason: ride.rideId);
      expect(ride.toRole?.wire, cached[ride.rideId.value]![ride.toNode], reason: ride.rideId);
    }
    expect((rides['plain']!.fromShownAlighted, rides['plain']!.toShownAlighted), (true, true));
    expect((rides['junction']!.toAlighted, rides['junction']!.toShownAlighted), (true, false));
    expect((rides['off']!.fromShownAlighted, rides['off']!.toShownAlighted), (false, true));
    // 역할을 모르면(캐시 전) 깃발이다
    expect(const RideSummary(rideId: RideId('x'), status: ResolveStatus.ok, lineLabel: '', fromLabel: '', toLabel: '', fromAlighted: true).fromShownAlighted, isTrue);
  });

  test('노선별 기록은 직통으로 지난 노선과 해석하지 못한 기록의 입력 노선까지 든다', () async {
    await put([
      _ride('a'),
      _ride('via', line: 'l_b', note: '직통'),
      _ride('gone', deletedAt: 1),
      _ride('broken', line: 'l_c', note: '깨짐'),
    ]);
    expect(await queries.watchRideIdsForLine('l_a').first, {const RideId('a')});
    expect(await queries.watchRideIdsForLine('l_c').first, {
      const RideId('broken'),
    });
    expect(await queries.watchRideIdsForLine('l_via').first, {
      const RideId('via'),
    });
    expect(await queries.watchRideIdsForLine('l_b').first, {
      const RideId('via'),
    });
    expect(await queries.watchRideIdsForLine('l_none').first, isEmpty);
  });

  test('노선별 기록은 이관 뒤에 탄 기록을 이관 전 노선에 걸지 않는다', () async {
    await put([
      _ride('handed', line: 'l_old', note: '이관'),
      _ride('pending', line: 'l_old', note: '모름'),
      _ride('before', line: 'l_old'),
    ]);
    expect(await queries.watchRideIdsForLine('l_new').first, {const RideId('handed')});
    expect(await queries.watchRideIdsForLine('l_old').first, {const RideId('pending'), const RideId('before')});
    // 목록의 노선 거르기와 같은 답이다
    for (final line in ['l_old', 'l_new']) {
      final listed = {for (final ride in await queries.watchRides().first) if (ride.lineIds.contains(line)) ride.rideId};
      expect(await queries.watchRideIdsForLine(line).first, listed, reason: line);
    }
  });

  test('역의 기록 역할은 한 번이라도 내렸으면 승하차, 아니면 지나감이다', () async {
    await put([
      _ride('down', from: 'n_a', to: 'n_b'),
      _ride('through', from: 'n_c', to: 'n_d'),
      _ride('both', from: 'n_b', to: 'n_e', fromAlighted: false),
    ]);
    final roles = await queries.watchRideRolesForNodes({'n_b', 'n_mid'}).first;
    expect(roles, {
      const RideId('down'): NodeRole.alighted,
      const RideId('through'): NodeRole.passed,
      const RideId('both'): NodeRole.passed,
    });
    expect(await queries.watchRideRolesForNodes(const {}).first, isEmpty);
    // 지운 기록은 빠진다
    final down = (await store.ride(const RideId('down')))!;
    await store.apply(
      Change(before: [down], after: [down.withDeletedAt(clock)]),
    );
    expect((await queries.watchRideRolesForNodes({'n_b'}).first).keys, [
      const RideId('both'),
    ]);
  });

  test('모든 기록의 역 찾아보기 표', () async {
    await put([_ride('r', from: 'n_a', to: 'n_b', toAlighted: false)]);
    final index = await queries.watchAllRideNodes().first;
    final r = index[const RideId('r')]!;
    expect((r.fromNode, r.toNode), ('n_a', 'n_b'));
    expect(r.alighted, {'n_a'});
    expect(r.passed, {'n_mid', 'n_b'});
    expect(r.all, {'n_a', 'n_b', 'n_mid'});
  });

  group('방문의 갈래', () {
    Visit visit(String id, RailTone? tone) => Visit(
      visitId: VisitId(id),
      nodeId: const NodeId('n_a'),
      nodeLabel: 'A',
      nodeExplicit: true,
      createdAt: 1,
      updatedAt: 0,
      deviceId: 'd',
      tone: tone,
    );

    test('저장·읽기·목록·백업이 갈래를 지킨다', () async {
      await put([
        visit('whole', null),
        visit('jr', RailTone.jr),
        visit('other', RailTone.other),
      ]);
      expect((await store.visit(const VisitId('jr')))!.tone, RailTone.jr);
      expect((await store.visit(const VisitId('whole')))!.tone, isNull);
      final listed = {
        for (final v in await queries.watchVisits(today: '2100-01-01').first)
          v.visitId.value: v.tone,
      };
      expect(listed, {
        'whole': null,
        'jr': RailTone.jr,
        'other': RailTone.other,
      });
      final backup = BackupFile.decode(
        BackupFile(
          header: const BackupHeader(
            userVersion: userSchemaVersion,
            edition: 'e',
            appBuild: 1,
            exportedAt: 1,
          ),
          contents: await store.snapshot(),
        ).encode(),
      );
      expect({for (final v in backup.contents.visits) v.id: v.tone}, listed);
    });

    test('지우기와 되돌리기가 갈래를 지킨다', () async {
      final saved = await store.apply(
        Change(before: const [], after: [visit('v', RailTone.other)]),
      );
      clock = 2000;
      final row = saved.after.single as Visit;
      final deleted = await store.apply(
        Change(before: [row], after: [row.withDeletedAt(clock)]),
      );
      expect((await store.visit(const VisitId('v')))!.tone, RailTone.other);
      clock = 3000;
      await store.apply(deleted.undo(now: clock));
      final back = (await store.visit(const VisitId('v')))!;
      expect((back.isDeleted, back.tone), (false, RailTone.other));
      expect(back.dated('2020').tone, RailTone.other);
    });
  });
}
