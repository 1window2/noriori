import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/date_text.dart';
import '../../../app/session_providers.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/app_bar_title.dart';
import '../../../app/widgets/pills.dart';
import '../../../i18n/strings.g.dart';
import '../controller/record_session_controller.dart';
import 'one_way_bubble.dart';
import 'session_date.dart';
import 'fold_view.dart';
import 'session_lines.dart';
import 'session_painters.dart';
import 'session_save_bar.dart';

/// 역 선택기 (DESIGN §8, §8.1). 세로 노선도 한 줄에서 두 번 탭한다.
class RecordSessionScreen extends ConsumerStatefulWidget {
  const RecordSessionScreen({super.key, this.returnBack = false});

  /// 저장하면 온 목록으로 돌아간다. 이어서 다른 노선을 기록하기 좋다.
  final bool returnBack;

  @override
  ConsumerState<RecordSessionScreen> createState() => _RecordSessionScreenState();
}

class _RecordSessionScreenState extends ConsumerState<RecordSessionScreen> {
  /// 역 찾기. null이면 찾고 있지 않다.
  String? _query;

  /// 지금 언어의 이름과 일본어 이름 어느 쪽으로도 찾는다.
  bool _matches(RecordSessionState state, String node, String query) {
    final want = query.toLowerCase();
    return state.nameOf(node).toLowerCase().contains(want) || (state.japanese[node] ?? '').contains(want);
  }
  final _lines = ScrollController();

