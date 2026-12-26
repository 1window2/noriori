import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/widgets/app_bar_title.dart';
import 'package:noriori/app/widgets/long_word.dart';
import 'package:noriori/app/widgets/text_rules.dart';

void main() {
  // 글꼴은 시험 밖에서 읽는다. 시험 안에서 읽으면 글꼴 변경 알림이 그릴 프레임을 남겨 시험이 실패한다(Flutter 3.50)
  setUpAll(() async {
    final fonts = FontLoader(appFontFamily);
    for (final weight in const ['Regular', 'Medium', 'Bold']) {
      fonts.addFont(Future.value(File('assets/fonts/Pretendard-$weight.otf').readAsBytesSync().buffer.asByteData()));
    }
    await fonts.load();
  });

  testWidgets('긴 로마자 낱말은 한 줄에 들도록 줄이고, 짧은 이름·한글은 그대로 둔다', (tester) async {
    late BuildContext ctx;
    await tester.pumpWidget(MediaQuery(
      data: const MediaQueryData(textScaler: TextScaler.linear(maxTextScale)),
      child: Builder(builder: (context) {
        ctx = context;
        return const SizedBox();
      }),
    ));
    const base = TextStyle(fontSize: 16);
    final long = fitLongWord(ctx, 'Odawarahigashicho', base, 120)!;
    expect(long.fontSize, lessThan(16));
    expect(long.fontSize, greaterThanOrEqualTo(16 * 0.6 * 0.99 - 0.01));
    expect(fitLongWord(ctx, 'Sendai', base, 200), base);
    expect(fitLongWord(ctx, '오다와라히가시초', base, 60), base);
    expect(fitLongWord(ctx, 'Kami-Nakazato Higashi', base, 400), base);
  });

  testWidgets('굵은 텍스트 설정이면 굵게 그린 폭으로 잰다. 가늘게 재면 낱말 가운데서 줄이 바뀐다', (tester) async {
    late BuildContext ctx;
    await tester.pumpWidget(MediaQuery(
      data: const MediaQueryData(boldText: true),
      child: Builder(builder: (context) {
        ctx = context;
        return const SizedBox();
      }),
    ));
    const base = TextStyle(fontSize: 16, fontFamily: appFontFamily, fontWeight: FontWeight.w400);
    const name = 'Odawarahigashicho';
    final bold = textWidth(ctx, name, base);
    final width = bold - 2;
    expect(textWidth(ctx, name, fitLongWord(ctx, name, base, width)), lessThanOrEqualTo(width));
    // 머리글도 굵게 그린 글이 한 줄에 드는지로 줄 수를 정한다
    const title = 'Hoku Line';
    expect(fitAppBarTitle(ctx, title, base, textWidth(ctx, title, base) - 2).lines, greaterThan(1));
  });
}
