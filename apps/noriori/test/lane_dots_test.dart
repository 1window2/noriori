import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/features/record/ui/session_painters.dart';
import 'package:noriori_core/noriori_core.dart';

void main() {
  test('끝난 상대의 점은 현행 상대가 있는 자리를 덮지 않는다', () {
    const gone = LaneMark(LaneRole.stop, gone: true);
    const live = LaneMark(LaneRole.stop);
    expect(laneDots(const [gone]), const [gone]);
    expect(laneDots(const [live, gone]), const [live]);
    // 상대의 기점·종점도 점이고, 현행 상대가 그 역에서 끝나면 끝난 상대의 점을 찍지 않는다 (사용자 결정 2026-12-01)
    const end = LaneMark(LaneRole.endNode);
    expect(laneDots(const [end, gone]), const [end]);
    expect(laneDots(const [LaneMark(LaneRole.startNode, gone: true)]), hasLength(1));
  });

  group('병주 역의 환승 캡슐 (사용자 결정 2026-12-01)', () {
    const style = LaneStyle(color: Color(0xFF000001), gone: Color(0xFF000002), background: Color(0xFFFFFFFF));
    const dot = TransferDot(flow: TransferFlow.through, color: Color(0xFF000003));
    StopPainter painter({List<LaneMark> lanes = const [], List<TransferDot> dots = const [], bool laneCapsule = true}) => StopPainter(
          centerY: 20,
          above: null,
          below: null,
          ring: const Color(0xFF000000),
          fill: const Color(0xFFFFFFFF),
          background: const Color(0xFFFFFFFF),
          radius: 8.5,
          ringWidth: 3.5,
          selected: false,
          selectColor: const Color(0xFF0000FF),
          dots: dots,
          capsule: null,
          lanes: lanes,
          laneStyle: style,
          laneCapsule: laneCapsule,
        );
    const x = SelectorRuler.trunkX, r = SelectorRuler.capsuleRadius;
    const stop = LaneMark(LaneRole.stop), pass = LaneMark(LaneRole.pass);

    test('병주 상대가 서면 오른쪽으로 늘고 왼쪽과 같은 간격이다', () {
      expect(SelectorRuler.laneX - x, SelectorRuler.nodeGap);
      final both = painter(lanes: const [stop], dots: const [dot]).capsuleAt(20)!;
      expect(both.right - x, x - both.left);
      final lane = painter(lanes: const [stop]).capsuleAt(20)!;
      expect(lane.left, x - r);
      expect(lane.right, SelectorRuler.laneX + r);
    });

    test('지나가기만 하거나 폐역이면 늘리지 않는다', () {
      expect(painter(lanes: const [pass]).capsuleAt(20), isNull);
      expect(painter(lanes: const [stop], laneCapsule: false).capsuleAt(20), isNull);
      expect(painter(lanes: const [pass], dots: const [dot]).capsuleAt(20)!.right, x + r);
    });

    test('기점·종점도 환승이라 늘린다', () {
      for (final role in [LaneRole.startNode, LaneRole.endNode]) {
        expect(painter(lanes: [LaneMark(role)]).capsuleAt(20)!.right, SelectorRuler.laneX + r);
      }
    });

    test('역 원 테와 점 테 사이가 점 테끼리와 같다 (DESIGN §8.1)', () {
      const dotEdge = SelectorRuler.dotRadius + SelectorRuler.dotWidth / 2;
      const beside = SelectorRuler.nodeGap - (8.5 + 3.5 / 2) - dotEdge, between = SelectorRuler.dotGap - dotEdge * 2;
      expect((beside - between).abs(), lessThan(0.1));
      // 괄호 세로선은 점이 셋인 캡슐의 첫째와 둘째 사이 한가운데다
      expect(bracketX, x - SelectorRuler.nodeGap - SelectorRuler.dotGap * 1.5);
    });

    test('접힌 선형 안의 자리: 병주 선에서 나온 곡선이 원에 닿기 전에 끝나고, 분기 줄기와 병주 선이 겹치지 않는다', () {
      for (final compact in [true, false]) {
        final lane = SelectorRuler.lane(compact), curve = SelectorRuler.laneCurve(compact);
        if (compact) expect(lane + curve, lessThanOrEqualTo(SelectorRuler.node(compact, lane: true) - 5));
        expect(lane - SelectorRuler.stem(compact), greaterThanOrEqualTo(4), reason: '$compact');
      }
      expect((SelectorRuler.stem(true), SelectorRuler.lane(true), SelectorRuler.node(true, lane: true)), (84, 88, 97));
      expect((SelectorRuler.curve(true), SelectorRuler.laneCurve(true), SelectorRuler.laneDot(true)), (4, 4, 3));
      // 접히지 않은 화면은 그대로다
      expect((SelectorRuler.lane(false), SelectorRuler.node(false), SelectorRuler.node(false, lane: true)), (96, SelectorRuler.nodeX, SelectorRuler.nodeX));
    });

    test('병주 점은 큰 어깨 곡선에 닿지 않는다', () {
      // 어깨: 중심 (stem−10, 10), 반지름 10, 굵기 2.5. 점: 반지름 4, 테 1.6
      final gap = (const Offset(SelectorRuler.laneX, 0) - const Offset(SelectorRuler.stemX - SelectorRuler.laneBend, SelectorRuler.laneBend)).distance - SelectorRuler.laneBend - 1.25 - SelectorRuler.laneDotRadius - SelectorRuler.dotWidth / 2;
      expect(gap, greaterThan(0.5));
    });
  });
}