  /// 펼친 접힌 줄 (DESIGN §8.3). 다른 노선에서 접힌 줄 안의 역으로 넘어오면 저절로 펼친다
  final _openFolds = <String>{};
  List<SelectorLine> _shown = const [];
  final _focusKey = GlobalKey();
  int? _focusLine;
  int _lastBuilt = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final state = ref.read(recordSessionProvider);
      if (state.focus != null) _reveal(state.focus!);
    });
  }

  /// 고른 역까지 옮긴다. 줄 높이가 제각각이라 그릴 때까지 다가간다.
  Future<void> _reveal(int seq) async {
    // 접힌 줄 안의 역이면 그 줄을 먼저 편다
    for (final line in ref.read(recordSessionProvider).lines) {
      if (line is FoldLine && line.lines.any((l) => l is StopLine && l.row.seq == seq) && _openFolds.add(foldKey(line))) {
        setState(() {});
        await WidgetsBinding.instance.endOfFrame;
      }
    }
    final lines = _shown;
    final target = lines.indexWhere((line) => line is StopLine && line.row.seq == seq);
    if (target < 0) return;
    setState(() => _focusLine = target);
    for (var step = 0; step < 12; step++) {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || !_lines.hasClients) return;
      final found = _focusKey.currentContext;
      if (found != null) {
        await Scrollable.ensureVisible(found, alignment: 0.3);
        return;
      }
      final jump = (target - _lastBuilt) * 56.0;
      _lines.jumpTo((_lines.offset + jump).clamp(0.0, _lines.position.maxScrollExtent));
    }
  }

  @override
  void dispose() {
    OneWayBubble.dismiss();
    _lines.dispose();
    super.dispose();
  }

  String _routeLabel(String routeId) {
    final route = ref.read(networkProvider).routes[routeId]!;
    if (route.role == 'main') return context.t.session.main;
    return ref.read(nameBookProvider).routes[routeId] ?? routeId;
  }

  Future<void> _editDate(RecordSessionController controller, String? current) async {
    final result = await showDialog<DateAnswer>(
      context: context,
      builder: (context) => SessionDateDialog(current: current, today: ref.read(todayProvider)),
    );
    if (result == null) return;
    // 고른 구간을 그날 탈 수 없으면 날짜를 바꾸지 않고 경고한다 (DESIGN §8.0.1 탑승일)
    final refused = await controller.setDate(result.value);
    if (refused && mounted) await showUnridable(context, context.t.session.unridableDate);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(recordSessionProvider.select((s) => s.focus), (_, next) {
      if (next != null) _reveal(next);
    });
    final state = ref.watch(recordSessionProvider);
    final controller = ref.read(recordSessionProvider.notifier);
    final book = ref.watch(nameBookProvider);
    final network = ref.watch(networkProvider);
    final t = context.t.session;
    final text = Theme.of(context).textTheme;
    final tokens = context.tokens;
    final today = ref.watch(todayProvider);
    // 같은 노선 이어 그리기로 본선 줄에 들어간 계통은 칩이 없다 (DESIGN §8.3)
    final choices = state.mainRoute == null ? controller.routeChoices : [state.mainRoute!, ...state.chips];
    final chosen = state.chips.contains(state.routeId) ? state.routeId : state.mainRoute ?? state.routeId;
    final ridden = ref.watch(riddenEdgesProvider).value ?? const <int>{};
    final routeId = state.routeId;
    final gaps = routeId == null
        ? const <bool>[]
        : SelectorBuilder(network).riddenBetween(routeId, state.visible, ridden);
    final raw = state.dateInput;
    // 기준일보다 이른 날짜는 입력해도 날짜 모름이다. 칩이 바로 그렇게 보여 준다 (DESIGN §4.6)
    final known = raw != null && normalizeRideDate(DateSpan.parse(raw)) != null;
    final dateChip = !known
        ? t.dateUnknown
        : (raw == today
              ? t.today
              : dateText(context.t, raw));
    // 범위 날짜는 그날 있었는지 모르는 역이 생긴다. 칩이 먼저 알린다 (DESIGN §5.4)
    final unsure = known && state.rows.any((row) => row.state == StopState.maybe);
    final shownLine = controller.shownLine;
    final day = raw == null ? today : DateSpan.parse(raw).lo;
    final (units, _) = lineUnits(network, shownLine, day, carryover: ref.watch(carryoverProvider), running: true);
    final lineMeters = units.fold(0, (sum, unit) => sum + unit.meters);
    final lineScore = ref.watch(scoreTableProvider(const BasisCurrent())).value?.byLine[shownLine];
    final stuck = state.rows.isNotEmpty && !state.rows.any((row) => row.selectable);
    final query = _query;
    final searching = query != null && query.isNotEmpty;
    // 임시 운행만 있는 계통은 폐지·운휴 구분선을 그리지 않는다. 정식 개업·폐지가 없고 탭 아래 안내가 알린다 (사용자 결정 2026-11-19)
    final lines = searching
        ? [
            for (final line in state.lines)
              if (line is StopLine && _matches(state, line.row.node, query)) line,
          ]
        : state.isTemporary
            ? [for (final line in state.lines) if (line is! SectionLine && line is! NoticeLine) line]
            : state.lines;
    final trunk = TrunkStyle(state, gaps, tokens, scroll: _lines);
    final layout = layoutFolds(lines, _openFolds, trunk, state, tokens,
        toggle: (fold) => setState(() {
              // 디버그 대조용으로 모두 펼쳐 열었으면 그 상태를 펼친 목록으로 옮기고 그다음부터는 누른 대로다
              if (debugOpenAllFolds) {
                debugOpenAllFolds = false;
                _openFolds.addAll([for (final l in state.lines) if (l is FoldLine) foldKey(l)]);
              }
              _openFolds.contains(foldKey(fold)) ? _openFolds.remove(foldKey(fold)) : _openFolds.add(foldKey(fold));
            }));
    final shown = searching ? lines : layout.lines;
    _shown = shown;
    final brightness = Theme.of(context).brightness;
    // 괄호는 검색 중에는 그리지 않는다(역만 추린 목록이라 범위가 없다). 접힌 선형 안의 괄호는 그 선형 줄끼리만 잇는다
    final brackets = searching ? null : bracketPieces(shown, tokens, brightness, only: (notice) => !layout.ctx.containsKey(notice));
    // 접힌 선형의 괄호는 본선과 접힌 선형 사이에 따로 그린다 (DESIGN §8.3)
    final folded = searching ? const <SelectorLine, ({List<BracketPiece> pieces, double? nodeY, double reach})>{} : foldBrackets(shown, lines, (kind) => noticeColors(kind, tokens, brightness).bracket);
    // 머리글 폭 계산: 뒤로 단추(56) + 제목 + 날짜 칩 + 단추 둘(48×2) + 끝 여백(4). 글자 배율을 그대로 반영해 잰다
    final scaler = MediaQuery.textScalerOf(context);
    double measure(String value, TextStyle? style) => (TextPainter(
          text: TextSpan(text: value, style: style),
          textDirection: TextDirection.ltr,
          textScaler: scaler,
          // 글자 언어를 넣어야 화면과 같은 글꼴로 잰다. 없으면 일본어 한자가 좁은 대체 글꼴로 재져 칩이 안 내려가고 「JR東…」로 잘렸다 (기기 순회 2026-11-26)
          locale: Localizations.maybeLocaleOf(context),
          maxLines: 1,
        )..layout())
        .width;
    final chipLabel = unsure ? '$dateChip ?' : dateChip;
    final chipWidth = measure(chipLabel, text.labelMedium) + 12 + 8 + 2 + 16 + 2;
    final titleStyle = Theme.of(context).appBarTheme.titleTextStyle ?? text.titleLarge;
    final titleRoom = MediaQuery.sizeOf(context).width - 56 - chipWidth - 48 * 2 - 4;
    // km 글은 숫자와 단위를 붙여 둔다. 회사·km 줄이 두 줄로 접힐 때 「1.7」과 「km」가 갈리던 것 (기기 순회 2026-11-27)
    final kmText = lineScore == null || !lineScore.started
        ? '${kmLabel(lineMeters)}\u00a0km'
        : t.progress(
            num: kmLabel(lineScore.numMeters),
            den: kmLabel(lineScore.denMeters),
            percent: percentLabel(lineScore),
          ).replaceAll(' ', '\u00a0');
    // 제목뿐 아니라 회사·km 줄이 칩 옆에 다 들어가지 않아도 칩을 내린다. 회사 이름이 「JR東…」로 잘리던 것 (기기 순회 2026-11-26)
    final chipDown = query == null &&
        (measure(book.lines[shownLine] ?? '', titleStyle) > titleRoom ||
            // 머리글 제목 자리의 글은 머리글 기본 글꼴(titleTextStyle) 위에 bodySmall을 덧입힌 꼴이라 같은 꼴로 잰다. 글꼴 대체로 생기는 몇 px 차이는 여유로 둔다
            measure(t.meta(operator: controller.operatorName, km: kmText), titleStyle?.merge(text.bodySmall) ?? text.bodySmall) + 6 > titleRoom);
    // 칩을 내렸으면 제목은 칩 자리까지 쓴다. 그래도 넘치면 두 줄로 접고 머리글을 키운다
    final titleFit = query != null
        ? (lines: 1, toolbarHeight: null, style: titleStyle)
        : fitAppBarTitle(context, book.lines[shownLine] ?? '', titleStyle,
            chipDown ? MediaQuery.sizeOf(context).width - 56 - 48 * 2 - 4 : titleRoom);
    // 칩을 내리고도 회사·km 줄이 제목 폭에 안 들어가면(영어 「Japanese National Railways · 751.0 km」, 큰 글자) 회사 이름을 말줄임하지 않고 두 줄로 접는다.
    // 늘어난 줄 높이만큼 머리글을 키운다 (기기 순회 2026-11-26)
    final metaText = t.meta(operator: controller.operatorName, km: kmText);
    final metaRoom = chipDown ? MediaQuery.sizeOf(context).width - 56 - 48 * 2 - 4 : titleRoom;
    final metaStyle = titleStyle?.merge(text.bodySmall) ?? text.bodySmall;
    final metaWrap = query == null && measure(metaText, metaStyle) + 6 > metaRoom;
    final metaExtra = !metaWrap
        ? 0.0
        : (TextPainter(text: TextSpan(text: metaText, style: metaStyle), textDirection: TextDirection.ltr, textScaler: scaler, locale: Localizations.maybeLocaleOf(context), maxLines: 2)
                  ..layout(maxWidth: metaRoom))
                .height -
            (TextPainter(text: TextSpan(text: metaText, style: metaStyle), textDirection: TextDirection.ltr, textScaler: scaler, locale: Localizations.maybeLocaleOf(context), maxLines: 1)..layout()).height;
    final toolbarHeight = titleFit.toolbarHeight == null && metaExtra == 0 ? null : (titleFit.toolbarHeight ?? kToolbarHeight) + metaExtra;
    final chipRowHeight = scaler.scale((text.labelMedium?.fontSize ?? 12) * 1.5) + 12 + 8;
    final dateChipWidget = SessionDateChip(label: chipLabel, onTap: () => _editDate(controller, raw));
    return PopScope(
      // 분기로 넘어왔으면 뒤로 가기는 직전 노선이다
      canPop: state.depth == 0,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await confirmLeave(context, ref)) await controller.jumpBack();
      },
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 0,
          toolbarHeight: toolbarHeight,
          // 노선 이름이 날짜 칩 옆에 다 들어가지 않으면(긴 영어 이름·큰 글자) 날짜 칩을 머리글 아래 줄로 내린다.
          // 들어가면 지금 배치 그대로다 (사용자 결정 2026-11-24 글자 크기 상한과 함께, 세 언어·글자 단계 시험)
          bottom: chipDown
              ? PreferredSize(
                  preferredSize: Size.fromHeight(chipRowHeight),
                  // 칩은 제목 시작선(뒤로 단추 폭 56)에 맞춘다. 칩 안의 Center가 폭을 다 차지하지 않게 Row에 넣는다
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(56, 0, 12, 8),
                    child: Row(children: [dateChipWidget]),
                  ),
                )
              : null,
          title: query != null
              ? TextField(
                  autofocus: true,
                  autocorrect: false,
                  // enableSuggestions: false는 안드로이드에서 visiblePassword 입력이 되어 Gboard가 한국어·일본어를 끈다
                  decoration: InputDecoration(hintText: t.findStop, border: InputBorder.none),
                  onChanged: (value) => setState(() => _query = value),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(book.lines[shownLine] ?? '', maxLines: titleFit.lines, overflow: TextOverflow.ellipsis, style: titleFit.style),
                    // 회사 이름이 길면 글자를 줄이지 않고 회사 이름만 말줄임한다. km·진행률은 끝까지 보인다.
                    // 통째로 줄이면 「Tokyo Metropolitan Bureau of Transportation」이 읽을 수 없게 작아졌다 (실화면 2026-11-19)
                    if (metaWrap)
                      Text(metaText, maxLines: 2, overflow: TextOverflow.ellipsis, style: text.bodySmall)
                    else
                    Builder(builder: (context) {
                      final parts = t.meta(operator: '\u0000', km: kmText).split('\u0000');
                      // km 쪽은 줄 폭을 넘지 않게만 막고(아주 좁으면 그것도 말줄임), 남는 폭을 회사 이름이 쓴다
                      return LayoutBuilder(
                        builder: (context, box) => Row(
                          children: [
                            if (parts.first.isNotEmpty)
                              Flexible(child: Text(parts.first, maxLines: 1, overflow: TextOverflow.ellipsis, textWidthBasis: TextWidthBasis.longestLine, style: text.bodySmall)),
                            // 말줄임한 글은 실제 폭만 차지한다(textWidthBasis). 기본(부모 폭)이면 못 넣은 글자 자리만큼 「JR…  · 565.4 km」처럼 벌어진다
                            Flexible(
                              child: Text(controller.operatorName,
                                  maxLines: 1, overflow: TextOverflow.ellipsis, textWidthBasis: TextWidthBasis.longestLine, style: text.bodySmall),
                            ),
                            ConstrainedBox(
                              constraints: BoxConstraints(maxWidth: box.maxWidth),
                              child: Text(parts.last, maxLines: 1, overflow: TextOverflow.ellipsis, style: text.bodySmall),
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                ),
          actions: [
            if (!chipDown) dateChipWidget,
            IconButton(
              tooltip: context.t.lineDetail.open,
              icon: const Icon(Icons.info_outline),
              onPressed: () => context.push('/line/$shownLine'),
            ),
            IconButton(
              tooltip: t.findStop,
              icon: Icon(query == null ? Icons.search : Icons.close),
              onPressed: () => setState(() => _query = query == null ? '' : null),
            ),
            const SizedBox(width: 4),
          ],
        ),
        body: Column(
          children: [
            const _DisplayBar(),
            if (choices.length > 1)
              FilterPillRow(
                pills: [
                  for (final choice in choices)
                    FilterPill(
                      label: _routeLabel(choice),
                      selected: choice == chosen,
                      onTap: () => controller.selectRoute(choice),
                      badge: state.tempRoutes.contains(choice) ? t.tempTag : null,
                    ),
                ],
              ),
            if (state.isTemporary)
              _TempNotice(state: state, onDay: (day) => controller.setDate(day))
            else if (stuck)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
                child: Text(t.nonePickable, style: text.bodySmall),
              ),
            Expanded(
              // 긴 노선은 손잡이를 끌어 이동한다. 도쿄에서 오사카까지 약 9,000dp다 (DESIGN §8 역 찾기)
              child: FoldView(
                layout: layout,
                child: Scrollbar(
                controller: _lines,
                interactive: true,
                thumbVisibility: shown.length > 30,
                thickness: 8,
                radius: const Radius.circular(4),
                child: ListView.builder(
                  controller: _lines,
                  // 줄마다 따로 쌓지 않아야 점선 박자를 목록 전체 위치로 맞출 수 있다(그림판 이동량에 줄 위치가 들어간다)
                  addRepaintBoundaries: false,
                  padding: const EdgeInsets.only(bottom: 16),
                  itemCount: shown.length,
                  itemBuilder: (context, index) {
                    _lastBuilt = index;
                    final line = shown[index];
                    final fold = layout.ctx[line];
                    return KeyedSubtree(
                      key: index == _focusLine ? _focusKey : null,
                      child: SessionLineTile(
                        line: line,
                        prev: index > 0 ? shown[index - 1] : null,
                        next: index + 1 < shown.length ? shown[index + 1] : null,
                        trunk: fold?.trunk ?? trunk,
                        brackets: fold == null ? (brackets?[index] ?? const []) : const [],
                        mainBrackets: fold == null ? const [] : (brackets?[index] ?? const []),
                        foldBracket: folded[line],
                      ),
                    );
                  },
                ),
              ),
              ),
            ),
          ],
        ),
        // 저장 줄은 몸통이 아니라 아래 막대 자리에 둔다. 몸통에 두면 안내(SnackBar)가 그 위를 덮어 「기록하기」가 가려졌다 (기기 순회 2026-11-26).
        // 아래 막대 자리면 안내는 그 위에 뜬다
        bottomNavigationBar: SessionSaveBar(state: state, returnBack: widget.returnBack),
      ),
    );
  }
}

