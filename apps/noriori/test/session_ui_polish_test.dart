import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori/app/bootstrap.dart' show PackWorld;
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/widgets/marquee_text.dart';
import 'package:noriori/app/widgets/pills.dart';
import 'package:noriori/app/widgets/text_rules.dart';
import 'package:noriori/features/record/controller/line_search_controller.dart';
import 'package:noriori/features/record/controller/record_session_controller.dart';
import 'package:noriori/features/record/ui/line_search_screen.dart';
import 'package:noriori/features/record/ui/record_session_screen.dart';
import 'package:noriori/features/record/ui/session_date.dart';
import 'package:noriori/features/record/ui/session_lines.dart';
import 'package:noriori/features/record/ui/session_painters.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

// 10-2회차 남은 화면 고침: 날짜 칩 물음표(B1)·큰 글자 두 줄 머리글·km 붙박기·날짜 있는 머리 km(D2)·찾기 입력 칸(B6)·
// 1950 전 날짜 거절(Q5)·끝난 해 물음표(C3)·읽기 줄(B4)·접힌 선형 끝 이어짐(A5)·칩 줄 흐림(B5)·일본어 괄호(C5).
// 판이 있어야 도는 시험은 실제 판으로 돈다.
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
  _Rig(this.session, this.world);

  final AppSession session;
  final PackWorld world;

  List<Override> overrides(AppLocale locale) => [
        sessionProvider.overrideWithValue(session),
        networkProvider.overrideWithValue(world.network),
        nameBookProvider.overrideWithValue(world.books[locale]!),
        packReaderProvider.overrideWithValue(PackReader(session.db, languages: nameLanguages(locale))),
        editionProvider.overrideWithValue(session.pack.edition),
        todayProvider.overrideWithValue('2026-11-11'),
      ];
}

Future<_Rig> _open() async {
  final dir = Directory.systemTemp.createTempSync('polish');
  PackWorld? world;
  final outcome = await ColdStart(
    paths: StorePaths(dir),
    assets: _FileAssets(),
    appBuild: 8,
    connect: openDirect,
    interpreter: (db) async {
      final network = Network(await NetworkReader(db).read());
      world = PackWorld(network: network, books: {
        for (final locale in AppLocale.values) locale: await PackReader(db, languages: nameLanguages(locale)).nameBook(),
      });
      return RideInterpreter(network);
    },
    now: () => DateTime.now().millisecondsSinceEpoch,
  ).run();
  return _Rig((outcome as StartReady).session, world!);
}

Future<void> _frames(WidgetTester tester, [int count = 20]) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

/// 세션 화면을 띄운다. [date]를 주면 그 날짜로 바꾼 뒤 띄운다
Future<ProviderContainer> _screen(
  WidgetTester tester,
  _Rig rig,
  AppLocale locale,
  String lineId, {
  double width = 360,
  double scale = 1.4,
  String? date,
  String? focusNode,
  bool bold = false,
}) async {
  tester.view.physicalSize = Size(width, 740);
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  if (bold) {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(boldText: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }
  LocaleSettings.setLocaleSync(locale);
  addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
  final container = ProviderContainer(overrides: rig.overrides(locale));
  addTearDown(container.dispose);
  final session = container.read(recordSessionProvider.notifier);
  await tester.runAsync(() => session.open(lineId: lineId, dateUnknown: true, focusNode: focusNode));
  if (date != null) await tester.runAsync(() => session.setDate(date));
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (context, state) => const Scaffold(body: Text('처음'))),
      GoRoute(path: '/record/session', builder: (context, state) => const RecordSessionScreen()),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    TranslationProvider(
      child: UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: appTheme(Brightness.light),
          locale: Locale(locale.languageCode),
          supportedLocales: AppLocaleUtils.supportedLocales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          routerConfig: router,
        ),
      ),
    ),
  );
  await _frames(tester, 3);
  unawaited(router.push<void>('/record/session'));
  await _frames(tester, 40);
  return container;
}

/// 판에서 노선 하나를 이름(일본어판 이름의 끝)으로 찾는다
String _lineNamed(_Rig rig, String name) => ({for (final route in rig.world.network.routes.values) route.lineId}.toList()..sort())
    .firstWhere((id) => (rig.world.books[AppLocale.ja]!.lines[id] ?? '').endsWith(name));

/// 오른쪽 끝을 흐리게 하는지 칩 줄의 상태로 본다
bool _faded(WidgetTester tester) => filterPillRowFaded(tester.state(find.byType(FilterPillRow)));

