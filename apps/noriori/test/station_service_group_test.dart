import 'dart:math' show min;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show AsyncLoading;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart' show scoreTableProvider;
import 'package:noriori/app/spotlight_provider.dart';
import 'package:noriori/app/theme/tokens.dart';
import 'package:noriori/app/widgets/tap_semantics.dart';
import 'package:noriori/features/record/controller/station_detail_controller.dart';
import 'package:noriori/features/record/ui/station_lines.dart';
import 'package:noriori/features/record/ui/station_number_mark.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';

import 'real_pack_rig.dart';
import 'station_rig.dart';
import 'train_rig.dart';
import 'whole_words.dart';

// 역 상세의 노선 묶음: 노선 밑의 운행 계통 줄기, 합친 줄의 말, 오른쪽 두 단추 (DESIGN §8.4). 실제 판으로 돈다.

void main() {
  late RealPack rig;
  setUpAll(() async {
    await loadAppFont();
    if (noPack == null) rig = await RealPack.open();
  });
  tearDownAll(() async {
    if (noPack == null) await rig.close();
  });

  Future<void> at(WidgetTester tester, String node, Future<void> Function(StationApp app) body, {AppLocale locale = AppLocale.ko, double width = 390, double scale = 1}) =>
      openAt(tester, rig, '/station/$node', body, locale: locale, size: Size(width, 3000), scale: scale);

  Finder line(String id) => keyed('station-line-$id');
  Finder inside(Finder row, Finder what) => find.descendant(of: row, matching: what);
  StationDetail detailOf(WidgetTester tester) => tester.widget<StationLineList>(find.byType(StationLineList)).detail;

  for (final locale in AppLocale.values) {
    testWidgets('운행 계통 묶음: 세로 줄기 바로 옆에 제목이 붙고, 가는 선은 묶음 사이에만 있다 (${locale.languageCode})', skip: noPack != null, (tester) async {
      await at(tester, 'n_kyoto', locale: locale, (app) async {
        final t = locale.buildSync();
        final group = keyed('station-services-l_tokaido_main_line');
        final stem = tester.getRect(inside(group, keyed('station-services-stem')));
        expect((stem.width, stem.center.dx), (2, 9));
        final row = detailOf(tester).rows.firstWhere((row) => row.lineId == 'l_tokaido_main_line');
        expect(row.children.length, greaterThan(1));
        final label = inside(group, find.text(t.station.services(n: row.children.length)));
        final heading = tester.getRect(label);
        expect(heading.left, inInclusiveRange(18, 20), reason: '줄기 바로 옆이다');
        expect(heading.top - stem.top, inInclusiveRange(-4, 4), reason: '줄기 위 끝이다');
        // 줄기는 첫 계통부터 마지막 계통까지 잇는다
        final rows = [for (final child in row.children) tester.getRect(keyed('station-service-l_tokaido_main_line-${child.serviceId}'))];
        expect(stem.top, lessThan(rows.first.top));
        expect(stem.bottom, greaterThan(rows.last.bottom - 14));
        // 한 노선 묶음 안에는 가는 선이 없다
        final whole = tester.getRect(line('l_tokaido_main_line')).expandToInclude(tester.getRect(group));
        for (final divider in find.descendant(of: find.byType(StationLineList), matching: find.byType(Divider)).evaluate()) {
          final y = tester.getCenter(find.byElementPredicate((e) => e == divider)).dy;
          expect(y > whole.top + 1 && y < whole.bottom - 1, isFalse);
        }
        expect(tester.takeException(), isNull);
      });
    });
  }

  testWidgets('계통 줄: 기호는 작고 12dp 안으로 들며, 이름은 노선 이름과 한 세로줄에 선다. 화면 읽기에는 줄마다 「운행 계통」이 든다', skip: noPack != null, (tester) async {
    await at(tester, 'n_kyoto', (app) async {
      final t = AppLocale.ko.buildSync();
      final handle = tester.ensureSemantics();
      final detail = detailOf(tester);
      final names = <double>{}, parents = <double>{};
      for (final row in detail.rows) {
        for (final child in row.children) {
          final at = keyed('station-service-${row.lineId}-${child.serviceId}');
          final mark = inside(at, find.byType(StationNumberMark)).first;
          expect(tester.widget<StationNumberMark>(mark).size, NumberSize.transfer);
          expect(tester.getRect(mark).left, moreOrLessEquals(stationGutter + 12, epsilon: .5));
          final name = inside(at, shown(detail.serviceNames[child.serviceId]!, exact: true)).first;
          names.add(tester.getRect(name).left);
          final style = tester.widget<Text>(name).style!;
          expect((style.fontSize, style.fontWeight, style.color), (15, FontWeight.w400, AppTokens.light.text));
          expect(tester.getSemantics(inside(at, find.byType(TapSemantics))).label, contains(t.service.kind), reason: child.serviceId);
          // 계통 줄에는 노선 상세 단추가 없고 지도 단추만 있다
          expect(inside(at, find.byType(IconButton)), findsOneWidget);
        }
        if (!row.header) parents.add(tester.getRect(inside(line(row.lineId), shown(detail.lineNames[row.lineId]!, exact: true)).first).left);
      }
      expect({...names, ...parents}, hasLength(1), reason: '모든 이름이 한 세로줄이다');
      handle.dispose();
    });
  });

  testWidgets('노선 줄: 완주율이 둘째 줄 맨 앞이고 오른쪽에 노선 상세·지도 단추가 48dp로 나란하다', skip: noPack != null, (tester) async {
    for (final scale in const [1.0, 1.2]) {
      await at(tester, 'n_kyoto', width: 320, scale: scale, (app) async {
        final t = AppLocale.ko.buildSync();
        for (final id in const ['l_sanin_main_line', 'l_nara_line']) {
          final row = line(id), name = detailOf(tester).lineNames[id]!;
          final info = tester.getRect(inside(row, find.ancestor(of: find.byTooltip(t.mapSheet.lineInfo(line: name)), matching: find.byType(IconButton))));
          final map = tester.getRect(inside(row, find.ancestor(of: find.byTooltip(t.spotlight.mapOf(name: name)), matching: find.byType(IconButton))));
          expect((info.size, map.size), (const Size(48, 48), const Size(48, 48)), reason: id);
          expect((info.right, 320 - map.right, info.top), (map.left, 4, map.top), reason: id);
          for (final text in inside(row, find.byType(Text)).evaluate()) {
            final box = tester.getRect(find.byElementPredicate((e) => e == text));
            expect(box.overlaps(info) || box.overlaps(map), isFalse, reason: '$id ${(text.widget as Text).data}');
          }
          expect(inside(row, shown('0% · ${t.service.kind}')), findsOneWidget, reason: id);
        }
      });
    }
  });

  for (final (locale, sagano, nara) in const [
    (AppLocale.ko, '0% · 운행 계통 사가노선', '0% · 운행 계통 교토–나라'),
    (AppLocale.ja, '0% · 運転系統 嵯峨野線', '0% · 運転系統 京都–奈良'),
    (AppLocale.en, '0% · Runs as Sagano Line', '0% · Kyōto–Nara service'),
  ]) {
    testWidgets('합친 줄의 말: 다른 이름이면 그 이름, 구간만 다르면 구간만 적는다 (${locale.languageCode})', skip: noPack != null, (tester) async {
      await at(tester, 'n_kyoto', locale: locale, (app) async {
        expect(inside(line('l_sanin_main_line'), shown(sagano, exact: true)), findsOneWidget);
        expect(inside(line('l_nara_line'), shown(nara, exact: true)), findsOneWidget);
      });
    });
  }

  testWidgets('지도 단추의 대상은 줄을 눌렀을 때와 같다. 닫힌 노선은 이 역에 서던 마지막 날의 모습이고 완주율이 없다', skip: noPack != null, (tester) async {
    await at(tester, 'n_shinjuku', (app) async {
      Future<MapSpotlightTarget> open(Finder row) async {
        await tester.tap(inside(row, find.byIcon(Icons.map_outlined)));
        await app.settle(40);
        final target = app.container.read(spotlightProvider)!;
        await tester.tap(keyed('spotlight-close'));
        await app.settle(40);
        return target;
      }

      final merged = detailOf(tester).rows.firstWhere((row) => row.lineId == 'l_yamanote_line');
      expect(merged.opensService, isTrue);
      expect((await open(line('l_yamanote_line'))).ref, const SpotService('s_yamanote_loop'));
      expect((await open(keyed('station-service-l_yamanote_line-s_saikyo'))).ref, const SpotService('s_saikyo'));
    });
    await at(tester, 'n_mashike', (app) async {
      final row = detailOf(tester).rows.single;
      expect(row.running, isFalse);
      final note = inside(line(row.lineId), find.textContaining('~2016'));
      expect(tester.widget<Text>(note).data, isNot(anyOf(contains('%'), startsWith('·'))));
      await tester.tap(inside(line(row.lineId), find.byIcon(Icons.map_outlined)));
      await app.settle(40);
      final target = app.container.read(spotlightProvider)!;
      expect(target.day, DateSpan.parse(row.lastDay!));
      expect(target.anchorNodeId, 'n_mashike');
      // 지금은 없는 역이지만 그날의 노선에서는 끝 역이다
      final shape = app.container.read(spotlightShapeProvider).value!;
      expect(shape.anchorRole, AnchorRole.stop);
      expect(shape.active.edges, isNotEmpty);
    });
  });

  testWidgets('다니는 노선의 줄은 완주율을 읽기 전에도 높이가 같다', skip: noPack != null, (tester) async {
    Future<List<(String, Size)>> sizes(List<Override> overrides, {required bool scored}) async {
      late List<(String, Size)> found;
      await openAt(tester, rig, '/station/n_kyoto', size: const Size(390, 3000), overrides: overrides, (app) async {
        expect(shown('0%').evaluate().isNotEmpty, scored);
        found = [for (final row in detailOf(tester).rows) (row.lineId, tester.getSize(line(row.lineId)))];
      });
      return found;
    }

    final waiting = await sizes([scoreTableProvider.overrideWith((ref, basis) => const AsyncLoading())], scored: false);
    expect(waiting, await sizes(const [], scored: true));
    expect({for (final (id, size) in waiting) if (id != 'l_tokaido_main_line') size.height}.reduce(min), greaterThanOrEqualTo(76), reason: '머리글만인 노선을 뺀 가장 낮은 줄');
  });
}
