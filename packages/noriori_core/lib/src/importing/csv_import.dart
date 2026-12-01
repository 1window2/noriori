import '../date/date_rules.dart';
import '../date/date_span.dart';
import '../ids.dart';
import '../name/name_lookup.dart';
import '../network/network.dart';
import '../network/network_data.dart';
import '../network/ride_interpreter.dart';
import '../network/route_resolver.dart';
import '../network/service_splitter.dart';
import '../records/derived.dart';
import '../records/record.dart';
import 'noritsubushi_csv.dart';

const importSourceNoritsubushi = 'noritsubushi';

/// 못 맞춘 행의 자리표시자. 선로망에 없는 ID라 재해석이 `unknown_ref`로 둔다.
const unmatchedRef = 'unmatched';

/// 일본어 이름과 별칭에서 ID로 가는 표. 키는 [importKey]다.
final class ImportNames {
  const ImportNames({
    required this.routes,
    required this.lines,
    required this.nodes,
    this.services = const {},
    this.routeStations = const {},
    this.operators = const {},
  });

  final Map<String, Set<String>> routes;
  final Map<String, Set<String>> lines;
  final Map<String, Set<String>> nodes;

  /// 계통 한정 역 대응(노리츠부시 대응표 stations): 계통 ID → importKey(노리츠부시 역 이름) → 노드 ID.
  /// 노리츠부시 구간 끝 역이 우리 계통에 없을 때 그 계통 안에서만 바꿔 읽는다(東北貨物線 「田端信号場～上中里」 → 王子, 5회차 2026-11-24)
  final Map<String, Map<String, String>> routeStations;

  /// 운행 계통 이름과 노리츠부시 대응표의 노선명 (DESIGN §10.2). 공식 노선 구성과 다르게 나뉜 노선은 운행 계통으로 펼친다.
  final Map<String, Set<String>> services;

  /// 사업자의 모든 기간 이름. 같은 이름의 노선(本線, 神戸高速線, 会津線)을 회사명으로 가린다
  final Map<String, Set<String>> operators;
}

/// `ケ`와 `ヶ`, 전각 괄호, 띄어쓰기 차이를 없앤다.
String importKey(String name) =>
    foldSearchText(name.replaceAll('（', '(').replaceAll('）', ')')).replaceAll(' ', '');

/// 역 이름이 가리킬 수 있는 꼴의 키. 앞의 꼴이 먼저다: 그대로, 표식을 뗀 이름, 괄호를 뗀 이름, 괄호 속 옛 이름, 「／」로 묶인 역.
///
/// 노리츠부시의 표기(`*`, `[枇杷島分岐点]`, `【旧】高岡駅前`, `興津(仮)`, `(臨)偕楽園`, `名古屋城（旧市役所）`, `とうきょうスカイツリー／押上`)를
/// 역마다 별칭을 두지 않고 규칙으로 읽는다
List<String> importStationKeys(String name) {
  final plain = name.trim().replaceFirst(RegExp(r'^\*'), '').replaceAll(RegExp('【[^】]*】|〈[^〉]*〉'), '').replaceAll(RegExp(r'[\[\]]'), '');
  final base = plain.replaceAll(_parens, '');
  return {
    for (final text in [
      name,
      plain,
      base,
      plain.replaceFirst(_halt, ''),
      for (final inner in _parens.allMatches(plain))
        if (inner.group(1)!.length > 1 && inner.group(1)!.startsWith('旧')) inner.group(1)!.substring(1),
      ...base.split(RegExp('[／/]')),
    ])
      importKey(text),
  }.where((key) => key.isNotEmpty).toList();
}

/// 이름표에 넣는 꼴의 키. 표식을 뗀 이름으로도 찾는다(옛 자리 역 `苗穂（旧）`·`三河知立【旧】`는 옛날에 표식 없이 적혔다).
List<String> importIndexKeys(String name) => {
      importKey(name),
      importKey(name.replaceAll(RegExp(r'【旧】|[(（](旧|仮|臨|信)[)）]'), '').replaceFirst(_halt, '')),
    }.where((key) => key.isNotEmpty).toList();

final _halt = RegExp(r'(仮乗降場|信号場|信号所)$');
final _parens = RegExp(r'[(（]([^)）]*)[)）]');

enum MissReason { line, station, path }

sealed class RowResult {
  const RowResult();
}

