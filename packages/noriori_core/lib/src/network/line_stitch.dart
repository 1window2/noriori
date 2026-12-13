import '../date/date_span.dart';
import '../date/period.dart';
import '../limits.dart';
import 'display_rules.dart';
import 'network.dart';
import 'network_data.dart';
import 'selector.dart';

/// 한 계통의 그날 선택기 행과 행 사이 상태 (선택기 계산 그대로, DESIGN §8.0.1).
final class RouteRows {
  const RouteRows({
    required this.routeId,
    required this.rows,
    required this.openGaps,
    required this.sectionGaps,
    required this.sectionEnds,
  });

  final String routeId;

  /// 체크박스를 거친 행 (보이는 행).
  final List<SelectorRow> rows;
  final List<bool> openGaps;
  final List<bool> sectionGaps;
  final List<SectionEnd> sectionEnds;
}

/// 그날 다니지 않던 같은 노선 선형 하나. 선로가 갈라지는 역에 붙는다 (DESIGN §8.3).
final class StitchFold {
  const StitchFold({
    required this.anchor,
    required this.up,
    required this.rows,
    required this.period,
    required this.count,
    this.rejoin,
    this.dead = false,
    this.frame,
  });

  /// 괄호를 셀 때 쓰는 행: 접힌 선형 행 앞(위로 붙으면 뒤)에 붙는 본선 역, 돌아오면 끝에 돌아오는 본선 역을 더했다(본선 seq 그대로).
  /// 괄호가 갈라지는 역·돌아오는 역까지 걸치면 그 끝에서 갈고리로 끝난다 (목업의 HEAD·TAIL, DESIGN §8.3)
  final RouteRows? frame;

  /// 붙는 본선 행의 seq. [up]이면 그 행 위, 아니면 아래다.
  final int anchor;
  final bool up;

  /// 접힌 선형의 행 (seq는 본선과 겹치지 않는 새 번호). 위로 붙으면 화면 순서(아래에서 위로 갈수록 멀다)대로다.
  final RouteRows rows;

  /// 본선으로 돌아오는 역의 seq. 돌아오지 않으면 null.
  final int? rejoin;

  /// 「~1983」「1957~」.
  final String period;
  final int count;

  /// 날짜 모름인데 품은 구간이 폐지돼 함께 죽었다 (고를 수 없다).
  final bool dead;

  /// 역 하나뿐이라 접지 않고 꺾여 나간 선 위에 바로 보인다 (「]」).
  bool get single => count == 1;
}

/// 행 하나의 출처.
typedef StitchOrigin = ({String routeId, int seq});

/// 그날의 노선 한 줄 (DESIGN §8.3).
final class StitchedLine {
  const StitchedLine({
    required this.main,
    required this.folds,
    required this.origin,
    required this.used,
    required this.foreignKm,
  });

  /// 본선 줄 (seq는 새 번호).
  final RouteRows main;
  final List<StitchFold> folds;

  /// 새 seq → 원래 계통과 seq. 접힌 줄 행도 들어 있다.
  final Map<int, StitchOrigin> origin;

  /// 이 줄에 쓴 계통 (칩에서 빠진다).
  final Set<String> used;

  /// km가 이어받은 노선의 km인 행(이관 띠 안)의 새 seq. 흐리게 적는다.
  final Set<int> foreignKm;

  /// 계통 [route]의 병주 토막을 이은 화면의 seq로 옮긴다. 이은 자리의 역은 앞 계통의 행이라 그 계통의 seq가 없다.
  /// 그때는 본선 줄에서 같은 역의 행을 쓴다(東急目黒線 1996년 田園調布: 目黒線의 행이라 옛 다리 계통의 東横線 병주가 빠졌다, 2026-11-30).
  /// 두 끝이 모두 남의 행이면 옮기지 않는다. 거꾸로 이은 계통은 들고 나는 쪽을 바꾼다
  List<ParallelRun> parallelsOf(Network network, String route, Iterable<ParallelRun> runs) {
    final own = {for (final MapEntry(key: n, value: o) in origin.entries) if (o.routeId == route) o.seq: n};
    final nodeOf = {for (final stop in network.stops(route)) stop.seq: stop.node};
    int? shared(int seq) {
      final at = [for (final row in main.rows) if (row.node == nodeOf[seq]) row.seq];
      return at.length == 1 ? at.single : null;
    }

    final out = <ParallelRun>[];
    for (final run in runs) {
      if (!own.containsKey(run.fromSeq) && !own.containsKey(run.toSeq)) continue;
      int? seq(int old) => own[old] ?? shared(old);
      final a = seq(run.fromSeq), b = seq(run.toSeq);
      if (a == null || b == null) continue;
      final stops = {for (final x in run.stopSeqs) ?seq(x)};
      out.add(a <= b ? run.withSeqs(a, b, stops) : run.withSeqs(b, a, stops).turned());
    }
    return out;
  }
}

typedef RouteScreen = RouteRows? Function(String routeId, DateSpan? date);

/// 같은 노선의 계통들을 그날의 한 줄로 잇는다 (DESIGN §8.3, 기준 구현 tools/dev/stitch_mock.py).
final class LineStitcher {
  LineStitcher(this.network, {required this.today, required this.screen, this.extra = const {}});

  final Network network;

  /// 오늘 (그날 다니는지와 달리 「오늘도 다니는가」를 가릴 때).
  final DateSpan today;

  /// 계통의 그날 행. 날짜 모름은 null 날짜다.
  final RouteScreen screen;

  /// 섞지 않는 화물·임시 계통.
  final Set<String> extra;

  /// 본선이 이미 가져간 계통 (지선 칩이 못 쓴다).
  final Set<String> claimed = {};

  final _earlier = <String, List<String>>{};

  /// [earlierBypasses]를 노선마다 한 번만 센다.
  List<String> earlierOf(String lineId) => _earlier[lineId] ??= earlierBypasses(network, lineId);

  StitchedLine stitch(String lineId, String mainRoute, DateSpan? date, {Set<String> exclude = const {}}) =>
      _Stitch(this, lineId, mainRoute, date, exclude).run();

  /// 이 노선의 계통과, 한때 이 노선에 속했던 다른 노선 계통 (`line_period` member, 例 柳ヶ瀬線 = 北陸本線 ~1957).
  /// 구간만 속했던 계통(唐津線 山本–唐津 = 筑肥線 1983~1987)도 든다
  static List<String> routesFor(Network network, String lineId) => {
        ...network.routesOfLineMainFirst(lineId),
        for (final m in network.data.members)
          if (m.memberOf == lineId)
            for (final r in network.routesOfLine(m.lineId))
              if (m.fromNode == null || _seqs(network, r, m) != null) r,
        ...earlierBypasses(network, lineId),
      }.toList();

  /// 이관 사슬의 앞 노선이 가졌던 옛 선형 계통. 이 노선 칸과 같은 사슬로 먼저 끝난 노선의 계통 가운데, 두 끝이 이 노선 계통의 역이고
  /// 이 노선에 없는 역을 지나는 것이다(会津鉄道 上三寄–湯野上 = 国鉄会津線 옛 선형 ~1980, 10회차 W6-D).
  /// 이관 전 날짜 화면에서 끊긴 자리를 잇는 우회로 후보로만 쓴다(칩·연결은 그대로 앞 노선 것이다)
  static List<String> earlierBypasses(Network network, String lineId) {
    final mine = network.routesOfLine(lineId);
    final nodes = {
      for (final r in mine)
        for (final st in network.stops(r)) st.node,
    };
    final lines = <String>{};
    for (final r in mine) {
      for (final hop in network.hops(r)) {
        final own = network.attrsOf(hop.edge, lineId);
        final lineages = {for (final a in own) a.lineageId};
        for (final a in network.attrsOfEdge(hop.edge)) {
          if (a.lineId == lineId || !lineages.contains(a.lineageId)) continue;
          if (own.any((o) => precedes(a.period, o.period) != Sure.no)) lines.add(a.lineId);
        }
      }
    }
    return [
      for (final l in lines)
        for (final r in network.routesOfLine(l))
          if (network.stops(r) case final st
              when st.length > 2 && nodes.contains(st.first.node) && nodes.contains(st.last.node) && st.any((x) => !nodes.contains(x.node)))
            r,
    ];
  }

  /// 그날 이 노선의 조각인 계통. 날짜 모름이면 한때라도 속했던 계통 모두다
  static List<String> routesOn(Network network, String lineId, DateSpan? date) => [
        ...network.routesOfLineMainFirst(lineId),
        for (final m in network.data.members)
          if (m.memberOf == lineId && m.fromNode == null && (date == null || m.on(date.lo)))
            for (final r in network.routesOfLine(m.lineId)) r,
        ...piecesOn(network, lineId, date).keys,
      ];

