import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// 한국어 조사 「으로/로」를 붙인다. 받침이 없거나 ㄹ 받침이면 「로」, 한글로 끝나지 않으면 「(으)로」
String withKoreanRo(String name) {
  final code = name.isEmpty ? 0 : name.codeUnitAt(name.length - 1);
  if (code < 0xAC00 || code > 0xD7A3) return '$name(으)로';
  final tail = (code - 0xAC00) % 28;
  return '$name${tail == 0 || tail == 8 ? '로' : '으로'}';
}

/// 한국어판에서 이름 뒤 방향 조사(로/으로)까지 붙인 이름(신주쿠역으로·니가타로). 다른 언어는 이름 그대로
String koDirectional(BuildContext context, String name) =>
    name.isEmpty || Localizations.localeOf(context).languageCode != 'ko' ? name : withKoreanRo(name);

/// 화면 읽기에 넘기는 글. 화면 줄바꿈용 폭 없는 이음표(U+2060)를 빼고 줄 안 바뀌는 빈칸(U+00A0)을 보통 빈칸으로 바꾼다.
/// [noWidow]·[keepNames] 등으로 묶은 글이 읽기 글에 섞여도 낱말이 끊겨 읽히지 않게 한 곳에서 거른다 (13회차)
String spoken(String text) => text.replaceAll('\u2060', '').replaceAll('\u00A0', ' ');

/// 한국어 안내 문단을 낱말 단위로만 줄바꿈한다(「기기 식별자」가 「기 / 기」로 갈리지 않게, 시뮬레이터 화면 점검 S10 2026-12-16).
/// 낱말 안 글자 사이에 폭 없는 이음표(U+2060)를 넣고, 낱말 앞 가운뎃점 「·」은 앞 낱말에 붙여 줄머리에 오지 않게 한다.
/// 한국어 글에만 쓴다(빈칸이 없는 일본어는 한 덩어리가 된다). 짧은 낱말로 된 안내 문단에만 쓴다
String keepKoreanWords(String text) => _bindLatin(text)
      .split(' ')
      .map((word) => word.runes.map(String.fromCharCode).join('\u2060'))
      .join(' ')
      .replaceAll(' ·', '\u00A0·');

/// [keepNames]가 줄을 바꿔도 되는 자리: 빈칸 뒤, 붙여 쓴 가운뎃점 뒤, 붙여 쓴 여는 괄호 앞, 두 역 이름을 잇는 「~」 뒤
final _nameBreak = RegExp(r'(?<= )|(?<=·)(?! )|(?<=[^ \u00A0])(?=\()|(?<=[~～])(?=[가-힣])');
final _hangul = RegExp(r'[가-힣]');

/// 노선·역 이름이 이어지는 한국어 보조 글(환승 줄, 역·계통 고르기의 둘째 줄)을 이름의 마디에서만 접는다(「토자/이선」「교토에키마/에」「메/이코선」
/// 방지, 2026-12-25). 마디는 [_nameBreak]이고, 「·」과 「외 3」의 수는 앞에 붙인다. 한 마디가 줄보다 길 때만 글자 사이에서 끊긴다.
/// 한국어 이름이 없어 일본어로 남은 마디는 [kinsoku]만 지킨다. 역 이름 하나를 크게 적는 줄은 [NoWidowText]다
String keepNames(String text) => _bindLatin(text)
    .replaceAll(' ·', '\u00A0·')
    .replaceAll(RegExp(r'(?<=외) (?=\d)'), '\u00A0')
    .split(_nameBreak)
    .map((piece) => _hangul.hasMatch(piece) ? piece.trimRight().runes.map(String.fromCharCode).join('\u2060') + (piece.endsWith(' ') ? ' ' : '') : kinsoku(piece))
    .join();

/// 화면 언어에 맞춘 [keepNames]. 한국어가 아니면 [noWidow]다
String namesOf(BuildContext context, String text) =>
    Localizations.maybeLocaleOf(context)?.languageCode == 'ko' ? keepNames(text) : noWidow(text);

