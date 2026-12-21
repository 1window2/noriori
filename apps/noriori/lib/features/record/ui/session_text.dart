// 노선 선택기 줄의 글·날짜·글꼴 도우미. 위젯 없이 글과 스타일만 만든다. session_lines.dart가 공개 도우미를 다시 내보낸다.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/date_text.dart';
import '../../../app/theme/tokens.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../i18n/strings.g.dart';

/// 날짜 원문의 해 네 자리.
String? yearOfRaw(String? raw) => raw?.substring(0, 4);

/// `~1985`, `1987~`. 이관 뒤 폐지된 노선은 `1989~2006`이다 (DESIGN §8.1).
String? linkYearTail(BuildContext context, SelectorLink link, {required bool gone, bool chained = false, bool suspended = false}) {
  final t = context.t.session.state;
  // 상대 노선 칸이 운휴로 끊긴 연결은 끝난 해가 아니라 운휴 중이다 (10회차 G1 kanto_3-007)
  if (suspended) return context.t.session.suspendedSection;
  final end = link.validToHi;
  final from = yearOfRaw(link.validFromLo);
  if (end != null && end != DateSpan.maxDate && gone) {
    final year = yearOfRaw(end) ?? '?';
    return chained && from != null ? t.span(from: from, to: year) : t.until(year: year);
  }
  return gone && from != null ? t.since(year: from) : null;
}

/// 분기 줄의 읽기 글. 끝 이름이 없으면 빈 이름을 끼우지 않는다(「오쿠라선,  분기」「branch to 」로 읽히던 것, 13회차)
String spokenBranchLabel(Translations t, String line, String? next) => next == null || next.isEmpty
    ? t.session.spokenBranchNoEnd(line: line)
    : t.session.spokenBranch(line: line, next: next);

/// km를 단위와 함께 읽는 글(「12.3킬로미터」). 역 줄·열람 전용 역 줄·운행 계통 역 줄이 함께 쓴다
String spokenKm(BuildContext context, num km) => context.t.session.spokenKm(km: km.toStringAsFixed(1));

/// 열람 전용 역·노선의 끝난 해 꼬리표 `~1968`. 해가 비어 있으면 모르는 해라 역 줄과 같이 `~?`다(`~`만 남기지 않는다).
String untilYearText(BuildContext context, String year) => context.t.session.state.until(year: year.isEmpty ? '?' : year);

/// 폐지 구간의 한 줄. 연도를 모르면 낱말만 적는다.
String closedNote(BuildContext context, String year) {
  final t = context.t.session;
  return year == '?' ? t.closedUnknown : t.closedSection(year: year);
}

/// 이관 날짜를 화면 언어의 날짜 꼴로 적는다(한국어·일본어 `2024.3.16`, 영어 `Mar 16, 2024`). 모르는 자리는 뺀다
String handDateText(Translations t, String raw) {
  final parts = raw.split('-');
  final known = <String>[parts.first];
  for (final part in parts.skip(1)) {
    final n = int.tryParse(part);
    if (n == null || n < 1 || n > (known.length == 1 ? 12 : 31)) break;
    known.add(part);
  }
  return int.tryParse(known.first) == null && !known.first.contains('X') ? handDate(raw) : dateText(t, known.join('-'));
}

/// `2024-03-16` → `2024.3.16`. 모르는 자리는 뺀다. 이설 기간 칩처럼 언어와 상관없이 짧게 적는 자리에 쓴다
String handDate(String raw) {
  final parts = raw.split('-');
  final out = <String>[parts[0]];
  for (final part in parts.skip(1)) {
    final n = int.tryParse(part);
    if (n == null) break;
    out.add('$n');
  }
  return out.join('.');
}

/// 이름을 낱말로 나눈다. 빈칸 말고도 로마자와 한글·가나·한자가 바뀌는 자리에서 나눈다(「Osaka Metro御堂筋線」 → Osaka, Metro, 御堂筋線)
final _word = RegExp(r"[A-Za-z0-9&.'’\-]+|[^\sA-Za-z0-9&.'’\-]+");

/// [first]와 낱말 단위로 겹치는 앞부분(회사 앞머리)을 뗀다. 남는 것이 없으면 그대로다.
/// 여러 낱말 앞머리는 통째로 뗀다. 「Osaka Metro四つ橋線」은 「Osaka」만 떼어 「Metro四つ橋線」이 되던 것을 「四つ橋線」으로 (화면 순회)
String withoutSharedPrefix(String name, String first) {
  final a = _word.allMatches(name).toList();
  final b = [for (final m in _word.allMatches(first)) m[0]];
  var n = 0;
  while (n < a.length && n < b.length && a[n][0] == b[n]) {
    n++;
  }
  return n == 0 || n == a.length ? name : name.substring(a[n].start);
}

