import 'dart:collection';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../app/widgets/tap_semantics.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../i18n/strings.g.dart';
import '../controller/record_session_controller.dart';
import 'session_lines.dart';
import 'session_painters.dart';

/// 접힌 선형(같은 노선의 다른 시기 선형)의 그림 (DESIGN §8.3, 목업 「같은 노선 이어 그리기」).
///
/// 접힌 선형의 줄은 일반 줄과 같은 타일로 그리되 그림만 [foldShift]만큼 오른쪽 칸으로 옮긴다. 글자는 본선 역과 같은 줄이다.
/// 본선 줄기는 그 아래를 그대로 지나간다
const double foldShift = SelectorRuler.nodeX - SelectorRuler.trunkX;

/// 접힌 선형 안 분기·끝 이어짐 줄의 글자를 미는 폭. 분기는 절반 폭으로 그려 원이 본선 글자 칸 바로 앞에 선다
const double foldTextShift = 16;

/// 접힌 선형 줄기의 굵기 (분기선과 같다).
const double foldWidth = 2.5;

/// 접힌 선형 안 줄 하나의 그림 정보.
final class FoldCtx {
  const FoldCtx({
    required this.fold,
    required this.trunk,
    required this.mainPass,
    required this.color,
    this.lanes = const [],
  });

  final FoldLine fold;
  final FoldTrunk trunk;

  /// 그 자리를 지나가는 본선 줄기.
  final TrunkPiece? mainPass;
  final Color color;

  /// 그 자리를 지나가는 병주 선.
  final List<LaneMark> lanes;
}

/// 본선 줄 위에 더 그리는 것: 돌아오는 접힌 선형이 옆을 지나가거나(pass), 그 역으로 돌아온다(rejoin).
final class FoldDecor {
  FoldDecor();

  /// 옆을 지나가는 접힌 선형의 색.
  Color? pass;

  /// 이 역으로 돌아오는 접힌 선형의 색.
  Color? rejoin;

  /// 역 하나뿐인 선형으로 꺾여 나가는 곡선 (아래로 가면 거짓).
  ({Color color, bool up})? single;

  /// 접힌 줄 머리나 바깥 접힌 선형으로 가는 어깨 곡선 (위쪽·아래쪽).
  FoldStem? shoulderUp;
  FoldStem? shoulderDown;

  /// 역 하나뿐인 선형이 붙는 역의 같은 쪽 분기 줄이나 같은 역의 다른 접힌 선형 바깥에 놓였다. 그 줄들의 줄기(stemX)를 따라 내려와
  /// 이 줄에서 선형 칸(nodeX)으로 꺾여 든다. 붙는 역에서 바로 nodeX로 꺾으면 그 사이 분기 줄의 원을 선이 꿰뚫었고
  /// (越後線 関屋 → 信越本線 분기 → 白山（旧）, 13회차), 다른 접힌 선형의 역 줄에서는 선이 끊겨 토막만 떠 있었다 (京成松戸線 前原, 1.1.0)
  ({Color color, bool up})? enter;

  /// 이 줄 바깥의 접힌 선형으로 가는 줄기(stemX)가 이 줄을 지나간다. 같은 역·같은 쪽에 접힌 선형이 둘 이상일 때 안쪽 선형의 줄에 있다.
  /// 분기 줄의 줄기는 [BranchLine]이 스스로 긋고, 고른 구간일 때만 여기에 그 색이 있다
  FoldStem? stem;
}

/// 여러 접힌 선형이 함께 쓰는 줄기 토막. 고른 구간 > 다니는 선형 > 폐선 순으로 앞선 색 하나로 긋는다
final class FoldStem {
  const FoldStem(this.color, {required this.live, required this.picked});

  final Color color;
  final bool live;
  final bool picked;

  int get _rank => picked ? 2 : (live ? 1 : 0);

  static FoldStem best(FoldStem? had, FoldStem next) => had == null || next._rank > had._rank ? next : had;
}

/// 목록에 펼친 줄과 줄마다의 그림 정보.
final class FoldLayout {
  FoldLayout(this.lines, this.ctx, this.decor, this.open, this.toggle);

  final List<SelectorLine> lines;
  final Map<SelectorLine, FoldCtx> ctx;
  final Map<SelectorLine, FoldDecor> decor;

  /// 펼친 접힌 줄의 열쇠
  final Set<String> open;
  final void Function(FoldLine fold) toggle;
}

/// 디버그 화면 대조용: 접힌 줄을 모두 펼친 채로 연다 (lib/app/debug_open.dart)
bool debugOpenAllFolds = false;

/// 접힌 선형 열쇠 (열고 닫음을 기억한다). 줄의 순번은 날짜마다 달라 붙는 역과 선형의 첫 역으로 가린다.
String foldKey(FoldLine f) => '${f.at.node}:${f.fold.up}:${f.fold.rows.routeId}:${f.fold.rows.rows.first.node}';

Color foldColor(FoldLine f, AppTokens tokens) => f.live ? tokens.lineUnridden : tokens.selectorGone;

