import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/bootstrap.dart' show PackWorld;
import 'package:noriori/app/session_providers.dart' show nameLanguages;
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/theme/tokens.dart';
import 'package:noriori/features/record/controller/record_session_controller.dart';
import 'package:noriori/features/record/ui/fold_view.dart';
import 'package:noriori/features/record/ui/session_lines.dart';
import 'package:noriori/features/record/ui/session_painters.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

// 접힌 선형 안 분기·끝 이어짐 줄은 주인 역(at)과 떨어지지 않는다 (13회차 실기기: 東北本線 西千曳의 南部縦貫鉄道 분기가 千曳 위로 꽂혔다).
// 판이 있어야 도는 시험은 실제 판으로 돈다.
final _skip = File('assets/pack/manifest.json').existsSync() ? null : '팩이 없다';

final class _FileAssets implements PackAssets {
  @override
  Future<String> manifestText() => File('assets/pack/manifest.json').readAsString();

  @override
  Future<String?> signatureText() async => null;

  @override
  Future<Uint8List> fileBytes(String name) => File('assets/pack/$name').readAsBytes();
}

const _today = '2026-11-11';

SelectorRow _row(int seq, {double? km}) =>
    SelectorRow(seq: seq, node: 'n$seq', state: StopState.closed, selectable: false, kmCum: km, links: const []);

StopLine _stop(SelectorRow row) => StopLine(index: row.seq, row: row, transfers: const [], branchUp: false, branchDown: false, small: false);

EndLine _end(SelectorRow at, {required bool up}) => EndLine(gap: at.seq, at: at, items: const [], up: up);

/// 접힌 선형 안 줄마다 주인 역 줄을 찾아, 그 사이에 다른 역 줄이 끼었으면 적는다
List<String> _broken(List<SelectorLine> shown, Map<SelectorLine, FoldCtx> ctx, String Function(int seq) name) {
  final out = <String>[];
  for (var i = 0; i < shown.length; i++) {
    final line = shown[i];
    final (SelectorRow at, bool up) = switch (line) {
      BranchLine(:final at, :final up) => (at, up),
      EndLine(:final at, :final up) => (at, up),
      _ => (_row(-1), false),
    };
    if (at.seq < 0) continue;
    final fold = ctx[line]?.fold;
    // 주인 역: 같은 칸(접힌 선형이면 같은 선형, 본선이면 본선)의 at 역 줄 중 가장 가까운 것
    bool sameLane(SelectorLine other) => identical(ctx[other]?.fold, fold);
    int? owner;
    for (var j = 0; j < shown.length; j++) {
      final other = shown[j];
      if (other is! StopLine || other.row.seq != at.seq || !sameLane(other)) continue;
      if (owner == null || (j - i).abs() < (owner - i).abs()) owner = j;
    }
    if (owner == null) continue; // 붙는 역·돌아오는 역의 줄은 본선에 있다(foldInner가 뺀다)
    final (lo, hi) = owner < i ? (owner, i) : (i, owner);
    // 사이에 끼어든 역은 접힌 선형이든 본선이든 모두 센다. 돌아오지 않는 접힌 선형도 붙는 역의 같은 쪽 분기 줄 바깥에 놓여
    // 펼쳐도 분기와 역 사이를 가르지 않는다 (13회차, withFolds)
    final between = [
      for (var k = lo + 1; k < hi; k++)
        if (shown[k] case final StopLine s) name(s.row.seq),
    ];
    if (between.isNotEmpty) out.add('${name(at.seq)} ${up ? '위' : '아래'} ${line.runtimeType}: 사이에 $between');
  }
  return out;
}

/// 붙는 역의 같은 쪽 분기 줄(역 아닌 곳의 분기는 빼고)
bool _sibling(SelectorLine line, int anchor, bool up) =>
    line is BranchLine && line.at.seq == anchor && line.up == up && !line.item.link.midway;

