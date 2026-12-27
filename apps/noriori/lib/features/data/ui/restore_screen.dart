import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../i18n/strings.g.dart';
import '../controller/backup_controller.dart';
import 'folder_tile.dart';
import 'format.dart';
import 'merge_preview_dialog.dart';
import '../platform/channel_file_pick.dart';
import '../../../app/widgets/nav_tile.dart';
import '../../../app/log.dart';
import '../../../app/widgets/app_bar_title.dart';
import '../../../app/widgets/notice_snack.dart';
import '../../../app/widgets/text_rules.dart';

/// 복원. 병합만 있으므로 파일을 잘못 골라도 새 기록이 사라지지 않는다.
///
/// 병합하면 살아 있는 기록이 바뀌거나 지워질 때는 먼저 묻는다. 병합 전의 기록은 스냅샷으로 남아
/// 「병합 전 기록」 묶음에서 그때로 되돌릴 수 있다 (ARCHITECTURE §3.7).
///
/// [onFinish]가 있으면 복원 전용 화면이다. 닫기 전에는 앱 본체로 넘어가지 않는다.
class RestoreScreen extends ConsumerStatefulWidget {
  const RestoreScreen({super.key, this.onFinish});

  final VoidCallback? onFinish;

  @override
  ConsumerState<RestoreScreen> createState() => _RestoreScreenState();
}

class _RestoreScreenState extends ConsumerState<RestoreScreen> {
  List<BackupCandidate>? _files;
  List<SnapshotEntry> _snapshots = const [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final controller = ref.read(backupControllerProvider.notifier);
    // 스냅샷은 앱 안에도 있다. 백업 폴더를 못 읽어도 보여 준다
    try {
      final snapshots = await controller.snapshots();
      if (mounted) setState(() => _snapshots = snapshots);
    } on Object catch (e) {
      logFailure('스냅샷 목록 실패', e);
    }
    try {
      final files = await controller.candidates();
      if (mounted) setState(() => _files = files);
    } on Object catch (e) {
      // 폴더 권한을 잃으면 목록을 읽지 못한다. 비어 있다고 보여 주지 않고 폴더를 다시 고르게 한다
      // 폴더를 고른 적이 없으면 읽을 목록이 없을 뿐이다. 「다시 선택」은 고른 폴더를 못 읽을 때만 알린다
      if (!mounted || ref.read(backupControllerProvider).folder == null) return;
      logFailure('백업 목록 실패', e);
      _say(context.t.data.notice.folderLost);
    }
  }

  /// 결과 알림의 「되돌리기」는 이 화면이 닫힌 뒤에도 눌린다. 아직 있으면 목록을 다시 읽는다.
  void _reloadShown() {
    if (mounted) _reload();
  }

