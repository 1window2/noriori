import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/tap_semantics.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../i18n/strings.g.dart';
import '../controller/journey_controller.dart';
import '../controller/journey_display.dart';
import 'journey_choice_tile.dart';
import 'route_figure.dart';
import 'route_mini_map.dart';

// 후보 시트 (1.1.0 후보 표시, docs/research/v1.1.0-candidate-display.md §2·§3·§4).
// - 접힘(처음): 머리에 경로 그림 미니 띠. 타일을 누르면 고르고 닫는다.
// - 펼침: 위 = 세로 그림 칸(화면 높이 42%까지, 자체 스크롤), 아래 = 목록. 타일·갈래 누름은 고르기만 하고 「완료」로 닫는다.
// - 낮은 화면(가로, 나눈 화면): 그림 아래에 타일 하나가 들 자리가 없으면 제목 아래를 모두 한 목록으로 넘긴다. 그래서 어느 높이에서도
//   넘치지 않는다. 그림은 줄이지 않고 제 높이대로 두며, 갈래를 눌러도 목록으로 옮겨 가지 않는다(보던 그림이 화면 밖으로 나가지 않게).
// - 목록을 누르면 그림이, 그림 갈래를 누르면 목록이 따라 바뀐다(220 ms). 지금 경로의 갈래를 다시 누르면 선택 해제(저장 막힘).
// - 후보 밖 조합을 검증하는 동안은 목록·그림·완료·경유역 추가를 막는다. 결과는 시트 아래 떠 있는 알림(되돌리기 단추 없음).

/// 시트가 경유역 고르기로 가라고 돌려주는 값.
const viaPickResult = '\u0000via';

/// 그림·미니 띠 말고 목록 위에 붙박이는 것(제목·경유역 줄과 여백)의 높이와, 목록에 남길 타일 하나의 높이. 뒤는 글자 배율 1이다.
const _headHeight = 120.0;
const _tileRoom = 96.0;

/// 접힌 미니 띠와, 펼친 그림 칸 머리의 높이(글자 배율 1).
const _miniHeight = 120.0;
const _panelHead = 44.0;

/// 떠 있는 알림 한 줄(+ 함께 바뀐 구간).
final class RouteNotice {
  const RouteNotice(this.title, [this.detail]);

  final String title;
  final String? detail;
}

/// 시트와 상세가 함께 보는 고르기 상태. 고른 후보는 바로 상세에 반영된다(완료 없이 내려 닫아도 남는다).
final class RoutePick extends ChangeNotifier {
  /// 고른 후보의 칸 열. null이면 1번(기본 후보)이다.
  String? chosen;

  /// 그림에서 지금 경로의 갈래를 다시 눌러 선택을 풀었다. 저장을 막는다.
  bool cleared = false;

  /// 이어 탄 기록 전체 수정에서 저장된 경로의 칸 열. 전체 수정이 아니거나 저장된 경로를 한 줄로 펼 수 없으면 null이다
  /// (docs/research/v1.1.0-journey-list-design.md §4.3).
  String? storedKey;

  /// 저장된 경로를 쓰는 중이다. 칸 열이 같은 후보를 골라도 저장된 경로다(번호만 그 후보 것).
  bool stored = false;

  /// 시트의 그림 펼침. 기록 화면 동안 기억한다.
  bool expanded = false;

  /// 조합 경로 검증 중. 저장·고르기를 막는다.
  bool pending = false;

  RouteNotice? notice;

  /// 상세 「다른 경로 n」에서 열었을 때 강조할 후보.
  Set<int> highlight = const {};

  /// 그림에서 고른 후보를 목록에 보이게 하라는 신호.
  int reveal = 0;

  /// 지금 고른 후보 번호. 선택 해제면 null, 기억한 칸 열이 목록에 없으면 1번이다. 저장된 경로를 쓰는 중이면 칸 열이 같은 후보이고,
  /// 없으면 null이다.
  int? currentIn(JourneyDisplay display) {
    if (cleared) return null;
    if (stored) {
      final at = display.choices.indexWhere((c) => c.journey.pathKey == storedKey);
      return at < 0 ? null : at;
    }
    final key = chosen;
    if (key == null) return 0;
    final at = display.choices.indexWhere((c) => c.journey.pathKey == key);
    return at < 0 ? 0 : at;
  }

  /// 그림에서 밝힐 경로: 고른 후보, 또는 어느 후보와도 다른 저장된 경로([JourneyDisplay.storedIndex]).
  int? figureIn(JourneyDisplay display) =>
      currentIn(display) ?? (stored && !cleared && display.stored != null ? JourneyDisplay.storedIndex : null);

