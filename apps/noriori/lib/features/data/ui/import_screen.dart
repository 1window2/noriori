import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../i18n/strings.g.dart';
import '../controller/backup_controller.dart' show backupControllerProvider;
import '../controller/import_controller.dart';
import '../../../app/widgets/tap_semantics.dart';
import '../../../app/widgets/text_rules.dart';
import 'manual_match_screen.dart';
import 'merge_preview_dialog.dart';

import '../../../app/log.dart';
import '../../../app/widgets/app_bar_title.dart';
import '../../../app/widgets/notice_snack.dart';

/// 노리츠부시 CSV 가져오기. 확인을 누르기 전에는 아무것도 쓰지 않는다.
class ImportScreen extends ConsumerWidget {
  const ImportScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final step = ref.watch(importControllerProvider);
    final t = context.t.importing;
    return Scaffold(
      appBar: AppBar(title: AppBarTitle(t.title)),
      body: switch (step) {
        ImportBusy() => const Center(child: CircularProgressIndicator()),
        ImportIdle(reverted: true) => _Pick(message: context.t.data.reverted),
        ImportIdle(:final undone) => _Pick(message: undone ? t.undone : t.hint),
        ImportRefused(:final fileName) => _Pick(message: t.refused(name: fileName)),
        ImportFailed() => _Pick(message: t.failed),
        final ImportReady ready => _Review(ready: ready),
        ImportDone(:final count, :final undated) => _Finished(count: count, undated: undated),
        ImportFullReady(:final fileName, :final offer) => _FullReview(fileName: fileName, offer: offer),
        ImportMerged(:final preview, :final snapshot) => _Merged(preview: preview, snapshot: snapshot),
        ImportUnsaved() => _Pick(message: context.t.data.unsaved),
      },
    );
  }
}

class _Pick extends ConsumerWidget {
  const _Pick({required this.message});

  final String message;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 20,
          children: [
            NoticeText(message, style: Theme.of(context).textTheme.bodyLarge),
            FilledButton(
              onPressed: ref.read(importControllerProvider.notifier).choose,
              child: Text(context.t.importing.choose),
            ),
          ],
        ),
      );
}

/// noriori 완전판 CSV. 병합하면 달라지는 건수를 보여 주고 확인을 받는다.
/// 살아 있는 기록이 바뀌거나 지워지면 그 기록을 한 줄씩 보여 주는 창을 먼저 띄운다.
class _FullReview extends ConsumerWidget {
  const _FullReview({required this.fileName, required this.offer});

  final String fileName;
  final MergeOffer offer;

  Future<void> _confirm(BuildContext context, WidgetRef ref) async {
    final controller = ref.read(importControllerProvider.notifier);
    if (offer.asksFirst && !await confirmMerge(context, offer)) return controller.cancelFull();
    await controller.confirmFull();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.importing;
    final rows = offer.contents.rowCount;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 20,
        children: [
          Text(fileName, style: Theme.of(context).textTheme.titleMedium),
          NoticeText(t.fullHint(count: rows)),
          Text(previewCounts(context.t, offer.preview)),
          FilledButton(
            onPressed: offer.preview.total == 0 ? null : () => _confirm(context, ref),
            child: Text(context.t.data.preview.merge),
          ),
        ],
      ),
    );
  }
}

/// 전체판을 병합한 뒤. 건수를 적고, 직전 기록이 스냅샷으로 남았으면 되돌릴 수 있다.
class _Merged extends ConsumerWidget {
  const _Merged({required this.preview, required this.snapshot});

  final MergePreview preview;
  final SnapshotEntry? snapshot;

  Future<void> _undo(BuildContext context, WidgetRef ref, SnapshotEntry entry) async {
    final messenger = ScaffoldMessenger.of(context);
    final unreadable = context.t.data.fileUnreadable;
    MergeOffer? offer;
    try {
      offer = await ref.read(backupControllerProvider.notifier).offerRevert(entry);
    } on Object catch (error) {
      logFailure('스냅샷 읽기 실패', error);
    }
    if (offer == null) {
      showNotice(messenger, unreadable);
      return;
    }
    if (!context.mounted || !await confirmMerge(context, offer) || !context.mounted) return;
    await ref.read(importControllerProvider.notifier).revertFull(offer);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.importing;
    final entry = snapshot;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Text(previewCounts(context.t, preview), style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          FilledButton(onPressed: () => context.pop(), child: Text(t.close)),
          if (entry != null)
            OutlinedButton(onPressed: () => _undo(context, ref, entry), child: Text(t.undo)),
        ],
      ),
    );
  }
}

