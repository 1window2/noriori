import 'package:flutter/material.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/tap_semantics.dart';
import '../../../i18n/strings.g.dart';
import '../controller/journey_controller.dart';

/// 후보 요약 한 줄 (v1.1.0 경로 후보 설계 §3.3). 1.1.0의 기본 모양은 글자 요약이다: 노선 이름을 「 · 」로 잇고
/// 환승 수·km를 단다. 노선이 많아 두 줄에 안 들어갈 때의 표시 방식과 노선 색·엠블럼은 다음 토의(설계 §10)라,
/// 바뀔 때는 이 위젯 안만 바뀐다. 모델([JourneySummary])은 노선 열·구간 km·환승역·표시 노선·계통 이름을 이미 든다.
class JourneyChoiceTile extends StatelessWidget {
  const JourneyChoiceTile({super.key, required this.view, required this.selected, required this.onTap});

  final JourneyChoiceView view;
  final bool selected;
  final VoidCallback onTap;

  /// 노선 열. 계통으로 갈라야 하는 구간은 「노선(계통)」이다.
  static String linesOf(JourneyChoiceView view) => [
        for (final (i, line) in view.lines.indexed) view.routes[i] == null ? line : '$line(${view.routes[i]})',
      ].join(' · ');

  /// 부제: 「환승 n · 직통 가능 k · ○○ 경유」.
  static String noteOf(Translations t, JourneyChoiceView view) {
    final summary = view.summary;
    return [
      if (summary.alights == 0) t.journey.changesNone else t.journey.changes(n: summary.alights),
      if (summary.throughs > 0) t.journey.throughCount(n: summary.throughs),
      if (view.via != null) t.journey.viaLabel(name: view.via!),
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final summary = view.summary;
    final lines = linesOf(view);
    final km = '${kmLabelOf(summary.meters, estimated: summary.estimated)} km';
    final note = noteOf(t, view);
    return TapSemantics(
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: '$lines, $km, $note',
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 24, 10),
          child: Row(
            spacing: 12,
            children: [
              Icon(selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                  color: selected ? Theme.of(context).colorScheme.primary : tokens.textMuted),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(lines, maxLines: 2, overflow: TextOverflow.ellipsis, style: text.bodyLarge),
                    Text(note, style: text.bodySmall?.copyWith(color: tokens.textMuted)),
                  ],
                ),
              ),
              Text(km, style: text.bodyMedium),
            ],
          ),
        ),
      ),
    );
  }
}
