import '../date/date_span.dart';
import '../date/period.dart';
import 'leg_marks.dart';
import 'network.dart';
import 'route_marks.dart';
import 'service_splitter.dart';
import 'station_lines.dart';
import 'station_neighbours.dart';
import 'station_number.dart';
import 'station_services.dart';
import 'station_unit.dart';

// 역 상세의 노선·운행 계통 두 단 목록 (DESIGN §8.4).
// - 법적 노선이 한 줄이고, 그 역에 서는 운행 계통은 그 밑에 한 번씩만 나온다.
// - 계통이 없으면 노선 줄 하나, 노선에 제 기호·번호가 없고 계통이 하나면 둘을 합친 줄이다.
// - 계통이 둘 이상이면 노선은 머리글이 되고 계통이 아래 줄이 된다. 노선이 제 기호나 번호를 가지면(京葉線 JE와 武蔵野線, 阪急宝塚本線과 京都線)
//   그것도 보여야 하므로 노선 줄을 그대로 두고 아래에 계통을 단다.
// - 여럿 가운데 이름이 노선과 똑같은 계통(山手線)은 아래 줄이 아니라 노선 줄에 합친다. 같은 이름이 두 번 나오지 않는다.
// - 번호 있는 계통이 먼저고 번호 없는 계통이 그 뒤에 이어진다. 번호 없는 계통만 둘 이상이면(新幹線의 직통 계통들) 노선 줄을 머리글로 바꾸지 않는다:
//   그 노선의 띠가 이 역의 유일한 노선 표시다.

/// 운행 계통 한 줄.
final class StationServiceRow {
  const StationServiceRow({required this.serviceId, required this.node, required this.numbers, required this.track});

  final String serviceId;

  /// 이 역에서 이 계통이 서는 노드. 계통 화면을 출발역을 고른 채로 열 때 쓴다.
  final String node;

  /// 이 역에서 이 계통이 쓰는 번호. 같은 기호를 쓰는 다른 계통에만 적힌 번호(京都의 A31)와, 제 번호가 없는 계통이 지나는 노선의
  /// 번호(函館市電 2系統의 DY01)도 든다.
  final List<StationNumber> numbers;
  final StationTrack track;
}

/// 법적 노선 한 줄과 그 밑의 계통.
final class StationLineRow {
  const StationLineRow({
    required this.line,
    required this.node,
    this.numbers = const [],
    this.former = const [],
    this.track = StationTrack.none,
    this.merged,
    this.opensService = false,
    this.children = const [],
    this.header = false,
    this.here = false,
    this.lastDay,
  });

  final StationLine line;
  String get lineId => line.lineId;

  /// 이 역에서 이 노선이 서는(지금 서지 않으면 마지막으로 서던) 노드. 기록 화면을 출발역을 고른 채로 열 때 쓴다.
  final String node;

  /// 노선이 매긴 번호와, 합친 계통([merged])의 번호.
  final List<StationNumber> numbers;

  /// 지금 서지 않는 노선의 옛 번호.
  final List<StationNumber> former;
  final StationTrack track;

  /// 노선 줄에 합친 계통. 이름이 노선과 다르면 둘째 줄에 적는다.
  final String? merged;

  /// 눌렀을 때 [merged]의 계통 화면을 연다. 이름이 같은 계통이 법적 노선을 다 덮어 노선 화면으로는 갈 수 없는 역이 생기는 노선(山手線)이다.
  final bool opensService;

  /// 아래에 다는 계통. 번호 있는 계통이 먼저다.
  final List<StationServiceRow> children;

  /// 이름만 적는 머리글 줄(기호·띠가 없다).
  final bool header;

  /// 누른 승강장의 노선.
  final bool here;

  /// 지금 서지 않는 노선이 이 역에서 마지막으로 다닌 날.
  final String? lastDay;

  bool get running => line.kind == StationLineKind.stops || line.kind == StationLineKind.suspended;

  /// 연 자리의 노선([here])으로 표시한 같은 줄.
  StationLineRow asHere() => StationLineRow(
        line: line,
        node: node,
        numbers: numbers,
        former: former,
        track: track,
        merged: merged,
        opensService: opensService,
        children: children,
        header: header,
        here: true,
        lastDay: lastDay,
      );
}

