import 'dart:math' as math;

// 노선 색의 계산. 색은 `0xRRGGBB` 정수이고 그 위의 비트는 보지 않는다. 앱 화면의 같은 이름 함수(hue_fade.dart·line_mark.dart, `Color`를 받음)와 식이 같다.

/// 두 색을 OKLab에서 섞는다. [t]는 [b]의 몫이다. 0 이하면 [a], 1 이상이면 [b] 그대로다.
int mixHues(int a, int b, double t) {
  if (t <= 0) return a & 0xFFFFFF;
  if (t >= 1) return b & 0xFFFFFF;
  final (l1, a1, b1) = _oklab(a);
  final (l2, a2, b2) = _oklab(b);
  double mix(double x, double y) => x + (y - x) * t;
  final (l, p, q) = (mix(l1, l2), mix(a1, a2), mix(b1, b2));
  double cube(double v) => v * v * v;
  final x = cube(l + 0.3963377774 * p + 0.2158037573 * q);
  final y = cube(l - 0.1055613458 * p - 0.0638541728 * q);
  final z = cube(l - 0.0894841775 * p - 1.2914855480 * q);
  int encode(double v) {
    final c = v.clamp(0.0, 1.0);
    return ((c <= 0.0031308 ? 12.92 * c : 1.055 * math.pow(c, 1 / 2.4) - 0.055) * 255).round();
  }

  return encode(4.0767416621 * x - 3.3077115913 * y + 0.2309699292 * z) << 16 |
      encode(-1.2684380046 * x + 2.6097574011 * y - 0.3413193965 * z) << 8 |
      encode(-0.0041960863 * x - 0.7034186147 * y + 1.7076147010 * z);
}

/// WCAG 대비(1~21).
double contrastRatio(int a, int b) {
  final x = _luminance(a);
  final y = _luminance(b);
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}

/// 두 색의 CIE76 거리(CIELAB, D65).
double labDistance(int a, int b) {
  final (l1, a1, b1) = _lab(a);
  final (l2, a2, b2) = _lab(b);
  return math.sqrt((l1 - l2) * (l1 - l2) + (a1 - a2) * (a1 - a2) + (b1 - b2) * (b1 - b2));
}

/// `#RRGGBB`.
String hueHex(int hue) => '#${(hue & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

(double, double, double) _channels(int c) => ((c >> 16 & 0xFF) / 255, (c >> 8 & 0xFF) / 255, (c & 0xFF) / 255);

double _decode(double v, {double knee = 0.04045}) => v <= knee ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();

double _luminance(int c) {
  final (r, g, b) = _channels(c);
  // WCAG 2의 문턱이다. 8비트 색에서는 0.04045와 결과가 같다
  double ch(double v) => _decode(v, knee: 0.03928);
  return 0.2126 * ch(r) + 0.7152 * ch(g) + 0.0722 * ch(b);
}

(double, double, double) _oklab(int c) {
  final (red, green, blue) = _channels(c);
  final (r, g, b) = (_decode(red), _decode(green), _decode(blue));
  double root(double v) => math.pow(v, 1 / 3).toDouble();
  final x = root(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
  final y = root(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
  final z = root(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
  return (
    0.2104542553 * x + 0.7936177850 * y - 0.0040720468 * z,
    1.9779984951 * x - 2.4285922050 * y + 0.4505937099 * z,
    0.0259040371 * x + 0.7827717662 * y - 0.8086757660 * z,
  );
}

(double, double, double) _lab(int c) {
  final (red, green, blue) = _channels(c);
  final (r, g, b) = (_decode(red), _decode(green), _decode(blue));
  double f(double v) => v > 216 / 24389 ? math.pow(v, 1 / 3).toDouble() : (24389 / 27 * v + 16) / 116;
  final x = f((0.4124564 * r + 0.3575761 * g + 0.1804375 * b) / 0.95047);
  final y = f(0.2126729 * r + 0.7151522 * g + 0.0721750 * b);
  final z = f((0.0193339 * r + 0.1191920 * g + 0.9503041 * b) / 1.08883);
  return (116 * y - 16, 500 * (x - y), 200 * (y - z));
}
