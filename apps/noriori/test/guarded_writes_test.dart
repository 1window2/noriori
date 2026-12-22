import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 누름으로 기록을 쓰는 곳은 모두 실패를 화면에 알린다 (ARCHITECTURE §3.1).
///
/// 화면 코드에서 명령(`…CommandsProvider`)의 메서드를 부르는 자리를 모두 찾아, 실패를 알리는 함수([_guards])의 인자이거나 알림이 있는
/// `try` 안인지 본다. 그 자리를 품은 함수가 그렇게만 불려도 된다. 새 명령은 읽기만 하는 것([_reads])에 적지 않는 한 쓰기로 본다.
const _guards = {
  'guarded', 'guardWrite', 'showUndoSnack', //
  // map_sheets.dart: 같은 역의 거듭 누름을 막으며 guardWrite를 부른다
  '_guardVisit', '_saveVisits',
};

/// 받은 함수를 그 자리에서 기다려 돌리는 함수. 되물은 뒤 다시 저장한다 (session_save_bar.dart).
const _inPlace = {'_answerFor'};

/// 명령 가운데 쓰지 않는 것.
const _reads = {'cutKin', 'ridesOf', 'previewOff'};

/// 기록을 쓰지 않는 명령 묶음(파일 내보내기).
const _notRecords = {'exportCommandsProvider'};

void main() {
  test('화면의 기록 쓰기는 모두 실패를 알린다', () {
    final found = <String>[];
    var writes = 0;
    for (final file in _dartFiles('lib')) {
      final source = file.readAsStringSync();
      final code = _blank(source);
      if (!file.path.contains('/controller/')) {
        // 화면은 저장소에 바로 쓰지 않는다
        for (final match in RegExp(r'\brecords\s*\.\s*(apply|merge|revertTo)\(').allMatches(code)) {
          found.add('${_where(file, code, match.start)} 저장소에 바로 씀');
        }
        for (final match in RegExp(r'(\w+)\s*=\s*ref\.(?:read|watch)\((\w+CommandsProvider)\)\s*;').allMatches(code)) {
          if (match[1] != 'commands' && !_notRecords.contains(match[2])) {
            found.add('${_where(file, code, match.start)} 명령을 담는 변수는 commands로 쓴다');
          }
        }
        for (final write in _writes(code)) {
          writes++;
          if (!_guarded(code, write.start)) found.add('${_where(file, code, write.start)} ${write.name}');
        }
      }
    }
    expect(writes, greaterThan(30), reason: '찾는 꼴이 낡았다');
    expect(found, isEmpty, reason: '실패를 알리지 않는 쓰기');
  });

  test('가리는 법', () {
    bool ok(String code) {
      final blank = _blank(code);
      return _writes(blank).every((write) => _guarded(blank, write.start));
    }

    expect(ok("void a() { commands.delete(id); }"), isFalse);
    expect(ok("void a() { guarded(() async { await commands.delete(id); }, failed: t); }"), isTrue);
    expect(ok("void a() => showUndoSnack(m, message: '(', onUndo: () => commands.undo(change));"), isTrue);
    expect(ok("void a() { SnackBarAction(label: l, onPressed: () => commands.undo(change)); }"), isFalse);
    expect(ok("void a() { guarded(b); } Future<void> b() async { await commands.save(x, y); }"), isTrue);
    expect(ok("void a() { guarded(b); b(); } Future<void> b() async { await commands.save(x, y); }"), isFalse);
    expect(ok("void a() { try { commands.save(x, y); } on Object catch (e) { showNotice(m, t); } }"), isTrue);
    expect(ok("void a() { try { commands.save(x, y); } on Object catch (e) { log(e); } }"), isFalse);
    expect(ok("void a() => guarded(() => b()); Future<void> b() async { button(onPressed: () => commands.undo(change)); }"), isFalse);
    expect(ok("void a() => guarded(() => b()); Future<void> b() async { button(onPressed: () async { commands.undo(change); }); }"), isFalse);
    expect(ok("void a() => guarded(x ? b : c); Future<void> b() async { d(await commands.save(x, y)); }"), isTrue);
    expect(ok("void a() { final k = commands.cutKin(ride); }"), isTrue);
    expect(ok("void a() { ref.read(tripCommandsProvider).rename(id, name); }"), isFalse);
    expect(ok("void a() { ref.read(recordSessionProvider.notifier).save(); }"), isFalse);
  });
}

Iterable<File> _dartFiles(String root) => Directory(root)
    .listSync(recursive: true)
    .whereType<File>()
    .where((file) => file.path.endsWith('.dart') && !file.path.endsWith('.g.dart') && !file.uri.pathSegments.last.startsWith('._'));

String _where(File file, String code, int at) => '${file.path}:${'\n'.allMatches(code.substring(0, at)).length + 1}';

Iterable<({int start, String name})> _writes(String code) sync* {
  for (final match in RegExp(r'(?:\bcommands|ref\.read\((\w+CommandsProvider)\))\s*\.\s*(\w+)\(').allMatches(code)) {
    if (!_reads.contains(match[2]) && !_notRecords.contains(match[1])) yield (start: match.start, name: match[2]!);
  }
  // 입력 화면의 저장과 백업 병합은 명령이 아니라 화면 상태가 쓴다
  for (final match in RegExp(r'(?:\bcontroller|\.notifier\))\s*\.\s*(save|commit)\(').allMatches(code)) {
    yield (start: match.start, name: match[1]!);
  }
}

