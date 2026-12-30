import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/text_rules.dart';
import 'emblem_art.dart';
import 'line_mark.dart';

// 역 번호 표시 (DESIGN §8.4). 네 꼴이고 어느 것인지는 번호와 기호가 정한다.
// - A 이은 꼴: 기호 그림 + 숫자. 테두리·바탕을 두르지 않는다. JR西日本의 JR-A31은 [A] 뒤에 작고 흐린 JR-와 굵은 A31을 붙인다.
//   기호 그림이 늘 맨 왼쪽이라 번호가 없는 노선의 기호와 한 세로줄에 선다.
// - B 색 네모: 기호가 없거나 기호와 이어 그릴 수 없는 번호. 노선 색 네모 + 회사가 적는 글자 그대로. 네모가 기호와 같은 크기라 숫자가 다른 줄과 한 세로줄에 선다.
// - C 기호만: 번호가 없는 노선의 기호. 줄표로 빈 번호를 적지 않고, 견본 번호 00이 든 그림도 쓰지 않는다. 기호도 없으면 노선 색 네모만 선다.
// - D 옛 번호: 점선 테두리 안의 글자. 지금 기호로 보이지 않게 그림은 쓰지 않는다.

/// 자리마다의 기호 높이(글자 배율 1일 때).
abstract final class NumberSize {
  /// 머리글에 한 줄로 다 들 때.
  static const header = 24.0;

  /// 노선 줄과 계통 줄.
  static const row = 22.0;

  /// 머리글에서 여러 줄로 나눌 때.
  static const headerGrid = 20.0;

  /// 간접환승.
  static const transfer = 18.0;
}

/// 번호 [number]와 기호 [mark]로 그릴 꼴.
enum NumberForm { combined, tile, symbol, former }

class StationNumberMark extends StatelessWidget {
  const StationNumberMark({
    super.key,
    this.number,
    this.mark,
    this.color,
    this.former = false,
    this.until,
    this.size = NumberSize.row,
    this.label,
  });

  /// 역 번호. 없으면 기호만이다.
  final StationNumber? number;

  /// 번호의 주인(노선·운행 계통)의 기호. 번호와 기호가 맞지 않으면 부르는 쪽이 주지 않는다(core `numberMark`).
  final RouteMark? mark;

  /// 노선 색 `0xRRGGBB`.
  final int? color;

  /// 지금 쓰지 않는 번호.
  final bool former;

  /// 옛 번호를 마지막으로 쓴 해(`~YYYY`에 넣는 글). 알 때만이다.
  final String? until;
  final double size;

  /// 화면 읽기 글(「야마노테선, 역 번호 JY17」). 없으면 읽지 않는다: 곁의 줄이 한 덩이로 읽는 자리다.
  final String? label;

  /// 크기만 다른 같은 표시.
  StationNumberMark sized(double size) => StationNumberMark(number: number, mark: mark, color: color, former: former, until: until, size: size, label: label);

  /// 색 네모의 모서리 반지름(높이의 배수). JR東日本 기호의 바깥 꼴과 같다.
  static const tileRadius = 0.10;

  /// 번호 없이 기호만 그릴 때의 기호. 견본 번호가 든 그림(TB 00)은 역 번호로 읽히므로 번호 칸 없는 짝을 쓰고, 그 짝이 앱에 없으면 null이다(글자 배지로 내려간다).
  /// 어느 그림에 견본 번호가 들었는지는 팩이 안다: 그런 그림에는 언제나 짝([LineEmblem.combineVector])이 있다(`tools/emblems.py --check`가 지킨다).
  static LineEmblem? unnumbered(LineEmblem? emblem) => emblem?.combineVector == null ? emblem : numbered(emblem!);

  /// 번호와 이어 그릴 때의 기호. 번호 칸 없는 짝이 있어야 하는데 앱에 없으면 null이다(색 네모로 내려간다).
  static LineEmblem? numbered(LineEmblem emblem) {
    if (emblem.show == EmblemShow.common) return emblem;
    final vector = emblem.numberVector;
    if (vector == null) return null;
    // 앱보다 새 팩이 가리키는 그림이 없으면 00이 든 그림으로 내려가지 않는다
    if (emblem.combineVector != null && EmblemArts.instance.ready.value && EmblemArts.instance[vector] == null) return null;
    if (emblem.combineVector == null) return emblem;
    return LineEmblem(
      id: emblem.id,
      show: EmblemShow.vector,
      vector: vector,
      aspect: emblem.aspect,
      rim: emblem.rim,
      clear: emblem.clear,
      minSize: emblem.minSize,
    );
  }

