import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'support.dart';

// 고리를 도는 계통과 올가미 노선. 같은 역이 두 번 나오는 자리와 고리 밖 줄기역을 실제 판으로 본다 (DESIGN §2.8 G).
void main() {
  final master = File('../../build/master.sqlite');
  final skip = needsPack([master], '판이 없다');
  late UserDb db;
  late Network network;

  setUpAll(() async {
    if (skip != null) return;
    db = UserDb(openDirect(File(':memory:')));
    await db.customStatement("ATTACH 'file:${master.absolute.path}?mode=ro&immutable=1' AS master");
    network = Network(await NetworkReader(db).read());
  });
  tearDownAll(() async {
    if (skip == null) await db.close();
  });

  test('고리 계통 전부: 이웃한 두 자리 사이는 어느 자리에서나 한 칸이다', () {
    final splitter = ServiceSplitter(network);
    var loops = 0, twice = 0;
    for (final service in network.data.services.where((service) => service.closed)) {
      for (final edition in service.editions) {
        final stops = splitter.stops(service, ServiceSplitter.lastDay(edition), edition: edition);
        if (!splitter.loops(service, stops)) continue;
        loops++;
        final nodes = [for (final stop in stops.take(stops.length - 1)) stop.node];
        if (nodes.toSet().length < nodes.length) twice++;
        final turns = splitter.turns(service, stops, ServiceSplitter.lastDay(edition));
        for (var at = 0; at + 1 < stops.length; at++) {
          for (final up in turns) {
            final (from, to) = up ? (stops[at], stops[at + 1]) : (stops[at + 1], stops[at]);
            final way = splitter.path(service, stops, from, to, date: ServiceSplitter.lastDay(edition), up: up);
            expect(way, hasLength(2), reason: '${service.id} ${from.node}[${from.index}] → ${to.node}[${to.index}] $up');
          }
        }
      }
    }
    expect(loops, greaterThan(10));
    expect(twice, greaterThan(0), reason: '같은 역이 두 번 나오는 고리가 있다');
  }, skip: skip);

  test('伊予鉄 1号線: 市役所前에서 돌아온 南堀端까지는 한 칸이고, 처음의 南堀端는 다른 자리다', () {
    final splitter = ServiceSplitter(network);
    final service = network.data.services.firstWhere((service) => service.id == 's_iyotetsu_1');
    final stops = splitter.stops(service, null);
    final both = [for (final stop in stops) if (stop.node == 'n_minamihoribata') stop];
    expect(both, hasLength(2));
    final before = stops[both.last.index - 1];
    expect([for (final stop in splitter.path(service, stops, before, both.last)) stop.index], [before.index, both.last.index]);
    expect(splitter.path(service, stops, before, both.first).length, greaterThan(2));
    expect(ServiceSplitter.samePlace(stops, both.first, both.last), isFalse);
  }, skip: skip);

  test('닫힌 계통 전부: 고리 밖 줄기역에서는 한 바퀴를 돌 수 없고, 고리의 역에서는 고리만 돈다', () {
    final resolver = RouteResolver(network);
    final stems = <String>{};
    for (final route in network.routes.values.where((route) => route.closed)) {
      final ring = resolver.ringNodes(route.id);
      if (ring.isEmpty) continue;
      for (final stop in network.stops(route.id)) {
        final lap = resolver.lap(route.id, stop.node);
        if (!ring.contains(stop.node)) {
          stems.add(stop.node);
          expect((lap.status, lap.edges.length), (ResolveStatus.invalid, 0), reason: '${route.id} ${stop.node}');
        } else if (lap.edges.isNotEmpty) {
          expect(lap.edges.expand((edge) => [network.edges[edge]!.from, network.edges[edge]!.to]).every(ring.contains), isTrue, reason: '${route.id} ${stop.node}');
        }
      }
    }
    expect(stems, contains('n_hikarigaoka'));
  }, skip: skip);
}