/// 이름이 이어지는 보조 글([namesOf]). 화면 읽기에는 묶음 표식이 없는 원래 글을 넘긴다
class NamesText extends StatelessWidget {
  const NamesText(this.text, {super.key, this.style, this.maxLines, this.overflow});

  final String text;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;

  @override
  Widget build(BuildContext context) =>
      Text(namesOf(context, text), style: style, maxLines: maxLines, overflow: overflow, semanticsLabel: spoken(text));
}

/// 이어 적는 이름 앞의 이음 부호.
enum NameJoint {
  /// 「 · 」. 줄이 바뀌는 자리면 적지 않는다
  dot,

  /// 붙여 쓴 「·」(같은 역의 같은 회사 노선 「아리마선·고베 고속선」). 앞 이름과 한 덩어리라 덩어리가 한 줄보다 길 때만 여기서 바뀌고, 그때는 적지 않는다
  tight,

  /// 「 › 」(이어지는 노선). 뜻이 있어 줄이 바뀌어도 남긴다: 앞줄 끝에 들면 거기, 아니면 새 줄 머리다
  arrow,
}

/// 이어 적는 이름 하나와 그 색([nameLines]). 맨 앞 이름의 [joint]는 쓰지 않는다.
final class NameItem {
  const NameItem(this.text, {this.color, this.joint = NameJoint.dot});

  final String text;

  /// 글자색(폐선색 등). null이면 바탕 글꼴의 색이다
  final Color? color;
  final NameJoint joint;
}

/// [nameLines]가 나눈 한 줄의 글 조각. 글에는 묶음 표식이 들어 있다
typedef NameSpan = ({String text, Color? color});

/// 이어 적는 이름들을 [width]에 드는 줄로 나눈다. 줄은 이름 사이에서만 바뀌고, 바뀌는 자리의 가운뎃점은 적지 않는다: 줄 끝이나 줄머리에 점만 남지
/// 않는다. 한 줄보다 긴 이름은 한 줄에 혼자 두고 [namesOf]로 접는다. 이름의 색은 그대로 두고 가운뎃점은 [dotColor]다.
List<List<NameSpan>> nameLines(BuildContext context, List<NameItem> items, TextStyle? style, double width, {Color? dotColor}) {
  NameSpan shown(NameItem item) => (text: namesOf(context, item.text), color: item.color);
  // 덩어리를 한 줄에 이은 조각들. [inner]면 맨 앞 이음 부호도 적는다
  List<NameSpan> joined(List<NameItem> group, {required bool inner}) => [
        for (final (i, item) in group.indexed) ...[
          if (i > 0 || inner)
            switch (item.joint) {
              NameJoint.dot => (text: '\u00A0· ', color: dotColor),
              NameJoint.tight => (text: '·', color: item.color),
              NameJoint.arrow => (text: '\u00A0› ', color: item.color),
            },
          shown(item),
        ],
      ];
  bool fits(List<NameSpan> line) => textWidth(context, line.map((span) => span.text).join(), style) <= width;

  final lines = <List<NameSpan>>[];
  void add(List<NameItem> group) {
    if (lines.isNotEmpty) {
      final longer = [...lines.last, ...joined(group, inner: true)];
      if (fits(longer)) {
        lines.last = longer;
        return;
      }
    }
    if (group.length > 1 && !fits(joined(group, inner: false))) {
      for (final item in group) {
        add([item]);
      }
      return;
    }
    if (lines.isEmpty || group.first.joint != NameJoint.arrow) {
      lines.add(joined(group, inner: false));
      return;
    }
    final arrow = (text: '\u00A0›', color: group.first.color);
    if (fits([...lines.last, arrow])) {
      lines.last.add(arrow);
      lines.add(joined(group, inner: false));
    } else {
      lines.add([(text: '› ', color: group.first.color), ...joined(group, inner: false)]);
    }
  }

  var group = <NameItem>[];
  for (final item in items) {
    if (group.isNotEmpty && item.joint != NameJoint.tight) {
      add(group);
      group = [];
    }
    group.add(item);
  }
  if (group.isNotEmpty) add(group);
  return lines;
}

