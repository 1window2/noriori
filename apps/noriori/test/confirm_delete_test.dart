import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori/app/router.dart' show screenPage;
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/widgets/confirm_delete.dart';
import 'package:noriori/app/widgets/text_rules.dart';
import 'package:noriori/features/data/ui/deleted_screen.dart';
import 'package:noriori/features/record/controller/journey_controller.dart';
import 'package:noriori/features/record/ui/ride_query_bar.dart';
import 'package:noriori/features/record/controller/ride_query_controller.dart';
import 'package:noriori/features/record/ui/journey_screen.dart';
import 'package:noriori/features/record/ui/map_sheets.dart';
import 'package:noriori/features/record/ui/record_edit_screen.dart';
import 'package:noriori/features/record/ui/record_list_screen.dart';
import 'package:noriori/features/record/ui/trip_screens.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import 'shown_text.dart';

// 지우기 전에 묻는 창 (DESIGN §8.2 삭제 확인, 사용자 결정 2026-12-22).

final _skip = !File('assets/pack/manifest.json').existsSync();

/// 줄바꿈용 이음표를 뺀 글이 [text]인 자리.
Finder _shown(String text) => find.byWidgetPredicate((w) => w is Text && spoken(w.data ?? '') == text);

const _ok = ValueKey('confirm-delete');
const _tripDissolve = ValueKey('trip-dissolve');
const _tripDelete = ValueKey('trip-delete');
const _today = '2026-12-21';
final _now = DateTime.utc(2026, 12, 21, 3).millisecondsSinceEpoch;

final class _FileAssets implements PackAssets {
  @override
  Future<String> manifestText() => File('assets/pack/manifest.json').readAsString();

  @override
  Future<String?> signatureText() async => null;

  @override
  Future<Uint8List> fileBytes(String name) => File('assets/pack/$name').readAsBytes();
}

Widget _app(RouterConfig<Object> router, {AppLocale locale = AppLocale.ko, double scale = 1, Brightness brightness = Brightness.light}) =>
    TranslationProvider(
      child: MaterialApp.router(
        theme: appTheme(brightness),
        locale: locale.flutterLocale,
        supportedLocales: AppLocaleUtils.supportedLocales,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: (context, child) =>
            MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
        routerConfig: router,
      ),
    );

