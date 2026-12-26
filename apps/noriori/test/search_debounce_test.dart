import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/features/record/controller/line_search_controller.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

/// 글자마다 기다리지 않고 바로 찾되, 새 검색이 오면 앞 검색의 뒤 쿼리·결과는 버린다 (13회차 찾기 50 ms, 재검증).
void main() {
  test('검색은 기다리지 않고 바로 DB에 묻고, 새 검색이 오면 앞 검색은 결과를 버린다', () async {
    final db = UserDb(openDirect(File(':memory:')));
    addTearDown(db.close);
    final asked = <String>[];
    final gates = <String, Completer<List<SearchHit>>>{};
    final container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        packReaderProvider.overrideWithValue(PackReader(db)),
        searchHitsProvider.overrideWithValue((text) {
          asked.add(text);
          return (gates[text] = Completer<List<SearchHit>>()).future;
        }),
        networkProvider.overrideWithValue(
          Network(const NetworkData(routes: [NetRoute(id: 'r', lineId: 'l', role: 'main', fromNode: 'a', toNode: 'b', closed: false)], edges: [], routeEdges: [], stops: [], attrs: [], lives: [], units: [], publicNodes: {}, nodeGroups: {})),
        ),
        nameBookProvider.overrideWithValue(const NameBook(lines: {'l': '다치카와선'}, routes: {}, operators: {})),
        todayProvider.overrideWithValue('2026-12-18'),
      ],
    );
    addTearDown(container.dispose);
    final first = container.listen(lineSearchProvider('다'), (_, _) {});
    final pending = container.read(lineSearchProvider('다').future);
    // 타이머 없이 곧바로 DB에 묻는다
    expect(asked, ['다']);
    first.close();
    final next = container.listen(lineSearchProvider('다치'), (_, _) {});
    expect(asked, ['다', '다치']);
    await Future<void>.delayed(Duration.zero);
    // 앞 검색의 조회가 늦게 끝나도 결과를 버린다(뒤 쿼리를 내지 않는다)
    gates['다']!.complete(const [SearchHit(kind: 'line', id: 'l')]);
    expect(await pending, isEmpty);
    gates['다치']!.complete(const [SearchHit(kind: 'line', id: 'l')]);
    final rows = await container.read(lineSearchProvider('다치').future);
    expect(rows.map((row) => row.title), ['다치카와선']);
    next.close();
  });
}
