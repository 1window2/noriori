import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../i18n/strings.g.dart';
import '../controller/backup_controller.dart';
import '../controller/export_controller.dart';
import 'deleted_screen.dart';
import 'format.dart';
import '../../../app/log.dart';

/// 백업 파일 내보내기를 가리키는 표. CSV 2종은 [ExportKind]로 가린다.
const _backupFile = 'backup';

/// 백업과 복원 (ARCHITECTURE §2.3 `/settings/data`).
class DataSettingsScreen extends ConsumerWidget {
  const DataSettingsScreen({super.key});

  Future<void> _pick(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final t = context.t.data;
    final picked = await ref.read(backupControllerProvider.notifier).pick();
    if (picked != null && picked.insideApp) {
      messenger.showSnackBar(SnackBar(content: Text(t.insideApp)));
    }
  }

  Future<void> _export(BuildContext context, WidgetRef ref, ExportKind kind) async {
    final messenger = ScaffoldMessenger.of(context);
    final t = context.t.data;
    try {
      await ref.read(exportBusyProvider.notifier).run(kind, () async {
        final done = await ref.read(exportCommandsProvider).export(kind);
        if (done.fellBack) messenger.showSnackBar(SnackBar(content: Text(t.exportedUtf8(name: done.name))));
      });
    } on Object catch (error) {
      logFailure('내보내기 실패', error);
      messenger.showSnackBar(SnackBar(content: Text(t.exportFailed)));
    }
  }

  Future<void> _share(BuildContext context, WidgetRef ref, Future<void> Function() send) async {
    final messenger = ScaffoldMessenger.of(context);
    final failed = context.t.data.exportFailed;
    try {
      await ref.read(exportBusyProvider.notifier).run(_backupFile, send);
    } on Object catch (error) {
      logFailure('내보내기 실패', error);
      messenger.showSnackBar(SnackBar(content: Text(failed)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(backupControllerProvider);
    final controller = ref.read(backupControllerProvider.notifier);
    final t = context.t.data;
    final folder = state.folder;
    final last = state.lastAt;
    // 내보내는 동안에는 세 단추를 끄고 누른 것에 돌림 표시를 둔다 (「지금 백업」과 같은 꼴)
    final exporting = ref.watch(exportBusyProvider);
    Widget? spinner(Object what) =>
        exporting == what ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator()) : null;
    return Scaffold(
      appBar: AppBar(title: Text(t.title)),
      body: ListView(
        children: [
          ListTile(
            title: Text(t.folder),
            subtitle: Text(t.folderHint),
            trailing: Text(folder == null ? t.folderNone : folder.name),
            onTap: () => _pick(context, ref),
          ),
          ListTile(
            title: Text(t.lastBackup),
            subtitle: state.failed ? Text(t.lastFailed) : null,
            trailing: Text(last == null ? t.never : formatTime(last)),
          ),
          // 기록 파일이 커서 Android 클라우드 백업에 들어가지 않을 수 있다 (ARCHITECTURE §3.7)
          if (ref.watch(osBackupLargeProvider).value ?? false)
            ListTile(leading: const Icon(Icons.info_outline), title: Text(t.osBackupLarge)),
          ListTile(
            title: Text(t.backupNow),
            enabled: folder != null && folder.granted && !state.running,
            trailing: state.running
                ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator())
                : null,
            onTap: controller.run,
          ),
          ListTile(
            title: Text(t.restore),
            subtitle: Text(t.restoreHint),
            onTap: () => context.push('/settings/data/restore'),
          ),
          ListTile(
            title: Text(t.exportBackup),
            subtitle: Text(t.exportBackupHint),
            enabled: exporting == null,
            trailing: spinner(_backupFile),
            onTap: () => _share(context, ref, () => ref.read(exportCommandsProvider).exportBackup()),
          ),
          for (final (kind, title, hint) in [
            (ExportKind.compat, t.exportCompat, t.exportCompatHint),
            (ExportKind.full, t.exportFull, t.exportFullHint),
          ])
            ListTile(
              title: Text(title),
              subtitle: Text(hint),
              enabled: exporting == null,
              trailing: spinner(kind),
              onTap: () => _export(context, ref, kind),
            ),
          const ImportedFilesSection(),
          ListTile(
            title: Text(context.t.importing.title),
            subtitle: Text(context.t.importing.entryHint),
            onTap: () => context.push('/settings/data/import'),
          ),
        ],
      ),
    );
  }
}
