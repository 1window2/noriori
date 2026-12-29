import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:noriori_core/noriori_core.dart';

/// 왼쪽 그림 열의 자 (DESIGN §8.1). 글자는 [textX]부터 한 열이다.
abstract final class SelectorRuler {
  static const trunkX = 76.0;
  /// 환승 점끼리의 간격. 역 원 테(반지름 8.5, 굵기 3.5)와 점 테 사이(3.45)가 점 테끼리(3.4)와 같게 띄운다 (DESIGN §8.1)
  static const dotGap = 16.0;
  /// 역 원 중심에서 가장 가까운 환승 점 중심까지.
  /// 점 자리는 모든 줄에서 같아 환승 점이 하나인 줄도 같은 칸에 선다
  static const nodeGap = 20.0;
  /// 캡슐 끝의 반원은 끝 점과 같은 중심이다. 캡슐은 화면 끝에서 [edge] 이상 떨어진다
  static const capsuleRadius = 13.0;
  /// 환승 점의 반지름과 테 굵기. 번호가 있는 것과 없는 것이 같다. 병주 점은 바로 옆을 지나는 분기 어깨에 닿지 않게 더 작다 (사용자 결정 2026-12-01)
  static const dotRadius = 5.5;
  static const laneDotRadius = 4.0;
  static const dotWidth = 1.6;
  /// 점 안의 번호와 글줄 번호의 글자 크기
  static const numberSize = 8.7;
  static const edge = 8.0;
  static const stemX = 92.0;
  static const nodeX = 109.0;
  static const textX = 124.0;
  static const bend = 6.0;
  /// 병주 점이 있는 역의 분기 어깨. 점에 닿지 않게 크게 휜다 (高速神戸·総社, 사용자 확정 2026-12-01)
  static const laneBend = 10.0;
  /// 병주 선의 자리 (DESIGN §8.1). 왼쪽 환승 점과 같은 간격으로 줄기 오른쪽에 선다. 상대가 여럿이어도 하나다.
  /// 일반 분기 줄기(stemX)보다 4 바깥이라 둘이 한 역에서 함께 나와도 나란히 보인다
  static const laneX = trunkX + nodeGap;
  static const openWidth = 7.0;
  static const closedWidth = 4.0;

  /// 접힌 선형 안의 분기·끝 이어짐은 폭을 절반으로 줄여 그린다. 글자 칸을 침범하지 않는다 (DESIGN §8.3).
  /// 줄을 지을 때 정해 그림판에 넘긴다([FoldAware.compact]). 그리는 동안 뒤집는 전역 값을 두지 않는다.
  static double stem(bool compact) => compact ? 84.0 : stemX;
  static double curve(bool compact) => compact ? 4.0 : bend;

  /// 분기 줄의 원. 접힌 선형 안에서 병주 선이 함께 지나는 줄([lane])은 병주 선에서 나온 곡선이 들어가게 조금 더 바깥이다.
  /// 언제나 병주 선 + 곡선이 원의 왼쪽 끝 안이고, 병주 선은 분기 줄기보다 4 바깥이다
  static double node(bool compact, {bool lane = false}) => compact ? (lane ? 97.0 : 93.0) : nodeX;
  static double lane(bool compact) => compact ? 88.0 : laneX;
  static double laneCurve(bool compact) => compact ? 4.0 : laneBend;
  static double laneDot(bool compact) => compact ? 3.0 : laneDotRadius;
}

/// 접힌 선형 안에서 폭을 줄여 그리는 그림판. 접힌 선형 칸으로 옮기는 쪽(FoldPainter)이 값이 맞는지 본다.
abstract interface class FoldAware {
  bool get compact;
}

/// 줄기 한 칸.
final class TrunkPiece {
  const TrunkPiece(this.color, this.width, {this.dashed = false, this.handed = false, this.oneWay, this.scroll});

  final Color color;
  final double width;

  /// 고른 구간 중 처음 타는 곳. 이미 탄 곳은 실선이다.
  final bool dashed;

  /// 그날 다른 노선으로 기록되는 이관 구간의 칸. 현행과 같은 색·굵기의 점선이다 (사용자 결정 2026-11-19)
  final bool handed;

  /// 점선 박자를 목록 전체 위치에 고정하는 데 쓰는 목록 스크롤
  final ScrollController? scroll;

  /// 한 방향으로만 다니는 칸. 참이면 목록 아래로, 거짓이면 위로 간다 (DESIGN §8 한 방향 운행).
  final bool? oneWay;
}

