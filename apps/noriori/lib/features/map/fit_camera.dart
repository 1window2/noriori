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
  final dx = (_mx(east) - _mx(west)).abs();
  final dy = (_my(south) - _my(north)).abs();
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
      final px = _mx(p.lon) * world, py = _my(p.lat) * world;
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
  return (lat: _lat(cy), lon: cx * 360 - 180, zoom: zoom);
}

/// 지도 위 한 점과, 그 점에 붙어 화면 포인트로 그려지는 것(역 이름표)이 점에서 위·아래·왼쪽·오른쪽으로 차지하는 폭
typedef FitMark = ({double lat, double lon, double left, double right, double up, double down});

double _sinh(double v) => (math.exp(v) - math.exp(-v)) / 2;

/// 경위도 상자(남·서·북·동, 도).
typedef GeoBox = ({double south, double west, double north, double east});

/// 일본 전체. 첫 화면과 전국 보기 단추는 빈 바다 대신 이 범위에 꽉 맞춘다.
const japanFitBox = (south: 30.4, west: 128.9, north: 45.6, east: 145.9);

/// 지도 가운데가 머물 수 있는 상자 (DESIGN §7.2 이동 범위). 일본 땅 끝(与那国 122.93E·南鳥島 153.99E·波照間 24.05N·宗谷 45.52N)에
/// 0.4도 남짓을 더했다. 이 밖으로 밀면 중국·태평양 한가운데라 일본이 화면에서 사라진다
const cameraCenterBox = (south: 23.5, west: 122.5, north: 46.0, east: 154.1);

/// 이동 범위 보정이 도는 배율 상한. 이보다 가까이 보면 일본 땅만 보여 보정할 일이 없다
const nudgeMaxZoom = 8.0;

/// 손을 뗀 화면에 일본 땅 상자가 가로·세로 이만큼(포인트) 걸쳐 있으면 그대로 둔다
const nudgeMinOverlap = 6.0;

/// 되돌릴 때 가장 가까운 일본 땅 상자를 화면 안으로 들이는 깊이(포인트)
const nudgeInset = 24.0;

/// 경도·위도를 세계 폭 1로 본 웹 메르카토르 자리로 바꾼다. [_lat]은 그 거꾸로다
double _mx(double lon) => (lon + 180) / 360;
double _my(double lat) {
  final r = lat * math.pi / 180;
  return (1 - math.log(math.tan(r) + 1 / math.cos(r)) / math.pi) / 2;
}

double _lat(double y) => math.atan(_sinh(math.pi * (1 - 2 * y))) * 180 / math.pi;

/// 일본 전체([japanFitBox])를 여백 안에 꽉 맞추는 배율. 하한 없이 구한다
double fitJapanZoom({
  required double width,
  required double height,
  required double left,
  required double top,
  required double right,
  required double bottom,
}) => fitCamera(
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
  minZoom: 0,
  maxZoom: 22,
).zoom;

/// 지도의 이동 범위와 최소 배율 (DESIGN §7.2 이동 범위).
///
/// 최소 배율은 전국 보기보다 0.5 멀리까지다(3.0~4.5). 일본이 점처럼 작아지지 않고, 전국 보기에서 조금은 물러날 수 있다.
/// Android는 지도 가운데를 [cameraCenterBox] 안에 묶는다. iOS(MapLibre `maximumScreenBounds`)는 화면 전체를 상자 안에 묶으므로
/// 최소 배율에서의 화면 반폭·반높이만큼 넓힌 상자를 넘긴다. 그래야 두 플랫폼에서 가운데가 같은 범위를 다닌다.
/// 지도 크기가 바뀌면(회전·분할 화면) 다시 구한다
({double minZoom, GeoBox target}) cameraLimits({
  required double width,
  required double height,
  required double left,
  required double top,
  required double right,
  required double bottom,
  required bool ios,
}) {
  final fit = fitJapanZoom(width: width, height: height, left: left, top: top, right: right, bottom: bottom);
  final minZoom = (fit - 0.5).clamp(3.0, 4.5).toDouble();
  if (!ios) return (minZoom: minZoom, target: cameraCenterBox);
  final world = 512 * math.pow(2, minZoom);
  final halfX = width / 2 / world, halfY = height / 2 / world;
  const c = cameraCenterBox;
  return (
    minZoom: minZoom,
    target: (
      south: _lat(_my(c.south) + halfY).clamp(-85.0, 85.0).toDouble(),
      west: (c.west - halfX * 360).clamp(-179.9, 179.9).toDouble(),
      north: _lat(_my(c.north) - halfY).clamp(-85.0, 85.0).toDouble(),
      east: (c.east + halfX * 360).clamp(-179.9, 179.9).toDouble(),
    ),
  );
}

