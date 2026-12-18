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
    // 접힌 선형 안 줄이면 끼어든 역 모두를, 본선 줄이면 km 순서로 섞어 넣은(돌아오는) 선형의 역만 센다.
    // 돌아오지 않는 선형은 머리가 붙는 역 바로 곁에 놓이는 것이 설계다(목업과 같다)
    final between = [
      for (var k = lo + 1; k < hi; k++)
        if (shown[k] case final StopLine s when fold != null || ctx[s]?.fold.fold.rejoin != null) name(s.row.seq),
    ];
    if (between.isNotEmpty) out.add('${name(at.seq)} ${up ? '위' : '아래'} ${line.runtimeType}: 사이에 $between');
  }
  return out;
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
        appBuild: 6,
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

    Future<(FoldLayout, RecordSessionState)> layout(String lineId, String? date) async {
      final network = world.network;
      final span = date == null ? null : normalizeRideDate(DateSpan.parse(date), floor: network.floorDate);
      final screen = await SessionScreenBuilder(network, reader, DisplayRules(network, today: _today))
          .build(lineId, date: span, options: const DisplayOptions());
      final state = RecordSessionState(floorDate: network.floorDate, lineId: lineId, lines: screen.lines, rows: screen.rows, visible: screen.visible);
      final open = {for (final l in screen.lines) if (l is FoldLine) foldKey(l)};
      return (layoutFolds(screen.lines, open, TrunkStyle(state, const [], tokens), state, tokens, toggle: (_) {}), state);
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

    test('모든 노선·여러 날짜에서 접힌 선형 안 분기·끝 이어짐 줄은 주인 역과 붙어 있다', () async {
      final lines = {for (final route in world.network.routes.values) route.lineId}.toList()..sort();
      final watch = Stopwatch()..start();
      final bad = <String>[];
      var folds = 0;
      for (final lineId in lines) {
        for (final date in [null, '1955-06-01', '1965-06-01', '1975-06-01', '1987-06-01', '2000-06-01', _today]) {
          final (laid, _) = await layout(lineId, date);
          if (laid.ctx.isEmpty) continue;
          folds++;
          for (final b in _broken(laid.lines, laid.ctx, (s) => '$s')) {
            bad.add('${world.books[AppLocale.ja]!.lines[lineId]} ${date ?? '날짜 모름'}: $b');
          }
        }
      }
      // ignore: avoid_print
      print('fold screens=$folds lines=${lines.length} ${watch.elapsed}');
      expect(bad, isEmpty);
    }, timeout: const Timeout(Duration(minutes: 20)));
  });
}
