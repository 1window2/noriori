import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/widgets/text_rules.dart';
import 'package:noriori/app/widgets/two_step_clear.dart';
import 'package:noriori/features/record/controller/line_search_controller.dart';
import 'package:noriori/features/record/controller/recent_search_controller.dart';
import 'package:noriori/features/record/ui/line_search_screen.dart';
import 'package:noriori/i18n/strings.g.dart';

import 'shown_text.dart';

/// 검색 화면의 최근 검색: 연 결과만 남고, 맨 위로 올라가고, 10개까지이며, 지우기는 5초 되돌리기가 있다.
final class _FakeSource implements RecentSearchSource {
  _FakeSource(this.pack, [this.raw]);

  /// 지금 판의 줄(맞은 까닭 없는 기본 부제).
  final Map<RecentSearchKey, SearchRow> pack;
  String? raw;

  @override
  Future<String?> read() async => raw;

  @override
  Future<void> write(String value) async => raw = value;

  @override
  Future<Map<RecentSearchKey, SearchRow>> resolve(List<RecentSearchKey> keys) async =>
      {for (final key in keys) key: ?pack[key]};

  List<String> get savedIds => [for (final item in jsonDecode(raw ?? '[]') as List) (item as Map)['id'] as String];
}

SearchRow _service(String id, String title) =>
    SearchRow(title: title, subtitle: '', lineId: '', serviceId: id, kind: 'service', id: id);

SearchRow _line(String id) => SearchRow(title: 'L $id', subtitle: 'Op', lineId: id, kind: 'line', id: id);

const _station = SearchRow(
  title: '山崎',
  subtitle: 'JR京都線',
  lineId: 'l_x',
  routeId: 'r_x',
  fromNode: 'n_yamazaki',
  kind: 'node',
  id: 'n_yamazaki',
);

/// 줄 제목·부제. NoWidowText는 끝줄 묶기 글자를 넣어 그린다
Finder _shown(String text) => find.byWidgetPredicate((widget) => (widget is NoWidowText && widget.text == text) || (widget is NamesText && widget.text == text));

Map<RecentSearchKey, SearchRow> _packOf(Iterable<SearchRow> rows) => {for (final row in rows) RecentSearchKey.of(row)!: row};

