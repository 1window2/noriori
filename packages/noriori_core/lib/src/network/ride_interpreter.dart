import '../date/date_rules.dart';
import '../date/date_span.dart';
import '../date/period.dart';
import '../ids.dart';
import '../records/derived.dart';
import '../records/record.dart';
import 'leg_line.dart';
import 'network.dart';
import 'network_data.dart';
import 'route_resolver.dart';

/// 저장과 재해석이 함께 쓰는 해석 (ARCHITECTURE §3.4). 입력에서 파생 값만 만든다.
final class RideInterpreter implements RecordInterpreter {
  RideInterpreter(this.network) : _resolver = RouteResolver(network);

  final Network network;
  final RouteResolver _resolver;

  static const _order = [
    ResolveStatus.ok,
    ResolveStatus.partial,
    ResolveStatus.needsInput,
    ResolveStatus.unknownRef,
    ResolveStatus.invalid,
  ];

  /// 기록의 구간마다 펼친 결과. 구간 끄기가 경로를 나누려고 쓴다.
  ///
  /// 구간이 가리키는 노선 ID도 redirect로 본다: 노선이 묘비면 invalid, 나뉘었으면 needs_input이다. 계통·역 ID는 [RouteResolver]가 옮겨 읽는다.
  /// 저장된 기록의 ID는 고치지 않는다 (DESIGN §2.10).
  ///
  /// [siblings]가 거짓이면 끝 역이 그날 서지 않을 때 같은 역의 다른 노드로 읽지 않는다([RouteResolver.record]).
  List<Expansion> expansions(Ride ride, {bool siblings = true}) {
    final raw = ride.dateInput;
    final input = raw == null ? null : DateSpan.parse(raw);
    return [
      for (final leg in ride.legs)
        RouteResolver.redirectStop([network.resolveId(leg.lineId)]) ??
        _resolver.record(
          leg.routeId,
          leg.fromNode,
          leg.toNode,
          date: input,
          direction: leg.direction,
          asOf: leg.resolveAsOf == null ? null : DateSpan.parse(leg.resolveAsOf!),
          resolveUnknown: leg.resolveUnknown,
          askDirection: true,
          stored: true,
          siblings: siblings,
        ),
    ];
  }

  /// 구간의 두 끝이 실제로 읽힌 노드. 나뉜 역·옮긴 역은 저장된 노드와 다를 수 있다. 펼치지 못한 구간은 이 판의 ID로 옮겨 읽은 저장값이다.
  (String, String) _ends(RideLeg leg, Expansion expansion) => expansion.saved && expansion.nodes.isNotEmpty
      ? (expansion.nodes.first, expansion.nodes.last)
      : (_id(leg.fromNode), _id(leg.toNode));

