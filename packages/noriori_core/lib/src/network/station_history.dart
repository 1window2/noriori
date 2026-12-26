import '../date/date_rules.dart';
import '../date/date_span.dart';
import '../date/period.dart';
import '../name/name_lookup.dart';
import 'network.dart';
import 'network_data.dart';
import 'service_splitter.dart';
import 'station_number.dart';
import 'station_unit.dart';

// 역 상세의 연혁 (DESIGN §8.4). 이설은 옛 자리 노드로 거슬러 올라가 처음 연 날부터 적는다.

/// 연혁의 일 하나의 갈래. 차례가 곧 같은 날 안의 차례다.
enum StationEventKind { closed, downgraded, movedAway, opened, moved, renamed, renumbered, suspended, resumed }

/// 연혁의 일 하나.
final class StationEvent {
  const StationEvent({
    required this.kind,
    required this.lo,
    required this.hi,
    this.node,
    this.lines = const {},
    this.services = const {},
    this.from,
    this.to,
    this.other,
    this.lastDay,
  });

  final StationEventKind kind;

  /// 그날의 가장 이른 날과 가장 늦은 날. 시작을 모르면 [lo]가 [NetPeriod.minDate]다.
  final String lo;
  final String hi;
  final String? node;

  /// 이 역의 다른 노선은 그대로고 이 노선들만의 일이면 그 노선. 역 전체의 일이면 비어 있다.
  final Set<String> lines;

  /// 이 역에 이미 서던 노선이 다른 승강장에 새로 낸 갈래의 운행 계통(1978년의 京王新線). [lines]와 함께 적는다.
  final Set<String> services;

  /// 바뀌기 전과 뒤의 글(역 이름, 역 번호).
  final String? from;
  final String? to;

  /// 이설 전([StationEventKind.moved])·이설 뒤([StationEventKind.movedAway]) 역. 같은 역 단위면 없다.
  final String? other;

  /// 폐지 전날(마지막 영업일). 하루로 정해진 날만이다.
  final String? lastDay;

  @override
  String toString() => 'StationEvent(${kind.name} $lo${hi == lo ? '' : '..$hi'}${from == null ? '' : ' $from→$to'}${other == null ? '' : ' $other'}'
      '${lines.isEmpty ? '' : ' $lines'}${services.isEmpty ? '' : ' $services'})';
}

/// 날짜를 얼마나 아는가. 화면의 점 모양이다.
enum StationEventPrecision { exactDay, approxOrRange, closure }

/// 같은 날의 일을 모은 한 줄.
final class StationHistoryRow {
  const StationHistoryRow({required this.lo, required this.hi, required this.events});

  final String lo;
  final String hi;
  final List<StationEvent> events;

  bool get exact => lo == hi;

  StationEventPrecision get precision => events.any((event) => event.kind == StationEventKind.closed && event.lines.isEmpty)
      ? StationEventPrecision.closure
      : exact
          ? StationEventPrecision.exactDay
          : StationEventPrecision.approxOrRange;
}

/// 노드 → 언어 → 이름 행 (`names.name`).
typedef StationNameRows = Map<String, Map<String, List<NameRow>>>;

/// [unit]의 연혁(오래된 것부터). [names]는 [stationHistoryNodes]의 이름 행이고, [languages]는 앱의 이름 언어 차례다.
List<StationHistoryRow> stationHistory(
  Network network,
  StationUnit unit, {
  StationNameRows names = const {},
  List<String> languages = const ['ja'],
}) {
  final book = _Names(network, names, languages);
  final events = <StationEvent>[];
  final starts = <StationEvent>[];
  for (final node in unit.nodes) {
    events.addAll(_nodeEvents(network, unit, node, book));
    starts.addAll(_laterStarts(network, unit, node));
  }
  return groupStationEvents(_joinStarts(network, [..._untag(network, unit, events), ...starts]));
}

