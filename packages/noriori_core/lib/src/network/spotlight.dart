import 'dart:math' as math;

import '../date/date_rules.dart';
import '../date/date_span.dart';
import '../date/period.dart';
import 'hub_stops.dart';
import 'line_diagram.dart' show stationLineWeight;
import 'line_ends.dart';
import 'line_hues.dart';
import 'named_trains.dart';
import 'network.dart';
import 'network_data.dart';
import 'service_splitter.dart';
import 'station_unit.dart';
import 'train_board.dart';

// 지도 스포트라이트: 노선·운행 계통·애칭 열차 하나를 지도에 그릴 꼴로 푼다. 그리는 일(층·색 식·카메라)은 앱이 한다.
//
// 역을 세는 규칙
// - [SpotBranch]의 역 집합에는 역마다 노드 하나만 든다. 같은 역 묶음의 노드는 처음 나온 것이 대표다. 떨어진 옛 자리의 폐역(`node.site`)은 지도의 점이
//   따로라 다른 역으로 센다.
// - 한 역은 정차·일부 정차·통과 가운데 하나에만 든다(차례대로 앞이 이긴다). [SpotBranch.ends]는 정차의 부분집합이다.
// - 지도 필터에는 노드가 아니라 [SpotStationKeys]를 쓴다. 환승역은 대상의 칸에서 고른 타일 `linestop`의 `k`([HubStops]), 나머지는 타일
//   `station`(`sh` 없음)의 `g`다. 여러 노선의 가운데에 선 통합 노드(`hubnode`)는 대상의 선에서 떨어져 보인다.

/// 스포트라이트의 대상.
sealed class SpotlightRef {
  const SpotlightRef();
}

final class SpotLine extends SpotlightRef {
  const SpotLine(this.lineId);

  final String lineId;

  @override
  bool operator ==(Object other) => other is SpotLine && other.lineId == lineId;

  @override
  int get hashCode => Object.hash(SpotLine, lineId);
}

final class SpotService extends SpotlightRef {
  const SpotService(this.serviceId);

  final String serviceId;

  @override
  bool operator ==(Object other) => other is SpotService && other.serviceId == serviceId;

  @override
  int get hashCode => Object.hash(SpotService, serviceId);
}

final class SpotTrain extends SpotlightRef {
  const SpotTrain(this.trainId, {this.branchIndex});

  final String trainId;

  /// 고른 갈래([trainBranches]의 차례). 없으면 기준역과 기본 경로가 정한다.
  final int? branchIndex;

  @override
  bool operator ==(Object other) => other is SpotTrain && other.trainId == trainId && other.branchIndex == branchIndex;

  @override
  int get hashCode => Object.hash(SpotTrain, trainId, branchIndex);
}

/// 활성 갈래에서 기준역의 자리.
enum AnchorRole {
  stop,

  /// 한 방향의 열차나 일부 열차만 선다.
  partial,

  /// 지나간다.
  pass,

  /// 경로 위에 있지만 정차역을 모르는 열차라 서는지 지나는지 말할 수 없다.
  unknown,

  /// 이 노선이 이제 서지 않는 역이다([SpotBranch.closedStops]). 다른 노선은 설 수도 있다(筑肥線의 博多).
  closed,

  /// 경로 밖이다.
  outside,
}

/// 승강장 묶음의 좌표 한 행(팩 `station_platform`).
final class StationPlatform {
  const StationPlatform({required this.hub, required this.cluster, required this.node, this.line, required this.lat, required this.lon});

  /// 환승역(타일 `sh`).
  final String hub;
  final String cluster;
  final String node;

  /// 노선별로 나뉜 승강장이면 그 노선.
  final String? line;
  final double lat;
  final double lon;
}

/// 역의 좌표. 팩의 `node_position`(좌표가 있는 행만)과 `station_platform` 전부다.
final class SpotPlaces {
  SpotPlaces({this.nodes = const {}, Iterable<StationPlatform> platforms = const []}) {
    for (final row in platforms) {
      (_platforms[row.hub] ??= []).add(row);
    }
  }

  /// 노드 → (위도, 경도).
  final Map<String, (double lat, double lon)> nodes;
  final Map<String, List<StationPlatform>> _platforms = {};

  List<StationPlatform> platformsOf(String hub) => _platforms[hub] ?? const [];
}

/// 지도 필터에 넣을 역의 열쇠.
final class SpotStationKeys {
  const SpotStationKeys({this.sites = const {}, this.hubs = const {}});

  /// 타일 `station`의 `g`. `['!', ['has', 'sh']]`와 함께 쓴다.
  final Set<int> sites;

  /// 타일 `linestop`의 `k`([HubStop.key]).
  final Set<int> hubs;

  bool get isEmpty => sites.isEmpty && hubs.isEmpty;
}

/// 띠의 한 토막. 색이 없으면 [hue]가 null이고 화면은 지도와 같은 중립 색으로 칠한다.
final class SpotStripSegment {
  const SpotStripSegment({required this.meters, this.hue});

  final int meters;
  final int? hue;

  @override
  bool operator ==(Object other) => other is SpotStripSegment && other.meters == meters && other.hue == hue;

  @override
  int get hashCode => Object.hash(meters, hue);

  @override
  String toString() => 'SpotStripSegment($meters m ${hue?.toRadixString(16)})';
}

/// 끊기지 않고 이어 달리는 역의 줄 하나. 노선은 계통마다, 열차는 경로마다 하나다.
final class SpotRun {
  const SpotRun({required this.stations, this.ring = false});

  /// 달리는 차례의 역. `halts`가 거짓이면 지나는 역이거나 지금은 없는 역이다.
  final List<({String node, bool halts})> stations;

  /// 끝 역 다음이 첫 역이다. 첫 역을 끝에 한 번 더 적은 고리도 있다. 고리에 꼬리가 달린 노선(大江戸線)은 아니다.
  final bool ring;
}

