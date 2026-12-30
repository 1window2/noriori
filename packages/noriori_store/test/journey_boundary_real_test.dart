import 'dart:convert';
import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'support.dart';

/// 실제 판으로 본 한 번에 기록의 경계 판정 (DESIGN §6.1).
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

  // 지금은 공식 안내가 小倉–下関을 山陽本線 한 계통으로 적어 S다. 그 안내를 확인한 날(2004-10-30) 앞은 계통이 아마라 선로 판정(C) 그대로다
  test('小倉→下関(1999): 門司에서 鹿児島本線→山陽本線은 직통 근거(C)라 토글, 처음 켜짐, 「직통 가능」', () async {
    final journey = find('n_kokura', 'n_shimonoseki', '1999-06-01');
    expect([for (final leg in journey.legs) leg.lineId], ['l_kagoshima_main_line', 'l_sanyo_main_line'], reason: describe(journey));
    expect(journey.legs.first.to, 'n_moji');
    final call = (await calls(journey)).single;
    expect(call.kind, BoundaryKind.through);
    expect(call.toggle, isTrue);
    expect(call.defaultAlighted, isTrue);
    expect(call.through, isTrue);
    expect(call.byService, Sure.maybe);
    for (final day in ['2000-09-01', '2004-10-30', '2010-06-01', '2026-12-01']) {
      final sure = (await calls(find('n_kokura', 'n_shimonoseki', day))).single;
      expect((sure.kind, sure.byService, sure.toggle, sure.defaultAlighted), (BoundaryKind.service, Sure.yes, true, true), reason: day);
    }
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

  test('계통의 이음은 그 열차가 다니는 쪽에서 올 때만이다: 東神奈川의 横浜線, 塩尻의 中央本線', () async {
    for (final (from, to, kind) in [
      ('n_shin_koyasu', 'n_machida_yokohama', BoundaryKind.unknown),
      ('n_machida_yokohama', 'n_shin_koyasu', BoundaryKind.unknown),
      ('n_okaya', 'n_matsumoto', BoundaryKind.service),
      ('n_matsumoto', 'n_okaya', BoundaryKind.service),
      ('n_nakatsugawa', 'n_matsumoto', BoundaryKind.through),
    ]) {
      final journey = find(from, to, '2026-12-01');
      expect(journey.legs, hasLength(2), reason: describe(journey));
      final call = (await calls(journey)).single;
      if (kind == BoundaryKind.unknown) {
        expect(call.byService, Sure.no, reason: '$from → $to $call');
      } else {
        expect(call.kind, kind, reason: '$from → $to');
      }
    }
  }, skip: skip);

  test('塩尻: 中央本線(名古屋 쪽)→篠ノ井線은 직통(C)', () async {
    final journey = find('n_nakatsugawa', 'n_matsumoto', '2026-12-01');
    expect([for (final leg in journey.legs) leg.lineId], ['l_chuo_main_line', 'l_shinonoi_line'], reason: describe(journey));
    expect((await calls(journey)).single.kind, BoundaryKind.through);
  }, skip: skip);

  test('鵜沼: 高山本線→名鉄犬山線(新鵜沼, 다른 역)은 늘 도보 환승(W). 직통하던 1990년에는 걷지 않고 연락선을 탄다', () async {
    String line(String route) => network.routes[route]!.lineId;
    final a = JourneyLeg(lineId: line('r_takayama_main_line'), routeId: 'r_takayama_main_line', from: 'n_gifu', to: 'n_unuma', meters: 0);
    final b = JourneyLeg(lineId: line('r_inuyama_line'), routeId: 'r_inuyama_line', from: 'n_shin_unuma', to: 'n_inuyama', meters: 0);
    Future<BoundaryCall> on(String date) async => judgeBoundary(network, a, b,
        linksA: await reader.routeLinks(a.routeId), linksB: await reader.routeLinks(b.routeId), day: DateSpan.parse(date));
    expect((await on('1990-06-01')).kind, BoundaryKind.walk);
    expect(network.walkable('n_unuma', 'n_shin_unuma', DateSpan.parse('1990-06-01')), isFalse);
    expect(network.walkable('n_unuma', 'n_shin_unuma', DateSpan.parse('2002-06-01')), isTrue);
    final walk = await on('2002-06-01');
    expect(walk.kind, BoundaryKind.walk);
    expect([walk.toggle, walk.defaultAlighted], [false, true]);
  }, skip: skip);

  test('걷는 쌍과 시간은 자료의 환승 행과 역 좌표에서 온다: 三ノ宮–三宮 1분', () {
    // 환승의 갈래: 다른 역 쌍은 간접환승, 같은 역(池袋)과 지도가 한 환승역으로 그리는 두 역(大阪梅田 阪急–阪神)은 환승
    final now = DateSpan.parse('2026-12-22');
    expect(network.transferKind('n_sannomiya', 'n_sannomiya_kobe_city', now), TransferKind.indirect);
    expect(network.sameStation('n_osaka_umeda_hankyu', 'n_osaka_umeda_hanshin'), isFalse);
    expect(network.transferKind('n_osaka_umeda_hankyu', 'n_osaka_umeda_hanshin', now), TransferKind.direct);
    expect(network.transferKind('n_ikebukuro', 'n_ikebukuro_tokyo_metro', now), TransferKind.direct);
    expect(network.walkable('n_sannomiya', 'n_sannomiya_kobe_city', DateSpan.parse('2026-12-22')), isTrue);
    expect(network.walkMinutes('n_sannomiya', 'n_sannomiya_kobe_city'), 1);
    expect(network.walkMinutes('n_sannomiya', 'n_tokyo'), isNull);
    // 옛 정류장 金沢駅前은 좌표가 없다. 쌍은 그대로 걷고 시간만 모른다
    expect(network.walkable('n_kanazawa', 'n_kanazawa_ekimae', DateSpan.parse('1960-06-01')), isTrue);
    expect(network.walkMinutes('n_kanazawa', 'n_kanazawa_ekimae'), 0);
  }, skip: skip);

  test('더 늦고 환승도 적지 않은 걷는 길은 1번이 아니다. 더 빠르면 1번이다', () {
    for (final (from, to, date, walks) in const [
      ('n_toriimoto', 'n_katata', '1975-06-15', false), // 膳所⇢京阪膳所로 8 km를 줄이고 환승 2번이 는다
      ('n_kyodo', 'n_ikejiri_ohashi', '2026-12-22', false),
      ('n_omiya', 'n_chiba', '2026-12-22', false),
      ('n_shimo_shinjo', 'n_osakajokoen', '2026-12-22', true), // 扇町⇢天満
    ]) {
      final all = planJourneyChoices(network, from, to, date: DateSpan.parse(date), today: '2026-12-22').all;
      final legs = all.first.journey.legs;
      final walked = [for (var i = 1; i < legs.length; i++) !network.sameStation(legs[i - 1].to, legs[i].from)].contains(true);
      expect(walked, walks, reason: '$from→$to ${describe(all.first.journey)}');
      final preferred = planJourneyDefault(network, from, to, date: DateSpan.parse(date), today: '2026-12-22').preferred as Journey;
      expect(preferred.pathKey, all.first.journey.pathKey, reason: '$from→$to');
    }
  }, skip: skip);

  test('회사가 환승으로 안내하는 두 역만 걷는다. 가까워도 안내가 없으면 걷지 않는다', () {
    for (final (x, y, guided) in const [
      ('n_gifu', 'n_meitetsu_gifu', true), // 岐阜–名鉄岐阜
      ('n_fukushima_hanshin', 'n_shin_fukushima', true), // 福島(阪神)–新福島
      ('n_fukushima_osaka_loop', 'n_shin_fukushima', false), // 福島(大阪環状線)–新福島
      ('n_fushimi_momoyama', 'n_momoyamagoryo_mae', false), // 伏見桃山–桃山御陵前
      ('n_suma', 'n_sanyo_suma', false), // 須磨–山陽須磨
    ]) {
      expect(network.data.publicNodes, containsAll([x, y]));
      expect(network.walkable(x, y, DateSpan.parse('2026-12-22')), guided, reason: '$x–$y');
      if (!guided) expect(network.walkable(x, y, null), isFalse, reason: '$x–$y 모든 날');
    }
  }, skip: skip);

  test('도보환승 쌍은 한 번에 기록만 걷고, 걷는 시간은 자료에 적힌 값이며, 노선의 환승 행에는 없다', () async {
    final rows = await db.customSelect('SELECT node_a, node_b, minutes FROM master.walk_pair').get();
    final linked = {
      for (final row in await db
          .customSelect('SELECT DISTINCT s.node_id AS a, l.other_node AS b FROM master.route_link l '
              'JOIN master.route_stop s ON s.route_id = l.route_id AND s.seq = l.seq WHERE l.other_node IS NOT NULL')
          .get())
        (row.read<String>('a'), row.read<String>('b')),
    };
    final now = DateSpan.parse('2026-12-22');
    expect(rows, isNotEmpty);
    for (final row in rows) {
      final (a, b, minutes) = (row.read<String>('node_a'), row.read<String>('node_b'), row.read<int>('minutes'));
      for (final (x, y) in [(a, b), (b, a)]) {
        expect(network.walkable(x, y, now), isTrue, reason: '$x–$y');
        expect(network.transferKind(x, y, now), TransferKind.walk, reason: '$x–$y');
        expect(network.walkMinutes(x, y), minutes, reason: '$x–$y');
        expect(linked, isNot(contains((x, y))), reason: '$x–$y');
      }
    }
  }, skip: skip);

  test('걷는 쌍은 모두 회사 안내나 문서의 근거가 있거나 한 역이 나뉘고 옮긴 두 자리이고, 싣지 않은 쌍(transfer-pairs-out.csv)은 하나도 걷지 않는다', () async {
    final walks = {
      for (final walk in network.data.walks)
        if (!walk.track && !network.sameStation(walk.from, walk.to)) (walk.from, walk.to),
    };
    expect(walks.length, greaterThan(500));
    // 나뉜 역(近鉄丹波橋–丹波橋)과 옮긴 역(仙台의 옛 仙石線 자리)은 근거 행을 따로 두지 않는다 (DESIGN 「환승 쌍」)
    const kinds = {'official', 'hand', 'split', 'moved'};
    final backed = {
      for (final row in await db.customSelect('SELECT node_a, node_b, basis FROM master.hub_pair UNION ALL SELECT node_a, node_b, \'["official"]\' FROM master.walk_pair').get())
        if ((jsonDecode(row.read('basis')) as List).any(kinds.contains)) ...{
          (row.read<String>('node_a'), row.read<String>('node_b')),
          (row.read<String>('node_b'), row.read<String>('node_a')),
        },
    };
    expect(walks.difference(backed), isEmpty);
    final out = [
      for (final line in File('../../docs/research/transfer-pairs-out.csv').readAsLinesSync().skip(1))
        if (line.split(',') case [final a, final b, ...]) (a, b),
    ];
    expect(out.length, greaterThan(150));
    expect([for (final (a, b) in out) if (network.walkable(a, b, null)) '$a–$b'], isEmpty);
  }, skip: skip);

  // 다른 두 노선이 직통하지만 전 구간의 공식 이름이 없어 계통으로 두지 않는다. 한 번에 기록으로 두 노선을 잇고 경계를 통과로 둘 수 있다
  for (final (from, to, at, lines) in [
    ('n_takahama_iyotetsu', 'n_yokogawara', 'n_matsuyama_city_iyotetsu_gunchu', ['l_takahama_line', 'l_yokogawara_line']),
    ('n_yodoyabashi_keihan', 'n_demachiyanagi_keihan', 'n_sanjo_keihan_keihan_main', ['l_keihan_main_line', 'l_oto_line']),
    ('n_kawagoe', 'n_hachioji', 'n_komagawa', ['l_kawagoe_line', 'l_hachiko_line']),
  ]) {
    test('$from → $to: 두 노선을 지나는 여정 하나이고 $at 경계를 통과로 둘 수 있다', () async {
      for (final (a, b, order) in [(from, to, lines), (to, from, lines.reversed.toList())]) {
        final journey = find(a, b, '2026-11-01');
        expect([for (final leg in journey.legs) leg.lineId], order, reason: describe(journey));
        expect(journey.legs.first.to, at);
        final call = (await calls(journey)).single;
        expect([call.toggle, call.through], [true, true], reason: call.kind.name);
      }
    }, skip: skip);
  }

  test('뺀 계통(京阪本線・鴨東線)으로 남은 기록은 두 노선 구간 그대로 읽히고 법적 노선으로 보인다', () async {
    expect(network.data.services.where((s) => s.id == 's_keihan_main'), isEmpty);
    expect(network.resolveId('s_keihan_main').fate, IdFate.tombstone);
    final journey = find('n_yodoyabashi_keihan', 'n_demachiyanagi_keihan', '2026-11-01');
    Ride ride(String id, {ServiceId? service, String? shown}) => Ride(
          rideId: RideId(id),
          serviceId: service,
          legs: [
            for (final (seq, leg) in journey.legs.indexed)
              RideLeg(
                seq: seq,
                lineId: LineId(leg.lineId),
                routeId: RouteId(leg.routeId),
                fromNode: NodeId(leg.from),
                toNode: NodeId(leg.to),
                lineLabel: leg.lineId,
                fromLabel: leg.from,
                toLabel: leg.to,
                shownServiceId: shown,
              ),
          ],
          dateInput: '2026-11-01',
          datasetVersion: 'old',
          createdAt: 1,
          updatedAt: 1,
          deviceId: 'd',
        );
    final interpreter = RideInterpreter(network);
    final old = interpreter.ride(ride('a', service: const ServiceId('s_keihan_main'), shown: 's_keihan_main'));
    final plain = interpreter.ride(ride('b'));
    expect(old.status, ResolveStatus.ok);
    expect([for (final hit in old.edges) hit.edge], [for (final hit in plain.edges) hit.edge]);
    expect(old.km10, plain.km10);
    expect(old.km10, greaterThan(500));
    expect(await reader.serviceNames(['s_keihan_main']), isEmpty);
    // 기록 목록도 ID가 아니라 노선 이름을 쓴다
    const row = RideSummary(
      rideId: RideId('a'),
      status: ResolveStatus.ok,
      lineLabel: '저장된 노선',
      fromLabel: 'a',
      toLabel: 'b',
      lineId: 'l_keihan_main_line',
      fromNode: 'n_yodoyabashi_keihan',
      toNode: 'n_demachiyanagi_keihan',
      dateInput: '2026-11-01',
      serviceId: ServiceId('s_keihan_main'),
      createdAtMs: 1,
      updatedAtMs: 1,
    );
    final named = (await reader.currentNames([row])).single;
    expect((named.serviceName, named.lineLabel), (null, '케이한 본선'));
    final marks = legMarks(network, journey, await calls(journey),
        picks: const ['s_keihan_main', 's_keihan_main'], marks: await reader.routeMarks());
    expect([for (final m in marks) (m.serviceId, m.shownLineId, m.code)], [(null, 'l_keihan_main_line', 'KH'), (null, 'l_oto_line', 'KH')]);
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

  // 접점마다 두 가지를 따로 본다.
  // 1. 선로: 운행 계통 표·정차를 보지 않는 [judgeTrack]이 C·R이다. 서지 않는 분기점에서도 본다(전에는 P로 끝나 선로를 보지 못했다).
  //    예외는 되짚기뿐이다: 앞뒤 부분이 같은 계통이고 같은 노드에서 만나면(富山駅·岩瀬浜) 같은 선로로 되돌아가는 것이라 두 노선을 잇는
  //    연결 행이 있을 수 없다. 두 부분이 그 노드의 같은 칸을 쓰는지로 확인한다. 옛 선로가 같은 노선의 본선에 역 없이 붙는 점(南木曽–田立)도
  //    연결 행이 없다(옛 경로는 본선과 한 줄이라 컴파일이 만들지 않는다). 그날 두 쪽 칸이 그 노드에서 만나는지로 확인한다.
  // 2. 판정: S다. 그 노드가 두 계통 가운데 한쪽에서 그날 정류장이 아니면(分岐点, 西裏) 내릴 수 없으므로 P가 맞고, 이때도 계통이
  //    지난다는 사실(byService)은 확실로 남는다. 확실히 다닌 날이 하루도 없는 판은 판정이 선로 그대로(C·R)이고 byService가 아마다.
  test('불변식: 판의 모든 운행 계통 부분 접점은 선로로 이어지고(C·R, 되짚기는 같은 칸), 판정은 S(서지 않는 분기점은 P, 확실한 날이 없는 판은 선로 그대로)이며 W·X·U는 0건', () async {
    final d = network.data;
    var junctions = 0;
    var passed = 0;
    var unsure = 0;
    final turned = <String>{};
    final joined = <String>{};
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
          final call = judgeBoundary(network, a, b, linksA: linksA, linksB: linksB, day: day);
          final halts = network.stopsOn(p.routeId, p.to, day, departing: false) && network.stopsOn(q.routeId, q.from, day, departing: true);
          // 확실히 다닌 날이 하루도 없는 판(표 시점만 아는 옛 계통)은 S로 말하지 않는다. 판정은 선로 그대로(C·R)이고 아마로만 적는다
          final sure = everSure(edition.period);
          if (!sure) unsure++;
          if (!halts) passed++;
          var kindOk = call.byService == Sure.yes || (!sure && call.byService == Sure.maybe);
          final bool trackOk;
          final String track;
          final date = day ?? (edition.period.ended ? DateSpan.parse(dayBefore(edition.period.toHi)) : null);
          if (a.lineId == b.lineId && p.routeId != q.routeId && p.to == q.from && !halts) {
            joined.add('${service.id} ${p.to}');
            final resolver = RouteResolver(network);
            Set<String> ends(NetServicePart part) => {
                  for (final id in resolver.expand(part.routeId, part.from, part.to, date: date).edges) ...[network.edges[id]!.from, network.edges[id]!.to],
                };
            trackOk = ends(p).contains(p.to) && ends(q).contains(q.from);
            track = '본선에 붙는 점';
          } else if (p.routeId == q.routeId && p.to == q.from) {
            turned.add('${service.id} ${p.to}');
            final resolver = RouteResolver(network);
            final into = resolver.expand(p.routeId, p.from, p.to, date: date).edges;
            final out = resolver.expand(q.routeId, q.from, q.to, date: date).edges;
            trackOk = into.isNotEmpty && out.isNotEmpty && into.last == out.first;
            track = '되짚기';
          } else {
            final kind = judgeTrack(network, a, b, linksA: linksA, linksB: linksB, day: day);
            trackOk = kind == BoundaryKind.through || kind == BoundaryKind.reversal;
            track = kind.name;
          }
          final fallback = call.byService == Sure.maybe ? call.kind.name == track || track == '되짚기' : call.kind == BoundaryKind.service;
          kindOk = kindOk && (fallback || (call.kind == BoundaryKind.passed && !halts && p.to == q.from));
          if (!kindOk || !trackOk) {
            wrong.add('${service.id} ${p.routeId}:${p.to} → ${q.routeId}:${q.from} = ${call.kind.name} / $track');
          }
        }
      }
    }
    expect(junctions, greaterThan(400));
    expect(wrong, isEmpty);
    // 예외가 조용히 늘지 않게 적어 둔다
    // 옛 선로가 서지 않는 점에서 지금 선로에 붙던 長崎 5号系統의 1961년 앞 판(千馬町–石橋)
    expect(joined, {'s_nagasaki_5 n_medical_center'});
    expect(turned, {
      's_toyama_tram_2 n_toyamaeki_toyama_chiho', 's_toyama_tram_3 n_toyamaeki_toyama_chiho', 's_toyama_tram_6 n_iwasehama', //
      // 京都駅前에 들렀다 되돌아 나온 1963년 앞 京都市電 18系統, 弘明寺를 돌아 나온 横浜市電 1·12系統, 五稜郭駅前·函館ドック前에서 되돌아 돈 函館市電
      's_kyoto_city_tram_18 n_kyoto_ekimae', 's_yokohama_city_tram_1 n_gumyoji_yokohama_tram', 's_yokohama_city_tram_12 n_gumyoji_yokohama_tram', //
      's_hakodate_tram_1_old n_goryokaku_ekimae', 's_hakodate_tram_4_old n_goryokaku_ekimae', 's_hakodate_tram_8_old n_goryokaku_ekimae', //
      's_hakodate_tram_8_old n_hakodate_dock_mae', 's_hakodate_tram_10_old n_hakodate_dock_mae', 's_hakodate_tram_10_old n_goryokaku_ekimae', //
      // 福井駅에 들어갔다 되돌아 나오는 낮 직통 열차(2023-10-14부터)
      's_phoenix_tawaramachi n_fukui_fukui', //
    });
    expect(passed, greaterThan(0));
    // 확실히 다닌 날이 없는 판의 접점 수를 앱의 판정과 따로 표에서 세어 맞춘다. 수의 아래쪽 한도로는 보지 않는다: 근거를 찾을수록 줄기 때문이다
    final raw = await db.customSelect('''
SELECT count(*) AS n FROM master.service_part p JOIN master.service_edition e ON e.service_id = p.service_id AND e.edition = p.edition
WHERE p.seq > 0 AND NOT e.valid_from_hi < e.valid_to_lo''').getSingle();
    expect(unsure, raw.read<int>('n'));
    expect(unsure, greaterThan(0));
  }, skip: skip);

  test('같은 역 묶음의 다른 노드로 직통: 名取(仙台空港アクセス線)·田原町(フェニックス田原町ライン)은 선로로 이어진다', () async {
    final day = DateSpan.parse(today);
    for (final (routeA, from, to, routeB, onward, last) in [
      ('r_tohoku_main_line', 'n_sendai_senseki', 'n_natori', 'r_sendai_airport_line', 'n_natori_sendai_airport_transit', 'n_sendai_airport'),
      (
        'r_fukubu_line_fukui_joshi_daimyomachi_tawaramachi',
        'n_fukui_joshi_daimyomachi',
        'n_tawaramachi_fukui',
        'r_mikuni_awara_line',
        'n_tawaramachi_echizen',
        'n_washizuka_haribara'
      ),
    ]) {
      final a = JourneyLeg(lineId: network.routes[routeA]!.lineId, routeId: routeA, from: from, to: to, meters: 0);
      final b = JourneyLeg(lineId: network.routes[routeB]!.lineId, routeId: routeB, from: onward, to: last, meters: 0);
      expect(network.sameStation(to, onward), isTrue, reason: '$to·$onward');
      final linksA = await reader.routeLinks(routeA);
      final linksB = await reader.routeLinks(routeB);
      expect(judgeTrack(network, a, b, linksA: linksA, linksB: linksB, day: day), BoundaryKind.through, reason: to);
      expect(judgeBoundary(network, a, b, linksA: linksA, linksB: linksB, day: day).kind, BoundaryKind.service, reason: to);
    }
  }, skip: skip);

  test('福島 東北本線→奥羽本線(1991 이후, 궤간 분리): transfer만 있어 환승 고정(X)', () async {
    final journey = find('n_matsukawa', 'n_yonezawa', '2000-05-01');
    expect([for (final leg in journey.legs) leg.lineId], ['l_tohoku_main_line', 'l_ou_main_line'], reason: describe(journey));
    final call = (await calls(journey)).single;
    expect(call.kind, BoundaryKind.cut, reason: describe(journey));
    expect(call.toggle, isFalse);
    expect(call.defaultAlighted, isTrue);
  }, skip: skip);

  group('「내려서 환승」의 처음 값: 한 열차로 이어 탄 경계는 꺼진다 (DESIGN §6.1)', () {
    late RouteMarks marks;
    late SameNames same;
    setUpAll(() async {
      if (skip != null) return;
      marks = await reader.routeMarks();
      final japanese = PackReader(db, languages: const ['ja']);
      final services = await japanese.serviceNames([for (final service in network.data.services) service.id]);
      final book = await japanese.nameBook();
      same = sameNamedServices(network, serviceName: (id) => services[id], lineName: (id) => book.lines[id]);
    });

    Future<({List<String> at, List<bool> flags, List<LegMark> marks, Journey journey})> look(String from, String to, {String? date = '2026-12-01'}) async {
      final journey = planJourney(network, from, to, date: date == null ? null : DateSpan.parse(date), today: today) as Journey;
      final found = await calls(journey);
      return (
        at: [for (final leg in journey.legs.take(found.length)) leg.to],
        flags: defaultAlightedFlags(network, journey, found),
        marks: legMarks(network, journey, found, marks: marks, sameNamed: same),
        journey: journey,
      );
    }

    test('新宿→上野(田端), 上野→横浜(東京), 大崎→田町(品川, 山手線의 고리 끝)은 꺼지고 한 계통이다', () async {
      for (final (from, to, node, service) in const [
        ('n_shinjuku', 'n_ueno', 'n_tabata_tohoku_main', 's_yamanote_loop'),
        ('n_ueno', 'n_yokohama', 'n_tokyo', 's_keihin_tohoku'),
        ('n_osaki', 'n_tamachi', 'n_shinagawa', 's_yamanote_loop'),
      ]) {
        final found = await look(from, to);
        expect([...found.at, ...found.flags], [node, false], reason: '$from→$to');
        expect({for (final mark in found.marks) (mark.run, mark.serviceId)}, {(0, service)}, reason: '$from→$to');
      }
    }, skip: skip);

    test('新宿→蒲田는 東京에서만 켜진다. 거꾸로 타도 한 번이다', () async {
      final down = await look('n_shinjuku', 'n_kamata');
      expect([for (final (i, node) in down.at.indexed) if (down.flags[i]) node], ['n_tokyo'], reason: '${down.at} ${down.flags}');
      expect(down.flags.length, greaterThan(1));
      final up = await look('n_kamata', 'n_shinjuku');
      expect(up.flags.where((on) => on), hasLength(1), reason: '${up.at} ${up.flags}');
    }, skip: skip);

    test('고리 계통의 처음 역은 모두 이음이다: 天王寺, 大曽根, 西4丁目, 丸の内', () {
      final day = DateSpan.parse('2026-12-01');
      var seen = 0;
      for (final service in network.data.services.where((s) => s.closed)) {
        final edition = service.editions.where((e) => stateOfPeriod(day, e.period) == PeriodState.yes).firstOrNull;
        if (edition == null) continue;
        final last = edition.parts.last, first = edition.parts.first;
        if (edition.parts.length < 2 || last.to != first.from || last.routeId == first.routeId) continue;
        JourneyLeg leg(NetServicePart part) => JourneyLeg(lineId: network.routes[part.routeId]!.lineId, routeId: part.routeId, from: part.from, to: part.to, meters: 0);
        // 고리가 아닌 부분만 본다. 고리 부분은 두 끝이 같아 구간이 되지 않는다
        if (last.from == last.to || first.from == first.to) continue;
        seen++;
        expect(judgeBoundaryEarly(network, leg(last), leg(first), day: day)?.byService, Sure.yes, reason: '${service.id} ${first.from}');
      }
      expect(seen, greaterThanOrEqualTo(4));
    }, skip: skip);

    test('新青森·新大阪의 新幹線은 계통 표가 없어도 한 줄이다', () async {
      final found = await look('n_tokyo', 'n_shin_hakodate_hokuto');
      expect([...found.at, ...found.flags], ['n_shin_aomori', false]);
    }, skip: skip);

    test('서는 역: 新宿→上野는 山手線의 역, 날짜를 몰라도 없어진 역은 없다', () async {
      for (final date in ['2026-12-01', null]) {
        final found = await look('n_shinjuku', 'n_ueno', date: date);
        final stops = [for (var i = 0; i < found.marks.length; i++) legStops(network, found.journey, i, found.marks[i])];
        // 新大久保·高田馬場·目白·池袋·大塚·巣鴨·駒込·田端 / 西日暮里·日暮里·鶯谷·上野
        expect([for (final s in stops) s.stopCount], [8, 4], reason: '$date');
        expect(stops.last.intermediates, ['n_nishi_nippori', 'n_nippori', 'n_uguisudani']);
      }
    }, skip: skip);
  });
}
