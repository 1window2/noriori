import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/session_providers.dart';
import '../../../app/shown_name.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/active_tab.dart';
import '../../../app/widgets/line_strip_bar.dart';
import '../../../app/widgets/long_word.dart';
import '../../../app/widgets/load_error.dart';
import '../../../app/widgets/meter.dart';
import '../../../app/widgets/pills.dart';
import '../../../app/widgets/tab_title.dart';
import '../../../app/widgets/tap_semantics.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../i18n/strings.g.dart';
import '../controller/stats_controller.dart';
import 'pref_tile_map.dart';

final _basisProvider = NotifierProvider<_Basis, ScoreBasis>(_Basis.new);

final class _Basis extends Notifier<ScoreBasis> {
  @override
  ScoreBasis build() => const BasisCurrent();

  void set(ScoreBasis value) => state = value;
}

enum _Kind { current, allTime, year }

/// 큰 숫자 하나, 숫자 카드 넷, 그리고 다음 목표. 판정은 core 하나다.
class StatsScreen extends StatelessWidget {
  const StatsScreen({super.key});

  Future<void> _pickYear(BuildContext context, WidgetRef ref, String today) async {
    final last = int.parse(today.substring(0, 4));
    final first = ref.read(floorYearProvider);
    final picked = await showModalBottomSheet<int>(
      context: context,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
              child: Text(context.t.stats.yearPick, style: Theme.of(context).textTheme.titleLarge),
            ),
            for (var year = last; year >= first; year--)
              ListTile(
                title: Text(context.t.stats.yearLabel(year: year)),
                onTap: () => Navigator.pop(context, year),
              ),
          ],
        ),
      ),
    );
    if (picked != null && context.mounted) ref.read(_basisProvider.notifier).set(BasisYear(picked));
  }

  // 숨은 탭(다른 탭을 보는 중, 위에 다른 화면)이면 기록이 바뀌어도 다시 구하지 않는다 (ActiveTabBuilder)
  @override
  Widget build(BuildContext context) => ActiveTabBuilder(builder: _build);

  Widget _build(BuildContext context, WidgetRef ref) {
    final basis = ref.watch(_basisProvider);
    final table = ref.watch(scoreTableProvider(basis));
    final t = context.t.stats;
    final today = ref.watch(todayProvider);
    final kind = switch (basis) {
      BasisCurrent() => _Kind.current,
      BasisAllTime() => _Kind.allTime,
      BasisYear() => _Kind.year,
    };
    final yearName = switch (basis) {
      BasisYear(:final year) => '$year',
      _ => t.year,
    };
    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TabTitle(
            t.title,
            trailing: PillToggle<_Kind>(
              values: _Kind.values,
              label: (value) => switch (value) {
                _Kind.current => t.current,
                _Kind.allTime => t.allTime,
                _Kind.year => yearName,
              },
              selected: kind,
              onChanged: (value) => switch (value) {
                _Kind.current => ref.read(_basisProvider.notifier).set(const BasisCurrent()),
                _Kind.allTime => ref.read(_basisProvider.notifier).set(const BasisAllTime()),
                _Kind.year => _pickYear(context, ref, today),
              },
            ),
          ),
          Expanded(
            child: switch (table) {
              AsyncValue(hasValue: true, value: final data?) => _Body(data: data, basis: basis),
              AsyncValue(hasError: true, :final error) => LoadError(error, onRetry: () => ref.invalidate(unitHitsProvider)),
              _ => const Center(child: CircularProgressIndicator()),
            },
          ),
        ],
      ),
    );
  }
}