/// 연혁을 쓰는 데 이름 행이 있어야 하는 노드: 이 역의 노드와 이설로 이어진 옛·새 노드.
Set<String> stationHistoryNodes(Network network, StationUnit unit) {
  final out = {...unit.nodes};
  for (final node in unit.nodes) {
    out.addAll([for (final link in _chain(network, node)) link.oldNode]);
    out.addAll([for (final move in network.movesFrom(node)) move.newNode]);
  }
  return out;
}

/// 열람 전용 역의 연혁: 영업한 기간뿐이다.
List<StationHistoryRow> archiveHistory(NetPeriod period) => groupStationEvents([
      if (!period.startUnknown) StationEvent(kind: StationEventKind.opened, lo: period.fromLo, hi: period.fromHi),
      if (period.ended) _closure(period.toLo, period.toHi),
    ]);

/// 같은 날의 일을 한 줄로 모으고 오래된 것부터 세운다.
List<StationHistoryRow> groupStationEvents(Iterable<StationEvent> events) {
  final byDay = <(String, String), List<StationEvent>>{};
  final seen = <Object>{};
  for (final event in events) {
    // 노드·노선만 다른 같은 일은 한 번만 적는다
    if (!seen.add((event.kind, event.lo, event.hi, event.from, event.to, event.other, event.lines.join('|'), event.services.join('|')))) continue;
    (byDay[(event.lo, event.hi)] ??= []).add(event);
  }
  final rows = [
    for (final MapEntry(key: (lo, hi), :value) in byDay.entries)
      StationHistoryRow(lo: lo, hi: hi, events: _stable(value)),
  ];
  rows.sort((a, b) {
    final late = a.hi.compareTo(b.hi);
    return late != 0 ? late : a.lo.compareTo(b.lo);
  });
  return rows;
}

List<StationEvent> _stable(List<StationEvent> events) => [
      for (final kind in StationEventKind.values)
        for (final event in events)
          if (event.kind == kind) event,
    ];

StationEvent _closure(String lo, String hi, {String? node, Set<String> lines = const {}, StationEventKind kind = StationEventKind.closed}) => StationEvent(
      kind: kind,
      lo: lo,
      hi: hi,
      node: node,
      lines: lines,
      lastDay: lo == hi && kind == StationEventKind.closed ? dayBefore(lo) : null,
    );

/// [node]로 이어진 이설을 거슬러 올라간 사슬(새것부터). 옛 역이 새 역과 함께 있던 이설(다른 역에 합침)은 사슬이 아니라 따로 있던 역이라 잇지 않는다.
List<NetNodeMove> _chain(Network network, String node) {
  final out = <NetNodeMove>[];
  final seen = {node};
  var at = node;
  while (true) {
    final opened = _opened(network, at);
    final move = network.movesInto(at).where((move) => opened == null || opened.hi.compareTo(move.lo) >= 0).lastOrNull;
    if (move == null || !seen.add(move.oldNode)) return out;
    out.add(move);
    at = move.oldNode;
  }
}

List<NetStop> _stopRows(Network network, String node) => [
      for (final route in network.routesAt(node))
        for (final stop in network.stops(route))
          if (stop.node == node && stop.isStop) stop,
    ];

/// 정차 기간 [p]가 [lo]~[hi]에 시작한 것보다 먼저 시작했는가. 확실히 서기 시작한 날(가장 늦은 날)로 견준다.
bool _startsBefore(NetPeriod p, String lo, String hi) => p.fromHi.compareTo(hi) < 0 || (p.fromHi == hi && p.fromLo.compareTo(lo) < 0);

({String lo, String hi})? _opened(Network network, String node) {
  ({String lo, String hi})? best;
  for (final stop in _stopRows(network, node)) {
    final p = stop.period;
    if (best == null || _startsBefore(p, best.lo, best.hi)) best = (lo: p.fromLo, hi: p.fromHi);
  }
  return best;
}

