import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/theme/tokens.dart';
import 'package:noriori/features/record/ui/hue_fade.dart';
import 'package:noriori/features/record/ui/line_mark.dart';
import 'package:noriori/features/record/ui/route_strip.dart';

import 'real_pack_rig.dart';

/// 노선을 그리는 선의 테두리: 어두운 화면에서 바탕과 거의 같은 색에만 두른다(docs/rules/line-colour.md 「화면」).
const _near = {'熊本 田崎線': 0x232927, '伊予鉄 本町線': 0x231F20, '広島電鉄': 0x44403F, '真岡線': 0x003149, '大井川本線': 0x1B2A51};
const _dark = {'相鉄': 0x041452, '東京モノレール': 0x002A74, 'わたらせ': 0x651327};

void main() {
  AppTokens tokens(Brightness brightness) => appTheme(brightness).extension<AppTokens>()!;

  test('어두운 화면에서 바탕과 거의 같은 5색에만 테두리가 있고, 밝은 화면에는 없다', () {
    for (final MapEntry(key: name, value: rgb) in {..._near, ..._dark}.entries) {
      final color = colorOfHex(rgb)!;
      expect(lineEdgeFor(color, tokens(Brightness.dark)) != null, _near.containsKey(name), reason: name);
      expect(lineEdgeFor(color, tokens(Brightness.light)), isNull, reason: name);
    }
    // 밝은 바탕과 거의 같은 색도 밝은 화면에서는 그대로다
    expect(lineEdgeFor(tokens(Brightness.light).paper, tokens(Brightness.light)), isNull);
    expect(colorDistance(const Color(0xFF232927), const Color(0xFF232830)), closeTo(7.1, 0.1));
    expect(colorDistance(const Color(0xFF003149), const Color(0xFF232830)), closeTo(14.3, 0.1));
    expect(colorDistance(const Color(0xFF1B2A51), const Color(0xFF232830)), closeTo(21.5, 0.1));
  });

  test('실제 판의 색 가운데 테두리가 드는 것은 정해 둔 것뿐이다', skip: noPack, () async {
    final rig = await RealPack.open();
    addTearDown(rig.close);
    Future<Map<int, Set<String>>> edged(String owner) async {
      final out = <int, Set<String>>{};
      final rows = await rig.session.db.customSelect('SELECT ${owner}_id AS id, hex FROM ${owner}_hue WHERE hex IS NOT NULL').get();
      for (final row in rows) {
        final rgb = int.parse(row.read<String>('hex'), radix: 16);
        if (lineEdgeFor(colorOfHex(rgb)!, tokens(Brightness.dark)) != null) (out[rgb] ??= {}).add(row.read<String>('id'));
      }
      return out;
    }

    final lines = await edged('line');
    expect(lines.keys.toSet(), _near.values.toSet());
    expect(lines[0x1B2A51], {'l_oigawa_main_line'});
    expect((await edged('service')).keys.toSet(), {0x232927, 0x231F20, 0x1F211F, 0x363738, 0x20211B, 0x191813, 0x0B0B08, 0x3E232B});
  });

  test('색이 바뀌는 띠에서는 그 토막만 테두리 색이 다르다', () {
    const other = Color(0xFFF77321);
    final hues = <HueBand>[(weight: 1, color: colorOfHex(_near['真岡線'])!), (weight: 1, color: other)];
    final edges = hueEdges(hues, tokens(Brightness.dark))!;
    expect(edges.first.color, isNot(hues.first.color));
    expect(edges.last.color, other);
    expect(hueEdges(hues, tokens(Brightness.light)), isNull);
  });

  for (final brightness in Brightness.values) {
    testWidgets('띠의 가장자리 (${brightness.name})', (tester) async {
      Future<(Color, Color)> pixels(int rgb) async {
        final key = GlobalKey();
        await tester.pumpWidget(MaterialApp(
          theme: appTheme(brightness),
          home: Align(
            alignment: Alignment.topLeft,
            child: RepaintBoundary(
              key: key,
              child: SizedBox(
                width: 100,
                child: RouteStrip(pieces: [StripPiece([(weight: 1, color: colorOfHex(rgb)!)])], cuts: const [], height: 8),
              ),
            ),
          ),
        ));
        await tester.pumpAndSettle();
        final image = await tester.runAsync(() => (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage());
        final data = (await tester.runAsync(() => image!.toByteData(format: ui.ImageByteFormat.rawStraightRgba)))!;
        Color at(int y) {
          final i = (y * image!.width + 50) * 4;
          return Color.fromARGB(255, data.getUint8(i), data.getUint8(i + 1), data.getUint8(i + 2));
        }

        final out = (at(0), at(4));
        image!.dispose();
        return out;
      }

      for (final MapEntry(key: name, value: rgb) in {..._near, ..._dark}.entries) {
        final (rim, middle) = await pixels(rgb);
        expect(middle, colorOfHex(rgb), reason: name);
        expect(rim != middle, brightness == Brightness.dark && _near.containsKey(name), reason: name);
      }
    });
  }
}