/// 이 배율 아래(넓게 본 지도)는 일본 땅이 가시 띠 안에 눈에 띄게 남아야 한다([nudgeWideVisible]).
/// 그 위(z6.5~8)는 오키나와·요나구니·센카쿠·홋카이도 끝·오가사와라를 확대해 둘러보는 배율이라 [nudgeMinOverlap]만 본다
const nudgeWideZoom = 6.5;

/// 넓게 본 지도에서 한 땅 무리가 가시 띠 안에 보여야 하는 크기(포인트). 보이는 조각들의 테두리가 가로·세로 이만큼,
/// 보이는 넓이가 이 정사각형의 반 넘게여야 통과다. 무리가 이보다 작으면 무리 전체가 보여야 하고, 그래도 [nudgeMinOverlap]보다는 커야 한다
/// (z4의 南鳥島처럼 1pt도 안 되는 섬만 남은 빈 바다, 本州가 검색·칩·알림 띠 뒤에 띠처럼 걸친 화면은 통과가 아니다)
const nudgeWideVisible = 56.0;

/// 넓게 본 지도에서 작은 무리라도 띠 안에 이만큼(포인트², 12pt 정사각형) 넘는 땅이 보여야 한다.
/// z3의 小笠原·硫黄島처럼 화면에서 붙어 한 무리가 된 1~2pt 점 몇 개는 테두리가 커도 빈 바다다
const nudgeWideMinArea = 144.0;

/// 넓게 본 지도에서 되돌릴 때 고른 땅 상자의 가까운 끝을 띠 끝에서 이만큼(포인트) 안으로 들인다. [nudgeWideVisible]보다 깊다
const nudgeWideInset = 72.0;

/// 넓게 본 지도에서 화면에서 이만큼(포인트) 안으로 붙은 땅 상자는 한 무리다. 큰 섬의 1도 칸들과 류큐·이즈처럼 띄엄띄엄 이어진 섬줄이 한 무리가 된다
const nudgeGroupGap = 24.0;

/// 위도 [lat]의 점이 지도 아래쪽 [bottom](패널과 여유)에 가렸으면 그 위 끝에 오게 하는 지도 가운데의 위도. 가리지 않았으면 null이다.
/// 화면 밖에 있는 점은 가린 것이 아니라 사용자가 다른 데를 보는 것이라 그대로 둔다. 배율은 바꾸지 않는다.
double? revealTarget({required double lat, required double center, required double zoom, required double height, required double bottom}) {
  final world = 512 * math.pow(2, zoom).toDouble();
  final cy = _my(center) * world;
  final y = _my(lat) * world - cy + height / 2;
  final edge = height - bottom;
  if (edge <= 0 || y <= edge || y > height) return null;
  return _lat((cy + y - edge) / world);
}

/// 점 ([lat], [lon])이 지도에서 아래쪽 [bottom]을 뺀 곳 안에 보이는가.
bool pointShown({
  required double lat,
  required double lon,
  required double centerLat,
  required double centerLon,
  required double zoom,
  required double width,
  required double height,
  required double bottom,
}) {
  final world = 512 * math.pow(2, zoom).toDouble();
  final x = (lon - centerLon) / 360 * world + width / 2;
  final y = (_my(lat) - _my(centerLat)) * world + height / 2;
  return x >= 0 && x <= width && y >= 0 && y <= height - bottom;
}

