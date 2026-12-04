import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:noriori_core/noriori_core.dart';

import '../db/user_db.dart';
import '../records/record_queries.dart';

/// 이 코드가 읽을 수 있는 데이터 팩의 스키마. 쿼리가 팩 스키마에 묶이므로 여기에 둔다.
const supportedPackSchema = 3;

/// 팩의 규모. 판이 붙었는지 화면과 시험에서 확인하는 값이다.
final class PackSummary {
  const PackSummary({required this.stations, required this.lines});

  final int stations;
  final int lines;
}

/// 열람 전용 항목의 자리 (검색에서 그 노선 화면으로 갈 때).
final class ArchivePlace {
  const ArchivePlace({this.routeId, this.node});

  final String? routeId;
  final String? node;
}

/// 검색 결과 하나.
final class SearchHit {
  const SearchHit({required this.kind, required this.id});

  /// `line`, `node`, `service`.
  final String kind;
  final String id;
}

/// 판이 바뀌지 않는 세션 동안 메모리에 두는 이름. 역 이름은 필요할 때 읽는다.
final class NameBook {
  const NameBook({required this.lines, required this.routes, required this.operators, this.lineRows = const {}, this.languages = const []});

  final Map<String, String> lines;
  final Map<String, String> routes;
  final Map<String, String> operators;

  /// 이름이 바뀐 노선의 언어별 이름 행(기간 포함).
  final Map<String, Map<String, List<NameRow>>> lineRows;
  final List<String> languages;

  /// 그날의 노선 이름(桜島線 ~1961-04-25 西成線, 東京メトロ銀座線 ~2004-04-01 営団銀座線). 날짜 모름이면 지금 이름이다.
  /// 역 이름과 같은 방식으로 고른다 (docs/redesign.md §4 결정 3)
  NameBook on(String? day) {
    if (day == null || lineRows.isEmpty) return this;
    return NameBook(
      lines: {
        ...lines,
        for (final MapEntry(key: id, value: rows) in lineRows.entries)
          id: ?languages.map((lang) => pickName(rows[lang] ?? const [], date: day)).nonNulls.firstOrNull,
      },
      routes: routes,
      operators: operators,
    );
  }
}

/// 팩에 그 표·열이 있는지 물은 답. 연결(세션)마다 한 번만 묻는다: 팩은 세션 동안 바뀌지 않는데
/// 노선 화면 하나가 같은 물음을 계통 수의 몇 배만큼 되풀이했다 (9회차 앱 2차 점검 B01).
/// 읽는 객체는 언어마다 새로 만들어지므로 답은 DB 객체에 매단다. 물음 자체를 없애는 일(팩 계약)은 따로다.
final _probes = Expando<Map<String, bool>>('pack probes');

/// 데이터 팩을 읽는 쿼리. 앱 코드는 `node`가 아니라 `node_public`을 읽는다.
final class PackReader {
  const PackReader(this._db, {this.languages = koreanFirst});

  final UserDb _db;

  /// 이름을 고르는 순서. 앱 언어를 따른다.
  final List<String> languages;

  /// 화면 이름은 한국어를 먼저, 없으면 일본어다.
  static const koreanFirst = ['ko', 'ja'];
  static const englishFirst = ['en', 'ja', 'ko'];
  static const japaneseFirst = ['ja', 'ko'];

  Future<PackSummary> summary() async {
    // ゆとりーとライン 버스 구간은 이어짐 표시용이라 노선 수에 넣지 않는다 (DESIGN §8)
    final bus = await _hasTable('bus_section');
    final row = await _db.customSelect(
      'SELECT (SELECT count(*) FROM master.node_public) AS stations, '
      '(SELECT count(*) FROM master.line'
      '${bus ? ' WHERE id NOT IN (SELECT line_id FROM master.bus_section)' : ''}) AS lines',
    ).getSingle();
    return PackSummary(
      stations: row.read<int>('stations'),
      lines: row.read<int>('lines'),
    );
  }

  Future<NameBook> nameBook() async {
    final rows = await _db.customSelect(
      'SELECT entity_type, entity_id, lang, text FROM names.name '
      "WHERE entity_type IN ('line', 'route', 'operator') "
      // 지금 이름이 먼저다. 기간이 끝난 옛 이름(小本線·大阪市営地下鉄…)은 지금 이름이 없을 때만 쓴다 (감사 3회차 tohoku_2-007)
      "ORDER BY valid_to IS NOT NULL AND valid_to <> 'ongoing', valid_from IS NOT NULL",
    ).get();
    final byKind = <String, Map<String, Map<String, String>>>{};
    for (final row in rows) {
      final kind = byKind[row.read<String>('entity_type')] ??= {};
      final texts = kind[row.read<String>('entity_id')] ??= {};
      texts.putIfAbsent(row.read('lang'), () => row.read('text'));
    }
    Map<String, String> pick(String kind) => {
          for (final MapEntry(:key, :value) in (byKind[kind] ?? const {}).entries)
            key: _first(value) ?? key,
        };
    final changed = await _db.customSelect(
      "SELECT DISTINCT entity_id FROM names.name WHERE entity_type = 'line' AND line_id IS NULL "
      'AND (valid_from IS NOT NULL OR valid_to IS NOT NULL)',
    ).get();
    return NameBook(
      lines: pick('line'),
      routes: pick('route'),
      operators: pick('operator'),
      lineRows: await _nameRows('line', [for (final row in changed) row.read('entity_id')]),
      languages: languages,
    );
  }

