import 'package:flutter/material.dart';

import 'lead_trail_row.dart';

/// 요약과 버튼 한 줄. 요약은 버튼이 쓰고 남은 폭에서 줄을 바꾼다. 남는 폭이 너무 좁으면 버튼을 다음 줄 끝으로 내린다([LeadTrailRow]).
class SummaryActions extends StatelessWidget {
  const SummaryActions({super.key, required this.summary, required this.actions, this.actionSpacing = 12, this.minSummary = _minSummary});

  final Widget summary;
  final List<Widget> actions;

  /// 단추끼리의 틈. 요약과 단추 사이는 늘 12다. 기록 저장 줄은 좁혀 요약(긴 영어 역 이름)에 자리를 더 준다
  final double actionSpacing;

  /// 단추 옆에 둘 때 요약에 남아야 하는 폭. 여러 줄로 접히는 긴 요약이면 크게 준다: 좁은 칸에 5~6줄로 접히지 않고 단추가 다음 줄로 내려간다
  final double minSummary;

  /// 요약 옆 「취소」 같은 짧은 글 단추. 기본(최소 폭 64, 좌우 12)보다 좁고 누름 높이는 44를 지킨다
  static final ButtonStyle compactText = TextButton.styleFrom(
    padding: const EdgeInsets.symmetric(horizontal: 8),
    minimumSize: const Size(48, 44),
  );

  /// 짧은 요약의 [minSummary](기본 크기 네 글자). 좁은 화면이나 긴 번역에서 이보다 좁아지면 단추를 다음 줄로 내린다
  static const double _minSummary = 60;

  @override
  Widget build(BuildContext context) => actions.isEmpty
      ? summary
      : LeadTrailRow(
          minLead: minSummary + 12,
          lead: Padding(padding: const EdgeInsetsDirectional.only(end: 12), child: summary),
          trail: Wrap(
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final (i, action) in actions.indexed) Padding(padding: EdgeInsetsDirectional.only(start: i == 0 ? 0 : actionSpacing), child: action),
            ],
          ),
        );
}