/// 그림판이 그린 것을 모으는 캔버스. 고리(원)와 곡선(path)만 센다
final class _Canvas implements Canvas {
  final circles = <(Offset, double)>[];
  var paths = 0;

  @override
  void drawCircle(Offset c, double radius, Paint paint) => circles.add((c, radius));

  @override
  void drawPath(Path path, Paint paint) => paths++;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  group('C5 괄호', () {
    test('일본어는 전각, 한국어는 붙인 반각, 영어는 띄운 반각이다', () {
      expect(parenText('堺（旧）', 'ja'), '（堺（旧））');
      expect(parenText('堺', 'ko'), '(堺)');
      expect(parenText('Sakai', 'en'), ' (Sakai)');
      expect(parenText('', 'ja'), '');
      expect(parenText('x', null), '(x)');
    });

    testWidgets('parenthesized는 화면 언어를 따른다', (tester) async {
      final got = <String, String>{};
      for (final code in ['ja', 'ko', 'en']) {
        await tester.pumpWidget(Localizations(
          locale: Locale(code),
          delegates: const [DefaultWidgetsLocalizations.delegate],
          child: Builder(builder: (context) {
            got[code] = parenthesized(context, '堺');
            return const SizedBox();
          }),
        ));
      }
      expect(got, {'ja': '（堺）', 'ko': '(堺)', 'en': ' (堺)'});
    });
  });

