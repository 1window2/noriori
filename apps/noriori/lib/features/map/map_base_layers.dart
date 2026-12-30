// 지도의 바탕 층: 도로·건물, 지형, 지명, 도로 번호, 주변국 선. 선로와 역은 map_style.dart가 그리고, 거기서 이 층들을 차례대로 쌓는다.
import 'dart:ui' show Color;

import '../../app/settings_providers.dart' show MapStyleChoice;
import '../../app/theme/tokens.dart';
import '../../i18n/strings.g.dart';
import 'foreign_borders.g.dart';
import 'map_layer_ids.dart';
import 'place_labels.g.dart';
import 'relief_islets.g.dart';

/// 지도 스타일에 적는 색(`#rrggbb`)
String hexColor(Color color) =>
    '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

/// 어두운 테마 토큰인가. 반반 표식 그림 이름에 테마 꼬리를 붙여 테마를 바꿀 때 지도 엔진이 옛 테마 그림을 다시 쓰지 않게 한다
bool isDarkMapTokens(AppTokens tokens) => tokens.land.computeLuminance() < 0.5;

/// 온라인 배경(OpenMapTiles `water`)의 바다 면을 긋기 시작하는 배율. 그 아래 바다 면은 일반화되어 魚釣島(4.3km²) 같은 작은 섬을 덮는다.
/// 바탕(`land` 배경)이 이미 바다 색이라, 그 아래는 호수·강만 긋는 [inlandWaterLayer]가 대신한다 (DESIGN §7.2)
const oceanMinZoom = 8.0;

/// 철도선의 굵기와 역 점의 크기. [sizes]는 배율 4·8·11·14·17의 값이다.
List<Object> widthByZoom(List<num> sizes, {double scale = 1}) => [
      'interpolate',
      ['linear'],
      ['zoom'],
      for (final (i, zoom) in const [4, 8, 11, 14, 17].indexed) ...[zoom, sizes[i] * scale],
    ];

/// 도로 굵기. 철도선(map_style.dart)보다 옅은 종이색이라 굵어도 선로를 누르지 않는다.
/// 처음 보이는 배율에서 가늘게 시작해 거리 배율(z17.5)에서 길 폭이 된다
List<Object> _roadWidth(List<(num, num)> stops) => [
      'interpolate',
      ['linear'],
      ['zoom'],
      for (final (zoom, width) in stops) ...[zoom, width],
    ];

/// 처음 보이는 배율에서 0.5만큼 서서히 나타난다. 터널은 흐리게 둔다
List<Object> _roadOpacity(num minzoom, {num normal = 0.9}) => [
      'interpolate',
      ['linear'],
      ['zoom'],
      minzoom,
      0,
      minzoom + 0.5,
      ['case', ['==', ['get', 'brunnel'], 'tunnel'], 0.45, normal],
    ];

/// 도로 한 층. 철도(rail·transit)·삭도·뱃길·경주로·길(path·track)은 고르지 않는다: class를 하나씩 적어 고른다 (DESIGN §7.2 #1)
Map<String, Object> _road(String id, String roadClass, num minzoom, Color color, List<(num, num)> widths, {num opacity = 0.9}) => {
      'id': id,
      'type': 'line',
      'source': 'base',
      'source-layer': 'transportation',
      'minzoom': minzoom,
      'filter': [
        'all',
        ['==', ['geometry-type'], 'LineString'],
        ['==', ['get', 'class'], roadClass],
      ],
      'layout': {'visibility': 'none', 'line-cap': 'round', 'line-join': 'round'},
      'paint': {
        'line-color': hexColor(color),
        'line-width': _roadWidth(widths),
        'line-opacity': _roadOpacity(minzoom, normal: opacity),
      },
    };

/// 그 지도 스타일에서 보이는 층인가. 플레인 ⊂ 일반 ⊂ 지형으로 쌓인다. 늘 보이는 층은 여기 묻지 않는다
bool mapLayerShown(String id, MapStyleChoice style) => switch (style) {
      MapStyleChoice.plain => false,
      MapStyleChoice.standard => standardMapLayers.contains(id),
      MapStyleChoice.terrain => standardMapLayers.contains(id) || terrainMapLayers.contains(id),
    };

