import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/widgets/text_rules.dart';
import 'package:noriori/features/record/controller/journey_display.dart';
import 'package:noriori/features/record/ui/journey_detail.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';

/// 상세의 역 줄: 「다른 경로 n」 칩과 「내려서 환승함」 스위치가 한 줄에 있어도 칩 글이 작아지거나 접히지 않는다.
void main() {
  setUpAll(() async {
    // 폭은 실제 글꼴로 재야 뜻이 있다(시험 글꼴은 글자마다 정사각형)
    final fonts = FontLoader(appFontFamily);
    for (final weight in const ['Regular', 'Medium', 'Bold']) {
      fonts.addFont(Future.value(File('assets/fonts/Pretendard-$weight.otf').readAsBytesSync().buffer.asByteData()));
    }
    await fonts.load();
  });

  for (final locale in AppLocale.values) {
    for (final (width, scale) in const [(320.0, 1.0), (320.0, maxTextScale), (390.0, 1.0)]) {
      testWidgets('칩 글은 줄지 않고 한 줄이다 (${locale.languageCode}, $width×$scale)', (tester) async {
        LocaleSettings.setLocaleSync(locale);
        addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
        tester.view.physicalSize = Size(width, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(TranslationProvider(
          child: MaterialApp(
            theme: appTheme(Brightness.light),
            locale: Locale(locale.languageCode),
            supportedLocales: AppLocaleUtils.supportedLocales,
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: Scaffold(
              body: JourneyStationRow(
                name: const StopTitle('品川'),
                role: StationRole.boundary,
                call: const BoundaryCall(BoundaryKind.through),
                onChanged: (_) {},
                forks: 4,
                onFork: () {},
              ),
            ),
          ),
        ));
        await tester.pumpAndSettle();
        final t = locale.buildSync().journey;
        final label = find.text(t.otherRoutes(n: 4));
        final paragraph = tester.renderObject<RenderParagraph>(find.descendant(of: label, matching: find.byType(RichText)));
        // 화면의 폭과 줄이기 전 폭이 같으면 줄지 않은 것이다
        expect(tester.getRect(label).width, moreOrLessEquals(paragraph.size.width, epsilon: .5));
        expect(paragraph.didExceedMaxLines, isFalse);
        expect(tester.getRect(find.byType(OtherRoutesChip)).right, lessThanOrEqualTo(tester.getRect(find.byType(Switch)).left));
        expect(find.byType(Switch), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }

  // 판에서 이름이나 낱말이 가장 긴 역들과 흔한 길이의 역
  const names = {
    AppLocale.ko: ['도쿄', '신오사카', '사이다이지초·오카야마게이주츠소조게키조하레노와마에', '미나미아소미즈노우마레루사토하쿠스이코겐'],
    AppLocale.en: ['Tokyo', 'Shin-Osaka', 'Tenjimbashisuji-rokuchome', 'Ōmachiitchomenishikoenshiritsutemmondai-mae', "Gorin'itchomekokuritsubyoin'iriguchi", 'Saidaiji-cho Okayama Performing Art Theatre, Harenowa-mae'],
    AppLocale.ja: ['東京', '武蔵小杉', 'トヨタモビリティ富山Gスクエア五福前（五福末広町）', '西大寺町・岡山芸術創造劇場ハレノワ前'],
  };
  for (final locale in AppLocale.values) {
    for (final (width, scale) in const [(320.0, 1.0), (320.0, maxTextScale), (390.0, 1.0), (390.0, maxTextScale)]) {
      testWidgets('오른쪽 말과 역 이름은 낱말 가운데서 줄이 바뀌지 않는다 (${locale.languageCode}, $width×$scale)', (tester) async {
        LocaleSettings.setLocaleSync(locale);
        addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
        tester.view.physicalSize = Size(width, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final t = locale.buildSync().journey;
        for (final name in names[locale]!) {
          for (final forks in const [0, 2, 12]) {
            for (final (role, call, transfer, value) in const [
              (StationRole.board, null, TransferKind.direct, true),
              (StationRole.exit, null, TransferKind.direct, true),
              (StationRole.boundary, BoundaryCall(BoundaryKind.through), TransferKind.direct, true),
              (StationRole.boundary, BoundaryCall(BoundaryKind.through), TransferKind.direct, false),
              (StationRole.boundary, BoundaryCall(BoundaryKind.via), TransferKind.direct, true),
              (StationRole.boundary, BoundaryCall(BoundaryKind.passed), TransferKind.direct, true),
              (StationRole.boundary, BoundaryCall(BoundaryKind.walk), TransferKind.walk, true),
              (StationRole.boundary, BoundaryCall(BoundaryKind.walk), TransferKind.indirect, true),
            ]) {
              final why = '$name $forks $role ${call?.kind} $transfer $value';
              await tester.pumpWidget(TranslationProvider(
                child: MaterialApp(
                  theme: appTheme(Brightness.light),
                  locale: Locale(locale.languageCode),
                  supportedLocales: AppLocaleUtils.supportedLocales,
                  localizationsDelegates: GlobalMaterialLocalizations.delegates,
                  builder: (context, child) => MediaQuery(
                    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
                    child: child!,
                  ),
                  home: Scaffold(
                    body: ListView(children: [
                      JourneyStationRow(
                        name: StopTitle.change(transfer, name, null),
                        role: role,
                        call: call,
                        transfer: transfer,
                        value: value,
                        onChanged: (_) {},
                        forks: forks,
                        onFork: forks == 0 ? null : () {},
                      ),
                    ]),
                  ),
                ),
              ));
              expect(tester.takeException(), isNull, reason: why);
              for (final p in tester.renderObjectList<RenderParagraph>(find.descendant(of: find.byType(JourneyStationRow), matching: find.byType(RichText)))) {
                expect(_brokenWord(p), isNull, reason: why);
                expect(p.didExceedMaxLines, isFalse, reason: why);
              }
              if (find.byType(Switch).evaluate().isNotEmpty) {
                final label = find.text(noWidow(call!.kind == BoundaryKind.via ? t.boundaryStop : t.boundaryAlight));
                final p = tester.renderObject<RenderParagraph>(find.descendant(of: label, matching: find.byType(RichText)));
                expect(p.size.width, greaterThanOrEqualTo(p.getMaxIntrinsicWidth(double.infinity) - .5), reason: '$why 이름표는 한 줄');
              }
            }
          }
        }
      });
    }
  }
}

/// 로마자 낱말 가운데서 줄이 바뀐 곳. 없으면 null
String? _brokenWord(RenderParagraph p) {
  final plain = p.text.toPlainText();
  final letter = RegExp(r"[\p{Script=Latin}']", unicode: true);
  double topOf(int i) => p.getBoxesForSelection(TextSelection(baseOffset: i, extentOffset: i + 1)).first.top;
  for (var i = 1; i < plain.length; i++) {
    if (!letter.hasMatch(plain[i - 1]) || !letter.hasMatch(plain[i])) continue;
    if ((topOf(i) - topOf(i - 1)).abs() > 1) return '${plain.substring(0, i)}|${plain.substring(i)}';
  }
  return null;
}
