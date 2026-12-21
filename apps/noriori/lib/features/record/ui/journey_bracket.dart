import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../controller/ride_filter.dart' show BracketPart;

/// 목록에서 한 번에 기록 묶음을 잇는 괄호 한 토막 (DESIGN §6.1). 줄 왼쪽 여백(24dp) 안에 겹쳐 그려 줄의 폭을 바꾸지 않는다.
///
/// 첫 줄은 가운데의 가로 6dp에서 아래로, 가운데 줄은 위아래로, 끝 줄은 위에서 가운데 가로 6dp까지 그린다.
/// 세로선은 위아래로 구분선 높이(1dp)의 절반씩 넘겨 줄 사이 구분선 자리를 지나서도 끊기지 않는다.
class JourneyBracket extends StatelessWidget {
  const JourneyBracket({super.key, required this.part});

  final BracketPart part;

  /// 괄호의 왼쪽 끝과 폭. 줄 안에서의 자리다.
  static const left = 6.0;
  static const width = 8.0;

  /// 고르는 동안 체크 상자를 이만큼 오른쪽으로 민다. 괄호 가로 표시 끝과 체크 상자 그림 사이가 보통 때 글자와의 사이(약 10dp)와 같아진다.
  static const pickInset = 8.0;

  @override
  Widget build(BuildContext context) {
    if (part == BracketPart.none) return const SizedBox.shrink();
    return ExcludeSemantics(
      child: IgnorePointer(
        child: CustomPaint(
          size: Size.infinite,
          painter: _BracketPainter(part, context.tokens.textMuted),
        ),
      ),
    );
  }
}

class _BracketPainter extends CustomPainter {
  const _BracketPainter(this.part, this.color);

  final BracketPart part;
  final Color color;

  static const _stroke = 2.0;
  static const _tick = 6.0;

  /// 구분선 높이(1dp)의 절반. 앞뒤 줄의 세로선이 구분선 위에서 만난다.
  static const _overhang = 0.5;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = _stroke
      ..strokeCap = StrokeCap.butt
      ..style = PaintingStyle.stroke;
    const x = _stroke / 2;
    final middle = size.height / 2;
    final top = switch (part) {
      BracketPart.first => middle,
      _ => -_overhang,
    };
    final bottom = switch (part) {
      BracketPart.last => middle,
      _ => size.height + _overhang,
    };
    final path = Path()
      ..moveTo(x, top)
      ..lineTo(x, bottom);
    if (part == BracketPart.first || part == BracketPart.last) {
      path
        ..moveTo(x - _stroke / 2, middle)
        ..lineTo(x + _tick, middle);
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_BracketPainter old) => old.part != part || old.color != color;
}