  /// 구간마다 따로 해석한다 (DESIGN §2.8 구간별 해석).
  ///
  /// - 풀지 못한 구간만 그 자리에 제 상태로 남고, 나머지는 칸·거리를 그대로 갖는다. 기록은 `partial`이다. 한 구간도 풀지 못하면 가장 나쁜
  ///   구간의 상태가 기록의 상태다.
  /// - 날짜가 맞지 않는 구간만 날짜 모름으로 센다. 맞는 구간이 하나라도 있으면 기록은 날짜를 지킨다.
  @override
  RideDerived ride(Ride ride) {
    final raw = ride.dateInput;
    final input = raw == null ? null : DateSpan.parse(raw);
    var worst = ResolveStatus.ok;
    final expansions = this.expansions(ride);
    for (final expansion in expansions) {
      if (_order.indexOf(expansion.status) > _order.indexOf(worst)) worst = expansion.status;
    }
    final alive = expansions.any((e) => e.saved);
    final status = alive && worst != ResolveStatus.ok ? ResolveStatus.partial : worst;
    // 통계의 「확인 필요」 합계가 기록을 다시 펼치지 않게 캐시에 함께 싣는다 (9회차 점검 B09)
    final pending = status == ResolveStatus.ok ? 0 : expansions.fold(0, (sum, e) => sum + e.pendingMeters);
    if (expansions.isNotEmpty && !alive) return RideDerived(status: status, pendingMeters: pending);
    // 입력과 멤버십, 정차 기간의 교집합이 비면 날짜 모름이다 (DESIGN §2.8 J). 구간마다 본다
    final day = network.rideDate(input);
    final fits = [
      for (final (i, expansion) in expansions.indexed)
        day != null && expansion.saved && !expansion.demoted && _fits(ride, day, expansions, only: {i}),
    ];
    final onDay = {for (final (i, fit) in fits.indexed) if (fit) i};
    final offDay = {for (final (i, expansion) in expansions.indexed) if (expansion.saved && !fits[i]) i};
    final dated = onDay.isEmpty && expansions.isNotEmpty ? null : day;
    // 한 기록은 한날이라 날짜가 맞는 구간들의 범위는 함께 줄인다. 날짜 모름으로 세는 구간들도 저희끼리 그렇다
    final hi = _effectiveHi(ride, dated, expansions, only: dated == null || expansions.isEmpty ? null : onDay);
    final loose = dated == null || offDay.isEmpty ? null : (lo: null, hi: _effectiveHi(ride, null, expansions, only: offDay));
    final legs = <LegDerived>[];
    final edges = <EdgeHit>[];
    final nodes = <String, ({NodeRole role, String hi})>{};
    // 환승한 역도 이 판의 ID로 옮겨 견준다(펼친 경로의 노드는 옮겨 읽은 ID다)
    final transfers = {for (final node in ride.transferNodes) _id(node)};
    for (final (i, leg) in ride.legs.indexed) {
      final (from, to) = _ends(leg, expansions[i]);
      if (transfers.contains(_id(leg.fromNode))) transfers.add(from);
      if (transfers.contains(_id(leg.toNode))) transfers.add(to);
    }
    var meters = 0;
    for (final (index, expansion) in expansions.indexed) {
      if (!expansion.saved) {
        final leg = ride.legs[index];
        legs.add(LegDerived(
          seq: legs.length,
          input: index,
          lineId: LineId(_id(leg.lineId)),
          routeId: RouteId(_id(leg.routeId)),
          km10: 0,
          status: expansion.status,
        ));
        continue;
      }
      final demoted = dated != null && !fits[index];
      final range = demoted ? loose : null;
      final legDay = demoted ? null : dated;
      // 탑승 거리는 유효 날짜 범위의 끝 날 km다. 날짜 모름이면 지금 km다 (DESIGN §2.8 C)
      final kmDay = legDay == null ? null : DateSpan.parse(hi);
      // 구간마다 그날 노선의 그날 길이다
      if (expansion.meters != null) {
        meters += expansion.legs.fold(0, (sum, leg) => sum + network.metersOf(leg.edges, lineId: leg.lineId, date: kmDay));
      }
      for (final leg in expansion.legs) {
        final seq = legs.length;
        final shown = shownLineOf(
          network,
          leg.lineId,
          leg.routeId,
          {for (final edge in leg.edges) ...[network.edges[edge]!.from, network.edges[edge]!.to]},
          legDay,
        );
        legs.add(LegDerived(
          seq: seq,
          input: index,
          lineId: LineId(leg.lineId),
          routeId: RouteId(leg.routeId),
          km10: km10(network.metersOf(leg.edges, lineId: leg.lineId, date: kmDay)),
          shownLineId: shown == leg.lineId ? null : LineId(shown),
          status: expansion.status,
          demoted: demoted,
        ));
        for (final edge in leg.edges) {
          edges.add(EdgeHit(
            edge: network.edges[edge]!.n,
            legSeq: seq,
            unitOn: network.unitOf(leg.lineId, edge, carryover: true)?.n ?? 0,
            unitOff: network.unitOf(leg.lineId, edge, carryover: false)?.n ?? 0,
            range: range,
          ));
        }
      }
      final path = expansion.nodes;
      final route = _id(ride.legs[index].routeId);
      final legHi = range?.hi ?? hi;
      for (final (at, node) in path.indexed) {
        final first = index == 0 && at == 0;
        final last = index == expansions.length - 1 && at == path.length - 1;
        // leg 경계는 갈아탄 곳이 아니다. 같은 열차로 지나간 역은 `transfer_nodes`에 없다.
        // 그 노선 계통이 구조상 서지 않는 노드(분기점·신호장)는 깃발이 켜져 있어도 내림이 아니다 (DESIGN §2.8 해석 규칙)
        final alighted = ((first && ride.fromAlighted) || (last && ride.toAlighted) || transfers.contains(node)) &&
            _endOk(expansion, route, node);
        final was = nodes[node];
        nodes[node] = (
          role: alighted ? NodeRole.alighted : was?.role ?? NodeRole.passed,
          hi: was == null ? legHi : earlier(legHi, was.hi),
        );
      }
    }
    return RideDerived(
      status: status,
      date: dated?.raw,
      km10: km10(meters),
      effectiveLo: dated?.lo,
      effectiveHi: hi,
      pendingMeters: pending,
      legs: legs,
      edges: edges,
      nodes: [
        for (final MapEntry(:key, :value) in nodes.entries)
          NodeHit(node: NodeId(key), role: value.role, effectiveHi: value.hi == hi ? null : value.hi),
      ],
    );
  }