  /// 가져오기가 쓰는 일본어 이름과 별칭. 자주 쓰지 않아 세션에 들고 있지 않는다.
  Future<ImportNames> importNames() async {
    final rows = await _db.customSelect(
      "SELECT entity_type, entity_id, text FROM names.name WHERE lang = 'ja' "
      "AND entity_type IN ('route', 'line', 'node', 'service', 'operator') "
      'UNION ALL SELECT entity_type, entity_id, text FROM names.alias '
      "WHERE entity_type IN ('route', 'line', 'node', 'service', 'operator')",
    ).get();
    final byKind = <String, Map<String, Set<String>>>{};
    for (final row in rows) {
      final kind = byKind[row.read<String>('entity_type')] ??= {};
      final text = row.read<String>('text');
      final keys = row.read<String>('entity_type') == 'node' ? importIndexKeys(text) : [importKey(text)];
      for (final key in keys) {
        (kind[key] ??= {}).add(row.read('entity_id'));
      }
    }
    for (final row in await _db.customSelect('SELECT id, export_name FROM master.node WHERE export_name IS NOT NULL').get()) {
      for (final key in importIndexKeys(row.read('export_name'))) {
        ((byKind['node'] ??= {})[key] ??= {}).add(row.read('id'));
      }
    }
    final routeStations = <String, Map<String, String>>{};
    // 계통 한정 이름(尼崎港線의 尼崎仮乗降場)도 그 계통에서 받는다
    if (await _hasNames('name_route')) {
      for (final row in await _db
          .customSelect("SELECT route_id, text, entity_id FROM names.name_route WHERE lang = 'ja' AND entity_type = 'node'")
          .get()) {
        for (final key in importIndexKeys(row.read('text'))) {
          (routeStations[row.read<String>('route_id')] ??= {})[key] = row.read('entity_id');
        }
      }
    }
    // 계통 한정 역 대응 표는 2026-11-24.5판부터 있다. 옛 판에는 없다
    if (await _hasNames('import_station')) {
      for (final row in await _db.customSelect('SELECT route_id, text, node_id FROM names.import_station').get()) {
        (routeStations[row.read<String>('route_id')] ??= {})[importKey(row.read('text'))] = row.read('node_id');
      }
    }
    return ImportNames(
      routes: byKind['route'] ?? const {},
      lines: byKind['line'] ?? const {},
      nodes: byKind['node'] ?? const {},
      services: byKind['service'] ?? const {},
      operators: byKind['operator'] ?? const {},
      routeStations: routeStations,
    );
  }

  /// 답(값)만 남긴다. 진행 중인 Future를 남기면 그 Future를 만든 쪽이 끝내 주지 않을 때 뒤의 물음이 모두 멈춘다.
  /// 답이 오기 전에 겹친 물음은 한 번 더 묻고, 실패한 물음은 남지 않는다.
  Future<bool> _probe(String key, Future<bool> Function() ask) async {
    final asked = _probes[_db] ??= {};
    return asked[key] ??= await ask();
  }

  Future<bool> _hasNames(String table) => _probe(
        'names.$table',
        () async =>
            await _db
                .customSelect("SELECT 1 FROM names.sqlite_master WHERE type = 'table' AND name = ?", variables: [Variable(table)])
                .getSingleOrNull() !=
            null,
      );

  /// 내보내기가 쓰는 일본어 공식명. `export_name`이 있으면 그것을 쓴다: 숨은 노드, 역 이전의 옛 역 (DESIGN §10.3).
  Future<ExportNames> exportNames() async {
    final rows = await _db.customSelect(
      'SELECT entity_type, entity_id, text, line_id, valid_from, valid_to FROM names.name '
      "WHERE lang = 'ja' AND entity_type IN ('node', 'line', 'operator')",
    ).get();
    final grouped = <String, Map<String, List<NameRow>>>{};
    for (final row in rows) {
      final kind = grouped[row.read<String>('entity_type')] ??= {};
      (kind[row.read<String>('entity_id')] ??= []).add(_nameRow(row));
    }
    Map<String, String> plain(String kind) => {
          for (final MapEntry(:key, :value) in (grouped[kind] ?? const {}).entries)
            key: pickName(value) ?? value.first.text,
        };
    final nodes = plain('node');
    final exported = <String>{};
    for (final row in await _db
        .customSelect('SELECT id, export_name FROM master.node WHERE export_name IS NOT NULL')
        .get()) {
      nodes[row.read('id')] = row.read('export_name');
      exported.add(row.read('id'));
    }
    // 대응표의 이름은 먼저 적힌 것을 쓴다
    final aliases = await _db.customSelect(
      'SELECT entity_type, entity_id, text FROM names.alias '
      "WHERE entity_type IN ('route', 'service', 'node') AND kind = 'noritsubushi' ORDER BY rowid",
    ).get();
    Map<String, List<String>> aliasOf(String type) {
      final out = <String, List<String>>{};
      for (final row in aliases) {
        if (row.read<String>('entity_type') == type) (out[row.read<String>('entity_id')] ??= []).add(row.read('text'));
      }
      return out;
    }

    // 일본어 표시 이름(広島電鉄本線)이 공식명(本線)과 다르면 공식명은 official 별칭에 있다. 내보내기는 공식명이다
    final lines = plain('line');
    for (final row in await _db
        .customSelect("SELECT entity_id, text FROM names.alias WHERE entity_type = 'line' AND kind = 'official' AND lang = 'ja'")
        .get()) {
      lines[row.read('entity_id')] = row.read('text');
    }
    // 노선 이름과 다른 이름(대응표의 梅田貨物線 (東海道本線))이 있으면 그것이 노리츠부시의 노선이다. 나머지는 우리 노선 이름으로 만든 별칭이다
    final lineOf = {
      for (final row in await _db.customSelect('SELECT id, line_id FROM master.route').get())
        row.read<String>('id'): row.read<String>('line_id'),
    };
    bool own(String text, String route) => text.split(' ').first == lines[lineOf[route]];
    final routeNames = {
      for (final MapEntry(:key, :value) in aliasOf('route').entries)
        key: [
          ...value.where((text) => !own(text, key)),
          ...value.where((text) => own(text, key) && text.contains('(')),
          ...value.where((text) => own(text, key) && !text.contains('(')),
        ],
    };
    final routeStations = <String, Map<String, String>>{};
    if (await _hasNames('import_station')) {
      for (final row in await _db.customSelect('SELECT route_id, text, node_id FROM names.import_station').get()) {
        (routeStations[row.read<String>('route_id')] ??= {})[row.read('node_id')] = row.read('text');
      }
    }
    return ExportNames(
      operators: plain('operator'),
      lines: lines,
      nodes: nodes,
      routes: {for (final MapEntry(:key, :value) in routeNames.entries) key: value.first},
      routeNames: routeNames,
      services: {for (final MapEntry(:key, :value) in aliasOf('service').entries) key: value.first},
      nodeRows: grouped['node'] ?? const {},
      nodeAliases: {
        for (final MapEntry(:key, :value) in aliasOf('node').entries)
          if (value.length == 1 && !exported.contains(key) && !value.single.contains(RegExp('[(（【／]'))) key: value.single,
      },
      routeStations: routeStations,
    );
  }

