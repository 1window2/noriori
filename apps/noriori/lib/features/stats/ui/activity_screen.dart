import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/date_text.dart';
import '../../../app/session_providers.dart';
import '../../../app/shown_name.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../app/widgets/app_bar_title.dart';
import '../../../app/widgets/load_error.dart';
import '../../../app/widgets/long_word.dart';
import '../../../app/widgets/nav_tile.dart' show pageGutter;
import '../../../app/widgets/text_rules.dart';
import '../../../app/widgets/pills.dart';
import '../../../i18n/strings.g.dart';

/// 활동 캘린더. 세로가 요일, 가로가 주다. 옆으로 넘겨 한 해를 보고, 칸을 누르면 그날 기록이 아래에 나온다.
class ActivityScreen extends ConsumerStatefulWidget {
  const ActivityScreen({super.key});

  @override
  ConsumerState<ActivityScreen> createState() => _ActivityScreenState();
}

class _ActivityScreenState extends ConsumerState<ActivityScreen> {
  int? _year;
  String? _day;

  @override
  Widget build(BuildContext context) {
    final t = context.t.years;
    final text = Theme.of(context).textTheme;
    final today = ref.watch(todayProvider);
    final thisYear = int.parse(today.substring(0, 4));
    final loaded = ref.watch(rideDaysProvider);
    final rides = loaded.value;
    // 읽는 중이나 실패를 「기록 없음」으로 보이지 않는다
    if (rides == null) {
      return Scaffold(
        appBar: AppBar(title: AppBarTitle(t.activity)),
        body: loaded.hasError
            ? LoadError(loaded.error, onRetry: () => ref.invalidate(rideSummariesProvider))
            : const Center(child: CircularProgressIndicator()),
      );
    }
    final years = {
      for (final ride in rides)
        if (ride.exact) int.parse(ride.date!.substring(0, 4)),
      thisYear,
    }.toList()
      ..sort((a, b) => b.compareTo(a));
    // 고른 해의 기록을 모두 지우고 돌아오면 그 해는 목록에 없다. 남은 해로 옮기고 고른 날도 버린다
    final kept = _year == null || years.contains(_year);
    final year = kept ? _year ?? years.first : years.first;
    final days = dailyActivity(rides, year);
    final latest = days.isEmpty ? null : days.keys.reduce((a, b) => a.compareTo(b) > 0 ? a : b);
    final picked = (kept ? _day : null) ?? latest;
    final detail = picked == null ? null : days[picked];
    final summaries = ref.watch(rideSummariesProvider).value ?? const [];
    final network = ref.watch(networkProvider);
    return Scaffold(
      appBar: AppBar(title: AppBarTitle(t.activity)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          FilterPillRow(
            pills: [
              for (final item in years)
                FilterPill(
                  label: context.t.stats.yearLabel(year: item),
                  selected: item == year,
                  onTap: () => setState(() {
                    _year = item;
                    _day = null;
                  }),
                ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(pageGutter, 16, pageGutter, 8),
            child: _YearGrid(
              key: ValueKey(year),
              year: year,
              days: days,
              picked: picked,
              focus: year == thisYear ? today : (latest ?? '$year-01-01'),
              onPick: (day) => setState(() {
                _year = year;
                _day = day;
              }),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: pageGutter),
            child: Row(
              spacing: 12,
              children: [
                Expanded(child: NoticeText(t.activityHint, style: text.bodySmall)),
                const _ShadeScale(),
              ],
            ),
          ),
          if (picked != null) ...[
            const SizedBox(height: 8),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: pageGutter),
              title: Text(dateText(context.t, picked)),
              trailing: Text(
                detail == null ? t.noRides : '${t.rides(n: detail.rides)} · ${kmLabel(detail.km10 * 100)} km',
              ),
            ),
            for (final ride in summaries)
              if (ride.onExactDay && ride.date == picked)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: pageGutter),
                  title: LongWordText('${ride.fromLabel} → ${ride.toLabel}'),
                  subtitle: NoWidowText(rideLineText(context, ride)),
                  trailing: switch (ride.km10) {
                    null => null,
                    // 탄 역이나 내린 역의 km가 추정값이면 숫자 뒤에 `?`를 붙인다(54.1? km, DESIGN §4.5)
                    final km10 => Text(
                        '${kmLabelOf(km10 * 100, estimated: rideKmEstimated(network, fromLine: ride.lineId, from: ride.fromNode, toLine: ride.toLineId, to: ride.toNode, date: ride.date == null ? null : DateSpan.parse(ride.date!)))} km'),
                  },
                  onTap: () => context.push('/record/${ride.rideId.value}'),
                ),
          ],
        ],
      ),
    );
  }
}

/// 하루 칸과 진하기 눈금이 함께 쓰는 꼴. 탄 날이 없는 칸은 땅색에 구분선 테라 종이 바탕에서 빈 칸으로 보이고, 탄 날은 한 색의 진하기 셋이다.
BoxDecoration _shade(AppTokens tokens, int level, {bool picked = false}) => BoxDecoration(
      color: switch (level) {
        1 => tokens.lineRidden.withValues(alpha: .35),
        2 => tokens.lineRidden.withValues(alpha: .65),
        3 => tokens.lineRidden,
        _ => tokens.land,
      },
      borderRadius: BorderRadius.circular(3),
      border: picked
          ? Border.all(color: tokens.text, width: 1.5)
          : level == 0
              ? Border.all(color: tokens.hairline)
              : null,
    );