/// 가운뎃점으로 이어 적는 이름들(「JR 동일본 · 게이오」). 줄은 [nameLines]로 나눈다. 화면 읽기는 줄을 나누지 않은 글이다
class NameList extends StatelessWidget {
  NameList(List<String> names, {super.key, this.style})
      : items = [for (final name in names) NameItem(name)],
        dotColor = null,
        semanticsLabel = names.join(' · ');

  /// 이름마다 색이 다르거나 이음 부호가 섞인 목록. 화면 읽기의 글([semanticsLabel])은 부르는 쪽이 준다
  const NameList.items(this.items, {super.key, this.style, this.dotColor, required this.semanticsLabel});

  final List<NameItem> items;
  final TextStyle? style;

  /// 가운뎃점의 색. null이면 바탕 글꼴의 색이다
  final Color? dotColor;
  final String semanticsLabel;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final full = DefaultTextStyle.of(context).style.merge(style);
        final lines = nameLines(context, items, full, box.maxWidth, dotColor: dotColor);
        return Text.rich(
          TextSpan(children: [
            for (final (i, line) in lines.indexed) ...[
              if (i > 0) const TextSpan(text: '\n'),
              for (final span in line) TextSpan(text: span.text, style: span.color == null ? null : TextStyle(color: span.color)),
            ],
          ]),
          style: style,
          semanticsLabel: spoken(semanticsLabel),
        );
      });
}

/// 일본어 줄머리 금칙: 작은 가나·장음·닫는 부호 앞에서는 줄을 바꾸지 않는다(「たばたしんごうじ|ょう」 금지, 5회차 2026-11-26).
/// 줄 안에서는 여전히 글자가 차는 대로 끊고(사용자 결정 2026-11-16), 금칙 글자만 앞 글자에 붙인다. 글자 사이에 폭 없는 이음표(U+2060)를 넣는다
final _kinsokuHead = RegExp(r'(?=[ぁぃぅぇぉっゃゅょゎゕゖァィゥェォッャュョヮヵヶㇰ-ㇿー々ゝゞヽヾ・·、。，．）」』】〕〉》！？])');
String kinsoku(String s) => s.replaceAll(_kinsokuHead, '\u2060');

/// 한글·가나·한자. 이 글자가 하나도 없는 문단(영어)은 글자 대신 낱말 단위로 끝을 묶는다([_bindLastWord])
final _cjk = RegExp(r'[\u1100-\u11FF\u3040-\u30FF\u3130-\u318F\u31F0-\u31FF\u3400-\u4DBF\u4E00-\u9FFF\uAC00-\uD7A3\uF900-\uFAFF]');

/// 수 바로 뒤의 한글·가나·한자(「3역」「+3駅」「1968년」의 단위)
final _counter = RegExp(r'(?<=\d)(?=[\u3040-\u30FF\u3400-\u4DBF\u4E00-\u9FFF\uAC00-\uD7A3])');
final _letter = RegExp(r'[\p{L}\p{N}]', unicode: true);

/// 영어 수와 단위(「12.3 km」「3 stops」, 추정 거리 「12.3? km」). 사이 빈칸을 줄 안 바뀌는 빈칸으로 바꾼다
final _latinUnit = RegExp(r'(\d\??)[ \u00A0]+(km|stops?)\b');

/// 영어 날짜(「Dec 18, 2026」「Dec 2026」). 달·날·해 사이의 빈칸을 줄 안 바뀌는 빈칸으로 바꾼다
final _latinDate = RegExp(r'\b(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec) (?:(\d{1,2},) )?(\d{4})\b');

