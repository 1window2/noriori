import 'package:flutter/material.dart';

import '../../../app/transfer_word.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../i18n/strings.g.dart';
import '../controller/journey_display.dart';

/// 걸어서 갈아타는 표시: 점선과 작은 화살촉. 같은 모양의 글자(U+21E2)는 앱 글꼴에 없어 기기마다 다르게 나오거나 깨지므로 직접 그린다.
/// 크기는 글자 크기 [fontSize]를 따른다.
class WalkMark extends StatelessWidget {
  const WalkMark({super.key, required this.fontSize, required this.color});

  final double fontSize;
  final Color color;

  static Size sizeOf(double fontSize) => Size(fontSize * 0.82, fontSize * 0.36);

  @override
  Widget build(BuildContext context) => CustomPaint(size: sizeOf(fontSize), painter: _WalkMarkPainter(color));
}

class _WalkMarkPainter extends CustomPainter {
  const _WalkMarkPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    final middle = size.height / 2;
    final em = size.width / 0.82;
    for (final x in const [0.065, 0.275, 0.485]) {
      canvas.drawCircle(Offset(x * em, middle), 0.062 * em, paint);
    }
    canvas.drawPath(
        Path()
          ..moveTo(0.63 * em, 0)
          ..lineTo(size.width, middle)
          ..lineTo(0.63 * em, size.height)
          ..close(),
        paint);
  }

  @override
  bool shouldRepaint(_WalkMarkPainter old) => old.color != color;
}

/// 갈아타는 자리의 이름([StopTitle])을 그리는 글 조각. [tall]이면 두 줄로 나눈다: 이름이 둘이면 표시 뒤에서 끊는다. [style]은 크기가 정해진 글꼴이어야 한다.
TextSpan stopTitleSpan(StopTitle title, {required TextStyle style, Color? color, bool tall = false}) {
  final name = tall && title.next == null ? noWidow(title.name) : title.name;
  if (!title.walk) return TextSpan(text: name, style: style);
  return TextSpan(style: style, children: [
    TextSpan(text: '$name '),
    WidgetSpan(
      alignment: PlaceholderAlignment.middle,
      style: style,
      child: WalkMark(fontSize: _sizeOf(style), color: color ?? style.color ?? const Color(0xFF000000)),
    ),
    if (title.next case final next?) TextSpan(text: '${tall ? '\n' : ' '}$next'),
  ]);
}

/// 고른 역의 이름. 타거나 내린 역과 이름이 같으면 회사 이름을 붙인다(「삿포로(JR 홋카이도)」).
String endName(BuildContext context, EndWalkView end) => '${end.name}${parenthesized(context, end.operator ?? '')}';

/// 출발([entry])이나 도착에서 걷는 자리의 이름(「삿포로 ⇢ 삿포로(JR 홋카이도)」).
StopTitle endTitle(BuildContext context, EndWalkView end, {required bool entry}) =>
    StopTitle.end(end.kind, entry ? endName(context, end) : end.rail, entry ? end.rail : endName(context, end));

/// 후보 목록의 사슬에 적는 갈아타는 자리의 이름. 걸어 간 역의 이름이 같게 보이면 가르는 말을 붙여 둘 다 적는다(「신삿포로 ⇢ 신삿포로(JR 홋카이도)」).
/// 사슬은 뒤에 「›」가 이어져, 이름을 한 번만 적으면 걷는 표시가 가리키는 곳이 비어 보인다.
StopTitle chainTitle(BuildContext context, ChainStop stop) => switch (stop.twin) {
      final twin? when stop.mark == StopMark.walk => StopTitle.change(stop.transfer, stop.name, '${twin.name}${parenthesized(context, twin.apart)}'),
      _ => stop.title,
    };

/// 부제에 적는 끝에서 걷기(「도착 간접환승」).
List<String> endNotes(BuildContext context, EndWalks ends) => [
      if (ends.entry case final entry?) context.t.journey.walkStart(kind: transferWord(context, entry.kind)),
      if (ends.exit case final exit?) context.t.journey.walkEnd(kind: transferWord(context, exit.kind)),
    ];

double _sizeOf(TextStyle style) => style.fontSize ?? kDefaultFontSize;

/// 화면과 같은 조각으로 잰다. 표시의 자리도 그리는 크기 그대로 넣는다.
T _measure<T>(BuildContext context, StopTitle title, TextStyle? style, double width, bool tall, T Function(TextPainter) read) {
  final drawn = drawnStyle(context, style) ?? const TextStyle();
  final scaler = MediaQuery.textScalerOf(context);
  final painter = TextPainter(
    text: stopTitleSpan(title, style: drawn, tall: tall),
    textDirection: TextDirection.ltr,
    textScaler: scaler,
    locale: Localizations.maybeLocaleOf(context),
  );
  if (title.walk) {
    painter.setPlaceholderDimensions([
      PlaceholderDimensions(size: WalkMark.sizeOf(scaler.scale(_sizeOf(drawn))), alignment: PlaceholderAlignment.middle),
    ]);
  }
  painter.layout(maxWidth: width);
  final out = read(painter);
  painter.dispose();
  return out;
}

/// [title]을 그린 폭. [tall]이면 나뉜 두 줄 가운데 넓은 쪽이다.
double stopTitleWidth(BuildContext context, StopTitle title, TextStyle? style, {bool tall = false}) =>
    _measure(context, title, style, double.infinity, tall, (painter) => painter.width);

/// 두 줄 꼴의 [title]을 [width] 안에 접었을 때의 줄 수.
int stopTitleLines(BuildContext context, StopTitle title, TextStyle? style, double width) =>
    _measure(context, title, style, width, true, (painter) => painter.computeLineMetrics().length);

/// 화면 읽기에 넘기는 이름(「산노미야, 간접환승」). [sayKind]가 거짓이면 옆의 글이 갈래를 읽는 자리다.
String spokenTitle(BuildContext context, StopTitle title, {bool sayKind = true}) => [
      [title.name, ?title.next].join(' → '),
      if (title.kind case final kind? when title.walk && sayKind) transferWord(context, kind),
    ].join(', ');

/// 갈아타는 자리의 이름. 걷는 표시만 [color]로 그린다. [color]가 null이면 글자색 그대로다.
class WalkText extends StatelessWidget {
  const WalkText(this.title,
      {super.key, this.style, this.color, this.maxLines, this.overflow, this.textAlign, this.tall = false, this.sayKind = true});

  final StopTitle title;
  final TextStyle? style;
  final Color? color;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextAlign? textAlign;

  /// 두 줄로 나눈다([stopTitleSpan]).
  final bool tall;

  /// 화면 읽기가 환승의 갈래를 읽는다([spokenTitle]).
  final bool sayKind;

  @override
  Widget build(BuildContext context) => Text.rich(
        stopTitleSpan(title, style: DefaultTextStyle.of(context).style.merge(style), color: color, tall: tall),
        style: style,
        maxLines: maxLines,
        overflow: overflow,
        textAlign: textAlign,
        semanticsLabel: spokenTitle(context, title, sayKind: sayKind),
      );
}