  /// 그날 이 노선에 구간만 속한 다른 노선 계통과 그 구간(계통의 seq). 이어진 구간은 하나로 합친다(只見線 5구간 = 会津線 ~1971).
  /// 날짜 모름에는 없다: 그 구간은 지금 다른 노선이고 그 노선 화면에서 고른다 (DESIGN §8.3)
  static Map<String, LinePiece> piecesOn(Network network, String lineId, DateSpan? date) {
    if (date == null) return const {};
    final out = <String, LinePiece>{};
    for (final m in network.data.members) {
      if (m.memberOf != lineId || m.fromNode == null || !m.on(date.lo)) continue;
      // 이 노선 계통이 그 구간을 이미 지나면 조각이 아니다(徳島線 佃–阿波池田 자기 칸, 有楽町線 小竹向原–池袋 나란한 선로)
      if (network.routesOfLine(lineId).any((r) => _seqs(network, r, m) != null)) continue;
      for (final r in network.routesOfLine(m.lineId)) {
        final at = _seqs(network, r, m);
        if (at == null) continue;
        final p = LinePiece(from: at.$1, to: at.$2, until: m.until);
        final had = out[r];
        out[r] = had == null ? p : had.joined(p);
      }
    }
    return out;
  }

  static (int, int)? _seqs(Network network, String route, NetMember m) {
    int? a, b;
    for (final stop in network.stops(route)) {
      if (stop.node == m.fromNode) a ??= stop.seq;
      if (stop.node == m.toNode) b = stop.seq;
    }
    if (a == null || b == null) return null;
    return a <= b ? (a, b) : (b, a);
  }
}

/// 다른 노선 계통에서 그날 이 노선에 속한 구간.
final class LinePiece {
  const LinePiece({required this.from, required this.to, this.until});

  final int from;
  final int to;

  /// 속한 기간이 끝난 날.
  final String? until;

  bool has(int seq) => from <= seq && seq <= to;

  LinePiece joined(LinePiece other) => LinePiece(
        from: from < other.from ? from : other.from,
        to: to > other.to ? to : other.to,
        until: until == null || other.until == null ? null : (until!.compareTo(other.until!) >= 0 ? until : other.until),
      );
}

bool _open(SelectorRow r) => r.state == StopState.open || r.state == StopState.maybe || r.state == StopState.unknown;

final class _R {
  _R(this.row, this.route);

  SelectorRow row;
  final String route;
  bool dropLinks = false;
  String get node => row.node;
}

final class _Fold {
  _Fold({required this.anchor, required this.up, required this.rows, required this.period, this.rejoin});

  _R anchor;
  final bool up;
  final List<_R> rows;
  String period;
  final String? rejoin;
}

final class _Stitch {
  _Stitch(this.s, this.lineId, this.mainRoute, this.date, this.exclude);

  /// 같은 노선 연결을 잇는 반복의 한도. 반복 1번은 아직 안 본 연결 1개를 쓰므로, 이 노선 계통들의
  /// 같은 노선 연결 수를 넘으면 끝나지 않는 것이다. 닿으면 [LimitWatch]에 남는다.
  ///
  /// 날짜가 있으면 날짜 모름의 행도 본선에 들어올 수 있어 함께 센다. 계통 수와 [_stitchSlack]은 여유다.
  late final int _stitchLimit = () {
    var links = 0;
    for (final r in {mainRoute, ...lineRoutes}) {
      for (final rr in [rows(r), if (date != null) undated(r)]) {
        for (final row in rr?.rows ?? const <SelectorRow>[]) {
          links += sameLineLinks(row).length;
        }
      }
    }
    return links + lineRoutes.length + _stitchSlack;
  }();

  static const _stitchSlack = 8;

  final LineStitcher s;
  final String lineId;
  final String mainRoute;
  final DateSpan? date;
  final Set<String> exclude;

  late final List<String> lineRoutes = LineStitcher.routesOn(s.network, lineId, date);
  final used = <String>{};
  final done = <String>{};
  var items = <_R>[];
  final folds = <_Fold>[];

  /// 이은 자리(두 역)의 칸을 가진 계통. 끼워 넣은 행과 그 앞뒤 본선 행 사이는 끼운 계통의 칸이다.
  /// 두 계통이 같은 노드 둘을 이웃으로 가지면(室蘭本線 옛 선형과 새 선형이 함께 지나는 陣屋町–本輪西) 행 사이 상태·km를 이것으로 가른다
  final _joins = <String, String>{};

  void _join(_R p, _R q, String route) {
    _joins['${p.node}\u0000${q.node}'] = route;
    _joins['${q.node}\u0000${p.node}'] = route;
  }

  /// [seq]를 [before] 뒤, [after] 앞에 끼웠다. 두 이음은 [seq] 쪽 계통의 칸이다
  void _joined(_R? before, List<_R> seq, _R? after) {
    if (seq.isEmpty) return;
    if (before != null) _join(before, seq.first, seq.first.route);
    if (after != null) _join(seq.last, after, seq.last.route);
  }

  String? _joinOf(_R p, _R q) => _joins['${p.node}\u0000${q.node}'];

  Network get net => s.network;

  RouteRows? rows(String r) => _member(r, _piece(r, s.screen(r, date)));
  RouteRows? undated(String r) => _member(r, _piece(r, s.screen(r, null)));
  RouteRows? todays(String r) => _piece(r, s.screen(r, s.today));

  /// 구간만 속한 계통은 그 구간의 행만 이 노선의 조각이다
  late final Map<String, LinePiece> pieces = LineStitcher.piecesOn(s.network, lineId, date);
  final _pieceCache = <String, RouteRows?>{};
  RouteRows? _piece(String r, RouteRows? rr) {
    final p = pieces[r];
    if (p == null || rr == null) return rr;
    return _pieceCache.putIfAbsent('$r\u0000${identityHashCode(rr)}', () {
      final a = rr.rows.indexWhere((x) => p.has(x.seq)), b = rr.rows.lastIndexWhere((x) => p.has(x.seq));
      if (a < 0) return null;
      List<T> cut<T>(List<T> g) => g.sublist(a < g.length ? a : g.length, b < g.length ? b : g.length);
      return RouteRows(
        routeId: r,
        rows: rr.rows.sublist(a, b + 1),
        openGaps: cut(rr.openGaps),
        sectionGaps: cut(rr.sectionGaps),
        sectionEnds: cut(rr.sectionEnds),
      );
    });
  }

  /// 그 링크가 이 노선의 조각으로 가는가. 구간만 속한 계통이면 다음 역이 그 구간 안이어야 한다(須坂에서 長野線 日野 방면은 河東線이 아니다)
  bool _toPiece(SelectorLink l) {
    final p = pieces[l.otherRouteId];
    if (p == null || l.nextStop == null) return true;
    return net.stops(l.otherRouteId!).any((x) => x.node == l.nextStop && p.has(x.seq));
  }

  /// 한때 이 노선에 속했던 계통은 그 기간의 모습이다: 나뉜 뒤에 생긴 역은 이 노선 역이었던 적이 없고, 그 뒤 폐역은 나뉜 해로 본다
  late final Map<String, String> _until = {
    for (final m in s.network.data.members)
      if (m.memberOf == lineId && m.fromNode == null && m.until != null)
        for (final r in s.network.routesOfLine(m.lineId)) r: m.until!.substring(0, 4),
    for (final MapEntry(key: r, value: p) in pieces.entries)
      if (p.until != null) r: p.until!.substring(0, 4),
  };
  late final Map<String, String> _untilDay = {
    for (final m in s.network.data.members)
      if (m.memberOf == lineId && m.fromNode == null && m.until != null)
        for (final r in s.network.routesOfLine(m.lineId)) r: m.until!,
  };
  final _memberCache = <String, RouteRows?>{};
  RouteRows? _member(String r, RouteRows? rr) {
    final until = _until[r];
    if (until == null || rr == null) return rr;
    // 구간만 속했던 계통의 역·칸은 나뉜 뒤에도 이어져 폐지 해를 자르지 않는다
    final piece = pieces.containsKey(r);
    return _memberCache.putIfAbsent('$r\u0000${identityHashCode(rr)}', () {
      final keep = <int>[for (var k = 0; k < rr.rows.length; k++) if ((rr.rows[k].openYear ?? '0000').compareTo(until) < 0) k];
      List<T> gaps<T>(List<T> g) => [for (var i = 0; i + 1 < keep.length; i++) if (keep[i] < g.length) g[keep[i]]];
      return RouteRows(
        routeId: r,
        rows: [
          for (final k in keep)
            if (rr.rows[k].closeYear case final c? when !piece && c.compareTo(until) > 0) rr.rows[k].copy(closeYearAs: until, closedOnAs: _untilDay[r]) else rr.rows[k],
        ],
        openGaps: gaps(rr.openGaps),
        sectionGaps: gaps(rr.sectionGaps),
        // 칸의 폐지 해도 이 노선의 조각으로서 끝난 해(나뉜 해)로 자른다
        sectionEnds: [
          for (final e in gaps(rr.sectionEnds))
            if (e.year case final y? when !piece && y.compareTo(until) > 0) SectionEnd(year: until, suspended: false, opens: e.opens) else e,
        ],
      );
    });
  }

  bool free(String r) =>
      !used.contains(r) && !exclude.contains(r) && !s.claimed.contains(r) && !s.extra.contains(r) && lineRoutes.contains(r) && rows(r) != null;

  bool openOn(String r, RouteRows? rr) => rr != null && rr.rows.any(_open);

  bool liveToday(String r) => openOn(r, todays(r));

  /// 길을 고를 때 보는 그날 상태. 날짜 모름은 가장 최신 상태(오늘)로 고른다. 그리는 행은 날짜 모름 그대로다 (DESIGN §8.3)
  bool openThen(_R x) {
    if (date != null) return _open(x.row);
    final t = todays(x.route);
    return t != null && t.rows.any((r) => r.node == x.node && _open(r));
  }

