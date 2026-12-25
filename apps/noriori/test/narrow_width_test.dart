import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/widgets/fit_within.dart';
import 'package:noriori/app/widgets/line_strip_bar.dart';
import 'package:noriori/app/widgets/meter.dart';
import 'package:noriori/app/widgets/text_rules.dart';
import 'package:noriori/features/record/ui/one_way_bubble.dart';
import 'package:noriori/features/record/ui/switchback_mark.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';

/// 폭이 아주 좁을 때(분할 화면, 화면 확대)도 자리 계산이 던지지 않는다 (9회차 4차 점검 R4B-09).
Future<void> _pump(WidgetTester tester, Widget child, {required double width, double scale = 1.0}) async {
  tester.view.physicalSize = Size(width, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    TranslationProvider(
      child: MaterialApp(
        theme: appTheme(Brightness.light),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(body: child),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  tearDown(OneWayBubble.dismiss);

  test('맞춤은 한도 사이로 맞추고, 위 한도가 아래 한도보다 작으면 던지지 않고 위 한도다', () {
    expect(fitWithin(5, 8, 20), 8);
    expect(fitWithin(12, 8, 20), 12);
    expect(fitWithin(30, 8, 20), 20);
    expect(fitWithin(12, 8, 3), 3);
    expect(() => 12.0.clamp(8.0, 3.0), throwsArgumentError, reason: 'clamp를 그대로 쓰면 던진다');
  });

  for (final width in [200.0, 240.0, 295.0, 360.0]) {
    testWidgets('말풍선은 폭 $width에서도 뜨고 화면 밖으로 나가지 않는다', (tester) async {
      await _pump(
        tester,
        const Align(alignment: Alignment.topRight, child: SwitchbackMark(color: Colors.black, message: '방향을 바꿔 이어 갑니다', spoken: '방향 바꿈')),
        width: width,
        scale: maxTextScale,
      );
      await tester.tap(find.byType(SwitchbackMark));
      await tester.pump();
      expect(tester.takeException(), isNull);
      final bubble = tester.getRect(find.ancestor(of: find.text(noWidow('방향을 바꿔 이어 갑니다')), matching: find.byType(Container)).first);
      expect(bubble.left, greaterThanOrEqualTo(8 - 0.01));
      expect(bubble.right, lessThanOrEqualTo(width - 8 + 0.01));
      expect(bubble.width, width >= 296 ? 280 : width - 16);
      // 말풍선은 8초 뒤 스스로 닫는 타이머를 건다
      OneWayBubble.dismiss();
    });
  }

  testWidgets('진행 막대와 노선 띠는 가장 짧은 길이보다 좁은 자리에서도 그려진다', (tester) async {
    await _pump(
      tester,
      const Row(
        children: [
          SizedBox(width: 3, child: Meter(ratio: 0.5)),
          SizedBox(width: 2, height: 12, child: LineStripBar(strip: LineStrip(totalMeters: 1000, segments: [StripSegment(0, 10)]))),
        ],
      ),
      width: 320,
    );
    expect(tester.takeException(), isNull);
  });
}
