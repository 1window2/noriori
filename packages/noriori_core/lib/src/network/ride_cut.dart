import '../date/date_span.dart';
import '../date/period.dart';
import '../score/km_estimate.dart';
import '../ids.dart';
import '../records/derived.dart';
import '../records/piece_times.dart';
import '../records/record.dart';
import 'leg_line.dart';
import 'named_trains.dart';
import 'network.dart';
import 'network_data.dart';
import 'ride_interpreter.dart';
import 'route_resolver.dart';
import 'service_splitter.dart';

/// 구간 끄기를 하지 않은 이유.
enum CutBlock {
  /// 표시 역이 아닌 곳에서 끊어야 한다. 안내만 한다 (DESIGN §8.2).
  hiddenNode,

  /// 조각을 다시 펼치면 경로나 날짜가 달라진다. 기록을 건드리지 않는다.
  changesPath,

  /// 이 기록의 방향 열차가 서지 않는(한 방향 정차) 역에서 끊어야 한다. 그 역에서는 타고 내릴 수 없어 조각이 기록이 되지 않는다 (DESIGN §8 한 방향 정차).
  noStop,
}

sealed class CutOutcome {
  const CutOutcome();
}

/// 이 기록은 그 구간을 지나지 않는다.
final class CutMissed extends CutOutcome {
  const CutMissed();
}

final class CutBlocked extends CutOutcome {
  const CutBlocked(this.reason);

  final CutBlock reason;
}

/// [before]를 [after]로 바꾸면 끝난다. 남는 조각이 없으면 원래 기록의 삭제 표시 하나다.
final class CutDone extends CutOutcome {
  const CutDone(this.before, this.after, {this.moved = const []});

  final Ride before;
  final List<Ride> after;

  /// 만든 시각만 옮긴 이웃 조각. 조각 사이에 남은 시각이 없을 때만 있다([pieceTimes]). 한 변경에 함께 쓴다.
  final List<({Ride before, Ride after})> moved;
}

/// 펼친 경로의 한 칸. [at]은 기록 전체에서의 칸 번호다(같은 칸을 두 번 지나는 고리·올가미도 자리로 가른다).
/// [broken]은 풀지 못한 구간이다: 칸을 모르므로 구간 전체가 끊을 수 없는 한 덩어리다.
typedef _Hop = ({int at, int leg, String route, String line, String from, String to, String edge, bool off, bool broken});

typedef _Walked = ({List<_Hop> hops, List<Expansion> expansions});

/// 기록을 칸 줄로 펼친다. 펼칠 수 없으면 그 까닭이 둘째 값이다.
///
/// 일부 구간만 풀지 못한 기록(`partial`)은 그 구간을 통째로 한 덩어리로 두고 나머지를 끊는다. 고장 난 구간만 떼어 낼 수 있다.
(_Walked?, CutOutcome?) _walk(
  Ride ride,
  RideInterpreter interpreter, {
  required bool Function(ExpandedLeg leg, String edge) off,
}) {
  final expansions = interpreter.expansions(ride);
  final hops = <_Hop>[];
  for (final (index, expansion) in expansions.indexed) {
    if (!expansion.saved) {
      final leg = ride.legs[index];
      hops.add((
        at: hops.length,
        leg: index,
        route: leg.routeId.value,
        line: leg.lineId.value,
        from: leg.fromNode.value,
        to: leg.toNode.value,
        edge: '',
        off: false,
        broken: true,
      ));
      continue;
    }
    // 일부만 아는 이설 구간은 노드와 구간이 짝이 맞지 않아 자를 수 없다
    if (expansion.nodes.length != expansion.edges.length + 1) {
      return (null, const CutBlocked(CutBlock.changesPath));
    }
    final owner = {
      for (final leg in expansion.legs)
        for (final edge in leg.edges) edge: leg,
    };
    for (final (at, edge) in expansion.edges.indexed) {
      final leg = owner[edge]!;
      hops.add((
        at: hops.length,
        leg: index,
        route: leg.routeId,
        line: leg.lineId,
        from: expansion.nodes[at],
        to: expansion.nodes[at + 1],
        edge: edge,
        off: off(leg, edge),
        broken: false,
      ));
    }
  }
  if (hops.every((hop) => hop.broken)) return (null, const CutMissed());
  return ((hops: hops, expansions: expansions), null);
}

