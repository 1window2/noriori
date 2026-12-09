import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/widgets/text_rules.dart';

final _letter = RegExp(r'[\p{L}\p{N}]', unicode: true);
String _plain(String text) => text.replaceAll('⁠', '').replaceAll(' ', ' ');

/// [text]를 [width] 폭에 그렸을 때의 줄들(이음표·줄 안 바뀌는 빈칸은 원래 글로 되돌린 것)
List<String> _lines(String text, double width, Locale locale) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: const TextStyle(fontSize: 14)),
    textDirection: TextDirection.ltr,
    locale: locale,
  )..layout(maxWidth: width);
  final out = <String>[];
  var at = 0;
  while (at < text.length) {
    final line = painter.getLineBoundary(TextPosition(offset: at));
    if (line.end <= at) break;
    out.add(_plain(text.substring(at, line.end)));
    at = line.end;
  }
  painter.dispose();
  return out;
}

/// 마지막 줄 한 글자 막기 (10회차 화면 순회 F4 2026-12-07)
void main() {
  test('영어는 그대로이고, 한국어·일본어도 이음표를 빼면 원래 글이다', () {
    for (final text in ['Nagoya City Tram Atsuta Line (Atsuta-ekimae)', '2 stops', '+3 stops', 'Shin-Hamamatsu (old)']) {
      expect(noWidow(text), text);
    }
    for (final text in ['도쿄메트로 치요다선', '신하마마츠(구) 3역', '~1965 폐지 · 아이카와~카타야마즈모토마치 지도에 없음', 'たばたしんごうじょう', '東京メトロ有楽町線', '+3駅']) {
      expect(_plain(noWidow(text)), text);
    }
    // 금칙은 그대로 들어 있다
    expect(noWidow('たばたしんごうじょう'), contains('じ⁠ょ'));
  });

  test('수와 단위는 붙는다', () {
    expect(noWidow('진야마치 2역 남음'), contains('2⁠역'));
    expect(noWidow('+3駅'), '+3⁠駅');
    expect(noWidow('1968년 개업'), contains('1968⁠년'));
  });

  for (final (locale, samples) in [
    (const Locale('ko'), ['도쿄메트로 치요다선', 'JR 도자이선(오사카텐만구)', '신하마마츠(구) 3역', '나고야 시영 지하철 메이죠선', '~1965 폐지 · 아이카와~카타야마즈모토마치 지도에 없음', '요코하마 시영 지하철 3호선']),
    (const Locale('ja'), ['東京メトロ副都心線・山手線・東京メトロ有楽町線', '豊橋鉄道東田本線（駅前）', '大阪市電曽根崎天満橋筋線 空心町一丁目', '新浜松（旧） 3駅', 'たばたしんごうじょう']),
  ]) {
    testWidgets('좁은 폭에서도 마지막 줄은 두 글자 이상이고 수와 단위가 갈리지 않는다 (${locale.languageCode})', (tester) async {
      var rawWidows = 0;
      for (final text in samples) {
        final shown = noWidow(text);
        // 글자 다섯 개 폭(묶인 끝 덩어리보다 넓은 폭)부터 한 줄에 다 드는 폭까지 1씩 넓힌다
        for (var width = 70.0; width <= text.length * 14 + 14; width++) {
          final lines = _lines(shown, width, locale);
          expect(lines.join(), text, reason: '$text @ $width');
          if (lines.length > 1) {
            expect(_letter.allMatches(lines.last).length, greaterThanOrEqualTo(2), reason: '$text @ $width: ${lines.join(' / ')}');
          }
          for (var i = 0; i + 1 < lines.length; i++) {
            final end = lines[i].trimRight(), next = lines[i + 1];
            expect(RegExp(r'\d$').hasMatch(end) && RegExp(r'^[역駅]').hasMatch(next), isFalse, reason: '$text @ $width: ${lines.join(' / ')}');
          }
          final raw = _lines(text, width, locale);
          if (raw.length > 1 && _letter.allMatches(raw.last).length < 2) rawWidows++;
        }
      }
      // 묶지 않은 글은 같은 폭들에서 한 글자 줄이 생긴다(시험이 실제로 그 경우를 지난다)
      expect(rawWidows, greaterThan(0));
    });
  }

  testWidgets('이름 뒤 괄호는 영어만 띄운다 (F8)', (tester) async {
    final shown = <String, String>{};
    for (final locale in const [Locale('en'), Locale('ko'), Locale('ja')]) {
      await tester.pumpWidget(Localizations(
        locale: locale,
        delegates: const [DefaultWidgetsLocalizations.delegate],
        child: Builder(builder: (context) {
          shown[locale.languageCode] = 'Atsuta Line${parenthesized(context, 'Atsuta-ekimae')}${parenthesized(context, '')}';
          return const SizedBox();
        }),
      ));
    }
    expect(shown, {'en': 'Atsuta Line (Atsuta-ekimae)', 'ko': 'Atsuta Line(Atsuta-ekimae)', 'ja': 'Atsuta Line(Atsuta-ekimae)'});
  });
}