/// 고른 구간에 드는 접힌 선형 칸은 본선처럼 탑승 색이다 (DESIGN §8.1 색). 붙는 역에서 첫 역까지, 끝 역에서 돌아오는 역까지, 선형 전체를 따로 본다.
final class _FoldTone {
  _FoldTone(FoldLine line, RecordSessionState state, AppTokens tokens) {
    final f = line.fold;
    final rows = f.frame?.rows ?? const <SelectorRow>[];
    bool touches(int seq) {
      for (var gap = 0; gap + 1 < rows.length; gap++) {
        if ((rows[gap].seq == seq || rows[gap + 1].seq == seq) && state.coversFold(f, gap)) return true;
      }
      return false;
    }

    FoldStem of(bool picked) => FoldStem(picked ? tokens.lineRidden : foldColor(line, tokens), live: line.live, picked: picked);
    near = of(touches(f.anchor));
    far = of(f.rejoin != null && touches(f.rejoin!));
    whole = of(rows.length > 1 && [for (var gap = 0; gap + 1 < rows.length; gap++) gap].every((gap) => state.coversFold(f, gap)));
  }

  /// 붙는 역에서 선형의 첫 역(머리)까지
  late final FoldStem near;

  /// 선형의 끝 역에서 돌아오는 역까지
  late final FoldStem far;

  /// 접어 둔 선형의 옆을 지나가는 선: 선형 전체를 골랐을 때만 탑승 색이다
  late final FoldStem whole;
}