/// 한 방향 칸의 갈매기표. 줄기 위에 바탕색으로 진행 방향을 향해 꺾인 표시를 그린다 (사용자 결정 2026-11-12).
void _chevron(Canvas canvas, TrunkPiece? piece, double y, Color background) {
  final down = piece?.oneWay;
  if (down == null) return;
  const x = SelectorRuler.trunkX;
  final tip = down ? 2.0 : -2.0;
  canvas.drawPath(
    Path()
      ..moveTo(x - 3.5, y - tip)
      ..lineTo(x, y + tip)
      ..lineTo(x + 3.5, y - tip),
    Paint()
      ..color = background
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round,
  );
}

/// 줄기 한 칸을 그린다 (점선·이관 점선 포함). 접힌 선형 줄 아래로 지나가는 본선 줄기도 이것으로 긋는다
void paintTrunk(Canvas canvas, TrunkPiece? piece, double from, double to) {
  if (piece == null) return;
  final paint = Paint()
    ..color = piece.color
    ..strokeWidth = piece.width;
  const x = SelectorRuler.trunkX;
  if (!piece.dashed && !piece.handed) {
    canvas.drawLine(Offset(x, from), Offset(x, to), paint);
    return;
  }
  // 선택 구간 10–5, 이관 구간 12–5. 박자는 목록 전체 위치에 고정한다: 줄마다 따로 그려도 노드·줄 경계와 상관없이
  // 괄호 구간 전체에서 같은 박자로 이어진다 (2026-11-19 사용자 지적, 軽井沢). 줄의 목록 안 위치 = 그림판 이동량 + 스크롤 위치다
  final on = piece.dashed ? 10.0 : 12.0;
  const off = 5.0;
  final period = on + off;
  if (to <= from) return;
  final base = canvas.getTransform()[13] + (piece.scroll?.hasClients == true ? piece.scroll!.offset : 0);
  var start = from - ((base + from) % period);
  for (; start < to; start += period) {
    final a = math.max(start, from), b = math.min(start + on, to);
    if (b > a) canvas.drawLine(Offset(x, a), Offset(x, b), paint);
  }
}

/// 노드에서 멀어질수록 옅어지는 선 (사용자 결정 2026-11-19, 환승 다리·끝 이어짐의 점선을 대신함). [a1]에서 [a2]로 투명도가 바뀐다
void _fadeLine(Canvas canvas, Offset from, Offset to, Color color, double width, {double a1 = 1, double a2 = 0}) {
  if ((to - from).distance < 0.5) return;
  canvas.drawLine(
    from,
    to,
    Paint()
      ..strokeWidth = width
      // 선 방향 그대로 투명도가 바뀐다(세로선도 위아래로 옅어진다)
      ..shader = ui.Gradient.linear(from, to, [color.withValues(alpha: color.a * a1), color.withValues(alpha: color.a * a2)]),
  );
}

/// 괄호 한 토막 (사용자 결정 2026-11-19). 괄호 맨 위 줄이면 [start], 맨 아래 줄이면 [end]다
final class BracketPiece {
  const BracketPiece({required this.color, this.start = false, this.end = false});

  final Color color;
  final bool start;
  final bool end;
}

/// 괄호 세로선 자리. 환승 점이 셋인 캡슐의 ①과 ② 사이 한가운데다
const double bracketX = SelectorRuler.trunkX - SelectorRuler.nodeGap - SelectorRuler.dotGap * 1.5;

