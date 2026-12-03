import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/features/map/layer_memo.dart';

// 지도 층에는 달라진 필터와 보임만 보낸다 (9회차 앱 2차 점검 B14).
void main() {
  test('같은 값은 다시 보내지 않고 달라지면 보낸다', () async {
    final memo = LayerMemo();
    final sent = <String>[];
    Future<void> filter(String layer, Object value) => memo.filter(layer, value, () async => sent.add('$layer=$value'));
    Future<void> visible(String layer, bool on) => memo.visible(layer, on, () async => sent.add('$layer:$on'));

    await filter('rail', ['in', 'n', 1, 2]);
    await filter('rail', ['in', 'n', 1, 2]);
    await filter('station', ['in', 'n', 1, 2]);
    await filter('rail', ['in', 'n', 1, 2, 3]);
    await filter('rail', ['in', 'n', 1, 2]);
    await visible('rail', true);
    await visible('rail', true);
    await visible('rail', false);
    expect(sent, [
      'rail=[in, n, 1, 2]',
      'station=[in, n, 1, 2]',
      'rail=[in, n, 1, 2, 3]',
      'rail=[in, n, 1, 2]',
      'rail:true',
      'rail:false',
    ]);
  });

  test('보내다 실패한 값은 기억하지 않아 다음에 다시 보낸다', () async {
    final memo = LayerMemo();
    var tries = 0;
    Future<void> fail() async {
      tries++;
      throw StateError('스타일을 싣는 중');
    }

    await expectLater(memo.filter('rail', const ['all'], fail), throwsStateError);
    await expectLater(memo.visible('rail', true, fail), throwsStateError);
    var sent = 0;
    await memo.filter('rail', const ['all'], () async => sent++);
    await memo.visible('rail', true, () async => sent++);
    expect(tries, 2);
    expect(sent, 2);
  });

  test('스타일을 다시 실으면 모두 다시 보낸다', () async {
    final memo = LayerMemo();
    var sent = 0;
    await memo.filter('rail', const ['all'], () async => sent++);
    await memo.visible('rail', true, () async => sent++);
    memo.clear();
    await memo.filter('rail', const ['all'], () async => sent++);
    await memo.visible('rail', true, () async => sent++);
    expect(sent, 4);
  });

  test('견줄 수 없는 식은 늘 보낸다', () async {
    final memo = LayerMemo();
    var sent = 0;
    await memo.filter('rail', {1, 2}, () async => sent++);
    await memo.filter('rail', {1, 2}, () async => sent++);
    expect(sent, 2);
  });
}
