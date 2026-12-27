import '../date/date_span.dart';
import '../records/record.dart';
import 'journey_finder.dart';
import 'named_trains.dart';
import 'network.dart';
import 'network_data.dart';
import 'route_resolver.dart';

// 열차로 기록 화면의 역 목록 (DESIGN §2.13). 판의 경로들을 갈래로 묶고, 한 갈래의 상·하행을 한 줄 목록으로 겹친다.

/// 갈래의 역 한 줄.
final class TrainRow {
  const TrainRow({required this.node, required this.ahead, required this.back, required this.meters});

  final String node;

  /// 위에서 아래로 갈 때 이 역에 서는 방식들. 비면 그 방향의 열차가 서지 않는다.
  final Set<TrainStopUse> ahead;

  /// 아래에서 위로 갈 때의 것.
  final Set<TrainStopUse> back;

  /// 맨 위 역에서의 거리. 경로마다 달라 하나로 말할 수 없으면 null이다(상·하행 선로가 갈리는 しらさぎ의 大垣 다음).
  final int? meters;

  Set<TrainStopUse> uses({required bool down}) => down ? ahead : back;
  bool boards({required bool down}) => uses(down: down).any((use) => use.boards);
  bool alights({required bool down}) => uses(down: down).any((use) => use.alights);

  TrainRow get _flipped => TrainRow(node: node, ahead: back, back: ahead, meters: meters);
}

/// 갈래 하나: 두 끝이 같거나 한쪽이 다른 쪽에 드는 경로들.
final class TrainBranch {
  const TrainBranch._(this._network, this._tracks, this.rows);

  final Network _network;
  final List<({NetTrainPath path, TrainTrack track})> _tracks;
  final List<TrainRow> rows;

  List<NetTrainPath> get paths => [for (final item in _tracks) item.path];

  /// 이 갈래의 경로들. [NamedTrains.resolve]의 `among`에 준다.
  Set<NetTrainPath> get among => paths.toSet();

  /// 위에서 아래로, 아래에서 위로 다니는가.
  bool get goesDown => rows.any((row) => row.ahead.isNotEmpty);
  bool get goesUp => rows.any((row) => row.back.isNotEmpty);

  /// 역 [node]의 줄 번호. 노드가 같은 줄이 먼저이고 없으면 같은 역 묶음의 줄이다. 없으면 null이다.
  int? rowOf(String node) {
    final at = rows.indexWhere((row) => row.node == node);
    if (at >= 0) return at;
    final near = rows.indexWhere((row) => _network.sameStation(row.node, node));
    return near < 0 ? null : near;
  }

  /// 줄 [a]와 [b] 사이를 달리는 칸. 두 역에 모두 서는 경로의 것이고, 그런 경로가 없으면 비어 있다.
  List<String> between(int a, int b) {
    for (final (path: _, :track) in _tracks) {
      final x = _haltAt(track, rows[a].node), y = _haltAt(track, rows[b].node);
      if (x == null || y == null) continue;
      return x.cell < y.cell ? track.edges.sublist(x.cell, y.cell) : track.edges.sublist(y.cell, x.cell);
    }
    return const [];
  }

  /// 줄 [from]에서 [to]까지 길 [way]로 갈 때 서는 줄(두 끝도 든다). 상·하행의 정차역이 다르거나 湖西線과 米原으로 갈리면 그 길의 역만이다.
  Set<int> stopsOn(TrainWay way, int from, int to) {
    final track = _tracks.where((item) => way.paths.contains(item.path)).firstOrNull?.track;
    final a = track == null ? null : _haltAt(track, rows[from].node), b = track == null ? null : _haltAt(track, rows[to].node);
    if (track == null || a == null || b == null) return {from, to};
    final lo = a.cell < b.cell ? a.cell : b.cell, hi = a.cell < b.cell ? b.cell : a.cell;
    return {
      from,
      to,
      for (final halt in track.halts)
        if (halt.cell > lo && halt.cell < hi) ?rowOf(halt.node),
    };
  }

  /// 줄 [from]에서 [to]까지 길 [way]로 갈 때 달리는 줄 사이(`rows[g]`–`rows[g + 1]`의 g). 두 줄이 모두 그 길 위에 있는 사이만이다: 湖西線으로 가면
  /// 米原 쪽 역 사이는 달리지 않는다.
  Set<int> ridden(TrainWay way, int from, int to) {
    final on = {
      for (final edge in way.edges)
        if (_network.edges[edge] case final at?) ...[_network.groupOf(at.from), _network.groupOf(at.to)],
    };
    final lo = from < to ? from : to, hi = from < to ? to : from;
    return {
      for (var g = lo; g < hi; g++)
        if (on.contains(_network.groupOf(rows[g].node)) && on.contains(_network.groupOf(rows[g + 1].node))) g,
    };
  }