/// [lines]의 접힌 줄을 목록에 펼친다. 역이 하나뿐인 선형은 늘 펼치고 머리가 없다.
/// 본선으로 돌아오는 선형은 옆 본선 역과 km 순서대로 섞는다
FoldLayout layoutFolds(
  List<SelectorLine> lines,
  Set<String> open,
  TrunkStyle main,
  RecordSessionState state,
  AppTokens tokens, {
  required void Function(FoldLine fold) toggle,
}) {
  final out = <SelectorLine>[];
  final ctx = LinkedHashMap<SelectorLine, FoldCtx>.identity();
  final decor = LinkedHashMap<SelectorLine, FoldDecor>.identity();
  FoldDecor d(SelectorLine l) => decor.putIfAbsent(l, FoldDecor.new);
  // 본선 역 줄 순서 (돌아오는 선형을 섞을 때)
  final stops = [
    for (final l in lines)
      if (l is StopLine) l,
  ];
  int stopIndexOf(int seq) => stops.indexWhere((s) => s.row.seq == seq);
  // 돌아오는 선형: 본선 줄 사이에 끼울 자리를 먼저 정한다
  final woven = Set<SelectorLine>.identity();
  final before = LinkedHashMap<SelectorLine, List<SelectorLine>>.identity();
  for (final line in lines) {
    if (line is! FoldLine) continue;
    final f = line.fold;
    final color = foldColor(line, tokens);
    final isOpen = f.single || debugOpenAllFolds || open.contains(foldKey(line));
    final anchorStop = stops[stopIndexOf(f.anchor)];
    final rejoinAt = f.rejoin == null ? -1 : stopIndexOf(f.rejoin!);
    final trunk = FoldTrunk(
      state,
      tokens,
      line,
      color: color,
      rejoins: f.rejoin != null,
    );
    FoldCtx c(SelectorLine l, TrunkPiece? pass, List<LaneMark> lanes) =>
        FoldCtx(fold: line, trunk: trunk, mainPass: pass, color: color, lanes: lanes);
    final inner = line.lines;
    if (!isOpen) {
      // 닫힌 머리: 머리만. 돌아오는 선형이면 머리부터 돌아오는 역까지 옆을 지나간다
      continue;
    }
    // 접힌 줄 머리 쪽 본선 칸(아래로 붙으면 붙는 역 아래, 위로 붙으면 위)이 그 아래로 지나간다
    for (final l in inner) {
      ctx[l] = c(l, main.gap(f.up ? anchorStop.index - 1 : anchorStop.index), line.lanes);
    }
    if (rejoinAt < 0) continue;
    // km 순서대로 본선 역 사이에 끼운다. 줄은 주인 역 묶음(위쪽 줄 + 역 + 아래쪽 줄)으로 함께 움직인다
    final groups = foldGroups(inner);
    final a = stopIndexOf(f.anchor);
    var k = a + 1;
    for (final g in groups) {
      final km = g.whereType<StopLine>().firstOrNull?.row.kmCum;
      while (km != null &&
          k < rejoinAt &&
          (stops[k].row.kmCum ?? double.infinity) < km) {
        k++;
      }
      final target = k < rejoinAt ? stops[k] : stops[rejoinAt];
      (before[target] ??= []).addAll(g);
      // 끼어든 자리(target 역 바로 위 칸)의 본선 줄기가 그 아래로 지나간다
      for (final l in g) {
        ctx[l] = c(l, main.gap(target.index - 1), DisplayRules.lanesInto(target));
      }
    }
    woven.add(line);
  }
  // 섞는 줄은 그 본선 역에 딸린 위쪽 분기·끝 이어짐 줄 앞에 넣는다. 역과 그 역의 줄 사이에 끼면 분기 어깨가 끊긴다
  final firstOf = LinkedHashMap<SelectorLine, SelectorLine>.identity();
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (line is! StopLine || !before.containsKey(line)) continue;
    var j = i;
    while (j > 0 && switch (lines[j - 1]) {
      BranchLine(:final at, :final up) => up && at.seq == line.row.seq,
      EndLine(:final at, :final up) => up && at.seq == line.row.seq,
      _ => false,
    }) {
      j--;
    }
    firstOf[lines[j]] = line;
  }
  // 접힌 줄 자리(머리가 있으면 머리, 없으면 그 자리에 오는 줄)의 목록 번호
  final headAt = LinkedHashMap<FoldLine, int>.identity();
  for (final line in lines) {
    if (firstOf[line] case final stop?) out.addAll(before[stop]!);
    if (line is FoldLine) {
      // 아래로 붙으면 머리 아래로, 위로 붙으면 머리 위로 편다. 머리는 붙는 역의 같은 쪽 분기 줄 바로 바깥이다 (DESIGN §8.3)
      final shownInner = !woven.contains(line) && (line.fold.single || debugOpenAllFolds || open.contains(foldKey(line)));
      if (line.fold.up && shownInner) out.addAll(line.lines);
      headAt[line] = out.length;
      if (!line.fold.single) out.add(line); // 머리
      if (!line.fold.up && shownInner) out.addAll(line.lines);
      continue;
    }
    out.add(line);
  }
  // 붙는 역에서 접힌 선형으로 가는 선. 사이에 끼는 줄은 붙는 역의 같은 쪽 분기 줄과 같은 역의 다른 접힌 선형(머리·펼친 줄)뿐이다.
  // 사이에 줄이 있으면 줄기(stemX)로 그 줄들을 지나가 머리나 그 바로 바깥 줄에서 꺾고, 없으면 붙는 역에서 바로 꺾는다
  final tones = LinkedHashMap<FoldLine, _FoldTone>.identity();
  for (final line in lines) {
    if (line is! FoldLine) continue;
    final f = line.fold;
    final tone = tones[line] = _FoldTone(line, state, tokens);
    final anchorStop = stops[stopIndexOf(f.anchor)];
    final step = f.up ? -1 : 1;
    final anchorAt = out.indexWhere((l) => identical(l, anchorStop));
    // 분기 줄은 접힌 줄 자리까지만 본다(그 바깥의 역 아닌 곳의 분기는 이 줄기가 지나는 줄이 아니다)
    final slot = headAt[line]! - (f.up ? 1 : 0);
    bool between(int k) => switch (out[k]) {
          final FoldLine other => !identical(other, line),
          final BranchLine b when !ctx.containsKey(b) => (slot - k) * step > 0 && b.at.seq == f.anchor && b.up == f.up,
          final other => ctx[other] != null && !identical(ctx[other]!.fold, line),
        };
    var k = anchorAt + step;
    final passed = <SelectorLine>[];
    while (k >= 0 && k < out.length && between(k)) {
      passed.add(out[k]);
      k += step;
    }
    if (f.single && passed.isEmpty) {
      d(anchorStop).single = (color: tone.near.color, up: f.up);
      continue;
    }
    final shoulder = d(anchorStop);
    if (f.up) {
      shoulder.shoulderUp = FoldStem.best(shoulder.shoulderUp, tone.near);
    } else {
      shoulder.shoulderDown = FoldStem.best(shoulder.shoulderDown, tone.near);
    }
    for (final l in passed) {
      if (l is BranchLine && !ctx.containsKey(l) && !tone.near.picked) continue;
      d(l).stem = FoldStem.best(d(l).stem, tone.near);
    }
    if (!f.single || k < 0 || k >= out.length) continue;
    d(out[k]).enter = (color: tone.near.color, up: f.up);
    if (ctx[out[k]] case final c? when identical(c.fold, line)) c.trunk.entersFromStem = true;
  }
  // 돌아오는 선형: 머리(또는 꺾여 나간 역)부터 돌아오는 역까지 본선 줄 옆을 지나간다. 분기 원 근처에서는 흐려진다.
  // 붙는 역이 아니라 접힌 줄 자리부터다. 붙는 역과 머리 사이의 분기 줄 원을 선이 꿰뚫지 않는다 (13회차)
  for (final line in lines) {
    if (line is! FoldLine || line.fold.rejoin == null) continue;
    final tone = tones[line]!;
    final start = headAt[line]!;
    final end = out.indexWhere(
      (l) => l is StopLine && l.row.seq == line.fold.rejoin,
    );
    if (end < start) continue;
    // 선형의 역 앞은 붙는 역에서 오는 칸, 뒤는 돌아오는 칸이다. 접어 두면 역이 없어 선형 전체의 색이다
    var passed = !out.any((l) => identical(ctx[l]?.fold, line)) ? tone.whole : tone.near;
    for (var k = start; k < end; k++) {
      final l = out[k];
      if (identical(ctx[l]?.fold, line)) passed = tone.far;
      if (ctx.containsKey(l) || identical(l, line)) continue;
      if (l is FoldLine) continue;
      // 들어오는 줄은 꺾여 든 뒤 그대로 지나간다([FoldDecor.enter])
      if (decor[l]?.enter != null) continue;
      d(l).pass = passed.color;
    }
    d(out[end]).rejoin = (identical(passed, tone.near) ? tone.far : passed).color;
  }
  return FoldLayout(out, ctx, decor, open, toggle);
}

