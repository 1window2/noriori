import 'dart:convert';
import 'dart:typed_data';
import '../backup/backup_codec.dart';
import '../date/date_rules.dart';
import '../date/date_span.dart';
import '../date/period.dart';
import '../ids.dart';
import '../name/name_lookup.dart';
import '../network/leg_line.dart';
import '../network/network.dart';
import '../network/network_data.dart';
import '../network/route_resolver.dart';
import '../records/record.dart';
import 'cp932.dart';
import 'csv_import.dart';
import 'noritsubushi_csv.dart';

const _compatColumns = ['会社名', '路線名', '乗車開始駅', '乗車終了駅', '乗車キロ', '乗車日'];
const _commentColumn = 'コメント';
const _noDate = '0000-00-00';

/// 전체판에는 수정 시각이 없다. 수정 내용의 복원은 JSON이 맡으므로 어떤 백업에도 진다 (DESIGN §10.2).
const _beforeAnyBackup = 0;
const _fullColumns = [
  'ride_id',
  'leg_seq',
  'type',
  'line_id',
  'route_id',
  'from_node',
  'to_node',
  'date_input',
  'resolve_as_of',
  'resolve_unknown',
  'direction',
  'from_alighted',
  'to_alighted',
  'transfer_nodes',
  'service_id',
  'node_id',
  'created_at',
  'dataset_version',
];

/// 내보내기에 쓰는 일본어 공식명 (DESIGN §10.3).
final class ExportNames {
  const ExportNames({
    required this.operators,
    required this.lines,
    required this.routes,
    required this.nodes,
    this.routeStations = const {},
    this.nodeRows = const {},
    this.nodeAliases = const {},
    this.routeNames = const {},
    this.services = const {},
  });

  final Map<String, String> operators;
  final Map<String, String> lines;

  /// 노리츠부시 방식의 괄호 노선명. 없으면 공식명이다.
  final Map<String, String> routes;
  final Map<String, String> nodes;

  /// 계통 한정 역 대응을 거꾸로 쓴 것: 계통 ID → 노드 ID → 노리츠부시 역 이름(가져오기 대응표 stations와 짝, 5회차 2026-11-24)
  final Map<String, Map<String, String>> routeStations;

  /// 역의 기간·노선별 이름. 그 계통에서 마지막으로 영업한 날의 이름으로 적는다.
  final Map<String, List<NameRow>> nodeRows;

  /// 노리츠부시가 다르게 적는 역 이름(`難波`, `我孫子`).
  final Map<String, String> nodeAliases;

  /// 계통의 노리츠부시 노선명을 쓸 차례대로. 괄호가 구간이면(`根室本線 (新得～根室)`) 탄 구간이 드는 이름을 쓴다.
  final Map<String, List<String>> routeNames;

  /// 노리츠부시가 한 노선으로 적는 운행 계통의 이름(대응표). 그 운행 계통으로 탄 기록은 한 행이다.
  final Map<String, String> services;
}

/// 호환판 한 행.
final class CompatRow {
  const CompatRow({
    required this.company,
    required this.line,
    required this.from,
    required this.to,
    required this.meters,
    required this.date,
    this.comment,
  });

  final String company;
  final String line;
  final String from;
  final String to;
  final int meters;
  final String date;
  final String? comment;
}

/// 내보낼 바이트. CP932에 없는 글자가 있으면 알리고 UTF-8로 저장한다 (DESIGN §10.3).
final class CsvBytes {
  const CsvBytes(this.bytes, {required this.fellBack});

  final Uint8List bytes;
  final bool fellBack;
}

String _cell(Object? value) {
  final text = value?.toString() ?? '';
  final quote = text.contains(RegExp('[",\n\r]'));
  return quote ? '"${text.replaceAll('"', '""')}"' : text;
}

/// 사람이 적었거나 가져온 파일에서 온 글 칸. 날짜·수·ID처럼 앱이 만든 칸에는 쓰지 않는다
/// 만든 시각. 백업과 같은 범위만 받는다.
int _created(String? text) {
  final value = int.parse(text ?? '0');
  if (value < 0 || value > maxRecordStamp) throw FormatException('시각이 범위 밖이다', text);
  return value;
}

