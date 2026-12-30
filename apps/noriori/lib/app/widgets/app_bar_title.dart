import 'package:flutter/material.dart';

import 'long_word.dart';
import 'text_rules.dart';

/// 머리글 제목이 한 줄에 다 들어가지 않으면 두 줄로 접고, 늘어난 줄 높이만큼 머리글을 키운다.
/// 긴 노선 이름(大阪市電松島南恩加島線·秋田内陸縦貫鉄道秋田内陸線)이 큰 글자에서 「大阪市電松島南…」로 잘려 어느 노선인지 알 수 없었다 (기기 순회 2026-11-26).
/// 두 줄로도 넘치면 세 줄까지 접는다(영어 「Toden Ochanomizu Line」도 단추 둘 옆에서는 두 줄에 안 들어갔다, 기기 순회 2026-11-26).
/// 줄 수 한도로도 넘치면 글자를 기본의 60%까지 줄이고, 그래도 넘칠 때만 마지막 줄 끝을 말줄임한다. [room]은 제목이 쓸 수 있는 폭이다.
/// 줄을 접어도 낱말 하나가 폭보다 길면(「Tenjimbashinishisuji」) 낱말 가운데서 끊기므로, 그 낱말이 한 줄에 들도록 글자를 줄인 꼴([style])도 돌려준다 (기기 순회 2026-11-26).
({int lines, double? toolbarHeight, TextStyle? style}) fitAppBarTitle(BuildContext context, String title, TextStyle? baseStyle, double room, {int maxLines = 3}) {
  final scaler = MediaQuery.textScalerOf(context);
  var style = fitLongWord(context, title, baseStyle, room);
  TextPainter paint(int maxLines) => TextPainter(
        text: TextSpan(text: title, style: drawnStyle(context, style)),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        locale: Localizations.maybeLocaleOf(context),
        maxLines: maxLines,
      )..layout(maxWidth: room < 1 ? 1 : room);
  // 잰 값만 읽고 문단 객체는 바로 돌려준다 (long_word.dart와 같은 꼴)
  final one = paint(1);
  final oneHeight = one.height;
  final fits = !one.didExceedMaxLines;
  one.dispose();
  if (fits) return (lines: 1, toolbarHeight: null, style: style);
  var lines = 2;
  var many = paint(lines);
  while (many.didExceedMaxLines && lines < maxLines) {
    many.dispose();
    many = paint(++lines);
  }
  // 가장 큰 글자에서 긴 영어 노선 이름이 줄 수 한도에도 안 들어가면 말줄임하지 않고 글자를 조금씩 줄인다(Okayama Electric Tramway
  // Higashiyama Main Line, 10-2회차 D3). 기본 크기의 60%까지
  final base = style?.fontSize ?? 22;
  var size = base;
  while (many.didExceedMaxLines && size > base * .6) {
    many.dispose();
    size = size * .92;
    style = (style ?? const TextStyle()).copyWith(fontSize: size);
    many = paint(lines);
  }
  final manyHeight = many.height;
  many.dispose();
  // 글자를 줄이면 여러 줄 높이가 처음 잰 한 줄 높이보다 작아질 수 있다. 머리글은 기본 높이 아래로 내려가지 않는다
  final grown = kToolbarHeight + manyHeight - oneHeight;
  return (lines: lines, toolbarHeight: grown < kToolbarHeight ? kToolbarHeight : grown, style: style);
}

/// 머리글에서 제목 줄이 쓸 수 있는 폭: 화면 폭에서 양옆 여백(가로 화면의 노치), 뒤로 단추, 오른쪽 단추 [actions]개를 뺀 나머지다.
/// [extra]는 제목 양옆 간격처럼 화면마다 더 비우는 폭이다.
double appBarTitleWidth(BuildContext context, {int actions = 0, double extra = 0}) =>
    MediaQuery.sizeOf(context).width - MediaQuery.paddingOf(context).horizontal - kToolbarHeight - kMinInteractiveDimension * actions - extra;

/// 정해진 화면 제목. 줄을 바꾸거나 자르지 않고, 좁은 폭·큰 글자에서 넘칠 때만 한 줄에 들도록 줄인다(「Log several lines at on…」).
/// 노선·여정처럼 길이가 정해지지 않은 이름에는 [fitAppBarTitle]을 쓴다
class AppBarTitle extends StatelessWidget {
  const AppBarTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: Text(text, maxLines: 1, softWrap: false),
      );
}
