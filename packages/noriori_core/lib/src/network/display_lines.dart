import '../date/date_span.dart';
import '../date/period.dart';
import 'line_stitch.dart';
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