/// 맞춘 행. 값은 재해석이 같은 경로를 다시 찾는 데 필요한 입력이다.
final class RowMatched extends RowResult {
  const RowMatched({
    required this.lineId,
    required this.routeId,
    required this.fromNode,
    required this.toNode,
    required this.meters,
    this.direction,
    this.asOf,
    this.legs = const [],
    this.serviceId,
  });

  final String lineId;
  final String routeId;
  final String fromNode;
  final String toNode;
  final int meters;
  final String? direction;
  final String? asOf;

  /// 나눠 펼친 행의 구간들(운행 계통의 공식 구간, 고리 한 바퀴와 나머지). 비면 위의 한 구간이다.
  final List<RideLeg> legs;

  /// 운행 계통으로 펼친 행의 운행 계통. 호환판이 다시 한 행으로 합친다.
  final String? serviceId;
}

/// 맞출 수 있는 길 하나. 회사 → 적힌 그대로의 역 이름 → 그날의 노선 → 그 자리에 서던 역 → 그날 있던 길 → 파일의 거리 → 이름 그대로의 계통 → 거리 차의 순서로 고른다.
final class _Way {
  const _Way(
    this.match, {
    required this.company,
    required this.loose,
    required this.foreign,
    required this.lost,
    required this.moved,
    required this.gone,
    required this.gap,
    required this.rank,
  });

  final RowMatched match;

  /// 회사명과 얼마나 맞는가. 0이면 전 구간이 그 회사다.
  final int company;

  /// 역 이름이 적힌 그대로가 아니라 표식을 떼고 맞았다.
  final bool loose;

  /// 그날 다른 노선의 구간이다(이관 전후). 그날 가진 노선의 계통이 먼저다.
  final bool foreign;

  /// 날짜가 있는데 그날 탈 수 없어 날짜 모름이 된다.
  final bool lost;

  /// 선로는 있는데 그 자리에 서지 않는다. 같은 선로 위에서 옮긴 역(苗穂, 淀)은 거리와 상관없이 그날의(날짜를 모르면 지금의) 자리다.
  final bool moved;

  /// 날짜를 모르는데 지금 없는 구간이다. 선로째 옮긴 곳(吾妻線)은 지금 선로와 거리로 가른다.
  final bool gone;
  final int gap;
  final int rank;

  /// 거리가 0.1 km 안으로 맞는다. 営業キロ의 반올림 차이다.
  bool get near => gap <= 100;

  static int compare(_Way a, _Way b) {
    int flag(bool x, bool y) => (x ? 1 : 0) - (y ? 1 : 0);
    final sameEnds = a.match.fromNode == b.match.fromNode && a.match.toNode == b.match.toNode;
    final distance = [flag(!a.near, !b.near), if (!a.near && !b.near) a.gap - b.gap];
    for (final order in [
      a.company - b.company,
      flag(a.loose, b.loose),
      flag(a.foreign, b.foreign),
      if (!a.gone && !b.gone) flag(a.moved, b.moved),
      if (sameEnds) ...distance,
      flag(a.lost, b.lost),
      ...distance,
      a.rank - b.rank,
      flag(a.gone, b.gone),
      a.gap - b.gap,
    ]) {
      if (order != 0) return order;
    }
    return 0;
  }
}

final class RowMissed extends RowResult {
  const RowMissed(this.reason);

  final MissReason reason;
}

/// CSV 행을 (계통, 역, 경로)로 맞춘다 (DESIGN §10.2).
final class CsvMatcher {
  CsvMatcher(this.network, this.names) : _resolver = RouteResolver(network);

  final Network network;
  final ImportNames names;
  final RouteResolver _resolver;

  RowResult match(CsvRide row) {
    final routes = _routesOf(row.line);
    final known = _known(row.from) && _known(row.to);
    final ways = <_Way>[
      for (final (route, rank) in routes)
        for (final (from, a) in _nodesOn(route, row.from))
          for (final (to, b) in _nodesOn(route, row.to)) ..._ways(route, from, to, row, rank, loose: a || b),
    ];
    _Way? best;
    for (final way in ways) {
      if (best == null || _Way.compare(way, best) < 0) best = way;
    }
    if (best != null) return best.match;
    final service = _service(row);
    if (service != null) return service;
    if (routes.isEmpty && _servicesOf(row.line).isEmpty) return const RowMissed(MissReason.line);
    final onRoute = routes.any((r) => _nodesOn(r.$1, row.from).isNotEmpty && _nodesOn(r.$1, row.to).isNotEmpty);
    return RowMissed(known || onRoute ? MissReason.path : MissReason.station);
  }

