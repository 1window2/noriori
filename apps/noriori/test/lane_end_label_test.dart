import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/widgets/text_rules.dart';
import 'package:noriori/features/record/controller/record_session_controller.dart';
import 'package:noriori/features/record/ui/session_lines.dart';
import 'package:noriori/features/record/ui/session_painters.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import 'whole_words.dart';

const _empty = NetworkData(routes: [], edges: [], routeEdges: [], stops: [], attrs: [], lives: [], units: [], publicNodes: {}, nodeGroups: {});
const _ko = {'a': '한신 고베 고속선', 'b': '한큐 고베 고속선', 'q': '산요 전기철도 본선', 'r': '한신 본선'};

const _state = RecordSessionState(floorDate: defaultFloorDate, lineId: 'me', routeId: 'r', dateInput: '2026-11-01', names: {'n': '니시다이', 'm': '산요니시다이'});

SelectorLink _link(String line, {String? node, String? to}) =>
    SelectorLink(seq: 1, kind: 'transfer', otherLineId: line, otherRouteId: null, validFromLo: '1988-04-01', validToHi: to, otherNode: node);

LaneEnd _end(String line, {List<String> nexts = const [], bool start = false, String? to, bool gone = false, bool suspended = false, String? node}) => LaneEnd(
      DisplayLink(link: _link(line, to: to, node: node), gone: gone, suspended: suspended),
      start: start,
      nexts: [for (final next in nexts) _link(next)],
      faded: gone,
    );

