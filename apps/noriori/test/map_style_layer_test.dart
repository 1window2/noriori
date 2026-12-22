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
import 'package:noriori/features/map/ui/map_style_picker.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

/// 지도 스타일(플레인·일반) (DESIGN §7.2). 일반 지도 층은 스타일에 꺼진 채로 들고 화면이 보임만 바꾼다.
List<Map<String, Object?>> _layers(String style) => ((jsonDecode(style) as Map<String, Object?>)['layers']! as List<Object?>).cast<Map<String, Object?>>();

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
        expect(standardMapLayers, contains(outsideMaskLayer));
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
        // 일반 지도 층은 한데 모여 물 바로 뒤에 들고, 그 뒤 주변국 땅이 경계 바로 앞에 든다
        expect(ids.sublist(water + 1, border), [...standardMapLayers, foreignLandLayer]);
        // 철도·역·표식은 모두 가림막 위다
        for (final (i, layer) in layers.indexed) {
          final source = layer['source'];
          if (source == 'rail' || source == 'rail-osm' || source == soloLabelsSource) expect(i, greaterThan(outside), reason: '${layer['id']}');
        }
      });

      test('$name: 주변국 땅은 가림막 바로 위·도도부현 경계 바로 아래에 늘 보이는 불투명 면이다', () {
        final layers = _layers(_bundled(tokens));
        final ids = [for (final layer in layers) layer['id']! as String];
        final foreign = ids.indexOf(foreignLandLayer);
        expect(foreignLandLayer, 'foreign-land');
        expect(ids.where((id) => id == foreignLandLayer), hasLength(1));
        // water < 일반 지도 층 < foreign-land < pref-border, outside < foreign-land < pref-border
        expect(ids.indexOf('water'), lessThan(foreign));
        for (final id in standardMapLayers) {
          expect(ids.indexOf(id), lessThan(foreign), reason: id);
        }
        expect(ids.indexOf(outsideMaskLayer), foreign - 1);
        expect(ids.indexOf('pref-border'), foreign + 1);
        expect(ids.indexOf('japan-land'), lessThan(foreign));
        // 플레인·일반 모두 보인다: 일반 지도 층이 아니고, 꺼진 채로 들지 않는다
        expect(standardMapLayers, isNot(contains(foreignLandLayer)));
        final layer = layers[foreign];
        expect([layer['source'], layer['source-layer'], layer['type']], ['japan', 'foreign', 'fill']);
        expect(layer['layout'], isNull);
        expect(layer.containsKey('filter'), isFalse);
        expect(layer.containsKey('minzoom') || layer.containsKey('maxzoom'), isFalse);
        // 테두리(국경선·해안선)도 투명도도 없이 토큰 한 색이다
        expect(layer['paint'], {'fill-color': _hex(tokens.mapForeignLand)});
        // 철도·역·표식은 모두 주변국 땅 위다
        for (final (i, l) in layers.indexed) {
          final source = l['source'];
          if (source == 'rail' || source == 'rail-osm' || source == soloLabelsSource) expect(i, greaterThan(foreign), reason: '${l['id']}');
        }
      });

      test('$name: 온라인 배경의 바다는 z8부터 긋고, 그 아래는 호수·강만 긋는다(일반화된 바다 면이 魚釣島 같은 작은 섬을 덮지 않게)', () {
        final layers = _layers(_bundled(tokens));
        final ids = [for (final layer in layers) layer['id']! as String];
        final inland = layers[ids.indexOf(inlandWaterLayer)], water = layers[ids.indexOf('water')];
        expect(inlandWaterLayer, 'water-inland');
        expect(oceanMinZoom, 8.0);
        // 일본 땅 위·바다 바로 앞, 둘 다 온라인 배경의 water 층을 바다 색으로 칠한다
        expect(ids.indexOf('japan-land'), lessThan(ids.indexOf(inlandWaterLayer)));
        expect(ids.indexOf(inlandWaterLayer), ids.indexOf('water') - 1);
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
        final all = jsonEncode([for (final id in standardMapLayers) layers.firstWhere((l) => l['id'] == id)]);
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
          for (final id in standardMapLayers)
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
      for (final id in standardMapLayers) {
        expect(ids, isNot(contains(id)));
      }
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

    test('일반·플레인은 저장한 대로 읽힌다', () async {
      final settings = await store();
      await settings.write('map_style', 'standard');
      expect(await readMapStyleChoice(settings), MapStyleChoice.standard);
      await settings.write('map_style', 'plain');
      expect(await readMapStyleChoice(settings), MapStyleChoice.plain);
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
        appBuild: 13,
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
        testWidgets('${locale.languageCode} 폭 $width 글자 $scale배: 넘치지 않고 두 칸을 고를 수 있다', (tester) async {
          final picked = <MapStyleChoice>[];
          await _pumpPicker(tester, locale: locale, width: width, scale: scale, selected: MapStyleChoice.plain, onSelected: picked.add);
          expect(tester.takeException(), isNull);
          final t = locale.translations.map;
          for (final label in [t.mapStyle, t.mapStylePlain, t.mapStylePlainDesc, t.mapStyleStandard, t.mapStyleStandardDesc]) {
            expect(find.text(label), findsOneWidget, reason: label);
          }
          // 글이 잘리지 않는다
          for (final paragraph in tester.renderObjectList<RenderParagraph>(find.byType(RichText))) {
            expect(paragraph.didExceedMaxLines, isFalse);
          }
          // 칸은 48dp 넘게 높고 화면 폭 안에 있다
          for (final label in [t.mapStylePlain, t.mapStyleStandard]) {
            final option = tester.getRect(find.ancestor(of: find.text(label), matching: find.byType(InkWell)).first);
            expect(option.height, greaterThanOrEqualTo(48));
            expect(option.left, greaterThanOrEqualTo(0));
            expect(option.right, lessThanOrEqualTo(width));
          }
          await tester.tap(find.text(t.mapStyleStandard));
          await tester.tap(find.text(t.mapStylePlainDesc));
          expect(picked, [MapStyleChoice.standard, MapStyleChoice.plain]);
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
