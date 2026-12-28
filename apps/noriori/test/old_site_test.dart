import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/router.dart' show mapSelectionOf;
import 'package:noriori/features/record/controller/line_search_controller.dart';
import 'package:noriori/features/record/controller/station_detail_controller.dart' show StationTarget;

import 'real_pack_rig.dart';

// 떨어진 옛 자리의 폐역(東名（旧）): 찾기의 줄과 지도의 고리 (DESIGN §7.2·§8.4). 실제 판으로 돈다.
void main() {
  late RealPack rig;
  setUpAll(() async {
    if (noPack == null) rig = await RealPack.open();
  });
  tearDownAll(() async {
    if (noPack == null) await rig.close();
  });

  testWidgets('찾기: 옮긴 역의 옛 줄은 흐리고 지금 역의 줄은 흐리지 않다', skip: noPack != null, (tester) async {
    final container = rig.container();
    addTearDown(container.dispose);
    for (final (text, old, now) in const [
      ('東名', 'n_tona_old', 'n_tona'),
      ('塩尻', 'n_shiojiri_old', 'n_shiojiri'),
      ('松井田', 'n_matsuida_old', 'n_matsuida'),
      ('南稚内', 'n_minami_wakkanai_old', 'n_minami_wakkanai'),
    ]) {
      final rows = (await tester.runAsync(() => container.read(lineSearchProvider(text).future)))!;
      List<bool> dim(String node) => [for (final row in rows) if (row.fromNode == node || row.id == node) row.dim];
      expect(dim(old), allOf(isNotEmpty, everyElement(isTrue)), reason: '$text 옛 역');
      expect(dim(now), allOf(isNotEmpty, contains(isFalse)), reason: '$text 지금 역');
    }
  });

  testWidgets('찾기: 흐린 옛 역의 줄에는 새 역의 계통 기호가 없다', skip: noPack != null, (tester) async {
    final container = rig.container();
    addTearDown(container.dispose);
    final badges = await tester.runAsync(() => container.read(stationBadgesProvider((node: 'n_shiojiri_old', lineId: 'l_chuo_main_line', dim: true)).future));
    final now = await tester.runAsync(() => container.read(stationBadgesProvider((node: 'n_shiojiri', lineId: 'l_chuo_main_line', dim: false)).future));
    // 새 역에는 계통의 기호(CO)가 있고, 옛 역은 노선 색 칩뿐이다
    expect(now!.map((badge) => badge.code), contains('CO'));
    expect(badges!.map((badge) => badge.code).nonNulls, isEmpty);
  });

  testWidgets('지도의 고리: 옛 역은 제 점에, 환승역에 든 새 역은 환승역에 두른다', skip: noPack != null, (tester) async {
    final network = rig.network;
    for (final node in const ['n_tona_old', 'n_shiojiri_old', 'n_hakata_old']) {
      final ring = mapSelectionOf(network, StationTarget(node))!;
      expect((ring.node, ring.site, ring.hub), (node, network.data.nodeSites[node], null), reason: node);
    }
    final hakata = mapSelectionOf(network, StationTarget('n_hakata'))!;
    expect(hakata.hub, isNotNull);
    expect(hakata.site, network.data.groupNumbers[network.groupOf('n_hakata')]);
  });
}
