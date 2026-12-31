import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/router.dart' show stationTargetOf;
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/widgets/notice_snack.dart' show noticeHeight, showNotice;
import 'package:noriori/features/map/map_filters.dart' show noneFilter;
import 'package:noriori/features/map/map_layer_ids.dart';
import 'package:noriori/features/map/ui/map_home_panels.dart' show MapFilterChips, MapFloating;
import 'package:noriori/features/map/ui/map_home_screen.dart';
import 'package:noriori/features/record/controller/station_detail_controller.dart';
import 'package:noriori/features/record/ui/continue_sheet.dart';
import 'package:noriori/features/record/ui/map_panel_look.dart';
import 'package:noriori/features/record/ui/map_sheets.dart' show LinePicker, LineSheet;
import 'package:noriori/features/record/ui/station_body.dart' show StationSections;
import 'package:noriori/features/record/ui/station_panel.dart';
import 'package:noriori/features/record/ui/station_panel_detent.dart';
import 'package:noriori/features/record/ui/station_visits.dart' show StationRecordStrip;
import 'package:noriori/i18n/strings.g.dart';

import 'real_pack_rig.dart';
import 'shown_text.dart';
import 'station_rig.dart';
import 'whole_words.dart';

// 지도 위의 역 상세 패널 (DESIGN §8.4). 실제 판과 실제 경로로 돌고 지도 엔진만 가짜다.

const _shinjuku = 'n_shinjuku';
const _hamada = 'n_hamada';

extension on StationApp {
  MapHomeScreen get home => tester.widget<MapHomeScreen>(find.byType(MapHomeScreen));

  Future<void> tapStation(String node) async {
    home.onFeature!(MapFeature.platform([node], at: const Offset(100, 100)));
    await settle(30);
  }

  /// 패널 위 끝의 화면 y. 떠 있지 않으면 null이다.
  double? get top => find.byType(StationPanel).evaluate().isEmpty ? null : tester.getTopLeft(_surface).dy;

  Finder get _surface => find.descendant(of: find.byType(StationPanel), matching: find.byType(CustomScrollView));

  Future<void> expand() async {
    await tester.tap(find.bySemanticsLabel('역 상세 펼치기'));
    await settle(30);
  }

  double get bottom => tester.getRect(find.byType(MapHomeScreen)).bottom;

  /// 패널의 높이.
  double get height => bottom - top!;

  /// 머리글을 잡고 [dy]만큼 [speed](dp/s)로 튕긴다. 아래가 양수다.
  Future<void> flick(double dy, double speed, {Finder? on}) async {
    await tester.fling(on ?? findShown('신주쿠').first, Offset(0, dy), speed, warnIfMissed: false);
    await settle(30);
  }

  /// 전국 보기 단추의 아래 끝.
  double get toolBottom => tester.getRect(find.ancestor(of: find.byIcon(Icons.zoom_out_map), matching: find.byType(MapFloating))).bottom;

  double radius() {
    final box = tester.widgetList<DecoratedBox>(find.descendant(of: find.byType(StationPanel), matching: find.byType(DecoratedBox))).firstWhere((b) => (b.decoration as BoxDecoration).boxShadow != null);
    return ((box.decoration as BoxDecoration).borderRadius! as BorderRadius).topLeft.x;
  }
}

final _close = find.descendant(of: find.byType(StationPanel), matching: find.byTooltip('닫기'));