String? _text(String? value) => value == null ? null : guardCsvCell(value);

String _line(Iterable<Object?> cells) => '${cells.map(_cell).join(',')}\n';

String _km(int meters) => (meters / 1000).toStringAsFixed(1);

/// 호환판 한 행이 되는 구간.
final class _Piece {
  const _Piece(this.company, this.line, this.route, this.from, this.to, this.meters, this.day, this.edges, this.fromLabel, this.toLabel, {String? lastRoute})
      : lastRoute = lastRoute ?? route;

  final String company;
  final String line;
  final String route;

  /// 합친 구간의 끝이 있는 계통.
  final String lastRoute;
  final String from;
  final String to;
  final int meters;
  final String day;
  final List<String> edges;
  final String fromLabel;
  final String toLabel;

  /// 다음 구간이 이어지는 한 행인가. 되돌아간 구간은 합치지 않는다.
  /// [named]는 노리츠부시가 두 계통을 한 노선명으로 적는다는 뜻이다(桟橋線 = 駅前線 + 桟橋線).
  bool continues(_Piece next, {required bool service, required bool named}) =>
      edges.isNotEmpty &&
      next.edges.isNotEmpty &&
      day == next.day &&
      (service || (to == next.from && company == next.company && (named || line == next.line && route == next.route))) &&
      !next.edges.any(edges.contains);

  _Piece join(_Piece next) => _Piece(company, line, route, from, next.to, meters + next.meters, day, [...edges, ...next.edges], fromLabel, next.toLabel,
      lastRoute: next.lastRoute);
}

final class CsvExporter {
  CsvExporter(this.network, this.names) : _resolver = RouteResolver(network);

  final Network network;
  final ExportNames names;
  final RouteResolver _resolver;

  Expansion _expand(Ride ride, RideLeg leg) {
    final raw = ride.dateInput;
    final asOf = leg.resolveAsOf;
    return _resolver.record(
      leg.routeId.value,
      leg.fromNode.value,
      leg.toNode.value,
      date: raw == null ? null : DateSpan.parse(raw),
      direction: leg.direction,
      asOf: asOf == null ? null : DateSpan.parse(asOf),
      resolveUnknown: leg.resolveUnknown,
    );
  }

  /// 탄 구간의 노리츠부시 노선명. 괄호가 구간인 이름은 그 구간 안에서만 쓴다
  /// 노리츠부시의 괄호는 반각이고 앞을 띈다.
  ///
  /// 이 판이 모르는 노선·계통이면(못 맞춘 가져오기 행, 사라진 ID) 저장할 때의 이름표 [label]을 그대로 적는다.
  /// 역 칸이 [_node]로 이름표에 내려가는 것과 같다. ID 글자(`unmatched`)를 노선 칸에 적지 않는다.
  String _lineName(String lineId, String routeId, String from, String to, {String label = ''}) {
    final known = _nameOf(lineId, routeId, from, to);
    if (known == null) return label.isEmpty ? lineId : label;
    return known.replaceAll(RegExp(' ?（'), ' (').replaceAll('）', ')');
  }

  /// 다른 노선의 두 구간을 노리츠부시가 같은 노선명으로 적는가 (대응표, DESIGN §10.2)
  bool _oneName(_Piece a, _Piece b) =>
      a.line != b.line && switch (_nameOf(a.line, a.route, a.from, a.to)) { final name? => name == _nameOf(b.line, b.route, b.from, b.to), null => false };

  String? _nameOf(String lineId, String routeId, String from, String to) {
    // 계통의 노선이 아닌 조각(이관 뒤 옛 계통 위의 새 노선 구간)은 계통 이름(江差線)이 아니라 그 노선 이름이다 (그날 설계 §4.4)
    if (network.routes[routeId] case final route? when route.lineId != lineId) return names.lines[lineId];
    for (final name in names.routeNames[routeId] ?? const <String>[]) {
      final span = _span(name, routeId);
      if (span == null) return name;
      final (lo, hi) = span;
      if ([from, to].every((node) => _seqs(routeId, node).any((seq) => lo <= seq && seq <= hi))) return name;
    }
    return names.routes[routeId] ?? names.lines[lineId];
  }

