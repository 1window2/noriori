import '../date/date_rules.dart';
import '../date/date_span.dart';
import '../date/period.dart';
import '../ids.dart';
import '../records/derived.dart';
import '../records/record.dart';
import '../score/line_strip.dart';
import '../score/scorer.dart';
import 'line_ends.dart';
import 'network.dart';
import 'network_data.dart';
import 'ride_interpreter.dart';
import 'selector.dart';

/// 세로 노선도의 역 하나.
final class DiagramStop {
  const DiagramStop({
    required this.node,
    required this.kmCum,
    required this.gone,
    required this.others,
    this.closeYear,
    this.kmEstimated = false,
  });

  final String node;
  final double? kmCum;

  /// km가 추정값이라 화면은 `? km` (DESIGN §4.5).
  final bool kmEstimated;

  /// 오늘은 없는 역.
  final bool gone;
  final String? closeYear;

  /// 이 역에서 갈라지는 같은 노선의 다른 계통.
  final List<String> others;
}

/// 표시 역 둘 사이. 구간 탭의 단위다 (DESIGN §8.2).
final class DiagramSection {
  const DiagramSection({
    required this.routeId,
    required this.from,
    required this.to,
    required this.edges,
    required this.units,
    required this.meters,
    required this.ridden,
    this.closed = false,
    this.suspended = false,
    this.endYear,
    this.held = true,
    this.counted = true,
    this.normal = true,
    this.scored = const [],
  });

  final String routeId;
  final String from;
  final String to;
  final List<String> edges;
  final Set<int> units;
  final int meters;
  final bool ridden;

  /// 폐지되어 다시 탈 수 없다. 운휴는 언젠가 다시 달리므로 들지 않는다.
  final bool closed;

  /// 폐지는 아니고 오늘 남은 칸이 모두 운휴다. 계절 운행의 비시즌은 운휴도 폐지도 아니다 (DESIGN §3.2).
  final bool suspended;

  /// [closed]면 폐지 해. 구간 수명에서 읽는다(역의 폐역 해가 아니다, [Network.sectionEnd]). 모르면 '?'
  final String? endYear;

  /// 오늘 탈 수 없는 구간. 폐선 색으로 그린다.
  bool get gone => closed || suspended;

  /// 오늘 이 노선이 맡은 구간이다. 이관한 구간은 다른 노선의 분모에 든다.
  final bool held;

  /// 이 노선의 진행률·가로 띠에 드는 구간이다. 승계 켬에서 뒤 노선이 이어받은 구간(足尾線 桐生–間藤 → わたらせ渓谷線)은
  /// 노선별 집계(scoreTable)처럼 뒤 노선 것이라 들지 않는다. 구간은 그대로 그리고 고칠 수 있다 (10-2회차 D2)
  final bool counted;

  /// 이 노선이 가진 단위 가운데 분모에 드는 것(normal)이 있다. 별선·단락선(extra)이나 분모 밖(outside)만 있는 구간
  /// (山手線 駒込–田端信号場 1.6 km 등)은 남은 구간·곧 완주에 들지 않는다 (DESIGN §3.1, 13회차)
  final bool normal;

  /// [edges] 가운데 오늘의 진행률(현행 분모)에 드는 칸. 화물선 칸(東北本線 田端操 쪽 2.8 km)과 다른 노선 몫의 칸은 들지 않는다.
  /// 탔는지는 구간이 아니라 칸마다다: 한 구간의 일부만 탄 노선도 띠의 탄 길이가 진행률의 분자와 같다.
  final List<({String edge, bool ridden})> scored;

  /// 집계 단위가 없는 구간은 고칠 수 없다.
  bool get editable => units.isNotEmpty;

  DiagramSection _rode() => DiagramSection(
        routeId: routeId,
        from: from,
        to: to,
        edges: edges,
        units: units,
        meters: meters,
        ridden: true,
        closed: closed,
        suspended: suspended,
        endYear: endYear,
        held: held,
        counted: counted,
        normal: normal,
        scored: scored,
      );
}

final class RouteDiagram {
  const RouteDiagram({
    required this.routeId,
    required this.stops,
    required this.sections,
    required this.current,
    required this.allTime,
    required this.selfScore,
    this.successorLineId,
  });

  final String routeId;
  final List<DiagramStop> stops;

  /// `sections[i]`는 `stops[i]`와 `stops[i + 1]` 사이다.
  final List<DiagramSection> sections;
  final Score current;
  final Score allTime;

  /// 분모 밖(extra) 구간도 센 이 계통 자체의 진행률. 분모에 드는 구간이 없는 계통([outside])이 쓴다
  final Score selfScore;

