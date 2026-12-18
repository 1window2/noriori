import '../date/date_rules.dart';
import '../date/date_span.dart';
import '../date/period.dart';
import 'line_stitch.dart';
import 'network.dart';
import 'network_data.dart';
import 'selector.dart';

/// 열람 전용 역 (DESIGN §4.5). 기록할 수 없고 자리만 보여 준다.
final class ArchiveStop {
  const ArchiveStop({
    required this.id,
    required this.afterNode,
    required this.beforeNode,
    required this.closedYear,
    required this.km,
    this.seq,
    this.node,
  });

  final String id;
  final String? afterNode;
  final String? beforeNode;
  final String closedYear;
  final double? km;

  /// 같은 자리이거나 분명히 계승한 기존 노드(archive_stop.node_id, 5회차 2026-11-26). 없으면 null, 옛 팩에도 없다
  final String? node;

  /// 그 계통 진행 방향의 순번(archive_stop.seq, DESIGN §4.5). 같은 자리에 여럿이면 이 순서다. 옛 팩에는 없다.
  final int? seq;

  /// km만 옮긴 열람 전용 역 (같은 노선 이어 그리기에서 그날 영업거리로 옮길 때, DESIGN §8.3)
  ArchiveStop shifted(double by) =>
      ArchiveStop(id: id, afterNode: afterNode, beforeNode: beforeNode, closedYear: closedYear, km: km == null ? null : ((km! + by) * 10).roundToDouble() / 10, seq: seq, node: node);
}

/// 열람 전용 노선. 역에서 갈라지는 줄로만 보인다.
final class ArchiveBranch {
  const ArchiveBranch({required this.id, required this.atNode, required this.closedYear});

  final String id;
  final String atNode;
  final String closedYear;
}

/// 체크박스 값. 앱 설정과 하나다 (DESIGN §8).
final class DisplayOptions {
  const DisplayOptions({
    this.showClosed = true,
    this.showArchive = true,
    this.showBranches = true,
    this.carryover = true,
  });

  final bool showClosed;
  final bool showArchive;
  final bool showBranches;

  /// 사업자가 바뀌어도 탄 기록을 이어 간다 (DESIGN §2.8 E).
  final bool carryover;
}

/// 줄 하나에 그릴 연결.
final class DisplayLink {
  const DisplayLink({
    required this.link,
    required this.gone,
    this.before = const [],
    this.suspended = false,
  });

  final SelectorLink link;

  /// 3단계로 그린다. 지금은 없거나 그날 없던 노선이다.
  final bool gone;

  /// 연결이 끝난 날부터 상대 노선의 그 역 칸이 운휴 중이다(폐지가 아님). 「~연도」 대신 「운휴 중」으로 적는다
  /// (外房線 大原의 いすみ線 2024~, 米坂線·肥薩線. 10회차 G1 kanto_3-007)
  final bool suspended;

  /// 같은 자리를 이어받기 전 노선. 선 없이 이름만 위에 적는다.
  final List<SelectorLink> before;
}

enum TransferFlow { through, up, down, unknown }

/// 세로선 모양이 같은 환승 노선 묶음. 점 하나가 된다.
final class TransferGroup {
  const TransferGroup({required this.flow, required this.items, this.number});

  final TransferFlow flow;
  final List<DisplayLink> items;

  /// 묶음이 둘 이상일 때만 있다. 그 역에 있는 묶음을 종류 순서(지나감·위에서 끝남·아래에서 끝남·방향 모름)로 1부터 차례로 매긴다.
  /// 없는 종류의 번호를 건너뛰지 않는다 (DESIGN §2.9 환승 번호, 10-2회차 D5)
  final int? number;

  bool get gone => items.every((item) => item.gone);
}

/// 병주 구간 한 토막 (DESIGN §8.1). 이 계통의 [fromSeq]~[toSeq]를 상대 노선이 같은 선로 시설로 함께 달린다.
/// 상대가 바깥에서 들어오거나 나가면 그쪽 이웃 정차역과 방면 끝 역이 있다.
final class ParallelRun {
  const ParallelRun({
    required this.otherLineId,
    required this.fromSeq,
    required this.toSeq,
    this.otherRouteId,
    this.stopSeqs = const {},
    this.inNext,
    this.inTerminal,
    this.outNext,
    this.outTerminal,
    this.validFromLo,
    this.validToHi,
    this.same = false,
  });

  final String otherLineId;
  final String? otherRouteId;
  final int fromSeq;
  final int toSeq;

  /// 면허가 한 회사뿐이던 때의 같은 노선이다(神戸高速鉄道 東西線 1968~88을 阪急·阪神·山陽 쪽 노선으로 나눠 둔 것).
  /// 두 노선이 나란한 것이 아니므로 가는 선을 그리지 않고, 갈라지는 쪽만 줄기에서 나가는 분기로 그린다 (사용자 지적 2026-11-30)
  final bool same;

  /// 상대 노선도 서는 역의 순번. 가는 선 위에 작은 점을 찍는다.
  final Set<int> stopSeqs;
  final String? inNext;
  final String? inTerminal;
  final String? outNext;
  final String? outTerminal;
  final String? validFromLo;
  final String? validToHi;

  /// 병주 토막의 기간. 경계는 넓게 본다(가장 이른 시작, 가장 늦은 끝). 값이 빈 쪽은 처음부터·지금까지다.
  NetPeriod get period {
    final from = validFromLo ?? NetPeriod.minDate;
    final to = validToHi ?? DateSpan.maxDate;
    return NetPeriod.fromRow(fromLo: from, fromHi: from, toLo: to, toHi: to);
  }

  /// 순번만 바꾼 병주 (같은 노선 이어 그리기에서 새 seq로 옮길 때, DESIGN §8.3)
  ParallelRun withSeqs(int from, int to, Set<int> stops) => _copy(fromSeq: from, toSeq: to, stopSeqs: stops);

  /// 거꾸로 이은 계통의 병주. 들어오는 쪽과 나가는 쪽을 바꾼다
  ParallelRun turned() => _copy(inSide: (outNext, outTerminal), outSide: (inNext, inTerminal));

  /// 시작만 바꾼 병주 (날짜 모름 화면에서 이어진 토막의 첫 시작)
  ParallelRun startingAt(String? from) => _copy(from: (from,));

  ParallelRun _copy({
    int? fromSeq,
    int? toSeq,
    Set<int>? stopSeqs,
    (String?, String?)? inSide,
    (String?, String?)? outSide,
    (String?,)? from,
  }) {
    final (inNext, inTerminal) = inSide ?? (this.inNext, this.inTerminal);
    final (outNext, outTerminal) = outSide ?? (this.outNext, this.outTerminal);
    return ParallelRun(
      otherLineId: otherLineId,
      fromSeq: fromSeq ?? this.fromSeq,
      toSeq: toSeq ?? this.toSeq,
      otherRouteId: otherRouteId,
      stopSeqs: stopSeqs ?? this.stopSeqs,
      inNext: inNext,
      inTerminal: inTerminal,
      outNext: outNext,
      outTerminal: outTerminal,
      validFromLo: from == null ? validFromLo : from.$1,
      validToHi: validToHi,
      same: same,
    );
  }
}

/// 병주 선이 그 줄에서 하는 일.
enum LaneRole {
  /// 그대로 지나간다.
  pass,

  /// 지나가며 상대도 서는 역이다. 점을 찍는다.
  stop,

  /// 상대의 기점이다. 역 노드에서 나온다.
  startNode,

  /// 상대의 종점이다. 역 노드로 들어간다.
  endNode,
}

/// 줄 하나를 지나는 병주 선. 상대가 여럿이어도 선은 하나다 (사용자 결정 2026-11-20).
final class LaneMark {
  const LaneMark(this.role, {this.gone = false, this.up = true, this.down = true});

  final LaneRole role;
  final bool gone;

  /// 역 줄에서 원 위쪽·아래쪽 반을 잇는가. 상대의 상태(운휴·끝남)가 바뀌는 역에서는 한쪽만 잇는다
  final bool up;
  final bool down;
}

/// 병주 선이 역으로 꺾여 닫히는 끝. 상대 노선이 그 역에서 시작하거나([start]) 끝난다 (DESIGN §8.1).
final class LaneEnd {
  const LaneEnd(this.item, {required this.start, this.nexts = const [], this.goesOn = false, this.ownEnded = false, this.faded = false});

  /// 상대 노선과 그 역. 역 이름이 다르면 환승처럼 괄호로 적는다. 상대가 끝났거나 운휴면 gone이다
  final DisplayLink item;
  final bool start;

  /// 상대가 그 역에서 이어지는 다른 노선들(노선마다 하나). 그 화면의 날, 끝났거나 운휴인 상대는 그 전날의 것이다
  final List<SelectorLink> nexts;

  /// 상대 노선의 다른 계통으로 이어진다. 노선으로는 끝이 아니라 「종점」이라 적지 않는다
  final bool goesOn;

  /// 상대가 진짜 그 역에서 끝난다
  bool get terminus => nexts.isEmpty && !goesOn;

  /// 상대는 그 칸을 지금도 다니고 이 화면의 노선이 그 칸을 접어 병주가 끝났다. 끝난 해를 적지 않는다(폐지 괄호가 알린다)
  final bool ownEnded;

  /// 그 끝의 병주 선이 흐리다
  final bool faded;
}

/// 선택기의 한 줄 (DESIGN §8.1). 역과 분기가 각각 독립된 줄이다.
sealed class SelectorLine {
  const SelectorLine({this.lanes = const []});

  /// 이 줄을 지나는 병주 선 (DESIGN §8.1).
  final List<LaneMark> lanes;
}

/// 역 줄. [index]는 보이는 역 사이에서의 순번이고 줄기 칸의 번호다.
final class StopLine extends SelectorLine {
  const StopLine({
    required this.index,
    required this.row,
    required this.transfers,
    required this.branchUp,
    required this.branchDown,
    required this.small,
    this.branchUpGone = false,
    this.branchDownGone = false,
    this.quiet = false,
    this.returnsTo,
    this.endUp,
    this.endDown,
    this.laneEnds = const [],
    super.lanes,
  });

  /// 폐지 해를 적을지만 바꾼 줄 (접힌 선형 안 역은 늘 적는다)
  StopLine withQuiet(bool quiet) => _copy(quiet: quiet);

  /// 어깨 곡선의 폐선 여부만 바꾼 줄. 바깥에 붙은 접힌 선형이 살아 있으면 어깨도 현행색이다 (DESIGN §8.3)
  StopLine withBranchGone({bool? up, bool? down}) => _copy(branchUpGone: up, branchDownGone: down);

  StopLine _copy({bool? quiet, bool? branchUpGone, bool? branchDownGone}) => StopLine(
        index: index,
        row: row,
        transfers: transfers,
        branchUp: branchUp,
        branchDown: branchDown,
        small: small,
        branchUpGone: branchUpGone ?? this.branchUpGone,
        branchDownGone: branchDownGone ?? this.branchDownGone,
        quiet: quiet ?? this.quiet,
        returnsTo: returnsTo,
        endUp: endUp,
        endDown: endDown,
        laneEnds: laneEnds,
        lanes: lanes,
      );

  /// 이 역에서 꺾여 닫히는 병주 상대
  final List<LaneEnd> laneEnds;

  final int index;
  final SelectorRow row;
  final List<TransferGroup> transfers;
  final bool branchUp;
  final bool branchDown;

  /// 폐역을 꺼도 현행 분기 때문에 남은 작은 노드다.
  final bool small;

  /// 그 쪽 분기가 모두 폐선이다. 어깨 곡선을 흐리게 그린다.
  final bool branchUpGone;
  final bool branchDownGone;

  /// 폐지 구간 안에서 구분선과 같은 해에 폐역됐다. 연도를 또 적지 않는다.
  final bool quiet;

  /// 순환의 마지막 줄이다. 이 역으로 돌아온다.
  final String? returnsTo;

  /// 이 역에서 줄기가 다른 노선으로 이어진다(끝 이어짐). 값은 모두 폐선인가다.
  /// 줄기는 이 역 줄 안에서 실선으로 나가고 끝 이어짐 줄에서 옅어진다
  final bool? endUp;
  final bool? endDown;
}

/// 분기 줄. [gap]번째 역과 그다음 역 사이에 놓인다.
final class BranchLine extends SelectorLine {
  const BranchLine({
    required this.gap,
    required this.at,
    required this.item,
    required this.up,
    required this.stacked,
    this.stemGone = false,
    this.throughGone = false,
    this.archive,
    this.parallel = false,
    this.stemPast,
    this.endThrough,
    super.lanes,
  });

  /// 바깥에 접힌 선형이 붙어 줄기가 이 줄을 지나 그 머리까지 이어질 때의 줄 (DESIGN §8.3).
  /// [live]는 접힌 선형 안에 고를 수 있는 역이 있는가다. 살아 있으면 지나가는 줄기도 현행색이다
  BranchLine withFoldOutside({required bool live}) => BranchLine(
        gap: gap,
        at: at,
        item: item,
        up: up,
        stacked: parallel ? stacked : true,
        stemGone: parallel ? stemGone : stemGone && !live,
        throughGone: parallel ? throughGone : throughGone && !live,
        archive: archive,
        parallel: parallel,
        stemPast: parallel ? (stemPast ?? true) && !live : stemPast,
        endThrough: endThrough,
        lanes: lanes,
      );

  final int gap;
  final SelectorRow at;
  final DisplayLink item;
  final bool up;

  /// 같은 쪽 끝 너머에 끝 이어짐이 있어 이어짐 선이 이 줄을 곧게 지나간다. 분기만 오른쪽으로 꺾는다 (倶利伽羅). 값은 이어짐이 모두 폐선인가다
  final bool? endThrough;

  /// 같은 쪽의 줄이 더 바깥에 있어 줄기가 이어진다.
  final bool stacked;

  /// 역에서 이 줄까지 오는 줄기가 폐선만 지나는가. 바깥에 현행 분기가 있으면 현행색이다.
  final bool stemGone;

  /// 이 줄을 지나 바깥으로 이어지는 줄기가 폐선만 지나는가.
  final bool throughGone;

  /// 열람 전용 노선이면 그 항목이다.
  final ArchiveBranch? archive;

  /// 병주 상대가 이 줄에서 들어오거나 나간다. 곡선이 병주 선에서 나온다.
  final bool parallel;

  /// 병주 줄 바깥에 같은 쪽 분기가 더 있어 분기 줄기가 이 줄을 지나간다. 값은 그 분기들이 모두 폐선인가다.
  /// 없으면 역에서 나온 줄기가 병주 줄에서 끊겼다(山陽 神戸高速線 高速神戸, 사용자 지적 2026-11-30)
  final bool? stemPast;
}

/// 줄기 끝에서 이어지는 노선. 위쪽 끝이면 [up]이다.
final class EndLine extends SelectorLine {
  const EndLine({
    required this.gap,
    required this.at,
    required this.items,
    required this.up,
    this.parallel = false,
    this.trunkThrough = false,
    this.trunkGone = false,
    this.stackAt = 0,
    this.stackOf = 1,
    this.stackLive = false,
    super.lanes,
  });

  final int gap;
  final SelectorRow at;

