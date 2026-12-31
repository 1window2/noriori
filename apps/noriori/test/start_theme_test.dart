import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/bootstrap.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/start_gate.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/theme/tokens.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_store/noriori_store.dart';

// 세션을 열기 전의 화면(준비하는 중·막힘)도 고른 테마이고 시스템 막대는 그 바탕이 비친다

void main() {
  group('테마 거울 파일', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('noriori-theme'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('없으면 null이고, 쓴 테마를 읽으며, 모르는 값은 null이다. 언어 거울과 섞이지 않는다', () async {
      expect(await readThemeMirror(dir), isNull);
      await writeLanguageMirror(AppLocale.ja, dir);
      await syncThemeMirror(dir, ThemeChoice.dark);
      expect(await readThemeMirror(dir), ThemeChoice.dark);
      expect(await readLanguageMirror(dir), AppLocale.ja);
      File('${dir.path}/theme').writeAsStringSync('sepia');
      expect(await readThemeMirror(dir), isNull);
    });
  });

  for (final (choice, tokens, icons) in [
    (ThemeChoice.dark, AppTokens.dark, Brightness.light),
    (ThemeChoice.light, AppTokens.light, Brightness.dark),
  ]) {
    for (final (name, start) in <(String, Future<AppStart> Function())>[
      ('준비하는 중', () => Completer<AppStart>().future),
      ('막힌 화면', () async => const AppStart(StartRetryLater('locked', stage: StartStage.userFile), null)),
    ]) {
      testWidgets('$name: 시스템과 반대인 ${choice.name} 테마를 처음부터 따른다', (tester) async {
        tester.platformDispatcher.platformBrightnessTestValue = icons;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        await tester.pumpWidget(TranslationProvider(child: StartGate(theme: choice, start: ({bool restoring = false}) => start())));
        await tester.pump();
        await tester.pump();
        final scaffold = tester.element(find.byType(Scaffold));
        expect(Theme.of(scaffold).scaffoldBackgroundColor, tokens.surface);
        final region = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(find.byType(AnnotatedRegion<SystemUiOverlayStyle>).first);
        expect(region.value.statusBarColor, Colors.transparent);
        expect(region.value.systemNavigationBarColor, Colors.transparent);
        expect(region.value.statusBarIconBrightness, icons);
        expect(region.value.systemNavigationBarIconBrightness, icons);
        await tester.pumpWidget(const SizedBox());
      });
    }
  }

  test('상단바가 있는 화면도 같은 막대 색이다', () {
    expect(appTheme(Brightness.light).appBarTheme.systemOverlayStyle, overlayStyle(Brightness.light));
  });

  test('첫 창 바탕(Android 자원·iOS 색 묶음)은 앱 바탕색과 같다', () {
    String hex(Color color) => color.toARGB32().toRadixString(16).toUpperCase().padLeft(8, '0');
    for (final (folder, tokens) in [('values', AppTokens.light), ('values-night', AppTokens.dark)]) {
      final xml = File('android/app/src/main/res/$folder/colors.xml').readAsStringSync();
      expect(xml, contains('<color name="launch_background">#${hex(tokens.surface)}</color>'), reason: folder);
    }
    final ios = File('ios/Runner/Assets.xcassets/LaunchBackground.colorset/Contents.json').readAsStringSync();
    for (final tokens in [AppTokens.light, AppTokens.dark]) {
      final value = hex(tokens.surface);
      expect(ios, contains(RegExp('"red": "0x${value.substring(2, 4)}",\\s*"green": "0x${value.substring(4, 6)}",\\s*"blue": "0x${value.substring(6)}"')));
    }
    expect(File('ios/Runner/Base.lproj/LaunchScreen.storyboard').readAsStringSync(), contains('<color key="backgroundColor" name="LaunchBackground"/>'));
  });

  testWidgets('데이터 팩 확인이 끝나기 전에 세션 앱이 내려가도, 깨진 팩의 로그가 남고 처리되지 않은 오류가 없다', (tester) async {
    final hash = Completer<bool>();
    final lines = <String?>[];
    final print = debugPrint;
    debugPrint = (message, {wrapWidth}) => lines.add(message);
    addTearDown(() => debugPrint = print);
    late Future<void> checking;
    await tester.pumpWidget(ProviderScope(
      overrides: [packCheckProvider.overrideWithValue((edition: '2026-12-29.1', verify: () => hash.future))],
      child: Consumer(builder: (context, ref, _) {
        WidgetsBinding.instance.addPostFrameCallback((_) => checking = checkPack(ref));
        return const SizedBox();
      }),
    ));
    await tester.pumpWidget(const SizedBox());
    hash.complete(false);
    await checking;
    await tester.pump();
    debugPrint = print;
    expect(tester.takeException(), isNull);
    expect(lines.single, allOf(contains('깨짐'), contains('2026-12-29.1')));
  });

  test('iOS 개인정보 명세는 앱이 부르는 필요 사유 API를 모두 적는다', () {
    final manifest = File('ios/Runner/PrivacyInfo.xcprivacy').readAsStringSync();
    String reasonsOf(String api) => RegExp('NSPrivacyAccessedAPICategory$api</string>\\s*<key>NSPrivacyAccessedAPITypeReasons</key>\\s*<array>(.*?)</array>', dotAll: true).firstMatch(manifest)?.group(1) ?? '';
    // 데이터 팩을 받기 전에 남은 공간을 본다(쓰기 전 확인: E174.1)
    expect(File('ios/Runner/AppDelegate.swift').readAsStringSync(), contains('volumeAvailableCapacityForImportantUsageKey'));
    expect(reasonsOf('DiskSpace'), contains('<string>E174.1</string>'));
    expect(reasonsOf('UserDefaults'), contains('<string>CA92.1</string>'));
    expect(File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync(), contains('PrivacyInfo.xcprivacy in Resources'));
  });

  test('쓰지 않는 데이터 팩을 지우지 못해도 예외가 밖으로 나가지 않는다', () {
    var asked = 0;
    cleanUnusedPacks(() {
      asked++;
      throw const FileSystemException('지우기 실패', 'x', OSError('Denied', 13));
    });
    expect(asked, 1);
  });

  group('백그라운드로 갈 때', () {
    test('체크포인트가 실패해도 자동 백업은 돈다', () async {
      final calls = <String>[];
      await pauseSession(
        checkpoint: () async {
          calls.add('checkpoint');
          throw StateError('database is locked');
        },
        backup: () async => calls.add('backup'),
      );
      expect(calls, ['checkpoint', 'backup']);
    });

    test('체크포인트가 끝난 뒤에 백업한다', () async {
      final calls = <String>[];
      final gate = Completer<void>();
      final done = pauseSession(
        checkpoint: () async {
          await gate.future;
          calls.add('checkpoint');
        },
        backup: () async => calls.add('backup'),
      );
      await pumpEventQueue();
      expect(calls, isEmpty);
      gate.complete();
      await done;
      expect(calls, ['checkpoint', 'backup']);
    });
  });
}
