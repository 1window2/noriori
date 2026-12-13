import 'dart:convert';
import 'dart:io';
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
        // 일반 지도 층은 한데 모여 물 바로 뒤에서 경계 바로 앞까지다
        expect(ids.sublist(water + 1, border), standardMapLayers);
        // 철도·역·표식은 모두 가림막 위다
        for (final (i, layer) in layers.indexed) {
          final source = layer['source'];
          if (source == 'rail' || source == 'rail-osm' || source == soloLabelsSource) expect(i, greaterThan(outside), reason: '${layer['id']}');
        }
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
        appBuild: 4,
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