  /// 같은 끝 묶음에 그날 있는 노선이 하나라도 있다. 묶음의 옅어지는 선은 그 색(현행색) 하나로 그린다.
  /// 줄마다 색을 바꾸면 현행·폐선이 섞인 묶음에서 선이 줄 경계에서 끊겨 보였다(網走 釧網本線·湧網線, 사용자 결정 2026-11-20)
  final bool stackLive;

  /// 같은 끝에 이어지는 노선이 여럿이면 한 묶음으로 촘촘히 쌓는다 (사용자 결정 2026-11-08, A안).
  /// [stackAt] 0이 역에 가장 가까운 줄이다. 선은 줄마다 이어져 맨 바깥 줄에서 다 옅어진다
  final int stackAt;
  final int stackOf;

  /// 한 노선의 방면들. 그 역을 지나가는 노선이면 둘이다.
  final List<DisplayLink> items;
  final bool up;

  /// 끝 너머에서 들고 나는 병주 상대다(B′). 이어짐 선이 병주 선에서 뻗는다.
  final bool parallel;

  /// 바깥에 다른 끝 이어짐 줄이 있어 줄기의 이어짐 선이 이 줄을 지나간다.
  final bool trunkThrough;

  /// 지나가는 줄기가 이어지는 노선이 모두 그날 없다
  final bool trunkGone;
}

/// 열람 전용 역 줄.
final class ArchiveLine extends SelectorLine {
  const ArchiveLine({required this.gap, required this.stop, super.lanes});

  final int gap;
  final ArchiveStop stop;
}

/// 괄호로 묶는 구간의 상태 (사용자 결정 2026-11-19 「칸마다 그 날짜의 상태 하나」).
/// 이관은 다른 노선으로 기록되는 구간, 나머지는 그날 탈 수 없는 구간이다
/// [season]: 계절 운행의 비시즌 구간(검은 점선 + 녹색 괄호, 2026-11-24). 안내 [NoticeLine.year]에 보통 운행 달(「4-11」)을 싣는다
enum NoticeKind { hand, closed, suspended, before, season }

/// 괄호 끝이 걸리는 줄. 역 줄이면 [seq], 열람 전용 역 줄이면 [archive]다
final class BracketAnchor {
  const BracketAnchor({this.seq, this.archive});

  final int? seq;
  final String? archive;

  bool matches(SelectorLine line) => switch (line) {
        StopLine(:final row) => seq != null && row.seq == seq,
        ArchiveLine(:final stop) => archive != null && stop.id == archive,
        _ => false,
      };
}

/// 괄호로 묶은 구간의 안내 (사용자 결정 2026-11-19, 폐지·이관 구분선을 대신함).
/// 상태가 같은 칸이 이어지는 만큼 [top]부터 [bottom]까지 괄호 하나로 묶고, 이 줄은 괄호 맨 위 역(그 역에 딸린 아래쪽 분기·끝 이어짐 줄 다음) 바로 아래에 놓인다.
/// 폐지일이 지난 칸은 이관보다 폐지가 앞선다. 날짜를 모르면 마지막 상태다
final class NoticeLine extends SelectorLine {
  const NoticeLine({
    required this.kind,
    required this.top,
    required this.bottom,
    this.lineId,
    this.on,
    this.year,
    this.at,
    this.anyDate = false,
    super.lanes,
  });

  final NoticeKind kind;

  /// 날짜 모름 화면의 안내다. 계절 운행은 「그날 운행하지 않음」을 붙이지 않는다
  final bool anyDate;
  final BracketAnchor top;
  final BracketAnchor bottom;

  /// 이관 구간이면 이어받은 노선과 넘어간 날, 「노선 보기」가 넘어갈 역
  final String? lineId;
  final String? on;
  final SelectorRow? at;

  /// 폐지 구간이면 폐지 해, 개업 전 구간이면 개업 해다. 모르면 '?'
  final String? year;

  NoticeLine withLanes(List<LaneMark> lanes) =>
      NoticeLine(kind: kind, top: top, bottom: bottom, lineId: lineId, on: on, year: year, at: at, anyDate: anyDate, lanes: lanes);
}

/// 그날 다니지 않던 같은 노선 선형 하나 (DESIGN §8.3). 붙는 역에 딸린 같은 쪽 분기 줄 바깥(아래로 붙으면 그 분기 줄들 다음, 위로 붙으면 그 앞)에 놓인다.
/// [lines]는 접힌 선형 안의 줄이다(일반 노선과 같은 줄, 줄 전체를 덮는 괄호는 뺐다). 역이 하나면 접지 않는다
final class FoldLine extends SelectorLine {
  const FoldLine({required this.fold, required this.at, required this.lines, super.lanes});

  /// 본선 줄 사이에 끼울 때 지나가는 병주 선을 넘겨받는다
  FoldLine withLanes(List<LaneMark> lanes) => FoldLine(fold: fold, at: at, lines: lines, lanes: lanes);

  final StitchFold fold;

  /// 붙는 본선 역 줄의 행.
  final SelectorRow at;
  final List<SelectorLine> lines;

  /// 접힌 선형 안에 그날 고를 수 있는 역이 있다. 머리 색과 그리로 가는 줄기 색이 이것을 따른다
  bool get live => fold.rows.rows.any((row) => row.selectable);
}

/// 본선 줄에 접힌 줄을 끼운다 (DESIGN §8.3). 아래로 붙으면 붙는 역의 같은 쪽 분기 줄(일반·병주·열람 전용) 다음,
/// 위로 붙으면 맨 위 분기 줄 앞이다. 역 아닌 곳의 분기(midway)·끝 이어짐·열람 전용 역·안내 줄보다는 안쪽이다.
/// 분기 줄 사이에 끼우면 분기가 자기 역과 떨어지고, 펼친 접힌 선형이 역과 분기 사이를 갈랐다 (越後線 関屋, 信越本線 上沼垂信号場, 13회차).
/// 그 분기 줄의 줄기는 머리까지 이어지고(stacked), 줄기·어깨 색은 접힌 선형이 살아 있는지도 따진다
List<SelectorLine> withFolds(List<SelectorLine> main, List<FoldLine> folds) {
  if (folds.isEmpty) return main;
  bool sibling(SelectorLine line, int seq, bool up) =>
      line is BranchLine && line.at.seq == seq && line.up == up && !line.item.link.midway;
  final lines = List.of(main);
  // 접힌 줄을 넣을 자리: 줄 번호 앞에 넣는다
  final at = <int, List<FoldLine>>{};
  for (var i = 0; i < lines.length; i++) {
    final stop = lines[i];
    if (stop is! StopLine) continue;
    final seq = stop.row.seq;
    final ups = [for (final f in folds) if (f.fold.up && f.fold.anchor == seq) f];
    final downs = [for (final f in folds) if (!f.fold.up && f.fold.anchor == seq) f];
    var out = stop;
    if (ups.isNotEmpty) {
      var first = i;
      while (first > 0 && sibling(lines[first - 1], seq, true)) {
        first--;
      }
      final live = ups.any((f) => f.live);
      for (var j = first; j < i; j++) {
        lines[j] = (lines[j] as BranchLine).withFoldOutside(live: live);
      }
      if (first < i && live) out = out.withBranchGone(up: false);
      (at[first] ??= []).addAll(ups);
    }
    if (downs.isNotEmpty) {
      // 역 아닌 곳의 분기는 건너뛰되 그 바깥의 같은 역 분기(열람 전용)까지 본다
      var last = i;
      for (var j = i + 1; j < lines.length; j++) {
        final line = lines[j];
        if (line is! BranchLine || line.at.seq != seq || line.up) break;
        if (sibling(line, seq, false)) last = j;
      }
      final live = downs.any((f) => f.live);
      for (var j = i + 1; j <= last; j++) {
        if (sibling(lines[j], seq, false)) lines[j] = (lines[j] as BranchLine).withFoldOutside(live: live);
      }
      if (last > i && live) out = out.withBranchGone(down: false);
      (at[last + 1] ??= []).addAll(downs);
    }
    lines[i] = out;
  }
  final out = <SelectorLine>[];
  void add(FoldLine fold) => out.add(fold.withLanes(out.isEmpty ? const [] : DisplayRules.lanesBelow(out.last)));
  for (var i = 0; i <= lines.length; i++) {
    at[i]?.forEach(add);
    if (i < lines.length) out.add(lines[i]);
  }
  return out;
}

/// 접힌 선형 안 줄을 만든다 (DESIGN §8.3). [lines]는 [StitchFold.frame](붙는 역·돌아오는 역을 더한 행)으로 만든 줄이다.
/// 붙는 역·돌아오는 역의 줄(역·분기·끝 이어짐)은 본선에 있으므로 빼고, 그 역에 걸친 괄호는 남긴다.
/// 선형 전체를 덮고 해도 접힌 줄 기간과 같은 괄호는 뺀다(문구의 기간이 대신한다). 해가 다르면(菊池線 ~2022 안의 ~1986) 남긴다
List<SelectorLine> foldInner(List<SelectorLine> lines, {String period = '', Set<int> edges = const {}}) {
  bool edge(SelectorLine l) => switch (l) {
        StopLine(:final row) => edges.contains(row.seq),
        BranchLine(:final at) => edges.contains(at.seq),
        EndLine(:final at) => edges.contains(at.seq),
        _ => false,
      };
  // 접힌 선형 안 역은 폐역 해를 늘 적는다. 같은 해 폐지 괄호가 없으니(문구의 기간이 대신) 줄마다 「~1973」이 남아야 한다 (목업과 같다)
  final kept = [
    for (final l in lines)
      if (!edge(l))
        if (l is StopLine && l.quiet)
          l.withQuiet(false)
        else
          l,
  ];
  final stops = [for (final l in kept) if (l is StopLine) l.row.seq];
  if (stops.isEmpty) return kept;
  // 역 하나뿐인 선형(「]」)은 접힌 칸이 없어 괄호를 그리지 않는다. 역 줄의 「1978~」·「~1968」이 대신한다
  if (stops.length == 1) return [for (final l in kept) if (l is! NoticeLine) l];
  final years = period.replaceAll('~', '');
  bool atTop(int? seq) => seq == stops.first || edges.contains(seq);
  bool atBottom(int? seq) => seq == stops.last || edges.contains(seq);
  return [
    for (final l in kept)
      if (!(l is NoticeLine && atTop(l.top.seq) && atBottom(l.bottom.seq) && (l.year ?? '') == years)) l,
  ];
}

/// `route_link`를 줄로 바꾼다 (ARCHITECTURE §3.3 `DisplayRules`, DESIGN §8.1).
final class DisplayRules {
  DisplayRules(this.network, {required this.today});

  final Network network;
  final String today;

  /// 노선마다 맡은 회사와 기간. JR 여섯 회사와 국철은 하나다.
  late final Map<String, List<(String, NetPeriod)>> _companies = () {
    final jr = {
      for (final row in network.data.operators)
        if (row.category == 'jr') row.id,
    };
    final byLine = <String, List<(String, NetPeriod)>>{};
    for (final attr in network.data.attrs) {
      (byLine[attr.lineId] ??= []).add((jr.contains(attr.operatorId) ? 'jr' : attr.operatorId, attr.period));
    }
    return byLine;
  }();

  /// 그날 그 노선을 맡은 회사들. 그날 맡은 회사가 없으면(폐선) 마지막 회사들이다.
  /// 한때 같은 회사였던 노선(神戸高速鉄道 시절의 阪急·阪神 神戸高速線, 近鉄 시절의 養老線)을 지금도 같은 회사로 보지 않는다 (2026-11-30)
  Set<String> _companiesOn(String? line, String? day) {
    final rows = _companies[line];
    if (rows == null) return const {};
    final at = day ?? today;
    final running = {
      for (final (company, period) in rows)
        if (stateOnDay(at, period).possible) company,
    };
    if (running.isNotEmpty) return running;
    var end = '';
    for (final (_, period) in rows) {
      final to = period.toHi;
      if (to.compareTo(end) > 0) end = to;
    }
    return {
      for (final (company, period) in rows)
        if (period.toHi == end) company,
    };
  }

  /// 회사를 견줄 날. 그 노선이 [day]에 없으면(폐선) 그 노선의 마지막 날이다.
  /// 폐선이 속했던 회사의 노선은 그 뒤 다른 회사가 됐어도 앞에 둔다 (花岡線–小坂線 同和鉱業, 平野線–上町線 南海)
  String _companyDay(String line, String day) {
    var end = '';
    for (final (_, period) in _companies[line] ?? const <(String, NetPeriod)>[]) {
      final to = period.toHi;
      if (to.compareTo(end) > 0) end = to;
    }
    return end.isEmpty || day.compareTo(end) < 0 ? day : dayBefore(end);
  }

  late final Map<String, Set<String>> _lineages = () {
    final byLine = <String, Set<String>>{};
    for (final attr in network.data.attrs) {
      (byLine[attr.lineId] ??= {}).add(attr.lineageId);
    }
    return byLine;
  }();

  /// [after]가 [before]를 이어받을 수 있는가. 같은 사슬(lineage)을 한 칸이라도 나눠야 승계다 (DESIGN §2.9 승계 사슬).
  /// 사슬을 모르는 노선(표시용 버스 등)은 막지 않는다
  bool _succeeds(String? before, String? after) {
    final a = _lineages[before], b = _lineages[after];
    return a == null || b == null || a.intersection(b).isNotEmpty;
  }

  /// 두 노선이 같은 사슬을 실제로 나누는가. 사슬을 모르면 거짓이다
  bool _sharesLineage(String? a, String? b) {
    final x = _lineages[a], y = _lineages[b];
    return x != null && y != null && x.intersection(y).isNotEmpty;
  }

  /// 그날([day], 없으면 오늘) 같은 회사인가. 회사 판정은 이름이 아니라 `operator_id`다 (DESIGN §8.1).
  bool sameCompany(String? a, String? b, {String? day}) =>
      _companiesOn(a, day).intersection(_companiesOn(b, day)).isNotEmpty;

  /// JR 노선인가. JR 노선 이름에는 회사 앞머리가 없다 (도카이도 본선·도카이도 신칸센).
  /// 화면의 노선 이름은 지금 이름이라 오늘 회사로 본다
  bool isJr(String? line) => _companiesOn(line, null).contains('jr');

  /// 그날 있던 연결이라도 상대 노선이 그 역에서 오늘 영업하지 않으면 폐선 색이다.
  /// 끝난 날은 이 노선과의 연결이 끝난 날이 아니라 상대 계통의 그 역 정차가 끝난 날이다.
  /// 이관으로 이 노선 쪽 연결만 끝난 경우(2020년의 金沢 北陸新幹線)를 흐리게 그리지 않는다 (실화면 검수 2026-11-08)
  /// 연결·병주가 「없어졌는가」를 가르는 날. 날짜를 고른 화면은 그 날(범위의 첫날), 아니면 오늘이다.
  /// 예전에는 늘 오늘이라, 1990년 名鉄岐阜市内線처럼 지금은 없는 노선을 그 시절로 보면 그날 영업한 연결도 흐리게 「~2005」로 나왔다 (2026-11-18)
  DateSpan? _view;

