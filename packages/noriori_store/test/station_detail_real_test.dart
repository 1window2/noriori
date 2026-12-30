import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'support.dart';

/// 실제 판의 역 상세 (DESIGN §8.4): 노선·계통 두 단, 이웃 역, 연혁, 간접환승.
void main() {
  final master = File('../../build/master.sqlite');
  final names = File('../../build/names.sqlite');
  final skip = needsPack([master, names], '판이 없다');
  late UserDb db;
  late Network network;
  late RouteMarks marks;
  late PackReader reader;
  late SameNames same;
  late DateSpan day;

  setUpAll(() async {
    if (skip != null) return;
    db = UserDb(openDirect(File(':memory:')));
    await db.customStatement("ATTACH 'file:${master.absolute.path}?mode=ro&immutable=1' AS master");
    await db.customStatement("ATTACH 'file:${names.absolute.path}?mode=ro&immutable=1' AS names");
    network = Network(await NetworkReader(db).read());
    reader = PackReader(db, languages: PackReader.japaneseFirst);
    marks = await reader.routeMarks();
    final services = await reader.serviceNames([for (final service in network.data.services) service.id]);
    final book = await reader.nameBook();
    same = sameNamedServices(network, serviceName: (id) => services[id], lineName: (id) => book.lines[id]);
    day = DateSpan.parse(network.data.asOf!);
  });
  tearDownAll(() async {
    if (skip == null) await db.close();
  });

  List<StationLineRow> rows(String id) => stationLineRows(network, stationUnitOf(network, id)!, day, marks: marks, sameNamed: same);
  StationLineRow row(String id, String line) => rows(id).firstWhere((row) => row.lineId == line);
  List<String> texts(Iterable<StationNumber> numbers) => [for (final number in numbers) number.text];
  Future<List<StationHistoryRow>> history(String id) async {
    final unit = stationUnitOf(network, id)!;
    return stationHistory(network, unit, names: await reader.nodeNameRows(stationHistoryNodes(network, unit)), languages: reader.languages);
  }

  test('東京: 계통은 한 번씩만, 新幹線의 번호 없는 계통은 접지 않고 노선 줄 아래에 잇고, 京葉線은 제 번호를 지킨다', () {
    final found = rows('n_tokyo');
    final services = [for (final row in found) ...[?row.merged, for (final s in row.children) s.serviceId]];
    expect(services.toSet(), hasLength(services.length));
    final shinkansen = found.firstWhere((row) => row.lineId == 'l_tohoku_shinkansen');
    expect((shinkansen.header, shinkansen.children.length), (false, 4));
    final keiyo = found.firstWhere((row) => row.lineId == 'l_keiyo_line');
    expect(texts(keiyo.numbers), ['JE01']);
    expect(keiyo.children, hasLength(1));
    expect(texts(stationHeaderNumbers(network, stationUnitOf(network, 'n_tokyo')!, found, day).numbers), containsAll(['JY01', 'JK26', 'JT01', 'M17']));
  }, skip: skip);

  test('山手線·大阪環状線·高崎線은 합친 줄이 계통 화면을 연다', () {
    for (final (node, line) in const [('n_shibuya', 'l_yamanote_line'), ('n_temma', 'l_osaka_loop_line'), ('n_ageo', 'l_takasaki_line')]) {
      final services = {for (final id in same.exact.entries) if (id.value == line) id.key};
      expect(services, isNotEmpty, reason: line);
      final found = row(node, line);
      if (found.merged != null) {
        expect(found.opensService, isTrue, reason: line);
      } else {
        expect(found.children.map((s) => s.serviceId), contains(services.first), reason: line);
      }
    }
    // 다른 이름의 계통(嵯峨野線)은 노선으로 연다. 이름은 둘째 줄이다
    final sanin = row('n_kyoto', 'l_sanin_main_line');
    expect((sanin.merged, sanin.opensService), ('s_sagano', false));
  }, skip: skip);

  test('京都의 A31은 琵琶湖線에만 적혀 있어도 京都線 줄에도 나온다', () {
    final tokaido = row('n_kyoto', 'l_tokaido_main_line');
    expect(tokaido.header, isTrue);
    expect([for (final s in tokaido.children) if (texts(s.numbers).contains('JR-A31')) s.serviceId], hasLength(2));
  }, skip: skip);

  test('函館市電: 제 번호가 없는 2系統·5系統 줄에도 정류장 번호가 나온다', () {
    for (final (node, services, number) in const [
      ('n_yunokawa', {'s_hakodate_2', 's_hakodate_5'}, 'DY01'),
      ('n_jujigai', {'s_hakodate_2', 's_hakodate_5'}, 'DY20'),
      ('n_suehirocho_hakodate_tram', {'s_hakodate_5'}, 'D21'),
      ('n_horaicho', {'s_hakodate_2'}, 'Y24'),
    ]) {
      final found = {
        for (final row in rows(node))
          for (final (id, numbers) in [if (row.merged case final id?) (id, row.numbers), for (final s in row.children) (s.serviceId, s.numbers)]) id: texts(numbers),
      };
      expect(found.keys.toSet(), services, reason: node);
      expect(found.values, everyElement([number]), reason: node);
    }
    // 글자 기호가 따로 있는 철도 계통은 노선의 번호를 빌리지 않는다
    expect(row('n_tokyo', 'l_keiyo_line').children.single.numbers, isEmpty);
  }, skip: skip);

  test('新宿: 야마노테선은 한 줄이고 나머지 계통만 아래에 단다', () {
    final yamanote = row('n_shinjuku', 'l_yamanote_line');
    expect((yamanote.merged, yamanote.opensService, yamanote.header), ('s_yamanote_loop', true, false));
    expect(texts(yamanote.numbers), ['JY17']);
    expect([yamanote.track.before?.node, yamanote.track.after?.node], ['n_yoyogi', 'n_shin_okubo']);
    final rest = [for (final s in yamanote.children) s.serviceId];
    expect(rest, hasLength(3));
    expect(rest, isNot(contains('s_yamanote_loop')));
  }, skip: skip);

  test('新宿의 연혁: 나중에 들어온 노선과 케이오 신선도 저마다 적는다', () async {
    expect([for (final row in await history('n_shinjuku')) (row.lo, [for (final e in row.events) ...[...e.lines, ...e.services]].join('·'))], [
      ('1885-03-01', 'l_yamanote_line'),
      ('1889-04-11', 'l_chuo_main_line'),
      ('1927-04-01', 'l_odawara_line'),
      ('1945-07-24', 'l_keio_line'),
      ('1959-03-15', 'l_marunouchi_line'),
      ('1978-10-31', 's_keio_new'),
      ('1980-03-16', 'l_shinjuku_line_toei'),
      ('1997-12-19', 'l_oedo_line'),
    ]);
  }, skip: skip);

  test('모든 역에 서는 계통도 옮기거나 없어진 역에는 서지 않는다: 메이테츠 츠시마선의 金山橋(~1989)', () {
    final splitter = ServiceSplitter(network);
    final tsushima = network.data.services.firstWhere((s) => s.id == 's_meitetsu_tsushima_jingumae_yatomi');
    for (final date in [day, null]) {
      final halts = [for (final stop in splitter.halts(tsushima, date)) stop.node];
      expect(halts, isNot(contains('n_kanayamabashi')));
      expect(halts, containsAllInOrder(['n_jingu_mae', 'n_kanayama_meitetsu', 'n_meitetsu_nagoya']));
    }
    // 오늘 다니는 모든 계통에서, 고를 수 있는 역은 그날 그 노선이 서는 역이다
    final lost = <String>[];
    for (final service in network.data.services) {
      for (final stop in splitter.halts(service, day)) {
        if (splitter.edition(service, day) == null) continue;
        final routes = network.routesAt(stop.node);
        if (!routes.any((route) => network.stopsOn(route, stop.node, day))) lost.add('${service.id} ${stop.node}');
      }
    }
    expect(lost, isEmpty);
  }, skip: skip);

  test('이웃 역: 서지 않는 분기점에서 끝나는 노선, 都庁前의 세 갈래, 계통의 정차역', () {
    final hakushin = row('n_higashi_niigata', 'l_hakushin_line').track;
    expect({hakushin.before?.node, hakushin.after?.node}, {'n_niigata', 'n_ogata_hakushin'});
    final oedo = row('n_tochomae', 'l_oedo_line').track;
    expect([oedo.before, oedo.after].nonNulls.fold(0, (n, side) => n + 1 + side.extraCount), 3);
    // 快速은 각역정차와 이웃이 다르다
    final chuo = row('n_shinjuku', 'l_chuo_main_line');
    expect({for (final s in chuo.children) (s.track.before?.node, s.track.after?.node)}, hasLength(2));
  }, skip: skip);

  test('갈라지는 역: 거꾸로 적힌 옛 선로와 왕복 계통은 갈래가 아니고, 진짜 갈래는 남는다', () {
    String side(TrackSide? side) => [?side?.node, for (final other in side?.others ?? const <TrackBranch>[]) other.node].join('+');
    String track(StationTrack track) => '${side(track.before)}|${side(track.after)}';
    StationTrack service(String id, String serviceId, String line) =>
        serviceTrack(network, stationUnitOf(network, id)!.nodes, serviceId, day, lineId: line);
    // 外房線의 옛 蘇我–千葉은 순번이 거꾸로다
    expect(track(row('n_hon_chiba', 'l_sotobo_line').track), 'n_chiba|n_soga');
    expect(track(row('n_soga', 'l_sotobo_line').track), 'n_hon_chiba|n_kamatori');
    // 富山港線을 갔다 돌아오는 6系統, 고리의 어귀인 南堀端, 福井駅으로 들어갔다 나오는 계통
    const port = 'l_toyamako_line_toyama_chiho';
    expect(track(service('n_shimokui', 's_toyama_tram_6', port)), 'n_okudachugakkomae|n_awajima');
    expect(track(service('n_iwasehama', 's_toyama_tram_6', port)), 'n_keirinjomae_toyama_chiho|');
    expect(track(service('n_minamihoribata', 's_iyotetsu_1', 'l_jonan_line')), 'n_matsuyama_city_iyotetsu_hanazono|n_nishihoribata+n_shiyakushomae_iyotetsu');
    expect(track(service('n_fukui_joshi_daimyomachi', 's_phoenix_tawaramachi', 'l_fukubu_line')), 'n_asuwayamakoenguchi|n_fukui_fukui+n_jinaijoshikoko');
    // 진짜 갈래. 본선이 곧은 선이다
    expect(track(row('n_asano', 'l_tsurumi_line').track), 'n_bentembashi|n_anzen+n_shin_shibaura');
    expect(row('n_ogaki', 'l_tokaido_main_line').track.after?.extraCount, 2);
    // 한 역이 띠의 양쪽에 나오는 줄은 판 어디에도 없다
    final seen = <String>{};
    final twice = <String>[];
    var forks = 0;
    for (final node in network.data.publicNodes) {
      final unit = stationUnitOf(network, network.data.hubs[node] ?? node)!;
      if (!seen.add(unit.key)) continue;
      for (final row in stationLineRows(network, unit, day, marks: marks, sameNamed: same)) {
        if (row.running && lineTrack(network, unit.nodes, row.lineId, day).isForked) forks++;
        for (final (id, track) in [(row.lineId, row.track), for (final s in row.children) (s.serviceId, s.track)]) {
          final before = {?track.before?.node, ...?track.before?.others.map((o) => o.node)}.map(network.groupOf).toSet();
          final after = {?track.after?.node, ...?track.after?.others.map((o) => o.node)}.map(network.groupOf).toSet();
          if (before.intersection(after).isNotEmpty) twice.add('$node $id');
        }
      }
    }
    expect(twice, isEmpty);
    expect(forks, inInclusiveRange(45, 60));
  }, skip: skip);

  test('판의 모든 역: 다니는 노선 줄에는 이웃이 있다', () {
    final seen = <String>{};
    final lost = <String>[];
    for (final node in network.data.publicNodes) {
      final unit = stationUnitOf(network, network.data.hubs[node] ?? node)!;
      if (!seen.add(unit.key)) continue;
      final found = stationLineRows(network, unit, day, marks: marks, sameNamed: same);
      expect(found, isNotEmpty, reason: node);
      for (final row in found) {
        if (row.running && !row.header && row.track.isEmpty) lost.add('$node ${row.lineId}');
      }
    }
    expect(lost, isEmpty);
  }, skip: skip);

  test('桜島는 두 번 옮겼고 처음 연 1910년까지 거슬러 올라간다', () async {
    expect([for (final row in await history('n_sakurajima')) (row.lo, row.events.first.kind)], [
      ('1910-04-15', StationEventKind.opened),
      ('1966-03-01', StationEventKind.moved),
      ('1999-04-01', StationEventKind.moved),
    ]);
  }, skip: skip);

  test('びわ湖浜大津: 자리만 바꾼 노선은 운휴가 아니고, 이름은 바뀐 날마다', () async {
    final found = await history('n_biwako_hamaotsu');
    expect({for (final row in found) for (final event in row.events) event.kind}, isNot(contains(StationEventKind.suspended)));
    expect([for (final row in found) for (final e in row.events) if (e.kind == StationEventKind.renamed) '${e.lo} ${e.from}→${e.to}'],
        ['1957-03-20 浜大津→浜大津東口', '1981-04-12 浜大津東口→浜大津', '2018-03-17 浜大津→びわ湖浜大津']);
  }, skip: skip);

  test('銚子口는 신호장이 되었고 옛 번호는 흐린 줄에 남는다', () async {
    expect((await history('n_choshiguchi')).last.events.single.kind, StationEventKind.downgraded);
    final unit = stationUnitOf(network, 'n_choshiguchi')!;
    final head = stationHeaderNumbers(network, unit, rows('n_choshiguchi'), day);
    expect((head.former, texts(head.numbers).single), (true, 'N69'));
  }, skip: skip);

  test('간접환승에 도보환승은 없다', () {
    final walked = {for (final walk in network.data.walks) if (walk.kind == TransferKind.walk) (walk.from, walk.to)};
    expect(walked, isNotEmpty);
    for (final (a, b) in walked) {
      for (final (from, to) in [(a, b), (b, a)]) {
        final unit = stationUnitOf(network, from);
        // 같은 역의 다른 회사 승강장에서는 간접환승일 수 있다(北浜: 大阪メトロ는 なにわ橋 환승을 안내한다)
        if (unit == null || unit.nodes.any((node) => network.transferKind(node, to, day) != TransferKind.walk && network.walkable(node, to, day))) continue;
        expect([for (final t in stationTransfers(network, unit, day)) t.node], isNot(contains(to)), reason: '$from→$to');
      }
    }
    expect([for (final t in stationTransfers(network, stationUnitOf(network, 'n_osaka')!, day)) t.node], contains('n_osaka_umeda_hanshin'));
  }, skip: skip);

  test('운영사는 그 역에 닿는 칸의 회사만이다', () {
    // 토카이도 본선은 세 회사, 산요 신칸센의 노선은 두 회사가 나눠 맡는다
    expect(network.operatorsOn('l_tokaido_main_line', day), hasLength(3));
    expect(network.operatorsAt(['n_osaka'], 'l_tokaido_main_line', day), ['o_jr_west']);
    expect(network.operatorsAt(['n_tokyo'], 'l_tokaido_main_line', day), ['o_jr_east']);
    // 갈리는 역은 둘 다다
    expect(network.operatorsAt(['n_maibara'], 'l_tokaido_main_line', day).toSet(), {'o_jr_central', 'o_jr_west'});
    // 노선이 닿지 않는 역은 노선 전체로 본다
    expect(network.operatorsAt(['n_hamada'], 'l_tokaido_main_line', day), network.operatorsOn('l_tokaido_main_line', day));
  }, skip: skip);

  test('노선 줄과 계통 줄의 역은 그 노선이 서는 노드다', () {
    final unit = stationUnitOf(network, 'n_kamakura')!;
    for (final row in rows('n_kamakura')) {
      expect(unit.nodes, contains(row.node), reason: row.lineId);
      expect(network.routesAt(row.node).map((route) => network.routes[route]!.lineId), contains(row.lineId));
    }
  }, skip: skip);

  test('도도부현, 별칭, 열람 전용 역', () async {
    final stations = StationReader(db);
    expect(await stations.prefs(['n_osaka', 'n_none']), {'n_osaka': 27});
    expect([for (final a in (await stations.aliases(['n_niseko'])).old) a.text], ['真狩', '狩太']);
    final archive = (await stations.archive('a_musashinakamaruko'))!;
    expect((archive.lineId, archive.after, archive.before, archive.period.toLo), ('l_nambu_line', 'n_hirama', 'n_mukaigawara', '1945-04-15'));
    expect(await stations.archive('a_none'), isNull);
  }, skip: skip);
}