  int idx(String node) => items.indexWhere((x) => x.node == node);

  Iterable<SelectorLink> sameLineLinks(SelectorRow row) => [...row.links, ...row.goneLinks]
      .where((l) => (l.kind == 'branch' || l.kind == 'continue') && l.otherRouteId != null && lineRoutes.contains(l.otherRouteId) && _toPiece(l));

  /// 링크가 가리키는 계통. 같은 노선이면 그 계통이고, 링크에 계통이 없으면 다음 역이 있는 계통이다
  String? r2Of(SelectorLink l) {
    final r = l.otherRouteId;
    if (r != null && free(r)) return r;
    return null;
  }

  ({int? lo, int? hi}) span(List<SelectorRow> rs) {
    int? year(String? y) => y == null ? null : int.tryParse(y.length >= 4 ? y.substring(0, 4) : y);
    final oy = [for (final r in rs) ?year(r.openYear)];
    final cy = [for (final r in rs) ?year(r.closeYear)];
    final live = rs.any((r) => r.closeYear == null);
    return (lo: oy.isEmpty ? 0 : oy.reduce((a, b) => a < b ? a : b), hi: live || cy.isEmpty ? 9999 : cy.reduce((a, b) => a > b ? a : b));
  }

  bool exclusive(({int? lo, int? hi}) a, ({int? lo, int? hi}) b) => a.hi! <= b.lo! || b.hi! <= a.lo!;

  /// r2의 행을 [a] 역에서 바깥쪽으로 (a 제외), [b]가 있으면 그 앞까지.
  List<_R> walk(String r2, String a, {String? b, bool? forward}) {
    final rs = rows(r2)!.rows;
    final ka = rs.indexWhere((x) => x.node == a);
    final kb = b == null ? -1 : rs.indexWhere((x) => x.node == b);
    final fwd = forward ?? (kb >= 0 ? kb > ka : ka == 0);
    if (fwd) return [for (final row in rs.sublist(ka + 1, kb >= 0 ? kb : rs.length)) _R(row, r2)];
    return rev([for (final row in rs.sublist(kb >= 0 ? kb + 1 : 0, ka)) _R(row, r2)]);
  }

  /// 행을 거꾸로 놓는다. 거꾸로 읽은 행의 분기 자리·환승 흐름도 뒤집는다 (두 번 뒤집으면 원래대로다)
  List<_R> rev(List<_R> list) => [
        for (final x in list.reversed)
          _R(x.row.copy(links: [for (final l in x.row.links) l.flipped()], goneLinks: [for (final l in x.row.goneLinks) l.flipped()]), x.route),
      ];

  /// 그 링크 줄이 역 위쪽인가. 끝 이어짐은 줄의 첫 역이면 위쪽이다
  bool upOf(_R at, SelectorLink l) => l.kind == 'continue' ? identical(items.first, at) || items.first.node == at.node && items.length > 1 && items.last.node != at.node : l.side == 'up';

  String? yearOf(String? y) => y == null || y.length < 4 ? null : y.substring(0, 4);

  String periodOld(List<_R> rs) {
    final cy = [for (final r in rs) ?yearOf(r.row.closeYear)];
    if (cy.length != rs.length || cy.isEmpty) return '';
    return '~${cy.reduce((a, b) => a.compareTo(b) > 0 ? a : b)}';
  }

  String periodNew(List<_R> rs) {
    final oy = [for (final r in rs) ?yearOf(r.row.openYear)];
    return oy.isEmpty ? '' : '${oy.reduce((a, b) => a.compareTo(b) < 0 ? a : b)}~';
  }

  /// 옛 선형(old)을 갈아 끼운 본선 선형(path: 갈라지는 역 … 다시 만나는 역)이 그 노선의 길이 된 해.
  /// 옛 선형이 닫힌 날(c)과, c 뒤까지 이어지는 그 선형 칸의 열린 기간이 모두 시작된 날 가운데 늦은 쪽이다.
  /// 운휴 뒤 새 선형 개업(常磐線 2016, 仙石線 2015), 옛 선형 일부가 먼저 닫힘(室蘭本線 1978), 운휴했다 다시 연 선형(近鉄京都線 1968),
  /// 선형보다 늦게 생긴 역이 모두 이 규칙 하나로 맞는다. 칸을 못 찾으면 역 해로 어림한다.
  String periodBuilt(List<String> path, List<_R> old, List<_R> rs) {
    final cs = [for (final x in old) ?x.row.closeYear]..sort();
    final c = cs.isEmpty ? null : cs.first;
    var built = c;
    for (var k = 0; k + 1 < path.length; k++) {
      final es = net.edgesBetween(mainRoute, path[k], path[k + 1]);
      if (es.isEmpty) return periodAfter(old, rs);
      for (final e in es) {
        final from = [
          for (final l in net.livesOf(e))
            if (!l.suspended && (c == null || l.period.toHi.compareTo(c) > 0)) l.period.fromLo,
        ]..sort();
        if (from.isEmpty) return periodAfter(old, rs);
        if (built == null || from.first.compareTo(built) > 0) built = from.first;
      }
    }
    final y = built == null ? null : yearOf(built);
    return y == null ? periodAfter(old, rs) : '$y~';
  }

  /// 옛 선형(old)을 갈아 끼운 선형(rs)의 시작 해. 옛 선형이 닫힌 해와 새 선형 역이 처음 연 해 가운데 늦은 쪽이다.
  /// 둘 사이가 비면(운휴 뒤 새 선형 개업) 새 선형 개업 해, 옛 역을 그대로 쓰는 새 선형이면 옛 선형이 닫힌 해다.
  String periodAfter(List<_R> old, List<_R> rs) {
    final cy = [for (final x in old) ?yearOf(x.row.closeYear)];
    final oy = [for (final r in rs) ?yearOf(r.row.openYear)];
    final c = cy.isEmpty ? null : cy.reduce((a, b) => a.compareTo(b) < 0 ? a : b);
    final o = oy.isEmpty ? null : oy.reduce((a, b) => a.compareTo(b) < 0 ? a : b);
    final y = c == null ? o : o == null || c.compareTo(o) >= 0 ? c : o;
    return y == null ? '' : '$y~';
  }

  /// r2 끝 역에서 이어지는 같은 노선 계통.
  List<_R> tailOf(String r2, String lastNode, bool closed) {
    for (final row in rows(r2)!.rows) {
      for (final l in sameLineLinks(row)) {
        if (net.stops(mainRoute).any((m) => m.node == l.nextStop)) continue;
        final r3 = r2Of(l);
        if (r3 == null) continue;
        final r3rows = rows(r3)!.rows;
        final r2nodes = {for (final x in rows(r2)!.rows) x.node};
        final jn = r3rows.firstWhere((x) => r2nodes.contains(x.node), orElse: () => r3rows.first).node;
        if (jn != lastNode) continue;
        if (closed && openOn(r3, date == null ? todays(r3) : rows(r3))) continue;
        used.add(r3);
        return [
          for (final x in walk(r3, jn))
            closed && date != null ? (_R(_closed(x.row), r3)) : x,
        ];
      }
    }
    return [];
  }

  /// [r2]의 한쪽 끝만 본선 줄과 만나고, 그날 행에서 빠진 다른 쪽 끝 역이 본선 줄에 있으며 거기까지 칸이 그날 살아 있으면 그 두 역
  ({String near, String far})? _hiddenEnd(String r2, List<SelectorRow> rs, Set<String> mn) {
    if (date == null || rs.length < 2 || pieces.containsKey(r2)) return null;
    final all = [for (final st in net.stops(r2)) st.node];
    if (!mn.contains(all.first) || !mn.contains(all.last)) return null;
    final shared = [for (final x in rs) if (mn.contains(x.node)) x.node];
    if (shared.length != 1) return null;
    final atStart = rs.first.node == all.first && shared.single == all.first;
    if (!atStart && !(rs.last.node == all.last && shared.single == all.last)) return null;
    final path = atStart ? all.sublist(all.indexOf(rs.last.node)) : all.sublist(0, all.indexOf(rs.first.node) + 1);
    for (var k = 0; k + 1 < path.length; k++) {
      final es = net.edgesBetween(r2, path[k], path[k + 1]);
      if (es.isEmpty || es.any((e) => const {LifeState.before, LifeState.closed}.contains(net.lifeOn(e, date)))) return null;
    }
    return (near: atStart ? all.first : all.last, far: atStart ? all.last : all.first);
  }

  SelectorRow _closed(SelectorRow r) => r.copy(state: _open(r) ? StopState.closed : r.state, selectable: false);