  /// 그리는 동안 그 화면의 노선
  String? _viewLine;

  /// 화면의 첫날과 마지막 날. 하루면 같다. 범위 날짜는 겹치면 있는 것이다(DESIGN §5.4): 「끝났는가」는 첫날, 「시작했는가」는 마지막 날로 본다
  String get _day => _view?.lo ?? today;
  String get _dayEnd => _view?.hi ?? today;

  /// 연결 기간이 화면의 날과 겹치는가
  bool _activeOn(SelectorLink link) => stateOfSpan(_day, _dayEnd, link.period).possible;

  /// 임시 운행만 있는 계통의 운행 토막. 그리는 동안만 둔다
  List<({String from, String to})> _tempWindows = const [];

  /// 임시 운행만 있는 계통의 연결은 운행일에만 있다. 운행일 연결은 운행일이 아닌 날에도 끝난 연결로 보지 않는다
  /// (역이 운행일이 아닌 날 흐린 같은 크기 원인 것과 짝. 北方貨物線 尼崎의 福知山線·JR東西線·東海道本線, 사용자 지적 2026-11-21)
  Set<String> _tempRoutes = const {};

  /// 병주 상대 계통의 연결. 그리는 동안만 둔다
  Map<String, List<SelectorLink>> _partnerLinks = const {};

  bool _tempLink(SelectorLink link) => _tempRoutes.contains(link.otherRouteId) || _tempWindows.any((w) =>
      (link.validFromLo ?? '0000').compareTo(w.to) < 0 && w.from.compareTo(link.validToHi ?? DateSpan.maxDate) < 0);

  bool _gone(SelectorLink link, {required bool onDate, required String node, SelectorRow? row}) {
    if (_tempLink(link)) return false;
    if (!onDate) return true;
    // 선로 연결(끝 이어짐·분기)은 두 노선이 함께 다닐 때만 있어 기간이 끝났으면 끝남이다(相生線 美幌 → 石北本線 ~1985).
    // 이 노선 쪽이 이관돼 끝난 행(金沢 北陸本線 2015 → IRいしかわ)만 상대 역이 남아 있는지로 본다. 환승은 상대 역이 남아 있는지가 색이다
    final ended = link.validToHi != null && link.validToHi!.compareTo(_day) <= 0;
    if (ended && link.kind != 'transfer' && row != null && row.handedTo == null) return true;
    final route = link.otherRouteId;
    final at = link.otherNode ?? node;
    if (route != null && network.routes.containsKey(route)) {
      String? end;
      var found = false;
      for (final stop in network.stops(route)) {
        if (stop.node != at) continue;
        found = true;
        // 정차가 끝났어도 서지 않고 고를 수 있는 동안(격하된 신호장·끝 노드, route_stop_select)은 그 자리가 남아 있다 (三岐朝明信号場 1989~)
        for (final to in [stop.period.toHi, for (final span in stop.selectSpans) if (span.style != 'none' && span.style != 'moved') span.period.toHi]) {
          if (to.compareTo(DateSpan.maxDate) >= 0) return false;
          if (end == null || to.compareTo(end) > 0) end = to;
        }
      }
      if (found) return end!.compareTo(_day) <= 0;
    }
    final end = link.validToHi;
    return end != null && end.compareTo(_day) <= 0;
  }

  /// (노선, 노드)마다 그 노선 칸의 운휴 (들어간 날, 끝난 날). 같은 날 들어간 칸은 가장 늦게 끝난 것을 쓴다
  late final Map<(String, String), Map<String, String>> _suspendedSince = () {
    final ends = <String, (String, String)>{for (final edge in network.data.edges) edge.id: (edge.from, edge.to)};
    final lines = <String, Set<String>>{};
    for (final attr in network.data.attrs) {
      (lines[attr.edgeId] ??= {}).add(attr.lineId);
    }
    final out = <(String, String), Map<String, String>>{};
    void put((String, String) key, String start, String end) =>
        (out[key] ??= {}).update(start, (old) => old.compareTo(end) < 0 ? end : old, ifAbsent: () => end);
    for (final life in network.data.lives) {
      if (!life.suspended) continue;
      final start = life.period.fromLo;
      final end = life.period.toLo;
      final pair = ends[life.edgeId];
      if (pair == null) continue;
      for (final line in lines[life.edgeId] ?? const <String>{}) {
        put((line, pair.$1), start, end);
        put((line, pair.$2), start, end);
      }
    }
    return out;
  }();

  /// 열람 전용 역 묶음이 없어진 해: 가장 늦은 폐역 해. 모르면 「?」(폐지 구간)
  static String _latestYear(List<ArchiveStop> stops) {
    final years = [
      for (final stop in stops)
        ?int.tryParse(stop.closedYear.length >= 4 ? stop.closedYear.substring(0, 4) : ''),
    ];
    return years.isEmpty ? '?' : '${years.reduce((a, b) => a > b ? a : b)}';
  }

  /// 0 km 칸이 잇는 두 노드(나뉜 역 쌍). 양쪽 방향 모두 든다
  late final Set<String> _zeroPairs = {
    for (final edge in network.data.edges)
      if (edge.meters == 0) ...['${edge.from}\u0000${edge.to}', '${edge.to}\u0000${edge.from}'],
  };

  /// 끝난 연결이 상대 노선 칸의 운휴로 끝났는가. 연결이 끝난 날 그 역에 닿는 상대 노선 칸이 운휴에 들어가 그 화면의 날에도 운휴다
  /// (神戸高速線 1995-05-15: 지진 운휴를 「~1995」로 적었다, 2026-11-30)
  bool _suspendedEnd(SelectorLink link, String node) {
    final end = link.validToHi;
    final line = link.otherLineId;
    if (end == null || line == null || end.compareTo(_day) > 0) return false;
    final until = _suspendedSince[(line, link.otherNode ?? node)]?[end];
    return until != null && until.compareTo(_day) > 0;
  }

  DisplayLink _display(SelectorLink link, bool gone, String node) =>
      DisplayLink(link: link, gone: gone, suspended: gone && _suspendedEnd(link, node));

  /// 앞 노선이 끝난 날 뒤 노선이 시작하면 이어받은 것이다. 앞 노선은 이름만 남긴다.
  /// 앞 노선 연결이 운휴로 기간만 나뉜 토막이면 앞 토막도 같은 이름으로 묶는다 (十和田観光電鉄線 三沢의 東北本線 1968 운휴, 감사 3회차 연결 기간 일반화)
  /// 같은 노선이 기간만 이어 나뉜 토막(다음 역·끝 역이 바뀌어 나뉨)은 이관이 아니라 한 줄이다 (近鉄志摩線 鳥羽의 参宮線: 池の浦シーサイド 1989~2020)
  /// 앞 노선은 같은 사슬이어야 한다. 끝 역이 같거나 둘 다 없다고 이어받은 것이 아니다
  /// (札幌市電 西4丁目線 ~1971 › 地下鉄南北線, 信越本線 ~2015 › 北陸新幹線 長野, 海峡線 › 北海道新幹線 津軽二股. 화면 전수 탐지 9회차 c3)
  List<DisplayLink> _chained(List<DisplayLink> items) {
    final out = <DisplayLink>[];
    final taken = <DisplayLink>{};
    // 사슬은 가장 늦게 끝나는 토막부터 잇는다. 앞 토막이 먼저 앞 노선을 가져가면 최신 토막에 앞 노선이 안 붙는다
    // (上田 しなの鉄道線: 1997–2019 토막이 信越本線을 가져가 날짜 모름 화면에서 信越本線이 사라짐, 10회차 G1 chubu_1-005)
    String endOf(DisplayLink item) => item.link.validToHi ?? DateSpan.maxDate;
    // 그날 있는 토막이 먼저다. 날짜를 고른 화면에서 가장 늦게 끝나는 토막이 그날 없던 것이면 그날 토막이 거기 묶여 흐리게 그려졌다
    // (名鉄岐阜市内線 1990 徹明町: 美濃町線 1988–1999 직통이 1999–2005 토막에 묶임, 2026-11-18). 오늘 화면은 지금 토막이 가장 늦게 끝나 순서가 같다
    final order = [...items]..sort((a, b) => a.gone != b.gone ? (a.gone ? 1 : -1) : endOf(b).compareTo(endOf(a)));
    final built = <DisplayLink, DisplayLink>{};
    for (final item in order) {
      if (taken.contains(item)) continue;
      // 두 번 이상 이관되면 옛 이름을 시간 순으로 쌓는다
      final earlier = <DisplayLink>[];
      final pieces = <DisplayLink>[];
      // 이미 대표로 뽑힌 토막은 다시 묶지 않는다. 그날 토막이 먼저 뽑힌 뒤 그날 없던 늦은 토막에 묶여 지워졌다 (名鉄岐阜市内線 1990 徹明町)
      bool fresh(DisplayLink other) =>
          !identical(other, item) &&
          !built.containsKey(other) &&
          !earlier.contains(other) &&
          !pieces.contains(other) &&
          !taken.contains(other) &&
          other.link.side == item.link.side &&
          other.link.flow == item.link.flow;
      var line = item.link.otherLineId;
      // 사슬의 머리: 이 연결의 시작에 잇닿는 앞 토막을 찾는다. 시작을 적지 않은 연결(화면 단계에서 만든 것)은 앞을 찾지 않는다.
      // 잇닿음과 앞섬은 기간으로 묻는다([follows]·[precedes]): 끝과 시작이 같은 범위(`1965-XX-XX`)인 두 토막도 이어진 것이다 (R4B-21)
      SelectorLink? start = item.link.validFromLo == null ? null : item.link;
      // 지금 노선의 가장 이른 토막. 앞 노선은 이 토막과 끝 역이 같아야 한다(최신 토막의 끝 역이 나중에 바뀌었어도: 樽見鉄道 1989~ 樽見, 1984~ 神海).
      // 같은 노선 앞 토막은 운휴 등으로 사이가 비어도 이어 본다(上田 しなの鉄道線 2019–2021 운휴 → 信越本線 ~1997. 10회차 G1 chubu_1-005·chubu_3-012)
      var head = item;
      while (start != null) {
        final from = start.period;
        final contig = [
          for (final other in items)
            if (fresh(other) && follows(other.link.period, from).possible) other,
        ];
        final earlierSame = [
          for (final other in items)
            if (fresh(other) && other.link.otherLineId == line && precedes(other.link.period, from).possible) other,
        ];
        if (earlierSame.isNotEmpty) {
          final latest = earlierSame.map((other) => other.link.validToHi!).reduce(later);
          final sameLine = [for (final other in earlierSame) if (other.link.validToHi == latest) other];
          pieces.addAll(sameLine);
          head = sameLine.first;
          start = sameLine.first.link.validFromLo == null ? null : sameLine.first.link;
          continue;
        }
        final found = [
          for (final other in contig)
            if (other.link.terminal == head.link.terminal && _succeeds(other.link.otherLineId, line)) other,
        ];
        if (found.isEmpty) break;
        earlier.insertAll(0, found);
        head = found.first;
        start = found.first.link.validFromLo == null ? null : found.first.link;
        line = found.first.link.otherLineId;
        final more = [
          for (final other in items)
            if (fresh(other) &&
                other.link.terminal == item.link.terminal &&
                other.link.otherLineId == line &&
                start != null &&
                precedes(other.link.period, start.period).possible)
              other,
        ];
        for (final piece in more) {
          pieces.add(piece);
          final lo = piece.link.validFromLo;
          if (lo == null) {
            start = null;
          } else if (start != null && lo.compareTo(start.validFromLo!) < 0) {
            start = piece.link;
          }
        }
      }
      taken
        ..addAll(earlier)
        ..addAll(pieces);
      built[item] = earlier.isEmpty
          ? item
          : DisplayLink(
              link: item.link,
              gone: item.gone,
              suspended: item.suspended,
              before: [for (final row in earlier) row.link],
            );
    }
    for (final item in items) {
      if (built[item] case final done?) out.add(done);
    }
    final merged = {for (final item in taken) item.link};
    return [
      for (final item in out)
        if (!merged.contains(item.link)) item,
    ];
  }

  /// 날짜를 모르면 그날 없던 노선을 가를 수 없어 오늘 기준으로 체크박스를 따른다.
  /// [skip]은 `순번\u0000상대 노선`이다. 병주 구간 안의 역에서 그 상대의 행은 병주 선이 대신한다.
  /// 기록 하한(1950-01-01) 전에 끝난 연결은 열람 전용과 같아 「옛 역·노선도 표시」를 켰을 때만 흐리게 보인다 (감사 3회차 hokkaido_1-007)
  List<DisplayLink> _links(
    SelectorRow row,
    String kind,
    DisplayOptions options, {
    bool undated = false,
    Set<String> skip = const {},
  }) {
    final archive = options.showClosed && options.showArchive;
    bool early(SelectorLink link) => link.validToHi != null && endsBeforeFloor(link.validToHi!, floor: network.floorDate);
    return _chained([
      for (final link in row.links)
        if (link.kind == kind &&
            (archive || !early(link)) &&
            (options.showClosed || !undated || !_gone(link, onDate: true, node: row.node, row: row)) &&
            !skip.contains('${row.seq}\u0000${link.otherLineId}') &&
            (link.otherLineId == _viewLine || !network.duplicateAt(link.otherLineId, link.otherNode ?? row.node, _day, _dayEnd)))
          _display(link, early(link) || _gone(link, onDate: true, node: row.node, row: row), row.node),
      // 임시 운행 계통의 운행일 연결은 폐역·폐선 표시를 꺼도 보인다(끝난 연결이 아니다)
      for (final link in row.goneLinks)
        if ((options.showClosed || _tempLink(link)) &&
            link.kind == kind &&
            (archive || !early(link)) &&
            !skip.contains('${row.seq}\u0000${link.otherLineId}'))
            _display(link, _gone(link, onDate: false, node: row.node), row.node),
    ].where((item) => _oneOnDay(row, item.link, skip)).toList());
  }

