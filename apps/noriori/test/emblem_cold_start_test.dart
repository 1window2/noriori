import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/features/record/ui/emblem_art.dart';
import 'package:noriori/features/record/ui/line_mark.dart';
import 'package:noriori_core/noriori_core.dart';

/// 앱을 켠 직후: 노선 기호의 벡터 묶음을 아무도 읽지 않은 때다. 묶음은 앱에 하나라 이 시험은 파일을 따로 둔다.
void main() {
  testWidgets('어두운 화면에서 운영사 파일로 그리는 기호도 묶음을 읽게 하고, 다 읽으면 흰 띠를 두른다', (tester) async {
    expect(EmblemArts.instance.ready.value, isFalse);
    const emblem = LineEmblem(
        id: 'g', show: EmblemShow.official, official: 'g.png', vector: 'o_tokyo_metro/G', aspect: 1, circle: (x: 10, y: 10, radius: 9), rim: 0, clear: 0, minSize: 16);
    await tester.pumpWidget(MaterialApp(theme: appTheme(Brightness.dark), home: const Center(child: LineMark(code: 'G', emblem: emblem, color: 0xFF9500))));
    double rim() => (tester.widget(find.byWidgetPredicate((widget) => widget.runtimeType.toString() == '_Photo')) as dynamic).rim as double;
    // 아무도 부르지 않아도 기호가 스스로 읽게 한다
    for (var i = 0; i < 50 && !EmblemArts.instance.ready.value; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    }
    await tester.pump();
    expect(EmblemArts.instance.ready.value, isTrue);
    expect(rim(), emblemRim);
  });
}