/// 접힌 선형 안 줄을 주인 역 묶음으로 나눈다. 묶음은 「위쪽 줄 + 주인 역 + 아래쪽 줄」이며 본선 역 사이에 통째로 끼운다.
/// 분기·끝 이어짐 줄의 주인은 붙는 역([BranchLine.at]·[EndLine.at])이고, 역 줄은 자기 자신이다.
/// 그 밖의 줄(열람 전용 역·괄호 안내 등)은 앞 역을 따르고, 앞 역이 없으면 다음 역을 따른다.
/// 앞 역만 따르면 접힌 선형 맨 위의 위쪽 분기가 고아 묶음이 되어 본선 역 위로 꽂히고 자기 역과 끊겼다(東北本線 西千曳 南部縦貫鉄道, 2026-12-18)
List<List<SelectorLine>> foldGroups(List<SelectorLine> inner) {
  // 주인은 역 줄의 자리(순번)로 가린다. 순환처럼 같은 역이 두 번 나와도 위쪽 줄은 다음, 아래쪽 줄은 앞의 그 역에 붙는다
  final stopAt = [
    for (var i = 0; i < inner.length; i++)
      if (inner[i] is StopLine) i,
  ];
  if (stopAt.isEmpty) return inner.isEmpty ? const [] : [List.of(inner)];
  int seqAt(int i) => (inner[i] as StopLine).row.seq;
  int? ownerOf(int i, int seq, bool up) {
    final after = [for (final s in stopAt) if (s > i && seqAt(s) == seq) s];
    final before = [for (final s in stopAt.reversed) if (s < i && seqAt(s) == seq) s];
    final first = up ? after : before;
    final second = up ? before : after;
    return first.firstOrNull ?? second.firstOrNull;
  }

  final owners = List<int?>.filled(inner.length, null);
  for (var i = 0; i < inner.length; i++) {
    owners[i] = switch (inner[i]) {
      StopLine() => i,
      BranchLine(:final at, :final up) => ownerOf(i, at.seq, up),
      EndLine(:final at, :final up) => ownerOf(i, at.seq, up),
      _ => null,
    };
  }
  // 주인이 없는 줄: 앞 역, 없으면 다음 역
  int? prev;
  for (var i = 0; i < inner.length; i++) {
    if (inner[i] is StopLine) prev = i;
    owners[i] ??= prev;
  }
  int? next;
  for (var i = inner.length - 1; i >= 0; i--) {
    if (inner[i] is StopLine) next = i;
    owners[i] ??= next;
  }
  final byStop = <int, List<SelectorLine>>{for (final s in stopAt) s: []};
  for (var i = 0; i < inner.length; i++) {
    byStop[owners[i]!]!.add(inner[i]);
  }
  return [for (final s in stopAt) byStop[s]!];
}

/// 접힌 선형 안의 줄기. 선형 자기 칸의 상태로 칠하고, 머리(위)와 돌아오는 역(아래) 쪽 끝도 잇는다
class FoldTrunk extends TrunkStyle {
  FoldTrunk(
    RecordSessionState state,
    AppTokens tokens,
    this.fold, {
    required this.color,
    required this.rejoins,
  }) : super(state, const [], tokens);

  final FoldLine fold;
  final Color color;
  final bool rejoins;

  /// 역 하나뿐인 선형이 분기 줄기를 따라 들어온다([FoldDecor.enter]). 붙는 역에 닿는 칸은 긋지 않는다.
  /// 그으면 붙는 역 줄과 이 역 줄 사이의 분기 줄을 건너뛴 토막이 선형 칸에 떠 있었다.
  /// 들어오는 줄이 이 선형의 역 줄일 때만 [layoutFolds]가 켠다(돌아오는 선형이 본선 줄 옆을 지나 들어오면 그 칸은 긋는다)
  bool entersFromStem = false;

  /// 열람 전용 역은 본선 줄에만 있다. 접힌 선형의 끝 역 바로 곁에 본선의 열람 전용 역 줄이 놓여도 그리로 줄기를 내지 않는다.
  /// 내면 선형 끝 역 너머로 아무 데도 닿지 않는 토막이 섰다 (名鉄瀬戸線·四日市あすなろう鉄道内部線·和歌山線, 1.1.0)
  @override
  TrunkPiece? beyond(int gap) => null;

  @override
  bool archiveBeside(SelectorLine line, {required bool up, SelectorLine? near}) => false;

  /// 접힌 선형 안 상자는 그 선형의 칸이고, 맨 위가 붙는 역이면 머리 쪽 칸이다 (DESIGN §8.3)
  @override
  TrunkPiece? notice(NoticeLine line, {SelectorLine? prev}) {
    final at = (fold.fold.frame ?? fold.fold.rows).rows.indexWhere((row) => row.seq == line.top.seq);
    return at < 0 ? null : gap(at);
  }