({String lo, String hi})? _ended(Network network, String node) {
  ({String lo, String hi})? best;
  for (final stop in _stopRows(network, node)) {
    final p = stop.period;
    if (!p.ended) return null;
    if (best == null || p.toHi.compareTo(best.hi) > 0 || (p.toHi == best.hi && p.toLo.compareTo(best.lo) > 0)) best = (lo: p.toLo, hi: p.toHi);
  }
  return best;
}

/// [lines] 전부가 [day]에(또는 그 전날에) [unit]의 다른 노드([skip] 밖)에 서는가. 같은 역 안에서 자리만 바꾼 것이다.
bool _elsewhere(Network network, StationUnit unit, List<String> skip, Set<String> lines, String day, {bool before = false}) {
  if (lines.isEmpty || day == NetPeriod.minDate) return false;
  final at = before ? dayBefore(day) : day;
  final there = {
    for (final node in unit.nodes)
      if (!skip.contains(node))
        for (final stop in _stopRows(network, node))
          if (stateOnDay(at, stop.period) == PeriodState.yes && !inStopGap(DateSpan.parse(at), stop)) network.routes[stop.routeId]!.lineId,
  };
  return there.containsAll(lines);
}

Set<String> _linesAt(Network network, String node, bool Function(NetPeriod period) test) => {
      for (final stop in _stopRows(network, node))
        if (test(stop.period)) network.routes[stop.routeId]!.lineId,
    };

List<StationEvent> _nodeEvents(Network network, StationUnit unit, String node, _Names book) {
  final chain = _chain(network, node);
  final nodes = [node, for (final move in chain) move.oldNode];
  final events = <StationEvent>[];
  if (_opened(network, nodes.last) case (:final lo, :final hi)?
      when !_elsewhere(network, unit, nodes, _linesAt(network, nodes.last, (period) => period.fromLo == lo && period.fromHi == hi), lo, before: true)) {
    events.add(StationEvent(
      kind: StationEventKind.opened,
      lo: lo,
      hi: hi,
      node: nodes.last,
      lines: _linesAt(network, nodes.last, (period) => period.fromLo == lo && period.fromHi == hi),
    ));
  }
  for (final move in network.movesInto(node).followedBy(chain.skip(chain.isEmpty ? 0 : 1))) {
    events.add(StationEvent(
      kind: StationEventKind.moved,
      lo: move.lo,
      hi: move.hi,
      node: move.newNode,
      lines: _linesAt(network, move.newNode, (period) => stateOfSpan(move.lo, move.hi, period).possible),
      other: unit.nodes.contains(move.oldNode) ? null : move.oldNode,
    ));
    // 옮기면서 이름도 바뀌었다
    final before = book.on(move.oldNode, dayBefore(move.lo)), after = book.on(move.newNode, move.hi);
    if (before != null && after != null && before.ja != after.ja) {
      events.add(StationEvent(kind: StationEventKind.renamed, lo: move.lo, hi: move.hi, node: move.newNode, from: before.text, to: after.text));
    }
  }
  for (final at in nodes) {
    events
      ..addAll(book.renames(at))
      ..addAll(_renumbered(network, at))
      ..addAll(_pauses(network, unit, at));
  }
  if (_ended(network, node) case (:final lo, :final hi)?) {
    final lines = _linesAt(network, node, (period) => period.toHi == hi);
    final away = network.movesFrom(node).lastOrNull;
    if (book.downgraded(node, hi)) {
      events.add(_closure(lo, hi, node: node, lines: lines, kind: StationEventKind.downgraded));
    } else if ((away == null || !unit.nodes.contains(away.newNode)) && !_elsewhere(network, unit, nodes, lines, hi)) {
      events.add(_closure(lo, hi, node: node, lines: lines));
    }
    if (away != null && !unit.nodes.contains(away.newNode)) {
      events.add(StationEvent(kind: StationEventKind.movedAway, lo: away.lo, hi: away.hi, node: node, lines: lines, other: away.newNode));
    }
  }
  return events;
}