/// 확인 화면 (DESIGN §10.2). 구역마다 고를 수 있고, 못 맞춘 행은 눌러서 노선·역을 직접 고른다.
class _Review extends ConsumerWidget {
  const _Review({required this.ready});

  final ImportReady ready;

  /// 새 기록이 이보다 많으면 처음에 접어 둔다.
  static const foldFreshOver = 50;

  Future<void> _manual(BuildContext context, WidgetRef ref, int index) async {
    final picked = await context.push<RowMatched>(ManualMatchScreen.path, extra: index);
    if (picked != null) ref.read(importControllerProvider.notifier).applyManual(index, picked);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.importing;
    final plan = ready.plan;
    final selection = ready.selection;
    final controller = ref.read(importControllerProvider.notifier);
    final total = ready.count;
    Widget section(ImportGroup group, {required bool expanded}) => _GroupSection(
          key: ValueKey(group),
          group: group,
          ready: ready,
          expanded: expanded,
          onManual: group == ImportGroup.missed ? (index) => _manual(context, ref, index) : null,
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.only(top: 8),
                sliver: SliverList.list(
                  children: [
                    _Line(title: t.file, value: ready.fileName),
                    _Line(title: t.fresh, value: t.rows(count: countLabel(total))),
                    _Line(title: t.distance, value: '${kmLabel(plan.metersOf(selection.picked))} km'),
                    // SwitchListTile은 합친 줄 노드(제목·설명, 켬 상태 없음)와 스위치 노드(켬 상태, 이름 없음)로 갈려
                    // iOS VoiceOver가 스위치를 「0」으로만 읽는다(시뮬레이터 접근성 트리 2026-12-16). 한 노드로 다시 적는다.
                    // 이름은 제목만(설명은 hint), 안쪽 SwitchListTile은 ExcludeSemantics로 접근성 트리에서 통째로 빼
                    // 이름 없는 [switch] 노드가 남지 않게 한다(v2 재검증 2026-12-16). 손가락 누름은 SwitchListTile이 그대로 받는다
                    TapSemantics(
                      container: true,
                      label: t.alighted,
                      hint: t.alightedHint,
                      toggled: ready.alighted,
                      enabled: true,
                      onTap: () => controller.setAlighted(!ready.alighted),
                      child: ExcludeSemantics(
                        child: SwitchListTile(
                          title: Text(t.alighted),
                          subtitle: NoticeText(t.alightedHint),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                          value: ready.alighted,
                          onChanged: controller.setAlighted,
                        ),
                      ),
                    ),
                    const Divider(height: 1),
                  ],
                ),
              ),
              section(ImportGroup.duplicate, expanded: true),
              section(ImportGroup.missed, expanded: true),
              section(ImportGroup.fresh, expanded: plan.indexesOf(ImportGroup.fresh).length <= foldFreshOver),
              section(ImportGroup.deleted, expanded: false),
              section(ImportGroup.existing, expanded: false),
              SliverList.list(
                children: [
                  if (plan.broken.isNotEmpty)
                    _Problems(
                      title: t.broken(n: plan.broken.length, count: countLabel(plan.broken.length)),
                      hint: t.brokenHint,
                      rows: plan.broken,
                    ),
                  if (plan.kmDiffers.isNotEmpty)
                    _Problems(
                      title: t.kmDiffers(n: plan.kmDiffers.length, count: countLabel(plan.kmDiffers.length)),
                      hint: t.kmDiffersHint,
                      rows: [
                        for (final row in plan.kmDiffers)
                          t.kmDiffersRow(raw: row.row.raw, km: kmLabel((row.result as RowMatched).meters)),
                      ],
                    ),
                  if (total == 0)
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(t.nothing, style: Theme.of(context).textTheme.bodyMedium),
                    ),
                ],
              ),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
            child: FilledButton(
              onPressed: total == 0 ? null : () => controller.confirm(),
              child: Text(t.confirm(n: total, count: countLabel(total))),
            ),
          ),
        ),
      ],
    );
  }
}