/// 통계 안의 입구. 탭을 늘리지 않으려고 둔다.
class _EntryRow extends StatelessWidget {
  const _EntryRow({required this.label, required this.value, required this.onTap});

  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    // 화면 읽기에 누를 수 있는 줄(버튼)로 이름과 값을 한 번에 읽힌다
    return TapSemantics(
      container: true,
      label: value.isEmpty ? label : '$label, $value',
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              children: [
                Expanded(child: Text(label, style: text.titleSmall)),
                const SizedBox(width: 8),
                Text(value, style: text.bodySmall),
                const Icon(Icons.chevron_right, size: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.data, required this.basis});

  final ScoreTable data;
  final ScoreBasis basis;

  @override
  Widget build(BuildContext context) => ActiveTabBuilder(builder: _build);

  Widget _build(BuildContext context, WidgetRef ref) {
    final t = context.t.stats;
    final text = Theme.of(context).textTheme;
    final network = ref.watch(networkProvider);
    final book = ref.watch(nameBookProvider);
    final hits = ref.watch(unitHitsProvider).value ?? const <int, String?>{};
    final nodes = ref.watch(riddenNodesProvider).value ?? const <String>{};
    final total = data.total;
    // 기간이 없는 누적 값(이번 달, 누적 탑승 거리, 방문)은 현행·역대에서 보이고 연도 기준에서만 숨긴다.
    // 올해를 골라도 연도 기준이면 숨긴다: 연도 화면의 숫자는 모두 그해 말까지의 기록이다
    final lifetime = basis is! BasisYear;
    // 방문 역 수는 역 방문과 승하차역의 합이다. 완주율과 별도 지표다 (DESIGN §5.2)
    final stepped = ref.watch(stationMarksProvider).steppedGroups;
    final visited = lifetime ? stepped.length : 0;
    final visitedClosed = stepped.difference(network.openGroups).length;
    // 수집 배지의 역 수 기준은 기간 없는 누적이다. 연도를 골라도 얻은 배지 수는 바뀌지 않는다
    final lifetimeStations = nodes.map(network.groupOf).toSet().length;
    // 연도 기준의 지나간 역은 완주율 분자와 같이 그해 말까지 끝난 기록의 역만 센다 (DESIGN §5.4)
    final stations = lifetime
        ? lifetimeStations
        : passedStationCount(
            ref.watch(riddenNodeHisProvider).value ?? const <String, String?>{},
            network.data.nodeGroups,
            basis,
            // 그해 분모에 들고 그해 말까지 탄 구간의 역만 센다(폐지 지선 분기역이 살아 있어도 탄 구간이 없으면 제외)
            yearNodes: switch (basis) {
              BasisYear(:final year) => yearRiddenNodes(network.data, hits, year),
              _ => null,
            },
          );
    final month = lifetime ? ref.watch(monthNewMetersProvider) : 0;
    final tree = ref.watch(browseTreeProvider(BrowseEra.current)).value;
    final nearly = basis is BasisCurrent ? tree?.nearlyComplete() ?? const <BrowseLine>[] : const <BrowseLine>[];
    final startedLines = data.byLine.values.where((s) => s.started).length;
    final completeLines = data.byLine.values.where((s) => s.complete).length;
    final startedOperators = data.byOperator.values.where((s) => s.started).length;
    Widget note(String label, {double top = 4}) => Padding(
          padding: EdgeInsets.only(top: top),
          child: NoWidowText(label, style: text.bodySmall),
        );
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
      children: [
        _BigPercent(percent: percentLabel(total)),
        const SizedBox(height: 4),
        NoWidowText(
          [
            t.rodeOf(num: kmLabel(total.numMeters), den: kmLabel(total.denMeters)),
            if (month > 0) t.month(km: kmLabel(month)),
          ].join(' · '),
          style: text.bodySmall?.copyWith(fontSize: 13),
        ),
        // 날짜가 애매한 구간은 그해 분모에서 빼고 따로 센다 (DESIGN §5.4)
        if (total.undecidedUnits > 0) note(t.undecided(n: total.undecidedUnits)),
        if (ref.watch(reviewProvider).value case final review? when review.rides > 0)
          note(t.review(n: review.rides, km: kmLabel(review.meters))),
        const SizedBox(height: 8),
        Meter(ratio: total.ratio, height: 8),
        const SizedBox(height: 16),
        KpiTiles([
          (value: '$startedLines', label: t.kpi.lines),
          (value: '$completeLines', label: t.kpi.complete),
          (value: '$stations', label: t.kpi.stations),
          (value: '$startedOperators', label: t.kpi.operators),
        ]),
        if (lifetime)
          if (ref.watch(totalKm10Provider).value case final km10? when km10 > 0)
            note(t.totalRidden(km: kmLabel(km10 * 100)), top: 8),
        // 예정 기록(「곧 탈 구간」)은 완주율의 분자·분모 밖이다. 있으면 따로 한 줄 (DESIGN §5.5)
        if (ref.watch(plannedSummaryProvider).value case final planned? when planned.rides > 0)
          note(context.t.planned.summary(n: planned.rides, km: kmLabel(planned.km10 * 100)), top: 8),
        if (visited > 0)
          note(
            [
              t.visited(n: visited),
              if (visitedClosed > 0) t.visitedClosed(n: visitedClosed),
            ].join(' · '),
            top: 8,
          ),
        // 폐선만 탔어도 기록은 있다. 수집과 연도별로 가는 입구를 숨기지 않는다
        if (hits.isEmpty)
          Padding(padding: const EdgeInsets.symmetric(vertical: 24), child: Center(child: NoticeText(t.empty, textAlign: TextAlign.center))),
        // 입구 다섯 줄은 현행·폐선 포함·연도 어디서나 같은 자리에 둔다. 배지·가 본 역 수는 기간 없는 누적 값이다
        if (hits.isNotEmpty) ...[
          const SizedBox(height: 12),
          _EntryRow(
            label: context.t.remaining.title,
            value: context.t.remaining.entry,
            onTap: () => context.push('/stats/remaining'),
          ),
          _EntryRow(
            label: context.t.collection.title,
            value: t.badges(
              n: badgeCount(held: ref.watch(heldBadgesProvider).value ?? const {}, stations: lifetimeStations),
            ),
            onTap: () => context.push('/stats/collection'),
          ),
          _EntryRow(
            label: context.t.years.title,
            value: '',
            onTap: () => context.push('/stats/years'),
          ),
          _EntryRow(
            label: context.t.years.activity,
            value: '',
            onTap: () => context.push('/stats/activity'),
          ),
          if (stepped.isNotEmpty)
            _EntryRow(
              label: context.t.visits.title,
              value: context.t.visits.count(n: stepped.length),
              onTap: () => context.push('/stats/visits'),
            ),
        ] else if (stepped.isNotEmpty)
          // 역 방문만 있고 탄 기록이 없어도 가 본 역으로 가는 입구는 둔다
          _EntryRow(
            label: context.t.visits.title,
            value: context.t.visits.count(n: stepped.length),
            onTap: () => context.push('/stats/visits'),
          ),
        if (nearly.isNotEmpty) ...[
          const SizedBox(height: 20),
          Text(t.nearly, style: text.titleSmall),
          const SizedBox(height: 4),
          for (final line in nearly)
            _NearlyRow(
              name: nameIn(book.lines, line.lineId),
              line: line,
              strip: lineStrip(network, line),
              onTap: () => context.push('/line/${line.lineId}'),
            ),
        ],
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(child: Text(t.prefs, style: text.titleSmall)),
            NoticeText(t.prefHint, style: text.labelSmall),
          ],
        ),
        const SizedBox(height: 10),
        PrefTileMap(scores: ref.watch(prefScoresProvider(basis))),
        const SizedBox(height: 12),
        _Section(title: t.operators, scores: data.byOperator, names: book.operators),
        _Section(
          title: t.lines,
          scores: data.byLine,
          names: book.lines,
          onRow: (id) => context.push('/line/$id'),
        ),
      ],
    );
  }
}

