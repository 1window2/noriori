import 'package:drift/drift.dart' as d;

import 'package:noriori_core/noriori_core.dart';

import '../db/user_db.dart';

/// 기록 목록 한 줄. 라벨은 저장 당시 값이고 화면은 [PackReader.currentNames]를 거쳐 받는다.
final class RideSummary {
  const RideSummary({
    required this.rideId,
    required this.status,
    required this.lineLabel,
    required this.fromLabel,
    required this.toLabel,
    this.lineId,
    this.toLineId,
    this.fromNode,
    this.toNode,
    this.date,
    this.dateInput,
    this.effectiveHi,
    this.tripId,
    this.km10,
    this.serviceId,
    this.serviceName,
    this.createdAtMs = 0,
    this.updatedAtMs = 0,
    this.importSource,
    this.fromAlighted = false,
    this.toAlighted = false,
    this.transferCount = 0,
    this.lineIds = const {},
  });

  final RideId rideId;
  final ResolveStatus status;
  final String lineLabel;
  final String fromLabel;
  final String toLabel;
  /// 탄 역이 있는 노선(첫 구간).
  final String? lineId;

  /// 내린 역이 있는 노선(끝 구간). 여러 노선에 걸친 기록은 [lineId]와 다르다.
  final String? toLineId;
  final String? fromNode;
  final String? toNode;
  final String? date;
  final String? dateInput;

  /// 이 기록을 이 날짜의 이름으로 보여 준다 (DESIGN §14.2).
  final String? effectiveHi;
  final TripId? tripId;
  final int? km10;

  /// 운행 계통으로 입력한 기록. 표시용이다 (DESIGN §2.7).
  final ServiceId? serviceId;
  final String? serviceName;

  /// 기록을 만든 시각과 마지막으로 고친 시각(`ride.created_at`·`updated_at`, 밀리초).
  final int createdAtMs;
  final int updatedAtMs;

  DateTime get createdAt => DateTime.fromMillisecondsSinceEpoch(createdAtMs);
  DateTime get updatedAt => DateTime.fromMillisecondsSinceEpoch(updatedAtMs);

  /// 가져온 기록의 출처(`ride.import_source`). 앱에서 남긴 기록은 null이다.
  final String? importSource;
  bool get imported => importSource != null;

  /// 탄 역·내린 역에서 승하차했다(`ride.from_alighted`·`to_alighted`).
  final bool fromAlighted;
  final bool toAlighted;

  /// 여기서 갈아탐으로 찍은 역 수(`ride.transfer_nodes`의 길이).
  final int transferCount;

  /// 이 기록이 지난 노선. 해석한 탑승 구간(`ride_leg_cache`, 직통으로 지난 노선까지)과 입력한 구간(`ride_leg`)의 노선이다.
  /// 노선 거르기와 JR·JR 외 분류가 쓴다.
  final Set<String> lineIds;

  /// 하루까지 아는 기록. 활동 캘린더는 이것만 찍는다.
  bool get onExactDay {
    final day = date;
    return day != null && dateInput == day && DateSpan.parse(day).isDay;
  }

  /// 화면에 보이는 날짜. 해석한 기록은 캐시가 답이다. 날짜 모름으로 내려갔으면 입력을 보이지 않는다.
  String? get shownDate => status == ResolveStatus.ok || status == ResolveStatus.partial
      ? date
      : date ?? dateInput;

  RideSummary named({String? line, String? from, String? to, String? service}) => RideSummary(
        rideId: rideId,
        status: status,
        lineLabel: line ?? lineLabel,
        fromLabel: from ?? fromLabel,
        toLabel: to ?? toLabel,
        lineId: lineId,
        toLineId: toLineId,
        fromNode: fromNode,
        toNode: toNode,
        date: date,
        dateInput: dateInput,
        effectiveHi: effectiveHi,
        tripId: tripId,
        km10: km10,
        serviceId: serviceId,
        serviceName: service ?? serviceName,
        createdAtMs: createdAtMs,
        updatedAtMs: updatedAtMs,
        importSource: importSource,
        fromAlighted: fromAlighted,
        toAlighted: toAlighted,
        transferCount: transferCount,
        lineIds: lineIds,
      );
}

/// 기록 하나가 닿은 역. 실시간 검색의 범위(탄 역·내린 역·구간 안의 역)가 쓴다.
final class RideNodeIndex {
  const RideNodeIndex({
    required this.fromNode,
    required this.toNode,
    this.passed = const {},
    this.alighted = const {},
  });

  /// 입력한 첫 구간의 탄 역과 끝 구간의 내린 역.
  final String fromNode;
  final String toNode;

