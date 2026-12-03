import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/session_providers.dart';

/// 지도 화면이 팩에서 읽는 자리 정보. 화면은 저장소 객체를 직접 들지 않는다 (ARCHITECTURE §2.2).
final mapPlacesProvider = Provider<MapPlaces>(MapPlaces.new);

final class MapPlaces {
  const MapPlaces(this._ref);

  final Ref _ref;

  /// 승강장 노드가 속한 환승역.
  Future<Map<String, String>> stationHubs() => _ref.read(packReaderProvider).stationHubs();

  /// 역 좌표의 범위. 좌표가 없는 역은 뺀다.
  Future<({double south, double west, double north, double east})?> boundsOf(Iterable<String> nodes) =>
      _ref.read(packReaderProvider).boundsOf(nodes);

  /// 역 하나의 좌표 (위도, 경도). 없으면 null이다.
  Future<(double, double)?> positionOf(String node) async =>
      (await _ref.read(packReaderProvider).nodePositions([node]))[node];
}
