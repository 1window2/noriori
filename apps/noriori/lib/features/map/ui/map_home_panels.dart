// 지도 화면 위에 얹는 판과 단추. 상태는 지도 화면(map_home_screen.dart)이 쥐고 여기 위젯은 그리기만 한다.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/map_floating.dart';
import '../../../app/widgets/pills.dart';
import '../../../app/widgets/tap_semantics.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../i18n/strings.g.dart';
import '../map_style.dart';

export '../../../app/widgets/map_floating.dart';

/// 지도 위 판 묶음. 자리가 모자랄 때만 굴러간다. 판이 없는 빈 곳의 손길은 지도로 그대로 지나간다
class MapPanelColumn extends StatelessWidget {
  const MapPanelColumn({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        primary: false,
        hitTestBehavior: HitTestBehavior.deferToChild,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: children),
      );
}

/// 지도 위의 필터 칩 묶음: 승차만·폐선·역 이름·도도부현(내장 배경이 있을 때만, [heatChip])·연도 (DESIGN §7.2).
/// 어느 칩을 켤 수 있는지와 누름은 지도 화면이 정한다
class MapFilterChips extends StatelessWidget {
  const MapFilterChips({
    super.key,
    required this.onlyRidden,
    required this.showClosed,
    required this.showNames,
    required this.heatChip,
    required this.heat,
    required this.year,
    required this.onRidden,
    required this.onClosed,
    required this.onNames,
    required this.onHeat,
    required this.onYear,
  });

  final bool onlyRidden;
  final bool showClosed;
  final bool showNames;
  final bool heatChip;
  final bool heat;
  final bool year;
  final VoidCallback onRidden;
  final VoidCallback onClosed;
  final VoidCallback onNames;
  final VoidCallback onHeat;
  final VoidCallback onYear;

  @override
  Widget build(BuildContext context) {
    final t = context.t.map;
    return FilterPillRow(
      left: 0,
      clip: Clip.none,
      // 칩은 짧은 이름(map.chip.*)을 쓴다. 범례 시트는 긴 이름 그대로다 (14회차)
      pills: [
        FilterPill(
          label: t.chip.ridden,
          selected: onlyRidden,
          elevated: true,
          onTap: onRidden,
        ),
        FilterPill(
          label: t.chip.closed,
          selected: showClosed,
          elevated: true,
          onTap: onClosed,
        ),
        FilterPill(
          label: t.chip.names,
          selected: showNames,
          elevated: true,
          onTap: onNames,
        ),
        if (heatChip)
          FilterPill(
            label: t.chip.heat,
            selected: heat,
            elevated: true,
            onTap: onHeat,
          ),
        FilterPill(
          label: t.chip.year,
          selected: year,
          elevated: true,
          onTap: onYear,
        ),
      ],
    );
  }
}

/// 지도 스타일 단추. 전국 보기 단추 위에 같은 크기로 둔다. 플레인이 아닐 때는 고른 칩처럼 먹색 바탕에 흰 아이콘이다
/// (파랑은 탄 구간과 기록 동작에만 쓴다, DESIGN §7.1)
class MapStyleButton extends StatelessWidget {
  const MapStyleButton({super.key, required this.chosen, required this.tooltip, required this.onPressed});

  final bool chosen;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Semantics(
      selected: chosen,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: chosen ? tokens.text : tokens.paper,
          borderRadius: BorderRadius.circular(14),
          // 고르지 않은 단추는 전국 보기 단추(MapFloating)와 같은 구분선 테다. 먹색 단추는 테가 없다
          border: chosen ? null : Border.all(color: tokens.hairline),
          boxShadow: softShadow,
        ),
        child: IconButton(
          tooltip: tooltip,
          icon: Icon(chosen ? Icons.layers : Icons.layers_outlined, size: 22, color: chosen ? tokens.surface : tokens.text),
          onPressed: onPressed,
        ),
      ),
    );
  }
}

/// 지도가 첫 그림을 그리기 전의 덮개. Android의 지도 면은 스타일을 다 읽기 전에 검게 비치므로 지도 바탕색으로 덮었다가 걷는다.
/// 씌울 때는 바로, 걷을 때는 서서히다. 손길은 막지 않는다
class MapStartCover extends StatelessWidget {
  const MapStartCover({super.key, required this.color, required this.covered});

  final Color color;
  final bool covered;

  static const fade = Duration(milliseconds: 200);

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: AnimatedOpacity(
          opacity: covered ? 1 : 0,
          duration: covered ? Duration.zero : fade,
          child: ColoredBox(color: color),
        ),
      );
}

/// 지도 위쪽 상태 표시줄 자리를 땅색으로 흐리게 덮는 띠. 시계·배터리 글자가 지도 선·이름 위에서도 읽힌다.
/// 땅색 토큰을 따르므로 라이트·다크 모두 맞고, 손길은 지도로 그대로 지나간다 (14회차)
class MapTopScrim extends StatelessWidget {
  const MapTopScrim({super.key});

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      height: MediaQuery.paddingOf(context).top + 12,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [tokens.land.withValues(alpha: 0.9), tokens.land.withValues(alpha: 0)],
            ),
          ),
        ),
      ),
    );
  }
}

