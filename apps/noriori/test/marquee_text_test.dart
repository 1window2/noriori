import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/widgets/marquee_text.dart';

Widget _box(double width, String text) => MaterialApp(
  home: Scaffold(
    body: Center(
      child: SizedBox(width: width, child: MarqueeText(text)),
    ),
  ),
);

double _dx(WidgetTester tester) => tester.widget<Transform>(find.descendant(of: find.byType(MarqueeText), matching: find.byType(Transform))).transform.getTranslation().x;

void main() {
  testWidgets('들어가는 글은 흘리지 않는다', (tester) async {
    await tester.pumpWidget(_box(300, '짧은 노선'));
    await tester.pump(const Duration(seconds: 5));
    expect(find.descendant(of: find.byType(MarqueeText), matching: find.byType(Transform)), findsNothing);
  });

  testWidgets('조금만 넘치는 글은 흘리지 않고 줄여 맞춘다', (tester) async {
    const text = 'Hanshin Electric Railway';
    final painter = TextPainter(
      text: const TextSpan(text: text, style: TextStyle(fontSize: 14)),
      textDirection: TextDirection.ltr,
    )..layout();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: painter.width - 4,
              child: const MarqueeText(text, style: TextStyle(fontSize: 14)),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 5));
    expect(find.descendant(of: find.byType(MarqueeText), matching: find.byType(Transform)), findsNothing);
    expect(find.descendant(of: find.byType(MarqueeText), matching: find.byType(FittedBox)), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('넘치는 글은 처음을 보여 준 뒤 끝까지 흐르고, 멈췄다가 처음으로 돌아간다', (tester) async {
    await tester.pumpWidget(_box(80, 'Japanese National Railways Kagoshima Main Line'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(_dx(tester), 0);
    await tester.pump(const Duration(milliseconds: 1500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(_dx(tester), lessThan(0));
    await tester.pump(const Duration(seconds: 30));
    final end = _dx(tester);
    expect(end, lessThan(-50));
    await tester.pump(const Duration(milliseconds: 1300));
    await tester.pump();
    expect(_dx(tester), 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('묶인 두 글은 길이가 달라도 함께 처음으로 돌아간다', (tester) async {
    final group = MarqueeGroup();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 80,
            child: Column(
              children: [
                MarqueeText('Japanese National Railways Kagoshima Main Line', group: group),
                MarqueeText('Japanese National Railways', group: group),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    List<double> dx() => tester.widgetList<Transform>(find.descendant(of: find.byType(MarqueeText), matching: find.byType(Transform))).map((w) => w.transform.getTranslation().x).toList();
    await tester.pump(const Duration(milliseconds: 1700));
    // 짧은 글은 먼저 끝에 닿아 기다리고, 긴 글이 끝나고 멈춘 뒤 둘 다 처음이다
    var back = false;
    for (var i = 0; i < 1200; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      final now = dx();
      if (now.every((x) => x == 0)) {
        back = true;
        break;
      }
      expect(now.where((x) => x == 0).length, isNot(1), reason: '한 글만 처음으로 돌아갔다');
    }
    expect(back, isTrue);
    await tester.pumpWidget(const SizedBox());
  });
}
