import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/theme/tokens.dart';
import 'emblem_art.dart';

// 경로 표시의 노선 기호 배지·색 칩 (DESIGN §2.9·§6.1, §7.1 둘째 예외).
// 기호는 운영사 파일 → 원본의 윤곽을 옮긴 벡터 → 공통 글자 배지 차례이고, 어느 것인지는 팩의 값([LineEmblem])이 정한다 (docs/research/v1.1.0-line-emblems.md).
// 노선 색은 경로 표시(후보 띠·타일·경로 그림·상세 구간 칩·배지·찾기 줄 배지)에만 쓴다.

/// 경로 중립의 둘째 톤(라이트·다크). 첫째 톤은 토큰([AppTokens.routeNeutral])이다. 색이 없는 구간을 번갈아 칠한다. 둘 다 카드와 3:1을 넘는다.
const _routeNeutralSecond = (light: Color(0xFF5F7F7A), dark: Color(0xFF86A1A8));

/// [i]번째 중립 톤.
Color routeNeutral(BuildContext context, int i) => i.isEven
    ? context.tokens.routeNeutral
    : Theme.of(context).brightness == Brightness.dark
        ? _routeNeutralSecond.dark
        : _routeNeutralSecond.light;

/// `0xRRGGBB` 값의 색. null이면 null.
Color? colorOfHex(int? rgb) => rgb == null ? null : Color(0xFF000000 | rgb);

/// WCAG 대비. 식은 지도 스포트라이트와 같은 core의 [contrastRatio]다.
double contrastOf(Color a, Color b) => contrastRatio(a.toARGB32(), b.toARGB32());

/// 칩·배지 테두리: 카드와 3:1 미만이면 그 색을 글자 쪽으로 3:1이 될 때까지 섞은 색, 아니면 null.
Color? edgeFor(Color fill, AppTokens tokens) {
  if (contrastOf(fill, tokens.paper) >= 3) return null;
  for (var t = 0.2; t <= 1.0; t += 0.1) {
    final mixed = Color.lerp(fill, tokens.text, t)!;
    if (contrastOf(mixed, tokens.paper) >= 3) return mixed;
  }
  return tokens.text;
}

/// 노선을 그리는 선이 바탕과 거의 같다고 보는 색 거리(CIE76). 어두운 바탕 #232830과 견주면 팩의 노선 색 430여 개 가운데 5개만 21.5 이하이고
/// (232927 7.1 · 231F20 7.4 · 44403F 13.6 · 003149 14.3 · 大井川鐵道 1B2A51 21.5) 그다음은 26.3이다. 大井川의 남색은 거리에 견주어 어두워
/// 대비가 1.06뿐이라 테두리가 없으면 거의 보이지 않는다. 운행 계통의 제 색은 15.5(옛 노면전차의 검정 계열) 다음이 22.1이라 이 값에서는 더 늘지 않는다.
const lineEdgeDistance = 22.0;

/// 노선을 그리는 선(띠·경로 그림·미니 그림)의 테두리. 어두운 화면에서 바탕([AppTokens.paper])과 거의 같은 색에만 두르고 색은 칩과 같다
/// ([edgeFor]). 다른 짙은 색은 테두리 없이도 잘 보인다(사용자 결정 2026-12-23). 밝은 화면에는 두르지 않는다.
Color? lineEdgeFor(Color line, AppTokens tokens) =>
    tokens.paper.computeLuminance() < 0.5 && colorDistance(line, tokens.paper) < lineEdgeDistance ? edgeFor(line, tokens) : null;

/// 두 색의 CIE76 거리(CIELAB, D65). 식은 core의 [labDistance]다.
double colorDistance(Color a, Color b) => labDistance(a.toARGB32(), b.toARGB32());

/// 어두운 화면에서 기호 둘레에 두르는 흰 띠의 폭(기호 높이 절반의 배수). 東京メトロ 지침의 흰 원(팩의 `rim`)과 같은 굵기다.
const emblemRim = 0.054;

/// 기호 둘레에 두를 흰 띠의 폭(기호 높이 절반의 배수, 0이면 없음). 모든 기호의 띠를 여기 한 곳에서 정한다.
///
/// 운영사 지침이 정한 폭([LineEmblem.rim])이 있으면 두 화면 모두 그 값이고, 밝은 화면에는 더 두르지 않는다.
/// 어두운 화면에서는 모든 기호에 두른다. 바탕에 묻히는 색에만 두르면 같은 회사의 기호가 한 목록에서 있고 없고로 갈려 고르지 않다.
/// 바깥이 이미 흰 기호([art]의 윤곽이 모두 흰색)는 제 흰 테가 그 몫을 한다.
double emblemRimOf(LineEmblem emblem, EmblemArt? art, Brightness brightness) {
  if (emblem.rim > 0 || brightness == Brightness.light || art == null) return emblem.rim;
  return art.edgeColors.every((color) => contrastOf(color, Colors.white) < 1.1) ? 0 : emblemRim;
}

