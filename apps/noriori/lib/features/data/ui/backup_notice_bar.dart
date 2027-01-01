import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/map_floating.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../i18n/strings.g.dart';
import '../controller/backup_controller.dart';

/// 지도 홈의 백업 안내. 백업은 기록을 보장하는 유일한 수단이라 조용히 실패하지 않는다.
///
/// 지도 위의 다른 판과 같은 틀이고, 꺾쇠는 눌러서 백업 화면으로 간다는 표시다. 백업이 멈춘 상태(실패, 폴더를 잃음)는 운휴 안내와 같은 누런 색과 경고 그림이다.
class BackupNoticeBar extends ConsumerWidget {
  const BackupNoticeBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notice = ref.watch(backupNoticeProvider);
    if (notice == null) return const SizedBox.shrink();
    final t = context.t.data.notice;
    final message = switch (notice) {
      BackupNotice.needsMerge => t.needsMerge,
      BackupNotice.failed => t.failed,
      BackupNotice.folderLost => t.folderLost,
      BackupNotice.unreadable => t.unreadable,
      BackupNotice.stale => t.stale,
      BackupNotice.noFolder => t.noFolder,
    };
    final tokens = context.tokens;
    final warning = notice == BackupNotice.failed || notice == BackupNotice.folderLost ? tokens.noticeSuspended : null;
    // 위 카드(연도·도도부현 범례)와 같은 틈을 스스로 위에 둔다. 안내가 없으면 틈도 없다
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: MapFloating(
        color: warning?.box,
        edge: warning?.bracket,
        child: Material(
          type: MaterialType.transparency,
          child: Semantics(
            button: true,
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => context.push('/settings/data'),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(warning == null ? Icons.info_outline : Icons.warning_amber_rounded, size: 18, color: warning?.title ?? tokens.textMuted),
                      const SizedBox(width: 8),
                      Flexible(child: NoticeText(message, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: warning?.title))),
                      const SizedBox(width: 4),
                      Icon(Icons.chevron_right, size: 20, color: warning?.body ?? tokens.textMuted),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 데이터 화면의 줄 아래에 적는 백업 경고. 지도의 안내와 같은 색과 그림이다.
class BackupWarning extends StatelessWidget {
  const BackupWarning(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    final tone = context.tokens.noticeSuspended;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: DecoratedBox(
        decoration: BoxDecoration(color: tone.box, borderRadius: BorderRadius.circular(8), border: Border.all(color: tone.bracket)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              Icon(Icons.warning_amber_rounded, size: 16, color: tone.title),
              Flexible(child: NoticeText(message, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: tone.title))),
            ],
          ),
        ),
      ),
    );
  }
}
