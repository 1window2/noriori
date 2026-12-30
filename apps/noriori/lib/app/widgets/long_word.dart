import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'text_rules.dart';

/// 로마자 이름의 가장 긴 낱말이 줄 폭보다 길면 그 낱말이 한 줄에 들도록 글자를 줄인 꼴을 준다(원래 크기의 60%까지).
/// 영어 이름은 띄어쓰기·하이픈 말고는 끊을 곳이 없어, 큰 글자에서 「Odawarahigash/icho」처럼 낱말 가운데서 줄이 바뀌었다 (기기 순회 2026-11-26).
/// 한글·한자 이름은 글자 사이에서 끊는 것이 자연스러워 그대로 둔다
TextStyle? fitLongWord(
  BuildContext context,
  String name,
  TextStyle? style,
  double width,
) {
  if (style == null || !RegExp('[A-Za-z]{6,}').hasMatch(name) || width <= 0) {
    return style;
  }
  final longest = [
    for (final word in name.split(RegExp(r'[\s\-‐–]+')))
      if (word.length >= 6) textWidth(context, word, style),
  ].fold(0.0, math.max);
  if (longest <= width) return style;
  final size = style.fontSize ?? 14;
  final factor = (width / longest).clamp(0.6, 1.0);
  return style.copyWith(fontSize: size * factor * 0.99);
}

/// [width] 안에 [maxLines]줄까지 접는 이름의 글과 글꼴. 긴 로마자 낱말이 한 줄에 들게 줄이고([fitLongWord]) 줄바꿈 자리를 정한다([nameWithin]).
/// 그래도 줄 수를 넘으면 다 들 때까지 글자를 조금씩 더 줄인다(원래 크기의 80%까지): 넘친 채 두면 「Tokyo / Metro / Yurakuch…」처럼 노선을 가르는 낱말이 잘린다
(String, TextStyle?) fitNameWithin(BuildContext context, String name, TextStyle? style, double width, {required int maxLines}) {
  final first = fitLongWord(context, name, style, width);
  final size = first?.fontSize;
  final floor = (style?.fontSize ?? 0) * 0.8;
  var fitted = first;
  var shown = nameWithin(context, name, fitted, width, maxLines: maxLines);
  if (size == null || width <= 0) return (shown, fitted);
  for (var step = 1; textLines(context, shown, fitted, width) > maxLines && size - step * 0.5 >= floor; step++) {
    fitted = first!.copyWith(fontSize: size - step * 0.5);
    shown = nameWithin(context, name, fitted, width, maxLines: maxLines);
  }
  // 가장 작은 글자로도 넘치면 줄이지 않는다. 어차피 잘리는 이름을 읽기 어렵게만 만든다
  return textLines(context, shown, fitted, width) > maxLines ? (nameWithin(context, name, first, width, maxLines: maxLines), first) : (shown, fitted);
}

/// 폭을 부모가 정하는 자리에 여러 줄로 접는 이름. 긴 로마자 낱말은 줄이고([fitLongWord]) 끝줄에 한 글자만 남기지 않는다([NoWidowText])
class LongWordText extends StatelessWidget {
  const LongWordText(this.text, {super.key, this.style, this.semanticsLabel});

  final String text;
  final TextStyle? style;

  /// 이름과 다르게 읽을 글(「교토 통과」).
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) {
          final fitted = fitLongWord(context, text, DefaultTextStyle.of(context).style.merge(style), box.maxWidth);
          // 마지막 두 낱말을 묶은 덩어리가 칸보다 넓으면 묶지 않는다(「Karasuma Lin/e」)
          return noWidowWithin(context, text, fitted, box.maxWidth) == text
              ? Text(text, style: fitted, semanticsLabel: semanticsLabel)
              : NoWidowText(text, style: fitted, semanticsLabel: semanticsLabel);
        },
      );
}