  void zeroOwn(String r2) {
    used.add(r2);
    final rs = rows(r2)!.rows;
    final ends = {for (final x in rs) x.node};
    final ix = [for (final n in ends) idx(n)]..sort();
    if (ix.first < 0) return;
    final lo = ix.first, hi = ix.last;
    final betweenOpen = [for (var k = lo + 1; k < hi; k++) items[k]].any((x) => _open(x.row));
    // 그날 옛 선형은 운휴 중이고 본선의 그 사이 칸은 아직 생기기 전이면 그날의 길은 운휴 중인 옛 선형이다. 역은 운휴 그대로 둔다
    // (志摩線 1969-12-10~1970-03-01 白木–五知, 10-2회차 D3. 사이 역이 있는 선형은 run()의 같은 규칙)
    final held = date != null && ends.length >= 2 && !liveToday(r2) && !betweenOpen && _heldOver(r2, rs, lo, hi);
    if (!held && !(date != null && ends.length >= 2 && rs.every(_open) && !liveToday(r2) && !betweenOpen)) return;
    final byNode = {for (final x in rs) x.node: x};
    // 본선 줄에만 있는 역(그날 아직 없던 새 선형의 역, 鹿児島本線 1970 スペースワールド)은 그 구간의 다른 시기 선형으로 접는다
    final kept = <_R>[items[lo]];
    var run = <_R>[];
    for (var k = lo + 1; k <= hi; k++) {
      final src = byNode[items[k].node];
      if (src == null) {
        run.add(items[k]);
        continue;
      }
      if (run.isNotEmpty) {
        folds.add(_Fold(
          anchor: kept.last,
          up: false,
          rows: [for (final x in run) _R(x.row.copy(selectable: false), x.route)],
          rejoin: items[k].node,
          period: periodBuilt([kept.last.node, for (final x in run) x.node, items[k].node], const [], run),
        ));
        run = [];
      }
      kept.add(_R(held ? src : src.copy(state: StopState.open, selectable: true, clearClose: true), r2));
    }
    items = [...items.sublist(0, lo), ...kept, ...items.sublist(hi + 1)];
  }

  /// 그날 [r2]의 역([rs])과 칸이 모두 운휴 중이고, 본선 줄의 [lo]–[hi] 칸은 모두 아직 생기기 전인가.
  bool _heldOver(String r2, List<SelectorRow> rs, int lo, int hi) {
    if (rs.isEmpty || !rs.every((x) => x.state == StopState.suspended)) return false;
    for (var k = 0; k + 1 < rs.length; k++) {
      final es = net.edgesBetween(r2, rs[k].node, rs[k + 1].node);
      if (es.isEmpty || es.any((e) => net.lifeOn(e, date) != LifeState.suspended)) return false;
    }
    for (var k = lo; k < hi; k++) {
      final es = net.edgesBetween(items[k + 1].route, items[k].node, items[k + 1].node);
      if (es.isEmpty || es.any((e) => net.lifeOn(e, date) != LifeState.before)) return false;
    }
    return true;
  }

