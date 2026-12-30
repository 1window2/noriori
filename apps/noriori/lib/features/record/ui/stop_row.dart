import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:noriori_core/noriori_core.dart' show StationMark;

import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/long_word.dart';
import '../../../app/widgets/pills.dart' show KindTag;
import '../../../app/widgets/tap_semantics.dart';
import '../../../i18n/strings.g.dart';
import 'line_stem.dart';
import 'session_lines.dart' show SideColumn, StationAside, spokenKm;

/// 운행 계통 입력과 열차로 기록의 역 한 줄. 누르면 출발역이나 도착역이 된다.
class PickStopRow extends StatelessWidget {
  const PickStopRow({
    super.key,
    required this.meters,
    this.tag,
    required this.name,
    required this.aside,
    required this.trailing,
    required this.open,
    bool? selectable,
    required this.isFrom,
    required this.isTo,
    required this.mark,
    required this.passing,
    this.skipped = false,
    required this.away,
    required this.above,
    required this.below,
    required this.onTap,
  }) : selectable = selectable ?? open;

  /// 맨 위 역에서의 거리. 하나로 말할 수 없으면 null이고 km를 적지 않는다.
  final int? meters;

  /// 이름 뒤의 정차 방식(「일부 정차」·「승차 전용」).
  final String? tag;
  final String name;

  /// 이름 곁의 일본어 이름·읽기 ([StationAside])
  final String? aside;

  /// 오른쪽 칸의 고정 폭(고른 표시 하나 + km)
  final SideColumn trailing;

  /// 그날 영업하는 역이다. 아니면 폐역의 색이다.
  final bool open;

  /// 지금 고를 수 있다. 영업하지만 고를 수 없는 역(다른 갈래, 반대 방향, 지나는 역)은 이름만 흐리다. 주지 않으면 [open]과 같다.
  final bool selectable;
  final bool isFrom;
  final bool isTo;
  final StationMark mark;

  /// 고른 구간이 지나는 역이다.
  final bool passing;

  /// 고른 길이 서지 않고 지나는 역이다. 이름을 한 단계 작고 흐리게 적는다.
  final bool skipped;
  final int? away;
  final Color? above;
  final Color? below;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final session = context.t.session;
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final end = isFrom || isTo;
    // 역 선택기의 역 줄과 같은 차례로 읽는다. 그날 없는 역(흐린 글자)과 탄 역(원 색)은 색으로만 보이므로 글로 적고,
    // 거리에는 단위를 붙인다 (9회차 점검 A20, 4차 점검 R4B-17)
    final spoken = [
      name,
      if (meters case final at?) spokenKm(context, at / 1000),
      ?tag,
      open ? session.spokenOpen : session.whyClosed,
      if (mark != StationMark.none) session.spokenRidden,
      if (isFrom) session.spokenFrom else if (isTo) session.spokenTo,
    ].join(', ');
    return TapSemantics(
      container: true,
      enabled: selectable,
      selected: end || passing,
      label: spoken,
      onTap: onTap,
      child: InkWell(
      onTap: onTap,
      child: CustomPaint(
        painter: LineNodePainter(
          above: above,
          aboveWidth: 6,
          below: below,
          belowWidth: 6,
          ring: end || passing || mark != StationMark.none
              ? tokens.lineRidden
              : (open ? tokens.text : tokens.textClosed),
          fill: end || mark == StationMark.stepped ? tokens.lineRidden : tokens.surface,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Row(
            spacing: 10,
            children: [
              const SizedBox(width: lineStemColumn - 10),
              Expanded(
                // 긴 로마자 역 이름은 낱말 가운데서 끊지 않게 줄인다. 역 선택기·노선 상세의 역 줄과 같다 (fitLongWord)
                child: LayoutBuilder(builder: (context, box) => Text.rich(
                  TextSpan(children: [
                    TextSpan(text: name),
                    // 역 선택기와 같이 일본어 이름(다른 언어판)·읽기(일본어판)를 이름 뒤에 작게 단다
                    if (aside case final note?)
                      StationAside.span(note, text.bodySmall?.copyWith(color: !open ? tokens.textClosed : (skipped ? tokens.textPassing : tokens.textMuted), fontWeight: FontWeight.w400)),
                    if (tag case final mark?) KindTag.span(mark, color: open ? null : tokens.textClosed),
                  ]),
                  style: fitLongWord(
                    context,
                    name,
                    text.titleMedium?.copyWith(
                      fontSize: skipped ? 14 : null,
                      fontWeight: end ? FontWeight.w700 : FontWeight.w500,
                      color: !open ? tokens.textClosed : (skipped ? tokens.textPassing : (selectable ? tokens.text : tokens.textMuted)),
                    ),
                    box.maxWidth,
                  ),
                )),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 16),
                // 오른쪽 칸은 늘 같은 폭이다. 「출발」·「+N역」이 붙어도 이름 칸이 줄지 않는다.
                // 큰 글자·좁은 폭이라 한 줄에 둘 수 없으면(이름 칸이 절반 아래로 줄면) 고른 표시를 km 위 제 줄에 두고 그 자리를 늘 비워 둔다
                child: Builder(builder: (context) {
                  final room = (MediaQuery.sizeOf(context).width - lineStemColumn - 16) * .5;
                  final pickStyle = text.bodySmall?.copyWith(color: tokens.lineRidden, fontWeight: FontWeight.w700);
                  final pick = end
                      ? Text(isFrom ? session.from : session.to, style: pickStyle)
                      : switch (away) {
                          final count? => Text(session.away(n: count), style: text.bodySmall?.copyWith(color: tokens.textMuted)),
                          _ => null,
                        };
                  final km = Text(
                    meters == null ? '' : (meters! / 1000).toStringAsFixed(1),
                    style: text.bodySmall?.copyWith(
                      color: open ? tokens.textMuted : tokens.textClosed,
                      fontFeatures: tabularFigures,
                    ),
                  );
                  if (trailing.width > room) {
                    return ConstrainedBox(
                      constraints: BoxConstraints(minWidth: math.min(math.max(trailing.label, trailing.km), room)),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          pick ??
                              Visibility(
                                visible: false,
                                maintainSize: true,
                                maintainAnimation: true,
                                maintainState: true,
                                child: Text(session.from, style: pickStyle),
                              ),
                          km,
                        ],
                      ),
                    );
                  }
                  return ConstrainedBox(
                    constraints: BoxConstraints(minWidth: trailing.width),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.end,
                      spacing: 10,
                      children: [?pick, km],
                    ),
                  );
                }),
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }
}
