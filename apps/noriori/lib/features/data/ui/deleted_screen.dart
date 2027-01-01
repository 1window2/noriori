import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/shown_name.dart';
import '../../../app/widgets/nav_tile.dart';
import '../../../app/date_text.dart';
import '../../../app/widgets/app_bar_title.dart';
import '../../../app/widgets/load_error.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../app/widgets/undo_snack.dart';
import '../../../i18n/strings.g.dart';
import '../controller/deleted_controller.dart';
import '../../../app/widgets/guarded_write.dart';
import '../../../app/widgets/notice_snack.dart';

/// 삭제한 기록 (DESIGN §8.2). 5초가 지난 뒤의 복구는 여기서 한다.
class DeletedScreen extends ConsumerWidget {
  const DeletedScreen({super.key});

  Future<void> _restore(BuildContext context, WidgetRef ref, UserRecord record) async {
    final t = context.t.deleted;
    final messenger = ScaffoldMessenger.of(context);
    final commands = ref.read(deletedCommandsProvider);
    final undo = context.t.record.undo;
    await guardWrite(messenger, () async {
      final (:change, :outside) = await commands.restoreChecked(record);
      if (context.mounted) ref.invalidate(deletedRecordsProvider);
      showUndoSnack(
        messenger,
        message: outside ? t.restoredOutside : t.restored,
        undoLabel: undo,
        onUndo: () => commands.undo(change),
      );
    });
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.deleted;
    final records = ref.watch(deletedRecordsProvider);
    final names = ref.watch(deletedNamesProvider);
    return Scaffold(
      appBar: AppBar(title: AppBarTitle(t.title)),
      body: switch (records) {
        AsyncValue(hasValue: true, value: final list?) when list.isEmpty => Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  NoticeText(t.empty),
                  NoticeText(
                    t.keep(days: restoreDays),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
        // 저장된 이름이 스친 뒤 지금 언어로 바뀌지 않게 이름을 기다린다. 이름을 못 읽으면 저장된 이름이다
        AsyncValue(hasValue: true) when names.isLoading && !names.hasValue => const Center(child: CircularProgressIndicator()),
        // 맨 위 한 줄은 되살릴 수 있는 기간이다. 기간이 지난 기록은 이 목록에 없다 (ARCHITECTURE §3.4)
        AsyncValue(hasValue: true, value: final list?) => ListView.separated(
            itemCount: list.length + 1,
            separatorBuilder: (context, index) => const Divider(height: 1),
            itemBuilder: (context, index) {
              if (index == 0) {
                return Padding(
                  padding: const EdgeInsets.fromLTRB(pageGutter, 12, pageGutter, 12),
                  child: NoticeText(t.keep(days: restoreDays), style: Theme.of(context).textTheme.bodySmall),
                );
              }
              final record = list[index - 1];
              final name = names.value?[record.id];
              final (title, parts) = switch (record) {
                Ride(:final legs, :final dateInput) => (
                    legs.isEmpty ? '' : name?.lines.first ?? legs.first.shownLine,
                    [
                      if (legs.isNotEmpty) '${name?.from ?? legs.first.shownFrom} → ${name?.to ?? legs.last.shownTo}',
                      if (dateInput != null) dateText(context.t, dateInput),
                    ],
                  ),
                Visit(:final nodeId, :final nodeLabel, :final dateInput) => (
                    name?.from ?? savedName(nodeLabel, nodeId.value),
                    [context.t.record.view.visits, if (dateInput != null) dateText(context.t, dateInput)],
                  ),
                _ => ('', const <String>[]),
              };
              return ListTile(
                title: NoWidowText(title),
                subtitle: NoWidowText(parts.join(' · ')),
                trailing: TextButton(
                  onPressed: () => _restore(context, ref, record),
                  child: Text(t.restore),
                ),
              );
            },
          ),
        AsyncValue(hasError: true, :final error) => LoadError(error, onRetry: () => ref.invalidate(deletedRecordsProvider)),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}

/// 가져온 파일 전체를 한 번에 지운다. 되돌릴 수 있지만 한 번에 지우는 양이 커서 먼저 묻는다 (DESIGN §8.2).
class ImportedFilesSection extends ConsumerWidget {
  const ImportedFilesSection({super.key});

  Future<void> _delete(BuildContext context, WidgetRef ref, String file, List<Ride> rides) async {
    final t = context.t.deleted;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(t.fileDeleteTitle(n: rides.length)),
        content: NoticeText(t.fileDeleteBody(file: file, days: restoreDays)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(t.fileDeleteCancel)),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: Text(t.fileDeleteConfirm),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final commands = ref.read(deletedCommandsProvider);
    final undo = context.t.record.undo;
    await guardWrite(messenger, () async {
      final change = await commands.deleteAll(rides);
      showUndoSnack(messenger, message: t.fileDeleted(n: rides.length), undoLabel: undo, onUndo: () => commands.undo(change));
    }, failed: context.t.confirmDelete.failed);
  }

  /// 파일의 기록을 양 끝 승하차로 바꾼다 (DESIGN §10.2 일괄 바꾸기). 되돌릴 수 있다.
  Future<void> _alight(BuildContext context, WidgetRef ref, List<Ride> rides) async {
    final messenger = ScaffoldMessenger.of(context);
    final commands = ref.read(deletedCommandsProvider);
    final t = context.t.importing;
    final undo = context.t.record.undo;
    await guardWrite(messenger, () async {
      final change = await commands.filesAlight(rides);
      if (change == null) {
        showNotice(messenger, t.filesAlightNone);
        return;
      }
      showUndoSnack(messenger, message: t.alightDone(n: change.after.length), undoLabel: undo, onUndo: () => commands.undo(change));
    });
  }

  static String _name(Translations$deleted$ko t, String key) =>
      key.contains(':') ? key.substring(key.indexOf(':') + 1) : t.fileOldest;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.deleted;
    final files = ref.watch(importedFilesProvider).value ?? const {};
    return Column(
      children: [
        for (final MapEntry(:key, :value) in files.entries)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ListTile(
                title: Text(_name(t, key)),
                subtitle: Text(t.fileRides(n: value.length)),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 8, right: 8),
                child: Wrap(
                  alignment: WrapAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => _alight(context, ref, value),
                      child: Text(context.t.importing.filesAlight),
                    ),
                    TextButton(
                      style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
                      onPressed: () => _delete(context, ref, _name(t, key), value),
                      child: Text(t.fileDelete),
                    ),
                  ],
                ),
              ),
            ],
          ),
      ],
    );
  }
}