  StitchedLine run() {
    final main = rows(mainRoute);
    if (main == null) return const StitchedLine(main: RouteRows(routeId: '', rows: [], openGaps: [], sectionGaps: [], sectionEnds: []), folds: [], origin: {}, used: {}, foreignKm: {});
    used.add(mainRoute);
    items = [for (final r in main.rows) _R(r, mainRoute)];
    var unfinished = true;
    for (var guard = 0; guard < _stitchLimit; guard++) {
      // 처리하지 않은 같은 노선 링크 하나
      _R? at;
      SelectorLink? link;
      for (final x in items) {
        for (final l in sameLineLinks(x.row)) {
          final key = '${x.route}\u0000${x.row.seq}\u0000${l.otherRouteId}\u0000${l.nextStop}';
          if (done.contains(key)) continue;
          done.add(key);
          at = x;
          link = l;
          break;
        }
        if (link != null) break;
      }
      if (link == null || at == null) {
        unfinished = false;
        break;
      }
      final r2 = r2Of(link);
      if (r2 == null) continue;
      final r2rows = rows(r2)!.rows;
      if (r2rows.isEmpty) continue;
      final mn = {for (final x in items) x.node};
      final sh = [for (var k = 0; k < r2rows.length; k++) if (mn.contains(r2rows[k].node)) k];
      if (sh.isEmpty) continue;
      // 첫 역과 마지막 역을 잇는 조각은 고리를 닫는다
      final first = items.first.node, last = items.last.node;
      if (items.length > 2 && first != last && {r2rows.first.node, r2rows.last.node}.containsAll({first, last})) {
        used.add(r2);
        final closing = r2rows.firstWhere((x) => x.node == first);
        final ring = [...walk(r2, last, b: first), _R(closing, r2)];
        _joined(items.last, ring, null);
        items = [...items, ...ring];
        continue;
      }
      // 따로 된 역이 없는 계통
      if (r2rows.every((x) => mn.contains(x.node))) {
        zeroOwn(r2);
        continue;
      }
      var bypass = sh.contains(0) && sh.contains(r2rows.length - 1) && r2rows.length > 2;
      // 그 선형의 끝 역이 그날 아직 없거나 이미 끝나 행에서 빠졌어도, 선로가 본선 줄의 그 역까지 이어지면 같은 우회다(鹿児島本線 1950 枝光–八幡（旧）–1955년에 생긴 八幡)
      final farEnd = bypass ? null : _hiddenEnd(r2, r2rows, mn);
      late String a;
      String? b;
      late int ia;
      late int ib;
      late List<_R> own;
      late List<int> region;
      if (bypass) {
        a = r2rows.first.node;
        b = r2rows.last.node;
        ia = idx(a);
        ib = idx(b);
        if (ia > ib) {
          (a, b) = (b, a);
          (ia, ib) = (ib, ia);
        }
        own = walk(r2, a, b: b);
        region = [for (var k = ia + 1; k < ib; k++) k];
      } else if (farEnd != null) {
        bypass = true;
        a = farEnd.near;
        b = farEnd.far;
        ia = idx(a);
        ib = idx(b);
        own = walk(r2, a);
        if (ia > ib) {
          (a, b) = (b, a);
          (ia, ib) = (ib, ia);
          own = rev(own);
        }
        region = [for (var k = ia + 1; k < ib; k++) k];
      } else {
        final jr = sh.last < r2rows.length - 1 ? sh.last : sh.first;
        a = r2rows[jr].node;
        ia = idx(a);
        ib = ia;
        // 구간만 속한 계통이 줄의 역을 지나가면 링크의 다음 역이 있는 쪽이다(会津線 西若松: 会津若松 쪽)
        final nk = pieces.containsKey(r2) && jr > 0 && jr < r2rows.length - 1 ? r2rows.indexWhere((x) => x.node == link!.nextStop) : -1;
        own = walk(r2, a, forward: nk >= 0 ? nk > jr : jr == sh.last && jr < r2rows.length - 1);
        final up = upOf(at, link);
        region = up ? [for (var k = 0; k < ia; k++) k] : [for (var k = ia + 1; k < items.length; k++) k];
      }
      if (own.isEmpty) continue;
      final mainLive = region.any((k) => openThen(items[k]));
      final r2Open = own.any(openThen);
      // 그날 두 선형이 모두 다니지 않을 때, 옛 선형은 운휴 중이고 본선 구간은 아직 열지 않은 새 선형뿐이면 그날의 길은 운휴 중인 옛 선형이다.
      // 새 선형을 줄기에 두고 옛 선형을 접으면 그날 있던 길이 접힌 줄로 숨었다(常磐線 2011-03-12~2016-12-10 駒ケ嶺–浜吉田,
      // 石巻線 2011–2015 浦宿–女川, 京急空港線 1991–1993 穴守稲荷–羽田空港, 10-2회차 D3). 운휴 역은 운휴 그대로다
      final r2Held = date != null &&
          !mainLive &&
          !r2Open &&
          own.any((x) => x.row.state == StopState.suspended) &&
          region.isNotEmpty &&
          region.every((k) => items[k].row.state == StopState.beforeOpen);
      final r2Way = r2Open || r2Held;
      // 같은 시기에 함께 다닌 구간은 진짜 지선이다. 다만 그날 그 구간의 유일한 길이면 잇는다 (날짜별, 결정 B)
      if (region.isNotEmpty) {
        final whole2 = (undated(r2) ?? rows(r2)!).rows.where((x) => !mn.contains(x.node)).toList();
        final regNodes = {for (final k in region) items[k].node};
        final wholeMain = (undated(mainRoute) ?? main).rows.where((x) => regNodes.contains(x.node)).toList();
        if (wholeMain.isNotEmpty && whole2.isNotEmpty && !exclusive(span(whole2), span(wholeMain)) && !(r2Way && !mainLive)) continue;
      }
      if (liveToday(r2) && mainLive && !bypass) continue;
      used.add(r2);
      final up = !bypass && upOf(at, link);
      if (r2Way && !mainLive) {
        // 그날의 길이 r2다: 본선 줄에 잇고, 본선의 그 구간은 다른 시기 선형으로 접는다
        final frows = [for (final k in region) _R(items[k].row.copy(selectable: date == null && items[k].row.selectable), items[k].route)];
        final seq = <_R>[...own];
        if (!bypass) {
          final tail = tailOf(r2, own.last.node, false);
          seq.addAll(date != null && tail.every((x) => !_open(x.row)) ? [for (final x in tail) _R(_closed(x.row), x.route)] : tail);
        }
        if (bypass) {
          final anchorRow = items[ia];
          _joined(items[ia], seq, items[ib]);
          items = [...items.sublist(0, ia + 1), ...seq, ...items.sublist(ib)];
          if (frows.isNotEmpty) {
            folds.add(_Fold(anchor: anchorRow, up: false, rows: frows, rejoin: b, period: periodBuilt([items[ia].node, for (final x in frows) x.node, ?b], own, frows)));
          }
        } else if (!up) {
          final anchorRow = items[ia];
          _joined(items[ia], seq, null);
          items = [...items.sublist(0, ia + 1), ...seq];
          if (frows.isNotEmpty) folds.add(_Fold(anchor: anchorRow, up: false, rows: frows, period: periodNew(frows)));
        } else {
          final anchorRow = items[ia];
          final back = rev(seq);
          _joined(null, back, items[ia]);
          items = [...back, ...items.sublist(ia)];
          // 접힌 행은 늘 화면 순서(위→아래)다. 본선 구간(region)은 이미 그 순서라 뒤집지 않는다(瀬戸線 1965 栄町·東大手, 総武本線 1965 東京–錦糸町)
          if (frows.isNotEmpty) folds.add(_Fold(anchor: anchorRow, up: true, rows: frows, period: periodNew(frows)));
        }
        continue;
      }
      if (region.isEmpty && !bypass) {
        // 줄 끝 너머로 곧게 이어지는 구간
        final closed = date != null && own.every((x) => !_open(x.row));
        final rowsOut = [for (final x in own) closed ? _R(_closed(x.row), x.route) : x];
        if (up) {
          final back = rev(rowsOut);
          _joined(null, back, items[ia]);
          items = [...back, ...items.sublist(ia)];
        } else {
          _joined(items[ia], rowsOut, ia + 1 < items.length ? items[ia + 1] : null);
          items = [...items.sublist(0, ia + 1), ...rowsOut, ...items.sublist(ia + 1)];
        }
        continue;
      }
      // 다른 시기 선형: 갈라지는 역에 접힌 줄 하나
      // 오늘도 다니는 같은 노선 구간(筑肥線 山本~伊万里)은 접힌 옛 선형의 꼬리로 끌어오지 않는다. 그 구간은 칩이다
      final tail = bypass ? <_R>[] : tailOf(r2, own.last.node, true);
      final frows = [for (final x in [...own, ...tail]) _R(x.row.copy(selectable: date == null && x.row.selectable), x.route)];
      folds.add(_Fold(anchor: items[ia], up: up, rows: up ? rev(frows) : frows, rejoin: b, period: periodOld(own)));
    }
    // 연결마다 반복 1번을 쓴다. 한도에 닿았으면 남은 계통이 본선에 이어지지 않은 채다
    if (unfinished) LimitWatch.hit('이어 그리기: $lineId $mainRoute 반복 $_stitchLimit번으로 끝나지 않음');
    // 그날 열린 줄 끝에서 같은 노선 조각이 하나만 이어지면 한 줄이다 (둘 이상이면 갈라짐이라 칩)
    while (items.isNotEmpty) {
      final t = items.last;
      if (!openThen(t)) break;
      final have = {for (final x in items) x.node};
      final cand = [
        for (final r in lineRoutes)
          if (free(r))
            if ((date == null ? todays(r) : rows(r))?.rows case final rs?
                when rs.isNotEmpty && rs.first.node == t.node && rs.take(2).every((x) => x.state != StopState.beforeOpen) && !rs.skip(1).any((x) => have.contains(x.node)) ||
                    pieces.containsKey(r) && rs.length > 1 && rs.last.node == t.node && rs.every((x) => x.state != StopState.beforeOpen) && !rs.take(rs.length - 1).any((x) => have.contains(x.node)))
              r,
      ];
      if (cand.length != 1) break;
      used.add(cand.single);
      final more = walk(cand.single, t.node);
      _joined(t, more, null);
      items = [...items, ...more];
    }
    // 이어짐 줄이 가리키지 않아도 따로 된 역이 없는 계통은 같은 규칙이다
    for (final r in lineRoutes) {
      if (!free(r)) continue;
      final rs = rows(r)!.rows;
      final mn = {for (final x in items) x.node};
      if (rs.isNotEmpty && rs.every((x) => mn.contains(x.node))) zeroOwn(r);
    }
    _mend();
    if (exclude.isEmpty) s.claimed.addAll(used.difference({mainRoute}));
    // 그날 이 줄에 쓴 계통으로 가는 같은 노선 링크는 지운다
    // 구간만 속한 계통은 이 줄에 그린 쪽으로 가는 링크만 지운다
    final drawn = {
      for (final x in items) '${x.route}\u0000${x.node}',
      for (final f in folds)
        for (final x in f.rows) '${x.route}\u0000${x.node}',
    };
    bool keep(SelectorLink l) =>
        l.kind == 'transfer' ||
        !used.contains(l.otherRouteId) ||
        (pieces.containsKey(l.otherRouteId) && !drawn.contains('${l.otherRouteId}\u0000${l.nextStop}'));
    for (final x in items) {
      x.row = x.row.copy(links: [for (final l in x.row.links) if (keep(l)) l], goneLinks: [for (final l in x.row.goneLinks) if (keep(l)) l]);
    }
    // 접힌 선형 안에는 같은 노선 다른 계통으로 가는 이어짐을 그리지 않는다. 그 계통은 본선 줄이거나 다른 접힌 줄·칩이다
    // 본선 줄에 같은 노선·같은 다음 역 이어짐이 이미 있으면 접힌 선형에서 또 그리지 않는다 (筑肥線 博多（旧）의 鹿児島本線 吉塚 방면)
    final mainLinks = {
      for (final x in items)
        for (final l in [...x.row.links, ...x.row.goneLinks])
          if (l.kind != 'transfer') '${l.otherLineId}\u0000${l.nextStop}',
    };
    bool keepInFold(SelectorLink l) =>
        l.kind == 'transfer' || (!lineRoutes.contains(l.otherRouteId) && !mainLinks.contains('${l.otherLineId}\u0000${l.nextStop}'));
    for (final f in folds) {
      for (final x in f.rows) {
        x.row = x.row.copy(links: [for (final l in x.row.links) if (keepInFold(l)) l], goneLinks: [for (final l in x.row.goneLinks) if (keepInFold(l)) l]);
      }
    }
    // 이관 표시가 붙은 역이라도 이은 같은 노선의 다른 계통에 그날 그 역이 자기 역(이관 표시 없음)으로 있으면 그 행을 쓴다.
    // 그 역이 이관 띠의 끝이자 다음 구간의 기점이다 (鹿児島本線 川内: 본선 계통에서는 이관 구간 끝 역, 川内~鹿児島 계통에서는 기점)
    final ownRow = <String, (SelectorRow, String)>{};
    for (final r in used) {
      for (final x in rows(r)?.rows ?? const <SelectorRow>[]) {
        // 그날(날짜 모름은 지금) 그 계통의 현재 역일 때만이다. 끝난 옛 선형(北陸本線 谷浜–直江津 ~1969)의 행은 쓰지 않는다
        if (x.handedTo == null && x.savedAs == null && (date == null ? x.closeYear == null : _open(x))) ownRow.putIfAbsent('${x.node}\u0000$r', () => (x, r));
      }
    }
    items = [
      for (final x in items)
        if (x.row.handedTo != null || x.row.savedAs != null)
          if ([for (final r in used) if (r != x.route) ownRow['${x.node}\u0000$r']].nonNulls.firstOrNull case final own?)
            _R(own.$1.copy(links: x.row.links, goneLinks: x.row.goneLinks), own.$2)
          else
            x
        else
          x,
    ];
    // 이어 붙인 역은 그날 이은 계통 가운데 하나라도 그 역을 열었으면 열린 역이다
    if (date != null) {
      final openRow = <String, (SelectorRow, String)>{};
      for (final r in used) {
        for (final x in rows(r)?.rows ?? const <SelectorRow>[]) {
          if (_open(x)) openRow.putIfAbsent(x.node, () => (x, r));
        }
      }
      items = [
        for (final x in items)
          if (!_open(x.row) && openRow[x.node] != null) _R(openRow[x.node]!.$1.copy(links: x.row.links, goneLinks: x.row.goneLinks), openRow[x.node]!.$2) else x,
      ];
    }
    _pieceEnds();
    return _finish();
  }

  /// 이관 사슬 앞 노선의 옛 선형 계통. 끊긴 자리를 잇는 후보로만 쓴다
  late final List<String> earlier = date == null ? const <String>[] : s.earlierOf(lineId);

  /// 끊긴 자리 잇기 (10회차 W6-D). 날짜를 고른 줄에 그날 탈 수 없는 칸이 이어진 묶음이 있고 그 위나 아래에 탈 수 있는 칸이 남았는데,
  /// 같은 노선 계통(그날 조각, 이관 사슬 앞 노선의 옛 선형 포함)의 그날 열린 칸이 묶음 위·아래 토막의 역을 이으면 그 길이 그날의 줄이다.
  /// 묶음이 줄 끝까지면 그 끝 역이 아래(위) 토막이다(京王線 新宿–笹塚 옛 선형 ~1978, 青い森鉄道 野内–青森 = 東北本線 옛 선형 ~1968).
  /// 길은 역 행이 아니라 칸(노드 공유)으로 찾는다: 사이 역이 그날 모두 개업 전·폐지여도(伯備線 豪渓–美袋 ~1956), 계통 사이 연결 줄이
  /// 없어도(近鉄大阪線 西青山–東青山 ~1975), 계통 둘을 거쳐도(東北本線 岩切–利府–品井沼 ~1956), 갈림 노드가 그날 본선의 숨은 노드여도
  /// (近鉄名古屋線 江戸橋 ~1955) 잇는다. 본선의 그 사이 행은 접힌 줄로 보낸다. 그날 위·아래 토막에서 탈 수 있던 행(막다른 쪽)은
  /// 접힌 줄에서도 고를 수 있다(旭川市街軌道 近文線 大町5丁目–春光台前 1950~1956). 같은 노선 계통이 잇지 못하는 끊김은 실제 끊김이라 그대로다
  void _mend() {
    if (date == null) return;
    for (var guard = 0; guard < _stitchLimit; guard++) {
      if (!_mendOnce()) return;
    }
    LimitWatch.hit('끊긴 자리 잇기: $lineId $mainRoute 반복 $_stitchLimit번으로 끝나지 않음');
  }

