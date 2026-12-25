// 기록 입력 선택기의 값과 저장·적용 판정의 결과. record_session_controller.dart가 다시 내보낸다.
import 'dart:math';

import 'package:noriori_core/noriori_core.dart';

final class StopPick {
  const StopPick(this.seq, this.node);

  final int seq;
  final String node;
}

/// 고른 경로가 지나는 줄. 순환 계통의 짧은 쪽은 seq 끝을 넘으므로 범위로 셀 수 없다.
final class PickedPath {
  const PickedPath({required this.stops, required this.below, this.folds = const {}});

  final Set<int> stops;

  /// 아래쪽 선이 경로에 드는 줄의 seq.
  final Set<int> below;

  /// 접힌 선형([foldId])마다 그 칸([StitchFold.frame]의 행 사이)이 경로에 드는가.
  final Map<int, List<bool>> folds;

  /// 접힌 선형의 열쇠: 그 첫 행의 순번(화면에서 하나뿐이다)
  static int foldId(StitchFold fold) => fold.rows.rows.first.seq;

  PickedPath withFolds(Map<int, List<bool>> folds) => PickedPath(stops: stops, below: below, folds: folds);

  /// [rows]는 줄기에 서는 줄이다. 접힌 줄 안의 줄까지 지나는 줄로 보려면 [all]을 준다.
  ///
  /// 경로가 지나지 않는 옛 역이 두 역 사이에 끼면 이웃한 줄끼리는 이어지지 않는다. 그 사이의 모든 줄에 [leaps]가 참이면
  /// (그 줄의 계통이 두 역을 한 칸으로 잇는다) 끼인 줄 아래까지 경로에 넣는다.
  factory PickedPath.of(List<SelectorRow> rows, List<String> nodes, {List<SelectorRow>? all, bool Function(String a, String b, SelectorRow row)? leaps}) {
    String pair(String a, String b) => a.compareTo(b) < 0 ? '$a\u0000$b' : '$b\u0000$a';
    final shown = {for (final row in rows) row.node};
    final walked = nodes.where(shown.contains).toList();
    final joined = {
      for (var i = 0; i + 1 < walked.length; i++) pair(walked[i], walked[i + 1]),
    };
    final on = walked.toSet();
    final below = <int>{};
    for (var i = 0; i + 1 < rows.length; i++) {
      if (!on.contains(rows[i].node)) continue;
      var next = i + 1;
      while (next < rows.length && !on.contains(rows[next].node)) {
        next++;
      }
      if (next == rows.length || !joined.contains(pair(rows[i].node, rows[next].node))) continue;
      final skipped = rows.sublist(i + 1, next);
      if (skipped.isNotEmpty && (leaps == null || !skipped.every((row) => leaps(rows[i].node, rows[next].node, row)))) continue;
      below.addAll([for (var at = i; at < next; at++) rows[at].seq]);
    }
    return PickedPath(
      stops: {
        for (final row in all ?? rows)
          if (nodes.contains(row.node)) row.seq,
      },
      below: below,
    );
  }
}

/// 보이는 줄과 다음 줄 사이를 이미 탔는가. 숨은 역을 지나면 사이의 칸을 다 타야 한다.
///
/// 같은 노선을 이어 그린 줄의 순번은 새로 매긴 번호다. 그 번호로 한 계통의 칸을 찾으면 이은 역 수만큼 밀린 칸의 색이 나왔다.
/// 줄마다 원래 계통과 순번([origin])으로 찾고, 거꾸로 이은 계통도 그대로 찾는다. 두 계통이 만나는 칸은 두 역이 다 있는 계통에서 찾는다.
/// [routeId]는 [origin]에 없는 줄의 계통이다.
List<bool> riddenGaps(Network network, String routeId, List<SelectorRow> rows, Map<int, StitchOrigin> origin, Set<int> ridden) {
  final covered = <String, List<bool>>{};
  List<bool> coverOf(String route) => covered[route] ??= () {
        final out = List.filled(network.stops(route).length, false);
        for (final span in network.hopSpans(route)) {
          if (span.edges.any((edge) => ridden.contains(network.edges[edge]!.n))) out.fillRange(span.lo, span.hi, true);
        }
        return out;
      }();

  /// [route]에서 두 순번 사이의 칸을 모두 탔는가. 사이에 칸이 없으면 null이다
  bool? between(String route, int a, int b) {
    final stops = network.stops(route);
    final cover = coverOf(route);
    final inside = [
      for (var at = 0; at + 1 < stops.length; at++)
        if (stops[at].seq >= min(a, b) && stops[at].seq < max(a, b)) cover[at],
    ];
    return inside.isEmpty ? null : !inside.contains(false);
  }

  StitchOrigin of(SelectorRow row) => origin[row.seq] ?? (routeId: routeId, seq: row.seq);
  final used = {for (final row in rows) of(row).routeId};

  /// 두 역이 다 있는 계통에서 본다. 같은 역이 두 번 나오면 가장 가까운 자리끼리다
  bool? joined(String route, SelectorRow p, SelectorRow q) {
    final stops = network.stops(route);
    ({int a, int b})? near;
    for (final x in stops) {
      if (x.node != p.node) continue;
      for (final y in stops) {
        if (y.node != q.node || x.seq == y.seq) continue;
        if (near == null || (x.seq - y.seq).abs() < (near.a - near.b).abs()) near = (a: x.seq, b: y.seq);
      }
    }
    return near == null ? null : between(route, near.a, near.b);
  }

  bool gap(SelectorRow p, SelectorRow q) {
    final a = of(p), b = of(q);
    if (a.routeId == b.routeId) return between(a.routeId, a.seq, b.seq) ?? false;
    // 이은 자리: 뒤 줄의 계통, 앞 줄의 계통, 이 줄에 쓴 다른 계통 차례로 본다(칸의 영업 상태를 찾는 차례와 같다)
    for (final route in {b.routeId, a.routeId, ...used}) {
      if (joined(route, p, q) case final found?) return found;
    }
    return false;
  }

  return [for (var i = 0; i + 1 < rows.length; i++) gap(rows[i], rows[i + 1])];
}

