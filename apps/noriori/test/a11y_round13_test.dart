import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/widgets/tap_semantics.dart';
import 'package:noriori/app/widgets/text_rules.dart';
import 'package:noriori/features/record/controller/browse_controller.dart';
import 'package:noriori/features/record/ui/line_tile.dart';
import 'package:noriori/features/record/ui/progress_tile.dart';
import 'package:noriori/features/record/ui/session_lines.dart' show spokenBranchLabel;
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';

/// 13회차 접근성 정비: 진행률 줄, 끝 이름 없는 분기 줄, 읽기 글의 이음표.
void main() {
  test('spoken()은 폭 없는 이음표를 빼고 줄 안 바뀌는 빈칸을 보통 빈칸으로 바꾼다', () {
    expect(spoken(keepTogether('신주쿠 역')), '신주쿠 역');
    expect(spoken(noWidow('0% → 40%')), '0% → 40%');
    expect(spoken('a\u2060b\u00A0c'), 'ab c');
    expect(spoken('12.3\u00A0km'), '12.3 km');
  });

  testWidgets('TapSemantics는 읽기 글의 이음표를 한 곳에서 거른다', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        home: TapSemantics(
          label: keepTogether('도쿄 역'),
          hint: '12.3\u00A0km',
          onTap: () {},
          child: const SizedBox(width: 100, height: 48),
        ),
      ),
    );
    final data = tester.getSemantics(find.bySemanticsLabel('도쿄 역')).getSemanticsData();
    expect(data.label, '도쿄 역');
    expect(data.hint, '12.3 km');
    handle.dispose();
  });

  group('끝 이름이 없는 분기 줄', () {
    for (final locale in AppLocale.values) {
      test('${locale.languageCode}: 빈 이름을 끼우지 않는다', () {
        final t = locale.buildSync();
        final none = spokenBranchLabel(t, '大蔵線', null);
        final empty = spokenBranchLabel(t, '大蔵線', '');
        expect(none, empty);
        expect(none, t.session.spokenBranchNoEnd(line: '大蔵線'));
        expect(none, isNot(contains('  ')));
        expect(none, isNot(endsWith(' ')));
        expect(none, isNot(contains('branch to')));
        expect(spokenBranchLabel(t, '大蔵線', '城野'), t.session.spokenBranch(line: '大蔵線', next: '城野'));
      });
    }
  });

  group('진행률 줄', () {
    Future<void> pump(WidgetTester tester, Score score, {required AppLocale locale, VoidCallback? onTap}) async {
      LocaleSettings.setLocaleSync(locale);
      await tester.pumpWidget(
        TranslationProvider(
          child: MaterialApp(
            theme: appTheme(Brightness.light),
            home: Scaffold(body: ProgressTile(title: '시험선', score: score, onTap: onTap ?? () {})),
          ),
        ),
      );
    }

    const started = Score(numMeters: 12300, denMeters: 45600, numUnits: 1, denUnits: 3);
    const fresh = Score(numMeters: 0, denMeters: 45600, numUnits: 0, denUnits: 3);

    tearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));

    testWidgets('한 버튼으로 읽고 빗금 대신 말로 푼다', (tester) async {
      final handle = tester.ensureSemantics();
      var taps = 0;
      await pump(tester, started, locale: AppLocale.ko, onTap: () => taps++);
      const label = '시험선, 전체 45.6 km 중 12.3 km, 26.9%';
      final node = tester.getSemantics(find.bySemanticsLabel(label));
      final data = node.getSemanticsData();
      expect(data.flagsCollection.isButton, isTrue);
      expect(data.hasAction(SemanticsAction.tap), isTrue);
      expect(data.label, isNot(contains('/')));
      tester.semantics.tap(find.semantics.byLabel(label));
      expect(taps, 1);
      handle.dispose();
    });

    testWidgets('안 탄 노선은 전체 길이만 읽는다', (tester) async {
      final handle = tester.ensureSemantics();
      await pump(tester, fresh, locale: AppLocale.ko);
      expect(find.bySemanticsLabel('시험선, 전체 45.6 km, 0%'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('영어·일본어도 빗금 없이 읽는다', (tester) async {
      final handle = tester.ensureSemantics();
      await pump(tester, started, locale: AppLocale.en);
      expect(find.bySemanticsLabel('시험선, 12.3 of 45.6 km, 26.9%'), findsOneWidget);
      await pump(tester, started, locale: AppLocale.ja);
      expect(find.bySemanticsLabel('시험선, 全45.6 km中12.3 km, 26.9%'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('노선 줄도 한 버튼이고 빗금 대신 말로 풀며 두 끝 역까지 읽는다', (tester) async {
      final handle = tester.ensureSemantics();
      LocaleSettings.setLocaleSync(AppLocale.ko);
      var taps = 0;
      await tester.pumpWidget(ProviderScope(
        overrides: [unmappedLinesProvider.overrideWith((ref) async => const {'l'})],
        child: TranslationProvider(
          child: MaterialApp(
            theme: appTheme(Brightness.light),
            home: Scaffold(
              body: LineTile(
                row: const LineRow(
                  line: BrowseLine(lineId: 'l', score: started),
                  strip: LineStrip(totalMeters: 45600, segments: []),
                  startName: '가역',
                  endName: '나역',
                ),
                title: '시험선',
                onTap: () => taps++,
              ),
            ),
          ),
        ),
      ));
      await tester.pump();
      const label = '시험선, 전체 45.6 km 중 12.3 km, 26.9%, 지도에 없음, 가역, 나역';
      expect(tester.getSemantics(find.bySemanticsLabel(label)).getSemanticsData().flagsCollection.isButton, isTrue);
      tester.semantics.tap(find.semantics.byLabel(label));
      expect(taps, 1);
      handle.dispose();
    });
  });
}