  void choose(String key, {bool reveal = false}) {
    chosen = key;
    stored = storedKey != null && key == storedKey;
    cleared = false;
    notice = null;
    if (reveal) this.reveal++;
    notifyListeners();
  }

  /// 저장된 경로로 돌아간다.
  void useStored() {
    chosen = null;
    stored = storedKey != null;
    cleared = !stored;
    notice = null;
    notifyListeners();
  }

  void clear() {
    cleared = true;
    stored = false;
    notice = null;
    notifyListeners();
  }

  void setExpanded(bool value) {
    expanded = value;
    notifyListeners();
  }

  void setPending(bool value) {
    pending = value;
    if (value) notice = null;
    notifyListeners();
  }

  void show(RouteNotice? value) {
    notice = value;
    notifyListeners();
  }

  void setHighlight(Set<int> value) {
    highlight = value;
    notifyListeners();
  }

  /// 질의가 바뀌었다: 선택 해제·검증·알림을 비운다(고른 칸 열은 남겨 같은 길이 다시 나오면 고른다).
  void resetForQuery() {
    cleared = false;
    pending = false;
    notice = null;
    highlight = const {};
  }
}

/// 후보 시트. [onBranch]는 그림 갈래 누름(화면이 고르기·조합 검증을 맡는다)이다.
class JourneyChoiceSheet extends ConsumerStatefulWidget {
  const JourneyChoiceSheet({
    super.key,
    required this.query,
    required this.pick,
    required this.onBranch,
    required this.viaFull,
    required this.apply,
    this.stored,
  });

  /// 전체 수정이면 맨 위에 붙박는 「저장된 경로」 타일의 요약(노선 · km). 아니면 null이다.
  final String? stored;

  final JourneyQuery query;
  final RoutePick pick;

  /// 고른 계통과 저장된 경로를 표시에 반영한다(상세와 같은 이름·기호·색).
  final JourneyDisplay Function(JourneyDisplay display) apply;
  final void Function(JourneyDisplay display, int branch) onBranch;

  /// 경유가 이미 가득(3곳)이라 「경유역 바꾸기」다.
  final bool viaFull;

  @override
  ConsumerState<JourneyChoiceSheet> createState() => _JourneyChoiceSheetState();
}

class _JourneyChoiceSheetState extends ConsumerState<JourneyChoiceSheet> {
  final _lines = <int>{};
  final _tileKeys = <int, GlobalKey>{};
  late int _seen = widget.pick.reveal;

  /// 고른 후보를 보이라는 요청이 남았다. 새로 붙은 조합 후보는 목록이 다시 온 뒤에야 자리가 생긴다.
  bool _wantReveal = false;

  /// 제목 아래를 모두 한 목록으로 넘기는 낮은 화면이다. 그릴 때마다 고친다.
  bool _low = false;
  RouteNotice? _timed;
  Timer? _timer;

  RoutePick get pick => widget.pick;

  GlobalKey _keyOf(int i) => _tileKeys[i] ??= GlobalKey();

  @override
  void initState() {
    super.initState();
    pick.addListener(_changed);
    _timeNotice();
    // 「다른 경로」에서 열었으면 강조한 첫 후보를 보인다
    if (pick.highlight.isNotEmpty) _revealSoon(pick.highlight.reduce((a, b) => a < b ? a : b));
  }

  void _changed() {
    if (!mounted) return;
    if (pick.reveal != _seen) {
      _seen = pick.reveal;
      _wantReveal = true;
    }
    _timeNotice();
    setState(() {});
  }

  /// 알림은 6초 뒤 저절로 사라진다(수의 까닭은 기록에 없다). 시트가 닫힌 사이에 온 알림은 다시 연 때부터 센다.
  void _timeNotice() {
    final shown = pick.notice;
    if (identical(shown, _timed)) return;
    _timed = shown;
    _timer?.cancel();
    if (shown == null) return;
    _timer = Timer(const Duration(seconds: 6), () {
      if (identical(pick.notice, shown)) pick.show(null);
    });
  }