  /// [failed]는 실패했을 때 알릴 말이다. 없으면 복원하지 못했다는 말이다. 파일을 읽을 수 없는 것은 [_offered]가 따로 알린다.
  Future<void> _work(Future<void> Function() job, {String? failed}) async {
    setState(() => _busy = true);
    try {
      await job();
    } on Object catch (e) {
      logFailure('복원 실패', e); // 병합은 한 트랜잭션이라 기록은 그대로다
      if (mounted) _say(failed ?? context.t.data.restoreFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _say(String text) =>
      showNotice(ScaffoldMessenger.of(context), text);

  Future<void> _pick() => _work(() async {
        final picked = await ref.read(backupControllerProvider.notifier).pick();
        if (!mounted) return;
        if (picked != null && picked.insideApp) _say(context.t.data.insideApp);
        await _reload();
      }, failed: context.t.data.notice.folderLost);

  /// 미리보기 → 확인 → 병합. 고를 수 없는 파일이면 그렇게 알린다.
  Future<void> _offered(MergeOffer? offer) async {
    if (!mounted) return;
    if (offer == null) return _say(context.t.data.refused);
    await mergeWithPreview(context, offer, onReverted: _reloadShown);
    if (mounted) await _reload();
  }

  Future<void> _merge(BackupCandidate file) =>
      _work(() async => _offered(await ref.read(backupControllerProvider.notifier).offer(file.name)));

  /// 폴더가 없어도 공유로 받은 백업을 고를 수 있다.
  Future<void> _pickFile() => _work(() async {
        final picked = await const ChannelFilePick().pick();
        if (picked == null) return;
        await _offered(
          await ref
              .read(backupControllerProvider.notifier)
              .offerFile(picked.name, utf8.decode(picked.bytes, allowMalformed: true)),
        );
      });

  Future<void> _revert(SnapshotEntry entry) => _work(() async {
        await revertWithPreview(context, entry, onReverted: _reloadShown);
        if (mounted) await _reload();
      });

  Future<void> _deleteSnapshot(SnapshotEntry entry) => _work(() async {
        if (!await confirmDeleteForever(context, formatTime(entry.takenAt))) return;
        await ref.read(backupControllerProvider.notifier).deleteSnapshot(entry);
        if (mounted) await _reload();
      }, failed: context.t.data.deleteFailed);

  Future<void> _export() => _work(() async {
        final t = context.t.data;
        final count = await ref.read(backupControllerProvider.notifier).exportQuarantined();
        if (!mounted) return;
        _say(t.exported(n: count));
      }, failed: context.t.data.exportFailed);

  /// 격리한 파일에서 읽을 수 있는 기록을 꺼내 병합한다. 원본은 그대로 둔다.
  Future<void> _salvage() => _work(() async {
        await salvageWithPreview(context, ref.read(backupControllerProvider.notifier).openCopies, onReverted: _reloadShown);
        if (mounted) await _reload();
      });

  @override
  Widget build(BuildContext context) {
    final t = context.t.data;
    final state = ref.watch(backupControllerProvider);
    final folder = state.folder;
    final files = _files ?? const <BackupCandidate>[];
    final finish = widget.onFinish;
    final writable = folder != null && folder.granted;
    return Scaffold(
      appBar: AppBar(title: AppBarTitle(t.restore)),
      body: ListView(
        children: [
          Padding(padding: const EdgeInsets.symmetric(horizontal: pageGutter, vertical: 16), child: NoticeText(t.restoreHint)),
          BackupFolderTile(folder: folder, onTap: _busy ? null : _pick),
          ListTile(
            title: Text(t.restoreFile),
            subtitle: NoticeText(t.restoreFileHint),
            enabled: !_busy,
            onTap: _pickFile,
          ),
          const Divider(height: 1),
          if (writable && files.isEmpty && _files != null)
            Padding(padding: const EdgeInsets.all(24), child: Center(child: NoticeText(t.noFiles))),
          for (final file in files)
            ListTile(
              title: Text(file.exportedAt == null ? file.name : formatTime(file.exportedAt!)),
              subtitle: NoticeText(_describe(context, file)),
              enabled: !_busy && file.state == CandidateState.ready,
              onTap: () => _merge(file),
            ),
          // 병합 전 기록은 백업 목록과 섞지 않는다. 고르면 병합이 아니라 그때로 되돌린다
          if (_snapshots.isNotEmpty) ...[
            const Divider(height: 1),
            KeptHeader(title: t.snapshots, hint: t.snapshotsHint(days: keepDays)),
            for (final entry in _snapshots)
              KeptTile(
                title: formatTime(entry.takenAt),
                subtitle: entry.rideCount == null ? t.fileUnreadable : t.fileRows(n: entry.rideCount!),
                actions: [
                  (t.snapshotRevert, _busy || entry.rideCount == null ? null : () => _revert(entry)),
                  (t.delete, _busy ? null : () => _deleteSnapshot(entry)),
                ],
              ),
          ],
          if (finish != null) ...[
            const Divider(height: 1),
            ListTile(
              title: NoticeText(t.salvage),
              subtitle: NoticeText(t.salvageHint),
              enabled: !_busy,
              onTap: _salvage,
            ),
            ListTile(
              title: NoticeText(t.exportQuarantined),
              subtitle: NoticeText(t.exportHint),
              enabled: writable && !_busy,
              onTap: _export,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: pageGutter, vertical: 16),
              child: FilledButton(onPressed: _busy ? null : finish, child: Text(t.finish)),
            ),
          ],
        ],
      ),
    );
  }

  String _describe(BuildContext context, BackupCandidate file) {
    final t = context.t.data;
    return switch (file.state) {
      CandidateState.ready => t.fileRows(n: file.rideCount ?? 0),
      CandidateState.tooNew => t.fileTooNew,
      CandidateState.unreadable => t.fileUnreadable,
    };
  }
}