/// 갈래 하나.
final class SpotBranch {
  const SpotBranch({
    required this.branchIndex,
    required this.fromNodeId,
    required this.toNodeId,
    required this.edges,
    required this.closedEdges,
    required this.stops,
    this.closedStops = const {},
    required this.partialStops,
    required this.passes,
    required this.ends,
    required this.stopKeys,
    required this.partialKeys,
    required this.passKeys,
    required this.endKeys,
    required this.orderedStopNodes,
    required this.runs,
    required this.isLoop,
    required this.passingMinZoom,
    required this.totalKm,
    required this.stripSegments,
    required this.lineIds,
    required this.lineMeters,
    this.lineHues = const {},
    required this.routeIds,
    required this.hubStops,
  });

  final int branchIndex;

  /// 두 끝 역. 처음과 끝이 같은 고리와, 서는 역이 하나 이하인 선로는 null이다: 카드에 「A–A」를 적지 않는다.
  final String? fromNodeId;
  final String? toNodeId;

  /// 구간의 정수 키(타일 `n`) → `0xRRGGBB`. 색이 없는 구간은 null이다.
  final Map<int, int?> edges;

  /// [edges] 가운데 지금 달리지 않는 것. 파선으로 그린다.
  final Set<int> closedEdges;

  final Set<String> stops;

  /// [stops] 가운데 이 갈래의 어느 줄도 이제 서지 않는 자리의 역. 지도에는 그리지만 역 수에는 들지 않는다. 옮기기 전의 역이 지금 역과 한 자리면 들지 않고,
  /// 다 없어진 노선과 날짜를 고른 모습은 그날 서던 역이라 비어 있다.
  final Set<String> closedStops;
  final Set<String> partialStops;
  final Set<String> passes;

  /// 시종착. 고리는 없다.
  final Set<String> ends;

  final SpotStationKeys stopKeys;
  final SpotStationKeys partialKeys;
  final SpotStationKeys passKeys;

  /// [stopKeys]나 [partialKeys]의 부분집합이다.
  final SpotStationKeys endKeys;

  /// 서는 역(달리는 차례). 두 번 서는 역은 두 번 나온다. 여러 줄이면 이어 적은 것이라 이웃을 찾을 때는 [anchorRefocusNodes]를 쓴다.
  final List<String> orderedStopNodes;
  final List<SpotRun> runs;

  /// 고리로 도는 계통이다([NetRoute.closed]). 꼬리가 달린 고리도 참이다. 끝과 처음이 이어지는지는 [SpotRun.ring]이다.
  final bool isLoop;

  /// 통과역 점을 보일 가장 낮은 배율.
  final double passingMinZoom;
  final double totalKm;

  /// 카드의 띠. 지도와 같은 색을 달리는 차례로 이은 것이다. 경로가 여럿인 갈래는 대표 경로의 것이다.
  final List<SpotStripSegment> stripSegments;

  /// 지나는 노선(달리는 차례). 한 번씩만 든다.
  final List<String> lineIds;

  /// 노선마다 [edges] 가운데 그 노선이 맡은 구간의 길이(m). 상·하행의 선로가 다르면 더한 값이 [totalKm]보다 길다.
  final Map<String, int> lineMeters;

  /// 노선마다 그 구간에서 쓰는 한 색([chipHue]). 색을 모르면 null이다.
  final Map<String, int?> lineHues;

  /// 지나는 공식 계통.
  final Set<String> routeIds;

  /// 환승역마다 이 갈래의 선 위에 선 점.
  final HubStops hubStops;

  Set<int> get openEdges => {for (final n in edges.keys) if (!closedEdges.contains(n)) n};

  /// 「도쿄–슈젠지」. 이름은 화면이 읽는다.
  String label(String Function(String node) nameOf) => [?fromNodeId, ?toNodeId].map(nameOf).join('–');
}

/// 지도에 그릴 대상의 꼴.
final class SpotlightShape {
  const SpotlightShape({
    required this.ref,
    required this.branches,
    required this.activeBranch,
    required this.altBranchEdges,
    required this.altBranchClosedEdges,
    required this.stopsKnown,
    required this.hasClosedContent,
    this.editionDay,
    this.anchorNodeId,
    this.matchedAnchorNodeId,
    this.anchorRole,
    this.anchorHasPosition = false,
  });

  final SpotlightRef ref;

  /// 하나 이상이다.
  final List<SpotBranch> branches;
  final int activeBranch;

  /// 다른 갈래에만 있는 구간. 활성 갈래와 겹치는 구간은 없다.
  final Map<int, int?> altBranchEdges;
  final Set<int> altBranchClosedEdges;

  /// 지금 모습이 아닐 때, 보이는 모습의 날. 지금 모습이면 null이다.
  final DateSpan? editionDay;

  /// 거짓이면 두 끝만 정차로 보인다.
  final bool stopsKnown;

  /// 폐선 구간이나 폐역이 있다.
  final bool hasClosedContent;

  /// 받은 기준역과, 활성 갈래에서 그 역으로 찾은 노드. 경로 밖이면 찾은 노드가 없다.
  final String? anchorNodeId;
  final String? matchedAnchorNodeId;
  final AnchorRole? anchorRole;

  /// 기준역의 좌표를 안다. 거짓이면 고리·이름표·재초점을 끈다. 좌표를 주지 않고 풀었으면 거짓이다.
  final bool anchorHasPosition;

  SpotBranch get active => branches[activeBranch];
  bool get hasMultipleBranches => branches.length > 1;
  List<String> get lineIds => active.lineIds;

  /// 폐선이 섞인 환승역의 두 벌(타일 `sc`) 가운데 뺄 쪽. 경로 밖 기준역의 `hubnode` 필터에
  /// `['!=', ['coalesce', ['get', 'sc'], ''], excludedSc]`로 넣는다. 사용자의 「폐선 보기」가 아니라 대상이 정한다.
  String get excludedSc => hasClosedContent ? 'o' : 'a';
}

/// 경로 밖 기준역으로 다시 맞출 때의 배율.
const double outsideAnchorZoom = 12;

/// 통과역 점을 보이는 가장 낮은 배율의 바닥.
const double passingZoomFloor = 10.5;

/// 통과역 점 사이에 두는 화면 간격(dp).
const _passingGap = 8.0;

/// 적도의 둘레(m).
const _equator = 40075016.68557849;

/// 배율 0에서 1 dp의 길이(m, 적도). 타일은 512 dp다.
const _metersPerDp = _equator / 512;

