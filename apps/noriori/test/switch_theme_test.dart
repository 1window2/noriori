import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/theme/tokens.dart';

/// 꺼진 스위치는 어느 바탕에서나 보여야 한다 (WCAG 1.4.11: 글자가 아닌 부품의 대비 3:1).
double _contrast(Color a, Color b) {
  final (x, y) = (a.computeLuminance() + 0.05, b.computeLuminance() + 0.05);
  return x > y ? x / y : y / x;
}

void main() {
  for (final (brightness, tokens) in [(Brightness.light, AppTokens.light), (Brightness.dark, AppTokens.dark)]) {
    test('${brightness.name}: 꺼진 스위치의 테와 손잡이가 바탕과 3:1 이상 갈린다', () {
      final theme = appTheme(brightness).switchTheme;
      final outline = theme.trackOutlineColor!.resolve({})!;
      final thumb = theme.thumbColor!.resolve({})!;
      for (final ground in [tokens.surface, tokens.paper]) {
        expect(_contrast(outline, ground), greaterThanOrEqualTo(3));
      }
      // 손잡이는 트랙(기본값 surfaceContainerHighest) 위에 놓인다
      expect(_contrast(thumb, appTheme(brightness).colorScheme.surfaceContainerHighest), greaterThanOrEqualTo(3));
      // 켜짐과 막힘은 기본 규칙 그대로다. 막힌 스위치가 꺼진 스위치처럼 또렷해지지 않는다
      for (final states in [{WidgetState.selected}, {WidgetState.disabled}, {WidgetState.selected, WidgetState.disabled}]) {
        expect(theme.thumbColor!.resolve(states), isNull);
        expect(theme.trackOutlineColor!.resolve(states), isNull);
      }
    });
  }
}