  /// 노리츠부시에서 가져온 기록의 파일 원문 한 행에서 읽은 칸. 원문이 없거나 그 모양이 아니면 null이다.
  ///
  /// 펼치지 못한 가져온 기록은 이 칸을 그대로 내보낸다: 못 맞춘 행은 사용자가 나중에 손볼 행인데
  /// 내보내기 한 번에 회사·노선·거리가 사라지면 안 되고, 다시 가져오면 같은 ID여야 한다([csvRideKey]의 재료가 이 글이다).
  /// 날짜와 코멘트는 앱에서 고칠 수 있으므로 원문이 아니라 기록의 값을 쓴다.
  ({String company, String line, String from, String to, int meters})? _rawCells(Ride ride) {
    final raw = ride.importRaw;
    if (raw == null || !(ride.importSource ?? '').startsWith(importSourceNoritsubushi)) return null;
    final fields = csvRows(raw).firstOrNull;
    if (fields == null || fields.length < _compatColumns.length || fields.take(4).any((field) => field.trim().isEmpty)) return null;
    final km = double.tryParse(fields[4].trim());
    return (
      company: fields[0].trim(),
      line: fields[1].trim(),
      from: fields[2].trim(),
      to: fields[3].trim(),
      meters: km == null || !km.isFinite ? 0 : (km * 1000).round(),
    );
  }

  Iterable<int> _seqs(String routeId, String node) =>
      [for (final stop in network.stops(routeId)) if (stop.node == node) stop.seq];

  /// 이름의 괄호가 그 계통의 두 역이면 그 사이의 순번.
  (int, int)? _span(String name, String routeId) => _spans['$routeId\u0000$name'] ??= () {
        final inner = RegExp(r'[(（]([^)）]*)[)）]$').firstMatch(name)?.group(1);
        final ends = inner?.split(RegExp('[～〜・-]'));
        if (ends == null || ends.length != 2) return null;
        final seqs = [
          for (final end in ends)
            [
              for (final stop in network.stops(routeId))
                if (importStationKeys(_station(routeId, stop.node, '')).contains(importKey(end))) stop.seq,
            ].firstOrNull,
        ].nonNulls.toList()
          ..sort();
        return seqs.length == 2 ? (seqs.first, seqs.last) : null;
      }();
  final Map<String, (int, int)?> _spans = {};

  String _node(String id, String label) => names.nodes[id] ?? label;

  /// 그 계통에서 노리츠부시가 쓰는 역 이름. 계통 한정 대응이 먼저이고, 다음은 그 노선이 그 구간에서 그 역에 선 마지막 날의 이름이다
  /// (지금 서면 지금 이름, 끝난 구간은 끝난 때의 이름: 二俣線의 遠江二俣). 표기만 다른 역은 노리츠부시의 표기다.
  String _station(String routeId, String id, String label, {String lineId = '', List<String> edges = const []}) {
    final fixed = names.routeStations[routeId]?[id];
    if (fixed != null) return fixed;
    final last = _lastDay(routeId, id, lineId, edges);
    final rows = names.nodeRows[id] ?? const [];
    final then = last == null ? null : pickName(rows, lineId: network.routes[routeId]?.lineId, date: last, floor: network.floorDate);
    // 노리츠부시는 仮乗降場을 `興津(仮)`로 적는다
    return then == null || then == pickName(rows, floor: network.floorDate) ? names.nodeAliases[id] ?? _node(id, label) : then.replaceFirst(RegExp(r'仮乗降場$'), '(仮)');
  }

