import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/session_providers.dart';
import '../../../app/widgets/nav_tile.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../i18n/strings.g.dart';
import '../controller/backup_controller.dart';
import '../controller/export_controller.dart';
import 'deleted_screen.dart';
import 'backup_notice_bar.dart' show BackupWarning;
import 'folder_tile.dart';
import 'format.dart';
import 'merge_preview_dialog.dart';
import '../../../app/log.dart';
import '../../../app/widgets/app_bar_title.dart';
import '../../../app/widgets/notice_snack.dart';

/// 백업 파일 내보내기를 가리키는 표. CSV 2종은 [ExportKind]로 가린다.
const _backupFile = 'backup';

/// 백업과 복원 (ARCHITECTURE §2.3 `/settings/data`).
class DataSettingsScreen extends ConsumerWidget {
  const DataSettingsScreen({super.key});

  Future<void> _pick(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final t = context.t.data;
    try {
      final picked = await ref.read(backupControllerProvider.notifier).pick();
      if (picked != null && picked.insideApp) showNotice(messenger, t.insideApp);
    } on Object catch (error) {
      // 기기가 고른 폴더의 권한을 내주지 않았다
      logFailure('백업 폴더 고르기 실패', error);
      showNotice(messenger, t.notice.folderLost);
    }
  }

  /// 눌러서 하는 백업은 결과를 늘 알린다. 바뀐 기록이 없으면 새 파일을 쓰지 않아 화면에 달라지는 것이 없다.
  Future<void> _backup(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final t = context.t.data;
    final started = ref.read(nowProvider)();
    final container = ProviderScope.containerOf(context, listen: false);
    await container.read(backupControllerProvider.notifier).run();
    final BackupState(:failed, :lastAt, :needsMerge) = container.read(backupControllerProvider);
    showNotice(
      messenger,
      switch (failed) {
        true => t.lastFailed,
        // 이 기기에 없는 기록이 폴더에 있으면 그것이 먼저다
        false when needsMerge.isNotEmpty => t.notice.needsMerge,
        // 마지막 백업 시각은 새 파일을 썼을 때만 지금으로 온다
        false when lastAt != null && lastAt >= started => t.backupDone,
        false => t.backupCurrent,
      },
    );
  }

  Future<void> _export(BuildContext context, WidgetRef ref, ExportKind kind) async {
    final messenger = ScaffoldMessenger.of(context);
    final t = context.t.data;
    final plannedText = context.t.planned;
    try {
      await ref.read(exportBusyProvider.notifier).run(kind, () async {
        final done = await ref.read(exportCommandsProvider).export(kind);
        final planned = done.plannedSkipped > 0 ? plannedText.exportSkipped(n: done.plannedSkipped) : null;
        if (done.fellBack) {
          showNotice(messenger, [t.exportedUtf8(name: done.name), ?planned].join(' · '));
        } else if (planned != null) {
          // 노리츠부시는 들어온 행을 모두 탄 기록으로 센다. 호환판에서 뺀 예정 기록의 수를 알린다 (DESIGN §10.3)
          showNotice(messenger, planned);
        }
      });
    } on Object catch (error) {
      logFailure('내보내기 실패', error);
      showNotice(messenger, t.exportFailed);
    }
  }

