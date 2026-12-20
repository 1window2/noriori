import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/date_text.dart';
import '../../../app/session_providers.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../app/widgets/long_word.dart';
import '../../../app/widgets/tap_semantics.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../i18n/strings.g.dart';
import '../controller/record_session_controller.dart';
import 'fold_view.dart';
import 'one_way_bubble.dart';
import 'session_painters.dart';
import 'switchback_mark.dart';
import '../../../app/widgets/notice_snack.dart';

/// 줄기 칸의 색. 칠하기는 고른 구간, 이미 탄 구간, 영업 상태 순이다.
class TrunkStyle {
  TrunkStyle(this.state, this.ridden, this.tokens, {this.scroll}) : handed = handedGaps(state.lines);

  /// 점선 박자를 목록 전체 위치에 맞추는 목록 스크롤
  final ScrollController? scroll;

  final RecordSessionState state;
  final List<bool> ridden;
  final AppTokens tokens;

  /// 그날 다른 노선으로 기록되는 이관 괄호 안의 칸 번호 (사용자 결정 2026-11-19)
  final Set<int> handed;

  TrunkPiece get tail => TrunkPiece(tokens.selectorGone, SelectorRuler.closedWidth);

  /// 그 자리(첫 역 앞 -1, 끝 역 뒤 = 마지막 역 번호)에 열람 전용 역이 있는가
  bool archiveAt(int gap) => state.lines.any((line) => line is ArchiveLine && line.gap == gap);

  /// 첫 역 앞·끝 역 뒤에는 역 사이 칸이 없다. 그 자리에 열람 전용 역이 있으면 사이 줄(끝 이어짐)도 폐지 구간 줄기로 잇는다.
  /// 비워 두면 줄기가 끊겨 열람 전용 역 묶음이 노선과 떨어져 보였다 (志度線 瓦町 앞, 2026-11-18 사용자 지적)
  TrunkPiece? beyond(int gap) => (gap < 0 || gap >= state.visible.length - 1) && archiveAt(gap) ? tail : null;

  /// 안내 상자 줄의 줄기. 상자가 놓인 자리 바로 위 역(열람 전용 역)의 칸이다. 첫 역 앞·끝 역 뒤의 열람 전용 역 괄호면 끝 너머 줄기를 잇는다.
  /// 괄호 맨 위 역의 칸으로만 찾으면 맨 위가 열람 전용 역(역 번호 없음)이거나 끝 역 아래일 때 칸이 없어 줄기가 끊겼다.
  /// 노선 위쪽 끝 개업 전·폐지 괄호의 안내는 괄호 맨 아래 역 바로 위에 놓이므로(atTop) 맨 위 역이 아니라 놓인 자리의 칸이다
  TrunkPiece? notice(NoticeLine line, {SelectorLine? prev}) {
    final at = noticeGap(state.lines, line, state.visible, prev: prev);
    return at == null ? null : gap(at) ?? beyond(at);
  }

  /// [line] 위(아래)로 안내 줄을 건너뛴 가장 가까운 줄이 열람 전용 역 줄인가. 목록에 없는 줄(접힌 선형 안)이면 바로 곁 줄 [near]로 본다.
  /// 바로 곁만 보면 첫 역 앞·끝 역 뒤 열람 전용 역 사이에 폐지 괄호 안내가 끼었을 때 줄기가 그 아래에서 끊겼다
  /// (都電品川線 北品川 → ~1933 폐지 → 高輪南町 → 品川駅前, 13회차)
  bool archiveBeside(SelectorLine line, {required bool up, SelectorLine? near}) {
    final lines = state.lines;
    final at = lines.indexWhere((l) => identical(l, line));
    if (at < 0) return near is ArchiveLine;
    for (var i = up ? at - 1 : at + 1; i >= 0 && i < lines.length; i += up ? -1 : 1) {
      if (lines[i] is NoticeLine) continue;
      return lines[i] is ArchiveLine;
    }
    return false;
  }

  /// 줄 하나가 긋는 본선 줄기의 위·아래 토막. 줄 타일과 줄기 이어짐 시험이 이 하나를 쓴다
  ({TrunkPiece? above, TrunkPiece? below}) ends(SelectorLine line, {SelectorLine? prev, SelectorLine? next}) {
    switch (line) {
      case StopLine(:final index):
        return (
          above: gap(index - 1) ?? (index == 0 && archiveBeside(line, up: true, near: prev) ? tail : beyond(index - 1)),
          below: gap(index) ?? (archiveBeside(line, up: false, near: next) ? tail : beyond(index)),
        );
      case BranchLine(gap: final at) || EndLine(gap: final at):
        final piece = gap(at) ?? beyond(at);
        return (above: piece, below: piece);
      case ArchiveLine(gap: final at):
        // 첫 역 앞(-1)의 열람 전용 역은 위로 잇는 것이 없고 아래 첫 역으로 이어진다 (10회차 G1 chugoku_shikoku_2-003)
        return (
          above: at < 0 ? (archiveBeside(line, up: true, near: prev) ? tail : null) : gap(at) ?? tail,
          below: at < 0 ? tail : gap(at) ?? (archiveBeside(line, up: false, near: next) ? tail : null),
        );
      case NoticeLine():
        final piece = noticePiece(line, prev: prev);
        return (above: piece, below: piece);
      case FoldLine(:final fold):
        // 접힌 줄 머리 자리의 본선 칸: 아래로 붙으면 붙는 역 아래 칸, 위로 붙으면 위 칸
        final at = state.visible.indexWhere((row) => row.seq == fold.anchor);
        final piece = gap(fold.up ? at - 1 : at);
        return (above: piece, below: piece);
    }
  }

  /// 안내 상자 줄의 줄기. 바로 위 줄(접힌 줄 머리 등)이 아니라 목록에서 상자 위 가장 가까운 역 줄로 칸을 찾고,
  /// 첫 역 앞·끝 역 뒤 열람 전용 역 괄호면 끝 너머 줄기로 잇는다([notice]).
  /// 접힌 선형 안 상자는 그 선형의 칸이고, 맨 위가 붙는 역이면 머리 쪽 칸이다 (DESIGN §8.3)
  TrunkPiece? noticePiece(NoticeLine line, {SelectorLine? prev}) => notice(line, prev: prev);

  TrunkPiece? gap(int gap) {
    final rows = state.visible;
    if (gap < 0 || gap >= rows.length - 1) return null;
    final already = gap < ridden.length && ridden[gap];
    final oneWay = gap < state.oneWayGaps.length ? state.oneWayGaps[gap] : null;
    if (state.coversBelow(rows[gap].seq)) {
      return TrunkPiece(tokens.lineRidden, SelectorRuler.openWidth, dashed: !already, oneWay: oneWay, scroll: scroll);
    }
    if (already) {
      return TrunkPiece(tokens.lineRiddenSoft, SelectorRuler.openWidth, oneWay: oneWay);
    }
    // 계절 운행의 비시즌 칸은 닫힌 칸이 아니라 운행하지 않는 날일 뿐이다. 이관 띠처럼 굵은 검은 점선으로 그린다
    final open = gap >= state.openGaps.length || state.openGaps[gap] || handed.contains(gap);
    return open ? TrunkPiece(tokens.text, SelectorRuler.openWidth, handed: handed.contains(gap), oneWay: oneWay, scroll: scroll) : tail;
  }
}

/// 안내 상자 줄 [notice]가 놓인 줄기 칸 번호. 목록에서 그 줄 위로 가장 가까운 역 줄의 번호, 열람 전용 역 줄이면 그 자리(-1 또는 끝 역 번호)다.
/// 목록에 없으면(접힌 선형 등) 괄호 맨 위 역의 칸, 그것도 없으면 바로 위 줄([prev])로 찾는다
int? noticeGap(List<SelectorLine> lines, NoticeLine notice, List<SelectorRow> visible, {SelectorLine? prev}) {
  final at = lines.indexWhere((line) => identical(line, notice));
  if (at >= 0) {
    for (var i = at - 1; i >= 0; i--) {
      switch (lines[i]) {
        case StopLine(:final index):
          return index;
        case ArchiveLine(:final gap):
          return gap;
        default:
      }
    }
    // 첫 역 앞 열람 전용 역보다도 위면 첫 역 앞 자리다
    return -1;
  }
  final top = notice.top.seq;
  final row = top == null ? -1 : visible.indexWhere((row) => row.seq == top);
  if (row >= 0) return row;
  return switch (prev) {
    StopLine(:final index) => index,
    BranchLine(:final gap) => gap,
    EndLine(:final gap) => gap,
    ArchiveLine(:final gap) => gap,
    _ => null,
  };
}

/// 이관 괄호 안의 칸 번호. 괄호 맨 위 역부터 맨 아래 역 앞까지다.
/// 계절 운행의 비시즌 괄호도 같은 굵은 검은 점선 줄기로 그린다(괄호 색만 녹색, 사용자 결정 2026-11-24)
Set<int> handedGaps(List<SelectorLine> lines) {
  final out = <int>{};
  for (final notice in lines.whereType<NoticeLine>()) {
    if (notice.kind != NoticeKind.hand && notice.kind != NoticeKind.season) continue;
    final top = lines.firstWhere(notice.top.matches, orElse: () => notice);
    final bottom = lines.firstWhere(notice.bottom.matches, orElse: () => notice);
    if (top is! StopLine || bottom is! StopLine) continue;
    for (var gap = top.index; gap < bottom.index; gap++) {
      out.add(gap);
    }
  }
  return out;
}

/// 괄호와 안내 상자의 색 (DESIGN §7.1, 사용자 결정 2026-11-19·11-24)
NoticeTone noticeTone(NoticeKind kind, AppTokens tokens) => switch (kind) {
      NoticeKind.hand => tokens.noticeHand,
      NoticeKind.closed => tokens.noticeClosed,
      NoticeKind.suspended => tokens.noticeSuspended,
      NoticeKind.before => tokens.noticeBefore,
      NoticeKind.season => tokens.noticeSeason,
    };

/// 줄마다 걸리는 괄호 토막. 안내 줄이 가리키는 맨 위 줄부터 맨 아래 줄까지다
List<List<BracketPiece>> bracketPieces(List<SelectorLine> lines, AppTokens tokens, {bool Function(NoticeLine notice)? only}) {
  final out = List.generate(lines.length, (_) => <BracketPiece>[]);
  for (final notice in lines.whereType<NoticeLine>()) {
    if (only != null && !only(notice)) continue;
    final top = lines.indexWhere(notice.top.matches);
    final bottom = lines.indexWhere(notice.bottom.matches);
    if (top < 0 || bottom <= top) continue;
    final color = noticeTone(notice.kind, tokens).bracket;
    for (var i = top; i <= bottom; i++) {
      out[i].add(BracketPiece(color: color, start: i == top, end: i == bottom));
    }
  }
  return out;
}

String? _year(String? raw) => raw?.substring(0, 4);

/// `~1985`, `1987~`. 이관 뒤 폐지된 노선은 `1989~2006`이다 (DESIGN §8.1).
String? _tail(BuildContext context, SelectorLink link, {required bool gone, bool chained = false, bool suspended = false}) {
  final t = context.t.session.state;
  // 상대 노선 칸이 운휴로 끊긴 연결은 끝난 해가 아니라 운휴 중이다 (10회차 G1 kanto_3-007)
  if (suspended) return context.t.session.suspendedSection;
  final end = link.validToHi;
  final from = _year(link.validFromLo);
  if (end != null && end != DateSpan.maxDate && gone) {
    final year = _year(end) ?? '?';
    return chained && from != null ? t.span(from: from, to: year) : t.until(year: year);
  }
  return gone && from != null ? t.since(year: from) : null;
}

