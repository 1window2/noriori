import 'package:drift/drift.dart';
import 'package:noriori_core/noriori_core.dart';

import '../db/user_db.dart';
import 'pack_meta.dart';

/// 팩의 선로망을 core가 계산할 값으로 읽는다. 세션에 한 번 읽고 메모리에 둔다.
///
/// 표와 열은 팩 계약(`pack_contract.g.dart`)대로 있다고 보고 읽는다. 있는지 묻지 않는다: 계약에 어긋난 팩은
/// 붙인 직후의 계약 검사([checkPackContract])에서 걸러진다.
final class NetworkReader {
  const NetworkReader(this._db);

  final UserDb _db;

  Future<List<QueryRow>> _rows(String sql) => _db.customSelect(sql).get();

  Future<NetworkData> read() async {
    final meta = await PackMeta.of(_db);
    final routes = await _rows(
      'SELECT id, line_id, role, from_node, to_node, closed FROM master.route',
    );
    final edges = await _rows('''
      SELECT e.id, e.n, e.from_node, e.to_node, k.m
      FROM master.edge e JOIN master.edge_km k ON k.edge_id = e.id
    ''');
    final routeEdges = await _rows(
      'SELECT route_id, seq, edge_id FROM master.route_edge ORDER BY route_id, seq',
    );
    // 계통의 역 순서가 먼저다. 한 자리(계통·순번)에 정차 기간 행은 하나다
    final stops = await _rows('''
      SELECT route_id, seq, node_id, km_cum, is_stop, is_end_point, km_estimated, $periodColumns
      FROM master.route_stop ORDER BY route_id, seq
    ''');
    // 구간 소속·수명·단위는 팩을 만든 차례(노선을 따라가는 순서)로 읽고, 한 구간 안의 기간 순은 Network가 세운다.
    // 전역 차례는 「그날의 회사들」의 나열 순서 같은 곳에 그대로 드러나서 기간 순으로 바꾸지 않는다.
    // 기간의 처음·끝을 묻는 곳은 차례가 아니라 Network.attrAtEnd로 고른다 (9회차 점검 A11, 4차 R4B-13)
    final attrs = await _rows('''
      SELECT edge_id, line_id, operator_id, lineage_id, carryover_group, $periodColumns
      FROM master.edge_attr ORDER BY rowid
    ''');
    final lives = await _rows('SELECT edge_id, status, $periodColumns FROM master.edge_life ORDER BY rowid');
    final units = await _rows('''
      SELECT n, unit_key, carryover, edge_id, m, class, $periodColumns
      FROM master.denominator_unit ORDER BY rowid
    ''');
    final nodes = await _rows('SELECT id, group_id, site FROM master.node_public');
    final operators = await _rows('SELECT id, category FROM master.operator ORDER BY rowid');
    final lines = await _rows('SELECT id, type, rule_class FROM master.line ORDER BY rowid');
    final edgeTypes = await _rows('SELECT edge_id, type FROM master.edge_type');
    final prefs = await _rows('SELECT edge_id, pref, km FROM master.edge_pref');
    // 기간별 노선 소속 (DESIGN §8.3)
    final members = await _rows(
      'SELECT line_id, member_line_id, from_node, to_node, $periodColumns FROM master.line_period '
      "WHERE kind = 'member' AND member_line_id IS NOT NULL AND member_line_id != '' $byPeriodOrder",
    );
    // 같은 면허 구간을 다른 노선으로도 둔 역 (2026-11-30)
    final dups = await _rows('SELECT line_id, node_id, $periodColumns FROM master.line_dup $byPeriodOrder');
    // 정차 기간 사이 서지 않은 때
    final gapsOf = <String, List<NetPeriod>>{};
    for (final row in await _rows('SELECT route_id, seq, $periodColumns FROM master.route_stop_gap $byPeriodOrder')) {
      (gapsOf['${row.read<String>('route_id')}|${row.read<int>('seq')}'] ??= []).add(periodOfRow(row));
    }
    // 끝 노드로 고를 수 있는 서지 않는 기간과 그날 노드의 정체 (5번 결정 2026-11-21)
    final selectOf = <String, List<NetSelectSpan>>{};
    for (final row in await _rows('SELECT route_id, seq, $periodColumns, style FROM master.route_stop_select $byPeriodOrder')) {
      (selectOf['${row.read<String>('route_id')}|${row.read<int>('seq')}'] ??= [])
          .add(NetSelectSpan(period: periodOfRow(row), style: row.read('style')));
    }
    final era = await _rows('SELECT edge_id, line_id, m FROM master.edge_km_era');
    // 한 방향 운행 칸과 한 방향 정차 (DESIGN §8)
    final oneWays = [
      for (final row in await _rows('SELECT route_id, edge_id, from_node, to_node, $periodColumns FROM master.edge_one_way $byPeriodOrder'))
        NetOneWay(
          routeId: row.read('route_id'),
          edgeId: row.read('edge_id'),
          from: row.read('from_node'),
          to: row.read('to_node'),
          period: periodOfRow(row),
        ),
    ];
    final stopDirections = [
      for (final row in await _rows('SELECT route_id, node_id, direction, label, use, $periodColumns FROM master.stop_direction $byPeriodOrder'))
        NetStopDirection(
          routeId: row.read('route_id'),
          node: row.read('node_id'),
          direction: row.read('direction'),
          label: row.readNullable('label'),
          use: row.readNullable('use'),
          period: periodOfRow(row),
        ),
    ];
    final seasonOff = [
      for (final row in await _rows('SELECT line_id, route_id, edge_id, $periodColumns FROM master.season_off $byPeriodOrder'))
        NetSeasonOff(lineId: row.read('line_id'), routeId: row.readNullable('route_id'), edge: row.read('edge_id'), period: periodOfRow(row)),
    ];
    final seasonRules = [
      for (final row in await _rows('SELECT line_id, route_id, from_month, to_month FROM master.season_rule ORDER BY rowid'))
        NetSeasonRule(lineId: row.read('line_id'), routeId: row.readNullable('route_id'), fromMonth: row.read('from_month'), toMonth: row.read('to_month')),
    ];
    // 営業キロ가 바뀐 구간(지금 km와 다른 행이 있는 칸)의 기간 km 전부 (DESIGN §2.8 C).
    // 기간 순으로 읽는다: 경계가 범위라 두 행이 함께 걸리는 날은 앞 기간의 값이다 (Network._meters)
    final kmPeriods = [
      for (final row in await _rows(
        'SELECT edge_id, line_id, $periodColumns, m FROM master.edge_km_period '
        'WHERE edge_id IN (SELECT p.edge_id FROM master.edge_km_period p '
        'LEFT JOIN master.edge_km_era r ON r.edge_id = p.edge_id AND r.line_id = p.line_id '
        'LEFT JOIN master.edge_km k ON k.edge_id = p.edge_id WHERE p.m IS NOT coalesce(r.m, k.m)) $byPeriodOrder',
      ))
        NetKmPeriod(
          edgeId: row.read('edge_id'),
          lineId: _text(row.readNullable('line_id')),
          period: periodOfRow(row),
          meters: row.read('m'),
        ),
    ];
    // 승계 켬의 국철 시대 폐역. 한 순번에 기간 행이 둘이면 뒤 기간의 것이다
    final carryoverStops = <String, Map<int, NetPeriod>>{};
    for (final row in await _rows('SELECT route_id, seq, $periodColumns FROM master.route_stop_carryover $byPeriodOrder')) {
      (carryoverStops[row.read<String>('route_id')] ??= {})[row.read<int>('seq')] = periodOfRow(row);
    }
    // 동결 뒤 은퇴한 ID의 redirect (DESIGN §2.10, ARCHITECTURE §7.3 #2). split은 대상 행이 여럿이고 팩의 차례가 후보 차례다
    final redirects = [
      for (final row in await _rows('SELECT old_id, kind, mode, new_id FROM master.id_redirect ORDER BY rowid'))
        NetRedirect(
          oldId: row.read('old_id'),
          kind: row.read('kind'),
          mode: RedirectMode.parse(row.read('mode')),
          newId: row.read<String?>('new_id'),
        ),
    ];
    // 역 번호 (DESIGN §2.7 「역 번호」)
    final stationNumbers = [
      for (final row in await _rows(
        'SELECT node_id, line_id, service_id, text, lead, symbol, body, ord, suffix, platform, $periodColumns FROM master.station_number ORDER BY rowid',
      ))
        StationNumber(
          node: row.read('node_id'),
          lineId: row.readNullable('line_id'),
          serviceId: row.readNullable('service_id'),
          text: row.read('text'),
          lead: row.readNullable('lead'),
          symbol: row.readNullable('symbol'),
          body: row.read('body'),
          ord: row.read('ord'),
          suffix: row.readNullable('suffix'),
          platform: row.readNullable('platform'),
          period: periodOfRow(row),
        ),
    ];
    return NetworkData(
      stationNumbers: stationNumbers,
      nodeMoves: [
        for (final row in await _rows('SELECT old_node, new_node, moved_on_lo, moved_on_hi FROM master.node_move ORDER BY moved_on_lo, moved_on_hi, rowid'))
          NetNodeMove(oldNode: row.read('old_node'), newNode: row.read('new_node'), lo: row.read('moved_on_lo'), hi: row.read('moved_on_hi')),
      ],
      nodeAliases: [
        for (final row in await _rows('SELECT route_id, old_node, new_node, $periodColumns FROM master.route_node_alias $byPeriodOrder'))
          NetNodeAlias(routeId: row.read('route_id'), oldNode: row.read('old_node'), newNode: row.read('new_node'), period: periodOfRow(row)),
      ],
      floorDate: meta.floorDate,
      carryoverStops: carryoverStops,
      redirects: redirects,
      asOf: meta.asOf,
      kmPeriods: kmPeriods,
      seasonOff: seasonOff,
      seasonRules: seasonRules,
      services: await _services(),
      trains: await _trains(),
      corridors: await _corridors(),
      routes: [
        for (final row in routes)
          NetRoute(
            id: row.read('id'),
            lineId: row.read('line_id'),
            role: row.read('role'),
            fromNode: row.read('from_node'),
            toNode: row.read('to_node'),
            closed: row.read<int>('closed') != 0,
          ),
      ],
      edges: [
        for (final row in edges)
          NetEdge(
            id: row.read('id'),
            n: row.read('n'),
            from: row.read('from_node'),
            to: row.read('to_node'),
            meters: row.read('m'),
          ),
      ],
      routeEdges: [
        for (final row in routeEdges)
          NetRouteEdge(
            routeId: row.read('route_id'),
            seq: row.read('seq'),
            edgeId: row.read('edge_id'),
          ),
      ],
      stops: [
        for (final row in stops)
          NetStop(
            routeId: row.read('route_id'),
            seq: row.read('seq'),
            node: row.read('node_id'),
            kmCum: row.read<double>('km_cum'),
            isStop: row.read<int>('is_stop') != 0,
            isEndPoint: row.read<int>('is_end_point') != 0,
            kmEstimated: row.read<int>('km_estimated') != 0,
            period: periodOfRow(row),
            gaps: gapsOf['${row.read<String>('route_id')}|${row.read<int>('seq')}'] ?? const [],
            selectSpans: selectOf['${row.read<String>('route_id')}|${row.read<int>('seq')}'] ?? const [],
          ),
      ],
      attrs: [
        for (final row in attrs)
          NetAttr(
            edgeId: row.read('edge_id'),
            lineId: row.read('line_id'),
            operatorId: row.read('operator_id'),
            lineageId: row.read('lineage_id'),
            carryoverGroup: row.read('carryover_group'),
            period: periodOfRow(row),
          ),
      ],
      lives: [
        for (final row in lives)
          NetLife(
            edgeId: row.read('edge_id'),
            suspended: row.read<String>('status') == 'suspended',
            period: periodOfRow(row),
          ),
      ],
      units: [
        for (final row in units)
          NetUnit(
            n: row.read('n'),
            key: row.read('unit_key'),
            carryover: row.read<String>('carryover') == 'on',
            edgeId: row.read('edge_id'),
            meters: row.read('m'),
            normal: row.read<String>('class') == 'normal',
            period: periodOfRow(row),
          ),
      ],
      publicNodes: {for (final row in nodes) row.read<String>('id')},
      nodeGroups: {for (final row in nodes) row.read<String>('id'): row.read<String>('group_id')},
      groupNumbers: {
        for (final row in await _rows('SELECT id, n FROM master.station_group'))
          row.read<String>('id'): row.read<int>('n'),
      },
      nodeSites: {for (final row in nodes) row.read<String>('id'): ?row.readNullable<int>('site')},
      // 걸어서 갈아타는 다른 이름 역 쌍과, 그 두 역의 선로가 이어진 기간. 상대 역은 이름이 다를 때만 적혀 있다 (DESIGN §14.1).
      // route_link에는 환승으로 인정한 쌍만 있어 갈래가 늘 간접환승이다. 노선 화면·지도의 환승 표시와 같은 행이다. walk_pair는 도보환승이고 걷는 시간을 함께 가진다
      walks: [
        for (final row in await _rows('''
          SELECT DISTINCT s.node_id AS a, l.other_node AS b, l.valid_from_lo, l.valid_from_hi, l.valid_to_lo, l.valid_to_hi,
            l.kind != 'transfer' AS track, 'indirect' AS transfer_kind, NULL AS minutes, p.lat AS lat_a, p.lon AS lon_a, q.lat AS lat_b, q.lon AS lon_b
          FROM master.route_link l JOIN master.route_stop s ON s.route_id = l.route_id AND s.seq = l.seq
            LEFT JOIN master.node_position p ON p.node_id = s.node_id LEFT JOIN master.node_position q ON q.node_id = l.other_node
          WHERE l.other_node IS NOT NULL AND l.other_node != ''
          UNION ALL
          SELECT w.node_a, w.node_b, w.valid_from_lo, w.valid_from_hi, w.valid_to_lo, w.valid_to_hi, 0, 'walk', w.minutes, p.lat, p.lon, q.lat, q.lon
          FROM master.walk_pair w
            LEFT JOIN master.node_position p ON p.node_id = w.node_a LEFT JOIN master.node_position q ON q.node_id = w.node_b
          ORDER BY a, b, track, l.valid_from_lo, l.valid_from_hi, l.valid_to_lo, l.valid_to_hi
        '''))
          NetWalk(
            from: row.read('a'),
            to: row.read('b'),
            period: periodOfRow(row),
            // 좌표가 없는 역(옛 정류장)이 끼면 거리를 모른다
            meters: switch ([for (final at in const ['lat_a', 'lon_a', 'lat_b', 'lon_b']) row.readNullable<double>(at)]) {
              [final latA?, final lonA?, final latB?, final lonB?] => (distanceKm(latA, lonA, latB, lonB) * 1000).round(),
              _ => null,
            },
            minutes: row.readNullable('minutes'),
            track: row.read<int>('track') == 1,
            kind: TransferKind.parse(row.read('transfer_kind')),
          ),
      ],
      changes: [
        for (final row in await _rows('''
          SELECT DISTINCT s.node_id AS node, l.other_line_id AS line, l.valid_from_lo, l.valid_from_hi, l.valid_to_lo, l.valid_to_hi
          FROM master.route_link l JOIN master.route_stop s ON s.route_id = l.route_id AND s.seq = l.seq
            JOIN master.node_public n ON n.id = s.node_id
          WHERE n.group_id IN (SELECT group_id FROM master.node_public GROUP BY group_id HAVING count(*) > 1)
          ORDER BY 1, 2, 3, 4, 5, 6
        '''))
          NetChange(node: row.read('node'), line: row.read('line'), period: periodOfRow(row)),
      ],
      trackLinks: [
        for (final row in await _rows('''
          SELECT DISTINCT r.line_id AS line, l.route_id, s.node_id AS node, l.other_line_id AS other_line, l.side, l.next_stop_node AS next_stop,
            l.kind = 'branch' AS fork, 0 AS reverse, l.valid_from_lo, l.valid_from_hi, l.valid_to_lo, l.valid_to_hi
          FROM master.route_link l JOIN master.route r ON r.id = l.route_id
            JOIN master.route_stop s ON s.route_id = l.route_id AND s.seq = l.seq
          WHERE l.kind IN ('continue', 'branch') AND r.line_id != l.other_line_id AND l.at_edge = 0 AND coalesce(l.other_node, '') = ''
          UNION
          SELECT r.line_id, l.route_id, s.node_id, l.other_line_id, NULL, l.next_stop_node, 0, 1, l.valid_from_lo, l.valid_from_hi, l.valid_to_lo, l.valid_to_hi
          FROM master.route_link_reverse l JOIN master.route r ON r.id = l.route_id
            JOIN master.route_stop s ON s.route_id = l.route_id AND s.seq = l.seq
          ORDER BY 1, 3, 4, 7, 8, 9, 10, 11, 12, 2, 5, 6
        '''))
          NetTrackLink(
            line: row.read('line'),
            route: row.read('route_id'),
            node: row.read('node'),
            otherLine: row.read('other_line'),
            side: row.readNullable('side'),
            nextStop: row.readNullable('next_stop'),
            fork: row.read<int>('fork') == 1,
            reverse: row.read<int>('reverse') == 1,
            period: periodOfRow(row),
          ),
      ],
      lineLinks: [
        for (final row in await _rows('''
          SELECT DISTINCT l.route_id, s.node_id AS node, l.side, l.next_stop_node AS next_stop, 0 AS reverse, r.line_id = l.other_line_id AS same_line,
            l.valid_from_lo, l.valid_from_hi, l.valid_to_lo, l.valid_to_hi
          FROM master.route_link l JOIN master.route r ON r.id = l.route_id
            JOIN master.route_stop s ON s.route_id = l.route_id AND s.seq = l.seq
          WHERE (l.kind = 'continue' OR l.kind = 'branch' AND r.line_id = l.other_line_id) AND l.at_edge = 0 AND coalesce(l.other_node, '') = ''
            AND r.line_id IN (SELECT line_id FROM master.route GROUP BY line_id HAVING count(*) > 1)
          UNION
          SELECT l.route_id, s.node_id, NULL, l.next_stop_node, 1, 1, l.valid_from_lo, l.valid_from_hi, l.valid_to_lo, l.valid_to_hi
          FROM master.route_link_reverse l JOIN master.route r ON r.id = l.route_id AND r.line_id = l.other_line_id
            JOIN master.route_stop s ON s.route_id = l.route_id AND s.seq = l.seq
          ORDER BY 1, 2, 3, 4, 5, 6, 7, 8, 9, 10
        '''))
          NetLineLink(
            routeId: row.read('route_id'),
            node: row.read('node'),
            side: row.readNullable('side'),
            nextStop: row.readNullable('next_stop'),
            reverse: row.read<int>('reverse') == 1,
            sameLine: row.read<int>('same_line') == 1,
            period: periodOfRow(row),
          ),
      ],
      hubs: {
        for (final row in await _rows('SELECT DISTINCT node_id, hub_id FROM master.station_platform'))
          row.read<String>('node_id'): row.read<String>('hub_id'),
      },
      operators: [
        for (final row in operators)
          NetOperator(id: row.read('id'), category: row.read('category')),
      ],
      lineOrder: [for (final row in lines) row.read<String>('id')],
      shinkansenLines: {
        for (final row in lines)
          if (row.readNullable<String>('rule_class') == 'shinkansen') row.read<String>('id'),
      },
      lineTypes: {for (final row in lines) row.read<String>('id'): row.read<String>('type')},
      edgeTypes: {for (final row in edgeTypes) row.read<String>('edge_id'): row.read<String>('type')},
      oneWays: oneWays,
      stopDirections: stopDirections,
      members: [
        for (final row in members)
          NetMember(
            lineId: row.read('line_id'),
            memberOf: row.read('member_line_id'),
            fromNode: _text(row.readNullable('from_node')),
            toNode: _text(row.readNullable('to_node')),
            period: periodOfRow(row),
          ),
      ],
      lineDups: [
        for (final row in dups)
          NetLineDup(lineId: row.read('line_id'), node: row.read('node_id'), period: periodOfRow(row)),
      ],
      eraMeters: {
        for (final row in era) '${row.read<String>('line_id')}\u0000${row.read<String>('edge_id')}': row.read<int>('m'),
      },
      edgePrefs: [
        for (final row in prefs)
          NetEdgePref(
            edgeId: row.read('edge_id'),
            pref: int.parse(row.read<String>('pref')),
            meters: (row.read<double>('km') * 1000).round(),
          ),
      ],
    );
  }

