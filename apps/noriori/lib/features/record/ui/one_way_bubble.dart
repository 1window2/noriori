import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/pills.dart' show softShadow;
import '../../../app/widgets/fit_within.dart';
import '../../../app/widgets/text_rules.dart';
import 'session_painters.dart';

/// 한 방향 운행·정차 때문에 고를 수 없을 때 누른 역 바로 옆에 붙는 말풍선 (DESIGN §8, 사용자 결정 2026-11-12).
///
/// 모양은 시안 C(역 옆 말풍선), 안쪽 아래의 `방향 바꾸기`는 시안 B(기호 붙은 버튼)다. 말풍선 밖을 누르거나 목록을 움직이거나
/// 화면을 떠나면 사라진다.
///
/// 밝은·어두운 화면 모두 같은 떠 있는 카드다(Material 3 rich tooltip, iOS TipKit 꼴): 종이 바탕·가는 테·그림자, 제목은 본문 색,
/// 설명은 흐린 색, 단추는 탄 구간 색이다. 어두운 화면은 바탕(surface)과 갈리게 그림자를 더 짙게 한다.
/// 꼬리는 카드와 같은 바탕에 비스듬한 두 변만 테를 긋고 카드 테 위로 1px 겹쳐 그 자리의 테를 덮는다
abstract final class OneWayBubble {
  static OverlayEntry? _entry;
  static Timer? _timer;
  static ScrollPosition? _scroll;

  static void dismiss() {
    _timer?.cancel();
    _timer = null;
    _scroll?.removeListener(dismiss);
    _scroll = null;
    _entry?.remove();
    _entry = null;
  }

  /// 카드가 차지할 것으로 보는 높이. 두 줄 제목·두 줄 설명·단추까지다.
  static const _room = 140.0;

  /// [detail]이 없으면 제목 한 줄이다. [over]가 있으면 [context]가 아니라 그 상자의 위에 띄운다: 저장 줄의 단추가 띄운 말풍선은
  /// 저장 줄의 「출발 → 도착」을 덮지 않고 줄 바로 위에 뜬다. [anchorX]가 있으면 꼬리가 화면의 그 x를 가리킨다(끝 역 스위치백 표식, 11회차 S3)
  static void show(
    BuildContext context, {
    required String title,
    required String? detail,
    required String? action,
    required VoidCallback onAction,
    double? anchorX,
    BuildContext? over,
  }) {
    dismiss();
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.attached) return;
    final overlay = Overlay.of(context);
    final route = ModalRoute.of(context);
    final media = MediaQuery.of(context);
    final origin = box.localToGlobal(Offset.zero);
    final overBox = over?.findRenderObject() as RenderBox?;
    final topEdge = overBox == null || !overBox.attached ? origin.dy + 4 : overBox.localToGlobal(Offset.zero).dy;
    final bottomEdge = origin.dy + box.size.height;
    // 역 줄이면 목록 안에서만 자리를 찾는다. 목록 아래는 저장 줄이다
    final list = Scrollable.maybeOf(context)?.context.findRenderObject() as RenderBox?;
    final listTop = list == null || !list.attached ? media.padding.top : list.localToGlobal(Offset.zero).dy;
    final listBottom = list == null || !list.attached ? media.size.height : listTop + list.size.height;
    final room = media.textScaler.scale(_room);
    // 화면 아래쪽 역이거나 아래에 자리가 모자라면 위에 띄운다. 저장 줄을 가리지 않게
    final above = overBox != null ||
        bottomEdge > media.size.height * 0.6 ||
        (listBottom - bottomEdge < room && topEdge - listTop > listBottom - bottomEdge);
    // 폭은 280이되 화면이 그보다 좁으면(분할 화면, 화면 확대) 양옆 8씩 남기고 줄인다
    final width = fitWithin(280, 0, media.size.width - 16);
    const tipX = 22.0;
    final left = fitWithin(anchorX == null ? origin.dx + SelectorRuler.textX - 18 : anchorX - tipX - 7, 8, media.size.width - width - 8);
    // 왼쪽 끝에 붙어 밀린 말풍선도 꼬리는 가리키는 자리에 둔다
    final tipLeft = anchorX == null ? fitWithin(tipX, 0, width - 24) : fitWithin(anchorX - 7 - left, 10, width - 24);
    _entry = OverlayEntry(
      builder: (overlayContext) {
        // 다른 화면이 위에 올라오면 그리지 않는다
        if (route != null && !route.isCurrent) return const SizedBox.shrink();
        // 열려 있는 동안 라이트·다크 테마가 바뀌어도 바로 따라가도록 builder 안에서 색을 읽는다
        final tokens = overlayContext.tokens;
        final theme = Theme.of(overlayContext);
        final text = theme.textTheme;
        final dark = theme.brightness == Brightness.dark;
        // 꼬리를 카드 쪽으로 1px 밀어 카드 테 위에 얹는다. 꼬리가 카드보다 나중에 그려져 그 자리의 테를 덮는다
        final tip = Transform.translate(
          offset: Offset(0, above ? -_Tip.overlap : _Tip.overlap),
          child: Padding(
            padding: EdgeInsets.only(left: tipLeft),
            child: CustomPaint(size: const Size(14, 7), painter: _Tip(fill: tokens.paper, edge: tokens.hairline, up: !above)),
          ),
        );
        final card = Container(
          width: width,
          padding: const EdgeInsets.fromLTRB(12, 10, 6, 2),
          decoration: BoxDecoration(
            color: tokens.paper,
            border: Border.all(color: tokens.hairline, width: _Tip.edgeWidth),
            borderRadius: BorderRadius.circular(10),
            boxShadow: dark ? const [BoxShadow(color: Color(0x66000000), blurRadius: 12, offset: Offset(0, 4))] : softShadow,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    NoWidowText(title, style: text.labelLarge?.copyWith(color: tokens.text)),
                    if (detail != null) ...[
                      const SizedBox(height: 2),
                      NoWidowText(detail, style: text.bodySmall?.copyWith(color: tokens.textMuted)),
                    ],
                  ],
                ),
              ),
              if (action == null)
                const SizedBox(height: 8)
              else
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: tokens.lineRidden,
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: const Icon(Icons.swap_vert, size: 18),
                    label: Text(action),
                    onPressed: () {
                      dismiss();
                      onAction();
                    },
                  ),
                ),
            ],
          ),
        );
        return Positioned(
          left: left,
          top: above ? null : bottomEdge - 4,
          bottom: above ? media.size.height - topEdge : null,
          // 말풍선 밖 어디를 눌러도 닫는다. 누른 자리의 동작(다른 역 고르기 등)은 그대로 간다 (사용자 지적 2026-11-16)
          child: TapRegion(
            onTapOutside: (_) => dismiss(),
            child: Material(
              color: Colors.transparent,
              // 꼬리는 늘 카드 다음에 그린다(카드 테를 덮는다). 아래로 뜨는 말풍선은 아래에서 위로 쌓아 꼬리가 위에 온다
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                verticalDirection: above ? VerticalDirection.down : VerticalDirection.up,
                children: [card, tip],
              ),
            ),
          ),
        );
      },
    );
    overlay.insert(_entry!);
    _scroll = Scrollable.maybeOf(context)?.position;
    _scroll?.addListener(dismiss);
    _timer = Timer(const Duration(seconds: 8), dismiss);
  }
}