sealed class SaveOutcome {
  const SaveOutcome();
}

final class SaveDone extends SaveOutcome {
  const SaveDone(this.change, {required this.ticket});

  final Change change;
  final RideTicketData ticket;
}

/// 승차권에 찍는 값.
final class RideTicketData {
  const RideTicketData({
    required this.lineName,
    required this.fromName,
    required this.toName,
    required this.dateInput,
    required this.meters,
    this.kmEstimated = false,
    this.before,
    this.after,
    this.newMeters = 0,
    this.allTime = false,
    this.daysLeft,
  });

  final String lineName;
  final String fromName;
  final String toName;
  final String? dateInput;
  final int meters;

  /// 탄 역이나 내린 역의 km가 추정값이다 (DESIGN §4.5).
  final bool kmEstimated;
  final Score? before;
  final Score? after;

  /// 이 기록으로 처음 탄 km. 완주율 글자가 반올림으로 앞뒤 같게 보일 때 덧붙인다 (DESIGN §8.0)
  final int newMeters;

  /// [before]·[after]가 역대(폐선 포함) 기준이다. 폐지 구간만 처음 탄 기록이다 (DESIGN §8.0)
  final bool allTime;

  /// 예정 기록(「곧 탈 구간」)이면 그날까지 남은 날. 완주율이 오르지 않으므로 [before]·[after]는 없고
  /// [newMeters]는 「타면 새 구간」이다 (DESIGN §5.5).
  final int? daysLeft;
  bool get planned => daysLeft != null;

  /// 이 기록으로 처음 완주했는가. 예정은 아직 탄 것이 아니다.
  bool get completed => !planned && (after?.complete ?? false) && !(before?.complete ?? false);
}

/// 경로가 둘이다. 어느 쪽으로 탔는지 묻는다.
final class SaveAskDirection extends SaveOutcome {
  const SaveAskDirection({required this.upMeters, required this.downMeters});

  final int upMeters;
  final int downMeters;
}

/// 이설 구간이다. 어느 시기의 선로였는지 묻는다.
final class SaveAskRelocation extends SaveOutcome {
  const SaveAskRelocation(this.options);

  final List<RelocationOption> options;
}

/// 그날 그 구간을 탈 수 없다. 경고하고 저장하지 않는다 (DESIGN §2.8 J).
final class SaveUnridable extends SaveOutcome {
  const SaveUnridable();
}

/// 노선·계통·날짜를 바꾸는 중이거나 앞선 저장이 끝나지 않았다. 받지 않았고 화면은 아무것도 하지 않는다.
final class SaveBusy extends SaveOutcome {
  const SaveBusy();
}

final class SaveFailed extends SaveOutcome {
  const SaveFailed(this.reason);

  final ExpandReason? reason;
}

/// 고른 구간을 기록으로 만들기 전의 판정. 저장과 기록 수정의 「적용」이 함께 쓴다.
sealed class DraftOutcome {
  const DraftOutcome();
}

/// 그대로 기록할 수 있는 구간. 구간은 비어 있지 않고 이름은 탑승일의 이름이다.
final class DraftReady extends DraftOutcome {
  DraftReady({
    required this.legs,
    required this.fromAlighted,
    required this.toAlighted,
    required this.dateInput,
    required this.meters,
    required this.kmEstimated,
    this.demoted = false,
    this.expected,
    this.preserveService = false,
  }) : assert(legs.isNotEmpty);

  /// 운행 계통 입력으로 다시 고른 구간이다. 기록 수정은 운행 계통을 지우지 않고 저장한다.
  final bool preserveService;

  final List<RideLeg> legs;
  final bool fromAlighted;
  final bool toAlighted;

  /// 선택기의 탑승일(EDTF). null은 날짜 모름이다. 기록 수정은 이 날짜를 칸에 되돌려 적는다.
  final String? dateInput;