  static NumberForm formOf(BuildContext context, {StationNumber? number, RouteMark? mark, bool former = false, double size = NumberSize.row}) {
    if (number == null) return NumberForm.symbol;
    if (former) return NumberForm.former;
    if (mark?.code == null) return NumberForm.tile;
    final emblem = mark!.emblem;
    if (emblem == null) return NumberForm.combined;
    final art = numbered(emblem);
    // 가장 작은 높이에 못 미쳐 색 칩으로 줄어들 그림이면 번호의 기호로 읽히지 않는다
    if (art == null || art.show != EmblemShow.common && lineMarkHeight(context, size) < art.minSize - 0.01) return NumberForm.tile;
    return NumberForm.combined;
  }

  NumberForm _form(BuildContext context) => formOf(context, number: number, mark: mark, former: former, size: size);

  static TextStyle _digits(BuildContext context, double side) => TextStyle(
        fontFamily: appFontFamily,
        fontSize: side * 5 / 6,
        height: 1,
        fontWeight: FontWeight.w700,
        color: context.tokens.text,
        fontFeatures: tabularFigures,
        letterSpacing: 0,
      );

  /// 기호 앞에 글자가 더 붙는 번호([StationNumber.lead])의 두 토막. 회사가 적는 글자를 모두 적되 덧글자는 작고 흐리게, 기호와 숫자는 옆 회사의 숫자와
  /// 무게가 맞게 조금 작고 좁게 쓴다.
  static TextStyle _lead(BuildContext context, double side) => _tight(context, side * 0.50, context.tokens.textMuted);
  static TextStyle _leadCode(BuildContext context, double side) => _tight(context, side * 0.76, context.tokens.text);

  static TextStyle _tight(BuildContext context, double size, Color color) =>
      _digits(context, size).copyWith(fontSize: size, color: color, letterSpacing: size * -0.04);

  /// 기호 그림 뒤에 적는 토막들. 덧글자가 없으면 숫자 하나다.
  static List<(String, TextStyle)> _pieces(BuildContext context, StationNumber number, double side) {
    if (number.lead == null) return [(number.body, _digits(context, side))];
    final code = '${number.symbol ?? ''}${number.body}';
    return [(number.text.substring(0, number.text.length - code.length), _lead(context, side)), (code, _leadCode(context, side))];
  }

  static TextStyle _formerStyle(BuildContext context, double side) => TextStyle(
        fontFamily: appFontFamily,
        fontSize: MediaQuery.textScalerOf(context).scale(14),
        height: 1,
        fontWeight: FontWeight.w500,
        color: context.tokens.textMuted,
        fontFeatures: tabularFigures,
        letterSpacing: 0,
      );

  static double _gap(BuildContext context, LineEmblem? emblem, double size) =>
      math.max(lineMarkHeight(context, size) * 0.2, LineMark.gapBeside(context, emblem, 0, size: size));