  /// 기록의 두 끝이 그 노선 계통에서 설 수 있는 노드인가 (DESIGN §2.8 해석 규칙). 날짜와 무관한 구조 판정이다.
  /// 거짓인 끝은 승하차 깃발이 켜져 있어도 통과로 해석한다. 기록 수정의 승하차 스위치와 「양 끝 승하차로」가 쓴다.
  ({bool from, bool to}) endStops(Ride ride) {
    if (ride.legs.isEmpty) return (from: true, to: true);
    final expansions = this.expansions(ride);
    final first = ride.legs.first;
    final last = ride.legs.last;
    return (
      from: _endOk(expansions.first, _id(first.routeId), _ends(first, expansions.first).$1, fallbackLine: first.lineId),
      to: _endOk(expansions.last, _id(last.routeId), _ends(last, expansions.last).$2, fallbackLine: last.lineId),
    );
  }

  /// [node]가 그 구간의 노선 계통 어딘가에서 서는 노드인가. 그 계통들에 [node]의 행이 하나도 없으면(판단할 근거가 없음) 참이다.
  ///
  /// 노선 ID는 저장된 값이 아니라 펼친 결과(이관 반영)의 노선을 이 판의 ID로 옮겨 읽은 값이다 (DESIGN §2.8 해석 규칙).
  /// 펼치지 못한 구간만 저장된 노선 ID를 옮겨 읽는다. 계통 찾기는 `_endStops`와 같다(그 노선의 모든 계통 + 구간의 계통).
  bool _endOk(Expansion expansion, String route, String node, {String? fallbackLine}) {
    final lines = expansion.legs.isNotEmpty
        ? {for (final leg in expansion.legs) _id(leg.lineId)}
        : {if (fallbackLine != null) _id(fallbackLine)};
    final routes = {for (final line in lines) ...network.routesOfLine(line), route};
    return network.hasStopRow(routes, node) || !network.hasRow(routes, node);
  }

  /// 입력한 날에 그 구간을 탈 수 없는가 (DESIGN §2.8 J, ARCHITECTURE §3.4).
  ///
  /// 폐지 뒤, 개업 전, 운휴, 정차하지 않는 역, 그날 한 방향 운행·정차로 막힌 방향, 범위 날짜에서 유효 범위가 비는 경우다. 저장과 날짜 수정은
  /// 참이면 경고하고 저장하지 않는다. 기준일 이전은 기록 범위 밖이라 거짓이다. 날짜 없이도 경로가 없으면
  /// 날짜 탓이 아니므로 거짓이다. 구간마다 본다: 풀지 못한 구간이 섞여도 나머지 구간이 그날과 맞지 않으면 참이다.
  bool unridable(Ride ride) {
    final raw = ride.dateInput;
    final day = raw == null ? null : network.rideDate(DateSpan.parse(raw));
    if (day == null) return false;
    final expansions = this.expansions(ride, siblings: false);
    final saved = {for (final (i, e) in expansions.indexed) if (e.saved) i};
    if (expansions.any((e) => e.demoted || e.reason == ExpandReason.oneWay || e.reason == ExpandReason.stopDirection)) return true;
    return saved.isNotEmpty && !_fits(ride, day, expansions, only: saved);
  }

  /// 두 끝이 탑승일에 내리고 탈 수 있던 역인가. 구조([endStops])가 아니라 그날의 정차를 본다: 그날 아직 열지 않았거나 닫혀 있던 역이면 거짓이다.
  /// 승하차를 켜면 그 기록이 [unridable]이 되는 끝이다. 날짜를 모르거나 승하차와 상관없이 탈 수 없는 기록이면 둘 다 참이다.
  ({bool from, bool to}) endsOpen(Ride ride) {
    bool open({required bool from, required bool to}) => !unridable(ride.edited(
          dateInput: ride.dateInput,
          times: ride.times,
          trainName: ride.trainName,
          carNo: ride.carNo,
          note: ride.note,
          fromAlighted: from,
          toAlighted: to,
        ));
    if (ride.legs.isEmpty || ride.dateInput == null || !open(from: false, to: false)) return (from: true, to: true);
    return (from: open(from: true, to: false), to: open(from: false, to: true));
  }