  /// 같은 노선(또는 같은 사슬을 이어받은 노선)과의 연결은 그 화면의 날(_day: 고른 날짜, 날짜 모름이면 오늘)에 맞는 것 하나만 보인다.
  /// 직통·환승이 시기에 따라 바뀌었거나(佐世保 松浦鉄道), 이관으로 노선·회사 이름이 바뀐 경우(国鉄 松浦線 → 松浦鉄道西九州線)에도
  /// 그 날 있던 연결만 그린다. 그 날 둘 다 있으면(직통 열차가 일부만 다님) 직통·분기를 보인다.
  /// 그 날 있는 것이 없으면 그 날까지 가장 늦게 끝난 것 하나(폐선은 마지막 상태)이고, 그 날 뒤에 생긴 연결은 보이지 않는다.
  /// 기간별 기록은 DB에 그대로 있고 날짜 칩으로 그 시절을 본다 (사용자 결정 2026-11-19)
  bool _oneOnDay(SelectorRow row, SelectorLink link, Set<String> skip) {
    const kinds = {'continue', 'transfer', 'branch'};
    if (!kinds.contains(link.kind)) return true;
    // 다른 노선은 같은 사슬을 나누고 두 연결의 기간이 겹치지 않을 때만(앞 노선이 끝나고 뒤 노선이 이어받음) 같은 노선으로 본다.
    // 일부 구간만 넘어가 두 노선이 함께 있는 경우(越後線·信越本線)는 서로 다른 노선이다
    // 겹침은 기간으로 묻는다([overlap]). 경계가 범위라 겹칠 수도 있는 두 연결은 그 경계가 잇닿은 것이면(끝과 시작이 같은 범위) 겹친 것이 아니다 (R4B-21)
    bool together(SelectorLink a, SelectorLink b) => switch (overlap(a.period, b.period)) {
          Sure.yes => true,
          Sure.maybe => !follows(a.period, b.period).possible && !follows(b.period, a.period).possible,
          Sure.no => false,
        };
    bool related(SelectorLink other) =>
        other.otherLineId == link.otherLineId || (_sharesLineage(other.otherLineId, link.otherLineId) && !together(other, link));
    final group = [for (final other in [...row.links, ...row.goneLinks]) if (kinds.contains(other.kind) && related(other)) other];
    // 그날 있는 연결은 연결 기간이 그날을 덮는 것이다. 「끝남」 색(상대 역이 아직 있나, _gone)과 따로 본다.
    // 섞으면 상대 계통을 적은 옛 연결(肥薩線 八代 → 鹿児島本線 ~2004)이 상대 역이 남아 있다는 이유로 그날 연결이 되어 그날 환승을 가렸다
    bool live(SelectorLink other) =>
        _tempLink(other) || (row.links.contains(other) && _activeOn(other) && !_gone(other, onDate: true, node: row.node, row: row));
    final present = [for (final other in group) if (live(other)) other];
    if (present.isNotEmpty) {
      if (!present.contains(link)) return false;
      // 그 날 직통(끝 이어짐)이 있으면 같은 노선 환승은 숨긴다(더 넓은 쪽 하나). 화면에 줄로 그려지지 않는 연결
      // (병주 선이 대신하는 행 skip, 선로만 갈라지는 분기 branch)은 환승을 가리지 않는다 (尾西線 名鉄一宮, 越後線 吉田의 弥彦線)
      return link.kind != 'transfer' || !present.any((other) => other.kind == 'continue' && !skip.contains('${row.seq}\u0000${other.otherLineId}'));
    }
    // 그 날 뒤에 생긴 연결은 보이지 않는다
    bool future(SelectorLink other) => other.validFromLo != null && other.validFromLo!.compareTo(_dayEnd) > 0;
    if (future(link)) return false;
    // 그 날까지 가장 늦게 끝난 상태 하나(종류와 상관없이). 같은 날 끝난 위·아래 두 방면은 함께 남는다.
    // 종류별로 따로 고르면 屋代의 長野電鉄屋代線처럼 옛 분기(~1982)와 마지막 환승(~2012)이 함께 남았다
    final ended = [
      for (final other in group)
        if (!future(other) && other.validToHi != null && other.validToHi != DateSpan.maxDate && other.validToHi!.compareTo(_day) <= 0)
          other.validToHi!,
    ];
    // 끝난 날을 모르는 연결뿐이면 그대로 둔다
    if (ended.isEmpty) return link.validToHi == null || link.validToHi == DateSpan.maxDate || link.validToHi!.compareTo(_day) > 0;
    final last = ended.reduce(later);
    if (link.validToHi != last) return false;
    // 같은 날 끝난 것 가운데, 이 연결의 끝을 범위로만 알고(끝 하한 < 끝 상한) 다른 종류의 연결이 그 범위 안에서 시작해 끝까지 갔으면
    // 이 연결은 그 앞 상태다(끝난 날이 범위라 같은 날 끝난 것으로 보일 뿐). 마지막 상태는 뒤에 시작한 연결 하나다(5회차 2026-11-26).
    // 花岡線 大館 小坂線: 끝 이어짐 ~[1963-10-02..1985-04-01] 뒤 환승 [1963-10-02..1985-04-01]~1985-04-01,
    // 小坂線 大館: 끝 이어짐 ~[1963-10-02..1985-04-01] 뒤 환승 1973-11-01(松峯 개업)~1985-04-01, 定山渓鉄道 東札幌 분기 ~[1969-10-01..1969-11-01] 뒤 환승
    bool chained(SelectorLink other) {
      final endLo = link.validToLo;
      final start = other.validFromLo;
      return !identical(other, link) &&
          other.kind != link.kind &&
          other.validToHi == last &&
          endLo != null &&
          start != null &&
          endLo.compareTo(last) < 0 &&
          endLo.compareTo(start) <= 0 &&
          start.compareTo(last) < 0 &&
          (link.validFromLo ?? '0000').compareTo(start) < 0;
    }
    return !group.any(chained);
  }


  /// 같은 상대 노선의 같은 쪽 줄이 기간만 이어서 나뉘었으면 하나만 그린다. 그날 있는 것, 둘 다 같으면 늦게 끝난 것을 남긴다
  /// (青山線·浅草線 泉岳寺: 연결 종류나 끝 역이 바뀌어 행이 기간별로 나뉜 것. 감사 3회차 kanto_1-002).
  /// 기간이 겹치는 줄(같은 노선의 두 방면)은 둘 다 남는다.
  /// 분기와 끝 이어짐은 함께 넘긴다. 종류가 바뀐 토막(그 역이 끝이던 때의 이어짐과 뒤의 분기)이 한 쪽에 두 줄로 그려지지 않게
  /// [sideOf]는 그 줄이 실제로 그려지는 쪽이다 (青い森鉄道 八戸의 八戸線 2002–2010 이어짐 + 2010~ 분기, 화면 전수 탐지 9회차 b2·b3)
  List<DisplayLink> _onePerLine(List<DisplayLink> items, {String? Function(DisplayLink item)? sideOf}) {
    final side = sideOf ?? (DisplayLink item) => item.link.side;
    String startOf(DisplayLink item) => item.link.validFromLo ?? '0000-01-01';
    String endOf(DisplayLink item) => item.link.validToHi ?? DateSpan.maxDate;
    bool apart(DisplayLink a, DisplayLink b) => endOf(a).compareTo(startOf(b)) <= 0 || endOf(b).compareTo(startOf(a)) <= 0;
    // 기간이 엇갈려 겹치는 다른 계통(한쪽이 먼저 시작해 먼저 끝남)은 같은 방면이 옮겨 간 것이다. 그날 둘 다 있지 않으면 한 줄
    // (西武新宿線 東村山의 西武園線: 村山貯水池 1948–1951, 西武園 1950~. 10회차 G1 kanto_3-005). 두 방면(기간이 같음)은 둘 다 남는다
    bool staggered(DisplayLink a, DisplayLink b) =>
        a.link.otherRouteId != b.link.otherRouteId || a.link.nextStop != b.link.nextStop
            ? (startOf(a).compareTo(startOf(b)) < 0) == (endOf(a).compareTo(endOf(b)) < 0) &&
                startOf(a) != startOf(b) &&
                endOf(a) != endOf(b) &&
                (a.gone || b.gone)
            : false;
    bool better(DisplayLink a, DisplayLink than) =>
        (than.gone && !a.gone) || (than.gone == a.gone && endOf(a).compareTo(endOf(than)) > 0);
    final dropped = <DisplayLink>{};
    for (final a in items) {
      for (final b in items) {
        if (identical(a, b) ||
            a.link.otherLineId != b.link.otherLineId ||
            side(a) != side(b) ||
            a.link.midway != b.link.midway ||
            !(apart(a, b) || staggered(a, b))) {
          continue;
        }
        if (better(b, a)) dropped.add(a);
      }
    }
    return [
      for (final item in items)
        if (!dropped.contains(item)) item,
    ];
  }

  /// 같은 회사 → 현행 → 폐선. JR 각사는 하나로 본다 (DESIGN §8.1).
  List<DisplayLink> _ordered(List<DisplayLink> items, String lineId) {
    final day = _companyDay(lineId, _day);
    int rank(DisplayLink item) {
      // 둘 다 있던 마지막 날의 회사로 견준다
      final other = item.link.otherLineId;
      final end = other == null ? day : _companyDay(other, _day);
      return (sameCompany(other, lineId, day: end.compareTo(day) < 0 ? end : day) ? 0 : 2) + (item.gone ? 1 : 0);
    }

    return [...items]..sort((a, b) => rank(a).compareTo(rank(b)));
  }

  List<TransferGroup> transfers(
    SelectorRow row,
    String lineId,
    DisplayOptions options, {
    bool undated = false,
    Set<String> skip = const {},
    bool Function(DisplayLink item)? drop,
  }) {
    // 한 노선은 한 번만 적는다. 옛 자리·나눈 노드로 같은 노선이 두 역에 걸리면(新豊橋/新豊橋（旧）) 지금 것을 남긴다 (디자인 감사 S02)
    final all = [
      ..._links(row, 'transfer', options, undated: undated, skip: skip),
      // 분기선을 끄면 곡선 대신 그 노선을 캡슐로 보여 준다 (DESIGN §8.1)
      if (!options.showBranches) ..._links(row, 'branch', options, undated: undated, skip: skip),
    ];
    // 직통(끝 이어짐)으로 잇는 노선이 이 역을 지나 반대쪽으로도 이어지면 그 반대 방향은 갈아타서 간다 (사용자 결정 2026-11-23).
    // 다만 그 노선이 이 역의 이어짐 줄로 그려지면 이름이 이미 보이므로 캡슐을 따로 만들지 않는다(아래 drawn, 10-2회차 C7)
    final tracks = [..._links(row, 'continue', options, undated: undated, skip: skip), ..._links(row, 'branch', options, undated: undated, skip: skip)];
    // 승객이 내리고 탈 수 없는 끝 노드(분기점·신호장, 이 계통이 서지 않는 역, 승객 미취급 역)에서는 갈아탈 수 없어 반대 방향 환승을 만들지 않는다
    // (秋田市電 新大工町線 分岐点（表鉄砲町）의 秋田市内線, 5회차 2026-11-26)
    final boardable = !(row.passing || row.noBoarding || row.staffOnly);
    final continues = boardable ? _links(row, 'continue', options, undated: undated, skip: skip) : const <DisplayLink>[];
    // 이 역에 끝 이어짐 줄로 이미 그려지는 노선은 반대 방향 환승 캡슐을 만들지 않는다. 캡슐은 방향 없이 노선 이름만 적어
    // 바로 아래 이어짐 줄과 같은 이름이 두 번 나왔다 (吉備線 総社의 伯備線, 津山線 津山의 姫新線, 東金線 大網의 外房線,
    // 唐津線 久保田의 長崎本線. 10-2회차 C7). 이어짐 줄이 이관 띠에 가려 그려지지 않을 때만([drop]) 반대 방향을 환승으로 남긴다
    // (山田線 宮古의 三陸鉄道 久慈 방면). 두 노선이 모두 지나는 X자 교차의 환승·분기는 데이터의 환승 행이라 그대로다 (DESIGN §2.9)
    final drawn = {for (final item in continues) if (drop == null || !drop(item)) item.link.otherLineId};
    for (final item in continues) {
      final link = item.link;
      final route = link.otherRouteId;
      if (route == null || network.routes[route]?.closed == true) continue;
      if (drawn.contains(link.otherLineId)) continue;
      if (all.any((x) => x.link.otherLineId == link.otherLineId)) continue;
      final stops = network.stops(route);
      final at = stops.indexWhere((st) => st.node == (link.otherNode ?? row.node));
      final next = stops.indexWhere((st) => st.node == link.nextStop);
      if (at <= 0 || at >= stops.length - 1 || next < 0 || next == at) continue;
      final side = next > at ? stops.sublist(0, at).reversed.toList() : stops.sublist(at + 1);
      // 반대 방향이 그때도 다녀야 한다: 끝나지 않은 이어짐은 보는 날, 끝난 이어짐은 그 이어짐이 있던 때로 본다.
      // 폐지된 역·구간이 다음 역으로 나오지 않게 한다 (高松 高徳線의 高松（旧）, 水道町 幹線의 白川公園前)
      bool runs(NetPeriod? p) {
        final lo = item.gone ? link.validFromLo ?? NetPeriod.minDate : _day;
        final hi = item.gone ? link.validToHi ?? DateSpan.maxDate : _dayEnd;
        return p == null || stateOfSpan(lo, hi, p).possible;
      }

      NetStop? opposite;
      var from = stops[at].node;
      for (final st in side) {
        final edges = network.edgesBetween(route, from, st.node);
        if (edges.isNotEmpty && !edges.any((e) => network.livesOf(e).any((l) => runs(l.period)))) break;
        from = st.node;
        if (st.isStop && runs(st.period)) {
          opposite = st;
          break;
        }
      }
      final turn = opposite;
      if (turn == null) continue;
      // 같은 때 그 반대 방향도 선로 줄(끝 이어짐·분기)로 이어지면 갈아탈 필요가 없다 (都電 三宅坂 半蔵門線 양방향). 끝난 옛 연결은 보지 않는다(山田線 宮古 2019 전 분기)
      bool sameTime(SelectorLink l) => overlap(l.period, link.period).possible;
      if ([...row.links, for (final d in tracks) d.link]
          .any((l) => (l.kind == 'continue' || l.kind == 'branch') && l.otherLineId == link.otherLineId && l.nextStop == turn.node && sameTime(l))) {
        continue;
      }
      all.add(DisplayLink(
        link: SelectorLink(
          seq: link.seq,
          kind: 'transfer',
          otherLineId: link.otherLineId,
          otherRouteId: route,
          validFromLo: link.validFromLo,
          validToHi: link.validToHi,
          flow: 'through',
          otherNode: link.otherNode,
          nextStop: turn.node,
        ),
        gone: item.gone,
        suspended: item.suspended,
      ));
    }
    // 이관 구간 경계 역에서 이어받은 노선은 구분선이 이미 알려 주어 캡슐로 다시 적지 않는다 (실화면 검수 2026-11-09, 長野의 北しなの線)
    if (drop != null) all.removeWhere(drop);
    // 지금 선로로 이어진(분기·끝 이어짐) 노선과의 옛 환승은 「끝남」으로 적지 않는다. 지금도 갈아탈 수 있다 (姫路 山陽本線, 감사 3회차 kinki_1-07)
    final joined = {
      for (final link in row.links)
        if ((link.kind == 'branch' || link.kind == 'continue') && _activeOn(link) && !_gone(link, onDate: true, node: row.node, row: row)) link.otherLineId,
    };
    all.removeWhere((item) => item.gone && item.link.kind == 'transfer' && joined.contains(item.link.otherLineId));
    // 둘 다 그날 있거나 둘 다 끝났으면 늦게 끝난 것을 남긴다. 폐선 화면에서 모두 끝났어도 노선이 끝날 때의 연결이 남는다
    // (枝光線 枝光駅前: 鹿児島本線 1966–1985 본선, 1966년에 끝난 옛 선로 계통이 아니라. 감사 2회차 K33)
    String endOf(DisplayLink item) => item.link.validToHi ?? DateSpan.maxDate;
    final byLine = <String?, DisplayLink>{};
    for (final item in all) {
      final had = byLine[item.link.otherLineId];
      if (had == null ||
          (had.gone && !item.gone) ||
          (had.gone == item.gone && endOf(item).compareTo(endOf(had)) > 0)) {
        byLine[item.link.otherLineId] = item;
      }
    }
    final unique = [
      for (final item in all)
        if (identical(byLine[item.link.otherLineId], item)) item,
    ];
    final items = _ordered(unique, lineId);
    TransferFlow flowOf(DisplayLink item) => switch (item.link.flow) {
          'through' => TransferFlow.through,
          'up' => TransferFlow.up,
          'down' => TransferFlow.down,
          _ => TransferFlow.unknown,
        };
    final kinds = [
      for (final flow in TransferFlow.values)
        if (items.any((item) => flowOf(item) == flow)) flow,
    ];
    // 번호는 그 역에 있는 묶음의 차례다(지나감 → 위에서 와서 끝남 → 아래에서 와서 끝남 → 방향 모름). 종류에 고정한 번호는
    // 없는 종류를 건너뛰어 「① ③」「② ③」처럼 비었고, 방향 모름이 ④를 따로 차지했다 (10-2회차 D5)
    return [
      for (final (at, flow) in kinds.indexed)
        TransferGroup(
          flow: flow,
          items: [for (final item in items) if (flowOf(item) == flow) item],
          number: kinds.length > 1 ? at + 1 : null,
        ),
    ];
  }

