import 'dart:io';
import 'dart:math' as math;

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'rail_tiles.dart';
import 'support.dart';

/// 실제 판의 지도 스포트라이트 (DESIGN §7.2): 노선의 두 끝과, 역 상세의 노선 줄에서 열었을 때의 기준역.
void main() {
  final master = File('../../build/pack-master.sqlite');
  final names = File('../../build/names.sqlite');
  final skip = needsPack([master, names], '판이 없다');
  late UserDb db;
  late Network network;
  late RouteMarks marks;
  late PackReader reader;
  late SpotlightResolver resolver;

  setUpAll(() async {
    if (skip != null) return;
    db = UserDb(openDirect(File(':memory:')));
    await db.customStatement("ATTACH 'file:${master.absolute.path}?mode=ro&immutable=1' AS master");
    await db.customStatement("ATTACH 'file:${names.absolute.path}?mode=ro&immutable=1' AS names");
    network = Network(await NetworkReader(db).read());
    reader = PackReader(db, languages: PackReader.japaneseFirst);
    marks = await reader.routeMarks();
    resolver = SpotlightResolver(network, marks.hues);
  });
  tearDownAll(() async {
    if (skip == null) await db.close();
  });

  test('筑肥線: 博多–姪浜이 없어진 지금은 姪浜–伊万里이고 끝 역이 넷이다. 단독 보기도 같다', () async {
    const ends = {'n_meinohama', 'n_karatsu', 'n_yamamoto', 'n_imari'};
    final branch = resolver.resolve(const SpotLine('l_chikuhi_line'))!.active;
    final names = await reader.nodeNames(branch.stops);
    expect(branch.label((node) => names[node]!), '姪浜–伊万里');
    expect(branch.ends, ends);
    final diagram = lineDiagram(network, 'l_chikuhi_line', hits: const {}, today: network.data.asOf!);
    expect(soloLine(network, diagram, hits: const {}).endNodes, ends);
    // 없어지기 전에는 博多에서 시작한다
    expect(resolver.resolve(const SpotLine('l_chikuhi_line'), day: DateSpan.parse('1980-01-01'))!.active.fromNodeId, 'n_hakata');
  }, skip: skip);

  test('어느 노선도 한 역에서 그 역으로 가지 않는다: 두 끝이 같으면 고리다', () {
    final odd = [
      for (final line in {for (final route in network.routes.values) route.lineId})
        if (resolver.resolve(SpotLine(line)) case final shape?)
          if (shape.active.fromNodeId == shape.active.toNodeId && shape.active.stops.length > 1 && !shape.active.runs.any((run) => run.ring)) line,
    ];
    expect(odd, isEmpty);
  }, skip: skip);

  test('지금 서지 않는 노선 줄에서 열면 그 역은 마지막 날의 경로 위에 있다. 쓸 수 있는 마지막 날이 없는 역만 경로 밖이다', () {
    final today = DateSpan.parse(network.data.asOf!);
    final outside = <String, String?>{};
    final seen = <String>{};
    for (final node in {for (final stop in network.data.stops) if (stop.isStop) stop.node}) {
      final unit = stationUnitOf(network, node);
      if (unit == null || unit.viewOnly || !seen.add(unit.nodes.join(','))) continue;
      for (final row in stationLineRows(network, unit, today, marks: marks)) {
        if (row.running) continue;
        final day = row.lastDay == null ? null : DateSpan.parse(row.lastDay!);
        final shape = resolver.resolve(SpotLine(row.lineId), day: day, anchorNodeId: row.node)!;
        if (shape.anchorRole == AnchorRole.outside) outside[row.node] = row.lastDay;
      }
    }
    // 해마다 잠깐 연 승객 미취급 역은 마지막 날이 없고, 기준일 전에 끝난 역은 날짜 모름이다. 둘 다 지금 모습에 경로 밖 고리로 보인다
    expect({for (final day in outside.values) network.rideDayOf(day)}, {null}, reason: '$outside');
    // 닫은 날의 범위가 여는 날부터인 역(1954-08)은 여는 날의 모습이다
    expect(outside.keys, isNot(contains('n_totorokaisuiyokujo')));
    expect(outside.keys, unorderedEquals(['n_sasadaira', 'n_nekomata', 'n_donzurubo']));
  }, skip: skip);

  group('환승역의 노선별 역 점: 전국', () {
    final tiles = [File('../../build/rail.pmtiles'), File('../../build/rail-osm.pmtiles')];
    final skip = needsPack([master, names, ...tiles], '판이나 지도 타일이 없다');
    // 타일의 점(k → 점)과 통합 노드의 폐역 여부(sh → 지금 서는 노선이 있는가)
    final points = <int, TilePoint>{};
    final hubOpen = <String, bool>{};
    late SpotPlaces places;
    late SpotlightResolver placed;
    late Map<int, NetEdge> edgeOf;
    late List<(String, SpotlightRef)> targets;
    late DateSpan today;

    setUpAll(() async {
      if (skip != null) return;
      for (final file in tiles) {
        for (final point in tilePoints(file, 'linestop', zoom: 14)) {
          expect(points.containsKey(point.properties['k']), isFalse, reason: '두 번 든 점 ${point.properties}');
          points[point.properties['k']! as int] = point;
        }
        for (final point in tilePoints(file, 'hubnode', zoom: 14)) {
          final hub = point.properties['sh']! as String;
          hubOpen[hub] = (hubOpen[hub] ?? false) || point.properties['closed'] == 0;
        }
      }
      final nodes = await db.customSelect('SELECT node_id, lat, lon FROM master.node_position WHERE lat IS NOT NULL AND lon IS NOT NULL').get();
      final platforms = await db
          .customSelect('SELECT hub_id, cluster_id, node_id, line_id, lat, lon FROM master.station_platform ORDER BY hub_id, cluster_id, node_id, line_id')
          .get();
      places = SpotPlaces(
        nodes: {for (final row in nodes) row.read<String>('node_id'): (row.read<double>('lat'), row.read<double>('lon'))},
        platforms: [
          for (final row in platforms)
            StationPlatform(
              hub: row.read('hub_id'),
              cluster: row.read('cluster_id'),
              node: row.read('node_id'),
              line: row.readNullable('line_id'),
              lat: row.read('lat'),
              lon: row.read('lon'),
            ),
        ],
      );
      placed = SpotlightResolver(network, marks.hues, places: places);
      edgeOf = {for (final edge in network.edges.values) edge.n: edge};
      today = DateSpan.parse(network.data.asOf!);
      targets = [
        for (final line in network.data.lineOrder) (line, SpotLine(line)),
        for (final service in network.data.services) (service.id, SpotService(service.id)),
        for (final train in network.data.trains) (train.id, SpotTrain(train.id)),
      ];
    });

    SoloLine soloOf(String line) => soloLine(network, lineDiagram(network, line, hits: const {}, today: network.data.asOf!), hits: const {});

    test('모든 노선·계통·열차의 모든 갈래에서 환승역은 역마다 타일에 있는 점 하나이고, 그 칸은 그 갈래의 것이다', () {
      final bad = <String>[];
      final shapes = <Type, int>{};
      var stops = 0;
      for (final (id, ref) in targets) {
        final shape = placed.resolve(ref);
        if (shape == null) continue;
        shapes[ref.runtimeType] = (shapes[ref.runtimeType] ?? 0) + 1;
        for (final branch in shape.branches) {
          final own = <int, String>{};
          for (final node in [...branch.stops, ...branch.partialStops, ...branch.passes]) {
            if (spotHubOf(network, node) == null) continue;
            stops++;
            final keys = spotStationKeys(network, [node], branch.hubStops).hubs;
            if (keys.length != 1) {
              bad.add('$id $node 점 ${keys.length}개');
              continue;
            }
            final key = keys.single, edge = edgeOf[key ~/ 2];
            if (!points.containsKey(key)) bad.add('$id $node $key 타일에 없음');
            if (!branch.edges.containsKey(key ~/ 2)) bad.add('$id $node $key 다른 노선의 칸');
            if (edge == null || (key.isEven ? edge.from : edge.to) != node) bad.add('$id $node $key 다른 역의 끝');
            if (own[key] case final other?) bad.add('$id $node $key $other와 같은 점');
            own[key] = node;
          }
          // 층에 나눠 넣은 열쇠를 모두 더해도 같다: 사라지거나 두 층에 겹쳐 드는 점이 없다
          final layered = [...branch.stopKeys.hubs, ...branch.partialKeys.hubs, ...branch.passKeys.hubs];
          if (layered.length != own.length || !own.keys.toSet().containsAll(layered)) bad.add('$id 층의 점 ${layered.length}, 역 ${own.length}');
          // 정차역을 모르는 열차의 가운데 역도 기준역이 되면 점이 있다
          for (final run in branch.runs) {
            for (final (:node, halts: _) in run.stations) {
              if (spotHubOf(network, node) != null && !points.containsKey(branch.hubStops.of(node)?.key)) bad.add('$id $node 줄의 역에 점이 없음');
            }
          }
        }
      }
      printOnFailure('$shapes 환승역 $stops');
      expect(bad, isEmpty);
      expect([shapes[SpotLine], shapes[SpotService], shapes[SpotTrain]],
          [greaterThan(1200), network.data.services.length, network.data.trains.length]);
      expect(stops, greaterThan(5000));
    }, skip: skip);

    test('칸의 끝마다 폐역 여부가 타일과 같고, 저배율의 좌표는 타일의 점에서 z10 화면으로 5dp 안이다', () {
      final bad = <String>[];
      var seen = 0;
      for (final edge in network.edges.values) {
        for (final (end, node) in [edge.from, edge.to].indexed) {
          final stop = HubStops(network, [edge.id]).of(node);
          if (stop == null) continue;
          seen++;
          final point = points[stop.key];
          if (point == null) {
            bad.add('$stop 타일에 없음');
            continue;
          }
          if (stop.key != hubStopKey(edge.n, end) || point.properties['node'] != node) bad.add('$stop ${point.properties}');
          if (stop.closed != (point.properties['closed'] == 1)) bad.add('$stop 폐역 ${point.properties}');
          final (lat, lon) = hubStopPosition(network, stop, places)!;
          final shrink = math.cos(lat * math.pi / 180);
          final degrees = math.sqrt(math.pow((lat - point.lat) / shrink, 2) + math.pow(lon - point.lon, 2));
          final away = degrees / 360 * 512 * 1024;
          if (away > 5) bad.add('$stop ${away.toStringAsFixed(1)}dp');
        }
      }
      expect(bad, isEmpty);
      expect(seen, points.length);
      expect({for (final hub in hubOpen.keys) hub: network.openHubs.contains(hub)}, hubOpen, reason: '통합 노드의 폐역 여부');
    }, skip: skip);

    test('모든 역에서 그 역 상세의 모든 노선을 연 기준역: 고리·캡슐과 역 점이 같은 점이고, 지금 역을 두고 폐역에 서지 않는다', () {
      final bad = <String>[];
      var all = 0, onHub = 0, outside = 0;
      final linesOf = <String, Set<String>>{};
      for (final node in {for (final stop in network.data.stops) if (stop.isStop) stop.node}) {
        final unit = stationUnitOf(network, node);
        if (unit == null || unit.viewOnly) continue;
        for (final line in linesOf[unit.key] ??= {for (final row in stationLineRows(network, unit, today, marks: marks)) row.lineId}) {
          final shape = placed.resolve(SpotLine(line), anchorNodeId: node);
          if (shape == null) continue;
          all++;
          final anchor = shape.matchedAnchorNodeId, branch = shape.active;
          if (anchor == null) {
            outside++;
            continue;
          }
          if (anchor != node && _closed(network, anchor)) {
            final live = [for (final stop in branch.stops) if (unit.nodes.contains(stop) && !_closed(network, stop)) stop];
            if (live.isNotEmpty) bad.add('$line $node → 폐역 $anchor (지금 역 $live)');
          }
          if (spotHubOf(network, anchor) == null) continue;
          onHub++;
          final ring = spotStationKeys(network, [anchor], branch.hubStops).hubs;
          final dots = {...branch.stopKeys.hubs, ...branch.partialKeys.hubs, ...branch.passKeys.hubs};
          if (ring.length != 1 || !dots.containsAll(ring)) bad.add('$line $node $anchor 고리 $ring');
        }
      }
      printOnFailure('기준역 $all, 환승역 $onHub, 경로 밖 $outside');
      expect(bad, isEmpty);
      expect([all, onHub], [greaterThan(19000), greaterThan(3500)]);
    }, skip: skip);

    test('모든 계통·열차를 그 경로의 환승역마다 열어도 기준역의 점은 그 갈래의 선 위 하나이고, 그 역이 서거나 지나는 점과 같다', () {
      final bad = <String>[];
      var all = 0;
      for (final (id, ref) in targets) {
        if (ref is SpotLine) continue;
        for (final node in {for (final branch in placed.resolve(ref)!.branches) for (final run in branch.runs) for (final station in run.stations) station.node}) {
          if (spotHubOf(network, node) == null) continue;
          all++;
          final shape = placed.resolve(ref, anchorNodeId: node)!, branch = shape.active;
          final ring = spotStationKeys(network, [?shape.matchedAnchorNodeId], branch.hubStops).hubs;
          final dots = {...branch.stopKeys.hubs, ...branch.partialKeys.hubs, ...branch.passKeys.hubs};
          if (ring.length != 1 || !branch.edges.containsKey(ring.single ~/ 2) || !shape.anchorHasPosition) bad.add('$id $node $ring');
          // 정차역을 모르는 열차의 가운데 역은 서는지 지나는지 몰라 점이 없고 고리만 있다
          if (shape.anchorRole != AnchorRole.unknown && !dots.containsAll(ring)) bad.add('$id $node ${shape.anchorRole} 점과 다른 고리 $ring');
        }
      }
      printOnFailure('기준역 $all');
      expect(bad, isEmpty);
      expect(all, greaterThan(3000));
    }, skip: skip);

    test('옮긴 역의 옛 자리와 지금 자리가 한 노선에 있으면 다른 노선의 역에서 열어도 지금 자리에 선다', () {
      const cases = [
        ('l_hankai_line', 'n_ebisucho_osaka_metro', 'n_ebisucho_hankai'),
        ('l_hankai_line', 'n_ebisucho', 'n_ebisucho_hankai'),
        ('l_kaizuka_line', 'n_kaizuka_fukuoka_subway', 'n_kaizuka_nishi_nippon'),
      ];
      for (final (line, from, now) in cases) {
        final shape = placed.resolve(SpotLine(line), anchorNodeId: from)!;
        expect([shape.matchedAnchorNodeId, shape.anchorRole], [now, AnchorRole.stop], reason: '$line $from');
      }
    }, skip: skip);

    test('모든 노선의 단독 보기: 환승역마다 그 노선의 칸 위에 타일의 점 하나이고, 지금 서는 역의 점은 폐선을 꺼도 남는다', () {
      final bad = <String>[];
      var solos = 0, stops = 0;
      for (final line in network.data.lineOrder) {
        final solo = soloOf(line);
        solos++;
        final want = {for (final node in solo.nodes) if (spotHubOf(network, node) != null) node};
        final dots = soloHubDots(network, line, solo, soloShownNodes(network, line, solo));
        stops += dots.length;
        if (dots.length != want.length || !{for (final dot in dots) dot.node}.containsAll(want)) bad.add('$line 점 ${dots.length}, 역 ${want.length}');
        for (final dot in dots) {
          final point = points[dot.stop.key];
          if (point == null || !solo.edges.contains(dot.stop.key ~/ 2) || dot.stop.node != dot.node) bad.add('$line $dot');
          if ((point?.properties['closed'] == 1) != dot.closed) bad.add('$line $dot 폐역');
          if (dot.closed && !solo.closedNodes.contains(dot.node)) bad.add('$line $dot 지금 서는 역이 폐선을 끄면 사라진다');
          // 「승차만」: 그 역 하나만 탔어도 그 점이 남는다
          final only = soloHubDots(network, line, solo, soloShownNodes(network, line, solo, riddenNodes: {dot.node}));
          if (only.length != 1 || only.single.stop.key != dot.stop.key) bad.add('$line $dot 승차만 $only');
        }
      }
      printOnFailure('단독 보기 $solos, 환승역 $stops');
      expect(bad, isEmpty);
      expect([solos, stops], [greaterThan(1200), greaterThan(1700)]);
    }, skip: skip);

    test('단독 보기에 연도를 켜면 그해 그 노선이 서던 모든 환승역에 그해의 점이 있다', () {
      final bad = <String>[];
      var stops = 0;
      for (final line in network.data.lineOrder) {
        final solo = soloOf(line);
        for (var year = network.floorYear; year <= int.parse(today.hi.substring(0, 4)); year++) {
          final shown = soloShownNodes(network, line, solo, year: year);
          final want = {for (final node in shown) if (spotHubOf(network, node) != null) node};
          final dots = soloHubDots(network, line, solo, shown, year: year);
          stops += dots.length;
          if (dots.length != want.length) bad.add('$line $year 점 ${dots.length}, 역 ${want.length}');
          for (final dot in dots) {
            final properties = points[dot.stop.key]!.properties;
            // 점의 기간은 칸과 정차가 겹치는 동안이다. 밖이면 선 없는 땅에 떠 있다
            if ((properties['fy'] as int? ?? 0) > year || (properties['ty']! as int) < year) bad.add('$line $year $dot $properties');
          }
        }
      }
      printOnFailure('환승역 $stops');
      expect(bad, isEmpty);
      expect(stops, greaterThan(80000));
    }, skip: skip);
  });
}

/// 지금 서는 노선이 하나도 없는 역.
bool _closed(Network network, String node) =>
    !network.data.stops.any((stop) => stop.node == node && stop.isStop && !stop.period.ended);