void main() {
  setUpAll(() async {
    final loader = FontLoader('Pretendard');
    for (final weight in const ['Regular', 'Medium', 'Bold']) {
      loader.addFont(File('assets/fonts/Pretendard-$weight.otf').readAsBytes().then(ByteData.sublistView));
    }
    await loader.load();
  });

  group('창', () {
    final answers = <bool>[];
    setUp(answers.clear);

    Future<BuildContext> pump(
      WidgetTester tester, {
      AppLocale locale = AppLocale.ko,
      double width = 390,
      double scale = 1,
      Brightness brightness = Brightness.light,
      String title = '기록 삭제',
      List<String> lines = const ['가 → 나'],
    }) async {
      LocaleSettings.setLocaleSync(locale);
      addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
      tester.view.physicalSize = Size(width, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      late BuildContext at;
      final router = GoRouter(routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => Scaffold(
            body: Builder(builder: (context) {
              at = context;
              return TextButton(
                onPressed: () async => answers.add(await confirmDelete(context, title: title, lines: lines)),
                child: const Text('열기'),
              );
            }),
          ),
        ),
      ]);
      await tester.pumpWidget(_app(router, locale: locale, scale: scale, brightness: brightness));
      return at;
    }

    testWidgets('「삭제」만 참이고 「취소」·바깥·뒤로는 거짓이다', (tester) async {
      await pump(tester);
      for (final (close, answer) in <(Future<void> Function(), bool)>[
        (() => tester.tap(find.byKey(_ok)), true),
        (() => tester.tap(find.text('취소')), false),
        (() => tester.tapAt(const Offset(5, 5)), false),
        (() async => tester.binding.handlePopRoute(), false),
      ]) {
        await tester.tap(find.text('열기'));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsOneWidget);
        expect(answers, isEmpty);
        await close();
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(answers, [answer]);
        answers.clear();
      }
      expect(find.text('열기'), findsOneWidget, reason: '아래 화면은 닫히지 않는다');
    });

    testWidgets('빠르게 두 번: 창은 하나만 뜨고, 단추를 두 번 눌러도 아래 화면이 닫히지 않는다', (tester) async {
      final at = await pump(tester);
      final first = confirmDelete(at, title: '하나', lines: const []);
      final second = confirmDelete(at, title: '둘', lines: const []);
      expect(await second, isFalse);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(_shown('하나'), findsOneWidget);
      final press = tester.widget<FilledButton>(find.byKey(_ok)).onPressed!;
      press();
      press();
      await tester.pumpAndSettle();
      expect(await first, isTrue);
      expect(find.text('열기'), findsOneWidget);
      // 닫힌 뒤에는 다시 물을 수 있다
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.text('취소'));
      await tester.pumpAndSettle();
    });

    for (final brightness in Brightness.values) {
      testWidgets('취소가 왼쪽 보통 단추, 삭제가 오른쪽 빨간 단추이고 글자가 또렷하다 (${brightness.name})', (tester) async {
        await pump(tester, brightness: brightness);
        await tester.tap(find.text('열기'));
        await tester.pumpAndSettle();
        final scheme = Theme.of(tester.element(find.byKey(_ok))).colorScheme;
        final style = tester.widget<FilledButton>(find.byKey(_ok)).style!;
        final (ground, ink) = (style.backgroundColor!.resolve({})!, style.foregroundColor!.resolve({})!);
        expect((ground, ink), (scheme.error, scheme.onError));
        final (a, b) = (ground.computeLuminance(), ink.computeLuminance());
        expect(((a > b ? a : b) + .05) / ((a > b ? b : a) + .05), greaterThanOrEqualTo(4.5));
        expect(tester.getCenter(find.text('취소')).dx, lessThan(tester.getCenter(find.byKey(_ok)).dx));
        await tester.tap(find.text('취소'));
        await tester.pumpAndSettle();
      });
    }

    for (final locale in AppLocale.values) {
      testWidgets('320dp·가장 큰 글자에서 넘치지 않는다 (${locale.languageCode})', (tester) async {
        final t = locale.buildSync();
        for (final title in [
          t.confirmDelete.ride,
          t.confirmDelete.rides(n: 128),
          t.confirmDelete.journey,
          t.confirmDelete.trip,
          t.confirmDelete.visit,
        ]) {
          await pump(tester, locale: locale, width: 320, scale: maxTextScale, title: title, lines: [
            'Shin-Hakodate-Hokuto → Minami-Aso Mizu-no-Umareru-Sato Hakusui-Kōgen · ${t.confirmDelete.tripRides(n: 128)}',
            t.deleted.keep(days: restoreDays),
          ]);
          await tester.tap(find.text('열기'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          for (final button in [find.byKey(_ok), find.text(t.record.cancel)]) {
            final rect = tester.getRect(button);
            expect(rect.left >= 0 && rect.right <= 320 && rect.bottom <= 700, isTrue);
          }
          await tester.tap(find.text(t.record.cancel));
          await tester.pumpAndSettle();
          await tester.pumpWidget(const SizedBox());
        }
      });
    }
  });

  test('되돌리기 시간을 단추·창의 글로 적지 않는다. 5초는 알림이 스스로 보인다', () {
    final hint = RegExp(r'5초|5秒|5 sec|five sec', caseSensitive: false);
    for (final locale in AppLocale.values) {
      final text = File('lib/i18n/${locale.languageCode}.i18n.json').readAsStringSync();
      expect(hint.allMatches(text), isEmpty, reason: locale.languageCode);
    }
  });

  group('모든 삭제 자리 (실제 판)', skip: _skip ? '팩이 없다' : null, () {
    late Directory dir;
    late AppSession session;
    late Network network;
    late NameBook book;
    late GoRouter router;
    final t = AppLocale.ko.buildSync();

    setUpAll(() async {
      if (_skip) return;
      dir = Directory.systemTemp.createTempSync('confirm_delete');
      session = (await ColdStart(
        paths: StorePaths(dir),
        assets: _FileAssets(),
        appBuild: 19,
        connect: openDirect,
        interpreter: (db) async {
          network = Network(await NetworkReader(db).read());
          book = await PackReader(db).nameBook();
          return RideInterpreter(network);
        },
        now: () => _now,
      ).run() as StartReady)
          .session;
    });

    tearDown(() async {
      if (_skip) return;
      for (final table in ['ride_cache', 'ride_leg_cache', 'ride_edge', 'ride_node', 'visit_cache', 'visit', 'ride', 'trip']) {
        await session.db.customStatement('DELETE FROM $table');
      }
    });

    tearDownAll(() async {
      if (_skip) return;
      await session.db.close();
      dir.deleteSync(recursive: true);
    });

    Ride ride(String id, String from, String to, {String? date = '2026-05-02', String? journey, int? seq, String? trip, int at = 1000}) {
      final found = planJourney(network, from, to,
          date: date == null ? null : DateSpan.parse(date), today: _today, via: const [], viaChange: const []) as Journey;
      return Ride(
        rideId: RideId(id),
        datasetVersion: 'v',
        createdAt: at,
        updatedAt: at,
        deviceId: 'd',
        dateInput: date,
        tripId: trip == null ? null : TripId(trip),
        fromAlighted: true,
        toAlighted: true,
        journeyId: journey == null ? null : RideId(journey),
        journeySeq: seq,
        legs: [
          for (final (i, leg) in found.legs.indexed)
            RideLeg(
              seq: i,
              lineId: LineId(leg.lineId),
              routeId: RouteId(leg.routeId),
              fromNode: NodeId(leg.from),
              toNode: NodeId(leg.to),
              lineLabel: '노선',
              fromLabel: leg.from,
              toLabel: leg.to,
            ),
        ],
      );
    }

    Future<void> settle(WidgetTester tester, [int times = 20]) async {
      for (var i = 0; i < times; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
        await tester.pump(const Duration(milliseconds: 40));
      }
    }

    Future<void> open(WidgetTester tester, String path, {List<Object> rows = const [], Future<String>? device}) async {
      LocaleSettings.setLocaleSync(AppLocale.ko);
      tester.view.physicalSize = const Size(390, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.runAsync(() => session.records.apply(Change(before: const [], after: [...rows.cast()])));
      router = GoRouter(initialLocation: '/', routes: [
        GoRoute(path: '/', builder: (context, state) => const Scaffold(body: Text('처음'))),
        GoRoute(
          path: '/list',
          builder: (context, state) => Scaffold(
            appBar: AppBar(actions: const [RideQueryActions(scope: RideScope.home)]),
            body: const RecordListScreen(),
          ),
        ),
        GoRoute(path: '/visits', builder: (context, state) => const Scaffold(body: VisitListView())),
        GoRoute(path: '/deleted', builder: (context, state) => const DeletedScreen()),
        GoRoute(path: '/files', builder: (context, state) => const Scaffold(body: SingleChildScrollView(child: ImportedFilesSection()))),
        // 앱과 같은 넘김 효과로 연다. builder로 두면 화면이 한순간에 사라져 밀려나는 동안의 일이 드러나지 않는다
        GoRoute(path: '/trip/:id', pageBuilder: (context, state) => screenPage(state, TripDetailScreen(tripId: state.pathParameters['id']!))),
        GoRoute(path: '/record/journey/:key', builder: (context, state) => JourneyEditScreen(journeyKey: state.pathParameters['key']!)),
        GoRoute(path: '/record/:id', builder: (context, state) => RecordEditScreen(rideId: state.pathParameters['id']!)),
      ]);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          sessionProvider.overrideWithValue(session),
          networkProvider.overrideWithValue(network),
          nameBookProvider.overrideWithValue(book),
          editionProvider.overrideWithValue(session.pack.edition),
          todayProvider.overrideWithValue(_today),
          nowProvider.overrideWithValue(() => _now),
          journeyWorkerProvider.overrideWith((ref) async => null),
          if (device != null) deviceIdProvider.overrideWith((ref) => device),
        ],
        child: _app(router),
      ));
      unawaited(router.push(path));
      await settle(tester);
    }

    /// 여정 화면의 ⋮ 메뉴를 연다.
    Future<void> menu(WidgetTester tester) async {
      await tester.tap(find.byKey(const ValueKey('trip-menu')));
      await settle(tester, 8);
    }

    Future<void> close(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await settle(tester, 5);
    }

    Future<Set<String>> gone(WidgetTester tester) async {
      final all = (await tester.runAsync(session.records.snapshot))!;
      return {
        for (final row in all.rides) if (row.isDeleted) row.rideId.value,
        for (final row in all.visits) if (row.isDeleted) row.visitId.value,
        for (final row in all.trips) if (row.isDeleted) row.tripId.value,
      };
    }

    /// 누르면 창 하나가 뜨고 아무것도 지워지지 않는다. 취소하면 그대로, 삭제하면 [ids]만 지워지고 되돌리기로 모두 돌아온다.
    Future<void> check(WidgetTester tester, Future<void> Function() press, {required String title, required String body, required Set<String> ids, String? reopen}) async {
      await press();
      await settle(tester, 8);
      final dialog = find.byType(AlertDialog);
      expect(dialog, findsOneWidget);
      expect(find.descendant(of: dialog, matching: _shown(title)), findsOneWidget);
      expect([for (final e in find.descendant(of: dialog, matching: find.byType(Text)).evaluate()) spoken((e.widget as Text).data ?? '')], contains(body));
      expect(find.descendant(of: dialog, matching: _shown(t.deleted.keep(days: restoreDays))), findsOneWidget);
      expect(await gone(tester), isEmpty);
      await tester.tap(find.descendant(of: dialog, matching: find.text(t.record.cancel)));
      await settle(tester, 8);
      expect(dialog, findsNothing);
      expect(await gone(tester), isEmpty);
      expect(find.text(t.record.undo), findsNothing);
      await press();
      await settle(tester, 8);
      await tester.tap(find.byKey(_ok));
      await settle(tester);
      expect(dialog, findsNothing, reason: '한 번만 묻는다');
      expect(await gone(tester), ids);
      await tester.tap(find.text(t.record.undo));
      await settle(tester);
      expect(await gone(tester), isEmpty);
    }

    testWidgets('기록 하나 (목록)', (tester) async {
      await open(tester, '/list', rows: [ride('x', 'n_shinjuku', 'n_shibuya'), ride('y', 'n_ueno', 'n_tokyo')]);
      await check(tester, () => tester.tap(find.byTooltip('삭제: 신주쿠→시부야')),
          title: '기록 삭제', body: '신주쿠 → 시부야 · 2026.5.2', ids: {'x'});
      await close(tester);
    });

    testWidgets('고른 기록 여러 건 (목록)', (tester) async {
      await open(tester, '/list', rows: [ride('x', 'n_shinjuku', 'n_shibuya'), ride('y', 'n_ueno', 'n_tokyo'), ride('z', 'n_tokyo', 'n_ueno')]);
      await tester.longPress(find.textContaining('신주쿠 → '));
      await settle(tester, 5);
      await tester.tap(find.textContaining('우에노 → '));
      await settle(tester, 5);
      await tester.tap(find.widgetWithText(TextButton, '삭제'));
      await settle(tester, 8);
      expect(_shown('기록 2건 삭제'), findsOneWidget);
      await tester.tap(find.text('취소').last);
      await settle(tester, 8);
      expect(find.text(t.record.picked(count: 2)), findsOneWidget, reason: '취소하면 고른 것이 남는다');
      await tester.tap(find.widgetWithText(TextButton, '삭제'));
      await settle(tester, 8);
      await tester.tap(find.byKey(_ok));
      await settle(tester);
      expect(await gone(tester), {'x', 'y'});
      await tester.tap(find.text(t.record.undo));
      await settle(tester);
      expect(await gone(tester), isEmpty);
      await close(tester);
    });

    testWidgets('이어 탄 기록 (목록)', (tester) async {
      await open(tester, '/list', rows: [
        ride('j1', 'n_shinjuku', 'n_shibuya', journey: 'j1', seq: 0),
        ride('j2', 'n_shibuya', 'n_yokohama', journey: 'j1', seq: 1),
        ride('y', 'n_ueno', 'n_tokyo'),
      ]);
      await check(tester, () => tester.tap(find.byTooltip(t.record.journeyDelete(from: '신주쿠', to: '요코하마'))),
          title: '이어 탄 기록 삭제', body: '신주쿠 → 요코하마 · 기록 2건', ids: {'j1', 'j2'});
      await close(tester);
    });

    testWidgets('역 방문', (tester) async {
      const visit = Visit(
        visitId: VisitId('v'),
        nodeId: NodeId('n_shinjuku'),
        nodeExplicit: true,
        nodeLabel: '신주쿠',
        dateInput: '2026-05-02',
        createdAt: 1,
        updatedAt: 1,
        deviceId: 'd',
      );
      await open(tester, '/visits', rows: [visit]);
      await check(tester, () => tester.tap(find.byIcon(Icons.delete_outline)),
          title: '역 방문 삭제', body: '신주쿠 · 2026.5.2', ids: {'v'});
      await close(tester);
    });

    const trip = Trip(tripId: TripId('t'), title: '봄 여행', createdAt: 1, updatedAt: 1, deviceId: 'd');

    testWidgets('여정과 기록: 건수를 밝히고, 5초 안내 줄은 없다. 풀기는 묻지 않는다', (tester) async {
      await open(tester, '/trip/t', rows: [
        trip,
        ride('x', 'n_shinjuku', 'n_shibuya', trip: 't'),
        ride('y', 'n_ueno', 'n_tokyo', trip: 't'),
        ride('z', 'n_ueno', 'n_tokyo'),
      ]);
      await menu(tester);
      // 지우기 줄은 그림과 글이 모두 경고 색이다. 기록 줄 아래에는 따로 두지 않는다
      final danger = Theme.of(tester.element(find.byKey(_tripDelete))).colorScheme.error;
      expect(tester.widget<Icon>(find.descendant(of: find.byKey(_tripDelete), matching: find.byType(Icon))).color, danger);
      expect(tester.widget<Text>(find.descendant(of: find.byKey(_tripDelete), matching: find.byType(Text))).style?.color, danger);
      for (final key in const [ValueKey('trip-rename'), _tripDissolve, _tripDelete]) {
        expect(tester.getSize(find.byKey(key)).height, greaterThanOrEqualTo(48));
      }
      expect(find.widgetWithText(ListTile, t.trip.delete), findsNothing);
      await tester.tap(find.byKey(_tripDelete));
      await settle(tester, 8);
      expect(_shown('봄 여행 · 기록 2건도 삭제'), findsOneWidget);
      await tester.tap(find.text('취소'));
      await settle(tester, 8);
      expect(await gone(tester), isEmpty);
      await menu(tester);
      await tester.tap(find.byKey(_tripDelete));
      await settle(tester, 8);
      await tester.tap(find.byKey(_ok));
      await settle(tester);
      expect(await gone(tester), {'t', 'x', 'y'});
      expect(find.text('처음'), findsOneWidget);
      await tester.tap(find.text(t.record.undo));
      await settle(tester);
      expect(await gone(tester), isEmpty);
      unawaited(router.push('/trip/t'));
      await settle(tester);
      await menu(tester);
      await tester.tap(find.byKey(_tripDissolve));
      await settle(tester);
      expect(find.byType(AlertDialog), findsNothing);
      expect(await gone(tester), {'t'});
      await close(tester);
    });

    testWidgets('여정 풀기를 잇달아 눌러도 화면은 하나만 닫히고 되돌리기가 듣는다. 닫히는 동안 「여정 없음」이 비치지 않는다', (tester) async {
      await open(tester, '/list', rows: [trip, ride('x', 'n_shinjuku', 'n_shibuya', trip: 't')]);
      unawaited(router.push('/trip/t'));
      await settle(tester);
      await menu(tester);
      final at = tester.getCenter(find.byKey(_tripDissolve));
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 16));
      // 메뉴가 닫히는 동안의 둘째 누름은 아래 화면에 떨어져도 아무것도 열지 않는다
      await tester.tapAt(at);
      for (var i = 0; i < 30; i++) {
        await settle(tester, 1);
        expect(_shown(t.trip.missing), findsNothing);
      }
      expect(tester.takeException(), isNull);
      expect(find.byType(TripDetailScreen), findsNothing);
      expect(find.byType(RecordListScreen), findsOneWidget, reason: '아래 화면까지 닫지 않는다');
      expect(await gone(tester), {'t'});
      await tester.tap(find.text(t.record.undo));
      await settle(tester);
      expect(await gone(tester), isEmpty);
      await close(tester);
    });

    for (final (below, screen) in [('/list', find.byType(RecordListScreen)), ('/', find.text('처음'))]) {
      testWidgets('여정을 푸는 동안 메뉴가 꺼지고, 뒤로 눌러도 화면은 하나만 닫힌다 (아래 $below)', (tester) async {
        await open(tester, below == '/' ? '/trip/t' : below, rows: [trip, ride('x', 'n_shinjuku', 'n_shibuya', trip: 't')]);
        if (below != '/') {
          unawaited(router.push('/trip/t'));
          await settle(tester);
        }
        PopupMenuButton<void> button() => tester.widget(find.byKey(const ValueKey('trip-menu')));
        await menu(tester);
        expect(button().enabled, isTrue);
        await tester.tap(find.byKey(_tripDissolve));
        await settle(tester, 2);
        expect(button().enabled, isFalse);
        // 메뉴를 다시 열지 못한다. 열리면 화면이 닫히지 않고 남는다
        await tester.tap(find.byKey(const ValueKey('trip-menu')), warnIfMissed: false);
        await settle(tester, 1);
        expect(find.byKey(_tripDissolve).hitTestable(), findsNothing);
        // 누름을 받지 않는 300ms의 끝 무렵(240ms)에 뒤로 나간다. 화면이 밀려나는 도중에 300ms가 지난다
        await settle(tester, 3);
        expect(await tester.binding.handlePopRoute(), isTrue);
        await settle(tester, 30);
        expect(tester.takeException(), isNull);
        expect(find.byType(TripDetailScreen), findsNothing);
        expect(screen, findsOneWidget, reason: '아래 화면까지 닫지 않는다');
        expect(await gone(tester), {'t'});
        await tester.tap(find.text(t.record.undo));
        await settle(tester);
        expect(await gone(tester), isEmpty);
        await close(tester);
      });
    }

    testWidgets('여정을 풀고 나면 메뉴를 다시 누르려 해도 화면이 남지 않는다', (tester) async {
      await open(tester, '/trip/t', rows: [trip, ride('x', 'n_shinjuku', 'n_shibuya', trip: 't')]);
      await menu(tester);
      await tester.tap(find.byKey(_tripDissolve));
      for (var i = 0; i < 6; i++) {
        await tester.tap(find.byKey(const ValueKey('trip-menu')), warnIfMissed: false);
        await settle(tester, 1);
      }
      await settle(tester, 30);
      expect(find.byType(TripDetailScreen), findsNothing);
      expect(find.text('처음'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await close(tester);
    });

    testWidgets('여정으로 묶는 저장이 도는 동안 더 고른 기록은 그 여정에 들지 않는다', (tester) async {
      final device = Completer<String>();
      await open(tester, '/list', rows: [ride('x', 'n_shinjuku', 'n_shibuya'), ride('y', 'n_ueno', 'n_tokyo')], device: device.future);
      await tester.longPress(find.textContaining('신주쿠 → '));
      await settle(tester, 5);
      await tester.tap(find.widgetWithText(FilledButton, t.trip.make));
      await settle(tester, 8);
      await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), '봄 여행');
      await settle(tester, 2);
      await tester.tap(find.widgetWithText(FilledButton, t.trip.save));
      await settle(tester, 8);
      await tester.tap(find.textContaining('우에노 → '));
      device.complete('d');
      await settle(tester);
      final rides = (await tester.runAsync(session.records.snapshot))!.rides;
      final bundled = {for (final row in rides) if (row.tripId != null) row.rideId.value};
      await close(tester);
      expect(bundled, {'x'});
    });

    testWidgets('기록 수정과 전체 수정의 삭제 단추', (tester) async {
      await open(tester, '/record/x', rows: [
        ride('x', 'n_shinjuku', 'n_shibuya'),
        ride('j1', 'n_shinjuku', 'n_shibuya', journey: 'j1', seq: 0),
        ride('j2', 'n_shibuya', 'n_yokohama', journey: 'j1', seq: 1),
      ]);
      for (final (path, button, title, ids) in [
        ('/record/x', find.widgetWithText(TextButton, t.editRide.delete), '기록 삭제', {'x'}),
        ('/record/journey/j1', find.byKey(const ValueKey('journey-edit-delete')), '이어 탄 기록 삭제', {'j1', 'j2'}),
      ]) {
        router.go('/');
        await settle(tester, 8);
        unawaited(router.push(path));
        await settle(tester);
        await tester.ensureVisible(button);
        await tester.tap(button);
        await settle(tester, 8);
        expect(find.descendant(of: find.byType(AlertDialog), matching: _shown(title)), findsOneWidget);
        expect(find.descendant(of: find.byType(AlertDialog), matching: find.byWidgetPredicate((w) => w is Text && spoken(w.data ?? '').startsWith('신주쿠 → '))), findsOneWidget,
            reason: '그날 역 이름');
        await tester.tap(find.text('취소'));
        await settle(tester, 8);
        expect(await gone(tester), isEmpty);
        expect(button, findsOneWidget, reason: '취소하면 화면에 남는다');
        await tester.tap(button);
        await settle(tester, 8);
        await tester.tap(find.byKey(_ok));
        await settle(tester);
        expect(await gone(tester), ids);
        expect(find.text('처음'), findsOneWidget);
        await tester.tap(find.text(t.record.undo));
        await settle(tester);
        expect(await gone(tester), isEmpty);
      }
      await close(tester);
    });

    /// 기록 쓰기를 모두 막는다(디스크 가득 참 등). [allow]로 푼다.
    Future<void> refuse() async {
      for (final table in ['ride', 'visit', 'trip']) {
        for (final event in ['INSERT', 'UPDATE']) {
          await session.db.customStatement(
              "CREATE TRIGGER IF NOT EXISTS fail_${table}_$event BEFORE $event ON $table BEGIN SELECT RAISE(ABORT, 'disk full'); END");
        }
      }
    }

    Future<void> allow() async {
      for (final table in ['ride', 'visit', 'trip']) {
        for (final event in ['INSERT', 'UPDATE']) {
          await session.db.customStatement('DROP TRIGGER IF EXISTS fail_${table}_$event');
        }
      }
    }

    tearDown(() async {
      if (!_skip) await allow();
    });

    testWidgets('지우지 못하면 목록과 전체 수정이 알리고, 고른 것과 화면은 그대로다', (tester) async {
      await open(tester, '/list', rows: [
        ride('j1', 'n_shinjuku', 'n_shibuya', journey: 'j1', seq: 0),
        ride('j2', 'n_shibuya', 'n_yokohama', journey: 'j1', seq: 1),
        ride('y', 'n_ueno', 'n_tokyo'),
      ]);
      await tester.runAsync(refuse);
      Future<void> fails(Finder button) async {
        await tester.ensureVisible(button);
        await tester.tap(button);
        await settle(tester, 8);
        await tester.tap(find.byKey(_ok));
        await settle(tester);
        expect(tester.takeException(), isNull);
        expect(findShown(t.confirmDelete.failed), findsOneWidget);
        expect(find.text(t.record.undo), findsNothing);
        expect(await gone(tester), isEmpty);
        tester.state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger).first).removeCurrentSnackBar();
        await settle(tester, 5);
      }

      await fails(find.byTooltip('삭제: 우에노→도쿄'));
      await fails(find.byTooltip(t.record.journeyDelete(from: '신주쿠', to: '요코하마')));
      await tester.longPress(find.textContaining('우에노 → '));
      await settle(tester, 5);
      await fails(find.widgetWithText(TextButton, '삭제'));
      expect(find.text(t.record.picked(count: 1)), findsOneWidget);
      unawaited(router.push('/record/journey/j1'));
      await settle(tester);
      await fails(find.byKey(const ValueKey('journey-edit-delete')));
      expect(find.byType(JourneyEditScreen), findsOneWidget);
      await close(tester);
    });

    testWidgets('여정·역 방문·가져온 파일·휴지통·되돌리기도 쓰지 못하면 알리고 바뀐 것이 없다', (tester) async {
      const visit = Visit(
        visitId: VisitId('v'),
        nodeId: NodeId('n_shinjuku'),
        nodeExplicit: true,
        nodeLabel: '신주쿠',
        dateInput: '2026-05-02',
        createdAt: 1,
        updatedAt: 1,
        deviceId: 'd',
      );
      final file = ride('f', 'n_ueno', 'n_tokyo');
      await open(tester, '/trip/t', rows: [
        trip,
        visit,
        ride('x', 'n_shinjuku', 'n_shibuya', trip: 't'),
        ride('b', 'n_shibuya', 'n_yokohama').withDeletedAt(_now - 1000),
        Ride(
          rideId: file.rideId,
          legs: file.legs,
          datasetVersion: 'v',
          createdAt: 1000,
          updatedAt: 1000,
          deviceId: 'd',
          dateInput: '2026-05-02',
          fromAlighted: false,
          toAlighted: false,
          importSource: 'noritsubushi:a.csv',
        ),
      ]);
      Future<String> all() async {
        final rows = (await tester.runAsync(session.records.snapshot))!;
        return [
          for (final r in rows.rides) (r.id, r.deletedAt, r.tripId?.value, r.fromAlighted, r.updatedAt),
          for (final r in rows.visits) (r.id, r.deletedAt, r.dateInput),
          for (final r in rows.trips) (r.id, r.deletedAt, r.title),
        ].join();
      }

      Future<void> told(String before, {bool deleting = false}) async {
        await settle(tester);
        expect(tester.takeException(), isNull);
        expect(findShown(deleting ? t.confirmDelete.failed : t.session.saveFailed), findsOneWidget);
        expect(find.text(t.record.undo), findsNothing);
        expect(await all(), before);
        tester.state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger).first).removeCurrentSnackBar();
        await settle(tester, 5);
      }

      Future<void> press(Finder button, {bool asks = false}) async {
        await tester.ensureVisible(button);
        await tester.tap(button);
        await settle(tester, 8);
        if (asks) await tester.tap(find.byKey(_ok));
      }

      final before = await all();
      await tester.runAsync(refuse);
      await menu(tester);
      await press(find.byKey(_tripDissolve));
      await told(before);
      await menu(tester);
      await press(find.byKey(_tripDelete), asks: true);
      await told(before, deleting: true);
      expect(find.byType(TripDetailScreen), findsOneWidget, reason: '화면은 열린 채다');
      unawaited(router.push('/visits'));
      await settle(tester);
      await press(find.byIcon(Icons.delete_outline), asks: true);
      await told(before, deleting: true);
      unawaited(router.push('/deleted'));
      await settle(tester);
      await press(find.text(t.deleted.restore));
      await told(before);
      unawaited(router.push('/files'));
      await settle(tester);
      await press(find.text(t.importing.filesAlight));
      await told(before);
      await press(find.text(t.deleted.fileDelete));
      await tester.tap(find.widgetWithText(FilledButton, t.deleted.fileDeleteConfirm));
      await told(before, deleting: true);

      // 저장은 됐는데 되돌리지 못한다
      await tester.runAsync(allow);
      router.go('/');
      await settle(tester, 8);
      unawaited(router.push('/visits'));
      await settle(tester);
      await press(find.byIcon(Icons.delete_outline), asks: true);
      await settle(tester);
      final deleted = await all();
      expect(deleted, isNot(before));
      await tester.runAsync(refuse);
      await tester.tap(find.text(t.record.undo));
      await told(deleted);
      await close(tester);
    });

    testWidgets('창이 떠 있는 동안 목록이 바뀌어도 보여 준 것만 지운다', (tester) async {
      await open(tester, '/list', rows: [ride('x', 'n_shinjuku', 'n_shibuya'), ride('y', 'n_ueno', 'n_tokyo')]);
      await tester.tap(find.byTooltip('삭제: 신주쿠→시부야'));
      await settle(tester, 8);
      // 앞에 새 기록이 들어와 줄이 밀린다
      await tester.runAsync(() => session.records.apply(Change(before: const [], after: [ride('w', 'n_ueno', 'n_tokyo', date: '2026-06-01', at: 2000)])));
      await settle(tester, 8);
      await tester.tap(find.byKey(_ok));
      await settle(tester);
      expect(await gone(tester), {'x'});
      await close(tester);
    });

    testWidgets('창이 떠 있는 동안 이미 지워졌으면 다시 지우지 않는다. 화면이 닫히면 아무것도 지우지 않는다', (tester) async {
      await open(tester, '/list', rows: [ride('x', 'n_shinjuku', 'n_shibuya'), ride('y', 'n_ueno', 'n_tokyo')]);
      await tester.tap(find.byTooltip('삭제: 신주쿠→시부야'));
      await settle(tester, 8);
      await tester.runAsync(() async {
        final row = (await session.records.ride(const RideId('x')))!;
        await session.records.apply(Change(before: [row], after: [row.withDeletedAt(777777)]));
      });
      await settle(tester, 8);
      await tester.tap(find.byKey(_ok));
      await settle(tester);
      expect((await tester.runAsync(() => session.records.ride(const RideId('x'))))!.deletedAt, 777777);
      expect(find.text(t.record.undo), findsNothing);

      await tester.tap(find.byTooltip('삭제: 우에노→도쿄'));
      await settle(tester, 8);
      router.go('/');
      await settle(tester, 8);
      if (find.byKey(_ok).evaluate().isNotEmpty) await tester.tap(find.byKey(_ok));
      await settle(tester);
      expect(await gone(tester), {'x'});
      await close(tester);
    });

    testWidgets('여정 창이 떠 있는 동안 들어온 기록은 지우지 않고 여정에서 푼다', (tester) async {
      await open(tester, '/trip/t', rows: [trip, ride('x', 'n_shinjuku', 'n_shibuya', trip: 't')]);
      await menu(tester);
      await tester.tap(find.byKey(_tripDelete));
      await settle(tester, 8);
      await tester.runAsync(() => session.records.apply(Change(before: const [], after: [ride('late', 'n_ueno', 'n_tokyo', trip: 't')])));
      await settle(tester, 8);
      await tester.tap(find.byKey(_ok));
      await settle(tester);
      expect(await gone(tester), {'t', 'x'});
      expect((await tester.runAsync(() => session.records.ride(const RideId('late'))))!.tripId, isNull);
      await close(tester);
    });

    testWidgets('휴지통을 빠르게 두 번 눌러도 창 하나, 삭제 하나다', (tester) async {
      await open(tester, '/list', rows: [ride('x', 'n_shinjuku', 'n_shibuya'), ride('y', 'n_ueno', 'n_tokyo')]);
      await tester.tap(find.byTooltip('삭제: 신주쿠→시부야'));
      await tester.tap(find.byTooltip('삭제: 우에노→도쿄'), warnIfMissed: false);
      await settle(tester, 8);
      expect(find.byType(AlertDialog), findsOneWidget);
      final press = tester.widget<FilledButton>(find.byKey(_ok)).onPressed!;
      press();
      press();
      await settle(tester);
      expect(await gone(tester), {'x'});
      expect(find.byType(RecordListScreen), findsOneWidget);
      await close(tester);
    });
  });
}
