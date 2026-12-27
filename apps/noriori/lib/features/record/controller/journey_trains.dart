import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/session_providers.dart';
import '../../../app/shown_name.dart';
import '../../../i18n/strings.g.dart';
import 'journey_worker.dart' show JourneyQuery;
import 'train_catalog.dart';

// 한 번에 기록의 애칭 열차 (DESIGN §6.1). 열차는 사용자가 고를 때만 붙는다. 여기서는 고를 것만 찾는다.

/// 고른 두 역을 한 번에 잇는 열차의 길 하나. 한 열차가 두 길로 다니면 둘이다.
typedef RouteTrain = ({TrainCard card, TrainWay way});

/// 질의의 출발·도착에 모두 서는 열차. 정차역을 모르는 열차는 없다. 경유역이 있으면 그 역을 지나는 길만이고, 경유역에서 환승하면 한 열차가 아니라 없다.
final routeTrainsProvider = FutureProvider.autoDispose.family<List<RouteTrain>, JourneyQuery>((ref, query) async {
  final network = ref.watch(networkProvider);
  if (network.data.trains.isEmpty || query.viaChange.contains(true)) return const [];
  final cards = await ref.watch(trainCatalogProvider.future);
  bool passes(TrainWay way, String node) => way.edges.any((edge) => switch (network.edges[edge]) {
        final at? => network.sameStation(at.from, node) || network.sameStation(at.to, node),
        null => false,
      });
  return [
    for (final answer in NamedTrains.of(network).trainsBetween(query.from, query.to, date: query.span))
      if (cards[answer.train!.id] case final card?)
        for (final way in answer.ways)
          if (query.via.every((node) => passes(way, node))) (card: card, way: way),
  ];
});

/// 경로의 구간을 통째로 달리는 열차 ([trainRuns]). 구간 줄의 고르기가 쓴다.
final legTrainsProvider = FutureProvider.autoDispose.family<List<TrainRun>, Journey>((ref, journey) async {
  final network = ref.watch(networkProvider);
  if (network.data.trains.isEmpty) return const [];
  // 첫 그림을 붙잡지 않게 이름을 읽은 뒤에 찾는다
  await ref.watch(trainCatalogProvider.future);
  return trainRuns(NamedTrains.of(network), journey);
});

/// 고른 열차와 운행 계통으로 다시 판정한 경계. 두 구간의 열차가 같으면 그 열차가 잇는 경계이고, 다르면 바꿔 탄 경계([BoundaryCall.trainChange])다.
/// 열차가 없고 두 구간에 사용자가 같은 계통([services])을 골랐는데 그 계통이 서지 않는 역이면 통과다. 저절로 붙은 계통은 막지 않는다: 각역정차로
/// 갈아탔을 수 있다. 어느 쪽으로도 정해지지 않으면 [call] 그대로다.
BoundaryCall? callWithTrain(Network network, Journey journey, int boundary, List<String?> trains, BoundaryCall? call, {List<String?> services = const []}) {
  String? shared(List<String?> list) => boundary + 1 < list.length && list[boundary] == list[boundary + 1] ? list[boundary] : null;
  if (boundary + 1 < trains.length && trains[boundary] != trains[boundary + 1]) return call?.changingTrain();
  final train = shared(trains), service = train == null ? shared(services) : null;
  if (train == null && service == null) return call;
  final a = journey.legs[boundary], b = journey.legs[boundary + 1];
  if (train == null && rideSeam(network, a, b, journey.dated ? journey.day : null, service: service) != TrainSeam.passes) return call;
  return judgeBoundaryEarly(network, a, b,
          day: journey.day, dated: journey.dated, seam: journey.seamAt(boundary), via: journey.viaAt(boundary), train: train, service: service) ??
      call;
}

/// 열차의 길 [way]가 지금 경로 [journey]와 같은 선로인가.
bool sameTrack(TrainWay way, Journey journey) {
  final mine = {for (final edges in journey.edges) ...edges};
  return mine.length == way.edges.toSet().length && mine.containsAll(way.edges);
}

/// 다른 선로로 가는 열차의 길이 지금 경로와 다르게 지나는 곳(「한와선, 간사이 공항선 경유」). 경로 이름표에 경유지가 있으면 그것이고, 없으면 지금 경로에 없는
/// 노선을 많이 타는 것부터 둘까지다. 노선이 같고 지선만 다르면 그 지선이다.
final trainWayViaProvider = Provider<String? Function(TrainWay way, Journey journey)>((ref) {
  final network = ref.watch(networkProvider);
  final language = ref.watch(packReaderProvider).languages.first;
  return (way, journey) {
    if (trainVia(way, language) case final via?) return via;
    final book = ref.read(nameBookOnProvider(journey.dated ? journey.day?.hi : null));
    final lines = {for (final leg in journey.legs) leg.lineId};
    final routes = {for (final leg in journey.legs) leg.routeId};
    final meters = <String, int>{};
    for (final leg in way.journeyLegs(network, day: journey.dated ? journey.day : null)) {
      final name = !lines.contains(leg.lineId)
          ? nameIn(book.lines, leg.lineId)
          : (routes.contains(leg.routeId) ? null : book.routes[leg.routeId]);
      if (name != null) meters[name] = (meters[name] ?? 0) + leg.meters;
    }
    final names = meters.keys.toList()..sort((a, b) => meters[b]! - meters[a]!);
    return names.isEmpty ? null : t.train.via(name: names.take(2).join(t.journey.listSep));
  };
});

/// 옛 열차 [had] 가운데 새 경로를 여전히 달리는 것을 구간에 옮긴다. 긴 묶음이 먼저다 ([runs]의 차례).
List<String?> carriedTrains(Network network, List<TrainRun> runs, Set<String> had, int legs) {
  final ids = {for (final id in had) network.resolveId(id).id: id};
  final out = List<String?>.filled(legs, null);
  for (final run in runs) {
    final id = ids[run.trainId];
    if (id == null || [for (var i = run.from; i <= run.to; i++) out[i]].any((train) => train != null)) continue;
    out.fillRange(run.from, run.to + 1, id);
  }
  return out;
}

/// 구간마다의 열차 [trains] 가운데 이 경로·이 날짜로 여전히 탈 수 있는 것만 남긴다 ([NamedTrains.keeps]). 날짜를 바꾼 뒤에 본다.
/// 이 판에 없는 열차는 볼 근거가 없어 그대로 둔다. [date]는 적은 날짜다. 기준일보다 일러 경로가 날짜 모름이어도 그날 다니기 전인 열차는 뗀다.
List<String?> fittingTrains(Network network, Journey journey, List<String?> trains, {required String? date}) {
  final named = NamedTrains.of(network);
  final day = journey.dated ? journey.day : (date == null ? null : DateSpan.parse(date));
  final out = [...trains];
  for (var i = 0; i < out.length; i++) {
    final train = out[i];
    if (train == null) continue;
    var last = i;
    while (last + 1 < out.length && out[last + 1] == train) {
      last++;
    }
    final legs = [
      for (final (seq, leg) in journey.legs.sublist(i, last + 1).indexed)
        RideLeg(
          seq: seq,
          lineId: LineId(leg.lineId),
          routeId: RouteId(leg.routeId),
          fromNode: NodeId(leg.from),
          toNode: NodeId(leg.to),
          direction: leg.direction,
          lineLabel: '',
          fromLabel: '',
          toLabel: '',
        ),
    ];
    final why = named.keeps(train, legs, date: day);
    if (why != null && why != TrainRelease.unknownTrain) out.fillRange(i, last + 1, null);
    i = last;
  }
  return out;
}
