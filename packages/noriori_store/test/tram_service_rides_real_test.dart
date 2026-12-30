import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'support.dart';

/// 실제 판으로 본 노면전차 길찾기 (DESIGN §6.1): 계통이 서는 역끼리는 환승 없이 이어지고, 계통이 서지 않는 역·방향은 이어지지 않는다.
void main() {
  final master = File('../../build/master.sqlite');
  final names = File('../../build/names.sqlite');
  final skip = needsPack([master, names], '판이 없다');
  const today = '2026-12-29';
  final day = DateSpan.parse(today);

  late UserDb db;
  late Network network;
  late Set<String> oneWayStops;

  setUpAll(() async {
    if (skip != null) return;
    db = UserDb(openDirect(File(':memory:')));
    await db.customStatement("ATTACH 'file:${master.absolute.path}?mode=ro&immutable=1' AS master");
    await db.customStatement("ATTACH 'file:${names.absolute.path}?mode=ro&immutable=1' AS names");
    network = Network(await NetworkReader(db).read());
    oneWayStops = {
      for (final row in network.data.stopDirections)
        if (stateOfPeriod(day, row.period) == PeriodState.yes) row.node,
    };
  });

  tearDownAll(() async {
    if (skip == null) await db.close();
  });

  Journey go(String from, String to) => planJourney(network, from, to, date: day, today: today) as Journey;
  List<String> legs(Journey journey) => [for (final leg in journey.legs) '${leg.routeId}:${leg.from}>${leg.to}'];
  bool turned(Journey journey) => journey.viaSplits.any((split) => split.turned);

  test('노면전차가 드는 모든 현행 계통: 서는 역의 모든 쌍이 이어지고, 환승이 드는 것은 한 방향만 서는 역과 더 빠른 다른 길이 있는 쌍뿐이다', () {
    final splitter = ServiceSplitter(network);
    final seen = <String>{};
    final missing = <String>[];
    final changing = <String>[];
    for (final service in network.data.services) {
      final edition = splitter.edition(service, day);
      if (edition == null || !edition.parts.any((part) => network.data.lineTypes[network.routes[part.routeId]!.lineId] == 'tram')) continue;
      final stops = [for (final stop in splitter.stops(service, day, edition: edition)) if (stop.halts) stop.node];
      for (final from in stops) {
        for (final to in stops) {
          if (network.sameStation(from, to) || !seen.add('$from>$to')) continue;
          final found = planJourney(network, from, to, date: day, today: today);
          if (found is! Journey) {
            missing.add('${service.id} $from→$to');
          } else if (rankingTransfers(network, found) > 0 && !oneWayStops.contains(from) && !oneWayStops.contains(to)) {
            final choices = planJourneyChoices(network, from, to, date: day, today: today);
            if (!choices.all.any((choice) => rankingTransfers(network, choice.journey) == 0)) changing.add('${service.id} $from→$to ${legs(found)}');
          }
        }
      }
    }
    expect(seen.length, greaterThan(10000));
    expect(missing, isEmpty);
    expect(changing, isEmpty);
  }, skip: skip, timeout: const Timeout(Duration(minutes: 10)));

  test('松山 6号線: 松山市駅·南堀端 ↔ 本町은 환승 없이 西堀端을 지나쳐 가고, 다른 계통 손님은 한 번 갈아탄다', () {
    const honmachi = ['n_honmachi_3_chome', 'n_honmachi_6_chome'];
    for (final city in const ['n_matsuyama_city_iyotetsu_hanazono', 'n_minamihoribata']) {
      for (final north in honmachi) {
        for (final (from, to) in [(city, north), (north, city)]) {
          final journey = go(from, to);
          expect(rankingTransfers(network, journey), 0, reason: '$from→$to ${legs(journey)}');
          expect([for (final leg in journey.legs) leg.lineId], contains('l_honmachi_line'), reason: '$from→$to');
        }
      }
    }
    for (final (from, to) in const [('n_dogo_onsen', 'n_honmachi_3_chome'), ('n_honmachi_3_chome', 'n_dogo_onsen')]) {
      expect(rankingTransfers(network, go(from, to)), 1, reason: '$from→$to ${legs(go(from, to))}');
    }
    // 6号線은 西堀端에 서지 않는다: 거기서 本町線 열차를 타지 못한다
    final skipped = planJourney(network, 'n_nishihoribata', 'n_honmachi_3_chome', date: day, today: today);
    if (skipped is Journey) expect(rankingTransfers(network, skipped), greaterThan(0), reason: '${legs(skipped)}');
  }, skip: skip);

  /// 처음 값으로 본 경로의 역 수와 경계의 두 역 이음.
  (int, List<ServiceHop?>) countOf(String from, String to) {
    final journey = go(from, to);
    final hops = serviceHopsOf(network, journey);
    final calls = [
      for (var i = 0; i + 1 < journey.legs.length; i++)
        judgeBoundaryEarly(network, journey.legs[i], journey.legs[i + 1], day: journey.day, seam: journey.seamAt(i), via: journey.viaAt(i))!,
    ];
    final marks = legMarks(network, journey, calls);
    ServiceHop? hop(int i) => i < 0 || i >= hops.length ? null : hops[i];
    return (
      [for (var i = 0; i < marks.length; i++) legStops(network, journey, i, marks[i], before: hop(i - 1), after: hop(i)).stopCount].fold(0, (a, b) => a + b),
      hops,
    );
  }

  test('역 수: 松山 6号線은 어느 쪽으로 타도 6개 역(西堀端은 지나고 本町一丁目은 센다), 같은 역에서 이어지는 越後湯沢–直江津은 18개 역 그대로다', () {
    const city = 'n_matsuyama_city_iyotetsu_hanazono', north = 'n_honmachi_6_chome';
    for (final (from, to, hop) in const [(city, north, (haltsBefore: false, haltsAfter: true)), (north, city, (haltsBefore: true, haltsAfter: false))]) {
      final (count, hops) = countOf(from, to);
      expect((count, hops.nonNulls.single), (6, hop));
    }
    for (final (from, to) in const [('n_echigo_yuzawa', 'n_naoetsu'), ('n_naoetsu', 'n_echigo_yuzawa')]) {
      final (count, hops) = countOf(from, to);
      expect((count, hops.nonNulls.length), (18, 0));
    }
  }, skip: skip);

  test('운행 계통이 넘어가는 두 역은 전국에 西堀端–本町一丁目 하나다', () {
    final pairs = {
      for (final service in network.data.services)
        for (final edition in service.editions)
          for (final (p, q) in serviceJoints(service, edition))
            if (!network.sameStation(p.to, q.from)) '${service.id} ${p.to}>${q.from}',
    };
    expect(pairs, {'s_iyotetsu_6 n_nishihoribata>n_honmachi_1_chome'});
    expect(network.walkable('n_nishihoribata', 'n_honmachi_1_chome', null), isFalse);
  }, skip: skip);

  test('같은 역의 다른 노드로 이어지는 계통에는 환승이 붙지 않는다', () {
    for (final (from, to) in const [
      ('n_echigo_yuzawa', 'n_tokamachi_hokuetsu_express'), // 六日町
      ('n_uragawara', 'n_naoetsu'), // 犀潟
      ('n_mito_kashima_rinkai', 'n_kashima_jingu'), // 鹿島サッカースタジアム
      ('n_sekijujimae', 'n_washizuka_haribara'), // 田原町
      ('n_sendai_senseki', 'n_sendai_airport'), // 名取
    ]) {
      final journey = go(from, to);
      expect(rankingTransfers(network, journey), 0, reason: '$from→$to ${legs(journey)}');
    }
  }, skip: skip);

  // 새 계통이 이런 이음을 달고 들어와도 손으로 사례를 더할 것 없이 여기서 본다
  test('두 부분이 다른 노드에서 만나는 모든 현행 계통: 이음의 바로 앞뒤 정차역끼리 환승이 없다', () {
    final splitter = ServiceSplitter(network);
    final joints = <String>[];
    final changing = <String>[];
    for (final service in network.data.services) {
      final edition = splitter.edition(service, day);
      if (edition == null) continue;
      for (var k = 0; k + 1 < edition.parts.length; k++) {
        final before = edition.parts[k];
        final after = edition.parts[k + 1];
        if (before.to == after.from || before.routeId == after.routeId) continue;
        joints.add('${service.id} ${before.to}/${after.from}');
        // 이음에 가장 가까운, 앞 부분과 뒤 부분의 정차역(이음 역 자신은 뺀다)
        final stops = [for (final stop in splitter.stops(service, day, edition: edition)) if (stop.halts) stop.node];
        final ahead = {for (final stop in network.stops(after.routeId)) stop.node};
        final cut = stops.indexWhere((node) => ahead.contains(node) && !network.sameStation(node, before.to));
        final from = stops.sublist(0, cut).lastWhere((node) => !network.sameStation(node, before.to) && !network.sameStation(node, after.from));
        for (final (a, b) in [(from, stops[cut]), (stops[cut], from)]) {
          final journey = go(a, b);
          if (rankingTransfers(network, journey) > 0) changing.add('${service.id} $a→$b ${legs(journey)}');
        }
      }
    }
    expect(joints.length, greaterThanOrEqualTo(6));
    expect(changing, isEmpty);
  }, skip: skip);

  test('한 방향만 서는 정류장: 長崎 昭和町通과 富山 中町（西町北）은 바로 옆 역에서만 되돌아온다', () {
    double metres(Journey journey) => journey.legs.fold(0, (sum, leg) => sum + leg.meters);
    // 서는 방향(赤迫 쪽)은 그대로 간다
    final straight = go('n_wakabamachi', 'n_showamachidori');
    expect(rankingTransfers(network, straight), 0, reason: '${legs(straight)}');
    for (final from in const ['n_akasako', 'n_sumiyoshi_nagasaki_tram_akasako_branch']) {
      final journey = go(from, 'n_showamachidori');
      expect(turned(journey), isTrue, reason: '${legs(journey)}');
      expect(rankingTransfers(network, journey), 1, reason: '${legs(journey)}');
      // 바로 다음 역 千歳町까지 갔다가 한 칸 되돌아온다. 市役所를 도는 우회가 아니다
      expect(metres(journey) - metres(go(from, 'n_chitosemachi_nagasaki_tram')), lessThan(500), reason: '${legs(journey)}');
    }
    for (final (from, to) in const [('n_nakamachi', 'n_toyamaeki_toyama_chiho'), ('n_toyamaeki_toyama_chiho', 'n_nakamachi')]) {
      expect(planJourney(network, from, to, date: day, today: today), isA<Journey>(), reason: '$from→$to');
    }
  }, skip: skip);

  test('福井鉄道 福武線: 철도 구간은 철도 속도라 같은 노선 안의 길이 武生으로 되돌아가지 않는다', () {
    final route = network.routes.values.singleWhere((route) => route.id == 'r_fukubu_line');
    final stops = {
      for (final stop in network.stops(route.id))
        if (stop.isStop && stateOfPeriod(day, stop.period) == PeriodState.yes) stop.node,
    }.toList();
    expect(stops.length, greaterThan(20));
    final away = <String>[];
    for (final from in stops) {
      for (final to in stops) {
        if (from == to) continue;
        final journey = go(from, to);
        if (journey.legs.any((leg) => leg.lineId != route.lineId)) away.add('$from→$to ${legs(journey)}');
      }
    }
    expect(away, isEmpty);
  }, skip: skip);
}