/// 구역 하나: 머리(세 상태 체크, 이름, 건수, 한 줄 설명, 펼침)와 행들. 행이 없으면 그리지 않는다.
/// 체크와 펼침은 누르는 자리를 나눈다. 색만으로 상태를 나누지 않는다(체크 모양과 글).
class _GroupSection extends ConsumerStatefulWidget {
  const _GroupSection({super.key, required this.group, required this.ready, required this.expanded, this.onManual});

  final ImportGroup group;
  final ImportReady ready;
  final bool expanded;

  /// 못 맞춘 행을 누르면 수동 선택 화면을 연다.
  final void Function(int index)? onManual;

  @override
  ConsumerState<_GroupSection> createState() => _GroupSectionState();
}

class _GroupSectionState extends ConsumerState<_GroupSection> {
  late bool _open = widget.expanded;

  void _toggleOpen() => setState(() => _open = !_open);

  @override
  Widget build(BuildContext context) {
    final t = context.t.importing;
    final group = widget.group;
    final plan = widget.ready.plan;
    final selection = widget.ready.selection;
    final indexes = plan.indexesOf(group);
    if (indexes.isEmpty) return const SliverToBoxAdapter(child: SizedBox.shrink());
    final controller = ref.read(importControllerProvider.notifier);
    final selectable = ImportSelection.selectable(group);
    final (title, hint) = switch (group) {
      ImportGroup.fresh => (t.groupFresh, t.groupFreshHint),
      ImportGroup.duplicate => (t.groupDuplicate, t.groupDuplicateHint),
      ImportGroup.missed => (t.groupMissed, t.groupMissedHint),
      ImportGroup.deleted => (t.groupDeleted, t.groupDeletedHint),
      ImportGroup.existing => (t.groupExisting, t.groupExistingHint),
    };
    final theme = Theme.of(context);
    final state = selection.groupState(plan, group);
    final count = t.rows(count: countLabel(indexes.length));
    final header = Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 4),
      child: Row(
        children: [
          if (selectable)
            Semantics(
              label: title,
              child: SizedBox.square(
                dimension: 48,
                child: Checkbox(
                  tristate: true,
                  value: state,
                  // 섞인 상태에서 누르면 모두 켠다
                  onChanged: (_) => controller.setGroup(group, state != true),
                ),
              ),
            )
          else
            const SizedBox(width: 12),
          Expanded(
            child: TapSemantics(
              label: '$title, $count, $hint',
              expanded: _open,
              onTap: _toggleOpen,
              child: InkWell(
                onTap: _toggleOpen,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 2,
                            children: [
                              Text.rich(
                                TextSpan(
                                  children: [
                                    TextSpan(text: title, style: theme.textTheme.titleSmall),
                                    TextSpan(
                                      text: '  $count',
                                      style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                                    ),
                                  ],
                                ),
                              ),
                              NoticeText(hint, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: Icon(_open ? Icons.expand_less : Icons.expand_more),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(child: header),
        if (_open)
          SliverList.builder(
            itemCount: indexes.length,
            itemBuilder: (context, at) => _RowTile(
              index: indexes[at],
              row: plan.rows[indexes[at]],
              selectable: selectable,
              picked: selection.has(indexes[at]),
              onManual: widget.onManual,
            ),
          ),
        const SliverToBoxAdapter(child: Divider(height: 1)),
      ],
    );
  }
}

/// 행 하나. 파일에 적힌 노선·역·날짜와, 구역에 따라 중복 대상·못 맞춘 까닭·직접 고른 표시를 보인다.
class _RowTile extends ConsumerWidget {
  const _RowTile({required this.index, required this.row, required this.selectable, required this.picked, this.onManual});

  final int index;
  final ImportRow row;
  final bool selectable;
  final bool picked;
  final void Function(int index)? onManual;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.importing;
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final controller = ref.read(importControllerProvider.notifier);
    final csv = row.row;
    final noDate = context.t.data.preview.noDate;
    final names = row.duplicates.isEmpty ? null : ref.watch(duplicateNamesProvider).value;
    final title = '${csv.line} ${csv.from} → ${csv.to}';
    final result = row.result;
    final details = <Widget>[
      Text(csv.dateInput ?? noDate, style: small),
      for (final dup in row.duplicates.take(3))
        Text(
          t.duplicateOf(what: switch (names?[dup.rideId.value]) {
            // 판에 없거나 아직 읽는 중이면 저장된 이름이다
            null => '${dup.dateInput ?? noDate} ${dup.lineLabel} ${dup.fromLabel} → ${dup.toLabel}',
            final name => '${dup.dateInput ?? noDate} ${name.lines.join('・')} ${name.from} → ${name.to}',
          }),
          style: small,
        ),
      if (row.manual)
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _Badge(icon: Icons.edit_location_alt_outlined, label: t.manualBadge),
            if (result is RowMatched) Text('${kmLabel(result.meters)} km', style: small),
            TextButton(onPressed: () => controller.clearManual(index), child: Text(t.manualClear)),
          ],
        )
      else if (result is RowMissed)
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _Badge(icon: Icons.help_outline, label: _missLabel(t, result.reason)),
            if (onManual != null) TextButton(onPressed: () => onManual!(index), child: Text(t.manualPick)),
          ],
        ),
    ];
    final manualTap = onManual != null && !row.manual ? () => onManual!(index) : null;
    // 행을 누르는 것이 체크와 같은 일이면 체크 상자와 글을 한 덩어리(「체크됨, 노선 역 → 역」)로 읽힌다.
    // 수동 선택을 여는 행은 두 동작이 달라 나누고, 체크 상자에 행 이름을 붙인다
    final merged = manualTap == null && selectable;
    final check = Checkbox(value: picked, onChanged: (_) => controller.toggle(index));
    final tile = ListTile(
      contentPadding: const EdgeInsets.only(left: 12, right: 24),
      leading: selectable
          ? (merged ? check : Semantics(label: title, child: check))
          : const SizedBox(width: 48),
      title: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 2, children: details),
      onTap: manualTap ?? (selectable ? () => controller.toggle(index) : null),
    );
    return merged ? MergeSemantics(child: tile) : tile;
  }
}