/// 이 자리([node]와 그 옛 자리)가 연 뒤에 서기 시작한 노선들(1889년 新宿의 中央本線). 처음 연 날의 노선은 역의 개업이 맡는다.
/// 같은 역의 다른 자리에 이미 서던 노선은 자리만 바꾼 것이면 적지 않고, 그 자리에도 계속 서면 새로 난 갈래의 운행 계통으로 적는다.
List<StationEvent> _laterStarts(Network network, StationUnit unit, String node) {
  final nodes = [node, for (final move in _chain(network, node)) move.oldNode];
  final first = _opened(network, nodes.last);
  final starts = <String, NetPeriod>{};
  for (final at in nodes) {
    for (final stop in _stopRows(network, at)) {
      final line = network.routes[stop.routeId]!.lineId, held = starts[line], p = stop.period;
      if (held == null || _startsBefore(p, held.fromLo, held.fromHi)) starts[line] = p;
    }
  }
  return [
    for (final MapEntry(key: line, value: NetPeriod(fromLo: lo, fromHi: hi)) in starts.entries)
      if (_elsewhere(network, unit, nodes, {line}, lo, before: true)) ...[
        if (_elsewhere(network, unit, nodes, {line}, hi))
          if (_branchServices(network, node, line, lo, hi) case final services when services.isNotEmpty)
            StationEvent(kind: StationEventKind.opened, lo: lo, hi: hi, node: node, services: services),
      ] else if ((lo: lo, hi: hi) != first)
        StationEvent(kind: StationEventKind.opened, lo: lo, hi: hi, node: node, lines: {line}),
  ];
}

/// 노선 [line]이 [node]에 서기 시작한 날([lo]~[hi])에 함께 생긴, 그 노선의 갈래만 달리는 운행 계통.
Set<String> _branchServices(Network network, String node, String line, String lo, String hi) {
  final splitter = ServiceSplitter(network);
  return {
    for (final service in network.data.services)
      if (service.editions.firstOrNull case final edition? when edition.period.fromLo == lo && edition.period.fromHi == hi)
        if (edition.parts.every((part) => network.routes[part.routeId]?.lineId == line) &&
            splitter.halts(service, null, edition: edition).any((stop) => stop.node == node || stop.onward == node))
          service.id,
  };
}

/// 같은 날 서기 시작한 노선을 한 줄로 모은다. 노선은 노선 표의 차례다. 역 전체의 개업이면 그것만 남긴다.
List<StationEvent> _joinStarts(Network network, List<StationEvent> events) {
  final byDay = <(String, String), List<StationEvent>>{};
  for (final event in events) {
    if (event.kind == StationEventKind.opened) (byDay[(event.lo, event.hi)] ??= []).add(event);
  }
  final seen = <(String, String)>{};
  return [
    for (final event in events)
      if (event.kind != StationEventKind.opened)
        event
      else if (seen.add((event.lo, event.hi)))
        if (byDay[(event.lo, event.hi)]! case final same)
          same.where((e) => e.lines.isEmpty && e.services.isEmpty).firstOrNull ??
              StationEvent(
                kind: StationEventKind.opened,
                lo: event.lo,
                hi: event.hi,
                node: event.node,
                lines: ({for (final e in same) ...e.lines}.toList()..sort((a, b) => network.lineRankOf(a).compareTo(network.lineRankOf(b)))).toSet(),
                services: {for (final e in same) ...e.services},
              ),
  ];
}