  static double _measure(BuildContext context, String text, TextStyle style) {
    final painter = TextPainter(
      // 굵은 텍스트 설정이면 굵게 그려진다. 같은 꼴로 재야 폭이 모자라지 않는다
      text: TextSpan(text: text, style: drawnStyle(context, style)),
      textDirection: TextDirection.ltr,
      locale: Localizations.maybeLocaleOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width.ceilToDouble();
  }

  static TextStyle? _untilStyle(BuildContext context) =>
      Theme.of(context).textTheme.bodySmall?.copyWith(color: context.tokens.textMuted, fontFeatures: tabularFigures);

  /// 그릴 너비. 노선 줄의 첫 칸과 머리글의 칸 폭을 가장 넓은 번호에 맞출 때 쓴다. 옛 번호의 해([until])는 주어졌을 때만 더한다.
  static double widthOf(BuildContext context, {StationNumber? number, RouteMark? mark, bool former = false, String? until, double size = NumberSize.row}) {
    final side = lineMarkHeight(context, size);
    switch (formOf(context, number: number, mark: mark, former: former, size: size)) {
      case NumberForm.symbol:
        if (!LineMark.marked(mark?.code, mark?.emblem)) return side;
        return LineMark.widthOf(context, code: mark!.code, shape: mark.shape, emblem: unnumbered(mark.emblem), size: size);
      case NumberForm.tile:
        return side + _gap(context, null, size) + _measure(context, number!.text, _digits(context, side));
      case NumberForm.former:
        return _measure(context, number!.text, _formerStyle(context, side)) + 12 + (until == null ? 0 : 6 + textWidth(context, until, _untilStyle(context)).ceilToDouble());
      case NumberForm.combined:
        final emblem = mark!.emblem == null ? null : numbered(mark.emblem!);
        return LineMark.widthOf(context, code: mark.code, shape: mark.shape, emblem: emblem, size: size) +
            _gap(context, emblem, size) +
            [for (final (text, style) in _pieces(context, number!, side)) _measure(context, text, style)].fold(0, (sum, width) => sum + width);
    }
  }

  @override
  Widget build(BuildContext context) {
    final label = this.label;
    final body = ExcludeSemantics(
      // 기호 그림을 다 읽기 전에는 번호 없는 그림이 앱에 있는지 모른다. 읽히면 다시 고른다
      child: ListenableBuilder(listenable: EmblemArts.instance.ready, builder: (context, _) => _body(context)),
    );
    return label == null ? body : Semantics(label: spoken(label), child: body);
  }

  /// 노선 색으로 채운 네모. 기호와 같은 자리를 차지한다. 어두운 화면에서는 기호처럼 바깥에 흰 띠를 두르고([emblemRim]), 밝은 화면에서는 바탕에 묻히는
  /// 색에만 안쪽 테두리를 긋는다.
  Widget _tile(BuildContext context, double side) {
    final fill = colorOfHex(color) ?? routeNeutral(context, 0);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final edge = dark ? null : edgeFor(fill, context.tokens);
    return Container(
      width: side,
      height: side,
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(side * tileRadius),
        border: edge == null ? null : Border.all(color: edge),
        boxShadow: dark ? [BoxShadow(color: Colors.white, spreadRadius: side / 2 * emblemRim)] : null,
      ),
    );
  }

  Widget _body(BuildContext context) {
    final tokens = context.tokens;
    final side = lineMarkHeight(context, size);
    Widget digits(String text) => Text(text, style: _digits(context, side), textScaler: TextScaler.noScaling, maxLines: 1, softWrap: false);
    switch (_form(context)) {
      case NumberForm.symbol:
        final mark = this.mark;
        if (!LineMark.marked(mark?.code, mark?.emblem)) return _tile(context, side);
        return LineMark(code: mark!.code, shape: mark.shape, emblem: unnumbered(mark.emblem), color: color, size: size);
      case NumberForm.combined:
        final mark = this.mark!;
        final emblem = mark.emblem == null ? null : numbered(mark.emblem!);
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            LineMark(code: mark.code, shape: mark.shape, emblem: emblem, color: color, size: size),
            SizedBox(width: _gap(context, emblem, size)),
            for (final (text, style) in _pieces(context, number!, side)) Text(text, style: style, textScaler: TextScaler.noScaling, maxLines: 1, softWrap: false),
          ],
        );
      case NumberForm.tile:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _tile(context, side),
            SizedBox(width: _gap(context, null, size)),
            digits(number!.text),
          ],
        );
      case NumberForm.former:
        final plate = CustomPaint(
          painter: _DashedPlatePainter(tokens.textClosed),
          child: Container(
            height: side - 4,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            alignment: Alignment.center,
            child: Text(number!.text, style: _formerStyle(context, side), textScaler: TextScaler.noScaling, maxLines: 1, softWrap: false),
          ),
        );
        final until = this.until;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IntrinsicWidth(child: plate),
            if (until != null) ...[
              const SizedBox(width: 6),
              Text(until, style: _untilStyle(context)),
            ],
          ],
        );
    }
  }
}

/// 옛 번호의 점선 테두리(1dp, 모서리 4).
class _DashedPlatePainter extends CustomPainter {
  const _DashedPlatePainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || size.shortestSide < 1) return;
    final outline = Path()..addRRect(RRect.fromRectAndRadius((Offset.zero & size).deflate(0.5), const Radius.circular(4)));
    final pen = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final metric in outline.computeMetrics()) {
      for (var at = 0.0; at < metric.length; at += 6) {
        canvas.drawPath(metric.extractPath(at, math.min(at + 3.5, metric.length)), pen);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedPlatePainter old) => old.color != color;
}
