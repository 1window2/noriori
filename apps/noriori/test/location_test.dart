import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:noriori/app/location.dart';

/// 정해 둔 답을 주는 위치 기능.
final class _Geolocator extends GeolocatorPlatform {
  _Geolocator({this.on = true, this.permission = LocationPermission.whileInUse, this.error, this.last, this.lastError});

  final bool on;
  final LocationPermission permission;
  final Object? error;
  final Position? last;
  final Object? lastError;
  Duration? limit;

  @override
  Future<bool> isLocationServiceEnabled() async => on;

  @override
  Future<LocationPermission> checkPermission() async => permission;

  @override
  Future<LocationPermission> requestPermission() async => permission;

  @override
  Future<Position> getCurrentPosition({LocationSettings? locationSettings}) async {
    limit = locationSettings?.timeLimit;
    if (error case final error?) throw error;
    return _at(35);
  }

  @override
  Future<Position?> getLastKnownPosition({bool forceLocationManager = false}) async {
    if (lastError case final error?) throw error;
    return last;
  }
}

Position _at(double lat) => Position(
      latitude: lat,
      longitude: 139,
      timestamp: DateTime.utc(2026),
      accuracy: 1,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: 0,
      speedAccuracy: 0,
    );

/// 지금 위치를 얻지 못한 까닭을 가린다. 시간 초과를 권한 거절로 알리지 않는다.
void main() {
  final before = GeolocatorPlatform.instance;
  tearDown(() => GeolocatorPlatform.instance = before);

  Future<LocationResult> read(_Geolocator fake) {
    GeolocatorPlatform.instance = fake;
    return const DeviceLocation().current();
  }

  test('찾으면 그 위치다. 15초까지만 기다린다', () async {
    final fake = _Geolocator();
    expect(await read(fake), isA<LocationOk>().having((at) => at.lat, 'lat', 35));
    expect(fake.limit, locationWait);
    expect(locationWait, const Duration(seconds: 15));
  });

  test('시간 초과와 그 밖의 실패는 권한 거절이 아니라 찾지 못한 것이다', () async {
    expect(await read(_Geolocator(error: TimeoutException('늦음', locationWait))), isA<LocationUnavailable>());
    expect(await read(_Geolocator(error: const PositionUpdateException('신호 없음'))), isA<LocationUnavailable>());
  });

  test('찾지 못했어도 마지막으로 알던 위치가 있으면 그것을 쓴다', () async {
    expect(await read(_Geolocator(error: TimeoutException('늦음'), last: _at(43))), isA<LocationOk>().having((at) => at.lat, 'lat', 43));
  });

  test('마지막 위치를 읽다가 던져도 새지 않고 까닭대로 답한다', () async {
    Future<LocationResult> fail(Object error) => read(_Geolocator(error: TimeoutException('늦음'), lastError: error));
    expect(await fail(StateError('기기 오류')), isA<LocationUnavailable>());
    expect(await fail(const PermissionDeniedException('도중에 거뒀다')), isA<LocationDenied>());
    expect(await fail(const LocationServiceDisabledException()), isA<LocationServiceOff>());
  });

  test('거절·영구 거절·꺼짐은 저마다 다르다', () async {
    expect(await read(_Geolocator(permission: LocationPermission.denied)), isA<LocationDenied>());
    expect(await read(_Geolocator(permission: LocationPermission.deniedForever)), isA<LocationDeniedForever>());
    expect(await read(_Geolocator(on: false)), isA<LocationServiceOff>());
    expect(await read(_Geolocator(error: const LocationServiceDisabledException())), isA<LocationServiceOff>());
    expect(await read(_Geolocator(error: const PermissionDeniedException('도중에 거뒀다'))), isA<LocationDenied>());
  });
}