/// 히트맵 범례. 칠하는 단계와 같은 옅기로 그린다.
/// 옅은 단계도 판(paper) 위에서 보이게 칸을 키우고 가는 테를 두른다 (14회차). 화면 읽기는 무엇의 %인지와 함께 한 번에 읽는다
class MapHeatLegend extends StatelessWidget {
  const MapHeatLegend({super.key});

  /// 한 단계 칸 크기
  static const swatch = Size(24, 10);

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: MapFloating(
        child: MergeSemantics(
          child: Semantics(
            label: context.t.map.legendHeat,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              // 좁은 화면과 큰 글자에서는 줄째 줄인다
              child: FittedBox(fit: BoxFit.scaleDown, child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 3,
                children: [
                  Text('0%', style: Theme.of(context).textTheme.labelSmall),
                  for (final opacity in heatLevels)
                    SizedBox.fromSize(
                      size: swatch,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: tokens.lineRidden.withValues(alpha: opacity),
                          border: Border.all(color: tokens.hairline, width: 0.5),
                        ),
                      ),
                    ),
                  Text('50%+', style: Theme.of(context).textTheme.labelSmall),
                ],
              )),
            ),
          ),
        ),
      ),
    );
  }
}

/// 타임 슬라이더. 수록 기준일의 해부터 올해까지 고른다.
class MapYearPanel extends StatelessWidget {
  const MapYearPanel({super.key, required this.year, required this.first, required this.last, required this.onChanged});

  final int year;

  /// 수록 기준일의 해. 팩이 정한다.
  final int first;

  /// 올해.
  final int last;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    // 수록 기준일의 해가 올해거나(고를 해가 하나) 기기의 날짜가 뒤로 가면 해가 범위를 벗어난다. 막대가 받는 값은 늘 범위 안이다
    final single = last <= first;
    final shown = single ? first : year.clamp(first, last);
    final style = Theme.of(context).textTheme.titleMedium?.copyWith(fontFeatures: tabularFigures);
    String label(int year) => context.t.stats.yearLabel(year: year);
    // 숫자 폭이 같고 칸 폭도 정해져 있어 끄는 동안 막대가 흔들리지 않는다
    final room = math.max(textWidth(context, label(first), style), textWidth(context, label(last), style)).ceilToDouble() + 1;
    return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: MapFloating(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 6, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    SizedBox(width: room, child: Text(label(shown), style: style, maxLines: 1, softWrap: false)),
                    Expanded(
                      child: Slider(
                        value: shown.toDouble(),
                        min: first.toDouble(),
                        max: single ? first + 1.0 : last.toDouble(),
                        divisions: single ? null : last - first,
                        semanticFormatterCallback: (value) => label(value.round()),
                        onChanged: single ? null : (value) => onChanged(value.round()),
                      ),
                    ),
                  ],
                ),
                NoticeText(context.t.map.yearHint, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
        ),
      );
  }
}

/// 맨 위 검색 막대. 왼쪽은 찾기 화면을 여는 자리, 오른쪽 끝은 지금 완주율이다. 완주율은 찾기를 열지 않고 탄 거리의 말풍선([MapTopBar])을 여닫는다.
class MapSearchBar extends StatelessWidget {
  const MapSearchBar({super.key, required this.label, required this.score, required this.open, required this.onSearch, required this.onScore});

  static const height = 48.0;

  final String label;
  final Score? score;

  /// 말풍선이 열려 있다.
  final bool open;
  final VoidCallback onSearch;