  String? _first(Map<String, String> texts) {
    for (final language in languages) {
      final text = texts[language];
      if (text != null) return text;
    }
    return null;
  }

  /// 위치 미확인 표식.
  Future<List<MapMarker>> mapMarkers() async {
    final rows = await _db.customSelect(
      'SELECT id, anchor_node, line_id, to_node, km, abolished, edges FROM master.map_marker',
    ).get();
    return [
      for (final row in rows)
        MapMarker(
          id: row.read('id'),
          anchorNode: row.read('anchor_node'),
          lineId: row.read('line_id'),
          toNode: row.read('to_node'),
          km: row.read<double>('km'),
          abolished: row.readNullable('abolished'),
          edges: (jsonDecode(row.read('edges')) as List<Object?>).cast<int>().toSet(),
        ),
    ];
  }

  /// 지도에 선이 하나도 없는 노선. 목록에서 `지도 미표시`로 알린다 (DESIGN §7.3).
  Future<Set<String>> unmappedLines() async {
    final rows = await _db.customSelect(
      'SELECT line_id FROM master.closed_section GROUP BY line_id HAVING max(map_visible) = 0 '
      "EXCEPT SELECT line_id FROM master.edge_attr WHERE valid_to = 'ongoing' "
      // 구간 하나만 선이 없고 나머지는 그려지는 노선은 지도에 있다
      "EXCEPT SELECT line_id FROM master.edge_attr WHERE edge_id IN (SELECT id FROM master.edge WHERE geometry_quality <> 'none')",
    ).get();
    return {for (final row in rows) row.read<String>('line_id')};
  }

  /// 역 → 환승역 배치의 ID(타일의 `sh`). 배치가 없는 역은 빠진다 (DESIGN §7.5)
  Future<Map<String, String>> stationHubs() async {
    final rows = await _db.customSelect('SELECT DISTINCT node_id, hub_id FROM master.station_platform').get();
    return {for (final row in rows) row.read<String>('node_id'): row.read<String>('hub_id')};
  }

  /// 역 좌표의 범위. 좌표가 없는 역은 뺀다.
  Future<({double south, double west, double north, double east})?> boundsOf(Iterable<String> nodes) async {
    final list = nodes.toSet().toList();
    if (list.isEmpty) return null;
    final marks = List.filled(list.length, '?').join(', ');
    final row = await _db.customSelect(
      'SELECT min(lat) AS s, min(lon) AS w, max(lat) AS n, max(lon) AS e '
      'FROM master.node_position WHERE node_id IN ($marks)',
      variables: [for (final id in list) Variable.withString(id)],
    ).getSingle();
    final south = row.readNullable<double>('s');
    if (south == null) return null;
    return (south: south, west: row.read<double>('w'), north: row.read<double>('n'), east: row.read<double>('e'));
  }

  /// 역 좌표. 좌표가 없는 역은 뺀다.
  Future<Map<String, (double, double)>> nodePositions(Iterable<String> nodes) async {
    final want = nodes.toSet();
    final rows = await _db.customSelect(
      'SELECT node_id, lat, lon FROM master.node_position WHERE lat IS NOT NULL',
    ).get();
    return {
      for (final row in rows)
        if (want.contains(row.read<String>('node_id')))
          row.read<String>('node_id'): (row.read<double>('lat'), row.read<double>('lon')),
    };
  }

  /// 역 묶음의 도도부현 번호. 한 묶음의 역은 모두 같은 도도부현이다.
  Future<Map<int, int>> groupPrefs(Iterable<int> groups) async {
    final want = groups.toSet();
    final rows = await _db.customSelect(
      'SELECT g.n AS n, node.pref AS pref FROM master.station_group g '
      'JOIN master.node ON node.group_id = g.id WHERE node.pref IS NOT NULL',
    ).get();
    return {
      for (final row in rows)
        if (want.contains(row.read<int>('n'))) row.read<int>('n'): row.read<int>('pref'),
    };
  }

  /// 운행 계통의 화면 이름.
  Future<Map<String, String>> serviceNames(Iterable<String> ids) async {
    final list = ids.toSet().toList();
    final grouped = await _nameRows('service', list);
    return {
      for (final id in list) id: _pick(grouped[id], languages) ?? id,
    };
  }

