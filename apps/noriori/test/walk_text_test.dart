import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/features/record/controller/journey_display.dart';
import 'package:noriori/features/record/ui/walk_text.dart';
import 'package:noriori/i18n/strings.g.dart';

/// 걸어서 갈아타는 자리의 이름: 같은 이름은 한 번만 적고, 잰 폭과 그린 폭이 같다.
void main() {
  setUpAll(() async {
    final fonts = FontLoader(appFontFamily);
    for (final weight in const ['Regular', 'Medium', 'Bold']) {
      fonts.addFont(Future.value(File('assets/fonts/Pretendard-$weight.otf').readAsBytesSync().buffer.asByteData()));
    }
    await fonts.load();
  });

  test('보이는 두 이름이 같으면 한 번만, 다르면 둘 다 적는다', () {
    expect(StopTitle.walk('산노미야', '산노미야'), StopTitle.walk('산노미야', null));
    expect(StopTitle.walk('산노미야', '산노미야').next, isNull);
    expect(StopTitle.walk('산노미야', '산노미야').walk, isTrue);
    expect(StopTitle.walk('三ノ宮', '三宮').next, '三宮');
    expect(StopTitle.walk('산노미야', null), isNot(const StopTitle('산노미야')));
    // 장음 기호·붙임표·빈칸·대소문자만 다르면 같은 이름이고, 내리는 역의 이름을 적는다
    for (final (off, on) in const [('Shin-Ōsaka', 'Shin-Osaka'), ('Shin-Nagata', 'Shinnagata'), ('Shinkobe', 'Shin-Kōbe'), ('Shimin Hiroba', 'Shimin-hiroba')]) {
      expect(StopTitle.walk(off, on), StopTitle.walk(off, null));
      expect(StopTitle.walk(off, on).name, off);
    }
    for (final (off, on) in const [('Osaka', 'Umeda'), ('Kobe-Sannomiya', 'Sannomiya'), ('三ノ宮', '三宮')]) {
      expect(StopTitle.walk(off, on).next, on);
    }
  });

  final titles = [
    const StopTitle('산노미야'),
    StopTitle.walk('산노미야', null),
    StopTitle.walk('三ノ宮', '三宮'),
    StopTitle.walk('Osaka', 'Umeda (Osaka Metro)'),
  ];

  for (final locale in AppLocale.values) {
    testWidgets('${locale.languageCode}: 잰 폭과 그린 폭이 같고, 줄 높이는 그대로다', (tester) async {
      late BuildContext context;
      Future<RenderParagraph> pump(StopTitle title, TextStyle style, double scale, {bool tall = false}) async {
        await tester.pumpWidget(TranslationProvider(
          child: MaterialApp(
            theme: appTheme(Brightness.light),
            locale: locale.flutterLocale,
            supportedLocales: AppLocaleUtils.supportedLocales,
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            builder: (context, child) =>
                MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
            home: Scaffold(
              body: Center(
                child: Builder(builder: (c) {
                  context = c;
                  return WalkText(title, style: style, tall: tall);
                }),
              ),
            ),
          ),
        ));
        return tester.renderObject<RenderParagraph>(find.descendant(of: find.byType(WalkText), matching: find.byType(RichText)).first);
      }

      for (final scale in const [1.0, maxTextScale]) {
        for (final size in const [12.0, 14.0, 16.0]) {
          final style = TextStyle(fontSize: size, fontWeight: FontWeight.w600);
          final plain = (await pump(titles.first, style, scale)).size.height;
          for (final title in titles) {
            for (final tall in const [false, true]) {
              final paragraph = await pump(title, style, scale, tall: tall);
              final full = DefaultTextStyle.of(context).style.merge(style);
              expect(paragraph.size.width, moreOrLessEquals(stopTitleWidth(context, title, full, tall: tall), epsilon: 0.01), reason: '$title $size $scale');
              if (!tall && title.name == '산노미야') expect(paragraph.size.height, plain);
              if (!title.walk) continue;
              // 표시도 글자 배율을 따른다
              final mark = tester.getRect(find.byType(WalkMark));
              expect(mark.width, moreOrLessEquals(WalkMark.sizeOf(size * scale).width, epsilon: 0.01));
            }
          }
        }
      }
    });
  }

  testWidgets('화면 읽기는 이름과 도보 환승을 읽는다', (tester) async {
    for (final locale in AppLocale.values) {
      LocaleSettings.setLocaleSync(locale);
      final walk = locale.buildSync().journey.walkTransfer;
      late BuildContext context;
      await tester.pumpWidget(TranslationProvider(
        child: MaterialApp(home: Builder(builder: (c) {
          context = c;
          return Column(children: [WalkText(StopTitle.walk('산노미야', '산노미야')), WalkText(StopTitle.walk('三ノ宮', '三宮'), sayWalk: false)]);
        })),
      ));
      expect(find.bySemanticsLabel('산노미야, $walk'), findsOneWidget);
      expect(find.bySemanticsLabel('三ノ宮 → 三宮'), findsOneWidget);
      expect(spokenTitle(context, const StopTitle('산노미야')), '산노미야');
    }
    LocaleSettings.setLocaleSync(AppLocale.ko);
  });
}
