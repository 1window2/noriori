import '../date/period.dart';
import 'line_emblem.dart';
import 'line_hues.dart';

/// 경로 표시의 노선 기호 한 행 (팩 `line_mark`·`service_mark`, DESIGN §2.7 「노선 기호」).
/// 색은 여기 없고 [LineHues]에 있다.
///
/// [routeId]가 없으면 노선(계통) 전체 행, 있으면 그 계통 위 [fromNode]–[toNode] 사이 구간 행이다.
final class RouteMark {
  const RouteMark({
    required this.owner,
    this.routeId,
    this.fromNode,
    this.toNode,
    this.period = NetPeriod.always,
    this.code,
    this.shape,
    this.emblem,
    this.wide = false,
    this.badge = false,
  });

  /// 노선 ID 또는 운행 계통 ID.
  final String owner;
  final String? routeId;
  final String? fromNode;
  final String? toNode;
  final NetPeriod period;

  /// 노선 기호 글자(「JY」「M」). [emblem]까지 없는 구간 행은 그 구간에 기호가 없다는 뜻이다(노선 전체 행의 기호를 가림).
  /// 글자 없는 그림 기호(신칸센)의 행은 이 칸이 비고 [emblem]만 있다.
  final String? code;

  /// 기호 꼴(꼴 어휘 JSON 글: frame·style·ring·ink·band·fill·aspect). null이면 공통 배지다.
  /// 노선 기호 꼴을 막은 운영사의 행은 팩에서 이미 비어 있다 (`data/overrides/badge_policy.json`).
  final String? shape;

  /// 이 행의 기간에 쓰던 노선 기호 그림. 없으면 [code]·[shape]로 그리는 글자 배지다. 그림이 쓰이기 전의 행에는 없다.
  final LineEmblem? emblem;

  /// 노선 총칭인 넓은 계통(常磐線 등). 구간 계통 이름·기호를 고를 때 뺀다 (DESIGN §2.7·§6.1).
  final bool wide;

  /// 역 찾기 줄에 운행 계통 기호와 나란히 다는 노선 구간 행인가(팩 `line_mark.badge`, 스키마 7). 계통이 아닌 안내 구간의
  /// 기호다(予讃線 向井原–伊予大洲 S). 고르는 규칙은 [RouteMarks.lineOver]·[RouteMarks.sectionsAt]에 있다.
  final bool badge;

  /// 구간 행인가.
  bool get isSection => routeId != null;

  /// 기호가 있는가. 글자 기호이거나 글자 없는 그림 기호다.
  bool get hasMark => markKey != null;

  /// 어느 기호인지 가리는 값: 글자, 글자 없는 기호면 그림의 ID. 비교에만 쓰고 화면이나 낭독에 내보내지 않는다.
  String? get markKey => code ?? emblem?.id;

  @override
  bool operator ==(Object other) =>
      other is RouteMark &&
      other.owner == owner &&
      other.routeId == routeId &&
      other.fromNode == fromNode &&
      other.toNode == toNode &&
      other.period == period &&
      other.code == code &&
      other.shape == shape &&
      other.emblem == emblem &&
      other.wide == wide &&
      other.badge == badge;

  @override
  int get hashCode => Object.hash(owner, routeId, fromNode, toNode, period, code, shape, emblem, wide, badge);

  @override
  String toString() => 'RouteMark($owner${isSection ? ' $routeId $fromNode–$toNode' : ''} $period'
      '${code == null ? '' : ' $code'}${emblem == null ? '' : ' $emblem'})';
}

/// 팩의 두 표를 한 번 읽어 쥔 것. 그날 기준·구간 단위로 행을 고른다.
///
/// 고르는 규칙 (DESIGN §2.9·§6.1)
/// - 그날([day])에 맞는 기간 행을 고르고(확실한 행이 아마인 행보다 먼저), 맞는 행이 없거나 날짜를 모르면 열린 기간 행,
///   그것도 없으면 가장 늦게 시작한 행이다.
/// - 기호·꼴·그림은 그날 행이 맞을 때만 쓴다. 날짜를 주었는데 맞는 행이 없으면 기호가 없다(기호 도입 전 날짜에 지금 기호가 새지 않게). 날짜를 모르면 열린 기간 행을 그대로 쓴다.
/// - 구간을 주면 그 구간의 칸(이웃한 두 순번)마다 그 칸을 덮는 구간 행이 노선 전체 행보다 먼저다. 날짜를 주었으면 그날 맞는 구간 행만
///   보고, 없으면 노선 전체 행을 쓴다. 구간 전체에 걸친 서로 다른 행을 구간 순서대로 돌려준다(하나면 그 기호로 정해진 것, 여럿이면 화면이 칩만 그림).
/// - 안내 구간 행([RouteMark.badge])의 기호는 구간 전체를 덮을 때만 남긴다: 일부만 지나는 구간에 그 기호가 붙지 않게 한다. 남길 기호가 없으면 노선 전체 행의 기호(近江鉄道 OR)를 그대로 쓴다. 역 하나에 다는 것은 [sectionsAt]이다.
final class RouteMarks {
  RouteMarks({
    Iterable<RouteMark> lines = const [],
    Iterable<RouteMark> services = const [],
    this.seqs = const {},
    LineHues? hues,
  })  : _lines = _group(lines),
        _services = _group(services),
        hues = hues ?? LineHues.empty;