/// 지도의 맨 밑바탕(바다) 색. 스타일의 바탕 층과, 지도가 첫 그림을 그리기 전의 덮개([MapStartCover])가 같은 색을 쓴다.
/// 내장 배경([hasBase])이 없으면 바다와 땅을 가르지 않으므로 땅색이다
Color mapGroundColor(AppTokens tokens, MapStyleChoice style, {required bool hasBase}) => !hasBase
    ? tokens.land
    : mapLayerShown(terrainGroundLayer, style)
        ? tokens.mapTerrainWater
        : tokens.water;

/// 산 음영의 세기. 넓게 볼 때(히트맵 z9.5 미만)는 약하게 두어 히트맵과 도도부현 경계가 먼저 보이고, 중간 배율에서 가장 또렷하다가
/// 도심 배율(z12~15)에서 사라져 건물·도로·선로를 어지럽히지 않는다. 매립지의 고도 잡음도 이 배율에서 드러난다
const _reliefStrength = ['interpolate', ['linear'], ['zoom'], 4, 0.32, 7, 0.45, 9.5, 0.55, 11, 0.5, 12.5, 0.24, 14, 0.06, 15, 0];

/// 숲의 진하기. 산 음영과 같이 도심 배율에서 옅어진다
const _woodOpacity = ['interpolate', ['linear'], ['zoom'], 7, 0, 8.5, 0.9, 12, 0.9, 14, 0.5, 15.5, 0.25];

/// 고도 색의 진하기. 산 음영과 같이 도심 배율에서 사라진다
const _heightOpacity = ['interpolate', ['linear'], ['zoom'], 9.5, 0.85, 12, 0.6, 14, 0.15, 15, 0];

/// 해발(m)마다의 고도 색. 평야(60m 아래)와 바다 밑은 비워 땅 색이 그대로 보인다
List<Object> _heightColor(AppTokens tokens) => [
      'interpolate',
      ['linear'],
      ['elevation'],
      60,
      _clear(tokens.mapHeightLow),
      250,
      hexColor(tokens.mapHeightLow),
      900,
      hexColor(tokens.mapHeightMid),
      1700,
      hexColor(tokens.mapHeightHigh),
      2600,
      hexColor(tokens.mapHeightPeak),
    ];

/// 같은 색의 투명한 끝. 검은 투명색과 섞이면 산기슭이 탁해진다
String _clear(Color c) => 'rgba(${(c.r * 255).round()}, ${(c.g * 255).round()}, ${(c.b * 255).round()}, 0)';

/// 지형 지도의 물 색 한 층. 덧칠하는 층과 출처·배율·고르는 조건이 같다
Map<String, Object> _terrainWater(String id, Map<String, Object> under, AppTokens tokens) => {
      ...under,
      'id': id,
      'layout': {'visibility': 'none'},
      'paint': {'fill-color': hexColor(tokens.mapTerrainWater)},
    };

/// [layers]의 물 층마다 바로 위에 지형 지도의 물 색을 끼운다
List<Map<String, Object>> withTerrainWater(List<Map<String, Object>> layers, AppTokens tokens) => [
      for (final layer in layers) ...[
        layer,
        if (_terrainWaterOver[layer['id']] case final id?) _terrainWater(id, layer, tokens),
      ],
    ];

const _terrainWaterOver = {
  inlandWaterLayer: terrainInlandWaterLayer,
  'water': terrainWaterLayer,
  outsideMaskLayer: terrainMaskLayer,
};

