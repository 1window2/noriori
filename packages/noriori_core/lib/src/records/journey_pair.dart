import '../date/date_span.dart';
import '../ids.dart';
import '../network/journey_boundary.dart';
import '../network/journey_finder.dart';
import '../network/named_trains.dart';
import '../network/network.dart';
import '../network/ride_interpreter.dart';
import 'record.dart';

/// 한 번에 기록에서 기록 하나가 될 구간 묶음 (DESIGN §6.1).
final class JourneyPart {
  const JourneyPart({
    required this.legs,
    required this.first,
    required this.last,
    required this.transferNodes,
    required this.fromAlighted,
    required this.toAlighted,
    this.services = const [],
    this.namedTrainId,
  });

  /// 이 기록의 구간. 같은 법적 노선을 이어 탄 계통이거나 한 애칭 열차로 노선을 이어 탔으면 둘 이상이다.
  final List<JourneyLeg> legs;

  /// 이 기록이 차지하는 원래 경로의 구간 번호(처음과 끝, 둘 다 든다). 경유에서 쪼갠 구간을 붙였으면([ViaSplit.glue]) [legs]의 수보다 넓다.
  /// 같은 역을 두 번 지나는 경로가 있어 역 이름으로는 자리를 찾을 수 없다.
  final int first;
  final int last;

  /// [legs]와 짝인 표시용 운행 계통(`RideLeg.shownServiceId`). 고르지 않았으면 null이고, 고른 것이 없는 경로면 비어 있다.
  final List<String?> services;

  /// 구간 [index]의 표시용 운행 계통.
  String? serviceAt(int index) => index < services.length ? services[index] : null;

  /// 이 기록을 탄 애칭 열차. 없으면 null이다.
  final String? namedTrainId;

  /// 묶음 안 경계에서 내려서 환승한 역.
  final List<String> transferNodes;
  final bool fromAlighted;
  final bool toAlighted;

  /// 저장할 기록과 같은 모양의 판정용 기록. 이름표와 판 이름은 비어 있어 저장하지 않는다. [createdAt]은 날짜 없는 기록의 이름 날에 쓰인다.
  Ride draft({required String? dateInput, int createdAt = 0}) => Ride(
        rideId: const RideId('draft'),
        datasetVersion: '',
        createdAt: createdAt,
        updatedAt: createdAt,
        deviceId: '',
        dateInput: dateInput,
        fromAlighted: fromAlighted,
        toAlighted: toAlighted,
        transferNodes: [for (final node in transferNodes) NodeId(node)],
        namedTrainId: namedTrainId == null ? null : NamedTrainId(namedTrainId!),
        legs: [
          for (final (seq, leg) in legs.indexed)
            RideLeg(
              seq: seq,
              lineId: LineId(leg.lineId),
              routeId: RouteId(leg.routeId),
              fromNode: NodeId(leg.from),
              toNode: NodeId(leg.to),
              direction: leg.direction,
              lineLabel: '',
              fromLabel: '',
              toLabel: '',
            ),
        ],
      );
}

