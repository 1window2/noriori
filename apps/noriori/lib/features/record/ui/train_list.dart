import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart' show TrainDays;

import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/pills.dart';
import '../../../app/widgets/tap_semantics.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../i18n/strings.g.dart';
import '../controller/train_catalog.dart';
import 'line_search_screen.dart' show TaggedTitle;
import 'station_actions.dart';

// 애칭 열차의 목록 (DESIGN §2.13·§8.5). 역 상세의 「이 역에 서는 열차」와 노선 상세의 「이 노선을 달리는 열차」가 같은 줄을 쓴다.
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

/// 역 상세의 「이 역에 서는 열차」. [most]개까지 보이고, 더 있으면 「전체 n ›」이 모두를 시트로 연다.
class StationTrainList extends StatelessWidget {
  const StationTrainList({super.key, required this.trains, required this.gutter});

  static const most = 5;

  final List<ListedTrain> trains;
  final double gutter;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final train in trains.take(most))
            TrainRowTile(
              key: ValueKey('station-train-${train.card.id}'),
              card: train.card,
              days: train.days,
              gutter: gutter,
              onTap: () => openTrain(context, train.card.id, from: train.node),
            ),
          if (trains.length > most)
            Padding(
              padding: EdgeInsets.symmetric(horizontal: gutter - 12),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  key: const ValueKey('station-trains-all'),
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48), padding: const EdgeInsets.symmetric(horizontal: 12)),
                  onPressed: () => showTrainSheet(context, title: context.t.train.atStation, trains: trains),
                  child: Text('${context.t.train.all(n: trains.length)} ›'),
                ),
              ),
            ),
        ],
      );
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
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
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
              left: 24,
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
