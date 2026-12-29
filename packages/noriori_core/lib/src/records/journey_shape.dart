import '../network/journey_boundary.dart';
import '../network/network.dart';
import 'piece_times.dart' show cutKinMs;
import 'record.dart';

// 한 번에 기록 묶음의 모양 판정 (DESIGN §6.1).
//
// 행 단위 병합(새 것 이김)이나 옛 자료 때문에 묶음이 깨질 수 있다. 화면은 깨진 묶음을 고치지 않고 「확인 필요」로 보이기만 하고,
// 고치는 것은 전체 수정의 저장이다. 사용자가 스스로 비운 자리(가운데 기록 삭제·구간 끄기)는 끊겼을 뿐 틀린 기록이 아니라
// 「확인 필요」가 아니다([JourneyShape.needsReview]). 판정은 구조만 본다: 칸(지난 선로)은 보지 않는다. 엔진이 허용하는 되짚기 경로가 걸리고,
// 목록의 요약 행에는 칸이 없다.

/// 판정 입력: 묶음 차례로 세운 하위 하나의 두 끝.
typedef JourneyMemberEnds = ({int? seq, int createdAt, String? from, String? to, bool fromAlighted, bool toAlighted});

enum JourneyShapeKind {
  ok,

  /// 이웃한 두 하위가 같은 역(역 묶음)에서도, 걸어서 갈아타는 두 역에서도 이어지지 않는다(가운데 기록을 지움 등).
  gap,

  /// 같은 차례(seq)에 서로 이어지지 않는 하위가 둘 이상이다(두 기기의 재구성이 한 묶음에 모임 등).
  /// 나누기 조각은 같은 차례라도 앞 조각 도착 = 뒤 조각 출발이라 겹침이 아니고, 사이 조각을 지웠으면 끊김이다.
  overlap,

  /// 이어지는 두 하위의 승하차 짝이 다르다(앞 기록의 도착 ≠ 뒤 기록의 출발).
  pairMismatch,
}

/// 묶음 모양과 그 자리. [at]은 경계 번호(묶음 차례로 [at]번째 하위와 그다음 하위 사이)이고 [JourneyShapeKind.ok]면 -1이다.
final class JourneyShape {
  const JourneyShape(this.kind, [this.at = -1]) : needsReview = kind != JourneyShapeKind.ok;

  /// 끊긴 자리가 모두 사용자가 비운 자리인 끊김.
  const JourneyShape.emptied(this.at)
      : kind = JourneyShapeKind.gap,
        needsReview = false;

  static const ok = JourneyShape(JourneyShapeKind.ok);

  final JourneyShapeKind kind;
  final int at;

  bool get isOk => kind == JourneyShapeKind.ok;

  /// 기록끼리 어긋나 「확인 필요」를 단다. 사용자가 비운 자리만 있으면 거짓이다.
  final bool needsReview;

  @override
  bool operator ==(Object other) => other is JourneyShape && other.kind == kind && other.at == at && other.needsReview == needsReview;

  @override
  int get hashCode => Object.hash(kind, at, needsReview);

  @override
  String toString() => 'JourneyShape(${kind.name}${isOk ? '' : ' @$at'}${isOk || needsReview ? '' : ' 비움'})';
}

/// 묶음 차례(seq, 만든 시각, ID)로 세운 하위 [ordered]의 모양. 여럿이 깨졌으면 겹침 → 끊김 → 짝 어긋남 차례로 가장 앞의 것이다.
///
/// [groupOf]는 역 묶음, [walks]는 역 묶음이 다른 두 역을 걸어서 갈아탈 수 있는가다([stationWalkOf]). 걸어서 갈아탄 경계(같은 역 묶음의
/// 다른 노드, 三ノ宮→三宮)와 고리 여정(출발 = 도착)은 그대로 이어진 것이다. 걷는 경계는 차례가 다른 두 하위 사이에만 있다: 같은 차례의
/// 조각은 나누기가 만들어 늘 같은 역에서 맞닿으므로, 걸어갈 수 있어도 겹침이다.
/// [hops]는 운행 계통이 넘어 이어 달리는 두 역인가다([serviceHopsBetween]). 걷는 두 역처럼 이어진 경계이고, 서는 쪽 끝만 승하차라 두 끝의 값이 달라도
/// 어긋난 것이 아니다(伊予鉄道 6系統은 西堀端에 서지 않고 本町一丁目에 선다).
/// 역을 모르는 하위(판에서 옮겨진 ID 등)의 경계는 판정하지 않는다. 결정적이라 기기마다 같은 답이다.
///
/// 끊긴 자리 가운데 사용자가 비운 자리는 저장된 값으로 가른다: 두 하위 사이의 차례가 빠졌거나(가운데 기록 삭제), 같은 차례의 두
/// 하위가 한 기록을 나눈 조각이다(만든 시각이 [cutKinMs] 안에서 서로 다름, `pieceTimes`). 차례가 바로 이어지는데 역이 다르면 병합이
/// 어긋나게 한 것이다. [strict]면 같은 차례의 조각도 이어지지 않으면 겹침으로 본다(휴지통에서 되살릴 때 묶음에 넣을지 가림).
JourneyShape journeyShape(List<JourneyMemberEnds> ordered, String Function(String node) groupOf, {StationWalk? walks, StationWalk? hops, bool strict = false}) {
  JourneyShape? gap;
  JourneyShape? emptied;
  JourneyShape? mismatch;
  for (var b = 0; b + 1 < ordered.length; b++) {
    final a = ordered[b];
    final c = ordered[b + 1];
    final x = a.to;
    final y = c.from;
    if (x == null || y == null) continue;
    final split = (a.seq ?? 0) == (c.seq ?? 0);
    final hop = !split && groupOf(x) != groupOf(y) && (hops?.call(x, y) ?? false);
    final joined = hop || groupOf(x) == groupOf(y) || (!split && (walks?.call(x, y) ?? false));
    if (!joined) {
      if (_emptied(a.seq, a.createdAt, c.seq, c.createdAt) && !(strict && split)) {
        emptied ??= JourneyShape.emptied(b);
      } else if (split) {
        return JourneyShape(JourneyShapeKind.overlap, b);
      } else {
        gap ??= JourneyShape(JourneyShapeKind.gap, b);
      }
      continue;
    }
    if (!hop && a.toAlighted != c.fromAlighted) mismatch ??= JourneyShape(JourneyShapeKind.pairMismatch, b);
  }
  // 비운 자리와 짝 어긋남이 함께면 확인할 끊김이다
  if (emptied != null && mismatch != null) gap ??= JourneyShape(JourneyShapeKind.gap, emptied.at);
  return gap ?? emptied ?? mismatch ?? JourneyShape.ok;
}

