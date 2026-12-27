import '../ids.dart';
import 'record.dart';

/// 해석 결과. `error`는 앱이 계산하지 못한 기록이고, 그 기록만 이 상태가 된다.
enum ResolveStatus {
  ok('ok'),
  partial('partial'),
  needsInput('needs_input'),
  unknownRef('unknown_ref'),
  invalid('invalid'),
  error('error');

  const ResolveStatus(this.wire);

  /// `ride_cache.resolve_status`에 쓰는 값.
  final String wire;
}

final class LegDerived {
  const LegDerived({
    required this.seq,
    required this.lineId,
    required this.routeId,
    required this.km10,
    this.shownLineId,
    int? input,
    this.status = ResolveStatus.ok,
    this.demoted = false,
  }) : input = input ?? seq;

  final int seq;

  /// 입력 구간(`Ride.legs`)의 자리. 그날 노선이 바뀌는 입력 구간 하나는 해석이 여럿으로 나뉘어 같은 값을 갖는다.
  final int input;

  /// 이 구간의 해석. `ok`·`partial`이 아니면 이 구간만 풀지 못한 것이다: 칸이 없고 [km10]은 0이며 노선은 입력 값이다.
  /// 기록의 나머지 구간은 그대로 산다 (DESIGN §2.8 구간별 해석).
  final ResolveStatus status;

  /// 기록의 날짜가 이 구간에만 맞지 않아 이 구간만 날짜 모름으로 센다. 나머지 구간의 날짜는 그대로다.
  final bool demoted;

  bool get resolved => status == ResolveStatus.ok || status == ResolveStatus.partial;
  final LineId lineId;
  final RouteId routeId;
  final int km10;

  /// 화면 노선. 그날 구간 한정 소속(1971년 전 只見線 会津若松–会津坂下 = 会津線)이면 그 소속 노선이고, [lineId]와 같거나
  /// 날짜 모름이면 null이다. 저장 ID·집계는 [lineId]를 쓴다 (ARCHITECTURE §3.8).
  final LineId? shownLineId;
}

final class EdgeHit {
  const EdgeHit({
    required this.edge,
    required this.legSeq,
    required this.unitOn,
    required this.unitOff,
    this.range,
  });

  /// 판 안에서만 유효한 정수 키.
  final int edge;
  final int legSeq;
  final int unitOn;
  final int unitOff;

  /// 이 칸의 유효 날짜 범위. 기록과 같으면 null이다. 날짜가 맞지 않아 이 구간만 날짜 모름이면 하한이 없다.
  final EffectiveRange? range;
}

/// 유효 날짜 범위(DESIGN §2.8 J). 날짜 모름이면 하한이 없고 상한은 등록일에서 줄인 날이다.
typedef EffectiveRange = ({String? lo, String hi});

enum NodeRole {
  alighted('alighted'),
  passed('passed');

  const NodeRole(this.wire);

  final String wire;
}

final class NodeHit {
  const NodeHit({required this.node, required this.role, this.effectiveHi});

  final NodeId node;
  final NodeRole role;

  /// 이 역을 지난 구간들의 유효 날짜 범위 상한. 기록과 같으면 null이다.
  final String? effectiveHi;
}

/// 입력과 데이터 팩에서 다시 계산할 수 있는 값. 캐시 행의 원본이다.
final class RideDerived {
  const RideDerived({
    required this.status,
    this.date,
    this.km10,
    this.effectiveLo,
    this.effectiveHi,
    this.pendingMeters = 0,
    this.legs = const [],
    this.edges = const [],
    this.nodes = const [],
  });

  const RideDerived.error() : this(status: ResolveStatus.error);

  final ResolveStatus status;
  final String? date;
  final int? km10;
  final String? effectiveLo;
  final String? effectiveHi;

  /// 확인 필요 기록에서 아직 답이 없어 크레딧을 못 준 거리(m). `ok`면 0이다 (DESIGN §2.8).
  final int pendingMeters;

  /// 펼친 구간. 기록이 `partial`이면 풀지 못한 구간도 그 자리에 있다([LegDerived.resolved]가 거짓).
  final List<LegDerived> legs;
  final List<EdgeHit> edges;
  final List<NodeHit> nodes;

  /// 기록 전체나 어느 구간이 경로 답을 기다린다. 그 밖의 까닭으로 못 푼 구간이 있으면 거짓이다.
  bool get awaitsAnswer {
    if (status == ResolveStatus.needsInput) return true;
    final broken = legs.where((leg) => !leg.resolved);
    return broken.isNotEmpty && broken.every((leg) => leg.status == ResolveStatus.needsInput);
  }

  /// 입력 구간 [input]이 처음 펼친 해석. 기록 전체를 풀지 못했으면 null이다.
  LegDerived? legOf(int input) => legs.where((leg) => leg.input == input).firstOrNull;
}

final class VisitDerived {
  const VisitDerived({this.date, this.groupId});

  final String? date;

  /// 묶음 ID는 판마다 바뀔 수 있으므로 캐시에만 둔다.
  final String? groupId;
}

/// 저장과 재해석이 함께 쓰는 순수 계산. store는 이 뒤의 규칙을 모른다.
abstract interface class RecordInterpreter {
  RideDerived ride(Ride ride);
  VisitDerived visit(Visit visit);
}

/// 한 기록의 실패가 나머지를 막지 않게 한다 (불변식 2).
RideDerived interpretRideIsolated(RecordInterpreter interpreter, Ride ride) {
  try {
    return interpreter.ride(ride);
  } on Object {
    return const RideDerived.error();
  }
}

/// 방문도 같다. 해석하지 못한 방문은 날짜와 묶음이 없는 채로 남는다.
VisitDerived interpretVisitIsolated(RecordInterpreter interpreter, Visit visit) {
  try {
    return interpreter.visit(visit);
  } on Object {
    return const VisitDerived();
  }
}
