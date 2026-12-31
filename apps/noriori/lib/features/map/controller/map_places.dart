import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/session_providers.dart';

/// 지도 화면이 팩에서 읽는 자리 정보. 화면은 저장소 객체를 직접 들지 않는다 (ARCHITECTURE §2.2).
/// 승강장 노드 → 환승역([stationHubsProvider])은 기록의 환승역 방문 토글도 쓰므로 앱 공용(session_providers.dart)에 있다.
final mapPlacesProvider = Provider<MapPlaces>(MapPlaces.new);

final class MapPlaces {
  const MapPlaces(this._ref);

  final Ref _ref;

  /// 역 좌표의 범위. 좌표가 없는 역은 뺀다.
  Future<({double south, double west, double north, double east})?> boundsOf(Iterable<String> nodes) =>
      _ref.read(packReaderProvider).boundsOf(nodes);

  /// 역 좌표와 지금 언어의 역 이름. 좌표가 없는 역은 뺀다. 단독 보기를 맞출 때 끝 역 이름표 폭을 재고 저배율 이름표에도 쓴다 (F5 2026-12-07, 10-2회차 A2)
  Future<List<({String node, double lat, double lon, String name})>> labelled(Iterable<String> nodes) async {
    final reader = _ref.read(packReaderProvider);
    final at = await reader.nodePositions(nodes);
    final names = await reader.nodeNames(at.keys);
    return [for (final MapEntry(:key, :value) in at.entries) (node: key, lat: value.$1, lon: value.$2, name: names[key] ?? '')];
  }

  /// 지금 언어의 역 이름. [date]를 주면 그날의 이름이다.
  Future<Map<String, String>> namesOf(Iterable<String> nodes, {String? date}) => _ref.read(packReaderProvider).nodeNames(nodes, date: date);

  /// 역 하나의 좌표 (위도, 경도). 없으면 null이다.
  Future<(double, double)?> positionOf(String node) async =>
      (await _ref.read(packReaderProvider).nodePositions([node]))[node];
}
