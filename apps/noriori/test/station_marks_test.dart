import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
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

  testWidgets('노선·계통 줄의 정보와 지도 단추는 48dp가 다 줄 안에 있어 위아래 끝까지 눌린다', skip: noPack != null, (tester) async {
    for (final node in const ['n_kyoto', 'n_fukagawa', 'n_shinjuku']) {
      await open(tester, node, (_) {
        final buttons = find.descendant(of: find.byType(StationLineList), matching: find.byType(IconButton));
        expect(buttons, findsWidgets, reason: node);
        for (final element in buttons.evaluate()) {
          final box = element.renderObject! as RenderBox, rect = box.localToGlobal(Offset.zero) & box.size;
          expect(rect.size, const Size(48, 48), reason: node);
          for (final at in [rect.topCenter + const Offset(0, 1), rect.bottomCenter - const Offset(0, 1)]) {
            expect(tester.hitTestOnBinding(at).path.any((entry) => entry.target == box), isTrue, reason: '$node $at');
          }
        }
      });
    }
  });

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

  test('빌린 번호가 색 네모뿐이면 네모와 띠가 한 색이고, 기호 그림이 있는 빌린 번호는 회사의 그림 그대로다', skip: noPack, timeout: const Timeout(Duration(minutes: 15)), () async {
    final container = rig.container();
    addTearDown(container.dispose);
    final units = <String>{};
    final apart = <String>[];
    final strips = <String, Set<int?>>{};
    var recoloured = 0; // 번호 제 노선의 색이면 띠와 어긋났을 네모
    var kept = 0; // 띠와 색이 달라도 회사의 그림 그대로인 번호
    for (final node in rig.network.data.publicNodes) {
      if (!units.add(rig.network.groupOf(node))) continue;
      final detail = (await container.read(stationDetailProvider(StationTarget(node)).future))!;
      for (final look in StationLineList(detail: detail).looks) {
        if (node == 'n_hakata') (strips[look.line] ??= {}).add(look.strip);
        if (look.borrower == null) continue;
        for (final mark in look.marks) {
          final face = detail.faces[mark.number]!;
          if (face.mark == null) {
            if (face.color != look.strip) recoloured++;
            if (mark.color != look.strip) apart.add('$node ${look.line} ${look.borrower} ${mark.number!.text}: ${mark.color} ≠ ${look.strip}');
          } else {
            if (mark.color != look.strip) kept++;
            expect(mark.mark?.emblem != null || mark.mark?.code != null, isTrue, reason: '$node ${mark.number!.text}');
            // 제 기호의 글자가 같은 계통(難波 NK·梅田 HK)이 아니면 그림도 색도 번호의 것이다
            if (mark.mark == face.mark) expect({face.color, look.strip}, contains(mark.color), reason: '$node ${mark.number!.text}');
          }
        }
      }
    }
    expect(apart, isEmpty, reason: '${apart.length}줄');
    // 판 2026-12-29.6에서 175와 359. 데이터 판마다 조금 움직이므로 견줄 줄이 사라지지 않았는지만 본다
    expect(recoloured, greaterThan(100));
    expect(kept, greaterThan(300));
    // 博多: 鹿児島本線은 빨강, 篠栗線과 그 위의 福北ゆたか線은 노랑
    expect(strips['l_kagoshima_main_line'], isNot(strips['l_sasaguri_line']));
  });
}
