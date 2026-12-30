import 'dart:ui' show lerpDouble;

import 'package:flutter/animation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';

import 'station_panel_detent.dart';

// 역 상세 패널을 끌고 옮기는 일 (DESIGN §8.4). 손가락을 세고, 손을 뗐을 때 갈 자리를 정하고, 그 자리까지 옮긴다. 내용과 멈추는 높이는 패널(station_panel.dart)이 안다.

/// 옮길 시트와 그 안의 목록.
abstract interface class PanelSurface {
  /// 지금 높이(dp).
  double get px;
  void jumpTo(double px);

  /// 목록이 굴러간 거리. 목록이 없으면 0이다.
  double get offset;
  void scrollTo(double offset);

  /// 움직임 줄이기를 켰다. 옮기는 사이를 그리지 않는다.
  bool get reduceMotion;
}

/// 닿아 있는 손가락 하나.
final class _Finger {
  _Finger(PointerDownEvent event)
      : startY = event.position.dy,
        y = event.position.dy,
        tracker = VelocityTracker.withKind(event.kind)..addPosition(event.timeStamp, event.position);

  final double startY;
  double y;
  final VelocityTracker tracker;
}

/// 손을 다 뗐을 때의 기록. 빠르기(dp/s)와 이동(dp)은 마지막에 뗀 손가락의 것이고 아래가 양수다. 끊긴 손길이면 빠르기가 0이다.
typedef PanelRelease = ({double startPx, double velocity, double travel, bool scrolled});

/// 손을 뗀 패널이 할 일.
sealed class PanelSettle {
  const PanelSettle();
}

/// 그대로 둔다. 패널이 움직이지 않았거나, 다 펼친 채 목록만 굴렀다.
final class PanelStay extends PanelSettle {
  const PanelStay();
}

/// 내려가 닫힌다.
final class PanelDismiss extends PanelSettle {
  const PanelDismiss();
}

/// [detent]로 간다. [rolling]이면 이미 그 높이이고 목록이 관성으로 구르는 중이라 옮기지 않는다.
final class PanelGo extends PanelSettle {
  const PanelGo(this.detent, {this.rolling = false});

  final StationPanelDetent detent;
  final bool rolling;
}

/// 손을 뗀 패널이 갈 곳을 정한다. [from]은 끌기 전의 자리, [px]는 지금 높이, [offset]은 목록이 굴러간 거리다.
PanelSettle settlePanel({
  required DetentHeights heights,
  required StationPanelDetent from,
  required double px,
  required double offset,
  required PanelRelease release,
}) {
  final (:peek, :half, :full) = heights;
  final home = switch (from) { StationPanelDetent.peek => peek ?? half, StationPanelDetent.half => half, StationPanelDetent.full => full };
  final rolled = offset > 0.5;
  // 목록의 관성은 그대로 둔다
  if ((px - home).abs() < 0.5 && ((px - release.startPx).abs() < 0.5 || rolled)) return const PanelStay();
  if (full - half > 0.5 && full - px < 0.5 && rolled) return const PanelGo(StationPanelDetent.full, rolling: true);
  final to = resolveDetent(heights: heights, from: from, px: px, velocity: release.velocity, travel: release.travel, scrolled: release.scrolled);
  return to == null ? const PanelDismiss() : PanelGo(to);
}

/// 패널의 움직임: 닿은 손가락들과, 프로그램이 옮기는 중인 이동 하나.
final class StationPanelMotion {
  StationPanelMotion(this._surface, TickerProvider vsync) : _drive = AnimationController.unbounded(vsync: vsync) {
    _drive.addListener(() => _step?.call());
  }

  final PanelSurface _surface;
  final AnimationController _drive;
  VoidCallback? _step;

  /// 옮기는 중인 이동의 차례. 0이면 옮기지 않는다.
  int _turn = 0;
  int _turns = 0;

  final _fingers = <int, _Finger>{};
  double _startPx = 0;
  bool _scrolled = false;

  /// 손을 뗀 패널의 용수철. 임계 감쇠라 튀지 않는다.
  static final _spring = SpringDescription.withDampingRatio(mass: 1, stiffness: 380, ratio: 1);