  TrainHalt? _haltAt(TrainTrack track, String node) => track.halts.where((halt) => _network.sameStation(halt.node, node)).firstOrNull;

  /// 끝에서 끝까지. 위에서 아래로 다니면 그쪽이 먼저다.
  ({int from, int to})? get whole {
    for (final down in [true, false]) {
      final order = [for (var i = 0; i < rows.length; i++) down ? i : rows.length - 1 - i];
      final from = order.where((i) => rows[i].boards(down: down)).firstOrNull;
      final to = order.reversed.where((i) => rows[i].alights(down: down)).firstOrNull;
      if (from != null && to != null && from != to && (from < to) == down) return (from: from, to: to);
    }
    return null;
  }
}

/// 판 [edition]의 갈래들. 판의 차례다. 두 끝이 같은 경로(상·하행, 湖西線 경유와 米原 경유)와, 두 끝이 모두 다른 경로 안에 드는 경로는 한 갈래다.
/// 끝이 다른 경로(踊り子의 伊豆急下田과 修善寺)는 저마다 갈래다. [also]는 그날일 수 있는 다른 판이다([NamedTrains.editionsOn]): 연도만 아는 날짜면 그해에
/// 다닌 모든 경로와 정차역을 함께 보인다.
List<TrainBranch> trainBranches(NamedTrains trains, NetTrainEdition edition, {DateSpan? date, List<NetTrainEdition> also = const []}) {
  final network = trains.network;
  final laid = [
    for (final one in [edition, ...also])
      for (final path in one.paths)
        if (trains.trackOf(one, path, date: date) case final track? when track.halts.length > 1) (path: path, track: track),
  ];
  Set<String> stations(TrainTrack track) => {for (final halt in track.halts) network.groupOf(halt.node)};
  bool holds(TrainTrack a, TrainTrack b) {
    final here = stations(a);
    return here.contains(network.groupOf(b.halts.first.node)) && here.contains(network.groupOf(b.halts.last.node));
  }

  final groups = <List<({NetTrainPath path, TrainTrack track})>>[];
  for (final item in laid) {
    bool joins(List<({NetTrainPath path, TrainTrack track})> group) =>
        group.any((other) => holds(other.track, item.track) || holds(item.track, other.track));
    final near = groups.where(joins).toList();
    if (near.isEmpty) {
      groups.add([item]);
      continue;
    }
    near.first.add(item);
    for (final other in near.skip(1)) {
      near.first.addAll(other);
      groups.remove(other);
    }
  }
  return [
    for (final group in groups)
      TrainBranch._(network, [for (final item in laid) if (group.contains(item)) item], _merged(network, group)),
  ];
}

