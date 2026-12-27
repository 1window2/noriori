import 'retention.dart';
import 'uuid.dart';

// 옛 기록의 한 번에 기록 묶음 채움 (DESIGN §6.1).
//
// 1.0.4까지의 「여러 노선 한 번에 기록」은 여정 하나와 노선마다 한 기록을 같은 시각에 저장했다. 그 시각은 `created_at`뿐 아니라
// ID(UUIDv7)에도 들어 있다. 나누기는 `created_at`을 다시 매기지만 ID는 그대로 두고, 새 조각의 ID에는 나눈 시각이 든다. 그래서
// 함께 저장했는지는 `created_at`이 아니라 **ID의 시각**으로 본다: 기록 하나를 여러 번 나눈 조각은 `created_at`이 겹쳐도 원래
// 기록이 하나뿐이다. 묶음 칸이 생긴 뒤 함께 저장한 기록들과 그 조각을 다시 한 묶음으로 잇는다. 역이 끊김 없이 이어지는
// 사슬 하나가 서고, 사슬에 든 시각의 같은 시각 형제가 모두 사슬에 들 때만 묶는다 (DESIGN §6.1). 가를 수 없으면 묶지 않는다.

/// 채움 후보 한 행. 저장소가 `ride`와 첫·끝 구간에서 읽는다.
final class FillCandidate {
  const FillCandidate({
    required this.rideId,
    required this.deviceId,
    required this.createdAt,
    required this.legCount,
    required this.fromNode,
    required this.toNode,
    this.deletedAt,
    this.importSource,
    this.serviceId,
    this.namedTrainId,
    this.tripId,
    this.alighted = false,
    this.journeyId,
    this.journeySeq,
  });

  final String rideId;
  final String deviceId;
  final int createdAt;
  final int? deletedAt;
  final String? importSource;
  final String? serviceId;
  final String? namedTrainId;
  final String? tripId;

  /// 두 끝 가운데 하나라도 승하차다(`from_alighted` 또는 `to_alighted`).
  final bool alighted;
  final int legCount;

  /// 첫 구간의 탄 역과 끝 구간의 내린 역.
  final String fromNode;
  final String toNode;
  final String? journeyId;
  final int? journeySeq;
}

/// 기록 하나에 쓸 묶음과 차례.
final class JourneyFill {
  const JourneyFill({required this.rideId, required this.journeyId, required this.seq});

  final String rideId;
  final String journeyId;
  final int seq;

  @override
  bool operator ==(Object other) =>
      other is JourneyFill && other.rideId == rideId && other.journeyId == journeyId && other.seq == seq;

  @override
  int get hashCode => Object.hash(rideId, journeyId, seq);

  @override
  String toString() => 'JourneyFill($rideId → $journeyId #$seq)';
}

/// 같은 묶음을 찾는 시각 창(밀리초). 나누기 조각의 만든 시각은 원래 시각에서 이만큼까지 벗어난다: 1.0.4는 조각 수만큼,
/// 지금은 `pieceTimes`가 이 폭 안에 매긴다.
const fillWindowMs = 32;

