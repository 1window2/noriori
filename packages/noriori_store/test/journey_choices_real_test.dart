import 'dart:io';
import 'dart:math';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'support.dart';

/// 실제 판으로 본 한 번에 기록의 경로 후보·경유역 고정 사례 (DESIGN §6.1).
void main() {
  final master = File('../../build/master.sqlite');
  final names = File('../../build/names.sqlite');
  final skip = needsPack([master, names], '판이 없다');
  const today = '2026-12-21';
  final day = DateSpan.parse(today);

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

  JourneyChoices find(String from, String to, {List<String> via = const [], List<bool> viaChange = const []}) =>
      planJourneyChoices(network, from, to, date: day, today: today, via: via, viaChange: viaChange);
  List<String> lines(Journey journey) => [for (final leg in journey.legs) leg.lineId];
  List<String> routes(Journey journey) => [for (final leg in journey.legs) leg.routeId];
  String describe(JourneyChoices found) =>
      [for (final choice in found.all) '${choice.slot.name}: ${routes(choice.journey).join(' > ')}'].join('\n');
  Journey first(JourneyChoices found) => found.first as Journey;
  Iterable<Journey> all(JourneyChoices found) => [for (final choice in found.all) choice.journey];
  Journey? slot(JourneyChoices found, ChoiceSlot slot) =>
      [for (final choice in found.others) if (choice.slot == slot) choice.journey].firstOrNull;

  Future<List<BoundaryCall>> calls(Journey journey) async => [
        for (var i = 0; i + 1 < journey.legs.length; i++)
          judgeBoundaryEarly(network, journey.legs[i], journey.legs[i + 1],
                  day: journey.day, dated: journey.dated, seam: journey.seamAt(i), via: journey.viaAt(i)) ??
              judgeBoundary(network, journey.legs[i], journey.legs[i + 1],
                  linksA: await reader.routeLinks(journey.legs[i].routeId),
                  linksB: await reader.routeLinks(journey.legs[i + 1].routeId),
                  day: journey.day,
                  dated: journey.dated,
                  seam: journey.seamAt(i)),
      ];

  /// 다른 역까지 걸어서 갈아타는 길인가.
  bool walks(Journey journey) => [
        for (var i = 1; i < journey.legs.length; i++) !network.sameStation(journey.legs[i - 1].to, journey.legs[i].from),
      ].contains(true);

  /// 찾기의 비용이 센 환승 수. 이어 달리는 같은 노선의 계통 바꿈이 없는 길이면 구조 환승 수와 같아야 한다.
  int charged(Journey journey) =>
      (journey.cost - [for (final edges in journey.edges) for (final edge in edges) network.edges[edge]!.meters].fold(0, (s, m) => s + m)) ~/ 3000;

  test('옛 八田은 새 역과 한 묶음이지만, 역을 옮긴 날(2002-04-07) 전에는 지하철과 갈아타는 길을 내지 않는다', () {
    bool changesAtHatta(String date) {
      final found = planJourneyChoices(network, 'n_iwatsuka', 'n_kanie', date: DateSpan.parse(date), today: today);
      return [
        for (final journey in all(found))
          for (final leg in journey.legs) ...[leg.from, leg.to],
      ].any((node) => network.groupOf(node) == 'g_hatta');
    }

    expect(changesAtHatta('2001-06-01'), isFalse);
    expect(changesAtHatta('2003-06-01'), isTrue);
  });

  test('山手線: 갈아타지 않고 도는 길은 어느 쪽으로 물어도 목록에 있다', () {
    Set<int> rides(String from, String to) => {
          for (final journey in all(planJourneyChoices(network, from, to, date: DateSpan.parse('2026-11-21'), today: today)))
            if (rankingTransfers(network, journey) == 0 && !lines(journey).contains('l_chuo_main_line') && !lines(journey).contains('l_ginza_line')) journey.meters,
        };
    for (final (a, b, meters) in const [
      // 두 번 갈아타는 길과 비용이 같아(15.8 km) 한쪽에서만 밀려났다
      ('n_tokyo', 'n_shin_okubo', [15800]),
      // 넓혀 찾기의 찾기 수가 한쪽에서만 먼저 끝났다
      ('n_shibuya', 'n_ueno', [16900, 17600]),
      ('n_takadanobaba', 'n_hamamatsucho', [17000, 17500]),
    ]) {
      expect(rides(a, b), containsAll(meters), reason: '$a→$b');
      expect(rides(b, a), containsAll(meters), reason: '$b→$a');
    }
    // 나란한 선로로 같은 역들을 지나는 길을 하나 더 적지 않는다
    for (final (a, b) in const [('n_tennoji', 'n_imamiya'), ('n_imamiya', 'n_tennoji')]) {
      expect([for (final journey in all(find(a, b))) lines(journey).join()], isNot(contains(anyOf('l_kansai_main_linel_osaka_loop_line', 'l_osaka_loop_linel_kansai_main_line'))));
    }
  }, skip: skip);

  test('阪急와 阪神의 春日野道은 다른 역이라 서로 갈아타지 않는다', () {
    expect(network.sameStation('n_kasuganomichi_hankyu', 'n_kasuganomichi_hanshin'), isFalse);
    expect(network.sameStation('n_kasuganomichi', 'n_kasuganomichi_hanshin'), isTrue);
  });

  test('운행계통의 이음은 그 열차가 다니는 쪽에서만 환승이 아니다: 찾기의 비용과 경계 판정이 같다', () {
    for (final (from, to, transfers) in const [
      ('n_kawasaki', 'n_machida_yokohama', 1), // 東神奈川: 横浜線은 横浜 쪽으로만 간다
      ('n_hodogaya', 'n_sakuragicho', 1), // 横浜: 根岸線은 東神奈川 쪽으로만 간다
      ('n_shinagawa', 'n_nishi_oi', null), // 大崎를 돌지 않는다
      ('n_harajuku', 'n_sendagaya', 1), // 代々木: 緩行線은 新宿 쪽으로만 간다
      ('n_toro_tohoku_main', 'n_miyahara', 1), // 大宮: 高崎線은 上野 쪽으로만 간다. 小山에서 熊谷로 갈 때 지나는 자리다
      ('n_higashi_kanagawa', 'n_sakuragicho', 0),
      ('n_yokohama', 'n_oguchi', 0),
      ('n_kamakura', 'n_omiya', 0),
    ]) {
      final journey = first(find(from, to));
      final counted = rankingTransfers(network, journey);
      if (transfers != null) expect(counted, transfers, reason: '$from→$to ${routes(journey)}');
      final sameLine = [
        for (var i = 1; i < journey.legs.length; i++)
          if (journey.legs[i].lineId == journey.legs[i - 1].lineId) i,
      ].length;
      expect(charged(journey), inInclusiveRange(counted, counted + sameLine), reason: '$from→$to ${routes(journey)}');
    }
  }, skip: skip);

  test('같은 노선의 갈래 사이를 되돌아가는 길은 환승이라 1번이 아니다', () {
    // 노선 이름만 보면 大崎→西大井→品川→大森(10.4 km)은 東海道本線 하나다. 大崎支線과 品鶴線은 西大井에서, 品鶴線과 본선은 品川에서 서로 등진다
    for (final (from, to, meters) in const [
      ('n_osaki', 'n_omori_tokaido_main', 3900),
      ('n_omori_tokaido_main', 'n_osaki', 3900),
      ('n_meguro', 'n_kamata', 11700),
      ('n_kamata', 'n_meguro', 11700),
      ('n_wadamisaki', 'n_shin_nagata', 3300), // 兵庫에서 和田岬支線은 神戸 쪽으로만 이어진다
      ('n_minami_urawa', 'n_toda_koen', 7000), // 赤羽
      ('n_hazawa_yokohama_kokudai', 'n_odawara', 59300), // 鶴見
    ]) {
      final found = find(from, to);
      expect(found.preferred!.meters, meters, reason: '$from→$to ${describe(found)}');
      expect([for (var i = 0; i + 1 < found.preferred!.legs.length; i++) journeyTurnsAt(network, found.preferred!, i)], everyElement(isFalse));
    }
    // 어느 쌍의 후보에도 東海道本線의 갈래를 등지고 도는 길이 1번으로 없다
    for (final (from, to) in const [('n_shinjuku', 'n_kamata'), ('n_kamata', 'n_shinjuku'), ('n_ebisu_tokyo_metro', 'n_takanawa_gateway')]) {
      expect(routes(find(from, to).preferred!), isNot(contains('r_osaki_branch_line')), reason: '$from→$to');
    }
  }, skip: skip);

  test('갈래로 곧장 이어 달리는 길은 환승이 아니고, 등지고 도는 길은 그 자리마다 환승 1번이다', () {
    for (final (from, to, transfers) in const [
      ('n_osaki', 'n_musashi_kosugi', 0), // 西大井
      ('n_tokyo', 'n_nishi_oi', 0), // 品川
      ('n_shiojiri', 'n_tatsuno_chuo_main', 0),
      ('n_wadamisaki', 'n_kobe', 0),
      ('n_kawasaki', 'n_hatchonawate', 1), // 尻手에서 돌아선다
      ('n_gala_yuzawa', 'n_ishiuchi', 1), // 越後湯沢: 연결 행이 없는 갈래
      ('n_tomakomai', 'n_new_chitose_airport', 1), // 南千歳: 이웃 美々는 신호장이라 그날 정차 행이 없다
      ('n_kobe_airport', 'n_minami_koen', 1), // 市民広場: 고리의 반대쪽
      ('n_hasuda', 'n_musashi_urawa', 1), // 大宮: 埼京線은 川越線으로만 이어진다
    ]) {
      // 출발역에서 京急川崎로 걷는 길은 따로 본다
      final top = all(find(from, to)).firstWhere((journey) => !journey.walksEnds);
      expect(rankingTransfers(network, top), transfers, reason: '$from→$to ${routes(top)}');
    }
  }, skip: skip);

  test('어느 쪽으로 가도 G가 같은 길이 1번이다: 싸게 돌아 들어온 길이 이어 달리는 길을 가리지 않는다', () {
    for (final (from, to) in const [('n_osaki', 'n_matsudo'), ('n_osaki', 'n_minami_senju'), ('n_koto', 'n_nagato_motoyama')]) {
      final there = estimatedMinutes(network, first(find(from, to)));
      expect(there, closeTo(estimatedMinutes(network, first(find(to, from))), 0.01), reason: '$from→$to');
      expect([for (final choice in find(from, to).all) estimatedMinutes(network, choice.journey)], everyElement(greaterThanOrEqualTo(there - 0.01)), reason: '$from→$to');
    }
  }, skip: skip);

  test('도착역을 지나치는 노선이 있어도 그 역에 서는 노선으로 간다: 駒込→上中里, 개업 전 新幹線이 지나던 掛川, 東海道本線 品川', () {
    Journey on(String from, String to, String date) =>
        planJourneyDefault(network, from, to, date: DateSpan.parse(date), today: today).preferred as Journey;
    expect(lines(on('n_komagome', 'n_kami_nakazato', '2026-12-21')), ['l_yamanote_line', 'l_tohoku_main_line']);
    expect(lines(on('n_tokyo', 'n_kakegawa', '1987-06-01')), ['l_tokaido_shinkansen', 'l_tokaido_main_line']);
    expect(lines(on('n_tokyo', 'n_shinagawa', '1987-06-01')), ['l_tokaido_main_line']);
  }, skip: skip);

  test('JR難波: 今宮으로 되돌아오지 않는 新幹線 줄기가 1번이다', () {
    for (final (from, to, date) in [
      ('n_jr_namba', 'n_tokyo', day),
      ('n_tokyo', 'n_jr_namba', day),
      ('n_jr_namba', 'n_hakata', day),
      ('n_jr_namba', 'n_hamamatsu', null),
      ('n_hongo_sanchome_toei', 'n_jr_namba', null),
    ]) {
      final found = planJourneyDefault(network, from, to, date: date, today: today);
      expect(found.promoted, isTrue, reason: '$from→$to');
      final trunk = found.trunk!;
      expect(estimatedMinutes(network, trunk), lessThan(260), reason: '$from→$to ${routes(trunk)}');
      final edges = [for (final part in trunk.edges) ...part];
      expect([for (final edge in edges) if ({network.edges[edge]!.from, network.edges[edge]!.to}.contains('n_imamiya')) edge], hasLength(lessThanOrEqualTo(2)),
          reason: '$from→$to ${routes(trunk)}');
    }
  }, skip: skip);

  test('한 열차로 가는 길이 늦지 않고 환승이 많지 않으면 1번이다', () {
    for (final (from, to, transfers) in const [
      ('n_chiba', 'n_shinjuku', 0), // 総武緩行線. 本八幡에서 都営新宿線으로 갈아타는 길이 1.1 km 짧다
      ('n_kamakura', 'n_shinjuku', 0), // 湘南新宿ライン
      ('n_musashi_sakai', 'n_sachiura', 1),
    ]) {
      final found = find(from, to);
      expect(rankingTransfers(network, found.preferred!), transfers, reason: '$from→$to ${describe(found)}');
      for (final other in all(found)) {
        expect(
            estimatedMinutes(network, other) >= estimatedMinutes(network, found.preferred!) || rankingTransfers(network, other) > transfers, isTrue,
            reason: '$from→$to ${describe(found)}');
      }
    }
  }, skip: skip);

  test('大塚駅前→国府: 新幹線 없는 길은 걷는 길이고, 그보다 30분 넘게 빠른 新幹線 길이 1번이다', () {
    final found = planJourneyDefault(network, 'n_otsuka_ekimae', 'n_ko_meitetsu', date: day, today: today);
    expect(found.promoted, isTrue);
    final first = found.first as Journey;
    expect((first.entry?.nodeId, first.legs.first.from), ('n_otsuka_ekimae', 'n_otsuka'));
  }, skip: skip);

  /// 지난 역 묶음의 차례. 한 구간 안에서 옛 자리와 새 자리를 지난 것은 하나다.
  /// 분기점은 역이 아니라, 갈아타고 되돌아 나오면 두 번 지난다(京成成田에서 갈아타는 成田湯川→東成田의 駒井野). 한 구간 안에서 두 번 지나는 것만 센다.
  /// 西堀端도 그렇다: 2018-03-01부터 本町線의 전차(6号線)는 西堀端에 서지 않고 지나, 南堀端에서 갈아타고 되돌아온다(本町三丁目→大手町駅前).
  List<String> stations(Journey journey) {
    final out = <String>[];
    for (final (i, leg) in journey.legs.indexed) {
      final inLeg = <String, String>{};
      void add(String node) {
        final own = network.data.nodeGroups[node];
        final group = own == null || own == 'g_nishihoribata' ? '$node#$i' : own;
        final before = inLeg[group];
        inLeg[group] = node;
        if ((before == null || before == node) && (out.isEmpty || out.last != group)) out.add(group);
      }

      var at = leg.from;
      add(at);
      for (final id in journey.edges[i]) {
        final edge = network.edges[id]!;
        at = edge.from == at ? edge.to : edge.from;
        add(at);
      }
    }
    return out;
  }

  /// 어느 두 역이든 지키는 것: 기본 후보는 목록의 1번이고, 후보는 같은 역을 두 번 지나지 않고, 저장하면 서로 다른 기록이다.
  JourneyChoices sound(String from, String to) {
    final found = find(from, to);
    final reason = '$from→$to\n${describe(found)}';
    if (found.all.isEmpty) return found;
    expect((planJourneyDefault(network, from, to, date: day, today: today).preferred as Journey).pathKey, found.preferred!.pathKey, reason: reason);
    for (final journey in all(found)) {
      expect(stations(journey).toSet(), hasLength(stations(journey).length), reason: reason);
    }
    expect(all(found).map((journey) => journey.savedKey).toSet(), hasLength(found.all.length), reason: reason);
    return found;
  }

  /// 환승도 거리도 나을 것 없이 늦기만 한 1번. 타지 않던 新幹線을 타는 후보는 新幹線 규칙이 따로 본다.
  bool beaten(JourneyChoices found) => all(found).skip(1).any((other) {
        final top = found.preferred!;
        bool fast(Journey journey) => journey.legs.any((leg) => network.data.shinkansenLines.contains(leg.lineId));
        return other.meters <= top.meters &&
            rankingTransfers(network, other) <= rankingTransfers(network, top) &&
            estimatedMinutes(network, other) < estimatedMinutes(network, top) &&
            (fast(top) || !fast(other));
      });

  test('경유가 있는 먼 길도 같은 역을 두 번 지나지 않는 길이 있으면 1번은 그 길이다: 1988년 西銀座→三郷→小倉台→安塚', () {
    // G의 차례로 다시 찾기는 상한까지 되돌아오는 길만 낸다. 거리의 차례로 찾으면 있다
    const via = ['n_misato_musashino', 'n_oguradai'];
    final top = planJourneyDefault(network, 'n_ginza', 'n_yasuzuka', date: DateSpan.parse('1988-10-10'), today: today, via: via).preferred as Journey;
    final passed = stations(top);
    // 경유역에서 되짚는 칸은 경유에 들렀다 오는 것이다
    final mirrored = <int>{};
    for (final node in via) {
      final at = passed.indexOf(network.data.nodeGroups[node]!);
      for (var k = 1; k <= at && at + k < passed.length && passed[at - k] == passed[at + k]; k++) {
        mirrored.add(at + k);
      }
    }
    final once = [for (final (i, station) in passed.indexed) if (!mirrored.contains(i)) station];
    expect(once.toSet(), hasLength(once.length), reason: '$passed');
  }, skip: skip);

  test('1번은 같은 역을 두 번 지나지 않고, 저장하면 같은 기록이 되는 후보는 하나다', () {
    for (final (from, to) in const [
      // 大阪과 福島 사이를 되짚던 길
      ('n_takarazuka_hankyu', 'n_tsuruhashi'),
      ('n_nagahoribashi', 'n_flower_town'),
      ('n_jujo_kintetsu', 'n_shoji_osaka_metro'),
      ('n_suzurandai', 'n_kitahama_osaka_metro'),
      ('n_atawa', 'n_nagata_kobe_city'),
      // 佐古를 지나 徳島까지, 北宇和島를 지나 宇和島까지 갔다 오던 길
      ('n_nishi_oe', 'n_yakuriguchi'),
      ('n_awa_ikeda', 'n_ikenotani'),
      ('n_ekawasaki', 'n_iyo_yoshida'),
      ('n_tosa_showa', 'n_iyo_yoshida'),
    ]) {
      sound(from, to);
    }
  }, skip: skip);

  test('환승도 거리도 나을 것 없이 늦기만 한 길은 1번이 아니다', () {
    for (final (from, to) in const [
      ('n_kikukawa', 'n_nishi_nippori'), // 岩本町⇢秋葉原
      ('n_omijingumae', 'n_nijo'), // 京阪大津京⇢大津京
      ('n_asahimachi_3_chome', 'n_nunoshida'), // 旭駅前通⇢旭
      ('n_nijo', 'n_uneno'), // 川西池田⇢川西能勢口
    ]) {
      expect(beaten(sound(from, to)), isFalse, reason: '$from→$to');
    }
  }, skip: skip);

  test('같은 우회를 新幹線으로 바꾸기만 한 후보는 그 新幹線을 다른 후보가 이미 보이면 자리를 받지 않는다', () {
    // 이어지는 市電의 갈림이 달라도 新八代–熊本의 新幹線과 재래선은 후보 하나씩이 보인다
    final found = find('n_shin_yatsushiro', 'n_doshokubutsueniriguchi');
    expect(all(found).where((journey) => lines(journey).contains('l_kyushu_shinkansen')), hasLength(1), reason: describe(found));
  }, skip: skip);

  test('목록에 자리가 남으면 아는 길만 되가져온 찾기만큼 더 찾는다: 牛久→北初富의 北総線', () {
    final found = find('n_ushiku', 'n_kita_hatsutomi');
    expect(all(found).map(lines), contains(contains('l_hokuso_line')), reason: describe(found));
    // 더 찾은 길이 싸도 이미 든 길을 밀어내지 않는다: 豊野→袋倉의 飯山線·上越線
    final kept = find('n_toyono_iiyama', 'n_fukurogura');
    expect(all(kept).map(lines), contains(equals(['l_iiyama_line', 'l_joetsu_line', 'l_agatsuma_line'])), reason: describe(kept));
  }, skip: skip);

  test('한 노선만 타는 길에서 가운데로 갈라졌다 돌아오는 더 짧은 길: 松山–宇和島의 内子 경유', () {
    for (final (from, to, coast, inland) in const [
      ('n_matsuyama', 'n_uwajima', 103200, 96900),
      ('n_uwajima', 'n_matsuyama', 103200, 96900),
      ('n_matsuyama', 'n_iyo_ozu', 55100, 48800),
      ('n_mukaibara', 'n_uwajima', 89100, 82800),
    ]) {
      final found = find(from, to);
      expect(all(found).map((journey) => journey.meters), [coast, inland], reason: '$from→$to ${describe(found)}');
      expect(routes(found.all.last.journey), contains('r_uchiko_line'), reason: '$from→$to');
    }
  }, skip: skip);

  test('더 긴 길은 그렇게 찾아 더하지 않는다: 広電 市内線', () {
    // 갈림목이 많지만 첫 후보보다 짧은 길이 없는 쌍
    for (final (from, to) in const [('n_funairimachi', 'n_hakushima_hiroden'), ('n_hiroshima_hiroden', 'n_kateisaibanshomae'), ('n_teramachi', 'n_shukkeienmae')]) {
      final found = find(from, to);
      expect(found.others, isEmpty, reason: '$from→$to ${describe(found)}');
    }
  }, skip: skip);

  test('날짜를 모르면 옛 小倉를 서지 않고 지난 것으로 보지 않는다: 三毛門→居能는 西小倉에서 갈아탄다', () {
    final found = planJourneyDefault(network, 'n_mikekado', 'n_ino_onoda', today: today).first as Journey;
    expect(found.legs.first.to, 'n_nishi_kokura');
  }, skip: skip);

  test('아무 두 역이나: 가까운 역끼리 300쌍', () {
    final at = {
      for (final walk in network.data.walks) ...{walk.from, walk.to},
      for (final route in network.routes.keys)
        for (final stop in network.stops(route))
          if (network.stopsOn(route, stop.node, day)) stop.node,
    }.where((node) => network.routesAt(node).any((route) => network.stopsOn(route, node, day))).toList()
      ..sort();
    final random = Random(20261223);
    var seen = 0;
    while (seen < 300) {
      // 한 역에서 칸을 따라 아무렇게나 걸어 닿는 역이 상대다. 좌표 없이 가까운 쌍을 고른다
      final from = at[random.nextInt(at.length)];
      var to = from;
      for (var hop = random.nextInt(60); hop >= 0; hop--) {
        final next = [
          for (final node in network.stationNodes(to))
            for (final route in network.routesAt(node))
              for (final hop in network.hops(route))
                if (hop.a == node) hop.b else if (hop.b == node) hop.a,
        ];
        if (next.isNotEmpty) to = next[random.nextInt(next.length)];
      }
      if (network.sameStation(from, to) || !at.contains(to)) continue;
      seen++;
      expect(beaten(sound(from, to)), isFalse, reason: '$from→$to');
    }
  }, skip: skip, timeout: const Timeout(Duration(minutes: 3)));

  test('걷는 길은 G가 가장 작을 때만 1번이다', () {
    for (final (from, to) in const [
      ('n_ayase_tokyo_metro', 'n_haneda_airport_terminal_3_tokyo_monorail'),
      ('n_nippori_keisei', 'n_inage'), // 秋葉原에서 総武線으로 갈아타므로 걷는 길보다 빠르지 않다
      ('n_shin_kawasaki', 'n_shibasaki'),
      ('n_sakura_shukugawa', 'n_kii_hosokawa'),
      ('n_yashio', 'n_kumanomae'),
      ('n_shinozaki', 'n_oppama'),
      ('n_ishiyagawa', 'n_uenoshiba'),
      ('n_kobe', 'n_tanigami_kobe_city'),
    ]) {
      final found = find(from, to);
      final top = found.preferred!;
      expect(top.pathKey, (planJourneyDefault(network, from, to, date: day, today: today).preferred as Journey).pathKey);
      if (!walks(top)) continue;
      for (final other in all(found).where((other) => !walks(other))) {
        expect(estimatedMinutes(network, other), greaterThan(estimatedMinutes(network, top)), reason: '$from→$to ${describe(found)}');
      }
    }
    for (final (from, to, walked) in const [
      ('n_ayase_tokyo_metro', 'n_haneda_airport_terminal_3_tokyo_monorail', false),
      ('n_shin_kawasaki', 'n_shibasaki', false),
      ('n_ninokuchi', 'n_deyashiki', false), // 大和八木 분기점은 서지 않고 지난다
      ('n_umahori', 'n_furuichi_kintetsu', true), // 天王寺⇢大阪阿部野橋. 걷지 않는 길은 타는 시간이 짧지만 환승이 1번 많다
      ('n_shimo_shinjo', 'n_osakajokoen', true), // 扇町⇢天満
    ]) {
      expect(walks(find(from, to).preferred!), walked, reason: '$from→$to');
    }
  }, skip: skip);

  test('도보환승으로 인정한 쌍이 생겨도 그것 없이 갈 수 있으면 1번은 그대로이고, 그 길은 목록에 든다', () async {
    const always = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);
    Future<JourneyChoices> withPair(TransferKind kind) async {
      final data = await NetworkReader(db).read();
      data.walks.add(NetWalk(from: 'n_suma', to: 'n_sanyo_suma', meters: 200, period: always, kind: kind));
      return planJourneyChoices(Network(data), 'n_takatori', 'n_sanyo_shioya', date: day, today: today);
    }

    bool suma(Journey journey) => {for (final leg in journey.legs) ...[leg.from, leg.to]}.containsAll({'n_suma', 'n_sanyo_suma'});
    final now = find('n_takatori', 'n_sanyo_shioya');
    expect(all(now).any(suma), isFalse, reason: '지금 자료에는 없는 쌍이다');
    final paid = await withPair(TransferKind.walk);
    expect(paid.preferred!.pathKey, now.preferred!.pathKey, reason: describe(paid));
    expect(all(paid).skip(1).any(suma), isTrue, reason: describe(paid));
    expect(suma((await withPair(TransferKind.indirect)).preferred!), isTrue);
  }, skip: skip);

  test('아주 긴 도보환승은 다른 길이 더 빠른 동안 후보에 없고, 新富士⇢富士는 1번이 아닌 후보로 나온다', () {
    bool long(Journey journey) => [
          for (var i = 1; i < journey.legs.length; i++)
            network.transferKind(journey.legs[i - 1].to, journey.legs[i].from, day) == TransferKind.walk &&
                network.walkMinutes(journey.legs[i - 1].to, journey.legs[i].from)! >= 45,
        ].contains(true);
    expect(network.walkMinutes('n_gifu_hashima', 'n_gifu'), greaterThanOrEqualTo(45));
    expect(network.walkMinutes('n_shin_nagata', 'n_shin_kobe'), greaterThanOrEqualTo(45));
    for (final (from, to) in const [
      ('n_nagoya', 'n_gifu'),
      ('n_nagoya', 'n_gifu_hashima'),
      ('n_shin_osaka', 'n_gifu'),
      ('n_kyoto', 'n_mino_ota'),
      ('n_shin_kobe', 'n_kobe'),
      ('n_shin_kobe', 'n_shin_nagata'),
      ('n_okayama', 'n_hyogo'),
      ('n_himeji', 'n_shin_nagata'),
    ]) {
      final found = find(from, to);
      expect(all(found).any(long), isFalse, reason: '$from→$to ${describe(found)}');
    }
    final fuji = find('n_tokyo', 'n_fujinomiya');
    bool walked(Journey journey) =>
        {for (final leg in journey.legs) ...[leg.from, leg.to]}.containsAll({'n_shin_fuji_tokaido_shinkansen', 'n_fuji'}) &&
        walks(journey);
    expect(walked(fuji.preferred!), isFalse, reason: describe(fuji));
    expect(all(fuji).any(walked), isTrue, reason: describe(fuji));
  }, skip: skip);

  test('新宿→東京: 山手→中央→東北(中央快速)이 첫 후보, 丸ノ内線 후보', () {
    final found = find('n_shinjuku', 'n_tokyo');
    expect(lines(first(found)), ['l_yamanote_line', 'l_chuo_main_line', 'l_tohoku_main_line'], reason: describe(found));
    expect(all(found).map(lines), contains(equals(['l_marunouchi_line'])), reason: describe(found));
  }, skip: skip);

  test('渋谷→上野: 銀座線이 첫 후보, 山手線(田端) 후보', () {
    final found = find('n_shibuya', 'n_ueno');
    expect(lines(first(found)), ['l_ginza_line'], reason: describe(found));
    expect(
        [for (final journey in all(found)) (journey.legs.first.routeId, journey.legs.first.to)], contains(('r_yamanote_line', 'n_tabata_tohoku_main')),
        reason: describe(found));
  }, skip: skip);

  group('끝에서 걷기 (DESIGN §6.1)', () {
    /// 고른 역에서 고른 역까지: 걷는 자리는 「⇢」, 탄 구간은 노선.
    String way(Journey journey) => [
          if (journey.entry case final entry?) '${entry.nodeId} ⇢',
          journey.legs.first.from,
          for (final leg in journey.legs) '[${leg.lineId}] ${leg.to}',
          if (journey.exit case final exit?) '⇢ ${exit.nodeId}',
        ].join(' ');

    /// 타는 길로 지나거나 끝난 노드. 걸어간 역은 들지 않는다.
    Set<String> ridden(Journey journey) => {
          for (final leg in journey.legs) ...[leg.from, leg.to],
          for (final edges in journey.edges)
            for (final edge in edges) ...[network.edges[edge]!.from, network.edges[edge]!.to],
        };

    test('이웃 역까지 타고 걷는 길이 돌아가는 길보다 앞선다', () {
      for (final (from, to, expected, meters) in const [
        ('n_susukino_sapporo_city', 'n_sapporo', 'n_susukino_sapporo_city [l_namboku_line_sapporo_city] n_sapporo_sapporo_city ⇢ n_sapporo', 1200),
        ('n_sapporo', 'n_susukino_sapporo_city', 'n_sapporo ⇢ n_sapporo_sapporo_city [l_namboku_line_sapporo_city] n_susukino_sapporo_city', 1200),
        ('n_asabu', 'n_sapporo', 'n_asabu [l_namboku_line_sapporo_city] n_sapporo_sapporo_city ⇢ n_sapporo', 4900),
        ('n_namba_osaka_metro', 'n_osaka', '', 3700),
        ('n_yodoyabashi_osaka_metro', 'n_osaka', '', 1300),
        ('n_daikokucho', 'n_jr_namba', '', 1200),
        ('n_hommachi', 'n_osaka', '', 1900),
        ('n_motomachi', 'n_sannomiya_kobe_city', '', 800),
        ('n_kami_imaichi', 'n_nikko', '', 6100),
        ('n_dai_ichi_dori', 'n_hamamatsu', '', 500),
      ]) {
        final top = first(find(from, to));
        if (expected.isNotEmpty) expect(way(top), expected);
        expect((top.meters, top.walksEnds, top.legs.length), (meters, true, 1), reason: '$from→$to ${way(top)}');
      }
    }, skip: skip);

    test('그 역까지 곧장 타는 길이 있으면 1번은 그대로다', () {
      for (final (from, to, meters) in const [
        ('n_otaru', 'n_sapporo', 33800),
        ('n_shin_sapporo', 'n_sapporo', 10900),
        ('n_shin_osaka', 'n_osaka', 3800),
        ('n_shin_osaka', 'n_umeda', 3500),
        ('n_nippori', 'n_ueno', 2200),
        ('n_takadanobaba', 'n_shinjuku', 2700),
      ]) {
        final top = first(find(from, to));
        expect((top.meters, top.exit), (meters, null), reason: '$from→$to ${way(top)}');
      }
    }, skip: skip);

    test('1번이 걷는 길이어도 그 역까지 타는 길이 후보에 남는다', () {
      for (final (from, to) in const [
        ('n_susukino_sapporo_city', 'n_sapporo'),
        ('n_asabu', 'n_sapporo'),
        ('n_namba_osaka_metro', 'n_osaka'),
        ('n_yodoyabashi_osaka_metro', 'n_osaka'),
        ('n_hommachi', 'n_osaka'),
        ('n_daikokucho', 'n_jr_namba'),
      ]) {
        final found = find(from, to);
        expect(all(found).where((journey) => !journey.walksEnds), isNotEmpty, reason: '$from→$to ${describe(found)}');
      }
    }, skip: skip);

    test('걷기만 하는 길은 없고, 걸어갈 수 있는 두 역은 타는 길만 나온다: さっぽろ→札幌', () {
      for (final (from, to) in const [('n_sapporo_sapporo_city', 'n_sapporo'), ('n_umeda', 'n_osaka'), ('n_osaka', 'n_nishi_umeda')]) {
        for (final journey in all(find(from, to))) {
          expect(journey.legs, isNotEmpty);
          expect(journey.walksEnds, isFalse, reason: '$from→$to ${way(journey)}');
        }
      }
    }, skip: skip);

    test('모든 후보: 걸어 떠난 역·걸어 닿을 역을 열차로 지나지 않고, 운임이 이어지지 않는 걷기는 1번이 아니며, 되짚어도 같은 길이다', () {
      final hubs = const [
        'n_sapporo', 'n_susukino_sapporo_city', 'n_shin_sapporo', 'n_osaka', 'n_umeda', 'n_nishi_umeda', 'n_namba_osaka_metro', 'n_jr_namba',
        'n_osaka_namba', 'n_tennoji', 'n_yodoyabashi_osaka_metro', 'n_sannomiya_kobe_city', 'n_kobe_sannomiya_hankyu', 'n_motomachi', 'n_tokyo', //
        'n_ueno', 'n_shibuya', 'n_akihabara', 'n_hamamatsucho', 'n_kawasaki', 'n_hamamatsu', 'n_dai_ichi_dori', 'n_nikko', 'n_gifu',
      ];
      var walked = 0;
      for (final from in hubs) {
        for (final to in hubs) {
          if (from == to) continue;
          final found = find(from, to);
          for (final (k, journey) in all(found).indexed) {
            final reason = '$from→$to ${way(journey)}';
            expect(journey.legs, isNotEmpty, reason: reason);
            if (!journey.walksEnds) continue;
            walked++;
            final stations = {for (final node in ridden(journey)) network.groupOf(node)};
            if (journey.entry != null) expect(stations, isNot(contains(network.groupOf(from))), reason: reason);
            if (journey.exit != null) expect(stations, isNot(contains(network.groupOf(to))), reason: reason);
            final pairs = [journey.entry, journey.exit].nonNulls.any((end) => end.kind == TransferKind.walk);
            if (k == 0 && pairs) {
              expect(all(found).where((other) => ![other.entry, other.exit].nonNulls.any((end) => end.kind == TransferKind.walk)), isEmpty, reason: reason);
            }
          }
        }
      }
      expect(walked, greaterThan(200));
    }, skip: skip, timeout: const Timeout(Duration(minutes: 3)));

    test('경로 그림의 조합으로 다시 이어도 같은 길이다', () {
      var walked = 0;
      for (final (from, to) in const [
        ('n_susukino_sapporo_city', 'n_sapporo'),
        ('n_sapporo', 'n_susukino_sapporo_city'),
        ('n_namba_osaka_metro', 'n_osaka'),
        ('n_yodoyabashi_osaka_metro', 'n_osaka'),
        ('n_daikokucho', 'n_jr_namba'),
        ('n_dai_ichi_dori', 'n_hamamatsu'),
        ('n_kawasaki', 'n_hatchonawate'),
        ('n_kobe', 'n_tanigami_kobe_city'),
      ]) {
        final found = find(from, to);
        for (final journey in all(found)) {
          if (!journey.walksEnds) continue;
          walked++;
          final check = verifyJourneyCombo(network, from, to, journeySteps(journey), first: first(found), date: day);
          expect(check.failure, isNull, reason: way(journey));
          expect((check.journey!.pathKey, check.journey!.entry, check.journey!.exit), (journey.pathKey, journey.entry, journey.exit), reason: way(journey));
        }
      }
      expect(walked, greaterThan(8));
    }, skip: skip);
  });

  group('지하철 속도 (DESIGN §6.1)', () {
    test('곧장 가는 지하철이 돌아가는 재래선보다 앞서고, 빠른 재래선은 그대로 1번이다', () {
      for (final (from, to, line, meters) in const [
        ('n_ueno', 'n_shibuya', 'l_ginza_line', 12000),
        ('n_shibuya', 'n_ueno', 'l_ginza_line', 12000),
        ('n_ikebukuro', 'n_tokyo', 'l_marunouchi_line', 8700),
        ('n_shinjuku', 'n_tokyo', null, 10300), // 中央線快速
        ('n_tokyo', 'n_omiya', 'l_tohoku_main_line', 30300),
      ]) {
        final top = first(find(from, to));
        expect((top.meters, rankingTransfers(network, top)), (meters, 0), reason: '$from→$to ${lines(top)}');
        if (line != null) expect(lines(top), [line], reason: '$from→$to');
      }
    }, skip: skip);

    test('渋谷→東京: 1번은 갈아타지 않는 品川 경유이고, 銀座線에서 갈아타는 길이 후보다. 田端로 도는 길이 1번이 되지 않는다', () {
      final found = find('n_shibuya', 'n_tokyo');
      expect((first(found).meters, rankingTransfers(network, first(found))), (14000, 0), reason: describe(found));
      expect(all(found).map(lines), containsAll([equals(['l_ginza_line', 'l_marunouchi_line']), equals(['l_ginza_line', 'l_tokaido_main_line'])]),
          reason: describe(found));
    }, skip: skip);

    test('綾瀬→羽田空港第3ターミナル: モノレール은 그대로 30 km/h라 京急가 1번이다', () {
      final found = find('n_ayase_tokyo_metro', 'n_haneda_airport_terminal_3_tokyo_monorail');
      expect((lines(first(found)).last, first(found).meters), ('l_keikyu_airport_line', 32800), reason: describe(found));
      expect(all(found).map((journey) => lines(journey).last), contains('l_tokyo_monorail_haneda_airport_line'), reason: describe(found));
    }, skip: skip);
  });

  group('짧은 新幹線 토막 (DESIGN §6.1)', () {
    /// 이어 탄 新幹線의 양 끝.
    List<(String, String)> runs(Journey journey) {
      final out = <(String, String)>[];
      for (final (k, leg) in journey.legs.indexed) {
        if (!leg.routeId.contains('shinkansen')) continue;
        final joined = k > 0 && journey.legs[k - 1].routeId.contains('shinkansen');
        joined ? out.last = (out.last.$1, leg.to) : out.add((leg.from, leg.to));
      }
      return out;
    }

    bool within(String station, String node) => network.sameStation(node, station);

    test('10분을 줄이지 못하는 토막은 후보에 없다', () {
      for (final from in const ['n_sakuragicho', 'n_yokohama', 'n_ofuna', 'n_shinagawa', 'n_nakayama']) {
        final found = find(from, 'n_ueno');
        for (final (a, b) in all(found).expand(runs)) {
          expect(within('n_tokyo', a) && within('n_ueno', b), isFalse, reason: '$from ${describe(found)}');
          expect(within('n_shinagawa', a) && within('n_tokyo', b), isFalse, reason: '$from ${describe(found)}');
        }
      }
    }, skip: skip);

    test('값을 하는 토막은 남는다: 中山→上野의 新横浜–東京', () {
      expect(runs(slot(find('n_nakayama', 'n_ueno'), ChoiceSlot.trunk)!).single.$2, 'n_tokyo');
    }, skip: skip);

    test('두 끝을 고른 구간과 新幹線 없이는 갈 수 없는 구간은 그대로다', () {
      for (final (from, to, via) in const [
        ('n_tokyo', 'n_ueno', <String>[]),
        ('n_sakuragicho', 'n_ueno', ['n_tokyo']),
        ('n_shin_tosu', 'n_kurume', <String>[]),
        ('n_kitakami', 'n_shin_hanamaki', <String>[]),
        ('n_komatsu', 'n_kagaonsen', <String>[]),
        ('n_ureshino_onsen', 'n_takeo_onsen', <String>[]),
      ]) {
        final found = find(from, to, via: via);
        expect(all(found).expand(runs), isNotEmpty, reason: '$from→$to ${describe(found)}');
      }
    }, skip: skip);

    test('토막이 걸린 길을 빼도 그 길에서 나오던 다른 길은 남는다: 東京→鶴見의 品鶴線', () {
      final found = find('n_tokyo', 'n_tsurumi');
      expect(all(found).map((journey) => journey.meters).take(2), [21700, 24600], reason: describe(found));
      expect(all(found).expand(runs), isEmpty, reason: describe(found));
    }, skip: skip);

    test('재래선인 博多南線·ガーラ湯沢 지선은 거르지 않는다', () {
      for (final (from, to, meters) in const [('n_hakata', 'n_hakata_minami', 8500), ('n_echigo_yuzawa', 'n_gala_yuzawa', 1800)]) {
        expect(first(find(from, to)).meters, meters, reason: '$from→$to');
      }
    }, skip: skip);
  });

  test('横浜→大宮: 東海道→東北가 첫 후보, 品鶴·大崎 경유 후보, 市営3号線 新横浜 줄기는 없음', () {
    final found = find('n_yokohama', 'n_omiya');
    expect(lines(first(found)), ['l_tokaido_main_line', 'l_tohoku_main_line'], reason: describe(found));
    expect(all(found).map(routes), contains(contains('r_osaki_branch_line')), reason: describe(found));
    expect(slot(found, ChoiceSlot.trunk), isNull, reason: describe(found));
  }, skip: skip);

  test('大宮→千葉: 総武 快速(東京 경유)·各停(錦糸町 경유) 둘 다', () {
    final found = find('n_omiya', 'n_chiba');
    final ways = all(found).map(routes).toList();
    expect(ways.any((way) => way.contains('r_sobu_main_line_ochanomizu_kinshicho')), isTrue, reason: describe(found));
    expect(ways.any((way) => way.last == 'r_sobu_main_line' && !way.contains('r_sobu_main_line_ochanomizu_kinshicho')), isTrue,
        reason: describe(found));
  }, skip: skip);

  test('大阪→天王寺: 環状線이 첫 후보, 新今宮에서 関西本線 후보', () {
    final found = find('n_osaka', 'n_tennoji');
    expect(lines(first(found)), ['l_osaka_loop_line'], reason: describe(found));
    expect(all(found).map(lines), contains(equals(['l_osaka_loop_line', 'l_kansai_main_line'])), reason: describe(found));
  }, skip: skip);

  test('池袋→品川: 山手線 東側(田端 경유) 후보', () {
    final found = find('n_ikebukuro', 'n_shinagawa');
    expect(all(found).any((journey) => journey.legs.first.routeId == 'r_yamanote_line' && journey.legs.first.to == 'n_tabata_tohoku_main'),
        isTrue, reason: describe(found));
  }, skip: skip);

  test('大阪梅田→京都河原町: 동률 키로 宝塚本線→京都本線(운행계통 이음)이 첫 후보', () {
    expect(routes(first(find('n_osaka_umeda_hankyu', 'n_kyoto_kawaramachi'))), ['r_takarazuka_main_line', 'r_kyoto_main_line']);
  }, skip: skip);

  test('東京→金沢: 東北→上越→北陸新幹線이 1번, 新幹線 없는 길이 2번', () {
    final found = find('n_tokyo', 'n_kanazawa');
    expect(lines(found.preferred!), ['l_tohoku_shinkansen', 'l_joetsu_shinkansen', 'l_hokuriku_shinkansen'], reason: describe(found));
    expect(all(found).elementAt(1), first(found));
    expect(lines(first(found)).where(network.data.shinkansenLines.contains), isEmpty, reason: describe(found));
  }, skip: skip);

  test('新幹線 줄기: 東京→博多·広島, 名古屋→大阪, 大阪→博多, 東京→新大阪', () {
    for (final (from, to, want) in [
      ('n_tokyo', 'n_hakata', ['l_tokaido_shinkansen', 'l_sanyo_shinkansen']),
      ('n_tokyo', 'n_hiroshima', ['l_tokaido_shinkansen', 'l_sanyo_shinkansen']),
      ('n_nagoya', 'n_osaka', ['l_tokaido_shinkansen', 'l_tokaido_main_line']),
      ('n_osaka', 'n_hakata', ['l_tokaido_main_line', 'l_sanyo_shinkansen']),
      ('n_tokyo', 'n_shin_osaka', ['l_tokaido_shinkansen']),
    ]) {
      final found = find(from, to);
      expect(lines(slot(found, ChoiceSlot.trunk)!), want, reason: '$from → $to\n${describe(found)}');
    }
    expect(all(find('n_tokyo', 'n_shin_osaka')).map(lines), contains(contains('l_chuo_main_line')));
  }, skip: skip);

  test('北陸 줄기: 金沢→新大阪·名古屋, 富山→京都는 北陸新幹線→敦賀→北陸本線→米原→東海道新幹線 (가지치기)', () {
    for (final (from, to) in [('n_kanazawa', 'n_shin_osaka'), ('n_kanazawa', 'n_nagoya'), ('n_toyama', 'n_kyoto')]) {
      final found = find(from, to);
      final trunk = slot(found, ChoiceSlot.trunk);
      expect(trunk == null ? null : lines(trunk), ['l_hokuriku_shinkansen', 'l_hokuriku_main_line', 'l_tokaido_shinkansen'],
          reason: '$from → $to\n${describe(found)}');
      expect(trunk!.legs[1].from, 'n_tsuruga');
      expect(trunk.legs[1].to, 'n_maibara');
    }
  }, skip: skip);

  test('盛岡→横手 오늘: 운휴 北上線은 후보에 없다', () {
    final found = find('n_morioka', 'n_yokote');
    expect(all(found).expand(lines), isNot(contains('l_kitakami_line')), reason: describe(found));
  }, skip: skip);

  test('都庁前→両国: 大江戸線 두 방향 모두, 갈림 역으로 갈리고, 긴 쪽은 그 방향 칸 그대로 저장된다', () {
    final found = find('n_tochomae', 'n_ryogoku');
    final oedo = [for (final journey in all(found)) if (journey.legs.length == 1 && journey.legs.single.routeId == 'r_oedo_line') journey];
    expect(oedo.map((journey) => journey.legs.single.direction).toSet(), {seqUp, seqDown}, reason: describe(found));
    expect(oedo.map((journey) => found.viaLabels[journey.pathKey]).nonNulls.toSet(), hasLength(2));
    final long = oedo.reduce((a, b) => a.meters > b.meters ? a : b);
    final leg = long.legs.single;
    final ride = Ride.draft(dateInput: today, legs: [
      RideLeg(
        seq: 0,
        lineId: LineId(leg.lineId),
        routeId: RouteId(leg.routeId),
        fromNode: NodeId(leg.from),
        toNode: NodeId(leg.to),
        direction: leg.direction,
        lineLabel: '',
        fromLabel: '',
        toLabel: '',
      ),
    ]);
    expect(RideInterpreter(network).expansions(ride).single.edges, long.edges.single);
  }, skip: skip);

  test('船橋→大貫, 南与野→田端: 화면에서 같은 두 후보가 갈림 역으로 갈려 둘 다 남는다', () {
    for (final (from, to) in [('n_funabashi', 'n_onuki'), ('n_minami_yono', 'n_tabata_tohoku_main')]) {
      final found = find(from, to);
      expect(found.viaLabels, isNotEmpty, reason: '$from → $to\n${describe(found)}');
    }
  }, skip: skip);

  test('東京→(上野, 환승)→大宮: 東北本線 두 구간, 上野 V 처음 켜짐', () async {
    final journey = first(find('n_tokyo', 'n_omiya', via: ['n_ueno'], viaChange: [true]));
    expect(routes(journey), ['r_tohoku_main_line', 'r_tohoku_main_line']);
    expect(journey.legs.first.to, 'n_ueno');
    final call = (await calls(journey)).single;
    expect((call.kind, call.defaultAlighted), (BoundaryKind.via, true));
  }, skip: skip);

  test('東京→(上野)→大宮: V 처음 꺼짐, 저장은 한 구간', () async {
    final journey = first(find('n_tokyo', 'n_omiya', via: ['n_ueno']));
    expect(routes(journey), ['r_tohoku_main_line', 'r_tohoku_main_line']);
    final call = (await calls(journey)).single;
    expect((call.kind, call.defaultAlighted), (BoundaryKind.via, false));
    final part = journeyParts(journey.legs, [call.defaultAlighted], viaSplits: journey.viaSplits).single;
    expect([for (final leg in part.legs) (leg.from, leg.to)], [('n_tokyo', 'n_omiya')]);
  }, skip: skip);

  test('鶴見→(海芝浦)→川崎: 浅野→海芝浦→浅野 되짚기', () {
    final journey = first(find('n_tsurumi', 'n_kawasaki', via: ['n_umi_shibaura']));
    final branch = [for (final leg in journey.legs) if (leg.routeId == 'r_tsurumi_line_asano_umi_shibaura') (leg.from, leg.to)];
    expect(branch, [('n_asano', 'n_umi_shibaura'), ('n_umi_shibaura', 'n_asano')]);
  }, skip: skip);

  test('경유 3개 장거리 3쌍: 길이 있고 찾기는 예산 8번', () {
    for (final (from, via, to) in [
      ('n_wakkanai', ['n_sapporo', 'n_sendai_senseki', 'n_osaka'], 'n_makurazaki'),
      ('n_tokyo', ['n_nagano', 'n_kanazawa', 'n_kyoto'], 'n_hakata'),
      ('n_aomori', ['n_niigata', 'n_nagoya', 'n_okayama'], 'n_kagoshima_chuo'),
    ]) {
      final run = JourneyChoiceRun(network, from, to, date: day, today: today, via: via, viaChange: const [false, false, false]);
      while (run.step()) {}
      expect(run.first, isA<Journey>(), reason: '$from → $to');
      expect(run.searches, lessThanOrEqualTo(choiceBudget(3)));
    }
  }, skip: skip);

  group('서지 않고 지나는 자리에서는 이어진 선로로만 넘어간다', () {
    JourneyChoices on(String date, String from, String to) => planJourneyChoices(network, from, to, date: DateSpan.parse(date), today: today);

    /// 서지 않고 지나며 다른 노선으로 넘어간 자리와 두 노선.
    Set<String> hops(JourneyChoices found) => {
          for (final journey in all(found))
            for (var i = 0; i + 1 < journey.legs.length; i++)
              if (judgeBoundaryEarly(network, journey.legs[i], journey.legs[i + 1], day: journey.day, dated: journey.dated)?.kind ==
                  BoundaryKind.passed)
                journey.legs[i].to,
        };

    test('2006년 小竹向原↔池袋: 新線과 有楽町線을 千川·要町에서 섞지 않는다', () {
      for (final (from, to) in const [
        ('n_kotake_mukaihara_tokyo_metro', 'n_ikebukuro_tokyo_metro'),
        ('n_ikebukuro_tokyo_metro', 'n_kotake_mukaihara_tokyo_metro'),
      ]) {
        final found = on('2006-05-01', from, to);
        expect([for (final journey in all(found).take(2)) (routes(journey).join('>'), journey.meters)],
            [('r_fukutoshin_line', 3000), ('r_yurakucho_line', 3200)], reason: describe(found));
        expect(hops(found), isEmpty, reason: describe(found));
      }
    }, skip: skip);

    test('新幹線이 서지 않는 역에서 재래선으로 뛰어내리지 않는다', () {
      for (final (date, from, to, at) in const [
        ('1980-05-01', 'n_tokyo', 'n_kikukawa', 'n_kakegawa'),
        ('1995-05-01', 'n_shin_yokohama', 'n_osaki', 'n_shinagawa'),
        ('1980-05-01', 'n_nagoya', 'n_anjo', 'n_mikawa_anjo'),
      ]) {
        final found = on(date, from, to);
        expect(all(found), isNotEmpty);
        expect(hops(found), isNot(contains(at)), reason: '$date $from→$to\n${describe(found)}');
      }
    }, skip: skip);

    test('노선 연결 표의 분기도 선로 연결로 읽고, 이어짐과 가린다: 拝島 青梅線–八高線', () {
      final links = [
        for (final link in network.trackLinksAt('n_haijima'))
          if ({link.line, link.otherLine}.containsAll(const {'l_ome_line', 'l_hachiko_line'})) link,
      ];
      expect(links, isNotEmpty);
      expect(links.every((link) => link.fork), isTrue);
      expect(network.data.trackLinks.where((link) => !link.fork), isNotEmpty);
    }, skip: skip);

    test('서지 않는 분기점에서 되돌아야 하는 길은 다음 역까지 가서 갈아탄다', () {
      for (final (from, to, at, meters) in const [
        ('n_nishi_chofu', 'n_keio_tamagawa', 'n_chofu_keio', 2700),
        ('n_kishi_kintetsu', 'n_komagatani', 'n_furuichi_kintetsu', 5100),
        ('n_higashi_niigata', 'n_echigo_ishiyama', 'n_niigata', 9100), // 上沼垂信号場을 두 번 지난다
      ]) {
        for (final (a, b) in [(from, to), (to, from)]) {
          final journey = find(a, b).preferred!;
          expect([for (final leg in journey.legs) (leg.from, leg.to)], [(a, at), (at, b)], reason: '$a→$b');
          expect((journey.meters, rankingTransfers(network, journey)), (meters, 1), reason: '$a→$b');
        }
      }
      // 함께 쓰는 선로 쪽으로는 그대로 앉아서 지난다
      final straight = find('n_niigata', 'n_echigo_ishiyama').preferred!;
      expect(routes(straight), ['r_shinetsu_main_line']);
      expect(rankingTransfers(network, straight), 0);
      expect(rankingTransfers(network, find('n_fuda', 'n_keio_tamagawa').preferred!), 0);
    }, skip: skip);

    test('선로가 이어진 분기점은 그대로 앉아서 지난다: 名古屋→上小田井', () {
      for (final date in const ['1980-05-01', today]) {
        final journey = first(on(date, 'n_meitetsu_nagoya', 'n_kami_otai_meitetsu'));
        expect(routes(journey), ['r_nagoya_main_line', 'r_inuyama_line']);
        expect(rankingTransfers(network, journey), 0);
      }
    }, skip: skip);
  });
}