List<TrainRow> _merged(Network network, List<({NetTrainPath path, TrainTrack track})> group) {
  // 가장 많이 서는 경로를 바탕으로 두고 나머지의 역을 끼워 넣는다
  final base = group.reduce((a, b) => b.track.halts.length > a.track.halts.length ? b : a);
  final rows = <({String node, Set<TrainStopUse> ahead, Set<TrainStopUse> back, Set<int> at, int spot})>[];
  var flippedLead = false;
  final lead = group.where((item) => item.path.isDefault).firstOrNull ?? group.first;
  for (final item in [base, for (final other in group) if (!identical(other, base)) other]) {
    final halts = item.track.halts;
    int find(String node, int from) {
      for (var i = from; i < rows.length; i++) {
        if (network.sameStation(rows[i].node, node)) return i;
      }
      return -1;
    }

    final first = find(halts.first.node, 0), last = find(halts.last.node, 0);
    final known = [for (final halt in halts) if (find(halt.node, 0) case final at when at >= 0) at];
    final flipped = first >= 0 && last >= 0 ? first > last : known.length > 1 && known.first > known.last;
    if (identical(item, lead)) flippedLead = flipped;
    final passed = [0];
    for (final edge in item.track.edges) {
      passed.add(passed.last + (network.edges[edge]?.meters ?? 0));
    }
    final order = flipped ? halts.reversed.toList() : halts;
    int along(TrainHalt halt) => flipped ? passed.last - passed[halt.cell] : passed[halt.cell];
    // 거리는 바탕의 맨 위 역에서 잰다. 이미 있는 역 가운데 처음 만나는 것의 거리를 이어받는다: 이 경로가 가운데서 시작하거나 다른 역에서 시작해
    // 도중에 만나도(名古屋와 大阪에서 떠나는 しなの) 한 기준이다
    var origin = -along(order.first);
    for (final halt in order) {
      final met = find(halt.node, 0);
      if (met < 0 || rows[met].at.length != 1) continue;
      origin = rows[met].at.single - along(halt);
      break;
    }
    var at = -1;
    for (final (k, halt) in order.indexed) {
      var here = find(halt.node, at + 1);
      if (here < 0) {
        here = at + 1;
        var spot = k == 0 ? 0 : along(halt);
        if (at >= 0) {
          final past = along(order[k - 1]);
          spot = rows[at].spot + along(halt) - past;
          // 다음에 다시 만나는 역까지 길이가 같으면 같은 선로이므로 거리 차례로 끼운다. 다르면(湖西線과 米原) 한 길의 역을 모두 적고 다음 길을 적는다
          for (final later in order.skip(k + 1)) {
            final meet = find(later.node, at + 1);
            if (meet < 0) continue;
            if (rows[meet].spot - rows[at].spot == along(later) - past) {
              while (here < meet && rows[here].spot < spot) {
                here++;
              }
            }
            break;
          }
        }
        rows.insert(here, (node: halt.node, ahead: {}, back: {}, at: {}, spot: spot));
      }
      final row = rows[here];
      row.at.add(origin + along(halt));
      (flipped ? row.back : row.ahead).add(halt.use);
      if (!item.path.forward) (flipped ? row.ahead : row.back).add(halt.use.reversed);
      at = here;
    }
  }
  final meters = _climbing([for (final row in rows) row.at.length == 1 ? row.at.single : null]);
  final out = [
    for (final (i, row) in rows.indexed) TrainRow(node: row.node, ahead: row.ahead, back: row.back, meters: meters[i]),
  ];
  if (!flippedLead) return out;
  // 기본 경로가 다니는 쪽이 위에서 아래다
  final total = out.last.meters;
  return [
    for (final row in out.reversed)
      TrainRow(node: row.node, ahead: row._flipped.ahead, back: row._flipped.back, meters: total == null || row.meters == null ? null : total - row.meters!),
  ];
}

/// 줄마다의 거리 [meters]를 맨 위 줄에서 잰 값으로 맞추고, 아래로 갈수록 줄지 않는 것만 남긴다. 선로가 갈리는 경로(湖西線과 米原)는 한 길의 역을
/// 모두 적고 다음 길을 적으므로, 앞뒤 줄과 차례가 어긋나는 거리는 하나로 말할 수 없어 비운다.
List<int?> _climbing(List<int?> meters) {
  final top = meters.firstOrNull ?? 0;
  bool crossed(int i) {
    final own = meters[i]!;
    for (final (k, other) in meters.indexed) {
      if (other != null && (k < i ? other > own : other < own)) return true;
    }
    return false;
  }

  return [for (final (i, own) in meters.indexed) own == null || crossed(i) ? null : own - top];
}

/// 경로의 구간 묶음 하나를 통째로 달리는 열차: 구간 [from]부터 [to]까지(둘 다 든다)의 칸이 열차의 길과 똑같다.
typedef TrainRun = ({String trainId, int from, int to});

/// 여정 [journey]의 구간들을 달리는 열차 (한 번에 기록의 구간 줄). 이어진 구간 묶음마다 그 두 끝을 잇는 열차의 길과 칸이 똑같은 것만이다.
/// 한 열차가 여러 묶음에 맞으면 가장 긴 것들만 남긴다.
List<TrainRun> trainRuns(NamedTrains trains, Journey journey) {
  final network = trains.network;
  final legs = journey.legs;
  final day = journey.dated ? journey.day : null;
  final resolver = RouteResolver(network);
  final edges = [
    for (final (i, leg) in legs.indexed)
      i < journey.edges.length && journey.edges[i].isNotEmpty
          ? journey.edges[i]
          : resolver.recordLeg(leg, date: day).edges,
  ];
  final found = <TrainRun>[];
  for (var length = legs.length; length > 0; length--) {
    for (var from = 0; from + length <= legs.length; from++) {
      final to = from + length - 1;
      final want = {for (var i = from; i <= to; i++) ...edges[i]};
      if (want.isEmpty) continue;
      for (final answer in trains.trainsBetween(legs[from].from, legs[to].to, date: day)) {
        final id = answer.train!.id;
        if (found.any((run) => run.trainId == id && run.from <= from && run.to >= to)) continue;
        if (answer.ways.any((way) => way.edges.length == want.length && want.containsAll(way.edges))) {
          found.add((trainId: id, from: from, to: to));
        }
      }
    }
  }
  return found;
}

