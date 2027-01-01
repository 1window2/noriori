import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/lead_trail_row.dart';
import '../../../app/widgets/nav_tile.dart' show pageGutter;
import '../../../app/widgets/pills.dart';
import '../../../app/widgets/summary_actions.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../i18n/strings.g.dart';
import '../controller/ride_query_controller.dart';

/// 탑승 기록 목록의 [필터] [정렬] [검색] 단추 (DESIGN §8.2). 기록 탭 제목 줄과 `/rides` 화면의 앱 바가 같이 쓴다.
/// 기본값에서 벗어난 필터·정렬은 먹색의 꽉 찬 그림에 작은 점이 붙는다([_ActiveIcon]). 파랑은 탄 구간과 기록 동작의 색이라 쓰지 않는다.
class RideQueryActions extends ConsumerWidget {
  const RideQueryActions({super.key, required this.scope});

  final RideScope scope;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final query = ref.watch(rideQueryProvider(scope));
    final controller = ref.read(rideQueryProvider(scope).notifier);
    final t = context.t.record;
    final ink = context.tokens.text;
    final filtered = !query.filter.isDefault;
    final sorted = !query.sort.isDefault;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: filtered ? t.filterActive : t.filterButton,
          isSelected: filtered,
          icon: const Icon(Icons.filter_alt_outlined),
          selectedIcon: const _ActiveIcon(Icons.filter_alt),
          onPressed: () async {
            final next = await showRideFilterDialog(context, query.filter);
            if (next != null) controller.setFilter(next);
          },
        ),
        IconButton(
          tooltip: sorted ? t.sortActive : t.sortButton,
          isSelected: sorted,
          icon: const Icon(Icons.swap_vert),
          selectedIcon: const _ActiveIcon(Icons.swap_vert_circle),
          onPressed: () async {
            final next = await showRideSortDialog(context, query.sort);
            if (next != null) controller.setSort(next);
          },
        ),
        IconButton(
          tooltip: query.searchOpen ? t.searchClose : t.search,
          isSelected: query.searchOpen,
          icon: const Icon(Icons.search),
          selectedIcon: Icon(Icons.search, color: ink),
          onPressed: controller.toggleSearch,
        ),
      ],
    );
  }
}

/// 켜진 필터·정렬의 그림. 꽉 찬 먹색 그림의 오른쪽 위에 바탕색 테를 두른 점을 얹는다.
class _ActiveIcon extends StatelessWidget {
  const _ActiveIcon(this.icon);

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Icon(icon, color: tokens.text),
        PositionedDirectional(
          top: -2,
          end: -2,
          child: Container(
            key: const ValueKey('query-active-dot'),
            width: 9,
            height: 9,
            decoration: BoxDecoration(color: tokens.text, shape: BoxShape.circle, border: Border.all(color: tokens.surface, width: 1.5)),
          ),
        ),
      ],
    );
  }
}

/// 목록 위의 실시간 검색 줄. 글자를 칠 때마다 목록이 바뀐다. X는 검색어를 지우고 줄을 닫는다.
class RideSearchBar extends ConsumerStatefulWidget {
  const RideSearchBar({super.key, required this.scope});

  final RideScope scope;

  @override
  ConsumerState<RideSearchBar> createState() => _RideSearchBarState();
}

class _RideSearchBarState extends ConsumerState<RideSearchBar> {
  late final _controller = TextEditingController(text: ref.read(rideQueryProvider(widget.scope)).text);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t.record;
    final query = ref.read(rideQueryProvider(widget.scope).notifier);
    // 「필터 초기화」는 검색 줄을 열어 둔 채 검색어를 지운다. 칸의 글자도 따라 지운다
    ref.listen(rideQueryProvider(widget.scope).select((query) => query.text), (_, text) {
      if (text != _controller.text) _controller.text = text;
    });
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: pageGutter, vertical: 8),
      child: TextField(
        controller: _controller,
        autofocus: true,
        textInputAction: TextInputAction.search,
        onChanged: query.setText,
        decoration: InputDecoration(
          isDense: true,
          hintText: t.searchHint,
          prefixIcon: const Icon(Icons.search),
          suffixIcon: IconButton(
            tooltip: t.searchClose,
            icon: const Icon(Icons.close),
            onPressed: query.closeSearch,
          ),
          border: const OutlineInputBorder(),
        ),
      ),
    );
  }
}

/// 팝업 아래의 [초기화] … [취소] [확인]. 초기화는 팝업 안의 선택만 기본값으로 되돌린다.
/// 셋은 한 줄이다. 줄에 들지 않을 만큼 좁으면 [취소] [확인]만 다음 줄 끝으로 내려간다(넘치지 않는다).
List<Widget> _dialogActions(BuildContext context, {required VoidCallback onReset, required VoidCallback onApply}) {
  final t = context.t.record;
  return [
    LeadTrailRow(
      lead: TextButton(style: SummaryActions.compactText, onPressed: onReset, child: Text(t.reset)),
      trail: Wrap(
        alignment: WrapAlignment.end,
        spacing: 4,
        children: [
          TextButton(style: SummaryActions.compactText, onPressed: () => Navigator.pop(context), child: Text(t.cancel)),
          FilledButton(style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 14)), onPressed: onApply, child: Text(t.apply)),
        ],
      ),
    ),
  ];
}

/// 좁은 화면에서도 체크 줄과 단추가 들어가게 팝업의 바깥 여백과 단추 줄의 안쪽 여백을 줄인다.
const _dialogInset = EdgeInsets.symmetric(horizontal: 16, vertical: 24);
const _actionsPadding = EdgeInsets.fromLTRB(16, 0, 16, 24);

