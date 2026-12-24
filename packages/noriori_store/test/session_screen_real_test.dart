import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'support.dart';

/// 앱과 같은 절차(SessionScreenBuilder)로 만든 실제 판의 화면. 병주 끝 이름표와 탑승한 날의 거리를 본다.
/// LANE_ENDS=<파일>이면 전 노선 × 날짜의 병주 끝 이름표를 글로 낸다.
void main() {
  final master = File('../../build/master.sqlite');
  final names = File('../../build/names.sqlite');
  final skip = needsPack([master, names], '판이 없다');
  const today = '2026-12-01';

  late UserDb db;
  late PackReader reader;
  late Network network;
  late NameBook book;
  late SessionScreenBuilder screens;

  setUpAll(() async {
    if (skip != null) return;
    db = UserDb(openDirect(File(':memory:')));
    await db.customStatement("ATTACH 'file:${master.absolute.path}?mode=ro&immutable=1' AS master");
    await db.customStatement("ATTACH 'file:${names.absolute.path}?mode=ro&immutable=1' AS names");
    reader = PackReader(db);
    network = Network(await NetworkReader(db).read());
    book = await reader.nameBook();
    screens = SessionScreenBuilder(network, reader, DisplayRules(network, today: today));
  });

  tearDownAll(() async {
    if (skip == null) await db.close();
  });

  Future<SessionScreen> screen(String line, String? raw, {String? route}) =>
      screens.build(line, routeId: route, date: raw == null ? null : DateSpan.parse(raw), options: const DisplayOptions());

  /// 화면 글과 같은 뜻의 이름표: 「노선 종점」·「노선 › 이어지는 노선」과 끝난 해·운휴 중
  String label(LaneEnd end) {
    final link = end.item.link;
    final nexts = [for (final next in end.nexts) book.lines[next.otherLineId]!];
    return [
      book.lines[link.otherLineId]!,
      if (nexts.isNotEmpty) '› ${nexts.join(' · ')}' else if (end.terminus) '종점',
      if (end.item.suspended) '운휴 중' else if (end.item.gone) '~${link.validToHi!.substring(0, 4)}',
    ].join(' ');
  }

  Future<List<String>> ends(String line, String? raw, String node) async => [
        for (final stop in (await screen(line, raw)).lines.whereType<StopLine>())
          if (stop.row.node == node)
            for (final end in stop.laneEnds) label(end),
      ];

  test('산요 1996: 산노미야는 한큐 고베 고속선 › 한큐 고베 본선, 니시다이는 노선마다 한 줄', () async {
    expect(await ends('l_kobe_kosoku_line_sanyo', '1996-06-01', 'n_sannomiya_sanyo'), ['한큐 고베 고속선 › 한큐 고베 본선']);
    expect(await ends('l_kobe_kosoku_line_sanyo', '1996-06-01', 'n_nishidai_sanyo'),
        unorderedEquals(['한신 고베 고속선 › 산요 전기철도 본선', '한큐 고베 고속선 › 산요 전기철도 본선']));
  }, skip: skip);

  test('폐선을 숨겨도 다니는 노선은 빈 화면이 되지 않는다: 본선 계통이 폐지된 筑肥線, 폐지된 계통에 이을 행이 없는 날', () async {
    const hidden = DisplayOptions(showClosed: false);
    final chikuhi = await screens.build('l_chikuhi_line', date: DateSpan.parse(today), options: hidden);
    expect(chikuhi.mainRoute, 'r_chikuhi_line_meinohama_karatsu');
    expect([chikuhi.visible.first.node, chikuhi.visible.last.node], ['n_meinohama', 'n_karatsu']);
    expect(chikuhi.chips, ['r_chikuhi_line_yamamoto_imari']);
    // 폐선을 보이면 그대로 본선 계통이다
    expect((await screens.build('l_chikuhi_line', date: DateSpan.parse(today), options: const DisplayOptions())).mainRoute, 'r_chikuhi_line');
    for (final (line, raw) in [('l_kikuchi_line', '2005-06-15'), ('l_shinetsu_main_line', '1950-06-15'), ('l_chikuhi_line', '1983-06-15')]) {
      final main = await screens.build(line, date: DateSpan.parse(raw), options: hidden);
      expect(main.visible, isNotEmpty, reason: '$line $raw');
      for (final chip in main.chips) {
        await screens.build(line, routeId: chip, date: DateSpan.parse(raw), options: hidden);
      }
    }
  }, skip: skip);

  test('나리타 공항의 케이세이·JR은 종점이다', () async {
    expect(await ends('l_narita_line', today, 'n_narita_airport_terminal_1'), everyElement(endsWith('종점')));
    expect(await ends('l_keisei_main_line', today, 'n_narita_airport_terminal_1_keisei'), everyElement(endsWith('종점')));
  }, skip: skip);

  test('소자의 이바라선은 데이터에 있는 이어짐(하쿠비선·키비선)을 그대로 적는다', () async {
    expect(await ends('l_hakubi_line', today, 'n_soja'), ['이바라 철도 이바라선 › 키비선']);
  }, skip: skip);

  // 산노미야: 1998~2010은 직통 열차가 없어도 한 벌 선로라 한큐 고베 본선으로 이어진다 (DESIGN §2.9 끝에서 이어짐의 기간, 2026-12-02)
  test('한큐 오늘: 산노미야의 산요는 끝난 해까지 한큐로 잇고, 니시다이의 한신은 한큐가 접은 것이라 해 없이 적는다', () async {
    expect(await ends('l_kobe_kosoku_line_hankyu', today, 'n_kobe_sannomiya_hankyu'), ['산요 전철 고베 고속선 › 한큐 고베 본선 ~2010']);
    expect(await ends('l_kobe_kosoku_line_hankyu', today, 'n_nishidai_hankyu'),
        unorderedEquals(['한신 고베 고속선 › 산요 전기철도 본선', '산요 전철 고베 고속선 › 산요 전기철도 본선 ~2010']));
    expect(await ends('l_kobe_kosoku_line_hankyu', '1995-05-15', 'n_nishidai_hankyu'),
        unorderedEquals(['한신 고베 고속선 › 산요 전기철도 본선 운휴 중', '산요 전철 고베 고속선 › 산요 전기철도 본선 운휴 중']));
  }, skip: skip);

  test('전 노선 × 날짜: 이름표마다 상대 노선·역이 있고, 같은 노선의 다른 계통으로 이어지는 곳은 없다', () async {
    final out = StringBuffer('노선\t날짜\t칩\t역\t표식\t글\t까닭\n');
    final goesOn = <String>[];
    final nodes = <String>{};
    var count = 0;
    final rows = <(String, String, String, String, String, String, String)>[];
    for (final line in {for (final r in network.routes.values) r.lineId}) {
      for (final raw in <String?>[null, today, '2005-06-15', '1995-12-15', '1995-05-15', '1987-06-15', '1975-06-15', '1960-06-15', '1951-06-15']) {
        final main = await screen(line, raw);
        for (final chip in [main.mainRoute, ...main.chips]) {
          final shown = chip == main.mainRoute ? main : await screen(line, raw, route: chip);
          for (final stop in shown.lines.whereType<StopLine>()) {
            for (final end in stop.laneEnds) {
              count++;
              expect(end.item.link.otherNode, isNotNull, reason: '$line ${raw ?? '날짜 모름'} ${stop.row.node}');
              if (end.goesOn) goesOn.add('$line $raw ${stop.row.node}');
              nodes.add(stop.row.node);
              rows.add((
                book.lines[line] ?? line,
                raw ?? '날짜 모름',
                chip,
                stop.row.node,
                end.start ? '위에서 시작' : '아래에서 끝',
                label(end),
                end.ownEnded ? 'own_ended' : end.item.suspended ? 'suspended' : end.item.gone ? 'partner_ended' : '',
              ));
            }
          }
        }
      }
    }
    final stopNames = await reader.nodeNames(nodes);
    for (final (line, date, chip, node, mark, text, why) in rows) {
      out.writeln([line, date, chip, stopNames[node] ?? node, mark, text, why].join('\t'));
    }
    if (Platform.environment['LANE_ENDS'] case final path?) File(path).writeAsStringSync(out.toString());
    expect(goesOn, isEmpty);
    expect(count, greaterThan(100));
  }, skip: skip, timeout: const Timeout(Duration(minutes: 5)));

  test('탑승한 날의 거리: 노드 하나의 기간 km(渥美線 新豊橋–柳生橋)와 옮긴 역(信越本線 関山)', () async {
    if (network.data.kmPeriods.isEmpty) return markTestSkipped('기간 km가 없는 판');
    final resolver = RouteResolver(network);
    int meters(String route, String a, String b, String raw) => resolver.record(route, a, b, date: DateSpan.parse(raw)).meters!;
    expect(meters('r_atsumi_line', 'n_shin_toyohashi', 'n_yagyu_bashi', '1970-06-01'), 1100);
    expect(meters('r_atsumi_line', 'n_shin_toyohashi', 'n_yagyu_bashi', '1980-06-01'), 1000);
    expect(meters('r_shinetsu_main_line', 'n_myoko_kogen', 'n_sekiyama_old', '1980-06-01'), 8000);
    expect(meters('r_shinetsu_main_line', 'n_myoko_kogen', 'n_sekiyama', '1990-06-01'), 6400);
    // 노선도의 누적 km도 그날 값이다
    Future<double> gap(String line, String a, String b, String raw) async {
      final km = {for (final row in (await screen(line, raw)).visible) row.node: row.kmCum};
      return km[b]! - km[a]!;
    }

    expect(await gap('l_atsumi_line', 'n_shin_toyohashi', 'n_yagyu_bashi', '1970-06-01'), closeTo(1.1, 0.05));
    expect(await gap('l_shinetsu_main_line', 'n_myoko_kogen', 'n_sekiyama_old', '1980-06-01'), closeTo(8.0, 0.05));
    expect(await gap('l_shinetsu_main_line', 'n_myoko_kogen', 'n_sekiyama', '1986-06-01'), closeTo(6.4, 0.05));
  }, skip: skip);

  test('앱에 넣는 팩에서 읽은 기간 km가 전체 DB와 같다', () async {
    final pack = File('../../build/pack-master.sqlite');
    if (!pack.existsSync()) return markTestSkipped('앱 팩이 없다');
    final other = UserDb(openDirect(File(':memory:')));
    addTearDown(other.close);
    await other.customStatement("ATTACH 'file:${pack.absolute.path}?mode=ro&immutable=1' AS master");
    final packed = Network(await NetworkReader(other).read());
    Map<String, List<String>> periods(Network n) {
      final out = <String, List<String>>{};
      for (final row in n.data.kmPeriods) {
        (out[row.edgeId] ??= []).add('${row.lineId} ${row.period} ${row.meters}');
      }
      return out;
    }

    final full = periods(network)..removeWhere((edge, _) => !packed.edges.containsKey(edge));
    expect(full.length, greaterThan(100));
    expect(periods(packed), full);
  }, skip: skip);

  test('노선 상세: 운휴와 계절 비시즌은 폐지가 아니고, 폐지 해는 구간 수명의 해다 (信越本線 横川–熊ノ平 1997)', () async {
    final wrong = <String>[];
    for (final line in {for (final r in network.routes.values) r.lineId}) {
      for (final route in lineDiagram(network, line, hits: const {}, today: today).routes) {
        for (final section in route.sections) {
          final states = {for (final edge in section.edges) network.lifeOn(edge, DateSpan.parse(today))};
          final alive = states.any((state) => state != LifeState.closed && state != LifeState.before);
          if (section.closed == alive) wrong.add('${route.routeId} ${section.from}–${section.to} $states');
          final ended = [for (final edge in section.edges) network.endOf(edge)].nonNulls.map((day) => day.substring(0, 4)).toSet();
          if (section.closed && ended.length == 1 && section.endYear != ended.single && !section.endYear!.contains('?')) {
            // 이관 뒤 다른 노선이 더 다닌 칸이 아니면 구간 수명의 해다
            final end = network.sectionEnd(section.edges, line)!;
            if (yearLabel(end.toLo, end.toHi) != section.endYear) wrong.add('${route.routeId} ${section.from}–${section.to} ${section.endYear} $ended');
          }
        }
      }
    }
    expect(wrong, isEmpty);
    final shinetsu = lineDiagram(network, 'l_shinetsu_main_line', hits: const {}, today: today).routes.first;
    expect(shinetsu.sections.firstWhere((s) => s.from == 'n_yokokawa').endYear, '1997');
    final yonesaka = lineDiagram(network, 'l_yonesaka_line', hits: const {}, today: today).routes.first;
    expect(yonesaka.sections.where((s) => s.suspended), isNotEmpty);
    expect(yonesaka.sections.where((s) => s.closed), isEmpty);
  }, skip: skip);
}