/// 수와 단위, 영어 날짜 안의 빈칸을 묶는다
String _bindLatin(String text) => text
    .replaceAllMapped(_latinUnit, (m) => '${m[1]}\u00A0${m[2]}')
    .replaceAllMapped(_latinDate, (m) => [m[1], ?m[2], m[3]].join('\u00A0'));

/// 「1-chome」「2- chome」. 붙임표 뒤에서 줄이 바뀌지 않게 한다
final _chome = RegExp(r'(\d)-[ \u00A0]*(chome)\b', caseSensitive: false);

/// 「0% → 40%」처럼 화살표로 잇는 두 수. 화살표 앞뒤에서 줄이 바뀌지 않게 한다
final _arrowPair = RegExp(r'(\d%?)([ \u00A0]*)→([ \u00A0]*)(?=[+\-]?\d)');

/// 영어 문단 끝에서 묶는 마지막 낱말의 최대 길이와 두 낱말 덩어리의 최대 길이. 더 길면 좁은 칸·큰 글자에서
/// 덩어리가 줄보다 넓어져 낱말 가운데서 끊길 수 있어 묶지 않는다(「Suspended 2011~」는 그대로 두 줄로 접힌다)
const _latinWordMax = 5;
const _latinTailMax = 14;

/// 여러 줄로 접힐 수 있는 화면 글. 마지막 줄에 한 글자(영어는 한 낱말)만 남지 않게 한다(「도쿄메트로 치요다/선」「신하마마츠(구) 3/역」, 10회차 화면 순회 F4 2026-12-07).
/// 한국어·일본어는 줄 안에서 여전히 글자가 차는 대로 끊는다(낱말 단위 줄바꿈 아님, 사용자 결정 2026-11-16. 이름이 이어지는 한국어 보조 글은 [keepNames]). 바꾸는 것은 다음뿐이다:
/// 일본어 줄머리 금칙([kinsoku], 가운뎃점 「·」 포함), 수와 단위(「3역」「3駅」「3 km」「3 stops」「1-chome」「0% → 40%」)와 영어 날짜(「Dec 18, 2026」)를 붙이기,
/// 문단마다 마지막 두 글자와 그 뒤 닫는 괄호·부호를 붙이기(한글·가나·한자 없는 문단은 마지막 두 낱말 사이 빈칸을 묶기, 둘이 짧을 때만).
/// 붙이는 자리에는 폭 없는 이음표(U+2060)를 넣고 사이 빈칸은 줄 안 바뀌는 빈칸으로 바꾼다. 글 폭은 그대로다.
/// 화면에 그리는 글에만 쓰고, 읽기 글(spoken)·비교 열쇠에는 원래 글을 쓴다
String noWidow(String text) {
  final bound = kinsoku(_bindLatin(text))
      .replaceAll(_counter, '\u2060')
      .replaceAllMapped(_chome, (m) => '${m[1]}-\u2060${m[2]}')
      .replaceAllMapped(_arrowPair, (m) => '${m[1]}${_glue(m[2]!)}→${_glue(m[3]!)}');
  return bound.split('\n').map((line) => _cjk.hasMatch(line) ? _bindTail(line) : _bindLastWord(line)).join('\n');
}

/// 일본어 글머리에 오는 전각 여는 괄호·따옴표
const _openers = '（「『【〔〈《［｛“‘〘〖';

