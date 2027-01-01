import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/theme/tokens.dart';
import 'package:noriori/features/map/map_style.dart';
import 'package:noriori/features/map/foreign_borders.g.dart';
import 'package:noriori/features/map/place_labels.g.dart';
import 'package:noriori/features/map/relief_islets.g.dart';
import 'package:noriori/features/map/ui/map_style_picker.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

/// 지도 스타일(플레인·일반·지형) (DESIGN §7.2). 일반·지형 지도 층은 스타일에 꺼진 채로 들고 화면이 보임만 바꾼다.
List<Map<String, Object?>> _layers(String style) => ((jsonDecode(style) as Map<String, Object?>)['layers']! as List<Object?>).cast<Map<String, Object?>>();

/// 도로 번호 범위(일본 둘레) 안인지
bool _nearJapan(double lat, double lon) {
  var hit = false;
  for (var i = 0, j = roadNumberArea.length - 1; i < roadNumberArea.length; j = i++) {
    final (a, b) = (roadNumberArea[i], roadNumberArea[j]);
    if ((a[1] > lat) != (b[1] > lat) && lon < (b[0] - a[0]) * (lat - a[1]) / (b[1] - a[1]) + a[0]) hit = !hit;
  }
  return hit;
}

String _bundled(AppTokens tokens) =>
    railStyle(tiles: '/x/rail.pmtiles', osmTiles: '/x/rail-osm.pmtiles', baseTiles: '/x/base.pmtiles', glyphs: '/x/glyph-{range}.pbf', tokens: tokens);

String _hex(Color color) => '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

/// 식 안의 모든 문자열. 색과 class 값을 훑는다
Iterable<String> _strings(Object? value) sync* {
  if (value is String) yield value;
  if (value is List) {
    for (final item in value) {
      yield* _strings(item);
    }
  }
  if (value is Map) {
    for (final item in value.values) {
      yield* _strings(item);
    }
  }
}

/// 배율을 따르는 진하기 식(interpolate linear zoom)의 값. 안의 값은 수나 `case`다
double _opacity(List<Object?> fade, double zoom, Map<String, int> props) {
  double value(Object? out) {
    if (out is num) return out.toDouble();
    final parts = out! as List<Object?>;
    expect(parts.first, 'case');
    for (var i = 1; i + 1 < parts.length; i += 2) {
      final [op, key, want] = parts[i]! as List<Object?>;
      expect([op, (key! as List<Object?>).first], ['==', 'get']);
      if (props[(key as List<Object?>).last] == want) return value(parts[i + 1]);
    }
    return value(parts.last);
  }

  expect(fade.take(3), ['interpolate', ['linear'], ['zoom']]);
  final stops = [for (var i = 3; i < fade.length; i += 2) ((fade[i]! as num).toDouble(), value(fade[i + 1]))];
  if (zoom <= stops.first.$1) return stops.first.$2;
  for (final (i, (at, to)) in stops.indexed.skip(1)) {
    final (before, from) = stops[i - 1];
    if (zoom <= at) return from + (to - from) * (zoom - before) / (at - before);
  }
  return stops.last.$2;
}

final _skip = File('assets/pack/manifest.json').existsSync() ? null : '팩이 없다';

final class _FileAssets implements PackAssets {
  @override
  Future<String> manifestText() => File('assets/pack/manifest.json').readAsString();

  @override
  Future<String?> signatureText() async => null;

  @override
  Future<Uint8List> fileBytes(String name) => File('assets/pack/$name').readAsBytes();
}