/// 기록에서 [offUnits]에 든 구간을 잘라 낸다 (ARCHITECTURE §3.4 `cutSection`).
///
/// 남는 조각의 맨 앞이 원래 ID를 갖고, 끈 구간은 삭제 표시 조각으로 남는다. 조각을 만드는 규칙은 기록 나누기([splitRide])와 같다(`_partition`).
/// [kin]은 만든 시각을 비켜야 할 기록이다([isCutKin]). 저장하는 쪽은 꼭 준다.
CutOutcome cutSection(
  Ride ride,
  Network network, {
  required Set<int> offUnits,
  required bool carryover,
  required String Function(String node) nameOf,
  required String Function() newId,
  required int now,
  List<Ride> kin = const [],
}) {
  final interpreter = RideInterpreter(network);
  final (walked, failed) = _walk(ride, interpreter, off: (leg, edge) {
    final unit = network.unitOf(leg.lineId, edge, carryover: carryover);
    return unit != null && offUnits.contains(unit.n);
  });
  if (walked == null) return failed!;
  final hops = walked.hops;
  if (!hops.any((h) => h.off)) return const CutMissed();
  if (hops.every((h) => h.off)) {
    return CutDone(ride, [ride.withMeta(updatedAt: now, deletedAt: now)]);
  }
  final runs = <List<_Hop>>[];
  for (final hop in hops) {
    if (runs.isEmpty || runs.last.first.off != hop.off) runs.add([]);
    runs.last.add(hop);
  }
  return _partition(
    ride,
    network,
    interpreter,
    walked,
    runs,
    deleted: [for (final run in runs) run.first.off],
    alightAtCuts: false,
    nameOf: nameOf,
    newId: newId,
    now: now,
    kin: kin,
  );
}

/// 기록 나누기의 후보 역 하나 (DESIGN §8.2 기록 나누기).
final class SplitStop {
  const SplitStop({
    required this.index,
    required this.node,
    required this.meters,
    required this.occurrence,
    this.onward,
    this.block,
    this.isLineBoundary = false,
    this.isTransfer = false,
    this.passes = false,
  });

  /// 펼친 경로에서 이 역 앞 칸의 수. [splitRide]의 `cutAt`에 넣는 값이다. 고리·여러 바퀴·올가미에서 같은 역도 자리마다 다르다.
  final int index;

  /// 이 역에 닿은 노드.
  final String node;

  /// 다음 구간이 같은 역의 다른 노드에서 떠나면 그 노드 (長崎 住吉). 끊는 자리는 하나다.
  final String? onward;

  /// 출발역에서 이 역까지의 거리(m).
  final int meters;

  /// 이 기록에서 이 역에 몇 번째로 닿았는가(출발역 포함, 1부터). 2 이상이면 같은 역을 다시 지난 자리다.
  final int occurrence;

  /// 여기서 끊을 수 없는 까닭. null이면 끊을 수 있다.
  final CutBlock? block;

  /// 앞뒤 칸의 그날 노선이 다르다.
  final bool isLineBoundary;

  /// 기록의 환승한 역이다.
  final bool isTransfer;

  /// 이 기록의 애칭 열차나 운행 계통이 서지 않고 지나는 역이다([ridePasses]). 나눌 수는 있다.
  final bool passes;

  bool get canCut => block == null;
}

/// 기록 나누기의 후보 역들. 펼칠 수 없는 기록이면 비어 있다.
final class SplitCandidates {
  const SplitCandidates({this.stops = const [], this.hiddenLineBoundaries = 0, this.meters = 0});

