import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/router.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/features/data/ui/blocked_start_screen.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart' show DisplayOptions;

import 'shown_text.dart';

Widget _app(Widget child) => TranslationProvider(child: child);

/// 저장소 없이 테마 값만 바꾼다.
final class _FakeTheme extends ThemeController {
  _FakeTheme(this.value);

  final ValueNotifier<ThemeChoice> value;

  @override
  ThemeChoice build() => value.value;

  @override
  Future<void> set(ThemeChoice next) async {
    value.value = next;
    state = next;
  }
}

void main() {
  testWidgets('탭을 옮겨도 판 번호가 보인다', (tester) async {
    await tester.pumpWidget(
      _app(
        ProviderScope(
          overrides: [
            editionProvider.overrideWithValue('2026-11-02'),
            packFactsProvider.overrideWith(
              (ref) async => const PackFacts(stations: 11005, lines: 766),
            ),
          ],
          child: MaterialApp.router(
            theme: appTheme(Brightness.light),
            routerConfig: buildRouter(map: const Text('지도 자리')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('지도 자리'), findsOneWidget);

    await tester.tap(find.text('설정'));
    await tester.pumpAndSettle();
    expect(find.text('2026-11-02'), findsOneWidget);
    expect(findShown('역 11,005곳 · 노선 766개'), findsOneWidget);
  });

  // 9회차 4차 점검 R4B-19: 주소의 시기가 아는 값이 아니면 화면을 짓다 던지지 않는다
  testWidgets('모르는 시기의 분류 주소는 기록 탭으로 돌아간다', (tester) async {
    final router = buildRouter(map: const Text('지도 자리'));
    await tester.pumpWidget(
      _app(
        ProviderScope(
          overrides: [
            editionProvider.overrideWithValue('2026-11-02'),
            packFactsProvider.overrideWith((ref) async => const PackFacts(stations: 1, lines: 1)),
          ],
          child: MaterialApp.router(theme: appTheme(Brightness.light), routerConfig: router),
        ),
      ),
    );
    await tester.pumpAndSettle();
    router.go('/record/browse/someday/jr');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(router.routerDelegate.currentConfiguration.uri.path, '/record');
    router.go('/record/browse/someday/jr/o_x');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(router.routerDelegate.currentConfiguration.uri.path, '/record');
  });

  // 9회차 4차 점검 R4B-18: 옛 역·노선 표시는 폐역·폐선 표시가 꺼지면 선택기의 막대처럼 꺼진다
  testWidgets('설정의 옛 역·노선 표시는 폐역·폐선 표시가 꺼져 있으면 누를 수 없다', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Future<void> open(DisplayOptions options) async {
      await tester.pumpWidget(
        _app(
          ProviderScope(
            key: ValueKey(options.showClosed),
            overrides: [
              editionProvider.overrideWithValue('2026-11-02'),
              packFactsProvider.overrideWith((ref) async => const PackFacts(stations: 1, lines: 1)),
              initialDisplayOptionsProvider.overrideWithValue(options),
            ],
            child: MaterialApp.router(theme: appTheme(Brightness.light), routerConfig: buildRouter(map: const Text('지도 자리'))),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('설정'));
      await tester.pumpAndSettle();
    }

    final t = AppLocale.ko.buildSync().settings;
    SwitchListTile tile(String title) => tester.widget<SwitchListTile>(findWithShown(SwitchListTile, title));
    await open(const DisplayOptions());
    expect(tile(t.showArchive).onChanged, isNotNull);
    await open(const DisplayOptions(showClosed: false));
    expect(tile(t.showArchive).onChanged, isNull);
    expect(tile(t.showClosed).onChanged, isNotNull);
    expect(tile(t.showBranches).onChanged, isNotNull);
  });

  testWidgets('설정에서 테마를 고를 수 있고 앱에 적용된다', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final choice = ValueNotifier(ThemeChoice.system);
    await tester.pumpWidget(
      _app(
        ProviderScope(
          overrides: [
            editionProvider.overrideWithValue('2026-11-02'),
            packFactsProvider.overrideWith((ref) async => const PackFacts(stations: 1, lines: 1)),
            themeChoiceProvider.overrideWith(() => _FakeTheme(choice)),
          ],
          child: Consumer(
            builder: (context, ref, _) => MaterialApp.router(
              theme: appTheme(Brightness.light),
              darkTheme: appTheme(Brightness.dark),
              themeMode: ref.watch(themeChoiceProvider).mode,
              routerConfig: buildRouter(map: const Text('지도 자리')),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('설정'));
    await tester.pumpAndSettle();
    expect(find.text('테마'), findsOneWidget);
    expect(find.text('시스템 설정'), findsOneWidget);
    await tester.tap(find.text('다크'));
    await tester.pumpAndSettle();
    expect(choice.value, ThemeChoice.dark);
    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.themeMode, ThemeMode.dark);
  });

  testWidgets('데이터 출처를 설정에서 볼 수 있다', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(
        ProviderScope(
          overrides: [
            editionProvider.overrideWithValue('2026-11-02'),
            packFactsProvider.overrideWith(
              (ref) async => const PackFacts(stations: 1, lines: 1),
            ),
          ],
          child: MaterialApp.router(
            theme: appTheme(Brightness.light),
            routerConfig: buildRouter(map: const Text('지도 자리')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('설정'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('데이터 출처'));
    await tester.pumpAndSettle();
    expect(find.textContaining('CC BY-SA 4.0'), findsWidgets);
    expect(findShownContaining('国土数値情報（鉄道データ）'), findsOneWidget);
    expect(find.text('OpenFreeMap'), findsOneWidget);
    expect(find.text('나무위키'), findsOneWidget);
  });

  testWidgets('기록 탭 첫 화면에서만 셸이 「+」 단추를 달고 스낵바가 뜨면 단추가 그 위로 비켜선다', (tester) async {
    final router = buildRouter(map: const Text('지도 자리'));
    await tester.pumpWidget(
      _app(
        ProviderScope(
          overrides: [
            editionProvider.overrideWithValue('2026-11-02'),
            packFactsProvider.overrideWith((ref) async => const PackFacts(stations: 1, lines: 1)),
          ],
          child: MaterialApp.router(theme: appTheme(Brightness.light), routerConfig: router),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(FloatingActionButton), findsNothing);
    router.go('/record');
    await tester.pumpAndSettle();
    final fab = find.byType(FloatingActionButton);
    expect(fab, findsOneWidget);
    expect(find.byTooltip('기록 추가'), findsOneWidget);
    final resting = tester.getRect(fab);
    ScaffoldMessenger.of(tester.element(fab)).showSnackBar(const SnackBar(content: Text('되돌리기 안내')));
    await tester.pumpAndSettle();
    final snack = tester.getRect(find.byType(SnackBar));
    expect(tester.getRect(fab).bottom, lessThanOrEqualTo(snack.top));
    expect(tester.getRect(fab).top, lessThan(resting.top));
    ScaffoldMessenger.of(tester.element(fab)).removeCurrentSnackBar();
    await tester.pumpAndSettle();
    router.go('/settings');
    await tester.pumpAndSettle();
    expect(find.byType(FloatingActionButton), findsNothing);
  });

  test('글꼴 라이선스가 앱 라이선스에 들어간다', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    registerFontLicense();
    final entries = await LicenseRegistry.licenses.toList();
    final font = entries.singleWhere((entry) => entry.packages.contains(appFontFamily));
    expect(font.paragraphs.map((p) => p.text).join(), contains('SIL OPEN FONT LICENSE'));
  });

  testWidgets('손상 화면에는 기록을 지우는 길이 없다', (tester) async {
    await tester.pumpWidget(
      _app(const MaterialApp(home: BlockedStartScreen.restoreOnly())),
    );
    await tester.pumpAndSettle();
    expect(findShown('기록 파일 손상'), findsOneWidget);
    expect(findShownContaining('삭제'), findsNothing);
    expect(findShownContaining('초기화'), findsNothing);
  });
}