Future<void> _pumpPicker(
  WidgetTester tester, {
  required AppLocale locale,
  required double width,
  required double scale,
  required MapStyleChoice selected,
  required ValueChanged<MapStyleChoice> onSelected,
  Brightness brightness = Brightness.light,
}) async {
  tester.view.physicalSize = Size(width, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  LocaleSettings.setLocaleSync(locale);
  addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
  await tester.pumpWidget(
    TranslationProvider(
      child: MaterialApp(
        theme: appTheme(brightness),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: MapStylePicker(selected: selected, onSelected: onSelected),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  group('스타일 층', () {
    for (final (name, tokens) in [('라이트', AppTokens.light), ('다크', AppTokens.dark)]) {
      test('$name: 일반 지도 층은 물 위·도도부현 경계 아래에 꺼진 채로 든다', () {
        final layers = _layers(_bundled(tokens));
        final ids = [for (final layer in layers) layer['id']! as String];
        for (final id in standardMapLayers) {
          expect(ids, contains(id));
          final layer = layers.firstWhere((l) => l['id'] == id);
          expect((layer['layout']! as Map)['visibility'], 'none', reason: id);
        }
        expect(standardGroundLayers, contains(outsideMaskLayer));
        expect(outsideMaskLayer, 'japan-outside');
        final water = ids.indexOf('water');
        final border = ids.indexOf('pref-border');
        final rail = ids.indexOf(railLayer);
        final building = ids.indexOf('base-building');
        final outside = ids.indexOf(outsideMaskLayer);
        final roads = [
          for (final (i, id) in ids.indexed)
            if (id.startsWith('base-road-')) i,
        ];
        expect(roads, hasLength(9));
        expect(water, lessThan(building));
        for (final road in roads) {
          expect(building, lessThan(road));
          expect(road, lessThan(outside));
        }
        expect(outside, lessThan(border));
        expect(border, lessThan(rail));
        // 건물·도로·가림막은 한데 모여 물 바로 뒤에 들고, 그 뒤 주변국 땅과 그 선이 경계 바로 앞에 든다
        expect(ids.sublist(water + 1, border), [terrainWaterLayer, ...standardGroundLayers, terrainMaskLayer, foreignLandLayer, foreignCoastLayer, foreignBorderLayer]);
        // 철도·역·표식은 모두 가림막 위다
        for (final (i, layer) in layers.indexed) {
          final source = layer['source'];
          if (source == 'rail' || source == 'rail-osm' || source == soloLabelsSource) expect(i, greaterThan(outside), reason: '${layer['id']}');
        }
      });

      test('$name: 주변국 땅은 가림막 바로 위에 늘 보이는 불투명 면이고 테두리·국경선만 그 위, 도도부현 경계 아래에 온다', () {
        final layers = _layers(_bundled(tokens));
        final ids = [for (final layer in layers) layer['id']! as String];
        final foreign = ids.indexOf(foreignLandLayer);
        expect(foreignLandLayer, 'foreign-land');
        expect(ids.where((id) => id == foreignLandLayer), hasLength(1));
        // water < 건물·도로·지형 < outside < foreign-land < foreign-coast < foreign-border < pref-border
        expect(ids.indexOf('water'), lessThan(foreign));
        for (final id in [...standardGroundLayers, ...terrainMapLayers]) {
          expect(ids.indexOf(id), lessThan(foreign), reason: id);
        }
        // 가림막 바로 뒤에는 같은 모양의 지형 지도 물 색만 든다
        expect(ids.sublist(foreign - 2, foreign), [outsideMaskLayer, terrainMaskLayer]);
        expect(ids.sublist(foreign, foreign + 4), [foreignLandLayer, foreignCoastLayer, foreignBorderLayer, 'pref-border']);
        expect(ids.indexOf('japan-land'), lessThan(foreign));
        // 지도 스타일과 상관없이 보인다: 스타일이 켜고 끄는 층이 아니고, 꺼진 채로 들지 않는다
        expect([...standardMapLayers, ...terrainMapLayers], isNot(contains(foreignLandLayer)));
        final layer = layers[foreign];
        expect([layer['source'], layer['source-layer'], layer['type']], ['japan', 'foreign', 'fill']);
        expect(layer['layout'], isNull);
        expect(layer.containsKey('filter'), isFalse);
        expect(layer.containsKey('minzoom') || layer.containsKey('maxzoom'), isFalse);
        // 투명도 없이 토큰 한 색이다. 테두리는 따로 긋는다
        expect(layer['paint'], {'fill-color': _hex(tokens.mapForeignLand)});
        // 철도·역·표식은 모두 주변국 땅 위다
        for (final (i, l) in layers.indexed) {
          final source = l['source'];
          if (source == 'rail' || source == 'rail-osm' || source == soloLabelsSource) expect(i, greaterThan(foreign), reason: '${l['id']}');
        }
      });

      test('$name: 주변국 테두리와 국경선은 지도 스타일과 상관없이 얇은 실선이다', () {
        final layers = _layers(_bundled(tokens));
        for (final id in [foreignCoastLayer, foreignBorderLayer, countryNameLayer]) {
          final l = layers.singleWhere((l) => l['id'] == id);
          expect([...standardMapLayers, ...terrainMapLayers], isNot(contains(id)));
          expect((l['layout'] as Map?)?['visibility'], isNull, reason: id);
        }
        final coast = layers.singleWhere((l) => l['id'] == foreignCoastLayer), border = layers.singleWhere((l) => l['id'] == foreignBorderLayer);
        expect([coast['type'], coast['source'], coast['source-layer']], ['line', 'japan', 'foreign']);
        expect(coast.containsKey('filter') || coast.containsKey('minzoom') || coast.containsKey('maxzoom'), isFalse);
        expect(border['type'], 'line');
        for (final l in [coast, border]) {
          final paint = l['paint']! as Map;
          expect(paint['line-color'], _hex(tokens.mapForeignLine));
          expect(paint.containsKey('line-dasharray'), isFalse);
          final width = (paint['line-width'] as List).skip(3).toList();
          expect([for (var i = 1; i < width.length; i += 2) width[i] as num], everyElement(lessThanOrEqualTo(0.8)));
        }
        // 내장 배경이 없으면 층도 출처도 없다
        final bare = _layers(railStyle(tiles: '/x/rail.pmtiles', glyphs: '/x/glyph-{range}.pbf', tokens: tokens));
        expect(bare.map((l) => l['id']), isNot(anyElement(isIn([foreignCoastLayer, foreignBorderLayer, countryNameLayer]))));
      });

      test('$name: 국명은 전국이 보이는 배율에서만 보이고 모든 글자보다 나중에 자리를 잡는다', () {
        final layers = _layers(_bundled(tokens));
        final name = layers.singleWhere((l) => l['id'] == countryNameLayer);
        expect(name['filter'], ['==', ['get', 'kind'], 'country']);
        expect(name['maxzoom'], 6.0);
        expect(name.containsKey('minzoom'), isFalse);
        final paint = name['paint']! as Map;
        expect(paint['text-color'], _hex(tokens.mapForeignName));
        expect((paint['text-opacity'] as List).skip(3), [closeTo(5.2, 1e-9), 1, 6.0, 0]);
        // 도도부현 이름이 나타나는 배율과 겹쳐 이어진다
        expect(prefNameMinZoom, inInclusiveRange(5.2, countryNameMaxZoom));
        final symbols = [for (final l in layers) if (l['type'] == 'symbol' && (l['layout']! as Map).containsKey('text-field')) l['id']];
        expect(symbols.first, countryNameLayer);
      });

      test('$name: 온라인 배경의 바다는 z8부터 긋고, 그 아래는 호수·강만 긋는다(일반화된 바다 면이 魚釣島 같은 작은 섬을 덮지 않게)', () {
        final layers = _layers(_bundled(tokens));
        final ids = [for (final layer in layers) layer['id']! as String];
        final inland = layers[ids.indexOf(inlandWaterLayer)], water = layers[ids.indexOf('water')];
        expect(inlandWaterLayer, 'water-inland');
        expect(oceanMinZoom, 8.0);
        // 일본 땅 위·바다 바로 앞, 둘 다 온라인 배경의 water 층을 바다 색으로 칠한다
        expect(ids.indexOf('japan-land'), lessThan(ids.indexOf(inlandWaterLayer)));
        expect(ids.sublist(ids.indexOf(inlandWaterLayer), ids.indexOf('water') + 1), [inlandWaterLayer, terrainInlandWaterLayer, 'water']);
        for (final layer in [inland, water]) {
          expect([layer['source'], layer['source-layer'], layer['type']], ['base', 'water', 'fill']);
          expect(layer['paint'], {'fill-color': _hex(tokens.water)});
          expect(layer['layout'], isNull);
        }
        expect(inland['maxzoom'], oceanMinZoom);
        expect(inland.containsKey('minzoom'), isFalse);
        expect(inland['filter'], ['!=', ['get', 'class'], 'ocean']);
        expect(water['minzoom'], oceanMinZoom);
        expect(water.containsKey('maxzoom') || water.containsKey('filter'), isFalse);
        // 바다를 빼도 같은 색이다: 바탕이 바다 색이다
        expect(layers.first['paint'], {'background-color': _hex(tokens.water)});
      });

      test('$name: 도로는 class를 하나씩 골라 철도·뱃길·길은 그리지 않는다', () {
        final layers = _layers(_bundled(tokens));
        final roads = layers.where((l) => (l['id']! as String).startsWith('base-road-')).toList();
        final classes = <String>{};
        for (final road in roads) {
          expect(road['source'], 'base');
          expect(road['source-layer'], 'transportation');
          expect(road['type'], 'line');
          final layout = road['layout']! as Map;
          expect([layout['line-cap'], layout['line-join']], ['round', 'round']);
          final filter = road['filter']! as List<Object?>;
          final match = filter.whereType<List<Object?>>().firstWhere((part) => part.length == 3 && part[1] is List<Object?> && (part[1]! as List<Object?>).last == 'class');
          expect(match.first, '==');
          classes.add(match.last as String);
          // 터널은 흐리게
          final opacity = jsonEncode((road['paint']! as Map)['line-opacity']);
          expect(opacity, contains('tunnel'));
          expect(opacity, contains('0.45'));
        }
        expect(classes, {'service', 'minor', 'tertiary', 'secondary', 'primary', 'trunk', 'motorway'});
        final all = jsonEncode([for (final id in standardGroundLayers) layers.firstWhere((l) => l['id'] == id)]);
        for (final banned in ['rail', 'transit', 'aerialway', 'ferry', 'raceway', 'path', 'track']) {
          expect(_strings(jsonDecode(all)).where((s) => s == banned), isEmpty, reason: banned);
        }
        final minzoom = {for (final road in roads) road['id']: road['minzoom']};
        expect(minzoom, {
          'base-road-service': 14.5,
          'base-road-minor': 13,
          'base-road-tertiary': 11.5,
          'base-road-secondary': 10.5,
          'base-road-primary': 9.5,
          'base-road-trunk-casing': 10,
          'base-road-motorway-casing': 9,
          'base-road-trunk': 8,
          'base-road-motorway': 7,
        });
      });

      test('$name: 건물·도로·가림막은 종이색 토큰만 쓰고 파랑·빨강을 쓰지 않는다', () {
        final layers = _layers(_bundled(tokens));
        final colors = {
          for (final id in standardGroundLayers)
            for (final s in _strings((layers.firstWhere((l) => l['id'] == id))['paint']))
              if (s.startsWith('#')) s,
        };
        expect(colors, {
          _hex(tokens.mapBuilding),
          _hex(tokens.mapBuildingOutline),
          _hex(tokens.mapRoadMinor),
          _hex(tokens.mapRoadMajor),
          _hex(tokens.mapRoadExpress),
          _hex(tokens.mapRoadCasing),
          _hex(tokens.water),
        });
        for (final accent in [tokens.lineRidden, tokens.lineRiddenSoft, tokens.lineClosedRidden, tokens.walkTransfer]) {
          expect(colors, isNot(contains(_hex(accent))));
        }
        final building = layers.firstWhere((l) => l['id'] == 'base-building');
        expect([building['source'], building['source-layer'], building['type'], building['minzoom']], ['base', 'building', 'fill', 13]);
        expect((building['paint']! as Map)['fill-opacity'], [
          'interpolate',
          ['linear'],
          ['zoom'],
          13,
          0,
          14,
          0.85,
        ]);
        final mask = layers.firstWhere((l) => l['id'] == outsideMaskLayer);
        expect([mask['source'], mask['source-layer'], mask['type']], ['japan', 'outside', 'fill']);
        expect((mask['paint']! as Map)['fill-color'], _hex(tokens.water));
      });
    }

    for (final (name, tokens) in [('라이트', AppTokens.light), ('다크', AppTokens.dark)]) {
      Map<String, Object?> layer(List<Map<String, Object?>> layers, String id) => layers.firstWhere((l) => l['id'] == id);

      test('$name: 지형 층은 일본 땅 위·히트맵과 물 아래에 꺼진 채로 들고, 저배율 바다 면이 해저 음영을 덮는다', () {
        final layers = _layers(_bundled(tokens));
        final ids = [for (final l in layers) l['id']! as String];
        for (final id in terrainMapLayers) {
          expect(ids.where((i) => i == id), hasLength(1));
          expect((layer(layers, id)['layout']! as Map)['visibility'], 'none', reason: id);
        }
        // 땅 < 숲 < 고도 색 < 음영 < 바다 가림 < 작은 섬·해안 되살리기 < 히트맵 < 강줄기 < 호수·강 < 바다
        final land = ids.indexOf('japan-land');
        expect(ids.sublist(land + 1, ids.indexOf('water') + 1), [
          woodLayer,
          heightLayer,
          reliefLayer,
          reliefSeaLayer,
          reliefIsletLayer,
          reliefCoastLayer,
          for (var i = 0; i < heatLevels.length; i++) '$heatLayer$i',
          waterwayLayer,
          inlandWaterLayer,
          terrainInlandWaterLayer,
          'water',
        ]);
        // 지형 지도의 물 색은 덧칠하는 층 바로 위에 같은 모양으로 든다. 하나라도 빠지면 바다에 두 가지 색이 보인다
        expect(ids.sublist(land - 2, land), [terrainGroundLayer, stencilGuardLayer]);
        expect(layer(layers, terrainGroundLayer)['paint'], {'background-color': _hex(tokens.mapTerrainWater)});
        for (final (under, over) in [(inlandWaterLayer, terrainInlandWaterLayer), ('water', terrainWaterLayer), (outsideMaskLayer, terrainMaskLayer)]) {
          expect(ids.indexOf(over), ids.indexOf(under) + 1);
          final a = layer(layers, under), b = layer(layers, over);
          for (final key in ['type', 'source', 'source-layer', 'minzoom', 'maxzoom', 'filter']) {
            expect(b[key], a[key], reason: '$over $key');
          }
          expect(b['paint'], {'fill-color': _hex(tokens.mapTerrainWater)});
        }
        // 저배율은 바다 면만 골라 바다 색으로 덮고, 온라인 바다가 그려지는 배율(water)에서 이어받아 빈 배율이 없다
        final sea = layer(layers, reliefSeaLayer);
        expect([sea['source'], sea['source-layer'], sea['maxzoom'], sea.containsKey('minzoom')], ['base', 'water', oceanMinZoom, false]);
        expect(sea['filter'], ['==', ['get', 'class'], 'ocean']);
        expect(sea['paint'], {'fill-color': _hex(tokens.mapTerrainWater)});
        expect(layer(layers, 'water')['minzoom'], sea['maxzoom']);
        // 바다 면이 통째로 덮은 작은 섬은 땅 색 면으로 되살린다. 魚釣島도 든다
        final islet = layer(layers, reliefIsletLayer);
        expect([islet['type'], islet['maxzoom']], ['fill', oceanMinZoom]);
        expect(islet['paint'], {'fill-color': _hex(tokens.land)});
        final uotsuri = reliefIslets.where((i) => (i.ring[0] - 123.476).abs() < 0.05 && (i.ring[1] - 25.744).abs() < 0.03);
        expect(uotsuri.map((i) => i.to), [oceanMinZoom.toInt()]);
        // 해안은 내장 배경의 땅 가장자리를 따라 되살린다. 굵으면 섬이 바다 쪽으로 부푼다
        final coast = layer(layers, reliefCoastLayer);
        expect([coast['source'], coast['source-layer'], coast['type'], coast['maxzoom']], ['japan', 'land', 'line', oceanMinZoom]);
        final paint = coast['paint']! as Map;
        expect(paint['line-color'], _hex(tokens.land));
        expect(paint['line-width'], lessThanOrEqualTo(1.5));
        expect(paint.containsKey('line-offset'), isFalse);
        // 외국의 음영은 가림막과 주변국 땅이 덮는다
        expect(ids.indexOf(reliefLayer), lessThan(ids.indexOf(outsideMaskLayer)));
        expect(ids.indexOf(reliefLayer), lessThan(ids.indexOf(foreignLandLayer)));
      });

      test('$name: 산 음영과 숲은 히트맵 배율에서 약하고 도심 배율에서 사라진다', () {
        final layers = _layers(_bundled(tokens));
        double at(Object? expr, double zoom) {
          final stops = (expr! as List<Object?>).sublist(3).cast<num>();
          for (var i = 2; i < stops.length; i += 2) {
            if (zoom <= stops[i]) return stops[i - 1] + (stops[i + 1] - stops[i - 1]) * ((zoom - stops[i - 2]) / (stops[i] - stops[i - 2])).clamp(0, 1).toDouble();
          }
          return stops.last.toDouble();
        }

        final relief = layer(layers, reliefLayer);
        expect([relief['type'], relief['source']], ['hillshade', 'dem']);
        final strength = (relief['paint']! as Map)['hillshade-exaggeration'];
        for (final (low, high) in [(5.0, 7.0), (7.0, 9.5)]) {
          expect(at(strength, low), lessThan(at(strength, high)));
        }
        expect(at(strength, 13), lessThan(at(strength, 9.5) / 2));
        expect(at(strength, 15), 0);
        // 고도 색은 평야와 바다 밑을 비우고(해발 60m까지 투명) 도심 배율에서 사라진다
        final height = layer(layers, heightLayer);
        expect([height['type'], height['source']], ['color-relief', 'dem']);
        final heightPaint = height['paint']! as Map;
        expect(at(heightPaint['color-relief-opacity'], 13), lessThan(at(heightPaint['color-relief-opacity'], 9.5) / 2));
        expect(at(heightPaint['color-relief-opacity'], 15), 0);
        final ramp = heightPaint['color-relief-color'] as List;
        expect(ramp.take(3), ['interpolate', ['linear'], ['elevation']]);
        expect(ramp[3], greaterThan(0));
        expect(ramp[4], endsWith(', 0)'));
        final wood = layer(layers, woodLayer);
        expect([wood['source-layer'], wood['filter']], ['landcover', ['==', ['get', 'class'], 'wood']]);
        final opacity = (wood['paint']! as Map)['fill-opacity'];
        expect(at(opacity, 15.5), lessThan(at(opacity, 10) / 2));
        expect((relief['paint']! as Map)['hillshade-highlight-color'], _hex(tokens.mapReliefHighlight));
      });

      test('$name: 지명과 도로 번호는 선로 위·역 표식과 이름 아래라 겹치면 역 이름이 남는다', () {
        final layers = _layers(_bundled(tokens));
        final ids = [for (final l in layers) l['id']! as String];
        final first = ids.indexOf(standardLabelLayers.first);
        expect(ids.sublist(first, first + standardLabelLayers.length), standardLabelLayers);
        expect(ids.indexOf('$riddenJrLayer$osmSuffix'), lessThan(first));
        // 아이콘끼리 자리를 다투지 않는 반반 표식 말고는, 다른 글자·표식 층이 모두 위다. 더 아래는 국명뿐이다
        expect(ids[first - 1], countryNameLayer);
        for (final (i, l) in layers.indexed) {
          if (l['type'] != 'symbol' || l['id'] == countryNameLayer || standardLabelLayers.contains(l['id'])) continue;
          if ((l['layout']! as Map)['icon-ignore-placement'] == true) continue;
          expect(i, greaterThan(first), reason: '${l['id']}');
        }
        for (final id in standardLabelLayers) {
          expect((layer(layers, id)['layout']! as Map)['visibility'], 'none', reason: id);
        }
        // 도도부현 이름이 사라지는 배율에서 시 이름이 나타난다. 전국이 보이는 배율에는 지명이 없다
        expect(layer(layers, prefNameLayer)['minzoom'], greaterThan(5));
        // 도도부현 이름은 옆 현에 얹히지 않게 글자 반만큼 위아래로만 비킨다
        final prefLayout = layer(layers, prefNameLayer)['layout']! as Map;
        expect([prefLayout['text-radial-offset'], prefLayout['text-variable-anchor']], [0, ['center', 'bottom', 'top']]);
        // 서서히 바뀌는 0.3 동안만 함께 있어, 지명이 하나도 없는 배율이 없다
        final prefEnd = layer(layers, prefNameLayer)['maxzoom']! as num, cityStart = layer(layers, majorCityNameLayer)['minzoom']! as num;
        expect(prefEnd - cityStart, closeTo(0.3, 1e-9));
        expect(layer(layers, motorwayNumberLayer)['minzoom'], 10);
        expect(layer(layers, trunkNumberLayer)['minzoom'], 11.5);
      });
    }

    test('지명은 앱에 든 표에서만 온다: 온라인 배경의 지명·산 이름 층을 쓰지 않는다', () {
      for (final l in _layers(_bundled(AppTokens.light))) {
        expect(l['source-layer'], isNot(isIn(['place', 'mountain_peak', 'park', 'water_name', 'poi', 'aerodrome_label'])), reason: '${l['id']}');
      }
    });

    test('지명 이름표: 세 언어 모두 47개 도도부현과 시 이름이 빠짐없이 든다', () {
      addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
      expect(prefLabelSpots, hasLength(47));
      for (final locale in AppLocale.values) {
        LocaleSettings.setLocaleSync(locale);
        final features = (placeLabelsGeoJson()['features']! as List<Object?>).cast<Map<String, Object?>>();
        expect(features, hasLength(47 + cityLabels.length + 6));
        final names = [for (final f in features) (f['properties']! as Map)['name'] as String];
        expect(names.take(47), locale.translations.prefNames);
        expect(names.every((name) => name.trim().isNotEmpty), isTrue);
        final pattern = switch (locale) {
          AppLocale.ko => RegExp(r'^[가-힣]+$'),
          AppLocale.ja => RegExp(r'^[^a-zA-Z가-힣]+$'),
          AppLocale.en => RegExp(r"^[A-Za-z' -]+$"),
        };
        for (final name in names) {
          expect(name, matches(pattern));
        }
      }
      // 1단계의 맨 앞은 현청 소재지·정령시 52곳이다
      expect(cityLabels.where((c) => c.tier == 1).length, greaterThanOrEqualTo(52));
    });

    test('시 이름표는 3단계다: 시마다 층이 하나이고, 큰 시부터 나타나며, 2단계는 역 이름보다 먼저 다 보인다', () {
      final layers = _layers(_bundled(AppTokens.light));
      Map<String, Object?> of(String id) => layers.singleWhere((l) => l['id'] == id);
      final tiers = [majorCityNameLayer, cityNameLayer, minorCityNameLayer];
      expect([for (final id in tiers) of(id)['minzoom']], [8.3, 9.0, 10.0]);
      expect([for (final id in tiers) of(id)['maxzoom']], [13.5, 13.5, 13.5]);
      expect([for (final id in tiers) (of(id)['layout']! as Map)['text-size']], [12, 11, 10.5]);
      expect(cityNameMinZoom + 0.3, lessThan(stationLabelMinZoom));
      // 겹치면 위 층이 먼저 자리를 잡으므로 아래부터 3·2·1단계다
      final ids = [for (final l in layers) l['id']];
      expect([for (final id in tiers.reversed) ids.indexOf(id)], [for (var i = 0; i < 3; i++) ids.indexOf(minorCityNameLayer) + i]);

      final cities = [
        for (final f in (placeLabelsGeoJson()['features']! as List<Object?>).cast<Map<String, Object?>>())
          if (!const ['pref', 'country'].contains((f['properties']! as Map)['kind'])) (f['properties']! as Map)['kind'],
      ];
      expect(cities, [for (final c in cityLabels) const ['major', 'city', 'minor'][c.tier - 1]]);
      for (final (id, kind) in [(majorCityNameLayer, 'major'), (cityNameLayer, 'city'), (minorCityNameLayer, 'minor')]) {
        expect(of(id)['filter'], ['==', ['get', 'kind'], kind]);
      }

      // 표의 차례가 곧 자리를 잡는 차례다: 현청 소재지·정령시 > 지방 거점 > 외딴 소거점
      final order = [for (final c in cityLabels) c.ja];
      expect([for (final c in cityLabels) c.tier], orderedEquals([for (final c in cityLabels) c.tier]..sort()));
      expect(order.indexOf('富山市'), lessThan(order.indexOf('姫路市')));
      for (final small in ['滝川市', '富良野市', '室蘭市']) {
        expect(order.indexOf('旭川市'), lessThan(order.indexOf(small)), reason: small);
        expect(order.indexOf('函館市'), lessThan(order.indexOf(small)), reason: small);
      }
    });

    test('일반·지형 지도는 시 이름표의 세 층을 모두 켜고 플레인은 켜지 않는다', () {
      for (final id in [majorCityNameLayer, cityNameLayer, minorCityNameLayer]) {
        expect([for (final s in MapStyleChoice.values) mapLayerShown(id, s)], [for (final s in MapStyleChoice.values) s != MapStyleChoice.plain], reason: id);
      }
    });

    test('국명은 세 언어 모두 일본을 뺀 6개국이고 접사를 붙이지 않는다', () {
      addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
      const names = {
        AppLocale.ko: ['러시아', '대한민국', '북한', '중국', '대만', '필리핀'],
        AppLocale.en: ['Russia', 'South Korea', 'North Korea', 'China', 'Taiwan', 'Philippines'],
        AppLocale.ja: ['ロシア', '韓国', '北朝鮮', '中国', '台湾', 'フィリピン'],
      };
      for (final locale in AppLocale.values) {
        LocaleSettings.setLocaleSync(locale);
        final countries = [
          for (final f in (placeLabelsGeoJson()['features']! as List<Object?>).cast<Map<String, Object?>>())
            if ((f['properties']! as Map)['kind'] == 'country') f,
        ];
        expect([for (final f in countries) (f['properties']! as Map)['name']], names[locale]);
        expect([for (final f in countries) (f['geometry']! as Map)['coordinates']], [for (final (lat, lon) in countryLabelSpots) [lon, lat]]);
      }
    });

    test('육상 국경선은 일본에 닿지 않는다: 도로 번호 범위(일본 둘레) 안에 한 점도 없다', () {
      expect(foreignBorders, isNotEmpty);
      for (final line in foreignBorders) {
        expect(line.length.isEven && line.length >= 4, isTrue);
        for (var i = 0; i < line.length; i += 2) {
          expect(_nearJapan(line[i + 1], line[i]), isFalse, reason: '${line[i + 1]}, ${line[i]}');
        }
      }
    });

    test('도로 번호는 일본 범위 안에서만 고른다: 한국·사할린·대만·北方領土·竹島는 밖이다', () {
      for (final (name, lat, lon) in [
        ('東京', 35.68, 139.76), ('対馬 比田勝', 34.65, 129.47), ('根室 納沙布', 43.385, 145.816), ('羅臼', 44.02, 145.19), ('稚内 宗谷岬', 45.52, 141.94),
        ('礼文', 45.44, 141.03), ('与那国', 24.46, 122.99), ('魚釣島', 25.745, 123.475), ('那覇', 26.21, 127.68), ('父島', 27.09, 142.19), //
      ]) {
        expect(_nearJapan(lat, lon), isTrue, reason: name);
      }
      for (final (name, lat, lon) in [
        ('부산', 35.1, 129.04), ('거제', 34.85, 128.65), ('제주', 33.45, 126.55), ('울릉도', 37.5, 130.87), ('竹島', 37.241, 131.866), ('国後 泊', 43.75, 145.45),
        ('国後 古釜布', 44.03, 145.86), ('色丹', 43.85, 146.8), ('水晶島', 43.43, 145.9), ('択捉', 45.23, 147.88), ('사할린', 46.0, 142.2), ('臺北', 25.03, 121.56), //
      ]) {
        expect(_nearJapan(lat, lon), isFalse, reason: name);
      }
      final layers = _layers(_bundled(AppTokens.light));
      for (final (id, roadClass) in [(motorwayNumberLayer, 'motorway'), (trunkNumberLayer, 'trunk')]) {
        final filter = layers.firstWhere((l) => l['id'] == id)['filter']! as List<Object?>;
        expect(filter.first, 'all');
        expect(filter, contains(equals(['==', ['get', 'class'], roadClass])));
        // 나들목 번호는 도로 번호가 아니다
        expect(filter, contains(equals(['!=', ['get', 'subclass'], 'junction'])));
        final within = filter.whereType<List<Object?>>().singleWhere((part) => part.first == 'within');
        expect((within[1]! as Map)['coordinates'], [roadNumberArea]);
      }
    });

    test('일본 땅 바로 앞에 온 세계를 덮는 투명한 면이 있다: 타일이 덜 온 화면에서 땅이 빠진 채 남지 않게 한다', () {
      final style = jsonDecode(_bundled(AppTokens.light)) as Map<String, Object?>;
      final source = (style['sources']! as Map)[stencilGuardLayer] as Map;
      expect([source['type'], source['maxzoom'], source['buffer']], ['geojson', 0, 0]);
      final ring = (((source['data'] as Map)['geometry'] as Map)['coordinates'] as List).single as List;
      expect({for (final at in ring) (at as List).first}, {-180, 180});
      expect(ring.first, ring.last);
      final layers = _layers(_bundled(AppTokens.light));
      final at = layers.indexWhere((l) => l['id'] == stencilGuardLayer);
      expect(layers[at + 1]['id'], 'japan-land');
      expect(layers[at], {
        'id': stencilGuardLayer,
        'type': 'fill',
        'source': stencilGuardLayer,
        'paint': {'fill-color': '#000000', 'fill-opacity': 0, 'fill-antialias': false},
      });
      // 내장 배경이 없으면 채울 땅도 없다
      expect(jsonEncode(jsonDecode(railStyle(tiles: '/x/rail.pmtiles', tokens: AppTokens.light))), isNot(contains(stencilGuardLayer)));
    });

    test('지도 스타일은 쌓인다: 플레인 ⊂ 일반 ⊂ 지형', () {
      List<String> shown(MapStyleChoice style) => [
        for (final id in [...standardMapLayers, ...terrainMapLayers])
          if (mapLayerShown(id, style)) id,
      ];
      expect(shown(MapStyleChoice.plain), isEmpty);
      expect(shown(MapStyleChoice.standard), standardMapLayers);
      expect(shown(MapStyleChoice.terrain), [...standardMapLayers, ...terrainMapLayers]);
      // 스타일이 꺼진 채로 드는 층은 단독 보기 층과 스포트라이트의 흐린 철도망 말고 모두 여기서 켠다
      for (final l in _layers(_bundled(AppTokens.light))) {
        if ((l['layout'] as Map?)?['visibility'] != 'none' || l['source'] == soloLabelsSource || '${l['id']}'.startsWith(RegExp('$railDimLayer|$railClosedDimLayer'))) continue;
        expect(mapLayerShown(l['id']! as String, MapStyleChoice.terrain), isTrue, reason: '${l['id']}');
      }
    });

    test('고도 타일: Terrarium 부호화와 출처 표시. 온라인 배경을 바꾼 시험 빌드는 원래 주소로 나가지 않는다', () {
      final style = jsonDecode(_bundled(AppTokens.light)) as Map<String, Object?>;
      final dem = (style['sources']! as Map<String, Object?>)['dem']! as Map<String, Object?>;
      expect([dem['type'], dem['encoding'], dem['tileSize'], dem['maxzoom']], ['raster-dem', 'terrarium', 256, 15]);
      final url = (dem['tiles']! as List).single as String;
      expect(url, endsWith('/terrarium/{z}/{x}/{y}.png'));
      // 시험 빌드의 약속은 --dart-define=NORIORI_ONLINE_BASE=…로 돌릴 때 확인된다
      expect(url, const bool.hasEnvironment('NORIORI_ONLINE_BASE') ? isNot(contains('amazonaws')) : startsWith('https://s3.amazonaws.com/elevation-tiles-prod/'));
      expect(dem['attribution'], allOf(contains('Terrain Tiles'), contains('U.S. Geological Survey'), contains('NOAA')));
    });

    test('지형 색: 숲과 낮은 산은 초록, 높은 산과 그늘은 갈색, 물은 하늘색이고 노선이 묻히지 않는다. 다크의 능선은 땅보다 밝다', () {
      double contrast(Color a, Color b) {
        final (x, y) = (a.computeLuminance(), b.computeLuminance());
        return (x > y ? x + 0.05 : y + 0.05) / (x > y ? y + 0.05 : x + 0.05);
      }

      for (final tokens in [AppTokens.light, AppTokens.dark]) {
        // 숲은 평야와 갈릴 만큼 초록이되 땅보다 튀지 않는다 (사용자 의견 2026-12-24)
        expect(contrast(tokens.mapWood, tokens.land), lessThan(1.35));
        for (final green in [tokens.mapWood, tokens.mapHeightLow, tokens.mapHeightMid]) {
          expect(green.g, greaterThan(math.max(green.r, green.b)));
          for (final ridden in [tokens.lineRiddenJr, tokens.lineRidden, tokens.lineUnridden]) {
            expect(contrast(green, ridden), greaterThan(2.2), reason: '$green $ridden');
          }
        }
        for (final brown in [tokens.mapHeightHigh, tokens.mapHeightPeak, tokens.mapReliefShadow]) {
          expect(brown.r > brown.g && brown.g > brown.b, isTrue);
        }
        for (final blue in [tokens.mapTerrainWater, tokens.mapWaterway]) {
          expect(blue.b > blue.g && blue.g > blue.r, isTrue);
          expect(contrast(blue, tokens.lineRidden), greaterThan(2.2));
        }
        expect(contrast(tokens.mapWaterway, tokens.land), lessThan(contrast(tokens.lineUnridden, tokens.land)));
      }
      expect(AppTokens.dark.mapReliefHighlight.computeLuminance(), greaterThan(AppTokens.dark.land.computeLuminance()));
    });

    test('도로는 철도선 사이에서 조용하다: 땅과의 대비가 미승 선보다 작다', () {
      double contrast(Color a, Color b) {
        final (x, y) = (a.computeLuminance(), b.computeLuminance());
        return (x > y ? x + 0.05 : y + 0.05) / (x > y ? y + 0.05 : x + 0.05);
      }

      for (final tokens in [AppTokens.light, AppTokens.dark]) {
        final rail = contrast(tokens.lineUnridden, tokens.land);
        for (final road in [tokens.mapRoadMinor, tokens.mapRoadMajor, tokens.mapRoadExpress, tokens.mapRoadCasing, tokens.mapBuilding]) {
          expect(contrast(road, tokens.land), lessThan(rail));
        }
      }
    });

    test('주변국 테두리와 국명은 일본의 경계선·보조 글자보다 약하다 (대비)', () {
      double contrast(Color a, Color b) {
        final (x, y) = (a.computeLuminance(), b.computeLuminance());
        return (x > y ? x + 0.05 : y + 0.05) / (x > y ? y + 0.05 : x + 0.05);
      }

      for (final tokens in [AppTokens.light, AppTokens.dark]) {
        final line = contrast(tokens.mapForeignLine, tokens.mapForeignLand);
        expect(line, greaterThan(1.2));
        expect(line, lessThan(contrast(tokens.lineClosedUnridden, tokens.land)));
        // 바다 쪽에서도 땅보다 또렷하다
        expect(contrast(tokens.mapForeignLine, tokens.water), greaterThan(contrast(tokens.mapForeignLand, tokens.water)));
        final name = contrast(tokens.mapForeignName, tokens.mapForeignLand);
        expect(name, greaterThan(2.2));
        expect(name, lessThan(contrast(tokens.textMuted, tokens.land)));
      }
    });

    test('주변국 땅 색: 일본 땅보다 바다에 가깝고, 해안선은 알아볼 만하다 (ΔE·대비 불변식)', () {
      // CIE L*a*b*(D65)와 ΔE76
      List<double> lab(Color c) {
        double lin(double v) => v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
        final (r, g, b) = (lin(c.r), lin(c.g), lin(c.b));
        final x = (0.4124 * r + 0.3576 * g + 0.1805 * b) / 0.95047;
        final y = 0.2126 * r + 0.7152 * g + 0.0722 * b;
        final z = (0.0193 * r + 0.1192 * g + 0.9505 * b) / 1.08883;
        double f(double t) => t > 0.008856 ? math.pow(t, 1 / 3).toDouble() : 7.787 * t + 16 / 116;
        return [116 * f(y) - 16, 500 * (f(x) - f(y)), 200 * (f(y) - f(z))];
      }

      double de(Color a, Color b) {
        final (p, q) = (lab(a), lab(b));
        return math.sqrt([for (var i = 0; i < 3; i++) (p[i] - q[i]) * (p[i] - q[i])].reduce((a, b) => a + b));
      }

      expect(AppTokens.light.mapForeignLand, const Color(0xFFD3D3D0));
      expect(AppTokens.dark.mapForeignLand, const Color(0xFF222B33));
      for (final tokens in [AppTokens.light, AppTokens.dark]) {
        final foreign = tokens.mapForeignLand;
        final seaGap = de(foreign, tokens.water), japanGap = de(foreign, tokens.land);
        // 바다와 해안선을 분명히 알아볼 만큼 다르다(라이트 8.3, 다크 7.1)
        expect(seaGap, greaterThanOrEqualTo(7));
        // 일본 땅과는 확연히 다르다(라이트 11.2, 다크 9.8)
        expect(japanGap, greaterThanOrEqualTo(9));
        // 흐린 땅: 일본 땅보다 바다 쪽에 있다. 바다와의 차이가 일본 땅과 바다의 차이보다, 일본 땅과의 차이보다 작다
        expect(seaGap, lessThan(de(tokens.land, tokens.water)));
        expect(seaGap, lessThan(japanGap));
        // 강조색이 아니다
        for (final accent in [tokens.lineRidden, tokens.lineRiddenJr, tokens.lineRiddenSoft, tokens.lineClosedRidden, tokens.walkTransfer]) {
          expect(foreign, isNot(accent));
        }
      }
    });

    test('곧 탈 구간 흐린 실선 색: 탄 선과 같은 갈래이고 한 단계 물러선다 (ΔE·대비 불변식, DESIGN §5.5·§7.1)', () {
      List<double> lab(Color c) {
        double lin(double v) => v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
        final (r, g, b) = (lin(c.r), lin(c.g), lin(c.b));
        final x = (0.4124 * r + 0.3576 * g + 0.1805 * b) / 0.95047;
        final y = 0.2126 * r + 0.7152 * g + 0.0722 * b;
        final z = (0.0193 * r + 0.1192 * g + 0.9505 * b) / 1.08883;
        double f(double t) => t > 0.008856 ? math.pow(t, 1 / 3).toDouble() : 7.787 * t + 16 / 116;
        return [116 * f(y) - 16, 500 * (f(x) - f(y)), 200 * (f(y) - f(z))];
      }

      double de(Color a, Color b) {
        final (p, q) = (lab(a), lab(b));
        return math.sqrt([for (var i = 0; i < 3; i++) (p[i] - q[i]) * (p[i] - q[i])].reduce((a, b) => a + b));
      }

      double contrast(Color a, Color b) {
        final (x, y) = (a.computeLuminance(), b.computeLuminance());
        return (x > y ? x + 0.05 : y + 0.05) / (x > y ? y + 0.05 : x + 0.05);
      }

      expect((AppTokens.light.mapLinePlannedJr, AppTokens.light.mapLinePlanned), (const Color(0xFF62B180), const Color(0xFF75A3E9)));
      expect((AppTokens.dark.mapLinePlannedJr, AppTokens.dark.mapLinePlanned), (const Color(0xFF2C9155), const Color(0xFF4981C8)));
      // 지도 밖(목록·승차권·배너·날짜 대화상자)의 예정 색은 그대로다
      expect((AppTokens.light.linePlannedJr, AppTokens.light.linePlanned), (const Color(0xFF4C9C6C), const Color(0xFF6A88E0)));
      expect((AppTokens.dark.linePlannedJr, AppTokens.dark.linePlanned), (const Color(0xFF308E55), const Color(0xFF3A7AF0)));
      // 땅 쪽으로 섞는 몫과 탄 선과의 ΔE 아래 끝. 다크는 미승 회색이 밝아 덜 섞는다 (사용자 결정 2026-12-22)
      for (final (tokens, faded, apart) in [(AppTokens.light, .4, 25), (AppTokens.dark, .24, 16)]) {
        for (final (planned, ridden) in [(tokens.mapLinePlannedJr, tokens.lineRiddenJr), (tokens.mapLinePlanned, tokens.lineRiddenOther)]) {
          // 탄 선 색을 땅 쪽으로 섞은 불투명 색이다(채널마다 반올림 1 이내)
          for (final (p, r, l) in [(planned.r, ridden.r, tokens.land.r), (planned.g, ridden.g, tokens.land.g), (planned.b, ridden.b, tokens.land.b)]) {
            expect(((p - (r * (1 - faded) + l * faded)) * 255).abs(), lessThanOrEqualTo(1));
          }
          expect(planned.a, 1);
          // 땅 위에서 보이고(라이트 2.27 이상), 탄 선보다는 덜 진하다
          expect(contrast(planned, tokens.land), greaterThanOrEqualTo(2.2));
          expect(contrast(planned, tokens.land), lessThan(contrast(ridden, tokens.land)));
          // 탄 선과 구별된다. 같은 갈래라 아주 멀지는 않다
          expect(contrast(planned, ridden), greaterThanOrEqualTo(1.5));
          expect(de(planned, ridden), inInclusiveRange(apart, 45));
          // 미승 선(먹)·폐선 빨강·도보 주황과 헷갈리지 않는다
          expect(de(planned, tokens.lineUnridden), greaterThanOrEqualTo(33));
          expect(de(planned, tokens.lineClosedRidden), greaterThanOrEqualTo(60));
          expect(de(planned, tokens.walkTransfer), greaterThanOrEqualTo(60));
        }
        // JR 녹색과 그 밖 파랑은 곧 탈 선끼리도 갈린다
        expect(de(tokens.mapLinePlannedJr, tokens.mapLinePlanned), greaterThanOrEqualTo(60));
      }
      // 다크: 미승 회색에 크게 뒤지지 않는다. 40%를 섞던 때는 1.7이라 전국 배율에서 가라앉았다
      for (final planned in [AppTokens.dark.mapLinePlannedJr, AppTokens.dark.mapLinePlanned]) {
        expect(contrast(planned, AppTokens.dark.land), greaterThanOrEqualTo(4.4));
        expect(contrast(planned, AppTokens.dark.lineUnridden), lessThan(1.3));
      }
    });

    test('곧 탈 구간 굵기: 모든 줌에서 미승 선(전국·단독 보기)보다 0.2 이상 굵고 탄 선보다 가늘다 (DESIGN §5.5)', () {
      List<num> widths(Map<String, Object?> layer) {
        final expr = (layer['paint']! as Map<String, Object?>)['line-width']! as List<Object?>;
        // ['interpolate', ['linear'], ['zoom'], z4, w, z8, w, ...]
        return [for (var i = 4; i < expr.length; i += 2) expr[i]! as num];
      }

      for (final tokens in [AppTokens.light, AppTokens.dark]) {
        final layers = _layers(_bundled(tokens));
        Map<String, Object?> layer(String id) => layers.firstWhere((l) => l['id'] == id);
        final unridden = widths(layer(railLayer)), solo = widths(layer(railSoloLayer)), ridden = widths(layer(riddenJrLayer));
        expect(widths(layer(riddenOtherLayer)), ridden);
        for (final id in plannedLayers) {
          final planned = widths(layer(id));
          expect(planned, plannedWidths);
          for (var i = 0; i < planned.length; i++) {
            expect(planned[i], greaterThanOrEqualTo(math.max(unridden[i], solo[i]) + 0.2 - 1e-9), reason: '$id z${[4, 8, 11, 14, 17][i]}');
            expect(planned[i], lessThan(ridden[i]), reason: '$id z${[4, 8, 11, 14, 17][i]}');
          }
        }
      }
    });

    test('지도 탭은 주변국 땅에 반응하지 않는다: 탭 조회는 철도 층 이름을 늘 적어 묻는다', () {
      final source = File('lib/features/map/ui/map_home_screen.dart').readAsStringSync();
      expect(source, isNot(contains(foreignLandLayer)));
      expect(source, isNot(contains('foreignLandLayer')));
      // queryRenderedFeatures는 층 목록을 꼭 넘긴다(null이면 모든 층을 묻는다)
      final calls = RegExp(r'queryRenderedFeatures\w*\(([^)]*)\)').allMatches(source).map((m) => m.group(1)!).toList();
      expect(calls, isNotEmpty);
      for (final args in calls) {
        expect(args.split(',').map((a) => a.trim()).elementAt(1), 'layers');
      }
    });

    test('내장 배경이 없으면 온라인 지도도 일반 지도 층도 가림막도 없다 (9-2회차 결정 4-7)', () {
      final text = railStyle(tiles: '/x/rail.pmtiles', osmTiles: '/x/rail-osm.pmtiles', glyphs: '/x/glyph-{range}.pbf', tokens: AppTokens.light);
      final style = jsonDecode(text) as Map<String, Object?>;
      expect((style['sources']! as Map<String, Object?>).keys, isNot(contains('base')));
      expect((style['sources']! as Map<String, Object?>).keys, isNot(contains('japan')));
      expect(text, isNot(contains('http')));
      final ids = {for (final layer in _layers(text)) layer['id']};
      for (final id in [...standardMapLayers, ...terrainMapLayers]) {
        expect(ids, isNot(contains(id)));
      }
      // 고도 타일과 지명 출처도 없다
      expect((style['sources']! as Map<String, Object?>).keys, isNot(anyElement(isIn(['dem', placeLabelsSource]))));
      expect(text, isNot(contains('outside')));
      // 주변국 땅도 내장 배경에 있다
      expect(ids, isNot(contains(foreignLandLayer)));
      expect(text, isNot(contains('foreign')));
      expect(text, isNot(contains('transportation')));
    });

    test('지도 스타일은 스타일 글에 들지 않는다: 고를 때 스타일을 다시 싣지 않는다', () {
      // railStyle은 지도 스타일 인자가 없고, 같은 입력이면 같은 글이다
      expect(_bundled(AppTokens.light), _bundled(AppTokens.light));
    });
  });

  group('폐역과 지금 역', () {
    for (final (name, osm) in [('선형 파일 둘', true), ('선형 파일 하나', false)]) {
      test('$name: 폐역의 점·승강장·통합 노드 층은 모두 지금 역의 점·승강장 층보다 아래다', () {
        final layers = _layers(railStyle(tiles: '/x/rail.pmtiles', osmTiles: osm ? '/x/rail-osm.pmtiles' : null, tokens: AppTokens.light));
        final ids = [for (final layer in layers) layer['id']! as String];
        final suffixes = ['', if (osm) osmSuffix];
        List<String> both(String id) => [for (final suffix in suffixes) '$id$suffix'];
        final order = [...both(stationClosedLayer), ...both(platformClosedLayer), hubNodeClosedLayer, ...both(stationLayer), ...both(platformLayer)];
        expect([for (final id in ids) if (order.contains(id)) id], order);
        // 탄 표시는 모든 바탕 점 위, 통합 노드 아래다
        for (final id in [for (final mark in markLayers(platformMarkBase)) ...both(mark)]) {
          expect(ids.indexOf(id), greaterThan(ids.indexOf(order.last)), reason: id);
          expect(ids.indexOf(id), lessThan(ids.indexOf(hubNodeLayer)), reason: id);
        }
        // 통합 노드 두 층은 폐역과 지금 역을 남김없이 겹침 없이 나누고, 테 색만 다르다. 한 층에 두면 z11에서 폐역 환승역(御成門)이 지금 역의 점을 덮었다
        final [shut, open] = [for (final id in [hubNodeClosedLayer, hubNodeLayer]) layers.singleWhere((l) => l['id'] == id)];
        expect(shut['filter'], closedFilter(true));
        expect(open['filter'], ['!=', ['get', 'closed'], 1]);
        final (paint, now) = (shut['paint']! as Map, open['paint']! as Map);
        expect({for (final key in now.keys) if (jsonEncode(paint[key]) != jsonEncode(now[key])) key}, {'circle-stroke-color'});
      });
    }

    test('고른 폐역의 고리는 환승역이었어도 폐역 점과 함께 나타나고, 지금 역의 고리는 그대로다', () {
      final layers = _layers(_bundled(AppTokens.light));
      Object? fade(String id) => (layers.firstWhere((l) => l['id'] == id)['paint']! as Map)['circle-stroke-opacity'];
      double at(Object? fade, double zoom, {required int closed, required int hub}) => _opacity(fade! as List<Object?>, zoom, {'closed': closed, 'hub': hub});
      for (final suffix in ['', osmSuffix]) {
        final ring = fade('$selectedStationLayer$suffix');
        for (var zoom = 8.0; zoom <= 13; zoom += 0.25) {
          for (final hub in [0, 1]) {
            expect(at(ring, zoom, closed: 1, hub: hub), at(fade('$stationClosedLayer$suffix'), zoom, closed: 1, hub: hub), reason: '폐역 z$zoom hub $hub');
            expect(at(ring, zoom, closed: 0, hub: hub), at(fade('$stationLayer$suffix'), zoom, closed: 0, hub: hub), reason: '지금 역 z$zoom hub $hub');
          }
        }
        expect([for (final zoom in [9.5, 11.5, 12.0]) at(ring, zoom, closed: 1, hub: 1)], [0, 0, 1]);
        expect([for (final zoom in [8.5, 9.5, 11.0]) at(ring, zoom, closed: 0, hub: 1)], [0, 1, 1]);
      }
      // 탄 폐역의 고리는 탄 표시를 따른다: 폐역 점(z11.5)보다 먼저 보이는 표시에 고리가 늦지 않는다
      for (final suffix in ['', osmSuffix]) {
        expect(fade('$selectedRiddenStationLayer$suffix'), fade('${markLayer(stationMarkBase, StationMark.passed, 'closed')}$suffix'));
      }
      expect(selectedStationFilter(const {7}, showClosed: true, closed: true), contains(equals(closedFilter(true))));
      expect(selectedStationFilter(const {7}, showClosed: true), isNot(contains(equals(closedFilter(true)))));
      // 환승역의 고리는 통합 노드를 따른다
      expect(fade(selectedHubLayer), fade(hubNodeLayer));
      expect(fade(selectedHubLayer), fade(hubNodeClosedLayer));
    });
  });

  group('저장', () {
    Future<SettingStore> store() async {
      final dir = Directory.systemTemp.createTempSync('map-style');
      final db = UserDb(openDirect(File('${dir.path}/user.sqlite')));
      addTearDown(() async {
        await db.close();
        dir.deleteSync(recursive: true);
      });
      return SettingStore(db);
    }

    test('저장된 값이 없으면 플레인이다', () async {
      expect(await readMapStyleChoice(await store()), MapStyleChoice.plain);
    });

    test('저장한 대로 읽힌다. 앞 판에서 저장한 값의 이름은 그대로다', () async {
      final settings = await store();
      await settings.write('map_style', 'standard');
      expect(await readMapStyleChoice(settings), MapStyleChoice.standard);
      await settings.write('map_style', 'plain');
      expect(await readMapStyleChoice(settings), MapStyleChoice.plain);
      await settings.write('map_style', 'terrain');
      expect(await readMapStyleChoice(settings), MapStyleChoice.terrain);
      expect([for (final style in MapStyleChoice.values) style.name], ['plain', 'standard', 'terrain']);
    });

    test('모르는 값은 플레인이다', () async {
      final settings = await store();
      await settings.write('map_style', 'satellite');
      expect(await readMapStyleChoice(settings), MapStyleChoice.plain);
    });

    test('시험 기본값과 시작할 때 읽은 값', () {
      final plain = ProviderContainer();
      addTearDown(plain.dispose);
      expect(plain.read(mapStyleChoiceProvider), MapStyleChoice.plain);
      final standard = ProviderContainer(overrides: [initialMapStyleProvider.overrideWithValue(MapStyleChoice.standard)]);
      addTearDown(standard.dispose);
      expect(standard.read(mapStyleChoiceProvider), MapStyleChoice.standard);
    });

    test('고르면 바로 바뀌고 다음 시작에도 남는다', () async {
      final dir = Directory.systemTemp.createTempSync('map-style-pack');
      final outcome = await ColdStart(
        paths: StorePaths(dir),
        assets: _FileAssets(),
        appBuild: 19,
        connect: openDirect,
        interpreter: (db) async => RideInterpreter(Network(await NetworkReader(db).read())),
        now: () => DateTime.now().millisecondsSinceEpoch,
      ).run();
      final session = (outcome as StartReady).session;
      addTearDown(() async {
        await session.close();
        dir.deleteSync(recursive: true);
      });
      final container = ProviderContainer(overrides: [sessionProvider.overrideWithValue(session)]);
      addTearDown(container.dispose);
      expect(container.read(mapStyleChoiceProvider), MapStyleChoice.plain);
      await container.read(mapStyleChoiceProvider.notifier).set(MapStyleChoice.standard);
      expect(container.read(mapStyleChoiceProvider), MapStyleChoice.standard);
      expect(await SettingStore(session.db).read('map_style'), 'standard');
      expect(await readMapStyleChoice(SettingStore(session.db)), MapStyleChoice.standard);
    }, skip: _skip);
  });

  group('고르기 시트', () {
    for (final locale in AppLocale.values) {
      for (final (width, scale) in [(320.0, maxTextScale), (360.0, 1.0)]) {
        testWidgets('${locale.languageCode} 폭 $width 글자 $scale배: 넘치지 않고 세 칸을 고를 수 있다', (tester) async {
          final picked = <MapStyleChoice>[];
          await _pumpPicker(tester, locale: locale, width: width, scale: scale, selected: MapStyleChoice.plain, onSelected: picked.add);
          expect(tester.takeException(), isNull);
          final t = locale.translations.map;
          for (final label in [t.mapStyle, t.mapStylePlain, t.mapStylePlainDesc, t.mapStyleStandard, t.mapStyleStandardDesc, t.mapStyleTerrain, t.mapStyleTerrainDesc]) {
            expect(find.text(label), findsOneWidget, reason: label);
          }
          // 글이 잘리지 않는다
          for (final paragraph in tester.renderObjectList<RenderParagraph>(find.byType(RichText))) {
            expect(paragraph.didExceedMaxLines, isFalse);
          }
          // 칸은 48dp 넘게 높고 화면 폭 안에 있다
          for (final label in [t.mapStylePlain, t.mapStyleStandard, t.mapStyleTerrain]) {
            final option = tester.getRect(find.ancestor(of: find.text(label), matching: find.byType(InkWell)).first);
            expect(option.height, greaterThanOrEqualTo(48));
            expect(option.left, greaterThanOrEqualTo(0));
            expect(option.right, lessThanOrEqualTo(width));
          }
          await tester.tap(find.text(t.mapStyleStandard));
          await tester.tap(find.text(t.mapStylePlainDesc));
          await tester.tap(find.text(t.mapStyleTerrain));
          expect(picked, [MapStyleChoice.standard, MapStyleChoice.plain, MapStyleChoice.terrain]);
        });
      }
    }

    testWidgets('고른 칸은 선택됨으로 읽히고 이름과 설명을 함께 읽는다', (tester) async {
      final handle = tester.ensureSemantics();
      await _pumpPicker(tester, locale: AppLocale.ko, width: 360, scale: 1, selected: MapStyleChoice.standard, onSelected: (_) {}, brightness: Brightness.dark);
      final t = AppLocale.ko.translations.map;
      expect(
        tester.getSemantics(find.bySemanticsLabel('${t.mapStyleStandard}, ${t.mapStyleStandardDesc}')),
        matchesSemantics(
          label: '${t.mapStyleStandard}, ${t.mapStyleStandardDesc}',
          isButton: true,
          hasSelectedState: true,
          isSelected: true,
          isInMutuallyExclusiveGroup: true,
          hasTapAction: true,
        ),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('${t.mapStylePlain}, ${t.mapStylePlainDesc}')),
        matchesSemantics(
          label: '${t.mapStylePlain}, ${t.mapStylePlainDesc}',
          isButton: true,
          hasSelectedState: true,
          isSelected: false,
          isInMutuallyExclusiveGroup: true,
          hasTapAction: true,
        ),
      );
      handle.dispose();
    });
  });
}