  /// 바퀴 수까지 곱한 거리.
  final int meters;
  final bool kmEstimated;

  /// 기준일보다 이른 날짜라 날짜 모름으로 펼쳤다.
  final bool demoted;

  /// 저장하면 얼마나 오르는가. 승차권이 쓴다.
  final RidePreview? expected;
}

/// 경로가 둘이다. 어느 쪽으로 탔는지 묻는다.
final class DraftAskDirection extends DraftOutcome {
  const DraftAskDirection({required this.upMeters, required this.downMeters});

  final int upMeters;
  final int downMeters;
}

/// 이설 구간이다. 어느 시기의 선로였는지 묻는다.
final class DraftAskRelocation extends DraftOutcome {
  const DraftAskRelocation(this.options);

  final List<RelocationOption> options;
}

/// 그날 그 구간을 탈 수 없다 (DESIGN §2.8 J).
final class DraftUnridable extends DraftOutcome {
  const DraftUnridable();
}

/// 줄을 다시 읽는 중이거나 앞선 판정이 끝나지 않았다. 받지 않았다.
final class DraftBusy extends DraftOutcome {
  const DraftBusy();
}

final class DraftFailed extends DraftOutcome {
  const DraftFailed(this.reason);

  final ExpandReason? reason;
}

/// 기록 수정이 선택기를 여는 값. 저장된 구간의 첫 계통과 두 끝 역이다 (ARCHITECTURE §2.3 `/record/:rideId`).
final class EditRouteSeed {
  const EditRouteSeed({
    required this.lineId,
    required this.routeId,
    this.fromNode,
    this.toNode,
    this.lastRouteId,
    this.dateInput,
    this.direction,
    this.laps = 1,
    this.editingRideId,
  });

  final String lineId;
  final String? routeId;

  /// 고치는 기록. 선택기는 이 기록을 빼고 탄 구간과 미리 보기를 센다.
  final RideId? editingRideId;
  final String? fromNode;
  final String? toNode;

  /// 마지막 구간의 계통. 같은 노선의 다른 계통으로 끝났으면 그 계통에서 도착역을 찾는다.
  final String? lastRouteId;

  /// 기록 수정 화면의 탑승일(EDTF). 하루·달·해·날짜 모름 그대로 연다.
  final String? dateInput;

  /// 순환에서 탄 방향.
  final String? direction;

  /// 한 바퀴 기록의 바퀴 수.
  final int laps;
}

/// 한 방향 운행·정차 때문에 화면이 알릴 것 (DESIGN §8 한 방향 운행·한 방향 정차).
final class OneWayNote {
  const OneWayNote.stop({
    required String this.node,
    required this.label,
    required this.down,
    required this.from,
    required this.to,
    this.alight = false,
    this.canReverse = true,
  })  : kind = OneWayKind.stop,
        meters = null;
  const OneWayNote.section({required this.down, required this.from, required this.to, this.canReverse = true})
      : kind = OneWayKind.section,
        alight = false,
        node = null,
        label = null,
        meters = null;
  const OneWayNote.around({required int this.meters, required this.down, required this.from, required this.to})
      : kind = OneWayKind.around,
        alight = false,
        canReverse = true,
        node = null,
        label = null;

  const OneWayNote._copy({
    required this.kind,
    required this.node,
    required this.label,
    required this.down,
    required this.alight,
    required this.canReverse,
    required this.meters,
    required this.from,
    required this.to,
  });

  /// `방향 바꾸기`가 없는 같은 알림. 맞바꾸기를 받지 않았을 때 쓴다: 고른 것이 이미 그 반대다.
  OneWayNote get withoutReverse => OneWayNote._copy(
        kind: kind,
        node: node,
        label: label,
        down: down,
        alight: alight,
        canReverse: false,
        meters: meters,
        from: from,
        to: to,
      );

  final OneWayKind kind;

  /// 한 방향 열차만 서는 역.
  final String? node;

  /// 상·하행 이름(`down`·`up`). 없으면 한 방향이라고만 적는다.
  final String? label;

  /// 탈 수 있는 방향이 목록 아래쪽인가.
  final bool down;

  /// 하차전용 역(仮降車場)을 출발역으로 골랐다.
  final bool alight;

  /// `방향 바꾸기`로 풀 수 있는가. 하차전용 역을 첫 탭으로 고른 때와, 출발역을 다른 계통에서 넘겨받아 이 계통에 줄이 없을 때는 아니다.
  final bool canReverse;

  /// 순환에서 돌아가는 길로 센 거리.
  final int? meters;

  /// 사용자가 고른 출발과 도착. `방향 바꾸기`가 뒤집는다.
  final StopPick from;
  final StopPick to;
}

enum OneWayKind {
  /// 한 방향 열차만 서는 역을 반대 방향으로 골랐다. 받지 않는다.
  stop,

  /// 한 방향으로만 다니는 구간을 거꾸로 골랐다. 받지 않는다.
  section,

  /// 한 방향으로만 도는 순환에서 거꾸로 골라 돌아가는 길로 받았다.
  around,
}