/// 안내 글 옆의 진하기 눈금. 뜻은 안내 글이 말하므로 화면 읽기에서는 뺀다.
class _ShadeScale extends StatelessWidget {
  const _ShadeScale();

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Row(
          key: const ValueKey('activity-scale'),
          mainAxisSize: MainAxisSize.min,
          spacing: 3,
          children: [
            for (var level = 0; level <= 3; level++)
              SizedBox.square(dimension: 12, child: DecoratedBox(decoration: _shade(context.tokens, level))),
          ],
        ),
      );
}

class _YearGrid extends StatefulWidget {
  const _YearGrid({
    super.key,
    required this.year,
    required this.days,
    required this.picked,
    required this.focus,
    required this.onPick,
  });

  final int year;
  final Map<String, DayActivity> days;
  final String? picked;

  /// 처음 보이는 날. 그 주가 오른쪽 끝에 온다.
  final String focus;
  final ValueChanged<String> onPick;

  @override
  State<_YearGrid> createState() => _YearGridState();
}

class _YearGridState extends State<_YearGrid> {
  static const _shownWeeks = 13;
  static const _gap = 3.0;

  /// 달 이름 줄의 가장 낮은 높이(글자 배율 1).
  static const _labelHeight = 18.0;

  ScrollController? _scroll;

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  String _key(DateTime day) =>
      '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final t = context.t;
    final labelStyle = Theme.of(context).textTheme.labelSmall?.copyWith(color: tokens.textMuted);
    // 달 이름 줄은 글자 배율을 따라 높아진다. 18로 못 박으면 큰 글자에서 첫 요일 줄과 겹친다
    final labelHeight = math.max(
      _labelHeight,
      MediaQuery.textScalerOf(context).scale((labelStyle?.fontSize ?? 11) * (labelStyle?.height ?? 1.3)) + 2,
    );
    final first = DateTime.utc(widget.year);
    final count = DateTime.utc(widget.year + 1).difference(first).inDays;
    final lead = first.weekday % 7;
    int week(int offset) => (lead + offset) ~/ 7;
    final weeks = week(count - 1) + 1;
    // 왼쪽 요일 열(월·수·금). 가장 넓은 글자에 맞춘 폭이고 옆으로 넘겨도 제자리에 있다
    final weekdays = t.years.weekHead;
    final dayColumn = weekdays.map((label) => textWidth(context, label, labelStyle)).fold(0.0, math.max) +
        6;
    return LayoutBuilder(
      builder: (context, box) {
        final gridWidth = box.maxWidth - dayColumn;
        final cell = (gridWidth - _gap * (_shownWeeks - 1)) / _shownWeeks;
        final step = cell + _gap;
        final width = weeks * step - _gap;
        final height = labelHeight + 7 * step - _gap;
        final focus = DateTime.parse('${widget.focus}T00:00:00Z').difference(first).inDays;
        final start = (week(focus) + 1) * step - _gap - gridWidth;
        final scroll = _scroll ??= ScrollController(
          initialScrollOffset: start.clamp(0, math.max(0, width - gridWidth)).toDouble(),
        );
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: dayColumn,
              height: height,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  // 줄은 일요일(0)부터다. 월·수·금은 1·3·5번째 줄이다
                  for (final (i, label) in weekdays.indexed)
                    Positioned(
                      top: labelHeight + (1 + i * 2) * step,
                      left: 0,
                      right: 0,
                      height: cell,
                      child: ExcludeSemantics(
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Text(label, style: labelStyle, maxLines: 1, softWrap: false),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            SizedBox(
              width: gridWidth,
              child: SingleChildScrollView(
                controller: scroll,
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: width,
                  height: height,
                  child: Stack(
                    children: [
                      for (var month = 1; month <= 12; month++)
                        Positioned(
                          top: 0,
                          left: week(DateTime.utc(widget.year, month).difference(first).inDays) * step,
                          // 달 머리는 짧은 이름이다. 날짜 글의 달 이름(t.date.months)은 그대로 둔다
                          child: Text(t.years.monthHead[month - 1], style: labelStyle),
                        ),
                      // 날짜 글자는 칸마다 한 번만 만든다
                      for (final (offset, day) in [for (var offset = 0; offset < count; offset++) _key(first.add(Duration(days: offset)))].indexed)
                        Positioned(
                          top: labelHeight + (lead + offset) % 7 * step,
                          left: week(offset) * step,
                          width: cell,
                          height: cell,
                          child: _Day(
                            key: ValueKey('day-$day'),
                            // 탄 날은 건수와 거리도 읽는다. 진하기(색)만으로는 전해지지 않는다
                            label: switch (widget.days[day]) {
                              null => day,
                              final ridden => '$day, ${t.years.rides(n: ridden.rides)} · ${kmLabel(ridden.km10 * 100)} km',
                            },
                            level: activityLevel(widget.days[day]),
                            picked: day == widget.picked,
                            onTap: () => widget.onPick(day),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Day extends StatelessWidget {
  const _Day({super.key, required this.label, required this.level, required this.picked, required this.onTap});

  /// 화면 읽기가 읽는 날짜. 칸에는 글이 없다
  final String label;

  /// 진하기 0~3([activityLevel])
  final int level;
  final bool picked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: picked,
        label: label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: DecoratedBox(decoration: _shade(context.tokens, level, picked: picked)),
        ),
      );
}
