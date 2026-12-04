import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

// 시작 때는 지금 언어의 이름 1벌만 읽고 나머지는 언어를 바꿀 때 읽는다 (9회차 점검 A10).
// 실제 판으로 돈다. 팩은 tools/sync_pack.sh로 넣는다.
final _skip = File('assets/pack/manifest.json').existsSync() ? null : '팩이 없다';

final class _FileAssets implements PackAssets {
  @override
  Future<String> manifestText() => File('assets/pack/manifest.json').readAsString();

  @override
  Future<String?> signatureText() async => null;

  @override
  Future<Uint8List> fileBytes(String name) => File('assets/pack/$name').readAsBytes();
}

final class _Rig {
  _Rig(this.session, this.books);

  final AppSession session;

  /// 견줄 답. 앱이 읽는 것과 따로 세 언어를 모두 읽어 둔다.
  final Map<AppLocale, NameBook> books;

  /// 한국어와 영어 이름이 다른 노선.
  String get line => books[AppLocale.ko]!.lines.keys.firstWhere(
        (id) => books[AppLocale.en]!.lines[id] != null && books[AppLocale.en]!.lines[id] != books[AppLocale.ko]!.lines[id],
      );

  /// 앱이 시작할 때처럼 한국어 1벌만 들고 있다.
  ProviderContainer container() => ProviderContainer(
        overrides: [
          sessionProvider.overrideWithValue(session),
          initialNameBooksProvider.overrideWithValue({AppLocale.ko: books[AppLocale.ko]!}),
          initialLanguageProvider.overrideWithValue(AppLocale.ko),
        ],
      );
}

Future<_Rig> _open() async {
  final dir = Directory.systemTemp.createTempSync('language');
  Map<AppLocale, NameBook>? books;
  final outcome = await ColdStart(
    paths: StorePaths(dir),
    assets: _FileAssets(),
    appBuild: 1,
    supportedPackSchema: supportedPackSchema,
    connect: openDirect,
    interpreter: (db) async {
      final network = Network(await NetworkReader(db).read());
      books = {
        for (final locale in AppLocale.values) locale: await PackReader(db, languages: nameLanguages(locale)).nameBook(),
      };
      return RideInterpreter(network);
    },
    now: () => DateTime.now().millisecondsSinceEpoch,
  ).run();
  final session = (outcome as StartReady).session;
  addTearDown(() async {
    await session.close();
    dir.deleteSync(recursive: true);
  });
  return _Rig(session, books!);
}

void main() {
  setUp(() {
    LocaleSettings.setLocaleSync(AppLocale.ko);
    addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
  });

  test('언어를 바꾸면 그 언어의 이름을 읽은 뒤 문구와 이름이 함께 바뀐다', () async {
    final rig = await _open();
    final container = rig.container();
    addTearDown(container.dispose);
    final line = rig.line;
    expect(container.read(nameBooksProvider).keys, [AppLocale.ko]);
    expect(container.read(nameBookProvider).lines[line], rig.books[AppLocale.ko]!.lines[line]);

    // 언어가 바뀌는 바로 그때 이름과 문구도 이미 새 언어다
    final seen = <(String?, AppLocale)>[];
    container.listen(
      languageProvider,
      (_, next) => seen.add((container.read(nameBookProvider).lines[line], LocaleSettings.currentLocale)),
    );
    await container.read(languageProvider.notifier).set(AppLocale.en);
    expect(seen, [(rig.books[AppLocale.en]!.lines[line], AppLocale.en)]);
    expect(container.read(nameBookProvider).lines, rig.books[AppLocale.en]!.lines);
    expect(container.read(nameBookProvider).operators, rig.books[AppLocale.en]!.operators);
    expect(container.read(nameBookProvider).routes, rig.books[AppLocale.en]!.routes);
    expect(await SettingStore(rig.session.db).read('language'), 'en');

    // 읽어 둔 언어로 돌아가면 다시 읽지 않는다
    final korean = container.read(nameBooksProvider)[AppLocale.ko];
    await container.read(languageProvider.notifier).set(AppLocale.ko);
    expect(identical(container.read(nameBookProvider), korean), isTrue);
    expect(container.read(nameBooksProvider).keys.toSet(), {AppLocale.ko, AppLocale.en});
  }, skip: _skip);

  test('이름을 읽는 동안 다른 언어를 또 고르면 마지막에 고른 언어가 남는다', () async {
    final rig = await _open();
    final container = rig.container();
    addTearDown(container.dispose);
    final first = container.read(languageProvider.notifier).set(AppLocale.ja);
    final second = container.read(languageProvider.notifier).set(AppLocale.en);
    await Future.wait([first, second]);
    expect(container.read(languageProvider), AppLocale.en);
    expect(LocaleSettings.currentLocale, AppLocale.en);
    expect(container.read(nameBookProvider).lines, rig.books[AppLocale.en]!.lines);
    expect(await SettingStore(rig.session.db).read('language'), 'en');
  }, skip: _skip);

  testWidgets('언어를 바꾼 직후 화면에 옛 언어의 이름이 남지 않는다', (tester) async {
    final rig = (await tester.runAsync(_open))!;
    final container = rig.container();
    addTearDown(container.dispose);
    final line = rig.line;
    final korean = rig.books[AppLocale.ko]!.lines[line]!;
    final english = rig.books[AppLocale.en]!.lines[line]!;
    await tester.pumpWidget(
      TranslationProvider(
        child: UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) => Column(
                children: [
                  Text(ref.watch(nameBookProvider).lines[line] ?? line),
                  Text(context.t.start.loading),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    final loadingKo = AppLocale.ko.buildSync().start.loading;
    final loadingEn = AppLocale.en.buildSync().start.loading;
    expect(find.text(korean), findsOneWidget);
    expect(find.text(loadingKo), findsOneWidget);
    await tester.runAsync(() => container.read(languageProvider.notifier).set(AppLocale.en));
    await tester.pump();
    expect(find.text(english), findsOneWidget);
    expect(find.text(loadingEn), findsOneWidget);
    expect(find.text(korean), findsNothing);
    expect(find.text(loadingKo), findsNothing);
  }, skip: _skip != null);
}