/// 바꿔 쓸 행만 돌려준다. 같은 자료면 기기와 상관없이 같은 답이다(병합이 수렴한다). 두 번 돌리면 두 번째는 빈 목록이다.
///
/// [groupOf]는 역 묶음(환승역)이다. 앞 기록의 내린 역과 뒤 기록의 탄 역이 같은 묶음이면 이어진다.
/// 휴지통의 기록도 되살릴 수 있는 동안([restoreDays])은 사슬에 든다: 1.0.4의 나누기가 끈 조각을 휴지통에 두었다.
List<JourneyFill> planJourneyFill(
  List<FillCandidate> rows,
  String Function(String node) groupOf, {
  required int now,
}) {
  final cutoff = restoreCutoff(now);
  final pool = [
    for (final row in rows)
      if (row.importSource == null &&
          row.serviceId == null &&
          row.namedTrainId == null &&
          row.legCount == 1 &&
          (row.deletedAt == null || row.deletedAt! > cutoff))
        _Row(row, groupOf(row.fromNode), groupOf(row.toNode)),
  ];
  // 같은 (기기, 만든 시각) 형제 수. 구간 수·가져옴·운행 계통과 상관없이 모든 기록을 센다(되살릴 수 없는 휴지통 기록만 뺀다).
  // 형제 하나라도 사슬 밖이면(여러 구간 기록 등) 반쪽 묶음이 되므로 묶지 않는다
  final siblings = <(String, int), int>{};
  for (final row in rows) {
    if (row.deletedAt != null && row.deletedAt! <= cutoff) continue;
    final key = (row.deviceId, row.createdAt);
    siblings[key] = (siblings[key] ?? 0) + 1;
  }
  // 채움 대상이 아닌 살아 있는 기록(다른 기기·여러 구간·운행 계통·가져옴)의 묶음. 이미 묶인 묶음에 끼울 때 그 묶음의 살아 있는
  // 구성원이 모두 사슬에 들어야 한다(§7.3): 전체 수정의 재구성이 같은 시각에 만든 새 기록 하나를 묶음 밖으로 되살리면, 그 기록과
  // 같은 시각의 형제가 사슬을 세워 다시 묶여 겹침이 돌아온다
  final pooled = {for (final row in pool) row.source.rideId};
  final fixedLive = <String, int>{};
  for (final row in rows) {
    if (row.deletedAt != null || pooled.contains(row.rideId)) continue;
    final journey = row.journeyId;
    if (journey != null) fixedLive[journey] = (fixedLive[journey] ?? 0) + 1;
  }
  final byDevice = <String, List<_Row>>{};
  for (final row in pool) {
    (byDevice[row.source.deviceId] ??= []).add(row);
  }
  for (final rows in byDevice.values) {
    rows.sort(_byTime);
  }
  final devices = byDevice.keys.toList()..sort();
  final together = _savedTogether(rows, pooled, cutoff);

  // 한 바퀴의 결과가 다음 바퀴의 씨앗을 바꿀 수 있어 더 바뀌지 않을 때까지 돈다. 바퀴마다 묶이지 않은 기록이 줄거나
  // 차례가 굳으므로 몇 바퀴 안에 멈춘다. 상한은 안전판이다.
  for (var pass = 0; pass < 8; pass++) {
    var changed = false;
    for (final device in devices) {
      final rows = byDevice[device]!;
      for (final seed in _seeds(rows, together[device] ?? const {})) {
        if (!seed.must.any((row) => row.journeyId == null)) continue;
        final near = [
          for (final row in rows)
            if ((row.source.createdAt - seed.at).abs() <= fillWindowMs) row,
        ];
        final chain = _chain(near, seed.must);
        if (chain == null || chain.length < 2) continue;
        final inChain = <int, int>{};
        for (final row in chain) {
          inChain[row.source.createdAt] = (inChain[row.source.createdAt] ?? 0) + 1;
        }
        if (inChain.entries.any((e) => siblings[(device, e.key)] != e.value)) continue;
        final ids = {for (final row in chain) ?row.journeyId};
        // 한 기록만 낀 씨앗은 이미 있는 묶음에 끼울 때만 묶는다. 묶음이 서로 다르면 어느 쪽인지 모른다
        if (ids.length > 1 || (!seed.sameTime && ids.isEmpty)) continue;
        final journey = ids.isEmpty ? chain.first.source.rideId : ids.single;
        // 이미 묶인 형제가 사슬 밖에도 있으면 차례를 다시 매길 수 없다. 기기·채움 대상과 상관없이 그 묶음의 살아 있는 구성원
        // 전부가 사슬 안이어야 하고, 이 바퀴까지 바뀐 값으로 센다 (DESIGN §6.1)
        if (ids.isNotEmpty &&
            ((fixedLive[journey] ?? 0) > 0 ||
                pool.any((row) => row.journeyId == journey && !chain.contains(row)))) {
          continue;
        }
        for (final (i, row) in chain.indexed) {
          if (row.journeyId != journey || row.journeySeq != i) {
            row
              ..journeyId = journey
              ..journeySeq = i;
            changed = true;
          }
        }
      }
    }
    if (!changed) break;
  }
  return [
    for (final row in pool)
      if (row.journeyId != row.source.journeyId || row.journeySeq != row.source.journeySeq)
        JourneyFill(rideId: row.source.rideId, journeyId: row.journeyId!, seq: row.journeySeq!),
  ];
}

/// 채우는 동안 바뀌는 묶음 칸을 품은 후보.
final class _Row {
  _Row(this.source, this.fromGroup, this.toGroup)
      : journeyId = source.journeyId,
        journeySeq = source.journeySeq;

  final FillCandidate source;
  final String fromGroup;
  final String toGroup;
  String? journeyId;
  int? journeySeq;
}

int _byTime(_Row a, _Row b) {
  final order = a.source.createdAt.compareTo(b.source.createdAt);
  return order != 0 ? order : a.source.rideId.compareTo(b.source.rideId);
}

