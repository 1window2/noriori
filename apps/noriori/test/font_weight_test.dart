import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/features/record/ui/line_mark.dart';

/// 코드가 부르는 글자 굵기는 pubspec에 넣은 글꼴의 벌뿐이다. 까닭과 예외는 DESIGN.md §8.0 「글꼴」
void main() {
  setUpAll(() async {
    final loader = FontLoader(appFontFamily);
    for (final weight in const ['Regular', 'Medium', 'Bold']) {
      loader.addFont(File('assets/fonts/Pretendard-$weight.otf').readAsBytes().then(ByteData.sublistView));
    }
    await loader.load();
  });

  const kanjiOnly = {'ride_ticket.dart: w800'};

  test('글자 굵기는 앱에 넣은 글꼴의 벌만 쓴다', () {
    final fonts = File('pubspec.yaml').readAsStringSync().split('family: Pretendard').last;
    final faces = {400, for (final m in RegExp(r'weight: (\d+)').allMatches(fonts)) int.parse(m[1]!)};
    expect(faces, {400, 500, 700});
    final allowed = {for (final face in faces) 'w$face', 'normal', 'bold'};
    // 이름으로 부른 굵기(줄여 쓴 `.w600`까지), 수로 만든 굵기, 가변 글꼴의 축
    final call = RegExp(r'(?:FontWeight|[\s(:?])\.(w\d00)\b|FontWeight\.(\w+)|(FontWeight\(|FontVariation\b)');
    final used = <String>{}, wrong = <String>{};
    for (final file in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      for (final m in call.allMatches(file.readAsStringSync())) {
        final weight = (m[1] ?? m[2] ?? m[3])!;
        final at = '${file.uri.pathSegments.last}: $weight';
        used.add(at);
        if (!allowed.contains(weight)) wrong.add(at);
      }
    }
    expect(used, isNotEmpty);
    expect(wrong, kanjiOnly);
  });

  testWidgets('「+n」 칩의 자리는 그리는 굵기로 센다: 셈과 실제 폭이 같고 한 줄이다', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final scale in const [1.0, maxTextScale]) {
      for (final count in const [2, 18, 188]) {
        late double room;
        await tester.pumpWidget(MaterialApp(
          theme: appTheme(Brightness.light),
          builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
          home: Center(child: Builder(builder: (context) {
            room = MoreMark.widthOf(context, count: count);
            return Row(mainAxisSize: MainAxisSize.min, children: [MoreMark(count: count)]);
          })),
        ));
        expect(tester.getSize(find.byType(MoreMark)).width, moreOrLessEquals(room, epsilon: .01), reason: '+$count × $scale');
        final text = tester.renderObject<RenderParagraph>(find.descendant(of: find.byType(MoreMark), matching: find.byType(RichText)));
        expect(text.size.height, lessThan(room), reason: '+$count × $scale');
        expect(tester.takeException(), isNull);
      }
    }
  });
}