/// 열람 전용 역·노선의 끝난 해 꼬리표 `~1968`. 해가 비어 있으면 모르는 해라 역 줄과 같이 `~?`다(`~`만 남기지 않는다).
/// 분기 줄의 읽기 글. 끝 이름이 없으면 빈 이름을 끼우지 않는다(「오쿠라선,  분기」「branch to 」로 읽히던 것, 13회차)
String spokenBranchLabel(Translations t, String line, String? next) => next == null || next.isEmpty
    ? t.session.spokenBranchNoEnd(line: line)
    : t.session.spokenBranch(line: line, next: next);

/// km를 단위와 함께 읽는 글(「12.3킬로미터」). 역 줄·열람 전용 역 줄·운행 계통 역 줄이 함께 쓴다
String spokenKm(BuildContext context, num km) => context.t.session.spokenKm(km: km.toStringAsFixed(1));

String _untilYear(BuildContext context, String year) => context.t.session.state.until(year: year.isEmpty ? '?' : year);

/// 폐지 구간의 한 줄. 연도를 모르면 낱말만 적는다.
String closedNote(BuildContext context, String year) {
  final t = context.t.session;
  return year == '?' ? t.closedUnknown : t.closedSection(year: year);
}

/// 고른 역이 있으면 넘어가기 전에 묻는다. 없으면 그대로 넘어간다 (DESIGN §8).
Future<bool> confirmLeave(BuildContext context, WidgetRef ref) async {
  if (ref.read(recordSessionProvider).from == null) return true;
  final t = context.t.session;
  final leave = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(t.leaveTitle),
      content: Text(t.leaveBody),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(t.cancel)),
        TextButton(onPressed: () => Navigator.pop(context, true), child: Text(t.leave)),
      ],
    ),
  );
  return leave ?? false;
}

/// 고리 노선의 출발역을 다시 누르면 지울지 한 바퀴 돌지 묻는다. 닫으면 null이다.
Future<bool?> askLap(BuildContext context, String name) {
  final t = context.t.session;
  return showDialog<bool>(
    context: context,
    builder: (context) => SimpleDialog(
      title: Text(name),
      children: [
        SimpleDialogOption(
          onPressed: () => Navigator.pop(context, false),
          child: Text(t.clear),
        ),
        SimpleDialogOption(
          onPressed: () => Navigator.pop(context, true),
          child: Text(t.lap),
        ),
      ],
    ),
  );
}

/// 병주 선의 색 (DESIGN §8.1). 분기 곡선과 같다.
LaneStyle laneStyleOf(AppTokens tokens) =>
    LaneStyle(color: tokens.lineUnridden, gone: tokens.selectorGone, background: tokens.surface);

/// 선택기의 한 줄을 그린다.
class SessionLineTile extends StatelessWidget {
  const SessionLineTile({super.key, required this.line, this.prev, required this.next, required this.trunk, this.brackets = const [], this.mainBrackets = const [], this.foldBracket});

  /// 이 줄에 걸치는 접힌 선형의 괄호 토막 (DESIGN §8.3)
  final ({List<BracketPiece> pieces, double? nodeY, double reach})? foldBracket;

  /// 접힌 선형 안 줄에 걸치는 본선 괄호 토막. 접힌 선형 칸으로 옮기지 않고 제자리에 그린다 (DESIGN §8.3)
  final List<BracketPiece> mainBrackets;

  final SelectorLine line;

  /// 이 줄에 걸리는 괄호 토막 (사용자 결정 2026-11-19)
  final List<BracketPiece> brackets;
  final SelectorLine? prev;
  final SelectorLine? next;

  final TrunkStyle trunk;

  @override
  Widget build(BuildContext context) {
    var tile = _tile(context);
    final inFold = FoldView.of(context)?.ctx.containsKey(line) ?? false;
    // 접힌 선형 안의 분기·끝 이어짐·안내 줄은 글자까지 통째로 선형 칸으로 옮긴다 (목업과 같다). 역 줄은 그림만 옮기고 글자는 본선 역과 같은 줄이다
    final padded = inFold && foldPadded(line);
    if (brackets.isNotEmpty && line is! StopLine) {
      final overlay = BracketOverlay(brackets, nodeY: line is ArchiveLine ? PlainPainter.nodeY : null);
      tile = CustomPaint(foregroundPainter: inFold && !padded ? FoldPainter(overlay, ctx: null, centerY: 24, shiftOnly: true) : overlay, child: tile);
    }
    if (padded) tile = Padding(padding: const EdgeInsets.only(left: foldTextShift), child: tile);
    if (mainBrackets.isNotEmpty) tile = CustomPaint(foregroundPainter: BracketOverlay(mainBrackets), child: tile);
    final fb = foldBracket;
    return fb == null ? tile : CustomPaint(foregroundPainter: FoldBracketOverlay(fb.pieces, nodeY: fb.nodeY, reach: fb.reach), child: tile);
  }

  Widget _tile(BuildContext context) {
    final ends = trunk.ends(line, prev: prev, next: next);
    return switch (line) {
      final StopLine stop => _StopTile(brackets: brackets, line: stop, above: ends.above, below: ends.below),
      final BranchLine branch => _BranchTile(line: branch, trunk: ends.above),
      final EndLine end => _EndTile(line: end, trunk: ends.above),
      final ArchiveLine archive => _ArchiveTile(line: archive, above: ends.above, below: ends.below),
      final NoticeLine notice => _NoticeTile(line: notice, piece: ends.above, trunk: trunk),
      final FoldLine fold => FoldHeadTile(line: fold, trunk: ends.above, next: next, prev: prev),
    };
  }
}

class _StopTile extends ConsumerWidget {
  const _StopTile({required this.line, required this.above, required this.below, this.brackets = const []});

  final StopLine line;
  final List<BracketPiece> brackets;
  final TrunkPiece? above;
  final TrunkPiece? below;

  Future<void> _tap(BuildContext context, WidgetRef ref, RecordSessionState state) async {
    OneWayBubble.dismiss();
    final session = ref.read(recordSessionProvider.notifier);
    final row = line.row;
    if (!session.asksLap(row)) return _explain(context, ref, session.tap(row));
    final lap = await askLap(context, state.nameOf(row.node));
    if (lap == null) return;
    if (lap) {
      session.pickLap();
    } else if (context.mounted) {
      _explain(context, ref, session.tap(row));
    }
  }

  void _explain(BuildContext context, WidgetRef ref, OneWayNote? note) => explainOneWay(context, ref, note);

  /// 고를 수 없는 역을 누르면 이유를 알린다 (10-30 승인 목업).
  void _whyNot(BuildContext context, RecordSessionState state) {
    final t = context.t.session;
    showNotice(
      ScaffoldMessenger.of(context),
      // 임시 운행만 있는 계통은 폐지·운휴가 아니라 그날 임시 열차가 없던 것이다 (사용자 결정 2026-11-19)
      line.row.viewOnly
          ? (line.row.noBoarding
              ? t.whyViewNoBoarding
              : line.row.staffOnly
                  ? t.whyViewStaff
                  : t.whyViewSignal)
          : state.isTemporary
              ? t.tempNoRun
              : line.row.state == StopState.suspended
                  ? t.whySuspended
                  : t.whyClosed,
      noWidow: true,
    );
  }

