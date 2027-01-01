import 'dart:convert';

import 'package:flutter/painting.dart' show Color;
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/theme/tokens.dart';
import 'package:noriori/features/map/map_style.dart';
import 'package:noriori_core/noriori_core.dart' show MarkPaint, StationMark, StationPaints;

String _hex(Color color) => '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

/// 환승역의 통합 노드·승강장 노드·연결선 (DESIGN §7.5).
void main() {
  markTests();
  final layers = [
    for (final layer in (jsonDecode(railStyle(tiles: 'rail.pmtiles', tokens: AppTokens.light)) as Map)['layers'] as List)
      layer as Map<String, Object?>,
  ];
  int indexOf(String id) => layers.indexWhere((layer) => layer['id'] == id);

  test('연결선은 바탕색 테두리 위 글자색 실선으로 선로 위·역 점 아래에 그리고 많이 확대한 뒤부터 보인다 (13회차 핫픽스)', () {
    expect(transferLayers, containsAllInOrder([spokeCasingLayer, spokeLayer]));
    for (final osmTiles in [null, 'rail-osm.pmtiles']) {
      final ids = [
        for (final layer in (jsonDecode(railStyle(tiles: 'rail.pmtiles', osmTiles: osmTiles, tokens: AppTokens.light)) as Map)['layers'] as List)
          (layer as Map)['id'] as String,
      ];
      final casing = ids.indexOf(spokeCasingLayer);
      final spoke = ids.indexOf(spokeLayer);
      expect(casing, greaterThanOrEqualTo(0), reason: '$osmTiles');
      expect(spoke, casing + 1, reason: '$osmTiles');
      // 선로(현행·폐선·탄 선, rail·rail-osm) 모두보다 위
      final rails = [railLayer, railClosedLayer, railSoloLayer, riddenClosedLayer, riddenOtherLayer, riddenJrLayer];
      for (final id in [...rails, if (osmTiles != null) for (final r in rails) '$r$osmSuffix']) {
        expect(ids.indexOf(id), greaterThanOrEqualTo(0), reason: id);
        expect(casing, greaterThan(ids.indexOf(id)), reason: '$id $osmTiles');
      }
      // 역 점·승강장 점·통합 노드보다 아래
      for (final id in [stationLayer, stationClosedLayer, platformLayer, hubNodeLayer, if (osmTiles != null) '$stationLayer$osmSuffix']) {
        expect(spoke, lessThan(ids.indexOf(id)), reason: '$id $osmTiles');
      }
    }
    for (final id in [spokeCasingLayer, spokeLayer, platformLayer]) {
      expect(layers[indexOf(id)]['minzoom'], platformMinZoom, reason: id);
    }
    const opacity = ['case', ['==', ['get', 'closed'], 1], 0.6, 1];
    for (final tokens in [AppTokens.light, AppTokens.dark]) {
      final themed = {
        for (final layer in (jsonDecode(railStyle(tiles: 'rail.pmtiles', tokens: tokens)) as Map)['layers'] as List)
          (layer as Map)['id']: layer as Map<String, Object?>,
      };
      for (final (id, color, width) in [(spokeCasingLayer, tokens.surface, 2), (spokeLayer, tokens.text, 1)]) {
        final layer = themed[id]!;
        expect(layer['source-layer'], 'spoke', reason: id);
        expect((layer['layout'] as Map)['line-cap'], 'round', reason: id);
        final paint = layer['paint'] as Map;
        expect(paint['line-color'], _hex(color), reason: id);
        expect(paint['line-width'], width, reason: id);
        expect(paint['line-opacity'], equals(opacity), reason: id);
      }
    }
  });

  test('폐선 섞인 환승역의 두 벌(sc): 폐선을 켜거나 연도를 보면 a, 끄면 o만 남긴다 (13회차 핫픽스)', () {
    const onlyAll = ['!=', ['coalesce', ['get', 'sc'], ''], 'o'];
    const onlyNow = ['!=', ['coalesce', ['get', 'sc'], ''], 'a'];
    expect(transferFilter(showClosed: true), contains(equals(onlyAll)));
    expect(transferFilter(showClosed: false, year: 1960), contains(equals(onlyAll)));
    expect(transferFilter(showClosed: false), contains(equals(onlyNow)));
    expect(transferFilter(showClosed: false), isNot(contains(equals(onlyAll))));
    // 승차만·이름 층도 같은 한 벌을 고른다
    for (final filter in [
      transferFilter(showClosed: false, hubs: const {'sh_a'}),
      transferFilter(showClosed: false, names: true),
    ]) {
      expect(filter, contains(equals(onlyNow)));
    }
    // 화면이 정하는 층(통합 노드·이름·원 자리 차단·승강장·연결선·간접 환승선)은 처음 스타일에서 폐선을 켠 화면(a)이다
    for (final id in [hubNameLayer]) {
      expect(layers[indexOf(id)]['filter'], contains(equals(onlyAll)), reason: id);
    }
  });

  test('통합 노드는 z8.5~9.5에 나타나 그 뒤로 사라지지 않는다. 타일의 점에 없는 hub 속성을 보지 않는다', () {
    Map<String, Object?> paint(String id) => (layers[indexOf(id)]['paint'] as Map).cast();
    const fade = ['interpolate', ['linear'], ['zoom'], 8.5, 0, 9.5, 1];
    for (final key in const ['circle-opacity', 'circle-stroke-opacity']) {
      expect(paint(hubNodeLayer)[key], fade, reason: key);
      expect(paint(hubNodeClosedLayer)[key], fade, reason: key);
    }
    // 이 층이 보는 출처(hubnode)의 어느 층도 hub를 묻지 않는다. 단독 보기의 끝 역 점은 여기서 이어받는다
    for (final layer in layers.where((layer) => layer['source-layer'] == 'hubnode')) {
      expect(jsonEncode([layer['paint'], layer['filter']]), isNot(contains('["get","hub"]')), reason: '${layer['id']}');
    }
  });

  test('통합 노드는 어느 배율에서나 일반 역 점과 같은 크기다. 탄 표시·반반 표식·고른 역 고리도 같다', () {
    Map<String, Object?> layer(String id) => layers[indexOf(id)];
    Object? paint(String id, String key) => (layer(id)['paint'] as Map)[key];
    Object? layout(String id, String key) => (layer(id)['layout'] as Map)[key];
    // z9 1.5 → z14 4. 그 밖의 배율은 양 끝 값이라 z8~z10에서도 끊기지 않는다
    expect(paint(hubNodeLayer, 'circle-radius'), ['interpolate', ['linear'], ['zoom'], 9, 1.5, 14, 4.0]);
    for (final (hub, station) in [
      (hubNodeLayer, stationLayer),
      (selectedHubLayer, selectedStationLayer),
      for (final (i, id) in markLayers(hubMarkBase).indexed) (id, markLayers(stationMarkBase).elementAt(i)),
    ]) {
      expect(paint(hub, 'circle-radius'), paint(station, 'circle-radius'), reason: hub);
      expect(paint(hub, 'circle-stroke-width'), paint(station, 'circle-stroke-width'), reason: hub);
    }
    for (final (i, id) in hubSplitLayers.indexed) {
      for (final key in const ['icon-image', 'icon-size']) {
        expect(layout(id, key), layout(stationSplitLayers.elementAt(i), key), reason: '$id $key');
      }
    }
    // 원 자리 차단 그림은 어느 배율에서나 탄 표시의 바깥 테까지다
    final mark = paint(markLayers(hubMarkBase).first, 'circle-radius')! as List, blocker = layout(hubCircleBlockerLayer, 'icon-size')! as List;
    for (final i in const [4, 6]) {
      expect(blocker[i], ((mark[i] as num) + markStroke) / (hubBlockerRadius + markStroke));
    }
    // 승강장 점은 그대로 더 작다
    expect(paint(platformLayer, 'circle-radius'), ['interpolate', ['linear'], ['zoom'], 13, 2.0, 16, 2.8]);
  });

  test('간접 환승 선은 주황 점선으로 선로 아래에 그린다 (§7.5)', () {
    final walk = layers[indexOf(walkLayer)];
    expect(indexOf(walkLayer), lessThan(indexOf(railLayer)));
    expect((walk['paint'] as Map)['line-color'], '#d2691e');
    expect((walk['paint'] as Map)['line-dasharray'], isNotNull);
  });

  test('OSM 선 위 역 점에 닿는 간접 환승 선(rail-osm)도 같은 모양으로 그린다 (ODbL 분리)', () {
    final osm = [
      for (final layer in (jsonDecode(railStyle(tiles: 'rail.pmtiles', osmTiles: 'rail-osm.pmtiles', tokens: AppTokens.light)) as Map)['layers'] as List)
        layer as Map<String, Object?>,
    ];
    final plain = osm.firstWhere((layer) => layer['id'] == walkLayer);
    final other = osm.firstWhere((layer) => layer['id'] == '$walkLayer$osmSuffix');
    expect(other['source'], 'rail-osm');
    expect(other['source-layer'], 'walk');
    for (final key in ['type', 'minzoom', 'layout', 'paint']) {
      expect(other[key], equals(plain[key]));
    }
    expect(osm.indexOf(other), lessThan(osm.indexWhere((layer) => layer['id'] == railLayer)));
    expect(indexOf('$walkLayer$osmSuffix'), -1);
  });

  test('OSM 선 위 승강장의 점·탄 표시·연결선(rail-osm)도 같은 모양이고 통합 노드 아래다 (ODbL 분리)', () {
    final osm = [
      for (final layer in (jsonDecode(railStyle(tiles: 'rail.pmtiles', osmTiles: 'rail-osm.pmtiles', tokens: AppTokens.light)) as Map)['layers'] as List)
        layer as Map<String, Object?>,
    ];
    expect(osmTransferLayers.toSet().difference(transferLayers.toSet()), isEmpty);
    final hub = osm.indexWhere((layer) => layer['id'] == hubNodeLayer);
    // 통합 노드는 두 층 모두 rail에만 있다
    expect(osmTransferLayers.toSet().intersection({hubNodeLayer, hubNodeClosedLayer}), isEmpty);
    for (final id in [...osmTransferLayers, ...markLayers(platformMarkBase)]) {
      final plain = osm.firstWhere((layer) => layer['id'] == id);
      final other = osm.firstWhere((layer) => layer['id'] == '$id$osmSuffix', orElse: () => fail('$id$osmSuffix 없음'));
      expect(other['source'], 'rail-osm', reason: id);
      for (final key in ['type', 'source-layer', 'minzoom', 'layout', 'paint']) {
        expect(other[key], equals(plain[key]), reason: '$id $key');
      }
      expect(osm.indexOf(other), lessThan(hub), reason: id);
      expect(indexOf('$id$osmSuffix'), -1, reason: id);
    }
  });

  test('통합 노드는 줌 제한 없이 역 점 위에 그린다', () {
    final hub = layers[indexOf(hubNodeLayer)];
    expect(hub.containsKey('minzoom'), isFalse);
    expect(indexOf(hubNodeLayer), greaterThan(indexOf(stationLayer)));
    expect(indexOf(hubNameLayer), greaterThan(indexOf(hubNodeLayer)));
  });

  test('환승역 층도 해·승차만·폐역 이름을 따른다', () {
    expect(transferFilter(showClosed: true, hubs: const {'sh_b', 'sh_a'}), anyElement(equals(['match', ['get', 'sh'], ['sh_a', 'sh_b'], true, false])));
    // 승차만에서 탄 환승역이 없으면 아무것도 남지 않고, 간접 환승선은 늘 끈다
    for (final filter in [transferFilter(showClosed: true, hubs: const {}), transferFilter(showClosed: true, hubs: const {'sh_a'}, walk: true)]) {
      expect(filter, anyElement(equals(['==', ['get', 'closed'], -1])));
    }
    expect(transferFilter(showClosed: true, names: true), anyElement(equals(['any', ['!=', ['get', 'closed'], 1], ['>=', ['zoom'], 13]])));
    // 폐역 환승역의 이름은 지금 역 이름보다 나중에 자리를 잡는 다른 층이고, 그 층만 폐역의 문턱(z13)을 갖는다
    for (final (id, closed) in const [(hubNameLayer, false), (hubClosedNameLayer, true)]) {
      final name = layers[indexOf(id)];
      expect(name['filter'], equals(transferFilter(showClosed: true, names: closed, closed: closed)));
      expect((name['paint'] as Map)['text-opacity'], closed ? .75 : 1);
    }
    expect((layers[indexOf(markLayer(hubMarkBase, StationMark.stepped, 'jr'))]['paint'] as Map)['circle-opacity'], isNotNull);
  });

  test('환승역 배치에 들어간 역(sh)은 기존 역 점과 이름에서 빠진다', () {
    expect(stationFilter(closed: false), anyElement(equals(['!', ['has', 'sh']])));
    expect(stationNameFilter(showClosed: true), anyElement(equals(['!', ['has', 'sh']])));
  });
}