/// 팝업 본문의 좌우 여백.
const _bodyInset = 24.0;

/// 방향 단추의 폭. 팝업은 본문의 제 크기를 재는데 [SlidingChoice]는 그 물음에 답할 수 없어([LayoutBuilder]) 크기를 정해 준다:
/// 두 이름이 줄지 않고 들어가는 폭이고, 화면에서 여백을 뺀 폭을 넘지 않는다(넘으면 이름을 줄인다).
double _directionWidth(BuildContext context, List<String> labels) {
  final room = MediaQuery.sizeOf(context).width - _dialogInset.horizontal - _bodyInset * 2;
  final style = Theme.of(context).textTheme.labelLarge;
  final widest = labels.map((label) => textWidth(context, label, style)).reduce(math.max);
  return math.min(room, (widest + 24) * labels.length + 8);
}

Widget _sectionHead(BuildContext context, String label) => Padding(
      padding: const EdgeInsets.fromLTRB(_bodyInset, 12, _bodyInset, 4),
      child: Semantics(
        header: true,
        child: Text(label, style: Theme.of(context).textTheme.titleSmall?.copyWith(color: context.tokens.textMuted)),
      ),
    );

/// 필터 팝업. 확인을 누르면 고른 값을, 취소하면 null을 돌려준다.
Future<RideFilter?> showRideFilterDialog(BuildContext context, RideFilter current) => showDialog<RideFilter>(
      context: context,
      builder: (context) {
        var draft = current;
        return StatefulBuilder(
          builder: (context, setState) {
            final t = context.t.record;
            Widget check(String label, bool value, RideFilter Function(bool on) next) => CheckboxListTile(
                  dense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: _bodyInset),
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(label),
                  value: value,
                  onChanged: (on) => setState(() => draft = next(on ?? false)),
                );
            return AlertDialog(
              title: Text(t.filterTitle),
              insetPadding: _dialogInset,
              scrollable: true,
              contentPadding: const EdgeInsets.only(top: 8, bottom: 8),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _sectionHead(context, t.matchScope),
                  check(t.matchFrom, draft.matchFrom, (on) => draft.copyWith(matchFrom: on)),
                  check(t.matchTo, draft.matchTo, (on) => draft.copyWith(matchTo: on)),
                  check(t.matchVia, draft.matchVia, (on) => draft.copyWith(matchVia: on)),
                  _sectionHead(context, t.lines),
                  check(context.t.common.jr, draft.jr, (on) => draft.copyWith(jr: on)),
                  check(context.t.common.nonJr, draft.nonJr, (on) => draft.copyWith(nonJr: on)),
                  _sectionHead(context, t.source),
                  check(t.sourceManual, draft.manual, (on) => draft.copyWith(manual: on)),
                  check(t.sourceNoritsubushi, draft.imported, (on) => draft.copyWith(imported: on)),
                  // 탄 기록과 예정 기록(「곧 탈 구간」, DESIGN §5.5)
                  _sectionHead(context, context.t.planned.section),
                  check(context.t.planned.ridden, draft.ridden, (on) => draft.copyWith(ridden: on)),
                  check(context.t.planned.badge, draft.planned, (on) => draft.copyWith(planned: on)),
                ],
              ),
              actionsPadding: _actionsPadding,
              actions: _dialogActions(
                context,
                onReset: () => setState(() => draft = const RideFilter()),
                onApply: () => Navigator.pop(context, draft),
              ),
            );
          },
        );
      },
    );

/// 정렬 팝업. 확인을 누르면 고른 값을, 취소하면 null을 돌려준다.
Future<RideSort?> showRideSortDialog(BuildContext context, RideSort current) => showDialog<RideSort>(
      context: context,
      builder: (context) {
        var draft = current;
        return StatefulBuilder(
          builder: (context, setState) {
            final t = context.t.record;
            final keys = {
              RideSortKey.rideDate: t.byRideDate,
              RideSortKey.distance: t.byDistance,
              RideSortKey.added: t.byAdded,
              RideSortKey.updated: t.byUpdated,
            };
            return AlertDialog(
              title: Text(t.sortTitle),
              insetPadding: _dialogInset,
              scrollable: true,
              contentPadding: const EdgeInsets.only(top: 8, bottom: 8),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _sectionHead(context, t.sortOrder),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: _bodyInset, vertical: 4),
                    child: SizedBox(
                      width: _directionWidth(context, [t.descending, t.ascending]),
                      height: SlidingChoice.height,
                      child: SlidingChoice<bool>(
                        values: const [true, false],
                        label: (descending) => descending ? t.descending : t.ascending,
                        selected: draft.descending,
                        onChanged: (descending) => setState(() => draft = draft.copyWith(descending: descending)),
                      ),
                    ),
                  ),
                  _sectionHead(context, t.sortBy),
                  RadioGroup<RideSortKey>(
                    groupValue: draft.key,
                    onChanged: (key) => setState(() => draft = draft.copyWith(key: key)),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final MapEntry(:key, value: label) in keys.entries)
                          RadioListTile<RideSortKey>(
                            dense: true,
                            contentPadding: const EdgeInsets.symmetric(horizontal: _bodyInset),
                            value: key,
                            title: Text(label),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              actionsPadding: _actionsPadding,
              actions: _dialogActions(
                context,
                onReset: () => setState(() => draft = const RideSort()),
                onApply: () => Navigator.pop(context, draft),
              ),
            );
          },
        );
      },
    );
