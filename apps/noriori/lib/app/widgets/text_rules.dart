import 'package:flutter/widgets.dart';

/// 한국어 조사 「으로/로」를 붙인다. 받침이 없거나 ㄹ 받침이면 「로」, 한글로 끝나지 않으면 「(으)로」
String withKoreanRo(String name) {
  final code = name.isEmpty ? 0 : name.codeUnitAt(name.length - 1);
  if (code < 0xAC00 || code > 0xD7A3) return '$name(으)로';
  final tail = (code - 0xAC00) % 28;
  return '$name${tail == 0 || tail == 8 ? '로' : '으로'}';
}

/// 한국어판에서 이름 뒤 방향 조사(로/으로)까지 붙인 이름(신주쿠역으로·니가타로). 다른 언어는 이름 그대로
String koDirectional(BuildContext context, String name) =>
    name.isEmpty || Localizations.localeOf(context).languageCode != 'ko' ? name : withKoreanRo(name);

/// 줄을 바꾸지 않는 글. 한글·한자는 글자 사이에서 끊기므로 글자마다 폭 없는 이음표(U+2060)를 넣는다
String keepTogether(String text) => text.replaceAll(' ', '\u00A0').split('').join('\u2060');

/// 화면과 같은 글꼴·배율로 잰 한 줄 글의 폭
double textWidth(BuildContext context, String text, TextStyle? style) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
    textScaler: MediaQuery.textScalerOf(context),
    // 글자 언어를 넣어야 화면과 같은 글꼴로 잰다
    locale: Localizations.maybeLocaleOf(context),
    maxLines: 1,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}