/// 괄호를 그린다. [nodeY]가 있으면 그 줄의 역 노드 높이에 갈고리가 걸린다. 환승 캡슐이 괄호 자리까지 넓으면([pillLeft]) 갈고리는 캡슐 바로 아래·위에 걸리고,
/// 괄호가 그 역을 지나기만 하면 캡슐 가까이에서 옅어졌다가 다시 진해진다. 한 역이 두 괄호의 끝과 시작이면 갈고리를 3씩 비킨다
/// [nodeReach]는 노드 중심에서 테두리 바깥까지의 거리다. 갈고리는 노드 크기와 상관없이 테두리 3 앞에서 멈춘다(작은 폐역 노드에서 떠 보였다, 실화면 2026-11-19)
void paintBrackets(Canvas canvas, Size size, List<BracketPiece> pieces, {double? nodeY, double? pillLeft, double nodeReach = 11, double bx = bracketX}) {
  if (pieces.isEmpty) return;
  final wide = pillLeft != null && pillLeft < bx + 4;
  final reach = SelectorRuler.trunkX - nodeReach - 3;
  final hookEnd = pillLeft == null ? reach : (wide ? SelectorRuler.trunkX - 12 : math.min(reach, pillLeft - 5));
  final shared = pieces.length > 1;
  for (final piece in pieces) {
    final paint = Paint()
      ..color = piece.color
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final y = nodeY;
    if (y == null) {
      canvas.drawLine(Offset(bx, 0), Offset(bx, size.height), paint);
      continue;
    }
    if (piece.start && !piece.end) {
      final hy = wide ? y + 18 : y + (shared ? 3 : 0);
      canvas.drawPath(
        Path()
          ..moveTo(hookEnd, hy)
          ..lineTo(bx + 5, hy)
          ..quadraticBezierTo(bx, hy, bx, hy + 5)
          ..lineTo(bx, size.height),
        paint,
      );
    } else if (piece.end && !piece.start) {
      final hy = wide ? y - 18 : y - (shared ? 3 : 0);
      canvas.drawPath(
        Path()
          ..moveTo(bx, 0)
          ..lineTo(bx, hy - 5)
          ..quadraticBezierTo(bx, hy, bx + 5, hy)
          ..lineTo(hookEnd, hy),
        paint,
      );
    } else if (wide) {
      const f = 26.0;
      final lo = y - 14, hi = y + 14;
      if (lo - f > 0) canvas.drawLine(Offset(bx, 0), Offset(bx, lo - f), paint);
      _fadeLine(canvas, Offset(bx, math.max(0, lo - f)), Offset(bx, lo), piece.color, 2);
      _fadeLine(canvas, Offset(bx, math.min(size.height, hi + f)), Offset(bx, hi), piece.color, 2);
      if (hi + f < size.height) canvas.drawLine(Offset(bx, hi + f), Offset(bx, size.height), paint);
    } else {
      canvas.drawLine(Offset(bx, 0), Offset(bx, size.height), paint);
    }
  }
}

/// 역 줄이 아닌 줄에 괄호를 겹쳐 그린다. [nodeY]는 열람 전용 역 줄처럼 노드가 있는 줄의 노드 높이다
class BracketOverlay extends CustomPainter {
  const BracketOverlay(this.pieces, {this.nodeY});

  final List<BracketPiece> pieces;
  final double? nodeY;

  // 열람 전용 역 줄의 노드는 반지름 4.5의 찬 원이다
  @override
  void paint(Canvas canvas, Size size) => paintBrackets(canvas, size, pieces, nodeY: nodeY, nodeReach: 4.5);

  @override
  bool shouldRepaint(BracketOverlay old) => true;
}

Paint _stroke(Color color, [double width = 2]) => Paint()
  ..color = color
  ..style = PaintingStyle.stroke
  ..strokeWidth = width;

/// 병주 선의 색.
final class LaneStyle {
  const LaneStyle({required this.color, required this.gone, required this.background});

  final Color color;
  final Color gone;
  final Color background;
}

/// 병주 선의 점. 상대가 서는 역과 상대의 기점·종점에 찍는다. 현행 상대가 그 자리를 지나거나 서면 끝난 상대의 흐린 점은 찍지 않는다
/// (神戸高速線 新開地: 阪急이 끝나는 자리를 山陽 ~2010의 흐린 점이 덮었다, 2026-11-30)
List<LaneMark> laneDots(List<LaneMark> lanes) => [
      for (final mark in lanes)
        if (mark.role != LaneRole.pass && !(mark.gone && lanes.any((other) => !other.gone))) mark,
    ];

/// 줄을 지나는 병주 선. 상대의 기점·종점에서는 역 노드에서 점까지 짧게 이어지고 점에서 꺾인다 (사용자 결정 2026-12-01).
/// 접힌 선형 안의 줄([compact])은 그 선형의 폭에 맞춘 자리에 긋는다.
void paintLanes(Canvas canvas, Size size, List<LaneMark> lanes, LaneStyle? style, double centerY, {bool compact = false}) {
  if (style == null || lanes.isEmpty) return;
  final y = centerY;
  final lx = SelectorRuler.lane(compact);
  // 병주 선은 겹치는 칸에서 하나라 같은 자리에 여러 상대가 지날 수 있다. 흐린(끝난) 상대를 먼저 그려 현행 선이 위에 오게 한다
  final ordered = [...lanes.where((mark) => mark.gone), ...lanes.where((mark) => !mark.gone)];
  for (final mark in ordered) {
    final paint = _stroke(mark.gone ? style.gone : style.color, 2.5);
    final (from, to) = switch (mark.role) {
      LaneRole.pass || LaneRole.stop => (mark.up ? 0.0 : y, mark.down ? size.height : y),
      LaneRole.startNode => (y, size.height),
      LaneRole.endNode => (0.0, y),
    };
    canvas.drawLine(Offset(lx, from), Offset(lx, to), paint);
    if (mark.role == LaneRole.startNode || mark.role == LaneRole.endNode) {
      canvas.drawLine(Offset(SelectorRuler.trunkX, y), Offset(lx, y), paint);
    }
  }
  for (final mark in laneDots(lanes)) {
    _dot(canvas, Offset(lx, y), SelectorRuler.laneDot(compact), mark.gone ? style.gone : style.color, style.background);
  }
}

