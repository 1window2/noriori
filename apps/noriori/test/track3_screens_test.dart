import 'dart:async';
import 'dart:io';
import 'dart:ui' show CheckedState, Tristate;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori/app/bootstrap.dart';
import 'package:noriori/app/file_share.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/start_gate.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/theme/tokens.dart';
import 'package:noriori/features/data/controller/import_controller.dart';
import 'package:noriori/features/data/ui/blocked_start_screen.dart';
import 'package:noriori/features/data/ui/import_screen.dart';
import 'package:noriori/features/data/ui/manual_match_screen.dart';
import 'package:noriori/features/settings/controller/pack_update_controller.dart';
import 'package:noriori/features/settings/ui/pack_update_screen.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import 'shown_text.dart';
import 'wait_until.dart';

// 12회차 Track 3: CSV 확인 화면의 구역·수동 선택, 시작 예외의 기록 내보내기, 데이터 내려받기 화면.
// 세 언어를 좁은 폭(320)·가장 큰 글자로 그려 넘침까지 본다.

const _ongoing = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);

/// 노선 l의 계통 r: a–b–c.
Network _network() => Network(
      NetworkData(
        routes: const [NetRoute(id: 'r', lineId: 'l', role: 'main', fromNode: 'a', toNode: 'c', closed: false)],
        edges: const [
          NetEdge(id: 'ab', n: 1, from: 'a', to: 'b', meters: 1000),
          NetEdge(id: 'bc', n: 2, from: 'b', to: 'c', meters: 2000),
        ],
        routeEdges: const [
          NetRouteEdge(routeId: 'r', seq: 0, edgeId: 'ab'),
          NetRouteEdge(routeId: 'r', seq: 1, edgeId: 'bc'),
        ],
        stops: [
          for (final (seq, node) in ['a', 'b', 'c'].indexed)
            NetStop(routeId: 'r', seq: seq, node: node, kmCum: seq.toDouble(), isStop: true, period: _ongoing),
        ],
        attrs: [
          for (final edge in ['ab', 'bc'])
            NetAttr(edgeId: edge, lineId: 'l', operatorId: 'o', lineageId: 'lg', carryoverGroup: 'c', period: _ongoing),
        ],
        lives: [for (final edge in ['ab', 'bc']) NetLife(edgeId: edge, suspended: false, period: _ongoing)],
        units: const [],
        publicNodes: const {'a', 'b', 'c'},
        nodeGroups: const {},
        lineOrder: const ['l'],
      ),
    );

const _book = NameBook(lines: {'l': '試験線'}, routes: {}, operators: {});

final class _Fixed extends ImportController {
  _Fixed(this.step);

  final ImportStep step;

  @override
  ImportStep build() => step;
}

CsvRide _csv(String line, String from, String to, {String? date}) => CsvRide(
      company: '会社',
      line: line,
      from: from,
      to: to,
      meters: 3000,
      dateInput: date,
      comment: null,
      raw: '会社,$line,$from,$to,3.0,${date ?? '0000-00-00'}',
    );

const _matched = RowMatched(lineId: 'l', routeId: 'r', fromNode: 'a', toNode: 'b', meters: 1000);

ExistingRide _dup() => const ExistingRide(
      rideId: RideId('old'),
      key: RideKey(lines: ['l'], from: 'n:a', to: 'n:b', date: '2015-03-14'),
      dateInput: '2015-03-14',
      lineLabel: '試験線',
      fromLabel: 'A駅',
      toLabel: 'B駅',
    );

/// 구역마다 한 행: 중복 후보, 못 맞춘 행, 새 기록, 지운 기록, 있던 기록.
ImportPlan _plan() => ImportPlan(
      rows: [
        ImportRow(
          row: _csv('試験線', 'A駅', 'B駅', date: '2015-03-14'),
          result: _matched,
          rideId: const RideId('1'),
          state: ImportState.fresh,
          duplicates: [_dup()],
        ),
        ImportRow(row: _csv('謎線', 'X駅', 'Y駅'), result: const RowMissed(MissReason.line), rideId: const RideId('2'), state: ImportState.fresh),
        ImportRow(row: _csv('試験線', 'B駅', 'C駅'), result: _matched, rideId: const RideId('3'), state: ImportState.fresh),
        ImportRow(row: _csv('試験線', 'A駅', 'C駅'), result: _matched, rideId: const RideId('4'), state: ImportState.deleted),
        ImportRow(row: _csv('試験線', 'C駅', 'A駅'), result: _matched, rideId: const RideId('5'), state: ImportState.existing),
      ],
      broken: const [],
    );

