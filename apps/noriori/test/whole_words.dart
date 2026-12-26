import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/theme/app_theme.dart';

/// 앱 글꼴을 읽어 둔다. 시험 기본 글꼴은 글자마다 폭이 같아 실제로 어디서 줄이 바뀌는지 볼 수 없다
Future<void> loadAppFont() async {
  final fonts = FontLoader(appFontFamily);
  for (final weight in const ['Regular', 'Medium', 'Bold']) {
    fonts.addFont(File('assets/fonts/Pretendard-$weight.otf').readAsBytes().then(ByteData.sublistView));
  }
  await fonts.load();
}

/// 화면에 그려진 글 문단 모두
Iterable<RenderParagraph> paragraphs(WidgetTester tester) => tester.allRenderObjects.whereType<RenderParagraph>();

/// 로마자 낱말 가운데서 줄이 바뀐 곳. 없으면 null
String? brokenWord(RenderParagraph p) => _brokenWithin(p, RegExp(r"[\p{Script=Latin}']", unicode: true));

/// 한글 낱말 가운데서 줄이 바뀐 곳. 안내 글에만 쓴다(역 이름은 글자가 차는 대로 끊고, 이름이 이어지는 글은 [brokenName]으로 본다). 없으면 null
String? brokenKoreanWord(RenderParagraph p) => _brokenWithin(p, RegExp(r'[가-힣]'));

/// 수와 그 단위·영어 날짜 안에서 줄이 바뀐 곳(「3 / km」「Dec / 18, 2026」). 없으면 null
String? brokenNumber(RenderParagraph p) {
  final plain = p.text.toPlainText();
  for (final m in RegExp(r'\d[ \u00A0]*km\b|\b(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[ \u00A0](?:\d{1,2},[ \u00A0])?\d{4}').allMatches(plain)) {
    if ((_topOf(p, m.start) - _topOf(p, m.end - 1)).abs() > 1) return m.group(0);
  }
  return null;
}

double _topOf(RenderParagraph p, int i) => p.getBoxesForSelection(TextSelection(baseOffset: i, extentOffset: i + 1)).firstOrNull?.top ?? double.nan;

String? _brokenWithin(RenderParagraph p, RegExp letter) {
  final plain = p.text.toPlainText();
  for (var i = 1; i < plain.length; i++) {
    // 줄바꿈용 이음표(U+2060)는 건너 앞 글자와 견준다
    if (!letter.hasMatch(plain[i])) continue;
    var before = i - 1;
    while (before >= 0 && plain[before] == '\u2060') {
      before--;
    }
    if (before < 0 || !letter.hasMatch(plain[before])) continue;
    if ((_topOf(p, i) - _topOf(p, before)).abs() > 1) return '${plain.substring(0, i)}|${plain.substring(i)}';
  }
  return null;
}

/// 한 줄에 드는 이름 마디(빈칸·줄바꿈·가운뎃점·여는 괄호·「~」로 갈린 것)의 가운데서 줄이 바뀐 곳. 줄보다 긴 마디는 끊길 수밖에 없다. 없으면 null
String? brokenName(RenderParagraph p) {
  final plain = p.text.toPlainText();
  final room = p.constraints.maxWidth;
  for (final m in RegExp(r'\(?[^ \n\u00A0\uFFFC·(~～]+').allMatches(plain)) {
    if (!RegExp(r'[가-힣]').hasMatch(m[0]!)) continue;
    final boxes = [
      for (var i = m.start; i < m.end; i++)
        if (plain[i] != '\u2060') ...p.getBoxesForSelection(TextSelection(baseOffset: i, extentOffset: i + 1)),
    ];
    final wide = boxes.fold(0.0, (sum, box) => sum + box.right - box.left);
    if (wide < room - 1 && boxes.map((box) => box.top.round()).toSet().length > 1) return m[0];
  }
  return null;
}

/// 그려진 줄마다의 글(묶음 표식을 뺀 것)
List<String> drawnLines(RenderParagraph p) {
  final plain = p.text.toPlainText();
  final byTop = <int, StringBuffer>{};
  for (var i = 0; i < plain.length; i++) {
    if (plain[i] == '\n' || plain[i] == '\u2060') continue;
    final top = _topOf(p, i);
    if (!top.isNaN) (byTop[top.round()] ??= StringBuffer()).write(plain[i]);
  }
  return [for (final line in byTop.values) '$line'.replaceAll('\u00A0', ' ').trim()];
}

/// 줄 끝이나 줄머리에 가운뎃점이 남은 줄. 없으면 null
String? danglingDot(RenderParagraph p) => drawnLines(p).where((line) => line.startsWith('·') || line.endsWith('·')).firstOrNull;