void _dot(Canvas canvas, Offset at, double radius, Color color, Color background) {
  canvas.drawCircle(at, radius, Paint()..color = background);
  canvas.drawCircle(at, radius, _stroke(color, SelectorRuler.dotWidth));
}

/// 환승 점 하나.
final class TransferDot {
  const TransferDot({required this.flow, required this.color, this.number});

  final TransferFlow flow;
  final Color color;
  final int? number;
}

// 줄 그림은 다시 그릴지 따지지 않고 늘 다시 그린다. 그릴 값이 많아 하나라도 빠뜨리면 날짜를 바꿔도 옛 그림이 남고,
// 목록은 보이는 줄만 만들므로 다시 그리는 값도 작다

/// 역 줄의 그림. 줄기, 분기 어깨, 환승 캡슐, 역 원.
class StopPainter extends CustomPainter implements FoldAware {
  const StopPainter({
    required this.centerY,
    required this.above,
    required this.below,
    required this.ring,
    required this.fill,
    required this.background,
    required this.radius,
    required this.ringWidth,
    required this.selected,
    required this.selectColor,
    required this.dots,
    required this.capsule,
    this.laneCapsule = false,
    this.stemUp,
    this.stemDown,
    this.lanes = const [],
    this.laneStyle,
    this.endUp,
    this.endDown,
    this.brackets = const [],
    this.compact = false,
  });

  @override
  final bool compact;
  final List<LaneMark> lanes;
  final LaneStyle? laneStyle;

  /// 이 역 줄을 지나거나 여기서 걸리는 괄호 (사용자 결정 2026-11-19)
  final List<BracketPiece> brackets;

  /// 줄기가 다른 노선으로 이어지는 쪽의 색. 역 노드에서 줄 끝까지 실선이고, 바깥 끝 이어짐 줄에서 옅어진다
  final Color? endUp;
  final Color? endDown;
  final double centerY;
  final TrunkPiece? above;
  final TrunkPiece? below;
  final Color ring;
  final Color fill;
  final Color background;
  final double radius;
  final double ringWidth;
  final bool selected;
  final Color selectColor;
  final List<TransferDot> dots;
  final Color? capsule;

  /// 병주 상대가 서는 역의 캡슐을 병주 점까지 오른쪽으로 늘린다. 병주도 환승이다 (사용자 결정 2026-12-01).
  /// 폐역은 환승처럼 캡슐 없이 점만 찍는다
  final bool laneCapsule;
  final Color? stemUp;
  final Color? stemDown;