/// [unit]의 노선 줄. 누른 승강장의 노선이 먼저고, 그다음은 [stationLinesOn]의 차례다.
/// 한 노드가 여러 승강장을 함께 맡는 역(東京의 JR)은 지도가 승강장마다의 노선을 알려 준다([hereLines]).
/// 떨어진 옛 자리의 폐역으로 열었으면([StationUnit.site]) 그 자리의 노선이 먼저고, 같은 노선이라도 나머지 노드의 것은 따로 뒤에 온다.
List<StationLineRow> stationLineRows(
  Network network,
  StationUnit unit,
  DateSpan day, {
  required RouteMarks marks,
  SameNames sameNamed = SameNames.none,
  Set<String> hereLines = const {},
}) {
  if (unit.split case (final site, final rest)) {
    return [
      for (final row in stationLineRows(network, site, day, marks: marks, sameNamed: sameNamed)) row.asHere(),
      ...stationLineRows(network, rest, day, marks: marks, sameNamed: sameNamed),
    ];
  }
  // 환승역은 역 묶음이 여럿일 수 있다. 묶음마다 하나씩 물어 합친다
  final groups = <String, String>{for (final node in unit.nodes) network.groupOf(node): node}.values.toList();
  final byLine = <String, StationLine>{};
  for (final node in groups) {
    for (final line in stationLinesOn(network, node, day, nodes: _within(network, unit, node))) {
      final held = byLine[line.lineId];
      if (held == null || line.kind.index < held.kind.index) byLine[line.lineId] = line;
    }
  }
  final lines = byLine.values.toList()
    ..sort((a, b) {
      final kind = a.kind.index.compareTo(b.kind.index);
      return kind != 0 ? kind : network.lineRankOf(a.lineId).compareTo(network.lineRankOf(b.lineId));
    });
  final services = _assign(network, unit, groups, lines, day, marks: marks, sameNamed: sameNamed);
  final platform = unit.platform;
  bool here(String lineId) => hereLines.isNotEmpty ? hereLines.contains(lineId) : platform != null &&
      network.routesAt(platform).any((route) =>
          network.routes[route]!.lineId == lineId && network.stops(route).any((stop) => stop.node == platform && stop.isStop));
  final rows = [
    for (final line in lines)
      _row(network, unit, line, services[line.lineId] ?? const [], day, marks: marks, sameNamed: sameNamed, here: here(line.lineId)),
  ];
  return [...rows.where((row) => row.here), ...rows.where((row) => !row.here)];
}

/// [node]의 역 묶음 가운데 [unit]에 든 노드. 대개 묶음 전부이고, 떨어진 자리로 나눈 단위([StationUnit.split])면 그 자리의 것만이다.
List<String> _within(Network network, StationUnit unit, String node) => [for (final other in network.stationNodes(node)) if (unit.nodes.contains(other)) other];

/// 계통마다 노선 하나를 고른다: 이름이 같은 노선 → 그 계통이 더 길게 달리는 노선 → 앞선 노선.
Map<String, List<String>> _assign(
  Network network,
  StationUnit unit,
  List<String> groups,
  List<StationLine> lines,
  DateSpan day, {
  required RouteMarks marks,
  required SameNames sameNamed,
}) {
  final found = <String, List<String>>{
    for (final line in lines)
      if (line.kind == StationLineKind.stops || line.kind == StationLineKind.suspended)
        line.lineId: {
          for (final node in groups)
            ...stationServices(network, node, line.lineId, day: day, marks: marks, sameNamed: sameNamed, nodes: _within(network, unit, node)),
        }.toList(),
  };
  final candidates = <String, List<String>>{};
  for (final MapEntry(key: line, value: ids) in found.entries) {
    for (final id in ids) {
      (candidates[id] ??= []).add(line);
    }
  }
  final home = {
    for (final MapEntry(key: id, value: on) in candidates.entries)
      id: on.length == 1
          ? on.single
          : on.contains(sameNamed.exact[id])
              ? sameNamed.exact[id]!
              : on.contains(sameNamed.bare[id])
                  ? sameNamed.bare[id]!
                  : _longest(_metersByLine(network, id, day), on),
  };
  return {
    for (final MapEntry(key: line, value: ids) in found.entries)
      line: [for (final id in ids) if (home[id] == line) id],
  };
}

String _longest(Map<String, int> meters, List<String> lines) =>
    lines.reduce((a, b) => (meters[b] ?? 0) > (meters[a] ?? 0) ? b : a);

/// 계통이 노선마다 달리는 거리.
Map<String, int> _metersByLine(Network network, String serviceId, DateSpan day) {
  final service = network.data.services.firstWhere((item) => item.id == serviceId);
  final stops = ServiceSplitter(network).stops(service, day);
  final out = <String, int>{};
  for (var at = 1; at < stops.length; at++) {
    final line = network.routes[stops[at].route]?.lineId;
    if (line != null) out[line] = (out[line] ?? 0) + stops[at].meters - stops[at - 1].meters;
  }
  return out;
}