  /// 그 노선이 그 구간에서 그 역에 선 마지막 날. 지금도 서면 없다.
  String? _lastDay(String routeId, String node, String lineId, List<String> edges) {
    String? first(Iterable<String> days) => days.isEmpty ? null : days.reduce(earlier);
    String? last(Iterable<NetPeriod> periods) =>
        periods.isEmpty || periods.any((period) => !period.ended)
            ? null
            : periods.map((period) => period.toHi).reduce(later);
    final end = first([
      ?last([for (final stop in network.stops(routeId)) if (stop.node == node) stop.period]),
      for (final edge in edges) ...[
        ?network.endOf(edge),
        ?last([for (final attr in network.attrsOf(edge, lineId)) attr.period]),
      ],
    ]);
    return end == null ? null : dayBefore(end);
  }

  String _operatorOf(String edge, String lineId, DateSpan? date) {
    final rows = network.attrsOf(edge, lineId);
    if (rows.isEmpty) return '';
    final (attr, _) = network.attrOn(edge, lineId, date);
    // 그날의 회사를 모르면(날짜 모름 등) 그 구간을 마지막으로 맡은 회사다. 표의 마지막 행이 아니다
    return (attr ?? Network.attrAtEnd(rows, latest: true)!).operatorId;
  }

  /// 호환판은 (사업자, 노선, 계통)마다 한 행이다. 이어 탄 구간은 leg가 나뉘어도 한 행이고,
  /// 노리츠부시가 한 노선으로 적는 운행 계통(대응표)으로 탄 기록은 통째로 한 행이다.
  List<CompatRow> rows(Ride ride) {
    final raw = ride.dateInput;
    final span = raw == null ? null : DateSpan.parse(raw);
    final service = ride.serviceId == null ? null : names.services[ride.serviceId!.value];
    final pieces = <_Piece>[];
    final cells = _rawCells(ride);
    for (final leg in ride.legs) {
      final expansion = _expand(ride, leg);
      final day = !expansion.demoted && span != null && span.isDay ? raw! : _noDate;
      if (!expansion.saved || expansion.edges.isEmpty) {
        // 가져온 기록은 파일의 한 행이다. 펼치지 못한 구간이 있으면 구간으로 나누지 않고 그 행을 그대로 적는다
        if (cells != null) {
          final plain = span != null && span.isDay ? raw! : _noDate;
          final kept = plain == _noDate && raw != null ? dateLabel(raw, decade: (year) => '$year年代') : null;
          final comment = [?ride.note, ?kept].join(' ');
          return [
            CompatRow(company: cells.company, line: cells.line, from: cells.from, to: cells.to, meters: cells.meters, date: plain, comment: comment.isEmpty ? null : comment),
          ];
        }
        pieces.add(_Piece('', leg.lineId.value, leg.routeId.value, leg.fromNode.value, leg.toNode.value, 0, day, const [], leg.fromLabel, leg.toLabel));
        continue;
      }
      final ownerOf = {
        for (final part in expansion.legs)
          for (final edge in part.edges) edge: (part.lineId, part.routeId),
      };
      (String, String) owner(String edge) => ownerOf[edge] ?? (leg.lineId.value, leg.routeId.value);
      final nodes = expansion.nodes;
      var start = 0;
      for (var i = 0; i < expansion.edges.length; i++) {
        final edge = expansion.edges[i];
        final (line, route) = owner(edge);
        final company = _operatorOf(edge, line, expansion.date);
        final next = i + 1 < expansion.edges.length ? expansion.edges[i + 1] : null;
        if (next != null && owner(next) == (line, route) && _operatorOf(next, line, expansion.date) == company) continue;
        final edges = expansion.edges.sublist(start, i + 1);
        pieces.add(_Piece(
          company,
          line,
          route,
          // 한 바퀴처럼 노드 수가 다른 경로는 기록의 양 끝을 쓴다
          start < nodes.length ? nodes[start] : leg.fromNode.value,
          i + 1 < nodes.length ? nodes[i + 1] : leg.toNode.value,
          network.metersOf(edges, lineId: line, date: expansion.date),
          day,
          edges,
          leg.fromLabel,
          leg.toLabel,
        ));
        start = i + 1;
      }
    }
    final out = <_Piece>[];
    for (final piece in pieces) {
      if (out.isNotEmpty && out.last.continues(piece, service: service != null, named: _oneName(out.last, piece))) {
        out.add(out.removeLast().join(piece));
      } else {
        out.add(piece);
      }
    }
    // 펼치지 못한 구간의 노선 칸에 적을 저장 이름표(구간 → 이름표). 펼친 구간은 판의 이름을 쓴다
    final labels = {
      for (final leg in ride.legs) (leg.lineId.value, leg.routeId.value): leg.lineLabel,
    };
    return [
      for (final piece in out)
        () {
          // 연도만 아는 날짜는 코멘트 끝에 원래 값을 덧붙인다
          final kept = piece.day == _noDate && raw != null ? dateLabel(raw, decade: (year) => '$year年代') : null;
          final comment = [?ride.note, ?kept].join(' ');
          return CompatRow(
            company: names.operators[piece.company] ?? piece.company,
            line: service ?? _lineName(piece.line, piece.route, piece.from, piece.to, label: labels[(piece.line, piece.route)] ?? ''),
            from: _station(piece.route, piece.from, piece.fromLabel, lineId: piece.line, edges: piece.edges),
            to: _station(piece.lastRoute, piece.to, piece.toLabel, lineId: piece.line, edges: piece.edges),
            meters: piece.meters,
            date: piece.day,
            comment: comment.isEmpty ? null : comment,
          );
        }(),
    ];
  }

