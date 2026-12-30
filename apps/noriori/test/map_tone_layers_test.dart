import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/theme/tokens.dart';
import 'package:noriori/features/map/map_style.dart';
import 'package:noriori/features/map/ui/map_legend_sheet.dart';
import 'package:noriori/features/map/ui/split_marker.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart' show MarkPaint, StationMark, StationPaints;

import 'shown_text.dart';

/// 지도의 JR 녹색·그 밖 파랑 (DESIGN §7.1·§7.2): 토큰, 층 쌓기, 탄 점 필터, 반반 표식 그림, 범례.
List<Map<String, Object?>> _layers(String style) =>
    ((jsonDecode(style) as Map<String, Object?>)['layers']! as List<Object?>).cast<Map<String, Object?>>();

String _style(AppTokens tokens) => railStyle(
      tiles: '/x/rail.pmtiles',
      osmTiles: '/x/rail-osm.pmtiles',
      baseTiles: '/x/base.pmtiles',
      glyphs: '/x/glyph-{range}.pbf',
      tokens: tokens,
    );

String _hex(Color color) => '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

double _contrast(Color a, Color b) {
  final (x, y) = (a.computeLuminance(), b.computeLuminance());
  return (x > y ? x + 0.05 : y + 0.05) / (x > y ? y + 0.05 : x + 0.05);
}

Map<String, Object?> _layer(List<Map<String, Object?>> layers, String id) => layers.firstWhere((l) => l['id'] == id);

