import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

/// 같은 노선 이어 그리기(DESIGN §8.3)를 실제 빌드 DB로 검사한다. 구현은 core의 line_stitch.dart 하나다.
void main() {
  final master = File('../../build/master.sqlite');
  final namesDb = File('../../build/names.sqlite');
  late UserDb db;
  late Network network;
  late PackReader reader;
  const today = '2026-11-22';

  setUpAll(() async {
    db = UserDb(openDirect(File(':memory:')));
    await db.customStatement("ATTACH 'file:${master.absolute.path}?mode=ro&immutable=1' AS master");
    await db.customStatement("ATTACH 'file:${namesDb.absolute.path}?mode=ro&immutable=1' AS names");
    network = Network(await NetworkReader(db).read());
    reader = PackReader(db);
  });
  tearDownAll(() => db.close());

  Future<StitchedLine> stitch(String lineId, String? day) async {
    final date = day == null ? null : DateSpan.parse(day);
    final rules = DisplayRules(network, today: today);
    const options = DisplayOptions();
    final builder = SelectorBuilder(network);
    final cache = <(String, String?), RouteRows>{};
    final routes = LineStitcher.routesFor(network, lineId);
    for (final r in routes) {
      for (final d in {day, today, null}) {
        final ds = d == null ? null : DateSpan.parse(d);
        final rows = builder.fillHanded(r, builder.build(r, ds, links: await reader.routeLinks(r)), ds,
            links: {for (final o in builder.handRoutes(r)) o: await reader.routeLinks(o)});
        final visible = rules.visible(rows, options);
        cache[(r, d)] = RouteRows(
          routeId: r,
          rows: visible,
          openGaps: builder.openBetween(r, visible, ds),
          sectionGaps: builder.openBetween(r, visible, DateSpan.parse(today), offSeasonOpen: true),
          sectionEnds: builder.sectionEnds(r, visible, DateSpan.parse(today), date: ds),
        );
      }
    }
    final s = LineStitcher(network, today: DateSpan.parse(today), screen: (r, d) => cache[(r, d?.lo)]);
    return s.stitch(lineId, network.routesOfLineMainFirst(lineId).first, date);
  }

  double? km(StitchedLine s, String node) => s.main.rows.firstWhere((r) => r.node == node).kmCum;
  bool has(StitchedLine s, String node) => s.main.rows.any((r) => r.node == node);

  test('갈아 끼운 선형 fold의 기간은 그 선형 칸이 모두 생긴 해다 (운휴 뒤 새 선형 개업 포함)', () async {
    String per(StitchedLine s, String node) => s.folds.firstWhere((f) => f.rows.rows.any((r) => r.node == node)).period;
    // 옛 선형이 2011년에 끊기고 새 선형이 2016·2015년에 열렸다. 끊긴 해가 아니라 연 해다
    expect(per(await stitch('l_joban_line', '2011-03-01'), 'n_sakamoto_joban'), '2016~');
    expect(per(await stitch('l_senseki_line', '2011-03-01'), 'n_nobiru'), '2015~');
    // 옛 선형과 같은 날 갈아 끼웠다(黄金–崎守–陣屋町–本輪西). 그 뒤에는 이 선형이 본선이다
    expect(per(await stitch('l_muroran_main_line', '1968-09-18'), 'n_sakimori'), '1968~');
    final y1975 = await stitch('l_muroran_main_line', '1975-01-01');
    expect(y1975.main.rows.map((r) => r.node), containsAllInOrder(['n_kogane', 'n_sakimori', 'n_moto_wanishi']));
    // 운휴했다 다시 연 선형은 처음 생긴 해(1928)가 아니라 다시 노선의 길이 된 해다
    expect(per(await stitch('l_kyoto_line', '1965-08-22'), 'n_kintetsu_tambabashi'), '1968~');
  });

  test('그날 이 노선에 구간만 속한 다른 노선 선로는 그 구간만 이 줄에 잇고, 날짜 모름에는 잇지 않는다', () async {
    List<String> nodes(StitchedLine s) => [for (final r in s.main.rows) r.node];
    Set<String?> nexts(StitchedLine s, String node) => {for (final l in s.main.rows.firstWhere((r) => r.node == node).links) l.nextStop};
    // 河東線 2002년 전: 屋代線 + 長野線 須坂–信州中野 + 木島 쪽. 長野線의 두 밖 방면은 분기로 남는다
    final kato = await stitch('l_kato_line', '1990-06-01');
    expect(nodes(kato), containsAllInOrder(['n_yashiro_nagano', 'n_suzaka', 'n_obuse', 'n_shinshunakano', 'n_kijima']));
    expect(nodes(kato), isNot(contains('n_gondo')));
    // 그날의 営業キロ로 24.4 + 26.0
    expect(km(kato, 'n_kijima'), 50.4);
    expect(nexts(kato, 'n_suzaka'), contains('n_hino_nagano'));
    expect(nexts(kato, 'n_shinshunakano'), contains('n_nakanomatsukawa'));
    expect(kato.origin.values.map((o) => o.routeId), contains('r_nagano_line_nagano'));
    expect(nodes(await stitch('l_kato_line', null)), isNot(contains('n_obuse')));
    expect(nodes(await stitch('l_kato_line', '2002-10-01')), isNot(contains('n_obuse')));
    // 西成線(桜島線) 1955: 그날의 기점 大阪부터 잰다
    final sakurajima = await stitch('l_sakurajima_line', '1955-06-01');
    expect(km(sakurajima, 'n_osaka'), 0);
    // 西九条는 1965년까지 옛 거리(福島 1.1, 野田 2.6)다
    expect(km(sakurajima, 'n_nishikujo'), 3.7);
    // 줄 중간에 닿는 계통은 이어지는 쪽만 잇는다(会津線 西若松: 会津若松 쪽, 会津本郷는 분기)
    final aizu = await stitch('l_aizu_line', '1955-06-01');
    expect(nodes(aizu).first, 'n_aizu_wakamatsu');
    expect(nodes(aizu), isNot(contains('n_aizu_hongo')));
    expect(nexts(aizu, 'n_nishi_wakamatsu'), contains('n_aizu_hongo'));
    // 되돌아 나가는 이음(唐津)이라도 줄 끝에서 하나뿐인 조각이면 잇는다
    final chikuhi = await stitch('l_chikuhi_line', '1986-06-01');
    expect(nodes(chikuhi), containsAllInOrder(['n_karatsu', 'n_onizuka', 'n_yamamoto', 'n_imari']));
    // 함께 다니는 자기 본선이 있으면(나란한 선로, 진짜 지선) 바뀌지 않는다
    final yurakucho = await stitch('l_yurakucho_line', '2000-06-01');
    expect(nodes(yurakucho).where((n) => n == 'n_ikebukuro_tokyo_metro').length, 1);
    expect(nexts(yurakucho, 'n_kotake_mukaihara_tokyo_metro'), contains('n_ikebukuro_tokyo_metro'));
    // 한 노선의 구간 소속은 같은 계통에서 이어진 한 토막이다
    for (final m in network.data.members.where((m) => m.fromNode != null)) {
      expect(LineStitcher.routesFor(network, m.memberOf), anyElement(predicate((String r) => network.routes[r]!.lineId == m.lineId)), reason: '${m.memberOf} ${m.lineId}');
    }
  });

  test('지금 km가 추정인 옛 자리도 그날의 공식 기간 km가 있으면 추정이 아니다 (奥羽本線 1989)', () async {
    final rows = {for (final r in (await stitch('l_ou_main_line', '1989-06-01')).main.rows) r.node: r};
    for (final (node, km) in const [('n_akaiwa_old', 14.8), ('n_itaya_old', 22.0), ('n_toge_old', 26.1)]) {
      expect((rows[node]!.kmCum, rows[node]!.kmEstimated), (km, false), reason: node);
    }
  });

  test('鹿児島本線 枝光–八幡: 그날 없던 새 선형의 역은 열리지 않고 접힌 줄이며, 옛 선형의 거리로 잰다', () async {
    for (final day in const ['1950-06-01', '1970-06-01', '1998-06-01']) {
      final s = await stitch('l_kagoshima_main_line', day);
      expect(has(s, 'n_space_world'), isFalse, reason: day);
      expect(s.folds.where((f) => f.period == '1999~').expand((f) => [for (final r in f.rows.rows) r.node]), ['n_space_world'], reason: day);
      expect(km(s, 'n_yahata')! - km(s, 'n_edamitsu')!, closeTo(3.2, 0.05), reason: day);
    }
    expect(has(await stitch('l_kagoshima_main_line', '1950-06-01'), 'n_yahata_kagoshima_main'), isTrue);
    expect(has(await stitch('l_kagoshima_main_line', '2000-06-01'), 'n_space_world'), isTrue);
  });

  test('어느 날에도 그날 정차 기간이 없는 역을 열린 역으로 그리지 않는다', () async {
    final stops = <String, List<NetPeriod>>{};
    for (final stop in network.data.stops) {
      (stops[stop.node] ??= []).addAll([if (stop.isStop) stop.period, for (final s in stop.selectSpans) s.period]);
    }
    final wrong = <String>[];
    for (final line in {for (final r in network.routes.values) r.lineId}) {
      for (final day in const ['1955-06-01', '1970-06-01', '1985-06-01', '2005-06-01']) {
        for (final row in (await stitch(line, day)).main.rows) {
          if (row.state != StopState.open) continue;
          final span = DateSpan.parse(day);
          if (!(stops[row.node] ?? const []).any((p) => stateOfPeriod(span, p) != PeriodState.before && stateOfPeriod(span, p) != PeriodState.after)) wrong.add('$line $day ${row.node}');
        }
      }
    }
    expect(wrong, isEmpty);
  }, timeout: const Timeout(Duration(minutes: 10)));

  test('같은 역을 두 번 지나는 계통의 줄 km는 계통의 누적 km와 같다', () async {
    var checked = 0;
    for (final route in network.routes.values.where((r) => r.role == 'main')) {
      final stops = network.stops(route.id);
      if ({for (final s in stops) s.node}.length == stops.length) continue;
      final rows = (await stitch(route.lineId, null)).main.rows;
      for (final node in {for (final s in stops) s.node}) {
        expect([for (final r in rows) if (r.node == node) r.kmCum], [for (final s in stops) if (s.node == node) s.kmCum], reason: '${route.id} $node');
      }
      checked++;
    }
    expect(checked, greaterThan(4));
  });

  test('접힌 줄은 화면 순서이고 km는 붙는 역에서 잰다. 줄 km 원점은 그날 다니는 계통의 맨 위 기점이다', () async {
    // 그날의 길을 본선에 잇고 위로 접은 본선 구간(総武本線 1965 東京–錦糸町, 瀬戸線 1965 栄町·東大手)
    final sobu = await stitch('l_sobu_main_line', '1965-06-01');
    final up = sobu.folds.firstWhere((f) => f.rows.rows.any((r) => r.node == 'n_bakurocho'));
    expect(up.rows.rows.firstWhere((r) => r.node == 'n_bakurocho').kmCum, 1.8);
    final seto = await stitch('l_seto_line', '1965-06-01');
    final sf = seto.folds.firstWhere((f) => f.rows.rows.any((r) => r.node == 'n_higashiote'));
    expect(sf.rows.rows.map((r) => r.node), ['n_sakaemachi_meitetsu', 'n_higashiote']);
    expect(sf.rows.rows.last.kmCum, 2.1);
    // 줄 머리의 다른 계통 조각(尼崎港線, 塚口에서 잰 km)이 원점을 밀지 않는다
    expect(km(await stitch('l_fukuchiyama_line', '1965-06-01'), 'n_amagasaki'), 0.0);
  });

  test('室蘭本線: 志文–岩見沢 옛 선로는 칩 없이 그날의 길과 km만', () async {
    final y1965 = await stitch('l_muroran_main_line', '1965-06-01');
    expect(km(y1965, 'n_iwamizawa'), 209.3);
    // 추정 km 역(崎守町) 뒤의 옛 선형 역과 그 너머도 확실한 역에서 잴 수 있으면 「?」가 아니다
    expect(y1965.main.rows.firstWhere((r) => r.node == 'n_jinyamachi').kmEstimated, isFalse);
    expect(y1965.main.rows.firstWhere((r) => r.node == 'n_moto_wanishi').kmEstimated, isFalse);
    expect(y1965.main.rows.firstWhere((r) => r.node == 'n_iwamizawa').kmEstimated, isFalse);
    expect(y1965.used, contains('r_muroran_main_line_shibun_iwamizawa'));
    final now = await stitch('l_muroran_main_line', today);
    expect(km(now, 'n_iwamizawa'), 211.0);
    expect(now.used, contains('r_muroran_main_line_shibun_iwamizawa'));
    expect(now.folds.where((f) => f.single).map((f) => f.rows.rows.single.node), contains('n_toyoizumi'));
    // 추정 km 역(崎守町) 뒤라도 확실한 역에서 바로 잴 수 있으면 「?」가 번지지 않는다
    final sakimori = now.folds.firstWhere((f) => f.rows.rows.any((r) => r.node == 'n_jinyamachi'));
    final jinya = sakimori.rows.rows.firstWhere((r) => r.node == 'n_jinyamachi');
    expect(jinya.kmCum, 69.7);
    expect(jinya.kmEstimated, isFalse);
  });

  test('北陸本線 1955: 柳ヶ瀬 경유가 본선, 그날 영업거리', () async {
    final s = await stitch('l_hokuriku_main_line', '1955-06-01');
    expect(has(s, 'n_yanagase'), isTrue);
    expect(km(s, 'n_tsuruga'), 48.5);
    expect(km(s, 'n_imajo'), 74.9);
    final s60 = await stitch('l_hokuriku_main_line', '1960-06-01');
    expect(has(s60, 'n_yanagase'), isFalse);
    // 1957~69년의 営業キロ로 敦賀 45.8 + 26.4
    expect(km(s60, 'n_imajo'), 72.2);
  });

  test('鹿児島本線 오늘: 이관 띠 너머 川内~鹿児島까지 한 줄, 구간 기점부터', () async {
    final s = await stitch('l_kagoshima_main_line', today);
    expect(km(s, 'n_yatsushiro'), 232.3);
    expect(km(s, 'n_sendai_hisatsu_orange'), 0.0);
    expect(km(s, 'n_kagoshima'), 49.3);
  });

  test('筑肥線 1955 한 줄, 오늘은 두 구간', () async {
    final y = await stitch('l_chikuhi_line', '1955-06-01');
    expect(km(y, 'n_hakata_old'), 0.0);
    expect(km(y, 'n_imari'), 86.0);
    final now = await stitch('l_chikuhi_line', today);
    expect(km(now, 'n_meinohama'), 0.0);
    expect(km(now, 'n_karatsu'), 42.6);
    expect(now.used, isNot(contains('r_chikuhi_line_yamamoto_imari')));
  });

  test('西鉄循環線: 고리를 닫고, 날짜 모름에서 폐지 구간의 접힌 줄은 흐리게 그리되 역은 폐지된 본선 역처럼 고를 수 있다', () async {
    final y = await stitch('l_loop_line_nishitetsu', '1955-06-01');
    expect(y.main.rows.first.node, 'n_chidoribashi_kaizuka');
    expect(y.main.rows.last.node, 'n_chidoribashi_kaizuka');
    expect(y.main.rows.last.kmCum, 7.0);
    final u = await stitch('l_loop_line_nishitetsu', null);
    expect(u.folds, isNotEmpty);
    expect(u.folds.every((f) => f.dead), isTrue);
    final closedMain = u.main.rows.firstWhere((r) => r.node == 'n_gionmachi').selectable;
    expect(u.folds.expand((f) => f.rows.rows).every((r) => r.selectable == closedMain), isTrue);
  });

  test('中央本線 1955: 辰野 경유가 그날의 본선 (날짜별)', () async {
    final y = await stitch('l_chuo_main_line', '1955-06-01');
    expect(has(y, 'n_tatsuno_chuo_main'), isTrue);
    expect(has(y, 'n_midoriko'), isFalse);
    final now = await stitch('l_chuo_main_line', today);
    expect(has(now, 'n_midoriko'), isTrue);
    expect(has(now, 'n_tatsuno_chuo_main'), isFalse);
  });

  test('끊긴 자리 잇기: 같은 노선 계통의 그날 열린 칸이 끊김 양쪽 역을 이으면 그 길이 그날의 줄이다 (10회차 W6-D)', () async {
    List<String> nodes(StitchedLine s) => [for (final r in s.main.rows) r.node];
    // 줄 가운데(줄 끝이면 그 끝 역까지)에 그날 탈 수 없는 칸이 있고, 그 위·아래에 탈 수 있는 칸이 남았는가
    bool broken(StitchedLine s) {
      final g = s.main.openGaps;
      for (var k = 0; k < g.length; k++) {
        if (!g[k] && g.take(k).any((x) => x) && g.skip(k + 1).any((x) => x)) return true;
      }
      return false;
    }

    StitchFold foldOf(StitchedLine s, String node) => s.folds.firstWhere((f) => f.rows.rows.any((r) => r.node == node));
    // 사이 역이 그날 개업 전이어도 옛 선형 칸이 열렸으면 옛 선형이 그날의 길이고, 새 선형은 접힌 줄(그 칸이 열린 해)이다
    final hakubi = await stitch('l_hakubi_line', '1955-07-01');
    expect(broken(hakubi), isFalse);
    expect(nodes(hakubi), containsAllInOrder(['n_gokei', 'n_hiwa_hakubi', 'n_minagi']));
    expect(foldOf(hakubi, 'n_hiwa').period, '1970~');
    // 옛·새 선형이 함께 지나는 노드(陣屋町) 다음 칸은 이은 옛 선형의 칸이다
    expect(broken(await stitch('l_muroran_main_line', '1960-07-01')), isFalse);
    // 연결 줄이 없는 옛 선형(갈림 노드가 정차가 아님)도 칸으로 잇는다
    final osaka = await stitch('l_osaka_line', '1960-07-01');
    expect(broken(osaka), isFalse);
    expect(nodes(osaka), containsAllInOrder(['n_aoyamacho', 'n_nishi_aoyama_osaka', 'n_higashi_aoyama_osaka']));
    // 두 계통을 거치는 옛 선형(岩切–利府–品井沼). 막다른 쪽의 그날 열린 역(陸前山王)은 접힌 줄에서도 고를 수 있다
    final tohoku = await stitch('l_tohoku_main_line', '1955-07-01');
    expect(broken(tohoku), isFalse);
    expect(nodes(tohoku), containsAllInOrder(['n_iwakiri', 'n_rifu', 'n_matsushima_tohoku_main', 'n_shinainuma']));
    final sanno = foldOf(tohoku, 'n_rikuzen_sanno');
    expect(sanno.period, '1956~');
    expect(sanno.rows.rows.firstWhere((r) => r.node == 'n_rikuzen_sanno').selectable, isTrue);
    expect(sanno.rows.rows.firstWhere((r) => r.node == 'n_shiogama').selectable, isFalse);
    // 가운데가 폐지된 뒤의 대체 경로. 폐지 칸뿐인 접힌 줄은 끊긴 해다
    final chikabumi = await stitch('l_chikabumi_line', '1952-07-01');
    expect(broken(chikabumi), isFalse);
    expect(nodes(chikabumi), containsAllInOrder(['n_hokkaidojinjamae', 'n_shieikyujomae', 'n_keibajokitaguchimae']));
    expect(foldOf(chikabumi, 'n_shunkodaimae').period, '~1950');
    // 옛 선형이 본선의 그날 숨은 노드(江戸橋)에서 갈라진다
    final nagoya = await stitch('l_nagoya_line', '1952-07-01');
    expect(broken(nagoya), isFalse);
    expect(nodes(nagoya), containsAllInOrder(['n_edobashi_old', 'n_takadahonzan_old', 'n_shiratsuka']));
    // 이관 전 날짜: 앞 노선(国鉄会津線)의 옛 선형으로 잇는다. 그 역 행은 그날의 노선 계통이다
    final aizu = await stitch('l_aizu_line_aizu', '1960-07-01');
    expect(broken(aizu), isFalse);
    expect(aizu.main.rows.where((r) => r.node == 'n_kuwabara').map((r) => aizu.origin[r.seq]!.routeId), ['r_aizu_line_ashinomaki_onsen_yunokami_onsen']);
    // 줄 끝까지 이어진 끊김도 그 끝 역까지 잇는다(青い森鉄道 野内–青森 = 東北本線 옛 선형)
    final aoimori = await stitch('l_aoimori_railway_line', '1960-07-01');
    expect(aoimori.main.openGaps.every((g) => g), isTrue);
    expect(nodes(aoimori).last, 'n_aomori');
    // 같은 노선 계통이 잇지 못하는 끊김은 실제 끊김이라 그대로다(재해 운휴, 다른 노선 구간 경유)
    expect(broken(await stitch('l_abukuma_express_line', '2011-04-20')), isTrue);
    expect(broken(await stitch('l_meijo_line', '2001-07-01')), isTrue);
  });

  group('운휴 중인 옛 선형과 아직 열지 않은 새 선형이 겹치는 날 (10-2회차 D3)', () {
    List<String> nodes(StitchedLine s) => [for (final r in s.main.rows) r.node];
    SelectorRow row(StitchedLine s, String node) => s.main.rows.firstWhere((r) => r.node == node);
    StitchFold foldOf(StitchedLine s, String node) => s.folds.firstWhere((f) => f.rows.rows.any((r) => r.node == node));

    test('常磐線 2011-03-12: 우회 선형. 줄기는 운휴 중인 옛 선형이고 새 선형은 접힌 줄이다', () async {
      final s = await stitch('l_joban_line', '2011-03-12');
      expect(nodes(s), containsAllInOrder(['n_komagamine', 'n_shinchi_old', 'n_sakamoto_joban_old', 'n_yamashita_old', 'n_hamayoshida']));
      expect(nodes(s), isNot(contains('n_shinchi')));
      for (final node in ['n_shinchi_old', 'n_sakamoto_joban_old', 'n_yamashita_old', 'n_hamayoshida']) {
        // 운휴 역은 폐역으로 내리지 않는다
        expect(row(s, node).state, StopState.suspended, reason: node);
      }
      final fold = foldOf(s, 'n_shinchi');
      expect(fold.rows.rows.map((r) => r.node), ['n_shinchi', 'n_sakamoto_joban', 'n_yamashita']);
      expect(fold.rows.rows.every((r) => r.state == StopState.beforeOpen), isTrue);
      expect(fold.period, '2016~');
      // 옛 선형 거리로 잰다(새 선형 浜吉田 330.2가 아니다)
      expect(row(s, 'n_hamayoshida').kmCum, 329.6);
      // 새 선형이 열린 날은 그대로 새 선형이 줄기다
      final opened = await stitch('l_joban_line', '2016-12-10');
      expect(nodes(opened), containsAllInOrder(['n_komagamine', 'n_shinchi', 'n_yamashita', 'n_hamayoshida']));
      expect(foldOf(opened, 'n_shinchi_old').period, '~2016');
    });

    test('石巻線 2011-03-12·京急空港線 1992: 끝 역을 옮긴 선형도 줄기는 운휴 중인 옛 끝 역이다', () async {
      final ishinomaki = await stitch('l_ishinomaki_line', '2011-03-12');
      expect(nodes(ishinomaki).last, 'n_onagawa_old');
      expect(nodes(ishinomaki), isNot(contains('n_onagawa')));
      expect(ishinomaki.main.rows.last.state, StopState.suspended);
      expect(foldOf(ishinomaki, 'n_onagawa').period, '2015~');
      final airport = await stitch('l_keikyu_airport_line', '1992-01-01');
      expect(nodes(airport), containsAllInOrder(['n_anamori_inari', 'n_haneda_airport_keikyu_old']));
      expect(nodes(airport).last, 'n_haneda_airport_keikyu_old');
      expect(airport.main.rows.last.state, StopState.suspended);
      final fold = foldOf(airport, 'n_tenkubashi_keikyu');
      expect(fold.rows.rows.map((r) => r.node), ['n_tenkubashi_keikyu', 'n_haneda_airport_terminal_3_keikyu', 'n_haneda_airport_terminal_12']);
      expect(fold.period, '1993~');
    });

    test('1950년 뒤 7노선: 운휴 기간에는 옛 선형 계통이 줄기에 있고 운휴 역은 접힌 줄로 가지 않는다', () async {
      const cases = [
        ('l_joban_line', '2013-06-01', 'r_joban_line_komagamine_hamayoshida'),
        ('l_senseki_line', '2011-03-12', 'r_senseki_line_rikuzen_otsuka_rikuzen_ono'),
        ('l_ishinomaki_line', '2013-06-01', 'r_ishinomaki_line_urashuku_onagawa_old'),
        ('l_keikyu_airport_line', '1992-06-01', 'r_keikyu_airport_line_anamori_inari_haneda_airport_keikyu_old'),
        ('l_kikuchi_line', '1986-07-01', 'r_kikuchi_line_kumamoto_kosen_mae_miyoshi'),
        ('l_uchiko_line', '1986-01-01', 'r_uchiko_line_kitayama_uchiko_uchiko_uchiko'),
        // 옛 선형에 사이 역이 없다: 五知까지 옛 선형 거리로 잰다
        ('l_shima_line', '1969-12-10', 'r_shima_line_shiraki_gochi'),
      ];
      for (final (line, day, old) in cases) {
        final s = await stitch(line, day);
        final onTrunk = [for (final r in s.main.rows) if (s.origin[r.seq]?.routeId == old) r];
        expect(onTrunk, isNotEmpty, reason: '$line $day');
        expect(onTrunk.any((r) => r.state == StopState.suspended), isTrue, reason: '$line $day');
        // 옛 선형의 역은 하나도 접힌 줄로 가지 않는다
        final oldStops = {for (final st in network.stops(old)) st.node};
        expect([for (final f in s.folds) for (final r in f.rows.rows) if (oldStops.contains(r.node)) r.node], isEmpty, reason: '$line $day');
      }
      // 志摩線 白木–五知 옛 선형 3.6 km (새 선형 3.1 km)
      final shima = await stitch('l_shima_line', '1969-12-10');
      expect(row(shima, 'n_gochi').kmCum! - row(shima, 'n_shiraki').kmCum!, closeTo(3.6, 1e-9));
    });
  });

  test('足尾線: 옛 선형(神戸–沢入, 계통 km 0.0–7.0)을 이어도 줄 km는 桐生 0.0부터 間藤 44.1까지다 (10-2회차 D3)', () async {
    for (final day in ['1950-06-01', '1965-06-01', '1970-06-01']) {
      final s = await stitch('l_ashio_line', day);
      expect(km(s, 'n_kiryu'), 0.0, reason: day);
      expect(km(s, 'n_godo_watarase_keikoku'), 26.4, reason: day);
      expect(km(s, 'n_kusaki'), 30.3, reason: day);
      expect(s.origin[s.main.rows.firstWhere((r) => r.node == 'n_kusaki').seq]?.routeId, 'r_ashio_line_godo_ashio_sori', reason: day);
      expect(km(s, 'n_sori'), 33.4, reason: day);
      expect(km(s, 'n_mato'), 44.1, reason: day);
    }
    for (final day in [null, '1975-06-01', today]) {
      final s = await stitch('l_ashio_line', day);
      expect(has(s, 'n_kusaki'), isFalse, reason: '$day');
      expect(km(s, 'n_sori'), 33.4, reason: '$day');
      expect(km(s, 'n_mato'), 44.1, reason: '$day');
      expect(s.folds.single.rows.rows.single.kmCum, 30.3, reason: '$day');
    }
  });

  test('桟橋線 날짜 모름 km 원점은 이 노선 계통이다. 줄 머리의 駅前線 高知駅前를 0으로 잡지 않는다 (10-2회차 D2)', () async {
    Map<String, double?> kms(StitchedLine s, String line) => {
          for (final r in s.main.rows)
            if (network.routes[s.origin[r.seq]?.routeId]?.lineId == line) r.node: r.kmCum,
        };
    // 날짜 모름: はりまや橋 0.0 – 桟橋通五丁目 2.4. 駅前線 조각은 기점 너머라 음수다(高知駅前 3.2에서 끝나던 밀림이 없다)
    final undated = await stitch('l_sambashi_line', null);
    final own = kms(undated, 'l_sambashi_line');
    expect(own['n_harimayabashi'], 0.0);
    expect(own['n_sambashi_dori_5_chome'], 2.4);
    expect(kms(undated, 'l_ekimae_line').values, everyElement(lessThan(0)));
    // 1980: 그날 駅前線 구간이 이 노선에 속해 高知駅前가 그날의 기점이다(그날의 영업거리)
    final y1980 = await stitch('l_sambashi_line', '1980-01-01');
    expect(km(y1980, 'n_kochi_ekimae'), 0.0);
    expect(km(y1980, 'n_harimayabashi'), 0.8);
    expect(km(y1980, 'n_sambashi_dori_5_chome'), 3.2);
  });
}
