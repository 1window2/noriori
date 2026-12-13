import 'dart:math' as math;

/// 경계 상자를 지도 크기와 여백 안에 맞추는 가운데·배율을 웹 메르카토르로 직접 구한다.
/// MapLibre iOS의 경계 맞춤(cameraThatFitsCoordinateBounds)은 고도로 바꾸는 과정에서 배율이 9~34% 크게 나와
/// 단독 보기의 끝 역이 화면·시트 밖으로 나갔다 (기기 순회 2026-11-26 大阪市電東野田沢上江町線·名古屋市電御黒門線).
/// MapLibre의 배율 z에서 세계 폭은 512·2^z 포인트다.
({double lat, double lon, double zoom}) fitCamera({
  required double south,
  required double west,
  required double north,
  required double east,
  required double width,
  required double height,
  required double left,
  required double top,
  required double right,
  required double bottom,
  double minZoom = 3.5,
  double maxZoom = 17.5,
  List<FitMark> marks = const [],
  double? marksMinZoom,
}) {
  double x(double lon) => (lon + 180) / 360;
  double y(double lat) {
    final r = lat * math.pi / 180;
    return (1 - math.log(math.tan(r) + 1 / math.cos(r)) / math.pi) / 2;
  }

  double lat(double y) => math.atan(_sinh(math.pi * (1 - 2 * y))) * 180 / math.pi;
  final dx = (x(east) - x(west)).abs();
  final dy = (y(south) - y(north)).abs();
  final roomW = math.max(1.0, width - left - right);
  final roomH = math.max(1.0, height - top - bottom);
  final zx = dx == 0 ? maxZoom : math.log(roomW / (512 * dx)) / math.ln2;
  final zy = dy == 0 ? maxZoom : math.log(roomH / (512 * dy)) / math.ln2;
  final boxZoom = math.min(zx, zy).clamp(minZoom, maxZoom).toDouble();
  // 점마다 화면 포인트로 고정된 자리(역 이름표)가 있으면 그것까지 여백 안에 들게 배율을 낮춘다.
  // 선만 맞추면 끝 역 이름표가 화면 가장자리에서 잘렸다(一畑電車北松江線 서쪽 끝 「Dentetsu Izumoshi」, 10회차 화면 순회 F5 2026-12-07).
  // 상자 네 모서리도 크기 없는 점으로 함께 넣어 상자만으로 맞추던 때보다 넓게 잡는 일이 없게 한다
  final all = [
    ...marks,
    (lat: north, lon: west, left: 0.0, right: 0.0, up: 0.0, down: 0.0),
    (lat: south, lon: east, left: 0.0, right: 0.0, up: 0.0, down: 0.0),
  ];
  ({double minX, double maxX, double minY, double maxY}) extent(double zoom, List<FitMark> points) {
    final world = 512 * math.pow(2, zoom).toDouble();
    var minX = double.infinity, maxX = -double.infinity, minY = double.infinity, maxY = -double.infinity;
    for (final p in points) {
      final px = x(p.lon) * world, py = y(p.lat) * world;
      minX = math.min(minX, px - p.left);
      maxX = math.max(maxX, px + p.right);
      minY = math.min(minY, py - p.up);
      maxY = math.max(maxY, py + p.down);
    }
    return (minX: minX, maxX: maxX, minY: minY, maxY: maxY);
  }

  bool fits(double zoom) {
    final e = extent(zoom, all);
    return e.maxX - e.minX <= roomW + 1e-6 && e.maxY - e.minY <= roomH + 1e-6;
  }

  var zoom = boxZoom;
  var points = all;
  if (marks.isNotEmpty && !fits(zoom)) {
    // 배율이 오를수록 차지하는 폭이 늘어나므로 반으로 나눠 찾는다
    var lo = minZoom, hi = boxZoom;
    for (var i = 0; i < 40; i++) {
      final mid = (lo + hi) / 2;
      if (fits(mid)) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    zoom = lo;
    // 이름표가 보이지 않는 배율까지 내려가면 이름표를 셈에서 빼고, 이름표가 아직 안 보이는 배율 안에서 상자에 맞춘다
    if (marksMinZoom != null && zoom < marksMinZoom) {
      zoom = math.max(zoom, math.min(boxZoom, marksMinZoom - 0.1));
      points = all.skip(marks.length).toList();
    }
  }
  // 차지하는 범위(상자, 이름표가 있으면 이름표까지)의 가운데를 여백 안쪽 가운데에 둔다. 지도 가운데는 그만큼 반대로 옮긴 자리다
  final world = 512 * math.pow(2, zoom);
  final e = extent(zoom, points);
  final cx = (e.minX + e.maxX) / 2 / world - (left - right) / 2 / world;
  final cy = (e.minY + e.maxY) / 2 / world - (top - bottom) / 2 / world;
  return (lat: lat(cy), lon: cx * 360 - 180, zoom: zoom);
}

/// 지도 위 한 점과, 그 점에 붙어 화면 포인트로 그려지는 것(역 이름표)이 점에서 위·아래·왼쪽·오른쪽으로 차지하는 폭
typedef FitMark = ({double lat, double lon, double left, double right, double up, double down});

double _sinh(double v) => (math.exp(v) - math.exp(-v)) / 2;
