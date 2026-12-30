import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:noriori_core/noriori_core.dart';

import '../db/user_db.dart';
import '../records/record_summaries.dart';
import 'network_reader.dart' show byPeriodOrder, inChunks, periodColumns, periodOfRow, sqlMarks;
import 'pack_export_names.dart';
import 'pack_meta.dart';

/// 팩의 규모. 판이 붙었는지 화면과 시험에서 확인하는 값이다.
final class PackSummary {
  const PackSummary({required this.stations, required this.lines});

  final int stations;
  final int lines;
}

/// 열람 전용 항목의 자리 (검색에서 그 노선 화면으로 갈 때).
final class ArchivePlace {
  const ArchivePlace({this.routeId, this.node, this.openYear, this.closeYear});

  final String? routeId;
  final String? node;

  /// 연 해와 없어진 해. 해를 하나로 말할 수 없으면 null이다.
  final String? openYear;
  final String? closeYear;
}

/// 검색어가 맞은 이름의 종류.
enum SearchMatchKind {
  /// 지금 이름이나 그 읽기(다른 언어 이름 포함).
  current,

  /// 끝난 옛 이름으로만 맞았다.
  old,

  /// 별칭(통칭 ゆいレール 등)으로만 맞았다.
  alias,
}

/// 검색 결과 하나.
final class SearchHit {
  const SearchHit({
    required this.kind,
    required this.id,
    this.match = SearchMatchKind.current,
    this.matchedText,
    this.matchedLines = const {},
    this.names = const {},
    this.floor = defaultFloorDate,
    this.languages = PackReader.koreanFirst,
    this.section,
  });

  /// `line`, `node`, `service`, `archive`, `named_train`.
  final String kind;
  final String id;

  /// 맞은 이름의 종류.
  final SearchMatchKind match;

  /// 화면 이름과 다른 이름으로 맞았을 때 그 이름(앱 언어를 먼저 고른다): 옛 이름, 별칭, 지금 노선 한정 이름.
  /// 지금 이름이나 그 읽기로 맞았으면 null이다.
  final String? matchedText;

  /// 지금 노선 한정 이름으로만 맞았을 때 그 노선들(新宿의 新線新宿 → 京王線·都営新宿線).
  final Set<String> matchedLines;

  /// 노선 한 구간의 애칭(구간 찾는 말)으로만 맞은 노선이면 그 구간의 두 끝 역. 화면은 부제에 이 구간을 적는다.
  /// 애칭은 화면에 보이지 않으므로 [matchedText]가 늘 null이다 (DESIGN §2.7 「운행 계통」)
  final ({String from, String to})? section;

  /// 옛 이름으로만 맞았는가.
  bool get matchedOld => match == SearchMatchKind.old;

  /// 찾을 때 이미 읽은 언어별 이름 행(`names.name`, 기간 차례). 화면이 이름을 다시 읽지 않고 [name]으로 고른다.
  final Map<String, List<NameRow>> names;

  /// 팩의 기준일과 찾을 때의 언어 차례. [name]이 [PackReader.nodeNames]·[PackReader.serviceNames]와 같은 이름을 고르게 한다.
  final String floor;
  final List<String> languages;

  /// 날짜 모름 화면의 이름. [lineId]를 주면 그 노선 한정 이름이 먼저다([PackReader.nodeNamesFor]와 같다). 이름 행이 없으면 null이다
  String? name({String? lineId}) =>
      languages.map((lang) => pickName(names[lang] ?? const [], lineId: lineId, floor: floor)).nonNulls.firstOrNull;
}

/// 구간 찾는 말의 대상 하나: 노선 한 구간과 그 구간의 애칭들(모든 언어·표기). 애칭은 찾기에만 쓰고 화면에 보이지 않는다.
typedef LineSection = ({String lineId, String from, String to, Set<String> nodes, List<String> texts});

/// 판이 바뀌지 않는 세션 동안 메모리에 두는 이름. 역 이름은 필요할 때 읽는다.
final class NameBook {
  const NameBook({
    required this.lines,
    required this.routes,
    required this.operators,
    this.lineRows = const {},
    this.members = const [],
    this.languages = const [],
    this.floor = defaultFloorDate,
  });

  final Map<String, String> lines;
  final Map<String, String> routes;
  final Map<String, String> operators;

  /// 이름이 바뀐 노선의 언어별 이름 행(기간 포함).
  final Map<String, Map<String, List<NameRow>>> lineRows;

  /// 노선 전체가 다른 노선에 속했던 기간(`line_period` kind=member, 구간 노드 없음). 그 기간에는 이 노선 이름이 없었다
  /// (駅前線 1969~2006 = 桟橋線, 赤羽線 ~1972 = 山手線, DESIGN §8.3 노선 소속).
  final List<({String line, String memberOf, NetPeriod period})> members;
  final List<String> languages;

  /// 팩의 기준일. 옛 이름의 끝이 정해진 범위인지 가릴 때 쓴다 ([nameEndDay]).
  final String floor;

  /// 그날의 노선 이름(桜島線 ~1961-04-25 西成線, 東京メトロ銀座線 ~2004-04-01 営団銀座線). 날짜 모름이면 지금 이름이다.
  /// 역 이름과 같은 방식으로 고른다 (DESIGN §17 「DB 재설계」)
  ///
  /// 노선 전체가 다른 노선에 속했던 날은 지금 이름이 아니라 그때 속한 노선의 그날 이름이다(駅前線 1980 → 土佐電気鉄道桟橋線,
  /// 10-2회차 D2). 이름 표에 빌린 이름을 넣지 않는다: 검색·검사가 그 이름을 이 노선 것으로 잡는다
  NameBook on(String? day) {
    if (day == null || (lineRows.isEmpty && members.isEmpty)) return this;
    final then = {
      ...lines,
      for (final MapEntry(key: id, value: rows) in lineRows.entries)
        id: ?languages.map((lang) => pickName(rows[lang] ?? const [], date: day, floor: floor)).nonNulls.firstOrNull,
    };
    final out = {...then};
    for (final m in members) {
      if (!nameOnDay(day, m.period, floor: floor)) continue;
      if (then[m.memberOf] case final name?) out[m.line] = name;
    }
    return NameBook(
      lines: out,
      routes: routes,
      operators: operators,
      floor: floor,
    );
  }
}

/// [PackReader.legLabels]의 물음 하나. [id]는 구간의 노선, [shown]은 화면 노선([legLineOf])이다.
final class LegAsk {
  const LegAsk({required this.id, required this.shown, this.routeId, required this.from, required this.to, this.day});

  final String id;
  final String shown;
  final String? routeId;
  final String from;
  final String to;

  /// 이 구간만 다른 날 이름으로 고를 때 그 날. 없으면 [PackReader.legLabels]의 날이다.
  final String? day;

  @override
  bool operator ==(Object other) =>
      other is LegAsk &&
      other.id == id &&
      other.shown == shown &&
      other.routeId == routeId &&
      other.from == from &&
      other.to == to &&
      other.day == day;

  @override
  int get hashCode => Object.hash(id, shown, routeId, from, to, day);
}

/// DB마다 언어 차례별 이름 책. 세션 안에서 팩은 바뀌지 않는다(판을 바꾸면 DB가 다시 열림).
final _books = Expando<Map<String, NameBook>>('name books');

/// DB마다 노선 색·노선 기호 표. 팩을 붙인 뒤 처음 물을 때 한 번 읽는다.
final _marks = Expando<RouteMarks>('route marks');

