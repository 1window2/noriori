import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/features/map/fit_camera.dart';

double _x(double lon, double zoom) => (lon + 180) / 360 * 512 * math.pow(2, zoom);
double _y(double lat, double zoom) {
  final r = lat * math.pi / 180;
  return (1 - math.log(math.tan(r) + 1 / math.cos(r)) / math.pi) / 2 * 512 * math.pow(2, zoom);
}

void main() {
  // 지도 402×783, 위 246·아래 260·양옆 32 여백 안에 상자 네 모서리가 다 들어가고, 한쪽은 꽉 찬다
  for (final (name, s, w, n, e) in [
    ('東野田沢上江町線(세로)', 34.699796, 135.52251, 34.708352, 135.528408),
    ('御黒門線(가로)', 35.157507, 136.901085, 35.157879, 136.906245),
    ('常磐線(긴 노선)', 35.73, 139.77, 38.26, 140.92),
  ]) {
    test('상자가 여백 안에 든다: $name', () {
      const width = 402.0, height = 783.0, left = 32.0, top = 246.0, right = 32.0, bottom = 260.0;
      final c = fitCamera(south: s, west: w, north: n, east: e, width: width, height: height, left: left, top: top, right: right, bottom: bottom);
      final ox = _x(c.lon, c.zoom) - width / 2, oy = _y(c.lat, c.zoom) - height / 2;
      final x0 = _x(w, c.zoom) - ox, x1 = _x(e, c.zoom) - ox, y0 = _y(n, c.zoom) - oy, y1 = _y(s, c.zoom) - oy;
      expect(x0, greaterThanOrEqualTo(left - 0.01));
      expect(x1, lessThanOrEqualTo(width - right + 0.01));
      expect(y0, greaterThanOrEqualTo(top - 0.01));
      expect(y1, lessThanOrEqualTo(height - bottom + 0.01));
      final fullX = (x0 - left).abs() < 0.01 && (x1 - (width - right)).abs() < 0.01;
      final fullY = (y0 - top).abs() < 0.01 && (y1 - (height - bottom)).abs() < 0.01;
      expect(fullX || fullY, isTrue);
    });
  }
  test('점 하나는 최대 배율로 그 점에 맞춘다', () {
    final c = fitCamera(south: 35, west: 139, north: 35, east: 139, width: 400, height: 800, left: 0, top: 0, right: 0, bottom: 0);
    expect(c.zoom, 17.5);
    expect(c.lat, closeTo(35, 1e-9));
    expect(c.lon, closeTo(139, 1e-9));
  });
  // 10회차 화면 순회 F5 (2026-12-07): 끝 역 이름표(점 아래 가운데)까지 여백 안에 든다
  test('끝 역 이름표 폭까지 여백 안에 든다 (北松江線)', () {
    const width = 402.0, height = 783.0, left = 16.0, top = 246.0, right = 16.0, bottom = 260.0;
    // 서쪽 끝 電鉄出雲市·동쪽 끝 松江しんじ湖温泉 어림 좌표와 이름표 반폭
    const marks = <FitMark>[
      (lat: 35.3603, lon: 132.7548, left: 60.0, right: 60.0, up: 8.0, down: 30.0),
      (lat: 35.4680, lon: 133.0480, left: 70.0, right: 70.0, up: 8.0, down: 30.0),
    ];
    const s = 35.3603, w = 132.7548, n = 35.4680, e = 133.0480;
    final plain = fitCamera(south: s, west: w, north: n, east: e, width: width, height: height, left: left, top: top, right: right, bottom: bottom);
    final c = fitCamera(south: s, west: w, north: n, east: e, width: width, height: height, left: left, top: top, right: right, bottom: bottom, marks: marks);
    expect(c.zoom, lessThan(plain.zoom));
    final ox = _x(c.lon, c.zoom) - width / 2, oy = _y(c.lat, c.zoom) - height / 2;
    for (final m in marks) {
      final px = _x(m.lon, c.zoom) - ox, py = _y(m.lat, c.zoom) - oy;
      expect(px - m.left, greaterThanOrEqualTo(left - 0.01));
      expect(px + m.right, lessThanOrEqualTo(width - right + 0.01));
      expect(py - m.up, greaterThanOrEqualTo(top - 0.01));
      expect(py + m.down, lessThanOrEqualTo(height - bottom + 0.01));
    }
  });

  test('이름표가 보이지 않는 배율까지 내려가면 이름표를 빼고 상자에 맞춘다', () {
    const marks = <FitMark>[(lat: 35.0, lon: 135.0, left: 150.0, right: 150.0, up: 8.0, down: 30.0)];
    final c = fitCamera(south: 33, west: 130, north: 36, east: 136, width: 400, height: 800, left: 16, top: 0, right: 16, bottom: 0, marks: marks, marksMinZoom: 9.5);
    final plain = fitCamera(south: 33, west: 130, north: 36, east: 136, width: 400, height: 800, left: 16, top: 0, right: 16, bottom: 0);
    expect(c.zoom, closeTo(plain.zoom, 1e-9));
    expect(c.lon, closeTo(plain.lon, 1e-9));
  });
}
