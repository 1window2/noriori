import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'support.dart';

/// 앱 팩으로 본 한 번에 기록의 그날 소속·그날 서는 노드·그날 이름 (DESIGN §6.1 고정 사례).
/// 木古内·小倉 결함과 이관 이음매의 회귀를 막는다.
void main() {
  final master = File('../../apps/noriori/assets/pack/master.sqlite');
  final names = File('../../apps/noriori/assets/pack/names.sqlite');
  final skip = needsPack([master, names], '앱 팩이 없다');
  const today = '2026-12-21';

  late UserDb db;
  late PackReader reader;
  late Network network;

  setUpAll(() async {
    if (skip != null) return;
    db = UserDb(openDirect(File(':memory:')));
    await db.customStatement("ATTACH 'file:${master.absolute.path}?mode=ro&immutable=1' AS master");
    await db.customStatement("ATTACH 'file:${names.absolute.path}?mode=ro&immutable=1' AS names");
    reader = PackReader(db, languages: PackReader.japaneseFirst);
    network = Network(await NetworkReader(db).read());
  });

  tearDownAll(() async {
    if (skip == null) await db.close();
  });

  JourneyResult plan(String from, String to, String? date) =>
      planJourney(network, from, to, date: date == null ? null : DateSpan.parse(date), today: today);

  Journey find(String from, String to, String? date) {
    final found = plan(from, to, date);
    expect(found, isA<Journey>(), reason: '$from → $to @$date 경로');
    return found as Journey;
  }

  /// 구간마다 `노선 ID:출발>도착`.
  List<String> legs(Journey journey) => [for (final leg in journey.legs) '${leg.lineId}:${leg.from}>${leg.to}'];

  Future<List<BoundaryCall>> calls(Journey journey) async => [
        for (var i = 0; i + 1 < journey.legs.length; i++)
          judgeBoundary(
            network,
            journey.legs[i],
            journey.legs[i + 1],
            linksA: await reader.routeLinks(journey.legs[i].routeId, carryover: journey.day == null),
            linksB: await reader.routeLinks(journey.legs[i + 1].routeId, carryover: journey.day == null),
            day: journey.day,
            dated: journey.dated,
            seam: journey.seamAt(i),
          ),
      ];

  group('길찾기 (§8.1)', () {
    test('木古内→函館 2027-02-04: 道南いさりび + 函館本線, 五稜郭는 이음매가 아니라 노선 바꿈(토글 켜짐·직통 가능)', () async {
      final journey = find('n_kikonai', 'n_hakodate', '2027-02-04');
      expect(legs(journey), [
        'l_donan_isaribi_railway_line:n_kikonai>n_goryokaku',
        'l_hakodate_main_line:n_goryokaku>n_hakodate',
      ]);
      expect(journey.seamAt(0), isNull);
      final [call] = await calls(journey);
      expect((call.toggle, call.defaultAlighted, call.through), (true, true, true));
    });

    test('木古内→函館 날짜 모름: 오늘 노선(道南いさりび)으로 찾는다. 폐선 江差線이 아니다', () {
      expect(legs(find('n_kikonai', 'n_hakodate', null)).first, 'l_donan_isaribi_railway_line:n_kikonai>n_goryokaku');
    });

    test('小倉→折尾 오늘: 그날 서는 n_kokura에서 출발한다(옛 자리 노드가 아님)', () {
      expect(find('n_kokura', 'n_orio', today).legs.first.from, 'n_kokura');
    });

    test('三岐線 西藤原→近鉄富田 오늘: 三岐朝明 신호장에서 앉은 채 지나는 통과(P)', () async {
      final journey = find('n_nishi_fujiwara', 'n_kintetsu_tomida_sangi', today);
      expect(journey.legs.first.to, 'n_sangi_asake_signal');
      expect((await calls(journey)).single.kind, BoundaryKind.passed);
    });

    test('京阪京津線 石山→坂本比叡山口 1987-04-01, 近鉄大阪線 桃園→東青山(旧) 1965-06-01: 경로가 있다', () {
      find('n_ishiyama', 'n_sakamoto_hieizanguchi', '1987-04-01');
      find('n_momozono', 'n_higashi_aoyama_osaka', '1965-06-01');
    });

    test('高松 1987: 予讃線↔高徳線은 옛 자리 노드에서 갈아탄다(지금 자리 노드의 거짓 통과 없음)', () {
      final journey = find('n_sakaide', 'n_ritsurin', '1987-04-01');
      expect(journey.legs.first.to, 'n_takamatsu_kotoku_old');
    });

    test('軽井沢→長野 오늘: 篠ノ井 이음매, 토글 꺼짐, 이관일 1997-10-01', () async {
      final journey = find('n_karuizawa', 'n_nagano', today);
      expect(legs(journey), [
        'l_shinano_railway_line:n_karuizawa>n_shinonoi',
        'l_shinetsu_main_line:n_shinonoi>n_nagano',
      ]);
      expect(journey.seamAt(0), const SeamInfo('1997-10-01'));
      final [call] = await calls(journey);
      expect((call.toggle, call.defaultAlighted), (true, false));
    });

    test('오늘 이음매 15곳과 이관일 (§8.1-4, N3: 같은 노선의 회사 행 쪼개짐을 건너뜀)', () {
      final seams = <String, Set<String?>>{};
      for (final seam in debugJourneySeams(network, DateSpan.parse(today))) {
        (seams[seam.node] ??= {}).add(seam.raw);
      }
      expect(seams, {
        'n_nagano': {'2015-03-14'},
        'n_naoetsu': {'2015-03-14'},
        'n_myoko_kogen': {'2015-03-14'},
        'n_ichiburi': {'2015-03-14'},
        'n_kurikara': {'2015-03-14'},
        'n_daishoji_ir_ishikawa': {'2024-03-16'},
        'n_tsuruga': {'2024-03-16'},
        'n_metoki': {'2002-12-01'},
        'n_morioka': {'2002-12-01'},
        'n_miyako': {'2019-03-23'},
        'n_shinonoi': {'1997-10-01'},
        'n_awa_kainan': {'2020-11-01'},
        'n_yatsushiro': {'2004-03-13'},
        'n_wakura_onsen': {'1991-09-01'},
        'n_tsukuda_dosan': {'1962-07-18'},
      });
    });

    test('長野→柏崎 오늘: 直江津 이음매 2015-03-14', () {
      final journey = find('n_nagano', 'n_kashiwazaki', today);
      final at = journey.legs.indexWhere((leg) => leg.to == 'n_naoetsu');
      expect(journey.seamAt(at), const SeamInfo('2015-03-14'));
    });

    test('二戸→三戸 오늘: 目時 이음매 2002-12-01', () {
      expect(find('n_ninohe', 'n_sannohe', today).seamAt(0), const SeamInfo('2002-12-01'));
    });

    test('徳島→阿波池田 오늘·1965: 佃 이음매 1962-07-18(1987-04-01 회사 쪼개짐이 아님)', () {
      for (final date in [today, '1965-06-01']) {
        final journey = find('n_tokushima', 'n_awa_ikeda', date);
        final at = journey.legs.indexWhere((leg) => leg.to == 'n_tsukuda_dosan');
        expect(journey.seamAt(at), const SeamInfo('1962-07-18'), reason: date);
      }
    });

    test('牟岐→海部 오늘: 阿波海南은 환승 고정(X) + 이관일, 「이후 직통」 없음', () async {
      final journey = find('n_mugi_mugi', 'n_kaifu', today);
      expect(journey.seamAt(0), const SeamInfo('2020-11-01'));
      final [call] = await calls(journey);
      expect((call.kind, call.toggle, call.defaultAlighted), (BoundaryKind.cut, false, true));
    });

    test('N1: 앞날의 사슬로 과거에 이음매를 소급하지 않는다(的場町 2016, 宮古·熊西 1987)', () {
      final nodes2016 = {for (final seam in debugJourneySeams(network, DateSpan.parse('2016-06-01'))) seam.node};
      final nodes1987 = {for (final seam in debugJourneySeams(network, DateSpan.parse('1987-06-01'))) seam.node};
      expect(nodes2016, isNot(contains('n_matobacho')));
      expect(nodes1987, {'n_tsukuda_dosan'});
    });

    test('2015-XX-XX 長野→新潟: 이관일에 걸친 범위는 이음매 없이 옛 信越本線 한 구간', () {
      final journey = find('n_nagano', 'n_niigata', '2015-XX-XX');
      expect(journey.seams, isEmpty);
      expect(journey.legs.map((leg) => leg.lineId), contains('l_shinetsu_main_line'));
    });

    test('郡山→新白河 오늘: 거리가 같으면 新幹線이 아닌 東北本線 (Q6)', () {
      expect(legs(find('n_koriyama_banetsu_west', 'n_shin_shirakawa', today)), [
        'l_tohoku_main_line:n_koriyama_banetsu_west>n_shin_shirakawa',
      ]);
    });

    test('厚狭→長門市: 날짜 모름은 운휴 중 美祢線을 지나고, 날짜가 있으면 우회 + 「美祢線 그날 운휴 · 우회 경로」', () {
      expect(legs(find('n_asa', 'n_nagatoshi', null)), ['l_mine_line:n_asa>n_nagatoshi']);
      final dated = find('n_asa', 'n_nagatoshi', today);
      expect(dated.detour, ['l_mine_line']);
      expect(dated.legs.map((leg) => leg.lineId), isNot(contains('l_mine_line')));
    });

    test('美祢→長門市 오늘: 길이 없고 까닭은 美祢線 그날 운휴', () {
      expect(plan('n_mine', 'n_nagatoshi', today), const JourneyMiss(from: JourneyMissReason.suspended, suspendedLines: ['l_mine_line']));
    });

    test('小湊鉄道: 2026년 9월 호우의 운휴는 上総牛久–高滝이 2026-11-21에 끝나고 高滝–上総中野는 이어진다', () {
      const line = 'l_kominato_railway_line';
      const stopped = JourneyMiss(from: JourneyMissReason.suspended, to: JourneyMissReason.suspended, suspendedLines: [line]);
      const beyond = ('n_takataki', 'n_kazusa_nakano_kominato');
      // 호우 전날: 전 구간이 다닌다
      expect(legs(find('n_goi_kominato', beyond.$2, '2026-09-20')), ['$line:n_goi_kominato>${beyond.$2}']);
      for (final day in const ['2026-09-21', '2026-11-20', '2026-11-21']) {
        expect(legs(find('n_goi_kominato', 'n_kazusa_ushiku', day)), ['$line:n_goi_kominato>n_kazusa_ushiku'], reason: day);
        expect(plan(beyond.$1, beyond.$2, day), isA<JourneyMiss>(), reason: day);
      }
      for (final day in const ['2026-09-21', '2026-11-20']) {
        expect(plan('n_goi_kominato', 'n_takataki', day), isA<JourneyMiss>(), reason: day);
      }
      expect(plan('n_kazusa_kubo', 'n_takataki', '2026-11-20'), stopped);
      // 재개한 날: 五井에서 高滝까지 한 구간이다
      final resumed = find('n_goi_kominato', 'n_takataki', '2026-11-21');
      expect(legs(resumed), ['$line:n_goi_kominato>n_takataki']);
      expect(resumed.edges.single.fold(0, (sum, edge) => sum + network.edges[edge]!.meters), 23800);
    });

    test('東幡豆→弥富口 날짜 모름: 두 역이 함께 선 마지막 날(①½)의 망이라 三河線 폐지 구간을 쓰지 않는다', () {
      final journey = find('n_higashi_hazu', 'n_yatomiguchi', null);
      expect(journey.day, DateSpan.parse('2006-12-15'));
      expect(journey.dated, isFalse);
      expect(journey.legs.map((leg) => leg.lineId), isNot(contains('l_mikawa_line')));
    });

    test('1948 원문: 기준일 망에서 찾고 날짜 모름이다', () {
      final journey = find('n_kokura', 'n_orio', '1948-05-01');
      expect(journey.day, DateSpan.parse(network.floorDate));
      expect(journey.dated, isFalse);
    });
  }, skip: skip);

  group('이름표 (§8.2)', () {
    Future<List<String>> lines(String from, String to, String date) async {
      final journey = find(from, to, date);
      final days = journeyNameDays(network, journey, createdAt: DateTime.utc(2026, 12, 21).millisecondsSinceEpoch);
      final labels = await reader.legLabels([
        for (final (i, leg) in journey.legs.indexed)
          () {
            final line = legLineOf(network, RouteResolver(network).record(leg.routeId, leg.from, leg.to, date: journey.day),
                leg.routeId, journey.day);
            return LegAsk(id: line.id, shown: line.shown, routeId: leg.routeId, from: leg.from, to: leg.to, day: days[i]);
          }(),
      ]);
      return [for (final label in labels) label.line ?? ''];
    }

    test('赤羽線 1970 = 山手線(노선 전체 소속), 只見線 1960·1965 = 会津線(구간 한정 소속 합집합), 浅草線 1970 = 都営地下鉄1号線', () async {
      expect(await lines('n_akabane', 'n_ikebukuro', '1970-06-01'), ['山手線']);
      expect(await lines('n_aizu_wakamatsu', 'n_aizu_bange', '1960-06-01'), ['会津線']);
      expect(await lines('n_aizu_wakamatsu', 'n_aizu_miyashita', '1960-06-01'), ['会津線']);
      expect(await lines('n_aizu_wakamatsu', 'n_tadami', '1965-06-01'), ['会津線']);
      expect(await lines('n_oshiage_toei', 'n_sengakuji_toei', '1970-06-01'), ['都営地下鉄1号線']);
    });

    test('이름을 고르는 날은 저장 뒤 목록과 같다: 날짜 모름 폐선 구간은 마지막 영업 날(effective_hi)', () {
      final journey = find('n_rikubetsu', 'n_oketo', null);
      expect(journey.dated, isFalse);
      expect(journeyNameDays(network, journey, createdAt: DateTime.utc(2026, 12, 21).millisecondsSinceEpoch), ['2006-04-20']);
    });

    test('해석 캐시의 화면 노선: 구간 한정 소속 기간만 적히고 저장 ID는 그대로다', () {
      Ride ride(String? date) => Ride.draft(legs: const [
            RideLeg(
              seq: 0,
              lineId: LineId('l_tadami_line'),
              routeId: RouteId('r_tadami_line'),
              fromNode: NodeId('n_aizu_wakamatsu'),
              toNode: NodeId('n_aizu_bange'),
              lineLabel: '',
              fromLabel: '',
              toLabel: '',
            ),
          ], dateInput: date);
      final then = RideInterpreter(network).ride(ride('1960-06-01')).legs.single;
      expect((then.lineId.value, then.shownLineId?.value), ('l_tadami_line', 'l_aizu_line'));
      expect(RideInterpreter(network).ride(ride(today)).legs.single.shownLineId, isNull);
      expect(RideInterpreter(network).ride(ride(null)).legs.single.shownLineId, isNull);
    });
  }, skip: skip);

  group('역의 노선 (§8.3)', () {
    List<String> kinds(String node, String date) => [
          for (final line in stationLinesOn(network, node, DateSpan.parse(date))) '${line.lineId}:${line.kind.name}${line.offSeason ? '/off' : ''}',
        ];

    test('木古内 2027: 新幹線·道南いさりび는 서고, 江差·松前·海峡은 폐선', () {
      expect(kinds('n_kikonai', '2027-02-04'), [
        'l_hokkaido_shinkansen:stops',
        'l_donan_isaribi_railway_line:stops',
        'l_esashi_line:closed',
        'l_matsumae_line:closed',
        'l_kaikyo_line:closed',
      ]);
    });

    test('小倉 묶음은 모노레일 노드까지 모은다, 美祢 오늘은 운휴, 黒部峡谷 1월은 비시즌', () {
      expect(kinds('n_kokura', today), contains('l_kokura_line:stops'));
      expect(kinds('n_mine', today), ['l_mine_line:suspended']);
      expect(kinds('n_unazuki', '2027-01-15').single, endsWith(':suspended/off'));
    });
  }, skip: skip);
}
