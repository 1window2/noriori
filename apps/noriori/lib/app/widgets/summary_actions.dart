import 'package:flutter/material.dart';

/// 요약과 버튼 한 줄. 글자를 키우면 버튼을 다음 줄로 내리고 요약은 그 안에서 스크롤한다.
/// 그래야 저장 단추가 화면 밖으로 밀리지 않고 위의 역 목록도 남는다.
class SummaryActions extends StatelessWidget {
  const SummaryActions({super.key, required this.summary, required this.actions, this.actionSpacing = 12});

  final Widget summary;
  final List<Widget> actions;

  /// 단추끼리의 틈. 요약과 단추 사이는 늘 12다. 기록 저장 줄은 좁혀 요약(긴 영어 역 이름)에 자리를 더 준다
  final double actionSpacing;

  /// 요약 옆 「취소」 같은 짧은 글 단추. 기본(최소 폭 64, 좌우 12)보다 좁고 누름 높이는 44를 지킨다
  static final ButtonStyle compactText = TextButton.styleFrom(
    padding: const EdgeInsets.symmetric(horizontal: 8),
    minimumSize: const Size(48, 44),
  );

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.textScalerOf(context).scale(10) <= 13) {
      return Row(
        children: [
          Expanded(child: summary),
          if (actions.isNotEmpty) ...[
            const SizedBox(width: 12),
            Row(mainAxisSize: MainAxisSize.min, spacing: actionSpacing, children: actions),
          ],
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.16),
          child: SingleChildScrollView(child: summary),
        ),
        // 단추가 한 줄에 다 들어가면 오른쪽에 붙인 한 줄이고, 글이 길어 넘치면 다음 줄로 내린다
        Wrap(
          alignment: WrapAlignment.end,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: actionSpacing,
          runSpacing: 4,
          children: actions,
        ),
      ],
    );
  }
}