  @override
  void paint(Canvas canvas, Size size) {
    const x = SelectorRuler.trunkX;
    final y = centerY;
    paintTrunk(canvas, above, 0, y);
    paintTrunk(canvas, below, y, size.height);
    _chevron(canvas, below, (y + size.height) / 2 + 4, background);
    final eu = endUp;
    if (eu != null && above == null) canvas.drawLine(const Offset(x, 0), Offset(x, y), _stroke(eu, 2.5));
    final ed = endDown;
    if (ed != null && below == null) canvas.drawLine(Offset(x, y), Offset(x, size.height), _stroke(ed, 2.5));
    final box = capsuleAt(y);
    if (box != null) {
      const round = Radius.circular(SelectorRuler.capsuleRadius);
      canvas.drawRRect(RRect.fromRectAndRadius(box, round), _stroke(_capsuleColor!, 1.5));
    }
    final sx = SelectorRuler.stem(compact);
    // 끝 역 너머로 줄기가 이어지면(폐지 구간·열람 전용 줄) 끝 이어짐은 분기처럼 어깨로 비켜 나간다
    final up = stemUp ?? (above != null ? eu : null);
    final r = laneStyle != null && laneDots(lanes).isNotEmpty ? SelectorRuler.laneCurve(compact) : SelectorRuler.curve(compact);
    void shoulder(Color color, double sign) => canvas.drawPath(
          Path()
            ..moveTo(x, y)
            ..lineTo(sx - r, y)
            ..arcToPoint(Offset(sx, y + sign * r), radius: Radius.circular(r), clockwise: sign > 0)
            ..lineTo(sx, sign > 0 ? size.height : 0),
          _stroke(color, 2.5),
        );
    if (up != null) shoulder(up, -1);
    final down = stemDown ?? (below != null ? ed : null);
    if (down != null) shoulder(down, 1);
    paintLanes(canvas, size, lanes, laneStyle, y, compact: compact);
    final n = dots.length;
    if (n > 0) {
      final gap = _dotGap;
      double cxOf(int index) => x - SelectorRuler.nodeGap - gap * (n - 1 - index);
      for (final (index, dot) in dots.indexed) {
        final cx = cxOf(index);
        final goesUp = dot.flow == TransferFlow.through || dot.flow == TransferFlow.up;
        final goesDown = dot.flow == TransferFlow.through || dot.flow == TransferFlow.down;
        // 환승 다리는 자기 줄 안에서만 그린다. 줄이 낮으면(환승 모음 한 줄·없음) 위 줄의 아래 다리와 이 줄의 위 다리가 겹쳤다.
        // 길이를 줄 끝까지 남은 높이(끝 2px 비움)로 줄이고, 실선·흐린 점의 비율은 그대로 둔다 (2026-11-19 사용자 지적)
        void leg(double sign) {
          final room = (sign > 0 ? size.height - y : y) - 2;
          final l = math.min(28.0, math.max(0.0, room));
          if (l <= 0) return;
          // 점선 대신 점에서 멀어질수록 옅어진다 (사용자 결정 2026-11-19)
          _fadeLine(canvas, Offset(cx, y), Offset(cx, y + sign * l), dot.color, 2);
        }

        if (goesUp) leg(-1);
        if (goesDown) leg(1);
      }
      for (final (index, dot) in dots.indexed) {
        final at = Offset(cxOf(index), y);
        // 간격이 줄면 원도 줄여 이웃 원과 겹치지 않게 한다
        final rd = math.min(SelectorRuler.dotRadius, n > 1 ? gap / 2 - 1 : SelectorRuler.dotRadius);
        _dot(canvas, at, rd, dot.color, background);
        if (dot.number != null) _number(canvas, '${dot.number}', at, dot.color, SelectorRuler.numberSize * rd / SelectorRuler.dotRadius);
      }
    }
    canvas.drawCircle(Offset(x, y), radius, Paint()..color = fill);
    canvas.drawCircle(Offset(x, y), radius, _stroke(ring, ringWidth));
    if (selected) canvas.drawCircle(Offset(x, y), 13, _stroke(selectColor));
    paintBrackets(canvas, size, brackets, nodeY: y, pillLeft: box?.left, nodeReach: math.max(radius + ringWidth / 2, selected ? 14.0 : 0.0));
  }

  /// 왼쪽 점끼리의 간격. 점이 많으면 줄여 캡슐이 화면 끝에 닿지 않게 한다
  double get _dotGap {
    const room = SelectorRuler.trunkX - SelectorRuler.nodeGap - SelectorRuler.capsuleRadius - SelectorRuler.edge;
    return dots.length > 1 ? math.min(SelectorRuler.dotGap, room / (dots.length - 1)) : 0.0;
  }

  List<LaneMark> get _laneStops => laneCapsule && laneStyle != null ? laneDots(lanes) : const [];

  /// 캡슐 자리. 왼쪽은 가장 먼 환승 점, 오른쪽은 병주 점까지 감싸고 없는 쪽은 역 원만 감싼다
  Rect? capsuleAt(double y) {
    final stops = _laneStops;
    if (dots.isEmpty && stops.isEmpty) return null;
    const x = SelectorRuler.trunkX, cr = SelectorRuler.capsuleRadius;
    final left = dots.isEmpty ? x : x - SelectorRuler.nodeGap - _dotGap * (dots.length - 1);
    final right = stops.isEmpty ? x : SelectorRuler.lane(compact);
    return Rect.fromLTRB(left - cr, y - cr, right + cr, y + cr);
  }

  /// 어느 쪽이든 현행 환승이 하나라도 있으면 현행 색이다
  Color? get _capsuleColor {
    final stops = _laneStops;
    if (stops.any((mark) => !mark.gone)) return laneStyle!.color;
    if (dots.isNotEmpty) return capsule ?? dots.first.color;
    return laneStyle!.gone;
  }

  void _number(Canvas canvas, String label, Offset at, Color color, double size) {
    final painter = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(fontSize: size, fontWeight: FontWeight.w700, color: color),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, at - Offset(painter.width / 2, painter.height / 2));
    painter.dispose();
  }

  @override
  bool shouldRepaint(StopPainter old) => true;
}