  /// 후보 타일이 목록에 보이게 한다(목록 위쪽, 아래쪽 알림에 가리지 않게). [unlessLow]면 그림과 목록을 함께 넘기는 낮은 화면에서는
  /// 그대로 둔다.
  void _revealSoon(int i, {bool unlessLow = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || (unlessLow && _low)) return;
      final ctx = _keyOf(i).currentContext;
      if (ctx == null || !ctx.mounted) return;
      await Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 250), alignment: 0.05);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    pick.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final read = ref.watch(journeyDisplayProvider(widget.query)).value;
    final display = read == null ? null : widget.apply(read);
    final t = context.t.journey;
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final accent = Theme.of(context).colorScheme.primary;
    final height = MediaQuery.sizeOf(context).height;
    if (display == null || display.choices.isEmpty) {
      return const SafeArea(child: Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator())));
    }
    final pending = pick.pending;
    final current = pick.currentIn(display);
    final shown = pick.figureIn(display);
    if (_wantReveal && current != null && display.choices[current].journey.pathKey == pick.chosen) {
      _wantReveal = false;
      _revealSoon(current, unlessLow: true);
    }
    final expanded = pick.expanded;
    final many = display.choices.length > 1 && display.tree.branches.isNotEmpty;
    // 펼침에서는 고르기만 하고 「완료」로 닫는다
    final stay = expanded && many;
    final figure = IgnorePointer(
      ignoring: pending,
      child: RouteFigure(display: display, current: shown, onBranch: (branch) => widget.onBranch(display, branch)),
    );
    final tiles = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.stored case final summary?)
          _StoredTile(
            summary: summary,
            selected: pick.stored,
            onTap: () {
              pick.useStored();
              if (!stay) Navigator.pop(context);
            },
          ),
        // 저장된 경로와 칸 열이 같은 후보는 위 타일이 맡는다
        for (final choice in display.choices)
          if (pick.storedKey == null || choice.journey.pathKey != pick.storedKey)
            KeyedSubtree(
              key: ValueKey('choice-tile-${choice.index}'),
              child: KeyedSubtree(
                key: _keyOf(choice.index),
                child: JourneyChoiceTile(
                  choice: choice,
                  base: display.choices.first,
                  selected: choice.index == current,
                  highlighted: pick.highlight.contains(choice.index),
                  expanded: _lines.contains(choice.index),
                  onTap: () {
                    pick.choose(choice.journey.pathKey);
                    if (!stay) Navigator.pop(context);
                  },
                  onExpand: () => setState(() => _lines.contains(choice.index) ? _lines.remove(choice.index) : _lines.add(choice.index)),
                ),
              ),
            ),
      ],
    );
    // 390×844 화면에서 그림 아래에 타일 2~3개가 보이는 높이다
    final figureRoom = height * 0.42;
    const figurePadding = EdgeInsets.fromLTRB(4, 8, 4, 12);
    Widget? status;
    if (pending) {
      status = Row(
        key: const ValueKey('choice-pending'),
        spacing: 8,
        children: [
          Semantics(
            label: t.comboChecking,
            child: const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
          ),
          Expanded(child: Text(t.comboChecking, style: text.bodySmall?.copyWith(color: tokens.textMuted))),
        ],
      );
    } else if (current == null && !pick.stored) {
      status = Row(
        key: const ValueKey('choice-none'),
        spacing: 8,
        children: [
          Icon(Icons.info_outline, size: 16, color: tokens.textMuted),
          Expanded(child: NoticeText(t.noneHint, style: text.bodySmall?.copyWith(color: tokens.textMuted))),
        ],
      );
    }
    Widget panel({required bool low}) => DecoratedBox(
      key: const ValueKey('choice-figure'),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: tokens.hairline)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TapSemantics(
            label: '${t.figure}, ${t.figureCollapse}',
            onTap: () => pick.setExpanded(false),
            child: InkWell(
              key: const ValueKey('choice-figure-collapse'),
              onTap: () => pick.setExpanded(false),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 8, 6),
                child: Row(
                  spacing: 6,
                  children: [
                    Icon(Icons.account_tree_outlined, size: 16, color: tokens.textMuted),
                    Expanded(
                      child: Text(t.figure, maxLines: 1, overflow: TextOverflow.ellipsis, style: text.labelLarge?.copyWith(color: tokens.textMuted)),
                    ),
                    Expanded(
                      child: Text(t.figureCollapse,
                          maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.end, style: text.labelLarge?.copyWith(color: accent)),
                    ),
                    Icon(Icons.expand_less, size: 20, color: accent),
                  ],
                ),
              ),
            ),
          ),
          Divider(height: 1, color: tokens.hairline),
          if (low)
            Padding(padding: figurePadding, child: figure)
          else
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: figureRoom),
              child: SingleChildScrollView(key: const ValueKey('choice-figure-scroll'), padding: figurePadding, child: figure),
            ),
        ],
      ),
    );
    final mini = FigureEntry(
      key: const ValueKey('choice-mini'),
      display: display,
      current: shown,
      label: t.figureExpand,
      onTap: () => pick.setExpanded(true),
    );
    final notice = pick.notice;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    // 머리: 제목 + 완료(고르기만 하는 상태에서만)
    final head = Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 12, 0),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          children: [
            Expanded(child: Text(t.routesTitle, style: text.titleMedium)),
            if (stay)
              TextButton(
                key: const ValueKey('choice-done'),
                onPressed: pending ? null : () => Navigator.pop(context),
                child: Text(t.done),
              ),
          ],
        ),
      ),
    );
    // 경유역 유도(작게, 목록·그림 위)
    final via = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: const ValueKey('choice-via'),
          onPressed: pending ? null : () => Navigator.pop(context, viaPickResult),
          icon: Icon(widget.viaFull ? Icons.edit_location_alt_outlined : Icons.add_location_alt_outlined, size: 18),
          label: Text(widget.viaFull ? t.viaFull : t.viaHint, style: text.bodySmall?.copyWith(color: pending ? null : accent)),
        ),
      ),
    );
    final list = AnimatedOpacity(
      duration: const Duration(milliseconds: 200),
      opacity: pending ? 0.5 : 1,
      child: IgnorePointer(ignoring: pending, child: tiles),
    );
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: height * 0.92),
      child: SafeArea(
        child: LayoutBuilder(builder: (context, box) {
          final drawn = !many ? 0.0 : (expanded ? _panelHead * scale + figureRoom : _miniHeight * scale);
          final low = _low = box.maxHeight < _headHeight + drawn + _tileRoom * scale;
          final above = [
            via,
            if (many)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: AnimatedSize(
                  // 화면을 돌리거나 나누면 앞 높이에서 이어 줄이지 않는다. 줄어드는 동안 새 높이를 넘친다
                  key: ValueKey(box.maxHeight),
                  duration: const Duration(milliseconds: 250),
                  curve: Curves.easeOut,
                  alignment: Alignment.topCenter,
                  child: expanded ? panel(low: low) : mini,
                ),
              ),
            if (status != null) Padding(padding: const EdgeInsets.fromLTRB(24, 0, 24, 8), child: status),
            Divider(height: 1, color: tokens.hairline),
          ];
          return Stack(
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  head,
                  if (!low) ...above,
                  Flexible(
                    // 화면 밖의 타일도 만들어 둔다. 그래야 강조한 타일로 옮겨 갈 수 있다
                    child: SingleChildScrollView(
                      key: ValueKey(low ? 'choice-all' : 'choice-list'),
                      padding: EdgeInsets.only(bottom: notice == null ? 8 : 96),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [if (low) ...above, list]),
                    ),
                  ),
                ],
              ),
              if (notice != null)
                Positioned(left: 12, right: 12, bottom: 12, child: NoticeCard(notice: notice, onClose: () => pick.show(null))),
            ],
          );
        }),
      ),
    );
  }
}

