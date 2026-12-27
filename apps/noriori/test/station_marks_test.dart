import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/features/record/controller/journey_display.dart' show routeMarksProvider;
import 'package:noriori/features/record/controller/line_search_controller.dart';
import 'package:noriori/features/record/controller/station_detail_controller.dart';
import 'package:noriori/features/record/ui/station_lines.dart';
import 'package:noriori/features/record/ui/station_number_mark.dart';

import 'real_pack_rig.dart';
import 'station_rig.dart';

/// 역 상세의 노선·계통 줄에 다는 기호를 실제 판으로 본다 (DESIGN §8.4). 찾기의 역 줄과 같은 기호여야 한다.
void main() {
  late RealPack rig;
  setUpAll(() async {
    if (noPack == null) rig = await RealPack.open();
  });
  tearDownAll(() async {
    if (noPack == null) await rig.close();
  });

  /// 역 [node]의 화면에서 줄마다 단 기호.
  Future<void> open(WidgetTester tester, String node, void Function(List<StationNumberMark> Function(String key) marksOf) body) async {
    final app = await pumpStationApp(tester, rig, size: const Size(390, 3000));
    try {
      unawaited(app.router.push<void>('/station/$node'));
      await app.settle();
      body((key) => tester
          .widgetList<StationNumberMark>(find.descendant(
              of: find.descendant(of: find.byType(StationLineList), matching: find.byKey(ValueKey(key))), matching: find.byType(StationNumberMark)))
          .toList());
    } finally {
      await app.close();
    }
  }

  for (final (node, line, name) in const [
    ('n_sakudaira', 'l_hokuriku_shinkansen', '사쿠다이라'),
    ('n_kanazawa', 'l_hokuriku_shinkansen', '카나자와'),
    ('n_tottori', 'l_sanin_main_line', '돗토리'),
    ('n_matsue', 'l_sanin_main_line', '마츠에'),
  ]) {
    testWidgets('$name: 노선의 구간 기호를 그림으로 단다', skip: noPack != null, (tester) async {
      await open(tester, node, (marksOf) {
        final marks = marksOf('station-line-$line');
        expect(marks, isNotEmpty);
        expect(marks.every((mark) => mark.mark?.emblem != null && mark.mark!.isSection), isTrue, reason: '${[for (final mark in marks) mark.mark?.emblem?.id]}');
      });
    });
  }

  testWidgets('오카야마: 만나는 두 구간의 기호 S와 W를 둘 다 단다', skip: noPack != null, (tester) async {
    await open(tester, 'n_okayama', (marksOf) {
      expect({for (final mark in marksOf('station-line-l_sanyo_main_line')) mark.mark?.code}, {'S', 'W'});
    });
  });

  testWidgets('노선의 번호를 빌린 계통은 숫자만 빌리고 제 기호와 색을 단다', skip: noPack != null, (tester) async {
    for (final (node, service) in const [
      ('n_namba_nankai', 's_nankai_koya'),
      ('n_osaka_umeda_hankyu', 's_hankyu_kyoto'),
      ('n_dentetsu_toyama', 's_tateyama_dentetsu_toyama_tateyama'),
    ]) {
      final container = rig.container();
      final (own, hue) = (await tester.runAsync(() async {
        final table = await container.read(routeMarksProvider.future);
        final day = container.read(todayProvider);
        return (table.marksAt(service, rig.network.stationNodes(node), day: day).first, table.hues.service(service, day: day));
      }))!;
      container.dispose();
      await open(tester, node, (marksOf) {
        final rows = [
          for (final element in find
              .byWidgetPredicate((widget) => switch (widget.key) {
                    ValueKey<String>(:final value) => value.startsWith('station-service-') && value.endsWith('-$service'),
                    _ => false,
                  })
              .evaluate())
            ...marksOf((element.widget.key! as ValueKey<String>).value),
        ];
        expect(rows, isNotEmpty, reason: node);
        for (final mark in rows) {
          expect(mark.mark?.emblem?.id, own.emblem?.id, reason: '$node ${mark.number?.symbol}');
          if (hue != null) expect(mark.color, hue, reason: node);
        }
      });
    }
  });

  test('찾기의 역 줄에 구간 기호가 있으면 역 상세의 그 노선 줄에도 있다', skip: noPack, timeout: const Timeout(Duration(minutes: 5)), () async {
    final container = rig.container();
    addTearDown(container.dispose);
    final table = await container.read(routeMarksProvider.future);
    final day = container.read(todayProvider);
    final network = rig.network;
    final linesAt = <String, Set<String>>{};
    for (final route in network.routes.values) {
      for (final stop in network.stops(route.id)) {
        if (network.isShown(stop.node)) (linesAt[network.groupOf(stop.node)] ??= {}).add(route.lineId);
      }
    }
    var seen = 0;
    final missing = <String>[];
    final units = <String>{};
    for (final node in network.data.publicNodes) {
      final nodes = network.stationNodes(node);
      if (!units.add(network.groupOf(node))) continue;
      final lines = {
        for (final line in linesAt[network.groupOf(node)] ?? const <String>{})
          if (table.sectionsAt(line, nodes, day: day).any((row) => row.hasMark)) line,
      };
      if (lines.isEmpty) continue;
      final detail = await container.read(stationDetailProvider(StationTarget(node)).future);
      for (final row in detail!.rows) {
        if (!lines.contains(row.lineId) || !row.running) continue;
        final badges = await container.read(stationBadgesProvider((node: node, lineId: row.lineId, dim: false)).future);
        final own = {for (final badge in badges) if (badge.id.startsWith('${row.lineId}:') || badge.id == row.lineId) ?badge.emblem?.id};
        final shown = {for (final symbol in detail.marks[row.lineId] ?? const <StationSymbol>[]) ?symbol.mark.emblem?.id};
        if (!shown.containsAll(own)) missing.add('$node ${row.lineId}: $own ≠ $shown');
        seen++;
      }
    }
    expect(missing, isEmpty);
    expect(seen, greaterThan(280));
  });
}
