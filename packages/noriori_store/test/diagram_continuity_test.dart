import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'support.dart';

/// 실제 판의 모든 계통에서 분기 줄기와 병주 선이 중간에 끊기지 않는지 본다 (DESIGN §8.1, 사용자 지적 2026-11-30 高速神戸).
/// - 역과 그 역의 분기 줄 사이에는 줄기를 이어 그리는 줄만 있어야 한다.
/// - 이웃한 두 줄은 위 줄에서 아래로 나가는 병주 선과 아래 줄로 위에서 들어오는 병주 선이 같아야 한다(안내 상자·접힌 줄 포함).
Iterable<String> laneBreaks(List<SelectorLine> lines) sync* {
  for (var i = 0; i + 1 < lines.length; i++) {
    final from = DisplayRules.lanesBelow(lines[i]).isNotEmpty, to = DisplayRules.lanesInto(lines[i + 1]).isNotEmpty;
    if (from != to) {
      final at = [for (final line in lines.take(i + 1)) if (line is StopLine) line.row.node].lastOrNull;
      yield '${at ?? '맨 위'} ${lines[i].runtimeType}→${lines[i + 1].runtimeType} 병주 선 $from→$to';
    }
  }
}

void main() {
  final masterFile = File('../../build/master.sqlite');
  final skip = needsPack([masterFile], '빌드가 없다');
  const today = '2026-11-30';
  const dates = <String?>[null, today, '2005-06-15', '1995-12-15', '1995-05-15', '1987-06-15', '1975-06-15', '1960-06-15', '1951-06-15'];

  test('분기 줄기와 병주 선이 이어진다', () async {
    final db = UserDb(openDirect(File(':memory:')));
    final dir = masterFile.absolute.parent.path;
    await db.customStatement("ATTACH 'file:$dir/master.sqlite?mode=ro&immutable=1' AS master");
    final network = Network(await NetworkReader(db).read());
    final reader = PackReader(db);
    final builder = SelectorBuilder(network);
    final rules = DisplayRules(network, today: today);
    const options = DisplayOptions();
    final broken = <String>[];
    var past = 0, folds = 0;
    for (final routeId in network.routes.keys) {
      final links = await reader.routeLinks(routeId);
      final stops = await reader.archiveStops(routeId);
      final parallels = await reader.routeParallels(routeId);
      for (final raw in dates) {
        final date = raw == null ? null : DateSpan.parse(raw);
        final rows = builder.build(routeId, date, links: links);
        final visible = rules.visible(rows, options);
        final openGaps = builder.openBetween(routeId, visible, date);
        final lines = rules.lines(
          lineId: network.routes[routeId]!.lineId,
          rows: visible,
          openGaps: openGaps,
          options: options,
          closedRoute: network.routes[routeId]!.closed,
          archiveStops: stops,
          archiveBranches: await reader.archiveBranches(rows.map((row) => row.node), routes: {routeId, ...builder.handRoutes(routeId)}),
          sectionGaps: date == null ? builder.openBetween(routeId, visible, DateSpan.parse(today), offSeasonOpen: true) : openGaps,
          undated: date == null,
          parallels: parallels,
          date: date,
          shownLineId: network.lineOnDate(routeId, date),
        );
        String at(String what, SelectorRow row) => '$routeId ${raw ?? '날짜 모름'} ${row.node} $what';
        for (final (i, line) in lines.indexed) {
          if (line is BranchLine && line.stemPast != null) past++;
          if (line is! BranchLine || line.parallel || line.item.link.midway) continue;
          final step = line.up ? 1 : -1;
          for (var k = i + step; k >= 0 && k < lines.length; k += step) {
            final mid = lines[k];
            if (mid is StopLine) {
              if (mid.row.seq != line.at.seq) broken.add(at('분기 줄이 제 역 옆에 없음', line.at));
              if (line.up ? !mid.branchUp : !mid.branchDown) broken.add(at('역 줄에 분기 줄기가 없음', line.at));
              break;
            }
            final carries = mid is BranchLine &&
                mid.up == line.up &&
                (mid.parallel ? mid.stemPast != null : mid.stacked && !mid.item.link.midway);
            if (!carries) broken.add(at('분기 줄기가 ${mid.runtimeType}에서 끊김', line.at));
          }
        }
        broken.addAll(laneBreaks(lines).map((what) => '$routeId ${raw ?? '날짜 모름'} $what'));
      }
    }
    // 앱 화면(같은 노선의 계통을 이어 붙이고 접힌 선형을 끼운 줄)과 칩마다의 화면도 본다
    final screens = SessionScreenBuilder(network, reader, rules);
    final drawn = <(String, String, String)>{};
    final crowded = <String>[];
    for (final lineId in {for (final r in network.routes.values) r.lineId}) {
      for (final raw in dates) {
        final date = raw == null ? null : DateSpan.parse(raw);
        bool live(ParallelRun run) => (run.validFromLo ?? '0000').compareTo(raw!) <= 0 && raw.compareTo(run.validToHi ?? DateSpan.maxDate) < 0;
        final main = await screens.build(lineId, date: date, options: options);
        for (final chip in [main.mainRoute, ...main.chips]) {
          final screen = chip == main.mainRoute ? main : await screens.build(lineId, routeId: chip, date: date, options: options);
          // 병주는 서로의 것이다. 본선 화면이나 갈래 칩 어디에서든 상대가 보여야 한다(目黒線 1996년에 東横線이 빠졌다, 2026-11-30)
          if (date != null) {
            for (final run in screen.parallels.where(live)) {
              drawn.add((lineId, run.otherLineId, raw!));
            }
          }
          if (screen.parallels.isEmpty) continue;
          final lines = screen.lines;
          folds += lines.whereType<FoldLine>().length;
          broken.addAll(laneBreaks(lines).map((what) => '$lineId $chip ${raw ?? '날짜 모름'} $what'));
          // 돌아오는 접힌 선형이 옆을 지나는 역에 병주 점이 있으면 캡슐 끝과 그 선이 같은 자리라 겹친다
          for (final fold in lines.whereType<FoldLine>().where((f) => f.fold.rejoin != null)) {
            for (final stop in lines.whereType<StopLine>()) {
              if (stop.row.seq > fold.fold.anchor && stop.row.seq <= fold.fold.rejoin! && stop.lanes.any((mark) => mark.role != LaneRole.pass)) {
                crowded.add('$lineId ${raw ?? '날짜 모름'} ${stop.row.node}');
              }
            }
          }
        }
      }
    }
    // ignore: avoid_print
    print('병주 줄을 지나가는 분기 줄기 $past, 병주가 있는 화면의 접힌 줄 $folds, 끊김 ${broken.length}');
    expect(broken.take(40), isEmpty);
    expect(crowded, isEmpty, reason: '접힌 선형과 병주 점이 겹침');
    expect([for (final (a, b, day) in drawn) if (!drawn.contains((b, a, day))) '$day $b 화면에 $a 병주가 없음'], isEmpty);
    expect(drawn, isNotEmpty);
    await db.close();
  }, skip: skip, timeout: const Timeout(Duration(minutes: 5)));
}