  /// 운행 계통과 판. 판은 계통마다 번호 순이고, 번호는 기간 순이다.
  Future<List<NetService>> _services() async {
    final partsOf = <String, List<NetServicePart>>{};
    for (final row in await _rows(
      'SELECT service_id, edition, route_id, from_node, to_node FROM master.service_part ORDER BY service_id, edition, seq',
    )) {
      (partsOf['${row.read<String>('service_id')}|${row.read<int>('edition')}'] ??= []).add(
        NetServicePart(
          routeId: row.read('route_id'),
          from: row.read('from_node'),
          to: row.read('to_node'),
        ),
      );
    }
    final stopsOf = <String, Set<String>>{};
    for (final row in await _rows('SELECT service_id, edition, node_id FROM master.service_stop')) {
      (stopsOf['${row.read<String>('service_id')}|${row.read<int>('edition')}'] ??= {}).add(row.read('node_id'));
    }
    final editionsOf = <String, List<NetServiceEdition>>{};
    for (final row in await _rows('''
      SELECT service_id, edition, $periodColumns, all_stops, direction
      FROM master.service_edition ORDER BY service_id, edition
    ''')) {
      final key = '${row.read<String>('service_id')}|${row.read<int>('edition')}';
      (editionsOf[row.read<String>('service_id')] ??= []).add(NetServiceEdition(
        period: periodOfRow(row),
        parts: partsOf[key] ?? const [],
        stops: row.read<int>('all_stops') == 1 ? null : (stopsOf[key] ?? const {}),
        direction: row.read('direction'),
      ));
    }
    return [
      for (final row in await _rows('SELECT id, closed FROM master.service ORDER BY rowid'))
        NetService(
          id: row.read('id'),
          closed: row.read<int>('closed') == 1,
          editions: editionsOf[row.read<String>('id')] ?? const [],
        ),
    ];
  }

