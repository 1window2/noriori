import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/session_providers.dart';
import '../../../app/shown_name.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/app_bar_title.dart';
import '../../../app/widgets/load_error.dart';
import '../../../app/widgets/nav_tile.dart' show pageGutter;
import '../../../app/widgets/long_word.dart';
import '../../../app/widgets/meter.dart';
import '../../../app/widgets/pills.dart';
import '../../../app/widgets/tap_semantics.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../i18n/strings.g.dart';
import '../controller/collection_controller.dart';

enum _Group { lines, operators, prefs, stations, closed }

/// 수집. 완주한 것과 타는 중인 것을 칸으로 보여 준다 (DESIGN §3.3).
class CollectionScreen extends ConsumerStatefulWidget {
  const CollectionScreen({super.key});

  @override
  ConsumerState<CollectionScreen> createState() => _CollectionScreenState();
}

class _CollectionScreenState extends ConsumerState<CollectionScreen> {
  _Group _group = _Group.lines;

  @override
  Widget build(BuildContext context) {
    final t = context.t.collection;
    final network = ref.watch(networkProvider);
    final book = ref.watch(nameBookProvider);
    final table = ref.watch(scoreTableProvider(const BasisCurrent()));
    final current = table.value;
    if (current == null) {
      return Scaffold(
        appBar: AppBar(title: AppBarTitle(t.title)),
        body: table.hasError
            ? LoadError(table.error, onRetry: () => ref.invalidate(unitHitsProvider))
            : const Center(child: CircularProgressIndicator()),
      );
    }
    final prefs = ref.watch(prefScoresProvider(const BasisCurrent()));
    // 배지는 현행 완주만이고 한 번 얻으면 남는다 (DESIGN §3.3)
    final held = ref.watch(heldBadgesProvider).value ?? const <String>{};
    final nodes = ref.watch(riddenNodesProvider).value ?? const <String>{};
    final stations = nodes.map(network.groupOf).toSet().length;
    final today = ref.watch(todayProvider);
    // 배지는 남았는데 현행 점수가 없는 것(다 폐지되었거나 다른 회사로 넘어감). 통계의 배지 수와 칸 수가 맞도록 완주한 칸 뒤에 이름순으로 둔다
    List<_Cell> withGone(List<CollectionItem<String>> items, _Cell Function(CollectionItem<String> item) cell, List<_Cell> gone) => [
          for (final item in items) if (item.complete) cell(item),
          ...gone..sort((a, b) => a.name.compareTo(b.name)),
          for (final item in items) if (!item.complete) cell(item),
        ];
    Iterable<String> goneOf(String Function(String id) badge, Map<String, Score> scores) {
      final prefix = badge('');
      return [for (final key in held) if (key.startsWith(prefix)) key.substring(prefix.length)].where((id) => !scores.containsKey(id));
    }

    final cells = switch (_group) {
      _Group.lines => withGone(
          collectionItems(current.byLine, held: {for (final key in current.byLine.keys) if (held.contains(lineBadge(key))) key}),
          (item) => _Cell(
            name: nameIn(book.lines, item.key),
            score: item.score,
            complete: item.complete,
            onTap: () => context.push('/line/${item.key}'),
          ),
          [
            for (final id in goneOf(lineBadge, current.byLine))
              _Cell(
                name: nameIn(book.lines, id),
                note: lineAbolished(network, id, today: today) ? t.closed : null,
                onTap: network.routesOfLine(id).isEmpty ? null : () => context.push('/line/$id'),
              ),
          ],
        ),
      _Group.operators => withGone(
          collectionItems(current.byOperator, held: {for (final key in current.byOperator.keys) if (held.contains(operatorBadge(key))) key}),
          (item) => _Cell(name: nameIn(book.operators, item.key), score: item.score, complete: item.complete),
          [for (final id in goneOf(operatorBadge, current.byOperator)) _Cell(name: nameIn(book.operators, id))],
        ),
      _Group.prefs => [
          for (final item in collectionItems(prefs, held: {for (final key in prefs.keys) if (held.contains(prefBadge(key))) key}))
            _Cell(name: context.t.prefNames[item.key - 1], score: item.score, complete: item.complete),
        ],
      _Group.closed => const <Widget>[],
      _Group.stations => [
          for (final goal in stationMilestones)
            _Cell(
              name: t.stationGoal(n: countLabel(goal)),
              score: Score(
                numMeters: stations.clamp(0, goal),
                denMeters: goal,
                numUnits: stations.clamp(0, goal),
                denUnits: goal,
              ),
            ),
        ],
    };
    return Scaffold(
      appBar: AppBar(title: AppBarTitle(t.title)),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FilterPillRow(
            pills: [
              for (final (group, label) in [
                (_Group.lines, t.lines),
                (_Group.operators, t.operators),
                (_Group.prefs, t.prefs),
                (_Group.stations, t.stations),
                (_Group.closed, t.closed),
              ])
                FilterPill(
                  label: label,
                  selected: _group == group,
                  onTap: () => setState(() => _group = group),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: _group == _Group.closed
                ? const _ClosedList()
                : cells.isEmpty
                ? Center(child: Text(t.empty))
                : LayoutBuilder(
                    builder: (context, box) {
                      // 칸은 정사각이되, 큰 글자에서는 이름 3줄과 퍼센트가 들어갈 만큼 높인다. 못 박으면 셋째 줄이 잘린다
                      final text = Theme.of(context).textTheme;
                      final scaler = MediaQuery.textScalerOf(context);
                      // 줄은 정수 높이로 놓인다. 올려 세지 않으면 큰 글자에서 1~2dp가 모자란다
                      double lineOf(TextStyle? style, double size) => scaler.scale((style?.fontSize ?? size) * (style?.height ?? 1.3)).ceilToDouble();
                      final side = (box.maxWidth - pageGutter * 2 - 8 * 2) / 3;
                      final need = _Cell.inset.vertical + lineOf(text.bodySmall, 12) * 3 + 4 + lineOf(text.labelSmall, 11);
                      return GridView.count(
                        crossAxisCount: 3,
                        mainAxisSpacing: 8,
                        crossAxisSpacing: 8,
                        childAspectRatio: side <= 0 || need <= side ? 1 : side / need,
                        padding: const EdgeInsets.fromLTRB(pageGutter, 4, pageGutter, 24),
                        children: cells,
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _ClosedList extends ConsumerWidget {
  const _ClosedList();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.collection;
    final book = ref.watch(nameBookProvider);
    final network = ref.watch(networkProvider);
    final text = Theme.of(context).textTheme;
    return switch (ref.watch(closedRidesProvider)) {
      AsyncValue(hasValue: true, value: (final rides, _)?) when rides.isEmpty =>
        Center(child: Padding(padding: const EdgeInsets.all(32), child: NoticeText(t.closedEmpty, textAlign: TextAlign.center))),
      AsyncValue(hasValue: true, value: (final rides, final names)?) => ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(pageGutter, 4, pageGutter, 8),
              child: NoWidowText(
                t.closedTotal(
                  n: rides.length,
                  km: kmLabel(rides.fold(0, (sum, ride) => sum + ride.meters)),
                ),
                style: text.bodySmall,
              ),
            ),
            for (final ride in rides)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: pageGutter),
                title: NoWidowText(nameIn(book.lines, ride.lineId)),
                subtitle: NoWidowText(
                  [
                    '${nameIn(names, ride.from)} – ${nameIn(names, ride.to)}',
                    // 해를 모르면 「?년 폐지」가 아니라 모른다고 적는다. 연대만 알면 `196?` 그대로다
                    if (ride.closeUnknown)
                      t.closedUnknown
                    else if (ride.closeLabel case final year?)
                      t.closedYear(year: year),
                    if (ride.yearsBefore case final years? when years > 0) t.closedAfter(n: years),
                  ].join(' · '),
                ),
                trailing: Text(
                  '${kmLabelOf(ride.meters, estimated: network.kmEstimatedBetween(ride.lineId, ride.from, ride.to))} km',
                ),
                onTap: () => context.push('/line/${ride.lineId}'),
              ),
          ],
        ),
      AsyncValue(hasError: true, :final error) => LoadError(error, onRetry: () => ref.invalidate(closedRidesProvider)),
      _ => const Center(child: CircularProgressIndicator()),
    };
  }
}

class _Cell extends StatelessWidget {
  const _Cell({required this.name, this.score, this.complete, this.note, this.onTap});

  /// 다 타지 않은 칸의 안쪽 여백. 아래에 가는 막대가 들어갈 자리를 둔다. 칸의 높이도 이것으로 셈한다
  static const inset = EdgeInsets.fromLTRB(8, 8, 8, 14);

  final String name;

  /// 현행 점수. 없으면 지금은 없어진 노선·회사의 배지라 완주 테두리도 막대도 없다
  final Score? score;

  /// 없어진 노선의 이름 아래 글(「폐선」)
  final String? note;

  /// 배지를 지녔는가. 정하지 않으면 지금 완주했는지로 본다
  final bool? complete;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final score = this.score;
    final done = score != null && (complete ?? score.complete);
    final under = score == null ? note : done ? null : percentLabel(score);
    // 완주한 칸은 퍼센트 글이 없고 테두리만 달라진다. 읽는 글에는 상태를 적는다
    final spoken = [name, if (done) context.t.stats.kpi.complete else ?under].join(', ');
    final tap = onTap;
    final cell = Material(
      color: tokens.paper,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: done ? tokens.lineRidden : tokens.hairline, width: done ? 1.5 : 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: done || score == null ? const EdgeInsets.all(8) : inset,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 4,
            children: [
              Flexible(
                child: LayoutBuilder(builder: (context, box) {
                  // 좁은 칸이라 낱말 가운데서 끊긴 이름이 눈에 띈다. 긴 로마자 낱말은 줄이고, 한국어는 낱말이 다 들어가면 낱말 단위로 접는다
                  final (shown, style) = fitNameWithin(context, name, text.bodySmall?.copyWith(fontWeight: done ? FontWeight.w700 : FontWeight.w500), box.maxWidth, maxLines: 3);
                  return Text(
                    shown,
                    textAlign: TextAlign.center,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: style,
                  );
                }),
              ),
              if (under != null)
                Text(under, style: text.labelSmall?.copyWith(color: tokens.textMuted)),
            ],
          ),
        ),
      ),
    );
    // 다 타지 않은 칸은 맨 아래에 다른 화면과 같은 진행 막대를 가늘게 깐다
    final body = done || score == null
        ? cell
        : Stack(
            children: [
              Positioned.fill(child: cell),
              Positioned(
                left: 10,
                right: 10,
                bottom: 7,
                child: IgnorePointer(child: Meter(ratio: score.ratio, height: 3)),
              ),
            ],
          );
    // 누를 수 없는 칸은 버튼이 아니다. 글만 바꿔 읽는다
    return tap == null
        ? Semantics(container: true, label: spoken, child: ExcludeSemantics(child: body))
        : TapSemantics(container: true, label: spoken, onTap: tap, child: body);
  }
}