/// 화면 맨 위의 표시 설정. 앱 설정의 값을 그대로 쓴다 (DESIGN §8).
class _DisplayBar extends ConsumerWidget {
  const _DisplayBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final options = ref.watch(displayOptionsProvider);
    final controller = ref.read(displayOptionsProvider.notifier);
    final t = context.t.session;
    final text = Theme.of(context).textTheme;
    final tokens = context.tokens;
    Widget check(String label, bool value, ValueChanged<bool>? change) => InkWell(
      onTap: change == null ? null : () => change(!value),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Checkbox(
              value: value,
              onChanged: change == null ? null : (next) => change(next ?? false),
              visualDensity: VisualDensity.compact,
            ),
            // 큰 글자(1.4배)·좁은 폭에서 한 줄을 넘으면 줄을 바꾼다
            Flexible(
              child: Text(
                label,
                style: text.bodySmall?.copyWith(
                  color: change == null ? tokens.textClosed : tokens.textMuted,
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
        ),
      ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: tokens.hairline)),
      ),
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          children: [
            check(
              t.showClosed,
              options.showClosed,
              (value) => controller.update(showClosed: value),
            ),
            check(
              t.showArchive,
              options.showArchive,
              options.showClosed ? (value) => controller.update(showArchive: value) : null,
            ),
          ],
        ),
      ),
    );
  }
}