StationLineRow _row(
  Network network,
  StationUnit unit,
  StationLine line,
  List<String> serviceIds,
  DateSpan day, {
  required RouteMarks marks,
  required SameNames sameNamed,
  required bool here,
}) {
  final lineId = line.lineId;
  if (line.kind == StationLineKind.notHere || line.kind == StationLineKind.closed) {
    final last = [
      for (final node in {for (final node in unit.nodes) network.groupOf(node): node}.values) ?stationLineLastDay(network, node, lineId, nodes: _within(network, unit, node)),
    ];
    final lastDay = last.isEmpty ? null : last.reduce(later);
    return StationLineRow(
      line: line,
      node: _nodeOf(network, unit, lineId, lastDay == null ? null : DateSpan.parse(lastDay)),
      former: _formerNumbers(network, unit.nodes, lineId),
      track: lastDay == null ? StationTrack.none : lineTrack(network, unit.nodes, lineId, DateSpan.parse(lastDay)),
      here: here,
      lastDay: lastDay,
    );
  }
  final own = _numbers(network, unit.nodes, day, lineId: lineId);
  final rows = [
    for (final id in serviceIds)
      StationServiceRow(
        serviceId: id,
        node: _serviceNodeOf(network, unit, id, day),
        numbers: _serviceNumbers(network, unit.nodes, id, day, marks: marks, lineId: lineId),
        track: serviceTrack(network, unit.nodes, id, day, lineId: lineId),
      ),
  ];
  final node = _nodeOf(network, unit, lineId, day);
  final track = lineTrack(network, unit.nodes, lineId, day);
  // 노선 전체의 기호나, 이 역을 덮는 구간의 기호 가운데 계통이 아직 내지 않은 것이 있으면 노선 줄도 남긴다
  final shown = {for (final id in serviceIds) for (final row in marks.marksAt(id, unit.nodes, day: day.lo)) row.markKey};
  final identity = own.isNotEmpty ||
      marks.marksAt(lineId, unit.nodes, day: day.lo).any((row) => !row.isSection || !shown.contains(row.markKey));
  bool twin(String id) => sameNamed.exact[id] == lineId || sameNamed.bare[id] == lineId;
  // 노선과 이름이 같은 계통은 노선 줄 그대로다. 노선에 제 기호·번호가 없으면 하나뿐인 다른 이름의 계통도 합친다
  if (rows.length == 1 && (!identity || twin(rows.single.serviceId))) {
    final only = rows.single;
    final opens = sameNamed.exact[only.serviceId] == lineId && _covers(network, only.serviceId, lineId, day);
    return StationLineRow(
      line: line,
      node: node,
      numbers: _distinct([...own, ...only.numbers]),
      track: opens && !only.track.isEmpty ? only.track : track,
      merged: only.serviceId,
      opensService: opens,
      here: here,
    );
  }
  final same = rows.where((row) => sameNamed.exact[row.serviceId] == lineId).firstOrNull;
  final rest = [for (final row in rows) if (row != same) row];
  final bare = [for (final row in rest) if (row.numbers.isEmpty) row];
  final numbered = [for (final row in rest) if (row.numbers.isNotEmpty) row];
  final header = !identity && same == null && (numbered.isNotEmpty || bare.length == 1);
  final opens = same != null && _covers(network, same.serviceId, lineId, day);
  return StationLineRow(
    line: line,
    node: node,
    numbers: _distinct([...own, ...?same?.numbers]),
    track: header ? StationTrack.none : opens && !same.track.isEmpty ? same.track : track,
    merged: same?.serviceId,
    opensService: opens,
    children: [...numbered, ...bare],
    header: header,
    here: here,
  );
}

/// 이 역의 노드를 고르는 차례: 누른 승강장, 이름을 읽는 노드, 나머지는 ID 차례.
List<String> _ordered(StationUnit unit) => {?unit.platform, if (unit.nodes.contains(unit.main)) unit.main, ...unit.nodes.toList()..sort()}.toList();

/// 노선 [lineId]가 [day]에 서는 노드. 그날 서는 노드가 없으면(폐선의 끝날이 범위) 서던 적이 있는 노드다.
String _nodeOf(Network network, StationUnit unit, String lineId, DateSpan? day) {
  final nodes = _ordered(unit);
  final routes = network.routesOfLineMainFirst(lineId);
  if (day != null) {
    for (final node in nodes) {
      if (routes.any((route) => network.stopsOn(route, node, day))) return node;
    }
  }
  for (final node in nodes) {
    if (routes.any((route) => network.stops(route).any((stop) => stop.node == node && stop.isStop))) return node;
  }
  return nodes.first;
}

