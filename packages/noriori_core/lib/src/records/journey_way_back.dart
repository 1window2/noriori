import '../date/date_span.dart';
import '../network/journey_boundary.dart';
import '../network/journey_finder.dart';
import '../network/leg_marks.dart';
import '../network/named_trains.dart';
import '../network/network.dart';
import '../network/network_data.dart';
import '../network/ride_interpreter.dart';
import '../network/route_resolver.dart';
import '../network/service_course.dart';
import 'derived.dart';
import 'journey_pair.dart';
import 'record.dart';

// 여러 노선 한 번에 기록의 「왕복」 (DESIGN §6.1, 사용자 결정 2026-12-22).
//
// 돌아오는 길은 다시 찾지 않는다. 고른 경로를 뒤집은 것([mirrorJourney])이고, 저장된 기록과 같은 해석([RideInterpreter])으로 펼쳐
// 가는 길과 같은 칸·역·거리인지 견준다([wayBackMismatch]). 하나라도 다르면 왕복으로 저장하지 않는다.
//
// 애칭 열차로 탄 구간만 다르다 (DESIGN §2.13). 열차는 방향마다 다른 선로를 달릴 수 있어(しらさぎ는 내려갈 때 新垂井, 올라올 때 垂井를 지난다)
// 뒤집지 않고 그 열차의 돌아오는 경로를 다시 푼다. 그 방향 경로가 없으면 왕복할 수 없다.

/// 돌아오는 기록의 만든 시각은 가는 기록보다 이만큼(밀리초) 늦다. 같은 날 안에서 뒤에 서고, 옛 기록 채움의 창
/// (`fillWindowMs`)보다 넓어 두 길이 한 묶음으로 이어지지 않는다.
const wayBackGapMs = 1000;

/// 같은 길로 돌아올 수 없는 까닭.
enum WayBackBlock {
  /// 돌아오는 방향으로 열차가 다니지 않는 칸이 있다.
  oneWay,

  /// 돌아오는 방향으로는 내리거나 탈 수 없는 역이 있다.
  stopDirection,

  /// 그 밖에 가는 길과 똑같이 펼쳐지지 않는다.
  other,
}

/// 돌아오는 길. [block]이 있으면 왕복으로 저장할 수 없다.
final class WayBack {
  const WayBack({required this.journey, required this.alight, this.services = const [], this.trains = const [], this.block, this.node});

  final Journey journey;

  /// 경계마다의 「내려서 환승」. 같은 역의 값을 그대로 옮긴 것이다.
  final List<bool> alight;

  /// 구간마다의 표시용 운행 계통. 한 방향으로만 다니는 계통은 돌아오는 방향의 계통([returningService])으로 바꾸고, 돌아오는 구간을 덮지 않는 계통은 null이다.
  final List<String?> services;

  /// 구간마다의 애칭 열차. 하나도 없으면 비어 있다.
  final List<String?> trains;
  final WayBackBlock? block;

  /// [WayBackBlock.stopDirection]인 역.
  final String? node;

  bool get exact => block == null;
}

/// [journey]를 거꾸로 달리는 경로. 구간·칸·이음매·경유 쪼갬·끝에서 걷기를 뒤집고 고리의 도는 방향을 바꾼다.
Journey mirrorJourney(Journey journey) {
  final last = journey.legs.length - 1;
  return Journey(
    [
      for (final leg in journey.legs.reversed)
        JourneyLeg(
          lineId: leg.lineId,
          routeId: leg.routeId,
          from: leg.to,
          to: leg.from,
          meters: leg.meters,
          direction: switch (leg.direction) { seqUp => seqDown, seqDown => seqUp, final other => other },
          resolveAsOf: leg.resolveAsOf,
          resolveUnknown: leg.resolveUnknown,
        ),
    ],
    day: journey.day,
    dated: journey.dated,
    seams: journey.seams.reversed.toList(),
    detour: journey.detour,
    viaSplits: [
      for (final split in journey.viaSplits.reversed) ViaSplit(last - 1 - split.boundary, glue: split.glue, change: split.change, turned: split.turned),
    ],
    cost: journey.cost,
    edges: [for (final edges in journey.edges.reversed) edges.reversed.toList()],
    entry: journey.exit,
    exit: journey.entry,
  );
}