  /// 해석한 경로에서 지나간 역과 승하차한 역(`ride_node`). 해석하지 못한 기록은 비어 있다.
  final Set<String> passed;
  final Set<String> alighted;

  /// 구간에 든 모든 역.
  Set<String> get all => {fromNode, toNode, ...passed, ...alighted};
}

/// 판 하나의 변경 내역.
final class RideChangeReport {
  const RideChangeReport({required this.edition, required this.createdAt, required this.changes});

  final String edition;
  final int createdAt;
  final List<RideChange> changes;
}

/// 여정 한 줄.
final class TripSummary {
  const TripSummary({
    required this.tripId,
    required this.title,
    required this.rides,
    required this.km10,
    this.firstDate,
    this.lastDate,
    this.plannedRides = 0,
    this.plannedKm10 = 0,
  });

  final TripId tripId;
  final String title;

  /// 묶인 기록 수. 예정 기록도 든다.
  final int rides;

  /// 탄 거리. 예정 기록(「곧 탈 구간」)은 들지 않는다 (DESIGN §5.5).
  final int km10;

  /// 묶인 예정 기록과 그 거리. 화면은 「탄 km (+예정 km)」로 따로 보인다.
  final int plannedRides;
  final int plannedKm10;
  final String? firstDate;
  final String? lastDate;
}

/// 역 방문 한 줄.
final class VisitSummary {
  const VisitSummary({
    required this.visitId,
    required this.node,
    required this.label,
    this.dateInput,
    this.date,
    this.note,
    this.tone,
  });

  final VisitId visitId;
  final String node;
  final String label;
  final String? dateInput;

  /// 계산된 날짜. 기준일보다 이르면 입력값이 있어도 없다 (DESIGN §4.6).
  final String? date;
  final String? note;

  /// 환승역의 한 갈래만 가 본 방문. null이면 역 전체 방문이다.
  final RailTone? tone;
}

/// 화면이 지켜보는 쿼리. 지도와 통계는 캐시 없이 여기서 계산한다 (ARCHITECTURE §0.2).
final class RecordQueries {
  const RecordQueries(this._db);

  final UserDb _db;

  /// 날짜 입력의 하한. Dart의 `DateSpan.parse(date_input).lo`와 같다: `2027-05-XX` → `2027-05-01`, `198X-XX-XX` → `1980-01-01`.
  static String plannedLo(String column) => "replace(replace($column,'XX','01'),'X','0')";

  /// 예정 기록(「곧 탈 구간」, DESIGN §5.5)의 ID. 날짜의 하한이 오늘(JST)보다 뒤다. 변수 하나(오늘)를 받는다.
  /// Dart의 [isPlannedInput]과 같은 판정이고 짝 시험이 지킨다.
  static final _plannedIds = 'SELECT id FROM ride WHERE deleted_at IS NULL AND date_input IS NOT NULL '
      'AND ${plannedLo('date_input')} > ?';

  /// 탄 기록만 남기는 조건. [column]은 기록 ID 열이다(`e.ride_id`, `r.id`). 예정 기록과 [exclude]를 뺀다.
  ///
  /// 탄 구간·역·해·거리·배지를 세는 모든 쿼리가 이 하나를 쓴다. 오늘은 반드시 받는다: 빠뜨리면 예정 기록이 탄 기록으로 샌다.
  /// 이 조건을 쓰는 쿼리는 `ride` 표도 지켜본다(`readsFrom`): 날짜만 고쳐 예정이 되거나 풀려도 다시 센다.
  static ({String sql, List<d.Variable<Object>> vars}) _riddenClause(
    String column, {
    required String today,
    Iterable<RideId> exclude = const [],
  }) {
    final out = StringBuffer('$column NOT IN ($_plannedIds)');
    for (final _ in exclude) {
      out.write(' AND $column <> ?');
    }
    return (
      sql: out.toString(),
      vars: [d.Variable.withString(today), for (final id in exclude) d.Variable.withString(id.value)],
    );
  }

  static List<RideId> _excluded(RideId? one, Iterable<RideId> many) => [?one, ...many];

