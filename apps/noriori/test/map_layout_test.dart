import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show BoxParentData;
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/widgets/pills.dart';
import 'package:noriori/features/data/controller/backup_controller.dart';
import 'package:noriori/features/data/ui/backup_notice_bar.dart';
import 'package:noriori/features/map/map_base_layers.dart' show hexColor;
import 'package:noriori/features/map/map_style.dart';
import 'package:noriori/features/map/ui/map_home_panels.dart';
import 'package:noriori/features/map/ui/map_home_screen.dart';
import 'package:noriori/features/map/ui/map_legend_sheet.dart';
import 'package:noriori/features/map/ui/map_overlay.dart';
import 'package:noriori/features/record/controller/browse_controller.dart';
import 'package:noriori/features/record/ui/continue_sheet.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:maplibre_gl/maplibre_gl.dart' show CameraPosition, LatLng;
import 'package:noriori_store/noriori_store.dart' show NameBook;

import 'fake_map.dart';
import 'shown_text.dart';

// 지도 첫 화면의 단추·판은 화면이 낮거나 좁아도 서로 겹치지 않고 모두 누를 수 있다. 지도를 닫거나 새로 만들어도 던지지 않는다

final class _Language extends LanguageController {
  void show(AppLocale locale) {
    LocaleSettings.setLocaleSync(locale);
    state = locale;
  }
}

const _network = NetworkData(routes: [], edges: [], routeEdges: [], stops: [], attrs: [], lives: [], units: [], publicNodes: {}, nodeGroups: {});

List<LineRow> _rows(int count) => [
      for (var i = 0; i < count; i++)
        LineRow(
          line: BrowseLine(lineId: 'l$i', score: const Score(numMeters: 1000, denMeters: 4000, numUnits: 1, denUnits: 2)),
          strip: const LineStrip(totalMeters: 4000, segments: [StripSegment(0, 1000)]),
          startName: '처음역',
          endName: '끝역',
        ),
    ];

ProviderContainer _container({MapStyleChoice style = MapStyleChoice.plain}) {
  final container = ProviderContainer(overrides: [
    networkProvider.overrideWithValue(Network(_network)),
    nameBookProvider.overrideWithValue(const NameBook(lines: {'l0': '지치부 본선'}, routes: {}, operators: {})),
    todayProvider.overrideWithValue('2026-12-21'),
    floorYearProvider.overrideWithValue(1950),
    railTilesProvider.overrideWithValue('/x/rail.pmtiles'),
    baseTilesProvider.overrideWithValue('/x/base.pmtiles'),
    initialMapStyleProvider.overrideWithValue(style),
    unitHitsProvider.overrideWith((ref) => Stream.value(const <int, String?>{})),
    riddenEdgesProvider.overrideWith((ref) => Stream.value(const {7, 8})),
    riddenEdgeLinesProvider.overrideWith((ref) => Stream.value(const <int, Set<String>>{})),
    riddenYearsProvider.overrideWith((ref) => Stream.value(const {7: 2020})),
    plannedEdgesProvider.overrideWith((ref) => Stream.value(const <int>{})),
    plannedEdgeLinesProvider.overrideWith((ref) => Stream.value(const <int, Set<String>>{})),
    riddenNodesProvider.overrideWith((ref) => Stream.value(const <String>{})),
    stationMarksProvider.overrideWithValue(const StationMarks()),
    stationHubsProvider.overrideWith((ref) async => const <String, String>{}),
    mapMarkersProvider.overrideWith((ref) async => const []),
    prefScoresProvider(const BasisCurrent()).overrideWithValue(const {13: Score(numMeters: 9, denMeters: 10, numUnits: 1, denUnits: 2)}),
    languageProvider.overrideWith(_Language.new),
    plannedSummaryProvider.overrideWith((ref) => const Stream.empty()),
    backupNoticeProvider.overrideWithValue(BackupNotice.noFolder),
    continueRowsProvider.overrideWith((ref) async => _rows(4)),
    unmappedLinesProvider.overrideWith((ref) async => const <String>{}),
    soloLineProvider.overrideWithValue(null),
  ]);
  addTearDown(container.dispose);
  return container;
}

/// 앱의 지도 탭과 같은 꼴: 아래 탭 막대(56)와 시트가 잰 높이를 지도에 넘기는 틀
class _Home extends StatefulWidget {
  const _Home();