  /// 노선·계통의 색.
  final LineHues hues;

  /// 행이 없는 것. 색·기호 표가 빈 팩·시험의 기본값이다.
  static final empty = RouteMarks();

  final Map<String, List<RouteMark>> _lines;
  final Map<String, List<RouteMark>> _services;

  /// 구간 행이 가리키는 계통의 노드 → 순번(한 노드가 여러 번 서는 고리 계통은 여럿).
  final Map<String, Map<String, List<int>>> seqs;

  static Map<String, List<RouteMark>> _group(Iterable<RouteMark> rows) {
    final out = <String, List<RouteMark>>{};
    for (final row in rows) {
      (out[row.owner] ??= []).add(row);
    }
    return out;
  }

  bool get isEmpty => _lines.isEmpty && _services.isEmpty;

  /// 노선 전체 행 가운데 그날의 행.
  RouteMark? line(String lineId, {String? day}) => _pick(_whole(_lines[lineId]), day);

  /// 운행 계통 전체 행 가운데 그날의 행.
  RouteMark? service(String serviceId, {String? day}) => _pick(_whole(_services[serviceId]), day);

  /// 노선의 [routeId] 위 [from]–[to] 구간에 걸친 행들(구간 순서, 겹침 없음). 행이 없으면 빈 목록이다.
  List<RouteMark> lineOver(String lineId, {required String routeId, required String from, required String to, String? day}) =>
      _over(_lines[lineId], routeId, from, to, day);

  /// 운행 계통의 [routeId] 위 [from]–[to] 구간에 걸친 행들.
  List<RouteMark> serviceOver(String serviceId, {required String routeId, required String from, required String to, String? day}) =>
      _over(_services[serviceId], routeId, from, to, day);

  /// 구간 전체를 덮는 하나의 기호. 노선 [lineId]와 계통 [serviceIds]의 행을 함께 본다. 구간에 걸친 기호가 하나뿐이고 그 기호의
  /// 행들이 구간의 모든 칸을 덮을 때만 있다. 일부만 덮으면(東京→米原의 CA는 熱海부터) 구간의 기호가 아니다.
  /// 기호 그림은 그 행들의 값이 하나일 때만 준다(그림이 없는 행이 섞이면 글자 배지). 글자 없는 기호면 code가 null이고 emblem이 있다.
  ({String? code, String? shape, LineEmblem? emblem})? badgeOver({
    String? lineId,
    Iterable<String> serviceIds = const [],
    required String routeId,
    required String from,
    required String to,
    String? day,
  }) {
    final layers = [
      if (lineId != null) _cells(_lines[lineId], routeId, from, to, day),
      for (final id in serviceIds) _cells(_services[id], routeId, from, to, day),
    ];
    final keys = {for (final cells in layers) for (final row in cells) ?row?.markKey};
    if (keys.length != 1) return null;
    final key = keys.single;
    // 한 칸짜리는 구간 전체를 말한다(노선 전체 행)
    final length = layers.fold(0, (most, cells) => cells.length > most ? cells.length : most);
    for (var i = 0; i < length; i++) {
      if (!layers.any((cells) => cells[cells.length == 1 ? 0 : i]?.markKey == key)) return null;
    }
    final rows = [for (final cells in layers) for (final row in cells) if (row?.markKey == key) row!];
    final shapes = {for (final row in rows) ?row.shape};
    final emblems = {for (final row in rows) row.emblem};
    return (
      code: rows.first.code,
      shape: shapes.firstOrNull,
      emblem: emblems.length == 1 ? emblems.single : null,
    );
  }

  /// 역 [nodes] 하나라도 드는 구간 행 전부(안내 구간인지 가리지 않음, 행의 차례 그대로). [owner]는 노선이나 운행 계통이다. 그날인지 확실하지 않은
  /// 행은 기호가 없다. 역 줄의 기호와 역 번호의 기호 그림을 찾을 때 쓴다:
  /// 山陽本線은 岡山에서 S와 W가 만난다.
  List<RouteMark> sectionsAt(String owner, Iterable<String> nodes, {required String day}) =>
      _sectionsAt(_lines[owner] ?? _services[owner] ?? const [], nodes, day);

  /// 노선·운행 계통 [owner]가 역 [nodes]에서 쓰는 기호 행 전부. 전체 행과 역을 덮는 구간 행들이고, 기호가 없는 행은 뺀다.
  /// 안내 구간([RouteMark.badge])이 아닌 구간의 안쪽에서는 구간 행이 전체 행을 갈음한다. 검색의 역 줄과 역 상세가 같은 값을 본다.
  List<RouteMark> marksAt(String owner, Iterable<String> nodes, {required String day}) {
    final whole = line(owner, day: day) ?? service(owner, day: day);
    final sections = [for (final row in sectionsAt(owner, nodes, day: day)) if (row.hasMark) row];
    final replaced = sections.any((row) => !row.badge && insideSection(row, nodes));
    return [if (!replaced && whole != null && whole.hasMark) whole, ...sections];
  }

