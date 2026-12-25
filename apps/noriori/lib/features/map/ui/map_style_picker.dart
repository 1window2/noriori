import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/session_providers.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../app/widgets/tap_semantics.dart';
import '../../../i18n/strings.g.dart';

/// 지도 스타일 고르기 시트를 연다. 고르면 바로 닫는다 (DESIGN §7.2)
Future<void> showMapStylePicker(BuildContext context, WidgetRef ref) => showModalBottomSheet<void>(
  context: context,
  backgroundColor: context.tokens.paper,
  barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
  builder: (sheet) => MapStylePicker(
    selected: ref.read(mapStyleChoiceProvider),
    onSelected: (choice) {
      Navigator.pop(sheet);
      ref.read(mapStyleChoiceProvider.notifier).set(choice);
    },
  ),
);

/// 플레인·일반·지형 세 가지 중 하나를 고르는 시트 내용. 칸은 위아래로 쌓아 좁은 폭과 큰 글자에서도 줄이 넘치지 않는다.
/// 고른 칸은 먹색(글자색) 테두리와 체크로 표시한다. 파랑은 탄 구간과 기록 동작에만 쓴다 (DESIGN §7.1)
class MapStylePicker extends StatelessWidget {
  const MapStylePicker({super.key, required this.selected, required this.onSelected});

  final MapStyleChoice selected;
  final ValueChanged<MapStyleChoice> onSelected;

  @override
  Widget build(BuildContext context) {
    final t = context.t.map;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            Semantics(header: true, child: Text(t.mapStyle, style: Theme.of(context).textTheme.titleMedium)),
            for (final choice in MapStyleChoice.values)
              _Option(
                choice: choice,
                title: switch (choice) {
                  MapStyleChoice.plain => t.mapStylePlain,
                  MapStyleChoice.standard => t.mapStyleStandard,
                  MapStyleChoice.terrain => t.mapStyleTerrain,
                },
                description: switch (choice) {
                  MapStyleChoice.plain => t.mapStylePlainDesc,
                  MapStyleChoice.standard => t.mapStyleStandardDesc,
                  MapStyleChoice.terrain => t.mapStyleTerrainDesc,
                },
                selected: choice == selected,
                onTap: () => onSelected(choice),
              ),
          ],
        ),
      ),
    );
  }
}

class _Option extends StatelessWidget {
  const _Option({required this.choice, required this.title, required this.description, required this.selected, required this.onTap});

  final MapStyleChoice choice;
  final String title;
  final String description;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: BorderSide(color: selected ? tokens.text : tokens.hairline, width: selected ? 1.6 : 1),
    );
    return TapSemantics(
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: '$title, $description',
      onTap: onTap,
      child: Material(
        color: tokens.paper,
        shape: shape,
        child: InkWell(
          customBorder: shape,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
              child: Row(
                spacing: 12,
                children: [
                  _Swatch(choice: choice),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      spacing: 2,
                      children: [
                        Text(
                          title,
                          style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700, color: tokens.text),
                        ),
                        Text(description, style: text.bodySmall?.copyWith(color: tokens.textMuted)),
                      ],
                    ),
                  ),
                  Icon(selected ? Icons.check_circle : Icons.radio_button_unchecked, size: 22, color: selected ? tokens.text : tokens.hairline),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 작은 지도 견본. 지도와 같은 토큰으로 그린다: 플레인은 땅과 도도부현 경계, 일반은 거기에 길과 건물을 더한다.
/// 지형은 작은 칸에서 일반과 바로 갈리게 길 없이 음영 진 능선 둘과 강줄기 하나만 그린다
class _Swatch extends StatelessWidget {
  const _Swatch({required this.choice});

  final MapStyleChoice choice;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(9),
    child: SizedBox.square(
      dimension: 40,
      child: CustomPaint(painter: _SwatchPainter(context.tokens, choice)),
    ),
  );
}

class _SwatchPainter extends CustomPainter {
  const _SwatchPainter(this.tokens, this.choice);

  final AppTokens tokens;
  final MapStyleChoice choice;

  /// 능선 하나. 왼쪽 위에서 볕이 들어 오른쪽 비탈이 그늘이다
  void _ridge(Canvas canvas, Offset peak, double left, double right, double foot) {
    final low = Offset(peak.dx + (right - left) * 0.06, foot);
    canvas
      ..drawPath(
        Path()
          ..moveTo(left, foot)
          ..lineTo(peak.dx, peak.dy)
          ..lineTo(low.dx, low.dy)
          ..close(),
        Paint()..color = Color.lerp(tokens.mapWood, tokens.mapReliefAccent, 0.3)!,
      )
      ..drawPath(
        Path()
          ..moveTo(peak.dx, peak.dy)
          ..lineTo(right, foot)
          ..lineTo(low.dx, low.dy)
          ..close(),
        Paint()..color = Color.lerp(tokens.mapWood, tokens.mapReliefShadow, 0.75)!,
      );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    canvas.drawRect(Offset.zero & size, Paint()..color = tokens.land);
    // 오른쪽 아래 바다
    canvas.drawPath(
      Path()
        ..moveTo(w, h * 0.55)
        ..quadraticBezierTo(w * 0.7, h * 0.7, w * 0.62, h)
        ..lineTo(w, h)
        ..close(),
      Paint()..color = choice == MapStyleChoice.terrain ? tokens.mapTerrainWater : tokens.water,
    );
    if (choice == MapStyleChoice.terrain) {
      _ridge(canvas, Offset(w * 0.62, h * 0.12), w * 0.28, w * 1.0, h * 0.56);
      _ridge(canvas, Offset(w * 0.34, h * 0.28), 0, w * 0.74, h * 0.68);
      canvas.drawPath(
        Path()
          ..moveTo(w * 0.5, h * 0.62)
          ..cubicTo(w * 0.36, h * 0.74, w * 0.66, h * 0.76, w * 0.7, h * 0.86),
        Paint()
          ..color = tokens.mapWaterway
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round
          ..style = PaintingStyle.stroke,
      );
    }
    if (choice == MapStyleChoice.standard) {
      final building = Paint()..color = tokens.mapBuilding;
      for (final r in [Rect.fromLTWH(w * 0.1, h * 0.12, w * 0.2, h * 0.16), Rect.fromLTWH(w * 0.12, h * 0.6, w * 0.18, h * 0.2)]) {
        canvas.drawRect(r, building);
      }
      final minor = Paint()
        ..color = tokens.mapRoadMinor
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(Offset(0, h * 0.44), Offset(w * 0.8, h * 0.4), minor);
      canvas.drawLine(Offset(w * 0.42, 0), Offset(w * 0.46, h * 0.86), minor);
      final express = Paint()
        ..color = tokens.mapRoadExpress
        ..strokeWidth = 3.4
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(Offset(0, h * 0.9), Offset(w * 0.75, 0), express);
    }
    // 도도부현 경계. 지형은 능선과 겹쳐 어지러워 뺀다
    if (choice != MapStyleChoice.terrain) {
      canvas.drawLine(
        Offset(w * 0.68, 0),
        Offset(w * 0.2, h),
        Paint()
          ..color = tokens.lineClosedUnridden
          ..strokeWidth = 1
          ..style = PaintingStyle.stroke,
      );
    }
    canvas.drawRect(
      (Offset.zero & size).deflate(0.5),
      Paint()
        ..color = tokens.hairline
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(_SwatchPainter old) => old.tokens != tokens || old.choice != choice;
}
