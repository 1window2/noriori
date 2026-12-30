import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

// 지도 엔진 없이 지도 화면을 띄우는 준비물. 시험 파일이 아니다.

/// 만들어진 가짜 지도들. 다시 만들면 뒤에 붙는다
final fakeMaps = <FakeMap>[];

/// 이 시험 동안 지도 엔진을 가짜로 바꾼다
void useFakeMap() {
  final original = MapLibrePlatform.createInstance;
  fakeMaps.clear();
  MapLibrePlatform.createInstance = () {
    final map = FakeMap();
    fakeMaps.add(map);
    return map;
  };
  addTearDown(() {
    MapLibrePlatform.createInstance = original;
    fakeMaps.clear();
  });
}

/// 부른 것을 적어 두는 지도. 치운 뒤에 부르면 실제 채널처럼 [MissingPluginException]을 던진다
final class FakeMap extends MapLibrePlatform {
  /// 지도를 만들 때 받은 값
  late Map<String, dynamic> created;

  /// 만든 뒤 바뀐 값
  final updates = <Map<String, dynamic>>[];
  final filters = <String, Object?>{};
  final visible = <String, bool>{};
  final images = <String>[];

  /// 층마다 마지막으로 보낸 속성
  final properties = <String, Map<String, dynamic>>{};

  /// 출처마다 마지막으로 채운 GeoJSON
  final sources = <String, Map<String, dynamic>>{};

  /// 누른 자리에서 물은 층들. 물은 차례다
  final asked = <List<String>>[];

  /// 이 층에 보내는 필터는 실패한다
  final broken = <String>{};

  /// 이 층의 보임·속성, 이 출처, 이 그림은 보내도 실패한다
  final refused = <String>{};

  /// 앞으로 이만큼의 [addImage]가 실패한다
  int imageFailures = 0;

  /// 그림을 올리고 출처를 채운 차례
  final fed = <String>[];

  /// 층에 보낸 보임과 필터. 보낸 차례다
  final sent = <(String layer, Object? value)>[];
  final moves = <Object?>[];
  bool gone = false;

  /// 다음 [addImage]가 이것이 끝날 때까지 기다린다
  Completer<void>? imageGate;

  /// 다음 [setFilter]가 이것이 끝날 때까지 기다린다. 느린 지도 엔진이다
  Completer<void>? filterGate;

  /// 다음 [animateCamera]가 이것이 끝날 때까지 기다린다. 움직이는 중이다
  Completer<void>? animateGate;

  /// 다음 [getVisibleRegion]이 이것이 끝날 때까지 기다린다
  Completer<void>? regionGate;

  /// [queryCameraPosition]이 돌려주는 실제 자리
  CameraPosition? camera;

  bool _shown = false;

  /// 스타일이 다 올라왔다고 알린다
  void styleLoaded() => onMapStyleLoadedPlatform(null);

  Future<void> _call() async {
    if (gone) throw MissingPluginException('지도가 닫혔다');
  }

  void _refuse(String id) {
    if (refused.contains(id)) throw PlatformException(code: 'layer', message: id);
  }

  @override
  Widget buildView(
    Map<String, dynamic> creationParams,
    void Function(int) onPlatformViewCreated,
    Set<Factory<OneSequenceGestureRecognizer>>? gestureRecognizers,
  ) {
    if (!_shown) {
      _shown = true;
      created = creationParams;
      WidgetsBinding.instance.addPostFrameCallback((_) => onPlatformViewCreated(0));
    }
    // 실제 지도처럼 손길을 받는다
    return const ColoredBox(key: ValueKey('fake-map'), color: Color(0x00000000), child: SizedBox.expand());
  }

  @override
  Future<void> initPlatform(int id) => _call();

  @override
  void dispose() {
    gone = true;
    super.dispose();
  }

  @override
  Future<CameraPosition?> updateMapOptions(Map<String, dynamic> optionsUpdate) async {
    await _call();
    updates.add(optionsUpdate);
    return null;
  }

  @override
  Future<bool?> moveCamera(CameraUpdate cameraUpdate) async {
    await _call();
    moves.add(cameraUpdate.toJson());
    return true;
  }

  @override
  Future<bool?> animateCamera(CameraUpdate cameraUpdate, {Duration? duration}) async {
    final moved = moveCamera(cameraUpdate);
    if (animateGate case final gate?) await gate.future;
    return moved;
  }

  @override
  Future<CameraPosition?> queryCameraPosition() async {
    await _call();
    return camera;
  }

  @override
  Future<LatLngBounds> getVisibleRegion() async {
    await _call();
    if (regionGate case final gate?) await gate.future;
    return LatLngBounds(southwest: const LatLng(30, 128), northeast: const LatLng(46, 146));
  }

  @override
  Future<void> addImage(String name, Uint8List bytes, [bool sdf = false]) async {
    await _call();
    if (imageGate case final gate?) await gate.future;
    await _call();
    _refuse(name);
    if (imageFailures > 0) {
      imageFailures--;
      throw PlatformException(code: 'image', message: name);
    }
    images.add(name);
    fed.add(name);
  }

  @override
  Future<void> setFilter(String layerId, dynamic filter) async {
    await _call();
    if (filterGate case final gate?) await gate.future;
    if (broken.contains(layerId)) throw PlatformException(code: 'layer', message: layerId);
    filters[layerId] = filter;
    sent.add((layerId, filter));
  }

  @override
  Future<void> setLayerVisibility(String layerId, bool visible) async {
    await _call();
    _refuse(layerId);
    this.visible[layerId] = visible;
    sent.add((layerId, visible));
  }

  @override
  Future<void> setLayerProperties(String layerId, Map<String, dynamic> properties) async {
    await _call();
    _refuse(layerId);
    this.properties[layerId] = properties;
  }

  @override
  Future<void> setGeoJsonSource(String sourceId, Map<String, dynamic> geojson) async {
    await _call();
    _refuse(sourceId);
    sources[sourceId] = geojson;
    fed.add(sourceId);
  }

  /// 층 → 누른 자리에서 찾히는 것. 물은 층 차례대로 돌려준다
  Map<String, List<Object?>> features = const {};

  @override
  Future<List<dynamic>> queryRenderedFeaturesInRect(Rect rect, List<String> layerIds, String? filter) async {
    await _call();
    asked.add(layerIds);
    return [for (final layer in layerIds) ...?features[layer]];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => _call();
}
