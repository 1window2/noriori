import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:noriori_core/noriori_core.dart' show HueSpan;

import '../../../app/theme/tokens.dart';
import 'line_mark.dart' show colorOfHex, lineEdgeFor;

// 한 구간 안에서 노선 색이 바뀌는 띠 (紀勢本線 가운데 きのくに線, docs/rules/line-colour.md 「화면」). 갈아타지 않고 지나가는 자리라 틈·금·점이 없고
// 색만 짧게 넘어간다. 후보·상세 머리 띠, 경로 그림의 막대, 미니 그림이 같은 계산을 쓴다.
// - 넘어가는 폭은 경계 역을 가운데에 둔다. 이웃 토막이 짧으면 함께 줄어, 짧은 토막(和歌山–和歌山市 3.3 km)에도 제 색이 남는다.
// - 섞기는 OKLab이다. sRGB로 섞으면 주황→청록 가운데가 어두운 올리브색이 된다.

/// 띠의 한 토막. [weight]는 길이의 몫(m)이다.
typedef HueBand = ({int weight, Color color});

/// 표시 자료의 색 토막을 칠할 토막으로. 색이 없는 토막은 [neutral]이다.
List<HueBand> hueBands(Iterable<HueSpan> hues, Color neutral) => [for (final h in hues) (weight: h.meters, color: colorOfHex(h.color) ?? neutral)];

/// 테두리를 두를 토막의 테두리 색([lineEdgeFor]). 그런 토막이 없으면 null이고, 다른 토막은 제 색이라 테두리가 보이지 않는다.
List<HueBand>? hueEdges(List<HueBand> hues, AppTokens tokens) {
  final edges = [for (final h in hues) lineEdgeFor(h.color, tokens)];
  if (edges.every((edge) => edge == null)) return null;
  return [for (final (i, h) in hues.indexed) (weight: h.weight, color: edges[i] ?? h.color)];
}

/// 테두리의 굵기(칩과 같다).
const hueEdge = 1.0;

/// 색이 넘어가는 폭.
const hueFade = 8.0;

/// 토막의 최소 폭.
const hueFloor = 7.0;

/// [weights]를 [room]에 비례로 나눈다. 저마다 [floor] 이상이고, 넘친 만큼은 넉넉한 쪽에서 덜어 낸다.
List<double> shareWidths(List<int> weights, double room, double floor) {
  final n = weights.length;
  final least = n * floor > room ? room / n : floor;
  final total = weights.fold(0, (sum, w) => sum + w);
  final widths = [for (final w in weights) math.max(least, total == 0 ? room / n : w * room / total)];
  final over = widths.fold(0.0, (sum, w) => sum + w) - room;
  if (over <= 0.01) return widths;
  final spare = widths.fold(0.0, (sum, w) => sum + (w - least));
  return [for (final w in widths) spare <= 0 ? least : w - (w - least) / spare * over];
}

/// 길이 [length]인 띠의 색 자리(0..[length]). 이웃한 두 자리 사이는 [mixHues]로 섞고, 넘어가는 자리에는 섞은 값을 촘촘히 둔다.
List<({double at, Color color})> hueStops(List<HueBand> hues, double length, {double fade = hueFade, double floor = hueFloor}) {
  final widths = shareWidths([for (final h in hues) h.weight], length, floor);
  final out = [(at: 0.0, color: hues.first.color)];
  var x = 0.0;
  for (var i = 0; i + 1 < hues.length; i++) {
    x += widths[i];
    final half = math.min(fade / 2, math.min(widths[i], widths[i + 1]) * 0.4);
    const steps = 6;
    for (var k = 0; k <= steps; k++) {
      out.add((at: x - half + 2 * half * k / steps, color: mixHues(hues[i].color, hues[i + 1].color, k / steps)));
    }
  }
  return out..add((at: length, color: hues.last.color));
}

/// [from]에서 [to]로 가는 띠의 칠. 토막이 하나면 단색이다.
Paint huePaint(List<HueBand> hues, Offset from, Offset to, {double alpha = 1, double fade = hueFade, double floor = hueFloor}) {
  final length = (to - from).distance;
  if (hues.length == 1 || length <= 0) return Paint()..color = hues.first.color.withValues(alpha: alpha);
  final stops = hueStops(hues, length, fade: fade, floor: floor);
  return Paint()
    ..shader = ui.Gradient.linear(
      from,
      to,
      [for (final s in stops) s.color.withValues(alpha: alpha)],
      [for (final s in stops) (s.at / length).clamp(0.0, 1.0)],
    );
}

/// 두 색을 OKLab에서 섞는다.
Color mixHues(Color a, Color b, double t) {
  if (t <= 0) return a;
  if (t >= 1) return b;
  final (l1, a1, b1) = _oklab(a);
  final (l2, a2, b2) = _oklab(b);
  double mix(double x, double y) => x + (y - x) * t;
  final (l, p, q) = (mix(l1, l2), mix(a1, a2), mix(b1, b2));
  double cube(double v) => v * v * v;
  final x = cube(l + 0.3963377774 * p + 0.2158037573 * q);
  final y = cube(l - 0.1055613458 * p - 0.0638541728 * q);
  final z = cube(l - 0.0894841775 * p - 1.2914855480 * q);
  double encode(double v) {
    final c = v.clamp(0.0, 1.0);
    return c <= 0.0031308 ? 12.92 * c : 1.055 * math.pow(c, 1 / 2.4) - 0.055;
  }

  return Color.from(
    alpha: mix(a.a, b.a),
    red: encode(4.0767416621 * x - 3.3077115913 * y + 0.2309699292 * z),
    green: encode(-1.2684380046 * x + 2.6097574011 * y - 0.3413193965 * z),
    blue: encode(-0.0041960863 * x - 0.7034186147 * y + 1.7076147010 * z),
  );
}

(double, double, double) _oklab(Color c) {
  double decode(double v) => v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  final (r, g, b) = (decode(c.r), decode(c.g), decode(c.b));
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