/// 기록할 수 없는 폐역 줄과 열람 전용 역 줄의 이름은 같은 글자다. 예전에는 역 줄 16px·열람 전용 줄 14px로 갈려
/// 한 노선 일람에서 폐역 글씨 크기가 제각각이었다 (西鉄 甘木線 将軍梅前·富安, 사용자 지적 2026-11-18)
TextStyle? closedNameStyle(TextTheme text, AppTokens tokens) =>
    text.titleMedium?.copyWith(fontWeight: FontWeight.w400, color: tokens.textClosed);

final _hangul = RegExp(r'[\uAC00-\uD7A3\u3131-\u318E]');
final _kanjiKana = RegExp(r'[\u3040-\u30FF\u3400-\u9FFF]');

/// 한국어·영어 이름이 없어 일본어 표기 그대로 보이는 이름은 일본어 글꼴 모양으로 그린다. 앱 글꼴(Pretendard)에 한자가 없어
/// 로캘 없이 그리면 시스템 대체 글꼴(중국어 모양)이 골라져 한글 이름보다 크고 모양이 다르다 (2026-11-18)
Locale? japaneseOnlyLocale({required String name0}) =>
    _kanjiKana.hasMatch(name0) && !_hangul.hasMatch(name0) ? const Locale('ja') : null;

/// 일본어 글자(일본어로만 보이는 이름, 이름 옆 일본어·읽기)는 한 일본어 글꼴로, 한글과 같아 보이는 크기로 그린다.
/// 앱 글꼴 Pretendard에는 한국 표준 한자(KS X 1001)만 있어, 競·馬·場·前은 Pretendard 한자(한글과 같은 크기, 약 0.87em)로,
/// 将·国·蛍 같은 일본 신자체는 시스템 일본어 글꼴(1em)로 섞여 그려졌다. 그래서 같은 일본어 이름인 競馬場前과 将軍梅前의 크기가 달랐다
/// (西鉄 甘木線, 사용자 지적 2026-11-18: 일본어만 있는 이름은 한국어 역 이름과 같은 크기). 줄 높이는 원래 글자와 같게 두어 줄기 정렬이 그대로다
const _jaScale = 0.875;
TextStyle? japaneseStyle(TextStyle? base) {
  if (base == null) return null;
  final size = base.fontSize ?? 14;
  return base.copyWith(
    fontFamily: 'Hiragino Sans',
    fontFamilyFallback: const ['Hiragino Kaku Gothic ProN', 'Noto Sans CJK JP', 'Noto Sans JP'],
    fontSize: size * _jaScale,
    height: (base.height ?? 1.3) / _jaScale,
  );
}

/// 오른쪽 묶음 칸의 글 하나. [pick]은 고른 표시(「출발」·「도착」·「+N역」)다
typedef SideItem = ({String label, TextStyle? style, TextAlign? align, bool pick});

/// 줄들의 km 글 가운데 가장 긴 것(숫자는 고정 폭이라 글 길이가 곧 폭이다). 같은 줄 목록이면 다시 세지 않는다
String longestKmLabel(List<SelectorRow> rows) => _longestKm[rows] ??= () {
      var longest = '0.0';
      for (final row in rows) {
        final km = row.kmCum;
        final label = km == null ? '?' : '${km.toStringAsFixed(1)}${row.kmEstimated ? '?' : ''}';
        if (label.length > longest.length) longest = label;
      }
      return longest;
    }();

final _longestKm = Expando<String>();

/// 오른쪽 묶음 칸([Wrap], 오른쪽 맞춤)의 폭. Wrap과 같은 규칙으로 줄을 나눠 가장 긴 줄의 폭을 잰다. 글 하나는 [max]를 넘지 않는다
double sideWrapWidth(BuildContext context, List<SideItem> items, double max, {required double spacing}) {
  var widest = 0.0;
  double? run;
  for (final item in items) {
    final width = math.min(textWidth(context, noWidow(item.label), item.style).ceilToDouble(), max);
    if (run != null && run + spacing + width > max) {
      widest = math.max(widest, run);
      run = width;
    } else {
      run = run == null ? width : run + spacing + width;
    }
  }
  return math.max(widest, run ?? 0);
}

/// [tail]이 [head] 마지막 줄의 남은 자리에 통째로 들어가는가. 화면과 같은 글자 배율로 잰다.
bool fitsAfterLastLine(BuildContext context, InlineSpan head, InlineSpan tail, double width, {double extra = 0}) {
  TextPainter paint(InlineSpan span, double max) => TextPainter(
        text: span,
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        locale: Localizations.maybeLocaleOf(context),
      )..layout(maxWidth: max);
  final first = paint(head, width);
  final lines = first.computeLineMetrics();
  final used = (lines.isEmpty ? 0.0 : lines.last.width) + extra;
  first.dispose();
  final second = paint(tail, double.infinity);
  final need = second.width;
  second.dispose();
  return used + need <= width;
}
