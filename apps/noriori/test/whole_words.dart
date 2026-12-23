import 'package:flutter/rendering.dart';

/// 로마자 낱말 가운데서 줄이 바뀐 곳. 없으면 null
String? brokenWord(RenderParagraph p) {
  final plain = p.text.toPlainText();
  final letter = RegExp(r"[\p{Script=Latin}']", unicode: true);
  double topOf(int i) => p.getBoxesForSelection(TextSelection(baseOffset: i, extentOffset: i + 1)).first.top;
  for (var i = 1; i < plain.length; i++) {
    if (!letter.hasMatch(plain[i - 1]) || !letter.hasMatch(plain[i])) continue;
    if ((topOf(i) - topOf(i - 1)).abs() > 1) return '${plain.substring(0, i)}|${plain.substring(i)}';
  }
  return null;
}
