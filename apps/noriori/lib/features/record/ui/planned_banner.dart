import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/session_providers.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../i18n/strings.g.dart';

/// 지난 예정의 확인 띠 (DESIGN §5.5). 예정으로 적은 기록의 그날이 오면 저절로 탄 기록이 되고, 여기서 한 번만 묻는다.
///
/// 막지 않는다: 탔으면 「그대로 두기」(확인한 날을 설정 하나에 쓸 뿐 기록은 고치지 않는다), 못 탔으면 목록에서 고치거나 지운다.
/// 확인하지 않은 기록으로 새로 얻은 배지는 굳히지 않는다([heldBadgesProvider]).
class PlannedBanner extends ConsumerWidget {
  const PlannedBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pending = ref.watch(pendingGraduatedRidesProvider).value ?? const [];
    if (pending.isEmpty) return const SizedBox.shrink();
    final t = context.t.planned;
    final tokens = context.tokens;
    final tone = tokens.noticeSeason;
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Semantics(
        container: true,
        liveRegion: true,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 6, 6),
          decoration: BoxDecoration(
            color: tone.box,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: tokens.linePlanned),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              NoWidowText(t.bannerTitle(n: pending.length), style: text.labelLarge?.copyWith(color: tone.title)),
              NoWidowText(t.bannerBody, style: text.bodySmall?.copyWith(color: tone.body)),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => ref.read(plannedAckProvider.notifier).acknowledge(ref.read(todayProvider)),
                  child: Text(t.keep),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