/// 접힌 줄 자리 (withFolds): 붙는 역과 접힌 줄 사이에는 그 역의 같은 쪽 분기 줄(과 같은 역의 다른 접힌 줄)만 있고, 접힌 줄 바깥에는 그 분기 줄이 없다
List<String> _placement(List<SelectorLine> lines) {
  final out = <String>[];
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (line is! FoldLine) continue;
    final f = line.fold;
    final a = lines.indexWhere((l) => l is StopLine && l.row.seq == f.anchor);
    bool sameFold(SelectorLine l) => l is FoldLine && l.fold.anchor == f.anchor && l.fold.up == f.up;
    final between = f.up ? lines.sublist(i + 1, a) : lines.sublist(a + 1, i);
    if (a < 0 || between.any((l) => !_sibling(l, f.anchor, f.up) && !sameFold(l))) {
      out.add('${f.anchor} ${f.up ? '위' : '아래'}: 붙는 역과 접힌 줄 사이 ${[for (final l in between) l.runtimeType]}');
      continue;
    }
    var k = i;
    while (k >= 0 && k < lines.length && sameFold(lines[k])) {
      k += f.up ? -1 : 1;
    }
    if (k >= 0 && k < lines.length && _sibling(lines[k], f.anchor, f.up)) out.add('${f.anchor} ${f.up ? '위' : '아래'}: 접힌 줄 바깥에 분기 줄');
  }
  return out;
}

/// 분기 줄 바깥에 놓인 접힌 줄로 가는 분기 줄기(stemX)가 붙는 역부터 머리(역 하나뿐이면 꺾여 드는 줄)까지 끊기지 않고 색이 맞는가.
/// 그 사이 분기 줄에는 nodeX를 지나가는 선이 없다. 분기 줄이 없는 접힌 줄은 전처럼 붙는 역에서 바로 꺾인다
List<String> _stems(List<SelectorLine> lines, FoldLayout laid, {required bool temporary}) {
  final out = <String>[];
  final shown = laid.lines;
  for (final fold in lines.whereType<FoldLine>()) {
    final f = fold.fold;
    final a = shown.indexWhere((l) => l is StopLine && l.row.seq == f.anchor && !laid.ctx.containsKey(l));
    final stop = shown[a] as StopLine;
    final step = f.up ? -1 : 1;
    var e = a + step;
    final siblings = <BranchLine>[];
    while (e >= 0 && e < shown.length && _sibling(shown[e], f.anchor, f.up)) {
      siblings.add(shown[e] as BranchLine);
      e += step;
    }
    final where = '${f.anchor} ${f.up ? '위' : '아래'}';
    if (siblings.isEmpty) {
      // 분기 줄이 없으면 전과 같다: 머리는 붙는 역 바로 곁이고, 역 하나뿐이면 붙는 역에서 꺾여 나간다
      if (!f.single && !identical(shown[a + step], fold)) out.add('$where: 머리가 붙는 역 곁이 아니다');
      if (f.single && laid.decor[stop]?.single == null) out.add('$where: 역 하나뿐인 선형이 붙는 역에서 꺾이지 않는다');
      if (laid.decor.values.any((d) => d.enter != null && identical(d, laid.decor[shown[a + step]]))) out.add('$where: 분기 줄 없이 꺾여 든다');
      continue;
    }
    for (final b in siblings) {
      if (laid.decor[b]?.pass != null || laid.decor[b]?.enter != null) out.add('$where: 분기 줄을 지나가는 접힌 선형 선');
    }
    if (f.single && laid.decor[stop]?.single != null) out.add('$where: 붙는 역에서 nodeX로 꺾여 분기 원을 꿰뚫는다');
    // 줄기의 폐선 여부를 따라간다. null이면 줄기가 없다
    final sh = f.up ? laid.decor[stop]?.shoulderUp : laid.decor[stop]?.shoulderDown;
    bool? prev = (f.up ? stop.branchUp : stop.branchDown)
        ? (f.up ? stop.branchUpGone : stop.branchDownGone)
        : (sh != null ? !fold.live : null);
    for (final b in siblings) {
      final top = b.parallel ? b.stemPast : b.stemGone;
      if (prev == null || top != prev) out.add('$where: 분기 줄 위 줄기 $prev → $top');
      prev = b.parallel ? b.stemPast : (b.stacked ? b.throughGone : null);
    }
    final entry = e >= 0 && e < shown.length ? shown[e] : null;
    if (!f.single) {
      if (!identical(entry, fold)) {
        out.add('$where: 분기 줄 바로 바깥이 머리가 아니다 (${entry.runtimeType})');
        continue;
      }
      final head = foldHeadStem(fold, e + step >= 0 && e + step < shown.length ? shown[e + step] : null, laid, temporary: temporary);
      if (head.stemGone != prev) out.add('$where: 머리 줄기 $prev → ${head.stemGone}');
    } else {
      final enter = laid.decor[entry]?.enter;
      if (enter == null || enter.up != f.up) {
        out.add('$where: 분기 줄 바로 바깥 줄에서 꺾여 들지 않는다 (${entry.runtimeType})');
        continue;
      }
      if (!fold.live != prev) out.add('$where: 꺾여 드는 줄기 $prev → ${!fold.live}');
      // 꺾여 드는 줄이 그 선형의 역이면 붙는 역에서 오는 nodeX 토막을 긋지 않는다
      if (laid.ctx[entry] case final c? when identical(c.fold, fold)) {
        final rows = (f.frame ?? f.rows).rows;
        final at = rows.indexWhere((row) => row.seq == f.anchor);
        if (c.trunk.gap(f.up ? at - 1 : at) != null) out.add('$where: 붙는 역에서 오는 nodeX 토막');
      }
    }
  }
  return out;
}