/// 분기 줄의 그림. 어깨에서 내려온 곡선이 작은 원으로 끝난다.
class BranchPainter extends CustomPainter implements FoldAware {
  const BranchPainter({
    required this.trunk,
    required this.color,
    required this.stem,
    required this.through,
    required this.background,
    required this.up,
    required this.stacked,
    required this.centerY,
    this.fromTrunk = false,
    this.parallel = false,
    this.stemPast,
    this.endThrough,
    this.lanes = const [],
    this.laneStyle,
    this.goneColor,
    this.compact = false,
  });

  @override
  final bool compact;

  /// 폐선 색. 이 색의 선을 먼저 그린다
  final Color? goneColor;

  /// 끝 너머의 끝 이어짐으로 가는 줄기의 색. 이 줄을 곧게 지나간다 (분기만 오른쪽으로 꺾음)
  final Color? endThrough;

  /// 병주 상대가 들고 나는 줄이다. 곡선이 병주 선에서 나온다.
  final bool parallel;

  /// 병주 줄 바깥의 분기로 가는 줄기가 이 줄을 지나가면 그 색이다.
  final Color? stemPast;
  final List<LaneMark> lanes;
  final LaneStyle? laneStyle;

  /// 역이 아니라 줄기에서 바로 갈라진다.
  final bool fromTrunk;
  final TrunkPiece? trunk;

  /// 이 분기의 곡선과 원.
  final Color color;

  /// 역에서 이 줄까지 오는 줄기. 바깥 줄이 현행이면 이 줄이 폐선이어도 현행색이다.
  final Color stem;

  /// 이 줄을 지나 바깥 줄로 가는 줄기.
  final Color through;
  final Color background;
  final bool up;
  final bool stacked;
  final double centerY;

  @override
  void paint(Canvas canvas, Size size) {
    paintTrunk(canvas, trunk, 0, size.height);
    final dots = endThrough;
    if (dots != null) {
      // 줄기가 이 줄을 지나가면 끝 이어짐 선은 분기 줄기 칸으로 비켜 선다 (EndPainter와 같음)
      final x = trunk == null ? SelectorRuler.trunkX : SelectorRuler.stem(compact);
      // 끝 이어짐 줄은 점선이 아니라 노드에서 이어지는 실선이고 끝 줄에서만 옅어진다. 지나가는 줄도 같은 굵기의 실선이다
      // (사용자 결정 2026-11-19, 森의 渡島海岸鉄道 줄에서 점선이 남아 있었다 2026-11-20)
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), _stroke(dots, 2.5));
    }
    final sx = SelectorRuler.stem(compact);
    final r = SelectorRuler.curve(compact);
    final q = SelectorRuler.node(compact, lane: parallel || (laneStyle != null && lanes.isNotEmpty));
    final y = centerY;
    // 흐린(끝난) 상대의 갈래는 현행 병주 선보다 먼저 그려 덮지 않는다 (高速神戸 山陽 ~2010이 阪神 선을 덮었다, 2026-11-30)
    if (!parallel || color != goneColor) paintLanes(canvas, size, lanes, laneStyle, y, compact: compact);
    if (parallel) {
      final lx = SelectorRuler.lane(compact);
      final past = stemPast;
      if (past != null) canvas.drawLine(Offset(sx, 0), Offset(sx, size.height), _stroke(past, 2.5));
      // 바깥 줄로 가는 다른 병주 상대는 같은 병주 선을 그대로 지나간다(병주 선은 겹치는 칸에서 하나다, 사용자 결정 2026-11-20)
      void throughLine() {
        if (stacked) canvas.drawLine(Offset(lx, 0), Offset(lx, size.height), _stroke(through, 2.5));
      }

      if (color != goneColor) throughLine();
      final path = up
          ? (Path()
            ..moveTo(q - 5, y)
            ..lineTo(lx + r, y)
            ..arcToPoint(Offset(lx, y + r), radius: Radius.circular(r), clockwise: false)
            ..lineTo(lx, size.height))
          : (Path()
            ..moveTo(lx, 0)
            ..lineTo(lx, y - r)
            ..arcToPoint(Offset(lx + r, y), radius: Radius.circular(r), clockwise: false)
            ..lineTo(q - 5, y));
      canvas.drawPath(path, _stroke(color, 2.5));
      if (color == goneColor) {
        throughLine();
        paintLanes(canvas, size, lanes, laneStyle, y, compact: compact);
      }
      canvas.drawCircle(Offset(q, y), 5, Paint()..color = background);
      canvas.drawCircle(Offset(q, y), 5, _stroke(color, 1.5));
      return;
    }
    // 폐선 색 선을 먼저, 현행 색 선을 나중에 그린다. 폐선 분기가 현행 줄기·곡선을 덮지 않는다 (사용자 결정 2026-11-23).
    // 색이 같으면 줄기를 먼저 그리고 곡선이 그 위로 지나간다
    final near = up ? size.height : 0.0;
    final far = up ? 0.0 : size.height;
    final bend = up ? y + r : y - r;
    final strokes = <(Color, void Function())>[
      if (!fromTrunk && stacked) (through, () => canvas.drawLine(Offset(sx, bend), Offset(sx, far), _stroke(through, 2.5))),
      if (!fromTrunk) (stem, () => canvas.drawLine(Offset(sx, near), Offset(sx, bend), _stroke(stem, 2.5))),
    ];
    final path = Path();
    if (fromTrunk) {
      const x = SelectorRuler.trunkX;
      path
        ..moveTo(x, y - r - 6)
        ..lineTo(x, y - r)
        ..arcToPoint(Offset(x + r, y), radius: Radius.circular(r), clockwise: false)
        ..lineTo(q - 5, y);
    } else if (up) {
      path
        ..moveTo(sx, y + r)
        ..arcToPoint(Offset(sx + r, y), radius: Radius.circular(r))
        ..lineTo(q - 5, y);
    } else {
      path
        ..moveTo(sx, y - r)
        ..arcToPoint(Offset(sx + r, y), radius: Radius.circular(r), clockwise: false)
        ..lineTo(q - 5, y);
    }
    strokes.add((color, () => canvas.drawPath(path, _stroke(color, 2.5))));
    bool gone(Color c) => c == goneColor;
    for (final (c, draw) in strokes) {
      if (gone(c)) draw();
    }
    for (final (c, draw) in strokes) {
      if (!gone(c)) draw();
    }
    canvas.drawCircle(Offset(q, y), 5, Paint()..color = background);
    canvas.drawCircle(Offset(q, y), 5, _stroke(color, 1.5));
  }

  @override
  bool shouldRepaint(BranchPainter old) => true;
}

