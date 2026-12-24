import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/widgets/text_rules.dart';
import 'package:noriori/features/record/controller/record_session_controller.dart' show RideTicketData;
import 'package:noriori/features/record/ui/ride_ticket.dart';
import 'package:noriori/i18n/strings.g.dart';

// 글머리 전각 여는 괄호는 반각 폭(halt)으로 그려 다른 역 이름과 왼쪽 끝을 맞춘다 (13회차 鹿島サッカースタジアム 「（臨）」).
// 판·DB의 글은 그대로이고 그리는 폭만 바뀐다

const _halt = FontFeature('halt', 1);

/// 글 조각을 잎 조각(글, 겹친 글꼴 기능)으로 편다
List<(String, List<FontFeature>)> _leaves(InlineSpan span, [List<FontFeature> inherited = const []]) {
  final out = <(String, List<FontFeature>)>[];
  void walk(InlineSpan s, List<FontFeature> features) {
    if (s is! TextSpan) return;
    final own = s.style?.fontFeatures ?? features;
    if (s.text != null && s.text!.isNotEmpty) out.add((s.text!, own));
    for (final child in s.children ?? const <InlineSpan>[]) {
      walk(child, own);
    }
  }

  walk(span, inherited);
  return out;
}

void _first(List<(String, List<FontFeature>)> leaves, String text, {String? reason}) {
  expect(leaves.first.$1, text, reason: reason);
  expect(leaves.first.$2, [_halt], reason: reason);
}

/// 화면의 글 가운데 [text]를 담은 글 조각 (줄바꿈 이음표 U+2060은 빼고 본다)
InlineSpan _rich(WidgetTester tester, String text) =>
    tester.widgetList<RichText>(find.byType(RichText)).map((w) => w.text).firstWhere((span) => span.toPlainText().replaceAll('\u2060', '').contains(text));

void main() {
  group('japaneseTextSpan', () {
    test('글머리 전각 여는 괄호만 halt로 그리고 나머지 글은 그대로다', () {
      final span = japaneseTextSpan('（臨）鹿島サッカースタジアム', style: const TextStyle(fontSize: 16), locale: const Locale('ja'));
      expect(span.toPlainText(), '（臨）鹿島サッカースタジアム', reason: '글자는 바뀌지 않는다');
      expect(span.locale, const Locale('ja'));
      expect(span.style?.fontSize, 16);
      final leaves = _leaves(span);
      _first(leaves, '（');
      expect(leaves.skip(1).map((l) => l.$1).join(), '臨）鹿島サッカースタジアム');
      expect(leaves.skip(1).every((l) => !l.$2.contains(_halt)), isTrue, reason: '뒤 글자(닫는 괄호 포함)는 보통 폭');
    });

    test('여는 괄호·따옴표 모두, 맨 앞 줄바꿈 바로 뒤도 같다', () {
      for (final open in '（「『【〔〈《［｛“‘〘〖'.split('')) {
        _first(_leaves(japaneseTextSpan('${open}x')), open, reason: open);
      }
      final leaves = _leaves(japaneseTextSpan('\n（臨）田井ノ浜'));
      expect(leaves.map((l) => l.$1).toList(), ['\n', '（', '臨）田井ノ浜']);
      expect(leaves[1].$2, [_halt]);
    });

    test('괄호로 시작하지 않는 이름·이름 뒤에 붙는 글·빈 글은 그대로다', () {
      for (final text in ['鹿島神宮', '가시마 사커 스타디움', 'Kashima Soccer Stadium', '  （臨）鹿島サッカースタジアム', '鹿島（臨）', '', '(臨)']) {
        final span = japaneseTextSpan(text, style: const TextStyle(fontSize: 12));
        expect(span.children, isNull, reason: text);
        expect(span.text, text);
        expect(span.style?.fontFeatures, isNull, reason: text);
      }
    });

    test('바탕 글꼴 기능은 남기고 halt를 더한다', () {
      final span = japaneseTextSpan('「x」', style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]));
      expect(_leaves(span).first.$2, [const FontFeature.tabularFigures(), _halt]);
    });
  });

  testWidgets('NoWidowText(japanese)는 글머리 괄호만 halt이고 읽기 글은 그대로다', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: Column(children: [
          NoWidowText('（臨）鹿島サッカースタジアム', japanese: true),
          NoWidowText('鹿島神宮', japanese: true),
        ]),
      ),
    ));
    final bracket = _leaves(_rich(tester, 'サッカー'));
    _first(bracket, '（');
    expect(_leaves(_rich(tester, '鹿島神宮')).every((l) => l.$2.isEmpty), isTrue);
    expect(find.bySemanticsLabel(RegExp('^（臨）鹿島サッカースタジアム\$')), findsOneWidget);
  });

  testWidgets('승차권의 「출발역 → 도착역」도 글머리 괄호를 halt로 그린다', (tester) async {
    for (final (from, halted) in [('（臨）鹿島サッカースタジアム', true), ('鹿島神宮', false)]) {
      await tester.pumpWidget(TranslationProvider(
        child: MaterialApp(
          theme: appTheme(Brightness.light),
          home: Scaffold(
            body: RideTicket(
              data: RideTicketData(lineName: '鹿島線', fromName: from, toName: '香取', meters: 14200, dateInput: '2026-11-03'),
              onUndo: () {},
            ),
          ),
        ),
      ));
      final leaves = _leaves(_rich(tester, '→ 香取'));
      expect(spoken(leaves.map((l) => l.$1).join()), '$from → 香取');
      expect(leaves.first.$2.contains(_halt), halted, reason: from);
      expect(leaves.skip(1).any((l) => l.$2.contains(_halt)), isFalse, reason: '$from: 글머리 한 글자만');
    }
  });
}