  bool _known(String name) => importStationKeys(name).any(names.nodes.containsKey);

  /// 그 이름이 그 계통에서 가리키는 역들. 먼저 맞는 꼴에서 멈춘다. 계통 한정 역 대응은 그 계통에서 그대로 받는다
  /// 함께 돌려주는 값은 적힌 그대로가 아니라 표식을 떼고 맞췄는가다.
  Iterable<(String, bool)> _nodesOn(String routeId, String name) => _pickNodes(name, {for (final stop in network.stops(routeId)) stop.node}, routeId: routeId);

  Iterable<(String, bool)> _pickNodes(String name, Set<String> stops, {String? routeId}) {
    for (final (at, key) in importStationKeys(name).indexed) {
      final hit = {
        ...?names.nodes[key],
        if (names.routeStations[routeId]?[key] case final String node) node,
      }.intersection(stops);
      if (hit.isNotEmpty) return [for (final node in hit) (node, at > 0)];
    }
    return const [];
  }

  List<String> _servicesOf(String line) => [
        ...?names.services[importKey(line)] ?? names.services[importKey(_withoutParens(line))],
      ];

  /// 노리츠부시가 공식 노선과 다르게 나눈 노선(副都心線 和光市～渋谷, 札幌市電 한 노선)은 운행 계통으로 펼쳐
  /// 공식 구간마다 나눈 한 기록으로 넣는다 (DESIGN §10.2 노리츠부시 대응표). 고리는 파일의 거리에 가까운 방향이다
  RowMatched? _service(CsvRide row) {
    final splitter = ServiceSplitter(network);
    final date = row.dateInput == null ? null : DateSpan.parse(row.dateInput!);
    RowMatched? best;
    var bestGap = 0;
    for (final id in _servicesOf(row.line)) {
      final service = network.data.services.where((x) => x.id == id).firstOrNull;
      if (service == null) continue;
      final edition = splitter.edition(service, date) ?? splitter.layout(service, date);
      if (edition == null) continue;
      final stops = splitter.stops(service, date, edition: edition);
      final nodes = {for (final stop in stops) stop.node};
      final froms = {for (final (node, _) in _pickNodes(row.from, nodes)) node};
      final tos = {for (final (node, _) in _pickNodes(row.to, nodes)) node};
      for (final from in stops.where((stop) => froms.contains(stop.node))) {
        for (final to in stops.where((stop) => tos.contains(stop.node) && stop.index != from.index)) {
          for (final up in service.closed ? const [true, false] : const [true]) {
            final legs = splitter.legs(service, stops, from, to, date: date, lineName: (line) => line, nodeName: (node) => node, up: up);
            if (legs == null || legs.isEmpty) continue;
            final total = service.closed ? _loopMeters(stops, from, to, up) : (to.meters - from.meters).abs();
            final gap = _gap(total, row.meters);
            if (best != null && gap >= bestGap) continue;
            best = RowMatched(
              lineId: legs.first.lineId.value,
              routeId: legs.first.routeId.value,
              fromNode: legs.first.fromNode.value,
              toNode: legs.last.toNode.value,
              meters: total,
              legs: legs,
              serviceId: service.id,
            );
            bestGap = gap;
          }
        }
      }
    }
    return best;
  }

  int _loopMeters(List<ServiceStop> stops, ServiceStop from, ServiceStop to, bool up) {
    final round = stops.last.meters;
    final forward = (to.meters - from.meters) % (round == 0 ? 1 : round);
    final ahead = forward < 0 ? forward + round : forward;
    return up ? ahead : round - ahead;
  }

  /// 괄호까지 맞는 계통이 먼저다(0). 같은 노선의 다른 계통(1)은 옛 선로·갈라진 선로라 그 이름의 계통으로 갈 수 없거나 거리가 다를 때 쓴다.
  /// 애칭 괄호는 노선 이름으로 내려간다. 본선이 앞선다.
  List<(String, int)> _routesOf(String line) {
    final key = importKey(line);
    final exact = {...?names.routes[key]}.where(network.routes.containsKey).toSet();
    final lines = names.lines[key] ?? names.lines[importKey(_withoutParens(line))] ?? const {};
    final others = {
      for (final id in lines) ...network.routesOfLine(id),
      for (final id in exact) ...network.routesOfLine(network.routes[id]!.lineId),
    }.difference(exact);
    int order(String a, String b) {
      final main = _rank(a).compareTo(_rank(b));
      return main != 0 ? main : a.compareTo(b);
    }

    return [
      for (final id in exact.toList()..sort(order)) (id, 0),
      for (final id in others.toList()..sort(order)) (id, exact.isEmpty ? 0 : 1),
    ];
  }

