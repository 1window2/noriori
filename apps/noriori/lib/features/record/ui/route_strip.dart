import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/theme/tokens.dart';
import 'hue_fade.dart';
import 'line_mark.dart';

// 경로 띠 (DESIGN §6.1). 후보 타일·상세 머리가 쓴다. 장식이라 누름·읽기가 없다.
// - 구간 폭은 자기 km 비례(최소 6dp). 내림 = 3dp 틈, 내리지 않음 = 1dp 금(높이 가운데 절반), 도보 = 틈 + 주황 점.
// - 출발·도착에서 걷기: 띠 밖에 3dp 틈과 14dp 주황 점 셋. 탄 거리가 아니라 조각의 폭에 들지 않는다.
// - 한 조각 안에서 노선 색이 바뀌면(紀勢本線 가운데 きのくに線) 틈도 금도 없이 색만 넘어간다(hue_fade.dart).
// - 어느 후보든 제 색 그대로다. 1번과 같은 구간도 흐리지 않는다(사용자 결정 2026-12-24).

enum StripCut { alight, through, walk }

final class StripPiece {
  const StripPiece(this.hues);

  /// 색 토막(타는 차례, 하나 이상).
  final List<HueBand> hues;

  int get meters => hues.fold(0, (sum, hue) => sum + hue.weight);
}

class RouteStrip extends StatelessWidget {
  const RouteStrip({super.key, required this.pieces, required this.cuts, required this.height, this.lead = false, this.tail = false});

  final List<StripPiece> pieces;

  /// 조각 사이 경계(길이 = 조각 수 − 1).
  final List<StripCut> cuts;
  final double height;

  /// 출발역에서 걸어가 탔다 / 내린 뒤 도착역까지 걷는다.
  final bool lead;
  final bool tail;

  /// 끝의 점선의 폭.
  static const walkWidth = 14.0;

  /// 조각의 가장 좁은 폭과 조각 사이 틈.
  static const _least = 6.0, _gap = 3.0;

  /// 모든 조각이 가장 좁은 폭으로 드는 띠의 폭. 이보다 좁으면 조각이 뭉개진다.
  static double leastWidth(List<StripPiece> pieces, List<StripCut> cuts, {bool lead = false, bool tail = false}) =>
      pieces.length * _least +
      cuts.where((cut) => cut != StripCut.through).length * _gap +
      [lead, tail].where((walk) => walk).length * (walkWidth + _gap);

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: SizedBox(
          height: height,
          child: Row(
            spacing: _gap,
            children: [
              if (lead) CustomPaint(painter: StripWalkPainter(context.tokens.walkTransfer), size: Size(walkWidth, height)),
              Expanded(child: CustomPaint(painter: _StripPainter(pieces, cuts, height, context.tokens), size: Size.infinite)),
              if (tail) CustomPaint(painter: StripWalkPainter(context.tokens.walkTransfer), size: Size(walkWidth, height)),
            ],
          ),
        ),
      );
}

/// 끝에서 걷는 자리의 점 셋.
class StripWalkPainter extends CustomPainter {
  const StripWalkPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    for (final x in const [2.0, 7.0, 12.0]) {
      canvas.drawCircle(Offset(x, size.height / 2), 1.5, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(StripWalkPainter old) => old.color != color;
}

class _StripPainter extends CustomPainter {
  _StripPainter(this.pieces, this.cuts, this.height, this.tokens);

  final List<StripPiece> pieces;
  final List<StripCut> cuts;
  final double height;
  final AppTokens tokens;

  @override
  void paint(Canvas canvas, Size size) {
    if (pieces.isEmpty || size.width <= 0) return;
    const gap = RouteStrip._gap;
    StripCut cutAt(int i) => i < cuts.length ? cuts[i] : StripCut.alight;
    final gaps = [for (var i = 0; i + 1 < pieces.length; i++) if (cutAt(i) != StripCut.through) gap].fold(0.0, (s, g) => s + g);
    final room = math.max(0.0, size.width - gaps);
    final n = pieces.length;
    final widths = shareWidths([for (final p in pieces) p.meters], room, RouteStrip._least);
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, size.width, height), const Radius.circular(3)));
    var x = 0.0;
    final starts = <double>[];
    for (var i = 0; i < n; i++) {
      starts.add(x);
      final piece = pieces[i];
      final box = Rect.fromLTWH(x, 0, widths[i] + (i + 1 < n && cutAt(i) == StripCut.through ? 0.5 : 0), height);
      Paint paint(List<HueBand> hues) => huePaint(hues, Offset(x, 0), Offset(x + widths[i], 0));
      if (hueEdges(piece.hues, tokens) case final edges?) {
        canvas
          ..drawRect(box, paint(edges))
          ..drawRRect(
              RRect.fromRectAndCorners(box.deflate(hueEdge),
                  topLeft: Radius.circular(i == 0 ? 2 : 0),
                  bottomLeft: Radius.circular(i == 0 ? 2 : 0),
                  topRight: Radius.circular(i == n - 1 ? 2 : 0),
                  bottomRight: Radius.circular(i == n - 1 ? 2 : 0)),
              paint(piece.hues));
      } else {
        canvas.drawRect(box, paint(piece.hues));
      }
      x += widths[i];
      if (i + 1 < n && cutAt(i) != StripCut.through) x += gap;
    }
    // 직통 금: 글자·카드 토큰 가운데 이웃 두 색과의 대비 중 작은 값이 더 큰 쪽 (D2)
    for (var i = 0; i + 1 < n; i++) {
      final at = starts[i] + widths[i];
      switch (cutAt(i)) {
        case StripCut.through:
          final a = pieces[i].hues.last.color;
          final b = pieces[i + 1].hues.first.color;
          double score(Color ink) => math.min(contrastOf(ink, a), contrastOf(ink, b));
          final ink = score(tokens.text) >= score(tokens.paper) ? tokens.text : tokens.paper;
          canvas.drawRect(Rect.fromLTWH(at - 0.5, height / 4, 1, height / 2), Paint()..color = ink);
        case StripCut.walk:
          canvas.drawCircle(Offset(at + gap / 2, height / 2), 1, Paint()..color = tokens.walkTransfer);
        case StripCut.alight:
          break;
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_StripPainter old) => true;
}
