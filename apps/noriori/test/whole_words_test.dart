import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/widgets/app_bar_title.dart';
import 'package:noriori/app/widgets/text_rules.dart';
import 'package:noriori/features/stats/ui/stats_screen.dart';
import 'package:noriori/i18n/strings.g.dart';

import 'whole_words.dart';

/// 좁은 폭·큰 글자에서도 낱말 가운데서 줄이 바뀌지 않는다
void main() {
  setUpAll(() async {
    final fonts = FontLoader(appFontFamily);
    for (final weight in const ['Regular', 'Medium', 'Bold']) {
      fonts.addFont(File('assets/fonts/Pretendard-$weight.otf').readAsBytes().then(ByteData.sublistView));
    }
    await fonts.load();
  });

  Future<void> pump(WidgetTester tester, double width, double scale, Widget child) async {
    tester.view.physicalSize = Size(width, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: appTheme(Brightness.light),
      builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
      home: Scaffold(body: child),
    ));
  }

  for (final (width, scale) in const [(320.0, 1.0), (320.0, maxTextScale), (390.0, 1.0), (390.0, maxTextScale)]) {
    testWidgets('노선 상세의 제목 ($width×$scale)', (tester) async {
      for (final name in const ['Yamanote Line', 'Tokaido Main Line', 'Tenryu Hamanako Railroad Tenryu Hamanako Line', 'Okayama Electric Tramway Higashiyama Main Line']) {
        final room = width - 184;
        await pump(tester, width, scale, Builder(builder: (context) {
          final style = Theme.of(context).textTheme.titleLarge;
          final title = noWidowWithin(context, name, style, room);
          final fit = fitAppBarTitle(context, title, style, room, maxLines: 4);
          return Align(alignment: Alignment.topLeft, child: SizedBox(width: room, child: Text(title, maxLines: fit.lines, style: fit.style)));
        }));
        final p = tester.renderObject<RenderParagraph>(find.byType(RichText));
        expect(brokenWord(p), isNull);
        expect(p.didExceedMaxLines, isFalse, reason: name);
      }
    });

    for (final locale in AppLocale.values) {
      testWidgets('통계의 숫자 칸 (${locale.languageCode}, $width×$scale)', (tester) async {
        final kpi = locale.buildSync().stats.kpi;
        await pump(tester, width, scale, Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: KpiTiles([for (final label in [kpi.lines, kpi.complete, kpi.stations, kpi.operators]) (value: '1,234', label: label)]),
        ));
        for (final p in tester.renderObjectList<RenderParagraph>(find.byType(RichText))) {
          expect(brokenWord(p), isNull);
          expect(p.size.width, greaterThanOrEqualTo(p.getMaxIntrinsicWidth(double.infinity) - .5), reason: p.text.toPlainText());
        }
        expect(tester.takeException(), isNull);
        final tops = {for (final e in find.text('1,234').evaluate()) (e.renderObject! as RenderBox).localToGlobal(Offset.zero).dy};
        if (width == 390 && scale == 1) expect(tops, hasLength(1), reason: '보통 폭은 한 줄 그대로다');
      });
    }
  }
}