/// 글머리(맨 앞 줄바꿈 바로 뒤 포함)의 전각 여는 괄호를 반각 폭(OpenType `halt`)으로 그린 글 조각.
/// 전각 여는 괄호는 글자 칸 왼쪽 반이 비어 「（臨）鹿島サッカースタジアム」이 다른 역 이름보다 반 글자 들어가 보였다(13회차).
/// 글자는 그대로이고 그 한 글자의 폭만 바꾼다. 이름 뒤에 이어 붙는 글(앞에 빈칸이 있는 글)은 줄머리가 아니라 그대로다.
/// 해당 없으면 보통 [TextSpan]이다. 판·DB의 글은 바꾸지 않는다
TextSpan japaneseTextSpan(String text, {TextStyle? style, Locale? locale}) {
  final at = text.startsWith('\n') ? 1 : 0;
  if (text.length <= at || !_openers.contains(text[at])) return TextSpan(text: text, style: style, locale: locale);
  return TextSpan(
    style: style,
    locale: locale,
    children: [
      if (at > 0) TextSpan(text: text.substring(0, at)),
      TextSpan(text: text[at], style: TextStyle(fontFeatures: [...?style?.fontFeatures, const FontFeature.enable('halt')])),
      TextSpan(text: text.substring(at + 1)),
    ],
  );
}

/// [noWidow]로 묶어 그리는 글. 화면 읽기에는 이음표(U+2060)·줄 안 바뀌는 빈칸을 거른 글([spoken])을 넘긴다.
/// `Text(noWidow(...))`는 묶음 표식이 읽기 글에 그대로 섞여 낱말이 끊겨 읽혔다(찾기 결과·출발역 선택 안내·요약, 13회차 재검증).
/// 화면 글은 모두 이 위젯으로 그린다(시험이 `Text(noWidow(`를 쓴 곳이 없는지 본다)
class NoWidowText extends StatelessWidget {
  const NoWidowText(this.text, {super.key, this.style, this.textAlign, this.locale, this.maxLines, this.overflow, this.softWrap, this.textWidthBasis, this.semanticsLabel, this.japanese = false});

  /// 일본어 글이다. 글머리의 전각 여는 괄호를 반각 폭으로 그린다([japaneseTextSpan])
  final bool japanese;

  /// 묶기 전 글.
  final String text;
  final TextStyle? style;
  final TextAlign? textAlign;
  final Locale? locale;
  final int? maxLines;
  final TextOverflow? overflow;
  final bool? softWrap;

  /// 줄이 바뀐 글의 폭을 무엇으로 잡는가. 주지 않으면 쓸 수 있는 폭 전체다.
  final TextWidthBasis? textWidthBasis;

  /// 글과 다르게 읽을 말. 주지 않으면 [text]를 읽는다.
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final shown = noWidow(text);
    // 글머리 괄호가 없으면 전과 같은 보통 글이다
    final span = japanese ? japaneseTextSpan(shown, style: style, locale: locale) : null;
    if (span != null && span.children != null) {
      return Text.rich(
        span,
        textAlign: textAlign,
        maxLines: maxLines,
        overflow: overflow,
        softWrap: softWrap,
        textWidthBasis: textWidthBasis,
        semanticsLabel: semanticsLabel ?? spoken(shown),
      );
    }
    return Text(
      shown,
      style: style,
      textAlign: textAlign,
      locale: locale,
      maxLines: maxLines,
      overflow: overflow,
      softWrap: softWrap,
      textWidthBasis: textWidthBasis,
      semanticsLabel: semanticsLabel ?? spoken(shown),
    );
  }
}

/// 짧은 안내 글(설명 줄·창의 본문·빈 화면의 말). 한국어는 낱말 단위로([keepKoreanWords]), 그 밖은 끝줄에 한 글자만 남지 않게
/// ([noWidow]) 접는다(「휴지통에 30일 보 / 관」·「나중에 수정한 쪽 유 / 지」 방지). 이름처럼 글자가 차는 대로 끊는 글에는 [NoWidowText]를 쓴다.
/// 화면 읽기에는 묶음 표식이 없는 원래 글을 넘긴다.
class NoticeText extends StatelessWidget {
  const NoticeText(this.text, {super.key, this.style, this.textAlign});

  final String text;
  final TextStyle? style;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) => Text(
        Localizations.maybeLocaleOf(context)?.languageCode == 'ko' ? keepKoreanWords(text) : noWidow(text),
        style: style,
        textAlign: textAlign,
        semanticsLabel: spoken(text),
      );
}

