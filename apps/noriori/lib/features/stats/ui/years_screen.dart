import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/session_providers.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/app_bar_title.dart';
import '../../../app/widgets/load_error.dart';
import '../../../app/widgets/nav_tile.dart' show pageGutter;
import '../../../app/widgets/pills.dart';
import '../../../app/widgets/tap_semantics.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../i18n/strings.g.dart';
import '../controller/stats_controller.dart';

enum _Metric { distance, rides, fresh }

const _minSlots = 6;

/// 한 화면에 보이는 막대 수. 해가 이보다 많으면 가로로 민다.
const _visibleSlots = 12;

/// 막대 사이의 틈.
const _barGap = 6.0;

/// 연도별 그래프. 막대를 누르면 그해 숫자로 바뀐다.
class YearsScreen extends ConsumerStatefulWidget {
  const YearsScreen({super.key});

  @override
  ConsumerState<YearsScreen> createState() => _YearsScreenState();
}

class _YearsScreenState extends ConsumerState<YearsScreen> {
  _Metric _metric = _Metric.distance;
  int? _picked;

  int _value(YearStat stat) => switch (_metric) {
        _Metric.distance => stat.km10 * 100,
        _Metric.rides => stat.rides,
        _Metric.fresh => stat.newMeters,
      };

  String _label(YearStat stat) => switch (_metric) {
        _Metric.rides => context.t.years.rides(n: stat.rides),
        _ => '${kmLabel(_value(stat))} km',
      };

  @override
  Widget build(BuildContext context) {
    final t = context.t.years;
    final text = Theme.of(context).textTheme;
    final loaded = ref.watch(rideDaysProvider);
    final rides = loaded.value;
    // 읽는 중이나 실패를 「기록 없음」으로 보이지 않는다
    if (rides == null) {
      return Scaffold(
        appBar: AppBar(title: AppBarTitle(t.title)),
        body: loaded.hasError
            ? LoadError(loaded.error, onRetry: () => ref.invalidate(rideSummariesProvider))
            : const Center(child: CircularProgressIndicator()),
      );
    }
    // 막대나 알약을 누를 때마다 다시 구하지 않는다
    final stats = ref.watch(yearlyStatsProvider);
    final current = stats.isEmpty
        ? null
        : stats.firstWhere((stat) => stat.year == _picked, orElse: () => stats.last);
    final top = stats.isEmpty ? 1 : stats.map(_value).reduce((a, b) => a > b ? a : b);
    final most = stats.isEmpty ? null : stats.reduce((a, b) => b.km10 > a.km10 ? b : a);
    // 모든 해가 0 km면 가장 많이 탄 해가 없다
    final busiest = most == null || most.km10 <= 0 ? null : most;
    return Scaffold(
      appBar: AppBar(title: AppBarTitle(t.title)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          FilterPillRow(
            pills: [
              for (final (metric, label) in [
                (_Metric.distance, t.distance),
                (_Metric.rides, t.count),
                (_Metric.fresh, t.fresh),
              ])
                FilterPill(
                  label: label,
                  selected: _metric == metric,
                  onTap: () => setState(() => _metric = metric),
                ),
            ],
          ),
          if (current == null)
            Padding(padding: const EdgeInsets.all(32), child: Center(child: Text(t.empty)))
          else ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(pageGutter, 16, pageGutter, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_label(current), style: text.headlineMedium),
                  Text(context.t.stats.yearLabel(year: current.year), style: text.bodySmall),
                  const SizedBox(height: 16),
                  SizedBox(
                    height: 180,
                    // 해가 많으면 모든 해를 가로로 밀어 본다. 처음에는 가장 최근 해가 보인다
                    child: LayoutBuilder(
                      builder: (context, box) {
                        final scrolls = stats.length > _visibleSlots;
                        final slot = (box.maxWidth - _barGap * (_visibleSlots - 1)) / _visibleSlots;
                        final bars = Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          spacing: _barGap,
                          children: [
                            // 해가 적어도 막대 하나가 화면을 다 차지하지 않게 칸 수를 지킨다
                            for (var i = stats.length; i < _minSlots; i++) const Spacer(),
                            for (final stat in stats)
                              () {
                                final bar = _Bar(
                                  label: '${context.t.stats.yearLabel(year: stat.year)}, ${_label(stat)}',
                                  stat: stat,
                                  ratio: top == 0 ? 0 : _value(stat) / top,
                                  selected: stat.year == current.year,
                                  onTap: () => setState(() => _picked = stat.year),
                                );
                                return scrolls ? SizedBox(width: slot, child: bar) : Expanded(child: bar);
                              }(),
                          ],
                        );
                        if (!scrolls) return bars;
                        return SingleChildScrollView(
                          key: const ValueKey('years-scroll'),
                          scrollDirection: Axis.horizontal,
                          reverse: true,
                          child: bars,
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (busiest != null)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: pageGutter),
                title: Text(t.busiest),
                trailing: Text(context.t.stats.yearLabel(year: busiest.year)),
              ),
          ],
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: pageGutter),
            title: Text(t.undated),
            subtitle: NoticeText(t.undatedHint),
            trailing: Text(t.rides(n: undatedRides(rides))),
          ),
        ],
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.label, required this.stat, required this.ratio, required this.selected, required this.onTap});

  /// 읽는 글. 해와 그 해의 값이다. 막대 높이만으로는 값을 알 수 없다
  final String label;
  final YearStat stat;
  final double ratio;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    return TapSemantics(
      label: label,
      selected: selected,
      onTap: onTap,
      child: InkWell(
      onTap: onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        spacing: 4,
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: FractionallySizedBox(
                heightFactor: ratio == 0 ? 0 : ratio.clamp(0.02, 1),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: selected ? tokens.lineRidden : tokens.lineRiddenSoft,
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                  ),
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ),
          Text('${stat.year % 100}'.padLeft(2, '0'), style: text.labelSmall?.copyWith(color: tokens.textMuted)),
        ],
      ),
      ),
    );
  }
}