  bool _isGoneStop(SelectorRow row) => switch (row.state) {
        StopState.closed ||
        StopState.beforeOpen ||
        StopState.lineClosed ||
        StopState.noEdge =>
          true,
        _ => false,
      };

  /// 체크박스를 끄면 그날 없던 역을 숨긴다. 현행 분기를 가진 폐역은 작은 노드로 남는다 (DESIGN §8.1).
  /// 1950년 전에 정차가 끝난 역은 열람 전용과 같아 「옛 역·노선도 표시」를 끄면 숨는다.
  List<SelectorRow> visible(List<SelectorRow> rows, DisplayOptions options) {
    bool branch(SelectorRow row) => row.links.any((link) => link.kind == 'branch');
    final archive = options.showClosed && options.showArchive;
    return [
      for (final row in rows)
        if ((options.showClosed || !_isGoneStop(row) || branch(row)) && (archive || !row.beforeFloor || branch(row))) row,
    ];
  }

  /// [openGaps]는 역 사이가 그날 영업했는지다. 보이는 줄 기준으로 넘긴다.
  /// [partnerLinks]는 병주 상대 노선의 계통마다의 연결이다(병주 끝 이름표의 이어짐).
  List<SelectorLine> lines({
    required String lineId,
    required List<SelectorRow> rows,
    required List<bool> openGaps,
    required DisplayOptions options,
    bool closedRoute = false,
    List<ArchiveStop> archiveStops = const [],
    List<ArchiveBranch> archiveBranches = const [],
    List<bool>? sectionGaps,
    List<SectionEnd>? sectionEnds,
    bool undated = false,
    List<ParallelRun> parallels = const [],
    DateSpan? date,
    String? shownLineId,
    List<({String from, String to})> tempWindows = const [],
    Set<String> tempRoutes = const {},
    Map<String, List<SelectorLink>> partnerLinks = const {},
  }) {
    // 그리는 동안만 그 화면의 날을 기준으로 삼는다. 끝나면 오늘로 되돌려 다른 호출(환승 캡슐 등)에 남지 않게 한다
    _view = date;
    _viewLine = lineId;
    _tempWindows = tempWindows;
    _tempRoutes = tempRoutes;
    _partnerLinks = partnerLinks;
    try {
      return _linesOn(
        lineId: lineId,
        rows: rows,
        openGaps: openGaps,
        options: options,
        closedRoute: closedRoute,
        archiveStops: archiveStops,
        archiveBranches: archiveBranches,
        sectionGaps: sectionGaps,
        sectionEnds: sectionEnds,
        undated: undated,
        parallels: parallels,
        date: date,
        shownLineId: shownLineId,
      );
    } finally {
      _view = null;
      _viewLine = null;
      _tempWindows = const [];
      _tempRoutes = const {};
      _partnerLinks = const {};
    }
  }

  List<SelectorLine> _linesOn({
    required String lineId,
    required List<SelectorRow> rows,
    required List<bool> openGaps,
    required DisplayOptions options,
    required bool closedRoute,
    required List<ArchiveStop> archiveStops,
    required List<ArchiveBranch> archiveBranches,
    required List<bool>? sectionGaps,
    required List<SectionEnd>? sectionEnds,
    required bool undated,
    required List<ParallelRun> parallels,
    required DateSpan? date,
    required String? shownLineId,
  }) {
    final archive = options.showClosed && options.showArchive;
    final places = _place(rows, archive ? archiveStops : const []);
    final out = <SelectorLine>[];
    // 끝 이어짐의 기준은 마지막 현행 역이다. 뒤에 폐지 구간이 있어도 유지한다 (DESIGN §8.1)
    // 이관된 역은 이어받은 노선이 서는 지금 역이다. 이관 구간 앞 역에서 갈라지는 노선은 끝 이어짐이 아니라 분기다 (DESIGN §8.0.1 B안)
    // 날짜를 고른 화면은 그날 영업한 역이 기준이다. 오늘 기준이면 지금은 없는 노선(名鉄岐阜市内線 1990, 끝 역 徹明町)에서
    // 끝 역을 못 찾아 끝 이어짐(직통 美濃町線)이 분기로 그려졌다 (2026-11-18, 사례가 아니라 규칙으로)
    bool aliveOn(SelectorRow row) => date == null
        ? row.current
        : const [StopState.open, StopState.maybe, StopState.suspended].contains(row.state);
    final current = [
      for (final (index, row) in rows.indexed)
        if (aliveOn(row)) index,
    ];
    final first = current.isEmpty ? 0 : current.first;
    final last = current.isEmpty ? rows.length - 1 : current.last;
    final raw = sectionGaps ?? openGaps;
    // 0 km 칸으로만 이어진 두 역 줄(나뉜 역의 나뉘기 전 노드와 나뉜 뒤 노드, 京阪 三条 → 京津三条) 사이는 구간이 아니다. 그 칸이
    // 나뉜 날 끝나는 것을 구간 폐지로 읽으면 「~1987 폐지」 단계가 생기고 1990년 화면에 구분선이 남는다 (11회차 시뮬레이터 시험).
    // 이웃 칸의 상태와 폐지 해를 따른다. km만 같은 옛 자리(新潟（旧）, 옛 선로가 있다)는 구간이다
    bool sameSpot(SelectorRow a, SelectorRow b) => _zeroPairs.contains('${a.node}\u0000${b.node}');
    bool beside(int index) =>
        index + 1 < rows.length && sameSpot(rows[index], rows[index + 1]);
    int? home(int index) {
      for (var at = index - 1; at >= 0; at--) {
        if (!beside(at)) return at;
      }
      for (var at = index + 1; at < raw.length; at++) {
        if (!beside(at)) return at;
      }
      return null;
    }
    final gaps = [
      for (final (index, open) in raw.indexed)
        if (!beside(index)) open else if (home(index) case final at?) raw[at] else true,
    ];
    // 끝 역 너머 폐지 구간이 노드 한 역뿐이고 그 너머에 열람 전용 역도 없으면 그 역 줄에도 폐지 해를 보인다
    // (사용자 결정 2026-11-18, 京王線 東八王子)
    final aliveIdx = [for (final (i, r) in rows.indexed) if (aliveOn(r)) i];
    final loneBottom = aliveIdx.isNotEmpty &&
        aliveIdx.last == rows.length - 2 &&
        aliveIdx.last < gaps.length &&
        !gaps[aliveIdx.last] &&
        (places[rows.length - 1] ?? const <ArchiveStop>[]).isEmpty;
    final loneTop = aliveIdx.isNotEmpty &&
        aliveIdx.first == 1 &&
        gaps.isNotEmpty &&
        !gaps.first &&
        (places[-1] ?? const <ArchiveStop>[]).isEmpty &&
        (places[0] ?? const <ArchiveStop>[]).isEmpty;
    // 0 km 칸은 폐지 연도도 이웃 칸을 따른다
    final yearOf = _closedYears(rows, gaps, sectionEnds);
    for (var index = 0; index < gaps.length; index++) {
      final from = beside(index) ? home(index) : null;
      if (from == null) continue;
      final year = yearOf[from];
      if (year == null) {
        yearOf.remove(index);
      } else {
        yearOf[index] = year;
      }
    }
    bool suspendedAt(int gap) => sectionEnds != null && gap >= 0 && gap < sectionEnds.length && sectionEnds[gap].suspended;
    String? seasonAt(int gap) => sectionEnds != null && gap >= 0 && gap < sectionEnds.length ? sectionEnds[gap].season : null;
    // 행의 폐지 해를 지우는 것은 옆 괄호가 그 해를 적을 때뿐이다. 계절 운행 괄호는 해를 적지 않으니 그 옆 역은 제 표시(비시즌 등)를 그대로 단다
    // (끝난 계절 노선의 운행 시절 비시즌, 関電トンネルトロリーバス 2010-01-15, 5회차 시뮬레이터 시험 2026-11-24)
    String? shownYear(int gap) => seasonAt(gap) != null ? null : yearOf[gap];
    String? opensAt(int gap) {
      final at = gap >= 0 && beside(gap) ? home(gap) : gap;
      return sectionEnds != null && at != null && at >= 0 && at < sectionEnds.length ? sectionEnds[at].opens : null;
    }
    // 병주 토막 (DESIGN §8.1). 아직 시작하지 않은 토막은 빼고, 날짜를 모르면 끝난 토막도 흐리게 그린다.
    // 그날 이미 끝난 토막도 폐선 표시를 켜면 흐린 병주 선이다(北5条線 札幌駅前–西五丁目 1932–1971, 감사 2회차 K09).
    // 그 칸 역에서 상대와의 연결이 토막보다 늦게 끝나면 그 연결이 대신한다(西野田線 1932년 병주 끝, 1964년까지 환승).
    final runs = <_Run>[];
    final sames = <_Run>[];
    for (final run in _oneRunPerSpan(parallels, date)) {
      final from = rows.indexWhere((row) => row.seq == run.fromSeq);
      final to = rows.indexWhere((row) => row.seq == run.toSeq);
      if (from < 0 || to <= from) continue;
      final end = run.validToHi;
      var gone = end != null && end.compareTo(_day) <= 0;
      if (date != null && (run.validFromLo ?? '0000').compareTo(date.hi) > 0) continue;
      if (date != null && end != null && end.compareTo(date.lo) <= 0) {
        if (!options.showClosed) continue;
        gone = true;
      }
      // 병주 상대가 여럿이어도 겹치는 칸은 선 하나로 그린다. 들고 나는 곳에서 각자 갈라진다(분기 여럿이 줄기 하나를 함께 쓰는 것과 같다).
      // 칸마다 자리를 나누면 京成本線 空港第2ビル–成田空港처럼 같은 칸을 달리는 상대(成田線·成田空港線)가 나란한 선 두 개로 보였다 (사용자 결정 2026-11-20)
      if (run.same) {
        if (!gone) sames.add(_Run(run, from, to, gone: false));
        continue;
      }
      runs.add(_Run(run, from, to, gone: gone));
    }
    // 같은 상대의 지금 토막과 겹치는 칸은 끝난 토막을 그리지 않는다. 들고 나는 줄이 두 번 나온다. 겹치지 않는 칸은 남긴다
    // (阪急神戸高速線의 阪神: 高速神戸–新開地는 지금, 新開地–西代는 ~2010). 상대가 운휴인 칸도 나눠 흐리게 그린다 (사용자 검토 2026-11-30)
    final whole = [...runs];
    runs
      ..clear()
      ..addAll([
        for (final run in whole)
          for (final piece in _pieces(run, rows, whole, date))
            if (date == null || !piece.over || !_takenOver(piece, rows)) piece,
      ]);
    final skip = {
      for (final run in [...runs, ...sames])
        for (var at = run.from; at <= run.to; at++) '${rows[at].seq}\u0000${run.run.otherLineId}',
    };
    final open = <_Run>[];
    // 들고 나는 줄과 역 사이의 선은 바깥 칸의 상태를 따른다
    var here = -1, beforeStop = true;
    List<LaneMark> pass([_Run? except]) => [
          for (final run in open)
            if (!identical(run, except))
              LaneMark(
                LaneRole.pass,
                gone: beforeStop && run.from == here && !run.joinStart
                    ? run.edgeGone(up: true)
                    : !beforeStop && run.to == here && !run.joinEnd
                        ? run.edgeGone(up: false)
                        : run.gone,
              ),
        ];
    for (final (index, row) in rows.indexed) {
      here = index;
      beforeStop = true;
      final isFirst = index == first;
      final isLast = index == last;
      // 이관 구간 경계에서 띠 안쪽으로 이어받은 노선으로 가는 줄은 띠가 그린다(구분선 글과 겹친다). 띠 반대쪽으로 가는 그 노선 연결은 남긴다
      // (山田線 宮古: 宮古~釜石 三陸鉄道 띠, 久慈 방면 三陸鉄道는 그대로. 2026-11-23 일반 규칙)
      final successors = <String, Set<String>>{};
      final own = bandOf(row, undated: undated, date: date)?.$1;
      for (final step in [-1, 1]) {
        final at = index + step;
        if (at < 0 || at >= rows.length) continue;
        final to = bandOf(rows[at], undated: undated, date: date)?.$1;
        if (to == null || to == own) continue;
        final nodes = successors.putIfAbsent(to, () => <String>{});
        for (var k = at; k >= 0 && k < rows.length && bandOf(rows[k], undated: undated, date: date)?.$1 == to; k += step) {
          nodes.add(rows[k].node);
        }
      }
      bool keep(DisplayLink item) {
        final inside = successors[item.link.otherLineId];
        if (inside == null) return true;
        final next = item.link.nextStop;
        return next != null && !inside.contains(next);
      }
      // 직통이 맨 끝 역에서 이어지면 그 역이 폐역·옛 자리여도 거기서 끝 이어짐이다 (DESIGN §8.1 시기별 끝 역, 信越本線 新潟（旧）)
      final topEnd = isFirst || index == 0;
      final bottomEnd = isLast || index == rows.length - 1;
      // 끝 역의 이어짐은 끝 쪽으로, 나머지는 분기처럼 side로 그린다 (side가 없으면 아래)
      String drawnSide(DisplayLink item) => item.link.kind == 'continue' && topEnd != bottomEnd
          ? (topEnd ? 'up' : 'down')
          : (item.link.side == 'up' ? 'up' : 'down');
      // 환승이던 같은 노선이 이어서 선로 연결이 되면(연결 종류만 바뀐 토막) 그 환승 토막의 이관 앞 노선을 선로 줄에 잇는다.
      // 환승 토막은 지금 선로 연결이 있어 환승 캡슐에서 빠지므로 앞 노선이 화면에서 사라졌다 (会津鬼怒川線 会津高原尾瀬口: 会津線 ~1987 › 会津鉄道会津線, 10회차 G1 S11)
      final transferChains = [for (final item in _links(row, 'transfer', options, undated: undated, skip: skip)) if (item.before.isNotEmpty) item];
      DisplayLink inherit(DisplayLink item) {
        if (item.before.isNotEmpty) return item;
        for (final t in transferChains) {
          if (t.link.otherLineId == item.link.otherLineId && follows(t.link.period, item.link.period).possible) {
            return DisplayLink(link: item.link, gone: item.gone, suspended: item.suspended, before: t.before);
          }
        }
        return item;
      }
      final joined = _onePerLine([
        if (options.showBranches) ..._links(row, 'branch', options, undated: undated, skip: skip).where(keep).map(inherit),
        ..._links(row, 'continue', options, undated: undated, skip: skip).where(keep).map(inherit),
      ], sideOf: drawnSide);
      final branches = [for (final item in joined) if (item.link.kind == 'branch') item];
      final continues = [for (final item in joined) if (item.link.kind == 'continue') item];
      final starting = [for (final run in runs) if (run.from == index) run];
      final ending = [for (final run in runs) if (run.to == index) run];
      // 끝 너머에서 들고 나는 상대는 끝 이어짐 줄로(B′), 중간이면 분기 줄로, 상대의 기점·종점이면 역 노드에서
      final beyondUp = [for (final run in starting) if (!run.joinStart && isFirst && run.run.inNext != null) run];
      final midIn = [for (final run in starting) if (!run.joinStart && !isFirst && run.run.inNext != null) run];
      final fromNode = [for (final run in starting) if (!run.joinStart && run.run.inNext == null) run];
      final beyondDown = [for (final run in ending) if (!run.joinEnd && isLast && run.run.outNext != null) run];
      final midOut = [for (final run in ending) if (!run.joinEnd && !isLast && run.run.outNext != null) run];
      final toNode = [for (final run in ending) if (!run.joinEnd && run.run.outNext == null) run];
      final joinIn = [for (final run in starting) if (run.joinStart) run];
      final joinOut = [for (final run in ending) if (run.joinEnd) run];
      final inner = [
        ...branches,
        if (!topEnd && !bottomEnd) ...continues,
        // 같은 면허의 갈래는 줄기에서 나가는 분기다. 이 노선 자신의 갈래와 같은 쪽이면(山陽 쪽 高速神戸–元町) 한 번만 그린다
        ..._sameBranches(sames, index, row, lineId),
      ];
      final ups = inner.where((item) => item.link.side == 'up' && !item.link.midway).toList();
      final downs = inner.where((item) => item.link.side != 'up' && !item.link.midway).toList();
      final midway = inner.where((item) => item.link.midway).toList();
      final old = [
        if (options.showBranches && archive)
          for (final branch in archiveBranches)
            if (branch.atNode == row.node) branch,
      ];
      bool? endsGone(Iterable<EndLine> ends) =>
          ends.isEmpty ? null : ends.every((end) => end.items.every((item) => item.gone));
      final upEnds = topEnd ? _ends(continues, gap: index - 1, at: row, up: true).toList() : const <EndLine>[];
      final downEnds = bottomEnd ? _ends(continues, gap: index, at: row, up: false).toList() : const <EndLine>[];
      // 첫 역 앞의 열람 전용 역은 맨 위에 둔다(첫 역 위 끝 이어짐보다 바깥)
      if (index == 0) {
        for (final stop in places[-1] ?? const <ArchiveStop>[]) {
          out.add(ArchiveLine(gap: -1, stop: stop, lanes: pass()));
        }
      }
      out.addAll(upEnds);
      if (isFirst) {
        final ends = upEnds;
        for (final run in beyondUp) {
          out.add(EndLine(
            gap: index - 1,
            at: row,
            items: [_laneLink(run, row, up: true)],
            up: true,
            parallel: true,
            trunkThrough: ends.isNotEmpty,
            trunkGone: endsGone(ends) ?? false,
            lanes: pass(),
          ));
          open.add(run);
        }
      }
      for (final (at, item) in ups.indexed) {
        out.add(
          BranchLine(
            gap: index - 1,
            at: row,
            item: item,
            up: true,
            stacked: at > 0,
            stemGone: ups.take(at + 1).every((other) => other.gone),
            throughGone: ups.take(at).every((other) => other.gone),
            endThrough: endsGone(upEnds),
            lanes: pass(),
          ),
        );
      }
      // 위로 들어오는 상대가 여럿이면 위 줄부터 적고, 아래 줄은 위 줄로 가는 병주 선이 그대로 지나간다(stacked)
      for (final (at, run) in midIn.indexed) {
        out.add(BranchLine(
          gap: index - 1,
          at: row,
          item: _laneLink(run, row, up: true),
          up: true,
          stacked: at > 0,
          stemGone: midIn.take(at + 1).every((other) => other.gone),
          throughGone: midIn.take(at).every((other) => other.gone),
          parallel: true,
          stemPast: ups.isEmpty ? null : ups.every((other) => other.gone),
          lanes: pass(),
        ));
        open.add(run);
      }
      // 역 줄의 위 반은 들어오는 쪽, 아래 반은 나가는 쪽 상태다
      bool? edge(_Run run, {required bool up}) {
        final edgeHere = up ? run.from == index && !run.joinStart && run.run.inNext != null : run.to == index && !run.joinEnd && run.run.outNext != null;
        return edgeHere && run.edgeGone(up: up) != run.gone ? run.edgeGone(up: up) : null;
      }

      LaneRole role(_Run run) => run.run.stopSeqs.contains(row.seq) ? LaneRole.stop : LaneRole.pass;
      final marks = [
        for (final run in open) ...[
          if (edge(run, up: true) case final gone?) LaneMark(role(run), gone: gone, down: false),
          if (edge(run, up: false) case final gone?) LaneMark(role(run), gone: gone, up: false),
          LaneMark(
            toNode.contains(run)
                ? LaneRole.endNode
                : role(run),
            gone: run.gone,
            up: edge(run, up: true) == null,
            down: !joinOut.contains(run) && edge(run, up: false) == null,
          ),
        ],
        for (final run in joinIn)
          LaneMark(role(run), gone: run.gone, up: false),
        for (final run in fromNode) LaneMark(LaneRole.startNode, gone: run.gone),
      ];
      open
        ..removeWhere(toNode.contains)
        ..removeWhere(joinOut.contains)
        ..addAll(joinIn)
        ..addAll(fromNode.where((run) => !toNode.contains(run)));
      beforeStop = false;
      out.add(
        StopLine(
          endUp: endsGone(upEnds),
          endDown: endsGone(downEnds),
          lanes: marks,
          laneEnds: _laneEnds(fromNode, toNode, row),
          index: index,
          row: row,
          transfers: transfers(row, lineId, options, undated: undated, skip: skip, drop: (item) => !keep(item)),
          branchUp: ups.isNotEmpty,
          branchDown: downs.isNotEmpty || old.isNotEmpty,
          small: !options.showClosed && _isGoneStop(row),
          branchUpGone: ups.isNotEmpty && ups.every((item) => item.gone),
          branchDownGone: (downs.isNotEmpty || old.isNotEmpty) && downs.every((item) => item.gone),
          // 개업 전 역의 「1951~」는 구분선 해와 같아도 지우지 않는다(지우면 개업 전인지 알 수 없다, 11회차 시뮬레이터 시험 秋田駅前)
          quiet: !(loneTop && index == 0) &&
              !(loneBottom && index == rows.length - 1) &&
              row.closeYear != null &&
              row.state != StopState.beforeOpen &&
              (row.closeYear == shownYear(index - 1) || row.closeYear == shownYear(index)),
          returnsTo: closedRoute && rows.take(index).any((earlier) => earlier.node == row.node)
              ? row.node
              : null,
        ),
      );
      // 나가는 병주 상대는 역 바로 아래(가장 안쪽) 줄이다
      for (final (at, run) in midOut.indexed) {
        out.add(BranchLine(
          gap: index,
          at: row,
          item: _laneLink(run, row, up: false),
          up: false,
          stacked: at < midOut.length - 1,
          stemGone: midOut.skip(at).every((other) => other.gone),
          throughGone: midOut.skip(at + 1).every((other) => other.gone),
          parallel: true,
          stemPast: downs.isEmpty && old.isEmpty ? null : downs.every((other) => other.gone),
          lanes: pass(run),
        ));
        open.remove(run);
      }
      for (final (at, item) in downs.indexed) {
        out.add(
          BranchLine(
            gap: index,
            at: row,
            item: item,
            up: false,
            stacked: at < downs.length - 1 || old.isNotEmpty,
            stemGone: downs.skip(at).every((other) => other.gone),
            throughGone: downs.skip(at + 1).every((other) => other.gone),
            endThrough: endsGone(downEnds),
            lanes: pass(),
          ),
        );
      }
      // 역이 아닌 곳의 분기는 그 역 다음 칸의 선로에서 바로 갈라진다
      for (final item in midway) {
        out.add(
          BranchLine(
            gap: index,
            at: row,
            item: item,
            up: false,
            stacked: false,
            stemGone: item.gone,
            throughGone: item.gone,
            endThrough: isLast ? endsGone(downEnds) : null,
            lanes: pass(),
          ),
        );
      }
      for (final (at, branch) in old.indexed) {
        out.add(_archiveBranch(row, index, branch,
            stacked: at < old.length - 1, endThrough: endsGone(downEnds), lanes: pass()));
      }
      if (isLast) {
        final ends = downEnds;
        for (final run in beyondDown) {
          out.add(EndLine(
            gap: index,
            at: row,
            items: [_laneLink(run, row, up: false)],
            up: false,
            parallel: true,
            trunkThrough: ends.isNotEmpty,
            trunkGone: endsGone(ends) ?? false,
            lanes: pass(run),
          ));
          open.remove(run);
        }
      }
      out.addAll(downEnds);
      for (final stop in places[index] ?? const <ArchiveStop>[]) {
        out.add(ArchiveLine(gap: index, stop: stop, lanes: pass()));
      }
    }
    return _bracketize(
      attachEnds(out),
      rows: rows,
      gaps: gaps,
      yearOf: yearOf,
      suspendedAt: suspendedAt,
      seasonAt: seasonAt,
      opensAt: opensAt,
      undated: undated,
      date: date,
      shownLineId: shownLineId,
    );
  }