/// 운행 계통이 서는 노드.
String _serviceNodeOf(Network network, StationUnit unit, String serviceId, DateSpan day) {
  final service = network.data.services.firstWhere((item) => item.id == serviceId);
  final at = {for (final stop in ServiceSplitter(network).stops(service, day)) if (stop.halts) stop.node};
  final nodes = _ordered(unit);
  return nodes.firstWhere(at.contains, orElse: () => nodes.first);
}

/// 이름이 같은 계통이 법적 노선의 그날 역을 모두 지나는가.
bool _covers(Network network, String serviceId, String lineId, DateSpan day) {
  final service = network.data.services.firstWhere((item) => item.id == serviceId);
  final passed = {for (final stop in ServiceSplitter(network).stops(service, day)) network.groupOf(stop.node)};
  for (final route in network.routesOfLine(lineId)) {
    final ridable = {
      for (final hop in network.hops(route))
        if (network.edgeOwned(route, hop.edge, day).ridable) ...[hop.a, hop.b],
    };
    for (final stop in network.stops(route)) {
      if (ridable.contains(stop.node) && network.stopsOn(route, stop.node, day) && !passed.contains(network.groupOf(stop.node))) return false;
    }
  }
  return true;
}

List<StationNumber> _numbers(Network network, Iterable<String> nodes, DateSpan day, {String? lineId, String? serviceId}) =>
    _distinct([for (final node in nodes) ...network.stationNumbers(node, day: day.lo, lineId: lineId, serviceId: serviceId)]);

/// 계통이 매긴 번호. 없으면 같은 기호 그림을 쓰는 다른 주인의 번호이고(한 역에 번호가 하나라 자료에는 한 계통에만 적혀 있다. 京都 A31은
/// 琵琶湖線), 그것도 없으면 이 역에서 지나는 노선의 번호다([_lineNumbersOf]).
List<StationNumber> _serviceNumbers(Network network, Iterable<String> nodes, String serviceId, DateSpan day, {required RouteMarks marks, required String lineId}) {
  final own = _numbers(network, nodes, day, serviceId: serviceId);
  if (own.isNotEmpty) return own;
  final mark = marks.service(serviceId, day: day.lo);
  if (mark?.emblem?.id case final emblem?) {
    final shared = _distinct([
      for (final node in nodes)
        for (final row in network.stationNumbers(node, day: day.lo))
          if (row.symbol == mark!.code && numberMark(marks, row, nodes, day: day.lo)?.emblem?.id == emblem) row,
    ]);
    if (shared.isNotEmpty) return shared;
  }
  return _lineNumbersOf(network, nodes, serviceId, day, code: mark?.code, lineId: lineId);
}

/// 제 번호가 없는 계통이 이 역에서 쓰는 노선의 번호. 노선마다 번호를 매기는 노면전차의 계통(函館市電 2系統·5系統의 DY01·D21·Y24)이 그렇다.
/// 계통을 단 노선 [lineId]의 것이 먼저고, 없으면 이 역에서 그 계통이 지나는 다른 노선의 것이다(宝来・谷地頭線 줄의 2系統이 本線 十字街의 DY20을 쓴다).
///
/// 노면전차는 정류장마다 번호가 하나라 어느 계통이든 그 번호다. 철도는 계통에 다른 글자의 기호가 있으면(京葉線 JE01 아래의 武蔵野線 JM) 그 노선의
/// 번호는 이 계통의 번호가 아니다. 숫자만의 기호(広島電鉄 2号線)는 系統 번호이지 역 번호의 기호가 아니다.
List<StationNumber> _lineNumbersOf(Network network, Iterable<String> nodes, String serviceId, DateSpan day, {required String? code, required String lineId}) {
  final stops = ServiceSplitter(network).stops(network.data.services.firstWhere((item) => item.id == serviceId), day);
  final groups = {for (final node in nodes) network.groupOf(node)};
  final beside = {
    for (final (at, stop) in stops.indexed)
      if (groups.contains(network.groupOf(stop.node)))
        for (final near in [stop, ?stops.elementAtOrNull(at + 1)]) ?network.routes[near.route]?.lineId,
  };
  List<StationNumber> of(Iterable<String> lines) => _distinct([for (final line in lines) ..._numbers(network, nodes, day, lineId: line)]);
  final home = of([lineId]);
  final found = home.isNotEmpty ? home : of(beside);
  final letter = code != null && int.tryParse(code) == null;
  bool ownStyle(StationNumber row) => letter && row.symbol != null && row.symbol != code && network.data.lineTypes[row.lineId] != 'tram';
  return [for (final row in found) if (!ownStyle(row)) row];
}