  @override
  State<_Home> createState() => _HomeState();
}

class _HomeState extends State<_Home> {
  final _height = ValueNotifier<double>(continueSheetHeight);

  @override
  void dispose() {
    _height.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        bottomNavigationBar: const SizedBox(height: 56),
        body: ValueListenableBuilder(
          valueListenable: _height,
          builder: (context, height, _) => MapHomeScreen(
            notice: const BackupNoticeBar(),
            sheet: ContinueSheet(height: _height),
            sheetHeight: height,
          ),
        ),
      );
}

Future<void> _pump(
  WidgetTester tester,
  ProviderContainer container, {
  required Size size,
  AppLocale locale = AppLocale.ko,
  double scale = maxTextScale,
  TargetPlatform platform = TargetPlatform.android,
  Brightness brightness = Brightness.light,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  LocaleSettings.setLocaleSync(locale);
  addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: TranslationProvider(
        child: MaterialApp(
          theme: appTheme(brightness).copyWith(platform: platform),
          themeAnimationDuration: Duration.zero,
          locale: locale.flutterLocale,
          supportedLocales: AppLocaleUtils.supportedLocales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          builder: withOverlayStyle,
          home: const _Home(),
        ),
      ),
    ),
  );
  // 시트가 높이를 재고 지도가 그 높이로 다시 짓는다
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// 표식 그림을 다 올리고 처음 칠하기까지 끝낸다. 그림은 엔진이 실제 시간에 굽는다
Future<void> _untilPainted(WidgetTester tester, FakeMap map) async {
  // 탄 선은 표식 그림보다 먼저 온다. 그림을 다 올린 뒤에 보내는 역 층까지 기다린다
  for (var i = 0; i < 200 && map.filters[stationLayer] == null; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump(const Duration(milliseconds: 30));
  }
  expect(map.filters, contains(stationLayer));
  await _settle(tester);
}

/// 24ms로 묶은 갱신까지 다 보내게 한다
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 30));
  }
}

/// 누르면 실제로 그 위젯(또는 그 안)에 닿는가
void _expectTappable(WidgetTester tester, Finder finder, {String? reason}) => expect(finder.hitTestable(), findsOneWidget, reason: reason);

