import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'support.dart';

/// 실제 판으로 본 한 번에 기록의 경계 판정 (DESIGN §6.1, v1.1.0 설계 §3.3·§10).
void main() {
  final master = File('../../build/master.sqlite');
  final names = File('../../build/names.sqlite');
  final skip = needsPack([master, names], '판이 없다');
  const today = '2026-12-21';

  late UserDb db;
  late PackReader reader;
  late Network network;

  setUpAll(() async {
    if (skip != null) return;
    db = UserDb(openDirect(File(':memory:')));
    await db.customStatement("ATTACH 'file:${master.absolute.path}?mode=ro&immutable=1' AS master");
    await db.customStatement("ATTACH 'file:${names.absolute.path}?mode=ro&immutable=1' AS names");
    reader = PackReader(db);
    network = Network(await NetworkReader(db).read());
  });

  tearDownAll(() async {
    if (skip == null) await db.close();
  });

  /// 경로의 경계마다 판정. 앱과 같이 날짜 모름이면 승계 표 연결까지 읽는다.
  Future<List<BoundaryCall>> calls(Journey journey) async {
    final out = <BoundaryCall>[];
    for (var i = 0; i + 1 < journey.legs.length; i++) {
      final a = journey.legs[i];
      final b = journey.legs[i + 1];
      final carry = journey.day == null;
      out.add(judgeBoundary(
        network,
        a,
        b,
        linksA: await reader.routeLinks(a.routeId, carryover: carry),
        linksB: await reader.routeLinks(b.routeId, carryover: carry),
        day: journey.day,
      ));
    }
    return out;
  }

  Journey find(String from, String to, String? date) {
    final journey = findJourney(network, from, to, date: date == null ? null : DateSpan.parse(date), today: today);
    expect(journey, isNotNull, reason: '$from → $to 경로');
    return journey!;
  }

  String describe(Journey journey) => [for (final leg in journey.legs) '${leg.routeId}:${leg.from}>${leg.to}'].join(' | ');

  test('小倉→下関: 門司에서 鹿児島本線→山陽本線은 직통 근거(C)라 토글, 처음 켜짐, 「직통 가능」', () async {
    final journey = find('n_kokura', 'n_shimonoseki', '2026-12-01');
    expect([for (final leg in journey.legs) leg.lineId], ['l_kagoshima_main_line', 'l_sanyo_main_line'], reason: describe(journey));
    expect(journey.legs.first.to, 'n_moji');
    final call = (await calls(journey)).single;
    expect(call.kind, BoundaryKind.through);
    expect(call.toggle, isTrue);
    expect(call.defaultAlighted, isTrue);
    expect(call.through, isTrue);
  }, skip: skip);

  test('名鉄 名古屋本線→犬山線: 枇杷島分岐점은 같은 노드에서 내릴 수 없어 통과 고정(P)', () async {
    final journey = find('n_meitetsu_nagoya', 'n_iwakura_meitetsu', '2026-12-01');
    expect([for (final leg in journey.legs) leg.lineId], ['l_nagoya_main_line', 'l_inuyama_line'], reason: describe(journey));
    expect(journey.legs.first.to, 'n_biwajima_junction');
    final call = (await calls(journey)).single;
    expect(call.kind, BoundaryKind.passed);
    expect(call.toggle, isFalse);
    expect(call.defaultAlighted, isFalse);
  }, skip: skip);

  test('岩見沢: 旭川 쪽에서 函館本線→室蘭本線은 직통(C), 札幌 쪽에서는 방향 전환(R). 둘 다 토글·처음 켜짐·「직통 가능」', () async {
    final north = find('n_takikawa', 'n_kurisawa', '2026-12-01');
    final south = find('n_sapporo', 'n_kurisawa', '2026-12-01');
    for (final journey in [north, south]) {
      expect([for (final leg in journey.legs) leg.lineId], ['l_hakodate_main_line', 'l_muroran_main_line'], reason: describe(journey));
      expect(journey.legs.first.to, 'n_iwamizawa');
    }
    final n = (await calls(north)).single;
    final s = (await calls(south)).single;
    expect([n.kind, s.kind], [BoundaryKind.through, BoundaryKind.reversal]);
    for (final call in [n, s]) {
      expect([call.toggle, call.defaultAlighted, call.through], [true, true, true]);
    }
  }, skip: skip);

  test('塩尻: 中央本線(名古屋 쪽)→篠ノ井線은 직통(C)', () async {
    final journey = find('n_nakatsugawa', 'n_matsumoto', '2026-12-01');
    expect([for (final leg in journey.legs) leg.lineId], ['l_chuo_main_line', 'l_shinonoi_line'], reason: describe(journey));
    expect((await calls(journey)).single.kind, BoundaryKind.through);
  }, skip: skip);

  test('鵜沼: 高山本線→名鉄犬山線(新鵜沼, 다른 노드)은 1990년 직통(C, other_node), 2002년 도보 환승(W)', () async {
    String line(String route) => network.routes[route]!.lineId;
    final a = JourneyLeg(lineId: line('r_takayama_main_line'), routeId: 'r_takayama_main_line', from: 'n_gifu', to: 'n_unuma', meters: 0);
    final b = JourneyLeg(lineId: line('r_inuyama_line'), routeId: 'r_inuyama_line', from: 'n_shin_unuma', to: 'n_inuyama', meters: 0);
    Future<BoundaryCall> on(String date) async => judgeBoundary(network, a, b,
        linksA: await reader.routeLinks(a.routeId), linksB: await reader.routeLinks(b.routeId), day: DateSpan.parse(date));
    expect((await on('1990-06-01')).kind, BoundaryKind.through);
    final walk = await on('2002-06-01');
    expect(walk.kind, BoundaryKind.walk);
    expect([walk.toggle, walk.defaultAlighted], [false, true]);
  }, skip: skip);

  test('같은 역의 다른 노드끼리 이어진 선로(상대 노드 칸이 빔)는 도보가 아니라 직통(C)이다: 鵜沼 鵜沼連絡線→高山本線(1990), 新藤原 会津鬼怒川線→鬼怒川線', () async {
    final unuma = find('n_inuyama', 'n_sakahogi', '1990-06-01');
    expect([for (final leg in unuma.legs) leg.routeId], ['r_inuyama_line', 'r_unuma_connecting_line', 'r_takayama_main_line'], reason: describe(unuma));
    expect((unuma.legs[1].to, unuma.legs[2].from), ('n_unuma_meitetsu', 'n_unuma'));
    expect([for (final call in await calls(unuma)) call.kind], everyElement(BoundaryKind.through));

    final fujiwara = find('n_yunishigawa_onsen', 'n_kinugawa_onsen', '2026-12-01');
    expect([for (final leg in fujiwara.legs) leg.routeId], ['r_aizu_kinugawa_line', 'r_kinugawa_line'], reason: describe(fujiwara));
    expect(fujiwara.legs.first.to, isNot(fujiwara.legs.last.from));
    final call = (await calls(fujiwara)).single;
    expect([call.kind, call.toggle, call.defaultAlighted], [BoundaryKind.through, true, true]);
  }, skip: skip);

  test('湘南新宿ライン: 계통 접점(大崎 山手線→大崎支線)은 운행 계통(S)', () async {
    String line(String route) => network.routes[route]!.lineId;
    final a = JourneyLeg(lineId: line('r_yamanote_line'), routeId: 'r_yamanote_line', from: 'n_tabata_tohoku_main', to: 'n_osaki', meters: 0);
    final b = JourneyLeg(lineId: line('r_osaki_branch_line'), routeId: 'r_osaki_branch_line', from: 'n_osaki', to: 'n_nishi_oi', meters: 0);
    final call = judgeBoundaryEarly(network, a, b, day: DateSpan.parse(today));
    expect(call?.kind, BoundaryKind.service);
    expect([call!.toggle, call.defaultAlighted, call.through], [true, true, true]);
  }, skip: skip);

  test('날짜 모름 + 폐선 계통: 승계 표 연결(route_link_carryover)까지 읽으면 근거 없음(U)이 아니다 (会津鉄道→旧 会津線)', () async {
    String line(String route) => network.routes[route]!.lineId;
    final a = JourneyLeg(lineId: line('r_aizu_line_aizu'), routeId: 'r_aizu_line_aizu', from: 'n_amaya', to: 'n_ashinomaki_onsen', meters: 0);
    final b = JourneyLeg(
        lineId: line('r_aizu_line_ashinomaki_onsen_yunokami_onsen'),
        routeId: 'r_aizu_line_ashinomaki_onsen_yunokami_onsen',
        from: 'n_ashinomaki_onsen',
        to: 'n_kuwabara',
        meters: 0);
    Future<BoundaryCall> read({required bool carry}) async => judgeBoundary(network, a, b,
        linksA: await reader.routeLinks(a.routeId, carryover: carry), linksB: await reader.routeLinks(b.routeId, carryover: carry), day: null);
    expect((await read(carry: true)).kind, BoundaryKind.through);
    expect((await read(carry: false)).kind, BoundaryKind.unknown, reason: '승계 표 없이는 근거가 없다');
  }, skip: skip);

  test('불변식: 판의 모든 운행 계통 부분 접점은 S이고, 계통을 빼면 C·R이며 W·X·P·U는 0건', () async {
    final d = network.data;
    final bare = Network(NetworkData(
      routes: d.routes,
      edges: d.edges,
      routeEdges: d.routeEdges,
      stops: d.stops,
      attrs: d.attrs,
      lives: d.lives,
      units: d.units,
      publicNodes: d.publicNodes,
      nodeGroups: d.nodeGroups,
      groupNumbers: d.groupNumbers,
      operators: d.operators,
      lineOrder: d.lineOrder,
      shinkansenLines: d.shinkansenLines,
      edgePrefs: d.edgePrefs,
      eraMeters: d.eraMeters,
      oneWays: d.oneWays,
      stopDirections: d.stopDirections,
      members: d.members,
      lineDups: d.lineDups,
      seasonOff: d.seasonOff,
      seasonRules: d.seasonRules,
      kmPeriods: d.kmPeriods,
      carryoverStops: d.carryoverStops,
      redirects: d.redirects,
      floorDate: d.floorDate,
      asOf: d.asOf,
    ));
    var junctions = 0;
    final wrong = <String>[];
    for (final service in d.services) {
      for (final edition in service.editions) {
        // 끝난 판은 날짜 모름(모든 날·승계 표 포함)으로, 지금 판은 오늘로 본다
        final day = edition.period.ended ? null : DateSpan.parse(today);
        for (var k = 0; k + 1 < edition.parts.length; k++) {
          final p = edition.parts[k];
          final q = edition.parts[k + 1];
          final a = JourneyLeg(lineId: network.routes[p.routeId]!.lineId, routeId: p.routeId, from: p.from, to: p.to, meters: 0);
          final b = JourneyLeg(lineId: network.routes[q.routeId]!.lineId, routeId: q.routeId, from: q.from, to: q.to, meters: 0);
          final linksA = await reader.routeLinks(a.routeId, carryover: day == null);
          final linksB = await reader.routeLinks(b.routeId, carryover: day == null);
          junctions++;
          final withService = judgeBoundary(network, a, b, linksA: linksA, linksB: linksB, day: day);
          final without = judgeBoundary(bare, a, b, linksA: linksA, linksB: linksB, day: day);
          if (withService.kind != BoundaryKind.service || !{BoundaryKind.through, BoundaryKind.reversal}.contains(without.kind)) {
            wrong.add('${service.id} ${p.routeId}:${p.to} → ${q.routeId}:${q.from} = ${withService.kind.name} / ${without.kind.name}');
          }
        }
      }
    }
    expect(junctions, greaterThan(100));
    expect(wrong, isEmpty);
  }, skip: skip);

  test('福島 東北本線→奥羽本線(1991 이후, 궤간 분리): transfer만 있어 환승 고정(X)', () async {
    final journey = find('n_matsukawa', 'n_yonezawa', '2000-05-01');
    expect([for (final leg in journey.legs) leg.lineId], ['l_tohoku_main_line', 'l_ou_main_line'], reason: describe(journey));
    final call = (await calls(journey)).single;
    expect(call.kind, BoundaryKind.cut, reason: describe(journey));
    expect(call.toggle, isFalse);
    expect(call.defaultAlighted, isTrue);
  }, skip: skip);
}
