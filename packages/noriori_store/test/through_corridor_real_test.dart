import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;
import 'package:test/test.dart';

import 'support.dart';

/// 앱에 실린 판의 직통 띠와 애칭 열차가 한 번에 기록의 경계·후보·왕복에 닿는 자리 (DESIGN §2.13·§6.1).
void main() {
  final master = File('../../apps/noriori/assets/pack/master.sqlite');
  final names = File('../../apps/noriori/assets/pack/names.sqlite');
  final skip = needsPack([master, names], '앱에 실을 판이 없다');
  const today = '2026-12-21';
  const day = '2026-12-01';

  late UserDb db;
  late PackReader reader;
  late Network network;
  late Network plain;
  late Directory folder;

  setUpAll(() async {
    if (skip != null) return;
    db = UserDb(openDirect(File(':memory:')));
    await db.customStatement("ATTACH 'file:${master.absolute.path}?mode=ro&immutable=1' AS master");
    await db.customStatement("ATTACH 'file:${names.absolute.path}?mode=ro&immutable=1' AS names");
    reader = PackReader(db);
    network = Network(await NetworkReader(db).read());
    // 띠만 비운 같은 판
    folder = Directory.systemTemp.createTempSync('noriori_corridor');
    final copy = master.copySync('${folder.path}/master.sqlite');
    sqlite3.open(copy.path)
      ..execute('DELETE FROM through_corridor_stop')
      ..execute('DELETE FROM through_corridor_part')
      ..execute('DELETE FROM through_corridor')
      ..close();
    final bare = UserDb(openDirect(File(':memory:')));
    await bare.customStatement("ATTACH 'file:${copy.path}?mode=ro&immutable=1' AS master");
    await bare.customStatement("ATTACH 'file:${names.absolute.path}?mode=ro&immutable=1' AS names");
    plain = Network(await NetworkReader(bare).read());
    await bare.close();
  });

  tearDownAll(() async {
    if (skip != null) return;
    await db.close();
    folder.deleteSync(recursive: true);
  });

  List<String> routes(Journey journey) => [for (final leg in journey.legs) leg.routeId];

  Future<List<BoundaryCall>> calls(Journey journey, {String? train}) async => [
        for (var i = 0; i + 1 < journey.legs.length; i++)
          judgeBoundary(network, journey.legs[i], journey.legs[i + 1],
              linksA: await reader.routeLinks(journey.legs[i].routeId),
              linksB: await reader.routeLinks(journey.legs[i + 1].routeId),
              day: journey.day,
              dated: journey.dated,
              seam: journey.seamAt(i),
              via: journey.viaAt(i),
              train: train),
      ];

  /// 처음부터 「내려서 환승함」이 켜진 역.
  Future<List<String>> changes(Journey journey, {Network? on}) async {
    final flags = defaultAlightedFlags(on ?? network, journey, await calls(journey));
    return [for (final (i, flag) in flags.indexed) if (flag) journey.legs[i].to];
  }

  Journey find(String from, String to, {String? date = day, List<String> via = const []}) =>
      planJourney(network, from, to, date: date == null ? null : DateSpan.parse(date), today: today, via: via, viaChange: [for (final _ in via) false])
          as Journey;
  JourneyChoices choices(String from, String to, {String date = day}) =>
      planJourneyChoices(network, from, to, date: DateSpan.parse(date), today: today);

  group('직통 띠와 「내려서 환승함」의 처음 값', () {
    test('띠 157개를 읽는다. 정차역을 가리는 띠는 50개다', () {
      expect(network.data.corridors, hasLength(157));
      expect([for (final c in network.data.corridors) if (c.stops != null) c.id], hasLength(50));
    }, skip: skip);

    test('띠 하나를 끝까지 타면 어느 경계에서도 갈아타지 않는다', () async {
      // 띠의 부분마다 구간 하나인 길. 운행 계통 표나 띠가 모든 이음을 말해야 한다
      final bad = <String>[];
      for (final corridor in network.data.corridors) {
        final on = DateSpan.parse(corridor.period.ended ? dayBefore(corridor.period.toLo) : day);
        final journey = Journey([
          for (final part in corridor.parts)
            JourneyLeg(lineId: network.routes[part.routeId]!.lineId, routeId: part.routeId, from: part.from, to: part.to, meters: 1),
        ], day: on, dated: true);
        final found = await calls(journey);
        final flags = defaultAlightedFlags(network, journey, found);
        for (final (i, flag) in flags.indexed) {
          if (flag) bad.add('${corridor.id} ${journey.legs[i].to} ${found[i].kind.name}');
        }
      }
      // 京急蒲田에서 방향을 바꾸는 직통. 방향 전환 경계는 띠가 있어도 처음에 켠다 (DESIGN §6.1)
      expect(bad, ['tc_kq_airport_zushi n_keikyu_kamata reversal']);
    }, skip: skip);

    test('梅田→千里中央은 江坂에서, 新宿→新木場은 大崎에서 갈아타지 않는다', () async {
      final north = find('n_umeda', 'n_senri_chuo_kita_osaka_kyuko');
      expect(await changes(north), isEmpty);
      expect(await changes(north, on: plain), ['n_esaka_osaka_metro'], reason: '띠가 없으면 켜진다');
      expect(await changes(find('n_umeda', 'n_senri_chuo_kita_osaka_kyuko', date: null)), isEmpty);
      final bay = find('n_shinjuku', 'n_shin_kiba_tokyo_waterfront_area_rapid_transit', via: const ['n_osaki']);
      expect(routes(bay), ['r_yamanote_line', 'r_rinkai_line']);
      expect(await changes(bay), isEmpty);
      final back = find('n_shin_kiba_tokyo_waterfront_area_rapid_transit', 'n_shinjuku', via: const ['n_osaki_tokyo_waterfront_area_rapid_transit']);
      expect(await changes(back), isEmpty);
    }, skip: skip);

    test('띠의 기간 밖에서는 그대로 환승이다', () async {
      // 江坂은 1970-02-24부터 이어졌고, 다닌 구간만 때마다 다르다
      for (final date in const ['1970-09-14', '1987-04-17', '1987-04-18', '2024-03-22']) {
        expect(await changes(find('n_umeda', 'n_senri_chuo_kita_osaka_kyuko', date: date)), isEmpty, reason: date);
      }
      // 上野東京ライン은 2015-03-14에 이어졌다
      expect(await changes(find('n_utsunomiya', 'n_yokohama', date: '2015-03-13')), isNotEmpty);
      expect(await changes(find('n_utsunomiya', 'n_yokohama', date: '2015-03-14')), isEmpty);
      // 湖西線 新快速은 밤에 한 편도 없어 띠를 넣지 않았다
      expect(await changes(find('n_omi_imazu', 'n_osaka')), ['n_yamashina']);
      expect(await changes(find('n_umeda', 'n_senri_chuo_kita_osaka_kyuko', date: '2024-03-23')), isEmpty);
    }, skip: skip);

    test('직통이 시작된 날을 아는 띠: 그 전날은 환승이고 그날부터 한 번에 간다', () async {
      for (final (from, to, before, first, at) in const [
        ('n_hachioji', 'n_kawagoe', '1996-03-15', '1996-03-16', 'n_komagawa'),
        ('n_himeji', 'n_banshu_ako', null, '1951-12-26', null),
        ('n_hanno_seibu', 'n_seibu_chichibu', null, '1969-10-14', null),
        // 志摩線 白木–五知는 1993-09-11에 새 선로로 옮겼다: 그 앞에는 옛 선로로 이어 간다
        ('n_ujiyamada', 'n_kashikojima', null, '1980-06-01', null),
        // 日永–西日野는 수해로 쉬다가 이날 다시 열렸고, 그날 첫차부터 四日市로 이어졌다
        ('n_asunarou_yokkaichi', 'n_nishihino', null, '1976-04-01', null),
        ('n_asunarou_yokkaichi', 'n_nishihino', null, '1986-02-27', null),
      ]) {
        if (before != null) expect(await changes(find(from, to, date: before)), [at], reason: '$from→$to $before');
        expect(await changes(find(from, to, date: first)), isEmpty, reason: '$from→$to $first');
      }
    }, skip: skip);

    test('직통이 시작된 날을 모르는 띠는 확인된 첫날 앞의 날에 환승을 끄지 않는다', () async {
      // 둘 다 그때 직통이 있었다는 자료를 찾지 못했다. 확인된 뒤의 날에는 한 번에 간다
      for (final (from, to, old, line) in const [
        ('n_naruto_naruto', 'n_tokushima', '1965-06-01', 'r_naruto_line'),
        ('n_naruto_naruto', 'n_tokushima', '1970-02-28', 'r_naruto_line'),
      ]) {
        final before = find(from, to, date: old);
        expect(routes(before), contains(line), reason: '$from→$to');
        expect(await changes(before), isNotEmpty, reason: '$from→$to $old');
        final now = find(from, to);
        expect(await changes(now), isEmpty, reason: '$from→$to 지금');
      }
      final unknown = [for (final c in network.data.corridors) if (c.period.startUnknown) c];
      expect(unknown, hasLength(19));
      expect([for (final c in unknown) if (c.period.fromHi == NetPeriod.minDate) c.id], isEmpty);
    }, skip: skip);

    test('한 방향 띠는 거꾸로 가면 환승이다: 新鵜沼→河和', () async {
      final corridor = network.data.corridors.singleWhere((c) => c.forward);
      expect(corridor.id, 'tc_meitetsu_unuma_kowa');
      JourneyLeg leg(NetServicePart part, {bool back = false}) => JourneyLeg(
          lineId: network.routes[part.routeId]!.lineId, routeId: part.routeId, from: back ? part.to : part.from, to: back ? part.from : part.to, meters: 1);
      final out = Journey([for (final part in corridor.parts) leg(part)], day: DateSpan.parse(day), dated: true);
      final home = Journey([for (final part in corridor.parts.reversed) leg(part, back: true)], day: DateSpan.parse(day), dated: true);
      expect(await changes(out), isEmpty);
      expect(await changes(home), isNotEmpty);
    }, skip: skip);

    test('海老名→新宿三丁目: 相鉄·JR 직통으로 新宿까지 가서 한 번 갈아탄다', () async {
      final journey = find('n_ebina_sotetsu', 'n_shinjuku_sanchome_tokyo_metro', via: const ['n_hazawa_yokohama_kokudai_sotetsu', 'n_shinjuku']);
      expect(routes(journey), containsAllInOrder(['r_sotetsu_main_line', 'r_sotetsu_shin_yokohama_line', 'r_yamanote_line']));
      expect(await changes(journey), ['n_shinjuku']);
    }, skip: skip);

    test('띠를 벗어나거나 서지 않는 역이면 환승이 남는다', () async {
      Future<List<String>> along(String from, String to, List<String> lines) async {
        for (final choice in choices(from, to).all) {
          if (routes(choice.journey).join(',') == lines.join(',')) return changes(choice.journey);
        }
        fail('$from→$to $lines');
      }

      // 京成本線 열차는 北総線으로 들어가지 않는다
      expect(await along('n_nippori_keisei', 'n_shin_kamagaya_hokuso', ['r_keisei_main_line', 'r_hokuso_line']), ['n_keisei_takasago_keisei']);
      // 東西線 직통은 三鷹까지다
      expect(await along('n_hachioji', 'n_otemachi_tokyo_metro', ['r_chuo_main_line', 'r_tozai_line_tokyo_metro']), ['n_nakano']);
      expect(await along('n_mitaka', 'n_otemachi_tokyo_metro', ['r_chuo_main_line', 'r_tozai_line_tokyo_metro']), isEmpty);
      // 埼京線은 五反田에 서지 않는다
      expect(await along('n_shin_kiba_tokyo_waterfront_area_rapid_transit', 'n_gotanda', ['r_rinkai_line', 'r_yamanote_line']),
          ['n_osaki_tokyo_waterfront_area_rapid_transit']);
      // 総武線快速은 有楽町에 서지 않는다
      expect(await along('n_yurakucho', 'n_chiba', ['r_tokaido_main_line', 'r_sobu_main_line']), ['n_tokyo']);
      // 近鉄 직통과 山陽 직통은 서로 다른 열차다. 山陽 직통은 大物에 서지 않아 거기서 탈 수도 없다
      expect(
          await along('n_osaka_namba_kintetsu', 'n_sanyo_himeji',
              ['r_hanshin_namba_line', 'r_hanshin_main_line', 'r_kobe_kosoku_line_hanshin', 'r_sanyo_main_line_sanyo']),
          ['n_daimotsu', 'n_motomachi_hanshin']);
    }, skip: skip);

    test('후보·차례·순위의 환승 수는 띠를 보지 않는다', () {
      String shape(JourneyChoices found, Network on) =>
          [for (final choice in found.all) '${choice.slot.name} ${rankingTransfers(on, choice.journey)} ${estimatedMinutes(on, choice.journey)} ${choice.journey.pathKey}'].join('\n');
      for (final (from, to) in const [
        ('n_umeda', 'n_senri_chuo_kita_osaka_kyuko'),
        ('n_shinjuku', 'n_shin_kiba_tokyo_waterfront_area_rapid_transit'),
        ('n_ebina_sotetsu', 'n_shinjuku_sanchome_tokyo_metro'),
        ('n_hachioji', 'n_otemachi_tokyo_metro'),
      ]) {
        final bare = planJourneyChoices(plain, from, to, date: DateSpan.parse(day), today: today);
        expect(shape(choices(from, to), network), shape(bare, plain), reason: '$from→$to');
      }
      expect(rankingTransfers(network, find('n_umeda', 'n_senri_chuo_kita_osaka_kyuko')), 1);
    }, skip: skip);
  });

  group('近鉄 中川短絡線', () {
    const link = 'r_nakagawa_connecting_line';
    test('大阪難波↔近鉄名古屋의 후보에 伊勢中川에 들르지 않는 길이 있다', () {
      for (final (from, to) in const [('n_osaka_namba_kintetsu', 'n_kintetsu_nagoya'), ('n_kintetsu_nagoya', 'n_osaka_namba_kintetsu')]) {
        final way = [for (final choice in choices(from, to).all) if (routes(choice.journey).contains(link)) choice.journey];
        expect(way, hasLength(1), reason: '$from→$to');
        expect(way.single.meters, 188900);
        expect([for (final leg in way.single.legs) ...[leg.from, leg.to]], isNot(contains('n_ise_nakagawa')));
        final derived = RideInterpreter(network).ride(journeyParts(way.single.legs, List.filled(way.single.legs.length - 1, false), trains: List.filled(way.single.legs.length, 'nt_meihan')).single.draft(dateInput: day));
        expect((derived.status, derived.km10), (ResolveStatus.ok, 1889));
        expect({for (final hit in derived.nodes) hit.node.value}, isNot(contains('n_ise_nakagawa')));
      }
    }, skip: skip);

    test('두 끝이 모두 名阪特急의 정차역일 때만 短絡線을 지난다. 생기기 전의 날에는 없다', () {
      List<bool> via(String from, String to) => [for (final choice in choices(from, to).all) routes(choice.journey).contains(link)];
      // 津와 名張에는 서고, 今里·川合高岡·久居에는 서지 않는다. 1번도 다른 후보도 그 선로로 가지 않는다
      expect(via('n_nabari', 'n_tsu_kintetsu'), contains(true));
      for (final (from, to) in const [
        ('n_imazato_kintetsu', 'n_kuwana_kintetsu'),
        ('n_kuwana_kintetsu', 'n_imazato_kintetsu'),
        ('n_kawai_takaoka', 'n_hisai'),
        ('n_hisai', 'n_kawai_takaoka'),
        ('n_osaka_uehommachi', 'n_hisai'),
      ]) {
        expect(via(from, to), isNot(contains(true)), reason: '$from→$to');
        expect(routes(find(from, to)), isNot(contains(link)), reason: '$from→$to 첫 후보');
        expect(routes(planJourneyDefault(network, from, to, date: DateSpan.parse(day), today: today).preferred as Journey), isNot(contains(link)));
      }
      expect(routes(find('n_imazato_kintetsu', 'n_kuwana_kintetsu', date: null)), isNot(contains(link)), reason: '날짜 모름');
      expect([for (final choice in choices('n_osaka_uehommachi', 'n_kintetsu_nagoya', date: '1961-03-01').all) ...routes(choice.journey)], isNot(contains(link)));
    }, skip: skip);

    // 선로는 1925년부터 있었지만 그리로 가는 특급은 1966-12-20부터 이듬해 新ノ口連絡線이 열리기 전날까지만 다녔다. 선로가 열린 날과 열차가 다닌 날이
    // 어긋나는 하나뿐인 곳이다
    test('大和八木의 八木連絡線은 京都–賢島 특급이 그리로 다닌 날에만 열린다', () {
      const yagi = 'r_yagi_connecting_line';
      final cells = {for (final row in network.data.routeEdges) if (row.routeId == yagi) row.edgeId};
      expect(cells, isNotEmpty);
      final life = [for (final cell in cells) ...network.livesOf(cell)];
      expect(life.map((l) => (l.period.fromHi, l.period.toLo)).toSet(), {('1925-03-21', '1967-12-20')});
      final trains = NamedTrains.of(network);
      bool open(String? date, String from, String to) {
        final closed = trains.closedBypasses(from, to, date == null ? null : DateSpan.parse(date)).intersection(cells);
        expect(closed, anyOf(isEmpty, cells));
        return closed.isEmpty;
      }

      const kyoto = 'n_kyoto_kintetsu', ujiyamada = 'n_ujiyamada';
      expect({for (final date in ['1950-06-01', '1960-05-01', '1966-12-19', '1966-12-20', '1967-05-01', '1967-12-19', '1967-12-20', day, null]) date: open(date, kyoto, ujiyamada)}, {
        '1950-06-01': false,
        '1960-05-01': false,
        '1966-12-19': false,
        '1966-12-20': true,
        '1967-05-01': true,
        '1967-12-19': true,
        '1967-12-20': false,
        day: false,
        null: false,
      });
      expect(open('1967-05-01', ujiyamada, kyoto), isTrue);
      expect(open('1967-05-01', 'n_osaka_uehommachi', 'n_kintetsu_nagoya'), isFalse, reason: '그 특급의 역이 아니다');
      for (final date in ['1960-05-01', '1966-12-19', day]) {
        expect([for (final choice in choices(kyoto, ujiyamada, date: date).all) ...routes(choice.journey)], isNot(contains(yagi)), reason: date);
      }
      final way = trains.resolve('nt_kintetsu_kyoto_kashikojima', kyoto, ujiyamada, date: DateSpan.parse('1967-05-01')).initial!;
      expect([for (final leg in way.legs) leg.routeId.value], contains(yagi));
    }, skip: skip);
  });

  group('애칭 열차', () {
    Journey trip(String train, String from, String to, {String date = day}) {
      final way = NamedTrains.of(network).resolve(train, from, to, date: DateSpan.parse(date)).initial!;
      final span = DateSpan.parse(date);
      final legs = way.journeyLegs(network, day: span);
      final resolver = RouteResolver(network);
      return Journey(legs,
          day: span,
          dated: true,
          edges: [for (final leg in legs) resolver.record(leg.routeId, leg.from, leg.to, date: span, direction: leg.direction).edges]);
    }

    test('はるか: 고른 열차가 안쪽 경계를 모두 잇고 한 기록이 된다. 고르지 않으면 그대로다', () async {
      final journey = trip('nt_haruka', 'n_kyoto', 'n_kansai_airport');
      expect(journey.legs, hasLength(6));
      final with_ = await calls(journey, train: 'nt_haruka');
      expect([for (final call in with_) call.namedTrain], everyElement('nt_haruka'));
      expect([for (final call in with_) call.kind], everyElement(isIn([BoundaryKind.passed, BoundaryKind.service, BoundaryKind.through])));
      expect([for (final call in with_) call.kind], contains(BoundaryKind.through));
      expect([for (final call in with_) call.defaultAlighted], everyElement(isFalse));
      final flags = defaultAlightedFlags(network, journey, with_);
      expect(flags, everyElement(isFalse));
      final parts = journeyParts(journey.legs, flags, trains: List.filled(6, 'nt_haruka'));
      expect((parts.length, parts.single.legs.length, parts.single.namedTrainId), (1, 6, 'nt_haruka'));
      expect(journeyParts(journey.legs, flags).length, greaterThan(1), reason: '열차가 없으면 노선마다다');
      expect([for (final call in await calls(journey)) call.namedTrain], everyElement(isNull));
      // 경로를 벗어나는 열차는 근거가 아니다
      final wrong = await calls(journey, train: 'nt_shirasagi');
      expect(wrong, await calls(journey));
    }, skip: skip);

    test('はるか에서 阪和線 보통으로 바꿔 타면 띠가 두 구간을 덮어도 환승이다', () async {
      // 天王寺까지 はるか, 거기부터는 열차를 고르지 않았다
      final journey = trip('nt_haruka', 'n_kyoto', 'n_kansai_airport');
      final at = journey.legs.indexWhere((leg) => leg.routeId == 'r_hanwa_line');
      final trains = [for (var i = 0; i < journey.legs.length; i++) i < at ? 'nt_haruka' : null];
      final plainCalls = await calls(journey);
      final judged = [
        for (final (i, call) in plainCalls.indexed)
          trains[i] == trains[i + 1] ? call : call.changingTrain(),
      ];
      expect(judged[at - 1].defaultAlighted, isTrue);
      expect(defaultAlightedFlags(network, journey, judged)[at - 1], isTrue);
      // 直通 띠가 덮는 경계(江坂)도 같다
      final north = find('n_umeda', 'n_senri_chuo_kita_osaka_kyuko');
      final joined = await calls(north);
      expect(defaultAlightedFlags(network, north, joined), [false]);
      expect(defaultAlightedFlags(network, north, [for (final call in joined) call.changingTrain()]), [true]);
    }, skip: skip);

    test('しらさぎ의 왕복: 大垣–関ヶ原은 갈 때 新垂井, 올 때 垂井다', () {
      const branch = 'r_tokaido_main_line_ogaki_sekigahara';
      for (final (from, to, out, home) in const [
        ('n_nagoya', 'n_tsuruga', true, false),
        ('n_tsuruga', 'n_nagoya', false, true),
        ('n_ogaki', 'n_maibara', true, false),
      ]) {
        final journey = trip('nt_shirasagi', from, to);
        expect(routes(journey).contains(branch), out);
        final trains = List.filled(journey.legs.length, 'nt_shirasagi');
        final back = planWayBack(network, journey,
            date: day, alight: List.filled(journey.legs.length - 1, false), trains: trains);
        expect(back.exact, isTrue, reason: '$from→$to ${back.block}');
        expect(routes(back.journey).contains(branch), home, reason: '$from→$to');
        expect((back.journey.legs.first.from, back.journey.legs.last.to), (to, from));
        expect(back.alight, everyElement(isFalse));
        expect(back.trains, List.filled(back.journey.legs.length, 'nt_shirasagi'));
        final parts = journeyParts(back.journey.legs, back.alight, viaSplits: back.journey.viaSplits, trains: back.trains);
        expect(parts, hasLength(1));
        expect(RideInterpreter(network).ride(parts.single.draft(dateInput: day)).status, ResolveStatus.ok);
        // 열차를 고르지 않으면 지금처럼 간 선로 그대로 돌아온다
        final bare = planWayBack(network, journey, date: day, alight: List.filled(journey.legs.length - 1, false));
        expect(routes(bare.journey), routes(journey).reversed.toList());
      }
    }, skip: skip);

    test('다니지 않게 된 뒤의 날로 적은 왕복도 편도와 같이 된다: 2012년의 富士', () {
      const late = '2012-05-01';
      final journey = trip('nt_fuji_sleeper', 'n_tokyo', 'n_oita', date: late);
      final trains = List.filled(journey.legs.length, 'nt_fuji_sleeper');
      final back = planWayBack(network, journey, date: late, alight: List.filled(journey.legs.length - 1, false), trains: trains);
      expect((back.block, back.node), (null, null));
      expect((back.journey.legs.first.from, back.journey.legs.last.to), ('n_oita', 'n_tokyo'));
      final home = journeyParts(back.journey.legs, back.alight, viaSplits: back.journey.viaSplits, trains: back.trains).single.draft(dateInput: late);
      expect(NamedTrains.of(network).keeps('nt_fuji_sleeper', home.legs, date: DateSpan.parse(late)), TrainRelease.notRunning, reason: '날짜 판정은 그대로다');
      expect(NamedTrains.of(network).onPath('nt_fuji_sleeper', home.legs, date: DateSpan.parse(late)), isNull);
    }, skip: skip);

    test('열차 앞뒤로 다른 노선을 탄 왕복: 열차 구간만 바꾸고 나머지는 뒤집는다', () {
      final train = trip('nt_shirasagi', 'n_nagoya', 'n_maibara');
      final more = find('n_maibara', 'n_hikone');
      final journey = Journey([...train.legs, ...more.legs], day: train.day, dated: true, edges: [...train.edges, ...more.edges]);
      final back = planWayBack(network, journey,
          date: day,
          alight: [for (var i = 1; i < journey.legs.length; i++) i == train.legs.length],
          trains: [...List.filled(train.legs.length, 'nt_shirasagi'), for (final _ in more.legs) null]);
      expect(back.exact, isTrue, reason: '${back.block}');
      expect(back.trains.first, isNull);
      expect(back.trains.last, 'nt_shirasagi');
      expect(back.alight.first, isTrue);
      expect(routes(back.journey), isNot(contains('r_tokaido_main_line_ogaki_sekigahara')));
      expect(back.journey.legs.last.to, 'n_nagoya');
    }, skip: skip);

    test('돌아오는 경로가 없는 열차는 왕복을 막는다', () {
      // 한 방향 경로뿐인 열차를 판에서 찾는다
      final span = DateSpan.parse(day);
      final trains = NamedTrains.of(network);
      var seen = 0;
      for (final train in network.data.trains) {
        final edition = train.editions.last;
        if (edition.period.ended || edition.paths.length != 1 || !edition.paths.single.forward) continue;
        final path = edition.paths.single;
        final from = path.stops.first.node;
        final to = path.stops.last.node;
        if (trains.resolve(train.id, to, from, date: span).ways.isNotEmpty) continue;
        final journey = trip(train.id, from, to);
        final back = planWayBack(network, journey,
            date: day, alight: List.filled(journey.legs.length - 1, false), trains: List.filled(journey.legs.length, train.id));
        expect(back.block, WayBackBlock.oneWay, reason: train.id);
        seen++;
      }
      expect(seen, greaterThan(0));
    }, skip: skip);
  });
}