  /// 출발역과 도착역 사이의 표시 역. 신호장·분기점은 빠진다.
  final List<SplitStop> stops;

  /// 표시하지 않는 노드(분기점·신호장)라 후보에서 빠진 노선 경계의 수. 「노선 경계」 칩이 알린다.
  final int hiddenLineBoundaries;

  /// 기록 전체의 거리(m).
  final int meters;
}

/// 기록 [ride]의 애칭 열차나 운행 계통이 서지 않고 지나는 것이 확실한 역인가. 둘 다 없거나 정차역을 모르면 아무 역도 아니다. 환승한 역의 목록과
/// 기록 나누기가 지나는 역을 가려 보인다.
bool Function(String node) ridePasses(Network network, Ride ride) {
  final day = network.rideDate(ride.dateInput == null ? null : DateSpan.parse(ride.dateInput!));
  if (ride.namedTrainId case final train?) return NamedTrains.of(network).passingOf(train.value, ride.legs, date: day);
  final id = ride.serviceId == null ? null : network.resolveId(ride.serviceId!.value).id;
  final service = id == null ? null : network.data.services.where((item) => item.id == id).firstOrNull;
  final editions = service == null ? const <NetServiceEdition>[] : ServiceSplitter(network).possible(service, day);
  if (editions.isEmpty || editions.any((edition) => edition.stops == null)) return (_) => false;
  return (node) => !network.stationNodes(node).any((other) => editions.any((edition) => edition.halts(other)));
}

/// 기록을 나눌 수 있는 역 (ARCHITECTURE §3.4 `splitRide`). 끝 역과 표시하지 않는 노드는 빠진다.
SplitCandidates splittableStops(Ride ride, Network network) {
  final interpreter = RideInterpreter(network);
  final (walked, _) = _walk(ride, interpreter, off: (_, _) => false);
  if (walked == null) return const SplitCandidates();
  final hops = walked.hops;
  final expansions = walked.expansions;
  final transfers = {for (final node in ride.transferNodes) node.value};
  int metersOf(_Hop hop) => hop.broken ? 0 : network.metersOf([hop.edge], lineId: hop.line, date: expansions[hop.leg].date);
  final passes = ridePasses(network, ride);
  final seen = <String, int>{hops.first.from: 1};
  final stops = <SplitStop>[];
  var hidden = 0;
  var meters = 0;
  for (var p = 1; p < hops.length; p++) {
    final arrive = hops[p - 1];
    final depart = hops[p];
    meters += metersOf(arrive);
    final node = arrive.to;
    final onward = depart.from == node ? null : depart.from;
    final boundary = arrive.line != depart.line;
    // 날짜를 아는 기록은 그날 있던 역만 후보다. 오래전에 없어진 역(小田急 옛 南新宿)이 2026년 기록의 나눌 자리로
    // 나왔다(v1.0.4 시뮬레이터 시험 2026-12-21). 그날 없는 노선 경계는 숨은 노드처럼 센다. 날짜 모름은 그대로 다 보인다
    final absent = !presentOn(network, arrive.route, node, expansions[arrive.leg].date) &&
        !presentOn(network, depart.route, depart.from, expansions[depart.leg].date);
    if (absent || (!network.isShown(node) && (onward == null || !network.isShown(onward)))) {
      if (boundary) hidden++;
      continue;
    }
    final occurrence = (seen[node] ?? 0) + 1;
    seen[node] = occurrence;
    final refused = _refuses(network, arrive, node, expansions[arrive.leg].date, departing: false) ||
        _refuses(network, depart, depart.from, expansions[depart.leg].date, departing: true);
    stops.add(SplitStop(
      index: p,
      node: network.isShown(node) ? node : onward!,
      onward: network.isShown(node) ? onward : null,
      meters: meters,
      occurrence: occurrence,
      block: refused ? CutBlock.noStop : null,
      isLineBoundary: boundary,
      isTransfer: transfers.contains(node) || (onward != null && transfers.contains(onward)),
      passes: passes(node),
    ));
  }
  meters += metersOf(hops.last);
  return SplitCandidates(stops: stops, hiddenLineBoundaries: hidden, meters: meters);
}