/// 그 노선이 이 역에서 마지막으로 쓴 번호.
List<StationNumber> _formerNumbers(Network network, Iterable<String> nodes, String lineId) {
  final rows = [
    for (final node in nodes)
      for (final row in network.stationNumberRows(node))
        if (row.lineId == lineId) row,
  ];
  if (rows.isEmpty) return const [];
  final last = rows.map((row) => row.period.toHi).reduce(later);
  return _distinct([for (final row in rows) if (row.period.toHi == last) row]);
}

List<StationNumber> _distinct(Iterable<StationNumber> rows) {
  final seen = <String>{};
  return [for (final row in rows) if (seen.add(row.text)) row];
}

/// 번호와 이어 그릴 기호. 번호의 기호 글자가 주인(노선·운행 계통)의 기호와 같을 때만이고, 노선의 구간 기호(山陽本線의 S·W)도 본다.
/// 숫자만 적는 번호나 기호가 다른 번호는 null이고, 그때는 색 막대로 그린다.
RouteMark? numberMark(RouteMarks marks, StationNumber number, Iterable<String> nodes, {required String day}) {
  final symbol = number.symbol;
  if (symbol == null) return null;
  final own = number.lineId == null ? marks.service(number.serviceId!, day: day) : marks.line(number.lineId!, day: day);
  if (own?.code == symbol) return own;
  return marks.sectionsAt(number.owner, nodes, day: day).where((row) => row.code == symbol).firstOrNull;
}

/// 머리글에 적는 번호. 노선 줄의 차례(누른 승강장이 먼저)이고 같은 글자는 한 번만 적는다. 지금 번호가 없는 폐역은 옛 번호다([former]).
/// 떨어진 옛 자리의 폐역으로 열었으면 그 자리의 번호만이다.
({List<StationNumber> numbers, bool former}) stationHeaderNumbers(Network network, StationUnit unit, List<StationLineRow> rows, DateSpan day) {
  if (unit.split case (final site, _)) return stationHeaderNumbers(network, site, [for (final row in rows) if (row.here) row], day);
  final current = _distinct([
    for (final row in rows) ...[
      ...row.numbers,
      for (final service in row.children) ...service.numbers,
    ],
    if (rows.any((row) => row.running)) ..._numbers(network, unit.nodes, day),
  ]);
  if (current.isNotEmpty || rows.any((row) => row.running)) {
    // `JR-`가 붙는 번호를 앞에 모은다. 다른 회사의 짧은 번호 사이에 긴 번호가 끼지 않는다
    return (numbers: [...current.where((number) => number.lead != null), ...current.where((number) => number.lead == null)], former: false);
  }
  return (numbers: _distinct([for (final row in rows) ...row.former]), former: true);
}

/// 같은 역에서 보이는 이름이 겹치는 노선들. 화면은 이 줄에 회사 이름을 덧붙인다.
Set<String> linesSharingName(Iterable<String> lineIds, String? Function(String lineId) nameOf) {
  final byName = <String, Set<String>>{};
  for (final id in lineIds) {
    if (nameOf(id) case final name?) (byName[name] ??= {}).add(id);
  }
  return {for (final ids in byName.values) if (ids.length > 1) ...ids};
}

/// 역의 그날 상태. 화면은 [open]이 아닐 때만 알약으로 적는다. 떨어진 옛 자리의 폐역으로 열었으면 그 자리만 본다.
enum StationStatus { open, suspended, offSeason, closed, before }

StationStatus stationStatusOf(Network network, StationUnit unit, List<StationLineRow> rows, DateSpan day) {
  if (unit.split case (final site, _)) return stationStatusOf(network, site, [for (final row in rows) if (row.here) row], day);
  if (rows.any((row) => row.line.kind == StationLineKind.stops)) return StationStatus.open;
  final paused = [for (final row in rows) if (row.line.kind == StationLineKind.suspended) row];
  if (paused.isNotEmpty) return paused.every((row) => row.line.offSeason) ? StationStatus.offSeason : StationStatus.suspended;
  final periods = [
    for (final node in unit.nodes)
      for (final route in network.routesAt(node))
        for (final stop in network.stops(route))
          if (stop.node == node && stop.isStop) stop,
  ];
  if (periods.isNotEmpty && periods.every((stop) => stateOfPeriod(day, stop.period) == PeriodState.before)) return StationStatus.before;
  // 재개가 정해지지 않은 정차 공백은 폐역이 아니라 운휴다
  if (periods.any((stop) => !stop.period.ended && openStopGap(day, stop) != null)) return StationStatus.suspended;
  return StationStatus.closed;
}
