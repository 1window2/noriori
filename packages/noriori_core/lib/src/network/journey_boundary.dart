import '../date/date_span.dart';
import '../date/period.dart';
import 'journey_finder.dart';
import 'network.dart';
import 'network_data.dart';
import 'route_resolver.dart';
import 'selector.dart';

/// 한 번에 기록에서 두 구간이 맞닿는 경계의 판정 (DESIGN §6.1, v1.0.5 설계 §3).
enum BoundaryKind {
  /// P: 같은 노드에서 내리거나 탈 수 없다(분기점·신호장·그날 안 섬·한 방향 정차). 앉은 채 지났다.
  passed,

  /// S: 운행 계통 표가 두 구간을 한 열차로 적는다.
  service,

  /// C: 그날 직통할 수 있는 선로 연결이 있다(route_link continue·branch, 방향이 맞음).
  through,

  /// R: 선로는 이어지나 방향을 바꿔야 한다(스위치백·반대쪽 분기).
  reversal,

  /// U: 판정할 근거가 없다.
  unknown,

  /// X: 연결이 환승(transfer)뿐이다. 궤간·분리 개업 등으로 직통할 수 없다.
  cut,

  /// W: 다른 노드로 걸어서 갈아탔다.
  walk,
}

/// 경계 하나의 판정. [toggle]이면 화면이 「내려서 환승」 스위치를 단다.
final class BoundaryCall {
  const BoundaryCall(this.kind);

  final BoundaryKind kind;

  /// 사용자가 고를 수 있는가. P·W·X는 물리적으로 확실해 고정이다.
  bool get toggle => switch (kind) {
        BoundaryKind.passed || BoundaryKind.walk || BoundaryKind.cut => false,
        _ => true,
      };

  /// 직통 근거가 있다(S·C·R). 화면이 스위치 옆에 「직통 가능」을 작게 적는다.
  bool get through => switch (kind) {
        BoundaryKind.service || BoundaryKind.through || BoundaryKind.reversal => true,
        _ => false,
      };

  /// 처음 값. 스위치가 뜨는 경계는 모두 「내려서 환승」 켜짐이다(사용자 결정 2026-12-21, v1.0.5 설계 §12.1).
  /// 통과 고정만 꺼짐이고 환승 고정은 켜짐이다.
  bool get defaultAlighted => kind != BoundaryKind.passed;

  @override
  bool operator ==(Object other) => other is BoundaryCall && other.kind == kind;

  @override
  int get hashCode => kind.hashCode;

  @override
  String toString() => 'BoundaryCall(${kind.name})';
}

/// 날짜 [day]에 기간 [period]가 걸칠 수 있는가. 날짜 모름이면 늘 참이다. 범위 날짜는 하나라도 겹치면 참이라
/// 고정(P·W·X)은 기간 전체에서 확실할 때만 일어난다.
bool _possible(DateSpan? day, NetPeriod period) => day == null || stateOfPeriod(day, period).possible;

/// 선로 연결 없이 정할 수 있는 판정(P·S). 없으면 null이다. 화면은 연결을 읽는 동안 이것만으로 경계를 보인다.
///
/// [dated]가 거짓이면(날짜 모름, [Journey.dated]) [day]는 길을 찾은 망의 날일 뿐이다. 통과 고정의 정차는 날짜 없이
/// 구조로 본다. 오늘의 정차 공백으로 통과를 잠그지 않는다 (v1.0.5 설계 §13.4).
BoundaryCall? judgeBoundaryEarly(Network net, JourneyLeg a, JourneyLeg b, {required DateSpan? day, bool dated = true}) {
  final x = a.to;
  final y = b.from;
  final stopDay = dated ? day : null;
  if (x == y) {
    final (:arrive, :depart) = _stopWays(net, a, b, day);
    if (!net.stopsOn(a.routeId, x, stopDay, departing: false, direction: arrive) ||
        !net.stopsOn(b.routeId, y, stopDay, departing: true, direction: depart)) {
      return const BoundaryCall(BoundaryKind.passed);
    }
  }
  if (_inService(net, a, b, day)) return const BoundaryCall(BoundaryKind.service);
  return null;
}