  @override
  TrunkPiece? gap(int gap) {
    // 접힌 선형 안 줄의 칸 번호는 붙는 역(·돌아오는 역)을 더한 행(frame) 기준이다 (DESIGN §8.3)
    final frame = fold.fold.frame;
    if (frame == null) return null;
    final rows = frame.rows;
    if (gap < 0 || gap >= rows.length - 1) return null;
    final edges = {fold.fold.anchor, ?fold.fold.rejoin};
    final anchor = fold.fold.anchor;
    if (entersFromStem && (rows[gap].seq == anchor || rows[gap + 1].seq == anchor)) return null;
    if (state.coversFold(fold.fold, gap)) return TrunkPiece(tokens.lineRidden, foldWidth);
    // 붙는 역·돌아오는 역에 닿는 칸은 머리·돌아오는 곡선으로 잇는다
    if (edges.contains(rows[gap].seq) || edges.contains(rows[gap + 1].seq)) return TrunkPiece(color, foldWidth);
    final open = gap >= frame.openGaps.length || frame.openGaps[gap];
    return TrunkPiece(open && fold.live ? color : tokens.selectorGone, foldWidth);
  }
}

/// 줄 그림을 접힌 선형 칸으로 옮기고, 그 아래로 지나가는 본선 줄기와 본선 줄 위의 접힌 선형 장식을 그린다
class FoldPainter extends CustomPainter {
  FoldPainter(
    this.inner, {
    this.ctx,
    this.decor,
    required this.centerY,
    this.branchY,
    this.shiftOnly = false,
    this.padded = false,
    this.laneStyle,
  }) : assert(
          inner is! FoldAware || (inner as FoldAware).compact == (ctx != null),
          '접힌 선형 안의 줄은 폭을 줄인 그림판으로 지어야 한다(foldCompact)',
        );

  /// 접힌 선형 줄 아래로 지나가는 병주 선의 색
  final LaneStyle? laneStyle;

  /// 옮기기만 한다 (접힌 선형 안 줄의 괄호 겹그림)
  final bool shiftOnly;

  /// 줄이 통째로 [foldShift]만큼 옮겨져 있다 (분기·끝 이어짐·안내 줄). 그림은 옮기지 않고 지나가는 본선 줄기만 제자리에 그린다
  final bool padded;
  final CustomPainter inner;
  final FoldCtx? ctx;
  final FoldDecor? decor;
  final double centerY;

  /// 분기 줄의 원 높이. 지나가는 접힌 선형은 그 근처에서 흐려진다 (분기가 우선)
  final double? branchY;

  Paint _p(Color c, double w) => Paint()
    ..color = c
    ..strokeWidth = w
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.butt;

  @override
  void paint(Canvas canvas, Size size) {
    const tx = SelectorRuler.trunkX,
        qx = SelectorRuler.nodeX,
        sx = SelectorRuler.stemX,
        r = SelectorRuler.bend;
    if (shiftOnly) {
      canvas.save();
      canvas.translate(foldShift, 0);
      inner.paint(canvas, size);
      canvas.restore();
      return;
    }
    final c = ctx;
    if (c != null) {
      final pass = c.mainPass;
      // 본선 줄기와 같은 그리기(점선·이관 점선 박자 포함)로 긋는다
      if (padded) {
        canvas.save();
        canvas.translate(-foldTextShift, 0);
        paintTrunk(canvas, pass, 0, size.height);
        paintLanes(canvas, size, c.lanes, laneStyle, centerY);
        canvas.restore();
      } else {
        paintTrunk(canvas, pass, 0, size.height);
        paintLanes(canvas, size, c.lanes, laneStyle, centerY);
      }
      // 바깥의 다른 접힌 선형으로 가는 줄기는 이 선형 칸(nodeX) 왼쪽을 그대로 지나간다
      if (decor?.stem case final stem?) {
        final x = padded ? sx - foldTextShift : sx;
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), _p(stem.color, foldWidth));
      }
      // 분기 줄기(stemX)를 따라 내려와 이 역 원으로 꺾여 든다. 원이 끝을 덮는다
      if (decor?.enter case final e?) {
        final y = centerY;
        final path = e.up
            ? (Path()
              ..moveTo(sx, size.height)
              ..lineTo(sx, y + r)
              ..arcToPoint(Offset(sx + r, y), radius: const Radius.circular(r))
              ..lineTo(qx, y))
            : (Path()
              ..moveTo(sx, 0)
              ..lineTo(sx, y - r)
              ..arcToPoint(Offset(sx + r, y), radius: const Radius.circular(r), clockwise: false)
              ..lineTo(qx, y));
        canvas.drawPath(path, _p(e.color, foldWidth));
      }
      canvas.save();
      canvas.translate(padded ? foldShift - foldTextShift : foldShift, 0);
      inner.paint(canvas, size);
      canvas.restore();
      return;
    }
    // 접힌 선형 장식(옆을 지나는 선·돌아오는 곡선·「]」 곡선)은 역 줄 그림보다 먼저 그린다. 끝이 역 노드 아래로 들어가 노드가 덮는다
    final dd = decor;
    if (dd == null) {
      inner.paint(canvas, size);
      return;
    }
    final y = centerY;
    // 분기 줄기를 따라 내려온 돌아오는 선형이 이 줄 위쪽에서 선형 칸으로 비켜 서고 그대로 지나간다
    if (dd.enter case final e?) {
      const j = 2 * r;
      final path = e.up
          ? (Path()
            ..moveTo(sx, size.height)
            ..lineTo(sx, size.height - j + r)
            ..arcToPoint(Offset(sx + r, size.height - j), radius: const Radius.circular(r))
            ..lineTo(qx - r, size.height - j)
            ..arcToPoint(Offset(qx, size.height - j - r), radius: const Radius.circular(r), clockwise: false)
            ..lineTo(qx, 0))
          : (Path()
            ..moveTo(sx, 0)
            ..lineTo(sx, j - r)
            ..arcToPoint(const Offset(sx + r, j), radius: const Radius.circular(r), clockwise: false)
            ..lineTo(qx - r, j)
            ..arcToPoint(const Offset(qx, j + r), radius: const Radius.circular(r))
            ..lineTo(qx, size.height));
      canvas.drawPath(path, _p(e.color, foldWidth));
    }
    if (dd.pass case final color?) {
      final by = branchY;
      if (by == null) {
        canvas.drawLine(
          const Offset(qx, 0),
          Offset(qx, size.height),
          _p(color, foldWidth),
        );
      } else {
        // 분기 원 근처 몇 픽셀은 흐려진다
        canvas.drawLine(
          const Offset(qx, 0),
          Offset(qx, by - 16),
          _p(color, foldWidth),
        );
        _fade(canvas, Offset(qx, by - 16), Offset(qx, by - 7), color);
        _fade(canvas, Offset(qx, by + 16), Offset(qx, by + 7), color);
        canvas.drawLine(
          Offset(qx, by + 16),
          Offset(qx, size.height),
          _p(color, foldWidth),
        );
      }
    }
    if (dd.rejoin case final color?) {
      final path = Path()
        ..moveTo(qx, 0)
        ..lineTo(qx, y - r)
        ..arcToPoint(Offset(qx - r, y), radius: const Radius.circular(r))
        ..lineTo(tx, y);
      canvas.drawPath(path, _p(color, foldWidth));
    }
    if (dd.single case final s?) {
      final path = Path()
        ..moveTo(tx, y)
        ..lineTo(qx - r, y)
        ..arcToPoint(
          Offset(qx, s.up ? y - r : y + r),
          radius: const Radius.circular(r),
          clockwise: !s.up,
        )
        ..lineTo(qx, s.up ? 0 : size.height);
      canvas.drawPath(path, _p(s.color, foldWidth));
    }
    inner.paint(canvas, size);
  }

  /// [from]에서 진하게 시작해 [to]에서 사라진다. 선 방향을 따라 옅어진다
  void _fade(Canvas canvas, Offset from, Offset to, Color color) {
    final paint = _p(color, foldWidth)..shader = ui.Gradient.linear(from, to, [color, color.withValues(alpha: 0)]);
    canvas.drawLine(from, to, paint);
  }

  @override
  bool shouldRepaint(covariant FoldPainter old) => true;
}