/// 대상을 [SpotlightShape]로 푼다.
///
/// [places]는 팩의 좌표 전부다. 없으면 역 사이를 잴 수 없어 통과역 배율은 바닥([passingZoomFloor])이고 [SpotlightShape.anchorHasPosition]은 거짓이다.
final class SpotlightResolver {
  SpotlightResolver(this.network, this.hues, {this.places});

  final Network network;
  final LineHues hues;
  final SpotPlaces? places;

  late final NamedTrains _trains = NamedTrains.of(network);
  late final ServiceSplitter _splitter = ServiceSplitter(network);

  /// 지금. 기준 시점을 모르는 선로망은 가장 늦은 날이다.
  DateSpan get _today => network.today;

  /// 대상의 꼴. 판에 없는 대상이거나 그릴 선로가 없으면 null이다.
  ///
  /// [day]는 화면이 고른 날짜다. 없으면 지금 모습이고, 없어진 대상은 마지막 모습이다.
  SpotlightShape? resolve(SpotlightRef ref, {DateSpan? day, String? anchorNodeId}) {
    final found = switch (ref) {
      SpotLine(:final lineId) => _line(network.resolveId(lineId).id, network.rideDate(day)),
      SpotService(:final serviceId) => _service(network.resolveId(serviceId).id, network.rideDate(day)),
      SpotTrain(:final trainId) => _train(trainId, day),
    };
    if (found == null || found.branches.isEmpty) return null;
    final (:branches, :lead, :stopsKnown, :editionDay, :on) = found;

    final anchors = anchorNodeId == null ? null : [for (final branch in branches) _anchorIn(branch, anchorNodeId, on, stopsKnown: stopsKnown)];
    final picked = ref is SpotTrain ? ref.branchIndex : null;
    final active = picked != null && picked >= 0 && picked < branches.length ? picked : _activeOf(anchors, lead);
    final shown = branches[active];

    final alt = <int, int?>{
      for (final branch in branches)
        for (final MapEntry(key: n, value: hue) in branch.edges.entries)
          if (!shown.edges.containsKey(n)) n: hue,
    };
    final closed = branches.any((branch) =>
        branch.closedEdges.isNotEmpty || branch.stops.any(network.isClosedStation) || branch.partialStops.any(network.isClosedStation) || branch.passes.any(network.isClosedStation));
    final anchor = anchors?[active];
    final at = places;
    return SpotlightShape(
      ref: ref,
      branches: branches,
      activeBranch: active,
      altBranchEdges: alt,
      altBranchClosedEdges: {for (final n in alt.keys) if (network.closedEdges.contains(n)) n},
      editionDay: editionDay,
      stopsKnown: stopsKnown,
      hasClosedContent: closed,
      anchorNodeId: anchorNodeId,
      matchedAnchorNodeId: anchor?.node,
      anchorRole: anchor?.role,
      anchorHasPosition:
          anchorNodeId != null &&
          at != null &&
          spotStationPosition(network, anchor?.node ?? anchorNodeId, at, hasClosedContent: closed, stops: anchor?.node == null ? null : shown.hubStops) != null,
    );
  }

  /// 기준역이 서는 갈래, 지나는 갈래, 기본 갈래의 차례다. 같은 자격이면 기본 갈래가 먼저다.
  static int _activeOf(List<({String? node, AnchorRole role})>? anchors, int lead) {
    if (anchors == null) return lead;
    for (final roles in const [{AnchorRole.stop, AnchorRole.partial}, {AnchorRole.pass, AnchorRole.unknown, AnchorRole.closed}]) {
      if (roles.contains(anchors[lead].role)) return lead;
      final at = anchors.indexWhere((anchor) => roles.contains(anchor.role));
      if (at >= 0) return at;
    }
    return lead;
  }

  /// 갈래에서 기준역 찾기: 같은 노드 → 같은 역 묶음 → 같은 역 단위(환승역) → 나뉘기 전 노드의 지금 노드 → 없음. 같은 자격이면 지금 역이 폐역보다
  /// 먼저다: 옮기기 전의 역(恵美須町·貝塚)이 지금 역과 한 묶음이어도 고리는 지금 역에 선다. 이 노선이 서지 않게 된 역도 서는 역보다 뒤다.
  ({String? node, AnchorRole role}) _anchorIn(SpotBranch branch, String anchor, DateSpan on, {required bool stopsKnown}) {
    final spots = [
      for (final node in branch.stops) (node: node, role: branch.closedStops.contains(node) ? AnchorRole.closed : AnchorRole.stop),
      for (final node in branch.partialStops) (node: node, role: AnchorRole.partial),
      for (final node in branch.passes) (node: node, role: AnchorRole.pass),
      if (!stopsKnown)
        for (final run in branch.runs)
          for (final station in run.stations) (node: station.node, role: AnchorRole.unknown),
    ];
    ({String? node, AnchorRole role})? where(bool Function(String node) same) {
      ({String? node, AnchorRole role})? closed;
      for (final spot in spots) {
        if (!same(spot.node)) continue;
        if (spot.role != AnchorRole.closed && !network.isClosedStation(spot.node)) return spot;
        closed = closed == null || closed.role == AnchorRole.closed && spot.role != AnchorRole.closed ? spot : closed;
      }
      return closed;
    }

    ({String? node, AnchorRole role})? near(String node) => where((other) => other == node) ?? where((other) => network.sameStation(other, node));
    if (near(anchor) case final hit?) return hit;
    final unit = stationUnitOf(network, anchor);
    if (unit != null) {
      if (where(unit.nodes.contains) case final hit?) return hit;
    }
    for (final route in branch.routeIds) {
      for (final alias in network.aliasesOf(route, anchor, on)) {
        if (near(alias) case final hit?) return hit;
      }
    }
    return (node: null, role: AnchorRole.outside);
  }

  // ── 노선 ──────────────────────────────────────────────────────────────