/// 배지 바탕 위 글자: 흑·백 가운데 대비가 큰 쪽(4.5 이상이 되는 쪽).
Color inkOn(Color fill) => contrastOf(Colors.black, fill) >= contrastOf(Colors.white, fill) ? Colors.black : Colors.white;

/// 배지 꼴(꼴 어휘 JSON, DESIGN §6.1 「노선 기호의 꼴」). 모르는 값이면 null(공통 배지)이다. 새 꼴(육각형 등)은 앱 코드가 필요하다.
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

/// 배지(그림·글자)의 높이. 찾기 줄·후보 타일·경로 그림·상세·계통 고르기·기록 편집이 모두 이 값 하나를 쓴다.
const lineMarkSize = 18.0;

/// 글자 배율을 반영한 배지 높이. 배율의 한도는 앱 전체의 것(maxTextScale)이고, 글자만 따로 키우지 않고 그림을 통째로 키운다.
///
/// 글자를 작게 쓰는 설정에서도 [size] 아래로는 줄지 않는다. 그림의 가장 작은 높이([LineEmblem.minSize])는 기본 크기에 맞춘 값이라, 함께 줄이면 모든 기호가
/// 색 칩이 된다. 기호마다 제 가장 작은 높이까지만 줄이면 한 목록에서 높이가 갈리므로 모두 기본 높이로 둔다.
double lineMarkHeight(BuildContext context, [double size = lineMarkSize]) => math.max(size, MediaQuery.textScalerOf(context).scale(size));

/// 노선 기호 배지 또는 색 칩. 글자([code])도 그릴 그림([emblem])도 없으면 8×8 색 칩(색이 없으면 중립 [neutral]번째 톤)이다.
/// 배지는 본문 글자 높이를 따라 커진다(글자 배율 반영, [lineMarkHeight]). 칩은 크기가 고정이다.
///
/// [emblem]이 있으면 그 그림이다. 그림의 가장 작은 높이보다 작게 그려야 하면(좁은 자리 [maxWidth] 포함) 읽히지 않는 그림 대신 색 칩이다.
/// 글자 없는 그림 기호(신칸센)는 [code] 없이 [emblem]만 온다. 그림을 그릴 수 없으면 글자를 지어내지 않고 색 칩이다.
class LineMark extends StatelessWidget {
  const LineMark({super.key, this.code, this.shape, this.emblem, this.color, this.size = lineMarkSize, this.neutral = 0, this.name, this.maxWidth});

  final String? code;
  final String? shape;
  final LineEmblem? emblem;

  /// `0xRRGGBB`.
  final int? color;
  final double size;
  final int neutral;

  /// 화면 읽기에서 기호 글자 뒤에 붙일 노선 이름. 곁에 이름 글이 있어 한 덩이로 읽히는 자리에서는 적지 않는다(이름을 두 번 읽지 않게).
  final String? name;

  /// 자리의 최대 너비. 넓은 배지는 비율을 지켜 여기에 맞게 작아진다.
  final double? maxWidth;

  /// 칩 한 변.
  static const chip = 8.0;

  /// 그림을 쓰는가. 자리가 좁아 가장 작은 높이에 못 미치면 [_chips]다.
  static bool _draws(LineEmblem? emblem) => emblem != null && emblem.show != EmblemShow.common;

  /// 기호가 있는가. 글자가 있거나, 글자 없이 그릴 그림이 있다. 아니면 색 칩이다.
  static bool marked(String? code, LineEmblem? emblem) => (code != null && code.isNotEmpty) || _draws(emblem);

  /// 기호와 옆의 이름·기호 사이에 둘 간격. 보통은 [gap]이고, 둘레를 더 비우라고 정한 기호면 그만큼(기호 밖에 두르는 흰 원이 있으면 그 원부터)이다. 줄의 맨 앞은 바탕이 이미 비어 있어
  /// 간격을 두지 않는다(기호의 왼쪽 끝이 아래 글자와 맞는다).
  static double gapBeside(BuildContext context, LineEmblem? emblem, double gap, {double size = lineMarkSize}) =>
      _draws(emblem) ? math.max(gap, (emblem!.clear + emblem.rim / 2) * lineMarkHeight(context, size)) : gap;

  static double _aspectOf(String? code, String? shape) => BadgeShape.parse(shape)?.aspect ?? ((code?.length ?? 0) >= 3 ? 1.3 : 1.0);