  /// 폐지·운휴·개업 전·이관 구간을 괄호와 안내 줄로 묶는다 (사용자 결정 2026-11-19, 가로 구분선을 대신함).
  ///
  /// 역 사이 칸마다 그날의 상태를 하나만 정한다. 탈 수 없는 칸(폐지·운휴·개업 전)이 먼저고, 아니면 그 칸이 드는 이관 구간이다.
  /// 이관 구간은 칸 위쪽 역의 이관 구간, 없으면 아래쪽 역의 이관 구간이다(구간 첫 역 앞 칸은 아래쪽 역이, 구간이 끝나는 역 앞 칸은 위쪽 역이 정한다).
  /// 상태와 그 값(폐지 해·이어받은 노선)이 같은 칸이 이어지는 만큼 괄호 하나다. 열람 전용 역 묶음(2역 이상)이 끝 너머에 있으면 그 묶음도 폐지 괄호다.
  /// 화면이 이미 그날의 노선([shownLineId], 같은 사슬의 뒤 노선)으로 바뀌었으면 그 노선으로의 이관은 괄호가 아니다.
  /// 제목이 「三陸鉄道リアス線」인데 같은 노선으로 「이 구간은 그 노선으로 기록돼요」 괄호가 또 그려졌다 (실화면 2026-11-19 北条線, 전 노선 44계통)
  List<SelectorLine> _bracketize(
    List<SelectorLine> lines, {
    required List<SelectorRow> rows,
    required List<bool> gaps,
    required Map<int, String> yearOf,
    required bool Function(int gap) suspendedAt,
    required String? Function(int gap) seasonAt,
    required String? Function(int gap) opensAt,
    required bool undated,
    required DateSpan? date,
    required String? shownLineId,
  }) {
    final body = [...lines];
    (String, String)? band(SelectorRow row) => switch (bandOf(row, undated: undated, date: date)) {
          (final to, _) when to == shownLineId => null,
          final hand => hand,
        };
    final spans = <_Span>[];
    for (var gap = 0; gap + 1 < rows.length; gap++) {
      NoticeKind? kind;
      String key = '';
      String? year, lineId, on;
      SelectorRow? at;
      if (undated && gap < gaps.length && gaps[gap] && seasonAt(gap) != null) {
        // 날짜 모름 화면의 계절 운행 구간: 닫힌 구간이 아니어도 계절 운행 괄호와 운행 달 안내를 단다(줄기는 실선 그대로, 사용자 결정 2026-11-25)
        kind = NoticeKind.season;
        year = seasonAt(gap);
        key = year!;
      } else if (gap < gaps.length && !gaps[gap]) {
        if (seasonAt(gap) case final months?) {
          // 계절 운행의 비시즌: 폐지·운휴가 아니다. 보통 운행 달을 안내에 싣는다
          kind = NoticeKind.season;
          year = months;
          key = months;
        } else if (suspendedAt(gap)) {
          // 안내 제목에 운휴 시작 해를 붙인다(역 줄의 「운휴 2023~」과 짝). 시작 해가 다르면 다른 괄호다
          kind = NoticeKind.suspended;
          year = rows[gap].suspendedSince ?? rows[gap + 1].suspendedSince;
          key = year ?? '';
        } else if (opensAt(gap) case final opens?) {
          kind = NoticeKind.before;
          year = opens;
          key = opens;
        } else {
          kind = NoticeKind.closed;
          year = yearOf[gap] ?? '?';
          key = year;
        }
      } else if (band(rows[gap]) ?? band(rows[gap + 1]) case (final to, final day)) {
        kind = NoticeKind.hand;
        lineId = to;
        on = day;
        key = '$to\u0000$day';
        at = band(rows[gap]) != null ? rows[gap] : rows[gap + 1];
      }
      if (kind == null) continue;
      final last = spans.isEmpty ? null : spans.last;
      if (last != null && last.toRow == gap && last.kind == kind && last.key == key) {
        last.toRow = gap + 1;
      } else {
        spans.add(_Span(kind, key, gap, gap + 1, year: year, lineId: lineId, on: on, at: at));
      }
    }
    final notices = <(int, NoticeLine)>[];
    int indexOfRow(SelectorRow row) => body.indexWhere((line) => line is StopLine && line.row.seq == row.seq);
    // 괄호 맨 위 줄에 딸린 아래쪽 분기·끝 이어짐 다음이 안내 자리다
    int after(int index) {
      final top = body[index];
      final seq = top is StopLine ? top.row.seq : null;
      var at = index + 1;
      while (at < body.length && seq != null) {
        final line = body[at];
        final mine = switch (line) {
          BranchLine(:final at, :final up) => !up && at.seq == seq,
          EndLine(:final at, :final up) => !up && at.seq == seq,
          _ => false,
        };
        if (!mine) break;
        at++;
      }
      return at;
    }
    // 괄호 맨 아래 줄에 딸린 위쪽 분기·끝 이어짐 앞이 안내 자리다(노선 위쪽 끝 괄호)
    int before(int index) {
      final bottom = body[index];
      final seq = bottom is StopLine ? bottom.row.seq : null;
      var at = index;
      while (at > 0 && seq != null) {
        final line = body[at - 1];
        final mine = switch (line) {
          BranchLine(:final at, :final up) => up && at.seq == seq,
          EndLine(:final at, :final up) => up && at.seq == seq,
          _ => false,
        };
        if (!mine) break;
        at--;
      }
      return at;
    }
    for (final span in spans) {
      // 끝 너머 폐역이 한 역뿐이어도 괄호로 묶는다. 「한 역에는 폐지 구간 점선을 그리지 않는다」(2026-11-18)는 긴 가로 점선 때문이었고,
      // 괄호는 그 문제가 없다 (사용자 확인 2026-11-19 목업: 北条線 北条町–北条町（旧）, 信越本線 新潟（旧）–白山)
      final topIndex = indexOfRow(rows[span.fromRow]);
      if (topIndex < 0 || indexOfRow(rows[span.toRow]) < 0) continue;
      // 안내는 그날 탈 수 있는 구간과 괄호 구간의 경계에 둔다(사용자 결정 2026-11-19 「괄호 맨 위 역 바로 아래」의 뜻). 괄호가 노선 위쪽 끝에 닿은
      // 개업 전·폐지 구간이면 맨 위 역은 그날 없는 역이라, 경계는 괄호 맨 아래 역 바로 위다(京急本線 1952: 「1968년 개업」이 아직 없는 泉岳寺 바로 아래에
      // 오던 것 → 品川 바로 위, 10-2회차 F2)
      // 괄호 아래 구간이 그날 열려 있을 때만이다(노선 전체가 폐지·개업 전이면 경계가 없어 맨 위 역 아래 그대로)
      final atTop = span.fromRow == 0 &&
          (span.kind == NoticeKind.before || span.kind == NoticeKind.closed) &&
          span.toRow < gaps.length &&
          gaps[span.toRow];
      notices.add((
        atTop ? before(indexOfRow(rows[span.toRow])) : after(topIndex),
        NoticeLine(
          kind: span.kind,
          top: BracketAnchor(seq: rows[span.fromRow].seq),
          bottom: BracketAnchor(seq: rows[span.toRow].seq),
          lineId: span.lineId,
          on: span.on,
          at: span.at,
          year: span.year,
          anyDate: undated,
        ),
      ));
    }
    // 끝 너머 열람 전용 역 묶음(2역 이상)은 그 묶음과 끝 역을 폐지 괄호로 묶는다 (한 역뿐이면 묶지 않는다, 사용자 결정 2026-11-18)
    final firstStop = body.indexWhere((line) => line is StopLine);
    final lastStop = body.lastIndexWhere((line) => line is StopLine);
    if (firstStop > 0) {
      final head = [for (final line in body.sublist(0, firstStop)) if (line is ArchiveLine) line];
      if (head.length > 1) {
        final top = head.first;
        notices.add((
          body.indexOf(top) + 1,
          NoticeLine(
            kind: NoticeKind.closed,
            top: BracketAnchor(archive: top.stop.id),
            bottom: BracketAnchor(seq: (body[firstStop] as StopLine).row.seq),
            year: _latestYear([for (final line in head) line.stop]),
          ),
        ));
      }
    }
    if (lastStop >= 0 && lastStop + 1 < body.length) {
      final tail = [for (final line in body.sublist(lastStop + 1)) if (line is ArchiveLine) line];
      if (tail.length > 1) {
        notices.add((
          after(lastStop),
          NoticeLine(
            kind: NoticeKind.closed,
            top: BracketAnchor(seq: (body[lastStop] as StopLine).row.seq),
            bottom: BracketAnchor(archive: tail.last.stop.id),
            year: _latestYear([for (final line in tail) line.stop]),
          ),
        ));
      }
    }
    // 뒤에서부터 넣어 앞 자리 번호가 밀리지 않게 한다. 같은 자리면 먼저 시작한 괄호의 안내가 위다
    notices.sort((a, b) => b.$1.compareTo(a.$1));
    for (final (index, notice) in notices) {
      body.insert(index, notice.withLanes(index == 0 ? const [] : lanesBelow(body[index - 1])));
    }
    return body;
  }

