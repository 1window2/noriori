import 'package:flutter/material.dart';

import '../controller/journey_display.dart';

/// 걸어서 갈아타는 표시([walkArrow])만 도보 환승 색으로 쓰는 글. [color]가 null이면 글자색 그대로다.
class WalkText extends StatelessWidget {
  const WalkText(this.data, {super.key, this.style, this.color, this.maxLines, this.overflow, this.textAlign});

  final String data;
  final TextStyle? style;
  final Color? color;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    final at = data.indexOf(walkArrow);
    if (at < 0) return Text(data, style: style, maxLines: maxLines, overflow: overflow, textAlign: textAlign);
    return Text.rich(
      TextSpan(children: [
        TextSpan(text: data.substring(0, at)),
        TextSpan(text: walkArrow, style: TextStyle(color: color)),
        TextSpan(text: data.substring(at + walkArrow.length)),
      ]),
      style: style,
      maxLines: maxLines,
      overflow: overflow,
      textAlign: textAlign,
    );
  }
}
