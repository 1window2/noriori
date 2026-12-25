import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/widgets/name_value_text.dart';

// 이름과 숫자를 한 줄로 이은 글은 좁으면 이름만 줄고 숫자는 온전하다.

void main() {
  setUpAll(() async {
    final loader = FontLoader(appFontFamily);
    for (final weight in const ['Regular', 'Medium', 'Bold']) {
      loader.addFont(File('assets/fonts/Pretendard-$weight.otf').readAsBytes().then(ByteData.sublistView));
    }
    await loader.load();
  });

  const cases = [
    ('Tokaido Main Line', ' +1 · 38.8 km', ''),
    ('도카이도 본선', ' 외 1 · 38.8 km', ''),
    ('東海道本線（東京〜神戸）', ' 他1 · 38.8 km', ''),
    ('Tokaido Main Line', ' · 38.8 km', ' · Dec 15, 2026 · Imported'),
  ];
  for (final (name, value, rest) in cases) {
    for (final scale in [1.0, 1.2]) {
      for (final bold in [false, true]) {
        testWidgets('$name$value$rest 배율 $scale 굵게 $bold: 어느 폭에서도 숫자가 잘리지 않고, 읽기는 온전하다', (tester) async {
          for (var width = 340.0; width >= 130; width -= 7) {
            await tester.pumpWidget(MaterialApp(
              theme: appTheme(Brightness.light),
              home: MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(scale), boldText: bold),
                child: Scaffold(
                  body: Align(
                    alignment: Alignment.topLeft,
                    child: SizedBox(width: width, child: NameValueText(name: name, value: value, rest: rest)),
                  ),
                ),
              ),
            ));
            final paragraph = find.descendant(of: find.byType(NameValueText), matching: find.byType(RichText));
            final shown = tester.widget<RichText>(paragraph).text.toPlainText();
            final at = shown.indexOf(value);
            expect(at, greaterThan(0), reason: '$width: $shown');
            expect(name.startsWith(shown.substring(0, at).replaceAll('…', '')), isTrue);
            // 숫자의 마지막 글자까지 폭 안에 그려진다
            final painter = TextPainter(
              text: TextSpan(text: shown.substring(0, at + value.length), style: tester.widget<RichText>(paragraph).text.style),
              textDirection: TextDirection.ltr,
              textScaler: TextScaler.linear(scale),
            )..layout();
            expect(painter.width, lessThanOrEqualTo(width), reason: '$width: $shown');
            painter.dispose();
            expect(find.bySemanticsLabel('$name$value$rest'), findsOneWidget);
          }
          expect(tester.takeException(), isNull);
        });
      }
    }
  }
}