  /// 역의 상태를 적는 글과 읽는 글 (DESIGN §8 탑승일 상태표, §8.1 접근성). 적을 것이 없으면 [note]가 null이고, 읽기는 늘 있다
  ({String? note, String spoken}) _stateText(BuildContext context, {required bool temp}) {
    final session = context.t.session;
    final t = session.state;
    final row = line.row;
    final closed = row.handedTo == null ? row.closeYear : null;
    ({String? note, String spoken}) since(String? year) =>
        (note: t.since(year: year ?? '?'), spoken: year == null || year == '?' ? session.spokenNotOpen : session.spokenSince(year: year));
    ({String? note, String spoken}) until(String? year) =>
        (note: t.until(year: year ?? '?'), spoken: year == null || year == '?' ? session.closedUnknown : session.spokenClosed(year: year));
    ({String? note, String spoken}) suspended(String? year) => year == null
        ? (note: t.suspended, spoken: t.suspended)
        : (note: t.suspendedSince(year: year), spoken: session.spokenSuspendedSince(year: year));
    final out = switch (row) {
      // 임시 운행만 있는 계통은 끝난 해·운휴를 어느 날에도 붙이지 않는다 (사용자 결정 2026-11-19)
      _ when temp => (note: null, spoken: session.spokenOpen),
      // 역은 있으나 그날 이 계통이 서지 않는 끝 노드: 보통 역 모양에 「승하차 불가」 (결정 A 추천안, 2026-11-21)
      SelectorRow(noBoarding: true) => (note: session.spokenPassing, spoken: session.spokenPassing),
      // 그날 신호장·분기점으로 지나는 행(회색)은 역 정차가 끝난 해를 붙이지 않는다. 신호장이 없어지면 그때 폐지 해가 붙는다
      SelectorRow(passing: true) => (note: null, spoken: session.spokenPassing),
      _ => switch (row.state) {
          StopState.maybe => (note: t.maybe, spoken: closed == null ? session.spokenOpen : session.spokenClosed(year: closed)),
          StopState.beforeOpen => since(row.openYear),
          // 운휴는 시작 해를 붙인다(폐역 「~해」와 짝). 역 정차만 운휴인 곳(全列車通過, 羽前前波)도 같다 (사용자 결정 2026-11-16)
          StopState.suspended => suspended(row.suspendedSince),
          StopState.offSeason => (note: t.offSeason, spoken: t.offSeason),
          // 쉬었다가 다시 서는 역은 다시 서는 해를 적는다(전시 휴지 「1952~」, 겨울 통과 「2026~」)
          StopState.closed when row.reopenYear != null => since(row.reopenYear),
          StopState.closed || StopState.lineClosed || StopState.noEdge => until(row.closeYear),
          // 이관으로 끝난 정차는 폐역이 아니라 괄호로만 알린다 (DESIGN §8.0.1 B안)
          StopState.open => closed == null
              ? (note: null, spoken: session.spokenOpen)
              : (note: t.until(year: closed), spoken: '${session.spokenOpen}, ${session.spokenClosed(year: closed)}'),
          // 날짜를 모르면 폐역의 끝난 해는 아는 해 그대로다(「~1977」). 물음표는 끝난 해 자체를 모를 때만이다(「~?」·「~195?」).
          // 아는 해에 물음표를 덧붙이면 그 해가 불확실한 것처럼 읽혔다 (10-2회차 C3, 2026-11-12 「~1962?」를 고침)
          // 날짜를 모를 때 지금 운휴 중인 역은 「운휴 2022~」다
          StopState.unknown => closed != null
              ? (note: t.until(year: closed), spoken: session.spokenClosed(year: closed))
              : row.closeYear == null && row.suspendedSince != null
                  ? suspended(row.suspendedSince)
                  : (note: null, spoken: session.spokenOpen),
        },
    };
    // 괄호와 같은 해에 폐역된 역은 괄호 안내에 해가 있다. 더 일찍 폐역된 역에만 적는다
    return line.quiet ? (note: null, spoken: out.spoken) : out;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(recordSessionProvider);
    final book = ref.watch(nameBookOnProvider(state.day));
    // 구독은 build에서 한다. 자식이 나중에 부르는 콜백 안에서 watch하지 않는다
    final rules = ref.watch(displayRulesProvider);
    final t = context.t.session;
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final row = line.row;
    final picked = state.isPicked(row.seq);
    final end = row.seq == state.from?.seq || row.seq == state.to?.seq;
    // 기록 수정이면 고치는 기록의 역은 탄 역으로 칠하지 않는다. 구간(riddenEdgesExcludingProvider)과 같은 기준이다
    final editing = state.editingRideId;
    final marks = editing == null ? ref.watch(stationMarksProvider) : ref.watch(stationMarksExcludingProvider(editing));
    final mark = marks.of(ref.watch(networkProvider), row.node);
    // 보이기만 하는 행(그날 끝이 아닌 신호장·승하차 불가 역)은 고를 수 없어도 흐리게 그리지 않는다
    final tier3 = !row.selectable && !row.viewOnly;
    // 임시 운행만 있는 계통: 운행일이 아닌 날의 역은 영업 역과 같은 크기의 흐린 원·흐린 이름이다(폐역의 작은 원·「~해」와 다르다).
    // 끝난 해·운휴 표시는 어느 날에도 붙이지 않는다 (사용자 결정 2026-11-19, 목업 5판)
    final temp = state.isTemporary;
    final fade = temp && tier3;
    // 줄 높이와 원 자리는 괄호 갈고리와 함께 쓰는 한 함수에서 온다
    final geometry = stopRowGeometry(context, line, temporary: temp);
    final baseStyle = fade
        ? text.titleMedium?.copyWith(fontWeight: FontWeight.w500, color: tokens.textMuted)
        : tier3
        ? closedNameStyle(text, tokens)
        : text.titleMedium?.copyWith(fontWeight: end ? FontWeight.w700 : FontWeight.w500, color: tokens.text);
    final nameLocale = japaneseOnlyLocale(name0: state.nameOf(row.node));
    final top = geometry.top;
    final centerY = geometry.centerY;
    final status = _stateText(context, temp: temp);
    final note = status.note;
    final name = state.nameOf(row.node);
    // 그날 한 방향 열차만 서는 역은 이름 뒤에 화살표 칩을 붙인다 (DESIGN §8 한 방향 정차, 사용자 결정 2026-11-12)
    final oneWay = state.stopDirections[row.seq];
    final oneWayLabel = oneWay == null
        ? null
        : oneWay.use == 'alight'
        ? t.onlyAlight
        : switch (oneWay.label) {
            'down' => t.onlyDown,
            'up' => t.onlyUp,
            _ => t.onlyOneWay,
          };
    // 다른 언어판은 일본어 이름, 일본어판은 한자 이름의 읽기(히라가나)를 작게 단다. 읽기 근거가 없으면 한자만이다
    final aside = StationAside.of(name: name, japanese: state.japanese[row.node], reading: state.readings[row.node]);

    // 날짜 모름일 때 예전에만 仮乗降場·臨時駅이었던 역의 작은 표식 (사용자 결정 2026-11-07)
    final past = switch (state.pastMarks[row.node]) {
      'kari' => (label: t.pastKari, spoken: t.spokenPastKari),
      'rinji' => (label: t.pastRinji, spoken: t.spokenPastRinji),
      _ => null,
    };
    // 営業キロ를 몰라 추정한 역은 숫자 뒤에 `?` (54.1?, DESIGN §4.5)
    final km = row.kmCum;
    final kmText = km == null ? '?' : '${km.toStringAsFixed(1)}${row.kmEstimated ? '?' : ''}';
    // 이관 구간의 역은 구분선이 저장 노선을 알린다. 줄마다 적지 않는다 (DESIGN §8.0.1 B안)
    // 제목이 이미 그 노선이면(이관된 노선의 옛 날짜 화면) 줄마다 되풀이하지 않는다
    final other = row.handedTo != null ? null : row.savedAs;
    final saved = other != null && other != ref.watch(recordSessionProvider.notifier).shownLine ? other : null;
    final returns = line.returnsTo;
    // 그날 서지 않는 역의 환승·병주는 캡슐 없이 적는다 (DESIGN §8.1)
    final capsuled = row.capsuled(dated: state.date != null);
    final onTransfers = capsuled && line.transfers.isNotEmpty;
    // 1950년 전에 정차가 끝난 역은 열람 전용 역과 같은 꽉 찬 작은 점이다 (사용자 결정 2026-11-08)
    final archived = row.beforeFloor;
    final circle = archived ? 3.5 : (geometry.big ? 8.5 : 4.5);
    // 접힌 선형 안 역은 고를 수 있어도(날짜 모름) 분기선과 같은 짙은 회색 테다 (DESIGN §8.3)
    final inFold = FoldView.of(context)?.ctx.containsKey(line) ?? false;
    final ring = end || picked || mark != StationMark.none
        ? tokens.lineRidden
        : (tier3 ? tokens.textClosed : (inFold ? tokens.lineUnridden : tokens.text));
    final count = line.transfers.fold(0, (sum, group) => sum + group.items.length);
    // 줄 안쪽을 가리므로(TapSemantics) 여기에 넣지 않은 글은 화면 읽기에 없다. 화면에 적는 글을 같은 조건으로 넣는다:
    // 갈아타는 노선 이름, 다른 노선으로 저장된다는 안내, 옮긴 역 안내 (9회차 4차 점검 R4B-17)
    final spoken = [
      name,
      ?past?.spoken,
      if (oneWay != null)
        switch (oneWay) {
          NetStopDirection(use: 'alight') => t.onlyAlight,
          NetStopDirection(label: 'down') => t.spokenOnlyDown,
          NetStopDirection(label: 'up') => t.spokenOnlyUp,
          _ => t.spokenOnlyOneWay,
        },
      if (km != null) spokenKm(context, km),
      status.spoken,
      if (mark != StationMark.none) t.spokenRidden,
      if (saved != null) t.savedAs(line: book.lines[saved] ?? saved),
      if (state.movedNotes[row.node] case final moved?) t.movedTo(year: moved.year, name: koDirectional(context, moved.name)),
      if (count > 0) t.spokenTransfer(n: count),
      if (returns == null) ..._transferSpoken(context, line, name, state, book.lines, rules),
      for (final end in line.laneEnds) _laneEndSpoken(context, end, state, book.lines, name),
      if (row.seq == state.from?.seq) t.spokenFrom else if (row.seq == state.to?.seq) t.spokenTo,
    ].join(', ');
    // 이름 오른쪽의 작은 글자들. 이름 첫 줄에 맞춰 조금 내린다
    Widget side(String label, TextStyle? style, {TextAlign? align}) => Padding(
          padding: const EdgeInsets.only(top: 3),
          child: NoWidowText(label, textAlign: align, style: style),
        );
    // 오른쪽 묶음 칸의 글: 「출발·도착」, 몇 역 앞, 상태 꼬리표, km. 그리는 글과 폭을 재는 글이 같은 목록이다
    final away = state.stopsAway(row);
    final sideItems = <_SideItem>[
      if (end)
        (
          label: row.seq == state.from?.seq ? t.from : t.to,
          style: text.bodySmall?.copyWith(color: tokens.lineRidden, fontWeight: FontWeight.w700),
          align: null,
          pick: true,
        ),
      if (away != null) (label: t.away(n: away), style: text.bodySmall?.copyWith(color: tokens.textMuted), align: null, pick: true),
      if (note != null) (label: note, style: text.bodySmall?.copyWith(color: tokens.textClosed), align: TextAlign.end, pick: false),
      (
        label: kmText,
        style: text.bodySmall?.copyWith(
          // 이관 띠 안 역의 km는 이어받은 노선의 km라 흐리게 적는다 (DESIGN §8.3)
          color: tier3 || state.foreignKm.contains(row.seq) ? tokens.textClosed : tokens.textMuted,
          fontFeatures: tabularFigures,
        ),
        align: null,
        pick: false,
      ),
    ];
    // 오른쪽 묶음 칸의 폭은 글자 칸의 6할까지다
    final sideMax = (MediaQuery.sizeOf(context).width - SelectorRuler.textX - 12) * .6;
    // 오른쪽 묶음 칸은 화면의 모든 역 줄이 같은 폭이다(「출발」·「도착」·「+N역」 가운데 가장 긴 것 + km 가장 긴 것).
    // 역을 눌러 「출발」이 붙거나 떨어져도 이름 칸 폭이 그대로라 줄이 다시 접히거나 높이가 출렁이지 않는다(일본어 （臨）偕楽園 + 한 방향 칩)
    final pickStyle = text.bodySmall?.copyWith(fontWeight: FontWeight.w700);
    final column = sideColumnOf(
      context,
      labels: [t.from, t.to, t.away(n: math.max(99, state.rows.length))],
      labelStyle: pickStyle,
      maxKm: longestKmLabel(state.rows),
      kmStyle: text.bodySmall?.copyWith(fontFeatures: tabularFigures),
    );
    final lockedSide = math.min(column.width, sideMax);
    // 큰 글자·좁은 폭이라 고른 표시(「출발」·「+N역」)와 km가 한 줄에 안 들어가면 고른 표시는 늘 제 줄이다.
    // 표시가 없는 줄도 그 줄 자리를 비워 둬 역을 눌러도 줄 수(높이)가 그대로다
    final stacked = column.width > sideMax;
    Widget pickSlot(Widget child) => SizedBox(width: lockedSide, child: Align(alignment: AlignmentDirectional.centerEnd, child: child));
    // 고를 수 없는 역도 누르면 이유를 알린다. 화면 읽기의 실행도 같은 일을 한다
    final onTap = row.selectable ? () => _tap(context, ref, state) : () => _whyNot(context, state);
    return TapSemantics(
      container: true,
      enabled: row.selectable,
      selected: picked,
      label: spoken,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        child: CustomPaint(
          painter: foldPaint(context, line, StopPainter(
            compact: foldCompact(context, line),
            brackets: brackets,
            lanes: line.lanes,
            laneStyle: laneStyleOf(tokens),
            endUp: switch (line.endUp) {
              null => null,
              true when !temp => tokens.selectorGone,
              _ => tokens.lineUnridden,
            },
            endDown: switch (line.endDown) {
              null => null,
              true when !temp => tokens.selectorGone,
              _ => tokens.lineUnridden,
            },
            centerY: centerY,
            above: above,
            below: below,
            ring: ring,
            // 승하차 불가 끝 노드(분기점·신호장, 그날 서지 않는 계통 끝 역)는 같은 크기·모양에 가운데만 회색이다 (junction-nodes-rule)
            fill: archived
                ? tokens.textClosed
                : (end || mark == StationMark.stepped ? tokens.lineRidden : (row.passing ? tokens.textClosed : tokens.surface)),
            background: tokens.surface,
            radius: circle,
            ringWidth: tier3 && !fade ? 2 : 3.5,
            selected: end,
            selectColor: tokens.lineRidden,
            dots: [
              // 폐역의 환승은 캡슐 없이 글자로만 적는다 (DESIGN §8.1)
              if (onTransfers)
                for (final group in line.transfers)
                  TransferDot(
                    flow: group.flow,
                    color: group.gone ? tokens.selectorGone : tokens.lineUnridden,
                    number: group.number,
                  ),
            ],
            capsule: line.transfers.every((group) => group.gone)
                ? tokens.selectorGone
                : tokens.lineUnridden,
            laneCapsule: capsuled,
            stemUp: line.branchUp
                ? (line.branchUpGone ? tokens.selectorGone : tokens.lineUnridden)
                : foldShoulder(context, line, up: true),
            stemDown: line.branchDown
                ? (line.branchDownGone ? tokens.selectorGone : tokens.lineUnridden)
                : foldShoulder(context, line, up: false),
          ), centerY: centerY),
          child: Padding(
            padding: EdgeInsets.fromLTRB(SelectorRuler.textX, top, 12, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 읽기는 이름 마지막 줄의 남은 자리에 통째로 들어가면 이름 바로 뒤에, 조금이라도 넘치면 이름·오른쪽 묶음 줄 아래의
                // 제 줄에 글자 칸 전체 폭으로 둔다. 이름 칸(오른쪽 묶음을 뺀 좁은 칸) 안에서 줄을 바꾸면 2~3 글자씩 쪼개져 매달렸다 (10-2회차 B4)
                LayoutBuilder(builder: (context, full) {
                  final asideStyle = text.bodySmall?.copyWith(
                    color: tier3 ? tokens.textClosed : tokens.textMuted,
                  );
                  // 이름 칸의 폭 = 글자 칸 - 사이 10 - 오른쪽 묶음 폭. 묶음은 Wrap과 같은 규칙으로 줄을 나눠 잰다. 고정 폭보다 좁아지지 않는다
                  final nameRoom = full.maxWidth - 10 - math.max(lockedSide, _wrapWidth(context, sideItems, sideMax, spacing: 10)) - 1;
                  final besideName = aside == null || _fitsAfter(
                    context,
                    TextSpan(children: [
                      japaneseTextSpan(
                        noWidow(name),
                        style: nameLocale == null
                            ? fitLongWord(context, name, baseStyle, nameRoom)
                            : japaneseStyle(fitLongWord(context, name, baseStyle, nameRoom)),
                        locale: nameLocale,
                      ),
                      if (past != null) TextSpan(text: ' ${past.label}', style: text.labelSmall),
                    ]),
                    StationAside.span(aside, asideStyle),
                    nameRoom,
                    // 한 방향 칩은 글자 폭으로 잴 수 없어 넉넉히 더한다
                    extra: oneWay == null ? 0 : 72 * MediaQuery.textScalerOf(context).scale(1),
                  );
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 10,
                        children: [
                          Expanded(
                            child: LayoutBuilder(builder: (context, box) {
                              final style = fitLongWord(context, name, baseStyle, box.maxWidth);
                              // 이름·읽기의 마지막 줄에 한 글자만 남지 않게 묶는다. 잴 때도 그리는 글과 같은 글이다 (F4 2026-12-07)
                              final shown = noWidow(name);
                              return Text.rich(
                                TextSpan(
                                  children: [
                                    // 글머리 전각 여는 괄호(「（臨）…」)는 반각 폭으로 그려 다른 역 이름과 왼쪽 끝을 맞춘다 (13회차)
                                    japaneseTextSpan(shown, style: nameLocale == null ? style : japaneseStyle(style), locale: nameLocale),
                                    if (oneWay != null)
                                      WidgetSpan(
                                        alignment: PlaceholderAlignment.middle,
                                        // 하차전용은 방향 칩이 아니라 화살표를 붙이지 않는다 (사용자 결정 2026-11-12)
                                        child: _OneWayChip(
                                          down: oneWay.use == 'alight' ? null : oneWay.direction == seqUp,
                                          label: oneWayLabel!,
                                          muted: tier3,
                                        ),
                                      ),
                                    if (past != null)
                                      TextSpan(
                                        text: ' ${past.label}',
                                        style: text.labelSmall?.copyWith(color: tokens.textMuted),
                                      ),
                                    if (aside != null && besideName) StationAside.span(aside, asideStyle),
                                  ],
                                ),
                              );
                            }),
                          ),
                          // 이름 오른쪽의 작은 글자들은 한 줄에 다 들어가면 전과 같은 자리다. 「출발」·꼬리표·km가 한꺼번에 붙어
                          // 글자 칸의 6할을 넘으면 다음 줄로 넘긴다. 한 줄로만 두면 이름 칸이 0이 되고 줄이 넘쳤다
                          // (会津線 옛 선형의 舟子 가승강장을 고른 줄, 360 폭·큰 글자, 2026-12-04).
                          // 상태 꼬리표는 이름 칸을 밀어내지 않는다. 폭이 모자라면 줄을 바꾼다(360 폭·큰 글자 영어 田端信号場, 5회차 2026-11-26).
                          // 꼬리표 폭은 이 묶음 칸(글자 칸의 6할) 전체까지다. km와 한 줄에 안 들어가면 km가 다음 줄 오른쪽 끝으로 내려간다
                          ConstrainedBox(
                            constraints: BoxConstraints(minWidth: lockedSide, maxWidth: sideMax),
                            child: Wrap(
                              alignment: WrapAlignment.end,
                              spacing: 10,
                              children: [
                                if (stacked && !sideItems.any((item) => item.pick))
                                  pickSlot(Visibility(
                                    visible: false,
                                    maintainSize: true,
                                    maintainAnimation: true,
                                    maintainState: true,
                                    child: side(t.from, pickStyle),
                                  )),
                                for (final item in sideItems)
                                  stacked && item.pick ? pickSlot(side(item.label, item.style, align: item.align)) : side(item.label, item.style, align: item.align),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (aside != null && !besideName) StationAside(aside, style: asideStyle),
                    ],
                  );
                }),
                if (saved != null)
                  NoWidowText(
                    t.savedAs(line: book.lines[saved] ?? saved),
                    style: text.bodySmall,
                  ),
                // 이름까지 바뀐 옛 자리는 역명 바로 아래·환승 목록 위에 「~년 ~로 이전」 (사용자 결정 2026-11-18)
                if (state.movedNotes[row.node] case final moved?)
                  NoWidowText(
                    t.movedTo(year: moved.year, name: koDirectional(context, moved.name)),
                    style: text.bodySmall?.copyWith(color: tier3 ? tokens.textClosed : tokens.textMuted),
                  ),
                if (line.laneEnds.isNotEmpty) _LaneEnds(stop: name, ends: line.laneEnds, state: state, lines: book.lines),
                // 처음 역으로 돌아온 끝 행은 같은 역이라 글을 붙이지 않는다 (사용자 결정 2026-11-12)
                if (returns == null && line.transfers.isNotEmpty)
                  _Transfers(
                    indent: line.laneEnds.isEmpty ? 0 : 18,
                    stop: name,
                    groups: line.transfers,
                    drawn: {for (final end in line.laneEnds) if (!end.item.gone) book.lines[end.item.link.otherLineId] ?? ''},
                    state: state,
                    lines: book.lines,
                    sameCompany: (a, b) => rules.sameCompany(a, b, day: state.day),
                    isJr: rules.isJr,
                  ),
                SizedBox(height: line.transfers.isEmpty && line.laneEnds.isEmpty ? top : 6),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 연결의 상대 역 이름. 같은 이름이거나 없으면 빈 글이다 (DESIGN §8.1 다른 이름 역)
String _linkStation(SelectorLink link, RecordSessionState state, String stop) {
  final other = link.otherNode == null ? '' : state.linkNameOf(link, link.otherNode!);
  return other == stop ? '' : other;
}

/// 연결 뒤의 끝난 해·운휴 중. 임시 운행만 있는 계통은 붙이지 않는다
String? _itemTail(BuildContext context, DisplayLink item, RecordSessionState state, {bool chained = false}) =>
    state.isTemporary ? null : _tail(context, item.link, gone: item.gone, chained: chained, suspended: item.suspended);

/// 병주 끝 이름표의 상대 노선 이름(다른 이름 역이면 괄호)과 이어지는 노선 이름들
(String, List<String>) _laneEndNames(BuildContext context, LaneEnd end, RecordSessionState state, Map<String, String> lines, String stop) {
  final link = end.item.link;
  final station = _linkStation(link, state, stop);
  final name = lines[link.otherLineId] ?? link.otherLineId ?? '';
  return (
    _Entry(name, station, null, gone: false, lineId: link.otherLineId, language: Localizations.maybeLocaleOf(context)?.languageCode).text,
    // 그날 이름이 같은 노선으로 이어지면(2000년까지의 目蒲線: 지금의 目黒線과 多摩川線) 이름을 한 번만 적는다
    [for (final next in end.nexts) lines[next.otherLineId] ?? next.otherLineId ?? '']..removeWhere((next) => next == name),
  );
}

/// 역 줄의 환승을 읽는 글. 화면의 환승 목록([_Transfers])과 같은 글이다: 이관 앞 노선과 끝난 해, 묶음마다의 노선 이름.
/// 병주 끝 이름표로 이미 읽는 노선은 되풀이하지 않는다.
List<String> _transferSpoken(
  BuildContext context,
  StopLine line,
  String stop,
  RecordSessionState state,
  Map<String, String> lines,
  DisplayRules rules,
) {
  final drawn = {for (final end in line.laneEnds) if (!end.item.gone) lines[end.item.link.otherLineId] ?? ''};
  String station(SelectorLink link) => parenthesized(context, _linkStation(link, state, stop));

  final out = <String>[];
  for (final group in line.transfers) {
    for (final item in group.items) {
      if (item.before.isEmpty) continue;
      for (final old in item.before) {
        out.add('${lines[old.otherLineId] ?? ''}${station(old)} ${_tail(context, old, gone: true) ?? ''}'.trim());
      }
      final tail = item.gone
          ? _tail(context, item.link, gone: true, chained: true, suspended: item.suspended) ?? ''
          : context.t.session.state.since(year: _year(item.link.validFromLo) ?? '?');
      out.add('${lines[item.link.otherLineId] ?? ''}${station(item.link)} $tail'.trim());
    }
    final entries = _entriesOf(
      context,
      group.items,
      stop: stop,
      state: state,
      lines: lines,
      sameCompany: (a, b) => rules.sameCompany(a, b, day: state.day),
      isJr: rules.isJr,
    )..removeWhere((e) => !e.gone && e.station.isEmpty && e.names.length == 1 && drawn.contains(e.first));
    out.addAll([for (final entry in entries) entry.text]);
  }
  return out;
}

/// 병주 끝 이름표를 읽는 글: 「○○선 종점」, 「○○선, △△선으로 이어짐」과 끝난 해
String _laneEndSpoken(BuildContext context, LaneEnd end, RecordSessionState state, Map<String, String> lines, String stop) {
  final t = context.t.session;
  final (name, nexts) = _laneEndNames(context, end, state, lines, stop);
  return [
    nexts.isNotEmpty
        ? t.spokenLaneNext(line: name, next: koDirectional(context, nexts.join(', ')))
        : end.terminus
            ? '$name ${t.laneTerminus}'
            : name,
    ?_itemTail(context, end.item, state),
  ].join(' ');
}

/// 병주 선이 역으로 꺾여 닫히는 상대의 이름표. 환승 목록 위에 두고 왼쪽 그림과 같은 모양의 표식을 단다 (DESIGN §8.1).
/// 상대가 거기서 끝나면 「○○선 종점」, 다른 노선으로 이어지면 「○○선 › △△선」이다. 위아래는 표식이 보여 준다.
/// 둘 이상이 함께 닫혀도 노선마다 한 줄이다 (사용자 결정 2026-12-01)
class _LaneEnds extends StatelessWidget {
  const _LaneEnds({required this.stop, required this.ends, required this.state, required this.lines});

  final String stop;
  final List<LaneEnd> ends;
  final RecordSessionState state;
  final Map<String, String> lines;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final style = Theme.of(context).textTheme.bodySmall;
    return LayoutBuilder(builder: (context, box) {
      final labels = <(LaneEnd, String)>[];
      for (final end in ends) {
        final label = _label(context, end, style, box.maxWidth - 18);
        // 그날 이름이 같은 노선은 한 줄이다
        if (!labels.any((x) => x.$1.start == end.start && x.$2 == label)) labels.add((end, label));
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 1,
        children: [
          for (final (end, label) in labels)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                SizedBox(
                  width: 14,
                  height: 16,
                  child: CustomPaint(painter: _HookPainter(start: end.start, color: end.faded ? tokens.selectorGone : tokens.lineUnridden)),
                ),
                Expanded(
                  child: Text(
                    label,
                    style: style?.copyWith(color: end.item.gone && !state.isTemporary ? tokens.textClosed : tokens.textMuted),
                  ),
                ),
              ],
            ),
        ],
      );
    });
  }

  /// 줄은 「›」 앞뒤와 「·」 뒤에서만 바뀐다. 맨 뒤 이름에 「종점」과 끝난 해를 붙여 떨어지지 않게 한다
  String _label(BuildContext context, LaneEnd end, TextStyle? style, double room) {
    final (name, nexts) = _laneEndNames(context, end, state, lines, stop);
    final words = [name, ...nexts];
    words.last = [words.last, if (end.terminus) context.t.session.laneTerminus, ?_itemTail(context, end.item, state)].join(' ');
    final parts = [
      for (final word in words)
        // 한 줄에 드는 이름만 이름 안에서 끊지 않는다
        if (textWidth(context, word, style) <= room) keepTogether(word) else noWidow(word),
    ];
    return [parts.first, if (parts.length > 1) parts.skip(1).join('\u00A0· ')].join(' › ');
  }
}

/// 병주 선이 역으로 꺾이는 모양을 그대로 줄인 표식
class _HookPainter extends CustomPainter {
  const _HookPainter({required this.start, required this.color});

  final bool start;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    const x = 11.5;
    final y = start ? 5.0 : 11.0;
    canvas.drawCircle(Offset(3.6, y), 2.6, paint..strokeWidth = 1.6);
    canvas.drawPath(
      Path()
        ..moveTo(6.6, y)
        ..lineTo(x - 3, y)
        ..quadraticBezierTo(x, y, x, y + (start ? 3 : -3))
        ..lineTo(x, start ? 12.5 : 3.5),
      paint..strokeWidth = 1.8,
    );
  }

  @override
  bool shouldRepaint(_HookPainter old) => old.start != start || old.color != color;
}

/// 글자 한 조각. 같은 역의 같은 회사 노선은 한 조각으로 묶는다.
final class _Entry {
  _Entry(this.name, this.station, this.tail, {required this.gone, required this.lineId, required this.language})
      : first = name,
        names = {name};

  String name;

  /// 묶기 전 첫 노선 이름. 회사 앞머리를 비교한다.
  final String first;

  /// 한 줄에 모은 노선 이름(앞머리를 떼기 전)
  final Set<String> names;
  final String? lineId;
  final String station;
  final String? tail;
  final bool gone;

  /// 화면 언어. 괄호 꼴을 정한다: 영어는 앞을 띄우고(F8 2026-12-07), 일본어는 전각 괄호다(10-2회차 C5) ([parenText])
  final String? language;

  String get text => '$name${parenText(station, language)}${tail == null ? '' : ' $tail'}';
}

/// 같은 역의 같은 회사 노선을 묶은 글 조각들. 이관 앞 노선이 있는 것은 따로 적으므로 뺀다
List<_Entry> _entriesOf(
  BuildContext context,
  Iterable<DisplayLink> items, {
  required String stop,
  required RecordSessionState state,
  required Map<String, String> lines,
  required bool Function(String? a, String? b) sameCompany,
  required bool Function(String? line) isJr,
  bool tails = true,
}) {
  final out = <_Entry>[];
  for (final item in items) {
    if (item.before.isNotEmpty) continue;
    final link = item.link;
    final station = _linkStation(link, state, stop);
    final name = lines[link.otherLineId] ?? link.otherLineId ?? '';
    final tail = tails ? _itemTail(context, item, state) : null;
    final gone = item.gone && !state.isTemporary;
    // 그날 이름이 같은 노선(1988년까지 면허 보유자가 한 회사이던 神戸高速鉄道東西線의 세 노선)은 한 번만 적는다
    if (out.any((e) => e.station == station && e.gone == gone && e.tail == tail && e.names.contains(name))) continue;
    _Entry? same;
    for (final entry in out) {
      if (station.isNotEmpty &&
          !item.gone &&
          !entry.gone &&
          entry.station == station &&
          sameCompany(entry.lineId, link.otherLineId)) {
        same = entry;
      }
    }
    if (same != null) {
      // 앞 노선과 같은 회사 앞머리(낱말 단위)는 한 번만 적는다. 「고베 전철 아리마선·고베 고속선」
      same.name = '${same.name}·${isJr(link.otherLineId) ? name : withoutSharedPrefix(name, same.first)}';
      same.names.add(name);
    } else {
      out.add(_Entry(name, station, tail, gone: gone, lineId: link.otherLineId, language: Localizations.maybeLocaleOf(context)?.languageCode));
    }
  }
  return out;
}

/// 이름을 낱말로 나눈다. 빈칸 말고도 로마자와 한글·가나·한자가 바뀌는 자리에서 나눈다(「Osaka Metro御堂筋線」 → Osaka, Metro, 御堂筋線)
final _word = RegExp(r"[A-Za-z0-9&.'’\-]+|[^\sA-Za-z0-9&.'’\-]+");

/// [first]와 낱말 단위로 겹치는 앞부분(회사 앞머리)을 뗀다. 남는 것이 없으면 그대로다.
/// 여러 낱말 앞머리는 통째로 뗀다. 「Osaka Metro四つ橋線」은 「Osaka」만 떼어 「Metro四つ橋線」이 되던 것을 「四つ橋線」으로 (화면 순회)
String withoutSharedPrefix(String name, String first) {
  final a = _word.allMatches(name).toList();
  final b = [for (final m in _word.allMatches(first)) m[0]];
  var n = 0;
  while (n < a.length && n < b.length && a[n][0] == b[n]) {
    n++;
  }
  return n == 0 || n == a.length ? name : name.substring(a[n].start);
}

/// 역 이름 아래의 환승 목록. 묶음이 둘 이상이면 번호를 붙인다 (DESIGN §8.1).
class _Transfers extends StatelessWidget {
  const _Transfers({
    this.indent = 0,
    required this.stop,
    required this.groups,
    this.drawn = const {},
    required this.state,
    required this.lines,
    required this.sameCompany,
    required this.isJr,
  });

  /// 병주 끝 이름표가 있는 역에서 번호 없는 환승 글을 그 글과 맞춘다
  final double indent;
  final String stop;
  final List<TransferGroup> groups;

  /// 병주 끝 이름표에 이미 적은 노선 이름. 이름이 같은 다른 노선은 되풀이하지 않는다
  final Set<String> drawn;
  final RecordSessionState state;
  final Map<String, String> lines;
  final bool Function(String? a, String? b) sameCompany;
  final bool Function(String? line) isJr;

  /// 다른 이름 역이면 괄호로 적는다 (DESIGN §8.1).
  String _station(BuildContext context, SelectorLink link) => parenthesized(context, _linkStation(link, state, stop));

  String _lineName(String? id) => lines[id] ?? id ?? '';

  InlineSpan _span(List<_Entry> entries, BuildContext context) {
    final tokens = context.tokens;
    final style = Theme.of(context).textTheme.bodySmall;
    return TextSpan(
      children: [
        for (final (index, entry) in entries.indexed) ...[
          if (index > 0) TextSpan(text: ' · ', style: style?.copyWith(color: tokens.textClosed)),
          TextSpan(
            text: noWidow(entry.text),
            style: style?.copyWith(color: entry.gone ? tokens.textClosed : tokens.textMuted),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final children = <Widget>[];
    for (final group in groups) {
      for (final item in group.items) {
        if (item.before.isEmpty) continue;
        for (final old in item.before) {
          children.add(
            NoWidowText(
              '${_lineName(old.otherLineId)}${_station(context, old)} ${_tail(context, old, gone: true) ?? ''}',
              style: text.bodySmall?.copyWith(color: tokens.textClosed),
            ),
          );
        }
        // 이관 뒤 폐지되면 선은 3단계이고 글자는 폐선색이다 (DESIGN §8.1)
        children.add(
          NoWidowText(
            '${_lineName(item.link.otherLineId)}${_station(context, item.link)} '
                '${item.gone ? _tail(context, item.link, gone: true, chained: true, suspended: item.suspended) ?? '' : context.t.session.state.since(year: _year(item.link.validFromLo) ?? '?')}',
            style: text.bodySmall?.copyWith(color: item.gone ? tokens.textClosed : tokens.textMuted),
          ),
        );
      }
      final entries = _entriesOf(context, group.items, stop: stop, state: state, lines: lines, sameCompany: sameCompany, isJr: isJr)
        ..removeWhere((e) => !e.gone && e.station.isEmpty && e.names.length == 1 && drawn.contains(e.first));
      if (entries.isEmpty) continue;
      final body = Text.rich(_span(entries, context));
      final number = group.number;
      children.add(
        number == null
            ? Padding(padding: EdgeInsets.only(left: indent), child: body)
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  _NumberMark(number: number, gone: group.gone),
                  Expanded(child: body),
                ],
              ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 1,
      children: children,
    );
  }
}

/// 목록의 번호. 왼쪽 점의 번호와 같다.
class _NumberMark extends StatelessWidget {
  const _NumberMark({required this.number, required this.gone});

  final int number;
  final bool gone;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final color = gone ? tokens.selectorGone : tokens.lineUnridden;
    // 왼쪽 그림의 번호와 같은 크기로 둔다. 원 안의 숫자는 글자 배율을 따르지 않는다
    return MediaQuery.withNoTextScaling(child: Container(
      width: SelectorRuler.dotRadius * 2 + SelectorRuler.dotWidth,
      height: SelectorRuler.dotRadius * 2 + SelectorRuler.dotWidth,
      margin: const EdgeInsets.only(top: 1.5),
      alignment: Alignment.center,
      decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: color, width: SelectorRuler.dotWidth)),
      child: Text(
        '$number',
        style: TextStyle(fontSize: SelectorRuler.numberSize, height: 1, fontWeight: FontWeight.w700, color: color),
      ),
    ));
  }
}

class _BranchTile extends ConsumerWidget {
  const _BranchTile({required this.line, required this.trunk});

  final BranchLine line;
  final TrunkPiece? trunk;

  void _say(ScaffoldMessengerState messenger, String message) => showNotice(messenger, message, noWidow: true);

  Future<void> _open(BuildContext context, WidgetRef ref, String name) async {
    final t = context.t.session;
    final messenger = ScaffoldMessenger.of(context);
    final session = ref.read(recordSessionProvider.notifier);
    final link = line.item.link;
    if (line.archive != null || !session.canOpen(link.otherLineId)) {
      return _say(messenger, t.archiveLine(name: name));
    }
    if (await confirmLeave(context, ref)) await session.jumpTo(link, line.at);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(recordSessionProvider);
    final book = ref.watch(nameBookOnProvider(state.day));
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final item = line.item;
    final link = item.link;
    final archive = line.archive;
    final name = archive != null
        ? state.archiveNames[archive.id] ?? archive.id
        : book.lines[link.otherLineId] ?? link.otherLineId ?? '';
    final next = link.nextStop == null ? null : state.linkNameOf(link, link.nextStop!);
    final last = link.terminal == null ? null : state.linkNameOf(link, link.terminal!);
    final arrow = next == null ? null : (last == null || last == next ? next : '$next › $last');
    final at = state.nameOf(line.at.node);
    final other = link.otherNode == null ? '' : state.linkNameOf(link, link.otherNode!);
    final station = other == at ? '' : parenthesized(context, other);
    final tail = archive != null ? _untilYear(context, archive.closedYear) : _tail(context, link, gone: item.gone, suspended: item.suspended);
    final color = item.gone ? tokens.textClosed : tokens.textMuted;
    // 옛 이름 줄의 높이는 글자 크기를 따른다. 그림의 곡선 위치가 이 값을 쓴다
    // 옛 이름은 노선 이름과 같은 크기로 적는다(위아래 줄 글자 크기가 달라 보이던 것, 실화면 2026-11-19)
    final oldHeight = MediaQuery.textScalerOf(context).scale(19);
    final centerY = 24.0 + item.before.length * oldHeight;
    void onTap() => _open(context, ref, name);
    // 화면에 적는 글을 다 읽는다: 다른 이름 역, 끝난 해·운휴, 이관 앞 노선 (9회차 4차 점검 R4B-17)
    final spoken = [
      spokenBranchLabel(context.t, '$name$station', arrow),
      ?tail,
      for (final old in item.before) '${book.lines[old.otherLineId] ?? ''} ${_tail(context, old, gone: true) ?? ''}'.trim(),
    ].join(', ');
    return TapSemantics(
      container: true,
      label: spoken,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        child: CustomPaint(
          painter: foldPaint(context, line, BranchPainter(
            compact: foldCompact(context, line),
            goneColor: tokens.selectorGone,
            trunk: trunk,
            color: item.gone ? tokens.selectorGone : tokens.lineUnridden,
            stem: line.stemGone ? tokens.selectorGone : tokens.lineUnridden,
            through: line.throughGone ? tokens.selectorGone : tokens.lineUnridden,
            background: tokens.surface,
            up: line.up,
            stacked: line.stacked,
            endThrough: switch (line.endThrough) {
              null => null,
              true => tokens.selectorGone,
              false => tokens.lineUnridden,
            },
            centerY: centerY,
            fromTrunk: link.midway,
            parallel: line.parallel,
            stemPast: switch (line.stemPast) {
              null => null,
              true => tokens.selectorGone,
              false => tokens.lineUnridden,
            },
            lanes: line.lanes,
            laneStyle: laneStyleOf(tokens),
          ), centerY: centerY, branchY: centerY),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: 48 + item.before.length * oldHeight),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(SelectorRuler.textX, 0, 12, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  // 이 줄의 높이가 곡선 자리(centerY)를 정하므로 한 줄로 못 박는다. 좁은 폭에서 긴 노선 이름이 두 줄로 접혀
                  // 아래 줄과 겹치지 않게 이름만 줄이고(…) 끝난 해는 남긴다 (9회차 4차 점검 R4B-09)
                  for (final old in item.before)
                    SizedBox(
                      height: oldHeight,
                      child: Row(
                        // 글자는 전처럼 줄 위쪽에 붙는다
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Flexible(
                            child: Text(
                              book.lines[old.otherLineId] ?? '',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: text.bodyMedium?.copyWith(fontSize: 13, color: tokens.textClosed),
                            ),
                          ),
                          Text(
                            ' ${_tail(context, old, gone: true) ?? ''}',
                            maxLines: 1,
                            softWrap: false,
                            style: text.bodyMedium?.copyWith(fontSize: 13, color: tokens.textClosed),
                          ),
                        ],
                      ),
                    ),
                  Row(
                    spacing: 8,
                    children: [
                      Expanded(
                        child: Wrap(
                          spacing: 10,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            NoWidowText(
                              '$name$station',
                              style: text.bodyMedium?.copyWith(fontSize: 13, color: color),
                            ),
                            if (arrow != null)
                              NoWidowText(arrow, style: text.bodySmall?.copyWith(fontSize: 11.5, color: color)),
                          ],
                        ),
                      ),
                      if (tail != null)
                        Text(tail, style: text.bodySmall?.copyWith(fontSize: 11.5, color: color)),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EndTile extends ConsumerWidget {
  const _EndTile({required this.line, required this.trunk});

  final EndLine line;
  final TrunkPiece? trunk;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(recordSessionProvider);
    final book = ref.watch(nameBookOnProvider(state.day));
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final first = line.items.first.link;
    final name = book.lines[first.otherLineId] ?? first.otherLineId ?? '';
    final nexts = {
      for (final item in line.items)
        if (item.link.nextStop != null) state.linkNameOf(item.link, item.link.nextStop!),
    }.toList();
    final where = nexts.length > 1
        ? context.t.session.bound(names: nexts.join('·'))
        : nexts.firstOrNull;
    final session = ref.read(recordSessionProvider.notifier);
    // 임시 운행만 있는 계통의 끝 이어짐(직통)은 상대 노선이 살아 있으면 어느 날에도 살아 있게 그린다 (사용자 결정 2026-11-19)
    final gone = !state.isTemporary && line.items.every((item) => item.gone);
    final color = gone ? tokens.textClosed : tokens.textMuted;
    // 끝난 이어짐은 분기 줄처럼 끝난 해를 붙인다 (실화면 검수 2026-11-08, 川内의 宮之城線)
    final tail = gone ? _tail(context, first, gone: true, suspended: line.items.first.suspended) : null;
    // 그날(날짜 모름이면 어느 때든) 진행 방향을 바꿔 들어가는 직통(스위치백)이 있던 끝 이어짐이면 선 왼쪽에 표식을 둔다.
    // 문구는 걸리는 표식 기간이 모두 끝났으면 「있었습니다」다 (11회차 S3)
    final date = state.date;
    final reverse = [for (final item in line.items) ?reverseOn(item.link, date)];
    final t = context.t.session;
    // 한국어 문구는 조사까지 노선 이름에 붙여 넘긴다(「도호쿠 본선으로」·「모노레일로」)
    final toLine = koDirectional(context, name);
    final mark = reverse.isEmpty
        ? null
        : SwitchbackMark(
            color: color,
            spoken: t.spokenReverse,
            message: reverse.contains(ReverseState.now) ? t.reverseNow(line: toLine) : t.reverseUsed(line: toLine),
          );
    final tile = InkWell(
      onTap: session.canOpen(first.otherLineId)
          ? () async {
              if (await confirmLeave(context, ref)) await session.jumpTo(first, line.at);
            }
          : null,
      child: CustomPaint(
        painter: foldPaint(context, line, EndPainter(
          compact: foldCompact(context, line),
          // 묶음의 선은 그 묶음에 현행이 하나라도 있으면 현행색 하나로 옅어진다. 글줄(번호·이름)은 줄마다 제 색이다 (사용자 결정 2026-11-20)
          color: (line.stackOf > 1 ? !line.stackLive : gone) ? tokens.selectorGone : tokens.lineUnridden,
          up: line.up,
          parallel: line.parallel,
          trunkThrough: line.trunkThrough,
          trunkColor: line.trunkGone && !state.isTemporary ? tokens.selectorGone : tokens.lineUnridden,
          stackAt: line.stackAt,
          stackOf: line.stackOf,
          trunk: trunk,
          lanes: line.lanes,
          laneStyle: laneStyleOf(tokens),
          background: tokens.surface,
        )),
        child: ConstrainedBox(
          // 같은 끝의 직통이 여럿이면 줄마다 속이 찬 번호를 붙이고, 번호 옆 스위치백 표식과 헷갈리지 않게 줄 간격을 넉넉히 둔다 (사용자 결정 2026-11-19)
          constraints: const BoxConstraints(minHeight: 48),
          child: line.stackOf > 1
              ? Stack(
                  // 글줄이 줄 높이(48) 안에서 가운데에 오게 제약을 그대로 넘긴다. 번호도 같은 가운데다
                  fit: StackFit.passthrough,
                  children: [
                    Positioned(
                      left: SelectorRuler.textX - 27,
                      top: 0,
                      bottom: 0,
                      child: Center(
                        child: Container(
                          width: 18,
                          height: 18,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(shape: BoxShape.circle, color: gone ? tokens.textClosed : tokens.textMuted),
                          // 원 크기가 고정이라 숫자도 글자 크기 설정을 따르지 않는다(환승 캡슐 번호와 같다). 큰 글자에서 숫자가 원 밖으로 잘렸다 (실화면 2026-11-19)
                          child: Text(
                            '${line.stackAt + 1}',
                            textScaler: TextScaler.noScaling,
                            style: text.labelSmall?.copyWith(fontSize: 11, height: 1, fontWeight: FontWeight.w700, color: tokens.surface),
                          ),
                        ),
                      ),
                    ),
                    _endText(context, text, tokens, book.lines, name, where, tail, color),
                  ],
                )
              : _endText(context, text, tokens, book.lines, name, where, tail, color),
        ),
      ),
    );
    if (mark == null) return tile;
    // 표식 오른쪽 끝은 이어짐 선에서 6 떨어진다. 눌림 영역은 표식과 같은 중심이다
    final dash = trunk == null ? SelectorRuler.trunkX : SelectorRuler.stemX;
    final hit = SwitchbackMark.hitOf(context);
    final center = dash - 6 - SwitchbackMark.sideOf(context) / 2;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        tile,
        Positioned(left: center - hit / 2, top: 0, bottom: 0, width: hit, child: Center(child: mark)),
      ],
    );
  }

  Widget _endText(BuildContext context, TextTheme text, AppTokens tokens, Map<String, String> lineNames, String name, String? where, String? tail, Color color) =>
      Padding(
            padding: const EdgeInsets.fromLTRB(SelectorRuler.textX, 0, 12, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              // 이어받기 전 노선(같은 사슬)은 같은 줄 묶음 안에서 바로 위에 이름과 끝난 해만 적는다. 간격 없이 붙여 한 노선의 이어짐으로 읽힌다
              // (佐世保: 松浦線 ~1988 / 松浦鉄道西九州線 ~2020 → 환승, 사용자 결정 2026-11-19)
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final old in line.items.first.before)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: NoWidowText(
                        '${lineNames[old.otherLineId] ?? old.otherLineId ?? ''}  ${_tail(context, old, gone: true) ?? ''}',
                        style: text.bodyMedium?.copyWith(fontSize: 13, color: tokens.textClosed),
                      ),
                    ),
                  // 폭이 모자라면 방면 역·노선 이름을 말줄임하고 끝난 해는 끝까지 보인다 (실화면 2026-11-19)
                  // 끝난 해는 끝까지 보이고, 모자라면 방면 역부터, 그다음 노선 이름을 말줄임한다.
                  // 끝 글자는 줄 폭의 60%까지만 차지해 아주 좁거나 글자가 클 때도 넘치지 않는다 (실화면 2026-11-19)
                  LayoutBuilder(
                    builder: (context, box) => Row(
                      spacing: 10,
                      children: [
                        // 노선 이름과 방면 역을 한 글줄로 이어 남는 폭을 다 쓰고, 넘치면 끝(방면 역)부터 말줄임한다.
                        // 비율로 폭을 나누면 자리가 남아도 방면 역이 일찍 잘린다 (실화면 2026-11-19 新潟)
                        Flexible(
                          child: Text.rich(
                            TextSpan(
                              style: text.bodyMedium?.copyWith(fontSize: 13, color: color),
                              children: [
                                TextSpan(text: noWidow(name)),
                                if (where != null) ...[
                                  const WidgetSpan(child: SizedBox(width: 10)),
                                  TextSpan(text: noWidow(where), style: text.bodySmall?.copyWith(fontSize: 11.5, color: color)),
                                ],
                              ],
                            ),
                            // 방면 역이 「Nishitetsu Tenjin-Omuta Line K…」로 잘리지 않게 네 줄까지 접는다. 긴 영어 노선 이름은 이름만으로 두 줄을 써서
                            // 기본 글자에서도 두 줄로는 방면 역이 잘렸다 (Osaka City Tram Uehommachishimoajiharacho Line). 줄 높이는 최소 48에서 늘어난다 (기기 순회 2026-11-26·27)
                            maxLines: 4,
                            overflow: TextOverflow.ellipsis,
                            // 말줄임한 글의 실제 폭만 차지한다. 부모 폭을 다 잡으면 꼬리(끝 역) 앞에 빈칸이 벌어진다
                            textWidthBasis: TextWidthBasis.longestLine,
                          ),
                        ),
                        if (tail != null)
                          ConstrainedBox(
                            constraints: BoxConstraints(maxWidth: box.maxWidth * .6),
                            child: Text(tail, maxLines: 1, overflow: TextOverflow.ellipsis, style: text.bodySmall?.copyWith(fontSize: 11.5, color: color)),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
}

class _ArchiveTile extends ConsumerWidget {
  const _ArchiveTile({required this.line, required this.above, required this.below});

  final ArchiveLine line;
  final TrunkPiece? above;
  final TrunkPiece? below;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(recordSessionProvider);
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final stop = line.stop;
    final name = state.archiveNames[stop.id] ?? stop.id;
    final aside = state.archiveAside[stop.id];
    final year = _untilYear(context, stop.closedYear);
    final now = state.archiveNow[stop.id];
    // 폐지 해를 모르면(「?」) 해 없는 문장을 쓴다. 「closed in ?」「（?年廃止）」로 보였다 (기기 순회 2026-11-26)
    final noYear = stop.closedYear.isEmpty || stop.closedYear == '?';
    final message = now == null
        ? (noYear ? context.t.session.archiveStopNoYear(name: name) : context.t.session.archiveStop(name: name, year: stop.closedYear))
        : (noYear
            ? context.t.session.archiveStopNowNoYear(name: name, now: now)
            : context.t.session.archiveStopNow(name: name, year: stop.closedYear, now: now));
    final km = stop.km;
    final style = closedNameStyle(text, tokens);
    void onTap() => showNotice(ScaffoldMessenger.of(context), message, noWidow: true);
    // 열람 전용 역 줄도 km를 단위와 함께 말로 읽는다(기록 대상 역 줄과 같은 [spokenKm], 13회차)
    return TapSemantics(
      container: true,
      label: [
        name,
        ?aside,
        if (noYear) context.t.session.closedUnknown else context.t.session.spokenClosed(year: stop.closedYear),
        if (km != null) spokenKm(context, km),
      ].join(', '),
      onTap: onTap,
      child: InkWell(
      onTap: onTap,
      child: CustomPaint(
        painter: foldPaint(context, line, PlainPainter(
          above: above,
          below: below,
          node: tokens.textClosed,
          lanes: line.lanes,
          laneStyle: laneStyleOf(tokens),
        )),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 36),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(SelectorRuler.textX, 8, 12, 8),
            child: Row(
              spacing: 10,
              children: [
                // 일본어 이름·읽기는 기록 대상 역 줄과 같은 규칙: 이름 마지막 줄에 통째로 들어가면 바로 뒤, 넘치면 다음 줄 맨 앞부터 (사용자 결정 2026-11-16)
                Expanded(
                  child: LayoutBuilder(builder: (context, box) {
                    // 긴 로마자 낱말은 기록 대상 역 줄과 같이 줄인다 (fitLongWord)
                    final fit = fitLongWord(context, name, style, box.maxWidth);
                    final nameSpan = japaneseTextSpan(
                      noWidow(name),
                      style: japaneseOnlyLocale(name0: name) == null ? fit : japaneseStyle(fit),
                      locale: japaneseOnlyLocale(name0: name),
                    );
                    final asideStyle = japaneseStyle(text.bodySmall?.copyWith(color: tokens.textClosed));
                    final beside = aside == null ||
                        _fitsAfter(context, nameSpan, japaneseTextSpan('  ${noWidow(aside)}', style: asideStyle, locale: const Locale('ja')), box.maxWidth);
                    return Text.rich(
                      TextSpan(children: [
                        nameSpan,
                        if (aside != null)
                          japaneseTextSpan(beside ? '  ${noWidow(aside)}' : '\n${noWidow(aside)}', style: asideStyle, locale: const Locale('ja')),
                      ]),
                    );
                  }),
                ),
                Text(year, style: text.bodySmall?.copyWith(color: tokens.textClosed)),
                Text(
                  km == null ? '?' : km.toStringAsFixed(1),
                  style: text.bodySmall?.copyWith(
                    color: tokens.textClosed,
                    fontFeatures: tabularFigures,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      ),
    );
  }
}

/// 이관 날짜를 화면 언어의 날짜 꼴로 적는다(한국어·일본어 `2024.3.16`, 영어 `Mar 16, 2024`). 모르는 자리는 뺀다
String handDateText(Translations t, String raw) {
  final parts = raw.split('-');
  final known = <String>[parts.first];
  for (final part in parts.skip(1)) {
    final n = int.tryParse(part);
    if (n == null || n < 1 || n > (known.length == 1 ? 12 : 31)) break;
    known.add(part);
  }
  return int.tryParse(known.first) == null && !known.first.contains('X') ? handDate(raw) : dateText(t, known.join('-'));
}

/// `2024-03-16` → `2024.3.16`. 모르는 자리는 뺀다. 이설 기간 칩처럼 언어와 상관없이 짧게 적는 자리에 쓴다
String handDate(String raw) {
  final parts = raw.split('-');
  final out = <String>[parts[0]];
  for (final part in parts.skip(1)) {
    final n = int.tryParse(part);
    if (n == null) break;
    out.add('$n');
  }
  return out.join('.');
}

/// 이름 뒤의 한 방향 정차 칩. 화살표는 화면의 위아래, 글은 상·하행 이름이다. 하차전용은 화살표 없이 글만이다 (DESIGN §8 한 방향 정차).
class _OneWayChip extends StatelessWidget {
  const _OneWayChip({required this.down, required this.label, required this.muted});

  final bool? down;
  final String label;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final color = muted ? tokens.textClosed : tokens.textMuted;
    // 좁은 폭·큰 글자에서 남은 칸보다 길면(영어) 넘치지 않게 칸에 맞춰 줄인다
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: _chip(context, color),
    );
  }

  Widget _chip(BuildContext context, Color color) {
    return Container(
      margin: const EdgeInsets.only(left: 8),
      padding: EdgeInsets.fromLTRB(down == null ? 6 : 4, 1, 6, 1),
      decoration: BoxDecoration(
        border: Border.all(color: color),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (down != null) ...[
            Icon(down! ? Icons.south : Icons.north, size: 12, color: color),
            const SizedBox(width: 2),
          ],
          Text(label, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: color, height: 1.2)),
        ],
      ),
    );
  }
}

/// 역 줄의 줄 높이와 원 자리 (DESIGN §8.1). 역 줄 타일과 접힌 선형의 괄호 갈고리가 이 값 하나를 쓴다.
/// 갈고리 쪽에 높이를 따로 적어 두면 줄 종류(보이기만 하는 행, 작은 줄, 임시 운행 계통의 흐린 줄)가 늘 때 어긋난다 (9회차 4차 점검 R4B-10).
///
/// 이름 글자는 어느 줄이나 titleMedium 크기다([closedNameStyle]). 원은 줄이 한 줄이면 가운데이고, 글자가 커 줄이 높아지면 첫 줄 가운데다.
/// [big]은 큰 원(영업 역 크기)인가다. 기록할 수 없는 폐역의 작은 원은 아니다.
({double height, double top, double centerY, bool big}) stopRowGeometry(BuildContext context, StopLine line, {required bool temporary}) {
  final row = line.row;
  final tier3 = !row.selectable && !row.viewOnly;
  final small = tier3 && !temporary;
  final height = line.small ? 32.0 : (small ? 40.0 : 48.0);
  final style = Theme.of(context).textTheme.titleMedium;
  final lineHeight = MediaQuery.textScalerOf(context).scale((style?.fontSize ?? 16) * (style?.height ?? 1.3));
  final top = ((height - lineHeight) / 2).clamp(2.0, 24.0);
  return (height: height, top: top, centerY: top + lineHeight / 2, big: !small);
}

/// 기록할 수 없는 폐역 줄과 열람 전용 역 줄의 이름은 같은 글자다. 예전에는 역 줄 16px·열람 전용 줄 14px로 갈려
/// 한 노선 일람에서 폐역 글씨 크기가 제각각이었다 (西鉄 甘木線 将軍梅前·富安, 사용자 지적 2026-11-18)
TextStyle? closedNameStyle(TextTheme text, AppTokens tokens) =>
    text.titleMedium?.copyWith(fontWeight: FontWeight.w400, color: tokens.textClosed);

final _hangul = RegExp(r'[\uAC00-\uD7A3\u3131-\u318E]');
final _kanjiKana = RegExp(r'[\u3040-\u30FF\u3400-\u9FFF]');

/// 한국어·영어 이름이 없어 일본어 표기 그대로 보이는 이름은 일본어 글꼴 모양으로 그린다. 앱 글꼴(Pretendard)에 한자가 없어
/// 로캘 없이 그리면 시스템 대체 글꼴(중국어 모양)이 골라져 한글 이름보다 크고 모양이 다르다 (2026-11-18)
Locale? japaneseOnlyLocale({required String name0}) =>
    _kanjiKana.hasMatch(name0) && !_hangul.hasMatch(name0) ? const Locale('ja') : null;

/// 일본어 글자(일본어로만 보이는 이름, 이름 옆 일본어·읽기)는 한 일본어 글꼴로, 한글과 같아 보이는 크기로 그린다.
/// 앱 글꼴 Pretendard에는 한국 표준 한자(KS X 1001)만 있어, 競·馬·場·前은 Pretendard 한자(한글과 같은 크기, 약 0.87em)로,
/// 将·国·蛍 같은 일본 신자체는 시스템 일본어 글꼴(1em)로 섞여 그려졌다. 그래서 같은 일본어 이름인 競馬場前과 将軍梅前의 크기가 달랐다
/// (西鉄 甘木線, 사용자 지적 2026-11-18: 일본어만 있는 이름은 한국어 역 이름과 같은 크기). 줄 높이는 원래 글자와 같게 두어 줄기 정렬이 그대로다
const _jaScale = 0.875;
TextStyle? japaneseStyle(TextStyle? base) {
  if (base == null) return null;
  final size = base.fontSize ?? 14;
  return base.copyWith(
    fontFamily: 'Hiragino Sans',
    fontFamilyFallback: const ['Hiragino Kaku Gothic ProN', 'Noto Sans CJK JP', 'Noto Sans JP'],
    fontSize: size * _jaScale,
    height: (base.height ?? 1.3) / _jaScale,
  );
}

/// 역 이름 곁에 작게 다는 글. 다른 언어판은 일본어 이름(현지 이름과 다를 때), 일본어판은 한자 이름의 읽기(히라가나)다.
/// 읽기 근거가 없으면 한자만이다. 역 선택기와 운행 계통 화면이 같은 규칙·같은 꼴로 단다.
///
/// 이름 마지막 줄에 이어 붙일 때는 [span], 제 줄에 따로 둘 때는 이 위젯이다
class StationAside extends StatelessWidget {
  const StationAside(this.aside, {super.key, this.style});

  final String aside;

  /// 바탕 꼴. 일본어 글꼴로 바꿔 그린다([japaneseStyle])
  final TextStyle? style;

  /// 이 역에 달 글. 없으면 null이다
  static String? of({required String name, String? japanese, String? reading}) =>
      reading ?? (japanese != null && japanese != name ? japanese : null);

  /// 이름 뒤에 두 칸 띄워 이어 붙이는 글
  static InlineSpan span(String aside, TextStyle? style) =>
      japaneseTextSpan('  ${noWidow(aside)}', style: japaneseStyle(style), locale: const Locale('ja'));

  @override
  Widget build(BuildContext context) => NoWidowText(aside, locale: const Locale('ja'), style: japaneseStyle(style), japanese: true);
}

/// 오른쪽 묶음 칸의 글 하나. [pick]은 고른 표시(「출발」·「도착」·「+N역」)다
typedef _SideItem = ({String label, TextStyle? style, TextAlign? align, bool pick});

/// 오른쪽 묶음 칸(출발·도착·「+N역」 중 하나와 km)의 고정 폭. 화면의 모든 역 줄이 같은 폭이다.
/// [width]는 글 하나([labels] 가운데 가장 넓은 것, [label]) + 사이 [gap] + 가장 긴 km 글([km])이다.
/// 굵은 텍스트 설정과 글자 배율을 따른다([textWidth])
typedef SideColumn = ({double width, double label, double km});

SideColumn sideColumnOf(
  BuildContext context, {
  required List<String> labels,
  required TextStyle? labelStyle,
  required String maxKm,
  required TextStyle? kmStyle,
  double gap = 10,
}) {
  final key = (
    labels.join('\u0000'),
    maxKm,
    labelStyle,
    kmStyle,
    gap,
    MediaQuery.textScalerOf(context),
    MediaQuery.boldTextOf(context),
    Localizations.maybeLocaleOf(context),
  );
  final hit = _lockedSide;
  if (hit != null && hit.$1 == key) return hit.$2;
  var label = 0.0;
  for (final item in labels) {
    label = math.max(label, textWidth(context, item, labelStyle).ceilToDouble());
  }
  final km = textWidth(context, maxKm, kmStyle).ceilToDouble() + 1;
  final out = (width: label + gap + km, label: label, km: km);
  _lockedSide = (key, out);
  return out;
}

(Object, SideColumn)? _lockedSide;

/// 줄들의 km 글 가운데 가장 긴 것(숫자는 고정 폭이라 글 길이가 곧 폭이다). 같은 줄 목록이면 다시 세지 않는다
String longestKmLabel(List<SelectorRow> rows) => _longestKm[rows] ??= () {
      var longest = '0.0';
      for (final row in rows) {
        final km = row.kmCum;
        final label = km == null ? '?' : '${km.toStringAsFixed(1)}${row.kmEstimated ? '?' : ''}';
        if (label.length > longest.length) longest = label;
      }
      return longest;
    }();

final _longestKm = Expando<String>();

/// [tail]이 [head] 마지막 줄의 남은 자리에 통째로 들어가는가. 화면과 같은 글자 배율로 잰다.
/// 오른쪽 묶음 칸([Wrap], 오른쪽 맞춤)의 폭. Wrap과 같은 규칙으로 줄을 나눠 가장 긴 줄의 폭을 잰다. 글 하나는 [max]를 넘지 않는다
double _wrapWidth(BuildContext context, List<_SideItem> items, double max, {required double spacing}) {
  var widest = 0.0;
  double? run;
  for (final item in items) {
    final width = math.min(textWidth(context, noWidow(item.label), item.style).ceilToDouble(), max);
    if (run != null && run + spacing + width > max) {
      widest = math.max(widest, run);
      run = width;
    } else {
      run = run == null ? width : run + spacing + width;
    }
  }
  return math.max(widest, run ?? 0);
}

bool _fitsAfter(BuildContext context, InlineSpan head, InlineSpan tail, double width, {double extra = 0}) {
  TextPainter paint(InlineSpan span, double max) => TextPainter(
        text: span,
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        locale: Localizations.maybeLocaleOf(context),
      )..layout(maxWidth: max);
  final first = paint(head, width);
  final lines = first.computeLineMetrics();
  final used = (lines.isEmpty ? 0.0 : lines.last.width) + extra;
  first.dispose();
  final second = paint(tail, double.infinity);
  final need = second.width;
  second.dispose();
  return used + need <= width;
}

/// 괄호 맨 위 역 바로 아래의 안내 상자 (사용자 결정 2026-11-19). 이관이면 넘어간 날과 노선, 「노선 보기」, 그 노선으로 기록된다는 말을,
/// 폐지·운휴·개업 전이면 그 해 한 줄만 적는다 (사용자 지시 2026-12-01). 줄기는 상자 왼쪽으로 그대로 지나간다
class _NoticeTile extends ConsumerWidget {
  const _NoticeTile({required this.line, required this.piece, required this.trunk});

  final NoticeLine line;

  /// 상자 왼쪽으로 지나가는 줄기 ([TrunkStyle.noticePiece])
  final TrunkPiece? piece;
  final TrunkStyle trunk;

  /// 괄호 안에서 위치를 몰라 지도에 그리지 못한 구간들(위 역, 아래 역). 이어진 것은 합친다. 괄호 전체면 빈 짝 하나다
  List<(String, String)?> _unlocated(WidgetRef ref) {
    final style = trunk;
    final rows = style is FoldTrunk ? (style.fold.fold.frame ?? style.fold.fold.rows).rows : style.state.visible;
    final top = line.top.seq == null ? -1 : rows.indexWhere((row) => row.seq == line.top.seq);
    final bottom = line.bottom.seq == null ? -1 : rows.indexWhere((row) => row.seq == line.bottom.seq);
    if (top < 0 || bottom < top) return const [];
    int at(String node) => rows.indexWhere((row) => row.node == node, top);
    final found = <(int, int)>{
      for (final m in ref.watch(mapMarkersProvider).value ?? const <MapMarker>[])
        if (m.lineId == style.state.lineId)
          if ((at(m.anchorNode), at(m.toNode)) case (final a, final b) when a >= 0 && b >= 0 && a <= bottom && b <= bottom) (math.min(a, b), math.max(a, b)),
    }.toList()
      ..sort((a, b) => a.$1.compareTo(b.$1));
    final merged = <(int, int)>[];
    for (final part in found) {
      if (merged.isNotEmpty && part.$1 <= merged.last.$2) {
        merged.last = (merged.last.$1, math.max(merged.last.$2, part.$2));
      } else {
        merged.add(part);
      }
    }
    return [
      for (final (a, b) in merged)
        if (a == top && b == bottom) null else (rows[a].node, rows[b].node),
    ];
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final t = context.t.session;
    final colors = noticeTone(line.kind, tokens);
    final book = ref.watch(nameBookOnProvider(ref.watch(recordSessionProvider.select((s) => s.day))));
    final session = ref.read(recordSessionProvider.notifier);
    final lineId = line.lineId;
    final year = line.year ?? '?';
    final title = switch (line.kind) {
      // 이관 날짜가 없으면 날짜 자리를 비운 문장(「부터 ○○선」)이 아니라 노선 이름만 적는다
      NoticeKind.hand => (line.on ?? '').isEmpty
          ? book.lines[lineId] ?? lineId ?? ''
          : t.handSince(date: handDateText(context.t, line.on!), line: book.lines[lineId] ?? lineId ?? ''),
      // 지도에 선형이 없는 폐지 구간이면 함께 적는다 (DESIGN §8.0.1, §7.3)
      NoticeKind.closed => () {
          final note = closedNote(context, year), parts = _unlocated(ref);
          if (parts.isEmpty) return note;
          if (parts.contains(null)) return t.closedOffMap(note: note);
          final state = trunk.state;
          return t.closedPartOffMap(
            note: note,
            parts: [for (final (from, to) in parts.nonNulls) t.stretch(from: state.nameOf(from), to: state.nameOf(to))].join(', '),
          );
        }(),
      NoticeKind.suspended => line.year == null ? t.suspendedSection : t.state.suspendedSince(year: line.year!),
      // 개업 해를 모르면 「?년 개업」이 아니라 해 없는 글이다(폐지 쪽 closedNote와 같은 꼴)
      NoticeKind.before => year == '?' ? t.spokenNotOpen : t.openedSection(year: year),
      NoticeKind.season => t.seasonSection,
    };
    final body = switch (line.kind) {
      NoticeKind.hand => t.handNote,
      NoticeKind.closed || NoticeKind.suspended || NoticeKind.before => null,
      NoticeKind.season => () {
          final months = year.split('-');
          // 달 이름은 번역 파일의 것을 쓴다(영어는 Jan…, 한국어·일본어는 숫자). 코드에 영어 이름을 따로 두지 않는다
          String month(String m) {
            final n = int.tryParse(m) ?? 0;
            return n < 1 || n > 12 ? m : context.t.date.months[n - 1];
          }
          return line.anyDate ? t.noticeSeasonAnySub(from: month(months.first), to: month(months.last)) : t.noticeSeasonSub(from: month(months.first), to: month(months.last));
        }(),
    };
    final open = lineId != null && session.canOpen(lineId);
    Future<void> go() async {
      final at = line.at;
      if (lineId == null || at == null) return;
      if (await confirmLeave(context, ref)) await session.jumpToLine(lineId, at.node);
    }

    return CustomPaint(
      painter: foldPaint(context, line, PlainPainter(above: piece, below: piece, lanes: line.lanes, laneStyle: laneStyleOf(tokens))),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(SelectorRuler.textX - 12, 6, 12, 8),
        child: InkWell(
          onTap: open ? go : null,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(12, 9, 12, 10),
            decoration: BoxDecoration(color: colors.box, borderRadius: BorderRadius.circular(10)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 3,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 8,
                  children: [
                    // 폐지 띠 「… 지도에 없/음」처럼 마지막 줄에 한 글자만 남지 않게 묶는다 (F4 2026-12-07)
                    Expanded(child: NoWidowText(title, style: text.bodySmall?.copyWith(color: colors.title, fontWeight: FontWeight.w700))),
                    if (open) Text(t.handOpen, style: text.bodySmall?.copyWith(color: tokens.lineRidden)),
                  ],
                ),
                if (body != null) NoWidowText(body, style: text.bodySmall?.copyWith(color: colors.body)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 한 방향 운행·정차 때문에 받지 않았거나 돌아가는 길로 받았으면 [context]의 자리(누른 역, 저장 줄의 맞바꾸기 단추) 옆에 말풍선을 띄운다 (DESIGN §8).
void explainOneWay(BuildContext context, WidgetRef ref, OneWayNote? note) {
  if (note == null || !context.mounted) return;
  final t = context.t.session;
  final state = ref.read(recordSessionProvider);
  final rows = state.rows.where((row) => row.selectable).toList();
  final toward = rows.isEmpty ? '' : state.nameOf((note.down ? rows.last : rows.first).node);
  final name = note.node == null ? '' : state.nameOf(note.node!);
  final (title, detail) = switch (note.kind) {
    OneWayKind.stop when note.alight => (t.alightTitle, t.alightDetail),
    // 막힌 역이 누른 역이 아닐 수 있어(출발역) 제목에 역 이름을 넣는다
    OneWayKind.stop => (
        switch (note.label) {
          'down' => t.stopDownTitle(name: name),
          'up' => t.stopUpTitle(name: name),
          _ => t.stopOneWayTitle(name: name),
        },
        t.towardOnly(name: toward),
      ),
    OneWayKind.section => (t.sectionTitle, t.sectionDetail),
    OneWayKind.around => (t.aroundTitle, t.aroundDetail(km: kmLabel(note.meters ?? 0))),
  };
  OneWayBubble.show(
    context,
    title: title,
    detail: detail,
    action: note.canReverse ? t.reverse : null,
    onAction: () => explainOneWay(context, ref, ref.read(recordSessionProvider.notifier).reverse(note)),
  );
}

