import 'package:flutter/material.dart';

import 'text_rules.dart';

/// 이름과 숫자를 한 줄로 이은 글(「노선 외 1 · 38.8 km」). 좁으면 이름만 줄이고 숫자([value])는 온전히 남긴다.
///
/// 한 글로 두고 끝을 말줄임하면 「Tokaido Main Line +1 · 3…」처럼 숫자가 잘려 다른 값으로 읽힌다. 화면 읽기는 줄이지 않은 글을 읽는다.
class NameValueText extends StatelessWidget {
  const NameValueText({super.key, required this.name, required this.value, this.rest = '', this.lead, this.style, this.textAlign});

  final String name;

  /// 이름 바로 뒤에 붙는 숫자 부분. 앞의 띄어쓰기와 가운뎃점까지 든다.
  final String value;

  /// 그 뒤의 덜 중요한 항목. 자리가 없으면 끝부터 말줄임한다.
  final String rest;

  /// 이름 앞의 꾸민 글(「예정 · D-3 · 」). 줄이지 않는다.
  final TextSpan? lead;
  final TextStyle? style;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final base = DefaultTextStyle.of(context).style.merge(style);
        final lead = this.lead;
        final leadWidth = lead == null ? 0.0 : textWidth(context, lead.text!, base.merge(lead.style)).ceilToDouble();
        // 굵은 글자나 대체 글꼴로 그린 글이 잰 폭보다 조금 넓을 수 있어 1을 남긴다
        final room = box.maxWidth - leadWidth - 1;
        bool fits(String shown) => textWidth(context, '$shown$value', base).ceilToDouble() <= room;
        var shown = name;
        if (!fits(name)) {
          final chars = name.characters;
          var low = 0, high = chars.length - 1;
          while (low < high) {
            final mid = (low + high + 1) ~/ 2;
            fits('${chars.take(mid).toString().trimRight()}…') ? low = mid : high = mid - 1;
          }
          shown = low <= 0 ? '…' : '${chars.take(low).toString().trimRight()}…';
        }
        return Text.rich(
          TextSpan(children: [?lead, TextSpan(text: '$shown$value$rest')]),
          semanticsLabel: '${lead?.text ?? ''}$name$value$rest',
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          textAlign: textAlign,
          style: style,
        );
      });
}