/// [journey]를 같은 길로 돌아올 수 있는지 보고 돌아오는 길을 만든다. [date]는 탑승일 원문(모르면 null), [alight]·[services]는
/// 가는 길의 경계·구간마다의 값이다. [trains]는 구간마다의 애칭 열차이고, 한 열차로 이어 탄 구간은 그 열차의 돌아오는 경로로 바꾼다.
WayBack planWayBack(
  Network network,
  Journey journey, {
  required String? date,
  required List<bool> alight,
  List<String?> services = const [],
  List<String?> trains = const [],
}) {
  final (:back, :kept, trains: homeTrains, :origins, :block, :node) = _returning(network, journey, date, alight, trains);
  if (block != null) return WayBack(journey: back, alight: kept, trains: homeTrains, block: block, node: node);
  // 방향에 따라 갈리는 판정은 선로 연결 없이 정해지는 통과 고정뿐이다. 나머지 고정은 두 방향이 같다
  final calls = [
    for (var i = 0; i + 1 < back.legs.length; i++)
      judgeBoundaryEarly(network, back.legs[i], back.legs[i + 1],
              day: back.day, dated: back.dated, seam: back.seamAt(i), via: back.viaAt(i), train: kept[i] ? null : _sharedTrain(homeTrains, i)) ??
          const BoundaryCall(BoundaryKind.unknown),
  ];
  final found = wayBackMismatch(network, _drafts(network, journey, alight, date, trains), _drafts(network, back, kept, date, homeTrains));
  if (found != null) return WayBack(journey: back, alight: kept, trains: homeTrains, block: found.block, node: found.node);
  for (final (i, call) in calls.indexed) {
    // 가는 길에 내린 역인데 돌아오는 열차는 서지 않는다
    if (call.kind == BoundaryKind.passed && kept[i]) {
      return WayBack(journey: back, alight: kept, trains: homeTrains, block: WayBackBlock.stopDirection, node: back.legs[i].to);
    }
  }
  final returning = <String, String?>{};
  String? homeward(String? service) => service == null ? null : returning.putIfAbsent(service, () => returningService(network, service, back.day));
  return WayBack(
    journey: back,
    alight: kept,
    trains: homeTrains,
    services: services.every((service) => service == null)
        ? const []
        : [
            for (final mark in legMarks(network, back, calls, alighted: kept, picks: [
              for (final i in origins) i != null && i < services.length ? homeward(services[i]) : null,
            ]))
              mark.source == LegMarkSource.picked ? mark.serviceId : null,
          ],
  );
}

String? _sharedTrain(List<String?> trains, int boundary) {
  if (boundary + 1 >= trains.length) return null;
  return trains[boundary] == trains[boundary + 1] ? trains[boundary] : null;
}

