import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/date_text.dart';
import '../../../app/session_providers.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/guarded_write.dart';
import '../../../app/widgets/marquee_text.dart';
import '../../../app/widgets/name_value_text.dart';
import '../../../app/widgets/pills.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../i18n/strings.g.dart';
import '../controller/line_search_controller.dart' show SearchRow;
import '../controller/record_session_controller.dart';
import 'fold_view.dart';
import 'line_search_screen.dart';
import 'one_way_bubble.dart';
import 'route_label.dart';
import 'session_body.dart';
import 'session_date.dart';
import 'session_lines.dart';
import 'session_painters.dart';
import 'session_save_bar.dart';

/// 역 선택기 (DESIGN §8, §8.1). 세로 노선도 한 줄에서 두 번 탭한다.
///
/// [edit]를 주면 기록 수정의 선택기다 (ARCHITECTURE §2.3 `/record/:rideId`, §2.4). 부른 쪽이 `recordSessionProvider`를
/// 제 ProviderScope로 덮어 연다: 기록 탭의 입력 상태를 건드리지 않는다. 단추는 「적용」이고 판정한 구간([DraftReady])을 돌려주며
/// 닫는다. 노선 상세로 가는 단추 대신 노선 변경 단추를 단다(바깥 화면으로 나가면 덮은 범위를 벗어난다).
class RecordSessionScreen extends ConsumerStatefulWidget {
  const RecordSessionScreen({super.key, this.returnBack = false, this.edit, this.editLine});

  /// 저장하면 온 목록으로 돌아간다. 이어서 다른 노선을 기록하기 좋다.
  final bool returnBack;

  /// 기록 수정으로 열 때 미리 고를 구간.
  final EditRouteSeed? edit;

  /// 기록 수정에서 노선을 새로 골라 열 때의 그 노선(확인 필요 기록 고치기). [edit]의 탑승일을 쓴다.
  final SearchRow? editLine;

  bool get editing => edit != null;

  @override
  ConsumerState<RecordSessionScreen> createState() => _RecordSessionScreenState();
}

class _RecordSessionScreenState extends ConsumerState<RecordSessionScreen> {
  /// 역 찾기. null이면 찾고 있지 않다.
  String? _query;

  /// 지금 언어의 이름, 일본어 이름, 읽기(일본어판) 어느 쪽으로도 찾는다.
  bool _matches(RecordSessionState state, String node, String query) =>
      matchesStationQuery(query, [state.nameOf(node), state.japanese[node], state.readings[node]]);

  /// 찾기를 열 때 골라 둔 역. 찾는 동안 고른 역이 달라졌으면 닫을 때 그 역으로 옮긴다.
  (int?, int?) _picksAtSearch = (null, null);

  /// 역 찾기 입력 칸. 지우기 단추가 쓴다
  final _queryField = TextEditingController();

  void _openSearch() {
    final state = ref.read(recordSessionProvider);
    _picksAtSearch = (state.from?.seq, state.to?.seq);
    _queryField.clear();
    setState(() => _query = '');
  }