/// 「저장된 경로」 타일. 후보 목록의 늘 첫 자리다 (v1.1.0-journey-list-design §4.3).
class _StoredTile extends StatelessWidget {
  const _StoredTile({required this.summary, required this.selected, required this.onTap});

  final String summary;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final accent = Theme.of(context).colorScheme.primary;
    return DecoratedBox(
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: tokens.hairline))),
      child: ListTile(
        key: const ValueKey('choice-stored'),
        contentPadding: const EdgeInsets.symmetric(horizontal: 24),
        selected: selected,
        title: Text(context.t.journey.storedRoute, style: text.titleSmall),
        subtitle: Text(summary, style: text.bodySmall?.copyWith(color: tokens.textMuted)),
        trailing: selected ? Icon(Icons.check, color: accent) : null,
        onTap: onTap,
      ),
    );
  }
}

/// 떠 있는 알림(스낵바 꼴, 어두운 바탕). 되돌리기 단추는 두지 않는다(사용자 결정 2026-12-22): 바뀐 것은 그림·목록에 바로 보이고,
/// 앞 경로는 목록에서 한 번에 다시 고를 수 있다.
class NoticeCard extends StatelessWidget {
  const NoticeCard({super.key, required this.notice, required this.onClose});

  final RouteNotice notice;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final ink = scheme.onInverseSurface;
    return Semantics(
      liveRegion: true,
      child: Material(
        key: const ValueKey('choice-notice'),
        color: scheme.inverseSurface,
        elevation: 6,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 4, 10),
          child: Row(
            spacing: 4,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  spacing: 2,
                  children: [
                    Text(notice.title, style: text.bodyMedium?.copyWith(color: ink, fontWeight: FontWeight.w700)),
                    if (notice.detail != null) Text(notice.detail!, style: text.bodySmall?.copyWith(color: ink)),
                  ],
                ),
              ),
              IconButton(
                key: const ValueKey('choice-notice-close'),
                tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                onPressed: onClose,
                icon: Icon(Icons.close, size: 18, color: ink),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
