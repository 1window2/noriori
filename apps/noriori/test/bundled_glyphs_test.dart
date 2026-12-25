import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

// 앱이 그리는 글자는 앱 글꼴(Pretendard 세 굵기)에 있어야 한다. 없는 기호는 기기 글꼴로 넘어가 기기마다 다르게 나오거나 깨진다(「⇢」).
// 번역 글(i18n)과 코드의 글자열을 모두 훑는다. 가나·한자와 전각 부호는 일부러 기기 글꼴로 그리므로 문자 갈래로 뺀다.

/// 글꼴의 cmap에 있는 글자.
Set<int> _cmapOf(File file) {
  final data = ByteData.sublistView(file.readAsBytesSync());
  int? cmap;
  for (var i = 0; i < data.getUint16(4); i++) {
    final at = 12 + 16 * i;
    if (String.fromCharCodes([for (var k = 0; k < 4; k++) data.getUint8(at + k)]) == 'cmap') cmap = data.getUint32(at + 8);
  }
  final out = <int>{};
  for (var i = 0; i < data.getUint16(cmap! + 2); i++) {
    final at = cmap + data.getUint32(cmap + 4 + 8 * i + 4);
    switch (data.getUint16(at)) {
      case 4:
        final segments = data.getUint16(at + 6) ~/ 2;
        final ends = at + 14;
        final starts = ends + 2 * segments + 2;
        final deltas = starts + 2 * segments;
        final ranges = deltas + 2 * segments;
        for (var s = 0; s < segments; s++) {
          final range = data.getUint16(ranges + 2 * s);
          for (var c = data.getUint16(starts + 2 * s); c <= data.getUint16(ends + 2 * s) && c != 0xFFFF; c++) {
            final raw = range == 0 ? c : data.getUint16(ranges + 2 * s + range + 2 * (c - data.getUint16(starts + 2 * s)));
            if (raw != 0 && (raw + data.getUint16(deltas + 2 * s)) & 0xFFFF != 0) out.add(c);
          }
        }
      case 12:
        for (var g = 0; g < data.getUint32(at + 12); g++) {
          final group = at + 16 + 12 * g;
          for (var c = data.getUint32(group); c <= data.getUint32(group + 4); c++) {
            if (data.getUint32(group + 8) + c - data.getUint32(group) != 0) out.add(c);
          }
        }
    }
  }
  return out;
}

/// 기기 글꼴로 그리는 문자 갈래: 가나·한자와 그 부호(전각 부호 포함). 폭이 없는 제어 글자는 그리지 않는다.
final _system = RegExp(r'[\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Han}\u3000-\u303F\u30FB\u30FC\uFF00-\uFFEF\p{Cc}\p{Cf}]', unicode: true);

/// Dart 글의 글자열(주석과 끼운 식은 빼고, 끼운 식 안의 글자열은 넣는다). 날글자열(`r'…'`)은 정규식이라 뺀다.
List<(int, String)> literalsOf(String source) {
  final out = <(int, String)>[];
  var i = 0;
  // 중괄호가 닫힐 때까지(끼운 식) 또는 끝까지 코드를 읽는다
  void code({required bool inner}) {
    var depth = 0;
    while (i < source.length) {
      if (source.startsWith('//', i)) {
        final end = source.indexOf('\n', i);
        i = end < 0 ? source.length : end;
      } else if (source.startsWith('/*', i)) {
        final end = source.indexOf('*/', i + 2);
        i = end < 0 ? source.length : end + 2;
      } else if (source[i] == "'" || source[i] == '"') {
        final raw = i > 0 && source[i - 1] == 'r' && (i < 2 || !RegExp(r'\w').hasMatch(source[i - 2]));
        final quote = source.startsWith(source[i] * 3, i) ? source[i] * 3 : source[i];
        final start = i;
        i += quote.length;
        final text = StringBuffer();
        while (i < source.length && !source.startsWith(quote, i)) {
          if (!raw && source.startsWith(r'${', i)) {
            i += 2;
            code(inner: true);
          } else if (!raw && source[i] == r'\') {
            final hex = RegExp(r'\\u(?:\{([0-9A-Fa-f]+)\}|([0-9A-Fa-f]{4}))').matchAsPrefix(source, i);
            if (hex != null) {
              text.writeCharCode(int.parse(hex[1] ?? hex[2]!, radix: 16));
              i = hex.end;
            } else {
              i += 2;
            }
          } else {
            text.write(source[i++]);
          }
        }
        i += quote.length;
        if (!raw) out.add(('\n'.allMatches(source.substring(0, start)).length + 1, '$text'));
      } else {
        if (source[i] == '{') depth++;
        if (source[i] == '}' && depth-- == 0 && inner) {
          i++;
          return;
        }
        i++;
      }
    }
  }

  code(inner: false);
  return out;
}

Iterable<String> _texts(Object? json) => switch (json) {
      final Map<String, Object?> map => map.values.expand(_texts),
      final List<Object?> list => list.expand(_texts),
      final String text => [text],
      _ => const [],
    };

void main() {
  final fonts = [for (final weight in const ['Regular', 'Medium', 'Bold']) _cmapOf(File('assets/fonts/Pretendard-$weight.otf'))];
  final every = fonts.reduce((a, b) => a.intersection(b));

  /// [text]에서 글꼴에 없는 글자.
  Set<String> missing(String text) => {
        for (final rune in text.runes)
          if (!every.contains(rune) && !_system.hasMatch(String.fromCharCode(rune)))
            '${String.fromCharCode(rune)} (U+${rune.toRadixString(16).toUpperCase().padLeft(4, '0')})',
      };

  test('글꼴 표와 글자열 읽기가 맞다', () {
    for (final font in fonts) {
      expect(font, containsAll('Aa0가힣→·›±−'.runes));
      expect(font, isNot(contains(0x21E2)));
    }
    expect(missing('산노미야 ⇢ 三宮（旧）\u2060'), {'⇢ (U+21E2)'});
    expect(literalsOf("a('x\${b('y') + {1}}z'); // '주석'\nr'raw' \"q\\u21E2\""), [(1, 'y'), (1, 'xz'), (2, 'q⇢')]);
  });

  test('번역 글의 글자는 모두 앱 글꼴에 있다', () {
    final found = <String>[];
    for (final locale in const ['ko', 'en', 'ja']) {
      for (final text in _texts(jsonDecode(File('lib/i18n/$locale.i18n.json').readAsStringSync()))) {
        if (missing(text) case final none when none.isNotEmpty) found.add('$locale: $none $text');
      }
    }
    expect(found, isEmpty);
  });

  test('코드의 글자열에 있는 글자는 모두 앱 글꼴에 있다', () {
    final found = <String>[];
    for (final root in const ['lib', '../../packages/noriori_core/lib', '../../packages/noriori_store/lib']) {
      for (final file in Directory(root).listSync(recursive: true).whereType<File>()) {
        if (!file.path.endsWith('.dart') || file.path.contains('/i18n/')) continue;
        // 가져오기 파일의 글자 부호를 바꾸는 표라 화면에 나오지 않는다
        if (file.path.endsWith('/importing/cp932_table.dart')) continue;
        for (final (line, text) in literalsOf(file.readAsStringSync())) {
          if (missing(text) case final none when none.isNotEmpty) found.add('${file.path}:$line $none $text');
        }
      }
    }
    expect(found, isEmpty);
  });
}
