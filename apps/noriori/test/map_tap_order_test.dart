import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/theme/tokens.dart';
import 'package:noriori/features/map/map_style.dart';
import 'package:noriori/features/map/ui/map_home_screen.dart';

/// 환승역 탭 판정과 이름 3단 배치 (DESIGN §7.5, 13회차).
void main() {
  group('환승역 탭 판정 차례', () {
    // 통합 노드는 (0, 0), 승강장 노드는 (13, 0)에 있다(dp)
    const features = {hubNodeLayer: [(0.0, 0.0)], platformLayer: [(13.0, 0.0)]};

    Future<String?> tap(double x, double y) async {
      final asked = <(String, double)>[];
      final hit = await firstTransferHit<String>((layer, reach) async {
        asked.add((layer, reach));
        // 지도 엔진처럼 누른 자리 둘레 정사각형(반폭 reach) 안의 것을 돌려준다
        return [
          for (final (fx, fy) in features[layer] ?? const <(double, double)>[])
            if (math.max((fx - x).abs(), (fy - y).abs()) <= reach) layer,
        ];
      }, isClosed: (_) => false);
      return hit?.$1;
    }

    test('통합 노드 정중앙(12dp 안)은 승강장 노드가 범위 안에 있어도 역 전체다', () async {
      expect(await tap(0, 0), hubNodeLayer);
      expect(await tap(3, 2), hubNodeLayer);
    });

    test('통합 노드 12dp 밖, 승강장 16dp 안은 그 승강장이다', () async {
      expect(await tap(14, 0), platformLayer);
    });

    test('통합 노드 가장자리(12~16dp)에 승강장이 없으면 통합 노드로 돌아간다', () async {
      expect(await tap(-14, 0), hubNodeLayer);
      expect(await tap(-12.5, 6), hubNodeLayer);
    });

    test('노선 단독 보기는 그 노선의 점 하나만 손가락 범위로 묻는다', () async {
      final asked = <(String, double)>[];
      final hit = await firstTransferHit<String>((layer, reach) async {
        asked.add((layer, reach));
        return ['폐역', '지금 역'];
      }, isClosed: (hit) => hit == '폐역', steps: soloTapSteps);
      expect([asked, hit], [[(soloHubLayer, tapReach)], (soloHubLayer, '지금 역')]);
      expect(closedTwins[soloHubLayer], soloHubClosedLayer);
    });

    test('단독 보기는 폐역 점보다 먼저 보이는 탄 표시와 반반 표식도 함께 묻는다. 두 선형 파일 모두다', () {
      final want = [soloHubLayer, soloHubClosedLayer, ...markLayers(soloHubMarkBase), ...soloHubSplitLayers];
      expect(tapLayersOf(soloHubLayer, osm: false), want);
      expect(tapLayersOf(soloHubLayer, osm: true), [for (final id in want) ...[id, '$id$osmSuffix']]);
      // 보통 지도가 묻는 층은 그대로다
      expect(tapLayersOf(hubNodeLayer, osm: true), [hubNodeLayer, hubNodeClosedLayer]);
      expect(tapLayersOf(platformLayer, osm: true), [platformLayer, '$platformLayer$osmSuffix', platformClosedLayer, '$platformClosedLayer$osmSuffix']);
    });

    test('둘 다 범위 밖이면 없다', () async {
      expect(await tap(40, 40), isNull);
    });

    test('한 층에서 폐역과 지금 역이 함께 맞으면 돌려준 차례와 상관없이 지금 역이고, 폐역뿐이면 폐역이다', () async {
      Future<String?> first(List<String> hits) async {
        final hit = await firstTransferHit<String>((layer, reach) async => layer == platformLayer ? hits : const [], isClosed: (hit) => hit.startsWith('폐'));
        return hit?.$2;
      }

      expect(await first(const ['폐역', '지금 역']), '지금 역');
      expect(await first(const ['지금 역', '폐역']), '지금 역');
      expect(await first(const ['폐역 1', '폐역 2']), '폐역 1');
      expect(await first(const []), isNull);
    });

    test('폐역 환승역·폐역 승강장만 맞으면 같은 범위의 지금 일반 역에 양보하고, 지금 환승역은 양보하지 않는다', () async {
      Future<(List<double>, (String, String)?)> tapped(String layer, String hit, {String? station, List<(String, double)> steps = transferTapSteps}) async {
        final asked = <double>[];
        final found = await firstTransferHit<String>(
          (at, reach) async => [if (at == layer) hit],
          isClosed: (hit) => hit.startsWith('폐'),
          steps: steps,
          openStation: (reach) async {
            asked.add(reach);
            return station;
          },
        );
        return (asked, found);
      }

      for (final (layer, reach, steps) in [
        (hubNodeLayer, hubCoreReach, transferTapSteps),
        (platformLayer, tapReach, transferTapSteps),
        (soloHubLayer, tapReach, soloTapSteps),
      ]) {
        final (asked, found) = await tapped(layer, '폐역', station: '지금 일반 역', steps: steps);
        expect((asked.single, found), (reach, (stationLayer, '지금 일반 역')), reason: layer);
        expect((await tapped(layer, '폐역', steps: steps)).$2, (layer, '폐역'), reason: '둘레에 지금 역이 없으면 폐역이다');
        final (none, open) = await tapped(layer, '지금 역', station: '지금 일반 역', steps: steps);
        expect([none, open], [isEmpty, (layer, '지금 역')], reason: '$layer: 지금 환승역의 차례는 그대로다');
      }
    });

    test('승강장은 폐역과 지금 역을 다른 층에 나눠 싣는다. OSM 층도 같다', () {
      final style = jsonDecode(railStyle(tiles: '/x/rail.pmtiles', osmTiles: '/x/rail-osm.pmtiles', tokens: AppTokens.light)) as Map<String, dynamic>;
      final layers = {for (final layer in (style['layers'] as List<dynamic>).cast<Map<String, dynamic>>()) layer['id']: layer};
      for (final suffix in ['', osmSuffix]) {
        expect(layers['$platformClosedLayer$suffix']!['filter'], ['==', ['get', 'closed'], 1]);
        expect(layers['$platformLayer$suffix']!['filter'], ['!=', ['get', 'closed'], 1]);
      }
      // 화면이 보내는 필터도 갈래를 지킨다. 폐선을 끄면 폐역 승강장은 하나도 남지 않는다
      expect(transferFilter(showClosed: true, closed: true), contains(equals(closedFilter(true))));
      expect(transferFilter(showClosed: true, closed: false), contains(equals(closedFilter(false))));
      expect(transferFilter(showClosed: false, closed: true), containsAll([equals(closedFilter(true)), equals(['==', ['get', 'closed'], 0])]));
    });

    test('차례와 범위는 통합 노드 12dp → 승강장 16dp → 통합 노드 16dp다', () {
      expect(transferTapSteps, [(hubNodeLayer, 12.0), (platformLayer, 16.0), (hubNodeLayer, 16.0)]);
      // 안쪽 범위(반폭 12dp)는 탄 표시의 원과 테를 덮고 조금 남는다. 승강장 노드 범위(16dp)보다 좁다
      expect(hubCoreReach, greaterThan(markRadius.$2 + markStroke));
      expect(hubCoreReach, lessThan(tapReach));
    });
  });

  group('환승역 이름 3단 배치', () {
    for (final osm in [false, true]) {
      final layers = [
        for (final layer in (jsonDecode(railStyle(tiles: 'rail.pmtiles', osmTiles: osm ? 'rail-osm.pmtiles' : null, tokens: AppTokens.light)) as Map)['layers'] as List)
          layer as Map<String, Object?>,
      ];
      int at(String id) => layers.indexWhere((layer) => layer['id'] == id);
      Map<String, Object?> layer(String id) => layers[at(id)];

      test('${osm ? 'rail-osm 있음' : 'rail만'}: 역 점·이름 < 환승역 이름 < 원 자리 차단 순이다', () {
        final marks = [
          stationNameLayer,
          stationSoloNameLayer,
          ...markLayers(stationMarkBase),
          ...stationSplitLayers,
          if (osm) ...[
            '$stationNameLayer$osmSuffix',
            '$stationSoloNameLayer$osmSuffix',
            for (final id in [...markLayers(stationMarkBase), ...stationSplitLayers]) '$id$osmSuffix',
          ],
        ];
        for (final id in marks) {
          expect(at(id), greaterThanOrEqualTo(0), reason: id);
          expect(at(id), lessThan(at(hubNameLayer)), reason: id);
        }
        // 차단 층 둘은 환승역 이름 층 둘 뒤(엔진이 먼저 자리를 잡는 위)다. 원 자리를 모두 막은 뒤 이름을 놓는다 (14회차)
        final suffixes = ['', if (osm) osmSuffix];
        final top = [
          hubNameLayer,
          for (final suffix in suffixes) '$soloHubNameLayer$suffix',
          hubCircleBlockerLayer,
          for (final suffix in suffixes) '$soloHubCircleBlockerLayer$suffix',
        ];
        expect([for (final layer in layers.skip(at(hubNameLayer)).take(top.length)) layer['id']], top);
        // 원과 반반 표식은 제자리(일반 역 점 아래 환승 묶음)에 남는다
        expect(at(hubNodeLayer), lessThan(at(stationNameLayer)));
        for (final id in [...markLayers(hubMarkBase), ...hubSplitLayers]) {
          expect(at(id), lessThan(at(stationNameLayer)), reason: id);
        }
        // 단독 보기 저배율 GeoJSON 층은 그 위다
        expect(at(top.last), lessThan(at(soloStationDotLayer)));
      });

      test('${osm ? 'rail-osm 있음' : 'rail만'}: 폐역 점 < 지금 역 점 < 환승역 묶음 순이다', () {
        for (final suffix in ['', if (osm) osmSuffix]) {
          expect(at('$stationClosedLayer$suffix'), greaterThanOrEqualTo(0));
          expect(at('$stationClosedLayer$suffix'), lessThan(at('$stationLayer$suffix')));
          expect(at('$stationLayer$suffix'), lessThan(at(platformLayer)));
          expect(at('$stationLayer$suffix'), lessThan(at(hubNodeLayer)));
        }
      });

      test('${osm ? 'rail-osm 있음' : 'rail만'}: 폐역 이름은 지금 역 이름과 승차 선 다음에 자리를 잡고, 승차 선에 겹치면 옆으로 비킨다', () {
        final suffixes = ['', if (osm) osmSuffix];
        // 엔진은 위 층부터 자리를 잡는다: 지금 역 이름 > 승차 선 > 폐역 이름
        final blockers = [for (final line in rideLineLayers) for (final suffix in suffixes) '${rideBlockerLayer(line)}$suffix'];
        // 아래에서 위로: 폐역 이름 < 폐역 환승역 이름 < 폐역 환승역의 원 자리 < 승차 선 < 지금 역 이름
        final closed = [for (final suffix in suffixes) '$stationClosedNameLayer$suffix', hubClosedNameLayer, hubClosedCircleBlockerLayer];
        expect([for (final layer in layers.skip(at(closed.first)).take(closed.length + 1)) layer['id']], [...closed, blockers.first]);
        expect(layer(hubClosedCircleBlockerLayer)['filter'], layer(hubNodeClosedLayer)['filter']);
        for (final suffix in suffixes) {
          for (final id in blockers) {
            expect(at(id), lessThan(at('$stationNameLayer$suffix')), reason: id);
          }
          expect(jsonEncode(layer('$stationClosedNameLayer$suffix')['filter']), contains('["==",["get","closed"],1]'));
          expect(jsonEncode(layer('$stationNameLayer$suffix')['filter']), contains('["==",["get","closed"],0]'));
        }
        for (final id in blockers) {
          final blocker = layer(id);
          final layout = blocker['layout']! as Map;
          expect(blocker['source-layer'], 'edge');
          expect(blocker['minzoom'], closedNameMinZoom);
          expect(layout['symbol-placement'], 'line');
          expect(layout['icon-image'], hubBlockerImage(dark: false));
          expect(layout['icon-allow-overlap'], isTrue);
          expect(layout['icon-ignore-placement'], isFalse);
        }
        // 비킬 자리가 있으면 처음 자리는 예전과 같은 아래다
        final name = layer(stationClosedNameLayer)['layout']! as Map;
        expect((name['text-variable-anchor'] as List).first, 'top');
        expect(name['text-radial-offset'], ((layer(stationNameLayer)['layout']! as Map)['text-offset'] as List).last);
      });

      test('${osm ? 'rail-osm 있음' : 'rail만'}: 차단 층은 글자 없는 투명 아이콘이고 원과 같은 것을 고른다', () {
        final hub = layer(hubNodeLayer);
        final plain = layer(hubCircleBlockerLayer);
        final solo = layer(soloHubCircleBlockerLayer);
        for (final (blocker, circle) in [(plain, hub), (solo, layer(soloHubLayer))]) {
          expect(blocker['type'], 'symbol');
          expect(blocker['source'], circle['source']);
          expect(blocker['source-layer'], circle['source-layer']);
          final layout = blocker['layout']! as Map;
          expect(layout['icon-image'], hubBlockerImage(dark: false));
          expect(layout['icon-allow-overlap'], isTrue);
          expect(layout['icon-ignore-placement'], isFalse);
          expect(layout['icon-padding'], 0);
          expect(layout.keys.where((key) => '$key'.startsWith('text-')), isEmpty);
          // 그림은 z14 탄 표시의 크기(반지름 5 + 테)이고 어느 배율에서나 탄 표시의 바깥 테까지 덮는다(z9 2 + 테 → z14 5 + 테)
          expect(layout['icon-size'], [
            'interpolate', ['linear'], ['zoom'],
            9, (2 + markStroke) / (5 + markStroke),
            14, 1.0,
          ]);
        }
        // 일반 짝은 원이 보이기 시작하는 배율부터 원과 같은 필터로 시작하고(화면이 원과 같은 필터를 보낸다), 단독 보기 짝은 noneFilter·z10이다
        expect(plain['minzoom'], 8.5);
        // 원은 폐역과 지금 역의 두 층으로 나뉘어 있고 차단 층도 하나씩이다
        expect(plain['filter'], hub['filter']);
        expect([layer(hubNodeClosedLayer)['filter'], hub['filter']], [closedFilter(true), closedFilter(false)]);
        expect(solo['minzoom'], soloTileMinZoom);
        expect(solo['filter'], noneFilter);
        expect(hubBlockerRadius, markRadius.$2);
      });

      test('${osm ? 'rail-osm 있음' : 'rail만'}: 환승역 이름은 큰 환승역이 먼저이고 막히면 네 방향으로 비킨다', () {
        for (final id in [hubNameLayer, hubClosedNameLayer, soloHubNameLayer, soloHubClosedNameLayer]) {
          final layout = layer(id)['layout']! as Map;
          expect(layout['text-variable-anchor'], ['top', 'bottom', 'left', 'right'], reason: id);
          expect(layout['text-radial-offset'], ((layer(stationNameLayer)['layout']! as Map)['text-offset'] as List).last, reason: '$id: 일반 역 이름과 같은 거리');
          // 제 원 차단 그림(11px 글자)에 닿지 않는다
          expect((layout['text-radial-offset'] as num) * 11, greaterThan(hubBlockerRadius + markStroke + 2));
          expect(layout.containsKey('text-anchor'), isFalse, reason: id);
          expect(layout.containsKey('text-offset'), isFalse, reason: id);
          final sort = jsonEncode(layout['symbol-sort-key']);
          // 노드 수(쉼표 구분 문자열 길이)가 클수록 작은 값 = 먼저 배치. 폐역 이름의 층이 아래라 층 안에서는 가르지 않는다
          expect(sort, contains(jsonEncode(['-', ['length', ['coalesce', ['get', 'nodes'], '']]])), reason: id);
          expect(sort, isNot(contains('closed')), reason: id);
        }
      });
    }
  });
}