/// 임시 운행만 있는 계통의 안내 한 줄과 운행일 칩. 칩을 누르면 그날로 바꾼다.
/// 아래 끝 이어짐 점선과 붙지 않게 아래를 띄운다 (사용자 결정 2026-11-19, 목업 5판)
class _TempNotice extends StatelessWidget {
  const _TempNotice({required this.state, required this.onDay});

  final RecordSessionState state;
  final void Function(String day) onDay;

  @override
  Widget build(BuildContext context) {
    final t = context.t.session;
    final text = Theme.of(context).textTheme;
    final tokens = context.tokens;
    final day = state.dateInput == null ? null : DateSpan.parse(state.dateInput!).lo;
    String label(({String from, String to}) w) {
      final last = DateTime.parse(w.to).subtract(const Duration(days: 1)).toIso8601String().substring(0, 10);
      return last == w.from ? dateText(context.t, w.from) : '${dateText(context.t, w.from)}–${dateText(context.t, last)}';
    }

    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 10),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              t.tempNotice,
              textAlign: TextAlign.center,
              style: text.bodySmall?.copyWith(color: tokens.textMuted),
            ),
          ),
          FilterPillRow(
            pills: [
              for (final w in state.tempWindows)
                FilterPill(
                  label: label(w),
                  selected: day != null && w.from.compareTo(day) <= 0 && day.compareTo(w.to) < 0,
                  onTap: () => onDay(w.from),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