/// [width] 안에 [maxLines]줄까지 접는 짧은 이름(수집 칸처럼 좁은 자리). 한국어 이름의 모든 낱말이 한 줄에 들고 줄 수도 넘지 않으면 낱말
/// 단위로 접고(「미나미아소 철도 타 / 카모리선」 방지), 아니면 [noWidowWithin]이다(영어의 묶은 마지막 두 낱말이 칸보다 넓어 「Yamanote Li / ne」가 되지 않게)
String nameWithin(BuildContext context, String name, TextStyle? style, double width, {required int maxLines}) {
  if (Localizations.maybeLocaleOf(context)?.languageCode != 'ko' || !name.contains(' ')) return noWidowWithin(context, name, style, width);
  if (name.split(' ').any((word) => textWidth(context, word, style) > width)) return noWidowWithin(context, name, style, width);
  final words = keepKoreanWords(name);
  return textLines(context, words, style, width) <= maxLines ? words : noWidowWithin(context, name, style, width);
}

/// 사이 빈칸은 줄 안 바뀌는 빈칸으로, 빈칸이 없으면 폭 없는 이음표로
String _glue(String space) => space.isEmpty ? '\u2060' : '\u00A0' * space.length;

/// 영어 문단의 마지막 두 낱말을 묶는다. 마지막 낱말이 짧을 때만이고, 둘이 합쳐 [_latinTailMax]자보다 길면 그대로다(큰 덩어리가 좁은 폭을 넘지 않게)
String _bindLastWord(String line) {
  final trimmed = line.trimRight();
  final space = trimmed.lastIndexOf(' ');
  if (space <= 0) return line;
  final before = trimmed.lastIndexOf(RegExp('[ \u00A0]'), space - 1);
  final pair = trimmed.substring(before + 1).replaceAll('\u2060', '');
  final last = trimmed.substring(space + 1).replaceAll('\u2060', '');
  if (pair.length > _latinTailMax || last.length > _latinWordMax || !_letter.hasMatch(last)) return line;
  return '${line.substring(0, space)}\u00A0${line.substring(space + 1)}';
}

/// 문단의 마지막 두 글자(글자·숫자)부터 끝까지를 한 덩어리로 묶는다. 둘 사이의 빈칸·괄호·부호도 함께다
String _bindTail(String line) {
  final chars = line.runes.toList();
  bool letter(int c) => _letter.hasMatch(String.fromCharCode(c));
  var last = chars.length - 1;
  while (last >= 0 && !letter(chars[last])) {
    last--;
  }
  var prev = last - 1;
  while (prev >= 0 && !letter(chars[prev])) {
    prev--;
  }
  if (prev < 0) return line;
  final tail = [
    for (final c in chars.skip(prev))
      if (c != 0x2060) c == 0x20 ? 0xA0 : c,
  ];
  return String.fromCharCodes(chars.take(prev)) + tail.map(String.fromCharCode).join('\u2060');
}

/// 이름 뒤 괄호(다른 이름 역). 영어는 앞을 띄우고(「Atsuta Line (Atsuta-ekimae)」), 한국어는 붙인다 (10회차 화면 순회 F8 2026-12-07).
/// 일본어는 전각 괄호다(「南海本線（堺）」). 일본어 역 이름 안의 「（旧）」와 반각이 섞여 「(堺（旧）)」로 보이던 것 (10-2회차 C5)
String parenthesized(BuildContext context, String inner) => parenText(inner, Localizations.maybeLocaleOf(context)?.languageCode);

/// [parenthesized]의 글 규칙. 언어 코드만으로 정한다
String parenText(String inner, String? languageCode) => inner.isEmpty
    ? ''
    : switch (languageCode) {
        'en' => ' ($inner)',
        'ja' => '（$inner）',
        _ => '($inner)',
      };

