import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/phone_portrait.dart';

// 폰은 세로만, 태블릿·펼친 접이식은 자유다. 접고 펴면 그때 다시 정한다

void main() {
  test('짧은 변 600dp가 폰과 큰 화면을 가른다. 누운 폰도 폰이다', () {
    for (final phone in const [Size(360, 640), Size(844, 390), Size(599.9, 1000)]) {
      expect(orientationsFor(phone), [DeviceOrientation.portraitUp], reason: '$phone');
    }
    for (final large in const [Size(600, 960), Size(1280, 800), Size(673, 841)]) {
      expect(orientationsFor(large), isEmpty, reason: '$large');
    }
  });

  testWidgets('화면 전체의 크기로 정하고, 펴고 접을 때만 다시 보내며, 치우면 듣지 않는다', (tester) async {
    final sent = <List<Object?>>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemChrome.setPreferredOrientations') sent.add(call.arguments as List<Object?>);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    addTearDown(tester.view.reset);
    addTearDown(tester.view.display.reset);
    tester.view.devicePixelRatio = 3;
    tester.view.display.size = const Size(1080, 2400);
    await tester.pumpWidget(const PhonePortrait(child: SizedBox()));
    expect(sent, [
      ['DeviceOrientation.portraitUp'],
    ]);

    // 창만 줄어든 분할 화면은 그대로다
    tester.view.physicalSize = const Size(1080, 1000);
    await tester.pump();
    expect(sent, hasLength(1));

    // 펼친 접이식
    tester.view.display.size = const Size(2076, 2152);
    tester.view.physicalSize = const Size(2076, 2152);
    await tester.pump();
    expect(sent.last, isEmpty);
    expect(sent, hasLength(2));

    // 접었다
    tester.view.display.size = const Size(1080, 2424);
    tester.view.physicalSize = const Size(1080, 2424);
    await tester.pump();
    expect(sent.last, ['DeviceOrientation.portraitUp']);

    await tester.pumpWidget(const SizedBox());
    tester.view.display.size = const Size(2076, 2152);
    tester.view.physicalSize = const Size(2076, 2152);
    await tester.pump();
    expect(sent, hasLength(3));
  });

  test('Android는 매니페스트에 방향을 고정하지 않고, iOS는 Info.plist가 iPhone만 세로로 둔다', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(manifest, isNot(contains('android:screenOrientation')));
    final plist = File('ios/Runner/Info.plist').readAsStringSync();
    List<String> of(String key) {
      final array = RegExp('<key>${RegExp.escape(key)}</key>\\s*<array>(.*?)</array>', dotAll: true).firstMatch(plist)!.group(1)!;
      return [for (final match in RegExp('<string>(.*?)</string>').allMatches(array)) match.group(1)!];
    }

    expect(of('UISupportedInterfaceOrientations'), ['UIInterfaceOrientationPortrait']);
    expect(of('UISupportedInterfaceOrientations~ipad'), hasLength(4));
  });
}
