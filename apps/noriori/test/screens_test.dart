import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/theme/tokens.dart';
import 'package:noriori/app/widgets/line_strip_bar.dart';
import 'package:noriori/app/widgets/meter.dart';
import 'package:noriori/features/data/controller/deleted_controller.dart';
import 'package:noriori/features/data/ui/blocked_start_screen.dart';
import 'package:noriori/features/data/ui/deleted_screen.dart';
import 'package:noriori/features/data/controller/import_controller.dart';
import 'package:noriori/features/data/ui/import_screen.dart';
import 'package:noriori/features/map/map_style.dart';
import 'package:noriori/features/record/controller/browse_controller.dart';
import 'package:noriori/features/record/controller/record_list_controller.dart';
import 'package:noriori/features/record/controller/record_session_controller.dart';
import 'package:noriori/features/record/ui/browse_screens.dart';
import 'package:noriori/features/record/ui/record_list_screen.dart';
import 'package:noriori/features/record/ui/ride_ticket.dart';
import 'package:noriori/features/record/ui/ride_tile.dart';
import 'package:noriori/features/stats/ui/activity_screen.dart';
import 'package:noriori/app/shown_name.dart';
import 'package:noriori/features/stats/controller/stats_controller.dart';
import 'package:noriori/features/stats/controller/visits_controller.dart';
import 'package:noriori/features/stats/ui/stats_screen.dart';
import 'package:noriori/features/stats/ui/visits_screen.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import 'shown_text.dart';

const _ongoing = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);

Network _network() => Network(
      const NetworkData(
        routes: [],
        edges: [],
        routeEdges: [],
        stops: [],
        attrs: [
          NetAttr(
            edgeId: 'e1',
            lineId: 'l',
            operatorId: 'o',
            lineageId: 'lg',
            carryoverGroup: 'c',
            period: _ongoing,
          ),
          NetAttr(
            edgeId: 'e2',
            lineId: 'l',
            operatorId: 'o',
            lineageId: 'lg',
            carryoverGroup: 'c',
            period: _ongoing,
          ),
        ],
        lives: [],
        units: [
          NetUnit(
            n: 1,
            key: 'lg:e1',
            carryover: true,
            edgeId: 'e1',
            meters: 1000,
            normal: true,
            period: NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate),
          ),
          NetUnit(
            n: 2,
            key: 'lg:e2',
            carryover: true,
            edgeId: 'e2',
            meters: 3000,
            normal: true,
            period: NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate),
          ),
        ],
        publicNodes: {},
        nodeGroups: {},
        operators: [NetOperator(id: 'o', category: 'jr')],
        lineOrder: ['l'],
      ),
    );

Widget _app(Widget child, List<Override> overrides) => TranslationProvider(
      child: ProviderScope(
        overrides: overrides,
        child: MaterialApp(theme: appTheme(Brightness.light), home: Scaffold(body: child)),
      ),
    );

final class _Fixed extends ImportController {
  _Fixed(this.step);

  final ImportStep step;

  @override
  ImportStep build() => step;
}

const _row = CsvRide(
  company: '会社',
  line: '線',
  from: 'A',
  to: 'B',
  meters: 1200,
  dateInput: null,
  comment: null,
  raw: '会社,線,A,B,1.2,0000-00-00',
);

ImportRow _imported(RowResult result, ImportState state) =>
    ImportRow(row: _row, result: result, rideId: const RideId('r'), state: state);

