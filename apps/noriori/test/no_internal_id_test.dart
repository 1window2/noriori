import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/shown_name.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart' show RideSummary;

/// 내부 ID는 화면에 나오지 않는다 (DESIGN §9.1.0). 이름이 없을 때의 글은 lib/app/shown_name.dart만 정한다.
///
/// 앱과 저장소의 코드에서 ID가 글이 되는 꼴을 찾는다. 화면을 그려 보는 쪽은 flows_test·line_detail_test가 ID 꼴의 글을 찾는다.
/// 이름표에서 꺼내기: [nameIn], 이름 하나: [nameOr], 기록에 저장된 이름표: [savedName].
void main() {
  test('이름이 없을 때 ID를 대신 쓰거나 ID를 글에 넣는 코드가 없다', () {
    final found = <String>[];
    var files = 0;
    for (final root in const ['lib', '../../packages/noriori_store/lib']) {
      for (final file in _dartFiles(root)) {
        files++;
        final name = file.uri.pathSegments.last;
        final code = _bare(file.readAsStringSync());
        final leaks = _leaks(code, ui: file.path.contains('/ui/') || file.path.contains('/widgets/'));
        var allowed = _notText[name] ?? 0;
        for (final leak in leaks) {
          if (allowed > 0) {
            allowed--;
            continue;
          }
          found.add('${file.path}:${'\n'.allMatches(code.substring(0, leak.at)).length + 1} ${leak.text}');
        }
        if (allowed > 0) found.add('$name: 허용 목록이 실제보다 $allowed 많다');
      }
    }
    expect(files, greaterThan(100), reason: '찾는 자리가 낡았다');
    expect(found, isEmpty, reason: '이름은 nameIn·nameOr·savedName으로 낸다. 글이 아니면 _notText에 센다');
  });

  test('가리는 법', () {
    List<String> of(String code, {bool ui = true}) => [for (final leak in _leaks(_bare(code), ui: ui)) leak.kind.name];
    expect(of('Text(book.lines[lineId] ?? lineId)'), ['fallback']);
    expect(of('final a = names[leg.from] ?? leg.from!;'), ['fallback']);
    expect(of("final a = lines[link.otherLineId] ?? link.otherLineId ?? '';"), ['fallback']);
    expect(of('id: names.firstOrNull ?? id,', ui: false), ['fallback']);
    expect(of('id: names\n    .firstOrNull ??\n    id,', ui: false), ['fallback']);
    expect(of('title: stationName ?? station,'), ['fallback']);
    expect(of('Text(ride.lineId)'), ['shown']);
    expect(of('Text(stop.node, style: a)'), ['shown']);
    expect(of('f(name: leg.lineId.value, b: 1)'), ['shown']);
    expect(of(r"Text('$lineId · ${leg.from.node}')"), ['shown', 'shown']);
    // 역 묶음과 열쇠·주소는 글이 아니다
    expect(of('nodeGroups[node] ?? node'), isEmpty);
    expect(of(r"key: ValueKey('row-$lineId')"), isEmpty);
    expect(of(r"context.push('/line/$lineId')"), isEmpty);
    expect(of('tone(ride.toLineId ?? ride.lineId)'), isEmpty);
    expect(of('// names[id] ?? id'), isEmpty);
    expect(of("nameIn(book.lines, lineId)"), isEmpty);
    expect(of("names[id] ?? ''"), isEmpty);
    expect(of('names: names ?? this.names,'), isEmpty);
  });

  group('이름이 없을 때의 글', () {
    tearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));

    test('앱 언어의 「이름 없음」이고 ID는 로그에 한 번 남는다', () {
      final log = <String?>[];
      final print = debugPrint;
      debugPrint = (message, {wrapWidth}) => log.add(message);
      addTearDown(() => debugPrint = print);
      for (final (locale, text) in const [(AppLocale.ko, '이름 없음'), (AppLocale.en, 'No name'), (AppLocale.ja, '名称なし')]) {
        LocaleSettings.setLocaleSync(locale);
        expect(nameIn(const {'l_a': 'A'}, 'l_missing_once'), text);
        expect(nameOr(null, 'l_missing_once'), text);
        expect(savedName('n_old', 'n_old'), text);
      }
      expect(log, ['이름 없음: l_missing_once', '이름 없음: n_old']);
    });

    test('이름이 있으면 그것, 읽기 전의 빈 표와 없는 대상은 빈 글', () {
      expect(nameIn(const {'l_a': 'A'}, 'l_a'), 'A');
      expect(nameIn(const {}, 'l_a'), '');
      expect(nameIn(const {'l_a': 'A'}, null), '');
      expect(savedName('도쿄', 'n_tokyo'), '도쿄');
    });

    test('이름을 모를 때 저장한 이름표는 언어를 바꾸면 그 언어의 글이다', () {
      LocaleSettings.setLocaleSync(AppLocale.en);
      expect(savedName('이름 없음', 'n_a'), 'No name');
      expect(savedName('名称なし', 'n_a'), 'No name');
    });

    test('ID가 이름표로 저장된 옛 기록도 이름 없음이다', () {
      const ride = RideSummary(
        rideId: RideId('r1'),
        status: ResolveStatus.ok,
        lineLabel: 'l_a',
        fromLabel: 'n_a',
        toLabel: '도쿄',
        lineId: 'l_a',
        fromNode: 'n_a',
        toNode: 'n_tokyo',
      );
      final shown = shownRide(ride);
      expect((shown.lineLabel, shown.fromLabel, shown.toLabel), ('이름 없음', '이름 없음', '도쿄'));
      const named = RideSummary(
        rideId: RideId('r1'),
        status: ResolveStatus.ok,
        lineLabel: '도카이도 본선',
        fromLabel: '도쿄',
        toLabel: '요코하마',
        lineId: 'l_a',
        fromNode: 'n_a',
        toNode: 'n_b',
      );
      expect(identical(shownRide(named), named), isTrue);
    });
  });
}