  Stream<List<RideSummary>> watchRides() => _db.customSelect(
        '''
        SELECT r.id, r.date_input, r.service_id, r.trip_id, c.date, c.km10, c.resolve_status, c.effective_hi,
               r.created_at, r.updated_at, r.import_source, r.from_alighted, r.to_alighted,
               json_array_length(r.transfer_nodes) AS transfer_count,
               (SELECT group_concat(u.line_id, ',') FROM (
                  SELECT k.line_id FROM ride_leg_cache k WHERE k.ride_id = r.id
                  UNION SELECT g.line_id FROM ride_leg g WHERE g.ride_id = r.id) u) AS line_ids,
               first.line_label, first.from_label, last.to_label,
               coalesce(lc.line_id, first.line_id) AS line_id, first.from_node, last.to_node,
               coalesce((SELECT e.line_id FROM ride_leg_cache e WHERE e.ride_id = r.id ORDER BY e.seq DESC LIMIT 1),
                        last.line_id) AS to_line_id,
               CASE WHEN c.resolve_status IN ('ok', 'partial') THEN c.date
                    ELSE coalesce(c.date, r.date_input) END AS shown
        FROM ride r
        JOIN ride_cache c ON c.ride_id = r.id
        JOIN ride_leg first ON first.ride_id = r.id
          AND first.seq = (SELECT min(seq) FROM ride_leg WHERE ride_id = r.id)
        JOIN ride_leg last ON last.ride_id = r.id
          AND last.seq = (SELECT max(seq) FROM ride_leg WHERE ride_id = r.id)
        LEFT JOIN ride_leg_cache lc ON lc.ride_id = r.id AND lc.seq = 0
        WHERE r.deleted_at IS NULL
        ORDER BY shown IS NULL, shown DESC, r.created_at DESC
        ''',
        readsFrom: {_db.rideTable, _db.rideCacheTable, _db.rideLegTable, _db.rideLegCacheTable},
      ).watch().map((rows) => [
            for (final row in rows)
              RideSummary(
                rideId: RideId(row.read('id')),
                status: _status(row.read('resolve_status')),
                lineLabel: row.read('line_label'),
                fromLabel: row.read('from_label'),
                toLabel: row.read('to_label'),
                lineId: row.read('line_id'),
                toLineId: row.read('to_line_id'),
                fromNode: row.read('from_node'),
                toNode: row.read('to_node'),
                date: row.readNullable('date'),
                dateInput: row.readNullable('date_input'),
                effectiveHi: row.readNullable('effective_hi'),
                tripId: switch (row.readNullable<String>('trip_id')) {
                  final id? => TripId(id),
                  null => null,
                },
                km10: row.readNullable('km10'),
                serviceId: switch (row.readNullable<String>('service_id')) {
                  final id? => ServiceId(id),
                  null => null,
                },
                createdAtMs: row.read('created_at'),
                updatedAtMs: row.read('updated_at'),
                importSource: row.readNullable('import_source'),
                fromAlighted: row.read<int>('from_alighted') != 0,
                toAlighted: row.read<int>('to_alighted') != 0,
                transferCount: row.readNullable<int>('transfer_count') ?? 0,
                lineIds: switch (row.readNullable<String>('line_ids')) {
                  final ids? when ids.isNotEmpty => ids.split(',').toSet(),
                  _ => const <String>{},
                },
              ),
          ]);

  /// 완주에서 빠진 기록(`ok`가 아닌 기록)의 건수와 남은 거리(m). 거리는 해석할 때 캐시에 실어 둔 값이다.
  /// 예정 기록은 아직 완주에 들지 않으므로 확인할 것도 아니다.
  Stream<({int rides, int meters})> watchReview({required String today}) {
    final ridden = _riddenClause('r.id', today: today);
    return _db.customSelect(
      'SELECT count(*) AS rides, coalesce(sum(c.pending_m), 0) AS meters FROM ride r '
      "JOIN ride_cache c ON c.ride_id = r.id WHERE r.deleted_at IS NULL AND c.resolve_status <> 'ok' AND ${ridden.sql}",
      variables: ridden.vars,
      readsFrom: {_db.rideTable, _db.rideCacheTable},
    ).watchSingle().map((row) => (rides: row.read<int>('rides'), meters: row.read<int>('meters')));
  }

  /// 탄 구간의 정수 키. 지도 칠하기가 쓴다.
  ///
  /// [excludeRideId]를 주면 그 기록을 뺀다. 기록 수정의 역 선택기가 고치는 기록을 「이미 탄 구간」으로 세지 않게 한다.
  Stream<Set<int>> watchRiddenEdges({required String today, RideId? excludeRideId}) {
    final ridden = _riddenClause('ride_id', today: today, exclude: _excluded(excludeRideId, const []));
    return _db.customSelect(
      'SELECT DISTINCT edge FROM ride_edge WHERE ${ridden.sql}',
      variables: ridden.vars,
      readsFrom: {_db.rideEdgeTable, _db.rideTable},
    ).watch().map((rows) => {for (final row in rows) row.read<int>('edge')});
  }