  /// 입력과 멤버십, 정차 기간의 교집합이 있는가.
  /// [only]를 주면 그 자리의 구간만 본다.
  bool _fits(Ride ride, DateSpan date, List<Expansion> expansions, {Set<int>? only}) =>
      _effectiveHi(ride, date, expansions, only: only).compareTo(date.lo) >= 0 && !_beforeStop(ride, date, expansions, only: only);

  @override
  VisitDerived visit(Visit visit) {
    final raw = visit.dateInput;
    final date = raw == null ? null : network.rideDate(DateSpan.parse(raw));
    return VisitDerived(date: date?.raw, groupId: network.data.nodeGroups[_id(visit.nodeId)]);
  }

  /// 유효 날짜 범위의 끝 (DESIGN §2.8 J). 날짜가 없는 기록만 등록일을 상한으로 쓴다.
  /// [only]를 주면 그 자리의 구간(과 그 구간에 붙은 승하차 끝)만 본다.
  String _effectiveHi(Ride ride, DateSpan? date, List<Expansion> expansions, {Set<int>? only}) {
    var hi = date?.hi ?? jstDate(ride.createdAt);
    void cap(String? end) {
      if (end == null || end.compareTo(DateSpan.maxDate) >= 0) return;
      final last = dayBefore(end);
      if (last.compareTo(hi) < 0) hi = last;
    }

    for (final (i, expansion) in expansions.indexed) {
      if (only != null && !only.contains(i)) continue;
      for (final leg in expansion.legs) {
        for (final edge in leg.edges) {
          final rows = network.attrsOf(edge, leg.lineId);
          if (rows.isNotEmpty) cap(_latestEnd(rows.map((row) => row.period)));
        }
      }
    }
    for (final stops in _endStops(ride, expansions, only: only)) {
      cap(_latestEnd(stops.map((stop) => stop.period)));
    }
    return hi;
  }

  /// 기간들 가운데 가장 늦은 끝. 끝이 없는 기간은 영업 중이다.
  String _latestEnd(Iterable<NetPeriod> periods) => periods.map((period) => period.toHi).reduce(later);

  /// 입력한 날에 아직 개업하지 않았거나 정차 기간 사이라 서지 않은 승하차역이 있는가.
  bool _beforeStop(Ride ride, DateSpan date, List<Expansion> expansions, {Set<int>? only}) => _endStops(ride, expansions, only: only).any(
        (stops) => stops.every((stop) {
          return stateOfPeriod(date, stop.period) == PeriodState.before || inStopGap(date, stop);
        }),
      );

  /// 승하차한 끝의 정차 행. 잘린 끝은 통과라 보지 않는다.
  ///
  /// 이관 뒤 날짜로 옛 노선 화면에서 고르면 그날 맡은 노선으로 펼쳐지므로 그 노선에서 찾는다.
  Iterable<List<NetStop>> _endStops(Ride ride, List<Expansion> expansions, {Set<int>? only}) sync* {
    List<NetStop> rows(String? lineId, String route, String node) {
      List<NetStop> on(Iterable<String> ids) => [
            for (final id in ids)
              for (final stop in network.stops(id))
                if (stop.isStop && stop.node == node) stop,
          ];
      final found = lineId == null ? const <NetStop>[] : on(network.routesOfLine(lineId));
      return found.isNotEmpty ? found : on([route]);
    }

    if (ride.fromAlighted && (only == null || only.contains(0))) {
      final leg = ride.legs.first;
      final found = rows(expansions.first.legs.firstOrNull?.lineId, _id(leg.routeId), _ends(leg, expansions.first).$1);
      if (found.isNotEmpty) yield found;
    }
    if (ride.toAlighted && (only == null || only.contains(expansions.length - 1))) {
      final leg = ride.legs.last;
      final found = rows(expansions.last.legs.lastOrNull?.lineId, _id(leg.routeId), _ends(leg, expansions.last).$2);
      if (found.isNotEmpty) yield found;
    }
  }
}

/// 기록에 저장된 ID를 이 판에서 읽을 ID로(redirect가 없거나 옮길 수 없으면 그대로).
extension on RideInterpreter {
  String _id(String id) => network.resolveId(id).id;
}

/// 미터를 0.1km로. 표시용 값이고 계산은 미터로 한다.
int km10(int meters) => (meters + 50) ~/ 100;