  /// 그날의 역 이름. [routeId]를 주면 그 계통 한정 이름(names.name_route, 尼崎港線의 尼崎仮乗降場)이
  /// 언어마다 노선 이름보다 먼저다.
  Future<Map<String, String>> nodeNames(
    Iterable<String> ids, {
    String? lineId,
    String? routeId,
    String? date,
    List<String>? languages,
  }) async {
    final list = ids.toSet().toList();
    final grouped = await _nameRows('node', list);
    final routed = routeId == null ? const <String, Map<String, List<NameRow>>>{} : await _routeNameRows(routeId, list);
    final langs = languages ?? this.languages;
    return {
      for (final id in list)
        id: langs
                .map((lang) =>
                    pickName(routed[id]?[lang] ?? const [], lineId: lineId, date: date) ??
                    pickName(grouped[id]?[lang] ?? const [], lineId: lineId, date: date))
                .nonNulls
                .firstOrNull ??
            id,
    };
  }

  /// 여러 물음의 역 이름을 한 문장으로 읽는다. 답은 물음 차례대로이고, 물음마다 [nodeNames]를 부른 것과 같다.
  /// CSV 가져오기가 행마다 이름을 따로 읽지 않게 한다 (9회차 앱 2차 점검 B08). 계통 한정 이름은 다루지 않는다.
  Future<List<Map<String, String>>> nodeNamesFor(List<({Iterable<String> ids, String? lineId, String? date})> asks) async {
    final all = {for (final ask in asks) ...ask.ids}.toList();
    final grouped = <String, Map<String, List<NameRow>>>{};
    // SQLite는 한 문장의 변수 수에 한도가 있다
    for (var start = 0; start < all.length; start += 500) {
      grouped.addAll(await _nameRows('node', all.sublist(start, start + 500 > all.length ? all.length : start + 500)));
    }
    return [
      for (final ask in asks)
        {
          for (final id in ask.ids.toSet())
            id: languages
                    .map((lang) => pickName(grouped[id]?[lang] ?? const [], lineId: ask.lineId, date: ask.date))
                    .nonNulls
                    .firstOrNull ??
                id,
        },
    ];
  }

  /// 그날 일본어 역 이름의 읽기(히라가나). [nodeNames]가 고르는 일본어 행의 읽기이고, 한자가 섞인 이름만 넣는다.
  /// 읽기 근거가 없는 역(아주 옛 폐역 등)은 빠진다. 일본어판 노선 일람이 이름 옆에 단다. 지도에는 달지 않는다.
  Future<Map<String, String>> nodeReadings(
    Iterable<String> ids, {
    String? lineId,
    String? routeId,
    String? date,
  }) async {
    final list = ids.toSet().toList();
    final grouped = await _nameRows('node', list);
    final routed = routeId == null ? const <String, Map<String, List<NameRow>>>{} : await _routeNameRows(routeId, list);
    final out = <String, String>{};
    for (final id in list) {
      final row = pickNameRow(routed[id]?['ja'] ?? const [], lineId: lineId, date: date) ??
          pickNameRow(grouped[id]?['ja'] ?? const [], lineId: lineId, date: date);
      final kana = row?.kana;
      // 위키 읽기의 낱말 사이 띄어쓰기(しま いそべ)는 표지처럼 붙여 적는다
      final reading = kana?.replaceAll(RegExp(r'[\s\u3000]'), '');
      if (row != null && reading != null && reading.isNotEmpty && needsReading(row.text)) out[id] = reading;
    }
    return out;
  }

  /// 열람 전용 역·노선의 일본어 읽기(히라가나). 한자 섞인 이름만, 근거가 있을 때만 (노드 nodeReadings와 같은 규칙)
  Future<Map<String, String>> archiveReadings(Iterable<String> ids) async {
    final list = ids.toSet().toList();
    final grouped = await _nameRows('archive', list);
    final out = <String, String>{};
    for (final id in list) {
      final row = pickNameRow(grouped[id]?['ja'] ?? const []);
      final reading = row?.kana?.replaceAll(RegExp(r'[\s\u3000]'), '');
      if (row != null && reading != null && reading.isNotEmpty && needsReading(row.text)) out[id] = reading;
    }
    return out;
  }

  /// 계통 한정 이름 행. 표가 없는 옛 판이면 비어 있다
  Future<Map<String, Map<String, List<NameRow>>>> _routeNameRows(String routeId, List<String> ids) async {
    if (ids.isEmpty || !await _hasNames('name_route')) return const {};
    final rows = await _db.customSelect(
      'SELECT entity_id, lang, text, kana, line_id, valid_from, valid_to FROM names.name_route '
      "WHERE entity_type = 'node' AND route_id = ? AND entity_id IN (${List.filled(ids.length, '?').join(',')})",
      variables: [Variable.withString(routeId), for (final id in ids) Variable.withString(id)],
    ).get();
    final grouped = <String, Map<String, List<NameRow>>>{};
    for (final row in rows) {
      final byLanguage = grouped[row.read<String>('entity_id')] ??= {};
      (byLanguage[row.read<String>('lang')] ??= []).add(_nameRow(row));
    }
    return grouped;
  }

