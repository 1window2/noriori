import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'support.dart';

// 앞 판에서 적은 기록이 지금 판에서도 읽히는가. 1.2.0의 판에서는 끝 역이나 옛 선형이 지금과 다른 노드·계통이었다.
// 저장된 구간은 고치지 않고 읽을 때만 잇는다 (RouteResolver.record의 stored).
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

  Ride ride(String line, String route, String from, String to, String? date) => Ride(
        rideId: const RideId('old'),
        legs: [
          RideLeg(
            seq: 0,
            lineId: LineId(line),
            routeId: RouteId(route),
            fromNode: NodeId(from),
            toNode: NodeId(to),
            lineLabel: '노선',
            fromLabel: '출발',
            toLabel: '도착',
          ),
        ],
        dateInput: date,
        datasetVersion: '2026-12-24.1',
        createdAt: 1,
        updatedAt: 1,
        deviceId: 'd',
      );

  test('美濃町線 옛 선형: 끝 역이 梅林이던 기록은 옛 자리 梅林(旧)까지로 읽는다', () {
    const route = 'r_minomachi_line_gifu_yanagase_bairin_old';
    final interpreter = RideInterpreter(network);
    // 그 계통의 역이 아니라, 고르는 화면처럼 읽으면 길이 없다
    expect(RouteResolver(network).record(route, 'n_gifu_yanagase', 'n_bairin_meitetsu').reason, ExpandReason.noPathEver);
    for (final date in const [null, '1940-05-01', '194X-XX-XX']) {
      final want = interpreter.ride(ride('l_minomachi_line', route, 'n_gifu_yanagase', 'n_bairin_meitetsu_old', date));
      expect((want.status, want.edges.isNotEmpty), (ResolveStatus.ok, true), reason: '$date');
      for (final back in const [false, true]) {
        final ends = back ? ('n_bairin_meitetsu', 'n_gifu_yanagase') : ('n_gifu_yanagase', 'n_bairin_meitetsu');
        final old = interpreter.ride(ride('l_minomachi_line', route, ends.$1, ends.$2, date));
        expect((old.status, old.km10), (ResolveStatus.ok, want.km10), reason: '$date $back');
        expect({for (final hit in old.edges) hit.edge}, {for (final hit in want.edges) hit.edge}, reason: '$date $back');
      }
    }
  }, skip: skip);

  test('揖斐線: 忠節(旧)에서 본선 계통으로 탄 기록은 떨어져 나간 옛 선형 계통을 거쳐 읽는다', () {
    final interpreter = RideInterpreter(network);
    expect(RouteResolver(network).record('r_ibi_line', 'n_chusetsu_old', 'n_hon_ibi').reason, ExpandReason.noPathEver);
    // 옛 선형이 다니던 날과 날짜 모름
    for (final date in const [null, '1950-05-01']) {
      for (final (from, to) in const [('n_chusetsu_old', 'n_hon_ibi'), ('n_hon_ibi', 'n_chusetsu_old')]) {
        final old = interpreter.ride(ride('l_ibi_line', 'r_ibi_line', from, to, date));
        expect(old.status, ResolveStatus.ok, reason: '$date $from');
        expect(old.date, date, reason: '$date $from');
        // 忠節(旧)–旦ノ島 옛 선형과 그 너머 본선이다
        expect({for (final leg in old.legs) leg.routeId}, {'r_ibi_line_chusetsu_old_dannoshima_old', 'r_ibi_line'}, reason: '$date $from');
        expect(old.km10, greaterThan(150), reason: '$date $from');
        expect({for (final node in old.nodes) node.node}, containsAll(['n_chusetsu_old', 'n_dannoshima', 'n_hon_ibi']), reason: '$date $from');
      }
    }
  }, skip: skip);

  test('저장된 구간은 그대로 둔다', () async {
    final store = RecordStore(db, interpreter: RideInterpreter(network), now: () => 1000);
    final made = ride('l_ibi_line', 'r_ibi_line', 'n_chusetsu_old', 'n_hon_ibi', null);
    await store.apply(Change(before: const [], after: [made]));
    final leg = (await store.ride(const RideId('old')))!.legs.single;
    expect((leg.routeId.value, leg.fromNode.value, leg.toNode.value), ('r_ibi_line', 'n_chusetsu_old', 'n_hon_ibi'));
    expect((await RecordQueries(db).watchReview(today: '2026-12-29').first).rides, 0);
    expect(await RecordQueries(db).watchTotalKm10(today: '2026-12-29').first, greaterThan(150));
  }, skip: skip);
}