  /// 노선. 그날 이 노선이 가진 구간과, 날짜가 없으면 이 노선에서 없어진 구간(옛 선형·폐지 구간)까지다. 다른 노선에 넘겨 지금도 달리는 구간은 그 노선의
  /// 것이라 넣지 않는다. 지금 가진 구간이 없는 노선은 한때 가진 구간 모두다.
  _Found? _line(String lineId, DateSpan? date) {
    final routes = network.routesOfLineMainFirst(lineId);
    if (routes.isEmpty) return null;
    bool owns(String route, String edge, DateSpan day) => network.edgeOwned(route, edge, day, passSuspended: true).ridable;
    bool any(DateSpan day) => routes.any((route) => network.hops(route).any((hop) => owns(route, hop.edge, day)));

    final dated = date != null && any(date) ? date : null;
    final live = any(_today);
    final on = dated ?? (live ? _today : _lastDayOf(lineId));
    bool held(String route, String edge) => dated != null || live
        ? owns(route, edge, on) || dated == null && network.closedEdges.contains(network.edges[edge]!.n) && _ownedLast(lineId, edge)
        : network.attrsOf(edge, lineId).isNotEmpty;

    final cells = <_Cell>[];
    final runs = <({String route, SpotRun run})>[];
    final stops = <String>[];
    for (final route in routes) {
      final hops = [for (final hop in network.hops(route)) if (held(route, hop.edge)) hop];
      if (hops.isEmpty) continue;
      final seqs = {for (final hop in hops) hop: hues.seqOf(route, hop) ?? hop.seq};
      for (final hop in hops.toList()..sort((a, b) => seqs[a] != seqs[b] ? seqs[a]! - seqs[b]! : a.seq - b.seq)) {
        cells.add((edge: hop.edge, route: route, line: lineId, hue: _hue(route, hop.edge, dated?.hi)));
      }
      final touching = <String, List<int>>{};
      for (final hop in hops) {
        final n = network.edges[hop.edge]!.n;
        (touching[hop.a] ??= []).add(n);
        (touching[hop.b] ??= []).add(n);
      }
      final piece = _pieces(hops);
      final stations = <({String node, bool halts})>[];
      int? last;
      void flush() {
        if (stations.isNotEmpty) runs.add((route: route, run: _runOf(route, stations, hops)));
        stations.clear();
      }

      for (final stop in network.stops(route)) {
        final node = stop.node;
        final near = touching[node];
        if (near == null || stations.isNotEmpty && stations.last.node == node) continue;
        final open = network.stopsOn(route, node, on);
        // 없어진 구간의 역은 그 구간과 함께 보인다. 지금 달리는 선로에서 없어진 역은 넣지 않는다
        final gone = !open &&
            dated == null &&
            network.isShown(node) &&
            network.hasStopRow([route], node) &&
            (!live || near.every(network.closedEdges.contains));
        if (!open && !gone) continue;
        if (last != null && piece[node] != last) flush();
        last = piece[node];
        stops.add(node);
        stations.add((node: node, halts: open || !live));
      }
      flush();
    }
    if (cells.isEmpty) return null;

    // 끝은 본선의 것이다. 지선의 끝은 보통 정차역이다. 본선이 없거나 서는 역이 남지 않은 노선(筑肥線: 博多–姪浜 폐지)은 모든 줄의 끝이다
    List<String> endsOf(Iterable<SpotRun> runs) => [
          for (final run in runs)
            if (!run.ring)
              if ([for (final station in run.stations) if (station.halts) station.node] case final halting when halting.isNotEmpty) ...[halting.first, halting.last],
        ];
    final mains = [for (final item in runs) if (network.routes[item.route]!.role == 'main') item.run];
    // 두 역이 남아야 달리는 본선이다. 고리인 본선은 끝이 없는 것이 맞다
    final living = mains.any((run) => run.stations.where((station) => station.halts).length > 1);
    final ends = endsOf(living ? mains : [for (final item in runs) item.run]);
    final measured = [for (final cell in _once(cells)) if (dated != null || !live || !network.closedEdges.contains(network.edges[cell.edge]!.n)) cell];
    // 두 끝의 이름은 목록·노선 상세와 같은 역이다. 다 없어진 노선은 마지막 모습의 끝이다
    final named = live || dated != null
        ? lineEnds(network, lineId, day: on, edges: {for (final cell in measured) cell.edge})
        : stops.isEmpty
            ? null
            : (start: ends.firstOrNull ?? stops.first, end: ends.lastOrNull ?? stops.last);
    return (
      branches: [
        _branch(
          index: 0,
          cells: cells,
          measured: measured,
          stops: stops,
          ends: ends,
          runs: [for (final item in runs) item.run],
          from: named?.start,
          to: named?.end,
          loop: network.routes[routes.first]!.closed,
          date: dated,
        ),
      ],
      lead: 0,
      stopsKnown: true,
      editionDay: dated != null && live && _sameAsToday(routes, dated) ? null : (dated ?? (live ? null : on)),
      on: on,
    );
  }

  /// 노선의 구간과 서는 역이 그날과 지금 같은가.
  bool _sameAsToday(List<String> routes, DateSpan date) => routes.every((route) =>
      network.hops(route).every((hop) =>
          network.edgeOwned(route, hop.edge, date, passSuspended: true).ridable == network.edgeOwned(route, hop.edge, _today, passSuspended: true).ridable) &&
      network.stops(route).every((stop) => network.stopsOn(route, stop.node, date) == network.stopsOn(route, stop.node, _today)));

  /// 그 구간을 마지막으로 가진 노선 가운데 하나인가.
  bool _ownedLast(String lineId, String edge) {
    final own = Network.attrAtEnd(network.attrsOf(edge, lineId), latest: true);
    return own != null && own.period.toHi == Network.attrAtEnd(network.attrsOfEdge(edge), latest: true)!.period.toHi;
  }

  /// 노선이 가진 구간이 모두 끝난 날의 전날.
  DateSpan _lastDayOf(String lineId) {
    final last = Network.attrAtEnd([
      for (final route in network.routesOfLine(lineId))
        for (final hop in network.hops(route)) ...network.attrsOf(hop.edge, lineId),
    ], latest: true);
    return last == null || !last.period.ended ? _today : DateSpan.parse(dayBefore(last.period.toLo));
  }

  /// 노드 → 이어진 덩이의 번호.
  static Map<String, int> _pieces(List<RouteHop> hops) {
    final next = <String, List<String>>{};
    for (final hop in hops) {
      (next[hop.a] ??= []).add(hop.b);
      (next[hop.b] ??= []).add(hop.a);
    }
    final out = <String, int>{};
    var count = 0;
    for (final start in next.keys) {
      if (out.containsKey(start)) continue;
      final open = [start];
      while (open.isNotEmpty) {
        final node = open.removeLast();
        if (out.containsKey(node)) continue;
        out[node] = count;
        open.addAll(next[node]!);
      }
      count++;
    }
    return out;
  }