/// 돌아오는 길의 뼈대. 열차로 탄 토막은 그 열차의 돌아오는 경로이고 나머지는 뒤집은 것이다. [origins]는 돌아오는 구간마다 뒤집은 가는 구간의
/// 번호다(열차가 다른 선로로 돌아오는 구간은 null).
({Journey back, List<bool> kept, List<String?> trains, List<int?> origins, WayBackBlock? block, String? node}) _returning(
    Network network, Journey journey, String? date, List<bool> alight, List<String?> trains) {
  final mirrored = mirrorJourney(journey);
  final count = journey.legs.length;
  final flags = alight.reversed.toList();
  final names = [for (var i = count - 1; i >= 0; i--) i < trains.length ? trains[i] : null];
  final origins = <int?>[for (var i = count - 1; i >= 0; i--) i];
  if (names.every((train) => train == null)) {
    return (back: mirrored, kept: flags, trains: const [], origins: origins, block: null, node: null);
  }
  final day = date == null ? null : DateSpan.parse(date);
  final legs = <JourneyLeg>[];
  final edges = <List<String>>[];
  final from = <int?>[];
  final homeTrains = <String?>[];
  final kept = <bool>[];
  final seams = <SeamInfo?>[];
  final splits = <ViaSplit>[];
  void add(JourneyLeg leg, List<String> cells, String? train, int? origin) {
    legs.add(leg);
    edges.add(cells);
    homeTrains.add(train);
    from.add(origin);
  }

  for (var lo = 0; lo < count;) {
    final train = names[lo];
    var hi = lo;
    while (train != null && hi + 1 < count && names[hi + 1] == train && !flags[hi]) {
      hi++;
    }
    if (lo > 0) {
      // 토막 사이의 경계는 뒤집은 값 그대로다
      kept.add(flags[lo - 1]);
      seams.add(mirrored.seamAt(lo - 1));
      if (mirrored.viaAt(lo - 1) case final split?) splits.add(ViaSplit(legs.length - 1, glue: split.glue, change: split.change, turned: split.turned));
    }
    TrainWay? way;
    if (train != null) {
      final start = mirrored.legs[lo].from;
      final end = mirrored.legs[hi].to;
      final answer = NamedTrains.of(network).resolve(train, start, end, date: day);
      final gone = [for (var i = lo; i <= hi; i++) if (i < mirrored.edges.length) ...mirrored.edges[i]];
      final same = answer.ways.where((way) => _same(way.edges, gone)).firstOrNull;
      // 간 선로로 돌아오는 경로가 있으면 뒤집은 그대로 둔다. 없으면 기본 경로, 그것도 없으면 간 선로를 가장 많이 지나는 경로다
      if (same == null) way = answer.initial ?? _closest(network, answer.ways, gone.toSet());
      if (same == null && way == null) {
        final block = switch (answer.block) {
          TrainBlock.wrongWay => WayBackBlock.oneWay,
          TrainBlock.noBoarding || TrainBlock.noAlighting => WayBackBlock.stopDirection,
          _ => WayBackBlock.other,
        };
        final node = switch (answer.block) { TrainBlock.noBoarding => start, TrainBlock.noAlighting => end, _ => null };
        return (back: mirrored, kept: flags, trains: names, origins: origins, block: block, node: node);
      }
    }
    if (way == null) {
      for (var i = lo; i <= hi; i++) {
        if (i > lo) {
          kept.add(flags[i - 1]);
          seams.add(mirrored.seamAt(i - 1));
          if (mirrored.viaAt(i - 1) case final split?) splits.add(ViaSplit(legs.length - 1, glue: split.glue, change: split.change, turned: split.turned));
        }
        add(mirrored.legs[i], i < mirrored.edges.length ? mirrored.edges[i] : const [], train, origins[i]);
      }
    } else {
      final resolver = RouteResolver(network);
      for (final (k, leg) in way.journeyLegs(network, day: network.rideDate(day)).indexed) {
        if (k > 0) {
          kept.add(false);
          seams.add(null);
        }
        final cells = resolver.recordLeg(leg, date: network.rideDate(day)).edges;
        add(leg, cells, train, null);
      }
    }
    lo = hi + 1;
  }
  return (
    back: Journey(
      legs,
      day: mirrored.day,
      dated: mirrored.dated,
      seams: seams.every((seam) => seam == null) ? const [] : seams,
      detour: mirrored.detour,
      viaSplits: splits,
      cost: mirrored.cost,
      edges: edges,
      entry: mirrored.entry,
      exit: mirrored.exit,
    ),
    kept: kept,
    trains: homeTrains,
    origins: from,
    block: null,
    node: null,
  );
}

/// 간 칸 [gone]을 가장 길게 다시 지나는 길. 같으면 앞의 것이다.
TrainWay? _closest(Network network, List<TrainWay> ways, Set<String> gone) {
  int shared(TrainWay way) => way.edges.fold(0, (sum, edge) => gone.contains(edge) ? sum + network.edges[edge]!.meters : sum);
  TrainWay? best;
  for (final way in ways) {
    if (best == null || shared(way) > shared(best)) best = way;
  }
  return best;
}

/// 돌아오는 기록 [back]이 가는 기록 [out]과 같은 길을 거꾸로 지나는지 본다. 같으면 null, 다르면 까닭이다.
///
/// 저장된 기록과 같은 해석으로 두 쪽을 펼친다: 칸과 역이 정확히 거꾸로이고, 상태·날짜·거리·역마다의 승하차가 같아야 한다.
/// 같은 애칭 열차로 탄 두 기록은 선로가 달라도 된다. 대신 돌아오는 기록이 그 열차의 경로여야 하고 두 끝이 같은 역이어야 한다([_sameTrain]).
({WayBackBlock block, String? node})? wayBackMismatch(Network network, List<Ride> out, List<Ride> back) {
  const other = (block: WayBackBlock.other, node: null);
  if (out.length != back.length) return other;
  final interpreter = RideInterpreter(network);
  var differs = false;
  for (final (i, home) in back.indexed) {
    final away = out[out.length - 1 - i];
    final paths = interpreter.expansions(away);
    final returns = interpreter.expansions(home);
    // 방향 때문에 막힌 까닭이 있으면 그것을 먼저 알린다
    for (final (j, path) in returns.indexed) {
      if (path.reason == ExpandReason.oneWay) return (block: WayBackBlock.oneWay, node: null);
      if (path.reason == ExpandReason.stopDirection) {
        return (block: WayBackBlock.stopDirection, node: _refusedEnd(network, home.legs[j], home.dateInput));
      }
    }
    if (_sameTrain(network, interpreter, away, home)) continue;
    differs = differs || paths.length != returns.length || !_sameRide(interpreter, away, home);
    if (differs) continue;
    for (final (j, path) in returns.indexed) {
      final gone = paths[paths.length - 1 - j];
      differs = differs ||
          path.status != gone.status ||
          !_same(path.edges, gone.edges.reversed.toList()) ||
          !_same(path.nodes, gone.nodes.reversed.toList());
    }
  }
  return differs ? other : null;
}