/// 데이터 팩을 읽는 쿼리. 앱 코드는 `node`가 아니라 `node_public`을 읽는다
/// (숨은 노드의 내보내기 이름만 `pack_export_names.dart`가 `node`에서 읽는다. tools/check_boundaries.py가 본다).
///
/// 표와 열은 팩 계약대로 있다고 보고 읽는다. 있는지 묻지 않는다 ([checkPackContract]).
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
    final row = await _db.customSelect(
      'SELECT (SELECT count(*) FROM master.node_public) AS stations, '
      '(SELECT count(*) FROM master.line WHERE id NOT IN (SELECT line_id FROM master.bus_section)) AS lines',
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
      // 지금 이름이 먼저다: 끝나지 않은 행, 그 가운데 기본 행(시작 원문 없음). 기간이 끝난 옛 이름(小本線·大阪市営地下鉄…)은
      // 지금 이름이 없을 때만 쓴다 (감사 3회차 tohoku_2-007). 같은 급에서는 팩에 든 차례다
      "ORDER BY valid_to_hi < '${DateSpan.maxDate}', valid_from IS NOT NULL, rowid",
    ).get();
    final byKind = <String, Map<String, Map<String, String>>>{};
    for (final row in rows) {
      final kind = byKind[row.read<String>('entity_type')] ??= {};
      final texts = kind[row.read<String>('entity_id')] ??= {};
      texts.putIfAbsent(row.read('lang'), () => row.read('text'));
    }
    Map<String, String> pick(String kind) => {
          for (final MapEntry(:key, :value) in (byKind[kind] ?? const {}).entries)
            key: ?_first(value),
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
      members: [
        for (final row in await _db.customSelect(
          'SELECT line_id, member_line_id, $periodColumns FROM master.line_period '
          "WHERE kind = 'member' AND member_line_id IS NOT NULL AND member_line_id != '' "
          "AND ifnull(from_node, '') = '' AND ifnull(to_node, '') = ''",
        ).get())
          (line: row.read<String>('line_id'), memberOf: row.read<String>('member_line_id'), period: periodOfRow(row)),
      ],
      languages: languages,
      floor: (await PackMeta.of(_db)).floorDate,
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
    // 구간 찾는 말(愛ある伊予灘線)은 그 구간의 법적 노선으로 받는다. 노선 여럿에 걸치면 모두 후보다
    for (final row in await _db
        .customSelect('SELECT a.text, s.line_id FROM names.alias a JOIN master.alias_section s ON s.id = a.entity_id '
            "WHERE a.entity_type = 'alias_section' ORDER BY s.id, s.seq")
        .get()) {
      ((byKind['line'] ??= {})[importKey(row.read('text'))] ??= {}).add(row.read('line_id'));
    }
    for (final MapEntry(key: id, value: name) in (await nodeExportNames(_db)).entries) {
      for (final key in importIndexKeys(name)) {
        ((byKind['node'] ??= {})[key] ??= {}).add(id);
      }
    }
    final routeStations = <String, Map<String, String>>{};
    // 계통 한정 이름(尼崎港線의 尼崎仮乗降場)도 그 계통에서 받는다. 같은 글자의 이름이 둘이면 뒤 기간의 것이다
    for (final row in await _db
        .customSelect("SELECT route_id, text, entity_id FROM names.name_route WHERE lang = 'ja' AND entity_type = 'node' $byPeriodOrder")
        .get()) {
      for (final key in importIndexKeys(row.read('text'))) {
        (routeStations[row.read<String>('route_id')] ??= {})[key] = row.read('entity_id');
      }
    }
    // 계통 한정 역 대응 표
    for (final row in await _db.customSelect('SELECT route_id, text, node_id FROM names.import_station').get()) {
      (routeStations[row.read<String>('route_id')] ??= {})[importKey(row.read('text'))] = row.read('node_id');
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

  /// 이름 행의 열. 기본 행(「지금 이름」)은 시작 원문이 없고 끝이 없는 행이다.
  static const _nameColumns = 'text, kana, line_id, $periodColumns, '
      "(valid_from IS NULL AND (valid_to IS NULL OR valid_to = 'ongoing')) AS base";

  Future<String> _floor() async => (await PackMeta.of(_db)).floorDate;

  /// 내보내기가 쓰는 일본어 공식명. `export_name`이 있으면 그것을 쓴다: 숨은 노드, 역 이전의 옛 역 (DESIGN §10.3).
  Future<ExportNames> exportNames() async {
    final floor = await _floor();
    final rows = await _db.customSelect(
      'SELECT entity_type, entity_id, $_nameColumns FROM names.name '
      "WHERE lang = 'ja' AND entity_type IN ('node', 'line', 'operator') $byPeriodOrder",
    ).get();
    final grouped = <String, Map<String, List<NameRow>>>{};
    for (final row in rows) {
      final kind = grouped[row.read<String>('entity_type')] ??= {};
      (kind[row.read<String>('entity_id')] ??= []).add(_nameRow(row));
    }
    // 지금 이름(기본 행). 기본 행이 없는 대상은 가장 뒤 기간의 이름이다
    Map<String, String> plain(String kind) => {
          for (final MapEntry(:key, :value) in (grouped[kind] ?? const {}).entries)
            key: pickName(value, floor: floor) ?? value.last.text,
        };
    final nodes = plain('node');
    final exportNames = await nodeExportNames(_db);
    nodes.addAll(exportNames);
    final exported = exportNames.keys.toSet();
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
    for (final row in await _db.customSelect('SELECT route_id, text, node_id FROM names.import_station').get()) {
      (routeStations[row.read<String>('route_id')] ??= {})[row.read('node_id')] = row.read('text');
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
    final marks = sqlMarks(list.length);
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
    final out = <String, (double, double)>{};
    for (final part in inChunks(nodes)) {
      final rows = await _db.customSelect(
        'SELECT node_id, lat, lon FROM master.node_position WHERE lat IS NOT NULL AND node_id IN (${sqlMarks(part.length)})',
        variables: [for (final id in part) Variable.withString(id)],
      ).get();
      for (final row in rows) {
        out[row.read('node_id')] = (row.read('lat'), row.read('lon'));
      }
    }
    return out;
  }

  /// 역 묶음의 도도부현 번호. 한 묶음의 역은 모두 같은 도도부현이다.
  Future<Map<int, int>> groupPrefs(Iterable<int> groups) async {
    final out = <int, int>{};
    for (final part in inChunks(groups)) {
      final rows = await _db.customSelect(
        'SELECT g.n AS n, node.pref AS pref FROM master.station_group g '
        'JOIN master.node_public node ON node.group_id = g.id WHERE node.pref IS NOT NULL AND g.n IN (${sqlMarks(part.length)})',
        variables: [for (final n in part) Variable.withInt(n)],
      ).get();
      for (final row in rows) {
        out[row.read('n')] = row.read('pref');
      }
    }
    return out;
  }

  /// 노선 기호·기호 꼴·기호 그림과 노선 색 (팩 `line_mark`·`service_mark`·`emblem`과 `line_hue`·`service_hue`·`line_own_hue`). 표들을 한 번 읽어 DB마다 들고 있다.
  /// 구간 열이 NULL이면 노선(계통) 전체 행이다. 구간 행이 가리키는 계통의 노드 순번도 함께 읽어 [RouteMarks.lineOver]·[RouteMarks.serviceOver]가 칸 단위로 고른다.
  Future<RouteMarks> routeMarks() async => _marks[_db] ??= await _readMarks();

  Future<RouteMarks> _readMarks() async {
    final emblems = {
      for (final row in await _db.customSelect('SELECT id, show, official, vector, combine_vector, aspect, circle, rim, clear, min_dp FROM master.emblem').get())
        row.read<String>('id'): LineEmblem(
          id: row.read('id'),
          show: EmblemShow.parse(row.read('show')),
          official: row.read('official'),
          vector: row.read('vector'),
          combineVector: row.read('combine_vector'),
          aspect: row.read('aspect'),
          circle: switch (row.read<String?>('circle')?.split(',').map(double.parse).toList()) {
            [final x, final y, final radius] => (x: x, y: y, radius: radius),
            _ => null,
          },
          rim: row.read('rim'),
          clear: row.read('clear'),
          minSize: row.read('min_dp'),
        ),
    };
    Future<List<RouteMark>> read(String table, String owner, {String wide = '0', String badge = '0'}) async => [
          for (final row in await _db
              .customSelect('SELECT $owner AS owner, route_id, from_node, to_node, $periodColumns, code, shape, emblem, $wide AS wide, $badge AS badge '
                  'FROM master.$table $byPeriodOrder')
              .get())
            RouteMark(
              owner: row.read('owner'),
              routeId: row.read('route_id'),
              fromNode: row.read('from_node'),
              toNode: row.read('to_node'),
              period: periodOfRow(row),
              code: row.read('code'),
              shape: row.read('shape'),
              emblem: emblems[row.read<String?>('emblem')],
              wide: row.read<int>('wide') == 1,
              badge: row.read<int>('badge') == 1,
            ),
        ];
    final lines = await read('line_mark', 'line_id', badge: 'badge');
    final services = await read('service_mark', 'service_id', wide: 'wide');
    int? color(QueryRow row) => switch (row.read<String?>('hex')) {
          final hex? => int.parse(hex, radix: 16),
          null => null,
        };
    final hues = [
      for (final row in await _db
          .customSelect('SELECT line_id, route_id, from_node, to_node, $periodColumns, hex FROM master.line_hue $byPeriodOrder')
          .get())
        LineHue(
          lineId: row.read('line_id'),
          routeId: row.read('route_id'),
          from: row.read('from_node'),
          to: row.read('to_node'),
          period: periodOfRow(row),
          color: color(row),
        ),
    ];
    Future<List<OwnHue>> own(String table, String owner) async => [
          for (final row in await _db.customSelect('SELECT $owner AS owner, $periodColumns, hex FROM master.$table $byPeriodOrder').get())
            OwnHue(row.read('owner'), color(row)!, period: periodOfRow(row)),
        ];
    final serviceHues = await own('service_hue', 'service_id');
    final wholeHues = await own('line_own_hue', 'line_id');
    // 노선 색은 거의 모든 계통에 있다
    final seqs = <String, Map<String, List<int>>>{};
    for (final row in await _db.customSelect('SELECT DISTINCT route_id, seq, node_id FROM master.route_stop ORDER BY route_id, seq').get()) {
      ((seqs[row.read<String>('route_id')] ??= {})[row.read<String>('node_id')] ??= []).add(row.read<int>('seq'));
    }
    return RouteMarks(
      lines: lines,
      services: services,
      seqs: seqs,
      hues: LineHues(lines: hues, services: serviceHues, wholes: wholeHues, seqs: seqs),
    );
  }

  /// 운행 계통의 화면 이름. 이름이 없는 ID는 답에 없다(이 읽기의 이름표가 모두 그렇다): 이름 대신 ID를 주지 않는다. 판에서 뺀 계통(京阪本線・鴨東線)의 옛 기록에 그대로 보이기 때문이다.
  Future<Map<String, String>> serviceNames(Iterable<String> ids) async {
    final list = ids.toSet().toList();
    final grouped = await _nameRows('service', list);
    final floor = await _floor();
    return {
      for (final id in list) id: ?_pick(grouped[id], languages, floor: floor),
    };
  }

  /// 애칭 열차의 화면 이름 (DESIGN §2.13). 은퇴한 ID는 읽을 때만 옮겨 찾고, 답의 열쇠는 물은 ID 그대로다. 이 판에 없는 ID는 답에 없다.
  /// 별칭·브랜드 이름까지 든 모든 글은 [nameTexts]의 `named_train`이다.
  Future<Map<String, String>> namedTrainNames(Iterable<String> ids) async {
    final list = ids.toSet().toList();
    if (list.isEmpty) return const {};
    final now = {for (final id in list) id: id};
    for (final row in await _db.customSelect(
      'WITH RECURSIVE moved(old, id, hop) AS ('
      "SELECT old_id, new_id, 0 FROM master.id_redirect WHERE mode = 'redirect' AND old_id IN (${sqlMarks(list.length)}) "
      "UNION ALL SELECT m.old, r.new_id, m.hop + 1 FROM moved m JOIN master.id_redirect r ON r.old_id = m.id AND r.mode = 'redirect' WHERE m.hop < $_chainHops) "
      'SELECT old, id FROM moved ORDER BY hop',
      variables: [for (final id in list) Variable.withString(id)],
    ).get()) {
      now[row.read('old')] = row.read('id');
    }
    final grouped = await _nameRows('named_train', now.values.toSet().toList());
    final floor = await _floor();
    return {for (final MapEntry(key: asked, value: id) in now.entries) asked: ?_pick(grouped[id], languages, floor: floor)};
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
    final floor = await _floor();
    return {
      for (final id in list)
        id: ?_pick(grouped[id], langs, routed: routed[id], lineId: lineId, date: date, floor: floor),
    };
  }

  /// 역의 이름 행 전부(언어마다 기간 차례). 역 상세의 연혁이 이름이 바뀐 날을 찾는다.
  Future<Map<String, Map<String, List<NameRow>>>> nodeNameRows(Iterable<String> ids) => _nameRows('node', ids.toSet().toList());

  /// 구간들의 그날 이름표 (DESIGN §6.1). 노선은 그날 이름 책의 화면 노선([LegAsk.shown]) 이름이고,
  /// 역은 [nodeNames]의 규칙(계통 한정 > 노선 한정([LegAsk.id]) > 기간)으로 고른다. [day]가 null이면 지금 이름이다.
  /// 한 번에 기록 요약·경계 줄과 저장 이름표, 기록 수정의 이름표가 같은 이름을 쓴다.
  /// 이름이 없으면 null이다.
  Future<List<({String? line, String? from, String? to})>> legLabels(List<LegAsk> asks, {String? day}) async {
    final base = await _cachedBook();
    final books = <String?, NameBook>{};
    final nodes = await _nameRows('node', {for (final ask in asks) ...[ask.from, ask.to]}.toList());
    final routed = <String, Map<String, Map<String, List<NameRow>>>>{};
    for (final route in {for (final ask in asks) ?ask.routeId}) {
      routed[route] = await _routeNameRows(route, {
        for (final ask in asks)
          if (ask.routeId == route) ...[ask.from, ask.to],
      }.toList());
    }
    final floor = await _floor();
    String? node(LegAsk ask, String id) =>
        _pick(nodes[id], languages, routed: routed[ask.routeId]?[id], lineId: ask.id, date: ask.day ?? day, floor: floor);
    return [
      for (final ask in asks)
        () {
          final book = books[ask.day ?? day] ??= base.on(ask.day ?? day);
          return (line: book.lines[ask.shown] ?? book.lines[ask.id], from: node(ask, ask.from), to: node(ask, ask.to));
        }(),
    ];
  }

  /// 여러 물음의 역 이름을 한 문장으로 읽는다. 답은 물음 차례대로이고, 물음마다 [nodeNames]를 부른 것과 같다.
  /// CSV 가져오기가 행마다 이름을 따로 읽지 않게 한다 (9회차 앱 2차 점검 B08). 계통 한정 이름은 다루지 않는다.
  Future<List<Map<String, String>>> nodeNamesFor(List<({Iterable<String> ids, String? lineId, String? date})> asks) async {
    final all = {for (final ask in asks) ...ask.ids}.toList();
    final grouped = <String, Map<String, List<NameRow>>>{};
    // SQLite는 한 문장의 변수 수에 한도가 있다
    for (final part in inChunks(all)) {
      grouped.addAll(await _nameRows('node', part));
    }
    final floor = await _floor();
    return [
      for (final ask in asks)
        {
          for (final id in ask.ids.toSet())
            id: ?_pick(grouped[id], languages, lineId: ask.lineId, date: ask.date, floor: floor),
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
    final floor = await _floor();
    for (final id in list) {
      final row = pickNameRow(routed[id]?['ja'] ?? const [], lineId: lineId, date: date, floor: floor) ??
          pickNameRow(grouped[id]?['ja'] ?? const [], lineId: lineId, date: date, floor: floor);
      if (_reading(row) case final reading?) out[id] = reading;
    }
    return out;
  }

  /// 고른 일본어 이름 행의 읽기. 한자가 섞인 이름이고 읽기 근거가 있을 때만이다.
  /// 위키 읽기의 낱말 사이 띄어쓰기(しま いそべ)는 표지처럼 붙여 적는다
  static String? _reading(NameRow? row) {
    final reading = row?.kana?.replaceAll(RegExp(r'[\s\u3000]'), '');
    return row != null && reading != null && reading.isNotEmpty && needsReading(row.text) ? reading : null;
  }

  /// 역마다 다른 날의 이름을 한 번에 읽는다. [days]는 노드 → 그 역 이름을 고를 날이다.
  /// 답은 노드마다 그 날로 [nodeNames](지금 언어)·[nodeNames](일본어)·[nodeReadings]를 부른 것과 같고, 이름 행은 한 번만 읽는다.
  /// 날짜를 고른 화면에서 그날 아직 열지 않았거나 쉬다가 뒤에 다시 서는 역을 여는 날의 이름으로 적는 데 쓴다 (10-2회차 C2)
  Future<({Map<String, String> names, Map<String, String> japanese, Map<String, String> readings})> nodeNamesOn(
    Map<String, String> days, {
    String? lineId,
    String? routeId,
  }) async {
    final list = days.keys.toList();
    if (list.isEmpty) return (names: const <String, String>{}, japanese: const <String, String>{}, readings: const <String, String>{});
    final grouped = await _nameRows('node', list);
    final routed = routeId == null ? const <String, Map<String, List<NameRow>>>{} : await _routeNameRows(routeId, list);
    final floor = await _floor();
    NameRow? row(String id, String lang) =>
        pickNameRow(routed[id]?[lang] ?? const [], lineId: lineId, date: days[id], floor: floor) ??
        pickNameRow(grouped[id]?[lang] ?? const [], lineId: lineId, date: days[id], floor: floor);
    final names = <String, String>{};
    final japanese = <String, String>{};
    final readings = <String, String>{};
    for (final id in list) {
      if (languages.map((lang) => row(id, lang)?.text).nonNulls.firstOrNull case final name?) names[id] = name;
      final ja = row(id, 'ja');
      if (ja != null) japanese[id] = ja.text;
      if (_reading(ja) case final reading?) readings[id] = reading;
    }
    return (names: names, japanese: japanese, readings: readings);
  }

  /// 열람 전용 역·노선의 일본어 읽기(히라가나). 한자 섞인 이름만, 근거가 있을 때만 (노드 nodeReadings와 같은 규칙)
  Future<Map<String, String>> archiveReadings(Iterable<String> ids) async {
    final list = ids.toSet().toList();
    final grouped = await _nameRows('archive', list);
    final out = <String, String>{};
    final floor = await _floor();
    for (final id in list) {
      if (_reading(pickNameRow(grouped[id]?['ja'] ?? const [], floor: floor)) case final reading?) out[id] = reading;
    }
    return out;
  }

  /// 계통 한정 이름 행.
  Future<Map<String, Map<String, List<NameRow>>>> _routeNameRows(String routeId, List<String> ids) async {
    if (ids.isEmpty) return const {};
    final rows = await _db.customSelect(
      'SELECT entity_id, lang, $_nameColumns FROM names.name_route '
      "WHERE entity_type = 'node' AND route_id = ? AND entity_id IN (${sqlMarks(ids.length)}) $byPeriodOrder",
      variables: [Variable.withString(routeId), for (final id in ids) Variable.withString(id)],
    ).get();
    return _grouped(rows);
  }

  /// 그 노선에서 仮乗降場·臨時駅인 채로 정차가 끝났는데 날짜 모름 이름에 표시가 없는 역 → `kari`·`rinji`. 날짜 모름 화면의 작은 표식이다.
  /// 지금도 仮·臨인 역은 이름에 표시가 붙으므로 넣지 않는다 (사용자 결정 2026-11-07).
  /// 仮·臨인 채로 문을 닫은 역도 날짜 모름 이름에 이미 표시가 붙어 있어(心岳寺仮乗降場, （臨）白木海水浴場) 넣지 않는다.
  /// 표식이 두 번 보였다(「（臨）白木海水浴場 臨」, 10-2회차 C3).
  /// 정식 역으로 오른 역(표식이 끝난 뒤에도 그 노선·계통에서 선다: 佐志生, 阿部山公園, 弁天島, 北鎌倉)도 넣지 않는다. 오른 날부터
  /// 표시가 없고(DESIGN §9.1.2) 날짜 모름 화면은 그 역을 정식 역으로 적는다 (10-2회차 C3 나머지).
  /// 남는 것은 仮·臨인 채로 그 노선의 정차가 끝났는데(폐지·이관·신호장 격하) 날짜 모름 이름이 다른 시기·노선의 표시 없는 이름인 역이다.
  /// 판 2026-12-04.16 실측: 끝난 표식 (노선·계통, 역) 426쌍 가운데 이름에 표시 있음 151, 정식 역으로 오름 267, 남음 8
  /// (日豊本線 土々呂海水浴場, 石北本線 上越, 会津線 塔のへつり, 鹿島臨港線 鹿島サッカースタジアム, 富山港線 競輪場前,
  /// 能登線 沖波·恋路, 尼崎港線 계통의 尼崎). 끝난 날은 상한으로 견준다(土々呂海水浴場 「1954-08..1954-12」는 오른 것이 아니다).
  /// [routeId]를 주면 그 계통에서만 仮·臨이던 표식(names.stop_mark_route, 尼崎港線 尼崎)도 더한다. 그 표식은 그 계통의 정차로 오름을 본다.
  /// 표식이 여럿이면 가장 뒤 기간의 종류다.
  Future<Map<String, String>> pastTempMarks(Iterable<String> ids, String lineId, {String? routeId}) async {
    final list = ids.toSet().toList();
    if (list.isEmpty) return const {};
    final marks = sqlMarks(list.length);
    final routed = routeId != null;
    const columns = 'node_id, kind, $periodColumns';
    final rows = await _db.customSelect(
      'SELECT $columns, 0 AS routed FROM names.stop_mark '
      'WHERE line_id = ? AND node_id IN ($marks)'
      '${routed ? ' UNION ALL SELECT $columns, 1 AS routed FROM names.stop_mark_route '
          'WHERE route_id = ? AND node_id IN ($marks)' : ''} ORDER BY valid_from_lo, valid_to_hi',
      variables: [
        Variable.withString(lineId),
        for (final id in list) Variable.withString(id),
        if (routed) ...[Variable.withString(routeId), for (final id in list) Variable.withString(id)],
      ],
    ).get();
    final now = <String>{};
    final last = <String, String>{};
    // 표식이 모두 끝난 날(상한)과, 계통 한정 표식이 있는지
    final ended = <String, String>{};
    final byRoute = <String>{};
    for (final row in rows) {
      final node = row.read<String>('node_id');
      // 끝 없는 표식은 지금도 仮·臨이다
      if (!periodOfRow(row).ended) now.add(node);
      last[node] = row.read<String>('kind');
      final to = row.read<String>('valid_to_hi');
      ended[node] = later(ended[node] ?? to, to);
      if (row.read<int>('routed') == 1) byRoute.add(node);
    }
    var past = [for (final node in last.keys) if (!now.contains(node)) node];
    if (past.isEmpty) return const {};
    // 정식 역으로 올랐다: 표식이 끝난 뒤에도 그 노선(계통 한정 표식이면 그 계통)에서 서는 기간이 있다
    final stops = await _db.customSelect(
      'SELECT s.node_id, s.route_id, s.valid_to_hi FROM master.route_stop s JOIN master.route r ON r.id = s.route_id '
      'WHERE s.is_stop = 1 AND r.line_id = ? AND s.node_id IN (${sqlMarks(past.length)})',
      variables: [Variable.withString(lineId), for (final id in past) Variable.withString(id)],
    ).get();
    final promoted = <String>{};
    for (final row in stops) {
      final node = row.read<String>('node_id');
      if (byRoute.contains(node) && row.read<String>('route_id') != routeId) continue;
      if (row.read<String>('valid_to_hi').compareTo(ended[node]!) > 0) promoted.add(node);
    }
    past = [for (final node in past) if (!promoted.contains(node)) node];
    if (past.isEmpty) return const {};
    // 화면에 적는 날짜 모름 이름(일본어)에 표시가 이미 있으면 작은 표식은 겹친다. 다른 언어 이름도 일본어 표시를 따라 붙는다
    final names = await nodeNames(past, lineId: lineId, routeId: routeId, languages: const ['ja']);
    return {
      for (final node in past)
        if (!_markedName.hasMatch(names[node] ?? '')) node: last[node]!,
    };
  }

  /// 仮乗降場·臨時駅 표시가 붙은 일본어 이름. 컴파일러가 표식 기간 이름에 붙이는 꼴 그대로다:
  /// 臨時駅은 머리 「（臨）」(10-2회차 C5), 仮乗降場은 그때 정식 표기의 꼬리(仮乗降場·臨時乗降場·乗降場·仮停車場·仮駅, tools/compile/c6_names.py MARK·_MARK_TAILS)
  static final _markedName = RegExp(r'^[(（]臨[)）]|(?:仮乗降場|臨時乗降場|乗降場|仮停車場|仮駅|臨時駅)$');

  /// 이 DB·이 언어 차례의 이름 책. 목록이 바뀔 때마다 이름 표 전체를 다시 읽지 않는다.
  Future<NameBook> _cachedBook() async {
    final kept = _books[_db] ??= {};
    return kept[languages.join(',')] ??= await nameBook();
  }

  /// 기록 목록의 이름을 지금 판으로 바꾼다. 표기 정정이 옛 기록에도 보이고, 판에 없는 ID는
  /// 저장 당시 라벨로 남는다.
  Future<List<RideSummary>> currentNames(List<RideSummary> rides) async {
    final nodes = await _nameRows('node', {
      for (final ride in rides) ...[?ride.fromNode, ?ride.toNode],
    }.toList());
    final book = await _cachedBook();
    final books = <String?, NameBook>{};
    final services = await serviceNames([
      for (final ride in rides) ?ride.serviceId?.value,
    ]);
    final trains = await namedTrainNames([for (final ride in rides) ?ride.namedTrainId?.value]);
    final floor = await _floor();
    return [
      for (final ride in rides)
        () {
          final raw = ride.shownDate;
          final date = ride.effectiveHi ?? (raw == null ? null : DateSpan.parse(raw).lo);
          String? node(String? id) =>
              _pick(nodes[id], languages, lineId: ride.lineId, date: date, floor: floor);
          // 노선 이름은 그날 이름 책에서 화면 노선(구간 한정 소속이면 그 노선)으로 고른다. 노선 전체 소속도 이름 책이 안다
          final then = books[date] ??= book.on(date);
          final line = ride.shownLineId ?? ride.lineId;
          return ride.named(
            line: line == null ? null : then.lines[line],
            from: node(ride.fromNode),
            to: node(ride.toNode),
            service: services[ride.serviceId?.value],
            namedTrain: trains[ride.namedTrainId?.value],
          );
        }(),
    ];
  }

  /// 언어 차례로 처음 있는 이름. 한 언어 안에서는 계통 한정 이름([routed])이 먼저다.
  String? _pick(
    Map<String, List<NameRow>>? byLanguage,
    List<String> languages, {
    Map<String, List<NameRow>>? routed,
    String? lineId,
    String? date,
    required String floor,
  }) =>
      languages
          .map((lang) =>
              pickName(routed?[lang] ?? const [], lineId: lineId, date: date, floor: floor) ??
              pickName(byLanguage?[lang] ?? const [], lineId: lineId, date: date, floor: floor))
          .nonNulls
          .firstOrNull;

  Future<Map<String, Map<String, List<NameRow>>>> _nameRows(String type, List<String> ids) async {
    if (ids.isEmpty) return const {};
    final marks = sqlMarks(ids.length);
    final rows = await _db.customSelect(
      'SELECT entity_id, lang, $_nameColumns FROM names.name '
      'WHERE entity_type = ? AND entity_id IN ($marks) $byPeriodOrder',
      variables: [Variable.withString(type), for (final id in ids) Variable.withString(id)],
    ).get();
    return _grouped(rows);
  }

  /// 이름 행을 ID·언어별로 모은다. 행의 차례는 그대로다.
  Map<String, Map<String, List<NameRow>>> _grouped(List<QueryRow> rows) {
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
        period: row.read<bool>('base') ? null : periodOfRow(row),
        kana: row.readNullable('kana'),
      );

  /// 노선·역 찾기. 한 글자 토큰 색인으로 후보를 넉넉히 모으고, 이름마다 맞은 꼴을 가려 순위를 매긴다 (E1~E4).
  ///
  /// 순위: 지금 이름 전체 > 지금 이름 첫머리(로마자는 낱말 첫머리)·별칭 첫머리 > 그 밖의 지금 이름·별칭 > 옛 이름(전체 > 첫머리 > 그 밖).
  /// 같은 순위에서 이름이 통째로 맞았으면 지금 다니는 것 > 폐역·폐선 > 열람 전용이다([_tier]).
  /// 그다음은 맞은 색인 글이 짧은 것, 그다음 색인 차례다(上野로 찾으면 上野 역이 옛 이름 上野였던 手取温泉보다 먼저).
  /// 지금 이름은 기본 행과 끝나지 않은 기간 행(지금 이어지는 노선 한정 이름 新線新宿)이다. 끝난 기간 행만 옛 이름이다.
  /// 상한([limit])은 순위를 매긴 뒤에 자른다: 길이로 먼저 자르면 맞는 이름이 잘려 나간다.
  /// 후보는 색인 글로 먼저 매긴 위 [narrow]개(기본 약 100개)부터 이름 행을 읽는다. 이름 행·노선 한정 이름·별칭은 한 문장으로 읽고,
  /// 읽은 이름 행을 결과에 실어 화면이 이름을 다시 읽지 않게 한다 (13회차 찾기 50 ms).
  /// 구간 찾는 말(노선 한 구간의 애칭)로 맞으면 결과는 그 법적 노선이고 [SearchHit.section]에 구간을 싣는다. 순위는 별칭과 같다.
  /// 노선이 제 이름이나 별칭으로도 맞으면 구간을 싣지 않고, 한 노선에 여러 구간이 맞으면 가장 잘 맞은 구간 하나다.
  /// [trains]면 애칭 열차(`named_train`, 이름·별칭·브랜드)도 찾는다 (DESIGN §2.13). 열차 화면이 없는 곳은 켜지 않는다.
  /// [kind]를 주면 그 종류만 찾는다(역만 고르는 화면이 노선·계통·열람 전용에 자리를 빼앗기지 않게).
  Future<List<SearchHit>> search(String text, {int limit = 60, int narrow = 100, bool trains = false, String? kind}) async {
    final query = searchQuery(text);
    if (query == null) return const [];
    final variants = searchFoldedVariants(text);
    // FTS 토크나이저는 붙임표·괄호를 버린다(「Nishi-」가 Nishiu·Nishi에 맞음). 접은 꼴이 글자 그대로 들어 있는지 SQL에서 먼저 본다.
    // 검색어에 부호가 없으면 이름 쪽 부호를 빼고도 본다(「hamanomachi」→ hamano-machi, SearchMatcher와 같은 규칙)
    var stripped = 'text';
    for (final mark in searchSkippablePunctuation) {
      final quoted = mark.replaceAll("'", "''");
      stripped = "replace(replace($stripped, ' $quoted', ''), '$quoted ', '')";
    }
    final checks = <String>[];
    final values = <Variable<Object>>[];
    for (final variant in variants) {
      checks.add('instr(text, ?) > 0');
      values.add(Variable.withString(variant));
      if (!foldedHasPunctuation(variant)) {
        checks.add('instr($stripped, ?) > 0');
        values.add(Variable.withString(variant));
      }
    }
    final pool = limit * 6 < 300 ? 300 : limit * 6;
    final rows = await _db.customSelect(
      'SELECT entity_type, entity_id, min(length(text)) AS size, group_concat(text, char(31)) AS texts '
      'FROM names.search WHERE search MATCH ? AND (${checks.join(' OR ')}) '
      "${trains ? '' : "AND entity_type <> 'named_train' "}"
      "${kind == null ? '' : 'AND entity_type = ? '}"
      'GROUP BY 1, 2 ORDER BY size, min(rowid) LIMIT ?',
      variables: [Variable.withString(query), ...values, if (kind != null) Variable.withString(kind), Variable.withInt(pool)],
    ).get();
    if (rows.isEmpty) return const [];
    final matcher = SearchMatcher(text);
    // 한국어 첫소리를 바꾼 꼴(다치카와 → 타치카와)로만 맞은 후보는 검색어 그대로 맞은 후보(옛 이름 포함)보다 늘 뒤다 (13회차)
    final initials = SearchMatcher.initialVariants(text);
    final floor = await _floor();
    final typed = text.trim();
    final running = trains ? await _runningTrains() : const <String>{};
    final idle = await _idleRanks([for (final row in rows) (row.read<String>('entity_type'), row.read<String>('entity_id'))]);
    int idleOf(String kind, String id) => kind == 'named_train' ? (running.contains(id) ? 0 : 1) : idle[(kind, id)] ?? 0;
    // 지금 다니는 열차는 다른 결과보다, 이제 다니지 않는 열차는 다른 결과 뒤다
    int lead(String kind, String id) => kind != 'named_train' ? 0 : (running.contains(id) ? -rows.length : rows.length);
    final candidates = [
      for (final (i, row) in rows.indexed)
        (
          // 구간 찾는 말 하나가 노선 여럿으로 갈릴 때 그 사이에 차례를 끼울 자리를 둔다
          i: (i + lead(row.read<String>('entity_type'), row.read<String>('entity_id'))) * _sectionSlots,
          kind: row.read<String>('entity_type'),
          id: row.read<String>('entity_id'),
          size: row.read<int>('size'),
          indexed: row.read<String>('texts').split('\u001f'),
        ),
    ];
    // 색인 글만으로 먼저 매겨(길이·맞은 꼴) 위 [narrow]개만 이름 행을 읽는다. 이름 행으로 매긴 순위는 색인 순위보다
    // 앞서지 않으므로(옛 이름·별칭은 더 뒤다), 뒤에 남긴 후보가 상한 안에 들 수 없을 때만 그대로 끝낸다. 들 수 있으면 나머지도 읽는다
    int? best(SearchMatcher by, List<String> indexed) =>
        indexed.map((spaced) => by.match(spaced, spaced: true)?.rank).nonNulls.fold<int?>(null, _better);
    int first(List<String> indexed) {
      if (best(matcher, indexed) case final rank?) return rank;
      if (initials.isEmpty) return 0;
      if (best(initials, indexed) case final rank?) return _initialRank(rank);
      return 0;
    }
    // 색인 글로는 맞음새(낱말 끝에서 깨끗하게 맞았는가)를 알 수 없어 가장 좋은 값(0)으로 둔다. 그래야 아래 끊기가 이름 행의 순위를 앞지르지 않는다
    // 이름이 통째로 맞은 지금 열차는 같은 이름의 역보다 앞이다(はるか·はやぶさ·桜). 길이가 같은 다른 결과끼리도 먼저다. 이제 다니지 않는 열차(富士)는
    // 앞세우지 않는다 (DESIGN §2.13)
    int sizeOf(int rank, String kind, String id, int size) => rank == 0 && kind == 'named_train' && running.contains(id) ? 0 : size;
    final order = [
      for (final candidate in candidates)
        if (first(candidate.indexed) case final rank)
          (rank, _tier(rank, 0, idleOf(candidate.kind, candidate.id)), sizeOf(rank, candidate.kind, candidate.id, candidate.size), candidate.i, candidate),
    ]..sort(_byRank);
    final ranked = <_Ranked>[];
    final sections = <_Ranked>[];
    (int, int, SearchHit)? score(({List<String> indexed, String kind, String id, int size, int i}) candidate, _SearchRead read) {
      final key = (candidate.kind, candidate.id);
      (int, int, SearchHit)? by(SearchMatcher by) => _scoreHit(
            by,
            kind: candidate.kind,
            id: candidate.id,
            names: read.names[key] ?? const [],
            aliases: read.aliases[key] ?? const [],
            indexed: candidate.indexed,
            typed: typed,
            nameRows: read.rows[key] ?? const {},
            floor: floor,
          );
      return by(matcher) ??
          switch (initials.isEmpty ? null : by(initials)) {
            (final rank, final fit, final hit) => (_initialRank(rank), fit, hit),
            null => null,
          };
    }

    var done = 0;
    while (done < order.length) {
      final part = order.sublist(done, done + narrow > order.length ? order.length : done + narrow);
      done += part.length;
      final read = await _searchRows([for (final (_, _, _, _, candidate) in part) (candidate.kind, candidate.id)]);
      for (final (_, _, _, _, candidate) in part) {
        final hit = score(candidate, read);
        if (hit != null) {
          (candidate.kind == 'alias_section' ? sections : ranked)
              .add((hit.$1, _tier(hit.$1, hit.$2, idleOf(candidate.kind, candidate.id)), sizeOf(hit.$1, candidate.kind, candidate.id, candidate.size), candidate.i, hit.$3));
        }
      }
      ranked.sort(_byRank);
      if (done >= order.length || ranked.length < limit) continue;
      // 상한의 마지막 후보가 아직 읽지 않은 첫 후보보다 (순위, 맞음새와 상태, 길이, 차례)로 앞서면 끝낸다
      if (_byRank(ranked[limit - 1], order[done]) < 0) break;
    }
    if (sections.isNotEmpty) {
      final indexed = {for (final candidate in candidates) if (candidate.kind == 'line') candidate.id: candidate};
      await _mergeSections(
        ranked,
        sections,
        rankOf: (id, read) => score(indexed[id] ?? (i: 0, kind: 'line', id: id, size: 0, indexed: const []), read)?.$1,
        floor: floor,
      );
    }
    return [for (final (_, _, _, _, hit) in ranked.take(limit)) hit];
  }

  /// 끝나지 않은 판이 있는 애칭 열차.
  Future<Set<String>> _runningTrains() async => {
        for (final row in await _db.customSelect("SELECT DISTINCT train_id FROM master.named_train_edition WHERE valid_to_hi = '9999-12-31'").get())
          row.read<String>('train_id'),
      };

  /// 구간 찾는 말로 맞은 줄([sections])을 그 법적 노선의 줄로 바꿔 [ranked]에 넣는다. 노선이 제 이름·별칭으로 더 잘 맞았으면 그대로 둔다.
  /// [rankOf]는 읽은 이름으로 매긴 노선의 순위이고, 맞지 않으면 null이다.
  Future<void> _mergeSections(
    List<_Ranked> ranked,
    List<_Ranked> sections, {
    required int? Function(String lineId, _SearchRead read) rankOf,
    required String floor,
  }) async {
    // 구간 찾는 말 → 그 법적 노선. 노선이 제 이름·별칭으로 맞았는지는 아직 읽지 않은 후보까지 본다
    final targets = await _sectionTargets({for (final (_, _, _, _, hit) in sections) hit.id});
    final lineIds = {for (final list in targets.values) for (final target in list) target.lineId};
    final own = {for (final (rank, _, _, _, hit) in ranked) if (hit.kind == 'line') hit.id: rank};
    final read = await _searchRows([for (final id in lineIds) ('line', id)]);
    for (final id in lineIds) {
      if (own.containsKey(id)) continue;
      if (rankOf(id, read) case final rank?) own[id] = rank;
    }
    sections.sort(_byRank);
    final taken = <String>{};
    for (final (rank, fit, size, i, section) in sections) {
      for (final (seq, target) in (targets[section.id] ?? const <_SectionTarget>[]).indexed) {
        final line = target.lineId;
        // 첫소리를 바꾼 꼴로만 맞은 이름은 검색어 그대로 맞은 애칭보다 뒤다
        final mine = own[line];
        if (mine != null && (mine < _initialRank(0) || rank >= _initialRank(0))) continue;
        if (!taken.add(line)) continue;
        ranked
          ..removeWhere((item) => item.$5.kind == 'line' && item.$5.id == line)
          ..add((
            rank,
            fit,
            size,
            i + seq,
            SearchHit(
              kind: 'line',
              id: line,
              match: SearchMatchKind.alias,
              names: read.rows[('line', line)] ?? const {},
              floor: floor,
              languages: languages,
              section: (from: target.from, to: target.to),
            ),
          ));
      }
    }
    ranked.sort(_byRank);
  }

  /// 구간 찾는 말 하나가 가질 수 있는 대상 노선의 자리 수(찾기 순위의 차례 칸).
  static const _sectionSlots = 16;

  /// 구간 찾는 말마다 대상 노선과 구간(팩 `alias_section`, 차례대로).
  Future<Map<String, List<_SectionTarget>>> _sectionTargets(Set<String> ids) async {
    final out = <String, List<_SectionTarget>>{};
    for (final row in await _db.customSelect(
      'SELECT id, line_id, from_node, to_node FROM master.alias_section WHERE id IN (${sqlMarks(ids.length)}) ORDER BY id, seq',
      variables: [for (final id in ids) Variable.withString(id)],
    ).get()) {
      (out[row.read<String>('id')] ??= []).add((lineId: row.read('line_id'), from: row.read('from_node'), to: row.read('to_node')));
    }
    return out;
  }

  /// [lineIds]에 걸린 구간 찾는 말의 구간과 그 글(모든 언어·다른 표기). 기록 목록의 실시간 찾기가 그 구간을 탄 기록을 찾는 데 쓴다.
  Future<List<LineSection>> lineSections(Iterable<String> lineIds) async {
    final want = lineIds.toSet();
    final texts = <String, List<String>>{};
    for (final row in await _db.customSelect("SELECT entity_id, text FROM names.alias WHERE entity_type = 'alias_section' ORDER BY rowid").get()) {
      (texts[row.read<String>('entity_id')] ??= []).add(row.read('text'));
    }
    final nodes = <(String, int), Set<String>>{};
    final targets = <(String, int), ({String lineId, String from, String to})>{};
    for (final row in await _db.customSelect(
      'SELECT s.id, s.seq, s.line_id, s.from_node, s.to_node, r.node_id FROM master.alias_section s '
      'JOIN master.route_stop a ON a.route_id = s.route_id AND a.node_id = s.from_node '
      'JOIN master.route_stop b ON b.route_id = s.route_id AND b.node_id = s.to_node '
      'JOIN master.route_stop r ON r.route_id = s.route_id AND r.seq BETWEEN min(a.seq, b.seq) AND max(a.seq, b.seq) '
      'ORDER BY s.id, s.seq, r.seq',
    ).get()) {
      final lineId = row.read<String>('line_id');
      if (!want.contains(lineId)) continue;
      final key = (row.read<String>('id'), row.read<int>('seq'));
      targets[key] = (lineId: lineId, from: row.read('from_node'), to: row.read('to_node'));
      (nodes[key] ??= {}).add(row.read('node_id'));
    }
    return [
      for (final MapEntry(key: key, value: target) in targets.entries)
        (lineId: target.lineId, from: target.from, to: target.to, nodes: nodes[key]!, texts: texts[key.$1] ?? const []),
    ];
  }

  /// [kind](`node`·`line`·`service`·`named_train`) 항목마다 이름이 될 수 있는 모든 글: 모든 언어의 이름·읽기, 노선·계통 한정 이름, 옛 이름, 별칭.
  /// 기록 목록의 실시간 찾기가 내 기록에 나온 항목만 한 번 읽어 앱 안에서 견준다([search]의 상한을 피한다).
  Future<Map<String, List<String>>> nameTexts(String kind, Iterable<String> ids) async {
    final all = ids.toSet().toList();
    final texts = <String, Set<String>>{};
    for (final part in inChunks(all)) {
      // 세 표가 같은 ID 목록을 쓴다. 번호 붙은 자리(?2…)로 한 번만 싣는다
      final marks = [for (var i = 0; i < part.length; i++) '?${i + 2}'].join(',');
      final variables = [for (final id in part) Variable.withString(id)];
      final rows = await _db.customSelect(
        'SELECT entity_id, text, kana FROM names.name WHERE entity_type = ?1 AND entity_id IN ($marks) '
        'UNION ALL SELECT entity_id, text, kana FROM names.name_route WHERE entity_type = ?1 AND entity_id IN ($marks) '
        'UNION ALL SELECT entity_id, text, NULL FROM names.alias WHERE entity_type = ?1 AND entity_id IN ($marks)',
        variables: [Variable.withString(kind), ...variables],
      ).get();
      for (final row in rows) {
        final bag = texts[row.read<String>('entity_id')] ??= {};
        bag.add(row.read<String>('text'));
        if (row.readNullable<String>('kana') case final kana? when kana.isNotEmpty) bag.add(kana);
      }
    }
    return {for (final MapEntry(:key, :value) in texts.entries) key: value.toList()};
  }

  /// 검색어 없이 (종류, ID)로 고른 찾기 결과. 최근 검색이 쓴다: 맞은 까닭(옛 이름 등)이 없는 지금 이름이다.
  /// 이 판에 이름 행이 없는 ID(판이 바뀌어 없어진 항목)는 빠진다. 차례는 [keys] 차례다.
  Future<List<SearchHit>> searchHitsFor(List<(String, String)> keys) async {
    if (keys.isEmpty) return const [];
    final read = await _searchRows(keys);
    final floor = await _floor();
    return [
      for (final key in keys.toSet())
        if (read.rows[key] case final rows? when rows.isNotEmpty)
          SearchHit(kind: key.$1, id: key.$2, names: rows, floor: floor, languages: languages),
    ];
  }

  /// (순위, 맞음새와 상태, 길이, 차례) 순서 ([_tier])
  static int _byRank((int, int, int, int, Object?) a, (int, int, int, int, Object?) b) {
    if (a.$1 != b.$1) return a.$1 - b.$1;
    if (a.$2 != b.$2) return a.$2 - b.$2;
    if (a.$3 != b.$3) return a.$3 - b.$3;
    return a.$4 - b.$4;
  }

  /// 같은 순위 안의 차례. 이름이 통째로 맞았으면 지금 다니는 것이 먼저고(五反田는 지금 역 > 폐역 > 열람 전용), 그다음 맞음새다.
  /// 일부만 맞았으면 낱말 끝에서 깨끗하게 맞은 이름이 먼저고 (14회차), 그다음 상태다. [idle]은 [_idleRanks]의 값이다
  static int _tier(int rank, int fit, int idle) => rank % 10 % 3 == 0 ? idle * 2 + fit : fit * 3 + idle;

  /// 후보마다 지금 다니는가: 다니면 0, 폐역·폐선·끝난 계통이면 1, 1950년 전에 없어진 열람 전용이면 2. 구간 찾는 말은 0이다.
  /// 열차는 끝나지 않은 판이 있는가([_runningTrains])로 부르는 쪽이 정한다
  Future<Map<(String, String), int>> _idleRanks(Iterable<(String, String)> keys) async {
    final byKind = <String, List<String>>{};
    for (final (kind, id) in keys) {
      (byKind[kind] ??= []).add(id);
    }
    const open = "valid_to_hi = '${DateSpan.maxDate}'";
    const sources = {
      'node': ('route_stop', 'node_id', 'is_stop = 1 AND $open'),
      'line': ('edge_attr', 'line_id', open),
      'service': ('service', 'id', open),
    };
    final out = <(String, String), int>{for (final id in byKind['archive'] ?? const <String>[]) ('archive', id): 2};
    for (final MapEntry(key: kind, value: (table, column, where)) in sources.entries) {
      for (final part in inChunks(byKind[kind] ?? const <String>[])) {
        final rows = await _db.customSelect(
          'SELECT DISTINCT $column AS id FROM master.$table WHERE $column IN (${sqlMarks(part.length)}) AND $where',
          variables: [for (final id in part) Variable.withString(id)],
        ).get();
        final live = {for (final row in rows) row.read<String>('id')};
        for (final id in part) {
          if (!live.contains(id)) out[(kind, id)] = 1;
        }
      }
    }
    return out;
  }

  /// 맞은 꼴 하나의 비교 값. 순위가 먼저고 같으면 맞음새다. [_rankOf]·[_fitOf]로 되돌린다
  static int _keyOf(SearchTextMatch match) => match.rank * 2 + match.fit;
  static int _rankOf(int key) => key ~/ 2;
  static int _fitOf(int key) => key % 2;

  /// 후보 하나의 (순위, 맞음새)와 맞은 까닭. 맞은 이름이 없으면(로마자 낱말 가운데만 맞음 등) null이다.
  (int, int, SearchHit)? _scoreHit(
    SearchMatcher matcher, {
    required String kind,
    required String id,
    required List<_SearchName> names,
    required List<({String lang, String text, bool old})> aliases,
    required List<String> indexed,
    required String typed,
    required Map<String, List<NameRow>> nameRows,
    required String floor,
  }) {
    // 지금 이름(노선 공통) · 지금 노선 한정 이름 · 옛 이름 · 별칭마다 가장 좋은 꼴
    int? current;
    int? old;
    int? alias;
    final lineMatches = <(_SearchName, int)>[];
    final oldMatches = <(_SearchName, int)>[];
    for (final name in names) {
      final found = [name.text, ?name.kana].map(matcher.match).nonNulls.map(_keyOf).fold<int?>(null, _better);
      if (found == null) continue;
      if (name.ended) {
        old = _better(old, found);
        oldMatches.add((name, found));
      } else if (name.lineId != null) {
        lineMatches.add((name, found));
      } else {
        current = _better(current, found);
      }
    }
    final lineRank = lineMatches.map((m) => m.$2).fold<int?>(null, _better);
    // 별칭 표의 옛 이름(old_title·moved)은 옛 이름이다. 그 밖은 별칭이다. 앱 언어의 별칭이 먼저다
    String? aliasText;
    var aliasTextRank = 99;
    String? oldAliasText;
    var oldAliasRank = 99;
    for (final row in aliases) {
      final found = matcher.match(row.text);
      if (found == null) continue;
      final order = languages.indexOf(row.lang);
      final score = found.rank * 10 + (order < 0 ? 9 : order);
      if (row.old) {
        old = _better(old, _keyOf(found));
        if (score < oldAliasRank) (oldAliasText, oldAliasRank) = (row.text, score);
      } else {
        alias = _better(alias, _keyOf(found));
        if (score < aliasTextRank) (aliasText, aliasTextRank) = (row.text, score);
      }
    }
    // 색인에만 있는 꼴(통칭 ゆいレール, 영어 표기의 다른 꼴 등). 원문이 남지 않아 접은 꼴에서 빈칸을 뺀 글을 까닭으로 보인다
    String? indexText;
    var indexTextRank = 99;
    for (final spaced in indexed) {
      final found = matcher.match(spaced, spaced: true);
      if (found == null) continue;
      if (_keyOf(found) < indexTextRank) {
        indexText = spaced.replaceAll(' ', '');
        indexTextRank = _keyOf(found);
        // 검색어 그대로인 꼴은 친 글자를 보인다(가타카나를 히라가나로 접은 꼴 대신)
        if (found.exact) indexText = typed;
      }
    }
    if (current == null && lineRank == null && old == null && alias == null && indexText == null) return null;
    if (current != null) return (_rankOf(current), _fitOf(current), SearchHit(kind: kind, id: id, names: nameRows, floor: floor, languages: languages));
    if (lineRank != null) {
      // 지금 노선 한정 이름으로만 맞았다. 그 노선 줄의 제목이 그 이름이고, 다른 노선 줄에는 까닭으로 붙인다
      final (best, _) = lineMatches.reduce((a, b) => b.$2 < a.$2 ? b : a);
      return (
        _rankOf(lineRank),
        _fitOf(lineRank),
        SearchHit(
          kind: kind,
          id: id,
          names: nameRows,
          floor: floor,
          languages: languages,
          matchedText: _sameNameIn(names, best),
          matchedLines: {for (final (name, _) in lineMatches) name.lineId!},
        ),
      );
    }
    // 별칭(통칭)으로 맞았다. 옛 이름이 맞으면 옛 이름이 먼저다(색인에는 옛 이름에서 만든 꼴도 있다)
    if (old == null) {
      final rank = alias ?? indexTextRank;
      // 색인의 로마자 꼴은 지금 이름의 다른 표기(장음·ん 꼴, 산 읽기)라 까닭을 붙이지 않는다
      final shown = aliasText ?? (isLatinSearch(indexText!) ? null : indexText);
      return (_rankOf(rank) <= 1 ? 1 : 2, _fitOf(rank), SearchHit(kind: kind, id: id, names: nameRows, floor: floor, languages: languages, match: SearchMatchKind.alias, matchedText: shown));
    }
    // 이름 행의 옛 이름이 먼저고, 없으면 별칭 표의 옛 이름이다
    final shown = oldMatches.isEmpty ? oldAliasText : _sameNameIn(names, oldMatches.reduce((a, b) => b.$2 < a.$2 ? b : a).$1);
    return (3 + _rankOf(old), _fitOf(old), SearchHit(kind: kind, id: id, names: nameRows, floor: floor, languages: languages, match: SearchMatchKind.old, matchedText: shown));
  }

  static int? _better(int? a, int b) => a == null || b < a ? b : a;

  /// 첫소리를 바꾼 꼴로만 맞은 후보의 순위. 검색어 그대로 맞은 어떤 순위(지금 이름 0~2, 옛 이름 3~5)보다 뒤다
  static int _initialRank(int rank) => 10 + rank;

  /// [matched]와 같은 기간·같은 노선의 이름을 앱 언어 차례로 고른다. 없으면 맞은 이름 그대로다
  String _sameNameIn(List<_SearchName> names, _SearchName matched) {
    for (final lang in languages) {
      for (final name in names) {
        if (name.lang == lang && name.lineId == matched.lineId && name.routeId == matched.routeId && name.span == matched.span) {
          return name.text;
        }
      }
    }
    return matched.text;
  }

  /// 찾기 후보의 이름 행(노선 한정·계통 한정 포함)과 별칭 행을 한 문장으로 읽는다. 같은 ID가 여러 종류에 있을 수 있어 (종류, ID)로 묶는다.
  /// [names]·[aliases]는 순위를 매기는 행이고(표의 행 차례), [rows]는 이름을 고르는 기본 이름 행이다([_nameRows]와 같은 기간 차례).
  /// 이름 표는 (종류, ID) 색인으로 찾는다: ID만으로 찾으면 이름 표 전체를 훑는다
  Future<_SearchRead> _searchRows(List<(String, String)> keys) async {
    final names = <(String, String), List<_SearchName>>{};
    final aliases = <(String, String), List<({String lang, String text, bool old})>>{};
    final periodRows = <(String, String), List<(String, String, String, int, NameRow)>>{};
    final want = keys.toSet();
    final ids = {for (final (_, id) in keys) id}.toList();
    final kinds = {for (final (kind, _) in keys) kind}.toList();
    for (final part in inChunks(ids, 300)) {
      final marks = sqlMarks(part.length);
      final kindMarks = sqlMarks(kinds.length);
      final variables = [for (final id in part) Variable.withString(id)];
      final kindVariables = [for (final kind in kinds) Variable.withString(kind)];
      const nulls = 'NULL AS kana, NULL AS line_id, NULL AS valid_from_lo, NULL AS valid_from_hi, NULL AS valid_to_lo, NULL AS valid_to_hi, 0 AS base';
      final rows = await _db.customSelect(
        "SELECT 'n' AS src, rowid AS rid, entity_type, entity_id, lang, NULL AS route_id, NULL AS kind, $_nameColumns "
        'FROM names.name WHERE entity_type IN ($kindMarks) AND entity_id IN ($marks) '
        "UNION ALL SELECT 'r', rowid, entity_type, entity_id, lang, route_id, NULL, $_nameColumns FROM names.name_route WHERE entity_id IN ($marks) "
        "UNION ALL SELECT 'a', rowid, entity_type, entity_id, lang, NULL, kind, text, $nulls FROM names.alias WHERE entity_id IN ($marks) "
        'ORDER BY src, rid',
        variables: [...kindVariables, ...variables, ...variables, ...variables],
      ).get();
      for (final row in rows) {
        final key = (row.read<String>('entity_type'), row.read<String>('entity_id'));
        if (!want.contains(key)) continue;
        final src = row.read<String>('src');
        if (src == 'a') {
          (aliases[key] ??= [])
              .add((lang: row.read('lang'), text: row.read('text'), old: const {'old_title', 'moved'}.contains(row.read<String>('kind'))));
          continue;
        }
        final period = periodOfRow(row);
        final base = row.read<bool>('base');
        (names[key] ??= []).add(_SearchName(
          lang: row.read('lang'),
          text: row.read('text'),
          kana: row.readNullable('kana'),
          lineId: row.readNullable('line_id'),
          routeId: row.readNullable('route_id'),
          // 기본 행과 끝나지 않은 기간 행은 지금 이름이다 (pickNameRow와 같음)
          ended: !base && period.ended,
          span: '${period.fromLo}/${period.toHi}',
        ));
        if (src == 'n') {
          (periodRows[key] ??= []).add((
            row.read<String>('lang'),
            row.read<String>('valid_from_lo'),
            row.read<String>('valid_to_hi'),
            row.read<int>('rid'),
            NameRow(
              text: row.read('text'),
              lineId: row.readNullable('line_id'),
              period: base ? null : period,
              kana: row.readNullable('kana'),
            ),
          ));
        }
      }
    }
    final grouped = <(String, String), Map<String, List<NameRow>>>{};
    for (final MapEntry(:key, value: list) in periodRows.entries) {
      // [byPeriodOrder]와 같은 차례(시작 하한, 끝 상한, 행 번호)
      list.sort((a, b) {
        final from = a.$2.compareTo(b.$2);
        if (from != 0) return from;
        final to = a.$3.compareTo(b.$3);
        return to != 0 ? to : a.$4 - b.$4;
      });
      final byLanguage = grouped[key] = {};
      for (final (lang, _, _, _, row) in list) {
        (byLanguage[lang] ??= []).add(row);
      }
    }
    return (names: names, aliases: aliases, rows: grouped);
  }

  Future<List<SelectorLink>> routeLinks(String routeId, {bool carryover = false}) async {
    // 승계 켬이면 국철 시대 구선로도 잇는다 (route_link_carryover, DESIGN §2.9 E)
    const columns = 'seq, kind, side, flow, at_edge, other_line_id, other_route_id, other_node, '
        'next_stop_node, terminal_node, $periodColumns';
    // 스위치백 직통 표식 기간(route_link_reverse, 11회차 S3)
    final spans = <(int, String?, String?), List<ReverseSpan>>{};
    final reverse = await _db.customSelect(
      'SELECT seq, other_line_id, next_stop_node, $periodColumns '
      'FROM master.route_link_reverse WHERE route_id = ? $byPeriodOrder',
      variables: [Variable.withString(routeId)],
    ).get();
    for (final row in reverse) {
      (spans[(row.read<int>('seq'), row.readNullable<String>('other_line_id'), row.readNullable<String>('next_stop_node'))] ??= [])
          .add(ReverseSpan(periodOfRow(row)));
    }
    // 한 순번의 연결은 팩에 든 차례다(두 표를 이어 읽으면 본 표가 먼저). 화면의 줄 순서가 이 차례를 따른다
    final rows = await _db.customSelect(
      'SELECT $columns, 0 AS extra, rowid AS at FROM master.route_link WHERE route_id = ?1'
      '${carryover ? ' UNION ALL SELECT $columns, 1 AS extra, rowid AS at FROM master.route_link_carryover WHERE route_id = ?1' : ''} '
      'ORDER BY seq, extra, at',
      variables: [Variable.withString(routeId)],
    ).get();
    return [
      for (final row in rows)
        SelectorLink(
          seq: row.read('seq'),
          kind: row.read('kind'),
          otherLineId: row.readNullable('other_line_id'),
          otherRouteId: row.readNullable('other_route_id'),
          validFromLo: row.read('valid_from_lo'),
          validToHi: row.read('valid_to_hi'),
          validFromHi: row.read('valid_from_hi'),
          validToLo: row.read('valid_to_lo'),
          side: row.readNullable('side'),
          flow: row.readNullable('flow'),
          otherNode: row.readNullable('other_node'),
          nextStop: row.readNullable('next_stop_node'),
          terminal: row.readNullable('terminal_node'),
          midway: row.read<int>('at_edge') == 1,
          // 이음 기간과 겹칠 수 있는 표식 기간
          reverseSpans: row.read<String>('kind') != 'continue'
              ? const []
              : [
                  for (final span
                      in spans[(row.read<int>('seq'), row.readNullable<String>('other_line_id'), row.readNullable<String>('next_stop_node'))] ??
                          const <ReverseSpan>[])
                    if (overlap(span.period, periodOfRow(row)).possible) span,
                ],
        ),
    ];
  }

  /// 임시 운행만 있는 계통 모두. 계통 칩의 「임시」 표시에 쓴다
  Future<Set<String>> tempRouteIds() async {
    final rows = await _db.customSelect('SELECT DISTINCT route_id FROM master.route_temp_window').get();
    return {for (final row in rows) row.read<String>('route_id')};
  }

  /// 임시 운행만 있는 계통(정식 여객 영업 없이 임시·단체 열차만 다님, 新金線)의 운행 토막 [from, to). 그 밖의 계통이면 비어 있다.
  /// 빌드가 계통 사건으로 정한다(토막이 모두 7일 이하, tools/compile.py route_temp_window).
  /// 토막의 날짜는 하루로 적는다. 범위로 적힌 토막이 생기면 넓은 쪽(가장 이른 시작, 가장 늦은 끝)이다
  Future<List<({String from, String to})>> tempWindows(String routeId) async {
    final rows = await _db.customSelect(
      'SELECT valid_from_lo, valid_to_hi FROM master.route_temp_window WHERE route_id = ? $byPeriodOrder',
      variables: [Variable(routeId)],
    ).get();
    return [for (final row in rows) (from: row.read<String>('valid_from_lo'), to: row.read<String>('valid_to_hi'))];
  }

  /// 역을 옮기면서 이름까지 바뀐 옛 자리의 「~년 ~로 이전」 표시: 옛 자리 노드 → (새 역 이름, 옮긴 해).
  /// 옛 자리와 새 역의 일본어 이름이 「（旧）」를 빼고 같으면 「(구)」 표시로 관계가 보여 넣지 않는다(新潟（旧）).
  /// 이름이 달라 다른 역처럼 보일 때만이다(東八王子 → 1963 京王八王子, 사용자 결정 2026-11-18).
  /// 옮긴 날이 범위면 해가 정해질 때만 그 해를 적는다([yearLabel]). 날을 모르는 이전은 넣지 않는다
  Future<Map<String, ({String name, String year})>> movedNotes(Iterable<String> ids, {String? lineId, String? date}) async {
    final list = ids.toSet().toList();
    if (list.isEmpty) return const {};
    final rows = await _db.customSelect(
      'SELECT old_node, new_node, moved_on_lo, moved_on_hi FROM master.node_move '
      'WHERE moved_on IS NOT NULL AND old_node IN (${sqlMarks(list.length)}) ORDER BY moved_on_lo, moved_on_hi, rowid',
      variables: [for (final id in list) Variable.withString(id)],
    ).get();
    final moves = {
      for (final r in rows)
        r.read<String>('old_node'): (
          node: r.read<String>('new_node'),
          on: r.read<String>('moved_on_lo'),
          year: yearLabel(r.read<String>('moved_on_lo'), r.read<String>('moved_on_hi')),
        ),
    };
    if (moves.isEmpty) return const {};
    final oldJa = await nodeNames(moves.keys, lineId: lineId, date: date, languages: const ['ja']);
    // 새 역 이름은 이 화면에 그 역이 적힌 이름이다. 날짜를 고른 화면이 옮기기 전이면 새 역은 아직 열기 전이라 옮긴 날의 이름으로 적힌다:
    // 1952 京急本線은 京急富岡이 아니라 湘南富岡, 1970 京津線은 びわ湖浜大津가 아니라 浜大津다 (10-2회차 C2). 옮긴 뒤면 그날 이름, 날짜 모름은 지금 이름이다.
    // 날마다 따로 묻지 않고 새 역 이름 행을 한 번에 읽어 고른다
    final newRows = await _nameRows('node', {for (final m in moves.values) m.node}.toList());
    final floor = await _floor();
    String? shown(({String node, String on, String year}) m, List<String> langs) =>
        _pick(newRows[m.node], langs, lineId: lineId, date: date == null ? null : later(date, m.on), floor: floor);
    String core(String s) => s.replaceAll(RegExp(r'\s*[（(](旧|구)[)）]\s*$'), '').trim();
    return {
      for (final MapEntry(key: old, value: m) in moves.entries)
        if (oldJa[old] case final o?)
          if (shown(m, const ['ja']) case final n? when core(o) != core(n) && m.year != '?')
            old: (name: shown(m, languages) ?? n, year: m.year),
    };
  }

  /// 그 계통의 병주 토막 (DESIGN §8.1). 계통을 따라가는 순서이고, 같은 자리에서 시작하는 토막은 팩에 든 차례다
  /// (상대 노선끼리 모여 있다. 화면의 병주 줄이 이 차례로 놓인다).
  Future<List<ParallelRun>> routeParallels(String routeId) async {
    final rows = await _db.customSelect(
      'SELECT other_line_id, other_route_id, from_seq, to_seq, stop_seqs, in_next_stop, in_terminal, '
      'out_next_stop, out_terminal, valid_from_lo, valid_to_hi, same_licence '
      'FROM master.route_parallel WHERE route_id = ? ORDER BY from_seq, rowid',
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
          validFromLo: row.read('valid_from_lo'),
          validToHi: row.read('valid_to_hi'),
          same: row.read<int>('same_licence') == 1,
        ),
    ];
  }

  /// 그 계통의 열람 전용 역. 계통 순번(seq)이 있는 행이 먼저 그 순서로, 나머지는 넣은 순서(rowid)다.
  Future<List<ArchiveStop>> archiveStops(String routeId) async {
    final rows = await _db.customSelect(
      'SELECT id, after_id, before_id, valid_to_lo, valid_to_hi, km, seq, node_id FROM master.archive_stop WHERE route_id = ? '
      'ORDER BY seq IS NULL, seq, rowid',
      variables: [Variable.withString(routeId)],
    ).get();
    return [
      for (final row in rows)
        ArchiveStop(
          id: row.read('id'),
          afterNode: row.readNullable('after_id'),
          beforeNode: row.readNullable('before_id'),
          closedYear: _closedYear(row),
          km: row.readNullable('km'),
          seq: row.readNullable('seq'),
          node: row.readNullable('node_id'),
        ),
    ];
  }

  /// 기존 노드와 이은 열람 전용 역 가운데 그 계통과 운행 기간이 겹친 것(archive_node_link, 5회차 2026-11-26).
  /// 노드 줄에 열람 전용 노선 환승처럼 단다. 겹치지 않은 계승은 환승이 아니라 넣지 않는다.
  /// id는 「link:열람 전용 역 ID」라 열람 전용 역 줄 이름과 섞이지 않는다
  Future<List<ArchiveBranch>> archiveTransfers(Iterable<String> nodes, Iterable<String> routes) async {
    final list = nodes.toSet().toList(), routeList = routes.toSet().toList();
    if (list.isEmpty || routeList.isEmpty) return const [];
    final rows = await _db.customSelect(
      'SELECT DISTINCT l.archive_id, l.node_id, s.valid_to_lo, s.valid_to_hi FROM master.archive_node_link l '
      'JOIN master.archive_stop s ON s.id = l.archive_id '
      'WHERE l.node_id IN (${sqlMarks(list.length)}) AND l.route_id IN (${sqlMarks(routeList.length)}) '
      'ORDER BY l.archive_id, l.node_id',
      variables: [for (final id in list) Variable.withString(id), for (final id in routeList) Variable.withString(id)],
    ).get();
    return [
      for (final row in rows)
        ArchiveBranch(id: 'link:${row.read<String>('archive_id')}', atNode: row.read('node_id'), closedYear: _closedYear(row)),
    ];
  }

  /// 「link:열람 전용 역 ID」 줄 이름: 그 열람 전용 역이 놓인 노선 이름과 역 이름(伊勢線 徳和)
  Future<Map<String, String>> archiveLinkLabels(Iterable<String> linkIds) async {
    final ids = [for (final x in linkIds) if (x.startsWith('link:')) x.substring(5)];
    if (ids.isEmpty) return const {};
    final rows = await _db.customSelect(
      'SELECT id, line_id FROM master.archive_stop WHERE id IN (${sqlMarks(ids.length)})',
      variables: [for (final id in ids) Variable.withString(id)],
    ).get();
    final lineOf = {for (final row in rows) row.read<String>('id'): row.readNullable<String>('line_id')};
    final stopNames = await archiveNames(ids);
    final lineIds = [for (final l in lineOf.values) ?l];
    final lineRows = await _nameRows('line', lineIds);
    final floor = await _floor();
    return {
      for (final id in ids)
        'link:$id': [if (lineOf[id] != null) _pick(lineRows[lineOf[id]], languages, floor: floor), stopNames[id]].whereType<String>().join(' '),
    };
  }

  /// 그 역들에서 갈라지던 열람 전용 노선.
  /// [routes]를 주면 그 계통들에서 갈라지던 것만 고른다(archive_branch: 그 역에 함께 있던 재래선 계통).
  /// 西武大宮線(~1940)이 東北新幹線(1982~) 화면에 붙지 않게 한다 (5회차 화면 대조 2026-11-25)
  Future<List<ArchiveBranch>> archiveBranches(Iterable<String> nodes, {Iterable<String>? routes}) async {
    final list = nodes.toSet().toList();
    if (list.isEmpty) return const [];
    final marks = sqlMarks(list.length);
    final routeList = routes?.toSet().toList();
    if (routeList != null && routeList.isEmpty) return const [];
    final routeMarks = routeList == null ? '' : sqlMarks(routeList.length);
    final rows = await _db.customSelect(
      routeList == null
          ? 'SELECT id, at_node, valid_to_lo, valid_to_hi FROM master.archive_line WHERE at_node IN ($marks) ORDER BY rowid'
          // 한 역에서 갈라지던 열람 전용 노선이 여럿이면 ID 순이다. 화면의 분기 줄이 이 차례로 놓인다
          : 'SELECT id, at_node, valid_to_lo, valid_to_hi FROM master.archive_line WHERE at_node IN ($marks) AND id IN '
              '(SELECT archive_line_id FROM master.archive_branch WHERE route_id IN ($routeMarks)) ORDER BY id',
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
          closedYear: _closedYear(row),
        ),
    ];
  }

  /// 열람 전용 항목이 놓인 자리. 역이면 그 계통과 앞 역, 노선이면 갈라지는 역이다.
  ///
  /// 앞 역도 열람 전용이면(사슬로 이어진 역) 지도에 있는 역이 아니다. 뒤 역, 그 열람 전용 노선이 갈라지는 역, 사슬을 따라가 처음 만나는 역의
  /// 차례로 찾는다.
  Future<Map<String, ArchivePlace>> archivePlaces(Iterable<String> ids) async {
    final list = ids.toSet().toList();
    if (list.isEmpty) return const {};
    final marks = sqlMarks(list.length);
    final variables = [for (final id in list) Variable.withString(id)];
    // 역과 노선을 한 문장으로 읽는다. 같은 ID면 노선 행이 뒤라 앞 것을 덮는다(두 문장으로 읽던 때와 같다)
    final rows = await _db.customSelect(
      'WITH RECURSIVE chain(id, back, hop, node) AS ('
      'SELECT id, 0, 0, after_id FROM master.archive_stop WHERE id IN ($marks) '
      'UNION ALL SELECT id, 1, 0, before_id FROM master.archive_stop WHERE id IN ($marks) '
      'UNION ALL SELECT c.id, c.back, c.hop + 1, CASE c.back WHEN 0 THEN s.after_id ELSE s.before_id END '
      'FROM chain c JOIN master.archive_stop s ON s.id = c.node WHERE c.hop < $_chainHops), '
      'met AS (SELECT * FROM chain WHERE node IS NOT NULL AND node NOT IN (SELECT id FROM master.archive_stop)) '
      'SELECT 0 AS line, s.id, s.valid_from_lo, s.valid_from_hi, s.valid_to_lo, s.valid_to_hi, s.route_id, coalesce('
      '(SELECT node FROM met WHERE met.id = s.id AND hop = 0 ORDER BY back LIMIT 1), '
      '(SELECT at_node FROM master.archive_line l WHERE l.id = s.archive_line_id), '
      '(SELECT node FROM met WHERE met.id = s.id ORDER BY hop, back LIMIT 1)) AS node '
      'FROM master.archive_stop s WHERE s.id IN ($marks) '
      'UNION ALL SELECT 1, id, valid_from_lo, valid_from_hi, valid_to_lo, valid_to_hi, NULL, at_node '
      'FROM master.archive_line WHERE id IN ($marks) ORDER BY line',
      variables: [...variables, ...variables, ...variables, ...variables],
    ).get();
    String? year(String lo, String hi) => switch (lo == NetPeriod.minDate || hi == DateSpan.maxDate ? '?' : yearLabel(lo, hi)) {
          '?' => null,
          final label => label,
        };
    return {
      for (final row in rows)
        row.read<String>('id'): ArchivePlace(
          routeId: row.readNullable<String>('route_id'),
          node: row.readNullable<String>('node'),
          openYear: year(row.read('valid_from_lo'), row.read('valid_from_hi')),
          closeYear: year(row.read('valid_to_lo'), row.read('valid_to_hi')),
        ),
    };
  }

  /// 열람 전용 항목의 이름. [languages]를 주면 그 언어 순서로 고른다(감사 렌더는 일본어판과 같은 `['ja']`, 10회차 G1 chubu_2-011)
  Future<Map<String, String>> archiveNames(Iterable<String> ids, {List<String>? languages}) async {
    final list = ids.toSet().toList();
    final grouped = await _nameRows('archive', list);
    final floor = await _floor();
    return {for (final id in list) id: ?_pick(grouped[id], languages ?? this.languages, floor: floor)};
  }

  /// 열람 전용 항목이 없어진 해. 해를 하나로 말할 수 없으면 `?`다.
  String _closedYear(QueryRow row) {
    final hi = row.read<String>('valid_to_hi');
    return hi == DateSpan.maxDate ? '?' : yearLabel(row.read('valid_to_lo'), hi);
  }
}

/// 열람 전용 역의 사슬을 따라가는 상한. 자료가 고리로 이어져도 멈춘다.
const _chainHops = 64;

/// 순위를 매긴 결과: 순위, 맞음새와 상태([PackReader._tier]), 길이, 색인 차례. 앞의 넷이 [PackReader._byRank]의 차례다.
typedef _Ranked = (int, int, int, int, SearchHit);

/// 찾기 후보의 이름 행·별칭 행·기본 이름 행 ([PackReader._searchRows]).
typedef _SearchRead = ({
  Map<(String, String), List<_SearchName>> names,
  Map<(String, String), List<({String lang, String text, bool old})>> aliases,
  Map<(String, String), Map<String, List<NameRow>>> rows,
});

/// 구간 찾는 말의 대상 노선과 구간 하나.
typedef _SectionTarget = ({String lineId, String from, String to});

/// 찾기 후보의 이름 행 하나.
final class _SearchName {
  const _SearchName({
    required this.lang,
    required this.text,
    required this.kana,
    required this.lineId,
    required this.routeId,
    required this.ended,
    required this.span,
  });

  final String lang;
  final String text;
  final String? kana;
  final String? lineId;
  final String? routeId;

  /// 끝난 기간 행(옛 이름)인가.
  final bool ended;

  /// 기간의 표시(같은 기간의 다른 언어 행을 찾는 열쇠).
  final String span;
}