  SpotRun _runOf(String route, List<({String node, bool halts})> stations, List<RouteHop> hops) {
    final first = stations.first.node, last = stations.last.node;
    final ring = network.routes[route]!.closed &&
        stations.length > 2 &&
        (network.sameStation(first, last) || hops.any((hop) => hop.a == first && hop.b == last || hop.a == last && hop.b == first));
    return SpotRun(stations: [...stations], ring: ring);
  }

  // ── 운행 계통 ─────────────────────────────────────────────────────────

  _Found? _service(String serviceId, DateSpan? date) {
    final service = network.data.services.where((service) => service.id == serviceId).firstOrNull;
    final edition = service == null ? null : _splitter.layout(service, date);
    if (service == null || edition == null) return null;
    final dated = date != null && stateOfPeriod(date, edition.period).possible ? date : null;
    final on = dated ?? (edition.period.ended ? ServiceSplitter.lastDay(edition) : _today);
    final past = edition.period.ended;
    final day = dated == null && !past ? null : on.hi;
    final own = hues.service(service.id, day: day);

    final cells = [
      for (final part in edition.parts)
        if (network.routes[part.routeId]?.lineId case final line?)
          for (final edge in _splitter.expandPart(part, on, edition).edges)
            (
              edge: edge,
              route: part.routeId,
              line: network.ownerOn(edge, on, lineId: line) ?? line,
              hue: own ?? _hue(part.routeId, edge, day),
            ),
    ];
    if (cells.isEmpty) return null;
    final list = _splitter.stops(service, on, edition: edition);
    final stations = [
      for (final (i, stop) in list.indexed)
        if (stop.halts)
          (node: stop.node, halts: true)
        else if ([stop.route, if (i + 1 < list.length) list[i + 1].route].any((route) => network.stopsOn(route, stop.node, on)))
          (node: stop.node, halts: false),
    ];
    final halting = [for (final station in stations) if (station.halts) station.node];
    final loop = _splitter.loops(service, list);
    return (
      branches: [
        _branch(
          index: 0,
          cells: cells,
          measured: cells,
          stops: halting,
          passes: [for (final station in stations) if (!station.halts) station.node],
          ends: [if (!loop && halting.isNotEmpty) ...[halting.first, halting.last]],
          runs: [SpotRun(stations: stations, ring: loop)],
          from: halting.firstOrNull,
          to: halting.lastOrNull,
          loop: loop,
          date: dated,
        ),
      ],
      lead: 0,
      stopsKnown: true,
      editionDay: past ? on : null,
      on: on,
    );
  }

  // ── 애칭 열차 ─────────────────────────────────────────────────────────

  _Found? _train(String trainId, DateSpan? raw) {
    final train = _trains.train(trainId);
    if (train == null || train.editions.isEmpty) return null;
    final (:index, :note) = _trains.editionOn(train, raw);
    final edition = train.editions[index];
    final date = network.rideDate(raw);
    final also = [for (final i in _trains.editionsOn(train, raw)) if (i != index) train.editions[i]];
    final past = edition.period.ended;
    final home = past ? DateSpan.parse(dayBefore(edition.period.toLo)) : _today;
    final on = date == null || note.notRunning ? home : date;
    final day = date == null && !past ? null : on.hi;
    final stopsKnown = edition.stopsKnown && also.every((one) => one.stopsKnown);

    final found = trainBranches(_trains, edition, date: date, also: also);
    final branches = <SpotBranch>[];
    for (final (i, branch) in found.indexed) {
      final paths = [...branch.paths.where((path) => path.isDefault), ...branch.paths.where((path) => !path.isDefault)];
      final laid = [
        for (final path in paths)
          _lay([edition, ...also].firstWhere((one) => one.paths.contains(path)), path, date: date, on: on, home: home, hueDay: day, stopsKnown: stopsKnown),
      ];
      // 줄은 두 번 서는 역이면 둘이다. 어느 줄에서든 서면 그 방향에 선다
      final uses = <String, ({Set<TrainStopUse> ahead, Set<TrainStopUse> back})>{};
      for (final row in branch.rows) {
        final own = uses[network.groupOf(row.node)] ??= (ahead: {}, back: {});
        own.ahead.addAll(row.ahead);
        own.back.addAll(row.back);
      }
      final bothWays = uses.values.any((use) => use.ahead.isNotEmpty) && uses.values.any((use) => use.back.isNotEmpty);
      bool partial(TrainRow row) {
        final (:ahead, :back) = uses[network.groupOf(row.node)]!;
        return bothWays && ahead.isEmpty != back.isEmpty || {...ahead, ...back}.every((use) => use == TrainStopUse.partial);
      }

      final ends = [branch.rows.first.node, branch.rows.last.node];
      branches.add(_branch(
        index: i,
        cells: [for (final one in laid) ...one.cells],
        measured: laid.first.cells,
        stops: stopsKnown ? [for (final row in branch.rows) if (!partial(row)) row.node] : ends,
        partials: [if (stopsKnown) for (final row in branch.rows) if (partial(row)) row.node],
        passes: [if (stopsKnown) for (final one in laid) ...[for (final station in one.run.stations) if (!station.halts) station.node]],
        ends: ends,
        order: stopsKnown ? [for (final row in branch.rows) row.node] : ends,
        runs: [for (final one in laid) one.run],
        from: ends.first,
        to: ends.last,
        loop: false,
        date: date,
      ));
    }
    final lead = found.indexWhere((branch) => branch.paths.any((path) => path.isDefault));
    return (branches: branches, lead: lead < 0 ? 0 : lead, stopsKnown: stopsKnown, editionDay: past ? on : null, on: on);
  }

