// 지도 화면 위에 얹는 판과 단추. 상태는 지도 화면(map_home_screen.dart)이 쥐고 여기 위젯은 그리기만 한다.
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/pills.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../i18n/strings.g.dart';
import '../map_style.dart';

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

/// 지도 위에 뜬 판. 범례, 타임 슬라이더, 전국 보기 단추가 같이 쓴다.
/// 가는 구분선 테를 둘러 밝은 지도(라이트의 크림 땅, 일반 지도의 흰 길)와 어두운 지도 모두에서 판의 끝이 보인다
class MapFloating extends StatelessWidget {
  const MapFloating({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: context.tokens.paper,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: context.tokens.hairline),
          boxShadow: softShadow,
        ),
        child: child,
      );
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
              child: Row(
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
              ),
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
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: MapFloating(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 6, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(context.t.stats.yearLabel(year: year), style: Theme.of(context).textTheme.titleMedium),
                    Expanded(
                      child: Slider(
                        value: year.toDouble(),
                        min: first.toDouble(),
                        max: last.toDouble(),
                        divisions: last - first,
                        semanticFormatterCallback: (value) => context.t.stats.yearLabel(year: value.round()),
                        onChanged: (value) => onChanged(value.round()),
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

/// 맨 위 검색 막대. 오른쪽 끝에 지금 완주율을 둔다. 누르면 찾기 화면을 연다
class MapSearchBar extends StatelessWidget {
  const MapSearchBar({super.key, required this.label, required this.score});

  final String label;
  final Score? score;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final value = score;
    return Semantics(
      button: true,
      child: GestureDetector(
        onTap: () => context.push('/search'),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
          decoration: BoxDecoration(
            color: tokens.paper,
            borderRadius: BorderRadius.circular(999),
            boxShadow: softShadow,
          ),
          child: Row(
            spacing: 8,
            children: [
              Icon(Icons.search, size: 20, color: tokens.textMuted),
              Expanded(
                child: Text(label, style: text.bodyMedium?.copyWith(fontSize: 15, color: tokens.textMuted)),
              ),
              // 완주율은 지금 노선망 기준이라 「현재」 꼬리표를 붙이지 않는다. 사용자는 원래 지금 노선의 몇 %를 탔는지를 기대한다 (사용자 결정 2026-11-17)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(color: tokens.text, borderRadius: BorderRadius.circular(999)),
                child: Text(
                  value == null ? '–' : percentLabel(value),
                  style: text.titleSmall?.copyWith(fontSize: 15, color: tokens.surface),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