  /// 예정 기록(「곧 탈 구간」)이 지날 구간. 지도의 점선이 쓴다. 탄 구간과 겹치는 것은 화면이 뺀다.
  Stream<Set<int>> watchPlannedEdges({required String today}) => _db.customSelect(
        'SELECT DISTINCT edge FROM ride_edge WHERE ride_id IN ($_plannedIds)',
        variables: [d.Variable.withString(today)],
        readsFrom: {_db.rideEdgeTable, _db.rideTable},
      ).watch().map((rows) => {for (final row in rows) row.read<int>('edge')});

  /// 탄 구간마다 그 구간을 지난 기록의 노선. 지도가 JR·그 밖이 함께 쓰는 선로의 색을 가린다 (DESIGN §7.2).
  /// 노선은 해석한 탑승 구간(`ride_leg_cache`)의 것이다. 구간이 어느 탑승 구간의 것인지는 `ride_edge.leg_seq`가 안다.
  Stream<Map<int, Set<String>>> watchRiddenEdgeLines({required String today}) {
    final ridden = _riddenClause('e.ride_id', today: today);
    return _edgeLines(ridden.sql, ridden.vars);
  }

  /// 예정 구간마다 그 구간을 지날 기록의 노선. 점선의 JR·그 밖 색을 가린다.
  Stream<Map<int, Set<String>>> watchPlannedEdgeLines({required String today}) =>
      _edgeLines('e.ride_id IN ($_plannedIds)', [d.Variable.withString(today)]);

  Stream<Map<int, Set<String>>> _edgeLines(String where, List<d.Variable<Object>> vars) => _db.customSelect(
        'SELECT DISTINCT e.edge, l.line_id FROM ride_edge e '
        'JOIN ride_leg_cache l ON l.ride_id = e.ride_id AND l.seq = e.leg_seq WHERE $where',
        variables: vars,
        readsFrom: {_db.rideEdgeTable, _db.rideLegCacheTable, _db.rideTable},
      ).watch().map((rows) {
        final out = <int, Set<String>>{};
        for (final row in rows) {
          (out[row.read<int>('edge')] ??= {}).add(row.read<String>('line_id'));
        }
        return out;
      });

  /// 데이터 정정으로 달라진 기록. 최근 판이 먼저다.
  Stream<List<RideChangeReport>> watchChangeReports() => _db.customSelect(
        'SELECT edition, body, created_at FROM change_report WHERE deleted_at IS NULL ORDER BY created_at DESC',
        readsFrom: {_db.changeReportTable},
      ).watch().map((rows) => [
            for (final row in rows)
              RideChangeReport(
                edition: row.read('edition'),
                createdAt: row.read('created_at'),
                changes: decodeRideChanges(row.read('body')),
              ),
          ]);

  // 기록의 해. 유효 날짜 범위(`effective_lo`~`effective_hi`)의 두 끝이 같은 해일 때만 안다.
  // 연대만 아는 기록도 폐지일이 범위를 한 해로 좁히면 든다. 날짜 모름은 하한이 없어 빠진다.
  // 입력 원문(`date`)의 글자를 자르지 않는다: 원문의 꼴이 무엇이든 쿼리가 죽지 않는다 (9회차 점검 A01).
  static const _rideYear = 'CAST(substr(c.effective_lo, 1, 4) AS INTEGER)';
  static const _yearKnown =
      'c.effective_lo IS NOT NULL AND c.effective_hi IS NOT NULL '
      'AND substr(c.effective_lo, 1, 4) = substr(c.effective_hi, 1, 4)';

  /// 구간을 처음 탄 해. 해를 모르는 기록은 들지 않는다. 타임 슬라이더가 쓴다.
  Stream<Map<int, int>> watchRiddenEdgeYears({required String today}) {
    final ridden = _riddenClause('e.ride_id', today: today);
    return _db.customSelect(
      'SELECT e.edge, min($_rideYear) AS first FROM ride_edge e '
      'JOIN ride_cache c ON c.ride_id = e.ride_id '
      'WHERE $_yearKnown AND ${ridden.sql} GROUP BY e.edge',
      variables: ridden.vars,
      readsFrom: {_db.rideEdgeTable, _db.rideCacheTable, _db.rideTable},
    ).watch().map((rows) => {
          for (final row in rows) row.read<int>('edge'): row.read<int>('first'),
        });
  }