/// 한 노드만 있는 역이거나 노선이 하나뿐이면 어느 노선의 일인지 적을 필요가 없다. 여럿이면 그 역 노선 전부의 일만 떼어 낸다.
/// 처음 연 일과 마지막 폐지는 역 자체의 일이라 떼어 낸다.
List<StationEvent> _untag(Network network, StationUnit unit, List<StationEvent> events) {
  final all = {for (final event in events) if (event.kind == StationEventKind.opened) ...event.lines};
  final opened = [for (final event in events) if (event.kind == StationEventKind.opened) event];
  final single = unit.nodes.length == 1 || opened.length <= 1 && all.length <= 1;
  StationEvent strip(StationEvent event) => StationEvent(
        kind: event.kind,
        lo: event.lo,
        hi: event.hi,
        node: event.node,
        from: event.from,
        to: event.to,
        other: event.other,
        lastDay: event.lastDay,
      );
  final gone = events.where((event) => event.kind == StationEventKind.closed).toList();
  final allGone = gone.length >= unit.nodes.length;
  final lastGone = allGone && gone.isNotEmpty ? gone.map((event) => event.hi).reduce(later) : null;
  return [
    for (final event in events)
      switch (event.kind) {
        StationEventKind.suspended || StationEventKind.resumed when unit.nodes.length == 1 && event.lines.isNotEmpty => event,
        _ when single => strip(event),
        StationEventKind.closed when event.hi == lastGone && gone.where((other) => other.hi == lastGone).length == gone.length => strip(event),
        StationEventKind.renamed || StationEventKind.renumbered => strip(event),
        _ => event,
      },
  ];
}

/// 역 번호가 바뀐 일: 같은 주인·승강장의 줄이 끝난 날 다음 줄이 시작한다.
List<StationEvent> _renumbered(Network network, String node) {
  final rows = network.stationNumberRows(node);
  return [
    for (final row in rows)
      if (row.period.ended)
        if (rows.where((next) => _sameSeries(row, next) && next.text != row.text && follows(row.period, next.period).possible).firstOrNull case final next?)
          StationEvent(
            kind: StationEventKind.renumbered,
            lo: next.period.fromLo,
            hi: next.period.fromHi,
            node: node,
            from: row.text,
            to: next.text,
          ),
  ];
}

bool _sameSeries(StationNumber a, StationNumber b) => a.owner == b.owner && a.platform == b.platform;

/// 정차 공백과, 이 역에 닿는 그 노선의 칸이 모두 운휴였던 때. 노선마다 본다.
List<StationEvent> _pauses(Network network, StationUnit unit, String node) {
  final byLine = <String, Set<(String, String, String, String)>>{};
  void add(String line, NetPeriod p) => (byLine[line] ??= {}).add((p.fromLo, p.fromHi, p.toLo, p.toHi));
  for (final route in network.routesAt(node)) {
    final line = network.routes[route]!.lineId;
    final stops = [for (final stop in network.stops(route)) if (stop.node == node && stop.isStop) stop];
    if (stops.isEmpty) continue;
    for (final stop in stops) {
      for (final gap in stop.gaps) {
        if (!gap.ended && openStopGap(null, stop) != gap) continue;
        add(line, gap);
      }
    }
    final edges = {for (final hop in network.hops(route)) if (hop.a == node || hop.b == node) hop.edge};
    for (final edge in edges) {
      for (final life in network.livesOf(edge)) {
        if (!life.suspended) continue;
        final from = life.period.fromHi;
        // 그날 역이 서는 노선이고, 닿는 칸 가운데 다니는 것이 없어야 역의 운휴다
        if (!stops.any((stop) => stateOnDay(from, stop.period) == PeriodState.yes)) continue;
        final moving = edges.any((other) => switch (network.lifeOn(other, DateSpan.parse(from))) {
              LifeState.open || LifeState.maybeOpen || LifeState.maybeSuspended => true,
              _ => false,
            });
        if (!moving) add(line, life.period);
      }
    }
  }
  final lines = _linesAt(network, node, (_) => true);
  final spans = <(String, String, String, String), Set<String>>{};
  for (final MapEntry(key: line, value: rows) in byLine.entries) {
    for (final row in rows) {
      // 그동안 그 노선이 같은 역의 다른 자리에 섰으면 역이 쉰 것이 아니다(京津線 浜大津)
      if (_elsewhere(network, unit, [node], {line}, row.$2)) continue;
      (spans[row] ??= {}).add(line);
    }
  }
  return [
    for (final MapEntry(key: (fromLo, fromHi, toLo, toHi), value: on) in spans.entries) ...[
      StationEvent(kind: StationEventKind.suspended, lo: fromLo, hi: fromHi, node: node, lines: on.length == lines.length ? const {} : on),
      // 운휴 끝에 그대로 폐지된 것은 재개가 아니다
      if (toHi != DateSpan.maxDate && _stopRows(network, node).any((stop) => stateOnDay(toHi, stop.period).possible && !inStopGap(DateSpan.parse(toHi), stop)))
        StationEvent(kind: StationEventKind.resumed, lo: toLo, hi: toHi, node: node, lines: on.length == lines.length ? const {} : on),
    ],
  ];
}

