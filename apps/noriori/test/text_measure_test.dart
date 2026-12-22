import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/widgets/text_rules.dart';
import 'package:noriori/i18n/strings.g.dart';

/// 글 폭은 화면과 같은 글꼴로 잰다. 앱 언어 없이 재면 일본어가 다른 나라 글꼴의 폭으로 재져, 자리가 있는데도 글자가 잘렸다.
void main() {
  test('폭만 재는 TextPainter는 모두 글자 언어를 받는다. 같은 문단을 그대로 그리는 것은 예외다', () {
    final missing = <String>[];
    for (final file in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!file.path.endsWith('.dart')) continue;
      final source = file.readAsStringSync();
      for (final match in 'TextPainter('.allMatches(source)) {
        var depth = 1;
        var end = match.end;
        while (depth > 0) {
          depth += switch (source[end]) { '(' => 1, ')' => -1, _ => 0 };
          end++;
        }
        if (source.substring(match.start, end).contains('locale:')) continue;
        final rest = source.substring(end, (end + 200).clamp(0, source.length));
        if (rest.contains('.paint(canvas')) continue;
        missing.add('${file.path}:${'\n'.allMatches(source.substring(0, match.start)).length + 1}');
      }
    }
    expect(missing, isEmpty);
  });

  for (final locale in AppLocale.values) {
    testWidgets('textWidth로 잰 폭의 칸에 그 글이 잘리지 않고 들어간다 (${locale.languageCode})', (tester) async {
      const values = ['도쿄메트로 후쿠토신선', 'Tokyo Metro Fukutoshin Line', '東京メトロ副都心線', '直通運転・各駅停車'];
      for (final scale in const [1.0, maxTextScale]) {
        for (final value in values) {
          await tester.pumpWidget(MaterialApp(
            theme: appTheme(Brightness.light),
            locale: Locale(locale.languageCode),
            supportedLocales: AppLocaleUtils.supportedLocales,
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: Material(
              child: Center(
                child: Builder(builder: (context) {
                  final style = Theme.of(context).textTheme.bodyMedium;
                  return SizedBox(
                    width: textWidth(context, value, style).ceilToDouble(),
                    child: Text(value, style: style, maxLines: 1, overflow: TextOverflow.ellipsis),
                  );
                }),
              ),
            ),
          ));
          final box = tester.getSize(find.text(value)).width;
          final painter = tester.renderObject(find.descendant(of: find.text(value), matching: find.byType(RichText))) as dynamic;
          // ignore: avoid_dynamic_calls
          expect(painter.didExceedMaxLines, isFalse, reason: '$value $box');
        }
      }
    });
  }
}