  /// 애칭 열차와 판·경로·정차역 (DESIGN §2.13).
  Future<List<NetNamedTrain>> _trains() async {
    String pathKey(QueryRow row) => '${row.read<String>('train_id')}|${row.read<int>('edition')}|${row.read<int>('path')}';
    final partsOf = <String, List<NetServicePart>>{};
    for (final row in await _rows(
      'SELECT train_id, edition, path, route_id, from_node, to_node FROM master.named_train_part ORDER BY train_id, edition, path, seq',
    )) {
      (partsOf[pathKey(row)] ??= []).add(NetServicePart(routeId: row.read('route_id'), from: row.read('from_node'), to: row.read('to_node')));
    }
    final stopsOf = <String, List<NetTrainStop>>{};
    for (final row in await _rows(
      'SELECT train_id, edition, path, part_seq, node_id, use FROM master.named_train_stop ORDER BY train_id, edition, path, pos',
    )) {
      (stopsOf[pathKey(row)] ??= [])
          .add(NetTrainStop(part: row.read('part_seq'), node: row.read('node_id'), use: TrainStopUse.parse(row.read('use'))));
    }
    final pathsOf = <String, List<NetTrainPath>>{};
    for (final row in await _rows(
      'SELECT train_id, edition, path, label_ja, label_ko, label_en, direction, condition, is_default '
      'FROM master.named_train_path ORDER BY train_id, edition, path',
    )) {
      (pathsOf['${row.read<String>('train_id')}|${row.read<int>('edition')}'] ??= []).add(NetTrainPath(
        index: row.read('path'),
        parts: partsOf[pathKey(row)] ?? const [],
        stops: stopsOf[pathKey(row)] ?? const [],
        forward: row.read<String>('direction') == 'forward',
        condition: _text(row.readNullable('condition')),
        isDefault: row.read<int>('is_default') == 1,
        labelJa: _text(row.readNullable('label_ja')),
        labelKo: _text(row.readNullable('label_ko')),
        labelEn: _text(row.readNullable('label_en')),
      ));
    }
    final editionsOf = <String, List<NetTrainEdition>>{};
    for (final row in await _rows(
      'SELECT train_id, edition, $periodColumns, start_known, stops_known FROM master.named_train_edition ORDER BY train_id, edition',
    )) {
      (editionsOf[row.read<String>('train_id')] ??= []).add(NetTrainEdition(
        period: periodOfRow(row),
        startKnown: row.read<int>('start_known') == 1,
        stopsKnown: row.read<int>('stops_known') == 1,
        paths: pathsOf['${row.read<String>('train_id')}|${row.read<int>('edition')}'] ?? const [],
      ));
    }
    return [
      for (final row in await _rows('SELECT id, kind, cadence, $periodColumns FROM master.named_train ORDER BY rowid'))
        NetNamedTrain(
          id: row.read('id'),
          kind: row.read('kind'),
          cadence: row.read('cadence'),
          period: periodOfRow(row),
          editions: editionsOf[row.read<String>('id')] ?? const [],
        ),
    ];
  }