Future<void> _pumpLegend(
  WidgetTester tester, {
  required AppLocale locale,
  required bool showClosed,
  bool heat = false,
  int? year,
  double width = 320,
  double scale = maxTextScale,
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
        home: Scaffold(body: MapLegend(showClosed: showClosed, heat: heat, year: year)),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  group('토큰', () {
    test('JR 녹색은 땅과의 대비가 파랑과 같은 수준이다 (라이트 4.08, 다크 7.02)', () {
      expect(AppTokens.light.lineRiddenJr, const Color(0xFF00873C));
      expect(AppTokens.dark.lineRiddenJr, const Color(0xFF34B868));
      expect(_contrast(AppTokens.light.lineRiddenJr, AppTokens.light.land), closeTo(4.08, 0.01));
      expect(_contrast(AppTokens.dark.lineRiddenJr, AppTokens.dark.land), closeTo(7.02, 0.01));
      for (final tokens in [AppTokens.light, AppTokens.dark]) {
        expect(_contrast(tokens.lineRiddenJr, tokens.land), greaterThanOrEqualTo(_contrast(tokens.lineRidden, tokens.land) - 0.01));
      }
    });
  });

  group('층', () {
    for (final (name, tokens) in [('라이트', AppTokens.light), ('다크', AppTokens.dark)]) {
      test('$name: 탄 선은 그 밖(파랑) 위에 JR(녹색)이고 탄 폐선은 빨강 그대로다. OSM 파일도 같다', () {
        final layers = _layers(_style(tokens));
        final ids = [for (final layer in layers) layer['id']! as String];
        for (final suffix in ['', osmSuffix]) {
          final other = ids.indexOf('$riddenOtherLayer$suffix');
          final jr = ids.indexOf('$riddenJrLayer$suffix');
          final closed = ids.indexOf('$riddenClosedLayer$suffix');
          expect([other, jr, closed], everyElement(greaterThanOrEqualTo(0)));
          expect(closed, lessThan(other));
          expect(other, lessThan(jr));
          expect((_layer(layers, '$riddenOtherLayer$suffix')['paint']! as Map)['line-color'], _hex(tokens.lineRidden));
          expect((_layer(layers, '$riddenJrLayer$suffix')['paint']! as Map)['line-color'], _hex(tokens.lineRiddenJr));
          expect((_layer(layers, '$riddenClosedLayer$suffix')['paint']! as Map)['line-color'], _hex(tokens.lineClosedRidden));
          expect(
            (_layer(layers, '$riddenJrLayer$suffix')['paint']! as Map)['line-width'],
            (_layer(layers, '$riddenOtherLayer$suffix')['paint']! as Map)['line-width'],
          );
        }
        expect(ids, isNot(contains('rail-ridden')));
      });

      test('$name: 녹색은 지도의 탄 선과 점에만 쓴다. 히트맵은 파랑 그대로다', () {
        final layers = _layers(_style(tokens));
        final green = _hex(tokens.lineRiddenJr);
        final users = {
          for (final layer in layers)
            if (jsonEncode(layer).contains(green)) layer['id'],
        };
        expect(users, {
          riddenJrLayer,
          '$riddenJrLayer$osmSuffix',
          for (final suffix in ['', osmSuffix])
            for (final base in [stationMarkBase, platformMarkBase])
              for (final state in markStates) '${markLayer(base, state, 'jr')}$suffix',
          for (final state in markStates) markLayer(hubMarkBase, state, 'jr'),
        });
        for (final level in heatLevels.indexed) {
          expect((_layer(layers, '$heatLayer${level.$1}')['paint']! as Map)['fill-color'], _hex(tokens.lineRidden));
        }
      });
    }

    test('옛 안쪽 환승 표시(hubmark)는 없고, 탄 환승역은 통합 노드와 같은 크기·테로 덧그린다', () {
      final layers = _layers(_style(AppTokens.light));
      expect(jsonEncode(layers), isNot(contains('hubmark')));
      final hub = _layer(layers, hubNodeLayer)['paint']! as Map;
      for (final id in markLayers(hubMarkBase)) {
        final layer = _layer(layers, id);
        expect(layer['source-layer'], 'hubnode');
        final paint = layer['paint']! as Map;
        expect(paint['circle-radius'], hub['circle-radius']);
        // 테는 통합 노드와 같다. 일반 역 점 크기(one 1)면 일반 역 탄 표시처럼 1.5다
        const one = ['==', ['coalesce', ['get', 'one'], 0], 1];
        expect(paint['circle-stroke-width'], ['case', one, 1.5, (hub['circle-stroke-width']! as List).last]);
        expect(paint['circle-opacity'], isNotNull);
      }
      // 지나감은 바탕색 가운데에 색 테, 밟음은 색으로 꽉 찬 원이다
      final passed = _layer(layers, markLayer(hubMarkBase, StationMark.passed, 'jr'))['paint']! as Map;
      final stepped = _layer(layers, markLayer(hubMarkBase, StationMark.stepped, 'jr'))['paint']! as Map;
      expect([passed['circle-color'], passed['circle-stroke-color']], [_hex(AppTokens.light.surface), _hex(AppTokens.light.lineRiddenJr)]);
      expect([stepped['circle-color'], stepped['circle-stroke-color']], [_hex(AppTokens.light.lineRiddenJr), _hex(AppTokens.light.lineRiddenJr)]);
      final hubIndex = layers.indexWhere((l) => l['id'] == hubNodeLayer);
      final platformIndex = layers.indexWhere((l) => l['id'] == platformLayer);
      for (final id in markLayers(platformMarkBase)) {
        final idx = layers.indexWhere((l) => l['id'] == id);
        expect(_layer(layers, id)['source-layer'], 'platformmark');
        expect(_layer(layers, id)['minzoom'], platformMinZoom);
        expect(idx, greaterThan(platformIndex), reason: id);
        expect(idx, lessThan(hubIndex), reason: id);
      }
    });

    test('탄 점 층은 폐선·그 밖·JR 차례로 쌓고 반반 표식이 그 위다. 일반 역은 OSM 파일에도 같은 층이 있다', () {
      final ids = [for (final layer in _layers(_style(AppTokens.light))) layer['id']! as String];
      for (final suffix in ['', osmSuffix]) {
        for (final state in markStates) {
          final order = [for (final tone in markTones) ids.indexOf('${markLayer(stationMarkBase, state, tone)}$suffix')];
          expect(order, everyElement(greaterThanOrEqualTo(0)));
          expect([...order]..sort(), order);
        }
        final splits = [for (final id in stationSplitLayers) ids.indexOf('$id$suffix')];
        expect(splits, everyElement(greaterThan(ids.indexOf('${markLayer(stationMarkBase, StationMark.stepped, 'jr')}$suffix'))));
        expect(splits, everyElement(lessThan(ids.indexOf('$stationNameLayer$suffix'))));
      }
    });

    test('반반 표식은 화면 기준으로 서고 겹쳐도 다 보이며, 배율 12에서 큰 그림으로 바뀌고 바탕 원과 같은 크기다', () {
      for (final (tokens, dark) in [(AppTokens.light, false), (AppTokens.dark, true)]) {
        final layers = _layers(_style(tokens));
        // 통합 노드의 반반 표식은 one 1(지금 승강장 하나만 남은 환승역의 폐선 끈 통합 노드)이면 일반 역 그림을 일반 역 점 크기(z9 1.5 → z14 4)로 띄운다.
        // (층, 그림 갈래, 타일 층, z9 반지름, z14 반지름, 그림 크기, one 갈래만 보는가)
        const one = ['==', ['coalesce', ['get', 'one'], 0], 1];
        for (final (ids, kind, sourceLayer, r9, r14, tiers, branch) in [
          (stationSplitLayers, 'station', 'station', 2.0, 5.0, stationSplitTiers, null),
          (hubSplitLayers, 'hub', 'hubnode', 2.8, 7.0, hubSplitTiers, false),
          (hubSplitLayers, 'station', 'hubnode', 1.5, 4.0, stationSplitTiers, true),
        ]) {
          Object? pick(Object? value) {
            if (branch == null) return value;
            expect(value, isA<List<Object?>>().having((c) => c[0], 'case', 'case').having((c) => c[1], 'one', one));
            return (value! as List<Object?>)[branch ? 2 : 3];
          }

          for (final (i, id) in ids.indexed) {
            final layer = _layer(layers, id);
            expect([layer['type'], layer['source-layer']], ['symbol', sourceLayer]);
            final layout = layer['layout']! as Map;
            expect(layout['icon-rotation-alignment'], 'viewport');
            expect([layout['icon-allow-overlap'], layout['icon-ignore-placement']], [true, true]);
            final code = splitCodes[i];
            final image = layout['icon-image']! as List<Object?>;
            expect([image[0], image[1], pick(image[2]), image[3], pick(image[4])], [
              'step',
              ['zoom'],
              splitImage(kind, code, large: false, dark: dark),
              splitTierZoom,
              splitImage(kind, code, large: true, dark: dark),
            ]);
            final size = layout['icon-size']! as List<Object?>;
            final stops = {for (var k = 3; k < size.length; k += 2) size[k]! as num: pick(size[k + 1])! as num};
            final stroke = tiers.small.stroke;
            expect(stops[9], closeTo((r9 + stroke) / (tiers.small.radius + stroke), 1e-3));
            expect(stops[14], closeTo((r14 + stroke) / (tiers.large.radius + stroke), 1e-3));
            final at12 = r9 + (r14 - r9) * 3 / 5 + stroke;
            expect(stops[splitTierZoom], closeTo(at12 / (tiers.large.radius + stroke), 1e-3));
            expect(stops[splitTierZoom - 0.001], closeTo(at12 / (tiers.small.radius + stroke), 1e-3));
            expect((layer['paint']! as Map)['icon-opacity'], isNotNull);
          }
        }
        // 큰 그림의 z14 바깥 반지름은 바탕 원과 같다(크기 1)
        expect(((_layer(layers, hubSplitLayer('dd'))['layout']! as Map)['icon-size'] as List).last, contains(1.0));
      }
      final lightNames = splitImages(dark: false).map((image) => image.name).toSet();
      final darkNames = splitImages(dark: true).map((image) => image.name).toSet();
      expect(lightNames, hasLength(16));
      expect(darkNames, hasLength(16));
      expect(lightNames.intersection(darkNames), isEmpty);
    });
  });

  group('탄 점 필터', () {
    const live = 0, closed = 1;
    List<Object> part(int state, List<Object> match) => ['all', ['==', ['get', 'closed'], state], match];
    List<Object> g(List<String> values) => ['match', ['to-string', ['get', 'g']], values, true, false];

    test('일반 역은 갈래대로 고르고 환승역 배치의 역(sh)은 뺀다. 번호는 문자열로 맞춘다', () {
      final filters = markFilters(
        const StationPaints(sites: {
          12: MarkPaint(StationMark.passed, jr: StationMark.passed),
          3: MarkPaint(StationMark.stepped, other: StationMark.stepped),
          7: MarkPaint(StationMark.passed, jr: StationMark.passed, other: StationMark.stepped),
        }),
        showClosed: true,
      );
      expect(filters[markLayer(stationMarkBase, StationMark.passed, 'jr')], ['all', ['!', ['has', 'sh']], part(live, g(['12']))]);
      expect(filters[markLayer(stationMarkBase, StationMark.stepped, 'other')], ['all', ['!', ['has', 'sh']], part(live, g(['3']))]);
      expect(filters[stationSplitLayer('rd')], ['all', ['!', ['has', 'sh']], part(live, g(['7']))]);
      for (final code in ['rr', 'dr', 'dd']) {
        expect(filters[stationSplitLayer(code)], ['all', ['!', ['has', 'sh']], ['==', ['get', 'closed'], -1]]);
      }
      // 폐역(closed 1)은 갈래와 상관없이 빨강이다
      expect(filters[markLayer(stationMarkBase, StationMark.passed, 'closed')], ['all', ['!', ['has', 'sh']], part(closed, g(['7', '12']))]);
      expect(filters[markLayer(stationMarkBase, StationMark.stepped, 'closed')], ['all', ['!', ['has', 'sh']], part(closed, g(['3']))]);
    });

    test('폐선만 탄 지금 역은 폐선을 켜면 빨강, 끄면 칠하지 않고, 폐역도 칠하지 않는다', () {
      const paints = StationPaints(
        sites: {5: MarkPaint(StationMark.passed)},
        hubs: {'sh_x': MarkPaint(StationMark.stepped)},
        platforms: {'n_x': MarkPaint(StationMark.passed)},
      );
      final on = markFilters(paints, showClosed: true);
      expect(on[markLayer(stationMarkBase, StationMark.passed, 'closed')], [
        'all',
        ['!', ['has', 'sh']],
        ['any', part(live, g(['5'])), part(closed, g(['5']))],
      ]);
      expect(on[markLayer(hubMarkBase, StationMark.stepped, 'closed')], [
        'all',
        // 폐선을 켠 화면은 폐선 섞인 환승역의 모든 승강장 한 벌(sc a)에 칠한다
        ['!=', ['coalesce', ['get', 'sc'], ''], 'o'],
        ['any', part(live, ['match', ['get', 'sh'], ['sh_x'], true, false]), part(closed, ['match', ['get', 'sh'], ['sh_x'], true, false])],
      ]);
      final off = markFilters(paints, showClosed: false);
      for (final id in [...markLayers(stationMarkBase), ...markLayers(hubMarkBase), ...markLayers(platformMarkBase)]) {
        expect(jsonEncode(off[id]), contains('-1'), reason: id);
      }
      expect(off[markLayer(stationMarkBase, StationMark.passed, 'closed')], ['all', ['!', ['has', 'sh']], ['==', ['get', 'closed'], -1]]);
    });

    test('승강장 노드는 반반 없이 한 색이고 층 이름마다 필터가 하나씩 있다', () {
      final filters = markFilters(const StationPaints(), showClosed: true);
      expect(filters.keys.toSet(), {
        ...markLayers(stationMarkBase),
        ...stationSplitLayers,
        ...markLayers(hubMarkBase),
        ...hubSplitLayers,
        ...markLayers(platformMarkBase),
      });
      expect(splitCode(const MarkPaint(StationMark.stepped, jr: StationMark.stepped, other: StationMark.passed)), 'dr');
    });
  });

  group('반반 표식 그림', () {
    testWidgets('폭이 짝수 픽셀이고 왼쪽은 녹색, 오른쪽은 파랑이며 이음매가 픽셀 경계에 있다', (tester) async {
      final tokens = AppTokens.light;
      await tester.runAsync(() async {
        for (final ratio in [2.0, 2.625, 3.0]) {
          for (final tier in [hubSplitTiers.small, hubSplitTiers.large, stationSplitTiers.small, stationSplitTiers.large]) {
            final png = await splitMarkerPng(
              tier: tier,
              left: tokens.lineRiddenJr,
              right: tokens.lineRidden,
              center: tokens.surface,
              leftSolid: true,
              rightSolid: true,
              pixelRatio: ratio,
            );
            expect(png.sublist(1, 4), 'PNG'.codeUnits);
            final width = ByteData.sublistView(png, 16, 20).getUint32(0);
            final height = ByteData.sublistView(png, 20, 24).getUint32(0);
            expect(width.isEven, isTrue, reason: '$tier × $ratio');
            expect(height, width);
            expect(width, greaterThanOrEqualTo(((tier.radius + tier.stroke) * 2 * ratio).ceil()));
          }
        }
        Future<(int, ByteData)> pixels(bool leftSolid, bool rightSolid) async {
          final image = await splitMarkerImage(
            tier: hubSplitTiers.large,
            left: tokens.lineRiddenJr,
            right: tokens.lineRidden,
            center: tokens.surface,
            leftSolid: leftSolid,
            rightSolid: rightSolid,
            pixelRatio: 3,
          );
          final data = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
          final width = image.width;
          image.dispose();
          return (width, data);
        }

        Color at(int width, ByteData data, int x, int y) {
          final i = (y * width + x) * 4;
          return Color.fromARGB(data.getUint8(i + 3), data.getUint8(i), data.getUint8(i + 1), data.getUint8(i + 2));
        }

        final (width, solid) = await pixels(true, true);
        final middle = width ~/ 2;
        expect(width, 54);
        // 가운데 줄: 이음매 바로 왼쪽 열은 녹색, 바로 오른쪽 열은 파랑이다(섞인 픽셀 없음)
        expect(at(width, solid, middle - 1, middle), tokens.lineRiddenJr);
        expect(at(width, solid, middle, middle), tokens.lineRidden);
        expect(at(width, solid, middle ~/ 2, middle), tokens.lineRiddenJr);
        expect(at(width, solid, middle + middle ~/ 2, middle), tokens.lineRidden);
        // 모서리는 비어 있다
        expect(at(width, solid, 0, 0).a, 0);
        // rd: 왼쪽은 테(가운데가 바탕색), 오른쪽은 꽉 찬 반원
        final (_, rd) = await pixels(false, true);
        expect(at(width, rd, middle - 3, middle), tokens.surface);
        expect(at(width, rd, 1, middle), tokens.lineRiddenJr);
        expect(at(width, rd, middle + 3, middle), tokens.lineRidden);
      });
    });
  });

  group('범례', () {
    for (final locale in AppLocale.values) {
      testWidgets('${locale.languageCode}: 320dp·가장 큰 글자에서 넘치지 않고 네 묶음이 다 보인다', (tester) async {
        await _pumpLegend(tester, locale: locale, showClosed: true, heat: true, year: 1990);
        expect(tester.takeException(), isNull);
        final t = locale.translations.map;
        for (final text in [t.legend, t.legendLines, t.legendStations, t.closed, t.legendOther, t.legendRiddenJr, t.legendRiddenOther, t.legendMixed, locale.translations.transferKind.indirect]) {
          await tester.scrollUntilVisible(find.text(text), 40, scrollable: find.byType(Scrollable).first);
          expect(find.text(text), findsOneWidget, reason: text);
        }
        await tester.scrollUntilVisible(findShown(t.yearHint), 40, scrollable: find.byType(Scrollable).first);
        expect(find.textContaining(t.legendHeat), findsOneWidget);
        expect(find.text(t.legendOff), findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets('${locale.languageCode}: 폐선을 끄면 폐선 묶음을 흐리게 하고 「표시 꺼짐」을 단다', (tester) async {
        await _pumpLegend(tester, locale: locale, showClosed: false, brightness: Brightness.dark);
        expect(tester.takeException(), isNull);
        final t = locale.translations.map;
        await tester.scrollUntilVisible(find.text(t.legendClosedUnknown), 40, scrollable: find.byType(Scrollable).first);
        expect(find.text(t.legendOff), findsOneWidget);
        final dim = find.ancestor(of: find.text(t.legendClosedRidden), matching: find.byType(Opacity));
        expect(tester.widget<Opacity>(dim.first).opacity, 0.45);
        // 다른 묶음은 흐리지 않다
        expect(find.ancestor(of: find.text(locale.translations.transferKind.indirect), matching: find.byType(Opacity)), findsNothing);
        // 히트맵과 옛 철도망 안내는 그것을 켰을 때만이다
        expect(find.textContaining(t.legendHeat), findsNothing);
        expect(findShown(t.yearHint), findsNothing);
      });
    }

    testWidgets('범례 단추: 44dp 누름 자리, 32dp 둥근 판, 구분선 테, 읽는 이름은 「범례」이고 누르면 끌기 손잡이가 있는 시트가 열린다', (tester) async {
      LocaleSettings.setLocaleSync(AppLocale.ko);
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        TranslationProvider(
          child: MaterialApp(
            theme: appTheme(Brightness.light),
            home: Scaffold(
              body: Builder(
                builder: (context) => Align(
                  alignment: Alignment.bottomLeft,
                  child: MapLegendButton(visible: true, onPressed: () => showMapLegend(context, showClosed: true, heat: false)),
                ),
              ),
            ),
          ),
        ),
      );
      final target = tester.getSize(find.byType(MapLegendButton));
      expect(target.width >= 44 && target.height >= 44, isTrue);
      final disc = tester.widget<DecoratedBox>(
        find.descendant(of: find.byType(MapLegendButton), matching: find.byType(DecoratedBox)).first,
      );
      final decoration = disc.decoration as BoxDecoration;
      expect(decoration.shape, BoxShape.circle);
      expect((decoration.border! as Border).top.color, AppTokens.light.hairline);
      expect(find.bySemanticsLabel('범례'), findsOneWidget);
      await tester.tap(find.byType(MapLegendButton));
      await tester.pumpAndSettle();
      expect(find.byType(MapLegend), findsOneWidget);
      expect(tester.widget<BottomSheet>(find.byType(BottomSheet)).showDragHandle, isTrue);
      semantics.dispose();
    });

    for (final (platform, info) in [(TargetPlatform.iOS, MapInfoMark.ios), (TargetPlatform.android, MapInfoMark.android)]) {
      testWidgets('범례 원은 출처(i) 원과 크기·세로 축이 같고 틈은 8~10dp, 누름 자리는 (i)를 가리지 않는다 (${platform.name})', (tester) async {
        for (final width in [320.0, 390.0, 1024.0]) {
          tester.view.physicalSize = Size(width, 800);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final taps = <String>[];
          // 시트 위 끝이 y=600인 지도. (i)는 지도 엔진이 그리므로 잰 원을 그 자리에 둔다
          const sheet = 200.0;
          await tester.pumpWidget(TranslationProvider(
            child: MaterialApp(
              theme: appTheme(Brightness.light).copyWith(platform: platform),
              home: Stack(children: [
                Positioned.fill(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => taps.add('map'))),
                Positioned(
                  left: info.center.dx - info.size / 2,
                  bottom: sheet + info.center.dy - info.size / 2,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => taps.add('info'),
                    child: SizedBox.square(key: const ValueKey('info'), dimension: info.size),
                  ),
                ),
                Positioned(
                  left: 0,
                  bottom: sheet + MapLegendButton.bottomOf(platform),
                  child: MapLegendButton(visible: true, onPressed: () => taps.add('legend')),
                ),
              ]),
            ),
          ));
          final mark = tester.getRect(find.byKey(const ValueKey('info')));
          final disc = tester.getRect(find.descendant(of: find.byType(MapLegendButton), matching: find.byType(DecoratedBox)).first);
          expect(disc.width, moreOrLessEquals(mark.width, epsilon: .01));
          expect(disc.height, moreOrLessEquals(disc.width, epsilon: .01));
          expect(disc.center.dx, moreOrLessEquals(mark.center.dx, epsilon: .01));
          expect(mark.top - disc.bottom, inInclusiveRange(8, 10));
          final target = tester.getRect(find.byType(MapLegendButton));
          expect(target.overlaps(mark), isFalse);
          expect(target.left, 0);
          for (final (at, who) in [
            (disc.center, 'legend'),
            (Offset(disc.center.dx, disc.bottom + 2), 'legend'),
            (Offset(disc.center.dx, disc.bottom + 7), 'legend'),
            (Offset(disc.center.dx, disc.top - 12), 'legend'),
            (Offset(mark.center.dx, mark.top + 1), 'info'),
            (mark.center, 'info'),
          ]) {
            taps.clear();
            await tester.tapAt(at);
            expect(taps, [who], reason: '$width $at');
          }
        }
      });
    }

    testWidgets('범례 단추를 숨기면 누를 수 없고 읽히지 않는다', (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        TranslationProvider(
          child: MaterialApp(
            theme: appTheme(Brightness.dark),
            home: Scaffold(body: Center(child: MapLegendButton(visible: false, onPressed: () => taps++))),
          ),
        ),
      );
      await tester.tap(find.byType(MapLegendButton), warnIfMissed: false);
      expect(taps, 0);
      expect(find.bySemanticsLabel('범례'), findsNothing);
    });

    test('시트가 지도의 반 이상을 덮으면 범례 단추를 숨긴다', () {
      expect(legendButtonVisible(sheetHeight: 0, mapHeight: 800), isTrue);
      expect(legendButtonVisible(sheetHeight: 399, mapHeight: 800), isTrue);
      expect(legendButtonVisible(sheetHeight: 400, mapHeight: 800), isFalse);
    });
  });
}