/// 경로의 구간을 기록으로 나눈다. 이어진(같은 노드에서 맞닿은) 같은 노선 구간은 한 기록의 여러 구간으로 합치고,
/// 그 사이 경계가 「내려서 환승」이면 그 역을 환승한 역으로 넣는다. 노선이 바뀌는 경계는 앞 기록의 도착·뒤 기록의 출발
/// 승하차 짝이다. 맨 처음과 맨 끝은 승하차다.
///
/// [alight]는 경계마다의 「내려서 환승」이고 길이는 구간 수 − 1이다.
///
/// [viaSplits]는 경유에서 같은 계통을 쪼갠 경계([Journey.viaSplits])다. 그 경계의 「내림」이 꺼졌고 붙일 수 있으면
/// ([ViaSplit.glue]) 두 구간을 한 구간으로 붙인다. 붙일 수 없으면(되짚기·고리 긴 쪽) 두 구간 그대로 환승한 역 없이 둔다
/// (DESIGN §6.1).
///
/// [services]는 구간마다 사용자가 고른 표시용 운행 계통이다(DESIGN §6.1). 기록의 구간으로 그대로 옮기고, 붙인
/// 두 구간은 둘이 같을 때만 남긴다.
///
/// [hops]는 경계마다 운행 계통이 두 역에 걸쳐 넘어간 자리([serviceHopsOf])다. 거기서 내렸으면 열차가 서는 쪽 끝만 승하차로 적는다: 서지 않는 역에서
/// 내리거나 탔다고 남기지 않는다.
///
/// [trains]는 구간마다 사용자가 고른 애칭 열차다(DESIGN §2.13). 열차가 있으면 노선이 아니라 열차가 기록의 단위다.
/// - 두 구간의 열차가 같고 그 경계에서 내리지 않았으면 노선이 달라도 한 기록이다.
/// - 열차가 다르거나(한쪽만 있는 것도 다르다) 내렸으면 같은 노선이어도 다른 기록이다.
/// - 둘 다 없으면 위의 규칙 그대로다.
List<JourneyPart> journeyParts(
  List<JourneyLeg> legs,
  List<bool> alight, {
  List<ViaSplit> viaSplits = const [],
  List<String?> services = const [],
  List<String?> trains = const [],
  List<ServiceHop?> hops = const [],
}) =>
    _partsOf(legs, alight,
        viaSplits: viaSplits, services: services, trains: trains, hops: hops, spans: [for (var i = 0; i < legs.length; i++) (first: i, last: i)]);

/// [journeyParts]의 본체. [spans]는 구간마다의 원래 구간 번호다(붙인 구간은 범위).
List<JourneyPart> _partsOf(
  List<JourneyLeg> legs,
  List<bool> alight, {
  required List<ViaSplit> viaSplits,
  required List<String?> services,
  required List<String?> trains,
  required List<ServiceHop?> hops,
  required List<({int first, int last})> spans,
}) {
  if (alight.length != (legs.isEmpty ? 0 : legs.length - 1)) {
    throw ArgumentError.value(alight.length, 'alight', '경계 수와 다르다');
  }
  String? serviceOf(int i) => i < services.length ? services[i] : null;
  String? trainOf(int i) => i < trains.length ? trains[i] : null;
  ServiceHop? hopOf(int b) => b < hops.length ? hops[b] : null;
  bool glues(ViaSplit split) => split.glue && !alight[split.boundary] && trainOf(split.boundary) == trainOf(split.boundary + 1);
  if (viaSplits.any(glues)) {
    final glued = <JourneyLeg>[];
    final gluedServices = <String?>[];
    final gluedTrains = <String?>[];
    final kept = <bool>[];
    final keptHops = <ServiceHop?>[];
    final keptSpans = <({int first, int last})>[];
    for (var i = 0; i < legs.length; i++) {
      final split = i == 0 ? null : _splitAt(viaSplits, i - 1);
      if (split != null && glues(split)) {
        final before = glued.removeLast();
        glued.add(JourneyLeg(
          lineId: before.lineId,
          routeId: before.routeId,
          from: before.from,
          to: legs[i].to,
          meters: before.meters + legs[i].meters,
          direction: before.direction,
          resolveAsOf: before.resolveAsOf ?? legs[i].resolveAsOf,
          resolveUnknown: before.resolveUnknown || legs[i].resolveUnknown,
        ));
        keptSpans.add((first: keptSpans.removeLast().first, last: spans[i].last));
        final held = gluedServices.removeLast();
        gluedServices.add(held == serviceOf(i) ? held : null);
        continue;
      }
      if (i > 0) {
        kept.add(alight[i - 1]);
        keptHops.add(hopOf(i - 1));
      }
      glued.add(legs[i]);
      keptSpans.add(spans[i]);
      gluedServices.add(serviceOf(i));
      gluedTrains.add(trainOf(i));
    }
    return _partsOf(glued, kept,
        viaSplits: const [], services: gluedServices.any((s) => s != null) ? gluedServices : const [], trains: gluedTrains, hops: keptHops, spans: keptSpans);
  }
  final parts = <JourneyPart>[];
  var start = 0;
  var from = true;
  var transfers = <String>[];
  for (var i = 1; i <= legs.length; i++) {
    final train = trainOf(i - 1);
    final merge = i < legs.length &&
        trainOf(i) == train &&
        (train == null ? legs[i].lineId == legs[i - 1].lineId && legs[i].from == legs[i - 1].to : !alight[i - 1]);
    if (merge) {
      if (alight[i - 1]) transfers.add(legs[i - 1].to);
      continue;
    }
    final last = i == legs.length;
    final off = last || alight[i - 1];
    final hop = last ? null : hopOf(i - 1);
    parts.add(JourneyPart(
      legs: legs.sublist(start, i),
      first: spans[start].first,
      last: spans[i - 1].last,
      transferNodes: transfers,
      fromAlighted: from,
      toAlighted: off && (hop?.haltsBefore ?? true),
      services: services.isEmpty ? const [] : [for (var k = start; k < i; k++) serviceOf(k)],
      namedTrainId: train,
    ));
    start = i;
    from = off && (hop?.haltsAfter ?? true);
    transfers = <String>[];
  }
  return parts;
}