  /// 직통 띠 (DESIGN §2.13).
  Future<List<NetCorridor>> _corridors() async {
    final partsOf = <String, List<NetServicePart>>{};
    for (final row in await _rows(
      'SELECT corridor_id, route_id, from_node, to_node FROM master.through_corridor_part ORDER BY corridor_id, seq',
    )) {
      (partsOf[row.read<String>('corridor_id')] ??= [])
          .add(NetServicePart(routeId: row.read('route_id'), from: row.read('from_node'), to: row.read('to_node')));
    }
    final stopsOf = <String, Set<String>>{};
    for (final row in await _rows('SELECT corridor_id, node_id FROM master.through_corridor_stop')) {
      (stopsOf[row.read<String>('corridor_id')] ??= {}).add(row.read('node_id'));
    }
    return [
      for (final row in await _rows('SELECT id, tier, direction, $periodColumns, confirmed_from, stops_restricted FROM master.through_corridor ORDER BY rowid'))
        NetCorridor(
          id: row.read('id'),
          tier: row.read('tier'),
          forward: row.read<String>('direction') == 'forward',
          // 시작을 모르는 띠는 확인된 첫날부터만 확실하다. 그 앞의 날에 갈아타지 않았다고 적으면 1955년 八王子→川越도 직통이 된다
          period: switch ((periodOfRow(row), row.read<String?>('confirmed_from'))) {
            (final period, final confirmed?) when period.startUnknown =>
              NetPeriod.fromRow(fromLo: period.fromLo, fromHi: confirmed, toLo: period.toLo, toHi: period.toHi),
            (final period, _) => period,
          },
          parts: partsOf[row.read<String>('id')] ?? const [],
          stops: row.read<int>('stops_restricted') == 1 ? stopsOf[row.read<String>('id')] ?? const {} : null,
        ),
    ];
  }