  int _rank(String routeId) => network.routes[routeId]!.role == 'main' ? 0 : 1;

  String _withoutParens(String line) => line.split(RegExp('[(（]')).first;

  int _gap(int meters, int? fileMeters) => fileMeters == null ? 0 : (meters - fileMeters).abs();

  /// 묻는 대신 파일의 거리로 고를 길들. 순환 방향과 이설 선로는 거리가 다르다.
  ///
  /// 노리츠부시 행에는 방향이 없다(탄 구간만 뜻함). 한 방향 운행·정차 때문에 그 방향으로 못 가면 뒤집어 받고,
  /// 한 방향 계통에서는 뒤집은 쪽도 후보로 둔다 (DESIGN §8 한 방향 운행·한 방향 정차).
  Iterable<_Way> _ways(String routeId, String from, String to, CsvRide row, int rank, {required bool loose}) sync* {
    yield* _waysOf(routeId, from, to, row, rank, loose: loose);
    final oneWay = network.hasOneWay(routeId) ||
        network.data.stopDirections.any((x) => x.routeId == routeId && (x.node == from || x.node == to));
    if (oneWay && from != to) yield* _waysOf(routeId, to, from, row, rank, loose: loose);
  }

  Iterable<_Way> _waysOf(String routeId, String from, String to, CsvRide row, int rank, {required bool loose}) sync* {
    final route = network.routes[routeId]!;
    final date = row.dateInput == null ? null : DateSpan.parse(row.dateInput!);
    Expansion record(String a, String b, {String? direction, DateSpan? asOf}) =>
        _resolver.record(routeId, a, b, date: date, direction: direction, asOf: asOf);
    _Way? take(List<(Expansion, String?)> parts, {String? asOf}) {
      if (parts.any((part) => !part.$1.saved)) return null;
      final edges = [for (final (part, _) in parts) ...part.edges];
      final meters = parts.fold(0, (sum, part) => sum + (part.$1.meters ?? 0));
      final lost = date != null && parts.any((part) => part.$1.demoted);
      final undated = date == null || lost;
      final gone = undated && edges.any((edge) => network.endOf(edge) != null || network.attrsOf(edge, route.lineId).every((attr) => attr.period.ended));
      final day = undated ? null : normalizeRideDate(date);
      var at = from;
      final legs = <RideLeg>[];
      if (parts.length > 1) {
        for (final (part, direction) in parts) {
          final end = part.nodes.last;
          legs.add(RideLeg(
            seq: legs.length,
            lineId: LineId(route.lineId),
            routeId: RouteId(routeId),
            fromNode: NodeId(at),
            toNode: NodeId(end),
            direction: direction,
            lineLabel: route.lineId,
            fromLabel: at,
            toLabel: end,
          ));
          at = end;
        }
      }
      return _Way(
        RowMatched(
          lineId: route.lineId,
          routeId: routeId,
          fromNode: from,
          toNode: to,
          meters: meters,
          direction: parts.length > 1 ? null : parts.single.$2,
          asOf: asOf,
          legs: legs,
        ),
        company: _companyGap(row.company, edges, route.lineId, parts.first.$1.date),
        loose: loose,
        foreign: !undated && parts.any((part) => part.$1.legs.any((leg) => leg.lineId != route.lineId)),
        lost: lost,
        moved: _off(routeId, from, day, row) || _off(routeId, to, day, row),
        gone: gone,
        gap: _gap(meters, row.meters),
        rank: rank,
      );
    }

    final ways = <_Way?>[];
    final ring = route.closed && row.meters != null;
    if (ring) {
      // 순환 계통은 방향을 안 주면 짧은 쪽이라 긴 쪽으로 탄 행이 틀린다
      for (final direction in const [seqUp, seqDown]) {
        ways.add(take([(record(from, to, direction: direction), direction)]));
      }
    } else {
      final plain = record(from, to);
      switch (plain.reason) {
        case ExpandReason.ambiguousPath:
          for (final direction in const [seqUp, seqDown]) {
            ways.add(take([(record(from, to, direction: direction), direction)]));
          }
        case ExpandReason.relocatedParallel:
          for (final option in plain.options.reversed) {
            ways.add(take([(record(from, to, asOf: DateSpan.parse(option.asOf)), null)], asOf: option.asOf));
          }
        default:
          ways.add(take([(plain, null)]));
      }
    }
    // 올가미(大江戸線 都庁前–光が丘 40.7 km)의 한 바퀴와 나머지를 한 번에 적은 행
    if (ring && from != to && !ways.any((way) => way != null && way.near)) {
      final loop = _resolver.ringNodes(routeId);
      for (final lap in const [seqUp, seqDown]) {
        for (final rest in const [seqUp, seqDown]) {
          if (loop.contains(from)) ways.add(take([(record(from, from, direction: lap), lap), (record(from, to, direction: rest), rest)]));
          if (loop.contains(to)) ways.add(take([(record(from, to, direction: rest), rest), (record(to, to, direction: lap), lap)]));
        }
      }
    }
    yield* ways.nonNulls;
  }

