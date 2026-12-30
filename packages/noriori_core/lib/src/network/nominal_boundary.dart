import '../date/date_span.dart';
import '../date/period.dart';
import 'journey_boundary.dart';
import 'journey_finder.dart';
import 'leg_marks.dart';
import 'named_trains.dart';
import 'network.dart';
import 'network_data.dart';
import 'route_resolver.dart';
import 'service_course.dart';

// 법적 노선이 서류로만 나뉘는 경계 (DESIGN §6.1 「명목상 경계」). 伊予鉄道 西堀端는 城南線과 大手町線의 끝이지만 모든 전차가 그대로 지나 달린다.
// 거기서 「내려서 환승함」을 물을 까닭이 없어 화면이 스위치를 숨긴다. 저장하는 값은 바뀌지 않는다.

/// 경로 [journey]에서 스위치를 숨겨도 되는 경계들. 역이나 노선을 따로 적지 않고 그날의 자료로만 정한다. 다음이 모두 참일 때만이다.
///
/// 1. 운행 계통이 그날 확실히 이어 달리는 경계(S)이고, 처음 값과 지금 값([alighted])이 모두 꺼짐이다. 이관 이음매와 열차를 바꿔 탄 자리는 아니다.
///    앞뒤 구간에 서로 다른 계통을 골랐으면([picks]) 갈아탄 것일 수 있어 보인다.
/// 2. 두 노선 모두 그날 선로가 그 역에서 더 나가지 않는다.
/// 3. 경계 앞뒤의 칸을 달리며 그 역에 서는 모든 계통과 직통 띠가 이 경계를 그대로 이어 달린다.
/// 4. 그 역에서 시작하거나 끝나는 계통·띠·애칭 열차가 없다. 고리 계통의 이음매는 끝이 아니다. 애칭 열차는 모든 시기를 본다.
/// 5. 두 노선에서 그날 다니는 칸을 계통 표가 모두 덮는다. 덮지 않은 칸이 있으면 표에 없는 열차가 거기서 되돌 수 있다.
///
/// 길을 찾은 날이 없으면(모든 날의 망) 하나도 숨기지 않는다.
Set<int> nominalBoundaries(Network network, Journey journey, List<BoundaryCall> calls,
    {required List<bool> alighted, List<String?> picks = const []}) {
  final day = journey.day;
  if (day == null || !calls.any((call) => call.kind == BoundaryKind.service)) return const {};
  late final initial = defaultAlightedFlags(network, journey, calls);
  String? pick(int leg) => leg < picks.length ? picks[leg] : null;
  bool parted(int i) => pick(i) != null && pick(i + 1) != null && pick(i) != pick(i + 1);
  late final table = _DayTable.of(network, day);
  return {
    for (final (i, call) in calls.indexed)
      if (call.kind == BoundaryKind.service && call.seam == null && !call.trainChange && !alighted[i] && !parted(i) && !initial[i])
        if (table.nominal(_steps(network, journey, i).last, _steps(network, journey, i + 1).first, journey.legs[i], journey.legs[i + 1])) i,
  };
}

List<CourseStep> _steps(Network network, Journey journey, int i) {
  final leg = journey.legs[i];
  final edges = i < journey.edges.length && journey.edges[i].isNotEmpty
      ? journey.edges[i]
      : RouteResolver(network).recordLeg(leg, date: journey.dated ? journey.day : null).edges;
  return courseSteps(network, leg.routeId, leg.from, edges);
}

/// 그날의 계통 표. 물은 노선의 계통만 펼치고 기억한다.
final class _DayTable {
  _DayTable(this.network, this.day);

  static final _memo = Expando<Map<(String, String), _DayTable>>('nominal boundaries');

  /// 기억하는 날 수.
  static const _kept = 4;

  static _DayTable of(Network network, DateSpan day) {
    final kept = _memo[network] ??= {};
    final key = (day.lo, day.hi);
    final found = kept.remove(key) ?? _DayTable(network, day);
    kept[key] = found;
    while (kept.length > _kept) {
      kept.remove(kept.keys.first);
    }
    return found;
  }

  final Network network;
  final DateSpan day;

  /// 물은 경계의 답. 한 칸을 두 노선이 함께 쓰면 칸과 역이 같아도 노선마다 답이 다르다.
  final _answers = <(String, String, String, String, String, String), bool>{};
  final _courses = Map<NetServiceEdition, ServiceCourse>.identity();

  /// 그날일 수 있는 계통의 판과 직통 띠. `sure`는 그날 다닌 것이 확실한 계통이다.
  late final List<({NetServiceEdition edition, bool closed, bool sure})> _runs = [
    for (final service in network.data.services)
      for (final edition in service.editions)
        if (stateOfPeriod(day, edition.period) case final state when state.possible)
          (edition: edition, closed: service.closed, sure: state == PeriodState.yes),
    for (final c in network.data.corridors)
      if (stateOfPeriod(day, c.period).possible)
        (edition: NetServiceEdition(period: c.period, parts: c.parts, stops: c.stops), closed: false, sure: false),
  ];