void markTests() {
  test('폐선 섞인 환승역의 탄 표시도 그 화면의 한 벌(sc)에만 칠해 두 자리에 겹치지 않는다 (13회차 핫픽스)', () {
    const paints = StationPaints(
      sites: {7: MarkPaint(StationMark.stepped, jr: StationMark.stepped)},
      hubs: {'sh_a': MarkPaint(StationMark.passed, jr: StationMark.passed, other: StationMark.passed)},
      platforms: {'n_a': MarkPaint(StationMark.stepped, jr: StationMark.stepped)},
    );
    const onlyAll = ['!=', ['coalesce', ['get', 'sc'], ''], 'o'];
    const onlyNow = ['!=', ['coalesce', ['get', 'sc'], ''], 'a'];
    for (final (showClosed, want, not) in [(true, onlyAll, onlyNow), (false, onlyNow, onlyAll)]) {
      final filters = markFilters(paints, showClosed: showClosed);
      for (final id in [...markLayers(hubMarkBase), ...hubSplitLayers, ...markLayers(platformMarkBase)]) {
        expect(filters[id], contains(equals(want)), reason: '$id $showClosed');
        expect(filters[id], isNot(contains(equals(not))), reason: '$id $showClosed');
      }
      // 일반 역은 sc가 없고 환승역 배치에 든 역(sh)만 뺀다
      for (final id in [...markLayers(stationMarkBase), ...stationSplitLayers]) {
        expect(filters[id], contains(equals(['!', ['has', 'sh']])), reason: id);
      }
    }
  });

  test('환승역의 탄 표시는 통합 노드(sh)와 승강장 노드(node)로 고르고 그 위에 그린다', () {
    const paints = StationPaints(
      hubs: {'sh_b': MarkPaint(StationMark.passed, jr: StationMark.passed), 'sh_a': MarkPaint(StationMark.passed, jr: StationMark.passed)},
      platforms: {'n_a': MarkPaint(StationMark.stepped, other: StationMark.stepped)},
    );
    final filters = markFilters(paints, showClosed: true);
    expect(filters[markLayer(hubMarkBase, StationMark.passed, 'jr')], [
      'all',
      ['!=', ['coalesce', ['get', 'sc'], ''], 'o'],
      ['all', ['==', ['get', 'closed'], 0], ['match', ['get', 'sh'], ['sh_a', 'sh_b'], true, false]],
    ]);
    expect(filters[markLayer(platformMarkBase, StationMark.stepped, 'other')], [
      'all',
      ['!=', ['coalesce', ['get', 'sc'], ''], 'o'],
      ['all', ['==', ['get', 'closed'], 0], ['match', ['get', 'node'], ['n_a'], true, false]],
    ]);
    final layers = [
      for (final layer in (jsonDecode(railStyle(tiles: 'rail.pmtiles', tokens: AppTokens.light)) as Map)['layers'] as List)
        (layer as Map)['id'],
    ];
    for (final id in [...markLayers(hubMarkBase), ...hubSplitLayers]) {
      expect(layers.indexOf(id), greaterThan(layers.indexOf(hubNodeLayer)), reason: id);
      expect(layers.indexOf(id), lessThan(layers.indexOf(hubNameLayer)), reason: id);
    }
    for (final id in markLayers(platformMarkBase)) {
      expect(layers.indexOf(id), greaterThan(layers.indexOf(platformLayer)), reason: id);
    }
  });
}