/// 기록을 [cutAt]의 역들에서 나눈다 (ARCHITECTURE §3.4 `splitRide`, DESIGN §8.2 기록 나누기).
///
/// [cutAt]은 [SplitStop.index]다. 첫 조각이 원래 ID를 갖고 나머지는 [newId]를 차례로 받는다. [alightAtCuts]면 나눈 역에서
/// 내린 것으로 적는다(서지 않는 노드는 늘 통과다). 나누기 전 환승한 역이던 곳은 끄든 켜든 내린 역이다.
/// 조각을 다시 펼쳐 경로나 날짜가 달라지면 기록을 건드리지 않고 [CutBlocked]다. [kin]은 [cutSection]과 같다.
CutOutcome splitRide(
  Ride ride,
  Network network, {
  required Set<int> cutAt,
  required bool alightAtCuts,
  required String Function(String node) nameOf,
  required String Function() newId,
  required int now,
  List<Ride> kin = const [],
  String Function(String lineId)? lineNameOf,
}) {
  final interpreter = RideInterpreter(network);
  final (walked, failed) = _walk(ride, interpreter, off: (_, _) => false);
  if (walked == null) return failed!;
  final hops = walked.hops;
  final cuts = [for (final at in cutAt) if (at > 0 && at < hops.length) at]..sort();
  if (cuts.isEmpty) return const CutMissed();
  final runs = <List<_Hop>>[];
  var begin = 0;
  for (final cut in [...cuts, hops.length]) {
    runs.add(hops.sublist(begin, cut));
    begin = cut;
  }
  return _partition(
    ride,
    network,
    interpreter,
    walked,
    runs,
    deleted: List.filled(runs.length, false),
    alightAtCuts: alightAtCuts,
    nameOf: nameOf,
    lineNameOf: lineNameOf,
    newId: newId,
    now: now,
    kin: kin,
  );
}

/// 나눈 조각 하나의 미리 보기.
final class SplitPiece {
  const SplitPiece({required this.from, required this.to, required this.meters, required this.kmEstimated});

  final String from;
  final String to;

  /// 그 조각의 탑승 거리(m). 펼치지 못하면 null.
  final int? meters;
  final bool kmEstimated;
}

/// 기록 나누기의 미리 보기. 나눌 수 없으면 [block]이 까닭이고 [pieces]는 비어 있다.
final class SplitPreview {
  const SplitPreview({this.pieces = const [], this.addedAlighted = 0, this.dropsTrain = false, this.block});

  final List<SplitPiece> pieces;

  /// 나눈 역에서 내린 것으로 새로 적는 역의 수(원래 환승한 역은 세지 않는다).
  final int addedAlighted;

  /// 애칭 열차가 서지 않는 역에서 내린 것으로 나누어, 그 표시가 떨어지는 조각이 있다.
  final bool dropsTrain;
  final CutBlock? block;
}