  bool _mendOnce() {
    final n = items.length;
    if (n < 3) return false;
    final gaps = [for (var k = 0; k + 1 < n; k++) _gap(items[k], items[k + 1])];
    for (var g = 0; g < n - 1; g++) {
      if (gaps[g].open) continue;
      var h = g;
      while (h + 1 < n - 1 && !gaps[h + 1].open) {
        h++;
      }
      // 줄 전체가 그날 탈 수 없으면(노선 전체가 개업 전·폐지) 잇지 않는다
      if ((g > 0 || h + 1 < n - 1) && _detour(g, h, gaps)) return true;
      g = h;
    }
    return false;
  }

  /// 칸 [g]..[h]가 그날 탈 수 없는 묶음이다. 위 토막(그 위로 열린 칸으로 이어진 행, 줄 머리면 첫 역)의 역에서 아래 토막의 역으로 가는
  /// 같은 노선 계통의 그날 열린 칸 길을 찾아(가장 짧은 길) 줄에 잇는다
  bool _detour(int g, int h, List<({bool open, bool section, SectionEnd end})> gaps) {
    final n = items.length;
    var top = g;
    while (top > 0 && gaps[top - 1].open) {
      top--;
    }
    var bot = h + 1;
    while (bot < n - 1 && gaps[bot].open) {
      bot++;
    }
    // 같은 노드가 두 번이면 묶음에 가까운 행이다
    final src = <String, int>{for (var k = top; k <= g; k++) items[k].node: k};
    final dst = <String, int>{for (var k = bot; k > h; k--) items[k].node: k};
    final shown = {for (final x in items) x.node};
    final inside = {for (var k = g + 1; k <= h; k++) items[k].node};
    final mine = {for (final x in items) x.route};
    final day = net.rideDate(date);
    final adj = <String, List<(String, String)>>{};
    for (final r in {...lineRoutes, ...earlier}) {
      if (exclude.contains(r) || s.claimed.contains(r) || s.extra.contains(r) || rows(r) == null) continue;
      // 접힌 줄로 쓴 계통은 그 접힌 줄을 거두고 쓴다. 다른 계통과 한 접힌 줄이면 쓰지 않는다
      if (!mine.contains(r) && folds.any((f) => f.rows.any((x) => x.route == r) && f.rows.any((x) => x.route != r))) continue;
      final stops = net.stops(r);
      final piece = pieces[r];
      for (final span in net.hopSpans(r)) {
        if (!span.edges.any((e) => net.edgeUsable(r, e, day).ridable)) continue;
        for (var k = span.lo; k < span.hi; k++) {
          final a = stops[k].node, b = stops[k + 1].node;
          // 구간만 속한 계통은 그 구간 안 칸만, 줄에 이미 쓴 계통은 줄에 없는 노드(그날 숨은 역·분기점)로 가는 칸만이다
          if (piece != null && !(piece.has(stops[k].seq) && piece.has(stops[k + 1].seq))) continue;
          if (mine.contains(r) && shown.contains(a) && shown.contains(b)) continue;
          (adj[a] ??= []).add((b, r));
          (adj[b] ??= []).add((a, r));
        }
      }
    }
    // 위 토막에서 너비 우선. 줄의 다른 역은 지나지 않는다(묶음 안 역은 접힐 행이라 지나도 된다)
    final prev = <String, (String, String)>{};
    final seen = {...src.keys};
    var frontier = [...src.keys];
    String? hit;
    while (frontier.isNotEmpty && hit == null) {
      final next = <String>[];
      for (final u in frontier) {
        for (final (v, r) in adj[u] ?? const <(String, String)>[]) {
          if (seen.contains(v)) continue;
          final target = dst.containsKey(v);
          if (!target && shown.contains(v) && !inside.contains(v)) continue;
          seen.add(v);
          prev[v] = (u, r);
          if (target) {
            hit = v;
            break;
          }
          next.add(v);
        }
        if (hit != null) break;
      }
      frontier = next;
    }
    if (hit == null) return false;
    final back = <(String, String)>[];
    var v = hit;
    for (var p = prev[v]; p != null; p = prev[v]) {
      back.add((v, p.$2));
      v = p.$1;
    }
    final ia = src[v]!, ib = dst[hit]!;
    final hops = back.reversed.toList();
    final via = {for (final (_, r) in hops) r};
    SelectorRow? rowOf(String r, String node) {
      for (final x in rows(r)?.rows ?? const <SelectorRow>[]) {
        if (x.node == node) return x;
      }
      return null;
    }

    // 길의 노드는 그 칸의 계통 행으로, 그 계통에서 숨은 노드면 길의 다른 계통 행으로 적는다. 어디서도 숨은 노드는 적지 않는다
    final seq = <_R>[];
    for (final (node, r) in hops.take(hops.length - 1)) {
      if (rowOf(r, node) case final x?) {
        seq.add(_R(x, r));
        continue;
      }
      for (final o in via) {
        if (rowOf(o, node) case final x?) {
          seq.add(_R(x, o));
          break;
        }
      }
    }
    final frows = [
      for (var k = ia + 1; k < ib; k++) _R(items[k].row.copy(selectable: (k <= g || k > h) && items[k].row.selectable), items[k].route),
    ];
    // 접힌 줄의 기간: 묶음에 개업 전 칸이 있으면 그 칸이 모두 열린 해, 곧 그 선형이 다시 노선의 길이 된 해(「YYYY~」)다.
    // 폐지 칸뿐이면 끊긴 해(「~YYYY」)다. 둘 다 모르면 갈아 끼운 선형의 규칙(periodBuilt)이다
    final ends = [for (var k = g; k <= h; k++) gaps[k].end];
    int? yearNum(String y) => y.length < 4 ? null : int.tryParse(y.substring(0, 4));
    final opens = [
      for (final e in ends)
        if (e.opens case final y? when yearNum(y) != null) y,
    ];
    final cut = [
      for (final e in ends)
        if (e.year case final y? when yearNum(y) != null) y,
    ];
    final period = opens.isNotEmpty
        ? '${opens.reduce((x, y) => yearNum(x)! >= yearNum(y)! ? x : y)}~'
        : cut.isNotEmpty
            ? '~${cut.reduce((x, y) => yearNum(x)! <= yearNum(y)! ? x : y)}'
            : periodBuilt([items[ia].node, for (final x in frows) x.node, items[ib].node], seq, frows);
    folds.removeWhere((f) => f.rows.any((x) => via.contains(x.route) && !mine.contains(x.route)));
    used.addAll(via);
    final anchor = items[ia], rejoin = items[ib];
    _join(anchor, seq.isEmpty ? rejoin : seq.first, hops.first.$2);
    if (seq.isNotEmpty) _join(seq.last, rejoin, hops.last.$2);
    if (frows.isNotEmpty) folds.add(_Fold(anchor: anchor, up: false, rows: frows, rejoin: rejoin.node, period: period));
    items = [...items.sublist(0, ia + 1), ...seq, ...items.sublist(ib)];
    return true;
  }

  /// 구간만 속한 계통이 이 줄에 그리지 않은 쪽으로 그날 이어지면 그 이음을 단다(그 구간의 끝 역과 만나는 역).
  /// 끝 역의 행은 그 계통의 것이라 자기 노선으로 가는 링크가 없고(桜島線 1955 大阪의 城東線, 河東線 1990 須坂의 長野線),
  /// 만나는 역의 행은 같은 노선으로 이은 쪽 링크 하나만 갖는다(参宮線 1955 相可口의 紀勢東線)
  void _pieceEnds() {
    for (var k = 0; k < items.length; k++) {
      for (final r in pieces.keys) {
        if (!_open(items[k].row)) continue;
        final near = [for (final j in [k - 1, k + 1]) if (j >= 0 && j < items.length && items[j].route == r) j];
        if (items[k].route != r && near.isEmpty) continue;
        final all = s.screen(r, date)?.rows ?? const <SelectorRow>[];
        final gaps = s.screen(r, date)?.sectionGaps ?? const <bool>[];
        int at(String node) => all.indexWhere((x) => x.node == node);
        final here = at(items[k].node);
        if (here < 0) continue;
        // 줄에서 옆 역이 그 계통의 어느 쪽인가. 만나는 역의 행도 그 계통의 역이다(옆이 그 계통의 행일 때)
        final drawn = <int, bool>{};
        for (final j in [k - 1, k + 1]) {
          if (j < 0 || j >= items.length || items[k].route != r && items[j].route != r) continue;
          final i = at(items[j].node);
          if (i >= 0 && i != here) drawn[i < here ? -1 : 1] = j > k;
        }
        for (final step in const [-1, 1]) {
          if (drawn.containsKey(step)) continue;
          SelectorRow? next, last;
          for (var i = here + step; i >= 0 && i < all.length; i += step) {
            final gap = step > 0 ? i - 1 : i;
            if (gap < gaps.length && !gaps[gap]) break;
            if (!_open(all[i])) continue;
            next ??= all[i];
            last = all[i];
          }
          final to = next?.node;
          if (to == null || items[k].row.links.any((l) => l.otherRouteId == r && l.nextStop == to)) continue;
          final edge = k == 0 || k == items.length - 1;
          items[k] = _R(
            items[k].row.copy(links: [
              ...items[k].row.links,
              SelectorLink(
                seq: items[k].row.seq,
                kind: edge ? 'continue' : 'branch',
                otherLineId: net.lineOnDate(r, date),
                otherRouteId: r,
                validFromLo: null,
                validToHi: null,
                // 곧장 가는 쪽: 그 계통의 다른 쪽이 줄에서 아래면 위쪽 분기다
                side: edge ? null : (drawn[-step] ?? false ? 'up' : 'down'),
                nextStop: to,
                terminal: last?.node,
              ),
            ]),
            items[k].route,
          );
        }
      }
    }
  }