  /// 그 노선에서 예전에만 仮乗降場·臨時駅이었던 역 → `kari`·`rinji`. 날짜 모름 화면의 작은 표식이다.
  /// 지금도 仮·臨인 역은 이름에 표시가 붙으므로 넣지 않는다 (사용자 결정 2026-11-07). 표가 없는 옛 판이면 비어 있다
  /// [routeId]를 주면 그 계통에서만 仮·臨이던 표식(names.stop_mark_route, 尼崎港線 尼崎)도 더한다.
  Future<Map<String, String>> pastTempMarks(Iterable<String> ids, String lineId, {String? routeId}) async {
    final list = ids.toSet().toList();
    if (list.isEmpty) return const {};
    if (!await _hasNames('stop_mark')) return const {};
    final marks = List.filled(list.length, '?').join(',');
    final routed = routeId != null && await _hasNames('stop_mark_route');
    final rows = await _db.customSelect(
      'SELECT node_id, kind, valid_from, valid_to FROM names.stop_mark '
      'WHERE line_id = ? AND node_id IN ($marks)'
      '${routed ? ' UNION ALL SELECT node_id, kind, valid_from, valid_to FROM names.stop_mark_route '
          'WHERE route_id = ? AND node_id IN ($marks)' : ''} ORDER BY valid_from',
      variables: [
        Variable.withString(lineId),
        for (final id in list) Variable.withString(id),
        if (routed) ...[Variable.withString(routeId), for (final id in list) Variable.withString(id)],
      ],
    ).get();
    final now = <String>{};
    final last = <String, String>{};
    for (final row in rows) {
      final node = row.read<String>('node_id');
      // 끝 없는 표식은 지금도 仮·臨이다. 옛 판은 NULL, 지금 판은 ongoing으로 적는다
      final to = row.readNullable<String>('valid_to');
      if (to == null || to == 'ongoing') now.add(node);
      last[node] = row.read<String>('kind');
    }
    return {for (final MapEntry(:key, :value) in last.entries) if (!now.contains(key)) key: value};
  }

  /// 기록 목록의 이름을 지금 판으로 바꾼다. 표기 정정이 옛 기록에도 보이고, 판에 없는 ID는
  /// 저장 당시 라벨로 남는다.
  Future<List<RideSummary>> currentNames(List<RideSummary> rides) async {
    final nodes = await _nameRows('node', {
      for (final ride in rides) ...[?ride.fromNode, ?ride.toNode],
    }.toList());
    final lines = await _nameRows('line', {
      for (final ride in rides) ?ride.lineId,
    }.toList());
    final services = await serviceNames([
      for (final ride in rides) ?ride.serviceId?.value,
    ]);
    return [
      for (final ride in rides)
        () {
          final raw = ride.shownDate;
          final date = ride.effectiveHi ?? (raw == null ? null : DateSpan.parse(raw).lo);
          String? node(String? id) =>
              _pick(nodes[id], languages, lineId: ride.lineId, date: date);
          return ride.named(
            line: _pick(lines[ride.lineId], languages, lineId: ride.lineId, date: date),
            from: node(ride.fromNode),
            to: node(ride.toNode),
            service: services[ride.serviceId?.value],
          );
        }(),
    ];
  }

  String? _pick(
    Map<String, List<NameRow>>? byLanguage,
    List<String> languages, {
    String? lineId,
    String? date,
  }) =>
      languages
          .map((lang) => pickName(byLanguage?[lang] ?? const [], lineId: lineId, date: date))
          .nonNulls
          .firstOrNull;

  Future<Map<String, Map<String, List<NameRow>>>> _nameRows(String type, List<String> ids) async {
    if (ids.isEmpty) return const {};
    final marks = List.filled(ids.length, '?').join(',');
    final rows = await _db.customSelect(
      'SELECT entity_id, lang, text, kana, line_id, valid_from, valid_to FROM names.name '
      'WHERE entity_type = ? AND entity_id IN ($marks)',
      variables: [Variable.withString(type), for (final id in ids) Variable.withString(id)],
    ).get();
    final grouped = <String, Map<String, List<NameRow>>>{};
    for (final row in rows) {
      final byLanguage = grouped[row.read<String>('entity_id')] ??= {};
      (byLanguage[row.read<String>('lang')] ??= []).add(_nameRow(row));
    }
    return grouped;
  }

  NameRow _nameRow(QueryRow row) => NameRow(
        text: row.read('text'),
        lineId: row.readNullable('line_id'),
        validFrom: row.readNullable('valid_from'),
        validTo: row.readNullable('valid_to'),
        kana: row.data.containsKey('kana') ? row.readNullable('kana') : null,
      );

  /// 한 글자 토큰 색인. 짧은 이름이 먼저고, 길이가 같으면 옛 이름으로만 맞은 것이 뒤다
  /// (上野로 찾으면 上野 역이 옛 이름 上野였던 手取温泉보다 먼저).
  Future<List<SearchHit>> search(String text, {int limit = 60}) async {
    final query = searchQuery(text);
    if (query == null) return const [];
    final rows = await _db.customSelect(
      'SELECT entity_type, entity_id, min(length(text)) AS size FROM names.search '
      'WHERE search MATCH ? GROUP BY 1, 2 ORDER BY size LIMIT ?',
      variables: [Variable.withString(query), Variable.withInt(limit)],
    ).get();
    final oldOnly = await _matchedOnlyByOldName(
      searchFoldedVariants(text),
      {for (final row in rows) row.read<String>('entity_id')},
    );
    final ranked = [
      for (final (i, row) in rows.indexed)
        (row.read<int>('size'), oldOnly.contains(row.read<String>('entity_id')) ? 1 : 0, i, row),
    ]..sort((a, b) => a.$1 != b.$1 ? a.$1 - b.$1 : (a.$2 != b.$2 ? a.$2 - b.$2 : a.$3 - b.$3));
    return [
      for (final (_, _, _, row) in ranked)
        SearchHit(kind: row.read('entity_type'), id: row.read('entity_id')),
    ];
  }

  /// 기간이 있는 이름으로만 검색어가 들어맞는 ID. 기간 없는 이름이나 별칭으로 맞으면 넣지 않는다
  Future<Set<String>> _matchedOnlyByOldName(List<String> folded, Set<String> ids) async {
    if (ids.isEmpty || folded.isEmpty) return const {};
    final rows = await _db.customSelect(
      'SELECT entity_id, text, kana, valid_from, valid_to FROM names.name '
      'WHERE entity_id IN (${List.filled(ids.length, '?').join(',')})',
      variables: [for (final id in ids) Variable.withString(id)],
    ).get();
    final current = <String>{};
    final old = <String>{};
    for (final row in rows) {
      final to = row.readNullable<String>('valid_to');
      final dated = row.readNullable<String>('valid_from') != null || (to != null && to != 'ongoing');
      final hit = [row.read<String>('text'), row.readNullable<String>('kana')]
          .any((x) => x != null && folded.any(foldSearchText(x).contains));
      if (hit) (dated ? old : current).add(row.read('entity_id'));
    }
    return old.difference(current);
  }

  Future<List<SelectorLink>> routeLinks(String routeId, {bool carryover = false}) async {
    // 승계 켬이면 국철 시대 구선로도 잇는다 (route_link_carryover, DESIGN §2.9 E). 이 표가 없는 옛 판이면 없다
    final extra = carryover && await _hasTable('route_link_carryover');
    const columns = 'seq, kind, side, flow, at_edge, other_line_id, other_route_id, other_node, '
        'next_stop_node, terminal_node, valid_from, valid_to';
    // 스위치백 직통 표식 기간(route_link_reverse). 표가 없는 옛 판이면 표식이 없다 (11회차 S3)
    final spans = <(int, String?, String?), List<ReverseSpan>>{};
    if (await _hasTable('route_link_reverse')) {
      final rows = await _db.customSelect(
        'SELECT seq, other_line_id, next_stop_node, valid_from, valid_to FROM master.route_link_reverse WHERE route_id = ?',
        variables: [Variable.withString(routeId)],
      ).get();
      for (final row in rows) {
        (spans[(row.read<int>('seq'), row.readNullable<String>('other_line_id'), row.readNullable<String>('next_stop_node'))] ??= [])
            .add(ReverseSpan(_lo(row.readNullable('valid_from')) ?? '0000-01-01', _hi(row.readNullable('valid_to')) ?? DateSpan.maxDate));
      }
    }
    final rows = await _db.customSelect(
      'SELECT $columns FROM master.route_link WHERE route_id = ?1'
      '${extra ? ' UNION ALL SELECT $columns FROM master.route_link_carryover WHERE route_id = ?1' : ''} '
      'ORDER BY seq',
      variables: [Variable.withString(routeId)],
    ).get();
    return [
      for (final row in rows)
        SelectorLink(
          seq: row.read('seq'),
          kind: row.read('kind'),
          otherLineId: row.readNullable('other_line_id'),
          otherRouteId: row.readNullable('other_route_id'),
          validFromLo: _lo(row.readNullable('valid_from')),
          validToHi: _hi(row.readNullable('valid_to')),
          validFromHi: _hi(row.readNullable('valid_from')),
          validToLo: _lo(row.readNullable('valid_to')),
          side: row.readNullable('side'),
          flow: row.readNullable('flow'),
          otherNode: row.readNullable('other_node'),
          nextStop: row.readNullable('next_stop_node'),
          terminal: row.readNullable('terminal_node'),
          midway: row.read<int>('at_edge') == 1,
          reverseSpans: row.read<String>('kind') != 'continue'
              ? const []
              : _overlapping(
                  spans[(row.read<int>('seq'), row.readNullable<String>('other_line_id'), row.readNullable<String>('next_stop_node'))],
                  _lo(row.readNullable('valid_from')) ?? '0000-01-01',
                  _hi(row.readNullable('valid_to')) ?? DateSpan.maxDate,
                ),
        ),
    ];
  }

  /// 이음 기간 [lo, hi)와 겹치는 표식 기간
  static List<ReverseSpan> _overlapping(List<ReverseSpan>? spans, String lo, String hi) => [
        for (final span in spans ?? const <ReverseSpan>[])
          if (span.lo.compareTo(hi) < 0 && lo.compareTo(span.hi) < 0) span,
      ];

  /// 임시 운행만 있는 계통 모두. 계통 칩의 「임시」 표시에 쓴다
  Future<Set<String>> tempRouteIds() async {
    if (!await _hasTable('route_temp_window')) return const {};
    final rows = await _db.customSelect('SELECT DISTINCT route_id FROM master.route_temp_window').get();
    return {for (final row in rows) row.read<String>('route_id')};
  }

  /// 임시 운행만 있는 계통(정식 여객 영업 없이 임시·단체 열차만 다님, 新金線)의 운행 토막 [from, to). 그 밖의 계통이면 비어 있다.
  /// 빌드가 계통 사건으로 정한다(토막이 모두 7일 이하, tools/compile.py route_temp_window). 표가 없는 옛 판이면 비어 있다
  Future<List<({String from, String to})>> tempWindows(String routeId) async {
    if (!await _hasTable('route_temp_window')) return const [];
    final rows = await _db.customSelect(
      'SELECT valid_from, valid_to FROM master.route_temp_window WHERE route_id = ? ORDER BY valid_from',
      variables: [Variable(routeId)],
    ).get();
    return [for (final row in rows) (from: row.read<String>('valid_from'), to: row.read<String>('valid_to'))];
  }

  /// 역을 옮기면서 이름까지 바뀐 옛 자리의 「~년 ~로 이전」 표시: 옛 자리 노드 → (새 역 이름, 옮긴 해).
  /// 옛 자리와 새 역의 일본어 이름이 「（旧）」를 빼고 같으면 「(구)」 표시로 관계가 보여 넣지 않는다(新潟（旧）).
  /// 이름이 달라 다른 역처럼 보일 때만이다(東八王子 → 1963 京王八王子, 사용자 결정 2026-11-18). 표가 없는 옛 판이면 비어 있다
  Future<Map<String, ({String name, String year})>> movedNotes(Iterable<String> ids, {String? lineId, String? date}) async {
    final list = ids.toSet().toList();
    if (list.isEmpty || !await _hasTable('node_move')) return const {};
    final rows = await _db.customSelect(
      'SELECT old_node, new_node, moved_on FROM master.node_move WHERE old_node IN (${List.filled(list.length, '?').join(',')})',
      variables: [for (final id in list) Variable.withString(id)],
    ).get();
    final moves = {for (final r in rows) r.read<String>('old_node'): (node: r.read<String>('new_node'), day: r.read<String>('moved_on'))};
    if (moves.isEmpty) return const {};
    final oldJa = await nodeNames(moves.keys, lineId: lineId, date: date, languages: const ['ja']);
    final newJa = await nodeNames(moves.values.map((m) => m.node), languages: const ['ja']);
    final newName = await nodeNames(moves.values.map((m) => m.node));
    String core(String s) => s.replaceAll(RegExp(r'\s*[（(](旧|구)[)）]\s*$'), '').trim();
    return {
      for (final MapEntry(key: old, value: m) in moves.entries)
        if (oldJa[old] case final o?)
          if (newJa[m.node] case final n? when core(o) != core(n) && m.day.length >= 4)
            old: (name: newName[m.node] ?? n, year: m.day.substring(0, 4)),
    };
  }

  Future<bool> _hasTable(String name) => _probe(
        'master.$name',
        () async => (await _db.customSelect(
          "SELECT 1 FROM master.sqlite_master WHERE type = 'table' AND name = ?",
          variables: [Variable.withString(name)],
        ).get())
            .isNotEmpty,
      );

  /// 승계 켬일 때 그 계통에서 정차역으로 보이는 국철 시대 폐역. 계통 순번 → 정차 기간 (DESIGN §2.9 E)
  Future<Map<int, NetPeriod>> carryoverStops(String routeId) async {
    if (!await _hasTable('route_stop_carryover')) return const {};
    final rows = await _db.customSelect(
      'SELECT seq, valid_from_lo, valid_from_hi, valid_to_lo, valid_to_hi FROM master.route_stop_carryover WHERE route_id = ?',
      variables: [Variable.withString(routeId)],
    ).get();
    return {
      for (final row in rows)
        row.read<int>('seq'): NetPeriod(
          fromLo: row.readNullable('valid_from_lo'),
          fromHi: row.readNullable('valid_from_hi'),
          toLo: row.readNullable('valid_to_lo'),
          toHi: row.readNullable('valid_to_hi'),
        ),
    };
  }

  /// 그 계통의 병주 토막 (DESIGN §8.1). 이 표가 없는 옛 판이면 없다.
  Future<List<ParallelRun>> routeParallels(String routeId) async {
    if (!await _hasTable('route_parallel')) return const [];
    // 옛 팩에는 same_licence 칸이 없다 (2026-11-30)
    final hasSame = await _hasColumn('route_parallel', 'same_licence');
    final rows = await _db.customSelect(
      'SELECT other_line_id, other_route_id, from_seq, to_seq, stop_seqs, in_next_stop, in_terminal, '
      'out_next_stop, out_terminal, valid_from_lo, valid_to_hi${hasSame ? ', same_licence' : ''} '
      'FROM master.route_parallel WHERE route_id = ? ORDER BY from_seq',
      variables: [Variable.withString(routeId)],
    ).get();
    return [
      for (final row in rows)
        ParallelRun(
          otherLineId: row.read('other_line_id'),
          otherRouteId: row.readNullable('other_route_id'),
          fromSeq: row.read('from_seq'),
          toSeq: row.read('to_seq'),
          stopSeqs: {for (final seq in jsonDecode(row.read<String>('stop_seqs')) as List) seq as int},
          inNext: row.readNullable('in_next_stop'),
          inTerminal: row.readNullable('in_terminal'),
          outNext: row.readNullable('out_next_stop'),
          outTerminal: row.readNullable('out_terminal'),
          validFromLo: row.readNullable('valid_from_lo'),
          validToHi: row.readNullable('valid_to_hi'),
          same: hasSame && row.read<int>('same_licence') == 1,
        ),
    ];
  }

  /// 그 계통의 열람 전용 역. 계통 순번(seq)이 있는 행이 먼저 그 순서로, 나머지(옛 팩)는 넣은 순서(rowid)다.
  Future<List<ArchiveStop>> archiveStops(String routeId) async {
    // 옛 팩에는 node_id 칸이 없다 (열람 전용 역 ↔ 기존 노드 잇기, 5회차 2026-11-26)
    final hasNode = await _hasColumn('archive_stop', 'node_id');
    final rows = await _db.customSelect(
      'SELECT id, after_id, before_id, closed, km, seq${hasNode ? ', node_id' : ''} FROM master.archive_stop WHERE route_id = ? '
      'ORDER BY seq IS NULL, seq, rowid',
      variables: [Variable.withString(routeId)],
    ).get();
    return [
      for (final row in rows)
        ArchiveStop(
          id: row.read('id'),
          afterNode: row.readNullable('after_id'),
          beforeNode: row.readNullable('before_id'),
          closedYear: _year(row.readNullable('closed')),
          km: row.readNullable('km'),
          seq: row.readNullable('seq'),
          node: hasNode ? row.readNullable('node_id') : null,
        ),
    ];
  }

  /// 기존 노드와 이은 열람 전용 역 가운데 그 계통과 운행 기간이 겹친 것(archive_node_link, 5회차 2026-11-26).
  /// 노드 줄에 열람 전용 노선 환승처럼 단다. 겹치지 않은 계승은 환승이 아니라 넣지 않는다. 표가 없는 옛 팩이면 없다.
  /// id는 「link:열람 전용 역 ID」라 열람 전용 역 줄 이름과 섞이지 않는다
  Future<List<ArchiveBranch>> archiveTransfers(Iterable<String> nodes, Iterable<String> routes) async {
    final list = nodes.toSet().toList(), routeList = routes.toSet().toList();
    if (list.isEmpty || routeList.isEmpty || !await _hasTable('archive_node_link')) return const [];
    final rows = await _db.customSelect(
      'SELECT DISTINCT l.archive_id, l.node_id, s.closed FROM master.archive_node_link l '
      'JOIN master.archive_stop s ON s.id = l.archive_id '
      'WHERE l.node_id IN (${List.filled(list.length, '?').join(',')}) AND l.route_id IN (${List.filled(routeList.length, '?').join(',')})',
      variables: [for (final id in list) Variable.withString(id), for (final id in routeList) Variable.withString(id)],
    ).get();
    return [
      for (final row in rows)
        ArchiveBranch(id: 'link:${row.read<String>('archive_id')}', atNode: row.read('node_id'), closedYear: _year(row.readNullable('closed'))),
    ];
  }

  /// 「link:열람 전용 역 ID」 줄 이름: 그 열람 전용 역이 놓인 노선 이름과 역 이름(伊勢線 徳和)
  Future<Map<String, String>> archiveLinkLabels(Iterable<String> linkIds) async {
    final ids = [for (final x in linkIds) if (x.startsWith('link:')) x.substring(5)];
    if (ids.isEmpty) return const {};
    final rows = await _db.customSelect(
      'SELECT id, line_id FROM master.archive_stop WHERE id IN (${List.filled(ids.length, '?').join(',')})',
      variables: [for (final id in ids) Variable.withString(id)],
    ).get();
    final lineOf = {for (final row in rows) row.read<String>('id'): row.readNullable<String>('line_id')};
    final stopNames = await archiveNames(ids);
    final lineIds = [for (final l in lineOf.values) ?l];
    final lineRows = await _nameRows('line', lineIds);
    return {
      for (final id in ids)
        'link:$id': [if (lineOf[id] != null) _pick(lineRows[lineOf[id]], languages), stopNames[id]].whereType<String>().join(' '),
    };
  }

  Future<bool> _hasColumn(String table, String column) => _probe(
        'master.$table.$column',
        () async => (await _db.customSelect(
          "SELECT 1 FROM pragma_table_info(?, 'master') WHERE name = ?",
          variables: [Variable.withString(table), Variable.withString(column)],
        ).get())
            .isNotEmpty,
      );

  /// 그 역들에서 갈라지던 열람 전용 노선.
  /// [routes]를 주면 그 계통들에서 갈라지던 것만 고른다(archive_branch: 그 역에 함께 있던 재래선 계통).
  /// 西武大宮線(~1940)이 東北新幹線(1982~) 화면에 붙지 않게 한다 (5회차 화면 대조 2026-11-25)
  Future<List<ArchiveBranch>> archiveBranches(Iterable<String> nodes, {Iterable<String>? routes}) async {
    final list = nodes.toSet().toList();
    if (list.isEmpty) return const [];
    final marks = List.filled(list.length, '?').join(',');
    final routeList = routes?.toSet().toList();
    if (routeList != null && routeList.isEmpty) return const [];
    final routeMarks = routeList == null ? '' : List.filled(routeList.length, '?').join(',');
    final rows = await _db.customSelect(
      routeList == null
          ? 'SELECT id, at_node, closed FROM master.archive_line WHERE at_node IN ($marks)'
          : 'SELECT id, at_node, closed FROM master.archive_line WHERE at_node IN ($marks) AND id IN '
              '(SELECT archive_line_id FROM master.archive_branch WHERE route_id IN ($routeMarks))',
      variables: [
        for (final id in list) Variable.withString(id),
        for (final id in routeList ?? const <String>[]) Variable.withString(id),
      ],
    ).get();
    return [
      for (final row in rows)
        ArchiveBranch(
          id: row.read('id'),
          atNode: row.read('at_node'),
          closedYear: _year(row.readNullable('closed')),
        ),
    ];
  }

  /// 열람 전용 항목이 놓인 자리. 역이면 그 계통과 앞 역, 노선이면 갈라지는 역이다.
  Future<Map<String, ArchivePlace>> archivePlaces(Iterable<String> ids) async {
    final list = ids.toSet().toList();
    if (list.isEmpty) return const {};
    final marks = List.filled(list.length, '?').join(',');
    final out = <String, ArchivePlace>{};
    final stops = await _db.customSelect(
      'SELECT id, route_id, after_id, before_id FROM master.archive_stop WHERE id IN ($marks)',
      variables: [for (final id in list) Variable.withString(id)],
    ).get();
    for (final row in stops) {
      out[row.read<String>('id')] = ArchivePlace(
        routeId: row.readNullable<String>('route_id'),
        node: row.readNullable<String>('after_id') ?? row.readNullable<String>('before_id'),
      );
    }
    final lines = await _db.customSelect(
      'SELECT id, at_node FROM master.archive_line WHERE id IN ($marks)',
      variables: [for (final id in list) Variable.withString(id)],
    ).get();
    for (final row in lines) {
      out[row.read<String>('id')] = ArchivePlace(node: row.readNullable<String>('at_node'));
    }
    return out;
  }

  /// 열람 전용 항목의 이름. [languages]를 주면 그 언어 순서로 고른다(감사 렌더는 일본어판과 같은 `['ja']`, 10회차 G1 chubu_2-011)
  Future<Map<String, String>> archiveNames(Iterable<String> ids, {List<String>? languages}) async {
    final list = ids.toSet().toList();
    final grouped = await _nameRows('archive', list);
    return {for (final id in list) id: _pick(grouped[id], languages ?? this.languages) ?? id};
  }

  String _year(String? raw) {
    if (raw == null) return '?';
    final span = DateSpan.parse(raw);
    return yearLabel(span.lo, span.hi);
  }

  String? _lo(String? raw) => raw == null ? null : DateSpan.parse(raw).lo;
  String? _hi(String? raw) => raw == null ? null : DateSpan.parse(raw).hi;
}