  /// [line] 위에서 들어오는 병주 선. 이웃한 두 줄은 위 줄의 [lanesBelow]와 아래 줄의 이것이 같아야 선이 이어진다
  static List<LaneMark> lanesInto(SelectorLine line) => [
        for (final mark in line.lanes)
          if (mark.role != LaneRole.startNode && mark.up) LaneMark(LaneRole.pass, gone: mark.gone),
        if (line case BranchLine(parallel: true, up: false, :final item)) LaneMark(LaneRole.pass, gone: item.gone),
        if (line case EndLine(parallel: true, up: false, :final items)) LaneMark(LaneRole.pass, gone: items.every((item) => item.gone)),
      ];

  /// [line] 아래로 나가는 병주 선. 그 아래에 끼우는 줄(안내 상자·접힌 줄)이 이 선들을 그대로 지나가게 한다.
  /// 안내 상자가 병주 선을 넘겨받지 않아 그 높이만큼 선이 끊겼다 (神戸高速線 1995·날짜 모름, 2026-11-30)
  static List<LaneMark> lanesBelow(SelectorLine line) => [
        for (final mark in line.lanes)
          if (mark.role != LaneRole.endNode && mark.down) LaneMark(LaneRole.pass, gone: mark.gone),
        // 위로 들어오는 상대는 그 줄에서부터 아래로 이어진다
        if (line case BranchLine(parallel: true, up: true, :final item)) LaneMark(LaneRole.pass, gone: item.gone),
        if (line case EndLine(parallel: true, up: true, :final items)) LaneMark(LaneRole.pass, gone: items.every((item) => item.gone)),
      ];

  /// 끝 이어짐 줄은 자기 역에 붙어 있어야 이어짐 선이 이어진다. 역과 끝 이어짐 사이에는 그 역의 분기·끝 이어짐 줄만 두고,
  /// 그 사이에 낀 열람 전용 줄은 맨 바깥 끝 이어짐 너머로 보낸다 (사용자 결정 2026-11-09, 사례가 아니라 규칙으로)
  static List<SelectorLine> attachEnds(List<SelectorLine> lines) {
    final out = [...lines];
    bool mine(SelectorLine line, SelectorRow row, bool up) => switch (line) {
          EndLine(:final at, up: final side) => side == up && at.seq == row.seq,
          BranchLine(:final at, up: final side) => side == up && at.seq == row.seq,
          _ => false,
        };
    for (var i = 0; i < out.length; i++) {
      final stop = out[i];
      if (stop is! StopLine) continue;
      for (final up in const [true, false]) {
        final step = up ? -1 : 1;
        var outer = -1;
        for (var j = i + step; j >= 0 && j < out.length && out[j] is! StopLine; j += step) {
          if (out[j] is EndLine && mine(out[j], stop.row, up)) outer = j;
        }
        if (outer < 0) continue;
        final lo = up ? outer : i + 1;
        final hi = up ? i - 1 : outer;
        final span = out.sublist(lo, hi + 1);
        final kept = [for (final line in span) if (mine(line, stop.row, up)) line];
        final loose = [for (final line in span) if (!mine(line, stop.row, up)) line];
        if (loose.isEmpty) continue;
        out.replaceRange(lo, hi + 1, up ? [...loose, ...kept] : [...kept, ...loose]);
      }
    }
    return out;
  }

  /// 그 역이 드는 이관 구간 (이어받은 노선, 넘어간 날). 그날 이어받은 노선으로 저장되거나, 날짜를 모르거나,
  /// [date]가 이관된 날 뒤일 때만 있다. 이어받은 노선도 그날 끝났거나 그 역을 떠났어도 구간은 이관 구간이다
  /// (DESIGN §8.0.1 「구분선은 탑승일이 그 이관일 이후이거나 날짜 모름일 때」. 高千穂線·湯前線 川村·東北本線 野内（旧）, 감사 2회차 K33)
  static (String, String)? bandOf(SelectorRow row, {bool undated = false, DateSpan? date}) {
    final to = row.handedTo, on = row.handedOn;
    if (to == null || on == null) return null;
    return row.savedAs != null || undated || (date != null && date.lo.compareTo(on) >= 0) ? (to, on) : null;
  }

  /// 칸마다 그 폐지 구간의 연도.
  /// 구간 수명에서 읽은 해가 있으면 그것을 쓴다(재설계 R11). 없을 때만 역의 폐역 연도로 채우고, 이관으로 끝난 역의 해는 쓰지 않는다
  Map<int, String> _closedYears(List<SelectorRow> rows, List<bool> gaps, List<SectionEnd>? ends) {
    String? stopYear(SelectorRow row) => row.handedTo == null ? row.closeYear : null;
    return {
      for (var at = 0; at < gaps.length; at++)
        if (!gaps[at])
          at: (ends != null && at < ends.length ? ends[at].year : null) ??
              stopYear(rows[at + 1]) ??
              stopYear(rows[at]) ??
              '?',
    };
  }

  /// 같은 상대·같은 칸의 병주 토막이 기간만 이어 나뉜 것(상대 계통의 다음 역·끝 역이 바뀐 날마다 나눔)은 하나만 그린다.
  /// 날짜가 있으면 그날 토막(없으면 그날 전에 가장 늦게 끝난 토막), 날짜를 모르면 가장 늦게 끝나는 토막이다
  /// (七尾線 和倉温泉의 のと鉄道七尾線 끝 역 輪島 ~2001 → 穴水, 10회차 G1 chubu_2-009).
  /// 날짜를 모르는 화면의 시작은 그 토막과 끊김 없이 이어진 앞 토막들의 가장 이른 시작이다. 마지막 토막 시작만 적으면
  /// 상대 계통 정차가 바뀐 날이 병주가 시작한 해처럼 읽힌다(日豊本線 小倉 → 鹿児島本線 「2004~」, 실제 1902~. 11회차 F1)
  static List<ParallelRun> _oneRunPerSpan(List<ParallelRun> runs, DateSpan? date) {
    String endOf(ParallelRun run) => run.validToHi ?? DateSpan.maxDate;
    String startOf(ParallelRun run) => run.validFromLo ?? '0000-01-01';
    final groups = <String, List<ParallelRun>>{};
    for (final run in runs) {
      (groups['${run.otherLineId}\u0000${run.fromSeq}\u0000${run.toSeq}'] ??= []).add(run);
    }
    final keep = <ParallelRun>{};
    final moved = <ParallelRun, ParallelRun>{};
    for (final group in groups.values) {
      if (group.length == 1) {
        keep.add(group.single);
        continue;
      }
      ParallelRun? pick;
      if (date != null) {
        for (final run in group) {
          if (!stateOfPeriod(date, run.period).possible) continue;
          if (pick == null || startOf(run).compareTo(startOf(pick)) > 0) pick = run;
        }
        if (pick == null) {
          final before = [for (final run in group) if (startOf(run).compareTo(date.hi) <= 0) run];
          if (before.isNotEmpty) pick = before.reduce((a, b) => endOf(a).compareTo(endOf(b)) >= 0 ? a : b);
        }
      }
      if (pick == null && date == null) {
        final last = group.reduce((a, b) => endOf(a).compareTo(endOf(b)) >= 0 ? a : b);
        var from = startOf(last);
        // 앞 토막의 끝이 지금 시작 이후면(이어지거나 겹침) 그 토막의 시작까지 거슬러 간다
        for (var more = true; more;) {
          more = false;
          for (final run in group) {
            if (run.same != last.same) continue;
            if (startOf(run).compareTo(from) < 0 && endOf(run).compareTo(from) >= 0) {
              from = startOf(run);
              more = true;
            }
          }
        }
        pick = from == startOf(last) ? last : last.startingAt(group.firstWhere((run) => startOf(run) == from).validFromLo);
        if (!identical(pick, last)) moved[last] = pick;
      }
      pick ??= group.reduce((a, b) => endOf(a).compareTo(endOf(b)) >= 0 ? a : b);
      keep.add(pick);
    }
    return [for (final run in runs) if (keep.contains(run)) run else if (moved[run] case final ParallelRun early) early];
  }

  /// 열람 전용 노선 줄. 이을 노선이 없어 빈 연결을 단다.
  BranchLine _archiveBranch(
    SelectorRow row,
    int gap,
    ArchiveBranch branch, {
    required bool stacked,
    bool? endThrough,
    List<LaneMark> lanes = const [],
  }) =>
      BranchLine(
        endThrough: endThrough,
        gap: gap,
        at: row,
        item: DisplayLink(
          link: SelectorLink(
            seq: row.seq,
            kind: 'archive',
            otherLineId: null,
            otherRouteId: null,
            validFromLo: null,
            validToHi: null,
          ),
          gone: true,
        ),
        up: false,
        stacked: stacked,
        stemGone: true,
        throughGone: true,
        archive: branch,
        lanes: lanes,
      );

  /// 같은 면허의 갈래. 여러 노선으로 나눠 둔 같은 갈래는 분모에 드는 노선 하나만 남긴다(元町 쪽은 阪神, 三宮 쪽은 阪急)
  List<DisplayLink> _sameBranches(List<_Run> sames, int index, SelectorRow row, String lineId) {
    String group(String node) => network.data.nodeGroups[node] ?? node;
    final out = <String, (_Run, bool, String)>{};
    for (final run in sames) {
      for (final (at, up, next) in [(run.from, true, run.run.inNext), (run.to, false, run.run.outNext)]) {
        if (at != index || next == null || _ownWay(row, lineId, next)) continue;
        final key = '$up\u0000${group(next)}';
        final held = out[key];
        if (held == null || (network.duplicateAt(held.$1.run.otherLineId, held.$3, _day, _dayEnd) && !network.duplicateAt(run.run.otherLineId, next, _day, _dayEnd))) {
          out[key] = (run, up, next);
        }
      }
    }
    return [for (final (run, up, _) in out.values) _laneLink(run, row, up: up)];
  }

  /// 이 노선 자신의 갈래가 그 역에서 같은 쪽 역으로 나가는가
  bool _ownWay(SelectorRow row, String lineId, String next) {
    String group(String node) => network.data.nodeGroups[node] ?? node;
    return row.links.any((link) => link.otherLineId == lineId && link.nextStop != null && group(link.nextStop!) == group(next));
  }

  /// 병주 상대가 들고 나는 줄의 연결. 누르면 그 노선으로 넘어간다.
  DisplayLink _laneLink(_Run run, SelectorRow row, {required bool up}) => DisplayLink(
        link: SelectorLink(
          seq: row.seq,
          kind: 'branch',
          otherLineId: run.run.otherLineId,
          otherRouteId: run.run.otherRouteId,
          validFromLo: run.run.validFromLo,
          validToHi: run.run.validToHi,
          side: up ? 'up' : 'down',
          flow: 'through',
          nextStop: up ? run.run.inNext : run.run.outNext,
          terminal: up ? run.run.inTerminal : run.run.outTerminal,
        ),
        gone: run.edgeGone(up: up),
        suspended: !run.over && (up ? run.outUp : run.outDown),
      );

