import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'support.dart';

/// 실제 판으로 본 1.1.0 후보 표시 고정 사례: 新幹線 승격, 조합 경로 검증, 경로 그림, 구간 표시(DESIGN §6.1).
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

  JourneyChoices find(String from, String to) => planJourneyChoices(network, from, to, date: day, today: today);
  List<String> lines(Journey journey) => [for (final leg in journey.legs) leg.lineId];
  int shinkansenMeters(Journey journey) => [
        for (final (i, leg) in journey.legs.indexed)
          if (network.data.shinkansenLines.contains(leg.lineId))
            for (final edge in journey.edges[i]) network.edges[edge]!.meters,
      ].fold(0, (sum, m) => sum + m);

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

  // 넓은 계통 표식(service_mark.wide)은 데이터 판이 채우므로 여기서는 가짜 행으로 둔다
  final wide = RouteMarks(services: const [
    RouteMark(owner: 's_joban', wide: true),
  ]);

  group('新幹線이 1번이 되는 때', () {
    test('東京→博多: 1번이 新幹線 줄기(東海道·山陽新幹線), 첫 후보는 2번', () {
      final found = find('n_tokyo', 'n_hakata');
      expect(found.promoted, isTrue);
      final preferred = found.preferred!;
      expect(shinkansenMeters(preferred) * 2, greaterThanOrEqualTo(preferred.meters));
      expect({...lines(preferred)}, containsAll(['l_tokaido_shinkansen', 'l_sanyo_shinkansen']));
      expect(found.all[1].slot, ChoiceSlot.first);
      final picked = planJourneyDefault(network, 'n_tokyo', 'n_hakata', date: day, today: today);
      expect(picked.promoted, isTrue);
      expect((picked.preferred as Journey).pathKey, preferred.pathKey, reason: '화면 isolate의 기본 후보 = 목록 1번');
    });

    test('끝을 재래선으로 가도, 新幹線이 짧거나 돌아가도 30분 이상 빠르면 新幹線 줄기가 1번', () {
      for (final (from, to, line) in [
        ('n_yokohama', 'n_fukushima_ou_main', 'l_tohoku_shinkansen'),
        ('n_nagoya', 'n_kanazawa', 'l_tokaido_shinkansen'),
        ('n_kyoto', 'n_gifu', 'l_tokaido_shinkansen'),
        // 新潟을 大宮으로 돌아가는 길: 거리는 첫 후보의 2배에 가깝다
        ('n_sendai_senseki', 'n_niigata', 'l_joetsu_shinkansen'),
      ]) {
        final found = find(from, to);
        expect(found.promoted, isTrue, reason: '$from→$to');
        expect(lines(found.preferred!), contains(line), reason: '$from→$to');
        expect(estimatedMinutes(network, found.first as Journey) - estimatedMinutes(network, found.preferred!), greaterThanOrEqualTo(30));
        final picked = planJourneyDefault(network, from, to, date: day, today: today);
        expect((picked.preferred as Journey).pathKey, found.preferred!.pathKey, reason: '화면 isolate의 기본 후보 = 목록 1번');
      }
    });

    test('新幹線 없이 갈 길이 없으면 견주지 않고 新幹線 길이 1번이다', () {
      // 白石蔵王는 新幹線만 선다. 信越本線은 松井田의 옛 자리와 새 자리를 잇달아 지난다
      final found = find('n_yokokawa', 'n_shiroishi_zao');
      expect(found.promoted, isFalse);
      expect(lines(found.preferred!), contains('l_tohoku_shinkansen'));
    });

    test('100 km 미만이어도 환승이 늘지 않고 30분 이상 빠르면 新幹線이 1번이다', () {
      for (final (from, to, line) in const [
        ('n_tokyo', 'n_odawara', 'l_tokaido_shinkansen'),
        ('n_hakata', 'n_kokura', 'l_sanyo_shinkansen'),
        ('n_fukushima_ou_main', 'n_sendai_senseki', 'l_tohoku_shinkansen'),
        ('n_kyoto', 'n_shin_osaka', 'l_tokaido_shinkansen'),
      ]) {
        final found = find(from, to);
        expect((found.first as Journey).meters, lessThan(preferMinMeters), reason: '$from→$to');
        expect(lines(found.preferred!), [line], reason: '$from→$to');
        expect(found.all[1].journey, found.first, reason: '재래선은 2번');
      }
    });

    test('두 新幹線이 한 줄로 이어지는 新大阪·博多·新青森은 환승이 아니다. 그 밖의 역은 없다', () {
      expect({for (final join in shinkansenJoinsOn(network, day)) join.node}, {'n_shin_osaka', 'n_hakata', 'n_shin_aomori'});
      // 大宮는 1982~1985년에 두 新幹線이 끝났지만 되돌아 나간다. 1995년 지진 때는 新大阪가 끊겼다
      expect({for (final join in shinkansenJoinsOn(network, DateSpan.parse('1983-06-01'))) join.node}, {'n_shin_osaka'});
      expect(shinkansenJoinsOn(network, DateSpan.parse('1995-02-01')), isEmpty);
      for (final (from, to) in const [
        ('n_tokyo', 'n_hakata'),
        ('n_hiroshima', 'n_kumamoto'),
        ('n_sendai_senseki', 'n_shin_hakodate_hokuto'),
      ]) {
        final top = find(from, to).preferred!;
        expect(lines(top).toSet(), hasLength(2), reason: '$from→$to');
        expect(rankingTransfers(network, top), 0, reason: '$from→$to');
      }
    });

    test('단축이 30분보다 짧으면 후보로만 남는다', () {
      final slight = planJourneyDefault(network, 'n_kyoto', 'n_wakayama', date: day, today: today);
      expect((slight.first as Journey).meters, greaterThanOrEqualTo(preferMinMeters));
      expect(shinkansenMeters(slight.trunk!), greaterThan(0));
      expect(estimatedMinutes(network, slight.first as Journey) - estimatedMinutes(network, slight.trunk!), inExclusiveRange(0, 30));
      expect(slight.promoted, isFalse);
    });

    test('가까워서 30분을 줄이지 못하는 東京→大宮, 新幹線이 필요 없는 新宿→東京은 재래선이 1번이다', () {
      for (final (from, to, line) in const [('n_tokyo', 'n_omiya', 'l_tohoku_main_line'), ('n_shinjuku', 'n_tokyo', 'l_chuo_main_line')]) {
        final found = find(from, to);
        expect(found.promoted, isFalse, reason: '$from→$to');
        expect(lines(found.preferred!), contains(line), reason: '$from→$to');
      }
      expect(find('n_tokyo', 'n_omiya').all.map((choice) => lines(choice.journey)), contains(equals(['l_tohoku_shinkansen'])));
      expect(planJourneyDefault(network, 'n_shinjuku', 'n_tokyo', date: day, today: today).trunk, isNull);
    });
  }, skip: skip);

  group('조합 경로·경로 그림', () {
    test('그림의 조합은 엔진이 검증하고, 통과하면 그 칸 열 그대로다. 노드 침범 없음', () {
      var combos = 0;
      var passed = 0;
      for (final (from, to) in [('n_yokohama', 'n_omiya'), ('n_shinjuku', 'n_tokyo'), ('n_tokyo', 'n_hakata'), ('n_shibuya', 'n_ueno')]) {
        final found = find(from, to);
        final journeys = [for (final choice in found.all) choice.journey];
        final first = found.first as Journey;
        final tree = buildRouteTree(network, journeys, from: from, to: to, day: first.day);
        expect(tree.intrusions, isEmpty, reason: '$from→$to');
        expect(tree.paths.length, journeys.length);
        for (var c = 0; c < journeys.length; c++) {
          // 후보 자신의 칸 열은 늘 검증을 통과한다
          final again = planJourneyCombo(network, from, to, journeySteps(journeys[c]), first: first, date: day);
          expect(again?.pathKey, journeys[c].pathKey, reason: '$from→$to 후보 ${c + 1}');
          for (final branch in tree.branches) {
            final tap = tree.tap(c, branch.id);
            if (tap is! RouteTapCombo) continue;
            combos++;
            expect(tap.branches, contains(branch.id));
            expect(tree.paths[tap.fallback], contains(branch.id));
            final made = planJourneyCombo(network, from, to, tap.steps, first: first, date: day);
            if (made == null) continue;
            passed++;
            expect(journeySteps(made), tap.steps);
          }
        }
      }
      expect(combos, greaterThan(0));
      expect(passed, greaterThan(0));
    });

    test('진한 막대는 고른 경로와 정확히 같다: 한 역은 한 노드, 막대는 그 노드에서 시작해 끝나고, 남의 노드를 지나지 않는다', () {
      // 고리(新静岡→新大阪: 草薙로 나가 東海道本線으로 静岡에 돌아온다), 피할 수 없는 교차(大宮→名古屋·赤羽→水戸), 걸어서 갈아타는 역이 든 그림(赤羽→水戸)
      // 赤羽→水戸: 水戸線 열차가 水戸까지 이어 다녀 新幹線으로 小山에 가는 후보가 든다. 日暮里→小山과 南浦和→新松戸는 위에서 아래로 그리면 한 번 만난다
      const trips = {
        ('n_yokohama', 'n_omiya'): 0,
        ('n_shinjuku', 'n_tokyo'): 0,
        ('n_ueno', 'n_chiba'): 0,
        ('n_omiya', 'n_chiba'): 0,
        ('n_akabane', 'n_funabashi'): 0,
        ('n_tokyo', 'n_hakata'): 0,
        ('n_akabane', 'n_mito'): 1,
        ('n_omiya', 'n_nagoya'): 1,
        ('n_mikekado', 'n_ino_onoda'): 0,
        ('n_shin_shizuoka', 'n_shin_osaka'): 0,
      };
      var loops = 0;
      for (final MapEntry(key: (from, to), value: crossed) in trips.entries) {
        final found = find(from, to);
        final journeys = [for (final choice in found.all) choice.journey];
        final tree = buildRouteTree(network, journeys, from: from, to: to, day: (found.first as Journey).day);
        final nodes = [for (final band in tree.bands) ...band];
        expect(nodes.map((j) => j.group).toSet().length, nodes.length, reason: '$from→$to 같은 역이 두 노드');
        expect(tree.intrusions, isEmpty, reason: '$from→$to');
        expect(tree.crossings.length, crossed, reason: '$from→$to');
        RouteJunction at(int band, int id) => tree.bands[band].singleWhere((j) => j.uppers.contains(id) || j.lowers.contains(id));
        for (final (c, path) in tree.paths.indexed) {
          final branches = [for (final id in path) tree.branches[id]];
          loops += branches.where((b) => b.loop).length;
          // 막대들의 칸을 이으면 고른 경로의 칸 열이다(모자라지도 남지도 않음)
          expect([for (final b in branches) for (final step in b.steps) step.edge], [for (final step in journeySteps(journeys[c])) step.edge], reason: '$from→$to 후보 ${c + 1}');
          var here = tree.bands.first.single;
          for (final b in branches) {
            expect(at(b.up ? b.bottom : b.top, b.id), same(here), reason: '$from→$to 막대가 이어지는 노드에서 시작하지 않음');
            here = at(b.up ? b.top : b.bottom, b.id);
          }
          expect(here, same(tree.bands.last.single));
        }
      }
      expect(loops, greaterThan(0));
    });

    test('이어지지 않는 칸 열은 실패한다', () {
      final found = find('n_yokohama', 'n_omiya');
      final first = found.first as Journey;
      final steps = journeySteps(first);
      expect(planJourneyCombo(network, 'n_yokohama', 'n_omiya', steps.reversed.toList(), first: first, date: day), isNull);
      expect(planJourneyCombo(network, 'n_yokohama', 'n_omiya', steps.sublist(1), first: first, date: day), isNull);
    });
  }, skip: skip);

  group('구간 표시 legMarks', () {
    test('新宿→東京 山手→中央→東北 후보는 中央快速線 하나(토글과 무관)', () async {
      final found = find('n_shinjuku', 'n_tokyo');
      final journey = found.all
          .map((choice) => choice.journey)
          .firstWhere((j) => lines(j).join(',') == 'l_yamanote_line,l_chuo_main_line,l_tohoku_main_line');
      final judged = await calls(journey);
      final shown = legMarks(network, journey, judged, marks: wide);
      expect([for (final m in shown) m.serviceId], everyElement('s_chuo_rapid'));
      expect({for (final m in shown) m.run}.length, 1);
      final down = legMarks(network, journey, judged, alighted: List.filled(judged.length, true), marks: wide);
      expect([for (final m in down) m.serviceId], everyElement('s_chuo_rapid'));
    });

    test('東北新幹線 仙台→盛岡은 秋田新幹線으로 불리지 않고 고를 거리로 남는다. 福島에 서지 않는 지금은 福島→仙台에서 고를 거리도 아니다', () {
      Journey shinkansen(String from, String to) => find(from, to)
          .all
          .map((choice) => choice.journey)
          .firstWhere((j) => lines(j).join(',') == 'l_tohoku_shinkansen');
      final shown = legMarks(network, shinkansen('n_sendai_senseki', 'n_morioka'), const [], marks: wide).single;
      expect(shown.serviceId, isNot('s_akita_shinkansen'));
      expect(shown.source, LegMarkSource.legal);
      expect(shown.options, contains('s_akita_shinkansen'));
      final fukushima = legMarks(network, shinkansen('n_fukushima_ou_main', 'n_sendai_senseki'), const [], marks: wide).single;
      expect(fukushima.serviceId, isNot('s_akita_shinkansen'));
      expect(fukushima.options, isNot(contains('s_akita_shinkansen')), reason: '지금 판의 秋田新幹線은 福島에 서지 않는다');
    });

    test('2006년 小竹向原→池袋의 新線은 有楽町線（新線） 이름·색·기호이고, 2008년 개업 뒤에는 副都心線이다', () async {
      final marks = await reader.routeMarks();
      LegMark mark(String date, String line) {
        final journey = planJourneyChoices(network, 'n_kotake_mukaihara_tokyo_metro', 'n_ikebukuro_tokyo_metro', date: DateSpan.parse(date), today: today)
            .all
            .map((choice) => choice.journey)
            .firstWhere((j) => lines(j).join(',') == line);
        return legMarks(network, journey, const [], marks: marks).single;
      }

      final early = mark('2006-05-01', 'l_fukutoshin_line');
      expect([early.serviceId, early.shownLineId, early.code, early.color], ['s_yurakucho_new', 'l_yurakucho_line', 'Y', 0xC44C04]);
      final now = mark('2026-12-21', 'l_fukutoshin_line');
      expect([now.shownLineId, now.code, now.color], ['l_fukutoshin_line', 'F', 0x9C3605]);
      expect(now.serviceId, isNot('s_yurakucho_new'));
      for (final date in ['2006-05-01', '2026-12-21']) {
        final gold = mark(date, 'l_yurakucho_line');
        expect([gold.serviceId, gold.code, gold.color], [null, 'Y', 0xCE9B40], reason: date);
      }
    });

    // 그날 다른 노선의 일부이던 선로 전부: 옛 노선의 기호를 달고 그 노선의 것이 아닌 색으로 칠한 구간이 없다. 그날 다른 노선의 일부가
    // 아닌 구간의 이름은 이 규칙이 건드리지 않는다
    test('다른 노선의 기호를 달고 제 색이 아닌 구간이 없다', () async {
      final marks = await reader.routeMarks();
      final wrong = <String>[];
      final renamed = <String>{};
      for (final member in network.data.members) {
        if (member.fromNode == null) continue;
        for (final route in network.routesOfLine(member.lineId)) {
          if (memberSpanOn(network, route, member) == null) continue;
          for (var year = 1910; year <= 2026; year += 2) {
            final date = '$year-07-01';
            if (!member.on(date)) continue;
            final on = DateSpan.parse(date);
            final edges = RouteResolver(network).record(route, member.fromNode!, member.toNode!, date: on).edges;
            if (edges.isEmpty) continue;
            final journey = Journey(
                [JourneyLeg(lineId: member.lineId, routeId: route, from: member.fromNode!, to: member.toNode!, meters: 1)],
                day: on, dated: true, edges: [edges]);
            final mark = legMarks(network, journey, const [], marks: marks).single;
            if (mark.source == LegMarkSource.auto) renamed.add('${mark.serviceId}');
            if (mark.shownLineId == member.lineId || mark.source != LegMarkSource.legal || mark.code == null) continue;
            final owners = {
              for (final r in network.routesOfLine(mark.shownLineId))
                for (final hop in network.hops(r))
                  if (marks.hues.seqOf(r, hop) case final seq?) marks.hues.cell(r, seq, day: date),
            };
            if (!owners.contains(mark.color)) wrong.add('$date $route ${mark.shownLineId} ${mark.code} #${mark.color?.toRadixString(16)}');
          }
        }
      }
      expect(wrong, isEmpty);
      expect(renamed, {'s_yurakucho_new'});
    });

    test('東京→上野 東北本線: 계통이 겹쳐 법적 노선, 고르면 이웃 묶기 범위가 나온다', () async {
      final journey = find('n_tokyo', 'n_ueno').all.map((choice) => choice.journey).firstWhere((j) => lines(j).join(',') == 'l_tohoku_main_line');
      final shown = legMarks(network, journey, const [], marks: wide).single;
      expect(shown.source, LegMarkSource.legal);
      // 고리 계통(services.json `closed`)도 덮음에 든다: 山手線
      expect(shown.options, containsAll(['s_keihin_tohoku', 's_yamanote_loop', 's_ueno_tokyo', 's_utsunomiya', 's_takasaki']));
      final options = serviceOptions(network, journey, const [], leg: 0, alighted: const [], marks: wide);
      expect({for (final o in options) o.serviceId}, shown.options.toSet());
      final picked = pickLegService(network, journey, const [], leg: 0, serviceId: 's_keihin_tohoku', alighted: const []);
      expect(legMarks(network, journey, const [], picks: picked.picks, marks: wide).single.serviceId, 's_keihin_tohoku');
    });

    // 정차 조건(2026-12-22): 탄 역·내린 역에 서지 않는 계통은 덮어도 권하지도 이름 붙이지도 않는다
    test('五反田→恵比寿: 五反田를 지나치는 埼京線·湘南新宿ライン은 고를 거리가 아니다', () {
      final journey = find('n_gotanda', 'n_ebisu').all.first.journey;
      expect(lines(journey), ['l_yamanote_line']);
      final shown = legMarks(network, journey, const [], marks: wide).single;
      expect(shown.options, isNot(contains('s_saikyo')));
      expect(shown.options, isNot(contains('s_shonan_shinjuku')));
      final options = {for (final o in serviceOptions(network, journey, const [], leg: 0, alighted: const [], marks: wide)) o.serviceId};
      expect(options, isNot(anyOf(contains('s_saikyo'), contains('s_shonan_shinjuku'))));
      expect(options, shown.options.toSet());
      // 고른 적이 있어도(옛 기록) 서지 않는 계통은 산 표시가 아니다
      final stale = legMarks(network, journey, const [], picks: const ['s_saikyo'], marks: wide).single;
      expect(stale.source, isNot(LegMarkSource.picked));
    });

    test('東京→上野: 山手線·京浜東北線을 권한다', () {
      final journey = find('n_tokyo', 'n_ueno').all.map((choice) => choice.journey).firstWhere((j) => lines(j).join(',') == 'l_tohoku_main_line');
      final options = {for (final o in serviceOptions(network, journey, const [], leg: 0, alighted: const [], marks: wide)) o.serviceId};
      expect(options, containsAll(['s_yamanote_loop', 's_keihin_tohoku']));
    });

    test('新宿→東京: 기본 경계 그대로 中央線快速으로 저절로 불린다', () async {
      final journey = find('n_shinjuku', 'n_tokyo')
          .all
          .map((choice) => choice.journey)
          .firstWhere((j) => j.legs.every((leg) => const {'l_yamanote_line', 'l_chuo_main_line', 'l_tohoku_main_line'}.contains(leg.lineId)));
      final judged = await calls(journey);
      final shown = legMarks(network, journey, judged, marks: wide);
      expect([for (final m in shown) m.serviceId], everyElement('s_chuo_rapid'), reason: lines(journey).join(','));
      expect([for (final m in shown) m.source], everyElement(LegMarkSource.auto));
    });

    test('선로 한 곳이 쉬던 날에도 다니던 구간은 그 계통으로 부른다: 1995-03-20 大阪→尼崎의 JR神戸線, 2020-10-20 鹿児島市電', () {
      Set<String> options(String line, String route, String from, String to, String day) => {
            for (final o in serviceOptions(
                network, Journey([JourneyLeg(lineId: line, routeId: route, from: from, to: to, meters: 1)], day: DateSpan.parse(day), dated: true), const [],
                leg: 0, alighted: const [], marks: wide))
              o.serviceId,
          };
      for (final day in ['1994-03-20', '1995-03-20', '1996-03-20']) {
        expect(options('l_tokaido_main_line', 'r_tokaido_main_line', 'n_osaka', 'n_amagasaki', day), contains('s_jr_kobe'), reason: day);
      }
      for (final day in ['2019-10-20', '2020-10-20', '2022-10-20']) {
        final journey = planJourney(network, 'n_tenmonkandori', 'n_korimoto', date: DateSpan.parse(day), today: today) as Journey;
        final found = {for (final o in serviceOptions(network, journey, const [], leg: 0, alighted: const [], marks: wide)) o.serviceId};
        expect(found, containsAll(['s_kagoshima_1', 's_kagoshima_2']), reason: day);
      }
    });

    test('정차역 목록 없는 계통 판 수(덮음으로 대신 판정)', () {
      final count = servicesWithoutStops(network);
      // 자료 보강의 크기를 적어 둔다. 늘어나면 정차 조건이 덜 걸러 낸다
      expect(count, greaterThanOrEqualTo(0));
      // ignore: avoid_print
      print('정차역 목록 없는 계통 판: $count');
    });

    test('고리 계통: 大阪環状線 구간(大阪→京橋, 天王寺 넘어 鶴橋→大阪)을 大阪環状線 계통이 덮는다', () {
      for (final (from, to) in [('n_osaka', 'n_kyobashi'), ('n_tsuruhashi', 'n_osaka')]) {
        final journey = find(from, to)
            .all
            .map((choice) => choice.journey)
            .firstWhere((j) => j.legs.every((leg) => leg.lineId == 'l_osaka_loop_line'), orElse: () => throw StateError('$from→$to'));
        final shown = legMarks(network, journey, const [], marks: wide);
        expect([for (final m in shown) ...m.options], contains('s_osaka_loop'), reason: '$from→$to');
        expect({for (final o in serviceOptions(network, journey, const [], leg: 0, alighted: const [], marks: wide)) o.serviceId},
            contains('s_osaka_loop'));
      }
    });
  }, skip: skip);
}
