import '../network/network.dart';
import 'record.dart';

// 한 번에 기록 묶음의 모양 판정 (docs/research/v1.1.0-journey-list-design.md §7.2·최종 점검 B1).
//
// 행 단위 병합(새 것 이김)이나 옛 자료 때문에 묶음이 깨질 수 있다. 화면은 깨진 묶음을 고치지 않고 「확인 필요」로 보이기만 하고,
// 고치는 것은 전체 수정의 저장이다. 판정은 구조만 본다: 칸(지난 선로)은 보지 않는다. 엔진이 허용하는 되짚기 경로가 걸리고,
// 목록의 요약 행에는 칸이 없다.

/// 판정 입력: 묶음 차례로 세운 하위 하나의 두 끝.
typedef JourneyMemberEnds = ({int? seq, String? from, String? to, bool fromAlighted, bool toAlighted});

enum JourneyShapeKind {
  ok,

  /// 이웃한 두 하위가 같은 역(역 묶음)에서 이어지지 않는다(가운데 기록을 지움 등).
  gap,

  /// 같은 차례(seq)에 서로 이어지지 않는 하위가 둘 이상이다(두 기기의 재구성이 한 묶음에 모임 등).
  /// 나누기 조각은 같은 차례라도 앞 조각 도착 = 뒤 조각 출발이라 겹침이 아니다.
  overlap,

  /// 이어지는 두 하위의 승하차 짝이 다르다(앞 기록의 도착 ≠ 뒤 기록의 출발).
  pairMismatch,
}

/// 묶음 모양과 그 자리. [at]은 경계 번호(묶음 차례로 [at]번째 하위와 그다음 하위 사이)이고 [JourneyShapeKind.ok]면 -1이다.
final class JourneyShape {
  const JourneyShape(this.kind, [this.at = -1]);

  static const ok = JourneyShape(JourneyShapeKind.ok);

  final JourneyShapeKind kind;
  final int at;

  bool get isOk => kind == JourneyShapeKind.ok;

  @override
  bool operator ==(Object other) => other is JourneyShape && other.kind == kind && other.at == at;

  @override
  int get hashCode => Object.hash(kind, at);

  @override
  String toString() => 'JourneyShape(${kind.name}${isOk ? '' : ' @$at'})';
}

/// 묶음 차례(seq, 만든 시각, ID)로 세운 하위 [ordered]의 모양. 여럿이 깨졌으면 겹침 → 끊김 → 짝 어긋남 차례로 가장 앞의 것이다.
///
/// [groupOf]는 역 묶음이다. 걸어서 갈아탄 경계(같은 역 묶음의 다른 노드)와 고리 여정(출발 = 도착)은 그대로 이어진 것이다.
/// 역을 모르는 하위(판에서 옮겨진 ID 등)의 경계는 판정하지 않는다. 결정적이라 기기마다 같은 답이다.
JourneyShape journeyShape(List<JourneyMemberEnds> ordered, String Function(String node) groupOf) {
  JourneyShape? gap;
  JourneyShape? mismatch;
  for (var b = 0; b + 1 < ordered.length; b++) {
    final a = ordered[b];
    final c = ordered[b + 1];
    final x = a.to;
    final y = c.from;
    if (x == null || y == null) continue;
    final joined = groupOf(x) == groupOf(y);
    if (!joined) {
      if ((a.seq ?? 0) == (c.seq ?? 0)) return JourneyShape(JourneyShapeKind.overlap, b);
      gap ??= JourneyShape(JourneyShapeKind.gap, b);
      continue;
    }
    if (a.toAlighted != c.fromAlighted) mismatch ??= JourneyShape(JourneyShapeKind.pairMismatch, b);
  }
  return gap ?? mismatch ?? JourneyShape.ok;
}

/// 묶음 차례: `journey_seq`, 만든 시각, ID. 목록의 묶음 안 차례와 같다.
int compareJourneyMembers(Ride a, Ride b) {
  final seq = (a.journeySeq ?? 0).compareTo(b.journeySeq ?? 0);
  if (seq != 0) return seq;
  final created = a.createdAt.compareTo(b.createdAt);
  return created != 0 ? created : a.rideId.value.compareTo(b.rideId.value);
}

/// 역 묶음 판정. 저장된 노드 ID를 이 판의 ID로 옮겨 읽는다.
String Function(String node) stationGroupOf(Network network) => (node) {
      final id = network.resolveId(node).id;
      return network.data.nodeGroups[id] ?? id;
    };

/// 저장된 하위(묶음 차례로 세운 기록)의 묶음 모양.
JourneyShape rideJourneyShape(List<Ride> ordered, String Function(String node) groupOf) => journeyShape([
      for (final ride in ordered)
        (
          seq: ride.journeySeq,
          from: ride.legs.isEmpty ? null : ride.legs.first.fromNode.value,
          to: ride.legs.isEmpty ? null : ride.legs.last.toNode.value,
          fromAlighted: ride.fromAlighted,
          toAlighted: ride.toAlighted,
        ),
    ], groupOf);
