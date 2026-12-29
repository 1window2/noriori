import 'package:drift/drift.dart' as d;

import 'package:noriori_core/noriori_core.dart';

import '../db/user_db.dart';
import 'record_summaries.dart';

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
        SELECT r.id, r.date_input, r.service_id, r.named_train_id, r.trip_id, c.date, c.km10, c.resolve_status, c.effective_hi,
               r.created_at, r.updated_at, r.import_source, r.from_alighted, r.to_alighted,
               r.journey_id, r.journey_seq,
               (SELECT count(*) FROM ride_leg_cache k WHERE k.ride_id = r.id AND k.resolve_status NOT IN ('ok', 'partial')) AS broken_legs,
               (SELECT count(*) FROM ride_leg_cache k WHERE k.ride_id = r.id AND k.demoted) AS demoted_legs,
               (SELECT min(n.role) FROM ride_node n WHERE n.ride_id = r.id AND n.node = first.from_node) AS from_role,
               (SELECT min(n.role) FROM ride_node n WHERE n.ride_id = r.id AND n.node = last.to_node) AS to_role,
               json_array_length(r.transfer_nodes) AS transfer_count,
               -- 해석한 기록은 해석 노선만(풀지 못한 구간은 캐시에 입력 노선으로 있다), 펼치지 못한 기록만 입력 노선도 본다. 입력에 남은 이관 전 노선(江差線)으로
               -- 이관 뒤 기록이 걸러지지 않게 한다 (DESIGN §6.1)
               CASE WHEN c.resolve_status IN ('ok', 'partial')
                    THEN (SELECT group_concat(DISTINCT k.line_id) FROM ride_leg_cache k WHERE k.ride_id = r.id)
                    ELSE (SELECT group_concat(u.line_id, ',') FROM (
                            SELECT k.line_id FROM ride_leg_cache k WHERE k.ride_id = r.id
                            UNION SELECT g.line_id FROM ride_leg g WHERE g.ride_id = r.id) u) END AS line_ids,
               first.line_label, first.from_label, last.to_label,
               coalesce(lc.line_id, first.line_id) AS line_id, lc.shown_line_id, first.from_node, last.to_node,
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
        readsFrom: {_db.rideTable, _db.rideCacheTable, _db.rideLegTable, _db.rideLegCacheTable, _db.rideNodeTable},
      ).watch().map((rows) => [
            for (final row in rows)
              RideSummary(
                rideId: RideId(row.read('id')),
                status: _status(row.read('resolve_status')),
                lineLabel: row.read('line_label'),
                fromLabel: row.read('from_label'),
                toLabel: row.read('to_label'),
                lineId: row.read('line_id'),
                shownLineId: row.readNullable('shown_line_id'),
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
                namedTrainId: switch (row.readNullable<String>('named_train_id')) {
                  final id? => NamedTrainId(id),
                  null => null,
                },
                brokenLegs: row.read('broken_legs'),
                demotedLegs: row.read('demoted_legs'),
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
                journeyId: switch (row.readNullable<String>('journey_id')) {
                  final id? => RideId(id),
                  null => null,
                },
                journeySeq: row.readNullable<int>('journey_seq'),
                fromRole: _role(row.readNullable<String>('from_role')),
                toRole: _role(row.readNullable<String>('to_role')),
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

  /// 예정 기록(「곧 탈 구간」)이 지날 구간. 지도의 옅은 선이 쓴다. 탄 구간과 겹치는 것은 화면이 뺀다.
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

  /// 예정 구간마다 그 구간을 지날 기록의 노선. 옅은 선의 JR·그 밖 색을 가린다.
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
                changes: _changesOf(row.read('body')),
              ),
          ]);

  /// 백업에서 온 내역의 본문은 글자인지만 보고 받았다. 꼴이 어긋난 한 줄이 목록 전체를 막지 않게 빈 내역으로 본다.
  static List<RideChange> _changesOf(String body) {
    try {
      return decodeRideChanges(body);
    } on FormatException {
      return const [];
    } on TypeError {
      return const [];
    }
  }

  // 칸의 해. 유효 날짜 범위(`effective_lo`~`effective_hi`)의 두 끝이 같은 해일 때만 안다. 범위는 기록이 아니라 칸의 것이다:
  // 여러 노선에 걸친 기록에서 날짜가 맞지 않는 구간만 날짜 모름이다 (DESIGN §2.8 구간별 해석).
  // 연대만 아는 기록도 폐지일이 범위를 한 해로 좁히면 든다. 날짜 모름은 하한이 없어 빠진다.
  // 입력 원문(`date`)의 글자를 자르지 않는다: 원문의 꼴이 무엇이든 쿼리가 죽지 않는다 (9회차 점검 A01).
  static const _rideYear = 'CAST(substr(e.effective_lo, 1, 4) AS INTEGER)';
  static const _yearKnown =
      'e.effective_lo IS NOT NULL AND e.effective_hi IS NOT NULL '
      'AND substr(e.effective_lo, 1, 4) = substr(e.effective_hi, 1, 4)';

  /// 구간을 처음 탄 해. 해를 모르는 기록은 들지 않는다. 타임 슬라이더가 쓴다.
  Stream<Map<int, int>> watchRiddenEdgeYears({required String today}) {
    final ridden = _riddenClause('e.ride_id', today: today);
    return _db.customSelect(
      'SELECT e.edge, min($_rideYear) AS first FROM ride_edge e '
      'WHERE $_yearKnown AND ${ridden.sql} GROUP BY e.edge',
      variables: ridden.vars,
      readsFrom: {_db.rideEdgeTable, _db.rideTable},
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
      'WHERE $_yearKnown AND ${ridden.sql} GROUP BY e.$unit',
      variables: ridden.vars,
      readsFrom: {_db.rideEdgeTable, _db.rideTable},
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
      'SELECT n.node AS node, min(n.effective_hi) AS hi FROM ride_node n WHERE ${ridden.sql} GROUP BY n.node',
      variables: ridden.vars,
      readsFrom: {_db.rideNodeTable, _db.rideTable},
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

  /// 역 [nodes]마다 거기서 승하차한 기록이 탄 구간 가운데 [edges]에 드는 것. 같은 기록 안에서만 잇는다: 한 기록이 지나가기만 한 역에서 다른 기록이
  /// 내렸으면 지나간 기록의 선은 들지 않는다. 환승역 방문 토글이 어느 갈래(JR·JR 외)에서 내렸는지 가릴 때 쓴다.
  Stream<Map<String, Set<int>>> watchAlightedEdges({required String today, required Set<String> nodes, required Set<int> edges}) {
    if (nodes.isEmpty || edges.isEmpty) return Stream.value(const {});
    final ridden = _riddenClause('n.ride_id', today: today);
    // 구간 번호는 SQL 글자로 적는다. 큰 역은 닿는 구간이 많아 변수 수의 한도에 걸릴 수 있고, 정수라 섞일 글자가 없다
    return _db.customSelect(
      'SELECT DISTINCT n.node AS node, e.edge AS edge FROM ride_node n '
      "JOIN ride_edge e ON e.ride_id = n.ride_id AND e.edge IN (${edges.join(',')}) "
      "WHERE n.role = 'alighted' AND n.node IN (${_marks(nodes.length)}) AND ${ridden.sql}",
      variables: [for (final node in nodes) d.Variable.withString(node), ...ridden.vars],
      readsFrom: {_db.rideNodeTable, _db.rideEdgeTable, _db.rideTable},
    ).watch().map((rows) {
      final out = <String, Set<int>>{};
      for (final row in rows) {
        (out[row.read<String>('node')] ??= {}).add(row.read<int>('edge'));
      }
      return out;
    });
  }

  /// 그 노선을 지난 기록. 해석한 탑승 구간(`ride_leg_cache`, 직통으로 지난 노선까지)의 노선이고, 펼치지 못한 기록만 입력한 구간(`ride_leg`)의 노선도
  /// 본다. [watchRides]의 `line_ids`와 같은 규칙이라 이관 전 노선(江差線)에 이관 뒤 기록이 걸리지 않는다 (DESIGN §6.1). 노선 상세의 기록 목록과 노선
  /// 거르기가 쓴다.
  Stream<Set<RideId>> watchRideIdsForLine(String lineId) => _db.customSelect(
        'SELECT r.id FROM ride r JOIN ride_cache c ON c.ride_id = r.id WHERE r.deleted_at IS NULL AND ('
        'EXISTS (SELECT 1 FROM ride_leg_cache k WHERE k.ride_id = r.id AND k.line_id = ?1) '
        "OR (c.resolve_status NOT IN ('ok', 'partial') AND EXISTS (SELECT 1 FROM ride_leg g WHERE g.ride_id = r.id AND g.line_id = ?1)))",
        variables: [d.Variable.withString(lineId)],
        readsFrom: {_db.rideTable, _db.rideCacheTable, _db.rideLegTable, _db.rideLegCacheTable},
      ).watch().map((rows) => {for (final row in rows) RideId(row.read<String>('id'))});

  /// [nodes](역 묶음이나 환승역의 노드)에 닿은 기록과 그 역할. 한 기록이 그 역들에서 한 번이라도 승하차했으면
  /// [NodeRole.alighted], 지나가기만 했으면 [NodeRole.passed]다. 역 기준 기록 목록과 건수가 쓴다.
  Stream<Map<RideId, NodeRole>> watchRideRolesForNodes(Set<String> nodes) {
    if (nodes.isEmpty) return Stream.value(const {});
    final list = nodes.toList()..sort();
    final marks = _marks(list.length);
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
  ///
  /// 날짜는 글자가 아니라 그 날짜가 될 수 있는 첫날과 끝날로 견준다: `2026-05-XX`는 5월 1일부터 31일이다. 보이는 값은 그 기록의 날짜 그대로다.
  Stream<List<TripSummary>> watchTrips({required String today}) => _db.customSelect(
        'SELECT t.id, t.title, c.km10, '
        '(r.date_input IS NOT NULL AND ${plannedLo('r.date_input')} > ?1) AS planned, '
        "CASE WHEN c.resolve_status IN ('ok', 'partial') THEN c.date ELSE coalesce(c.date, r.date_input) END AS shown, "
        'CASE WHEN c.date IS NOT NULL THEN c.effective_lo END AS lo, '
        'CASE WHEN c.date IS NOT NULL THEN c.effective_hi END AS hi FROM trip t '
        'JOIN ride r ON r.trip_id = t.id AND r.deleted_at IS NULL '
        'LEFT JOIN ride_cache c ON c.ride_id = r.id '
        'WHERE t.deleted_at IS NULL ORDER BY t.created_at DESC, t.id, r.created_at, r.id',
        variables: [d.Variable.withString(today)],
        readsFrom: {_db.tripTable, _db.rideTable, _db.rideCacheTable},
      ).watch().map((rows) {
        final trips = <String, List<d.QueryRow>>{};
        for (final row in rows) {
          (trips[row.read<String>('id')] ??= []).add(row);
        }
        final out = [for (final rides in trips.values) _tripOf(rides)];
        // 만든 차례(늦은 것이 먼저)로 읽었다. 날짜가 같으면 그 차례를 지키게 자리까지 견준다
        final order = [for (var i = 0; i < out.length; i++) i]
          ..sort((a, b) {
            final (x, y) = (out[a].dates, out[b].dates);
            if (x == null || y == null) return x == y ? a - b : (x == null ? 1 : -1);
            final last = y.hi.compareTo(x.hi);
            if (last != 0) return last;
            final first = y.lastLo.compareTo(x.lastLo);
            return first != 0 ? first : a - b;
          });
        return [for (final i in order) out[i].trip];
      });

  /// 여정 하나의 줄(기록마다 한 행)을 모은다. 앞 날짜는 첫날이 가장 이른 기록, 뒤 날짜는 끝날이 가장 늦은 기록의 날짜 원문이다.
  /// 첫날(끝날)이 같으면 폭이 넓은 쪽이다: 「2026-05-01」과 「2026-05-XX」의 범위는 5월이다.
  static ({TripSummary trip, ({String hi, String lastLo})? dates}) _tripOf(List<d.QueryRow> rides) {
    var km10 = 0, plannedKm10 = 0, planned = 0;
    final spans = <({String raw, String lo, String hi})>[];
    for (final row in rides) {
      final km = row.readNullable<int>('km10') ?? 0;
      if (row.read<int>('planned') != 0) {
        planned++;
        plannedKm10 += km;
      } else {
        km10 += km;
      }
      if (row.readNullable<String>('shown') case final raw?) {
        final span = DateSpan.parse(raw);
        spans.add((raw: raw, lo: row.readNullable<String>('lo') ?? span.lo, hi: row.readNullable<String>('hi') ?? span.hi));
      }
    }
    ({String raw, String lo, String hi})? first, last;
    for (final span in spans) {
      if (first == null || span.lo.compareTo(first.lo) < 0 || span.lo == first.lo && span.hi.compareTo(first.hi) > 0) first = span;
      if (last == null || span.hi.compareTo(last.hi) > 0 || span.hi == last.hi && span.lo.compareTo(last.lo) < 0) last = span;
    }
    return (
      trip: TripSummary(
        tripId: TripId(rides.first.read('id')),
        title: rides.first.read('title'),
        rides: rides.length,
        km10: km10,
        plannedRides: planned,
        plannedKm10: plannedKm10,
        firstDate: first?.raw,
        lastDate: last?.raw,
        undatedRides: rides.length - spans.length,
      ),
      dates: last == null ? null : (hi: last.hi, lastLo: spans.map((span) => span.lo).reduce(later)),
    );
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

  /// 탄 노선 전부. 최근에 기록한 것이 먼저다. "이어서 타기"가 쓴다. 예정 기록은 들지 않는다.
  /// 수를 자르지 않는다: 다 탄 노선·폐선도 들어 있어, 앞의 몇십 개만 주면 타다 만 노선이 뒤로 밀려 빠진다.
  Stream<List<String>> watchRecentLines({required String today}) {
    final ridden = _riddenClause('r.id', today: today);
    return _db.customSelect(
      'SELECT l.line_id, max(r.created_at) AS at FROM ride_leg_cache l '
      "JOIN ride r ON r.id = l.ride_id WHERE r.deleted_at IS NULL AND l.resolve_status IN ('ok', 'partial') AND ${ridden.sql} "
      'GROUP BY 1 ORDER BY at DESC',
      variables: ridden.vars,
      readsFrom: {_db.rideLegCacheTable, _db.rideTable},
    ).watch().map((rows) => [for (final row in rows) row.read<String>('line_id')]);
  }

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

  /// 이 구간을 지난 기록의 수. 예정 기록은 아직 지나지 않았으므로 세지 않는다([ridesCovering]과 같다).
  Future<int> countRidesOn(Set<int> edges, {required String today}) async {
    if (edges.isEmpty) return 0;
    final ridden = _riddenClause('ride_id', today: today);
    final row = await _db.customSelect(
      'SELECT count(DISTINCT ride_id) AS n FROM ride_edge WHERE edge IN (${_marks(edges.length)}) AND ${ridden.sql}',
      variables: [for (final n in edges) d.Variable.withInt(n), ...ridden.vars],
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

  /// [since] 전에 탔을 수도 있는 단위: 날짜 모름으로 탄 칸(날짜 모름 기록의 칸과, 날짜가 맞지 않아 그 구간만 날짜 모름인 칸)과,
  /// 날짜 범위가 [since]를 걸친 기록(「2026년」「2020년대」)의 칸. 판이 바뀌어 날짜 모름으로 내려간 예정 기록(캐시 날짜는 없고 입력은 앞날)은 들지 않는다.
  Stream<Set<int>> watchUndatedUnits({bool carryover = true, required String today, required String since}) {
    final ridden = _riddenClause('e.ride_id', today: today);
    return _db.customSelect(
      'SELECT DISTINCT e.${_unit(carryover)} AS unit FROM ride_edge e '
      'WHERE (e.effective_lo IS NULL OR (e.effective_lo < ? AND e.effective_hi >= ?)) AND ${ridden.sql}',
      variables: [d.Variable.withString(since), d.Variable.withString(since), ...ridden.vars],
      readsFrom: {_db.rideEdgeTable, _db.rideTable},
    ).watch().map((rows) => {for (final row in rows) row.read<int>('unit')});
  }

  /// [at] 뒤에 바뀐 기록 가운데 가장 먼저 바뀐 것의 시각. 없으면 null이고, [at]이 null이면 모든 기록에서 찾는다. 백업이 오래됐는지 여기서부터 잰다.
  /// 기록에는 마지막으로 고친 시각만 남으므로, 백업되지 않은 기록을 또 고치면 그 기록은 다시 고친 때부터 센다.
  Stream<int?> watchFirstChangeAfter(int? at) => _db.customSelect(
        'SELECT min(at) AS at FROM ('
        'SELECT min(updated_at) AS at FROM ride WHERE updated_at > ?1 '
        'UNION ALL SELECT min(updated_at) FROM visit WHERE updated_at > ?1 '
        'UNION ALL SELECT min(updated_at) FROM trip WHERE updated_at > ?1)',
        variables: [d.Variable.withInt(at ?? -1)],
        readsFrom: {_db.rideTable, _db.visitTable, _db.tripTable},
      ).watchSingle().map((row) => row.readNullable<int>('at'));

  /// 마지막으로 바뀐 시각.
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

  NodeRole? _role(String? wire) => wire == null ? null : NodeRole.values.where((r) => r.wire == wire).firstOrNull;
}