/// 줄기 끝에서 다른 노선으로 이어지는 선. 역에서 멀어질수록 옅어지고, 같은 끝의 노선이 여럿이면 줄마다 이어 맨 바깥 줄에서 다 옅어진다 (사용자 결정 2026-11-19)
class EndPainter extends CustomPainter implements FoldAware {
  const EndPainter({
    required this.color,
    required this.up,
    this.parallel = false,
    this.trunkThrough = false,
    this.trunkColor,
    this.stackAt = 0,
    this.stackOf = 1,
    this.lanes = const [],
    this.laneStyle,
    this.trunk,
    this.compact = false,
    this.background,
  });

  @override
  final bool compact;
  final Color color;
  final bool up;

  /// 접힌 선형 안의 끝 이어짐([compact])이 끝에 다는 작은 고리의 속 색. 없으면 고리 속을 칠하지 않는다
  final Color? background;

  /// 끝 역 너머로 이어지는 줄기 한 칸. 있으면 줄기를 곧게 긋고 끝 이어짐 선은 분기 줄의 칸으로 비켜 선다
  final TrunkPiece? trunk;

  /// 같은 끝에 노선이 여럿이면 모든 줄에 선을 줄 끝까지 이어 긋는다. [stackAt] 0이 역에 가장 가까운 줄이다 (A안)
  final int stackAt;
  final int stackOf;

  /// 끝 너머에서 들고 나는 병주 상대다. 병주 선을 곧게 내어 옅어지게 그린다(B′, 끝 줄 3안).
  final bool parallel;

  /// 바깥의 다른 끝 이어짐으로 가는 줄기가 이 줄을 지나간다.
  final bool trunkThrough;
  final Color? trunkColor;
  final List<LaneMark> lanes;
  final LaneStyle? laneStyle;

