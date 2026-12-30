part of 'journey_finder.dart';

// 저장된 이어 탄 기록을 경로([Journey])로 되살린다 (DESIGN §6.1).
//
// 전체 수정은 저장된 경로를 기준으로 연다. 저장된 경로는 조합 엔진을 거치지 않는다: 날짜 모름·경유 우회·고리 여정이 정상
// 기록인데 조합 검증은 그것들을 떨어뜨린다. 칸·거리는 기록과 같은 [RouteResolver.record]로, 이음매는 그날 망의 이관 이음([_seamsOf])
// 에서, 경유 쪼갬은 저장된 구간(같은 계통·같은 방향으로 맞닿은 두 구간)에서 유도한다. 그래서 저장 → 되살림의 칸 열(pathKey)이
// 저장 전 경로와 같다.

/// 기록 구간 [legs](묶음 차례로 모든 하위의 구간을 한 줄로 편 것)의 경로. [date]는 탑승일 원문이다(모르면 null).
/// [seams]가 거짓이면 이음매를 찾지 않는다: 그날의 망을 세우는 일이 커서, 날이 저마다 다른 기록을 한꺼번에 볼 때 쓴다.
Journey storedJourney(Network network, List<RideLeg> legs, {String? date, bool seams = true}) {
  final day = network.rideDate(date == null ? null : DateSpan.parse(date));
  final resolver = RouteResolver(network);
  final out = <JourneyLeg>[];
  final edges = <List<String>>[];
  for (final leg in legs) {
    final route = leg.routeId.value;
    final x = resolver.record(
      route,
      leg.fromNode.value,
      leg.toNode.value,
      date: day,
      direction: leg.direction,
      // 이설 앞뒤의 선형을 사용자가 고른 기록은 그 답으로 푼다. 답을 빼면 0 m다
      asOf: leg.resolveAsOf == null ? null : DateSpan.parse(leg.resolveAsOf!),
      resolveUnknown: leg.resolveUnknown,
      stored: true,
    );
    out.add(JourneyLeg(
      lineId: leg.lineId.value,
      routeId: route,
      from: leg.fromNode.value,
      to: leg.toNode.value,
      meters: x.meters ?? 0,
      direction: leg.direction ?? (x.direction?.isEmpty ?? true ? null : x.direction),
      resolveAsOf: leg.resolveAsOf,
      resolveUnknown: leg.resolveUnknown,
    ));
    edges.add(x.edges);
  }
  final found = <SeamInfo?>[];
  final splits = <ViaSplit>[];
  final graph = day == null || !seams ? null : _graphOf(network, day);
  for (var b = 0; b + 1 < out.length; b++) {
    final a = out[b];
    final c = out[b + 1];
    SeamInfo? seam;
    if (graph != null && a.to == c.from && edges[b + 1].isNotEmpty) {
      for (final s in graph.seatAt(a.to, a.routeId)?.seams ?? const <_Seam>[]) {
        if (s.to.routeId == c.routeId && s.edge == edges[b + 1].first) {
          seam = s.info;
          break;
        }
      }
    }
    found.add(seam);
    if (a.routeId == c.routeId && a.to == c.from && a.direction == c.direction) {
      splits.add(ViaSplit(b, change: false, glue: _glues(resolver, a, c, edges[b], edges[b + 1], day)));
    }
  }
  return Journey(
    out,
    day: day,
    dated: day != null,
    seams: found.any((seam) => seam != null) ? found : const [],
    viaSplits: splits,
    cost: out.fold(0, (sum, leg) => sum + leg.meters),
    edges: edges,
  );
}

/// 저장된 경로 [journey]의 서는 역을 셀 날 ([legStops]의 on). 날짜를 알면 그날이다. 모르면 길찾기([planJourney])와 같은 차례로 본다: 오늘 다니는
/// 길이면 오늘, 아니면 두 끝이 함께 선 마지막 날이다. 두 끝이 사이의 선로보다 오래 남아(札沼線) 그날에도 없는 칸이 있으면 모든 칸이 함께 있던 마지막 날이고,
/// 그런 날도 없으면 null(모든 날)이다.
DateSpan? stopDay(Network network, Journey journey, {required String today}) {
  if (journey.day != null || journey.legs.isEmpty) return journey.day;
  bool runs(DateSpan day) => [
        for (final (i, leg) in journey.legs.indexed)
          if (i < journey.edges.length)
            for (final edge in journey.edges[i]) network.edgeUsable(leg.routeId, edge, day),
      ].every((state) => state != Usable.no);
  final now = DateSpan.parse(today);
  if (runs(now)) return now;
  final last = _lastSharedDay(network, journey.legs.first.from, journey.legs.last.to);
  // 기준일부터 어제까지의 날만
  bool known(String day) => later(day, today) == today && day != today && later(day, network.floorDate) == day;
  if (last != null && known(last) && runs(DateSpan.parse(last))) return DateSpan.parse(last);
  // 칸이 끝나거나 주인이 바뀐 날의 전날만 보면 된다
  final ends = {
    for (final edge in journey.edges.expand((edges) => edges))
      for (final period in [for (final life in network.livesOf(edge)) life.period, for (final attr in network.attrsOfEdge(edge)) attr.period])
        if (period.ended) dayBefore(period.toLo),
  }.where(known).toList()
    ..sort();
  for (final day in ends.reversed) {
    if (runs(DateSpan.parse(day))) return DateSpan.parse(day);
  }
  return null;
}