/// 접힌 줄 그림 정보를 아래 타일에 건넨다
class FoldView extends InheritedWidget {
  const FoldView({super.key, required this.layout, required super.child});

  final FoldLayout layout;

  static FoldLayout? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<FoldView>()?.layout;

  @override
  bool updateShouldNotify(FoldView old) => !identical(old.layout, layout);
}

/// 이 줄이 접힌 선형 안의 줄인가. 그렇다면 분기·끝 이어짐의 폭을 줄여 그린다([FoldAware.compact]).
/// 타일이 그림판을 지을 때 넘기고, [foldPaint]가 같은 값으로 접힌 선형 칸으로 옮긴다.
bool foldCompact(BuildContext context, SelectorLine line) => FoldView.of(context)?.ctx[line] != null;

/// 타일의 그림판을 접힌 선형 칸으로 옮기거나 본선 줄 위 장식을 더한다. 해당 없으면 그대로다
CustomPainter foldPaint(
  BuildContext context,
  SelectorLine line,
  CustomPainter painter, {
  double centerY = 24,
  double? branchY,
}) {
  final layout = FoldView.of(context);
  if (layout == null) return painter;
  final c = layout.ctx[line];
  final d = layout.decor[line];
  if (c == null && d == null) return painter;
  return FoldPainter(
    painter,
    ctx: c,
    decor: d,
    centerY: centerY,
    branchY: branchY,
    padded: c != null && foldPadded(line),
    laneStyle: c == null ? null : laneStyleOf(context.tokens),
  );
}

/// 접힌 선형 안에서 글자까지 통째로 옮기는 줄
/// 안내 상자는 옮기지 않는다(목업과 같다: 본선 안내 상자와 같은 자리)
bool foldPadded(SelectorLine line) => line is BranchLine || line is EndLine;

/// 접힌 줄 머리나 바깥 접힌 선형으로 가는 붙는 역의 어깨 곡선 색. 해당 없으면 null.
/// [picked]면 고른 구간일 때만이다: 분기 줄기와 함께 쓰는 어깨의 색은 분기 줄이 정하고 고른 구간만 덮는다
Color? foldShoulder(
  BuildContext context,
  SelectorLine line, {
  required bool up,
  bool picked = false,
}) {
  final decor = FoldView.of(context)?.decor[line];
  final stem = up ? decor?.shoulderUp : decor?.shoulderDown;
  return stem != null && (!picked || stem.picked) ? stem.color : null;
}

/// 이 줄을 지나 바깥 접힌 선형으로 가는 줄기 ([FoldDecor.stem])
FoldStem? foldStemOf(BuildContext context, SelectorLine line) => FoldView.of(context)?.decor[line]?.stem;