  /// 찾기를 닫는다. 찾아서 고른 역이 있으면 목록에서 그 역으로 옮긴다. 접힌 선형 안의 역이면 그 선형을 편다([_reveal]).
  void _closeSearch() {
    final state = ref.read(recordSessionProvider);
    final (from, to) = _picksAtSearch;
    setState(() => _query = null);
    final picked = state.to?.seq != to ? state.to?.seq : (state.from?.seq != from ? state.from?.seq : null);
    if (picked != null) WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(picked));
  }
  final _lines = ScrollController();
  // 머리글의 노선 이름과 회사 줄은 같은 박자로 흐른다
  final _marquee = MarqueeGroup();

  /// 펼친 접힌 줄 (DESIGN §8.3). 다른 노선에서 접힌 줄 안의 역으로 넘어오면 저절로 펼친다
  final _openFolds = <String>{};
  List<SelectorLine> _shown = const [];
  final _focusKey = GlobalKey();
  int? _focusLine;
  int _lastBuilt = 0;

  @override
  void initState() {
    super.initState();
    // 기록 수정이면 첫 그림 뒤에 연다. 그리는 중에는 상태를 바꿀 수 없다
    if (widget.edit case final seed?) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final controller = ref.read(recordSessionProvider.notifier);
        final line = widget.editLine;
        unawaited(_openEdit(() => line == null
            ? controller.openForEdit(seed)
            : controller.openLineForEdit(
                lineId: line.lineId,
                routeId: line.routeId,
                fromNode: line.fromNode,
                dateInput: seed.dateInput,
                editingRideId: seed.editingRideId,
              )));
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final focus = ref.read(recordSessionProvider).focus;
      if (focus != null) _take(focus);
    });
  }

  /// 기록 수정에서 노선을 연다. 줄을 읽지 못하면 빈 화면에 머물지 않고 닫으며, 앞 화면에 알린다.
  Future<void> _openEdit(Future<void> Function() open) async {
    // 이 State의 context는 이 화면의 알림 자리보다 위다
    final opened = await guardWrite(ScaffoldMessenger.of(context), open, failed: context.t.app.loadFailed);
    if (!opened && mounted) Navigator.of(context).pop();
  }

  /// 옮기라는 요청을 받는다. 요청은 받는 대로 비워 같은 줄을 다시 청해도 다시 옮긴다.
  /// 분기에서 뒤로 돌아와 목록 자리를 되살리는 동안은 그 역으로 옮기지 않는다(되살린 자리가 앞선다)
  void _take(int seq) {
    ref.read(recordSessionProvider.notifier).focusTaken();
    if (_restoring || _restore != null) return;
    _reveal(seq);
  }

  /// 분기·이관 줄로 넘어가기 직전의 목록 자리와 펼친 접힌 줄. 넘어갈 때마다 하나씩 쌓고 뒤로 돌아오면 꺼낸다.
  /// 뒤로 돌아오면 넘어가기 전에 보던 자리 그대로다. 돌아온 역으로 옮기던 것은 맨 위로 돌아간 것처럼 보였다 (13회차 실기기)
  final _trail = <_ListSpot>[];

  /// 뒤로 돌아와 줄이 다 들어오면 되살릴 자리.
  _ListSpot? _restore;

  /// 되살리기 옮기기의 번호. 다른 옮기기가 시작되면([_revealRun]이 바뀌면) 되살리기는 끝난 것이다
  int _restoreRun = -1;
  bool get _restoring => _restoreRun == _revealRun;

  void _onDepth((int, String?, String?)? before, (int, String?, String?) now) {
    if (before == null) return;
    final (depth, lineId, routeId) = now;
    if (depth > before.$1) {
      // 넘어가기 직전: 목록은 아직 앞 노선의 자리다
      _trail.add(_ListSpot(
        lineId: before.$2,
        routeId: before.$3,
        offset: _lines.hasClients ? _lines.offset : 0,
        open: Set.of(_openFolds),
      ));
      _restore = null;
      _revealRun++; // 넘어가면 돌던 옮기기·되살리기는 그만둔다
      return;
    }
    if (depth >= before.$1) return;
    _ListSpot? back;
    while (_trail.length > depth) {
      back = _trail.removeLast();
    }
    // 노선을 새로 열어(깊이 0) 돌아온 것이 아니면 되살린다. 돌아간 노선이 쌓아 둔 노선과 같아야 한다
    if (back == null || back.lineId != lineId || back.routeId != routeId) {
      _restore = null;
      return;
    }
    _revealRun++; // 돌던 옮기기는 그만둔다
    _restore = back;
    _openFolds
      ..clear()
      ..addAll(back.open);
  }

  void _onLines(List<SelectorLine> lines) {
    final spot = _restore;
    final state = ref.read(recordSessionProvider);
    if (spot == null || lines.isEmpty) return;
    _restore = null;
    if (state.lineId != spot.lineId || state.routeId != spot.routeId) return;
    unawaited(_restoreSpot(spot.offset));
  }

  /// 목록을 [offset] 자리로 되돌린다. 게으르게 그리는 목록은 끝 길이를 어림하므로 닿을 때까지 몇 번 다가간다.
  /// 목록이 짧아졌으면 갈 수 있는 끝(0..maxScrollExtent)에서 멈춘다
  Future<void> _restoreSpot(double offset) async {
    final run = ++_revealRun;
    _restoreRun = run;
    try {
      double? lastMax;
      for (var step = 0; step < _revealSteps; step++) {
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted || run != _revealRun || !_lines.hasClients) return;
        final max = _lines.position.maxScrollExtent;
        final to = offset.clamp(0.0, max);
        _lines.jumpTo(to);
        if ((to - offset).abs() < 0.5 || max == lastMax) return;
        lastMax = max;
      }
    } finally {
      if (_restoreRun == run) _restoreRun = -1;
    }
  }

  /// 지금 도는 옮기기의 번호. 새 옮기기가 시작되면 앞의 것은 그만둔다(둘이 번갈아 목록을 끌지 않는다).
  int _revealRun = 0;

  /// 한 프레임을 그리고 기다린다. 기다린 사이 화면을 떠났거나 다른 옮기기가 시작됐으면 거짓이다
  Future<bool> _nextFrame(int run) async {
    setState(() {});
    await WidgetsBinding.instance.endOfFrame;
    return mounted && run == _revealRun;
  }

  /// 고른 역까지 옮긴다. 줄 높이가 제각각이라 그릴 때까지 다가간다.
  Future<void> _reveal(int seq) async {
    final run = ++_revealRun;
    // 먼저 한 프레임을 그려 받은 줄이 화면 목록(_shown)에 들어오게 한다. 노선을 넘어가면 옮기라는 요청이 새 줄의 그리기보다 먼저 와서
    // 앞 노선의 목록에서 번호가 같은 엉뚱한 줄을 찾거나 못 찾고 멈췄다 (13회차 분기·끝 이어짐 넘어가기)
    if (!await _nextFrame(run)) return;
    // 접힌 줄 안의 역이면 그 줄을 먼저 편다
    for (final line in ref.read(recordSessionProvider).lines) {
      if (line is FoldLine && line.lines.any((l) => l is StopLine && l.row.seq == seq) && _openFolds.add(foldKey(line))) {
        if (!await _nextFrame(run)) return;
      }
    }
    int find() => _shown.indexWhere((line) => line is StopLine && line.row.seq == seq);
    var target = find();
    // 아직 들어오지 않았으면 한 프레임 더 기다려 한 번만 다시 찾는다
    if (target < 0) {
      if (!await _nextFrame(run)) return;
      target = find();
    }
    if (target < 0) return;
    setState(() => _focusLine = target);
    for (var step = 0; step < _revealSteps; step++) {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || run != _revealRun || !_lines.hasClients) return;
      final found = _focusKey.currentContext;
      if (found != null) {
        await Scrollable.ensureVisible(found, alignment: 0.3, duration: Duration.zero);
        return;
      }
      // 줄 높이는 그려 본 줄의 평균으로 어림한다(역 줄·분기 줄·안내 상자의 높이가 다르다). 아직 재지 못했으면 역 줄 높이다
      final position = _lines.position;
      final row = _lastBuilt > 0 ? (position.pixels + position.viewportDimension) / (_lastBuilt + 1) : 56.0;
      final jump = (target - _lastBuilt) * row;
      _lines.jumpTo((_lines.offset + jump).clamp(0.0, position.maxScrollExtent));
    }
    // 다가가기를 다 쓰고도 그 줄을 그리지 못했다. 조용히 끝내지 않고 남긴다 (9회차 앱 2차 점검 B11과 같은 꼴)
    LimitWatch.hit('역으로 옮기기: $_revealSteps번 안에 줄 $target을 그리지 못함');
  }

  /// 두 줄 머리글의 작은 단추 하나의 폭.
  static const _stackButtons = 40.0;

  /// 옮기기가 다가가는 횟수의 한도. 닿으면 [LimitWatch]에 남는다.
  static const _revealSteps = 12;

  @override
  void dispose() {
    OneWayBubble.dismiss();
    _lines.dispose();
    _queryField.dispose();
    super.dispose();
  }

  /// 기록 수정에서 노선을 바꾼다. 고르기 전용 검색을 열고, 고른 노선을 고르던 탑승일 그대로 연다.
  Future<void> _changeLine(RecordSessionController controller) async {
    final row = await Navigator.of(context).push<SearchRow>(
      MaterialPageRoute(builder: (context) => LineSearchScreen(onPick: (row) => Navigator.pop(context, row))),
    );
    if (row == null || !mounted) return;
    await _openEdit(() => controller.openLineForEdit(
          lineId: row.lineId,
          routeId: row.routeId,
          fromNode: row.fromNode,
          dateInput: ref.read(recordSessionProvider).dateInput,
        ));
  }

  Future<void> _editDate(RecordSessionController controller, String? current) async {
    final result = await showDialog<DateAnswer>(
      context: context,
      builder: (context) => SessionDateDialog(current: current, today: ref.read(todayProvider), firstYear: ref.read(floorYearProvider), allowFuture: true),
    );
    if (result == null) return;
    await _setDate(controller, result.value);
  }

  /// 탑승일을 바꾼다. 고른 구간을 그날 탈 수 없으면 날짜를 바꾸지 않고 경고한다 (DESIGN §8.0.1 탑승일).
  /// 날짜 칩의 대화상자와 임시 운행일 칩이 함께 쓴다: 어느 쪽으로 바꿔도 거절은 같은 경고로 알린다.
  Future<void> _setDate(RecordSessionController controller, String? raw) async {
    final refused = await controller.setDate(raw);
    if (refused && mounted) await showUnridable(context, context.t.session.unridableDate);
  }

  // 탄 칸 표시는 계통·보이는 행·탄 구간이 그대로면 같다. 검색 글자나 한 바퀴 수를 바꿀 때마다 다시 구하지 않는다
  (Network, String, List<SelectorRow>, Set<int>)? _gapsKey;
  List<bool> _gaps = const [];

  List<bool> _gapsOf(Network network, String routeId, List<SelectorRow> rows, Map<int, StitchOrigin> origin, Set<int> ridden) {
    final key = _gapsKey;
    if (key == null || !identical(key.$1, network) || key.$2 != routeId || !identical(key.$3, rows) || !identical(key.$4, ridden)) {
      _gaps = riddenGaps(network, routeId, rows, origin, ridden);
      _gapsKey = (network, routeId, rows, ridden);
    }
    return _gaps;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(recordSessionProvider.select((s) => (s.depth, s.lineId, s.routeId)), _onDepth);
    ref.listen(recordSessionProvider.select((s) => s.lines), (_, next) => _onLines(next));
    ref.listen(recordSessionProvider.select((s) => s.focus), (_, next) {
      if (next != null) _take(next);
    });
    final state = ref.watch(recordSessionProvider);
    final controller = ref.read(recordSessionProvider.notifier);
    final book = ref.watch(nameBookOnProvider(state.day));
    final network = ref.watch(networkProvider);
    final t = context.t.session;
    final text = Theme.of(context).textTheme;
    final tokens = context.tokens;
    final today = ref.watch(todayProvider);
    // 같은 노선 이어 그리기로 본선 줄에 들어간 계통은 칩이 없다 (DESIGN §8.3)
    final choices = state.mainRoute == null ? controller.routeChoices : [state.mainRoute!, ...state.chips];
    final chosen = state.chips.contains(state.routeId) ? state.routeId : state.mainRoute ?? state.routeId;
    // 기록 수정이면 고치는 기록을 빼고 칠하고 센다. 그 기록이 「이미 탄 구간」으로 보이면 뺀 역도 파랗게 남고 진행률이 부풀었다 (v1.0.4 실기 점검)
    final editingRide = widget.edit?.editingRideId ?? state.editingRideId;
    final ridden = (editingRide == null ? ref.watch(riddenEdgesProvider) : ref.watch(riddenEdgesExcludingProvider(editingRide))).value ??
        const <int>{};
    // 고른 계통이 줄에 없으면(폐지 구간을 숨겨 다른 계통이 본선이 된 때) 실제로 그린 계통의 칸을 본다
    final routeId = chosen;
    final gaps = routeId == null ? const <bool>[] : _gapsOf(network, routeId, state.visible, state.origin, ridden);
    final raw = state.dateInput;
    // 기준일보다 이른 날짜는 입력해도 날짜 모름이다. 칩이 바로 그렇게 보여 준다 (DESIGN §4.6)
    final known = raw != null && state.date != null;
    final dateChip = !known
        ? t.dateUnknown
        : (raw == today
              ? t.today
              : rideDateText(context, raw, today));
    // 물음표는 사용자가 적은 날짜 자체가 범위(해·달·연대)일 때만 붙인다 (DESIGN §5.4). 역의 개업·폐지일이 불확실해 생기는
    // 「있었는지 모르는 역」(StopState.maybe)은 그 역 줄이 알린다. 그것으로 날짜 칩에 물음표를 달면 정확한 하루를 적어도
    // 「?」가 붙어 날짜가 틀린 것처럼 보였다 (10-2회차 B1)
    final unsure = known && state.date!.lo != state.date!.hi;
    final shownLine = controller.shownLine;
    final day = state.day ?? today;
    final units = ref.watch(lineUnitsProvider((line: shownLine, day: day, carryover: ref.watch(carryoverProvider))));
    // 머리의 길이는 그날의 영업 거리다 (DESIGN §2.8 C). 날짜가 있으면 아래 역 목록(같은 노선 이어 그리기로 이은 노선 포함)의
    // km 폭과 같아야 한다. 노선 단위(lineUnits)는 이어 그린 노선을 빼서 「桟橋線 1980」이 목록 3.2 km인데 머리 2.4 km였다 (10-2회차 D2)
    final lineMeters = state.date == null
        ? units.fold(0, (sum, unit) => sum + unit.meters)
        : stitchedSpanMeters(state) ?? network.metersOf(units.map((unit) => unit.edgeId), lineId: shownLine, date: state.date);
    final lineScore = (editingRide == null
            ? ref.watch(scoreTableProvider(const BasisCurrent()))
            : ref.watch(scoreTableExcludingProvider(editingRide)))
        .value
        ?.byLine[shownLine];
    final stuck = state.rows.isNotEmpty && !state.rows.any((row) => row.selectable);
    final query = _query;
    final searching = query != null && query.isNotEmpty;
    // 임시 운행만 있는 계통은 폐지·운휴 괄호를 그리지 않는다. 정식 개업·폐지가 없고 탭 아래 안내가 알린다 (사용자 결정 2026-11-19)
    final lines = state.isTemporary ? [for (final line in state.lines) if (line is! NoticeLine) line] : state.lines;
    final trunk = TrunkStyle(state, gaps, tokens, scroll: _lines);
    // 찾는 동안에는 접힌 선형을 모두 편 배치에서 역을 추린다. 접힌 선형 안의 역도 결과에 나오고,
    // 본선 역과 구별되게 목록에서와 같이 그 선형 칸에 그린다 (9회차 4차 점검 R4B-07)
    final full = layoutFolds(lines, searching ? {for (final l in lines) if (l is FoldLine) foldKey(l)} : _openFolds, trunk, state, tokens,
        toggle: (fold) => setState(() {
              // 디버그 대조용으로 모두 펼쳐 열었으면 그 상태를 펼친 목록으로 옮기고 그다음부터는 누른 대로다
              if (debugOpenAllFolds) {
                debugOpenAllFolds = false;
                _openFolds.addAll([for (final l in state.lines) if (l is FoldLine) foldKey(l)]);
              }
              _openFolds.contains(foldKey(fold)) ? _openFolds.remove(foldKey(fold)) : _openFolds.add(foldKey(fold));
            }));
    final found = searching
        ? [
            for (final line in full.lines)
              if (line is StopLine && _matches(state, line.row.node, query)) line,
          ]
        : const <SelectorLine>[];
    // 역만 추린 목록에는 선형 사이를 잇는 장식(옆을 지나는 선·돌아오는 곡선)을 그리지 않는다. 괄호와 같다
    final layout = searching ? FoldLayout(found, full.ctx, LinkedHashMap.identity(), full.open, full.toggle) : full;
    final shown = layout.lines;
    _shown = shown;
    // 괄호는 검색 중에는 그리지 않는다(역만 추린 목록이라 범위가 없다). 접힌 선형 안의 괄호는 그 선형 줄끼리만 잇는다
    final brackets = searching ? null : bracketPieces(shown, tokens, only: (notice) => !layout.ctx.containsKey(notice));
    // 접힌 선형의 괄호는 본선과 접힌 선형 사이에 따로 그린다 (DESIGN §8.3)
    final folded = searching ? const <SelectorLine, ({List<BracketPiece> pieces, double? nodeY, double reach})>{} : foldBrackets(
            shown,
            lines,
            (kind) => noticeTone(kind, tokens).bracket,
            headY: foldHeadCenterY,
            stopNode: (line) {
              final geometry = stopRowGeometry(context, line, temporary: state.isTemporary);
              return (centerY: geometry.centerY, big: geometry.big);
            },
          );
    // 머리글 높이 계산: 큰 글자에서 제목·회사 줄의 높이를 글자 배율 그대로 잰다
    final scaler = MediaQuery.textScalerOf(context);
    // 한 줄 글의 폭과 높이. 문단 객체는 잰 뒤 바로 돌려준다
    Size sizeOf(String value, TextStyle? style) {
      final painter = TextPainter(
        text: TextSpan(text: value, style: drawnStyle(context, style)),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        // 글자 언어를 넣어야 화면과 같은 글꼴로 잰다. 없으면 일본어 한자가 좁은 대체 글꼴로 재져 칩이 안 내려가고 「JR東…」로 잘렸다 (기기 순회 2026-11-26)
        locale: Localizations.maybeLocaleOf(context),
        maxLines: 1,
      )..layout();
      final size = painter.size;
      painter.dispose();
      return size;
    }

    final chipLabel = unsure ? '$dateChip ?' : dateChip;
    // 예정 날짜의 칩이 제목 자리를 다 차지하면 「예정」을 뺀 날짜만 보인다. 예정은 저장 단추(「예정 저장」)도 알린다
    final chipDay = known && raw != today ? '${dateText(context.t, raw)}${unsure ? ' ?' : ''}' : chipLabel;
    final titleStyle = Theme.of(context).appBarTheme.titleTextStyle ?? text.titleLarge;
    // km 글은 숫자와 단위를 붙여 둔다. 회사·km 줄이 두 줄로 접힐 때 「1.7」과 「km」가 갈리던 것 (기기 순회 2026-11-27)
    final kmText = lineScore == null || !lineScore.started
        ? '${kmLabel(lineMeters)}\u00a0km'
        : t.progress(
            num: kmLabel(lineScore.numMeters),
            den: kmLabel(lineScore.denMeters),
            percent: percentLabel(lineScore),
          ).replaceAll(' ', '\u00a0');
    // 머리글은 줄을 바꾸지 않는다. 넘치는 노선 이름·회사 줄은 흘려 보인다(MarqueeText).
    // 큰 글자에서는 오른쪽 단추 둘을 위로 올리고 그 아래에 날짜 칩을 둔다.
    // 보통·작은 글자는 한 줄이다. 칩을 머리글 아래 줄로 내리거나 제목을 두 줄로 접던 것은 없앴다 (사용자 결정 2026-12-02).
    // 폭 320처럼 좁아 칩 곁의 제목을 읽을 수 없을 때만 큰 글자와 같은 두 줄 머리글이다
    final big = scaler.scale(1) > 1.0;
    final minTitle = SessionDateChip.minTitle(context);
    // 뒤로 단추를 뺀 머리글 폭. 가로 화면의 노치 여백은 머리글이 스스로 비운다
    final headRoom = MediaQuery.sizeOf(context).width - MediaQuery.paddingOf(context).horizontal - kToolbarHeight;
    double besideRow(String label) => headRoom - 8 - SessionDateChip.widthOf(context, label) - kMinInteractiveDimension * 2 - 4;
    double besideStack(String label) => headRoom - 8 - 4 - math.max(SessionDateChip.widthOf(context, label), _stackButtons * 2);
    final cramped = !big && besideRow(chipDay) < minTitle;
    final title = book.lines[shownLine] ?? '';
    // 노선 이름 칸이 빈 시기는 제목이 사업자 이름이다. 회사 줄에 같은 이름을 되풀이하지 않고 거리만 적는다 (A안 2026-12-02)
    final metaText = controller.operatorName.isEmpty || title == controller.operatorName ? kmText : t.meta(operator: controller.operatorName, km: kmText);
    // 회사 이름만 흐르고 km는 그 오른쪽에 붙박는다. 회사가 셋인 노선(東海道本線)에서 km가 흐르는 글 끝에 있어 잘렸다 (10-2회차 B1)
    final metaOperator = controller.operatorName.isEmpty || title == controller.operatorName ? null : controller.operatorName;
    final metaKm = metaOperator == null ? kmText : '${t.meta(operator: '', km: '')}$kmText';
    // 머리글 제목 자리의 글은 머리글 기본 글꼴(titleTextStyle) 위에 bodySmall을 덧입힌 꼴이라 같은 꼴로 잰다. 글꼴 대체로 생기는 몇 px 차이는 여유로 둔다
    final metaStyle = titleStyle?.merge(text.bodySmall) ?? text.bodySmall;
    // 두 줄 머리글에서만 제목과 회사 줄을 잰다. 폭과 높이를 한 번에 재어 두 번 배치하지 않는다
    final measured = (big || cramped) && query == null;
    final titleSize = measured ? sizeOf(title, titleStyle) : Size.zero;
    final metaSize = measured ? sizeOf(metaText, metaStyle) : Size.zero;
    // 큰 글자에서는 늘 두 줄 머리글이다(단추 둘 위, 날짜 칩 아래). 제목 폭에 따라 노선마다 한 줄·두 줄을 오가면 칩 자리가 화면마다 달랐다 (10-2회차 B1)
    final stack = measured;
    final chipHeight = scaler.scale((text.labelMedium?.fontSize ?? 12) * 1.5) + 12;
    // 찾는 동안은 입력 칸 한 줄이라 기본 높이다
    final toolbarHeight = !measured
        ? null
        : [kToolbarHeight, titleSize.height + metaSize.height + 16, if (stack) 40 + chipHeight + 12].reduce((a, b) => a > b ? a : b);
    final chipFits = (stack ? besideStack(chipLabel) : besideRow(chipLabel)) >= minTitle;
    final dateChipWidget = SessionDateChip(label: chipLabel, shown: chipFits ? null : chipDay, onTap: () => _editDate(controller, raw));
    return PopScope(
      // 분기로 넘어왔으면 뒤로 가기는 직전 노선이다
      canPop: state.depth == 0,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await confirmLeave(context, ref)) await controller.jumpBack();
      },
      // 이 화면의 알림(고를 수 없는 역의 이유 등)은 이 화면에만 띄운다. 화면을 닫으면 함께 사라져 앞 화면에 남지 않는다 (13회차 실기기).
      // 저장 뒤의 승차권은 맨 위 오버레이이고 예정 안내는 앞 화면의 알림 자리라 화면을 닫아도 남는다
      child: ScaffoldMessenger(
      child: Scaffold(
        appBar: AppBar(
          // iOS는 기본이 가운데 정렬이라 큰 글자 두 줄 머리글이 가운데로 몰렸다. 늘 왼쪽이다 (13회차 실기기)
          centerTitle: false,
          // 찾는 동안은 입력 칸이 뒤로 단추에 붙지 않게 띄운다 (10-2회차 B6)
          titleSpacing: query != null ? 8 : 0,
          toolbarHeight: toolbarHeight,
          title: query != null
              ? TextField(
                  controller: _queryField,
                  autofocus: true,
                  autocorrect: false,
                  // enableSuggestions: false는 안드로이드에서 visiblePassword 입력이 되어 Gboard가 한국어·일본어를 끈다
                  // 글을 치면 지우기 단추가 생겨 칸이 높아진다. 위 정렬(기본)이면 글이 그만큼 위로 튀었다
                  textAlignVertical: TextAlignVertical.center,
                  decoration: InputDecoration(
                    hintText: t.findStop,
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 8),
                    // 적은 글을 한 번에 지운다. 찾기를 닫는 단추(Icons.close)와 다른 모양이다
                    suffixIcon: query.isEmpty
                        ? null
                        : IconButton(
                            tooltip: MaterialLocalizations.of(context).clearButtonTooltip,
                            icon: const Icon(Icons.cancel),
                            onPressed: () {
                              _queryField.clear();
                              setState(() => _query = '');
                            },
                          ),
                  ),
                  onChanged: (value) => setState(() => _query = value),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    MarqueeText(title, style: titleStyle, group: _marquee),
                    LayoutBuilder(builder: (context, box) {
                      final metaDrawn = DefaultTextStyle.of(context).style.merge(text.bodySmall);
                      final kmWidth = textWidth(context, metaKm, metaDrawn).ceilToDouble() + 1;
                      // 회사 이름 칸이 짧은 회사 이름(「JR East」) 하나도 못 담을 만큼 좁으면 전처럼 회사·km 줄을 통째로 흘린다.
                      // km만 붙박고 남은 몇 글자 칸에 회사 이름을 흘리면 「st · JR C」 같은 토막만 보였다
                      final minOperatorSlot = math.max(72.0, textWidth(context, 'JR East', metaDrawn).ceilToDouble());
                      final cramped = metaOperator == null ? kmWidth > box.maxWidth : box.maxWidth - kmWidth < minOperatorSlot;
                      // 기록 수정은 흘리지 않는다. 회사 이름은 앞부터 보이고 넘치면 끝을 「…」로 줄이며, km·진행률은 붙박는다.
                      // 흘리는 글을 멈춘 화면에서 보면 「본 · 14.2 / 20.6 km (68.9%」처럼 양쪽이 잘려 보였다 (v1.0.4 실기 점검)
                      if (widget.editing) {
                        Widget plain(String value) =>
                            Text(value, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis, style: text.bodySmall);
                        if (metaOperator == null) return Align(alignment: AlignmentDirectional.centerStart, child: plain(metaText));
                        if (cramped) {
                          return Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: NameValueText(name: metaOperator, value: metaKm, style: text.bodySmall),
                          );
                        }
                        return Row(
                          children: [
                            Flexible(child: plain(metaOperator)),
                            Text(metaKm, maxLines: 1, softWrap: false, style: text.bodySmall),
                          ],
                        );
                      }
                      if (cramped) return MarqueeText(metaText, style: text.bodySmall, group: _marquee);
                      // km는 잰 폭으로 자르지 않고 제 폭대로 둔다. 남는 폭에서 회사 이름만 흐른다.
                      // 잰 폭 칸(SizedBox)은 굵은 텍스트·글꼴 대체로 그린 글이 몇 px 넓으면 「km」를 잘랐다 (13회차 실기기)
                      return Row(
                        children: [
                          if (metaOperator != null) Flexible(child: MarqueeText(metaOperator, style: text.bodySmall, group: _marquee)),
                          Text(metaKm, maxLines: 1, softWrap: false, style: text.bodySmall),
                        ],
                      );
                    }),
                  ],
                ),
          actions: [
            // 찾는 동안은 날짜 칩을 감춘다. 입력 칸 자리를 넓힌다 (10-2회차 B6)
            // 제목(흐르는 글)이 날짜 칩에 붙지 않게 띄운다
            if (!stack && query == null) ...[const SizedBox(width: 8), dateChipWidget],
            if (stack)
              Padding(
                padding: const EdgeInsets.only(left: 8, right: 4),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      if (widget.editing)
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: context.t.editRide.changeLine,
                          // 저장 줄의 맞바꾸기(⇄)와 헷갈리지 않는 모양이다
                          icon: const Icon(Icons.alt_route),
                          onPressed: () => _changeLine(controller),
                        )
                      else
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: context.t.lineDetail.open,
                          icon: const Icon(Icons.info_outline),
                          onPressed: () => context.push('/line/$shownLine'),
                        ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: t.findStop,
                        icon: const Icon(Icons.search),
                        onPressed: _openSearch,
                      ),
                    ]),
                    const SizedBox(height: 4),
                    dateChipWidget,
                  ],
                ),
              )
            else ...[
              if (widget.editing)
                IconButton(
                  tooltip: context.t.editRide.changeLine,
                  icon: const Icon(Icons.alt_route),
                  onPressed: () => _changeLine(controller),
                )
              else
                IconButton(
                  tooltip: context.t.lineDetail.open,
                  icon: const Icon(Icons.info_outline),
                  onPressed: () => context.push('/line/$shownLine'),
                ),
              IconButton(
                tooltip: t.findStop,
                icon: Icon(query == null ? Icons.search : Icons.close),
                onPressed: query == null ? _openSearch : _closeSearch,
              ),
              const SizedBox(width: 4),
            ],
          ],
        ),
        body: SessionBody(
          chrome: [
            const _DisplayBar(),
            // 새 기록의 기본 탑승일이 막차 기준 전날이면 한 줄로 알린다. 기록 수정은 저장된 날짜라 알리지 않는다 (DESIGN §8.0)
            if (!widget.editing) LastTrainDayNote(dateInput: raw, padding: const EdgeInsets.fromLTRB(24, 8, 24, 0)),
            if (choices.length > 1)
              FilterPillRow(
                pills: [
                  for (final choice in choices)
                    FilterPill(
                      label: routeLabel(context, network, ref.watch(nameBookProvider).routes, choice),
                      selected: choice == chosen,
                      onTap: () => controller.selectRoute(choice),
                      badge: state.tempRoutes.contains(choice) ? t.tempTag : null,
                    ),
                ],
              ),
            // 기록 수정: 원래 도착역을 그날 고를 수 없었으면 한 줄로 알린다. 미리 고른 두 역 그대로일 때의 안내는 저장 줄 한 곳이다
            // (위아래에 「출발역부터 다시 선택」·「다른 역을 누르면 처음부터 다시 선택」이 함께 떴다, v1.0.4 실기 점검)
            if (widget.editing && state.editReselect)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                child: NoticeText(
                  context.t.editRide.reselectTo,
                  style: text.bodySmall?.copyWith(color: Theme.of(context).colorScheme.error),
                ),
              ),
            if (state.isTemporary)
              _TempNotice(state: state, onDay: (day) => _setDate(controller, day))
            else if (stuck)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
                child: NoticeText(t.nonePickable, style: text.bodySmall),
              ),
          ],
          // 긴 노선은 손잡이를 끌어 이동한다. 도쿄에서 오사카까지 약 9,000dp다 (DESIGN §8 역 찾기)
          list: searching && found.isEmpty
              // 맞는 역이 없으면 빈 목록 대신 그렇다고 적는다
              ? Align(
                  alignment: Alignment.topCenter,
                  child: Padding(padding: const EdgeInsets.all(24), child: Text(context.t.search.none, style: text.bodyMedium?.copyWith(color: tokens.textMuted))),
                )
              : FoldView(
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
        // 저장 줄은 몸통이 아니라 아래 막대 자리에 둔다. 몸통에 두면 안내(SnackBar)가 그 위를 덮어 「기록하기」가 가려졌다 (기기 순회 2026-11-26).
        // 아래 막대 자리면 안내는 그 위에 뜬다
        bottomNavigationBar: SessionSaveBar(
          state: state,
          returnBack: widget.returnBack,
          onCommit: widget.editing ? (ready) => Navigator.of(context).pop(ready) : null,
        ),
      ),
      ),
    );
  }
}