/// 땅 바로 위에 까는 지형: 숲, 고도 색, 산 음영, 바다 가림.
///
/// 고도 타일에는 바다 밑 지형도 들어 있다. [oceanMinZoom]부터는 온라인 배경의 바다(`water`)가 덮지만 그 아래에서는 바다를 긋지 않으므로
/// 지형 지도만 저배율 바다 면을 음영 위에 깐다. 이 면은 일반화되어 5px쯤보다 작은 섬(魚釣島 등)을 덮고 해안을 2px쯤 넘으므로,
/// 그 크기의 섬([reliefIslets])은 땅 색 면으로, 해안은 내장 배경의 땅 가장자리를 따라 그은 가는 땅 색 선으로 되살린다.
/// 선을 땅 안쪽으로 밀거나(line-offset) 굵게 하면 들쭉날쭉한 해안에서 바다 쪽으로 번져 섬이 부푼다(iOS 실화면에서 플레인과 화소 비교, 2026-12-23)
List<Map<String, Object>> terrainGround(AppTokens tokens) => [
      {
        'id': woodLayer,
        'type': 'fill',
        'source': 'base',
        'source-layer': 'landcover',
        'minzoom': 7,
        'filter': ['==', ['get', 'class'], 'wood'],
        'layout': {'visibility': 'none'},
        'paint': {'fill-color': hexColor(tokens.mapWood), 'fill-opacity': _woodOpacity, 'fill-antialias': false},
      },
      {
        'id': heightLayer,
        'type': 'color-relief',
        'source': 'dem',
        'maxzoom': 15,
        'layout': {'visibility': 'none'},
        'paint': {'color-relief-color': _heightColor(tokens), 'color-relief-opacity': _heightOpacity},
      },
      {
        'id': reliefLayer,
        'type': 'hillshade',
        'source': 'dem',
        'maxzoom': 15,
        'layout': {'visibility': 'none'},
        'paint': {
          'hillshade-illumination-direction': 315,
          'hillshade-illumination-anchor': 'map',
          'hillshade-exaggeration': _reliefStrength,
          'hillshade-shadow-color': hexColor(tokens.mapReliefShadow),
          'hillshade-highlight-color': hexColor(tokens.mapReliefHighlight),
          'hillshade-accent-color': hexColor(tokens.mapReliefAccent),
        },
      },
      {
        'id': reliefSeaLayer,
        'type': 'fill',
        'source': 'base',
        'source-layer': 'water',
        'maxzoom': oceanMinZoom,
        'filter': ['==', ['get', 'class'], 'ocean'],
        'layout': {'visibility': 'none'},
        'paint': {'fill-color': hexColor(tokens.mapTerrainWater)},
      },
      {
        'id': reliefIsletLayer,
        'type': 'fill',
        'source': isletSource,
        'maxzoom': oceanMinZoom,
        'filter': ['<', ['zoom'], ['get', 'to']],
        'layout': {'visibility': 'none'},
        'paint': {'fill-color': hexColor(tokens.land)},
      },
      {
        'id': reliefCoastLayer,
        'type': 'line',
        'source': 'japan',
        'source-layer': 'land',
        'maxzoom': oceanMinZoom,
        'layout': {'visibility': 'none', 'line-join': 'round'},
        'paint': {'line-color': hexColor(tokens.land), 'line-width': 1.2},
      },
    ];

const isletSource = 'relief-islets';

/// 바다 면이 덮은 작은 섬의 GeoJSON
final Map<String, Object> isletGeoJson = {
  'type': 'FeatureCollection',
  'features': [
    for (final islet in reliefIslets)
      {
        'type': 'Feature',
        'geometry': {
          'type': 'Polygon',
          'coordinates': [
            [for (var i = 0; i < islet.ring.length; i += 2) [islet.ring[i], islet.ring[i + 1]]],
          ],
        },
        'properties': {'to': islet.to},
      },
  ],
};

/// 강줄기. 호수·강 면과 바다 아래에 깔아, 면이 있는 넓은 강과 하구에서는 면만 보인다. 땅속 물길은 긋지 않는다
Map<String, Object> waterways(AppTokens tokens) => {
      'id': waterwayLayer,
      'type': 'line',
      'source': 'base',
      'source-layer': 'waterway',
      'minzoom': 8,
      'filter': [
        'all',
        ['in', ['get', 'class'], ['literal', ['river', 'canal']]],
        ['!=', ['get', 'brunnel'], 'tunnel'],
      ],
      'layout': {'visibility': 'none', 'line-cap': 'round', 'line-join': 'round'},
      'paint': {
        'line-color': hexColor(tokens.mapWaterway),
        'line-width': _roadWidth(const [(8, 0.6), (10, 1.0), (13, 1.6), (17, 3.0)]),
      },
    };

/// 지명 GeoJSON. 도도부현과 주변 6개국 국명은 앱 번역을, 시는 표의 이름을 지금 언어로 싣는다. 일본 밖 지명은 국명뿐이다
Map<String, Object> placeLabelsGeoJson() {
  Map<String, Object> point(double lat, double lon, String name, String kind, int rank) => {
        'type': 'Feature',
        'geometry': {
          'type': 'Point',
          'coordinates': [lon, lat],
        },
        'properties': {'name': name, 'kind': kind, 'rank': rank},
      };
  final names = t.prefNames;
  return {
    'type': 'FeatureCollection',
    'features': [
      for (final (i, (lat, lon)) in prefLabelSpots.indexed) point(lat, lon, names[i], 'pref', i),
      for (final (i, city) in cityLabels.indexed)
        point(
          city.lat,
          city.lon,
          switch (LocaleSettings.currentLocale) {
            AppLocale.ko => city.ko,
            AppLocale.ja => city.ja,
            AppLocale.en => city.en,
          },
          switch (city.tier) { 1 => 'major', 2 => 'city', _ => 'minor' },
          i,
        ),
      for (final (i, (lat, lon)) in countryLabelSpots.indexed) point(lat, lon, t.countryNames[i], 'country', i),
    ],
  };
}