/// 경계 판정 (v1.0.5 설계 §3.3). [linksA]·[linksB]는 두 계통의 선로 연결(`PackReader.routeLinks`)이다.
/// 날짜 모름(null)이면 승계 표 연결까지 넣어 읽는다(구멍 6). [dated]는 [judgeBoundaryEarly]와 같다.
BoundaryCall judgeBoundary(
  Network net,
  JourneyLeg a,
  JourneyLeg b, {
  required List<SelectorLink> linksA,
  required List<SelectorLink> linksB,
  required DateSpan? day,
  bool dated = true,
}) {
  final early = judgeBoundaryEarly(net, a, b, day: day, dated: dated);
  if (early != null) return early;
  final x = a.to;
  final y = b.from;
  final lineA = net.routes[a.routeId]?.lineId ?? a.lineId;
  final lineB = net.routes[b.routeId]?.lineId ?? b.lineId;
  final pathA = _path(net, a, day);
  final pathB = _path(net, b, day);
  final (:sideA, :sideB) = _sides(net, a, b, day, pathA, pathB);

  Set<int> seqsAt(String route, String node) => {
        for (final stop in net.stops(route))
          if (stop.node == node && _possible(day, stop.period)) stop.seq,
      };
  final seqsA = seqsAt(a.routeId, x);
  final seqsB = seqsAt(b.routeId, y);
  // 같은 노드면 상대 노드가 비어 있어야 하고, 다른 노드면 상대 노드가 건너편이어야 한다
  bool nodeOk(SelectorLink r, String mine, String theirs) => mine == theirs ? r.otherNode == null : r.otherNode == theirs;
  // 상대 계통(other_route_id)은 보지 않는다. 같은 노선의 어느 계통으로든 이어지면 된다
  final rowsA = [
    for (final r in linksA)
      if (seqsA.contains(r.seq) && r.otherLineId == lineB && !r.midway && _possible(day, r.period) && nodeOk(r, x, y)) r,
  ];
  final rowsB = [
    for (final r in linksB)
      if (seqsB.contains(r.seq) && r.otherLineId == lineA && !r.midway && _possible(day, r.period) && nodeOk(r, y, x)) r,
  ];
  bool joins(SelectorLink r) => r.kind == 'continue' || r.kind == 'branch';
  final joinA = rowsA.where(joins).toList();
  final joinB = rowsB.where(joins).toList();
  // 방향을 모르면(그날 순번 없음) 분기 자리는 보지 않고 다음 정차역만 본다
  bool okA(SelectorLink r) => (r.side == null || sideA == null || r.side == sideA) && (r.nextStop == null || pathB.contains(r.nextStop));
  bool okB(SelectorLink r) =>
      (r.side == null || sideB == null || r.side == _flip(sideB)) && (r.nextStop == null || pathA.contains(r.nextStop));
  final reversal = [...rowsA, ...rowsB].any((r) => r.reverseSpans.any((span) => _possible(day, span.period)));

  if (reversal || joinA.any(okA) || joinB.any(okB)) return const BoundaryCall(BoundaryKind.through);
  if (joinA.isNotEmpty || joinB.isNotEmpty) return const BoundaryCall(BoundaryKind.reversal);
  if (x != y) return const BoundaryCall(BoundaryKind.walk);
  if ([...rowsA, ...rowsB].any((r) => r.kind == 'transfer')) return const BoundaryCall(BoundaryKind.cut);
  return const BoundaryCall(BoundaryKind.unknown);
}

/// 운행 계통 표가 두 구간을 이어 적는가. 어느 쪽 차례로 적었든 본다.
bool _inService(Network net, JourneyLeg a, JourneyLeg b, DateSpan? day) {
  for (final service in net.data.services) {
    for (final edition in service.editions) {
      if (!_possible(day, edition.period)) continue;
      final parts = edition.parts;
      for (var k = 0; k + 1 < parts.length; k++) {
        final p = parts[k];
        final q = parts[k + 1];
        if ((p.routeId == a.routeId && p.to == a.to && q.routeId == b.routeId && q.from == b.from) ||
            (p.routeId == b.routeId && p.to == b.from && q.routeId == a.routeId && q.from == a.to)) {
          return true;
        }
      }
    }
  }
  return false;
}

/// 구간이 지나는 노드. 펼치지 못하면 두 끝만이다.
List<String> _path(Network net, JourneyLeg leg, DateSpan? day) {
  final nodes = RouteResolver(net).record(leg.routeId, leg.from, leg.to, date: day).nodes;
  return nodes.length >= 2 ? nodes : [leg.from, leg.to];
}

/// 경계 앞뒤 열차의 계통 순서 방향(`seq_up`·`seq_down`). 정차 판정(한 방향 정차)이 쓴다. 모르면 null이다.
({String? arrive, String? depart}) _stopWays(Network net, JourneyLeg a, JourneyLeg b, DateSpan? day) {
  final pathA = _path(net, a, day);
  final pathB = _path(net, b, day);
  final (:up, :down) = _ups(net, a, b, day, pathA, pathB);
  return (
    arrive: up == null ? null : (up ? seqUp : seqDown),
    depart: down == null ? null : (down ? seqUp : seqDown),
  );
}

/// 앞 구간이 경계로 들어올 때·뒤 구간이 경계를 떠날 때 순번이 커지는가. 그날 순번을 모르면 null이다.
///
/// 고리 계통(같은 노드가 두 번 나옴, 닫힌 고리의 이음매)에서는 경계 노드의 순번이 둘이다. 바로 앞·뒤 이웃 노드의
/// 순번에 가까운 쪽을 경계 순번으로 고른다. 첫 행만 읽으면 방향이 뒤집힌다.
({bool? up, bool? down}) _ups(Network net, JourneyLeg a, JourneyLeg b, DateSpan? day, List<String> pathA, List<String> pathB) {
  final sx = net.seqAt(a.routeId, a.to, day, near: net.seqAt(a.routeId, pathA[pathA.length - 2], day));
  final sy = net.seqAt(b.routeId, b.from, day, near: net.seqAt(b.routeId, pathB[1], day));
  final before = sx == null ? null : net.seqAt(a.routeId, pathA[pathA.length - 2], day, near: sx);
  final after = sy == null ? null : net.seqAt(b.routeId, pathB[1], day, near: sy);
  return (
    up: sx == null || before == null ? null : before < sx,
    down: sy == null || after == null ? null : after > sy,
  );
}

/// 선로 연결의 분기 자리 이름(`up`·`down`). 순번이 커지는 쪽이 `down`이다 (v1.0.5 설계 §11.1).
/// [sideA]는 앞 구간이 경계에서 나아갈 쪽, [sideB]는 뒤 구간이 경계에서 떠나는 쪽이다.
({String? sideA, String? sideB}) _sides(
    Network net, JourneyLeg a, JourneyLeg b, DateSpan? day, List<String> pathA, List<String> pathB) {
  final (:up, :down) = _ups(net, a, b, day, pathA, pathB);
  return (
    sideA: up == null ? null : (up ? 'down' : 'up'),
    sideB: down == null ? null : (down ? 'down' : 'up'),
  );
}

String _flip(String side) => side == 'up' ? 'down' : 'up';
