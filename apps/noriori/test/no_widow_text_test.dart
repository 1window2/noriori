import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/widgets/text_rules.dart';

/// 줄을 묶어 그린 글도 화면 읽기에는 묶음 표식 없이 넘긴다 (13회차 재검증).
void main() {
  testWidgets('NoWidowText는 화면에는 묶은 글, 읽기에는 이음표 없는 글이다', (tester) async {
    final handle = tester.ensureSemantics();
    const label = '출발역을 고르세요 3역';
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: NoWidowText(label))));
    final shown = tester.widget<Text>(find.byType(Text)).data!;
    expect(shown, noWidow(label));
    expect(shown, contains('\u2060'));
    final read = tester.getSemantics(find.byType(NoWidowText)).getSemanticsData().label;
    expect(read, isNot(contains('\u2060')));
    expect(read, isNot(contains('\u00A0')));
    expect(read, spoken(noWidow(label)));
    handle.dispose();
  });

  test('앱 코드는 Text(noWidow(...))를 쓰지 않고 NoWidowText를 쓴다', () {
    final direct = [
      for (final file in Directory('lib').listSync(recursive: true).whereType<File>())
        if (file.path.endsWith('.dart') && !file.path.endsWith('.g.dart'))
          if (RegExp(r'(?<![\w.])Text\(\s*noWidow\(').hasMatch(_code(file))) file.path,
    ];
    expect(direct, isEmpty, reason: '묶음 표식(U+2060)이 화면 읽기 글에 섞인다');
  });

  test('설명 문장(…Hint·…Body·…Note·intro)은 Text가 아니라 NoticeText로 그린다', () {
    final sentence = RegExp(r'(?<![\w.])Text\(\s*(?:[\w.]+\.)?(?:\w*(?:Hint|Body|Note)|hint|body|intro)\b[^,)]*');
    final direct = [
      for (final file in Directory('lib').listSync(recursive: true).whereType<File>())
        if (file.path.endsWith('.dart') && !file.path.endsWith('.g.dart') && !file.path.endsWith('text_rules.dart'))
          for (final m in sentence.allMatches(_code(file))) '${file.path}: ${m[0]}',
    ];
    expect(direct, isEmpty, reason: '한국어 안내가 낱말 가운데서 끊긴다(「나중에 수정한 쪽 유 / 지」)');
  });
}

/// 주석을 뺀 코드.
String _code(File file) => file.readAsLinesSync().map((line) => line.split('//').first).join('\n');