  /// 기호 높이. 자리에 맞춘 그림이 가장 작은 높이에 못 미치면 null(색 칩)이다.
  static double? _side(BuildContext context, String? code, String? shape, LineEmblem? emblem, double size, double? maxWidth) {
    var side = lineMarkHeight(context, size);
    final ratio = _draws(emblem) ? emblem!.aspect : _aspectOf(code, shape);
    if (maxWidth != null && side * ratio > maxWidth) side = maxWidth / ratio;
    return _draws(emblem) && side < emblem!.minSize - 0.01 ? null : side;
  }

  /// 그릴 너비(글자 배율 반영).
  static double widthOf(BuildContext context,
      {String? code, String? shape, LineEmblem? emblem, double size = lineMarkSize, double? maxWidth}) {
    if (!marked(code, emblem)) return chip;
    final side = _side(context, code, shape, emblem, size, maxWidth);
    if (side == null) return chip;
    return side * (_draws(emblem) ? emblem!.aspect : _aspectOf(code, shape));
  }

  @override
  Widget build(BuildContext context) {
    final code = this.code;
    final emblem = this.emblem;
    if (!marked(code, emblem)) return _chip(context);
    final side = _side(context, code, shape, emblem, size, maxWidth);
    final label = [?code, ?name].join(' ');
    final body = ExcludeSemantics(
      child: side == null
          ? _chip(context)
          : _draws(emblem)
              ? _emblem(context, emblem!, side)
              : _badge(context, code!, side),
    );
    return label.isEmpty ? body : Semantics(label: label, child: body);
  }

  Widget _chip(BuildContext context) {
    final fill = colorOfHex(color) ?? routeNeutral(context, neutral);
    final edge = edgeFor(fill, context.tokens);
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

  /// 그림 배지. 기호의 윤곽 밖은 비어 있어 바탕이 그대로 보인다. 부모가 흐리게 하면 기호 전체가 한 장으로 흐려진다.
  Widget _emblem(BuildContext context, LineEmblem emblem, double side) {
    final size = Size(side * emblem.aspect, side);
    double rimOf(EmblemArt? art) => emblemRimOf(emblem, art, Theme.of(context).brightness);
    Widget vector() => ListenableBuilder(
          listenable: EmblemArts.instance.ready,
          builder: (context, _) {
            final art = EmblemArts.instance[emblem.vector];
            if (art != null) return CustomPaint(size: size, painter: _EmblemPainter(art, rimOf(art), circle: emblem.rim > 0));
            if (!EmblemArts.instance.ready.value) {
              EmblemArts.instance.load();
              return SizedBox.fromSize(size: size);
            }
            // 팩이 가리키는 그림이 이 앱에 없다(앱보다 새 팩): 공통 글자 배지, 글자 없는 기호면 색 칩
            final code = this.code;
            return SizedBox.fromSize(size: size, child: code == null || code.isEmpty ? Center(child: _chip(context)) : FittedBox(child: _badge(context, code, side)));
          },
        );
    if (emblem case LineEmblem(show: EmblemShow.official, :final official?, :final circle?)) {
      // 어두운 화면의 흰 띠는 같은 기호의 벡터 그림을 보고 정한다. 아직 읽지 않았으면 읽게 하고 다 읽으면 다시 그린다
      return ListenableBuilder(
        listenable: EmblemArts.instance.ready,
        builder: (context, _) {
          if (!EmblemArts.instance.ready.value) EmblemArts.instance.load();
          return _Photo(
              asset: 'assets/emblems/official/$official', circle: circle, rim: rimOf(EmblemArts.instance[emblem.vector]), side: side, otherwise: vector);
        },
      );
    }
    return vector();
  }

  Widget _badge(BuildContext context, String code, double side) {
    final tokens = context.tokens;
    final fill = colorOfHex(color) ?? routeNeutral(context, neutral);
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
    // 고리·띠 꼴은 어두운 화면에서 그림 기호처럼 바깥에 흰 띠를 두른다([emblemRim]). 바깥이 이미 희면 두르지 않는다
    final halo = (ring || band) && Theme.of(context).brightness == Brightness.dark && contrastOf(ground, Colors.white) >= 1.1
        ? [BoxShadow(color: Colors.white, spreadRadius: side / 2 * emblemRim)]
        : null;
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
        decoration: BoxDecoration(color: ground, borderRadius: radius, boxShadow: halo),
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
        boxShadow: halo,
        border: ring ? Border.all(color: ground, width: side * (shape?.ring ?? 0.14)) : (edge == null ? null : Border.all(color: edge)),
      ),
      child: FittedBox(fit: BoxFit.scaleDown, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 1), child: label)),
    );
  }
}

/// 노선 목록의 이름 앞 기호 자리. 폭이 늘 같아 기호가 있든 색 칩뿐이든 이름이 모두 같은 세로줄에서 시작한다.
///
/// 자리보다 넓은 기호(函館市電 DY처럼 가로가 2배인 것)는 색 칩으로 바꾸지 않고 통째로 줄여 넣는다.
class LineMarkSlot extends StatelessWidget {
  const LineMarkSlot({super.key, this.code, this.shape, this.emblem, this.color});