  /// 끝난 토막의 역에서 상대와의 연결이 토막보다 늦게 끝나면 그 연결이 대신한다(西野田線 1932년 병주 끝, 1964년까지 환승).
  /// 지금 토막과 나뉘어 맞닿은 역은 보지 않는다
  static bool _takenOver(_Run piece, List<SelectorRow> rows) {
    final end = piece.run.validToHi;
    if (end == null) return false;
    return rows.sublist(piece.from + (piece.joinStart ? 1 : 0), piece.to + (piece.joinEnd ? 0 : 1)).any((row) =>
        [...row.links, ...row.goneLinks].any((link) =>
            link.otherLineId == piece.run.otherLineId && (link.validToHi ?? DateSpan.maxDate).compareTo(end) > 0));
  }

  /// 병주 토막을 상대의 상태가 바뀌는 역에서 나눈다. 지금 토막은 상대가 그날(날짜 모름이면 오늘) 운휴인 칸,
  /// 끝난 토막은 같은 상대의 지금 토막과 겹치지 않는 칸. 나눈 자리는 들고 나는 줄 없이 이어진다
  Iterable<_Run> _pieces(_Run whole, List<SelectorRow> rows, List<_Run> all, DateSpan? date) sync* {
    // 이어 붙인 상대(山陽 元町 갈래 + 본선)는 칸이 다른 계통에 있다
    final routes = {?whole.run.otherRouteId, ...network.routesOfLine(whole.run.otherLineId)};
    String? nodeIn(String route, String node) =>
        network.stops(route).where((stop) => network.sameStation(stop.node, node)).firstOrNull?.node;
    String? nodeAt(int at) => [for (final route in routes) ?nodeIn(route, rows[at].node)].firstOrNull;
    bool out(String? a, String? b) {
      if (a == null || b == null) return false;
      for (final route in routes) {
        final p = nodeIn(route, a), q = nodeIn(route, b);
        final edges = p == null || q == null ? const <String>[] : network.edgesBetween(route, p, q);
        if (edges.isEmpty) continue;
        return edges.any((edge) => network.lifeOn(edge, date ?? DateSpan.parse(today)) == LifeState.suspended);
      }
      return false;
    }

    // 칸을 사이에 둔 상대의 두 역. 상대가 서지 않는 이 노선의 역은 건너뛴다
    (String?, String?) around(int gap) {
      var lo = gap, hi = gap + 1;
      while (lo > whole.from && nodeAt(lo) == null) {
        lo--;
      }
      while (hi < whole.to && nodeAt(hi) == null) {
        hi++;
      }
      return (nodeAt(lo), nodeAt(hi));
    }

    // 끝난 토막의 칸을 상대 노선은 그날도 다니는가
    bool alive(int gap) {
      final (a, b) = around(gap);
      if (a == null || b == null) return false;
      final day = date ?? DateSpan.parse(today);
      return routes.any((route) {
        final p = nodeIn(route, a), q = nodeIn(route, b);
        return p != null && q != null && network.edgesBetween(route, p, q).any((edge) =>
            network.edgeUsable(route, edge, day) != Usable.no &&
            network.attrsOf(edge, whole.run.otherLineId).any((attr) => const [PeriodState.yes, PeriodState.maybe].contains(stateOfPeriod(day, attr.period))));
      });
    }

    bool? state(int gap) {
      if (whole.gone) {
        return all.any((other) => !other.gone && other.run.otherLineId == whole.run.otherLineId && other.from <= gap && gap < other.to) ? null : false;
      }
      final (a, b) = around(gap);
      return out(a, b);
    }

    final states = [for (var gap = whole.from; gap < whole.to; gap++) state(gap)];
    for (var i = 0; i < states.length;) {
      var j = i + 1;
      while (j < states.length && states[j] == states[i]) {
        j++;
      }
      if (states[i] case final suspended?) {
        yield _Run(whole.run, whole.from + i, whole.from + j,
            gone: whole.gone || suspended,
            suspended: suspended,
            over: whole.gone,
            joinStart: i > 0,
            joinEnd: j < states.length,
            startAlive: whole.gone && alive(whole.from + i),
            endAlive: whole.gone && alive(whole.from + j - 1),
            outUp: !whole.gone && out(nodeAt(whole.from), whole.run.inNext),
            outDown: !whole.gone && out(nodeAt(whole.to), whole.run.outNext));
      }
      i = j;
    }
  }

  /// 이 역에서 꺾여 닫히는 상대. 같은 노선의 두 갈래가 함께 끝나면 한 번만 적고, 순서는 들고 나는 줄과 같게 안쪽부터다
  List<LaneEnd> _laneEnds(List<_Run> from, List<_Run> to, SelectorRow row) {
    final out = <LaneEnd>[];
    for (final (runs, start) in [(from, true), (to, false)]) {
      final byLine = <String, _Run>{};
      for (final run in runs) {
        final old = byLine.remove(run.run.otherLineId);
        byLine[run.run.otherLineId] = old != null && !old.gone ? old : run;
      }
      for (final run in byLine.values) {
        // 상대 역은 병주 기간과 겹치는 연결, 없으면 가장 늦게 끝난 연결에서 읽는다(神戸三宮의 山陽은 三宮). 연결이 없으면 상대 노선의 같은 묶음 역이다
        bool meets(SelectorLink link) => overlap(link.period, run.run.period).possible;
        final links = [
          for (final link in [...row.links, ...row.goneLinks])
            if (link.otherLineId == run.run.otherLineId && link.otherNode != null) link,
        ]..sort((a, b) => meets(a) != meets(b)
            ? (meets(a) ? -1 : 1)
            : (b.validToHi ?? DateSpan.maxDate).compareTo(a.validToHi ?? DateSpan.maxDate));
        final sameStop = [
          for (final route in {?run.run.otherRouteId, ...network.routesOfLine(run.run.otherLineId)})
            for (final stop in network.stops(route))
              if (stop.isStop && network.sameStation(stop.node, row.node)) stop.node,
        ].firstOrNull;
        final lane = _laneLink(run, row, up: start);
        final ownEnded = run.over && (start ? run.startAlive : run.endAlive);
        final goneNow = run.gone && !ownEnded;
        final (nexts, goesOn) = _partnerNexts(run, row, goneNow: goneNow);
        out.add(LaneEnd(
          DisplayLink(
            link: SelectorLink(
              seq: row.seq,
              kind: 'transfer',
              otherLineId: lane.link.otherLineId,
              otherRouteId: lane.link.otherRouteId,
              validFromLo: lane.link.validFromLo,
              validToHi: ownEnded ? null : lane.link.validToHi,
              otherNode: links.firstOrNull?.otherNode ?? sameStop,
            ),
            gone: goneNow,
            suspended: run.suspended,
          ),
          start: start,
          nexts: nexts,
          goesOn: goesOn,
          ownEnded: ownEnded,
          faded: run.gone,
        ));
      }
    }
    return out;
  }

  /// 병주 상대가 [row] 역에서 이어지는 다른 노선들과, 같은 노선의 다른 계통으로 이어지는지.
  /// 상대 계통(이어 붙인 상대면 그 역에 닿는 계통 모두)의 그 역 끝 이어짐을 그 화면의 날짜로 고른다.
  /// 끝난 상대는 병주가 끝난 날 전날, 운휴 상대는 운휴에 들어가기 전날이다
  (List<SelectorLink>, bool) _partnerNexts(_Run run, SelectorRow row, {required bool goneNow}) {
    final line = run.run.otherLineId;
    final end = run.run.validToHi;
    var lo = _day, hi = _dayEnd;
    if (run.suspended) {
      final since = [
        for (final MapEntry(:key, :value) in _suspendedSince.entries)
          if (key.$1 == line && network.sameStation(key.$2, row.node))
            for (final MapEntry(key: from, value: to) in value.entries)
              if (from.compareTo(_day) <= 0 && to.compareTo(_day) > 0) from,
      ]..sort();
      if (since.isNotEmpty) lo = hi = dayBefore(since.last);
    } else if (goneNow && end != null && end.compareTo(DateSpan.maxDate) < 0) {
      lo = hi = dayBefore(end);
    }
    final out = <String, SelectorLink>{};
    var goesOn = false;
    for (final route in {?run.run.otherRouteId, ...network.routesOfLine(line)}) {
      final seqs = {
        for (final stop in network.stops(route))
          if (network.sameStation(stop.node, row.node)) stop.seq,
      };
      for (final link in _partnerLinks[route] ?? const <SelectorLink>[]) {
        final other = link.otherLineId;
        if (link.kind != 'continue' || other == null || !seqs.contains(link.seq)) continue;
        if (!stateOfSpan(lo, hi, link.period).possible) continue;
        if (other == line) {
          goesOn = true;
        } else if (other != _viewLine) {
          // 보고 있는 노선으로 들어오는 것은 상대 노선의 끝이다(鹿児島本線 小倉의 日豊本線)
          out.putIfAbsent(other, () => link);
        }
      }
    }
    return (out.values.toList(), goesOn);
  }

  Iterable<EndLine> _ends(
    List<DisplayLink> items, {
    required int gap,
    required SelectorRow at,
    required bool up,
  }) {
    final byLine = <String?, List<DisplayLink>>{};
    for (final item in items) {
      (byLine[item.link.otherLineId] ??= []).add(item);
    }
    // 그날 있는 노선을 역에 가까운 쪽에 둔다(목록도 현행이 먼저). 같은 처지끼리는 원래 순서다
    bool gone(List<DisplayLink> group) => group.every((item) => item.gone);
    final liveGroups = byLine.values.where((g) => !gone(g)), goneGroups = byLine.values.where(gone);
    // 위쪽 끝은 목록 뒤쪽이 역에 가깝다
    final groups = up ? [...goneGroups, ...liveGroups] : [...liveGroups, ...goneGroups];
    final live = groups.any((g) => !gone(g));
    // 위쪽 끝은 바깥 줄부터 놓여 마지막이 역에 가깝다
    return [
      for (final (i, group) in groups.indexed)
        EndLine(
          gap: gap,
          at: at,
          items: group,
          up: up,
          stackAt: up ? groups.length - 1 - i : i,
          stackOf: groups.length,
          stackLive: live,
        ),
    ];
  }

  /// 앞 역 뒤에 놓는다. 앞 역을 모르면 뒤 역 앞에, 둘 다 모르면 km로 찾는다.
  /// 앞뒤 역이 그날 숨긴 행이면 그 행이 있던 자리(숨긴 행 바로 앞 행 뒤, 첫 행 앞이면 첫 행 위)다.
  /// 숨긴 행 때문에 열람 전용 역이 화면에서 빠지지 않는다 (大師線 港町（旧） 뒤 久根崎, 2026-11-21)
  Map<int, List<ArchiveStop>> _place(List<SelectorRow> rows, List<ArchiveStop> stops) {
    final places = <int, List<ArchiveStop>>{};
    int at(String? node, {required bool last}) {
      if (node == null) return -2;
      bool here(SelectorRow row) => row.node == node || row.hiddenAfter.contains(node);
      final i = last ? rows.lastIndexWhere(here) : rows.indexWhere(here);
      if (i >= 0) return rows[i].node == node ? i : -(i + 3);
      return rows.isNotEmpty && rows.first.hiddenAbove.contains(node) ? -1 : -2;
    }

    int? slot(ArchiveStop stop) {
      // at: 0 이상 = 그 행, -1 = 첫 행 위(숨긴 행), -(i+3) = i행 뒤 숨긴 행, -2 = 없음
      final a = at(stop.afterNode, last: true);
      if (a >= 0) return a;
      if (a == -1) return -1;
      if (a <= -3) return -(a + 3);
      final b0 = at(stop.beforeNode, last: false);
      if (b0 == -1) return -1;
      if (b0 <= -3) return -(b0 + 3);
      final before = rows.indexWhere((row) => row.node == stop.beforeNode);
      // 첫 역 앞(뒤 역이 첫 줄)이면 첫 역 위 자리(-1)다. 버리면 화면에서 빠진다 (志度線 瓦町 앞 中野町·藤塚·公園前 등 34행, 10회차 G1 chugoku_shikoku_2-003)
      if (stop.beforeNode != null && before >= 0) return before - 1;
      final km = stop.km;
      if (km == null) return null;
      final near = rows.lastIndexWhere((row) => (row.kmCum ?? double.infinity) <= km);
      if (near < 0 && rows.isNotEmpty && rows.first.kmCum != null && km < rows.first.kmCum!) return -1;
      return near >= 0 ? near : null;
    }

    final placed = <String, int>{};
    final rest = <ArchiveStop>[];
    for (final stop in stops) {
      final at = slot(stop);
      if (at != null) {
        (places[at] ??= []).add(stop);
        placed[stop.id] = at;
      } else {
        rest.add(stop);
      }
    }
    // 앞뒤가 다른 열람 전용 역이면 그 역과 같은 자리다 (九条中之島線 船津橋 → 田蓑橋, 10회차 G1 S13)
    for (var changed = true; changed && rest.isNotEmpty;) {
      changed = false;
      for (final stop in [...rest]) {
        final at = placed[stop.afterNode] ?? placed[stop.beforeNode];
        if (at == null) continue;
        (places[at] ??= []).add(stop);
        placed[stop.id] = at;
        rest.remove(stop);
        changed = true;
      }
    }
    // 같은 자리는 계통 순번(seq) 순이다. 순번이 없는 옛 팩은 예전처럼 km 순(모르면 뒤)이다
    for (final list in places.values) {
      list.sort((a, b) {
        final sa = a.seq, sb = b.seq;
        if (sa != null && sb != null) return sa.compareTo(sb);
        return (a.km ?? double.infinity).compareTo(b.km ?? double.infinity);
      });
    }
    return places;
  }
}

/// 보이는 줄의 순번으로 바꾼 병주 토막.
final class _Run {
  _Run(this.run, this.from, this.to, {required this.gone, this.suspended = false, this.over = false, this.joinStart = false, this.joinEnd = false, this.outUp = false, this.outDown = false, this.startAlive = false, this.endAlive = false});

  final ParallelRun run;
  final int from;
  final int to;
  final bool gone;

  /// 상대가 그날 운휴인 칸이다
  final bool suspended;

  /// 병주가 끝난 토막이다
  final bool over;

  /// 들어오는 쪽·나가는 쪽 바깥 칸이 그날 운휴다. 들고 나는 줄과 그 줄까지의 선은 바깥 칸을 따른다
  final bool outUp;
  final bool outDown;

  /// 끝난 토막의 첫 칸·끝 칸을 상대 노선은 그날도 다닌다(이 화면의 노선이 그 칸을 접었다)
  final bool startAlive;
  final bool endAlive;

  bool edgeGone({required bool up}) => over || (up ? outUp : outDown);

  /// 상태만 바뀌어 나뉜 자리다. 들고 나는 줄도 꺾임도 없이 이어진다
  final bool joinStart;
  final bool joinEnd;
}

/// 괄호 하나. [fromRow]와 [toRow]는 그 화면 역 줄의 순번이다
final class _Span {
  _Span(this.kind, this.key, this.fromRow, this.toRow, {this.year, this.lineId, this.on, this.at});

  final NoticeKind kind;
  final String key;
  final int fromRow;
  int toRow;
  final String? year;
  final String? lineId;
  final String? on;
  final SelectorRow? at;
}
