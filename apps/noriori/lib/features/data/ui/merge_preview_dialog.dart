import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/date_text.dart';
import '../../../app/log.dart';
import '../../../app/widgets/app_bar_title.dart';
import '../../../app/widgets/nav_tile.dart' show pageGutter;
import '../../../app/widgets/text_rules.dart';
import '../../../i18n/strings.g.dart';
import '../controller/backup_controller.dart';
import '../../../app/widgets/notice_snack.dart';

/// 건수 넷을 한 줄로. 0건인 것은 뺀다. 달라지는 것이 없으면 그렇게 적는다.
String previewCounts(Translations t, MergePreview preview) {
  final p = t.data.preview;
  final parts = [
    for (final (label, count) in [
      (p.added, preview.added),
      (p.changed, preview.changed),
      (p.deleted, preview.deleted),
      (p.revived, preview.revived),
    ])
      if (count > 0) '$label $count',
  ];
  if (preview.settings > 0) parts.add(p.settings);
  return parts.isEmpty ? p.none : parts.join(' · ');
}

/// 병합(되돌리기) 전에 달라지는 기록을 보여 주고 확인을 받는다. 확인하면 true다.
Future<bool> confirmMerge(BuildContext context, MergeOffer offer) async =>
    // 화면을 다 쓰는 창이라 안전 영역도 창이 채운다. 비워 두면 맨 아래 띠로 뒤 화면이 비친다. 안쪽 여백은 창의 머리글과 단추 줄이 둔다
    await showDialog<bool>(
      context: context,
      useSafeArea: false,
      builder: (context) => MergePreviewDialog(offer: offer),
    ) ??
    false;

/// 미리보기 → 확인 → 병합(되돌리기) → 결과 한 줄 (ARCHITECTURE §3.7).
///
/// 살아 있는 기록이 바뀌거나 지워질 때와 되돌리기는 먼저 묻는다. 새로 들어오거나 되살아나는 것뿐이면
/// 묻지 않고 합친다. 결과에는 건수를 적고, 되돌릴 스냅샷이 있으면 「되돌리기」를 단다.
/// 병합했으면 true다. [lead]는 결과 앞에 붙일 말이다(살린 기록 n건). 합치면서 언어 설정이 들어오면 화면이 그 언어로 바뀌므로, 결과의 말은 모두
/// 합친 뒤의 언어([_textsNow])로 짓는다.
///
/// 「되돌리기」는 부른 화면이 닫힌 뒤에도 듣는다(알림은 화면을 넘어가도 남는다). 되돌리고 나면 [onReverted]를 부른다.
Future<bool> mergeWithPreview(BuildContext context, MergeOffer offer, {String Function(Translations t)? lead, VoidCallback? onReverted}) async {
  final messenger = ScaffoldMessenger.of(context);
  final root = Navigator.of(context, rootNavigator: true);
  final backup = _backupOf(context);
  if (offer.asksFirst && !await confirmMerge(context, offer)) return false;
  final RestoreOutcome outcome;
  try {
    outcome = await backup.commit(offer);
  } on Object catch (error) {
    logFailure('병합 실패', error); // 한 트랜잭션이라 기록은 그대로다
    showNotice(messenger, _textsNow.data.restoreFailed);
    return false;
  }
  final t = _textsNow;
  switch (outcome) {
    case RestoreUnsaved():
      showNotice(messenger, t.data.unsaved);
      return false;
    case RestoreRefused():
      showNotice(messenger, t.data.refused);
      return false;
    case RestoreMerged(:final snapshot):
      final text = [
        ?lead?.call(t),
        if (offer.revert) t.data.reverted,
        previewCounts(t, offer.preview),
        // 묻지 않고 합친 병합(새로 들어온 것뿐)도 처음 보는 기기의 파일이었으면 결과에 적는다. 옆의 「되돌리기」로 물린다
        if (offer.preview.unseenDevices > 0) t.data.preview.unseenDevice,
      ].join(' · ');
      showNotice(
        messenger,
        text,
        duration: const Duration(seconds: 8),
        action: snapshot == null
            ? null
            : SnackBarAction(
                label: t.data.preview.revert,
                onPressed: () async {
                  if (root.mounted && await revertWithPreview(root.context, snapshot, onReverted: onReverted)) onReverted?.call();
                },
              ),
      );
      return true;
  }
}

/// 지금 앱 언어의 말. 설정을 다시 읽은 직후에는 화면이 아직 새로 그려지지 않아 `context.t`가 앞 언어일 수 있고, 부른 화면이 이미 닫혔을 수도 있다.
Translations get _textsNow => LocaleSettings.currentLocale.translations;

