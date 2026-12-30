import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// 릴리스 앱처럼 AOT로 컴파일한 arrangeRides가 죽지 않는가 (1.1.1).
// 다른 시험은 JIT로 돌아 AOT 컴파일러 오류(dart-lang/sdk#63413)를 보지 못한다. 1.1.0은 그래서 시험을 다 지나고도 기록 목록에서 죽었다.
// Dart 3.14.4로 올리며 1.1.1의 우회(인라인 막기, 릴리스 빌드의 LICM 끄기)를 뺐다. 같은 오류가 돌아오면 여기서 드러난다.

void main() {
  test('AOT로 컴파일해도 기록 목록을 세운다', () {
    // flutter_tester는 <Flutter>/bin/cache/artifacts/… 아래에 있다
    final tester = Platform.resolvedExecutable;
    final dart = '${tester.substring(0, tester.indexOf('/artifacts/'))}/dart-sdk/bin/dart';
    final folder = Directory.systemTemp.createTempSync('noriori_aot');
    addTearDown(() => folder.deleteSync(recursive: true));
    final exe = '${folder.path}/arrange_rides';
    final built = Process.runSync(dart, [
      'compile', 'exe', '--verbosity=error', '--packages=../../.dart_tool/package_config.json', '-o', exe, 'test/aot/arrange_rides_main.dart',
    ]);
    expect(built.exitCode, 0, reason: '${built.stdout}${built.stderr}');

    // 죽으면 프로세스가 끝나므로 경우마다 따로 돌린다
    for (final (name, rides) in [
      ('all', 'j0,j1,j2,single'),
      ('station', 'j1'),
      ('empty', ''),
      ('text', 'j1,j2'),
    ]) {
      final ran = Process.runSync(exe, [name]);
      expect((name, ran.exitCode, '${ran.stdout}'.trim()), (name, 0, rides), reason: '${ran.stderr}');
    }
  }, timeout: const Timeout(Duration(minutes: 3)));
}