/// 구간마다의 열차 [trains] 가운데 저장할 기록이 지킬 수 있는 것([NamedTrains.keeps]). 지킬 수 없는 기록의 구간은 null이다.
/// 뗀 것이 없으면 [trains] 그대로다. [alight]·[services]는 [journeyParts]와 같고 [date]는 기록에 적을 탑승일이다.
List<String?> keptTrains(
  Network network,
  Journey journey,
  List<bool> alight, {
  List<String?> services = const [],
  required List<String?> trains,
  required String? date,
}) {
  if (trains.every((train) => train == null)) return trains;
  final named = NamedTrains.of(network);
  final day = date == null ? null : DateSpan.parse(date);
  final out = [...trains];
  var dropped = false;
  for (final part in journeyParts(journey.legs, alight,
      viaSplits: journey.viaSplits,
      services: services.any((s) => s != null) ? services : const [],
      trains: trains,
      hops: serviceHopsOf(network, journey))) {
    final train = part.namedTrainId;
    if (train == null) continue;
    final why = named.keeps(train, rideLegsOf(part.legs), date: day, fromAlighted: part.fromAlighted, toAlighted: part.toAlighted);
    if (why == null || why == TrainRelease.unknownTrain) continue;
    out.fillRange(part.first, part.last + 1, null);
    dropped = true;
  }
  return dropped ? out : trains;
}

ViaSplit? _splitAt(List<ViaSplit> splits, int boundary) {
  for (final split in splits) {
    if (split.boundary == boundary) return split;
  }
  return null;
}

/// 기록 수정에서 끝의 승하차를 바꾼 기록의 이웃 (DESIGN §6.1). 같은 한 번에 기록 묶음에서 살아 있고,
/// 바꾼 끝 노드와 역 묶음이 같은 반대쪽 끝을 가진 기록이 정확히 하나면 그것이다. 없거나 둘 이상(나누기 조각 등)이면 null이다.
///
/// [toEnd]면 도착 끝을 바꿨고 이웃은 그 역에서 출발한 기록이다. [groupOf]는 노드의 역 묶음(이 판의 ID로 옮겨 읽은 값)이다.
Ride? journeyNeighbor(Ride after, Iterable<Ride> siblings, {required bool toEnd, required String Function(String node) groupOf}) {
  final journey = after.journeyId;
  if (journey == null || after.legs.isEmpty) return null;
  final end = groupOf(toEnd ? after.legs.last.toNode.value : after.legs.first.fromNode.value);
  final found = [
    for (final ride in siblings)
      if (ride.journeyId == journey &&
          ride.rideId != after.rideId &&
          !ride.isDeleted &&
          ride.legs.isNotEmpty &&
          groupOf(toEnd ? ride.legs.first.fromNode.value : ride.legs.last.toNode.value) == end)
        ride,
  ];
  return found.length == 1 ? found.single : null;
}