void main() {
  setUpAll(() async {
    final loader = FontLoader(appFontFamily);
    for (final weight in const ['Regular', 'Medium', 'Bold']) {
      loader.addFont(File('assets/fonts/Pretendard-$weight.otf').readAsBytes().then((bytes) => ByteData.sublistView(bytes)));
    }
    await loader.load();
  });

  group('배치', () {
    for (final locale in AppLocale.values) {
      for (final size in const [Size(844, 390), Size(390, 360), Size(320, 568), Size(390, 844), Size(320, 640)]) {
        for (final open in [false, true]) {
          testWidgets('${locale.languageCode} ${size.width.toInt()}×${size.height.toInt()} ${open ? '판을 모두 켬' : '처음'}: 겹치거나 가려진 단추가 없다', (tester) async {
            useFakeMap();
            final container = _container();
            await _pump(tester, container, size: size, locale: locale);
            final t = locale.buildSync().map;
            Finder pill(String label) => find.widgetWithText(FilterPill, label);
            if (open) {
              container.read(soloLineIdProvider.notifier).set('l0');
              for (final label in [t.chip.heat, t.chip.year]) {
                await tester.ensureVisible(pill(label));
                await tester.pumpAndSettle();
                await tester.tap(pill(label));
                await tester.pumpAndSettle();
              }
            }
            expect(tester.takeException(), isNull);
            final sheetTop = tester.getRect(find.byType(DraggableScrollableSheet)).bottom - tester.widget<MapHomeScreen>(find.byType(MapHomeScreen)).sheetHeight;

            final style = find.byTooltip(t.mapStyle), whole = find.byTooltip(t.wholeJapan);
            _expectTappable(tester, style);
            _expectTappable(tester, whole);
            final legend = find.byType(MapLegendButton);
            // 지도 엔진이 그리는 출처(i)의 자리
            final info = Rect.fromCircle(center: Offset(MapInfoMark.android.center.dx, sheetTop - MapInfoMark.android.center.dy), radius: MapInfoMark.android.size / 2);
            final buttons = {
              '지도 스타일': tester.getRect(style),
              '전국 보기': tester.getRect(whole),
              if (tester.widget<MapLegendButton>(legend).visible) '범례': tester.getRect(legend),
              '출처': info,
            };
            if (buttons.containsKey('범례')) _expectTappable(tester, legend);

            // 위쪽 묶음에서 보이는 것마다 단추·출처와 겹치지 않고 시트 밑으로 들어가지 않는다
            Rect shown(Finder finder) {
              final scroll = tester.getRect(find.ancestor(of: finder, matching: find.byType(SingleChildScrollView)).last);
              final rect = tester.getRect(finder);
              return rect.overlaps(scroll) ? rect.intersect(scroll) : Rect.zero;
            }

            void check(String name, Finder finder) {
              final rect = shown(finder);
              if (rect.isEmpty) return;
              expect(rect.bottom, lessThanOrEqualTo(sheetTop), reason: name);
              expect(rect.right, lessThanOrEqualTo(size.width), reason: name);
              for (final MapEntry(:key, :value) in buttons.entries) {
                expect(rect.overlaps(value), isFalse, reason: '$name $rect와 $key $value');
              }
            }

            final cards = {
              '검색창': find.text(t.search),
              '완주율': find.text('–').evaluate().isEmpty ? find.textContaining('%').first : find.text('–'),
              if (open) ...{
                '단독 보기': pill('지치부 본선'),
                '히트맵 범례': find.byType(MapHeatLegend),
                '연도 판': find.byType(Slider),
                '연도 안내': findShown(t.yearHint),
              },
              '백업 안내': find.byType(BackupNoticeBar),
            };
            for (final MapEntry(:key, :value) in cards.entries) {
              check(key, value);
              // 안 보이는 것은 굴리면 온전히 나온다. 시트나 단추에 가려 닿지 못하는 판이 없다
              await tester.ensureVisible(value);
              await tester.pumpAndSettle();
              final rect = tester.getRect(value);
              expect(shown(value).height, closeTo(rect.height, 0.5), reason: '$key: 굴리면 다 보인다');
              check(key, value);
            }
            for (final label in [t.chip.ridden, t.chip.closed, t.chip.names, t.chip.heat, t.chip.year]) {
              await tester.ensureVisible(pill(label));
              await tester.pumpAndSettle();
              _expectTappable(tester, pill(label), reason: label);
            }
            if (open) {
              await tester.ensureVisible(find.byType(Slider));
              await tester.pumpAndSettle();
              _expectTappable(tester, find.byType(Slider));
            }
            expect(tester.takeException(), isNull);
            await tester.pumpWidget(const SizedBox());
            await tester.pump(const Duration(seconds: 1));
          });
        }
      }
    }

    testWidgets('보통 폰 화면에서는 검색창이 양옆 16을 남기고 다 차지한다', (tester) async {
      useFakeMap();
      await _pump(tester, _container(), size: const Size(390, 844), scale: 1);
      final overlay = tester.renderObject<RenderMapOverlay>(find.byType(MapOverlay));
      RenderBox? bar;
      overlay.visitChildren((child) {
        if ((child.parentData! as BoxParentData).offset == const Offset(16, 8)) bar = child as RenderBox;
      });
      expect(bar?.size.width, 390 - 32);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('키보드로 아주 낮아져도 던지지 않는다', (tester) async {
      useFakeMap();
      await _pump(tester, _container(), size: const Size(360, 640));
      for (final height in [300.0, 120.0, 60.0]) {
        tester.view.physicalSize = Size(360, height);
        await tester.pump();
        await tester.pump();
        expect(tester.takeException(), isNull, reason: '$height');
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('판 옆 빈 곳의 손길은 지도로 간다', (tester) async {
      useFakeMap();
      await _pump(tester, _container(), size: const Size(390, 844));
      final notice = tester.getRect(find.descendant(of: find.byType(BackupNoticeBar), matching: find.byType(Material)).first);
      final beside = Offset((notice.right + 390) / 2, notice.center.dy);
      expect(notice.right, lessThan(350));
      final hits = tester.hitTestOnBinding(beside).path.map((entry) => entry.target);
      expect(hits, contains(tester.renderObject(find.byKey(const ValueKey('fake-map')))));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  });

  group('지도 수명', () {
    testWidgets('스타일을 읽는 중에 지도를 닫아도 던지지 않는다', (tester) async {
      useFakeMap();
      await _pump(tester, _container(), size: const Size(390, 844));
      final map = fakeMaps.single;
      map.imageGate = Completer<void>();
      map.styleLoaded();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump(const Duration(milliseconds: 30));
      await tester.pumpWidget(const SizedBox());
      expect(map.gone, isTrue);
      map.imageGate!.complete();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
      expect(map.images, isEmpty);
    });

    testWidgets('닫힌 뒤에 스타일이 올라왔다고 알려도 던지지 않는다', (tester) async {
      useFakeMap();
      await _pump(tester, _container(), size: const Size(390, 844));
      final map = fakeMaps.single;
      await tester.pumpWidget(const SizedBox());
      map.styleLoaded();
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
    });

    testWidgets('화면 밀도가 바뀌면 보던 자리에서 지도를 새로 만들어 단추 자리와 글자 크기를 다시 정한다', (tester) async {
      useFakeMap();
      await _pump(tester, _container(), size: const Size(390, 844));
      const seen = CameraPosition(target: LatLng(35.6, 139.7), zoom: 11);
      fakeMaps.single.styleLoaded();
      await _untilPainted(tester, fakeMaps.single);
      fakeMaps.single
        ..onCameraMovePlatform(seen)
        ..onCameraIdlePlatform(seen);
      await tester.pump();
      tester.view.devicePixelRatio = 1.5;
      tester.view.physicalSize = const Size(585, 1266);
      await tester.pump();
      await tester.pump();
      expect(fakeMaps, hasLength(2));
      expect(fakeMaps.first.gone, isTrue);
      expect(fakeMaps.last.created['initialCameraPosition'], seen.toMap());
      expect(tester.widget<MapStartCover>(find.byType(MapStartCover)).covered, isTrue, reason: '새 지도도 첫 그림까지 덮는다');
      fakeMaps.last.styleLoaded();
      await _untilPainted(tester, fakeMaps.last);
      expect(fakeMaps.last.moves, isEmpty, reason: '보던 자리를 전국 보기로 되돌리지 않는다');
      expect(tester.widget<MapStartCover>(find.byType(MapStartCover)).covered, isFalse);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('iOS: 지도 엔진이 다는 화면 읽기 이름을 앱에서 고른 언어로 보낸다', (tester) async {
    useFakeMap();
    const channel = MethodChannel('app.noriori/map_labels');
    final sent = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      sent.add(call.arguments);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    await _pump(tester, _container(), size: const Size(390, 844), locale: AppLocale.ja, platform: TargetPlatform.iOS);
    fakeMaps.single.styleLoaded();
    await tester.pump();
    final t = AppLocale.ja.buildSync();
    expect(sent.last, {'map': t.tabs.map, 'compass': t.map.compass, 'about': t.map.about});
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  group('첫 스타일', () {
    Map<String, dynamic> layer(String style, String id) =>
        ((jsonDecode(style) as Map<String, dynamic>)['layers'] as List<dynamic>).cast<Map<String, dynamic>>().singleWhere((layer) => layer['id'] == id);

    for (final choice in MapStyleChoice.values) {
      testWidgets('${choice.name}: 켜자마자 고른 지도 스타일의 층이 보인다', (tester) async {
        useFakeMap();
        await _pump(tester, _container(style: choice), size: const Size(390, 844));
        final style = fakeMaps.single.created['styleString'] as String;
        for (final id in [...standardGroundLayers, ...terrainMapLayers]) {
          final found = layer(style, id);
          if (found['type'] == 'symbol') continue;
          expect((found['layout'] as Map)['visibility'], mapLayerShown(id, choice) ? 'visible' : 'none', reason: id);
        }
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
      });
    }

    // Android의 지도 면은 첫 그림 전에 검다(2026-12-25 콜드 스타트 화면)
    for (final (choice, brightness) in [for (final c in MapStyleChoice.values) for (final b in Brightness.values) (c, b)]) {
      testWidgets('${choice.name} ${brightness.name}: 스타일이 올라올 때까지 지도 바탕색으로 덮고, 올라온 뒤 서서히 걷는다', (tester) async {
        useFakeMap();
        await _pump(tester, _container(style: choice), size: const Size(390, 844), brightness: brightness);
        double shown() => tester.widget<FadeTransition>(find.descendant(of: find.byType(MapStartCover), matching: find.byType(FadeTransition))).opacity.value;
        final created = fakeMaps.single.created;
        // 덮개와 엔진의 첫 색은 그 스타일의 맨 밑 바탕 층과 같은 색이고 비치지 않는다
        final style = created['styleString'] as String;
        final terrain = layer(style, terrainGroundLayer);
        final ground = (terrain['layout'] as Map)['visibility'] == 'visible' ? terrain : layer(style, 'land');
        final cover = tester.widget<ColoredBox>(find.descendant(of: find.byType(MapStartCover), matching: find.byType(ColoredBox))).color;
        expect(hexColor(cover), (ground['paint'] as Map)['background-color']);
        expect(cover.a, 1);
        expect((created['options'] as Map)['foregroundLoadColor'], cover.toARGB32());
        expect(tester.getRect(find.byType(MapStartCover)), tester.getRect(find.byKey(const ValueKey('fake-map'))));
        await tester.pump(const Duration(seconds: 3));
        expect(shown(), 1, reason: '스타일이 늦어도 검은 면이 비치지 않는다');
        fakeMaps.single.styleLoaded();
        // 한 프레임을 그린 뒤 걷기 시작하고, 그다음 프레임이 움직임의 처음이다
        for (var i = 0; i < 3; i++) {
          await tester.pump();
        }
        await tester.pump(MapStartCover.fade ~/ 2);
        expect(shown(), inExclusiveRange(0, 1));
        await tester.pump(MapStartCover.fade);
        expect(shown(), 0);
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('폐선 표시를 끈 앱은 처음 스타일부터 폐선이 없다', (tester) async {
      useFakeMap();
      final container = _container();
      container.read(displayOptionsProvider.notifier).reload(const DisplayOptions(showClosed: false));
      await _pump(tester, container, size: const Size(390, 844));
      final style = fakeMaps.single.created['styleString'] as String;
      for (final id in [railClosedLayer, riddenClosedLayer, stationClosedLayer]) {
        expect((layer(style, id)['layout'] as Map)['visibility'], 'none', reason: id);
      }
      expect((layer(style, railLayer)['layout'] as Map?)?['visibility'], isNot('none'));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('탄 선은 표식 그림을 기다리지 않고 칠한다', (tester) async {
      useFakeMap();
      await _pump(tester, _container(), size: const Size(390, 844));
      final map = fakeMaps.single;
      map.styleLoaded();
      // 그림을 만드는 일은 실제 시간이 있어야 끝난다. 화면만 넘기면 그림은 아직 없다
      await _settle(tester);
      expect(map.filters, contains(riddenOtherLayer));
      expect(map.filters, isNot(contains(stationLayer)));
      await _untilPainted(tester, map);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('지도 스타일을 바꿀 때는 스타일을 다시 싣지 않고, 테마를 바꿀 때는 보낸 필터를 옮겨 싣는다', (tester) async {
      useFakeMap();
      final container = _container();
      await _pump(tester, container, size: const Size(390, 844));
      final map = fakeMaps.single;
      map.styleLoaded();
      await _untilPainted(tester, map);
      map.updates.clear();
      container.read(mapStyleChoiceProvider.notifier).reload(MapStyleChoice.terrain);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));
      expect(map.updates.where((update) => update.containsKey('styleString')), isEmpty);
      expect(map.visible[terrainGroundLayer], isTrue);

      await _pump(tester, container, size: const Size(390, 844), brightness: Brightness.dark);
      final style = map.updates.lastWhere((update) => update.containsKey('styleString'))['styleString'] as String;
      expect(layer(style, riddenOtherLayer)['filter'], map.filters[riddenOtherLayer]);
      expect((layer(style, terrainGroundLayer)['layout'] as Map)['visibility'], 'visible');
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('언어를 바꾸면 역 이름과 지명이 그 언어인 스타일로 다시 싣는다', (tester) async {
      useFakeMap();
      final container = _container();
      await _pump(tester, container, size: const Size(390, 844));
      final map = fakeMaps.single;
      expect(jsonEncode(layer(map.created['styleString'] as String, stationNameLayer)), contains('["get","ko"]'));
      (container.read(languageProvider.notifier) as _Language).show(AppLocale.en);
      await tester.pump();
      final style = map.updates.lastWhere((update) => update.containsKey('styleString'))['styleString'] as String;
      for (final id in [stationNameLayer, stationClosedNameLayer, hubNameLayer]) {
        expect(jsonEncode(layer(style, id)), allOf(contains('["get","en"]'), isNot(contains('["get","ko"]'))), reason: id);
      }
      expect(style, contains(AppLocale.en.buildSync().prefNames.first));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    test('그림을 쓰는 글자 층은 처음 값을 바꾸지 않는다', () {
      const symbol = {
        'id': 'a',
        'type': 'symbol',
        'layout': {'visibility': 'none'},
      };
      const line = {'id': 'b', 'type': 'line', 'filter': ['==', 1, 1]};
      final out = startLayers(const [symbol, line], visible: const {'a': true, 'b': false}, filters: const {'b': ['all']});
      expect(out.first, symbol);
      expect(out.last, {
        'id': 'b',
        'type': 'line',
        'filter': ['all'],
        'layout': {'visibility': 'none'},
      });
    });
  });

  group('칩을 누른 뒤의 층', () {
    Finder pill(String label) => find.widgetWithText(FilterPill, label);

    testWidgets('「승차만」을 빠르게 켰다 꺼도 켜기 전 모습으로 돌아온다', (tester) async {
      useFakeMap();
      await _pump(tester, _container(), size: const Size(390, 844));
      final map = fakeMaps.single;
      map.styleLoaded();
      await _untilPainted(tester, map);
      final before = (jsonEncode(map.filters), {...map.visible});
      final chip = pill(AppLocale.ko.buildSync().map.chip.ridden);
      final gate = map.filterGate = Completer<void>();
      await tester.tap(chip);
      await tester.pump();
      await tester.tap(chip);
      await tester.pump();
      map.filterGate = null;
      gate.complete();
      await _settle(tester);
      expect(jsonEncode(map.filters), before.$1);
      expect(map.visible, before.$2);
      // 한 번만 누르면 바뀐다
      await tester.tap(chip);
      await _settle(tester);
      expect(jsonEncode(map.filters), isNot(before.$1));
      expect(map.visible[railLayer], isFalse);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('느린 엔진에서 갱신 하나는 시작할 때의 상태를 끝까지 그리고, 그사이 바뀐 것은 다음 갱신이 처음부터 그린다', (tester) async {
      useFakeMap();
      await _pump(tester, _container(), size: const Size(390, 844));
      final map = fakeMaps.single;
      map.styleLoaded();
      await _untilPainted(tester, map);
      final chip = pill(AppLocale.ko.buildSync().map.chip.ridden);
      Future<List<String>> sentBy(Future<void> Function() act) async {
        map.sent.clear();
        await act();
        await _settle(tester);
        return [for (final (id, value) in map.sent) '$id ${jsonEncode(value)}'];
      }

      final on = await sentBy(() => tester.tap(chip));
      final off = await sentBy(() => tester.tap(chip));
      expect(on, isNotEmpty);
      expect(off, isNotEmpty);
      final both = await sentBy(() async {
        final gate = map.filterGate = Completer<void>();
        await tester.tap(chip);
        await _settle(tester);
        await tester.tap(chip);
        await tester.pump();
        map.filterGate = null;
        gate.complete();
      });
      expect(both, [...on, ...off]);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('테마를 거듭 바꾸면 앞 테마의 늦은 그림이 지금 테마의 이름으로 올라오지 않고, 새 스타일이 올라올 때까지 층에 보내지 않는다', (tester) async {
      useFakeMap();
      final container = _container();
      await _pump(tester, container, size: const Size(390, 844));
      final map = fakeMaps.single;
      final gate = map.imageGate = Completer<void>();
      map.styleLoaded();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await _settle(tester);
      // 앞 테마의 그림을 올리는 사이에 어두운 테마가 된다
      await _pump(tester, container, size: const Size(390, 844), brightness: Brightness.dark);
      map.sent.clear();
      map.imageGate = null;
      gate.complete();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await _settle(tester);
      await tester.tap(pill(AppLocale.ko.buildSync().map.chip.ridden));
      await _settle(tester);
      expect(map.sent, isEmpty, reason: '스타일이 올라오는 동안');
      expect(map.images.where((name) => name.endsWith('-dark')), isEmpty);

      map.images.clear();
      map.filters.clear();
      map.styleLoaded();
      await _untilPainted(tester, map);
      final style = map.updates.lastWhere((update) => update.containsKey('styleString'))['styleString'] as String;
      final named = RegExp(r'"icon-image":"([^"]+)"').allMatches(style).map((match) => match.group(1)!).where((name) => name.startsWith('tail') || name.startsWith('hub-blocker')).toSet();
      expect(named, {'tail-dark', 'tail-ridden-dark', 'hub-blocker-dark'});
      expect(map.images.toSet(), containsAll(named));
      expect(map.images.where((name) => name.endsWith('-light')), isEmpty);
      expect(map.visible[railLayer], isFalse, reason: '올라오는 사이에 누른 「승차만」도 그린다');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('히트맵을 켠 채 테마가 바뀌고 새 스타일을 읽는 사이에 꺼도 히트맵이 남지 않는다', (tester) async {
      useFakeMap();
      final container = _container();
      await _pump(tester, container, size: const Size(390, 844));
      final map = fakeMaps.single;
      map.styleLoaded();
      await _untilPainted(tester, map);
      final chip = pill(AppLocale.ko.buildSync().map.chip.heat);
      await tester.ensureVisible(chip);
      await tester.pumpAndSettle();
      await tester.tap(chip);
      await _settle(tester);
      final painted = jsonEncode(map.filters['${heatLayer}3']);
      expect(painted, isNot(jsonEncode(heatFilter(const {}))));

      await _pump(tester, container, size: const Size(390, 844), brightness: Brightness.dark);
      await tester.tap(chip);
      await _settle(tester);
      // 새 스타일은 켰을 때의 필터를 담은 채로 올라온다
      final style = map.updates.lastWhere((update) => update.containsKey('styleString'))['styleString'] as String;
      final layers = ((jsonDecode(style) as Map<String, dynamic>)['layers'] as List<dynamic>).cast<Map<String, dynamic>>();
      map.filters
        ..clear()
        ..addAll({for (final layer in layers) layer['id'] as String: layer['filter']});
      expect(jsonEncode(map.filters['${heatLayer}3']), painted);
      final images = map.images.length;
      map.images.clear();
      map.styleLoaded();
      for (var i = 0; i < 200 && map.images.length < images; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 30));
      }
      await _settle(tester);
      expect(jsonEncode(map.filters['${heatLayer}3']), jsonEncode(heatFilter(const {})));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('화면 읽기: 연도 막대는 해로, 히트맵 범례는 무엇의 %인지와 함께 읽는다', (tester) async {
      final semantics = tester.ensureSemantics();
      useFakeMap();
      await _pump(tester, _container(), size: const Size(390, 844));
      final t = AppLocale.ko.buildSync();
      for (final label in [t.map.chip.heat, t.map.chip.year]) {
        await tester.ensureVisible(pill(label));
        await tester.pumpAndSettle();
        await tester.tap(pill(label));
        await tester.pumpAndSettle();
      }
      expect(find.semantics.byValue('2026년'), findsOne);
      expect(tester.getSemantics(find.text('50%+')).label, '${t.map.legendHeat}\n0%\n50%+');
      semantics.dispose();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  });

  group('범례 시트', () {
    for (final locale in AppLocale.values) {
      testWidgets('${locale.languageCode}: 낮은 화면에서도 넘치지 않고, 제목이나 손잡이를 끌어 닫는다', (tester) async {
        useFakeMap();
        await _pump(tester, _container(), size: const Size(320, 568), locale: locale);
        final t = locale.buildSync().map;
        for (final close in ['제목', '손잡이', '화면 읽기']) {
          await tester.tap(find.byType(MapLegendButton));
          await tester.pumpAndSettle();
          expect(find.byType(MapLegend), findsOneWidget);
          expect(tester.takeException(), isNull);
          final sheet = tester.getRect(find.byType(BottomSheet));
          final closeLabel = tester.widget<ModalBarrier>(find.byType(ModalBarrier).last).semanticsLabel!;
          expect(closeLabel, MaterialLocalizations.of(tester.element(find.byType(MapLegend))).modalBarrierDismissLabel, reason: '바깥을 누르는 자리의 이름은 가림막이 아니라 닫기다');
          switch (close) {
            case '제목':
              await tester.drag(find.descendant(of: find.byType(MapLegend), matching: find.text(t.legend)), const Offset(0, 300));
            case '손잡이':
              await tester.dragFrom(sheet.topCenter + const Offset(0, 24), const Offset(0, 300));
            case _:
              tester.semantics.tap(find.semantics.byLabel(closeLabel).last);
          }
          await tester.pumpAndSettle();
          expect(find.byType(MapLegend), findsNothing, reason: close);
        }
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
      });
    }
  });
}