/// 맨 위의 큰 %. 숫자와 % 기호의 크기가 다르다.
class _BigPercent extends StatelessWidget {
  const _BigPercent({required this.percent});

  final String percent;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        // `<0.01%`은 통째로 쓴다
        if (!percent.startsWith('<')) ...[
          Text(percent.substring(0, percent.length - 1), style: text.displayMedium),
          const SizedBox(width: 4),
          Text('%', style: text.headlineMedium?.copyWith(fontWeight: FontWeight.w500, color: tokens.textMuted)),
        ] else
          Text(percent, style: text.headlineMedium),
      ],
    );
  }
}

/// 다 타 가는 노선 한 줄. 남은 거리와 위치 띠. 누르면 그 노선의 상세다.
class _NearlyRow extends StatelessWidget {
  const _NearlyRow({required this.name, required this.line, required this.strip, required this.onTap});

  final String name;
  final BrowseLine line;
  final LineStrip strip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final left = context.t.stats.left(km: kmLabel(line.score.remainingMeters));
    return TapSemantics(
      container: true,
      label: '$name, $left',
      onTap: onTap,
      child: InkWell(
        key: ValueKey('nearly-${line.lineId}'),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 3,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: LongWordText(name, style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w500)),
                    ),
                    const SizedBox(width: 8),
                    Text(left, style: text.labelMedium?.copyWith(fontFeatures: tabularFigures)),
                    // 위의 입구 줄과 같은 표시다
                    Icon(Icons.chevron_right, size: 18, color: context.tokens.textMuted),
                  ],
                ),
                LineStripBar(strip: strip),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 숫자 칸 네 개. 한 줄에 나란히 두되, 이름의 낱말이나 수가 칸에 안 들어가면(「Complet/ed」) 두 개씩 두 줄로 둔다.
