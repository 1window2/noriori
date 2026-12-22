import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/i18n/strings.g.dart';

// 화면을 그려 보는 시험이 함께 쓰는 내부 ID 찾기. 시험 파일이 아니다.

final _id = RegExp(r'\b(?:[nrleosga]|sh|hub|ed)_[a-z0-9_]{3,}\b');

/// 화면 글자에 새어 나온 내부 ID(`n_…`, `r_…`, `l_…` 등). 없으면 null이다.
String? shownId(WidgetTester tester) => _find(tester, (text) => _id.firstMatch(text)?.group(0));

/// 화면에 나온 내부 ID나 「이름 없음」. 이름이 빠진 자료를 실제 판에서 찾는다.
String? missingName(WidgetTester tester) =>
    shownId(tester) ?? _find(tester, (text) => text.contains(t.common.unnamed) ? t.common.unnamed : null);

String? _find(WidgetTester tester, String? Function(String text) look) {
  for (final paragraph in tester.allRenderObjects.whereType<RenderParagraph>()) {
    if (look(paragraph.text.toPlainText()) case final found?) return found;
  }
  return null;
}
