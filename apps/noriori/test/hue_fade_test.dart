import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/features/record/ui/hue_fade.dart';
import 'package:noriori/features/record/ui/route_strip.dart';

// 한 구간 안에서 바뀌는 노선 색: 띠는 끊기지 않고 색만 짧게 넘어가며, 짧은 토막도 제 색이 남는다. 갈아탐의 틈과는 늘 다르다.

const _orange = Color(0xFFF77321);
const _teal = Color(0xFF00A6B4);
const _grey = Color(0xFF8A8F98);
const _paper = Color(0xFFFFFDF8);

/// 和歌山市–和歌山–新宮–亀山.
const _kisei = <HueBand>[(weight: 3300, color: _orange), (weight: 200700, color: _teal), (weight: 180200, color: _orange)];

/// 띠 한가운데 가로줄의 화소.
Future<List<Color>> _row(WidgetTester tester, List<StripPiece> pieces, List<StripCut> cuts, {double width = 260}) async {
  final key = GlobalKey();
  await tester.pumpWidget(MaterialApp(
    theme: appTheme(Brightness.light),
    home: Align(
      alignment: Alignment.topLeft,
      child: RepaintBoundary(
        key: key,
        child: ColoredBox(color: _paper, child: SizedBox(width: width, child: RouteStrip(pieces: pieces, cuts: cuts, height: 6))),
      ),
    ),
  ));
  final image = await tester.runAsync(() => (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage());
  final data = (await tester.runAsync(() => image!.toByteData(format: ui.ImageByteFormat.rawStraightRgba)))!;
  final out = [
    for (var x = 0; x < image!.width; x++)
      () {
        final at = (3 * image.width + x) * 4;
        return Color.fromARGB(data.getUint8(at + 3), data.getUint8(at), data.getUint8(at + 1), data.getUint8(at + 2));
      }(),
  ];
  image.dispose();
  return out;
}

double _far(Color a, Color b) => ((a.r - b.r).abs() + (a.g - b.g).abs() + (a.b - b.b).abs()) * 255;

int _count(List<Color> row, Color color) => row.where((c) => _far(c, color) < 6).length;

void main() {
  test('폭 나누기: 저마다 최소 폭을 지키고 합은 그대로다. 자리가 모자라면 고르게 나눈다', () {
    final widths = shareWidths([3300, 200700, 180200], 260, hueFloor);
    expect(widths.first, hueFloor);
    expect(widths.fold(0.0, (a, b) => a + b), closeTo(260, 0.02));
    expect(widths[1], greaterThan(widths[2]));
    expect(shareWidths([1, 1000, 1], 12, 7), everyElement(closeTo(4, 1e-9)));
  });

  test('OKLab 섞기: 두 끝은 그대로이고, 주황→청록 가운데가 두 색보다 어둡지 않다', () {
    expect(mixHues(_orange, _teal, 0), _orange);
    expect(mixHues(_orange, _teal, 1), _teal);
    for (final (a, b) in const [(_orange, _teal), (_grey, _teal)]) {
      final low = [a, b].map((c) => c.computeLuminance()).reduce((x, y) => x < y ? x : y);
      for (var t = 0.0; t <= 1; t += 0.1) {
        expect(mixHues(a, b, t).computeLuminance(), greaterThanOrEqualTo(low - 0.005), reason: '$t');
      }
      expect(Color.lerp(_orange, _teal, 0.5)!.computeLuminance(), lessThan(mixHues(_orange, _teal, 0.5).computeLuminance()));
    }
  });

  test('넘어가는 폭은 8dp이고 짧은 토막 앞에서는 줄어든다', () {
    final stops = hueStops(_kisei, 260);
    final mixed = [for (final s in stops) if (s.color != _orange && s.color != _teal) s.at];
    final first = mixed.where((at) => at < 20), second = mixed.where((at) => at > 20);
    expect(second.last - second.first, lessThan(hueFade));
    expect(first.last - first.first, lessThan(second.last - second.first));
    expect([for (final s in stops) s.at], orderedEquals([for (final s in stops) s.at]..sort()));
  });

  testWidgets('색이 바뀌는 자리에 틈이 없고, 1%짜리 토막도 제 색이 남는다. 거꾸로 타도 같다', (tester) async {
    for (final hues in [_kisei, _kisei.reversed.toList()]) {
      final row = await _row(tester, [StripPiece(hues)], const []);
      expect(_count(row, _paper), 0, reason: '바탕이 비치지 않는다');
      final ends = hues.first.weight < 10000 ? row.take(8).toList() : row.skip(252).toList();
      expect(_count(ends, _orange), greaterThanOrEqualTo(3), reason: '和歌山–和歌山市');
      expect(_count(row, _teal), greaterThan(110));
      final solid = _count(row, _teal) + _count(row, _orange);
      expect(260 - solid, lessThanOrEqualTo(16), reason: '섞인 자리는 짧다');
    }
  });

  test('폭 320 화면의 후보 띠(178dp)에서 일곱 번 바뀌어도 토막마다 섞이지 않은 제 색이 1dp 넘게 남는다', () {
    // 山陽本線 神戸–門司
    const sanyo = [
      (weight: 102400, color: Color(0xFF0072BC)),
      (weight: 41000, color: Color(0xFFB0D136)),
      (weight: 58300, color: Color(0xFFF69036)),
      (weight: 29200, color: Color(0xFF00AEEF)),
      (weight: 73800, color: Color(0xFF5FAD3C)),
      (weight: 41400, color: Color(0xFFCB332E)),
      (weight: 182000, color: Color(0xFF0073BC)),
      (weight: 6300, color: Color(0xFFEE3D49)),
    ];
    final stops = hueStops(sanyo, 178);
    for (final hue in sanyo) {
      final own = [for (final s in stops) if (s.color == hue.color) s.at];
      expect(own.last - own.first, greaterThan(1), reason: '${hue.color}');
    }
  });

  testWidgets('갈아탐은 틈으로 끊긴다', (tester) async {
    final row = await _row(tester, const [
      StripPiece(_kisei),
      StripPiece([(weight: 59900, color: Color(0xFF16B68F))]),
    ], const [StripCut.alight]);
    expect(_count(row, _paper), inInclusiveRange(2, 3));
  });

  testWidgets('흐린 조각도 색이 넘어가고, 여러 토막이 좁은 조각에 들어가도 그려진다', (tester) async {
    final row = await _row(tester, const [
      StripPiece(_kisei, strong: false),
      StripPiece([(weight: 3000000, color: _grey)]),
    ], const [StripCut.alight], width: 60);
    expect(tester.takeException(), isNull);
    expect(_count(row, _orange), 0);
    expect(_count(row, _grey), greaterThan(30));
  });
}
