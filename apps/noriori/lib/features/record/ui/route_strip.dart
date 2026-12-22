import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/theme/tokens.dart';
import 'line_mark.dart';

// 경로 띠 (docs/research/v1.1.0-route-display-design.md §2.2). 후보 타일·상세 머리가 쓴다. 장식이라 누름·읽기가 없다.
// - 구간 폭은 자기 km 비례(최소 6dp). 내림 = 3dp 틈, 내리지 않음 = 1dp 금(높이 가운데 절반), 도보 = 틈 + 주황 점.
// - 차이 강조(후보 2번부터)는 1번과 같은 구간을 35%로 흐리게만 한다. 밑줄은 긋지 않는다(사용자 지적 2026-12-22: 밑줄이 가독성을 해침).

enum StripCut { alight, through, walk }

final class StripPiece {
  const StripPiece(this.meters, this.color, {this.strong = true});

  final int meters;
  final Color color;

  /// false면 흐리게(35%).
  final bool strong;
}

class RouteStrip extends StatelessWidget {
  const RouteStrip({super.key, required this.pieces, required this.cuts, required this.height});

  final List<StripPiece> pieces;

  /// 조각 사이 경계(길이 = 조각 수 − 1).
  final List<StripCut> cuts;
  final double height;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: SizedBox(
          height: height,
          child: CustomPaint(painter: _StripPainter(pieces, cuts, height, context.tokens), size: Size.infinite),
        ),
      );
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
    const gap = 3.0;
    StripCut cutAt(int i) => i < cuts.length ? cuts[i] : StripCut.alight;
    final gaps = [for (var i = 0; i + 1 < pieces.length; i++) if (cutAt(i) != StripCut.through) gap].fold(0.0, (s, g) => s + g);
    final room = math.max(0.0, size.width - gaps);
    final total = pieces.fold(0, (s, p) => s + p.meters);
    final n = pieces.length;
    final floor = n * 6.0 > room ? room / n : 6.0;
    var widths = [for (final p in pieces) math.max(floor, total == 0 ? room / n : p.meters * room / total)];
    final over = widths.fold(0.0, (s, w) => s + w) - room;
    if (over > 0.01) {
      final spare = widths.fold(0.0, (s, w) => s + (w - floor));
      widths = [for (final w in widths) spare <= 0 ? floor : w - (w - floor) / spare * over];
    }
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, size.width, height), const Radius.circular(3)));
    var x = 0.0;
    final starts = <double>[];
    for (var i = 0; i < n; i++) {
      starts.add(x);
      final piece = pieces[i];
      canvas.drawRect(Rect.fromLTWH(x, 0, widths[i] + (i + 1 < n && cutAt(i) == StripCut.through ? 0.5 : 0), height),
          // 35%는 까닭이 기록에 없다
          Paint()..color = piece.strong ? piece.color : piece.color.withValues(alpha: 0.35));
      x += widths[i];
      if (i + 1 < n && cutAt(i) != StripCut.through) x += gap;
    }
    // 직통 금: 글자·카드 토큰 가운데 이웃 두 색과의 대비 중 작은 값이 더 큰 쪽 (D2)
    for (var i = 0; i + 1 < n; i++) {
      final at = starts[i] + widths[i];
      switch (cutAt(i)) {
        case StripCut.through:
          final a = pieces[i].color;
          final b = pieces[i + 1].color;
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