/// 날짜가 있는 화면의 머리 길이(m). 그날 탈 수 있는 역(영업·불확실)의 km 폭이다. 같은 노선 이어 그리기로 이은 노선까지 들어가
/// 아래 역 목록과 같은 값이다 (10-2회차 D2). 이관 띠 안의 역(이어받은 노선의 km)은 뺀다. km가 둘 이상 없으면 null
int? stitchedSpanMeters(RecordSessionState state) {
  double? lo, hi;
  for (final row in state.rows) {
    final km = row.kmCum;
    if (km == null || state.foreignKm.contains(row.seq)) continue;
    if (row.state != StopState.open && row.state != StopState.maybe) continue;
    lo = lo == null ? km : math.min(lo, km);
    hi = hi == null ? km : math.max(hi, km);
  }
  if (lo == null || hi == null || hi <= lo) return null;
  return ((hi - lo) * 1000).round();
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
    // 칸과 글을 한 항목으로 읽는다. 따로 두면 화면 읽기가 이름 없는 체크박스와 글을 따로 짚는다 (9회차 4차 점검 R4B-17)
    Widget check(String label, bool value, ValueChanged<bool>? change) => MergeSemantics(
      child: InkWell(
      onTap: change == null ? null : () => change(!value),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 끈 칸은 저장된 값과 상관없이 빈 칸으로 보인다. 다시 켜지면 저장된 값이 돌아온다
            Checkbox(
              value: change == null ? false : value,
              onChanged: change == null ? null : (next) => change(next ?? false),
              visualDensity: VisualDensity.compact,
            ),
            // 큰 글자·좁은 폭에서 한 줄을 넘으면 줄을 바꾼다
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
/// 아래 끝 이어짐 선과 붙지 않게 아래를 띄운다 (사용자 결정 2026-11-19, 목업 5판)
class _TempNotice extends StatelessWidget {
  const _TempNotice({required this.state, required this.onDay});

  final RecordSessionState state;
  final void Function(String day) onDay;

  @override
  Widget build(BuildContext context) {
    final t = context.t.session;
    final text = Theme.of(context).textTheme;
    final tokens = context.tokens;
    final day = state.day;
    String label(({String from, String to}) w) {
      final last = dayBefore(w.to);
      return last == w.from ? dateText(context.t, w.from) : '${dateText(context.t, w.from)}–${dateText(context.t, last)}';
    }

    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 10),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: NoticeText(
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

/// 분기로 넘어가기 직전의 목록 자리 (13회차 실기기).
final class _ListSpot {
  const _ListSpot({required this.lineId, required this.routeId, required this.offset, required this.open});

  final String? lineId;
  final String? routeId;
  final double offset;

  /// 그때 펼쳐 두었던 접힌 줄
  final Set<String> open;
}