  /// 이 노선이 가진 구간이 모두 분모 밖이다(임시 운행만 있던 仙台西港線, 별선·단락선 지선). 화면은 [allTime](0 / 0) 대신 [selfScore]를 보인다 (DESIGN §2.8 O)
  bool get outside => allTime.denUnits == 0 && selfScore.denUnits > 0;

  /// 승계 켬에서 이 계통의 구간이 모두 뒤 노선 것이면 그 노선. 화면은 진행률(0 / 0) 대신 그 노선으로 가는 안내를 보인다 (10-2회차 D2)
  final String? successorLineId;
}

/// 노선 상세가 그리는 값 (DESIGN §2.7, §3.3).
final class LineDiagram {
  const LineDiagram({required this.lineId, required this.routes, required this.selfScore, this.ends, this.endNodes = const {}});

  final String lineId;
  final List<RouteDiagram> routes;

  /// 전 구간이 분모 밖인 노선은 자기 km로 진행률을 보여 준다 (DESIGN §3.1).
  final Score selfScore;

  /// 오늘 달리는 구간의 두 끝 역([lineEnds])과 끝 역 점의 노드([lineEndNodes]). 달리는 구간이 없거나 서는 역이 하나 이하면 비어 있다.
  final ({String start, String end})? ends;
  final Set<String> endNodes;

  /// 노선을 대표하는 계통: 진행률에 드는 구간이 있는 첫 계통, 없으면 첫 계통이다. [ends]가 없을 때의 띠와 단독 보기의 양 끝 역이 이 계통의 끝이다.
  RouteDiagram? get leading =>
      routes.where((route) => route.sections.any((section) => section.counted)).firstOrNull ?? routes.firstOrNull;
}