  /// 단위마다 마지막으로 탄 해. 해를 아는 기록만 든다. 폐선 컬렉션이 쓴다.
  Future<Map<int, int>> lastRideYears({required bool carryover, required String today}) async {
    final unit = _unit(carryover);
    final ridden = _riddenClause('e.ride_id', today: today);
    final rows = await _db.customSelect(
      'SELECT e.$unit AS unit, max($_rideYear) AS last FROM ride_edge e '
      'JOIN ride_cache c ON c.ride_id = e.ride_id '
      'WHERE $_yearKnown AND ${ridden.sql} GROUP BY e.$unit',
      variables: ridden.vars,
      readsFrom: {_db.rideEdgeTable, _db.rideCacheTable, _db.rideTable},
    ).get();
    return {for (final row in rows) row.read<int>('unit'): row.read<int>('last')};
  }

  /// 지나간 역. 지도와 통계가 묶음으로 세어 쓴다.
  ///
  /// [excludeRideId]를 주면 그 기록을 뺀다. 기록 수정의 역 선택기가 고치는 기록의 역을 「탄 역」으로 세지 않게 한다.
  Stream<Set<String>> watchRiddenNodes({required String today, RideId? excludeRideId}) {
    final ridden = _riddenClause('ride_id', today: today, exclude: _excluded(excludeRideId, const []));
    return _db.customSelect(
      'SELECT DISTINCT node FROM ride_node WHERE ${ridden.sql}',
      variables: ridden.vars,
      readsFrom: {_db.rideNodeTable, _db.rideTable},
    ).watch().map((rows) => {for (final row in rows) row.read<String>('node')});
  }

  /// 지나간 역과 그 역을 지난 기록의 최소 `effective_hi`. 연도 기준 통계가 그해 말까지 끝난 기록의 역만 센다
  /// ([watchUnitHits]와 같은 날짜 기준, DESIGN §5.4). 해석하지 못한 기록만 지난 역은 NULL이다.
  Stream<Map<String, String?>> watchRiddenNodeHis({required String today}) {
    final ridden = _riddenClause('n.ride_id', today: today);
    return _db.customSelect(
      'SELECT n.node AS node, min(c.effective_hi) AS hi FROM ride_node n '
      'LEFT JOIN ride_cache c ON c.ride_id = n.ride_id WHERE ${ridden.sql} GROUP BY n.node',
      variables: ridden.vars,
      readsFrom: {_db.rideNodeTable, _db.rideCacheTable, _db.rideTable},
    ).watch().map((rows) => {for (final row in rows) row.read<String>('node'): row.readNullable<String>('hi')});
  }

  /// 승하차한 역. 지도의 꽉 찬 원이다 (DESIGN §5.3). [excludeRideId]는 [watchRiddenNodes]와 같다.
  Stream<Set<String>> watchAlightedNodes({required String today, RideId? excludeRideId}) {
    final ridden = _riddenClause('ride_id', today: today, exclude: _excluded(excludeRideId, const []));
    return _db.customSelect(
      "SELECT DISTINCT node FROM ride_node WHERE role = 'alighted' AND ${ridden.sql}",
      variables: ridden.vars,
      readsFrom: {_db.rideNodeTable, _db.rideTable},
    ).watch().map((rows) => {for (final row in rows) row.read<String>('node')});
  }

  /// 그 노선을 지난 기록. 해석한 탑승 구간(`ride_leg_cache`, 직통으로 지난 노선까지)과 입력한 구간(`ride_leg`,
  /// 해석하지 못한 기록)의 노선을 함께 본다. 노선 상세의 기록 목록과 노선 거르기가 쓴다.
  Stream<Set<RideId>> watchRideIdsForLine(String lineId) => _db.customSelect(
        'SELECT r.id FROM ride r WHERE r.deleted_at IS NULL AND ('
        'EXISTS (SELECT 1 FROM ride_leg_cache k WHERE k.ride_id = r.id AND k.line_id = ?1) '
        'OR EXISTS (SELECT 1 FROM ride_leg g WHERE g.ride_id = r.id AND g.line_id = ?1))',
        variables: [d.Variable.withString(lineId)],
        readsFrom: {_db.rideTable, _db.rideLegTable, _db.rideLegCacheTable},
      ).watch().map((rows) => {for (final row in rows) RideId(row.read<String>('id'))});