/// 화면에 그려질 글꼴. 굵은 텍스트 접근성 설정(iOS 「볼드체 텍스트」)이 켜져 있으면 [Text]처럼 굵게 바꾼다.
/// 재는 글꼴이 그리는 글꼴보다 가늘면 잰 폭이 모자라 끝 글자가 잘렸다(「443.8 k…」, 13회차 실기기)
TextStyle? drawnStyle(BuildContext context, TextStyle? style) =>
    MediaQuery.boldTextOf(context) ? (style ?? const TextStyle()).merge(const TextStyle(fontWeight: FontWeight.bold)) : style;

/// 화면과 같은 글꼴·배율로 [width] 안에 접었을 때의 줄 수
int textLines(BuildContext context, String text, TextStyle? style, double width) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: drawnStyle(context, style)),
    textDirection: TextDirection.ltr,
    textScaler: MediaQuery.textScalerOf(context),
    locale: Localizations.maybeLocaleOf(context),
  )..layout(maxWidth: width);
  final lines = painter.computeLineMetrics().length;
  painter.dispose();
  return lines < 1 ? 1 : lines;
}

/// 화면과 같은 글꼴·배율로 [width] 안에 접었을 때 가장 긴 줄의 폭
double longestLineWidth(BuildContext context, String text, TextStyle? style, double width) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: drawnStyle(context, style)),
    textDirection: TextDirection.ltr,
    textScaler: MediaQuery.textScalerOf(context),
    locale: Localizations.maybeLocaleOf(context),
    textWidthBasis: TextWidthBasis.longestLine,
  )..layout(maxWidth: width);
  final longest = painter.width;
  painter.dispose();
  return longest;
}

/// 화면과 같은 글꼴·배율로 잰 한 줄 글의 폭
double textWidth(BuildContext context, String text, TextStyle? style) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: drawnStyle(context, style)),
    textDirection: TextDirection.ltr,
    textScaler: MediaQuery.textScalerOf(context),
    // 글자 언어를 넣어야 화면과 같은 글꼴로 잰다
    locale: Localizations.maybeLocaleOf(context),
    maxLines: 1,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

/// 화면과 같은 글꼴·배율로 잰 한 줄의 높이
double textHeight(BuildContext context, TextStyle? style) {
  final painter = TextPainter(
    text: TextSpan(text: '역', style: drawnStyle(context, style)),
    textDirection: TextDirection.ltr,
    textScaler: MediaQuery.textScalerOf(context),
    locale: Localizations.maybeLocaleOf(context),
    maxLines: 1,
  )..layout();
  final height = painter.height;
  painter.dispose();
  return height;
}

/// [width]에 여러 줄로 접을 글의 [noWidow]. 영어의 마지막 두 낱말은 묶은 덩어리가 [width]보다 넓으면 묶지 않는다
/// (묶으면 「Yamanote Lin/e」처럼 낱말 가운데서 끊긴다)
String noWidowWithin(BuildContext context, String text, TextStyle? style, double width) {
  final bound = noWidow(text);
  return !_cjk.hasMatch(text) && longestPieceWidth(context, bound, style) > width ? text : bound;
}

/// [text]에서 줄을 바꾸면 안 되는 가장 긴 조각의 폭. 조각은 빈칸과 붙임표에서 갈린 낱말이다([noWidow]로 묶은 자리는 갈리지 않는다).
/// 한글·가나·한자가 든 글은 통째로 한 조각이고, [letters]를 주면 그 글자 수까지만 센다(긴 역 이름은 글자 사이에서 접어도 된다)
double longestPieceWidth(BuildContext context, String text, TextStyle? style, {int? letters}) {
  if (_cjk.hasMatch(text)) {
    final runes = text.runes;
    return textWidth(context, letters == null || runes.length <= letters ? text : String.fromCharCodes(runes.take(letters)), style);
  }
  return text.split(RegExp(r'[ \n]+|(?<=[-‐–](?!\u2060))')).map((word) => textWidth(context, word, style)).fold(0.0, math.max);
}