void main() {
  late RealPack rig;
  setUpAll(() async {
    await loadAppFont();
    if (noPack == null) rig = await RealPack.open();
  });
  tearDownAll(() async {
    if (noPack == null) await rig.close();
  });

  testWidgets('역을 누르면 접힌 패널이 뜨고 이어서 타기는 누름·화면 읽기에서 빠진다. 닫으면 돌아온다', skip: noPack != null, (tester) async {
    final handle = tester.ensureSemantics();
    final app = await pumpStationApp(tester, rig);
    expect(app.top, isNull);
    final rest = app.home.sheetHeight;
    await app.tapStation(_shinjuku);
    expect(findShown('신주쿠'), findsWidgets);
    expect(find.byType(LinePicker), findsNothing);
    expect(find.byType(LineSheet), findsNothing);
    // 지도의 60%까지만 차지하고, 지도는 그 높이만큼 비켜 앉는다
    final map = tester.getRect(find.byType(MapHomeScreen));
    expect(map.bottom - app.top!, lessThanOrEqualTo(map.height * StationPanel.halfShare + 0.5));
    expect(app.home.sheetHeight, closeTo(map.bottom - app.top!, 0.5));
    expect(app.radius(), mapPanelRadius);
    // 막이 없다: 위의 지도를 그대로 누를 수 있다
    expect(find.byKey(const ValueKey('fake-map')).hitTestable(at: const Alignment(0, -0.4)), findsOneWidget);
    expect(find.byType(ContinueSheet).hitTestable(), findsNothing);
    final ignored = tester.widget<IgnorePointer>(find.ancestor(of: find.byType(ContinueSheet, skipOffstage: false), matching: find.byType(IgnorePointer, skipOffstage: false)).first);
    expect(ignored.ignoring, isTrue);
    await tester.tap(_close);
    await app.settle(30);
    expect(app.top, isNull);
    expect(app.home.sheetHeight, rest);
    expect(app.path, '/map');
    await app.close();
    handle.dispose();
  });

  testWidgets('패널이 뜬 채 다른 역을 누르면 접힌 자리에서 내용만 바뀐다', skip: noPack != null, (tester) async {
    final app = await pumpStationApp(tester, rig);
    await app.tapStation(_shinjuku);
    await app.expand();
    await app.tapStation(_hamada);
    expect(findShown('하마다'), findsWidgets);
    expect(findShown('신주쿠'), findsNothing);
    expect(find.byType(StationPanel), findsOneWidget);
    final map = tester.getRect(find.byType(MapHomeScreen));
    expect(app.home.sheetHeight, closeTo(map.bottom - app.top!, 0.5), reason: '새 역도 접힌 높이에서 시작한다');
    await app.close();
  });

  testWidgets('연혁을 다 펼친 뒤 다른 역을 누르면 그 역의 연혁은 접힌 채다', skip: noPack != null, (tester) async {
    final app = await pumpStationApp(tester, rig, size: const Size(390, 3000));
    final more = find.byWidgetPredicate((widget) => widget is Text && RegExp(r'^전체 \d+건$').hasMatch(widget.data ?? ''));
    await app.tapStation(_shinjuku);
    await app.expand();
    expect(more, findsOneWidget);
    await tester.ensureVisible(more);
    await tester.tap(more);
    await app.settle(4);
    expect(more, findsNothing);
    await app.tapStation('n_shibuya');
    await app.expand();
    expect(findShown('시부야'), findsWidgets);
    expect(more, findsOneWidget, reason: '앞 역에서 펼친 것이 남지 않는다');
    await app.close();
  });

  testWidgets('패널이 내려가는 사이에 고른 역은 닫히지 않는다', skip: noPack != null, (tester) async {
    final app = await pumpStationApp(tester, rig);
    await app.tapStation(_shinjuku);
    for (final (i, wait) in const [1, 3, 5, 7, 9, 12].indexed) {
      final (next, name) = i.isEven ? (_hamada, '하마다') : (_shinjuku, '신주쿠');
      await tester.tap(_close);
      await app.settle(wait);
      await app.tapStation(next);
      await app.settle(20);
      expect(find.byType(StationPanel), findsOneWidget, reason: '$wait');
      expect(findShown(name), findsWidgets, reason: '$wait');
      expect(app.top, lessThan(800), reason: '$wait');
      expect(app.home.sheetHeight, closeTo(tester.getRect(find.byType(MapHomeScreen)).bottom - app.top!, 0.5), reason: '$wait');
    }
    await app.close();
  });

  for (final (what, wait) in const [('곧바로', 0), ('60 ms 뒤', 60), ('140 ms 뒤', 140)]) {
    testWidgets('굴린 채 펼친 패널을 접다가 $what 닫아도 끝까지 내려간다. 접힌 자리에 걸리지 않는다', skip: noPack != null, (tester) async {
      final app = await pumpStationApp(tester, rig, statusBar: 24);
      final rest = app.home.sheetHeight;
      await app.tapStation(_shinjuku);
      final half = app.height;
      await app.expand();
      await tester.drag(app._surface, const Offset(0, -260));
      await app.settle();
      final scroll = tester.state<ScrollableState>(find.descendant(of: find.byType(StationPanel), matching: find.byType(Scrollable)).first);
      expect(scroll.position.pixels, greaterThan(100));
      await tester.tap(find.byTooltip('역 상세 접기'));
      await tester.pump();
      if (wait > 0) await tester.pump(Duration(milliseconds: wait));
      expect(scroll.position.isScrollingNotifier.value, isTrue, reason: '목록을 되감는 중이다');
      // 지도의 빈 곳을 누른 것과 같이 패널에 손을 대지 않고 닫는다. 손을 대면 되감기가 먼저 멎는다
      app.container.read(stationPanelProvider.notifier).close();
      await app.settle(40);
      expect(app.top, isNull);
      expect(app.home.sheetHeight, rest);

      // ✕를 눌러 닫아도 같고, 다시 열면 접힌 자리다
      await app.tapStation(_shinjuku);
      expect(app.height, closeTo(half, 1));
      await app.expand();
      await tester.drag(app._surface, const Offset(0, -260));
      await app.settle();
      await tester.tap(find.byTooltip('역 상세 접기'));
      await tester.pump(Duration(milliseconds: wait));
      await tester.tap(_close);
      await app.settle(40);
      expect(app.top, isNull);
      await app.close();
    });
  }

  testWidgets('지도의 빈 곳을 누르면 닫히고, 선로를 누르면 닫히면서 노선 고르기가 뜬다', skip: noPack != null, (tester) async {
    final app = await pumpStationApp(tester, rig);
    await app.tapStation(_hamada);
    app.home.onEmpty!();
    await app.settle(30);
    expect(app.top, isNull);

    await app.tapStation(_hamada);
    // 야마노테선과 사이쿄선 등이 함께 지나는 선로
    final edges = [
      for (final edge in rig.network.data.edges)
        if (rig.network.attrsOfEdge(edge.id).map((a) => a.lineId).toSet().length > 1) edge.n,
    ].take(1).toList();
    app.home.onFeature!(MapFeature.edges(edges, at: const Offset(200, 300)));
    await app.settle(30);
    expect(app.top, isNull);
    expect(find.byType(LinePicker), findsOneWidget);
    await app.close();
  });

  testWidgets('안드로이드 뒤로: 펼침 → 접힘 → 닫힘 → 앱이 닫힌다', skip: noPack != null, (tester) async {
    final app = await pumpStationApp(tester, rig, statusBar: 24);
    await app.tapStation(_shinjuku);
    final peek = app.top!;
    await app.expand();
    expect(app.top!, lessThan(peek - detentFullReach));
    expect(app.home.sheetHeight, closeTo(tester.getRect(find.byType(MapHomeScreen)).bottom - peek, 0.5), reason: '펼쳐도 지도는 접힌 높이 그대로다');
    // 굴린 내용은 접기 전에 맨 위로 돌아온다
    await tester.drag(find.descendant(of: find.byType(StationPanel), matching: find.byType(CustomScrollView)), const Offset(0, -300));
    await app.settle();
    expect(await app.back(), isTrue);
    await app.settle();
    expect(app.top!, closeTo(peek, 1));
    final scroll = tester.state<ScrollableState>(find.descendant(of: find.byType(StationPanel), matching: find.byType(Scrollable)).first);
    expect(scroll.position.pixels, 0);
    expect(await app.back(), isTrue);
    expect(app.top, isNull);
    expect(await app.back(), isFalse);
    await app.close();
  });

  testWidgets('화면 끝까지 펼치면 모서리가 펴지고, 큰 이름이 나가면 작은 이름과 접기 단추가 선다', skip: noPack != null, (tester) async {
    final app = await pumpStationApp(tester, rig, statusBar: 24);
    await app.tapStation(_shinjuku);
    await app.expand();
    expect(app.radius(), 0);
    expect(app.top, 24);
    expect(find.byTooltip('역 상세 접기'), findsNothing, reason: '큰 이름이 보이는 동안에는 막대가 없다');
    await tester.drag(find.descendant(of: find.byType(StationPanel), matching: find.byType(CustomScrollView)), const Offset(0, -260));
    await app.settle();
    final small = tester.widgetList<Text>(findShown('신주쿠')).where((t) => t.style?.fontSize == 16);
    expect(small, hasLength(1));
    expect(_close.hitTestable(), findsOneWidget, reason: '닫기 단추는 자리를 지킨다');
    await app.close();
  });

  testWidgets('어느 화면 높이에서든 다 펼치면 위 막대가 서고 뒤의 지도를 읽지 않는다', skip: noPack != null, (tester) async {
    bool blocks() => tester.widgetList<BlockSemantics>(find.descendant(of: find.byType(StationPanel), matching: find.byType(BlockSemantics))).any((b) => b.blocking);
    // 높이의 비율로 되돌린 자리는 화면마다 끝자리가 다르게 떨어진다
    for (final (height, bar) in const [(844.0, 24.0), (852.0, 59.0), (874.0, 62.0), (915.4, 36.6), (923.3, 41.9), (667.0, 20.0)]) {
      final app = await pumpStationApp(tester, rig, size: Size(390, height), statusBar: bar);
      await app.tapStation(_shinjuku);
      expect(blocks(), isFalse, reason: '접힌 패널은 지도와 함께 읽는다');
      await app.expand();
      final why = '$height · $bar';
      expect(app.radius(), 0, reason: why);
      expect(blocks(), isTrue, reason: why);
      await tester.drag(app._surface, const Offset(0, -260));
      await app.settle();
      expect(find.byTooltip('역 상세 접기').hitTestable(), findsOneWidget, reason: why);
      await app.close();
    }
  });

  testWidgets('위 끝에서 0.1픽셀 모자라게 멈춰도 다 펼친 것이다', skip: noPack != null, (tester) async {
    final app = await pumpStationApp(tester, rig, statusBar: 24);
    await app.tapStation(_shinjuku);
    await app.expand();
    final sheet = tester.widget<DraggableScrollableSheet>(find.descendant(of: find.byType(StationPanel), matching: find.byType(DraggableScrollableSheet)));
    final controller = sheet.controller!;
    controller.jumpTo(controller.pixelsToSize(controller.pixels - 0.1));
    await app.settle();
    expect(app.radius(), 0);
    expect(tester.widgetList<BlockSemantics>(find.descendant(of: find.byType(StationPanel), matching: find.byType(BlockSemantics))).any((b) => b.blocking), isTrue);
    // 모자란 만큼은 첫 끌기가 패널을 올리는 데 쓴다
    await tester.drag(app._surface, const Offset(0, -40));
    await tester.drag(app._surface, const Offset(0, -260));
    await app.settle();
    expect(find.byTooltip('역 상세 접기'), findsOneWidget);
    await app.close();
  });

  testWidgets('끌어 올리고 내리면 멈추는 자리에 붙고, 끝까지 내리면 닫힌다', skip: noPack != null, (tester) async {
    final app = await pumpStationApp(tester, rig, statusBar: 24);
    await app.tapStation(_shinjuku);
    final peek = app.top!;
    await tester.fling(findShown('신주쿠'), const Offset(0, -300), 1500);
    await app.settle(30);
    expect(app.top, 24);
    await tester.fling(findShown('신주쿠'), const Offset(0, 250), 1500);
    await app.settle(30);
    expect(app.top!, closeTo(peek, 1));
    await tester.fling(findShown('신주쿠'), const Offset(0, 300), 2000);
    await app.settle(30);
    expect(app.top, isNull);
    expect(app.container.read(stationPanelProvider), isNull);
    await app.close();
  });

  group('세 자리: 요약·접힘·펼침', () {
    /// 손끝 알림의 수.
    List<String> clicks(WidgetTester tester) {
      final out = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') out.add('${call.arguments}');
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      return out;
    }

    testWidgets('튕긴 세기대로 자리를 옮기고 그때마다 손끝에 한 번 알린다. 닫힘은 알리지 않는다', skip: noPack != null, (tester) async {
      final clicked = clicks(tester);
      final app = await pumpStationApp(tester, rig, statusBar: 24);
      await app.tapStation(_shinjuku);
      final half = app.height;
      expect(clicked, isEmpty, reason: '눌러서 연 것은 알리지 않는다');

      await app.flick(80, 900);
      final peek = app.height;
      expect(half - peek, greaterThanOrEqualTo(detentPeekReach));
      expect(find.byType(StationRecordStrip).hitTestable(), findsOneWidget, reason: '내 기록 띠까지 보인다');
      expect(tester.getRect(find.byType(StationRecordStrip)).bottom, closeTo(app.bottom, 1));
      expect(app.home.sheetHeight, closeTo(peek, 0.5));
      expect(clicked, hasLength(1));

      await app.flick(-80, 900);
      expect(app.height, closeTo(half, 1));
      await app.flick(80, 900);
      expect(clicked, hasLength(3));

      // 세게 위로: 펼침까지 한 번에. 지도는 요약 높이를 지킨다
      await app.flick(-100, 2600);
      expect(app.top, 24);
      expect(app.home.sheetHeight, closeTo(peek, 0.5));
      expect(clicked, hasLength(4));

      await app.flick(100, 2600);
      expect(app.height, closeTo(peek, 1), reason: '세게 아래로: 요약까지');
      expect(clicked, hasLength(5));

      await app.flick(80, 900);
      expect(app.top, isNull);
      expect(clicked, hasLength(5));
      await app.close();
    });

    for (final by in const ['손잡이', '머리글']) {
      testWidgets('$by로 펼친 뒤 목록을 끌지 않고 바로 뒤로 가도 접힘으로 돌아온다. 누른 것은 손끝에 알리지 않는다', skip: noPack != null, (tester) async {
        final clicked = clicks(tester);
        final app = await pumpStationApp(tester, rig, statusBar: 24);
        await app.tapStation(_shinjuku);
        final half = app.height;
        // 꺾쇠로 접은 뒤에도 같다
        for (final round in const [1, 2]) {
          await tester.tap(by == '손잡이' ? find.bySemanticsLabel('역 상세 펼치기') : findShown('신주쿠').first);
          await app.settle(30);
          expect(app.top, 24, reason: '$round');
          expect(find.bySemanticsLabel('역 상세 펼치기'), findsNothing, reason: '$round: 다 펼친 손잡이는 접는 꺾쇠다');
          final chevron = find.bySemanticsLabel('역 상세 접기');
          expect(chevron, findsOneWidget, reason: '$round');
          if (round == 1) {
            expect(await app.back(), isTrue);
          } else {
            await tester.tap(chevron);
          }
          await app.settle(30);
          expect(find.byType(StationPanel), findsOneWidget, reason: '$round: 닫히지 않는다');
          expect(app.height, closeTo(half, 1), reason: '$round');
          expect(find.bySemanticsLabel('역 상세 펼치기'), findsOneWidget, reason: '$round');
        }
        expect(clicked, isEmpty);
        expect(await app.back(), isTrue);
        expect(app.top, isNull, reason: '접힌 자리에서 뒤로는 닫기다');
        await app.close();
      });
    }

    testWidgets('두 손가락: 먼저 튕기고 뗀 손가락의 빠르기는 버리고, 마지막에 뗀 손가락으로 정한다', skip: noPack != null, (tester) async {
      final clicked = clicks(tester);
      final app = await pumpStationApp(tester, rig, statusBar: 24);
      await app.tapStation(_shinjuku);
      final half = app.height;
      final at = tester.getCenter(findShown('신주쿠').first);
      Future<void> pull(TestGesture finger, int from, double dy) async {
        for (var i = 1; i <= 5; i++) {
          await finger.moveBy(Offset(0, dy), timeStamp: Duration(milliseconds: from + i * 8));
          await tester.pump(const Duration(milliseconds: 8));
        }
      }

      final first = await tester.createGesture(pointer: 31), second = await tester.createGesture(pointer: 32);
      await first.down(at, timeStamp: Duration.zero);
      await second.down(at + const Offset(60, 0), timeStamp: Duration.zero);
      await pull(first, 0, -20);
      await first.up(timeStamp: const Duration(milliseconds: 41));
      await app.settle(4);
      expect(app.top, greaterThan(24 + detentFullReach), reason: '남은 손가락이 쥐고 있다');
      await second.up(timeStamp: const Duration(milliseconds: 400));
      await app.settle(30);
      expect(app.height, closeTo(half, 1), reason: '가만히 있던 손가락을 뗐다');
      expect(clicked, isEmpty);

      // 거꾸로 마지막 손가락이 튕기면 간다
      await first.down(at, timeStamp: const Duration(seconds: 1));
      await second.down(at + const Offset(60, 0), timeStamp: const Duration(seconds: 1));
      // 조금 움직여야 머리글을 누른 것이 아니다
      await pull(first, 1000, -6);
      await first.up(timeStamp: const Duration(milliseconds: 1200));
      await pull(second, 1200, -20);
      await second.up(timeStamp: const Duration(milliseconds: 1241));
      await app.settle(30);
      expect(app.top, 24);
      expect(clicked, hasLength(1));
      await app.close();
    });

    testWidgets('펼친 채 목록만 굴리면 지도에 멈췄다고 다시 알리지 않는다. 자리나 역이 바뀌면 알린다', skip: noPack != null, (tester) async {
      final app = await pumpStationApp(tester, rig, statusBar: 24);
      await app.tapStation(_shinjuku);
      await app.expand();
      int told() => tester.widget<MapPanelHost>(find.byType(MapPanelHost)).settled!.value;
      final before = told();
      for (final dy in const [-200.0, -120.0, 90.0]) {
        await tester.drag(app._surface, Offset(0, dy));
        await app.settle(12);
      }
      expect(app.top, 24);
      expect(told(), before);
      expect(await app.back(), isTrue);
      await app.settle(20);
      await app.flick(80, 900);
      expect(told(), greaterThan(before), reason: '요약으로 내려갔다');
      final peek = told();
      await app.tapStation('n_ueno');
      expect(told(), greaterThan(peek), reason: '다른 역이다');
      await app.close();
    });

    testWidgets('접힘에서 세게 내리면 닫히고, 조금 끌다 놓으면 제자리로 돌아온다', skip: noPack != null, (tester) async {
      final app = await pumpStationApp(tester, rig, statusBar: 24);
      await app.tapStation(_shinjuku);
      final half = app.height;
      await tester.timedDrag(findShown('신주쿠').first, const Offset(0, 40), const Duration(milliseconds: 600));
      await app.settle(30);
      expect(app.height, closeTo(half, 1));
      await app.flick(120, 2600);
      expect(app.top, isNull);
      await app.close();
    });

    testWidgets('굴러간 목록을 세게 끌어 내려도 한 자리이고, 위 막대로도 접힌다', skip: noPack != null, (tester) async {
      final app = await pumpStationApp(tester, rig, statusBar: 24);
      await app.tapStation(_shinjuku);
      final half = app.height;
      final scroll = tester.state<ScrollableState>(find.descendant(of: find.byType(StationPanel), matching: find.byType(Scrollable)).first);
      for (final byBar in const [false, true]) {
        await app.expand();
        await tester.drag(app._surface, const Offset(0, -260));
        await app.settle();
        final offset = scroll.position.pixels;
        expect(offset, greaterThan(100));
        if (byBar) {
          await app.flick(160, 2600, on: find.byTooltip('역 상세 접기'));
        } else {
          await app.flick(offset + 160, 2600, on: app._surface);
        }
        expect(app.height, closeTo(half, 1), reason: '막대 $byBar');
        expect(scroll.position.pixels, 0);
        expect(find.byTooltip('역 상세 접기'), findsNothing);
      }
      await app.close();
    });

    testWidgets('요약에서 다른 역을 누르면 요약이고, 요약 자리가 없는 역이면 접힘이다', skip: noPack != null, (tester) async {
      final app = await pumpStationApp(tester, rig);
      await app.tapStation(_shinjuku);
      await app.flick(80, 900);
      await app.tapStation('n_ueno');
      expect(findShown('우에노'), findsWidgets);
      expect(tester.getRect(find.byType(StationRecordStrip)).bottom, closeTo(app.bottom, 1), reason: '요약으로 뜬다');
      // 노선이 하나인 역
      await app.tapStation('n_harajuku');
      expect(app.height, greaterThan(tester.getRect(find.byType(StationRecordStrip)).bottom - app.top! + 20));
      expect(find.bySemanticsLabel('요약만 보기'), findsNothing);
      await app.close();
    });

    testWidgets('알림이 뜨면 요약만 그만큼 비켜 올라가고, 접힘과 펼침은 제자리에서 목록 끝을 비운다. 지도는 어느 때도 움직이지 않는다', skip: noPack != null, (tester) async {
      final app = await pumpStationApp(tester, rig, statusBar: 24);
      await app.tapStation(_shinjuku);
      ScrollPosition list() => tester.state<ScrollableState>(find.descendant(of: find.byType(StationPanel), matching: find.byType(Scrollable)).first).position;
      Future<double> notice() async {
        showNotice(ScaffoldMessenger.of(tester.element(find.byType(StationPanel))), '방문 표시 해제', duration: const Duration(minutes: 1));
        await app.settle(20);
        expect(noticeHeight.value, greaterThan(40));
        return noticeHeight.value;
      }

      Future<void> clear() async {
        ScaffoldMessenger.of(tester.element(find.byType(StationPanel))).removeCurrentSnackBar();
        await app.settle(20);
        expect(noticeHeight.value, 0);
      }

      // 접힘
      final half = app.height, map = app.home.sheetHeight, tools = app.toolBottom;
      await notice();
      expect(app.height, closeTo(half, 0.5));
      expect((app.home.sheetHeight, app.toolBottom), (map, tools));
      await clear();
      expect(app.height, closeTo(half, 0.5));

      // 요약
      await app.flick(80, 900);
      final peek = app.height, small = app.home.sheetHeight, low = app.toolBottom;
      expect(peek, lessThan(half));
      final lift = await notice();
      expect(app.height, closeTo(peek + lift, 0.5));
      expect(tester.getRect(find.byType(StationRecordStrip)).bottom, lessThanOrEqualTo(app.bottom - lift + 0.5), reason: '내 기록 띠가 알림 위에 있다');
      expect(app.home.sheetHeight, closeTo(small, 0.5));
      expect(app.toolBottom, closeTo(low, 0.5));
      // 알림이 뜬 채로 펴고 접어도 접힘은 같은 높이다
      await app.expand();
      expect(app.height, closeTo(half, 0.5));
      expect(app.home.sheetHeight, closeTo(map, 0.5));
      await app.flick(80, 900);
      expect(app.height, closeTo(peek + lift, 0.5));
      await clear();
      expect(app.height, closeTo(peek, 0.5));

      // 펼침: 높이는 그대로이고 끝까지 굴리면 마지막 줄이 알림 위로 온다
      await app.expand();
      await app.expand();
      final full = app.height, end = list().maxScrollExtent;
      final room = await notice();
      expect(app.height, closeTo(full, 0.5));
      expect(list().maxScrollExtent, closeTo(end + room, 0.5));
      list().jumpTo(list().maxScrollExtent);
      await app.settle(4);
      expect(tester.getRect(find.byType(StationSections)).bottom, lessThanOrEqualTo(app.bottom - room + 0.5));
      await clear();
      await app.close();
    });

    testWidgets('요약 자리가 없는 역도 알림이 떴다고 올라가지 않고, 방문 토글은 알림에 가리지 않는다', skip: noPack != null, (tester) async {
      final app = await pumpStationApp(tester, rig, statusBar: 24);
      await app.tapStation(_hamada);
      final half = app.height;
      showNotice(ScaffoldMessenger.of(tester.element(find.byType(StationPanel))), '방문 표시 해제', duration: const Duration(minutes: 1));
      await app.settle(20);
      expect(app.height, closeTo(half, 0.5));
      expect(app.bottom - tester.getRect(find.byType(StationRecordStrip)).bottom, greaterThanOrEqualTo(noticeHeight.value));
      await app.close();
    });

    testWidgets('안드로이드 뒤로: 요약에서는 닫힌다', skip: noPack != null, (tester) async {
      final app = await pumpStationApp(tester, rig);
      await app.tapStation(_shinjuku);
      await app.flick(80, 900);
      expect(await app.back(), isTrue);
      expect(app.top, isNull);
      await app.close();
    });

    testWidgets('화면 읽기는 손잡이의 동작으로 요약을 보고, 손잡이로 다시 편다', skip: noPack != null, (tester) async {
      final handle = tester.ensureSemantics();
      final app = await pumpStationApp(tester, rig);
      await app.tapStation(_shinjuku);
      final half = app.height;
      final grip = find.bySemanticsLabel('역 상세 펼치기');
      final action = CustomSemanticsAction.getIdentifier(const CustomSemanticsAction(label: '요약만 보기'));
      expect(tester.getSemantics(grip).getSemanticsData().customSemanticsActionIds, contains(action));
      tester.binding.performSemanticsAction(
          SemanticsActionEvent(type: SemanticsAction.customAction, nodeId: tester.getSemantics(grip).id, viewId: tester.view.viewId, arguments: action));
      await app.settle(30);
      expect(app.height, lessThan(half - detentPeekReach + 1));
      expect(tester.getSemantics(grip).getSemanticsData().customSemanticsActionIds ?? const [], isEmpty);
      await app.expand();
      expect(app.height, closeTo(half, 1), reason: '한 자리씩 편다');
      await app.close();
      handle.dispose();
    });

    testWidgets('끄는 동안 오른쪽 단추가 패널 위 끝을 따라가고, 이어서 타기는 그보다 낮을 때만 비친다', skip: noPack != null, (tester) async {
      final app = await pumpStationApp(tester, rig, statusBar: 24);
      final rest = app.home.sheetHeight;
      await app.tapStation(_shinjuku);
      final half = app.height, gap = app.top! - app.toolBottom;
      final builds = app.home;
      bool bare() => tester.widget<Visibility>(find.ancestor(of: find.byType(ContinueSheet, skipOffstage: false), matching: find.byType(Visibility, skipOffstage: false)).first).visible;
      final finger = await tester.startGesture(tester.getCenter(findShown('신주쿠').first));
      await finger.moveBy(const Offset(0, 20));
      for (var i = 0; i < 6; i++) {
        await finger.moveBy(const Offset(0, 25));
        await tester.pump();
        expect(app.top! - app.toolBottom, closeTo(gap, 0.5), reason: '$i');
        expect(bare(), app.height < rest, reason: '$i');
      }
      expect(app.home, same(builds), reason: '지도를 다시 짓지 않는다');
      expect(app.home.sheetHeight, closeTo(half, 0.5), reason: '멈추기 전에는 카메라 여백이 그대로다');
      while (app.height > rest - 40) {
        await finger.moveBy(const Offset(0, 25));
        await tester.pump();
      }
      expect(bare(), isTrue);
      expect(app.bottom - app.toolBottom, closeTo(rest + gap, 0.5), reason: '이어서 타기 밑으로 들어가지 않는다');
      await finger.moveBy(const Offset(0, -600));
      await tester.pump();
      expect(app.bottom - app.toolBottom, closeTo(half + gap, 0.5), reason: '접힌 높이를 넘지 않는다');
      await finger.up();
      await app.settle(30);
      await app.close();
    });
  });

  testWidgets('내용이 접힌 높이에 거의 다 들면 멈추는 자리는 하나이고 펼치기가 없다', skip: noPack != null, (tester) async {
    final app = await pumpStationApp(tester, rig, size: const Size(390, 1400));
    await app.tapStation('n_tochomae');
    final all = tester.getRect(find.byType(MapHomeScreen)).bottom - app.top!;
    final reach = find.bySemanticsLabel('역 상세 펼치기').evaluate().isNotEmpty;
    // 높은 화면에서도 접힌 패널은 노선 줄까지만이다. 아래 절이 48dp 넘게 남아 있으면 펼칠 수 있다
    expect(reach, isTrue);
    await app.expand();
    final full = tester.getRect(find.byType(MapHomeScreen)).bottom - app.top!;
    expect(full - all, greaterThanOrEqualTo(detentFullReach));
    expect(app.radius(), mapPanelRadius, reason: '화면을 채우지 않으면 모서리는 그대로다');
    await app.close();
  });

  testWidgets('펼친 높이가 위의 검색창·칩에 걸리면 끝까지 펼치고, 칩 아래에 들면 거기서 멈춘다', skip: noPack != null, (tester) async {
    // 다 펼친 패널의 높이를 먼저 재고, 위 끝이 칩의 아래 끝보다 20dp 위에 오는 화면과 20dp 아래에 오는 화면을 만든다
    const tall = 1600.0;
    Future<StationApp> openAt(double height) async {
      final app = await pumpStationApp(tester, rig, size: Size(402, height), statusBar: 62);
      await app.tapStation('n_mashike');
      await app.expand();
      return app;
    }

    var app = await openAt(tall);
    final chips = tester.getRect(find.byType(MapFilterChips)).bottom;
    expect(chips, greaterThan(62 + 90));
    final spare = app.top! - chips;
    expect(spare, greaterThan(20), reason: '높은 화면에서는 칩에 닿지 않는다');
    await app.close();

    app = await openAt(tall - spare - 20);
    expect(app.top!, closeTo(62, 0.01), reason: '칩을 자르지 않고 다 덮는다');
    expect(app.radius(), closeTo(0, 0.01));
    await app.close();

    app = await openAt(tall - spare + 20);
    expect(app.top!, closeTo(chips + 20, 1));
    expect(app.radius(), mapPanelRadius);
    await app.close();
  });

  testWidgets('노선 줄·정보·계통 줄로 간 뒤 돌아와도 패널이 그대로다', skip: noPack != null, (tester) async {
    final app = await pumpStationApp(tester, rig, statusBar: 24);
    await app.tapStation(_hamada);
    final top = app.top!;
    await tester.tap(find.byKey(const ValueKey('station-line-l_sanin_main_line')));
    await app.settle(30);
    expect(app.path, isNot('/map'));
    await app.back();
    expect(app.path, '/map');
    expect(app.top!, closeTo(top, 1));
    await tester.tap(find.byTooltip('산인 본선 노선 상세'));
    await app.settle(30);
    expect(app.path, '/line/l_sanin_main_line');
    await app.back();
    expect(app.path, '/map');
    expect(app.top!, closeTo(top, 1));
    await app.close();
  });

  testWidgets('고른 역에 고리를 두르고 닫으면 지운다', skip: noPack != null, (tester) async {
    final app = await pumpStationApp(tester, rig);
    await app.tapStation(_hamada);
    final group = rig.network.data.groupNumbers[rig.network.groupOf(_hamada)];
    expect('${app.map.filters[selectedStationLayer]}', contains('$group'));
    app.home.onEmpty!();
    await app.settle(30);
    expect(app.map.filters[selectedStationLayer], noneFilter);
    // 환승역은 통합 노드에 두른다
    app.home.onFeature!(const MapFeature.platform([_shinjuku], hub: true, name: '신주쿠', at: Offset(100, 100)));
    await app.settle(30);
    expect('${app.map.filters[selectedHubLayer]}', contains(rig.network.data.hubs[_shinjuku]!));
    await app.close();
  });

  testWidgets('이 판에 없는 역이면 빈 패널로 남지 않는다', skip: noPack != null, (tester) async {
    final app = await pumpStationApp(tester, rig);
    app.container.read(stationPanelProvider.notifier).open(StationTarget('n_none'));
    await app.settle(30);
    expect(app.top, isNull);
    expect(app.container.read(stationPanelProvider), isNull);
    await app.close();
  });

  test('누른 자리의 역: 통합 노드는 환승역 전체, 승강장은 그 승강장, 선로는 없다', skip: noPack, () {
    final network = rig.network;
    final hub = network.data.hubs[_shinjuku]!;
    expect(stationTargetOf(network, const MapFeature.platform([_shinjuku], hub: true)), StationTarget(hub));
    expect(stationTargetOf(network, const MapFeature.platform([_shinjuku])), StationTarget(_shinjuku));
    expect(stationTargetOf(network, const MapFeature.edges([1])), isNull);
  });

  // 가장 좁은 화면과 가장 큰 글자. 긴 이름·번호 많은 역·견본 번호가 든 기호·옛 번호·앞뒤 역이 여럿인 역
  const narrow = [
    _shinjuku,
    'n_osaka',
    'n_okayama',
    'n_meitetsu_nagoya',
    'n_tochomae',
    'n_naoetsu',
    'n_choshiguchi',
    'n_minamiaso_mizu_no_umareru_sato_hakusui_kogen',
    'n_kyoto',
    'n_kamakura',
  ];
  for (final locale in AppLocale.values) {
    for (final (width, scale) in const [(320.0, maxTextScale), (390.0, 1.0)]) {
      testWidgets('${locale.languageCode} $width × $scale: 패널과 화면이 넘치지 않고 낱말·번호가 끊기지 않는다', skip: noPack != null, (tester) async {
        final app = await pumpStationApp(tester, rig, size: Size(width, 640), locale: locale, scale: scale, statusBar: 24);
        final broken = <String>{};
        void look(String where) {
          expect(tester.takeException(), isNull, reason: where);
          for (final p in paragraphs(tester)) {
            if (p.debugNeedsLayout || !p.hasSize) continue;
            if (brokenWord(p) ?? brokenNumber(p) case final word?) broken.add('$where: $word');
          }
        }

        for (final node in narrow) {
          await app.tapStation(node);
          look('$node 접힘');
          app.router.go('/map');
          app.container.read(stationPanelProvider.notifier).close();
          await app.settle(10);
        }
        tester.view.physicalSize = Size(width, 4000);
        for (final node in narrow) {
          app.router.go('/map');
          await app.settle(4);
          final done = app.router.push<void>('/station/$node');
          await app.settle();
          look('$node 화면');
          expect(find.byType(CustomScrollView), findsWidgets);
          app.router.pop();
          await app.settle(6);
          await done;
        }
        expect(broken, isEmpty);
        await app.close();
      });
    }
  }

  testWidgets('어두운 화면에서도 같은 판·같은 자리다', skip: noPack != null, (tester) async {
    final app = await pumpStationApp(tester, rig, brightness: Brightness.dark);
    await app.tapStation(_shinjuku);
    expect(tester.takeException(), isNull);
    final box = tester.widgetList<DecoratedBox>(find.descendant(of: find.byType(StationPanel), matching: find.byType(DecoratedBox))).firstWhere((b) => (b.decoration as BoxDecoration).boxShadow != null);
    expect((box.decoration as BoxDecoration).color, tester.element(find.byType(StationPanel)).tokens.paper);
    await app.close();
  });
}