/// 접힌 선형의 선이 이웃한 줄 사이에서 끊긴 자리. 선형 칸(nodeX)은 위 줄 아래 끝과 아래 줄 위 끝이 같아야 하고,
/// 바깥 선형으로 가는 줄기(stemX)는 붙는 역부터 머리나 꺾여 드는 줄까지 줄마다 있어야 한다
List<String> _foldBreaks(FoldLayout laid) {
  final shown = laid.lines;
  SelectorLine? at(int i) => i >= 0 && i < shown.length ? shown[i] : null;
  // 줄의 위 끝([up]이면)·아래 끝에 선형 칸의 선이 닿는가
  bool lane(int i, {required bool up}) {
    final line = shown[i];
    final d = laid.decor[line];
    if (laid.ctx[line] case final c?) {
      final ends = c.trunk.ends(line, prev: at(i - 1), next: at(i + 1));
      return (up ? ends.above : ends.below) != null;
    }
    if (line is FoldLine) return line.fold.up == up && (laid.open.contains(foldKey(line)) || line.fold.rejoin != null);
    if (d == null) return false;
    return d.pass != null || (up && d.rejoin != null) || d.single?.up == up || d.enter?.up == up;
  }

  // 줄의 위 끝·아래 끝에 바깥 선형으로 가는 줄기가 닿는가. [asks]면 이웃 줄이 이어 주어야 하는 것만 본다(분기 줄끼리는 [_stems]가 본다)
  bool stem(int i, {required bool up, bool asks = false}) {
    final line = at(i);
    if (line == null) return false;
    final d = laid.decor[line];
    if (d?.stem != null || (d?.enter != null && d!.enter!.up != up)) return true;
    if (asks) return false;
    if (up ? d?.shoulderUp != null : d?.shoulderDown != null) return true;
    if (laid.ctx.containsKey(line)) return false;
    return line is FoldLine || line is BranchLine;
  }

  return [
    for (var i = 0; i + 1 < shown.length; i++) ...[
      if (lane(i, up: false) != lane(i + 1, up: true)) '$i ${shown[i].runtimeType} → ${shown[i + 1].runtimeType}: 선형 칸',
      if (stem(i + 1, up: true, asks: true) && !stem(i, up: false)) '$i ${shown[i].runtimeType} → ${shown[i + 1].runtimeType}: 줄기가 위에서 오지 않는다',
      if (stem(i, up: false, asks: true) && !stem(i + 1, up: true)) '$i ${shown[i].runtimeType} → ${shown[i + 1].runtimeType}: 줄기가 아래로 이어지지 않는다',
    ],
  ];
}

/// 본선 줄기(trunkX)가 이웃한 줄 사이에서 끊긴 자리. 접힌 선형 안 줄은 그 아래로 지나가는 본선 칸이다
List<String> _trunkBreaks(FoldLayout laid, TrunkStyle main) {
  final shown = laid.lines;
  ({TrunkPiece? above, TrunkPiece? below}) ends(int i) {
    final line = shown[i];
    if (laid.ctx[line] case final c?) return (above: c.mainPass, below: c.mainPass);
    return main.ends(line, prev: i > 0 ? shown[i - 1] : null, next: i + 1 < shown.length ? shown[i + 1] : null);
  }

  return [
    for (var i = 0; i + 1 < shown.length; i++)
      if ((ends(i).below != null) != (ends(i + 1).above != null)) '$i ${shown[i].runtimeType} → ${shown[i + 1].runtimeType}',
  ];
}