/// [hits]는 탄 단위다. 본선이 먼저고 나머지는 팩의 순서다.
/// [showArchive]를 끄면 1950년 전에 정차가 끝난 역을 숨긴다. 기록 화면의 「옛 역·노선도 표시」와 같다 (DisplayRules.visible, 10-2회차 D4).
/// 숨긴 역의 칸은 이웃 칸에 붙는다. 옮긴 역의 옛 자리(moved)는 날짜 없는 역대 그림이라 늘 그린다
LineDiagram lineDiagram(
  Network network,
  String lineId, {
  required Map<int, String?> hits,
  required String today,
  bool carryover = true,
  bool showArchive = true,
}) {
  final day = DateSpan.parse(today);
  final routes = network.routesOfLineMainFirst(lineId);
  final seen = <int, NetUnit>{};
  final diagrams = <RouteDiagram>[];
  final main = routes.isEmpty ? null : network.mainRouteOf(lineId);
  for (final routeId in routes) {
    final (raw, cells) = _stopsAndCells(network, lineId, routeId, day, carryover: carryover, showArchive: showArchive);
    final routeUnits = <int, NetUnit>{};
    final sections = <DiagramSection>[];
    final heldUnits = <int, NetUnit>{};
    // 뒤 노선이 이어받은 단위 → 그 노선
    final handed = <String, int>{};
    for (final (at, cell) in cells.indexed) {
      final units = <int>{};
      final scored = <({String edge, bool ridden})>[];
      var held = false;
      var counted = false;
      var normal = false;
      // 이설된 칸은 지금 선로로 판단한다. 옛 선로만 탔으면 지금 선로는 안 탄 것이다
      final live = cell.where((edge) => !const {LifeState.closed, LifeState.before}.contains(network.lifeOn(edge, day))).toList();
      for (final edge in cell) {
        final unit = network.unitOf(lineId, edge, carryover: carryover);
        if (unit == null) continue;
        units.add(unit.n);
        // 단위는 마지막으로 가진 노선의 것이다. 노선별 집계와 같은 표로 거른다 (Network.latestOwnersOf)
        if (!network.ownsLast(lineId, unit, carryover: carryover)) {
          final to = network.latestOwnersOf(carryover: carryover)[unit.n]!.lineId;
          handed[to] = (handed[to] ?? 0) + unit.meters;
          continue;
        }
        counted = true;
        normal = normal || unit.normal;
        routeUnits[unit.n] = unit;
        seen[unit.n] = unit;
        if (!live.contains(edge)) continue;
        if (network.attrsOf(edge, lineId).any((attr) => stateOfPeriod(day, attr.period) == PeriodState.yes)) {
          held = true;
          heldUnits[unit.n] = unit;
          if (unitCounts(unit, const BasisCurrent(), today: today)) scored.add((edge: edge, ridden: hits.containsKey(unit.n)));
        }
      }
      sections.add(DiagramSection(
        routeId: routeId,
        from: raw[at].node,
        to: raw[at + 1].node,
        edges: cell,
        units: units,
        // 이 노선 시대의 길이다. 이관 때 km가 바뀐 칸은 앞 노선에서 옛 km다
        meters: network.metersOf(live.isEmpty ? cell : live, lineId: lineId),
        ridden: _covered(raw[at].node, raw[at + 1].node, [
          for (final edge in live.isEmpty ? cell : live)
            if (network.unitOf(lineId, edge, carryover: carryover) case final unit?) (network.edges[edge]!, unit),
        ], hits),
        closed: live.isEmpty,
        suspended: live.isNotEmpty && live.every((edge) => network.lifeOn(edge, day) == LifeState.suspended),
        endYear: live.isEmpty ? _endYear(network, lineId, cell) : null,
        held: held,
        counted: counted || units.isEmpty,
        normal: normal,
        scored: scored,
      ));
    }
    Score of(Iterable<NetUnit> units, ScoreBasis basis) =>
        computeScore(units: units, hits: hits, basis: basis, today: today);
    _fillSplits(network, sections);
    if (raw.length < 2) continue; // 표시 역이 없는 연결 계통은 그릴 것이 없다
    // 오늘 모든 칸이 폐지된 지선·옛 선형만 본선 km에 맞춘다
    final stops = routeId == main || main == null || !sections.every((section) => section.closed) ? raw : _alignKm(network, main, raw);
    // 구간이 모두 뒤 노선 것이면 그 노선으로 안내한다. 여럿이면 가장 긴 쪽이다
    final successor = routeUnits.isEmpty && handed.isNotEmpty
        ? (handed.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key
        : null;
    diagrams.add(RouteDiagram(
      routeId: routeId,
      stops: stops,
      sections: sections,
      current: of(heldUnits.values, const BasisCurrent()),
      allTime: of(routeUnits.values, const BasisAllTime()),
      selfScore: _selfScore(routeUnits.values, hits),
      successorLineId: successor,
    ));
  }
  // 현행 분모가 없는 노선(별선만 있는 노선)의 끝은 지금 달리는 칸에서 고른다
  final sections = [for (final route in diagrams) ...route.sections];
  final scored = {for (final section in sections) for (final cell in section.scored) cell.edge};
  final running = scored.isNotEmpty
      ? scored
      : {
          for (final section in sections)
            if (section.counted)
              for (final edge in section.edges)
                if (!const {LifeState.closed, LifeState.before}.contains(network.lifeOn(edge, day))) edge,
        };
  return LineDiagram(
    lineId: lineId,
    routes: diagrams,
    selfScore: _selfScore(seen.values, hits),
    ends: lineEnds(network, lineId, day: day, edges: running),
    endNodes: lineEndNodes(network, lineId, day: day, edges: running),
  );
}

/// 분모 등급과 상관없이 [units] 자체의 거리로 센 진행률
Score _selfScore(Iterable<NetUnit> units, Map<int, String?> hits) {
  final ridden = units.where((unit) => hits.containsKey(unit.n));
  int meters(Iterable<NetUnit> some) => some.fold(0, (sum, unit) => sum + unit.meters);
  return Score(numMeters: meters(ridden), denMeters: meters(units), numUnits: ridden.length, denUnits: units.length);
}

/// 나뉜 역의 두 자리를 잇는 0 km 칸([Network.isSplitCell])뿐인 구간은 분모 단위가 없어 탄 기록이 쌓이지 않는다. 옆 구간을 탔으면 그 역까지 온 것이므로 탄 것으로
/// 그린다: 그대로 두면 다 탄 노선에도 안 탄 칸이 하나 남는다. 진행률·남은 구간에는 들지 않고 고칠 수도 없다([DiagramSection.editable])
void _fillSplits(Network network, List<DiagramSection> sections) {
  final split = [
    for (final section in sections)
      section.edges.isNotEmpty && section.edges.every(network.isSplitCell),
  ];
  // 이어진 0 km 칸 너머의 첫 구간을 탔는가
  bool rode(int at, int step) {
    for (var i = at + step; i >= 0 && i < sections.length; i += step) {
      if (!split[i]) return sections[i].ridden;
    }
    return false;
  }

  for (final (i, section) in sections.indexed.toList()) {
    if (split[i] && (rode(i, -1) || rode(i, 1))) sections[i] = section._rode();
  }
}

/// 탄 칸만으로 [from]에서 [to]까지 이어지는가. 이 구간의 `탐` 판정이다. 뒤 노선이 이어받은 단위도 같은 선로라 함께 본다.
///
/// 칸 하나라도 탔는지로 보면 숨은 분기점을 낀 구간이 틀린다: 名鉄名古屋–犬山 기록은 名古屋–枇杷島分岐点만 지나는데 名古屋–東枇杷島를
/// 탄 구간으로 봐 남은 구간에서 사라졌다. 칸을 모두 탔는지로 보면 끝 역 밖의 숨은 분기점까지 붙은 첫 칸(犬山線 枇杷島分岐点–下小田井–中小田井)과
/// 차례로 갈아 끼운 옛 선형(松戸線 前原–新津田沼(旧))은 그 구간을 타도 탄 구간이 되지 않는다.
/// 분모에 드는 칸이 있으면 그것만 본다. 모두 타도 두 역이 이어지지 않는 구간(옮긴 역의 옛 자리에서 지금 역까지, 中央本線 みどり湖–塩尻(旧))은 걸친 칸을
/// 하나라도 탔으면 탄 구간이다
bool _covered(String from, String to, List<(NetEdge, NetUnit)> edges, Map<int, String?> hits) {
  final normal = [for (final item in edges) if (item.$2.normal) item];
  final cells = normal.isEmpty ? edges : normal;
  final open = [for (final (edge, unit) in cells) if (hits.containsKey(unit.n)) edge];
  if (open.isEmpty) return false;
  return _joined(from, to, open) || !_joined(from, to, [for (final (edge, _) in cells) edge]);
}

/// [edges]만 밟아 [from]에서 [to]까지 갈 수 있는가.
bool _joined(String from, String to, List<NetEdge> edges) {
  final seen = {from};
  for (var grew = true; grew;) {
    grew = false;
    for (final edge in edges) {
      if (seen.contains(edge.from) == seen.contains(edge.to)) continue;
      seen.addAll([edge.from, edge.to]);
      grew = true;
    }
  }
  return seen.contains(to);
}

/// 본선을 갈아 끼운 옛 선형(오늘 모든 칸이 폐지된 계통)의 km를 본선 km에 맞춘다. 계통 km는 그 계통 기점에서 잰 값이라 본선 옆에 그대로 적으면
/// 같은 역이 두 값이었다(仙石線 仙台(旧): 본선 0.9, 옛 지하 선형 0.4. 足尾線 神土: 본선 26.4, 옛 선형 0.0). 기록 화면의 접힌 줄
/// (line_stitch `_chainFold`)처럼 붙는 역의 본선 km에서 잰다 (10-2회차 D2).
/// 맞추는 것은 그런 계통 가운데 (가) 본선에 두 역 이상 붙고 모든 역이 붙는 역 사이에 드는 옛 선형(우회·이설 전 선로, 足尾線 神土–沢入)과
/// (나) 본선에 붙는 곳이 계통의 km 끝이고 기점이 본선 밖인 옛 끝 선형(仙石線 仙台(地下), 瀬戸線 堀川: 본선 기점 너머라 음수)이다.
/// 붙는 역은 본선 km 그대로이고 나머지는 가장 작은 계통 km로 붙는 역에서 계통을 따라 잰다. (가)는 본선과 거꾸로 놓였으면 거꾸로 잰다(篠ノ井線 西条–明科).
/// 기점(0.0)이 본선 위 분기역이고 밖으로 뻗는 지선, 붙는 역 너머로 뻗는 지선(尼崎港線 塚口–尼崎–尼崎港), 지금도 다니는 계통은 제 km 그대로다
List<DiagramStop> _alignKm(Network network, String main, List<DiagramStop> stops) {
  final onMain = <String, NetStop>{
    for (final st in network.stops(main))
      if (st.kmCum != null) st.node: st,
  };
  final attach = [for (final st in stops) if (st.kmCum != null && onMain.containsKey(st.node)) st];
  if (attach.isEmpty) return stops;
  final own = [for (final st in stops) ?st.kmCum];
  final first = attach.reduce((a, b) => a.kmCum! <= b.kmCum! ? a : b);
  final last = attach.reduce((a, b) => a.kmCum! >= b.kmCum! ? a : b);
  final rejoins = first.node != last.node;
  final lowest = own.reduce((a, b) => a < b ? a : b);
  final bypass = rejoins && own.every((km) => km >= first.kmCum! && km <= last.kmCum!);
  final tail = !rejoins && first.kmCum! > lowest && own.every((km) => km <= first.kmCum!);
  if (!bypass && !tail) return stops;
  final anchor = onMain[first.node]!;
  // 고리 본선은 km가 한 바퀴에서 다시 0이라 방향을 붙는 역 km로 가리지 않는다
  final sign = bypass && !network.routes[main]!.closed && onMain[last.node]!.kmCum! < anchor.kmCum! ? -1 : 1;
  double at(double km) => double.parse((anchor.kmCum! + sign * (km - first.kmCum!)).toStringAsFixed(3));
  if (sign == 1 && at(first.kmCum!) == first.kmCum!) return stops;
  return [
    for (final st in stops)
      if (st.kmCum case final km?)
        DiagramStop(
          node: st.node,
          kmCum: onMain[st.node]?.kmCum ?? at(km),
          kmEstimated: onMain[st.node]?.kmEstimated ?? (st.kmEstimated || anchor.kmEstimated),
          gone: st.gone,
          closeYear: st.closeYear,
          others: st.others,
        )
      else
        st,
  ];
}

String _endYear(Network network, String lineId, List<String> cell) {
  final end = network.sectionEnd(cell, lineId);
  return end == null ? '?' : yearLabel(end.toLo, end.toHi);
}

/// 계통 하나의 표시 역과 칸. 칸마다 지나는 구간이고 표시 역 앞의 숨은 노드까지 한 칸에 든다.
/// 역 줄은 기록 화면(SelectorBuilder.build)과 같은 정차를 본다: 승계 켬의 국철 시대 폐역을 정차역으로 넣고([NetworkData.carryoverStops]),
/// 폐지 해는 선택기 행과 같은 계산이다([SelectorBuilder.closeYears], 10-2회차 D4)
(List<DiagramStop>, List<List<String>>) _stopsAndCells(
  Network network,
  String lineId,
  String routeId,
  DateSpan day, {
  required bool carryover,
  required bool showArchive,
  bool withEnds = false,
}) {
  // 승계 켬이면 이관 전에 폐역된 역도 그 시기 정차역이다 (DESIGN §2.8 E, 釧北·北福井·殿浜 등)
  final carried = carryover ? network.data.carryoverStops[routeId] ?? const <int, NetPeriod>{} : const <int, NetPeriod>{};
  NetStop withCarry(NetStop stop) => switch (stop.isStop ? null : carried[stop.seq]) {
        final period? => NetStop(
            routeId: stop.routeId,
            seq: stop.seq,
            node: stop.node,
            kmCum: stop.kmCum,
            isStop: true,
            isEndPoint: stop.isEndPoint,
            period: period,
            kmEstimated: stop.kmEstimated,
          ),
        null => stop,
      };
  // 그 계통에서 서지 않는 역(통과 노드)은 그리지 않는다. 승하차 불가 끝 노드(분기점·신호장)도 지도에는 그리지 않는다
  // (筑豊電鉄 계통이 지나기만 하는 黒崎車庫前: 北九州線 시절 1999 폐지, 7회차 2026-11-14; junction-nodes-rule)
  final own = [for (final stop in network.stops(routeId)) withCarry(stop)];
  final ends = withEnds && own.isNotEmpty ? {own.first.node, own.last.node} : const <String>{};
  // 1950년 전에 정차가 끝난 역은 열람 전용과 같아 「옛 역·노선도 표시」를 끄면 숨는다 (DisplayRules.visible과 같다)
  bool archived(NetStop stop) => !showArchive && stop.period.ended && endsBeforeFloor(stop.period.toHi, floor: network.floorDate);
  bool public(NetStop stop) => network.isShown(stop.node) || (carried.containsKey(stop.seq) && network.data.publicNodes.contains(stop.node));
  bool shown(NetStop stop) => !archived(stop) && ((public(stop) && stop.isStop) || ends.contains(stop.node));
  final closeYear = SelectorBuilder(network).closeYears(routeId);
  final stops = <DiagramStop>[];
  final cells = <List<String>>[];
  final cellOf = <String, int>{};
  var pending = <String>[];
  for (final (at, stop) in own.indexed) {
    if (at > 0) {
      for (final edge in network.edgesBetween(routeId, own[at - 1].node, stop.node)) {
        if (!pending.contains(edge)) pending.add(edge);
      }
    }
    if (shown(stop)) {
      if (stops.isNotEmpty) {
        cells.add(pending);
        pending = [];
      }
      stops.add(_diagramStop(network, lineId, routeId, stop, day, closeYear(stop)));
    }
    cellOf.putIfAbsent(stop.node, () => stops.isEmpty ? 0 : stops.length - 1);
  }
  // 탈 수 있는 역이 하나뿐이고 다른 끝이 분기점인 계통(秋田市電新大工町線: 分岐点（表鉄砲町）–新大工町)은 그대로면 그릴 역이 하나라
  // 노선 상세가 빈 화면이었다 (기기 순회 2026-11-26). 그때만 끝 분기점·신호장을 함께 그린다. 기록 화면처럼 끝 노드로 보인다
  if (stops.length < 2 && !withEnds) {
    return _stopsAndCells(network, lineId, routeId, day, carryover: carryover, showArchive: showArchive, withEnds: true);
  }
  // 첫 역 앞의 숨은 분기점은 첫 칸에, 끝 역 뒤의 것은 끝 칸에 든다
  if (cells.isNotEmpty) cells.last.addAll(pending.where((e) => !cells.last.contains(e)));
  // 이웃하지 않은 역을 잇는 옛 선로는 그 역들 사이의 칸마다 든다
  final placed = {for (final cell in cells) ...cell};
  for (final hop in network.hops(routeId)) {
    if (placed.contains(hop.edge)) continue;
    final a = cellOf[hop.a];
    final b = cellOf[hop.b];
    if (a == null || b == null) continue;
    for (var at = a < b ? a : b; at < (a < b ? b : a) && at < cells.length; at++) {
      cells[at].add(hop.edge);
    }
  }
  return (stops, cells);
}

DiagramStop _diagramStop(Network network, String lineId, String routeId, NetStop stop, DateSpan day, String? closeYear) =>
    DiagramStop(
      node: stop.node,
      kmCum: stop.kmCum,
      kmEstimated: stop.kmEstimated,
      gone: const {PeriodState.after, PeriodState.before}.contains(stateOfPeriod(day, stop.period)),
      closeYear: closeYear,
      others: [
        for (final other in network.routesAt(stop.node))
          if (other != routeId && network.routes[other]!.lineId == lineId) other,
      ],
    );

/// 노선 상세 위의 가로 띠. 본선부터 잇고 같은 구간은 한 번만 센다.
/// 머리의 진행률과 같은 구간이다: 오늘의 분모에 드는 칸이 있는 노선은 그 칸([DiagramSection.scored])만, 없는 노선(다 없어진 노선·별선)은 이 노선이
/// 세는 모든 구간([DiagramSection.counted])이다. 두 끝 역도 같은 칸에서 고른다([lineEnds]). 그런 역이 없으면 대표 계통의 끝이다
LineStrip diagramStrip(Network network, LineDiagram diagram) {
  final seen = <String>{};
  final segments = <StripSegment>[];
  var at = 0;
  void add(int meters, {required bool ridden}) {
    final next = at + meters;
    if (ridden) {
      if (segments.isNotEmpty && segments.last.to == at) {
        segments[segments.length - 1] = StripSegment(segments.last.from, next);
      } else {
        segments.add(StripSegment(at, next));
      }
    }
    at = next;
  }

  final sections = [for (final route in diagram.routes) ...route.sections];
  final active = sections.any((section) => section.scored.isNotEmpty);
  for (final section in sections) {
    if (active) {
      for (final (:edge, :ridden) in section.scored) {
        if (seen.add(edge)) add(network.metersOf([edge], lineId: diagram.lineId), ridden: ridden);
      }
    } else if (section.counted && section.edges.where(seen.add).isNotEmpty) {
      add(section.meters, ridden: section.ridden);
    }
  }
  final main = diagram.leading;
  return LineStrip(
    totalMeters: at,
    segments: segments,
    startNode: diagram.ends?.start ?? main?.stops.firstOrNull?.node,
    endNode: diagram.ends?.end ?? main?.stops.lastOrNull?.node,
  );
}

/// 노선 단독 보기 (DESIGN §2.8 L). 탄 구간은 (노선, 구간) 크레딧 기준이다.
final class SoloLine {
  const SoloLine({
    required this.edges,
    required this.ridden,
    required this.sites,
    required this.nodes,
    this.closedNodes = const {},
    this.endNodes = const {},
    this.hubWeights = const {},
  });

  final Set<int> edges;
  final Set<int> ridden;

  /// 이 노선 역들의 지도 자리 번호(타일 `g`, [Network.siteOf]).
  final Set<int> sites;
  final Set<String> nodes;

  /// 이 노선에서 오늘 서지 않는 폐역 노드. 단독 보기의 저배율 GeoJSON 이름표가 폐선 끄기·흐림 표시에 쓴다.
  final Set<String> closedNodes;

  /// 주 계통 양 끝 역 노드. 단독 보기 저배율에서 이름표가 겹칠 때 양 끝 역을 먼저 세운다.
  final Set<String> endNodes;

  /// 주요 역 가중치 합계(현행 신칸센 노선 3점 + 현행 일반 노선 1점, 합계 2점 이상).
  /// 저배율 단독 보기에서 신칸센 정차역·대형 환승역(静岡·浜松·名古屋·京都 등)을 일반 환승역·중간역보다 먼저 세우는 우선순위에 쓴다.
  final Map<String, int> hubWeights;
}

/// 역 [node](같은 역 묶음 포함)에 지금 서는 노선의 무게: 신칸센 3점, 그 밖 1점. 저배율에서 먼저 보일 역을 고른다.
int stationLineWeight(Network network, String node) {
  // [NetRoute.closed]는 폐선이 아니라 고리 계통이라는 뜻이다. 현행은 끝나지 않은 정차 행으로 본다
  final lines = {
    for (final n in network.stationNodes(node))
      for (final r in network.routesAt(n))
        if (network.stops(r).any((stop) => stop.node == n && stop.isStop && !stop.period.ended)) network.routes[r]!.lineId,
  };
  return lines.fold(0, (sum, line) => sum + (network.data.shinkansenLines.contains(line) ? 3 : 1));
}

SoloLine soloLine(
  Network network,
  LineDiagram diagram, {
  required Map<int, String?> hits,
  bool carryover = true,
}) {
  final edges = <int>{};
  final ridden = <int>{};
  final sites = <int>{};
  final nodes = <String>{};
  final openNodes = <String>{};
  for (final route in diagram.routes) {
    for (final stop in route.stops) {
      nodes.add(stop.node);
      if (!stop.gone) openNodes.add(stop.node);
      if (network.siteOf(stop.node) case final site?) sites.add(site);
    }
    for (final section in route.sections) {
      for (final id in section.edges) {
        final edge = network.edges[id]!;
        edges.add(edge.n);
        final unit = network.unitOf(diagram.lineId, id, carryover: carryover);
        if (unit != null ? hits.containsKey(unit.n) : section.ridden && network.isSplitCell(id)) ridden.add(edge.n);
      }
    }
  }
  // 달리는 구간의 끝 역이 없으면(다 없어진 노선, 분기점–역 연결선) 대표 계통의 끝이다. 점이 하나도 없는 노선이 되지 않는다
  final endNodes = diagram.endNodes.isNotEmpty
      ? diagram.endNodes
      : {if (diagram.leading?.stops case final stops? when stops.isNotEmpty) ...[stops.first.node, stops.last.node]};
  final hubWeights = <String, int>{};
  for (final node in openNodes) {
    final weight = stationLineWeight(network, node);
    if (weight >= 2) hubWeights[node] = weight;
  }
  return SoloLine(
    edges: edges,
    ridden: ridden,
    sites: sites,
    nodes: nodes,
    closedNodes: nodes.difference(openNodes),
    endNodes: endNodes,
    hubWeights: hubWeights,
  );
}

/// 이어진 구간을 하나로 합친다. 범위 지정과 켜기가 쓴다.
/// [ownerOf]를 주면 구간의 소유(첫 구간의 회사)가 바뀌는 곳에서도 끊는다. 남은 구간이 회사 경계에서 나뉜다 (14회차)
List<DiagramSection> joinSections(Iterable<DiagramSection> sections, {String? Function(String edgeId)? ownerOf}) {
  String? owner(DiagramSection section) =>
      ownerOf == null || section.edges.isEmpty ? null : ownerOf(section.edges.first);
  final joined = <DiagramSection>[];
  String? tailOwner;
  for (final section in sections) {
    final tail = joined.isEmpty ? null : joined.last;
    final mine = owner(section);
    if (tail == null || tail.to != section.from || tail.routeId != section.routeId || mine != tailOwner) {
      tailOwner = mine;
      joined.add(section);
      continue;
    }
    joined[joined.length - 1] = DiagramSection(
      routeId: tail.routeId,
      from: tail.from,
      to: section.to,
      edges: [...tail.edges, ...section.edges],
      units: {...tail.units, ...section.units},
      meters: tail.meters + section.meters,
      ridden: tail.ridden || section.ridden,
      closed: tail.closed && section.closed,
      suspended: tail.gone && section.gone && !(tail.closed && section.closed),
      endYear: tail.endYear == section.endYear ? tail.endYear : null,
      held: tail.held || section.held,
      counted: tail.counted || section.counted,
      normal: tail.normal || section.normal,
    );
  }
  return joined;
}

/// 켜기: 그 구간과 정확히 같은 삭제 조각 중 가장 최근 하나 (ARCHITECTURE §3.4).
/// 예정 기록(「곧 탈 구간」)은 되살리지 않는다: 켜기는 탄 구간을 만드는 일이다.
Ride? restorableRide(
  Iterable<Ride> rides,
  Set<int> units, {
  required Network network,
  required String today,
  bool carryover = true,
}) {
  final interpreter = RideInterpreter(network);
  Ride? best;
  for (final ride in rides) {
    if (!ride.isDeleted || isPlannedInput(ride.dateInput, today)) continue;
    if (best != null && ride.updatedAt <= best.updatedAt) continue;
    final derived = interpreter.ride(ride);
    if (derived.status != ResolveStatus.ok) continue;
    final got = {for (final hit in derived.edges) carryover ? hit.unitOn : hit.unitOff};
    if (got.length == units.length && got.containsAll(units)) best = ride;
  }
  return best;
}

/// 켜기에서 되살릴 조각이 없을 때: 그 구간만 있는 날짜 없는 기록. 끝은 통과다 (DESIGN §8.2).
///
/// 어느 방향으로도 그 구간이 나오지 않으면 null이다. 끝 역이 구간의 두 역이 아닐 수 있어 이름표는 [stationLabel]로 묻는다.
Ride? sectionRide(
  Network network,
  DiagramSection section, {
  required RideId id,
  required String lineLabel,
  required String Function(String node) stationLabel,
  required String datasetVersion,
  required String deviceId,
  required int now,
}) {
  final interpreter = RideInterpreter(network);
  final route = network.routes[section.routeId]!;
  Ride build(String? direction, String? asOf, (String, String) ends, {required bool back}) => Ride(
        rideId: id,
        legs: [
          RideLeg(
            seq: 0,
            lineId: LineId(route.lineId),
            routeId: RouteId(route.id),
            fromNode: NodeId(back ? ends.$2 : ends.$1),
            toNode: NodeId(back ? ends.$1 : ends.$2),
            direction: direction,
            resolveAsOf: asOf,
            lineLabel: lineLabel,
            fromLabel: stationLabel(back ? ends.$2 : ends.$1),
            toLabel: stationLabel(back ? ends.$1 : ends.$2),
          ),
        ],
        datasetVersion: datasetVersion,
        createdAt: now,
        updatedAt: now,
        deviceId: deviceId,
        fromAlighted: false,
        toAlighted: false,
      );
  bool covers(Ride ride) {
    final derived = interpreter.ride(ride);
    if (derived.status != ResolveStatus.ok || derived.edges.isEmpty) return false;
    final want = {for (final edge in section.edges) network.edges[edge]!.n};
    // 구간의 단위(지금 다니는 선로)를 타야 켜진다. 없어진 선로만 지나는 기록(塩尻(旧)–塩尻)은 켜도 안 탄 것으로 남는다
    return derived.edges.every((hit) => want.contains(hit.edge)) &&
        derived.edges.any((hit) => section.units.contains(hit.unitOn) || section.units.contains(hit.unitOff));
  }

  // 옮긴 역의 옛 자리와 새 역은 함께 있던 날이 없어 두 역 사이를 탈 수 없다(中央本線 みどり湖–塩尻(旧), 井川線 ダム 수몰 구간).
  // 그때는 구간에 든 선로 하나의 두 끝으로 켠다. 지금 다니는 선로가 먼저다
  final stops = {for (final stop in network.stops(route.id)) stop.node};
  final pieces = [
    for (final closed in const [false, true])
      for (final edge in section.edges.map((id) => network.edges[id]!))
        if (network.closedEdges.contains(edge.n) == closed) edge,
  ];
  final spans = [
    (section.from, section.to),
    for (final edge in pieces)
      if (stops.contains(edge.from) && stops.contains(edge.to)) (edge.from, edge.to),
  ];
  for (final ends in spans) {
    // 계통 차례대로는 탈 수 없는 구간이 있다: 거꾸로만 도는 고리(ディズニーリゾートライン), 한 방향 열차만 서는 역(長崎 昭和町通, 富山 中町（西町北）).
    // 그때는 두 역을 맞바꿔 한 번 더 본다
    for (final back in const [false, true]) {
      for (final direction in route.closed ? const [seqUp, seqDown] : const <String?>[null]) {
        final plain = build(direction, null, ends, back: back);
        if (covers(plain)) return plain;
        // 평행 구간이면 가장 최근 경로로 잡는다
        final options = interpreter.expansions(plain).first.options;
        if (options.isNotEmpty) {
          final latest = build(direction, options.last.asOf, ends, back: back);
          if (covers(latest)) return latest;
        }
      }
    }
  }
  return null;
}
