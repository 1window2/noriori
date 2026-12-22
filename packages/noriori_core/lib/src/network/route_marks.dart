import '../date/period.dart';
import 'line_emblem.dart';

/// 경로 표시의 식별 색·노선 기호 한 행 (팩 `line_color`·`service_color`, 팩 스키마 6·7,
/// docs/research/v1.1.0-route-display-design.md §5.4·§6.4·§7.1).
///
/// [routeId]가 없으면 노선(계통) 전체 행, 있으면 그 계통 위 [fromNode]–[toNode] 사이 구간 행이다.
final class RouteMark {
  const RouteMark({
    required this.owner,
    this.routeId,
    this.fromNode,
    this.toNode,
    this.period = NetPeriod.always,
    this.color,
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

  /// 식별 색 `0xRRGGBB`(불투명도 없음). 노선 행은 기호만 확인한 노선에, 계통 행은 기호·넓은 계통 표식만 있는 행에 없을 수 있다.
  final int? color;

  /// 노선 기호 글자(「JY」「M」). 없으면 색 칩만 그린다.
  final String? code;

  /// 기호 꼴(꼴 어휘 JSON 글: frame·style·ring·ink·band·fill·aspect). null이면 공통 배지다.
  /// 노선 기호 꼴을 막은 운영사의 행은 팩에서 이미 비어 있다 (`data/overrides/badge_policy.json`).
  final String? shape;

  /// 이 행의 기간에 쓰던 노선 기호 그림. 없으면 [code]·[shape]로 그리는 글자 배지다. 그림이 쓰이기 전의 행에는 없다.
  final LineEmblem? emblem;

  /// 노선 총칭인 넓은 계통(中央東線 등). 구간 계통 이름·기호를 고를 때 뺀다 (공통 설계 §2.7).
  final bool wide;

  /// 역 찾기 줄에 운행 계통 기호와 나란히 다는 노선 구간 행인가(팩 `line_color.badge`, 스키마 7). 계통이 아닌 안내 구간의
  /// 기호·색이다(予讃線 向井原–伊予大洲 S). 고르는 규칙은 [RouteMarks.lineOver]·[RouteMarks.badgesAt]에 있다.
  final bool badge;

  /// 구간 행인가.
  bool get isSection => routeId != null;

  @override
  bool operator ==(Object other) =>
      other is RouteMark &&
      other.owner == owner &&
      other.routeId == routeId &&
      other.fromNode == fromNode &&
      other.toNode == toNode &&
      other.period == period &&
      other.color == color &&
      other.code == code &&
      other.shape == shape &&
      other.emblem == emblem &&
      other.wide == wide &&
      other.badge == badge;

  @override
  int get hashCode => Object.hash(owner, routeId, fromNode, toNode, period, color, code, shape, emblem, wide, badge);

  @override
  String toString() => 'RouteMark($owner${isSection ? ' $routeId $fromNode–$toNode' : ''} $period'
      '${color == null ? '' : ' #${color!.toRadixString(16).padLeft(6, '0')}'}${code == null ? '' : ' $code'}${emblem == null ? '' : ' $emblem'})';
}

/// 팩의 두 표를 한 번 읽어 쥔 것. 그날 기준·구간 단위로 행을 고른다.
///
/// 고르는 규칙 (설계 §6.4, 공통 설계 §3.3)
/// - 그날([day])에 맞는 기간 행을 고르고(확실한 행이 아마인 행보다 먼저), 맞는 행이 없거나 날짜를 모르면 열린 기간 행,
///   그것도 없으면 가장 늦게 시작한 행이다. 색은 식별 보조라 그날 행이 없어도 지금 행으로 칠한다.
/// - 기호·꼴·그림은 그날 행이 맞을 때만 쓴다. 날짜를 주었는데 맞는 행이 없어 다른 기간 행으로 떨어지면 색만 남기고 기호·꼴·그림을 지운다
///   (기호 도입 전 날짜에 지금 기호가 새지 않게). 날짜를 모르면 열린 기간 행을 그대로 쓴다.
/// - 구간을 주면 그 구간의 칸(이웃한 두 순번)마다 그 칸을 덮는 구간 행이 노선 전체 행보다 먼저다. 날짜를 주었으면 그날 맞는 구간 행만
///   보고, 없으면 노선 전체 행으로, 그것도 없으면(구간 행뿐인 三河線·成田線) 구간 행의 색만 쓴다. 구간 전체에 걸친 서로 다른 행을
///   구간 순서대로 돌려준다(하나면 그 기호·색으로 정해진 것, 여럿이면 화면이 칩만 그림).
/// - 안내 구간 행([RouteMark.badge])의 색은 다른 구간 행과 똑같이 그 칸의 색이다. 기호는 구간 전체를 덮을 때만 남긴다: 일부만 지나는
///   구간에 그 기호가 붙지 않게 한다. 남길 기호가 없으면 노선 전체 행의 기호(近江鉄道 OR)를 그대로 쓴다. 역 하나에 다는 것은 [badgesAt]이다.
final class RouteMarks {
  RouteMarks({
    Iterable<RouteMark> lines = const [],
    Iterable<RouteMark> services = const [],
    this.seqs = const {},
  })  : _lines = _group(lines),
        _services = _group(services);

  /// 행이 없는 것. 색 표가 빈 팩·시험의 기본값이다.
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
  /// 색과 기호 그림은 그 행들의 값이 하나일 때만 준다(그림이 없는 행이 섞이면 글자 배지).
  ({String code, String? shape, LineEmblem? emblem, int? color})? badgeOver({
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
    final codes = {for (final cells in layers) for (final row in cells) ?row?.code};
    if (codes.length != 1) return null;
    final code = codes.single;
    // 한 칸짜리는 구간 전체를 말한다(노선 전체 행)
    final length = layers.fold(0, (most, cells) => cells.length > most ? cells.length : most);
    for (var i = 0; i < length; i++) {
      if (!layers.any((cells) => cells[cells.length == 1 ? 0 : i]?.code == code)) return null;
    }
    final rows = [for (final cells in layers) for (final row in cells) if (row?.code == code) row!];
    final shapes = {for (final row in rows) ?row.shape};
    final colors = {for (final row in rows) ?row.color};
    final emblems = {for (final row in rows) row.emblem};
    return (
      code: code,
      shape: shapes.firstOrNull,
      emblem: emblems.length == 1 ? emblems.single : null,
      color: colors.length == 1 ? colors.single : null,
    );
  }

  /// 구간 전체를 덮는 운행 계통의 색. 칸마다 색이 다르거나 빈 칸이 있으면 계통 전체 행의 색이다.
  int? serviceColorOver(String serviceId, {required String routeId, required String from, required String to, String? day}) {
    final colors = {for (final row in _cells(_services[serviceId], routeId, from, to, day)) row?.color};
    return (colors.length == 1 ? colors.single : null) ?? service(serviceId, day: day)?.color;
  }

  /// 노선 [lineId]의 안내 구간 행([RouteMark.badge]) 가운데 [day]에 맞고 역 [nodes] 하나라도 그 구간에 드는 것. 행의 차례 그대로다.
  /// 그날인지 확실하지 않은 행은 색만 남는다.
  List<RouteMark> badgesAt(String lineId, Iterable<String> nodes, {required String day}) {
    final sections = <(String, String, String), List<RouteMark>>{};
    for (final row in _lines[lineId] ?? const <RouteMark>[]) {
      if (row.badge && row.isSection) (sections[(row.routeId!, row.fromNode!, row.toNode!)] ??= []).add(row);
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

  /// 그날 맞는 행. 확실한 행 → 아마인 행(색만. 바뀐 날이나 시작을 몰라 그날의 기호가 확실하지 않다). 맞는 행이 없으면 null.
  static RouteMark? _dated(List<RouteMark> rows, String day) {
    RouteMark? maybe;
    for (final row in rows) {
      final state = stateOnDay(day, row.period);
      if (state == PeriodState.yes) return row;
      if (state == PeriodState.maybe) maybe ??= row;
    }
    return maybe == null ? null : _colorOnly(maybe);
  }

  /// 그날의 행. 확실한 행 → 아마인 행 → 열린 기간 행 → 가장 늦게 시작한 행(행은 기간 순으로 들어온다).
  /// 날짜를 주었는데 맞는 행이 없어 떨어진 행은 색(과 넓은 계통 표식)만 남긴다. 남는 것이 없으면 null.
  static RouteMark? _pick(List<RouteMark> rows, String? day) {
    if (rows.isEmpty) return null;
    if (day != null) {
      if (_dated(rows, day) case final row?) return row;
    }
    RouteMark? fallback;
    for (final row in rows) {
      if (!row.period.ended) {
        fallback = row;
        break;
      }
    }
    fallback ??= rows.last;
    return day == null ? fallback : _colorOnly(fallback);
  }

  /// 기호·꼴·그림을 지운 행. 색도 넓은 계통 표식도 없으면 null.
  static RouteMark? _colorOnly(RouteMark row) {
    if (row.code == null && row.shape == null) return row;
    if (row.color == null && !row.wide) return null;
    return RouteMark(
        owner: row.owner, routeId: row.routeId, fromNode: row.fromNode, toNode: row.toNode, period: row.period, color: row.color, wide: row.wide, badge: row.badge);
  }

  /// 탄 구간에 걸친 안내 구간 행의 모습: 색은 제 색, 기호는 구간 전체를 덮으면([all]) 제 기호, 아니면 노선 전체 행 [whole]의 기호다.
  static RouteMark _guide(RouteMark row, RouteMark? whole, {required bool all}) {
    if (!row.badge || (all && row.code != null)) return row;
    return RouteMark(
        owner: row.owner, routeId: row.routeId, fromNode: row.fromNode, toNode: row.toNode, period: row.period, //
        color: row.color ?? whole?.color, code: whole?.code, shape: whole?.shape, wide: row.wide, badge: true);
  }

  /// 노드 둘의 순번 범위(작은 쪽, 큰 쪽). 고리 계통에서 한 노드가 여러 번 서면 가장 짧은 범위다. 못 찾으면 null.
  (int, int)? _span(String routeId, String a, String b) {
    final at = seqs[routeId];
    final sa = at?[a];
    final sb = at?[b];
    if (sa == null || sb == null) return null;
    (int, int)? best;
    for (final x in sa) {
      for (final y in sb) {
        final lo = x < y ? x : y;
        final hi = x < y ? y : x;
        if (best == null || hi - lo < best.$2 - best.$1) best = (lo, hi);
      }
    }
    return best;
  }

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
      // 이 칸(순번 i–i+1)을 덮는 구간 행이 노선 전체 행보다 먼저다. 날짜가 있으면 그날 맞는 구간 행만(없으면 노선 전체 행,
      // 노선 전체 행도 없으면 구간 행의 색만)
      final covering = [
        for (final s in sections)
          if (s.lo <= i && i + 1 <= s.hi) s.row,
      ];
      out.add((day == null ? _pick(covering, null) : _dated(covering, day)) ?? whole ?? _pick(covering, day));
    }
    return out;
  }
}