  /// 노리츠부시는 들어온 행을 모두 탄 기록으로 센다. [today]를 주면 그 뒤의 예정 기록(「곧 탈 구간」)은 적지 않는다.
  /// 뺀 건수는 [plannedCount]가 센다 (DESIGN §10.3).
  String compat(Iterable<Ride> rides, {String? today}) {
    final all = [
      for (final ride in rides)
        if (!ride.isDeleted && (today == null || !isPlannedInput(ride.dateInput, today))) ...rows(ride),
    ];
    final comments = all.any((row) => row.comment != null);
    final out = StringBuffer(_line([..._compatColumns, if (comments) _commentColumn]));
    for (final row in all) {
      out.write(
        _line([
          _text(row.company),
          _text(row.line),
          _text(row.from),
          _text(row.to),
          _km(row.meters),
          row.date,
          if (comments) _text(row.comment),
        ]),
      );
    }
    return out.toString();
  }

  /// 전체판은 leg마다 한 행이고 방문은 `type=visit` 행이다.
  String full(BackupContents contents) {
    final out = StringBuffer(_line([..._compatColumns, _commentColumn, ..._fullColumns]));
    for (final ride in contents.rides) {
      if (ride.isDeleted) continue;
      for (final leg in ride.legs) {
        final expansion = _expand(ride, leg);
        final raw = ride.dateInput;
        final day = !expansion.demoted && raw != null && DateSpan.parse(raw).isDay ? raw : _noDate;
        final edge = expansion.edges.firstOrNull;
        final company = edge == null
            ? ''
            : _operatorOf(edge, leg.lineId.value, expansion.date);
        // 가져온 한 구간 기록을 펼치지 못하면 읽는 칸은 파일의 원문이다(호환판과 같다). 그 밖에는 판의 이름이고, 모르는 노선은 저장 이름표다
        final cells = ride.legs.length == 1 && (!expansion.saved || expansion.edges.isEmpty) ? _rawCells(ride) : null;
        out.write(
          _line([
            _text(cells?.company ?? names.operators[company] ?? company),
            // 읽는 칸은 펼침의 그날 화면 노선이다(이관 뒤 1.0.4 꼴 입력 江差線 → 道南いさりび). ID 칸은 입력 그대로다
            _text(cells?.line ??
                _lineName(
                  expansion.legs.isEmpty
                      ? leg.lineId.value
                      : legLineOf(network, expansion, leg.routeId.value, network.rideDate(expansion.date)).shown,
                  leg.routeId.value,
                  leg.fromNode.value,
                  leg.toNode.value,
                  label: leg.lineLabel,
                )),
            _text(cells?.from ?? _station(leg.routeId.value, leg.fromNode.value, leg.fromLabel)),
            _text(cells?.to ?? _station(leg.routeId.value, leg.toNode.value, leg.toLabel)),
            _km(cells?.meters ?? expansion.meters ?? 0),
            day,
            _text(ride.note),
            ride.rideId.value,
            leg.seq,
            'ride',
            leg.lineId.value,
            leg.routeId.value,
            leg.fromNode.value,
            leg.toNode.value,
            raw,
            leg.resolveAsOf,
            leg.resolveUnknown,
            leg.direction,
            ride.fromAlighted,
            ride.toAlighted,
            ride.transferNodes.map((node) => node.value).join('|'),
            ride.serviceId?.value,
            null,
            ride.createdAt,
            ride.datasetVersion,
          ]),
        );
      }
    }
    for (final visit in contents.visits) {
      if (visit.isDeleted) continue;
      final raw = visit.dateInput;
      out.write(
        _line([
          '',
          '',
          _text(_node(visit.nodeId.value, visit.nodeLabel)),
          '',
          '',
          raw != null && DateSpan.parse(raw).isDay ? raw : _noDate,
          _text(visit.note),
          visit.visitId.value,
          0,
          'visit',
          null,
          null,
          null,
          null,
          raw,
          null,
          null,
          null,
          null,
          null,
          null,
          null,
          visit.nodeId.value,
          visit.createdAt,
          null,
        ]),
      );
    }
    return out.toString();
  }
}

