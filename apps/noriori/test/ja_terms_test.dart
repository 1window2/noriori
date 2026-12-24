import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 같은 것을 두 말로 부르지 않게 지킨다 (DESIGN §9.1.1). 왼쪽 말을 쓰지 않고 오른쪽 말로 쓴다.
const _unified = {'運行系統': '運転系統'};

void main() {
  test('일본어 앱 문구는 정한 용어 하나만 쓴다', () {
    for (final path in ['lib/i18n/ja.i18n.json', 'lib/i18n/strings_ja.g.dart']) {
      final lines = File(path).readAsLinesSync();
      for (final MapEntry(key: other, value: term) in _unified.entries) {
        expect([for (final (i, line) in lines.indexed) if (line.contains(other)) '$path:${i + 1}'], isEmpty, reason: '「$other」 대신 「$term」');
        expect(lines.any((line) => line.contains(term)), isTrue, reason: '$path에 「$term」이 없음: 시험이 헛돈다');
      }
    }
  });

  test('갈아타는 일은 언어마다 한 말로 쓴다', () {
    // 이 말을 쓰지 않는다 → 이 말을 쓴다
    final unified = {
      'ko': (RegExp('갈아[타탄탈탐탔]'), '환승'),
      'en': (RegExp(r'\bchang\w+ (?:trains?|here)\b|"\$n changes?"|"No change"', caseSensitive: false), 'ransfer'),
      'ja': (RegExp('乗りか|のりか|乗継'), '乗換'),
    };
    for (final MapEntry(key: language, value: (other, term)) in unified.entries) {
      final lines = File('lib/i18n/$language.i18n.json').readAsLinesSync();
      expect([for (final line in lines) if (other.hasMatch(line)) line.trim()], isEmpty, reason: '$language: 「$term」으로 쓴다');
      expect(lines.any((line) => line.contains(term)), isTrue, reason: '$language에 「$term」이 없음: 시험이 헛돈다');
    }
  });

  test('지운 기록을 두는 곳과 확인할 기록은 언어마다 한 말로 쓴다', () {
    final unified = {
      'ko': (RegExp('휴지통'), '삭제한 기록'),
      'en': (RegExp(r'\btrash\b|\brecycle\b|needs review', caseSensitive: false), 'Deleted rides'),
      'ja': (RegExp('ゴミ箱|ごみ箱'), '削除した記録'),
    };
    for (final MapEntry(key: language, value: (other, term)) in unified.entries) {
      final lines = File('lib/i18n/$language.i18n.json').readAsLinesSync();
      expect([for (final line in lines) if (other.hasMatch(line)) line.trim()], isEmpty, reason: '$language: 「$term」으로 쓴다');
      expect(lines.any((line) => line.contains(term)), isTrue, reason: '$language에 「$term」이 없음: 시험이 헛돈다');
    }
    expect(File('lib/i18n/en.i18n.json').readAsStringSync(), contains('Needs check'));
  });
}
