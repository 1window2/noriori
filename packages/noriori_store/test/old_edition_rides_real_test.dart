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

  test('나뉜 역의 대응표 전부: 나뉘기 전 노드로 적힌 기록이 그 기간에도 날짜 모름으로도 그 계통의 시설로 읽힌다', () {
    final interpreter = RideInterpreter(network);
    final aliases = network.data.nodeAliases;
    expect(aliases, hasLength(greaterThan(150)));
    final wrong = <String>[];
    for (final alias in aliases) {
      final line = network.routes[alias.routeId]?.lineId;
      if (line == null) {
        wrong.add('${alias.routeId}: 계통 없음');
        continue;
      }
      // 그 시설이 서던 첫날에 이웃까지 탄 기록
      final day = later(alias.period.fromHi, network.floorDate);
      if (day.compareTo(alias.period.toLo) >= 0) continue;
      for (final date in [null, day]) {
        final span = date == null ? null : DateSpan.parse(date);
        final next = [
          for (final hop in network.hops(alias.routeId))
            if (hop.a == alias.newNode || hop.b == alias.newNode)
              if (span == null || network.edgeUsable(alias.routeId, hop.edge, span).ridable) hop.a == alias.newNode ? hop.b : hop.a,
        ].where((node) => node != alias.oldNode).firstOrNull;
        if (next == null) continue;
        final want = interpreter.ride(ride(line, alias.routeId, alias.newNode, next, date));
        if (want.status != ResolveStatus.ok) continue;
        final got = interpreter.ride(ride(line, alias.routeId, alias.oldNode, next, date));
        if (got.status != ResolveStatus.ok || got.date != want.date) wrong.add('${alias.routeId} ${alias.oldNode} $date: ${got.status} ${got.date}');
      }
    }
    expect(wrong, isEmpty);
  }, skip: skip);

  test('1.2.0에서 한 노드이던 역의 기록: 小田原市内線의 小田原, 真田傍陽線의 上田', () {
    final interpreter = RideInterpreter(network);
    for (final (line, route, old, now, to, date) in const [
      ('l_odawarashinai_line', 'r_odawarashinai_line', 'n_odawara_odakyu_hakone', 'n_odawara_shinai', 'n_saiwaicho_odawarashinai', '1955-05-01'),
      ('l_sanadasoehi_line', 'r_sanadasoehi_line', 'n_dentetsu_ueda', 'n_ueda_ueda', 'n_kitaote', '1953-05-01'),
      ('l_sanadasoehi_line', 'r_sanadasoehi_line', 'n_ueda_ueda', 'n_dentetsu_ueda', 'n_kitaote', '1965-05-01'),
    ]) {
      for (final (at, back) in [(date, false), (date, true), (null, false)]) {
        final want = interpreter.ride(back ? ride(line, route, to, now, at) : ride(line, route, now, to, at));
        final got = interpreter.ride(back ? ride(line, route, to, old, at) : ride(line, route, old, to, at));
        expect((got.status, got.date), (ResolveStatus.ok, at), reason: '$route $old $at $back');
        // 날짜를 모르면 上田의 두 자리 사이 0 km 칸이 더 들 수 있다. 거리는 같다
        expect(got.km10, want.km10, reason: '$route $old $at $back');
        if (at != null) expect({for (final hit in got.edges) hit.edge}, {for (final hit in want.edges) hit.edge}, reason: '$route $old $at $back');
      }
    }
  }, skip: skip);
}
