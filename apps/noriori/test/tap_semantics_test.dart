import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/widgets/tap_semantics.dart';

/// 읽는 글을 따로 주며 안쪽을 가린 누름 자리의 접근성 동작 (9회차 4차 점검 R4B-02).
void main() {
  Future<SemanticsData> dataOf(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: child))));
    return tester.getSemantics(find.bySemanticsLabel('역')).getSemanticsData();
  }

  testWidgets('안쪽을 가리기만 한 Semantics는 누름 동작을 잃는다(고치기 전의 꼴)', (tester) async {
    final handle = tester.ensureSemantics();
    final data = await dataOf(
      tester,
      Semantics(
        button: true,
        label: '역',
        excludeSemantics: true,
        child: InkWell(onTap: () {}, child: const SizedBox(width: 100, height: 48)),
      ),
    );
    expect(data.hasAction(SemanticsAction.tap), isFalse);
    handle.dispose();
  });

  testWidgets('TapSemantics는 읽는 글과 함께 누름 동작을 남기고, 실행하면 같은 콜백이 돈다', (tester) async {
    final handle = tester.ensureSemantics();
    var taps = 0;
    final data = await dataOf(
      tester,
      TapSemantics(
        label: '역',
        selected: true,
        onTap: () => taps++,
        child: InkWell(onTap: () => taps++, child: const SizedBox(width: 100, height: 48, child: Text('안쪽 글'))),
      ),
    );
    expect(data.hasAction(SemanticsAction.tap), isTrue);
    expect(data.flagsCollection.isButton, isTrue);
    expect(data.label, '역', reason: '안쪽 글은 읽지 않는다');
    tester.semantics.tap(find.semantics.byLabel('역'));
    expect(taps, 1);
    await tester.tap(find.byType(InkWell));
    expect(taps, 2);
    handle.dispose();
  });

  testWidgets('사용 안 함으로 읽히는 자리도 동작은 남는다(고를 수 없는 역의 이유 안내)', (tester) async {
    final handle = tester.ensureSemantics();
    var taps = 0;
    final data = await dataOf(
      tester,
      TapSemantics(label: '역', enabled: false, onTap: () => taps++, child: const SizedBox(width: 100, height: 48)),
    );
    expect(data.hasAction(SemanticsAction.tap), isTrue);
    expect(tester.getSemantics(find.bySemanticsLabel('역')), matchesSemantics(label: '역', isButton: true, hasEnabledState: true, isEnabled: false, hasTapAction: true));
    handle.dispose();
  });

  test('앱 코드에서 excludeSemantics를 직접 쓰는 곳은 TapSemantics뿐이다', () {
    final direct = [
      for (final file in Directory('lib').listSync(recursive: true).whereType<File>())
        if (file.path.endsWith('.dart') && !file.path.endsWith('.g.dart') && !file.path.endsWith('tap_semantics.dart'))
          for (final (index, line) in file.readAsLinesSync().indexed)
            if (line.split('//').first.contains('excludeSemantics')) '${file.path}:${index + 1}',
    ];
    expect(direct, isEmpty, reason: '안쪽을 가리면 누름 동작도 사라진다. TapSemantics를 쓴다');
  });
}