/// 화면이 닫힌 뒤에도 부르므로 화면의 ref를 쓰지 않는다.
BackupController _backupOf(BuildContext context) =>
    ProviderScope.containerOf(context, listen: false).read(backupControllerProvider.notifier);

/// 스냅샷으로 되돌린다. 되돌리면 달라지는 기록을 먼저 보여 준다.
Future<bool> revertWithPreview(BuildContext context, SnapshotEntry entry, {VoidCallback? onReverted}) async {
  final messenger = ScaffoldMessenger.of(context);
  final unreadable = context.t.data.fileUnreadable;
  final MergeOffer? offer;
  try {
    offer = await _backupOf(context).offerRevert(entry);
  } on Object catch (error) {
    logFailure('스냅샷 읽기 실패', error);
    showNotice(messenger, unreadable);
    return false;
  }
  if (offer == null) {
    showNotice(messenger, unreadable);
    return false;
  }
  if (!context.mounted) return false;
  return mergeWithPreview(context, offer, onReverted: onReverted);
}

/// 달라지는 기록의 확인 창. 맨 위에 건수 넷, 아래에 「바뀜·삭제됨」 기록을 한 줄씩 적는다.
///
/// 기록이 수천 건일 수 있어 화면을 다 쓰고 목록은 보이는 줄만 만든다.
class MergePreviewDialog extends StatelessWidget {
  const MergePreviewDialog({super.key, required this.offer});

  final MergeOffer offer;

  @override
  Widget build(BuildContext context) {
    final t = context.t.data.preview;
    final preview = offer.preview;
    final text = Theme.of(context).textTheme;
    // 되돌려도 달라지는 것이 없으면 할 일이 없다
    final idle = offer.revert && preview.total == 0 && preview.settings == 0;
    return Dialog.fullscreen(
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          title: AppBarTitle(offer.revert ? t.revertTitle : t.title),
        ),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Wrap(
                spacing: 20,
                runSpacing: 8,
                children: [
                  for (final (label, count) in [
                    (t.added, preview.added),
                    (t.changed, preview.changed),
                    (t.deleted, preview.deleted),
                    (t.revived, preview.revived),
                  ])
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('$count', style: text.titleLarge),
                        Text(label, style: text.bodySmall),
                      ],
                    ),
                ],
              ),
            ),
            // 되돌리면 설정(언어·테마·표시)도 그때의 값으로 돌아간다
            if (preview.settings > 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: NoticeText(t.settings, style: text.bodyMedium),
              ),
            // 처음 보는 기기에서 만든 기록이 들어온다. 남에게 받은 파일일 수 있다
            if (preview.unseenDevices > 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 8,
                  children: [
                    Icon(Icons.info_outline, size: 18, color: Theme.of(context).colorScheme.onSurfaceVariant),
                    Expanded(child: NoticeText(t.unseenDevice, style: text.bodyMedium)),
                  ],
                ),
              ),
            const Divider(height: 1),
            Expanded(
              child: offer.rows.isEmpty
                  ? (idle
                      ? Center(child: Padding(padding: const EdgeInsets.all(24), child: NoticeText(t.none)))
                      : const SizedBox.shrink())
                  : ListView.separated(
                      itemCount: offer.rows.length,
                      separatorBuilder: (context, index) => const Divider(height: 1),
                      itemBuilder: (context, index) => _PreviewTile(row: offer.rows[index]),
                    ),
            ),
          ],
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Row(
              spacing: 12,
              children: [
                Expanded(
                  child: OutlinedButton(onPressed: () => Navigator.pop(context, false), child: Text(t.cancel)),
                ),
                Expanded(
                  child: FilledButton(
                    onPressed: idle ? null : () => Navigator.pop(context, true),
                    child: Text(offer.revert ? t.revert : t.merge),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PreviewTile extends StatelessWidget {
  const _PreviewTile({required this.row});

  final PreviewRow row;

  @override
  Widget build(BuildContext context) {
    final all = context.t;
    final t = all.data.preview;
    final theme = Theme.of(context);
    final text = theme.textTheme;
    String date(String? raw) => raw == null ? t.noDate : dateText(all, raw);
    String label(DiffField field) => switch (field) {
          DiffField.date => t.date,
          DiffField.line => t.line,
          // 역 방문은 출발역이 아니라 그 역이다
          DiffField.from => row.kind == PreviewKind.visit ? t.station : t.from,
          DiffField.to => t.to,
          DiffField.distance => t.distance,
          DiffField.title => t.name,
          DiffField.other => t.other,
        };
    final kind = switch (row.kind) {
      PreviewKind.ride => null,
      PreviewKind.visit => all.record.view.visits,
      PreviewKind.trip => all.record.view.trips,
    };
    final facts = [
      ?kind,
      ?row.span,
      if (row.kind != PreviewKind.trip) date(row.date),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 2,
        children: [
          NoWidowText(row.title, style: text.titleSmall),
          NoWidowText(facts.join(' · '), style: text.bodySmall),
          if (row.effect == MergeEffect.deleted)
            Text(t.deleted, style: text.bodyMedium?.copyWith(color: theme.colorScheme.error))
          else
            for (final change in row.changes)
              NoWidowText(
                change.field == DiffField.other
                    ? label(change.field)
                    : t.change(
                        field: label(change.field),
                        before: change.field == DiffField.date ? date(change.before) : change.before ?? '?',
                        after: change.field == DiffField.date ? date(change.after) : change.after ?? '?',
                      ),
                style: text.bodyMedium,
              ),
        ],
      ),
    );
  }
}

/// 격리 사본에서 읽을 수 있는 기록을 꺼내 병합한다 (ARCHITECTURE §3.7).
/// 결과에 살린 기록 수와 끝까지 읽지 못한 표를 적는다. 원본 파일은 건드리지 않는다.
Future<bool> salvageWithPreview(BuildContext context, List<QuarantineCopy> copies, {VoidCallback? onReverted}) async {
  final messenger = ScaffoldMessenger.of(context);
  final t = context.t;
  final ({Salvaged salvaged, MergeOffer offer}) got;
  try {
    got = await _backupOf(context).offerSalvage(copies);
  } on Object catch (error) {
    logFailure('살리기 실패', error);
    showNotice(messenger, t.data.salvageNone);
    return false;
  }
  final salvaged = got.salvaged;
  final contents = salvaged.contents;
  final live = [...contents.rides, ...contents.visits, ...contents.trips].where((row) => !row.isDeleted).length;
  String? unreadable(Translations t) => salvaged.unreadable.isEmpty ? null : t.data.salvageUnreadable;
  if (contents.rowCount == 0) {
    final why = salvaged.tooNew ? t.data.fileTooNew : t.data.salvageNone;
    showNotice(messenger, [why, ?unreadable(t)].join(' · '));
    return false;
  }
  if (!context.mounted) return false;
  return mergeWithPreview(
    context,
    got.offer,
    lead: (t) => [t.data.salvaged(n: live), ?unreadable(t)].join(' · '),
    onReverted: onReverted,
  );
}

/// 되돌릴 수 없는 삭제의 확인. [name]은 지울 것(시각)이다.
Future<bool> confirmDeleteForever(BuildContext context, String name) async {
  final t = context.t.data;
  final theme = Theme.of(context);
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      scrollable: true,
      title: Text(t.deleteTitle),
      content: NoticeText(t.deleteBody(name: name)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(t.preview.cancel)),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: theme.colorScheme.error,
            foregroundColor: theme.colorScheme.onError,
          ),
          onPressed: () => Navigator.pop(context, true),
          child: Text(t.delete),
        ),
      ],
    ),
  );
  return ok ?? false;
}

