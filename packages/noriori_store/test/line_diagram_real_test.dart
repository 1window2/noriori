import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'support.dart';

/// 노선 상세 그림은 그 계통에 서는 역만 그린다. 판이 없으면 건너뛴다.
void main() {
  final master = File('../../build/master.sqlite');
  final skip = needsPack([master], '판이 없다');
  late Network network;
  late UserDb db;

  setUpAll(() async {
    if (skip != null) return;
    db = UserDb(openDirect(File(':memory:')));
    await db.customStatement("ATTACH 'file:${master.absolute.path}?mode=ro&immutable=1' AS master");
    network = Network(await NetworkReader(db).read());
  });
  tearDownAll(() async {
    if (skip == null) await db.close();
  });
  const today = '2026-12-13';
  RouteDiagram routeOf(LineDiagram diagram, String id) => diagram.routes.firstWhere((r) => r.routeId == id);
  Map<String, double?> kms(RouteDiagram route) => {for (final s in route.stops) s.node: s.kmCum};

  test('지나가기만 하는 폐역은 그 계통 그림에 없다 (筑豊電鉄 계통의 黒崎車庫前: 北九州線 시절 1999 폐지)', () {
    Set<String> nodesOf(String lineId) => {
          for (final route in lineDiagram(network, lineId, hits: const {}, today: '2026-11-14').routes)
            for (final stop in route.stops) stop.node,
        };
    expect(nodesOf('l_chikuho_electric_railroad'), isNot(contains('n_kurosakishakomae')));
    expect(nodesOf('l_chikuho_electric_railroad'), containsAll(['n_kurosaki_ekimae', 'n_nishi_kurosaki', 'n_kumanishi']));
    expect(nodesOf('l_kitakyushu_line'), contains('n_kurosakishakomae'));
  }, skip: skip);

  test('足尾線: 승계 켬에서 머리·띠·계통이 모두 노선별 집계(7.0 km)를 따르고, わたらせ渓谷線으로 넘어간 본선은 그 노선으로 안내한다 (10-2회차 D2)', () {
    final table = scoreTable(network, hits: const {}, basis: const BasisAllTime(), carryover: true, today: today).byLine;
    final on = lineDiagram(network, 'l_ashio_line', hits: const {}, today: today);
    expect(table['l_ashio_line']!.denMeters, 7000);
    expect(on.selfScore.denMeters, 7000);
    final strip = diagramStrip(network, on);
    expect(strip.totalMeters, 7000);
    expect((strip.startNode, strip.endNode), ('n_godo_watarase_keikoku', 'n_sori'));
    final main = routeOf(on, 'r_ashio_line');
    expect(main.successorLineId, 'l_watarase_keikoku_line');
    expect(main.allTime.denMeters, 0);
    // 구간은 그대로 그리고 고칠 수 있다(단위는 わたらせ渓谷線과 한 사슬)
    expect(main.sections.every((s) => s.editable && !s.counted), isTrue);
    final old = routeOf(on, 'r_ashio_line_godo_ashio_sori');
    expect(old.successorLineId, isNull);
    expect(old.allTime.denMeters, 7000);
    // 승계 끔은 노선마다 따로라 51.1 km 그대로다
    final off = lineDiagram(network, 'l_ashio_line', hits: const {}, today: today, carryover: false);
    expect(off.selfScore.denMeters, 51100);
    expect(diagramStrip(network, off).totalMeters, 51100);
    expect(off.routes.every((r) => r.successorLineId == null), isTrue);
    // 전국: 승계 켬에서 집계에 드는 노선은 노선 상세의 진행률 분모가 집계를 넘지 않는다(넘긴 구간을 또 세지 않는다)
    for (final MapEntry(key: line, value: score) in table.entries) {
      final diagram = lineDiagram(network, line, hits: const {}, today: today);
      final owned = {for (final unit in network.data.units) if (unit.carryover && network.latestOwnersOf(carryover: true)[unit.n]?.lineId == line) unit.n};
      for (final route in diagram.routes) {
        for (final section in route.sections) {
          if (section.counted && section.units.isNotEmpty) expect(section.units.any(owned.contains), isTrue, reason: '$line ${route.routeId}');
        }
      }
      expect(score.denMeters, greaterThan(0), reason: line);
    }
  }, skip: skip);

  // 구간을 켜면 그 구간이 탄 것으로 보인다. 숨은 분기점에서 끝나거나(名鉄 枇杷島分岐点) 이관으로 단위가 갈린(JR 이관 노선) 구간이 켜도 안 탄 것으로
  // 남거나, 한쪽으로만 도는 노선·방향별 정류장이라 아예 켜지지 않던 것
  group('모든 노선에서 고칠 수 있는 구간은 켜면 탄 구간이 된다', () {
    for (final carryover in const [true, false]) {
      test('승계 ${carryover ? '켬' : '끔'}', () {
        final interpreter = RideInterpreter(network);
        final failed = <String>[], stuck = <String>[];
        var seen = 0;
        for (final line in {for (final route in network.routes.values) route.lineId}) {
          final hits = <int, String?>{};
          final before = lineDiagram(network, line, hits: const {}, today: today, carryover: carryover);
          for (final route in before.routes) {
            for (final section in route.sections) {
              if (!section.editable) continue;
              seen++;
              expect(section.ridden, isFalse);
              final made = sectionRide(network, section,
                  id: const RideId('s'), lineLabel: '', stationLabel: (_) => '', datasetVersion: '', deviceId: '', now: 1);
              if (made == null) {
                failed.add('${section.routeId} ${section.from}-${section.to}');
                continue;
              }
              for (final hit in interpreter.ride(made).edges) {
                hits[carryover ? hit.unitOn : hit.unitOff] = null;
              }
            }
          }
          final after = lineDiagram(network, line, hits: hits, today: today, carryover: carryover);
          for (final route in after.routes) {
            for (final section in route.sections) {
              if (section.editable && !section.ridden) stuck.add('${section.routeId} ${section.from}-${section.to}');
            }
          }
        }
        expect(seen, greaterThan(10000));
        expect((failed, stuck).toString(), '([], [])');
      }, skip: skip);
    }

    test('枇杷島分岐点에서 갈라지는 犬山線 첫 구간과 이관 노선 한 구간은 그 구간만 켜진다', () {
      final interpreter = RideInterpreter(network);
      for (final (line, node) in const [
        ('l_inuyama_line', 'n_biwajima_junction'),
        ('l_donan_isaribi_railway_line', 'n_kikonai'),
        ('l_disney_resort_line', 'n_resort_gateway'),
        ('l_nagasaki_tram_main_line', 'n_showamachidori'),
        ('l_tramway_main_line', 'n_nakamachi'),
      ]) {
        final sections = [
          for (final route in lineDiagram(network, line, hits: const {}, today: today).routes)
            for (final section in route.sections)
              if (section.editable && (section.from == node || section.to == node || network.edges[section.edges.first]!.from == node)) section,
        ];
        expect(sections, isNotEmpty, reason: line);
        for (final section in sections) {
          final made = sectionRide(network, section, id: const RideId('s'), lineLabel: '', stationLabel: (_) => '', datasetVersion: '', deviceId: '', now: 1);
          expect(made, isNotNull, reason: '$line ${section.from}-${section.to}');
          final hits = <int, String?>{for (final hit in interpreter.ride(made!).edges) hit.unitOn: null};
          expect(hits, isNotEmpty);
          final ridden = [
            for (final route in lineDiagram(network, line, hits: hits, today: today).routes)
              for (final other in route.sections)
                if (other.ridden) (other.from, other.to),
          ];
          expect(ridden, contains((section.from, section.to)), reason: line);
          expect(ridden, everyElement(anyOf((section.from, section.to), (section.to, section.from))), reason: line);
        }
      }
    }, skip: skip);
  });

  test('단독 보기의 주요 역 가중치는 지금 서는 노선만 세고, 고리 계통도 노선이다', () {
    Map<String, int> weights(String line) =>
        soloLine(network, lineDiagram(network, line, hits: const {}, today: today), hits: const {}).hubWeights;
    // 黒松内에서 갈라지던 寿都鉄道는 없어졌다
    expect(weights('l_hakodate_main_line').containsKey('n_kuromatsunai'), isFalse);
    // 蔵前는 浅草線과 大江戸線(고리 계통)이다
    expect(weights('l_asakusa_line')['n_kuramae'], 2);
  }, skip: skip);

  test('옛 선형의 km는 본선의 붙는 역 km에 맞춘다. 본선과 밖으로·너머로 뻗는 지선은 그대로다 (10-2회차 D2)', () {
    final senseki = lineDiagram(network, 'l_senseki_line', hits: const {}, today: today);
    // 仙台(地下)–仙台(旧): 계통 0.0–0.4 → 본선 仙台(旧) 0.9에 붙는다
    expect(kms(routeOf(senseki, 'r_senseki_line_sendai_underground_old')), {'n_sendai_senseki_underground': 0.5, 'n_sendai_senseki_old': 0.9});
    // 陸前大塚–陸前小野 옛 선형: 붙는 두 역은 본선 km, 사이 역은 陸前大塚에서 잰다
    expect(kms(routeOf(senseki, 'r_senseki_line_rikuzen_otsuka_rikuzen_ono')),
        {'n_rikuzen_otsuka': 30.8, 'n_tona_old': 32.4, 'n_nobiru_old': 34.0, 'n_rikuzen_ono': 36.0});
    // 본선은 계통 km 그대로다
    final main = routeOf(senseki, 'r_senseki_line');
    for (final s in main.stops) {
      expect(network.stops('r_senseki_line').any((st) => st.node == s.node && st.kmCum == s.kmCum), isTrue, reason: s.node);
    }
    // 足尾線 神土–沢入 옛 선형은 기록 화면의 접힌 줄(草木 30.3)과 같다
    expect(kms(routeOf(lineDiagram(network, 'l_ashio_line', hits: const {}, today: today), 'r_ashio_line_godo_ashio_sori')),
        {'n_godo_watarase_keikoku': 26.4, 'n_kusaki': 30.3, 'n_sori': 33.4});
    // 尼崎港線은 塚口·尼崎 너머 尼崎港까지 뻗는 지선이라 제 km다
    expect(kms(routeOf(lineDiagram(network, 'l_fukuchiyama_line', hits: const {}, today: today), 'r_fukuchiyama_line_tsukaguchi_amagasakiko'))['n_amagasakiko'], 4.6);
  }, skip: skip);

  test('전국: 노선 상세의 역 폐지 해는 기록 화면(선택기 행)과 같다 (10-2회차 D4)', () async {
    final builder = SelectorBuilder(network);
    var checked = 0;
    for (final line in {for (final r in network.routes.values) r.lineId}) {
      for (final route in lineDiagram(network, line, hits: const {}, today: today).routes) {
        final rows = {
          for (final row in builder.build(route.routeId, null, carryoverStops: network.data.carryoverStops[route.routeId] ?? const {})) row.node: row.closeYear,
        };
        for (final stop in route.stops) {
          if (!rows.containsKey(stop.node)) continue;
          checked++;
          expect(stop.closeYear, rows[stop.node], reason: '${route.routeId} ${stop.node}');
        }
      }
    }
    expect(checked, greaterThan(10000));
    // 격하된 신호장은 끝난 해가 없고(仁山), 이관된 역은 이어받은 노선에서 닫힌 해다(七尾線 能登三井 2001)
    DiagramStop at(String line, String route, String node) =>
        routeOf(lineDiagram(network, line, hits: const {}, today: today), route).stops.firstWhere((s) => s.node == node);
    expect(at('l_hakodate_main_line', 'r_hakodate_main_line', 'n_niyama').closeYear, isNull);
    expect(at('l_nanao_line', 'r_nanao_line', 'n_noto_mii').closeYear, '2001');
  }, skip: skip);

  test('승계 켬이면 국철 시대 폐역을 노선 상세에도 그리고, 옮긴 역의 옛 자리는 늘 그린다 (10-2회차 D4)', () {
    Set<String> nodes(String line, String route, {bool carryover = true}) =>
        {for (final s in routeOf(lineDiagram(network, line, hits: const {}, today: today, carryover: carryover), route).stops) s.node};
    expect(network.data.carryoverStops['r_furusato_ginga_line'], isNotEmpty);
    expect(nodes('l_furusato_ginga_line', 'r_furusato_ginga_line'), contains('n_sempoku'));
    expect(nodes('l_furusato_ginga_line', 'r_furusato_ginga_line', carryover: false), isNot(contains('n_sempoku')));
    // 옮긴 역의 옛 자리(仙石線 本塩釜(旧)·東塩釜(旧))는 날짜 없는 역대 그림이라 남는다
    expect(nodes('l_senseki_line', 'r_senseki_line'), containsAll(['n_hon_shiogama_old', 'n_higashi_shiogama_old', 'n_sendai_senseki_old']));
  }, skip: skip);

  test('나뉜 역의 0 km 칸: 다 탄 노선에 안 탄 칸이 남지 않고, 안 탔으면 그대로 안 탄 것이다', () {
    final zero = [
      for (final edge in network.edges.values)
        if (edge.meters == 0 && network.data.units.every((unit) => unit.edgeId != edge.id)) edge.id,
    ];
    expect(zero, isNotEmpty);
    final lines = {for (final attr in network.data.attrs) if (zero.contains(attr.edgeId)) attr.lineId};
    final all = <int, String?>{for (final unit in network.data.units) unit.n: null};
    var seen = 0;
    for (final line in lines) {
      for (final carryover in [true, false]) {
        final done = lineDiagram(network, line, hits: all, today: today, carryover: carryover);
        for (final route in done.routes) {
          for (final section in route.sections) {
            expect(section.ridden, isTrue, reason: '$line ${section.from}–${section.to}');
            if (section.edges.every(zero.contains)) {
              seen++;
              expect((section.editable, section.meters), (false, 0));
            }
          }
        }
        expect(soloLine(network, done, hits: all, carryover: carryover).ridden, soloLine(network, done, hits: all, carryover: carryover).edges, reason: line);
        for (final route in lineDiagram(network, line, hits: const {}, today: today, carryover: carryover).routes) {
          expect(route.sections.any((section) => section.ridden), isFalse, reason: line);
        }
      }
    }
    expect(seen, greaterThan(0), reason: '0 km 칸만으로 된 구간이 노선 상세에 있다');
  }, skip: skip);

  test('분모 밖 계통의 진행률은 0 / 0이 아니라 자체 거리다 (仙台西港線 두 계통, 藤城線 같은 지선)', () {
    final nishiko = lineDiagram(network, 'l_sendai_rinkai_railway_nishiko_line', hits: const {}, today: today);
    expect(nishiko.routes, hasLength(2));
    for (final route in nishiko.routes) {
      expect((route.outside, route.allTime.denMeters, route.selfScore.denMeters), (true, 0, 2200), reason: route.routeId);
    }
    expect(routeOf(lineDiagram(network, 'l_hakodate_main_line', hits: const {}, today: today), 'r_fujishiro_line').outside, isTrue);
    // 전국: 탈 수 있는 구간이 있는 계통은 분모(현행·역대), 자체 거리, 넘어간 노선 가운데 하나를 늘 보인다
    final empty = <String>[];
    var outside = 0;
    for (final carryover in [true, false]) {
      for (final line in {for (final route in network.routes.values) route.lineId}) {
        for (final route in lineDiagram(network, line, hits: const {}, today: today, carryover: carryover).routes) {
          if (route.outside) outside++;
          if (route.sections.every((section) => !section.editable) || route.successorLineId != null) continue;
          if ((route.outside ? route.selfScore : route.allTime).denMeters == 0) empty.add('${route.routeId} (승계 $carryover)');
        }
      }
    }
    expect(empty, isEmpty);
    expect(outside, greaterThan(20));
  }, skip: skip);
}
