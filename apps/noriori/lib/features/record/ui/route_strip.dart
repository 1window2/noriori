import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/theme/tokens.dart';
import 'hue_fade.dart';
import 'line_mark.dart';

// 경로 띠 (docs/research/v1.1.0-route-display-design.md §2.2). 후보 타일·상세 머리가 쓴다. 장식이라 누름·읽기가 없다.
// - 구간 폭은 자기 km 비례(최소 6dp). 내림 = 3dp 틈, 내리지 않음 = 1dp 금(높이 가운데 절반), 도보 = 틈 + 주황 점.
// - 한 조각 안에서 노선 색이 바뀌면(紀勢本線 가운데 きのくに線) 틈도 금도 없이 색만 넘어간다(hue_fade.dart).
// - 차이 강조(후보 2번부터)는 1번과 같은 구간을 35%로 흐리게만 한다. 밑줄은 긋지 않는다(사용자 지적 2026-12-22: 밑줄이 가독성을 해침).

enum StripCut { alight, through, walk }

final class StripPiece {
  const StripPiece(this.hues, {this.strong = true});

  /// 색 토막(타는 차례, 하나 이상).
  final List<HueBand> hues;

  int get meters => hues.fold(0, (sum, hue) => sum + hue.weight);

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
    final n = pieces.length;
    final widths = shareWidths([for (final p in pieces) p.meters], room, 6);
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, size.width, height), const Radius.circular(3)));
    var x = 0.0;
    final starts = <double>[];
    for (var i = 0; i < n; i++) {
      starts.add(x);
      final piece = pieces[i];
      final box = Rect.fromLTWH(x, 0, widths[i] + (i + 1 < n && cutAt(i) == StripCut.through ? 0.5 : 0), height);
      // 35%는 까닭이 기록에 없다
      final alpha = piece.strong ? 1.0 : 0.35;
      Paint paint(List<HueBand> hues, double alpha) => huePaint(hues, Offset(x, 0), Offset(x + widths[i], 0), alpha: alpha);
      if (hueEdges(piece.hues, tokens) case final edges?) {
        // 테두리와 채움이 겹치므로 한 겹으로 그린 뒤 함께 흐린다
        canvas
          ..saveLayer(box, Paint()..color = Color.fromRGBO(0, 0, 0, alpha))
          ..drawRect(box, paint(edges, 1))
          ..drawRRect(
              RRect.fromRectAndCorners(box.deflate(hueEdge),
                  topLeft: Radius.circular(i == 0 ? 2 : 0),
                  bottomLeft: Radius.circular(i == 0 ? 2 : 0),
                  topRight: Radius.circular(i == n - 1 ? 2 : 0),
                  bottomRight: Radius.circular(i == n - 1 ? 2 : 0)),
              paint(piece.hues, 1))
          ..restore();
      } else {
        canvas.drawRect(box, paint(piece.hues, alpha));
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