  /// 자리에 이만큼 다가오면 다 왔다고 알린다.
  static const _nearReach = 8.0;

  /// 손이 닿아 있다.
  bool get held => _fingers.isNotEmpty;

  /// 프로그램이 옮기는 중이다.
  bool get moving => _turn != 0;

  void dispose() {
    _turn = 0;
    _drive.dispose();
  }

  /// 손이 닿았다. 옮기던 것을 그 자리에 세운다.
  void touched(PointerDownEvent event) {
    stop();
    if (_fingers.isEmpty) {
      _startPx = _surface.px;
      _scrolled = _surface.offset > 0.5;
    }
    _fingers[event.pointer] = _Finger(event);
  }

  void dragged(PointerMoveEvent event) {
    final finger = _fingers[event.pointer];
    if (finger == null) return;
    finger
      ..y = event.position.dy
      ..tracker.addPosition(event.timeStamp, event.position);
    _scrolled |= _surface.offset > 0.5;
  }

  /// 손가락 하나를 뗐다(또는 끊겼다). 마지막 손가락이면 그 손가락의 빠르기로 끝낸 기록을 돌려준다. 먼저 뗀 손가락의 빠르기는 버린다:
  /// 남은 손가락이 패널을 계속 쥐고 있다.
  PanelRelease? lifted(PointerEvent event) {
    final finger = _fingers.remove(event.pointer);
    if (finger == null || _fingers.isNotEmpty) return null;
    return (
      startPx: _startPx,
      velocity: event is PointerUpEvent ? finger.tracker.getVelocity().pixelsPerSecond.dy : 0,
      travel: finger.y - finger.startY,
      scrolled: _scrolled,
    );
  }

  /// 옮기던 것을 그 자리에 세운다.
  void stop() {
    _turn = 0;
    _drive.stop();
  }

  /// 높이 [px]로 옮긴다. 끝까지 가면 [onArrived]를 부르고, 손이 닿거나 다른 자리로 옮겨 끊기면 부르지 않는다.
  ///
  /// [flung]이면 손을 뗀 빠르기(dp/s, 위가 양수)를 이어받는 용수철이고, [rewind]면 굴러간 목록이 패널과 함께 맨 위로 돌아온다. 목표에 다가오면 [onNear]를
  /// 한 번 부른다. 시트의 `animateTo`는 쓰지 않는다: 굴리던 관성이 끝나며 옮기기를 끊으면 중간에 선 채 끝났다는 소식도 오지 않는다.
  Future<void> goTo(double px, {double? flung, bool rewind = false, VoidCallback? onNear, VoidCallback? onArrived}) async {
    final turn = _turn = ++_turns;
    final from = _surface.px;
    var near = onNear;
    void follow(double at) {
      _surface.jumpTo(at);
      if (near != null && (at - px).abs() <= _nearReach) {
        near!();
        near = null;
      }
    }

    if (_surface.reduceMotion || (from - px).abs() < 0.5) {
      // 앞서 다른 자리로 가던 것이 남아 있으면 이 뒤에 패널을 그리로 끌고 간다
      _drive.stop();
      follow(px);
    } else if (flung != null) {
      final offset = rewind ? _surface.offset : 0.0;
      void slide(double at) {
        if (offset > 0) _surface.scrollTo(offset * ((at - px) / (from - px)).clamp(0.0, 1.0));
        follow(at);
      }

      _step = () {
        final at = _drive.value;
        // 세게 놓아도 자리를 지나치지 않는다
        final past = from < px ? at >= px : at <= px;
        slide(past ? px : at);
        if (past) _drive.stop(canceled: false);
      };
      await _drive
          .animateWith(SpringSimulation(_spring, from, px, flung, tolerance: const Tolerance(distance: 0.5, velocity: 20)))
          .orCancel
          .catchError((_) {});
      if (turn == _turn) slide(px);
    } else {
      _step = () => follow(lerpDouble(from, px, Curves.easeOutCubic.transform(_drive.value))!);
      _drive.value = 0;
      await _drive.animateTo(1, duration: const Duration(milliseconds: 220)).orCancel.catchError((_) {});
    }
    if (turn != _turn) return;
    _turn = 0;
    onArrived?.call();
  }
}