List<Override> _importOverrides(ImportReady ready, {Network? network}) => [
      importControllerProvider.overrideWith(() => _Fixed(ready)),
      networkProvider.overrideWithValue(network ?? _network()),
      initialNameBooksProvider.overrideWithValue(const {AppLocale.ko: _book, AppLocale.ja: _book, AppLocale.en: _book}),
      // 시험 망의 역은 ID와 같은 글자가 이름이다
      importStopNamesProvider.overrideWith((ref, key) async => const {'a': 'a', 'b': 'b', 'c': 'c'}),
    ];

/// 좁은 폭과 큰 글자. 넘치면 시험이 실패한다.
void _narrow(WidgetTester tester, {double width = 320, double height = 640}) {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Widget _scaled(Widget child) => Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(maxTextScale)),
        child: child,
      ),
    );

Widget _routerApp(List<Override> overrides, {double scale = 1}) {
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (context, state) => const ImportScreen()),
      GoRoute(
        path: ManualMatchScreen.path,
        builder: (context, state) => ManualMatchScreen(index: state.extra! as int),
      ),
    ],
  );
  return TranslationProvider(
    child: ProviderScope(
      overrides: overrides,
      child: Builder(
        builder: (context) => MaterialApp.router(
          theme: appTheme(Brightness.light),
          locale: TranslationProvider.of(context).flutterLocale,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          routerConfig: router,
        ),
      ),
    ),
  );
}

Widget _plainApp(Widget home, {List<Override> overrides = const [], double scale = 1}) => TranslationProvider(
      child: ProviderScope(
        overrides: overrides,
        child: Builder(
          builder: (context) => MaterialApp(
            theme: appTheme(Brightness.light),
            locale: TranslationProvider.of(context).flutterLocale,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: home,
          ),
        ),
      ),
    );

ImportReady _readyOf(WidgetTester tester) {
  final element = tester.element(find.byType(ImportScreen));
  return ProviderScope.containerOf(element).read(importControllerProvider) as ImportReady;
}

final class _Share implements FileShare {
  final shared = <String>[];
  final files = <List<File>>[];

  @override
  Future<void> share(String name, Uint8List bytes) async => shared.add(name);

  @override
  Future<void> shareFiles(List<File> files) async => this.files.add(files);
}

/// 확인과 받기를 바꿔 끼운 내려받기.
final class _FakeDownloader extends PackDownloader {
  _FakeDownloader(Directory root, {required this.answer, this.result = const PackInstalled('2027-01-01'), this.untilCancel = false})
      : super(support: root, datasets: root, fetch: (_) async => const Stream.empty(), appBuild: 1);

  final PackCheck answer;
  final PackDownload result;

  /// 취소할 때까지 받는 중으로 남는다
  final bool untilCancel;
  final _cancel = Completer<void>();
  bool get aborted => _cancel.isCompleted;

  /// 받기가 끝났다(완료·취소·실패)
  bool finished = false;

  @override
  Future<PackCheck> check({required String currentEdition}) async => answer;

  @override
  void abort() => _cancel.complete();

  @override
  Future<PackDownload> download(PackAvailable offer, {void Function(int received, int total)? onProgress}) async {
    onProgress?.call(0, offer.totalBytes);
    onProgress?.call(offer.totalBytes ~/ 2, offer.totalBytes);
    await (untilCancel ? _cancel.future : Future<void>.delayed(const Duration(milliseconds: 10)));
    finished = true;
    if (aborted) return const PackCancelled();
    onProgress?.call(offer.totalBytes, offer.totalBytes);
    return result;
  }
}

PackAvailable _offer() => PackAvailable(
      manifest: const PackManifest(
        edition: '2027-01-01',
        schemaVersion: packSchemaVersion,
        files: {'master.sqlite': PackFile(sha256: '', size: 30 * 1024 * 1024)},
      ),
      manifestText: '{}',
      signature: 'sig',
      source: Uri.parse('https://example.test/manifest.json'),
    );