  /// 노선의 기호 행과 색으로 만든다.
  LineMarkSlot.of(RouteMark? mark, int? color, {Key? key}) : this(key: key, code: mark?.code, shape: mark?.shape, emblem: mark?.emblem, color: color);

  final String? code;
  final String? shape;
  final LineEmblem? emblem;
  final int? color;

  static const width = 24.0;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: width,
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: FittedBox(fit: BoxFit.scaleDown, child: LineMark(code: code, shape: shape, emblem: emblem, color: color)),
        ),
      );
}

class _EmblemPainter extends CustomPainter {
  const _EmblemPainter(this.art, this.rim, {required this.circle});

  final EmblemArt art;
  final double rim;

  /// 띠가 원인가(운영사 지침). 아니면 기호의 윤곽을 따른다.
  final bool circle;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    // 자리는 기호까지이고 흰 띠는 그 밖으로 나온다
    if (rim > 0 && !circle) art.paintRim(canvas, size, rim / 2);
    if (rim > 0 && circle) canvas.drawCircle(size.center(Offset.zero), size.height / 2 * (1 + rim), Paint()..color = const Color(0xFFFFFFFF));
    art.paint(canvas, size);
  }

  @override
  bool shouldRepaint(_EmblemPainter old) => old.art != art || old.rim != rim || old.circle != circle;
}

/// 운영사 파일의 기호. 바깥 원 밖은 투명하다. 자리의 크기는 고리까지이고(다른 기호와 높이·왼쪽 끝이 같음) 둘레 흰 원은 그 밖으로 나온다. 파일을 읽을 수 없으면 [otherwise]다.
class _Photo extends StatefulWidget {
  const _Photo({required this.asset, required this.circle, required this.rim, required this.side, required this.otherwise});

  final String asset;
  final EmblemCircle circle;
  final double rim;
  final double side;
  final Widget Function() otherwise;

  @override
  State<_Photo> createState() => _PhotoState();
}

class _PhotoState extends State<_Photo> {
  ui.Image? _image;
  var _failed = false;

  /// 지금 기다리는 읽기의 차례. 크기나 흰 원이 바뀐 뒤에 늦게 온 앞 그림을 버린다.
  var _turn = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _load();
  }

  @override
  void didUpdateWidget(_Photo old) {
    super.didUpdateWidget(old);
    if (old.asset != widget.asset || old.side != widget.side || old.circle != widget.circle || old.rim != widget.rim) _load();
  }

  /// 둘레 흰 원까지 그리는 크기.
  double get _drawn => widget.side * (1 + widget.rim);

  void _load() {
    final turn = ++_turn;
    final asset = widget.asset;
    final pixels = (_drawn * MediaQuery.devicePixelRatioOf(context)).round();
    _image = EmblemPhotos.instance.ready(asset, pixels, widget.circle, widget.rim);
    _failed = false;
    if (_image != null) return;
    EmblemPhotos.instance.load(asset, pixels, widget.circle, widget.rim).then((image) {
      if (!mounted || turn != _turn) return;
      setState(() {
        _image = image;
        _failed = image == null;
      });
    });
  }

  @override
  Widget build(BuildContext context) => _failed
      ? widget.otherwise()
      : SizedBox.square(
          dimension: widget.side,
          child: OverflowBox(
            maxWidth: _drawn,
            maxHeight: _drawn,
            child: RawImage(image: _image, width: _drawn, height: _drawn, fit: BoxFit.fill, filterQuality: FilterQuality.low),
          ),
        );
}

/// 「+n」: 배지와 같은 높이·모서리의 중립 칩(낮은 대비 회색 테두리·바탕). 따로 누름이 없다.
class MoreMark extends StatelessWidget {
  const MoreMark({super.key, required this.count, this.size = lineMarkSize});

  final int count;
  final double size;

  /// 「+[count]」 칩의 폭(자리 셈용). 기호가 [count]개 이상일 수 있어 가장 큰 수의 폭으로 센다.
  static double widthOf(BuildContext context, {required int count, double size = lineMarkSize}) {
    final side = lineMarkHeight(context, size);
    final painter = TextPainter(
      text: TextSpan(text: '+$count', style: TextStyle(fontFamily: appFontFamily, fontSize: side * 0.5, height: 1, fontWeight: FontWeight.w700)),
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
    final side = lineMarkHeight(context, size);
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
        style: TextStyle(fontFamily: appFontFamily, fontSize: side * 0.5, height: 1, fontWeight: FontWeight.w700, color: tokens.textMuted),
      ),
    );
  }
}
