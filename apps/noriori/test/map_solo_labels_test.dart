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
      expect(station, contains(json(normalGate)));
      expect(json(layer(layers, stationClosedNameLayer)['filter']!), contains(json(closedGate)));
      expect(json(layer(layers, hubClosedNameLayer)['filter']!), contains(json(closedGate)));
      expect(json(layer(layers, hubNameLayer)['filter']!), contains(json(closedFilter(false))), reason: '지금 역만이라 폐역의 문턱이 없다');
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
      expect(dot['maxzoom'], 12);
      // 환승역은 그 점이 이어받는 z9.5에서 끄고, 일반 역은 타일의 점이 나타나는 z10~11, 폐역 점뿐인 역(late)은 z11.5~12에 서서히 끈다
      final fade = (dot['paint'] as Map)['circle-opacity'] as List;
      expect([for (var i = 3; i < fade.length; i += 2) fade[i]], [9.4, 9.5, 10, 11, 11.5, 12]);
      expect(fade.last, 0);
      expect((dot['layout'] as Map)['visibility'], 'none');

      final lbl = layer(layers, soloStationLabelLayer);
      expect(lbl['source'], soloLabelsSource);
      expect(lbl['minzoom'], soloStationLabelMinZoom);
      expect(lbl['maxzoom'], soloTileMinZoom);
      expect((lbl['layout'] as Map)['visibility'], 'none');

      for (final id in [for (final id in [stationSoloNameLayer, stationSoloClosedNameLayer, soloHubNameLayer, soloHubClosedNameLayer]) ...[id, '$id$osmSuffix']]) {
        final solo = layer(layers, id);
        expect(solo['minzoom'], soloTileMinZoom, reason: id);
        expect(solo['filter'], noneFilter, reason: id);
        expect(solo['type'], 'symbol', reason: id);
      }
      // 이름 꼴은 전국 지도 층과 같다(배율·필터와, 환승역은 점이 서는 타일 층만 다르다)
      for (final (normal, solo, tiles) in [
        (stationNameLayer, stationSoloNameLayer, 'station'),
        (stationNameLayer, stationSoloClosedNameLayer, 'station'),
        (hubNameLayer, soloHubNameLayer, 'linestop'),
        (hubClosedNameLayer, soloHubClosedNameLayer, 'linestop'),
      ]) {
        for (final id in [solo, '$solo$osmSuffix']) {
          for (final part in ['layout', 'paint']) {
            expect(json(layer(layers, id)[part]!), json(layer(layers, normal)[part]!), reason: id);
          }
          expect(layer(layers, id)['source-layer'], tiles);
        }
      }
      // 지금 역의 단독 보기 층은 전국 지도 층 바로 뒤라 그리는 차례가 같은 자리다
      int at(String id) => layers.indexWhere((l) => l['id'] == id);
      expect(at(stationSoloNameLayer), at(stationNameLayer) + 1);
      expect(at(soloHubNameLayer), at(hubNameLayer) + 1);
      // 폐역의 이름과 원 자리는 어느 선형 파일의 것이든 지금 역의 이름보다 나중에 자리를 잡는다. 그 노선의 탄 선에는 막히지 않는다
      final closed = [for (final id in [stationSoloClosedNameLayer, soloHubClosedNameLayer, soloHubClosedCircleBlockerLayer]) for (final suffix in ['', osmSuffix]) '$id$suffix'];
      expect([for (final l in layers.skip(at(closed.first)).take(closed.length)) l['id']], closed);
      for (final suffix in ['', osmSuffix]) {
        for (final line in rideLineLayers) {
          expect(at('${rideBlockerLayer(line)}$suffix'), lessThan(at(closed.first)), reason: line);
        }
        expect(at(closed.last), lessThan(at('$stationSoloNameLayer$suffix')));
      }
    });

    test('soloLabelsGeoJson은 양 끝 역 0, 주요 역 1..99(신칸센 3점·일반 1점 가중치 높을수록 우선), 일반 현행 100, 폐역 200이다', () {
      const sample = [
        (node: 'n_start', lat: 35.68, lon: 139.76, name: '東京'),
        (node: 'n_shinkansen', lat: 34.97, lon: 138.39, name: '静岡'),
        (node: 'n_local_hub', lat: 35.00, lon: 138.44, name: '草薙'),
        (node: 'n_mid', lat: 35.10, lon: 138.56, name: '由比'),
        (node: 'n_closed', lat: 35.1, lon: 138.9, name: '旧駅'),
      ];
      final all = soloLabelsGeoJson(
        sample,
        closedNodes: const {'n_closed'},
        endNodes: const {'n_start'},
        hubWeights: const {'n_shinkansen': 4, 'n_local_hub': 2},
        showClosed: true,
      );
      final features = all['features'] as List;
      expect(features, hasLength(5));
      final rStart = ((features[0] as Map)['properties'] as Map)['rank'] as int;
      final rShinkansen = ((features[1] as Map)['properties'] as Map)['rank'] as int;
      final rLocalHub = ((features[2] as Map)['properties'] as Map)['rank'] as int;
      final rMid = ((features[3] as Map)['properties'] as Map)['rank'] as int;
      final rClosed = ((features[4] as Map)['properties'] as Map)['rank'] as int;
      expect(rStart, 0);
      expect(rShinkansen, lessThan(rLocalHub));
      expect(rLocalHub, lessThan(rMid));
      expect(rMid, 100);
      expect(rClosed, 200);
      expect(((features[4] as Map)['properties'] as Map)['closed'], 1);
      // 저배율의 끝 역 점을 눌러 그 역을 연다
      expect([for (final feature in features) ((feature as Map)['properties'] as Map)['node']], [for (final label in sample) label.node]);

      final openOnly = soloLabelsGeoJson(
        sample,
        closedNodes: const {'n_closed'},
        endNodes: const {'n_start'},
        hubWeights: const {'n_shinkansen': 4, 'n_local_hub': 2},
        showClosed: false,
      );
      expect(openOnly['features'] as List, hasLength(4));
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

      // 환승역의 점과 이름은 그 노선의 점(k)만이고, 폐선을 끄면 지금은 없는 점을 뺀다
      expect(hubStopFilter(const {9, 4}), matchInts('k', {4, 9}));
      expect(hubStopFilter(const {4}, showClosed: false), ['all', ['==', ['get', 'closed'], 0], matchInts('k', {4})]);
      expect(hubStopFilter(const {}), noneFilter);
    });
  });
}