/// 걸리지만 화면의 글이 아닌 자리가 있는 파일과 그 수. 지도 층의 ID를 잇거나, 열 역·기호의 주인·띠의 노드를 고르거나, 떠 둔 화면 상태의 이름이다.
const _notText = {
  'map_home_screen.dart': 5,
  'spotlight_painter.dart': 1,
  'router.dart': 1,
  'station_lines.dart': 1,
  'station_detail_controller.dart': 1,
  'train_session_screen.dart': 1,
  'service_session_screen.dart': 1,
  'station_screen.dart': 1,
};

enum _Kind { fallback, shown }

typedef _Leak = ({_Kind kind, int at, String text});

/// ID로 읽는 식의 끝 이름.
const _id = r'(?:\w*(?:Id|Node)|id|node)';

final _chain = RegExp(r'^\s*((?:\w+[!?]?\.)*(\w+)!?)');

/// `??` 오른쪽에 오는 ID의 끝 이름. ID를 담은 변수의 이름까지 본다.
final _ownId = RegExp('^(?:$_id|key|station|operator|saved|solo|service|route|line)\$');

/// `??` 왼쪽이 ID인 식의 끝.
final _leftId = RegExp('(?:^|[^\\w])(?:$_id|key|mainRoute)(?:\\.value)?[!?]?\$');

/// `Text(x.lineId…)`, `name: x.lineId`처럼 ID를 글 자리에 그대로 주는 꼴.
final _given = RegExp(r'(?:\b(?:Text|NoWidowText|NoticeText|MarqueeText|TextSpan)\(\s*(?:text:\s*)?|\b(?:name|title|label|text|subtitle|tooltip|semanticsLabel|hint)\s*:\s*)'
    '((?:\\w+[!?]?\\.)*$_id(?:\\.value)?)!?\\s*[,)]');

/// 글 안의 `$lineId`, `${leg.lineId.value}`.
final _inText = RegExp('\\\$(?:($_id)\\b(?!\\s*[.(\\[])|\\{((?:\\w+[!?]?\\.)*$_id(?:\\.value)?)!?\\})');

List<_Leak> _leaks(String code, {required bool ui}) {
  final out = <_Leak>[];
  for (final match in RegExp(r'\?\?(?!=)').allMatches(code)) {
    final right = _chain.firstMatch(code.substring(match.end));
    if (right == null) continue;
    final value = right[1]!;
    if (code.startsWith('(', match.end + right.end) || code.startsWith('[', match.end + right.end)) continue;
    final left = code.substring(0, match.start).trimRight();
    final own = _ownId.hasMatch(right[2]!) || (right[2] == 'value' && RegExp(r'(?:Id|[nN]ode)\.value!?$').hasMatch(value));
    // 이름표[X] ?? X: 끝 이름이 무엇이든 열쇠를 그대로 내는 것이다
    final bracket = left.endsWith(']') ? _bracket(left) : null;
    final same = bracket != null && bracket.key.replaceAll('!', '') == value.replaceAll('!', '');
    if (bracket != null && RegExp(r'[gG]roups$').hasMatch(bracket.of)) continue;
    if (!own && !same) continue;
    // 왼쪽도 ID면 글이 아니라 ID를 고르는 것이다
    if (bracket == null && _leftId.hasMatch(left)) continue;
    out.add((kind: _Kind.fallback, at: match.start, text: '${_tail(left)} ?? $value'));
  }
  if (ui) {
    for (final match in _given.allMatches(code)) {
      out.add((kind: _Kind.shown, at: match.start, text: match[0]!));
    }
    for (final match in _inText.allMatches(code)) {
      final line = code.substring(code.lastIndexOf('\n', match.start) + 1, match.start);
      if (RegExp(r"""Key\(|\bkey:|push\(|\bgo\(|'/|=> '""").hasMatch(line)) continue;
      out.add((kind: _Kind.shown, at: match.start, text: match[0]!));
    }
  }
  return out;
}

/// `받는 식[열쇠]`로 끝나는 글의 받는 식과 열쇠.
({String of, String key})? _bracket(String left) {
  var depth = 0;
  for (var i = left.length - 1; i >= 0; i--) {
    if (left[i] == ']') depth++;
    if (left[i] == '[' && --depth == 0) return (of: left.substring(0, i), key: left.substring(i + 1, left.length - 1));
  }
  return null;
}

String _tail(String left) => left.length > 40 ? left.substring(left.length - 40).split('\n').last : left.split('\n').last;

/// 주석을 지운 코드. 자리는 그대로다.
String _bare(String code) => code.replaceAllMapped(RegExp(r'(^|\s)//[^\n]*'), (m) => m[1]! + ' ' * (m[0]!.length - m[1]!.length));

Iterable<File> _dartFiles(String root) => Directory(root)
    .listSync(recursive: true)
    .whereType<File>()
    .where((file) => file.path.endsWith('.dart') && !file.path.endsWith('.g.dart') && !file.uri.pathSegments.last.startsWith('._'));
