import '../date/date_span.dart';
import '../date/period.dart';
import 'network.dart';
import 'network_data.dart';
import 'service_splitter.dart';

/// 열차가 지나는 칸 하나: 계통 [route]의 칸 [edge]를 노드 [from]에서 떠나 지난다.
typedef CourseStep = ({String route, String edge, String from});

/// 계통 [route]의 칸 [edges]를 [from]에서 타는 차례와 방향으로. 저장 기록에서 펼친 칸은 계통 차례일 수 있다.
List<CourseStep> courseSteps(Network network, String route, String from, List<String> edges) {
  if (edges.isEmpty) return const [];
  final first = network.edges[edges.first]!;
  final out = <CourseStep>[];
  var at = from;
  for (final id in first.from == from || first.to == from ? edges : edges.reversed) {
    out.add((route: route, edge: id, from: at));
    final edge = network.edges[id]!;
    at = edge.from == at ? edge.to : edge.from;
  }
  return out;
}

/// 운행 계통의 한 판이 달리는 칸 열. 판에 적힌 차례다.
final class ServiceCourse {
  const ServiceCourse(this.steps, {required this.loops});

  /// 판 [edition]을 [day]의 선로로 편 것. [closed]는 고리 계통인가([NetService.closed])다. 고리 계통도 두 끝이 다른 역이던 때의 판은 고리가 아니다.
  factory ServiceCourse.of(Network network, NetServiceEdition edition, DateSpan? day, {required bool closed}) {
    final splitter = ServiceSplitter(network);
    final parts = edition.parts;
    return ServiceCourse(
      [for (final part in parts) ...courseSteps(network, part.routeId, part.from, splitter.expandPart(part, day, edition).edges)],
      loops: closed && parts.isNotEmpty && network.sameStation(parts.first.from, parts.last.to),
    );
  }

  final List<CourseStep> steps;

  /// 끝에서 처음으로 이어 달린다.
  final bool loops;

  /// 열차가 [ride]의 칸을 그 차례와 방향 그대로, 사이에 다른 칸을 지나지 않고 달리는가. 고리는 끝에서 처음으로 이어진다.
  /// 伊予鉄 2号線은 西堀端에서 松山市駅에 들렀다가 大街道로 가므로, 들르지 않고 곧장 가는 길은 그 열차가 아니다.
  bool carries(List<CourseStep> ride) {
    if (ride.length > steps.length) return false;
    if (ride.isEmpty) return true;
    for (var at = 0; at < steps.length; at++) {
      if (!loops && at + ride.length > steps.length) return false;
      var k = 0;
      while (k < ride.length && steps[(at + k) % steps.length] == ride[k]) {
        k++;
      }
      if (k == ride.length) return true;
    }
    return false;
  }

  /// [ride]의 칸이 이 차례와 방향으로 있는가. 사이에 다른 칸이 끼어도 된다.
  bool ordered(List<CourseStep> ride) {
    var at = -1;
    for (final want in ride) {
      at = steps.indexOf(want, at + 1);
      if (at < 0) return false;
    }
    return true;
  }

  /// 같은 칸을 거꾸로 달리는 것.
  ServiceCourse reversed(Network network) => ServiceCourse([
        for (final (:route, :edge, :from) in steps.reversed)
          (route: route, edge: edge, from: network.edges[edge]!.from == from ? network.edges[edge]!.to : network.edges[edge]!.from),
      ], loops: loops);

  /// [from]에서 [to]까지 이 열차로 가는 가장 짧은 칸 열. 가지 않으면 null이다. 같은 역의 다른 노드도 그 역이다.
  List<CourseStep>? between(Network network, String from, String to) {
    List<CourseStep>? best;
    var least = 0;
    for (var at = 0; at < steps.length; at++) {
      if (!network.sameStation(steps[at].from, from)) continue;
      var meters = 0;
      for (var k = 0; k < steps.length && (loops || at + k < steps.length); k++) {
        final step = steps[(at + k) % steps.length];
        final edge = network.edges[step.edge]!;
        meters += edge.meters;
        if (best != null && meters >= least) break;
        if (!network.sameStation(edge.from == step.from ? edge.to : edge.from, to)) continue;
        best = [for (var i = 0; i <= k; i++) steps[(at + i) % steps.length]];
        least = meters;
        break;
      }
    }
    return best;
  }
}

/// 계통 [serviceId]로 간 사람이 같은 선로로 돌아올 때 타는 계통. 두 방향으로 다니는 계통이면 그 계통이다. 적힌 차례로만 다니는 판이면
/// ([NetServiceEdition.isForward]) 그 판과 똑같은 칸을 거꾸로 달리는 계통이고(伊予鉄 1号線 ↔ 2号線), 없으면 null이다.
String? returningService(Network network, String serviceId, DateSpan? day) {
  final splitter = ServiceSplitter(network);
  final service = network.data.services.where((s) => s.id == serviceId).firstOrNull;
  final edition = service == null ? null : splitter.edition(service, day);
  if (service == null || edition == null || !edition.isForward) return serviceId;
  final back = ServiceCourse.of(network, edition, day, closed: service.closed).reversed(network);
  String? maybe;
  for (final other in network.data.services) {
    if (other.id == serviceId) continue;
    for (final found in splitter.possible(other, day)) {
      if (!found.isForward) continue;
      final course = ServiceCourse.of(network, found, day, closed: other.closed);
      if (course.loops != back.loops || course.steps.length != back.steps.length || !course.carries(back.steps)) continue;
      if (surelyCovered(day, [found.period])) return other.id;
      maybe ??= other.id;
    }
  }
  return maybe;
}