  /// 행 사이 상태: 두 역을 잇는 계통의 그 칸 값을 쓴다. 이은 자리면 이은 계통이 먼저다
  ({bool open, bool section, SectionEnd end}) _gap(_R p, _R q) {
    for (final r in {?_joinOf(p, q), q.route, p.route, ...used}) {
      final rr = rows(r);
      if (rr == null) continue;
      for (var k = 0; k + 1 < rr.rows.length; k++) {
        final a = rr.rows[k].node, b = rr.rows[k + 1].node;
        if ((a == p.node && b == q.node) || (a == q.node && b == p.node)) {
          return (
            open: k < rr.openGaps.length ? rr.openGaps[k] : true,
            section: k < rr.sectionGaps.length ? rr.sectionGaps[k] : true,
            end: k < rr.sectionEnds.length ? rr.sectionEnds[k] : const SectionEnd(),
          );
        }
      }
    }
    // 두 역이 이웃한 칸으로 있는 계통이 없다. 한도가 아니라 정한 기본값이다: 그날 없던 새 선형의 역을 옛 선형 줄에
    // 이어 붙인 자리(鹿児島本線 枝光–八幡（旧）–八幡, 1950)가 이 길을 타고, 영업 중인 칸으로 그린다
    return (open: true, section: true, end: const SectionEnd());
  }

  // ---- 번호, 행 사이 상태, km ----
  StitchedLine _finish() {
    var next = 0;
    final origin = <int, StitchOrigin>{};
    final foreign = <int>{};
    SelectorRow renum(_R x) {
      final n = next++;
      origin[n] = (routeId: x.route, seq: x.row.seq);
      return x.row.copy(seq: n);
    }

    final gapOf = _gap;

    // 역 개업 해는 그 노드의 같은 노선 모든 계통(옛 선형 포함) 가운데 가장 이른 정차 해다(会津線 湯野上温泉 1932, 5회차 R10)
    final firstOpen = <String, String>{};
    for (final r in s.network.routesOfLine(lineId)) {
      final stopsAt = {for (final st in net.stops(r)) if (st.isStop) st.node};
      for (final row in rows(r)?.rows ?? const <SelectorRow>[]) {
        final y = row.openYear;
        if (y == null || row.passing || !stopsAt.contains(row.node)) continue;
        final had = firstOpen[row.node];
        if (had == null || y.compareTo(had) < 0) firstOpen[row.node] = y;
      }
    }
    _R earliest(_R x) {
      final y = firstOpen[x.row.node];
      return y == null || x.row.openYear == null || y.compareTo(x.row.openYear!) >= 0 ? x : _R(x.row.copy(openYearAs: y), x.route);
    }

    RouteRows pack(String routeId, List<_R> list) {
      final gaps = [for (var k = 0; k + 1 < list.length; k++) gapOf(list[k], list[k + 1])];
      return RouteRows(
        routeId: routeId,
        rows: [for (final x in list) renum(earliest(x))],
        openGaps: [for (final g in gaps) g.open],
        sectionGaps: [for (final g in gaps) g.section],
        sectionEnds: [for (final g in gaps) g.end],
      );
    }

    final kmMain = _chain(items);
    final mainRows = pack(mainRoute, kmMain);
    final seqOf = <_R, int>{for (var k = 0; k < kmMain.length; k++) kmMain[k]: mainRows.rows[k].seq};
    for (final k in _bandRows) {
      if (k < mainRows.rows.length) foreign.add(mainRows.rows[k].seq);
    }
    final out = <StitchFold>[];
    for (final f in folds) {
      final anchorIdx = kmMain.indexWhere((x) => identical(x, f.anchor) || x.node == f.anchor.node);
      if (anchorIdx < 0) continue;
      final rowsKm = _chainFold(f, kmMain, anchorIdx);
      final pk = pack(f.rows.first.route, rowsKm);
      final rejoinIdx = f.rejoin == null ? -1 : kmMain.indexWhere((x) => x.node == f.rejoin);
      final dead = date == null && _deadIn(mainRows, anchorIdx, f.up);
      final anchorRow = mainRows.rows[anchorIdx];
      final rejoinRow = rejoinIdx < 0 ? null : mainRows.rows[rejoinIdx];
      final edgeHead = gapOf(kmMain[anchorIdx], f.up ? rowsKm.last : rowsKm.first);
      final edgeTail = rejoinIdx < 0 ? null : gapOf(rowsKm.last, kmMain[rejoinIdx]);
      final frame = f.up
          ? RouteRows(
              routeId: pk.routeId,
              rows: [...pk.rows, anchorRow],
              openGaps: [...pk.openGaps, edgeHead.open],
              sectionGaps: [...pk.sectionGaps, edgeHead.section],
              sectionEnds: [...pk.sectionEnds, edgeHead.end],
            )
          : RouteRows(
              routeId: pk.routeId,
              rows: [anchorRow, ...pk.rows, ?rejoinRow],
              openGaps: [edgeHead.open, ...pk.openGaps, ?edgeTail?.open],
              sectionGaps: [edgeHead.section, ...pk.sectionGaps, ?edgeTail?.section],
              sectionEnds: [edgeHead.end, ...pk.sectionEnds, ?edgeTail?.end],
            );
      out.add(StitchFold(
        frame: frame,
        anchor: seqOf[kmMain[anchorIdx]]!,
        up: f.up,
        // 날짜 모름에서 고를 수 있는지는 역 행이 정한다(1950 뒤 여객 정차). 폐지된 본선 칸 안의 접힌 줄도 폐지된 본선 역과 같다 (2026-11-23)
        rows: pk,
        rejoin: rejoinIdx < 0 ? null : mainRows.rows[rejoinIdx].seq,
        period: f.period,
        count: pk.rows.length,
        dead: dead,
      ));
    }
    return StitchedLine(main: mainRows, folds: out, origin: origin, used: used, foreignKm: foreign);
  }

  /// 날짜 모름에서 접힌 줄을 품은 본선 칸이 오늘 폐지됐는가(흐리게 그린다. 고를 수 있는지는 바꾸지 않는다)
  bool _deadIn(RouteRows main, int anchorIdx, bool up) {
    final k = up ? anchorIdx - 1 : anchorIdx;
    if (k < 0 || k >= main.sectionGaps.length) return false;
    return !main.sectionGaps[k];
  }

  final _shifts = <String, List<double>>{};

  /// 그날의 누적 km와 지금 누적 km의 차. 날짜를 모르면 지금 km다 (DESIGN §2.8 C)
  double _shift(String route, int at) => date == null ? 0 : (_shifts[route] ??= net.kmShift(route, date!))[at];

  final _dated = <String, Set<int>>{};

  bool _estAt(String route, int at, NetStop stop) =>
      stop.kmEstimated && !(date != null && (_dated[route] ??= net.datedStops(route, date!)).contains(at));

  double? _kmOf(String route, int at, NetStop stop) {
    final km = stop.kmCum, by = km == null ? 0.0 : _shift(route, at);
    return km == null || by == 0 ? km : double.parse((km + by).toStringAsFixed(3));
  }

  ({double km, bool est})? _official(String route, String node) {
    for (final (at, st) in net.stops(route).indexed) {
      if (st.node == node && st.kmCum != null) return (km: _kmOf(route, at, st)!, est: _estAt(route, at, st));
    }
    return null;
  }

  ({double d, bool est})? _dist(_R a, _R b) {
    for (final r in {?_joinOf(a, b), b.route, a.route, ...used}) {
      final d = _distOn(r, a.node, b.node);
      if (d != null) return d;
    }
    return null;
  }

  double _round(double v) => (v * 10).roundToDouble() / 10;

  /// [nodes]를 모두 지나는 계통 (그날 이은 계통 가운데, [prefer]를 먼저)
  String? _through(List<String> nodes, String prefer) {
    for (final r in {prefer, ...used}) {
      final on = {for (final st in net.stops(r)) st.node};
      if (nodes.every(on.contains)) return r;
    }
    return null;
  }

  ({double d, bool est})? _distOn(String r, String a, String b) {
    final stops = net.stops(r);
    List<int> at(String node) => [for (final (i, st) in stops.indexed) if (st.node == node && st.kmCum != null) i];
    // 같은 역을 두 번 지나는 계통(大江戸線 都庁前, ユーカリが丘線 公園)은 위 역 다음에 처음 나오는 자리로 잰다. 없으면 가장 가까운 자리다
    (int, int)? best;
    int cost((int, int) p) => p.$2 > p.$1 ? p.$2 - p.$1 : stops.length + p.$1 - p.$2;
    for (final i in at(a)) {
      for (final j in at(b)) {
        if (best == null || cost((i, j)) < cost(best)) best = (i, j);
      }
    }
    if (best == null) return null;
    final (i, j) = best;
    return (d: (_kmOf(r, j, stops[j])! - _kmOf(r, i, stops[i])!).abs(), est: _estAt(r, i, stops[i]) || _estAt(r, j, stops[j]));
  }

