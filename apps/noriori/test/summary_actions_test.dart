import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/widgets/summary_actions.dart';
import 'package:noriori/i18n/strings.g.dart';

// 저장 막대의 요약과 단추: 요약이 읽을 만한 폭을 받을 때만 한 줄이다.

void main() {
  setUpAll(() async {
    final loader = FontLoader(appFontFamily);
    for (final weight in const ['Regular', 'Medium', 'Bold']) {
      loader.addFont(File('assets/fonts/Pretendard-$weight.otf').readAsBytes().then(ByteData.sublistView));
    }
    await loader.load();
  });

  for (final locale in AppLocale.values) {
    for (final (width, scale) in const [(320.0, 1.0), (320.0, maxTextScale), (360.0, 1.0), (360.0, maxTextScale)]) {
      testWidgets('요약은 네 글자 폭 이상이고 단추는 넘치지 않는다 (${locale.languageCode} $width×$scale)', (tester) async {
        tester.view.physicalSize = Size(width, 700);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final t = locale.buildSync();
        for (final label in {t.session.save, t.editRide.apply, t.planned.save}) {
          await tester.pumpWidget(MaterialApp(
            theme: appTheme(Brightness.light),
            builder: (context, child) =>
                MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: SummaryActions(
                  actionSpacing: 4,
                  summary: const Text('긴 요약 글 ' '긴 요약 글 ' '긴 요약 글 ' '긴 요약 글', key: ValueKey('summary')),
                  actions: [
                    IconButton(visualDensity: VisualDensity.compact, onPressed: () {}, icon: const Icon(Icons.swap_horiz)),
                    TextButton(style: SummaryActions.compactText, onPressed: () {}, child: Text(t.session.cancel)),
                    FilledButton(onPressed: () {}, child: Text(label)),
                  ],
                ),
              ),
            ),
          ));
          expect(tester.takeException(), isNull, reason: label);
          final summary = tester.getRect(find.byKey(const ValueKey('summary')));
          final save = tester.getRect(find.byType(FilledButton));
          final swap = tester.getRect(find.byType(IconButton));
          expect(tester.renderObject<RenderBox>(find.byKey(const ValueKey('summary'))).constraints.maxWidth, greaterThanOrEqualTo(60), reason: label);
          expect(save.right, closeTo(width - 18, 0.01), reason: label);
          final below = swap.top >= summary.bottom;
          expect(below || summary.right <= swap.left, isTrue, reason: '$label: 겹치지 않는다');
          // 기본 크기의 360 폭에서는 늘 한 줄이다
          if (width == 360 && scale == 1.0) expect(below, isFalse, reason: label);
        }
      });
    }
  }
}