/// 도도부현 이름은 z8.3~8.6에서 사라지고 그 사이에 시 이름이 나타난다. 전국이 보이는 배율([prefNameMinZoom] 미만)에서는 지명을 달지 않는다 (DESIGN §7.2)
const prefNameMinZoom = 5.4;
const prefNameMaxZoom = 8.6;

/// 시 이름의 3단계가 나타나는 배율. 환승역 이름(z9.5부터)이 시 이름보다 먼저 자리를 잡으므로 2단계는 그 전에 다 나타나게 한다
const majorCityNameMinZoom = 8.3;
const cityNameMinZoom = 9.0;
const minorCityNameMinZoom = 10.0;

/// 거리 배율에서는 시 이름을 뺀다. 한 점에만 달린 이름이라 그 둘레를 가리키지 못한다
const cityNameMaxZoom = 13.5;

Map<String, Object> _placeNames(String id, String kind, (double, double) zooms, double size, AppTokens tokens, {double spacing = 0, double offset = 0.7, double padding = 6}) {
  final (from, to) = zooms;
  return {
    'id': id,
    'type': 'symbol',
    'source': placeLabelsSource,
    'minzoom': from,
    'maxzoom': to,
    'filter': ['==', ['get', 'kind'], kind],
    'layout': {
      'visibility': 'none',
      'text-field': ['get', 'name'],
      'text-font': ['Noto Sans Regular'],
      'text-size': size,
      'text-letter-spacing': spacing,
      'text-variable-anchor': ['center', 'bottom', 'top', if (offset > 0) ...['left', 'right']],
      'text-radial-offset': offset,
      'text-padding': padding,
      'symbol-sort-key': ['get', 'rank'],
    },
    'paint': {
      'text-color': hexColor(tokens.textMuted),
      'text-halo-color': hexColor(tokens.land),
      'text-halo-width': 1.4,
      'text-opacity': ['interpolate', ['linear'], ['zoom'], from, 0, from + 0.3, 0.95, to - 0.3, 0.95, to, 0],
    },
  };
}

/// 국명은 전국이 보이는 배율에서만 보이고 z5.2~6에서 사라진다. 그 사이(z5.4)에 도도부현 이름이 나타난다 (DESIGN §7.2)
const countryNameMaxZoom = 6.0;

/// 주변국 국명. 영어의 두 낱말은 한반도 폭에 들도록 두 줄로 쓴다
Map<String, Object> countryNames(AppTokens tokens) => {
      'id': countryNameLayer,
      'type': 'symbol',
      'source': placeLabelsSource,
      'maxzoom': countryNameMaxZoom,
      'filter': ['==', ['get', 'kind'], 'country'],
      'layout': {
        'text-field': ['get', 'name'],
        'text-font': ['Noto Sans Regular'],
        'text-size': 11,
        'text-letter-spacing': 0.02,
        'text-max-width': 5,
        'text-line-height': 1.1,
        'text-padding': 2,
      },
      'paint': {
        'text-color': hexColor(tokens.mapForeignName),
        'text-opacity': ['interpolate', ['linear'], ['zoom'], countryNameMaxZoom - 0.8, 1, countryNameMaxZoom, 0],
      },
    };

const foreignBorderSource = 'foreign-borders';

final Map<String, Object> foreignBorderGeoJson = {
  'type': 'Feature',
  'properties': <String, Object>{},
  'geometry': {
    'type': 'MultiLineString',
    'coordinates': [
      for (final line in foreignBorders) [for (var i = 0; i < line.length; i += 2) [line[i], line[i + 1]]],
    ],
  },
};