/// 보관 기간이 있는 묶음의 머리. 이름과 보관 기간 한 줄이다.
class KeptHeader extends StatelessWidget {
  const KeptHeader({super.key, required this.title, required this.hint});

  final String title;
  final String hint;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(pageGutter, 16, pageGutter, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 2,
        children: [
          Text(title, style: text.titleSmall),
          NoticeText(hint, style: text.bodySmall),
        ],
      ),
    );
  }
}

/// 스냅샷이나 닫은 격리 사본 한 줄. 단추는 아래 줄에 둔다: 좁은 폭·큰 글자에서 옆에 두면 넘친다.
class KeptTile extends StatelessWidget {
  const KeptTile({super.key, required this.title, required this.subtitle, required this.actions, required this.onDelete});

  final String title;
  final String subtitle;

  /// 단추의 글자와 동작. 동작이 null이면 꺼진 단추다.
  final List<(String, VoidCallback?)> actions;

  /// 맨 끝의 지우기. 경고 색의 글 단추다.
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      // 오른쪽 8은 글 단추의 안여백을 뺀 값이다
      padding: const EdgeInsets.fromLTRB(pageGutter, 8, 8, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: text.bodyLarge),
          Text(subtitle, style: text.bodySmall),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Wrap(
              alignment: WrapAlignment.end,
              children: [
                for (final (label, onPressed) in actions) TextButton(onPressed: onPressed, child: Text(label)),
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
                  onPressed: onDelete,
                  child: Text(context.t.data.delete),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