String _missLabel(Translations$importing$ko t, MissReason reason) => switch (reason) {
      MissReason.line => t.missLine,
      MissReason.station => t.missStation,
      MissReason.path => t.missPath,
    };

/// 글과 아이콘이 함께 있는 작은 표시. 색만으로 뜻을 나누지 않는다.
class _Badge extends StatelessWidget {
  const _Badge({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [
            Icon(icon, size: 16, color: scheme.onSecondaryContainer),
            Flexible(
              child: Text(
                label,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(color: scheme.onSecondaryContainer),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.title, required this.value});

  final String title;
  final String value;

  @override
  Widget build(BuildContext context) => ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 24),
        title: Text(title),
        trailing: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 200),
          child: Text(value, overflow: TextOverflow.ellipsis),
        ),
      );
}

/// 문제가 있는 행. 원문을 그대로 보여 주므로 사용자가 무엇인지 알아볼 수 있다.
class _Problems extends StatelessWidget {
  const _Problems({required this.title, required this.hint, required this.rows});

  final String title;
  final String hint;
  final List<String> rows;

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.bodySmall;
    return ExpansionTile(
      tilePadding: const EdgeInsets.symmetric(horizontal: 24),
      childrenPadding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      title: Text(title),
      subtitle: NoticeText(hint, style: small),
      children: [for (final row in rows) Text(row, style: small)],
    );
  }
}

class _Finished extends ConsumerWidget {
  const _Finished({required this.count, required this.undated});

  final int count;

  /// 그날 탈 수 없거나 기준일 이전이라 날짜 모름으로 넣은 행. 건수만 보여 준다 (DESIGN §10.2).
  final int undated;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.importing;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Text(t.done(n: count, count: countLabel(count)), style: Theme.of(context).textTheme.titleLarge),
          if (undated > 0) NoticeText(t.undated(n: undated, count: countLabel(undated))),
          const SizedBox(height: 8),
          FilledButton(onPressed: () => context.pop(), child: Text(t.close)),
          OutlinedButton(
            onPressed: ref.read(importControllerProvider.notifier).undo,
            child: Text(t.undo),
          ),
        ],
      ),
    );
  }
}
