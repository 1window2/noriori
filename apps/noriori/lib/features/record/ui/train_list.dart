import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart' show TrainDays;

import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/nav_tile.dart' show pageGutter;
import '../../../app/widgets/pills.dart';
import '../../../app/widgets/tap_semantics.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../i18n/strings.g.dart';
import '../controller/train_catalog.dart';
import 'line_search_screen.dart' show TaggedTitle;
import 'station_actions.dart';

// 애칭 열차의 목록 (DESIGN §2.13·§8.5). 역 상세의 「이 역에 서는 열차」는 회사로 묶은 칩이고, 노선 상세의 「이 노선을 달리는 열차」는 시트의 줄이다.
// 열차는 노선보다 한 단계 낮은 정보라 글만 적는다: 기호·색 띠·아이콘을 달지 않는다.

/// 열차 한 줄: 이름과 종별, 그 아래 대표 구간.
class TrainRowTile extends StatelessWidget {
  const TrainRowTile({super.key, required this.card, this.days, required this.gutter, required this.onTap});

  final TrainCard card;

  /// 오늘 다니는지 확실하지 않은 열차의 운행일. 구간 뒤에 적는다.
  final TrainDays? days;
  final double gutter;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final tokens = context.tokens;
    final notes = [if (card.span.isNotEmpty) card.span, ?trainDaysText(days)];
    return TapSemantics(
      container: true,
      label: [card.name, ?card.tag, ...notes].join(', '),
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: gutter, vertical: 6),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 2,
              children: [
                TaggedTitle(card.name, tag: card.tag, style: text.bodyMedium),
                if (notes.isNotEmpty) NamesText(notes.join(' · '), style: text.bodySmall?.copyWith(color: tokens.textMuted)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 역 상세의 「이 역에 서는 열차」. 회사 이름 아래에 열차 이름을 칩으로 늘어놓는다. 접지 않고 모두 보인다.
class StationTrainList extends StatelessWidget {
  const StationTrainList({super.key, required this.groups, required this.gutter});

  final List<StationTrainGroup> groups;
  final double gutter;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.symmetric(horizontal: gutter),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            for (final group in groups)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 6,
                children: [
                  if (group.operator case final name?) Semantics(header: true, child: NamesText(name, style: Theme.of(context).textTheme.labelMedium)),
                  // 칩은 누르는 곳이 위아래로 4씩 넓다. 보이는 줄 사이는 8이다
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final train in group.trains)
                        TrainChip(
                          key: ValueKey('station-train-${train.card.id}'),
                          card: train.card,
                          days: train.days,
                          onTap: () => openTrain(context, train.card.id, from: train.node),
                        ),
                    ],
                  ),
                ],
              ),
          ],
        ),
      );
}

/// 열차 이름 하나의 칩. 종별과 대표 구간은 화면 읽기에만 있다. 고르는 칩([FilterPill])이 아니라 화면을 여는 단추라 모서리가 다르다.
class TrainChip extends StatelessWidget {
  const TrainChip({super.key, required this.card, this.days, required this.onTap});

  final TrainCard card;

  /// 오늘 다니는지 확실하지 않은 열차의 운행일. 이름 뒤에 짧게 적는다.
  final TrainDays? days;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tag = trainDaysTag(days);
    return TapSemantics(
      container: true,
      label: [card.name, ?card.tag, if (card.span.isNotEmpty) card.span, ?trainDaysText(days)].join(', '),
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Container(
            constraints: const BoxConstraints(minWidth: 44, minHeight: 32),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), border: Border.all(color: context.tokens.hairline)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 6,
              children: [
                Flexible(child: NamesText(card.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodyMedium)),
                if (tag != null) KindTag(tag),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 노선 상세의 「이 노선을 달리는 열차 · n ›」. 없으면 줄이 없다.
class LineTrainsLink extends ConsumerWidget {
  const LineTrainsLink({super.key, required this.lineId});

  final String lineId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(lineTrainIdsProvider(lineId)).length;
    if (count == 0) return const SizedBox.shrink();
    final trains = ref.watch(lineTrainsProvider(lineId)).value;
    return ListTile(
      key: const ValueKey('line-trains'),
      contentPadding: const EdgeInsets.symmetric(horizontal: pageGutter),
      title: Text(context.t.train.onLine(n: count)),
      trailing: const Icon(Icons.chevron_right),
      onTap: trains == null
          ? null
          : () => showTrainSheet(context, title: context.t.train.onLineTitle, trains: [for (final card in trains) (card: card, node: null, days: null)]),
    );
  }
}

/// 열차를 모두 적은 시트. 종별이 둘 이상이면 위의 칩으로 거른다. 고르면 시트를 닫고 그 열차로 기록하는 화면을 연다.
Future<void> showTrainSheet(BuildContext context, {required String title, required List<ListedTrain> trains}) async {
  final picked = await showModalBottomSheet<ListedTrain>(
    context: context,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (context) => _TrainSheet(title: title, trains: trains),
  );
  if (picked != null && context.mounted) openTrain(context, picked.card.id, from: picked.node);
}

class _TrainSheet extends StatefulWidget {
  const _TrainSheet({required this.title, required this.trains});

  final String title;
  final List<ListedTrain> trains;

  @override
  State<_TrainSheet> createState() => _TrainSheetState();
}

class _TrainSheetState extends State<_TrainSheet> {
  /// 고른 종별. null이면 모두다.
  String? _kind;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final kinds = {for (final train in widget.trains) train.card.kind};
    final shown = [for (final train in widget.trains) if (_kind == null || train.card.kind == _kind) train];
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 4),
            child: Semantics(header: true, child: Text(widget.title, style: Theme.of(context).textTheme.titleMedium)),
          ),
          if (kinds.length > 1)
            FilterPillRow(
              pills: [
                FilterPill(label: t.train.all(n: widget.trains.length), selected: _kind == null, onTap: () => setState(() => _kind = null)),
                for (final kind in kinds)
                  FilterPill(label: trainKindName(kind), selected: _kind == kind, onTap: () => setState(() => _kind = kind)),
              ],
            ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: EdgeInsets.only(bottom: 16 + MediaQuery.paddingOf(context).bottom),
              children: [
                for (final train in shown)
                  TrainRowTile(key: ValueKey('train-${train.card.id}'), card: train.card, days: train.days, gutter: 24, onTap: () => Navigator.pop(context, train)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
