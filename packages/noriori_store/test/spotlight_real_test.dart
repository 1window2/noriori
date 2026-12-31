import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'support.dart';

/// 실제 판의 지도 스포트라이트 (DESIGN §7.2): 노선의 두 끝과, 역 상세의 노선 줄에서 열었을 때의 기준역.
void main() {
  final master = File('../../build/master.sqlite');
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
}