/// 손을 뗀 지도에 일본 땅이 보이는지 보고, 안 보이면 지금 배율 그대로 가장 가까운 땅 상자를 화면에 들이는 가운데를 돌려준다.
/// 그대로 두면 null이다. 지도 가시 띠는 위 [top](검색·칩·알림 띠 아래 끝)부터 아래 [bottom](시트 높이)을 뺀 곳까지, 가로는 지도 폭 전체다.
/// [nudgeMaxZoom] 이상이면 보지 않는다.
///
/// - [nudgeWideZoom] 아래(넓게 본 지도): 가로는 오른쪽 아래 떠 있는 단추 줄([right])을 뺀다. 화면에서 [nudgeGroupGap] 안으로 붙은 상자를 한 무리로 보고,
///   한 무리가 띠 안에 가로·세로 [nudgeWideVisible]와 그 정사각형 반의 넓이(무리가 더 작으면 무리 전체, 적어도 가로·세로 [nudgeMinOverlap]·넓이 [nudgeWideMinArea]) 넘게 보이면 통과다.
///   아니면 상자마다 가까운 끝이 띠 끝에서 [nudgeWideInset] 안으로 들어오는 이동을 구해, 옮긴 자리가 통과인 것 가운데 가장 짧은 것을 고른다.
/// - 그 위(z6.5~8): 땅 상자 하나라도 띠와 가로·세로 모두 [nudgeMinOverlap] 넘게 겹치면 통과다. 아니면 가장 가까운 상자를
///   [nudgeInset](상자가 더 작으면 상자 전체)만큼 들이는 최소 이동이다.
///
/// 1포인트도 안 되는 이동은 하지 않는다
({double lat, double lon})? japanNudge({
  required double lat,
  required double lon,
  required double zoom,
  required double width,
  required double height,
  required double top,
  required double bottom,
  required List<GeoBox> boxes,
  double right = 0,
}) {
  if (zoom >= nudgeMaxZoom || boxes.isEmpty) return null;
  final wide = zoom < nudgeWideZoom;
  final bandTop = top, bandBottom = height - bottom;
  final bandRight = wide ? width - right : width;
  final inset = wide ? nudgeWideInset : nudgeInset;
  // 띠가 들일 깊이보다 좁으면(가로 화면의 휴대폰에서 시트를 올린 때) 보정하지 않는다
  if (bandBottom - bandTop < inset * 2 || bandRight < inset * 2) return null;
  final world = 512 * math.pow(2, zoom).toDouble();
  final cx = _mx(lon) * world, cy = _my(lat) * world;
  // 화면 좌표: 지도 가운데가 (width/2, height/2)
  double sx(double lon) => _mx(lon) * world - cx + width / 2;
  double sy(double lat) => _my(lat) * world - cy + height / 2;
  final x0s = [for (final b in boxes) sx(b.west)], x1s = [for (final b in boxes) sx(b.east)];
  final y0s = [for (final b in boxes) sy(b.north)], y1s = [for (final b in boxes) sy(b.south)];
  double overlap(double a0, double a1, double b0, double b1) => math.min(a1, b1) - math.max(a0, b0);

  ({double lat, double lon})? to(double dx, double dy) {
    if (math.sqrt(dx * dx + dy * dy) < 1) return null;
    // 상자를 (dx, dy) 옮기려면 지도 가운데는 반대로 옮긴다
    final nx = (cx - dx) / world, ny = (cy - dy) / world;
    return (lat: _lat(ny), lon: nx * 360 - 180);
  }

  if (!wide) {
    // 상자를 띠 안으로 depth만큼 들이려면 상자가 움직여야 하는 양(+는 오른쪽·아래)
    double need(double a0, double a1, double b0, double b1) {
      final depth = math.min(nudgeInset, math.min(a1 - a0, b1 - b0));
      if (overlap(a0, a1, b0, b1) >= depth) return 0;
      return a1 < b0 + depth ? b0 + depth - a1 : -(a0 - (b1 - depth));
    }

    double? bestLength;
    var best = (0.0, 0.0);
    for (var i = 0; i < boxes.length; i++) {
      if (overlap(x0s[i], x1s[i], 0, width) >= nudgeMinOverlap && overlap(y0s[i], y1s[i], bandTop, bandBottom) >= nudgeMinOverlap) return null;
      final dx = need(x0s[i], x1s[i], 0, width), dy = need(y0s[i], y1s[i], bandTop, bandBottom);
      final length = math.sqrt(dx * dx + dy * dy);
      if (bestLength == null || length < bestLength) {
        bestLength = length;
        best = (dx, dy);
      }
    }
    return to(best.$1, best.$2);
  }

  // 넓게 본 지도: 화면에서 붙은 상자를 무리로 묶고, 무리마다 온 크기·넓이와 (dx, dy) 옮긴 화면에서 띠 안에 보이는 조각들의 테두리·넓이를 견준다
  final n = boxes.length;
  final parent = List<int>.generate(n, (i) => i);
  int find(int i) {
    while (parent[i] != i) {
      i = parent[i] = parent[parent[i]];
    }
    return i;
  }

  for (var i = 0; i < n; i++) {
    for (var j = i + 1; j < n; j++) {
      if (x0s[i] <= x1s[j] + nudgeGroupGap &&
          x0s[j] <= x1s[i] + nudgeGroupGap &&
          y0s[i] <= y1s[j] + nudgeGroupGap &&
          y0s[j] <= y1s[i] + nudgeGroupGap) {
        parent[find(i)] = find(j);
      }
    }
  }
  final group = [for (var i = 0; i < n; i++) find(i)];
  // 무리마다 [왼, 오른, 위, 아래, 넓이]
  List<double> blank() => List<double>.filled(n * 5, double.nan);
  void add(List<double> into, int g, double l, double r, double t, double b) {
    final c = g * 5;
    if (into[c].isNaN) {
      into.setAll(c, [l, r, t, b, (r - l) * (b - t)]);
    } else {
      into[c] = math.min(into[c], l);
      into[c + 1] = math.max(into[c + 1], r);
      into[c + 2] = math.min(into[c + 2], t);
      into[c + 3] = math.max(into[c + 3], b);
      into[c + 4] += (r - l) * (b - t);
    }
  }

  final full = blank();
  for (var i = 0; i < n; i++) {
    add(full, group[i], x0s[i], x1s[i], y0s[i], y1s[i]);
  }
  final vis = blank();
  bool visible(double dx, double dy) {
    vis.fillRange(0, vis.length, double.nan);
    for (var i = 0; i < n; i++) {
      final l = math.max(x0s[i] + dx, 0.0), r = math.min(x1s[i] + dx, bandRight);
      final t = math.max(y0s[i] + dy, bandTop), b = math.min(y1s[i] + dy, bandBottom);
      if (r > l && b > t) add(vis, group[i], l, r, t, b);
    }
    for (var c = 0; c < vis.length; c += 5) {
      if (vis[c].isNaN) continue;
      final needW = math.max(nudgeMinOverlap, math.min(nudgeWideVisible, full[c + 1] - full[c]));
      final needH = math.max(nudgeMinOverlap, math.min(nudgeWideVisible, full[c + 3] - full[c + 2]));
      final needArea = math.max(nudgeWideMinArea, math.min(nudgeWideVisible * nudgeWideVisible / 2, full[c + 4]));
      if (vis[c + 1] - vis[c] >= needW && vis[c + 3] - vis[c + 2] >= needH && vis[c + 4] >= needArea) return true;
    }
    return false;
  }

  if (visible(0, 0)) return null;
  // 상자의 가까운 끝이 띠 끝에서 inset 안으로 들어오는 이동(+는 오른쪽·아래). 띠 가운데쯤에 있으면 옮기지 않는다
  double need(double a0, double a1, double b0, double b1) {
    if (a1 < b0 + inset) return b0 + inset - a1;
    if (a0 > b1 - inset) return b1 - inset - a0;
    return 0;
  }

  double? passLength, anyLength;
  var pass = (0.0, 0.0), any = (0.0, 0.0);
  for (var i = 0; i < n; i++) {
    final dx = need(x0s[i], x1s[i], 0, bandRight), dy = need(y0s[i], y1s[i], bandTop, bandBottom);
    final length = math.sqrt(dx * dx + dy * dy);
    if (anyLength == null || length < anyLength) {
      anyLength = length;
      any = (dx, dy);
    }
    if ((passLength == null || length < passLength) && visible(dx, dy)) {
      passLength = length;
      pass = (dx, dy);
    }
  }
  final best = passLength != null ? pass : any;
  return to(best.$1, best.$2);
}