/// 호환판에서 빠지는 예정 기록의 수. 화면이 「예정 n건 제외」로 알린다.
int plannedCount(Iterable<Ride> rides, {required String today}) =>
    rides.where((ride) => !ride.isDeleted && isPlannedInput(ride.dateInput, today)).length;

/// 호환판은 CP932다. 못 적는 글자가 있으면 BOM 붙은 UTF-8로 내려간다.
CsvBytes compatBytes(String text) {
  final bytes = encodeCp932(text);
  return bytes == null ? fullBytes(text, fellBack: true) : CsvBytes(bytes, fellBack: false);
}

/// 전체판은 BOM 붙은 UTF-8이다.
CsvBytes fullBytes(String text, {bool fellBack = false}) => CsvBytes(
      Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode(text)]),
      fellBack: fellBack,
    );

/// noriori 전체판인가. 헤더로 구분한다 (DESIGN §10.2).
bool isFullCsv(String text) {
  final rows = csvRows(text);
  return rows.isNotEmpty && rows.first.contains('ride_id');
}

/// 전체판을 원본으로. 없는 `ride_id`만 들어오도록 병합으로 넣는다. 이름은 다시 맞추지 않는다.
BackupContents parseFullCsv(String text, {required String deviceId}) {
  final rows = csvRows(text);
  if (rows.isEmpty) throw const FormatException('빈 파일이다');
  final header = rows.first;
  final at = {for (final (index, name) in header.indexed) name: index};
  if (!at.containsKey('ride_id')) throw const FormatException('전체판이 아니다');
  String? cell(List<String> row, String name) {
    final index = at[name];
    if (index == null || index >= row.length || row[index].isEmpty) return null;
    return row[index];
  }

  // 표 계산 앱은 다시 저장할 때 true·false를 TRUE·FALSE로 바꾼다. 모르는 글은 칸이 빈 것과 같다
  bool flag(List<String> row, String name, {required bool orElse}) => switch (cell(row, name)?.trim().toLowerCase()) {
        'true' => true,
        'false' => false,
        _ => orElse,
      };

  final legs = <String, List<(List<String>, RideLeg)>>{};
  final visits = <Visit>[];
  for (final (index, row) in rows.indexed.skip(1)) {
    // 파일의 몇째 행인지(머리 행이 1). 손으로 고친 파일에서 틀린 행을 찾을 수 있게 오류에 적는다
    final at = index + 1;
    if (row.length != header.length) throw FormatException('열 수가 다르다: $at행');
    final id = cell(row, 'ride_id') ?? (throw FormatException('ride_id가 없다: $at행'));
    final created = _created(cell(row, 'created_at'));
    if (cell(row, 'type') == 'visit') {
      visits.add(
        Visit(
          visitId: VisitId(id),
          // 빈 노드의 방문은 어느 역인지 알 수 없다
          nodeId: NodeId(cell(row, 'node_id') ?? (throw FormatException('방문의 node_id가 비었다: $at행'))),
          nodeLabel: cell(row, '乗車開始駅') ?? '',
          nodeExplicit: true,
          createdAt: created,
          updatedAt: _beforeAnyBackup,
          deviceId: deviceId,
          dateInput: fileDate(cell(row, 'date_input')),
          note: cell(row, _commentColumn),
        ),
      );
      continue;
    }
    // 구간 칸도 날짜·ID와 같이 꼴을 본다: 차례 번호는 0 이상, 방향은 두 값, 경로 기준일은 하루 (9회차 4차 점검 R4B-11).
    // 틀린 값을 그대로 넣으면 저장은 되고 뒤의 해석·내보내기가 그 값을 날짜로 읽다 던진다
    final seq = int.parse(cell(row, 'leg_seq') ?? '0');
    if (seq < 0) throw FormatException('leg_seq가 음수다: $at행');
    final direction = cell(row, 'direction');
    if (direction != null && direction != seqUp && direction != seqDown) throw FormatException('direction을 읽을 수 없다: $at행', direction);
    final String? asOf;
    try {
      asOf = fileDate(cell(row, 'resolve_as_of'));
    } on FormatException catch (error) {
      throw FormatException('resolve_as_of를 읽을 수 없다: $at행', error.source);
    }
    if (asOf != null && !DateSpan.parse(asOf).isDay) throw FormatException('resolve_as_of가 하루가 아니다: $at행', asOf);
    (legs[id] ??= []).add((
      row,
      RideLeg(
        seq: seq,
        lineId: LineId(cell(row, 'line_id') ?? ''),
        routeId: RouteId(cell(row, 'route_id') ?? ''),
        fromNode: NodeId(cell(row, 'from_node') ?? ''),
        toNode: NodeId(cell(row, 'to_node') ?? ''),
        direction: direction,
        resolveAsOf: asOf,
        resolveUnknown: flag(row, 'resolve_unknown', orElse: false),
        lineLabel: cell(row, '路線名') ?? '',
        fromLabel: cell(row, '乗車開始駅') ?? '',
        toLabel: cell(row, '乗車終了駅') ?? '',
      ),
    ));
  }
  return BackupContents(
    trips: const [],
    visits: visits,
    rides: [
      for (final MapEntry(:key, :value) in legs.entries)
        () {
          // 표 계산 앱에서 행을 정렬해 저장한 파일도 구간 순서는 leg_seq다. 겹치는 번호와 빈 ID는 파일이 잘못된 것이다(9회차 점검 A21)
          value.sort((a, b) => a.$2.seq.compareTo(b.$2.seq));
          for (var i = 0; i < value.length; i++) {
            final leg = value[i].$2;
            if (i > 0 && leg.seq == value[i - 1].$2.seq) throw FormatException('leg_seq가 겹친다: $key');
            if (leg.lineId.value.isEmpty || leg.routeId.value.isEmpty || leg.fromNode.value.isEmpty || leg.toNode.value.isEmpty) {
              throw FormatException('구간의 ID가 비었다: $key');
            }
          }
          final row = value.first.$1;
          final created = _created(cell(row, 'created_at'));
          final transfers = cell(row, 'transfer_nodes');
          final service = cell(row, 'service_id');
          return Ride(
            rideId: RideId(key),
            legs: [for (final (_, leg) in value) leg],
            datasetVersion: cell(row, 'dataset_version') ?? '',
            createdAt: created,
            updatedAt: _beforeAnyBackup,
            deviceId: deviceId,
            dateInput: fileDate(cell(row, 'date_input')),
            note: cell(row, _commentColumn),
            serviceId: service == null ? null : ServiceId(service),
            transferNodes: [
              if (transfers != null)
                for (final node in transfers.split('|')) NodeId(node),
            ],
            fromAlighted: flag(row, 'from_alighted', orElse: true),
            toAlighted: flag(row, 'to_alighted', orElse: true),
          );
        }(),
    ],
  );
}
