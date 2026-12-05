import 'package:flutter/material.dart';

/// 요약과 버튼 한 줄. 글자를 키우면 버튼을 다음 줄로 내리고 요약은 그 안에서 스크롤한다.
/// 그래야 저장 단추가 화면 밖으로 밀리지 않고 위의 역 목록도 남는다.
class SummaryActions extends StatelessWidget {
  const SummaryActions({super.key, required this.summary, required this.actions});

  final Widget summary;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.textScalerOf(context).scale(10) <= 13) {
      return Row(spacing: 12, children: [Expanded(child: summary), ...actions]);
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
          spacing: 12,
          runSpacing: 4,
          children: actions,
        ),
      ],
    );
  }
}
