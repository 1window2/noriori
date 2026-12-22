import '../date/period.dart';

/// 경로 표시의 식별 색·노선 기호 한 행 (팩 `line_color`·`service_color`, 팩 스키마 6,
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
    this.wide = false,
  });

  /// 노선 ID 또는 운행 계통 ID.
  final String owner;
  final String? routeId;
  final String? fromNode;
  final String? toNode;
  final NetPeriod period;

  /// 식별 색 `0xRRGGBB`(불투명도 없음). 노선 행에는 늘 있고, 계통 행은 기호·넓은 계통 표식만 있을 수 있다.
  final int? color;

  /// 노선 기호 글자(「JY」「M」). 없으면 색 칩만 그린다.
  final String? code;

  /// 기호 꼴(꼴 어휘 JSON 글: frame·style·ring·ink·band·aspect). null이면 공통 배지다.
  /// 노선 기호 꼴을 막은 운영사의 행은 팩에서 이미 비어 있다 (`data/overrides/badge_policy.json`).
  final String? shape;

  /// 노선 총칭인 넓은 계통(中央東線 등). 구간 계통 이름·기호를 고를 때 뺀다 (공통 설계 §2.7).
  final bool wide;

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
      other.wide == wide;

  @override
  int get hashCode => Object.hash(owner, routeId, fromNode, toNode, period, color, code, shape, wide);

  @override
  String toString() => 'RouteMark($owner${isSection ? ' $routeId $fromNode–$toNode' : ''} $period'
      '${color == null ? '' : ' #${color!.toRadixString(16).padLeft(6, '0')}'}${code == null ? '' : ' $code'})';
}

/// 팩의 두 표를 한 번 읽어 쥔 것. 그날 기준·구간 단위로 행을 고른다.
///
/// 고르는 규칙 (설계 §6.4, 공통 설계 §3.3)
/// - 그날([day])에 맞는 기간 행을 고르고(확실한 행이 아마인 행보다 먼저), 맞는 행이 없거나 날짜를 모르면 열린 기간 행,
///   그것도 없으면 가장 늦게 시작한 행이다. 색은 식별 보조라 그날 행이 없어도 지금 행으로 칠한다.
/// - 기호·꼴은 그날 행이 맞을 때만 쓴다. 날짜를 주었는데 맞는 행이 없어 다른 기간 행으로 떨어지면 색만 남기고 기호·꼴을 지운다
///   (기호 도입 전 날짜에 지금 기호가 새지 않게). 날짜를 모르면 열린 기간 행을 그대로 쓴다.
/// - 구간을 주면 그 구간의 칸(이웃한 두 순번)마다 그 칸을 덮는 구간 행이 노선 전체 행보다 먼저다. 날짜를 주었으면 그날 맞는 구간 행만
///   보고, 없으면 노선 전체 행으로, 그것도 없으면(구간 행뿐인 三河線·成田線) 구간 행의 색만 쓴다. 구간 전체에 걸친 서로 다른 행을
///   구간 순서대로 돌려준다(하나면 그 기호·색으로 정해진 것, 여럿이면 화면이 칩만 그림).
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

  /// 넓은 계통인가(어느 행이든 표식이 있으면).
  bool wide(String serviceId) => _services[serviceId]?.any((row) => row.wide) ?? false;

  static List<RouteMark> _whole(List<RouteMark>? rows) => [for (final row in rows ?? const <RouteMark>[]) if (!row.isSection) row];

  /// 그날 맞는 행. 확실한 행 → 아마인 행. 맞는 행이 없으면 null.
  static RouteMark? _dated(List<RouteMark> rows, String day) {
    RouteMark? maybe;
    for (final row in rows) {
      final state = stateOnDay(day, row.period);
      if (state == PeriodState.yes) return row;
      if (state == PeriodState.maybe) maybe ??= row;
    }
    return maybe;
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

  /// 기호·꼴을 지운 행. 색도 넓은 계통 표식도 없으면 null.
  static RouteMark? _colorOnly(RouteMark row) {
    if (row.code == null && row.shape == null) return row;
    if (row.color == null && !row.wide) return null;
    return RouteMark(
        owner: row.owner, routeId: row.routeId, fromNode: row.fromNode, toNode: row.toNode, period: row.period, color: row.color, wide: row.wide);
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

  List<RouteMark> _over(List<RouteMark>? rows, String routeId, String from, String to, String? day) {
    if (rows == null || rows.isEmpty) return const [];
    final whole = _pick(_whole(rows), day);
    final span = from == to ? null : _span(routeId, from, to);
    final sections = [
      if (span != null)
        for (final row in rows)
          if (row.routeId == routeId)
            if (_span(routeId, row.fromNode!, row.toNode!) case final range?) (row: row, lo: range.$1, hi: range.$2),
    ];
    if (span == null || sections.isEmpty) return [?whole];
    final out = <RouteMark>[];
    for (var i = span.$1; i < span.$2; i++) {
      // 이 칸(순번 i–i+1)을 덮는 구간 행이 노선 전체 행보다 먼저다. 날짜가 있으면 그날 맞는 구간 행만(없으면 노선 전체 행,
      // 노선 전체 행도 없으면 구간 행의 색만)
      final covering = [
        for (final s in sections)
          if (s.lo <= i && i + 1 <= s.hi) s.row,
      ];
      final mark = (day == null ? _pick(covering, null) : _dated(covering, day)) ?? whole ?? _pick(covering, day);
      if (mark != null && !out.contains(mark)) out.add(mark);
    }
    return out;
  }
}