/// [splitRide]를 저장하지 않고 돌려 조각마다 끝 역과 거리를 보인다. 화면이 끊는 역을 누를 때마다 부른다.
SplitPreview previewSplit(Ride ride, Network network, {required Set<int> cutAt, required bool alightAtCuts}) {
  var next = 0;
  final outcome = splitRide(
    ride,
    network,
    cutAt: cutAt,
    alightAtCuts: alightAtCuts,
    nameOf: (node) => node,
    newId: () => 'preview-${next++}',
    now: ride.updatedAt,
  );
  switch (outcome) {
    case CutBlocked(:final reason):
      return SplitPreview(block: reason);
    case CutMissed():
      return const SplitPreview();
    case CutDone(after: final pieces):
      final interpreter = RideInterpreter(network);
      final raw = ride.dateInput;
      final date = raw == null ? null : network.rideDate(DateSpan.parse(raw));
      final transfers = {for (final node in ride.transferNodes) node.value};
      var added = 0;
      for (final piece in pieces.take(pieces.length - 1)) {
        if (piece.toAlighted && !transfers.contains(piece.legs.last.toNode.value)) added++;
      }
      return SplitPreview(
        addedAlighted: added,
        dropsTrain: ride.namedTrainId != null && pieces.any((piece) => piece.namedTrainId == null),
        pieces: [
          for (final piece in pieces)
            () {
              final derived = interpreter.ride(piece);
              final first = piece.legs.first, last = piece.legs.last;
              return SplitPiece(
                from: first.fromNode.value,
                to: last.toNode.value,
                meters: derived.km10 == null ? null : derived.km10! * 100,
                kmEstimated: rideKmEstimated(
                  network,
                  fromLine: first.lineId.value,
                  from: first.fromNode.value,
                  toLine: last.lineId.value,
                  to: last.toNode.value,
                  date: date,
                ),
              );
            }(),
        ],
      );
  }
}