  /// 그날의 자리가 아닌가. 날짜를 모르면 지금 자리이고, 이름에 【旧】가 붙은 역은 옛 자리라야 맞다.
  bool _off(String routeId, String node, DateSpan? day, CsvRide row) {
    final old = day == null && [row.from, row.to].any((name) =>
        name.contains(RegExp('【旧】|[(（]旧[)）]')) && importStationKeys(name).any((key) => names.nodes[key]?.contains(node) ?? false));
    return _openAt(routeId, node, day) == old;
  }

  final Map<String, Set<String>> _companies = {};

  /// 그날(모르면 지금) 그 계통의 그 자리에 서는가.
  bool _openAt(String routeId, String node, DateSpan? day) => network.stops(routeId).any((stop) =>
      stop.node == node &&
      (day == null ? !stop.period.ended : const {PeriodState.yes, PeriodState.maybe}.contains(stateOfPeriod(day, stop.period))));

  /// 그 구간을 그 회사가 맡았는가. 날짜를 모르면 그 노선에서 맡은 적이 있는지 본다. 모르는 회사명은 가리지 않는다.
  int _companyGap(String company, List<String> edges, String lineId, DateSpan? date) {
    final ids = _companies[company] ??= {
      for (final key in importStationKeys(company)) ...?names.operators[key],
      // 노리츠부시의 폐선 회사명 「旧国鉄・JR各社」
      if (company.contains('国鉄'))
        for (final MapEntry(:key, :value) in names.operators.entries)
          if (key.contains('国有鉄道') || key.startsWith('jr')) ...value,
    };
    if (ids.isEmpty || edges.isEmpty) return 0;
    var hits = 0;
    for (final edge in edges) {
      final on = date == null ? null : network.attrOn(edge, lineId, date).$1;
      final owners = on == null ? {for (final attr in network.attrsOf(edge, lineId)) attr.operatorId} : {on.operatorId};
      if (owners.any(ids.contains)) hits++;
    }
    return hits == edges.length ? 0 : hits > 0 ? 1 : 2;
  }
}

enum ImportState { fresh, existing, deleted }

/// 가져올 파일의 행 하나와 그 결과.
final class ImportRow {
  const ImportRow({
    required this.row,
    required this.result,
    required this.rideId,
    required this.state,
    this.undated = false,
  });

  final CsvRide row;
  final RowResult result;
  final RideId rideId;
  final ImportState state;

  /// 파일에 날짜가 있지만 날짜 모름으로 들어간다. 그날 탈 수 없거나 기준일 이전인 행이다 (DESIGN §10.2).
  /// `date_input`에는 파일의 날짜가 그대로 남는다.
  final bool undated;

  /// 파일의 거리와 0.1km 단위로 다른가.
  bool get kmDiffers {
    final matched = result;
    final file = row.meters;
    if (matched is! RowMatched || file == null) return false;
    return (matched.meters + 50) ~/ 100 != (file + 50) ~/ 100;
  }
}

/// 확인 화면의 내용. 아직 아무것도 쓰지 않았다.
final class ImportPlan {
  const ImportPlan({required this.rows, required this.broken});

  final List<ImportRow> rows;
  final List<String> broken;

  Iterable<ImportRow> ofState(ImportState state) => rows.where((row) => row.state == state);

  /// 못 맞춘 행. 이미 들어온 행은 다시 묻지 않는다.
  List<ImportRow> get missed => [
        for (final row in ofState(ImportState.fresh))
          if (row.result is RowMissed) row,
      ];

