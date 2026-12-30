import 'hue_math.dart';

// 지도 스포트라이트의 색. 노선의 제 색은 바꾸지 않고, 땅에 묻히는 색에만 둘레(케이싱)를 두른다. 색은 `0xRRGGBB`다.

/// 노선 색과 땅의 WCAG 대비가 이보다 작으면 케이싱을 두른다.
const double spotlightCasingContrastThreshold = 1.5;

/// 노선 색과 땅의 CIE76 거리가 이보다 작으면 케이싱을 두른다.
const double spotlightCasingLabThreshold = 22.0;

/// 색 [hue]의 선이 땅 [landHex] 위에서 묻히는가.
bool needsSpotlightCasingForHue(int hue, int landHex) =>
    contrastRatio(hue, landHex) < spotlightCasingContrastThreshold || labDistance(hue, landHex) < spotlightCasingLabThreshold;

/// 대상에 케이싱을 두르는가. 한 색이라도 묻히면 대상 전체에 둘러 중간에 끊기지 않는다. 갈래가 여럿이면 색과 상관없이 활성 갈래에 두른다:
/// 비선택 갈래가 활성 갈래보다 또렷해지는 일이 없다.
bool needsSpotlightCasingForTarget({required Iterable<int> hues, required int landHex, required bool hasMultipleBranches}) =>
    hasMultipleBranches || hues.any((hue) => needsSpotlightCasingForHue(hue, landHex));

/// 케이싱의 색.
int spotlightCasingColor(int hue, int textHex) => mixHues(hue, textHex, 0.6);

/// 비선택 갈래의 색. 케이싱 색을 땅에 60%로 섞은 불투명 색이라 겹치는 자리가 진해지지 않는다.
int spotlightAltBranchColor(int hue, int textHex, int landHex) => mixHues(spotlightCasingColor(hue, textHex), landHex, 0.4);

/// 구간마다 색이 다른 선의 MapLibre 색 식. [colors]는 구간의 정수 키(타일 `n`) → 색이다.
///
/// - 비었으면 null이다. 부르는 쪽이 층을 숨긴다.
/// - 색이 하나면 `#RRGGBB` 문자열이다.
/// - 둘 이상이면 `match` 식이고, 목록에 없는 구간은 [fallback]이다. 열쇠는 모두 문자열이고 겹치지 않으며 빈 배열이 없다: 하나라도 어기면 iOS의
///   MapLibre가 `NSException`으로 앱을 끝낸다.
Object? spotlightColorExpression(Map<int, int> colors, {required int fallback}) {
  if (colors.isEmpty) return null;
  final edges = <String, List<int>>{};
  for (final MapEntry(key: n, value: color) in colors.entries) {
    (edges[hueHex(color)] ??= []).add(n);
  }
  if (edges.length == 1) return edges.keys.single;
  return <Object>[
    'match',
    ['to-string', ['get', 'n']],
    for (final hex in edges.keys.toList()..sort()) ...[
      [for (final n in edges[hex]!..sort()) '$n'],
      hex,
    ],
    hueHex(fallback),
  ];
}

/// 색 없는 구간을 [neutral]로 채운다. 지도와 카드의 띠가 같은 색이 된다.
Map<int, int> spotlightHues(Map<int, int?> edges, {required int neutral}) => {for (final MapEntry(:key, :value) in edges.entries) key: value ?? neutral};