/// 병주 끝 이름표의 글과 줄바꿈, 폐지·운휴·개업 전 안내 상자 (DESIGN §8.1, 사용자 결정 2026-12-01).
void main() {
  Future<void> pump(WidgetTester tester, SelectorLine line, {double width = 360, double scale = 1, AppLocale locale = AppLocale.ko}) async {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    LocaleSettings.setLocaleSync(locale);
    final network = Network(_empty);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        networkProvider.overrideWithValue(network),
        nameBookProvider.overrideWithValue(const NameBook(lines: _ko, routes: {}, operators: {})),
        displayRulesProvider.overrideWithValue(DisplayRules(network, today: '2026-11-01')),
        stationMarksProvider.overrideWithValue(const StationMarks()),
        mapMarkersProvider.overrideWith((ref) => const <MapMarker>[]),
        recordSessionProvider.overrideWithBuild((ref, notifier) => _state),
      ],
      child: TranslationProvider(
        child: MaterialApp(
          locale: locale.flutterLocale,
          supportedLocales: AppLocaleUtils.supportedLocales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: appTheme(Brightness.light),
          home: MediaQuery(
            data: MediaQueryData(size: Size(width, 900), textScaler: TextScaler.linear(scale)),
            child: Scaffold(
              body: Consumer(
                builder: (context, ref, _) => SessionLineTile(
                  line: line,
                  next: null,
                  trunk: TrunkStyle(ref.watch(recordSessionProvider), const [], context.tokens),
                ),
              ),
            ),
          ),
        ),
      ),
    ));
  }

  StopLine stop(List<LaneEnd> ends) => StopLine(
        index: 0,
        row: const SelectorRow(seq: 1, node: 'n', state: StopState.open, selectable: true, kmCum: 0, links: []),
        transfers: const [],
        branchUp: false,
        branchDown: false,
        small: false,
        laneEnds: ends,
      );
  String plain(String text) => text.replaceAll('\u2060', '').replaceAll('\u00A0', ' ');
  List<String> shown(WidgetTester tester) => [for (final text in tester.widgetList<Text>(find.byType(Text))) plain(text.data ?? '')].where((t) => t.contains('선')).toList();

  testWidgets('종점·이어짐·끝난 해·운휴를 노선마다 한 줄로 적고 위아래는 같은 글이다', (tester) async {
    // 글이 한 줄에 다 드는 폭이다. 줄바꿈은 아래 시험이 본다
    await pump(tester, width: 700, stop([
      _end('a', start: true),
      _end('a'),
      _end('b', nexts: ['q']),
      _end('a', nexts: ['q', 'r'], to: '2010-10-01', gone: true),
      _end('b', nexts: ['q'], gone: true, suspended: true),
      _end('b', node: 'm'),
    ]));
    expect(shown(tester), [
      '한신 고베 고속선 종점',
      '한신 고베 고속선 종점',
      '한큐 고베 고속선 › 산요 전기철도 본선',
      '한신 고베 고속선 › 산요 전기철도 본선 · 한신 본선 ~2010',
      '한큐 고베 고속선 › 산요 전기철도 본선 운휴 중',
      '한큐 고베 고속선(산요니시다이) 종점',
    ]);
  });

  testWidgets('환승 줄과 병주 끝 이름표: 좁아서 접혀도 줄 끝에 가운뎃점이 없고, 폐선만 폐선색이다', (tester) async {
    DisplayLink item(String line, {bool gone = false}) => DisplayLink(link: _link(line, to: gone ? '1971-03-01' : null), gone: gone);
    final line = StopLine(
      index: 0,
      row: const SelectorRow(seq: 1, node: 'n', state: StopState.open, selectable: true, kmCum: 0, links: []),
      transfers: [TransferGroup(flow: TransferFlow.values.first, items: [item('b'), item('q', gone: true), item('r')])],
      branchUp: false,
      branchDown: false,
      small: false,
      laneEnds: [_end('a', nexts: ['q', 'r'])],
    );
    var wrapped = 0;
    for (var width = 220.0; width <= 700; width += 20) {
      await pump(tester, line, width: width);
      final context = tester.element(find.byType(SessionLineTile));
      final list = tester.renderObject<RenderParagraph>(find.descendant(of: find.byType(NameList), matching: find.byType(RichText)));
      if (drawnLines(list).length > 1) wrapped++;
      for (final p in paragraphs(tester)) {
        expect(danglingDot(p), isNull, reason: '$width ${drawnLines(p)}');
      }
      final colours = <String, Color?>{};
      list.text.visitChildren((span) {
        if (span case TextSpan(:final text?, :final style) when text.contains('선')) colours[plain(text)] = style?.color;
        return true;
      });
      expect(colours, {
        '한큐 고베 고속선': context.tokens.textMuted,
        '산요 전기철도 본선 ~1971': context.tokens.textClosed,
        '한신 본선': context.tokens.textMuted,
      }, reason: '$width');
    }
    expect(wrapped, greaterThan(3), reason: '시험이 헛돌지 않는다');
  });

  // 10회차 화면 순회 F8 (2026-12-07)
  testWidgets('다른 이름 역 괄호는 영어에서만 앞을 띄우고, 일본어는 전각이다 (C5)', (tester) async {
    for (final (locale, want) in [(AppLocale.en, '한큐 고베 고속선 (산요니시다이)'), (AppLocale.ko, '한큐 고베 고속선(산요니시다이)'), (AppLocale.ja, '한큐 고베 고속선（산요니시다이）')]) {
      await pump(tester, stop([_end('b', node: 'm')]), locale: locale);
      expect(shown(tester).single, startsWith(want), reason: locale.languageCode);
    }
    LocaleSettings.setLocaleSync(AppLocale.ko);
  });

  testWidgets('화면 읽기', (tester) async {
    await pump(tester, stop([_end('a'), _end('b', nexts: ['q'], to: '2010-10-01', gone: true)]));
    final label = tester.getSemantics(find.byType(InkWell)).label;
    expect(label, contains('한신 고베 고속선 종점'));
    expect(label, contains('한큐 고베 고속선, 산요 전기철도 본선으로 이어짐 ~2010'));
  });

  for (final locale in AppLocale.values) {
    testWidgets('좁은 폭·큰 글자에서도 이름과 「종점」이 갈라지지 않는다 (${locale.languageCode})', (tester) async {
      for (final width in [320.0, 360.0]) {
        for (final scale in [1.0, maxTextScale]) {
          await pump(tester, stop([_end('a', nexts: ['q']), _end('b')]), width: width, scale: scale, locale: locale);
          expect(tester.takeException(), isNull);
          final context = tester.element(find.byType(SessionLineTile));
          final style = Theme.of(context).textTheme.bodySmall;
          final room = width - SelectorRuler.textX - 12 - 18;
          for (final text in tester.widgetList<Text>(find.byType(Text))) {
            final data = text.data ?? '';
            if (!plain(data).contains('선')) continue;
            final painter = TextPainter(
              text: TextSpan(text: data, style: style),
              textDirection: TextDirection.ltr,
              textScaler: TextScaler.linear(scale),
            )..layout(maxWidth: room);
            var at = 0;
            for (final _ in painter.computeLineMetrics()) {
              final line = painter.getLineBoundary(TextPosition(offset: at));
              if (line.end >= data.length) break;
              final left = plain(data.substring(0, line.end)).trimRight(), right = plain(data.substring(line.end)).trimLeft();
              // 이름 하나가 줄보다 길 때만 이름 안에서 끊긴다
              final fits = data.split(RegExp(' ?› ?|· ')).every((word) => textWidth(context, word, style) <= room);
              if (fits) expect(left.endsWith('›') || left.endsWith('·') || right.startsWith('›'), isTrue, reason: '$width $scale $left | $right');
              at = line.end;
            }
            painter.dispose();
          }
        }
      }
    });
  }

  testWidgets('폐지·운휴·개업 전 안내 상자는 제목 한 줄이고, 계절과 이관은 둘째 줄이 있다', (tester) async {
    NoticeLine notice(NoticeKind kind) => NoticeLine(
          kind: kind,
          top: const BracketAnchor(seq: 1),
          bottom: const BracketAnchor(seq: 2),
          year: kind == NoticeKind.season ? '4-11' : '2010',
          lineId: kind == NoticeKind.hand ? 'a' : null,
          on: kind == NoticeKind.hand ? '2010-10-01' : null,
        );
    for (final (kind, lines) in [
      (NoticeKind.closed, 1),
      (NoticeKind.suspended, 1),
      (NoticeKind.before, 1),
      (NoticeKind.season, 2),
      (NoticeKind.hand, 2),
    ]) {
      await pump(tester, notice(kind));
      expect(find.byType(Text), findsNWidgets(lines), reason: kind.name);
    }
  });

  // 9회차 4차 점검 R4B-16
  testWidgets('계절 운행의 달 이름은 번역 파일의 것이고, 해를 모르는 개업 전·날짜 없는 이관 안내는 빈 자리를 남기지 않는다', (tester) async {
    NoticeLine notice(NoticeKind kind, {String? year, String? on}) => NoticeLine(
          kind: kind,
          top: const BracketAnchor(seq: 1),
          bottom: const BracketAnchor(seq: 2),
          year: year,
          lineId: kind == NoticeKind.hand ? 'a' : null,
          on: on,
        );
    for (final (locale, season) in [(AppLocale.ko, '보통 4월~11월 운행 · 해당일 운휴'), (AppLocale.en, 'Usually runs Apr–Nov · No service on this date'), (AppLocale.ja, '例年4月～11月運行・この日は運休')]) {
      await pump(tester, notice(NoticeKind.season, year: '4-11'), locale: locale);
      expect(find.text(noWidow(season)), findsOneWidget, reason: locale.languageCode);
      final t = locale.buildSync().session;
      await pump(tester, notice(NoticeKind.before, year: '?'), locale: locale);
      expect(find.text(noWidow(t.spokenNotOpen)), findsOneWidget, reason: locale.languageCode);
      expect(find.textContaining('?'), findsNothing, reason: '「?년 개업」으로 적지 않는다 (${locale.languageCode})');
      await pump(tester, notice(NoticeKind.before, year: '2031'), locale: locale);
      expect(find.text(noWidow(t.openedSection(year: '2031'))), findsOneWidget);
    }
    LocaleSettings.setLocaleSync(AppLocale.ko);
    await pump(tester, notice(NoticeKind.hand));
    expect(find.text(noWidow('한신 고베 고속선')), findsOneWidget, reason: '날짜 자리가 빈 「부터 ○○선」이 아니다');
  });
}
