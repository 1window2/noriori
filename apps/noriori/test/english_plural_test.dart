import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/i18n/strings.g.dart';

/// 영어 문구의 수는 복수형으로 쓴다. 「line(s)」처럼 묶어 쓰지 않는다.
void main() {
  test('영어 문구에 (s)가 없다', () {
    final text = File('lib/i18n/en.i18n.json').readAsStringSync();
    expect(RegExp(r'\((s|es)\)').allMatches(text), isEmpty);
  });

  test('하나와 여럿의 꼴이 다르다', () {
    final t = AppLocale.en.buildSync();
    expect([for (final n in [1, 2]) t.record.journeyVia(n: n)], ['via 1 line', 'via 2 lines']);
    expect([for (final n in [1, 2]) t.split.hiddenSkipped(n: n)], ['1 junction excluded', '2 junctions excluded']);
    expect(t.journey.memoLoss(n: 1), startsWith('1 ride with'));
    expect(t.journey.memoLoss(n: 2), startsWith('2 rides with'));
  });
}