/// 연혁에 적을 이름.
final class _Names {
  _Names(this.network, this.rows, this.languages);

  final Network network;
  final StationNameRows rows;
  final List<String> languages;

  /// 그날 이름. 표시용 머리(臨)·꼬리(旧)는 뗀다: 이름이 바뀐 것이 아니다.
  ({String text, String ja})? on(String node, String day, {String? lineId}) {
    final byLang = rows[node];
    if (byLang == null) return null;
    String? pick(String lang) => pickName(byLang[lang] ?? const [], lineId: lineId, date: day, floor: network.floorDate);
    final ja = pick('ja');
    if (ja == null) return null;
    final text = languages.map(pick).nonNulls.firstOrNull ?? ja;
    return (text: stripNameMark(text), ja: stripNameMark(ja));
  }

  bool downgraded(String node, String day) {
    final after = on(node, day);
    return after != null && _signal.hasMatch(after.ja);
  }

  List<StationEvent> renames(String node) {
    final out = <StationEvent>[];
    final ja = rows[node]?['ja'] ?? const <NameRow>[];
    for (final row in [...ja.where((row) => row.lineId == null), ...ja.where((row) => row.lineId != null)]) {
      final period = row.period;
      if (period == null || !period.ended || everSure(period) == false && period.fromLo == period.toHi) continue;
      final day = nameEndDay(period, floor: network.floorDate);
      final before = on(node, dayBefore(day), lineId: row.lineId), after = on(node, day, lineId: row.lineId);
      if (before == null || after == null || before.ja == after.ja) continue;
      if (_signal.hasMatch(after.ja) || _signal.hasMatch(before.ja)) continue;
      // 그날 그 노선이 이 역에 서지 않으면 이름이 바뀐 것이 아니라 그 노선의 줄이 끝난 것이다
      final stops = _stopRows(network, node).where((stop) => row.lineId == null || network.routes[stop.routeId]!.lineId == row.lineId);
      if (!stops.any((stop) => stateOnDay(day, stop.period).possible)) continue;
      // 노선 한정 이름은 역 이름이 바뀐 것과 다를 때만 적는다
      if (row.lineId != null && out.any((event) => event.lo == period.toLo && event.hi == period.toHi)) continue;
      // 화면 언어로 같으면(三宮 → 三ノ宮) 일본어 이름을 적는다
      final same = before.text == after.text;
      out.add(StationEvent(
        kind: StationEventKind.renamed,
        lo: period.toLo,
        hi: period.toHi,
        node: node,
        from: same ? before.ja : before.text,
        to: same ? after.ja : after.text,
      ));
    }
    return out;
  }
}

final _signal = RegExp(r'(?:信号場|信号所)$');
final _mark = RegExp(
  r'^[(（](?:臨|임)[)）]\s*|\s*[(（](?:旧|仮|구|임시|old|seasonal|temp\.?)(?: \d{4})?[)）]',
  caseSensitive: false,
);

/// 역 이름에서 상태를 알리는 표시(（臨）, （旧）)를 뗀 이름.
String stripNameMark(String name) {
  final bare = name.replaceAll(_mark, '').trim();
  return bare.isEmpty ? name : bare;
}