/// 주변국 땅의 테두리(해안선·섬)와 육상 국경선. `foreign`은 땅을 하나로 합친 면이라 국경선은 따로 싣는다 (tools/gen_foreign_borders.py)
List<Map<String, Object>> foreignLines(AppTokens tokens) {
  final paint = {
    'line-color': hexColor(tokens.mapForeignLine),
    'line-width': ['interpolate', ['linear'], ['zoom'], 3, 0.4, 6, 0.6, 10, 0.8],
  };
  return [
    {'id': foreignCoastLayer, 'type': 'line', 'source': 'japan', 'source-layer': 'foreign', 'layout': {'line-join': 'round'}, 'paint': paint},
    {'id': foreignBorderLayer, 'type': 'line', 'source': foreignBorderSource, 'layout': {'line-join': 'round', 'line-cap': 'round'}, 'paint': paint},
  ];
}

/// 도로 번호의 첫 번호. 함께 쓰는 구간은 `E19;19`처럼 세미콜론으로 잇는다
const _firstRoadNumber = [
  'let',
  'cut',
  ['index-of', ';', ['get', 'ref']],
  ['case', ['<', ['var', 'cut'], 0], ['get', 'ref'], ['slice', ['get', 'ref'], 0, ['var', 'cut']]],
];

/// 도로 번호판 한 층. 글자는 면으로 가려지지 않으므로 가림막([outsideMaskLayer])이 외국 번호를 막지 못한다.
/// 타일에 나라 칸이 없어 [roadNumberArea](일본 땅은 모두 안, 주변국 땅은 모두 밖) 안의 도로만 고른다. 나들목 번호(`junction`)는 뺀다
Map<String, Object> _roadNumbers(String id, String roadClass, double minzoom, AppTokens tokens) => {
      'id': id,
      'type': 'symbol',
      'source': 'base',
      'source-layer': 'transportation_name',
      'minzoom': minzoom,
      'filter': [
        'all',
        ['==', ['geometry-type'], 'LineString'],
        ['==', ['get', 'class'], roadClass],
        ['has', 'ref'],
        ['!=', ['get', 'subclass'], 'junction'],
        [
          'within',
          {
            'type': 'Polygon',
            'coordinates': [roadNumberArea],
          },
        ],
      ],
      'layout': {
        'visibility': 'none',
        'symbol-placement': 'line',
        'symbol-spacing': 320,
        'text-field': _firstRoadNumber,
        'text-font': ['Noto Sans Regular'],
        'text-size': 9,
        'text-rotation-alignment': 'viewport',
        'text-pitch-alignment': 'viewport',
        'text-padding': 8,
        'icon-image': [
          'match',
          ['length', _firstRoadNumber],
          for (final size in roadNumberSizes.take(roadNumberSizes.length - 1)) ...[size, roadNumberImage(size, dark: isDarkMapTokens(tokens))],
          roadNumberImage(roadNumberSizes.last, dark: isDarkMapTokens(tokens)),
        ],
        'icon-rotation-alignment': 'viewport',
        'icon-pitch-alignment': 'viewport',
        'icon-padding': 8,
      },
      'paint': {
        'text-color': hexColor(tokens.textMuted),
        'text-opacity': ['interpolate', ['linear'], ['zoom'], minzoom, 0, minzoom + 0.4, 0.85],
        'icon-opacity': ['interpolate', ['linear'], ['zoom'], minzoom, 0, minzoom + 0.4, 0.85],
      },
    };

/// 일반 지도의 글자([standardLabelLayers]와 같은 차례)
List<Map<String, Object>> standardLabels(AppTokens tokens) => [
      _roadNumbers(trunkNumberLayer, 'trunk', 11.5, tokens),
      _roadNumbers(motorwayNumberLayer, 'motorway', 10, tokens),
      _placeNames(minorCityNameLayer, 'minor', (minorCityNameMinZoom, cityNameMaxZoom), 10.5, tokens),
      _placeNames(cityNameLayer, 'city', (cityNameMinZoom, cityNameMaxZoom), 11, tokens),
      _placeNames(majorCityNameLayer, 'major', (majorCityNameMinZoom, cityNameMaxZoom), 12, tokens),
      // 도도부현 이름은 겹쳐도 글자 반만큼만 비킨다. 더 비키면 옆 현에 얹힌다(佐賀가 長崎県에 앉음, iOS 실화면 2026-12-23). 그래도 겹치면 확대할 때까지 뺀다
      _placeNames(prefNameLayer, 'pref', (prefNameMinZoom, prefNameMaxZoom), 12.5, tokens, spacing: 0.08, offset: 0, padding: 2),
    ];

