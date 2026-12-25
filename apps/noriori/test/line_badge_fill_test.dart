import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/features/record/ui/line_mark.dart';
import 'package:noriori/app/theme/app_theme.dart';

/// 기호 바탕이 노선 색과 다른 배지(南海 NK·西鉄): 배지는 `fill` 색, 칩은 노선 색.
void main() {
  Future<BoxDecoration> badge(WidgetTester tester, {String? code, String? shape, required int color}) async {
    await tester.pumpWidget(MaterialApp(
      theme: appTheme(Brightness.light),
      home: Center(child: LineMark(code: code, shape: shape, color: color)),
    ));
    return tester.widget<Container>(find.descendant(of: find.byType(LineMark), matching: find.byType(Container)).first).decoration! as BoxDecoration;
  }

  testWidgets('바탕 색이 따로 있으면 배지는 그 색, 칩은 노선 색', (tester) async {
    const shape = '{"frame":"circle","style":"fill","ink":"FFFFFF","fill":"596460"}';
    expect((await badge(tester, code: 'NK', shape: shape, color: 0x0077CE)).color, const Color(0xFF596460));
    expect((await badge(tester, color: 0x0077CE)).color, const Color(0xFF0077CE));
  });

  testWidgets('테두리 배지는 테두리와 노선 색 글자가 그 색', (tester) async {
    const shape = '{"frame":"circle","style":"ring","ring":0.08,"ink":"line","fill":"1B4A96"}';
    final box = await badge(tester, code: 'HS', shape: shape, color: 0xFF4500);
    expect(box.color, Colors.white);
    expect((box.border! as Border).top.color, const Color(0xFF1B4A96));
    expect(tester.widget<Text>(find.text('HS')).style!.color, const Color(0xFF1B4A96));
  });

  testWidgets('바탕 색이 없으면 노선 색', (tester) async {
    expect((await badge(tester, code: 'M', shape: '{"frame":"circle","style":"fill"}', color: 0xDC270B)).color, const Color(0xFFDC270B));
  });
}