/// 이어지지 않는 두 하위 사이가 사용자가 비운 자리인가 ([journeyShape]).
bool _emptied(int? seqA, int createdA, int? seqB, int createdB) {
  final skipped = (seqB ?? 0) - (seqA ?? 0);
  final apart = (createdB - createdA).abs();
  return skipped > 1 || (skipped == 0 && apart > 0 && apart <= cutKinMs);
}

/// 이웃한 두 하위 [a]·[b] 사이가 사용자가 비운 자리인가. 그 두 끝은 갈아탄 경계가 아니라 서로 다른 값을 가질 수 있다. [walks]로 걸어서
/// 갈아타는 두 역과 [hops]로 이어 달리는 두 역은 이어진 경계다([journeyShape]와 같은 판정).
bool emptiedBetween(Ride a, Ride b, String Function(String node) groupOf, {StationWalk? walks, StationWalk? hops}) {
  if (a.legs.isEmpty || b.legs.isEmpty) return false;
  final x = a.legs.last.toNode.value;
  final y = b.legs.first.fromNode.value;
  final split = (a.journeySeq ?? 0) == (b.journeySeq ?? 0);
  if (groupOf(x) == groupOf(y) || (!split && ((walks?.call(x, y) ?? false) || (hops?.call(x, y) ?? false)))) return false;
  return _emptied(a.journeySeq, a.createdAt, b.journeySeq, b.createdAt);
}

/// 묶음 차례: `journey_seq`, 만든 시각, ID. 목록의 묶음 안 차례와 같다.
int compareJourneyMembers(Ride a, Ride b) {
  final seq = (a.journeySeq ?? 0).compareTo(b.journeySeq ?? 0);
  if (seq != 0) return seq;
  final created = a.createdAt.compareTo(b.createdAt);
  return created != 0 ? created : a.rideId.value.compareTo(b.rideId.value);
}

/// 역 묶음 판정. 저장된 노드 ID를 이 판의 ID로 옮겨 읽는다.
String Function(String node) stationGroupOf(Network network) => (node) => network.groupOf(network.resolveId(node).id);

/// 두 역(저장된 노드 ID)을 걸어서 갈아탈 수 있는가.
typedef StationWalk = bool Function(String x, String y);

/// 저장된 기록의 걸어서 갈아탄 두 역. 날짜는 보지 않는다: 길을 고를 때 그날 있는 쌍만 썼고, 그 뒤 판에서 쌍의 기간이 고쳐져도 이미 남긴
/// 기록이 「확인 필요」가 되지 않는다.
StationWalk stationWalkOf(Network network) =>
    (x, y) => network.walkable(network.resolveId(x).id, network.resolveId(y).id, null);

/// 저장된 기록의, 운행 계통이 넘어 이어 달리는 두 역. [stationWalkOf]처럼 날짜는 보지 않는다.
StationWalk serviceHopsBetween(Network network) =>
    (x, y) => hopsBetween(network, network.resolveId(x).id, network.resolveId(y).id);

/// 저장된 하위(묶음 차례로 세운 기록)의 묶음 모양.
JourneyShape rideJourneyShape(List<Ride> ordered, String Function(String node) groupOf, {StationWalk? walks, StationWalk? hops, bool strict = false}) => journeyShape([
      for (final ride in ordered)
        (
          seq: ride.journeySeq,
          createdAt: ride.createdAt,
          from: ride.legs.isEmpty ? null : ride.legs.first.fromNode.value,
          to: ride.legs.isEmpty ? null : ride.legs.last.toNode.value,
          fromAlighted: ride.fromAlighted,
          toAlighted: ride.toAlighted,
        ),
    ], groupOf, walks: walks, hops: hops, strict: strict);
