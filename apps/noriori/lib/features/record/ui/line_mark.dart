import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/theme/tokens.dart';

// 경로 표시의 노선 기호 배지·색 칩 (docs/research/v1.1.0-route-display-design.md §5.4·§6.6, DESIGN §7.1 둘째 예외).
// 노선 식별 색은 경로 표시(후보 띠·타일·경로 그림·상세 구간 칩·배지·찾기 줄 배지)에만 쓴다.

/// 경로 중립 두 톤(라이트·다크). 색이 없는 구간을 번갈아 칠한다. 둘 다 카드와 3:1을 넘는다 (설계 §6.6).
const routeNeutralLight = [Color(0xFF4F5A66), Color(0xFF5F7F7A)];
const routeNeutralDark = [Color(0xFFC3C9D1), Color(0xFF86A1A8)];

/// [i]번째 중립 톤.
Color routeNeutral(BuildContext context, int i) =>
    (Theme.of(context).brightness == Brightness.dark ? routeNeutralDark : routeNeutralLight)[i.isEven ? 0 : 1];

/// `0xRRGGBB` 값의 색. null이면 null.
Color? colorOfHex(int? rgb) => rgb == null ? null : Color(0xFF000000 | rgb);

double _luminance(Color c) {
  double ch(double v) => v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b);
}

/// WCAG 대비.
double contrastOf(Color a, Color b) {
  final x = _luminance(a);
  final y = _luminance(b);
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}

/// 칩·배지 테두리: 카드와 3:1 미만이면 그 색을 글자 쪽으로 3:1이 될 때까지 섞은 색, 아니면 null (설계 §4 D5-2).
Color? edgeFor(Color fill, AppTokens tokens) {
  if (contrastOf(fill, tokens.paper) >= 3) return null;
  for (var t = 0.2; t <= 1.0; t += 0.1) {
    final mixed = Color.lerp(fill, tokens.text, t)!;
    if (contrastOf(mixed, tokens.paper) >= 3) return mixed;
  }
  return tokens.text;
}

/// 배지 바탕 위 글자: 흑·백 가운데 대비가 큰 쪽(4.5 이상이 되는 쪽).
Color inkOn(Color fill) => contrastOf(Colors.black, fill) >= contrastOf(Colors.white, fill) ? Colors.black : Colors.white;

/// 배지 꼴(꼴 어휘 JSON, 설계 §5.4). 모르는 값이면 null(공통 배지)이다. 새 꼴(육각형 등)은 앱 코드가 필요하다(§15-2).
final class BadgeShape {
  const BadgeShape({this.frame = 'rounded', this.style = 'fill', this.ring = 0.14, this.ink, this.band, this.fill, this.aspect = 1.0});

  /// circle·square·rounded·none
  final String frame;

  /// ring(흰 속 + 노선 색 테두리)·fill(노선 색 채움)·band(위 띠 + 아래 노선 색 틀)
  final String style;
  final double ring;

  /// 글자 색 `RRGGBB` 또는 `line`(노선 색). null이면 바탕에 맞춘 흑백이다.
  final String? ink;

  /// band의 위 띠 색 `RRGGBB`.
  final String? band;

  /// 기호 바탕(ring이면 테두리) 색 `RRGGBB`. 노선 색과 다른 기호(南海 NK·西鉄)에만 있고, null이면 노선 색이다.
  final String? fill;
  final double aspect;

  static const _frames = {'circle', 'square', 'rounded', 'none'};
  static const _styles = {'ring', 'fill', 'band'};

  static BadgeShape? parse(String? json) {
    if (json == null || json.isEmpty) return null;
    try {
      final map = jsonDecode(json);
      if (map is! Map) return null;
      final frame = map['frame'] as String? ?? 'rounded';
      final style = map['style'] as String? ?? 'fill';
      if (!_frames.contains(frame) || !_styles.contains(style)) return null;
      return BadgeShape(
        frame: frame,
        style: style,
        ring: (map['ring'] as num?)?.toDouble() ?? 0.14,
        ink: map['ink'] as String?,
        band: map['band'] as String?,
        fill: map['fill'] as String?,
        aspect: ((map['aspect'] as num?)?.toDouble() ?? 1.0).clamp(0.6, 2.4),
      );
    } on Object {
      return null;
    }
  }
}

Color? _hex(String? value) {
  if (value == null || value.length != 6) return null;
  final v = int.tryParse(value, radix: 16);
  return v == null ? null : Color(0xFF000000 | v);
}

/// 노선 기호 배지 또는 색 칩. [code]가 없으면 8×8 색 칩(색이 없으면 중립 [neutral]번째 톤)이다.
/// 배지는 본문 글자 높이를 따라 커진다(글자 배율 반영). 칩은 크기가 고정이다.
class LineMark extends StatelessWidget {
  const LineMark({super.key, this.code, this.shape, this.color, this.size = 18, this.neutral = 0});

  final String? code;
  final String? shape;