  /// 역 [nodes]가 구간 행 [row]의 두 끝 사이에 있는가(끝은 아님).
  bool insideSection(RouteMark row, Iterable<String> nodes) {
    final route = row.routeId;
    if (route == null) return false;
    final span = _span(route, row.fromNode!, row.toNode!);
    if (span == null) return false;
    return nodes.any((node) => seqs[route]?[node]?.any((at) => span.$1 < at && at < span.$2) ?? false);
  }

  List<RouteMark> _sectionsAt(List<RouteMark> rows, Iterable<String> nodes, String day) {
    final sections = <(String, String, String), List<RouteMark>>{};
    for (final row in rows) {
      if (row.isSection) (sections[(row.routeId!, row.fromNode!, row.toNode!)] ??= []).add(row);
    }
    return [
      for (final MapEntry(key: (route, from, to), value: rows) in sections.entries)
        if (_span(route, from, to) case (final lo, final hi)?)
          if (nodes.any((node) => seqs[route]?[node]?.any((at) => lo <= at && at <= hi) ?? false)) ?_dated(rows, day),
    ];
  }

  /// 넓은 계통인가(어느 행이든 표식이 있으면).
  bool wide(String serviceId) => _services[serviceId]?.any((row) => row.wide) ?? false;

  static List<RouteMark> _whole(List<RouteMark>? rows) => [for (final row in rows ?? const <RouteMark>[]) if (!row.isSection) row];

  /// 그날 맞는 행. 확실한 행 → 아마인 행(기호 없음. 바뀐 날이나 시작을 몰라 그날의 기호가 확실하지 않다). 맞는 행이 없으면 null.
  static RouteMark? _dated(List<RouteMark> rows, String day) {
    RouteMark? maybe;
    for (final row in rows) {
      final state = stateOnDay(day, row.period);
      if (state == PeriodState.yes) return row;
      if (state == PeriodState.maybe) maybe ??= row;
    }
    return maybe == null ? null : _bare(maybe);
  }

  /// 그날의 행(확실한 행 → 아마인 행). 날짜를 모르면 열린 기간 행 → 가장 늦게 시작한 행이다(행은 기간 순으로 들어온다).
  static RouteMark? _pick(List<RouteMark> rows, String? day) {
    if (day != null) return _dated(rows, day);
    return rows.where((row) => !row.period.ended).firstOrNull ?? rows.lastOrNull;
  }

  /// 기호·꼴·그림을 지운 행.
  static RouteMark _bare(RouteMark row) => RouteMark(
      owner: row.owner, routeId: row.routeId, fromNode: row.fromNode, toNode: row.toNode, period: row.period, wide: row.wide, badge: row.badge);

  /// 탄 구간에 걸친 안내 구간 행의 모습: 기호는 구간 전체를 덮으면([all]) 제 기호, 아니면 노선 전체 행 [whole]의 기호다.
  static RouteMark _guide(RouteMark row, RouteMark? whole, {required bool all}) {
    if (!row.badge || (all && row.hasMark)) return row;
    return RouteMark(
        owner: row.owner, routeId: row.routeId, fromNode: row.fromNode, toNode: row.toNode, period: row.period, //
        code: whole?.code, shape: whole?.shape, emblem: whole?.emblem, wide: row.wide, badge: true);
  }

  (int, int)? _span(String routeId, String a, String b) => spanOf(seqs, routeId, a, b);

  List<RouteMark> _over(List<RouteMark>? rows, String routeId, String from, String to, String? day) =>
      {for (final row in _cells(rows, routeId, from, to, day)) ?row}.toList();

  /// 구간의 칸(이웃한 두 순번)마다 그 칸의 행. 없으면 null이다. 구간 행이 없으면 구간 전체를 말하는 하나만 돌려준다.
  List<RouteMark?> _cells(List<RouteMark>? rows, String routeId, String from, String to, String? day) {
    if (rows == null || rows.isEmpty) return const [null];
    final whole = _pick(_whole(rows), day);
    final span = from == to ? null : _span(routeId, from, to);
    final sections = [
      if (span != null)
        for (final row in rows)
          if (row.routeId == routeId)
            if (_span(routeId, row.fromNode!, row.toNode!) case final range?)
              (row: _guide(row, whole, all: range.$1 <= span.$1 && span.$2 <= range.$2), lo: range.$1, hi: range.$2),
    ];
    if (span == null || sections.isEmpty) return [whole];
    final out = <RouteMark?>[];
    for (var i = span.$1; i < span.$2; i++) {
      // 이 칸(순번 i–i+1)을 덮는 구간 행이 노선 전체 행보다 먼저다. 날짜가 있으면 그날 맞는 구간 행만(없으면 노선 전체 행)
      final covering = [
        for (final s in sections)
          if (s.lo <= i && i + 1 <= s.hi) s.row,
      ];
      out.add(_pick(covering, day) ?? whole);
    }
    return out;
  }
}