  /// 경로 하나를 칸과 역의 줄로 편다. 통과역은 칸의 두 끝 가운데 그날 그 선로에 여객이 서는 역이다: 신호장·분기점은 역이 아니다.
  ({List<_Cell> cells, SpotRun run}) _lay(NetTrainEdition edition, NetTrainPath path,
      {required DateSpan? date, required DateSpan on, required DateSpan home, required String? hueDay, required bool stopsKnown}) {
    final track = _trains.trackOf(edition, path, date: date)!;
    // 그날 이어지지 않는 경로는 판의 마지막 날로 편 것이다([NamedTrains.trackOf])
    final gone = track.edges.any((edge) => const {LifeState.before, LifeState.closed}.contains(network.lifeOn(edge, on)));
    final day = gone ? home : on;

    final cells = <_Cell>[];
    var part = 0;
    var at = path.parts.first.from;
    final marks = <List<({String node, String route})>>[for (var i = 0; i <= track.edges.length; i++) []];
    for (final (i, id) in track.edges.indexed) {
      while (part + 1 < path.parts.length && !network.routesOfEdge(id).contains(path.parts[part].routeId)) {
        at = path.parts[++part].from;
      }
      final edge = network.edges[id]!;
      // 다음 부분이 같은 역의 다른 노드에서 시작하면 그 노드로 옮긴다
      if (edge.from != at && edge.to != at && part + 1 < path.parts.length) at = path.parts[++part].from;
      final route = path.parts[part].routeId;
      cells.add((edge: id, route: route, line: track.lines[i] ?? network.routes[route]!.lineId, hue: _hue(route, id, hueDay)));
      marks[i].add((node: at, route: route));
      at = edge.from == at ? edge.to : edge.from;
      marks[i + 1].add((node: at, route: route));
    }
    final halts = {for (final halt in track.halts) halt.cell: halt.node};
    final stations = <({String node, bool halts})>[];
    for (final (i, here) in marks.indexed) {
      final halt = halts[i];
      final pass = halt != null || !stopsKnown ? null : here.where((mark) => network.stopsOn(mark.route, mark.node, day)).firstOrNull?.node;
      if (halt != null) {
        stations.add((node: halt, halts: true));
      } else if (pass != null && (stations.isEmpty || !network.sameStation(stations.last.node, pass))) {
        stations.add((node: pass, halts: false));
      }
    }
    return (cells: cells, run: SpotRun(stations: stations));
  }

  // ── 공통 ──────────────────────────────────────────────────────────────

  late final Map<(String, String), RouteHop> _hopOf = {
    for (final route in network.routes.keys)
      for (final hop in network.hops(route)) (route, hop.edge): hop,
  };

  /// 칸의 노선 색. [day]가 없으면 지금 색이다.
  int? _hue(String route, String edge, String? day) {
    final hop = _hopOf[(route, edge)];
    final seq = hop == null ? null : hues.seqOf(route, hop);
    return seq == null ? null : hues.cell(route, seq, day: day);
  }

  static List<_Cell> _once(List<_Cell> cells) {
    final seen = <String>{};
    return [for (final cell in cells) if (seen.add(cell.edge)) cell];
  }

  SpotBranch _branch({
    required int index,
    required List<_Cell> cells,
    required List<_Cell> measured,
    required List<String> stops,
    List<String> partials = const [],
    List<String> passes = const [],
    required List<String> ends,
    List<String>? order,
    required List<SpotRun> runs,
    required String? from,
    required String? to,
    required bool loop,
    required DateSpan? date,
  }) {
    final edges = <int, int?>{};
    for (final cell in cells) {
      edges.putIfAbsent(network.edges[cell.edge]!.n, () => cell.hue);
    }
    final taken = <(String, int?)>{};
    Set<String> claim(Iterable<String> nodes) => {for (final node in nodes) if (taken.add(_placeOf(network, node))) node};
    final stopping = claim(stops);
    final some = claim(partials);
    // 통과는 같은 역의 다른 노드에 서는 일도 없어야 한다
    final halted = {for (final node in stopping.followedBy(some)) network.groupOf(node)};
    final passing = claim(passes.where((node) => !halted.contains(network.groupOf(node))));

    final live = {
      for (final run in runs)
        for (final station in run.stations)
          if (station.halts) _placeOf(network, station.node),
    };

    final hubStops = HubStops(network, [for (final cell in cells) cell.edge]);
    final usedSites = <int>{}, usedHubs = <int>{};
    SpotStationKeys keys(Set<String> nodes) {
      final all = spotStationKeys(network, nodes, hubStops);
      return SpotStationKeys(sites: {for (final site in all.sites) if (usedSites.add(site)) site}, hubs: {for (final hub in all.hubs) if (usedHubs.add(hub)) hub});
    }

    final ofLine = <String, List<HueSpan>>{};
    for (final cell in _once(cells)) {
      (ofLine[cell.line] ??= []).add((meters: network.metersOf([cell.edge], lineId: cell.line, date: date), color: cell.hue));
    }
    var strip = <HueSpan>[];
    var meters = 0;
    for (final cell in measured) {
      final length = network.metersOf([cell.edge], lineId: cell.line, date: date);
      meters += length;
      strip.add((meters: length, color: cell.hue));
    }
    strip = joinHues(strip);
    final last = {for (final node in ends) _placeOf(network, node)};
    final ending = {for (final node in stopping.followedBy(some)) if (last.contains(_placeOf(network, node))) node};
    return SpotBranch(
      branchIndex: index,
      fromNodeId: from == to ? null : from,
      toNodeId: from == to ? null : to,
      edges: edges,
      closedEdges: {for (final n in edges.keys) if (network.closedEdges.contains(n)) n},
      stops: stopping,
      closedStops: {for (final node in stopping) if (!live.contains(_placeOf(network, node))) node},
      partialStops: some,
      passes: passing,
      ends: ending,
      stopKeys: keys(stopping),
      partialKeys: keys(some),
      passKeys: keys(passing),
      endKeys: spotStationKeys(network, ending, hubStops),
      orderedStopNodes: order ?? [for (final run in runs) for (final station in run.stations) if (station.halts) station.node],
      runs: runs,
      isLoop: loop,
      passingMinZoom: _passingZoom(runs, passing),
      totalKm: meters / 1000,
      stripSegments: [for (final span in strip) SpotStripSegment(meters: span.meters, hue: span.color)],
      lineIds: {for (final cell in cells) cell.line}.toList(),
      lineMeters: {for (final MapEntry(key: line, value: spans) in ofLine.entries) line: spans.fold(0, (sum, span) => sum + span.meters)},
      lineHues: {for (final MapEntry(key: line, value: spans) in ofLine.entries) line: chipHue(joinHues(spans), hues.whole(line, day: date?.hi))},
      routeIds: {for (final cell in cells) cell.route},
      hubStops: hubStops,
    );
  }