/// 칸 덩어리([runs])를 조각 기록으로 만든다. 구간 끄기와 기록 나누기가 함께 쓴다 (ARCHITECTURE §3.4).
///
/// - 맨 앞의 남는 조각이 원래 ID, 나머지는 새 ID다. 끈 조각([deleted])은 삭제 표시다.
/// - 가져온 원문(`import_raw`)은 버리고 출처(`import_source`)는 둔다. 원문은 나누기 전 한 줄이다.
/// - `created_at`은 같은 JST 날 안에서 경로 차례로 커지고 이미 있는 조각([kin])과 겹치지 않는다([pieceTimes]).
/// - 한 노선만 남는 조각은 운행 계통을 지운다. 두 노선 이상이면 둔다. 애칭 열차는 조각마다 그대로 둔다: 같은 열차로 탄 것이다.
///   다만 내린 것으로 적은 끊는 역에 그 열차가 서지 않으면 그 조각에서 뗀다([NamedTrains.carried]).
/// - 환승한 역은 그 역이 안쪽 역인 조각에만 남긴다. 끊는 역은 끝이 되므로 빼고, 대신 그 끝을 내린 것으로 적는다.
/// - 끊는 역은 [alightAtCuts]면 내린 역, 아니면 통과다. 그날 서지 않는 노드는 늘 통과다.
/// - 조각을 다시 펼쳐 칸과 날짜가 같아야 한다. 날짜가 맞던 구간은 조각에서도 맞아야 한다. 내린 끝 때문에 날짜가 달라지는 조각은 그 끝을 통과로 다시 해 본다.
CutOutcome _partition(
  Ride ride,
  Network network,
  RideInterpreter interpreter,
  _Walked walked,
  List<List<_Hop>> runs, {
  required List<bool> deleted,
  required bool alightAtCuts,
  required String Function(String node) nameOf,
  required String Function() newId,
  required int now,
  required List<Ride> kin,
  String Function(String lineId)? lineNameOf,
}) {
  final expansions = walked.expansions;
  final hops = walked.hops;
  final transfers = {for (final node in ride.transferNodes) node.value};
  final alight = <bool>[];
  final transferCut = <bool>[];
  // 나뉜 역에서 끊으면 그날 서는 자리를 끝으로 삼는다: 두 자리 사이의 0 km 칸을 그 자리가 끝이 되는 조각으로 옮긴다
  bool closed(_Hop hop, String node) =>
      network.isSplitCell(hop.edge) && expansions[hop.leg].date != null && !network.stopsOn(hop.route, node, expansions[hop.leg].date);
  for (var k = 1; k < runs.length; k++) {
    if (runs[k].length > 1 && closed(runs[k].first, runs[k].first.from)) runs[k - 1].add(runs[k].removeAt(0));
    if (runs[k - 1].length > 1 && closed(runs[k - 1].last, runs[k - 1].last.to)) runs[k].insert(0, runs[k - 1].removeLast());
  }
  for (var k = 1; k < runs.length; k++) {
    final arrive = runs[k - 1].last;
    final depart = runs[k].first;
    if (!network.isShown(arrive.to) && !network.isShown(depart.from)) return const CutBlocked(CutBlock.hiddenNode);
    // 끊는 역이 이 기록 방향 열차의 승하차를 받지 않으면(士幌線 黒石平 하행만·電力所前 상행만) 그 역을 끝으로 하는 조각은 탈 수 없는 기록이다
    if (_refuses(network, arrive, arrive.to, expansions[arrive.leg].date, departing: false) ||
        _refuses(network, depart, depart.from, expansions[depart.leg].date, departing: true)) {
      return const CutBlocked(CutBlock.noStop);
    }
    final transfer = transfers.contains(arrive.to) || transfers.contains(depart.from);
    transferCut.add(transfer);
    alight.add((alightAtCuts || transfer) && _alightable(network, arrive, depart, expansions[arrive.leg].date));
  }
  final before = interpreter.ride(ride);
  // 날짜가 맞아 기록의 날짜를 받치는 구간. 이런 구간이 든 조각만 날짜를 지켜야 한다
  final onDay = {for (final leg in before.legs) if (leg.resolved && !leg.demoted) leg.input};
  final n = runs.length;
  final times = pieceTimes(ride, n, kin: kin);
  // ID는 한 번만 받는다. 다시 만들어도 같은 조각은 같은 ID다
  var keptFirst = false;
  final ids = <RideId>[];
  for (final off in deleted) {
    ids.add(off || keptFirst ? RideId(newId()) : ride.rideId);
    keptFirst = keptFirst || !off;
  }
  // 내린 끝 때문에 날짜가 맞지 않는 조각은 그 끝을 통과로 바꿔 다시 만든다. 끝마다 한 번이면 충분하다
  for (var attempt = 0; attempt <= alight.length; attempt++) {
    final after = <Ride>[];
    final failed = <int>[];
    for (final (at, run) in runs.indexed) {
      final off = deleted[at];
      final legs = _legsOf(network, run, hops, ride, expansions, nameOf, lineNameOf);
      final inside = {
        for (var j = 0; j + 1 < run.length; j++) ...[run[j].to, run[j + 1].from],
      };
      final fromAlighted = at == 0 ? ride.fromAlighted : alight[at - 1];
      final toAlighted = at == n - 1 ? ride.toAlighted : alight[at];
      // 승하차로 적는 끝만 환승한 역에서 뺀다. 여러 바퀴를 돌아 끝 역을 안쪽에서 또 지나는 조각은 끝이 통과면 그 환승을 남긴다
      final alightedEnds = {if (fromAlighted) run.first.from, if (toAlighted) run.last.to};
      final piece = NamedTrains.of(network).carried(ride, ride.piece(
        id: ids[at],
        legs: legs,
        transferNodes: [
          for (final node in ride.transferNodes)
            if (inside.contains(node.value) && !alightedEnds.contains(node.value)) node,
        ],
        fromAlighted: fromAlighted,
        toAlighted: toAlighted,
        updatedAt: now,
        deletedAt: off ? now : null,
        createdAt: times.pieces[at],
        dropService: {for (final leg in legs) leg.lineId}.length < 2,
        dropImportRaw: true,
      ));
      final derived = interpreter.ride(piece);
      // 조각의 구간마다 원래 구간의 번호. 날짜가 맞던 구간이 조각에서 날짜 모름이 되면 기록의 날짜가 남아도 다른 기록이다
      final origins = [
        for (final (j, hop) in run.indexed)
          if (j == 0 || hop.leg != run[j - 1].leg || hop.route != run[j - 1].route) hop.leg,
      ];
      final slipped = derived.legs.any((leg) => leg.demoted && onDay.contains(origins[leg.input]));
      final same = (derived.status == ResolveStatus.ok || run.any((hop) => hop.broken)) &&
          !slipped &&
          _sameEdges(network, derived, run) &&
          (before.date == null || !run.any((hop) => onDay.contains(hop.leg)) || derived.date == before.date);
      if (!same) failed.add(at);
      after.add(piece);
    }
    if (failed.isEmpty) {
      return CutDone(ride, after, moved: [
        for (final row in kin)
          if (times.moved[row.rideId] case final to?) (before: row, after: row.madeAt(to)),
      ]);
    }
    var eased = false;
    for (final at in failed) {
      for (final k in [at - 1, at]) {
        if (k >= 0 && k < alight.length && alight[k] && !transferCut[k]) {
          alight[k] = false;
          eased = true;
        }
      }
    }
    if (!eased) return const CutBlocked(CutBlock.changesPath);
  }
  return const CutBlocked(CutBlock.changesPath);
}

