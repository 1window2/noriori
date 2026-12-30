import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'support.dart';

/// 실제 판으로 본 「그날 다녔는지 확실하지 않은 계통」(판의 시작·끝이 범위 날짜)과 선로 이음으로 되살린 계통
/// (docs/rules/service-name.md).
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

  NetService service(String id) => network.data.services.firstWhere((s) => s.id == id);

  Journey ride(String from, String to, String date) {
    final journey = findJourney(network, from, to, date: DateSpan.parse(date), today: today);
    expect(journey, isNotNull, reason: '$from → $to');
    return journey!;
  }

  Future<List<BoundaryCall>> calls(Journey journey) async => [
        for (var i = 0; i + 1 < journey.legs.length; i++)
          judgeBoundary(network, journey.legs[i], journey.legs[i + 1],
              linksA: await reader.routeLinks(journey.legs[i].routeId),
              linksB: await reader.routeLinks(journey.legs[i + 1].routeId),
              day: journey.day,
              dated: journey.dated,
              seam: journey.seamAt(i),
              via: journey.viaAt(i)),
      ];

  test('역이 되기 전 신호장은 옛 계통에서 고를 수 없고, 역이 된 뒤의 계통에서는 고를 수 있다', () {
    final splitter = ServiceSplitter(network);
    Set<String> open(String id, String date) => splitter.openOn(service(id), DateSpan.parse(date));
    final hanawa = open('s_hanawa_morioka_odate', '2000-07-01');
    expect(hanawa, containsAll(['n_morioka', 'n_kuriyagawa', 'n_takizawa', 'n_odate']));
    expect(hanawa.intersection({'n_aoyama_igr_iwate_galaxy', 'n_sugo'}), isEmpty);
    final nagasaki = open('s_nagasaki_5', '1955-01-01');
    expect(nagasaki, containsAll(['n_suishibashi', 'n_ourakaigandori']));
    expect(nagasaki, isNot(contains('n_medical_center')));
    expect(open('s_nagasaki_5', '2026-12-21'), contains('n_medical_center'));
    // 모든 계통의 모든 판: 서는 역마다 그 노선에 서는 행이 있거나 행이 하나도 없다
    for (final item in network.data.services) {
      for (final edition in item.editions) {
        for (final stop in splitter.halts(item, null, edition: edition)) {
          final routes = {for (final part in edition.parts) part.routeId};
          expect(network.hasStopRow(routes, stop.node) || !network.hasRow(routes, stop.node), isTrue, reason: '${item.id} ${stop.node}');
        }
      }
    }
  }, skip: skip);

  test('湖西線: 敦賀까지 늘어난 날(2006-10-21) 앞뒤 어느 날에도 山科–堅田에서 이 계통이 다닌 것이 확실하다', () {
    for (final date in ['2006-10-20', '2006-10-21', '2016-06-01', '2025-01-01']) {
      final journey = ride('n_yamashina', 'n_katata', date);
      final option = serviceOptions(network, journey, const [], leg: 0, alighted: const [])
          .where((o) => o.serviceId == 's_kosei_kyoto')
          .single;
      expect(option.maybe, isFalse, reason: date);
    }
  }, skip: skip);

  test('大阪市電 1系統(1955): 고를 거리에 나오고, 저절로 이름 붙지 않으며 역 배지도 없다', () async {
    final journey = ride('n_nigiwaibashi', 'n_daikokucho_osaka_city', '1955-05-01');
    final leg = journey.legs.single;
    expect(leg.routeId, 'r_nambakizu_line');
    final shown = legMarks(network, journey, const []).single;
    expect((shown.serviceId, shown.source), (null, LegMarkSource.legal));
    expect(shown.options, ['s_osaka_city_tram_1']);
    expect(shown.pickable, isTrue);
    final option = serviceOptions(network, journey, const [], leg: 0, alighted: const []).single;
    expect((option.serviceId, option.maybe), ('s_osaka_city_tram_1', true));
    expect(stationServices(network, 'n_motomachi_2_chome', leg.lineId, day: DateSpan.parse('1955-05-01')), isEmpty);
    final picked = legMarks(network, journey, const [], picks: const ['s_osaka_city_tram_1']).single;
    expect((picked.serviceId, picked.source), ('s_osaka_city_tram_1', LegMarkSource.picked));
  }, skip: skip);

  test('仙台市電 1系統(1975, 끝난 날이 1974-11-01~1976-04-01 사이라 불확실): 八幡町線→循環線을 이어 고를 수 있고, 고르기 전에는 이름도 배지도 없다', () async {
    final journey = ride('n_hachimanjinjamae', 'n_kakyoin', '1975-05-01');
    expect([for (final leg in journey.legs) leg.routeId], ['r_hachimammachi_line', 'r_loop_line_sendai_city']);
    final judged = await calls(journey);
    expect((judged.single.kind, judged.single.byService), (BoundaryKind.through, Sure.maybe));
    final shown = legMarks(network, journey, judged);
    expect([for (final m in shown) m.serviceId], [null, null]);
    expect([for (final m in shown) m.options], everyElement(contains('s_sendai_tram_1')));
    for (final node in ['n_hachimanjinjamae', 'n_kakyoin', 'n_chuo_3_chome']) {
      expect(stationServices(network, node, 'l_loop_line_sendai_city', day: DateSpan.parse('1975-05-01')), isEmpty);
    }
    final pick = pickLegService(network, journey, judged, leg: 0, serviceId: 's_sendai_tram_1', alighted: const [true]);
    expect(pick.picks, ['s_sendai_tram_1', 's_sendai_tram_1']);
    final after = legMarks(network, journey, judged, alighted: const [false], picks: pick.picks);
    expect({for (final m in after) (m.serviceId, m.run)}, hasLength(1));
  }, skip: skip);

  test('都電 2系統: 자료가 확실한 날(1967-12-09)은 전과 같고, 그 앞 범위(1960)는 고를 거리다. 1系統은 1948년 계통도로 1960년도 확실하다', () {
    final part = service('s_toden_2').editions.single.parts.first;
    Journey on(String date) => Journey([
          JourneyLeg(lineId: network.routes[part.routeId]!.lineId, routeId: part.routeId, from: part.from, to: part.to, meters: 0),
        ], day: DateSpan.parse(date), dated: true, edges: const []);
    ServiceOption option(String date) =>
        serviceOptions(network, on(date), const [], leg: 0, alighted: const []).firstWhere((o) => o.serviceId == 's_toden_2');
    expect(option('1967-12-09').maybe, isFalse);
    expect(option('1960-05-01').maybe, isTrue);
    expect(ServiceSplitter(network).edition(service('s_toden_2'), DateSpan.parse('1967-12-10')), isNull);
    final first = service('s_toden_1').editions.single;
    expect(surelyCovered(DateSpan.parse('1960-05-01'), [first.period]), isTrue);
    expect(ServiceSplitter(network).edition(service('s_toden_1'), DateSpan.parse('1967-12-10')), isNull);
  }, skip: skip);

  test('전수: 확실하지 않은 날에는 어느 판도 저절로 이름 붙거나 배지로 나오지 않는다', () {
    var checked = 0;
    var offered = 0;
    final wrong = <String>[];
    for (final item in network.data.services) {
      for (final edition in item.editions) {
        final p = edition.period;
        // 시작 범위의 첫날과 끝 범위의 마지막 날(끝은 처음으로 다니지 않은 날이라 하루 앞)
        for (final date in {if (p.fromLo != p.fromHi && !p.startUnknown) p.fromLo, if (p.toLo != p.toHi && p.ended) dayBefore(p.toHi)}) {
          final day = DateSpan.parse(date);
          if (surelyCovered(day, [for (final e in ServiceSplitter(network).possible(item, day)) e.period])) continue;
          for (final part in edition.parts) {
            final line = network.routes[part.routeId]!.lineId;
            final journey = Journey([JourneyLeg(lineId: line, routeId: part.routeId, from: part.from, to: part.to, meters: 0)],
                day: day, dated: true, edges: const []);
            checked++;
            final shown = legMarks(network, journey, const []).single;
            if (shown.serviceId == item.id) wrong.add('${item.id} $date ${part.routeId} 이름');
            final options = serviceOptions(network, journey, const [], leg: 0, alighted: const []);
            for (final o in options) {
              if (o.serviceId != item.id) continue;
              offered++;
              if (!o.maybe) wrong.add('${item.id} $date ${part.routeId} 확실로 나옴');
            }
            if (stationServices(network, part.from, line, day: day).contains(item.id)) wrong.add('${item.id} $date ${part.from} 배지');
          }
        }
      }
    }
    expect(wrong, isEmpty);
    expect(checked, greaterThan(500));
    expect(offered, greaterThan(500));
  }, skip: skip, timeout: const Timeout(Duration(minutes: 5)));

  test('전수: 「운행 시기 불확실」은 지금도 다니고 시작의 하한이 없는 판에서만, 1987-04-01부터 사라진다', () {
    final quiet = <String>{};
    final wrong = <String>[];
    for (final date in const ['2026-11-20', '2020-04-01', '2010-04-01', '1987-04-01', '1987-03-31', '1970-01-01']) {
      final day = DateSpan.parse(date);
      for (final item in network.data.services) {
        for (final edition in ServiceSplitter(network).possible(item, day)) {
          for (final part in edition.parts) {
            final line = network.routes[part.routeId]!.lineId;
            final journey = Journey([JourneyLeg(lineId: line, routeId: part.routeId, from: part.from, to: part.to, meters: 0)],
                day: day, dated: true, edges: const []);
            for (final o in serviceOptions(network, journey, const [], leg: 0, alighted: const [])) {
              if (o.unsettled && !o.maybe) wrong.add('$date ${o.serviceId} 확실한데 적음');
              if (!o.maybe || o.unsettled) continue;
              quiet.add(o.serviceId);
              final last = service(o.serviceId).editions.last.period;
              if (date.compareTo('1987-04-01') < 0 || last.ended || !last.startUnknown) wrong.add('$date ${o.serviceId} $last');
              if (legMarks(network, journey, const []).single.serviceId == o.serviceId) wrong.add('$date ${o.serviceId} 이름');
            }
          }
        }
      }
    }
    expect(wrong, isEmpty);
    expect(quiet, isNotEmpty);
  }, skip: skip, timeout: const Timeout(Duration(minutes: 5)));

  test('법적 노선 이름에 구간만 붙인 계통은 그 노선만 탄 날 고를 거리에 없고, 제 기호가 있거나 다른 노선으로 이어지면 있다', () async {
    final ja = PackReader(db, languages: const ['ja']);
    final (book, titles, marks) =
        await (ja.nameBook(), ja.serviceNames([for (final s in network.data.services) s.id]), reader.routeMarks()).wait;
    final same = sameNamedServices(network, serviceName: (id) => titles[id], lineName: (id) => book.lines[id]);
    expect(same.bare, containsPair('s_ryomo_takasaki_oyama', 'l_ryomo_line'));
    List<String> offered(String from, String to) {
      final journey = ride(from, to, '2026-11-20');
      return legMarks(network, journey, const [], marks: marks, sameNamed: same).first.options;
    }

    expect(offered('n_ashikaga', 'n_sano'), isNot(contains('s_ryomo_takasaki_oyama')));
    expect(offered('n_niimi', 'n_bitchu_takahashi'), contains('s_hakubi_okayama_yonago'));
  }, skip: skip);

  test('富山地方鉄道 4系統: 서지 않는 分岐点을 지나도 계통 하나로 불린다', () async {
    final journey = ride('n_minami_toyama_ekimae', 'n_iwasehama', '2026-12-01');
    final judged = await calls(journey);
    expect([for (final c in judged) c.kind], contains(BoundaryKind.passed));
    expect([for (final c in judged) c.byService], everyElement(Sure.yes));
    expect({for (final m in legMarks(network, journey, judged)) m.serviceId}, {'s_toyama_tram_4'});
  }, skip: skip);

  test('伊予鉄 6号線(2018~): 西堀端에서 本町一丁目로 곧장 넘어가고, 그 사이는 구간이 아니다', () {
    final splitter = ServiceSplitter(network);
    final item = service('s_iyotetsu_6');
    final day = DateSpan.parse('2026-12-01');
    final stops = splitter.stops(item, day);
    expect(stops.where((s) => s.jumped).map((s) => s.node), ['n_honmachi_1_chome']);
    final halts = splitter.halts(item, day);
    expect(halts.map((s) => s.node), isNot(contains('n_nishihoribata')));
    final legs = splitter.legs(item, stops, halts.first, halts.last, date: day, lineName: (id) => id, nodeName: (id) => id)!;
    expect([for (final leg in legs) (leg.routeId.value, leg.fromNode.value, leg.toNode.value)], [
      ('r_hanazono_line', 'n_matsuyama_city_iyotetsu_hanazono', 'n_minamihoribata'),
      ('r_jonan_line', 'n_minamihoribata', 'n_nishihoribata'),
      ('r_honmachi_line', 'n_honmachi_1_chome', 'n_honmachi_6_chome'),
    ]);
    final made = splitter.ride(item, legs, id: const RideId('t'), dateInput: '2026-12-01', datasetVersion: 't', deviceId: 't', now: 0);
    expect(made, isNotNull);
  }, skip: skip);

  test('계통은 모든 판에서 어느 두 역을 골라도 구간으로 나뉘어 펼쳐지고, 고리 표시는 고리로 도는 판이 있는 계통에만 붙는다', () {
    final splitter = ServiceSplitter(network);
    final interpreter = RideInterpreter(network);
    final bad = <String>[];
    final rings = <String>{};
    final sided = <String>{};
    final empty = <String>[];
    var ok = 0;
    for (final service in network.data.services) {
      for (final edition in service.editions) {
        final last = identical(edition, service.editions.last);
        // 이설 구간의 길을 고르게 그 판에 든 하루로 펼친다. 확실한 날이 있으면 그 첫날, 없으면 범위의 마지막 시작일이다
        // 지금도 다니는 판은 기준일로도 펼친다. 판이 시작한 뒤에 한쪽 승강장만 남은 정류장(昭和町通, 1998-07-01부터)은 첫날에는 보이지 않는다
        const today = '2026-11-20';
        final from = edition.period.fromHi;
        for (final day in [
          if (from.compareTo('1800-01-01') > 0) from,
          if (last && from.compareTo(today) < 0 && edition.period.toLo.compareTo(today) > 0) today,
          if (last) null,
        ]) {
          final date = day == null ? null : DateSpan.parse(day);
          if (date != null && !identical(splitter.edition(service, date), edition)) continue;
          final stops = splitter.stops(service, date, edition: edition);
          final ring = splitter.loops(service, stops);
          if (stops.length > 1 && network.sameStation(stops.first.node, stops.last.node)) rings.add(service.id);
          for (var a = 0; a < stops.length; a++) {
            if (!stops[a].halts) continue;
            for (var b = 0; b < stops.length; b++) {
              if (!stops[b].halts) continue;
              if (stops[a].node == stops[b].node) continue;
              for (final up in ring ? const [true, false] : const [true]) {
                final legs = splitter.legs(service, stops, stops[a], stops[b],
                    date: date, up: up, lineName: (id) => id, nodeName: (node) => node);
                if (legs != null && legs.isEmpty) {
                  empty.add('${service.id} ${day ?? '날짜 모름'} ${stops[a].node}~${stops[b].node} $up');
                  continue;
                }
                // 적힌 차례로만 다니는 판(1969년의 富山 5系統)은 거꾸로 가는 길이 없다
                if (legs == null && edition.isForward && !ring && b < a) continue;
                final derived = legs == null ? null : interpreter.ride(Ride.draft(legs: legs, dateInput: day));
                final status = derived?.status;
                // 한 방향 열차만 서는 역(偕楽園, 富山軌道線 中町, 長崎의 한쪽 정류장)은 반대쪽으로 타고 내리지 못하는 것이 맞다
                final oneSided = legs != null &&
                    status != ResolveStatus.ok &&
                    legs.any((l) =>
                        RouteResolver(network)
                            .record(l.routeId.value, l.fromNode.value, l.toNode.value, date: date, direction: l.direction)
                            .reason ==
                        ExpandReason.stopDirection);
                if (status == ResolveStatus.ok || (derived?.awaitsAnswer ?? false)) {
                  ok++;
                } else if (oneSided) {
                  sided.addAll([
                    for (final stop in [stops[a], stops[b]])
                      if (stops.any((s) => s.node == stop.node && network.stopDirectionOf(s.route, s.node, date) != null)) stop.node,
                  ]);
                } else {
                  bad.add('${service.id} ${day ?? '날짜 모름'} ${stops[a].node}~${stops[b].node} ${up ? '' : '거꾸로 '}$status '
                      '${legs?.map((l) => '${l.routeId.value}:${l.fromNode.value}>${l.toNode.value}')}');
                }
              }
            }
          }
        }
      }
    }
    // ignore: avoid_print
    print('계통 판 구간: 맞음 $ok, 틀림 ${bad.length}, 빈 구간 ${empty.length} ${empty.take(60).join(' / ')}');
    // 둘째는 富山地鉄 6系統: 갔다가 되돌아오는 계통이라 두 끝이 같아도 고리가 아니다
    expect(rings.difference({for (final s in network.data.services) if (s.closed) s.id}), anyOf(isEmpty, {'s_toyama_tram_6'}));
    expect({for (final s in network.data.services) if (s.closed) s.id}.difference(rings), isEmpty);
    expect(bad, isEmpty);
    expect(empty, isEmpty);
    expect(sided, {'n_kairakuen', 'n_nakamachi', 'n_showamachidori'});
  }, skip: skip, timeout: const Timeout(Duration(minutes: 15)));

  test('운휴 구간이 든 날에도 계통의 역이 모두 나온다: 2011~2020년 常磐線의 日暮里–岩沼', () {
    final splitter = ServiceSplitter(network);
    final item = service('s_joban');
    for (final date in const ['2011-06-01', '2017-06-01', '2020-01-01']) {
      final day = DateSpan.parse(date);
      final nodes = [for (final stop in splitter.halts(item, day)) stop.node];
      expect(nodes, containsAllInOrder(['n_nippori', 'n_mito', 'n_iwaki', 'n_iwanuma']), reason: date);
      final stops = splitter.stops(item, day);
      ServiceStop at(String node) => stops.firstWhere((s) => s.node == node);
      final legs = splitter.legs(item, stops, at('n_nippori'), at('n_mito'), date: day, lineName: (id) => id, nodeName: (id) => id)!;
      final derived = RideInterpreter(network).ride(Ride.draft(legs: legs, dateInput: date));
      expect((legs.single.routeId.value, derived.status, derived.date), ('r_joban_line', ResolveStatus.ok, date));
    }
  }, skip: skip);

  test('고리는 판의 성질이다: 京都市電 11系統은 1952~1961년에만 고리이고, 마지막 판은 어느 두 정류장이든 두 방향으로 기록할 수 있다', () {
    final splitter = ServiceSplitter(network);
    bool ring(String id, int edition) {
      final item = service(id);
      return splitter.loops(item, splitter.stops(item, null, edition: item.editions[edition]));
    }

    expect([for (var k = 0; k < 3; k++) ring('s_kyoto_city_tram_11', k)], [false, true, false]);
    expect([for (var k = 0; k < 3; k++) ring('s_kyoto_city_tram_17', k)], [false, false, true]);
    expect([for (var k = 0; k < 6; k++) ring('s_meijo_loop', k)], [false, false, false, false, false, true]);
    final item = service('s_kyoto_city_tram_11');
    final stops = splitter.stops(item, null);
    var pairs = 0;
    for (final a in stops) {
      for (final b in stops) {
        if (a.node == b.node) continue;
        for (final up in const [true, false]) {
          expect(splitter.legs(item, stops, a, b, date: null, up: up, lineName: (id) => id, nodeName: (node) => node), isNotNull,
              reason: '${a.node}~${b.node} $up');
        }
        pairs++;
      }
    }
    expect(pairs, 650);
  }, skip: skip);

  test('한 방향 칸을 지나는 계통은 다니는 쪽으로 돌아가고, 고리가 되기 전 판은 고리로 돌지 않는다', () {
    final splitter = ServiceSplitter(network);
    List<String> way(String id, String? day, String from, String to, {bool up = true}) {
      final date = day == null ? null : DateSpan.parse(day);
      final stops = splitter.stops(service(id), date);
      ServiceStop at(String node) => stops.lastWhere((s) => s.node == node);
      return [
        for (final leg in splitter.legs(service(id), stops, at(from), at(to),
            date: date, up: up, lineName: (x) => x, nodeName: (x) => x)!)
          '${leg.routeId.value} ${leg.fromNode.value} ${leg.toNode.value}',
      ];
    }

    List<bool> turns(String id, String? day) {
      final date = day == null ? null : DateSpan.parse(day);
      return splitter.turns(service(id), splitter.stops(service(id), date), date);
    }

    // 富山都心線은 丸の内→西町 한 방향이라 3系統은 거꾸로 돌지 않는다
    expect(turns('s_toyama_tram_3', null), [true]);
    expect(way('s_toyama_tram_3', null, 'n_marunouchi_toyama_chiho', 'n_nishicho', up: false),
        ['r_tramway_toyama_city_center_line n_marunouchi_toyama_chiho n_nishicho']);
    // 岩瀬浜에서 6系統을 타면 富山駅·丸の内를 지나 都心線으로 들어간다
    expect(way('s_toyama_tram_6', null, 'n_iwasehama', 'n_grand_plaza_mae').last,
        'r_tramway_toyama_city_center_line n_marunouchi_toyama_chiho n_grand_plaza_mae');
    // 大阪港에서는 天保山桟橋 쪽으로만 나온다(1921-06-08부터)
    expect(way('s_osaka_city_tram_21', '1959-12-31', 'n_osakako_osaka_city', 'n_nodahanshindenshamae').take(2), [
      'r_chikkokitakaigandori_line n_osakako_osaka_city n_sanjodori_4_chome',
      'r_chikko_line_osaka_city n_sanjodori_4_chome n_kujoshimmichi',
    ]);
    expect(turns('s_yamanote_loop', null), [true, false]);
    // 名城線은 2004-10-06에 고리가 되었다. 그 앞의 판은 한 줄이다
    expect(turns('s_meijo_loop', '2005-01-01'), [true, false]);
    expect(turns('s_meijo_loop', '1980-01-01'), [true]);
    expect(way('s_meijo_loop', '1980-01-01', 'n_ozone_nagoya_city', 'n_nagoyako', up: false), isNotEmpty);
  }, skip: skip);
}
