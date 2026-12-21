import '../network/journey_finder.dart';
import 'record.dart';

/// 한 번에 기록에서 기록 하나가 될 구간 묶음 (DESIGN §6.1, v1.0.5 설계 §12.2).
final class JourneyPart {
  const JourneyPart({
    required this.legs,
    required this.transferNodes,
    required this.fromAlighted,
    required this.toAlighted,
  });

  /// 이 기록의 구간. 같은 법적 노선을 이어 탄 계통이면 둘 이상이다.
  final List<JourneyLeg> legs;

  /// 묶음 안 경계에서 내려서 갈아탄 역.
  final List<String> transferNodes;
  final bool fromAlighted;
  final bool toAlighted;
}

/// 경로의 구간을 기록으로 나눈다. 이어진(같은 노드에서 맞닿은) 같은 노선 구간은 한 기록의 여러 구간으로 합치고,
/// 그 사이 경계가 「내려서 환승」이면 그 역을 갈아탄 역으로 넣는다. 노선이 바뀌는 경계는 앞 기록의 도착·뒤 기록의 출발
/// 승하차 짝이다. 맨 처음과 맨 끝은 승하차다.
///
/// [alight]는 경계마다의 「내려서 환승」이고 길이는 구간 수 − 1이다.
List<JourneyPart> journeyParts(List<JourneyLeg> legs, List<bool> alight) {
  if (alight.length != (legs.isEmpty ? 0 : legs.length - 1)) {
    throw ArgumentError.value(alight.length, 'alight', '경계 수와 다르다');
  }
  final parts = <JourneyPart>[];
  var start = 0;
  var from = true;
  var transfers = <String>[];
  for (var i = 1; i <= legs.length; i++) {
    final merge = i < legs.length && legs[i].lineId == legs[i - 1].lineId && legs[i].from == legs[i - 1].to;
    if (merge) {
      if (alight[i - 1]) transfers.add(legs[i - 1].to);
      continue;
    }
    final to = i == legs.length || alight[i - 1];
    parts.add(JourneyPart(legs: legs.sublist(start, i), transferNodes: transfers, fromAlighted: from, toAlighted: to));
    start = i;
    from = to;
    transfers = <String>[];
  }
  return parts;
}

/// 기록 수정에서 끝의 승하차를 바꾼 기록의 이웃 (v1.0.5 설계 §3.6). 같은 한 번에 기록 묶음에서 살아 있고,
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

/// 기록 수정에서 끝의 승하차를 바꿨을 때 함께 바꿀 이웃 기록들 (v1.0.5 설계 §3.6·§13.2). [before]→[after]에서 바뀐 끝마다
/// [journeyNeighbor]로 이웃을 찾아, 도착 끝을 바꿨으면 이웃의 출발 끝을, 출발 끝을 바꿨으면 이웃의 도착 끝을 같은 값으로 둔다.
///
/// 같은 이웃이 두 끝 모두에 걸리면(두 기록 묶음의 처음과 끝이 같은 역) 두 변경을 모아 그 이웃 하나로 만든다.
/// 돌려주는 짝은 (고치기 전, 고친 뒤)이고 고친 뒤의 `updated_at`은 [now]다.
List<(Ride, Ride)> journeyNeighborEdits(
  Ride before,
  Ride after,
  Iterable<Ride> siblings, {
  required String Function(String node) groupOf,
  required int now,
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
  return [
    for (final (:ride, :from, :to) in found.values)
      (
        ride,
        ride.piece(
          id: ride.rideId,
          legs: ride.legs,
          transferNodes: ride.transferNodes,
          fromAlighted: from ?? ride.fromAlighted,
          toAlighted: to ?? ride.toAlighted,
          updatedAt: now,
          deletedAt: ride.deletedAt,
        ),
      ),
  ];
}