void main() {
  setUp(() {
    LocaleSettings.setLocaleSync(AppLocale.ko);
    addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
  });

  group('CSV 확인 화면 (DESIGN §10.2)', () {
    testWidgets('승하차 스위치는 접근성 트리에서 한 노드로 제목·설명·켬 상태를 읽는다', (tester) async {
      final handle = tester.ensureSemantics();
      _narrow(tester, width: 800, height: 2400);
      await tester.pumpWidget(_routerApp(_importOverrides(ImportReady('a.csv', _plan()))));
      await tester.pumpAndSettle();
      final t = AppLocale.ko.buildSync().importing;
      // 켬 상태를 가진 노드는 하나이고 이름(제목·설명)도 그 노드에 있다. 이름 없는 스위치 노드가 따로 남으면 VoiceOver가 「0」으로 읽는다
      final switches = find.semantics.byPredicate((n) => n.flagsCollection.isToggled != Tristate.none);
      expect(switches, findsOne);
      // 이름은 정확히 제목(「양 끝 역을 승하차로」), 풀이는 hint. 「0」·「1」 같은 값이나 줄바꿈 섞인 이름이 아니다
      expect(
        switches.evaluate().single,
        isSemantics(label: t.alighted, hint: t.alightedHint, hasToggledState: true, isToggled: false, hasTapAction: true, isEnabled: true),
      );
      expect(switches.evaluate().single.value, isEmpty);
      // 안쪽 SwitchListTile(ListTile·Switch)은 접근성 트리에 아무 노드도 내지 않는다
      expect(find.semantics.byPredicate((n) => n.label == t.alightedHint || (n.label.isEmpty && n.flagsCollection.isToggled != Tristate.none)), findsNothing);
      await tester.tap(find.text(t.alighted));
      await tester.pumpAndSettle();
      expect(_readyOf(tester).alighted, isTrue);
      expect(switches.evaluate().single, isSemantics(label: t.alighted, isToggled: true));
      // 화면 읽기의 실행(탭 동작)도 손가락 누름과 같이 끈다
      tester.semantics.tap(switches);
      await tester.pumpAndSettle();
      expect(_readyOf(tester).alighted, isFalse);
      expect(switches.evaluate().single, isSemantics(isToggled: false));
      handle.dispose();
    });

    testWidgets('구역과 건수: 중복 후보·지운 기록은 기본 끔, 있던 기록은 체크 없음, 승하차 스위치는 기본 끔', (tester) async {
      _narrow(tester, width: 800, height: 2400);
      await tester.pumpWidget(_routerApp(_importOverrides(ImportReady('a.csv', _plan()))));
      await tester.pumpAndSettle();
      for (final title in ['중복 후보', '노선을 찾지 못한 행', '새 기록', '삭제했던 기록', '이미 있는 기록']) {
        expect(find.textContaining(title), findsWidgets, reason: title);
      }
      // 중복 후보는 펼쳐져 기존 기록을 보인다
      expect(find.textContaining('기존: 2015-03-14 試験線 A駅 → B駅'), findsOneWidget);
      expect(find.text('2건 가져오기'), findsOneWidget);
      expect(_readyOf(tester).selection.picked, {1, 2});
      final alight = tester.widget<SwitchListTile>(find.widgetWithText(SwitchListTile, '양 끝 역을 승하차로'));
      expect(alight.value, isFalse);
      await tester.tap(find.text('양 끝 역을 승하차로'));
      await tester.pumpAndSettle();
      expect(_readyOf(tester).alighted, isTrue);
      // 구역 머리의 체크(첫 체크 상자가 중복 후보 구역)로 중복을 켠다
      final headers = find.byWidgetPredicate((w) => w is Checkbox && w.tristate);
      expect(headers, findsNWidgets(4), reason: '있던 기록 구역은 체크가 없다');
      await tester.tap(headers.first);
      await tester.pumpAndSettle();
      expect(find.text('3건 가져오기'), findsOneWidget);
      expect(_readyOf(tester).selection.picked, {0, 1, 2});
      // 지운 기록 구역은 접혀 있다. 펼치면 행이 보인다
      expect(findShown('試験線 A駅 → C駅'), findsNothing);
      await tester.tap(find.textContaining('삭제했던 기록'));
      await tester.pumpAndSettle();
      expect(find.text('試験線 A駅 → C駅'), findsOneWidget);
    });

    testWidgets('구역 체크는 일부만 고르면 섞인 상태(mixed)로 읽힌다', (tester) async {
      _narrow(tester, width: 800, height: 2400);
      final plan = ImportPlan(
        rows: [
          for (final id in ['1', '2'])
            ImportRow(row: _csv('試験線', 'A駅', 'B駅'), result: _matched, rideId: RideId(id), state: ImportState.fresh),
        ],
        broken: const [],
      );
      await tester.pumpWidget(_routerApp(_importOverrides(ImportReady('a.csv', plan))));
      await tester.pumpAndSettle();
      final rows = find.byWidgetPredicate((w) => w is Checkbox && !w.tristate);
      await tester.tap(rows.first);
      await tester.pumpAndSettle();
      final header = tester.widget<Checkbox>(find.byWidgetPredicate((w) => w is Checkbox && w.tristate));
      expect(header.value, isNull);
      final handle = tester.ensureSemantics();
      final data = tester.getSemantics(find.byWidgetPredicate((w) => w is Checkbox && w.tristate)).getSemanticsData();
      expect(data.flagsCollection.isChecked, CheckedState.mixed);
      handle.dispose();
      expect(find.text('1건 가져오기'), findsOneWidget);
    });

    testWidgets('못 맞춘 행을 눌러 노선·역을 고르면 그 행에 「직접 선택」이 붙고, 해제하면 돌아간다', (tester) async {
      _narrow(tester, width: 800, height: 2400);
      await tester.pumpWidget(_routerApp(_importOverrides(ImportReady('a.csv', _plan()))));
      await tester.pumpAndSettle();
      await tester.tap(find.text('謎線 X駅 → Y駅'));
      await tester.pumpAndSettle();
      // 수동 선택 화면: 원문 카드와 단계
      expect(find.text('노선·역 직접 선택'), findsOneWidget);
      expect(find.text('会社,謎線,X駅,Y駅,3.0,0000-00-00'), findsOneWidget);
      expect(find.text('노선 없음'), findsOneWidget);
      expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, '이 구간으로')).onPressed, isNull);
      await tester.enterText(find.byType(TextField), '試験');
      await tester.pumpAndSettle();
      await tester.tap(findWithShown(ListTile, '試験線'));
      await tester.pumpAndSettle();
      // 같은 역끼리는 갈 수 없다: 단추가 꺼진다
      await tester.tap(find.text('a'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('a').last);
      await tester.pumpAndSettle();
      expect(findShown('이 노선으로 갈 수 없는 구간'), findsOneWidget);
      expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, '이 구간으로')).onPressed, isNull);
      await tester.tap(find.text('c'));
      await tester.pumpAndSettle();
      expect(findShown('a → c · 3.0 km'), findsOneWidget);
      await tester.tap(find.text('이 구간으로'));
      await tester.pumpAndSettle();
      expect(find.byType(ManualMatchScreen), findsNothing);
      final ready = _readyOf(tester);
      expect(ready.manual, {1});
      expect((ready.plan.rows[1].result as RowMatched).toNode, 'c');
      expect(ready.selection.has(1), isTrue);
      expect(find.text('직접 선택'), findsOneWidget);
      expect(find.text('3.0 km'), findsWidgets);
      await tester.tap(find.text('선택 해제'));
      await tester.pumpAndSettle();
      expect(_readyOf(tester).manual, isEmpty);
      expect(_readyOf(tester).plan.rows[1].result, isA<RowMissed>());
      expect(findShown('직접 선택'), findsNothing);
    });

    testWidgets('노선 찾기는 장음 기호를 치지 않아도 찾고, 지금 단계만 바탕을 채운 진한 글이다', (tester) async {
      _narrow(tester, width: 800, height: 2400);
      const book = NameBook(lines: {'l': 'Tōhoku Main Line'}, routes: {}, operators: {});
      await tester.pumpWidget(_routerApp([
        for (final item in _importOverrides(ImportReady('a.csv', _plan()))) item,
        nameBookProvider.overrideWithValue(book),
      ]));
      await tester.pumpAndSettle();
      await tester.tap(find.text('謎線 X駅 → Y駅'));
      await tester.pumpAndSettle();
      final t = AppLocale.ko.buildSync().importing;
      TextButton step(String label) => tester.widget<TextButton>(find.widgetWithText(TextButton, label));
      Color? ground(String label) => step(label).style?.backgroundColor?.resolve({WidgetState.disabled});
      Color? ink(String label) => step(label).style?.foregroundColor?.resolve({WidgetState.disabled});
      expect(ground(t.stepLine), AppTokens.light.lineRiddenSoft);
      expect(ink(t.stepLine), AppTokens.light.text);
      expect(ground(t.stepFrom), isNull);
      // 화면 읽기는 「골라짐」을 단계 이름과 한 자리에서 읽는다
      final semantics = tester.ensureSemantics();
      expect(tester.getSemantics(find.text(t.stepLine)), isSemantics(label: t.stepLine, isSelected: true, isButton: true));
      expect(tester.getSemantics(find.text(t.stepFrom)), isSemantics(label: t.stepFrom, isSelected: false, isButton: true));
      semantics.dispose();
      // 다른 찾기와 같이 장음 기호가 있든 없든 같다
      for (final query in const ['tohoku', 'Tōhoku']) {
        await tester.enterText(find.byType(TextField), query);
        await tester.pumpAndSettle();
        expect(findWithShown(ListTile, 'Tōhoku Main Line'), findsOneWidget, reason: query);
      }
      await tester.enterText(find.byType(TextField), 'zzz');
      await tester.pumpAndSettle();
      expect(findShown(t.noLines), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'tohoku');
      await tester.pumpAndSettle();
      await tester.tap(findWithShown(ListTile, 'Tōhoku Main Line'));
      await tester.pumpAndSettle();
      expect(ground('Tōhoku Main Line'), isNull, reason: '지난 단계는 고른 이름을 보이는 누를 수 있는 글이다');
      expect(ground(t.stepFrom), AppTokens.light.lineRiddenSoft);
    });

    testWidgets('날짜가 있는 행도 「모든 시기 역 보기」로 그날 없던 역을 고를 수 있다', (tester) async {
      _narrow(tester, width: 800, height: 2400);
      // 역 c는 2000년에 생겼다. 1990년 행에서는 처음에 보이지 않는다
      const late = NetPeriod.fromRow(fromLo: '2000-01-01', fromHi: '2000-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);
      final base = _network().data;
      final network = Network(
        NetworkData(
          routes: base.routes,
          edges: base.edges,
          routeEdges: base.routeEdges,
          stops: [
            for (final stop in base.stops)
              stop.node == 'c' ? NetStop(routeId: 'r', seq: stop.seq, node: 'c', kmCum: stop.kmCum, isStop: true, period: late) : stop,
          ],
          attrs: base.attrs,
          lives: base.lives,
          units: const [],
          publicNodes: base.publicNodes,
          nodeGroups: const {},
          lineOrder: const ['l'],
        ),
      );
      final plan = ImportPlan(
        rows: [
          ImportRow(row: _csv('謎線', 'X駅', 'Y駅', date: '1990-05-01'), result: const RowMissed(MissReason.station), rideId: const RideId('1'), state: ImportState.fresh),
        ],
        broken: const [],
      );
      await tester.pumpWidget(_routerApp(_importOverrides(ImportReady('a.csv', plan), network: network)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('謎線 X駅 → Y駅'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '試験線');
      await tester.pumpAndSettle();
      await tester.tap(findWithShown(ListTile, '試験線'));
      await tester.pumpAndSettle();
      expect(find.text('c'), findsNothing);
      await tester.tap(find.text('모든 시기 역 보기'));
      await tester.pumpAndSettle();
      expect(find.text('c'), findsOneWidget);
    });

    for (final locale in AppLocale.values) {
      testWidgets('좁은 폭·큰 글자에서 넘치지 않는다 (${locale.languageCode})', (tester) async {
        LocaleSettings.setLocaleSync(locale);
        _narrow(tester);
        await tester.pumpWidget(_routerApp(_importOverrides(ImportReady('a-very-long-file-name-for-import.csv', _plan())), scale: maxTextScale));
        await tester.pumpAndSettle();
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -2000));
        await tester.pumpAndSettle();
        await tester.drag(find.byType(CustomScrollView), const Offset(0, 4000));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(find.text('謎線 X駅 → Y駅'), 100, scrollable: find.byType(Scrollable).first);
        // 아래 고정 단추에 가리지 않게 보이는 자리로 옮긴 뒤 누른다
        await tester.ensureVisible(find.text('謎線 X駅 → Y駅'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('謎線 X駅 → Y駅'));
        await tester.pumpAndSettle();
        expect(find.byType(ManualMatchScreen), findsOneWidget);
        await tester.enterText(find.byType(TextField), '試験線');
        await tester.pumpAndSettle();
        // 목록은 위아래 고정 영역 사이에서 밀린다. 보이게 한 뒤 누른다
        Future<void> tapShown(Finder finder) async {
          await tester.ensureVisible(finder);
          await tester.pumpAndSettle();
          await tester.tap(finder);
          await tester.pumpAndSettle();
        }

        // 화면 밖에 미리 그려 둔 줄도 찾는다(skipOffstage: false)
        await tapShown(findWithShown(ListTile, '試験線', skipOffstage: false));
        await tapShown(find.widgetWithText(ListTile, 'a', skipOffstage: false));
        await tapShown(find.widgetWithText(ListTile, 'c', skipOffstage: false));
        expect(findShownContaining('3.0 km'), findsWidgets);
      });
    }
  });

  group('시작 예외의 기록 내보내기 (ARCHITECTURE §3.6 S9)', () {
    for (final locale in AppLocale.values) {
      testWidgets('재시도·공간 부족·업데이트 화면에 내보내기가 있고 결과를 알린다 (${locale.languageCode})', (tester) async {
        LocaleSettings.setLocaleSync(locale);
        final start = locale.buildSync().start;
        _narrow(tester);
        var calls = 0;
        Future<RescueShown> rescue() async {
          calls++;
          return RescueShown.exported;
        }

        for (final (screen, hint) in [
          (BlockedStartScreen.retry(reason: 'x', code: 'S9', onAction: () {}, onRescue: rescue), start.rescueHint),
          // 공간이 모자라면 새 파일을 만들지 못하고 원본을 그대로 넘긴다
          (BlockedStartScreen.noSpace(reason: 'ENOSPC', code: 'S3', onAction: () {}, onRescue: rescue), start.rescueOriginalHint),
          (BlockedStartScreen.update(onRescue: rescue), start.rescueHint),
        ]) {
          await tester.pumpWidget(const SizedBox());
          await tester.pumpWidget(_plainApp(_scaled(screen)));
          await tester.pumpAndSettle();
          expect(findShown(hint), findsOneWidget);
          await tester.tap(find.text(start.rescue));
          await tester.pumpAndSettle();
          expect(findShown(start.rescued), findsOneWidget);
        }
        expect(calls, 3);
      });
    }

    testWidgets('도는 동안 20dp 돌림 표시를 두고, 실패·없음·원본은 그에 맞게 알린다', (tester) async {
      final start = AppLocale.ko.buildSync().start;
      for (final (answer, message) in [
        (() async => RescueShown.none, start.rescueNone),
        (() async => RescueShown.raw, start.rescuedRaw),
        (() async => throw StateError('x'), start.rescueFailed),
      ]) {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(_plainApp(BlockedStartScreen.retry(reason: 'x', onRescue: answer)));
        await tester.pumpAndSettle();
        await tester.tap(find.text(start.rescue));
        await tester.pumpAndSettle();
        expect(findShown(message), findsOneWidget);
      }
      final gate = Completer<RescueShown>();
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(_plainApp(BlockedStartScreen.retry(reason: 'x', onRescue: () => gate.future)));
      await tester.pumpAndSettle();
      await tester.tap(find.text(start.rescue));
      await tester.pump();
      final spinner = find.byType(CircularProgressIndicator);
      expect(spinner, findsOneWidget);
      expect(tester.getSize(spinner), const Size(20, 20));
      gate.complete(RescueShown.exported);
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('시작 문은 분류 못 한 예외를 S9로 보이고 주입한 공유로 기록 파일을 넘긴다', (tester) async {
      final share = _Share();
      final rescues = <bool>[];
      await tester.pumpWidget(
        TranslationProvider(
          child: StartGate(
            start: ({bool restoring = false}) async => const AppStart(StartRetryLater('boom', stage: StartStage.unclassified), null),
            share: share,
            rescue: ({required bool noSpace}) async {
              rescues.add(noSpace);
              return RescueBackup(name: 'noriori-1.json', bytes: Uint8List(1), rides: 1, unreadable: const []);
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('자세히'));
      await tester.pumpAndSettle();
      expect(find.textContaining('코드 S9'), findsOneWidget);
      await tester.tap(find.text('기록 파일 내보내기'));
      await tester.pumpAndSettle();
      expect(share.shared, ['noriori-1.json']);
      expect(rescues, [false]);
      expect(findShown('기록 파일 내보냄'), findsOneWidget);
    });

    testWidgets('공간 부족이면 원본 파일을 그대로 넘긴다', (tester) async {
      final share = _Share();
      final original = [File('user.sqlite')];
      await tester.pumpWidget(
        TranslationProvider(
          child: StartGate(
            start: ({bool restoring = false}) async =>
                const AppStart(StartRetryLater('ENOSPC', stage: StartStage.pack, noSpace: true), null),
            share: share,
            rescue: ({required bool noSpace}) async => noSpace ? RescueOriginal(original) : null,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('기록 파일 내보내기'));
      await tester.pumpAndSettle();
      expect(share.files.single, original);
      expect(findShown('기록 파일 원본 내보냄'), findsOneWidget);
    });
  });

  group('데이터 내려받기 화면 (ARCHITECTURE §4.5 P1)', () {
    late Directory root;

    setUp(() {
      root = Directory.systemTemp.createTempSync('pack-screen');
      addTearDown(() => root.deleteSync(recursive: true));
    });

    List<Override> overrides(PackDownloader downloader, {void Function()? restart}) => [
          packDownloaderProvider.overrideWithValue(downloader),
          waitingPackProvider.overrideWith((ref) async => null),
          editionProvider.overrideWithValue('2026-11-02'),
          packFactsProvider.overrideWith((ref) async => const PackFacts(stations: 9000, lines: 600)),
          restartProvider.overrideWithValue(restart ?? () {}),
        ];

    testWidgets('확인 → 새 판 → 내려받기 → 준비 완료 → 지금 적용', (tester) async {
      var restarted = 0;
      final downloader = _FakeDownloader(root, answer: _offer());
      await tester.pumpWidget(_plainApp(const PackUpdateScreen(), overrides: overrides(downloader, restart: () => restarted++)));
      await tester.pumpAndSettle();
      expect(find.text('2026-11-02'), findsOneWidget);
      expect(find.text('사용 중'), findsOneWidget);
      await tester.tap(find.text('새 데이터 확인'));
      await tester.pumpAndSettle();
      expect(findShown('새 데이터 2027-01-01'), findsOneWidget);
      expect(findShown('내려받기 크기 30.0 MB'), findsOneWidget);
      await tester.runAsync(() => tester.tap(find.text('내려받기')));
      await waitUntil(tester, () => downloader.finished);
      await tester.pumpAndSettle();
      expect(findShown('새 데이터 준비 완료 · 2027-01-01'), findsOneWidget);
      await tester.tap(find.text('지금 적용'));
      expect(restarted, 1);
    });

    testWidgets('받는 중에 취소하면 취소를 알리고 다시 확인할 수 있다', (tester) async {
      final downloader = _FakeDownloader(root, answer: _offer(), untilCancel: true);
      await tester.pumpWidget(_plainApp(const PackUpdateScreen(), overrides: overrides(downloader)));
      await tester.tap(find.text('새 데이터 확인'));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(find.text('내려받기'));
        await tester.pump();
        expect(find.textContaining('내려받는 중'), findsOneWidget);
        await tester.tap(find.text('취소'));
      });
      await waitUntil(tester, () => downloader.finished);
      await tester.pumpAndSettle();
      expect(downloader.aborted, isTrue);
      expect(findShown('내려받기 취소함'), findsOneWidget);
      expect(find.text('다시 시도'), findsOneWidget);
    });

    for (final (answer, message) in [
      (const PackUpToDate('2026-11-02'), '최신 데이터 사용 중'),
      (const PackRefused(PackRefusal.signature, '서명이 없다'), '서명 확인 실패 · 받지 않음'),
      (const PackRefused(PackRefusal.downgrade), '이전에 본 것보다 오래된 데이터 · 받지 않음'),
      (const PackNeedsAppUpdate('2027-09-01'), '새 데이터는 앱 업데이트 필요'),
      (const PackCheckFailed('SocketException'), '연결 실패 · 네트워크 확인'),
      // 매니페스트 404(공개한 판 없음)는 네트워크 실패와 다르다
      (const PackNoRelease(), '공개된 새 데이터 없음 · 현재 버전 유지'),
    ]) {
      testWidgets('확인 결과: $message', (tester) async {
        await tester.pumpWidget(_plainApp(const PackUpdateScreen(), overrides: overrides(_FakeDownloader(root, answer: answer))));
        await tester.tap(find.text('새 데이터 확인'));
        await tester.pumpAndSettle();
        expect(findShown(message), findsOneWidget);
      });
    }

    for (final locale in AppLocale.values) {
      testWidgets('매니페스트 404는 연결 실패가 아니라 공개 판 없음 안내다 (${locale.languageCode})', (tester) async {
        LocaleSettings.setLocaleSync(locale);
        addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
        final t = locale.buildSync().pack;
        await tester.pumpWidget(_plainApp(const PackUpdateScreen(), overrides: overrides(_FakeDownloader(root, answer: const PackNoRelease()))));
        await tester.tap(find.text(t.check));
        await tester.pumpAndSettle();
        expect(findShown(t.noRelease), findsOneWidget);
        expect(findShown(t.checkFailed), findsNothing);
        expect(find.byIcon(Icons.info_outline), findsOneWidget);
        expect(find.text(t.details), findsNothing);
        // 공개 판이 없는 것은 실패가 아니라 버튼도 「다시 시도」가 아닌 「다시 확인」이고, 누르면 다시 확인한다
        expect(find.widgetWithText(OutlinedButton, t.recheck), findsOneWidget);
        expect(find.text(t.retry), findsNothing);
        await tester.tap(find.widgetWithText(OutlinedButton, t.recheck));
        await tester.pumpAndSettle();
        expect(findShown(t.noRelease), findsOneWidget);
      });
    }

    testWidgets('공간 부족과 실패는 원문을 「자세히」에 접는다', (tester) async {
      final downloader = _FakeDownloader(root, answer: _offer(), result: const PackDownloadFailed('rail.pmtiles: 해시가 다르다'));
      await tester.pumpWidget(_plainApp(const PackUpdateScreen(), overrides: overrides(downloader)));
      await tester.tap(find.text('새 데이터 확인'));
      await tester.pumpAndSettle();
      await tester.runAsync(() => tester.tap(find.text('내려받기')));
      await waitUntil(tester, () => downloader.finished);
      await tester.pumpAndSettle();
      expect(findShown('내려받기 실패 · 사용 중인 데이터는 그대로'), findsOneWidget);
      expect(findShownContaining('해시'), findsNothing);
      await tester.tap(find.text('자세히'));
      await tester.pumpAndSettle();
      expect(find.textContaining('해시가 다르다'), findsOneWidget);
    });

    for (final locale in AppLocale.values) {
      testWidgets('좁은 폭·큰 글자에서 모든 상태가 넘치지 않는다 (${locale.languageCode})', (tester) async {
        LocaleSettings.setLocaleSync(locale);
        _narrow(tester);
        late _FakeDownloader downloader;
        for (final answer in <PackCheck>[
          const PackUpToDate('x'),
          const PackRefused(PackRefusal.format, 'FormatException: 판 이름의 꼴이 맞지 않다 FormatException: 판 이름의 꼴이 맞지 않다'),
          const PackRefused(PackRefusal.downgrade),
          const PackNeedsAppUpdate('x'),
          const PackCheckFailed('x'),
          const PackNoRelease(),
          // 마지막은 받을 수 있는 판: 이어서 받기까지 그린다
          _offer(),
        ]) {
          downloader = _FakeDownloader(root, answer: answer);
          await tester.pumpWidget(const SizedBox());
          await tester.pumpWidget(_plainApp(const PackUpdateScreen(), overrides: overrides(downloader), scale: maxTextScale));
          await tester.tap(find.byType(FilledButton));
          await tester.pumpAndSettle();
        }
        await tester.runAsync(() => tester.tap(find.byType(FilledButton)));
        await waitUntil(tester, () => downloader.finished);
        await tester.pumpAndSettle();
      });
    }
  });
}