/// 말풍선 꼬리. 카드와 같은 바탕으로 채우고 비스듬한 두 변에만 카드와 같은 굵기의 테를 긋는다. 밑변(카드와 닿는 쪽)은 긋지 않는다
class _Tip extends CustomPainter {
  _Tip({required this.fill, required this.edge, required this.up});

  /// 카드 테의 굵기. 꼬리의 두 변도 같다
  static const edgeWidth = 1.0;

  /// 꼬리가 카드 테 위로 겹치는 폭
  static const overlap = 1.0;

  final Color fill;
  final Color edge;
  final bool up;

  @override
  void paint(Canvas canvas, Size size) {
    // 밑변은 카드 쪽 끝(겹친 1px 안)이다. 채우기는 그 끝까지 닿아 카드 테를 덮는다
    final base = up ? size.height : 0.0;
    final point = up ? 0.0 : size.height;
    final sides = Path()
      ..moveTo(0, base)
      ..lineTo(size.width / 2, point)
      ..lineTo(size.width, base);
    canvas.drawPath(Path.from(sides)..close(), Paint()..color = fill);
    // 테는 카드 테의 바깥 끝에서 멈춘다. 겹친 1px 안(카드 바탕)으로 선이 삐져나오지 않는다
    final rise = up ? -overlap : overlap;
    final inset = size.height <= 0 ? 0.0 : overlap / size.height * size.width / 2;
    final edges = Path()
      ..moveTo(inset, base + rise)
      ..lineTo(size.width / 2, point)
      ..lineTo(size.width - inset, base + rise);
    canvas.drawPath(
      edges,
      Paint()
        ..color = edge
        ..style = PaintingStyle.stroke
        ..strokeWidth = edgeWidth
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_Tip old) => old.fill != fill || old.edge != edge || old.up != up;
}