class KpiTiles extends StatelessWidget {
  const KpiTiles(this.tiles, {super.key});

  final List<({String value, String label})> tiles;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        const gap = 8.0;
        final text = Theme.of(context).textTheme;
        final inner = (box.maxWidth - gap * (tiles.length - 1)) / tiles.length - _Kpi.inset.horizontal - 2;
        final fits = tiles.every((tile) =>
            longestPieceWidth(context, tile.label, text.labelSmall) <= inner && textWidth(context, tile.value, _Kpi.valueStyle(text)) <= inner);
        final columns = fits ? tiles.length : 2;
        return Column(
          spacing: gap,
          children: [
            for (var i = 0; i < tiles.length; i += columns)
              Row(spacing: gap, children: [for (final tile in tiles.skip(i).take(columns)) _Kpi(value: tile.value, label: tile.label)]),
          ],
        );
      });
}

class _Kpi extends StatelessWidget {
  const _Kpi({required this.value, required this.label});

  static const inset = EdgeInsets.fromLTRB(10, 8, 6, 8);
  static TextStyle? valueStyle(TextTheme text) => text.titleLarge?.copyWith(fontSize: 19);

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    return Expanded(
      child: Container(
        padding: inset,
        decoration: BoxDecoration(
          color: tokens.paper,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: tokens.hairline),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(value, style: valueStyle(text)),
            Text(label, style: text.labelSmall?.copyWith(color: tokens.textMuted)),
          ],
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.scores, required this.names, this.onRow});

  final String title;
  final Map<String, Score> scores;
  final Map<String, String> names;
  final ValueChanged<String>? onRow;

  @override
  Widget build(BuildContext context) {
    final rows = [
      for (final MapEntry(:key, :value) in scores.entries)
        if (value.numUnits > 0) (id: key, score: value),
    ]..sort((a, b) => b.score.numMeters.compareTo(a.score.numMeters));
    if (rows.isEmpty) return const SizedBox.shrink();
    final text = Theme.of(context).textTheme;
    final tokens = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        Text(title, style: text.titleSmall),
        const SizedBox(height: 4),
        for (final row in rows)
          InkWell(
            onTap: onRow == null ? null : () => onRow!(row.id),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 5,
                children: [
                  Row(
                    spacing: 8,
                    children: [
                      Expanded(
                        child: Text(
                          nameIn(names, row.id),
                          style: text.bodyMedium,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text(
                        '${kmLabel(row.score.numMeters)} km',
                        style: text.bodySmall?.copyWith(fontFeatures: tabularFigures),
                      ),
                      Text(
                        percentLabel(row.score),
                        style: text.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: tokens.text,
                          fontFeatures: tabularFigures,
                        ),
                      ),
                    ],
                  ),
                  Meter(ratio: row.score.ratio),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
