import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'support.dart';

/// 실제 판의 노선 끝 역([lineEnds]): 노선 목록·노선 상세·단독 보기·스포트라이트가 한 노선의 두 끝을 같은 역으로 적는다.
void main() {
  final master = File('../../build/pack-master.sqlite');
  final names = File('../../build/names.sqlite');
  final skip = needsPack([master, names], '판이 없다');
  late UserDb db;
  late Network network;
  late SpotlightResolver resolver;
  late String today;
  late Map<String, BrowseLine> listed;
  late Map<String, Score> current;

  setUpAll(() async {
    if (skip != null) return;
    db = UserDb(openDirect(File(':memory:')));
    await db.customStatement("ATTACH 'file:${master.absolute.path}?mode=ro&immutable=1' AS master");
    await db.customStatement("ATTACH 'file:${names.absolute.path}?mode=ro&immutable=1' AS names");
    network = Network(await NetworkReader(db).read());
    resolver = SpotlightResolver(network, (await PackReader(db, languages: PackReader.japaneseFirst).routeMarks()).hues);
    today = network.data.asOf!;
    listed = {for (final line in browseTree(network, era: BrowseEra.current, hits: const {}, today: today).mergedLines) line.lineId: line};
    current = scoreTable(network, hits: const {}, basis: const BasisCurrent(), carryover: true, today: today).byLine;
  });
  tearDownAll(() async {
    if (skip == null) await db.close();
  });

  LineDiagram diagramOf(String line) => lineDiagram(network, line, hits: const {}, today: today);

  test('폐역·옮긴 역·화물 구간을 건너뛴 끝 역과, 이제 서지 않는 역을 뺀 역 수', () {
    for (final (line, start, end, stops) in const [
      ('l_sakurajima_line', 'n_nishikujo', 'n_sakurajima', 4),
      ('l_tohoku_main_line', 'n_tokyo', 'n_morioka', 145),
      ('l_sassho_line', 'n_soen', 'n_hokkaido_iryodaigaku', 14),
      ('l_yosan_line', 'n_takamatsu_kotoku', 'n_uwajima', 95),
      ('l_chikuhi_line', 'n_meinohama', 'n_imari', 31),
    ]) {
      final strip = diagramStrip(network, diagramOf(line));
      expect((strip.startNode, strip.endNode), (start, end), reason: line);
      final branch = resolver.resolve(SpotLine(line))!.active;
      expect((branch.fromNodeId, branch.toNodeId), (start, end), reason: line);
      expect(branch.stops.length - branch.closedStops.length, stops, reason: line);
    }
    // 회사마다 나뉜 줄은 그 회사 구간의 끝이다
    final chuo = {
      for (final operator in browseTree(network, era: BrowseEra.current, hits: const {}, today: today).category('jr')!.operators)
        for (final line in operator.lines)
          if (line.lineId == 'l_chuo_main_line') operator.operatorId: lineStrip(network, line),
    };
    expect({for (final MapEntry(:key, :value) in chuo.entries) key: (value.startNode, value.endNode)}, {
      'o_jr_east': ('n_shinjuku', 'n_shiojiri'),
      'o_jr_central': ('n_shiojiri', 'n_nagoya'),
    });
  }, skip: skip);

  test('모든 현행 노선: 띠의 길이가 현행 진행률의 분모이고, 네 화면의 두 끝이 같다', () {
    final lengths = <String>[], ends = <String>[], single = <String>[];
    for (final MapEntry(key: line, value: score) in current.entries) {
      if (score.denMeters == 0) continue;
      final diagram = diagramOf(line), strip = diagramStrip(network, diagram), list = lineStrip(network, listed[line]!);
      if (strip.totalMeters != score.denMeters || list.totalMeters != score.denMeters) lengths.add('$line ${strip.totalMeters} ${list.totalMeters} ${score.denMeters}');
      final solo = soloLine(network, diagram, hits: const {}).endNodes;
      final branch = resolver.resolve(SpotLine(line))!.active;
      final edges = {for (final route in diagram.routes) for (final section in route.sections) for (final cell in section.scored) cell.edge};
      final own = lineEnds(network, line, day: network.today, edges: edges);
      if (own == null || own.start == own.end) {
        // 「A–A」를 적지 않는다. 노선 상세와 단독 보기는 분기점이라도 끝을 둔다
        single.add(line);
        expect((branch.fromNodeId, branch.toNodeId), (null, null), reason: line);
        expect([strip.startNode, strip.endNode, ...solo], everyElement(isNotNull), reason: line);
        expect(solo, isNotEmpty, reason: line);
        continue;
      }
      final want = (own.start, own.end);
      if ((strip.startNode, strip.endNode) != want || (list.startNode, list.endNode) != want || (branch.fromNodeId, branch.toNodeId) != want || !solo.containsAll([own.start, own.end])) {
        ends.add('$line $want');
      }
      for (final node in [own.start, own.end]) {
        expect(network.isShown(node) && !network.isClosedStation(node), isTrue, reason: '$line $node');
      }
    }
    expect(lengths, isEmpty);
    expect(ends, isEmpty);
    expect(single, unorderedEquals(['l_disney_resort_line', 'l_kintetsu_connecting_line', 'l_tramway_toyama_station_north_south_link']));
  }, skip: skip);

  test('모든 현행 노선: 일부만 타도 띠의 탄 길이가 현행 진행률의 분자이고, 다 타면 한 덩어리다', () {
    int ridden(LineStrip strip) => strip.segments.fold(0, (sum, segment) => sum + segment.to - segment.from);
    // 단위를 셋에 하나 꼴로 탄 것으로 둔다
    final some = {for (final unit in network.data.units) if (unit.n % 3 == 0) unit.n: '2020-01-01'};
    final all = {for (final unit in network.data.units) unit.n: '2020-01-01'};
    final bad = <String>[];
    for (final (hits, complete) in [(some, false), (all, true)]) {
      final scores = scoreTable(network, hits: hits, basis: const BasisCurrent(), carryover: true, today: today).byLine;
      for (final MapEntry(key: line, value: score) in scores.entries) {
        if (score.denMeters == 0) continue;
        final strip = diagramStrip(network, lineDiagram(network, line, hits: hits, today: today));
        if (ridden(strip) != score.numMeters || complete && !strip.complete) bad.add('$line ${ridden(strip)} ${score.numMeters}');
      }
    }
    expect(bad, isEmpty);
  }, skip: skip);

  test('다 없어진 노선의 띠와 끝은 이 노선이 세는 모든 구간이다', () {
    var closed = 0;
    for (final line in network.data.lineOrder) {
      final diagram = diagramOf(line);
      final sections = [for (final route in diagram.routes) ...route.sections];
      if (sections.isEmpty || sections.any((section) => !section.closed)) continue;
      closed++;
      final strip = diagramStrip(network, diagram);
      expect(strip.totalMeters, sections.any((section) => section.counted) ? greaterThan(0) : 0, reason: line);
      expect((strip.startNode, strip.endNode), (diagram.leading!.stops.first.node, diagram.leading!.stops.last.node), reason: line);
      expect(resolver.resolve(SpotLine(line))?.active.closedStops ?? const {}, isEmpty, reason: '$line: 마지막 모습에서는 모두 서던 역이다');
    }
    expect(closed, greaterThan(300));
  }, skip: skip);

  test('이제 서지 않는 역은 폐선 구간의 역이다: 지금 역과 한 자리의 옛 역은 들지 않고, 계통·열차·날짜를 고른 노선에는 없다', () {
    final chikuhi = resolver.resolve(const SpotLine('l_chikuhi_line'), anchorNodeId: 'n_hakata')!;
    expect((chikuhi.matchedAnchorNodeId, chikuhi.anchorRole), ('n_hakata', AnchorRole.closed));
    expect(network.isClosedStation('n_hakata'), isFalse, reason: '다른 노선이 지금도 선다');
    final then = resolver.resolve(const SpotLine('l_chikuhi_line'), day: DateSpan.parse('1980-01-01'), anchorNodeId: 'n_hakata')!;
    expect([then.active.closedStops, then.anchorRole], [isEmpty, AnchorRole.stop]);
    for (final line in current.keys) {
      final branch = resolver.resolve(SpotLine(line))!.active;
      final halting = {for (final node in branch.orderedStopNodes) (network.groupOf(node), network.data.nodeSites[node])};
      for (final node in branch.stops) {
        expect(branch.closedStops.contains(node), !halting.contains((network.groupOf(node), network.data.nodeSites[node])), reason: '$line $node');
      }
    }
    for (final ref in [for (final service in network.data.services) SpotService(service.id), for (final train in network.data.trains) SpotTrain(train.id)]) {
      for (final branch in resolver.resolve(ref)?.branches ?? const <SpotBranch>[]) {
        expect(branch.closedStops, isEmpty, reason: '$ref');
      }
    }
  }, skip: skip);

  test('경유 노선의 거리: 맡은 노선이 계통의 노선과 다른 칸도 빠지지 않는다', () {
    for (final ref in const <SpotlightRef>[
      SpotService('s_tokushima_tokushima_awa_ikeda'),
      SpotTrain('nt_noto_kagaribi'),
      SpotTrain('nt_tsurugisan'),
      SpotTrain('nt_hanayome_noren'),
      SpotTrain('nt_karuizawa_resort'),
    ]) {
      final branch = resolver.resolve(ref)!.active;
      expect(branch.lineMeters.keys, unorderedEquals(branch.lineIds), reason: '$ref');
      expect(branch.lineMeters.values.every((meters) => meters > 0), isTrue, reason: '$ref ${branch.lineMeters}');
      expect(branch.lineMeters.values.fold(0, (a, b) => a + b) / 1000, closeTo(branch.totalKm, 0.1), reason: '$ref');
    }
  }, skip: skip);
}