  /// 통과역과 그 이웃 역의 간격이 가운뎃값에서 [_passingGap]이 되는 배율. 통과역이 하나 이하면 바닥이다.
  double _passingZoom(List<SpotRun> runs, Set<String> passes) {
    if (passes.length < 2) return passingZoomFloor;
    final groups = {for (final node in passes) network.groupOf(node)};
    final gaps = <double>[];
    final seen = <(String, String)>{};
    for (final run in runs) {
      for (var i = 0; i + 1 < run.stations.length; i++) {
        final a = run.stations[i].node, b = run.stations[i + 1].node;
        final (x, y) = (network.groupOf(a), network.groupOf(b));
        if (!groups.contains(x) && !groups.contains(y)) continue;
        if (seen.contains((x, y)) || seen.contains((y, x))) continue;
        seen.add((x, y));
        if (_dpGap(a, b) case final gap? when gap > 0) gaps.add(gap);
      }
    }
    if (gaps.isEmpty) return passingZoomFloor;
    gaps.sort();
    final middle = gaps.length ~/ 2;
    final median = gaps.length.isOdd ? gaps[middle] : (gaps[middle - 1] + gaps[middle]) / 2;
    return math.max(passingZoomFloor, math.log(_passingGap / median) / math.ln2);
  }

  /// 배율 0에서 두 역의 화면 간격(dp). 좌표를 모르면 null이다.
  double? _dpGap(String a, String b) {
    final p = places?.nodes[a], q = places?.nodes[b];
    if (p == null || q == null) return null;
    final shrink = math.cos((p.$1 + q.$1) / 2 * math.pi / 180);
    final north = (p.$1 - q.$1) * _equator / 360, east = (p.$2 - q.$2) * _equator / 360 * shrink;
    return math.sqrt(north * north + east * east) / (_metersPerDp * shrink);
  }
}

/// 지나는 칸 하나. `line`은 그날 그 칸을 맡은 노선이다.
typedef _Cell = ({String edge, String route, String line, int? hue});

/// `lead`는 기본 갈래, `on`은 역과 선로를 본 날이다.
typedef _Found = ({List<SpotBranch> branches, int lead, bool stopsKnown, DateSpan? editionDay, DateSpan on});

/// 지도의 점 하나로 세는 역. 떨어진 옛 자리의 폐역은 새 역과 묶음이 같아도 다른 역이다.
(String, int?) _placeOf(Network network, String node) => (network.groupOf(node), network.data.nodeSites[node]);

/// 역들의 지도 필터 열쇠. [stops]는 그 역들이 든 갈래의 환승역 점이다.
SpotStationKeys spotStationKeys(Network network, Iterable<String> nodes, HubStops stops) {
  final sites = <int>{};
  final hubs = <int>{};
  for (final node in nodes) {
    if (spotHubOf(network, node) != null) {
      if (stops.of(node) case final stop?) hubs.add(stop.key);
    } else if (network.siteOf(node) case final site?) {
      sites.add(site);
    }
  }
  return SpotStationKeys(sites: sites, hubs: hubs);
}

/// 환승역의 노선별 역 점 [stop]의 좌표: 그 칸의 노선이 서는 승강장이다. 노선이 적힌 승강장이 없으면 나머지 노선이 함께 쓰는 승강장이다(지도 빌드와
/// 같은 규칙, tools/linestop.py의 pick). 모르면 노드의 좌표다.
(double lat, double lon)? hubStopPosition(Network network, HubStop stop, SpotPlaces places) {
  final rows = [for (final row in places.platformsOf(stop.hub)) if (row.node == stop.node) row];
  final lines = {for (final attr in network.attrsOfEdge(stop.edge)) attr.lineId};
  final row = rows.where((row) => lines.contains(row.line)).firstOrNull ?? rows.where((row) => row.line == null).firstOrNull ?? rows.firstOrNull;
  return row == null ? places.nodes[stop.node] : (row.lat, row.lon);
}

/// 타일의 역 점과 같은 자리의 좌표(저배율 GeoJSON과 기준역 이름표, 카메라). 모르면 null이다.
///
/// 대상의 경로 위의 환승역은 [stops]에서 고른 점의 좌표다([hubStopPosition]). [stops]를 주지 않으면(경로 밖 기준역) 통합 노드의 좌표로, 승강장 묶음마다 첫
/// 승강장 하나씩을 골라 평균한다. 폐선이 섞인 환승역은 타일이 두 벌이라([SpotlightShape.excludedSc]), [hasClosedContent]면 모든 묶음, 아니면 지금 쓰는
/// 승강장이 하나라도 있는 묶음만 센다. 그런 묶음이 없는 환승역은 모든 묶음이다. 승강장 좌표가 없는 환승역과 나머지 역은 노드의 좌표다.
(double lat, double lon)? spotStationPosition(Network network, String node, SpotPlaces places, {required bool hasClosedContent, HubStops? stops}) {
  if (stops?.of(node) case final stop?) return hubStopPosition(network, stop, places);
  final hub = spotHubOf(network, node);
  final rows = hub == null ? const <StationPlatform>[] : places.platformsOf(hub);
  if (rows.isEmpty) return places.nodes[node];
  final clusters = <String, List<StationPlatform>>{};
  for (final row in rows) {
    (clusters[row.cluster] ??= []).add(row);
  }
  final open = [for (final cluster in clusters.values) if (cluster.any((row) => _platformOpen(network, row, rows))) cluster];
  final used = hasClosedContent || open.isEmpty ? clusters.values : open;
  var lat = 0.0, lon = 0.0;
  for (final cluster in used) {
    lat += cluster.first.lat;
    lon += cluster.first.lon;
  }
  return (lat / used.length, lon / used.length);
}

