import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/session_providers.dart';
import '../../../app/shown_name.dart';
import '../../../app/spotlight_provider.dart';
import '../../../i18n/strings.g.dart';
import 'journey_display.dart' show serviceNamesProvider;
import 'train_catalog.dart';

/// 카드의 경유 노선 하나.
typedef SpotlightCardLine = ({String lineId, String name, int? meters, RouteMark? mark, int? hue});

/// 지도 스포트라이트의 카드에 적는 것 (DESIGN §7.2 「지도 스포트라이트」).
final class SpotlightCard {
  const SpotlightCard({
    required this.target,
    required this.shape,
    required this.title,
    required this.names,
    required this.lines,
    this.tag,
    this.era,
    this.mark,
    this.hue,
    this.operators = '',
    this.closed = false,
    this.closedStations = const {},
  });

  final MapSpotlightTarget target;
  final SpotlightShape shape;
  final String title;

  /// 열차 이름 뒤의 종별 표시(「특급」).
  final String? tag;

  /// 지금 모습이 아닐 때의 말: 끝난 것은 「~2015」, 옛 판은 「1968년 기준」.
  final String? era;

  /// 노선·운행 계통의 기호와 색. 열차에는 기호를 달지 않는다 (DESIGN §2.13).
  final RouteMark? mark;
  final int? hue;
  final String operators;

  /// 끝난 대상이다. 기록을 시작하면 날짜 모름으로 연다.
  final bool closed;
  final Map<String, String> names;

  /// [names]의 역 가운데 어느 노선도 이제 서지 않는 폐역.
  final Set<String> closedStations;

  /// 경유 노선과 거리(m), 기호와 색. 상·하행의 선로가 달라 더한 값이 전체 거리와 다르면 거리는 null이다.
  final List<SpotlightCardLine> lines;

  SpotBranch get branch => shape.active;
  String nameOf(String node) => nameIn(names, node);

  /// 활성 갈래의 두 끝. 이름이 곧 구간이면 비어 있다.
  String get span => switch (branch.label(nameOf)) { final label when label == title => '', final label => label };

  /// 고른 역 [node]가 이 갈래에서 무엇인가.
  AnchorRole roleOf(String node) => !shape.stopsKnown && !branch.ends.contains(node)
      ? AnchorRole.unknown
      : branch.partialStops.contains(node)
          ? AnchorRole.partial
          : branch.closedStops.contains(node)
              ? AnchorRole.closed
              : branch.stops.contains(node)
                  ? AnchorRole.stop
                  : AnchorRole.pass;
}