/// 일반 지도 층: 건물, 작은 길부터 고속도로까지, 가림막. 물 위·도도부현 경계 아래에 둔다. 옛 철도망(타임 슬라이더)과 상관없이 늘 지금 모습이다
List<Map<String, Object>> standardLayers(AppTokens tokens) => [
      {
        'id': 'base-building',
        'type': 'fill',
        'source': 'base',
        'source-layer': 'building',
        'minzoom': 13,
        'layout': {'visibility': 'none'},
        'paint': {
          'fill-color': hexColor(tokens.mapBuilding),
          'fill-outline-color': hexColor(tokens.mapBuildingOutline),
          'fill-opacity': const ['interpolate', ['linear'], ['zoom'], 13, 0, 14, 0.85],
        },
      },
      _road('base-road-service', 'service', 14.5, tokens.mapRoadMinor, const [(14.5, 0.3), (15, 0.6), (17.5, 2.6)]),
      _road('base-road-minor', 'minor', 13, tokens.mapRoadMinor, const [(13, 0.4), (14, 0.8), (15, 1.6), (17.5, 4.2)]),
      _road('base-road-tertiary', 'tertiary', 11.5, tokens.mapRoadMinor, const [(11.5, 0.4), (13, 1.0), (15, 2.4), (17.5, 5.2)]),
      _road('base-road-secondary', 'secondary', 10.5, tokens.mapRoadMajor, const [(10.5, 0.4), (12, 0.9), (15, 2.8), (17.5, 6.0)]),
      _road('base-road-primary', 'primary', 9.5, tokens.mapRoadMajor, const [(9.5, 0.4), (11, 0.9), (13, 1.8), (15, 3.2), (17.5, 6.6)]),
      // 테두리는 간선 위에서만 조금 보인다. 고속도로는 z9, 자동차 전용도로는 z10부터
      _road('base-road-trunk-casing', 'trunk', 10, tokens.mapRoadCasing, const [(10, 1.6), (13, 3.2), (15, 5.0), (17.5, 8.8)], opacity: 0.8),
      _road('base-road-motorway-casing', 'motorway', 9, tokens.mapRoadCasing, const [(9, 1.4), (10, 2.0), (13, 3.6), (15, 5.4), (17.5, 9.8)], opacity: 0.8),
      _road('base-road-trunk', 'trunk', 8, tokens.mapRoadExpress, const [(8, 0.4), (10, 1.0), (13, 2.2), (15, 3.6), (17.5, 7.0)]),
      _road('base-road-motorway', 'motorway', 7, tokens.mapRoadExpress, const [(7, 0.5), (10, 1.2), (13, 2.4), (15, 4.0), (17.5, 8.0)]),
      {
        'id': outsideMaskLayer,
        'type': 'fill',
        'source': 'japan',
        'source-layer': 'outside',
        'layout': {'visibility': 'none'},
        'paint': {'fill-color': hexColor(tokens.water)},
      },
    ];

/// 온라인 배경. 내장 배경 위에 호수와 강을 더하고, 일반 지도면 도로·건물·도로 번호, 지형 지도면 숲과 강줄기도 더한다. 시험 빌드는 닿지 않는 주소를 넣어 인터넷이 끊긴 지도를 확인한다.
///
/// 내장 배경이 없을 때의 대역이 아니다: 온라인 지도의 육지와 경계는 영토 표시 규칙과 어긋날 수 있어
/// 그때는 쓰지 않고 빈 바탕에 선로만 그린다 (9회차 결정 4-7).
const onlineBase = String.fromEnvironment(
  'NORIORI_ONLINE_BASE',
  defaultValue: 'https://tiles.openfreemap.org/planet',
);

/// 지형 지도의 고도 타일(Terrarium). 다른 층이 다 꺼져 있으면 지도 엔진이 받지 않으므로 지형 지도를 고를 때만 인터넷을 쓴다.
/// 시험 빌드가 온라인 배경만 닿지 않는 주소로 바꿔도 고도 타일이 따로 나가지 않게, 그때는 같은 주소 아래를 본다
const terrainDem = String.fromEnvironment(
  'NORIORI_TERRAIN_DEM',
  defaultValue: bool.hasEnvironment('NORIORI_ONLINE_BASE')
      ? '$onlineBase/terrarium/{z}/{x}/{y}.png'
      : 'https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png',
);