  /// [nodes](역 묶음이나 환승역의 노드)에 닿은 기록과 그 역할. 한 기록이 그 역들에서 한 번이라도 승하차했으면
  /// [NodeRole.alighted], 지나가기만 했으면 [NodeRole.passed]다. 역 기준 기록 목록과 건수가 쓴다.
  Stream<Map<RideId, NodeRole>> watchRideRolesForNodes(Set<String> nodes) {
    if (nodes.isEmpty) return Stream.value(const {});
    final list = nodes.toList()..sort();
    final marks = List.filled(list.length, '?').join(', ');
    return _db.customSelect(
      "SELECT n.ride_id, max(n.role = 'alighted') AS alighted FROM ride_node n "
      'JOIN ride r ON r.id = n.ride_id AND r.deleted_at IS NULL '
      'WHERE n.node IN ($marks) GROUP BY n.ride_id',
      variables: [for (final node in list) d.Variable.withString(node)],
      readsFrom: {_db.rideNodeTable, _db.rideTable},
    ).watch().map((rows) => {
          for (final row in rows)
            RideId(row.read<String>('ride_id')): row.read<int>('alighted') != 0 ? NodeRole.alighted : NodeRole.passed,
        });
  }

  /// 살아 있는 모든 기록의 역. 실시간 검색이 한 번 읽어 역 → 기록 찾아보기 표를 만든다.
  Stream<Map<RideId, RideNodeIndex>> watchAllRideNodes() => _db.customSelect(
        '''
        SELECT r.id AS ride_id, 'from' AS role, g.from_node AS node FROM ride r
        JOIN ride_leg g ON g.ride_id = r.id AND g.seq = (SELECT min(seq) FROM ride_leg WHERE ride_id = r.id)
        WHERE r.deleted_at IS NULL
        UNION ALL
        SELECT r.id, 'to', g.to_node FROM ride r
        JOIN ride_leg g ON g.ride_id = r.id AND g.seq = (SELECT max(seq) FROM ride_leg WHERE ride_id = r.id)
        WHERE r.deleted_at IS NULL
        UNION ALL
        SELECT n.ride_id, n.role, n.node FROM ride_node n
        JOIN ride r ON r.id = n.ride_id AND r.deleted_at IS NULL
        ''',
        readsFrom: {_db.rideTable, _db.rideLegTable, _db.rideNodeTable},
      ).watch().map((rows) {
        final from = <String, String>{}, to = <String, String>{};
        final passed = <String, Set<String>>{}, alighted = <String, Set<String>>{};
        for (final row in rows) {
          final id = row.read<String>('ride_id');
          final node = row.read<String>('node');
          switch (row.read<String>('role')) {
            case 'from':
              from[id] = node;
            case 'to':
              to[id] = node;
            case 'alighted':
              (alighted[id] ??= {}).add(node);
            default:
              (passed[id] ??= {}).add(node);
          }
        }
        return {
          for (final MapEntry(key: id, value: start) in from.entries)
            RideId(id): RideNodeIndex(
              fromNode: start,
              toNode: to[id] ?? start,
              passed: passed[id] ?? const {},
              alighted: alighted[id] ?? const {},
            ),
        };
      });

  /// 여정 목록. 최근에 탄 것이 먼저다. 기록이 없는 여정은 뺀다.
  /// 거리는 탄 기록과 예정 기록(「곧 탈 구간」)을 나눠 센다: 예정 거리가 탄 거리에 들지 않는다.
  Stream<List<TripSummary>> watchTrips({required String today}) {
    final planned = '(r.date_input IS NOT NULL AND ${plannedLo('r.date_input')} > ?1)';
    return _db.customSelect(
      'SELECT t.id, t.title, count(r.id) AS rides, '
      'coalesce(sum(CASE WHEN $planned THEN 0 ELSE c.km10 END), 0) AS km10, '
      'coalesce(sum(CASE WHEN $planned THEN 1 ELSE 0 END), 0) AS planned_rides, '
      'coalesce(sum(CASE WHEN $planned THEN c.km10 ELSE 0 END), 0) AS planned_km10, '
      'min(c.date) AS first_date, max(c.date) AS last_date FROM trip t '
      'JOIN ride r ON r.trip_id = t.id AND r.deleted_at IS NULL '
      'LEFT JOIN ride_cache c ON c.ride_id = r.id '
      'WHERE t.deleted_at IS NULL GROUP BY t.id '
      'ORDER BY last_date IS NULL, last_date DESC, t.created_at DESC',
      variables: [d.Variable.withString(today)],
      readsFrom: {_db.tripTable, _db.rideTable, _db.rideCacheTable},
    ).watch().map((rows) => [
          for (final row in rows)
            TripSummary(
              tripId: TripId(row.read('id')),
              title: row.read('title'),
              rides: row.read('rides'),
              km10: row.read('km10'),
              plannedRides: row.read('planned_rides'),
              plannedKm10: row.read('planned_km10'),
              firstDate: row.readNullable('first_date'),
              lastDate: row.readNullable('last_date'),
            ),
        ]);
  }

