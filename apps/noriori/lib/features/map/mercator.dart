import 'dart:math' as math;
import 'dart:ui' show Offset, Size;

// 웹 메르카토르 셈 (지도 엔진과 같은 도법). 경위도를 세계의 폭·높이를 1로 본 자리로 바꾸고, 돌리거나 기울이지 않는 지도의 화면 점을 구한다.

/// 배율 0에서 세계의 폭(dp). MapLibre의 타일은 512 dp다.
const worldTile = 512;

/// 배율 [zoom]에서 세계의 폭(dp).
double worldSize(double zoom) => worldTile * math.pow(2, zoom).toDouble();

/// 경도의 자리. 서쪽 끝이 0이다.
double mercatorX(double lon) => (lon + 180) / 360;

/// 위도의 자리. 북쪽 끝이 0이다. [latitudeAt]이 그 거꾸로다.
double mercatorY(double lat) {
  final r = lat * math.pi / 180;
  return (1 - math.log(math.tan(r) + 1 / math.cos(r)) / math.pi) / 2;
}

double longitudeAt(double x) => x * 360 - 180;

double latitudeAt(double y) => math.atan(_sinh(math.pi * (1 - 2 * y))) * 180 / math.pi;

double _sinh(double v) => (math.exp(v) - math.exp(-v)) / 2;

/// 가운데와 배율이 [camera]이고 크기가 [size]인 지도에서 그 자리가 놓이는 화면의 점.
Offset screenPoint(double lat, double lon, ({double lat, double lon, double zoom}) camera, Size size) =>
    size.center(Offset.zero) +
    Offset(mercatorX(lon) - mercatorX(camera.lon), mercatorY(lat) - mercatorY(camera.lat)) * worldSize(camera.zoom);