/// 승강장 행이 지금 쓰이는가. 노선이 적힌 행은 그 노선의 정차만, 빈 행은 노선별 행이 따로 없는 나머지 노선의 정차를 본다(지도 빌드와 같은 규칙).
bool _platformOpen(Network network, StationPlatform row, List<StationPlatform> all) {
  final ends = <String, bool>{};
  for (final route in network.routesAt(row.node)) {
    final line = network.routes[route]!.lineId;
    for (final stop in network.stops(route)) {
      if (stop.node == row.node && stop.isStop) ends[line] = (ends[line] ?? false) || !stop.period.ended;
    }
  }
  if (ends[row.line] case final open? when row.line != null) return open;
  final own = {for (final other in all) if (other.node == row.node) ?other.line};
  final rest = row.line != null ? const <bool>[] : [for (final MapEntry(key: line, value: open) in ends.entries) if (!own.contains(line)) open];
  return (rest.isEmpty ? ends.values : rest).any((open) => open);
}

/// 기준역으로 다시 맞출 때 화면에 들 역: 앞 정차역, 기준역, 뒤 정차역. 끝 역이면 한쪽만이다.
///
/// 경로 밖이거나 기준역이 없으면 이웃이 없다. 경로 밖이면 배율은 [outsideAnchorZoom]이다. 끝과 처음이 이어진 고리([SpotRun.ring])에서만 처음과 끝을 넘어 센다:
/// 꼬리가 달린 고리(大江戸線)의 光が丘는 끝 역이다. 한 줄에 두 번 서는 역(都庁前·中公園)은 앞뒤가 모두 있는 자리를 먼저 쓰고, 그래도 여럿이면
/// 줄에서 [near]번째에 가까운 자리다.
List<String> anchorRefocusNodes(Network network, SpotlightShape shape, {int near = 0}) {
  final anchor = shape.matchedAnchorNodeId;
  if (anchor == null) return [?shape.anchorNodeId];
  ({int sides, int away, bool halts, List<String> nodes})? best;
  for (final run in shape.active.runs) {
    var stations = run.stations;
    if (run.ring && stations.length > 1 && network.sameStation(stations.first.node, stations.last.node)) stations = stations.sublist(0, stations.length - 1);
    String? next(int from, int step) {
      for (var k = 1; k < stations.length; k++) {
        final at = from + step * k;
        if (!run.ring && (at < 0 || at >= stations.length)) return null;
        final station = stations[at % stations.length];
        if (station.halts && !network.sameStation(station.node, anchor)) return station.node;
      }
      return null;
    }

    for (final (i, station) in stations.indexed) {
      if (!network.sameStation(station.node, anchor)) continue;
      final before = next(i, -1), after = next(i, 1);
      final here = (
        sides: [before, after].nonNulls.length,
        away: (i - near).abs(),
        halts: station.halts,
        nodes: {?before, anchor, ?after}.toList(),
      );
      if (best == null ||
          here.halts != best.halts && here.halts ||
          here.halts == best.halts && (here.sides > best.sides || here.sides == best.sides && here.away < best.away)) {
        best = here;
      }
    }
  }
  return best?.nodes ?? [anchor];
}

/// 저배율에서 정차역 점을 보일 차례(작을수록 먼저). 정차역마다 한 값이 있다.
///
/// - 10: 시종착. 고리면 한 바퀴를 넷으로 나눈 자리마다 노선이 가장 많은 역.
/// - 20~99: 환승역. 지금 서는 노선이 많을수록 작다([stationLineWeight], 2점부터).
/// - 100~199: 위의 역들 사이가 빈 자리를 반씩 나누는 역.
/// - 200: 나머지와 일부만 서는 역.
Map<String, int> spotStopRank(Network network, SpotBranch branch) {
  final order = <String>[];
  final seen = <(String, int?)>{};
  for (final node in branch.orderedStopNodes) {
    if (seen.add(_placeOf(network, node))) order.add(node);
  }
  final weights = [for (final node in order) stationLineWeight(network, node)];
  final ends = {for (final node in branch.ends) _placeOf(network, node)};
  final partial = {for (final node in branch.partialStops) _placeOf(network, node)};
  final first = {for (final (i, node) in order.indexed) if (ends.contains(_placeOf(network, node))) i};
  if (branch.isLoop) {
    for (var quarter = 0; quarter < 4; quarter++) {
      final lo = quarter * order.length ~/ 4, hi = (quarter + 1) * order.length ~/ 4;
      if (lo == hi) continue;
      // 같은 무게면 그 사분원의 가운데에 가까운 역이다
      final middle = (lo + hi - 1) / 2;
      first.add([for (var i = lo; i < hi; i++) i].reduce((a, b) =>
          weights[a] != weights[b] ? (weights[a] > weights[b] ? a : b) : ((a - middle).abs() <= (b - middle).abs() ? a : b)));
    }
  }
  final ranks = <int, int>{
    for (final (i, node) in order.indexed)
      i: first.contains(i)
          ? 10
          : partial.contains(_placeOf(network, node))
              ? 200
              : weights[i] >= 2
                  ? (100 - weights[i]).clamp(20, 99)
                  : 200,
  };
  final chosen = [for (final MapEntry(key: i, value: rank) in ranks.entries) if (rank < 200) i];
  for (var rank = 100; rank < 200; rank++) {
    // 가장 넓은 빈 자리의 가운데. 두 역 사이에 역이 하나뿐이면 더 나누지 않는다
    final bounds = [-1, ...chosen, order.length];
    ({int at, int gap})? widest;
    for (var k = 0; k + 1 < bounds.length; k++) {
      final gap = bounds[k + 1] - bounds[k];
      final middle = bounds[k] + gap ~/ 2;
      if (gap > 2 && (widest == null || gap > widest.gap) && !partial.contains(_placeOf(network, order[middle]))) widest = (at: middle, gap: gap);
    }
    if (widest == null) break;
    ranks[widest.at] = rank;
    chosen
      ..add(widest.at)
      ..sort();
  }
  // 집합의 대표 노드로 적는다
  final held = {for (final node in branch.stops.followedBy(branch.partialStops)) _placeOf(network, node): node};
  return {
    for (final node in branch.stops.followedBy(branch.partialStops)) node: 200,
    for (final MapEntry(key: i, value: rank) in ranks.entries) ?held[_placeOf(network, order[i])]: rank,
  };
}