void main() {
  group('controller', () {
    var clock = 0;
    ProviderContainer container(_FakeSource source) {
      final made = ProviderContainer(overrides: [
        recentSearchSourceProvider.overrideWithValue(source),
        nowProvider.overrideWithValue(() => ++clock),
      ]);
      addTearDown(made.dispose);
      return made;
    }

    Future<RecentSearchController> loaded(ProviderContainer made) async {
      final controller = made.read(recentSearchProvider.notifier);
      await controller.loaded;
      return controller;
    }

    List<String?> ids(ProviderContainer made) => [for (final item in made.read(recentSearchProvider)) item.key.id];

    test('같은 것을 다시 열면 겹치지 않고 맨 위로 올라간다. 기본 부제로 바뀐다', () async {
      final lines = [for (var i = 0; i < 3; i++) _line('l$i')];
      final made = container(_FakeSource(_packOf(lines)));
      final recent = await loaded(made);
      for (final line in lines) {
        await recent.record(line);
      }
      expect(ids(made), ['l2', 'l1', 'l0']);
      // 찾을 때는 「옛 이름 …」이 붙은 줄이었다
      await recent.record(const SearchRow(title: 'L l0', subtitle: 'Op · 옛 이름 X', lineId: 'l0', kind: 'line', id: 'l0'));
      expect(ids(made), ['l0', 'l2', 'l1']);
      expect(made.read(recentSearchProvider).first.row.subtitle, 'Op');
    });

    test('같은 역이라도 노선이 다르면 다른 줄이다', () async {
      const other = SearchRow(title: '山崎', subtitle: '別線', lineId: 'l_y', routeId: 'r_y', fromNode: 'n_yamazaki', kind: 'node', id: 'n_yamazaki');
      final made = container(_FakeSource(_packOf([_station, other])));
      final recent = await loaded(made);
      await recent.record(_station);
      await recent.record(other);
      await recent.record(_station);
      expect([for (final item in made.read(recentSearchProvider)) item.key.lineId], ['l_x', 'l_y']);
    });

    test('10개까지만 남는다', () async {
      final lines = [for (var i = 0; i < 12; i++) _line('l$i')];
      final source = _FakeSource(_packOf(lines));
      final made = container(source);
      final recent = await loaded(made);
      for (final line in lines) {
        await recent.record(line);
      }
      expect(ids(made), [for (var i = 11; i >= 2; i--) 'l$i']);
      expect(source.savedIds, hasLength(recentSearchLimit));
    });

    test('한 줄 지우기와 모두 지우기는 앞 목록으로 그 차례대로 되돌린다', () async {
      final lines = [for (var i = 0; i < 4; i++) _line('l$i')];
      final source = _FakeSource(_packOf(lines));
      final made = container(source);
      final recent = await loaded(made);
      for (final line in lines) {
        await recent.record(line);
      }
      final before = ids(made);
      final removed = recent.remove(made.read(recentSearchProvider)[1]);
      expect(ids(made), ['l3', 'l1', 'l0']);
      await pumpEventQueue();
      expect(source.savedIds, ['l3', 'l1', 'l0']);
      recent.restore(removed);
      expect(ids(made), before);
      await pumpEventQueue();
      expect(source.savedIds, before);

      final cleared = recent.clearAll();
      expect(made.read(recentSearchProvider), isEmpty);
      await pumpEventQueue();
      expect(source.savedIds, isEmpty);
      recent.restore(cleared);
      expect(ids(made), before);
      await pumpEventQueue();
      expect(source.savedIds, before);
    });

    test('판에 없는 항목은 조용히 빠지고 다음 저장 때 지워진다', () async {
      final source = _FakeSource(_packOf([_line('l0'), _line('l1')]), jsonEncode([
        {'kind': 'line', 'id': 'l_gone', 't': 3},
        {'kind': 'line', 'id': 'l1', 't': 2},
        {'kind': 'bogus', 'id': 'x', 't': 1},
        {'kind': 'line', 'id': 'l0', 't': 1},
      ]));
      final made = container(source);
      final recent = await loaded(made);
      expect(ids(made), ['l1', 'l0']);
      expect(source.savedIds, contains('l_gone'), reason: '읽기만 해서는 지우지 않는다');
      await recent.record(_line('l0'));
      expect(source.savedIds, ['l0', 'l1']);
    });

    test('다시 열어도(새 세션) 저장된 목록과 차례가 그대로다', () async {
      final pack = _packOf([_line('l0'), _station, _service('s1', 'S1')]);
      final source = _FakeSource(pack);
      final first = container(source);
      final recent = await loaded(first);
      await recent.record(_line('l0'));
      await recent.record(_station);
      await recent.record(_service('s1', 'S1'));
      final saved = jsonDecode(source.raw!) as List;
      expect((saved[1] as Map)['lineId'], 'l_x');
      expect((saved[1] as Map)['routeId'], 'r_x');
      expect((saved[0] as Map).containsKey('lineId'), isFalse);
      first.dispose();
      final second = container(source);
      await loaded(second);
      expect(ids(second), ['s1', 'n_yamazaki', 'l0']);
      expect(second.read(recentSearchProvider)[1].row.fromNode, 'n_yamazaki');
    });

    test('ID를 모르는 열람 전용 줄과 세션 없는 화면은 남기지 않는다', () async {
      final made = container(_FakeSource(const {}));
      final recent = await loaded(made);
      await recent.record(const SearchRow(title: 'A', subtitle: '', lineId: 'l', routeId: 'r', focusNode: 'n'));
      expect(made.read(recentSearchProvider), isEmpty);
      final bare = ProviderContainer();
      addTearDown(bare.dispose);
      expect(bare.read(recentSearchProvider), isEmpty);
      await bare.read(recentSearchProvider.notifier).record(_line('l0'));
      expect(bare.read(recentSearchProvider), isEmpty);
    });
  });

  group('screen', () {
    // 앱 글꼴로 잰다. 시험 글꼴은 글자가 모두 정사각이라 좁은 폭의 줄바꿈이 실제와 다르다
    setUpAll(() async {
      final loader = FontLoader(appFontFamily);
      for (final weight in const ['Regular', 'Medium', 'Bold']) {
        loader.addFont(File('assets/fonts/Pretendard-$weight.otf').readAsBytes().then(ByteData.sublistView));
      }
      await loader.load();
    });

    tearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));

    Future<(ProviderContainer, _FakeSource, GoRouter)> pump(
      WidgetTester tester,
      AppLocale locale, {
      String? raw,
    }) async {
      tester.view.physicalSize = const Size(320 * 3, 640 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      LocaleSettings.setLocaleSync(locale);
      final s1 = _service('s1', 'Service One');
      final s2 = _service('s2', 'Service Two');
      final source = _FakeSource(_packOf([s1, s2, _station]), raw);
      final container = ProviderContainer(overrides: [
        recentSearchSourceProvider.overrideWithValue(source),
        // 찾을 때는 맞은 까닭이 붙은 부제다
        lineSearchProvider.overrideWith((ref, text) async => [
              const SearchRow(
                title: '山崎',
                subtitle: 'JR京都線 · 옛 이름 X',
                lineId: 'l_x',
                routeId: 'r_x',
                fromNode: 'n_yamazaki',
                kind: 'node',
                id: 'n_yamazaki',
              ),
              s1,
              s2,
            ]),
      ]);
      addTearDown(container.dispose);
      final router = GoRouter(initialLocation: '/search', routes: [
        GoRoute(path: '/search', builder: (_, _) => const LineSearchScreen()),
        GoRoute(path: '/map', builder: (_, _) => const Text('MAP')),
        GoRoute(path: '/journey', builder: (_, _) => const Text('JOURNEY')),
        GoRoute(path: '/service/:id', builder: (_, state) => Text('SERVICE ${state.pathParameters['id']}')),
      ]);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: TranslationProvider(
          child: MaterialApp.router(
            theme: appTheme(Brightness.light),
            routerConfig: router,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(maxTextScale)),
              child: child!,
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      return (container, source, router);
    }

    Future<void> search(WidgetTester tester) async {
      await tester.enterText(find.byType(TextField), '山崎');
      await tester.pumpAndSettle();
    }

    Future<void> openFromResults(WidgetTester tester, GoRouter router, String title) async {
      await search(tester);
      await tester.tap(_shown(title));
      await tester.pumpAndSettle();
      expect(find.textContaining('SERVICE'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      // 입력 칸의 지우기 단추로 비우면 최근 검색으로 돌아온다
      await tester.tap(find.byTooltip(const DefaultMaterialLocalizations().clearButtonTooltip));
      await tester.pumpAndSettle();
    }

    for (final locale in AppLocale.values) {
      testWidgets('${locale.languageCode}: 열면 남고, 지도 단추는 남기지 않으며, 지우기는 되돌릴 수 있다 (320dp·가장 큰 글자)', (tester) async {
        final (container, source, router) = await pump(tester, locale);
        final t = locale.buildSync();
        expect(find.text(t.journey.title), findsOneWidget);
        expect(findShown(t.search.prompt), findsOneWidget);
        expect(find.text(t.search.recent), findsNothing);

        // 지도 단추는 최근 검색에 남기지 않는다
        await search(tester);
        expect(find.byIcon(Icons.map_outlined), findsNWidgets(3), reason: '역 하나와 운행 계통 둘');
        await tester.tap(find.byIcon(Icons.map_outlined).first);
        await tester.pumpAndSettle();
        expect(find.text('MAP'), findsOneWidget);
        expect(container.read(recentSearchProvider), isEmpty);
        expect(source.raw, isNull);
        router.go('/search');
        await tester.pumpAndSettle();
        expect(findShown(t.search.prompt), findsOneWidget);

        // 여러 노선 한 번에 기록도 남기지 않는다
        await tester.tap(find.text(t.journey.title));
        await tester.pumpAndSettle();
        expect(find.text('JOURNEY'), findsOneWidget);
        router.pop();
        await tester.pumpAndSettle();
        expect(container.read(recentSearchProvider), isEmpty);

        await openFromResults(tester, router, 'Service One');
        await openFromResults(tester, router, 'Service Two');
        await openFromResults(tester, router, 'Service One');
        expect(source.savedIds, ['s1', 's2']);
        expect(findShown(t.search.prompt), findsNothing);
        expect(find.text(t.search.recent), findsOneWidget);
        // 시계는 머리줄 왼쪽에 하나뿐이다
        expect(find.byIcon(Icons.history), findsOneWidget);
        // 「여러 노선 한 번에 기록」 아래, 다시 연 것이 맨 위
        final journeyY = tester.getTopLeft(find.text(t.journey.title)).dy;
        final oneY = tester.getTopLeft(_shown('Service One')).dy;
        final twoY = tester.getTopLeft(_shown('Service Two')).dy;
        expect(journeyY < oneY && oneY < twoY, isTrue);
        // 지우기 단추는 작은 아이콘이어도 48dp를 누른다
        final removeButton = find.byTooltip(t.search.removeRecent).first;
        expect(tester.getSize(removeButton).width, greaterThanOrEqualTo(48));
        expect(tester.getSize(removeButton).height, greaterThanOrEqualTo(48));
        expect(tester.getSize(find.byTooltip(t.search.clearRecent)).height, greaterThanOrEqualTo(48));

        // 한 줄 지우기 + 되돌리기
        await tester.tap(removeButton);
        await tester.pumpAndSettle();
        expect(_shown('Service One'), findsNothing);
        expect(findShown(t.search.recentRemoved), findsOneWidget);
        expect(source.savedIds, ['s2']);
        await tester.tap(find.text(t.record.undo));
        await tester.pumpAndSettle();
        expect(source.savedIds, ['s1', 's2']);
        expect(tester.getTopLeft(_shown('Service One')).dy, lessThan(tester.getTopLeft(_shown('Service Two')).dy));

        // 모두 지우기(두 번 누름) + 되돌리기
        await tester.tap(find.byTooltip(t.search.clearRecent));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 400));
        expect(source.savedIds, ['s1', 's2'], reason: '한 번으로는 지우지 않는다');
        await tester.tap(find.text(t.search.clearRecentConfirm));
        await tester.pumpAndSettle();
        expect(findShown(t.search.prompt), findsOneWidget);
        expect(find.text(t.search.recent), findsNothing);
        expect(findShown(t.search.recentCleared), findsOneWidget);
        expect(source.savedIds, isEmpty);
        await tester.tap(find.text(t.record.undo));
        await tester.pumpAndSettle();
        expect(source.savedIds, ['s1', 's2']);
        expect(_shown('Service One'), findsOneWidget);
        expect(_shown('Service Two'), findsOneWidget);

        // 최근 검색의 줄을 누르면 찾기 결과와 같은 길로 열린다
        await tester.tap(_shown('Service Two'));
        await tester.pumpAndSettle();
        expect(find.text('SERVICE s2'), findsOneWidget);
        expect(source.savedIds, ['s2', 's1']);
        expect(tester.takeException(), isNull);
      });

      testWidgets('${locale.languageCode}: 역 줄은 기본 부제와 지도 단추가 있고, 지도 단추는 차례를 바꾸지 않는다', (tester) async {
        final (container, source, router) = await pump(tester, locale, raw: jsonEncode([
          {'kind': 'service', 'id': 's1', 't': 2},
          {'kind': 'node', 'id': 'n_yamazaki', 'lineId': 'l_x', 'routeId': 'r_x', 't': 1},
        ]));
        final t = locale.buildSync();
        expect(_shown('JR京都線'), findsOneWidget, reason: '맞은 까닭 없는 기본 부제');
        expect(find.byIcon(Icons.map_outlined), findsNWidgets(2), reason: '운행 계통과 역');
        expect(find.byTooltip(t.search.removeRecent), findsNWidgets(2));
        await tester.tap(find.byIcon(Icons.map_outlined).last);
        await tester.pumpAndSettle();
        expect(find.text('MAP'), findsOneWidget);
        expect(container.read(mapFocusProvider)?.node, 'n_yamazaki');
        expect([for (final item in container.read(recentSearchProvider)) item.key.id], ['s1', 'n_yamazaki']);
        router.go('/search');
        await tester.pumpAndSettle();
        expect(_shown('山崎'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    group('비우기 휴지통', () {
      final t = AppLocale.ko.buildSync();
      final raw = jsonEncode([
        {'kind': 'service', 'id': 's1', 't': 3},
        {'kind': 'node', 'id': 'n_yamazaki', 'lineId': 'l_x', 'routeId': 'r_x', 't': 2},
        {'kind': 'service', 'id': 's2', 't': 1},
      ]);
      final trash = find.byIcon(Icons.delete_outline);
      final confirm = find.text(t.search.clearRecentConfirm);

      /// 첫 누름 뒤 글이 다 나올 때까지.
      Future<void> arm(WidgetTester tester) async {
        await tester.tap(find.byType(TwoStepClear));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pump();
        expect(confirm, findsOneWidget);
        expect(trash, findsNothing);
      }

      void expectTrash(_FakeSource source) {
        expect(trash, findsOneWidget);
        expect(confirm, findsNothing);
        expect(source.savedIds, hasLength(3));
      }

      testWidgets('4초가 지나면 스스로 휴지통으로 돌아온다. 돌아온 뒤 다시 누르면 처음부터다', (tester) async {
        final (_, source, _) = await pump(tester, AppLocale.ko, raw: raw);
        await arm(tester);
        await tester.pump(const Duration(milliseconds: 3400));
        expect(confirm, findsOneWidget);
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();
        expectTrash(source);
        await arm(tester);
        expect(source.savedIds, hasLength(3));
        await tester.pumpAndSettle(const Duration(seconds: 5));
      });

      testWidgets('다른 곳 누름·밀기·글 적기·줄 열기·줄 지우기는 바로 거둔다', (tester) async {
        final (_, source, router) = await pump(tester, AppLocale.ko, raw: raw);
        await arm(tester);
        await tester.tap(find.text(t.search.recent));
        await tester.pumpAndSettle();
        expectTrash(source);
        // 손가락 없이 밀리는 것(화면 읽기·휠)도 거둔다
        await arm(tester);
        ScrollStartNotification(
          metrics: tester.state<ScrollableState>(find.byType(Scrollable).last).position,
          context: tester.element(find.byType(ListView)),
        ).dispatch(tester.element(_shown('Service Two')));
        await tester.pumpAndSettle();
        expectTrash(source);
        await arm(tester);
        await tester.enterText(find.byType(TextField), ' ');
        await tester.pumpAndSettle();
        expectTrash(source);
        await arm(tester);
        tester.widget<ListTile>(find.ancestor(of: _shown('Service One'), matching: find.byType(ListTile))).onTap!();
        await tester.pumpAndSettle();
        expect(find.text('SERVICE s1'), findsOneWidget);
        router.pop();
        await tester.pumpAndSettle();
        expectTrash(source);
        await arm(tester);
        await tester.tap(find.byTooltip(t.search.removeRecent).last);
        await tester.pumpAndSettle();
        expect(trash, findsOneWidget);
        expect(source.savedIds, hasLength(2));
      });

      testWidgets('빠르게 두 번 눌러도 지우지 않는다. 움직임 줄이기 설정에서도 같다', (tester) async {
        for (final still in [false, true]) {
          tester.platformDispatcher.accessibilityFeaturesTestValue = FakeAccessibilityFeatures(disableAnimations: still);
          addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
          final (container, source, _) = await pump(tester, AppLocale.ko, raw: raw);
          final at = tester.getCenter(find.byType(TwoStepClear));
          await tester.tapAt(at);
          await tester.pump();
          // 움직임을 줄이면 도중 없이 바로 글이다
          expect(trash, still ? findsNothing : findsOneWidget);
          await tester.pump(const Duration(milliseconds: 100));
          await tester.tapAt(at);
          await tester.pump(const Duration(milliseconds: 120));
          await tester.tapAt(at);
          await tester.pump(const Duration(milliseconds: 200));
          await tester.pump();
          expect(container.read(recentSearchProvider), hasLength(3));
          expect(confirm, findsOneWidget);
          await tester.tap(confirm);
          await tester.pumpAndSettle();
          expect(source.savedIds, isEmpty);
          expect(findShown(t.search.recentCleared), findsOneWidget);
          await tester.tap(find.text(t.record.undo));
          await tester.pumpAndSettle();
          expectTrash(source);
          await tester.pumpWidget(const SizedBox());
        }
      });

      for (final locale in AppLocale.values) {
        testWidgets('${locale.languageCode}: ×와 휴지통이 한 세로줄, 글은 머리줄 왼쪽에 맞고, 바뀌어도 오른쪽 끝과 머리글이 그대로다', (tester) async {
          await pump(tester, locale, raw: raw);
          final names = locale.buildSync();
          final axis = tester.getCenter(trash).dx;
          for (final x in find.byIcon(Icons.close).evaluate()) {
            expect(tester.getCenter(find.byElementPredicate((e) => e == x)).dx, moreOrLessEquals(axis, epsilon: .01));
          }
          // 오른쪽 여백은 왼쪽과 같은 24dp
          expect(320 - tester.getRect(trash).right, 24);
          final left = tester.getRect(find.byIcon(Icons.history)).left;
          expect(left, 24);
          for (final name in ['Service One', '山崎', 'Service Two']) {
            expect(tester.getRect(_shown(name)).left, left);
          }
          expect(tester.getRect(find.byIcon(Icons.alt_route)).left, left);
          // 지도 단추는 × 왼쪽 제 세로줄이고 글이 그 밑으로 들어가지 않는다
          for (final at in [0, 1, 2]) {
            expect(tester.getCenter(find.byIcon(Icons.map_outlined).at(at)).dx, axis - 48);
          }
          for (final name in ['Service One', '山崎', 'Service Two']) {
            expect(tester.getRect(_shown(name)).right, lessThanOrEqualTo(axis - 72));
          }

          final heading = tester.getRect(find.text(names.search.recent));
          final row = tester.getRect(_shown('Service One'));
          final confirm = find.text(names.search.clearRecentConfirm);
          await tester.tap(find.byType(TwoStepClear));
          await tester.pump();
          for (var i = 0; i < 20; i++) {
            await tester.pump(const Duration(milliseconds: 20));
            expect(tester.getRect(find.byType(TwoStepClear)).right, 308);
            expect(tester.getRect(find.text(names.search.recent)).topLeft, heading.topLeft);
            expect(tester.getRect(_shown('Service One')), row);
          }
          expect(tester.getRect(confirm).right, moreOrLessEquals(296, epsilon: .5));
          expect(tester.getSize(find.byType(TwoStepClear)).height, greaterThanOrEqualTo(48));
          expect(tester.getRect(confirm).left, greaterThan(heading.left));
          expect(tester.takeException(), isNull);
          await tester.pumpAndSettle(const Duration(seconds: 5));
        });
      }

      testWidgets('화면 읽기 이름은 상태를 따라 바뀌고 실행이 이어진다', (tester) async {
        final handle = tester.ensureSemantics();
        final (_, source, _) = await pump(tester, AppLocale.ko, raw: raw);
        tester.semantics.tap(find.semantics.byLabel(t.search.clearRecent));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pump();
        expect(find.semantics.byLabel(t.search.clearRecent), findsNothing);
        tester.semantics.tap(find.semantics.byLabel(t.search.clearRecentConfirm));
        await tester.pumpAndSettle();
        expect(source.savedIds, isEmpty);
        handle.dispose();
      });
    });
  });
}
