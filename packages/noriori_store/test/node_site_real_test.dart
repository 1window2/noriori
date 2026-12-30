import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'support.dart';

/// 앱에 실린 판의 떨어진 옛 자리(`node.site`, DESIGN §7.2 「지도 자리」).
void main() {
  final master = File('../../apps/noriori/assets/pack/master.sqlite');
  final skip = needsPack([master], '앱에 실을 판이 없다');
  late UserDb db;
  late Network network;
  late DateSpan day;

  setUpAll(() async {
    if (skip != null) return;
    db = UserDb(openDirect(File(':memory:')));
    await db.customStatement("ATTACH 'file:${master.absolute.path}?mode=ro&immutable=1' AS master");
    network = Network(await NetworkReader(db).read());
    day = DateSpan.parse(network.data.asOf!);
  });
  tearDownAll(() async {
    if (skip == null) await db.close();
  });

  test('자리 번호는 역 묶음 번호와 겹치지 않고, 한 번호는 한 묶음의 것이다', () {
    final sites = network.data.nodeSites;
    expect(sites, isNotEmpty);
    expect(sites.values.toSet().intersection(network.data.groupNumbers.values.toSet()), isEmpty);
    final groups = <int, Set<String>>{};
    sites.forEach((node, site) => (groups[site] ??= {}).add(network.groupOf(node)));
    expect(groups.values.where((held) => held.length > 1), isEmpty);
  }, skip: skip);

  test('東名·塩尻·松井田·南稚内·博多의 옛 역은 제 자리이고 지금 역은 묶음의 점이다', () {
    for (final node in const ['n_tona_old', 'n_shiojiri_old', 'n_matsuida_old', 'n_minami_wakkanai_old', 'n_hakata_old']) {
      expect(network.data.nodeSites[node], isNotNull, reason: node);
      expect(network.data.hubs[node], isNull, reason: '$node: 새 역의 승강장 배치에 묶이지 않는다');
      final now = network.stationNodes(node).where((other) => network.data.nodeSites[other] == null);
      expect(now, isNotEmpty, reason: '$node: 역 묶음은 그대로다');
      expect({for (final other in now) network.siteOf(other)}, isNot(contains(network.siteOf(node))));
    }
  }, skip: skip);

  test('자리가 있는 모든 폐역의 역 상세: 그 자리의 줄이 먼저고 지금 서는 노선이 없다', () {
    for (final node in network.data.nodeSites.keys) {
      final unit = stationUnitOf(network, node);
      if (unit == null || unit.viewOnly) continue;
      expect(unit.site, contains(node), reason: node);
      final rows = stationLineRows(network, unit, day, marks: RouteMarks.empty);
      final here = rows.takeWhile((row) => row.here).toList();
      expect(rows.skip(here.length).where((row) => row.here), isEmpty, reason: node);
      expect(here.where((row) => row.line.kind == StationLineKind.stops), isEmpty, reason: node);
      expect(stationStatusOf(network, unit, rows, day), isNot(StationStatus.open), reason: node);
    }
  }, skip: skip);
}
