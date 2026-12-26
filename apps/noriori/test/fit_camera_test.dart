import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/features/map/fit_camera.dart';
import 'package:noriori/features/map/japan_land_boxes.g.dart';

double _x(double lon, double zoom) => (lon + 180) / 360 * 512 * math.pow(2, zoom);
double _y(double lat, double zoom) {
  final r = lat * math.pi / 180;
  return (1 - math.log(math.tan(r) + 1 / math.cos(r)) / math.pi) / 2 * 512 * math.pow(2, zoom);
}

double _lat(double y, double zoom) {
  final v = math.pi * (1 - 2 * y / (512 * math.pow(2, zoom)));
  return math.atan((math.exp(v) - math.exp(-v)) / 2) * 180 / math.pi;
}

bool _inBox(GeoBox b, double lat, double lon) => b.south <= lat && lat <= b.north && b.west <= lon && lon <= b.east;

/// 지도 화면 크기(포인트). 지도는 탭 바 위까지다. 위 여백은 안전 여백 + 검색·칩 묶음(160) + 8, 아래는 이어 기록 시트(172) + 8 ([_fitJapan]과 같은 여백)
const _devices = [
  ('iPhone SE', 375.0, 618.0, 20.0, true),
  ('iPhone 6.1"', 393.0, 769.0, 59.0, true),
  ('iPhone Pro Max', 430.0, 849.0, 59.0, true),
  ('iPad 11" 세로', 834.0, 1129.0, 24.0, true),
  ('iPad 11" 가로', 1194.0, 769.0, 24.0, true),
  ('iPad 13" 세로', 1032.0, 1311.0, 24.0, true),
  ('iPad 13" 가로', 1376.0, 959.0, 24.0, true),
  ('Android 폰', 412.0, 835.0, 24.0, false),
  ('Android 태블릿 세로', 800.0, 1200.0, 24.0, false),
  ('Android 태블릿 가로', 1280.0, 720.0, 24.0, false),
];
const _sheet = 172.0;