  Future<void> _share(BuildContext context, WidgetRef ref, Future<void> Function() send) async {
    final messenger = ScaffoldMessenger.of(context);
    final failed = context.t.data.exportFailed;
    try {
      await ref.read(exportBusyProvider.notifier).run(_backupFile, send);
    } on Object catch (error) {
      logFailure('내보내기 실패', error);
      showNotice(messenger, failed);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(backupControllerProvider);
    final t = context.t.data;
    final folder = state.folder;
    final last = state.lastAt;
    // 내보내는 동안에는 세 단추를 끄고 누른 것에 돌림 표시를 둔다 (「지금 백업」과 같은 꼴)
    final exporting = ref.watch(exportBusyProvider);
    Widget? spinner(Object what) =>
        exporting == what ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator()) : null;
    return Scaffold(
      appBar: AppBar(title: AppBarTitle(t.title)),
      body: ListView(
        children: [
          BackupFolderTile(folder: folder, subtitle: folder != null && !folder.granted ? BackupWarning(t.notice.folderLost) : NoticeText(t.folderHint), onTap: () => _pick(context, ref)),
          ListTile(
            title: Text(t.lastBackup),
            subtitle: state.failed ? BackupWarning(t.lastFailed) : null,
            trailing: Text(last == null ? t.never : formatTime(last)),
          ),
          // 기록 파일이 커서 Android 클라우드 백업에 들어가지 않을 수 있다 (ARCHITECTURE §3.7)
          if (ref.watch(osBackupLargeProvider).value ?? false)
            ListTile(leading: const Icon(Icons.info_outline), title: NoticeText(t.osBackupLarge)),
          ListTile(
            title: Text(t.backupNow),
            enabled: folder != null && folder.granted && !state.running,
            trailing: state.running
                ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator())
                : null,
            onTap: () => _backup(context, ref),
          ),
          // 다른 화면으로 가는 줄만 꺾쇠를 단다. 내보내기·지금 백업은 그 자리에서 일한다
          NavTile(
            title: t.restore,
            subtitle: t.restoreHint,
            onTap: () => context.push('/settings/data/restore'),
          ),
          ListTile(
            title: Text(t.exportBackup),
            subtitle: NoticeText(t.exportBackupHint),
            enabled: exporting == null,
            trailing: spinner(_backupFile),
            onTap: () => _share(context, ref, () => ref.read(exportCommandsProvider).exportBackup()),
          ),
          for (final (kind, title, hint) in [
            (ExportKind.compat, t.exportCompat, t.exportCompatHint),
            (ExportKind.full, t.exportFull, t.exportFullHint),
          ])
            ListTile(
              title: NoWidowText(title),
              subtitle: NoticeText(hint),
              enabled: exporting == null,
              trailing: spinner(kind),
              onTap: () => _export(context, ref, kind),
            ),
          // 내보낸 백업 파일을 남에게 보낼 수 있다. 무엇이 들어 있는지 적어 둔다.
          // 왼쪽 선은 위아래 ListTile 글과 맞춘다(테마의 contentPadding)
          Padding(
            padding: _tileTextPadding(context).copyWith(top: 4, bottom: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                NoticeText(t.exportBackupContains, style: Theme.of(context).textTheme.bodySmall),
                // 남에게 보낼 파일은 기기 식별자·가져온 파일 이름이 없는 전체 CSV를 권한다
                NoticeText(t.exportShareHint, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
          const ImportedFilesSection(),
          NavTile(
            title: context.t.importing.title,
            subtitle: context.t.importing.entryHint,
            onTap: () => context.push('/settings/data/import'),
          ),
          const ClosedCopiesSection(),
        ],
      ),
    );
  }
}

/// 닫은 격리 사본 (ARCHITECTURE §3.7). 복원 전용 화면을 닫은 뒤에도
/// [keepDays]일 동안 여기서 기록을 살리거나 내보낼 수 있다. 없으면 아무것도 그리지 않는다.
class ClosedCopiesSection extends ConsumerStatefulWidget {
  const ClosedCopiesSection({super.key});

  @override
  ConsumerState<ClosedCopiesSection> createState() => _ClosedCopiesSectionState();
}

class _ClosedCopiesSectionState extends ConsumerState<ClosedCopiesSection> {
  bool _busy = false;

  /// [failed]는 실패했을 때 알릴 말이다. 없으면 기록만 남긴다(지우지 못한 사본은 목록에 그대로 남는다).
  Future<void> _work(Future<void> Function() job, {String? failed}) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await job();
    } on Object catch (error) {
      logFailure('격리 사본 작업 실패', error);
      if (failed != null) showNotice(messenger, failed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _export(QuarantineCopy copy) {
    final messenger = ScaffoldMessenger.of(context);
    final t = context.t.data;
    return _work(
      () async {
        final count = await ref.read(backupControllerProvider.notifier).exportCopies([copy]);
        showNotice(messenger, t.exported(n: count));
      },
      failed: t.exportFailed,
    );
  }

  Future<void> _delete(QuarantineCopy copy, String name) => _work(() async {
        if (!await confirmDeleteForever(context, name) || !mounted) return;
        ref.read(backupControllerProvider.notifier).deleteClosedCopy(copy);
      });

  @override
  Widget build(BuildContext context) {
    final copies = ref.watch(closedCopiesProvider);
    if (copies.isEmpty) return const SizedBox.shrink();
    final t = context.t.data;
    final folder = ref.watch(backupControllerProvider).folder;
    final writable = folder != null && folder.granted;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: 1),
        KeptHeader(title: t.closedCopies, hint: t.closedCopiesHint(days: keepDays)),
        for (final copy in copies)
          () {
            // 닫은 시각을 모르면(표식을 쓰기 전에 닫은 사본) 격리한 시각을 적는다
            final at = copy.closedAt ?? copy.quarantinedAt;
            final name = at == null ? copy.name : formatTime(at);
            return KeptTile(
              title: name,
              subtitle: copy.files.map((f) => f.uri.pathSegments.last).join(', '),
              actions: [
                (t.salvageShort, _busy ? null : () => _work(() => salvageWithPreview(context, [copy]))),
                (t.exportShort, _busy || !writable ? null : () => _export(copy)),
              ],
              onDelete: _busy ? null : () => _delete(copy, name),
            );
          }(),
      ],
    );
  }
}

/// ListTile 글의 좌우 여백. 테마에 없으면 ListTile 기본값(시작 16·끝 24, Material 3)이다
EdgeInsets _tileTextPadding(BuildContext context) =>
    (ListTileTheme.of(context).contentPadding ?? const EdgeInsetsDirectional.only(start: 16, end: 24))
        .resolve(Directionality.of(context));
