import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

// 조용히 끝나던 한도에 닿으면 남긴다 (9회차 앱 2차 점검 B11).
void main() {
  test('닿으면 세고 알리고, 개발 중에는 멈춘다', () {
    final seen = <String>[];
    LimitWatch.onHit = seen.add;
    addTearDown(() => LimitWatch.onHit = null);
    final before = LimitWatch.hits;
    expect(() => LimitWatch.hit('이어 그리기: l r 반복 60번으로 끝나지 않음'), throwsA(isA<AssertionError>()));
    expect(LimitWatch.hits, before + 1);
    expect(seen, ['이어 그리기: l r 반복 60번으로 끝나지 않음']);
  });
}
