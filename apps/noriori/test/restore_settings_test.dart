import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/bootstrap.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/start_gate.dart';
import 'package:noriori/features/data/controller/backup_controller.dart';
import 'package:noriori/features/data/ui/restore_screen.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import 'fake_map.dart';
import 'real_pack_rig.dart';

// 복원·병합으로 들어온 설정은 앱을 다시 켜지 않아도 바로 적용된다. 실제 판으로 돈다

BackupContents _contents(Map<String, String> settings) => BackupContents(trips: const [], rides: const [], visits: const [], settings: settings);

const _saved = {'language': 'en', 'theme': 'dark', 'map_style': 'terrain', 'show_closed': '0', 'show_branches': '0'};

void main() {
  setUp(() {
    LocaleSettings.setLocaleSync(AppLocale.ko);
    addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
    // 백업 폴더를 고르지 않은 기기
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('app.noriori/backup_folder');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  });

  test('병합하면 언어·테마·지도 스타일·표시 설정이 바로 바뀌고 거울 파일에도 남는다. 이미 고른 설정은 그대로다', () async {
    final rig = await RealPack.open();
    addTearDown(rig.close);
    final mirrored = <Object>[];
    final container = ProviderContainer(overrides: [
      sessionProvider.overrideWithValue(rig.session),
      networkProvider.overrideWithValue(rig.network),
      initialNameBooksProvider.overrideWithValue({AppLocale.ko: rig.book}),
      languageMirrorProvider.overrideWithValue((language) async => mirrored.add(language)),
      themeMirrorProvider.overrideWithValue((theme) async => mirrored.add(theme)),
    ]);
    addTearDown(container.dispose);
    final sub = container.listen(backupControllerProvider, (_, _) {});
    addTearDown(sub.close);
    final backup = container.read(backupControllerProvider.notifier);
    await pumpEventQueue();
    expect(container.read(languageProvider), AppLocale.ko);

    await backup.commit(await backup.offerContents(_contents(_saved)));
    expect(container.read(languageProvider), AppLocale.en);
    expect(LocaleSettings.currentLocale, AppLocale.en);
    expect(container.read(nameBooksProvider).keys, contains(AppLocale.en), reason: '이름도 그 언어로 읽어 둔다');
    expect(container.read(themeChoiceProvider), ThemeChoice.dark);
    expect(container.read(mapStyleChoiceProvider), MapStyleChoice.terrain);
    final options = container.read(displayOptionsProvider);
    expect((options.showClosed, options.showArchive, options.showBranches), (false, true, false));
    expect(mirrored, [ThemeChoice.dark, AppLocale.en]);

    // 병합은 이미 있는 설정을 덮지 않는다. 화면도 그대로다
    await backup.commit(await backup.offerContents(_contents({'language': 'ja', 'theme': 'light', 'map_style': 'standard', 'show_closed': '1'})));
    expect(container.read(languageProvider), AppLocale.en);
    expect(container.read(themeChoiceProvider), ThemeChoice.dark);
    expect(container.read(mapStyleChoiceProvider), MapStyleChoice.terrain);
    expect(container.read(displayOptionsProvider).showClosed, isFalse);
  }, skip: noPack);

  for (final (name, saved) in const [
    ('지도 스타일이 없는 옛 파일', {'theme': 'dark'}),
    ('모르는 지도 스타일이 든 더 새로운 파일', {'theme': 'dark', 'map_style': 'satellite'}),
  ]) {
    test('$name을 복원하면 지도 스타일은 기본값이고 나머지 설정은 들어온다', () async {
      final rig = await RealPack.open();
      addTearDown(rig.close);
      final container = ProviderContainer(overrides: [
        sessionProvider.overrideWithValue(rig.session),
        networkProvider.overrideWithValue(rig.network),
        initialNameBooksProvider.overrideWithValue({AppLocale.ko: rig.book}),
      ]);
      addTearDown(container.dispose);
      final sub = container.listen(backupControllerProvider, (_, _) {});
      addTearDown(sub.close);
      final backup = container.read(backupControllerProvider.notifier);
      await pumpEventQueue();
      await backup.commit(await backup.offerContents(_contents(saved)));
      expect(container.read(themeChoiceProvider), ThemeChoice.dark);
      expect(container.read(mapStyleChoiceProvider), MapStyleChoice.plain);
      // 다시 켜도 같다
      expect(await readMapStyleChoice(SettingStore(rig.session.db)), MapStyleChoice.plain);
    }, skip: noPack);
  }

  test('설정 화면에서 고르는 값은 모두 백업에 들어간다', () async {
    final rig = await RealPack.open();
    addTearDown(rig.close);
    final container = ProviderContainer(overrides: [
      sessionProvider.overrideWithValue(rig.session),
      networkProvider.overrideWithValue(rig.network),
      initialNameBooksProvider.overrideWithValue({AppLocale.ko: rig.book}),
    ]);
    addTearDown(container.dispose);
    final settings = SettingStore(rig.session.db);
    Future<Map<String, String>> stored() async => {
          for (final row in await rig.session.db.select(rig.session.db.settingTable).get()) row.key: row.value,
        };
    final before = await stored();
    await container.read(languageProvider.notifier).set(AppLocale.ja);
    await container.read(themeChoiceProvider.notifier).set(ThemeChoice.light);
    await container.read(mapStyleChoiceProvider.notifier).set(MapStyleChoice.standard);
    await container
        .read(displayOptionsProvider.notifier)
        .set(const DisplayOptions(showClosed: false, showArchive: false, showBranches: false, carryover: false));
    final chosen = {
      for (final MapEntry(:key, :value) in (await stored()).entries)
        if (before[key] != value) key: value,
    };
    expect(chosen, hasLength(7));
    final backedUp = (await rig.session.records.snapshot()).settings;
    expect({for (final key in chosen.keys) key: backedUp[key]}, chosen);
    expect(await readMapStyleChoice(settings), MapStyleChoice.standard);
  }, skip: noPack);

  testWidgets('격리 사본을 닫지 못해도(공간 부족) 복원 전용 화면을 나가 앱을 쓴다', (tester) async {
    useFakeMap();
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final rig = (await tester.runAsync(RealPack.open))!;
    addTearDown(rig.close);
    // 닫은 사본을 옮길 폴더 자리에 파일이 있어 폴더를 만들지 못한다
    File('${rig.dir.path}/quarantine/closed').createSync(recursive: true);
    expect(rig.session.closeQuarantine, throwsA(isA<FileSystemException>()));
    await tester.pumpWidget(
      TranslationProvider(
        child: StartGate(
          start: ({bool restoring = false}) async => restoring
              ? AppStart(StartReady(rig.session), PackWorld(network: rig.network, books: {AppLocale.ko: rig.book}))
              : const AppStart(StartRestoreOnly([]), null),
        ),
      ),
    );
    await tester.pump();
    final ko = AppLocale.ko.buildSync();
    await tester.tap(find.text(ko.start.restoreAction));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.text(ko.data.finish));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byType(RestoreScreen), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }, skip: noPack != null);

  testWidgets('복원 전용 화면에서 들어온 설정을 앱 본체가 이어받는다', (tester) async {
    useFakeMap();
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final rig = (await tester.runAsync(RealPack.open))!;
    addTearDown(rig.close);
    final world = PackWorld(network: rig.network, books: {AppLocale.ko: rig.book});
    await tester.pumpWidget(
      TranslationProvider(
        child: StartGate(
          start: ({bool restoring = false}) async =>
              restoring ? AppStart(StartReady(rig.session), world) : const AppStart(StartRestoreOnly([]), null),
        ),
      ),
    );
    await tester.pump();
    final ko = AppLocale.ko.buildSync();
    await tester.tap(find.text(ko.start.restoreAction));
    await tester.pump();
    await tester.pump();
    final container = ProviderScope.containerOf(tester.element(find.byType(RestoreScreen)));
    await tester.runAsync(() async {
      final backup = container.read(backupControllerProvider.notifier);
      await backup.commit(await backup.offerContents(_contents(_saved)));
    });
    await tester.pump();
    ThemeMode? mode() => tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode;
    expect(mode(), ThemeMode.dark);
    await tester.tap(find.text(AppLocale.en.buildSync().data.finish));
    await tester.pump();
    expect(find.byType(RestoreScreen), findsNothing);
    expect(mode(), ThemeMode.dark);
    final app = ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
    expect(app.read(languageProvider), AppLocale.en);
    expect(app.read(mapStyleChoiceProvider), MapStyleChoice.terrain);
    expect(app.read(displayOptionsProvider).showClosed, isFalse);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }, skip: noPack != null);
}