  /// 여정에 묶인 기록.
  Future<List<RideId>> ridesInTrip(TripId id) async {
    final rows = await _db.customSelect(
      'SELECT id FROM ride WHERE trip_id = ? AND deleted_at IS NULL',
      variables: [d.Variable.withString(id.value)],
    ).get();
    return [for (final row in rows) RideId(row.read<String>('id'))];
  }

  /// 역 방문 목록. 최근 것이 먼저다.
  ///
  /// 방문은 앞날로 적을 수 없다. 파일로 들어온 앞날의 방문은 그날이 올 때까지 들지 않는다(지도 점이 미리 칠해지지 않게).
  Stream<List<VisitSummary>> watchVisits({required String today}) => _db.customSelect(
        'SELECT v.id, v.node_id, v.node_label, v.date_input, v.note, v.tone, c.date FROM visit v '
        'LEFT JOIN visit_cache c ON c.visit_id = v.id '
        'WHERE v.deleted_at IS NULL '
        'AND NOT (v.date_input IS NOT NULL AND ${plannedLo('v.date_input')} > ?) ORDER BY v.created_at DESC',
        variables: [d.Variable.withString(today)],
        readsFrom: {_db.visitTable, _db.visitCacheTable},
      ).watch().map((rows) => [
            for (final row in rows)
              VisitSummary(
                visitId: VisitId(row.read('id')),
                node: row.read('node_id'),
                label: row.read('node_label'),
                dateInput: row.readNullable('date_input'),
                date: row.readNullable('date'),
                note: row.readNullable('note'),
                tone: RailTone.parse(row.readNullable<String>('tone')),
              ),
          ]);

  /// 최근에 탄 노선. "이어서 타기"가 쓴다.
  Stream<List<String>> watchRecentLines({int limit = 40}) => _db.customSelect(
        'SELECT l.line_id, max(r.created_at) AS at FROM ride_leg_cache l '
        'JOIN ride r ON r.id = l.ride_id WHERE r.deleted_at IS NULL '
        'GROUP BY 1 ORDER BY at DESC LIMIT $limit',
        readsFrom: {_db.rideLegCacheTable, _db.rideTable},
      ).watch().map((rows) => [for (final row in rows) row.read<String>('line_id')]);

  /// 탄 단위와 그 단위의 최소 `effective_hi`. 완주율·배지·노선도가 모두 이것을 센다. 예정 기록은 들지 않는다.
  ///
  /// [excludeRideId]를 주면 그 기록을 뺀다: 기록 수정의 미리 보기가 고치는 기록을 바꿔 넣은 값을 센다.
  /// [excludeRideIds]는 배지를 굳힐 때 아직 확인하지 않은 기록(지난 예정)을 뺀다.
  Stream<Map<int, String?>> watchUnitHits({
    required bool carryover,
    required String today,
    RideId? excludeRideId,
    Iterable<RideId> excludeRideIds = const [],
  }) {
    final unit = _unit(carryover);
    final ridden = _riddenClause('ride_id', today: today, exclude: _excluded(excludeRideId, excludeRideIds));
    return _db.customSelect(
      'SELECT $unit AS unit, min(effective_hi) AS hi FROM ride_edge WHERE ${ridden.sql} GROUP BY 1',
      variables: ridden.vars,
      readsFrom: {_db.rideEdgeTable, _db.rideTable},
    ).watch().map(
          (rows) => {
            for (final row in rows) row.read<int>('unit'): row.readNullable<String>('hi'),
          },
        );
  }

  /// 실제로 달린 누적 거리. 분모 밖 구간과 반복 탑승까지 든다 (DESIGN §3.1). 예정 기록은 들지 않는다.
  Stream<int> watchTotalKm10({required String today}) {
    final ridden = _riddenClause('ride_id', today: today);
    return _db.customSelect(
      'SELECT coalesce(sum(km10), 0) AS km FROM ride_cache WHERE ${ridden.sql}',
      variables: ridden.vars,
      readsFrom: {_db.rideCacheTable, _db.rideTable},
    ).watchSingle().map((row) => row.read<int>('km'));
  }

  /// 예정 기록(「곧 탈 구간」)의 건수와 거리. 통계의 따로 보이는 한 줄과 지도 범례가 쓴다. 완주율에는 들지 않는다.
  Stream<({int rides, int km10})> watchPlannedSummary({required String today}) => _db.customSelect(
        'SELECT count(*) AS rides, coalesce(sum(c.km10), 0) AS km FROM ride r '
        'LEFT JOIN ride_cache c ON c.ride_id = r.id WHERE r.id IN ($_plannedIds)',
        variables: [d.Variable.withString(today)],
        readsFrom: {_db.rideTable, _db.rideCacheTable},
      ).watchSingle().map((row) => (rides: row.read<int>('rides'), km10: row.read<int>('km')));