/// [at]이 실패를 알리는 자리인가. [code]는 글과 주석을 지운 코드다([_blank]).
bool _guarded(String code, int at, [Set<String> seen = const {}]) {
  var depth = 0;
  // 이름 없는 함수 안이면 나중에(단추를 누를 때) 돈다. 그때는 품은 함수가 알려도 소용없고 받는 쪽이 알려야 한다
  var later = false;
  for (var i = at - 1; i >= 0; i--) {
    final c = code[i];
    if (c == ')' || c == '}' || c == ']') depth++;
    if (depth == 0 && c == '>' && code[i - 1] == '=' && _closure(code.substring(0, i - 1))) later = true;
    if (c != '(' && c != '{' && c != '[') continue;
    if (depth > 0) {
      depth--;
      continue;
    }
    final head = code.substring(0, i).trimRight();
    if (c == '(') {
      final callee = RegExp(r'(\w+)$').firstMatch(head)?[1];
      if (_guards.contains(callee)) return true;
      if (_inPlace.contains(callee)) later = false;
    }
    if (c != '{') continue;
    if (RegExp(r'\btry$').hasMatch(head)) {
      final rest = code.substring(_close(code, i) + 1);
      final handler = RegExp(r'^\s*(?:on \w+ )?catch \([^)]*\) \{').firstMatch(rest);
      if (handler != null && rest.substring(handler.end, _close(rest, handler.end - 1)).contains('showNotice(')) return true;
      continue;
    }
    if (_closure(head)) later = true;
    if (later) continue;
    // 품은 함수가 실패를 알리는 자리에서만 불리면 된다
    final name = _functionBefore(head);
    if (name == null || seen.contains(name)) continue;
    final uses = [
      for (final match in RegExp('(?<![\\w.])$name\\b').allMatches(code))
        if (!_declares(code, match)) match.start,
    ];
    if (uses.isNotEmpty && uses.every((use) => _guarded(code, use, {...seen, name}))) return true;
  }
  return false;
}

/// `이름(…) async {` 꼴이면 함수 이름.
String? _functionBefore(String head) {
  final body = head.replaceFirst(RegExp(r'\s*\basync$'), '');
  if (!body.endsWith(')')) return null;
  var depth = 0;
  for (var i = body.length - 1; i >= 0; i--) {
    if (body[i] == ')') depth++;
    if (body[i] == '(' && --depth == 0) {
      final name = RegExp(r'(\w+)(?:<[^()]*>)?$').firstMatch(body.substring(0, i))?[1];
      return const {'if', 'for', 'while', 'switch', 'catch'}.contains(name) ? null : name;
    }
  }
  return null;
}

/// [head]가 이름 없는 함수의 머리(`(…)`·`(…) async`)로 끝나는가.
bool _closure(String head) {
  final body = head.trimRight().replaceFirst(RegExp(r'\s*\basync$'), '');
  if (!body.endsWith(')')) return false;
  var depth = 0;
  for (var i = body.length - 1; i >= 0; i--) {
    if (body[i] == ')') depth++;
    if (body[i] == '(' && --depth == 0) return RegExp(r'[(,:=?]$').hasMatch(body.substring(0, i).trimRight());
  }
  return false;
}

/// 선언인가: 앞이 형 이름이고(`Future<void> _save(`) 부름의 앞말(`await`·`return`)이 아니다.
bool _declares(String code, RegExpMatch match) {
  final before = RegExp(r'([\w>?]+)\s+$').firstMatch(code.substring(0, match.start))?[1];
  return before != null && before.contains(RegExp(r'\w')) && !const {'await', 'return', 'case', 'else', 'in'}.contains(before) && code.substring(match.end).startsWith('(');
}

int _close(String code, int open) {
  var depth = 0;
  for (var i = open; i < code.length; i++) {
    if ('({['.contains(code[i])) depth++;
    if (')}]'.contains(code[i]) && --depth == 0) return i;
  }
  return code.length;
}

/// 주석과 글을 같은 길이의 빈칸으로 바꾼다. 글 안의 식(`${…}`)도 함께 지운다.
String _blank(String source) {
  final out = StringBuffer();
  var i = 0;
  void skip(int to) {
    for (; i < to && i < source.length; i++) {
      out.write(source[i] == '\n' ? '\n' : ' ');
    }
  }

  int stringEnd(int from) {
    final raw = from > 0 && source[from - 1] == 'r';
    final quote = source.startsWith(source[from] * 3, from) ? source[from] * 3 : source[from];
    var at = from + quote.length;
    while (at < source.length && !source.startsWith(quote, at)) {
      if (!raw && source[at] == r'\') {
        at += 2;
      } else if (!raw && source.startsWith(r'${', at)) {
        var depth = 1;
        at += 2;
        while (at < source.length && depth > 0) {
          if (source[at] == "'" || source[at] == '"') {
            at = stringEnd(at);
            continue;
          }
          if (source[at] == '{') depth++;
          if (source[at] == '}') depth--;
          at++;
        }
      } else {
        at++;
      }
    }
    return at + quote.length;
  }

  while (i < source.length) {
    if (source.startsWith('//', i)) {
      final end = source.indexOf('\n', i);
      skip(end < 0 ? source.length : end);
    } else if (source.startsWith('/*', i)) {
      skip(source.indexOf('*/', i) + 2);
    } else if (source[i] == "'" || source[i] == '"') {
      skip(stringEnd(i));
    } else {
      out.write(source[i++]);
    }
  }
  return out.toString();
}