  static String? _text(String? value) => value == null || value.isEmpty ? null : value;
}

/// 기간 표의 4열. 모든 기간 표가 같은 이름·같은 뜻이다.
const periodColumns = 'valid_from_lo, valid_from_hi, valid_to_lo, valid_to_hi';

/// 기간 표를 읽는 차례: 기간 순, 기간이 같으면 팩을 만든 차례. 차례를 적지 않으면 인덱스나 실행 계획에 따라 행 순서가 달라진다.
const byPeriodOrder = 'ORDER BY valid_from_lo, valid_to_hi, rowid';

/// `IN (...)`에 넣을 자리표 [n]개.
String sqlMarks(int n) => List.filled(n, '?').join(',');

/// [ids]를 `IN (...)` 한 번에 실을 만큼씩 자른 것. 같은 값은 한 번만 든다.
Iterable<List<T>> inChunks<T>(Iterable<T> ids, [int size = 500]) sync* {
  final all = ids.toSet().toList();
  for (var start = 0; start < all.length; start += size) {
    yield all.sublist(start, start + size > all.length ? all.length : start + size);
  }
}

/// 기간 표 행의 4열. 팩 4에서는 넷 다 비지 않는다.
NetPeriod periodOfRow(QueryRow row) => NetPeriod.fromRow(
      fromLo: row.read('valid_from_lo'),
      fromHi: row.read('valid_from_hi'),
      toLo: row.read('valid_to_lo'),
      toHi: row.read('valid_to_hi'),
    );