/// 지금 대상의 카드. 대상이 없거나 지도에 그릴 선로가 없으면 null이다.
final spotlightCardProvider = FutureProvider.autoDispose<SpotlightCard?>((ref) async {
  final target = ref.watch(spotlightProvider);
  final shape = ref.watch(spotlightShapeProvider).value;
  if (target == null || shape == null || shape.ref.runtimeType != target.ref.runtimeType) return null;
  final network = ref.watch(networkProvider);
  final day = shape.editionDay ?? target.day;
  final book = ref.watch(nameBookOnProvider(day?.lo));
  final nodes = {
    for (final branch in shape.branches) ...[?branch.fromNodeId, ?branch.toNodeId],
    ...shape.active.stops,
    ...shape.active.partialStops,
    ...shape.active.passes,
    ?shape.anchorNodeId,
    ?shape.matchedAnchorNodeId,
  };
  final names = await ref.watch(packReaderProvider).nodeNames(nodes, date: day?.lo);
  final on = day ?? DateSpan.parse(ref.watch(todayProvider));
  final branch = shape.active;
  String? year(NetPeriod? period) => period == null || !period.ended ? null : t.station.until(year: yearLabel(period.toLo, period.toHi));
  String join(Iterable<String> ids) => [for (final id in {...ids}) ?book.operators[id]].join(' · ');

  final String title;
  String? tag, until;
  RouteMark? mark;
  int? hue;
  var operators = '';
  final marks = await ref.watch(routeMarksProvider.future);
  switch (target.ref) {
    case SpotLine(:final lineId):
      title = nameIn(book.lines, lineId);
      mark = marks.line(lineId, day: day?.lo);
      hue = _mainHue(branch);
      operators = join(network.operatorsOn(lineId, on));
      until = year(_endOf(network, lineId));
    case SpotService(:final serviceId):
      title = nameOr((await ref.watch(serviceNamesProvider.future))[serviceId], serviceId);
      mark = marks.service(serviceId, day: day?.lo);
      hue = marks.hues.service(serviceId, day: day?.lo) ?? _mainHue(branch);
      operators = join(_operatorsOf(network, branch, on));
      final editions = network.data.services.where((service) => service.id == serviceId).firstOrNull?.editions ?? const [];
      if (editions.isNotEmpty && editions.every((edition) => edition.period.ended)) until = year(editions.last.period);
    case SpotTrain(:final trainId):
      final card = (await ref.watch(trainCatalogProvider.future))[trainId];
      final trains = NamedTrains.of(network), train = trains.train(trainId);
      title = card?.name ?? nameOr(null, trainId);
      tag = card?.tag;
      if (train != null) {
        // 갈래의 차례가 지도의 것과 같게, 대상을 푼 날짜와 판으로 다시 편다
        final index = trains.editionOn(train, target.day).index, edition = train.editions[index];
        final also = [for (final i in trains.editionsOn(train, target.day)) if (i != index) train.editions[i]];
        final branches = trainBranches(trains, edition, date: network.rideDate(target.day), also: also);
        operators = join(trains.operatorsOf(edition, date: day, paths: branches.elementAtOrNull(shape.activeBranch)?.paths));
        until = year(train.period);
      }
  }
  final era = shape.editionDay;
  return SpotlightCard(
    target: target,
    shape: shape,
    title: title,
    tag: tag,
    era: until ?? (era == null ? null : t.spotlight.asOf(year: era.lo.substring(0, 4))),
    mark: mark,
    hue: hue,
    operators: operators,
    closed: until != null,
    names: names,
    closedStations: {for (final node in nodes) if (network.isClosedStation(node)) node},
    lines: _linesOf(branch, book.lines, marks, day?.lo),
  );
}, retry: (_, _) => null);

/// [branch]가 달리는 구간을 그날 맡은 회사들. 긴 노선의 다른 구간만 맡은 회사는 넣지 않는다(비와코선에 JR 도카이는 없다).
Set<String> _operatorsOf(Network network, SpotBranch branch, DateSpan on) => {
      for (final route in branch.routeIds)
        for (final hop in network.hops(route))
          if (branch.edges.containsKey(network.edges[hop.edge]!.n)) ...network.operatorsOfEdge(hop.edge, on, among: branch.lineIds.toSet()),
    };

/// 노선이 가진 구간이 모두 끝났으면 그 끝의 기간이다.
NetPeriod? _endOf(Network network, String lineId) => Network.attrAtEnd([
      for (final route in network.routesOfLine(lineId))
        for (final hop in network.hops(route)) ...network.attrsOf(hop.edge, lineId),
    ], latest: true)
        ?.period;

/// 가장 길게 쓰인 색.
int? _mainHue(SpotBranch branch) {
  final meters = <int?, int>{};
  for (final segment in branch.stripSegments) {
    meters[segment.hue] = (meters[segment.hue] ?? 0) + segment.meters;
  }
  int? main;
  var most = 0;
  for (final MapEntry(key: hue, value: length) in meters.entries) {
    if (length > most) (main, most) = (hue, length);
  }
  return main;
}

List<SpotlightCardLine> _linesOf(SpotBranch branch, Map<String, String> names, RouteMarks marks, String? day) {
  final sum = branch.lineMeters.values.fold(0, (a, b) => a + b);
  final whole = (sum / 1000 - branch.totalKm).abs() < 0.1;
  return [
    for (final line in branch.lineIds)
      (
        lineId: line,
        name: nameIn(names, line),
        meters: whole ? branch.lineMeters[line] : null,
        mark: marks.line(line, day: day),
        hue: branch.lineHues[line],
      ),
  ];
}