/// 두 기록을 같은 애칭 열차로 탔고 돌아오는 기록이 그 열차의 경로인가. 두 기록 모두 끝까지 풀리고 날짜와 두 끝의 역·승하차가 맞아야 한다.
/// 그날 다녔는지는 보지 않는다([NamedTrains.onPath]): 가는 길을 그 날짜로 적을 수 있으면 돌아오는 길도 그렇다.
bool _sameTrain(Network network, RideInterpreter interpreter, Ride away, Ride home) {
  final train = away.namedTrainId;
  if (train == null || home.namedTrainId != train) return false;
  final a = interpreter.ride(away);
  final b = interpreter.ride(home);
  return a.status == ResolveStatus.ok &&
      b.status == ResolveStatus.ok &&
      a.date == b.date &&
      !interpreter.unridable(away) &&
      !interpreter.unridable(home) &&
      network.sameStation(away.legs.first.fromNode.value, home.legs.last.toNode.value) &&
      network.sameStation(away.legs.last.toNode.value, home.legs.first.fromNode.value) &&
      away.fromAlighted == home.toAlighted &&
      away.toAlighted == home.fromAlighted &&
      NamedTrains.of(network).onPath(train.value, home.legs,
              date: home.dateInput == null ? null : DateSpan.parse(home.dateInput!), fromAlighted: home.fromAlighted, toAlighted: home.toAlighted) ==
          null;
}

/// 해석한 값이 방향 말고는 같은가. 완주율·거리·지도 점이 모두 이 값에서 나온다.
bool _sameRide(RideInterpreter interpreter, Ride away, Ride home) {
  final a = interpreter.ride(away);
  final b = interpreter.ride(home);
  if (a.status == ResolveStatus.invalid || a.status == ResolveStatus.unknownRef || a.status == ResolveStatus.error) return false;
  // 풀지 못한 구간이 섞인 기록은 그 구간의 길을 견줄 수 없다
  if (a.legs.any((leg) => !leg.resolved) || b.legs.any((leg) => !leg.resolved)) return false;
  Set<Object> edges(RideDerived ride) => {for (final hit in ride.edges) (hit.edge, hit.unitOn, hit.unitOff)};
  Set<Object> nodes(RideDerived ride) => {for (final hit in ride.nodes) (hit.node.value, hit.role)};
  List<Object> legs(RideDerived ride) => [for (final leg in ride.legs) (leg.lineId.value, leg.routeId.value, leg.km10, leg.shownLineId?.value)];
  return a.status == b.status &&
      a.date == b.date &&
      a.km10 == b.km10 &&
      a.effectiveLo == b.effectiveLo &&
      a.effectiveHi == b.effectiveHi &&
      a.pendingMeters == b.pendingMeters &&
      a.edges.length == b.edges.length &&
      edges(a).containsAll(edges(b)) &&
      nodes(a).length == nodes(b).length &&
      nodes(a).containsAll(nodes(b)) &&
      _same(legs(b), legs(a).reversed.toList()) &&
      away.fromAlighted == home.toAlighted &&
      away.toAlighted == home.fromAlighted &&
      interpreter.unridable(away) == interpreter.unridable(home);
}

bool _same(List<Object> a, List<Object> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// 구간의 두 끝 가운데 그 방향 열차가 태우거나 내려 주지 않는 역.
String? _refusedEnd(Network network, RideLeg leg, String? date) {
  final day = network.rideDate(date == null ? null : DateSpan.parse(date));
  final route = leg.routeId.value;
  final from = leg.fromNode.value;
  final to = leg.toNode.value;
  final a = network.seqAt(route, from, day);
  final b = network.seqAt(route, to, day);
  final direction = leg.direction ?? (a == null || b == null || a < b ? seqUp : seqDown);
  bool refuses(String node, {required bool departing}) =>
      network.stopDirectionOf(route, node, day)?.refuses(direction, departing: departing) ?? false;
  if (refuses(from, departing: true)) return from;
  return refuses(to, departing: false) ? to : null;
}

/// 저장할 기록과 같은 모양의 판정용 기록들.
List<Ride> _drafts(Network network, Journey journey, List<bool> alight, String? date, List<String?> trains) => [
      for (final part in journeyParts(journey.legs, alight, viaSplits: journey.viaSplits, trains: trains, hops: serviceHopsOf(network, journey))) part.draft(dateInput: date),
    ];