/// 기록 수정에서 끝의 승하차를 바꿨을 때 함께 바꿀 이웃 기록들 (DESIGN §6.1). [before]→[after]에서 바뀐 끝마다
/// [journeyNeighbor]로 이웃을 찾아, 도착 끝을 바꿨으면 이웃의 출발 끝을, 출발 끝을 바꿨으면 이웃의 도착 끝을 같은 값으로 둔다.
///
/// 같은 이웃이 두 끝 모두에 걸리면(두 기록 묶음의 처음과 끝이 같은 역) 두 변경을 모아 그 이웃 하나로 만든다.
/// 바꾼 끝에 이웃의 애칭 열차가 서지 않으면 이웃에서 열차를 뗀다([NamedTrains.carried]). 돌려주는 짝은 (고치기 전, 고친 뒤)이고 고친 뒤의 `updated_at`은 [now]다.
List<(Ride, Ride)> journeyNeighborEdits(
  Ride before,
  Ride after,
  Iterable<Ride> siblings, {
  required String Function(String node) groupOf,
  required int now,
  Network? network,
}) {
  final found = <String, ({Ride ride, bool? from, bool? to})>{};
  void add(bool toEnd) {
    final neighbor = journeyNeighbor(after, siblings, toEnd: toEnd, groupOf: groupOf);
    if (neighbor == null) return;
    final old = found[neighbor.rideId] ?? (ride: neighbor, from: null, to: null);
    found[neighbor.rideId] = toEnd
        ? (ride: old.ride, from: after.toAlighted, to: old.to)
        : (ride: old.ride, from: old.from, to: after.fromAlighted);
  }

  if (after.toAlighted != before.toAlighted) add(true);
  if (after.fromAlighted != before.fromAlighted) add(false);
  Ride settled(Ride old, Ride changed) => network == null ? changed : NamedTrains.of(network).carried(old, changed);
  return [
    for (final (:ride, :from, :to) in found.values)
      (
        ride,
        settled(ride, ride.piece(
          id: ride.rideId,
          legs: ride.legs,
          transferNodes: ride.transferNodes,
          fromAlighted: from ?? ride.fromAlighted,
          toAlighted: to ?? ride.toAlighted,
          updatedAt: now,
          deletedAt: ride.deletedAt,
        )),
      ),
  ];
}

/// 경로 구간마다 이름을 고를 날. 저장 뒤 기록 목록이 쓰는 날(기록의 유효 범위 끝 `effective_hi`)과 같게 한다:
/// 날짜가 있으면 그날(범위면 노선·정차가 끝난 날까지로 줄인 끝), 날짜 모름이면 [createdAt]의 날을 노선·정차가 끝난 날로
/// 줄인 날이다(폐선은 마지막 영업 때 이름). 그래서 요약 이름 = 저장 뒤 목록 이름이다 (DESIGN §6.1).
/// 구간은 기본 경계(모두 내려서 환승)로 묶은 기록 단위로 본다.
List<String?> journeyNameDays(Network network, Journey journey, {required int createdAt}) {
  if (journey.legs.isEmpty) return const [];
  final date = journey.dated ? journey.day?.raw : null;
  final interpreter = RideInterpreter(network);
  final out = <String?>[];
  for (final part in journeyParts(journey.legs, List.filled(journey.legs.length - 1, true), viaSplits: journey.viaSplits)) {
    final ride = part.draft(dateInput: date, createdAt: createdAt);
    final derived = interpreter.ride(ride);
    final day = derived.effectiveHi ?? (journey.dated ? journey.day?.hi : null);
    out.addAll(List.filled(part.legs.length, day));
  }
  return out;
}
