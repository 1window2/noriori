import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/spotlight_provider.dart';
import 'package:noriori/features/map/ui/map_home_screen.dart';
import 'package:noriori/features/record/controller/record_session_controller.dart';
import 'package:noriori/features/record/controller/service_session_controller.dart';
import 'package:noriori/features/record/controller/train_session_controller.dart';
import 'package:noriori/features/record/ui/line_search_screen.dart';
import 'package:noriori/features/record/ui/map_spotlight_card.dart';
import 'package:noriori/features/record/ui/service_session_screen.dart';
import 'package:noriori/features/record/ui/train_session_screen.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';

import 'real_pack_rig.dart';
import 'station_rig.dart';
import 'train_rig.dart';
import 'whole_words.dart';

// 지도 스포트라이트에서 돌아온 화면이 떠날 때의 상태 그대로인지 본다 (DESIGN §7.2 「지도 스포트라이트」). DB가 늦게 답해도 같아야 한다.

void main() {
  late RealPack rig;
  setUpAll(() async {
    await loadAppFont();
    if (noPack == null) rig = await RealPack.open();
  });
  tearDownAll(() async {
    if (noPack == null) await rig.close();
  });

  /// 돌려준 것을 마칠 때까지 DB의 모든 읽기를 세운다. 트랜잭션이 연결을 쥐고 있으면 다른 읽기는 줄을 선다.
  Future<Completer<void>> hold(StationApp app) async {
    final gate = Completer<void>();
    var answered = false;
    await app.tester.runAsync(() async {
      final held = Completer<void>();
      unawaited(rig.session.db.transaction(() {
        held.complete();
        return gate.future;
      }));
      await held.future;
      unawaited(rig.session.db.customSelect('SELECT 1').get().then((_) => answered = true));
    });
    await app.settle(5);
    expect(answered, isFalse, reason: 'DB가 멈춰 있지 않다');
    return gate;
  }

  ScrollPosition listOf(WidgetTester tester, Type screen) => tester
      .state<ScrollableState>(find.descendant(of: find.descendant(of: find.byType(screen), matching: find.byType(ListView)).last, matching: find.byType(Scrollable)).first)
      .position;

  testWidgets('열차: DB가 멈춘 채 돌아와도 고른 역·길·날짜·굴린 자리가 바로 있고, 답이 늦게 와도 바뀌지 않는다', skip: noPack != null, (tester) async {
    await openAt(tester, rig, '/train/nt_haruka?from=n_kyoto', (app) async {
      TrainSessionState state() => app.container.read(trainSessionProvider);
      final controller = app.container.read(trainSessionProvider.notifier);
      expect(state().from, isNotNull, reason: '연 역이 출발역이다');
      final last = state().rows.length - 1;
      controller
        ..setDate('2025-05-03')
        ..clear()
        ..tap(state().rows.indexWhere((row) => row.node == 'n_kyoto'))
        ..tap(last);
      await app.settle(20);
      listOf(tester, TrainSessionScreen).jumpTo(120);
      await app.settle(4);
      final before = state();
      expect(before.to, last);
      expect(before.legs, isNotEmpty);

      await tester.tap(keyed('train-map'));
      await app.settle(40);
      expect(app.path, '/map');
      final target = app.container.read(spotlightProvider)!;
      expect(target.ref, isA<SpotTrain>().having((ref) => ref.trainId, 'trainId', 'nt_haruka'));
      expect(target.anchorNodeId, 'n_kyoto', reason: '화면이 열린 역이 기준역이다');
      expect(target.day, DateSpan.parse('2025-05-03'));
      expect(target.recordable, isFalse);
      expect(keyed('spotlight-record'), findsNothing);

      final gate = await hold(app);
      try {
        await tester.tap(keyed('spotlight-close'));
        await app.settle(10);
        void same(String when) {
          expect(app.path, '/train/nt_haruka', reason: when);
          final now = state();
          expect((now.from, now.to, now.chosen, now.branch, now.dateInput), (before.from, before.to, before.chosen, before.branch, before.dateInput), reason: when);
          expect(now.rows.length, before.rows.length, reason: when);
          expect(now.names, before.names, reason: when);
          expect([for (final leg in now.legs!) (leg.fromNode, leg.toNode, leg.lineId)], [for (final leg in before.legs!) (leg.fromNode, leg.toNode, leg.lineId)], reason: when);
          expect(listOf(tester, TrainSessionScreen).pixels, 120, reason: when);
        }

        same('DB가 멈춰 있을 때');
        gate.complete();
        await app.settle(40);
        same('DB가 답한 뒤');
      } finally {
        // 기다리던 읽기를 다 흘려보낸다. 남은 채 닫으면 다음 시험의 읽기가 끝나지 않는다
        if (!gate.isCompleted) gate.complete();
        await app.settle(40);
      }
      expect(app.container.read(spotlightProvider), isNull);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('운행 계통: DB가 멈춘 채 돌아와도 고른 역·날짜·굴린 자리가 바로 있고, 답이 늦게 와도 바뀌지 않는다', skip: noPack != null, (tester) async {
    await openAt(tester, rig, '/service/s_saikyo?from=n_shinjuku', (app) async {
      ServiceSessionState state() => app.container.read(serviceSessionProvider);
      expect(state().from?.node, 'n_shinjuku');
      final controller = app.container.read(serviceSessionProvider.notifier)..setDate('2025-05-03');
      await app.settle(20);
      controller.tap(state().stops.lastWhere((stop) => state().open.contains(stop.node) && stop.node != 'n_shinjuku'));
      await app.settle(20);
      listOf(tester, ServiceSessionScreen).jumpTo(120);
      await app.settle(4);
      final before = state();
      expect(before.to, isNotNull);

      await tester.tap(keyed('service-map'));
      await app.settle(40);
      expect(app.path, '/map');
      expect(app.container.read(spotlightProvider)!.ref, const SpotService('s_saikyo'));
      expect(app.container.read(spotlightProvider)!.anchorNodeId, 'n_shinjuku');

      final gate = await hold(app);
      try {
        await tester.tap(keyed('spotlight-close'));
        await app.settle(10);
        void same(String when) {
          expect(app.path, '/service/s_saikyo', reason: when);
          final now = state();
          expect((now.from?.node, now.to?.node, now.up, now.laps, now.dateInput, now.title), (before.from?.node, before.to?.node, before.up, before.laps, before.dateInput, before.title), reason: when);
          expect(now.names, before.names, reason: when);
          expect(now.legs?.length, before.legs?.length, reason: when);
          expect(listOf(tester, ServiceSessionScreen).pixels, 120, reason: when);
        }

        same('DB가 멈춰 있을 때');
        gate.complete();
        await app.settle(40);
        same('DB가 답한 뒤');
      } finally {
        // 기다리던 읽기를 다 흘려보낸다. 남은 채 닫으면 다음 시험의 읽기가 끝나지 않는다
        if (!gate.isCompleted) gate.complete();
        await app.settle(40);
      }
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('먼저 떠 있던 열기가 되돌린 상태보다 늦게 끝나도 덮지 않는다', skip: noPack != null, (tester) async {
    await openAt(tester, rig, '/train/nt_haruka?from=n_kyoto', (app) async {
      final train = app.container.read(trainSessionProvider.notifier)..pickWhole();
      await app.settle(10);
      final trainBefore = app.container.read(trainSessionProvider);
      expect(trainBefore.to, isNotNull);
      final keep = app.container.listen(serviceSessionProvider, (_, _) {});
      final service = app.container.read(serviceSessionProvider.notifier);
      await tester.runAsync(() => service.open('s_saikyo', fromNode: 'n_shinjuku'));
      final serviceBefore = app.container.read(serviceSessionProvider);
      expect(serviceBefore.from, isNotNull);

      final gate = await hold(app);
      // 다른 대상을 여는 중에 되돌린다
      var opened = 0;
      for (final opening in [train.open('nt_shonan'), service.open('s_chuo_rapid')]) {
        unawaited(opening.then((_) => opened++));
      }
      train.restoreSnapshot(trainBefore);
      service.restoreSnapshot(serviceBefore);
      gate.complete();
      await app.settle(40);
      expect(opened, 2);
      final now = app.container.read(trainSessionProvider), then = app.container.read(serviceSessionProvider);
      expect((now.train?.id, now.from, now.to, now.chosen), (trainBefore.train?.id, trainBefore.from, trainBefore.to, trainBefore.chosen));
      expect((then.service?.id, then.from?.node), ('s_saikyo', 'n_shinjuku'));
      keep.close();
    });
  });

  testWidgets('찾기에서 열차를 거쳐 지도로 갔다 오면 열차, 그 밑의 찾기도 적은 말과 굴린 자리가 그대로다. 자판은 다시 뜨지 않는다', skip: noPack != null, (tester) async {
    await openAt(tester, rig, '/search', (app) async {
      expect(tester.testTextInput.isVisible, isTrue, reason: '처음에는 바로 적는다');
      await tester.enterText(find.byType(TextField), '교토');
      await app.settle(40);
      final list = listOf(tester, LineSearchScreen);
      expect(list.maxScrollExtent, greaterThan(120));
      list.jumpTo(120);
      await app.settle(2);
      unawaited(app.router.push<void>('/train/nt_haruka?from=n_kyoto'));
      await app.settle(40);
      await tester.tap(keyed('train-map'));
      await app.settle(40);
      expect(app.path, '/map');
      await tester.tap(keyed('spotlight-close'));
      await app.settle(40);
      expect(app.path, '/train/nt_haruka');
      expect(await app.back(), isTrue);
      expect(app.path, '/search');
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '교토');
      expect(listOf(tester, LineSearchScreen).pixels, 120);
      expect(tester.testTextInput.isVisible, isFalse);
      expect(await app.back(), isTrue);
      expect(app.path, '/map');
      // 한 번 쓰고 버린다. 새로 연 찾기는 비어 있다
      unawaited(app.router.push<void>('/search'));
      await app.settle();
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    });
  });

  group('스포트라이트의 「기록하기」', () {
    /// 지도에서 바로 [target]을 비춘다.
    Future<void> spot(StationApp app, MapSpotlightTarget target) async {
      final home = find.byType(MapHomeScreen);
      openSpotlight(app.tester.element(home), app.tester.state<ConsumerState>(home).ref, target);
      await app.settle(50);
      expect(keyed('spotlight-record'), findsOneWidget);
    }

    Future<void> onMap(WidgetTester tester, Future<void> Function(StationApp app) body) async {
      final app = await pumpStationApp(tester, rig);
      try {
        await body(app);
      } finally {
        await app.close();
      }
    }

    for (final (name, target, path, map) in const [
      ('열차', MapSpotlightTarget(ref: SpotTrain('nt_haruka'), anchorNodeId: 'n_kyoto'), '/train/nt_haruka', 'train-map'),
      ('운행 계통', MapSpotlightTarget(ref: SpotService('s_saikyo'), anchorNodeId: 'n_shinjuku'), '/service/s_saikyo', 'service-map'),
    ]) {
      testWidgets('$name: 연 화면에는 지도 단추가 없고, 뒤로 한 번이나 저장이면 보던 스포트라이트다', skip: noPack != null, (tester) async {
        await onMap(tester, (app) async {
          await spot(app, target);
          for (final saves in const [false, true]) {
            await tester.tap(keyed('spotlight-record'));
            await app.settle(40);
            expect(app.path, path);
            expect(keyed(map), findsNothing, reason: '저장 $saves');
            if (saves) {
              if (name == '열차') {
                final state = app.container.read(trainSessionProvider);
                expect(app.container.read(trainSessionProvider.notifier).tap(state.rows.length - 1), TrainTap.done);
              } else {
                final state = app.container.read(serviceSessionProvider);
                app.container.read(serviceSessionProvider.notifier).tap(state.stops.lastWhere((stop) => state.open.contains(stop.node) && stop.node != 'n_shinjuku'));
              }
              await app.settle(30);
              final before = (await savedRides(app, rig)).length;
              final save = find.widgetWithText(FilledButton, AppLocale.ko.buildSync().session.save);
              await tester.tap(name == '열차' ? keyed('train-save') : save);
              await app.settle(60);
              expect((await savedRides(app, rig)).length, greaterThan(before));
            } else {
              expect(await app.back(), isTrue);
            }
            await app.settle(20);
            expect(app.path, '/map', reason: '저장 $saves');
            expect(app.container.read(spotlightProvider), target, reason: '저장 $saves');
            expect(find.byType(MapSpotlightCard), findsOneWidget);
          }
          expect(tester.takeException(), isNull);
        });
      });
    }

    // 후카가와의 루모이 본선은 노선이 통째로 없어졌고, 카루이자와의 신에츠 본선은 이 구간만 없어지고 노선은 살아 있다
    for (final (name, node, line) in const [('후카가와', 'n_fukagawa', 'l_rumoi_main_line'), ('카루이자와', 'n_karuizawa', 'l_shinetsu_main_line')]) {
      testWidgets('이제 다니지 않는 줄에서 비춘 노선도 그 줄을 눌렀을 때와 같은 계통·출발역·날짜 모름으로 연다 ($name)', skip: noPack != null, (tester) async {
        await openAt(tester, rig, '/station/$node', size: const Size(390, 3000), (app) async {
          final row = keyed('station-line-$line');
          (String?, String?, String?, String?) opened() {
            final state = app.container.read(recordSessionProvider);
            return (state.lineId, state.routeId, state.from?.node, state.dateInput);
          }

          await tester.tap(row);
          await app.settle(40);
          final direct = opened();
          expect(direct.$1, line);
          expect(direct.$2, isNotNull);
          expect(direct.$3, node);
          expect(direct.$4, isNull, reason: '날짜 모름');
          await app.back();
          await app.settle(20);

          await tester.tap(find.descendant(of: row, matching: find.byIcon(Icons.map_outlined)));
          await app.settle(50);
          final target = app.container.read(spotlightProvider)!;
          expect((target.routeId, target.dateUnknown), (direct.$2, true));
          await tester.tap(keyed('spotlight-record'));
          await app.settle(40);
          expect(opened(), direct);
        });
      });
    }
  });

  test('떠 둔 상태는 돌아온 뒤에만, 한 번만 준다', () {
    final back = SpotlightReturn();
    var value = 'a';
    final release = back.keep('search', () => value);
    back.capture(null);
    expect(back.hasRoute, isFalse);
    expect(back.take<String>('search'), isNull, reason: '지도에서 바로 들어왔으면 되돌릴 화면이 없다');
    release();
    value = 'b';
    expect(back.take<String>('search'), isNull);
  });

  test('갈래만 바뀐 열차는 같은 대상이고, 날짜나 기준역이 바뀌면 다른 대상이다', () {
    const target = MapSpotlightTarget(ref: SpotTrain('nt_a', branchIndex: 0), anchorNodeId: 'n_a');
    expect(target.withRef(const SpotTrain('nt_a', branchIndex: 1)).sameSubject(target), isTrue);
    expect(target.withRef(const SpotTrain('nt_b')).sameSubject(target), isFalse);
    expect(MapSpotlightTarget(ref: target.ref, anchorNodeId: 'n_b').sameSubject(target), isFalse);
    expect(MapSpotlightTarget(ref: target.ref, anchorNodeId: 'n_a', day: DateSpan.parse('1968-10-01')).sameSubject(target), isFalse);
    expect(target.sameSubject(null), isFalse);
  });
}
