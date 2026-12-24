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
  test('이음표·줄 안 바뀌는 빈칸을 빼면 영어·한국어·일본어 모두 원래 글이다', () {
    for (final text in [
      'Nagoya City Tram Atsuta Line (Atsuta-ekimae)', '2 stops', '+3 stops', 'Shin-Hamamatsu (old)', '12.3 km', '1-chome', '0% → 40%',
      '도쿄메트로 치요다선', '신하마마츠(구) 3역', '~1965 폐지 · 아이카와~카타야마즈모토마치 지도에 없음', 'たばたしんごうじょう', '東京メトロ有楽町線', '+3駅']) {
      expect(_plain(noWidow(text)), text);
    }
    // 금칙은 그대로 들어 있다
    expect(noWidow('たばたしんごうじょう'), contains('じ⁠ょ'));
  });

  test('영어도 마지막 짧은 낱말이 홀로 남지 않고, 긴 덩어리는 만들지 않는다', () {
    expect(noWidow('Opened 1968 on the Keikyu Main Line'), endsWith('Main\u00A0Line'));
    expect(noWidow('Tap a station to pick'), endsWith('to\u00A0pick'));
    // 마지막 낱말이 길거나 두 낱말이 길면 묶지 않는다(좁은 칸에서 낱말 가운데가 끊기지 않게)
    expect(noWidow('Suspended 2011~'), 'Suspended 2011~');
    expect(noWidow('Nagoya City Tram Atsuta Line (Atsuta-ekimae)'), 'Nagoya City Tram Atsuta Line (Atsuta-ekimae)');
    expect(noWidow('Shinkansen'), 'Shinkansen');
    // 문단마다 따로 묶는다
    expect(noWidow('Pick a stop\nthen save it'), 'Pick a\u00A0stop\nthen save\u00A0it');
  });

  test('영어 수와 단위·丁目·퍼센트 화살표는 줄이 갈리지 않는다', () {
    expect(noWidow('Shinagawa to Yokohama 22.0 km total'), contains('22.0\u00A0km'));
    expect(noWidow('Pick 3 stops more on this line'), contains('3\u00A0stops'));
    expect(noWidow('1 stop left on this long line'), contains('1\u00A0stop'));
    // 영어 날짜는 「Dec / 18, 2026」로 갈리지 않는다. 보통 글의 달 이름은 그대로다
    expect(noWidow('Ridden Dec 18, 2026 on the Chuo Line'), contains('Dec\u00A018,\u00A02026'));
    expect(noWidow('Since May 2026 on this line only'), contains('May\u00A02026'));
    expect(noWidow('You May ride 3 trains on this line'), contains('You May ride'));
    // 한국어 안내 글의 거리도 묶는다
    expect(keepKoreanWords('남은 3 km 확인'), contains('3\u2060\u00A0\u2060k\u2060m'));
    expect(noWidow('Ginza 4-chome crossing station'), contains('4-\u2060chome'));
    expect(noWidow('Ginza 4- chome crossing station'), contains('4-\u2060chome'));
    expect(noWidow('Progress 0% → 40% after this ride'), contains('0%\u00A0→\u00A040%'));
    expect(noWidow('0%→40% 진행'), contains('0%\u2060→\u206040%'));
    // 단위 앞이 수가 아니면 그대로다
    expect(noWidow('Look at the km column today'), startsWith('Look at the km'));
  });

  test('가운뎃점 「·」도 줄머리에 오지 않는다', () {
    expect(noWidow('東海道線·山手線'), contains('\u2060·'));
    expect(kinsoku('A·B'), 'A\u2060·B');
    expect(kinsoku('A・B'), 'A\u2060・B');
  });

  testWidgets('영어 글은 좁은 폭에서도 마지막 줄이 한 낱말만 남지 않는다', (tester) async {
    const samples = ['Recorded as part of the Keikyu Main Line', 'Tap a closed station to see why it is out', 'Suspended section of the line'];
    var rawWidows = 0;
    for (final text in samples) {
      final shown = noWidow(text);
      // 시험 글꼴은 글자마다 글자 크기(14) 폭이다. 묶인 끝 덩어리(최대 14자)보다 넓은 폭부터 한 줄에 다 드는 폭까지
      for (var width = 14.0 * 15; width <= text.length * 14.0 + 14; width++) {
        final lines = _lines(shown, width, const Locale('en'));
        expect(lines.join(), text, reason: '$text @ $width');
        if (lines.length > 1) expect(lines.last.trim().split(' ').length, greaterThanOrEqualTo(2), reason: '$text @ $width: ${lines.join(' / ')}');
        final raw = _lines(text, width, const Locale('en'));
        if (raw.length > 1 && raw.last.trim().split(' ').length < 2) rawWidows++;
      }
    }
    expect(rawWidows, greaterThan(0));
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

  testWidgets('이름 뒤 괄호는 영어만 띄우고 일본어는 전각이다 (F8, C5)', (tester) async {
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
    expect(shown, {'en': 'Atsuta Line (Atsuta-ekimae)', 'ko': 'Atsuta Line(Atsuta-ekimae)', 'ja': 'Atsuta Line（Atsuta-ekimae）'});
  });
}