void main() {
  group('가져오기', () {
    const matched = RowMatched(
      lineId: 'l',
      routeId: 'r',
      fromNode: 'a',
      toNode: 'b',
      meters: 1200,
    );

    testWidgets('확인 화면은 무엇이 들어오는지 보여 주고 지운 기록은 고를 때만 넣는다', (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final plan = ImportPlan(
        rows: [
          _imported(matched, ImportState.fresh),
          _imported(const RowMissed(MissReason.line), ImportState.fresh),
          _imported(matched, ImportState.existing),
          _imported(matched, ImportState.deleted),
        ],
        broken: const ['깨진 행'],
      );
      await tester.pumpWidget(
        _app(const ImportScreen(), [
          importControllerProvider.overrideWith(() => _Fixed(ImportReady('a.csv', plan))),
        ]),
      );
      await tester.pumpAndSettle();
      expect(find.text('a.csv'), findsOneWidget);
      // 구역 머리: 이름과 건수 (DESIGN §10.2)
      expect(find.textContaining('노선을 찾지 못한 행'), findsWidgets);
      expect(find.textContaining('삭제했던 기록'), findsOneWidget);
      expect(find.text('읽지 못한 행 1건'), findsOneWidget);
      expect(find.text('1.2 km'), findsOneWidget);
      expect(find.text('2건 가져오기'), findsOneWidget);
      // 스위치는 양 끝 승하차다. 건수는 그대로다
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(find.text('2건 가져오기'), findsOneWidget);
      // 지운 기록 구역의 체크(세 상태 체크 가운데 마지막)를 켜야 넣는다
      await tester.tap(find.byWidgetPredicate((w) => w is Checkbox && w.tristate).last);
      await tester.pumpAndSettle();
      expect(find.text('3건 가져오기'), findsOneWidget);
    });

    testWidgets('결과에 날짜 모름으로 넣은 행의 건수만 보여 준다', (tester) async {
      const ride = Ride(
        rideId: RideId('r'),
        legs: [],
        datasetVersion: 'e',
        createdAt: 0,
        updatedAt: 0,
        deviceId: 'd',
      );
      Future<void> show(int undated) async {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          _app(const ImportScreen(), [
            importControllerProvider.overrideWith(
              () => _Fixed(ImportDone(const Change(before: [], after: [ride, ride]), undated: undated)),
            ),
          ]),
        );
        await tester.pumpAndSettle();
      }

      await show(1);
      expect(findShown('2건 가져옴'), findsOneWidget);
      expect(findShown('날짜 모름으로 넣은 행 1건'), findsOneWidget);
      expect(findShownContaining('1950'), findsNothing);
      await show(0);
      expect(findShownContaining('날짜 모름'), findsNothing);
    });

    testWidgets('파일 기록 모두 지우기는 먼저 묻고, 취소하면 아무것도 지우지 않는다', (tester) async {
      const ride = Ride(
        rideId: RideId('r'),
        legs: [],
        datasetVersion: 'e',
        createdAt: 0,
        updatedAt: 0,
        deviceId: 'd',
      );
      await tester.pumpWidget(
        _app(const ImportedFilesSection(), [
          importedFilesProvider.overrideWith((ref) async => {'noritsubushi:a.csv': [ride, ride]}),
        ]),
      );
      await tester.pumpAndSettle();
      final all = find.widgetWithText(TextButton, '이 파일 기록 모두 지우기');
      expect(tester.widget<TextButton>(all).style?.foregroundColor?.resolve({}), Theme.of(tester.element(all)).colorScheme.error, reason: '지우는 단추는 경고 색이다');
      await tester.tap(find.text('이 파일 기록 모두 지우기'));
      await tester.pumpAndSettle();
      expect(find.text('기록 2건 삭제'), findsOneWidget);
      expect(find.textContaining('a.csv에서 가져온 기록 모두 삭제'), findsOneWidget);
      final delete = tester.widget<FilledButton>(find.widgetWithText(FilledButton, '삭제'));
      final context = tester.element(find.text('삭제'));
      expect(delete.style?.backgroundColor?.resolve({}), Theme.of(context).colorScheme.error);
      // 취소가 왼쪽, 삭제가 오른쪽
      expect(tester.getCenter(find.text('취소')).dx, lessThan(tester.getCenter(find.text('삭제')).dx));
      await tester.tap(find.text('취소'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('넣을 것이 없으면 버튼을 막는다', (tester) async {
      final plan = ImportPlan(rows: [_imported(matched, ImportState.existing)], broken: const []);
      await tester.pumpWidget(
        _app(const ImportScreen(), [
          importControllerProvider.overrideWith(() => _Fixed(ImportReady('a.csv', plan))),
        ]),
      );
      await tester.pumpAndSettle();
      expect(findShown('새로 가져올 기록 없음'), findsOneWidget);
      final button = tester.widget<FilledButton>(find.byType(FilledButton));
      expect(button.onPressed, isNull);
    });

    testWidgets('실패하면 기록이 그대로임을 알리고 다시 고를 수 있다', (tester) async {
      await tester.pumpWidget(
        _app(const ImportScreen(), [
          importControllerProvider.overrideWith(() => _Fixed(const ImportFailed())),
        ]),
      );
      await tester.pumpAndSettle();
      expect(findShown('가져오기 실패 · 기록 변경 없음'), findsOneWidget);
      expect(find.byType(FilledButton), findsOneWidget);
    });

    testWidgets('노리츠부시 파일이 아니면 이름을 알려 준다', (tester) async {
      await tester.pumpWidget(
        _app(const ImportScreen(), [
          importControllerProvider.overrideWith(() => _Fixed(const ImportRefused('b.txt'))),
        ]),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('b.txt'), findsOneWidget);
    });
  });

  group('지도 스타일', () {
    test('탄 구간 필터의 값은 문자열이다', () {
      // Android의 식 변환은 배열 첫 값을 연산자로 읽어 숫자 배열을 조용히 망가뜨린다
      final filter = riddenFilter({30, 4}, closed: false);
      final match = filter.last as List<Object>;
      expect(match.first, 'match');
      expect(match[2], ['4', '30']);
    });

    test('연도를 주면 탄 선과 고른 역의 고리도 그해에 있던 것만이다', () {
      final year = yearFilter(1990);
      for (final closed in [false, true]) {
        final filter = riddenFilter({4}, closed: closed, year: 1990);
        for (final part in year) {
          expect(filter, contains(equals(part)));
        }
        expect(riddenFilter({4}, closed: closed), hasLength(filter.length - year.length));
      }
      const open = ['==', ['get', 'closed'], 0];
      for (final make in [
        ({required bool showClosed, int? year}) => selectedStationFilter({7}, showClosed: showClosed, year: year),
        ({required bool showClosed, int? year}) => selectedHubFilter('sh_1', showClosed: showClosed, year: year),
      ]) {
        // 폐선을 끄면 숨은 폐역의 고리가 빈 땅에 남지 않는다
        expect(make(showClosed: false), contains(equals(open)));
        expect(make(showClosed: true), isNot(contains(equals(open))));
        for (final part in year) {
          expect(make(showClosed: true, year: 1990), contains(equals(part)));
        }
      }
    });

    test('고른 역의 고리는 「승차만」·단독 보기로 역 점이 숨으면 함께 숨는다', () {
      final shown = selectedStationFilter({7}, showClosed: true);
      expect(selectedStationFilter({7}, showClosed: true, ridden: const {7, 8}), shown);
      expect(selectedStationFilter({7}, showClosed: true, ridden: const {8}), selectedStationFilter(const {}, showClosed: true));
      expect(selectedStationFilter({7}, showClosed: true, ridden: const {}), selectedStationFilter(const {}, showClosed: true));
      // 환승역의 고리는 통합 노드가 고르는 조건을 그대로 품는다
      for (final hubs in const [<String>{'sh_1'}, <String>{}, null]) {
        final ring = jsonEncode(selectedHubFilter('sh_1', showClosed: false, year: 1990, hubs: hubs));
        for (final part in transferFilter(showClosed: false, year: 1990, hubs: hubs).skip(1)) {
          expect(ring, contains(jsonEncode(part)));
        }
      }
    });

    test('탄 구간이 없으면 아무것도 고르지 않는다', () {
      final filter = riddenFilter(const {}, closed: true);
      expect(filter.last, ['==', ['get', 'n'], -1]);
    });

    test('히트맵은 탄 비율을 네 단계로 나눈다', () {
      expect(heatLevel(0), isNull);
      expect(heatLevel(0.05), 0);
      expect(heatLevel(0.1), 1);
      expect(heatLevel(0.3), 2);
      expect(heatLevel(0.9), 3);
      expect(jsonEncode(heatFilter(const {})), contains('-1'));
    });

    test('타임 슬라이더는 그해에 있던 것만 남긴다', () {
      final filter = jsonEncode(railFilter(closed: false, year: 1985));
      expect(filter, contains('["<=",["coalesce",["get","fy"],0],1985]'));
      expect(filter, contains('[">=",["coalesce",["get","ty"],9999],1985]'));
      expect(railFilter(closed: false).length, 2);
    });

    test('환승역 배치와 간접 환승 선도 타임 슬라이더와 폐선 끄기를 따른다 (사용자 지시 2026-11-16)', () {
      final filter = jsonEncode(transferFilter(showClosed: true, year: 1965));
      expect(filter, contains('["<=",["coalesce",["get","fy"],0],1965]'));
      expect(filter, isNot(contains('closed')));
      expect(jsonEncode(transferFilter(showClosed: false)), contains('["==",["get","closed"],0]'));
      expect(transferLayers, containsAll([walkLayer, spokeCasingLayer, spokeLayer, platformLayer, hubNodeClosedLayer, hubNodeLayer, hubNameLayer]));
    });

    test('역 이름이 겹치면 지금 역 이름이 먼저다 (都電 岩本町이 都営 岩本町을 가리지 않음)', () {
      final style = jsonDecode(
        railStyle(tiles: '/x/rail.pmtiles', glyphs: '/x/glyph-{range}.pbf', tokens: AppTokens.light),
      ) as Map<String, Object?>;
      final layers = (style['layers'] as List).cast<Map<String, Object?>>();
      Object? sortKey(String id) => (layers.firstWhere((l) => l['id'] == id)['layout'] as Map)['symbol-sort-key'];
      expect(sortKey(stationNameLayer), ['get', 'closed']);
      // 환승역 이름도 폐역이 뒤다: 폐역의 층이 일반 역 이름까지 모든 지금 역 이름의 아래라 나중에 자리를 잡는다. 같은 갈래에서는 큰 환승역이 먼저다 (13회차 재검증)
      int at(String id) => layers.indexWhere((l) => l['id'] == id);
      expect([at(hubClosedNameLayer), at(stationNameLayer), at(hubNameLayer)], [greaterThan(0), greaterThan(at(hubClosedNameLayer)), greaterThan(at(stationNameLayer))]);
      for (final id in const [hubNameLayer, hubClosedNameLayer]) {
        expect(sortKey(id), ['-', ['length', ['coalesce', ['get', 'nodes'], '']]]);
      }
    });

    test('내장 배경이 있으면 바다가 바탕이고 경계는 내장 층이다', () {
      final style = jsonDecode(
        railStyle(tiles: '/x/rail.pmtiles', baseTiles: '/x/base.pmtiles', glyphs: '/x/glyph-{range}.pbf', tokens: AppTokens.dark),
      ) as Map<String, Object?>;
      expect(style['glyphs'], 'file:///x/glyph-{range}.pbf');
      final layers = (style['layers']! as List<Object?>).cast<Map<String, Object?>>();
      expect((layers.first['paint']! as Map<String, Object?>)['background-color'], '#0f1f2b');
      // 바로 뒤는 꺼진 채로 드는 지형 지도의 바다 바탕이다
      expect([layers[1]['id'], layers[2]['id']], [terrainGroundLayer, stencilGuardLayer]);
      expect(layers[3]['id'], 'japan-land');
      expect(layers.firstWhere((l) => l['id'] == 'pref-border')['source'], 'japan');
    });

    test('내장 배경이 없으면 온라인 지도로 넘어가지 않고 빈 바탕에 선로만 그린다', () {
      final text = railStyle(tiles: '/x/rail.pmtiles', glyphs: '/x/glyph-{range}.pbf', tokens: AppTokens.light);
      final style = jsonDecode(text) as Map<String, Object?>;
      // 온라인 지도의 육지와 경계는 영토 표시 규칙과 어긋날 수 있다 (9회차 결정 4-7)
      expect((style['sources']! as Map<String, Object?>).keys, ['rail', soloLabelsSource, spotFarSource, spotAnchorSource]);
      expect(text, isNot(contains('http')));
      final layers = (style['layers']! as List<Object?>).cast<Map<String, Object?>>();
      expect(layers.first['type'], 'background');
      expect(layers.where((l) => l['id'] == 'water' || l['id'] == 'pref-border' || l['id'] == 'japan-land'), isEmpty);
      expect({for (final layer in layers.skip(1)) layer['source']}, {'rail', soloLabelsSource, spotFarSource, spotAnchorSource});
      // 내장 배경이 있을 때만 온라인 배경이 그 위에 호수와 강을 더한다
      final bundled = jsonDecode(
        railStyle(tiles: '/x/rail.pmtiles', baseTiles: '/x/base.pmtiles', glyphs: '/x/glyph-{range}.pbf', tokens: AppTokens.light),
      ) as Map<String, Object?>;
      expect((bundled['sources']! as Map<String, Object?>).keys, containsAll(['base', 'japan', 'rail']));
      final water = (bundled['layers']! as List<Object?>).cast<Map<String, Object?>>().firstWhere((l) => l['id'] == 'water');
      expect(water['source'], 'base');
    });

    test('OSM 선에 맞춘 역과 표식도 같은 층으로 그린다', () {
      final style = jsonDecode(
        railStyle(tiles: '/x/rail.pmtiles', osmTiles: '/x/rail-osm.pmtiles', tokens: AppTokens.dark),
      ) as Map<String, Object?>;
      final layers = (style['layers']! as List<Object?>).cast<Map<String, Object?>>();
      final osm = {
        for (final layer in layers)
          if (layer['source'] == 'rail-osm') layer['id'],
      };
      expect(osm, containsAll([
        for (final id in [
          stationLayer,
          stationClosedLayer,
          ...markLayers(stationMarkBase),
          ...stationSplitLayers,
          stationNameLayer,
          markerLayer,
          markerRiddenLayer,
        ])
          '$id$osmSuffix',
      ]));
    });

    test('색은 토큰에서 오고 스타일은 올바른 JSON이다', () {
      final style = jsonDecode(railStyle(tiles: '/x/rail.pmtiles', tokens: AppTokens.dark))
          as Map<String, Object?>;
      final sources = style['sources']! as Map<String, Object?>;
      expect((sources['rail']! as Map<String, Object?>)['url'], 'pmtiles://file:///x/rail.pmtiles');
      final layers = (style['layers']! as List<Object?>).cast<Map<String, Object?>>();
      final land = layers.first['paint']! as Map<String, Object?>;
      expect(land['background-color'], '#14171c');
      expect(layers.map((l) => l['id']), containsAll([...riddenCurrentLayers, riddenClosedLayer]));
    });
  });

  testWidgets('탄 역이나 내린 역의 km가 추정값이면 기록 목록의 km는 숫자 뒤에 ?를 붙인다 (54.1? km, DESIGN §4.5)', (tester) async {
    final network = Network(
      const NetworkData(
        routes: [
          NetRoute(id: 'r', lineId: 'l', role: 'main', fromNode: 'a', toNode: 'c', closed: false),
        ],
        edges: [],
        routeEdges: [],
        stops: [
          NetStop(routeId: 'r', seq: 0, node: 'a', kmCum: 0, isStop: true, period: _ongoing),
          NetStop(
            routeId: 'r',
            seq: 1,
            node: 'b',
            kmCum: 0.8,
            isStop: true,
            
            period: _ongoing,
            kmEstimated: true,
          ),
          NetStop(routeId: 'r', seq: 2, node: 'c', kmCum: 1.2, isStop: true, period: _ongoing),
        ],
        attrs: [],
        lives: [],
        units: [],
        publicNodes: {'a', 'b', 'c'},
        nodeGroups: {},
        operators: [],
        lineOrder: ['l'],
      ),
    );
    RideSummary ride(String to, int km10) => RideSummary(
          rideId: RideId(to),
          status: ResolveStatus.ok,
          lineLabel: '시험선',
          fromLabel: 'A',
          toLabel: to.toUpperCase(),
          lineId: 'l',
          fromNode: 'a',
          toNode: to,
          date: '2026-11-01',
          dateInput: '2026-11-01',
          km10: km10,
        );
    await tester.pumpWidget(
      _app(
        Column(children: [RideTile(ride: ride('b', 8)), RideTile(ride: ride('c', 12))]),
        [networkProvider.overrideWithValue(network)],
      ),
    );
    // 거리는 둘째 줄(노선 · 거리 · 날짜)에 든다 (안 B)
    expect(find.textContaining('시험선 · 0.8? km · '), findsOneWidget);
    expect(find.textContaining('시험선 · 1.2 km · '), findsOneWidget);
    expect(findShownContaining('0.8 km'), findsNothing);
  });

  testWidgets('통계는 탄 만큼 보여 주고 표시는 내림이다', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(const StatsScreen(), [
        networkProvider.overrideWithValue(_network()),
        nameBookProvider.overrideWithValue(
          const NameBook(lines: {'l': '시험선'}, routes: {}, operators: {'o': '시험철도'}),
        ),
        todayProvider.overrideWithValue('2026-11-02'),
        unitHitsProvider.overrideWith((ref) => Stream.value(const {1: '2026-01-01'})),
        riddenNodesProvider.overrideWith((ref) => Stream.value(const <String>{})),
      ]),
    );
    await tester.pumpAndSettle();
    expect(find.text('25.0'), findsOneWidget);
    expect(find.text('25.0%'), findsNWidgets(2));
    expect(findShown('1.0 / 4.0 km'), findsOneWidget);
    expect(findShown('시험선'), findsNWidgets(2));
    expect(find.text('시험철도'), findsOneWidget);
    expect(find.text('탄 노선'), findsOneWidget);
    expect(find.text('곧 완주'), findsOneWidget);
  });

  testWidgets('통계의 곧 완주 줄과 입구 줄은 48dp 이상이고, 곧 완주 줄을 누르면 그 노선으로 간다', (tester) async {
    tester.view.physicalSize = const Size(320, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, _) => const Scaffold(body: StatsScreen())),
      GoRoute(path: '/line/:id', builder: (_, state) => Scaffold(body: Text('노선 ${state.pathParameters['id']}'))),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(TranslationProvider(
      child: ProviderScope(
        overrides: [
          networkProvider.overrideWithValue(_network()),
          nameBookProvider.overrideWithValue(const NameBook(lines: {'l': '시험선'}, routes: {}, operators: {'o': '시험철도'})),
          todayProvider.overrideWithValue('2026-11-02'),
          unitHitsProvider.overrideWith((ref) => Stream.value(const {1: '2026-01-01'})),
          riddenNodesProvider.overrideWith((ref) => Stream.value(const <String>{})),
        ],
        child: MaterialApp.router(theme: appTheme(Brightness.light), routerConfig: router),
      ),
    ));
    await tester.pumpAndSettle();
    final nearly = find.byKey(const ValueKey('nearly-l'));
    expect(tester.getSize(nearly).height, greaterThanOrEqualTo(48));
    expect(find.descendant(of: nearly, matching: find.byIcon(Icons.chevron_right)), findsOneWidget);
    final entry = find.ancestor(of: find.text(AppLocale.ko.buildSync().remaining.title), matching: find.byType(InkWell)).first;
    expect(tester.getSize(entry).height, greaterThanOrEqualTo(48));
    await tester.tap(nearly);
    await tester.pumpAndSettle();
    expect(find.text('노선 l'), findsOneWidget);
  });

  group('노선별 목록', () {
    List<Override> tree({Map<int, String?> hits = const {1: '2026-01-01'}}) => [
          networkProvider.overrideWithValue(_network()),
          nameBookProvider.overrideWithValue(
            const NameBook(lines: {'l': '시험선'}, routes: {}, operators: {'o': '시험철도'}),
          ),
          todayProvider.overrideWithValue('2026-11-02'),
          unitHitsProvider.overrideWith((ref) => Stream.value(hits)),
        ];

    testWidgets('분류마다 이름과 진행률이 한 버튼에 있다', (tester) async {
      await tester.pumpWidget(_app(const LineBrowseView(), tree()));
      await tester.pumpAndSettle();
      expect(find.text('현재'), findsOneWidget);
      expect(find.text('폐선'), findsOneWidget);
      expect(find.text('JR'), findsOneWidget);
      expect(find.text('25.0%'), findsNWidgets(2));
      expect(findShown('1.0 / 4.0 km'), findsOneWidget);
      expect(find.text('1.0'), findsOneWidget);
      // 큰 km와 %는 글자 밑선이 같다
      double baseline(Finder text) {
        final box = tester.renderObject<RenderBox>(find.descendant(of: text, matching: find.byType(RichText)));
        return box.localToGlobal(Offset.zero).dy + box.getDryBaseline(box.constraints, TextBaseline.alphabetic)!;
      }

      final percent = find.text('25.0%').evaluate().map((e) => find.byElementPredicate((x) => identical(x, e)));
      expect([for (final text in percent) (baseline(text) - baseline(find.text('1.0'))).abs()], contains(lessThan(0.5)));
      expect(baseline(find.text('km')), closeTo(baseline(find.text('1.0')), 0.5));
      final bars = tester.widgetList<Meter>(find.byType(Meter));
      expect(bars.map((bar) => bar.ratio), [0.25, 0.25]);
    });

    testWidgets('폐선을 고르면 폐지된 구간이 없는 분류는 나오지 않는다', (tester) async {
      await tester.pumpWidget(_app(const LineBrowseView(), tree()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('폐선'));
      await tester.pumpAndSettle();
      expect(find.text('JR'), findsNothing);
    });

    testWidgets('회사와 노선도 같은 모양이다', (tester) async {
      await tester.pumpWidget(
        _app(const OperatorListScreen(era: BrowseEra.current, category: 'jr'), tree()),
      );
      await tester.pumpAndSettle();
      expect(find.text('시험철도'), findsOneWidget);
    });

    testWidgets('다 타면 노선이 100.0%다', (tester) async {
      await tester.pumpWidget(
        _app(
          const LineListScreen(era: BrowseEra.current, category: 'jr', operatorId: 'o'),
          [
            ...tree(hits: const {1: null, 2: null}),
            lineRowsProvider.overrideWith(
              (ref, key) async => [
                const LineRow(
                  line: BrowseLine(
                    lineId: 'l',
                    score: Score(numMeters: 4000, denMeters: 4000, numUnits: 2, denUnits: 2),
                  ),
                  strip: LineStrip(totalMeters: 4000, segments: [StripSegment(0, 4000)]),
                ),
              ],
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(findShown('시험선'), findsOneWidget);
      expect(find.text('100%'), findsOneWidget);
      expect(find.byType(LineStripBar), findsOneWidget);
    });
  });

  group('활동 캘린더', () {
    RideSummary ride(String id, String? date, {String? input}) => RideSummary(
          rideId: RideId(id),
          status: ResolveStatus.ok,
          lineLabel: '시험선',
          fromLabel: '출발$id',
          toLabel: '도착$id',
          date: date,
          dateInput: input ?? date,
          km10: 12,
        );

    Future<void> open(WidgetTester tester, List<RideSummary> rides) async {
      tester.view.physicalSize = const Size(402, 874);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _app(const ActivityScreen(), [
          networkProvider.overrideWithValue(_network()),
          todayProvider.overrideWithValue('2026-11-03'),
          rideSummariesProvider.overrideWith((ref) => Stream.value(rides)),
        ]),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('세로는 요일이고 가장 최근에 탄 날이 처음부터 열려 있다', (tester) async {
      await open(tester, [ride('a', '2026-11-01'), ride('b', '2026-11-02'), ride('c', '2026-03-01')]);
      final top = tester.getTopLeft(find.byKey(const ValueKey('day-2026-11-01')));
      final next = tester.getTopLeft(find.byKey(const ValueKey('day-2026-11-02')));
      expect(next.dx, top.dx);
      expect(next.dy, greaterThan(top.dy));
      final week = tester.getTopLeft(find.byKey(const ValueKey('day-2026-11-08')));
      expect(week.dy, top.dy);
      expect(week.dx, greaterThan(top.dx));
      expect(findShown('출발b → 도착b'), findsOneWidget);
      expect(findShown('출발a → 도착a'), findsNothing);
    });

    testWidgets('계통으로 입력한 기록은 기록 목록과 같이 「계통 이름 탑승」, 아니면 노선 이름이다', (tester) async {
      final service = const RideSummary(
        rideId: RideId('s'),
        status: ResolveStatus.ok,
        lineLabel: '시험선 → 다른선',
        serviceName: '시험 쾌속',
        fromLabel: '출발s',
        toLabel: '도착s',
        date: '2026-11-02',
        dateInput: '2026-11-02',
        km10: 12,
      );
      await open(tester, [ride('a', '2026-11-02'), service]);
      final context = tester.element(find.byType(ActivityScreen));
      expect(rideLineText(context, service), isNot(service.lineLabel));
      expect(findShown(rideLineText(context, service)), findsOneWidget);
      expect(findShown(service.lineLabel), findsNothing);
      expect(findShown('시험선'), findsOneWidget);
    });

    testWidgets('칸을 누르면 그날 기록이 나오고 없는 날은 없다고 한다', (tester) async {
      await open(tester, [ride('a', '2026-11-01'), ride('b', '2026-11-02')]);
      await tester.tap(find.byKey(const ValueKey('day-2026-11-01')));
      await tester.pump();
      expect(findShown('출발a → 도착a'), findsOneWidget);
      expect(findShown('출발b → 도착b'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('day-2026-11-03')));
      await tester.pump();
      expect(findShown('기록 없음'), findsOneWidget);
    });

    testWidgets('탄 날은 세 단계의 농도이고 안 탄 날은 땅색에 가는 테다. 안내 옆에 같은 농도표가 있다', (tester) async {
      await open(tester, [
        ride('a', '2026-11-01'),
        for (var i = 0; i < 2; i++) ride('b$i', '2026-10-31'),
        for (var i = 0; i < 9; i++) ride('c$i', '2026-10-30'),
      ]);
      BoxDecoration cell(String day) => tester
          .widget<DecoratedBox>(find.descendant(of: find.byKey(ValueKey('day-$day')), matching: find.byType(DecoratedBox)).first)
          .decoration as BoxDecoration;
      final tokens = AppTokens.light;
      expect(cell('2026-10-29').color, tokens.land);
      expect((cell('2026-10-29').border! as Border).top.color, tokens.hairline);
      final scale = [
        for (final box in tester.widgetList<DecoratedBox>(find.descendant(of: find.byKey(const ValueKey('activity-scale')), matching: find.byType(DecoratedBox))))
          (box.decoration as BoxDecoration).color,
      ];
      expect(scale, [tokens.land, tokens.lineRidden.withValues(alpha: .35), tokens.lineRidden.withValues(alpha: .65), tokens.lineRidden]);
      expect(scale, containsAll([for (final day in ['2026-11-01', '2026-10-31', '2026-10-30']) cell(day).color]));
      expect(cell('2026-10-30').color, tokens.lineRidden);
    });

    // 9회차 4차 점검 R4B-09
    testWidgets('큰 글자에서도 달 이름 줄이 첫 요일 줄과 겹치지 않는다', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = maxTextScale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await open(tester, [ride('a', '2026-11-01')]);
      // 2026-11-01은 일요일이라 맨 윗줄 칸이다
      final top = tester.getTopLeft(find.byKey(const ValueKey('day-2026-11-01'))).dy;
      final grid = find.ancestor(of: find.byKey(const ValueKey('day-2026-11-01')), matching: find.byType(Stack)).first;
      final labels = find.descendant(of: grid, matching: find.byType(Text));
      expect(labels, findsWidgets);
      for (final label in labels.evaluate()) {
        final box = label.renderObject! as RenderBox;
        expect(box.localToGlobal(Offset(0, box.size.height)).dy, lessThanOrEqualTo(top), reason: (label.widget as Text).data);
      }
    });

    testWidgets('연도만 아는 기록은 칸에 찍지 않는다', (tester) async {
      await open(tester, [ride('a', '2026-06-30', input: '2026')]);
      expect(findShown('출발a → 도착a'), findsNothing);
      expect(findShown('기록 없음'), findsNothing);
    });
  });

  // 9회차 4차 점검 R4B-14: 화면이 다시 그려져도 입력이 그대로면 전 구간을 다시 훑지 않는다
  test('연도별 숫자와 이번 달 새 거리는 입력이 그대로면 한 번만 구하고, 화면 안에서 구하던 값과 같다', () async {
    const rides = [RideDay(date: '2024-05-01', km10: 12, exact: true), RideDay(date: '2026-11-01', km10: 30, exact: true), RideDay(date: null, km10: 5)];
    final network = _network();
    final container = ProviderContainer(
      overrides: [
        networkProvider.overrideWithValue(network),
        todayProvider.overrideWithValue('2026-11-03'),
        rideDaysProvider.overrideWithValue(const AsyncData(rides)),
        riddenYearsProvider.overrideWith((ref) => Stream.value(const <int, int>{})),
        unitHitsProvider.overrideWith((ref) => Stream.value(const <int, String?>{})),
        undatedUnitsProvider.overrideWith((ref) => Stream.value(const <int>{})),
        carryoverProvider.overrideWithValue(true),
      ],
    );
    addTearDown(container.dispose);
    final years = container.listen(yearlyStatsProvider, (_, _) {});
    final month = container.listen(monthNewMetersProvider, (_, _) {});
    await container.read(riddenYearsProvider.future);
    await container.read(unitHitsProvider.future);
    await container.read(undatedUnitsProvider.future);
    final first = years.read();
    expect(identical(years.read(), first), isTrue);
    final direct = yearlyStats(rides, edgeYears: const {}, metersOf: (edge, year) => 0, lastYear: 2026);
    expect([for (final stat in first) (stat.year, stat.km10, stat.rides, stat.newMeters)], [for (final stat in direct) (stat.year, stat.km10, stat.rides, stat.newMeters)]);
    expect(first.map((stat) => stat.year), [2024, 2025, 2026]);
    expect(month.read(), newMetersSince(network, hits: const {}, since: '2026-11-01', today: '2026-11-03', undated: const {}, carryover: true));
  });

  testWidgets('방문 역은 도도부현별로 많은 곳부터 보여 준다', (tester) async {
    await tester.pumpWidget(
      _app(const VisitsScreen(), [
        visitsDataProvider.overrideWith(
          (ref) async => const VisitsData(total: 6, closed: 1, byPref: [(13, 3), (14, 2)]),
        ),
      ]),
    );
    await tester.pumpAndSettle();
    expect(find.text('6곳'), findsOneWidget);
    expect(findShown('현행 5곳 · 폐역 1곳 · 도도부현 2 / 47'), findsOneWidget);
    final tokyo = tester.getTopLeft(find.text('도쿄'));
    final kanagawa = tester.getTopLeft(find.text('가나가와'));
    expect(tokyo.dy, lessThan(kanagawa.dy));
    expect(findShown('도도부현을 모르는 역 1곳'), findsOneWidget);
  });

  testWidgets('승차권 글자에 기본 밑줄이 붙지 않는다', (tester) async {
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showRideTicket(
              context,
              const RideTicketData(lineName: '선', fromName: '가', toName: '나', meters: 1200, dateInput: '2026-11-03'),
              onUndo: () {},
            ),
            child: const Text('열기'),
          ),
        ),
        const [],
      ),
    );
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    final stamp = tester.element(find.text('乗車'));
    expect(DefaultTextStyle.of(stamp).style.decoration, isNot(TextDecoration.underline));
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.text('乗車'), findsNothing);
  });

  testWidgets('기록이 없으면 첫 기록을 안내한다', (tester) async {
    await tester.pumpWidget(
      _app(const RecordListScreen(), [
        networkProvider.overrideWithValue(_network()),
        rideListProvider.overrideWith((ref) => Stream.value(const [])),
      ]),
    );
    await tester.pumpAndSettle();
    expect(findShown('기록 없음'), findsOneWidget);
  });

  testWidgets('기록 목록은 확인이 필요한 기록을 숨기지 않는다', (tester) async {
    await tester.pumpWidget(
      _app(const RecordListScreen(), [
        networkProvider.overrideWithValue(_network()),
        rideListProvider.overrideWith(
          (ref) => Stream.value(const [
            RideSummary(
              rideId: RideId('a'),
              status: ResolveStatus.unknownRef,
              lineLabel: '옛 노선',
              fromLabel: '가',
              toLabel: '나',
            ),
          ]),
        ),
      ]),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('가 → '), findsOneWidget);
    expect(find.textContaining('확인 필요'), findsOneWidget);
    expect(find.textContaining('날짜 모름'), findsOneWidget);
  });

  testWidgets('기록을 길게 누르면 여러 개를 고를 수 있다', (tester) async {
    await tester.pumpWidget(
      _app(const RecordListScreen(), [
        networkProvider.overrideWithValue(_network()),
        rideListProvider.overrideWith(
          (ref) => Stream.value(const [
            RideSummary(
              rideId: RideId('a'),
              status: ResolveStatus.ok,
              lineLabel: '노선',
              fromLabel: '가',
              toLabel: '나',
            ),
            RideSummary(
              rideId: RideId('b'),
              status: ResolveStatus.ok,
              lineLabel: '노선',
              fromLabel: '다',
              toLabel: '라',
            ),
          ]),
        ),
      ]),
    );
    await tester.pumpAndSettle();
    await tester.longPress(find.textContaining('가 → '));
    await tester.pumpAndSettle();
    expect(find.text('1건 선택'), findsOneWidget);
    await tester.tap(find.textContaining('다 → '));
    await tester.pumpAndSettle();
    expect(find.text('2건 선택'), findsOneWidget);
    expect(find.text('삭제'), findsOneWidget);
  });

  testWidgets('공간이 부족하면 안내하고 다시 시도할 수 있다', (tester) async {
    var retried = 0;
    await tester.pumpWidget(
      _app(BlockedStartScreen.noSpace(reason: 'ENOSPC', onAction: () => retried++), const []),
    );
    await tester.pumpAndSettle();
    expect(findShown('저장 공간 부족'), findsOneWidget);
    await tester.tap(find.text('다시 시도'));
    expect(retried, 1);
  });
}