  /// 그날의 영업거리 (결정 A): 그날 다닌 길의 구간 거리를 잇는다.
  /// 이관 띠는 화면 이관 괄호와 같은 계산(역 사이 칸마다 위·아래 역의 이관 구간)으로 잡는다. 띠 안 역(띠 안 폐역 포함)은 이어받은 노선 km,
  /// 띠 끝 역 너머가 다른 계통(법적으로 따로인 구간)이면 그 역이 새 기점이다. 추정 km 역은 다음 역을 재는 기준이 되지 않는다
  List<_R> _chain(List<_R> list) {
    if (list.isEmpty) return list;
    // 날짜 모름은 이 노선 자신의 계통만 원점이 된다. 줄 머리에 붙은 다른 노선 계통의 기점(桟橋線의 駅前線 高知駅前)을 0으로 잡으면
    // 이 노선 km가 그 노선 길이만큼 밀렸다(桟橋線 0.0–2.4가 3.2로 끝남, 10-2회차 D2). 날짜가 있으면 그날 다니는 계통이다
    bool liveRoute(String r) => date == null ? net.routes[r]!.lineId == lineId : openOn(r, rows(r));
    // km 원점은 그날 다니는 계통의 기점(km 0) 행이다. 계통 km는 그 계통 기점에서 잰 값이라, 줄 머리에 붙은 다른 계통 조각의 중간 km
    // (福知山線 1965 尼崎港線 尼崎港 4.6, 塚口에서 잼)로 잡으면 본선 km가 통째로 밀린다. 기점 행이 없을 때만 맨 위 공식 km 행이다
    var o = list.indexWhere((x) => _official(x.route, x.node)?.km == 0 && liveRoute(x.route));
    // 기점 행이 없으면 그날 줄의 맨 위 역이 0이다(그날의 영업거리, DESIGN §8.3 km 결정 A). 그 역의 계통 중간 km(内子線 1965 内子（旧） 5.6)를 원점으로 쓰지 않는다
    var zeroAtTop = false;
    // 줄 머리가 그날 이 노선에 속한 다른 노선 구간이면 거기가 그날의 기점이다(西成線 1955 大阪, 左沢線 1986 山形)
    if (pieces.containsKey(list.first.route) && _open(list.first.row)) {
      o = 0;
      zeroAtTop = true;
    }
    if (o < 0) {
      o = list.indexWhere((x) => _official(x.route, x.node) != null && liveRoute(x.route));
      zeroAtTop = o >= 0;
    }
    if (o < 0) o = list.indexWhere((x) => _official(x.route, x.node)?.km == 0);
    if (o < 0) o = list.indexWhere((x) => _official(x.route, x.node) != null);
    if (o < 0) return list;
    final n = list.length;
    final km = List<double?>.filled(n, null);
    final est = List<bool>.filled(n, false);
    // 이관 띠: 칸 g의 띠 = 위 역의 띠, 없으면 아래 역의 띠 (DisplayRules._bracketize와 같다)
    final shown = net.lineOnDate(mainRoute, date);
    (String, String)? band(SelectorRow r) => switch (DisplayRules.bandOf(r, undated: date == null, date: date)) {
          (final to, _) when to == shown => null,
          final b => b,
        };
    final owner = <int, String>{};
    final starts = <int>{};
    var g = 0;
    while (g + 1 < n) {
      final key = band(list[g].row) ?? band(list[g + 1].row);
      if (key == null) {
        g++;
        continue;
      }
      var b = g + 1;
      while (b + 1 < n && (band(list[b].row) ?? band(list[b + 1].row)) == key) {
        b++;
      }
      for (var k = g + 1; k < b; k++) {
        owner[k] = key.$1;
      }
      if (b + 1 < n && list[b + 1].route != list[g].route) {
        starts.add(b);
      } else {
        owner[b] = key.$1;
      }
      g = b;
    }
    void fresh(int k, String route) {
      final v = _official(route, list[k].node);
      km[k] = v?.km;
      est[k] = v?.est ?? false;
    }

    fresh(o, list[o].route);
    if (zeroAtTop && km[o] != null) km[o] = 0;
    var last = o;
    var prev = o;
    var restart = false;
    for (var k = o + 1; k < n; k++) {
      final x = list[k];
      if (owner[k] case final line?) {
        km[k] = _ownerKm(x, line);
        _bandRows.add(k);
        restart = true;
        continue;
      }
      if (starts.contains(k) || restart) {
        restart = false;
        fresh(k, starts.contains(k) ? list[k + 1].route : x.route);
        if (km[k] != null) last = prev = k;
        continue;
      }
      // 사이 역을 모두 지나는 계통 하나가 있어야 그날의 길이다. 없으면 앞 역에서 잇는다
      final through = list[last].node == x.node ? null : _through([for (var j = last; j <= k; j++) list[j].node], x.route);
      var from = last;
      var d = through == null ? null : _distOn(through, list[last].node, x.node);
      if (d == null && prev >= 0) {
        from = prev;
        d = list[prev].node == x.node ? null : _dist(list[prev], x);
      }
      if (d == null || km[from] == null) continue;
      km[k] = _round(km[from]! + d.d);
      est[k] = est[from] || d.est;
      prev = k;
      if (!est[k] || est[last]) last = k;
    }
    last = o;
    for (var k = o - 1; k >= 0; k--) {
      final d = _dist(list[k], list[last]);
      if (d == null || km[last] == null) continue;
      km[k] = _round(km[last]! - d.d);
      est[k] = est[last] || d.est;
      if (!est[k] || est[last]) last = k;
    }
    return [
      for (var k = 0; k < n; k++)
        _R(list[k].row.copy(kmCum: km[k], clearKm: km[k] == null, kmEstimated: owner.containsKey(k) ? false : est[k]), list[k].route),
    ];
  }

  /// 띠 안 역의 km 자리 (원래 순번)
  final _bandRows = <int>{};

  double? _ownerKm(_R x, String line) {
    final day = date ?? s.today;
    for (final r in net.routesAt(x.node)) {
      if (net.routes[r]?.lineId != line) continue;
      for (final (at, st) in net.stops(r).indexed) {
        if (st.node == x.node && st.kmCum != null && stateOfPeriod(day, st.period).possible) return _kmOf(r, at, st);
      }
    }
    // 그날 그 노선이 서지 않는 역(띠 안 폐역)은 그 노선 계통의 자리 km다
    for (final r in net.routesOfLine(line)) {
      for (final (at, st) in net.stops(r).indexed) {
        if (st.node == x.node && st.kmCum != null) return _kmOf(r, at, st);
      }
    }
    return null;
  }

  /// 접힌 줄 km: 갈라지는 쪽에서 가장 가까운, 두 선형 모두 확실한 km가 있는 본선 역에서 그 선로를 따라 잰다.
  /// 붙는 역의 옛 선형 km가 추정값이면 그 너머 역(遠州鉄道 遠州病院 대신 八幡)에서 잰다. 추정 km 역은 다음 역을 재는 기준이 되지 않는다
  List<_R> _chainFold(_Fold f, List<_R> main, int anchorIdx) {
    final foldRoutes = {for (final r in f.rows) r.route};
    bool exactOn(String node) => foldRoutes.any((r) => _official(r, node)?.est == false);
    var b = anchorIdx;
    final step = f.up ? 1 : -1;
    for (var k = anchorIdx; k >= 0 && k < main.length; k += step) {
      final m = main[k];
      if (m.row.kmCum != null && !m.row.kmEstimated && exactOn(m.node)) {
        b = k;
        break;
      }
      if (!foldRoutes.any((r) => _official(r, m.node) != null)) break;
    }
    var baseNode = main[b];
    var baseKm = main[b].row.kmCum;
    var baseEst = main[b].row.kmEstimated || !exactOn(main[b].node);
    _R? prev;
    double? prevKm;
    var prevEst = false;
    final seqRows = f.up ? f.rows.reversed.toList() : f.rows;
    final km = <_R, double?>{};
    final est = <_R, bool>{};
    for (final r in seqRows) {
      var d = baseKm == null ? null : _dist(baseNode, r);
      var fromKm = baseKm, fromEst = baseEst;
      if (d == null && prev != null && prevKm != null) {
        d = _dist(prev, r);
        fromKm = prevKm;
        fromEst = prevEst;
      }
      if (d == null || fromKm == null) {
        km[r] = null;
        prev = r;
        prevKm = null;
        continue;
      }
      final v = _round(f.up ? fromKm - d.d : fromKm + d.d);
      final e = fromEst || d.est;
      km[r] = v;
      est[r] = e;
      prev = r;
      prevKm = v;
      prevEst = e;
      if (!e) {
        baseNode = r;
        baseKm = v;
        baseEst = false;
      }
    }
    return [for (final r in f.rows) _R(r.row.copy(kmCum: km[r], clearKm: km[r] == null, kmEstimated: est[r] ?? false), r.route)];
  }
}