  group('Q5 1950 전 날짜', () {
    Future<DateAnswer?> apply(WidgetTester tester, String input) async {
      LocaleSettings.setLocaleSync(AppLocale.ko);
      DateAnswer? got;
      var closed = false;
      await tester.pumpWidget(TranslationProvider(
        child: MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                got = await showDialog<DateAnswer>(
                  context: context,
                  builder: (_) => const SessionDateDialog(current: null, today: '2026-11-08', firstYear: 1950),
                );
                closed = true;
              },
              child: const Text('열기'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
      await tester.enterText(find.descendant(of: find.byType(SessionDateDialog), matching: find.byType(TextField)), input);
      await tester.tap(find.text(AppLocale.ko.buildSync().session.apply));
      await tester.pumpAndSettle();
      if (!closed) {
        // 닫히지 않았으면 1950년 미만 안내 오류를 보이고 있다(형식 오류와 구분)
        expect(find.text(AppLocale.ko.buildSync().session.dateTooEarly(year: 1950)), findsOneWidget, reason: input);
        return null;
      }
      return got;
    }

    for (final input in ['1950-01-01', '1950', '1950-06', '2026-11-08']) {
      testWidgets('$input은 받는다', (tester) async {
        final got = await apply(tester, input);
        expect(got, isNotNull, reason: input);
        expect(got!.value, isNotNull);
        expect(DateSpan.parse(got.value!).lo.compareTo('1950-01-01'), greaterThanOrEqualTo(0));
      });
    }

    for (final input in ['1949-12-31', '1935', '1940-06-01', '1949-12']) {
      testWidgets('$input은 거절하고 닫지 않는다', (tester) async {
        expect(await apply(tester, input), isNull, reason: input);
        expect(find.byType(SessionDateDialog), findsOneWidget);
      });
    }
  });

  group('B5 칩 줄 흐림', () {
    Future<void> pump(WidgetTester tester, int count, {Clip clip = Clip.hardEdge}) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: appTheme(Brightness.light),
        home: Scaffold(
          body: Column(children: [
            FilterPillRow(
              clip: clip,
              pills: [for (var i = 0; i < count; i++) FilterPill(label: '칩 이름 $i', selected: i == 0, onTap: () {})],
            ),
          ]),
        ),
      ));
      await tester.pump();
      await tester.pump();
    }

    testWidgets('넘치면 오른쪽 끝을 흐리고, 끝까지 밀면 흐림을 거둔다', (tester) async {
      await pump(tester, 12);
      expect(find.byType(ShaderMask), findsOneWidget);
      expect(_faded(tester), isTrue);
      await tester.drag(find.byType(SingleChildScrollView), const Offset(-5000, 0));
      await tester.pumpAndSettle();
      expect(_faded(tester), isFalse);
      await tester.drag(find.byType(SingleChildScrollView), const Offset(5000, 0));
      await tester.pumpAndSettle();
      expect(_faded(tester), isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('다 들어가면 흐리지 않는다', (tester) async {
      await pump(tester, 2);
      expect(_faded(tester), isFalse);
    });

    testWidgets('지도 위(자르지 않는 줄)는 가림막을 두지 않는다', (tester) async {
      await pump(tester, 12, clip: Clip.none);
      expect(find.byType(ShaderMask), findsNothing);
    });
  });

  group('A5 접힌 선형 안 끝 이어짐', () {
    for (final up in [true, false]) {
      test('꺾어서 작은 고리로 끝맺는다 (up: $up)', () {
        final canvas = _Canvas();
        EndPainter(color: const Color(0xFF888888), up: up, compact: true, background: const Color(0xFFFFFFFF)).paint(canvas, const Size(300, 48));
        expect(canvas.paths, 1);
        // 속을 칠하는 원과 테 원이 같은 자리에 하나씩
        expect(canvas.circles, [
          (Offset(SelectorRuler.node(true), 24), EndPainter.endRing),
          (Offset(SelectorRuler.node(true), 24), EndPainter.endRing),
        ]);
      });
    }

    test('본선(접히지 않음)과 여러 줄 묶음은 전처럼 곧게 옅어지는 선이다', () {
      for (final painter in [
        const EndPainter(color: Color(0xFF888888), up: false),
        const EndPainter(color: Color(0xFF888888), up: false, compact: true, stackOf: 2),
        const EndPainter(color: Color(0xFF888888), up: false, compact: true, parallel: true),
      ]) {
        final canvas = _Canvas();
        painter.paint(canvas, const Size(300, 48));
        expect(canvas.circles, isEmpty);
        expect(canvas.paths, 0);
      }
    });
  });

  group('D2 날짜 있는 머리 km', () {
    SelectorRow row(int seq, double? km, StopState state) =>
        SelectorRow(seq: seq, node: 'n$seq', state: state, selectable: state == StopState.open, kmCum: km, links: const []);

    test('그날 탈 수 있는 역의 km 폭이다. 개업 전·폐역·이관 띠·km 없는 역은 뺀다', () {
      final state = RecordSessionState(
        floorDate: defaultFloorDate,
        dateInput: '1980-06-01',
        rows: [
          row(1, 0, StopState.beforeOpen),
          row(2, 0.8, StopState.open),
          row(3, 1.1, StopState.closed),
          row(4, 2.0, StopState.maybe),
          row(5, null, StopState.open),
          row(6, 4.0, StopState.open),
          row(7, 9.0, StopState.open),
          row(8, 12.0, StopState.lineClosed),
        ],
        foreignKm: const {7},
      );
      expect(stitchedSpanMeters(state), 3200);
    });

    test('km가 하나뿐이면 노선 단위로 돌아간다', () {
      final state = RecordSessionState(floorDate: defaultFloorDate, dateInput: '1980-06-01', rows: [row(1, 1.0, StopState.open)]);
      expect(stitchedSpanMeters(state), isNull);
    });
  });

  group('B6 노선·역 검색 입력 칸', () {
    testWidgets('큰 글자에서 머리가 높아지고, 지우기 단추가 글을 비운다', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      LocaleSettings.setLocaleSync(AppLocale.ko);
      final asked = <String>[];
      await tester.pumpWidget(ProviderScope(
        overrides: [
          lineSearchProvider.overrideWith((ref, text) async {
            asked.add(text);
            return const [];
          }),
        ],
        child: TranslationProvider(child: const MaterialApp(home: LineSearchScreen())),
      ));
      await tester.pump();
      final bar = tester.getSize(find.byType(AppBar)).height;
      expect(bar, greaterThanOrEqualTo(16 * 2.0 * 1.4 + 24));
      expect(tester.getSize(find.byType(TextField)).height, lessThanOrEqualTo(bar));
      final decoration = tester.widget<TextField>(find.byType(TextField)).decoration!;
      expect(decoration.isDense, isTrue);
      expect(decoration.contentPadding, const EdgeInsets.symmetric(vertical: 8));
      expect(find.byIcon(Icons.close), findsNothing);
      await tester.enterText(find.byType(TextField), '新宿');
      await tester.pump();
      expect(find.byIcon(Icons.close), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close));
      await tester.pump();
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '');
      expect(find.byIcon(Icons.close), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('세션 화면 (실제 판)', () {
    late _Rig rig;

    setUpAll(() async {
      if (_skip == null) rig = await _open();
    });

    testWidgets('B1 날짜 칩 물음표는 적은 날짜가 범위일 때만이다. 불확실한 역(maybe)이 있어도 하루면 붙지 않는다', skip: _skip != null, (tester) async {
      final t = AppLocale.ko.buildSync().session;
      final dosan = _lineNamed(rig, '土讃線');
      // 해만 적으면(범위) 물음표
      var container = await _screen(tester, rig, AppLocale.ko, dosan, date: '1952-XX-XX');
      expect(container.read(recordSessionProvider).rows.any((row) => row.state == StopState.maybe), isTrue);
      expect(find.widgetWithText(SessionDateChip, '1952 ?'), findsOneWidget);
      // 하루를 적으면 물음표가 없다. 불확실한 역이 생기는 하루를 판에서 찾는다
      String? exact;
      for (final day in ['1951-01-01', '1951-06-30', '1952-01-01', '1952-12-31', '1953-03-01', '1950-01-01']) {
        await tester.runAsync(() => container.read(recordSessionProvider.notifier).setDate(day));
        if (container.read(recordSessionProvider).rows.any((row) => row.state == StopState.maybe)) {
          exact = day;
          break;
        }
      }
      await tester.pumpWidget(const SizedBox());
      container = await _screen(tester, rig, AppLocale.ko, dosan, date: exact ?? '1952-06-01');
      final chip = tester.widget<SessionDateChip>(find.byType(SessionDateChip));
      expect(chip.label, isNot(endsWith('?')), reason: '$exact');
      expect(chip.label, isNot(t.dateUnknown));
      expect(tester.takeException(), isNull);
    });

    testWidgets('B1 큰 글자는 노선마다 늘 두 줄 머리글(단추 위, 날짜 칩 아래)이고 보통 글자는 한 줄이다', skip: _skip != null, (tester) async {
      final t = AppLocale.ko.buildSync().session;
      for (final name in ['駅前線', '東海道本線']) {
        await _screen(tester, rig, AppLocale.ko, _lineNamed(rig, name));
        final chip = tester.getRect(find.byType(SessionDateChip));
        final search = tester.getRect(find.byTooltip(t.findStop));
        expect(chip.top, greaterThanOrEqualTo(search.bottom - 1), reason: name);
        await tester.pumpWidget(const SizedBox());
      }
      await _screen(tester, rig, AppLocale.ko, _lineNamed(rig, '駅前線'), scale: 1.0);
      final chip = tester.getRect(find.byType(SessionDateChip));
      final search = tester.getRect(find.byTooltip(t.findStop));
      expect(chip.center.dy, closeTo(search.center.dy, 2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('B1 회사가 셋인 노선도 km가 흐르는 글 밖에 붙박여 화면 안에 다 보인다', skip: _skip != null, (tester) async {
      // 시험 글꼴은 글자마다 1em 폭이라 실기기보다 넓다. 좁은 폭이면 km를 뺀 회사 칸이 짧은 회사 이름(「JR East」) 하나도 못 담아
      // 통째로 흐르는 쪽(아래 시험)으로 간다. 회사 칸이 넉넉한 폭(640)에서 붙박이를 본다 (14회차)
      for (final locale in AppLocale.values) {
        await _screen(tester, rig, locale, _lineNamed(rig, '東海道本線'), width: 640);
        final km = find.byWidgetPredicate((w) => w is Text && (w.data?.contains('km') ?? false) && (w.data?.startsWith(' · ') ?? false));
        expect(km, findsOneWidget, reason: locale.languageCode);
        expect(find.ancestor(of: km, matching: find.byType(MarqueeText)), findsNothing);
        final rect = tester.getRect(km);
        expect(rect.right, lessThanOrEqualTo(640), reason: locale.languageCode);
        // km 글은 제 폭을 다 받아 잘리지 않는다
        final paragraph = tester.renderObject<RenderParagraph>(find.descendant(of: km, matching: find.byType(RichText)));
        expect(paragraph.didExceedMaxLines, isFalse);
        // 회사 이름은 흐르는 글이다
        expect(find.descendant(of: find.byType(AppBar), matching: find.byType(MarqueeText)), findsNWidgets(2));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      }
    });

    // 13회차 실기기: iPhone 굵은 텍스트에서 「JR 홋카이도 · 443.8 k…」로 km가 잘렸다. 잰 폭 칸(SizedBox)을 없애고 km는 제 폭대로 둔다
    for (final (width, scale) in const [(360.0, 1.0), (360.0, 1.4), (430.0, 1.0), (640.0, 1.0)]) {
      testWidgets('13회차 굵은 텍스트에서도 회사 줄 km는 말줄임·잘림 없이 다 보이고 회사 이름만 흐른다 ($width × $scale)', skip: _skip != null, (tester) async {
        for (final locale in AppLocale.values) {
          await _screen(tester, rig, locale, _lineNamed(rig, '根室本線'), width: width, scale: scale, bold: true);
          final bar = find.byType(AppBar);
          expect(MediaQuery.boldTextOf(tester.element(bar)), isTrue);
          expect(tester.widget<AppBar>(bar).centerTitle, isFalse);
          final km = find.descendant(of: bar, matching: find.byWidgetPredicate((w) => w is Text && (w.data?.endsWith('km') ?? false) && (w.data?.startsWith(' · ') ?? false)));
          if (km.evaluate().isEmpty) {
            // 시험 글꼴은 글자마다 1em 폭이라 실기기보다 넓어 좁은 폭에서는 km를 뺀 회사 칸이 짧은 회사 이름 하나도 못 담는다.
            // 그때는 회사·km 줄을 통째로 흘리는 쪽이다(「st · JR C」 같은 토막 대신, 14회차). 넘침만 없으면 된다. 640 폭은 늘 km 붙박이 쪽이어야 한다
            expect(width, lessThan(640), reason: locale.languageCode);
            expect(tester.takeException(), isNull, reason: locale.languageCode);
            await tester.pumpWidget(const SizedBox());
            continue;
          }
          expect(km, findsOneWidget, reason: locale.languageCode);
          // km는 흐르는 글도 잰 폭 칸도 아니다
          expect(find.ancestor(of: km, matching: find.byType(MarqueeText)), findsNothing);
          expect(find.ancestor(of: km, matching: find.byWidgetPredicate((w) => w is SizedBox && w.width != null && w.width! < width)), findsNothing);
          final paragraph = tester.renderObject<RenderParagraph>(find.descendant(of: km, matching: find.byType(RichText)));
          // 그린 폭이 글 제 폭과 같다(잘림·말줄임 없음)
          expect(paragraph.size.width, greaterThanOrEqualTo(paragraph.getMaxIntrinsicWidth(double.infinity) - 0.5), reason: locale.languageCode);
          expect(paragraph.didExceedMaxLines, isFalse);
          expect(tester.getRect(km).right, lessThanOrEqualTo(width), reason: locale.languageCode);
          // 회사 이름 칸은 km 왼쪽에서 흐르는 글이다
          final operator = find.descendant(of: bar, matching: find.byType(MarqueeText)).last;
          expect(tester.getRect(operator).right, lessThanOrEqualTo(tester.getRect(km).left + 0.5), reason: locale.languageCode);
          expect(tester.takeException(), isNull, reason: locale.languageCode);
          await tester.pumpWidget(const SizedBox());
        }
      });
    }

    testWidgets('B1 km 글조차 제목 칸에 안 들어가면 회사·km 줄을 통째로 흘린다(넘침 없음)', skip: _skip != null, (tester) async {
      await _screen(tester, rig, AppLocale.en, _lineNamed(rig, '東海道本線'), width: 320);
      final marquee = find.descendant(of: find.byType(AppBar), matching: find.byType(MarqueeText));
      expect(marquee, findsNWidgets(2));
      expect(tester.widget<MarqueeText>(marquee.last).text, endsWith('km'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('D2 날짜 있는 머리 km는 이어 그린 역 목록의 km 폭이다 (桟橋線 1980 3.2 km, 土讃線 1952 198.9 km)', skip: _skip != null, (tester) async {
      for (final (name, date, km) in const [('桟橋線', '1980-06-01', '3.2'), ('土讃線', '1952-06-01', '198.9')]) {
        final id = rig.world.network.routes.values
            .map((route) => route.lineId)
            .firstWhere((id) => (rig.world.books[AppLocale.ja]!.lines[id] ?? '').endsWith(name));
        await _screen(tester, rig, AppLocale.ko, id, date: date);
        expect(find.byWidgetPredicate((w) => w is Text && (w.data?.contains('$km km') ?? false)), findsOneWidget, reason: name);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('B6 역 찾기: 큰 글자에서 머리가 높아지고 날짜 칩을 감추며 지우기 단추가 글을 비운다', skip: _skip != null, (tester) async {
      final t = AppLocale.ko.buildSync().session;
      // 2배 글자는 역 줄(열람 전용 역 줄)이 이미 넘쳐 1.6배로 본다
      await _screen(tester, rig, AppLocale.ko, _lineNamed(rig, '東海道本線'), scale: 1.6);
      await tester.tap(find.byTooltip(t.findStop));
      await _frames(tester, 5);
      final bar = tester.getSize(find.byType(AppBar)).height;
      expect(bar, greaterThanOrEqualTo(16 * 1.6 * 1.4 + 24));
      expect(bar, greaterThan(kToolbarHeight));
      expect(tester.getSize(find.byType(TextField)).height, lessThanOrEqualTo(bar));
      expect(find.byType(SessionDateChip), findsNothing);
      // 입력 칸이 뒤로 단추에 붙지 않는다
      expect(tester.widget<AppBar>(find.byType(AppBar)).titleSpacing, 8);
      expect(find.byIcon(Icons.cancel), findsNothing);
      await tester.enterText(find.byType(TextField), '東京');
      await _frames(tester, 5);
      expect(find.byIcon(Icons.cancel), findsOneWidget);
      await tester.tap(find.byIcon(Icons.cancel));
      await _frames(tester, 5);
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '');
      expect(find.byIcon(Icons.cancel), findsNothing);
      // 찾기를 닫으면 날짜 칩이 돌아온다
      await tester.tap(find.byIcon(Icons.close));
      await _frames(tester, 10);
      expect(find.byType(SessionDateChip), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('C3 날짜 모름 화면의 폐역은 아는 끝난 해에 물음표를 붙이지 않는다', skip: _skip != null, (tester) async {
      final t = AppLocale.ko.buildSync().session.state;
      final container = ProviderContainer(overrides: rig.overrides(AppLocale.ko));
      addTearDown(container.dispose);
      final session = container.read(recordSessionProvider.notifier);
      ({String lineId, SelectorRow row})? found;
      for (final id in [_lineNamed(rig, '土讃線'), _lineNamed(rig, '東海道本線'), _lineNamed(rig, '桟橋線')]) {
        await tester.runAsync(() => session.open(lineId: id, dateUnknown: true));
        final state = container.read(recordSessionProvider);
        final stops = {for (final line in state.lines) if (line is StopLine && !line.quiet) line.row.seq};
        for (final row in state.rows) {
          final year = row.closeYear;
          if (row.state == StopState.unknown && row.handedTo == null && year != null && !year.endsWith('?') && stops.contains(row.seq)) {
            found = (lineId: id, row: row);
            break;
          }
        }
        if (found != null) break;
      }
      expect(found, isNotNull, reason: '날짜 모름 화면에 끝난 해를 아는 폐역이 없다');
      await _screen(tester, rig, AppLocale.ko, found!.lineId, focusNode: found.row.node);
      final year = found.row.closeYear!;
      expect(find.text(noWidow(t.until(year: year))), findsWidgets);
      expect(find.text(noWidow('${t.until(year: year)}${t.maybe}')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('B4 일본어판 읽기가 이름 뒤에 안 들어가면 이름 칸이 아니라 글자 칸 전체 폭의 제 줄에 둔다', skip: _skip != null, (tester) async {
      final network = rig.world.network;
      final container = ProviderContainer(overrides: rig.overrides(AppLocale.ja));
      addTearDown(container.dispose);
      final session = container.read(recordSessionProvider.notifier);
      // 이름과 읽기가 긴 역이 있는 노선부터 본다
      final candidates = <(String, String, String)>[];
      final lineIds = {for (final route in network.routes.values) route.lineId}.toList()..sort();
      for (final id in lineIds.take(400)) {
        await tester.runAsync(() => session.open(lineId: id, dateUnknown: true));
        final state = container.read(recordSessionProvider);
        for (final line in state.lines) {
          if (line is! StopLine) continue;
          final reading = state.readings[line.row.node];
          if (reading != null && reading.length >= 9 && state.nameOf(line.row.node).length >= 5) {
            candidates.add((id, line.row.node, reading));
            break;
          }
        }
        if (candidates.length >= 6) break;
      }
      expect(candidates, isNotEmpty);
      var checked = 0;
      for (final (lineId, node, reading) in candidates) {
        await _screen(tester, rig, AppLocale.ja, lineId, width: 320, focusNode: node);
        final alone = find.byWidgetPredicate((w) => w is Text && w.data == noWidow(reading));
        // 이름 줄(Text.rich) 안에서 줄을 바꾸어 읽기를 담지 않는다
        final rich = find.byWidgetPredicate((w) => w is Text && w.data == null && (w.textSpan?.toPlainText().contains('\n${noWidow(reading)}') ?? false));
        expect(rich, findsNothing);
        if (alone.evaluate().isNotEmpty) {
          final readingBox = tester.renderObject<RenderParagraph>(find.descendant(of: alone.first, matching: find.byType(RichText)));
          final tile = find.ancestor(of: alone.first, matching: find.byType(SessionLineTile)).first;
          final name = find.descendant(of: tile, matching: find.byWidgetPredicate((w) => w is Text && w.data == null)).first;
          final nameBox = tester.renderObject<RenderParagraph>(find.descendant(of: name, matching: find.byType(RichText)));
          // 읽기 줄은 이름 칸보다 넓다(이름 칸 + 오른쪽 묶음 칸)
          expect(readingBox.constraints.maxWidth, greaterThan(nameBox.constraints.maxWidth), reason: reading);
          expect(tester.getRect(alone.first).left, closeTo(tester.getRect(name).left, 0.5));
          expect(tester.getRect(alone.first).top, greaterThanOrEqualTo(tester.getRect(name).bottom - 0.5));
          checked++;
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      }
      expect(checked, greaterThan(0), reason: '읽기가 제 줄로 내려간 역을 찾지 못했다: $candidates');
    });

    // 14회차: 출발역만 골랐을 때 한 방향 정차로 갈 수 없는 역(常磐線 偕楽園, 下りのみ)에는 「+N」을 달지 않는다. 눌러도 받지 않는 역과 같다
    testWidgets('14회차 한 방향 정차로 갈 수 없는 역에는 거리 힌트가 없다 (常磐線 水戸→偕楽園)', skip: _skip != null, (tester) async {
      final container = ProviderContainer(overrides: rig.overrides(AppLocale.ko));
      addTearDown(container.dispose);
      final session = container.read(recordSessionProvider.notifier);
      await tester.runAsync(() async {
        await session.open(lineId: 'l_joban_line', routeId: 'r_joban_line');
        await session.setDate('2026-02-20');
      });
      SelectorRow at(String node) => container.read(recordSessionProvider).rows.firstWhere((row) => row.node == node);
      session.tap(at('n_mito'));
      final state = container.read(recordSessionProvider);
      expect(state.stopsAway(at('n_kairakuen')), isNull);
      // 갈 수 있는 쪽 역(水戸 북쪽 勝田)에는 거리가 붙는다
      expect(state.stopsAway(at('n_katsuta')), isNotNull);
      expect(session.tap(at('n_kairakuen'))?.kind, OneWayKind.stop, reason: '힌트가 없는 역은 tap도 받지 않는다');
    });

    // 14회차: 오른쪽 묶음 칸(「출발」·「+N역」·km)은 화면의 모든 역 줄이 같은 폭이다. 역을 눌러도 이름 칸 폭과 줄 높이가 그대로다
    for (final locale in AppLocale.values) {
      testWidgets('14회차 역을 눌러 「출발」·「+N역」이 붙어도 이름 칸 폭과 줄 높이가 그대로다 (${locale.languageCode})', skip: _skip != null, (tester) async {
        final container = await _screen(tester, rig, locale, 'l_joban_line', date: '2026-02-20', focusNode: 'n_mito', width: 360);
        final state = container.read(recordSessionProvider);
        final mito = state.rows.firstWhere((row) => row.node == 'n_mito');
        final at = state.visible.indexWhere((row) => row.seq == mito.seq);
        final probes = [for (final row in state.visible.sublist(at, math.min(at + 4, state.visible.length))) if (row.selectable) row];
        Finder tileOf(SelectorRow row) => find.byWidgetPredicate((w) => w is SessionLineTile && w.line is StopLine && (w.line as StopLine).row.seq == row.seq);
        ({double name, double height})? measure(SelectorRow row) {
          final tile = tileOf(row);
          if (tile.evaluate().isEmpty) return null;
          final name = find.descendant(of: tile, matching: find.byWidgetPredicate((w) => w is Text && w.data == null)).first;
          final box = tester.renderObject<RenderParagraph>(find.descendant(of: name, matching: find.byType(RichText)));
          return (name: box.constraints.maxWidth, height: tester.getRect(tile).height);
        }

        final before = {for (final row in probes) row.seq: measure(row)};
        expect(before.values.nonNulls, isNotEmpty);
        container.read(recordSessionProvider.notifier).tap(mito);
        await _frames(tester, 5);
        final picked = container.read(recordSessionProvider);
        expect(picked.from?.seq, mito.seq);
        expect([for (final row in probes) picked.stopsAway(row)].nonNulls, isNotEmpty, reason: '「+N역」이 붙은 줄이 있다');
        // 앞뒤 모두 그려진 줄끼리 견준다(목록 끝자락 줄은 다시 그릴 때 빠질 수 있다). 「+N역」이 붙은 줄이 들어 있어야 한다
        final compared = <SelectorRow>[];
        for (final row in probes) {
          final was = before[row.seq];
          final now = measure(row);
          if (was == null || now == null) continue;
          compared.add(row);
          expect(now.name, closeTo(was.name, 0.5), reason: '${row.node} 이름 칸');
          expect(now.height, closeTo(was.height, 0.5), reason: '${row.node} 줄 높이');
        }
        expect(compared.any((row) => picked.stopsAway(row) != null), isTrue, reason: '「+N역」 줄도 견준다');
        expect(tester.takeException(), isNull);
      });
    }

    // 14회차: 「폐역·폐선 표시」를 끄면 아래 칸(옛 역·노선)은 꺼진 채 빈 칸으로 보인다. 저장된 값은 그대로라 다시 켜면 돌아온다
    testWidgets('14회차 꺼진 하위 체크 칸은 빈 칸으로 보이고 저장된 값은 남는다', skip: _skip != null, (tester) async {
      final container = await _screen(tester, rig, AppLocale.ko, 'l_joban_line', scale: 1.0);
      final options = container.read(displayOptionsProvider.notifier);
      await tester.runAsync(() => options.update(showClosed: true, showArchive: true));
      await _frames(tester, 5);
      List<Checkbox> boxes() => tester.widgetList<Checkbox>(find.byType(Checkbox)).toList();
      expect(boxes()[1].value, isTrue);
      await tester.runAsync(() => options.update(showClosed: false));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await _frames(tester, 10);
      expect(boxes()[1].onChanged, isNull, reason: '끈 칸');
      expect(boxes()[1].value, isFalse, reason: '꺼진 칸은 체크가 보이지 않는다');
      expect(container.read(displayOptionsProvider).showArchive, isTrue, reason: '저장된 값은 그대로다');
      await tester.runAsync(() => options.update(showClosed: true));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await _frames(tester, 10);
      expect(boxes()[1].value, isTrue, reason: '다시 켜면 저장된 값이 돌아온다');
      expect(tester.takeException(), isNull);
    });

    // 14회차: 머리글 제목이 날짜 칩에 붙지 않고(사이 8), 회사 이름 칸이 짧은 회사 이름 하나도 못 담으면 회사·km 줄을 통째로 흘린다(「st · JR C」 토막 없음)
    for (final width in const [360.0, 430.0, 640.0]) {
      testWidgets('14회차 머리글 제목과 날짜 칩 사이는 8 이상이고, km를 붙박을 때 회사 칸은 72 이상이다 (폭 $width)', skip: _skip != null, (tester) async {
        for (final locale in AppLocale.values) {
          await _screen(tester, rig, locale, _lineNamed(rig, '東海道本線'), width: width, scale: 1.0);
          final bar = find.byType(AppBar);
          final marquees = find.descendant(of: bar, matching: find.byType(MarqueeText));
          final title = tester.getRect(marquees.first);
          final chip = tester.getRect(find.byType(SessionDateChip));
          expect(chip.left - title.right, greaterThanOrEqualTo(8 - 0.5), reason: locale.languageCode);
          final km = find.descendant(of: bar, matching: find.byWidgetPredicate((w) => w is Text && (w.data?.startsWith(' · ') ?? false)));
          if (km.evaluate().isNotEmpty) {
            // 회사 이름만 흐르는 칸은 짧은 회사 이름 하나를 담을 만큼 넓다
            expect(tester.getRect(marquees.last).width, greaterThanOrEqualTo(72 - 0.5), reason: locale.languageCode);
          } else {
            // 통째로 흐르는 줄에는 회사 이름과 km가 함께 있다
            final meta = tester.widget<MarqueeText>(marquees.last);
            expect(meta.text, contains('km'), reason: locale.languageCode);
          }
          expect(tester.takeException(), isNull, reason: locale.languageCode);
          await tester.pumpWidget(const SizedBox());
        }
      });
    }
  });
}
