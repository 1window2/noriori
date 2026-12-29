import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/bootstrap.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/start_gate.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_store/noriori_store.dart';

import 'fake_map.dart';
import 'real_pack_rig.dart';

/// 받은 데이터를 「지금 적용」: 거듭 눌러도 시작은 한 번이고, 도는 백업이 끝난 뒤에 세션을 닫는다 (ARCHITECTURE §3.6).
void main() {
  testWidgets('두 번 눌러도 다시 시작은 한 번이고, 적던 일이 끝난 뒤에 다시 연다', skip: noPack != null, (tester) async {
    useFakeMap();
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(paths, (_) async => Directory.systemTemp.path);
    addTearDown(() => messenger.setMockMethodCallHandler(paths, null));
    LocaleSettings.setLocaleSync(AppLocale.ko);
    final rig = (await tester.runAsync(RealPack.open))!;
    // 세션은 시험이 닫는다(다시 시작). 폴더만 지운다
    addTearDown(() => rig.dir.deleteSync(recursive: true));
    final world = PackWorld(network: rig.network, books: {AppLocale.ko: rig.book});
    var starts = 0;
    await tester.pumpWidget(TranslationProvider(
      child: StartGate(start: ({bool restoring = false}) async {
        starts++;
        return starts == 1 ? AppStart(StartReady(rig.session), world) : const AppStart(StartRetryLater('다시 열림', stage: StartStage.session), null);
      }),
    ));
    await tester.pump();
    await tester.pump();
    final restart = ProviderScope.containerOf(tester.element(find.byKey(const ValueKey('fake-map')))).read(restartProvider);
    final writing = Completer<void>();
    unawaited(rig.session.track(writing.future));
    restart();
    restart();
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(starts, 1, reason: '적던 일이 끝나기를 기다린다');
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    writing.complete();
    for (var i = 0; i < 20 && starts < 2; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pump(const Duration(milliseconds: 100));
    expect(starts, 2);
    expect(find.text(AppLocale.ko.buildSync().start.loading), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });
}