/// 접힌 줄 머리 「▸ 기간 · 다음 역 › 마지막 역 · n역」. 누르면 펼치고 접는다 (DESIGN §8.3)
class FoldHeadTile extends ConsumerWidget {
  const FoldHeadTile({super.key, required this.line, required this.trunk, this.next, this.prev});

  final FoldLine line;
  final TrunkPiece? trunk;
  final SelectorLine? next;
  final SelectorLine? prev;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final layout = FoldView.of(context);
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final state = ref.watch(recordSessionProvider);
    final f = line.fold;
    final open = debugOpenAllFolds || (layout?.open.contains(foldKey(line)) ?? false);
    final rows = f.rows.rows;
    // 위로 붙으면 목록 아래쪽(붙는 역 쪽)이 다음 역이다
    final near = f.up ? rows.last : rows.first;
    final far = f.up ? rows.first : rows.last;
    final t = context.t.session;
    final label = [
      if (f.period.isNotEmpty) f.period,
      '${state.nameOf(near.node)} › ${state.nameOf(far.node)}',
    ].join('  ');
    final centerY = foldHeadCenterY;
    final stem = foldHeadStem(line, f.up ? prev : next, layout, temporary: state.isTemporary);
    Color tone(bool gone) => gone ? tokens.selectorGone : tokens.lineUnridden;
    final own = _FoldTone(line, state, tokens);
    final outer = foldStemOf(context, line);
    // 머리를 지나 바깥 접힌 선형으로 가는 줄기와 이 선형의 줄기는 역에서 머리까지 한 선이다
    final stemColor = own.near.picked || (outer?.picked ?? false) ? tokens.lineRidden : tone(stem.stemGone);
    void onTap() => layout?.toggle(line);
    return TapSemantics(
      expanded: open,
      label: '$label, ${t.foldStops(n: rows.length)}',
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        child: CustomPaint(
          painter: _FoldHeadPainter(
            BranchPainter(
              goneColor: tokens.selectorGone,
              trunk: trunk,
              color: own.near.color,
              stem: stemColor,
              through: outer?.color ?? tone(stem.throughGone),
              background: tokens.surface,
              up: f.up,
              stacked: stem.stacked,
              centerY: centerY,
              lanes: line.lanes,
              laneStyle: laneStyleOf(tokens),
            ),
            color: (open ? own.near : own.whole).color,
            open: open,
            rejoins: f.rejoin != null,
            up: f.up,
            centerY: centerY,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
            padding: const EdgeInsets.fromLTRB(SelectorRuler.textX, 12, 12, 12),
            child: Text.rich(
              TextSpan(
                children: [
                  WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: Icon(
                      open ? Icons.arrow_drop_down : Icons.arrow_right,
                      size: 18,
                      color: tokens.textMuted,
                    ),
                  ),
                  // 접힌 줄 「… 진야마치 2/역」처럼 수와 단위가 갈리거나 마지막 줄에 한 글자만 남지 않게 묶는다 (F3·F4 2026-12-07)
                  TextSpan(
                    text: noWidow(label),
                    style: text.bodyMedium?.copyWith(color: tokens.textMuted),
                  ),
                  TextSpan(
                    text: '  ${noWidow(t.foldStops(n: rows.length))}',
                    style: text.bodySmall?.copyWith(color: tokens.textClosed),
                  ),
                ],
              ),
            ),
          ),
          ),
        ),
      ),
    );
  }
}

/// 접힌 줄 머리의 분기 줄기. [outer]는 머리 바깥(아래로 붙으면 다음, 위로 붙으면 앞) 줄이다.
/// 같은 쪽 바깥에 같은 역·같은 방향의 분기·끝 이어짐 줄이 더 있을 때만 줄기를 잇는다([stacked]). 접힌 선형 안의 줄은 따지지 않는다.
/// 다른 역에 붙은 줄(아래 역 新得에 위로 붙는 石勝線)이 바로 다음에 와도 이으면, 머리 아래로 막대가 끊긴 채 남았다 (根室本線 落合, 기기 순회 2026-11-26).
/// 머리를 지나 바깥 줄로 가는 줄기([throughGone])는 바깥 줄이 모두 폐선이면 흐리고, 역에서 머리까지 오는 줄기([stemGone])는
/// 접힌 선형이나 바깥 줄이 살아 있으면 현행색이다. 분기 줄([BranchLine.stemGone]·[BranchLine.throughGone])과 같은 규칙이다.
/// 바깥에 같은 역의 다른 접힌 선형이 있으면([FoldDecor.stem]) 그리로 가는 줄기도 잇는다
({bool stacked, bool stemGone, bool throughGone}) foldHeadStem(FoldLine line, SelectorLine? outer, FoldLayout? layout, {required bool temporary}) {
  final f = line.fold;
  final sameAnchor = switch (outer) {
    // 역 아닌 곳의 분기(midway)는 줄기에서 바로 갈라져 이 줄기를 잇지 않는다
    BranchLine(:final at, :final up, :final item) => at.seq == f.anchor && up == f.up && !item.link.midway,
    EndLine(:final at, :final up) => at.seq == f.anchor && up == f.up,
    _ => false,
  };
  final beside = sameAnchor && !(layout?.ctx.containsKey(outer) ?? false);
  final past = layout?.decor[line]?.stem;
  final outerGone = !beside ||
      switch (outer) {
        BranchLine(:final stemGone) => stemGone,
        EndLine(:final items) => !temporary && items.every((item) => item.gone),
        _ => true,
      };
  final gone = outerGone && !(past?.live ?? false);
  return (stacked: beside || past != null, stemGone: !line.live && gone, throughGone: gone);
}