/// 가운데 (lat, lon)·배율 zoom 화면에서 가시 띠(위 [top]~아래 시트, 오른쪽 단추 줄 뺌) 안에 든 일본 땅 상자 넓이(포인트²)
double _landIn(double lat, double lon, double zoom, double w, double h, double top, double sheet, double buttons) {
  final cx = _x(lon, zoom), cy = _y(lat, zoom);
  var area = 0.0;
  for (final b in japanLandBoxes) {
    final l = math.max(_x(b.west, zoom) - cx + w / 2, 0.0), r = math.min(_x(b.east, zoom) - cx + w / 2, w - buttons);
    final t = math.max(_y(b.north, zoom) - cy + h / 2, top), btm = math.min(_y(b.south, zoom) - cy + h / 2, h - sheet);
    if (r > l && btm > t) area += (r - l) * (btm - t);
  }
  return area;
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

  group('이동 범위와 최소 배율 (DESIGN §7.2)', () {
    // 稚内·那覇·根室·与那国·魚釣島·南鳥島: 일본 끝의 지점은 모두 지도 가운데가 갈 수 있는 곳이다
    test('일본 끝 지점이 가운데 상자 안이다', () {
      for (final (name, lat, lon) in [
        ('稚内', 45.4156, 141.6731),
        ('那覇', 26.2124, 127.6809),
        ('根室', 43.3301, 145.5828),
        ('与那国', 24.4675, 123.0045),
        ('魚釣島', 25.7432, 123.4765),
        ('南鳥島', 24.2858, 153.9789),
      ]) {
        expect(_inBox(cameraCenterBox, lat, lon), isTrue, reason: name);
      }
      expect(cameraCenterBox, (south: 23.5, west: 122.5, north: 46.0, east: 154.1));
    });

    for (final (name, width, height, safeTop, ios) in _devices) {
      test('$name: 최소 배율은 전국 보기 아래이고 전국 보기 화면이 이동 범위 안이다', () {
        const left = 8.0, right = 8.0, bottom = _sheet + 8;
        final top = safeTop + 160 + 8;
        final fit = fitJapanZoom(width: width, height: height, left: left, top: top, right: right, bottom: bottom);
        final limits = cameraLimits(width: width, height: height, left: left, top: top, right: right, bottom: bottom, ios: ios);
        expect(limits.minZoom, inInclusiveRange(3.0, 4.5));
        expect(limits.minZoom, closeTo((fit - 0.5).clamp(3.0, 4.5), 1e-9));
        expect(fit, greaterThanOrEqualTo(limits.minZoom));
        // 전국 보기([_fitJapan]): 최소 배율을 넘겨 맞춘 가운데·배율
        final c = fitCamera(
          south: japanFitBox.south,
          west: japanFitBox.west,
          north: japanFitBox.north,
          east: japanFitBox.east,
          width: width,
          height: height,
          left: left,
          top: top,
          right: right,
          bottom: bottom,
          minZoom: limits.minZoom,
        );
        expect(c.zoom, closeTo(fit, 1e-9));
        expect(_inBox(cameraCenterBox, c.lat, c.lon), isTrue);
        final s = limits.target;
        if (ios) {
          // iOS는 화면 전체가 S 안이어야 한다
          final cx = _x(c.lon, c.zoom), cy = _y(c.lat, c.zoom);
          final west = (cx - width / 2) / (512 * math.pow(2, c.zoom)) * 360 - 180;
          final east = (cx + width / 2) / (512 * math.pow(2, c.zoom)) * 360 - 180;
          final north = _lat(cy - height / 2, c.zoom), south = _lat(cy + height / 2, c.zoom);
          expect(west, greaterThanOrEqualTo(s.west));
          expect(east, lessThanOrEqualTo(s.east));
          expect(north, lessThanOrEqualTo(s.north));
          expect(south, greaterThanOrEqualTo(s.south));
          // S는 C를 최소 배율의 반 화면만큼 넓힌 상자다: 최소 배율에서 가운데가 C의 네 모서리까지 갈 수 있다.
          // 날짜 변경선을 넘지 않게 경도는 ±179.9에서 자른다(넓은 iPad 가로 화면은 동쪽 끝이 잘려 최소 배율에서는 가운데가 그만큼 덜 간다)
          final world = 512 * math.pow(2, limits.minZoom);
          expect(s.west, closeTo(math.max(-179.9, cameraCenterBox.west - width / 2 / world * 360), 1e-9));
          expect(s.east, closeTo(math.min(179.9, cameraCenterBox.east + width / 2 / world * 360), 1e-9));
          expect(_y(s.north, limits.minZoom), closeTo(_y(cameraCenterBox.north, limits.minZoom) - height / 2, 1e-6));
          expect(_y(s.south, limits.minZoom), closeTo(_y(cameraCenterBox.south, limits.minZoom) + height / 2, 1e-6));
          expect([s.south, s.north].every((v) => v >= -85 && v <= 85), isTrue);
          expect([s.west, s.east].every((v) => v >= -179.9 && v <= 179.9), isTrue);
        } else {
          // Android는 가운데만 C 안에 묶는다
          expect(s, cameraCenterBox);
        }
      });
    }

    test('가로 화면 휴대폰처럼 전국이 다 들지 않는 좁은 지도는 최소 배율이 3.0에서 멈춘다', () {
      final limits = cameraLimits(width: 852, height: 393, left: 8, top: 168, right: 8, bottom: 180, ios: true);
      expect(limits.minZoom, 3.0);
    });

    test('크기가 바뀌면(회전) 이동 범위도 바뀐다', () {
      final portrait = cameraLimits(width: 834, height: 1129, left: 8, top: 192, right: 8, bottom: 180, ios: true);
      final landscape = cameraLimits(width: 1194, height: 769, left: 8, top: 192, right: 8, bottom: 180, ios: true);
      expect(portrait.target, isNot(landscape.target));
    });
  });

  group('손을 뗀 뒤 일본 쪽 보정 (DESIGN §7.2)', () {
    // iPhone 6.1": 지도 393×769, 위는 안전 여백 59 + 검색·칩 160 + 8, 아래는 시트. 오른쪽 아래 단추 줄은 70
    const width = 393.0, height = 769.0, top = 227.0, bottom = _sheet, buttons = 70.0;
    GeoBox box(double s, double w, double n, double e) => (south: s, west: w, north: n, east: e);
    ({double lat, double lon})? nudge(double lat, double lon, double zoom, {List<GeoBox> boxes = japanLandBoxes, double top = top, double right = buttons}) =>
        japanNudge(lat: lat, lon: lon, zoom: zoom, width: width, height: height, top: top, bottom: bottom, right: right, boxes: boxes);
    // 화면 x가 [x0, x1], y가 [y0, y1]인 상자(가운데 (lat, lon), 배율 zoom 기준)
    GeoBox screenBox(double lat, double lon, double zoom, double x0, double x1, double y0, double y1) {
      final world = 512 * math.pow(2, zoom);
      double lonAt(double x) => (_x(lon, zoom) - width / 2 + x) / world * 360 - 180;
      double latAt(double y) => _lat(_y(lat, zoom) - height / 2 + y, zoom);
      return box(latAt(y1), lonAt(x0), latAt(y0), lonAt(x1));
    }

    test('일본 본토가 가시 띠에 넉넉히 보이면 그대로 둔다', () {
      // 東京 가운데 z5, 전국 보기 근처 z4
      expect(nudge(35.68, 139.77, 5), isNull);
      expect(nudge(38.0, 137.4, 4.0), isNull);
    });

    test('z8 이상은 보지 않는다', () {
      expect(nudge(30.0, 150.0, 8.0), isNull);
    });

    group('넓게 본 지도(z6.5 미만)', () {
      test('땅 무리가 가로·세로 56pt 넘게 보여야 통과다', () {
        const zoom = 5.0;
        // 큰 상자(무리 하나)가 위 띠 끝(227) 아래로 d만큼만 보인다
        ({double lat, double lon})? at(double d) => nudge(35, 140, zoom, boxes: [screenBox(35, 140, zoom, 40, 300, -400, top + d)]);
        expect(at(57), isNull);
        expect(at(55), isNotNull);
        // 되돌리면 72pt 들어와 통과다
        final to = at(30)!;
        expect(_y(35, zoom) - _y(to.lat, zoom), closeTo(42, 1e-6));
        expect(to.lon, closeTo(140, 1e-9));
      });

      test('위 띠 끝은 알림 띠(백업 폴더 선택 등)까지 넣은 높이다: 같은 화면도 알림 띠가 있으면 보정한다', () {
        const zoom = 5.0;
        final land = [screenBox(35, 140, zoom, 40, 300, -400, top + 64)];
        expect(nudge(35, 140, zoom, boxes: land), isNull);
        expect(nudge(35, 140, zoom, boxes: land, top: top + 44), isNotNull);
      });

      test('오른쪽 아래 단추 줄 뒤에만 걸친 땅은 보이는 것으로 치지 않는다', () {
        const zoom = 5.0;
        final land = [screenBox(35, 140, zoom, width - 60, width + 300, 300, 500)];
        expect(nudge(35, 140, zoom, boxes: land, right: 0), isNull);
        final to = nudge(35, 140, zoom, boxes: land)!;
        // 상자 왼쪽 끝(width - 60)이 단추 줄 앞(width - 70)에서 72pt 안으로 들어온다: 가운데는 82pt 동쪽으로
        expect(_x(to.lon, zoom) - _x(140, zoom), closeTo(82, 1e-6));
      });

      test('작은 무리는 무리 전체가 보이면 통과지만 6pt보다 작은 섬(z4의 南鳥島)만 남은 바다는 통과가 아니다', () {
        const zoom = 5.0;
        // 20×30pt 섬 하나가 띠 가운데에 다 보인다
        expect(nudge(35, 140, zoom, boxes: [screenBox(35, 140, zoom, 150, 170, 380, 410)]), isNull);
        // 반만 보이면 보정한다
        expect(nudge(35, 140, zoom, boxes: [screenBox(35, 140, zoom, -10, 10, 380, 410)]), isNotNull);
        // 南鳥島 가운데 z4: 섬은 1pt도 안 된다. 일본 본토 쪽으로 되돌린다
        final to = nudge(24.29, 153.98, 4.0)!;
        expect(to.lon, lessThan(153.98));
        expect(nudge(to.lat, to.lon, 4.0), isNull);
      });

      test('둘러보는 섬(오키나와·八重山·与那国·센카쿠·根室·知床·小笠原·八丈島)에서는 되돌리지 않는다', () {
        for (final (name, lat, lon, zoom) in [
          ('沖縄本島', 26.5, 127.9, 5.0),
          ('沖縄本島', 26.5, 127.9, 6.4),
          ('石垣', 24.4, 124.15, 6.0),
          ('与那国', 24.46, 123.0, 6.0),
          ('魚釣島', 25.74, 123.48, 6.0),
          ('根室', 43.33, 145.58, 5.0),
          ('知床', 44.1, 145.2, 6.4),
          ('父島', 27.07, 142.2, 6.0),
          ('八丈島', 33.1, 139.8, 6.4),
          ('対馬', 34.4, 129.3, 6.0),
        ]) {
          expect(nudge(lat, lon, zoom), isNull, reason: '$name z$zoom');
        }
      });

      // 실화면에서 본 두 끝: 북서 끝은 九州·中国 끝이 오른쪽 아래 단추 뒤에만, 남동 끝은 本州가 검색·칩·알림 띠 뒤에만 걸쳤다
      for (final (name, w, h, safeTop, ios) in _devices) {
        test('$name: 이동 범위 네 모서리에서 손을 떼면 일본이 가시 띠에 남는다', () {
          const sheet = _sheet;
          final limits = cameraLimits(width: w, height: h, left: 8, top: safeTop + 168, right: 8, bottom: sheet + 8, ios: ios);
          for (final zoom in [limits.minZoom, 5.0, 6.0]) {
            final world = 512 * math.pow(2, zoom);
            // 이 배율에서 지도 가운데가 갈 수 있는 끝. iOS는 화면 전체가 S 안이고 Android는 가운데가 C 안이다
            final s = limits.target;
            final halfX = ios ? w / 2 / world * 360 : 0.0, halfY = ios ? h / 2 : 0.0;
            final west = s.west + halfX, east = s.east - halfX;
            final north = _lat(_y(s.north, zoom) + halfY, zoom), south = _lat(_y(s.south, zoom) - halfY, zoom);
            for (final (corner, lat, lon) in [('북서', north, west), ('북동', north, east), ('남서', south, west), ('남동', south, east)]) {
              // 알림 띠가 있을 때(위 + 44)와 없을 때
              for (final bandTop in [safeTop + 168, safeTop + 168 + 44]) {
                ({double lat, double lon})? at(double lat, double lon) =>
                    japanNudge(lat: lat, lon: lon, zoom: zoom, width: w, height: h, top: bandTop, bottom: sheet, right: buttons, boxes: japanLandBoxes);
                final to = at(lat, lon) ?? (lat: lat, lon: lon);
                final why = '$corner z${zoom.toStringAsFixed(2)} 위 $bandTop';
                // 옮긴 자리는 다시 보정하지 않는다(왔다 갔다 하지 않는다)
                expect(at(to.lat, to.lon), isNull, reason: why);
                // 일본 땅이 가시 띠(단추 줄 뺌)에 보인다. 남서(八重山·沖縄)·남동(小笠原) 모서리는 근처 땅이 작아 섬줄 전체가 보이는 것으로 족하다
                expect(_landIn(to.lat, to.lon, zoom, w, h, bandTop, sheet, buttons), greaterThan(6 * 6), reason: why);
              }
            }
          }
        });
      }

      // 화면 (x, y)에 그 지점이 오는 지도 가운데
      ({double lat, double lon}) placing(double lat, double lon, double zoom, double x, double y) {
        final world = 512 * math.pow(2, zoom);
        return (lat: _lat(_y(lat, zoom) - y + height / 2, zoom), lon: (_x(lon, zoom) - x + width / 2) / world * 360 - 180);
      }

      test('실화면 남동 끝: 本州가 검색·칩·알림 띠 뒤에만 걸치면 本州를 띠 안으로 들인다', () {
        const zoom = 4.0, banner = top + 44;
        // 東京이 왼쪽 위 알림 띠 밑(x 100, y 240)에 숨었다. 四国·九州는 화면 왼쪽 밖이고, 紀伊·伊豆 끝과 伊豆 섬들만 띠 안에 보인다
        final at = placing(35.68, 139.77, zoom, 100, 240);
        expect(_landIn(at.lat, at.lon, zoom, width, height, banner, bottom, buttons), greaterThan(0));
        final to = nudge(at.lat, at.lon, zoom, top: banner)!;
        expect(to.lat, greaterThan(at.lat));
        expect(nudge(to.lat, to.lon, zoom, top: banner), isNull);
        expect(_landIn(to.lat, to.lon, zoom, width, height, banner, bottom, buttons), greaterThan(48 * 48));
      });

      test('실화면 북서 끝: 九州·中国 끝이 오른쪽 아래 단추 뒤에만 걸치면 띠 안으로 들인다', () {
        const zoom = 4.0;
        // 福岡이 단추 줄(오른쪽 70) 뒤, 시트 바로 위에 있다
        final at = placing(33.59, 130.4, zoom, width - 30, height - bottom - 30);
        expect(nudge(at.lat, at.lon, zoom, right: 0), isNull, reason: '단추 줄을 보지 않으면 예전처럼 통과였다');
        final to = nudge(at.lat, at.lon, zoom)!;
        expect(to.lon, greaterThan(at.lon));
        expect(nudge(to.lat, to.lon, zoom), isNull);
        expect(_landIn(to.lat, to.lon, zoom, width, height, top, bottom, buttons), greaterThan(48 * 48));
      });

      test('中国 내륙 쪽(z6)은 되돌리고, 되돌린 자리는 통과다', () {
        final west = nudge(30.0, 118.0, 6)!;
        expect(west.lon, greaterThan(118.0));
        expect(nudge(west.lat, west.lon, 6), isNull);
      });

      test('태평양 한가운데(z4.5)는 일본 쪽으로 되돌리고, 되돌린 자리는 통과다', () {
        final to = nudge(30.0, 152.0, 4.5)!;
        expect(to.lon, lessThan(152.0));
        expect(nudge(to.lat, to.lon, 4.5), isNull);
      });
    });

    group('확대해 둘러보는 지도(z6.5~8)', () {
      const zoom = 7.0;
      test('6pt 판정: 6pt 걸친 상자는 통과, 그보다 덜 걸치면 보정', () {
        final world = 512 * math.pow(2, zoom);
        // 가운데 (35, 140)에서 상자의 서쪽 끝이 화면 오른쪽 끝에서 안쪽으로 d만큼 들어오게 둔다(단추 줄은 보지 않는다)
        ({double lat, double lon})? at(double d) {
          final west = (_x(140, zoom) + width / 2 - d) / world * 360 - 180;
          return nudge(35, 140, zoom, boxes: [box(34, west, 36, west + 5)]);
        }

        expect(at(6.5), isNull);
        expect(at(5.5), isNotNull);
      });

      test('보정은 가장 가까운 상자를 24pt 들이는 최소 이동이고 배율은 그대로다', () {
        final world = 512 * math.pow(2, zoom);
        // 동쪽 바다 한가운데: 상자는 화면 오른쪽 밖 100pt에서 시작한다. 더 먼 상자도 하나 둔다
        final west = (_x(140, zoom) + width / 2 + 100) / world * 360 - 180;
        final far = (_x(140, zoom) + width / 2 + 400) / world * 360 - 180;
        final to = nudge(35, 140, zoom, boxes: [box(34, far, 36, far + 5), box(34, west, 36, west + 5)])!;
        // 가로로만 124pt(100 + 24) 옮긴다. 상자가 세로로는 이미 띠 안이다
        expect(_x(to.lon, zoom) - _x(140, zoom), closeTo(124, 1e-6));
        expect(to.lat, closeTo(35, 1e-9));
        // 옮긴 자리에서는 통과다
        expect(nudge(to.lat, to.lon, zoom, boxes: [box(34, west, 36, west + 5)]), isNull);
      });

      test('세로 보정은 검색·칩 아래와 시트 위 사이(가시 띠)를 기준으로 한다', () {
        // 상자가 화면 위쪽 칩 밑에 숨었다: 화면 y 30~50(띠 위 끝 227보다 위)
        final to = nudge(35, 140, zoom, boxes: [screenBox(35, 140, zoom, 100, 300, 30, 50)])!;
        // 상자 높이(20pt)가 24pt보다 작아 상자 전체를 들인다: 남쪽 끝(y 50)이 띠 위 끝 + 20(y 247)까지 197pt 내려온다. 가운데는 그만큼 북쪽으로 간다
        expect(_y(35, zoom) - _y(to.lat, zoom), closeTo(197, 1e-6));
        expect(to.lon, closeTo(140, 1e-9));
        // 시트 밑에 숨은 상자는 위로 들인다. 상자 위 끝 y = height - 100 = 669, 띠 아래 끝 = height - 172 = 597: 669 - (597 - 24) = 96pt 올린다
        final below = nudge(35, 140, zoom, boxes: [screenBox(35, 140, zoom, 100, 300, height - 100, height - 10)])!;
        expect(_y(below.lat, zoom) - _y(35, zoom), closeTo(96, 1e-6));
      });

      test('南鳥島처럼 작은 섬도 다 보이면 그대로 둔다', () {
        expect(nudge(24.29, 153.98, zoom), isNull);
      });
    });

    test('가시 띠가 들일 깊이보다 좁으면 보정하지 않는다', () {
      expect(japanNudge(lat: 30.0, lon: 118.0, zoom: 6, width: 852, height: 393, top: 168, bottom: 180, right: buttons, boxes: japanLandBoxes), isNull);
      expect(japanNudge(lat: 30.0, lon: 118.0, zoom: 7, width: 852, height: 393, top: 168, bottom: 180, boxes: japanLandBoxes), isNull);
    });

    test('일본 육지 상자는 일본 끝 섬을 모두 덮는다', () {
      for (final (name, lat, lon) in [
        ('稚内', 45.4156, 141.6731),
        ('那覇', 26.2124, 127.6809),
        ('根室', 43.3301, 145.5828),
        ('与那国', 24.4555, 122.9878),
        ('魚釣島', 25.7432, 123.4765),
        ('南鳥島', 24.2858, 153.9789),
        ('父島', 27.0569, 142.2097),
      ]) {
        expect(japanLandBoxes.any((b) => _inBox(b, lat, lon)), isTrue, reason: name);
      }
      // 실효 지배 밖(国後·竹島)은 들지 않는다
      expect(japanLandBoxes.any((b) => _inBox(b, 44.3445, 146.1865)), isFalse);
      expect(japanLandBoxes.any((b) => _inBox(b, 37.2398, 131.8698)), isFalse);
      expect(japanLandBoxes.length, lessThan(400));
    });
  });

  group('고른 역 드러내기', () {
    const zoom = 14.0, height = 700.0, bottom = 340.0, center = 35.69;

    /// 화면 위에서 [y]포인트 아래의 위도
    double at(double y) => _lat(_y(center, zoom) + y - height / 2, zoom);
    double? reveal(double y) => revealTarget(lat: at(y), center: center, zoom: zoom, height: height, bottom: bottom);

    test('패널과 여유에 가리지 않았거나 화면 밖이면 그대로다', () {
      expect(reveal(100), isNull);
      expect(reveal(height - bottom - 1), isNull);
      expect(reveal(height + 30), isNull);
    });

    test('가렸으면 여유 끝에 오는 만큼만 민다', () {
      for (final y in [height - bottom + 10, 600.0]) {
        final to = reveal(y)!;
        final now = _y(at(y), zoom) - _y(to, zoom) + height / 2;
        expect(now, closeTo(height - bottom, 0.01));
      }
    });

    test('패널이 지도를 다 덮으면 옮기지 않는다', () {
      expect(revealTarget(lat: at(600), center: center, zoom: zoom, height: height, bottom: height), isNull);
    });
  });
}