  @override
  void paint(Canvas canvas, Size size) {
    paintTrunk(canvas, trunk, 0, size.height);
    final x = trunk == null ? SelectorRuler.trunkX : SelectorRuler.stem(compact);
    final y = size.height / 2;
    paintLanes(canvas, size, lanes, laneStyle, y, compact: compact);
    Offset at(double d) => Offset(x, up ? size.height - d : d);
    if (parallel) {
      // 끝 너머로 이어지는 병주 상대(오사카 순환선 신이마미야 → 간사이 본선 텐노지)는 끝 이어짐이다. 이어지는 것은 그 병주 노선뿐이라
      // 병주 선만 곧게 내어 옅어지게 그리고, 이 계통의 줄기는 끝 역에서 끝난다. 줄기까지 내리면 두 노선이 따로 직통하는 것처럼 보였다
      // (사용자 지적 2026-11-21: 병주 선만 꺾여 길이가 달랐던 것 → 줄기도 내렸던 것 → 줄기는 내리지 않음). 바깥의 다른 끝 이어짐으로 가는 줄기는 그대로 긋는다
      final lx = SelectorRuler.lane(compact);
      final len = math.min(size.height, 40.0);
      Offset lat(double d) => Offset(lx, up ? size.height - d : d);
      if (trunkThrough) {
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), _stroke(trunkColor ?? color, 2.5));
      } else if (stackOf > 1) {
        _fadeLine(canvas, at(0), at(size.height), color, 2.5, a1: 1 - stackAt / stackOf, a2: 1 - (stackAt + 1) / stackOf);
      }
      _fadeLine(canvas, lat(0), lat(stackOf > 1 ? size.height : len), color, 2.5,
          a1: stackOf > 1 ? 1 - stackAt / stackOf : 1, a2: stackOf > 1 ? 1 - (stackAt + 1) / stackOf : 0);
      return;
    }
    if (stackOf > 1) {
      final a1 = 1 - stackAt / stackOf, a2 = 1 - (stackAt + 1) / stackOf;
      _fadeLine(canvas, at(0), at(size.height), color, 2.5, a1: a1, a2: a2);
      return;
    }
    if (compact) {
      // 접힌 선형 안의 끝 이어짐은 곧게 옅어지는 선만 두면 이어지는 글줄이 선형 칸에서 떠 보였다(r_utsube_line 諏訪–赤堀).
      // 분기 줄([BranchPainter])과 같이 줄기에서 글줄 쪽으로 꺾어 작은 고리로 끝맺는다 (10-2회차 A5)
      final r = SelectorRuler.curve(compact);
      final q = SelectorRuler.node(compact, lane: laneStyle != null && lanes.isNotEmpty);
      final mid = size.height / 2;
      final path = up
          ? (Path()
            ..moveTo(x, size.height)
            ..lineTo(x, mid + r)
            ..arcToPoint(Offset(x + r, mid), radius: Radius.circular(r))
            ..lineTo(q - endRing, mid))
          : (Path()
            ..moveTo(x, 0)
            ..lineTo(x, mid - r)
            ..arcToPoint(Offset(x + r, mid), radius: Radius.circular(r), clockwise: false)
            ..lineTo(q - endRing, mid));
      canvas.drawPath(path, _stroke(color, 2.5));
      final fill = background;
      if (fill != null) canvas.drawCircle(Offset(q, mid), endRing, Paint()..color = fill);
      canvas.drawCircle(Offset(q, mid), endRing, _stroke(color, 1.5));
      return;
    }
    // 역 줄 안의 실선(2.5)과 같은 굵기로 이어 옅어진다 (2026-11-19 사용자 지적)
    _fadeLine(canvas, at(0), at(math.min(size.height, 40.0)), color, 2.5);
  }

  /// 접힌 선형 안의 끝 이어짐이 끝에 다는 고리의 반지름. 분기 줄의 고리와 같다
  static const endRing = 5.0;

  @override
  bool shouldRepaint(EndPainter old) => true;
}

/// 열람 전용 역과 안내 상자의 그림.
class PlainPainter extends CustomPainter implements FoldAware {
  const PlainPainter({
    required this.above,
    required this.below,
    this.node,
    this.lanes = const [],
    this.laneStyle,
    this.compact = false,
  });

  @override
  final bool compact;

  /// 열람 전용 역 줄의 원 높이. 그 줄에 걸리는 괄호 갈고리도 이 값을 쓴다.
  static const nodeY = 18.0;

  final List<LaneMark> lanes;
  final LaneStyle? laneStyle;

  final TrunkPiece? above;
  final TrunkPiece? below;
  final Color? node;

  @override
  void paint(Canvas canvas, Size size) {
    paintTrunk(canvas, above, 0, nodeY);
    paintTrunk(canvas, below, nodeY, size.height);
    paintLanes(canvas, size, lanes, laneStyle, nodeY, compact: compact);
    final color = node;
    if (color != null) {
      canvas.drawCircle(const Offset(SelectorRuler.trunkX, nodeY), 4.5,
          Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(PlainPainter old) => true;
}