/// [route]의 [node]가 [day]에 있던 표시 역인가. 정차하지 않는 역도 그날 행이 있으면 있다(지나기만 하는 끊는 자리다).
/// 날짜를 모르면 늘 있다. 정차 휴지(`inStopGap`)나 기간 밖의 역은 그날 없다.
bool presentOn(Network network, String route, String node, DateSpan? day) {
  if (!network.isShown(node)) return false;
  if (day == null) return true;
  return network.stops(route).any((stop) => stop.node == node && stateOfPeriod(day, stop.period).possible && !inStopGap(day, stop));
}

/// 끊는 역에서 내릴 수 있는가. 그날 그 계통이 서는 역이어야 한다(분기점·신호장·그날 서지 않는 역은 통과다).
/// 한 번에 기록의 경계 판정과 같은 정차 판정([Network.stopsOn])을 쓴다. 나누기는 어느 한쪽만 서도 끊는다(OR).
bool _alightable(Network network, _Hop arrive, _Hop depart, DateSpan? day) =>
    network.stopsOn(arrive.route, arrive.to, day) || network.stopsOn(depart.route, depart.from, day);

bool _sameEdges(Network network, RideDerived derived, List<_Hop> run) {
  final got = [for (final hit in derived.edges) hit.edge]..sort();
  final want = [for (final hop in run) if (!hop.broken) network.edges[hop.edge]!.n]..sort();
  if (got.length != want.length) return false;
  for (var i = 0; i < got.length; i++) {
    if (got[i] != want[i]) return false;
  }
  return true;
}

