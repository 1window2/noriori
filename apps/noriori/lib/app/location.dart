import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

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

/// 지금 위치. 기기 밖으로 나가지 않는다 (DESIGN §7). 시험에서 바꿔 끼운다.
abstract interface class LocationSource {
  /// 처음 부를 때 권한을 묻는다.
  Future<LocationResult> current();

  /// 앱 설정을 연다(영구 거절일 때).
  Future<void> openAppSettings();

  /// 기기의 위치 설정을 연다(위치 서비스가 꺼졌을 때).
  Future<void> openLocationSettings();
}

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
    final at = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.low, timeLimit: Duration(seconds: 15)),
    );
    return LocationOk(at.latitude, at.longitude);
  }

  @override
  Future<void> openAppSettings() => Geolocator.openAppSettings();

  @override
  Future<void> openLocationSettings() => Geolocator.openLocationSettings();
}

final locationProvider = Provider<LocationSource>((ref) => const DeviceLocation());
