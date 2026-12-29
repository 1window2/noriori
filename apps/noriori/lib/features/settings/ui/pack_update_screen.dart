import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart' show countLabel;

import '../../../app/widgets/nav_tile.dart';
import '../../../app/session_providers.dart';
import '../../../app/widgets/app_bar_title.dart';
import '../../../app/widgets/tap_semantics.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../i18n/strings.g.dart';
import '../controller/pack_update_controller.dart';

/// 데이터 버전 (ARCHITECTURE §4.5 P1). 지금 쓰는 판을 보이고, 누를 때만 새 판을 확인하고 받는다.
class PackUpdateScreen extends ConsumerWidget {
  const PackUpdateScreen({super.key});

  static const path = '/settings/pack';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.pack;
    final step = ref.watch(packUpdateControllerProvider);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: AppBarTitle(context.t.settings.dataEdition)),
      body: ListView(
        padding: EdgeInsets.only(top: 8, bottom: 8 + MediaQuery.paddingOf(context).bottom),
        children: [
          ListTile(
            title: Text(ref.watch(editionProvider)),
            subtitle: switch (ref.watch(packFactsProvider)) {
              AsyncData(value: final v) => NoticeText(
                  context.t.settings.packSummary(stations: countLabel(v.stations), lines: countLabel(v.lines)),
                ),
              _ => null,
            },
            trailing: Text(t.inUse, style: theme.textTheme.labelLarge),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(pageGutter, 0, pageGutter, 8),
            child: NoticeText(t.hint, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: pageGutter, vertical: 16),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: KeyedSubtree(key: ValueKey(step.runtimeType), child: _Body(step: step)),
            ),
          ),
        ],
      ),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({required this.step});

  final PackStep step;

  static String _mb(int bytes) => (bytes / (1024 * 1024)).toStringAsFixed(1);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.pack;
    final controller = ref.read(packUpdateControllerProvider.notifier);
    final text = Theme.of(context).textTheme;
    Widget column(List<Widget> children) =>
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 12, children: children);
    final check = FilledButton(onPressed: controller.check, child: Text(t.check));
    return switch (step) {
      PackIdle() => column([check]),
      PackChecking() => column([
          const LinearProgressIndicator(),
          NoticeText(t.checking, style: text.bodyLarge),
        ]),
      PackCurrent() => column([
          NoticeText(t.upToDate, style: text.bodyLarge),
          OutlinedButton(onPressed: controller.check, child: Text(t.check)),
        ]),
      PackOffer(:final offer) => column([
          NoticeText(t.available(edition: offer.edition), style: text.titleMedium),
          NoticeText(t.size(size: _mb(offer.totalBytes)), style: text.bodyMedium),
          FilledButton(onPressed: controller.download, child: Text(t.download)),
        ]),
      PackDownloading(:final received, :final total, :final percent) => column([
          Semantics(
            label: t.downloading(percent: '$percent'),
            child: LinearProgressIndicator(value: total == 0 ? null : received / total),
          ),
          NoticeText(t.downloading(percent: '$percent'), style: text.bodyLarge),
          OutlinedButton(onPressed: controller.cancel, child: Text(t.cancel)),
        ]),
      PackVerifying() => column([
          const LinearProgressIndicator(),
          NoticeText(t.verifying, style: text.bodyLarge),
        ]),
      PackReady(:final edition) => column([
          NoticeText(t.installed(edition: edition), style: text.titleMedium),
          NoticeText(t.installedHint, style: text.bodyMedium),
          FilledButton(onPressed: ref.read(restartProvider), child: Text(t.apply)),
        ]),
      PackStopped(:final reason, :final detail, :final bytes) => column([
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              Icon(const {PackStopReason.cancelled, PackStopReason.noRelease}.contains(reason) ? Icons.info_outline : Icons.error_outline),
              Expanded(
                child: NoticeText(
                  switch (reason) {
                    PackStopReason.signature => t.refusedSignature,
                    PackStopReason.format => t.refusedFormat,
                    PackStopReason.downgrade => t.refusedDowngrade,
                    PackStopReason.needsApp => t.needsApp,
                    PackStopReason.noSpace => t.noSpace(size: _mb(bytes)),
                    PackStopReason.failed => t.failed,
                    PackStopReason.checkFailed => t.checkFailed,
                    PackStopReason.noRelease => t.noRelease,
                    PackStopReason.cancelled => t.cancelled,
                  },
                  style: text.bodyLarge,
                ),
              ),
            ],
          ),
          // 앱 갱신이 필요한 판은 다시 확인해도 같다. 공개된 판이 아직 없는 것은 실패가 아니라 「다시 시도」가 아닌 「다시 확인」
          if (reason != PackStopReason.needsApp)
            OutlinedButton(onPressed: controller.check, child: Text(reason == PackStopReason.noRelease ? t.recheck : t.retry)),
          if (detail.isNotEmpty) _Details(detail: detail),
        ]),
    };
  }
}

/// 접어 둔 원문. 번역되지 않은 글이라 눌러야 보인다.
class _Details extends StatefulWidget {
  const _Details({required this.detail});

  final String detail;

  @override
  State<_Details> createState() => _DetailsState();
}

class _DetailsState extends State<_Details> {
  bool _open = false;

  void _toggle() => setState(() => _open = !_open);

  @override
  Widget build(BuildContext context) {
    final t = context.t.pack;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TapSemantics(
          label: t.details,
          expanded: _open,
          onTap: _toggle,
          child: TextButton.icon(
            onPressed: _toggle,
            icon: Icon(_open ? Icons.expand_less : Icons.expand_more),
            label: Text(t.details),
          ),
        ),
        if (_open)
          SelectableText(
            widget.detail,
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
      ],
    );
  }
}