/// 조각의 legs. 원래 구간을 통째로 지나면 그대로 두고, 잘린 구간은 새 끝을 준다.
List<RideLeg> _legsOf(
  Network network,
  List<_Hop> run,
  List<_Hop> all,
  Ride ride,
  List<Expansion> expansions,
  String Function(String node) nameOf,
  String Function(String lineId)? lineNameOf,
) {
  final groups = <List<_Hop>>[];
  for (final hop in run) {
    if (groups.isEmpty || groups.last.first.leg != hop.leg || groups.last.first.route != hop.route) {
      groups.add([]);
    }
    groups.last.add(hop);
  }
  final legs = <RideLeg>[];
  final raw = ride.dateInput;
  final day = raw == null ? null : network.rideDate(DateSpan.parse(raw));
  for (final group in groups) {
    final index = group.first.leg;
    final leg = ride.legs[index];
    final whole = all.where((h) => h.leg == index).toList();
    final atStart = group.first.at == whole.first.at;
    final atEnd = group.last.at == whole.last.at;
    final from = atStart ? leg.fromNode.value : group.first.from;
    final to = atEnd ? leg.toNode.value : group.last.to;
    final sameRoute = group.first.route == leg.routeId.value;
    final direction = atStart && atEnd ? leg.direction : leg.direction ?? expansions[index].direction;
    // 다른 계통 조각은 그날 소속 노선(id)으로 적고 이름표는 그날 화면 노선이다 (DESIGN §6.1)
    final piece = sameRoute
        ? null
        : legLineOf(network, RouteResolver(network).record(group.first.route, from, to, date: day), group.first.route, day);
    legs.add(
      RideLeg(
        seq: legs.length,
        lineId: piece == null ? leg.lineId : LineId(piece.id),
        routeId: RouteId(group.first.route),
        fromNode: NodeId(from),
        toNode: NodeId(to),
        direction: direction,
        resolveAsOf: leg.resolveAsOf ??
            (atStart && atEnd || leg.resolveUnknown ? null : _keptAlignment(network, ride, group, from, to, direction)),
        resolveUnknown: leg.resolveUnknown,
        lineLabel: piece == null ? leg.lineLabel : (lineNameOf?.call(piece.shown) ?? leg.lineLabel),
        fromLabel: atStart ? leg.fromLabel : nameOf(from),
        toLabel: atEnd ? leg.toLabel : nameOf(to),
        // 표시용 계통은 같은 계통 조각에 그대로 남는다(계통이 구간 일부도 덮으므로). 다른 계통 조각은 고르지 않은 것이다
        shownServiceId: sameRoute ? leg.shownServiceId : null,
      ),
    );
  }
  return legs;
}

/// 잘린 조각이 이설 선형을 다시 물으면 원래 지난 선형의 날짜. 묻지 않으면 null이다.
///
/// 날짜 없는 기록은 경로의 칸이 모두 함께 있던 날로 선형이 하나로 정해진다. 그 날을 정한 칸을 잘라 내면
/// 옛·새 선형이 둘 다 남는다 (中央本線 上諏訪→勝川에서 みどり湖 쪽을 끄면 田立 옛·새 선형). 사용자가 고를 때와
/// 같게 그 선형의 날짜를 `resolve_as_of`로 적는다 (DESIGN §2.8 D).
String? _keptAlignment(Network network, Ride ride, List<_Hop> group, String from, String to, String? direction) {
  final resolver = RouteResolver(network);
  final raw = ride.dateInput;
  final date = raw == null ? null : DateSpan.parse(raw);
  final route = group.first.route;
  Expansion expand(String? asOf) => resolver.record(route, from, to,
      date: date, direction: direction, asOf: asOf == null ? null : DateSpan.parse(asOf), askDirection: true, stored: true);
  final plain = expand(null);
  if (plain.reason != ExpandReason.relocatedParallel) return null;
  final want = {for (final hop in group) hop.edge};
  for (final option in plain.options) {
    final got = expand(option.asOf);
    if (got.saved && got.edges.length == want.length && want.containsAll(got.edges)) return option.asOf;
  }
  return null;
}

/// 그 칸을 달리는 이 기록 방향 열차가 [node]에서 타거나(departing) 내리지 못하는가.
bool _refuses(Network network, _Hop hop, String node, DateSpan? day, {required bool departing}) {
  final row = network.stopDirectionOf(hop.route, node, day);
  if (row == null) return false;
  // 고리 계통은 마지막 역에서 첫 역으로 넘어가는 칸이 있어 순번의 크기로 방향을 가리지 않는다
  if (network.routes[hop.route]!.closed) {
    return row.refuses(RouteResolver(network).hopDirection(hop.route, hop.from, hop.edge, hop.to), departing: departing);
  }
  final stops = network.stops(hop.route);
  final a = stops.indexWhere((stop) => stop.node == hop.from);
  final b = stops.indexWhere((stop) => stop.node == hop.to);
  if (a < 0 || b < 0 || a == b) return false;
  return row.refuses(b > a ? seqUp : seqDown, departing: departing);
}
