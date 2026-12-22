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
}
