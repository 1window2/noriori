import '../date/period.dart';
import 'network.dart';

// 노선 색 (docs/rules/line-colour.md). 색을 고르는 규칙은 데이터 빌드에 있고, 앱은 결과 표(팩 `line_hue`·`service_hue`·`line_own_hue`)를
// 읽기만 한다. 기호 행([RouteMark])에는 색이 없다: 여기 말고 다른 곳에서 노선 색을 얻는 길은 없다.

/// 노선 색 결과 한 줄: 계통 [routeId]의 [from]–[to]를 [period]에 그리는 색. 회색(색 없음)도 한 줄이고 [color]가 null이다.
final class LineHue {
  const LineHue({required this.lineId, required this.routeId, required this.from, required this.to, this.period = NetPeriod.always, this.color});

  final String lineId;
  final String routeId;
  final String from;
  final String to;
  final NetPeriod period;

  /// `0xRRGGBB`.
  final int? color;
}

/// 노선 전체나 운행 계통에 준 제 색 한 줄.
final class OwnHue {
  const OwnHue(this.owner, this.color, {this.period = NetPeriod.always});

  /// 노선 ID 또는 운행 계통 ID.
  final String owner;
  final int color;
  final NetPeriod period;
}

/// 색이 같은 길이. 색이 없으면 [color]가 null이다.
typedef HueSpan = ({int meters, int? color});

/// 이웃한 같은 색을 잇는다.
List<HueSpan> joinHues(Iterable<HueSpan> spans) {
  final out = <HueSpan>[];
  for (final span in spans) {
    if (out.isNotEmpty && out.last.color == span.color) {
      out.add((meters: out.removeLast().meters + span.meters, color: span.color));
    } else {
      out.add(span);
    }
  }
  return out;
}

/// 이름 앞 작은 칩의 색: 띠가 한 색이면 그 색, 여럿이면 노선 전체에 준 제 색 [whole], 그것도 없으면 타는 역 쪽 첫 토막의 색.
int? chipHue(List<HueSpan> spans, int? whole) => spans.length == 1 ? spans.single.color : whole ?? spans.firstOrNull?.color;

/// 팩의 색 결과를 한 번 읽어 쥔 것.
///
/// 날짜를 모르면(day가 null) 지금(끝이 열린) 줄이다. 노선 줄은 날짜를 빈틈없이 덮으므로 그날 줄은 늘 하나다.
final class LineHues {
  LineHues({Iterable<LineHue> lines = const [], Iterable<OwnHue> services = const [], Iterable<OwnHue> wholes = const [], this.seqs = const {}})
      : _services = _group(services),
        _wholes = _group(wholes) {
    for (final row in lines) {
      if (spanOf(seqs, row.routeId, row.from, row.to) case (final lo, final hi)?) {
        (_rows[row.routeId] ??= []).add((lo: lo, hi: hi, period: row.period, color: row.color));
      }
    }
  }

  static final empty = LineHues();

  /// 계통의 노드 → 순번(한 노드가 여러 번 서는 고리 계통은 여럿).
  final Map<String, Map<String, List<int>>> seqs;
  final Map<String, List<({int lo, int hi, NetPeriod period, int? color})>> _rows = {};
  final Map<String, List<OwnHue>> _services;
  final Map<String, List<OwnHue>> _wholes;

  static Map<String, List<OwnHue>> _group(Iterable<OwnHue> rows) {
    final out = <String, List<OwnHue>>{};
    for (final row in rows) {
      (out[row.owner] ??= []).add(row);
    }
    return out;
  }

  static bool _on(NetPeriod period, String? day) => day == null ? !period.ended : stateOnDay(day, period) == PeriodState.yes;

  /// 날짜를 모르는데 지금 줄이 없으면(끝난 계통의 색은 계통이 끝난 날까지다) 마지막 줄이다. 기호([RouteMarks])와 같은 규칙이다.
  static int? _own(List<OwnHue>? rows, String? day) =>
      (rows?.where((row) => _on(row.period, day)).firstOrNull ?? (day == null ? rows?.lastOrNull : null))?.color;

  /// 운행 계통의 제 색. 없으면 달리는 구간의 노선 색([cell])을 쓴다.
  int? service(String serviceId, {String? day}) => _own(_services[serviceId], day);

  /// 노선 전체에 준 제 색. 색이 여럿인 노선에만 있다.
  int? whole(String lineId, {String? day}) => _own(_wholes[lineId], day);

  /// 칸 [hop]의 자리: 두 끝 역의 순번 가운데 앞의 것. 칸 자신의 순번([RouteHop.seq])은 역의 순번과 따로 매긴 것이라 쓰지 않는다
  /// (옛 선형의 칸은 뒤에 붙어, 中央本線은 塩尻부터 하나씩 밀린다).
  int? seqOf(String routeId, RouteHop hop) => spanOf(seqs, routeId, hop.a, hop.b)?.$1;

  /// 계통 [routeId]에서 역 순번 [seq]부터의 칸([seqOf])의 노선 색. 옛 역 자리를 건너뛰는 칸(中央本線 塩尻–洗馬)은 두 끝의 순번이 이웃하지 않는다.
  int? cell(String routeId, int seq, {String? day}) =>
      _rows[routeId]?.where((row) => row.lo <= seq && seq < row.hi && _on(row.period, day)).firstOrNull?.color;
}

/// 역 [nodes]에서 노선 [lineId]의 칩 색. 그날 역에 닿은 칸의 색이 하나면 그 색, 여럿이면 노선 전체의 제 색, 없으면 첫 칸의 색이다.
/// 칸의 차례는 계통 안 역의 차례다. [section]을 주면 그 구간 안의 칸만 본다.
int? stationHue(Network network, LineHues hues, String lineId, Iterable<String> nodes,
    {String? day, ({String routeId, String from, String to})? section}) {
  final at = nodes.toSet();
  final within = section == null ? null : spanOf(hues.seqs, section.routeId, section.from, section.to);
  final touching = [
    for (final route in section == null ? network.routesOfLine(lineId) : [section.routeId])
      ...[
        for (final hop in network.hops(route))
          if (at.contains(hop.a) || at.contains(hop.b))
            if (hues.seqOf(route, hop) case final seq?)
              if (within == null || (within.$1 <= seq && seq < within.$2)) (route: route, edge: hop.edge, seq: seq),
      ]..sort((a, b) => a.seq - b.seq),
  ];
  final alive = [
    for (final t in touching)
      if (network.livesOf(t.edge).any((life) => LineHues._on(life.period, day))) t,
  ];
  final colors = {for (final t in alive.isEmpty ? touching : alive) hues.cell(t.route, t.seq, day: day)};
  return chipHue([for (final color in colors) (meters: 1, color: color)], hues.whole(lineId, day: day));
}

/// 노드 둘의 순번 범위(작은 쪽, 큰 쪽). 고리 계통에서 한 노드가 여러 번 서면 가장 짧은 범위다. 못 찾거나 같은 자리면 null.
(int, int)? spanOf(Map<String, Map<String, List<int>>> seqs, String routeId, String a, String b) {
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
  return best == null || best.$1 == best.$2 ? null : best;
}