/// 머리 그림: 분기와 같은 곡선과 원에, 펼쳤거나 본선으로 돌아오면 원에서 선형 쪽으로 줄기가 이어진다
class _FoldHeadPainter extends CustomPainter {
  _FoldHeadPainter(
    this.branch, {
    required this.color,
    required this.open,
    required this.rejoins,
    required this.up,
    required this.centerY,
  });

  final BranchPainter branch;
  final Color color;
  final bool open;
  final bool rejoins;
  final bool up;
  final double centerY;

  @override
  void paint(Canvas canvas, Size size) {
    branch.paint(canvas, size);
    if (!open && !rejoins) return;
    const qx = SelectorRuler.nodeX;
    final paint = Paint()
      ..color = color
      ..strokeWidth = foldWidth
      ..style = PaintingStyle.stroke;
    if (up) {
      canvas.drawLine(const Offset(qx, 0), Offset(qx, centerY - 5), paint);
    } else {
      canvas.drawLine(Offset(qx, centerY + 5), Offset(qx, size.height), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _FoldHeadPainter old) => true;
}

/// 접힌 선형 괄호의 세로선 자리: 본선 줄기와 접힌 선형 사이 (목업 88). 옮긴 그림판 안의 값이다
const double foldBracketX = 88 - foldShift;

/// 접힌 선형의 괄호 토막을 그린다 (DESIGN §8.3). 괄호가 붙는 역(머리)·돌아오는 역까지 걸치면 그 줄에서 갈고리로 끝난다
class FoldBracketOverlay extends CustomPainter {
  const FoldBracketOverlay(this.pieces, {this.nodeY, this.reach = 6});

  final List<BracketPiece> pieces;
  final double? nodeY;
  final double reach;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(foldShift, 0);
    paintBrackets(canvas, size, pieces, nodeY: nodeY, nodeReach: reach, bx: foldBracketX);
    canvas.restore();
  }

  @override
  bool shouldRepaint(FoldBracketOverlay old) => true;
}

/// 접힌 줄 머리의 원 높이. 줄이 한 줄이면 가운데다. 글이 접혀 줄이 높아져도 원은 첫 줄에 선다(글자 배율 상한에서도 첫 줄
/// 가운데가 이보다 낮지 않다). 머리 타일과 괄호 갈고리([foldBrackets])가 함께 쓴다.
const double foldHeadCenterY = 24;

/// 접힌 선형마다 괄호 토막을 목록 줄에 나눈다. 괄호 끝이 붙는 역이면 머리 줄, 돌아오는 역이면 그 본선 역 줄에서 끝난다.
///
/// 갈고리가 걸리는 높이는 줄을 그리는 쪽의 값을 받는다: 머리는 [headY]([foldHeadCenterY]), 역 줄은 [stopNode]([stopRowGeometry]).
/// 여기에 숫자로 따로 적으면 줄 높이가 바뀔 때 갈고리만 옛 자리에 남는다 (9회차 4차 점검 R4B-10)
Map<SelectorLine, ({List<BracketPiece> pieces, double? nodeY, double reach})> foldBrackets(
  List<SelectorLine> shown,
  List<SelectorLine> lines,
  Color Function(NoticeKind kind) colorOf, {
  required double headY,
  required ({double centerY, bool big}) Function(StopLine line) stopNode,
}) {
  final out = LinkedHashMap<SelectorLine, List<BracketPiece>>.identity();
  for (final fold in lines.whereType<FoldLine>()) {
    for (final notice in fold.lines.whereType<NoticeLine>()) {
      int at(BracketAnchor a) => a.seq == fold.fold.anchor
          ? shown.indexWhere((l) => identical(l, fold))
          : shown.indexWhere((l) => l is StopLine && l.row.seq == a.seq);
      final top = at(notice.top), bottom = at(notice.bottom);
      if (top < 0 || bottom <= top) continue;
      for (var i = top; i <= bottom; i++) {
        (out[shown[i]] ??= []).add(BracketPiece(color: colorOf(notice.kind), start: i == top, end: i == bottom));
      }
    }
  }
  return {
    for (final MapEntry(key: line, value: pieces) in out.entries)
      line: switch (line) {
        // 괄호는 머리의 원 가장자리(반지름 5)에서 시작하고 끝난다
        FoldLine() => (pieces: pieces, nodeY: pieces.any((p) => p.start) ? headY + 5 : headY - 5, reach: 6.0),
        // 역 줄은 원 높이에 걸고, 큰 원(영업 역 크기)이면 그만큼 물러선다
        final StopLine stop => () {
            final node = stopNode(stop);
            return (pieces: pieces, nodeY: node.centerY, reach: node.big ? 11.0 : 6.5);
          }(),
        _ => (pieces: pieces, nodeY: null, reach: 6.0),
      },
  };
}
