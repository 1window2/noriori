import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import 'log.dart';

/// 위치를 얻은 결과. 권한 거절과 영구 거절, 위치 서비스 꺼짐을 나눠 알려 주어야 화면이 맞는 설정으로 보낼 수 있다 (14회차)
sealed class LocationResult {
  const LocationResult();
}

/// 위치를 얻었다.
final class LocationOk extends LocationResult {
  const LocationOk(this.lat, this.lon);

  final double lat;
  final double lon;
}

/// 이번에 권한을 거절했다. 다음에 다시 물을 수 있다.
final class LocationDenied extends LocationResult {
  const LocationDenied();
}

/// 다시 묻지 않게 거절했다. 앱 설정에서만 켤 수 있다.
final class LocationDeniedForever extends LocationResult {
  const LocationDeniedForever();
}

/// 기기의 위치 서비스가 꺼져 있다.
final class LocationServiceOff extends LocationResult {
  const LocationServiceOff();
}

/// 권한은 있는데 위치를 찾지 못했다(시간 초과, 실내). 다시 해 볼 수 있다.
final class LocationUnavailable extends LocationResult {
  const LocationUnavailable();
}

/// 지금 위치. 기기 밖으로 나가지 않는다 (DESIGN §7). 시험에서 바꿔 끼운다.
abstract interface class LocationSource {
  /// 처음 부를 때 권한을 묻는다.
  Future<LocationResult> current();

  /// 앱 설정을 연다(영구 거절일 때). 열지 못했으면 false다.
  Future<bool> openAppSettings();

  /// 기기의 위치 설정을 연다(위치 서비스가 꺼졌을 때). 열지 못했으면 false다.
  Future<bool> openLocationSettings();
}

/// 위치를 찾는 데 기다리는 시간.
const locationWait = Duration(seconds: 15);

final class DeviceLocation implements LocationSource {
  const DeviceLocation();

  @override
  Future<LocationResult> current() async {
    if (!await Geolocator.isLocationServiceEnabled()) return const LocationServiceOff();
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
    if (permission == LocationPermission.deniedForever) return const LocationDeniedForever();
    if (permission == LocationPermission.denied) return const LocationDenied();
    // 반경 50km를 보는 데 정밀한 위치는 필요 없다
    try {
      final at = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.low, timeLimit: locationWait),
      );
      return LocationOk(at.latitude, at.longitude);
    } on LocationServiceDisabledException {
      return const LocationServiceOff();
    } on PermissionDeniedException {
      return const LocationDenied();
    } on Object catch (error) {
      logFailure('지금 위치 실패', error);
    }
    // 신호가 약하면 마지막으로 알던 위치라도 쓴다. 그사이 권한이나 위치 서비스가 꺼지면 이것도 던진다
    try {
      final last = await Geolocator.getLastKnownPosition();
      return last == null ? const LocationUnavailable() : LocationOk(last.latitude, last.longitude);
    } on LocationServiceDisabledException {
      return const LocationServiceOff();
    } on PermissionDeniedException {
      return const LocationDenied();
    } on Object catch (error) {
      logFailure('마지막 위치 실패', error);
      return const LocationUnavailable();
    }
  }

  @override
  Future<bool> openAppSettings() => Geolocator.openAppSettings();

  @override
  Future<bool> openLocationSettings() => Geolocator.openLocationSettings();
}

final locationProvider = Provider<LocationSource>((ref) => const DeviceLocation());