  late final Map<String, List<({NetServiceEdition edition, bool closed, bool sure})>> _byRoute = () {
    final out = <String, List<({NetServiceEdition edition, bool closed, bool sure})>>{};
    for (final run in _runs) {
      for (final route in {for (final part in run.edition.parts) part.routeId}) {
        (out[route] ??= []).add(run);
      }
    }
    return out;
  }();

  /// 열차가 시작하거나 끝나는 역 묶음.
  late final Set<String> _ends = {
    for (final (:edition, :closed, sure: _) in _runs)
      if (edition.parts.isNotEmpty && !(closed && network.sameStation(edition.parts.first.from, edition.parts.last.to))) ...[
        network.groupOf(edition.parts.first.from),
        network.groupOf(edition.parts.last.to),
      ],
    ..._trainEnds[network] ??= {
      for (final train in network.data.trains)
        for (final edition in train.editions)
          for (final path in edition.paths)
            if (path.parts.isNotEmpty)
              if (trainEnds(path) case (:final from, :final to)) ...[network.groupOf(from), network.groupOf(to)],
    },
  };
  static final _trainEnds = Expando<Set<String>>('named train ends');

  /// 앞 구간의 마지막 칸 [arrive]와 뒤 구간의 첫 칸 [depart] 사이가 서류로만 나뉜 경계인가 ([nominalBoundaries]의 2~5).
  bool nominal(CourseStep arrive, CourseStep depart, JourneyLeg a, JourneyLeg b) =>
      _answers.putIfAbsent((arrive.edge, depart.edge, a.to, b.from, a.lineId, b.lineId), () {
        final here = {...network.stationNodes(a.to), ...network.stationNodes(b.from)};
        return _terminal(a.lineId, here, arrive.edge) &&
            _terminal(b.lineId, here, depart.edge) &&
            !_ends.contains(network.groupOf(a.to)) &&
            _allThrough(arrive.edge, depart.edge, here) &&
            _covered(a.lineId) &&
            _covered(b.lineId);
      });

  bool _open(String route, String edge) => network.edgeOwned(route, edge, day, passSuspended: true).ridable;

  /// 노선 [line]의 선로가 역 [here]에서 칸 [edge] 말고는 나가지 않는다.
  bool _terminal(String line, Set<String> here, String edge) => network.routesOfLine(line).every((route) => network
      .hops(route)
      .every((hop) => hop.edge == edge || !(here.contains(hop.a) || here.contains(hop.b)) || !_open(route, hop.edge)));

  Iterable<({NetServiceEdition edition, bool closed, bool sure})> _over(String edge) =>
      {for (final route in network.routesOfEdge(edge)) ...?_byRoute[route]};

  ServiceCourse _courseOf(NetServiceEdition edition, bool closed) =>
      _courses.putIfAbsent(edition, () => ServiceCourse.of(network, edition, day, closed: closed));

  /// 칸 [x]나 [y]를 달리며 역 [here]에 서는 열차가 모두 그 역에서 한 칸에서 다른 칸으로 곧장 이어 달린다. 어느 방향이든 본다.
  bool _allThrough(String x, String y, Set<String> here) {
    for (final (:edition, :closed, sure: _) in {..._over(x), ..._over(y)}) {
      if (edition.stops != null && !here.any(edition.halts)) continue;
      final course = _courseOf(edition, closed);
      final steps = course.steps;
      for (final (at, step) in steps.indexed) {
        if (step.edge != x && step.edge != y) continue;
        // 역으로 들어오는 칸이면 다음 칸, 나가는 칸이면 앞 칸이 건너편이다
        final next = at + (here.contains(step.from) ? -1 : 1);
        if (!course.loops && (next < 0 || next >= steps.length)) return false;
        if (steps[next % steps.length].edge != (step.edge == x ? y : x)) return false;
      }
    }
    return true;
  }

  final _full = <String, bool>{};

  /// 노선 [line]에서 그날 다니는 칸이 모두 그날 다닌 것이 확실한 계통의 칸이다.
  bool _covered(String line) => _full.putIfAbsent(line, () {
        final cells = {
          for (final route in network.routesOfLine(line))
            for (final hop in network.hops(route)) if (_open(route, hop.edge)) hop.edge,
        };
        final served = {
          for (final (:edition, :closed, sure: _) in {for (final cell in cells) ..._over(cell).where((run) => run.sure)})
            for (final step in _courseOf(edition, closed).steps) step.edge,
        };
        return served.containsAll(cells);
      });
}
