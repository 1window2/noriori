import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/widgets/app_bar_title.dart';
import 'package:noriori/i18n/strings.g.dart';

/// 정해진 화면 제목은 좁은 폭·가장 큰 글자에서도 끝이 잘리지 않는다(「Log several lines at on…」).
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
    testWidgets('정해진 화면 제목은 320폭·가장 큰 글자에서도 다 보인다 (${locale.languageCode})', (tester) async {
      final t = locale.buildSync();
      // (제목, 오른쪽 단추 글). 단추가 있으면 그만큼 좁다
      final titles = <(String, String?)>[
        (t.settings.dataEdition, null),
        (t.sources.title, null),
        (t.data.title, null),
        (t.data.restore, null),
        (t.importing.title, null),
        (t.importing.manualTitle, null),
        (t.deleted.title, null),
        (t.news.history, null),
        (t.split.title, null),
        (t.editRide.title, t.editRide.save),
        (t.journey.title, null),
        (t.journey.editTitle, null),
        (t.collection.title, null),
        (t.remaining.title, null),
        (t.visits.title, null),
        (t.years.title, null),
        (t.years.activity, null),
      ];
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final (title, action) in titles) {
        await tester.pumpWidget(MaterialApp(
          theme: appTheme(Brightness.light),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(maxTextScale)),
            child: child!,
          ),
          home: Scaffold(
            appBar: AppBar(
              leading: const BackButton(),
              title: AppBarTitle(title),
              actions: [if (action != null) TextButton(onPressed: () {}, child: Text(action))],
            ),
          ),
        ));
        final text = tester.renderObject<RenderParagraph>(find.descendant(of: find.text(title), matching: find.byType(RichText)));
        expect(text.didExceedMaxLines, isFalse, reason: title);
        expect(text.size.width, greaterThanOrEqualTo(text.getMaxIntrinsicWidth(double.infinity) - .5), reason: title);
        // 줄이더라도 본문 글자만큼은 크다
        final box = tester.getRect(find.byType(AppBarTitle));
        expect(box.right, lessThanOrEqualTo(320), reason: title);
        final size = appTheme(Brightness.light).appBarTheme.titleTextStyle!.fontSize! * maxTextScale;
        expect(size * box.width / text.size.width, greaterThanOrEqualTo(12), reason: title);
      }
    });
  }

  test('정해진 제목은 모두 AppBarTitle로 그린다(맨 Text면 좁은 폭에서 끝이 잘린다)', () {
    final bare = RegExp(r'AppBar\(\s*title: Text\((?:context\.)?t\.');
    final found = [
      for (final file in Directory('lib').listSync(recursive: true).whereType<File>())
        if (file.path.endsWith('.dart') && bare.hasMatch(file.readAsStringSync())) file.path,
    ];
    expect(found, isEmpty);
  });
}
