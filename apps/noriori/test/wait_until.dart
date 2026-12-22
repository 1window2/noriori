import 'package:flutter_test/flutter_test.dart';

/// 진짜 비동기 일(내려받기·그림 만들기·DB)이 끝나 [done]이 될 때까지 기다린다.
/// 기다릴 시간을 정해 두면 기계가 바쁠 때 결과보다 먼저 본다. [limit]은 멈춘 시험을 끝내는 값일 뿐이다.
Future<void> waitUntil(WidgetTester tester, bool Function() done, {Duration limit = const Duration(seconds: 30)}) async {
  final watch = Stopwatch()..start();
  while (!done()) {
    if (watch.elapsed > limit) fail('$limit 안에 끝나지 않았다');
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump(const Duration(milliseconds: 16));
  }
}