  /// 날짜 모름으로 넣는 새 행. 결과에는 건수만 보여 주고 기준일은 말하지 않는다 (DESIGN §10.2).
  List<ImportRow> get undated => [
        for (final row in ofState(ImportState.fresh))
          if (row.undated) row,
      ];

  List<ImportRow> get kmDiffers => [
        for (final row in rows)
          if (row.kmDiffers) row,
      ];

  /// 새로 넣는 행의 거리 합계.
  int get freshMeters => ofState(ImportState.fresh).fold(0, (sum, row) {
        final result = row.result;
        return result is RowMatched ? sum + result.meters : sum;
      });
}

/// ID의 재료. 같은 파일을 다시 넣어도 같고 일반판과 코멘트판도 같다 (DESIGN §10.2).
String csvRideKey(CsvRide row, int occurrence) => [
      importSourceNoritsubushi,
      row.company,
      row.line,
      row.from,
      row.to,
      row.dateInput ?? '',
      '$occurrence',
    ].join('\n');

/// [known]은 이미 있는 기록의 ID와 삭제 여부다. [idOf]는 재료에서 ID를 만든다.
ImportPlan planImport(
  CsvFile file,
  CsvMatcher matcher,
  Map<String, bool> known, {
  required String Function(String key) idOf,
}) {
  final seen = <String, int>{};
  final rows = <ImportRow>[];
  final interpreter = RideInterpreter(matcher.network);
  for (final row in file.rides) {
    final key = [row.company, row.line, row.from, row.to, row.dateInput].join('\n');
    final occurrence = seen[key] = (seen[key] ?? 0) + 1;
    final id = RideId(idOf(csvRideKey(row, occurrence)));
    final result = matcher.match(row);
    rows.add(
      ImportRow(
        row: row,
        result: result,
        rideId: id,
        state: switch (known[id.value]) {
          null => ImportState.fresh,
          true => ImportState.deleted,
          false => ImportState.existing,
        },
        undated: result is RowMatched && _undated(row, result, interpreter),
      ),
    );
  }
  return ImportPlan(rows: rows, broken: file.broken);
}

/// 저장과 같은 해석으로 날짜가 남는지 본다. 팝업이 없으므로 묻지 않고 날짜 모름으로 넣는다 (ARCHITECTURE §3.4).
bool _undated(CsvRide row, RowMatched matched, RideInterpreter interpreter) {
  if (row.dateInput == null) return false;
  final derived = interpreter.ride(
    importedRide(
      ImportRow(row: row, result: matched, rideId: const RideId('plan'), state: ImportState.fresh),
      edition: '',
      now: 0,
      deviceId: '',
      lineLabel: '',
      fromLabel: '',
      toLabel: '',
    ),
  );
  final saved = derived.status == ResolveStatus.ok || derived.status == ResolveStatus.partial;
  return saved && derived.date == null;
}

/// 저장할 기록. 끝은 승하차가 아니라 통과다 (DESIGN §10.2).
Ride importedRide(
  ImportRow item, {
  required String edition,
  required int now,
  required String deviceId,
  required String lineLabel,
  required String fromLabel,
  required String toLabel,
  String? fileName,
  List<RideLeg>? legs,
}) {
  final result = item.result;
  final matched = result is RowMatched ? result : null;
  final split = legs ?? (matched == null || matched.legs.isEmpty ? null : matched.legs);
  return Ride(
    rideId: item.rideId,
    datasetVersion: edition,
    createdAt: now,
    updatedAt: now,
    deviceId: deviceId,
    dateInput: item.row.dateInput,
    note: item.row.comment,
    fromAlighted: false,
    toAlighted: false,
    importSource: fileName == null ? importSourceNoritsubushi : '$importSourceNoritsubushi:$fileName',
    importRaw: item.row.raw,
    serviceId: matched?.serviceId == null ? null : ServiceId(matched!.serviceId!),
    legs: split ??
        [
          RideLeg(
            seq: 0,
            lineId: LineId(matched?.lineId ?? unmatchedRef),
            routeId: RouteId(matched?.routeId ?? unmatchedRef),
            fromNode: NodeId(matched?.fromNode ?? unmatchedRef),
            toNode: NodeId(matched?.toNode ?? unmatchedRef),
            direction: matched?.direction,
            resolveAsOf: matched?.asOf,
            lineLabel: lineLabel,
            fromLabel: fromLabel,
            toLabel: toLabel,
          ),
        ],
  );
}
