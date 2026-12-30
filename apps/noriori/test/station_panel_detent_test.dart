import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/features/map/fit_camera.dart';
import 'package:noriori/features/record/ui/station_panel_detent.dart';

// 손을 뗀 역 상세 패널이 갈 자리 (DESIGN §8.4).

const _peek = StationPanelDetent.peek, _half = StationPanelDetent.half, _full = StationPanelDetent.full;

void main() {
  const three = (peek: 200.0, half: 440.0, full: 800.0);
  const two = (peek: null, half: 300.0, full: 800.0);
  const one = (peek: null, half: 300.0, full: 300.0);

  double at(DetentHeights heights, StationPanelDetent detent) => switch (detent) { _peek => heights.peek!, _half => heights.half, _full => heights.full };

  /// [from]에서 손가락을 [travel]만큼 끌고(아래가 양수) [velocity]로 놓는다.
  StationPanelDetent? go(DetentHeights heights, StationPanelDetent from, double travel, double velocity, {bool scrolled = false}) => resolveDetent(
        heights: heights,
        from: from,
        px: (at(heights, from) - travel).clamp(0, heights.full),
        velocity: velocity,
        travel: travel,
        scrolled: scrolled,
      );

  test('전이표: 자리 × 방향 × 빠르기', () {
    const soft = 800.0, fast = 2400.0;
    for (final (from, down, hardDown, up, hardUp) in const [
      (_peek, null, null, _half, _full),
      (_half, _peek, null, _full, _full),
      (_full, _half, _peek, _full, _full),
    ]) {
      expect(go(three, from, 60, soft), down, reason: '$from 약하게 아래');
      expect(go(three, from, 60, fast), hardDown, reason: '$from 세게 아래');
      expect(go(three, from, -60, -soft), up, reason: '$from 약하게 위');
      expect(go(three, from, -60, -fast), hardUp, reason: '$from 세게 위');
    }
  });

  test('빠르기의 경계: 400과 1600 dp/s', () {
    expect(go(three, _half, 60, detentSoftSpeed - 1), _half, reason: '느린 끌기이고 35%를 넘지 않았다');
    expect(go(three, _half, 60, detentSoftSpeed), _peek);
    expect(go(three, _half, 60, detentFastSpeed - 1), _peek);
    expect(go(three, _half, 60, detentFastSpeed), isNull);
    expect(go(three, _peek, -60, -detentFastSpeed + 1), _half);
    expect(go(three, _peek, -60, -detentFastSpeed), _full);
  });

  test('이동의 경계: 약함은 24dp, 강함은 56dp', () {
    expect(go(three, _half, 23, 3000), _half);
    expect(go(three, _half, 24, 3000), _peek, reason: '빨라도 짧으면 한 자리다');
    expect(go(three, _half, 55, 3000), _peek);
    expect(go(three, _half, 56, 3000), isNull);
  });

  test('느린 끌기는 다음 자리까지의 35%를 넘어야 넘어간다', () {
    expect(go(three, _half, 240 * .35 - 1, 0), _half);
    expect(go(three, _half, 240 * .35 + 1, 0), _peek);
    expect(go(three, _half, -(360 * .35 - 1), 0), _half);
    expect(go(three, _half, -(360 * .35 + 1), 0), _full);
    expect(go(three, _peek, 200 * .35 + 1, 0), isNull);
    expect(go(three, _full, 360 + 240 * .35 + 1, 0), _peek, reason: '멀리 끌면 두 자리도 간다');
  });

  test('끌던 쪽과 반대로 튕기면 지금 높이에서 튕긴 쪽의 다음 자리다', () {
    expect(go(three, _half, -100, 800), _half);
    expect(go(three, _full, 420, 800), _peek, reason: '접힘을 이미 지났으면 되올라가지 않는다');
  });

  test('요약 자리가 없는 역', () {
    expect(go(two, _half, 60, 800), isNull);
    expect(go(two, _half, -60, -800), _full);
    expect(go(two, _full, 60, 800), _half);
    expect(go(two, _full, 60, 3000), _half, reason: '펼친 패널은 한 번에 닫히지 않는다');
    expect(go(one, _half, 60, 800), isNull);
    expect(go(one, _half, 40, 0), _half);
  });

  test('굴러간 목록에서 끌어 내리면 아무리 세도 한 자리다', () {
    expect(go(three, _full, 300, 5000, scrolled: true), _half);
    expect(go(three, _full, 700, 0, scrolled: true), _half);
    expect(go(three, _full, 20, 0, scrolled: true), _full);
  });

  test('패널이 커질 때 앞 화면에 보이던 역만 드러낸다', () {
    // 확대 10의 도쿄. 화면 400×800, 앞 패널 200
    bool shown(double lat, double lon) => pointShown(
        lat: lat, lon: lon, centerLat: 35.68, centerLon: 139.76, zoom: 10, width: 400, height: 800, bottom: 200);
    expect(shown(35.68, 139.76), isTrue);
    expect(shown(35.6, 139.76), isTrue, reason: '아래로 약 143');
    expect(shown(35.55, 139.76), isFalse, reason: '아래로 약 233: 앞 패널에 이미 가렸다');
    expect(shown(35.68, 140.0), isFalse, reason: '옆으로 나갔다');
  });
}