  /// 완주율을 눌렀다. 완주율을 아직 모르면 null이고 눌러도 아무 일이 없다.
  final VoidCallback? onScore;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final percent = switch (score) { final score? => percentLabel(score), null => '–' };
    // Container는 테 굵기만큼 안쪽을 좁힌다. 두 단추의 누르는 높이가 48dp 아래로 내려가지 않게 테는 그리기만 한다
    return SizedBox(
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: tokens.paper,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: tokens.hairline),
          boxShadow: softShadow,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: TapSemantics(
                container: true,
                label: label,
                onTap: onSearch,
                child: GestureDetector(
                  key: const ValueKey('map-search'),
                  behavior: HitTestBehavior.opaque,
                  onTap: onSearch,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 14),
                    child: Row(
                      spacing: 8,
                      children: [
                        Icon(Icons.search, size: 20, color: tokens.textMuted),
                        Expanded(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.bodyMedium?.copyWith(fontSize: 15, color: tokens.textMuted),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            // 완주율은 지금 노선망 기준이라 「현재」 꼬리표를 붙이지 않는다. 사용자는 원래 지금 노선의 몇 %를 탔는지를 기대한다 (사용자 결정 2026-11-17)
            TapSemantics(
              container: true,
              expanded: open,
              enabled: onScore != null,
              label: context.t.map.completion(percent: percent),
              onTap: onScore,
              child: GestureDetector(
                key: const ValueKey('map-score'),
                behavior: HitTestBehavior.opaque,
                // 완주율을 모를 때도 누름을 삼킨다. 아래의 찾기나 지도로 새지 않는다
                onTap: onScore ?? () {},
                child: Container(
                  constraints: const BoxConstraints(minWidth: 48),
                  padding: const EdgeInsets.only(left: 8, right: 6),
                  alignment: Alignment.center,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                    decoration: BoxDecoration(color: tokens.text, borderRadius: BorderRadius.circular(999)),
                    child: Text(percent, style: text.titleSmall?.copyWith(fontSize: 15, color: tokens.surface)),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 지도 맨 위의 검색 막대와 필터 칩([chips]). 완주율을 누르면 탄 거리의 말풍선(「1,234.5 / 27,000.0 km」)이 칩 줄 위에 뜬다. 말풍선은 높이를 바꾸지 않아
/// 아래의 판과 단추가 움직이지 않는다 (DESIGN §7.2).
///
/// 말풍선은 다시 누르거나 찾기를 열거나 다른 탭으로 가면 바로 닫히고, 그대로 두면 [stay] 뒤에 흐려지며 닫힌다. 화면 읽기를 켜 두었으면 다 들을 때까지
/// 저절로 닫지 않는다.
class MapTopBar extends StatefulWidget {
  const MapTopBar({super.key, required this.label, required this.score, required this.onSearch, required this.chips});

  final String label;
  final Score? score;
  final VoidCallback onSearch;
  final Widget chips;

  static const stay = Duration(seconds: 5);
  static const fade = Duration(milliseconds: 150);

  @override
  State<MapTopBar> createState() => _MapTopBarState();
}

class _MapTopBarState extends State<MapTopBar> with SingleTickerProviderStateMixin {
  late final _shown = AnimationController(vsync: this, duration: MapTopBar.fade);
  late final _curve = CurvedAnimation(parent: _shown, curve: Curves.easeOut);
  Timer? _timer;
  bool _open = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 다른 탭으로 가면 시계가 멈춘다. 돌아왔을 때 떠 있지 않게 닫는다
    final active = TickerMode.valuesOf(context).enabled;
    final reading = MediaQuery.accessibleNavigationOf(context);
    if (!_open) return;
    active ? _wait(reading) : _close();
  }

  @override
  void didUpdateWidget(MapTopBar old) {
    super.didUpdateWidget(old);
    if (widget.score == null && _open) _close();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _curve.dispose();
    _shown.dispose();
    super.dispose();
  }

  /// 저절로 닫힐 때를 새로 센다.
  void _wait(bool reading) {
    _timer?.cancel();
    _timer = reading ? null : Timer(MapTopBar.stay, () => setState(() => _close(fade: true)));
  }

  void _close({bool fade = false}) {
    _timer?.cancel();
    _timer = null;
    _open = false;
    fade ? _shown.reverse() : _shown.value = 0;
  }

  void _toggle() => setState(() {
        if (_open) return _close();
        _open = true;
        _shown.forward();
        _wait(MediaQuery.accessibleNavigationOf(context));
      });

  void _search() {
    if (_open) setState(_close);
    widget.onSearch();
  }

  @override
  Widget build(BuildContext context) => Stack(
        clipBehavior: Clip.none,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MapSearchBar(label: widget.label, score: widget.score, open: _open, onSearch: _search, onScore: widget.score == null ? null : _toggle),
              widget.chips,
            ],
          ),
          if (widget.score case final score?)
            Positioned.fill(
              top: MapSearchBar.height + 6,
              child: Align(
                alignment: Alignment.topRight,
                child: AnimatedBuilder(
                  animation: _shown,
                  builder: (context, child) => _shown.isDismissed ? const SizedBox.shrink() : child!,
                  child: FadeTransition(
                    opacity: _curve,
                    child: ScaleTransition(
                      alignment: Alignment.topRight,
                      scale: Tween(begin: 0.96, end: 1.0).animate(_curve),
                      child: _RiddenBubble(score: score),
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
}

/// 탄 거리의 말풍선. 누름이 아래의 칩이나 지도로 새지 않는다.
class _RiddenBubble extends StatelessWidget {
  const _RiddenBubble({required this.score});

  final Score score;

  @override
  Widget build(BuildContext context) {
    final t = context.t.stats;
    final ridden = kmLabel(score.numMeters), total = kmLabel(score.denMeters);
    return Semantics(
      key: const ValueKey('map-ridden'),
      container: true,
      liveRegion: true,
      label: t.spokenRidden(num: ridden, den: total),
      child: ExcludeSemantics(
        child: AbsorbPointer(
          child: MapFloating(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  t.rodeOf(num: ridden, den: total),
                  maxLines: 1,
                  softWrap: false,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700, fontFeatures: tabularFigures),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