  /// `0xRRGGBB`.
  final int? color;
  final double size;
  final int neutral;

  /// 칩 한 변.
  static const chip = 8.0;

  /// 그릴 너비(글자 배율 반영).
  static double widthOf(BuildContext context, {String? code, String? shape, double size = 18}) {
    if (code == null || code.isEmpty) return chip;
    final side = MediaQuery.textScalerOf(context).scale(size);
    return side * (BadgeShape.parse(shape)?.aspect ?? (code.length >= 3 ? 1.3 : 1.0));
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final fill = colorOfHex(color) ?? routeNeutral(context, neutral);
    final code = this.code;
    if (code == null || code.isEmpty) {
      final edge = edgeFor(fill, tokens);
      return Container(
        width: chip,
        height: chip,
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(2),
          border: edge == null ? null : Border.all(color: edge),
        ),
      );
    }
    final side = MediaQuery.textScalerOf(context).scale(size);
    final shape = BadgeShape.parse(this.shape);
    final ground = _hex(shape?.fill) ?? fill;
    final width = side * (shape?.aspect ?? (code.length >= 3 ? 1.3 : 1.0));
    final letters = code.length;
    final fontSize = side * (letters >= 2 ? 0.46 : 0.6);
    final radius = switch (shape?.frame) {
      'circle' => BorderRadius.circular(side / 2),
      'square' => BorderRadius.circular(side * 0.06),
      'none' => BorderRadius.zero,
      'rounded' => BorderRadius.circular(side * 0.18),
      _ => BorderRadius.circular(3),
    };
    final style = shape?.style ?? 'fill';
    final ring = style == 'ring';
    final band = style == 'band';
    final bandColor = _hex(shape?.band) ?? tokens.text;
    final Color ink = switch (shape?.ink) {
      'line' => ground,
      final String hex when _hex(hex) != null => _hex(hex)!,
      _ => ring ? Colors.black : inkOn(band ? bandColor : ground),
    };
    final edge = ring || band ? null : edgeFor(ground, tokens);
    final label = Text(
      code,
      textScaler: TextScaler.noScaling,
      maxLines: 1,
      style: TextStyle(
        fontFamily: appFontFamily,
        fontSize: fontSize,
        height: 1,
        fontWeight: FontWeight.w700,
        color: ink,
        letterSpacing: letters >= 2 ? -0.3 : 0,
      ),
    );
    if (band) {
      // 위 띠(기호) + 아래 노선 색 틀
      final rim = side * shape!.ring;
      return Container(
        width: width,
        height: side,
        decoration: BoxDecoration(color: ground, borderRadius: radius),
        padding: EdgeInsets.fromLTRB(rim, rim, rim, rim),
        child: Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(color: bandColor, borderRadius: radius),
          child: FittedBox(child: label),
        ),
      );
    }
    return Container(
      width: width,
      height: side,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: ring ? Colors.white : ground,
        borderRadius: radius,
        border: ring ? Border.all(color: ground, width: side * (shape?.ring ?? 0.14)) : (edge == null ? null : Border.all(color: edge)),
      ),
      child: FittedBox(fit: BoxFit.scaleDown, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 1), child: label)),
    );
  }
}

/// 「+n」: 배지와 같은 높이·모서리의 중립 칩(낮은 대비 회색 테두리·바탕). 따로 누름이 없다.
class MoreMark extends StatelessWidget {
  const MoreMark({super.key, required this.count, this.size = 18});

  final int count;
  final double size;

  /// 「+[count]」 칩의 폭(자리 셈용). 기호가 [count]개 이상일 수 있어 가장 큰 수의 폭으로 센다.
  static double widthOf(BuildContext context, {required int count, double size = 18}) {
    final side = MediaQuery.textScalerOf(context).scale(size);
    final painter = TextPainter(
      text: TextSpan(text: '+$count', style: TextStyle(fontFamily: appFontFamily, fontSize: side * 0.5, height: 1, fontWeight: FontWeight.w600)),
      textDirection: TextDirection.ltr,
      locale: Localizations.maybeLocaleOf(context),
    )..layout();
    final w = painter.width + 6 + 2;
    painter.dispose();
    return w < side ? side : w;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final side = MediaQuery.textScalerOf(context).scale(size);
    return Container(
      height: side,
      constraints: BoxConstraints(minWidth: side),
      padding: const EdgeInsets.symmetric(horizontal: 3),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: tokens.textMuted.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(side * 0.18),
        border: Border.all(color: tokens.textMuted.withValues(alpha: 0.35)),
      ),
      child: Text(
        '+$count',
        textScaler: TextScaler.noScaling,
        style: TextStyle(fontFamily: appFontFamily, fontSize: side * 0.5, height: 1, fontWeight: FontWeight.w600, color: tokens.textMuted),
      ),
    );
  }
}

/// 노선 색, 없으면 [i]번째 중립 색.
Color colorOfHexOr(BuildContext context, int? color, int i) => colorOfHex(color) ?? routeNeutral(context, i);
