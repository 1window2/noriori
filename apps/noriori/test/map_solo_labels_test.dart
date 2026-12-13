import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/theme/tokens.dart';
import 'package:noriori/features/map/map_style.dart';

/// 노선 단독 보기의 역 이름표 (10-2회차 A2). 전국 지도의 배율 규칙(DESIGN §7.2: 환승역 z9.5, 일반역 z12, 폐역 z13)은 그대로이고,
/// 단독 보기 전용 층만 z5부터 이름을 단다(폐역 포함).
void main() {
  List<Map<String, Object?>> layersOf({String? osm}) => [
        for (final layer in (jsonDecode(railStyle(tiles: 'rail.pmtiles', osmTiles: osm, tokens: AppTokens.light)) as Map)['layers'] as List)
          layer as Map<String, Object?>,
      ];
  Map<String, Object?> layer(List<Map<String, Object?>> layers, String id) => layers.firstWhere((l) => l['id'] == id);
  String json(Object value) => jsonEncode(value);

  const closedGate = ['any', ['!=', ['get', 'closed'], 1], ['>=', ['zoom'], 13]];
  const normalGate = ['any', ['==', ['get', 'closed'], 1], ['==', ['get', 'hub'], 1], ['>=', ['zoom'], 12]];

  group('전국 지도의 이름 층은 DESIGN §7.2 그대로다', () {
    test('역·환승역 이름 층은 z9.5부터, 일반역 z12·폐역 z13 문턱이 필터에 있다', () {
      final layers = layersOf();
      expect(stationLabelMinZoom, 9.5);
      expect(layer(layers, stationNameLayer)['minzoom'], stationLabelMinZoom);
      expect(layer(layers, hubNameLayer)['minzoom'], stationLabelMinZoom);
      final station = json(layer(layers, stationNameLayer)['filter']!);
      expect(station, contains(json(closedGate)));
      expect(station, contains(json(normalGate)));
      expect(json(layer(layers, hubNameLayer)['filter']!), contains(json(closedGate)));
    });

    test('지도 화면이 보내는 전국 지도 필터도 문턱을 지킨다', () {
      final station = json(stationNameFilter(showClosed: true, ridden: const {1, 2}, year: 1980));
      expect(station, contains(json(closedGate)));
      expect(station, contains(json(normalGate)));
      expect(json(transferFilter(showClosed: true, names: true)), contains(json(closedGate)));
      expect(json(transferFilter(showClosed: true, hubs: const {'sh_a'}, names: true)), contains(json(closedGate)));
    });
  });

  group('단독 보기 이름 층', () {
    test('저배율(z5~z10 미만)은 GeoJSON 층, z10부터는 타일 단독 층이 이어받는다', () {
      final style = jsonDecode(railStyle(tiles: 'rail.pmtiles', osmTiles: 'rail-osm.pmtiles', tokens: AppTokens.light)) as Map;
      final sources = style['sources'] as Map;
      expect((sources[soloLabelsSource] as Map)['type'], 'geojson');
      final layers = [for (final l in style['layers'] as List) l as Map<String, Object?>];
      expect(soloStationLabelMinZoom, 5.0);
      expect(soloTileMinZoom, 10.0);

      final dot = layer(layers, soloStationDotLayer);
      expect(dot['source'], soloLabelsSource);
      expect(dot['minzoom'], soloStationLabelMinZoom);
      expect(dot['maxzoom'], 9.5);
      expect((dot['layout'] as Map)['visibility'], 'none');

      final lbl = layer(layers, soloStationLabelLayer);
      expect(lbl['source'], soloLabelsSource);
      expect(lbl['minzoom'], soloStationLabelMinZoom);
      expect(lbl['maxzoom'], soloTileMinZoom);
      expect((lbl['layout'] as Map)['visibility'], 'none');

      for (final id in [stationSoloNameLayer, '$stationSoloNameLayer$osmSuffix', hubSoloNameLayer]) {
        final solo = layer(layers, id);
        expect(solo['minzoom'], soloTileMinZoom, reason: id);
        expect(solo['filter'], noneFilter, reason: id);
        expect(solo['type'], 'symbol', reason: id);
      }
      // 이름 꼴은 전국 지도 층과 같다(배율·필터만 다르다)
      for (final (normal, solo) in [(stationNameLayer, stationSoloNameLayer), (hubNameLayer, hubSoloNameLayer)]) {
        expect(json(layer(layers, solo)['layout']!), json(layer(layers, normal)['layout']!));
        expect(json(layer(layers, solo)['paint']!), json(layer(layers, normal)['paint']!));
        expect(layer(layers, solo)['source-layer'], layer(layers, normal)['source-layer']);
      }
      // 단독 보기 층은 전국 지도 층 바로 뒤라 그리는 차례가 같은 자리다
      int at(String id) => layers.indexWhere((l) => l['id'] == id);
      expect(at(stationSoloNameLayer), at(stationNameLayer) + 1);
      expect(at(hubSoloNameLayer), at(hubNameLayer) + 1);
    });

    test('soloLabelsGeoJson은 양 끝 역 우선순위 0, 일반 현행 1, 폐역 2이고 폐선 끄기를 지킨다', () {
      const sample = [
        (node: 'n_start', lat: 35.68, lon: 139.76, name: '東京'),
        (node: 'n_mid', lat: 35.46, lon: 139.62, name: '横浜'),
        (node: 'n_closed', lat: 35.1, lon: 138.9, name: '旧駅'),
      ];
      final all = soloLabelsGeoJson(sample, closedNodes: const {'n_closed'}, endNodes: const {'n_start'}, showClosed: true);
      final features = all['features'] as List;
      expect(features, hasLength(3));
      expect(((features[0] as Map)['properties'] as Map)['rank'], 0);
      expect(((features[1] as Map)['properties'] as Map)['rank'], 1);
      expect(((features[2] as Map)['properties'] as Map)['rank'], 2);
      expect(((features[2] as Map)['properties'] as Map)['closed'], 1);

      final openOnly = soloLabelsGeoJson(sample, closedNodes: const {'n_closed'}, endNodes: const {'n_start'}, showClosed: false);
      expect(openOnly['features'] as List, hasLength(2));
    });

    test('단독 보기 필터는 z12·z13 문턱 없이 그 노선 역(폐역 포함)만 고른다', () {
      final station = stationNameFilter(showClosed: true, ridden: const {7, 3}, solo: true);
      final text = json(station);
      expect(text, isNot(contains('"zoom"')));
      expect(text, isNot(contains(json(closedGate))));
      // 폐역을 빼지 않는다
      expect(text, isNot(contains(json(['==', ['get', 'closed'], 0]))));
      expect(station, anyElement(equals(['!', ['has', 'sh']])));
      expect(text, contains('"g"'));
      // 폐선을 끄면 단독 보기에서도 폐역 이름을 지운다
      expect(json(stationNameFilter(showClosed: false, ridden: const {7}, solo: true)), contains(json(['==', ['get', 'closed'], 0])));

      final hub = json(transferFilter(showClosed: true, soloNodes: const {'n_a'}, names: true));
      expect(hub, isNot(contains('"zoom"')));
      expect(hub, contains(',n_a,'));
      // 단독 보기의 환승역 점(이름 아님)은 전과 같다
      expect(json(transferFilter(showClosed: true, soloNodes: const {'n_a'})), isNot(contains('"zoom"')));
    });
  });
}
