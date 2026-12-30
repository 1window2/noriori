import 'dart:async' show unawaited;

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/features/record/ui/station_panel_detent.dart';
import 'package:noriori/features/record/ui/station_panel_motion.dart';

// 역 상세 패널의 움직임 (DESIGN §8.4)을 판도 지도도 없이 본다: 손가락 세기, 놓은 뒤 갈 곳, 옮기기의 끊김.

/// 시트 대신 높이와 굴러간 거리만 든다.
final class _Surface implements PanelSurface {
  @override
  double px = 440;
  @override
  double offset = 0;
  @override
  bool reduceMotion = false;

  final jumps = <double>[];

  @override
  void jumpTo(double px) => jumps.add(this.px = px);

  @override
  void scrollTo(double offset) => this.offset = offset;
}

void main() {
  late _Surface surface;
  late StationPanelMotion motion;

  void setUpMotion() {
    surface = _Surface();
    motion = StationPanelMotion(surface, const TestVSync());
    addTearDown(motion.dispose);
  }

  Duration ms(int value) => Duration(milliseconds: value);
  void down(int pointer, double y, int at) => motion.touched(PointerDownEvent(pointer: pointer, timeStamp: ms(at), position: Offset(100, y)));
  void move(int pointer, double y, int at) => motion.dragged(PointerMoveEvent(pointer: pointer, timeStamp: ms(at), position: Offset(100, y)));
  PanelRelease? up(int pointer, double y, int at) => motion.lifted(PointerUpEvent(pointer: pointer, timeStamp: ms(at), position: Offset(100, y)));
  PanelRelease? cancel(int pointer, double y, int at) => motion.lifted(PointerCancelEvent(pointer: pointer, timeStamp: ms(at), position: Offset(100, y)));

  /// [from]에서 [step]씩 다섯 번 8ms마다 옮긴다. 마지막 자리를 돌려준다.
  double pull(int pointer, double from, double step, int at) {
    var y = from;
    for (var i = 1; i <= 5; i++) {
      move(pointer, y += step, at + i * 8);
    }
    return y;
  }

  group('손가락', () {
    testWidgets('한 손가락: 빠르기와 이동은 아래가 양수다', (tester) async {
      setUpMotion();
      down(1, 300, 0);
      expect(motion.held, isTrue);
      final y = pull(1, 300, 16, 0);
      final release = up(1, y, 41)!;
      expect(release.velocity, closeTo(2000, 100));
      expect(release.travel, 80);
      expect(release.startPx, 440);
      expect(release.scrolled, isFalse);
      expect(motion.held, isFalse);
    });

    testWidgets('먼저 튕기고 뗀 손가락의 빠르기는 버린다. 남은 손가락이 이어받는다', (tester) async {
      setUpMotion();
      down(1, 300, 0);
      down(2, 500, 0);
      expect(up(1, pull(1, 300, -20, 0), 41), isNull, reason: '아직 쥐고 있다');
      expect(motion.held, isTrue);
      final release = up(2, 500, 300)!;
      expect(release.velocity, 0);
      expect(release.travel, 0);
    });

    testWidgets('마지막 손가락이 튕기면 그 빠르기다. 가만히 있던 손가락의 자리가 섞이지 않는다', (tester) async {
      setUpMotion();
      down(1, 300, 0);
      down(2, 700, 0);
      final y = pull(2, 700, -20, 0);
      move(1, 300, 41);
      expect(up(1, 300, 41), isNull);
      final release = up(2, y, 42)!;
      expect(release.velocity, closeTo(-2500, 150));
      expect(release.travel, -100);
    });

    testWidgets('손가락을 갈아 짚어도 잡기 시작한 높이는 처음 것이다', (tester) async {
      setUpMotion();
      down(1, 300, 0);
      surface.px = 520;
      down(2, 400, 100);
      up(1, 300, 120);
      down(3, 450, 140);
      expect(up(2, 400, 160), isNull);
      expect(up(3, 450, 400)!.startPx, 440);
      surface.px = 200;
      down(4, 300, 500);
      expect(up(4, 300, 700)!.startPx, 200, reason: '다 뗀 뒤에는 새로 잡는다');
    });

    testWidgets('끊긴 손길은 빠르기가 0이다', (tester) async {
      setUpMotion();
      down(1, 300, 0);
      final release = cancel(1, pull(1, 300, 20, 0), 41)!;
      expect(release.velocity, 0);
      expect(release.travel, 100);
      // 튕긴 손가락을 먼저 떼고 남은 것이 끊겨도 같다
      down(1, 300, 100);
      down(2, 300, 100);
      expect(up(1, pull(1, 300, 20, 100), 141), isNull);
      expect(cancel(2, 300, 142)!.velocity, 0);
    });

    testWidgets('모르는 손가락은 세지 않는다', (tester) async {
      setUpMotion();
      expect(up(9, 300, 0), isNull);
      down(1, 300, 0);
      move(9, 100, 8);
      expect(up(9, 100, 16), isNull);
      expect(motion.held, isTrue);
      expect(up(1, 300, 200)!.travel, 0);
    });

    testWidgets('쥔 동안 한 번이라도 목록이 굴렀으면 굴러간 목록을 끈 것이다', (tester) async {
      setUpMotion();
      surface.offset = 80;
      down(1, 300, 0);
      surface.offset = 0;
      expect(up(1, 300, 200)!.scrolled, isTrue);
      down(1, 300, 300);
      surface.offset = 30;
      move(1, 280, 320);
      surface.offset = 0;
      expect(up(1, 280, 500)!.scrolled, isTrue);
      down(1, 300, 600);
      expect(up(1, 300, 800)!.scrolled, isFalse);
    });
  });

  group('놓은 뒤 갈 곳', () {
    const heights = (peek: 200.0, half: 440.0, full: 800.0);
    PanelSettle settle(StationPanelDetent from, double px, {double startPx = 440, double velocity = 0, double travel = 0, double offset = 0, bool scrolled = false}) =>
        settlePanel(
          heights: heights,
          from: from,
          px: px,
          offset: offset,
          release: (startPx: startPx, velocity: velocity, travel: travel, scrolled: scrolled),
        );

    test('움직이지 않았거나 다 펼친 채 목록만 굴렀으면 그대로다', () {
      expect(settle(StationPanelDetent.half, 440), isA<PanelStay>());
      expect(settle(StationPanelDetent.full, 800, startPx: 800, velocity: -3000, travel: -200, offset: 120, scrolled: true), isA<PanelStay>());
    });

    test('끌어 올리다 펼침에 닿아 목록이 구르면 펼침이고 옮기지 않는다', () {
      final to = settle(StationPanelDetent.half, 800, velocity: -2000, travel: -500, offset: 40, scrolled: true);
      expect(to, isA<PanelGo>().having((go) => go.detent, 'detent', StationPanelDetent.full).having((go) => go.rolling, 'rolling', isTrue));
    });

    test('빠르기대로 다음 자리로 가고, 바닥이면 닫는다', () {
      StationPanelDetent at(PanelSettle to) => (to as PanelGo).detent;
      expect(at(settle(StationPanelDetent.half, 500, velocity: -800, travel: -60)), StationPanelDetent.full);
      expect(at(settle(StationPanelDetent.half, 380, velocity: 800, travel: 60)), StationPanelDetent.peek);
      expect(at(settle(StationPanelDetent.half, 420, travel: 20)), StationPanelDetent.half, reason: '조금 끌다 놓았다');
      expect(settle(StationPanelDetent.half, 380, velocity: 2400, travel: 60), isA<PanelDismiss>());
      expect(settle(StationPanelDetent.peek, 140, startPx: 200, velocity: 800, travel: 60), isA<PanelDismiss>());
    });
  });

  group('옮기기', () {
    testWidgets('끝까지 가면 한 번 다가왔다고, 한 번 다 왔다고 알린다', (tester) async {
      setUpMotion();
      for (final flung in const [null, 900.0]) {
        surface.px = 440;
        var near = 0, arrived = 0;
        unawaited(motion.goTo(800, flung: flung, onNear: () => near++, onArrived: () => arrived++));
        expect(motion.moving, isTrue);
        await tester.pump();
        await tester.pump(ms(50));
        expect(surface.px, inExclusiveRange(440, 800), reason: '$flung');
        expect((near, arrived), (0, 0), reason: '$flung');
        await tester.pumpAndSettle();
        expect(surface.px, 800, reason: '$flung');
        expect((near, arrived), (1, 1), reason: '$flung');
        expect(motion.moving, isFalse);
      }
    });

    testWidgets('세게 놓아도 자리를 지나치지 않고, 굴러간 목록은 패널과 함께 맨 위로 온다', (tester) async {
      setUpMotion();
      surface
        ..px = 780
        ..offset = 300;
      unawaited(motion.goTo(440, flung: -6000, rewind: true));
      await tester.pumpAndSettle();
      expect(surface.jumps, everyElement(greaterThanOrEqualTo(440)));
      expect((surface.px, surface.offset), (440, 0));
    });

    testWidgets('손이 닿으면 그 자리에 서고 다 왔다고 알리지 않는다', (tester) async {
      setUpMotion();
      var arrived = 0;
      unawaited(motion.goTo(800, onArrived: () => arrived++));
      await tester.pump();
      await tester.pump(ms(60));
      final at = surface.px;
      down(1, 300, 0);
      expect(motion.moving, isFalse);
      await tester.pumpAndSettle();
      expect(surface.px, at);
      expect(arrived, 0);
    });

    testWidgets('이미 있는 자리로 다시 보내면 앞서 가던 것을 세운다', (tester) async {
      setUpMotion();
      final arrived = <String>[];
      unawaited(motion.goTo(800, onArrived: () => arrived.add('펼침')));
      await tester.pump();
      await tester.pump(ms(60));
      final at = surface.px;
      unawaited(motion.goTo(at, onArrived: () => arrived.add('여기')));
      expect(motion.moving, isFalse);
      expect(arrived, ['여기']);
      await tester.pump(ms(100));
      await tester.pumpAndSettle();
      expect(surface.px, at, reason: '앞의 움직임이 패널을 끌고 가지 않는다');
      expect(arrived, ['여기']);
    });

    testWidgets('가던 중에 다른 자리로 보내면 뒤의 것만 다 왔다고 알린다', (tester) async {
      setUpMotion();
      final arrived = <double>[];
      unawaited(motion.goTo(800, onArrived: () => arrived.add(800)));
      await tester.pump();
      await tester.pump(ms(60));
      unawaited(motion.goTo(200, flung: -500, onArrived: () => arrived.add(200)));
      await tester.pumpAndSettle();
      expect(surface.px, 200);
      expect(arrived, [200]);
    });

    testWidgets('움직임 줄이기면 바로 옮긴다', (tester) async {
      setUpMotion();
      surface.reduceMotion = true;
      var arrived = 0;
      unawaited(motion.goTo(800, flung: 2000, onArrived: () => arrived++));
      expect(surface.jumps, [800]);
      expect(arrived, 1);
      await tester.pump(ms(100));
      expect(surface.jumps, [800]);
    });
  });
}