  /// 예정으로 적었다가 그날이 온 기록 중 아직 확인하지 않은 것 (DESIGN §5.5, core [pendingGraduation]과 같은 판정).
  ///
  /// 마지막 저장(만든 시각과 고친 시각 중 늦은 쪽)의 JST 날짜가 탈 날보다 앞이고, 탈 날이 오늘 이전이며 [ackThrough]보다 뒤다.
  Stream<List<RideId>> watchPendingGraduatedRides({required String today, required String? ackThrough}) {
    final lo = plannedLo('date_input');
    return _db.customSelect(
      'SELECT id FROM ride WHERE deleted_at IS NULL AND date_input IS NOT NULL '
      'AND $lo <= ? '
      "AND date((max(created_at, updated_at) + 32400000) / 1000, 'unixepoch') < $lo"
      '${ackThrough == null ? '' : ' AND $lo > ?'} ORDER BY $lo, created_at',
      variables: [d.Variable.withString(today), if (ackThrough != null) d.Variable.withString(ackThrough)],
      readsFrom: {_db.rideTable},
    ).watch().map((rows) => [for (final row in rows) RideId(row.read<String>('id'))]);
  }

  /// 이 구간을 지난 기록의 수.
  Future<int> countRidesOn(Set<int> edges) async {
    if (edges.isEmpty) return 0;
    final row = await _db.customSelect(
      'SELECT count(DISTINCT ride_id) AS n FROM ride_edge WHERE edge IN (${_marks(edges.length)})',
      variables: [for (final n in edges) d.Variable.withInt(n)],
    ).getSingle();
    return row.read<int>('n');
  }

  /// 이 단위를 덮는 기록. 구간 끄기가 고칠 대상이다 (ARCHITECTURE §3.4).
  /// 예정 기록은 끄기가 자르지 않는다: 노선도의 「탄 구간」은 예정을 세지 않으므로 끄는 대상도 아니다.
  Future<List<RideId>> ridesCovering(Set<int> units, {required bool carryover, required String today}) async {
    if (units.isEmpty) return const [];
    final ridden = _riddenClause('ride_id', today: today);
    final rows = await _db.customSelect(
      'SELECT DISTINCT ride_id FROM ride_edge WHERE ${_unit(carryover)} IN (${_marks(units.length)}) AND ${ridden.sql}',
      variables: [for (final n in units) d.Variable.withInt(n), ...ridden.vars],
    ).get();
    return [for (final row in rows) RideId(row.read<String>('ride_id'))];
  }

  /// 날짜 모름 기록으로 탄 단위. 판이 바뀌어 날짜 모름으로 내려간 예정 기록(캐시 날짜는 없고 입력은 앞날)은 들지 않는다.
  Stream<Set<int>> watchUndatedUnits({bool carryover = true, required String today}) {
    final ridden = _riddenClause('e.ride_id', today: today);
    return _db.customSelect(
      'SELECT DISTINCT e.${_unit(carryover)} AS unit FROM ride_edge e '
      'JOIN ride_cache c ON c.ride_id = e.ride_id WHERE c.date IS NULL AND ${ridden.sql}',
      variables: ridden.vars,
      readsFrom: {_db.rideEdgeTable, _db.rideCacheTable, _db.rideTable},
    ).watch().map((rows) => {for (final row in rows) row.read<int>('unit')});
  }

  /// 마지막으로 바뀐 시각. 백업이 오래됐는지 판단한다.
  Stream<int?> watchLastChange() => _db.customSelect(
        'SELECT max(at) AS at FROM ('
        'SELECT max(updated_at) AS at FROM ride '
        'UNION ALL SELECT max(updated_at) FROM visit '
        'UNION ALL SELECT max(updated_at) FROM trip)',
        readsFrom: {_db.rideTable, _db.visitTable, _db.tripTable},
      ).watchSingle().map((row) => row.readNullable<int>('at'));

  /// 승계 설정에 맞는 단위 열.
  String _unit(bool carryover) => carryover ? 'unit_on' : 'unit_off';

  String _marks(int count) => List.filled(count, '?').join(', ');

  ResolveStatus _status(String wire) =>
      ResolveStatus.values.firstWhere((s) => s.wire == wire, orElse: () => ResolveStatus.error);
}