/// 기기마다, 한 번에 기록으로 함께 저장한 기록들: 저장한 시각 → 기록 ID.
///
/// 원래 기록은 ID의 시각이 `created_at`과 같은 기록이다(나누기가 `created_at`을 조각 수만큼 옮길 수 있어 창으로 본다). 조각의 ID는
/// 나눈 때의 것이라 창 밖이다. 원래 기록 둘 이상의 ID가 같은 시각이면 한 번에 저장한 것이고, 그런 저장은 둘뿐이다.
///
/// - 한 번에 기록: 여정도 같은 시각에 만든다. 여정을 풀거나 옮겼으면 남는 근거는 승하차 끝이다(처음에 양 끝이 승하차다)
/// - 노선 상세에서 구간 여럿을 한 번에 켬: 여정이 없고 양 끝이 통과다. 묶지 않는다
///
/// 채움 대상([pooled])이 아닌 원래 기록이 섞였으면(여러 구간으로 고침 등) 반쪽 묶음이 되므로 뺀다.
Map<String, Map<int, Set<String>>> _savedTogether(List<FillCandidate> rows, Set<String> pooled, int cutoff) {
  final saves = <String, Map<int, List<FillCandidate>>>{};
  for (final row in rows) {
    if (row.deletedAt != null && row.deletedAt! <= cutoff) continue;
    final at = uuidV7Millis(row.rideId);
    if (at == null || (row.createdAt - at).abs() > fillWindowMs) continue;
    ((saves[row.deviceId] ??= {})[at] ??= []).add(row);
  }
  bool oneGo(int at, List<FillCandidate> made) =>
      made.length >= 2 &&
      made.every((row) => pooled.contains(row.rideId)) &&
      (made.any((row) => row.tripId != null && uuidV7Millis(row.tripId!) == at) || made.every((row) => row.alighted));
  return {
    for (final MapEntry(key: device, value: bySave) in saves.entries)
      device: {
        for (final MapEntry(key: at, value: made) in bySave.entries)
          if (oneGo(at, made)) at: {for (final row in made) row.rideId},
      },
  };
}

/// 씨앗: 반드시 사슬에 들어야 할 기록과 창의 가운데 시각. 시각 오름차순이다. [sameTime]은 첫째 갈래다.
///
/// - 한 번에 기록으로 함께 저장했고([together], [_savedTogether]) 그중 묶이지 않은 기록이 있음
/// - 묶이지 않은 기록의 창 안에 이미 묶인 기록이 있음(되살린 나누기 조각 하나, 병합이 null로 덮은 행)
List<({int at, List<_Row> must, bool sameTime})> _seeds(List<_Row> rows, Map<int, Set<String>> together) {
  final seeds = <({int at, List<_Row> must, bool sameTime})>[];
  final byId = {for (final row in rows) row.source.rideId: row};
  for (final MapEntry(key: at, value: ids) in together.entries) {
    final made = [for (final id in ids) byId[id]!]..sort(_byTime);
    if (made.any((row) => row.journeyId == null)) seeds.add((at: at, must: made, sameTime: true));
  }
  for (final row in rows) {
    if (row.journeyId != null) continue;
    final at = row.source.createdAt;
    final bound = rows.any(
      (other) => other.journeyId != null && (other.source.createdAt - at).abs() <= fillWindowMs,
    );
    if (bound) seeds.add((at: at, must: [row], sameTime: false));
  }
  seeds.sort((a, b) {
    final order = a.at.compareTo(b.at);
    return order != 0 ? order : a.must.first.source.rideId.compareTo(b.must.first.source.rideId);
  });
  return seeds;
}

/// [near] 안에서 [must]를 모두 품고 갈래 없이 끝까지 이어지는 사슬. 서지 않으면 null이다.
///
/// 앞 기록의 내린 역 묶음과 뒤 기록의 탄 역 묶음이 같으면 잇는다. 시작은 어느 기록에서도 이어 들어오지 않는 기록이다.
/// 다음이 둘 이상이면(갈래) 그 시작은 실패다. 창 안의 낯선 기록은 사슬에 맞지 않으면 빠진다.
List<_Row>? _chain(List<_Row> near, List<_Row> must) {
  final starts = [
    for (final row in near)
      if (!near.any((other) => !identical(other, row) && other.toGroup == row.fromGroup)) row,
  ];
  for (final start in starts) {
    final path = [start];
    var current = start;
    while (true) {
      final nexts = [
        for (final row in near)
          if (!path.contains(row) && row.fromGroup == current.toGroup) row,
      ];
      if (nexts.length != 1) {
        if (nexts.isEmpty && must.every(path.contains)) return path;
        break;
      }
      current = nexts.single;
      path.add(current);
    }
  }
  return null;
}
