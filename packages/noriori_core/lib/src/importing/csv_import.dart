import '../date/date_span.dart';
import '../date/period.dart';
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

  /// 수동 선택 화면이 먼저 보일 계통들 (DESIGN §10.2). 노선명이 가리키는 계통과 두 역 가운데 하나라도 서는 계통을 한 줄로 세운다.
  /// 맞는 근거(노선명이 가리킴, 서는 역 수 0~2, 파일의 회사가 맡았음)의 합이 큰 계통이 먼저이고, 같으면 서는 역 수, 회사, 이름이 꼭 맞는가 차례다.
  /// 노선명만 맞는 계통을 늘 앞에 두면 같은 이름의 다른 회사 노선(「JR東日本,中央線,東京,高尾」의 오사카 메트로 中央線: 역 0·회사 다름)이
  /// 고른 역에 서고 그 회사가 맡은 계통(JR 中央本線: 이름은 「中央本線」)보다 앞에 왔다(iOS 시뮬레이터 v2 재검증 2026-12-16).
  /// 이름도 역도 맞는 것이 없으면 빈 목록이고 화면은 검색으로 고르게 한다.
  List<String> routeCandidates(CsvRide row) {
    final groups = network.data.nodeGroups;
    // 같은 역 묶음의 다른 노드에 서는 계통도 그 역의 계통이다 (DESIGN §2.8 B)
    Set<String> routesNamed(String name) => {
          for (final key in importStationKeys(name))
            for (final node in names.nodes[key] ?? const <String>{})
              for (final member in [
                node,
                if (groups[node] case final String group)
                  for (final MapEntry(:key, :value) in groups.entries)
                    if (value == group) key,
              ])
                ...network.routesAt(member),
        }.where(network.routes.containsKey).toSet();
    final from = routesNamed(row.from);
    final to = routesNamed(row.to);
    final operators = _operatorIds(row.company);
    // 같은 이름의 다른 회사 노선(「中央線」: JR 中央本線·오사카 메트로 中央線)은 두 역이 서는 계통, 회사가 맡은 계통 차례로 올린다
    int stations(String id) => (from.contains(id) ? 1 : 0) + (to.contains(id) ? 1 : 0);
    int company(String id) => operators.isNotEmpty && (_lineOperators[network.routes[id]!.lineId] ?? const {}).any(operators.contains) ? 1 : 0;
    // 노선명이 가리키는 차례: 이름이 꼭 맞는 계통 0, 같은 노선의 다른 계통 1, 노선명이 가리키지 않는 계통 2
    const unnamed = 2;
    final tier = <String, int>{for (final (id, rank) in _routesOf(row.line).reversed) id: rank};
    for (final id in from.union(to)) {
      tier.putIfAbsent(id, () => unnamed);
    }
    int score(String id) => (tier[id]! < unnamed ? 1 : 0) + stations(id) + company(id);
    int compare(String a, String b) {
      for (final order in [score(b) - score(a), stations(b) - stations(a), company(b) - company(a), tier[a]! - tier[b]!]) {
        if (order != 0) return order;
      }
      return _order(a, b);
    }

    return tier.keys.toList()..sort(compare);
  }

  /// 계통의 노선을 맡은 적이 있는 회사들 (노선 ID → 회사 ID)
  late final Map<String, Set<String>> _lineOperators = () {
    final out = <String, Set<String>>{};
    for (final attr in network.data.attrs) {
      (out[attr.lineId] ??= {}).add(attr.operatorId);
    }
    return out;
  }();

  /// 사용자가 고른 계통과 두 역으로 맞춘다 (수동 선택). 순환 방향과 이설 선로는 [match]처럼 파일의 거리로 고른다.
  /// 그 계통에서 두 역 사이를 갈 수 없으면 [MissReason.path]다.
  RowResult manual(CsvRide row, {required String routeId, required String from, required String to}) {
    if (!network.routes.containsKey(routeId) || from == to && !network.routes[routeId]!.closed) {
      return const RowMissed(MissReason.path);
    }
    _Way? best;
    for (final way in _ways(routeId, from, to, row, 0, loose: false)) {
      if (best == null || _Way.compare(way, best) < 0) best = way;
    }
    return best?.match ?? const RowMissed(MissReason.path);
  }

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
    // Dart의 %는 음수를 돌려주지 않는다
    final ahead = (to.meters - from.meters) % (round == 0 ? 1 : round);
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
    return [
      for (final id in exact.toList()..sort(_order)) (id, 0),
      for (final id in others.toList()..sort(_order)) (id, exact.isEmpty ? 0 : 1),
    ];
  }

  /// 계통의 차례: 본선이 먼저이고 같으면 ID 순이다(정렬 비교).
  int _order(String a, String b) {
    final main = _rank(a).compareTo(_rank(b));
    return main != 0 ? main : a.compareTo(b);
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
      final day = undated ? null : network.rideDate(date);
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

  /// 파일의 회사명이 가리키는 회사 ID들. 모르는 회사명은 빈 집합이다.
  Set<String> _operatorIds(String company) => _companies[company] ??= {
        for (final key in importStationKeys(company)) ...?names.operators[key],
        // 노리츠부시의 폐선 회사명 「旧国鉄・JR各社」
        if (company.contains('国鉄'))
          for (final MapEntry(:key, :value) in names.operators.entries)
            if (key.contains('国有鉄道') || key.startsWith('jr')) ...value,
      };

  /// 그 구간을 그 회사가 맡았는가. 날짜를 모르면 그 노선에서 맡은 적이 있는지 본다. 모르는 회사명은 가리지 않는다.
  int _companyGap(String company, List<String> edges, String lineId, DateSpan? date) {
    final ids = _operatorIds(company);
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

/// 확인 화면의 구역 (DESIGN §10.2). 새 기록 가운데 이미 있는 기록과 같은 것은 중복 후보,
/// 맞추지 못한 행(직접 고른 행 포함)은 못 맞춘 행이다.
enum ImportGroup { fresh, duplicate, missed, existing, deleted }

/// 중복을 견주는 열쇠: 탄 노선(정렬·중복 제거), 첫 구간의 출발 역, 마지막 구간의 도착 역, 날짜 원문.
/// 역은 묶음 단위(같은 역의 다른 노드는 같다, DESIGN §2.8 B)이고 방향을 가린다 (DESIGN §10.2).
final class RideKey {
  const RideKey({required this.lines, required this.from, required this.to, required this.date});

  final List<String> lines;
  final String from;
  final String to;
  final String? date;

  @override
  bool operator ==(Object other) =>
      other is RideKey && other.from == from && other.to == to && other.date == date && other.lines.join('\n') == lines.join('\n');

  @override
  int get hashCode => Object.hash(lines.join('\n'), from, to, date);

  @override
  String toString() => 'RideKey(${lines.join('+')}, $from→$to, $date)';
}

String _stationKey(Network network, String node) {
  final group = network.data.nodeGroups[node];
  return group == null ? 'n:$node' : 'g:$group';
}

RideKey _key(Network network, Iterable<String> lines, String from, String to, String? date) => RideKey(
      lines: lines.toSet().toList()..sort(),
      from: _stationKey(network, from),
      to: _stationKey(network, to),
      date: date,
    );

/// 저장된 기록의 열쇠. 구간이 없거나 못 맞춘 채 들어간 기록, 또는 redirect로 단일 현재 ID로 옮길 수 없는
/// (분리·묘비·순환) 기록은 견줄 수 없어 null이다.
RideKey? rideKeyOf(Ride ride, Network network) {
  final legs = ride.legs;
  if (legs.isEmpty ||
      legs.any((leg) => leg.lineId.value == unmatchedRef || leg.fromNode.value == unmatchedRef || leg.toNode.value == unmatchedRef)) {
    return null;
  }
  final lines = <String>[];
  for (final leg in legs) {
    final resolved = network.resolveId(leg.lineId.value);
    if (!resolved.usable) return null;
    lines.add(resolved.id);
  }
  final from = network.resolveId(legs.first.fromNode.value);
  final to = network.resolveId(legs.last.toNode.value);
  if (!from.usable || !to.usable) return null;
  return _key(network, lines, from.id, to.id, ride.dateInput);
}

/// 맞춘 행의 열쇠. 나눠 펼친 행은 구간들로 본다.
RideKey rideKeyOfMatch(RowMatched matched, String? dateInput, Network network) => matched.legs.isEmpty
    ? _key(network, [matched.lineId], matched.fromNode, matched.toNode, dateInput)
    : _key(network, [for (final leg in matched.legs) leg.lineId.value], matched.legs.first.fromNode.value,
        matched.legs.last.toNode.value, dateInput);

/// 이미 있는(지우지 않은) 기록 하나. 확인 화면이 중복 후보 옆에 보이는 값만 둔다.
final class ExistingRide {
  const ExistingRide({
    required this.rideId,
    required this.key,
    this.dateInput,
    this.lineLabel = '',
    this.fromLabel = '',
    this.toLabel = '',
    this.importSource,
  });

  final RideId rideId;
  final RideKey key;
  final String? dateInput;
  final String lineLabel;
  final String fromLabel;
  final String toLabel;
  final String? importSource;

  /// 지운 기록과 견줄 수 없는 기록은 null이다.
  static ExistingRide? of(Ride ride, Network network) {
    if (ride.isDeleted) return null;
    final key = rideKeyOf(ride, network);
    if (key == null) return null;
    return ExistingRide(
      rideId: ride.rideId,
      key: key,
      dateInput: ride.dateInput,
      lineLabel: {for (final leg in ride.legs) leg.lineLabel}.join('・'),
      fromLabel: ride.legs.first.fromLabel,
      toLabel: ride.legs.last.toLabel,
      importSource: ride.importSource,
    );
  }
}

/// 열쇠로 이미 있는 기록을 찾는 표.
final class DuplicateIndex {
  DuplicateIndex(this.network, Iterable<ExistingRide> rides) {
    for (final ride in rides) {
      (_byKey[ride.key] ??= []).add(ride);
    }
  }

  final Network network;
  final Map<RideKey, List<ExistingRide>> _byKey = {};

  /// [except]의 ID는 빼고 찾는다. 같은 파일의 같은 행(순번 2 이상)에서 들어온 기록은 서로 중복이 아니다 (DESIGN §10.2).
  List<ExistingRide> find(RideKey key, {Set<String> except = const {}}) => [
        for (final ride in _byKey[key] ?? const <ExistingRide>[])
          if (!except.contains(ride.rideId.value)) ride,
      ];

  /// 맞춘 행과 같은 기록.
  List<ExistingRide> of(ImportRow row, {Set<String> except = const {}}) {
    final result = row.result;
    if (result is! RowMatched) return const [];
    return find(rideKeyOfMatch(result, row.row.dateInput, network), except: except);
  }
}

/// 가져올 파일의 행 하나와 그 결과.
final class ImportRow {
  const ImportRow({
    required this.row,
    required this.result,
    required this.rideId,
    required this.state,
    this.undated = false,
    this.duplicates = const [],
    this.manual = false,
  });

  final CsvRide row;
  final RowResult result;
  final RideId rideId;
  final ImportState state;

  /// 열쇠(노선, 출발, 도착, 날짜)가 같은 이미 있는 기록. 새 행에만 찾는다 (DESIGN §10.2).
  final List<ExistingRide> duplicates;

  /// 사용자가 수동 선택 화면에서 직접 맞췄다.
  final bool manual;

  /// 확인 화면의 구역. 직접 맞춘 행은 맞춘 뒤에도 못 맞춘 행 구역에 그대로 둔다(자리가 움직이지 않게).
  ImportGroup get group => switch (state) {
        ImportState.existing => ImportGroup.existing,
        ImportState.deleted => ImportGroup.deleted,
        ImportState.fresh when manual || result is RowMissed => ImportGroup.missed,
        ImportState.fresh when duplicates.isNotEmpty => ImportGroup.duplicate,
        ImportState.fresh => ImportGroup.fresh,
      };

  ImportRow copyWith({RowResult? result, bool? undated, List<ExistingRide>? duplicates, bool? manual}) => ImportRow(
        row: row,
        result: result ?? this.result,
        rideId: rideId,
        state: state,
        undated: undated ?? this.undated,
        duplicates: duplicates ?? this.duplicates,
        manual: manual ?? this.manual,
      );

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

  /// 구역에 든 행의 번호. 파일의 차례다.
  List<int> indexesOf(ImportGroup group) => [
        for (final (index, row) in rows.indexed)
          if (row.group == group) index,
      ];

  /// [indexes] 행의 거리 합계. 못 맞춘 행은 0이다.
  int metersOf(Iterable<int> indexes) => indexes.fold(0, (sum, index) {
        final result = rows[index].result;
        return result is RowMatched ? sum + result.meters : sum;
      });

  /// 행 하나를 바꾼 계획. 직접 맞춘 행을 되돌릴 때 처음 계획의 행을 넣는다.
  ImportPlan withRow(int index, ImportRow row) =>
      ImportPlan(rows: [...rows]..[index] = row, broken: broken);

  /// 사용자가 수동 선택 화면에서 맞춘 행. 날짜 모름 여부와 중복 후보를 다시 본다.
  ImportPlan withManual(
    int index,
    RowMatched matched, {
    required DuplicateIndex existing,
    required RideInterpreter interpreter,
  }) {
    final row = rows[index];
    final next = row.copyWith(result: matched, manual: true);
    return withRow(
      index,
      next.copyWith(
        undated: _undated(row.row, matched, interpreter),
        duplicates: row.state == ImportState.fresh ? existing.of(next, except: _siblings(rows)[_contentKey(row.row)]!) : const [],
      ),
    );
  }
}

/// 확인 화면에서 고른 행 (DESIGN §10.2). 처음에는 새 기록과 못 맞춘 행이 켜지고 중복 후보와 지운 기록은 꺼진다.
/// 있던 기록은 고를 수 없다.
final class ImportSelection {
  const ImportSelection(this.picked);

  factory ImportSelection.defaults(ImportPlan plan) => ImportSelection({
        for (final (index, row) in plan.rows.indexed)
          if (defaultOn(row.group)) index,
      });

  final Set<int> picked;

  static bool selectable(ImportGroup group) => group != ImportGroup.existing;

  static bool defaultOn(ImportGroup group) => group == ImportGroup.fresh || group == ImportGroup.missed;

  bool has(int index) => picked.contains(index);

  ImportSelection toggle(ImportPlan plan, int index) {
    if (!selectable(plan.rows[index].group)) return this;
    return ImportSelection(picked.contains(index) ? ({...picked}..remove(index)) : {...picked, index});
  }

  ImportSelection setGroup(ImportPlan plan, ImportGroup group, bool on) {
    if (!selectable(group)) return this;
    final indexes = plan.indexesOf(group);
    return ImportSelection(on ? {...picked, ...indexes} : ({...picked}..removeAll(indexes)));
  }

  /// 구역의 체크 상태. 모두 켜졌으면 true, 모두 꺼졌으면 false, 섞였으면 null이다.
  bool? groupState(ImportPlan plan, ImportGroup group) {
    final indexes = plan.indexesOf(group);
    final on = indexes.where(picked.contains).length;
    if (on == 0) return false;
    return on == indexes.length ? true : null;
  }

  /// 고른 행 가운데 [group]에 든 것.
  List<int> pickedIn(ImportPlan plan, ImportGroup group) => [
        for (final index in plan.indexesOf(group))
          if (picked.contains(index)) index,
      ];
}

/// 같은 파일 안에서 같은 행으로 보는 재료(정규화한 5열). [csvRideKey]의 순번 앞부분이다.
String _contentKey(CsvRide row) => [row.company, row.line, row.from, row.to, row.dateInput].join('\n');

/// 같은 내용의 행들이 받은 ID. 같은 파일의 같은 행(순번 2 이상)은 서로 중복으로 보지 않는다 (DESIGN §10.2).
Map<String, Set<String>> _siblings(List<ImportRow> rows) {
  final ids = <String, Set<String>>{};
  for (final row in rows) {
    (ids[_contentKey(row.row)] ??= {}).add(row.rideId.value);
  }
  return ids;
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
///
/// [existing]은 지우지 않은 기록의 열쇠다. 새 행 가운데 열쇠가 같은 기록이 있는 행은 중복 후보가 된다 (DESIGN §10.2).
ImportPlan planImport(
  CsvFile file,
  CsvMatcher matcher,
  Map<String, bool> known, {
  required String Function(String key) idOf,
  List<ExistingRide> existing = const [],
}) {
  final seen = <String, int>{};
  final rows = <ImportRow>[];
  final interpreter = RideInterpreter(matcher.network);
  for (final row in file.rides) {
    final key = _contentKey(row);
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
  if (existing.isEmpty) return ImportPlan(rows: rows, broken: file.broken);
  final index = DuplicateIndex(matcher.network, existing);
  final siblings = _siblings(rows);
  return ImportPlan(
    rows: [
      for (final row in rows)
        row.state == ImportState.fresh
            ? row.copyWith(duplicates: index.of(row, except: siblings[_contentKey(row.row)]!))
            : row,
    ],
    broken: file.broken,
  );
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

/// 저장할 기록. 끝은 승하차가 아니라 통과다 (DESIGN §10.2). [alighted]이면 양 끝만 승하차로 둔다:
/// 운행 계통으로 펼친 구간 사이의 경계는 그대로 통과다 (DESIGN §2.8 M).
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
  bool alighted = false,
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
    fromAlighted: alighted,
    toAlighted: alighted,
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