void main() {
  group('주인 역 묶음', () {
    test('위쪽 분기는 앞에 역이 없어도 자기 역과 한 묶음이다', () {
      final a = _row(1, km: 10), b = _row(2, km: 12);
      final upB = _end(b, up: true);
      final downA = _end(a, up: false);
      final notice = const NoticeLine(kind: NoticeKind.closed, top: BracketAnchor(seq: 1), bottom: BracketAnchor(seq: 2));
      final groups = foldGroups([upB, _stop(b), _end(b, up: false)]);
      expect(groups, hasLength(1));
      expect(groups.single.whereType<StopLine>().single.row.seq, 2);
      final two = foldGroups([notice, _stop(a), downA, upB, _stop(b)]);
      expect(two.map((g) => g.length), [3, 2], reason: '앞 역이 없는 안내는 다음 역을, 아래 분기는 자기 역을 따른다');
      expect(two[1].first, same(upB));
      expect(foldGroups(const []), isEmpty);
    });
  });

  group('같은 역·같은 쪽의 여러 접힌 선형', () {
    final tokens = appTheme(Brightness.light).extension<AppTokens>()!;
    RouteRows rowsOf(List<SelectorRow> rows) => RouteRows(
          routeId: 'r',
          rows: rows,
          openGaps: List.filled(rows.length - 1, false),
          sectionGaps: List.filled(rows.length - 1, false),
          sectionEnds: const [],
        );
    // 본선 a(0)–b(1)–c(2). 선형은 a에서 갈라진다. [inner]는 역 순번들이고 [rejoin]이면 c로 돌아온다
    final main = [_row(0, km: 0), _row(1, km: 3), _row(2, km: 5)];
    FoldLine fold(List<int> inner, {bool rejoin = false, bool up = false}) {
      final own = [for (final seq in inner) _row(seq, km: 1)];
      final frame = up ? [...own, main[0]] : [main[0], ...own, if (rejoin) main[2]];
      return FoldLine(
        at: main[0],
        fold: StitchFold(anchor: 0, up: up, rows: rowsOf(own), frame: rowsOf(frame), period: '', count: own.length, rejoin: rejoin ? 2 : null),
        lines: [
          for (final row in own)
            StopLine(index: frame.indexOf(row), row: row, transfers: const [], branchUp: false, branchDown: false, small: false),
        ],
      );
    }

    FoldLayout laidOut(List<FoldLine> folds, {required bool open, PickedPath? path}) {
      final ups = [for (final f in folds) if (f.fold.up) f], downs = [for (final f in folds) if (!f.fold.up) f];
      final lines = <SelectorLine>[...ups, _stop(main[0]), ...downs, _stop(main[1]), _stop(main[2])];
      final state = RecordSessionState(floorDate: '1950-01-01', visible: main, lines: lines, path: path);
      return layoutFolds(lines, open ? {for (final f in folds) foldKey(f)} : {}, TrunkStyle(state, const [], tokens), state, tokens, toggle: (_) {});
    }

    for (final (name, folds) in [
      ('역 하나 + 돌아오는 역 하나', [fold([10]), fold([20], rejoin: true)]),
      ('돌아오는 역 하나 + 역 하나', [fold([10], rejoin: true), fold([20])]),
      ('역 여럿 + 역 여럿', [fold([10, 11]), fold([20, 21])]),
      ('역 여럿 + 돌아오는 역 하나', [fold([10, 11]), fold([20], rejoin: true)]),
      ('역 하나 + 역 여럿', [fold([10]), fold([20, 21, 22])]),
      ('셋', [fold([10]), fold([20, 21]), fold([30])]),
      ('위로 붙은 둘', [fold([10, 11], up: true), fold([20], up: true)]),
      ('위로 붙은 역 하나 둘', [fold([10], up: true), fold([20], up: true)]),
    ]) {
      test('$name: 바깥 선형의 선이 안쪽 선형의 줄을 지나 끊기지 않고 이어진다', () {
        for (final open in [true, false]) {
          final laid = laidOut(folds, open: open);
          expect(_foldBreaks(laid), isEmpty, reason: '$open');
          for (final f in folds.where((f) => f.fold.single)) {
            final own = laid.lines.firstWhere((l) => identical(laid.ctx[l]?.fold, f));
            expect(laid.ctx[own]!.trunk.gap(f.fold.up ? f.fold.count - 1 : 0) == null, laid.decor[own]?.enter != null,
                reason: '붙는 역에서 오는 칸은 선형 칸이나 꺾여 드는 줄기 가운데 하나로만 긋는다');
          }
        }
      });
    }

    test('고른 구간에 드는 접힌 선형은 붙는 역부터 돌아오는 역까지 탑승 색이고, 고르지 않은 선형은 제 색이다', () {
      final a = fold([10]), b = fold([20], rejoin: true);
      Color? own(FoldLayout laid, FoldLine f, int gap) => laid.ctx[laid.lines.firstWhere((l) => identical(laid.ctx[l]?.fold, f))]!.trunk.gap(gap)?.color;
      final path = const PickedPath(stops: {0, 20, 2}, below: {}, folds: {10: [false], 20: [true, true]});
      final laid = laidOut([a, b], open: true, path: path);
      final anchor = laid.lines.firstWhere((l) => l is StopLine && l.row.seq == 0), end = laid.lines.last;
      final inner = laid.lines.firstWhere((l) => identical(laid.ctx[l]?.fold, a)), outer = laid.lines.firstWhere((l) => identical(laid.ctx[l]?.fold, b));
      expect(laid.decor[anchor]!.shoulderDown!.color, tokens.lineRidden);
      expect(laid.decor[anchor]!.single!.color, tokens.selectorGone, reason: '고르지 않은 안쪽 선형');
      expect(laid.decor[inner]!.stem!.color, tokens.lineRidden);
      expect(laid.decor[outer]!.enter!.color, tokens.lineRidden);
      expect(own(laid, b, 1), tokens.lineRidden);
      expect(laid.decor[end]!.rejoin, tokens.lineRidden);
      // 붙는 역에서 그 역까지만 고르면 돌아오는 쪽은 제 색이다
      final half = laidOut([a, b], open: true, path: const PickedPath(stops: {0, 20}, below: {}, folds: {10: [false], 20: [true, false]}));
      expect(half.decor[half.lines.firstWhere((l) => identical(half.ctx[l]?.fold, b))]!.enter!.color, tokens.lineRidden);
      expect(own(half, b, 1), tokens.selectorGone);
      expect(half.decor[half.lines.last]!.rejoin, tokens.selectorGone);
    });
  });

  group('실제 판', skip: _skip, () {
    late PackWorld world;
    late PackReader reader;
    late AppTokens tokens;

    setUpAll(() async {
      final dir = Directory.systemTemp.createTempSync('fold_owner');
      PackWorld? found;
      final outcome = await ColdStart(
        paths: StorePaths(dir),
        assets: _FileAssets(),
        appBuild: 17,
        connect: openDirect,
        interpreter: (db) async {
          final network = Network(await NetworkReader(db).read());
          found = PackWorld(network: network, books: {
            AppLocale.ja: await PackReader(db, languages: nameLanguages(AppLocale.ja)).nameBook(),
          });
          return RideInterpreter(network);
        },
        now: () => DateTime.now().millisecondsSinceEpoch,
      ).run();
      world = found!;
      reader = PackReader((outcome as StartReady).session.db, languages: nameLanguages(AppLocale.ja));
      tokens = appTheme(Brightness.light).extension<AppTokens>()!;
    });

    Future<RecordSessionState> screenOf(String lineId, String? date) async {
      final network = world.network;
      final span = date == null ? null : normalizeRideDate(DateSpan.parse(date), floor: network.floorDate);
      final screen = await SessionScreenBuilder(network, reader, DisplayRules(network, today: _today))
          .build(lineId, date: span, options: const DisplayOptions());
      return RecordSessionState(floorDate: network.floorDate, lineId: lineId, lines: screen.lines, rows: screen.rows, visible: screen.visible);
    }

    /// 접힌 줄을 모두 펴거나([open]) 모두 접은 목록
    FoldLayout laidOut(RecordSessionState state, {required bool open}) => layoutFolds(
          state.lines,
          open ? {for (final l in state.lines) if (l is FoldLine) foldKey(l)} : <String>{},
          TrunkStyle(state, const [], tokens),
          state,
          tokens,
          toggle: (_) {},
        );

    Future<(FoldLayout, RecordSessionState)> layout(String lineId, String? date) async {
      final state = await screenOf(lineId, date);
      return (laidOut(state, open: true), state);
    }

    String lineNamed(String name) => ({for (final route in world.network.routes.values) route.lineId}.toList()..sort())
        .firstWhere((id) => (world.books[AppLocale.ja]!.lines[id] ?? '') == name);

    test('東北本線 西千曳: 千曳 → 南部縦貫 분기 → 西千曳 → 野辺地', () async {
      final lineId = lineNamed('東北本線');
      for (final date in ['1965-06-01', null]) {
        final (laid, state) = await layout(lineId, date);
        final names = await reader.nodeNames({for (final l in laid.lines) if (l is StopLine) l.row.node}, lineId: lineId);
        String label(SelectorLine l) => switch (l) {
              StopLine(:final row) => names[row.node] ?? row.node,
              BranchLine(:final at) => '분기@${names[at.node] ?? at.node}',
              _ => '',
            };
        final seq = [for (final l in laid.lines) label(l)].where((s) => s.isNotEmpty).toList();
        final at = seq.indexOf('西千曳');
        expect(at, greaterThan(0), reason: '$date: 西千曳가 펼친 목록에 있다');
        final window = seq.sublist(seq.lastIndexOf('乙供', at), seq.indexOf('野辺地', at) + 1);
        final stops = window.where((s) => !s.startsWith('분기')).toList();
        expect(stops, ['乙供', '千曳', '西千曳', '野辺地'], reason: '$date: $window');
        // 西千曳의 분기 줄은 西千曳 바로 곁이다(사이에 다른 역이 없다)
        final branchAt = window.indexWhere((s) => s == '분기@西千曳');
        expect(branchAt, greaterThanOrEqualTo(0), reason: '$date: $window');
        final own = window.indexOf('西千曳');
        final between = window.sublist((branchAt < own ? branchAt : own) + 1, branchAt < own ? own : branchAt);
        expect(between.where((s) => !s.startsWith('분기')), isEmpty, reason: '$date: $window');
        expect(_broken(laid.lines, laid.ctx, (s) => '$s'), isEmpty, reason: '$date');
      }
    });

    // 붙는 역에 같은 쪽 분기 줄이 있는 접힌 선형 (13회차): 돌아오지 않는 세 노선과 돌아오는 두 노선
    // 豊橋鉄道 神明는 柳生橋支線의 선을 바로잡은 판(2026-12-31.2)부터 분기가 접힌 줄의 반대쪽이라 뺐다
    // 판 2026-12-31.4에서 名鉄 徹明町는 美濃町線이 忠節 지선 쪽과만 이어지는 것으로, 名古屋市電 高辻는 八熊東線이 雁道 쪽으로 갈리는 것으로 바로잡혀 뺐다
    for (final (name, date, at) in [
      ('越後線', null, '関屋'),
      ('越後線', '1965-06-01', '関屋'),
      ('信越本線', null, '上沼垂信号場'),
      ('信越本線', '1965-06-01', '上沼垂信号場'),
      ('石勝線', '1965-06-01', '新夕張'),
      ('予讃線', null, '坂出'),
    ]) {
      test('$name ${date ?? '날짜 모름'} $at: 접힌 줄은 분기 줄 바깥이고 펴도 접어도 분기가 역과 붙고 줄기가 이어진다', () async {
        final lineId = lineNamed(name);
        final state = await screenOf(lineId, date);
        final book = world.books[AppLocale.ja]!;
        final names = await reader.nodeNames({for (final l in state.lines) if (l is FoldLine) l.at.node}, lineId: lineId);
        final fold = state.lines.whereType<FoldLine>().firstWhere((l) => names[l.at.node] == at);
        final f = fold.fold;
        final siblings = [for (final l in state.lines) if (_sibling(l, f.anchor, f.up)) l as BranchLine];
        expect(siblings, isNotEmpty);
        expect(_placement(state.lines), isEmpty);
        for (final open in [true, false]) {
          final laid = laidOut(state, open: open);
          final shown = laid.lines;
          final a = shown.indexWhere((l) => l is StopLine && l.row.seq == f.anchor && !laid.ctx.containsKey(l));
          final step = f.up ? -1 : 1;
          // 붙는 역 → 같은 쪽 분기 줄 모두 → 머리(역 하나뿐이면 꺾여 드는 줄)
          for (final (k, b) in (f.up ? siblings.reversed : siblings).indexed) {
            expect(shown[a + step * (k + 1)], same(b), reason: '$open: 분기 줄이 붙는 역 바로 곁에 이어진다');
          }
          final e = a + step * (siblings.length + 1);
          if (f.single) {
            expect(laid.decor[shown[e]]?.enter, isNotNull, reason: '$open: 분기 줄 바로 바깥에서 꺾여 든다');
            expect(laid.decor[shown[a]]?.single, isNull, reason: '$open: 붙는 역에서 nodeX로 꺾지 않는다');
          } else {
            expect(shown[e], same(fold), reason: '$open: 머리는 분기 줄 바로 바깥이다');
          }
          // 돌아오지 않는 선형은 편 줄이 머리(없으면 분기 줄) 바로 바깥에 이어진다
          if (f.rejoin == null && (open || f.single)) {
            final inner = fold.lines;
            final start = f.single ? e : e + step;
            final got = f.up ? shown.sublist(start - inner.length + 1, start + 1) : shown.sublist(start, start + inner.length);
            expect(got, orderedEquals(inner), reason: '$open: 편 줄');
          }
          // 그 사이 분기 줄에는 접힌 선형 선이 지나가지 않는다
          for (final b in siblings) {
            expect(laid.decor[b]?.pass, isNull, reason: '$open: ${book.lines[b.item.link.otherLineId]}');
          }
          expect(_stems(state.lines, laid, temporary: state.isTemporary), isEmpty, reason: '$open');
          expect(_broken(shown, laid.ctx, (s) => '$s'), isEmpty, reason: '$open');
          expect(_trunkBreaks(laid, TrunkStyle(state, const [], tokens)), isEmpty, reason: '$open');
        }
      });
    }

    test('越後線 関屋: 関屋 → 信越本線 분기 → 白山（旧）, 분기 줄기를 따라 꺾여 든다', () async {
      final lineId = lineNamed('越後線');
      final state = await screenOf(lineId, null);
      final laid = laidOut(state, open: false);
      final names = await reader.nodeNames({for (final l in laid.lines) if (l is StopLine) l.row.node}, lineId: lineId);
      final book = world.books[AppLocale.ja]!;
      String label(SelectorLine l) => switch (l) {
            StopLine(:final row) => names[row.node] ?? row.node,
            BranchLine(:final item) => '분기:${book.lines[item.link.otherLineId]}',
            _ => l.runtimeType.toString(),
          };
      final seq = [for (final l in laid.lines) label(l)];
      final at = seq.indexOf('関屋');
      expect(seq.sublist(at, at + 3), ['関屋', '분기:信越本線', '白山（旧）']);
      final stop = laid.lines[at + 2];
      final fold = laid.ctx[stop]!;
      expect(laid.decor[stop]!.enter!.up, isFalse);
      // 붙는 역(関屋)에 닿는 선형 칸은 긋지 않는다(분기 줄을 건너뛴 nodeX 토막이 없다)
      expect(fold.trunk.gap(0), isNull);
      // 분기 줄은 줄기를 꺾여 드는 줄까지 잇는다
      final branch = laid.lines[at + 1] as BranchLine;
      expect(branch.stacked, isTrue);
      expect(branch.throughGone, !fold.fold.live);
      expect((laid.lines[at] as StopLine).branchDownGone, isFalse, reason: '날짜 모름에는 白山（旧）을 고를 수 있어 어깨가 현행색이다');
    });

    test('都電品川線: 北品川 → ~1933 폐지 안내 → 高輪南町 → 品川駅前 사이 본선 줄기가 끊기지 않는다', () async {
      final lineId = lineNamed('都電品川線');
      for (final date in [null, _today]) {
        final state = await screenOf(lineId, date);
        final laid = laidOut(state, open: true);
        final shown = laid.lines;
        final first = shown.indexWhere((l) => l is StopLine);
        // 첫 역 앞에 열람 전용 역 사이로 폐지 괄호 안내가 낀다
        final before = shown.sublist(0, first);
        expect(before.whereType<ArchiveLine>().length, greaterThanOrEqualTo(2), reason: '$date');
        expect(before.whereType<NoticeLine>(), isNotEmpty, reason: '$date');
        final style = TrunkStyle(state, const [], tokens);
        for (var i = 0; i <= first; i++) {
          final ends = style.ends(shown[i], prev: i > 0 ? shown[i - 1] : null, next: shown[i + 1]);
          // 맨 위 열람 전용 역만 위로 잇는 것이 없다
          if (i > 0) expect(ends.above, isNotNull, reason: '$date $i ${shown[i].runtimeType}');
          expect(ends.below, isNotNull, reason: '$date $i ${shown[i].runtimeType}');
        }
        expect(_trunkBreaks(laid, style), isEmpty, reason: '$date');
      }
    });

    // 모든 노선·여러 날짜의 화면을 한 번만 짓고 검사마다 결과를 나눠 본다
    ({int screens, int folds, int sibling, int stops, List<String> owner, List<String> placement, List<String> stems, List<String> trunk, List<String> tracks})? audited;
    Future<({int screens, int folds, int sibling, int stops, List<String> owner, List<String> placement, List<String> stems, List<String> trunk, List<String> tracks})> audit() async {
      if (audited case final done?) return done;
      final lines = {for (final route in world.network.routes.values) route.lineId}.toList()..sort();
      final watch = Stopwatch()..start();
      final owner = <String>[], placement = <String>[], stems = <String>[], trunk = <String>[], tracks = <String>[];
      var screens = 0, folds = 0, sibling = 0, stops = 0;
      for (final lineId in lines) {
        for (final date in [null, '1955-06-01', '1965-06-01', '1975-06-01', '1987-06-01', '2000-06-01', _today]) {
          final state = await screenOf(lineId, date);
          final where = '${world.books[AppLocale.ja]!.lines[lineId]} ${date ?? '날짜 모름'}';
          screens++;
          stops += state.lines.whereType<StopLine>().length;
          for (final open in [true, false]) {
            final laid = laidOut(state, open: open);
            final shape = open ? '편' : '접은';
            for (final b in _trunkBreaks(laid, TrunkStyle(state, const [], tokens))) {
              trunk.add('$where $shape: $b');
            }
            if (laid.ctx.isEmpty && !state.lines.any((l) => l is FoldLine)) continue;
            for (final b in _foldBreaks(laid)) {
              tracks.add('$where $shape: $b');
            }
            for (final b in _broken(laid.lines, laid.ctx, (s) => '$s')) {
              owner.add('$where $shape: $b');
            }
            for (final b in _stems(state.lines, laid, temporary: state.isTemporary)) {
              stems.add('$where $shape: $b');
            }
          }
          final foldLines = state.lines.whereType<FoldLine>().toList();
          if (foldLines.isEmpty) continue;
          folds++;
          sibling += foldLines.where((f) => state.lines.any((l) => _sibling(l, f.fold.anchor, f.fold.up))).length;
          for (final b in _placement(state.lines)) {
            placement.add('$where: $b');
          }
        }
      }
      // ignore: avoid_print
      print('screens=$screens fold screens=$folds folds with sibling branches=$sibling stop rows=$stops lines=${lines.length} ${watch.elapsed}');
      return audited = (screens: screens, folds: folds, sibling: sibling, stops: stops, owner: owner, placement: placement, stems: stems, trunk: trunk, tracks: tracks);
    }

    test('모든 노선·여러 날짜에서 접힌 선형 안 분기·끝 이어짐 줄은 주인 역과 붙어 있다(펴도 접어도, 돌아오지 않는 선형 포함)', () async {
      final result = await audit();
      expect(result.folds, greaterThan(300));
      expect(result.owner, isEmpty);
    }, timeout: const Timeout(Duration(minutes: 30)));

    test('모든 노선·여러 날짜에서 접힌 줄은 붙는 역의 같은 쪽 분기 줄 바깥에 놓인다(분기 줄이 없으면 붙는 역 바로 곁)', () async {
      final result = await audit();
      expect(result.sibling, greaterThan(0));
      expect(result.placement, isEmpty);
    }, timeout: const Timeout(Duration(minutes: 30)));

    test('모든 노선·여러 날짜에서 분기 줄 바깥의 접힌 줄로 가는 분기 줄기가 끊기지 않고 색이 맞는다', () async {
      expect((await audit()).stems, isEmpty);
    }, timeout: const Timeout(Duration(minutes: 30)));

    test('모든 노선·여러 날짜에서 접힌 선형의 선이 붙는 역부터 돌아오는 역까지 끊기지 않는다', () async {
      expect((await audit()).tracks, isEmpty);
    }, timeout: const Timeout(Duration(minutes: 30)));

    test('모든 노선·여러 날짜에서 본선 줄기가 이웃한 줄 사이에서 끊기지 않는다', () async {
      final result = await audit();
      expect(result.stops, greaterThan(100000));
      expect(result.trunk, isEmpty);
    }, timeout: const Timeout(Duration(minutes: 30)));
  });
}