/// 여정이 한 노선에서 달린 거리와, 그 가운데 본선이 아닌 공식 계통(梅田貨物線)에서 달린 거리.
typedef LineShare = ({String lineId, int meters, List<({String routeId, int meters})> branches});

/// 여정 [journey]가 달린 노선마다의 거리. 노선도 지선도 처음 달린 차례로 한 번씩만이라, 수가 요약의 「노선 n」이다: 같은 노선을 떠났다가 다시 타거나
/// (室蘭本線–千歳線–函館本線) 지선을 지나도 줄이 늘지 않는다.
List<LineShare> lineShares(Network network, Journey journey) {
  final lines = <String, int>{};
  final branches = <String, Map<String, int>>{};
  for (final leg in journey.legs) {
    lines[leg.lineId] = (lines[leg.lineId] ?? 0) + leg.meters;
    if (network.routes[leg.routeId]?.role == 'main') continue;
    final own = branches[leg.lineId] ??= {};
    own[leg.routeId] = (own[leg.routeId] ?? 0) + leg.meters;
  }
  return [
    for (final MapEntry(key: line, value: meters) in lines.entries)
      (
        lineId: line,
        meters: meters,
        branches: [for (final MapEntry(key: route, value: meters) in (branches[line] ?? const <String, int>{}).entries) (routeId: route, meters: meters)],
      ),
  ];
}

/// 단락선으로 지나 타지 않은 선로 하나.
typedef MissedTrack = ({String lineId, int meters});

/// 역을 거치지 않고 두 노선을 잇는 짧은 선로로 지났으면, 그 역까지 가지 않아 남는 선로들 (名阪特急의 中川短絡線: 大阪線 0.6 km와 名古屋線 0.6 km).
/// 앞 구간의 노선과 뒤 구간의 노선이 모두 그 자리에서 같은 역으로 이어질 때만이다.
List<MissedTrack> missedAtShortcuts(Network network, List<RideLeg> legs, DateSpan? date) {
  final day = network.rideDate(date);
  final resolver = RouteResolver(network);
  List<String> edgesOf(RideLeg leg) =>
      resolver.record(leg.routeId.value, leg.fromNode.value, leg.toNode.value, date: day, direction: leg.direction).edges;
  // [route]를 [node]에서 탄 칸 [ridden]의 반대쪽으로 가서 처음 서는 역
  ({String node, int meters})? onward(String route, String node, Set<String> ridden) {
    var at = node;
    var meters = 0;
    final passed = {...ridden};
    while (true) {
      final next = [
        for (final hop in network.hops(route))
          if ((hop.a == at || hop.b == at) && !passed.contains(hop.edge) && network.edgeUsable(route, hop.edge, day).ridable) hop,
      ];
      if (next.length != 1) return null;
      final hop = next.single;
      passed.add(hop.edge);
      at = hop.a == at ? hop.b : hop.a;
      meters += network.edges[hop.edge]?.meters ?? 0;
      if (network.stopsOn(route, at, day)) return (node: at, meters: meters);
    }
  }

  final out = <MissedTrack>[];
  for (var i = 1; i + 1 < legs.length; i++) {
    final before = legs[i - 1], leg = legs[i], after = legs[i + 1];
    final a = network.resolveId(leg.fromNode.value).id, b = network.resolveId(leg.toNode.value).id;
    if (network.stopsOn(before.routeId.value, a, day) || network.stopsOn(after.routeId.value, b, day)) continue;
    final here = onward(before.routeId.value, a, edgesOf(before).toSet());
    final there = onward(after.routeId.value, b, edgesOf(after).toSet());
    if (here == null || there == null || !network.sameStation(here.node, there.node)) continue;
    out
      ..add((lineId: before.lineId.value, meters: here.meters))
      ..add((lineId: after.lineId.value, meters: there.meters));
  }
  return out;
}
